import SwiftUI
import AppKit
import SilkCoreKit

/// Native macOS Settings View for SilkPlayer.
/// 560 × 540 pt clean architecture organized into 4 tabs:
/// 1. 通用 (General) - Appearance, Language, Window Mode, Screenshots
/// 2. 播放 (Playback) - Auto-play, Continuous Playback, Dual Playlist, Resume, History, Gestures
/// 3. 局域网 (LAN) - Media Library Switches, Protocol Overview, Local Index Status
/// 4. 关于 (About) - Version Info, Slogan, License Activation & Purchase, Spec Overview, Action Links
public struct SilkSettingsView: View {
    @Bindable var settings = AppSettings.shared
    @Bindable var updateService = UpdateService.shared
    @ObservedObject var licenseEngine = SilkProLicenseEngine.shared
    @ObservedObject var libraryEngine = SilkMediaLibraryEngine.shared
    @ObservedObject var scraperService = SilkMetadataScraperService.shared
    @StateObject var audioCapability = SilkAudioOutputCapabilityMonitor()
    @AppStorage(SilkLibraryTheme.userDefaultsKey) var selectedThemeRaw: String = SilkLibraryTheme.shenghui.rawValue

    @State private var selectedTab: Int = 0
    @State private var didFinishInitialSizing: Bool = false
    @State var showHistoryClearedAlert: Bool = false
    @State var posterCacheBytes: Int64 = 0
    @State var licenseKeyInput: String = ""
    @State var showPurchasePendingAlert: Bool = false
    @State var isCustomSeekStepMode: Bool = false
    @State var customSeekStepText: String = "5.0"
    @FocusState var isCustomSeekStepFocused: Bool

    static let seekStepPresets: [Double] = [5.0, 10.0, 15.0, 30.0]

    var isCustomSeekStepExpanded: Bool {
        isCustomSeekStepMode || !Self.seekStepPresets.contains(where: { abs($0 - settings.shortSeekStep) < 0.01 })
    }

    var seekStepPickerBinding: Binding<Double> {
        Binding(
            get: {
                if isCustomSeekStepExpanded {
                    return -1.0
                }
                return Self.seekStepPresets.first(where: { abs($0 - settings.shortSeekStep) < 0.01 }) ?? -1.0
            },
            set: { newValue in
                if newValue < 0 {
                    isCustomSeekStepMode = true
                    customSeekStepText = String(format: "%.1f", settings.shortSeekStep)
                } else {
                    isCustomSeekStepMode = false
                    settings.shortSeekStep = AppSettings.normalizedSeekStep(newValue)
                    customSeekStepText = String(format: "%.1f", settings.shortSeekStep)
                }
            }
        )
    }

    var customSeekStepStepperBinding: Binding<Double> {
        Binding(
            get: { settings.shortSeekStep },
            set: { newValue in
                let normalized = AppSettings.normalizedSeekStep(newValue)
                settings.shortSeekStep = normalized
                customSeekStepText = String(format: "%.1f", normalized)
            }
        )
    }

    func commitCustomSeekStepText() {
        let trimmed = customSeekStepText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsed = Double(trimmed) {
            let normalized = AppSettings.normalizedSeekStep(parsed)
            settings.shortSeekStep = normalized
            customSeekStepText = String(format: "%.1f", normalized)
        } else {
            customSeekStepText = String(format: "%.1f", settings.shortSeekStep)
        }
    }

    // Unified Settings Layout Constants
    let sectionOuterSpacing: CGFloat = 12
    let sectionHeaderSpacing: CGFloat = 5
    let tabTopPadding: CGFloat = 10
    let tabBottomPadding: CGFloat = 16
    let tabHorizontalPadding: CGFloat = 24
    let uniformPickerWidth: CGFloat = 156

    var currentTheme: SilkLibraryTheme {
        SilkLibraryTheme(rawValue: selectedThemeRaw) ?? .shenghui
    }

    var isProThemed: Bool {
        licenseEngine.isProActive
    }

    private var isIceBlue: Bool {
        isProThemed && currentTheme.isIceBlue
    }

    var isLightPro: Bool {
        isProThemed && currentTheme.isLight
    }

    var primaryTextColor: Color {
        isProThemed ? currentTheme.primaryText : .primary
    }

    var secondaryTextColor: Color {
        isProThemed ? currentTheme.secondaryText : .secondary
    }

    private var dividerOpacity: Double {
        isProThemed ? (currentTheme.isLight ? 0.35 : 0.20) : 0.12
    }

    public init() {}

    @ViewBuilder
    private var settingsBackgroundLayer: some View {
        if isLightPro {
            currentTheme.backgroundBase
                .edgesIgnoringSafeArea(.all)
        } else if isIceBlue {
            VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
                .edgesIgnoringSafeArea(.all)

            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.12, blue: 0.22).opacity(0.48),
                    Color(red: 0.02, green: 0.05, blue: 0.10).opacity(0.62)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .edgesIgnoringSafeArea(.all)

            RadialGradient(
                colors: [
                    Color(red: 0.05, green: 0.85, blue: 1.0).opacity(0.14),
                    Color.clear
                ],
                center: .topLeading,
                startRadius: 30,
                endRadius: 480
            )
            .edgesIgnoringSafeArea(.all)
        } else {
            VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
                .edgesIgnoringSafeArea(.all)
        }
    }

    private var settingsMainStack: some View {
        VStack(spacing: 0) {
            // Centered macOS Segmented Toolbar Header
            topTabBar
                .padding(.top, 12)
                .padding(.bottom, 8)

            Divider()
                .opacity(isProThemed ? (currentTheme.isLight ? 0.35 : 0.20) : 0.25)

            // Tab Content Body (Deterministic non-scrolling height, anchored to top)
            tabContent
                .frame(width: 580, alignment: .top)
        }
        .frame(width: 580, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: SettingsContentHeightKey.self, value: geo.size.height)
            }
        )
    }

    private var settingsCoreContainer: some View {
        ZStack(alignment: .top) {
            settingsBackgroundLayer
            settingsMainStack
        }
        .frame(width: 580)
        .frame(maxHeight: .infinity, alignment: .top)
        .onPreferenceChange(SettingsContentHeightKey.self) { height in
            guard height > 100 else { return }
            PlayerWindowManager.shared.updateSettingsWindowHeight(height, animated: didFinishInitialSizing)
            if !didFinishInitialSizing {
                DispatchQueue.main.async {
                    didFinishInitialSizing = true
                }
            }
        }
        .tint(isProThemed ? currentTheme.accentColor : nil)
        .preferredColorScheme(settings.effectiveColorScheme)
        .focusEffectDisabled()
        .silkSuppressSheetFocusRing()
        .background(
            SettingsWindowAppearanceSync(
                appearance: settings.effectiveNSAppearance
            )
        )
        .id(settings.appLanguage)
        .onAppear {
            consumeRequestedTab()
            settings.applyAppearance()
        }
        .onChange(of: settings.requestedSettingsTab) { _, _ in
            consumeRequestedTab()
        }
        .onChange(of: selectedThemeRaw) { _, newThemeRaw in
            if let theme = SilkLibraryTheme(rawValue: newThemeRaw) {
                settings.proLibraryTheme = theme
            }
        }
        .onChange(of: licenseEngine.isProActive) { _, _ in
            settings.applyAppearance()
        }
    }

    public var body: some View {
        settingsCoreContainer
            .alert(L10n.localized("silk.app.ui.playback_history_cleared", defaultValue: "Playback History Cleared"), isPresented: $showHistoryClearedAlert) {
                Button(L10n.localized("silk.app.ui.ok", defaultValue: "OK"), role: .cancel) {}
            } message: {
                Text(L10n.localized("silk.app.ui.all_media_playback_positions_and_hist_615daa", defaultValue: "All media playback positions and history have been cleared."))
            }
            .alert(
                L10n.localized("silk.app.ui.you_re_up_to_date", defaultValue: "You're up to date"),
                isPresented: $updateService.isShowingUpToDateAlert
            ) {
                Button(L10n.localized("silk.app.ui.ok", defaultValue: "OK"), role: .cancel) {}
            } message: {
                Text(L10n.localizedFormat(
                    "silk.app.fmt.up_to_date_msg",
                    defaultFormat: "SilkPlayer %@ is currently the latest version.",
                    updateService.currentAppVersion
                ))
            }
            .alert(
                L10n.localized("silk.app.ui.purchase_page_pending", defaultValue: "Purchase Page Pending"),
                isPresented: $showPurchasePendingAlert
            ) {
                Button(L10n.localized("silk.app.ui.ok", defaultValue: "OK"), role: .cancel) {}
            } message: {
                Text(L10n.localized("silk.app.ui.the_purchase_link_has_not_been_config_d943b9", defaultValue: "The purchase link has not been configured yet. If you already have an activation key, enter it above to activate."))
            }
    }

    private func consumeRequestedTab() {
        if let requested = settings.requestedSettingsTab, (0...3).contains(requested) {
            selectedTab = requested
            settings.requestedSettingsTab = nil
        }
    }

    // MARK: - Top Tab Bar (4 Standard Tabs + Red Dot)
    private var topTabBar: some View {
        HStack(spacing: 2) {
            SettingsTabButton(
                title: L10n.localized("silk.app.ui.general", defaultValue: "General"),
                icon: "gearshape",
                tag: 0,
                isSelected: selectedTab == 0,
                showRedDot: false,
                isLightPro: isLightPro,
                isIceBlue: isIceBlue,
                isProThemed: isProThemed,
                theme: currentTheme,
                action: { selectedTab = 0 }
            )
            SettingsTabButton(
                title: L10n.playback,
                icon: "play.circle",
                tag: 1,
                isSelected: selectedTab == 1,
                showRedDot: false,
                isLightPro: isLightPro,
                isIceBlue: isIceBlue,
                isProThemed: isProThemed,
                theme: currentTheme,
                action: { selectedTab = 1 }
            )
            SettingsTabButton(
                title: L10n.localized("silk.app.ui.library", defaultValue: "Library"),
                icon: "film.stack",
                tag: 2,
                isSelected: selectedTab == 2,
                showRedDot: false,
                isLightPro: isLightPro,
                isIceBlue: isIceBlue,
                isProThemed: isProThemed,
                theme: currentTheme,
                action: { selectedTab = 2 }
            )
            SettingsTabButton(
                title: L10n.localized("silk.app.ui.about", defaultValue: "About"),
                icon: "info.circle",
                tag: 3,
                isSelected: selectedTab == 3,
                showRedDot: updateService.hasPendingUpdate,
                isLightPro: isLightPro,
                isIceBlue: isIceBlue,
                isProThemed: isProThemed,
                theme: currentTheme,
                action: { selectedTab = 3 }
            )
        }
        .padding(2.5)
        .frame(height: 35)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isLightPro ? currentTheme.pillSurface : (isIceBlue ? Color.white.opacity(0.08) : Color.black.opacity(0.24)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(
                    isLightPro
                        ? currentTheme.borderColor
                        : (isIceBlue ? Color.white.opacity(0.20) : Color.white.opacity(0.08)),
                    lineWidth: (isLightPro || isIceBlue) ? 0.65 : 0.5
                )
        )
    }

    // MARK: - Tab Content Switcher
    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case 0:
            generalSection
        case 1:
            playbackSection
        case 2:
            lanSettingsSection
        case 3:
            aboutSection
        default:
            generalSection
        }
    }

    // MARK: - Section Header Title
    func sectionTitle(_ text: String, showProBadge: Bool = false) -> some View {
        HStack(spacing: 5) {
            Text(text)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(isProThemed ? currentTheme.secondaryText : .secondary)
            if showProBadge {
                proThemeBadge(isUnlocked: licenseEngine.isProActive)
            }
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    var cardRowDivider: some View {
        Divider()
            .opacity(dividerOpacity)
            .padding(.vertical, 4.5)
    }


    // MARK: - Reusable Card Form Component
    func settingsFormCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            ZStack {
                if isLightPro {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(currentTheme.cardSurface)
                } else if isIceBlue {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .opacity(0.65)
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.12),
                                    Color(red: 0.06, green: 0.14, blue: 0.24).opacity(0.38)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                } else {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    isIceBlue
                        ? AnyShapeStyle(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.50),
                                    Color(red: 0.05, green: 0.85, blue: 1.0).opacity(0.28),
                                    Color.white.opacity(0.12)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        : (isLightPro ? AnyShapeStyle(currentTheme.borderColor) : AnyShapeStyle(Color.primary.opacity(0.07))),
                    lineWidth: isIceBlue ? 0.95 : (isLightPro ? 0.75 : 0.5)
                )
        )
    }

    func proThemeBadge(isUnlocked: Bool) -> some View {
        SilkProBadgeView(
            fontSize: 8.5,
            horizontalPadding: 5,
            verticalPadding: 2,
            isCapsule: true,
            showsLockIcon: !isUnlocked,
            isUnlocked: isUnlocked
        )
        .help(isUnlocked
            ? L10n.localized("silk.app.ui.silkplayer_pro_active_slate_warm_whit_9106a0", defaultValue: "SilkPlayer Pro active: Slate & Warm White unlocked")
            : L10n.localized("silk.app.ui.upgrade_to_silkplayer_pro_in_about_to_55cd69", defaultValue: "Upgrade to SilkPlayer Pro in About to unlock custom themes"))
    }

    func selectFolder() {
        NSCursor.unhide()
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.appearance = settings.effectiveNSAppearance
        panel.prompt = L10n.localized("silk.app.ui.select", defaultValue: "Select")
        if panel.runModal() == .OK, let url = panel.url {
            settings.screenshotDirectory = url.path
        }
        NSCursor.unhide()
    }
}

// MARK: - Settings Window Dynamic Appearance Synchronizer
private struct SettingsWindowAppearanceSync: NSViewRepresentable {
    let appearance: NSAppearance?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            apply(view: view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            apply(view: nsView)
        }
    }

    private func apply(view: NSView) {
        if view.window?.appearance != appearance {
            view.window?.appearance = appearance
        }
        if view.window?.contentView?.appearance != appearance {
            view.window?.contentView?.appearance = appearance
        }
    }
}

private struct SettingsContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - Fully Responsive Compact Settings Tab Button
private struct SettingsTabButton: View {
    let title: String
    let icon: String
    let tag: Int
    let isSelected: Bool
    let showRedDot: Bool
    let isLightPro: Bool
    let isIceBlue: Bool
    let isProThemed: Bool
    let theme: SilkLibraryTheme
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var tabGlassSymbol: SilkGlassSymbol? {
        switch tag {
        case 0: return .settingsGeneral
        case 1: return .settingsPlayback
        case 2: return .settingsLibrary
        case 3: return .settingsAbout
        default: return SilkGlassSymbol.fromSystemSymbol(icon)
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5.5) {
                ZStack(alignment: .topTrailing) {
                    if let glass = tabGlassSymbol {
                        SilkGlassIcon(
                            glass,
                            size: 13.5,
                            tint: isSelected
                                ? (isProThemed ? theme.accentColor : .primary)
                                : (isProThemed ? theme.secondaryText : .secondary),
                            isActive: isSelected
                        )
                    } else {
                        SilkGlassSystemIcon(icon, size: 15, tint: isSelected ? (isProThemed ? theme.accentColor : .primary) : (isProThemed ? theme.secondaryText : .secondary))
                    }

                    if showRedDot {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 6, height: 6)
                            .overlay(
                                Circle()
                                    .stroke(isProThemed ? theme.cardSurface : Color(nsColor: .windowBackgroundColor), lineWidth: 1.2)
                            )
                            .offset(x: 4, y: -2)
                    }
                }

                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 12)
            .foregroundColor(isSelected
                ? (isProThemed ? theme.accentColor : .primary)
                : (isProThemed ? theme.secondaryText : .secondary))
            .frame(minWidth: 88)
            .frame(maxHeight: .infinity)
            .background(
                Group {
                    if isSelected {
                        if isIceBlue {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.white.opacity(0.14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(Color.white.opacity(0.28), lineWidth: 0.75)
                                )
                        } else if !isLightPro && colorScheme == .dark {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.white.opacity(0.13))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(Color.white.opacity(0.14), lineWidth: 0.6)
                                )
                                .shadow(color: Color.black.opacity(0.22), radius: 2, x: 0, y: 1)
                        } else {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isLightPro ? theme.cardSurface : Color(nsColor: .controlBackgroundColor))
                                .shadow(color: Color.black.opacity(isLightPro ? 0.05 : 0.12), radius: 2, x: 0, y: 1)
                        }
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill((isIceBlue || (!isLightPro && colorScheme == .dark)) ? Color.white.opacity(0.05) : Color.primary.opacity(0.04))
                    } else {
                        Color.clear
                    }
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .frame(height: 30)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
