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

