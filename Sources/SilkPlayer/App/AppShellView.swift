import SwiftUI
import AppKit
import SilkCoreKit

@MainActor
public struct AppShellView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var player: PlayerCore
    @ObservedObject private var licenseEngine = SilkProLicenseEngine.shared
    @ObservedObject private var libraryEngine = SilkMediaLibraryEngine.shared
    @ObservedObject private var trialOnboarding = SilkTrialOnboardingState.shared
    var navigationModel: AppNavigationModel
    var playlistManager: PlaylistManager
    private var settings = AppSettings.shared
    public let sessionId: UUID
    public let isSecondaryWindow: Bool
    @State private var isDiscardedDuplicateWindow: Bool = false
    @State private var lastPreviousClickTime: Date = .distantPast
    @State private var libraryWindowFrame: NSRect? = nil
    @State private var playerWindowFrame: NSRect? = nil
    @State private var isLeftSourceDrawerVisible: Bool = false
    @State private var playRequestGeneration: UInt64 = 0
    @State private var inFlightResolveTask: Task<Void, Never>? = nil
    @State private var resolvingTargetPath: String? = nil
    @State private var libraryPlaybackErrorMessage: String? = nil
    @State private var isLibraryDetailActive: Bool = false
    @State private var activeLibraryRecordPath: String? = nil
    @State private var interruptedLibraryDetailPath: String? = nil
    @State private var isPlayingEphemeralExternalMedia: Bool = false
    @State private var isNetworkStreamSheetPresented: Bool = false
    @State private var liveFailoverCoordinator = SilkLiveFailoverCoordinator()
    @State private var liveOpenTask: Task<Void, Never>? = nil
    @AppStorage(SilkLibraryTheme.userDefaultsKey) private var proLibraryThemeRaw: String = SilkLibraryTheme.shenghui.rawValue

    public init(
        player: PlayerCore,
        playlistManager: PlaylistManager = PlaylistManager.shared,
        navigationModel: AppNavigationModel = .shared,
        sessionId: UUID = UUID(),
        isSecondaryWindow: Bool = false
    ) {
        self.player = player
        self.playlistManager = playlistManager
        self.navigationModel = navigationModel
        self.sessionId = sessionId
        self.isSecondaryWindow = isSecondaryWindow
    }

    @MainActor private static var didCenterInitialColdLaunchWindow = false

    private var appSpringAnimation: Animation {
        SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSpring)
    }

    private var isPlaying: Bool {
        if case .playing = navigationModel.state {
            return true
        }
        return player.isLoaded || player.playbackState == .loading
    }

    private var canUseLANFeatures: Bool {
        !isSecondaryWindow && licenseEngine.isProActive && settings.proLibraryHomeEnabled
    }

    private var isProLibraryActive: Bool {
        !isSecondaryWindow && canUseLANFeatures && (
            !libraryEngine.sources.isEmpty
            || !libraryEngine.liveSources.isEmpty
        )
    }

    private var shouldHidePlaylistDrawerForPro: Bool {
        !isSecondaryWindow && !isPlaying && (canUseLANFeatures || isProLibraryActive)
    }

    private var useWarmLightEdgeHandle: Bool {
        !isPlaying && isProLibraryActive && (SilkLibraryTheme(rawValue: proLibraryThemeRaw)?.isLight == true)
    }

    private var isLibraryPlaybackErrorPresented: Binding<Bool> {
        Binding(
            get: { self.libraryPlaybackErrorMessage != nil },
            set: { if !$0 { self.libraryPlaybackErrorMessage = nil } }
        )
    }

    private var rootMinWidth: CGFloat {
        if player.isProMusicModeActive {
            let screenW = (player.hostWindow?.screen ?? NSScreen.main)?.visibleFrame.width ?? 1920
            return MusicModeGeometry.lockedWidth(forScreenWidth: screenW)
        } else if isPlaying || player.isLoaded {
            return 200
        } else if isProLibraryActive {
            return 720
        } else {
            return 200
        }
    }

    private var rootMinHeight: CGFloat {
        if player.isProMusicModeActive {
            // Keep well below collapsed height minus titlebar safe-area inset (~28-32pt) so AppKit window.minSize governs cleanly
            return 140.0
        } else if isPlaying || player.isLoaded {
            return 200
        } else if isProLibraryActive {
            return 460
        } else {
            return 200
        }
    }

    public var body: some View {
        GeometryReader { geometry in
            let drawerWidth = PlaylistDrawerDimensions.drawerWidth(for: geometry.size.width, isFullscreen: player.isFullscreen)

            ZStack {
                if isPlaying {
                    if !player.isAudioOnly || !SilkProLicenseEngine.shared.isProActive {
                        Color.black
                            .edgesIgnoringSafeArea(.all)
                            .allowsHitTesting(false)
                    }

                    PlayerContainerView(
                        player: player,
                        playlist: playlistManager,
                        navigationModel: navigationModel,
                        onPlayNext: {
                            playNext()
                        },
                        onPlayPrevious: {
                            playPrevious()
                        },
                        onSelectPlaylistItem: { item in
                            playPlaylistItem(item)
                        },
                        onClosePlayback: {
                            stopPlayback()
                        }
                    )
                    .edgesIgnoringSafeArea(.all)
                    .transition(.opacity)
                    .zIndex(10)
                } else {
                    if isProLibraryActive {
                        SilkProLibraryView(
                            onPlayItem: { target, queue, forceFromBeginning in
                                playLibraryRecord(target, queue: queue, forceFromBeginning: forceFromBeginning)
                            },
                            onOpenFile: {
                                openSingleFile()
                            },
                            onFilesDropped: { urls in
                                let paths = urls.map(\.path)
                                openExternalPaths(paths)
                            },
                            onOpenSettings: { tab in
                                PlayerWindowManager.shared.openSettings(initialTab: tab)
                            },
                            onDetailVisibilityChanged: { isActive in
                                isLibraryDetailActive = isActive
                            },
                            onPlayLiveChannel: { channel, preferredStream, contextChannels in
                                playLiveChannel(channel, preferredStream: preferredStream, contextChannels: contextChannels)
                            }
                        )
                        .edgesIgnoringSafeArea(.all)
                        .transition(.opacity)
                    } else {
                        VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
                            .edgesIgnoringSafeArea(.all)
                            .allowsHitTesting(false)

                        EmptyPlaybackView(
                            onOpenFile: {
                                openSingleFile()
                            },
                            onFilesDropped: { urls in
                                let paths = urls.map(\.path)
                                openExternalPaths(paths)
                            },
                            onOpenMediaLibrarySettings: {
                                PlayerWindowManager.shared.openSettings(initialTab: 2)
                            }
                        )
                        .edgesIgnoringSafeArea(.all)
                        .environment(\.colorScheme, .dark)
                        .transition(.opacity)
                    }

                    // Right-Edge Floating Side Triangle Pull Tab (omitted in Music Mode or Pro Library Drawer-Hidden Mode)
                    if !shouldHidePlaylistDrawerForPro {
                        if !player.isPlaylistDrawerVisible {
                            PlaylistDrawerHandleTab(
                                isDrawerVisible: player.isPlaylistDrawerVisible,
                                drawerWidth: drawerWidth
                            ) {
                                withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                    player.togglePlaylistDrawer()
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .edgesIgnoringSafeArea(.all)
                            .allowsHitTesting(true)
                            .zIndex(18)
                        }

                        if player.isPlaylistDrawerVisible {
                            Color.black.opacity(0.001)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .edgesIgnoringSafeArea(.all)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                        player.isPlaylistDrawerVisible = false
                                    }
                                }
                                .zIndex(16)

                            HStack(spacing: 0) {
                                Spacer()
                                SilkPlaylistDrawerView(
                                    player: player,
                                    playlist: playlistManager,
                                    drawerWidth: drawerWidth,
                                    onSelectPlaylistItem: { item in
                                        playPlaylistItem(item)
                                    },
                                    onClose: {
                                        withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                            player.isPlaylistDrawerVisible = false
                                        }
                                    }
                                )
                                .environment(\.colorScheme, .dark)
                                .transition(SilkAnimation.transition(reduceMotion: reduceMotion, standard: .move(edge: .trailing)))
                            }
                            .padding(.top, 36)
                            .padding(.bottom, 16)
                            .padding(.trailing, 8)
                            .edgesIgnoringSafeArea(.all)
                            .zIndex(17)
                        }
                    }

                    // Left-Edge Floating LAN Sources Handle & Manual Frosted Sidebar (hidden when movie detail canvas is active)
                    if canUseLANFeatures && !isLibraryDetailActive {
                        if !isLeftSourceDrawerVisible {
                            LeftLANSourceHandleTab(
                                isDrawerVisible: isLeftSourceDrawerVisible,
                                drawerWidth: max(290, drawerWidth),
                                useWarmLightStyle: useWarmLightEdgeHandle,
                                isPulsingGuide: trialOnboarding.isSidebarGuidePulsing
                            ) {
                                SilkTrialOnboardingState.shared.markSidebarGuideDismissed()
                                withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                    isLeftSourceDrawerVisible.toggle()
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .edgesIgnoringSafeArea(.all)
                            .allowsHitTesting(true)
                            .zIndex(18)
                        }

                        if isLeftSourceDrawerVisible {
                            Color.black.opacity(0.001)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .edgesIgnoringSafeArea(.all)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                        isLeftSourceDrawerVisible = false
                                    }
                                }
                                .zIndex(19)

                            HStack(spacing: 0) {
                                SilkLANSourceDrawerView(
                                    drawerWidth: max(290, drawerWidth),
                                    isInMediaLibrary: isProLibraryActive,
                                    onCompletedConfiguration: {
                                        withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                            isLeftSourceDrawerVisible = false
                                        }
                                    },
                                    onClose: {
                                        withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                            isLeftSourceDrawerVisible = false
                                        }
                                    }
                                )
                                .environment(\.colorScheme, (SilkLibraryTheme(rawValue: proLibraryThemeRaw)?.isLight == true) ? .light : .dark)
                                .transition(SilkAnimation.transition(reduceMotion: reduceMotion, standard: .move(edge: .leading)))
                                Spacer()
                            }
                            .padding(.top, 36)
                            .padding(.bottom, 16)
                            .padding(.leading, 8)
                            .edgesIgnoringSafeArea(.all)
                            .zIndex(20)
                        }
                    }
                }


            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .center)
        }
        .preferredColorScheme(settings.effectiveColorScheme)
        .onChange(of: proLibraryThemeRaw) { _, newRaw in
            if let theme = SilkLibraryTheme(rawValue: newRaw), settings.proLibraryTheme != theme {
                settings.proLibraryTheme = theme
            }
        }
        .id(settings.appLanguage)
        .frame(minWidth: rootMinWidth, minHeight: rootMinHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            WindowAccessor { window in
                handleWindowAcquired(window)
            }
        )
        .onChange(of: isPlaying) { wasPlaying, isNowPlaying in
            handlePlaybackStateChange(wasPlaying: wasPlaying, isNowPlaying: isNowPlaying)
        }
        .onChange(of: settings.keepWindowOnTop) { _, newValue in
            PlayerWindowManager.shared.applyAlwaysOnTop(newValue)
        }
        .onChange(of: canUseLANFeatures) { _, enabled in
            if !enabled {
                isLeftSourceDrawerVisible = false
            }
        }
        .onChange(of: shouldHidePlaylistDrawerForPro) { _, hidden in
            if hidden {
                player.isPlaylistDrawerVisible = false
            }
        }
        .onChange(of: settings.proLibraryHomeEnabled) { _, enabled in
            guard !isSecondaryWindow else { return }
            if !enabled {
                playlistManager.isPersistenceEnabled = true
                if !isPlaying && playlistManager.isEmpty {
                    playlistManager.restoreFromStorage()
                }
            }
        }
        .alert(
            L10n.localized("silk.app.ui.unable_to_open_media", defaultValue: "Unable to Open Media"),
            isPresented: isLibraryPlaybackErrorPresented
        ) {
            Button(L10n.localized("silk.app.ui.ok_3", defaultValue: "OK"), role: .cancel) {
                libraryPlaybackErrorMessage = nil
            }
        } message: {
            Text(libraryPlaybackErrorMessage ?? "")
        }
        .sheet(isPresented: $isNetworkStreamSheetPresented) {
            OpenNetworkStreamSheet { streamURL, userAgent, referer in
                openNetworkStream(url: streamURL, userAgent: userAgent, referer: referer)
            }
        }
        .onChange(of: licenseEngine.isProActive) { _, isActive in
            SilkProIconManager.syncApplicationIcon(isProActive: isActive)
            PlayerWindowManager.shared.applyAmbientLetterboxFill(settings.ambientLetterboxFill)
            if !isActive {
                isLeftSourceDrawerVisible = false
                isLibraryDetailActive = false
                isNetworkStreamSheetPresented = false
                if !isSecondaryWindow && !isPlaying {
                    playlistManager.isPersistenceEnabled = true
                    if playlistManager.isEmpty {
                        playlistManager.restoreFromStorage()
                    }
                }
                return
            }
            guard !isSecondaryWindow else { return }
            Task { @MainActor in
                if settings.proAutoScanOnLaunch {
                    await SilkMediaLibraryEngine.shared.rescanAutoSourcesOnLaunch()
                } else {
                    await SilkMediaLibraryEngine.shared.loadFromDatabase()
                }
                await SilkMediaLibraryEngine.shared.syncDueLiveSourcesOnLaunch()
            }
        }
        .onAppear {
            SilkProIconManager.syncApplicationIcon(isProActive: licenseEngine.isProActive)
            let preparedLaunch = PlayerWindowManager.shared.consumePreparedWindowLaunch(for: sessionId)
            registerSession()
            setupHooks()
            if let prepared = preparedLaunch, !prepared.initialFiles.isEmpty {
                applyExpandedExternalPaths(
                    prepared.initialFiles,
                    preferredPlayPath: prepared.preferredPlayPath,
                    didExpandSeries: prepared.didExpandSeries
                )
            } else if case .playing(let url) = navigationModel.state, player.currentFilePath == nil {
                startPlayback(path: url.path, startTime: AppSettings.shared.getSavedPosition(for: url.path), autoPlay: true)
            } else {
                checkPendingFiles()
            }
            if !isSecondaryWindow && licenseEngine.isProActive {
                Task { @MainActor in
                    if settings.proAutoScanOnLaunch {
                        await SilkMediaLibraryEngine.shared.rescanAutoSourcesOnLaunch()
                    } else {
                        await SilkMediaLibraryEngine.shared.loadFromDatabase()
                    }
                    await SilkMediaLibraryEngine.shared.syncDueLiveSourcesOnLaunch()
                }
            }
        }
        .onDisappear {
            if isDiscardedDuplicateWindow {
                PlayerWindowManager.shared.unregisterSession(id: sessionId)
                player.destroy()
                return
            }
            if !player.isLiveStream, let currentPath = player.currentFilePath, player.currentTime > 0 {
                AppSettings.shared.savePosition(for: currentPath, position: player.currentTime, duration: player.duration)
            }
            if !isSecondaryWindow && !isPlayingEphemeralExternalMedia {
                playlistManager.saveToStorage()
            }
            if PlayerWindowManager.shared.sessions.count <= 1 {
                PlayerWindowManager.shared.closeSettings()
            }
            unregisterSession()
        }
        .onOpenURL { url in
            if url.isFileURL {
                PlayerWindowManager.shared.handleSystemOpenFiles([url.path])
            } else if SilkProLicenseEngine.shared.isProActive,
                      let scheme = url.scheme?.lowercased(),
                      MediaFileClassifier.supportedNetworkStreamSchemes.contains(scheme) {
                openNetworkStream(url: url, userAgent: nil, referer: nil)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard !providers.isEmpty else { return false }
            Task { @MainActor in
                var collectedURLs: [URL] = []
                for provider in providers {
                    let url: URL? = await withCheckedContinuation { continuation in
                        _ = provider.loadObject(ofClass: URL.self) { url, _ in
                            continuation.resume(returning: url)
                        }
                    }
                    if let url = url {
                        collectedURLs.append(url)
                    }
                }
                let paths = collectedURLs.map(\.path)
                guard !paths.isEmpty else { return }
                self.openExternalPaths(paths)
            }
            return true
        }
    }

    // MARK: - Playback Controls & Routing
    private func stopPlayback() {
        if player.isFullscreen, let w = player.hostWindow, w.styleMask.contains(.fullScreen) {
            player.toggleFullscreen()
        }
        inFlightResolveTask?.cancel()
        inFlightResolveTask = nil
        resolvingTargetPath = nil
        playRequestGeneration &+= 1
        liveOpenTask?.cancel()
        liveOpenTask = nil
        liveFailoverCoordinator.cancelActiveFailover()
        var didRecordStopProgress = false
        if !player.isLiveStream, let currentPath = player.currentFilePath, player.currentTime > 0 {
            let stopPos = player.currentTime
            let stopDur = player.duration
            AppSettings.shared.recordPlaybackProgress(
                path: currentPath,
                current: stopPos,
                duration: stopDur,
                isPlaying: false,
                force: true
            )
            didRecordStopProgress = true
            libraryEngine.reportMediaServerPlaybackEvent(
                path: currentPath,
                event: .stopped,
                positionSeconds: stopPos,
                isPaused: false
            )
        }
        player.isPlaylistDrawerVisible = false
        player.isInspectorVisible = false

        // Secondary window acts as a dedicated temporary player: closing playback closes the secondary window cleanly.
        if isSecondaryWindow {
            player.stop(resetUI: true, preserveAudioMode: false, recordProgress: !didRecordStopProgress)
            playlistManager.clear()
            navigationModel.state = .idle
            player.hostWindow?.close()
            return
        }

        PlayerWindowManager.shared.closeSettings()
        if !isSecondaryWindow && (player.isAudioOnly || playlistManager.playbackCategory == .audio) {
            SilkMusicPlayerHost.persistSnapshot(player: player, playlist: playlistManager)
        }
        player.stop(resetUI: true, preserveAudioMode: false, recordProgress: !didRecordStopProgress)
        let wasEphemeralExternal = isPlayingEphemeralExternalMedia
        let restoreDetailPath = wasEphemeralExternal ? interruptedLibraryDetailPath : nil
        isPlayingEphemeralExternalMedia = false
        interruptedLibraryDetailPath = nil
        activeLibraryRecordPath = nil

        if isProLibraryActive {
            playlistManager.clear()
            playlistManager.isPersistenceEnabled = true
            if wasEphemeralExternal {
                if let restoreDetailPath {
                    libraryEngine.activeDetailPath = restoreDetailPath
                }
            }
        } else {
            playlistManager.isPersistenceEnabled = true
            playlistManager.saveToStorage()
        }

        Task { @MainActor in
            await SilkMediaLibraryEngine.shared.reclaimMemory(clearPosterCache: false)
        }
        withAnimation(.easeInOut(duration: 0.22)) {
            navigationModel.state = .idle
            isLibraryDetailActive = (isProLibraryActive && libraryEngine.activeDetailPath != nil)
        }
    }

    public func openNetworkStream(url: URL, userAgent: String?, referer: String?) {
        guard SilkProLicenseEngine.shared.isProActive else {
            PlayerWindowManager.shared.openNetworkStream()
            return
        }
        if !isPlaying,
           let w = player.hostWindow,
           !w.styleMask.contains(.fullScreen) {
            libraryWindowFrame = w.frame
        }
        if !isSecondaryWindow && isProLibraryActive {
            if isPlaying, !player.isLiveStream, let currentPath = player.currentFilePath, player.currentTime > 0 {
                AppSettings.shared.recordPlaybackProgress(
                    path: currentPath,
                    current: player.currentTime,
                    duration: player.duration,
                    isPlaying: false,
                    force: true
                )
            }
            if !isPlayingEphemeralExternalMedia {
                interruptedLibraryDetailPath = libraryEngine.activeDetailPath ?? activeLibraryRecordPath
            }
            isPlayingEphemeralExternalMedia = true
            libraryEngine.activeDetailPath = nil
        }

        let item = PlaylistItem(path: url.absoluteString, title: url.host ?? url.lastPathComponent, duration: 0.0)
        playlistManager.isPersistenceEnabled = false
        playlistManager.setPlaylist(playlistItems: [item], startingIndex: 0)
        if !isPlaying {
            navigationModel.state = .playing(url: url)
        } else {
            withAnimation(appSpringAnimation) {
                navigationModel.state = .playing(url: url)
            }
        }
        let streamOptions = SilkStreamOpenOptions(
            userAgent: userAgent,
            referer: referer,
            customHeaders: [:],
            isLiveHint: false
        )
        player.loadMediaWithCrossfade(
            path: url.absoluteString,
            startTime: 0.0,
            autoPlay: true,
            streamOptions: streamOptions
        )
    }

    private func playLiveChannel(
        _ channel: SilkLiveChannel,
        preferredStream: SilkLiveStreamRoute?,
        contextChannels: [SilkLiveChannel]
    ) {
        guard SilkProLicenseEngine.shared.isProActive else {
            PlayerWindowManager.shared.openNetworkStream()
            return
        }
        let ordered = channel.orderedStreamsForPlayback(preferredStreamId: preferredStream?.id)
        guard let targetStream = ordered.first else { return }

        if !isPlaying,
           let w = player.hostWindow,
           !w.styleMask.contains(.fullScreen) {
            libraryWindowFrame = w.frame
        }
        if !isSecondaryWindow && isProLibraryActive {
            if isPlaying, !player.isLiveStream, let currentPath = player.currentFilePath, player.currentTime > 0 {
                AppSettings.shared.recordPlaybackProgress(
                    path: currentPath,
                    current: player.currentTime,
                    duration: player.duration,
                    isPlaying: false,
                    force: true
                )
            }
            if !isPlayingEphemeralExternalMedia {
                interruptedLibraryDetailPath = libraryEngine.activeDetailPath ?? activeLibraryRecordPath
            }
            isPlayingEphemeralExternalMedia = true
            libraryEngine.activeDetailPath = nil
        }

        let queueChannels = contextChannels.isEmpty ? [channel] : contextChannels
        var queueItems: [PlaylistItem] = []
        var startIndex = 0
        for ch in queueChannels {
            let routeURL: String
            if ch.id == channel.id {
                routeURL = targetStream.url
            } else if let first = ch.orderedStreamsForPlayback().first {
                routeURL = first.url
            } else {
                continue
            }
            if ch.id == channel.id {
                startIndex = queueItems.count
            }
            queueItems.append(PlaylistItem(path: routeURL, title: ch.name, duration: 0.0))
        }
        if queueItems.isEmpty {
            queueItems = [PlaylistItem(path: targetStream.url, title: channel.name, duration: 0.0)]
            startIndex = 0
        }

        playlistManager.isPersistenceEnabled = false
        playlistManager.setPlaylist(playlistItems: queueItems, startingIndex: startIndex)

        player.cancelPendingLiveSwitch()
        liveOpenTask?.cancel()
        liveFailoverCoordinator.cancelActiveFailover()

        player.setLivePlaybackContext(
            channel: channel,
            stream: targetStream,
            contextChannels: queueChannels
        )
        player.prepareForLiveChannelOpen(
            channel: channel,
            initialStream: targetStream,
            freezeTailFrame: isPlaying
        )

        let targetURL = URL(string: targetStream.url) ?? URL(fileURLWithPath: targetStream.url)
        if !isPlaying {
            navigationModel.state = .playing(url: targetURL)
        } else {
            withAnimation(appSpringAnimation) {
                navigationModel.state = .playing(url: targetURL)
            }
        }
        let expectedToken = player.liveSwitchGenerationToken
        liveOpenTask = Task { @MainActor in
            await runLiveChannelFailover(
                channel: channel,
                preferredStream: preferredStream,
                expectedToken: expectedToken
            )
        }
    }

    private func runLiveChannelFailover(
        channel: SilkLiveChannel,
        preferredStream: SilkLiveStreamRoute?,
        deprioritizedStreamId: String? = nil,
        expectedToken: Int
    ) async {
        let source = libraryEngine.liveSources.first(where: { $0.id == channel.sourceId })
        let effectivePreferredId = (deprioritizedStreamId != nil && preferredStream?.id == deprioritizedStreamId)
            ? nil
            : preferredStream?.id
        let result = await liveFailoverCoordinator.attemptOpen(
            channel: channel,
            sourceDefaultUserAgent: source?.defaultUserAgent,
            sourceDefaultReferer: source?.defaultReferer,
            preferredStreamId: effectivePreferredId,
            deprioritizedStreamId: deprioritizedStreamId,
            attemptTimeout: SilkLiveFailoverCoordinator.defaultAttemptTimeout,
            onAttemptResult: { ch, route, outcome in
                switch outcome {
                case .succeeded(let latencyMs):
                    await libraryEngine.recordLiveStreamAttemptResult(
                        channelId: ch.id,
                        streamId: route.id,
                        health: .ok,
                        latencyMs: latencyMs
                    )
                case .timeout:
                    await libraryEngine.recordLiveStreamAttemptResult(
                        channelId: ch.id,
                        streamId: route.id,
                        health: .timeout
                    )
                case .failed:
                    await libraryEngine.recordLiveStreamAttemptResult(
                        channelId: ch.id,
                        streamId: route.id,
                        health: .failed
                    )
                case .cancelled:
                    break
                @unknown default:
                    break
                }
            },
            opener: { route, options in
                guard player.liveSwitchGenerationToken == expectedToken, !Task.isCancelled else {
                    return .cancelled
                }
                return await player.openLiveRouteForFailover(
                    channel: channel,
                    route: route,
                    streamOptions: options,
                    attemptTimeout: SilkLiveFailoverCoordinator.defaultAttemptTimeout,
                    expectedToken: expectedToken
                )
            }
        )

        guard player.liveSwitchGenerationToken == expectedToken, !Task.isCancelled else {
            return
        }

        switch result {
        case .succeeded(let updatedChannel, let chosenStream, let notice, _):
            player.applyLiveFailoverSuccess(
                channel: updatedChannel,
                stream: chosenStream,
                notice: notice,
                expectedToken: expectedToken
            )
        case .allFailed(_, let attempts):
            let detail = attempts.compactMap { log -> String? in
                switch log.outcome {
                case .failed(let reason):
                    let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
                    return trimmed.isEmpty ? nil : trimmed
                case .timeout:
                    return L10n.localized("silk.app.ui.connection_timed_out", defaultValue: "Connection timed out")
                case .succeeded, .cancelled:
                    return nil
                @unknown default:
                    return nil
                }
            }.first
            player.applyLiveFailoverAllFailed(channel: channel, expectedToken: expectedToken, reason: detail)
        case .cancelled:
            break
        @unknown default:
            break
        }
    }

    private func startPlayback(
        path: String,
        startTime: Double = 0.0,
        autoPlay: Bool? = nil,
        streamOptions: SilkStreamOpenOptions = SilkStreamOpenOptions(),
        titleOverride: String? = nil
    ) {
        if !isPlaying,
           let w = player.hostWindow,
           !w.styleMask.contains(.fullScreen) {
            libraryWindowFrame = w.frame
        }
        let url: URL
        if path.contains("://"), let remote = URL(string: path) {
            url = remote
        } else {
            url = URL(fileURLWithPath: path)
        }
        let cat = PlaylistManager.category(for: url)
        playlistManager.applyPlaybackCategory(cat)
        if !isPlaying {
            navigationModel.state = .playing(url: url)
        } else {
            withAnimation(appSpringAnimation) {
                navigationModel.state = .playing(url: url)
            }
        }
        player.loadMediaWithCrossfade(path: path, startTime: startTime, autoPlay: autoPlay, streamOptions: streamOptions, titleOverride: titleOverride)
        if cat == .audio && !isSecondaryWindow {
            SilkMusicPlayerHost.persistSnapshot(
                player: player,
                playlist: playlistManager,
                activePathOverride: path,
                positionOverride: startTime
            )
        }
    }

    private func handlePlaybackStateChange(wasPlaying: Bool, isNowPlaying: Bool) {
        updateAppTrafficLights()
        if isNowPlaying {
            isLeftSourceDrawerVisible = false
            if !wasPlaying {
                Task {
                    await libraryEngine.reclaimMemory(clearPosterCache: false)
                }
            }
            player.hostWindow?.isMovableByWindowBackground = false
            player.hostWindow?.isOpaque = false
            player.hostWindow?.backgroundColor = .clear
            if !player.isFullscreen {
                player.applyContentAspectRatioLock()
                if !AppSettings.shared.autoResizeWindow,
                   !player.isAudioOnly,
                   let savedPlayerFrame = playerWindowFrame,
                   let w = player.hostWindow,
                   !w.styleMask.contains(.fullScreen) {
                    let screenFrame = (w.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
                    let minSize = w.minSize
                    let targetW = max(minSize.width, min(screenFrame.width, savedPlayerFrame.width))
                    let targetH = max(minSize.height, min(screenFrame.height, savedPlayerFrame.height))
                    let targetX = max(screenFrame.minX, min(screenFrame.maxX - targetW, savedPlayerFrame.origin.x))
                    let targetY = max(screenFrame.minY, min(screenFrame.maxY - targetH, savedPlayerFrame.origin.y))
                    let targetFrame = NSRect(x: targetX, y: targetY, width: targetW, height: targetH)
                    let curFrame = w.frame
                    if abs(curFrame.width - targetFrame.width) > 0.5 ||
                       abs(curFrame.height - targetFrame.height) > 0.5 ||
                       abs(curFrame.origin.x - targetFrame.origin.x) > 0.5 ||
                       abs(curFrame.origin.y - targetFrame.origin.y) > 0.5 {
                        w.setFrame(targetFrame, display: true, animate: false)
                    }
                    player.hasAppliedInitialWindowSize = true
                }
            }
        } else {
            if wasPlaying,
               let w = player.hostWindow,
               !w.styleMask.contains(.fullScreen),
               !player.isFullscreen,
               !player.isProMusicModeActive {
                playerWindowFrame = w.frame
            }
            player.hostWindow?.isMovableByWindowBackground = false
            player.hostWindow?.isOpaque = false
            player.hostWindow?.backgroundColor = .clear
            player.hostWindow?.contentAspectRatio = .zero
            player.hostWindow?.aspectRatio = .zero
            player.hostWindow?.resizeIncrements = NSSize(width: 1, height: 1)
            player.hostWindow?.contentResizeIncrements = NSSize(width: 1, height: 1)
            let emptyMin = isProLibraryActive ? NSSize(width: 720, height: 460) : NSSize(width: 640, height: 360)
            if let w = player.hostWindow, !w.styleMask.contains(.fullScreen), !player.isFullscreen {
                (w.delegate as? PlayerWindowDelegate)?.resetInteractiveModeToNormal()
                player.restoreStandardWindowChrome(on: w)
                let screen = w.screen ?? NSScreen.main
                let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)

                let defaultIdleSize = NSSize(width: 960, height: 540)
                let targetFrame: NSRect
                if let savedLibraryFrame = libraryWindowFrame {
                    let targetW = max(emptyMin.width, min(screenFrame.width, savedLibraryFrame.width))
                    let targetH = max(emptyMin.height, min(screenFrame.height, savedLibraryFrame.height))
                    let targetX = max(screenFrame.minX, min(screenFrame.maxX - targetW, savedLibraryFrame.origin.x))
                    let targetY = max(screenFrame.minY, min(screenFrame.maxY - targetH, savedLibraryFrame.origin.y))
                    targetFrame = NSRect(x: targetX, y: targetY, width: targetW, height: targetH)
                } else {
                    let currentFrame = w.frame
                    let targetW: CGFloat
                    let targetH: CGFloat
                    let targetX: CGFloat
                    let targetY: CGFloat

                    // ISSUE-022: If closing after playing a portrait/vertical video (width < height)
                    // or unusually narrow window, reset back to standard 960x540 landscape frame.
                    if currentFrame.width < currentFrame.height || currentFrame.width < 720 {
                        targetW = min(defaultIdleSize.width, screenFrame.width)
                        targetH = min(defaultIdleSize.height, screenFrame.height)
                        let centerX = currentFrame.midX
                        let centerY = currentFrame.midY
                        let candidateX = centerX - (targetW / 2)
                        let candidateY = centerY - (targetH / 2)
                        targetX = max(screenFrame.minX, min(screenFrame.maxX - targetW, candidateX))
                        targetY = max(screenFrame.minY, min(screenFrame.maxY - targetH, candidateY))
                    } else {
                        targetW = max(currentFrame.width, emptyMin.width)
                        targetH = max(currentFrame.height, emptyMin.height)
                        let rawY = currentFrame.origin.y - (targetH - currentFrame.height)
                        let rawX = currentFrame.origin.x
                        targetX = max(screenFrame.minX, min(screenFrame.maxX - targetW, rawX))
                        targetY = max(screenFrame.minY, min(screenFrame.maxY - targetH, rawY))
                    }
                    targetFrame = NSRect(x: targetX, y: targetY, width: targetW, height: targetH)
                }

                w.minSize = NSSize(width: 100, height: 100)
                w.contentMinSize = w.minSize
                w.setFrame(targetFrame, display: true, animate: false)
                w.minSize = emptyMin
                w.contentMinSize = emptyMin
                w.maxSize = screenFrame.size
                w.contentMaxSize = screenFrame.size
                if let cv = w.contentView {
                    cv.autoresizingMask = [.width, .height]
                    if let superview = cv.superview {
                        cv.frame = superview.bounds
                    }
                    cv.needsLayout = true
                }
                w.layoutIfNeeded()
                DispatchQueue.main.async { [weak w] in
                    guard let w = w, let cv = w.contentView else { return }
                    cv.autoresizingMask = [.width, .height]
                    if let superview = cv.superview {
                        cv.frame = superview.bounds
                    }
                    cv.needsLayout = true
                    w.layoutIfNeeded()
                }
            }
        }
    }

    private func playLibraryRecord(_ target: SilkMediaLibraryRecord, queue: [SilkMediaLibraryRecord], forceFromBeginning: Bool) {
        let orderedQueue = queue.isEmpty ? [target] : queue
        let resolvedAudioBatch = SilkMusicPlayerHost.resolveAudioBatchTarget(
            defaultTarget: target,
            queue: orderedQueue,
            forceFromBeginning: forceFromBeginning,
            playbackMode: playlistManager.playbackMode,
            snapshot: isSecondaryWindow ? nil : AppSettings.shared.loadMusicModeSnapshot()
        )
        let effectiveTarget = resolvedAudioBatch.target
        let audioBatchResumeTime = resolvedAudioBatch.startTime

        // Ignore duplicate rapid double-click on the exact same item while it is still resolving/mounting
        if inFlightResolveTask != nil && resolvingTargetPath == effectiveTarget.path {
            return
        }

        inFlightResolveTask?.cancel()
        playRequestGeneration &+= 1
        let requestGen = playRequestGeneration
        resolvingTargetPath = effectiveTarget.path
        isPlayingEphemeralExternalMedia = false
        interruptedLibraryDetailPath = nil
        activeLibraryRecordPath = effectiveTarget.path
        if !isSecondaryWindow {
            playlistManager.isPersistenceEnabled = true
        }

        if !isPlaying,
           let w = player.hostWindow,
           !w.styleMask.contains(.fullScreen) {
            libraryWindowFrame = w.frame
        }

        inFlightResolveTask = Task { @MainActor in
            let resolveSuppressionKey = "Resolve-\(sessionId.uuidString)"
            SilkMediaLibraryEngine.shared.setBackgroundScanSuppressed(true, key: resolveSuppressionKey)
            defer {
                SilkMediaLibraryEngine.shared.setBackgroundScanSuppressed(false, key: resolveSuppressionKey)
                if requestGen == playRequestGeneration {
                    inFlightResolveTask = nil
                    resolvingTargetPath = nil
                }
            }

            let resolvedURL = await SilkMediaLibraryEngine.shared.resolvePlayableURL(for: effectiveTarget.path)
            guard !Task.isCancelled, requestGen == playRequestGeneration else { return }

            guard let resolvedURL else {
                libraryPlaybackErrorMessage = L10n.localizedFormat(
                    "silk.app.fmt.media_unreadable_detail",
                    defaultFormat: "The media file could not be accessed. Please verify the shared drive connection or folder permissions.\n\n%@",
                    effectiveTarget.title
                )
                return
            }

            let effectivePath = resolvedURL.isFileURL ? resolvedURL.path : resolvedURL.absoluteString
            let playlistItems = Self.remappedPlaylistItems(
                from: orderedQueue,
                originalTargetPath: effectiveTarget.path,
                resolvedTargetPath: effectivePath
            )
            let startIndex = playlistItems.firstIndex(where: { $0.path == effectivePath })
                ?? orderedQueue.firstIndex(where: { $0.path == effectiveTarget.path })
                ?? 0

            playlistManager.setPlaylist(playlistItems: playlistItems, startingIndex: startIndex)

            let resumeTime: Double
            if forceFromBeginning {
                resumeTime = 0.0
                AppSettings.shared.savePosition(for: effectivePath, position: 0.0, duration: 0)
            } else if effectiveTarget.kind == .audio {
                resumeTime = audioBatchResumeTime
            } else if effectiveTarget.watchState == .inProgress && effectiveTarget.positionSeconds >= 1.0 {
                resumeTime = effectiveTarget.positionSeconds
            } else {
                resumeTime = AppSettings.shared.getSavedPosition(for: effectivePath)
            }
            let streamOptions: SilkStreamOpenOptions
            if resolvedURL.isFileURL {
                streamOptions = SilkStreamOpenOptions()
            } else {
                streamOptions = await SilkMediaLibraryEngine.shared.resolveStreamOptions(for: effectivePath)
            }
            guard !Task.isCancelled, requestGen == playRequestGeneration else { return }
            startPlayback(
                path: effectivePath,
                startTime: resumeTime,
                autoPlay: true,
                streamOptions: streamOptions,
                titleOverride: resolvedURL.isFileURL ? nil : effectiveTarget.title
            )
        }
    }

    private static func remappedPlaylistItems(
        from queue: [SilkMediaLibraryRecord],
        originalTargetPath: String,
        resolvedTargetPath: String
    ) -> [PlaylistItem] {
        guard originalTargetPath != resolvedTargetPath else {
            return queue.map { PlaylistItem(path: $0.path, title: $0.title, duration: $0.durationSeconds) }
        }
        let origParts = originalTargetPath.split(separator: "/", omittingEmptySubsequences: false)
        let resParts = resolvedTargetPath.split(separator: "/", omittingEmptySubsequences: false)
        var commonTailCount = 0
        while commonTailCount < origParts.count && commonTailCount < resParts.count {
            let o = origParts[origParts.count - 1 - commonTailCount]
            let r = resParts[resParts.count - 1 - commonTailCount]
            if o != r { break }
            commonTailCount += 1
        }
        guard commonTailCount > 0 else {
            return queue.map { record in
                let p = (record.path == originalTargetPath) ? resolvedTargetPath : record.path
                return PlaylistItem(path: p, title: record.title, duration: record.durationSeconds)
            }
        }
        let oldPrefixParts = origParts.dropLast(commonTailCount)
        let newPrefixParts = resParts.dropLast(commonTailCount)
        let oldPrefix = oldPrefixParts.joined(separator: "/")
        let newPrefix = newPrefixParts.joined(separator: "/")
        guard !oldPrefix.isEmpty, oldPrefix != newPrefix else {
            return queue.map { PlaylistItem(path: $0.path, title: $0.title, duration: $0.durationSeconds) }
        }
        return queue.map { record in
            let remappedPath: String
            if record.path == originalTargetPath {
                remappedPath = resolvedTargetPath
            } else if record.path.hasPrefix(oldPrefix + "/") {
                remappedPath = newPrefix + String(record.path.dropFirst(oldPrefix.count))
            } else {
                remappedPath = record.path
            }
            return PlaylistItem(path: remappedPath, title: record.title, duration: record.durationSeconds)
        }
    }

    private func playPlaylistItem(_ item: PlaylistItem, forceStartFromBeginning: Bool = false) {
        inFlightResolveTask?.cancel()
        inFlightResolveTask = nil
        resolvingTargetPath = nil
        playRequestGeneration &+= 1
        let requestGen = playRequestGeneration

        playlistManager.selectItem(item)
        let resumeTime = forceStartFromBeginning ? 0.0 : AppSettings.shared.getSavedPosition(for: item.path)
        if item.path.contains("://") {
            resolvingTargetPath = item.path
            inFlightResolveTask = Task { @MainActor in
                defer {
                    if requestGen == playRequestGeneration {
                        inFlightResolveTask = nil
                        resolvingTargetPath = nil
                    }
                }
                let streamOptions = await SilkMediaLibraryEngine.shared.resolveStreamOptions(for: item.path)
                guard !Task.isCancelled, requestGen == playRequestGeneration else { return }
                startPlayback(
                    path: item.path,
                    startTime: resumeTime,
                    autoPlay: true,
                    streamOptions: streamOptions,
                    titleOverride: MediaFileClassifier.isNetworkStreamPath(item.path) ? item.title : nil
                )
            }
        } else {
            startPlayback(path: item.path, startTime: resumeTime, autoPlay: true)
        }
    }

    private func playNext() {
        if player.hasLiveChannelContext {
            player.switchLiveChannel(delta: 1)
            return
        }
        guard let nextItem = playlistManager.moveToNext() else { return }
        playPlaylistItem(nextItem)
    }

    private func playPrevious() {
        if player.hasLiveChannelContext {
            player.switchLiveChannel(delta: -1)
            return
        }
        let (action, targetItem) = playlistManager.determinePreviousAction(currentTime: player.currentTime)
        if action == "rewind" {
            player.seek(to: 0.0)
            player.play()
        } else if let prevItem = targetItem {
            playPlaylistItem(prevItem)
        } else {
            player.seek(to: 0.0)
            player.play()
        }
    }

    private func handlePlaybackEndedNaturally() {
        if !player.isLiveStream, let currentPath = player.currentFilePath {
            let endPos = player.duration > 0 ? player.duration : player.currentTime
            if endPos > 0 {
                libraryEngine.reportMediaServerPlaybackEvent(
                    path: currentPath,
                    event: .stopped,
                    positionSeconds: endPos,
                    isPaused: false
                )
            }
        }
        guard settings.autoPlayNextItem else {
            player.pause()
            return
        }

        guard let nextItem = playlistManager.handleNaturalEOF() else {
            player.pause()
            return
        }
        playPlaylistItem(nextItem, forceStartFromBeginning: true)
    }

    // MARK: - Session & Player Hooks
    private func setupHooks() {
        player.onProgressUpdate = { [weak player] path, current, duration in
            AppSettings.shared.recordPlaybackProgress(
                path: path,
                current: current,
                duration: duration,
                isPlaying: player?.isPlaying ?? false
            )
        }
        player.onEscapePressed = {
            stopPlayback()
        }
        player.onPlaybackEndedNaturally = {
            guard isPlaying else { return }
            handlePlaybackEndedNaturally()
        }
        player.onNextTrackRequested = {
            if player.hasLiveChannelContext {
                player.switchLiveChannel(delta: 1)
                return
            }
            guard isPlaying else { return }
            guard playlistManager.hasNext else { return }
            playNext()
        }
        player.onPreviousTrackRequested = {
            if player.hasLiveChannelContext {
                player.switchLiveChannel(delta: -1)
                return
            }
            guard isPlaying else { return }
            playPrevious()
        }
        player.onCancelLiveFailover = { [self] in
            self.liveOpenTask?.cancel()
            self.liveOpenTask = nil
            self.liveFailoverCoordinator.cancelActiveFailover()
        }
        player.onLiveStreamMidPlaybackFailed = { [self] ch, failedStream in
            Task { @MainActor in
                await self.libraryEngine.recordLiveStreamAttemptResult(
                    channelId: ch.id,
                    streamId: failedStream.id,
                    health: .failed,
                    markAsWatched: false
                )
            }
        }
        player.onSwitchLiveChannel = { [self] channel, preferredStream, token in
            guard self.player.liveSwitchGenerationToken == token else { return }
            let deprioritizedId = self.player.consumeDeprioritizedLiveStreamId()
            self.liveOpenTask?.cancel()
            self.liveFailoverCoordinator.cancelActiveFailover()
            self.liveOpenTask = Task { @MainActor in
                await self.runLiveChannelFailover(
                    channel: channel,
                    preferredStream: preferredStream,
                    deprioritizedStreamId: deprioritizedId,
                    expectedToken: token
                )
            }
        }
        player.onFileLoadedFromDrop = { [self] path in
            self.openExternalPaths([path])
        }
        player.onFilesDropped = { [self] paths in
            self.openExternalPaths(paths)
        }
        player.onPlayRequestedWhenIdle = { [self] in
            if self.player.hasLiveChannelContext, let channel = self.player.currentLiveChannel {
                self.playLiveChannel(
                    channel,
                    preferredStream: self.player.currentLiveStream,
                    contextChannels: self.player.liveChannelsContext
                )
                return
            }
            guard !self.playlistManager.isEmpty else { return }
            let item = self.playlistManager.currentItem ?? self.playlistManager.items[0]
            self.playPlaylistItem(item)
        }
    }

    public func openExternalPath(_ path: String) {
        openExternalPaths([path])
    }

    public func openExternalPaths(_ paths: [String]) {
        let expansion = PlayerWindowManager.expandImportPaths(paths)
        applyExpandedExternalPaths(
            expansion.paths,
            preferredPlayPath: expansion.preferredPlayPath,
            didExpandSeries: expansion.didExpandSeries
        )
    }

    private func applyExpandedExternalPaths(_ expanded: [String], preferredPlayPath: String?, didExpandSeries: Bool) {
        guard !expanded.isEmpty else { return }

        var newItems: [PlaylistItem] = []
        for p in expanded {
            let url = URL(fileURLWithPath: p)
            let title = url.deletingPathExtension().lastPathComponent
            let size = (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? Int64) ?? 0
            let item = MediaItem(path: p, title: title, fileSize: size)
            newItems.append(PlaylistItem(from: item))
        }

        guard !newItems.isEmpty else { return }

        self.inFlightResolveTask?.cancel()
        self.inFlightResolveTask = nil
        self.resolvingTargetPath = nil
        self.playRequestGeneration &+= 1

        let targetStdPath = (preferredPlayPath ?? expanded.first).map {
            URL(fileURLWithPath: $0).standardizedFileURL.path
        }

        let isExternalNonLibrary = !self.isSecondaryWindow
            && self.isProLibraryActive
            && !expanded.allSatisfy { p in self.libraryEngine.items.contains(where: { $0.path == p }) }

        if isExternalNonLibrary {
            if self.isPlaying, let currentPath = self.player.currentFilePath, self.player.currentTime > 0 {
                AppSettings.shared.recordPlaybackProgress(
                    path: currentPath,
                    current: self.player.currentTime,
                    duration: self.player.duration,
                    isPlaying: false,
                    force: true
                )
            }
            if !self.isPlayingEphemeralExternalMedia {
                self.interruptedLibraryDetailPath = self.libraryEngine.activeDetailPath ?? self.activeLibraryRecordPath
            }
            self.isPlayingEphemeralExternalMedia = true
            self.libraryEngine.activeDetailPath = nil
            self.playlistManager.isPersistenceEnabled = false
            let startIdx = newItems.firstIndex(where: {
                URL(fileURLWithPath: $0.path).standardizedFileURL.path == targetStdPath
            }) ?? 0
            self.playlistManager.setPlaylist(playlistItems: newItems, startingIndex: startIdx)
            self.playPlaylistItem(newItems[startIdx])
        } else {
            if !self.isSecondaryWindow {
                self.playlistManager.isPersistenceEnabled = true
            }
            let wasEmpty = self.playlistManager.isEmpty
            self.playlistManager.appendItems(
                newItems,
                deduplicatingPaths: didExpandSeries,
                sortVideoNaturally: didExpandSeries
            )
            let preferredItem: PlaylistItem? = targetStdPath.flatMap { stdTarget in
                self.playlistManager.items.first(where: {
                    URL(fileURLWithPath: $0.path).standardizedFileURL.path == stdTarget
                }) ?? newItems.first(where: {
                    URL(fileURLWithPath: $0.path).standardizedFileURL.path == stdTarget
                })
            }
            let itemToPlay: PlaylistItem?
            if let preferredItem, preferredPlayPath != nil {
                itemToPlay = preferredItem
            } else if wasEmpty && self.playlistManager.playbackMode == .shuffle {
                itemToPlay = self.playlistManager.currentItem ?? newItems.first
            } else {
                itemToPlay = preferredItem ?? newItems.first
            }
            if let target = itemToPlay {
                self.playPlaylistItem(target)
            }
        }
    }

    public func appendPlaylistPaths(_ paths: [String]) {
        DispatchQueue.global(qos: .userInitiated).async {
            let expansion = PlayerWindowManager.expandImportPaths(paths)
            guard !expansion.paths.isEmpty else { return }

            var newItems: [PlaylistItem] = []
            for p in expansion.paths {
                let url = URL(fileURLWithPath: p)
                let title = url.deletingPathExtension().lastPathComponent
                let size = (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? Int64) ?? 0
                let item = MediaItem(path: p, title: title, fileSize: size)
                newItems.append(PlaylistItem(from: item))
            }

            guard !newItems.isEmpty else { return }

            Task { @MainActor in
                self.playlistManager.appendItems(
                    newItems,
                    deduplicatingPaths: expansion.didExpandSeries,
                    sortVideoNaturally: expansion.didExpandSeries
                )
            }
        }
    }

    private func registerSession() {
        let session = PlayerWindowSession(
            id: sessionId,
            window: player.hostWindow,
            player: player,
            isLoadedProvider: { [weak player] in
                guard let player = player else { return false }
                return player.isLoaded || player.playbackState == .loading
            }
        )
        session.isSecondaryWindow = isSecondaryWindow
        session.closePlaybackHandler = { [self] in
            self.stopPlayback()
        }
        session.playPreviousHandler = { [self] in
            self.playPrevious()
        }
        session.playNextHandler = { [self] in
            self.playNext()
        }
        session.openFilePickerHandler = { [self] in
            self.openSingleFile()
        }
        session.openNetworkStreamHandler = { [self] in
            if SilkProLicenseEngine.shared.isProActive {
                self.isNetworkStreamSheetPresented = true
            } else {
                PlayerWindowManager.shared.openNetworkStream()
            }
        }
        session.onKeyDownHandler = { [weak player] event in
            player?.handleKeyDown(event: event)
        }
        session.onFullScreenChangedHandler = { [weak player] isFS in
            player?.setFullscreenState(isFS)
            if isFS {
                player?.isPlaylistDrawerVisible = false
            }
        }
        session.openPathHandler = { [self] path in
            self.openExternalPath(path)
        }
        session.openPathsHandler = { [self] paths, preferredPlayPath, didExpandSeries in
            self.applyExpandedExternalPaths(
                paths,
                preferredPlayPath: preferredPlayPath,
                didExpandSeries: didExpandSeries
            )
        }
        session.appendPlaylistHandler = { [self] paths in
            self.appendPlaylistPaths(paths)
        }
        session.isSecondaryWindow = isSecondaryWindow
        session.playlist = playlistManager
        PlayerWindowManager.shared.registerSession(session)
    }

    private func unregisterSession() {
        PlayerWindowManager.shared.unregisterSession(id: sessionId)
        player.destroy()
        navigationModel.state = .idle
        if PlayerWindowManager.shared.sessions.isEmpty {
            Task {
                await libraryEngine.reclaimMemory(clearPosterCache: true)
            }
        }
    }

    private func handleWindowAcquired(_ window: NSWindow) {
        if AppSettings.shared.windowMode == .singleWindow {
            // Check if another window session already exists with an attached window
            if let existing = PlayerWindowManager.shared.sessions.first(where: { $0.id != sessionId && $0.window != nil }) {
                let orphanedLaunch = PlayerWindowManager.shared.consumePreparedWindowLaunch(for: sessionId)
                var orphanedPending = PlayerWindowManager.shared.dequeuePendingFiles()
                if !AppDelegate.pendingFiles.isEmpty {
                    orphanedPending.append(contentsOf: AppDelegate.pendingFiles)
                    AppDelegate.pendingFiles.removeAll()
                }
                window.orderOut(nil)
                PlayerWindowManager.shared.unregisterSession(id: sessionId)
                DispatchQueue.main.async {
                    self.isDiscardedDuplicateWindow = true
                    window.close()
                    if let launch = orphanedLaunch, !launch.initialFiles.isEmpty {
                        existing.openPaths(
                            launch.initialFiles,
                            preferredPlayPath: launch.preferredPlayPath,
                            didExpandSeries: launch.didExpandSeries
                        )
                    } else if !orphanedPending.isEmpty {
                        let expansion = PlayerWindowManager.expandImportPaths(orphanedPending)
                        if !expansion.paths.isEmpty {
                            existing.openPaths(
                                expansion.paths,
                                preferredPlayPath: expansion.preferredPlayPath,
                                didExpandSeries: expansion.didExpandSeries
                            )
                        }
                    }
                    if !PlayerWindowManager.isRunningTests {
                        existing.window?.makeKeyAndOrderFront(nil)
                        NSApp?.activate(ignoringOtherApps: true)
                    }
                }
                return
            }
        } else {
            // Enforce strict maxConcurrentWindows (2) cap in Dual-Window mode (do NOT reject user-requested Cmd+N when primary is idle).
            let attachedOthers = PlayerWindowManager.shared.sessions.filter { $0.id != sessionId && $0.window != nil }
            if attachedOthers.count >= PlayerWindowManager.maxConcurrentWindows {
                let orphanedLaunch = PlayerWindowManager.shared.consumePreparedWindowLaunch(for: sessionId)
                var orphanedPending = PlayerWindowManager.shared.dequeuePendingFiles()
                if !AppDelegate.pendingFiles.isEmpty {
                    orphanedPending.append(contentsOf: AppDelegate.pendingFiles)
                    AppDelegate.pendingFiles.removeAll()
                }
                window.orderOut(nil)
                PlayerWindowManager.shared.unregisterSession(id: sessionId)
                let reuseTarget = attachedOthers.dropFirst().first ?? attachedOthers.first
                DispatchQueue.main.async {
                    self.isDiscardedDuplicateWindow = true
                    window.close()
                    if let target = reuseTarget {
                        if let launch = orphanedLaunch, !launch.initialFiles.isEmpty {
                            target.openPaths(
                                launch.initialFiles,
                                preferredPlayPath: launch.preferredPlayPath,
                                didExpandSeries: launch.didExpandSeries
                            )
                        } else if !orphanedPending.isEmpty {
                            let expansion = PlayerWindowManager.expandImportPaths(orphanedPending)
                            if !expansion.paths.isEmpty {
                                target.openPaths(
                                    expansion.paths,
                                    preferredPlayPath: expansion.preferredPlayPath,
                                    didExpandSeries: expansion.didExpandSeries
                                )
                            }
                        }
                    }
                    if !PlayerWindowManager.isRunningTests {
                        reuseTarget?.window?.makeKeyAndOrderFront(nil)
                        NSApp?.activate(ignoringOtherApps: true)
                    }
                }
                return
            }
        }

        if let session = PlayerWindowManager.shared.session(for: sessionId) {
            session.window = window
            if session.windowDelegate == nil {
                let delegate = PlayerWindowDelegate(session: session, player: player)
                delegate.isMediaLibraryActiveProvider = { [self] in
                    !self.isPlaying && self.isProLibraryActive
                }
                session.windowDelegate = delegate
                window.delegate = delegate
            } else if window.delegate == nil {
                window.delegate = session.windowDelegate
            }
            (window.delegate as? PlayerWindowDelegate)?.isMediaLibraryActiveProvider = { [self] in
                !self.isPlaying && self.isProLibraryActive
            }
            if let zoomBtn = window.standardWindowButton(.zoomButton),
               let delegate = window.delegate as? PlayerWindowDelegate {
                zoomBtn.target = delegate
                zoomBtn.action = #selector(PlayerWindowDelegate.handleZoomButtonClick(_:))
            }
            _ = (window.delegate as? PlayerWindowDelegate)?.ensureHUDAttached(to: window)
        }
        player.hostWindow = window
        // Never allow SwiftUI's automatic NSWindow autosave/tilingState to override cold-launch sizing.
        window.isRestorable = false
        if !window.frameAutosaveName.isEmpty {
            let autosaveName = window.frameAutosaveName
            window.setFrameAutosaveName("")
            NSWindow.removeFrame(usingName: autosaveName)
        }
        SilkPlayerApp.purgeSavedWindowFrameAutosave()
        window.toolbar = nil
        window.titlebarSeparatorStyle = .none
        window.acceptsMouseMovedEvents = true
        if player.isAudioOnly {
            player.configureMusicModeChrome(on: window)
        } else {
            player.restoreStandardWindowChrome(on: window)
        }
        window.tabbingMode = .disallowed
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert([.resizable, .fullSizeContentView])
        window.isMovableByWindowBackground = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = AppSettings.shared.keepWindowOnTop ? .floating : .normal
        window.contentView?.wantsLayer = true
        window.contentView?.layer?.cornerRadius = player.isFullscreen ? 0.0 : 10.0
        window.contentView?.layer?.masksToBounds = true
        if isPlaying {
            if !player.isFullscreen {
                player.applyContentAspectRatioLock()
                if player.isAudioOnly {
                    player.applyAudioWindowGeometry(animated: false)
                } else if AppSettings.shared.autoResizeWindow {
                    player.applyAdaptiveWindowGeometry(animated: false)
                }
            }
        } else {
            let emptyMin = isProLibraryActive ? NSSize(width: 720, height: 460) : NSSize(width: 640, height: 360)
            let screenFrame = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
            window.minSize = emptyMin
            window.contentMinSize = emptyMin
            window.maxSize = screenFrame.size
            window.contentMaxSize = screenFrame.size
            window.contentAspectRatio = .zero
            window.aspectRatio = .zero
            window.resizeIncrements = NSSize(width: 1, height: 1)
            window.contentResizeIncrements = NSSize(width: 1, height: 1)

            if !Self.didCenterInitialColdLaunchWindow {
                Self.didCenterInitialColdLaunchWindow = true
                let defaultW: CGFloat = 960
                let defaultH: CGFloat = 540
                let defaultFrame = NSRect(
                    x: round(screenFrame.minX + (screenFrame.width - defaultW) / 2),
                    y: round(screenFrame.minY + (screenFrame.height - defaultH) / 2),
                    width: defaultW,
                    height: defaultH
                )
                let targetFrame: NSRect = {
                    guard isProLibraryActive,
                          let saved = PlayerWindowDelegate.loadSavedLibraryWindowFrame(for: screenFrame) else {
                        return defaultFrame
                    }
                    return saved
                }()
                window.setFrame(targetFrame, display: true, animate: false)
                // Re-apply after initial SwiftUI window presentation settles in case WindowGroup applies a cached frame/tile late.
                DispatchQueue.main.async { [weak window] in
                    guard let window = window,
                          !self.isPlaying,
                          !self.player.isAudioOnly,
                          !window.styleMask.contains(.fullScreen) else { return }
                    if abs(window.frame.width - targetFrame.width) > 1.0 || abs(window.frame.height - targetFrame.height) > 1.0 {
                        window.setFrame(targetFrame, display: true, animate: false)
                    }
                }
            }
        }
        player.updateTrafficLightsVisibility(animated: false)
    }

    private func updateAppTrafficLights() {
        if isPlaying {
            player.updateTrafficLightsVisibility()
        } else {
            showAllTrafficLights()
        }
    }

    private func showAllTrafficLights() {
        guard let window = player.hostWindow else { return }
        if window.styleMask.contains(.fullScreen) { return }
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for btnType in buttons {
            window.standardWindowButton(btnType)?.animator().alphaValue = 1.0
        }
    }

    private func checkPendingFiles() {
        let pending = PlayerWindowManager.shared.dequeuePendingFiles()
        if !pending.isEmpty {
            openExternalPaths(pending)
            return
        }

        if !AppDelegate.pendingFiles.isEmpty {
            let files = AppDelegate.pendingFiles
            AppDelegate.pendingFiles.removeAll()
            openExternalPaths(files)
            return
        }

        if isSecondaryWindow {
            return
        }

        // On cold launch with no pending files, enable persistence and restore playlist if empty
        playlistManager.isPersistenceEnabled = true
        if playlistManager.isEmpty {
            playlistManager.restoreFromStorage()
        }

        // Only auto-resume playback on initial launch of the first window
        if PlayerWindowManager.shared.sessions.count <= 1 && settings.autoResumeOnLaunch {
            let targetItem = playlistManager.currentItem ?? playlistManager.items.first
            if let current = targetItem,
               FileManager.default.fileExists(atPath: current.path) {
                let lastPos = AppSettings.shared.getSavedPosition(for: current.path)
                startPlayback(path: current.path, startTime: lastPos, autoPlay: false)
            } else if playlistManager.isEmpty,
                      let lastPath = UserDefaults.standard.string(forKey: "lastPlayedFilePath"),
                      FileManager.default.fileExists(atPath: lastPath) {
                let lastPos = UserDefaults.standard.double(forKey: "lastPlayedPosition")
                playlistManager.setSingleItem(path: lastPath)
                startPlayback(path: lastPath, startTime: lastPos, autoPlay: false)
            }
        }
    }

    private func openSingleFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.message = L10n.chooseVideoDialog
        panel.prompt = L10n.open
        if panel.runModal() == .OK {
            let paths = panel.urls.map(\.path)
            openExternalPaths(paths)
        }
    }
}

/// Thin left-edge trigger handle preserving open-source `SilkDrawerHandleRepresentable` mouse tracking.
@MainActor
public struct LeftLANSourceHandleTab: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsePhase: Bool = false

    public let isDrawerVisible: Bool
    public let drawerWidth: CGFloat
    public var useWarmLightStyle: Bool = false
    public var isPulsingGuide: Bool = false
    public var onHoverChange: ((Bool) -> Void)? = nil
    public let action: () -> Void

    public init(
        isDrawerVisible: Bool,
        drawerWidth: CGFloat,
        useWarmLightStyle: Bool = false,
        isPulsingGuide: Bool = false,
        onHoverChange: ((Bool) -> Void)? = nil,
        action: @escaping () -> Void
    ) {
        self.isDrawerVisible = isDrawerVisible
        self.drawerWidth = drawerWidth
        self.useWarmLightStyle = useWarmLightStyle
        self.isPulsingGuide = isPulsingGuide
        self.onHoverChange = onHoverChange
        self.action = action
    }

    private var guideGlowColor: Color {
        useWarmLightStyle
            ? Color(red: 0.784, green: 0.408, blue: 0.180)
            : Color.accentColor
    }

    public var body: some View {
        HStack(spacing: 0) {
            let isLight = useWarmLightStyle
            ZStack(alignment: .leading) {
                if isPulsingGuide && !isDrawerVisible {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(guideGlowColor.opacity(reduceMotion ? 0.55 : (pulsePhase ? 0.78 : 0.22)))
                        .frame(width: reduceMotion ? 10 : (pulsePhase ? 16 : 9), height: 120)
                        .blur(radius: reduceMotion ? 5 : (pulsePhase ? 10 : 5))
                        .offset(x: -2)
                        .allowsHitTesting(false)

                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(guideGlowColor.opacity(reduceMotion ? 0.75 : (pulsePhase ? 0.92 : 0.30)))
                        .frame(width: isLight ? 8.5 : 5.5, height: 112)
                        .shadow(color: guideGlowColor.opacity(reduceMotion ? 0.6 : (pulsePhase ? 0.95 : 0.25)), radius: pulsePhase ? 8 : 3, x: 2, y: 0)
                        .allowsHitTesting(false)
                }

                SilkDrawerHandleRepresentable(
                    isDrawerVisible: isDrawerVisible,
                    isLeadingEdge: true,
                    customHandleWidth: isLight ? 8.0 : nil,
                    customFillColor: isLight
                        ? NSColor(calibratedRed: 0.941, green: 0.902, blue: 0.839, alpha: 0.96)
                        : nil,
                    customStrokeColor: isLight
                        ? NSColor(calibratedRed: 0.784, green: 0.408, blue: 0.180, alpha: 0.85)
                        : nil,
                    customArrowColor: isLight
                        ? NSColor(calibratedRed: 0.784, green: 0.408, blue: 0.180, alpha: 0.95)
                        : nil,
                    onHoverChange: onHoverChange,
                    action: action
                )
                .frame(width: 28, height: 128)
                .help(L10n.localized("silk.app.ui.media_sources", defaultValue: "Media Sources"))
                .opacity(isDrawerVisible ? 0.0 : 1.0)
                .allowsHitTesting(!isDrawerVisible)
            }
            .frame(width: 28, height: 128, alignment: .leading)
            .onAppear {
                if isPulsingGuide && !reduceMotion {
                    withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                        pulsePhase = true
                    }
                }
            }
            .onChange(of: isPulsingGuide) { _, active in
                if active && !reduceMotion {
                    pulsePhase = false
                    withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                        pulsePhase = true
                    }
                } else {
                    withAnimation(.easeOut(duration: 0.15)) {
                        pulsePhase = false
                    }
                }
            }

            Spacer()
                .allowsHitTesting(false)
        }
    }
}

@MainActor
private struct OpenNetworkStreamSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var urlInput: String = ""
    @State private var userAgentInput: String = ""
    @State private var refererInput: String = ""
    @State private var showAdvancedHeaders: Bool = false
    @State private var validationError: String? = nil

    let onOpenStream: (URL, String?, String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                SilkGlassSystemIcon("antenna.radiowaves.left.and.right", size: 16, tint: .cyan)
                Text(L10n.localized("silk.app.ui.open_network_stream", defaultValue: "Open Network Stream"))
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("Pro")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color(red: 0.86, green: 0.20, blue: 0.24)))
            }

            Text(L10n.localized("silk.app.ui.enter_a_direct_media_or_live_stream_u_78f0e6", defaultValue: "Enter a direct media or live stream URL (HTTP, HTTPS, HLS .m3u8, RTSP, RTMP, UDP/RTP)."))
            .font(.system(size: 12))
            .foregroundColor(.secondary)

            TextField("https://example.com/live/stream.m3u8", text: $urlInput)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    submitStream()
                }

            DisclosureGroup(
                L10n.localized("silk.app.ui.optional_request_headers", defaultValue: "Optional Request Headers"),
                isExpanded: $showAdvancedHeaders
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("User-Agent", text: $userAgentInput)
                        .textFieldStyle(.roundedBorder)
                    TextField("Referer", text: $refererInput)
                        .textFieldStyle(.roundedBorder)
                }
                .padding(.top, 6)
            }
            .font(.system(size: 12))

            if let error = validationError {
                Text(error)
                    .font(.system(size: 11.5))
                    .foregroundColor(.red)
            }

            HStack {
                Spacer()
                Button(L10n.localized("silk.app.ui.cancel", defaultValue: "Cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(L10n.open) {
                    submitStream()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 460)
    }

    private func submitStream() {
        guard let parsedURL = MediaFileClassifier.validatedNetworkStreamURL(from: urlInput) else {
            validationError = L10n.localized("silk.app.ui.please_enter_a_valid_stream_url_start_4ee760", defaultValue: "Please enter a valid stream URL starting with http://, https://, rtsp://, rtmp://, udp://, or rtp://.")
            return
        }
        let ua = userAgentInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let ref = refererInput.trimmingCharacters(in: .whitespacesAndNewlines)
        validationError = nil
        dismiss()
        onOpenStream(parsedURL, ua.isEmpty ? nil : ua, ref.isEmpty ? nil : ref)
    }
}
