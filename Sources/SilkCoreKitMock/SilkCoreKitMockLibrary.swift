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

