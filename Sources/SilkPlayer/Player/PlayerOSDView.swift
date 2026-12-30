import SwiftUI
import AppKit
import SilkCoreKit

/// On-Screen Display (OSD) overlay for seek and playback status.
@MainActor
public struct PlayerOSDView: View {
    public let notification: OSDNotification
    public let isCompact: Bool

    public init(notification: OSDNotification, isCompact: Bool = false) {
        self.notification = notification
        self.isCompact = isCompact
    }

    public var body: some View {
        Group {
            switch notification {
            case .volume:
                // Volume is exclusively displayed on the right-side vertical HUD
                EmptyView()
            case .seek(let target, let offset, let duration, let isFrameStep):
                seekHUD(target: target, offset: offset, duration: duration, isFrameStep: isFrameStep)
            case .playPause(let isPlaying):
                playPauseHUD(isPlaying: isPlaying)
            case .track(let type, let title):
                trackHUD(type: type, title: title)
            case .pictureAdjustment(let name, let value):
                pictureAdjustmentHUD(name: name, value: value)
            case .screenshot(let filename):
                screenshotHUD(filename: filename)
            case .liveChannel(let channelName, let lineName, let canonicalKey, let logoUrl, let customLogoPath):
                liveChannelHUD(
                    channelName: channelName,
                    lineName: lineName,
                    canonicalKey: canonicalKey,
                    logoUrl: logoUrl,
                    customLogoPath: customLogoPath
                )
            }
        }
        .allowsHitTesting(false)
        .transition(.asymmetric(
            insertion: .scale(scale: 0.94).combined(with: .opacity),
            removal: .opacity
        ))
    }

    private var capsuleBackground: some View {
        ZStack {
            Capsule().fill(.ultraThinMaterial)
            Capsule().fill(Color.black.opacity(0.36))
        }
    }

    private var capsuleBorder: some View {
        Capsule()
            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
    }

    private var roundedCardBackground: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.38))
        }
    }

    private var roundedCardBorder: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
    }

    private func screenshotHUD(filename: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(red: 0.30, green: 0.85, blue: 0.54))

            VStack(alignment: .leading, spacing: 1.5) {
                Text(L10n.localized("silk.app.ui.screenshot_saved", defaultValue: "Screenshot Saved"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.95))

                if !isCompact && !filename.isEmpty {
                    Text(filename)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(.white.opacity(0.58))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(roundedCardBackground)
        .overlay(roundedCardBorder)
        .shadow(color: Color.black.opacity(0.28), radius: 12, x: 0, y: 4)
    }

    // MARK: - Seek OSD HUD
    public static func formatSeekOffset(_ offset: Double) -> String {
        let rounded = (offset * 10.0).rounded() / 10.0
        let normalized = abs(rounded) < 0.05 ? 0.0 : rounded
        let sign = normalized >= 0 ? "+" : ""
        if abs(normalized - normalized.rounded()) < 0.05 {
            return String(format: "%@%.0fs", sign, normalized)
        }
        return String(format: "%@%.1fs", sign, normalized)
    }

    private func seekHUD(target: Double, offset: Double, duration: Double, isFrameStep: Bool) -> some View {
        HStack(alignment: .center, spacing: 7) {
            Image(systemName: offset >= 0 ? "forward.fill" : "backward.fill")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))

            if isFrameStep {
                Text(offset >= 0 ? L10n.localized("silk.app.ui.1_frame", defaultValue: "+1 Frame") : L10n.localized("silk.app.ui.1_frame_2", defaultValue: "-1 Frame"))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundColor(.white.opacity(0.96))
            } else if abs(offset) > 0.0001 {
                HStack(alignment: .center, spacing: 5) {
                    Text(Self.formatSeekOffset(offset))
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundColor(.white.opacity(0.96))

                    Text("·")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.50))

                    if !isCompact && duration > 0 {
                        Text("\(formatPlaybackTime(target)) / \(formatPlaybackTime(duration))")
                            .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundColor(.white.opacity(0.84))
                            .lineLimit(1)
                    } else {
                        Text(formatPlaybackTime(target))
                            .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundColor(.white.opacity(0.84))
                            .lineLimit(1)
                    }
                }
            } else if !isCompact && duration > 0 {
                Text("\(formatPlaybackTime(target)) / \(formatPlaybackTime(duration))")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundColor(.white.opacity(0.96))
                    .lineLimit(1)
            } else {
                Text(formatPlaybackTime(target))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundColor(.white.opacity(0.96))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(capsuleBackground)
        .overlay(capsuleBorder)
        .shadow(color: Color.black.opacity(0.28), radius: 12, x: 0, y: 4)
    }

    // MARK: - Play / Pause OSD HUD
    private func playPauseHUD(isPlaying: Bool) -> some View {
        HStack(spacing: 7) {
            Image(systemName: isPlaying ? "play.fill" : "pause.fill")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.94))

            Text(isPlaying ? L10n.play : L10n.pause)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(.white.opacity(0.95))
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(capsuleBackground)
        .overlay(capsuleBorder)
        .shadow(color: Color.black.opacity(0.28), radius: 12, x: 0, y: 4)
    }

    // MARK: - Track Selection OSD HUD
    private func trackHUD(type: String, title: String) -> some View {
        let isSub = (type == "sub" || type == "sub_added")
        let typeLabel: String = switch type {
        case "sub":
            L10n.localized("silk.osd.track.subtitle", defaultValue: "Subtitle")
        case "sub_added":
            L10n.localized("silk.osd.track.subtitle_added", defaultValue: "Subtitle Added")
        default:
            L10n.localized("silk.osd.track.audio", defaultValue: "Audio")
        }
        return HStack(spacing: 7) {
            Image(systemName: isSub ? "captions.bubble.fill" : "waveform")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.84))

            if !isCompact {
                Text(typeLabel)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.56))
                    .fixedSize()
            }

            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(.white.opacity(0.95))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(capsuleBackground)
        .overlay(capsuleBorder)
        .shadow(color: Color.black.opacity(0.28), radius: 12, x: 0, y: 4)
    }

    // MARK: - Picture Adjustment OSD HUD
    private func pictureAdjustmentHUD(name: String, value: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.84))

            Text(name)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.66))
                .lineLimit(1)

            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundColor(.white.opacity(0.96))
                .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(capsuleBackground)
        .overlay(capsuleBorder)
        .shadow(color: Color.black.opacity(0.28), radius: 12, x: 0, y: 4)
    }

    // MARK: - Live Channel Blind Switch OSD HUD
    private func liveChannelHUD(
        channelName: String,
        lineName: String,
        canonicalKey: String,
        logoUrl: String?,
        customLogoPath: String?
    ) -> some View {
        let placeholderChannel = SilkLiveChannel(
            id: canonicalKey,
            sourceId: "",
            canonicalKey: canonicalKey,
            name: channelName,
            groupName: "",
            tvgLogoUrl: logoUrl,
            customLogoPath: customLogoPath
        )
        return HStack(spacing: 9) {
            SilkLiveChannelLogoView(
                channel: placeholderChannel,
                theme: .shenghui,
                size: 26,
                cornerRadius: 6
            )

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(red: 0.94, green: 0.25, blue: 0.25))
                        .frame(width: 5.5, height: 5.5)
                    Text(channelName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.96))
                        .lineLimit(1)
                }

                if !isCompact && !lineName.isEmpty {
                    Text(lineName)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.60))
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(roundedCardBackground)
        .overlay(roundedCardBorder)
        .shadow(color: Color.black.opacity(0.28), radius: 12, x: 0, y: 4)
    }
}
