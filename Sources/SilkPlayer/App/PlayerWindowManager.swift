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

    public internal(set) var sessions: [PlayerWindowSession] = []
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
            if let win = s.window,
               !s.isSecondaryWindow,
               s.player?.isPlaying != true,
               s.player?.isLoaded != true,
               s.player?.isAudioOnly != true,
               !win.styleMask.contains(.fullScreen) {
                let screenFrame = (win.screen ?? NSScreen.main)?.visibleFrame
                    ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
                let defaultMin = NSSize(width: 640, height: 360)
                let maxSize = NSSize(width: max(960, screenFrame.width), height: max(540, screenFrame.height))
                let defaultFrame = NSRect(
                    x: round(screenFrame.midX - 480),
                    y: round(screenFrame.midY - 270),
                    width: 960,
                    height: 540
                )

                win.styleMask.insert([.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView])
                win.contentAspectRatio = .zero
                win.aspectRatio = .zero
                win.resizeIncrements = NSSize(width: 1, height: 1)
                win.contentResizeIncrements = NSSize(width: 1, height: 1)
                win.minSize = defaultMin
                win.contentMinSize = defaultMin
                win.maxSize = maxSize
                win.contentMaxSize = maxSize
                (win.delegate as? PlayerWindowDelegate)?.resetInteractiveModeToNormal()
                win.setFrame(defaultFrame, display: true, animate: false)
                win.contentView?.needsLayout = true
                win.contentView?.layoutSubtreeIfNeeded()
                if !Self.isRunningTests {
                    let refreshSel = NSSelectorFromString("_doUpdateTilingConstraintsImmediately")
                    if win.responds(to: refreshSel) {
                        _ = win.perform(refreshSel)
                    }
                }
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
