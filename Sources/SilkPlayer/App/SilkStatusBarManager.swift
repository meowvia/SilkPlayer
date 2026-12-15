import AppKit
import SwiftUI
import SilkCoreKit

/// Status bar manager enabling background playback with zero Dock footprint (`NSApplication.ActivationPolicy.accessory`).
@MainActor
public final class SilkStatusBarManager: NSObject, NSMenuDelegate {
    public static let shared = SilkStatusBarManager()

    /// Flag indicating whether SilkPlayer is currently minimized to the status bar in background playback mode.
    public private(set) var isBackgroundPlaybackActive = false

    private var statusItem: NSStatusItem?
    private weak var hiddenWindow: NSWindow?
    private var boundSessionId: UUID?
    private var pendingSingleClickTask: Task<Void, Never>?
    private var lastLeftClickTime: TimeInterval = 0
    private lazy var statusMenu: NSMenu = {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        return menu
    }()

    private override init() {
        super.init()
    }

    // MARK: - Public Entrypoints

    /// Minimizes the player to the macOS status bar and completely removes the Dock icon.
    public func enterBackgroundMode(window: NSWindow? = nil) {
        let targetWindow = window
            ?? PlayerWindowManager.shared.activeSession(preferKey: true)?.window
            ?? NSApp.keyWindow
            ?? NSApp.windows.first(where: { $0.isVisible && !$0.className.contains("NSStatusBarWindow") })

        isBackgroundPlaybackActive = true
        hiddenWindow = targetWindow

        if let active = PlayerWindowManager.shared.activeSession(preferKey: true) {
            boundSessionId = active.id
        } else if let matched = PlayerWindowManager.shared.sessions.first(where: { $0.window === targetWindow }) {
            boundSessionId = matched.id
        }

        installStatusItemIfNeeded()

        // 1. Order out active window
        targetWindow?.orderOut(nil)

        // 2. Erase Dock icon and Cmd+Tab entry
        if !isUnitTestEnvironment {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    /// Restores the player window to the foreground and brings back the standard Dock icon.
    public func exitBackgroundMode() {
        // 1. Restore standard application activation policy with Dock presence
        if !isUnitTestEnvironment {
            NSApp.setActivationPolicy(.regular)
        }

        // 2. Bring window to front
        let targetWindow = hiddenWindow
            ?? PlayerWindowManager.shared.activeSession(preferKey: true)?.window
            ?? PlayerWindowManager.shared.sessions.first(where: { $0.window != nil })?.window

        if let win = targetWindow {
            win.makeKeyAndOrderFront(nil)
        } else {
            PlayerWindowManager.shared.openNewWindow()
        }

        if !isUnitTestEnvironment {
            NSApp.activate(ignoringOtherApps: true)
        }

        // 3. Tear down status bar item
        removeStatusItem()

        isBackgroundPlaybackActive = false
        hiddenWindow = nil
        boundSessionId = nil
    }

    private var isUnitTestEnvironment: Bool {
        NSClassFromString("XCTestCase") != nil
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
    }

    // MARK: - Status Item Lifecycle

    private func installStatusItemIfNeeded() {
        guard statusItem == nil, !isUnitTestEnvironment else { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let img = makeStatusBarBrandImage()
            img.accessibilityDescription = "SilkPlayer"
            button.image = img
            button.toolTip = L10n.localized("silk.app.ui.silkplayer_click_for_controls_double_d2df6c", defaultValue: "SilkPlayer (Click for controls, Double-click to show player)")
            button.target = self
            button.action = #selector(handleStatusBarButtonAction(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        statusItem = item
    }

    private func removeStatusItem() {
        pendingSingleClickTask?.cancel()
        pendingSingleClickTask = nil
        lastLeftClickTime = 0
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    /// Renders the official SilkPlayer logo (Pro or Standard) scaled cleanly to fit the menu bar.
    public func makeStatusBarBrandImage(
        isProActive: Bool = SilkProLicenseEngine.shared.isProActive
    ) -> NSImage {
        if let brandIcon = SilkProIconManager.currentDisplayIcon(isProActive: isProActive) {
            let targetSize = NSSize(width: 18, height: 18)
            let rendered = NSImage(size: targetSize, flipped: false) { rect in
                NSGraphicsContext.current?.imageInterpolation = .high
                let clipRect = rect.insetBy(dx: 0.5, dy: 0.5)
                NSBezierPath(roundedRect: clipRect, xRadius: 4.0, yRadius: 4.0).addClip()
                // Compensate for the standard 1024px macOS icon squircle margin so the emblem fills 17pt cleanly.
                let drawRect = rect.insetBy(dx: -2.0, dy: -2.0)
                brandIcon.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                return true
            }
            rendered.isTemplate = false
            return rendered
        }

        let fallback = SilkGlassIconRenderer.templateNSImage(for: .statusBarTemplate, pointSize: 15)
        fallback.isTemplate = true
        return fallback
    }

    @objc private func handleStatusBarButtonAction(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = (event?.type == .rightMouseUp) || (event?.modifierFlags.contains(.control) == true)
        let clickCount = event?.clickCount ?? 1
        handleStatusBarClick(isRightClick: isRightClick, clickCount: clickCount)
    }

    /// Dispatches left single-click menu, right-click menu, and left double-click foreground restore.
    public func handleStatusBarClick(isRightClick: Bool, clickCount: Int) {
        if isRightClick {
            pendingSingleClickTask?.cancel()
            pendingSingleClickTask = nil
            lastLeftClickTime = 0
            showStatusMenu()
            return
        }

        let now = CACurrentMediaTime()
        let doubleClickThreshold = max(0.32, min(0.50, NSEvent.doubleClickInterval))
        let isRapidSecondClick = (pendingSingleClickTask != nil) && (lastLeftClickTime > 0) && ((now - lastLeftClickTime) <= doubleClickThreshold)

        if clickCount >= 2 || isRapidSecondClick {
            pendingSingleClickTask?.cancel()
            pendingSingleClickTask = nil
            lastLeftClickTime = 0
            exitBackgroundMode()
            return
        }

        lastLeftClickTime = now
        pendingSingleClickTask?.cancel()
        let menuDelayNs = UInt64(doubleClickThreshold * 1_000_000_000)
        pendingSingleClickTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: menuDelayNs)
            guard let self, !Task.isCancelled else { return }
            self.pendingSingleClickTask = nil
            self.lastLeftClickTime = 0
            self.showStatusMenu()
        }
    }

    private func showStatusMenu() {
        guard let item = statusItem, let button = item.button else { return }
        item.menu = statusMenu
        button.performClick(nil)
        item.menu = nil
    }

    // MARK: - Dynamic Menu Construction

    public func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()

        let session = currentSession()
        let player = session?.player
        let rawTitle = player?.mediaTitle ?? ""
        let isPlaying = player?.isPlaying ?? false

        // 1. Media Info Header (Read-only)
        let displayTitle = rawTitle.isEmpty
            ? (isPlaying ? L10n.localized("silk.app.ui.playing_audio", defaultValue: "Playing Audio") : "SilkPlayer")
            : rawTitle

        let headerItem = NSMenuItem(title: displayTitle, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        menu.addItem(NSMenuItem.separator())

        // 2. Transport Controls: Previous, Play/Pause, Next
        let prevItem = NSMenuItem(
            title: L10n.localized("silk.app.ui.previous_track", defaultValue: "Previous Track"),
            action: #selector(handlePreviousTrack),
            keyEquivalent: ""
        )
        prevItem.target = self
        prevItem.isEnabled = session?.playPreviousHandler != nil
        menu.addItem(prevItem)

        let playPauseTitle = isPlaying
            ? L10n.localized("silk.app.ui.pause", defaultValue: "Pause")
            : L10n.localized("silk.app.ui.play", defaultValue: "Play")
        let playPauseItem = NSMenuItem(
            title: playPauseTitle,
            action: #selector(handleTogglePlayPause),
            keyEquivalent: ""
        )
        playPauseItem.target = self
        playPauseItem.isEnabled = player != nil
        menu.addItem(playPauseItem)

        let nextItem = NSMenuItem(
            title: L10n.localized("silk.app.ui.next_track", defaultValue: "Next Track"),
            action: #selector(handleNextTrack),
            keyEquivalent: ""
        )
        nextItem.target = self
        nextItem.isEnabled = session?.playNextHandler != nil
        menu.addItem(nextItem)

        menu.addItem(NSMenuItem.separator())

        // 3. Open Player & Quit
        let openItem = NSMenuItem(
            title: L10n.localized("silk.app.ui.open_player", defaultValue: "Open Player"),
            action: #selector(handleOpenPlayer),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let quitItem = NSMenuItem(
            title: L10n.localized("silk.app.ui.quit_silkplayer", defaultValue: "Quit SilkPlayer"),
            action: #selector(handleQuitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Actions

    @objc private func handlePreviousTrack() {
        currentSession()?.playPreviousHandler?()
    }

    @objc private func handleTogglePlayPause() {
        currentSession()?.player?.togglePlayPause()
    }

    @objc private func handleNextTrack() {
        currentSession()?.playNextHandler?()
    }

    @objc private func handleOpenPlayer() {
        exitBackgroundMode()
    }

    @objc private func handleQuitApp() {
        NSApp.terminate(nil)
    }

    private func currentSession() -> PlayerWindowSession? {
        if let id = boundSessionId, let matched = PlayerWindowManager.shared.session(for: id) {
            return matched
        }
        return PlayerWindowManager.shared.activeSession(preferKey: true)
            ?? PlayerWindowManager.shared.sessions.first
    }
}
