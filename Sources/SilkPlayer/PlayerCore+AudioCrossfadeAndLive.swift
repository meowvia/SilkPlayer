import Foundation
import AppKit
import SwiftUI
import Combine
import QuartzCore
import CoreMedia
import CoreImage
import AVFoundation
import VideoToolbox
import Darwin
import os
import SilkCoreKit

// MARK: - Audio Crossfade & Live Channel Failover
@MainActor
extension PlayerCore {

    /// Smoothly fade out current audio playback volume before track switching
    public func performFadeOut(duration: TimeInterval = 0.28) async {
        guard let layer = playerLayer, isPlaying else { return }
        let startVol = layer.player.playbackVolume
        guard startVol > 0.001 else { return }

        let steps = 10
        let delayNs = UInt64((duration / Double(steps)) * 1_000_000_000)
        for i in (0...steps).reversed() {
            if Task.isCancelled { break }
            let frac = Float(i) / Float(steps)
            layer.player.playbackVolume = startVol * frac
            try? await Task.sleep(nanoseconds: delayNs)
        }
    }

    /// Smoothly fade in newly loaded audio playback from zero to target volume
    public func performFadeIn(targetVolume: Float, duration: TimeInterval = 0.38) {
        fadeTask?.cancel()
        fadeTask = Task { @MainActor [weak self] in
            guard let self = self, let layer = self.playerLayer else { return }
            layer.player.playbackVolume = 0.0
            let steps = 12
            let delayNs = UInt64((duration / Double(steps)) * 1_000_000_000)
            for i in 1...steps {
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: delayNs)
                guard self.playerLayer === layer else { break }
                let frac = Float(i) / Float(steps)
                layer.player.playbackVolume = targetVolume * frac
            }
            if !Task.isCancelled, self.playerLayer === layer {
                layer.player.playbackVolume = targetVolume
            }
        }
    }

    /// Smart load media with smooth crossfade (fade-out current audio track, load, and fade-in new audio track)
    public func loadMediaWithCrossfade(
        path: String,
        startTime: Double = 0.0,
        autoPlay: Bool? = nil,
        streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions(),
        titleOverride: String? = nil
    ) {
        fadeTask?.cancel()

        let resolvedURL: URL
        if path.contains("://") {
            resolvedURL = URL(string: path) ?? URL(fileURLWithPath: path)
        } else {
            resolvedURL = URL(fileURLWithPath: path)
        }
        let isIncomingAudio = MediaFileClassifier.classify(url: resolvedURL) == .audio
        let isCurrentAudio = self.isAudioOnly
        let shouldCrossfade = isPlaying && (isIncomingAudio || isCurrentAudio)

        if shouldCrossfade {
            fadeTask = Task { @MainActor [weak self] in
                guard let self = self else { return }
                await self.performFadeOut(duration: 0.08)
                guard !Task.isCancelled else { return }
                self.loadFile(
                    path: path,
                    startTime: startTime,
                    autoPlay: autoPlay,
                    fadeInOnStart: true,
                    streamOptions: streamOptions,
                    titleOverride: titleOverride
                )
            }
        } else {
            self.loadFile(
                path: path,
                startTime: startTime,
                autoPlay: autoPlay,
                fadeInOnStart: false,
                streamOptions: streamOptions,
                titleOverride: titleOverride
            )
        }
    }

    public func reconnectCurrentStream() {
        cancelPendingLiveSwitch()
        if hasLiveChannelContext, let ch = currentLiveChannel {
            let resolvedStream = currentLiveStream ?? ch.orderedStreamsForPlayback().first
            if currentLiveStream == nil {
                currentLiveStream = resolvedStream
            }
            if playbackState == .error, ch.streams.count > 1, let failedId = resolvedStream?.id {
                deprioritizedLiveStreamId = failedId
            }
            renderContainer?.freezeTailFrame(
                channelName: ch.name,
                canonicalKey: ch.canonicalKey,
                lineName: resolvedStream?.label,
                logoUrl: ch.tvgLogoUrl,
                customLogoPath: ch.customLogoPath
            )
            if let handler = onSwitchLiveChannel {
                let token = liveSwitchGenerationToken
                handler(ch, resolvedStream, token)
                return
            }
        }
        guard let path = currentFilePath else { return }
        var opts = currentStreamOptions
        if isLiveStream {
            opts.isLiveHint = true
            if let ch = currentLiveChannel {
                let resolvedStream = currentLiveStream ?? ch.orderedStreamsForPlayback().first
                if currentLiveStream == nil {
                    currentLiveStream = resolvedStream
                }
                renderContainer?.freezeTailFrame(
                    channelName: ch.name,
                    canonicalKey: ch.canonicalKey,
                    lineName: resolvedStream?.label,
                    logoUrl: ch.tvgLogoUrl,
                    customLogoPath: ch.customLogoPath
                )
            } else {
                renderContainer?.freezeTailFrame(
                    channelName: mediaTitle,
                    canonicalKey: mediaTitle.lowercased()
                )
            }
        }
        loadMediaWithCrossfade(path: path, startTime: 0.0, autoPlay: true, streamOptions: opts, titleOverride: currentLiveChannel?.name ?? mediaTitle)
    }

    public func setLivePlaybackContext(
        channel: SilkLiveChannel,
        stream: SilkLiveStreamRoute,
        contextChannels: [SilkLiveChannel]
    ) {
        self.currentLiveChannel = channel
        self.currentLiveStream = stream
        self.liveChannelsContext = contextChannels.isEmpty ? [channel] : contextChannels
    }

    public func prepareForLiveChannelOpen(
        channel: SilkLiveChannel,
        initialStream: SilkLiveStreamRoute,
        freezeTailFrame: Bool
    ) {
        fadeTask?.cancel()
        self.currentLiveChannel = channel
        self.currentLiveStream = initialStream
        self.currentStreamOptions = initialStream.makeOpenOptions()
        self.currentFilePath = initialStream.url
        self.mediaTitle = channel.name
        self.statusMessage = L10n.localizedFormat("silk.app.fmt.loading_title", defaultFormat: "Loading %@...", channel.name)
        self.hostWindow?.title = channel.name
        self.playbackState = .loading
        self.currentTime = 0.0
        self.cachedDuration = 0.0
        self.duration = 0.0
        self.isLoaded = false
        self.isLiveStream = true
        self.isSeekable = false
        self.isAudioOnly = false
        self.artworkImage = nil
        resetLiveElapsedClock()
        if freezeTailFrame {
            renderContainer?.freezeTailFrame(
                channelName: channel.name,
                canonicalKey: channel.canonicalKey,
                lineName: initialStream.label,
                logoUrl: channel.tvgLogoUrl,
                customLogoPath: channel.customLogoPath
            )
        }
    }

    public func openLiveRouteForFailover(
        channel: SilkLiveChannel,
        route: SilkLiveStreamRoute,
        streamOptions: SilkStreamOpenOptions,
        attemptTimeout: TimeInterval = SilkLiveFailoverCoordinator.defaultAttemptTimeout,
        expectedToken: Int
    ) async -> SilkLiveOpenAttemptOutcome {
        guard liveSwitchGenerationToken == expectedToken, !Task.isCancelled else {
            return .cancelled
        }
        guard let resolvedURL = URL(string: route.url), !resolvedURL.isFileURL else {
            return .failed(L10n.localized("silk.app.live.invalid_stream_url", defaultValue: "Invalid stream URL"))
        }
        guard SilkProLicenseEngine.shared.isProActive else {
            return .failed(L10n.localized("silk.app.ui.network_stream_playback_requires_silk_07b68c", defaultValue: "Network stream playback requires SilkPlayer Pro."))
        }

        fadeTask?.cancel()
        stop(resetUI: false, preserveAudioMode: false)
        isLiveFailoverOpenInProgress = true
        defer { isLiveFailoverOpenInProgress = false }

        self.currentStreamOptions = streamOptions
        self.currentFilePath = route.url
        self.currentLiveChannel = channel
        self.currentLiveStream = route
        self.isSubtitleDisabledByUser = AppSettings.shared.isSubtitleDisabled(forPath: route.url)
        self.hasUserManuallySelectedSubtitle = false
        self.lastSelectedSubtitleTrackId = nil

        self.mediaTitle = channel.name
        self.statusMessage = L10n.localizedFormat("silk.app.fmt.loading_title", defaultFormat: "Loading %@...", channel.name)
        self.hostWindow?.title = channel.name
        self.playbackState = .loading
        self.currentTime = 0.0
        self.cachedDuration = 0.0
        self.duration = 0.0
        self.isLoaded = false
        self.isLiveStream = true
        self.isSeekable = false
        resetLiveElapsedClock()
        self.isAudioOnly = false
        self.artworkImage = nil
        if let window = self.hostWindow ?? NSApp?.keyWindow {
            restoreStandardWindowChrome(on: window)
            if let sf = (window.screen ?? NSScreen.main)?.visibleFrame {
                window.maxSize = sf.size
                window.contentMaxSize = sf.size
            }
        }

        options.startPlayTime = 0.0
        self.pendingSeekTarget = nil

        let newLayer = SilkPlayerLayer(options: options, delegate: self)
        self.playerLayer = newLayer

        if let metalView = newLayer.player.view as? SilkMetalRenderView {
            metalView.onFirstFrameRendered = { [weak self, weak container = self.renderContainer] in
                guard let self else { return }
                self.liveTailFrameFallbackTask?.cancel()
                self.liveTailFrameFallbackTask = nil
                container?.unfreezeTailFrame(animated: true)
            }
        }

        if let container = self.renderContainer, let renderView = newLayer.player.view {
            for subview in container.subviews {
                if subview !== container.tailFrameOverlayContainer {
                    subview.removeFromSuperview()
                }
            }
            renderView.autoresizingMask = []
            if let overlay = container.tailFrameOverlayContainer {
                container.addSubview(renderView, positioned: .below, relativeTo: overlay)
            } else {
                container.addSubview(renderView, positioned: .below, relativeTo: nil)
            }
            container.applyRenderViewLayout()
        }

        let targetVolume = Float(self.volume / 100.0)
        newLayer.player.playbackVolume = targetVolume
        newLayer.player.isMuted = self.isMuted
        newLayer.player.playbackRate = Float(self.speed)
        newLayer.isSpatialAudioEnabled = AppSettings.shared.spatialAudioEnabled
        newLayer.isBitstreamPassthroughEnabled = AppSettings.shared.bitstreamPassthroughEnabled
        newLayer.isAmbientLetterboxEnabled = AppSettings.shared.ambientLetterboxFill && SilkProLicenseEngine.shared.isProActive
        newLayer.isHardwareDynamicVisionEnabled = AppSettings.shared.hardwareDynamicVisionEnabled && SilkProLicenseEngine.shared.isProActive
        newLayer.isAudioRhythmMonitoringEnabled = self.isAudioOnly

        self.subtitleModel.url = resolvedURL
        self.shouldAutoPlayOnReady = true
        self.hasHandledNaturalEOF = false

        let resumedFlag = OSAllocatedUnfairLock(initialState: false)
        let outcome: SilkLiveOpenAttemptOutcome = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                newLayer.openAsyncForFailover(
                    url: resolvedURL,
                    streamOptions: streamOptions,
                    timeoutSeconds: attemptTimeout
                ) { attemptOutcome in
                    let shouldResume = resumedFlag.withLock { done -> Bool in
                        if done { return false }
                        done = true
                        return true
                    }
                    if shouldResume {
                        continuation.resume(returning: attemptOutcome)
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak newLayer] in
                newLayer?.cancelOpen()
            }
        }

        guard self.liveSwitchGenerationToken == expectedToken,
              !Task.isCancelled,
              self.playerLayer === newLayer else {
            if self.playerLayer === newLayer {
                newLayer.delegate = nil
                newLayer.player.view?.removeFromSuperview()
                newLayer.stop()
                newLayer.close()
                self.playerLayer = nil
            }
            return .cancelled
        }

        switch outcome {
        case .succeeded(let latencyMs):
            self.isLiveStream = true
            self.isSeekable = false
            self.duration = 0.0
            self.cachedDuration = 0.0
            self.pendingSeekTarget = nil
            if self.isHDREnabled && SilkProLicenseEngine.shared.isProActive {
                newLayer.setQualityEnhancementEnabled(true, animated: false)
            } else if !SilkProLicenseEngine.shared.isProActive && self.isHDREnabled {
                self.isHDREnabled = false
            }
            newLayer.play()
            self.isPlaying = true
            self.playbackState = .playing
            self.startLiveElapsedClock()
            self.acquirePlaybackActivity()
            return .succeeded(latencyMs: latencyMs)

        case .timeout, .failed:
            newLayer.delegate = nil
            newLayer.player.view?.removeFromSuperview()
            newLayer.stop()
            newLayer.close()
            self.playerLayer = nil
            return outcome

        case .cancelled:
            newLayer.delegate = nil
            newLayer.player.view?.removeFromSuperview()
            newLayer.stop()
            newLayer.close()
            self.playerLayer = nil
            return .cancelled

        @unknown default:
            newLayer.delegate = nil
            newLayer.player.view?.removeFromSuperview()
            newLayer.stop()
            newLayer.close()
            self.playerLayer = nil
            return .failed("Unknown stream open outcome")
        }
    }

    public func applyLiveFailoverSuccess(
        channel: SilkLiveChannel,
        stream: SilkLiveStreamRoute,
        notice: SilkLiveFailoverNotice?,
        expectedToken: Int
    ) {
        guard liveSwitchGenerationToken == expectedToken else { return }
        self.currentLiveChannel = channel
        self.currentLiveStream = stream
        if let idx = liveChannelsContext.firstIndex(where: { $0.id == channel.id }) {
            liveChannelsContext[idx] = channel
        }
        self.mediaTitle = channel.name
        self.hostWindow?.title = channel.name
        if let notice {
            showOSD(.liveChannel(
                channelName: channel.name,
                lineName: notice.osdMessage,
                canonicalKey: channel.canonicalKey,
                logoUrl: channel.tvgLogoUrl,
                customLogoPath: channel.customLogoPath
            ))
        }
    }

    public func applyLiveFailoverAllFailed(channel: SilkLiveChannel, expectedToken: Int, reason: String? = nil) {
        guard liveSwitchGenerationToken == expectedToken else { return }
        self.liveTailFrameFallbackTask?.cancel()
        self.liveTailFrameFallbackTask = nil
        self.renderContainer?.unfreezeTailFrame(animated: true)
        self.currentLiveChannel = channel
        self.isLiveStream = true
        self.isSeekable = false
        self.mediaTitle = channel.name
        self.hostWindow?.title = channel.name
        self.playbackState = .error
        self.isPlaying = false
        self.releasePlaybackActivity()
        if let reason = reason?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty {
            self.statusMessage = L10n.localizedFormat(
                "silk.app.fmt.live_all_routes_failed_reason",
                defaultFormat: "All routes for this channel failed to connect (%@). Please check your network or live source.",
                reason
            )
        } else {
            self.statusMessage = L10n.localized("silk.app.ui.all_routes_for_this_channel_failed_to_fb51ac", defaultValue: "All routes for this channel failed to connect. Please check your network or live source.")
        }
    }

    public func switchLiveChannel(delta: Int) {
        guard isLiveStream, !liveChannelsContext.isEmpty else { return }
        let count = liveChannelsContext.count
        guard count > 0 else { return }
        let currentIndex = liveChannelsContext.firstIndex(where: { $0.id == currentLiveChannel?.id }) ?? 0
        let targetIndex = ((currentIndex + delta) % count + count) % count
        let targetChannel = liveChannelsContext[targetIndex]
        switchLiveChannel(to: targetChannel, preferredStream: nil, showOSDNotice: true)
    }

    public func switchLiveChannel(
        to channel: SilkLiveChannel,
        preferredStream: SilkLiveStreamRoute? = nil,
        showOSDNotice: Bool = true
    ) {
        let targetStream = preferredStream ?? channel.orderedStreamsForPlayback().first
        currentLiveChannel = channel
        currentLiveStream = targetStream
        if !liveChannelsContext.contains(where: { $0.id == channel.id }) {
            liveChannelsContext.append(channel)
        }
        if showOSDNotice {
            let lineName = targetStream?.label ?? L10n.localized("silk.app.ui.line_1", defaultValue: "Line 1")
            showOSD(.liveChannel(
                channelName: channel.name,
                lineName: lineName,
                canonicalKey: channel.canonicalKey,
                logoUrl: channel.tvgLogoUrl,
                customLogoPath: channel.customLogoPath
            ))
        }
        scheduleDebouncedLiveSwitch(channel: channel, preferredStream: targetStream)
    }

    public func switchLiveRoute(_ route: SilkLiveStreamRoute) {
        guard isLiveStream, let channel = currentLiveChannel else { return }
        currentLiveStream = route
        showOSD(.liveChannel(
            channelName: channel.name,
            lineName: route.label,
            canonicalKey: channel.canonicalKey,
            logoUrl: channel.tvgLogoUrl,
            customLogoPath: channel.customLogoPath
        ))
        scheduleDebouncedLiveSwitch(channel: channel, preferredStream: route)
    }

    public func cancelPendingLiveSwitch() {
        liveSwitchGenerationToken &+= 1
        liveSwitchDebounceTask?.cancel()
        liveSwitchDebounceTask = nil
        onCancelLiveFailover?()
        playerLayer?.cancelOpen()
    }

    private func scheduleDebouncedLiveSwitch(
        channel: SilkLiveChannel,
        preferredStream: SilkLiveStreamRoute?
    ) {
        liveSwitchGenerationToken &+= 1
        let capturedToken = liveSwitchGenerationToken
        liveSwitchDebounceTask?.cancel()
        onCancelLiveFailover?()
        playerLayer?.cancelOpen()

        renderContainer?.freezeTailFrame(
            channelName: channel.name,
            canonicalKey: channel.canonicalKey,
            lineName: preferredStream?.label,
            logoUrl: channel.tvgLogoUrl,
            customLogoPath: channel.customLogoPath
        )

        liveSwitchDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.liveSwitchDebounceNanoseconds)
            guard !Task.isCancelled,
                  let self,
                  self.liveSwitchGenerationToken == capturedToken else { return }

            if let handler = self.onSwitchLiveChannel {
                handler(channel, preferredStream, capturedToken)
            } else if let stream = preferredStream ?? channel.orderedStreamsForPlayback().first {
                self.loadMediaWithCrossfade(
                    path: stream.url,
                    startTime: 0.0,
                    autoPlay: true,
                    streamOptions: stream.makeOpenOptions(),
                    titleOverride: channel.name
                )
            }
        }
    }

    func startLiveElapsedClock() {
        guard isLiveStream, liveClockAnchorDate == nil else { return }
        liveClockAnchorDate = Date()
    }

    func pauseLiveElapsedClock() {
        if let anchor = liveClockAnchorDate {
            accumulatedLiveSeconds += max(0.0, Date().timeIntervalSince(anchor))
            liveClockAnchorDate = nil
        }
        liveElapsedSeconds = accumulatedLiveSeconds
    }

    func refreshLiveElapsedClock() {
        guard isLiveStream else { return }
        let liveTotal = accumulatedLiveSeconds + (liveClockAnchorDate.map { max(0.0, Date().timeIntervalSince($0)) } ?? 0.0)
        if abs(liveTotal - liveElapsedSeconds) >= 0.45 {
            liveElapsedSeconds = liveTotal
        }
    }

    func resetLiveElapsedClock() {
        liveClockAnchorDate = nil
        accumulatedLiveSeconds = 0.0
        liveElapsedSeconds = 0.0
    }

}
