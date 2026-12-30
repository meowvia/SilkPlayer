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

// MARK: - Input Events, Delegate Callbacks & Metadata Detection
@MainActor
extension PlayerCore {
    // MARK: - Drag and Drop Handling
    public func handleDroppedURLs(_ urls: [URL]) {
        var pathsToPlay: [String] = []
        var subPaths: [String] = []

        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                let found = MediaFileClassifier.findVideos(in: url)
                pathsToPlay.append(contentsOf: found.map(\.path))
            } else {
                let type = MediaFileClassifier.classify(url: url)
                if type == .video || type == .audio {
                    pathsToPlay.append(url.path)
                } else if type == .subtitle {
                    subPaths.append(url.path)
                }
            }
        }

        if !pathsToPlay.isEmpty {
            if let onFilesDropped = onFilesDropped {
                onFilesDropped(pathsToPlay)
            } else if let first = pathsToPlay.first {
                onFileLoadedFromDrop?(first)
                loadFile(path: first)
            }
        }

        for sub in subPaths {
            addSubtitle(path: sub)
        }
    }

    // MARK: - Key Event Handling
    public func handleKeyDown(event: NSEvent) -> NSEvent? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) || flags.contains(.control) {
            return event
        }

        switch event.keyCode {
        case 49: // Space
            togglePlayPause()
            return nil
        case 123: // Left Arrow
            guard !isLiveStream && isSeekable else { return nil }
            let stepSec = flags.contains(.shift) ? AppSettings.shared.longSeekStep : AppSettings.shared.shortSeekStep
            step(seconds: -stepSec)
            return nil
        case 124: // Right Arrow
            guard !isLiveStream && isSeekable else { return nil }
            let stepSec = flags.contains(.shift) ? AppSettings.shared.longSeekStep : AppSettings.shared.shortSeekStep
            step(seconds: stepSec)
            return nil
        case 126: // Up Arrow
            if isLiveStream && flags.contains(.shift) && hasLiveChannelContext {
                switchLiveChannel(delta: -1)
                return nil
            }
            adjustVolume(by: 5.0)
            return nil
        case 125: // Down Arrow
            if isLiveStream && flags.contains(.shift) && hasLiveChannelContext {
                switchLiveChannel(delta: 1)
                return nil
            }
            adjustVolume(by: -5.0)
            return nil
        case 15: // R
            if isLiveStream {
                reconnectCurrentStream()
                return nil
            }
            rotateVideo(clockwise: true)
            return nil
        case 0: // A
            cycleAudioTrack()
            return nil
        case 1: // S
            cycleSubtitleTrack()
            return nil
        case 3: // F
            toggleFullscreen()
            return nil
        case 46: // M
            toggleMute()
            return nil
        case 34: // I
            toggleInspector()
            return nil
        case 35: // P
            togglePlaylistDrawer()
            return nil
        case 8: // C
            if isLiveStream && hasLiveChannelContext {
                toggleQuickChannelDock()
                return nil
            }
            return event
        case 30: // ] Next Frame
            guard !isLiveStream else { return nil }
            stepFrame(forward: true)
            return nil
        case 33: // [ Previous Frame
            guard !isLiveStream else { return nil }
            stepFrame(forward: false)
            return nil
        case 6: // Z Subtitle Delay -0.1s
            adjustSubtitleDelay(by: -0.1)
            return nil
        case 7: // X Subtitle Delay +0.1s
            adjustSubtitleDelay(by: 0.1)
            return nil
        case 4: // H Toggle HDR
            toggleHDR()
            return nil
        case 53: // Escape
            if isQuickChannelDockVisible {
                setQuickChannelDockVisible(false)
            } else if isPlaylistDrawerVisible || isInspectorVisible {
                isPlaylistDrawerVisible = false
                isInspectorVisible = false
            } else if isFullscreen {
                toggleFullscreen()
            } else if let window = hostWindow ?? NSApp.keyWindow,
                      let windowDelegate = window.delegate as? PlayerWindowDelegate,
                      windowDelegate.isMaximized(for: window) {
                windowDelegate.toggleMaximize(window: window)
            } else {
                onEscapePressed?()
            }
            return nil
        default:
            return event
        }
    }

    private func syncEmbeddedSubtitles(from dataSource: SubtitleDataSouce) {
        for info in dataSource.infos {
            if !self.subtitleModel.subtitleInfos.contains(where: { $0.subtitleID == info.subtitleID }) {
                self.subtitleModel.addSubtitle(info: info)
            }
        }
    }


    // MARK: - SilkPlayerLayerDelegate Callbacks
    public func playerDidUpdateVideoColorMetadata(layer: SilkPlayerLayer) {
        self.detectMetadata(for: layer)
    }

    public func player(layer: SilkPlayerLayer, state: SilkPlayerState) {
        switch state {
        case .readyToPlay:
            self.isLoaded = true
            self.isRemoteStream = layer.isRemoteSource
            let autoPlay = self.shouldAutoPlayOnReady && AppSettings.shared.autoPlayOnLoad
            if autoPlay {
                self.playbackState = .playing
                self.isPlaying = true
            } else {
                self.playbackState = .paused
                self.isPlaying = false
            }
            self.detectMetadata(for: layer)
            if autoPlay || self.isPlaying {
                self.acquirePlaybackActivity()
            } else {
                self.releasePlaybackActivity()
            }
            if let subtitleDataSouce = layer.player.subtitleDataSouce {
                self.syncEmbeddedSubtitles(from: subtitleDataSouce)
            }
            self.refreshTracks()
            self.refreshChapters()
            if self.renderContainer?.isTailFrameFrozen == true {
                if !layer.hasVideo {
                    self.liveTailFrameFallbackTask?.cancel()
                    self.liveTailFrameFallbackTask = nil
                    self.renderContainer?.unfreezeTailFrame(animated: true)
                } else {
                    self.liveTailFrameFallbackTask?.cancel()
                    self.liveTailFrameFallbackTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        guard !Task.isCancelled, let self else { return }
                        self.renderContainer?.unfreezeTailFrame(animated: true)
                    }
                }
            }
            // PERF-002: Reclaim demuxer/codec initial allocation slack once playback stabilizes
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) {
                PlayerCore.trimMemoryFootprint()
            }
            if !self.isRemoteStream && !self.isLiveStream && !self.isAudioOnly && self.isSeekable, let activePath = self.currentFilePath {
                self.thumbnailPrewarmTask?.cancel()
                self.thumbnailPrewarmTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    guard !Task.isCancelled, let self else { return }
                    guard self.isLoaded, !self.isRemoteStream, !self.isLiveStream, !self.isAudioOnly, self.currentFilePath == activePath else { return }
                    SilkThumbnailEngine.shared.prewarmIfNeeded(for: activePath, streamOptions: self.currentStreamOptions)
                }
            }
        case .buffering:
            self.playbackState = .loading
            self.beginRemoteBufferingOverlayIfNeeded()
        case .bufferFinished:
            if self.isPlaying {
                self.playbackState = .playing
                self.scheduleSmoothExitFromBufferingOverlay()
            } else {
                self.endRemoteBufferingOverlay()
                self.playbackState = .paused
            }
        case .paused:
            self.endRemoteBufferingOverlay()
            self.playbackState = .paused
            self.isPlaying = false
            self.releasePlaybackActivity()
        case .playedToTheEnd:
            self.endRemoteBufferingOverlay()
            self.pendingSeekTarget = nil
            self.lastClockPublishTime = CFAbsoluteTimeGetCurrent()
            if !self.isLiveStream && self.duration > 0 {
                self.currentTime = self.duration
            }
            self.playbackState = .ended
            self.isPlaying = false
            self.releasePlaybackActivity()
            if !self.hasHandledNaturalEOF {
                self.hasHandledNaturalEOF = true
                self.onPlaybackEndedNaturally?()
            }
        case .error:
            if handleLiveMidStreamDisconnectIfEligible(layer: layer) {
                return
            }
            self.liveTailFrameFallbackTask?.cancel()
            self.liveTailFrameFallbackTask = nil
            self.renderContainer?.unfreezeTailFrame(animated: true)
            self.endRemoteBufferingOverlay()
            self.playbackState = .error
            self.isPlaying = false
            if self.isLiveStream {
                self.pauseLiveElapsedClock()
            }
            self.releasePlaybackActivity()
            if self.isLiveStream {
                self.statusMessage = L10n.localized("silk.app.ui.live_stream_connection_was_interrupted", defaultValue: "Live stream connection was interrupted.")
            } else {
                self.statusMessage = L10n.localized("silk.osd.playback_error", defaultValue: "Playback error")
            }
        @unknown default:
            break
        }
    }

    public func player(layer: SilkPlayerLayer, currentTime: TimeInterval, totalTime: TimeInterval) {
        if self.isLiveStream {
            self.refreshLiveElapsedClock()
            if !self.isScrubbing {
                let now = CFAbsoluteTimeGetCurrent()
                if (now - self.lastClockPublishTime) >= 0.20 {
                    self.lastClockPublishTime = now
                    self.currentTime = currentTime
                }
            }
            if !self.isAudioOnly {
                _ = self.subtitleModel.subtitle(currentTime: currentTime)
            }
            return
        }
        let safeTime: TimeInterval
        if totalTime.isFinite && totalTime > 0 {
            safeTime = max(0.0, min(totalTime, currentTime))
        } else {
            safeTime = max(0.0, currentTime)
        }
        if !self.isScrubbing {
            if let pending = self.pendingSeekTarget {
                if abs(safeTime - pending) <= self.pendingSeekTolerance {
                    self.pendingSeekTarget = nil
                    self.pendingSeekTolerance = 0.6
                    self.lastClockPublishTime = CFAbsoluteTimeGetCurrent()
                    self.currentTime = safeTime
                }
            } else {
                let now = CFAbsoluteTimeGetCurrent()
                let cadence: CFTimeInterval = self.isAudioOnly ? 0.20 : 0.08
                let delta = abs(safeTime - self.clock.currentTime)
                let crossedRewind = (safeTime > 3.0) != self.canRewindToStart
                if !self.isPlaying || delta >= 0.45 || crossedRewind || (now - self.lastClockPublishTime) >= cadence {
                    self.lastClockPublishTime = now
                    self.currentTime = safeTime
                }
            }
        }
        let becameValidDuration = (self.duration <= 0 && totalTime > 0)
        if totalTime.isFinite && abs(self.duration - totalTime) > 0.001 {
            self.duration = totalTime
        }
        self.refreshRemoteBufferTelemetry(from: layer)
        if totalTime.isFinite && totalTime > 0, let p = self.currentFilePath,
           abs(totalTime - self.lastPlaylistDurationReported) > 0.5 {
            self.lastPlaylistDurationReported = totalTime
            PlaylistManager.shared.updateDuration(forPath: p, duration: totalTime)
        }
        if becameValidDuration, self.isAudioOnly, let path = self.currentFilePath {
            AudioTrackMetadataService.shared.mergeLiveStreamInfo(
                path: path,
                rawTitle: self.mediaTitle,
                codec: nil,
                sampleRateHz: nil,
                bitDepth: nil,
                duration: totalTime,
                tags: nil
            )
        } else if becameValidDuration, !self.isLiveStream, !self.isAudioOnly, !self.didPersistPositiveDurationForCurrentFile {
            let activeVideoTrack = layer.player.tracks(mediaType: .video).first(where: { $0.isEnabled }) ?? layer.player.tracks(mediaType: .video).first
            let resolvedColor = Self.resolveColorMetadata(for: activeVideoTrack)
            self.persistProbedMediaSpecsIfApplicable(
                player: layer.player,
                activeVideoTrack: activeVideoTrack,
                resolvedColor: resolvedColor
            )
        }
        if !self.isAudioOnly {
            _ = self.subtitleModel.subtitle(currentTime: safeTime)
        }
        self.onProgressUpdate?(self.currentFilePath ?? "", safeTime, totalTime)
    }

    private func handleLiveMidStreamDisconnectIfEligible(layer: SilkPlayerLayer) -> Bool {
        guard isLiveStream,
              !isLiveFailoverOpenInProgress,
              playerLayer === layer,
              autoFailoverHandledLayer !== layer,
              let ch = currentLiveChannel,
              let failedStream = currentLiveStream,
              ch.streams.count > 1,
              let handler = onSwitchLiveChannel else {
            return false
        }

        let now = CFAbsoluteTimeGetCurrent()
        var recent = (liveAutoFailoverTimestamps[ch.id] ?? []).filter { now - $0 < 60.0 }
        guard recent.count < 2 else {
            liveAutoFailoverTimestamps[ch.id] = recent
            return false
        }
        recent.append(now)
        liveAutoFailoverTimestamps[ch.id] = recent
        autoFailoverHandledLayer = layer

        onLiveStreamMidPlaybackFailed?(ch, failedStream)
        deprioritizedLiveStreamId = failedStream.id
        renderContainer?.freezeTailFrame(
            channelName: ch.name,
            canonicalKey: ch.canonicalKey,
            lineName: failedStream.label,
            logoUrl: ch.tvgLogoUrl,
            customLogoPath: ch.customLogoPath
        )
        cancelPendingLiveSwitch()
        let token = liveSwitchGenerationToken
        handler(ch, nil, token)
        return true
    }

    public func player(layer: SilkPlayerLayer, finish error: Error?) {
        if let error = error {
            if handleLiveMidStreamDisconnectIfEligible(layer: layer) {
                return
            }
            self.playbackState = .error
            self.statusMessage = error.localizedDescription
            let nsErr = error as NSError
            let desc = error.localizedDescription.lowercased()
            if nsErr.code == Int(ETIMEDOUT) || desc.contains("timeout") || desc.contains("timed out") {
                SilkUsageAnalytics.shared.reportFault(.demuxTimeout8s)
            } else {
                SilkUsageAnalytics.shared.reportFault(.playbackError)
            }
        } else {
            self.pendingSeekTarget = nil
            self.lastClockPublishTime = CFAbsoluteTimeGetCurrent()
            if !self.isLiveStream && self.duration > 0 {
                self.currentTime = self.duration
            }
            self.playbackState = .ended
            self.isPlaying = false
            if !self.hasHandledNaturalEOF {
                self.hasHandledNaturalEOF = true
                self.onPlaybackEndedNaturally?()
            }
        }
    }

    public func player(layer: SilkPlayerLayer, bufferedCount: Int, consumeTime: TimeInterval) {
        self.refreshRemoteBufferTelemetry(from: layer, force: true)
    }

    public func player(layer: SilkPlayerLayer, didReceiveSubtitleCue cue: SubtitleCue, streamIndex: Int32) {
        self.subtitleModel.appendLiveCue(cue, streamIndex: streamIndex)
    }

    public func player(layer: SilkPlayerLayer, didClearSubtitlesAt time: TimeInterval, streamIndex: Int32) {
        self.subtitleModel.clearLiveBitmapCues(at: time, streamIndex: streamIndex)
    }

    public func player(layer: SilkPlayerLayer, didReceiveASSPacket packet: SilkASSPacket, streamIndex: Int32) {
        self.subtitleModel.appendLiveASSPacket(packet, streamIndex: streamIndex)
    }

    public func player(layer: SilkPlayerLayer, didUpdateQualityEnhanceTrialStatus status: SilkQualityEnhanceTrialStatus) {
        if isHardwareDynamicVisionActive != status.isBypassedByDynamicVision {
            isHardwareDynamicVisionActive = status.isBypassedByDynamicVision
        }
        if status.isProActive || status.isBypassedByDynamicVision {
            resetEnhanceTrialHUDState()
            return
        }

        if status.justExpired {
            isHDREnabled = false
            triggerEnhanceTrialUpsellBanner()
            return
        }

        if status.isTrialActive {
            let rem = status.remainingSeconds
            if rem <= 11.0 && rem > 0.0 {
                enhanceBadgeRestoreTask?.cancel()
                shouldHideFormatBadgesForEnhanceTrial = true
            } else if !isEnhanceTrialUpsellVisible {
                shouldHideFormatBadgesForEnhanceTrial = false
            }

            if rem <= 10.0 && rem > 0.0 {
                isEnhanceTrialCountdownVisible = true
                enhanceTrialRemainingSeconds = max(1, min(10, Int(ceil(rem))))
            } else {
                isEnhanceTrialCountdownVisible = false
                enhanceTrialRemainingSeconds = nil
            }
        } else {
            isEnhanceTrialCountdownVisible = false
            enhanceTrialRemainingSeconds = nil
            if !isEnhanceTrialUpsellVisible {
                shouldHideFormatBadgesForEnhanceTrial = false
            }
        }
    }

    nonisolated internal static func resolveColorMetadata(for vTrack: SilkMediaTrack?) -> (isDolbyVision: Bool, isHDRContent: Bool, hdrFormatString: String) {
        guard let vTrack else {
            return (false, false, "SDR (BT.709)")
        }
        if !vTrack.dynamicRangeBadge.isEmpty {
            let isDV = (vTrack.dovi != nil) || vTrack.isDoviProfile5
            let isHDR = vTrack.isDoviProfile5 || vTrack.isDoviProfile84 || vTrack.isHDR10 || vTrack.isHDR10Plus || vTrack.isHLG
            return (isDV, isHDR, vTrack.dynamicRangeBadge)
        }
        if let dovi = vTrack.dovi {
            if dovi.dv_profile == 8 {
                if vTrack.isDoviProfile84 || vTrack.isHLG || dovi.dv_compatibility_id == 4 {
                    return (true, true, "Dolby Vision Profile 8.4 (HLG)")
                } else if dovi.dv_compatibility_id == 2 || (!vTrack.isHDR10 && dovi.dv_compatibility_id != 1) {
                    return (true, false, "Dolby Vision Profile 8.2 (SDR)")
                } else {
                    return (true, true, "Dolby Vision Profile 8.1 (HDR10)")
                }
            }
            return (true, true, "Dolby Vision Profile \(dovi.dv_profile)")
        }
        if vTrack.isDoviProfile5 {
            return (true, true, "Dolby Vision Profile 5")
        }
        if vTrack.isHDR10Plus {
            return (false, true, "HDR10+ (BT.2020)")
        }
        if vTrack.isHLG {
            return (false, true, "HLG (BT.2020)")
        }
        if vTrack.isHDR10 {
            return (false, true, "HDR10 (BT.2020)")
        }
        if let desc = vTrack.formatDescription {
            let extensions = CMFormatDescriptionGetExtensions(desc) as? [String: Any] ?? [:]
            let primaries = extensions[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String
            let transfer = extensions[kCMFormatDescriptionExtension_TransferFunction as String] as? String
            if transfer == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String) {
                return (false, true, "HLG (BT.2020)")
            }
            if transfer == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String),
               primaries == (kCMFormatDescriptionColorPrimaries_ITU_R_2020 as String) {
                return (false, true, "HDR10 (BT.2020)")
            }
        }
        return (false, false, "SDR (BT.709)")
    }

    // MARK: - Media Metadata Detection
    private func detectMetadata(for layer: SilkPlayerLayer? = nil) {
        guard let player = layer?.player ?? playerLayer?.player else { return }

        self.isLiveStream = layer?.isLiveStream ?? player.isLiveStream
        self.isSeekable = layer?.isSeekable ?? player.isSeekable
        if self.isLiveStream {
            self.duration = 0.0
            self.cachedDuration = 0.0
            self.pendingSeekTarget = nil
        }
        self.isAudioOnly = layer?.isAudioOnly ?? player.isAudioOnly
        if self.isAudioOnly {
            let picData = layer?.attachedPictureData ?? player.attachedPictureData
            if let picData = picData, let img = NSImage(data: picData) {
                self.artworkImage = img
            } else {
                self.artworkImage = nil
            }
            self.videoWidth = 0
            self.videoHeight = 0
            self.displayVideoWidth = 0
            self.displayVideoHeight = 0
            self.videoCodec = "Audio Stream"
            self.hwdecCurrent = "CoreAudio (Hardware Master Clock)"
            self.isHUDVisible = true
            self.volumeHideTask?.cancel()
            self.isVolumeHUDVisible = false
            if let path = self.currentFilePath {
                AudioTrackMetadataService.shared.mergeLiveStreamInfo(
                    path: path,
                    rawTitle: self.mediaTitle,
                    codec: nil,
                    sampleRateHz: nil,
                    bitDepth: nil,
                    duration: self.duration > 0 ? self.duration : nil,
                    tags: player.dynamicInfo?.metadata
                )
            }
            if isPlaying {
                startAudioRhythmMonitoring()
            }
            applyAudioWindowGeometry(animated: false)
            return
        }

        stopAudioRhythmMonitoring()

        let size = player.naturalSize
        self.videoWidth = Int(size.width)
        self.videoHeight = Int(size.height)
        self.displayVideoWidth = Int(size.width)
        self.displayVideoHeight = Int(size.height)
        if size.width > 0 && size.height > 0 {
            self.subtitleModel.videoRenderSize = size
        }
        let attachments = layer?.fontAttachments ?? player.fontAttachments
        if !attachments.isEmpty {
            self.subtitleModel.fontAttachments = attachments
        }

        let activeVideoTrack = player.tracks(mediaType: .video).first(where: { $0.isEnabled }) ?? player.tracks(mediaType: .video).first
        if let vTrack = activeVideoTrack {
            let intrinsicRot = Int(vTrack.rotation)
            self.transform = VideoTransform(intrinsicRotation: intrinsicRot, userRotation: 0)
            self.videoRotation = transform.effectiveRotation
            renderContainer?.applyRenderViewLayout()
        }
        let resolvedColor = Self.resolveColorMetadata(for: activeVideoTrack)
        self.isDolbyVision = resolvedColor.isDolbyVision
        self.isHDRContent = resolvedColor.isHDRContent
        self.hdrFormatString = resolvedColor.hdrFormatString

        // Universal Agile Dynamic Pipeline (Rule #6: Universal across all formats & resolutions)
        self.options.preferredForwardBufferDuration = 1.5
        self.options.maxBufferDuration = 4.0

        self.videoFps = Double(player.nominalFrameRate)
        let rawCodec = player.dynamicInfo?.metadata["codec"] ?? ""
        self.videoCodec = !rawCodec.isEmpty ? rawCodec : "HEVC / H.264"
        self.hwdecCurrent = "VideoToolbox (Hardware Direct)"
        refreshMediaTelemetry()
        persistProbedMediaSpecsIfApplicable(
            player: player,
            activeVideoTrack: activeVideoTrack,
            resolvedColor: resolvedColor
        )

        applyContentAspectRatioLock()
        if !hasAppliedInitialWindowSize {
            hasAppliedInitialWindowSize = true
            applyAdaptiveWindowGeometry(animated: false)
        }
    }

    private func persistProbedMediaSpecsIfApplicable(
        player: SilkPlayerWrapper,
        activeVideoTrack: SilkMediaTrack?,
        resolvedColor: (isDolbyVision: Bool, isHDRContent: Bool, hdrFormatString: String)
    ) {
        guard !isLiveStream, let path = self.currentFilePath, !path.isEmpty else { return }
        let w = max(displayVideoWidth, videoWidth)
        let h = max(displayVideoHeight, videoHeight)
        let resTag: String
        if w >= 7600 || h >= 4300 {
            resTag = "8K"
        } else if w >= 3800 || h >= 2100 {
            resTag = "4K"
        } else if w >= 1900 || h >= 1060 {
            resTag = "1080P"
        } else if w >= 1200 || h >= 700 {
            resTag = "720P"
        } else {
            resTag = ""
        }

        let rawCodec = (self.videoCodec != "Unknown") ? self.videoCodec : (player.dynamicInfo?.metadata["codec"] ?? "")
        let upperCodec = rawCodec.uppercased()
        let codecTag: String
        if upperCodec.contains("HEVC") || upperCodec.contains("H.265") || upperCodec.contains("H265") {
            codecTag = "HEVC"
        } else if upperCodec.contains("H.264") || upperCodec.contains("H264") || upperCodec.contains("AVC") {
            codecTag = "H.264"
        } else if upperCodec.contains("AV1") {
            codecTag = "AV1"
        } else if upperCodec.contains("PRORES") {
            codecTag = "ProRes"
        } else if upperCodec.contains("VP9") {
            codecTag = "VP9"
        } else if !rawCodec.isEmpty && rawCodec != "HEVC / H.264" {
            codecTag = rawCodec.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            codecTag = ""
        }

        let audioTrack = player.tracks(mediaType: .audio).first(where: { $0.isEnabled }) ?? player.tracks(mediaType: .audio).first
        let audioTag = audioTrack?.name ?? ""
        let isDV = resolvedColor.isDolbyVision
        let isHDR = resolvedColor.isHDRContent
        let hdrTag = (isDV || isHDR) ? resolvedColor.hdrFormatString : ""
        let dur = self.duration

        guard isDV || isHDR || !resTag.isEmpty || !codecTag.isEmpty || dur > 0 else { return }
        if dur > 0 {
            self.didPersistPositiveDurationForCurrentFile = true
        }
        Task { @MainActor in
            await SilkMediaLibraryEngine.shared.updateProbedMediaSpecs(
                path: path,
                resolutionTag: resTag,
                videoCodecTag: codecTag,
                audioSpecTag: audioTag,
                isHDR: isHDR,
                isDolbyVision: isDV,
                hdrFormatTag: hdrTag,
                durationSeconds: dur
            )
        }
    }
}
