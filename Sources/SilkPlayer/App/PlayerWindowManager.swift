import Observation
import SwiftUI
import AppKit
import Combine
import QuartzCore
import SilkCoreKit

extension Notification.Name {
    public static let openExternalFileNotification = Notification.Name("com.silkplayer.openExternalFile")
}

/// Session representing an active SilkPlayer window and its isolated playback engine.
@MainActor
@Observable public final class PlayerWindowSession: Identifiable {
    public let id: UUID
    public weak var window: NSWindow?
    public weak var player: (any PlayerControllable)?
    public weak var playlist: PlaylistManager?
    private let isLoadedProvider: (@MainActor () -> Bool)?
    public var testIsKey: Bool?
    public var isSecondaryWindow: Bool = false

    public var openPathHandler: (@MainActor (String) -> Void)?
    public var openPathsHandler: (@MainActor ([String], String?, Bool) -> Void)?
    public var appendPlaylistHandler: (@MainActor ([String]) -> Void)?
    public var openFilePickerHandler: (@MainActor () -> Void)?
    public var openNetworkStreamHandler: (@MainActor () -> Void)?
    public var onKeyDownHandler: (@MainActor (NSEvent) -> NSEvent?)?
    public var onFullScreenChangedHandler: (@MainActor (Bool) -> Void)?
    public var closePlaybackHandler: (@MainActor () -> Void)?
    public var playPreviousHandler: (@MainActor () -> Void)?
    public var playNextHandler: (@MainActor () -> Void)?
    public var windowDelegate: PlayerWindowDelegate?

    public init(
        id: UUID = UUID(),
        window: NSWindow? = nil,
        player: (any PlayerControllable)? = nil,
        isLoadedProvider: (@MainActor () -> Bool)? = nil
    ) {
        self.id = id
        self.window = window
        self.player = player
        self.isLoadedProvider = isLoadedProvider
    }

    public var isLoaded: Bool {
        isLoadedProvider?() ?? (player?.isLoaded ?? false)
    }

    public var isKey: Bool {
        testIsKey ?? (window?.isKeyWindow ?? false)
    }

    public func openPath(_ path: String) {
        openPathHandler?(path)
    }

    public func openPaths(_ paths: [String], preferredPlayPath: String?, didExpandSeries: Bool) {
        if let openPathsHandler {
            openPathsHandler(paths, preferredPlayPath, didExpandSeries)
        } else if let first = preferredPlayPath ?? paths.first {
            openPathHandler?(first)
            let remaining = paths.filter { $0 != first }
            if !remaining.isEmpty {
                appendPlaylistHandler?(remaining)
            }
        }
    }

    public func appendPlaylistPaths(_ paths: [String]) {
        appendPlaylistHandler?(paths)
    }

    public var isAlwaysOnTop: Bool {
        get { PlayerWindowManager.shared.isAlwaysOnTop }
        set { PlayerWindowManager.shared.isAlwaysOnTop = newValue }
    }

    public func toggleAlwaysOnTop() {
        PlayerWindowManager.shared.toggleAlwaysOnTop()
    }

    public func closePlaybackOrReturnToEmpty() {
        if let handler = closePlaybackHandler {
            handler()
        } else if let player = player {
            player.stopAndReturnToLibrary()
        } else {
            window?.close()
        }
    }

    public func stopAndReturnToLibrary() {
        closePlaybackOrReturnToEmpty()
    }
}

public struct PreparedWindowLaunch: Sendable {
    public let sessionId: UUID
    public let isSecondaryWindow: Bool
    public let initialFiles: [String]
    public let preferredPlayPath: String?
    public let didExpandSeries: Bool
    public let createdUptime: TimeInterval

    public init(
        sessionId: UUID,
        isSecondaryWindow: Bool,
        initialFiles: [String],
        preferredPlayPath: String? = nil,
        didExpandSeries: Bool = false,
        createdUptime: TimeInterval
    ) {
        self.sessionId = sessionId
        self.isSecondaryWindow = isSecondaryWindow
        self.initialFiles = initialFiles
        self.preferredPlayPath = preferredPlayPath
        self.didExpandSeries = didExpandSeries
        self.createdUptime = createdUptime
    }
}

public struct MediaImportExpansion: Equatable, Sendable {
    public let paths: [String]
    public let preferredPlayPath: String?
    public let didExpandSeries: Bool

    public init(paths: [String], preferredPlayPath: String?, didExpandSeries: Bool) {
        self.paths = paths
        self.preferredPlayPath = preferredPlayPath
        self.didExpandSeries = didExpandSeries
    }
}

/// Centralized coordinator for window lifecycle, single-window reuse, and multi-window scheduling.
@MainActor
@Observable public final class PlayerWindowManager {
    public static let shared = PlayerWindowManager()
    public static let maxConcurrentWindows = 2

    nonisolated public static var isRunningTests: Bool {
        NSClassFromString("XCTestCase") != nil ||
        NSClassFromString("XCTest") != nil ||
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil ||
        ProcessInfo.processInfo.arguments.contains(where: { $0.contains("xctest") })
    }

    public private(set) var sessions: [PlayerWindowSession] = []
    public private(set) var commandSyncToken: Int = 0

    public func syncCommandState() {
        commandSyncToken &+= 1
    }

    /// Queue for pending files to be consumed by newly spawned windows
    private var pendingQueue: [String] = []
    private var lastSystemOpenPaths: [String] = []
    private var lastSystemOpenTime: TimeInterval = 0.0

    /// Pre-allocated window launch payloads keyed by session UUID (never observed by SwiftUI layout).
    @ObservationIgnored private var preparedWindowRequests: [UUID: PreparedWindowLaunch] = [:]

    /// Registered action from SwiftUI environment to trigger opening a new WindowGroup (legacy/test fallback)
    public var openWindowAction: (@MainActor () -> Void)?

    /// Registered action from SwiftUI environment to open a WindowGroup(for: UUID.self) with pre-allocated session ID
    public var openSessionWindowAction: (@MainActor (UUID) -> Void)?

    private var keyEventMonitor: Any?
    private var keyUpEventMonitor: Any?
    private var rightArrowDownTime: TimeInterval = 0.0
    private var windowObservers: [NSObjectProtocol] = []
    private var settingsWindowObserver: NSObjectProtocol?

    public init() {
        setupGlobalNotifications()
        setupGlobalKeyMonitor()
    }

    private func setupGlobalNotifications() {
        let obs1 = NotificationCenter.default.addObserver(
            forName: .openExternalFileNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let path = notification.object as? String
            MainActor.assumeIsolated {
                if let path = path {
                    self?.openExternalFiles([path])
                }
            }
        }
        let obs2 = NotificationCenter.default.addObserver(
            forName: NSWindow.didEnterFullScreenNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let notifWindow = notification.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self = self, let notifWindow = notifWindow else { return }
                for s in self.sessions where s.window === notifWindow {
                    s.onFullScreenChangedHandler?(true)
                }
                if let settings = self.settingsWindow {
                    settings.level = .floating
                }
            }
        }
        let obs3 = NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let notifWindow = notification.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self = self, let notifWindow = notifWindow else { return }
                for s in self.sessions where s.window === notifWindow {
                    s.onFullScreenChangedHandler?(false)
                }
                if let settings = self.settingsWindow {
                    settings.level = .floating
                }
            }
        }
        let obs4 = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let notifWindow = notification.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self = self, let notifWindow = notifWindow else { return }
                self.syncCommandState()
                // Only insert .fullScreenPrimary into non-audio player session windows, never settingsWindow
                if notifWindow !== self.settingsWindow,
                   let session = self.sessions.first(where: { $0.window === notifWindow }) {
                    if session.player?.isProMusicModeActive == true {
                        (session.player as? PlayerCore)?.configureMusicModeChrome(on: notifWindow)
                    } else {
                        notifWindow.collectionBehavior.insert([.fullScreenPrimary, .fullScreenAllowsTiling])
                    }
                }
            }
        }
        let obs5 = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeScreenNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let notifWindow = notification.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self = self, let notifWindow = notifWindow else { return }
                if let session = self.sessions.first(where: { $0.window === notifWindow }),
                   session.player?.isProMusicModeActive == true,
                   !MusicWindowDragCoordinator.shared.isDragging {
                    (session.player as? PlayerCore)?.applyAudioWindowGeometry(animated: true)
                }
            }
        }
        let obs6 = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                for session in self.sessions where session.player?.isProMusicModeActive == true {
                    (session.player as? PlayerCore)?.applyAudioWindowGeometry(animated: true)
                }
            }
        }
        windowObservers = [obs1, obs2, obs3, obs4, obs5, obs6]
    }

    private func setupGlobalKeyMonitor() {
        guard keyEventMonitor == nil else { return }
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }

            let flags = event.modifierFlags.intersection([.deviceIndependentFlagsMask])

            // 1. Settings Window Key Event Isolation:
            // If the key event is directed to settingsWindow or settingsWindow is currently Key:
            if let settings = self.settingsWindow, (event.window === settings || (settings.isKeyWindow && event.window == nil)) {
                // Command + W: Close settings window cleanly, never terminate playback!
                if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "w" {
                    self.closeSettings()
                    return nil
                }

                // Esc (keyCode 53): Close settings window cleanly, never leak to player!
                if flags.isEmpty && event.keyCode == 53 {
                    self.closeSettings()
                    return nil
                }

                // Command + ,: Toggle/close settings window cleanly
                if flags.contains(.command) && event.charactersIgnoringModifiers == "," {
                    self.closeSettings()
                    return nil
                }

                // All other keys inside settings window (Space, Arrows, F, M, S, etc.)
                // MUST proceed normally through the responder chain of settingsWindow
                // and MUST NEVER be leaked or routed to background playback!
                return event
            }

            // 2. Media Detail View Active Passthrough:
            // When user is inspecting media details in the library (while idle, not actively playing),
            // pass Space (49) and Escape (53) directly through to SwiftUI SilkMediaDetailView.
            let detailTargetWindow = event.window ?? NSApp?.keyWindow
            let detailTargetSession = (detailTargetWindow != nil ? self.sessions.first(where: { $0.window === detailTargetWindow }) : nil) ?? self.activeSession(preferKey: true)
            if flags.isEmpty &&
               SilkMediaLibraryEngine.shared.activeDetailPath != nil &&
               detailTargetSession?.isLoaded != true &&
               detailTargetSession?.isSecondaryWindow != true {
                if event.keyCode == 49 || event.keyCode == 53 {
                    return event
                }
            }

            if let responder = event.window?.firstResponder, responder is NSTextView {
                if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "w" {
                    self.closePlaybackOrReturnToEmpty()
                    return nil
                }
                return event
            }

            // Command + , (Preferences)
            if flags.contains(.command) && event.charactersIgnoringModifiers == "," {
                self.openSettings()
                return nil
            }

            // Command + / or Command + ? (Shortcuts Cheatsheet)
            if flags.contains(.command) && (event.charactersIgnoringModifiers == "/" || event.charactersIgnoringModifiers == "?") {
                self.openShortcutsCheatsheet()
                return nil
            }

            // Command + O (Open File)
            if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "o" {
                self.openFilePicker()
                return nil
            }

            // Command + U (Open Network Stream - Pro only)
            if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "u" {
                self.openNetworkStream()
                return nil
            }

            // Command + N (New Window)
            if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "n" {
                self.requestNewWindow()
                return nil
            }

            // Command + W (Close Playback / Close Window)
            if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "w" {
                self.closePlaybackOrReturnToEmpty()
                return nil
            }

            // Control + Command + F (Native Fullscreen Menu Shortcut): block inside Music Mode
            if flags.contains(.command) && flags.contains(.control) && event.charactersIgnoringModifiers?.lowercased() == "f" {
                let targetWindow = event.window ?? NSApp?.keyWindow
                if targetWindow !== self.settingsWindow,
                   let session = (targetWindow != nil ? self.sessions.first(where: { $0.window === targetWindow }) : nil) ?? self.activeSession(preferKey: true),
                   session.player?.isAudioOnly == true {
                    return nil
                }
            }

            // Command + S (Take Screenshot)
            if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "s" {
                let targetWindow = event.window ?? NSApp?.keyWindow
                if let targetWindow = targetWindow, targetWindow === self.settingsWindow {
                    return event
                }
                if let session = (targetWindow != nil ? self.sessions.first(where: { $0.window === targetWindow }) : nil) ?? self.activeSession(preferKey: true) {
                    session.player?.takeScreenshot()
                    return nil
                }
            }

            // Spacebar (Play / Pause)
            if flags.isEmpty && event.keyCode == 49 {
                let targetWindow = event.window ?? NSApp?.keyWindow
                if let targetWindow = targetWindow, targetWindow === self.settingsWindow {
                    return event
                }
                if let session = (targetWindow != nil ? self.sessions.first(where: { $0.window === targetWindow }) : nil) ?? self.activeSession(preferKey: true) {
                    session.player?.togglePlayPause()
                    return nil
                }
            }

            // Right Arrow Long-Press Repeat for 2.0x Fast Forward (disabled on live streams)
            if flags.isEmpty && event.keyCode == 124 {
                let targetWindow = event.window ?? NSApp?.keyWindow
                if let targetWindow = targetWindow, targetWindow === self.settingsWindow {
                    return event
                }
                let session = (targetWindow != nil ? self.sessions.first(where: { $0.window === targetWindow }) : nil) ?? self.activeSession(preferKey: true)
                if session?.player?.isLiveStream == true {
                    return nil
                }
                if event.isARepeat {
                    session?.player?.startFastForward2x()
                    return nil
                } else {
                    self.rightArrowDownTime = ProcessInfo.processInfo.systemUptime
                    return nil
                }
            }

            let targetWindow = event.window ?? NSApp?.keyWindow
            if let targetWindow = targetWindow, targetWindow === self.settingsWindow {
                return event
            }
            if let session = (targetWindow != nil ? self.sessions.first(where: { $0.window === targetWindow }) : nil) ?? self.activeSession(preferKey: true) {
                if let handler = session.onKeyDownHandler {
                    return handler(event)
                }
            }
            return event
        }

        if keyUpEventMonitor == nil {
            keyUpEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] event in
                guard let self = self else { return event }
                if let settings = self.settingsWindow, (event.window === settings || (settings.isKeyWindow && event.window == nil)) {
                    return event
                }
                if event.keyCode == 124 {
                    let targetWindow = event.window ?? NSApp?.keyWindow
                    let session = (targetWindow != nil ? self.sessions.first(where: { $0.window === targetWindow }) : nil) ?? self.activeSession(preferKey: true)
                    if let player = session?.player {
                        if player.isLiveStream {
                            self.rightArrowDownTime = 0.0
                            return nil
                        }
                        if player.isFastForwarding2x {
                            player.stopFastForward2x()
                            self.rightArrowDownTime = 0.0
                            return nil
                        } else if self.rightArrowDownTime > 0.0 {
                            self.rightArrowDownTime = 0.0
                            let stepSec = AppSettings.shared.shortSeekStep
                            player.step(seconds: stepSec)
                            return nil
                        }
                    }
                    self.rightArrowDownTime = 0.0
                }
                return event
            }
        }
    }

    // MARK: - Session Registration
    public func registerSession(_ session: PlayerWindowSession) {
        if !sessions.contains(where: { $0.id == session.id }) {
            sessions.append(session)
            session.window?.level = isAlwaysOnTop ? .floating : .normal
            syncCommandState()
        }
    }

    public func unregisterSession(id: UUID) {
        sessions.removeAll(where: { $0.id == id })
        syncCommandState()
        if sessions.isEmpty {
            closeSettings()
            pendingQueue.removeAll()
            preparedWindowRequests.removeAll()
        }
    }

    public func session(for id: UUID) -> PlayerWindowSession? {
        sessions.first(where: { $0.id == id })
    }

    // MARK: - Window Lookup
    public var activePlayer: (any PlayerControllable)? {
        activeSession(preferKey: true)?.player
    }

    public func activeSession(preferKey: Bool = true) -> PlayerWindowSession? {
        if preferKey {
            if let keyWindow = NSApp?.keyWindow,
               let session = sessions.first(where: { $0.window === keyWindow }) {
                return session
            }
            if let key = sessions.first(where: { $0.isKey }) {
                return key
            }
        }
        return sessions.first
    }

    public var isAlwaysOnTop: Bool {
        get { AppSettings.shared.keepWindowOnTop }
        set {
            AppSettings.shared.keepWindowOnTop = newValue
            applyAlwaysOnTop(newValue)
        }
    }

    public func toggleAlwaysOnTop() {
        if activeSession(preferKey: true)?.player?.isFullscreen == true {
            return
        }
        isAlwaysOnTop = !isAlwaysOnTop
    }

    public func toggleMaximize(window: NSWindow? = nil) {
        let win = window ?? activeSession(preferKey: true)?.window ?? NSApp?.keyWindow
        guard let win = win else { return }
        if let delegate = win.delegate as? PlayerWindowDelegate {
            delegate.toggleMaximize(window: win)
        } else {
            win.zoom(nil)
        }
    }

    public func closePlaybackOrReturnToEmpty() {
        // 1. If an attached modal sheet is currently open on the active window, dismiss the sheet first
        let targetWindow = activeSession(preferKey: true)?.window ?? NSApp?.keyWindow
        if let targetWindow = targetWindow, targetWindow.attachedSheet != nil {
            NSApp?.sendAction(#selector(NSResponder.cancelOperation(_:)), to: nil, from: nil)
            return
        }

        guard let session = activeSession(preferKey: true) ?? sessions.first else {
            if SilkMediaLibraryEngine.shared.activeDetailPath != nil {
                SilkMediaLibraryEngine.shared.activeDetailPath = nil
                return
            }
            NSApp?.keyWindow?.performClose(nil)
            return
        }
        if session.isLoaded {
            session.closePlaybackOrReturnToEmpty()
        } else if !session.isSecondaryWindow && SilkMediaLibraryEngine.shared.activeDetailPath != nil {
            // 2. If viewing Media Detail View in Library while idle, exit detail view back to poster wall
            SilkMediaLibraryEngine.shared.activeDetailPath = nil
        } else {
            closeActiveWindow()
        }
    }

    public func closeActiveWindow() {
        if let window = activeSession(preferKey: true)?.window ?? NSApp?.keyWindow {
            window.performClose(nil)
        }
    }

    public func stopAndReturnToLibrary() {
        closePlaybackOrReturnToEmpty()
    }

    public var openShortcutsCheatsheetAction: (@MainActor () -> Void)?

    public func openShortcutsCheatsheet() {
        openShortcutsCheatsheetAction?()
    }

    public func openFilePicker() {
        if let handler = activeSession(preferKey: true)?.openFilePickerHandler {
            handler()
        } else {
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = true
            panel.message = L10n.chooseVideoDialog
            panel.prompt = L10n.open
            if panel.runModal() == .OK {
                let paths = panel.urls.map(\.path)
                openExternalFiles(paths)
            }
        }
    }

    public func openNetworkStream() {
        guard SilkProLicenseEngine.shared.isProActive else {
            if !Self.isRunningTests {
                let alert = NSAlert()
                alert.messageText = L10n.localized("silk.app.ui.silkplayer_pro_feature", defaultValue: "SilkPlayer Pro Feature")
                alert.informativeText = L10n.localized("silk.app.ui.direct_network_stream_playback_http_h_9181d7", defaultValue: "Direct network stream playback (HTTP, HLS, RTSP, RTMP, UDP/RTP) is available in SilkPlayer Pro.")
                alert.alertStyle = .informational
                alert.addButton(withTitle: L10n.localized("silk.app.ui.unlock_pro", defaultValue: "Unlock Pro..."))
                alert.addButton(withTitle: L10n.localized("silk.app.ui.cancel", defaultValue: "Cancel"))
                if alert.runModal() == .alertFirstButtonReturn {
                    openSettings(initialTab: 3)
                }
            }
            return
        }
        if let handler = activeSession(preferKey: true)?.openNetworkStreamHandler {
            handler()
        } else {
            openNewWindow()
        }
    }


    public weak var settingsWindow: NSWindow?

    public func closeSettings() {
        if let observer = settingsWindowObserver {
            NotificationCenter.default.removeObserver(observer)
            settingsWindowObserver = nil
        }
        guard let window = settingsWindow else { return }
        window.contentView = nil
        window.close()
        self.settingsWindow = nil
    }

    public func openSettings(initialTab: Int? = nil) {
        // Strictly NEVER pause active playback when opening preferences:
        // Allows the user to preview subtitle size, HDR tone mapping, and audio levels in real time.
        if let initialTab {
            AppSettings.shared.requestedSettingsTab = initialTab
        }

        if let existing = settingsWindow {
            if existing.isKeyWindow && initialTab == nil {
                closeSettings()
                return
            }
            existing.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]
            existing.level = .floating
            if !Self.isRunningTests {
                existing.makeKeyAndOrderFront(nil)
                NSApp?.activate(ignoringOtherApps: true)
            }
            return
        }

        let contentRect = NSRect(x: 0, y: 0, width: Self.settingsWindowWidth, height: 460)
        let window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.identifier = NSUserInterfaceItemIdentifier("silk.settings")
        window.title = L10n.localized("silk.app.ui.settings", defaultValue: "Settings")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        // Fullscreen auxiliary space support strictly prevents macOS Space jump
        window.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]
        window.level = .floating
        window.minSize = NSSize(width: Self.settingsWindowWidth, height: 340)
        window.maxSize = NSSize(width: Self.settingsWindowWidth, height: 760)

        if let oldObserver = settingsWindowObserver {
            NotificationCenter.default.removeObserver(oldObserver)
            settingsWindowObserver = nil
        }
        settingsWindowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let observer = self.settingsWindowObserver {
                    NotificationCenter.default.removeObserver(observer)
                    self.settingsWindowObserver = nil
                }
                window?.contentView = nil
                self.settingsWindow = nil
            }
        }

        window.appearance = AppSettings.shared.effectiveNSAppearance

        let hostingView = NSHostingView(rootView: SilkSettingsView())
        hostingView.autoresizingMask = [.width, .height]
        window.contentView = hostingView

        self.settingsWindow = window
        if !Self.isRunningTests {
            window.makeKeyAndOrderFront(nil)
            NSApp?.activate(ignoringOtherApps: true)
        }
    }

    private static let settingsWindowWidth: CGFloat = 580

    /// Resizes the Settings window vertically to fit active tab content while pinning the top edge stationary.
    public func updateSettingsWindowHeight(_ contentHeight: CGFloat, animated: Bool) {
        guard let window = settingsWindow, contentHeight > 100 else { return }
        let titlebarInset = max(0, window.frame.height - window.contentLayoutRect.height)
        let targetHeight = ceil(max(340, min(760, contentHeight + titlebarInset)))
        let currentFrame = window.frame
        guard abs(currentFrame.height - targetHeight) > 0.5 else { return }

        var newFrame = currentFrame
        newFrame.origin.y = currentFrame.maxY - targetHeight
        newFrame.size.width = Self.settingsWindowWidth
        newFrame.size.height = targetHeight

        if animated && !Self.isRunningTests && window.isVisible {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                window.animator().setFrame(newFrame, display: true)
            }
        } else {
            window.setFrame(newFrame, display: true, animate: false)
        }
    }

    /// Expands user-selected or dropped paths into media file lists.
    /// When given a single video file with an identifiable series/episode signature,
    /// scans only its immediate parent directory for matching episodes of the same series (>= 2 episodes),
    /// preserving the originally selected file as `preferredPlayPath`.
    nonisolated public static func expandImportPaths(_ paths: [String]) -> MediaImportExpansion {
        if paths.count == 1, let singlePath = paths.first {
            let fileURL = URL(fileURLWithPath: singlePath)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: singlePath, isDirectory: &isDir),
               !isDir.boolValue,
               MediaFileClassifier.classify(url: fileURL) == .video {
                if let matched = expandSingleSeriesVideo(fileURL: fileURL, originalPath: singlePath) {
                    return MediaImportExpansion(
                        paths: matched,
                        preferredPlayPath: singlePath,
                        didExpandSeries: true
                    )
                }
                return MediaImportExpansion(
                    paths: [singlePath],
                    preferredPlayPath: singlePath,
                    didExpandSeries: false
                )
            }
        }

        let expanded = expandFilesAndDirectories(paths)
        return MediaImportExpansion(
            paths: expanded,
            preferredPlayPath: expanded.first,
            didExpandSeries: false
        )
    }

    nonisolated private static func expandSingleSeriesVideo(fileURL: URL, originalPath: String) -> [String]? {
        guard let targetSig = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: fileURL.lastPathComponent) else {
            return nil
        }

        let parentURL = fileURL.deletingLastPathComponent()
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: parentURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        let targetStdPath = fileURL.resolvingSymlinksInPath().standardizedFileURL.path
        var seenStdPaths: Set<String> = []
        var matchedPaths: [String] = []

        for entryURL in entries {
            let resourceValues = try? entryURL.resourceValues(forKeys: [.isDirectoryKey])
            if resourceValues?.isDirectory == true {
                continue
            }
            guard MediaFileClassifier.classify(url: entryURL) == .video else {
                continue
            }
            guard let candidateSig = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: entryURL.lastPathComponent) else {
                continue
            }
            guard candidateSig.seriesKey == targetSig.seriesKey else {
                continue
            }
            if targetSig.seriesKey.isEmpty && !candidateSig.isExplicitMarker {
                continue
            }

            let stdPath = entryURL.resolvingSymlinksInPath().standardizedFileURL.path
            guard seenStdPaths.insert(stdPath).inserted else {
                continue
            }
            let siblingPath = parentURL.appendingPathComponent(entryURL.lastPathComponent).path
            matchedPaths.append(stdPath == targetStdPath ? originalPath : siblingPath)
        }

        if seenStdPaths.insert(targetStdPath).inserted {
            matchedPaths.append(originalPath)
        }

        guard matchedPaths.count >= 2 else {
            return nil
        }

        matchedPaths.sort { path1, path2 in
            MediaFilenameSanitizer.compareNaturalOrder(path1: path1, path2: path2)
        }
        return matchedPaths
    }

    /// Recursively expands folders and external disk volumes into contained video/audio paths,
    /// sorting all discovered media globally in intelligent natural semantic order.
    nonisolated public static func expandFilesAndDirectories(_ paths: [String]) -> [String] {
        var results: [String] = []
        for path in paths {
            let url = URL(fileURLWithPath: path)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                let videos = MediaFileClassifier.findVideos(in: url)
                results.append(contentsOf: videos.map(\.path))
            } else {
                results.append(path)
            }
        }
        results.sort { path1, path2 in
            MediaFilenameSanitizer.compareNaturalOrder(path1: path1, path2: path2)
        }
        return results
    }

    // MARK: - Pending Files Queue
    public func enqueuePendingFiles(_ files: [String]) {
        pendingQueue.append(contentsOf: files)
    }

    public func dequeuePendingFiles() -> [String] {
        let files = pendingQueue
        pendingQueue.removeAll()
        return files
    }

    public var hasPendingFiles: Bool {
        !pendingQueue.isEmpty
    }

    // MARK: - Session-ID Pre-allocated Window Launch (ISSUE-028 / ISSUE-029)

    private func pruneStalePreparedLaunches() {
        let now = ProcessInfo.processInfo.systemUptime
        preparedWindowRequests = preparedWindowRequests.filter { (now - $0.value.createdUptime) < 3.0 }
    }

    public func peekPreparedWindowLaunch(for sessionId: UUID) -> PreparedWindowLaunch? {
        preparedWindowRequests[sessionId]
    }

    public func consumePreparedWindowLaunch(for sessionId: UUID) -> PreparedWindowLaunch? {
        preparedWindowRequests.removeValue(forKey: sessionId)
    }

    private func spawnPreparedWindow(
        isSecondary: Bool,
        initialFiles: [String],
        preferredPlayPath: String? = nil,
        didExpandSeries: Bool = false,
        rawFiles: [String]? = nil
    ) {
        pruneStalePreparedLaunches()
        if let sessionAction = openSessionWindowAction {
            let newSessionId = UUID()
            preparedWindowRequests[newSessionId] = PreparedWindowLaunch(
                sessionId: newSessionId,
                isSecondaryWindow: isSecondary,
                initialFiles: initialFiles,
                preferredPlayPath: preferredPlayPath,
                didExpandSeries: didExpandSeries,
                createdUptime: ProcessInfo.processInfo.systemUptime
            )
            sessionAction(newSessionId)
        } else {
            let fallbackFiles = rawFiles ?? initialFiles
            if !fallbackFiles.isEmpty {
                enqueuePendingFiles(fallbackFiles)
            }
            openWindowAction?()
        }
    }

    // MARK: - Open External Files Scheduling
    public func handleSystemOpenFiles(_ files: [String]) {
        guard !files.isEmpty else { return }
        if !Self.isRunningTests {
            let now = ProcessInfo.processInfo.systemUptime
            if files == lastSystemOpenPaths && (now - lastSystemOpenTime) < 1.5 {
                return
            }
            lastSystemOpenPaths = files
            lastSystemOpenTime = now
        }

        if sessions.isEmpty && openWindowAction == nil {
            for f in files where !AppDelegate.pendingFiles.contains(f) {
                AppDelegate.pendingFiles.append(f)
            }
            return
        }
        openExternalFiles(files)
    }

    public func openExternalFiles(_ files: [String]) {
        if SilkStatusBarManager.shared.isBackgroundPlaybackActive {
            SilkStatusBarManager.shared.exitBackgroundMode()
        }

        let expansion = Self.expandImportPaths(files)
        let expanded = expansion.paths
        guard !expanded.isEmpty else { return }
        let playTarget = expansion.preferredPlayPath ?? expanded[0]

        // If the primary session is already playing this exact file, focus window and return without opening duplicate window
        if let primarySession = sessions.first,
           let currentPath = (primarySession.player as? PlayerCore)?.currentFilePath,
           currentPath == playTarget {
            if !Self.isRunningTests {
                if primarySession.window?.isMiniaturized == true {
                    primarySession.window?.deminiaturize(nil)
                }
                primarySession.window?.makeKeyAndOrderFront(nil)
                NSApp?.activate(ignoringOtherApps: true)
            }
            return
        }

        func deliver(to session: PlayerWindowSession) {
            if session.openPathsHandler != nil {
                session.openPaths(expanded, preferredPlayPath: expansion.preferredPlayPath, didExpandSeries: expansion.didExpandSeries)
            } else {
                session.openPath(playTarget)
                let remaining = expanded.filter { $0 != playTarget }
                if !remaining.isEmpty {
                    session.appendPlaylistPaths(remaining)
                }
            }
            if !Self.isRunningTests {
                if session.window?.isMiniaturized == true {
                    session.window?.deminiaturize(nil)
                }
                session.window?.makeKeyAndOrderFront(nil)
                NSApp?.activate(ignoringOtherApps: true)
            }
        }

        guard let primarySession = sessions.first else {
            spawnPreparedWindow(
                isSecondary: false,
                initialFiles: expanded,
                preferredPlayPath: expansion.preferredPlayPath,
                didExpandSeries: expansion.didExpandSeries,
                rawFiles: files
            )
            return
        }

        // 1. If primary window (e.g. Media Library / Detail / Empty Idle) is NOT playing,
        // always reuse primary window directly even when Dual-Window mode is enabled.
        if !primarySession.isLoaded {
            deliver(to: primarySession)
            return
        }

        // 2. Single-window mode: reuse active/primary window (interrupting playback cleanly).
        if AppSettings.shared.singleWindowMode {
            let target = activeSession(preferKey: true) ?? primarySession
            deliver(to: target)
            return
        }

        // 3. Dual-window mode while primary window IS playing (capped at maxConcurrentWindows = 2, never auto-pauses primary):
        if sessions.count >= Self.maxConcurrentWindows, let secondarySession = sessions.dropFirst().first {
            deliver(to: secondarySession)
        } else {
            pruneStalePreparedLaunches()
            if sessions.count + preparedWindowRequests.count >= Self.maxConcurrentWindows {
                return
            }
            spawnPreparedWindow(
                isSecondary: true,
                initialFiles: expanded,
                preferredPlayPath: expansion.preferredPlayPath,
                didExpandSeries: expansion.didExpandSeries,
                rawFiles: files
            )
        }
    }

    // MARK: - Window Spawning & Request
    public func requestNewWindow() {
        if SilkStatusBarManager.shared.isBackgroundPlaybackActive {
            SilkStatusBarManager.shared.exitBackgroundMode()
        }

        if AppSettings.shared.singleWindowMode {
            if let session = activeSession(preferKey: true) ?? sessions.first(where: { $0.window != nil }) {
                if !Self.isRunningTests {
                    session.window?.makeKeyAndOrderFront(nil)
                    NSApp?.activate(ignoringOtherApps: true)
                }
            } else {
                openNewWindow()
            }
        } else {
            openNewWindow()
        }
    }

    public func applyAlwaysOnTop(_ onTop: Bool) {
        let targetLevel: NSWindow.Level = onTop ? .floating : .normal
        var updatedWindows = Set<ObjectIdentifier>()

        func configureWindow(_ win: NSWindow) {
            let winId = ObjectIdentifier(win)
            guard !updatedWindows.contains(winId) else { return }
            updatedWindows.insert(winId)
            guard win !== self.settingsWindow else { return }

            win.level = targetLevel

            if !onTop && !win.styleMask.contains(.fullScreen) {
                let matchingSession = self.sessions.first(where: { $0.window === win || ($0.player as? PlayerCore)?.hostWindow === win })
                if matchingSession?.player?.isAudioOnly == true {
                    (matchingSession?.player as? PlayerCore)?.applyAudioWindowGeometry(animated: false)
                    return
                }

                // 1. 恢复普通层级后，强制刷新 AppKit 与 WindowServer 的全屏/分屏能力标记，
                // 清除在 .floating 置顶期间手动拉伸窗口留下的脏约束状态 (_CGXPackagesSetWindowConstraints)
                win.collectionBehavior.remove([.fullScreenAuxiliary, .fullScreenNone])
                win.collectionBehavior.insert([.fullScreenPrimary, .fullScreenAllowsTiling])
                win.styleMask.insert([.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView])

                // 2. 触发 AppKit 立即向 WindowServer 重新提交合法的窗口尺寸约束
                let currentMin = win.minSize
                win.contentAspectRatio = .zero
                win.aspectRatio = .zero
                win.resizeIncrements = NSSize(width: 1, height: 1)
                win.contentResizeIncrements = NSSize(width: 1, height: 1)
                let safeMin = NSSize(width: max(320, currentMin.width), height: max(240, currentMin.height))
                win.minSize = safeMin
                win.contentMinSize = safeMin

                if !Self.isRunningTests {
                    let refreshSel = NSSelectorFromString("_doUpdateTilingConstraintsImmediately")
                    if win.responds(to: refreshSel) {
                        _ = win.perform(refreshSel)
                    }
                }

                win.standardWindowButton(.zoomButton)?.isEnabled = true
                (win.delegate as? PlayerWindowDelegate)?.capturePreFullScreenFrameIfNeeded(window: win)
            }
        }

        for s in sessions {
            guard let win = s.window ?? (s.player as? PlayerCore)?.hostWindow else { continue }
            configureWindow(win)
        }
        if !Self.isRunningTests, let keyWindow = NSApp?.keyWindow {
            configureWindow(keyWindow)
        }
    }

    public func applyAutoEnhanceQuality(_ enhance: Bool) {
        // Standalone deband placeholder removed; MetalFX shader pass is managed inside SilkCoreKit.
        _ = enhance
    }

    public func applyHDRToneMapping(_ enabled: Bool) {
        for s in sessions {
            s.player?.setHDREnabled(enabled)
        }
    }

    public func applyAmbientLetterboxFill(_ enabled: Bool) {
        for s in sessions {
            s.player?.setAmbientLetterboxEnabled(enabled)
        }
    }

    /// Immediately revokes Pro capabilities across every active window when a Pro trial or license ends.
    public func handleProAccessRevoked() {
        SilkTrialOnboardingState.shared.stopSidebarGuideWithoutPersisting()
        SilkProIconManager.syncApplicationIcon(isProActive: false)
        AppSettings.shared.applyAppearance()
        let fallbackAppearance = AppSettings.shared.effectiveNSAppearance

        for s in sessions {
            if let player = s.player as? PlayerCore {
                player.revokeProPlaybackFeaturesOnExpiry()
            } else {
                s.player?.setAmbientLetterboxEnabled(false)
                s.player?.setHDREnabled(false)
            }
            if let win = s.window, (s.player?.isPlaying != true || s.player?.isAudioOnly == true) {
                win.appearance = fallbackAppearance
            }
            if !s.isSecondaryWindow,
               s.player?.isLoaded != true,
               let pl = s.playlist {
                pl.isPersistenceEnabled = true
                if pl.isEmpty {
                    pl.restoreFromStorage()
                }
            }
        }
        syncCommandState()
    }

    public func applyHardwareDynamicVision(_ enabled: Bool) {
        for s in sessions {
            s.player?.setHardwareDynamicVisionEnabled(enabled)
        }
    }

    public func applySubtitleScale(_ scale: Double) {
        for s in sessions {
            s.player?.setSubtitleScale(scale)
        }
    }

    public func applySpatialAudio(_ enabled: Bool) {
        for s in sessions {
            s.player?.setSpatialAudioEnabled(enabled)
        }
    }

    public func applyBitstreamPassthrough(_ enabled: Bool) {
        for s in sessions {
            s.player?.setBitstreamPassthroughEnabled(enabled)
        }
    }

    private func isLiveSession(_ session: PlayerWindowSession) -> Bool {
        guard let win = session.window else {
            // Headless unit tests register sessions without an attached NSWindow;
            // newly created SwiftUI windows also briefly await WindowAccessor on main async.
            return true
        }
        return win.isVisible || win.isMiniaturized || win.styleMask.contains(.fullScreen)
    }

    public func openNewWindow() {
        pruneStalePreparedLaunches()
        let liveSessions = sessions.filter { isLiveSession($0) }
        if AppSettings.shared.singleWindowMode {
            if let existing = activeSession(preferKey: true) ?? liveSessions.first {
                if !Self.isRunningTests {
                    if existing.window?.isMiniaturized == true {
                        existing.window?.deminiaturize(nil)
                    }
                    existing.window?.makeKeyAndOrderFront(nil)
                    NSApp?.activate(ignoringOtherApps: true)
                }
                return
            }
            if !preparedWindowRequests.isEmpty {
                return
            }
            spawnPreparedWindow(isSecondary: false, initialFiles: [])
            return
        }

        if liveSessions.count + preparedWindowRequests.count >= Self.maxConcurrentWindows {
            if let target = liveSessions.dropFirst().first ?? liveSessions.first {
                if !Self.isRunningTests {
                    if target.window?.isMiniaturized == true {
                        target.window?.deminiaturize(nil)
                    }
                    target.window?.makeKeyAndOrderFront(nil)
                    NSApp?.activate(ignoringOtherApps: true)
                }
            }
            return
        }

        let hasLivePrimary = liveSessions.contains(where: { !$0.isSecondaryWindow })
            || preparedWindowRequests.values.contains(where: { !$0.isSecondaryWindow })
        spawnPreparedWindow(isSecondary: hasLivePrimary, initialFiles: [])
    }

    // MARK: - Test Maintenance Helper
    public func resetForTesting() {
        sessions.removeAll()
        pendingQueue.removeAll()
        preparedWindowRequests.removeAll()
        lastSystemOpenPaths.removeAll()
        lastSystemOpenTime = 0.0
        openWindowAction = nil
        openSessionWindowAction = nil
        openShortcutsCheatsheetAction = nil
    }
}

/// Helper NSViewRepresentable to acquire the hosting NSWindow for SwiftUI views once.
public struct WindowAccessor: NSViewRepresentable {
    public let onWindow: (NSWindow) -> Void

    public init(onWindow: @escaping (NSWindow) -> Void) {
        self.onWindow = onWindow
    }

    public func makeNSView(context: Context) -> NSView {
        return WindowObserverView(onWindow: onWindow)
    }

    public func updateNSView(_ nsView: NSView, context: Context) {
        // Strictly empty! Never re-acquire window on SwiftUI view update cycles!
    }
}

private final class WindowObserverView: NSView {
    private let onWindow: (NSWindow) -> Void
    private weak var lastKnownWindow: NSWindow?

    init(onWindow: @escaping (NSWindow) -> Void) {
        self.onWindow = onWindow
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // 纯生命周期感知视图，100% 严禁拦截任何鼠标事件，确保窗口边框原生缩放手柄正常工作
        return nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window = self.window, window !== lastKnownWindow {
            lastKnownWindow = window
            DispatchQueue.main.async { [weak self, weak window] in
                guard let window = window, self?.lastKnownWindow === window else { return }
                self?.onWindow(window)
            }
        }
    }
}

/// Dedicated Window Delegate enforcing macOS media player standards:
/// 1. Mathematical aspect ratio preservation during live edge and corner window resizing
/// 2. Strict minimum dimensions (640x360) and maximum screen visible frame clamp
/// 3. Seamless fullscreen lifecycle notification routing
@MainActor
public enum WindowInteractiveMode: Equatable {
    case normal
    case maximized
}

private enum PreFullScreenState: Equatable {
    case normal(frame: NSRect)
    case maximized(preZoomFrame: NSRect)
}

@MainActor
public final class PlayerWindowDelegate: NSObject, NSWindowDelegate {
    public weak var session: PlayerWindowSession?
    public weak var player: (any PlayerControllable)?
    public var isMediaLibraryActiveProvider: (@MainActor () -> Bool)?
    public private(set) var currentInteractiveMode: WindowInteractiveMode = .normal
    public private(set) var isMaximizingOrRestoring: Bool = false
    private var isAdjustingWindowFrame: Bool = false
    public private(set) var isFullscreenTransitioning: Bool = false
    private var savedPreZoomFrame: NSRect? = nil
    private var savedPreZoomMusicCollapsed: Bool = false
    private var musicLiveResizeStartedCollapsed: Bool = false
    private var musicLiveResizeDidToggleCollapse: Bool = false
    private var preFullScreenState: PreFullScreenState? = nil
    private var lastToggleMaximizeTime: TimeInterval = 0
    public private(set) var resizeHUDView: WindowResizeHUDView?
    private var transitionWatchdog: DispatchWorkItem?

    public func beginFullscreenTransition(_ reason: String, window: NSWindow?) {
        isFullscreenTransitioning = true
        player?.isFullscreenTransitioning = true
        transitionWatchdog?.cancel()
        let w = DispatchWorkItem { [weak self] in
            self?.endFullscreenTransition("watchdog-timeout-3s", window: nil)
        }
        transitionWatchdog = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: w)
        FullscreenDiag.log("begin \(reason)", window: window, player: player)
    }

    public func endFullscreenTransition(_ reason: String, window: NSWindow?) {
        transitionWatchdog?.cancel()
        transitionWatchdog = nil
        guard isFullscreenTransitioning else { return }
        isFullscreenTransitioning = false
        player?.isFullscreenTransitioning = false
        FullscreenDiag.log("end \(reason)", window: window, player: player)
        DispatchQueue.main.async { [weak self] in
            guard let p = self?.player else { return }
            if let core = p as? PlayerCore {
                core.renderContainer?.applyRenderViewLayout()
            }
            p.renderCurrentFrameImmediately()
        }
    }

    /// Clears maximized tracking state before programmatic window resizing (e.g., scale presets or adaptive reset).
    public func resetInteractiveModeToNormal() {
        currentInteractiveMode = .normal
        savedPreZoomFrame = nil
    }

    @MainActor
    public func ensureHUDAttached(to window: NSWindow) -> WindowResizeHUDView? {
        if let existing = resizeHUDView, existing.window == window {
            return existing
        }
        guard let contentView = window.contentView else { return nil }

        if let existing = contentView.subviews.compactMap({ $0 as? WindowResizeHUDView }).first {
            self.resizeHUDView = existing
            return existing
        }

        let hud = WindowResizeHUDView()
        hud.translatesAutoresizingMaskIntoConstraints = false
        hud.alphaValue = 0.0
        hud.isHidden = true
        contentView.addSubview(hud, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            hud.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            hud.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12)
        ])
        self.resizeHUDView = hud
        return hud
    }

    public static func shouldShowResizeDimensionHUD(isAudioOnly: Bool, isMediaLibrary: Bool = false) -> Bool {
        !isAudioOnly && !isMediaLibrary
    }

    @MainActor
    private var isMediaLibraryMode: Bool {
        if let provider = isMediaLibraryActiveProvider {
            return provider()
        }
        let isSecondary = session?.isSecondaryWindow ?? false
        let isPlaying = player?.isPlaying ?? false
        return !isSecondary && !isPlaying && SilkProLicenseEngine.shared.isProActive && AppSettings.shared.proLibraryHomeEnabled && (!SilkMediaLibraryEngine.shared.sources.isEmpty || !SilkMediaLibraryEngine.shared.liveSources.isEmpty)
    }

    @MainActor
    private func updateResizeHUD(window: NSWindow, resolvedSize: NSSize) {
        guard Self.shouldShowResizeDimensionHUD(isAudioOnly: self.player?.isAudioOnly ?? false, isMediaLibrary: isMediaLibraryMode),
              !window.styleMask.contains(.fullScreen),
              !isFullscreenTransitioning else {
            resizeHUDView?.hideImmediately()
            return
        }
        let hud = ensureHUDAttached(to: window)
        hud?.update(
            size: resolvedSize,
            videoWidth: self.player?.displayVideoWidth ?? (self.player?.videoWidth ?? 0),
            videoHeight: self.player?.displayVideoHeight ?? (self.player?.videoHeight ?? 0),
            isAudioOnly: false
        )
    }

    public init(session: PlayerWindowSession? = nil, player: (any PlayerControllable)? = nil) {
        self.session = session
        self.player = player
        super.init()
    }

    @MainActor
    private func defaultNormalFrame(for screenFrame: NSRect) -> NSRect {
        if let player = self.player, player.videoWidth > 0, player.videoHeight > 0 {
            let aspect = player.effectiveAspectRatio
            let stdW: CGFloat
            let stdH: CGFloat
            if player.isEffectiveVertical {
                stdH = round(screenFrame.height * 0.60)
                stdW = round(stdH * aspect)
            } else {
                stdW = round(screenFrame.width * 0.55)
                stdH = round(stdW / max(0.001, aspect))
            }
            let cx = round(screenFrame.midX - stdW / 2)
            let cy = round(screenFrame.midY - stdH / 2)
            return NSRect(x: cx, y: cy, width: stdW, height: stdH)
        } else {
            return NSRect(
                x: round(screenFrame.midX - 480),
                y: round(screenFrame.midY - 270),
                width: 960,
                height: 540
            )
        }
    }

    @MainActor
    public func capturePreFullScreenFrameIfNeeded(window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen), !isFullscreenTransitioning else { return }
        let f = window.frame
        guard !f.origin.x.isNaN, !f.origin.y.isNaN, !f.width.isNaN, !f.height.isNaN,
              f.width >= 320, f.height >= 240 else { return }
        if let screen = window.screen ?? NSScreen.main {
            let sf = screen.visibleFrame
            if f.height > sf.height + 2.0 || f.width > screen.frame.width + 2.0 {
                return
            }
            if abs(f.width - screen.frame.width) <= 2.0 && abs(f.height - screen.frame.height) <= 2.0 {
                return
            }
            let isMax = (currentInteractiveMode == .maximized) ||
                (abs(f.width - sf.width) <= 16.0 && abs(f.height - sf.height) <= 16.0)
            if isMax {
                let preZoom = savedPreZoomFrame ?? defaultNormalFrame(for: sf)
                savedPreZoomFrame = preZoom
                preFullScreenState = .maximized(preZoomFrame: preZoom)
                return
            }
        }
        preFullScreenState = .normal(frame: f)
    }

    /// Checks whether the target frameSize matches macOS native window tiling / split-screen geometry
    /// (e.g. left/right half screen in macOS 15 Sequoia, quarter screen, top/bottom half)
    private func isTilingOrSnapSize(_ size: NSSize, screen: NSScreen?, screenFrame: NSRect) -> Bool {
        // 1. 严禁将物理全屏尺寸（screen.frame.size）误判为分屏！
        if let fullScreenSize = screen?.frame.size {
            if abs(size.width - fullScreenSize.width) <= 8.0 && abs(size.height - fullScreenSize.height) <= 8.0 {
                return false
            }
        }
        // 2. 严禁将整个可用工作区尺寸（最大化）误判为半屏/四分之一分屏！
        let tolerance: CGFloat = 40.0
        if abs(size.width - screenFrame.width) <= tolerance && abs(size.height - screenFrame.height) <= tolerance {
            return false
        }
        // 3. 任何高度超过可用工作区高度的尺寸（例如全屏过渡帧）绝不是分屏！
        if size.height > screenFrame.height + 2.0 || size.width > screenFrame.width + 2.0 {
            return false
        }

        // A. 左右分屏（高度等于可用区高度，宽度在 30% ~ 70% 之间）
        if abs(size.height - screenFrame.height) <= tolerance &&
           size.width >= screenFrame.width * 0.30 &&
           size.width <= screenFrame.width * 0.70 {
            return true
        }
        // B. 上下分屏（宽度等于可用区宽度，高度在 30% ~ 70% 之间）
        if abs(size.width - screenFrame.width) <= tolerance &&
           size.height >= screenFrame.height * 0.30 &&
           size.height <= screenFrame.height * 0.70 {
            return true
        }
        // C. 四分之一分屏（宽高均约为可用区的 50%）
        if abs(size.width - screenFrame.width * 0.5) <= tolerance &&
           abs(size.height - screenFrame.height * 0.5) <= tolerance {
            return true
        }
        return false
    }

    public func windowWillStartLiveResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              !window.styleMask.contains(.fullScreen),
              !isFullscreenTransitioning else { return }
        musicLiveResizeStartedCollapsed = AppSettings.shared.isMusicQueueCollapsed
        musicLiveResizeDidToggleCollapse = false
        guard Self.shouldShowResizeDimensionHUD(isAudioOnly: player?.isAudioOnly ?? false, isMediaLibrary: isMediaLibraryMode) else {
            resizeHUDView?.hideImmediately()
            return
        }
        let hud = ensureHUDAttached(to: window)
        hud?.show(
            size: window.frame.size,
            videoWidth: player?.displayVideoWidth ?? (player?.videoWidth ?? 0),
            videoHeight: player?.displayVideoHeight ?? (player?.videoHeight ?? 0),
            isAudioOnly: false
        )
    }

    public func windowWillResize(_ window: NSWindow, to frameSize: NSSize) -> NSSize {
        let idleMinW: CGFloat = 640
        let screen = window.screen ?? NSScreen.main
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let maxSize = screenFrame.size

        // Sanity guard against NaN or non-positive sizes
        if frameSize.width.isNaN || frameSize.height.isNaN || frameSize.width <= 0 || frameSize.height <= 0 {
            return window.frame.size
        }

        // True fullscreen and zoom transitions pass through unchanged.
        if window.styleMask.contains(.fullScreen) ||
           isFullscreenTransitioning ||
           player?.isFullscreen == true ||
           player?.isFullscreenTransitioning == true ||
           isMaximizingOrRestoring {
            return frameSize
        }

        // Dedicated Music Mode branch runs before screen-size tiling/fill bypasses so
        // system edge-tiling or non-live resizes cannot widen the window or stretch collapsed mode.
        if player?.isProMusicModeActive == true {
            if !window.inLiveResize {
                if AppSettings.shared.isMusicQueueCollapsed {
                    let lockedW = MusicModeGeometry.lockedWidth(forScreenWidth: screenFrame.width)
                    let collapsedH = MusicModeGeometry.collapsedHeight(
                        forWindowWidth: lockedW,
                        screenVisibleHeight: screenFrame.height
                    )
                    return NSSize(width: lockedW, height: collapsedH)
                }
                return MusicModeGeometry.clampedResizeProposal(frameSize, screenVisibleFrame: screenFrame)
            }
            let currentCollapsed = AppSettings.shared.isMusicQueueCollapsed
            let collapseThreshold: CGFloat = (musicLiveResizeDidToggleCollapse && musicLiveResizeStartedCollapsed)
                ? 280.0
                : MusicModeGeometry.collapseDragThreshold
            let expandThreshold: CGFloat = (musicLiveResizeDidToggleCollapse && !musicLiveResizeStartedCollapsed)
                ? 420.0
                : MusicModeGeometry.expandDragThreshold

            let proposal = MusicModeGeometry.magneticResizeProposal(
                frameSize,
                isCollapsed: currentCollapsed,
                collapseThreshold: collapseThreshold,
                expandThreshold: expandThreshold,
                screenVisibleFrame: screenFrame
            )
            if proposal.isCollapsed != currentCollapsed {
                musicLiveResizeDidToggleCollapse = true
                AppSettings.shared.isMusicQueueCollapsed = proposal.isCollapsed
            }
            updateResizeHUD(window: window, resolvedSize: proposal.size)
            return proposal.size
        } else if player?.isAudioOnly == true {
            // 1.7.0 Free audio baseline: decoupled live dragging without feedback oscillation or locked width
            let minAudioSize: CGFloat = 380.0
            let maxAudioDimension = min(maxSize.width, maxSize.height)

            if window.inLiveResize {
                let res = NSSize(
                    width: max(minAudioSize, min(maxSize.width, frameSize.width)),
                    height: max(minAudioSize, min(maxSize.height, frameSize.height))
                )
                updateResizeHUD(window: window, resolvedSize: res)
                return res
            } else {
                let side = max(minAudioSize, min(maxAudioDimension, frameSize.width))
                return NSSize(width: round(side), height: round(side))
            }
        }

        // Allow native workspace fill/zoom for idle and video windows.
        if frameSize == screenFrame.size {
            return frameSize
        }

        // 1. 【最大化模式：锁定窗口尺寸】
        // 最大化占据可用工作区期间严格锁定尺寸，禁止边框拖拽缩小或变形
        if currentInteractiveMode == .maximized {
            if player?.isPlaying != true {
                resetInteractiveModeToNormal()
            } else {
                return screenFrame.size
            }
        }

        // 如果非用户手动拖拽且传入的是整个物理屏幕尺寸（AppKit 全屏调用首帧），直接放行
        if !window.inLiveResize, let fullSz = screen?.frame.size,
           abs(frameSize.width - fullSz.width) <= 2.0 && abs(frameSize.height - fullSz.height) <= 2.0 {
            return frameSize
        }

        // Allow Shift-key freeform resizing without aspect ratio constraints during interactive dragging
        if window.inLiveResize && NSEvent.modifierFlags.contains(.shift) {
            let minSide: CGFloat = 360.0
            let minWidth: CGFloat = idleMinW
            let res = NSSize(
                width: max(minWidth, min(maxSize.width, frameSize.width)),
                height: max(minSide, min(maxSize.height, frameSize.height))
            )
            updateResizeHUD(window: window, resolvedSize: res)
            return res
        }

        guard let player = self.player, (player.videoWidth > 0 || player.videoHeight > 0) else {
            if !window.inLiveResize && isTilingOrSnapSize(frameSize, screen: screen, screenFrame: screenFrame) {
                return NSSize(
                    width: min(maxSize.width, frameSize.width),
                    height: min(maxSize.height, frameSize.height)
                )
            }
            let isMediaLib = SilkProLicenseEngine.shared.isProActive &&
                AppSettings.shared.proLibraryHomeEnabled &&
                (!SilkMediaLibraryEngine.shared.sources.isEmpty || !SilkMediaLibraryEngine.shared.liveSources.isEmpty)
            let targetMinW: CGFloat = isMediaLib ? 720 : idleMinW
            let targetMinH: CGFloat = isMediaLib ? 460 : 360
            let res = NSSize(
                width: max(targetMinW, min(maxSize.width, frameSize.width)),
                height: max(targetMinH, min(maxSize.height, frameSize.height))
            )
            if window.inLiveResize {
                updateResizeHUD(window: window, resolvedSize: res)
            }
            return res
        }

        let baseAspect = player.effectiveAspectRatio
        let minContentSz = PlayerGeometry.minimumContentSize(for: baseAspect, screenVisibleHeight: screenFrame.height)
        let minW = minContentSz.width
        let minH = minContentSz.height

        // 在用户实时拖拽窗口边框/四角（inLiveResize）期间：
        // 顺应用户拖拽轨迹放行提议尺寸，施加与静止窗口和几何标准一致的最小尺寸保护（横屏 640x360，竖屏宽 280pt）
        // 杜绝窗口被异常缩小为 320x240 等失真尺寸，内部 MetalPlayerContainerView 等比居中渲染
        if window.inLiveResize {
            if window.minSize.width != minW || window.minSize.height != minH {
                window.minSize = NSSize(width: minW, height: minH)
                window.contentMinSize = NSSize(width: minW, height: minH)
            }
            let clampedW = max(minW, min(maxSize.width, frameSize.width))
            let clampedH = max(minH, min(maxSize.height, frameSize.height))
            let res = NSSize(width: round(clampedW), height: round(clampedH))
            updateResizeHUD(window: window, resolvedSize: res)
            return res
        }

        // Video-Adaptive Split Screen Tiling ("播放自适应分屏"):
        // Only trigger when NOT in interactive live resize dragging
        if !window.inLiveResize && isTilingOrSnapSize(frameSize, screen: screen, screenFrame: screenFrame) {
            let tolerance: CGFloat = 40.0

            // 1. Full-height vertical split (e.g. Left half, Right half, 1/3, 2/3 column tiles)
            if abs(frameSize.height - screenFrame.height) <= tolerance {
                let targetW = min(maxSize.width, frameSize.width)
                let adaptiveH = round(targetW / max(0.001, baseAspect))
                if adaptiveH <= screenFrame.height {
                    return NSSize(width: round(targetW), height: round(adaptiveH))
                } else {
                    let targetH = screenFrame.height
                    let targetW = min(frameSize.width, round(targetH * baseAspect))
                    return NSSize(width: round(targetW), height: round(targetH))
                }
            }

            // 2. Full-width horizontal split (e.g. Top half, Bottom half)
            if abs(frameSize.width - screenFrame.width) <= tolerance {
                let targetH = min(maxSize.height, frameSize.height)
                let adaptiveW = round(targetH * baseAspect)
                if adaptiveW <= screenFrame.width {
                    return NSSize(width: round(adaptiveW), height: round(targetH))
                } else {
                    let targetW = screenFrame.width
                    let targetH = min(maxSize.height, round(targetW / max(0.001, baseAspect)))
                    return NSSize(width: round(targetW), height: round(targetH))
                }
            }

            // 3. Quarter-screen grid tiling (Half width & Half height)
            let boxW = min(maxSize.width, frameSize.width)
            let boxH = min(maxSize.height, frameSize.height)
            let boxAspect = boxW / max(1.0, boxH)
            if baseAspect >= boxAspect {
                let targetW = boxW
                let targetH = min(boxH, round(targetW / max(0.001, baseAspect)))
                return NSSize(width: round(targetW), height: round(targetH))
            } else {
                let targetH = boxH
                let targetW = min(boxW, round(targetH * baseAspect))
                return NSSize(width: round(targetW), height: round(targetH))
            }
        }

        let curSize = window.frame.size
        let deltaW = abs(frameSize.width - curSize.width)
        let deltaH = abs(frameSize.height - curSize.height)

        var targetW: CGFloat
        var targetH: CGFloat

        if deltaH > deltaW && deltaH > 1.0 {
            targetH = frameSize.height
            targetW = targetH * baseAspect
        } else {
            targetW = frameSize.width
            targetH = targetW / max(0.001, baseAspect)
        }

        if targetW < minW {
            targetW = minW
            targetH = targetW / max(0.001, baseAspect)
        }
        if targetH < minH {
            targetH = minH
            targetW = targetH * baseAspect
        }

        if targetH > maxSize.height {
            targetH = maxSize.height
            let maxAspectW = round(targetH * baseAspect)
            if frameSize.width > maxAspectW {
                targetW = min(maxSize.width, frameSize.width)
            } else {
                targetW = maxAspectW
            }
        }
        if targetW > maxSize.width {
            targetW = maxSize.width
            let maxAspectH = round(targetW / max(0.001, baseAspect))
            if frameSize.height > maxAspectH {
                targetH = min(maxSize.height, frameSize.height)
            } else {
                targetH = maxAspectH
            }
        }
        targetW = min(targetW, maxSize.width)
        targetH = min(targetH, maxSize.height)

        if targetW.isNaN || targetH.isNaN || targetW <= 0 || targetH <= 0 {
            return frameSize
        }

        let resolved = NSSize(width: round(targetW), height: round(targetH))
        if window.inLiveResize {
            updateResizeHUD(window: window, resolvedSize: resolved)
        }

        return resolved
    }

    public static let libraryWindowFrameDefaultsKey = "proLibraryWindowFrame"

    public static func loadSavedLibraryWindowFrame(for screenFrame: NSRect) -> NSRect? {
        guard let raw = UserDefaults.standard.string(forKey: libraryWindowFrameDefaultsKey) else { return nil }
        let rect = NSRectFromString(raw)
        guard rect.width >= 720, rect.height >= 460 else { return nil }
        let clampedW = min(rect.width, screenFrame.width)
        let clampedH = min(rect.height, screenFrame.height)
        let clampedX = max(screenFrame.minX, min(screenFrame.maxX - clampedW, rect.origin.x))
        let clampedY = max(screenFrame.minY, min(screenFrame.maxY - clampedH, rect.origin.y))
        return NSRect(x: round(clampedX), y: round(clampedY), width: round(clampedW), height: round(clampedH))
    }

    public func saveLibraryWindowFrameIfApplicable(window: NSWindow) {
        guard isMediaLibraryActiveProvider?() == true,
              !window.styleMask.contains(.fullScreen),
              !isFullscreenTransitioning,
              currentInteractiveMode == .normal,
              savedPreZoomFrame == nil,
              window.frame.width >= 720,
              window.frame.height >= 460 else { return }
        let screenFrame = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        // Skip full-screen-sized frames so accidental zoom/tiling doesn't overwrite normal sizing.
        if abs(window.frame.width - screenFrame.width) <= 2 && abs(window.frame.height - screenFrame.height) <= 2 {
            return
        }
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: Self.libraryWindowFrameDefaultsKey)
    }

    public func windowDidEndLiveResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              !window.styleMask.contains(.fullScreen),
              !isFullscreenTransitioning else { return }

        // Update final frame size and smoothly dismiss HUD after 0.35s
        updateResizeHUD(window: window, resolvedSize: window.frame.size)
        resizeHUDView?.dismiss(afterDelay: 0.35, duration: 0.25)

        savedPreZoomFrame = nil

        let screen = window.screen ?? NSScreen.main
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        var curFrame = window.frame
        var adjusted = false

        if curFrame.height > screenFrame.height {
            curFrame.size.height = screenFrame.height
            adjusted = true
        }
        if curFrame.minY < screenFrame.minY {
            curFrame.origin.y = screenFrame.minY
            adjusted = true
        }
        if curFrame.maxY > screenFrame.maxY {
            curFrame.origin.y = max(screenFrame.minY, screenFrame.maxY - curFrame.height)
            adjusted = true
        }
        if curFrame.minX < screenFrame.minX {
            curFrame.origin.x = screenFrame.minX
            adjusted = true
        }
        if curFrame.maxX > screenFrame.maxX {
            curFrame.origin.x = max(screenFrame.minX, screenFrame.maxX - curFrame.width)
            adjusted = true
        }

        if adjusted {
            isAdjustingWindowFrame = true
            window.setFrame(curFrame, display: true, animate: false)
            isAdjustingWindowFrame = false
        }

        capturePreFullScreenFrameIfNeeded(window: window)

        let contentSize = window.contentRect(forFrameRect: window.frame).size
        musicLiveResizeDidToggleCollapse = false
        _ = enforceAudioModeWindowBoundsIfNeeded(on: window, screenFrame: screenFrame)
        if let p = self.player {
            if p.isProMusicModeActive {
                let expandedMinH = MusicModeGeometry.effectiveMinHeight(forScreenHeight: screenFrame.height)
                if !AppSettings.shared.isMusicQueueCollapsed && window.frame.height >= expandedMinH - 1.0 {
                    UserDefaults.standard.set(Double(window.frame.height), forKey: PlayerCore.musicModeHeightDefaultsKey)
                }
            } else if p.videoWidth > 0 || p.videoHeight > 0 {
                p.updateRememberedWindowSize(contentSize)
            }
        }
        saveLibraryWindowFrameIfApplicable(window: window)
    }

    /// Reconciles non-animated or external system frame mutations in Music Mode so width stays locked
    /// and collapsed mode never persists at an expanded height.
    @discardableResult
    private func enforceAudioModeWindowBoundsIfNeeded(on window: NSWindow, screenFrame: NSRect) -> Bool {
        guard let p = self.player,
              p.isProMusicModeActive,
              !p.isFullscreen,
              !p.isFullscreenTransitioning,
              !isFullscreenTransitioning,
              !isMaximizingOrRestoring,
              !isAdjustingWindowFrame else {
            return false
        }
        if (p as? PlayerCore)?.isApplyingAudioWindowGeometry == true {
            return false
        }

        let lockedW = MusicModeGeometry.lockedWidth(forScreenWidth: screenFrame.width)
        let expandedMinH = MusicModeGeometry.effectiveMinHeight(forScreenHeight: screenFrame.height)
        let collapsedH = MusicModeGeometry.collapsedHeight(
            forWindowWidth: lockedW,
            screenVisibleHeight: screenFrame.height
        )
        let maxH = max(expandedMinH, floor(screenFrame.height))
        let curFrame = window.frame
        let isCollapsed = AppSettings.shared.isMusicQueueCollapsed

        let targetH: CGFloat
        if isCollapsed {
            targetH = collapsedH
        } else if curFrame.height < expandedMinH - 1.0 || curFrame.height > maxH + 1.0 {
            targetH = round(max(expandedMinH, min(maxH, curFrame.height)))
        } else {
            targetH = round(curFrame.height)
        }

        let needsWidthFix = abs(curFrame.width - lockedW) > 1.0
        let needsHeightFix = abs(curFrame.height - targetH) > 1.0
        guard needsWidthFix || needsHeightFix else { return false }

        let horizontalFrame = MusicModeGeometry.clampedFrame(
            around: curFrame,
            targetHeight: targetH,
            clampToExpandedMin: !isCollapsed,
            screenVisibleFrame: screenFrame
        )
        let maxOriginY = max(screenFrame.minY, screenFrame.maxY - targetH)
        let topAnchoredY = round(curFrame.maxY - targetH)
        let correctedFrame = NSRect(
            x: horizontalFrame.origin.x,
            y: round(max(screenFrame.minY, min(maxOriginY, topAnchoredY))),
            width: lockedW,
            height: targetH
        )

        isAdjustingWindowFrame = true
        window.setFrame(correctedFrame, display: !PlayerWindowManager.isRunningTests, animate: false)
        isAdjustingWindowFrame = false
        return true
    }

    public func windowDidResize(_ notification: Notification) {
        guard !isFullscreenTransitioning,
              !isMaximizingOrRestoring,
              !isAdjustingWindowFrame,
              player?.isFullscreen != true,
              player?.isFullscreenTransitioning != true else { return }

        guard let window = notification.object as? NSWindow,
              !window.styleMask.contains(.fullScreen) else { return }

        if window.inLiveResize {
            updateResizeHUD(window: window, resolvedSize: window.frame.size)
            return
        }

        let screen = window.screen ?? NSScreen.main
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        _ = enforceAudioModeWindowBoundsIfNeeded(on: window, screenFrame: screenFrame)

        isAdjustingWindowFrame = true
        defer { isAdjustingWindowFrame = false }

        var curFrame = window.frame
        var adjusted = false

        // 0. 高度防溢出保护：窗口高度绝不能超过可用工作区高度（防止侵入 Dock）
        if curFrame.height > screenFrame.height {
            curFrame.size.height = screenFrame.height
            if let player = self.player, !player.isAudioOnly, player.videoWidth > 0, player.videoHeight > 0 {
                curFrame.size.width = min(screenFrame.width, round(curFrame.size.height * player.effectiveAspectRatio))
            }
            adjusted = true
        }

        // 1. Strict dock invasion defense: bottom of window must never sink below screenFrame.minY
        if curFrame.minY < screenFrame.minY {
            curFrame.origin.y = screenFrame.minY
            adjusted = true
        }

        // 2. Strict menu bar invasion defense: top of window must never exceed screenFrame.maxY
        if curFrame.maxY > screenFrame.maxY {
            curFrame.origin.y = max(screenFrame.minY, screenFrame.maxY - curFrame.height)
            adjusted = true
        }

        // 3. Screen horizontal boundaries clamp
        if curFrame.minX < screenFrame.minX {
            curFrame.origin.x = screenFrame.minX
            adjusted = true
        }
        if curFrame.maxX > screenFrame.maxX {
            curFrame.origin.x = max(screenFrame.minX, screenFrame.maxX - curFrame.width)
            adjusted = true
        }

        if adjusted {
            window.setFrame(curFrame, display: true, animate: false)
        }

        // 4. Video-adaptive vertical centering on half-screen snap
        if let player = self.player, !player.isAudioOnly, player.videoWidth > 0, player.videoHeight > 0 {
            let isLeftDocked = abs(curFrame.minX - screenFrame.minX) <= 10.0
            let isRightDocked = abs(curFrame.maxX - screenFrame.maxX) <= 10.0
            let isHalfWidth = abs(curFrame.width - round(screenFrame.width * 0.5)) <= 40.0

            if (isLeftDocked || isRightDocked) && isHalfWidth && curFrame.height < screenFrame.height - 20.0 {
                let targetY = round(screenFrame.origin.y + (screenFrame.height - curFrame.height) * 0.5)
                if abs(curFrame.origin.y - targetY) > 2.0 {
                    window.setFrameOrigin(NSPoint(x: curFrame.origin.x, y: targetY))
                }
            }
        }
    }

    public func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame: NSRect) -> NSRect {
        guard let player = self.player else { return defaultFrame }

        if player.isProMusicModeActive {
            let screenFrame = (window.screen ?? NSScreen.main)?.visibleFrame ?? defaultFrame
            let lockedW = MusicModeGeometry.lockedWidth(forScreenWidth: screenFrame.width)
            if AppSettings.shared.isMusicQueueCollapsed {
                let collapsedH = MusicModeGeometry.collapsedHeight(
                    forWindowWidth: lockedW,
                    screenVisibleHeight: screenFrame.height
                )
                return MusicModeGeometry.clampedFrame(
                    around: window.frame,
                    targetHeight: collapsedH,
                    clampToExpandedMin: false,
                    screenVisibleFrame: screenFrame
                )
            }
            return MusicModeGeometry.clampedFrame(around: window.frame, screenVisibleFrame: screenFrame)
        }

        return defaultFrame
    }

    @objc public func handleZoomButtonClick(_ sender: Any?) {
        if player?.isProMusicModeActive == true {
            return
        }
        if let session = self.session, let window = session.window {
            toggleMaximize(window: window)
        } else if let win = NSApp?.keyWindow {
            toggleMaximize(window: win)
        }
    }

    @MainActor
    public func isMaximized(for window: NSWindow) -> Bool {
        if currentInteractiveMode == .maximized {
            return true
        }
        guard let sf = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return false }
        return abs(window.frame.width - sf.width) <= 16.0 && abs(window.frame.height - sf.height) <= 16.0
    }

    public func toggleMaximize(window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen), !isFullscreenTransitioning else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastToggleMaximizeTime > 0.22, !isMaximizingOrRestoring else { return }
        lastToggleMaximizeTime = now

        let screen = window.screen ?? NSScreen.main
        guard let screenFrame = screen?.visibleFrame else { return }

        let isTesting = PlayerWindowManager.isRunningTests

        isMaximizingOrRestoring = true
        isAdjustingWindowFrame = true

        // A. Music Mode: toggle full vertical workspace height while keeping locked screen-proportional width
        if player?.isProMusicModeActive == true {
            let lockedW = MusicModeGeometry.lockedWidth(forScreenWidth: screenFrame.width)
            let isFullVertical = abs(window.frame.height - screenFrame.height) <= 12.0 &&
                                 abs(window.frame.width - lockedW) <= 2.0
            let targetFrame: NSRect
            if isFullVertical {
                let restoreCollapsed = savedPreZoomMusicCollapsed
                savedPreZoomMusicCollapsed = false
                if restoreCollapsed {
                    let collapsedH = MusicModeGeometry.collapsedHeight(
                        forWindowWidth: lockedW,
                        screenVisibleHeight: screenFrame.height
                    )
                    AppSettings.shared.isMusicQueueCollapsed = true
                    targetFrame = MusicModeGeometry.clampedFrame(
                        around: savedPreZoomFrame ?? window.frame,
                        targetHeight: collapsedH,
                        clampToExpandedMin: false,
                        screenVisibleFrame: screenFrame
                    )
                } else {
                    let restoreH = savedPreZoomFrame?.height ?? MusicModeGeometry.resolvedHeight(forScreenHeight: screenFrame.height)
                    AppSettings.shared.isMusicQueueCollapsed = false
                    targetFrame = MusicModeGeometry.clampedFrame(
                        around: window.frame,
                        targetHeight: restoreH,
                        screenVisibleFrame: screenFrame
                    )
                }
                savedPreZoomFrame = nil
            } else {
                savedPreZoomFrame = window.frame
                savedPreZoomMusicCollapsed = AppSettings.shared.isMusicQueueCollapsed
                AppSettings.shared.isMusicQueueCollapsed = false
                let clampedX = max(screenFrame.minX, min(screenFrame.maxX - lockedW, round(window.frame.midX - lockedW / 2.0)))
                targetFrame = NSRect(x: clampedX, y: screenFrame.minY, width: lockedW, height: floor(screenFrame.height))
            }

            if isTesting {
                window.setFrame(targetFrame, display: false, animate: false)
            } else {
                window.setFrame(targetFrame, display: true, animate: true)
            }
            isAdjustingWindowFrame = false
            isMaximizingOrRestoring = false
            return
        }

        // B & C. 闲置窗口 或 视频播放态
        let isCurrentlyMax = (currentInteractiveMode == .maximized) ||
            (abs(window.frame.width - screenFrame.width) <= 16.0 && abs(window.frame.height - screenFrame.height) <= 16.0)

        let targetFrame: NSRect
        if isCurrentlyMax {
            // 【最大化 -> 双击顶栏 -> 恢复原尺寸】
            // 恢复最大化前的窗口宽度、高度、位置，回到普通窗口
            let restoreFrame: NSRect
            if let saved = savedPreZoomFrame,
               (abs(saved.width - screenFrame.width) > 16.0 || abs(saved.height - screenFrame.height) > 16.0) {
                let clampedW = min(saved.width, screenFrame.width)
                let clampedH = min(saved.height, screenFrame.height)
                let clampedX = max(screenFrame.minX, min(screenFrame.maxX - clampedW, saved.origin.x))
                let clampedY = max(screenFrame.minY, min(screenFrame.maxY - clampedH, saved.origin.y))
                restoreFrame = NSRect(x: clampedX, y: clampedY, width: clampedW, height: clampedH)
            } else {
                restoreFrame = defaultNormalFrame(for: screenFrame)
            }
            savedPreZoomFrame = nil
            currentInteractiveMode = .normal
            targetFrame = restoreFrame
        } else {
            // 【普通窗口 -> 双击顶栏 -> 最大化】
            // 占据屏幕可用区域，不覆盖系统菜单栏，不覆盖 Dock，锁定窗口尺寸，记录最大化前的窗口尺寸与位置
            savedPreZoomFrame = window.frame
            currentInteractiveMode = .maximized
            targetFrame = screenFrame
        }

        if isTesting {
            window.setFrame(targetFrame, display: false, animate: false)
        } else {
            window.setFrame(targetFrame, display: true, animate: true)
        }
        isAdjustingWindowFrame = false
        isMaximizingOrRestoring = false
    }

    public func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool {
        if player?.isProMusicModeActive == true {
            return false
        }
        toggleMaximize(window: window)
        return false
    }

    public func windowWillEnterFullScreen(_ notification: Notification) {
        resizeHUDView?.hideImmediately()
        let window = notification.object as? NSWindow
        beginFullscreenTransition("willEnter", window: window)

        if let window = window {
            let screen = window.screen ?? NSScreen.main
            let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
            let isMax = (currentInteractiveMode == .maximized) ||
                (abs(window.frame.width - screenFrame.width) <= 16.0 && abs(window.frame.height - screenFrame.height) <= 16.0)

            if isMax {
                // 【最大化 -> 双击播放区 -> 全屏】
                // 记录进入全屏前的状态：最大化
                let preZoom = savedPreZoomFrame ?? defaultNormalFrame(for: screenFrame)
                savedPreZoomFrame = preZoom
                preFullScreenState = .maximized(preZoomFrame: preZoom)
            } else {
                // 【普通窗口 -> 双击播放区 -> 全屏】
                // 记录进入全屏前的状态：普通窗口
                preFullScreenState = .normal(frame: window.frame)
            }

            window.contentAspectRatio = .zero
            window.aspectRatio = .zero
            window.resizeIncrements = NSSize(width: 1, height: 1)
            window.contentResizeIncrements = NSSize(width: 1, height: 1)
            window.contentView?.layer?.cornerRadius = 0.0
        }
    }

    public func windowDidEnterFullScreen(_ notification: Notification) {
        let window = notification.object as? NSWindow
        if player?.isProMusicModeActive == true, let window = window {
            endFullscreenTransition("didEnter-music-abort", window: window)
            DispatchQueue.main.async {
                window.toggleFullScreen(nil)
            }
            return
        }
        endFullscreenTransition("didEnter", window: window)
        player?.setFullscreenState(true)
        if let window = window {
            window.contentView?.layer?.cornerRadius = 0.0
            window.acceptsMouseMovedEvents = true
        }
    }

    public func windowWillExitFullScreen(_ notification: Notification) {
        let window = notification.object as? NSWindow
        beginFullscreenTransition("willExit", window: window)

        if let window = window {
            window.contentAspectRatio = .zero
            window.aspectRatio = .zero
            window.resizeIncrements = NSSize(width: 1, height: 1)
            window.contentResizeIncrements = NSSize(width: 1, height: 1)

            // P0-1: 严禁在 windowWillExitFullScreen 转场钩子中调用 window.setFrame
            // 保持纯粹只读状态记录，完全交由 AppKit 原生 Space 转场机制平滑缩回原位
        }
    }

    public func windowDidExitFullScreen(_ notification: Notification) {
        let window = notification.object as? NSWindow
        endFullscreenTransition("didExit", window: window)
        player?.setFullscreenState(false)
        if let window = window {
            window.contentView?.layer?.cornerRadius = 10.0
        }

        if let p = self.player, p.isAudioOnly {
            (p as? PlayerCore)?.applyAudioWindowGeometry(animated: false)
            return
        }

        if let window = window {
            let screen = window.screen ?? NSScreen.main
            let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)

            let targetFrame: NSRect
            if let preState = preFullScreenState {
                switch preState {
                case .maximized(let preZoom):
                    targetFrame = screenFrame
                    currentInteractiveMode = .maximized
                    savedPreZoomFrame = preZoom
                case .normal(let saved):
                    let clampedW = min(saved.width, screenFrame.width)
                    let clampedH = min(saved.height, screenFrame.height)
                    let clampedX = max(screenFrame.minX, min(screenFrame.maxX - clampedW, saved.origin.x))
                    let clampedY = max(screenFrame.minY, min(screenFrame.maxY - clampedH, saved.origin.y))
                    targetFrame = NSRect(x: clampedX, y: clampedY, width: clampedW, height: clampedH)
                    currentInteractiveMode = .normal
                    savedPreZoomFrame = nil
                }
                preFullScreenState = nil
            } else {
                targetFrame = defaultNormalFrame(for: screenFrame)
                currentInteractiveMode = .normal
            }

            // P0-2: 退出全屏后位置与尺寸恢复防护（仅在原生未落位且处于可见屏幕交集时，异步至下一 RunLoop 微调）
            if abs(window.frame.width - targetFrame.width) > 2.0 ||
               abs(window.frame.height - targetFrame.height) > 2.0 ||
               abs(window.frame.origin.x - targetFrame.origin.x) > 2.0 ||
               abs(window.frame.origin.y - targetFrame.origin.y) > 2.0 {
                if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(targetFrame) }) {
                    DispatchQueue.main.async { [weak window, weak self] in
                        guard let win = window, let self = self else { return }
                        self.isAdjustingWindowFrame = true
                        win.setFrame(targetFrame, display: true, animate: false)
                        self.isAdjustingWindowFrame = false
                        (self.player as? PlayerCore)?.renderCurrentFrameImmediately()
                    }
                }
            }

            let contentSize = window.contentRect(forFrameRect: window.frame).size
            if let p = self.player, p.videoWidth > 0 || p.videoHeight > 0 {
                p.updateRememberedWindowSize(contentSize)
            }
        }

        player?.applyContentAspectRatioLock()
    }

    public func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        endFullscreenTransition("didFailToEnter", window: window)
    }

    public func windowDidFailToExitFullScreen(_ window: NSWindow) {
        endFullscreenTransition("didFailToExit", window: window)
    }

    public func windowWillClose(_ notification: Notification) {
        let closingWindow = notification.object as? NSWindow
        if let closingWindow {
            saveLibraryWindowFrameIfApplicable(window: closingWindow)
        }
        resizeHUDView?.removeFromSuperview()
        resizeHUDView = nil
        if let window = closingWindow, !window.frameAutosaveName.isEmpty {
            let autosaveName = window.frameAutosaveName
            window.setFrameAutosaveName("")
            NSWindow.removeFrame(usingName: autosaveName)
        }
        SilkPlayerApp.purgeSavedWindowFrameAutosave()
        if let core = player as? PlayerCore {
            if !core.isLiveStream, let path = core.currentFilePath, core.currentTime > 0, core.duration > 0 {
                AppSettings.shared.savePosition(for: path, position: core.currentTime, duration: core.duration)
            }
            core.stop(resetUI: true, preserveAudioMode: false)
        } else {
            player?.stop()
        }
        let closingSession = self.session ?? PlayerWindowManager.shared.sessions.first(where: { $0.window === closingWindow })
        closingSession?.playlist?.saveToStorage()
        if AppSettings.shared.keepInDockOnClose {
            URLCache.shared.removeAllCachedResponses()
            DispatchQueue.global(qos: .utility).async {
                PlayerCore.trimMemoryFootprint()
            }
        }
        if let closingSession {
            closingSession.window = nil
            PlayerWindowManager.shared.unregisterSession(id: closingSession.id)
        }
    }
}
