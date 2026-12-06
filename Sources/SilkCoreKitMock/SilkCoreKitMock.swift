import AppKit
import AVFoundation
import AudioToolbox
import Combine
import CoreAudio
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import Metal
import MetalKit
import QuartzCore
import SwiftUI
import VideoToolbox

// MARK: - Playback State & Metadata
public enum SilkPlaybackState: Sendable, Equatable {
    case idle
    case loading
    case readyToPlay
    case playing
    case paused
    case buffering
    case ended
    case failed(String)
}

public struct SilkTrackInfo: Identifiable, Sendable, Equatable {
    public let id: Int32
    public let mediaType: AVMediaType
    public let name: String
    public let language: String
    public let isDefault: Bool
    public let rotation: Int
    public let bitDepth: Int
    public let codecName: String

    public init(
        id: Int32 = 0,
        mediaType: AVMediaType = .video,
        name: String = "",
        language: String = "",
        isDefault: Bool = false,
        rotation: Int = 0,
        bitDepth: Int = 8,
        codecName: String = ""
    ) {
        self.id = id
        self.mediaType = mediaType
        self.name = name
        self.language = language
        self.isDefault = isDefault
        self.rotation = rotation
        self.bitDepth = bitDepth
        self.codecName = codecName
    }
}

public struct MetalTransformUniforms: Sendable, Equatable {
    public var rotation: Int32
    public var flipH: Int32
    public var flipV: Int32
    public var padding: Int32

    public init(rotation: Int32 = 0, flipH: Int32 = 0, flipV: Int32 = 0) {
        self.rotation = rotation
        self.flipH = flipH
        self.flipV = flipV
        self.padding = 0
    }
}

@MainActor
public protocol SilkEngineDelegate: AnyObject {
    func engineDidUpdateState(_ state: SilkPlaybackState)
    func engineDidUpdateTime(currentTime: TimeInterval, duration: TimeInterval)
    func engineDidFinishPlayback(error: (any Error)?)
    func engineDidUpdateBuffering(progress: Double)
    func engineDidReceiveSubtitleCue(_ cue: SubtitleCue)
    func engineDidClearSubtitles(at time: TimeInterval)
}

extension SilkEngineDelegate {
    public func engineDidReceiveSubtitleCue(_ cue: SubtitleCue) {}
    public func engineDidClearSubtitles(at time: TimeInterval) {}
}

@MainActor
public class SilkMetalRenderView: NSView {
    public var isDolbyVision: Bool = false
    public var isHDR10: Bool = false
    public var targetAspect: CGFloat? = 16.0 / 9.0
    public var transformUniforms = MetalTransformUniforms()
    public var videoRotation: Int = 0
    public var currentPixelBuffer: CVPixelBuffer? = nil
    public var isWindowOccluded: Bool = false
    public var isFullscreenTransitioning: Bool = false
    public var isQualityEnhancementEnabled: Bool = false
    public var isQualityEnhanceProEnabled: Bool = false
    public var isAmbientLetterboxEnabled: Bool = false

    public func renderCurrentFrameImmediately() {}
    public func updateMetalGeometry() {}
    public func updateMetalGeometryAndRedraw() {}
    public func updateColorPipeline() {}
    public func clear() {}

    override public func hitTest(_ point: NSPoint) -> NSView? {
        return nil
    }
}

@MainActor
public final class SilkPlayerEngine: ObservableObject {
    public let renderView = SilkMetalRenderView()
    @Published public private(set) var isPlaying: Bool = false
    public var preferredAudioOutputChannels: Int = 0
    public var currentAudioChannels: Int = 2
    public weak var delegate: (any SilkEngineDelegate)?
    public var duration: TimeInterval = 0.0
    @Published public private(set) var currentTime: TimeInterval = 0.0
    public var videoWidth: Int = 1920
    public var videoHeight: Int = 1080
    public var displayVideoWidth: Int = 1920
    public var displayVideoHeight: Int = 1080
    public var videoFps: Double = 60.0
    public var videoCodecName: String = "hevc"
    public var isDolbyVision: Bool = false
    public var dolbyVisionProfile: Int = 0
    public var mediaTracks: [SilkMediaTrack] = []
    public var chapters: [SilkChapter] = []
    public var hasVideo: Bool = true
    public var hasAudio: Bool = true
    public var attachedPictureData: Data? = nil
    public var volume: Float = 1.0
    public var isMuted: Bool = false
    public var playbackRate: Double = 1.0
    public var isAmbientLetterboxEnabled: Bool = false
    public var isQualityEnhanceProEnabled: Bool = false
    public var isSpatialAudioEnabled: Bool = false
    public var isBitstreamPassthroughEnabled: Bool = false
    public var mediaTelemetrySnapshot: SilkMediaTelemetrySnapshot { SilkMediaTelemetrySnapshot() }

    public static func evaluateAudioRouteChangeNeedsReconfigure(
        mode: String,
        currentChannels: UInt32,
        rawStreamChannels: Int,
        preferredChannels: Int?,
        newDevicePhysicalChannels: Int,
        isBitstreamPassthroughEnabled: Bool,
        isBitStreamCompatibleCodec: Bool,
        newDeviceSupportsBitstreamPassthrough: Bool
    ) -> Bool {
        if mode == "hogPassthrough" {
            return true
        }
        if isBitstreamPassthroughEnabled, isBitStreamCompatibleCodec, newDeviceSupportsBitstreamPassthrough {
            return true
        }
        if mode == "lpcmAudioQueue" {
            let cap = max(2, newDevicePhysicalChannels)
            let requested = preferredChannels ?? rawStreamChannels
            let effective = min(max(2, requested), cap)
            let target: UInt32 = effective >= 7 ? 8 : (effective >= 5 ? 6 : 2)
            return target != currentChannels
        }
        return false
    }

    public init() {}
    public func open(url: URL) -> Bool { true }
    public func openAsync(url: URL, autoPlay: Bool = false, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        completion(true)
    }
    public func play() { isPlaying = true }
    public func pause() { isPlaying = false }
    public func stop() { isPlaying = false }
    public func close() { isPlaying = false }
    public func setVolume(_ val: Float) { volume = val }
    public func setPlaybackRate(_ rate: Double) { playbackRate = rate }
    public func stepFrame(forward: Bool) {}
    public func selectTrack(id: Int32, mediaType: AVMediaType) {}
    public func extractSubtitleCues(streamIndex: Int32) -> [SubtitleCue] { [] }
    public func currentFrameImage() async -> CGImage? { nil }
    public func requestSeek(to seconds: TimeInterval, exact: Bool = true) {}
    public func seek(to seconds: TimeInterval) {}
}

public enum SilkPlayerState: Sendable, Equatable, Hashable {
    case readyToPlay
    case buffering
    case bufferFinished
    case paused
    case playedToTheEnd
    case error
}

@MainActor
public protocol SilkPlayerLayerDelegate: AnyObject {
    func player(layer: SilkPlayerLayer, state: SilkPlayerState)
    func player(layer: SilkPlayerLayer, currentTime: TimeInterval, totalTime: TimeInterval)
    func player(layer: SilkPlayerLayer, finish error: (any Error)?)
    func player(layer: SilkPlayerLayer, bufferedCount: Int, consumeTime: TimeInterval)
    func player(layer: SilkPlayerLayer, didReceiveSubtitleCue cue: SubtitleCue)
    func player(layer: SilkPlayerLayer, didClearSubtitlesAt time: TimeInterval)
}

extension SilkPlayerLayerDelegate {
    public func player(layer: SilkPlayerLayer, didReceiveSubtitleCue cue: SubtitleCue) {}
    public func player(layer: SilkPlayerLayer, didClearSubtitlesAt time: TimeInterval) {}
}

public final class SilkPlayerOptions: @unchecked Sendable {
    public var hardwareDecode: Bool = true
    public var asynchronousDecompression: Bool = true
    public var isAccurateSeek: Bool = true
    public var preferredForwardBufferDuration: Double = 0.8
    public var maxBufferDuration: Double = 2.0
    public var videoAdaptable: Bool = false
    public var autoRotate: Bool = true
    public var autoSelectEmbedSubtitle: Bool = true
    public var isSeekImageSubtitle: Bool = true
    public var display: DisplayMode = .plane
    public var startPlayTime: Double = 0.0

    public enum DisplayMode: Sendable, Equatable, Hashable {
        case plane
    }

    public init() {}
}

public struct SilkDoviInfo: Sendable {
    public let dv_profile: Int
    public let dv_level: Int
    public let dv_compatibility_id: Int

    public init(dv_profile: Int, dv_level: Int = 0, dv_compatibility_id: Int = 0) {
        self.dv_profile = dv_profile
        self.dv_level = dv_level
        self.dv_compatibility_id = dv_compatibility_id
    }
}

public class SilkMediaTrack: NSObject, @unchecked Sendable, MediaPlayerTrack {
    public let trackID: Int32
    public let mediaType: AVMediaType
    public let name: String
    public let languageCode: String?
    public var isEnabled: Bool
    public let rotation: Int
    public let dovi: SilkDoviInfo?
    public let isDoviProfile5: Bool
    public let isDoviProfile84: Bool
    public let isHLG: Bool
    public let isFullRange: Bool
    public let formatDescription: CMFormatDescription?
    public let codecName: String
    public let isImageSubtitle: Bool

    public init(
        trackID: Int32 = 0,
        mediaType: AVMediaType = .video,
        name: String = "",
        languageCode: String? = nil,
        isEnabled: Bool = false,
        rotation: Int = 0,
        dovi: SilkDoviInfo? = nil,
        isDoviProfile5: Bool = false,
        isDoviProfile84: Bool = false,
        isHLG: Bool = false,
        isFullRange: Bool = false,
        formatDescription: CMFormatDescription? = nil,
        codecName: String = "",
        isImageSubtitle: Bool = false
    ) {
        self.trackID = trackID
        self.mediaType = mediaType
        self.name = name
        self.languageCode = languageCode
        self.isEnabled = isEnabled
        self.rotation = rotation
        self.dovi = dovi
        self.isDoviProfile5 = isDoviProfile5
        self.isDoviProfile84 = isDoviProfile84
        self.isHLG = isHLG
        self.isFullRange = isFullRange
        self.formatDescription = formatDescription
        self.codecName = codecName
        self.isImageSubtitle = isImageSubtitle
        super.init()
    }
}

public struct SilkChapter: Sendable {
    public let title: String
    public let start: Double
    public init(title: String = "", start: Double = 0.0) {
        self.title = title
        self.start = start
    }
}

public struct SilkDynamicInfo: Sendable {
    public let metadata: [String: String]
    public init(metadata: [String: String] = [:]) {
        self.metadata = metadata
    }
}

@MainActor
public final class SilkPlayerWrapper: NSObject, ObservableObject {
    public let engine: SilkPlayerEngine
    public weak var layerDelegate: SilkPlayerLayer?
    public var view: NSView? { engine.renderView }
    public var playbackVolume: Float {
        get { engine.volume }
        set { engine.volume = newValue }
    }
    public var isMuted: Bool {
        get { engine.isMuted }
        set { engine.isMuted = newValue }
    }
    public var playbackRate: Float {
        get { Float(engine.playbackRate) }
        set { engine.playbackRate = Double(newValue) }
    }
    public var isAmbientLetterboxEnabled: Bool = false
    public var nominalFrameRate: Float { Float(engine.videoFps) }
    public var naturalSize: CGSize { CGSize(width: engine.videoWidth, height: engine.videoHeight) }
    public var chapters: [SilkChapter] { engine.chapters }
    public var dynamicInfo: SilkDynamicInfo? { nil }
    public var hasVideo: Bool { engine.hasVideo }
    public var isAudioOnly: Bool { !engine.hasVideo && engine.hasAudio }
    public var attachedPictureData: Data? { engine.attachedPictureData }
    public var audioRhythmBands: [Float] { [0.4, 0.6, 0.3, 0.7, 0.5, 0.4, 0.3] }
    public var subtitleDataSouce: SubtitleDataSouce? { nil }

    public init(engine: SilkPlayerEngine = SilkPlayerEngine()) {
        self.engine = engine
        super.init()
    }

    public func stepFrame(forward: Bool) {}
    public func tracks(mediaType: AVMediaType) -> [SilkMediaTrack] { [] }
    public func select(track: SilkMediaTrack) {}
    public func select(track: any MediaPlayerTrack, completion: (@MainActor @Sendable () -> Void)? = nil) {
        completion?()
    }
    public func thumbnailImageAtCurrentTime() async -> CGImage? { nil }
    public func deselectTrack(mediaType: AVMediaType) {}
}

@MainActor
public final class SilkPlayerLayer: NSObject, SilkEngineDelegate {
    public let player: SilkPlayerWrapper
    public weak var delegate: (any SilkPlayerLayerDelegate)?
    public let options: SilkPlayerOptions

    public var hasVideo: Bool { player.hasVideo }
    public var isAudioOnly: Bool { player.isAudioOnly }
    public var attachedPictureData: Data? { player.attachedPictureData }
    public var audioRhythmBands: [Float] { player.audioRhythmBands }
    public var isQualityEnhancementEnabled: Bool = false
    public var isQualityEnhanceProEnabled: Bool = false
    public var isSpatialAudioEnabled: Bool = false
    public var isBitstreamPassthroughEnabled: Bool = false
    public var isAmbientLetterboxEnabled: Bool = false
    public var mediaTelemetrySnapshot: SilkMediaTelemetrySnapshot { player.engine.mediaTelemetrySnapshot }

    public init(options: SilkPlayerOptions = SilkPlayerOptions(), delegate: (any SilkPlayerLayerDelegate)? = nil) {
        self.options = options
        self.delegate = delegate
        self.player = SilkPlayerWrapper()
        super.init()
    }

    public convenience init(url: URL, options: SilkPlayerOptions = SilkPlayerOptions(), delegate: (any SilkPlayerLayerDelegate)? = nil) {
        self.init(options: options, delegate: delegate)
    }

    public func open(url: URL) -> Bool { true }
    public func openAsync(url: URL, autoPlay: Bool = false, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        completion(true)
    }
    public func play() {}
    public func pause() {}
    public func stop() {}
    public func close() {}
    public func requestSeek(time: Double, exact: Bool = true) {}
    public func seek(time: Double, autoPlay: Bool = true, completion: ((Bool) -> Void)? = nil) {
        completion?(true)
    }
    public func engineDidUpdateState(_ state: SilkPlaybackState) {}
    public func engineDidUpdateTime(currentTime: TimeInterval, duration: TimeInterval) {}
    public func engineDidFinishPlayback(error: (any Error)?) {}
    public func engineDidUpdateBuffering(progress: Double) {}
    public func engineDidReceiveSubtitleCue(_ cue: SubtitleCue) {}
}

// MARK: - Subtitles & Models
public enum VerticalAlign: Sendable, Equatable, Hashable {
    case top
    case center
    case bottom
}

public struct TextPosition: Sendable {
    public var verticalAlign: VerticalAlign
    public init(verticalAlign: VerticalAlign = .bottom) {
        self.verticalAlign = verticalAlign
    }
}

public struct SubtitlePart: Identifiable, @unchecked Sendable {
    public let id: UUID
    public var image: NSImage?
    public var origin: CGPoint
    public var text: NSAttributedString?
    public var textPosition: TextPosition?

    public init(
        id: UUID = UUID(),
        image: NSImage? = nil,
        origin: CGPoint = .zero,
        text: NSAttributedString? = nil,
        textPosition: TextPosition? = nil
    ) {
        self.id = id
        self.image = image
        self.origin = origin
        self.text = text
        self.textPosition = textPosition
    }
}

public struct SubtitleCue: @unchecked Sendable {
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let text: String
    public let attributedText: NSAttributedString?
    public let image: NSImage?
    public let origin: CGPoint
    public let position: TextPosition?

    public init(
        startTime: TimeInterval = 0,
        endTime: TimeInterval = 0,
        text: String = "",
        attributedText: NSAttributedString? = nil,
        image: NSImage? = nil,
        origin: CGPoint = .zero,
        position: TextPosition? = nil
    ) {
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
        self.attributedText = attributedText
        self.image = image
        self.origin = origin
        self.position = position
    }
}

public class SubtitleInfo: Identifiable, @unchecked Sendable {
    public let id: UUID
    public var subtitleID: String
    public var name: String
    public var languageCode: String?
    public var isEnabled: Bool
    public var isExternal: Bool
    public var isForced: Bool
    public var cues: [SubtitleCue]

    public init(
        id: UUID = UUID(),
        subtitleID: String = "",
        name: String = "",
        languageCode: String? = nil,
        isEnabled: Bool = false,
        isExternal: Bool = false,
        isForced: Bool = false,
        cues: [SubtitleCue] = []
    ) {
        self.id = id
        self.subtitleID = subtitleID
        self.name = name
        self.languageCode = languageCode
        self.isEnabled = isEnabled
        self.isExternal = isExternal
        self.isForced = isForced
        self.cues = cues
    }
}

public class URLSubtitleInfo: SubtitleInfo, @unchecked Sendable {
    public let downloadURL: URL

    public init(url: URL) {
        self.downloadURL = url
        super.init(
            subtitleID: url.lastPathComponent,
            name: url.deletingPathExtension().lastPathComponent,
            languageCode: nil,
            isEnabled: true,
            isExternal: true
        )
    }
}

public struct SubtitleDataSouce: Sendable {
    public var infos: [SubtitleInfo]
    public init(infos: [SubtitleInfo] = []) {
        self.infos = infos
    }
}

public protocol MediaPlayerTrack: AnyObject {
    var trackID: Int32 { get }
    var name: String { get }
    var languageCode: String? { get }
    var isEnabled: Bool { get set }
}

public class FFmpegAssetTrack: SubtitleInfo, MediaPlayerTrack, @unchecked Sendable {
    public var trackID: Int32
    public var codecName: String
    public var isImageSubtitle: Bool

    public init(
        trackID: Int32,
        name: String,
        languageCode: String?,
        codecName: String = "",
        isImageSubtitle: Bool = false,
        isForced: Bool = false
    ) {
        self.trackID = trackID
        self.codecName = codecName
        self.isImageSubtitle = isImageSubtitle
        super.init(
            subtitleID: "\(trackID)",
            name: name,
            languageCode: languageCode,
            isEnabled: false,
            isExternal: false,
            isForced: isForced
        )
    }
}

public enum SilkSubtitleParser {
    public static func decodeString(from data: Data) -> String? { String(data: data, encoding: .utf8) }
    public static func parse(url: URL) -> [SubtitleCue] { [] }
    public static func parseSRT(_ text: String) -> [SubtitleCue] { [] }
    public static func parseVTT(_ text: String) -> [SubtitleCue] { [] }
    public static func parseASS(_ text: String) -> [SubtitleCue] { [] }
    public static func cleanSubtitleText(_ s: String) -> String { s }
    public static func parseASSPosition(from text: String) -> TextPosition? {
        if text.contains("\\an7") || text.contains("\\an8") || text.contains("\\an9") {
            return TextPosition(verticalAlign: .top)
        } else if text.contains("\\an4") || text.contains("\\an5") || text.contains("\\an6") {
            return TextPosition(verticalAlign: .center)
        } else if text.contains("\\an1") || text.contains("\\an2") || text.contains("\\an3") {
            return TextPosition(verticalAlign: .bottom)
        }
        return nil
    }
    public static func makeCinemaAttributedText(_ text: String) -> NSAttributedString { NSAttributedString(string: text) }
    public static func resolveCinemaSubtitleFont(
        size: CGFloat,
        weight: NSFont.Weight = .bold,
        traits: NSFontDescriptor.SymbolicTraits = []
    ) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if !traits.isEmpty {
            let desc = base.fontDescriptor.withSymbolicTraits(traits)
            if let f = NSFont(descriptor: desc, size: size) { return f }
        }
        return base
    }
    public static func parse(data: Data, fileExtension ext: String) -> [SubtitleCue] { [] }
    public static func parseMicroDVD(_ text: String) -> [SubtitleCue] { [] }
    public static func parseSAMI(_ text: String) -> [SubtitleCue] { [] }
    public static func parseLRC(_ text: String) -> [SubtitleCue] { [] }
}

@MainActor
public final class SilkSubtitleModel: ObservableObject {
    nonisolated public static let supportedSubtitleExtensions: Set<String> = ["ass", "ssa", "srt", "vtt", "sub", "smi", "lrc"]
    @Published public var parts: [SubtitlePart] = []
    @Published public var subtitleInfos: [SubtitleInfo] = []
    @Published public var selectedSubtitleInfo: SubtitleInfo? = nil {
        didSet {
            updateActiveSubtitles()
        }
    }
    @Published public var subtitleDelay: Double = 0.0
    @Published public var url: URL? = nil
    public var onExternalSubtitlesLoaded: (@MainActor () -> Void)? = nil
    private var lastQueryTime: Double = 0.0

    public init() {}
    public func addSubtitle(info: SubtitleInfo) {
        subtitleInfos.append(info)
    }
    public func subtitle(currentTime: Double) -> [SubtitlePart] {
        self.lastQueryTime = currentTime
        let effectiveTime = currentTime + subtitleDelay
        guard let activeInfo = selectedSubtitleInfo else {
            if !parts.isEmpty { parts.removeAll() }
            return []
        }
        let matching = activeInfo.cues.filter { $0.startTime <= effectiveTime && effectiveTime <= $0.endTime }
        let newParts = matching.map { cue in
            SubtitlePart(
                image: cue.image,
                origin: cue.origin,
                text: cue.attributedText ?? NSAttributedString(string: cue.text),
                textPosition: cue.position
            )
        }
        var isDifferent = (parts.count != newParts.count)
        if !isDifferent {
            for i in 0..<parts.count {
                if parts[i].text?.string != newParts[i].text?.string ||
                   parts[i].image !== newParts[i].image ||
                   parts[i].origin != newParts[i].origin ||
                   parts[i].textPosition?.verticalAlign != newParts[i].textPosition?.verticalAlign {
                    isDifferent = true
                    break
                }
            }
        }
        if isDifferent {
            self.parts = newParts
        }
        return newParts
    }
    public func updateActiveSubtitles() {
        _ = subtitle(currentTime: lastQueryTime)
    }
    public func clearLiveBitmapCues(at time: TimeInterval) {
        guard let active = selectedSubtitleInfo else { return }
        var changed = false
        for i in active.cues.indices {
            let existing = active.cues[i]
            if existing.image != nil && existing.startTime <= time + 0.05 && existing.endTime > time {
                active.cues[i] = SubtitleCue(
                    startTime: existing.startTime,
                    endTime: max(existing.startTime, time),
                    text: existing.text,
                    attributedText: existing.attributedText,
                    image: existing.image,
                    origin: existing.origin,
                    position: existing.position
                )
                changed = true
            }
        }
        if changed {
            updateActiveSubtitles()
        }
    }
    public func appendLiveCue(_ cue: SubtitleCue) {
        guard let active = selectedSubtitleInfo else { return }
        if cue.image != nil {
            for i in active.cues.indices {
                let existing = active.cues[i]
                if existing.image != nil && existing.startTime < cue.startTime - 0.05 && existing.endTime > cue.startTime {
                    active.cues[i] = SubtitleCue(
                        startTime: existing.startTime,
                        endTime: cue.startTime,
                        text: existing.text,
                        attributedText: existing.attributedText,
                        image: existing.image,
                        origin: existing.origin,
                        position: existing.position
                    )
                }
            }
        }
        let isDuplicate = active.cues.contains { existing in
            guard abs(existing.startTime - cue.startTime) < 0.05 else { return false }
            if existing.image != nil || cue.image != nil {
                guard existing.image != nil, cue.image != nil else { return false }
                let sameOrigin = abs(existing.origin.x - cue.origin.x) < 1.0 && abs(existing.origin.y - cue.origin.y) < 1.0
                let sameSize = existing.image?.size == cue.image?.size
                return sameOrigin && sameSize
            } else {
                let samePosition = existing.position == nil || cue.position == nil || existing.position?.verticalAlign == cue.position?.verticalAlign
                return existing.text == cue.text && samePosition
            }
        }
        if !isDuplicate {
            let needsSort = active.cues.last.map { cue.startTime < $0.startTime } ?? false
            active.cues.append(cue)
            if needsSort {
                active.cues.sort(by: { $0.startTime < $1.startTime })
            }
            updateActiveSubtitles()
        }
    }
    nonisolated public static func findCompanionSubtitles(for url: URL) -> [URL] {
        guard url.isFileURL else { return [] }
        let fm = FileManager.default
        let parentDir = url.deletingLastPathComponent()
        let baseName = url.deletingPathExtension().lastPathComponent.lowercased()
        guard let contents = try? fm.contentsOfDirectory(at: parentDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return []
        }
        return contents.filter { fileURL in
            let ext = fileURL.pathExtension.lowercased()
            guard supportedSubtitleExtensions.contains(ext) else { return false }
            let name = fileURL.deletingPathExtension().lastPathComponent.lowercased()
            return name == baseName || name.hasPrefix(baseName + ".") || name.hasPrefix(baseName + "_") || name.hasPrefix(baseName + "-")
        }
    }
    nonisolated public static func parseLanguageAndName(from rawName: String) -> (displayName: String, languageCode: String?) {
        (rawName, nil)
    }
}

public typealias SubtitleModel = SilkSubtitleModel
public typealias SilkThumbEngine = SilkThumbnailEngine

@MainActor
public final class SilkThumbnailEngine: ObservableObject {
    public static let shared = SilkThumbnailEngine()

    @Published public private(set) var activeThumbnail: NSImage? = nil
    @Published public private(set) var activeThumbnailTime: Double = -1.0
    @Published public private(set) var isLoading: Bool = false

    public init() {}
    public func prepare(for filePath: String?) {}
    public func setScrubbing(_ active: Bool, videoWidth: Int = 0) {}
    public func requestThumbnail(for filePath: String?, at time: Double) {}
    public func clearCurrent() {}
    public func reset() {}
    public func captureScreenshot(for filePath: String?, at time: Double) async -> NSImage? { nil }
    public func captureScreenshotCGImage(for filePath: String?, at time: Double) async -> CGImage? { nil }
    public func captureScreenshotSync(for filePath: String?, at time: Double) -> NSImage? { nil }
}

extension SilkPlayerEngine: @unchecked Sendable {}
extension SilkPlayerWrapper: @unchecked Sendable {}
extension SilkPlayerLayer: @unchecked Sendable {}
extension SilkSubtitleModel: @unchecked Sendable {}
extension SilkThumbnailEngine: @unchecked Sendable {}

// MARK: - Pro Licensing & Unified Library API Mocks (CI Only)

public struct SilkProReceipt: Codable, Sendable, Equatable {
    public let keyId: String
    public let licenseKeyMask: String
    public let planName: String
    public let maxDevices: Int
    public let deviceCount: Int
    public let hardwareId: String
    public let issuedAt: Date
    public let expiresAt: Date?
    public let rawToken: String

    public init(
        keyId: String,
        licenseKeyMask: String,
        planName: String = "SilkPlayer Pro",
        maxDevices: Int = 3,
        deviceCount: Int = 1,
        hardwareId: String,
        issuedAt: Date = Date(),
        expiresAt: Date? = nil,
        rawToken: String
    ) {
        self.keyId = keyId
        self.licenseKeyMask = licenseKeyMask
        self.planName = planName
        self.maxDevices = maxDevices
        self.deviceCount = deviceCount
        self.hardwareId = hardwareId
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
        self.rawToken = rawToken
    }
}

public enum SilkProLicenseStatus: Sendable, Equatable {
    case unlicensed
    case activated(SilkProReceipt)
    case invalid(String)

    public var isProActive: Bool {
        if case .activated = self { return true }
        return false
    }

    public var receipt: SilkProReceipt? {
        if case let .activated(r) = self { return r }
        return nil
    }
}

public enum SilkProActivationResult: Sendable, Equatable {
    case success(SilkProReceipt)
    case failure(String)
}

public enum SilkLicenseVerificationError: Error, Sendable, Equatable {
    case malformedToken
    case malformedEncoding
    case invalidPublicKey
    case invalidSignature
    case malformedPayload
    case expired
    case hardwareMismatch

    public var localizedMessage: String { "Mock license verification error." }
}

@MainActor
public final class SilkProLicenseEngine: ObservableObject {
    public static let shared = SilkProLicenseEngine()
    public static let defaultPublicKeyBase64 = ""
    public static let defaultEndpointBase = "https://silkplayer.com/api/license"

    @Published public private(set) var status: SilkProLicenseStatus = .unlicensed
    @Published public private(set) var isProcessing: Bool = false
    @Published public private(set) var lastErrorMessage: String? = nil
    @Published public var purchaseURLString: String = ""

    public var activationEndpoint: String
    public let hardwareId: String

    public var isProActive: Bool { status.isProActive }
    public var activeReceipt: SilkProReceipt? { status.receipt }
    public var purchaseURL: URL? {
        let trimmed = purchaseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme?.lowercased() == "https" else { return nil }
        return url
    }

    public init(
        publicKeyBase64: String = "",
        endpointBase: String = SilkProLicenseEngine.defaultEndpointBase,
        hardwareId: String? = nil,
        usePersistentStorage: Bool? = nil
    ) {
        self.activationEndpoint = endpointBase
        self.hardwareId = hardwareId ?? "mock-hw-id"
    }

    public static func resolveHardwareFingerprint() -> String { "mock-hw-id" }

    public func verifySignedToken(_ token: String) -> Result<SilkProReceipt, SilkLicenseVerificationError> {
        .failure(.malformedToken)
    }

    @discardableResult
    public func activate(licenseKey rawInput: String) async -> SilkProActivationResult {
        let msg = "Mock license engine in CI build."
        lastErrorMessage = msg
        return .failure(msg)
    }

    public func deactivate() async {
        status = .unlicensed
        lastErrorMessage = nil
    }

    public func clearError() {
        lastErrorMessage = nil
    }
}

extension SilkProLicenseEngine: @unchecked Sendable {}

public enum SilkNetworkShareProtocol: String, Codable, Sendable, CaseIterable {
    case smb
    case nfs

    public var displayName: String {
        switch self {
        case .smb: return "SMB 2/3"
        case .nfs: return "NFS"
        }
    }
}

public enum SilkLibrarySourceKind: String, Codable, Sendable, CaseIterable {
    case local
    case smb
    case nfs
}

public struct SilkLibrarySource: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var kind: SilkLibrarySourceKind
    public var displayName: String
    public var path: String
    public var smbHost: String?
    public var smbShare: String?
    public var smbUsername: String?
    public var bookmarkData: Data?
    public var autoScan: Bool
    public var includedRelativePaths: [String]
    public var excludedRelativePaths: [String]
    public var lastScannedAt: Date?
    public var itemCount: Int

    public init(
        id: String = UUID().uuidString,
        kind: SilkLibrarySourceKind,
        displayName: String,
        path: String,
        smbHost: String? = nil,
        smbShare: String? = nil,
        smbUsername: String? = nil,
        bookmarkData: Data? = nil,
        autoScan: Bool = true,
        includedRelativePaths: [String] = [],
        excludedRelativePaths: [String] = [],
        lastScannedAt: Date? = nil,
        itemCount: Int = 0
    ) {
        self.id = id
        self.kind = kind
        self.displayName = displayName
        self.path = path
        self.smbHost = smbHost
        self.smbShare = smbShare
        self.smbUsername = smbUsername
        self.bookmarkData = bookmarkData
        self.autoScan = autoScan
        self.includedRelativePaths = includedRelativePaths
        self.excludedRelativePaths = excludedRelativePaths
        self.lastScannedAt = lastScannedAt
        self.itemCount = itemCount
    }
}

public enum SilkLibraryMediaKind: String, Codable, Sendable, CaseIterable {
    case movie
    case seriesEpisode
    case audio
}

public enum SilkWatchState: String, Codable, Sendable, CaseIterable {
    case unwatched
    case inProgress
    case watched
}

public struct SilkMediaLibraryRecord: Identifiable, Codable, Sendable, Equatable {
    public var id: String { path }
    public let sourceId: String
    public let path: String
    public let fileName: String
    public var title: String
    public var pinyinTokens: String
    public var kind: SilkLibraryMediaKind
    public var seriesName: String?
    public var seasonNumber: Int?
    public var episodeNumber: Int?
    public var albumName: String?
    public var artistName: String?
    public var trackNumber: Int?
    public var resolutionTag: String
    public var videoCodecTag: String
    public var audioSpecTag: String
    public var durationSeconds: Double
    public var fileSizeBytes: Int64
    public var createdTimestamp: Double
    public var modifiedTimestamp: Double
    public var positionSeconds: Double
    public var watchState: SilkWatchState
    public var lastPlayedAt: Double?
    public var posterPath: String?
    public var isHDR: Bool
    public var isDolbyVision: Bool
    public var genres: [String]
    public var userTags: [String]
    public var overview: String?
    public var releaseYear: Int?
    public var rating: Double?
    public var tmdbId: Int?
    public var posterUrl: String?

    public init(
        sourceId: String,
        path: String,
        fileName: String,
        title: String,
        pinyinTokens: String = "",
        kind: SilkLibraryMediaKind,
        seriesName: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        albumName: String? = nil,
        artistName: String? = nil,
        trackNumber: Int? = nil,
        resolutionTag: String = "",
        videoCodecTag: String = "",
        audioSpecTag: String = "",
        durationSeconds: Double = 0,
        fileSizeBytes: Int64 = 0,
        createdTimestamp: Double = 0,
        modifiedTimestamp: Double = 0,
        positionSeconds: Double = 0,
        watchState: SilkWatchState = .unwatched,
        lastPlayedAt: Double? = nil,
        posterPath: String? = nil,
        isHDR: Bool = false,
        isDolbyVision: Bool = false,
        genres: [String] = [],
        userTags: [String] = [],
        overview: String? = nil,
        releaseYear: Int? = nil,
        rating: Double? = nil,
        tmdbId: Int? = nil,
        posterUrl: String? = nil
    ) {
        self.sourceId = sourceId
        self.path = path
        self.fileName = fileName
        self.title = title
        self.pinyinTokens = pinyinTokens
        self.kind = kind
        self.seriesName = seriesName
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.albumName = albumName
        self.artistName = artistName
        self.trackNumber = trackNumber
        self.resolutionTag = resolutionTag
        self.videoCodecTag = videoCodecTag
        self.audioSpecTag = audioSpecTag
        self.durationSeconds = durationSeconds
        self.fileSizeBytes = fileSizeBytes
        self.createdTimestamp = createdTimestamp
        self.modifiedTimestamp = modifiedTimestamp
        self.positionSeconds = positionSeconds
        self.watchState = watchState
        self.lastPlayedAt = lastPlayedAt
        self.posterPath = posterPath
        self.isHDR = isHDR
        self.isDolbyVision = isDolbyVision
        self.genres = genres
        self.userTags = userTags
        self.overview = overview
        self.releaseYear = releaseYear
        self.rating = rating
        self.tmdbId = tmdbId
        self.posterUrl = posterUrl
    }

    public var progressFraction: Double {
        guard durationSeconds > 1 else { return 0 }
        return min(1.0, max(0.0, positionSeconds / durationSeconds))
    }

    public var hasValidLocalPoster: Bool {
        guard let local = posterPath, !local.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: local)
    }

    public var effectivePosterSource: String? {
        if let local = posterPath, !local.isEmpty, FileManager.default.fileExists(atPath: local) {
            return local
        }
        return posterUrl
    }
}

public struct SilkSMBBrowseHost: Identifiable, Codable, Sendable, Equatable {
    public var id: String { "\(shareProtocol.rawValue):\(host):\(port)" }
    public let name: String
    public let host: String
    public let port: Int
    public let isMounted: Bool
    public let shareProtocol: SilkNetworkShareProtocol

    public init(name: String, host: String, port: Int = 445, isMounted: Bool = false, shareProtocol: SilkNetworkShareProtocol = .smb) {
        self.name = name
        self.host = host
        self.port = port
        self.isMounted = isMounted
        self.shareProtocol = shareProtocol
    }
}

public struct SilkSMBShareEntry: Identifiable, Codable, Sendable, Equatable {
    public var id: String { name.lowercased() }
    public let name: String
    public let comment: String
    public let mountedPath: String?

    public init(name: String, comment: String = "", mountedPath: String? = nil) {
        self.name = name
        self.comment = comment
        self.mountedPath = mountedPath
    }
}

public enum SilkSMBShareListResult: Sendable, Equatable {
    case shares([SilkSMBShareEntry])
    case failure(String)
}

public enum SilkSMBMountResult: Sendable, Equatable {
    case mounted(mountPath: String)
    case failure(String)
}

public struct SilkFolderEntry: Identifiable, Codable, Sendable, Equatable {
    public var id: String { relativePath }
    public let name: String
    public let relativePath: String

    public init(name: String, relativePath: String) {
        self.name = name
        self.relativePath = relativePath
    }
}

@MainActor
public final class SilkSMBMountService: ObservableObject {
    public static let shared = SilkSMBMountService()
    @Published public private(set) var discoveredHosts: [SilkSMBBrowseHost] = []
    @Published public private(set) var isScanning: Bool = false
    private init() {}
    public func startDiscovery() {}
    public func stopDiscovery() {}
    nonisolated public static func parseNetworkInput(_ rawInput: String, defaultProtocol: SilkNetworkShareProtocol = .smb) -> (shareProtocol: SilkNetworkShareProtocol, host: String, share: String?, username: String?, password: String?) {
        (defaultProtocol, "", nil, nil, nil)
    }
    nonisolated public static func parseSMBInput(_ rawInput: String) -> (host: String, share: String?, username: String?, password: String?) {
        ("", nil, nil, nil)
    }
    nonisolated public static func listMountedSMBHosts() -> [SilkSMBBrowseHost] { [] }
    nonisolated public static func listMountedShares(forHost rawHost: String, shareProtocol: SilkNetworkShareProtocol = .smb) -> [SilkSMBShareEntry] { [] }
    public func listShares(host: String, shareProtocol: SilkNetworkShareProtocol = .smb, username: String = "", password: String = "", isGuest: Bool = false) async -> SilkSMBShareListResult {
        .failure("Mock LAN share list in CI build.")
    }
    nonisolated public static func parseSmbutilViewOutput(_ output: String) -> [SilkSMBShareEntry] { [] }
    nonisolated public static func parseShowmountOutput(_ output: String) -> [SilkSMBShareEntry] { [] }
    nonisolated public static func listImmediateSubfolders(rootPath: String, relativePath: String = "") -> [SilkFolderEntry] { [] }
    public func listSubfolders(host: String, share: String, shareProtocol: SilkNetworkShareProtocol = .smb, relativePath: String = "", username: String = "", password: String = "", isGuest: Bool = false) async -> Result<[SilkFolderEntry], Error> {
        .failure(NSError(domain: "SilkCoreKitMock", code: 0))
    }
    public static func saveCredential(host: String, share: String, username: String, password: String) {}
    public static func loadCredential(host: String, share: String, username: String) -> String? { nil }
    public static func deleteCredential(host: String, share: String, username: String) {}
    nonisolated public static func findExistingMountPath(host: String, share: String, shareProtocol: SilkNetworkShareProtocol = .smb) -> String? { nil }
    public func mountShare(host: String, share: String, shareProtocol: SilkNetworkShareProtocol = .smb, username: String = "", password: String = "", isGuest: Bool = false) async -> SilkSMBMountResult {
        .failure("Mock LAN mount in CI build.")
    }
}

extension SilkSMBMountService: @unchecked Sendable {}

@MainActor
public final class SilkMediaLibraryEngine: ObservableObject {
    public static let shared = SilkMediaLibraryEngine()
    @Published public private(set) var sources: [SilkLibrarySource] = []
    @Published public private(set) var items: [SilkMediaLibraryRecord] = []
    @Published public private(set) var isScanning: Bool = false
    @Published public private(set) var scanningSourceName: String? = nil
    @Published public private(set) var scanningDiscoveredCount: Int = 0
    @Published public private(set) var lastScanError: String? = nil
    @Published public var activeDetailPath: String? = nil
    public var minimumVideoFileSizeMBOverride: Int? = nil

    nonisolated public static func isFatalScanIOError(_ error: Error) -> Bool {
        let fatalPosixCodes: Set<Int> = [
            Int(EIO), Int(ENXIO), Int(EBADF), Int(ENETDOWN), Int(ENETUNREACH),
            Int(ENETRESET), Int(ECONNABORTED), Int(ECONNRESET), Int(ENOTCONN),
            Int(ESHUTDOWN), Int(ETIMEDOUT), Int(EHOSTDOWN), Int(EHOSTUNREACH), Int(ESTALE)
        ]
        var current: NSError? = error as NSError
        var depth = 0
        while let nsErr = current, depth < 4 {
            if nsErr.domain == NSPOSIXErrorDomain, fatalPosixCodes.contains(nsErr.code) {
                return true
            }
            if nsErr.domain == NSCocoaErrorDomain, nsErr.code == NSFileReadUnknownError {
                return true
            }
            current = nsErr.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return false
    }

    nonisolated public static func shouldAbortSyncForSuddenDrop(existingCount: Int, scannedCount: Int) -> Bool {
        if existingCount >= 10 && scannedCount == 0 {
            return true
        }
        if existingCount >= 20 && scannedCount * 5 < existingCount {
            return true
        }
        return false
    }

    public init(databaseURL: URL? = nil, usePersistentBookmarkStorage: Bool = true) {}
    public func loadFromDatabase() async {}
    @discardableResult
    public func addLocalSource(url: URL, displayName: String? = nil, autoScan: Bool = true, includedRelativePaths: [String] = [], excludedRelativePaths: [String] = [], scanImmediately: Bool = true) async -> SilkLibrarySource? { nil }
    public func addSMBSource(host: String, share: String, shareProtocol: SilkNetworkShareProtocol = .smb, username: String = "", password: String = "", isGuest: Bool = false, displayName: String? = nil, autoScan: Bool = true, includedRelativePaths: [String] = [], excludedRelativePaths: [String] = [], scanImmediately: Bool = true) async -> Result<SilkLibrarySource, Error> {
        .failure(NSError(domain: "SilkCoreKitMock", code: 0))
    }
    public func updateSourceFolderFilters(id: String, includedRelativePaths: [String], excludedRelativePaths: [String], rescan: Bool = true) async {}
    public func removeSource(id: String) async { sources.removeAll { $0.id == id } }
    public func updateSourceAutoScan(id: String, enabled: Bool) async {}
    public var isBackgroundScanSuppressed: Bool { false }
    public func setBackgroundScanSuppressed(_ suppressed: Bool, key: String = "default") {}
    public func enqueueBackgroundRescan(sourceIds: [String]) {}
    public func rescanAll() async {}
    public func rescanAutoSourcesOnLaunch() async {}
    public func rescanSource(id: String) async {}
    public func search(query: String) async -> [SilkMediaLibraryRecord] { items }
    public func recordPlaybackProgress(path: String, position: Double, duration: Double) async {}
    public func setWatchState(path: String, state: SilkWatchState) async {}
    public func clearAllWatchMemory() async {}
    public func clearPosterCache() async {}
    public func reclaimMemory() async {}
    public func renameMediaItem(path: String, newTitle: String) async {}
    public func renameSeriesGroup(sourceId: String?, oldSeriesName: String, tmdbId: Int? = nil, newSeriesName: String) async {}
    public func removeMediaItemFromLibrary(path: String) async {}
    public func removeSeriesFromLibrary(seriesName: String, tmdbId: Int? = nil, sourceId: String?) async {}
    public func deleteMediaItemFile(path: String) async -> Result<Void, Error> { .success(()) }
    public func deleteSeriesFiles(paths: [String]) async -> Result<Int, Error> { .success(0) }
    public func resolvePlayableURL(for path: String) async -> URL? { URL(fileURLWithPath: path) }
    public func updateRecordMetadata(
        path rawPath: String,
        genres: [String],
        overview: String?,
        releaseYear: Int?,
        rating: Double?,
        tmdbId: Int?,
        posterUrl: String?,
        localPosterPath: String? = nil,
        canonicalSeriesName: String? = nil
    ) async {}
    public func enrichMediaSpecsIfNeeded(for record: SilkMediaLibraryRecord, force: Bool = false) async -> SilkMediaLibraryRecord { record }
}

extension SilkMediaLibraryEngine: @unchecked Sendable {}

@MainActor
public final class SilkMetadataScraperService: ObservableObject {
    public static let shared = SilkMetadataScraperService()
    @Published public private(set) var isScraping: Bool = false
    @Published public private(set) var currentTitle: String? = nil
    @Published public private(set) var scrapedCount: Int = 0
    @Published public private(set) var totalCount: Int = 0
    @Published public private(set) var successCount: Int = 0
    @Published public private(set) var failureCount: Int = 0
    @Published public private(set) var lastSummary: String? = nil
    @Published public private(set) var lastError: String? = nil

    private init() {}

    public func cancel() {}
    public func clearSummary() { lastSummary = nil }
    public func scrape(record: SilkMediaLibraryRecord) async -> Bool { false }
    public func scrapeBatch(records: [SilkMediaLibraryRecord], forceAll: Bool = false) async {}
}

extension SilkMetadataScraperService: @unchecked Sendable {}

// MARK: - Closed-Source Pro Library & Music Mode UI Stubs (CI Only)

public enum SilkLibraryTheme: String, CaseIterable, Identifiable, Sendable, Codable {
    case shenghui = "shenghui"
    case iceBlue = "iceBlue"
    case nuanbai = "nuanbai"
    case qingci = "qingci"

    public static let liquidGlass = SilkLibraryTheme.iceBlue
    public static let yaojin = SilkLibraryTheme.iceBlue

    public var id: String { rawValue }
    public static let userDefaultsKey = "proLibraryThemeId"

    public init?(rawValue: String) {
        switch rawValue {
        case "shenghui": self = .shenghui
        case "iceBlue", "liquidGlass", "yaojin": self = .iceBlue
        case "nuanbai": self = .nuanbai
        case "qingci": self = .qingci
        default: return nil
        }
    }

    public static func current() -> SilkLibraryTheme {
        if let raw = UserDefaults.standard.string(forKey: userDefaultsKey),
           let parsed = SilkLibraryTheme(rawValue: raw) {
            return parsed
        }
        return .shenghui
    }

    public var displayName: String {
        switch self {
        case .shenghui: return "深灰"
        case .iceBlue: return "冰蓝"
        case .nuanbai: return "暖白"
        case .qingci: return "青瓷"
        }
    }

    public var isLight: Bool {
        switch self {
        case .shenghui, .iceBlue: return false
        case .nuanbai, .qingci: return true
        }
    }

    public var isIceBlue: Bool {
        self == .iceBlue
    }

    public var isLiquidGlass: Bool {
        self == .iceBlue
    }

    public var nsAppearance: NSAppearance? {
        isLight ? NSAppearance(named: .aqua) : NSAppearance(named: .darkAqua)
    }

    public var swatchColor: Color {
        switch self {
        case .shenghui: return Color(red: 0.31, green: 0.53, blue: 0.85)
        case .iceBlue: return Color(red: 0.05, green: 0.85, blue: 1.0)
        case .nuanbai: return Color(red: 0.980, green: 0.965, blue: 0.941)
        case .qingci: return Color(red: 0.863, green: 0.914, blue: 0.898)
        }
    }

    public var accentColor: Color {
        switch self {
        case .shenghui: return Color(red: 0.31, green: 0.53, blue: 0.85)
        case .iceBlue: return Color(red: 0.05, green: 0.85, blue: 1.0)
        case .nuanbai: return Color(red: 0.784, green: 0.408, blue: 0.180)
        case .qingci: return Color(red: 0.165, green: 0.482, blue: 0.435)
        }
    }

    public var backgroundBase: Color {
        switch self {
        case .shenghui: return Color(red: 0.118, green: 0.122, blue: 0.133)
        case .iceBlue: return Color(red: 0.04, green: 0.08, blue: 0.14).opacity(0.68)
        case .nuanbai: return Color(red: 0.980, green: 0.965, blue: 0.941)
        case .qingci: return Color(red: 0.945, green: 0.961, blue: 0.953)
        }
    }

    public var solidBackgroundBase: Color {
        switch self {
        case .shenghui: return Color(red: 0.118, green: 0.122, blue: 0.133)
        case .iceBlue: return Color(red: 0.04, green: 0.08, blue: 0.14)
        case .nuanbai: return Color(red: 0.980, green: 0.965, blue: 0.941)
        case .qingci: return Color(red: 0.945, green: 0.961, blue: 0.953)
        }
    }

    public var backgroundHighlight: Color {
        switch self {
        case .shenghui: return Color(red: 0.140, green: 0.148, blue: 0.165)
        case .iceBlue: return Color(red: 0.08, green: 0.16, blue: 0.26).opacity(0.52)
        case .nuanbai: return Color(red: 0.953, green: 0.914, blue: 0.859)
        case .qingci: return Color(red: 0.890, green: 0.922, blue: 0.910)
        }
    }

    public var cardSurface: Color {
        switch self {
        case .shenghui: return Color(red: 0.149, green: 0.157, blue: 0.173).opacity(0.92)
        case .iceBlue: return Color(red: 0.10, green: 0.18, blue: 0.28).opacity(0.38)
        case .nuanbai: return Color.white.opacity(0.96)
        case .qingci: return Color.white.opacity(0.95)
        }
    }

    public var cardFocusedSurface: Color {
        switch self {
        case .shenghui: return accentColor.opacity(0.14)
        case .iceBlue: return Color(red: 0.05, green: 0.85, blue: 1.0).opacity(0.22)
        case .nuanbai: return Color(red: 0.965, green: 0.933, blue: 0.890)
        case .qingci: return Color(red: 0.898, green: 0.937, blue: 0.925)
        }
    }

    public var pillSurface: Color {
        switch self {
        case .shenghui: return Color.white.opacity(0.065)
        case .iceBlue: return Color.white.opacity(0.12)
        case .nuanbai: return Color(red: 0.941, green: 0.902, blue: 0.839)
        case .qingci: return Color(red: 0.863, green: 0.906, blue: 0.894)
        }
    }

    public var pillSelectedSurface: Color {
        accentColor.opacity(isLight ? 0.18 : 0.22)
    }

    public var borderColor: Color {
        switch self {
        case .shenghui: return Color.white.opacity(0.095)
        case .iceBlue: return Color(red: 0.70, green: 0.88, blue: 1.0).opacity(0.36)
        case .nuanbai: return Color(red: 0.894, green: 0.827, blue: 0.749)
        case .qingci: return Color(red: 0.776, green: 0.839, blue: 0.820)
        }
    }

    public var dividerColor: Color {
        switch self {
        case .shenghui: return Color.white.opacity(0.22)
        case .iceBlue: return Color(red: 0.65, green: 0.82, blue: 0.98).opacity(0.24)
        case .nuanbai: return Color(red: 0.922, green: 0.863, blue: 0.796)
        case .qingci: return Color(red: 0.808, green: 0.863, blue: 0.847)
        }
    }

    public var primaryText: Color {
        switch self {
        case .shenghui: return Color(red: 0.925, green: 0.933, blue: 0.949)
        case .iceBlue: return Color.white
        case .nuanbai: return Color(red: 0.169, green: 0.137, blue: 0.110)
        case .qingci: return Color(red: 0.094, green: 0.141, blue: 0.129)
        }
    }

    public var secondaryText: Color {
        switch self {
        case .shenghui: return Color(red: 0.604, green: 0.627, blue: 0.667)
        case .iceBlue: return Color(red: 0.82, green: 0.90, blue: 0.98)
        case .nuanbai: return Color(red: 0.431, green: 0.369, blue: 0.314)
        case .qingci: return Color(red: 0.337, green: 0.420, blue: 0.396)
        }
    }

    public var volumeBoostColor: Color {
        isLight ? Color(red: 0.82, green: 0.18, blue: 0.22) : Color(red: 0.92, green: 0.45, blue: 0.12)
    }

    public var tertiaryText: Color { .white.opacity(0.5) }
    public var controlFill: Color { .white.opacity(0.08) }
    public var controlHoverFill: Color { .white.opacity(0.14) }
    public var surfaceFill: Color { backgroundBase }
    public var surfaceElevatedFill: Color { cardSurface }
    public var surfaceBorder: Color { borderColor }
    public var colorScheme: ColorScheme { isLight ? .light : .dark }
}

@MainActor
public struct SilkProLibraryView: View {
    public init(
        onPlayItem: @escaping (SilkMediaLibraryRecord, [SilkMediaLibraryRecord], Bool) -> Void,
        onOpenFile: @escaping () -> Void,
        onFilesDropped: @escaping ([URL]) -> Void,
        onOpenSettings: @escaping (Int) -> Void = { _ in },
        onDetailVisibilityChanged: ((Bool) -> Void)? = nil
    ) {}

    public var body: some View { EmptyView() }
}

public enum SilkFolderCheckState: Equatable, Sendable {
    case checked
    case mixed
    case unchecked
    public var symbolName: String { "square" }
}

public struct SilkFolderSelectionRule: Equatable, Sendable {
    public var includedPaths: Set<String> = []
    public var excludedPaths: Set<String> = []
    public init(includedRelativePaths: [String] = [], excludedRelativePaths: [String] = []) {}
    public init(emptyUnselected: Bool) {}
    public var isActive: Bool { false }
    public var exportedIncludedRelativePaths: [String] { [] }
    public var exportedExcludedRelativePaths: [String] { [] }
    public func state(for rawPath: String) -> SilkFolderCheckState { .unchecked }
    public mutating func toggle(_ rawPath: String) {}
}

@MainActor
public struct SilkLANSourceDrawerView: View {
    public init(
        drawerWidth: CGFloat = 300,
        isInMediaLibrary: Bool = false,
        onCompletedConfiguration: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {}

    public var body: some View { EmptyView() }
}

public enum MusicModeGeometry: Sendable {
    public static let minWidth: CGFloat = 520.0
    public static let maxWidth: CGFloat = 768.0
    public static let minHeight: CGFloat = 500.0
    public static let collapsedStandardHeight: CGFloat = 224.0
    public static let collapsedExtendedHeight: CGFloat = 232.0
    public static let collapseDragThreshold: CGFloat = 370.0
    public static let expandDragThreshold: CGFloat = 330.0
    public static let extendedQueueWidthThreshold: CGFloat = 680.0
    public static let compactBottomHUDWidthThreshold: CGFloat = 640.0
    public static let contentHorizontalPadding: CGFloat = 20.0

    public static func lockedWidth(forScreenWidth visibleWidth: CGFloat) -> CGFloat {
        minWidth
    }

    public static func effectiveMinHeight(forScreenHeight visibleHeight: CGFloat) -> CGFloat {
        guard visibleHeight.isFinite, visibleHeight > 0 else { return minHeight }
        return min(minHeight, floor(visibleHeight))
    }

    public static func resolvedHeight(forScreenHeight visibleHeight: CGFloat, rememberedHeight: CGFloat? = nil) -> CGFloat {
        rememberedHeight ?? max(minHeight, floor(visibleHeight * 0.8))
    }

    public static func collapsedHeight(forWindowWidth width: CGFloat, screenVisibleHeight: CGFloat? = nil) -> CGFloat {
        let base = collapsedStandardHeight
        if let screenVisibleHeight, screenVisibleHeight.isFinite, screenVisibleHeight > 0 {
            return min(base, floor(screenVisibleHeight))
        }
        return base
    }

    public static func clampedFrame(
        around currentFrame: NSRect?,
        targetHeight: CGFloat? = nil,
        rememberedHeight: CGFloat? = nil,
        clampToExpandedMin: Bool = true,
        screenVisibleFrame: NSRect
    ) -> NSRect {
        let w = lockedWidth(forScreenWidth: screenVisibleFrame.width)
        let h = targetHeight ?? resolvedHeight(forScreenHeight: screenVisibleFrame.height, rememberedHeight: rememberedHeight)
        return NSRect(x: currentFrame?.minX ?? screenVisibleFrame.minX, y: currentFrame?.minY ?? screenVisibleFrame.minY, width: w, height: h)
    }

    public static func clampedResizeProposal(_ proposedSize: NSSize, screenVisibleFrame: NSRect) -> NSSize {
        NSSize(
            width: lockedWidth(forScreenWidth: screenVisibleFrame.width),
            height: min(screenVisibleFrame.height, max(effectiveMinHeight(forScreenHeight: screenVisibleFrame.height), proposedSize.height))
        )
    }

    public static func magneticResizeProposal(
        _ proposedSize: NSSize,
        isCollapsed: Bool,
        collapseThreshold: CGFloat = collapseDragThreshold,
        expandThreshold: CGFloat = expandDragThreshold,
        screenVisibleFrame: NSRect
    ) -> (size: NSSize, isCollapsed: Bool) {
        (clampedResizeProposal(proposedSize, screenVisibleFrame: screenVisibleFrame), isCollapsed)
    }

    public static func toggledCollapseFrame(
        around currentFrame: NSRect,
        targetCollapsed: Bool,
        rememberedExpandedHeight: CGFloat?,
        screenVisibleFrame: NSRect
    ) -> NSRect {
        let w = lockedWidth(forScreenWidth: screenVisibleFrame.width)
        let h = targetCollapsed
            ? collapsedHeight(forWindowWidth: w, screenVisibleHeight: screenVisibleFrame.height)
            : (rememberedExpandedHeight ?? minHeight)
        return NSRect(x: currentFrame.minX, y: currentFrame.minY, width: w, height: h)
    }

    public static func showsExtendedQueueColumns(width: CGFloat) -> Bool { false }
    public static func usesCompactBottomControls(width: CGFloat) -> Bool { true }
    public static func bottomVolumeTrackWidth(forWindowWidth width: CGFloat) -> CGFloat { 60.0 }
    public static func showsVolumePercentage(forWindowWidth width: CGFloat) -> Bool { false }
    public static func heroArtworkSize(forWindowWidth width: CGFloat) -> CGFloat { 56.0 }
}

public protocol SilkAudioTrackItem: Sendable {
    var id: UUID { get }
    var path: String { get }
    var title: String { get }
    var duration: Double { get }
}

extension SilkAudioTrackItem {
    public var url: URL { URL(fileURLWithPath: path) }
}

public struct SilkAudioTrackDescriptor: SilkAudioTrackItem, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let path: String
    public let title: String
    public let duration: Double
    public let isAudio: Bool

    public init(id: UUID = UUID(), path: String, title: String, duration: Double = 0, isAudio: Bool = true) {
        self.id = id
        self.path = path
        self.title = title
        self.duration = duration
        self.isAudio = isAudio
    }
}

public struct AudioTrackMetadata: Sendable, Equatable, Codable {
    public let path: String
    public var title: String
    public var artist: String
    public var album: String
    public var formatLabel: String
    public var sampleRateHz: Double?
    public var bitDepth: Int?
    public var duration: Double?
    public var modificationDate: Date?

    public init(
        path: String,
        title: String,
        artist: String = "",
        album: String = "",
        formatLabel: String = "",
        sampleRateHz: Double? = nil,
        bitDepth: Int? = nil,
        duration: Double? = nil,
        modificationDate: Date? = nil
    ) {
        self.path = path
        self.title = title
        self.artist = artist
        self.album = album
        self.formatLabel = formatLabel
        self.sampleRateHz = sampleRateHz
        self.bitDepth = bitDepth
        self.duration = duration
        self.modificationDate = modificationDate
    }

    public var heroSpecText: String { formatLabel }
    public var queueDisplayTitle: String { title }
}

@MainActor
public final class AudioTrackMetadataService {
    public static let shared = AudioTrackMetadataService(cacheURL: defaultDiskCacheURL())
    public private(set) var cache: [String: AudioTrackMetadata] = [:]

    public init(cacheURL: URL? = nil) {}
    public nonisolated static func defaultDiskCacheURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("mock_audio_cache.json")
    }
    public func metadata<T: SilkAudioTrackItem>(for item: T) -> AudioTrackMetadata {
        Self.fallbackMetadata(for: item)
    }
    public func ensureLoaded<T: SilkAudioTrackItem>(for items: [T], priorityPath: String? = nil) {}
    public func mergeLiveStreamInfo(path: String, rawTitle: String, codec: String?, sampleRateHz: Double?, bitDepth: Int?, duration: Double?, tags: [String: String]?) {}
    public func clearCache() { cache.removeAll() }
    public nonisolated static func repairMojibakeIfNeeded(_ raw: String) -> String { raw }
    public nonisolated static func isCorruptPlaceholderTag(_ text: String) -> Bool { false }
    public nonisolated static func sanitizeTagValue(_ raw: String) -> String { raw }
    public nonisolated static func decodeTagData(_ rawData: Data) -> String { "" }
    public nonisolated static func fallbackMetadata<T: SilkAudioTrackItem>(for item: T) -> AudioTrackMetadata {
        AudioTrackMetadata(path: item.path, title: item.title, duration: item.duration > 0 ? item.duration : nil)
    }
    public nonisolated static func splitArtistAndTitle(from sanitizedName: String) -> (artist: String, title: String) {
        ("", sanitizedName)
    }
    public nonisolated static func extractMetadataFromDisk<T: SilkAudioTrackItem>(item: T) async -> AudioTrackMetadata {
        fallbackMetadata(for: item)
    }
}

extension AudioTrackMetadataService: @unchecked Sendable {}

public enum SilkMusicMediaCategory: String, CaseIterable, Sendable {
    case video
    case audio

    public var title: String { self == .video ? "Videos" : "Music" }
    public var iconName: String { self == .video ? "film" : "music.note" }
}

public struct SilkMusicSortOptionItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let iconName: String

    public init(id: String, title: String, iconName: String) {
        self.id = id
        self.title = title
        self.iconName = iconName
    }
}

public enum SilkMusicModeScrollPolicy: Sendable {
    public static func shouldSuppressAutoScroll(
        suppressedID: UUID?,
        deadline: Date,
        selectedID: UUID?,
        now: Date = Date()
    ) -> Bool {
        guard let suppressedID, now < deadline else { return false }
        if let selectedID { return selectedID == suppressedID }
        return true
    }
}

@MainActor
public protocol SilkMusicModeHost: ObservableObject {
    var isPlaying: Bool { get }
    var isAudioOnly: Bool { get }
    var isMuted: Bool { get }
    var volume: Double { get }
    var maxVolumeLimit: Double { get }
    var duration: Double { get }
    var mediaTitle: String { get }
    var currentFilePath: String? { get }
    var activeAudioCodec: String? { get }
    var artworkImage: NSImage? { get }
    var audioRhythmLevels: [CGFloat] { get }
    var canRewindToStart: Bool { get }
    var isFullscreen: Bool { get }
    var hostWindow: NSWindow? { get }
    var isMusicQueueCollapsed: Bool { get }
    var keepWindowOnTop: Bool { get }
    var dualPlaylistMode: Bool { get }
    var activeMediaCategory: SilkMusicMediaCategory { get }
    var audioCount: Int { get }
    var videoCount: Int { get }
    var audioCurrentIndex: Int { get }
    var audioQueueItems: [SilkMusicQueueEntry] { get }
    var videoQueueItems: [SilkMusicQueueEntry] { get }
    var unifiedQueueItems: [SilkMusicQueueEntry] { get }
    var currentPlaylistEntry: SilkMusicQueueEntry? { get }
    var upcomingQueueEntry: SilkMusicQueueEntry? { get }
    var hasPreviousTrack: Bool { get }
    var hasNextTrack: Bool { get }
    var isSingleLoopMode: Bool { get }
    var isNonSequentialPlaybackMode: Bool { get }
    var playbackModeIconName: String { get }
    var playbackModeTitle: String { get }
    var sortOptions: [SilkMusicSortOptionItem] { get }
    var currentSortOptionID: String { get }
    var isSortAscending: Bool { get }

    func isSettingsWindow(_ window: NSWindow) -> Bool
    func toggleAlwaysOnTop()
    func togglePlayPause()
    func seek(to time: Double)
    func toggleMute()
    func setVolume(_ volume: Double, maxLimit: Double, showOSD: Bool)
    func cyclePlaybackModeAndShowOSD()
    func toggleMusicQueueCollapsed()
    func setMusicQueueCollapsed(_ collapsed: Bool, animated: Bool)
    func openSettings()
    func dismissAuxiliaryDrawersForClose()
    func beginWindowDrag(on window: NSWindow, with event: NSEvent)
    func cleanDisplayTitle(_ raw: String) -> String
    func switchPlaylistCategory(_ category: SilkMusicMediaCategory)
    func importMediaPaths(_ paths: [String], onAdded: @escaping @MainActor ([SilkMusicQueueEntry]) -> Void)
    func clearPlaylist(category: SilkMusicMediaCategory?)
    func removePlaylistItem(id: UUID, in category: SilkMusicMediaCategory?)
    func selectQueueItem(id: UUID, in category: SilkMusicMediaCategory)
    func sortAudioQueue(optionID: String, forceDirectionAscending: Bool?)
    func toggleAudioSortDirection()
    func minimizeToStatusBar()
    func makeProgressSectionView(windowWidth: CGFloat, isCollapsed: Bool) -> AnyView
    func makeSpeedMenuButtonView() -> AnyView
    func makeVinylDiscView(diameter: CGFloat, isPlaying: Bool) -> AnyView
}

public struct SilkMusicQueueEntry: SilkAudioTrackItem, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let path: String
    public let title: String
    public let duration: Double
    public let isAudio: Bool

    public init(id: UUID, path: String, title: String, duration: Double, isAudio: Bool) {
        self.id = id
        self.path = path
        self.title = title
        self.duration = duration
        self.isAudio = isAudio
    }
}

@MainActor
public struct SilkMusicModeView<Host: SilkMusicModeHost>: View {
    public init(
        host: Host,
        onPlayNext: @escaping () -> Void,
        onPlayPrevious: @escaping () -> Void,
        onClosePlayback: @escaping () -> Void
    ) {}

    public var body: some View { EmptyView() }
}

public struct SilkCloudSyncRecord: Codable, Sendable, Equatable {
    public let key: String
    public let fileName: String
    public let positionSeconds: Double
    public let durationSeconds: Double
    public let watchState: String
    public let lastPlayedAt: Double

    public init(key: String, fileName: String, positionSeconds: Double, durationSeconds: Double, watchState: String, lastPlayedAt: Double) {
        self.key = key
        self.fileName = fileName
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.watchState = watchState
        self.lastPlayedAt = lastPlayedAt
    }
}

@MainActor
public final class SilkCloudSyncService: ObservableObject {
    public static let shared = SilkCloudSyncService()
    public var onRemoteRecordsMerged: (([SilkCloudSyncRecord]) -> Void)?
    public init() {}
    public static func makeSyncKey(fileName: String, durationSeconds: Double) -> String {
        "\(fileName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())::\(Int(durationSeconds))"
    }
    public func publish(record: SilkCloudSyncRecord) {}
    public func pullRemoteChanges() {}
    @discardableResult
    public func clearCloudSyncStorage() -> Bool { true }
}

public extension SilkMusicModeHost {
    func minimizeToStatusBar() {}
}

public extension View {
    func silkSuppressSheetFocusRing() -> some View {
        self
    }
}

public struct SilkNFOMetadata: Sendable, Equatable {
    public var title: String?
    public var originalTitle: String?
    public var seriesName: String?
    public var seasonNumber: Int?
    public var episodeNumber: Int?
    public var overview: String?
    public var releaseYear: Int?
    public var rating: Double?
    public var genres: [String] = []
    public var tmdbId: Int?
    public var posterUrl: String?

    public init(
        title: String? = nil,
        originalTitle: String? = nil,
        seriesName: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        overview: String? = nil,
        releaseYear: Int? = nil,
        rating: Double? = nil,
        genres: [String] = [],
        tmdbId: Int? = nil,
        posterUrl: String? = nil
    ) {
        self.title = title
        self.originalTitle = originalTitle
        self.seriesName = seriesName
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.overview = overview
        self.releaseYear = releaseYear
        self.rating = rating
        self.genres = genres
        self.tmdbId = tmdbId
        self.posterUrl = posterUrl
    }
}

public enum SilkNFOParser {
    public static func parse(fileURL: URL) -> SilkNFOMetadata? { nil }
    public static func parse(content: String) -> SilkNFOMetadata { SilkNFOMetadata() }
}

// MARK: - SilkColorArbitration (Color Space & TRC Routing Engine Mock)

public enum SilkRenderPipelineTarget: Sendable, Equatable {
    case sdr
    case hlg
    case hdr10
    case doviProfile5
}

public struct SilkColorRoutingResult: Sendable, Equatable {
    public let dolbyVisionProfile: Int
    public let isHDR10: Bool
    public let isHLG: Bool
    public let isDoviProfile84: Bool
    public let isFullRange: Bool
    public let pipeline: SilkRenderPipelineTarget
    public let osdBadge: String

    public init(
        dolbyVisionProfile: Int,
        isHDR10: Bool,
        isHLG: Bool,
        isDoviProfile84: Bool,
        isFullRange: Bool,
        pipeline: SilkRenderPipelineTarget,
        osdBadge: String
    ) {
        self.dolbyVisionProfile = dolbyVisionProfile
        self.isHDR10 = isHDR10
        self.isHLG = isHLG
        self.isDoviProfile84 = isDoviProfile84
        self.isFullRange = isFullRange
        self.pipeline = pipeline
        self.osdBadge = osdBadge
    }
}

public enum SilkColorArbitration: Sendable {
    public static let AVCOL_PRI_BT709: UInt32 = 1
    public static let AVCOL_PRI_BT2020: UInt32 = 9

    public static let AVCOL_TRC_BT709: UInt32 = 1
    public static let AVCOL_TRC_SMPTE2084: UInt32 = 16
    public static let AVCOL_TRC_ARIB_STD_B67: UInt32 = 18

    public static let AVCOL_SPC_BT709: UInt32 = 1
    public static let AVCOL_SPC_BT2020_NCL: UInt32 = 9

    public static let AVCOL_RANGE_MPEG: UInt32 = 1
    public static let AVCOL_RANGE_JPEG: UInt32 = 2

    public static func resolve(
        profile: Int,
        doviCompatId: Int,
        trc: UInt32,
        space: UInt32,
        primaries: UInt32,
        range: UInt32
    ) -> SilkColorRoutingResult {
        let isBT709Primaries = (primaries == AVCOL_PRI_BT709)
        let isBT709Space = (space == AVCOL_SPC_BT709)
        let isHLGTransfer = (trc == AVCOL_TRC_ARIB_STD_B67)
        let isPQTransfer = (trc == AVCOL_TRC_SMPTE2084)
        let fullRange = (range == AVCOL_RANGE_JPEG)

        var effectiveProfile = profile

        if effectiveProfile == 5 && (isBT709Primaries || isBT709Space) {
            effectiveProfile = 0
        }

        if effectiveProfile == 5 {
            return SilkColorRoutingResult(
                dolbyVisionProfile: 5,
                isHDR10: false,
                isHLG: false,
                isDoviProfile84: false,
                isFullRange: fullRange,
                pipeline: .doviProfile5,
                osdBadge: "Dolby Vision Profile 5"
            )
        }

        if effectiveProfile == 8 {
            if doviCompatId == 4 || isHLGTransfer {
                return SilkColorRoutingResult(
                    dolbyVisionProfile: 8,
                    isHDR10: false,
                    isHLG: true,
                    isDoviProfile84: true,
                    isFullRange: fullRange,
                    pipeline: .hlg,
                    osdBadge: "Dolby Vision Profile 8.4 (HLG)"
                )
            } else if doviCompatId == 2 || (isBT709Primaries && !isPQTransfer) {
                return SilkColorRoutingResult(
                    dolbyVisionProfile: 8,
                    isHDR10: false,
                    isHLG: false,
                    isDoviProfile84: false,
                    isFullRange: fullRange,
                    pipeline: .sdr,
                    osdBadge: "Dolby Vision Profile 8.2 (SDR)"
                )
            } else if doviCompatId == 1 || isPQTransfer {
                return SilkColorRoutingResult(
                    dolbyVisionProfile: 8,
                    isHDR10: true,
                    isHLG: false,
                    isDoviProfile84: false,
                    isFullRange: fullRange,
                    pipeline: .hdr10,
                    osdBadge: "Dolby Vision Profile 8.1 (HDR10)"
                )
            } else {
                return SilkColorRoutingResult(
                    dolbyVisionProfile: 8,
                    isHDR10: false,
                    isHLG: false,
                    isDoviProfile84: false,
                    isFullRange: fullRange,
                    pipeline: .sdr,
                    osdBadge: "Dolby Vision Profile 8.2 (SDR)"
                )
            }
        }

        if effectiveProfile == 7 {
            return SilkColorRoutingResult(
                dolbyVisionProfile: 7,
                isHDR10: true,
                isHLG: false,
                isDoviProfile84: false,
                isFullRange: fullRange,
                pipeline: .hdr10,
                osdBadge: "Dolby Vision Profile 7"
            )
        }

        if isHLGTransfer {
            return SilkColorRoutingResult(
                dolbyVisionProfile: 0,
                isHDR10: false,
                isHLG: true,
                isDoviProfile84: false,
                isFullRange: fullRange,
                pipeline: .hlg,
                osdBadge: "HLG (BT.2020)"
            )
        } else if isPQTransfer {
            return SilkColorRoutingResult(
                dolbyVisionProfile: 0,
                isHDR10: true,
                isHLG: false,
                isDoviProfile84: false,
                isFullRange: fullRange,
                pipeline: .hdr10,
                osdBadge: "HDR10 (BT.2020)"
            )
        } else {
            return SilkColorRoutingResult(
                dolbyVisionProfile: 0,
                isHDR10: false,
                isHLG: false,
                isDoviProfile84: false,
                isFullRange: fullRange,
                pipeline: .sdr,
                osdBadge: "SDR (BT.709)"
            )
        }
    }

    public static func resolve(
        profile: Int,
        doviCompatId: Int,
        trc: Int,
        space: Int,
        primaries: Int,
        range: Int
    ) -> SilkColorRoutingResult {
        resolve(
            profile: profile,
            doviCompatId: doviCompatId,
            trc: UInt32(max(0, trc)),
            space: UInt32(max(0, space)),
            primaries: UInt32(max(0, primaries)),
            range: UInt32(max(0, range))
        )
    }
}

// MARK: - 2.3.0 Telemetry Snapshot & Liquid Glass Iconography Mocks (CI Only)

public struct SilkMediaTelemetrySnapshot: Sendable, Equatable {
    public let videoCodecDescription: String
    public let videoDecoderMode: String
    public let isHardwareDecoding: Bool
    public let videoPixelFormat: String
    public let colorPrimaries: String
    public let colorTransfer: String
    public let colorSpaceName: String
    public let colorDynamicRange: String
    public let videoBitrateBps: Int64
    public let videoExactFps: Double
    public let audioCodecDescription: String
    public let audioOutputDriver: String
    public let audioChannelLayout: String
    public let audioSampleFormat: String
    public let audioSampleRateHz: Int
    public let audioBitrateBps: Int64
    public let renderedFps: Double
    public let droppedFrames: Int
    public let bufferedVideoPackets: Int
    public let bufferedVideoBytes: Int
    public let avSyncDiffMs: Double
    public let lastSeekDurationMs: Double?

    public init(
        videoCodecDescription: String = "",
        videoDecoderMode: String = "",
        isHardwareDecoding: Bool = false,
        videoPixelFormat: String = "",
        colorPrimaries: String = "",
        colorTransfer: String = "",
        colorSpaceName: String = "",
        colorDynamicRange: String = "",
        videoBitrateBps: Int64 = 0,
        videoExactFps: Double = 0.0,
        audioCodecDescription: String = "",
        audioOutputDriver: String = "",
        audioChannelLayout: String = "",
        audioSampleFormat: String = "",
        audioSampleRateHz: Int = 0,
        audioBitrateBps: Int64 = 0,
        renderedFps: Double = 0.0,
        droppedFrames: Int = 0,
        bufferedVideoPackets: Int = 0,
        bufferedVideoBytes: Int = 0,
        avSyncDiffMs: Double = 0.0,
        lastSeekDurationMs: Double? = nil
    ) {
        self.videoCodecDescription = videoCodecDescription
        self.videoDecoderMode = videoDecoderMode
        self.isHardwareDecoding = isHardwareDecoding
        self.videoPixelFormat = videoPixelFormat
        self.colorPrimaries = colorPrimaries
        self.colorTransfer = colorTransfer
        self.colorSpaceName = colorSpaceName
        self.colorDynamicRange = colorDynamicRange
        self.videoBitrateBps = videoBitrateBps
        self.videoExactFps = videoExactFps
        self.audioCodecDescription = audioCodecDescription
        self.audioOutputDriver = audioOutputDriver
        self.audioChannelLayout = audioChannelLayout
        self.audioSampleFormat = audioSampleFormat
        self.audioSampleRateHz = audioSampleRateHz
        self.audioBitrateBps = audioBitrateBps
        self.renderedFps = renderedFps
        self.droppedFrames = droppedFrames
        self.bufferedVideoPackets = bufferedVideoPackets
        self.bufferedVideoBytes = bufferedVideoBytes
        self.avSyncDiffMs = avSyncDiffMs
        self.lastSeekDurationMs = lastSeekDurationMs
    }
}

public enum SilkGlassSymbol: String, CaseIterable, Sendable {
    case play, pause, seekForward10, seekBackward10, seekIndicatorForward, seekIndicatorBackward
    case previousTrack, nextTrack, frameStepPrev, frameStepNext
    case volumeMuted, volumeLow, volumeMedium, volumeHigh
    case audioTracks, subtitlesAndSync, hdrEnhance, hdrEnhanceActive, sunHDR
    case aspectRatio, screenshot, screenshotViewfinder, pinWindow, nightDialogue
    case playlistDrawer, fullscreenEnter, fullscreenExit, moreActions, rotateVideo, infoInspector
    case playbackRepeatAll, playbackRepeatOne, playbackShuffle, playbackSequential
    case settingsGeneral, settingsPlayback, settingsAudioSubtitle, settingsVideoHDR
    case settingsLibrary, settingsShortcuts, settingsPro, settingsMenuBar, settingsAbout
    case lockShield, licenseKey, warningAlert, verifiedSeal, browserGlobe, documentPage, keyboardCommand, slidersControl
    case cinema, filmSingle, tvSeries, vinylAudio, posterGrid, listLayout, smartScrape
    case nasSmb, networkServer, externalDrive, localFolder, folderAdd, folderSettings
    case batchSelect, resumePlay, themes, searchGlass, watchedCheck, starFavorite, tagLabel
    case editPencil, locateScope, sortOrder, clearQueue, trayEmpty, clockHistory, statusBarTemplate, dropDownload
    case chevronLeft, chevronRight, chevronDown, chevronUpDown, closeMark, closeCircle
    case plusAdd, minusRemove, checkConfirm, checkboxEmpty, checkboxChecked, checkboxPartial
    case trashDelete, refreshSync, copyDoc, openExternal

    public static func fromSystemSymbol(_ name: String) -> SilkGlassSymbol? {
        switch name {
        case "play", "play.fill": return .play
        case "pause", "pause.fill": return .pause
        case "goforward", "goforward.5", "goforward.10", "goforward.15", "goforward.30": return .seekForward10
        case "gobackward", "gobackward.5", "gobackward.10", "gobackward.15", "gobackward.30": return .seekBackward10
        case "forward.fill": return .seekIndicatorForward
        case "backward.fill": return .seekIndicatorBackward
        case "backward.end", "backward.end.fill": return .previousTrack
        case "forward.end", "forward.end.fill": return .nextTrack
        case "backward.frame", "backward.frame.fill": return .frameStepPrev
        case "forward.frame", "forward.frame.fill": return .frameStepNext
        case "speaker.slash", "speaker.slash.fill": return .volumeMuted
        case "speaker.wave.1", "speaker.wave.1.fill": return .volumeLow
        case "speaker.wave.2", "speaker.wave.2.fill": return .volumeMedium
        case "speaker.wave.3", "speaker.wave.3.fill": return .volumeHigh
        case "waveform": return .audioTracks
        case "captions.bubble", "captions.bubble.fill", "sub": return .subtitlesAndSync
        case "sparkles.tv": return .hdrEnhance
        case "sparkles.tv.fill": return .hdrEnhanceActive
        case "sun.max.fill": return .sunHDR
        case "aspectratio": return .aspectRatio
        case "camera", "camera.fill": return .screenshot
        case "camera.viewfinder": return .screenshotViewfinder
        case "pin", "pin.fill": return .pinWindow
        case "moon.stars", "moon.stars.fill": return .nightDialogue
        case "sidebar.right", "list.bullet.rectangle": return .playlistDrawer
        case "arrow.up.left.and.arrow.down.right": return .fullscreenEnter
        case "arrow.down.right.and.arrow.up.left": return .fullscreenExit
        case "ellipsis": return .moreActions
        case "rotate.right": return .rotateVideo
        case "info.circle", "info.circle.fill": return .infoInspector
        case "repeat": return .playbackRepeatAll
        case "repeat.1": return .playbackRepeatOne
        case "shuffle": return .playbackShuffle
        case "arrow.forward.to.line": return .playbackSequential
        case "gearshape", "gearshape.fill": return .settingsGeneral
        case "play.circle", "play.circle.fill": return .settingsPlayback
        case "lock.fill": return .lockShield
        case "key.horizontal": return .licenseKey
        case "exclamationmark.triangle.fill": return .warningAlert
        case "checkmark.seal.fill": return .verifiedSeal
        case "safari": return .browserGlobe
        case "doc.text": return .documentPage
        case "command": return .keyboardCommand
        case "slider.horizontal.3": return .slidersControl
        case "film.stack", "film.stack.fill": return .cinema
        case "film": return .filmSingle
        case "tv", "play.square.stack": return .tvSeries
        case "music.note.list", "music.note": return .vinylAudio
        case "square.grid.2x2", "square.grid.2x2.fill": return .posterGrid
        case "list.bullet": return .listLayout
        case "sparkles": return .smartScrape
        case "externaldrive.connected.to.line.below", "externaldrive.connected.to.line.below.fill", "server.rack": return .nasSmb
        case "network": return .networkServer
        case "externaldrive.fill": return .externalDrive
        case "folder", "folder.fill": return .localFolder
        case "folder.badge.plus": return .folderAdd
        case "folder.badge.gearshape": return .folderSettings
        case "checklist": return .batchSelect
        case "magnifyingglass": return .searchGlass
        case "paintpalette", "paintpalette.fill": return .themes
        case "star.fill", "star": return .starFavorite
        case "tag": return .tagLabel
        case "pencil.and.outline": return .editPencil
        case "scope": return .locateScope
        case "arrow.up.arrow.down": return .sortOrder
        case "rectangle.stack.badge.minus": return .clearQueue
        case "tray": return .trayEmpty
        case "clock.arrow.circlepath": return .clockHistory
        case "arrow.down.circle.fill", "arrow.down.doc.fill": return .dropDownload
        case "chevron.left": return .chevronLeft
        case "chevron.right", "chevron.right.circle.fill": return .chevronRight
        case "chevron.down": return .chevronDown
        case "chevron.up.chevron.down": return .chevronUpDown
        case "xmark": return .closeMark
        case "xmark.circle.fill": return .closeCircle
        case "plus": return .plusAdd
        case "minus.circle.fill": return .minusRemove
        case "checkmark": return .checkConfirm
        case "checkmark.circle.fill": return .watchedCheck
        case "square", "circle": return .checkboxEmpty
        case "checkmark.square.fill": return .checkboxChecked
        case "minus.square.fill": return .checkboxPartial
        case "trash": return .trashDelete
        case "arrow.clockwise", "arrow.triangle.2.circlepath": return .refreshSync
        case "doc.on.doc": return .copyDoc
        case "arrow.up.right", "arrow.up.forward.square": return .openExternal
        default: return nil
        }
    }
}

@MainActor
public struct SilkGlassSystemIcon: View {
    public let systemName: String
    public var size: CGFloat
    public var tint: Color?
    public var isActive: Bool
    public var monochromeTemplate: Bool

    public init(
        _ systemName: String,
        size: CGFloat = 16,
        tint: Color? = nil,
        isActive: Bool = false,
        monochromeTemplate: Bool = false
    ) {
        self.systemName = systemName
        self.size = size
        self.tint = tint
        self.isActive = isActive
        self.monochromeTemplate = monochromeTemplate
    }

    public var body: some View {
        Color.clear.frame(width: size, height: size)
    }
}

@MainActor
public struct SilkGlassIcon: View {
    public let symbol: SilkGlassSymbol
    public var size: CGFloat
    public var tint: Color?
    public var isActive: Bool
    public var monochromeTemplate: Bool

    public init(
        _ symbol: SilkGlassSymbol,
        size: CGFloat = 16,
        tint: Color? = nil,
        isActive: Bool = false,
        monochromeTemplate: Bool = false
    ) {
        self.symbol = symbol
        self.size = size
        self.tint = tint
        self.isActive = isActive
        self.monochromeTemplate = monochromeTemplate
    }

    public var body: some View {
        Color.clear.frame(width: size, height: size)
    }
}

@MainActor
public struct SilkGlassSettingsBadge: View {
    public let symbol: SilkGlassSymbol
    public var size: CGFloat
    public var isProAccent: Bool

    public init(_ symbol: SilkGlassSymbol, size: CGFloat = 24, isProAccent: Bool = false) {
        self.symbol = symbol
        self.size = size
        self.isProAccent = isProAccent
    }

    public var body: some View {
        Color.clear.frame(width: size, height: size)
    }
}

@MainActor
public enum SilkGlassIconRenderer {
    public static func templateNSImage(for symbol: SilkGlassSymbol, pointSize: CGFloat = 15) -> NSImage {
        let img = NSImage(size: NSSize(width: pointSize, height: pointSize))
        img.isTemplate = true
        return img
    }

    public static func renderedNSImage(
        for symbol: SilkGlassSymbol,
        pointSize: CGFloat = 18,
        tint: Color? = nil,
        isActive: Bool = false
    ) -> NSImage {
        NSImage(size: NSSize(width: pointSize, height: pointSize))
    }

    public static func renderedSystemNSImage(
        _ systemName: String,
        pointSize: CGFloat = 18,
        tint: Color? = nil,
        isActive: Bool = false
    ) -> NSImage {
        NSImage(size: NSSize(width: pointSize, height: pointSize))
    }
}

public enum SilkSeriesGroupingHelper {
    public struct Bucket: Sendable {
        public let key: String
        public let tmdbId: Int?
        public let displayName: String
        public let episodes: [SilkMediaLibraryRecord]
        public init(key: String, tmdbId: Int?, displayName: String, episodes: [SilkMediaLibraryRecord]) {
            self.key = key
            self.tmdbId = tmdbId
            self.displayName = displayName
            self.episodes = episodes
        }
    }

    public static func groupEpisodes(_ episodes: [SilkMediaLibraryRecord]) -> [Bucket] { [] }
    public static func canonicalDisplayName(from episodes: [SilkMediaLibraryRecord]) -> String? { nil }
}
