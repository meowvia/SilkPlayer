import SwiftUI
import AppKit
import SilkCoreKit

/// Centralized macOS Menu Bar Commands architecture for SilkPlayer.
/// Fully conforms to macOS Human Interface Guidelines (Apple HIG) with standard
/// Playback, Audio, Subtitle, Video, Window, and Help menus, comprehensive keyboard shortcuts,
/// dynamic command validation gates, and multi-window session routing.
@MainActor
public struct PlayerCommands: Commands {
    private var windowManager = PlayerWindowManager.shared
    private var settings = AppSettings.shared

    public init() {}

    private var activePlayer: (any PlayerControllable)? {
        windowManager.activePlayer
    }

    private var isLoaded: Bool {
        activePlayer?.isLoaded == true
    }

    public var body: some Commands {
        let _ = windowManager.commandSyncToken
        // MARK: - Native Preferences Command
        CommandGroup(replacing: .appSettings) {
            Button(L10n.localized("silk.menu.item.settings_dots", defaultValue: "Settings...")) {
                windowManager.openSettings()
            }
            .keyboardShortcut(",", modifiers: .command)
        }

        // MARK: - File Menu Enhancements
        CommandGroup(replacing: .newItem) {
            if !settings.singleWindowMode {
                Button(L10n.localized("silk.app.ui.new_window", defaultValue: "New Window")) {
                    windowManager.openNewWindow()
                }
                .keyboardShortcut("n", modifiers: .command)
            }

            Button(L10n.localized("silk.menu.item.open_file_dots", defaultValue: "Open File...")) {
                windowManager.openFilePicker()
            }
            .keyboardShortcut("o", modifiers: .command)

            Button(
                SilkProLicenseEngine.shared.isProActive
                    ? L10n.localized("silk.app.ui.open_network_stream_2", defaultValue: "Open Network Stream...")
                    : L10n.localized("silk.cmd.open_network_stream_pro", defaultValue: "Open Network Stream... (Pro)")
            ) {
                windowManager.openNetworkStream()
            }
            .keyboardShortcut("u", modifiers: .command)

            Divider()

            if isLoaded {
                Button(L10n.localized("silk.app.ui.close_media", defaultValue: "Close Media")) {
                    windowManager.closePlaybackOrReturnToEmpty()
                }
                .keyboardShortcut("w", modifiers: .command)
            } else {
                Button(L10n.localized("silk.app.ui.close_window", defaultValue: "Close Window")) {
                    windowManager.closeActiveWindow()
                }
                .keyboardShortcut("w", modifiers: .command)
            }
        }

        // MARK: - Playback Menu
        CommandMenu(L10n.menuPlayback) {
            Button(activePlayer?.isPlaying == true ? L10n.pause : L10n.play) {
                activePlayer?.togglePlayPause()
            }
            .keyboardShortcut(.space, modifiers: [])

            Divider()

            let isLive = activePlayer?.isLiveStream == true

            Button(L10n.localized("silk.app.ui.step_forward", defaultValue: "Step Forward")) {
                activePlayer?.step(seconds: settings.shortSeekStep)
            }
            .keyboardShortcut(.rightArrow, modifiers: [])
            .disabled(!isLoaded || isLive)

            Button(L10n.localized("silk.app.ui.step_backward", defaultValue: "Step Backward")) {
                activePlayer?.step(seconds: -settings.shortSeekStep)
            }
            .keyboardShortcut(.leftArrow, modifiers: [])
            .disabled(!isLoaded || isLive)

            Button(L10n.localized("silk.app.ui.long_step_forward", defaultValue: "Long Step Forward")) {
                activePlayer?.step(seconds: settings.longSeekStep)
            }
            .keyboardShortcut(.rightArrow, modifiers: [.option])
            .disabled(!isLoaded || isLive)

            Button(L10n.localized("silk.app.ui.long_step_backward", defaultValue: "Long Step Backward")) {
                activePlayer?.step(seconds: -settings.longSeekStep)
            }
            .keyboardShortcut(.leftArrow, modifiers: [.option])
            .disabled(!isLoaded || isLive)

            Divider()

            // Frame Step Micro-adjustments
            Button(L10n.frameStepForward) {
                activePlayer?.stepFrame(forward: true)
            }
            .keyboardShortcut("]", modifiers: [])
            .disabled(!isLoaded || isLive)

            Button(L10n.frameStepBackward) {
                activePlayer?.stepFrame(forward: false)
            }
            .keyboardShortcut("[", modifiers: [])
            .disabled(!isLoaded || isLive)

            Divider()

            let hasLiveContext = activePlayer?.hasLiveChannelContext == true
            Button(isLive ? L10n.localized("silk.app.ui.next_channel", defaultValue: "Next Channel") : L10n.nextTrack) {
                if hasLiveContext {
                    activePlayer?.switchLiveChannel(delta: 1)
                } else {
                    activePlayer?.onNextTrackRequested?()
                }
            }
            .keyboardShortcut(.rightArrow, modifiers: [.command])
            .disabled(!(isLoaded || hasLiveContext))

            Button(isLive ? L10n.localized("silk.app.ui.previous_channel", defaultValue: "Previous Channel") : L10n.previousTrack) {
                if hasLiveContext {
                    activePlayer?.switchLiveChannel(delta: -1)
                } else {
                    activePlayer?.onPreviousTrackRequested?()
                }
            }
            .keyboardShortcut(.leftArrow, modifiers: [.command])
            .disabled(!(isLoaded || hasLiveContext))

            if isLive {
                Button(L10n.localized("silk.app.ui.next_channel_shift_down", defaultValue: "Next Channel (Shift+Down)")) {
                    activePlayer?.switchLiveChannel(delta: 1)
                }
                .keyboardShortcut(.downArrow, modifiers: [.shift])
                .disabled(!hasLiveContext)

                Button(L10n.localized("silk.app.ui.previous_channel_shift_up", defaultValue: "Previous Channel (Shift+Up)")) {
                    activePlayer?.switchLiveChannel(delta: -1)
                }
                .keyboardShortcut(.upArrow, modifiers: [.shift])
                .disabled(!hasLiveContext)

                Button(L10n.localized("silk.app.ui.reconnect_live_stream", defaultValue: "Reconnect Live Stream")) {
                    activePlayer?.reconnectCurrentStream()
                }
                .keyboardShortcut("r", modifiers: [])

                Button(L10n.localized("silk.app.ui.quick_channel_dock", defaultValue: "Quick Channel Dock")) {
                    activePlayer?.toggleQuickChannelDock()
                }
                .keyboardShortcut("c", modifiers: [])
                .disabled(!hasLiveContext)
            }

            Divider()

            // Playback Speed Hierarchy
            Menu(L10n.playbackSpeed) {
                let currentSpeed = activePlayer?.speed ?? 1.0
                let speedOptions: [(rate: Double, title: String)] = [
                    (0.25, "0.25x"),
                    (0.5, "0.5x"),
                    (0.75, "0.75x"),
                    (1.0, L10n.speedNormal),
                    (1.25, "1.25x"),
                    (1.5, "1.5x"),
                    (2.0, "2.0x")
                ]
                ForEach(speedOptions, id: \.rate) { option in
                    Toggle(
                        option.title,
                        isOn: Binding(
                            get: { abs(currentSpeed - option.rate) < 0.05 },
                            set: { if $0 { activePlayer?.setSpeed(option.rate) } }
                        )
                    )
                }

                Divider()

                Button(L10n.speedIncrease) {
                    activePlayer?.setSpeed(currentSpeed + 0.25)
                }
                .keyboardShortcut("]", modifiers: [.command])

                Button(L10n.speedDecrease) {
                    activePlayer?.setSpeed(max(0.25, currentSpeed - 0.25))
                }
                .keyboardShortcut("[", modifiers: [.command])

                Button(L10n.speedReset) {
                    activePlayer?.setSpeed(1.0)
                }
            }
            .disabled(!isLoaded || activePlayer?.isLiveStream == true)

            Divider()

            Menu(L10n.localized("silk.app.ui.playback_mode", defaultValue: "Playback Mode")) {
                let activePlaylist = windowManager.activeSession()?.playlist ?? PlaylistManager.shared
                ForEach(PlaybackMode.allCases, id: \.rawValue) { mode in
                    Toggle(
                        mode.title,
                        isOn: Binding(
                            get: { activePlaylist.playbackMode == mode },
                            set: { if $0 { activePlaylist.setPlaybackMode(mode) } }
                        )
                    )
                }
            }

            Divider()

            Button(L10n.localized("silk.app.ui.stop_playback", defaultValue: "Stop Playback")) {
                windowManager.closePlaybackOrReturnToEmpty()
            }
            .keyboardShortcut(.escape, modifiers: [])
            .disabled(!isLoaded)
        }

        // MARK: - Audio Menu
        CommandMenu(L10n.menuAudio) {
            Button(L10n.localized("silk.app.ui.volume_up_10", defaultValue: "Volume Up (+10%)")) {
                activePlayer?.adjustVolume(by: 10.0)
            }
            .keyboardShortcut(.upArrow, modifiers: [])

            Button(L10n.localized("silk.app.ui.volume_down_10", defaultValue: "Volume Down (-10%)")) {
                activePlayer?.adjustVolume(by: -10.0)
            }
            .keyboardShortcut(.downArrow, modifiers: [])

            Button(activePlayer?.isMuted == true ? L10n.unmuteAudio : L10n.muteAudio) {
                activePlayer?.toggleMute()
            }
            .keyboardShortcut("m", modifiers: [])

            Divider()

            Button(L10n.cycleAudioTrack) {
                activePlayer?.cycleAudioTrack()
            }
            .keyboardShortcut("a", modifiers: [])
            .disabled(!isLoaded)

            if let player = activePlayer, !player.audioTracks.isEmpty {
                Divider()
                ForEach(player.audioTracks) { track in
                    Toggle(
                        track.displayName,
                        isOn: Binding(
                            get: { track.isSelected },
                            set: { if $0 { player.setAudioTrack(id: track.id, notifyOSD: true) } }
                        )
                    )
                }
            }
        }

        // MARK: - Subtitle Menu
        CommandMenu(L10n.menuSubtitle) {
            let hasSubtitles = !(activePlayer?.subtitleTracks.isEmpty ?? true)
            let isSubtitleActive = activePlayer?.hasActiveSoftSubtitleTrack ?? false

            Button(L10n.cycleSubtitleTrack) {
                activePlayer?.cycleSubtitleTrack()
            }
            .keyboardShortcut("s", modifiers: [])
            .disabled(!isLoaded || !hasSubtitles)

            if !hasSubtitles {
                Button(L10n.subtitleStateNone) {}
                    .disabled(true)
            } else if isSubtitleActive {
                Button(L10n.turnOffSubtitles) {
                    activePlayer?.setSubtitleTrack(id: 0, notifyOSD: true)
                }
                .disabled(!isLoaded)
            } else {
                Button(L10n.turnOnSubtitles) {
                    activePlayer?.enableSubtitles(notifyOSD: true)
                }
                .disabled(!isLoaded)
            }

            // Subtitle Delay Adjustments
            let canAdjustSync = isLoaded && isSubtitleActive
            let canAdjustScale = isLoaded && isSubtitleActive && !(activePlayer?.isActiveSubtitleBitmapBased ?? false)

            Menu(L10n.subtitleDelay) {
                Button(L10n.increaseSubtitleDelay) {
                    activePlayer?.adjustSubtitleDelay(by: 0.1)
                }
                Button(L10n.decreaseSubtitleDelay) {
                    activePlayer?.adjustSubtitleDelay(by: -0.1)
                }
                Divider()
                Button(L10n.resetSubtitleDelay) {
                    activePlayer?.resetSubtitleDelay()
                }
            }
            .disabled(!canAdjustSync)

            // Subtitle Size Adjustments
            Menu(L10n.subtitleScale) {
                Button(L10n.increaseSubtitleScale) {
                    activePlayer?.adjustSubtitleScale(by: 0.1)
                }
                Button(L10n.decreaseSubtitleScale) {
                    activePlayer?.adjustSubtitleScale(by: -0.1)
                }
                Divider()
                Button(L10n.resetSubtitleScale) {
                    activePlayer?.resetSubtitleScale()
                }
            }
            .disabled(!canAdjustScale)

            // Subtitle Position Adjustments
            Menu(L10n.subtitlePosition) {
                Button(L10n.increaseSubtitlePosition) {
                    activePlayer?.adjustSubtitleVerticalOffset(by: 0.05)
                }
                Button(L10n.decreaseSubtitlePosition) {
                    activePlayer?.adjustSubtitleVerticalOffset(by: -0.05)
                }
                Divider()
                Button(L10n.resetSubtitlePosition) {
                    activePlayer?.resetSubtitleVerticalOffset()
                }
            }
            .disabled(!canAdjustSync)

            Divider()

            Button(L10n.localized("silk.cmd.add_external_subtitle", defaultValue: "+ Load External Subtitle...")) {
                activePlayer?.openSubtitleDialog()
            }
            .disabled(!isLoaded)

            if let player = activePlayer, !player.subtitleTracks.isEmpty {
                Divider()
                ForEach(player.subtitleTracks) { track in
                    Toggle(
                        track.displayName,
                        isOn: Binding(
                            get: { track.isSelected },
                            set: { if $0 { player.setSubtitleTrack(id: track.id, notifyOSD: true) } }
                        )
                    )
                }
            }
        }

        // MARK: - Video Menu
        CommandMenu(L10n.menuVideo) {
            Button(activePlayer?.isFullscreen == true ? L10n.exitFullscreen : L10n.enterFullscreen) {
                activePlayer?.toggleFullscreen()
            }
            .keyboardShortcut("f", modifiers: [.command])
            .disabled(activePlayer?.isAudioOnly == true)

            Button(L10n.localized("silk.app.ui.single_frame", defaultValue: "Single Frame")) {
                activePlayer?.takeScreenshot()
            }
            .keyboardShortcut("s", modifiers: [.command])
            .disabled(!isLoaded || activePlayer?.isAudioOnly == true)

            Button(
                AppSettings.shared.hasPosterAccess(isProActive: SilkProLicenseEngine.shared.isProActive)
                    ? L10n.localized("silk.app.ui.poster_grid", defaultValue: "Poster Grid")
                    : L10n.localized("silk.app.fmt.poster_grid_pro_plain", defaultValue: "Poster Grid (PRO)")
            ) {
                activePlayer?.takePosterScreenshot()
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(!isLoaded || activePlayer?.isAudioOnly == true || activePlayer?.isLiveStream == true)

            Divider()

            // Aspect Ratio Submenu with native Toggle checkmarks
            Menu(L10n.aspectRatio) {
                let currentRatio = activePlayer?.videoAspectRatio ?? "auto"
                let ratioOptions: [(value: String, title: String)] = [
                    ("auto", L10n.aspectRatioDefault),
                    ("16:9", L10n.aspectRatio16_9),
                    ("4:3", L10n.aspectRatio4_3),
                    ("2.35:1", L10n.aspectRatio235_1)
                ]
                ForEach(ratioOptions, id: \.value) { option in
                    Toggle(
                        option.title,
                        isOn: Binding(
                            get: { currentRatio == option.value },
                            set: { if $0 { activePlayer?.setAspectRatio(option.value) } }
                        )
                    )
                }
            }
            .disabled(!isLoaded || activePlayer?.isAudioOnly == true)

            Divider()

            Menu(L10n.localized("silk.app.ui.rotation_flip", defaultValue: "Rotation & Flip")) {
                let rot = activePlayer?.transform.effectiveRotation ?? 0
                let flipH = activePlayer?.transform.flipH ?? false
                let flipV = activePlayer?.transform.flipV ?? false

                Button(L10n.localized("silk.app.ui.rotate_90_clockwise", defaultValue: "Rotate 90° Clockwise")) {
                    activePlayer?.rotateVideo(clockwise: true)
                }
                .keyboardShortcut("r", modifiers: .command)

                Button(L10n.localized("silk.app.ui.rotate_90_counterclockwise", defaultValue: "Rotate 90° Counterclockwise")) {
                    activePlayer?.rotateVideo(clockwise: false)
                }
                .keyboardShortcut("r", modifiers: [.shift, .command])

                Button(L10n.localized("silk.app.ui.reset_orientation", defaultValue: "Reset Orientation")) {
                    activePlayer?.resetVideoRotation()
                }
                .keyboardShortcut("r", modifiers: [.option, .command])

                Divider()

                Toggle(
                    L10n.localized("silk.app.ui.flip_horizontal", defaultValue: "Flip Horizontal"),
                    isOn: Binding(
                        get: { flipH },
                        set: { _ in activePlayer?.toggleFlipHorizontal() }
                    )
                )
                .keyboardShortcut("m", modifiers: [.shift, .command])

                Toggle(
                    L10n.localized("silk.app.ui.flip_vertical", defaultValue: "Flip Vertical"),
                    isOn: Binding(
                        get: { flipV },
                        set: { _ in activePlayer?.toggleFlipVertical() }
                    )
                )

                Divider()

                ForEach([0, 90, 180, 270], id: \.self) { angle in
                    Toggle(
                        "\(angle)°",
                        isOn: Binding(
                            get: { rot == angle },
                            set: { if $0 { activePlayer?.setExactRotation(angle) } }
                        )
                    )
                }
            }
            .disabled(!isLoaded || activePlayer?.isAudioOnly == true)
        }

        // MARK: - Window Menu (injected into native system Window menu to avoid duplicate "Window" menus)
        CommandGroup(before: .windowList) {
            Toggle(
                L10n.mediaInspectorTitle,
                isOn: Binding(
                    get: { activePlayer?.isInspectorVisible == true },
                    set: { _ in activePlayer?.toggleInspectorToStreams() }
                )
            )
            .keyboardShortcut("i", modifiers: .command)
            .disabled(!isLoaded)

            Toggle(
                L10n.playlist,
                isOn: Binding(
                    get: { activePlayer?.isPlaylistDrawerVisible == true },
                    set: { _ in activePlayer?.togglePlaylistDrawer() }
                )
            )
            .keyboardShortcut("p", modifiers: .command)
            .disabled(activePlayer == nil)

            Button(
                settings.isMusicQueueCollapsed
                    ? L10n.localized("silk.app.ui.expand_music_queue", defaultValue: "Expand Music Queue")
                    : L10n.localized("silk.app.ui.collapse_music_queue", defaultValue: "Collapse Music Queue")
            ) {
                activePlayer?.toggleMusicQueueCollapsed()
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(activePlayer?.isProMusicModeActive != true)

            Divider()

            Toggle(
                L10n.floatOnTop,
                isOn: Binding(
                    get: { windowManager.isAlwaysOnTop },
                    set: { _ in windowManager.toggleAlwaysOnTop() }
                )
            )
            .disabled(activePlayer?.isFullscreen == true)

            Divider()
        }

        // MARK: - Help Menu
        CommandGroup(replacing: .help) {
            Button(L10n.localized("silk.menu.item.shortcuts_dots", defaultValue: "Keyboard Shortcuts Cheatsheet...")) {
                windowManager.openShortcutsCheatsheet()
            }
            .keyboardShortcut("/", modifiers: .command)

            Divider()

            Button(L10n.aboutSilkPlayer) {
                NSApp.orderFrontStandardAboutPanel(nil)
            }
        }
    }
}
