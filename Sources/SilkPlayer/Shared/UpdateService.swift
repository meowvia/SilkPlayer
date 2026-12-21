import Foundation
import AppKit
import CryptoKit
import SilkCoreKit

/// Centralized Update Service for SilkPlayer (Proposal 020).
/// Prioritizes official Cloudflare Edge endpoints (`silkplayer.com`) for reliable
/// Mainland China connectivity, with automatic fallback to GitHub Releases.
@MainActor
@Observable
public final class UpdateService {
    public static let shared = UpdateService()

    public nonisolated static let officialVersionEndpoint = "https://silkplayer.com/api/version"
    public nonisolated static let officialDownloadEndpoint = "https://silkplayer.com/api/download?arch=universal"
    public nonisolated static let githubLatestAPIEndpoint = "https://api.github.com/repos/meowvia/SilkPlayer/releases/latest"

    public private(set) var isChecking: Bool = false
    public private(set) var isDownloading: Bool = false
    public private(set) var downloadProgress: Double = 0.0
    public var latestVersion: String? = nil
    public var latestDownloadURL: String? = nil
    public var latestExpectedSHA256: String? = nil
    public struct PromoCampaignConfig: Sendable, Equatable {
        public let id: String
        public let deadlineDate: Date
        public let eligibleVersions: [String]
        public let titleEN: String
        public let titleZH: String
        public let messageEN: String
        public let messageZH: String
        public let localizedTitles: [AppLanguage: String]
        public let localizedMessages: [AppLanguage: String]
        public let linkDisplayText: String
        public let linkURL: URL

        public init(
            id: String,
            deadlineDate: Date,
            eligibleVersions: [String] = [],
            titleEN: String,
            titleZH: String,
            messageEN: String,
            messageZH: String,
            localizedTitles: [AppLanguage: String] = [:],
            localizedMessages: [AppLanguage: String] = [:],
            linkDisplayText: String = "silkplayer.com",
            linkURL: URL = URL(string: "https://silkplayer.com/#pricing")!
        ) {
            self.id = id
            self.deadlineDate = deadlineDate
            self.eligibleVersions = eligibleVersions
            self.titleEN = titleEN
            self.titleZH = titleZH
            self.messageEN = messageEN
            self.messageZH = messageZH
            self.localizedTitles = localizedTitles
            self.localizedMessages = localizedMessages
            self.linkDisplayText = linkDisplayText
            self.linkURL = linkURL
        }

        public func isActive(at date: Date = Date()) -> Bool {
            date < deadlineDate
        }

        public func applies(toVersion version: String, at date: Date = Date()) -> Bool {
            guard isActive(at: date) else { return false }
            guard !eligibleVersions.isEmpty else { return true }
            return eligibleVersions.contains { UpdateService.compareVersions(version, $0) == .orderedSame }
        }

        public func localizedTitle(for language: AppLanguage = L10n.currentLanguage) -> String {
            if let explicit = localizedTitles[language], !explicit.isEmpty {
                return explicit
            }
            return (language == .zhHans || language == .zhHant) ? titleZH : titleEN
        }

        public func localizedMessage(for language: AppLanguage = L10n.currentLanguage) -> String {
            if let explicit = localizedMessages[language], !explicit.isEmpty {
                return explicit
            }
            return (language == .zhHans || language == .zhHant) ? messageZH : messageEN
        }
    }

    public var latestReleaseNotes: String? = nil
    public var latestReleaseNotesExpiresAt: Date? = nil

    public var isShowingUpdateAlert: Bool = false
    public var isShowingUpToDateAlert: Bool = false
    public var alertErrorMessage: String? = nil

    private let userDefaultsLatestVersionKey = "SilkPlayer.Update.LatestVersion"
    private let userDefaultsLatestDownloadURLKey = "SilkPlayer.Update.LatestDownloadURL"
    private let userDefaultsLatestSHA256Key = "SilkPlayer.Update.LatestSHA256"
    private let userDefaultsLatestReleaseNotesKey = "SilkPlayer.Update.LatestReleaseNotes"
    private let userDefaultsLatestReleaseNotesExpiresAtKey = "SilkPlayer.Update.LatestReleaseNotesExpiresAt"
    private let userDefaultsHasPendingUpdateKey = "SilkPlayer.Update.HasPendingUpdate"
    private let userDefaultsLastColdStartReminderKey = "SilkPlayer.Update.LastColdStartReminderDate"

    /// Set to a `PromoCampaignConfig` when running a limited-time campaign; keep `nil` between campaigns.
    public nonisolated static let activePromoCampaign: PromoCampaignConfig? = nil

    public var hasPendingUpdate: Bool = false {
        didSet {
            UserDefaults.standard.set(hasPendingUpdate, forKey: userDefaultsHasPendingUpdateKey)
        }
    }

    public var currentAppVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0.0"
    }

    public init() {
        if let savedLatest = UserDefaults.standard.string(forKey: userDefaultsLatestVersionKey) {
            self.latestVersion = savedLatest
        }
        let savedPending = UserDefaults.standard.bool(forKey: userDefaultsHasPendingUpdateKey)
        if savedPending,
           let savedLatest = self.latestVersion,
           Self.compareVersions(savedLatest, Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0.0") == .orderedDescending {
            self.hasPendingUpdate = true
        } else {
            self.hasPendingUpdate = false
            if savedPending {
                UserDefaults.standard.set(false, forKey: userDefaultsHasPendingUpdateKey)
            }
        }
        if let savedURL = UserDefaults.standard.string(forKey: userDefaultsLatestDownloadURLKey) {
            self.latestDownloadURL = savedURL
        }
        if let savedSHA = UserDefaults.standard.string(forKey: userDefaultsLatestSHA256Key) {
            self.latestExpectedSHA256 = Self.normalizeSHA256(savedSHA)
        }
        if let savedNotes = UserDefaults.standard.string(forKey: userDefaultsLatestReleaseNotesKey) {
            let savedExpiryTs = UserDefaults.standard.double(forKey: userDefaultsLatestReleaseNotesExpiresAtKey)
            if savedExpiryTs > 0 {
                let expiryDate = Date(timeIntervalSince1970: savedExpiryTs)
                if Date() < expiryDate {
                    self.latestReleaseNotes = savedNotes
                    self.latestReleaseNotesExpiresAt = expiryDate
                } else {
                    UserDefaults.standard.removeObject(forKey: userDefaultsLatestReleaseNotesKey)
                    UserDefaults.standard.removeObject(forKey: userDefaultsLatestReleaseNotesExpiresAtKey)
                }
            } else {
                self.latestReleaseNotes = savedNotes
            }
        }
    }

    // MARK: - Semantic Version Comparison
    public nonisolated static func compareVersions(_ v1: String, _ v2: String) -> ComparisonResult {
        let clean1 = v1.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        let clean2 = v2.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))

        let parts1 = clean1.split(separator: ".").compactMap { Int($0) }
        let parts2 = clean2.split(separator: ".").compactMap { Int($0) }

        let maxCount = max(parts1.count, parts2.count)
        for i in 0..<maxCount {
            let p1 = i < parts1.count ? parts1[i] : 0
            let p2 = i < parts2.count ? parts2[i] : 0
            if p1 < p2 { return .orderedAscending }
            if p1 > p2 { return .orderedDescending }
        }
        return .orderedSame
    }

    // MARK: - Cold Start Quiet Check
    public func performColdStartCheckIfNeeded() {
        guard !PlayerWindowManager.isRunningTests else { return }

        let lastReminderTime = UserDefaults.standard.double(forKey: userDefaultsLastColdStartReminderKey)
        let now = Date().timeIntervalSince1970
        let sevenDays: TimeInterval = 7 * 24 * 3600

        // If user clicked "No" within the past 7 days, enforce strict quiet period
        if lastReminderTime > 0 && (now - lastReminderTime) < sevenDays {
            checkForUpdates(silent: true) { [weak self] hasUpdate, _ in
                guard let self = self, !hasUpdate else { return }
                self.presentPromoNoticeIfNeeded()
            }
            return
        }

        checkForUpdates(silent: true) { [weak self] hasUpdate, version in
            guard let self = self else { return }
            guard hasUpdate, let version = version else {
                self.presentPromoNoticeIfNeeded()
                return
            }
            self.latestVersion = version

            // 规则：播放中绝不弹窗打扰，仅在冷启动、静态待机时弹出
            let isAnyPlaying = PlayerWindowManager.shared.sessions.contains { $0.player?.isPlaying == true }
            guard !isAnyPlaying else { return }

            self.isShowingUpdateAlert = true
            self.presentColdStartAlertModalIfNeeded(version: version)
        }
    }

    private func presentPromoNoticeIfNeeded(
        campaign: PromoCampaignConfig? = activePromoCampaign,
        now: Date = Date()
    ) {
        guard !PlayerWindowManager.isRunningTests else { return }
        guard let campaign, campaign.applies(toVersion: currentAppVersion, at: now) else { return }
        guard !SilkProLicenseEngine.shared.isProActive else { return }
        let shownKey = "SilkPlayer.Promo.\(campaign.id).NoticeShown"
        guard !UserDefaults.standard.bool(forKey: shownKey) else { return }
        guard !isShowingUpdateAlert else { return }

        let hasActiveMedia = PlayerWindowManager.shared.sessions.contains {
            ($0.player?.isPlaying == true) || ($0.player?.currentFilePath != nil)
        }
        guard !hasActiveMedia else { return }

        UserDefaults.standard.set(true, forKey: shownKey)

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = ""
        alert.informativeText = ""
        alert.accessoryView = Self.makePromoAccessoryTextView(
            title: campaign.localizedTitle(),
            message: campaign.localizedMessage(),
            linkDisplayText: campaign.linkDisplayText,
            linkURL: campaign.linkURL
        )
        alert.addButton(withTitle: L10n.localized("silk.app.ui.ok_2", defaultValue: "OK"))

        let targetWindow = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) })
        if let targetWindow = targetWindow {
            alert.beginSheetModal(for: targetWindow, completionHandler: nil)
        } else {
            _ = alert.runModal()
        }
    }

    private static func makePromoAccessoryTextView(
        title: String,
        message: String,
        linkDisplayText: String = "silkplayer.com",
        linkURL: URL = URL(string: "https://silkplayer.com/#pricing")!
    ) -> NSView {
        let width: CGFloat = 350
        let titleParagraph = NSMutableParagraphStyle()
        titleParagraph.alignment = .center
        titleParagraph.paragraphSpacing = 10

        let bodyParagraph = NSMutableParagraphStyle()
        bodyParagraph.alignment = .center
        bodyParagraph.lineSpacing = 5

        let fullText = "\(title)\n\(message)"
        let attr = NSMutableAttributedString(
            string: fullText,
            attributes: [
                .font: NSFont.systemFont(ofSize: 13.5, weight: .regular),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: bodyParagraph
            ]
        )

        let titleLen = (title as NSString).length
        attr.addAttributes([
            .font: NSFont.systemFont(ofSize: 18, weight: .bold),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: titleParagraph
        ], range: NSRange(location: 0, length: titleLen))

        let bodyStart = titleLen + 1
        if let firstBodyNewline = message.firstIndex(of: "\n") {
            let firstBodyLen = (String(message[..<firstBodyNewline]) as NSString).length
            attr.addAttribute(
                .font,
                value: NSFont.systemFont(ofSize: 13.5, weight: .semibold),
                range: NSRange(location: bodyStart, length: firstBodyLen)
            )
        }

        let nsFull = fullText as NSString
        let linkRange = nsFull.range(of: linkDisplayText)
        if linkRange.location != NSNotFound {
            attr.addAttributes([
                .link: linkURL,
                .foregroundColor: NSColor.linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ], range: linkRange)
        }

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 140))
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        textView.isAutomaticLinkDetectionEnabled = false
        textView.linkTextAttributes = [
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]
        textView.textStorage?.setAttributedString(attr)

        if let lm = textView.layoutManager, let tc = textView.textContainer {
            lm.ensureLayout(for: tc)
            let used = lm.usedRect(for: tc)
            textView.frame = NSRect(x: 0, y: 0, width: width, height: ceil(used.height) + 4)
        }
        return textView
    }

    /// Presents a native modal/sheet alert on the active playback window during cold start
    /// when the Settings window is not currently open.
    public func presentColdStartAlertModalIfNeeded(version: String) {
        guard !PlayerWindowManager.isRunningTests else { return }

        let isAnyPlaying = PlayerWindowManager.shared.sessions.contains { $0.player?.isPlaying == true }
        guard !isAnyPlaying else { return }

        // If Settings window is already visible and bound to SwiftUI alert, avoid duplicate presentation
        if let settingsWin = PlayerWindowManager.shared.settingsWindow
            ?? NSApp.windows.first(where: { $0.identifier?.rawValue == "silk.settings" }),
           settingsWin.isVisible {
            return
        }

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.localizedFormat(
            "silk.app.fmt.update_available_title",
            defaultFormat: "New version %@ is available. Update now?",
            version
        )
        alert.informativeText = formattedAlertMessage(for: version)
        alert.addButton(withTitle: L10n.localized("silk.app.ui.yes", defaultValue: "Yes"))
        alert.addButton(withTitle: L10n.localized("silk.app.ui.no", defaultValue: "No"))

        let targetWindow = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) })
        if let targetWindow = targetWindow {
            alert.beginSheetModal(for: targetWindow) { [weak self] response in
                if response == .alertFirstButtonReturn {
                    self?.userAcceptedUpdate()
                } else {
                    self?.userDeclinedUpdate()
                }
            }
        } else {
            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                self.userAcceptedUpdate()
            } else {
                self.userDeclinedUpdate()
            }
        }
    }

    // MARK: - Manual Check
    public func checkManually() {
        isChecking = true
        checkForUpdates(silent: false) { [weak self] hasUpdate, version in
            guard let self = self else { return }
            self.isChecking = false
            if hasUpdate, let version = version {
                self.latestVersion = version
                self.isShowingUpdateAlert = true
            } else {
                self.isShowingUpToDateAlert = true
            }
        }
    }

    // MARK: - Edge-First + GitHub Fallback Network Check
    public func checkForUpdates(
        silent: Bool,
        completion: @escaping @MainActor (Bool, String?) -> Void
    ) {
        let appVer = currentAppVersion

        Task(priority: .utility) { [weak self] in
            if let edgeResult = await Self.fetchFromOfficialEdge(appVersion: appVer) {
                self?.applyRemoteVersionResult(
                    remoteVersion: edgeResult.version,
                    resolvedDownloadURL: edgeResult.downloadURL,
                    expectedSHA256: edgeResult.sha256,
                    releaseNotes: edgeResult.notes,
                    notesExpiresAt: edgeResult.notesExpiresAt,
                    completion: completion
                )
                return
            }

            if let ghResult = await Self.fetchFromGitHubFallback(appVersion: appVer) {
                self?.applyRemoteVersionResult(
                    remoteVersion: ghResult.version,
                    resolvedDownloadURL: ghResult.downloadURL,
                    expectedSHA256: ghResult.sha256,
                    releaseNotes: ghResult.notes,
                    notesExpiresAt: nil,
                    completion: completion
                )
                return
            }

            completion(false, nil)
        }
    }

    /// Formats concise release notes + download guidance shown in both NSAlert and SwiftUI update dialogs.
    public func formattedAlertMessage(for version: String) -> String {
        formattedAlertMessage(for: version, campaign: Self.activePromoCampaign, now: Date())
    }

    internal func formattedAlertMessage(
        for version: String,
        campaign: PromoCampaignConfig?,
        now: Date
    ) -> String {
        let notesText = resolvedNotesText(for: version, campaign: campaign, now: now)
        let actionNote = L10n.localized("silk.app.ui.click_yes_to_download_and_install_aut_a7c682", defaultValue: "Click \"Yes\" to download and install automatically in the background.")
        if notesText.isEmpty {
            return actionNote
        }
        return "\(notesText)\n\n\(actionNote)"
    }

    private func resolvedNotesText(
        for version: String,
        campaign: PromoCampaignConfig?,
        now: Date
    ) -> String {
        if let raw = latestReleaseNotes?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            if let expiresAt = latestReleaseNotesExpiresAt, now >= expiresAt {
                latestReleaseNotes = nil
                latestReleaseNotesExpiresAt = nil
                UserDefaults.standard.removeObject(forKey: userDefaultsLatestReleaseNotesKey)
                UserDefaults.standard.removeObject(forKey: userDefaultsLatestReleaseNotesExpiresAtKey)
            } else {
                return raw
            }
        }
        let cleanVer = version.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        if let campaign, campaign.applies(toVersion: cleanVer, at: now) {
            return campaign.localizedMessage()
        }
        if cleanVer == "2.3.1" {
            return L10n.localized("silk.app.ui.what_s_new_in_2_3_1_fixed_auto_play_d_721ba6", defaultValue: """
                What's New in 2.3.1:
                • Fixed auto-play display sleep prevention and sleep assertion release on EOF/error
                • Fixed embedded MOV_TEXT (tx3g) subtitle decoding and live cue deduplication
                """)
        }
        if cleanVer == "2.3.0" {
            return L10n.localized("silk.app.ui.what_s_new_in_2_3_0_faster_startup_se_a7c5c1", defaultValue: """
                What's New in 2.3.0:
                • Faster startup, seeking, and smoother remote SMB 4K/8K playback
                • 3-tab Media Inspector and persistent Music Mode queue/progress
                • Multi-season nested series grouping and refined subtitle controls
                • Faster post-playback memory reclaim and multi-window stability
                """)
        }
        if cleanVer == "2.2.0" {
            return L10n.localized("silk.app.ui.what_s_new_in_2_2_0_media_library_now_35a4fb", defaultValue: """
                What's New in 2.2.0:
                • Media Library now scans local folders, external drives & NAS shares
                • Added optional Pro Ambient Letterbox Fill in Settings → Playback
                • Direct FFmpeg header probe for Dolby Vision & Dolby Atmos specs
                • Fullscreen right-edge hover opens Playlist; 8s network watchdog
                """)
        }
        return ""
    }

    private func applyRemoteVersionResult(
        remoteVersion: String,
        resolvedDownloadURL: String,
        expectedSHA256: String? = nil,
        releaseNotes: String?,
        notesExpiresAt: Date? = nil,
        completion: @escaping @MainActor (Bool, String?) -> Void
    ) {
        let comparison = Self.compareVersions(remoteVersion, currentAppVersion)
        if comparison == .orderedDescending {
            latestVersion = remoteVersion
            latestDownloadURL = resolvedDownloadURL
            let normalizedSHA = Self.normalizeSHA256(expectedSHA256)
            latestExpectedSHA256 = normalizedSHA
            let trimmedNotes = releaseNotes?.trimmingCharacters(in: .whitespacesAndNewlines)
            latestReleaseNotes = (trimmedNotes?.isEmpty == false) ? trimmedNotes : nil
            latestReleaseNotesExpiresAt = (latestReleaseNotes != nil) ? notesExpiresAt : nil
            hasPendingUpdate = true
            UserDefaults.standard.set(remoteVersion, forKey: userDefaultsLatestVersionKey)
            UserDefaults.standard.set(resolvedDownloadURL, forKey: userDefaultsLatestDownloadURLKey)
            if let normalizedSHA {
                UserDefaults.standard.set(normalizedSHA, forKey: userDefaultsLatestSHA256Key)
            } else {
                UserDefaults.standard.removeObject(forKey: userDefaultsLatestSHA256Key)
            }
            if let notes = latestReleaseNotes {
                UserDefaults.standard.set(notes, forKey: userDefaultsLatestReleaseNotesKey)
                if let notesExpiresAt {
                    UserDefaults.standard.set(notesExpiresAt.timeIntervalSince1970, forKey: userDefaultsLatestReleaseNotesExpiresAtKey)
                } else {
                    UserDefaults.standard.removeObject(forKey: userDefaultsLatestReleaseNotesExpiresAtKey)
                }
            } else {
                UserDefaults.standard.removeObject(forKey: userDefaultsLatestReleaseNotesKey)
                UserDefaults.standard.removeObject(forKey: userDefaultsLatestReleaseNotesExpiresAtKey)
            }
            completion(true, remoteVersion)
        } else {
            latestDownloadURL = nil
            latestExpectedSHA256 = nil
            latestReleaseNotes = nil
            latestReleaseNotesExpiresAt = nil
            hasPendingUpdate = false
            UserDefaults.standard.removeObject(forKey: userDefaultsLatestVersionKey)
            UserDefaults.standard.removeObject(forKey: userDefaultsLatestDownloadURLKey)
            UserDefaults.standard.removeObject(forKey: userDefaultsLatestSHA256Key)
            UserDefaults.standard.removeObject(forKey: userDefaultsLatestReleaseNotesKey)
            UserDefaults.standard.removeObject(forKey: userDefaultsLatestReleaseNotesExpiresAtKey)
            completion(false, nil)
        }
    }

    private nonisolated static func parseNotesExpirationDate(from json: [String: Any]) -> Date? {
        guard let raw = json["notes_expires_at"] as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = fractional.date(from: trimmed) {
            return parsed
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: trimmed)
    }

    public nonisolated static func selectLocalizedNotes(
        from json: [String: Any],
        language: AppLanguage = L10n.currentLanguage
    ) -> String? {
        let fieldPriority: [String] = switch language {
        case .en:
            ["notes_en", "notes", "notes_zh_hans", "notes_zh"]
        case .zhHans:
            ["notes_zh_hans", "notes_zh-Hans", "notes_zh_cn", "notes_zh-CN", "notes_zh", "notes", "notes_en"]
        case .zhHant:
            ["notes_zh_hant", "notes_zh-Hant", "notes_zh_tw", "notes_zh-TW", "notes_zh_hk", "notes_zh", "notes", "notes_en"]
        case .es:
            ["notes_es", "notes_es_ES", "notes_en", "notes"]
        case .fr:
            ["notes_fr", "notes_fr_FR", "notes_en", "notes"]
        case .de:
            ["notes_de", "notes_de_DE", "notes_en", "notes"]
        }
        for key in fieldPriority {
            if let candidate = json[key] as? String {
                let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return nil
    }

    private nonisolated static func compactGitHubReleaseNotes(_ rawBody: String?) -> String? {
        guard let rawBody else { return nil }
        let lines = rawBody
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                !line.isEmpty
                    && !line.hasPrefix("#")
                    && !line.hasPrefix("```")
                    && !line.hasPrefix(">")
                    && (line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• "))
            }
            .prefix(4)
            .map { line -> String in
                if line.hasPrefix("- ") || line.hasPrefix("* ") {
                    return "• " + line.dropFirst(2)
                }
                return line
            }
        guard !lines.isEmpty else { return nil }
        return lines.joined(separator: "\n")
    }

    // MARK: - SHA-256 Verification (ISSUE-038)
    public nonisolated static func normalizeSHA256(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("sha256:") {
            trimmed = String(trimmed.dropFirst("sha256:".count))
        }
        return trimmed.isEmpty ? nil : trimmed
    }

    public nonisolated static func extractSHA256(from json: [String: Any]) -> String? {
        if let direct = normalizeSHA256(json["sha256"] as? String) {
            return direct
        }
        if let assets = json["assets"] as? [String: Any],
           let universal = assets["universal"] as? [String: Any],
           let nested = normalizeSHA256(universal["sha256"] as? String) {
            return nested
        }
        return nil
    }

    public nonisolated static func computeFileSHA256(at url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        let chunkSize = 1024 * 1024
        while let data = try handle.read(upToCount: chunkSize), !data.isEmpty {
            hasher.update(data: data)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public nonisolated static func verifyFileSHA256(at url: URL, expectedHex: String?) -> Bool {
        guard let expected = normalizeSHA256(expectedHex) else {
            return true
        }
        guard let actual = try? computeFileSHA256(at: url) else {
            return false
        }
        return actual.caseInsensitiveCompare(expected) == .orderedSame
    }

    private nonisolated static func fetchFromOfficialEdge(
        appVersion: String
    ) async -> (version: String, downloadURL: String, sha256: String?, notes: String?, notesExpiresAt: Date?)? {
        guard let url = URL(string: officialVersionEndpoint) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 6.0
        request.setValue("SilkPlayer/\(appVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let installID = await SilkUsageAnalytics.shared.installationIDIfEnabled() {
            request.setValue(installID, forHTTPHeaderField: "X-Silk-Install-ID")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            let rawVer = (json["version"] as? String) ?? (json["tag"] as? String)
            guard let rawVer else { return nil }
            let cleanVer = rawVer.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            guard !cleanVer.isEmpty else { return nil }
            let notes = selectLocalizedNotes(from: json)
            let notesExpiresAt = parseNotesExpirationDate(from: json)
            let sha256 = extractSHA256(from: json)
            return (cleanVer, updaterDownloadURLString(), sha256, notes, notesExpiresAt)
        } catch {
            return nil
        }
    }

    public nonisolated static func updaterDownloadURLString(base: String = officialDownloadEndpoint) -> String {
        guard var components = URLComponents(string: base) else { return base }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "source" }
        items.append(URLQueryItem(name: "source", value: "updater"))
        components.queryItems = items
        return components.url?.absoluteString ?? base
    }

    private nonisolated static func fetchFromGitHubFallback(
        appVersion: String
    ) async -> (version: String, downloadURL: String, sha256: String?, notes: String?)? {
        guard let url = URL(string: githubLatestAPIEndpoint) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8.0
        request.setValue("SilkPlayer/\(appVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rawTagName = json["tag_name"] as? String else {
                return nil
            }
            let cleanVer = rawTagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            guard !cleanVer.isEmpty else { return nil }
            let assets = json["assets"] as? [[String: Any]]
            let ghURL = resolveDownloadURLString(version: cleanVer, assets: assets)
            let assetDigest = assets?.first(where: {
                ($0["browser_download_url"] as? String) == ghURL
            })?["digest"] as? String
            // Prefer official Cloudflare Edge download mirror so Mainland China users don't stall on GitHub CDN
            _ = ghURL
            let notes = compactGitHubReleaseNotes(json["body"] as? String)
            return (cleanVer, updaterDownloadURLString(), normalizeSHA256(assetDigest), notes)
        } catch {
            return nil
        }
    }

    public nonisolated static func resolveDownloadURLString(
        version: String,
        assets: [[String: Any]]? = nil,
        preferredArch: String? = nil
    ) -> String {
        let resolvedArch: String = {
            if let preferredArch { return preferredArch }
            #if arch(arm64)
            return "arm64"
            #else
            return "x86_64"
            #endif
        }()

        let candidateNames = [
            "SilkPlayer-\(version)-universal.dmg",
            "SilkPlayer-\(version).dmg",
            "SilkPlayer-\(version)-\(resolvedArch).dmg"
        ]

        if let assets {
            for candidate in candidateNames {
                if let match = assets.first(where: { ($0["name"] as? String) == candidate }),
                   let downloadURL = match["browser_download_url"] as? String,
                   !downloadURL.isEmpty {
                    return downloadURL
                }
            }
            if let universalDMG = assets.first(where: {
                guard let name = $0["name"] as? String else { return false }
                return name.hasSuffix(".dmg") && name.localizedCaseInsensitiveContains("universal")
            }), let downloadURL = universalDMG["browser_download_url"] as? String, !downloadURL.isEmpty {
                return downloadURL
            }
        }

        return "https://github.com/meowvia/SilkPlayer/releases/download/\(version)/SilkPlayer-\(version)-universal.dmg"
    }

    // MARK: - User Decisions
    public func userDeclinedUpdate() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: userDefaultsLastColdStartReminderKey)
        isShowingUpdateAlert = false
    }

    public func userAcceptedUpdate() {
        isShowingUpdateAlert = false
        guard let version = latestVersion else { return }
        downloadAndInstall(version: version)
    }

    // MARK: - In-Place Lossless Overwrite Installer (Edge-First + GitHub Fallback)
    public func downloadAndInstall(version: String) {
        isDownloading = true
        downloadProgress = 0.05

        let primaryURLString: String
        if let cachedURL = latestDownloadURL,
           !cachedURL.isEmpty,
           latestVersion == version {
            primaryURLString = cachedURL.contains("silkplayer.com/api/download")
                ? Self.updaterDownloadURLString(base: cachedURL)
                : cachedURL
        } else {
            primaryURLString = Self.updaterDownloadURLString()
        }
        let fallbackGitHubURLString = Self.resolveDownloadURLString(version: version)

        var candidateURLs: [URL] = []
        if let primaryURL = URL(string: primaryURLString) {
            candidateURLs.append(primaryURL)
        }
        if fallbackGitHubURLString != primaryURLString, let fallbackURL = URL(string: fallbackGitHubURLString) {
            candidateURLs.append(fallbackURL)
        }

        guard !candidateURLs.isEmpty else {
            isDownloading = false
            alertErrorMessage = L10n.localized("silk.app.ui.invalid_download_url", defaultValue: "Invalid download URL")
            return
        }

        let targetDMG = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkPlayer-\(version)-universal.dmg")
        let expectedSHA256 = (latestVersion == version) ? latestExpectedSHA256 : nil

        Task(priority: .userInitiated) { [weak self] in
            var lastError: Error? = nil

            for candidateURL in candidateURLs {
                do {
                    let (tempLocalURL, response) = try await URLSession.shared.download(from: candidateURL)
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        throw URLError(.badServerResponse)
                    }
                    try? FileManager.default.removeItem(at: targetDMG)
                    try FileManager.default.moveItem(at: tempLocalURL, to: targetDMG)

                    let verified = await Task.detached(priority: .userInitiated) {
                        Self.verifyFileSHA256(at: targetDMG, expectedHex: expectedSHA256)
                    }.value
                    if !verified {
                        try? FileManager.default.removeItem(at: targetDMG)
                        guard let self = self else { return }
                        self.isDownloading = false
                        self.downloadProgress = 0.0
                        self.alertErrorMessage = L10n.localized(
                            "silk.app.ui.update_sha256_mismatch",
                            defaultValue: "Update verification failed: the downloaded file checksum does not match. The file has been deleted for safety."
                        )
                        return
                    }

                    guard let self = self else { return }
                    self.downloadProgress = 1.0
                    self.launchInPlaceUpdateScript(dmgPath: targetDMG.path)
                    return
                } catch {
                    lastError = error
                }
            }

            guard let self = self else { return }
            self.isDownloading = false
            let message = lastError?.localizedDescription ?? L10n.localized("silk.app.fmt.unknown_error", defaultValue: "Unknown error")
            self.alertErrorMessage = L10n.localizedFormat("silk.app.fmt.download_failed", defaultFormat: "Download failed: %@", message)
        }
    }

    /// Spawns a background shell script to replace /Applications/SilkPlayer.app cleanly
    /// and relaunch, completely preserving all user Library data and preferences.
    private func launchInPlaceUpdateScript(dmgPath: String) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let scriptPath = "/tmp/silkplayer_inplace_updater.sh"
        let script = """
        #!/bin/bash
        set -e
        PID=\(pid)
        DMG="\(dmgPath)"
        APP_PATH="/Applications/SilkPlayer.app"

        # Wait for host process to quit cleanly
        while kill -0 $PID 2>/dev/null; do
            sleep 0.2
        done

        MOUNT_DIR=$(mktemp -d /tmp/silkplayer_mount_XXXXXX)
        hdiutil attach "$DMG" -mountpoint "$MOUNT_DIR" -nobrowse -quiet

        if [ -d "$MOUNT_DIR/SilkPlayer.app" ]; then
            rm -rf "$APP_PATH"
            cp -R "$MOUNT_DIR/SilkPlayer.app" "$APP_PATH"
            xattr -rd com.apple.quarantine "$APP_PATH" 2>/dev/null || true
        fi

        hdiutil detach "$MOUNT_DIR" -quiet || true
        rm -rf "$MOUNT_DIR"
        rm -f "$DMG"

        open "$APP_PATH"
        rm -f "$0"
        """

        try? script.write(toFile: scriptPath, atomically: true, encoding: .utf8)
        _ = try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptPath)

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/bash")
        task.arguments = [scriptPath]
        try? task.run()

        NSApp?.terminate(nil)
    }
}
