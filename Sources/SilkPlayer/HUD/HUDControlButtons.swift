import SwiftUI
import AppKit
import SilkCoreKit

// MARK: - Instant Responsive Micro-Tooltip Modifier
@MainActor
public struct HUDMicroTooltipModifier: ViewModifier {
    let text: String
    var edge: VerticalEdge = .top
    var horizontalAlignment: HorizontalAlignment = .center

    @State private var isHovered: Bool = false
    @State private var isVisible: Bool = false
    @State private var timerTask: Task<Void, Never>? = nil

    private var resolvedAlignment: Alignment {
        switch (edge, horizontalAlignment) {
        case (.top, .leading): return .topLeading
        case (.top, .trailing): return .topTrailing
        case (.top, _): return .top
        case (.bottom, .leading): return .bottomLeading
        case (.bottom, .trailing): return .bottomTrailing
        case (.bottom, _): return .bottom
        }
    }

    public func body(content: Content) -> some View {
        content
            .onHover { hovering in
                isHovered = hovering
                timerTask?.cancel()
                if hovering && !text.isEmpty {
                    timerTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 200_000_000) // 0.20s natural debounce
                        guard !Task.isCancelled, isHovered else { return }
                        withAnimation(.easeOut(duration: 0.15)) {
                            isVisible = true
                        }
                    }
                } else {
                    timerTask?.cancel()
                    if isVisible {
                        withAnimation(.easeIn(duration: 0.10)) {
                            isVisible = false
                        }
                    }
                }
            }
            .overlay(alignment: resolvedAlignment) {
                if isVisible && !text.isEmpty {
                    Text(text)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.95))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 4)
                        .background(
                            ZStack {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(.ultraThinMaterial)
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.black.opacity(0.72))
                            }
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.6)
                        )
                        .shadow(color: Color.black.opacity(0.35), radius: 6, x: 0, y: 2)
                        .offset(y: edge == .top ? -32 : 34)
                        .allowsHitTesting(false)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.95)),
                            removal: .opacity
                        ))
                        .zIndex(9999)
                }
            }
    }
}

extension View {
    @MainActor
    public func hudTooltip(
        _ text: String,
        edge: VerticalEdge = .top,
        horizontalAlignment: HorizontalAlignment = .center
    ) -> some View {
        self.modifier(
            HUDMicroTooltipModifier(
                text: text,
                edge: edge,
                horizontalAlignment: horizontalAlignment
            )
        )
    }
}

@MainActor
public struct SilkFluidSpringButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.94
    var pressedOpacity: CGFloat = 0.88

    public init(pressedScale: CGFloat = 0.94, pressedOpacity: CGFloat = 0.88) {
        self.pressedScale = pressedScale
        self.pressedOpacity = pressedOpacity
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .opacity(configuration.isPressed ? pressedOpacity : 1.0)
            .animation(.interactiveSpring(response: 0.22, dampingFraction: 0.68), value: configuration.isPressed)
    }
}

@MainActor
struct HUDTransportButton: View {
    let icon: String
    var size: CGFloat = 14
    var weight: Font.Weight = .regular
    var color: Color = .white
    var disabled: Bool = false
    var helpText: String = ""
    var tooltipHorizontalAlignment: HorizontalAlignment = .center
    var action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            SilkGlassSystemIcon(icon, size: max(19.5, size + 6.0), tint: color)
                .frame(width: 30, height: 30)
                .background(
                    Circle()
                        .fill(Color.white.opacity(isHovered ? 0.14 : 0.0))
                )
                .contentShape(Circle())
        }
        .buttonStyle(SilkFluidSpringButtonStyle(pressedScale: 0.93, pressedOpacity: 0.86))
        .frame(width: 30, height: 30)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : (isHovered ? 1.0 : 0.96))
        .scaleEffect(isHovered && !disabled ? 1.08 : 1.0)
        .animation(.spring(response: 0.20, dampingFraction: 0.75), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
        .hudTooltip(helpText, edge: .top, horizontalAlignment: tooltipHorizontalAlignment)
    }
}

@MainActor
struct HUDMenuButton<Content: View>: View {
    let icon: String
    var size: CGFloat = 14
    var weight: Font.Weight = .medium
    var color: Color = .white
    var isActive: Bool = false
    var helpText: String = ""
    var tooltipHorizontalAlignment: HorizontalAlignment = .center
    @ViewBuilder let content: () -> Content

    @State private var isHovered = false

    var body: some View {
        Menu {
            content()
        } label: {
            Image(nsImage: SilkGlassIconRenderer.renderedSystemNSImage(
                icon,
                pointSize: max(19.5, size + 6.0),
                tint: isActive ? .cyan : color,
                isActive: isActive
            ))
            .frame(width: 30, height: 30)
                .background(
                    Circle()
                        .fill(Color.white.opacity(isHovered ? 0.16 : (isActive ? 0.12 : 0.0)))
                )
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 30, height: 30)
        .fixedSize()
        .opacity(isHovered || isActive ? 1.0 : 0.96)
        .scaleEffect(isHovered ? 1.08 : 1.0)
        .animation(.spring(response: 0.20, dampingFraction: 0.75), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
        .hudTooltip(helpText, edge: .top, horizontalAlignment: tooltipHorizontalAlignment)
    }
}

@MainActor
struct HUDMoreMenuButton<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var isHovered = false

    var body: some View {
        Menu {
            content()
        } label: {
            Image(nsImage: SilkGlassIconRenderer.renderedNSImage(
                for: .moreActions,
                pointSize: 20,
                tint: .white.opacity(0.96)
            ))
            .frame(width: 30, height: 30)
                .background(
                    Circle()
                        .fill(Color.white.opacity(isHovered ? 0.16 : 0.0))
                )
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 30, height: 30)
        .fixedSize()
        .opacity(isHovered ? 1.0 : 0.96)
        .scaleEffect(isHovered ? 1.08 : 1.0)
        .animation(.spring(response: 0.20, dampingFraction: 0.75), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
        .hudTooltip(L10n.localized("silk.app.ui.more_controls", defaultValue: "More Controls"), edge: .top)
    }
}

@MainActor
struct HUDSpeedMenuButton: View {
    @ObservedObject var player: PlayerCore
    @State private var isHovered = false
    @AppStorage(SilkLibraryTheme.userDefaultsKey) private var selectedThemeRaw: String = SilkLibraryTheme.shenghui.rawValue

    private var currentTheme: SilkLibraryTheme {
        SilkLibraryTheme(rawValue: selectedThemeRaw) ?? .shenghui
    }

    private var isMusicMode: Bool {
        player.isAudioOnly
    }

    var body: some View {
        Menu {
            ForEach([0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                Button {
                    player.setSpeed(rate)
                } label: {
                    let isSelected = abs(player.speed - rate) < 0.04
                    let title = speedOptionTitle(for: rate)
                    if isSelected {
                        Label(title, systemImage: "checkmark")
                    } else {
                        Text(title)
                    }
                }
            }
        } label: {
            Text(speedPillText)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(pillForegroundColor)
                .frame(minWidth: 32)
                .frame(height: 26)
                .padding(.horizontal, 4)
                .background(
                    Capsule()
                        .fill(pillBackgroundColor)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(pillBorderColor, lineWidth: 0.6)
                )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .scaleEffect(isHovered ? 1.06 : 1.0)
        .animation(.spring(response: 0.20, dampingFraction: 0.75), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
        .hudTooltip(
            player.isAudioOnly ? "" : L10n.localized("silk.app.ui.playback_speed_click_to_choose", defaultValue: "Playback Speed (Click to choose)"),
            edge: .top,
            horizontalAlignment: .leading
        )
        .help(L10n.localizedFormat(
            "silk.app.fmt.playback_speed_tooltip",
            defaultFormat: "Playback Speed: %@ (Click to choose)",
            String(format: "%.2fx", player.speed)
        ))
    }

    private func speedOptionTitle(for rate: Double) -> String {
        let suffix = rate == 1.0 ? " (\(L10n.speedNormal))" : ""
        return "\(String(format: "%.2fx", rate))\(suffix)"
    }

    private var pillForegroundColor: Color {
        if player.speed != 1.0 {
            return isMusicMode ? currentTheme.accentColor : .cyan
        }
        if isMusicMode {
            return currentTheme.primaryText
        }
        return .white.opacity(isHovered ? 0.88 : 0.52)
    }

    private var pillBackgroundColor: Color {
        if isMusicMode {
            if player.speed != 1.0 {
                return currentTheme.accentColor.opacity(0.18)
            }
            return isHovered ? currentTheme.pillSurface : Color.clear
        }
        if player.speed != 1.0 {
            return Color.cyan.opacity(isHovered ? 0.22 : 0.14)
        }
        return Color.white.opacity(isHovered ? 0.12 : 0.04)
    }

    private var pillBorderColor: Color {
        if isMusicMode {
            return player.speed != 1.0 ? currentTheme.accentColor.opacity(0.4) : currentTheme.borderColor
        }
        return player.speed != 1.0 ? Color.cyan.opacity(0.45) : Color.white.opacity(isHovered ? 0.22 : 0.10)
    }

    private var speedPillText: String {
        if player.speed == 1.0 {
            return "1.0x"
        } else if player.speed.truncatingRemainder(dividingBy: 0.1) < 0.01 {
            return String(format: "%.1fx", player.speed)
        } else {
            return String(format: "%.2fx", player.speed)
        }
    }
}

@MainActor
struct HUDTopBarSegmentedActionCapsule: View {
    let showPin: Bool
    let isPinned: Bool
    let pinHelpText: String
    let returnHelpText: String
    let onTogglePin: () -> Void
    let onReturn: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if showPin {
                HUDTopBarSegmentButton(
                    icon: isPinned ? "pin.fill" : "pin",
                    iconSize: 13.5,
                    isActive: isPinned,
                    helpText: pinHelpText,
                    tooltipAlignment: .center,
                    hitWidth: 30,
                    visualOffsetX: 1,
                    action: onTogglePin
                )
            }

            HUDTopBarSegmentButton(
                icon: "arrow.uturn.backward",
                iconSize: 13,
                isActive: false,
                helpText: returnHelpText,
                tooltipAlignment: .trailing,
                hitWidth: 31,
                visualOffsetX: showPin ? 1 : 0,
                action: onReturn
            )
            .overlay(alignment: .leading) {
                if showPin {
                    Rectangle()
                        .fill(Color.white.opacity(0.14))
                        .frame(width: 1, height: 12)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: 28)
        .background(
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(Color.black.opacity(0.32))
            }
        )
        .overlay(
            Capsule().strokeBorder(Color.white.opacity(0.13), lineWidth: 0.65)
        )
        .shadow(color: Color.black.opacity(0.24), radius: 6, x: 0, y: 2)
    }
}

@MainActor
private struct HUDTopBarSegmentButton: View {
    let icon: String
    let iconSize: CGFloat
    let isActive: Bool
    let helpText: String
    var tooltipAlignment: HorizontalAlignment = .center
    var hitWidth: CGFloat = 28
    var visualOffsetX: CGFloat = 0
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Image(systemName: icon)
                    .font(.system(size: iconSize, weight: .medium))
                    .foregroundStyle(isActive ? Color.cyan : Color.white.opacity(isHovered ? 0.98 : 0.86))
                    .frame(width: 24, height: 22)
                    .background(
                        Capsule()
                            .fill(
                                isActive
                                    ? Color.cyan.opacity(isHovered ? 0.26 : 0.18)
                                    : Color.white.opacity(isHovered ? 0.14 : 0.0)
                            )
                    )
                    .offset(x: visualOffsetX)
            }
            .frame(width: hitWidth, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(SilkFluidSpringButtonStyle(pressedScale: 0.93, pressedOpacity: 0.86))
        .onHover { hovering in
            isHovered = hovering
        }
        .hudTooltip(helpText, edge: .bottom, horizontalAlignment: tooltipAlignment)
    }
}

@MainActor
struct HUDCircleButton: View {
    let icon: String
    var isActive: Bool = false
    var helpText: String = ""
    var tooltipHorizontalAlignment: HorizontalAlignment = .center
    var action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            SilkGlassSystemIcon(icon, size: 17, tint: isActive ? .cyan : .white.opacity(0.96), isActive: isActive)
                .frame(width: 30, height: 30)
                .background(
                    ZStack {
                        Circle()
                            .fill(.ultraThinMaterial)
                        if isActive {
                            Circle()
                                .fill(Color.cyan.opacity(0.25))
                        } else {
                            Circle()
                                .fill(Color.black.opacity(0.20))
                        }
                    }
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isActive
                                ? Color.cyan.opacity(0.65)
                                : Color.white.opacity(isHovered ? 0.35 : 0.18),
                            lineWidth: 0.75
                        )
                )
                .shadow(color: Color.black.opacity(0.25), radius: 6, x: 0, y: 2)
                .scaleEffect(isHovered ? 1.06 : 1.0)
                .animation(.spring(response: 0.22, dampingFraction: 0.75), value: isHovered)
        }
        .buttonStyle(SilkFluidSpringButtonStyle(pressedScale: 0.93, pressedOpacity: 0.88))
        .onHover { hovering in
            isHovered = hovering
        }
        .hudTooltip(helpText, edge: .bottom, horizontalAlignment: tooltipHorizontalAlignment)
    }
}

@MainActor
struct HUDReturnCapsuleButton: View {
    var helpText: String = ""
    var action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            SilkGlassSystemIcon("arrow.uturn.backward", size: 15, tint: .white.opacity(isHovered ? 1.0 : 0.96))
                .frame(width: 30, height: 30)
                .background(
                    ZStack {
                        Circle()
                            .fill(.ultraThinMaterial)
                        Circle()
                            .fill(Color.black.opacity(isHovered ? 0.35 : 0.22))
                    }
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            Color.white.opacity(isHovered ? 0.38 : 0.18),
                            lineWidth: 0.75
                        )
                )
                .shadow(color: Color.black.opacity(0.25), radius: 6, x: 0, y: 2)
                .scaleEffect(isHovered ? 1.06 : 1.0)
                .animation(.spring(response: 0.22, dampingFraction: 0.75), value: isHovered)
        }
        .buttonStyle(SilkFluidSpringButtonStyle(pressedScale: 0.93, pressedOpacity: 0.88))
        .onHover { hovering in
            isHovered = hovering
        }
        .hudTooltip(helpText.isEmpty ? L10n.localized("silk.app.ui.return_esc_cmd_w", defaultValue: "Return (Esc / Cmd+W)") : helpText, edge: .bottom)
    }
}

// MARK: - Dark Appearance Anchor & Action Style for HUD Popovers
@MainActor
struct HUDPopoverDarkAppearanceAnchor: NSViewRepresentable {
    final class AppearanceLockView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyDarkAppearance()
        }

        func applyDarkAppearance() {
            guard let window else { return }
            if window.appearance?.name != .darkAqua {
                window.appearance = NSAppearance(named: .darkAqua)
            }
        }
    }

    func makeNSView(context: Context) -> AppearanceLockView {
        let view = AppearanceLockView(frame: .zero)
        DispatchQueue.main.async {
            view.applyDarkAppearance()
        }
        return view
    }

    func updateNSView(_ nsView: AppearanceLockView, context: Context) {
        nsView.applyDarkAppearance()
    }
}

@MainActor
private struct HUDPopoverActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.white.opacity(isEnabled ? 0.92 : 0.45))
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.24 : (isHovered && isEnabled ? 0.18 : 0.11)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.white.opacity(isEnabled ? 0.16 : 0.08), lineWidth: 0.7)
            )
            .opacity(isEnabled ? 1.0 : 0.55)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .onHover { isHovered = $0 }
    }
}

@MainActor
struct HUDSubtitlePopoverButton: View {
    @ObservedObject var player: PlayerCore
    @State private var isHovered = false
    @State private var isPopoverPresented = false

    private var hasSubtitles: Bool { !player.subtitleTracks.isEmpty }
    private var isSubtitleActive: Bool { player.hasActiveSoftSubtitleTrack }

    var body: some View {
        Button {
            isPopoverPresented.toggle()
        } label: {
            Image(nsImage: SilkGlassIconRenderer.renderedSystemNSImage(
                "captions.bubble",
                pointSize: 20,
                tint: isSubtitleActive ? .cyan : (hasSubtitles ? .white.opacity(0.55) : .white.opacity(0.35)),
                isActive: isSubtitleActive
            ))
            .frame(width: 30, height: 30)
            .background(
                Circle()
                    .fill(Color.white.opacity((isHovered || isPopoverPresented) ? 0.16 : (isSubtitleActive ? 0.12 : 0.0)))
            )
            .contentShape(Circle())
        }
        .buttonStyle(SilkFluidSpringButtonStyle(pressedScale: 0.93, pressedOpacity: 0.86))
        .frame(width: 30, height: 30)
        .fixedSize()
        .opacity(isHovered || isSubtitleActive || isPopoverPresented ? 1.0 : 0.96)
        .scaleEffect(isHovered ? 1.08 : 1.0)
        .animation(.spring(response: 0.20, dampingFraction: 0.75), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
        .hudTooltip(
            isPopoverPresented ? "" : L10n.localized("silk.app.ui.subtitle_track_selection_s", defaultValue: "Subtitle Track Selection (S)"),
            edge: .top,
            horizontalAlignment: .center
        )
        .popover(isPresented: $isPopoverPresented, arrowEdge: .top) {
            HUDSubtitlePopoverContent(player: player, isPresented: $isPopoverPresented)
                .background(HUDPopoverDarkAppearanceAnchor())
                .preferredColorScheme(.dark)
                .environment(\.colorScheme, .dark)
        }
        .onChange(of: isPopoverPresented) { _, presented in
            player.isSubtitlePopoverVisible = presented
            if !presented {
                player.isAdjustingSubtitlePosition = false
            }
        }
        .onDisappear {
            isPopoverPresented = false
            player.isSubtitlePopoverVisible = false
            player.isAdjustingSubtitlePosition = false
        }
    }
}

@MainActor
private struct HUDSubtitlePopoverContent: View {
    @ObservedObject var player: PlayerCore
    @Binding var isPresented: Bool

    private var hasSubtitles: Bool { !player.subtitleTracks.isEmpty }
    private var isSubtitleActive: Bool { player.hasActiveSoftSubtitleTrack }
    private var canAdjustScale: Bool { isSubtitleActive && !player.isActiveSubtitleBitmapBased }

    private var delayText: String {
        abs(player.subtitleDelay) < 0.05 ? "0.0s" : String(format: "%+.1fs", player.subtitleDelay)
    }

    private var scaleText: String {
        if isSubtitleActive && player.isActiveSubtitleBitmapBased {
            return L10n.localized("silk.app.ui.bitmap", defaultValue: "Bitmap")
        }
        return "\(Int(round(player.subtitleScale * 100)))%"
    }

    private var positionText: String {
        abs(player.subtitleVerticalOffset) < 0.01 ? "0%" : String(format: "%+.0f%%", player.subtitleVerticalOffset * 100.0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(L10n.localized("silk.app.ui.subtitles", defaultValue: "Subtitles"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.95))
                Spacer()
                if hasSubtitles {
                    Button(isSubtitleActive ? L10n.turnOffSubtitles : L10n.turnOnSubtitles) {
                        if isSubtitleActive {
                            player.setSubtitleTrack(id: 0, notifyOSD: true)
                        } else {
                            player.enableSubtitles(notifyOSD: true)
                        }
                    }
                    .buttonStyle(HUDPopoverActionButtonStyle())
                    .font(.system(size: 11, weight: .medium))
                }
                Button(L10n.localized("silk.cmd.add_external_subtitle_short", defaultValue: "+ Load")) {
                    isPresented = false
                    player.openSubtitleDialog()
                }
                .buttonStyle(HUDPopoverActionButtonStyle())
                .font(.system(size: 11, weight: .medium))
            }

            if hasSubtitles {
                Divider().opacity(0.28)

                // Continuous subtitle delay controls (popover stays open for rapid clicks)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.subtitleDelay)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.65))
                        Spacer()
                        Text(delayText)
                            .font(.system(size: 11.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(abs(player.subtitleDelay) >= 0.05 ? Color.cyan : Color.white.opacity(0.92))
                        Button(L10n.localized("silk.app.ui.reset", defaultValue: "Reset")) {
                            player.resetSubtitleDelay()
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(abs(player.subtitleDelay) < 0.05 ? 0.35 : 0.78))
                        .disabled(abs(player.subtitleDelay) < 0.05)
                    }

                    HStack(spacing: 6) {
                        ForEach([-0.5, -0.1, 0.1, 0.5], id: \.self) { delta in
                            Button {
                                player.adjustSubtitleDelay(by: delta)
                            } label: {
                                Text(delta > 0 ? String(format: "+%.1fs", delta) : String(format: "%.1fs", delta))
                                    .font(.system(size: 11, weight: .medium))
                                    .monospacedDigit()
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(HUDPopoverActionButtonStyle())
                        }
                    }
                }
                .disabled(!isSubtitleActive)
                .opacity(isSubtitleActive ? 1.0 : 0.45)

                // Continuous subtitle scale controls
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.subtitleScale)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.65))
                        Spacer()
                        Text(scaleText)
                            .font(.system(size: 11.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(abs(player.subtitleScale - 1.0) >= 0.04 ? Color.cyan : Color.white.opacity(0.92))
                        Button(L10n.localized("silk.app.ui.reset", defaultValue: "Reset")) {
                            player.resetSubtitleScale()
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity((!canAdjustScale || abs(player.subtitleScale - 1.0) < 0.04) ? 0.35 : 0.78))
                        .disabled(!canAdjustScale || abs(player.subtitleScale - 1.0) < 0.04)
                    }

                    HStack(spacing: 6) {
                        Button {
                            player.adjustSubtitleScale(by: -0.05)
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 14, height: 14)
                        }
                        .buttonStyle(HUDPopoverActionButtonStyle())

                        Slider(
                            value: Binding(
                                get: { min(1.8, max(0.6, player.subtitleScale)) },
                                set: { player.setSubtitleScale($0) }
                            ),
                            in: 0.6...1.8,
                            step: 0.05
                        )
                        .controlSize(.small)
                        .tint(.cyan)

                        Button {
                            player.adjustSubtitleScale(by: 0.05)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 14, height: 14)
                        }
                        .buttonStyle(HUDPopoverActionButtonStyle())
                    }
                }
                .disabled(!canAdjustScale)
                .opacity(canAdjustScale ? 1.0 : 0.45)

                // Continuous subtitle vertical position controls (allows moving into bottom black bar)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.subtitlePosition)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.65))
                        Spacer()
                        Text(positionText)
                            .font(.system(size: 11.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(abs(player.subtitleVerticalOffset) >= 0.01 ? Color.cyan : Color.white.opacity(0.92))
                        Button(L10n.localized("silk.app.ui.reset", defaultValue: "Reset")) {
                            player.isAdjustingSubtitlePosition = true
                            player.resetSubtitleVerticalOffset()
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity((!isSubtitleActive || abs(player.subtitleVerticalOffset) < 0.01) ? 0.35 : 0.78))
                        .disabled(!isSubtitleActive || abs(player.subtitleVerticalOffset) < 0.01)
                    }

                    HStack(spacing: 6) {
                        Button {
                            player.isAdjustingSubtitlePosition = true
                            player.adjustSubtitleVerticalOffset(by: -0.05)
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 14, height: 14)
                        }
                        .buttonStyle(HUDPopoverActionButtonStyle())

                        Slider(
                            value: Binding(
                                get: { min(1.0, max(-1.0, player.subtitleVerticalOffset)) },
                                set: {
                                    player.isAdjustingSubtitlePosition = true
                                    player.setSubtitleVerticalOffset($0)
                                }
                            ),
                            in: -1.0...1.0,
                            step: 0.05,
                            onEditingChanged: { editing in
                                if editing {
                                    player.isAdjustingSubtitlePosition = true
                                }
                            }
                        )
                        .controlSize(.small)
                        .tint(.cyan)

                        Button {
                            player.isAdjustingSubtitlePosition = true
                            player.adjustSubtitleVerticalOffset(by: 0.05)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 14, height: 14)
                        }
                        .buttonStyle(HUDPopoverActionButtonStyle())
                    }
                }
                .disabled(!isSubtitleActive)
                .opacity(isSubtitleActive ? 1.0 : 0.45)

                Divider().opacity(0.28)

                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(player.subtitleTracks) { track in
                            let isSelected = track.id == player.selectedSubtitleTrackId
                            Button {
                                player.setSubtitleTrack(id: track.id, notifyOSD: true)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: isSelected ? "checkmark" : "")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .frame(width: 12)
                                        .foregroundStyle(isSelected ? Color.cyan : .clear)
                                    Text(track.displayName)
                                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(Color.white.opacity(isSelected ? 0.96 : 0.84))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(isSelected ? Color.cyan.opacity(0.18) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 150)
            } else {
                Divider().opacity(0.28)
                Text(L10n.localized("silk.app.ui.no_embedded_subtitles", defaultValue: "No Embedded Subtitles"))
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 6)
            }
        }
        .padding(12)
        .frame(width: 282)
        .background(Color.black.opacity(0.24))
    }
}
