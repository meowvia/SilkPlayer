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

