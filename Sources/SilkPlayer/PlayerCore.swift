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

// MARK: - Decoupled High Precision Playback Clock
@MainActor
@Observable public final class PlayerClock {
    public var currentTime: Double = 0.0
    public var duration: Double = 0.0

    public init() {}
}

// MARK: - Decoupled Audio Rhythm Metering
@MainActor
@Observable public final class PlayerAudioRhythm {
    public var levels: [CGFloat] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]

    public init() {}
}

@MainActor
public final class PlayerCore: NSObject, ObservableObject, PlayerControllable, SilkPlayerLayerDelegate {
    // MARK: - Singleton & Key Bindings
    public static let shared = PlayerCore()
    public let thumbnailSessionID = UUID()

    // MARK: - Decoupled Time Clock
    public let clock = PlayerClock()

    // MARK: - Published Playback State
    public var currentTime: Double {
        get { clock.currentTime }
        set {
            clock.currentTime = newValue
            let canRewind = newValue > 3.0
            if self.canRewindToStart != canRewind {
                self.canRewindToStart = canRewind
            }
        }
    }
    @Published public private(set) var canRewindToStart: Bool = false
    @Published public var duration: Double = 0.0 {
        didSet { clock.duration = duration }
    }
    @Published public var cachedDuration: Double = 0.0
    @Published public var isRemoteStream: Bool = false
    @Published public var networkDownloadBytesPerSecond: Double = 0.0
    @Published public var isBufferingOverlayVisible: Bool = false
    @Published public var showZeroBufferingSpeed: Bool = false
    private var bufferingOverlayTask: Task<Void, Never>? = nil
    private var bufferingHideTask: Task<Void, Never>? = nil
    private var bufferingStartedAt: CFAbsoluteTime? = nil
    private var bufferingShownAt: CFAbsoluteTime? = nil
    private var lastBufferTelemetryPublishTime: CFAbsoluteTime = 0

    public static func formatNetworkSpeed(_ bytesPerSecond: Double, showZero: Bool = false) -> String? {
        guard bytesPerSecond.isFinite, bytesPerSecond >= 0 else {
            return showZero ? "0 KB/s" : nil
        }
        if bytesPerSecond < 1.0 {
            return showZero ? "0 KB/s" : nil
        }
        if bytesPerSecond >= 1024.0 * 1024.0 {
            return String(format: "%.1f MB/s", bytesPerSecond / (1024.0 * 1024.0))
        }
        if bytesPerSecond >= 1024.0 {
            return String(format: "%.0f KB/s", bytesPerSecond / 1024.0)
        }
        return "< 1 KB/s"
    }

    private func refreshRemoteBufferTelemetry(from layer: SilkPlayerLayer, force: Bool = false) {
        let now = CFAbsoluteTimeGetCurrent()
        if !force && (now - lastBufferTelemetryPublishTime) < 0.20 {
            return
        }
        lastBufferTelemetryPublishTime = now
        let nextCached = (layer.isRemoteSource && !self.isLiveStream) ? max(0.0, layer.bufferedAheadDuration) : 0.0
        let nextSpeed = layer.isRemoteSource ? max(0.0, layer.networkIngressBytesPerSecond) : 0.0
        if abs(self.cachedDuration - nextCached) > 0.05 || (nextCached == 0 && self.cachedDuration != 0) {
            self.cachedDuration = nextCached
        }
        if abs(self.networkDownloadBytesPerSecond - nextSpeed) > 256.0 || (nextSpeed == 0 && self.networkDownloadBytesPerSecond != 0) {
            self.networkDownloadBytesPerSecond = nextSpeed
        }
    }

    private func beginRemoteBufferingOverlayIfNeeded() {
        guard self.isRemoteStream else { return }
        bufferingHideTask?.cancel()
        bufferingHideTask = nil
        if bufferingOverlayTask != nil { return }
        let startedAt = CFAbsoluteTimeGetCurrent()
        bufferingStartedAt = startedAt
        let alreadyVisible = self.isBufferingOverlayVisible
        bufferingOverlayTask = Task { @MainActor [weak self] in
            if !alreadyVisible {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled, let strongSelf = self else { return }
                guard strongSelf.isRemoteStream, strongSelf.playbackState == .loading else {
                    strongSelf.bufferingOverlayTask = nil
                    return
                }
                strongSelf.isBufferingOverlayVisible = true
                strongSelf.bufferingShownAt = CFAbsoluteTimeGetCurrent()
            }
            guard let self else { return }
            while !Task.isCancelled, self.isRemoteStream, self.playbackState == .loading {
                if let layer = self.playerLayer {
                    self.refreshRemoteBufferTelemetry(from: layer, force: true)
                }
                let elapsed = CFAbsoluteTimeGetCurrent() - (self.bufferingStartedAt ?? startedAt)
                let shouldShowZero = elapsed >= 1.5
                if self.showZeroBufferingSpeed != shouldShowZero {
                    self.showZeroBufferingSpeed = shouldShowZero
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            self.bufferingOverlayTask = nil
        }
    }

    private func scheduleSmoothExitFromBufferingOverlay() {
        bufferingOverlayTask?.cancel()
        bufferingOverlayTask = nil
        bufferingStartedAt = nil
        guard isBufferingOverlayVisible else {
            showZeroBufferingSpeed = false
            bufferingShownAt = nil
            return
        }
        bufferingHideTask?.cancel()
        let now = CFAbsoluteTimeGetCurrent()
        let minVisibleRemaining = max(0.0, 0.60 - (now - (bufferingShownAt ?? now)))
        let holdSeconds = max(minVisibleRemaining, 1.20)
        bufferingHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(holdSeconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.bufferingHideTask = nil
            guard self.playbackState == .playing else { return }
            self.isBufferingOverlayVisible = false
            self.showZeroBufferingSpeed = false
            self.bufferingShownAt = nil
        }
    }

    private func endRemoteBufferingOverlay() {
        bufferingOverlayTask?.cancel()
        bufferingOverlayTask = nil
        bufferingHideTask?.cancel()
        bufferingHideTask = nil
        bufferingStartedAt = nil
        bufferingShownAt = nil
        if isBufferingOverlayVisible {
            isBufferingOverlayVisible = false
        }
        if showZeroBufferingSpeed {
            showZeroBufferingSpeed = false
        }
    }
    @Published public var isLoaded: Bool = false {
        didSet {
            if isLoaded != oldValue {
                PlayerWindowManager.shared.syncCommandState()
            }
        }
    }
    @Published public var isLiveStream: Bool = false {
        didSet {
            if isLiveStream != oldValue {
                PlayerWindowManager.shared.syncCommandState()
            }
        }
    }
    @Published public var isSeekable: Bool = true
    @Published public var liveElapsedSeconds: TimeInterval = 0.0
    public private(set) var currentStreamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions()
    @Published public var currentLiveChannel: SilkLiveChannel? = nil
    @Published public var currentLiveStream: SilkLiveStreamRoute? = nil
    @Published public var liveChannelsContext: [SilkLiveChannel] = []
    public private(set) var liveSwitchGenerationToken: Int = 0
    public static let liveSwitchDebounceNanoseconds: UInt64 = 120_000_000
    private var liveSwitchDebounceTask: Task<Void, Never>? = nil
    private var liveTailFrameFallbackTask: Task<Void, Never>? = nil
    public var onSwitchLiveChannel: ((_ channel: SilkLiveChannel, _ preferredStream: SilkLiveStreamRoute?, _ generationToken: Int) -> Void)?
    public var onCancelLiveFailover: (@MainActor () -> Void)?
    public var onLiveStreamMidPlaybackFailed: ((_ channel: SilkLiveChannel, _ failedStream: SilkLiveStreamRoute) -> Void)?
    private var isLiveFailoverOpenInProgress: Bool = false
    private var deprioritizedLiveStreamId: String? = nil
    private weak var autoFailoverHandledLayer: SilkPlayerLayer? = nil
    private var liveAutoFailoverTimestamps: [String: [CFAbsoluteTime]] = [:]

    public func consumeDeprioritizedLiveStreamId() -> String? {
        let value = deprioritizedLiveStreamId
        deprioritizedLiveStreamId = nil
        return value
    }
    public var hasLiveChannelContext: Bool {
        isLiveStream && currentLiveChannel != nil
    }
    private var liveClockAnchorDate: Date? = nil
    private var accumulatedLiveSeconds: TimeInterval = 0.0
    @Published public var isPlaying: Bool = false {
        didSet {
            if isPlaying != oldValue {
                PlayerWindowManager.shared.syncCommandState()
            }
        }
    }
    @Published public var playbackState: PlaybackState = .idle {
        didSet {
            if playbackState != oldValue {
                syncLibraryPlaybackSuppression()
            }
        }
    }
    private let librarySuppressionKey = "PlayerCore-\(UUID().uuidString)"
    @Published public var mediaTitle: String = ""
    @Published public var currentFilePath: String? = nil
    private var didPersistPositiveDurationForCurrentFile: Bool = false
    private var lastPlaylistDurationReported: Double = 0.0
    private var lastClockPublishTime: CFAbsoluteTime = 0.0
    private var pausedIdleTrimTask: Task<Void, Never>? = nil
    private static let pausedIdleTrimNanoseconds: UInt64 = 15_000_000_000

    // MARK: - Audio Only & Artwork Metadata
    @Published public var isAudioOnly: Bool = false {
        didSet {
            if isAudioOnly != oldValue {
                playerLayer?.isAudioRhythmMonitoringEnabled = isAudioOnly
                PlayerWindowManager.shared.syncCommandState()
            }
        }
    }
    public var presentationMode: PlaybackPresentationMode {
        guard isAudioOnly || isLoaded || playbackState == .loading || isPlaying else { return .idle }
        if !isAudioOnly { return .video }
        if SilkProLicenseEngine.shared.isProActive || PlayerWindowManager.isRunningTests {
            return .proMusic
        } else {
            return .standardAudio
        }
    }
    public var isProMusicModeActive: Bool {
        presentationMode == .proMusic
    }
    @Published public var artworkImage: NSImage? = nil

    // MARK: - Video & Codec Metadata
    @Published public var videoCodec: String = "Unknown"
    @Published public var videoWidth: Int = 0
    @Published public var videoHeight: Int = 0
    @Published public var displayVideoWidth: Int = 0
    @Published public var displayVideoHeight: Int = 0
    @Published public var videoRotation: Int = 0
    @Published public var videoAspectRatio: String = "auto"
    @Published public var videoFps: Double = 0.0
    @Published public var hwdecCurrent: String = "VideoToolbox (Hardware Direct)"
    @Published public var statusMessage: String = "Ready"

    @Published public var transform: VideoTransform = VideoTransform()
    public var lastLandscapeContentSize: NSSize? = nil
    public var lastPortraitContentSize: NSSize? = nil

    public var sampleAspectRatio: (num: Int, den: Int)? = nil

    public var effectiveAspectRatio: CGFloat {
        transform.displayAspectRatio(
            rawWidth: displayVideoWidth > 0 ? displayVideoWidth : videoWidth,
            rawHeight: displayVideoHeight > 0 ? displayVideoHeight : videoHeight,
            ratioSetting: videoAspectRatio
        )
    }

    public var isEffectiveVertical: Bool {
        transform.isEffectiveVertical(
            rawWidth: displayVideoWidth > 0 ? displayVideoWidth : videoWidth,
            rawHeight: displayVideoHeight > 0 ? displayVideoHeight : videoHeight,
            ratioSetting: videoAspectRatio
        )
    }

    // MARK: - UI & Control State
    @Published public var isDragTargeted: Bool = false
    @Published public var isHUDVisible: Bool = true {
        didSet {
            updateTrafficLightsVisibility()
        }
    }
    @Published public var volume: Double = 100.0
    @Published public var isMuted: Bool = false
    @Published public var isFullscreen: Bool = false
    @Published public var isScrubbing: Bool = false
    @Published public var scrubTime: Double = 0.0
    private var wasPlayingBeforeScrub: Bool = false
    @Published public var isInspectorVisible: Bool = false {
        didSet {
            if isInspectorVisible && isPlaylistDrawerVisible {
                isPlaylistDrawerVisible = false
            }
            if isInspectorVisible != oldValue {
                PlayerWindowManager.shared.syncCommandState()
            }
        }
    }
    @Published public var inspectorSection: MediaInspectorSection = .overview
    @Published public var mediaTelemetry: SilkMediaTelemetrySnapshot = SilkMediaTelemetrySnapshot()
    @Published public var isPlaylistDrawerVisible: Bool = false {
        didSet {
            if isPlaylistDrawerVisible && isInspectorVisible {
                isInspectorVisible = false
            }
            if isPlaylistDrawerVisible && isQuickChannelDockVisible {
                isQuickChannelDockVisible = false
            }
            if isPlaylistDrawerVisible != oldValue {
                PlayerWindowManager.shared.syncCommandState()
            }
        }
    }
    @Published public var isQuickChannelDockVisible: Bool = false {
        didSet {
            if isQuickChannelDockVisible && isPlaylistDrawerVisible {
                isPlaylistDrawerVisible = false
            }
            if isQuickChannelDockVisible {
                isInspectorVisible = false
            }
        }
    }
    public var isHoveringQuickChannelDock: Bool = false
    @Published public var activeOSD: OSDNotification? = nil
    public var hasAppliedInitialWindowSize: Bool = false
    public var pendingAudioGeometryAfterExitFullScreen: Bool = false
    public var isApplyingAudioWindowGeometry: Bool = false
    public static let musicModeHeightDefaultsKey = "SilkPlayer.MusicMode.WindowHeight"

    // MARK: - Live Resize Precision HUD
    @Published public var isLiveResizing: Bool = false
    @Published public var liveResizeSize: CGSize = .zero
    @Published public var liveResizeCursorLocation: CGPoint? = nil

    // MARK: - Tracks & Chapters
    @Published public var audioTracks: [TrackItem] = []
    @Published public var subtitleTracks: [TrackItem] = []
    @Published public var selectedAudioTrackId: Int = 1
    @Published public var selectedSubtitleTrackId: Int = 0
    public private(set) var isSubtitleDisabledByUser: Bool = false
    private var hasUserManuallySelectedSubtitle: Bool = false
    private var lastSelectedSubtitleTrackId: Int? = nil

    public var hasActiveSoftSubtitleTrack: Bool {
        selectedSubtitleTrackId > 0 && !subtitleTracks.isEmpty
    }

    public var isActiveSubtitleBitmapBased: Bool {
        guard hasActiveSoftSubtitleTrack else { return false }
        if subtitleModel.parts.contains(where: { $0.image != nil && $0.canvasSize == nil }) {
            return true
        }
        if let active = subtitleTracks.first(where: { $0.id == selectedSubtitleTrackId }) {
            let desc = (active.codec + " " + active.displayName).lowercased()
            return desc.contains("pgs") || desc.contains("hdmv") || desc.contains("dvd") || desc.contains("vobsub") || desc.contains("xsub") || desc.contains(".sup")
        }
        return false
    }
    @Published public var chapters: [ChapterItem] = []

    // MARK: - HDR, Color & Picture Controls
    @Published public var isHDRContent: Bool = false
    @Published public var isHDREnabled: Bool = false
    @Published public var isHardwareDynamicVisionActive: Bool = false
    @Published public var isDolbyVision: Bool = false
    @Published public var hdrFormatString: String = ""
    @Published public var enhanceTrialRemainingSeconds: Int? = nil
    @Published public var isEnhanceTrialCountdownVisible: Bool = false
    @Published public var isEnhanceTrialUpsellVisible: Bool = false
    @Published public var shouldHideFormatBadgesForEnhanceTrial: Bool = false
    @Published public var isLaunchCeremonyActive: Bool = false
    @Published public var speed: Double = 1.0

    // MARK: - Delays & Scales
    @Published public var audioDelay: Double = 0.0
    @Published public var subtitleDelay: Double = 0.0 {
        didSet {
            subtitleModel.subtitleDelay = subtitleDelay
            subtitleModel.updateActiveSubtitles()
        }
    }
    @Published public var subtitleScale: Double = 1.0 {
        didSet {
            subtitleModel.subtitleScale = subtitleScale
            subtitleModel.updateActiveSubtitles()
        }
    }
    @Published public var subtitleVerticalOffset: Double = AppSettings.shared.subtitleVerticalOffset {
        didSet {
            let clamped = max(-1.0, min(1.0, subtitleVerticalOffset))
            if clamped != subtitleVerticalOffset {
                subtitleVerticalOffset = clamped
                return
            }
            AppSettings.shared.subtitleVerticalOffset = clamped
        }
    }
    @Published public var isAdjustingSubtitlePosition: Bool = false
    @Published public var isFastForwarding2x: Bool = false
    @Published public var isVolumeHUDVisible: Bool = false
    @Published public var isSubtitlePopoverVisible: Bool = false
    private var volumeHideTask: Task<Void, Never>? = nil

    // MARK: - Window & Environment
    public weak var hostWindow: NSWindow?

    // MARK: - External Callbacks
    public var onProgressUpdate: ((String, Double, Double) -> Void)?
    public var onPlaybackEndedNaturally: (() -> Void)?
    public var onFileLoadedFromDrop: ((String) -> Void)?
    public var onFilesDropped: (([String]) -> Void)?
    public var onEscapePressed: (() -> Void)?
    public var onNextTrackRequested: (@MainActor () -> Void)?
    public var onPreviousTrackRequested: (@MainActor () -> Void)?
    public var onPlayRequestedWhenIdle: (@MainActor () -> Void)?

    // MARK: - Underlying SilkPlayer Engine
    public private(set) var playerLayer: SilkPlayerLayer?
    public let options = SilkPlayerOptions()
    public let subtitleModel = SubtitleModel()
    weak var renderContainer: MetalPlayerContainerView?
    private var hudAutoHideTimer: Timer?
    private var osdDismissTimer: Timer?
    private var enhanceUpsellDismissTask: Task<Void, Never>? = nil
    private var enhanceBadgeRestoreTask: Task<Void, Never>? = nil
    private var pre2xSpeed: Double = 1.0
    private var hasHandledNaturalEOF: Bool = false
    private var shouldAutoPlayOnReady: Bool = true

    // MARK: - Decoupled Real-time Audio Rhythm Metering
    public let audioRhythm = PlayerAudioRhythm()
    public var audioRhythmLevels: [CGFloat] {
        get { audioRhythm.levels }
        set {
            if audioRhythm.levels != newValue {
                audioRhythm.levels = newValue
            }
        }
    }
    private var audioRhythmTimer: Timer?

    // MARK: - Power Assertion & Sleep Management
    private var playbackActivity: NSObjectProtocol? = nil
    internal var hasActivePlaybackAssertion: Bool { playbackActivity != nil }
    private var sleepObserver: NSObjectProtocol? = nil
    private var wakeObserver: NSObjectProtocol? = nil

    private func setupSleepObservation() {
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.isPlaying else { return }
                self.pause()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.releasePlaybackActivity()
            }
        }
    }

    private func acquirePlaybackActivity() {
        releasePlaybackActivity()
        if isAudioOnly {
            playbackActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleSystemSleepDisabled, .userInitiated],
                reason: "SilkPlayer Audio Playback"
            )
        } else {
            playbackActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .userInitiated],
                reason: "SilkPlayer Video Playback"
            )
        }
    }

    private func releasePlaybackActivity() {
        if let activity = playbackActivity {
            ProcessInfo.processInfo.endActivity(activity)
            playbackActivity = nil
        }
    }

    // MARK: - Initialization & Teardown
    override public init() {
        super.init()
        let settings = AppSettings.shared
        if settings.rememberVolume {
            self.volume = settings.savedVolume
        } else {
            self.volume = 100.0
        }
        self.subtitleScale = settings.defaultSubtitleScale
        self.subtitleModel.subtitleScale = settings.defaultSubtitleScale
        setupOptions()
        setupSleepObservation()
        subtitleModel.onExternalSubtitlesLoaded = { [weak self] in
            self?.refreshTracks()
        }
        resetHUDAutoHideTimer()
    }

    deinit {
        MainActor.assumeIsolated {
            destroy()
        }
    }

    private func setupOptions() {
        // Industry-standard hardware decode pipeline with zero-copy Metal presentation
        options.hardwareDecode = true
        options.asynchronousDecompression = true // Hardware asynchronous decode pipeline delivers frames ahead of V-Sync
        options.isAccurateSeek = true // Universal Accurate Seek: Perfectly aligns presentation with timeline previews & eliminates relative drift
        options.preferredForwardBufferDuration = 0.8 // Universal Agile Stream Cache (Immediate start & low memory pressure)
        options.maxBufferDuration = 2.0 // Compact bounded cache cap across all formats
        options.videoAdaptable = false
        options.autoRotate = true
        options.autoSelectEmbedSubtitle = true
        options.isSeekImageSubtitle = true
        options.display = .plane
    }

    // MARK: - Render Container Integration
    public func attachRenderContainer(_ container: MetalPlayerContainerView) {
        self.renderContainer = container
        if let view = playerLayer?.player.view {
            if view.superview !== container {
                view.removeFromSuperview()
                view.autoresizingMask = []
                container.addSubview(view, positioned: .below, relativeTo: nil)
            }
            container.applyRenderViewLayout()
        }
    }

    // MARK: - Audio Crossfade Handler (歌曲切换淡出淡入)
    private var fadeTask: Task<Void, Never>?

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

    private func startLiveElapsedClock() {
        guard isLiveStream, liveClockAnchorDate == nil else { return }
        liveClockAnchorDate = Date()
    }

    private func pauseLiveElapsedClock() {
        if let anchor = liveClockAnchorDate {
            accumulatedLiveSeconds += max(0.0, Date().timeIntervalSince(anchor))
            liveClockAnchorDate = nil
        }
        liveElapsedSeconds = accumulatedLiveSeconds
    }

    private func refreshLiveElapsedClock() {
        guard isLiveStream else { return }
        let liveTotal = accumulatedLiveSeconds + (liveClockAnchorDate.map { max(0.0, Date().timeIntervalSince($0)) } ?? 0.0)
        if abs(liveTotal - liveElapsedSeconds) >= 0.45 {
            liveElapsedSeconds = liveTotal
        }
    }

    private func resetLiveElapsedClock() {
        liveClockAnchorDate = nil
        accumulatedLiveSeconds = 0.0
        liveElapsedSeconds = 0.0
    }

    // MARK: - Playback Lifecycle
    public func loadFile(
        path: String,
        startTime: Double = 0.0,
        autoPlay: Bool? = nil,
        fadeInOnStart: Bool = false,
        streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions(),
        titleOverride: String? = nil
    ) {
        let resolvedURL: URL
        if path.contains("://") {
            resolvedURL = URL(string: path) ?? URL(fileURLWithPath: path)
        } else {
            resolvedURL = URL(fileURLWithPath: path)
        }

        let isRemoteStream = MediaFileClassifier.isNetworkStreamPath(path) && !resolvedURL.isFileURL
        if isRemoteStream && !SilkProLicenseEngine.shared.isProActive {
            stop(resetUI: false, preserveAudioMode: false)
            self.playbackState = .error
            self.isPlaying = false
            self.statusMessage = L10n.localized("silk.app.ui.network_stream_playback_requires_silk_07b68c", defaultValue: "Network stream playback requires SilkPlayer Pro.")
            return
        }

        let isIncomingAudio = isRemoteStream ? false : (MediaFileClassifier.classify(url: resolvedURL) == .audio)
        stop(resetUI: false, preserveAudioMode: isIncomingAudio)

        self.currentStreamOptions = streamOptions
        self.currentFilePath = path
        self.didPersistPositiveDurationForCurrentFile = false
        self.lastPlaylistDurationReported = 0.0
        self.isSubtitleDisabledByUser = AppSettings.shared.isSubtitleDisabled(forPath: path)
        self.hasUserManuallySelectedSubtitle = false
        self.lastSelectedSubtitleTrackId = nil
        let isLikelyLive = streamOptions.isLiveHint || (isRemoteStream && MediaFileClassifier.isLikelyLiveStreamURL(resolvedURL))
        if !isLikelyLive {
            onCancelLiveFailover?()
            currentLiveChannel = nil
            currentLiveStream = nil
            liveChannelsContext = []
            isQuickChannelDockVisible = false
            isHoveringQuickChannelDock = false
            renderContainer?.clearTailFrameImmediately()
        }
        if !isLikelyLive {
            SilkThumbnailEngine.shared.prepare(for: path, sessionID: thumbnailSessionID, streamOptions: streamOptions)
        }

        let rawLastComponent = resolvedURL.deletingPathExtension().lastPathComponent
        let defaultTitle = (!rawLastComponent.isEmpty && rawLastComponent != "/")
            ? rawLastComponent
            : (resolvedURL.host ?? path)
        let cleanedOverride = titleOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = (cleanedOverride?.isEmpty == false) ? cleanedOverride! : defaultTitle
        let effectiveStartTime = (isLikelyLive || isRemoteStream) ? 0.0 : startTime

        self.mediaTitle = displayTitle
        self.statusMessage = L10n.localizedFormat("silk.app.fmt.loading_title", defaultFormat: "Loading %@...", mediaTitle)
        self.hostWindow?.title = mediaTitle
        self.playbackState = .loading
        self.currentTime = effectiveStartTime
        self.cachedDuration = 0.0
        self.duration = 0.0
        self.isRemoteStream = isRemoteStream
        self.networkDownloadBytesPerSecond = 0.0
        self.lastBufferTelemetryPublishTime = 0.0
        self.isLoaded = false
        self.isLiveStream = isLikelyLive
        self.isSeekable = !isLikelyLive
        if isRemoteStream {
            beginRemoteBufferingOverlayIfNeeded()
        }
        resetLiveElapsedClock()
        self.isAudioOnly = isIncomingAudio
        if !isIncomingAudio {
            self.artworkImage = nil
            if let window = self.hostWindow ?? NSApp.keyWindow {
                restoreStandardWindowChrome(on: window)
                if let sf = (window.screen ?? NSScreen.main)?.visibleFrame {
                    window.maxSize = sf.size
                    window.contentMaxSize = sf.size
                }
            }
        } else {
            self.isPlaylistDrawerVisible = false
            applyAudioWindowGeometry(animated: false)
        }

        options.startPlayTime = effectiveStartTime
        self.pendingSeekTarget = effectiveStartTime > 0 ? effectiveStartTime : nil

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
        // Apply initial volume & rate (starts at 0.0 when fadeInOnStart is active)
        newLayer.player.playbackVolume = fadeInOnStart ? 0.0 : targetVolume
        newLayer.player.isMuted = self.isMuted
        newLayer.player.playbackRate = Float(self.speed)
        newLayer.isSpatialAudioEnabled = AppSettings.shared.spatialAudioEnabled
        newLayer.isBitstreamPassthroughEnabled = AppSettings.shared.bitstreamPassthroughEnabled
        newLayer.isAmbientLetterboxEnabled = AppSettings.shared.ambientLetterboxFill && SilkProLicenseEngine.shared.isProActive
        newLayer.isHardwareDynamicVisionEnabled = AppSettings.shared.hardwareDynamicVisionEnabled && SilkProLicenseEngine.shared.isProActive
        newLayer.isAudioRhythmMonitoringEnabled = self.isAudioOnly

        self.subtitleModel.url = resolvedURL

        let shouldAutoPlay = autoPlay ?? AppSettings.shared.autoPlayOnLoad
        self.shouldAutoPlayOnReady = shouldAutoPlay
        self.hasHandledNaturalEOF = false

        // Open media file asynchronously (0ms MainActor freeze, zero beachball)
        newLayer.openAsync(url: resolvedURL, streamOptions: streamOptions, autoPlay: shouldAutoPlay) { [weak self, weak newLayer] success in
            guard let self = self, let layer = newLayer, self.playerLayer === layer else { return }
            guard success else {
                self.liveTailFrameFallbackTask?.cancel()
                self.liveTailFrameFallbackTask = nil
                self.renderContainer?.unfreezeTailFrame(animated: true)
                self.endRemoteBufferingOverlay()
                self.playbackState = .error
                self.isPlaying = false
                self.releasePlaybackActivity()
                self.statusMessage = isRemoteStream
                    ? L10n.localized("silk.app.ui.unable_to_connect_to_the_network_stre_53274c", defaultValue: "Unable to connect to the network stream. Please check the URL or network connection.")
                    : "Failed to load media"
                return
            }
            self.isLiveStream = layer.isLiveStream
            self.isSeekable = layer.isSeekable
            if layer.isLiveStream {
                self.duration = 0.0
                self.cachedDuration = 0.0
                self.pendingSeekTarget = nil
            }
            if self.isHDREnabled && SilkProLicenseEngine.shared.isProActive {
                layer.setQualityEnhancementEnabled(true, animated: false)
            } else if !SilkProLicenseEngine.shared.isProActive && self.isHDREnabled {
                self.isHDREnabled = false
            }
            if shouldAutoPlay {
                layer.play()
                self.isPlaying = true
                self.playbackState = .playing
                if layer.isLiveStream {
                    self.startLiveElapsedClock()
                }
                self.acquirePlaybackActivity()
                if fadeInOnStart {
                    self.performFadeIn(targetVolume: targetVolume, duration: 0.22)
                }

                // Format association prompt (skip for remote streams and live channels)
                self.defaultPlayerPromptTask?.cancel()
                self.defaultPlayerPromptTask = nil
                if !isRemoteStream && !layer.isLiveStream {
                    self.defaultPlayerPromptTask = Task { @MainActor [weak self, weak layer] in
                        try? await Task.sleep(nanoseconds: 600_000_000)
                        guard !Task.isCancelled,
                              let self,
                              let layer,
                              self.playerLayer === layer,
                              self.isPlaying,
                              self.playbackState == .playing,
                              !self.isLiveStream,
                              let window = self.hostWindow,
                              window.isVisible else { return }
                        self.defaultPlayerPromptTask = nil
                        DefaultPlayerPromptService.shared.checkAndPromptIfNeeded(for: resolvedURL, in: window)
                    }
                }
            } else {
                layer.pause()
                self.isPlaying = false
                self.playbackState = .paused
                self.releasePlaybackActivity()
            }
        }
    }

    public func play() {
        cancelPausedIdleTrim()
        guard let layer = playerLayer else { return }
        layer.play()
        isPlaying = true
        playbackState = .playing
        if isLiveStream {
            startLiveElapsedClock()
        }
        acquirePlaybackActivity()
        resetHUDAutoHideTimer()
        startAudioRhythmMonitoring()
    }

    public func pause() {
        guard let layer = playerLayer else { return }
        layer.pause()
        isPlaying = false
        playbackState = .paused
        if isLiveStream {
            pauseLiveElapsedClock()
        }
        releasePlaybackActivity()
        isHUDVisible = true
        hudAutoHideTimer?.invalidate()
        stopAudioRhythmMonitoring()
        defaultPlayerPromptTask?.cancel()
        defaultPlayerPromptTask = nil
        thumbnailPrewarmTask?.cancel()
        thumbnailPrewarmTask = nil
        if !isLiveStream, let path = currentFilePath, currentTime > 0 {
            onProgressUpdate?(path, currentTime, duration)
        }
        if !isLiveStream {
            schedulePausedIdleTrim()
        }
    }

    public func togglePlayPause() {
        if playbackState == .ended {
            replay()
            if !isAudioOnly {
                showOSD(.playPause(isPlaying: true))
            }
            return
        }
        if !isLoaded {
            onPlayRequestedWhenIdle?()
            return
        }
        if isPlaying {
            pause()
            if !isAudioOnly {
                showOSD(.playPause(isPlaying: false))
            }
        } else {
            play()
            if !isAudioOnly {
                showOSD(.playPause(isPlaying: true))
            }
        }
    }

    public func stop() {
        stop(resetUI: true)
    }

    public func stop(resetUI: Bool, preserveAudioMode: Bool = false, recordProgress: Bool = true) {
        cancelPausedIdleTrim()
        endRemoteBufferingOverlay()
        lastPlaylistDurationReported = 0.0
        releasePlaybackActivity()
        stopAudioRhythmMonitoring()
        defaultPlayerPromptTask?.cancel()
        defaultPlayerPromptTask = nil
        thumbnailPrewarmTask?.cancel()
        thumbnailPrewarmTask = nil
        if recordProgress, !isLiveStream, let path = currentFilePath, currentTime > 0 {
            onProgressUpdate?(path, currentTime, duration)
        }
        resetLiveElapsedClock()
        // Purge subtitle bitmap and thumbnail engine cache before closing engine so close() trims all freed memory together.
        SubtitleImageCache.shared.clear()
        SilkThumbnailEngine.shared.reset(forSession: thumbnailSessionID)

        let hadLayer = (playerLayer != nil)
        if let layer = playerLayer {
            layer.delegate = nil
            layer.player.view?.removeFromSuperview()
            layer.pause()
            layer.stop()
            layer.close()
            playerLayer = nil
        }
        if !hadLayer {
            DispatchQueue.global(qos: .utility).async {
                PlayerCore.trimMemoryFootprint()
            }
        }
        if resetUI {
            cancelPendingLiveSwitch()
            liveTailFrameFallbackTask?.cancel()
            liveTailFrameFallbackTask = nil
            currentLiveChannel = nil
            currentLiveStream = nil
            liveChannelsContext = []
            if let container = self.renderContainer {
                container.clearTailFrameImmediately()
                for subview in container.subviews {
                    subview.removeFromSuperview()
                }
            }
        }
        isPlaying = false
        isLoaded = false
        isLiveStream = false
        isSeekable = true
        playbackState = .idle
        if !preserveAudioMode {
            isAudioOnly = false
        }
        artworkImage = nil
        mediaTitle = ""
        audioRhythmLevels = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
        currentTime = 0.0
        duration = 0.0
        cachedDuration = 0.0
        isRemoteStream = false
        networkDownloadBytesPerSecond = 0.0
        lastBufferTelemetryPublishTime = 0.0
        subtitleModel.url = nil
        subtitleModel.selectedSubtitleInfo = nil
        subtitleModel.fontAttachments.removeAll()
        subtitleModel.parts.removeAll()
        isSubtitleDisabledByUser = false
        lastSelectedSubtitleTrackId = nil
        audioTracks.removeAll()
        subtitleTracks.removeAll()
        chapters.removeAll()
        mediaTelemetry = SilkMediaTelemetrySnapshot()
        currentFilePath = nil
        if resetUI {
            isPlaylistDrawerVisible = false
            isInspectorVisible = false
        }
        isLiveResizing = false
        liveResizeSize = .zero
        liveResizeCursorLocation = nil
        hasAppliedInitialWindowSize = false
        isDolbyVision = false
        isHDRContent = false
        isHardwareDynamicVisionActive = false
        isLaunchCeremonyActive = false
        hdrFormatString = "SDR (BT.709)"
        resetEnhanceTrialHUDState()
        if !SilkProLicenseEngine.shared.isProActive {
            isHDREnabled = false
        }
        self.transform = VideoTransform()
        self.videoRotation = 0
        self.videoWidth = 0
        self.videoHeight = 0
        self.displayVideoWidth = 0
        self.displayVideoHeight = 0
        self.lastLandscapeContentSize = nil
        self.lastPortraitContentSize = nil

        if resetUI, let window = hostWindow ?? NSApp?.keyWindow {
            window.title = "SilkPlayer"
            restoreStandardWindowChrome(on: window)
            window.contentAspectRatio = .zero
            window.aspectRatio = .zero
            window.resizeIncrements = NSSize(width: 1, height: 1)
            window.contentResizeIncrements = NSSize(width: 1, height: 1)
            let emptyMin = NSSize(width: 640, height: 360)
            window.minSize = emptyMin
            window.contentMinSize = emptyMin
            let screenSize = (window.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1920, height: 1080)
            window.maxSize = screenSize
            window.contentMaxSize = screenSize
        }
    }

    // MARK: - Memory Optimization & Trim
    public func trimMemoryForMemoryPressure() {
        SubtitleImageCache.shared.clear()
        SilkThumbnailEngine.shared.trimMemory()
        playerLayer?.trimTransientMemory(keepPacketQueue: true)
    }

    private func schedulePausedIdleTrim() {
        cancelPausedIdleTrim()
        pausedIdleTrimTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.pausedIdleTrimNanoseconds)
            guard !Task.isCancelled, let self, !self.isPlaying, self.playbackState == .paused, !self.isScrubbing else { return }
            self.playerLayer?.trimTransientMemory(keepPacketQueue: true)
            SilkThumbnailEngine.shared.trimMemory()
            SubtitleImageCache.shared.clear()
        }
    }

    private func cancelPausedIdleTrim() {
        pausedIdleTrimTask?.cancel()
        pausedIdleTrimTask = nil
    }

    public nonisolated static func trimMemoryFootprint() {
        #if canImport(Darwin)
        var count: UInt32 = 0
        var zones: UnsafeMutablePointer<vm_address_t>? = nil
        if malloc_get_all_zones(mach_task_self_, nil, &zones, &count) == KERN_SUCCESS, let z = zones {
            for i in 0..<Int(count) {
                if let ptr = UnsafeMutableRawPointer(bitPattern: UInt(z[i])) {
                    let zone = ptr.assumingMemoryBound(to: malloc_zone_t.self)
                    malloc_zone_pressure_relief(zone, 0)
                }
            }
        } else {
            malloc_zone_pressure_relief(nil, 0)
        }
        #endif
    }

    public func replay() {
        cancelPausedIdleTrim()
        guard !isLiveStream, let layer = playerLayer else { return }
        hasHandledNaturalEOF = false
        cumulativeSeekOffset = 0.0
        currentTime = 0.0
        pendingSeekTarget = 0.0
        isPlaying = true
        playbackState = .playing
        layer.play()
        layer.requestSeek(time: 0.0, exact: true)
        _ = subtitleModel.subtitle(currentTime: 0.0)
        acquirePlaybackActivity()
        resetHUDAutoHideTimer()
        startAudioRhythmMonitoring()
    }

    // MARK: - Seeking & Scrubbing
    private var pendingSeekTarget: Double? = nil
    private var pendingSeekTolerance: Double = 0.6
    private var stepSeekDebounceTask: Task<Void, Never>? = nil
    private var cumulativeSeekOffset: Double = 0.0

    public func seek(to seconds: TimeInterval, exact: Bool = true) {
        performSeek(to: seconds, exact: exact, notifyActivity: true)
    }

    private func performSeek(to seconds: TimeInterval, exact: Bool, notifyActivity: Bool) {
        cancelPausedIdleTrim()
        stepSeekDebounceTask?.cancel()
        stepSeekDebounceTask = nil
        guard !isLiveStream && isSeekable, let layer = playerLayer else { return }
        let clamped = max(0.0, min(duration > 0 ? duration : seconds, seconds))
        self.pendingSeekTarget = clamped
        self.currentTime = clamped
        if exact {
            layer.seek(time: clamped, autoPlay: isPlaying, completion: { _ in })
        } else {
            layer.requestSeek(time: clamped, exact: false)
            if isPlaying {
                layer.play()
            }
        }
        _ = self.subtitleModel.subtitle(currentTime: clamped)
        if let path = currentFilePath, clamped > 0 {
            onProgressUpdate?(path, clamped, duration)
        }
        if notifyActivity {
            cumulativeSeekOffset = 0.0
            reportUserActivity()
        }
    }

    public func step(seconds: Double) {
        guard !isLiveStream && isSeekable, duration > 0 else { return }
        let base = pendingSeekTarget ?? currentTime
        let target = max(0.0, min(duration, base + seconds))
        let isMicroStep = abs(seconds) < 3.0
        self.pendingSeekTolerance = isMicroStep ? min(0.25, max(0.03, abs(seconds) * 0.35)) : 0.6
        self.pendingSeekTarget = target
        self.currentTime = target
        if case .seek(_, _, _, let isFrameStep) = activeOSD, !isFrameStep {
            cumulativeSeekOffset += seconds
        } else {
            cumulativeSeekOffset = seconds
        }
        let displayOffset = cumulativeSeekOffset
        _ = self.subtitleModel.subtitle(currentTime: target)
        showSeekOSD(targetTime: target, offset: displayOffset, duration: duration, isFrameStep: false)
        // Proposal 071: Only refresh HUD auto-hide countdown when HUD is already visible.
        if isHUDVisible {
            reportUserActivity()
        }
        stepSeekDebounceTask?.cancel()
        stepSeekDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 110_000_000)
            guard !Task.isCancelled, let self = self else { return }
            self.performSeek(to: target, exact: true, notifyActivity: false)
        }
    }

    public func stepFrame(forward: Bool) {
        guard !isLiveStream else { return }
        cancelPausedIdleTrim()
        if isPlaying {
            pause()
        }
        playerLayer?.player.stepFrame(forward: forward)
        let fps = (playerLayer?.player.nominalFrameRate ?? 0) > 0 ? Double(playerLayer!.player.nominalFrameRate) : 24.0
        let delta = forward ? (1.0 / fps) : (-1.0 / fps)
        let newEstimatedTime = max(0.0, min(duration, currentTime + delta))
        self.currentTime = newEstimatedTime
        showSeekOSD(targetTime: newEstimatedTime, offset: delta, duration: duration, isFrameStep: true)
        reportUserActivity()
    }


    public func startScrubbing() {
        cancelPausedIdleTrim()
        cumulativeSeekOffset = 0.0
        guard !isLiveStream && isSeekable else { return }
        isScrubbing = true
        scrubTime = currentTime
        wasPlayingBeforeScrub = isPlaying
        SilkThumbnailEngine.shared.setScrubbing(true, videoWidth: max(videoWidth, displayVideoWidth))
        if isPlaying {
            playerLayer?.pause()
        }
        reportUserActivity()
    }

    private var lastScrubSeekTime: CFTimeInterval = 0

    public func updateScrubbing(to time: Double) {
        guard !isLiveStream && isSeekable else { return }
        isScrubbing = true
        let clamped = max(0.0, min(duration > 0 ? duration : time, time))
        scrubTime = clamped
        self.currentTime = clamped

        let now = CACurrentMediaTime()
        let scrubInterval: CFTimeInterval = (playerLayer?.isRemoteSource == true) ? 0.130 : 0.050
        if (now - lastScrubSeekTime) >= scrubInterval {
            lastScrubSeekTime = now
            playerLayer?.requestSeek(time: clamped, exact: false)
        }
        _ = self.subtitleModel.subtitle(currentTime: clamped)
        reportUserActivity()
    }

    public func finishScrubbing(to time: Double) {
        guard !isLiveStream && isSeekable else {
            isScrubbing = false
            return
        }
        isScrubbing = false
        SilkThumbnailEngine.shared.setScrubbing(false, videoWidth: max(videoWidth, displayVideoWidth))
        let clamped = max(0.0, min(duration > 0 ? duration : time, time))
        scrubTime = clamped
        self.currentTime = clamped
        lastScrubSeekTime = 0
        if wasPlayingBeforeScrub {
            // Transition engine to playing BEFORE exact seek so demuxQueue hands pre-roll off to videoQueue
            playerLayer?.play()
            isPlaying = true
            playbackState = .playing
            resetHUDAutoHideTimer()
            startAudioRhythmMonitoring()
        }
        playerLayer?.requestSeek(time: clamped, exact: true)
        _ = self.subtitleModel.subtitle(currentTime: clamped)
        if let path = currentFilePath, clamped > 0 {
            onProgressUpdate?(path, clamped, duration)
        }
        reportUserActivity()
    }

    // MARK: - Volume & Audio
    public func setVolume(_ val: Double, maxLimit: Double = AppSettings.shared.maxVolumeLimit, showOSD: Bool = true) {
        let clamped = max(0.0, min(maxLimit, val))
        self.volume = clamped
        if AppSettings.shared.rememberVolume {
            AppSettings.shared.savedVolume = min(clamped, 100.0)
        }
        if isMuted && clamped > 0 {
            isMuted = false
        }
        playerLayer?.player.playbackVolume = Float(clamped / 100.0)
        playerLayer?.player.isMuted = isMuted

        if showOSD {
            showVolumeOSD()
        }
    }

    public func adjustVolume(by delta: Double = 10.0) {
        let limit = isAudioOnly ? 100.0 : AppSettings.shared.maxVolumeLimit
        setVolume(volume + delta, maxLimit: limit, showOSD: true)
    }

    public func handleScrollWheelVolume(deltaY: Double) {
        let step = deltaY * 5.0
        adjustVolume(by: step)
    }

    public func toggleMute() {
        isMuted.toggle()
        playerLayer?.player.isMuted = isMuted
        showVolumeOSD()
    }

    // MARK: - Speed Controls
    public func setSpeed(_ targetSpeed: Double) {
        guard !isLiveStream else { return }
        let clamped = max(0.25, min(4.0, targetSpeed))
        self.speed = clamped
        playerLayer?.player.playbackRate = Float(clamped)
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.speed_name", defaultValue: "Speed"), value: String(format: "%.2fx", clamped)))
    }

    public func startFastForward2x() {
        guard !isLiveStream && isSeekable else { return }
        guard !isFastForwarding2x else { return }
        pre2xSpeed = speed
        isFastForwarding2x = true
        playerLayer?.player.playbackRate = 2.0
        showOSD(.pictureAdjustment(name: L10n.menuPlayback, value: L10n.localized("silk.osd.fast_forward_2x", defaultValue: "2.0x Fast Forward")))
    }

    public func stopFastForward2x() {
        guard isFastForwarding2x else { return }
        isFastForwarding2x = false
        playerLayer?.player.playbackRate = Float(pre2xSpeed)
        showOSD(.pictureAdjustment(name: L10n.menuPlayback, value: String(format: "%.2fx", pre2xSpeed)))
    }

    // MARK: - Track Management
    public func setAudioTrack(id: Int, notifyOSD: Bool = false) {
        guard let player = playerLayer?.player else { return }
        let tracks = player.tracks(mediaType: .audio)
        if let target = tracks.first(where: { $0.trackID == Int32(id) }) {
            player.select(track: target)
            selectedAudioTrackId = id
            refreshTracks()
            if notifyOSD {
                showOSD(.track(type: "audio", title: target.name))
            }
        }
    }

    public func cycleAudioTrack() {
        guard !audioTracks.isEmpty else { return }
        let currentIndex = audioTracks.firstIndex(where: { $0.id == selectedAudioTrackId }) ?? 0
        let nextIndex = (currentIndex + 1) % audioTracks.count
        setAudioTrack(id: audioTracks[nextIndex].id, notifyOSD: true)
    }

    public func setSubtitleTrack(id: Int, notifyOSD: Bool = false) {
        let player = playerLayer?.player
        let tracks = player?.tracks(mediaType: .subtitle) ?? []
        if id == 0 {
            SilkStabilityDiagnostics.shared.log(
                "SUB",
                "setSubtitleTrack id=0 (off) time=\(String(format: "%.2f", currentTime))"
            )
            // Disable subtitles and remember per-file preference
            isSubtitleDisabledByUser = true
            hasUserManuallySelectedSubtitle = true
            if let path = currentFilePath {
                AppSettings.shared.setSubtitleDisabled(true, forPath: path)
            }
            subtitleModel.selectedSubtitleInfo = nil
            subtitleModel.parts.removeAll()
            player?.deselectTrack(mediaType: .subtitle)
            for track in tracks {
                track.isEnabled = false
            }
            selectedSubtitleTrackId = 0
            refreshTracks()
            if notifyOSD {
                showOSD(.track(type: "sub", title: L10n.subtitleStateOff))
            }
            return
        }

        isSubtitleDisabledByUser = false
        hasUserManuallySelectedSubtitle = true
        lastSelectedSubtitleTrackId = id
        if let path = currentFilePath {
            AppSettings.shared.setSubtitleDisabled(false, forPath: path)
        }
        if !subtitleModel.subtitleInfos.isEmpty {
            let targetIdx = id - 1
            guard targetIdx >= 0 && targetIdx < subtitleModel.subtitleInfos.count else { return }
            let targetInfo = subtitleModel.subtitleInfos[targetIdx]
            SilkStabilityDiagnostics.shared.log(
                "SUB",
                "setSubtitleTrack id=\(id) subID=\(targetInfo.subtitleID) name=\(targetInfo.name) isTrack=\(targetInfo is any MediaPlayerTrack) infos=\(subtitleModel.subtitleInfos.count) time=\(String(format: "%.2f", currentTime))"
            )
            subtitleModel.parts.removeAll()
            subtitleModel.selectedSubtitleInfo = targetInfo
            _ = subtitleModel.subtitle(currentTime: currentTime)
            if let mediaTrack = targetInfo as? (any MediaPlayerTrack) {
                player?.select(track: mediaTrack) { [weak self] in
                    guard let self else { return }
                    self.subtitleModel.objectWillChange.send()
                    _ = self.subtitleModel.subtitle(currentTime: self.currentTime)
                }
            } else if let matched = tracks.first(where: { String($0.trackID) == targetInfo.subtitleID }) {
                player?.select(track: matched)
            }
            selectedSubtitleTrackId = id
            refreshTracks(syncSubtitleSelection: false)
            if notifyOSD {
                let name = targetInfo.name.isEmpty ? "\(L10n.subtitles) #\(id)" : targetInfo.name
                showOSD(.track(type: "sub", title: name))
            }
        } else {
            if let target = tracks.first(where: { $0.trackID == Int32(id) }) {
                SilkStabilityDiagnostics.shared.log(
                    "SUB",
                    "setSubtitleTrack fallback id=\(id) trackID=\(target.trackID) name=\(target.name) time=\(String(format: "%.2f", currentTime))"
                )
                player?.select(track: target)
                selectedSubtitleTrackId = id
                refreshTracks(syncSubtitleSelection: false)
                if notifyOSD {
                    showOSD(.track(type: "sub", title: target.name))
                }
            }
        }
    }

    public func enableSubtitles(notifyOSD: Bool = false) {
        guard !subtitleTracks.isEmpty else {
            if notifyOSD {
                showOSD(.track(type: "sub", title: L10n.subtitleStateNone))
            }
            return
        }
        if let prevId = lastSelectedSubtitleTrackId,
           subtitleTracks.contains(where: { $0.id == prevId }) {
            setSubtitleTrack(id: prevId, notifyOSD: notifyOSD)
            return
        }
        if !subtitleModel.subtitleInfos.isEmpty,
           let preferred = Self.selectPreferredSubtitleTrack(from: subtitleModel.subtitleInfos),
           let idx = subtitleModel.subtitleInfos.firstIndex(where: { $0 === preferred }) {
            setSubtitleTrack(id: idx + 1, notifyOSD: notifyOSD)
            return
        }
        if let first = subtitleTracks.first {
            setSubtitleTrack(id: first.id, notifyOSD: notifyOSD)
        }
    }

    public func cycleSubtitleTrack() {
        guard !subtitleTracks.isEmpty else {
            showOSD(.track(type: "sub", title: L10n.subtitleStateNone))
            return
        }
        let allOptions = [0] + subtitleTracks.map { $0.id }
        guard let currentIndex = allOptions.firstIndex(of: selectedSubtitleTrackId) else { return }
        let nextIndex = (currentIndex + 1) % allOptions.count
        setSubtitleTrack(id: allOptions[nextIndex], notifyOSD: true)
    }

    public func addSubtitle(path: String) {
        isSubtitleDisabledByUser = false
        hasUserManuallySelectedSubtitle = true
        if let mediaPath = currentFilePath {
            AppSettings.shared.setSubtitleDisabled(false, forPath: mediaPath)
        }
        let subURL = URL(fileURLWithPath: path)
        let info = URLSubtitleInfo(url: subURL)
        subtitleModel.addSubtitle(info: info)
        subtitleModel.selectedSubtitleInfo = info
        refreshTracks()
        if selectedSubtitleTrackId > 0 {
            lastSelectedSubtitleTrackId = selectedSubtitleTrackId
        }
        showOSD(.track(type: "sub_added", title: subURL.lastPathComponent))
    }

    public func openSubtitleDialog() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [
            "srt", "ass", "ssa", "vtt", "sub", "sup", "smi", "lrc"
        ].compactMap { .init(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url {
            addSubtitle(path: url.path)
        }
    }

    // MARK: - Smart Subtitle Track Selection

    private struct ClassifiedSubtitleCandidate {
        let index: Int
        let info: SubtitleInfo
        let langRaw: String
        let nameRaw: String
        let langTokens: Set<String>
        let nameTokens: Set<String>
        let isCommentary: Bool
        let isForced: Bool
    }

    private static func subtitleTokens(from text: String) -> Set<String> {
        let separators = CharacterSet(charactersIn: " \t\n\r.,_-[](){}|/:;&·+~")
        return Set(text.lowercased().components(separatedBy: separators).filter { !$0.isEmpty })
    }

    private static func classifySubtitleCandidate(index: Int, info: SubtitleInfo) -> ClassifiedSubtitleCandidate {
        let rawLang = ((info as? MediaPlayerTrack)?.languageCode ?? (info as? FFmpegAssetTrack)?.languageCode ?? info.languageCode ?? "").lowercased()
        let rawName = info.name.lowercased()
        let langTokens = subtitleTokens(from: rawLang)
        let nameTokens = subtitleTokens(from: rawName)

        let commentaryTokens: Set<String> = ["commentary", "comments", "director", "directors"]
        let isCommentary = !nameTokens.isDisjoint(with: commentaryTokens)
            || rawName.contains("导评")
            || rawName.contains("评论")
            || rawName.contains("讲评")
            || rawName.contains("导演解说")
            || rawName.contains("幕后")

        let forcedTokens: Set<String> = ["forced", "force"]
        let isForced = info.isForced
            || !nameTokens.isDisjoint(with: forcedTokens)
            || !langTokens.isDisjoint(with: forcedTokens)
            || rawName.contains("强制")
            || rawName.contains("强迫")

        return ClassifiedSubtitleCandidate(
            index: index,
            info: info,
            langRaw: rawLang,
            nameRaw: rawName,
            langTokens: langTokens,
            nameTokens: nameTokens,
            isCommentary: isCommentary,
            isForced: isForced
        )
    }

    private static func isExplicitSimplifiedChinese(_ c: ClassifiedSubtitleCandidate) -> Bool {
        if c.langRaw.hasPrefix("zh-hans") || c.langRaw.hasPrefix("zh-cn") || c.langRaw.hasPrefix("zh-sg") || c.langRaw == "chs" {
            return true
        }
        if !c.langTokens.isDisjoint(with: ["chs", "sc", "gb", "hans", "cn", "sg"]) {
            return true
        }
        if !c.nameTokens.isDisjoint(with: ["chs", "sc", "gb", "simplified", "简"]) {
            return true
        }
        return c.nameRaw.contains("简体") || c.nameRaw.contains("简中") || c.nameRaw.contains("简英") || c.nameRaw.contains("简日")
    }

    private static func isExplicitTraditionalChinese(_ c: ClassifiedSubtitleCandidate) -> Bool {
        if c.langRaw.hasPrefix("zh-hant") || c.langRaw.hasPrefix("zh-tw") || c.langRaw.hasPrefix("zh-hk") || c.langRaw.hasPrefix("zh-mo") || c.langRaw == "cht" {
            return true
        }
        if !c.langTokens.isDisjoint(with: ["cht", "tc", "big5", "hant", "tw", "hk", "mo"]) {
            return true
        }
        if !c.nameTokens.isDisjoint(with: ["cht", "tc", "big5", "traditional", "繁"]) {
            return true
        }
        return c.nameRaw.contains("繁體") || c.nameRaw.contains("繁体") || c.nameRaw.contains("繁中") || c.nameRaw.contains("繁英") || c.nameRaw.contains("繁日")
    }

    private static func isGenericChinese(_ c: ClassifiedSubtitleCandidate) -> Bool {
        if isExplicitSimplifiedChinese(c) || isExplicitTraditionalChinese(c) {
            return false
        }
        if !c.langTokens.isDisjoint(with: ["zh", "chi", "zho", "cmn", "yue"]) {
            return true
        }
        if !c.nameTokens.isDisjoint(with: ["zh", "chi", "zho", "chinese"]) {
            return true
        }
        return c.nameRaw.contains("中文") || c.nameRaw.contains("国语") || c.nameRaw.contains("普通话") || c.nameRaw.contains("中英") || c.nameRaw.contains("双语")
    }

    private static func matchesLanguageToken(_ token: String, candidate c: ClassifiedSubtitleCandidate) -> Bool {
        let code = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !code.isEmpty else { return false }

        if code == "zh-hans" || code == "zh-cn" || code == "zh-sg" || code == "chs" || code == "sc" || code == "gb" {
            return isExplicitSimplifiedChinese(c)
        }
        if code == "zh-hant" || code == "zh-tw" || code == "zh-hk" || code == "zh-mo" || code == "cht" || code == "tc" || code == "big5" {
            return isExplicitTraditionalChinese(c)
        }
        if code == "zh" || code == "chi" || code == "zho" {
            return isExplicitSimplifiedChinese(c) || isExplicitTraditionalChinese(c) || isGenericChinese(c)
        }

        switch code {
        case "en", "eng":
            return !c.langTokens.isDisjoint(with: ["en", "eng"])
                || !c.nameTokens.isDisjoint(with: ["en", "eng", "english"])
                || c.nameRaw.contains("英文") || c.nameRaw.contains("英语")
        case "ja", "jp", "jpn", "jap":
            return !c.langTokens.isDisjoint(with: ["ja", "jp", "jpn", "jap"])
                || !c.nameTokens.isDisjoint(with: ["ja", "jp", "jpn", "jap", "japanese"])
                || c.nameRaw.contains("日本語") || c.nameRaw.contains("日语") || c.nameRaw.contains("日文")
        case "ko", "kr", "kor":
            return !c.langTokens.isDisjoint(with: ["ko", "kr", "kor"])
                || !c.nameTokens.isDisjoint(with: ["ko", "kr", "kor", "korean"])
                || c.nameRaw.contains("한국어") || c.nameRaw.contains("韩语") || c.nameRaw.contains("韩文")
        case "fr", "fre", "fra":
            return !c.langTokens.isDisjoint(with: ["fr", "fre", "fra"])
                || !c.nameTokens.isDisjoint(with: ["fr", "fre", "fra", "french", "français"])
                || c.nameRaw.contains("法语") || c.nameRaw.contains("法文")
        case "de", "ger", "deu":
            return !c.langTokens.isDisjoint(with: ["de", "ger", "deu"])
                || !c.nameTokens.isDisjoint(with: ["de", "ger", "deu", "german", "deutsch"])
                || c.nameRaw.contains("德语") || c.nameRaw.contains("德文")
        case "es", "spa":
            return !c.langTokens.isDisjoint(with: ["es", "spa"])
                || !c.nameTokens.isDisjoint(with: ["es", "spa", "spanish", "español"])
                || c.nameRaw.contains("西班牙")
        case "it", "ita":
            return !c.langTokens.isDisjoint(with: ["it", "ita"])
                || !c.nameTokens.isDisjoint(with: ["it", "ita", "italian", "italiano"])
                || c.nameRaw.contains("意大利")
        case "pt", "por":
            return !c.langTokens.isDisjoint(with: ["pt", "por"])
                || !c.nameTokens.isDisjoint(with: ["pt", "por", "portuguese", "português"])
                || c.nameRaw.contains("葡萄牙")
        case "ru", "rus":
            return !c.langTokens.isDisjoint(with: ["ru", "rus"])
                || !c.nameTokens.isDisjoint(with: ["ru", "rus", "russian", "русский"])
                || c.nameRaw.contains("俄语") || c.nameRaw.contains("俄文")
        case "ar", "ara":
            return !c.langTokens.isDisjoint(with: ["ar", "ara"])
                || !c.nameTokens.isDisjoint(with: ["ar", "ara", "arabic", "العربية"])
                || c.nameRaw.contains("阿拉伯")
        default:
            return c.langRaw == code
                || c.langTokens.contains(code)
                || c.nameTokens.contains(code)
                || (code.count >= 4 && c.nameRaw.contains(code))
        }
    }

    private static func isBitmapSubtitle(_ info: SubtitleInfo) -> Bool {
        if let ffmpegTrack = info as? FFmpegAssetTrack, ffmpegTrack.isImageSubtitle {
            return true
        }
        let nameLower = info.name.lowercased()
        let idLower = info.subtitleID.lowercased()
        return nameLower.contains("pgs") || nameLower.contains("hdmv") || nameLower.contains("dvd") || nameLower.contains("vobsub") || idLower.hasSuffix(".sup")
    }

    private static func bestRankedCandidate(from matches: [ClassifiedSubtitleCandidate]) -> ClassifiedSubtitleCandidate? {
        matches.min { lhs, rhs in
            if lhs.info.isExternal != rhs.info.isExternal {
                return lhs.info.isExternal && !rhs.info.isExternal
            }
            if lhs.info.isEnabled != rhs.info.isEnabled {
                return lhs.info.isEnabled && !rhs.info.isEnabled
            }
            let lhsBitmap = isBitmapSubtitle(lhs.info)
            let rhsBitmap = isBitmapSubtitle(rhs.info)
            if lhsBitmap != rhsBitmap {
                return !lhsBitmap && rhsBitmap
            }
            return lhs.index < rhs.index
        }
    }

    public static func selectPreferredSubtitleTrack(
        from infos: [SubtitleInfo],
        preferredSetting: String = AppSettings.shared.preferredSubtitleLang,
        systemLanguages: [String] = Locale.preferredLanguages
    ) -> SubtitleInfo? {
        guard !infos.isEmpty else { return nil }

        let pref = preferredSetting.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if pref == "off" || pref == "none" || pref == "disabled" {
            return nil
        }

        let candidates = infos.enumerated().map { classifySubtitleCandidate(index: $0.offset, info: $0.element) }
        let normalCandidates = candidates.filter { !$0.isCommentary && !$0.isForced }

        // 1. Respect explicit user language preference list when not in "auto" mode
        if !pref.isEmpty && pref != "auto" {
            let prefTokens = pref.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            for pool in [normalCandidates, candidates.filter({ !$0.isCommentary }), candidates] {
                for token in prefTokens {
                    let matched = pool.filter { matchesLanguageToken(token, candidate: $0) }
                    if let best = bestRankedCandidate(from: matched) {
                        return best.info
                    }
                }
            }
        }

        // 2. Auto mode / fallback chain:
        //    System Language (distinguishing Simplified vs Traditional Chinese) -> English (en/eng) -> First non-commentary / non-forced feature track
        if let primarySys = systemLanguages.first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !primarySys.isEmpty {
            if primarySys.hasPrefix("zh") {
                let prefersTraditional = primarySys.contains("hant")
                    || primarySys.contains("-tw")
                    || primarySys.contains("-hk")
                    || primarySys.contains("-mo")
                    || primarySys.contains("cht")
                if prefersTraditional {
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isExplicitTraditionalChinese($0) }) {
                        return best.info
                    }
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isGenericChinese($0) }) {
                        return best.info
                    }
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isExplicitSimplifiedChinese($0) }) {
                        return best.info
                    }
                } else {
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isExplicitSimplifiedChinese($0) }) {
                        return best.info
                    }
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isGenericChinese($0) }) {
                        return best.info
                    }
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isExplicitTraditionalChinese($0) }) {
                        return best.info
                    }
                }
            } else {
                let baseCode = primarySys.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? primarySys
                if let best = bestRankedCandidate(from: normalCandidates.filter { matchesLanguageToken(baseCode, candidate: $0) }) {
                    return best.info
                }
            }
        }

        // Fallback tier 2: English (en / eng)
        if let bestEnglish = bestRankedCandidate(from: normalCandidates.filter { matchesLanguageToken("en", candidate: $0) }) {
            return bestEnglish.info
        }

        // Fallback tier 3: First non-commentary, non-forced feature track
        if let firstFeature = normalCandidates.first(where: { $0.info.isExternal }) ?? normalCandidates.first {
            return firstFeature.info
        }

        // Last resort: non-commentary (forced) or first available track
        return candidates.first(where: { !$0.isCommentary })?.info ?? candidates.first?.info
    }

    public func refreshTracks(syncSubtitleSelection: Bool = true) {
        let player = playerLayer?.player
        if let player = player {
            let aTracks = player.tracks(mediaType: .audio)
            self.audioTracks = aTracks.map { track in
                let codec = track.codecName
                return TrackItem(
                    id: Int(track.trackID),
                    type: "audio",
                    title: track.name,
                    lang: track.languageCode ?? "",
                    codec: codec,
                    isExternal: false,
                    isSelected: track.isEnabled
                )
            }
            if let selectedA = aTracks.first(where: { $0.isEnabled }) ?? aTracks.first {
                self.selectedAudioTrackId = Int(selectedA.trackID)
                if self.isAudioOnly, let path = self.currentFilePath {
                    var detectedSampleRate: Double? = nil
                    var detectedBitDepth: Int? = nil
                    if let desc = selectedA.formatDescription,
                       let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee {
                        if asbd.mSampleRate > 0 {
                            detectedSampleRate = asbd.mSampleRate
                        }
                        if (detectedBitDepth ?? 0) <= 0 && asbd.mBitsPerChannel > 0 {
                            detectedBitDepth = Int(asbd.mBitsPerChannel)
                        }
                    }
                    AudioTrackMetadataService.shared.mergeLiveStreamInfo(
                        path: path,
                        rawTitle: self.mediaTitle,
                        codec: selectedA.codecName,
                        sampleRateHz: detectedSampleRate,
                        bitDepth: detectedBitDepth,
                        duration: self.duration > 0 ? self.duration : nil,
                        tags: player.dynamicInfo?.metadata
                    )
                }
            }
        }

        if !subtitleModel.subtitleInfos.isEmpty {
            // Auto-select (or upgrade when external companion subtitles arrive later) unless the user has manually chosen or disabled subtitles
            if !isSubtitleDisabledByUser && !hasUserManuallySelectedSubtitle && options.autoSelectEmbedSubtitle {
                if let found = Self.selectPreferredSubtitleTrack(from: subtitleModel.subtitleInfos),
                   found !== subtitleModel.selectedSubtitleInfo {
                    subtitleModel.selectedSubtitleInfo = found
                }
            }

            // Guarantee the underlying engine selects and decodes the chosen subtitle track
            if syncSubtitleSelection, !isSubtitleDisabledByUser, let active = subtitleModel.selectedSubtitleInfo, let mediaTrack = active as? (any MediaPlayerTrack) {
                player?.select(track: mediaTrack) { [weak self] in
                    self?.subtitleModel.objectWillChange.send()
                    self?.subtitleModel.updateActiveSubtitles()
                }
            }
            self.subtitleTracks = subtitleModel.subtitleInfos.enumerated().map { idx, subInfo in
                let lang = (subInfo as? MediaPlayerTrack)?.languageCode ?? (subInfo as? FFmpegAssetTrack)?.languageCode ?? ""
                let codec: String
                if let ffmpegTrack = subInfo as? FFmpegAssetTrack {
                    codec = ffmpegTrack.isImageSubtitle ? "PGS" : ffmpegTrack.codecName.uppercased()
                } else if let urlSub = subInfo as? URLSubtitleInfo {
                    let ext = urlSub.downloadURL.pathExtension.lowercased()
                    codec = ext == "sup" ? "PGS" : ext.uppercased()
                } else {
                    codec = ""
                }
                let rawName = subInfo.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallbackName = (subInfo as? URLSubtitleInfo)?.downloadURL.lastPathComponent ?? "\(L10n.subtitles) #\(idx + 1)"
                let title = rawName.isEmpty ? fallbackName : rawName
                return TrackItem(
                    id: idx + 1,
                    type: "sub",
                    title: title,
                    lang: lang,
                    codec: codec,
                    isExternal: subInfo is URLSubtitleInfo,
                    isSelected: !isSubtitleDisabledByUser && subInfo === subtitleModel.selectedSubtitleInfo
                )
            }
            if !isSubtitleDisabledByUser, let selected = subtitleModel.selectedSubtitleInfo,
               let selIdx = subtitleModel.subtitleInfos.firstIndex(where: { $0 === selected }) {
                self.selectedSubtitleTrackId = selIdx + 1
            } else {
                self.selectedSubtitleTrackId = 0
            }
        } else if let player = player {
            let sTracks = player.tracks(mediaType: .subtitle)
            self.subtitleTracks = sTracks.map { track in
                let codec = track.codecName
                return TrackItem(
                    id: Int(track.trackID),
                    type: "sub",
                    title: track.name,
                    lang: track.languageCode ?? "",
                    codec: codec,
                    isExternal: false,
                    isSelected: !isSubtitleDisabledByUser && track.isEnabled
                )
            }
            if !isSubtitleDisabledByUser, let selectedS = sTracks.first(where: { $0.isEnabled }) {
                self.selectedSubtitleTrackId = Int(selectedS.trackID)
            } else {
                self.selectedSubtitleTrackId = 0
            }
        } else {
            self.subtitleTracks = []
            self.selectedSubtitleTrackId = 0
        }
        refreshMediaTelemetry()
    }

    public func refreshChapters() {
        guard let player = playerLayer?.player else { return }
        self.chapters = player.chapters.enumerated().map { idx, ch in
            ChapterItem(id: idx, title: ch.title, time: ch.start)
        }
    }

    // MARK: - HDR, Color & Adjustments
    public func applyQualityEnhancement(animated: Bool = true) {
        playerLayer?.setQualityEnhancementEnabled(isHDREnabled, animated: animated)
        if let layer = playerLayer, isHDREnabled && !layer.isQualityEnhancementEnabled && !layer.isHardwareDynamicVisionActive {
            isHDREnabled = false
        }
    }

    public func toggleHDR() {
        let featureName = L10n.localized("silk.app.ui.picture_enhance_pro", defaultValue: "Picture Enhance Pro")
        if playerLayer?.isHardwareDynamicVisionActive == true {
            showOSD(.pictureAdjustment(
                name: featureName,
                value: L10n.localized("silk.app.ui.bypassed_dynamic_vision", defaultValue: "Bypassed (Dynamic Vision)")
            ))
            return
        }

        let targetEnable = !isHDREnabled
        if targetEnable && !SilkProLicenseEngine.shared.isProActive,
           let layer = playerLayer, layer.isQualityEnhanceTrialExhausted {
            isHDREnabled = false
            triggerEnhanceTrialUpsellBanner()
            return
        }

        isHDREnabled = targetEnable
        applyQualityEnhancement(animated: true)

        if targetEnable && !isHDREnabled {
            triggerEnhanceTrialUpsellBanner()
            return
        }

        let valStr: String
        if isHDREnabled {
            if isHDRContent || isDolbyVision {
                valStr = L10n.localized("silk.app.ui.native_hdr_detail_sharpening", defaultValue: "Native HDR Detail Sharpening")
            } else if !SilkProLicenseEngine.shared.isProActive {
                valStr = L10n.localized("silk.app.ui.preview_enabled", defaultValue: "Preview Enabled")
            } else {
                valStr = L10n.localized("silk.app.ui.enabled", defaultValue: "Enabled")
            }
        } else {
            valStr = L10n.localized("silk.app.ui.disabled", defaultValue: "Disabled")
        }
        showOSD(.pictureAdjustment(name: featureName, value: valStr))
    }

    public func setHDREnabled(_ enabled: Bool) {
        isHDREnabled = enabled
        applyQualityEnhancement(animated: false)
    }

    public func dismissEnhanceTrialUpsellAndRestoreBadgesAfterDelay() {
        enhanceUpsellDismissTask?.cancel()
        enhanceUpsellDismissTask = nil
        isEnhanceTrialUpsellVisible = false
        scheduleFormatBadgeRestoreAfterUpsell()
    }

    private func resetEnhanceTrialHUDState() {
        enhanceUpsellDismissTask?.cancel()
        enhanceUpsellDismissTask = nil
        enhanceBadgeRestoreTask?.cancel()
        enhanceBadgeRestoreTask = nil
        enhanceTrialRemainingSeconds = nil
        isEnhanceTrialCountdownVisible = false
        isEnhanceTrialUpsellVisible = false
        shouldHideFormatBadgesForEnhanceTrial = false
    }

    private func triggerEnhanceTrialUpsellBanner() {
        enhanceUpsellDismissTask?.cancel()
        enhanceBadgeRestoreTask?.cancel()
        isEnhanceTrialCountdownVisible = false
        enhanceTrialRemainingSeconds = nil
        shouldHideFormatBadgesForEnhanceTrial = true
        isEnhanceTrialUpsellVisible = true

        enhanceUpsellDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.isEnhanceTrialUpsellVisible = false
            self.scheduleFormatBadgeRestoreAfterUpsell()
        }
    }

    private func scheduleFormatBadgeRestoreAfterUpsell() {
        enhanceBadgeRestoreTask?.cancel()
        enhanceBadgeRestoreTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            guard !self.isEnhanceTrialCountdownVisible, !self.isEnhanceTrialUpsellVisible else { return }
            self.shouldHideFormatBadgesForEnhanceTrial = false
        }
    }

    public func setSpatialAudioEnabled(_ enabled: Bool) {
        playerLayer?.isSpatialAudioEnabled = enabled
    }

    public func setBitstreamPassthroughEnabled(_ enabled: Bool) {
        playerLayer?.isBitstreamPassthroughEnabled = enabled
    }

    public func setAmbientLetterboxEnabled(_ enabled: Bool) {
        let effective = enabled && SilkProLicenseEngine.shared.isProActive
        playerLayer?.isAmbientLetterboxEnabled = effective
        renderContainer?.applyRenderViewLayout()
        if let renderView = (renderContainer?.metalRenderView ?? (playerLayer?.player.view as? SilkMetalRenderView)) {
            renderView.isAmbientLetterboxEnabled = effective
            renderView.updateMetalGeometryAndRedraw()
        }
    }

    public func setHardwareDynamicVisionEnabled(_ enabled: Bool) {
        let effective = enabled && SilkProLicenseEngine.shared.isProActive
        playerLayer?.isHardwareDynamicVisionEnabled = effective
        let isActiveNow = playerLayer?.isHardwareDynamicVisionActive == true
        if isHardwareDynamicVisionActive != isActiveNow {
            isHardwareDynamicVisionActive = isActiveNow
        }
        renderContainer?.applyRenderViewLayout()
    }

    /// Immediately revokes all active Pro playback capabilities when a trial or license ends during playback.
    /// Media library records and user folders remain untouched.
    public func revokeProPlaybackFeaturesOnExpiry() {
        let renderView = renderContainer?.metalRenderView ?? (playerLayer?.player.view as? SilkMetalRenderView)
        let wasEnhanceActive = isHDREnabled
            || (renderView?.isQualityEnhancementEnabled == true)
            || (playerLayer?.isQualityEnhancementEnabled == true)

        isHDREnabled = false
        resetEnhanceTrialHUDState()

        if wasEnhanceActive {
            playerLayer?.setQualityEnhancementEnabled(false, animated: true)
            renderView?.setQualityEnhancementEnabled(false, animated: true)
            if isLoaded {
                let featureName = L10n.localized("silk.app.ui.picture_enhance_pro", defaultValue: "Picture Enhance Pro")
                showOSD(.pictureAdjustment(
                    name: featureName,
                    value: L10n.localized("silk.app.ui.disabled", defaultValue: "Disabled")
                ))
            }
        } else {
            renderView?.updateColorPipeline()
            renderView?.renderCurrentFrameImmediately()
        }

        setAmbientLetterboxEnabled(false)
        setHardwareDynamicVisionEnabled(false)
        objectWillChange.send()

        if isAudioOnly {
            applyAudioWindowGeometry(animated: true)
        } else if !isLoaded && playbackState != .loading && !isPlaying,
                  let window = hostWindow {
            restoreStandardWindowChrome(on: window)
            window.contentAspectRatio = .zero
            window.aspectRatio = .zero
            let emptyMin = NSSize(width: 640, height: 360)
            window.minSize = emptyMin
            window.contentMinSize = emptyMin
            let screenSize = (window.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1920, height: 1080)
            window.maxSize = screenSize
            window.contentMaxSize = screenSize
        }
    }

    // MARK: - Video Transform & Orientation Rotation
    public func rotateVideo(clockwise: Bool = true) {
        let oldIsPerp = transform.isPerpendicular
        if clockwise {
            transform.rotateClockwise()
        } else {
            transform.rotateCounterclockwise()
        }
        let newIsPerp = transform.isPerpendicular
        let isOrientationChange = (oldIsPerp != newIsPerp)

        applyTransformChange(isOrientationChange: isOrientationChange)
        showOSD(.pictureAdjustment(name: L10n.localized("silk.app.ui.rotation", defaultValue: "Rotation"), value: "\(transform.effectiveRotation)°"))
    }

    public func setExactRotation(_ targetEffectiveAngle: Int) {
        let oldIsPerp = transform.isPerpendicular
        let step = ((targetEffectiveAngle - transform.intrinsicRotation) % 360 + 360) % 360
        transform.userRotation = step
        let newIsPerp = transform.isPerpendicular
        let isOrientationChange = (oldIsPerp != newIsPerp)

        applyTransformChange(isOrientationChange: isOrientationChange)
        showOSD(.pictureAdjustment(name: L10n.localized("silk.app.ui.rotation", defaultValue: "Rotation"), value: "\(transform.effectiveRotation)°"))
    }

    public func resetVideoRotation() {
        let oldIsPerp = transform.isPerpendicular
        transform.resetToNatural()
        let newIsPerp = transform.isPerpendicular
        let isOrientationChange = (oldIsPerp != newIsPerp)

        applyTransformChange(isOrientationChange: isOrientationChange)
        showOSD(.pictureAdjustment(name: L10n.localized("silk.app.ui.rotation", defaultValue: "Rotation"), value: L10n.localized("silk.app.ui.natural_orientation", defaultValue: "Natural Orientation")))
    }

    public func toggleFlipHorizontal() {
        transform.toggleFlipH()
        applyTransformChange(isOrientationChange: false)
        showOSD(.pictureAdjustment(name: L10n.localized("silk.app.ui.flip_horizontal", defaultValue: "Flip Horizontal"), value: transform.flipH ? L10n.localized("silk.app.ui.on", defaultValue: "On") : L10n.localized("silk.app.ui.off_2", defaultValue: "Off")))
    }

    public func toggleFlipVertical() {
        transform.toggleFlipV()
        applyTransformChange(isOrientationChange: false)
        showOSD(.pictureAdjustment(name: L10n.localized("silk.app.ui.flip_vertical", defaultValue: "Flip Vertical"), value: transform.flipV ? L10n.localized("silk.app.ui.on", defaultValue: "On") : L10n.localized("silk.app.ui.off_2", defaultValue: "Off")))
    }

    private func applyTransformChange(isOrientationChange: Bool) {
        self.videoRotation = transform.effectiveRotation

        // 1. 同步给 Metal 渲染器并触发暂停态即时重绘
        if let renderView = renderContainer?.metalRenderView ?? (playerLayer?.player.view as? SilkMetalRenderView) {
            renderView.transformUniforms = MetalTransformUniforms(
                rotation: Int32(transform.effectiveRotation),
                flipH: transform.flipH ? 1 : 0,
                flipV: transform.flipV ? 1 : 0
            )
            renderView.targetAspect = transform.displayAspectRatio(
                rawWidth: displayVideoWidth > 0 ? displayVideoWidth : videoWidth,
                rawHeight: displayVideoHeight > 0 ? displayVideoHeight : videoHeight,
                ratioSetting: videoAspectRatio
            )
            renderView.renderCurrentFrameImmediately()
        }
        renderContainer?.applyRenderViewLayout()

        // 2. 窗口模式交互
        applyRotationWindowAdaptation(isOrientationChange: isOrientationChange)
    }

    public func adjustAudioDelay(by delta: Double) {
        audioDelay += delta
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.audio_delay", defaultValue: "Audio Delay"), value: String(format: "%+.2fs", audioDelay)))
    }

    public func resetAudioDelay() {
        audioDelay = 0.0
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.audio_delay", defaultValue: "Audio Delay"), value: "0.00s"))
    }

    public func adjustSubtitleDelay(by delta: Double) {
        let next = subtitleDelay + delta
        subtitleDelay = abs(next) < 0.001 ? 0.0 : next
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.subtitle_delay", defaultValue: "Subtitle Delay"), value: String(format: "%+.2fs", subtitleDelay)))
    }

    public func resetSubtitleDelay() {
        subtitleDelay = 0.0
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.subtitle_delay", defaultValue: "Subtitle Delay"), value: "0.00s"))
    }

    public func adjustSubtitleScale(by delta: Double) {
        subtitleScale = max(0.5, min(2.5, subtitleScale + delta))
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.subtitle_scale", defaultValue: "Subtitle Scale"), value: String(format: "%.1fx", subtitleScale)))
    }

    public func setSubtitleScale(_ scale: Double) {
        subtitleScale = max(0.5, min(2.5, scale))
        subtitleModel.objectWillChange.send()
        objectWillChange.send()
    }

    public func resetSubtitleScale() {
        subtitleScale = 1.0
        subtitleModel.objectWillChange.send()
        objectWillChange.send()
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.subtitle_scale", defaultValue: "Subtitle Scale"), value: "1.0x"))
    }

    public func adjustSubtitleVerticalOffset(by delta: Double) {
        setSubtitleVerticalOffset(subtitleVerticalOffset + delta)
        showOSD(.pictureAdjustment(
            name: L10n.localized("silk.osd.subtitle_position", defaultValue: "Subtitle Position"),
            value: formattedSubtitlePositionValue(subtitleVerticalOffset)
        ))
    }

    public func setSubtitleVerticalOffset(_ offset: Double) {
        let clamped = max(-1.0, min(1.0, offset))
        let rounded = (clamped * 20.0).rounded() / 20.0
        subtitleVerticalOffset = abs(rounded) < 0.005 ? 0.0 : rounded
        subtitleModel.objectWillChange.send()
        objectWillChange.send()
    }

    public func resetSubtitleVerticalOffset() {
        subtitleVerticalOffset = 0.0
        subtitleModel.objectWillChange.send()
        objectWillChange.send()
        showOSD(.pictureAdjustment(
            name: L10n.localized("silk.osd.subtitle_position", defaultValue: "Subtitle Position"),
            value: "0%"
        ))
    }

    private func formattedSubtitlePositionValue(_ offset: Double) -> String {
        abs(offset) < 0.01 ? "0%" : String(format: "%+.0f%%", offset * 100.0)
    }

    // MARK: - Screenshot Capture
    private var isCapturingPoster = false

    private func captureExactCurrentFrameCGImage(rejectBlackOrFlat: Bool = false) async -> CGImage? {
        var finalCGImage: CGImage? = nil
        let targetTime = max(0, self.currentTime)

        // 1. Dolby Vision / Hardware Dynamic Vision Passthrough: Priority to SilkThumbnailEngine for true-color tone-mapped rendering (COLOR-002)
        if (self.isDolbyVision || (self.isHDRContent && self.playerLayer?.isHardwareDynamicVisionActive == true)),
           let path = self.currentFilePath, !path.isEmpty {
            finalCGImage = await SilkThumbnailEngine.shared.captureScreenshotCGImage(
                for: path,
                at: targetTime,
                streamOptions: self.currentStreamOptions
            )
        }

        // 2. Standard SDR / Metal rendered pixel buffer capture (locked to screen display)
        if finalCGImage == nil, let current = await self.playerLayer?.player.thumbnailImageAtCurrentTime() {
            if !rejectBlackOrFlat || !SilkPosterScreenshotBuilder.evaluateFrameMetrics(current).isBlackOrFlat {
                finalCGImage = current
            }
        }

        // 3. Fallback to SilkThumbnailEngine if hardware capture fails or for other formats
        if finalCGImage == nil, let path = self.currentFilePath, !path.isEmpty {
            finalCGImage = await SilkThumbnailEngine.shared.captureScreenshotCGImage(
                for: path,
                at: targetTime,
                streamOptions: self.currentStreamOptions
            )
        }

        // 4. Fallback: Extract exact frame from AVAsset with zero tolerance
        if finalCGImage == nil, !rejectBlackOrFlat, let path = self.currentFilePath, !path.isEmpty {
            let url = path.contains("://") ? (URL(string: path) ?? URL(fileURLWithPath: path)) : URL(fileURLWithPath: path)
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let cmTime = CMTime(seconds: targetTime, preferredTimescale: 600)
            if let (img, _) = try? await generator.image(at: cmTime) {
                finalCGImage = img
            }
        }

        // 5. Fallback: Window / view display caching capture
        if finalCGImage == nil {
            if let view = self.renderContainer ?? self.playerLayer?.player.view,
               view.bounds.width > 0, view.bounds.height > 0,
               let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                finalCGImage = rep.cgImage
            }
        }

        return finalCGImage
    }

    public func takeScreenshot() {
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            guard let rawImage = await self.captureExactCurrentFrameCGImage(rejectBlackOrFlat: false) else { return }
            let transformed = SilkPosterScreenshotBuilder.applyingTransform(
                to: rawImage,
                rotationDegrees: self.transform.userRotation,
                flipH: self.transform.flipH,
                flipV: self.transform.flipV
            )
            self.saveAndPresentScreenshot(transformed, filenamePrefix: "SilkPlayer")
        }
    }

    public func takePosterScreenshot() {
        guard !isLiveStream else {
            showOSD(.pictureAdjustment(
                name: L10n.localized("silk.app.ui.poster_screenshot", defaultValue: "Poster Screenshot"),
                value: L10n.localized("silk.app.ui.not_supported_for_live_streams", defaultValue: "Not supported for live streams")
            ))
            return
        }
        let isPro = SilkProLicenseEngine.shared.isProActive
        guard AppSettings.shared.hasPosterAccess(isProActive: isPro) else {
            showOSD(.pictureAdjustment(
                name: L10n.localized("silk.app.ui.poster_screenshot", defaultValue: "Poster Screenshot"),
                value: L10n.localized("silk.app.ui.pro_exclusive", defaultValue: "Pro Exclusive")
            ))
            return
        }
        guard !isCapturingPoster, !isAudioOnly else { return }
        isCapturingPoster = true

        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer { self.isCapturingPoster = false }

            let centerTime = max(0, self.currentTime)
            let totalDuration = max(0, self.duration)
            let path = self.currentFilePath

            // 1. Capture high-resolution current frame as Hero (unified exact frame pipeline)
            var heroImage: CGImage? = await self.captureExactCurrentFrameCGImage(rejectBlackOrFlat: true)

            // 2. Sample 10 sparse keyframes across the same scene (±40s) for triptych candidates
            var candidates: [SilkPosterCandidateFrame] = []
            if let path, !path.isEmpty {
                let timestamps = SilkPosterScreenshotBuilder.sparseSampleTimestamps(
                    centerTime: centerTime,
                    duration: totalDuration
                )
                let sparse = await SilkThumbnailEngine.shared.captureSparseFramesCGImage(
                    for: path,
                    timestamps: timestamps,
                    targetWidth: 800,
                    streamOptions: self.currentStreamOptions
                )
                candidates = sparse.map { SilkPosterCandidateFrame(time: $0.time, image: $0.image) }

                if candidates.count < 3 {
                    let burst = await SilkThumbnailEngine.shared.captureBurstFramesCGImage(
                        for: path,
                        around: centerTime,
                        windowRadius: 15.0,
                        targetCount: 15,
                        targetWidth: 800,
                        maxDuration: totalDuration,
                        streamOptions: self.currentStreamOptions
                    )
                    if burst.count > candidates.count {
                        candidates = burst.map { SilkPosterCandidateFrame(time: $0.time, image: $0.image) }
                    }
                }

                if candidates.count < 3 {
                    let avCandidates = await self.extractAVAssetSparseCandidates(
                        path: path,
                        timestamps: timestamps
                    )
                    if avCandidates.count > candidates.count {
                        candidates = avCandidates
                    } else if !avCandidates.isEmpty {
                        candidates.append(contentsOf: avCandidates)
                    }
                }
            }

            if heroImage == nil {
                heroImage = candidates.min(by: { abs($0.time - centerTime) < abs($1.time - centerTime) })?.image
            }
            guard let resolvedHero = heroImage else { return }

            let heroCandidate = SilkPosterCandidateFrame(time: centerTime, image: resolvedHero)
            let selection = SilkPosterScreenshotBuilder.selectStoryFrames(
                hero: heroCandidate,
                candidates: candidates
            )

            let transformedHero = SilkPosterScreenshotBuilder.applyingTransform(
                to: selection.hero.image,
                rotationDegrees: self.transform.userRotation,
                flipH: self.transform.flipH,
                flipV: self.transform.flipV
            )
            let transformedTriptych = selection.triptych.map {
                SilkPosterScreenshotBuilder.applyingTransform(
                    to: $0.image,
                    rotationDegrees: self.transform.userRotation,
                    flipH: self.transform.flipH,
                    flipV: self.transform.flipV
                )
            }

            let metadata = self.buildPosterMetadata(
                captureTime: centerTime,
                subtitleLines: [],
                matStyle: AppSettings.shared.posterMatStyle,
                layoutMode: AppSettings.shared.posterLayoutMode
            )
            let targetAspect = self.displayVideoWidth > 0 && self.displayVideoHeight > 0
                ? Double(self.displayVideoWidth) / Double(self.displayVideoHeight)
                : nil

            guard let posterImage = SilkPosterScreenshotBuilder.renderGalleryPoster(
                hero: transformedHero,
                triptych: transformedTriptych,
                metadata: metadata,
                displayAspectRatio: targetAspect
            ) else {
                return
            }

            if !isPro {
                AppSettings.shared.posterFreeTrialUsedCount = min(
                    AppSettings.posterFreeTrialLimit,
                    AppSettings.shared.posterFreeTrialUsedCount + 1
                )
            }
            self.saveAndPresentScreenshot(posterImage, filenamePrefix: "SilkPlayer_Poster")
        }
    }

    private func extractAVAssetSparseCandidates(
        path: String,
        timestamps: [Double]
    ) async -> [SilkPosterCandidateFrame] {
        let url = path.contains("://") ? (URL(string: path) ?? URL(fileURLWithPath: path)) : URL(fileURLWithPath: path)
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 800, height: 800)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        var results: [SilkPosterCandidateFrame] = []
        results.reserveCapacity(timestamps.count)

        for t in timestamps {
            let cmTime = CMTime(seconds: max(0.0, t), preferredTimescale: 600)
            if let (img, actual) = try? await generator.image(at: cmTime) {
                results.append(SilkPosterCandidateFrame(time: CMTimeGetSeconds(actual), image: img))
            }
        }
        return results
    }

    private func buildPosterMetadata(
        captureTime: Double,
        subtitleLines: [String] = [],
        matStyle: SilkPosterMatStyle = .adaptiveMist,
        layoutMode: SilkPosterLayoutMode = .storyboard
    ) -> SilkPosterMetadata {
        let rawTitle: String
        if !mediaTitle.isEmpty {
            rawTitle = mediaTitle
        } else if let path = currentFilePath, !path.isEmpty {
            let url = path.contains("://") ? (URL(string: path) ?? URL(fileURLWithPath: path)) : URL(fileURLWithPath: path)
            rawTitle = url.deletingPathExtension().lastPathComponent
        } else {
            rawTitle = "SilkPlayer"
        }
        let sanitized = MediaFilenameSanitizer.sanitize(rawTitle).cleanTitle
        let finalTitle = sanitized.isEmpty ? rawTitle : sanitized

        let w = videoWidth > 0 ? videoWidth : displayVideoWidth
        let h = videoHeight > 0 ? videoHeight : displayVideoHeight
        let badge = SilkMediaFormatHelper.resolutionBadge(width: w, height: h)
        let resolutionText: String
        if let badge {
            resolutionText = badge
        } else if w > 0, h > 0 {
            resolutionText = "\(w)×\(h)"
        } else {
            resolutionText = ""
        }

        var formatParts: [String] = []
        let upperCodec = videoCodec.uppercased()
        if !upperCodec.isEmpty && upperCodec != "UNKNOWN" {
            if upperCodec.contains("HEVC") || upperCodec.contains("H265") || upperCodec.contains("H.265") {
                formatParts.append("HEVC")
            } else if upperCodec.contains("H264") || upperCodec.contains("AVC") || upperCodec.contains("H.264") {
                formatParts.append("H.264")
            } else if upperCodec.contains("AV1") {
                formatParts.append("AV1")
            } else if upperCodec.contains("PRORES") {
                formatParts.append("ProRes")
            } else if upperCodec.contains("VP9") {
                formatParts.append("VP9")
            } else {
                formatParts.append(upperCodec.components(separatedBy: " ").first ?? upperCodec)
            }
        }

        if isDolbyVision {
            formatParts.append("DOLBY VISION")
        } else if isHDRContent {
            formatParts.append(hdrFormatString.isEmpty ? "HDR10" : hdrFormatString.uppercased())
        } else {
            formatParts.append("SDR")
        }

        let totalSec = max(0, Int(captureTime.rounded()))
        let hrs = totalSec / 3600
        let mins = (totalSec % 3600) / 60
        let secs = totalSec % 60
        let timeStr = String(format: "%02d:%02d:%02d", hrs, mins, secs)

        let isPro = SilkProLicenseEngine.shared.isProActive
        return SilkPosterMetadata(
            title: finalTitle,
            resolutionText: resolutionText,
            formatSummary: formatParts.joined(separator: " · "),
            captureTimestampText: timeStr,
            isProActive: isPro,
            logoImage: SilkProIconManager.currentDisplayIcon(isProActive: true),
            subtitleLines: subtitleLines,
            matStyle: matStyle,
            layoutMode: layoutMode
        )
    }

    private func saveAndPresentScreenshot(_ image: CGImage, filenamePrefix: String) {
        let dir = AppSettings.shared.screenshotDirectory
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let timestamp = formatter.string(from: Date())
        let isJPEG = AppSettings.shared.screenshotFormat.lowercased() == "jpeg"
        let ext = isJPEG ? "jpg" : "png"
        let filename = "\(filenamePrefix)_\(timestamp).\(ext)"
        let fileURL = URL(fileURLWithPath: dir).appendingPathComponent(filename)

        let rep = NSBitmapImageRep(cgImage: image)
        let fileType: NSBitmapImageRep.FileType = isJPEG ? .jpeg : .png
        let props: [NSBitmapImageRep.PropertyKey: Any] = isJPEG ? [.compressionFactor: 0.92] : [:]
        if let data = rep.representation(using: fileType, properties: props) {
            do {
                try data.write(to: fileURL)

                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                let nsImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                pasteboard.writeObjects([nsImage])

                self.showOSD(.screenshot(filename: filename))
            } catch {
                // silently ignore write errors
            }
        }
    }

    // MARK: - Window & UI Navigation
    public var isFullscreenTransitioning: Bool = false {
        didSet {
            (renderContainer?.metalRenderView ?? (playerLayer?.player.view as? SilkMetalRenderView))?.isFullscreenTransitioning = isFullscreenTransitioning
        }
    }

    public func toggleFullscreen() {
        guard let window = hostWindow ?? NSApp.keyWindow else { return }
        guard !isFullscreenTransitioning else {
            FullscreenDiag.log("toggle ignored: in transition", window: window, player: self)
            return
        }

        // Music Mode disables fullscreen transitions (zoom & Space fullscreen stay locked)
        if isAudioOnly && !isFullscreen && !window.styleMask.contains(.fullScreen) {
            return
        }

        // 置顶状态下禁止切入全屏，弹出 OSD 明确提醒用户
        if AppSettings.shared.keepWindowOnTop && !isFullscreen {
            showOSD(.pictureAdjustment(
                name: L10n.localized("silk.app.ui.always_on_top", defaultValue: "Always on Top"),
                value: L10n.disablePinToEnableFullscreen
            ))
            return
        }

        // 取消置顶防御性恢复：确保窗口底层层级与全屏行为标记 100% 对齐正常层级
        if window.level != .normal {
            window.level = .normal
        }
        if !window.styleMask.contains(.fullScreen) {
            window.collectionBehavior.remove([.fullScreenAuxiliary, .fullScreenNone])
            window.collectionBehavior.insert([.fullScreenPrimary, .fullScreenAllowsTiling])
        }
        if !PlayerWindowManager.isRunningTests && !window.isKeyWindow {
            window.makeKeyAndOrderFront(nil)
        }

        if !isFullscreen && !window.styleMask.contains(.fullScreen) {
            isPlaylistDrawerVisible = false
            (window.delegate as? PlayerWindowDelegate)?.capturePreFullScreenFrameIfNeeded(window: window)
        }

        isFullscreenTransitioning = true
        // 若 WindowServer 因瞬时状态未启动全屏转场（未进入 windowWillEnterFullScreen），0.18s 后立即释放门栓，绝不阻塞后续双击
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self, weak window] in
            guard let self = self else { return }
            let delegateTransitioning = (window?.delegate as? PlayerWindowDelegate)?.isFullscreenTransitioning == true
            if !delegateTransitioning {
                self.isFullscreenTransitioning = false
            }
        }

        if !PlayerWindowManager.isRunningTests {
            window.toggleFullScreen(nil)
        }
    }

    public func renderCurrentFrameImmediately() {
        renderContainer?.applyRenderViewLayout()
        if let renderView = (renderContainer?.metalRenderView ?? (playerLayer?.player.view as? SilkMetalRenderView)) {
            renderView.updateMetalGeometryAndRedraw()
        }
    }

    public func setFullscreenState(_ fullscreen: Bool) {
        isFullscreen = fullscreen
        if fullscreen {
            isPlaylistDrawerVisible = false
        }
        updateTrafficLightsVisibility()
        renderContainer?.applyRenderViewLayout()
        renderCurrentFrameImmediately()
    }

    public func refreshMediaTelemetry() {
        guard let snap = playerLayer?.mediaTelemetrySnapshot else { return }
        if snap != mediaTelemetry {
            mediaTelemetry = snap
        }
        if !snap.videoDecoderMode.isEmpty && hwdecCurrent != snap.videoDecoderMode {
            hwdecCurrent = snap.videoDecoderMode
        }
        let dvActive = playerLayer?.isHardwareDynamicVisionActive == true
        if isHardwareDynamicVisionActive != dvActive {
            isHardwareDynamicVisionActive = dvActive
        }
    }

    public func toggleInspector() {
        isInspectorVisible.toggle()
        if isInspectorVisible {
            isPlaylistDrawerVisible = false
            refreshMediaTelemetry()
        }
    }

    public func toggleInspectorToStreams() {
        if !isInspectorVisible {
            inspectorSection = .streams
            isInspectorVisible = true
            isPlaylistDrawerVisible = false
            refreshMediaTelemetry()
        } else if inspectorSection != .streams {
            inspectorSection = .streams
            refreshMediaTelemetry()
        } else {
            isInspectorVisible = false
        }
    }

    public func togglePlaylistDrawer() {
        guard !isProMusicModeActive else { return }
        isPlaylistDrawerVisible.toggle()
        if isPlaylistDrawerVisible {
            isInspectorVisible = false
        }
    }

    public func toggleQuickChannelDock() {
        guard isLiveStream && hasLiveChannelContext else { return }
        setQuickChannelDockVisible(!isQuickChannelDockVisible)
    }

    public func setQuickChannelDockVisible(_ visible: Bool) {
        if visible {
            guard isLiveStream && hasLiveChannelContext else { return }
            isQuickChannelDockVisible = true
            reportUserActivity()
        } else {
            isQuickChannelDockVisible = false
            isHoveringQuickChannelDock = false
        }
    }

    public func reportUserActivity() {
        if !isHUDVisible {
            isHUDVisible = true
        }
        guard !isAudioOnly else { return }
        resetHUDAutoHideTimer()
    }

    public func isMouseInProtectedHUDZone() -> Bool {
        if isPlaylistDrawerVisible || isInspectorVisible || isVolumeHUDVisible || isSubtitlePopoverVisible || (isQuickChannelDockVisible && isHoveringQuickChannelDock) {
            return true
        }
        guard let window = hostWindow, window.isKeyWindow,
              let contentView = window.contentView else { return false }
        let mouseLoc = window.mouseLocationOutsideOfEventStream
        let loc = contentView.convert(mouseLoc, from: nil)
        let b = contentView.bounds
        guard b.contains(loc) else { return false }
        let topBarH: CGFloat = isFullscreen ? 52.0 : 64.0
        if loc.y <= 112.0 || loc.y >= b.height - topBarH {
            return true
        }
        return false
    }

    private func resetHUDAutoHideTimer() {
        hudAutoHideTimer?.invalidate()
        guard isPlaying, !isAudioOnly else { return }
        hudAutoHideTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, self.isPlaying, !self.isScrubbing, !self.isAudioOnly else { return }
                if self.isMouseInProtectedHUDZone() {
                    self.resetHUDAutoHideTimer()
                    return
                }
                self.isHUDVisible = false
            }
        }
    }

    // MARK: - Audio Rhythm Monitoring Lifecycle
    public func startAudioRhythmMonitoring() {
        guard isAudioOnly && isPlaying else { return }
        guard audioRhythmTimer == nil else { return }
        audioRhythmTimer = Timer.scheduledTimer(withTimeInterval: 0.10, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.isPlaying, self.isAudioOnly else {
                    self?.stopAudioRhythmMonitoring()
                    return
                }
                if let bands = self.playerLayer?.audioRhythmBands, bands.count == 7 {
                    let mapped = bands.map { CGFloat($0) }
                    let current = self.audioRhythm.levels
                    var changed = false
                    for (i, val) in mapped.enumerated() {
                        if abs(val - current[i]) > 0.035 {
                            changed = true
                            break
                        }
                    }
                    if changed {
                        self.audioRhythm.levels = mapped
                    }
                }
            }
        }
    }

    public func stopAudioRhythmMonitoring() {
        audioRhythmTimer?.invalidate()
        audioRhythmTimer = nil
        audioRhythmLevels = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    }

    public func setTrafficLightsHidden(_ hidden: Bool, animated: Bool = true) {
        guard let window = hostWindow ?? NSApp.keyWindow else { return }
        if window.styleMask.contains(.fullScreen) { return }
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        let targetAlpha: CGFloat = hidden ? 0.0 : 1.0
        for btnType in buttons {
            if animated {
                window.standardWindowButton(btnType)?.animator().alphaValue = targetAlpha
            } else {
                window.standardWindowButton(btnType)?.alphaValue = targetAlpha
            }
        }
    }

    public func updateTrafficLightsVisibility(animated: Bool = true) {
        setTrafficLightsHidden(!isHUDVisible, animated: animated)
    }

    public func showOSD(_ notification: OSDNotification) {
        if case .seek(_, _, _, let isFrameStep) = notification, !isFrameStep {
            // Preserve cumulativeSeekOffset across consecutive step seeks.
        } else {
            cumulativeSeekOffset = 0.0
        }
        activeOSD = notification
        osdDismissTimer?.invalidate()
        osdDismissTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.cumulativeSeekOffset = 0.0
                self?.activeOSD = nil
            }
        }
    }

    @MainActor
    public func triggerVolumeHUD() {
        guard !isAudioOnly else {
            volumeHideTask?.cancel()
            if isVolumeHUDVisible { isVolumeHUDVisible = false }
            return
        }
        withAnimation(SilkAnimation.snappy) {
            isVolumeHUDVisible = true
        }
        volumeHideTask?.cancel()
        volumeHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.35)) {
                self.isVolumeHUDVisible = false
            }
        }
    }

    @MainActor
    public func keepVolumeHUDAlive() {
        guard !isAudioOnly else {
            volumeHideTask?.cancel()
            if isVolumeHUDVisible { isVolumeHUDVisible = false }
            return
        }
        volumeHideTask?.cancel()
        if !isVolumeHUDVisible {
            withAnimation(SilkAnimation.snappy) {
                isVolumeHUDVisible = true
            }
        }
    }

    @MainActor
    public func scheduleVolumeHUDDismiss() {
        volumeHideTask?.cancel()
        guard !isAudioOnly else {
            if isVolumeHUDVisible { isVolumeHUDVisible = false }
            return
        }
        volumeHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.35)) {
                self.isVolumeHUDVisible = false
            }
        }
    }

    public func showVolumeOSD() {
        guard !isAudioOnly else { return }
        triggerVolumeHUD()
    }

    public func showSeekOSD(targetTime: Double, offset: Double, duration: Double, isFrameStep: Bool = false) {
        showOSD(.seek(targetTime: targetTime, offset: offset, duration: duration, isFrameStep: isFrameStep))
    }

    public func closePlaybackOrReturnToEmpty() {
        stop()
    }

    public func stopAndReturnToLibrary() {
        stop()
    }

    private func syncLibraryPlaybackSuppression() {
        let shouldSuppress = (playbackState == .loading || playbackState == .playing)
        SilkMediaLibraryEngine.shared.setBackgroundScanSuppressed(shouldSuppress, key: librarySuppressionKey)
    }

    public func destroy() {
        cancelPausedIdleTrim()
        stop()
        SilkMediaLibraryEngine.shared.setBackgroundScanSuppressed(false, key: librarySuppressionKey)
        hudAutoHideTimer?.invalidate()
        osdDismissTimer?.invalidate()
        if let obs = sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            sleepObserver = nil
        }
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            wakeObserver = nil
        }
    }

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

    private var thumbnailPrewarmTask: Task<Void, Never>? = nil
    private var defaultPlayerPromptTask: Task<Void, Never>? = nil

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
