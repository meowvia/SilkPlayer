import SwiftUI
import AppKit
import SilkCoreKit

/// Coordinates the one-time left sidebar expand handle highlight after the user starts a Pro trial.
@MainActor
public final class SilkTrialOnboardingState: ObservableObject {
    public static let shared = SilkTrialOnboardingState()
    private static let dismissedDefaultsKey = "silk.pro.trial.sidebarGuideDismissed"

    @Published public private(set) var isSidebarGuidePulsing: Bool = false

    private init() {}

    public func startSidebarGuideIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.dismissedDefaultsKey) else { return }
        guard SilkProLicenseEngine.shared.isProActive else { return }
        isSidebarGuidePulsing = true
    }

    public func markSidebarGuideDismissed() {
        isSidebarGuidePulsing = false
        UserDefaults.standard.set(true, forKey: Self.dismissedDefaultsKey)
    }

    public func stopSidebarGuideWithoutPersisting() {
        isSidebarGuidePulsing = false
    }
}

private final class SilkTrialCardWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Centered frosted SwiftUI card window replacing left-aligned NSAlert for Pro trial notices.
@MainActor
public final class SilkTrialNoticeWindowController {
    private static var activeController: SilkTrialNoticeWindowController?
    private let window: SilkTrialCardWindow

    private init(event: SilkProTrialEvent) {
        let styleMask: NSWindow.StyleMask = [.borderless, .fullSizeContentView]
        let win = SilkTrialCardWindow(
            contentRect: NSRect(x: 0, y: 0, width: 416, height: 240),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.level = .floating
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        self.window = win

        let contentView = SilkTrialNoticeCardView(
            event: event,
            onPrimaryAction: { [weak self] in
                self?.dismiss()
                switch event {
                case .welcomeStarted:
                    SilkTrialOnboardingState.shared.startSidebarGuideIfNeeded()
                case .expiringSoon, .expiredNotice:
                    let targetURL = SilkProLicenseEngine.shared.purchaseURL
                        ?? URL(string: "https://silkplayer.com/#pricing")
                    if let targetURL {
                        NSWorkspace.shared.open(targetURL)
                    }
                case .none:
                    break
                @unknown default:
                    break
                }
            },
            onSecondaryAction: { [weak self] in
                self?.dismiss()
            }
        )

        let hosting = NSHostingView(rootView: contentView)
        hosting.frame = NSRect(x: 0, y: 0, width: 416, height: 240)
        hosting.layoutSubtreeIfNeeded()
        let fit = hosting.fittingSize
        let resolvedSize = NSSize(width: 416, height: max(200, ceil(fit.height)))
        hosting.frame = NSRect(origin: .zero, size: resolvedSize)
        win.contentView = hosting
        win.setContentSize(resolvedSize)
    }

    public static func present(event: SilkProTrialEvent) {
        guard event != .none else { return }
        activeController?.dismiss()
        let controller = SilkTrialNoticeWindowController(event: event)
        activeController = controller
        controller.centerAndShow()
    }

    private func centerAndShow() {
        NSApp?.activate(ignoringOtherApps: true)
        let size = window.frame.size
        let anchorRect: NSRect = {
            if let keyWin = NSApp?.keyWindow, keyWin.isVisible, keyWin !== window {
                return keyWin.frame
            }
            if let mainWin = PlayerWindowManager.shared.sessions.compactMap({ $0.window }).first(where: { $0.isVisible }) {
                return mainWin.frame
            }
            return NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        }()
        let screenVisible = NSScreen.screens.first(where: { $0.frame.intersects(anchorRect) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? anchorRect
        var originX = anchorRect.midX - size.width * 0.5
        var originY = anchorRect.midY - size.height * 0.5
        originX = max(screenVisible.minX + 16, min(screenVisible.maxX - size.width - 16, originX))
        originY = max(screenVisible.minY + 16, min(screenVisible.maxY - size.height - 16, originY))
        window.setFrameOrigin(NSPoint(x: round(originX), y: round(originY)))
        window.alphaValue = 0.0
        window.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1.0
        }
    }

    private func dismiss() {
        let win = window
        if Self.activeController === self {
            Self.activeController = nil
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            win.animator().alphaValue = 0.0
        }, completionHandler: {
            Task { @MainActor in
                win.orderOut(nil)
            }
        })
    }
}

private struct SilkTrialNoticeCardView: View {
    let event: SilkProTrialEvent
    let onPrimaryAction: () -> Void
    let onSecondaryAction: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var settings = AppSettings.shared

    init(
        event: SilkProTrialEvent,
        onPrimaryAction: @escaping () -> Void,
        onSecondaryAction: @escaping () -> Void
    ) {
        self.event = event
        self.onPrimaryAction = onPrimaryAction
        self.onSecondaryAction = onSecondaryAction
    }

    private var isWelcome: Bool {
        if case .welcomeStarted = event { return true }
        return false
    }

    private var useProIcon: Bool {
        switch event {
        case .welcomeStarted, .expiringSoon:
            return true
        case .expiredNotice, .none:
            return false
        @unknown default:
            return false
        }
    }

    private var titleText: String {
        switch event {
        case .welcomeStarted:
            return L10n.localized(
                "silk.app.ui.trial_welcome_title",
                defaultValue: "Welcome to SilkPlayer Pro"
            )
        case .expiringSoon:
            return L10n.localized(
                "silk.app.ui.trial_expiring_soon_title",
                defaultValue: "Pro Trial Ending Soon"
            )
        case .expiredNotice:
            return L10n.localized(
                "silk.app.ui.trial_expiring_title",
                defaultValue: "Notice"
            )
        case .none:
            return ""
        @unknown default:
            return ""
        }
    }

    private var messageText: String {
        switch event {
        case .welcomeStarted(let durationSeconds):
            if durationSeconds >= 86400 {
                let days = Int64(max(1, durationSeconds / 86400))
                return L10n.localizedFormat(
                    "silk.app.fmt.trial_welcome_message_days",
                    defaultFormat: "Your %lld-day full-featured SilkPlayer Pro free trial is now active. Configure your personal media library from the left sidebar, or turn off \"Enable Media Library\" in Settings → Library to return to the minimal player interface.",
                    days
                )
            } else {
                let minutes = Int64(max(1, durationSeconds / 60))
                return L10n.localizedFormat(
                    "silk.app.fmt.trial_welcome_message_minutes",
                    defaultFormat: "Your %lld-minute full-featured SilkPlayer Pro free trial is now active. Configure your personal media library from the left sidebar, or turn off \"Enable Media Library\" in Settings → Library to return to the minimal player interface.",
                    minutes
                )
            }
        case .expiringSoon(let remainingSeconds):
            if remainingSeconds >= 3600 {
                let hours = max(1, Int64(round(Double(remainingSeconds) / 3600.0)))
                return L10n.localizedFormat(
                    "silk.app.fmt.trial_expiring_message_hours",
                    defaultFormat: "Your SilkPlayer Pro trial will end in %lld hours. Your media library data will be safely preserved, and SilkPlayer will automatically switch back to the basic edition upon expiry. Enjoy your movies.",
                    hours
                )
            } else {
                let minutes = max(1, Int64(ceil(Double(remainingSeconds) / 60.0)))
                return L10n.localizedFormat(
                    "silk.app.fmt.trial_expiring_message_minutes",
                    defaultFormat: "Your SilkPlayer Pro trial will end in %lld minutes. Your media library data will be safely preserved, and SilkPlayer will automatically switch back to the basic edition upon expiry. Enjoy your movies.",
                    minutes
                )
            }
        case .expiredNotice:
            return L10n.localized(
                "silk.app.ui.trial_expired_missed_message",
                defaultValue: "Your SilkPlayer Pro trial has ended. Your media library data has been safely preserved, and SilkPlayer has switched back to the basic edition. Enjoy your movies."
            )
        case .none:
            return ""
        @unknown default:
            return ""
        }
    }

    private var accentColor: Color {
        if SilkProLicenseEngine.shared.isProActive {
            return settings.proLibraryTheme.accentColor
        }
        return Color.accentColor
    }

    private var cardBorderColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)
    }

    private var cardTintColor: Color {
        colorScheme == .dark ? Color(white: 0.11).opacity(0.72) : Color(white: 0.97).opacity(0.84)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Centered App Logo
            if let icon = SilkProIconManager.currentDisplayIcon(isProActive: useProIcon) {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .shadow(color: Color.black.opacity(0.22), radius: 8, x: 0, y: 4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(
                                useProIcon
                                    ? Color(red: 0.86, green: 0.20, blue: 0.24).opacity(0.42)
                                    : Color.white.opacity(0.18),
                                lineWidth: 1
                            )
                    )
                    .padding(.bottom, 14)
            }

            // Centered Title
            Text(titleText)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(.primary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 12)

            // Body Copy (zh-Hans / zh-Hant carry leading \u{3000}\u{3000} indent directly in Localizable.xcstrings)
            Text(messageText)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(.primary.opacity(0.86))
                .lineSpacing(5)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 22)

            // Symmetric Buttons
            if isWelcome {
                Button(action: onPrimaryAction) {
                    Text(L10n.localized(
                        "silk.app.ui.trial_welcome_start",
                        defaultValue: "Start Trial"
                    ))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 176, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(accentColor)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            } else {
                HStack(spacing: 12) {
                    Button(action: onSecondaryAction) {
                        Text(L10n.localized(
                            "silk.app.ui.trial_expired_ok",
                            defaultValue: "OK"
                        ))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.12), lineWidth: 0.75)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)

                    Button(action: onPrimaryAction) {
                        Text(L10n.localized(
                            "silk.app.ui.trial_expired_buy_pro",
                            defaultValue: "Buy Pro"
                        ))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(accentColor)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(width: 416)
        .background(
            ZStack {
                VisualEffectView(material: .popover, blendingMode: .behindWindow)
                cardTintColor
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(cardBorderColor, lineWidth: 1)
        )
        .preferredColorScheme(settings.effectiveColorScheme)
    }
}
