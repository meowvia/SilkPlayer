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

