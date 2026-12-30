import SwiftUI
import AppKit
import SilkCoreKit

@MainActor
extension SilkSettingsView {
    // MARK: - 1. General Tab (通用)
    var generalSection: some View {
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
    var playbackSection: some View {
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

}
