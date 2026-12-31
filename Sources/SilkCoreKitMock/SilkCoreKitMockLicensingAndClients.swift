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
    public static var clientVersion: String { "2.6.1" }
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

