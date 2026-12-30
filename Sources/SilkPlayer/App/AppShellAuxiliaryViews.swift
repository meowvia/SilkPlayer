import SwiftUI
import AppKit
import SilkCoreKit

/// Thin left-edge trigger handle preserving open-source `SilkDrawerHandleRepresentable` mouse tracking.
@MainActor
public struct LeftLANSourceHandleTab: View {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var pulsePhase: Bool = false

    public let isDrawerVisible: Bool
    public let drawerWidth: CGFloat
    public var useWarmLightStyle: Bool = false
    public var isPulsingGuide: Bool = false
    public var onHoverChange: ((Bool) -> Void)? = nil
    public let action: () -> Void

    public init(
        isDrawerVisible: Bool,
        drawerWidth: CGFloat,
        useWarmLightStyle: Bool = false,
        isPulsingGuide: Bool = false,
        onHoverChange: ((Bool) -> Void)? = nil,
        action: @escaping () -> Void
    ) {
        self.isDrawerVisible = isDrawerVisible
        self.drawerWidth = drawerWidth
        self.useWarmLightStyle = useWarmLightStyle
        self.isPulsingGuide = isPulsingGuide
        self.onHoverChange = onHoverChange
        self.action = action
    }

    private var guideGlowColor: Color {
        useWarmLightStyle
            ? Color(red: 0.784, green: 0.408, blue: 0.180)
            : Color.accentColor
    }

    public var body: some View {
        HStack(spacing: 0) {
            let isLight = useWarmLightStyle
            ZStack(alignment: .leading) {
                if isPulsingGuide && !isDrawerVisible {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(guideGlowColor.opacity(reduceMotion ? 0.55 : (pulsePhase ? 0.78 : 0.22)))
                        .frame(width: reduceMotion ? 10 : (pulsePhase ? 16 : 9), height: 120)
                        .blur(radius: reduceMotion ? 5 : (pulsePhase ? 10 : 5))
                        .offset(x: -2)
                        .allowsHitTesting(false)

                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(guideGlowColor.opacity(reduceMotion ? 0.75 : (pulsePhase ? 0.92 : 0.30)))
                        .frame(width: isLight ? 8.5 : 5.5, height: 112)
                        .shadow(color: guideGlowColor.opacity(reduceMotion ? 0.6 : (pulsePhase ? 0.95 : 0.25)), radius: pulsePhase ? 8 : 3, x: 2, y: 0)
                        .allowsHitTesting(false)
                }

                SilkDrawerHandleRepresentable(
                    isDrawerVisible: isDrawerVisible,
                    isLeadingEdge: true,
                    customHandleWidth: isLight ? 8.0 : nil,
                    customFillColor: isLight
                        ? NSColor(calibratedRed: 0.941, green: 0.902, blue: 0.839, alpha: 0.96)
                        : nil,
                    customStrokeColor: isLight
                        ? NSColor(calibratedRed: 0.784, green: 0.408, blue: 0.180, alpha: 0.85)
                        : nil,
                    customArrowColor: isLight
                        ? NSColor(calibratedRed: 0.784, green: 0.408, blue: 0.180, alpha: 0.95)
                        : nil,
                    onHoverChange: onHoverChange,
                    action: action
                )
                .frame(width: 28, height: 128)
                .help(L10n.localized("silk.app.ui.media_sources", defaultValue: "Media Sources"))
                .opacity(isDrawerVisible ? 0.0 : 1.0)
                .allowsHitTesting(!isDrawerVisible)
            }
            .frame(width: 28, height: 128, alignment: .leading)
            .onAppear {
                if isPulsingGuide && !reduceMotion {
                    withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                        pulsePhase = true
                    }
                }
            }
            .onChange(of: isPulsingGuide) { _, active in
                if active && !reduceMotion {
                    pulsePhase = false
                    withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                        pulsePhase = true
                    }
                } else {
                    withAnimation(.easeOut(duration: 0.15)) {
                        pulsePhase = false
                    }
                }
            }

            Spacer()
                .allowsHitTesting(false)
        }
    }
}

@MainActor
struct OpenNetworkStreamSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var urlInput: String = ""
    @State private var userAgentInput: String = ""
    @State private var refererInput: String = ""
    @State private var showAdvancedHeaders: Bool = false
    @State private var validationError: String? = nil

    let onOpenStream: (URL, String?, String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                SilkGlassSystemIcon("antenna.radiowaves.left.and.right", size: 16, tint: .cyan)
                Text(L10n.localized("silk.app.ui.open_network_stream", defaultValue: "Open Network Stream"))
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("Pro")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color(red: 0.86, green: 0.20, blue: 0.24)))
            }

            Text(L10n.localized("silk.app.ui.enter_a_direct_media_or_live_stream_u_78f0e6", defaultValue: "Enter a direct media or live stream URL (HTTP, HTTPS, HLS .m3u8, RTSP, RTMP, UDP/RTP)."))
            .font(.system(size: 12))
            .foregroundColor(.secondary)

            TextField("https://example.com/live/stream.m3u8", text: $urlInput)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    submitStream()
                }

            DisclosureGroup(
                L10n.localized("silk.app.ui.optional_request_headers", defaultValue: "Optional Request Headers"),
                isExpanded: $showAdvancedHeaders
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("User-Agent", text: $userAgentInput)
                        .textFieldStyle(.roundedBorder)
                    TextField("Referer", text: $refererInput)
                        .textFieldStyle(.roundedBorder)
                }
                .padding(.top, 6)
            }
            .font(.system(size: 12))

            if let error = validationError {
                Text(error)
                    .font(.system(size: 11.5))
                    .foregroundColor(.red)
            }

            HStack {
                Spacer()
                Button(L10n.localized("silk.app.ui.cancel", defaultValue: "Cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(L10n.open) {
                    submitStream()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 460)
    }

    private func submitStream() {
        guard let parsedURL = MediaFileClassifier.validatedNetworkStreamURL(from: urlInput) else {
            validationError = L10n.localized("silk.app.ui.please_enter_a_valid_stream_url_start_4ee760", defaultValue: "Please enter a valid stream URL starting with http://, https://, rtsp://, rtmp://, udp://, or rtp://.")
            return
        }
        let ua = userAgentInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let ref = refererInput.trimmingCharacters(in: .whitespacesAndNewlines)
        validationError = nil
        dismiss()
        onOpenStream(parsedURL, ua.isEmpty ? nil : ua, ref.isEmpty ? nil : ref)
    }
}
