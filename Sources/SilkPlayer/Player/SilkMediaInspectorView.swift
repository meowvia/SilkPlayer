import SwiftUI
import AppKit
import UniformTypeIdentifiers
import SilkCoreKit

/// Dedicated Pure Media Inspector Sidebar Drawer for SilkPlayer.
/// Triggered via shortcut `I` or the top inspector button.
@MainActor
public struct SilkMediaInspectorView: View {
    @ObservedObject var player: PlayerCore
    public var availableSize: CGSize
    public var onClose: () -> Void

    @State private var isCloseHovered: Bool = false
    @State private var isCopied: Bool = false
    @State private var isCopyHovered: Bool = false

    public init(
        player: PlayerCore,
        availableSize: CGSize = CGSize(width: 960, height: 540),
        onClose: @escaping () -> Void
    ) {
        self.player = player
        self.availableSize = availableSize
        self.onClose = onClose
    }

    private enum InspectorDisplayTier {
        case full
        case focused
        case minimal
    }

    private var displayTier: InspectorDisplayTier {
        if availableSize.width < 480 || availableSize.height < 310 {
            return .minimal
        } else if availableSize.width < 820 || availableSize.height < 460 {
            return .focused
        }
        return .full
    }

    private var inspectorWidth: CGFloat {
        switch displayTier {
        case .minimal:
            return min(296, max(220, availableSize.width - 16))
        case .focused:
            return max(268, min(336, availableSize.width * 0.50))
        case .full:
            if availableSize.width >= 1280 {
                return min(400, max(356, availableSize.width * 0.24))
            }
            return 356
        }
    }

    private var isCompactViewport: Bool {
        displayTier != .full
    }

    private var maxScrollableContentHeight: CGFloat {
        max(56, availableSize.height - (isCompactViewport ? 82 : 96))
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header Bar
            HStack(spacing: 8) {
                SilkGlassIcon(.infoInspector, size: 15, tint: .cyan.opacity(0.92))

                Text(L10n.mediaInspectorTitle)
                    .font(.system(size: isCompactViewport ? 12.5 : 13.5, weight: .semibold))
                    .foregroundColor(.white.opacity(0.96))

                Spacer()

                // One-click Copy Button
                Button(action: copyMediaInfo) {
                    HStack(spacing: 4.5) {
                        SilkGlassSystemIcon(isCopied ? "checkmark" : "doc.on.doc", size: 11.5, tint: isCopied ? .green : .white.opacity(0.86))
                        Text(isCopied ? L10n.copied : L10n.copyInfo)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(isCopied ? .green : .white.opacity(0.84))
                    }
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule().fill(isCopied ? Color.green.opacity(0.18) : (isCopyHovered ? Color.white.opacity(0.16) : Color.white.opacity(0.08)))
                    )
                    .overlay(
                        Capsule().strokeBorder(isCopied ? Color.green.opacity(0.35) : Color.white.opacity(0.14), lineWidth: 0.6)
                    )
                }
                .buttonStyle(.plain)
                .onHover { isCopyHovered = $0 }
                .help(L10n.localized("silk.app.ui.copy_media_specifications_to_clipboard", defaultValue: "Copy media specifications to clipboard"))

                Button(action: onClose) {
                    SilkGlassIcon(.closeMark, size: 12, tint: isCloseHovered ? .white : .white.opacity(0.72))
                        .frame(width: 22, height: 22)
                        .background(
                            Circle().fill(isCloseHovered ? Color.white.opacity(0.18) : Color.white.opacity(0.07))
                        )
                }
                .buttonStyle(.plain)
                .onHover { isCloseHovered = $0 }
                .help(L10n.localized("silk.app.ui.close_media_properties_esc_i", defaultValue: "Close Media Properties (Esc / I)"))
            }
            .padding(.horizontal, isCompactViewport ? 12 : 16)
            .padding(.top, isCompactViewport ? 10 : 14)
            .padding(.bottom, isCompactViewport ? 8 : 11)

            Divider().opacity(0.14)

            if displayTier == .minimal {
                minimalSummaryBody
            } else {
                Picker("", selection: $player.inspectorSection) {
                    Text(L10n.localized("silk.app.ui.overview", defaultValue: "Overview")).tag(MediaInspectorSection.overview)
                    Text(L10n.localized("silk.app.ui.streams", defaultValue: "Streams")).tag(MediaInspectorSection.streams)
                    Text(L10n.localized("silk.app.ui.stats", defaultValue: "Stats")).tag(MediaInspectorSection.stats)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .padding(.horizontal, isCompactViewport ? 12 : 16)
                .padding(.vertical, isCompactViewport ? 6 : 8)

                Divider().opacity(0.16)

                ViewThatFits(in: .vertical) {
                    activeInspectorBody
                        .fixedSize(horizontal: false, vertical: true)

                    ScrollView(.vertical, showsIndicators: true) {
                        activeInspectorBody
                    }
                    .frame(maxHeight: maxScrollableContentHeight)
                }
            }
        }
        .task {
            player.refreshMediaTelemetry()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { break }
                player.refreshMediaTelemetry()
            }
        }
        .frame(width: inspectorWidth)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                Rectangle().fill(.ultraThinMaterial)
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.44),
                        Color.black.opacity(0.56)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.26),
                            Color.white.opacity(0.10),
                            Color.white.opacity(0.04),
                            Color.white.opacity(0.14)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        )
        .shadow(color: Color.black.opacity(0.38), radius: 28, x: -4, y: 8)
    }

    @ViewBuilder
    private var minimalSummaryBody: some View {
        let resTag = player.videoWidth > 0 ? SilkMediaFormatHelper.resolutionText(width: player.videoWidth, height: player.videoHeight) : "—"
        let codecTag = player.videoCodec.isEmpty ? "—" : player.videoCodec.uppercased()
        let fpsTag = player.videoFps > 0 ? String(format: "%.2f fps", player.videoFps) : nil
        let audioTag = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })?.codec.uppercased()
        let summaryParts = [resTag, codecTag, fpsTag, (audioTag?.isEmpty == false ? audioTag : nil)].compactMap { $0 }

        VStack(alignment: .leading, spacing: 6) {
            Text(summaryParts.joined(separator: " · "))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(.white.opacity(0.92))
                .lineLimit(1)
                .truncationMode(.tail)

            if let path = player.currentFilePath {
                Text(inspectorSourceDisplayName(for: path))
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.58))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var activeInspectorBody: some View {
        switch player.inspectorSection {
        case .overview:
            inspectorCardsStack
        case .streams:
            streamsDetailStack
        case .stats:
            telemetryStatsStack
        }
    }

    @ViewBuilder
    private var streamsDetailStack: some View {
        let isFullDetail = (displayTier == .full)
        let tel = player.mediaTelemetry
        VStack(alignment: .leading, spacing: isFullDetail ? 10 : 8) {
            if !player.isAudioOnly {
                inspectorCard(
                    title: L10n.localized("silk.app.ui.video_stream", defaultValue: "Video Stream"),
                    icon: "film.stack",
                    tag: tel.isHardwareDecoding ? "HW" : "SW",
                    tagColor: tel.isHardwareDecoding ? .green : .orange
                ) {
                    let codecDesc = tel.videoCodecDescription.isEmpty
                        ? (player.videoCodec.isEmpty ? "—" : player.videoCodec.uppercased())
                        : tel.videoCodecDescription
                    inspectorRow(label: L10n.localized("silk.app.ui.codec", defaultValue: "Codec"), value: codecDesc)

                    let decoderText = (tel.videoDecoderMode.isEmpty ? player.hwdecCurrent : tel.videoDecoderMode)
                        .replacingOccurrences(of: " -> ", with: " → ")
                    inspectorRow(
                        label: L10n.localized("silk.app.ui.decoder", defaultValue: "Decoder"),
                        value: decoderText,
                        highlight: tel.isHardwareDecoding ? .green : .orange,
                        singleLine: true
                    )

                    if !tel.videoPixelFormat.isEmpty {
                        inspectorRow(label: L10n.localized("silk.app.ui.pixel_format", defaultValue: "Pixel Format"), value: tel.videoPixelFormat)
                    }

                    if player.videoWidth > 0 {
                        inspectorRow(label: L10n.resolution, value: "\(player.videoWidth) × \(player.videoHeight)")
                    }

                    let exactFps = tel.videoExactFps > 0 ? tel.videoExactFps : player.videoFps
                    if exactFps > 0 {
                        inspectorRow(label: L10n.localized("silk.app.ui.exact_frame_rate", defaultValue: "Exact Frame Rate"), value: String(format: "%.3f fps", exactFps))
                    }

                    if tel.videoBitrateBps > 0 {
                        inspectorRow(label: L10n.localized("silk.app.ui.video_bitrate", defaultValue: "Video Bitrate"), value: SilkMediaFormatHelper.formatBitrate(tel.videoBitrateBps))
                    }

                    let drText = tel.colorDynamicRange.isEmpty
                        ? (player.hdrFormatString.isEmpty ? "SDR" : player.hdrFormatString)
                        : tel.colorDynamicRange
                    inspectorRow(
                        label: L10n.localized("silk.app.ui.dynamic_range", defaultValue: "Dynamic Range"),
                        value: drText,
                        highlight: (player.isDolbyVision || player.isHDRContent) ? .orange : nil
                    )

                    let isDVP5Passthrough = tel.videoDecoderMode.contains("DV P5")
                    if isDVP5Passthrough {
                        inspectorRow(
                            label: L10n.localized("silk.app.ui.color_primaries", defaultValue: "Color Primaries"),
                            value: "Dolby Vision (IPT-PQ-C2)"
                        )
                        inspectorRow(
                            label: L10n.localized("silk.app.ui.transfer_curve", defaultValue: "Transfer Curve"),
                            value: L10n.localized("silk.app.ui.dynamic_metadata_passthrough", defaultValue: "Dynamic Metadata Passthrough")
                        )
                    } else {
                        if !tel.colorPrimaries.isEmpty {
                            inspectorRow(label: L10n.localized("silk.app.ui.color_primaries", defaultValue: "Color Primaries"), value: tel.colorPrimaries)
                        }

                        if !tel.colorTransfer.isEmpty {
                            inspectorRow(label: L10n.localized("silk.app.ui.transfer_curve", defaultValue: "Transfer Curve"), value: tel.colorTransfer)
                        }
                    }

                    if isFullDetail && !tel.colorSpaceName.isEmpty {
                        let isDVP5 = isDVP5Passthrough || tel.colorPrimaries.contains("IPT-PQ-C2")
                        let colorMatrixText: String = (isDVP5 && tel.colorSpaceName.hasPrefix("Auto"))
                            ? tel.colorSpaceName.replacingOccurrences(of: "Auto", with: "IPT-PQ-C2")
                            : tel.colorSpaceName
                        inspectorRow(label: L10n.localized("silk.app.ui.color_matrix", defaultValue: "Color Matrix"), value: colorMatrixText)
                    }
                }
            }

            if !player.audioTracks.isEmpty || !tel.audioCodecDescription.isEmpty {
                let activeAudio = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })
                inspectorCard(
                    title: L10n.localized("silk.app.ui.audio_stream", defaultValue: "Audio Stream"),
                    icon: "hifispeaker.2",
                    tag: tel.audioChannelLayout.isEmpty ? nil : tel.audioChannelLayout,
                    tagColor: .cyan
                ) {
                    let aCodecDesc = tel.audioCodecDescription.isEmpty
                        ? (activeAudio?.codec.isEmpty == false ? activeAudio!.codec.uppercased() : "—")
                        : tel.audioCodecDescription
                    inspectorRow(label: L10n.localized("silk.app.ui.codec", defaultValue: "Codec"), value: aCodecDesc)

                    if !tel.audioOutputDriver.isEmpty {
                        inspectorRow(label: L10n.localized("silk.app.ui.output_driver", defaultValue: "Output Driver"), value: tel.audioOutputDriver, highlight: .green)
                    }

                    if !tel.audioChannelLayout.isEmpty {
                        inspectorRow(label: L10n.localized("silk.app.ui.channel_layout", defaultValue: "Channel Layout"), value: tel.audioChannelLayout)
                    }

                    if !tel.audioSampleFormat.isEmpty {
                        inspectorRow(label: L10n.localized("silk.app.ui.sample_format", defaultValue: "Sample Format"), value: tel.audioSampleFormat)
                    }

                    if tel.audioSampleRateHz > 0 {
                        inspectorRow(label: L10n.localized("silk.app.ui.sample_rate", defaultValue: "Sample Rate"), value: SilkMediaFormatHelper.formatSampleRate(tel.audioSampleRateHz))
                    }

                    if tel.audioBitrateBps > 0 {
                        inspectorRow(label: L10n.localized("silk.app.ui.audio_bitrate", defaultValue: "Audio Bitrate"), value: SilkMediaFormatHelper.formatBitrate(tel.audioBitrateBps))
                    }
                }
            }
        }
        .padding(isFullDetail ? 12 : 10)
    }

    @ViewBuilder
    private var telemetryStatsStack: some View {
        let isFullDetail = (displayTier == .full)
        let tel = player.mediaTelemetry
        VStack(alignment: .leading, spacing: isFullDetail ? 10 : 8) {
            inspectorCard(
                title: L10n.localized("silk.app.ui.playback_telemetry", defaultValue: "Playback Telemetry"),
                icon: "gauge.with.dots.needle.67percent",
                tag: player.isPlaying ? L10n.localized("silk.osd.live_badge", defaultValue: "LIVE") : L10n.localized("silk.osd.paused_badge", defaultValue: "PAUSED"),
                tagColor: player.isPlaying ? .green : .white.opacity(0.6)
            ) {
                let fpsText = (player.isPlaying && !player.isAudioOnly && tel.renderedFps > 0)
                    ? String(format: "%.2f fps", tel.renderedFps)
                    : "—"
                inspectorRow(label: L10n.localized("silk.app.ui.render_fps", defaultValue: "Render FPS"), value: fpsText)

                inspectorRow(
                    label: L10n.localized("silk.app.ui.dropped_frames", defaultValue: "Dropped Frames"),
                    value: "\(tel.droppedFrames)",
                    highlight: tel.droppedFrames > 0 ? .orange : .green
                )

                let pktsLabel = L10n.localizedFormat("silk.app.plural.buffer_packets", defaultFormat: "%lld pkts", tel.bufferedVideoPackets)
                let bufText = L10n.localizedFormat(
                    "silk.app.fmt.video_buffer",
                    defaultFormat: "%1$@ (%2$@)",
                    pktsLabel,
                    SilkMediaFormatHelper.formatByteCount(tel.bufferedVideoBytes)
                )
                inspectorRow(label: L10n.localized("silk.app.ui.video_buffer", defaultValue: "Video Buffer"), value: bufText)

                let syncText = (player.isPlaying && !player.isAudioOnly)
                    ? String(format: "%+.1f ms", tel.avSyncDiffMs)
                    : "—"
                let syncColor: Color? = (player.isPlaying && !player.isAudioOnly)
                    ? (abs(tel.avSyncDiffMs) <= 25.0 ? .green : .orange)
                    : nil
                inspectorRow(label: L10n.localized("silk.app.ui.a_v_sync_diff", defaultValue: "A/V Sync Diff"), value: syncText, highlight: syncColor)

                let seekText = tel.lastSeekDurationMs.map { String(format: "%.0f ms", $0) } ?? "—"
                let seekColor: Color? = tel.lastSeekDurationMs.map { $0 > 120.0 ? .orange : .green }
                inspectorRow(label: L10n.localized("silk.app.ui.last_seek_time", defaultValue: "Last Seek Time"), value: seekText, highlight: seekColor)
            }

            if isFullDetail {
                inspectorCard(title: L10n.localized("silk.app.ui.active_pipeline", defaultValue: "Active Pipeline"), icon: "cpu") {
                    let decText = tel.videoDecoderMode.isEmpty ? player.hwdecCurrent : tel.videoDecoderMode
                    inspectorRow(
                        label: L10n.localized("silk.app.ui.video_decode", defaultValue: "Video Decode"),
                        value: decText,
                        highlight: tel.isHardwareDecoding ? .green : .orange
                    )
                    if !tel.audioOutputDriver.isEmpty {
                        inspectorRow(label: L10n.localized("silk.app.ui.audio_output", defaultValue: "Audio Output"), value: tel.audioOutputDriver)
                    }
                }
            }
        }
        .padding(isFullDetail ? 12 : 10)
    }

    @ViewBuilder
    private var inspectorCardsStack: some View {
        let isFullDetail = (displayTier == .full)
        let activeAudioCodec = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })?.codec ?? ""
        let emblemBadges = SilkCinemaBadgeParser.buildMacInspectorBadges(
            videoWidth: player.videoWidth,
            videoHeight: player.videoHeight,
            isDolbyVision: player.isDolbyVision,
            isHDRContent: player.isHDRContent,
            hdrFormatString: player.hdrFormatString,
            isHardwareDynamicVisionActive: player.isHardwareDynamicVisionActive,
            isSpatialAudioEnabled: AppSettings.shared.spatialAudioEnabled,
            isLiveStream: player.isLiveStream,
            isAudioOnly: player.isAudioOnly,
            videoCodec: player.videoCodec,
            activeAudioCodec: activeAudioCodec,
            telemetry: player.mediaTelemetry
        )
        VStack(alignment: .leading, spacing: isFullDetail ? 10 : 8) {
            if !emblemBadges.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .center, spacing: 10) {
                        ForEach(Array(emblemBadges.enumerated()), id: \.offset) { index, badge in
                            if index > 0 {
                                Rectangle()
                                    .fill(Color.white.opacity(0.18))
                                    .frame(width: 1, height: SilkCinemaEmblemScale.compact.dividerHeight)
                            }
                            SilkCinemaEmblemView(badge: badge, scale: .compact, appearance: .opticalDark)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7)
                )
            }

            // Section 1: Video Specs (Strictly aligned with top-left HUD capsule)
            inspectorCard(
                title: L10n.videoInformation,
                icon: "film",
                tag: SilkMediaFormatHelper.resolutionBadge(width: player.videoWidth, height: player.videoHeight),
                tagColor: .cyan
            ) {
                let resDetail = player.videoWidth > 0
                    ? (isFullDetail
                        ? "\(player.videoWidth) × \(player.videoHeight) (\(SilkMediaFormatHelper.resolutionText(width: player.videoWidth, height: player.videoHeight)))"
                        : "\(player.videoWidth) × \(player.videoHeight)")
                    : "—"
                inspectorRow(label: L10n.resolution, value: resDetail)
                inspectorRow(label: L10n.videoCodec, value: player.videoCodec.isEmpty ? "—" : player.videoCodec.uppercased())
                if player.videoFps > 0 {
                    inspectorRow(label: L10n.localized("silk.app.ui.frame_rate", defaultValue: "Frame Rate"), value: String(format: "%.2f fps", player.videoFps))
                }

                let dynamicRangeValue: String = {
                    if player.isDolbyVision {
                        if player.mediaTelemetry.videoDecoderMode.contains("DV P7 -> P8.1") {
                            return "Dolby Vision P7 → P8.1"
                        }
                        return player.hdrFormatString.isEmpty ? "Dolby Vision" : player.hdrFormatString
                    } else if player.isHDRContent {
                        return player.hdrFormatString.isEmpty ? "HDR10" : player.hdrFormatString
                    } else {
                        return isFullDetail ? "SDR (Standard Dynamic Range)" : "SDR"
                    }
                }()
                inspectorRow(
                    label: L10n.localized("silk.app.ui.dynamic_range", defaultValue: "Dynamic Range"),
                    value: dynamicRangeValue,
                    highlight: (player.isDolbyVision || player.isHDRContent) ? .orange : nil
                )

                if isFullDetail {
                    let activeDecoderMode = player.mediaTelemetry.videoDecoderMode.isEmpty
                        ? player.hwdecCurrent
                        : player.mediaTelemetry.videoDecoderMode
                    inspectorRow(
                        label: L10n.localized("silk.app.ui.rendering_pipeline", defaultValue: "Rendering Pipeline"),
                        value: SilkMediaFormatHelper.renderingPipelineText(videoDecoderMode: activeDecoderMode),
                        highlight: .green
                    )
                }

                if player.videoRotation != 0 {
                    inspectorRow(label: L10n.localized("silk.app.ui.rotation", defaultValue: "Rotation"), value: "\(player.videoRotation)°")
                }
                if !player.videoAspectRatio.isEmpty && player.videoAspectRatio != "auto" {
                    inspectorRow(label: L10n.aspectRatio, value: player.videoAspectRatio)
                }
                if player.speed != 1.0 {
                    inspectorRow(label: L10n.playbackSpeed, value: String(format: "%.2fx", player.speed))
                }
            }

            // Section 2: Audio & Subtitles
            inspectorCard(title: L10n.localized("silk.app.ui.audio_subtitles", defaultValue: "Audio & Subtitles"), icon: "waveform") {
                HStack(alignment: .top, spacing: 8) {
                    Text(L10n.audioTrack)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.60))
                        .frame(width: 80, alignment: .leading)

                    Spacer()

                    Menu {
                        ForEach(player.audioTracks) { track in
                            Button {
                                player.setAudioTrack(id: track.id)
                            } label: {
                                if track.id == player.selectedAudioTrackId {
                                    Label(track.displayName, systemImage: "checkmark")
                                } else {
                                    Text(track.displayName)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            let activeName = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })?.displayName ?? (player.audioTracks.isEmpty ? L10n.localized("silk.app.ui.no_audio", defaultValue: "No Audio") : "#\(player.selectedAudioTrackId)")
                            Text("\(activeName) (\(player.audioTracks.count))")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.cyan.opacity(0.95))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(nsImage: SilkGlassIconRenderer.renderedNSImage(for: .chevronUpDown, pointSize: 12, tint: .white.opacity(0.65)))
                        }
                    }
                    .menuStyle(.borderlessButton)
                }

                if isFullDetail,
                   let selectedAudio = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId }),
                   !selectedAudio.codec.isEmpty {
                    inspectorRow(label: L10n.localized("silk.app.ui.audio_codec", defaultValue: "Audio Codec"), value: selectedAudio.codec.uppercased())
                }

                HStack(alignment: .top, spacing: 8) {
                    Text(L10n.subtitles)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.60))
                        .frame(width: 80, alignment: .leading)

                    Spacer()

                    Menu {
                        Button(L10n.localized("silk.cmd.add_external_subtitle", defaultValue: "+ Load External Subtitle...")) {
                            player.openSubtitleDialog()
                        }
                        Divider()
                        if player.subtitleTracks.isEmpty {
                            Text(L10n.localized("silk.app.ui.no_embedded_subtitles", defaultValue: "No Embedded Subtitles"))
                                .foregroundStyle(.secondary)
                        } else {
                            if player.hasActiveSoftSubtitleTrack {
                                Button(L10n.turnOffSubtitles) {
                                    player.setSubtitleTrack(id: 0, notifyOSD: true)
                                }
                            } else {
                                Button(L10n.turnOnSubtitles) {
                                    player.enableSubtitles(notifyOSD: true)
                                }
                            }
                            Divider()
                            ForEach(player.subtitleTracks) { track in
                                Button {
                                    player.setSubtitleTrack(id: track.id, notifyOSD: true)
                                } label: {
                                    if track.id == player.selectedSubtitleTrackId {
                                        Label(track.displayName, systemImage: "checkmark")
                                    } else {
                                        Text(track.displayName)
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            let hasSubtitles = !player.subtitleTracks.isEmpty
                            let isSubtitleActive = player.hasActiveSoftSubtitleTrack
                            let activeSub: String = {
                                if !hasSubtitles {
                                    return L10n.subtitleStateNone
                                }
                                if isSubtitleActive {
                                    return player.subtitleTracks.first(where: { $0.id == player.selectedSubtitleTrackId })?.displayName ?? "#\(player.selectedSubtitleTrackId)"
                                }
                                return L10n.subtitleStateOff
                            }()
                            let countSuffix = hasSubtitles ? " (\(player.subtitleTracks.count))" : ""
                            let labelColor: Color = !hasSubtitles
                                ? .white.opacity(0.45)
                                : (isSubtitleActive ? .cyan.opacity(0.95) : .white.opacity(0.55))
                            Text("\(activeSub)\(countSuffix)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(labelColor)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(nsImage: SilkGlassIconRenderer.renderedNSImage(for: .chevronUpDown, pointSize: 12, tint: .white.opacity(hasSubtitles ? 0.65 : 0.40)))
                        }
                    }
                    .menuStyle(.borderlessButton)
                }

                if isFullDetail {
                    inspectorRow(
                        label: L10n.localized("silk.app.ui.audio_engine", defaultValue: "Audio Engine"),
                        value: L10n.localized("silk.mediainfo.audio_engine", defaultValue: "Native CoreAudio (AudioQueue Low-Latency)")
                    )
                }
            }

            // Section 3: File Source (full detail shows path + Finder for local files; focused shows title/filename only)
            if let path = player.currentFilePath {
                let isRemoteSource = MediaFileClassifier.isNetworkStreamPath(path)
                inspectorCard(title: L10n.localized("silk.app.ui.media_source", defaultValue: "Media Source"), icon: "externaldrive.fill") {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(inspectorSourceDisplayName(for: path))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white.opacity(0.92))
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if isFullDetail {
                            Text(path)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundColor(.white.opacity(0.48))
                                .lineLimit(2)
                                .truncationMode(.middle)
                                .textSelection(.enabled)

                            if !isRemoteSource {
                                HStack {
                                    Spacer()
                                    Button(action: {
                                        let url = URL(fileURLWithPath: path)
                                        NSWorkspace.shared.activateFileViewerSelecting([url])
                                    }) {
                                        HStack(spacing: 4) {
                                            SilkGlassSystemIcon("folder", size: 14, tint: .white.opacity(0.85))
                                            Text(L10n.localized("silk.app.ui.finder", defaultValue: "Finder"))
                                        }
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(.white.opacity(0.75))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(Color.white.opacity(0.08)))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.top, 2)
                            }
                        }
                    }
                }
            }
        }
        .padding(isFullDetail ? 12 : 10)
    }

    private func inspectorSourceDisplayName(for path: String) -> String {
        if MediaFileClassifier.isNetworkStreamPath(path) {
            let trimmed = player.mediaTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return URL(fileURLWithPath: path).lastPathComponent
    }

    private func inspectorCard<Content: View>(
        title: String,
        icon: String,
        tag: String? = nil,
        tagColor: Color = .cyan,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                SilkGlassSystemIcon(icon, size: 13, tint: .cyan.opacity(0.90))

                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.88))

                Spacer()

                if let tag = tag {
                    Text(tag)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(tagColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(tagColor.opacity(0.14)))
                }
            }
            .padding(.horizontal, 2)

            VStack(alignment: .leading, spacing: 7) {
                content()
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.055)))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5)
            )
        }
    }

    private func inspectorRow(label: String, value: String, highlight: Color? = nil, singleLine: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 10.5, weight: .regular))
                .foregroundColor(.white.opacity(0.56))
                .layoutPriority(1)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(highlight ?? .white.opacity(0.92))
                .multilineTextAlignment(.trailing)
                .lineLimit(singleLine ? 1 : 2)
                .minimumScaleFactor(singleLine ? 0.78 : 1.0)
        }
        .padding(.vertical, 1)
    }

    private func copyMediaInfo() {
        let text = SilkMediaFormatHelper.formattedMediaInfo(for: player)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        withAnimation(.easeInOut(duration: 0.2)) {
            isCopied = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation(.easeInOut(duration: 0.2)) {
                isCopied = false
            }
        }
    }
}
