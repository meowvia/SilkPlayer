import Foundation
import SilkCoreKit

/// Centralized helper for media format classification, resolution tier detection,
/// and clipboard-ready media specification formatting.
public enum SilkMediaFormatHelper {

    /// Classifies video dimensions into industry-standard resolution tier badges.
    /// Uses max dimension (and min dimension) to accurately handle cropped widescreen releases
    /// (e.g., 3832×1600 cropped 4K UHD, 1920×800 cropped 1080p, 1280×536 cropped 720p).
    public static func resolutionBadge(width: Int, height: Int) -> String? {
        guard width > 0 && height > 0 else { return nil }
        let maxDim = max(width, height)
        let minDim = min(width, height)

        if maxDim >= 7200 || minDim >= 4000 {
            return "8K"
        } else if maxDim >= 3600 || minDim >= 2000 {
            return "4K UHD"
        } else if maxDim >= 2400 || minDim >= 1350 {
            return "2K QHD"
        } else if maxDim >= 1800 || minDim >= 960 {
            return "1080p HD"
        } else if maxDim >= 1200 || minDim >= 680 {
            return "720p HD"
        } else if maxDim >= 600 || minDim >= 360 {
            return "SD"
        }
        return nil
    }

    /// Returns a human-friendly resolution string.
    /// If recognized, returns standard badge (e.g. "4K UHD"); otherwise falls back to "\(width)×\(height)".
    public static func resolutionText(width: Int, height: Int) -> String {
        if let badge = resolutionBadge(width: width, height: height) {
            return badge
        }
        if width > 0 && height > 0 {
            return "\(width)×\(height)"
        }
        return "—"
    }

    /// Returns the localized rendering pipeline label matching the active video decoder mode.
    @MainActor
    public static func renderingPipelineText(videoDecoderMode: String?) -> String {
        if videoDecoderMode?.contains("AVSampleBufferDisplayLayer") == true {
            return L10n.localized("silk.mediainfo.pipeline.passthrough", defaultValue: "AVSampleBufferDisplayLayer (Hardware Passthrough)")
        }
        return L10n.localized("silk.mediainfo.pipeline.metal", defaultValue: "Metal Hardware Direct (Zero-Copy)")
    }

    /// Formats all media specifications into a clean, structured, clipboard-ready summary
    /// focusing on authentic video, audio, and subtitle specifications.
    @MainActor
    public static func formattedMediaInfo(
        title: String = "",
        filePath: String? = nil,
        videoWidth: Int = 0,
        videoHeight: Int = 0,
        videoFps: Double = 0.0,
        videoCodec: String = "",
        isHDRContent: Bool = false,
        isDolbyVision: Bool = false,
        hdrFormatString: String = "",
        videoAspectRatio: String = "auto",
        videoRotation: Int = 0,
        speed: Double = 1.0,
        audioTracks: [TrackItem] = [],
        selectedAudioTrackId: Int = -1,
        subtitleTracks: [TrackItem] = [],
        selectedSubtitleTrackId: Int = -1,
        telemetry: SilkMediaTelemetrySnapshot? = nil
    ) -> String {
        var lines: [String] = []
        lines.append(L10n.localized("silk.mediainfo.header", defaultValue: "[SilkPlayer Media Info]"))

        let effectiveTitle: String
        if !title.isEmpty {
            effectiveTitle = title
        } else if let filePath = filePath, !filePath.isEmpty {
            effectiveTitle = URL(fileURLWithPath: filePath).lastPathComponent
        } else {
            effectiveTitle = ""
        }

        if !effectiveTitle.isEmpty {
            lines.append("• \(L10n.localized("silk.app.ui.title", defaultValue: "Title")): \(effectiveTitle)")
        }

        if videoWidth > 0 && videoHeight > 0 {
            let badge = resolutionBadge(width: videoWidth, height: videoHeight)
            let resStr = (badge != nil)
                ? "\(videoWidth) × \(videoHeight) (\(badge!))"
                : "\(videoWidth) × \(videoHeight)"
            lines.append("• \(L10n.localized("silk.app.ui.resolution", defaultValue: "Resolution")): \(resStr)")
        }

        if !videoCodec.isEmpty && videoCodec != "Unknown" {
            lines.append("• \(L10n.localized("silk.app.ui.video_codec", defaultValue: "Video Codec")): \(videoCodec.uppercased())")
        }

        if videoFps > 0 {
            lines.append("• \(L10n.localized("silk.app.ui.frame_rate", defaultValue: "Frame Rate")): \(String(format: "%.2f fps", videoFps))")
        }

        if isDolbyVision {
            let baseDvStr = hdrFormatString.isEmpty ? "Dolby Vision" : hdrFormatString
            let dvStr = (telemetry?.videoDecoderMode.contains("DV P7 -> P8.1") == true)
                ? "Dolby Vision P7 -> P8.1"
                : baseDvStr
            lines.append("• \(L10n.localized("silk.app.ui.dynamic_range", defaultValue: "Dynamic Range")): \(dvStr)")
        } else if isHDRContent {
            let hdrStr = hdrFormatString.isEmpty ? "HDR10" : hdrFormatString
            lines.append("• \(L10n.localized("silk.app.ui.dynamic_range", defaultValue: "Dynamic Range")): \(hdrStr)")
        } else {
            lines.append("• \(L10n.localized("silk.app.ui.dynamic_range", defaultValue: "Dynamic Range")): \(L10n.localized("silk.mediainfo.sdr", defaultValue: "SDR (Standard Dynamic Range)"))")
        }

        let pipelineText = renderingPipelineText(videoDecoderMode: telemetry?.videoDecoderMode)
        lines.append("• \(L10n.localized("silk.app.ui.rendering_pipeline", defaultValue: "Rendering Pipeline")): \(pipelineText)")

        if !videoAspectRatio.isEmpty && videoAspectRatio != "auto" {
            lines.append("• \(L10n.localized("silk.app.ui.aspect_ratio", defaultValue: "Aspect Ratio")): \(videoAspectRatio)")
        }

        if videoRotation != 0 {
            lines.append("• \(L10n.localized("silk.app.ui.rotation", defaultValue: "Rotation")): \(videoRotation)°")
        }

        if speed != 1.0 {
            lines.append("• \(L10n.localized("silk.app.ui.playback_speed", defaultValue: "Playback Speed")): \(String(format: "%.2fx", speed))")
        }

        // Audio Track & Engine
        if let selectedAudio = audioTracks.first(where: { $0.id == selectedAudioTrackId }) {
            lines.append("• \(L10n.localized("silk.app.ui.audio_track", defaultValue: "Audio Track")): \(selectedAudio.displayName)")
        } else if !audioTracks.isEmpty && selectedAudioTrackId >= 0 {
            lines.append("• \(L10n.localized("silk.app.ui.audio_track", defaultValue: "Audio Track")): #\(selectedAudioTrackId)")
        } else {
            lines.append("• \(L10n.localized("silk.app.ui.audio_track", defaultValue: "Audio Track")): \(L10n.localized("silk.app.ui.no_audio_stream", defaultValue: "No Audio Stream"))")
        }
        lines.append("• \(L10n.localized("silk.app.ui.audio_engine", defaultValue: "Audio Engine")): \(L10n.localized("silk.mediainfo.audio_engine", defaultValue: "Native CoreAudio (AudioQueue Low-Latency)"))")

        // Subtitles (Active Track)
        let sub = selectedSubtitleTrackId > 0
            ? (subtitleTracks.first(where: { $0.id == selectedSubtitleTrackId })?.displayName ?? "#\(selectedSubtitleTrackId)")
            : L10n.localized("silk.app.ui.disabled_none", defaultValue: "Disabled / None")
        lines.append("• \(L10n.localized("silk.app.ui.current_subtitle", defaultValue: "Current Subtitle")): \(sub)")

        if let tel = telemetry {
            if !tel.videoCodecDescription.isEmpty || !tel.videoPixelFormat.isEmpty || !tel.colorPrimaries.isEmpty {
                lines.append("")
                lines.append("[\(L10n.localized("silk.app.ui.video_stream", defaultValue: "Video Stream"))]")
                if !tel.videoCodecDescription.isEmpty {
                    lines.append("• \(L10n.localized("silk.app.ui.codec", defaultValue: "Codec")): \(tel.videoCodecDescription)")
                }
                if !tel.videoDecoderMode.isEmpty {
                    lines.append("• \(L10n.localized("silk.app.ui.decoder", defaultValue: "Decoder")): \(tel.videoDecoderMode)")
                }
                if !tel.videoPixelFormat.isEmpty {
                    lines.append("• \(L10n.localized("silk.app.ui.pixel_format", defaultValue: "Pixel Format")): \(tel.videoPixelFormat)")
                }
                if tel.videoExactFps > 0 {
                    lines.append("• \(L10n.localized("silk.app.ui.exact_frame_rate", defaultValue: "Exact Frame Rate")): \(String(format: "%.3f fps", tel.videoExactFps))")
                }
                if tel.videoBitrateBps > 0 {
                    lines.append("• \(L10n.localized("silk.app.ui.video_bitrate", defaultValue: "Video Bitrate")): \(formatBitrate(tel.videoBitrateBps))")
                }
                if !tel.colorPrimaries.isEmpty || !tel.colorTransfer.isEmpty {
                    let colorSummary = [tel.colorPrimaries, tel.colorTransfer, tel.colorSpaceName]
                        .filter { !$0.isEmpty }
                        .joined(separator: " / ")
                    lines.append("• \(L10n.localized("silk.app.ui.colorimetry", defaultValue: "Colorimetry")): \(colorSummary)")
                }
            }

            if !tel.audioCodecDescription.isEmpty || !tel.audioChannelLayout.isEmpty || tel.audioSampleRateHz > 0 {
                lines.append("")
                lines.append("[\(L10n.localized("silk.app.ui.audio_stream", defaultValue: "Audio Stream"))]")
                if !tel.audioCodecDescription.isEmpty {
                    lines.append("• \(L10n.localized("silk.app.ui.codec", defaultValue: "Codec")): \(tel.audioCodecDescription)")
                }
                if !tel.audioOutputDriver.isEmpty {
                    lines.append("• \(L10n.localized("silk.app.ui.output_driver", defaultValue: "Output Driver")): \(tel.audioOutputDriver)")
                }
                if !tel.audioChannelLayout.isEmpty {
                    lines.append("• \(L10n.localized("silk.app.ui.channel_layout", defaultValue: "Channel Layout")): \(tel.audioChannelLayout)")
                }
                if !tel.audioSampleFormat.isEmpty {
                    lines.append("• \(L10n.localized("silk.app.ui.sample_format", defaultValue: "Sample Format")): \(tel.audioSampleFormat)")
                }
                if tel.audioSampleRateHz > 0 {
                    lines.append("• \(L10n.localized("silk.app.ui.sample_rate", defaultValue: "Sample Rate")): \(formatSampleRate(tel.audioSampleRateHz))")
                }
                if tel.audioBitrateBps > 0 {
                    lines.append("• \(L10n.localized("silk.app.ui.audio_bitrate", defaultValue: "Audio Bitrate")): \(formatBitrate(tel.audioBitrateBps))")
                }
            }
        }

        return lines.joined(separator: "\n")
    }

    public static func formatBitrate(_ bps: Int64) -> String {
        guard bps > 0 else { return "—" }
        if bps >= 1_000_000 {
            return String(format: "%.2f Mbps", Double(bps) / 1_000_000.0)
        } else if bps >= 1_000 {
            return String(format: "%.0f kbps", Double(bps) / 1_000.0)
        }
        return "\(bps) bps"
    }

    public static func formatSampleRate(_ hz: Int) -> String {
        guard hz > 0 else { return "—" }
        if hz % 1000 == 0 {
            return "\(hz / 1000) kHz (\(hz) Hz)"
        }
        return String(format: "%.1f kHz (%d Hz)", Double(hz) / 1000.0, hz)
    }

    public static func formatByteCount(_ bytes: Int) -> String {
        guard bytes > 0 else {
            return L10n.localizedFormat("silk.app.fmt.megabytes", defaultFormat: "%@ MB", "0")
        }
        let mb = Double(bytes) / (1024.0 * 1024.0)
        return L10n.localizedFormat(
            "silk.app.fmt.megabytes",
            defaultFormat: "%@ MB",
            L10n.formatDecimal(mb, fractionDigits: 1)
        )
    }

    /// Convenience overload accepting a PlayerControllable instance
    @MainActor
    public static func formattedMediaInfo(
        for player: any PlayerControllable,
        title: String? = nil,
        videoCodec: String? = nil,
        selectedAudioTrackId: Int? = nil,
        selectedSubtitleTrackId: Int? = nil
    ) -> String {
        let effTitle = title ?? (player.mediaTitle.isEmpty ? (player.currentFilePath != nil ? URL(fileURLWithPath: player.currentFilePath!).lastPathComponent : "") : player.mediaTitle)
        let effCodec = videoCodec ?? player.videoCodec
        let effAudioId = selectedAudioTrackId ?? (player.selectedAudioTrackId >= 0 ? player.selectedAudioTrackId : (player.audioTracks.first?.id ?? -1))
        let effSubId = selectedSubtitleTrackId ?? player.selectedSubtitleTrackId

        return formattedMediaInfo(
            title: effTitle,
            filePath: player.currentFilePath,
            videoWidth: player.videoWidth,
            videoHeight: player.videoHeight,
            videoFps: player.videoFps,
            videoCodec: effCodec,
            isHDRContent: player.isHDRContent,
            isDolbyVision: player.isDolbyVision,
            hdrFormatString: player.hdrFormatString,
            videoAspectRatio: player.videoAspectRatio,
            videoRotation: player.videoRotation,
            speed: player.speed,
            audioTracks: player.audioTracks,
            selectedAudioTrackId: effAudioId,
            subtitleTracks: player.subtitleTracks,
            selectedSubtitleTrackId: effSubId,
            telemetry: player.mediaTelemetry
        )
    }
}
