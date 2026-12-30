import SwiftUI
import AppKit
import Combine
import SilkCoreKit

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public static var pendingFiles: [String] = []
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var lifecycleObservers: [any NSObjectProtocol] = []
    private var backgroundReclaimTask: Task<Void, Never>?
    private var foregroundIdleReclaimTask: Task<Void, Never>?
    private var trialEventCancellable: AnyCancellable?
    private var licenseStatusCancellable: AnyCancellable?
    private var wasProActive: Bool = false
    private static let backgroundReclaimDebounceNanoseconds: UInt64 = 2_000_000_000
    private static let foregroundIdleReclaimNanoseconds: UInt64 = 45_000_000_000

    public override init() {
        super.init()
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleAppleEventOpenDocs(event:reply:)),
            forEventClass: AEEventClass(kCoreEventClass),
            andEventID: AEEventID(kAEOpenDocuments)
        )
    }

    @objc private func handleAppleEventOpenDocs(event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        var paths: [String] = []
        if let listDesc = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) {
            let count = listDesc.numberOfItems
            if count == 0 {
                if let url = listDesc.fileURLValue {
                    paths.append(url.path)
                } else if let str = listDesc.stringValue {
                    paths.append(str)
                }
            } else {
                for i in 1...count {
                    if let item = listDesc.atIndex(i) {
                        if let url = item.fileURLValue {
                            paths.append(url.path)
                        } else if let str = item.stringValue {
                            paths.append(str)
                        }
                    }
                }
            }
        }
        guard !paths.isEmpty else { return }
        for p in paths where !Self.pendingFiles.contains(p) {
            Self.pendingFiles.append(p)
        }
        PlayerWindowManager.shared.enqueuePendingFiles(paths)
        if !PlayerWindowManager.shared.sessions.isEmpty {
            PlayerWindowManager.shared.handleSystemOpenFiles(paths)
        }
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp?.setActivationPolicy(.regular)
        UserDefaults.standard.removeObject(forKey: "SilkEpisodeSkipMemory")
        UserDefaults.standard.removeObject(forKey: "SilkAudioIntroCache")
        UserDefaults.standard.removeObject(forKey: "SilkGoldenIntroTemplates")
        SilkProIconManager.syncApplicationIcon(isProActive: SilkProLicenseEngine.shared.isProActive)
        SilkMainMenuLocalizer.installTrackingObserverIfNeeded()
        SilkMainMenuLocalizer.synchronizeMainMenu()
        NSApp?.activate(ignoringOtherApps: true)
        Task { @MainActor in
            await SilkUsageAnalytics.shared.recordLaunchIfEnabled()
        }
        let args = CommandLine.arguments.dropFirst()
        var validFiles: [String] = []
        for arg in args where !arg.hasPrefix("-") {
            if FileManager.default.fileExists(atPath: arg) {
                let ext = (arg as NSString).pathExtension.lowercased()
                if MediaFileClassifier.videoExtensions.contains(ext) || MediaFileClassifier.audioExtensions.contains(ext) {
                    validFiles.append(arg)
                }
            }
        }
        if !validFiles.isEmpty {
            PlayerWindowManager.shared.openExternalFiles(validFiles)
        }

        // Proposal 020: Quiet cold-start update check with 7-day cadence (delayed 1.5s)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            UpdateService.shared.performColdStartCheckIfNeeded()
        }

        if !PlayerWindowManager.isRunningTests {
            setupProTrialObservers()
            SilkProLicenseEngine.shared.syncTrialOnLaunchIfNeeded()
        }

        installMemoryPressureObserverIfNeeded()
        installLibraryIdleReclaimObserversIfNeeded()
    }

    private func setupProTrialObservers() {
        wasProActive = SilkProLicenseEngine.shared.isProActive
        licenseStatusCancellable = SilkProLicenseEngine.shared.$status
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                let isNowPro = status.isProActive
                let previouslyPro = self.wasProActive
                self.wasProActive = isNowPro
                SilkProIconManager.syncApplicationIcon(isProActive: isNowPro)
                if previouslyPro && !isNowPro {
                    PlayerWindowManager.shared.handleProAccessRevoked()
                } else if !previouslyPro && isNowPro {
                    PlayerWindowManager.shared.applyHardwareDynamicVision(AppSettings.shared.hardwareDynamicVisionEnabled)
                }
            }

        trialEventCancellable = SilkProLicenseEngine.shared.$pendingTrialEvent
            .receive(on: DispatchQueue.main)
            .sink { [weak self] event in
                guard event != .none else { return }
                SilkProLicenseEngine.shared.consumePendingTrialEvent()
                self?.presentTrialEventAlert(event)
            }
    }

    private func presentTrialEventAlert(_ event: SilkProTrialEvent) {
        switch event {
        case .none:
            return
        case .welcomeStarted:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                SilkTrialNoticeWindowController.present(event: event)
            }
        case .expiringSoon:
            SilkTrialNoticeWindowController.present(event: event)
        case .expiredNotice:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                SilkTrialNoticeWindowController.present(event: event)
            }
        @unknown default:
            return
        }
    }

    private func installMemoryPressureObserverIfNeeded() {
        guard memoryPressureSource == nil, !PlayerWindowManager.isRunningTests else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated {
                SilkLiveLogoCacheService.shared.clearMemoryCache()
                SilkThumbnailEngine.shared.trimMemory()
                URLCache.shared.removeAllCachedResponses()
                for session in PlayerWindowManager.shared.sessions {
                    (session.player as? PlayerCore)?.trimMemoryForMemoryPressure()
                }
                Task { @MainActor in
                    await SilkMediaLibraryEngine.shared.trimInMemoryCaches()
                }
                if PlayerWindowManager.shared.sessions.isEmpty {
                    PlayerCore.trimMemoryFootprint()
                }
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    private func hasAnyActivePlayback() -> Bool {
        if SilkStatusBarManager.shared.isBackgroundPlaybackActive {
            return true
        }
        for session in PlayerWindowManager.shared.sessions {
            if let player = session.player as? PlayerCore,
               player.isPlaying || player.playbackState == .playing || player.playbackState == .loading {
                return true
            }
        }
        return false
    }

    private func installLibraryIdleReclaimObserversIfNeeded() {
        guard lifecycleObservers.isEmpty, !PlayerWindowManager.isRunningTests else { return }
        let nc = NotificationCenter.default

        let resignObs = nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleBackgroundStaticReclaim()
            }
        }
        let hideObs = nc.addObserver(forName: NSApplication.didHideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleBackgroundStaticReclaim()
            }
        }
        let minObs = nc.addObserver(forName: NSWindow.willMiniaturizeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleBackgroundStaticReclaim()
            }
        }
        let occObs = nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                let visibleWindows = NSApp?.windows.filter { $0.isVisible } ?? []
                let allOccluded = !visibleWindows.isEmpty && visibleWindows.allSatisfy { !$0.occlusionState.contains(.visible) }
                if allOccluded {
                    self?.scheduleBackgroundStaticReclaim()
                }
            }
        }
        let activeObs = nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.backgroundReclaimTask?.cancel()
                self?.backgroundReclaimTask = nil
                self?.scheduleForegroundIdleReclaim()
                Task { @MainActor in
                    await SilkUsageAnalytics.shared.recordDailyActiveIfNeeded()
                }
            }
        }
        lifecycleObservers = [resignObs, hideObs, minObs, occObs, activeObs]
        scheduleForegroundIdleReclaim()
    }

    private func scheduleBackgroundStaticReclaim() {
        backgroundReclaimTask?.cancel()
        foregroundIdleReclaimTask?.cancel()
        foregroundIdleReclaimTask = nil
        backgroundReclaimTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.backgroundReclaimDebounceNanoseconds)
            guard !Task.isCancelled, let self, !self.hasAnyActivePlayback() else { return }
            SilkThumbnailEngine.shared.trimMemory()
            URLCache.shared.removeAllCachedResponses()
            await SilkMediaLibraryEngine.shared.reclaimMemory(clearPosterCache: true)
        }
    }

    private func scheduleForegroundIdleReclaim() {
        foregroundIdleReclaimTask?.cancel()
        foregroundIdleReclaimTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.foregroundIdleReclaimNanoseconds)
            guard !Task.isCancelled, let self, !self.hasAnyActivePlayback() else { return }
            SilkThumbnailEngine.shared.trimMemory()
            await SilkMediaLibraryEngine.shared.trimInMemoryCaches()
        }
    }

    public func application(_ application: NSApplication, open urls: [URL]) {
        let paths = urls.filter(\.isFileURL).map(\.path)
        guard !paths.isEmpty else { return }
        PlayerWindowManager.shared.handleSystemOpenFiles(paths)
    }

    public func application(_ sender: NSApplication, openFiles filenames: [String]) {
        guard !filenames.isEmpty else { return }
        PlayerWindowManager.shared.handleSystemOpenFiles(filenames)
        sender.reply(toOpenOrPrint: .success)
    }

    public func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        PlayerWindowManager.shared.handleSystemOpenFiles([filename])
        return true
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        if SilkStatusBarManager.shared.isBackgroundPlaybackActive {
            return false
        }
        if AppSettings.shared.keepInDockOnClose {
            return false
        }
        return true
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if SilkStatusBarManager.shared.isBackgroundPlaybackActive {
            SilkStatusBarManager.shared.exitBackgroundMode()
            return true
        }
        if !flag || PlayerWindowManager.shared.sessions.isEmpty {
            PlayerWindowManager.shared.openNewWindow()
            return true
        }
        sender.activate(ignoringOtherApps: true)
        if let targetWindow = PlayerWindowManager.shared.activeSession(preferKey: true)?.window ?? sender.windows.first {
            if targetWindow.isMiniaturized {
                targetWindow.deminiaturize(nil)
            }
            if !targetWindow.styleMask.contains(.fullScreen) {
                targetWindow.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }

    private func persistActiveSessionsBeforeExit() {
        var didSaveSessionPlaylist = false
        for session in PlayerWindowManager.shared.sessions {
            if let player = session.player as? PlayerCore {
                if let path = player.currentFilePath, player.currentTime > 0 {
                    AppSettings.shared.savePosition(for: path, position: player.currentTime, duration: player.duration)
                }
                player.stop(resetUI: false, preserveAudioMode: true)
            }
            if let playlist = session.playlist {
                playlist.saveToStorage()
                didSaveSessionPlaylist = true
            }
        }
        if !didSaveSessionPlaylist {
            PlaylistManager.shared.saveToStorage()
        }
        SilkPlayerApp.purgeSavedWindowFrameAutosave()
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        persistActiveSessionsBeforeExit()
        return .terminateNow
    }

    public func applicationWillTerminate(_ notification: Notification) {
        backgroundReclaimTask?.cancel()
        backgroundReclaimTask = nil
        foregroundIdleReclaimTask?.cancel()
        foregroundIdleReclaimTask = nil
        for obs in lifecycleObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        lifecycleObservers.removeAll()
        memoryPressureSource?.cancel()
        memoryPressureSource = nil
        persistActiveSessionsBeforeExit()
    }
}
