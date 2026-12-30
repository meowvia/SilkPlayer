import Foundation
import SilkCoreKit

public enum MediaType: Sendable {
    case video
    case subtitle
    case audio
    case unsupported
}

public enum PlaybackState: String, Sendable {
    case idle = "Idle"
    case loading = "Loading"
    case playing = "Playing"
    case paused = "Paused"
    case ended = "Ended"
    case error = "Error"
}

public struct MediaFileClassifier: Sendable {
    public static let videoExtensions: Set<String> = [
        "mp4", "mkv", "mov", "m4v", "ts", "m2ts", "mts", "webm", "avi",
        "flv", "f4v", "wmv", "asf", "3gp", "3g2", "mpg", "mpeg", "m2v", "vob", "iso", "rmvb", "rm", "ogv", "divx"
    ]
    
    public static let subtitleExtensions: Set<String> = [
        "srt", "ass", "ssa", "vtt", "sub", "idx", "sup"
    ]

    public static let audioExtensions: Set<String> = [
        "mp3", "flac", "ape", "wav", "wave", "aac", "m4a", "ogg", "opus", "alac", "aiff", "aif",
        "wma", "dsf", "dff", "dsd", "cue", "mka", "ac3", "eac3", "dts", "dtshd", "thd", "mlp", "wv", "tak", "tta", "caf", "pcm", "mid", "midi"
    ]
    
    public static let supportedNetworkStreamSchemes: Set<String> = [
        "http", "https", "rtsp", "rtmp", "rtmps", "rtp", "srtp", "udp", "srt", "mms", "mmsh"
    ]

    public static func isNetworkStreamPath(_ path: String) -> Bool {
        guard path.contains("://"), let url = URL(string: path), !url.isFileURL else {
            return false
        }
        let scheme = url.scheme?.lowercased() ?? ""
        return !scheme.isEmpty
    }

    public static func isLikelyLiveStreamURL(_ url: URL) -> Bool {
        guard !url.isFileURL else { return false }
        let scheme = url.scheme?.lowercased() ?? ""
        if ["rtsp", "rtmp", "rtmps", "rtp", "srtp", "udp", "srt", "mms", "mmsh"].contains(scheme) {
            return true
        }
        let ext = url.pathExtension.lowercased()
        if ext == "m3u8" || ext == "flv" {
            return true
        }
        let lowerAbs = url.absoluteString.lowercased()
        return lowerAbs.contains(".m3u8") || lowerAbs.contains("/live/")
    }

    public static func validatedNetworkStreamURL(from rawInput: String) -> URL? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              supportedNetworkStreamSchemes.contains(scheme) else {
            return nil
        }
        if let host = url.host, !host.isEmpty {
            return url
        }
        // udp://@:1234 or rtp://@239.0.0.1:5000 style URLs may carry host or authority in resourceSpecifier
        return !url.absoluteString.hasSuffix("://") ? url : nil
    }

    public static func classify(url: URL) -> MediaType {
        let ext = url.pathExtension.lowercased()
        if videoExtensions.contains(ext) {
            return .video
        } else if subtitleExtensions.contains(ext) {
            return .subtitle
        } else if audioExtensions.contains(ext) {
            return .audio
        }
        return .unsupported
    }

    /// Automatically locates companion subtitle files matching the media basename in the parent directory and Subs/ subfolders
    public static func findCompanionSubtitles(for url: URL) -> [URL] {
        SilkSubtitleModel.findCompanionSubtitles(for: url)
    }

    /// Scans a directory or external volume for playable video files (respects autoScanSubfolders setting)
    public static func findVideos(in directoryURL: URL, maxDepth: Int? = nil, maxCount: Int = 500) -> [URL] {
        guard directoryURL.isFileURL else { return [] }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directoryURL.path, isDirectory: &isDir), isDir.boolValue else {
            return []
        }

        let scanSubfolders = UserDefaults.standard.object(forKey: "autoScanSubfolders") as? Bool ?? true
        let effectiveDepth = maxDepth ?? (scanSubfolders ? 4 : 1)
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .nameKey]
        guard let enumerator = fm.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        var results: [URL] = []
        for case let fileURL as URL in enumerator {
            if enumerator.level > effectiveDepth {
                enumerator.skipDescendants()
                continue
            }
            let ext = fileURL.pathExtension.lowercased()
            if videoExtensions.contains(ext) || audioExtensions.contains(ext) {
                if videoExtensions.contains(ext) {
                    let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
                    let fileSize = Int64(vals?.fileSize ?? 0)
                    if SilkMediaLibraryEngine.isEmptyOrNavigationDVDVOB(
                        fileName: fileURL.lastPathComponent,
                        fileSizeBytes: fileSize,
                        isKnownFileSize: vals?.fileSize != nil
                    ) {
                        continue
                    }
                }
                results.append(fileURL)
                if results.count >= maxCount {
                    break
                }
            }
        }

        // Natural sort order (e.g. Episode 01 before Episode 02, S01 before S02)
        results.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        return results
    }
}

public struct TrackItem: Identifiable, Sendable, Equatable {
    public let id: Int
    public let type: String // "audio", "sub", "video"
    public let title: String
    public let lang: String
    public let codec: String
    public let isExternal: Bool
    public let isSelected: Bool

    public var displayName: String {
        var parts: [String] = []
        let localizedLang = SilkLanguageHelper.localizedLanguageName(for: lang)

        if !title.isEmpty && !title.hasPrefix("Track #") && !title.hasPrefix("Subtitle #") && !title.hasPrefix("Audio #") {
            parts.append(title)
        } else if !localizedLang.isEmpty {
            parts.append(localizedLang)
        } else if !title.isEmpty {
            parts.append(title)
        }

        if !lang.isEmpty {
            parts.append("[\(lang.uppercased())]")
        }
        if !codec.isEmpty {
            parts.append("(\(codec))")
        }
        if isExternal {
            parts.append("[External]")
        }
        if parts.isEmpty {
            return "Track #\(id)"
        }
        return parts.joined(separator: " ")
    }
}

public struct ChapterItem: Identifiable, Sendable, Equatable {
    public let id: Int
    public let title: String
    public let time: Double

    public init(id: Int, title: String, time: Double) {
        self.id = id
        self.title = title
        self.time = time
    }

    /// Binary search for nearest chapter matching target time.
    public static func findNearest(in chapters: [ChapterItem], target: Double) -> ChapterItem? {
        guard !chapters.isEmpty else { return nil }
        if chapters.count == 1 { return chapters[0] }
        if target <= chapters[0].time { return chapters[0] }
        if target >= chapters[chapters.count - 1].time { return chapters[chapters.count - 1] }

        var low = 0
        var high = chapters.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let midTime = chapters[mid].time
            if midTime == target {
                return chapters[mid]
            } else if midTime < target {
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        let prev = chapters[max(0, high)]
        let next = chapters[min(chapters.count - 1, low)]
        return abs(prev.time - target) <= abs(next.time - target) ? prev : next
    }
}

public func formatPlaybackTime(_ seconds: Double) -> String {
    guard !seconds.isNaN && !seconds.isInfinite && seconds >= 0 else { return "00:00" }
    let total = Int(seconds)
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 {
        return String(format: "%02d:%02d:%02d", h, m, s)
    } else {
        return String(format: "%02d:%02d", m, s)
    }
}

public enum OSDNotification: Equatable, Sendable {
    case volume(Double, isMuted: Bool)
    case seek(targetTime: Double, offset: Double, duration: Double, isFrameStep: Bool = false)
    case playPause(isPlaying: Bool)
    case track(type: String, title: String)
    case pictureAdjustment(name: String, value: String)
    case screenshot(filename: String)
    case liveChannel(channelName: String, lineName: String, canonicalKey: String, logoUrl: String? = nil, customLogoPath: String? = nil)
}

/// Explicit playback presentation mode governing window geometry and UI chrome.
public enum PlaybackPresentationMode: Equatable, Sendable {
    case idle
    case video
    /// 100% 1.7.0 Free audio baseline: decoupled 380x380 square, right drawer handle (<), standard HUD
    case standardAudio
    /// Pro Edition: locked 520pt width, two-stage collapsible card/queue, embedded playlist
    case proMusic
}

/// Horizontal segmented sections inside the Media Inspector drawer.
public enum MediaInspectorSection: String, CaseIterable, Sendable {
    case overview
    case streams
    case stats
}

/// Abstract playback interface decoupling window manager & commands from the playback engine
@MainActor
public protocol PlayerControllable: AnyObject {
    var isLoaded: Bool { get }
    var isPlaying: Bool { get }
    var isAudioOnly: Bool { get }
    var isLiveStream: Bool { get }
    var isSeekable: Bool { get }
    var hasLiveChannelContext: Bool { get }
    func switchLiveChannel(delta: Int)
    func reconnectCurrentStream()
    var presentationMode: PlaybackPresentationMode { get }
    var isProMusicModeActive: Bool { get }
    var isMuted: Bool { get }
    var isFullscreen: Bool { get }
    var isHDRContent: Bool { get }
    var isHDREnabled: Bool { get }
    var isDolbyVision: Bool { get }
    var hdrFormatString: String { get }
    var speed: Double { get }
    var audioTracks: [TrackItem] { get }
    var subtitleTracks: [TrackItem] { get }
    var chapters: [ChapterItem] { get }
    var cachedDuration: Double { get }
    var isRemoteStream: Bool { get }
    var networkDownloadBytesPerSecond: Double { get }
    var isBufferingOverlayVisible: Bool { get }
    var showZeroBufferingSpeed: Bool { get }
    var audioDelay: Double { get }
    var subtitleDelay: Double { get }
    var subtitleScale: Double { get }
    var subtitleVerticalOffset: Double { get }
    var isAdjustingSubtitlePosition: Bool { get set }
    var videoAspectRatio: String { get }
    var videoWidth: Int { get }
    var videoHeight: Int { get }
    var displayVideoWidth: Int { get }
    var displayVideoHeight: Int { get }
    var videoRotation: Int { get }
    var effectiveAspectRatio: CGFloat { get }
    var isEffectiveVertical: Bool { get }
    var videoCodec: String { get }
    var videoFps: Double { get }
    var mediaTitle: String { get }
    var currentFilePath: String? { get }
    var selectedAudioTrackId: Int { get }
    var selectedSubtitleTrackId: Int { get }
    var hasActiveSoftSubtitleTrack: Bool { get }
    var isActiveSubtitleBitmapBased: Bool { get }
    var isInspectorVisible: Bool { get }
    var inspectorSection: MediaInspectorSection { get set }
    var mediaTelemetry: SilkMediaTelemetrySnapshot { get }
    var isPlaylistDrawerVisible: Bool { get }
    var onNextTrackRequested: (@MainActor () -> Void)? { get set }
    var onPreviousTrackRequested: (@MainActor () -> Void)? { get set }

    var transform: VideoTransform { get }
    func play()
    func pause()
    func togglePlayPause()
    func step(seconds: Double)
    func stepFrame(forward: Bool)
    func rotateVideo(clockwise: Bool)
    func setExactRotation(_ angle: Int)
    func resetVideoRotation()
    func toggleFlipHorizontal()
    func toggleFlipVertical()
    func updateRememberedWindowSize(_ contentSize: NSSize)
    func adjustVolume(by delta: Double)
    func handleScrollWheelVolume(deltaY: Double)
    func takeScreenshot()
    func takePosterScreenshot()
    func toggleMute()
    func cycleAudioTrack()
    func setAudioTrack(id: Int, notifyOSD: Bool)
    func cycleSubtitleTrack()
    func setSubtitleTrack(id: Int, notifyOSD: Bool)
    func enableSubtitles(notifyOSD: Bool)
    func openSubtitleDialog()
    func toggleFullscreen()
    func toggleHDR()
    func setHDREnabled(_ enabled: Bool)
    func setAmbientLetterboxEnabled(_ enabled: Bool)
    func setHardwareDynamicVisionEnabled(_ enabled: Bool)
    func setSpatialAudioEnabled(_ enabled: Bool)
    func setBitstreamPassthroughEnabled(_ enabled: Bool)
    func setSpeed(_ val: Double)
    func setAspectRatio(_ ratio: String)
    func adjustAudioDelay(by delta: Double)
    func resetAudioDelay()
    func adjustSubtitleDelay(by delta: Double)
    func resetSubtitleDelay()
    func adjustSubtitleScale(by delta: Double)
    func resetSubtitleScale()
    func setSubtitleScale(_ scale: Double)
    func adjustSubtitleVerticalOffset(by delta: Double)
    func resetSubtitleVerticalOffset()
    func setSubtitleVerticalOffset(_ offset: Double)
    var isFastForwarding2x: Bool { get }
    func startFastForward2x()
    func stopFastForward2x()
    func fitWindow(scale: Double)
    func resetWindowSize()
    func toggleInspector()
    func toggleInspectorToStreams()
    func refreshMediaTelemetry()
    func togglePlaylistDrawer()
    func toggleQuickChannelDock()
    func toggleMusicQueueCollapsed()
    func applyContentAspectRatioLock()
    func setFullscreenState(_ fullscreen: Bool)
    var isFullscreenTransitioning: Bool { get set }
    func renderCurrentFrameImmediately()
    func stop()
    func closePlaybackOrReturnToEmpty()
    func stopAndReturnToLibrary()
}

public extension PlayerControllable {
    var isLiveStream: Bool { false }
    var isSeekable: Bool { true }
    var hasLiveChannelContext: Bool { false }
    func switchLiveChannel(delta: Int) {}
    func reconnectCurrentStream() {}
    func toggleQuickChannelDock() {}
    var presentationMode: PlaybackPresentationMode {
        guard isAudioOnly || isLoaded || isPlaying else { return .idle }
        if !isAudioOnly { return .video }
        if SilkProLicenseEngine.shared.isProActive || PlayerWindowManager.isRunningTests {
            return .proMusic
        } else {
            return .standardAudio
        }
    }
    var isProMusicModeActive: Bool {
        presentationMode == .proMusic
    }
    var mediaTitle: String { "" }
    var currentFilePath: String? { nil }
    var videoCodec: String { "" }
    var videoFps: Double { 0.0 }
    var selectedAudioTrackId: Int { -1 }
    var selectedSubtitleTrackId: Int { -1 }
    var hasActiveSoftSubtitleTrack: Bool { selectedSubtitleTrackId > 0 && !subtitleTracks.isEmpty }
    var isActiveSubtitleBitmapBased: Bool { false }
    func enableSubtitles(notifyOSD: Bool) {}
    var mediaTelemetry: SilkMediaTelemetrySnapshot { SilkMediaTelemetrySnapshot() }
    var inspectorSection: MediaInspectorSection {
        get { .overview }
        set {}
    }
    func toggleInspectorToStreams() { toggleInspector() }
    func refreshMediaTelemetry() {}

    var transform: VideoTransform { VideoTransform() }
    var isFullscreenTransitioning: Bool {
        get { false }
        set {}
    }
    func renderCurrentFrameImmediately() {}
    func takePosterScreenshot() {}
    func toggleMusicQueueCollapsed() {}
    func fitWindow(scale: Double) {}
    func resetWindowSize() {}
    func applyContentAspectRatioLock() {}
    func setFullscreenState(_ fullscreen: Bool) {}
    func setExactRotation(_ angle: Int) {}
    func setAmbientLetterboxEnabled(_ enabled: Bool) {}
    func setHardwareDynamicVisionEnabled(_ enabled: Bool) {}
    func setSpatialAudioEnabled(_ enabled: Bool) {}
    func setBitstreamPassthroughEnabled(_ enabled: Bool) {}
    func resetVideoRotation() {}
    func updateRememberedWindowSize(_ contentSize: NSSize) {}
    func closePlaybackOrReturnToEmpty() {
        stop()
    }

    func stopAndReturnToLibrary() {
        closePlaybackOrReturnToEmpty()
    }
}

/// Pure mathematical geometry coordinate and size calculations for SilkPlayer.
public enum PlayerGeometry: Sendable {
    /// Objective physical minimum content size strictly preserving target aspect ratio and UI layout constraints:
    /// - Horizontal (aspect >= 1.0): Long edge (width) >= 640pt, Short edge (height) >= 360pt, exact aspect ratio.
    /// - Vertical (aspect < 1.0): Width >= 280pt (fits compact controls), height strictly aspect-driven,
    ///   capped at 55% of visible screen height to guarantee ample bidirectional resizing headroom.
    /// - Startup/Idle window: 640 x 360 base.
    public static func minimumContentSize(for aspect: CGFloat, screenVisibleHeight: CGFloat? = nil) -> NSSize {
        let safeAspect = max(0.001, aspect)
        if safeAspect < 1.0 {
            // 竖屏体系：宽为短边 (严格锁定 >= 280pt 容纳控制栏与红绿灯，严禁向后倒挂缩减为 200~222pt 玩具缩略图)
            // 高严格以视频高宽比为准则，上限受制于可见屏幕 85% 安全高度
            let baseW: CGFloat = 280.0
            var baseH = round(baseW / safeAspect)

            if let sH = screenVisibleHeight, sH > 0 {
                let maxSafeH = floor(sH * 0.85)
                if baseH > maxSafeH {
                    baseH = maxSafeH
                }
            }
            return NSSize(width: baseW, height: baseH)
        } else {
            // 横屏体系：宽为长边 (>= 640pt)，高为短边 (>= 360pt)，且严格以适配视频高宽比为准则
            let baseW: CGFloat = 640.0
            let targetH = round(baseW / safeAspect)
            if targetH < 360.0 {
                let clampedH: CGFloat = 360.0
                let clampedW = round(clampedH * safeAspect)
                return NSSize(width: clampedW, height: clampedH)
            } else {
                return NSSize(width: baseW, height: targetH)
            }
        }
    }

    /// Maximum safe content size for window maximization:
    /// Fills 100% of the visible desktop working bounds along the limiting dimension while strictly preserving video aspect ratio.
    public static func maximizedContentSize(for aspect: CGFloat, screenVisibleSize: NSSize) -> NSSize {
        let safeAspect = max(0.001, aspect)
        let screenAspect = screenVisibleSize.width / max(1.0, screenVisibleSize.height)

        if safeAspect >= screenAspect {
            let targetW = screenVisibleSize.width
            let targetH = min(screenVisibleSize.height, round(targetW / safeAspect))
            return NSSize(width: round(targetW), height: round(targetH))
        } else {
            let targetH = screenVisibleSize.height
            let targetW = min(screenVisibleSize.width, round(targetH * safeAspect))
            return NSSize(width: round(targetW), height: round(targetH))
        }
    }

    /// Objective physical maximum safe content size preserving target aspect ratio and natural desktop breathing margins:
    /// - Vertical (aspect < 1.0): fills 100% of visible screen height top-to-bottom like QuickTime Player
    /// - Horizontal (aspect >= 1.0): capped at 85% of visible screen height
    public static func maximumSafeContentSize(for aspect: CGFloat, screenVisibleSize: NSSize) -> NSSize {
        let safeAspect = max(0.001, aspect)
        let isVertical = safeAspect < 1.0
        let maxSafeH = isVertical ? floor(screenVisibleSize.height) : floor(screenVisibleSize.height * 0.85)
        let maxSafeW = floor(screenVisibleSize.width * 0.88)

        var targetW = maxSafeW
        var targetH = round(targetW / safeAspect)

        if targetH > maxSafeH {
            targetH = maxSafeH
            targetW = round(targetH * safeAspect)
        }
        if targetW > maxSafeW {
            targetW = maxSafeW
            targetH = round(targetW / safeAspect)
        }
        return NSSize(width: targetW, height: targetH)
    }

    /// Pure mathematical calculation for target window content size upon video rotation
    /// Combines aspect fitting, orientation memory, and proportional clamping within safe screen limits.
    public static func calculateRotationTargetSize(
        currentContentSize: NSSize,
        targetAspect: CGFloat,
        isTargetVertical: Bool,
        rememberedSize: NSSize?,
        screenVisibleSize: NSSize
    ) -> NSSize {
        let safeAspect = max(0.001, targetAspect)
        let minSafe = minimumContentSize(for: safeAspect, screenVisibleHeight: screenVisibleSize.height)
        let maxSafe = maximumSafeContentSize(for: safeAspect, screenVisibleSize: screenVisibleSize)

        var targetW: CGFloat
        var targetH: CGFloat

        if let remembered = rememberedSize, remembered.width > 0, remembered.height > 0 {
            if isTargetVertical {
                targetH = remembered.height
                targetW = round(targetH * safeAspect)
            } else {
                targetW = remembered.width
                targetH = round(targetW / safeAspect)
            }
        } else {
            let curArea = max(640.0 * 360.0, currentContentSize.width * currentContentSize.height)
            targetW = round(sqrt(curArea * safeAspect))
            targetH = round(targetW / safeAspect)
        }

        // Clamp against maxSafeContentSize proportionally
        if targetH > maxSafe.height {
            targetH = maxSafe.height
            targetW = round(targetH * safeAspect)
        }
        if targetW > maxSafe.width {
            targetW = maxSafe.width
            targetH = round(targetW / safeAspect)
        }

        // Clamp against minimumContentSize proportionally
        if targetW < minSafe.width {
            targetW = minSafe.width
            targetH = round(targetW / safeAspect)
        }
        if targetH < minSafe.height {
            targetH = minSafe.height
            targetW = round(targetH * safeAspect)
        }

        return NSSize(width: targetW, height: targetH)
    }

    /// Computes initial adaptive video window content size within desktop safe bounds.
    public static func adaptiveVideoContentSize(
        for aspect: CGFloat,
        isVertical: Bool,
        rawVideoWidth: CGFloat,
        screenVisibleSize: NSSize
    ) -> NSSize {
        let safeAspect = max(0.001, aspect)
        let minSz = minimumContentSize(for: safeAspect, screenVisibleHeight: screenVisibleSize.height)
        let maxSafe = maximumSafeContentSize(for: safeAspect, screenVisibleSize: screenVisibleSize)

        var targetContentW: CGFloat
        var targetContentH: CGFloat

        if isVertical {
            // 对齐 QuickTime Player：竖屏默认上下顶格铺满屏幕可用高度（从菜单栏底边到 Dock 顶边）
            let idealH = floor(screenVisibleSize.height)
            targetContentH = min(max(idealH, minSz.height), maxSafe.height)
            targetContentW = round(targetContentH * safeAspect)
            if targetContentW > maxSafe.width {
                targetContentW = maxSafe.width
                targetContentH = round(targetContentW / safeAspect)
            }
            if targetContentW < minSz.width {
                targetContentW = minSz.width
                targetContentH = round(targetContentW / safeAspect)
            }
        } else {
            let idealW = round(min(rawVideoWidth, screenVisibleSize.width * 0.70))
            targetContentW = max(minSz.width, min(maxSafe.width, idealW))
            targetContentH = round(targetContentW / safeAspect)

            if targetContentH > maxSafe.height {
                targetContentH = maxSafe.height
                targetContentW = round(targetContentH * safeAspect)
            }
            if targetContentW < minSz.width {
                targetContentW = minSz.width
                targetContentH = minSz.height
            }
        }

        return NSSize(width: targetContentW, height: targetContentH)
    }

    /// Computes aspect-locked window content size as a fraction (`0.5`, `0.75`, `1.0`) of the
    /// video's full-frame edge-to-edge fit (`maximizedContentSize`), clamped to `minimumContentSize`
    /// so playback never crops edges or subtitles.
    public static func windowPresetContentSize(
        fraction: CGFloat,
        aspect: CGFloat,
        screenVisibleSize: NSSize
    ) -> NSSize {
        let safeAspect = max(0.001, aspect)
        let clampedFraction = min(1.0, max(0.1, fraction))
        let minSz = minimumContentSize(for: safeAspect, screenVisibleHeight: screenVisibleSize.height)
        let maxSz = maximizedContentSize(for: safeAspect, screenVisibleSize: screenVisibleSize)

        if clampedFraction >= 0.999 {
            return maxSz
        }

        var targetW: CGFloat
        var targetH: CGFloat
        if safeAspect < 1.0 {
            targetH = round(maxSz.height * clampedFraction)
            targetW = round(targetH * safeAspect)
        } else {
            targetW = round(maxSz.width * clampedFraction)
            targetH = round(targetW / safeAspect)
        }

        if targetW < minSz.width {
            targetW = minSz.width
            targetH = round(targetW / safeAspect)
        }
        if targetH < minSz.height {
            targetH = minSz.height
            targetW = round(targetH * safeAspect)
        }
        if targetW > maxSz.width {
            targetW = maxSz.width
            targetH = round(targetW / safeAspect)
        }
        if targetH > maxSz.height {
            targetH = maxSz.height
            targetW = round(targetH * safeAspect)
        }
        if targetW > maxSz.width { targetW = maxSz.width }
        if targetH > maxSz.height { targetH = maxSz.height }

        return NSSize(width: targetW, height: targetH)
    }

    public struct WindowScalePresetState: Equatable, Sendable {
        public let isEnabled: Bool
        public let isCurrent: Bool
    }

    /// Evaluates whether a window size preset item is currently active and legally reachable
    /// without exceeding desktop edge bounds (`maxSize`) or violating UI minimum limits (`minSize`).
    public static func windowPresetMenuState(
        targetSize: NSSize,
        currentSize: NSSize,
        minSize: NSSize,
        maxSize: NSSize,
        tolerance: CGFloat = 2.0
    ) -> WindowScalePresetState {
        let isCurrent = abs(currentSize.width - targetSize.width) <= tolerance &&
                        abs(currentSize.height - targetSize.height) <= tolerance
        let isAtMaxBounds = currentSize.width >= maxSize.width - tolerance &&
                            currentSize.height >= maxSize.height - tolerance
        let targetAtOrBeyondMax = targetSize.width >= maxSize.width - tolerance &&
                                  targetSize.height >= maxSize.height - tolerance
        let isAtMinBounds = currentSize.width <= minSize.width + tolerance &&
                            currentSize.height <= minSize.height + tolerance
        let targetAtOrBelowMin = targetSize.width <= minSize.width + tolerance &&
                                 targetSize.height <= minSize.height + tolerance

        let cannotEnlarge = isAtMaxBounds && targetAtOrBeyondMax
        let cannotShrink = isAtMinBounds && targetAtOrBelowMin
        return WindowScalePresetState(
            isEnabled: !isCurrent && !cannotEnlarge && !cannotShrink,
            isCurrent: isCurrent
        )
    }
}

public struct PlaylistDrawerDimensions: Sendable {
    /// Calculates adaptive playlist drawer width based on viewport width and fullscreen state
    /// - Parameters:
    ///   - viewportWidth: Current window or display width
    ///   - isFullscreen: Whether the player is currently in macOS fullscreen mode
    /// - Returns: Clamped adaptive width for the drawer
    public static func drawerWidth(for viewportWidth: CGFloat, isFullscreen: Bool) -> CGFloat {
        if isFullscreen {
            // Fullscreen mode: clamped between 250 and 340, scaling at ~18% of viewport
            return min(max(viewportWidth * 0.18, 250), 340)
        } else {
            // Windowed mode:
            // For compact / portrait windows (viewportWidth <= 480), clamp to 200..230 to balance
            // drawer content breathing room with leaving ample video/canvas tapping room (>140pt).
            // For standard / landscape windows, drawer scales at ~25% of window width, clamped to 200..280.
            if viewportWidth <= 480 {
                return min(max(viewportWidth * 0.55, 200), 230)
            } else {
                return min(max(viewportWidth * 0.25, 200), 280)
            }
        }
    }
}
