import SwiftUI
import AppKit
import SilkCoreKit

@MainActor
extension SilkSettingsView {
    // MARK: - 4. About Tab (关于)
    var appVersionLabel: String {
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

    var aboutSection: some View {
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

}
