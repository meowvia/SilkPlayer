import SwiftUI
import AppKit
import SilkCoreKit

@MainActor
public struct PlayerContainerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var player: PlayerCore
    @ObservedObject private var licenseEngine = SilkProLicenseEngine.shared
    private var settings = AppSettings.shared
    var playlist: PlaylistManager
    var navigationModel: AppNavigationModel

    private var shouldHidePlaylistDrawer: Bool {
        false
    }
    @State private var isHoveringHandle: Bool = false
    @State private var drawerDismissTask: Task<Void, Never>? = nil
    @State private var drawerExpandTask: Task<Void, Never>? = nil
    @State private var ceremonyEmblems: [SilkCinemaSpecBadge] = []
    @State private var ceremonyTriggerID: UUID = UUID()
    @State private var isCeremonyVisible: Bool = false
    @State private var isCeremonyDocking: Bool = false
    @State private var dockIntoCapsule: Bool = false
    @State private var ceremonyDismissTask: Task<Void, Never>? = nil
    @State private var ceremonyShowTask: Task<Void, Never>? = nil
    @State private var ceremonyCleanupTask: Task<Void, Never>? = nil
    @State private var ceremonyFallbackTask: Task<Void, Never>? = nil
    @State private var lastCeremonyKey: String? = nil
    @State private var leadingIslandFrame: CGRect = .zero
    @State private var currentViewportWidth: CGFloat = 0
    var onPlayNext: () -> Void
    var onPlayPrevious: () -> Void
    var onSelectPlaylistItem: (PlaylistItem) -> Void
    var onClosePlayback: () -> Void

    public init(
        player: PlayerCore,
        playlist: PlaylistManager = PlaylistManager.shared,
        navigationModel: AppNavigationModel = .shared,
        onPlayNext: @escaping () -> Void = {},
        onPlayPrevious: @escaping () -> Void = {},
        onSelectPlaylistItem: @escaping (PlaylistItem) -> Void = { _ in },
        onClosePlayback: @escaping () -> Void = {}
    ) {
        self.player = player
        self.playlist = playlist
        self.navigationModel = navigationModel
        self.onPlayNext = onPlayNext
        self.onPlayPrevious = onPlayPrevious
        self.onSelectPlaylistItem = onSelectPlaylistItem
        self.onClosePlayback = onClosePlayback
    }

    public var body: some View {
        GeometryReader { geometry in
            let drawerWidth = PlaylistDrawerDimensions.drawerWidth(for: geometry.size.width, isFullscreen: player.isFullscreen)

            ZStack(alignment: .topLeading) {
                let isMusicModeActive = player.isProMusicModeActive

                if player.isAudioOnly {
                    if isMusicModeActive {
                        MusicModeView(
                            player: player,
                            playlist: playlist,
                            onPlayNext: onPlayNext,
                            onPlayPrevious: onPlayPrevious,
                            onSelectPlaylistItem: onSelectPlaylistItem,
                            onClosePlayback: onClosePlayback
                        )
                        .edgesIgnoringSafeArea(.all)
                    } else {
                        // 1.6.0~1.7.0 Free audio architecture: Base VideoView handles window dragging, click-to-pause, and bounds
                        VideoView(playerCore: player)
                            .edgesIgnoringSafeArea(.all)

                        AudioArtworkView(player: player, playlist: playlist)
                            .edgesIgnoringSafeArea(.all)
                            .allowsHitTesting(false)

                        PlayerHUDView(
                            player: player,
                            playlist: playlist,
                            onPlayNext: onPlayNext,
                            onPlayPrevious: onPlayPrevious,
                            onSelectPlaylistItem: onSelectPlaylistItem,
                            onClosePlayback: onClosePlayback
                        )
                        .environment(\.colorScheme, .dark)
                        .zIndex(20)
                    }
                } else {
                    // Video Canvas Surface (Right-click context menu is handled natively in MetalPlayerContainerView)
                    VideoView(playerCore: player)
                        .edgesIgnoringSafeArea(.all)

                    // Subtitle Display Layer (Adaptive text & PGS bitmap rendering)
                    SubtitleOverlayView(player: player)
                        .edgesIgnoringSafeArea(.all)
                        .allowsHitTesting(false)
                        .zIndex(15)

                    // Immersive Playback HUD (Embedded Scrubber + Controls + Autohide)
                    PlayerHUDView(
                        player: player,
                        playlist: playlist,
                        onPlayNext: onPlayNext,
                        onPlayPrevious: onPlayPrevious,
                        onSelectPlaylistItem: onSelectPlaylistItem,
                        onClosePlayback: onClosePlayback
                    )
                    .environment(\.colorScheme, .dark)
                    .zIndex(20)
                }

                // Transient Remote Buffering Status Pill (single label + live ingress speed with exit hysteresis)
                if !player.isAudioOnly
                    && player.isBufferingOverlayVisible
                    && (player.playbackState == .loading || player.playbackState == .playing) {
                    let speedText = PlayerCore.formatNetworkSpeed(
                        player.networkDownloadBytesPerSecond,
                        showZero: player.showZeroBufferingSpeed
                    )
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                        Text(L10n.localized("silk.app.ui.buffering", defaultValue: "Buffering..."))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.94))
                        if let speedText {
                            Text("·")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.white.opacity(0.45))
                            Text(speedText)
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundColor(Color(red: 0.52, green: 0.86, blue: 0.96))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.black.opacity(0.72))
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.white.opacity(0.16), lineWidth: 0.8)
                    )
                    .shadow(color: Color.black.opacity(0.38), radius: 14, x: 0, y: 6)
                    .environment(\.colorScheme, .dark)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.22), value: player.isBufferingOverlayVisible)
                    .zIndex(37)
                }

                // Playback Failure Recovery Overlay (prevents silent black screen on dead paths / decode failure)
                if !player.isAudioOnly && player.playbackState == .error {
                    VStack(spacing: 14) {
                        SilkGlassIcon(.warningAlert, size: 30, tint: .orange)
                        Text(L10n.localized("silk.app.ui.playback_failed", defaultValue: "Playback Failed"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                        Text(player.statusMessage)
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.75))
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .frame(maxWidth: 360)
                        HStack(spacing: 10) {
                            if player.currentFilePath != nil {
                                Button {
                                    player.reconnectCurrentStream()
                                } label: {
                                    Text(player.isLiveStream ? L10n.localized("silk.app.ui.reconnect", defaultValue: "Reconnect") : L10n.localized("silk.app.ui.retry", defaultValue: "Retry"))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(Color.white.opacity(0.22))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            Button {
                                onClosePlayback()
                            } label: {
                                Text(L10n.localized("silk.app.ui.close", defaultValue: "Close"))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.white.opacity(0.85))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color.white.opacity(0.10))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(Color.white.opacity(0.18), lineWidth: 0.75)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 2)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.black.opacity(0.78))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 8)
                    .environment(\.colorScheme, .dark)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .zIndex(38)
                }

                // Transient Upper-Left Playback Launch Ceremony Emblems (3.0s reveal, docks smoothly into top-left capsule)
                if isCeremonyVisible
                    && !ceremonyEmblems.isEmpty
                    && !player.isInspectorVisible
                    && !player.isPlaylistDrawerVisible
                    && !player.isProMusicModeActive
                    && !player.isAudioOnly
                    && !player.isEffectiveVertical
                    && !player.shouldHideFormatBadgesForEnhanceTrial
                    && geometry.size.width >= 560 {
                    let heroTop: CGFloat = player.isFullscreen ? 58 : 50
                    let heroLeading: CGFloat = player.isFullscreen ? 20 : 22
                    let targetOffsetX: CGFloat = {
                        guard isCeremonyDocking && dockIntoCapsule else { return 0 }
                        return max(0, min(leadingIslandFrame.maxX - 4, heroLeading + 260) - heroLeading)
                    }()
                    let targetOffsetY: CGFloat = {
                        guard isCeremonyDocking else { return 0 }
                        return dockIntoCapsule ? ((leadingIslandFrame.midY - 8) - heroTop) : -10
                    }()
                    let targetScale: CGFloat = isCeremonyDocking ? (dockIntoCapsule ? 0.42 : 0.94) : 1.0
                    let targetOpacity: Double = isCeremonyDocking ? 0.0 : 1.0

                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            SilkPlaybackCeremonyOverlay(
                                emblems: ceremonyEmblems,
                                triggerID: ceremonyTriggerID,
                                scale: geometry.size.width < 760 ? .ceremonyCompact : .ceremony
                            )
                            .scaleEffect(targetScale, anchor: .topLeading)
                            .offset(x: targetOffsetX, y: targetOffsetY)
                            .opacity(targetOpacity)
                            .padding(.top, heroTop)
                            .padding(.leading, heroLeading)
                            Spacer(minLength: 0)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .zIndex(39)
                }

                // Transient On-Screen Display (OSD) HUD (Seek, Play/Pause, Track, Adjustments, Screenshot)
                // Video: Top-left below traffic lights/top bar with dynamic window-size & chrome avoidance.
                // Audio: Centered below titlebar to avoid up-next banner occlusion.
                if let osd = player.activeOSD {
                    let activeTheme = SilkLibraryTheme.current()
                    let isCompactOSD = geometry.size.width < 520 || player.isEffectiveVertical
                    let osdMaxWidth = max(140, min(320, geometry.size.width - 88))
                    let hasTopChrome = player.isHUDVisible || player.isEnhanceTrialCountdownVisible
                    let videoOSDTopPadding: CGFloat = {
                        if player.isFullscreen {
                            return hasTopChrome ? 54 : 20
                        } else {
                            return hasTopChrome ? 46 : 16
                        }
                    }()

                    VStack(spacing: 0) {
                        if player.isAudioOnly {
                            PlayerOSDView(notification: osd, isCompact: isCompactOSD)
                                .padding(.top, 46)
                            Spacer()
                        } else {
                            HStack(spacing: 0) {
                                PlayerOSDView(notification: osd, isCompact: isCompactOSD)
                                    .frame(maxWidth: osdMaxWidth, alignment: .leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.leading, 16)
                            .padding(.top, videoOSDTopPadding)
                            .animation(.easeInOut(duration: 0.20), value: videoOSDTopPadding)
                            Spacer()
                        }
                    }
                    .environment(\.colorScheme, (player.isAudioOnly && activeTheme.isLight) ? .light : .dark)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .zIndex(40)
                }

                // Right-Side Vertical Hidden Volume Bar (Video modes only; Music Mode uses bottom inline bar)
                if !player.isAudioOnly && player.isVolumeHUDVisible {
                    HStack {
                        Spacer()
                        SilkVerticalVolumeBarView(player: player)
                            .padding(.trailing, 20)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(x: 10)),
                        removal: .opacity.combined(with: .offset(x: 14))
                    ))
                    .animation(.silkSnappy, value: player.isVolumeHUDVisible)
                    .zIndex(40)
                }

                if !isMusicModeActive && !shouldHidePlaylistDrawer {
                    // Right-Edge Floating Side Triangle Pull Tab (always accessible on right border)
                    // Windowed mode: manual click / shortcut P.
                    // Fullscreen mode: brief hover (~100ms) smoothly expands the playlist drawer.
                    let isHandleVisible = (player.isHUDVisible || isHoveringHandle) && !player.isPlaylistDrawerVisible
                    PlaylistDrawerHandleTab(
                        isDrawerVisible: player.isPlaylistDrawerVisible,
                        drawerWidth: drawerWidth,
                        onHoverChange: { isHovering in
                            isHoveringHandle = isHovering
                            if isHovering {
                                player.reportUserActivity()
                                drawerDismissTask?.cancel()
                                if player.isFullscreen && !player.isPlaylistDrawerVisible {
                                    drawerExpandTask?.cancel()
                                    drawerExpandTask = Task { @MainActor in
                                        try? await Task.sleep(nanoseconds: 100_000_000)
                                        guard !Task.isCancelled, player.isFullscreen, isHoveringHandle else { return }
                                        withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                            player.isPlaylistDrawerVisible = true
                                        }
                                    }
                                }
                            } else {
                                drawerExpandTask?.cancel()
                            }
                        }
                    ) {
                        drawerExpandTask?.cancel()
                        withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                            player.togglePlaylistDrawer()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.trailing, 0)
                    .opacity(isHandleVisible ? 1.0 : 0.001)
                    .allowsHitTesting(!player.isPlaylistDrawerVisible)
                    .animation(.easeInOut(duration: 0.2), value: isHandleVisible)
                    .zIndex(30)
                }

                // Interactive Backdrop for Drawer Dismissal:
                // Tapping anywhere outside the drawer closes the drawer without pausing playback.
                // Clears the coaxial top bar (44pt windowed / 54pt fullscreen) so top-right Pin, Inspector, Close never get blocked.
                let topChromeClearance: CGFloat = player.isFullscreen ? 54 : 44
                if (!isMusicModeActive && !shouldHidePlaylistDrawer && player.isPlaylistDrawerVisible) || player.isInspectorVisible {
                    Color.black.opacity(0.001)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                player.isPlaylistDrawerVisible = false
                                player.isInspectorVisible = false
                            }
                        }
                        .padding(.top, topChromeClearance)
                        .padding(player.isFullscreen ? 0 : 8)
                        .zIndex(35)
                }

                // Right-Side Slide-In Pure Playlist Drawer
                // Strictly framed within playback area with dynamic top clearance and bottom scrubber avoidance
                // to never obstruct top-right Pin / Inspector / Close buttons or bottom scrubber timeline.
                if !isMusicModeActive && !shouldHidePlaylistDrawer && player.isPlaylistDrawerVisible {
                    HStack(spacing: 0) {
                        Spacer()
                        HStack(spacing: 0) {
                            SilkPlaylistDrawerView(
                                player: player,
                                playlist: playlist,
                                drawerWidth: drawerWidth,
                                onSelectPlaylistItem: { item in
                                    onSelectPlaylistItem(item)
                                },
                                onClose: {
                                    player.isPlaylistDrawerVisible = false
                                }
                            )
                            // Seamless hover bridge covering the 8pt trailing margin to avoid flicker dead-zone
                            Color.clear
                                .frame(width: 8)
                                .frame(maxHeight: .infinity)
                        }
                        .contentShape(Rectangle())
                        .onHover { isInside in
                            if player.isFullscreen {
                                if isInside {
                                    drawerDismissTask?.cancel()
                                    drawerDismissTask = nil
                                } else {
                                    scheduleDrawerAutoDismiss()
                                }
                            }
                        }
                    }
                    .padding(.top, topChromeClearance)
                    .padding(.bottom, geometry.size.height < 450 ? 64 : 96)
                    .transition(SilkAnimation.transition(reduceMotion: reduceMotion, standard: .move(edge: .trailing)))
                    .zIndex(42)
                }

            // Right-Side Slide-In Media Inspector Drawer (Triggered by 'I')
            // Strictly clears top quick-action bar (84pt windowed / 56pt fullscreen) and bottom HUD controls.
            if player.isInspectorVisible {
                let inspectorTopPad: CGFloat = topChromeClearance
                let inspectorBottomPad: CGFloat = player.isHUDVisible
                    ? (geometry.size.height < 420 ? 94 : 108)
                    : 20
                let inspectorTrailingPad: CGFloat = player.isFullscreen ? 16 : 12
                let inspectorAvailableSize = CGSize(
                    width: max(220, geometry.size.width - inspectorTrailingPad - 12),
                    height: max(120, geometry.size.height - inspectorTopPad - inspectorBottomPad)
                )
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        SilkMediaInspectorView(
                            player: player,
                            availableSize: inspectorAvailableSize,
                            onClose: {
                                player.isInspectorVisible = false
                            }
                        )
                        .environment(\.colorScheme, .dark)
                        .transition(SilkAnimation.transition(reduceMotion: reduceMotion, standard: .move(edge: .trailing)))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, inspectorTopPad)
                .padding(.bottom, inspectorBottomPad)
                .padding(.trailing, inspectorTrailingPad)
                .zIndex(45)
            }

            // Drag & Drop Feedback Overlay
            if player.isDragTargeted {
                ZStack {
                    Color.black.opacity(0.6)
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Color.cyan, style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .padding(20)
                    VStack(spacing: 12) {
                        SilkGlassIcon(.dropDownload, size: 50, tint: .cyan, isActive: true)
                        Text(L10n.dropToPlay)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(name: "SilkPlayerCanvas")
        .onPreferenceChange(HUDLeadingIslandFrameKey.self) { frame in
            if frame != .zero && frame != leadingIslandFrame {
                leadingIslandFrame = frame
            }
        }
        .animation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy), value: player.isPlaylistDrawerVisible || player.isInspectorVisible)
        .onChange(of: player.isInspectorVisible) { _, isVisible in
            if isVisible {
                if player.isPlaylistDrawerVisible { player.isPlaylistDrawerVisible = false }
                navigationModel.activeInspectorTab = .info
            } else if !player.isPlaylistDrawerVisible {
                navigationModel.activeInspectorTab = .none
            }
        }
        .onChange(of: player.isPlaylistDrawerVisible) { _, isVisible in
            if isVisible {
                if player.isInspectorVisible { player.isInspectorVisible = false }
                navigationModel.activeInspectorTab = .playlist
            } else if !player.isInspectorVisible {
                navigationModel.activeInspectorTab = .none
            }
        }
        .onChange(of: player.currentFilePath) { _, newPath in
            currentViewportWidth = geometry.size.width
            if newPath == nil || newPath != lastCeremonyKey {
                cancelAndResetCeremony()
                if let newPath, !newPath.isEmpty, shouldReserveCeremonySlot(viewportWidth: geometry.size.width) {
                    player.isLaunchCeremonyActive = true
                    scheduleCeremonyFallback()
                }
            }
            maybeScheduleCeremony(viewportWidth: geometry.size.width)
        }
        .onChange(of: player.playbackState) { _, state in
            currentViewportWidth = geometry.size.width
            if state == .playing {
                maybeScheduleCeremony(viewportWidth: geometry.size.width)
            }
        }
        .onChange(of: player.videoWidth) { _, width in
            currentViewportWidth = geometry.size.width
            if width > 0 {
                maybeScheduleCeremony(viewportWidth: geometry.size.width)
            }
        }
        .onChange(of: player.activeOSD != nil) { _, hasOSD in
            if hasOSD && (isCeremonyVisible || player.isLaunchCeremonyActive) {
                ceremonyShowTask?.cancel()
                ceremonyDismissTask?.cancel()
                ceremonyFallbackTask?.cancel()
                if isCeremonyVisible && !isCeremonyDocking {
                    dockCeremony(immediate: true)
                } else {
                    player.isLaunchCeremonyActive = false
                    isCeremonyVisible = false
                    isCeremonyDocking = false
                    dockIntoCapsule = false
                }
            }
        }
        .onChange(of: player.shouldHideFormatBadgesForEnhanceTrial) { _, hidden in
            if hidden {
                cancelAndResetCeremony()
            }
        }
        .onChange(of: geometry.size.width) { _, newWidth in
            currentViewportWidth = newWidth
            if newWidth < 560 && (isCeremonyVisible || player.isLaunchCeremonyActive) {
                cancelAndResetCeremony()
            }
        }
        .onAppear {
            currentViewportWidth = geometry.size.width
            maybeScheduleCeremony(viewportWidth: geometry.size.width)
        }
        .onDisappear {
            cancelAndResetCeremony()
        }
        }
    }

    private func shouldReserveCeremonySlot(viewportWidth: CGFloat) -> Bool {
        viewportWidth >= 560
            && !player.isAudioOnly
            && !player.isEffectiveVertical
            && !player.isProMusicModeActive
            && !player.shouldHideFormatBadgesForEnhanceTrial
    }

    private func cancelAndResetCeremony() {
        ceremonyShowTask?.cancel()
        ceremonyDismissTask?.cancel()
        ceremonyCleanupTask?.cancel()
        ceremonyFallbackTask?.cancel()
        isCeremonyVisible = false
        isCeremonyDocking = false
        dockIntoCapsule = false
        ceremonyEmblems = []
        lastCeremonyKey = nil
        player.isLaunchCeremonyActive = false
    }

    private func scheduleCeremonyFallback() {
        ceremonyFallbackTask?.cancel()
        ceremonyFallbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            if !isCeremonyVisible {
                player.isLaunchCeremonyActive = false
            }
        }
    }

    private func maybeScheduleCeremony(viewportWidth: CGFloat) {
        let effectiveWidth = viewportWidth > 0 ? viewportWidth : currentViewportWidth
        guard let path = player.currentFilePath,
              !path.isEmpty,
              path != lastCeremonyKey,
              player.playbackState == .playing,
              shouldReserveCeremonySlot(viewportWidth: effectiveWidth) else {
            if !shouldReserveCeremonySlot(viewportWidth: effectiveWidth) && !isCeremonyVisible {
                player.isLaunchCeremonyActive = false
            }
            return
        }
        let mediaReady = player.isLiveStream || player.videoWidth > 0
        guard mediaReady else { return }

        ceremonyShowTask?.cancel()
        let capturedKey = path
        if !isCeremonyVisible {
            player.isLaunchCeremonyActive = true
            scheduleCeremonyFallback()
        }
        ceremonyShowTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled,
                  player.currentFilePath == capturedKey,
                  player.playbackState == .playing,
                  shouldReserveCeremonySlot(viewportWidth: currentViewportWidth) else {
                if !isCeremonyVisible {
                    player.isLaunchCeremonyActive = false
                }
                return
            }
            player.refreshMediaTelemetry()
            let activeAudioCodec = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })?.codec ?? ""
            let badges = SilkCinemaBadgeParser.buildMacPlaybackCeremonyEmblems(
                videoWidth: player.videoWidth,
                videoHeight: player.videoHeight,
                isDolbyVision: player.isDolbyVision,
                isHDRContent: player.isHDRContent,
                hdrFormatString: player.hdrFormatString,
                isHardwareDynamicVisionActive: player.isHardwareDynamicVisionActive,
                isSpatialAudioEnabled: AppSettings.shared.spatialAudioEnabled,
                isLiveStream: player.isLiveStream,
                isAudioOnly: player.isAudioOnly,
                videoCodec: player.videoCodec,
                activeAudioCodec: activeAudioCodec,
                telemetry: player.mediaTelemetry
            )
            guard !badges.isEmpty else {
                ceremonyFallbackTask?.cancel()
                player.isLaunchCeremonyActive = false
                return
            }
            ceremonyFallbackTask?.cancel()
            lastCeremonyKey = capturedKey
            ceremonyEmblems = badges
            ceremonyTriggerID = UUID()
            isCeremonyDocking = false
            dockIntoCapsule = false
            player.isLaunchCeremonyActive = true
            withAnimation(.easeOut(duration: 0.24)) {
                isCeremonyVisible = true
            }
            ceremonyDismissTask?.cancel()
            ceremonyDismissTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                dockCeremony(immediate: false)
            }
        }
    }

    private func dockCeremony(immediate: Bool) {
        guard isCeremonyVisible, !isCeremonyDocking else {
            player.isLaunchCeremonyActive = false
            return
        }
        let canDockIntoHUD = player.isHUDVisible && leadingIslandFrame.width > 0
        dockIntoCapsule = canDockIntoHUD

        let duration: Double = immediate ? (canDockIntoHUD ? 0.20 : 0.18) : (canDockIntoHUD ? 0.48 : 0.38)
        let revealCompactDelayNs: UInt64 = canDockIntoHUD ? (immediate ? 60_000_000 : 140_000_000) : 0
        let cleanupDelayNs: UInt64 = UInt64((duration + 0.03) * 1_000_000_000)

        if !canDockIntoHUD {
            player.isLaunchCeremonyActive = false
        }

        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: duration)) {
            isCeremonyDocking = true
        }

        ceremonyCleanupTask?.cancel()
        ceremonyCleanupTask = Task { @MainActor in
            if revealCompactDelayNs > 0 {
                try? await Task.sleep(nanoseconds: revealCompactDelayNs)
                guard !Task.isCancelled else { return }
                player.isLaunchCeremonyActive = false
            }
            let remainingNs = cleanupDelayNs > revealCompactDelayNs ? (cleanupDelayNs - revealCompactDelayNs) : 0
            if remainingNs > 0 {
                try? await Task.sleep(nanoseconds: remainingNs)
                guard !Task.isCancelled else { return }
            }
            isCeremonyVisible = false
            isCeremonyDocking = false
            dockIntoCapsule = false
        }
    }

    private func scheduleDrawerAutoDismiss() {
        guard player.isFullscreen else { return }
        drawerDismissTask?.cancel()
        drawerDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, player.isFullscreen else { return }
            withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                player.isPlaylistDrawerVisible = false
            }
        }
    }
}
