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
    @StateObject private var audioCapability = SilkAudioOutputCapabilityMonitor()
    @AppStorage(SilkLibraryTheme.userDefaultsKey) private var selectedThemeRaw: String = SilkLibraryTheme.shenghui.rawValue

    @State private var selectedTab: Int = 0
    @State private var didFinishInitialSizing: Bool = false
    @State private var showHistoryClearedAlert: Bool = false
    @State private var posterCacheBytes: Int64 = 0
    @State private var licenseKeyInput: String = ""
    @State private var showPurchasePendingAlert: Bool = false
    @State private var isCustomSeekStepMode: Bool = false
    @State private var customSeekStepText: String = "5.0"
    @FocusState private var isCustomSeekStepFocused: Bool

    private static let seekStepPresets: [Double] = [5.0, 10.0, 15.0, 30.0]

    private var isCustomSeekStepExpanded: Bool {
        isCustomSeekStepMode || !Self.seekStepPresets.contains(where: { abs($0 - settings.shortSeekStep) < 0.01 })
    }

    private var seekStepPickerBinding: Binding<Double> {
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

    private var customSeekStepStepperBinding: Binding<Double> {
        Binding(
            get: { settings.shortSeekStep },
            set: { newValue in
                let normalized = AppSettings.normalizedSeekStep(newValue)
                settings.shortSeekStep = normalized
                customSeekStepText = String(format: "%.1f", normalized)
            }
        )
    }

    private func commitCustomSeekStepText() {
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
    private let sectionOuterSpacing: CGFloat = 12
    private let sectionHeaderSpacing: CGFloat = 5
    private let tabTopPadding: CGFloat = 10
    private let tabBottomPadding: CGFloat = 16
    private let tabHorizontalPadding: CGFloat = 24
    private let uniformPickerWidth: CGFloat = 156

    private var currentTheme: SilkLibraryTheme {
        SilkLibraryTheme(rawValue: selectedThemeRaw) ?? .shenghui
    }

    private var isProThemed: Bool {
        licenseEngine.isProActive
    }

    private var isIceBlue: Bool {
        isProThemed && currentTheme.isIceBlue
    }

    private var isLightPro: Bool {
        isProThemed && currentTheme.isLight
    }

    private var primaryTextColor: Color {
        isProThemed ? currentTheme.primaryText : .primary
    }

    private var secondaryTextColor: Color {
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
    private func sectionTitle(_ text: String, showProBadge: Bool = false) -> some View {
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

    private var cardRowDivider: some View {
        Divider()
            .opacity(dividerOpacity)
            .padding(.vertical, 4.5)
    }

    // MARK: - 1. General Tab (通用)
    private var generalSection: some View {
        VStack(spacing: sectionOuterSpacing) {
            // Group 1: 界面外观与个性化
            VStack(spacing: sectionHeaderSpacing) {
                sectionTitle(L10n.localized("silk.app.ui.appearance_theme", defaultValue: "Appearance & Theme"))
                settingsFormCard {
                    if licenseEngine.isProActive {
                        proThemeRow
                    } else {
                        freeAppearanceRow
                        cardRowDivider
                        freeLockedThemeRow
                    }

                    cardRowDivider

                    languageRow
                }
            }

            // Group 2: 视窗与存储管理
            VStack(spacing: sectionHeaderSpacing) {
                sectionTitle(L10n.localized("silk.app.ui.window_storage", defaultValue: "Window & Storage"))
                settingsFormCard {
                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.dual_playback_windows", defaultValue: "Dual Playback Windows"),
                        subtitle: L10n.localized("silk.app.ui.open_a_second_window_when_main_window_4e50bd", defaultValue: "Open a second window when main window is already playing"),
                        isOn: $settings.dualWindowPlaybackEnabled
                    )

                    cardRowDivider

                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.keep_in_dock_on_close", defaultValue: "Keep in Dock When Window Closes"),
                        subtitle: L10n.localized("silk.app.ui.keep_in_dock_on_close_desc", defaultValue: "Closing the window releases playback resources and keeps the library ready in the Dock; Command-Q still quits completely."),
                        isOn: $settings.keepInDockOnClose
                    )

                    cardRowDivider

                    // Screenshots Directory
                    HStack {
                        Text(L10n.localized("silk.app.ui.screenshots_directory", defaultValue: "Screenshots Directory"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(primaryTextColor)
                        Spacer()
                        HStack(spacing: 8) {
                            Text(settings.screenshotDirectory)
                                .font(.system(size: 11))
                                .foregroundColor(secondaryTextColor)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: 185, alignment: .trailing)

                            lanPillButton(
                                title: L10n.localized("silk.app.ui.change", defaultValue: "Change…"),
                                disabled: false
                            ) {
                                selectFolder()
                            }
                        }
                    }
                    .frame(height: 28)

                    cardRowDivider

                    // Screenshot Format
                    HStack {
                        Text(L10n.localized("silk.app.ui.screenshot_format", defaultValue: "Screenshot Format"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(primaryTextColor)
                        Spacer()
                        Picker("", selection: $settings.screenshotFormat) {
                            Text(L10n.localized("silk.app.ui.png_lossless", defaultValue: "PNG (Lossless)")).tag("png")
                            Text(L10n.localized("silk.app.ui.jpeg_compact", defaultValue: "JPEG (Compact)")).tag("jpeg")
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: uniformPickerWidth)
                    }
                    .frame(height: 28)
                }
            }

            // Group 2.5: 海报截图 (PRO)
            VStack(spacing: sectionHeaderSpacing) {
                HStack(spacing: 6) {
                    sectionTitle(L10n.localized("silk.app.ui.poster_screenshot", defaultValue: "Poster Screenshot"))
                    proThemeBadge(isUnlocked: licenseEngine.isProActive)
                    Spacer()
                }
                settingsFormCard {
                    VStack(spacing: 10) {
                        HStack {
                            Text(L10n.localized("silk.app.ui.layout_mode", defaultValue: "Layout Mode"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(primaryTextColor)
                            Spacer()
                            Picker("", selection: $settings.posterLayoutMode) {
                                ForEach(SilkPosterLayoutMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .controlSize(.small)
                            .frame(width: 210)
                        }
                        .frame(height: 28)

                        cardRowDivider

                        HStack {
                            Text(L10n.localized("silk.app.ui.mat_style", defaultValue: "Mat Style"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(primaryTextColor)
                            Spacer()
                            Picker("", selection: $settings.posterMatStyle) {
                                ForEach(SilkPosterMatStyle.allCases) { style in
                                    Text(style.displayName).tag(style)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .controlSize(.small)
                            .frame(width: 210)
                        }
                        .frame(height: 28)
                    }
                    .disabled(!licenseEngine.isProActive)
                    .opacity(licenseEngine.isProActive ? 1.0 : 0.58)
                    .help(
                        licenseEngine.isProActive
                            ? ""
                            : L10n.localized("silk.app.ui.activate_silkplayer_pro_in_about_to_u_b10384", defaultValue: "Activate SilkPlayer Pro in About to unlock Poster Screenshot")
                    )
                }
            }

            // Group 3: 隐私与诊断
            VStack(spacing: sectionHeaderSpacing) {
                sectionTitle(L10n.localized("silk.app.ui.privacy_diagnostics", defaultValue: "Privacy & Diagnostics"))
                settingsFormCard {
                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.anonymous_crash_diagnostics", defaultValue: "Anonymous Crash & Diagnostics"),
                        subtitle: L10n.localized("silk.app.ui.automatically_sends_anonymous_error_a_dc68e9", defaultValue: "Automatically sends anonymous error and performance diagnostics to improve playback stability."),
                        isOn: $settings.anonymousUsageAnalyticsEnabled
                    )
                }
            }
        }
        .padding(.horizontal, tabHorizontalPadding)
        .padding(.top, tabTopPadding)
        .padding(.bottom, tabBottomPadding)
    }

    // MARK: - Appearance & Theme Rows (Free vs Pro Separation)
    private var freeAppearanceRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2.5) {
                Text(L10n.localized("silk.app.ui.appearance", defaultValue: "Appearance"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.primary)
                Text(L10n.localized("silk.app.ui.system_baseline_light_or_dark_styling", defaultValue: "System baseline light or dark styling"))
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }
            Spacer()
            Picker("", selection: $settings.appearanceMode) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .frame(width: 196)
        }
        .frame(minHeight: 34)
    }

    private var freeLockedThemeRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 5) {
                    Text(L10n.localized("silk.app.ui.interface_theme", defaultValue: "Interface Theme"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.primary)

                    proThemeBadge(isUnlocked: false)
                }

                Text(L10n.localized("silk.app.ui.pro_exclusive_styling_unlock_in_about_tab", defaultValue: "Pro exclusive styling · Unlock in About tab"))
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }

            Spacer()

            HStack(spacing: 4) {
                SilkGlassSystemIcon("lock.fill", size: 11.5, tint: .secondary)
                Picker("", selection: .constant(SilkLibraryTheme.shenghui.rawValue)) {
                    ForEach(SilkLibraryTheme.allCases) { th in
                        Text(th.displayName).tag(th.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 156)
                .disabled(true)
            }
            .opacity(0.60)
            .help(L10n.localized("silk.app.ui.activate_silkplayer_pro_in_about_to_u_4fece4", defaultValue: "Activate SilkPlayer Pro in About to unlock themes"))
        }
        .frame(minHeight: 34)
    }

    private var proThemeRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 5) {
                    Text(L10n.localized("silk.app.ui.interface_theme", defaultValue: "Interface Theme"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(primaryTextColor)

                    proThemeBadge(isUnlocked: true)
                }

                Text(L10n.localized("silk.app.ui.synchronizes_app_appearance_media_lib_4c7064", defaultValue: "Synchronizes app appearance, media library, and music mode"))
                    .font(.system(size: 10.5))
                    .foregroundColor(secondaryTextColor)
            }

            Spacer()

            Picker("", selection: $selectedThemeRaw) {
                ForEach(SilkLibraryTheme.allCases) { th in
                    Text(th.displayName).tag(th.rawValue)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .tint(currentTheme.accentColor)
            .frame(minWidth: 176)
        }
        .frame(minHeight: 34)
    }

    private var languageRow: some View {
        HStack {
            Text(L10n.localized("silk.app.ui.language", defaultValue: "Language"))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(primaryTextColor)
            Spacer()
            Picker("", selection: $settings.appLanguage) {
                ForEach(AppLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(width: uniformPickerWidth)
        }
        .frame(height: 28)
    }

    // MARK: - 2. Playback Tab (播放)
    private var playbackSection: some View {
        VStack(spacing: sectionOuterSpacing) {
            // Group 1: 播放与连续性
            VStack(spacing: sectionHeaderSpacing) {
                sectionTitle(L10n.localized("silk.app.ui.playback_continuity", defaultValue: "Playback & Continuity"))
                settingsFormCard {
                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.auto_play", defaultValue: "Auto Play"),
                        subtitle: L10n.localized("silk.app.ui.automatically_start_playback_when_ope_636db8", defaultValue: "Automatically start playback when opening media"),
                        isOn: $settings.autoPlayOnLoad
                    )

                    cardRowDivider

                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.continuous_playback", defaultValue: "Continuous Playback"),
                        subtitle: L10n.localized("silk.app.ui.automatically_play_next_item_in_playlist", defaultValue: "Automatically play next item in playlist"),
                        isOn: $settings.autoPlayNextItem
                    )

                    cardRowDivider

                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.dual_playlist_mode", defaultValue: "Dual Playlist Mode"),
                        subtitle: L10n.localized("silk.app.ui.separates_video_and_music_queues_in_drawer", defaultValue: "Separates video and music queues in drawer"),
                        isOn: $settings.dualPlaylistMode
                    )

                    cardRowDivider

                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.resume_playback", defaultValue: "Resume Playback"),
                        subtitle: L10n.localized("silk.app.ui.resume_playback_from_last_saved_position", defaultValue: "Resume playback from last saved position"),
                        isOn: $settings.resumePlayback
                    )

                    cardRowDivider

                    // Playback History
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(L10n.localized("silk.app.ui.playback_history", defaultValue: "Playback History"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(primaryTextColor)
                            Text(L10n.localized("silk.app.ui.remembers_progress_and_breakpoint_memories", defaultValue: "Remembers progress and breakpoint memories"))
                                .font(.system(size: 10.5))
                                .foregroundColor(secondaryTextColor)
                        }
                        Spacer(minLength: 8)
                        HStack(spacing: 8) {
                            Toggle("", isOn: $settings.keepRecentHistory)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)

                            lanPillButton(
                                title: L10n.localized("silk.app.ui.clear", defaultValue: "Clear…"),
                                isDestructive: true,
                                disabled: false
                            ) {
                                settings.clearAllHistory()
                                showHistoryClearedAlert = true
                            }
                        }
                    }
                    .frame(minHeight: 34)
                }
            }

            // Group 2: 操控交互与全屏显示
            VStack(spacing: sectionHeaderSpacing) {
                sectionTitle(L10n.localized("silk.app.ui.controls_on_screen_display", defaultValue: "Controls & On-Screen Display"))
                settingsFormCard {
                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.show_clock_in_fullscreen", defaultValue: "Show Clock in Fullscreen"),
                        subtitle: L10n.localized("silk.app.ui.displays_system_clock_hud_during_full_85aa2f", defaultValue: "Displays system clock HUD during fullscreen playback"),
                        isOn: $settings.showLocalTimeInFullscreen
                    )

                    cardRowDivider

                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.ambient_letterbox_fill", defaultValue: "Ambient Letterbox Fill"),
                        subtitle: L10n.localized("silk.app.ui.fill_cinema_letterbox_bars_with_a_sub_2816f5", defaultValue: "Fill cinema letterbox bars with a subtle blurred glow from the video"),
                        showProBadge: true,
                        isOn: proFeatureBinding($settings.ambientLetterboxFill)
                    )
                    .disabled(!licenseEngine.isProActive)
                    .opacity(licenseEngine.isProActive ? 1.0 : 0.72)

                    cardRowDivider

                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.hardware_dynamic_vision_passthrough", defaultValue: "Hardware Dynamic Vision Passthrough"),
                        subtitle: L10n.localized("silk.app.ui.direct_avsamplebufferdisplaylayer_pas_4749a4", defaultValue: "Direct passthrough for Dolby Vision P5/P7/P8.1/P8.4 & HDR10+ (prioritized when available; pauses Picture Enhance & Ambient Letterbox Fill)"),
                        showProBadge: true,
                        isOn: proFeatureBinding($settings.hardwareDynamicVisionEnabled)
                    )
                    .disabled(!licenseEngine.isProActive)
                    .opacity(licenseEngine.isProActive ? 1.0 : 0.72)

                    cardRowDivider

                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.spatial_audio_dd_atmos", defaultValue: "Spatial Audio (DD+ Atmos)"),
                        subtitle: L10n.localized("silk.app.ui.native_e_ac_3_joc_passthrough_to_appl_3901ff", defaultValue: "Native E-AC-3 JOC passthrough to Apple Spatial Audio / Dolby MAT"),
                        isOn: $settings.spatialAudioEnabled
                    )

                    cardRowDivider

                    settingsToggleRow(
                        title: L10n.localized("silk.app.ui.exclusive_bitstream_passthrough", defaultValue: "AV Receiver Passthrough (AC-3 / DTS)"),
                        subtitle: bitstreamPassthroughSubtitle,
                        isOn: bitstreamPassthroughToggleBinding,
                        isDisabled: !audioCapability.supportsBitstreamPassthrough
                    )

                    cardRowDivider

                    // Seek Step Duration
                    HStack {
                        Text(L10n.localized("silk.app.ui.seek_step_duration", defaultValue: "Seek Step Duration"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(primaryTextColor)
                        Spacer()
                        Picker("", selection: seekStepPickerBinding) {
                            Text("5 " + L10n.localized("silk.app.ui.seconds", defaultValue: "Seconds")).tag(5.0)
                            Text("10 " + L10n.localized("silk.app.ui.seconds", defaultValue: "Seconds")).tag(10.0)
                            Text("15 " + L10n.localized("silk.app.ui.seconds", defaultValue: "Seconds")).tag(15.0)
                            Text("30 " + L10n.localized("silk.app.ui.seconds", defaultValue: "Seconds")).tag(30.0)
                            Text(L10n.localized("silk.app.ui.custom", defaultValue: "Custom...")).tag(-1.0)
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: uniformPickerWidth)
                    }
                    .frame(height: 28)

                    if isCustomSeekStepExpanded {
                        HStack(spacing: 8) {
                            Text(L10n.localized("silk.app.ui.custom_step_0_1_60_0s", defaultValue: "Custom Step (0.1–60.0s)"))
                                .font(.system(size: 11.5))
                                .foregroundColor(secondaryTextColor)
                            Spacer()
                            HStack(spacing: 5) {
                                TextField("", text: $customSeekStepText)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 56)
                                    .focused($isCustomSeekStepFocused)
                                    .onSubmit {
                                        commitCustomSeekStepText()
                                    }
                                    .onChange(of: isCustomSeekStepFocused) { _, focused in
                                        if !focused {
                                            commitCustomSeekStepText()
                                        }
                                    }
                                Text(L10n.localized("silk.app.ui.s", defaultValue: "s"))
                                    .font(.system(size: 11.5))
                                    .foregroundColor(secondaryTextColor)
                                Stepper(
                                    "",
                                    value: customSeekStepStepperBinding,
                                    in: AppSettings.seekStepMin...AppSettings.seekStepMax,
                                    step: 0.1
                                )
                                .labelsHidden()
                                .controlSize(.small)
                            }
                        }
                        .frame(height: 28)
                        .onAppear {
                            isCustomSeekStepMode = !Self.seekStepPresets.contains(where: { abs($0 - settings.shortSeekStep) < 0.01 })
                            customSeekStepText = String(format: "%.1f", settings.shortSeekStep)
                        }
                    }

                    cardRowDivider

                    // Scroll Wheel Action
                    HStack {
                        Text(L10n.localized("silk.app.ui.scroll_wheel_action", defaultValue: "Scroll Wheel Action"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(primaryTextColor)
                        Spacer()
                        Picker("", selection: $settings.scrollWheelAction) {
                            ForEach(ScrollWheelAction.allCases) { action in
                                Text(action.displayName).tag(action)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: uniformPickerWidth)
                    }
                    .frame(height: 28)

                    cardRowDivider

                    // Double Click Action
                    HStack {
                        Text(L10n.localized("silk.app.ui.double_click_action", defaultValue: "Double-Click Action"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(primaryTextColor)
                        Spacer()
                        Picker("", selection: $settings.doubleClickAction) {
                            ForEach(DoubleClickAction.allCases) { action in
                                Text(action.displayName).tag(action)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: uniformPickerWidth)
                    }
                    .frame(height: 28)
                }
            }
        }
        .padding(.horizontal, tabHorizontalPadding)
        .padding(.top, tabTopPadding)
        .padding(.bottom, tabBottomPadding)
    }

    // MARK: - 3. LAN Tab (局域网)
    private var missingPosterRecords: [SilkMediaLibraryRecord] {
        libraryEngine.items.filter { record in
            record.kind != .audio && (!record.hasValidLocalPoster || record.credits.isEmpty)
        }
    }

    private var formattedPosterCacheSize: String {
        L10n.formatByteCount(max(0, posterCacheBytes))
    }

    nonisolated private static func computePosterCacheBytes() -> Int64 {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return 0
        }
        let posterDir = caches.appendingPathComponent("SilkPlayer/Posters", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: posterDir,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for fileURL in files {
            if let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               vals.isRegularFile == true,
               let sz = vals.fileSize {
                total += Int64(sz)
            }
        }
        return total
    }

    private func refreshPosterCacheSize() {
        Task.detached(priority: .utility) {
            let computed = Self.computePosterCacheBytes()
            await MainActor.run {
                self.posterCacheBytes = computed
            }
        }
    }

    private func clearLocalPosterCache() {
        Task { @MainActor in
            await SilkMediaLibraryEngine.shared.clearPosterCache()
            self.posterCacheBytes = 0
        }
    }

    private func formattedTrialRemainingText(seconds: Int) -> String {
        let clamped = max(0, seconds)
        if clamped >= 86400 {
            let days = Int64(clamped / 86400)
            let hours = Int64((clamped % 86400) / 3600)
            return L10n.localizedFormat(
                "silk.app.fmt.trial_countdown_days_hours",
                defaultFormat: "Pro Trial · %lldd %lldh left",
                days,
                hours
            )
        } else if clamped >= 3600 {
            let hours = Int64(clamped / 3600)
            let mins = Int64((clamped % 3600) / 60)
            return L10n.localizedFormat(
                "silk.app.fmt.trial_countdown_hours_mins",
                defaultFormat: "Pro Trial · %lldh %lldm left",
                hours,
                mins
            )
        } else {
            let mins = Int64(clamped / 60)
            let secs = Int64(clamped % 60)
            return L10n.localizedFormat(
                "silk.app.fmt.trial_countdown_mins_secs",
                defaultFormat: "Pro Trial · %02lldm %02llds left",
                mins,
                secs
            )
        }
    }

    @ViewBuilder
    private var proActivationPromptCard: some View {
        VStack(alignment: licenseEngine.isTrialActive ? .center : .leading, spacing: 8) {
            if licenseEngine.isTrialActive {
                VStack(alignment: .center, spacing: 3) {
                    HStack(spacing: 6) {
                        SilkGlassSystemIcon("clock.badge.checkmark", size: 15.5, tint: .orange)
                        Text(formattedTrialRemainingText(seconds: licenseEngine.trialRemainingSeconds))
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundColor(.orange)
                    }

                    Text(L10n.localizedFormat("silk.app.fmt.version_label", defaultFormat: "Version %@", appVersionLabel))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(secondaryTextColor)

                    Text(L10n.localized("silk.app.ui.enter_an_activation_key_for_local_ext_8ac745", defaultValue: "Enter an activation key for local, external drive, and NAS media library plus Music Mode."))
                        .font(.system(size: 10.5))
                        .foregroundColor(secondaryTextColor)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)

                    if let cached = UserDefaults.standard.string(forKey: "silk.pro.lastActiveReceipt"), !cached.isEmpty {
                        Button {
                            Task {
                                _ = await licenseEngine.activate(licenseKey: cached)
                                SilkProIconManager.syncApplicationIcon(isProActive: true)
                            }
                        } label: {
                            Text(L10n.localized("silk.app.ui.restore_pro_activation", defaultValue: "Restore Pro Activation"))
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.link)
                        .padding(.top, 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
            } else {
                HStack(spacing: 8) {
                    SilkGlassSystemIcon("key.horizontal", size: 16.5, tint: isProThemed ? currentTheme.accentColor : Color.accentColor)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.localized("silk.app.ui.activate_pro_features", defaultValue: "Activate Pro Features"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(primaryTextColor)

                        Text(L10n.localizedFormat("silk.app.fmt.version_label", defaultFormat: "Version %@", appVersionLabel))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(secondaryTextColor)

                        Text(L10n.localized("silk.app.ui.enter_an_activation_key_for_local_ext_8ac745", defaultValue: "Enter an activation key for local, external drive, and NAS media library plus Music Mode."))
                        .font(.system(size: 10.5))
                        .foregroundColor(secondaryTextColor)

                        if let cached = UserDefaults.standard.string(forKey: "silk.pro.lastActiveReceipt"), !cached.isEmpty {
                            Button {
                                Task {
                                    _ = await licenseEngine.activate(licenseKey: cached)
                                    SilkProIconManager.syncApplicationIcon(isProActive: true)
                                }
                            } label: {
                                Text(L10n.localized("silk.app.ui.restore_pro_activation", defaultValue: "Restore Pro Activation"))
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.link)
                            .padding(.top, 2)
                        }
                    }

                    Spacer()
                }
            }

            HStack(spacing: 8) {
                TextField(
                    L10n.localized("silk.app.ui.enter_activation_key", defaultValue: "Enter activation key..."),
                    text: $licenseKeyInput
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit {
                    triggerActivation()
                }

                Button {
                    triggerActivation()
                } label: {
                    Group {
                        if licenseEngine.isProcessing {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 44)
                        } else {
                            Text(L10n.localized("silk.app.ui.activate", defaultValue: "Activate"))
                                .font(.system(size: 12, weight: .medium))
                        }
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(licenseKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || licenseEngine.isProcessing ? (isProThemed ? currentTheme.accentColor.opacity(0.35) : Color.accentColor.opacity(0.35)) : (isProThemed ? currentTheme.accentColor : Color.accentColor))
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(licenseKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || licenseEngine.isProcessing)

                Button {
                    if let url = licenseEngine.purchaseURL {
                        NSWorkspace.shared.open(url)
                    } else if let pricingURL = URL(string: "https://silkplayer.com/#pricing") {
                        NSWorkspace.shared.open(pricingURL)
                    } else {
                        showPurchasePendingAlert = true
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(L10n.localized("silk.app.ui.website", defaultValue: "Buy License"))
                        SilkGlassSystemIcon("arrow.up.right", size: 12.5, tint: primaryTextColor)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(primaryTextColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isProThemed ? currentTheme.pillSurface : Color.secondary.opacity(0.12))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isProThemed ? currentTheme.borderColor : Color.secondary.opacity(0.24), lineWidth: 0.75)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if let err = licenseEngine.lastErrorMessage, !err.isEmpty {
                HStack(spacing: 6) {
                    SilkGlassSystemIcon("exclamationmark.triangle.fill", size: 13.5, tint: .orange)
                    Text(err)
                        .font(.system(size: 10.5))
                        .foregroundColor(.orange)
                        .lineLimit(2)
                }
            }
        }
    }

    private func proFeatureBinding(_ activeBinding: Binding<Bool>) -> Binding<Bool> {
        licenseEngine.isProActive ? activeBinding : .constant(false)
    }

    private var lanSettingsSection: some View {
        VStack(spacing: sectionOuterSpacing) {
            // Group 1: Media Library Switches
            VStack(spacing: sectionHeaderSpacing) {
                HStack(spacing: 6) {
                    Text(L10n.localized("silk.app.ui.media_library", defaultValue: "Media Library"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(isProThemed ? currentTheme.secondaryText : .secondary)
                    proThemeBadge(isUnlocked: licenseEngine.isProActive)
                    if !licenseEngine.isProActive {
                        Button {
                            if let url = URL(string: "https://silkplayer.com/#pricing") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            HStack(spacing: 2.5) {
                                Text(L10n.localized("silk.app.ui.get_pro", defaultValue: "Get Pro"))
                                SilkGlassSystemIcon("arrow.up.right", size: 11, tint: Color.accentColor)
                            }
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule()
                                    .fill(Color.accentColor.opacity(0.12))
                            )
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .focusable(false)
                    }
                    Spacer()
                }
                .padding(.horizontal, 4)
                settingsFormCard {
                    Group {
                        settingsToggleRow(
                            title: L10n.localized("silk.app.ui.enable_media_library", defaultValue: "Enable Media Library"),
                            subtitle: L10n.localized("silk.app.ui.manage_local_external_and_network_med_eb468d", defaultValue: "Manage local, external, and network media. Your folders and history stay saved if turned off."),
                            isOn: proFeatureBinding($settings.proLibraryHomeEnabled)
                        )

                        cardRowDivider

                        settingsToggleRow(
                            title: L10n.localized("silk.app.ui.auto_scan_sources_on_launch", defaultValue: "Auto-Scan Sources on Launch"),
                            subtitle: L10n.localized("silk.app.ui.automatically_scan_local_external_and_cdf872", defaultValue: "Automatically scan local, external, and network folders on launch."),
                            isOn: proFeatureBinding($settings.proAutoScanOnLaunch)
                        )

                        cardRowDivider

                        settingsToggleRow(
                            title: L10n.localized("silk.app.ui.auto_match_missing_posters", defaultValue: "Auto-Match Missing Posters"),
                            subtitle: L10n.localized("silk.app.ui.automatically_fetch_missing_posters_a_194500", defaultValue: "Automatically fetch missing posters and metadata online after scanning."),
                            isOn: proFeatureBinding($settings.proAutoScrapeAfterScan)
                        )

                        cardRowDivider

                        settingsToggleRow(
                            title: L10n.localized("silk.app.ui.icloud_playback_sync", defaultValue: "iCloud Playback Sync"),
                            subtitle: L10n.localized("silk.app.ui.sync_playback_progress_across_macs_si_be182e", defaultValue: "Sync playback progress across Macs signed into the same Apple Account."),
                            isOn: proFeatureBinding($settings.enableCloudPlaybackSync)
                        )
                    }
                    .disabled(!licenseEngine.isProActive)
                    .opacity(licenseEngine.isProActive ? 1.0 : 0.72)
                }
            }

            // Group 2: Index & Metadata
            VStack(spacing: sectionHeaderSpacing) {
                sectionTitle(L10n.localized("silk.app.ui.index_metadata", defaultValue: "Index & Metadata"), showProBadge: true)
                settingsFormCard {
                    // Row 1: Media Library Index
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(L10n.localized("silk.app.ui.media_library_index", defaultValue: "Media Library Index"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(primaryTextColor)

                            Text(libraryEngine.isScanning
                                 ? L10n.localizedFormat(
                                     "silk.app.fmt.scanning_source",
                                     defaultFormat: "Scanning %@...",
                                     libraryEngine.scanningSourceName ?? ""
                                 )
                                 : L10n.localizedFormat(
                                     "silk.app.fmt.dot_pair",
                                     defaultFormat: "%1$@ · %2$@",
                                     L10n.localizedFormat("silk.app.plural.library_sources", defaultFormat: "%lld sources", libraryEngine.sources.count),
                                     L10n.localizedFormat("silk.app.plural.library_items_indexed", defaultFormat: "%lld items indexed", libraryEngine.items.count)
                                 ))
                                .font(.system(size: 10.5))
                                .foregroundColor(secondaryTextColor)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        lanPillButton(
                            title: libraryEngine.isScanning
                                ? L10n.localized("silk.app.ui.scanning", defaultValue: "Scanning…")
                                : L10n.localized("silk.app.ui.scan_now", defaultValue: "Scan Now"),
                            disabled: libraryEngine.sources.isEmpty || libraryEngine.isScanning || !licenseEngine.isProActive
                        ) {
                            Task {
                                await libraryEngine.rescanAll()
                                refreshPosterCacheSize()
                            }
                        }
                    }
                    .frame(minHeight: 34)

                    cardRowDivider

                    // Row 2: Small Video Sample Filter
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(L10n.localized("silk.app.ui.small_video_filter", defaultValue: "Small Video Filter"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(primaryTextColor)

                            Text(L10n.localized("silk.app.ui.skip_trailer_and_sample_clips_below_t_abdd22", defaultValue: "Skip trailer and sample clips below threshold"))
                            .font(.system(size: 10.5))
                            .foregroundColor(secondaryTextColor)
                            .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        Picker("", selection: $settings.proMinVideoFileSizeMB) {
                            Text(L10n.localized("silk.app.ui.off", defaultValue: "Off")).tag(0)
                            Text(L10n.localized("silk.app.ui.under_50_mb", defaultValue: "Under 50 MB")).tag(50)
                            Text(L10n.localized("silk.app.ui.under_100_mb", defaultValue: "Under 100 MB")).tag(100)
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 124)
                    }
                    .frame(minHeight: 34)

                    cardRowDivider

                    // Row 3: Poster Scraping & Cache
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(L10n.localized("silk.app.ui.poster_metadata_cache", defaultValue: "Poster & Metadata Cache"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(primaryTextColor)

                            Text(scraperService.isScraping
                                 ? L10n.localizedFormat(
                                     "silk.app.fmt.matching_metadata",
                                     defaultFormat: "Matching metadata (%1$lld/%2$lld)...",
                                     scraperService.scrapedCount,
                                     max(1, scraperService.totalCount)
                                 )
                                 : L10n.localizedFormat(
                                     "silk.app.fmt.cache_and_unscraped",
                                     defaultFormat: "Cache %1$@ · %2$@",
                                     formattedPosterCacheSize,
                                     L10n.localizedFormat(
                                         "silk.app.plural.unscraped_items",
                                         defaultFormat: "%lld unscraped",
                                         missingPosterRecords.count
                                     )
                                 ))
                                .font(.system(size: 10.5))
                                .foregroundColor(secondaryTextColor)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            lanPillButton(
                                title: L10n.localized("silk.cmd.rescrape_current_lang", defaultValue: "Re-scrape All"),
                                disabled: libraryEngine.items.filter({ $0.kind != .audio }).isEmpty || scraperService.isScraping || !licenseEngine.isProActive
                            ) {
                                let targets = libraryEngine.items.filter { $0.kind != .audio }
                                Task {
                                    scraperService.resetDetailAttemptCache()
                                    await scraperService.scrapeBatch(records: targets, forceAll: true)
                                    refreshPosterCacheSize()
                                }
                            }
                            .help(L10n.localized("silk.app.library.rescrape_current_lang", defaultValue: "Re-scrape Metadata in Current Language"))

                            lanPillButton(
                                title: scraperService.isScraping
                                    ? L10n.localized("silk.app.ui.matching", defaultValue: "Matching…")
                                    : L10n.localized("silk.app.ui.match_missing", defaultValue: "Match Missing"),
                                disabled: missingPosterRecords.isEmpty || scraperService.isScraping || !licenseEngine.isProActive
                            ) {
                                let targets = missingPosterRecords
                                Task {
                                    await scraperService.scrapeBatch(records: targets, forceAll: false)
                                    refreshPosterCacheSize()
                                }
                            }

                            lanPillButton(
                                title: L10n.localized("silk.app.ui.clear_cache", defaultValue: "Clear Cache"),
                                disabled: posterCacheBytes <= 0 || scraperService.isScraping || !licenseEngine.isProActive
                            ) {
                                clearLocalPosterCache()
                            }
                        }
                    }
                    .frame(minHeight: 34)
                }
            }
            .disabled(!licenseEngine.isProActive)
            .opacity(licenseEngine.isProActive ? 1.0 : 0.72)
        }
        .padding(.horizontal, tabHorizontalPadding)
        .padding(.top, tabTopPadding)
        .padding(.bottom, tabBottomPadding)
        .onAppear {
            refreshPosterCacheSize()
        }
        .onChange(of: scraperService.isScraping) { _, scraping in
            if !scraping {
                refreshPosterCacheSize()
            }
        }
    }

    private var bitstreamPassthroughToggleBinding: Binding<Bool> {
        Binding(
            get: { audioCapability.supportsBitstreamPassthrough ? settings.bitstreamPassthroughEnabled : false },
            set: { newValue in
                guard audioCapability.supportsBitstreamPassthrough else { return }
                settings.bitstreamPassthroughEnabled = newValue
            }
        )
    }

    private var bitstreamPassthroughSubtitle: String {
        if audioCapability.supportsBitstreamPassthrough {
            return L10n.localized(
                "silk.app.ui.bitstream_supported_subtitle",
                defaultValue: "Supported; takes exclusive output (adjust volume on receiver)"
            )
        }
        if settings.bitstreamPassthroughEnabled {
            return L10n.localized(
                "silk.app.ui.bitstream_fallback_subtitle",
                defaultValue: "Unsupported by current device; using standard output"
            )
        }
        return L10n.localized(
            "silk.app.ui.bitstream_unsupported_subtitle",
            defaultValue: "Unsupported by current device (requires HDMI/optical receiver)"
        )
    }

    private func settingsToggleRow(title: String, subtitle: String, showProBadge: Bool = false, isOn: Binding<Bool>, isDisabled: Bool = false) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(primaryTextColor)
                    if showProBadge {
                        proThemeBadge(isUnlocked: licenseEngine.isProActive)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(secondaryTextColor)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(isDisabled)
        }
        .frame(minHeight: 34)
    }

    private func lanPillButton(
        title: String,
        isDestructive: Bool = false,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let fgColor: Color = {
            if isDestructive {
                return Color.red.opacity(isLightPro ? 0.85 : 0.90)
            }
            return isProThemed ? currentTheme.primaryText : .primary
        }()
        return Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(fgColor)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isProThemed ? currentTheme.pillSurface : Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(isProThemed ? currentTheme.borderColor : Color(nsColor: .separatorColor), lineWidth: 0.75)
                )
                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .focusEffectDisabled()
        .disabled(disabled)
        .opacity(disabled ? 0.42 : 1.0)
    }

    private func triggerActivation() {
        let key = licenseKeyInput
        Task {
            let result = await licenseEngine.activate(licenseKey: key)
            if case .success = result {
                licenseKeyInput = ""
                SilkProIconManager.syncApplicationIcon(isProActive: true)
            }
        }
    }

    // MARK: - 4. About Tab (关于)
    private var appVersionLabel: String {
        let full = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0.0"
        return full.replacingOccurrences(of: "-pro", with: "").replacingOccurrences(of: "-dev", with: "")
    }

    private var proSuperscriptBadge: some View {
        SilkProBadgeView(
            fontSize: 8.5,
            horizontalPadding: 4.5,
            verticalPadding: 1.5,
            cornerRadius: 3.5
        )
    }

    private var aboutSection: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 10)

            // Header: App Icon + Title with Pro Badge + Slogan
            VStack(spacing: 6) {
                if let appIcon = SilkProIconManager.currentDisplayIcon(isProActive: licenseEngine.isPaidProActive) {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 58, height: 58)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .shadow(color: Color.black.opacity(0.18), radius: 6, x: 0, y: 3)
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .stroke(licenseEngine.isPaidProActive ? Color(red: 0.86, green: 0.20, blue: 0.24).opacity(0.38) : Color.white.opacity(0.12), lineWidth: 1)
                        )
                }

                HStack(alignment: .top, spacing: 5) {
                    if licenseEngine.isPaidProActive {
                        // Invisible symmetrical placeholder to guarantee SilkPlayer stays 100% centered with Logo
                        proSuperscriptBadge
                            .hidden()
                    }

                    Text("SilkPlayer")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundColor(.primary)

                    if licenseEngine.isPaidProActive {
                        proSuperscriptBadge
                            .offset(y: -4)
                    }
                }

                Text(L10n.localized("silk.app.ui.native_minimal_ultra_light_effortless", defaultValue: "Native · Minimal · Ultra-light · Effortless"))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(.secondary.opacity(0.9))
            }

            Spacer().frame(height: 10)

            // License Activation & Purchase
            settingsFormCard {
                if licenseEngine.isPaidProActive {
                    VStack(spacing: 5) {
                        HStack(spacing: 6) {
                            SilkGlassSystemIcon("checkmark.seal.fill", size: 16, tint: Color.green)

                            Text(L10n.localized("silk.app.ui.pro_activated", defaultValue: "Pro · Activated"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(primaryTextColor)
                        }

                        Text(L10n.localizedFormat("silk.app.fmt.version_label", defaultFormat: "Version %@", appVersionLabel))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(secondaryTextColor)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
                } else {
                    proActivationPromptCard
                }
            }
            .padding(.horizontal, 24)

            Spacer().frame(height: 10)

            // Core Specs Inset Card
            settingsFormCard {
                aboutInfoRow(
                    icon: "sparkles.tv",
                    title: L10n.localized("silk.app.ui.rendering_pipeline", defaultValue: "Rendering Pipeline"),
                    value: "Apple Silicon Metal Direct (Zero-Copy)"
                )
                cardRowDivider
                aboutInfoRow(
                    icon: "slider.horizontal.3",
                    title: L10n.localized("silk.app.ui.decode_core", defaultValue: "Decode Core"),
                    value: "SilkCoreKit · VideoToolbox HW · FFmpeg (LGPL)"
                )
                cardRowDivider
                aboutInfoRow(
                    icon: "checkmark.seal.fill",
                    title: L10n.localized("silk.app.ui.application_shell", defaultValue: "Application Shell"),
                    value: "GNU LGPL v3.0"
                )
                cardRowDivider
                aboutInfoRow(
                    icon: "lock.fill",
                    title: L10n.localized("silk.app.ui.core_engine", defaultValue: "Core Engine"),
                    value: "SilkCoreKit Proprietary"
                )
            }
            .padding(.horizontal, tabHorizontalPadding)

            Spacer().frame(height: 14)

            // Action Links & Updates
            HStack(spacing: 10) {
                let hasUpdate = updateService.hasPendingUpdate
                let updateAccent: Color = isProThemed ? currentTheme.accentColor : Color.accentColor
                Button {
                    updateService.checkManually()
                } label: {
                    HStack(spacing: 5) {
                        Group {
                            if updateService.isChecking {
                                ProgressView()
                                    .controlSize(.small)
                                    .scaleEffect(0.65)
                            } else if hasUpdate {
                                SilkGlassSystemIcon("arrow.up.circle.fill", size: 14, tint: updateAccent)
                            } else {
                                SilkGlassSystemIcon("arrow.triangle.2.circlepath", size: 14, tint: isProThemed ? currentTheme.primaryText : .primary)
                            }
                        }
                        .frame(width: 14, height: 14)
                        Text(
                            hasUpdate
                                ? L10n.localized("silk.app.ui.update_available", defaultValue: "Update Available")
                                : L10n.localized("silk.app.ui.check_for_updates", defaultValue: "Check for Updates")
                        )
                            .font(.system(size: 11.5, weight: hasUpdate ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundColor(hasUpdate ? updateAccent : (isProThemed ? currentTheme.primaryText : .primary))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(
                                hasUpdate
                                    ? updateAccent.opacity(isLightPro ? 0.14 : 0.18)
                                    : (isProThemed ? currentTheme.pillSurface : Color(nsColor: .controlBackgroundColor))
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(
                                hasUpdate
                                    ? updateAccent.opacity(0.55)
                                    : (isProThemed ? currentTheme.borderColor : Color(nsColor: .separatorColor)),
                                lineWidth: hasUpdate ? 0.95 : 0.75
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(updateService.isChecking)
                .focusable(false)
                .focusEffectDisabled()

                Button {
                    if let url = URL(string: "https://silkplayer.com") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    HStack(spacing: 5) {
                        SilkGlassSystemIcon("safari", size: 14, tint: isProThemed ? currentTheme.primaryText : .primary)
                        Text(L10n.localized("silk.app.ui.project_website", defaultValue: "Project Website"))
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundColor(isProThemed ? currentTheme.primaryText : .primary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isProThemed ? currentTheme.pillSurface : Color(nsColor: .controlBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isProThemed ? currentTheme.borderColor : Color(nsColor: .separatorColor), lineWidth: 0.75)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .focusable(false)
                .focusEffectDisabled()

                Button {
                    openLicensesNotice()
                } label: {
                    HStack(spacing: 5) {
                        SilkGlassSystemIcon("doc.text", size: 14, tint: isProThemed ? currentTheme.primaryText : .primary)
                        Text(L10n.localized("silk.app.ui.licenses_notices", defaultValue: "Licenses & Notices"))
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundColor(isProThemed ? currentTheme.primaryText : .primary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isProThemed ? currentTheme.pillSurface : Color(nsColor: .controlBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isProThemed ? currentTheme.borderColor : Color(nsColor: .separatorColor), lineWidth: 0.75)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .focusable(false)
                .focusEffectDisabled()
            }
            .padding(.horizontal, tabHorizontalPadding)

            Spacer().frame(height: 8)

            Text(L10n.localized("silk.about.copyright", defaultValue: "Copyright © 2026 SilkPlayer. All rights reserved."))
                .font(.system(size: 10.5))
                .foregroundColor(.secondary.opacity(0.6))
                .padding(.bottom, tabBottomPadding)
        }
        .frame(maxWidth: .infinity)
    }

    private func openLicensesNotice() {
        if let bundlePath = Bundle.main.resourcePath {
            let licensesPath = (bundlePath as NSString).appendingPathComponent("Licenses/THIRD_PARTY_LICENSES.txt")
            let fileURL = URL(fileURLWithPath: licensesPath)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                NSWorkspace.shared.open(fileURL)
                return
            }
        }
        if let url = URL(string: "https://github.com/meowvia/SilkPlayer/blob/main/Documentation/THIRD_PARTY.md") {
            NSWorkspace.shared.open(url)
        }
    }

    private func aboutInfoRow(icon: String, title: String, value: String, url: URL? = nil) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                SilkGlassSystemIcon(icon, size: 14.5, tint: .secondary.opacity(0.8))
                    .frame(width: 16)

                Text(title)
                    .font(.system(size: 12))
                    .foregroundColor(secondaryTextColor)
            }
            .frame(width: 148, alignment: .leading)

            if let url {
                Link(value, destination: url)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(isProThemed ? currentTheme.accentColor : .accentColor)
            } else {
                Text(value)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(primaryTextColor.opacity(0.9))
                    .textSelection(.enabled)
            }

            Spacer()
        }
        .frame(height: 24)
    }

    // MARK: - Reusable Card Form Component
    private func settingsFormCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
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

    private func proThemeBadge(isUnlocked: Bool) -> some View {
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

    private func selectFolder() {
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
