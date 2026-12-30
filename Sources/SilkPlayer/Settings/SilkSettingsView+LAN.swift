import SwiftUI
import AppKit
import SilkCoreKit

@MainActor
extension SilkSettingsView {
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
    var proActivationPromptCard: some View {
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

    func proFeatureBinding(_ activeBinding: Binding<Bool>) -> Binding<Bool> {
        licenseEngine.isProActive ? activeBinding : .constant(false)
    }

    var lanSettingsSection: some View {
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

    var bitstreamPassthroughToggleBinding: Binding<Bool> {
        Binding(
            get: { audioCapability.supportsBitstreamPassthrough ? settings.bitstreamPassthroughEnabled : false },
            set: { newValue in
                guard audioCapability.supportsBitstreamPassthrough else { return }
                settings.bitstreamPassthroughEnabled = newValue
            }
        )
    }

    var bitstreamPassthroughSubtitle: String {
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

    func settingsToggleRow(title: String, subtitle: String, showProBadge: Bool = false, isOn: Binding<Bool>, isDisabled: Bool = false) -> some View {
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

    func lanPillButton(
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

}
