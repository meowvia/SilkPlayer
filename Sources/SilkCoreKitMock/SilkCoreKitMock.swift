import AppKit
import AVFoundation
import AudioToolbox
import Combine
import CoreAudio
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import CryptoKit
import Foundation
import ImageIO
import Metal
import MetalKit
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers
import VideoToolbox

public enum SilkPlayerEngineError: Error, LocalizedError, Sendable, Equatable {
    case proRequiredForNetworkStreams
    case openFormatFailed(detail: String?)
    case networkReadTimeout
    case liveStreamInterrupted

    public var errorDescription: String? {
        switch self {
        case .proRequiredForNetworkStreams:
            return "SilkPlayer Pro required for network streams"
        case .openFormatFailed(let detail):
            if let detail, !detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "Failed to open media format: \(detail)"
            }
            return "Failed to open media format"
        case .networkReadTimeout:
            return "Network media read timed out. Please check your connection."
        case .liveStreamInterrupted:
            return "Live stream connection interrupted"
        }
    }
}

public struct SilkStreamOpenOptions: Sendable, Equatable {
    public var userAgent: String?
    public var referer: String?
    public var customHeaders: [String: String]
    public var isLiveHint: Bool
    public var allowInsecureTLS: Bool

    public init(
        userAgent: String? = nil,
        referer: String? = nil,
        customHeaders: [String: String] = [:],
        isLiveHint: Bool = false,
        allowInsecureTLS: Bool = false
    ) {
        self.userAgent = userAgent
        self.referer = referer
        self.customHeaders = customHeaders
        self.isLiveHint = isLiveHint
        self.allowInsecureTLS = allowInsecureTLS
    }
}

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

public struct SilkQualityEnhanceTrialStatus: Sendable, Equatable {
    public let isProActive: Bool
    public let isEnabled: Bool
    public let isTrialActive: Bool
    public let isTrialExhausted: Bool
    public let remainingSeconds: TimeInterval
    public let totalTrialSeconds: TimeInterval
    public let isBypassedByDynamicVision: Bool
    public let justExpired: Bool

    public init(
        isProActive: Bool = false,
        isEnabled: Bool = false,
        isTrialActive: Bool = false,
        isTrialExhausted: Bool = false,
        remainingSeconds: TimeInterval = 300.0,
        totalTrialSeconds: TimeInterval = 300.0,
        isBypassedByDynamicVision: Bool = false,
        justExpired: Bool = false
    ) {
        self.isProActive = isProActive
        self.isEnabled = isEnabled
        self.isTrialActive = isTrialActive
        self.isTrialExhausted = isTrialExhausted
        self.remainingSeconds = remainingSeconds
        self.totalTrialSeconds = totalTrialSeconds
        self.isBypassedByDynamicVision = isBypassedByDynamicVision
        self.justExpired = justExpired
    }
}

public enum SilkQualityEnhanceFingerprint {
    public static func compute(
        for url: URL,
        duration: TimeInterval = 0,
        videoWidth: Int = 0,
        videoHeight: Int = 0,
        videoCodec: String = ""
    ) -> String {
        "mock_\(url.lastPathComponent)_\(Int(duration))_\(videoWidth)x\(videoHeight)_\(videoCodec)"
    }
}

public final class SilkQualityEnhanceTrialLedger: @unchecked Sendable {
    public static let maxTrialSeconds: TimeInterval = 300.0
    public static let shared = SilkQualityEnhanceTrialLedger()
    public init(storageURL: URL? = nil, usePersistentStorage: Bool? = nil) {}
    public func remainingSeconds(for fingerprint: String) -> TimeInterval { Self.maxTrialSeconds }
    public func isExhausted(for fingerprint: String) -> Bool { false }
    @discardableResult
    public func beginSession(fingerprint: String, currentTime: TimeInterval) -> (allowed: Bool, remainingSeconds: TimeInterval) { (true, Self.maxTrialSeconds) }
    @discardableResult
    public func recordTick(fingerprint: String, currentTime: TimeInterval, wallElapsed: TimeInterval, isPlaying: Bool) -> (stillAllowed: Bool, remainingSeconds: TimeInterval) { (true, Self.maxTrialSeconds) }
    @discardableResult
    public func recordSeek(fingerprint: String, fromTime: TimeInterval, toTime: TimeInterval) -> (stillAllowed: Bool, remainingSeconds: TimeInterval) { (true, Self.maxTrialSeconds) }
    public func endSession(fingerprint: String, currentTime: TimeInterval) {}
    public func resetAllForTesting() {}
}

@MainActor
public protocol SilkEngineDelegate: AnyObject {
    func engineDidUpdateState(_ state: SilkPlaybackState)
    func engineDidUpdateTime(currentTime: TimeInterval, duration: TimeInterval)
    func engineDidFinishPlayback(error: (any Error)?)
    func engineDidUpdateBuffering(progress: Double)
    func engineDidReceiveSubtitleCue(_ cue: SubtitleCue, streamIndex: Int32)
    func engineDidClearSubtitles(at time: TimeInterval, streamIndex: Int32)
    func engineDidReceiveASSPacket(_ packet: SilkASSPacket, streamIndex: Int32)
    func engineDidUpdateQualityEnhanceTrialState(_ status: SilkQualityEnhanceTrialStatus)
    func engineDidUpdateVideoColorMetadata()
}

extension SilkEngineDelegate {
    public func engineDidReceiveSubtitleCue(_ cue: SubtitleCue, streamIndex: Int32) {}
    public func engineDidClearSubtitles(at time: TimeInterval, streamIndex: Int32) {}
    public func engineDidReceiveASSPacket(_ packet: SilkASSPacket, streamIndex: Int32) {}
    public func engineDidUpdateQualityEnhanceTrialState(_ status: SilkQualityEnhanceTrialStatus) {}
    public func engineDidUpdateVideoColorMetadata() {}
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
    public var isAmbientLetterboxEnabled: Bool = false
    public var isPassthroughActive: Bool = false
    nonisolated(unsafe) public var onFirstFrameRendered: (@MainActor @Sendable () -> Void)? = nil

    public func captureLastFrameImage() -> NSImage? { nil }

    public func setQualityEnhancementEnabled(_ enabled: Bool, animated: Bool) {
        isQualityEnhancementEnabled = enabled
    }
    public func renderCurrentFrameImmediately() {}
    public func updateMetalGeometry() {}
    public func updateMetalGeometryAndRedraw() {}
    public func updateColorPipeline() {}
    public func clear() {}

    override public func hitTest(_ point: NSPoint) -> NSView? {
        return nil
    }
}

public struct SilkPacketQueue<Element> {
    private var storage: [Element] = []
    private var head: Int = 0

    public init() {}

    public var count: Int { storage.count - head }
    public var isEmpty: Bool { head >= storage.count }
    public var first: Element? { head < storage.count ? storage[head] : nil }
    public var last: Element? { head < storage.count ? storage.last : nil }

    public mutating func append(_ element: Element) {
        storage.append(element)
    }

    public mutating func prepend(_ element: Element) {
        if head > 0 {
            head -= 1
            storage[head] = element
        } else {
            storage.insert(element, at: 0)
        }
    }

    public mutating func dequeue() -> Element? {
        guard head < storage.count else { return nil }
        let element = storage[head]
        head += 1
        if head >= 64 && head * 2 >= storage.count {
            storage.removeFirst(head)
            head = 0
        } else if head >= storage.count {
            storage.removeAll(keepingCapacity: true)
            head = 0
        }
        return element
    }

    public mutating func drain(_ body: (Element) -> Void) {
        if head < storage.count {
            for i in head..<storage.count {
                body(storage[i])
            }
        }
        storage.removeAll(keepingCapacity: false)
        head = 0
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
    public var isLiveStream: Bool = false
    public var isSeekable: Bool = true
    public var attachedPictureData: Data? = nil
    public var volume: Float = 1.0
    public var isMuted: Bool = false
    public var playbackRate: Double = 1.0
    public var isAmbientLetterboxEnabled: Bool = false
    public var isQualityEnhancementEnabled: Bool = false
    public var isQualityEnhanceTrialActive: Bool = false
    public var isQualityEnhanceTrialExhausted: Bool = false
    public var qualityEnhanceTrialRemainingSeconds: TimeInterval = 300.0
    public var qualityEnhanceTrialStatus: SilkQualityEnhanceTrialStatus {
        SilkQualityEnhanceTrialStatus(
            isProActive: SilkProLicenseEngine.shared.isProActive,
            isEnabled: isQualityEnhancementEnabled,
            isTrialActive: isQualityEnhanceTrialActive,
            isTrialExhausted: isQualityEnhanceTrialExhausted,
            remainingSeconds: qualityEnhanceTrialRemainingSeconds,
            isBypassedByDynamicVision: isHardwareDynamicVisionActive
        )
    }
    public func setQualityEnhancementEnabled(_ enabled: Bool, animated: Bool = true) {
        isQualityEnhancementEnabled = enabled && !isHardwareDynamicVisionActive
        renderView.setQualityEnhancementEnabled(isQualityEnhancementEnabled, animated: animated)
    }
    public var isSpatialAudioEnabled: Bool = false
    public var isBitstreamPassthroughEnabled: Bool = false
    public var isHardwareDynamicVisionEnabled: Bool = true
    public var isHardwareDynamicVisionActive: Bool { activeDynamicVisionMode.isPassthrough }
    public var activeDynamicVisionMode: SilkDynamicVisionMode = .none
    public var isHDR10Plus: Bool = false
    public var isAudioRhythmMonitoringEnabled: Bool = false
    public var mediaTelemetrySnapshot: SilkMediaTelemetrySnapshot { SilkMediaTelemetrySnapshot() }
    public func trimTransientMemory(keepPacketQueue: Bool = true) {}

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

    nonisolated public static func resolveMountedVolumeURL(
        forSMBURL smbURL: URL,
        mountedVolumes: [(mountPoint: URL, remountURL: URL)]? = nil
    ) -> URL? {
        guard smbURL.scheme?.lowercased() == "smb",
              let rawHost = smbURL.host?.lowercased(),
              !rawHost.isEmpty else {
            return nil
        }
        let normalizeHost: (String) -> String = { $0.hasSuffix(".local") ? String($0.dropLast(6)) : $0 }
        let targetHost = normalizeHost(rawHost)
        let smbParts = smbURL.pathComponents.filter { $0 != "/" }
        guard let targetShare = smbParts.first?.lowercased(), !targetShare.isEmpty else { return nil }
        let relativeSubpath = smbParts.dropFirst()
        let volumes = mountedVolumes ?? []
        for entry in volumes {
            guard entry.remountURL.scheme?.lowercased() == "smb",
                  let remountHostRaw = entry.remountURL.host?.lowercased() else { continue }
            let remountHost = normalizeHost(remountHostRaw)
            guard remountHost == targetHost || remountHostRaw == rawHost else { continue }
            let remountParts = entry.remountURL.pathComponents.filter { $0 != "/" }
            guard let remountShare = remountParts.first?.lowercased(), remountShare == targetShare else { continue }
            var resolved = entry.mountPoint
            for component in relativeSubpath { resolved.appendPathComponent(component) }
            return resolved
        }
        return nil
    }

    public static func networkOpenOptionsDictionary(
        for url: URL,
        options: SilkStreamOpenOptions = SilkStreamOpenOptions(),
        isLive: Bool
    ) -> [String: String] {
        var dict: [String: String] = [:]
        let scheme = url.scheme?.lowercased() ?? ""
        let isHTTPOrHLS = ["http", "https", "hls", "mmsh"].contains(scheme)
        dict["rw_timeout"] = "8000000"
        if !isHTTPOrHLS {
            dict["timeout"] = "8000000"
        }
        if isHTTPOrHLS {
            dict["reconnect"] = "1"
            dict["reconnect_streamed"] = "1"
            dict["reconnect_delay_max"] = "4"
            dict["extension_picky"] = "0"
            dict["allowed_extensions"] = "ALL"
            dict["allowed_segment_extensions"] = "ALL"
            let lowerAbs = url.absoluteString.lowercased()
            let ext = url.pathExtension.lowercased()
            if isLive && (scheme == "http" || scheme == "https")
                && !lowerAbs.contains(".m3u8") && !lowerAbs.contains(".m3u")
                && (ext == "ts" || ext == "flv") {
                dict["reconnect_at_eof"] = "1"
            }
        }
        if let ua = options.userAgent?.trimmingCharacters(in: .whitespacesAndNewlines), !ua.isEmpty {
            dict["user_agent"] = ua
        } else if isHTTPOrHLS {
            dict["user_agent"] = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15"
        }
        if let ref = options.referer?.trimmingCharacters(in: .whitespacesAndNewlines), !ref.isEmpty {
            dict["referer"] = ref
        }
        if !options.customHeaders.isEmpty {
            let sortedPairs = options.customHeaders
                .filter { !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            if !sortedPairs.isEmpty {
                dict["headers"] = sortedPairs.map { "\($0.key): \($0.value)\r\n" }.joined()
            }
        }
        return dict
    }

    nonisolated public static func evaluateVideoAheadDesyncActionForTesting(
        diffSeconds: Double,
        hasAudio: Bool,
        hasAudioOutputStarted: Bool,
        hasAudioSamples: Bool,
        secondsSinceSeekOrPreRoll: Double,
        secondsSinceLastAutoResync: Double,
        isLiveStream: Bool
    ) -> String {
        guard hasAudio, hasAudioOutputStarted, diffSeconds > 0.002 else {
            return "none"
        }
        if diffSeconds <= 1.25 {
            return "waitForAudioCatchup"
        }
        if diffSeconds <= 2.50 {
            if secondsSinceSeekOrPreRoll < 3.0 {
                return "waitForAudioCatchup"
            }
            if !hasAudioSamples {
                return isLiveStream ? "inlineAudioReanchor" : (secondsSinceLastAutoResync >= 4.0 ? "seekResync" : "waitForAudioCatchup")
            }
            return "waitForAudioCatchup"
        }
        if isLiveStream {
            return "inlineAudioReanchor"
        }
        if secondsSinceSeekOrPreRoll >= 3.0 && secondsSinceLastAutoResync >= 4.0 {
            return "seekResync"
        }
        return "waitForAudioCatchup"
    }

    public static func probeLoopbackHLSDemuxForTesting(
        url: URL,
        streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions(isLiveHint: true)
    ) -> (opened: Bool, isLiveStream: Bool, hasVideo: Bool, videoWidth: Int, videoHeight: Int) {
        (false, false, false, 0, 0)
    }

    public static func probeLocalDemuxNormalizationForTesting(
        url: URL,
        seekSeconds: TimeInterval = 2.0
    ) -> (
        opened: Bool,
        isLiveStream: Bool,
        duration: Double,
        startTimeOffset: Double,
        firstVideoPacketPts: Double?,
        firstAudioPacketPts: Double?,
        keyframeAtOrBeforeSeek: Double?,
        postSeekVideoPacketPts: Double?,
        decodedFramePtsAfterSeekZero: Double?
    ) {
        (false, false, 0, 0, nil, nil, nil, nil, nil)
    }

    nonisolated public static func evaluateRemoteCushionFastPathReleaseForTesting(
        pendingAudioPlayAfterPreRoll: Bool,
        hasAudioStream: Bool,
        isPassthrough: Bool
    ) -> (resumeAudio: Bool, resumePassthroughClock: Bool, notifyPlaying: Bool) {
        (
            resumeAudio: pendingAudioPlayAfterPreRoll && hasAudioStream,
            resumePassthroughClock: isPassthrough,
            notifyPlaying: true
        )
    }

    nonisolated public static func evaluatePassthroughPostDequeueActionForTesting(
        isRunning: Bool,
        isEnginePlaying: Bool,
        isSeeking: Bool,
        isPassthroughMode: Bool
    ) -> String {
        guard isRunning, !isSeeking, isPassthroughMode else {
            return "discard"
        }
        if !isEnginePlaying {
            return "requeueAtFront"
        }
        return "proceed"
    }

    nonisolated public static func evaluatePassthroughDecodeFailureDecisionForTesting(
        alreadyFallbackDisabled: Bool,
        isPassthroughMode: Bool,
        isRunning: Bool,
        hasDisplayedFrame: Bool,
        canSeekRecover: Bool,
        recoveryInProgress: Bool,
        recoveryCount: Int,
        maxRecoveryAttempts: Int = 1,
        secondsSinceLastRecovery: Double? = nil,
        recoveryCooldownResetSeconds: Double = 30.0
    ) -> String {
        guard !alreadyFallbackDisabled, isPassthroughMode, isRunning else {
            return "ignore"
        }
        if recoveryInProgress {
            return "ignore"
        }
        let effectiveRecoveryCount: Int
        if recoveryCount > 0,
           let elapsed = secondsSinceLastRecovery,
           elapsed >= recoveryCooldownResetSeconds {
            effectiveRecoveryCount = 0
        } else {
            effectiveRecoveryCount = recoveryCount
        }
        if hasDisplayedFrame && canSeekRecover && effectiveRecoveryCount < maxRecoveryAttempts {
            return "attemptRecovery"
        }
        return "fallbackToMetal"
    }

    nonisolated public static func evaluatePassthroughFlushResumeDecisionForTesting(
        alreadyFallbackDisabled: Bool,
        isPassthroughMode: Bool,
        isRunning: Bool,
        canSeekRecover: Bool,
        recoveryInProgress: Bool,
        recentFlushResumeCount: Int,
        maxFlushResumesInWindow: Int = 3
    ) -> String {
        guard !alreadyFallbackDisabled, isPassthroughMode, isRunning else {
            return "ignore"
        }
        if recoveryInProgress {
            return "ignore"
        }
        guard canSeekRecover else {
            return "fallbackToMetal"
        }
        if recentFlushResumeCount < maxFlushResumesInWindow {
            return "flushAndSeek"
        }
        return "fallbackToMetal"
    }

    nonisolated public static func applyAudioSoftLimiterForTesting(samples: inout [Float]) {
        var peak: Float = 0.0
        for s in samples {
            let a = abs(s)
            if a > peak { peak = a }
        }
        guard peak > 1.0 else { return }
        for i in samples.indices {
            let x = samples[i]
            let ax = abs(x)
            if ax > 0.85 {
                let sign: Float = x < 0 ? -1.0 : 1.0
                let excess = ax - 0.85
                samples[i] = sign * (0.85 + 0.15 * tanh(excess / 0.15))
            }
        }
    }

    public init() {}
    public static func debugNetworkOptions(
        for url: URL,
        options: SilkStreamOpenOptions,
        isLive: Bool = false
    ) -> [String: String] { [:] }
    public func open(url: URL, streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions()) -> Bool {
        if !url.isFileURL && !SilkProLicenseEngine.shared.isProActive {
            return false
        }
        return true
    }
    public func openAsync(
        url: URL,
        streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions(),
        autoPlay: Bool = false,
        completion: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        if !url.isFileURL && !SilkProLicenseEngine.shared.isProActive {
            completion(false)
            return
        }
        completion(true)
    }
    public func openAsyncForFailover(
        url: URL,
        streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions(),
        timeoutSeconds: TimeInterval = SilkLiveFailoverCoordinator.defaultAttemptTimeout,
        completion: @escaping @MainActor @Sendable (SilkLiveOpenAttemptOutcome) -> Void
    ) {
        if !url.isFileURL && !SilkProLicenseEngine.shared.isProActive {
            completion(.failed("SilkPlayer Pro required for network streams"))
            return
        }
        completion(.succeeded(latencyMs: 1))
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
    func player(layer: SilkPlayerLayer, didReceiveSubtitleCue cue: SubtitleCue, streamIndex: Int32)
    func player(layer: SilkPlayerLayer, didClearSubtitlesAt time: TimeInterval, streamIndex: Int32)
    func player(layer: SilkPlayerLayer, didReceiveASSPacket packet: SilkASSPacket, streamIndex: Int32)
    func player(layer: SilkPlayerLayer, didUpdateQualityEnhanceTrialStatus status: SilkQualityEnhanceTrialStatus)
    func playerDidUpdateVideoColorMetadata(layer: SilkPlayerLayer)
}

extension SilkPlayerLayerDelegate {
    public func player(layer: SilkPlayerLayer, didReceiveSubtitleCue cue: SubtitleCue, streamIndex: Int32) {}
    public func player(layer: SilkPlayerLayer, didClearSubtitlesAt time: TimeInterval, streamIndex: Int32) {}
    public func player(layer: SilkPlayerLayer, didReceiveASSPacket packet: SilkASSPacket, streamIndex: Int32) {}
    public func player(layer: SilkPlayerLayer, didUpdateQualityEnhanceTrialStatus status: SilkQualityEnhanceTrialStatus) {}
    public func playerDidUpdateVideoColorMetadata(layer: SilkPlayerLayer) {}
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

    nonisolated public static func resolveMountedVolumeURL(
        forSMBURL smbURL: URL,
        mountedVolumes: [(mountPoint: URL, remountURL: URL)]? = nil
    ) -> URL? {
        guard smbURL.scheme?.lowercased() == "smb",
              let rawHost = smbURL.host?.lowercased(),
              !rawHost.isEmpty else {
            return nil
        }
        let normalizeHost: (String) -> String = { $0.hasSuffix(".local") ? String($0.dropLast(6)) : $0 }
        let targetHost = normalizeHost(rawHost)
        let smbParts = smbURL.pathComponents.filter { $0 != "/" }
        guard let targetShare = smbParts.first?.lowercased(), !targetShare.isEmpty else { return nil }
        let relativeSubpath = smbParts.dropFirst()
        let volumes = mountedVolumes ?? []
        for entry in volumes {
            guard entry.remountURL.scheme?.lowercased() == "smb",
                  let remountHostRaw = entry.remountURL.host?.lowercased() else { continue }
            let remountHost = normalizeHost(remountHostRaw)
            guard remountHost == targetHost || remountHostRaw == rawHost else { continue }
            let remountParts = entry.remountURL.pathComponents.filter { $0 != "/" }
            guard let remountShare = remountParts.first?.lowercased(), remountShare == targetShare else { continue }
            var resolved = entry.mountPoint
            for component in relativeSubpath { resolved.appendPathComponent(component) }
            return resolved
        }
        return nil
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
    public var isHDR10: Bool
    public var isHLG: Bool
    public var isHDR10Plus: Bool
    public let isFullRange: Bool
    public var dynamicRangeBadge: String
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
        isHDR10: Bool = false,
        isHLG: Bool = false,
        isHDR10Plus: Bool = false,
        isFullRange: Bool = false,
        dynamicRangeBadge: String = "",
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
        self.isHDR10 = isHDR10
        self.isHLG = isHLG
        self.isHDR10Plus = isHDR10Plus
        self.isFullRange = isFullRange
        self.dynamicRangeBadge = dynamicRangeBadge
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
    public var isLiveStream: Bool { engine.isLiveStream }
    public var isSeekable: Bool { engine.isSeekable }
    public var isRemoteSource: Bool { false }
    public var bufferedAheadDuration: TimeInterval { 0 }
    public var networkIngressBytesPerSecond: Double { 0 }
    public var attachedPictureData: Data? { engine.attachedPictureData }
    public var fontAttachments: [SilkFontAttachment] { [] }
    public var audioRhythmBands: [Float] { [0.4, 0.6, 0.3, 0.7, 0.5, 0.4, 0.3] }
    public var isAudioRhythmMonitoringEnabled: Bool {
        get { engine.isAudioRhythmMonitoringEnabled }
        set { engine.isAudioRhythmMonitoringEnabled = newValue }
    }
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
    public func cancelOpen() {}
}

@MainActor
public final class SilkAudioOutputCapabilityMonitor: ObservableObject {
    @Published public private(set) var supportsBitstreamPassthrough: Bool = false

    public init() {}

    public static func currentOutputSupportsBitstreamPassthrough() -> Bool {
        false
    }

    public func refresh() {
        supportsBitstreamPassthrough = false
    }
}

public final class SilkPlayerLayer: NSObject, SilkEngineDelegate {
    public let player: SilkPlayerWrapper
    public weak var delegate: (any SilkPlayerLayerDelegate)?
    public let options: SilkPlayerOptions

    public var hasVideo: Bool { player.hasVideo }
    public var isAudioOnly: Bool { player.isAudioOnly }
    public var isLiveStream: Bool { player.isLiveStream }
    public var isSeekable: Bool { player.isSeekable }
    public var isRemoteSource: Bool { player.isRemoteSource }
    public var bufferedAheadDuration: TimeInterval { player.bufferedAheadDuration }
    public var networkIngressBytesPerSecond: Double { player.networkIngressBytesPerSecond }
    public var attachedPictureData: Data? { player.attachedPictureData }
    public var fontAttachments: [SilkFontAttachment] { player.fontAttachments }
    public var audioRhythmBands: [Float] { player.audioRhythmBands }
    public var isAudioRhythmMonitoringEnabled: Bool {
        get { player.engine.isAudioRhythmMonitoringEnabled }
        set { player.engine.isAudioRhythmMonitoringEnabled = newValue }
    }
    public var isQualityEnhancementEnabled: Bool {
        get { player.engine.isQualityEnhancementEnabled }
        set { player.engine.isQualityEnhancementEnabled = newValue }
    }
    public var qualityEnhanceTrialStatus: SilkQualityEnhanceTrialStatus {
        player.engine.qualityEnhanceTrialStatus
    }
    public var isQualityEnhanceTrialActive: Bool {
        player.engine.isQualityEnhanceTrialActive
    }
    public var isQualityEnhanceTrialExhausted: Bool {
        player.engine.isQualityEnhanceTrialExhausted
    }
    public var qualityEnhanceTrialRemainingSeconds: TimeInterval {
        player.engine.qualityEnhanceTrialRemainingSeconds
    }
    public func setQualityEnhancementEnabled(_ enabled: Bool, animated: Bool = true) {
        player.engine.setQualityEnhancementEnabled(enabled, animated: animated)
    }
    public var isSpatialAudioEnabled: Bool = false
    public var isBitstreamPassthroughEnabled: Bool = false
    public var isAmbientLetterboxEnabled: Bool = false
    public var isHardwareDynamicVisionEnabled: Bool = true
    public var isHardwareDynamicVisionActive: Bool { player.engine.isHardwareDynamicVisionActive }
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

    public func open(url: URL, streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions()) -> Bool {
        player.engine.open(url: url, streamOptions: streamOptions)
    }
    public func openAsync(
        url: URL,
        streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions(),
        autoPlay: Bool = false,
        completion: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        player.engine.openAsync(url: url, streamOptions: streamOptions, autoPlay: autoPlay, completion: completion)
    }
    public func openAsyncForFailover(
        url: URL,
        streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions(),
        timeoutSeconds: TimeInterval = SilkLiveFailoverCoordinator.defaultAttemptTimeout,
        completion: @escaping @MainActor @Sendable (SilkLiveOpenAttemptOutcome) -> Void
    ) {
        player.engine.openAsyncForFailover(
            url: url,
            streamOptions: streamOptions,
            timeoutSeconds: timeoutSeconds,
            completion: completion
        )
    }
    public func play() {}
    public func pause() {}
    public func trimTransientMemory(keepPacketQueue: Bool = true) {
        player.engine.trimTransientMemory(keepPacketQueue: keepPacketQueue)
    }
    public func stop() {}
    public func close() {}
    public func cancelOpen() {}
    public func requestSeek(time: Double, exact: Bool = true) {}
    public func seek(time: Double, autoPlay: Bool = true, completion: ((Bool) -> Void)? = nil) {
        completion?(true)
    }
    public func engineDidUpdateState(_ state: SilkPlaybackState) {}
    public func engineDidUpdateTime(currentTime: TimeInterval, duration: TimeInterval) {}
    public func engineDidFinishPlayback(error: (any Error)?) {}
    public func engineDidUpdateBuffering(progress: Double) {}
    public func engineDidReceiveSubtitleCue(_ cue: SubtitleCue, streamIndex: Int32) {}
}

// MARK: - Subtitles & Models
public struct SilkFontAttachment: @unchecked Sendable, Equatable {
    public let name: String
    public let data: Data
    public init(name: String, data: Data) {
        self.name = name
        self.data = data
    }
}

public struct SilkASSPacket: @unchecked Sendable, Equatable {
    public let startMs: Int64
    public let durationMs: Int64
    public let data: Data
    public init(startMs: Int64, durationMs: Int64, data: Data) {
        self.startMs = startMs
        self.durationMs = durationMs
        self.data = data
    }
}

public final class SilkLibassSession: @unchecked Sendable {
    public init?(fontAttachments: [SilkFontAttachment] = []) { nil }
    public func registerFontAttachments(_ attachments: [SilkFontAttachment]) {}
    public func loadMemoryASS(_ utf8Data: Data) -> Bool { false }
    public func configureEmbeddedTrack(codecPrivate: Data?, packets: [SilkASSPacket] = []) -> Bool { false }
    public func appendPacket(_ packet: SilkASSPacket) {}
    public func appendPackets(_ packets: [SilkASSPacket]) {}
    public func renderFrame(at timeSeconds: Double, fontScale: Double, canvasSize: CGSize, storageSize: CGSize) -> (part: SubtitlePart?, changed: Bool) {
        (nil, false)
    }
}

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
    public var canvasSize: CGSize?
    public var text: NSAttributedString?
    public var textPosition: TextPosition?

    public init(
        id: UUID = UUID(),
        image: NSImage? = nil,
        origin: CGPoint = .zero,
        canvasSize: CGSize? = nil,
        text: NSAttributedString? = nil,
        textPosition: TextPosition? = nil
    ) {
        self.id = id
        self.image = image
        self.origin = origin
        self.canvasSize = canvasSize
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
    public let bitmapSignature: UInt64?

    public init(
        startTime: TimeInterval = 0,
        endTime: TimeInterval = 0,
        text: String = "",
        attributedText: NSAttributedString? = nil,
        image: NSImage? = nil,
        origin: CGPoint = .zero,
        position: TextPosition? = nil,
        bitmapSignature: UInt64? = nil
    ) {
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
        self.attributedText = attributedText
        self.image = image
        self.origin = origin
        self.position = position
        if let bitmapSignature {
            self.bitmapSignature = bitmapSignature
        } else if let image {
            self.bitmapSignature = Self.computeBitmapSignature(for: image)
        } else {
            self.bitmapSignature = nil
        }
    }

    public func withTimeRange(startTime: TimeInterval? = nil, endTime: TimeInterval? = nil) -> SubtitleCue {
        SubtitleCue(
            startTime: startTime ?? self.startTime,
            endTime: endTime ?? self.endTime,
            text: self.text,
            attributedText: self.attributedText,
            image: self.image,
            origin: self.origin,
            position: self.position,
            bitmapSignature: self.bitmapSignature
        )
    }

    public static func fnv1a64(_ bytes: UnsafeRawBufferPointer) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for b in bytes {
            hash ^= UInt64(b)
            hash &*= 1_099_511_628_211
        }
        return hash
    }

    public static func computeBitmapSignature(for image: NSImage) -> UInt64? {
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let data = cg.dataProvider?.data {
            let ptr = CFDataGetBytePtr(data)
            let len = CFDataGetLength(data)
            if let ptr, len > 0 {
                return fnv1a64(UnsafeRawBufferPointer(start: ptr, count: len))
            }
        }
        if let tiff = image.tiffRepresentation, !tiff.isEmpty {
            return tiff.withUnsafeBytes { fnv1a64($0) }
        }
        return nil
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
    public var assSession: SilkLibassSession?

    public init(
        id: UUID = UUID(),
        subtitleID: String = "",
        name: String = "",
        languageCode: String? = nil,
        isEnabled: Bool = false,
        isExternal: Bool = false,
        isForced: Bool = false,
        cues: [SubtitleCue] = [],
        assSession: SilkLibassSession? = nil
    ) {
        self.id = id
        self.subtitleID = subtitleID
        self.name = name
        self.languageCode = languageCode
        self.isEnabled = isEnabled
        self.isExternal = isExternal
        self.isForced = isForced
        self.cues = cues
        self.assSession = assSession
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
    static func normalizeLineEndings(_ s: String) -> String {
        guard s.utf8.contains(0x0D) else { return s }
        return s.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }
    public static func cleanSubtitleText(_ s: String) -> String {
        normalizeLineEndings(s)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\{[^}]+\\}", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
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
    public var subtitleScale: Double = 1.0
    public var videoRenderSize: CGSize = CGSize(width: 1920, height: 1080)
    public var fontAttachments: [SilkFontAttachment] = []
    @Published public var url: URL? = nil
    public var onExternalSubtitlesLoaded: (@MainActor () -> Void)? = nil
    private var lastQueryTime: Double = 0.0

    public func appendLiveASSPacket(_ packet: SilkASSPacket, streamIndex: Int32? = nil) {}

    nonisolated public static func shouldProbeWebDAVSubtitles(for mediaURL: URL) -> Bool {
        guard let scheme = mediaURL.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return false
        }
        let path = mediaURL.path.lowercased()
        let query = (mediaURL.query ?? "").lowercased()
        if path.contains("/videos/") && (path.contains("/stream") || path.contains("/master.m3u8")) {
            return false
        }
        if path.contains("/items/") && path.contains("/download") {
            return false
        }
        let mediaServerQueryMarkers = ["mediasourceid=", "static=true", "api_key=", "x-emby-token=", "playsessionid="]
        if mediaServerQueryMarkers.contains(where: { query.contains($0) }) {
            return false
        }
        return true
    }

    nonisolated public static func resolveMountedVolumeURL(
        forSMBURL smbURL: URL,
        mountedVolumes: [(mountPoint: URL, remountURL: URL)]? = nil
    ) -> URL? {
        guard smbURL.scheme?.lowercased() == "smb",
              let rawHost = smbURL.host?.lowercased(),
              !rawHost.isEmpty else {
            return nil
        }
        let normalizeHost: (String) -> String = { $0.hasSuffix(".local") ? String($0.dropLast(6)) : $0 }
        let targetHost = normalizeHost(rawHost)
        let smbParts = smbURL.pathComponents.filter { $0 != "/" }
        guard let targetShare = smbParts.first?.lowercased(), !targetShare.isEmpty else { return nil }
        let relativeSubpath = smbParts.dropFirst()
        let volumes = mountedVolumes ?? []
        for entry in volumes {
            guard entry.remountURL.scheme?.lowercased() == "smb",
                  let remountHostRaw = entry.remountURL.host?.lowercased() else { continue }
            let remountHost = normalizeHost(remountHostRaw)
            guard remountHost == targetHost || remountHostRaw == rawHost else { continue }
            let remountParts = entry.remountURL.pathComponents.filter { $0 != "/" }
            guard let remountShare = remountParts.first?.lowercased(), remountShare == targetShare else { continue }
            var resolved = entry.mountPoint
            for component in relativeSubpath { resolved.appendPathComponent(component) }
            return resolved
        }
        return nil
    }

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
        var seenTextKeys = Set<String>()
        var dedupedCues: [SubtitleCue] = []
        dedupedCues.reserveCapacity(matching.count)
        for cue in matching {
            if cue.image == nil {
                let key = "\(Self.alignmentKey(for: cue.position))\u{1F}\(Self.normalizedComparableText(cue.text))"
                if !seenTextKeys.insert(key).inserted {
                    continue
                }
            }
            dedupedCues.append(cue)
        }
        let newParts = dedupedCues.map { cue in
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
    private func shouldAcceptLiveCallback(streamIndex: Int32?, for active: SubtitleInfo) -> Bool {
        guard let streamIndex else { return true }
        if active.isExternal { return false }
        guard let activeStreamID = Int32(active.subtitleID) else { return false }
        return activeStreamID == streamIndex
    }
    public func clearLiveBitmapCues(at time: TimeInterval, streamIndex: Int32? = nil) {
        guard let active = selectedSubtitleInfo, shouldAcceptLiveCallback(streamIndex: streamIndex, for: active) else { return }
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
    nonisolated private static func normalizedComparableText(_ text: String) -> String {
        SilkSubtitleParser.normalizeLineEndings(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    nonisolated private static func alignmentKey(for position: TextPosition?) -> String {
        switch position?.verticalAlign ?? .bottom {
        case .top: return "top"
        case .center: return "center"
        case .bottom: return "bottom"
        }
    }
    @discardableResult
    nonisolated public static func mergeIncomingCue(_ incoming: SubtitleCue, into cues: inout [SubtitleCue]) -> Bool {
        if incoming.image != nil {
            for i in cues.indices {
                let existing = cues[i]
                guard existing.image != nil else { continue }
                let sameOrigin = abs(existing.origin.x - incoming.origin.x) < 1.0 && abs(existing.origin.y - incoming.origin.y) < 1.0
                let sameSize = existing.image?.size == incoming.image?.size
                guard sameOrigin && sameSize else { continue }

                let sameContent: Bool
                let timeDelta = abs(existing.startTime - incoming.startTime)
                let intervalsOverlap = max(existing.startTime, incoming.startTime) <= min(existing.endTime, incoming.endTime) + 0.10
                if let sigA = existing.bitmapSignature, let sigB = incoming.bitmapSignature {
                    sameContent = (sigA == sigB) && (timeDelta <= 0.25 || intervalsOverlap)
                } else {
                    sameContent = (timeDelta < 0.05)
                }

                if sameContent {
                    let mergedStart = min(existing.startTime, incoming.startTime)
                    let mergedEnd = max(existing.endTime, incoming.endTime)
                    if mergedStart != existing.startTime || mergedEnd != existing.endTime {
                        cues[i] = existing.withTimeRange(startTime: mergedStart, endTime: mergedEnd)
                        if i > 0 && cues[i].startTime < cues[i - 1].startTime {
                            cues.sort { $0.startTime < $1.startTime }
                        }
                        return true
                    }
                    return false
                }
            }

            var adjustedEnd = incoming.endTime
            for i in cues.indices {
                let existing = cues[i]
                guard existing.image != nil else { continue }
                if existing.startTime < incoming.startTime - 0.05 && existing.endTime > incoming.startTime {
                    cues[i] = existing.withTimeRange(endTime: incoming.startTime)
                } else if existing.startTime > incoming.startTime + 0.05 && existing.startTime < adjustedEnd {
                    adjustedEnd = existing.startTime
                }
            }
            let cueToInsert = (adjustedEnd != incoming.endTime)
                ? incoming.withTimeRange(endTime: max(incoming.startTime + 0.1, adjustedEnd))
                : incoming
            let needsSort = cues.last.map { cueToInsert.startTime < $0.startTime } ?? false
            cues.append(cueToInsert)
            if needsSort {
                cues.sort { $0.startTime < $1.startTime }
            }
            return true
        }

        let incomingNormText = Self.normalizedComparableText(incoming.text)
        for i in cues.indices {
            let existing = cues[i]
            guard existing.image == nil else { continue }
            let sameAlign = existing.position?.verticalAlign == incoming.position?.verticalAlign
                || existing.position == nil
                || incoming.position == nil
            guard sameAlign else { continue }
            guard Self.normalizedComparableText(existing.text) == incomingNormText else { continue }

            let timeDelta = abs(existing.startTime - incoming.startTime)
            let intervalsOverlap = max(existing.startTime, incoming.startTime) <= min(existing.endTime, incoming.endTime)
            guard timeDelta <= 0.25 || intervalsOverlap else { continue }

            let mergedStart = min(existing.startTime, incoming.startTime)
            let mergedEnd = max(existing.endTime, incoming.endTime)
            if mergedStart != existing.startTime || mergedEnd != existing.endTime {
                cues[i] = existing.withTimeRange(startTime: mergedStart, endTime: mergedEnd)
                if i > 0 && cues[i].startTime < cues[i - 1].startTime {
                    cues.sort { $0.startTime < $1.startTime }
                }
                return true
            }
            return false
        }

        let needsSort = cues.last.map { incoming.startTime < $0.startTime } ?? false
        cues.append(incoming)
        if needsSort {
            cues.sort { $0.startTime < $1.startTime }
        }
        return true
    }

    public func appendLiveCue(_ cue: SubtitleCue, streamIndex: Int32? = nil) {
        guard let active = selectedSubtitleInfo, shouldAcceptLiveCallback(streamIndex: streamIndex, for: active) else { return }
        if Self.mergeIncomingCue(cue, into: &active.cues) {
            if cue.image != nil {
                let maxBitmapCues = 160
                var bitmapCount = active.cues.reduce(0) { $0 + ($1.image != nil ? 1 : 0) }
                while bitmapCount > maxBitmapCues {
                    let query = self.lastQueryTime
                    guard let evictIdx = active.cues.enumerated()
                        .filter({ $0.element.image != nil })
                        .max(by: { abs($0.element.startTime - query) < abs($1.element.startTime - query) })?.offset else { break }
                    active.cues.remove(at: evictIdx)
                    bitmapCount -= 1
                }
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

@frozen
public struct SilkBurstFrame: @unchecked Sendable {
    public let time: Double
    public let image: CGImage

    public init(time: Double, image: CGImage) {
        self.time = time
        self.image = image
    }
}

@MainActor
public final class SilkThumbnailEngine: ObservableObject {
    public static let shared = SilkThumbnailEngine()

    @Published public private(set) var activeThumbnail: NSImage? = nil
    @Published public private(set) var activeThumbnailTime: Double = -1.0
    @Published public private(set) var isLoading: Bool = false

    nonisolated public static func resolveMountedVolumeURL(
        forSMBURL smbURL: URL,
        mountedVolumes: [(mountPoint: URL, remountURL: URL)]? = nil
    ) -> URL? {
        guard smbURL.scheme?.lowercased() == "smb",
              let rawHost = smbURL.host?.lowercased(),
              !rawHost.isEmpty else {
            return nil
        }
        let normalizeHost: (String) -> String = { $0.hasSuffix(".local") ? String($0.dropLast(6)) : $0 }
        let targetHost = normalizeHost(rawHost)
        let smbParts = smbURL.pathComponents.filter { $0 != "/" }
        guard let targetShare = smbParts.first?.lowercased(), !targetShare.isEmpty else { return nil }
        let relativeSubpath = smbParts.dropFirst()
        let volumes = mountedVolumes ?? []
        for entry in volumes {
            guard entry.remountURL.scheme?.lowercased() == "smb",
                  let remountHostRaw = entry.remountURL.host?.lowercased() else { continue }
            let remountHost = normalizeHost(remountHostRaw)
            guard remountHost == targetHost || remountHostRaw == rawHost else { continue }
            let remountParts = entry.remountURL.pathComponents.filter { $0 != "/" }
            guard let remountShare = remountParts.first?.lowercased(), remountShare == targetShare else { continue }
            var resolved = entry.mountPoint
            for component in relativeSubpath { resolved.appendPathComponent(component) }
            return resolved
        }
        return nil
    }

    public private(set) var currentFilePath: String? = nil
    private var activeSessionPaths: [UUID: String] = [:]

    public init() {}
    public func prepare(
        for filePath: String?,
        sessionID: UUID? = nil,
        streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions()
    ) {
        guard let raw = filePath, !raw.isEmpty else {
            if let sessionID {
                reset(forSession: sessionID)
            } else {
                reset()
            }
            return
        }
        if let sessionID {
            activeSessionPaths[sessionID] = raw
        }
        currentFilePath = raw
    }
    public func prewarmIfNeeded(
        for filePath: String?,
        streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions()
    ) {}
    public func setScrubbing(_ active: Bool, videoWidth: Int = 0) {}
    public func requestThumbnail(
        for filePath: String?,
        at time: Double,
        streamOptions: SilkStreamOpenOptions? = nil
    ) {}
    public func clearCurrent() {}
    public func trimMemory() {}
    public func reset() {
        activeSessionPaths.removeAll()
        currentFilePath = nil
    }
    nonisolated public static func shouldResetActivePath(
        activeSessionPaths: inout [UUID: String],
        stoppingSessionID: UUID,
        currentFilePath: String?
    ) -> Bool {
        let stoppedPath = activeSessionPaths.removeValue(forKey: stoppingSessionID)
        if activeSessionPaths.isEmpty {
            return true
        }
        if let active = currentFilePath, activeSessionPaths.values.contains(active) {
            return false
        }
        if let stoppedPath, currentFilePath == stoppedPath {
            return true
        }
        return false
    }
    public func reset(forSession sessionID: UUID) {
        if Self.shouldResetActivePath(
            activeSessionPaths: &activeSessionPaths,
            stoppingSessionID: sessionID,
            currentFilePath: currentFilePath
        ) {
            currentFilePath = nil
        }
    }
    public func captureScreenshot(
        for filePath: String?,
        at time: Double,
        streamOptions: SilkStreamOpenOptions? = nil
    ) async -> NSImage? { nil }
    public func captureScreenshotCGImage(
        for filePath: String?,
        at time: Double,
        streamOptions: SilkStreamOpenOptions? = nil
    ) async -> CGImage? { nil }
    public func captureScreenshotSync(for filePath: String?, at time: Double) -> NSImage? { nil }
    public func captureBurstFramesCGImage(
        for filePath: String?,
        around centerTime: Double,
        windowRadius: Double = 2.5,
        targetCount: Int = 27,
        targetWidth: Int32 = 800,
        maxDuration: Double = 0,
        streamOptions: SilkStreamOpenOptions? = nil
    ) async -> [SilkBurstFrame] { [] }
    public func captureSparseFramesCGImage(
        for filePath: String?,
        timestamps: [Double],
        targetWidth: Int32 = 800,
        streamOptions: SilkStreamOpenOptions? = nil
    ) async -> [SilkBurstFrame] { [] }
    nonisolated public static func extractPosterFallbackWithSimulatedHardwareFailureForTesting(
        filePath: String,
        targetWidth: Int32 = 640
    ) async -> (image: CGImage, timestamp: Double, startedWithHardware: Bool, endedWithHardware: Bool)? { nil }
    nonisolated public static func exerciseInterruptStateLoopForTesting(iterations: Int = 65_000) -> Bool { true }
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

public struct SilkProTrialInfo: Codable, Sendable, Equatable {
    public let scope: String
    public let startedAt: Date
    public let expiresAt: Date
    public let durationSeconds: Int
    public let warnBeforeSeconds: Int
    public let serverTimeAtSync: Date
    public let isFirstActivation: Bool

    public init(
        scope: String,
        startedAt: Date,
        expiresAt: Date,
        durationSeconds: Int,
        warnBeforeSeconds: Int,
        serverTimeAtSync: Date,
        isFirstActivation: Bool
    ) {
        self.scope = scope
        self.startedAt = startedAt
        self.expiresAt = expiresAt
        self.durationSeconds = durationSeconds
        self.warnBeforeSeconds = warnBeforeSeconds
        self.serverTimeAtSync = serverTimeAtSync
        self.isFirstActivation = isFirstActivation
    }
}

public enum SilkProTrialEvent: Sendable, Equatable {
    case none
    case welcomeStarted(durationSeconds: Int)
    case expiringSoon(remainingSeconds: Int)
    case expiredNotice
}

public enum SilkProLicenseStatus: Sendable, Equatable {
    case unlicensed
    case trial(SilkProTrialInfo)
    case activated(SilkProReceipt)
    case invalid(String)

    public var isProActive: Bool {
        switch self {
        case .activated, .trial:
            return true
        case .unlicensed, .invalid:
            return false
        }
    }

    public var isPaidProActive: Bool {
        if case .activated = self { return true }
        return false
    }

    public var isTrialActive: Bool {
        if case .trial = self { return true }
        return false
    }

    public var trialInfo: SilkProTrialInfo? {
        if case let .trial(info) = self { return info }
        return nil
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
    public static let productionSevenDayWarnBeforeSeconds: Int = 2 * 3600
    public static let testThirtyMinWarnBeforeSeconds: Int = 3 * 60

    @Published public private(set) var status: SilkProLicenseStatus = .unlicensed
    @Published public private(set) var isProcessing: Bool = false
    @Published public private(set) var lastErrorMessage: String? = nil
    @Published public private(set) var trialRemainingSeconds: Int = 0
    @Published public private(set) var trialDurationSeconds: Int = 0
    @Published public private(set) var pendingTrialEvent: SilkProTrialEvent = .none
    @Published public var purchaseURLString: String = ""

    public var activationEndpoint: String
    public let hardwareId: String
    private var shownWelcomeScopes: Set<String> = []
    private var shownExpiringSoonScopes: Set<String> = []
    private var seenActiveScopes: Set<String> = []
    private var shownExpiredNoticeScopes: Set<String> = []

    public var isProActive: Bool { status.isProActive }
    public var isPaidProActive: Bool { status.isPaidProActive }
    public var isTrialActive: Bool { status.isTrialActive }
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

    nonisolated public static func shouldPublishTrialRemainingUpdate(
        previous: Int,
        newSeconds: Int
    ) -> Bool {
        guard newSeconds != previous else { return false }
        if newSeconds < 3600 || previous < 3600 {
            return true
        }
        return (newSeconds / 60) != (previous / 60)
    }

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

    public func syncTrialOnLaunchIfNeeded() {}

    public func syncTrialNow() async {}

    public func consumePendingTrialEvent() {
        pendingTrialEvent = .none
    }

    public func applyTrialSyncOutcome(
        serverStatus: String,
        active: Bool,
        isNew: Bool,
        scope: String,
        durationSeconds: Int,
        warnBeforeSeconds: Int? = nil,
        startedAt: TimeInterval? = nil,
        expiresAt: TimeInterval? = nil,
        remainingSeconds: Int,
        serverTime: TimeInterval
    ) {
        guard !isPaidProActive else { return }
        let resolvedDuration = max(durationSeconds, remainingSeconds)
        let resolvedWarn = max(
            0,
            warnBeforeSeconds ?? (resolvedDuration >= 86400
                ? Self.productionSevenDayWarnBeforeSeconds
                : Self.testThirtyMinWarnBeforeSeconds)
        )
        if serverStatus == "active", active, remainingSeconds > 0 {
            let syncDate = Date(timeIntervalSince1970: serverTime)
            let info = SilkProTrialInfo(
                scope: scope,
                startedAt: startedAt.map { Date(timeIntervalSince1970: $0) } ?? syncDate,
                expiresAt: expiresAt.map { Date(timeIntervalSince1970: $0) } ?? syncDate.addingTimeInterval(TimeInterval(remainingSeconds)),
                durationSeconds: resolvedDuration,
                warnBeforeSeconds: resolvedWarn,
                serverTimeAtSync: syncDate,
                isFirstActivation: isNew
            )
            trialDurationSeconds = resolvedDuration
            trialRemainingSeconds = remainingSeconds
            status = .trial(info)
            seenActiveScopes.insert(scope)
            if isNew && !shownWelcomeScopes.contains(scope) {
                shownWelcomeScopes.insert(scope)
                pendingTrialEvent = .welcomeStarted(durationSeconds: resolvedDuration)
            } else if resolvedWarn > 0,
                      remainingSeconds <= resolvedWarn,
                      !shownExpiringSoonScopes.contains(scope),
                      !shownExpiredNoticeScopes.contains(scope) {
                shownExpiringSoonScopes.insert(scope)
                pendingTrialEvent = .expiringSoon(remainingSeconds: remainingSeconds)
            }
        } else {
            trialRemainingSeconds = 0
            status = .unlicensed
            if serverStatus == "expired",
               seenActiveScopes.contains(scope),
               !shownExpiringSoonScopes.contains(scope),
               !shownExpiredNoticeScopes.contains(scope) {
                shownExpiredNoticeScopes.insert(scope)
                pendingTrialEvent = .expiredNotice
            }
        }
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
    case webdav
    case jellyfin
    case emby
}

public enum SilkMediaServerKind: String, Codable, Sendable, CaseIterable {
    case jellyfin
    case emby

    public var displayName: String {
        switch self {
        case .jellyfin: return "Jellyfin"
        case .emby: return "Emby"
        }
    }

    public var sourceKind: SilkLibrarySourceKind {
        switch self {
        case .jellyfin: return .jellyfin
        case .emby: return .emby
        }
    }

    public var defaultPort: Int { 8096 }
}

public struct SilkLibrarySource: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var kind: SilkLibrarySourceKind
    public var displayName: String
    public var path: String
    public var smbHost: String?
    public var smbShare: String?
    public var smbUsername: String?
    public var webdavURL: String?
    public var webdavUsername: String?
    public var webdavAllowInsecureTLS: Bool?
    public var mediaServerURL: String?
    public var mediaServerUserId: String?
    public var mediaServerUsername: String?
    public var mediaServerAllowInsecureTLS: Bool?
    public var mediaServerLibraryIds: [String]?
    public var mediaServerUseLocalIndex: Bool?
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
        webdavURL: String? = nil,
        webdavUsername: String? = nil,
        webdavAllowInsecureTLS: Bool? = nil,
        mediaServerURL: String? = nil,
        mediaServerUserId: String? = nil,
        mediaServerUsername: String? = nil,
        mediaServerAllowInsecureTLS: Bool? = nil,
        mediaServerLibraryIds: [String]? = nil,
        mediaServerUseLocalIndex: Bool? = nil,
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
        self.webdavURL = webdavURL
        self.webdavUsername = webdavUsername
        self.webdavAllowInsecureTLS = webdavAllowInsecureTLS
        self.mediaServerURL = mediaServerURL
        self.mediaServerUserId = mediaServerUserId
        self.mediaServerUsername = mediaServerUsername
        self.mediaServerAllowInsecureTLS = mediaServerAllowInsecureTLS
        self.mediaServerLibraryIds = mediaServerLibraryIds
        self.mediaServerUseLocalIndex = mediaServerUseLocalIndex
        self.bookmarkData = bookmarkData
        self.autoScan = autoScan
        self.includedRelativePaths = includedRelativePaths
        self.excludedRelativePaths = excludedRelativePaths
        self.lastScannedAt = lastScannedAt
        self.itemCount = itemCount
    }
}

public enum SilkWebDAVAuthMode: String, Codable, Sendable, Equatable {
    case none
    case basic
    case digest
}

public struct SilkWebDAVConfig: Codable, Sendable, Equatable {
    public var baseURL: URL
    public var username: String
    public var allowInsecureTLS: Bool

    public init(baseURL: URL, username: String = "", allowInsecureTLS: Bool = false) {
        self.baseURL = baseURL
        self.username = username
        self.allowInsecureTLS = allowInsecureTLS
    }
}

public struct SilkWebDAVEntry: Sendable, Equatable, Identifiable {
    public var id: String { url.absoluteString }
    public let url: URL
    public let path: String
    public let name: String
    public let isDirectory: Bool
    public let contentLength: Int64?
    public let contentType: String?
    public let modifiedAt: Date?
    public let etag: String?

    public init(
        url: URL,
        path: String,
        name: String,
        isDirectory: Bool,
        contentLength: Int64? = nil,
        contentType: String? = nil,
        modifiedAt: Date? = nil,
        etag: String? = nil
    ) {
        self.url = url
        self.path = path
        self.name = name
        self.isDirectory = isDirectory
        self.contentLength = contentLength
        self.contentType = contentType
        self.modifiedAt = modifiedAt
        self.etag = etag
    }
}

public enum SilkWebDAVError: Error, LocalizedError, Sendable, Equatable {
    case invalidURL(String)
    case authenticationRequired
    case unauthorized
    case forbidden
    case notFound
    case httpError(statusCode: Int, message: String)
    case invalidResponse
    case xmlParseFailed(String)
    case networkError(String)
    case timeout
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "Invalid WebDAV URL: \(raw)"
        case .authenticationRequired:
            return "WebDAV server requires authentication."
        case .unauthorized:
            return "WebDAV authentication failed (401)."
        case .forbidden:
            return "Access forbidden by WebDAV server (403)."
        case .notFound:
            return "WebDAV path not found (404)."
        case .httpError(let statusCode, let message):
            let base = message.isEmpty ? "WebDAV HTTP error \(statusCode)." : "WebDAV HTTP error \(statusCode): \(message)"
            if statusCode == 405 {
                return "\(base) (Check if the URL is missing a subpath, e.g. /dav.)"
            }
            return base
        case .invalidResponse:
            return "Invalid response from WebDAV server."
        case .xmlParseFailed(let detail):
            return "Failed to parse WebDAV PROPFIND XML: \(detail)"
        case .networkError(let detail):
            return "WebDAV network error: \(detail)"
        case .timeout:
            return "WebDAV request timed out."
        case .cancelled:
            return "WebDAV request was cancelled."
        }
    }
}

public final class SilkWebDAVClient: @unchecked Sendable {
    public static let shared = SilkWebDAVClient()

    public init(session: URLSession? = nil) {}

    public func cachedAuthMode(for url: URL) -> SilkWebDAVAuthMode? { nil }

    public static func saveCredential(url: String, username: String, password: String) {}
    public static func loadCredential(url: String, username: String) -> String? { nil }
    public static func deleteCredential(url: String, username: String) {}

    public static func normalizeBaseURL(_ raw: String) -> URL? {
        URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func encodePathPreservingValidEscapes(_ rawPath: String) -> String { rawPath }
    public static func resolveHref(_ rawHref: String, relativeTo requestURL: URL) -> URL? {
        URL(string: rawHref, relativeTo: requestURL)?.absoluteURL
    }
    public static func decodedPath(for url: URL) -> String { url.path }
    public static func buildBasicAuthorizationHeader(username: String, password: String) -> String { "" }
    public static func buildDigestAuthorizationHeader(
        challengeHeader: String,
        method: String,
        uriPath: String,
        username: String,
        password: String,
        nc: String = "00000001",
        cnonce: String? = nil
    ) -> String? { nil }
    public static func parsePropfindResponse(data: Data, requestURL: URL) throws -> [SilkWebDAVEntry] { [] }
    public static func authorizationHeader(
        for url: URL,
        method: String = "GET",
        username: String,
        password: String,
        wwwAuthenticateChallenge: String? = nil
    ) -> String? { nil }

    public func testConnection(
        baseURL: URL,
        username: String = "",
        password: String = "",
        allowInsecureTLS: Bool = false
    ) async -> Result<Int, SilkWebDAVError> {
        .failure(.unauthorized)
    }

    public func listDirectory(
        at url: URL,
        username: String = "",
        password: String = "",
        depth: String = "1",
        allowInsecureTLS: Bool = false
    ) async throws -> [SilkWebDAVEntry] {
        []
    }

    public func fetchData(
        at url: URL,
        username: String = "",
        password: String = "",
        allowInsecureTLS: Bool = false,
        maxBytes: Int = 2 * 1024 * 1024
    ) async throws -> Data {
        Data()
    }
}

public struct SilkMediaServerAuthSession: Codable, Sendable, Equatable {
    public let serverKind: SilkMediaServerKind
    public let serverURL: String
    public let serverId: String
    public let userId: String
    public let username: String
    public let accessToken: String

    public init(
        serverKind: SilkMediaServerKind,
        serverURL: String,
        serverId: String,
        userId: String,
        username: String,
        accessToken: String
    ) {
        self.serverKind = serverKind
        self.serverURL = serverURL
        self.serverId = serverId
        self.userId = userId
        self.username = username
        self.accessToken = accessToken
    }
}

public struct SilkMediaServerView: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let collectionType: String?
    public let primaryImageUrl: String?

    public init(id: String, name: String, collectionType: String? = nil, primaryImageUrl: String? = nil) {
        self.id = id
        self.name = name
        self.collectionType = collectionType
        self.primaryImageUrl = primaryImageUrl
    }
}

public struct SilkMediaServerSeason: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let indexNumber: Int?
    public let episodeCount: Int?
    public let posterUrl: String?

    public init(id: String, name: String, indexNumber: Int? = nil, episodeCount: Int? = nil, posterUrl: String? = nil) {
        self.id = id
        self.name = name
        self.indexNumber = indexNumber
        self.episodeCount = episodeCount
        self.posterUrl = posterUrl
    }
}

public struct SilkMediaServerBrowsePage: Sendable, Equatable {
    public let items: [SilkMediaServerItem]
    public let totalRecordCount: Int
    public let startIndex: Int

    public init(items: [SilkMediaServerItem], totalRecordCount: Int, startIndex: Int) {
        self.items = items
        self.totalRecordCount = totalRecordCount
        self.startIndex = startIndex
    }
}

public enum SilkMediaServerPlaybackEvent: String, Sendable {
    case started
    case progress
    case stopped
}

public enum SilkMediaServerSortOption: String, CaseIterable, Identifiable, Sendable {
    case dateCreated = "DateCreated"
    case sortName = "SortName"
    case premiereDate = "PremiereDate"
    case communityRating = "CommunityRating"

    public var id: String { rawValue }
    public var defaultSortOrder: String { self == .sortName ? "Ascending" : "Descending" }
}

public struct SilkMediaServerItem: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let originalTitle: String?
    public let type: String
    public let seriesName: String?
    public let seriesId: String?
    public let seasonNumber: Int?
    public let episodeNumber: Int?
    public let overview: String?
    public let productionYear: Int?
    public let communityRating: Double?
    public let tmdbId: Int?
    public let genres: [String]
    public let countryCodes: [String]
    public let credits: [SilkMediaCreditPerson]
    public let durationSeconds: Double
    public let fileSizeBytes: Int64
    public let container: String?
    public let fileName: String
    public let mediaSourceId: String?
    public let resolutionTag: String
    public let videoCodecTag: String
    public let audioSpecTag: String
    public let isHDR: Bool
    public let isDolbyVision: Bool
    public let posterUrl: String?
    public let backdropUrl: String?
    public let clearLogoUrl: String?
    public let directStreamUrl: String
    public let userDataPositionSeconds: Double
    public let userDataPlayed: Bool
    public let childCount: Int?

    public init(
        id: String,
        name: String,
        originalTitle: String? = nil,
        type: String,
        seriesName: String? = nil,
        seriesId: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        overview: String? = nil,
        productionYear: Int? = nil,
        communityRating: Double? = nil,
        tmdbId: Int? = nil,
        genres: [String] = [],
        countryCodes: [String] = [],
        credits: [SilkMediaCreditPerson] = [],
        durationSeconds: Double = 0,
        fileSizeBytes: Int64 = 0,
        container: String? = nil,
        fileName: String,
        mediaSourceId: String? = nil,
        resolutionTag: String = "",
        videoCodecTag: String = "",
        audioSpecTag: String = "",
        isHDR: Bool = false,
        isDolbyVision: Bool = false,
        posterUrl: String? = nil,
        backdropUrl: String? = nil,
        clearLogoUrl: String? = nil,
        directStreamUrl: String,
        userDataPositionSeconds: Double = 0,
        userDataPlayed: Bool = false,
        childCount: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.originalTitle = originalTitle
        self.type = type
        self.seriesName = seriesName
        self.seriesId = seriesId
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.overview = overview
        self.productionYear = productionYear
        self.communityRating = communityRating
        self.tmdbId = tmdbId
        self.genres = genres
        self.countryCodes = countryCodes
        self.credits = credits
        self.durationSeconds = durationSeconds
        self.fileSizeBytes = fileSizeBytes
        self.container = container
        self.fileName = fileName
        self.mediaSourceId = mediaSourceId
        self.resolutionTag = resolutionTag
        self.videoCodecTag = videoCodecTag
        self.audioSpecTag = audioSpecTag
        self.isHDR = isHDR
        self.isDolbyVision = isDolbyVision
        self.posterUrl = posterUrl
        self.backdropUrl = backdropUrl
        self.clearLogoUrl = clearLogoUrl
        self.directStreamUrl = directStreamUrl
        self.userDataPositionSeconds = userDataPositionSeconds
        self.userDataPlayed = userDataPlayed
        self.childCount = childCount
    }
}

public enum SilkMediaServerError: Error, LocalizedError, Sendable, Equatable {
    case invalidURL(String)
    case unauthorized
    case forbidden
    case clientDisabled(serverURL: String, endpoint: String, serverMessage: String)
    case notFound
    case httpError(statusCode: Int, message: String)
    case decodingFailed(String)
    case networkError(String)
    case timeout
}

public final class SilkMediaServerClient: @unchecked Sendable {
    public static let shared = SilkMediaServerClient()
    public init(session: URLSession? = nil) {}

    public static func saveToken(kind: SilkMediaServerKind, serverURL: String, userId: String, token: String) {}
    public static func loadToken(kind: SilkMediaServerKind, serverURL: String, userId: String) -> String? { nil }
    public static func deleteToken(kind: SilkMediaServerKind, serverURL: String, userId: String) {}
    public static func normalizeServerURL(_ raw: String) -> URL? { URL(string: raw) }
    public static func buildAuthorizationHeader(kind: SilkMediaServerKind, deviceId: String = "mock", token: String? = nil) -> String { "" }
    public static func buildAuthHeaders(kind: SilkMediaServerKind, token: String? = nil, deviceId: String = "mock") -> [String: String] { [:] }
    public static func buildWhitelistRequestInfo(kind: SilkMediaServerKind, serverURL: String, deviceId: String = "mock", endpoint: String, serverMessage: String) -> String { "" }
    public static func buildDirectStreamURL(baseURL: URL, kind: SilkMediaServerKind, itemId: String, isAudio: Bool = false, mediaSourceId: String? = nil, container: String? = nil, token: String? = nil) -> URL? { nil }
    public static func extractItemId(from streamURLString: String) -> String? { nil }
    public static func extractMediaSourceId(from streamURLString: String) -> String? { nil }
    public static func buildImageURL(baseURL: URL, itemId: String, imageType: String, tag: String?, maxWidth: Int = 720) -> String? { nil }
    public static func decodeAuthResponse(data: Data, kind: SilkMediaServerKind, baseURL: URL) throws -> SilkMediaServerAuthSession {
        throw SilkMediaServerError.unauthorized
    }
    public static func decodeViewsResponse(data: Data, baseURL: URL? = nil) throws -> [SilkMediaServerView] { [] }
    public static func decodeSeasonsResponse(data: Data, baseURL: URL) throws -> [SilkMediaServerSeason] { [] }
    public static func decodeSingleItemResponse(data: Data, kind: SilkMediaServerKind, baseURL: URL) throws -> SilkMediaServerItem {
        throw SilkMediaServerError.decodingFailed("mock")
    }
    public static func decodeItemsArrayOrEnvelope(data: Data, kind: SilkMediaServerKind, baseURL: URL) throws -> (items: [SilkMediaServerItem], totalRecordCount: Int) { ([], 0) }
    public static func decodeItemsResponse(data: Data, kind: SilkMediaServerKind, baseURL: URL) throws -> (items: [SilkMediaServerItem], totalRecordCount: Int) { ([], 0) }

    public func authenticate(kind: SilkMediaServerKind, baseURL: URL, username: String, password: String, allowInsecureTLS: Bool = false) async throws -> SilkMediaServerAuthSession {
        throw SilkMediaServerError.unauthorized
    }
    public func fetchLibraryViews(kind: SilkMediaServerKind, baseURL: URL, userId: String, token: String, allowInsecureTLS: Bool = false) async throws -> [SilkMediaServerView] { [] }
    public func fetchLatestItems(kind: SilkMediaServerKind, baseURL: URL, userId: String, token: String, parentId: String, limit: Int = 20, includeItemTypes: String? = nil, allowInsecureTLS: Bool = false) async throws -> [SilkMediaServerItem] { [] }
    public func fetchResumeItems(kind: SilkMediaServerKind, baseURL: URL, userId: String, token: String, parentId: String? = nil, limit: Int = 20, allowInsecureTLS: Bool = false) async throws -> [SilkMediaServerItem] { [] }
    public func fetchGenres(kind: SilkMediaServerKind, baseURL: URL, userId: String, token: String, parentId: String? = nil, allowInsecureTLS: Bool = false) async throws -> [String] { [] }
    public func fetchItemsPage(kind: SilkMediaServerKind, baseURL: URL, userId: String, token: String, parentId: String? = nil, includeItemTypes: String? = "Movie,Series", genre: String? = nil, searchTerm: String? = nil, sortBy: SilkMediaServerSortOption = .dateCreated, sortOrder: String? = nil, startIndex: Int = 0, limit: Int = 60, recursive: Bool = true, allowInsecureTLS: Bool = false) async throws -> SilkMediaServerBrowsePage {
        SilkMediaServerBrowsePage(items: [], totalRecordCount: 0, startIndex: 0)
    }
    public func fetchItemDetail(kind: SilkMediaServerKind, baseURL: URL, userId: String, token: String, itemId: String, allowInsecureTLS: Bool = false) async throws -> SilkMediaServerItem {
        throw SilkMediaServerError.notFound
    }
    public func fetchSeriesSeasons(kind: SilkMediaServerKind, baseURL: URL, userId: String, token: String, seriesId: String, allowInsecureTLS: Bool = false) async throws -> [SilkMediaServerSeason] { [] }
    public func fetchSeriesEpisodes(kind: SilkMediaServerKind, baseURL: URL, userId: String, token: String, seriesId: String, seasonId: String? = nil, allowInsecureTLS: Bool = false) async throws -> [SilkMediaServerItem] { [] }
    public func reportPlaybackState(kind: SilkMediaServerKind, baseURL: URL, token: String, userId: String? = nil, event: SilkMediaServerPlaybackEvent, itemId: String, mediaSourceId: String? = nil, playSessionId: String? = nil, positionSeconds: Double, isPaused: Bool = false, allowInsecureTLS: Bool = false) async {}
    public func updateUserDataPosition(kind: SilkMediaServerKind, baseURL: URL, userId: String, token: String, itemId: String, positionSeconds: Double, played: Bool? = nil, allowInsecureTLS: Bool = false) async {}
    public func fetchLibraryItems(kind: SilkMediaServerKind, baseURL: URL, userId: String, token: String, parentId: String? = nil, startIndex: Int = 0, limit: Int = 200, allowInsecureTLS: Bool = false) async throws -> (items: [SilkMediaServerItem], totalRecordCount: Int) { ([], 0) }
    public func fetchAllLibraryItems(kind: SilkMediaServerKind, baseURL: URL, userId: String, token: String, libraryIds: [String]? = nil, pageSize: Int = 250, allowInsecureTLS: Bool = false, onProgress: (@Sendable (_ discovered: Int, _ totalKnown: Int) -> Void)? = nil) async throws -> [SilkMediaServerItem] { [] }
}

@MainActor
public final class SilkMediaServerDirectStore: ObservableObject {
    public static let shared = SilkMediaServerDirectStore()
    public init() {}
    public func invalidate(sourceId: String?) {}
    public func prepareSource(_ source: SilkLibrarySource, forceRefresh: Bool = false) {}
    public func refreshResumeItems(for source: SilkLibrarySource) {}
    public func recordLocalProgress(path: String, position: Double, duration: Double, state: SilkWatchState) {}
    public static func makeRecord(
        from item: SilkMediaServerItem,
        sourceId: String,
        fallbackSeries: SilkMediaServerItem? = nil
    ) -> SilkMediaLibraryRecord {
        SilkMediaLibraryRecord(
            sourceId: sourceId,
            path: item.directStreamUrl,
            fileName: item.fileName,
            title: item.name,
            kind: item.type.lowercased() == "movie" ? .movie : .seriesEpisode
        )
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

public struct SilkMediaCreditPerson: Identifiable, Codable, Sendable, Equatable, Hashable {
    public enum RoleKind: String, Codable, Sendable, Equatable, Hashable {
        case director
        case cast
    }

    public var id: String { "\(roleKind.rawValue):\(tmdbPersonId ?? 0):\(name):\(character ?? "")" }
    public let tmdbPersonId: Int?
    public let name: String
    public let character: String?
    public let roleKind: RoleKind
    public let profileUrl: String?
    public var profilePath: String?

    public init(
        tmdbPersonId: Int? = nil,
        name: String,
        character: String? = nil,
        roleKind: RoleKind = .cast,
        profileUrl: String? = nil,
        profilePath: String? = nil
    ) {
        self.tmdbPersonId = tmdbPersonId
        self.name = name
        self.character = character
        self.roleKind = roleKind
        self.profileUrl = profileUrl
        self.profilePath = profilePath
    }

    public var hasValidLocalProfile: Bool {
        guard let local = profilePath, !local.isEmpty else { return false }
        if local.contains("/Caches/SilkPlayer/Cast/") {
            return FileManager.default.fileExists(atPath: local)
        }
        return true
    }

    public var effectiveProfileSource: String? {
        if let local = profilePath, !local.isEmpty {
            if !local.contains("/Caches/SilkPlayer/Cast/") || FileManager.default.fileExists(atPath: local) {
                return local
            }
        }
        if let remote = profileUrl, !remote.isEmpty {
            return remote
        }
        return nil
    }
}

public enum SilkMediaRegionFilter: String, Codable, Sendable, CaseIterable, Identifiable {
    case all
    case mainlandChina
    case hongKong
    case taiwan
    case japanKorea
    case europeAmerica
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Regions"
        case .mainlandChina: return "Mainland China"
        case .hongKong: return "Hong Kong"
        case .taiwan: return "Taiwan"
        case .japanKorea: return "Japan & Korea"
        case .europeAmerica: return "Europe & Americas"
        case .other: return "Other"
        }
    }

    private static let europeAmericaCodes: Set<String> = [
        "US", "CA", "GB", "UK", "FR", "DE", "IT", "ES", "AU", "NZ",
        "IE", "NL", "BE", "CH", "AT", "SE", "NO", "DK", "FI", "PT",
        "PL", "CZ", "HU", "GR", "RU", "UA", "MX", "BR", "AR", "SU"
    ]

    private static let namedBucketCodes: Set<String> = {
        var s: Set<String> = ["CN", "HK", "TW", "JP", "KR"]
        s.formUnion(europeAmericaCodes)
        return s
    }()

    public static func normalizeCountryCodes(_ rawValues: [String]) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for raw in rawValues {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let upper = trimmed.uppercased()
            let normalized = (upper == "UK") ? "GB" : upper
            if seen.insert(normalized).inserted {
                result.append(normalized)
            }
        }
        return result
    }

    public func matches(countryCodes: [String]) -> Bool {
        if self == .all { return true }
        let codes = Set(Self.normalizeCountryCodes(countryCodes))
        switch self {
        case .all: return true
        case .mainlandChina: return codes.contains("CN")
        case .hongKong: return codes.contains("HK")
        case .taiwan: return codes.contains("TW")
        case .japanKorea: return codes.contains("JP") || codes.contains("KR")
        case .europeAmerica: return !codes.isDisjoint(with: Self.europeAmericaCodes)
        case .other: return codes.isEmpty || codes.contains { !Self.namedBucketCodes.contains($0) }
        }
    }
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
    public var hdrFormatTag: String
    public var genres: [String]
    public var userTags: [String]
    public var overview: String?
    public var releaseYear: Int?
    public var rating: Double?
    public var tmdbId: Int?
    public var posterUrl: String?
    public var backdropPath: String?
    public var backdropUrl: String?
    public var clearLogoPath: String?
    public var clearLogoUrl: String?
    public var credits: [SilkMediaCreditPerson]
    public var countryCodes: [String]
    public var autoScrapeAttemptedAt: Double
    public var hasStoredOverview: Bool
    public var hasStoredCredits: Bool
    public var isDetailLoaded: Bool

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
        hdrFormatTag: String = "",
        genres: [String] = [],
        userTags: [String] = [],
        overview: String? = nil,
        releaseYear: Int? = nil,
        rating: Double? = nil,
        tmdbId: Int? = nil,
        posterUrl: String? = nil,
        backdropPath: String? = nil,
        backdropUrl: String? = nil,
        clearLogoPath: String? = nil,
        clearLogoUrl: String? = nil,
        credits: [SilkMediaCreditPerson] = [],
        countryCodes: [String] = [],
        autoScrapeAttemptedAt: Double = 0,
        hasStoredOverview: Bool? = nil,
        hasStoredCredits: Bool? = nil,
        isDetailLoaded: Bool = true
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
        self.hdrFormatTag = hdrFormatTag
        self.genres = genres
        self.userTags = userTags
        self.overview = overview
        self.releaseYear = releaseYear
        self.rating = rating
        self.tmdbId = tmdbId
        self.posterUrl = posterUrl
        self.backdropPath = backdropPath
        self.backdropUrl = backdropUrl
        self.clearLogoPath = clearLogoPath
        self.clearLogoUrl = clearLogoUrl
        self.credits = credits
        self.countryCodes = countryCodes
        self.autoScrapeAttemptedAt = autoScrapeAttemptedAt
        self.hasStoredOverview = hasStoredOverview ?? (overview?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        self.hasStoredCredits = hasStoredCredits ?? !credits.isEmpty
        self.isDetailLoaded = isDetailLoaded
    }

    public var progressFraction: Double {
        guard durationSeconds > 1 else { return 0 }
        return min(1.0, max(0.0, positionSeconds / durationSeconds))
    }

    public var hasValidLocalPoster: Bool {
        guard let local = posterPath, !local.isEmpty else { return false }
        if local.contains("/Caches/SilkPlayer/Posters/") {
            return FileManager.default.fileExists(atPath: local)
        }
        return true
    }

    public var effectivePosterSource: String? {
        if let local = posterPath, !local.isEmpty {
            if !local.contains("/Caches/SilkPlayer/Posters/") || FileManager.default.fileExists(atPath: local) {
                return local
            }
        }
        if let remote = posterUrl, !remote.isEmpty {
            return remote
        }
        return nil
    }

    public var hasValidLocalBackdrop: Bool {
        guard let local = backdropPath, !local.isEmpty else { return false }
        if local.contains("/Caches/SilkPlayer/Backdrops/") {
            return FileManager.default.fileExists(atPath: local)
        }
        return true
    }

    public var effectiveBackdropSource: String? {
        if let local = backdropPath, !local.isEmpty {
            if !local.contains("/Caches/SilkPlayer/Backdrops/") || FileManager.default.fileExists(atPath: local) {
                return local
            }
        }
        if let remote = backdropUrl, !remote.isEmpty {
            return remote
        }
        return nil
    }

    public var hasValidLocalClearLogo: Bool {
        guard let local = clearLogoPath, !local.isEmpty else { return false }
        if local.contains("/Caches/SilkPlayer/ClearLogos/") {
            return FileManager.default.fileExists(atPath: local)
        }
        return true
    }

    public var effectiveClearLogoSource: String? {
        if let local = clearLogoPath, !local.isEmpty {
            if !local.contains("/Caches/SilkPlayer/ClearLogos/") || FileManager.default.fileExists(atPath: local) {
                return local
            }
        }
        if let remote = clearLogoUrl, !remote.isEmpty {
            return remote
        }
        return nil
    }

    public var directorNames: [String] {
        var seen = Set<String>()
        var names: [String] = []
        for person in credits where person.roleKind == .director {
            let trimmed = person.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed.lowercased()).inserted else { continue }
            names.append(trimmed)
        }
        return names
    }

    public var castMembers: [SilkMediaCreditPerson] {
        credits.filter { $0.roleKind == .cast }
    }

    public var orderedCreditsForDisplay: [SilkMediaCreditPerson] {
        let sorted = credits.filter { $0.roleKind == .director } + credits.filter { $0.roleKind == .cast }
        var seen = Set<String>()
        return sorted.filter { seen.insert($0.id).inserted }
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
    @Published public private(set) var liveSources: [SilkLiveSource] = []
    @Published public private(set) var liveChannels: [SilkLiveChannel] = []
    @Published public private(set) var isSyncingLiveSources: Bool = false
    @Published public private(set) var lastLiveError: String? = nil
    @Published public private(set) var isScanning: Bool = false
    @Published public private(set) var scanningSourceName: String? = nil
    @Published public private(set) var scanningDiscoveredCount: Int = 0
    @Published public private(set) var lastScanError: String? = nil
    @Published public private(set) var lastScanErrorSourceId: String? = nil

    public func clearLastScanError() {
        lastScanError = nil
        lastScanErrorSourceId = nil
    }
    @Published public private(set) var posterFallbackRefreshToken: UInt64 = 0
    @Published public var activeDetailPath: String? = nil
    public var minimumVideoFileSizeMBOverride: Int? = nil

    internal func bumpPosterFallbackRefreshToken() {
        posterFallbackRefreshToken &+= 1
    }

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

    public var webDAVSessionOverride: URLSession? = nil
    public var mediaServerSessionOverride: URLSession? = nil
    public init(databaseURL: URL? = nil, usePersistentBookmarkStorage: Bool = true) {}
    public func isMediaServerSource(id sourceId: String) -> Bool { false }
    public func loadFromDatabase() async {}
    @discardableResult
    public func addLocalSource(url: URL, displayName: String? = nil, autoScan: Bool = true, includedRelativePaths: [String] = [], excludedRelativePaths: [String] = [], scanImmediately: Bool = true) async -> SilkLibrarySource? { nil }
    public func addSMBSource(host: String, share: String, shareProtocol: SilkNetworkShareProtocol = .smb, username: String = "", password: String = "", isGuest: Bool = false, displayName: String? = nil, autoScan: Bool = true, includedRelativePaths: [String] = [], excludedRelativePaths: [String] = [], scanImmediately: Bool = true) async -> Result<SilkLibrarySource, Error> {
        .failure(NSError(domain: "SilkCoreKitMock", code: 0))
    }
    public func addWebDAVSource(url rawURL: String, username: String = "", password: String = "", allowInsecureTLS: Bool = false, displayName: String? = nil, autoScan: Bool = true, includedRelativePaths: [String] = [], excludedRelativePaths: [String] = [], scanImmediately: Bool = true) async -> Result<SilkLibrarySource, Error> {
        .failure(NSError(domain: "SilkCoreKitMock", code: 0))
    }
    public func addMediaServerSource(kind: SilkMediaServerKind, url rawURL: String, username: String, password: String = "", allowInsecureTLS: Bool = false, selectedLibraryIds: [String]? = nil, displayName: String? = nil, autoScan: Bool = true, useLocalIndex: Bool = false, scanImmediately: Bool = true) async -> Result<SilkLibrarySource, Error> {
        .failure(NSError(domain: "SilkCoreKitMock", code: 0))
    }
    public func updateMediaServerBrowseMode(id: String, useLocalIndex: Bool) async {}
    public func updateSourceFolderFilters(id: String, includedRelativePaths: [String], excludedRelativePaths: [String], rescan: Bool = true) async {}
    public func removeSource(id: String) async { sources.removeAll { $0.id == id } }
    public func updateSourceAutoScan(id: String, enabled: Bool) async {}
    public var isBackgroundScanSuppressed: Bool { false }
    public func setBackgroundScanSuppressed(_ suppressed: Bool, key: String = "default") {}
    public func enqueueBackgroundRescan(sourceIds: [String]) {
        for sid in sourceIds {
            SilkVideoPosterFallbackService.shared.resetCooldowns(forSourceId: sid)
        }
        bumpPosterFallbackRefreshToken()
    }
    public func rescanAll() async {
        SilkVideoPosterFallbackService.shared.resetCooldowns(forSourceId: nil)
        bumpPosterFallbackRefreshToken()
    }
    public func rescanAutoSourcesOnLaunch() async {}
    public func rescanSource(id: String) async {
        SilkVideoPosterFallbackService.shared.resetCooldowns(forSourceId: id)
        bumpPosterFallbackRefreshToken()
    }
    public func reloadItems() async {}

    public func loadDetailFields(
        for record: SilkMediaLibraryRecord,
        seriesFallback: Bool = false
    ) async -> (overview: String?, credits: [SilkMediaCreditPerson]) {
        return (record.overview, record.credits)
    }
    public func search(query: String) async -> [SilkMediaLibraryRecord] { items }
    public func recordPlaybackProgress(path: String, position: Double, duration: Double) async {}
    public func resolveMediaServerSource(for urlString: String) -> SilkLibrarySource? { nil }
    public func reportMediaServerPlaybackEvent(path: String, event: SilkMediaServerPlaybackEvent, positionSeconds: Double, isPaused: Bool = false) {}
    public func setWatchState(path: String, state: SilkWatchState) async {}
    public func clearAllWatchMemory() async {}
    public func trimInMemoryCaches() async {}
    public func clearPosterCache() async {
        SilkVideoPosterFallbackService.shared.clearCache()
        bumpPosterFallbackRefreshToken()
    }
    public func reclaimMemory(clearPosterCache: Bool = true) async {}
    public func reclaimMemoryForSourceSwitch(to sourceId: String) async {}
    nonisolated public static func isEmptyOrNavigationDVDVOB(
        fileName: String,
        fileSizeBytes: Int64,
        durationSeconds: Double? = nil,
        isKnownFileSize: Bool = true
    ) -> Bool {
        let ext = (fileName as NSString).pathExtension.lowercased()
        guard ext == "vob" else { return false }
        if isKnownFileSize && fileSizeBytes < 512 * 1024 {
            return true
        }
        if let durationSeconds, durationSeconds > 0, durationSeconds < 0.5 {
            return true
        }
        return false
    }
    public func renameMediaItem(path: String, newTitle: String) async {}
    public func renameSeriesGroup(sourceId: String?, oldSeriesName: String, tmdbId: Int? = nil, newSeriesName: String) async {}
    public func removeMediaItemFromLibrary(path: String) async {}
    public func removeSeriesFromLibrary(seriesName: String, tmdbId: Int? = nil, sourceId: String?) async {}
    public func deleteMediaItemFile(path: String) async -> Result<Void, Error> { .success(()) }
    public func deleteSeriesFiles(paths: [String]) async -> Result<Int, Error> { .success(0) }
    public func resolvePlayableURL(for path: String) async -> URL? { URL(fileURLWithPath: path) }
    public func resolveCachedStreamOptions(for urlString: String) -> SilkStreamOpenOptions { SilkStreamOpenOptions() }
    public func resolveHTTPArtworkOptions(for urlString: String) -> SilkStreamOpenOptions { SilkStreamOpenOptions() }
    public func resolveStreamOptions(for pathOrURL: String) async -> SilkStreamOpenOptions { SilkStreamOpenOptions() }
    nonisolated public static func selectAutoScrapeCandidates(
        items: [SilkMediaLibraryRecord],
        sources: [SilkLibrarySource],
        newlyAddedPaths: Set<String>
    ) -> [SilkMediaLibraryRecord] {
        let mediaServerIds = Set(sources.filter { $0.kind == .jellyfin || $0.kind == .emby }.map(\.id))
        return items.filter { record in
            guard !mediaServerIds.contains(record.sourceId),
                  record.kind != .audio else {
                return false
            }
            let isNewlyAdded = newlyAddedPaths.contains(record.path)
            let neverAutoScraped = record.autoScrapeAttemptedAt <= 0
            guard isNewlyAdded || neverAutoScraped else {
                return false
            }
            return (record.credits.isEmpty && (record.tmdbId != nil || record.posterUrl == nil || record.posterUrl?.isEmpty == true)) ||
                (!record.hasValidLocalPoster &&
                 (record.posterUrl == nil || record.posterUrl?.isEmpty == true) &&
                 record.tmdbId == nil)
        }
    }

    public func markAutoScrapeAttempted(
        path rawPath: String,
        attemptedAt: Double = Date().timeIntervalSince1970
    ) async {}

    public func updateRecordMetadata(
        path rawPath: String,
        genres: [String],
        overview: String?,
        releaseYear: Int?,
        rating: Double?,
        tmdbId: Int?,
        posterUrl: String?,
        localPosterPath: String? = nil,
        backdropUrl: String? = nil,
        localBackdropPath: String? = nil,
        canonicalSeriesName: String? = nil,
        clearLogoUrl: String? = nil,
        localClearLogoPath: String? = nil,
        credits: [SilkMediaCreditPerson]? = nil,
        countryCodes: [String] = [],
        replaceExisting: Bool = false,
        autoScrapeAttemptedAt: Double? = nil
    ) async {}
    nonisolated public static func needsSpecEnrichment(for record: SilkMediaLibraryRecord, force: Bool = false) -> Bool {
        guard record.kind != .audio else { return false }
        return force
            || (record.resolutionTag.isEmpty && record.videoCodecTag.isEmpty && record.audioSpecTag.isEmpty)
            || ((record.isHDR || record.isDolbyVision) && record.hdrFormatTag.isEmpty)
    }

    public func enrichMediaSpecsIfNeeded(for record: SilkMediaLibraryRecord, force: Bool = false) async -> SilkMediaLibraryRecord { record }

    public func updateProbedMediaSpecs(
        path rawPath: String,
        resolutionTag: String,
        videoCodecTag: String,
        audioSpecTag: String,
        isHDR: Bool,
        isDolbyVision: Bool,
        hdrFormatTag: String,
        durationSeconds: Double
    ) async {}

    @discardableResult
    public func addRemoteLiveSource(
        name: String,
        subscriptionURL: String,
        defaultUserAgent: String? = nil,
        defaultReferer: String? = nil,
        refreshPolicy: SilkLiveRefreshPolicy = .every24Hours
    ) async throws -> SilkLiveSource {
        SilkLiveSource(name: name, kind: .remoteM3U, urlOrPath: subscriptionURL)
    }

    @discardableResult
    public func importLocalLiveFile(
        name: String? = nil,
        fileURL: URL,
        defaultUserAgent: String? = nil,
        defaultReferer: String? = nil
    ) async throws -> SilkLiveSource {
        SilkLiveSource(name: name ?? fileURL.lastPathComponent, kind: .localFile, urlOrPath: fileURL.path)
    }

    @discardableResult
    public func importLivePlaylistText(
        sourceName: String,
        urlOrPath: String = "manual://imported",
        kind: SilkLiveSourceKind = .localFile,
        content: String,
        defaultUserAgent: String? = nil,
        defaultReferer: String? = nil
    ) async throws -> SilkLiveSource {
        SilkLiveSource(name: sourceName, kind: kind, urlOrPath: urlOrPath)
    }

    @discardableResult
    public func addManualLiveChannel(
        name: String,
        streamURL: String,
        groupName: String? = nil,
        userAgent: String? = nil,
        referer: String? = nil
    ) async throws -> SilkLiveChannel {
        SilkLiveChannel(sourceId: "live-manual-source", canonicalKey: name.lowercased(), name: name, groupName: groupName ?? "未分组")
    }

    @discardableResult
    public func syncLiveSource(id sourceId: String) async throws -> SilkLiveSource {
        SilkLiveSource(id: sourceId, name: "Mock", kind: .remoteM3U, urlOrPath: "")
    }

    public func syncAllLiveSources() async {}
    public func updateLiveSource(_ source: SilkLiveSource) async throws {}
    public func deleteLiveSource(id sourceId: String) async throws { liveSources.removeAll { $0.id == sourceId } }
    public func searchLiveChannels(query: String, includeHidden: Bool = false) async -> [SilkLiveChannel] { [] }
    public func toggleLiveChannelFavorite(channelId: String) async {}
    public func setLiveChannelHidden(channelId: String, isHidden: Bool) async {}
    public func resetAllHiddenLiveChannels() async {}
    public func setLiveChannelCustomLogo(channelId: String, logoPath: String?) async {}
    public func setLiveChannelGroup(channelId: String, groupName: String) async {
        if let idx = liveChannels.firstIndex(where: { $0.id == channelId }) {
            liveChannels[idx].groupName = groupName
        }
    }
    public func setLiveChannelSortWeight(channelId: String, sortWeight: Int) async {
        if let idx = liveChannels.firstIndex(where: { $0.id == channelId }) {
            liveChannels[idx].sortWeight = sortWeight
        }
    }
    public func moveLiveChannelInGroup(channelId: String, toTop: Bool) async {}
    public func recordLiveStreamAttemptResult(
        channelId: String,
        streamId: String,
        health: SilkLiveStreamHealth,
        latencyMs: Int? = nil,
        resolutionWidth: Int? = nil,
        resolutionHeight: Int? = nil,
        videoCodec: String? = nil,
        markAsWatched: Bool = true
    ) async {}
    public var isCheckingLiveChannels: Bool = false
    public var checkingLiveGroupName: String? = nil
    public var liveChannelCheckProgress: SilkLiveChannelCheckProgress? = nil
    public var liveChannelCheckRateLimitMessage: String? = nil
    public func startLiveChannelCheck(
        _ targets: [SilkLiveChannel],
        options: SilkLiveChannelCheckOptions = SilkLiveChannelCheckOptions(),
        groupName: String? = nil
    ) {}
    public func startLiveGroupCheck(
        groupName: String,
        sourceId: String? = nil,
        concurrency: Int = 5,
        timeoutSeconds: TimeInterval = 3.5
    ) {}
    @discardableResult
    public func hideFailedLiveChannels(in channels: [SilkLiveChannel]? = nil) async -> Int { 0 }
    public func publishLiveCloudSyncState() async {}
    public func applyRemoteLiveSyncPayload(_ payload: SilkLiveCloudSyncPayload, syncNewSources: Bool = true) async {}
    public func cancelLiveChannelCheck() {}
    public func clearLiveChannelCheckRateLimitAlert() {}
    @discardableResult
    public func checkLiveChannels(
        _ channels: [SilkLiveChannel],
        options: SilkLiveChannelCheckOptions = SilkLiveChannelCheckOptions(),
        onProgress: (@MainActor (SilkLiveChannelCheckProgress) -> Void)? = nil
    ) async -> SilkLiveChannelCheckProgress {
        let done = SilkLiveChannelCheckProgress(
            completed: 0,
            total: channels.count,
            currentChannelName: "",
            okCount: 0,
            failedCount: 0,
            rateLimitedMessage: nil,
            isFinished: true
        )
        onProgress?(done)
        return done
    }
    public func syncDueLiveSourcesOnLaunch() async {}
}

public struct SilkLiveChannelCheckOptions: Sendable, Equatable {
    public var fastMode: Bool
    public var maxConcurrency: Int
    public var interChannelDelaySeconds: TimeInterval
    public var interRouteDelaySeconds: TimeInterval
    public var requestTimeoutSeconds: TimeInterval

    public init(
        fastMode: Bool = false,
        maxConcurrency: Int = 1,
        interChannelDelaySeconds: TimeInterval = 1.5,
        interRouteDelaySeconds: TimeInterval = 1.0,
        requestTimeoutSeconds: TimeInterval = 5.0
    ) {
        self.fastMode = fastMode
        self.maxConcurrency = min(6, max(1, maxConcurrency))
        self.interChannelDelaySeconds = interChannelDelaySeconds
        self.interRouteDelaySeconds = interRouteDelaySeconds
        self.requestTimeoutSeconds = requestTimeoutSeconds
    }

    public static func liveGroupProbe(
        concurrency: Int = 5,
        timeoutSeconds: TimeInterval = 3.5
    ) -> SilkLiveChannelCheckOptions {
        SilkLiveChannelCheckOptions(
            fastMode: true,
            maxConcurrency: min(6, max(4, concurrency)),
            interChannelDelaySeconds: 0.0,
            interRouteDelaySeconds: 0.25,
            requestTimeoutSeconds: max(2.0, timeoutSeconds)
        )
    }
}

public struct SilkLiveChannelCheckProgress: Sendable, Equatable {
    public let completed: Int
    public let total: Int
    public let currentChannelName: String
    public let okCount: Int
    public let failedCount: Int
    public let rateLimitedMessage: String?
    public let isFinished: Bool

    public init(
        completed: Int,
        total: Int,
        currentChannelName: String,
        okCount: Int,
        failedCount: Int,
        rateLimitedMessage: String?,
        isFinished: Bool
    ) {
        self.completed = completed
        self.total = total
        self.currentChannelName = currentChannelName
        self.okCount = okCount
        self.failedCount = failedCount
        self.rateLimitedMessage = rateLimitedMessage
        self.isFinished = isFinished
    }
}

public enum SilkLiveSourceKind: String, Codable, Sendable, CaseIterable {
    case remoteM3U
    case localFile
    case manual
}

public enum SilkLiveRefreshPolicy: String, Codable, Sendable, CaseIterable {
    case manual
    case onLaunch
    case every24Hours
}

public enum SilkLiveStreamHealth: String, Codable, Sendable, CaseIterable {
    case unknown
    case ok
    case timeout
    case failed
}

public struct SilkLiveSource: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var name: String
    public var kind: SilkLiveSourceKind
    public var urlOrPath: String
    public var bookmarkData: Data?
    public var defaultUserAgent: String?
    public var defaultReferer: String?
    public var refreshPolicy: SilkLiveRefreshPolicy
    public var lastSyncedAt: Date?
    public var epgUrl: String?
    public var channelCount: Int
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        name: String,
        kind: SilkLiveSourceKind,
        urlOrPath: String,
        bookmarkData: Data? = nil,
        defaultUserAgent: String? = nil,
        defaultReferer: String? = nil,
        refreshPolicy: SilkLiveRefreshPolicy = .manual,
        lastSyncedAt: Date? = nil,
        epgUrl: String? = nil,
        channelCount: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.urlOrPath = urlOrPath
        self.bookmarkData = bookmarkData
        self.defaultUserAgent = defaultUserAgent
        self.defaultReferer = defaultReferer
        self.refreshPolicy = refreshPolicy
        self.lastSyncedAt = lastSyncedAt
        self.epgUrl = epgUrl
        self.channelCount = channelCount
        self.createdAt = createdAt
    }
}

public struct SilkLiveStreamRoute: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let channelId: String
    public let sourceId: String
    public var url: String
    public var label: String
    public var userAgent: String?
    public var referer: String?
    public var customHeaders: [String: String]
    public var lastLatencyMs: Int?
    public var resolutionWidth: Int?
    public var resolutionHeight: Int?
    public var videoCodec: String?
    public var health: SilkLiveStreamHealth
    public var priority: Int
    public var lastSucceededAt: Date?

    public init(
        id: String? = nil,
        channelId: String,
        sourceId: String,
        url: String,
        label: String,
        userAgent: String? = nil,
        referer: String? = nil,
        customHeaders: [String: String] = [:],
        lastLatencyMs: Int? = nil,
        resolutionWidth: Int? = nil,
        resolutionHeight: Int? = nil,
        videoCodec: String? = nil,
        health: SilkLiveStreamHealth = .unknown,
        priority: Int = 0,
        lastSucceededAt: Date? = nil
    ) {
        self.id = id ?? UUID().uuidString
        self.channelId = channelId
        self.sourceId = sourceId
        self.url = url
        self.label = label
        self.userAgent = userAgent
        self.referer = referer
        self.customHeaders = customHeaders
        self.lastLatencyMs = lastLatencyMs
        self.resolutionWidth = resolutionWidth
        self.resolutionHeight = resolutionHeight
        self.videoCodec = videoCodec
        self.health = health
        self.priority = priority
        self.lastSucceededAt = lastSucceededAt
    }

    public func makeOpenOptions(
        defaultUserAgent: String? = nil,
        defaultReferer: String? = nil
    ) -> SilkStreamOpenOptions {
        SilkStreamOpenOptions(
            userAgent: userAgent ?? defaultUserAgent,
            referer: referer ?? defaultReferer,
            customHeaders: customHeaders,
            isLiveHint: true
        )
    }

    public var localizedLabel: String {
        SilkLivePlaylistParser.localizedRouteLabel(from: label)
    }
}

public struct SilkLiveChannel: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let sourceId: String
    public var canonicalKey: String
    public var name: String
    public var groupName: String
    public var tvgId: String?
    public var tvgName: String?
    public var tvgLogoUrl: String?
    public var customLogoPath: String?
    public var isFavorite: Bool
    public var favoriteUpdatedAt: Date?
    public var isHidden: Bool
    public var sortWeight: Int
    public var lastWatchedAt: Date?
    public var lastSucceededStreamId: String?
    public var pinyinTokens: String
    public var streams: [SilkLiveStreamRoute]

    public var localizedGroupName: String {
        SilkLivePlaylistParser.localizedGroupName(groupName)
    }

    public init(
        id: String? = nil,
        sourceId: String,
        canonicalKey: String,
        name: String,
        groupName: String,
        tvgId: String? = nil,
        tvgName: String? = nil,
        tvgLogoUrl: String? = nil,
        customLogoPath: String? = nil,
        isFavorite: Bool = false,
        favoriteUpdatedAt: Date? = nil,
        isHidden: Bool = false,
        sortWeight: Int = 0,
        lastWatchedAt: Date? = nil,
        lastSucceededStreamId: String? = nil,
        pinyinTokens: String = "",
        streams: [SilkLiveStreamRoute] = []
    ) {
        self.id = id ?? "\(sourceId)::\(canonicalKey)"
        self.sourceId = sourceId
        self.canonicalKey = canonicalKey
        self.name = name
        self.groupName = groupName
        self.tvgId = tvgId
        self.tvgName = tvgName
        self.tvgLogoUrl = tvgLogoUrl
        self.customLogoPath = customLogoPath
        self.isFavorite = isFavorite
        self.favoriteUpdatedAt = favoriteUpdatedAt
        self.isHidden = isHidden
        self.sortWeight = sortWeight
        self.lastWatchedAt = lastWatchedAt
        self.lastSucceededStreamId = lastSucceededStreamId
        self.pinyinTokens = pinyinTokens
        self.streams = streams
    }

    public func orderedStreamsForPlayback(
        preferredStreamId: String? = nil,
        deprioritizedStreamId: String? = nil
    ) -> [SilkLiveStreamRoute] {
        streams
    }
}

public struct SilkLiveParsedStream: Sendable, Equatable {
    public let url: String
    public let label: String
    public let userAgent: String?
    public let referer: String?
    public let customHeaders: [String: String]
    public let catchupMode: String?
    public let catchupSource: String?
}

public struct SilkLiveParsedChannel: Sendable, Equatable {
    public let canonicalKey: String
    public let displayName: String
    public let groupName: String
    public let tvgId: String?
    public let tvgName: String?
    public let tvgLogoUrl: String?
    public let streams: [SilkLiveParsedStream]
}

public struct SilkLiveParsedPlaylist: Sendable, Equatable {
    public let epgUrl: String?
    public let channels: [SilkLiveParsedChannel]
    public let rawEntryCount: Int
}

public enum SilkLivePlaylistParser {
    public static let defaultGroupName = "未分组"
    public static let canonicalGroupPriorityOrder: [String] = [
        "4K 超清", "央视频道", "卫视频道", "地方频道", "港澳台",
        "体育", "影视", "新闻", "少儿", "纪录片", "音乐", "国际频道"
    ]
    public static func parse(data: Data) -> SilkLiveParsedPlaylist {
        SilkLiveParsedPlaylist(epgUrl: nil, channels: [], rawEntryCount: 0)
    }
    public static func parse(text rawText: String) -> SilkLiveParsedPlaylist {
        SilkLiveParsedPlaylist(epgUrl: nil, channels: [], rawEntryCount: 0)
    }
    public static func cleanChannelName(_ rawName: String) -> (displayName: String, qualityTag: String?) {
        (rawName, nil)
    }
    public static func canonicalChannelKey(from rawName: String) -> String {
        rawName.lowercased()
    }
    public static func canonicalGroupName(_ rawGroup: String?) -> String {
        rawGroup ?? defaultGroupName
    }
    public static func localizedGroupName(_ rawGroup: String) -> String {
        let lang = UserDefaults.standard.string(forKey: "appLanguage") ?? "en"
        if lang == "zh-Hans" { return rawGroup }
        switch rawGroup {
        case "未分组": return lang == "zh-Hant" ? "未分類" : "Uncategorized"
        case "央视频道": return lang == "zh-Hant" ? "央視頻道" : "CCTV"
        case "体育": return lang == "zh-Hant" ? "體育" : "Sports"
        default: return rawGroup
        }
    }
    public static func localizedRouteLabel(from storedLabel: String) -> String {
        let parts = storedLabel.components(separatedBy: " · ")
        guard let head = parts.first else { return storedLabel }
        for prefix in ["线路 ", "路線 ", "Route ", "Ruta "] where head.hasPrefix(prefix) {
            let numStr = String(head.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if let num = Int(numStr) {
                let lang = UserDefaults.standard.string(forKey: "appLanguage") ?? "en"
                let base = switch lang {
                case "zh-Hans": "线路 \(num)"
                case "zh-Hant": "路線 \(num)"
                case "es": "Ruta \(num)"
                default: "Route \(num)"
                }
                if parts.count > 1 {
                    return "\(base) · \(parts.dropFirst().joined(separator: " · "))"
                }
                return base
            }
        }
        return storedLabel
    }
    public static func isSupportedStreamURL(_ candidate: String) -> Bool {
        false
    }
}

public enum SilkLiveOpenAttemptOutcome: Sendable, Equatable {
    case succeeded(latencyMs: Int?)
    case timeout
    case failed(String)
    case cancelled
}

public struct SilkLiveFailoverAttemptLog: Sendable, Equatable {
    public let streamId: String
    public let label: String
    public let url: String
    public let outcome: SilkLiveOpenAttemptOutcome

    public init(
        streamId: String,
        label: String,
        url: String,
        outcome: SilkLiveOpenAttemptOutcome
    ) {
        self.streamId = streamId
        self.label = label
        self.url = url
        self.outcome = outcome
    }
}

public struct SilkLiveFailoverNotice: Sendable, Equatable {
    public let fromLabel: String
    public let fromReason: String
    public let toStreamId: String
    public let toLabel: String
    public let attemptIndex: Int
    public let totalAttempts: Int

    public init(
        fromLabel: String,
        fromReason: String,
        toStreamId: String,
        toLabel: String,
        attemptIndex: Int,
        totalAttempts: Int
    ) {
        self.fromLabel = fromLabel
        self.fromReason = fromReason
        self.toStreamId = toStreamId
        self.toLabel = toLabel
        self.attemptIndex = attemptIndex
        self.totalAttempts = totalAttempts
    }

    public var osdMessage: String {
        let from = SilkLivePlaylistParser.localizedRouteLabel(from: fromLabel)
        let to = SilkLivePlaylistParser.localizedRouteLabel(from: toLabel)
        let lang = UserDefaults.standard.string(forKey: "appLanguage") ?? "en"
        switch lang {
        case "zh-Hans": return "\(from) \(fromReason) · 已自动切换至 \(to)"
        case "zh-Hant": return "\(from) \(fromReason) · 已自動切換至 \(to)"
        case "es": return "\(from) \(fromReason) · Cambiado a \(to)"
        case "fr": return "\(from) \(fromReason) · Basculé vers \(to)"
        case "de": return "\(from) \(fromReason) · Gewechselt zu \(to)"
        default: return "\(from) \(fromReason) · Switched to \(to)"
        }
    }
}

public enum SilkLiveFailoverResult: Sendable, Equatable {
    case succeeded(channel: SilkLiveChannel, stream: SilkLiveStreamRoute, notice: SilkLiveFailoverNotice?, attempts: [SilkLiveFailoverAttemptLog])
    case allFailed(channel: SilkLiveChannel, attempts: [SilkLiveFailoverAttemptLog])
    case cancelled
}

@MainActor
public final class SilkLiveFailoverCoordinator {
    public static let defaultAttemptTimeout: TimeInterval = 6.0
    public init() {}
    public func cancelActiveFailover() {}
    public func attemptOpen(
        channel: SilkLiveChannel,
        sourceDefaultUserAgent: String? = nil,
        sourceDefaultReferer: String? = nil,
        preferredStreamId: String? = nil,
        deprioritizedStreamId: String? = nil,
        attemptTimeout: TimeInterval = SilkLiveFailoverCoordinator.defaultAttemptTimeout,
        onAttemptResult: (@Sendable @MainActor (SilkLiveChannel, SilkLiveStreamRoute, SilkLiveOpenAttemptOutcome) async -> Void)? = nil,
        opener: @escaping @Sendable @MainActor (SilkLiveStreamRoute, SilkStreamOpenOptions) async -> SilkLiveOpenAttemptOutcome
    ) async -> SilkLiveFailoverResult {
        .allFailed(channel: channel, attempts: [])
    }
    public func openChannel(
        _ channel: SilkLiveChannel,
        on engine: SilkPlayerEngine,
        library: SilkMediaLibraryEngine = .shared,
        preferredStreamId: String? = nil,
        attemptTimeout: TimeInterval = SilkLiveFailoverCoordinator.defaultAttemptTimeout,
        autoPlay: Bool = true
    ) async -> SilkLiveFailoverResult {
        .allFailed(channel: channel, attempts: [])
    }
}

extension SilkMediaLibraryEngine: @unchecked Sendable {}

public struct SilkEdgeCreditPersonPayload: Codable, Sendable, Equatable {
    public let tmdbPersonId: Int?
    public let name: String
    public let character: String?
    public let role: String?
    public let profilePath: String?
    public let profileUrl: String?

    enum CodingKeys: String, CodingKey {
        case tmdbPersonId = "tmdb_person_id"
        case name
        case character
        case role
        case profilePath = "profile_path"
        case profileUrl = "profile_url"
    }
}

public struct SilkEdgeDetailResponse: Codable, Sendable {
    public let ok: Bool
    public let tmdbId: Int?
    public let title: String?
    public let originalTitle: String?
    public let mediaType: String?
    public let year: Int?
    public let releaseDate: String?
    public let genres: [String]?
    public let overview: String?
    public let posterPath: String?
    public let posterUrl: String?
    public let backdropPath: String?
    public let backdropUrl: String?
    public let clearLogoPath: String?
    public let clearLogoUrl: String?
    public let directors: [SilkEdgeCreditPersonPayload]?
    public let cast: [SilkEdgeCreditPersonPayload]?
    public let rating: Double?
    public let voteCount: Int?

    enum CodingKeys: String, CodingKey {
        case ok
        case tmdbId = "tmdb_id"
        case title
        case originalTitle = "original_title"
        case mediaType = "media_type"
        case year
        case releaseDate = "release_date"
        case genres
        case overview
        case posterPath = "poster_path"
        case posterUrl = "poster_url"
        case backdropPath = "backdrop_path"
        case backdropUrl = "backdrop_url"
        case clearLogoPath = "clear_logo_path"
        case clearLogoUrl = "clear_logo_url"
        case directors
        case cast
        case rating
        case voteCount = "vote_count"
    }
}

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

    public var sessionOverride: URLSession? = nil
    public var libraryEngineOverride: SilkMediaLibraryEngine? = nil

    private init() {}

    nonisolated public static func parseEdgeDetailResponse(from data: Data) -> SilkEdgeDetailResponse? {
        guard let decoded = try? JSONDecoder().decode(SilkEdgeDetailResponse.self, from: data), decoded.ok else {
            return nil
        }
        return decoded
    }

    nonisolated public static func buildCredits(from detail: SilkEdgeDetailResponse) -> [SilkMediaCreditPerson] {
        var result: [SilkMediaCreditPerson] = []
        var seen = Set<String>()
        for director in detail.directors ?? [] {
            let cleanName = director.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty else { continue }
            let dedup = "dir:\(director.tmdbPersonId ?? 0):\(cleanName.lowercased())"
            guard seen.insert(dedup).inserted else { continue }
            result.append(SilkMediaCreditPerson(
                tmdbPersonId: director.tmdbPersonId,
                name: cleanName,
                character: nil,
                roleKind: .director,
                profileUrl: director.profileUrl
            ))
        }
        for member in detail.cast ?? [] {
            let cleanName = member.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty else { continue }
            let cleanChar = member.character?.trimmingCharacters(in: .whitespacesAndNewlines)
            let dedup = "cast:\(member.tmdbPersonId ?? 0):\(cleanName.lowercased())"
            guard seen.insert(dedup).inserted else { continue }
            result.append(SilkMediaCreditPerson(
                tmdbPersonId: member.tmdbPersonId,
                name: cleanName,
                character: (cleanChar?.isEmpty == false) ? cleanChar : nil,
                roleKind: .cast,
                profileUrl: member.profileUrl
            ))
        }
        return result
    }

    nonisolated public static func stableImageCacheFilename(
        preferredKey: String,
        urlString: String,
        defaultExtension: String
    ) -> String {
        let extFromQuery: String? = {
            if let comps = URLComponents(string: urlString),
               let qPath = comps.queryItems?.first(where: { $0.name == "path" })?.value {
                let ext = (qPath as NSString).pathExtension.lowercased()
                if ["png", "webp", "jpg", "jpeg"].contains(ext) { return ext }
            }
            let rawExt = (URL(string: urlString)?.pathExtension ?? "").lowercased()
            if ["png", "webp", "jpg", "jpeg"].contains(rawExt) { return rawExt }
            return nil
        }()
        let ext = extFromQuery ?? defaultExtension
        let safeStem = preferredKey.trimmingCharacters(in: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-")).inverted)
        if !safeStem.isEmpty { return "\(safeStem).\(ext)" }
        return "img_mock.\(ext)"
    }

    nonisolated public static func tmdbLanguageCode(for languageCode: String? = nil) -> String {
        let raw = (languageCode ?? UserDefaults.standard.string(forKey: "appLanguage") ?? "en").lowercased()
        if raw.contains("hant") || raw.contains("zh-tw") || raw.contains("zh-hk") || raw.contains("zh_tw") { return "zh-TW" }
        if raw.hasPrefix("zh") { return "zh-CN" }
        if raw.hasPrefix("es") { return "es-ES" }
        if raw.hasPrefix("fr") { return "fr-FR" }
        if raw.hasPrefix("de") { return "de-DE" }
        return "en-US"
    }

    public func cancel() {}
    public func clearSummary() { lastSummary = nil }
    public func resetDetailAttemptCache() {}
    @discardableResult
    public func scrape(record: SilkMediaLibraryRecord) async -> Bool { false }
    @discardableResult
    public func enrichDetailMetadataIfNeeded(for record: SilkMediaLibraryRecord) async -> Bool { false }
    public func scrapeBatch(records: [SilkMediaLibraryRecord], forceAll: Bool = false) async {
        SilkVideoPosterFallbackService.shared.resetCooldowns(forSourceId: nil)
        SilkMediaLibraryEngine.shared.bumpPosterFallbackRefreshToken()
    }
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
        let lang = UserDefaults.standard.string(forKey: "appLanguage") ?? "en"
        switch (self, lang) {
        case (.shenghui, "zh-Hans"): return "深灰"
        case (.shenghui, "zh-Hant"): return "深灰"
        case (.shenghui, _): return "Graphite"
        case (.iceBlue, "zh-Hans"): return "冰蓝"
        case (.iceBlue, "zh-Hant"): return "冰藍"
        case (.iceBlue, _): return "Ice Blue"
        case (.nuanbai, "zh-Hans"): return "暖白"
        case (.nuanbai, "zh-Hant"): return "暖白"
        case (.nuanbai, _): return "Warm Ivory"
        case (.qingci, "zh-Hans"): return "青瓷"
        case (.qingci, "zh-Hant"): return "青瓷"
        case (.qingci, _): return "Celadon"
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

public enum SilkLibraryDomain: String, CaseIterable, Identifiable, Sendable {
    case video
    case audio
    case live

    public var id: String { rawValue }
}

public enum SilkLibraryToolbarAction: String, CaseIterable, Equatable, Sendable {
    case layoutMode
    case batch
    case scrape
    case sourceFilter
    case liveSourceManager
    case liveRefresh
    case theme
    case localRescan
    case settings
}

public enum SilkLiveLayoutMode: String, CaseIterable, Identifiable, Sendable {
    case cards
    case list
    public var id: String { rawValue }
}

public enum SilkLiveGroupFilter: Hashable, Sendable {
    case all
    case favorites
    case recent
    case group(String)
}

public final class SilkLiveLogoCacheService: @unchecked Sendable {
    public static let shared = SilkLiveLogoCacheService()
    public static let defaultMaxDiskBytes: Int64 = 20 * 1024 * 1024
    public static let defaultMaxPixelSize: Int = 128
    public static let defaultDiskTTLSeconds: TimeInterval = 30 * 86_400
    public static let defaultNegativeCacheTTLSeconds: TimeInterval = 24 * 3600
    public static let defaultMaxRemoteResponseBytes: Int = 5 * 1024 * 1024
    public static let hiddenLogoSentinel = "__silk_hidden_logo__"
    public static let blockedPlaceholderSHA256Digests: Set<String> = [
        "9b5936f4006146e4e1e9025b474c02863c0b5614132ad40db4b925a10e8bfbb9"
    ]

    public typealias RemoteDataFetcher = @Sendable (URL) async throws -> (Data, Int)

    public init(
        cacheDirectory: URL? = nil,
        customLogosDirectory: URL? = nil,
        maxDiskBytes: Int64 = SilkLiveLogoCacheService.defaultMaxDiskBytes,
        maxPixelSize: Int = SilkLiveLogoCacheService.defaultMaxPixelSize,
        diskTTLSeconds: TimeInterval = SilkLiveLogoCacheService.defaultDiskTTLSeconds,
        negativeCacheTTLSeconds: TimeInterval = SilkLiveLogoCacheService.defaultNegativeCacheTTLSeconds,
        maxRemoteResponseBytes: Int = SilkLiveLogoCacheService.defaultMaxRemoteResponseBytes,
        dataFetcher: RemoteDataFetcher? = nil
    ) {}

    public static func isBlockedPlaceholderURL(_ url: URL) -> Bool {
        if url.lastPathComponent.lowercased() == "removed.png" {
            return true
        }
        return url.path.lowercased().hasSuffix("/removed.png")
    }

    public static func isBlockedPlaceholderData(_ data: Data) -> Bool {
        data.isEmpty
    }

    public func loadLogo(customLogoPath: String?, remoteLogoURL: String?) async -> NSImage? { nil }
    public func loadLocalImage(atPath path: String) async -> NSImage? { nil }
    public func loadRemoteLogo(url: URL) async -> NSImage? { nil }
    public func isNegativelyCached(urlString: String, now: Date = Date()) -> Bool { false }
    public func clearMemoryCache() {}
    public func currentDiskUsageBytes() async -> Int64 { 0 }
    public func cachedFileURLIfPresent(for remoteURL: String) -> URL? { nil }
    public func saveCustomLogo(from sourceURL: URL, channelId: String) async -> String? { nil }
    public func removeManagedCustomLogoIfOwned(atPath path: String?) {}
    public func clearNegativeCache() async {}
    public func clearAllCache() async {}
    public func enforceDiskLimits(now: Date = Date()) async {}

    public static func fallbackMonogram(for channelName: String) -> String {
        let trimmed = channelName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "TV" : String(trimmed.prefix(2)).uppercased()
    }

    public static func fallbackPaletteIndex(for canonicalKey: String, paletteCount: Int) -> Int {
        0
    }
}

@MainActor
public struct SilkLiveChannelLogoView: View {
    public let channel: SilkLiveChannel
    public let theme: SilkLibraryTheme
    public let size: CGFloat
    public let cornerRadius: CGFloat

    public init(
        channel: SilkLiveChannel,
        theme: SilkLibraryTheme = .shenghui,
        size: CGFloat = 34,
        cornerRadius: CGFloat = 8
    ) {
        self.channel = channel
        self.theme = theme
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.gray.opacity(0.2))
            Text(SilkLiveLogoCacheService.fallbackMonogram(for: channel.name))
                .font(.system(size: size >= 40 ? 12.5 : 10, weight: .bold, design: .rounded))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
    }
}

public enum SilkLiveChannelUIHelper {
    public static func channelHealth(for channel: SilkLiveChannel) -> SilkLiveStreamHealth {
        if channel.streams.contains(where: { $0.health == .ok }) {
            return .ok
        }
        if channel.streams.contains(where: { $0.health == .failed || $0.health == .timeout }) {
            return .failed
        }
        return .unknown
    }

    public static func monogramGradient(for canonicalKey: String, isLight: Bool) -> (Color, Color) {
        (Color.blue, Color.purple)
    }
}

@MainActor
public struct SilkProLiveView: View {
    public static let minCardWidth: CGFloat = 220
    public static let maxGridColumns: Int = 5
    public static let cardHeight: CGFloat = 72
    public static let gridHorizontalSpacing: CGFloat = 14
    public static let gridVerticalSpacing: CGFloat = 12
    public static let maxContentWidth: CGFloat = 1440

    public init(
        searchText: Binding<String>,
        showSourcesSheet: Binding<Bool>,
        theme: SilkLibraryTheme,
        onPlayChannel: @escaping (_ channel: SilkLiveChannel, _ preferredStream: SilkLiveStreamRoute?, _ contextChannels: [SilkLiveChannel]) -> Void
    ) {}

    public var body: some View { EmptyView() }

    public static func cardGridColumnCount(viewportWidth: CGFloat, spacing: CGFloat = gridHorizontalSpacing) -> Int {
        let padding: CGFloat = viewportWidth < 760 ? 32 : 56
        let usable = max(minCardWidth, min(viewportWidth, maxContentWidth) - padding)
        let rawCols = Int(floor((usable + spacing) / (minCardWidth + spacing)))
        return max(1, min(maxGridColumns, rawCols))
    }
    public static func togglePinGroup(_ groupName: String, pinnedGroups: [String]) -> [String] {
        var next = pinnedGroups
        if let idx = next.firstIndex(of: groupName) {
            next.remove(at: idx)
        } else {
            next.append(groupName)
        }
        return next
    }
    public static func orderedGroupNames(
        from channels: [SilkLiveChannel],
        pinnedGroups: [String],
        hiddenGroups: Set<String>,
        includeHiddenGroups: Bool = false,
        includeHiddenChannels: Bool = false
    ) -> [String] { [] }
    public static func filteredChannels(
        from channels: [SilkLiveChannel],
        filter: SilkLiveGroupFilter,
        sourceIdFilter: String = "all",
        hiddenGroups: Set<String> = [],
        includeHiddenChannels: Bool = false,
        searchQuery: String = ""
    ) -> [SilkLiveChannel] { [] }
    public static func failedChannels(in channels: [SilkLiveChannel]) -> [SilkLiveChannel] {
        channels.filter { !$0.isHidden && SilkLiveChannelUIHelper.channelHealth(for: $0) == .failed }
    }
}

public struct SilkLiveEPGProgram: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let channelId: String
    public let title: String
    public var subtitle: String?
    public let start: Date
    public let end: Date

    public init(
        id: String? = nil,
        channelId: String,
        title: String,
        subtitle: String? = nil,
        start: Date,
        end: Date
    ) {
        self.id = id ?? "\(channelId)::\(Int(start.timeIntervalSince1970))"
        self.channelId = channelId
        self.title = title
        self.subtitle = subtitle
        self.start = start
        self.end = end
    }

    public func isCurrent(at date: Date = Date()) -> Bool {
        start <= date && date < end
    }

    public func progress(at date: Date = Date()) -> Double {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(1.0, max(0.0, date.timeIntervalSince(start) / total))
    }

    public func formattedTimeRange() -> String {
        let cal = Calendar.current
        let sc = cal.dateComponents([.hour, .minute], from: start)
        let ec = cal.dateComponents([.hour, .minute], from: end)
        return String(format: "%02d:%02d-%02d:%02d", sc.hour ?? 0, sc.minute ?? 0, ec.hour ?? 0, ec.minute ?? 0)
    }
}

public struct SilkLiveChannelEPGSnapshot: Sendable, Equatable {
    public let current: SilkLiveEPGProgram?
    public let next: SilkLiveEPGProgram?
    public init(current: SilkLiveEPGProgram?, next: SilkLiveEPGProgram?) {
        self.current = current
        self.next = next
    }
}

public struct SilkLiveEPGParseResult: Sendable, Equatable {
    public let channelDisplayNames: [String: [String]]
    public let programsByChannelKey: [String: [SilkLiveEPGProgram]]
    public let retainedCount: Int
    public init(channelDisplayNames: [String: [String]], programsByChannelKey: [String: [SilkLiveEPGProgram]], retainedCount: Int) {
        self.channelDisplayNames = channelDisplayNames
        self.programsByChannelKey = programsByChannelKey
        self.retainedCount = retainedCount
    }
}

public enum SilkLiveXMLTVParser {
    public static let pastRetentionSeconds: TimeInterval = 2 * 3600
    public static let futureWindowSeconds: TimeInterval = 24 * 3600
    public static let maxTotalPrograms: Int = 24_000
    public static let maxCompressedDownloadBytes: Int = 30 * 1024 * 1024
    public static let maxDecompressedBytes: Int = 48 * 1024 * 1024
    public static func parse(data rawData: Data, referenceDate: Date = Date()) -> SilkLiveEPGParseResult {
        SilkLiveEPGParseResult(channelDisplayNames: [:], programsByChannelKey: [:], retainedCount: 0)
    }
    public static func normalizedKey(_ raw: String?) -> String? {
        raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
    public static func parseXMLTVDate(_ raw: String?) -> Date? { nil }
    public static func decompressGzipIfNeeded(_ data: Data) -> Data? { nil }
}

@MainActor
public final class SilkLiveEPGService: ObservableObject {
    public static let shared = SilkLiveEPGService()
    @Published public private(set) var snapshotVersion: Int = 0
    @Published public private(set) var isRefreshing: Bool = false
    @Published public private(set) var lastUpdatedAt: Date? = nil
    public var cacheDirectoryOverride: URL? = nil
    public init() {}
    public func snapshot(for channel: SilkLiveChannel, at date: Date = Date()) -> SilkLiveChannelEPGSnapshot? { nil }
    @discardableResult
    public func ingestXMLTVData(_ data: Data, sourceKey: String = "manual", referenceDate: Date = Date()) -> Int { 0 }
    @discardableResult
    public func pruneExpiredPrograms(referenceDate: Date = Date(), saveAfterPrune: Bool = true) -> Int { 0 }
    public func refreshIfNeeded(epgURLs: [String], force: Bool = false) async {}
    public func scheduleRefresh(epgURLs: [String], force: Bool = false) {}
    public func clearCache() {}
}

@MainActor
public struct SilkLiveSourceManagerSheet: View {
    public init(theme: SilkLibraryTheme) {}
    public var body: some View { EmptyView() }
}

@MainActor
public struct SilkProLibraryView: View {
    public init(
        onPlayItem: @escaping (SilkMediaLibraryRecord, [SilkMediaLibraryRecord], Bool) -> Void,
        onOpenFile: @escaping () -> Void,
        onFilesDropped: @escaping ([URL]) -> Void,
        onOpenSettings: @escaping (Int) -> Void = { _ in },
        onDetailVisibilityChanged: ((Bool) -> Void)? = nil,
        onPlayLiveChannel: ((_ channel: SilkLiveChannel, _ preferredStream: SilkLiveStreamRoute?, _ contextChannels: [SilkLiveChannel]) -> Void)? = nil
    ) {}

    public var body: some View { EmptyView() }

    public static func shouldShowLocalZeroState(domain: SilkLibraryDomain, localSourceCount: Int) -> Bool {
        domain != .live && localSourceCount <= 0
    }

    public static func searchPlaceholder(for domain: SilkLibraryDomain) -> String {
        switch domain {
        case .video: return "Search title, pinyin initials, or codec..."
        case .audio: return "Search audio folder, track, or format..."
        case .live: return "Search channels, pinyin initials, or group..."
        }
    }

    public static func visibleToolbarActions(for domain: SilkLibraryDomain) -> [SilkLibraryToolbarAction] {
        switch domain {
        case .video: return [.layoutMode, .batch, .scrape, .sourceFilter, .theme, .localRescan, .settings]
        case .audio: return [.batch, .sourceFilter, .theme, .localRescan, .settings]
        case .live: return [.liveSourceManager, .liveRefresh, .theme, .settings]
        }
    }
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
    public static let collapsedStandardHeight: CGFloat = 204.0
    public static let collapsedExtendedHeight: CGFloat = 212.0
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
        let base = width >= extendedQueueWidthThreshold ? collapsedExtendedHeight : collapsedStandardHeight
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
        var meta = fallbackMetadata(for: item)
        if meta.formatLabel.isEmpty {
            let ext = URL(fileURLWithPath: item.path).pathExtension.uppercased()
            switch ext {
            case "WAV", "AIFF", "AIF", "FLAC", "ALAC", "APE", "MP3", "M4A", "OGG", "OPUS", "DSF", "DFF":
                meta.formatLabel = (ext == "AIF") ? "AIFF" : ext
            default:
                break
            }
        }
        return meta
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
    func movePlaylistItem(id: UUID, toOffset destination: Int, in category: SilkMusicMediaCategory?)
    func selectQueueItem(id: UUID, in category: SilkMusicMediaCategory)
    func sortAudioQueue(optionID: String, forceDirectionAscending: Bool?)
    func toggleAudioSortDirection()
    func minimizeToStatusBar()
    func makeProgressSectionView(windowWidth: CGFloat, isCollapsed: Bool) -> AnyView
    func makeSpeedMenuButtonView() -> AnyView
    func makeVinylDiscView(diameter: CGFloat, isPlaying: Bool) -> AnyView
}

public extension SilkMusicModeHost {
    func movePlaylistItem(id: UUID, toOffset destination: Int, in category: SilkMusicMediaCategory?) {}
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

public struct SilkLiveCloudSyncSource: Codable, Sendable, Equatable {
    public let id: String
    public var name: String
    public var urlOrPath: String
    public var defaultUserAgent: String?
    public var defaultReferer: String?
    public var refreshPolicy: SilkLiveRefreshPolicy
    public var epgUrl: String?
    public var createdAt: Double
    public var updatedAt: Double
    public var isDeleted: Bool

    public init(
        id: String,
        name: String,
        urlOrPath: String,
        defaultUserAgent: String? = nil,
        defaultReferer: String? = nil,
        refreshPolicy: SilkLiveRefreshPolicy = .every24Hours,
        epgUrl: String? = nil,
        createdAt: Double,
        updatedAt: Double,
        isDeleted: Bool = false
    ) {
        self.id = id
        self.name = name
        self.urlOrPath = urlOrPath
        self.defaultUserAgent = defaultUserAgent
        self.defaultReferer = defaultReferer
        self.refreshPolicy = refreshPolicy
        self.epgUrl = epgUrl
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDeleted = isDeleted
    }
}

public struct SilkLiveCloudSyncFavorite: Codable, Sendable, Equatable {
    public let sourceId: String
    public let canonicalKey: String
    public var channelName: String
    public var isFavorite: Bool
    public var updatedAt: Double

    public init(sourceId: String, canonicalKey: String, channelName: String, isFavorite: Bool, updatedAt: Double) {
        self.sourceId = sourceId
        self.canonicalKey = canonicalKey
        self.channelName = channelName
        self.isFavorite = isFavorite
        self.updatedAt = updatedAt
    }

    public var compositeKey: String { "\(sourceId)::\(canonicalKey)" }
}

public struct SilkLiveCloudSyncPayload: Codable, Sendable, Equatable {
    public static let maxSyncedSources = 100
    public static let maxSyncedFavorites = 1000
    public var updatedAt: Double
    public var sources: [SilkLiveCloudSyncSource]
    public var favorites: [SilkLiveCloudSyncFavorite]

    public init(
        updatedAt: Double = Date().timeIntervalSince1970,
        sources: [SilkLiveCloudSyncSource] = [],
        favorites: [SilkLiveCloudSyncFavorite] = []
    ) {
        self.updatedAt = updatedAt
        self.sources = sources
        self.favorites = favorites
    }

    public static func merge(local: SilkLiveCloudSyncPayload, remote: SilkLiveCloudSyncPayload) -> SilkLiveCloudSyncPayload {
        remote
    }
}

@MainActor
public final class SilkCloudSyncService: ObservableObject {
    public static let shared = SilkCloudSyncService()
    public var storageDirectoryOverride: URL? = nil
    public var onRemoteRecordsMerged: (([SilkCloudSyncRecord]) -> Void)?
    public var onRemoteLiveStateMerged: ((SilkLiveCloudSyncPayload) -> Void)?
    nonisolated public static func resolveMountedVolumeURL(
        forSMBURL smbURL: URL,
        mountedVolumes: [(mountPoint: URL, remountURL: URL)]? = nil
    ) -> URL? {
        guard smbURL.scheme?.lowercased() == "smb",
              let rawHost = smbURL.host?.lowercased(),
              !rawHost.isEmpty else {
            return nil
        }
        let normalizeHost: (String) -> String = { $0.hasSuffix(".local") ? String($0.dropLast(6)) : $0 }
        let targetHost = normalizeHost(rawHost)
        let smbParts = smbURL.pathComponents.filter { $0 != "/" }
        guard let targetShare = smbParts.first?.lowercased(), !targetShare.isEmpty else { return nil }
        let relativeSubpath = smbParts.dropFirst()
        let volumes = mountedVolumes ?? []
        for entry in volumes {
            guard entry.remountURL.scheme?.lowercased() == "smb",
                  let remountHostRaw = entry.remountURL.host?.lowercased() else { continue }
            let remountHost = normalizeHost(remountHostRaw)
            guard remountHost == targetHost || remountHostRaw == rawHost else { continue }
            let remountParts = entry.remountURL.pathComponents.filter { $0 != "/" }
            guard let remountShare = remountParts.first?.lowercased(), remountShare == targetShare else { continue }
            var resolved = entry.mountPoint
            for component in relativeSubpath { resolved.appendPathComponent(component) }
            return resolved
        }
        return nil
    }

    public init() {}
    public static func makeSyncKey(fileName: String, durationSeconds: Double) -> String {
        "\(fileName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())::\(Int(durationSeconds))"
    }
    public func publish(record: SilkCloudSyncRecord) {}
    public func publishLiveState(_ payload: SilkLiveCloudSyncPayload) {}
    public func pullRemoteChanges() {}
    public func pullRemoteLiveChanges() {}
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
    public var backdropUrl: String?
    public var clearLogoUrl: String?
    public var credits: [SilkMediaCreditPerson] = []
    public var countryCodes: [String] = []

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
        posterUrl: String? = nil,
        backdropUrl: String? = nil,
        clearLogoUrl: String? = nil,
        credits: [SilkMediaCreditPerson] = [],
        countryCodes: [String] = []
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
        self.backdropUrl = backdropUrl
        self.clearLogoUrl = clearLogoUrl
        self.credits = credits
        self.countryCodes = countryCodes
    }
}

public enum SilkNFOParser {
    public static func parse(fileURL: URL) -> SilkNFOMetadata? { nil }
    public static func parse(data: Data) -> SilkNFOMetadata? { nil }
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
    public let isHDR10Plus: Bool
    public let isHLG: Bool
    public let isDoviProfile84: Bool
    public let isFullRange: Bool
    public let pipeline: SilkRenderPipelineTarget
    public let osdBadge: String

    public init(
        dolbyVisionProfile: Int,
        isHDR10: Bool,
        isHDR10Plus: Bool = false,
        isHLG: Bool,
        isDoviProfile84: Bool,
        isFullRange: Bool,
        pipeline: SilkRenderPipelineTarget,
        osdBadge: String
    ) {
        self.dolbyVisionProfile = dolbyVisionProfile
        self.isHDR10 = isHDR10
        self.isHDR10Plus = isHDR10Plus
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
        range: UInt32,
        isHDR10Plus: Bool = false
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

        // 4. Profile 7 (UHD Blu-ray HDR10 Base Layer; reject BT.709 counterfeit streams)
        if effectiveProfile == 7 && isBT709Primaries && !isPQTransfer {
            effectiveProfile = 0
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
                isHDR10Plus: isHDR10Plus,
                isHLG: false,
                isDoviProfile84: false,
                isFullRange: fullRange,
                pipeline: .hdr10,
                osdBadge: isHDR10Plus ? "HDR10+ (BT.2020)" : "HDR10 (BT.2020)"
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
        range: Int,
        isHDR10Plus: Bool = false
    ) -> SilkColorRoutingResult {
        resolve(
            profile: profile,
            doviCompatId: doviCompatId,
            trc: UInt32(max(0, trc)),
            space: UInt32(max(0, space)),
            primaries: UInt32(max(0, primaries)),
            range: UInt32(max(0, range)),
            isHDR10Plus: isHDR10Plus
        )
    }
}

public enum SilkDynamicVisionMode: String, Sendable, Equatable {
    case none
    case dolbyVisionP5
    case dolbyVisionP81
    case dolbyVisionP84
    case dolbyVisionP7ToP81
    case hdr10Plus

    public var displayName: String {
        switch self {
        case .none: return "Metal"
        case .dolbyVisionP5: return "AVSampleBufferDisplayLayer (DV P5)"
        case .dolbyVisionP81: return "AVSampleBufferDisplayLayer (DV P8.1)"
        case .dolbyVisionP84: return "AVSampleBufferDisplayLayer (DV P8.4)"
        case .dolbyVisionP7ToP81: return "AVSampleBufferDisplayLayer (DV P7 -> P8.1)"
        case .hdr10Plus: return "AVSampleBufferDisplayLayer (HDR10+)"
        }
    }

    public var isPassthrough: Bool {
        self != .none
    }
}

public struct SilkDoviConfigInput: Sendable, Equatable {
    public let versionMajor: UInt8
    public let versionMinor: UInt8
    public let profile: UInt8
    public let level: UInt8
    public let rpuPresent: Bool
    public let elPresent: Bool
    public let blPresent: Bool
    public let compatibilityId: UInt8
    public let compression: UInt8

    public init(
        versionMajor: UInt8 = 1,
        versionMinor: UInt8 = 0,
        profile: UInt8,
        level: UInt8 = 6,
        rpuPresent: Bool = true,
        elPresent: Bool = false,
        blPresent: Bool = true,
        compatibilityId: UInt8 = 0,
        compression: UInt8 = 0
    ) {
        self.versionMajor = versionMajor
        self.versionMinor = versionMinor
        self.profile = profile
        self.level = level
        self.rpuPresent = rpuPresent
        self.elPresent = elPresent
        self.blPresent = blPresent
        self.compatibilityId = compatibilityId
        self.compression = compression
    }
}

public struct SilkHEVCPackagedSample: Sendable, Equatable {
    public let hvccData: Data
    public let isSyncSample: Bool
    public let hasVCLSlice: Bool
    public let isCRAPicture: Bool
    public let isRASLPicture: Bool
    public let hdr10PlusT35Payload: Data?
    public let vps: [Data]
    public let sps: [Data]
    public let pps: [Data]

    public var hasParameterSets: Bool {
        !vps.isEmpty && !sps.isEmpty && !pps.isEmpty
    }

    public init(
        hvccData: Data,
        isSyncSample: Bool,
        hasVCLSlice: Bool,
        isCRAPicture: Bool = false,
        isRASLPicture: Bool = false,
        hdr10PlusT35Payload: Data?,
        vps: [Data],
        sps: [Data],
        pps: [Data]
    ) {
        self.hvccData = hvccData
        self.isSyncSample = isSyncSample
        self.hasVCLSlice = hasVCLSlice
        self.isCRAPicture = isCRAPicture
        self.isRASLPicture = isRASLPicture
        self.hdr10PlusT35Payload = hdr10PlusT35Payload
        self.vps = vps
        self.sps = sps
        self.pps = pps
    }
}

public enum SilkDynamicVisionPackager: Sendable {
    public static let doviConfigRecordByteCount = 24

    public static func resolvePassthroughMode(
        isPassthroughEnabled: Bool,
        isHEVC: Bool,
        dolbyVisionProfile: Int,
        doviCompatId: Int,
        isHDR10: Bool,
        isHLG: Bool,
        isDoviProfile84: Bool,
        isHDR10Plus: Bool,
        videoWidth: Int = 0,
        videoHeight: Int = 0
    ) -> SilkDynamicVisionMode {
        guard isPassthroughEnabled, isHEVC else { return .none }
        if videoWidth > 4096 || videoHeight > 2304 { return .none }
        if dolbyVisionProfile == 5 { return .dolbyVisionP5 }
        if dolbyVisionProfile == 8 {
            if isDoviProfile84 || doviCompatId == 4 || isHLG { return .dolbyVisionP84 }
            if doviCompatId == 2 { return .none }
            if doviCompatId == 1 || isHDR10 { return .dolbyVisionP81 }
            return .none
        }
        if dolbyVisionProfile == 7 { return isHDR10 ? .dolbyVisionP7ToP81 : .none }
        if dolbyVisionProfile > 0 { return .none }
        if isHDR10Plus && isHDR10 { return .hdr10Plus }
        return .none
    }

    public static func shouldBypassMetalEffects(for mode: SilkDynamicVisionMode) -> Bool {
        mode.isPassthrough
    }

    public static func doviAtomKey(forProfile profile: Int) -> String {
        profile > 7 ? "dvvC" : "dvcC"
    }

    public static func buildDoviConfigRecord(_ input: SilkDoviConfigInput) -> Data {
        var bytes = [UInt8](repeating: 0, count: doviConfigRecordByteCount)
        bytes[0] = input.versionMajor
        bytes[1] = input.versionMinor
        let prof7 = input.profile & 0x7F
        let lvl6 = input.level & 0x3F
        bytes[2] = (prof7 << 1) | ((lvl6 >> 5) & 0x01)
        let rpuBit: UInt8 = input.rpuPresent ? 0x04 : 0x00
        let elBit: UInt8 = input.elPresent ? 0x02 : 0x00
        let blBit: UInt8 = input.blPresent ? 0x01 : 0x00
        bytes[3] = ((lvl6 & 0x1F) << 3) | rpuBit | elBit | blBit
        let compat4 = input.compatibilityId & 0x0F
        let comp2 = input.compression & 0x03
        bytes[4] = (compat4 << 4) | (comp2 << 2)
        return Data(bytes)
    }

    public static func buildProfile81ConfigRecord(from sourceRecord: Data? = nil) -> Data {
        guard let sourceRecord, sourceRecord.count == doviConfigRecordByteCount else {
            return buildDoviConfigRecord(SilkDoviConfigInput(profile: 8, level: 6, rpuPresent: true, elPresent: false, blPresent: true, compatibilityId: 1))
        }
        let b2 = sourceRecord[sourceRecord.startIndex + 2]
        let b3 = sourceRecord[sourceRecord.startIndex + 3]
        let b4 = sourceRecord[sourceRecord.startIndex + 4]
        let level = ((b2 & 0x01) << 5) | ((b3 >> 3) & 0x1F)
        let compression = (b4 >> 2) & 0x03
        return buildDoviConfigRecord(
            SilkDoviConfigInput(
                versionMajor: sourceRecord[sourceRecord.startIndex],
                versionMinor: sourceRecord[sourceRecord.startIndex + 1],
                profile: 8,
                level: level,
                rpuPresent: true,
                elPresent: false,
                blPresent: true,
                compatibilityId: 1,
                compression: compression
            )
        )
    }

    public static func normalizeHVCCExtradata(_ extradata: Data) -> (hvcC: Data, nalLengthSize: Int)? {
        guard extradata.count >= 23, extradata[extradata.startIndex] == 1 else { return nil }
        let lengthMinusOne = Int(extradata[extradata.startIndex + 21] & 0x03)
        let nalLengthSize = lengthMinusOne + 1
        var normalized = extradata
        normalized[normalized.startIndex + 21] = (normalized[normalized.startIndex + 21] & 0xFC) | 0x03
        return (normalized, nalLengthSize)
    }

    public static func hasParameterSetsInHVCC(_ hvcC: Data) -> Bool {
        guard hvcC.count > 23, hvcC[hvcC.startIndex] == 1 else { return false }
        return hvcC[hvcC.startIndex + 22] > 0
    }

    public static func splitAnnexBNALUnits(_ data: Data) -> [Data]? {
        let count = data.count
        guard count >= 4 else { return nil }
        return data.withUnsafeBytes { raw -> [Data]? in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            var startOffsets: [(start: Int, prefixLen: Int)] = []
            var i = 0
            while i + 2 < count {
                if ptr[i] == 0 && ptr[i + 1] == 0 {
                    if ptr[i + 2] == 1 {
                        startOffsets.append((i, 3))
                        i += 3
                        continue
                    } else if i + 3 < count && ptr[i + 2] == 0 && ptr[i + 3] == 1 {
                        startOffsets.append((i, 4))
                        i += 4
                        continue
                    }
                }
                i += 1
            }
            guard !startOffsets.isEmpty else { return nil }
            for k in 0..<startOffsets[0].start {
                if ptr[k] != 0 { return nil }
            }
            var nalus: [Data] = []
            for idx in 0..<startOffsets.count {
                let naluStart = startOffsets[idx].start + startOffsets[idx].prefixLen
                let naluEnd = (idx + 1 < startOffsets.count) ? startOffsets[idx + 1].start : count
                if naluEnd > naluStart {
                    let slice = Data(bytes: ptr.advanced(by: naluStart), count: naluEnd - naluStart)
                    if slice.count >= 2 { nalus.append(slice) }
                }
            }
            return nalus.isEmpty ? nil : nalus
        }
    }

    public static func splitHVCCNALUnits(_ data: Data, lengthSize: Int) -> [Data]? {
        guard lengthSize == 1 || lengthSize == 2 || lengthSize == 4 else { return nil }
        let count = data.count
        guard count > lengthSize else { return nil }
        return data.withUnsafeBytes { raw -> [Data]? in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            var offset = 0
            var nalus: [Data] = []
            while offset < count {
                guard offset + lengthSize <= count else { return nil }
                var naluLen = 0
                for j in 0..<lengthSize { naluLen = (naluLen << 8) | Int(ptr[offset + j]) }
                offset += lengthSize
                guard naluLen >= 2, offset + naluLen <= count else { return nil }
                nalus.append(Data(bytes: ptr.advanced(by: offset), count: naluLen))
                offset += naluLen
            }
            return (offset == count && !nalus.isEmpty) ? nalus : nil
        }
    }

    public static func hevcNALType(_ nalu: Data) -> UInt8? {
        guard nalu.count >= 2 else { return nil }
        return (nalu[nalu.startIndex] >> 1) & 0x3F
    }

    public static func extractHDR10PlusT35Payload(fromSEINALU nalu: Data) -> Data? {
        guard nalu.count > 6, let naluType = hevcNALType(nalu), naluType == 39 || naluType == 40 else { return nil }
        let bytes = [UInt8](nalu)
        var rbsp: [UInt8] = []
        var idx = 2
        while idx < bytes.count {
            if idx + 2 < bytes.count && bytes[idx] == 0x00 && bytes[idx + 1] == 0x00 && bytes[idx + 2] == 0x03 {
                rbsp.append(0x00); rbsp.append(0x00); idx += 3
            } else {
                rbsp.append(bytes[idx]); idx += 1
            }
        }
        var cursor = 0
        while cursor < rbsp.count {
            if cursor == rbsp.count - 1 && rbsp[cursor] == 0x80 { break }
            var payloadType = 0
            while cursor < rbsp.count && rbsp[cursor] == 0xFF { payloadType += 255; cursor += 1 }
            guard cursor < rbsp.count else { break }
            payloadType += Int(rbsp[cursor]); cursor += 1
            var payloadSize = 0
            while cursor < rbsp.count && rbsp[cursor] == 0xFF { payloadSize += 255; cursor += 1 }
            guard cursor < rbsp.count else { break }
            payloadSize += Int(rbsp[cursor]); cursor += 1
            guard payloadSize > 0, cursor + payloadSize <= rbsp.count else { break }
            if payloadType == 4 && payloadSize >= 7,
               rbsp[cursor] == 0xB5 && rbsp[cursor + 1] == 0x00 && rbsp[cursor + 2] == 0x3C &&
               rbsp[cursor + 3] == 0x00 && rbsp[cursor + 4] == 0x01 && rbsp[cursor + 5] == 0x04 {
                return Data(rbsp[cursor..<(cursor + payloadSize)])
            }
            cursor += payloadSize
        }
        return nil
    }

    public static func detectHDR10PlusT35SEI(in packetData: Data, sourceNalLengthSize: Int) -> Data? {
        let nalus: [Data]? = (sourceNalLengthSize > 0 ? splitHVCCNALUnits(packetData, lengthSize: sourceNalLengthSize) : nil) ?? splitAnnexBNALUnits(packetData)
        guard let list = nalus else { return nil }
        for nalu in list {
            if let t35 = extractHDR10PlusT35Payload(fromSEINALU: nalu) { return t35 }
        }
        return nil
    }

    public static func packageHEVCSamplePayload(
        packetData: Data,
        sourceNalLengthSize: Int,
        packetIsKeyFlag: Bool,
        convertDoviP7ToP81: Bool = false
    ) -> SilkHEVCPackagedSample? {
        let nalus: [Data]?
        if sourceNalLengthSize > 0, let hvcc = splitHVCCNALUnits(packetData, lengthSize: sourceNalLengthSize) {
            nalus = hvcc
        } else if let annexB = splitAnnexBNALUnits(packetData) {
            nalus = annexB
        } else if sourceNalLengthSize == 0, let hvcc4 = splitHVCCNALUnits(packetData, lengthSize: 4) {
            nalus = hvcc4
        } else {
            nalus = nil
        }
        guard let parsedNALUs = nalus, !parsedNALUs.isEmpty else { return nil }
        var vps: [Data] = [], sps: [Data] = [], pps: [Data] = [], keptNALUs: [Data] = []
        var isSync = packetIsKeyFlag
        var hasVCL = false
        var isCRA = false
        var hasRASL = false
        var hdr10PlusPayload: Data? = nil
        for nalu in parsedNALUs {
            guard let t = hevcNALType(nalu) else { continue }
            switch t {
            case 32: vps.append(nalu)
            case 33: sps.append(nalu)
            case 34: pps.append(nalu)
            case 63: continue
            default:
                if t <= 31 {
                    hasVCL = true
                    if t >= 16 && t <= 21 { isSync = true }
                    if t == 21 { isCRA = true }
                    else if t == 8 || t == 9 { hasRASL = true }
                } else if (t == 39 || t == 40), hdr10PlusPayload == nil {
                    hdr10PlusPayload = extractHDR10PlusT35Payload(fromSEINALU: nalu)
                }
                _ = convertDoviP7ToP81
                keptNALUs.append(nalu)
            }
        }
        var out = Data()
        for nalu in keptNALUs {
            var bigLen = UInt32(nalu.count).bigEndian
            withUnsafeBytes(of: &bigLen) { out.append(contentsOf: $0) }
            out.append(nalu)
        }
        return SilkHEVCPackagedSample(
            hvccData: out,
            isSyncSample: isSync,
            hasVCLSlice: hasVCL,
            isCRAPicture: isCRA,
            isRASLPicture: !isCRA && hasRASL,
            hdr10PlusT35Payload: hdr10PlusPayload,
            vps: vps,
            sps: sps,
            pps: pps
        )
    }

    public static func makeFormatDescription(
        mode: SilkDynamicVisionMode,
        width: Int,
        height: Int,
        hvcC: Data,
        doviRecord: Data?,
        isFullRange: Bool,
        masteringDisplay: Data? = nil,
        contentLightLevel: Data? = nil
    ) -> CMVideoFormatDescription? {
        guard mode.isPassthrough, width > 0, height > 0, !hvcC.isEmpty else { return nil }
        let atoms = NSMutableDictionary()
        atoms["hvcC"] = hvcC as CFData
        let codecType: CMVideoCodecType
        switch mode {
        case .dolbyVisionP5:
            guard let dovi = doviRecord, dovi.count == doviConfigRecordByteCount else { return nil }
            atoms["dvcC"] = dovi as CFData
            codecType = kCMVideoCodecType_DolbyVisionHEVC
        case .dolbyVisionP81, .dolbyVisionP84:
            guard let dovi = doviRecord, dovi.count == doviConfigRecordByteCount else { return nil }
            atoms["dvvC"] = dovi as CFData
            codecType = kCMVideoCodecType_HEVC
        case .dolbyVisionP7ToP81:
            let p81Dovi = buildProfile81ConfigRecord(from: doviRecord)
            atoms["dvvC"] = p81Dovi as CFData
            codecType = kCMVideoCodecType_HEVC
        case .hdr10Plus:
            codecType = kCMVideoCodecType_HEVC
        case .none:
            return nil
        }
        let extensions = NSMutableDictionary()
        extensions[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] = atoms
        extensions[kCMFormatDescriptionExtension_ColorPrimaries] = kCMFormatDescriptionColorPrimaries_ITU_R_2020
        extensions[kCMFormatDescriptionExtension_YCbCrMatrix] = kCMFormatDescriptionYCbCrMatrix_ITU_R_2020
        extensions[kCMFormatDescriptionExtension_FieldCount] = NSNumber(value: 1)
        extensions[kCMFormatDescriptionExtension_FullRangeVideo] = isFullRange ? kCFBooleanTrue : kCFBooleanFalse
        switch mode {
        case .dolbyVisionP5, .dolbyVisionP81, .dolbyVisionP7ToP81, .hdr10Plus:
            extensions[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ
        case .dolbyVisionP84:
            extensions[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG
        case .none:
            break
        }
        if let mdcv = masteringDisplay, mdcv.count == 24 {
            extensions[kCMFormatDescriptionExtension_MasteringDisplayColorVolume] = mdcv as CFData
        }
        if let clli = contentLightLevel, clli.count == 4 {
            extensions[kCMFormatDescriptionExtension_ContentLightLevelInfo] = clli as CFData
        }
        var fmtDesc: CMVideoFormatDescription?
        let status = CMVideoFormatDescriptionCreate(allocator: kCFAllocatorDefault, codecType: codecType, width: Int32(width), height: Int32(height), extensions: extensions, formatDescriptionOut: &fmtDesc)
        return (status == noErr) ? fmtDesc : nil
    }

    public static func makeSampleBuffer(
        hvccSampleData: Data,
        formatDescription: CMVideoFormatDescription,
        ptsSeconds: Double,
        dtsSeconds: Double?,
        durationSeconds: Double,
        isSyncSample: Bool,
        doNotDisplay: Bool = false,
        hdr10PlusT35Payload: Data? = nil
    ) -> CMSampleBuffer? {
        guard !hvccSampleData.isEmpty else { return nil }
        let size = hvccSampleData.count
        var blockBuf: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: size, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: size, flags: 0, blockBufferOut: &blockBuf) == kCMBlockBufferNoErr,
              let block = blockBuf else { return nil }
        let copyStatus = hvccSampleData.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: block, offsetIntoDestination: 0, dataLength: size)
        }
        guard copyStatus == kCMBlockBufferNoErr else { return nil }
        let safePts = ptsSeconds.isFinite ? ptsSeconds : 0.0
        let ptsTime = CMTime(seconds: safePts, preferredTimescale: 90_000)
        let dtsTime: CMTime = (dtsSeconds != nil && dtsSeconds!.isFinite && dtsSeconds! <= safePts + 0.001)
            ? CMTime(seconds: min(dtsSeconds!, safePts), preferredTimescale: 90_000)
            : .invalid
        let durTime = (durationSeconds.isFinite && durationSeconds > 0) ? CMTime(seconds: durationSeconds, preferredTimescale: 90_000) : .invalid
        var timing = CMSampleTimingInfo(duration: durTime, presentationTimeStamp: ptsTime, decodeTimeStamp: dtsTime)
        var sampleSize = size
        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: formatDescription, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &sampleSize, sampleBufferOut: &sampleBuffer) == noErr,
              let sb = sampleBuffer else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true), CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            if !isSyncSample {
                CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            }
            if doNotDisplay {
                CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DoNotDisplay).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            }
            if let t35 = hdr10PlusT35Payload, !t35.isEmpty {
                let cfT35 = t35 as CFData
                CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_HDR10PlusPerFrameData).toOpaque(), Unmanaged.passUnretained(cfT35).toOpaque())
            }
        }
        return sb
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

public enum SilkSoftwareFrameConverter: Sendable {
    public static func isDirectFastPath(avPixelFormatRaw: Int32) -> Bool { true }
    public static func targetPixelFormatIs10Bit(avPixelFormatRaw: Int32) -> Bool { false }
    public static func testConvertSyntheticFrame(
        width: Int,
        height: Int,
        pixelFormatKind: String
    ) -> (pixelFormat: UInt32, width: Int, height: Int, ySample: UInt16, uvSample: UInt16)? { nil }
}

public enum SilkDolbyVisionMMRBridge: Sendable {
    public static var uniformsByteStride: Int { 2944 }
    public static func evaluateSinglePiece(
        s: Float,
        rgb: SIMD3<Float>,
        lo: Float = 0.0,
        hi: Float = 1.0,
        order: Int,
        constant: Float,
        coefsOrder1: [Float],
        coefsOrder2: [Float] = [],
        coefsOrder3: [Float] = []
    ) -> Float {
        max(lo, min(hi, s))
    }
}

public final class SilkStabilityDiagnostics: @unchecked Sendable {
    public static let shared = SilkStabilityDiagnostics()
    private init() {}
    public func log(_ category: String, _ message: String) {}
}

// MARK: - Video Poster Fallback Service Mock (CI Only)

public struct SilkVideoPosterFallbackSource: Hashable, Sendable {
    public let sourceId: String
    public let path: String
    public let modifiedTimestamp: Double
    public let fileSizeBytes: Int64
    public let durationSeconds: Double

    public init(
        sourceId: String,
        path: String,
        modifiedTimestamp: Double = 0,
        fileSizeBytes: Int64 = 0,
        durationSeconds: Double = 0
    ) {
        self.sourceId = sourceId
        self.path = path
        self.modifiedTimestamp = modifiedTimestamp
        self.fileSizeBytes = fileSizeBytes
        self.durationSeconds = durationSeconds
    }

    public init?(record: SilkMediaLibraryRecord) {
        guard record.kind != .audio, !record.path.isEmpty else { return nil }
        self.sourceId = record.sourceId
        self.path = record.path
        self.modifiedTimestamp = record.modifiedTimestamp
        self.fileSizeBytes = record.fileSizeBytes
        self.durationSeconds = record.durationSeconds
    }
}

public struct SilkVideoPosterFallbackMetrics: Sendable, Equatable {
    public let meanLuminance: Double
    public let stdDevLuminance: Double
    public let laplacianVariance: Double
    public let isBlackOrFlat: Bool
    public let qualityScore: Double

    public init(
        meanLuminance: Double,
        luminanceStdDev: Double,
        laplacianVariance: Double,
        isBlackOrFlat: Bool,
        qualityScore: Double
    ) {
        self.meanLuminance = meanLuminance
        self.stdDevLuminance = luminanceStdDev
        self.laplacianVariance = laplacianVariance
        self.isBlackOrFlat = isBlackOrFlat
        self.qualityScore = qualityScore
    }
}

public struct SilkVideoPosterFallbackCacheManifest: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let path: String
    public let fileSizeBytes: Int64
    public let modifiedTimestamp: Double
    public let diskFileSizeBytes: Int64?
    public let diskModifiedTimestamp: Double?
    public let frameTimestamp: Double
    public let createdAt: Double

    public init(
        schemaVersion: Int = SilkVideoPosterFallbackCacheManifest.currentSchemaVersion,
        path: String,
        fileSizeBytes: Int64,
        modifiedTimestamp: Double,
        diskFileSizeBytes: Int64? = nil,
        diskModifiedTimestamp: Double? = nil,
        frameTimestamp: Double,
        createdAt: Double = Date().timeIntervalSince1970
    ) {
        self.schemaVersion = schemaVersion
        self.path = path
        self.fileSizeBytes = fileSizeBytes
        self.modifiedTimestamp = modifiedTimestamp
        self.diskFileSizeBytes = diskFileSizeBytes
        self.diskModifiedTimestamp = diskModifiedTimestamp
        self.frameTimestamp = frameTimestamp
        self.createdAt = createdAt
    }
}

public enum SilkVideoFrameQualityEvaluator: Sendable {
    public static func evaluate(_ cgImage: CGImage) -> SilkVideoPosterFallbackMetrics {
        let srcW = max(1, cgImage.width)
        let srcH = max(1, cgImage.height)
        let maxSampleDim = 96
        let sampleW = srcW >= srcH ? min(maxSampleDim, max(16, srcW)) : max(12, Int((Double(min(maxSampleDim, max(16, srcH))) * Double(srcW) / Double(srcH)).rounded()))
        let sampleH = srcW >= srcH ? max(12, Int((Double(sampleW) * Double(srcH) / Double(srcW)).rounded())) : min(maxSampleDim, max(16, srcH))
        let pixelCount = sampleW * sampleH
        var grayPixels = [UInt8](repeating: 0, count: pixelCount)
        let graySpace = CGColorSpaceCreateDeviceGray()
        let ok = grayPixels.withUnsafeMutableBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: sampleW,
                      height: sampleH,
                      bitsPerComponent: 8,
                      bytesPerRow: sampleW,
                      space: graySpace,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))
            return true
        }
        guard ok else {
            return SilkVideoPosterFallbackMetrics(meanLuminance: 0, luminanceStdDev: 0, laplacianVariance: 0, isBlackOrFlat: true, qualityScore: 0)
        }
        var sum = 0.0
        var sqSum = 0.0
        for p in grayPixels {
            let v = Double(p) / 255.0
            sum += v
            sqSum += v * v
        }
        let n = Double(pixelCount)
        let mean = sum / n
        let stdDev = sqrt(max(0.0, (sqSum / n) - (mean * mean)))
        var lapSum = 0.0
        var lapSqSum = 0.0
        var lapCount = 0
        if sampleW >= 3 && sampleH >= 3 {
            for y in 1..<(sampleH - 1) {
                let row = y * sampleW
                for x in 1..<(sampleW - 1) {
                    let idx = row + x
                    let c = Double(grayPixels[idx]) / 255.0
                    let l = Double(grayPixels[idx - 1]) / 255.0
                    let r = Double(grayPixels[idx + 1]) / 255.0
                    let u = Double(grayPixels[idx - sampleW]) / 255.0
                    let d = Double(grayPixels[idx + sampleW]) / 255.0
                    let lap = 4.0 * c - l - r - u - d
                    lapSum += lap
                    lapSqSum += lap * lap
                    lapCount += 1
                }
            }
        }
        let lapMean = lapCount > 0 ? (lapSum / Double(lapCount)) : 0.0
        let lapVar = lapCount > 0 ? max(0.0, (lapSqSum / Double(lapCount)) - (lapMean * lapMean)) : 0.0
        let isBlackOrFlat = (mean < 0.045) || (mean > 0.965) || (stdDev < 0.025)
        let contrastWeight = 0.65 + 0.35 * min(stdDev / 0.20, 1.0)
        let rawScore = lapVar * contrastWeight + stdDev * 0.01
        let qualityScore = isBlackOrFlat ? (rawScore * 0.005) : max(1e-7, rawScore)
        return SilkVideoPosterFallbackMetrics(
            meanLuminance: mean,
            luminanceStdDev: stdDev,
            laplacianVariance: lapVar,
            isBlackOrFlat: isBlackOrFlat,
            qualityScore: qualityScore
        )
    }

    public static func detectSymmetricLetterboxCrop(for image: CGImage) -> (topRatio: CGFloat, bottomRatio: CGFloat) { (0, 0) }
    public static func cropSymmetricLetterboxIfNeeded(_ image: CGImage) -> CGImage { image }
}

public enum SilkVideoPosterFallbackPlanner: Sendable {
    public static func candidateTimestamps(duration: Double) -> [Double] {
        guard duration.isFinite, duration > 0 else { return [8.0, 20.0, 2.0, 0.0] }
        if duration <= 1.0 { return [0.0] }
        let maxSeek = max(0.0, duration - 0.15)
        let raw: [Double]
        if duration < 10.0 {
            raw = [duration * 0.35, duration * 0.65, duration * 0.15, 0.0]
        } else if duration < 60.0 {
            raw = [max(5.0, duration * 0.18), duration * 0.42, duration * 0.68, 1.0]
        } else {
            raw = [min(35.0, max(12.0, duration * 0.04)), min(120.0, max(30.0, duration * 0.10)), duration * 0.22, 3.0]
        }
        var result: [Double] = []
        for t in raw {
            let clamped = min(maxSeek, max(0.0, t))
            if result.allSatisfy({ abs($0 - clamped) >= 0.6 }) {
                result.append(clamped)
            }
        }
        return result.isEmpty ? [0.0] : result
    }

    public static func accurateFallbackTimestamp(duration: Double) -> Double {
        guard duration.isFinite, duration > 0 else { return 5.0 }
        if duration <= 1.0 { return max(0.0, duration * 0.5) }
        return min(max(3.0, duration * 0.45), max(0.0, duration - 0.25))
    }

    public static func cacheKey(forPath path: String) -> String {
        let digest = SHA256.hash(data: Data(path.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func isManifestValid(
        _ manifest: SilkVideoPosterFallbackCacheManifest,
        for source: SilkVideoPosterFallbackSource,
        liveDiskSize: Int64?,
        liveDiskModifiedTimestamp: Double?,
        expectedSchemaVersion: Int = SilkVideoPosterFallbackCacheManifest.currentSchemaVersion
    ) -> Bool {
        guard manifest.schemaVersion == expectedSchemaVersion else { return false }
        guard manifest.path == source.path else { return false }
        guard manifest.fileSizeBytes == source.fileSizeBytes else { return false }
        guard abs(manifest.modifiedTimestamp - source.modifiedTimestamp) < 0.001 else { return false }
        if let expectedDiskSize = manifest.diskFileSizeBytes, let liveDiskSize, expectedDiskSize != liveDiskSize {
            return false
        }
        if let expectedDiskMtime = manifest.diskModifiedTimestamp, let liveDiskModifiedTimestamp, abs(expectedDiskMtime - liveDiskModifiedTimestamp) >= 0.001 {
            return false
        }
        return true
    }

    public static func aspectFillNormalizedCropRect(imageSize: CGSize, targetAspectRatio: CGFloat) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, targetAspectRatio > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let imageAspect = imageSize.width / imageSize.height
        if abs(imageAspect - targetAspectRatio) < 0.0001 {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        if imageAspect > targetAspectRatio {
            let normW = targetAspectRatio / imageAspect
            return CGRect(x: (1.0 - normW) * 0.5, y: 0, width: normW, height: 1.0)
        } else {
            let normH = imageAspect / targetAspectRatio
            return CGRect(x: 0, y: (1.0 - normH) * 0.5, width: 1.0, height: normH)
        }
    }

    public static func effectiveThumbnailMaxPixelSize(
        imagePixelSize: CGSize,
        targetMaxDimension: Int,
        containerAspectRatio: CGFloat?
    ) -> Int {
        let clampedBase = max(64, targetMaxDimension)
        guard let containerAspectRatio,
              containerAspectRatio > 0,
              imagePixelSize.width > 0,
              imagePixelSize.height > 0 else {
            return clampedBase
        }
        let imageAspect = imagePixelSize.width / imagePixelSize.height
        if containerAspectRatio < 1.0 && imageAspect > 1.0 {
            return min(1280, max(clampedBase, Int(ceil(Double(clampedBase) * Double(imageAspect)))))
        }
        if containerAspectRatio > 1.0 && imageAspect < 1.0 {
            return min(1280, max(clampedBase, Int(ceil(Double(clampedBase) / Double(imageAspect)))))
        }
        return clampedBase
    }
}

public final class SilkVideoPosterFallbackService: @unchecked Sendable {
    public typealias URLAndOptionsResolver = @Sendable (SilkVideoPosterFallbackSource) async -> (url: URL?, streamOptions: SilkStreamOpenOptions)
    public typealias FrameExtractor = @Sendable (
        _ playablePath: String,
        _ streamOptions: SilkStreamOpenOptions,
        _ targetWidth: Int32,
        _ timeoutSeconds: Double,
        _ shouldAbort: @escaping @Sendable () -> Bool
    ) async -> (image: CGImage, timestamp: Double)?

    public static let shared = SilkVideoPosterFallbackService()
    public static let defaultMaxConcurrentExtractions = 2
    public static let defaultMaxDiskBytes: Int64 = 256 * 1024 * 1024
    public static let defaultMaxFileCount = 2000

    private let cacheDirectory: URL
    private let frameExtractor: FrameExtractor?
    private let urlAndOptionsResolver: URLAndOptionsResolver?
    private let negativeCooldownSeconds: TimeInterval
    private let extractionTimeoutOverride: Double?
    private let cooldownLock = NSLock()
    private var itemNegativeCooldowns: [String: Date] = [:]
    private var itemSourceIds: [String: String] = [:]
    private var sourceNegativeCooldowns: [String: Date] = [:]

    public init(
        cacheDirectory: URL? = nil,
        maxConcurrentExtractions: Int = SilkVideoPosterFallbackService.defaultMaxConcurrentExtractions,
        negativeCooldownSeconds: TimeInterval = 60.0,
        targetFrameWidth: Int32 = 960,
        extractionTimeoutSeconds: Double? = nil,
        maxDiskBytes: Int64 = SilkVideoPosterFallbackService.defaultMaxDiskBytes,
        maxFileCount: Int = SilkVideoPosterFallbackService.defaultMaxFileCount,
        urlAndOptionsResolver: URLAndOptionsResolver? = nil,
        frameExtractor: FrameExtractor? = nil
    ) {
        self.cacheDirectory = cacheDirectory ?? FileManager.default.temporaryDirectory
        self.negativeCooldownSeconds = max(0, negativeCooldownSeconds)
        self.extractionTimeoutOverride = extractionTimeoutSeconds
        self.urlAndOptionsResolver = urlAndOptionsResolver
        self.frameExtractor = frameExtractor
    }

    public func cachedFileURL(for source: SilkVideoPosterFallbackSource) -> URL {
        cacheDirectory.appendingPathComponent("\(SilkVideoPosterFallbackPlanner.cacheKey(forPath: source.path)).jpg")
    }

    public func manifestFileURL(for source: SilkVideoPosterFallbackSource) -> URL {
        cacheDirectory.appendingPathComponent("\(SilkVideoPosterFallbackPlanner.cacheKey(forPath: source.path)).meta.json")
    }

    private func isInCooldown(cacheKey: String, sourceId: String) -> Bool {
        cooldownLock.withLock {
            let now = Date()
            if let until = itemNegativeCooldowns[cacheKey] {
                if until > now { return true }
                itemNegativeCooldowns.removeValue(forKey: cacheKey)
                itemSourceIds.removeValue(forKey: cacheKey)
            }
            if !sourceId.isEmpty, let until = sourceNegativeCooldowns[sourceId] {
                if until > now { return true }
                sourceNegativeCooldowns.removeValue(forKey: sourceId)
            }
            return false
        }
    }

    private func recordCooldown(cacheKey: String, sourceId: String) {
        guard negativeCooldownSeconds > 0 else { return }
        cooldownLock.withLock {
            itemNegativeCooldowns[cacheKey] = Date().addingTimeInterval(negativeCooldownSeconds)
            if !sourceId.isEmpty {
                itemSourceIds[cacheKey] = sourceId
            }
        }
    }

    public func cancelPendingExtractions(excludingSourceId: String? = nil) {}

    public func cancelPendingExtractionsAndWait(excludingSourceId: String? = nil) async {}

    public func noteScrollActivity() {}

    public func resetCooldowns(forSourceId sourceId: String? = nil) {
        cooldownLock.withLock {
            guard let sourceId, !sourceId.isEmpty else {
                itemNegativeCooldowns.removeAll()
                itemSourceIds.removeAll()
                sourceNegativeCooldowns.removeAll()
                return
            }
            sourceNegativeCooldowns.removeValue(forKey: sourceId)
            let keys = itemSourceIds.compactMap { $0.value == sourceId ? $0.key : nil }
            for key in keys {
                itemNegativeCooldowns.removeValue(forKey: key)
                itemSourceIds.removeValue(forKey: key)
            }
        }
    }

    public func resolveFallbackPosterFileURL(for source: SilkVideoPosterFallbackSource) async -> URL? {
        guard !source.path.isEmpty else { return nil }
        let key = SilkVideoPosterFallbackPlanner.cacheKey(forPath: source.path)
        let imgURL = cachedFileURL(for: source)
        let metaURL = manifestFileURL(for: source)
        let fm = FileManager.default
        if fm.fileExists(atPath: imgURL.path),
           fm.fileExists(atPath: metaURL.path),
           let attrs = try? fm.attributesOfItem(atPath: imgURL.path),
           let sz = attrs[.size] as? Int64, sz > 0,
           let metaData = try? Data(contentsOf: metaURL),
           let manifest = try? JSONDecoder().decode(SilkVideoPosterFallbackCacheManifest.self, from: metaData),
           SilkVideoPosterFallbackPlanner.isManifestValid(manifest, for: source, liveDiskSize: nil, liveDiskModifiedTimestamp: nil),
           let cgSource = CGImageSourceCreateWithURL(imgURL as CFURL, nil),
           CGImageSourceGetCount(cgSource) > 0,
           let props = CGImageSourceCopyPropertiesAtIndex(cgSource, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int, w > 0,
           let h = props[kCGImagePropertyPixelHeight] as? Int, h > 0 {
            return imgURL
        }
        if isInCooldown(cacheKey: key, sourceId: source.sourceId) {
            return nil
        }
        guard let frameExtractor else {
            recordCooldown(cacheKey: key, sourceId: source.sourceId)
            return nil
        }
        let resolved = await urlAndOptionsResolver?(source) ?? (URL(fileURLWithPath: source.path), SilkStreamOpenOptions())
        guard let url = resolved.url else {
            recordCooldown(cacheKey: key, sourceId: source.sourceId)
            return nil
        }
        let path = url.isFileURL ? url.path : url.absoluteString
        let timeout = extractionTimeoutOverride ?? (url.isFileURL ? 6.0 : 15.0)
        guard let extracted = await frameExtractor(path, resolved.streamOptions, 960, timeout, { Task.isCancelled }) else {
            recordCooldown(cacheKey: key, sourceId: source.sourceId)
            return nil
        }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, extracted.image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try? (data as Data).write(to: imgURL, options: .atomic)
        let manifest = SilkVideoPosterFallbackCacheManifest(
            path: source.path,
            fileSizeBytes: source.fileSizeBytes,
            modifiedTimestamp: source.modifiedTimestamp,
            frameTimestamp: extracted.timestamp
        )
        if let metaData = try? JSONEncoder().encode(manifest) {
            try? metaData.write(to: metaURL, options: .atomic)
        }
        return imgURL
    }

    public static func fetchValidatedRemoteCGImage(
        from url: URL,
        cacheFileURL: URL? = nil,
        maxPixelSize: Int = 540,
        containerAspectRatio: CGFloat? = nil,
        options: SilkStreamOpenOptions = SilkStreamOpenOptions(),
        session: URLSession? = nil
    ) async -> CGImage? {
        if Task.isCancelled { return nil }
        let fm = FileManager.default
        if let cacheFileURL,
           fm.fileExists(atPath: cacheFileURL.path),
           let attrs = try? fm.attributesOfItem(atPath: cacheFileURL.path),
           let sz = attrs[.size] as? Int64, sz > 0,
           let cached = decodeDownsampledCGImage(at: cacheFileURL, maxPixelSize: maxPixelSize, containerAspectRatio: containerAspectRatio) {
            return cached
        }
        let activeSession = session ?? URLSession.shared
        var req = URLRequest(url: url, timeoutInterval: 10.0)
        for (k, v) in options.customHeaders {
            req.setValue(v, forHTTPHeaderField: k)
        }
        guard let (data, response) = try? await activeSession.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              !data.isEmpty,
              let src = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            return nil
        }
        if let cacheFileURL {
            try? fm.createDirectory(at: cacheFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cacheFileURL, options: .atomic)
        }
        return cgThumb
    }

    public func loadPosterCGImageWithFallback(
        posterSource: String?,
        fallbackVideo: SilkVideoPosterFallbackSource?,
        maxPixelSize: Int = 540,
        containerAspectRatio: CGFloat? = 2.0 / 3.0,
        posterCacheFileURL: URL? = nil,
        httpOptionsResolver: (@Sendable (String) async -> SilkStreamOpenOptions)? = nil,
        httpSession: URLSession? = nil
    ) async -> (image: CGImage, usedFallback: Bool)? {
        if let posterSource, !posterSource.isEmpty {
            if posterSource.hasPrefix("http://") || posterSource.hasPrefix("https://") {
                if let url = URL(string: posterSource) {
                    let opts = await httpOptionsResolver?(posterSource) ?? SilkStreamOpenOptions()
                    if let cg = await Self.fetchValidatedRemoteCGImage(
                        from: url,
                        cacheFileURL: posterCacheFileURL,
                        maxPixelSize: maxPixelSize,
                        containerAspectRatio: containerAspectRatio,
                        options: opts,
                        session: httpSession
                    ) {
                        return (cg, false)
                    }
                }
            } else if let cg = Self.decodeDownsampledCGImage(
                at: URL(fileURLWithPath: posterSource),
                maxPixelSize: maxPixelSize,
                containerAspectRatio: containerAspectRatio
            ) {
                return (cg, false)
            }
        }
        guard let fallbackVideo,
              let fb = await loadFallbackPosterCGImage(
                for: fallbackVideo,
                maxPixelSize: maxPixelSize,
                containerAspectRatio: containerAspectRatio
              ) else {
            return nil
        }
        return (fb, true)
    }

    public func loadFallbackPosterCGImage(
        for source: SilkVideoPosterFallbackSource,
        maxPixelSize: Int = 540,
        containerAspectRatio: CGFloat? = 2.0 / 3.0
    ) async -> CGImage? {
        guard let url = await resolveFallbackPosterFileURL(for: source) else { return nil }
        return Self.decodeDownsampledCGImage(at: url, maxPixelSize: maxPixelSize, containerAspectRatio: containerAspectRatio)
    }

    public func loadFallbackPosterImage(
        for source: SilkVideoPosterFallbackSource,
        maxPixelSize: Int = 540,
        containerAspectRatio: CGFloat? = 2.0 / 3.0
    ) async -> NSImage? {
        guard let cg = await loadFallbackPosterCGImage(
            for: source,
            maxPixelSize: maxPixelSize,
            containerAspectRatio: containerAspectRatio
        ) else {
            return nil
        }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    public func clearCache() {
        resetCooldowns(forSourceId: nil)
    }

    public static func decodeDownsampledCGImage(
        at fileURL: URL,
        maxPixelSize: Int,
        containerAspectRatio: CGFloat?
    ) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize),
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }
}

public enum SilkSharedURLSessions {
    private static let insecureDelegate = SilkMockInsecureTLSDelegate()

    public static let standard: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        return URLSession(configuration: config)
    }()

    public static let insecureTLS: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        return URLSession(configuration: config, delegate: insecureDelegate, delegateQueue: nil)
    }()

    public static func session(allowInsecureTLS: Bool) -> URLSession {
        allowInsecureTLS ? insecureTLS : standard
    }
}

private final class SilkMockInsecureTLSDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }
}
