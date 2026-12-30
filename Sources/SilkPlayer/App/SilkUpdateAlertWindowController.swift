import SwiftUI
import AppKit
import SilkCoreKit

/// Structured line element parsed from plain-text update release notes.
public enum SilkUpdateNoteBlock: Equatable {
    case heading(String)
    case bullet(String)
    case paragraph(String)
}

/// Parses plain-text release notes into centered headings, hanging-indent bullets, and paragraphs.
public enum SilkUpdateNotesParser {
    public static func parse(_ raw: String) -> [SilkUpdateNoteBlock] {
        let lines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        return lines.map { line in
            if line.hasPrefix("• ") {
                return .bullet(String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                return .bullet(String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            }
            if line.hasSuffix(":") || line.hasSuffix("：") {
                return .heading(line)
            }
            return .paragraph(line)
        }
    }
}

private final class SilkUpdateCardWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Centered frosted SwiftUI card window for update prompts:
/// centered app icon, centered title/heading, left-aligned hanging-indent bullets, centered footer action note.
@MainActor
public final class SilkUpdateAlertWindowController {
    private static var activeController: SilkUpdateAlertWindowController?
    private let window: SilkUpdateCardWindow
    private let onAccept: () -> Void
    private let onDecline: () -> Void
    private var didResolve = false

    private init(
        version: String,
        notesText: String,
        actionNote: String,
        onAccept: @escaping () -> Void,
        onDecline: @escaping () -> Void
    ) {
        self.onAccept = onAccept
        self.onDecline = onDecline

        let width: CGFloat = 416
        let styleMask: NSWindow.StyleMask = [.borderless, .fullSizeContentView]
        let win = SilkUpdateCardWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 260),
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

        let contentView = SilkUpdateAlertCardView(
            version: version,
            notesText: notesText,
            actionNote: actionNote,
            onAccept: { [weak self] in
                self?.resolve(accepted: true)
            },
            onDecline: { [weak self] in
                self?.resolve(accepted: false)
            }
        )

        let hosting = NSHostingView(rootView: contentView)
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: 260)
        hosting.layoutSubtreeIfNeeded()
        let fit = hosting.fittingSize
        let resolvedSize = NSSize(width: width, height: max(210, ceil(fit.height)))
        hosting.frame = NSRect(origin: .zero, size: resolvedSize)
        win.contentView = hosting
        win.setContentSize(resolvedSize)
    }

    public static func present(
        version: String,
        notesText: String,
        actionNote: String,
        onAccept: @escaping () -> Void,
        onDecline: @escaping () -> Void
    ) {
        activeController?.dismiss()
        let controller = SilkUpdateAlertWindowController(
            version: version,
            notesText: notesText,
            actionNote: actionNote,
            onAccept: onAccept,
            onDecline: onDecline
        )
        activeController = controller
        controller.centerAndShow()
    }

    public static func dismissActive() {
        activeController?.dismiss()
    }

    private func resolve(accepted: Bool) {
        guard !didResolve else { return }
        didResolve = true
        dismiss()
        if accepted {
            onAccept()
        } else {
            onDecline()
        }
    }

    private func centerAndShow() {
        NSApp?.activate(ignoringOtherApps: true)
        let size = window.frame.size
        let anchorRect: NSRect = {
            if let keyWin = NSApp?.keyWindow, keyWin.isVisible, keyWin !== window {
                return keyWin.frame
            }
            if let settingsWin = PlayerWindowManager.shared.settingsWindow, settingsWin.isVisible {
                return settingsWin.frame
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
                win.close()
            }
        })
    }
}

private struct SilkUpdateAlertCardView: View {
    let version: String
    let notesText: String
    let actionNote: String
    let onAccept: () -> Void
    let onDecline: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var settings = AppSettings.shared

    init(
        version: String,
        notesText: String,
        actionNote: String,
        onAccept: @escaping () -> Void,
        onDecline: @escaping () -> Void
    ) {
        self.version = version
        self.notesText = notesText
        self.actionNote = actionNote
        self.onAccept = onAccept
        self.onDecline = onDecline
    }

    private var blocks: [SilkUpdateNoteBlock] {
        SilkUpdateNotesParser.parse(notesText)
    }

    private var isProActive: Bool {
        SilkProLicenseEngine.shared.isProActive
    }

    private var accentColor: Color {
        if isProActive {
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

    private var titleText: String {
        L10n.localizedFormat(
            "silk.app.fmt.update_available_title",
            defaultFormat: "New version %@ is available. Update now?",
            version
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            if let icon = SilkProIconManager.currentDisplayIcon(isProActive: isProActive) {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .shadow(color: Color.black.opacity(0.22), radius: 8, x: 0, y: 4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(
                                isProActive
                                    ? Color(red: 0.86, green: 0.20, blue: 0.24).opacity(0.42)
                                    : Color.white.opacity(0.18),
                                lineWidth: 1
                            )
                    )
                    .padding(.bottom, 14)
            }

            Text(titleText)
                .font(.system(size: 16.5, weight: .bold))
                .foregroundColor(.primary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)

            if !blocks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        switch block {
                        case .heading(let text):
                            Text(text)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.primary.opacity(0.88))
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.bottom, 4)
                        case .bullet(let text):
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Text("•")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.secondary)
                                Text(text)
                                    .font(.system(size: 13, weight: .regular))
                                    .foregroundColor(.primary.opacity(0.88))
                                    .lineSpacing(2)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                        case .paragraph(let text):
                            Text(text)
                                .font(.system(size: 13, weight: .regular))
                                .foregroundColor(.primary.opacity(0.84))
                                .lineSpacing(3)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.bottom, 16)
            }

            Rectangle()
                .fill(colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.09))
                .frame(height: 0.75)
                .padding(.bottom, 12)

            Text(actionNote)
                .font(.system(size: 12, weight: .regular))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)

            HStack(spacing: 12) {
                Button(action: onDecline) {
                    Text(L10n.localized("silk.app.ui.no", defaultValue: "No"))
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

                Button(action: onAccept) {
                    Text(L10n.localized("silk.app.ui.yes", defaultValue: "Yes"))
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
        .padding(.horizontal, 28)
        .padding(.top, 26)
        .padding(.bottom, 22)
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
