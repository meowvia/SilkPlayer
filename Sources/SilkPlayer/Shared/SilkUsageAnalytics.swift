import Foundation
import AppKit
#if canImport(MetricKit)
import MetricKit
#endif

public enum SilkTelemetryEventKind: String, Codable, Sendable {
    case launch
    case dailyActive = "daily_active"
    case fault
    case metrickitSummary = "metrickit_summary"
}

public enum SilkTelemetryFaultKind: String, Codable, Sendable, CaseIterable {
    case vtFallbackSW = "vt_fallback_sw"
    case demuxTimeout8s = "demux_timeout_8s"
    case hdrArbiterFallback = "hdr_arbiter_fallback"
    case playbackError = "playback_error"
}

public struct SilkRedactedMetricSummary: Codable, Sendable, Equatable {
    public let crashCount: Int
    public let hangCount: Int
    public let diskWriteExceptionCount: Int
    public let cpuExceptionCount: Int
    public let peakMemoryMB: Int?
    public let terminationCodes: [String]

    enum CodingKeys: String, CodingKey {
        case crashCount = "crash_count"
        case hangCount = "hang_count"
        case diskWriteExceptionCount = "disk_write_exception_count"
        case cpuExceptionCount = "cpu_exception_count"
        case peakMemoryMB = "peak_memory_mb"
        case terminationCodes = "termination_codes"
    }

    public init(
        crashCount: Int,
        hangCount: Int,
        diskWriteExceptionCount: Int,
        cpuExceptionCount: Int,
        peakMemoryMB: Int?,
        terminationCodes: [String]
    ) {
        self.crashCount = max(0, crashCount)
        self.hangCount = max(0, hangCount)
        self.diskWriteExceptionCount = max(0, diskWriteExceptionCount)
        self.cpuExceptionCount = max(0, cpuExceptionCount)
        self.peakMemoryMB = peakMemoryMB.map { max(0, $0) }
        self.terminationCodes = terminationCodes.map(SilkTelemetrySanitizer.sanitizeCode).filter { !$0.isEmpty }
    }
}

public struct SilkTelemetryPayload: Codable, Sendable, Equatable {
    public let installID: String
    public let version: String
    public let appVersion: String
    public let osMajor: String
    public let arch: String
    public let edr: Bool
    public let event: SilkTelemetryEventKind
    public let fault: SilkTelemetryFaultKind?
    public let metrickitSummary: SilkRedactedMetricSummary?

    enum CodingKeys: String, CodingKey {
        case installID = "install_id"
        case version
        case appVersion = "app_version"
        case osMajor = "os_major"
        case arch
        case edr
        case event
        case fault
        case metrickitSummary = "metrickit_summary"
    }
}

public enum SilkTelemetrySanitizer {
    /// Whitelist characters for MetricKit termination/signal tokens so file paths, URLs, or PII are never emitted.
    public nonisolated static func sanitizeCode(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        // Reject strings resembling filesystem paths or URLs outright.
        if trimmed.contains("/") || trimmed.contains("\\") || trimmed.contains("://") || trimmed.contains("@") {
            return "REDACTED"
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._- "))
        let filteredScalars = trimmed.unicodeScalars.filter { allowed.contains($0) }
        let normalized = String(String.UnicodeScalarView(filteredScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(normalized.prefix(32))
    }

    public nonisolated static func currentOSMajor() -> String {
        let ver = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(ver.majorVersion)"
    }

    public nonisolated static func currentArch() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    @MainActor
    public static func currentEDRCapable() -> Bool {
        NSScreen.screens.contains { $0.maximumPotentialExtendedDynamicRangeColorComponentValue > 1.0 }
    }
}

/// Sends strictly whitelisted anonymous telemetry (`install_id`, `app_version`, `os_major`, `arch`, `edr`,
/// fault enums, and redacted MetricKit counts). Zero file paths, media names, URLs, accounts, or license keys.
@MainActor
final class SilkUsageAnalytics {
    static let shared = SilkUsageAnalytics()

    // Companion Cloudflare Worker deployed on first-party hostname `analytics.silkplayer.com`.
    private let endpoint = URL(string: "https://analytics.silkplayer.com/v1/events")!
    private let installationIDKey = "silk.analytics.installationID"
    private let lastActiveDayKey = "silk.analytics.lastActiveDay"
    private let defaults = UserDefaults.standard
    private var reportedFaultsThisSession = Set<SilkTelemetryFaultKind>()
    private var isMetricSubscriberRegistered = false
    private let metricSubscriber = MetricKitBridge()

    private init() {}

    var isAnalyticsEnabled: Bool {
        defaults.object(forKey: "anonymousUsageAnalyticsEnabled") as? Bool ?? true
    }

    func installationIDIfEnabled() -> String? {
        guard isAnalyticsEnabled else { return nil }
        return getOrCreateInstallationID()
    }

    func recordLaunchIfEnabled() async {
        guard isAnalyticsEnabled else {
            await retryPendingDeletion()
            return
        }

        registerMetricKitIfNeeded()
        markTodayActive()

        let installationID = getOrCreateInstallationID()
        let appVer = currentAppVersion()
        let payload = Self.makePayload(
            installID: installationID,
            appVersion: appVer,
            osMajor: SilkTelemetrySanitizer.currentOSMajor(),
            arch: SilkTelemetrySanitizer.currentArch(),
            edr: SilkTelemetrySanitizer.currentEDRCapable(),
            event: .launch
        )
        await postPayload(payload)
    }

    /// Reports at most one anonymous daily-active ping per local calendar day so apps kept alive in the Dock
    /// or running across midnight are accurately counted in DAU without requiring a cold restart.
    func recordDailyActiveIfNeeded() async {
        guard isAnalyticsEnabled else { return }
        let todayKey = Self.localDayKey()
        guard defaults.string(forKey: lastActiveDayKey) != todayKey else { return }
        markTodayActive(todayKey)

        let installationID = getOrCreateInstallationID()
        let payload = Self.makePayload(
            installID: installationID,
            appVersion: currentAppVersion(),
            osMajor: SilkTelemetrySanitizer.currentOSMajor(),
            arch: SilkTelemetrySanitizer.currentArch(),
            edr: SilkTelemetrySanitizer.currentEDRCapable(),
            event: .dailyActive
        )
        await postPayload(payload)
    }

    private func markTodayActive(_ dayKey: String = SilkUsageAnalytics.localDayKey()) {
        defaults.set(dayKey, forKey: lastActiveDayKey)
    }

    private static func localDayKey(for date: Date = Date()) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 1970, components.month ?? 1, components.day ?? 1)
    }

    func reportFault(_ fault: SilkTelemetryFaultKind) {
        guard isAnalyticsEnabled else { return }
        guard !reportedFaultsThisSession.contains(fault) else { return }
        reportedFaultsThisSession.insert(fault)

        let installationID = getOrCreateInstallationID()
        let appVer = currentAppVersion()
        let edr = SilkTelemetrySanitizer.currentEDRCapable()
        let payload = Self.makePayload(
            installID: installationID,
            appVersion: appVer,
            osMajor: SilkTelemetrySanitizer.currentOSMajor(),
            arch: SilkTelemetrySanitizer.currentArch(),
            edr: edr,
            event: .fault,
            fault: fault
        )
        Task { [weak self] in
            await self?.postPayload(payload)
        }
    }

    func reportMetricSummary(_ summary: SilkRedactedMetricSummary) async {
        guard isAnalyticsEnabled else { return }
        let installationID = getOrCreateInstallationID()
        let payload = Self.makePayload(
            installID: installationID,
            appVersion: currentAppVersion(),
            osMajor: SilkTelemetrySanitizer.currentOSMajor(),
            arch: SilkTelemetrySanitizer.currentArch(),
            edr: SilkTelemetrySanitizer.currentEDRCapable(),
            event: .metrickitSummary,
            metrickitSummary: summary
        )
        await postPayload(payload)
    }

    func setEnabled(_ enabled: Bool) async {
        if enabled {
            registerMetricKitIfNeeded()
            return
        }
        await retryPendingDeletion()
    }

    nonisolated static func makePayload(
        installID: String,
        appVersion: String,
        osMajor: String,
        arch: String,
        edr: Bool,
        event: SilkTelemetryEventKind,
        fault: SilkTelemetryFaultKind? = nil,
        metrickitSummary: SilkRedactedMetricSummary? = nil
    ) -> SilkTelemetryPayload {
        let safeVersion = String(appVersion.prefix(32))
        let safeOS = SilkTelemetrySanitizer.sanitizeCode(osMajor)
        let safeArch = SilkTelemetrySanitizer.sanitizeCode(arch)
        return SilkTelemetryPayload(
            installID: installID,
            version: safeVersion,
            appVersion: safeVersion,
            osMajor: safeOS.isEmpty ? "macOS" : safeOS,
            arch: safeArch.isEmpty ? "unknown" : safeArch,
            edr: edr,
            event: event,
            fault: fault,
            metrickitSummary: metrickitSummary
        )
    }

    private func currentAppVersion() -> String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    }

    private func registerMetricKitIfNeeded() {
        guard !isMetricSubscriberRegistered else { return }
        isMetricSubscriberRegistered = true
        #if canImport(MetricKit)
        MXMetricManager.shared.add(metricSubscriber)
        #endif
    }

    private func postPayload(_ payload: SilkTelemetryPayload) async {
        guard let url = URL(string: "/v1/events", relativeTo: endpoint)?.absoluteURL,
              let body = try? JSONEncoder().encode(payload) else {
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        _ = await perform(request)
    }

    private func getOrCreateInstallationID() -> String {
        if let existing = defaults.string(forKey: installationIDKey), UUID(uuidString: existing) != nil {
            return existing
        }
        let identifier = UUID().uuidString.lowercased()
        defaults.set(identifier, forKey: installationIDKey)
        return identifier
    }

    private func retryPendingDeletion() async {
        guard let identifier = defaults.string(forKey: installationIDKey),
              UUID(uuidString: identifier) != nil,
              let baseURL = URL(string: "https://analytics.silkplayer.com/v1/install/"),
              let url = URL(string: identifier, relativeTo: baseURL)?.absoluteURL else {
            return
        }

        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "DELETE"
        if await perform(request) {
            defaults.removeObject(forKey: installationIDKey)
        }
    }

    @discardableResult
    private func perform(_ request: URLRequest) async -> Bool {
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse else { return false }
            return (200..<300).contains(response.statusCode)
        } catch {
            return false
        }
    }
}

private final class MetricKitBridge: NSObject {
}

#if canImport(MetricKit)
extension MetricKitBridge: MXMetricManagerSubscriber {
    func didReceive(_ payloads: [MXMetricPayload]) {
        var peakBytes: Double = 0
        for payload in payloads {
            if let memory = payload.memoryMetrics {
                let mb = memory.peakMemoryUsage.converted(to: .megabytes).value
                if mb > peakBytes { peakBytes = mb }
            }
        }
        guard peakBytes > 0 else { return }
        let summary = SilkRedactedMetricSummary(
            crashCount: 0,
            hangCount: 0,
            diskWriteExceptionCount: 0,
            cpuExceptionCount: 0,
            peakMemoryMB: Int(peakBytes.rounded()),
            terminationCodes: []
        )
        Task { @MainActor in
            await SilkUsageAnalytics.shared.reportMetricSummary(summary)
        }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        var crashes = 0
        var hangs = 0
        var diskWrites = 0
        var cpuExceptions = 0
        var codes: [String] = []

        for payload in payloads {
            if let crashDiags = payload.crashDiagnostics {
                crashes += crashDiags.count
                for diag in crashDiags.prefix(4) {
                    if let sig = diag.signal {
                        codes.append("SIG_\(sig.intValue)")
                    } else if let reason = diag.terminationReason {
                        codes.append(reason)
                    }
                }
            }
            hangs += payload.hangDiagnostics?.count ?? 0
            diskWrites += payload.diskWriteExceptionDiagnostics?.count ?? 0
            cpuExceptions += payload.cpuExceptionDiagnostics?.count ?? 0
        }

        guard (crashes + hangs + diskWrites + cpuExceptions) > 0 else { return }
        let summary = SilkRedactedMetricSummary(
            crashCount: crashes,
            hangCount: hangs,
            diskWriteExceptionCount: diskWrites,
            cpuExceptionCount: cpuExceptions,
            peakMemoryMB: nil,
            terminationCodes: Array(Set(codes)).sorted()
        )
        Task { @MainActor in
            await SilkUsageAnalytics.shared.reportMetricSummary(summary)
        }
    }
}
#endif
