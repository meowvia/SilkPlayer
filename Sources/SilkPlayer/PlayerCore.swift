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
    @Published public internal(set) var canRewindToStart: Bool = false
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

    func refreshRemoteBufferTelemetry(from layer: SilkPlayerLayer, force: Bool = false) {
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

    func beginRemoteBufferingOverlayIfNeeded() {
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

    func scheduleSmoothExitFromBufferingOverlay() {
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

    func endRemoteBufferingOverlay() {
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
    public internal(set) var currentStreamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions()
    @Published public var currentLiveChannel: SilkLiveChannel? = nil
    @Published public var currentLiveStream: SilkLiveStreamRoute? = nil
    @Published public var liveChannelsContext: [SilkLiveChannel] = []
    public internal(set) var liveSwitchGenerationToken: Int = 0
    public static let liveSwitchDebounceNanoseconds: UInt64 = 120_000_000
    var liveSwitchDebounceTask: Task<Void, Never>? = nil
    var liveTailFrameFallbackTask: Task<Void, Never>? = nil
    public var onSwitchLiveChannel: ((_ channel: SilkLiveChannel, _ preferredStream: SilkLiveStreamRoute?, _ generationToken: Int) -> Void)?
    public var onCancelLiveFailover: (@MainActor () -> Void)?
    public var onLiveStreamMidPlaybackFailed: ((_ channel: SilkLiveChannel, _ failedStream: SilkLiveStreamRoute) -> Void)?
    var isLiveFailoverOpenInProgress: Bool = false
    var deprioritizedLiveStreamId: String? = nil
    weak var autoFailoverHandledLayer: SilkPlayerLayer? = nil
    var liveAutoFailoverTimestamps: [String: [CFAbsoluteTime]] = [:]

    public func consumeDeprioritizedLiveStreamId() -> String? {
        let value = deprioritizedLiveStreamId
        deprioritizedLiveStreamId = nil
        return value
    }
    public var hasLiveChannelContext: Bool {
        isLiveStream && currentLiveChannel != nil
    }
    var liveClockAnchorDate: Date? = nil
    var accumulatedLiveSeconds: TimeInterval = 0.0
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
    var didPersistPositiveDurationForCurrentFile: Bool = false
    var lastPlaylistDurationReported: Double = 0.0
    var lastClockPublishTime: CFAbsoluteTime = 0.0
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
    public internal(set) var isSubtitleDisabledByUser: Bool = false
    var hasUserManuallySelectedSubtitle: Bool = false
    var lastSelectedSubtitleTrackId: Int? = nil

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
    var volumeHideTask: Task<Void, Never>? = nil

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
    public internal(set) var playerLayer: SilkPlayerLayer?
    public let options = SilkPlayerOptions()
    public let subtitleModel = SubtitleModel()
    weak var renderContainer: MetalPlayerContainerView?
    private var hudAutoHideTimer: Timer?
    private var osdDismissTimer: Timer?
    var enhanceUpsellDismissTask: Task<Void, Never>? = nil
    var enhanceBadgeRestoreTask: Task<Void, Never>? = nil
    private var pre2xSpeed: Double = 1.0
    var hasHandledNaturalEOF: Bool = false
    var shouldAutoPlayOnReady: Bool = true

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

    func acquirePlaybackActivity() {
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

    func releasePlaybackActivity() {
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
    var fadeTask: Task<Void, Never>?

    // Moved stored properties kept on PlayerCore from extracted extensions
    var isCapturingPoster = false
    var thumbnailPrewarmTask: Task<Void, Never>? = nil
    private var defaultPlayerPromptTask: Task<Void, Never>? = nil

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
    var pendingSeekTarget: Double? = nil
    var pendingSeekTolerance: Double = 0.6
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

}
