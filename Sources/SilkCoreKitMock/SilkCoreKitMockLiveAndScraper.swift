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

