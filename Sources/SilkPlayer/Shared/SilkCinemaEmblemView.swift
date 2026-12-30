import SwiftUI
import CoreGraphics
import SilkCoreKit

public enum SilkCinemaEmblemScale: Sendable {
    case hud
    case compact
    case detail
    case ceremonyCompact
    case ceremony

    public var height: CGFloat {
        switch self {
        case .hud: return 16
        case .compact: return 22
        case .detail: return 26
        case .ceremonyCompact: return 28
        case .ceremony: return 36
        }
    }

    public var dividerHeight: CGFloat {
        switch self {
        case .hud: return 10
        case .compact: return 13
        case .detail: return 16
        case .ceremonyCompact: return 18
        case .ceremony: return 22
        }
    }
}

public enum SilkCinemaEmblemAppearance: Sendable {
    case opticalDark
    case etchedLight
}

public enum SilkCinemaSpecBadge: Hashable, Sendable {
    case dynamicVision(subtitle: String, title: String, isActive: Bool)
    case spatialAudio(title: String, subtitle: String, isActive: Bool)
    case resolution(primary: String, upper: String?, lower: String?)
    case hdr(label: String, tierText: String?, hasPlus: Bool)
    case losslessAudio(codec: String, subtitle: String?)
    case hardwareDirect(isActive: Bool)
    case liveBroadcast(fpsText: String?)
    case technicalTag(String)

    public var isTechnicalTag: Bool {
        if case .technicalTag = self {
            return true
        }
        return false
    }
}

public enum SilkCinemaBadgeParser {
    public struct DetailSpecResult: Equatable, Sendable {
        public let emblems: [SilkCinemaSpecBadge]
        public let tailMetadata: [String]
    }

    private static let containerExtensions: Set<String> = [
        "MKV", "MP4", "MOV", "M4V", "AVI", "TS", "M2TS", "MTS", "ISO", "BDMV", "WEBM", "FLV", "WMV"
    ]

    public nonisolated static func parseDetailBadges(_ rawTags: [String]) -> DetailSpecResult {
        var resolved: [(priority: Int, badge: SilkCinemaSpecBadge)] = []
        var tail: [String] = []
        var seenBadges = Set<SilkCinemaSpecBadge>()
        var seenTail = Set<String>()

        for raw in rawTags {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let upper = trimmed.uppercased()

            if isFileSizeTag(upper) || containerExtensions.contains(upper) {
                if seenTail.insert(trimmed).inserted {
                    tail.append(trimmed)
                }
                continue
            }

            let entry = classifyTag(trimmed, upper: upper)
            if seenBadges.insert(entry.badge).inserted {
                resolved.append(entry)
            }
        }

        let ordered = resolved
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.priority != rhs.element.priority {
                    return lhs.element.priority < rhs.element.priority
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element.badge)

        return DetailSpecResult(emblems: ordered, tailMetadata: tail)
    }

    public nonisolated static func isFileSizeTag(_ upper: String) -> Bool {
        let pattern = #"^\d+(?:\.\d+)?\s*(?:B|KB|MB|GB|TB|KIB|MIB|GIB|TIB)$"#
        return upper.range(of: pattern, options: .regularExpression) != nil
    }

    public nonisolated static func resolutionBadge(width: Int, height: Int) -> SilkCinemaSpecBadge? {
        guard width > 0 && height > 0 else { return nil }
        let maxDim = max(width, height)
        let minDim = min(width, height)
        if maxDim >= 7200 || minDim >= 4000 {
            return .resolution(primary: "8K", upper: "ULTRA", lower: "HD")
        } else if maxDim >= 3600 || minDim >= 2000 {
            return .resolution(primary: "4K", upper: "ULTRA", lower: "HD")
        } else if maxDim >= 2400 || minDim >= 1350 {
            return .resolution(primary: "2K", upper: "QHD", lower: nil)
        } else if maxDim >= 1800 || minDim >= 960 {
            return .resolution(primary: "1080p", upper: "FULL", lower: "HD")
        } else if maxDim >= 1200 || minDim >= 680 {
            return .resolution(primary: "720p", upper: "HD", lower: nil)
        } else if maxDim >= 600 || minDim >= 360 {
            return .resolution(primary: "SD", upper: nil, lower: nil)
        }
        return nil
    }

    public nonisolated static func hdrBadge(
        isDolbyVision: Bool,
        isHDRContent: Bool,
        hdrFormatString: String,
        isHardwareDynamicVisionActive: Bool,
        telemetryDynamicRange: String = "",
        colorTransfer: String = ""
    ) -> SilkCinemaSpecBadge? {
        let combinedUpper = (hdrFormatString + " " + telemetryDynamicRange).uppercased()
        if isDolbyVision || combinedUpper.contains("DOLBY VISION") || combinedUpper.contains("DOVI") || combinedUpper == "DV" || combinedUpper.contains(" DV") {
            let subtitle: String
            if combinedUpper.contains("P7") && combinedUpper.contains("8.1") {
                subtitle = "P7→8.1"
            } else {
                subtitle = "DYNAMIC"
            }
            return .dynamicVision(subtitle: subtitle, title: "VISION", isActive: isHardwareDynamicVisionActive)
        }
        if combinedUpper.contains("HDR10+") || combinedUpper.contains("HDR10 PLUS") {
            return .hdr(label: "HDR", tierText: "10", hasPlus: true)
        }
        if combinedUpper.contains("HDR VIVID") || combinedUpper.contains("VIVID") {
            return .hdr(label: "HDR", tierText: "VIVID", hasPlus: false)
        }
        if combinedUpper.contains("HDR10") || combinedUpper.contains("PQ") || colorTransfer.uppercased().contains("2084") {
            return .hdr(label: "HDR", tierText: "10", hasPlus: false)
        }
        if combinedUpper.contains("HLG") || colorTransfer.uppercased().contains("B67") {
            return .hdr(label: "HLG", tierText: nil, hasPlus: false)
        }
        if isHDRContent {
            return .hdr(label: "HDR", tierText: nil, hasPlus: false)
        }
        return nil
    }

    public nonisolated static func buildMacPlaybackCeremonyEmblems(
        videoWidth: Int,
        videoHeight: Int,
        isDolbyVision: Bool,
        isHDRContent: Bool,
        hdrFormatString: String,
        isHardwareDynamicVisionActive: Bool,
        isSpatialAudioEnabled: Bool,
        isLiveStream: Bool,
        isAudioOnly: Bool,
        videoCodec: String,
        activeAudioCodec: String,
        telemetry: SilkMediaTelemetrySnapshot
    ) -> [SilkCinemaSpecBadge] {
        if isLiveStream {
            let fps = telemetry.videoExactFps > 1 ? "\(Int(telemetry.videoExactFps.rounded()))FPS" : nil
            return [.liveBroadcast(fpsText: fps)]
        }

        let audioUpper = (telemetry.audioCodecDescription + " " + activeAudioCodec).uppercased()

        if isAudioOnly {
            let rateText: String? = telemetry.audioSampleRateHz > 0
                ? formatSampleRateSubtitle(sampleRateHz: telemetry.audioSampleRateHz, sampleFormat: telemetry.audioSampleFormat)
                : nil
            if let codec = detectLosslessCodec(from: audioUpper) {
                return [.losslessAudio(codec: codec, subtitle: rateText ?? "LOSSLESS")]
            }
            let display = activeAudioCodec.trimmingCharacters(in: .whitespacesAndNewlines)
            if !display.isEmpty && display != "-" && display != "Unknown" {
                return [.technicalTag(display.uppercased())]
            }
            return []
        }

        var emblems: [SilkCinemaSpecBadge] = []

        if let dynamicBadge = hdrBadge(
            isDolbyVision: isDolbyVision,
            isHDRContent: isHDRContent,
            hdrFormatString: hdrFormatString,
            isHardwareDynamicVisionActive: isHardwareDynamicVisionActive,
            telemetryDynamicRange: telemetry.colorDynamicRange,
            colorTransfer: telemetry.colorTransfer
        ) {
            emblems.append(dynamicBadge)
        }

        if audioUpper.contains("ATMOS") || (isSpatialAudioEnabled && (audioUpper.contains("EAC3") || audioUpper.contains("E-AC-3") || audioUpper.contains("TRUEHD")) && telemetry.audioChannelLayout.contains("7.1")) {
            emblems.append(.spatialAudio(title: "ATMOS", subtitle: "SPATIAL AUDIO", isActive: isSpatialAudioEnabled))
        } else if audioUpper.contains("DTS:X") || audioUpper.contains("DTS-X") {
            emblems.append(.spatialAudio(title: "DTS:X", subtitle: "IMMERSIVE", isActive: isSpatialAudioEnabled))
        } else if let lossless = detectLosslessCodec(from: audioUpper) {
            emblems.append(.losslessAudio(codec: lossless, subtitle: telemetry.audioChannelLayout.isEmpty ? "LOSSLESS" : telemetry.audioChannelLayout))
        }

        let isDV = isDolbyVision || telemetry.colorDynamicRange.uppercased().contains("DOLBY VISION") || telemetry.colorDynamicRange.uppercased().contains("DOVI")
        let isHighRes = max(videoWidth, videoHeight) >= 3600 || min(videoWidth, videoHeight) >= 2000
        if let resBadge = resolutionBadge(width: videoWidth, height: videoHeight) {
            if emblems.isEmpty || (emblems.count < 3 && (isHighRes || !isDV)) {
                emblems.insert(resBadge, at: 0)
            }
        }

        if emblems.count < 3 && (isHardwareDynamicVisionActive || telemetry.isHardwareDecoding) {
            emblems.append(.hardwareDirect(isActive: true))
        }

        if emblems.isEmpty {
            let shortCodec = simplifyShortCodec(videoCodec)
            if !shortCodec.isEmpty && shortCodec != "-" && shortCodec != "Unknown" {
                emblems.append(.technicalTag(shortCodec))
            }
        }

        return Array(emblems.prefix(3))
    }

    public nonisolated static func buildMacInspectorBadges(
        videoWidth: Int,
        videoHeight: Int,
        isDolbyVision: Bool,
        isHDRContent: Bool,
        hdrFormatString: String,
        isHardwareDynamicVisionActive: Bool,
        isSpatialAudioEnabled: Bool,
        isLiveStream: Bool,
        isAudioOnly: Bool,
        videoCodec: String,
        activeAudioCodec: String,
        telemetry: SilkMediaTelemetrySnapshot
    ) -> [SilkCinemaSpecBadge] {
        var badges: [SilkCinemaSpecBadge] = []

        if isLiveStream {
            let fps = telemetry.videoExactFps > 1 ? "\(Int(telemetry.videoExactFps.rounded()))FPS" : nil
            badges.append(.liveBroadcast(fpsText: fps))
        }

        let audioUpper = (telemetry.audioCodecDescription + " " + activeAudioCodec).uppercased()

        if isAudioOnly {
            if let lossless = detectLosslessCodec(from: audioUpper) {
                let sub = telemetry.audioSampleRateHz > 0
                    ? formatSampleRateSubtitle(sampleRateHz: telemetry.audioSampleRateHz, sampleFormat: telemetry.audioSampleFormat)
                    : nil
                badges.append(.losslessAudio(codec: lossless, subtitle: sub))
            } else {
                let cleanAudio = activeAudioCodec.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleanAudio.isEmpty && cleanAudio != "-" {
                    badges.append(.technicalTag(cleanAudio.uppercased()))
                }
            }
            if telemetry.audioSampleRateHz > 0 {
                badges.append(.technicalTag("\(telemetry.audioSampleRateHz / 1000) kHz"))
            }
            return badges
        }

        if let res = resolutionBadge(width: videoWidth, height: videoHeight) {
            badges.append(res)
        }

        if let dr = hdrBadge(
            isDolbyVision: isDolbyVision,
            isHDRContent: isHDRContent,
            hdrFormatString: hdrFormatString,
            isHardwareDynamicVisionActive: isHardwareDynamicVisionActive,
            telemetryDynamicRange: telemetry.colorDynamicRange,
            colorTransfer: telemetry.colorTransfer
        ) {
            badges.append(dr)
        }

        if audioUpper.contains("ATMOS") {
            badges.append(.spatialAudio(title: "ATMOS", subtitle: "SPATIAL AUDIO", isActive: isSpatialAudioEnabled))
        } else if audioUpper.contains("DTS:X") || audioUpper.contains("DTS-X") {
            badges.append(.spatialAudio(title: "DTS:X", subtitle: "IMMERSIVE", isActive: isSpatialAudioEnabled))
        } else if let lossless = detectLosslessCodec(from: audioUpper) {
            badges.append(.losslessAudio(codec: lossless, subtitle: nil))
        }

        let rawVideoCodec = telemetry.videoCodecDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = (!rawVideoCodec.isEmpty && rawVideoCodec != "-") ? rawVideoCodec : videoCodec
        let normalizedCodec = simplifyShortCodec(candidate)
        if !normalizedCodec.isEmpty && normalizedCodec != "-" && normalizedCodec != "Unknown" {
            badges.append(.technicalTag(normalizedCodec))
        }

        if telemetry.isHardwareDecoding {
            badges.append(.hardwareDirect(isActive: true))
        }

        return badges
    }

    public nonisolated static func hudDRBadge(
        effectiveHDRLabel: String?,
        isDolbyVision: Bool,
        isHardwareDynamicVisionActive: Bool
    ) -> SilkCinemaSpecBadge? {
        guard let raw = effectiveHDRLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return hdrBadge(
            isDolbyVision: isDolbyVision,
            isHDRContent: true,
            hdrFormatString: raw,
            isHardwareDynamicVisionActive: isHardwareDynamicVisionActive
        )
    }

    public nonisolated static func simplifyShortCodec(_ raw: String) -> String {
        let upper = raw.uppercased()
        if upper.contains("HEVC") || upper.contains("H.265") || upper.contains("H265") || upper.contains("X265") { return "HEVC" }
        if upper.contains("AV1") { return "AV1" }
        if upper.contains("H.264") || upper.contains("H264") || upper.contains("AVC") || upper.contains("X264") { return "H.264" }
        if upper.contains("VP9") { return "VP9" }
        if upper.contains("PRORES") { return "ProRes" }
        return raw.components(separatedBy: " ").first ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func classifyTag(_ raw: String, upper: String) -> (priority: Int, badge: SilkCinemaSpecBadge) {
        if upper == "8K" || upper == "4320P" {
            return (10, .resolution(primary: "8K", upper: "ULTRA", lower: "HD"))
        }
        if upper == "4K" || upper == "2160P" || upper == "UHD" || upper == "4K UHD" {
            return (10, .resolution(primary: "4K", upper: "ULTRA", lower: "HD"))
        }
        if upper == "2K" || upper == "1440P" || upper == "2K QHD" {
            return (10, .resolution(primary: "2K", upper: "QHD", lower: nil))
        }
        if upper == "1080P" || upper == "1080I" || upper == "FHD" || upper == "1080P HD" {
            return (10, .resolution(primary: "1080p", upper: "FULL", lower: "HD"))
        }
        if upper == "720P" || upper == "720P HD" {
            return (10, .resolution(primary: "720p", upper: "HD", lower: nil))
        }
        if upper == "480P" || upper == "SD" {
            return (10, .resolution(primary: "SD", upper: nil, lower: nil))
        }

        if upper.contains("DOLBY VISION") || upper == "DV" || upper == "DOVI" {
            return (20, .dynamicVision(subtitle: "DYNAMIC", title: "VISION", isActive: true))
        }
        if upper.contains("HDR10+") || upper.contains("HDR10 PLUS") {
            return (22, .hdr(label: "HDR", tierText: "10", hasPlus: true))
        }
        if upper.contains("HDR VIVID") {
            return (23, .hdr(label: "HDR", tierText: "VIVID", hasPlus: false))
        }
        if upper.contains("HDR10") {
            return (24, .hdr(label: "HDR", tierText: "10", hasPlus: false))
        }
        if upper == "HDR" {
            return (25, .hdr(label: "HDR", tierText: nil, hasPlus: false))
        }
        if upper == "HLG" {
            return (26, .hdr(label: "HLG", tierText: nil, hasPlus: false))
        }

        if upper.contains("ATMOS") {
            return (30, .spatialAudio(title: "ATMOS", subtitle: "SPATIAL AUDIO", isActive: true))
        }
        if upper.contains("DTS:X") || upper.contains("DTS-X") {
            return (31, .spatialAudio(title: "DTS:X", subtitle: "IMMERSIVE", isActive: true))
        }
        if upper.contains("SPATIAL") {
            return (32, .spatialAudio(title: "SPATIAL", subtitle: "AUDIO", isActive: true))
        }

        if upper.contains("TRUEHD") {
            return (40, .losslessAudio(codec: "TRUEHD", subtitle: "MASTER AUDIO"))
        }
        if upper.contains("DTS-HD") || upper.contains("DTS HD") {
            return (41, .losslessAudio(codec: "DTS-HD", subtitle: "MASTER AUDIO"))
        }
        if upper == "FLAC" || upper == "ALAC" || upper == "WAV" || upper == "APE" || upper == "LPCM" || upper.hasPrefix("DSD") {
            return (42, .losslessAudio(codec: upper, subtitle: "LOSSLESS"))
        }

        if upper == "HW" || upper == "DIRECT" || upper == "PASSTHROUGH" {
            return (50, .hardwareDirect(isActive: true))
        }

        if upper.contains("HEVC") || upper.contains("H.265") || upper.contains("H265") || upper == "X265" {
            return (60, .technicalTag("HEVC"))
        }
        if upper.contains("AV1") {
            return (61, .technicalTag("AV1"))
        }
        if upper.contains("H.264") || upper.contains("H264") || upper == "AVC" || upper == "X264" {
            return (62, .technicalTag("H.264"))
        }
        if upper.contains("VP9") {
            return (63, .technicalTag("VP9"))
        }
        if upper.contains("PRORES") {
            return (64, .technicalTag("ProRes"))
        }
        return (70, .technicalTag(raw))
    }

    nonisolated private static func detectLosslessCodec(from upper: String) -> String? {
        if upper.contains("TRUEHD") { return "TRUEHD" }
        if upper.contains("DTS-HD") || upper.contains("DTS HD") { return "DTS-HD" }
        if upper.contains("FLAC") { return "FLAC" }
        if upper.contains("ALAC") { return "ALAC" }
        if upper.contains("DSD") { return "DSD" }
        if upper.contains("WAVPACK") { return "WAVPACK" }
        if upper.contains("APE") { return "APE" }
        if upper.contains("PCM") || upper.contains("LPCM") { return "LPCM" }
        if upper.contains("WAV") { return "WAV" }
        return nil
    }

    nonisolated private static func formatSampleRateSubtitle(sampleRateHz: Int, sampleFormat: String) -> String {
        let khz = Double(sampleRateHz) / 1000.0
        let rateStr = khz.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f kHz", khz)
            : String(format: "%.1f kHz", khz)
        let fmtUpper = sampleFormat.uppercased()
        let bitStr: String?
        if fmtUpper.contains("24") || fmtUpper.contains("S32") {
            bitStr = "24-BIT"
        } else if fmtUpper.contains("32") || fmtUpper.contains("FLT") {
            bitStr = "32-BIT"
        } else if fmtUpper.contains("16") {
            bitStr = "16-BIT"
        } else {
            bitStr = nil
        }
        if let bitStr {
            return "\(bitStr) / \(rateStr)"
        }
        return rateStr
    }
}

@MainActor
public struct SilkCinemaEmblemView: View {
    public let badge: SilkCinemaSpecBadge
    public var scale: SilkCinemaEmblemScale = .detail
    public var appearance: SilkCinemaEmblemAppearance = .opticalDark

    public init(
        badge: SilkCinemaSpecBadge,
        scale: SilkCinemaEmblemScale = .detail,
        appearance: SilkCinemaEmblemAppearance = .opticalDark
    ) {
        self.badge = badge
        self.scale = scale
        self.appearance = appearance
    }

    private var palette: SilkCinemaPalette {
        appearance == .etchedLight ? .light : .dark
    }

    private var h: CGFloat { scale.height }

    private var isCeremonyScale: Bool {
        scale == .ceremony || scale == .ceremonyCompact
    }

    private var isCompactLike: Bool {
        scale == .hud || scale == .compact
    }

    public var body: some View {
        Group {
            switch badge {
            case let .dynamicVision(subtitle, title, isActive):
                dynamicVisionLockup(subtitle: subtitle, title: title, isActive: isActive)
            case let .spatialAudio(title, subtitle, isActive):
                spatialAtmosLockup(title: title, subtitle: subtitle, isActive: isActive)
            case let .resolution(primary, upper, lower):
                resolutionLockup(primary: primary, upper: upper, lower: lower)
            case let .hdr(label, tierText, hasPlus):
                hdrLockup(label: label, tierText: tierText, hasPlus: hasPlus)
            case let .losslessAudio(codec, subtitle):
                losslessLockup(codec: codec, subtitle: subtitle)
            case let .hardwareDirect(isActive):
                hardwareDirectLockup(isActive: isActive)
            case let .liveBroadcast(fpsText):
                liveBroadcastLockup(fpsText: fpsText)
            case let .technicalTag(text):
                technicalTagLabel(text)
            }
        }
        .frame(height: scale.height, alignment: .center)
    }

    // MARK: - 1. Dynamic Vision (Optical Aperture)

    private func dynamicVisionLockup(subtitle: String, title: String, isActive: Bool) -> some View {
        let ratio = h / 56.0
        let axisColor = isActive ? palette.gold : palette.stopB.opacity(0.65)
        if scale == .hud {
            return AnyView(
                HStack(alignment: .center, spacing: 4) {
                    OpticalApertureGlyph(
                        silverGradient: palette.silverGradient,
                        axisColor: axisColor,
                        isActive: isActive,
                        stopA: palette.stopA
                    )
                    .frame(width: 16, height: 11.5)
                    Text("DV")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(isActive ? palette.gold : palette.stopA)
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: true)
            )
        }
        return AnyView(
            VStack(alignment: .leading, spacing: 2.5 * ratio) {
                HStack(alignment: .center, spacing: max(5, 11 * ratio)) {
                    OpticalApertureGlyph(
                        silverGradient: palette.silverGradient,
                        axisColor: axisColor,
                        isActive: isActive,
                        stopA: palette.stopA
                    )
                    .frame(width: 48 * ratio, height: 34 * ratio)

                    VStack(alignment: .leading, spacing: 1.0 * ratio) {
                        if !isCompactLike {
                            Text(subtitle)
                                .font(.system(size: max(6.5, 9.2 * ratio), weight: .semibold))
                                .tracking(max(1.2, 3.8 * ratio))
                                .foregroundStyle(palette.muted)
                        }
                        Text(title)
                            .font(.system(size: max(10, 23 * ratio), weight: .medium))
                            .tracking(max(1.8, 5.2 * ratio))
                            .foregroundStyle(palette.silverGradient)
                    }
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
                if isCeremonyScale {
                    Rectangle()
                        .fill(palette.ruleGradient)
                        .frame(height: max(0.7, 0.9 * ratio))
                        .padding(.leading, 59 * ratio)
                }
            }
            .fixedSize(horizontal: true, vertical: true)
            .shadow(color: appearance == .opticalDark ? .black.opacity(0.42) : .clear, radius: 3, y: 1)
        )
    }

    // MARK: - 2. Spatial Atmos (Triple Acoustic Dome)

    private func spatialAtmosLockup(title: String, subtitle: String, isActive: Bool) -> some View {
        let ratio = h / 56.0
        let showSub = !isCompactLike
        let domeHeight: CGFloat = isCompactLike ? 18 : (scale == .detail ? 15 : 22)
        let stackSpacing: CGFloat = isCeremonyScale ? 1.5 : 0.6
        return VStack(alignment: .center, spacing: stackSpacing * ratio) {
            SpatialDomeGlyph(
                silverGradient: palette.silverGradient,
                stopA: palette.stopA,
                accent: isActive ? palette.cyan : palette.stopB.opacity(0.6)
            )
            .frame(width: (isCompactLike ? 96 : 138) * ratio, height: domeHeight * ratio)

            Text(title)
                .font(.system(size: max(9.5, 20 * ratio), weight: .medium))
                .tracking((isCompactLike ? 3.0 : 5.4) * ratio)
                .foregroundStyle(palette.silverGradient)
                .lineLimit(1)

            if showSub {
                Text(subtitle)
                    .font(.system(size: max(6.5, 7.6 * ratio), weight: .semibold))
                    .tracking(2.0 * ratio)
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .shadow(color: appearance == .opticalDark ? .black.opacity(0.42) : .clear, radius: 3, y: 1)
    }

    // MARK: - 3. Resolution (Custom Chamfered 4K / 8K Glyph)

    private func resolutionLockup(primary: String, upper: String?, lower: String?) -> some View {
        let ratio = h / 56.0
        let isCustom4K = primary == "4K"
        if scale == .hud {
            return AnyView(
                HStack(alignment: .center, spacing: 3) {
                    if isCustom4K {
                        Chamfered4KGlyph()
                            .fill(palette.silverGradient, style: FillStyle(eoFill: true))
                            .frame(width: 24, height: 11)
                    } else {
                        Text(primary)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .tracking(0.3)
                            .foregroundStyle(palette.silverGradient)
                            .lineLimit(1)
                    }
                }
                .fixedSize(horizontal: true, vertical: true)
            )
        }
        return AnyView(
            VStack(alignment: .leading, spacing: 2.5 * ratio) {
                HStack(alignment: .center, spacing: max(4, 8 * ratio)) {
                    if isCustom4K {
                        Chamfered4KGlyph()
                            .fill(palette.silverGradient, style: FillStyle(eoFill: true))
                            .frame(width: 78 * ratio, height: 35 * ratio)
                    } else {
                        Text(primary)
                            .font(.system(size: max(11.5, 30 * ratio), weight: .semibold))
                            .tracking(primary.count <= 2 ? 1.8 * ratio : 0.4 * ratio)
                            .foregroundStyle(palette.silverGradient)
                            .lineLimit(1)
                    }

                    if let upper {
                        Rectangle()
                            .fill(palette.rule)
                            .frame(width: max(0.75, 1.0 * ratio), height: max(12, 28 * ratio))

                        VStack(alignment: .leading, spacing: 1.0 * ratio) {
                            Text(upper)
                                .font(.system(size: max(6.5, 12.2 * ratio), weight: .semibold))
                                .tracking(max(1.0, 2.6 * ratio))
                                .foregroundStyle(palette.silverGradient)
                            if let lower {
                                Text(lower)
                                    .font(.system(size: max(6.5, 12.2 * ratio), weight: .medium))
                                    .tracking(max(1.2, 3.2 * ratio))
                                    .foregroundStyle(palette.muted)
                            }
                        }
                        .lineLimit(1)
                    }
                }

                if isCeremonyScale {
                    Rectangle()
                        .fill(palette.ruleGradient)
                        .frame(height: max(0.75, 1.0 * ratio))
                }
            }
            .fixedSize(horizontal: true, vertical: true)
            .shadow(color: appearance == .opticalDark ? .black.opacity(0.42) : .clear, radius: 3, y: 1)
        )
    }

    // MARK: - 4. HDR / HDR10+ / HLG (Three Ascending Luminance Prisms)

    private func hdrLockup(label: String, tierText: String?, hasPlus: Bool) -> some View {
        let ratio = h / 56.0
        if scale == .hud {
            return AnyView(
                HStack(alignment: .center, spacing: 3.5) {
                    HDRPrismTrioGlyph(stopA: palette.stopA, silverGradient: palette.silverGradient)
                        .frame(width: 14, height: 10.5)
                    HStack(alignment: .top, spacing: 1) {
                        Text(label)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .tracking(0.4)
                            .foregroundStyle(palette.gold)
                        if let tierText {
                            Text(tierText)
                                .font(.system(size: 7.5, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.gold)
                                .padding(.top, 0.5)
                        }
                        if hasPlus {
                            PlusCrossGlyph()
                                .stroke(palette.gold, style: StrokeStyle(lineWidth: 1.2, lineCap: .square))
                                .frame(width: 5.5, height: 5.5)
                                .padding(.top, 1.5)
                        }
                    }
                    .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: true)
            )
        }
        return AnyView(
            VStack(alignment: .leading, spacing: 2.5 * ratio) {
                HStack(alignment: .center, spacing: max(4, 8 * ratio)) {
                    HDRPrismTrioGlyph(stopA: palette.stopA, silverGradient: palette.silverGradient)
                        .frame(width: 42 * ratio, height: 32 * ratio)

                    HStack(alignment: .top, spacing: max(1.2, 2 * ratio)) {
                        Text(label)
                            .font(.system(size: max(11, 29 * ratio), weight: .semibold))
                            .tracking(max(0.8, 2.2 * ratio))
                            .foregroundStyle(palette.silverGradient)

                        if let tierText {
                            Text(tierText)
                                .font(.system(size: max(7.5, 13.5 * ratio), weight: .semibold))
                                .tracking(0.8 * ratio)
                                .foregroundStyle(palette.silverGradient)
                                .padding(.top, 1.5 * ratio)
                        }

                        if hasPlus {
                            PlusCrossGlyph()
                                .stroke(palette.gold, style: StrokeStyle(lineWidth: max(1.2, 2.2 * ratio), lineCap: .square))
                                .frame(width: max(5.5, 10 * ratio), height: max(5.5, 10 * ratio))
                                .padding(.top, 2.5 * ratio)
                        }
                    }
                    .lineLimit(1)
                }

                if isCeremonyScale {
                    Rectangle()
                        .fill(palette.ruleGradient)
                        .frame(height: max(0.75, 0.9 * ratio))
                }
            }
            .fixedSize(horizontal: true, vertical: true)
            .shadow(color: appearance == .opticalDark ? .black.opacity(0.42) : .clear, radius: 3, y: 1)
        )
    }

    // MARK: - 5. Lossless / Master Audio (9-Bar Golden Ratio Pulse)

    private func losslessLockup(codec: String, subtitle: String?) -> some View {
        let ratio = h / 56.0
        let showSub = !isCompactLike && subtitle != nil
        let waveHeight: CGFloat = isCompactLike ? 20 : (scale == .detail ? 16 : 25)
        let stackSpacing: CGFloat = isCeremonyScale ? 2.0 : 0.6
        return VStack(alignment: .center, spacing: stackSpacing * ratio) {
            MasterWaveGlyph(
                silverGradient: palette.silverGradient,
                ruleColor: palette.rule
            )
            .frame(width: (isCompactLike ? 92 : 132) * ratio, height: waveHeight * ratio)

            Text(codec)
                .font(.system(size: max(9, 16 * ratio), weight: .semibold))
                .tracking((isCompactLike ? 2.5 : 4.2) * ratio)
                .foregroundStyle(palette.silverGradient)
                .lineLimit(1)

            if showSub, let subtitle {
                Text(subtitle)
                    .font(.system(size: max(6.5, 7.6 * ratio), weight: .semibold))
                    .tracking(1.6 * ratio)
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .shadow(color: appearance == .opticalDark ? .black.opacity(0.42) : .clear, radius: 3, y: 1)
    }

    // MARK: - 6. Hardware Direct (Dual Optical Gate + Unbroken Ray)

    private func hardwareDirectLockup(isActive: Bool) -> some View {
        let ratio = h / 56.0
        let rayColor = isActive ? palette.emerald : palette.stopB
        return VStack(alignment: .leading, spacing: 2.5 * ratio) {
            HStack(alignment: .center, spacing: max(4.5, 10 * ratio)) {
                HardwareDirectGlyph(stopA: palette.stopA, rayColor: rayColor)
                    .frame(width: 44 * ratio, height: 32 * ratio)

                if isCompactLike {
                    Text("HW")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(1.0)
                        .foregroundStyle(palette.silverGradient)
                } else {
                    VStack(alignment: .leading, spacing: 1.0 * ratio) {
                        Text("HARDWARE")
                            .font(.system(size: max(6.5, 8.8 * ratio), weight: .semibold))
                            .tracking(max(1.4, 3.2 * ratio))
                            .foregroundStyle(palette.muted)
                        Text("DIRECT")
                            .font(.system(size: max(10, 22 * ratio), weight: .medium))
                            .tracking(max(1.8, 4.4 * ratio))
                            .foregroundStyle(palette.silverGradient)
                    }
                    .lineLimit(1)
                }
            }
            if isCeremonyScale {
                Rectangle()
                    .fill(palette.ruleGradient)
                    .frame(height: max(0.7, 0.85 * ratio))
                    .padding(.leading, 54 * ratio)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .shadow(color: appearance == .opticalDark ? .black.opacity(0.42) : .clear, radius: 3, y: 1)
    }

    // MARK: - 7. Live Broadcast Crest (Fine Ruby Core + Concentric Waves)

    private func liveBroadcastLockup(fpsText: String?) -> some View {
        let ratio = h / 56.0
        return HStack(alignment: .center, spacing: max(4, 9 * ratio)) {
            LiveBroadcastGlyph(stopA: palette.stopA, ruby: palette.ruby)
                .frame(width: 28 * ratio, height: 24 * ratio)

            Text("LIVE")
                .font(.system(size: max(9.5, 20 * ratio), weight: .semibold))
                .tracking(max(1.6, 3.6 * ratio))
                .foregroundStyle(palette.silverGradient)

            if let fpsText, !isCompactLike {
                Text(fpsText)
                    .font(.system(size: max(7, 9.2 * ratio), weight: .semibold))
                    .tracking(1.2 * ratio)
                    .foregroundStyle(palette.muted)
            }
        }
        .padding(.horizontal, max(6, 12 * ratio))
        .padding(.vertical, max(2.5, 6 * ratio))
        .overlay(
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .strokeBorder(palette.rubyBorder, lineWidth: 0.9)
        )
        .fixedSize(horizontal: true, vertical: true)
    }

    // MARK: - L2 Technical Tag (Unboxed Light Silver Print)

    private func technicalTagLabel(_ text: String) -> some View {
        let fontSize: CGFloat = {
            switch scale {
            case .hud: return 10.5
            case .compact: return 11.5
            case .detail: return 12.5
            case .ceremonyCompact: return 14
            case .ceremony: return 16
            }
        }()
        return Text(text)
            .font(.system(size: fontSize, weight: .medium).monospacedDigit())
            .tracking(0.6)
            .foregroundStyle(palette.tagText)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - Launch Ceremony Upper-Right Overlay (3.4s Reveal + Optical Specular Sheen)

@MainActor
public struct SilkPlaybackCeremonyOverlay: View {
    public let emblems: [SilkCinemaSpecBadge]
    public let triggerID: UUID
    public var scale: SilkCinemaEmblemScale = .ceremony

    @State private var revealed: Bool = false
    @State private var sweepProgress: CGFloat = -0.35

    public init(
        emblems: [SilkCinemaSpecBadge],
        triggerID: UUID,
        scale: SilkCinemaEmblemScale = .ceremony
    ) {
        self.emblems = emblems
        self.triggerID = triggerID
        self.scale = scale
    }

    public var body: some View {
        HStack(alignment: .center, spacing: scale == .ceremony ? 20 : 14) {
            ForEach(Array(emblems.enumerated()), id: \.offset) { index, badge in
                if index > 0 {
                    Rectangle()
                        .fill(Color.white.opacity(0.24))
                        .frame(width: 1, height: scale.dividerHeight)
                }
                SilkCinemaEmblemView(badge: badge, scale: scale, appearance: .opticalDark)
            }
        }
        .padding(.horizontal, scale == .ceremony ? 20 : 14)
        .padding(.vertical, scale == .ceremony ? 14 : 10)
        .background(
            RadialGradient(
                colors: [Color.black.opacity(0.44), Color.clear],
                center: .center,
                startRadius: 16,
                endRadius: 220
            )
            .allowsHitTesting(false)
        )
        .overlay {
            GeometryReader { geo in
                LinearGradient(
                    colors: [
                        .clear,
                        Color.white.opacity(0.06),
                        Color.white.opacity(0.36),
                        Color.white.opacity(0.06),
                        .clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: geo.size.width * 0.36, height: geo.size.height * 2.0)
                .rotationEffect(.degrees(14))
                .offset(x: geo.size.width * sweepProgress, y: -geo.size.height * 0.5)
                .blendMode(.overlay)
            }
            .clipped()
            .allowsHitTesting(false)
        }
        .opacity(revealed ? 1.0 : 0.0)
        .scaleEffect(revealed ? 1.0 : 0.96)
        .offset(y: revealed ? 0 : 6)
        .onAppear { runAnimation() }
        .onChange(of: triggerID) { _, _ in runAnimation() }
    }

    private func runAnimation() {
        revealed = false
        sweepProgress = -0.45
        withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.72)) {
            revealed = true
        }
        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 1.15).delay(0.22)) {
            sweepProgress = 1.15
        }
    }
}

// MARK: - Palette

private struct SilkCinemaPalette {
    let stopA: Color
    let stopB: Color
    let muted: Color
    let rule: Color
    let gold: Color
    let cyan: Color
    let emerald: Color
    let ruby: Color
    let rubyBorder: Color
    let tagText: Color

    var silverGradient: LinearGradient {
        LinearGradient(colors: [stopA, stopB], startPoint: .top, endPoint: .bottom)
    }

    var ruleGradient: LinearGradient {
        LinearGradient(
            colors: [stopA.opacity(0.55), stopA.opacity(0.06)],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    static let dark = SilkCinemaPalette(
        stopA: .white,
        stopB: Color(red: 0.72, green: 0.76, blue: 0.82),
        muted: Color.white.opacity(0.62),
        rule: Color.white.opacity(0.24),
        gold: Color(red: 0.91, green: 0.79, blue: 0.53),
        cyan: Color(red: 0.55, green: 0.89, blue: 0.96),
        emerald: Color(red: 0.43, green: 0.91, blue: 0.72),
        ruby: Color(red: 0.97, green: 0.44, blue: 0.44),
        rubyBorder: Color(red: 0.97, green: 0.44, blue: 0.44).opacity(0.45),
        tagText: Color.white.opacity(0.76)
    )

    static let light = SilkCinemaPalette(
        stopA: Color(red: 0.07, green: 0.08, blue: 0.10),
        stopB: Color(red: 0.22, green: 0.24, blue: 0.29),
        muted: Color(red: 0.35, green: 0.38, blue: 0.44),
        rule: Color.black.opacity(0.22),
        gold: Color(red: 0.62, green: 0.45, blue: 0.14),
        cyan: Color(red: 0.05, green: 0.45, blue: 0.56),
        emerald: Color(red: 0.02, green: 0.47, blue: 0.34),
        ruby: Color(red: 0.86, green: 0.15, blue: 0.15),
        rubyBorder: Color(red: 0.86, green: 0.15, blue: 0.15).opacity(0.32),
        tagText: Color(red: 0.22, green: 0.24, blue: 0.29)
    )
}

// MARK: - Original Vector Glyphs

private struct OpticalApertureGlyph: View {
    let silverGradient: LinearGradient
    let axisColor: Color
    let isActive: Bool
    let stopA: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let sx = w / 48.0
            let sy = h / 34.0
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 11 * sx, y: 2 * sy))
                    path.addLine(to: CGPoint(x: 7 * sx, y: 2 * sy))
                    path.addQuadCurve(to: CGPoint(x: 2 * sx, y: 7 * sy), control: CGPoint(x: 2 * sx, y: 2 * sy))
                    path.addLine(to: CGPoint(x: 2 * sx, y: 27 * sy))
                    path.addQuadCurve(to: CGPoint(x: 7 * sx, y: 32 * sy), control: CGPoint(x: 2 * sx, y: 32 * sy))
                    path.addLine(to: CGPoint(x: 11 * sx, y: 32 * sy))

                    path.move(to: CGPoint(x: 37 * sx, y: 2 * sy))
                    path.addLine(to: CGPoint(x: 41 * sx, y: 2 * sy))
                    path.addQuadCurve(to: CGPoint(x: 46 * sx, y: 7 * sy), control: CGPoint(x: 46 * sx, y: 2 * sy))
                    path.addLine(to: CGPoint(x: 46 * sx, y: 27 * sy))
                    path.addQuadCurve(to: CGPoint(x: 41 * sx, y: 32 * sy), control: CGPoint(x: 46 * sx, y: 32 * sy))
                    path.addLine(to: CGPoint(x: 37 * sx, y: 32 * sy))
                }
                .stroke(silverGradient, style: StrokeStyle(lineWidth: max(1.0, 1.65 * sy), lineCap: .round))

                Path { path in
                    path.move(to: CGPoint(x: 14 * sx, y: 2 * sy))
                    path.addLine(to: CGPoint(x: 34 * sx, y: 2 * sy))
                    path.move(to: CGPoint(x: 14 * sx, y: 32 * sy))
                    path.addLine(to: CGPoint(x: 34 * sx, y: 32 * sy))
                }
                .stroke(stopA.opacity(0.24), lineWidth: max(0.6, 0.95 * sy))

                Path { path in
                    path.move(to: CGPoint(x: 13.5 * sx, y: 8.5 * sy))
                    path.addQuadCurve(to: CGPoint(x: 13.5 * sx, y: 25.5 * sy), control: CGPoint(x: 19.5 * sx, y: 17 * sy))
                    path.move(to: CGPoint(x: 34.5 * sx, y: 8.5 * sy))
                    path.addQuadCurve(to: CGPoint(x: 34.5 * sx, y: 25.5 * sy), control: CGPoint(x: 28.5 * sx, y: 17 * sy))
                }
                .stroke(stopA.opacity(0.52), style: StrokeStyle(lineWidth: max(0.75, 1.25 * sy), lineCap: .round))

                if isActive {
                    Circle()
                        .fill(axisColor.opacity(0.35))
                        .frame(width: max(3.5, 6.5 * sy), height: max(3.5, 6.5 * sy))
                }
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [axisColor.opacity(0.18), axisColor, axisColor.opacity(0.18)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: max(1.0, 1.7 * sx), height: max(6, 22 * sy))
            }
            .frame(width: w, height: h)
        }
    }
}

private struct SpatialDomeGlyph: View {
    let silverGradient: LinearGradient
    let stopA: Color
    let accent: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: w * 0.05, y: h * 0.92))
                    p.addCurve(
                        to: CGPoint(x: w * 0.95, y: h * 0.92),
                        control1: CGPoint(x: w * 0.22, y: h * 0.06),
                        control2: CGPoint(x: w * 0.78, y: h * 0.06)
                    )
                }
                .stroke(stopA.opacity(0.24), style: StrokeStyle(lineWidth: max(0.8, h * 0.055), lineCap: .round))

                Path { p in
                    p.move(to: CGPoint(x: w * 0.18, y: h * 0.94))
                    p.addCurve(
                        to: CGPoint(x: w * 0.82, y: h * 0.94),
                        control1: CGPoint(x: w * 0.30, y: h * 0.30),
                        control2: CGPoint(x: w * 0.70, y: h * 0.30)
                    )
                }
                .stroke(stopA.opacity(0.52), style: StrokeStyle(lineWidth: max(0.95, h * 0.068), lineCap: .round))

                Path { p in
                    p.move(to: CGPoint(x: w * 0.32, y: h * 0.96))
                    p.addCurve(
                        to: CGPoint(x: w * 0.68, y: h * 0.96),
                        control1: CGPoint(x: w * 0.40, y: h * 0.56),
                        control2: CGPoint(x: w * 0.60, y: h * 0.56)
                    )
                }
                .stroke(silverGradient, style: StrokeStyle(lineWidth: max(1.1, h * 0.082), lineCap: .round))

                Circle()
                    .fill(accent.opacity(0.32))
                    .frame(width: max(4.5, h * 0.40), height: max(4.5, h * 0.40))
                    .position(x: w * 0.5, y: h * 0.28)
                Circle()
                    .fill(accent)
                    .frame(width: max(2.2, h * 0.17), height: max(2.2, h * 0.17))
                    .position(x: w * 0.5, y: h * 0.28)
            }
        }
    }
}

private struct Chamfered4KGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 78.0
        let sy = rect.height / 35.0
        let ox = rect.minX
        let oy = rect.minY
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: ox + x * sx, y: oy + y * sy)
        }

        var path = Path()
        path.move(to: pt(22.5, 0))
        path.addLine(to: pt(29.8, 0))
        path.addLine(to: pt(29.8, 22.5))
        path.addLine(to: pt(35.2, 22.5))
        path.addLine(to: pt(35.2, 28.2))
        path.addLine(to: pt(29.8, 28.2))
        path.addLine(to: pt(29.8, 34.5))
        path.addLine(to: pt(22.5, 34.5))
        path.addLine(to: pt(22.5, 28.2))
        path.addLine(to: pt(0, 28.2))
        path.addLine(to: pt(0, 22.8))
        path.closeSubpath()

        path.move(to: pt(22.5, 9.6))
        path.addLine(to: pt(9.2, 22.5))
        path.addLine(to: pt(22.5, 22.5))
        path.closeSubpath()

        path.move(to: pt(44, 0))
        path.addLine(to: pt(51.6, 0))
        path.addLine(to: pt(51.6, 15.2))
        path.addLine(to: pt(66.8, 0))
        path.addLine(to: pt(76.8, 0))
        path.addLine(to: pt(59.8, 16.4))
        path.addLine(to: pt(77.8, 34.5))
        path.addLine(to: pt(67.6, 34.5))
        path.addLine(to: pt(51.6, 18.1))
        path.addLine(to: pt(51.6, 34.5))
        path.addLine(to: pt(44, 34.5))
        path.closeSubpath()

        return path
    }
}

private struct HDRPrismTrioGlyph: View {
    let stopA: Color
    let silverGradient: LinearGradient

    var body: some View {
        GeometryReader { geo in
            let sx = geo.size.width / 42.0
            let sy = geo.size.height / 32.0
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 1 * sx, y: 31 * sy))
                    p.addLine(to: CGPoint(x: 8 * sx, y: 13.5 * sy))
                    p.addLine(to: CGPoint(x: 14 * sx, y: 13.5 * sy))
                    p.addLine(to: CGPoint(x: 7 * sx, y: 31 * sy))
                    p.closeSubpath()
                }
                .fill(stopA.opacity(0.30))

                Path { p in
                    p.move(to: CGPoint(x: 11 * sx, y: 31 * sy))
                    p.addLine(to: CGPoint(x: 20.5 * sx, y: 7 * sy))
                    p.addLine(to: CGPoint(x: 27.5 * sx, y: 7 * sy))
                    p.addLine(to: CGPoint(x: 18 * sx, y: 31 * sy))
                    p.closeSubpath()
                }
                .fill(stopA.opacity(0.62))

                Path { p in
                    p.move(to: CGPoint(x: 22 * sx, y: 31 * sy))
                    p.addLine(to: CGPoint(x: 34 * sx, y: 0.5 * sy))
                    p.addLine(to: CGPoint(x: 41.5 * sx, y: 0.5 * sy))
                    p.addLine(to: CGPoint(x: 29.5 * sx, y: 31 * sy))
                    p.closeSubpath()
                }
                .fill(silverGradient)
            }
        }
    }
}

private struct PlusCrossGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

private struct MasterWaveGlyph: View {
    let silverGradient: LinearGradient
    let ruleColor: Color

    private static let heights: [CGFloat] = [0.22, 0.42, 0.68, 0.52, 1.0, 0.52, 0.68, 0.42, 0.22]
    private static let opacities: [Double] = [0.45, 0.65, 0.84, 0.92, 1.0, 0.92, 0.84, 0.65, 0.45]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Rectangle()
                    .fill(ruleColor)
                    .frame(height: 0.9)
                HStack(alignment: .center, spacing: geo.size.width * 0.05) {
                    ForEach(0..<9, id: \.self) { idx in
                        Capsule()
                            .fill(silverGradient)
                            .opacity(Self.opacities[idx])
                            .frame(
                                width: max(1.4, geo.size.width * 0.022),
                                height: max(3.0, geo.size.height * Self.heights[idx])
                            )
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

private struct HardwareDirectGlyph: View {
    let stopA: Color
    let rayColor: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 1)
                    .fill(stopA.opacity(0.45))
                    .frame(width: max(1.3, w * 0.042), height: h * 0.92)
                    .position(x: w * 0.28, y: h * 0.5)
                RoundedRectangle(cornerRadius: 1)
                    .fill(stopA.opacity(0.45))
                    .frame(width: max(1.3, w * 0.042), height: h * 0.92)
                    .position(x: w * 0.72, y: h * 0.5)
                Path { p in
                    p.move(to: CGPoint(x: w * 0.04, y: h * 0.5))
                    p.addLine(to: CGPoint(x: w * 0.94, y: h * 0.5))
                    p.move(to: CGPoint(x: w * 0.81, y: h * 0.30))
                    p.addLine(to: CGPoint(x: w * 0.95, y: h * 0.5))
                    p.addLine(to: CGPoint(x: w * 0.81, y: h * 0.70))
                }
                .stroke(rayColor, style: StrokeStyle(lineWidth: max(1.2, h * 0.075), lineCap: .round, lineJoin: .round))
                Circle()
                    .fill(stopA)
                    .frame(width: max(3.5, h * 0.20), height: max(3.5, h * 0.20))
                    .position(x: w * 0.5, y: h * 0.5)
            }
        }
    }
}

private struct LiveBroadcastGlyph: View {
    let stopA: Color
    let ruby: Color
    @State private var pulse = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let c = CGPoint(x: w * 0.5, y: h * 0.5)
            ZStack {
                Path { p in
                    p.addArc(center: c, radius: h * 0.45, startAngle: .degrees(140), endAngle: .degrees(220), clockwise: false)
                    p.move(to: CGPoint(x: c.x + h * 0.45 * cos(40 * .pi / 180), y: c.y - h * 0.45 * sin(40 * .pi / 180)))
                    p.addArc(center: c, radius: h * 0.45, startAngle: .degrees(-40), endAngle: .degrees(40), clockwise: false)
                }
                .stroke(stopA.opacity(0.35), style: StrokeStyle(lineWidth: max(0.85, h * 0.055), lineCap: .round))

                Path { p in
                    p.addArc(center: c, radius: h * 0.28, startAngle: .degrees(142), endAngle: .degrees(218), clockwise: false)
                    p.move(to: CGPoint(x: c.x + h * 0.28 * cos(38 * .pi / 180), y: c.y - h * 0.28 * sin(38 * .pi / 180)))
                    p.addArc(center: c, radius: h * 0.28, startAngle: .degrees(-38), endAngle: .degrees(38), clockwise: false)
                }
                .stroke(stopA.opacity(0.68), style: StrokeStyle(lineWidth: max(0.95, h * 0.062), lineCap: .round))

                Circle()
                    .fill(ruby)
                    .frame(width: max(4.2, h * 0.26), height: max(4.2, h * 0.26))
                    .position(c)
                    .opacity(pulse ? 0.42 : 1.0)
                    .scaleEffect(pulse ? 0.85 : 1.0)
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
        }
    }
}
