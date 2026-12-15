import SwiftUI
import AppKit
import SilkCoreKit

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public static var pendingFiles: [String] = []
    private var memoryPressureSource: DispatchSourceMemoryPressure?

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

        installMemoryPressureObserverIfNeeded()
    }

    private func installMemoryPressureObserverIfNeeded() {
        guard memoryPressureSource == nil, !PlayerWindowManager.isRunningTests else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated {
                SilkLiveLogoCacheService.shared.clearMemoryCache()
                URLCache.shared.removeAllCachedResponses()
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
        persistActiveSessionsBeforeExit()
    }
}
