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
            Button(L10n.settings + "...") {
                windowManager.openSettings()
            }
            .keyboardShortcut(",", modifiers: .command)
        }

        // MARK: - File Menu Enhancements
        CommandGroup(replacing: .newItem) {
            if !settings.singleWindowMode {
                Button(L10n.tr("New Window", "新建窗口")) {
                    windowManager.openNewWindow()
                }
                .keyboardShortcut("n", modifiers: .command)
            }

            Button(L10n.openFile + "...") {
                windowManager.openFilePicker()
            }
            .keyboardShortcut("o", modifiers: .command)

            Divider()

            if isLoaded {
                Button(L10n.tr("Close Media", "关闭当前媒体")) {
                    windowManager.closePlaybackOrReturnToEmpty()
                }
                .keyboardShortcut("w", modifiers: .command)
            } else {
                Button(L10n.tr("Close Window", "关闭窗口")) {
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

            Button(L10n.tr("Step Forward", "快进")) {
                activePlayer?.step(seconds: settings.shortSeekStep)
            }
            .keyboardShortcut(.rightArrow, modifiers: [])
            .disabled(!isLoaded)

            Button(L10n.tr("Step Backward", "快退")) {
                activePlayer?.step(seconds: -settings.shortSeekStep)
            }
            .keyboardShortcut(.leftArrow, modifiers: [])
            .disabled(!isLoaded)

            Button(L10n.tr("Long Step Forward", "大步快进")) {
                activePlayer?.step(seconds: settings.longSeekStep)
            }
            .keyboardShortcut(.rightArrow, modifiers: [.option])
            .disabled(!isLoaded)

            Button(L10n.tr("Long Step Backward", "大步快退")) {
                activePlayer?.step(seconds: -settings.longSeekStep)
            }
            .keyboardShortcut(.leftArrow, modifiers: [.option])
            .disabled(!isLoaded)

            Divider()

            // Frame Step Micro-adjustments
            Button(L10n.frameStepForward) {
                activePlayer?.stepFrame(forward: true)
            }
            .keyboardShortcut("]", modifiers: [])
            .disabled(!isLoaded)

            Button(L10n.frameStepBackward) {
                activePlayer?.stepFrame(forward: false)
            }
            .keyboardShortcut("[", modifiers: [])
            .disabled(!isLoaded)

            Divider()

            Button(L10n.nextTrack) {
                activePlayer?.onNextTrackRequested?()
            }
            .keyboardShortcut(.rightArrow, modifiers: [.command])
            .disabled(!isLoaded)

            Button(L10n.previousTrack) {
                activePlayer?.onPreviousTrackRequested?()
            }
            .keyboardShortcut(.leftArrow, modifiers: [.command])
            .disabled(!isLoaded)

            Divider()

            // Playback Speed Hierarchy
            Menu(L10n.playbackSpeed) {
                let currentSpeed = activePlayer?.speed ?? 1.0
                Button("0.25x" + (abs(currentSpeed - 0.25) < 0.05 ? " ✓" : "")) {
                    activePlayer?.setSpeed(0.25)
                }
                Button("0.5x" + (abs(currentSpeed - 0.5) < 0.05 ? " ✓" : "")) {
                    activePlayer?.setSpeed(0.5)
                }
                Button("0.75x" + (abs(currentSpeed - 0.75) < 0.05 ? " ✓" : "")) {
                    activePlayer?.setSpeed(0.75)
                }
                Button(L10n.speedNormal + (abs(currentSpeed - 1.0) < 0.05 ? " ✓" : "")) {
                    activePlayer?.setSpeed(1.0)
                }
                Button("1.25x" + (abs(currentSpeed - 1.25) < 0.05 ? " ✓" : "")) {
                    activePlayer?.setSpeed(1.25)
                }
                Button("1.5x" + (abs(currentSpeed - 1.5) < 0.05 ? " ✓" : "")) {
                    activePlayer?.setSpeed(1.5)
                }
                Button("2.0x" + (abs(currentSpeed - 2.0) < 0.05 ? " ✓" : "")) {
                    activePlayer?.setSpeed(2.0)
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
            .disabled(!isLoaded)

            Divider()

            Menu(L10n.tr("Playback Mode", "播放模式")) {
                let activePlaylist = windowManager.activeSession()?.playlist ?? PlaylistManager.shared
                ForEach(PlaybackMode.allCases, id: \.rawValue) { mode in
                    Button(mode.title + (activePlaylist.playbackMode == mode ? " ✓" : "")) {
                        activePlaylist.setPlaybackMode(mode)
                    }
                }
            }

            Divider()

            Button(L10n.tr("Stop Playback", "停止播放")) {
                windowManager.closePlaybackOrReturnToEmpty()
            }
            .keyboardShortcut(.escape, modifiers: [])
            .disabled(!isLoaded)
        }

        // MARK: - Audio Menu
        CommandMenu(L10n.menuAudio) {
            Button(L10n.tr("Volume Up (+10%)", "增加音量 (+10%)")) {
                activePlayer?.adjustVolume(by: 10.0)
            }
            .keyboardShortcut(.upArrow, modifiers: [])

            Button(L10n.tr("Volume Down (-10%)", "减小音量 (-10%)")) {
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
                    Button(track.displayName + (track.isSelected ? " ✓" : "")) {
                        player.setAudioTrack(id: track.id, notifyOSD: true)
                    }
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

            Divider()

            Button("＋ " + L10n.loadExternalSubtitle) {
                activePlayer?.openSubtitleDialog()
            }
            .disabled(!isLoaded)

            if let player = activePlayer, !player.subtitleTracks.isEmpty {
                Divider()
                ForEach(player.subtitleTracks) { track in
                    Button(track.displayName + (track.isSelected ? " ✓" : "")) {
                        player.setSubtitleTrack(id: track.id, notifyOSD: true)
                    }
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

            Button(L10n.tr("Single Frame", "单帧截图")) {
                activePlayer?.takeScreenshot()
            }
            .keyboardShortcut("s", modifiers: [.command])
            .disabled(!isLoaded || activePlayer?.isAudioOnly == true)

            Button(L10n.tr(
                AppSettings.shared.hasPosterAccess(isProActive: SilkProLicenseEngine.shared.isProActive) ? "Poster Grid" : "Poster Grid (PRO)",
                AppSettings.shared.hasPosterAccess(isProActive: SilkProLicenseEngine.shared.isProActive) ? "海报截图" : "海报截图 (PRO)"
            )) {
                activePlayer?.takePosterScreenshot()
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(!isLoaded || activePlayer?.isAudioOnly == true)

            Divider()

            // Aspect Ratio Submenu with Selection Checkmarks
            Menu(L10n.aspectRatio) {
                let currentRatio = activePlayer?.videoAspectRatio ?? "auto"
                Button(L10n.aspectRatioDefault + (currentRatio == "auto" ? " ✓" : "")) {
                    activePlayer?.setAspectRatio("auto")
                }
                Button(L10n.aspectRatio16_9 + (currentRatio == "16:9" ? " ✓" : "")) {
                    activePlayer?.setAspectRatio("16:9")
                }
                Button(L10n.aspectRatio4_3 + (currentRatio == "4:3" ? " ✓" : "")) {
                    activePlayer?.setAspectRatio("4:3")
                }
                Button(L10n.aspectRatio235_1 + (currentRatio == "2.35:1" ? " ✓" : "")) {
                    activePlayer?.setAspectRatio("2.35:1")
                }
            }
            .disabled(!isLoaded || activePlayer?.isAudioOnly == true)

            Divider()

            Menu(L10n.tr("Rotation & Flip", "画面旋转与翻转")) {
                let rot = activePlayer?.transform.effectiveRotation ?? 0
                let flipH = activePlayer?.transform.flipH ?? false
                let flipV = activePlayer?.transform.flipV ?? false

                Button(L10n.tr("Rotate 90° Clockwise", "顺时针旋转 90°")) {
                    activePlayer?.rotateVideo(clockwise: true)
                }
                .keyboardShortcut("r", modifiers: .command)

                Button(L10n.tr("Rotate 90° Counterclockwise", "逆时针旋转 90°")) {
                    activePlayer?.rotateVideo(clockwise: false)
                }
                .keyboardShortcut("r", modifiers: [.shift, .command])

                Button(L10n.tr("Reset Orientation", "复位")) {
                    activePlayer?.resetVideoRotation()
                }
                .keyboardShortcut("r", modifiers: [.option, .command])

                Divider()

                Button(L10n.tr("Flip Horizontal", "水平翻转") + (flipH ? " ✓" : "")) {
                    activePlayer?.toggleFlipHorizontal()
                }
                .keyboardShortcut("m", modifiers: [.shift, .command])

                Button(L10n.tr("Flip Vertical", "垂直翻转") + (flipV ? " ✓" : "")) {
                    activePlayer?.toggleFlipVertical()
                }

                Divider()

                Button("0°" + (rot == 0 ? " ✓" : "")) {
                    activePlayer?.setExactRotation(0)
                }
                Button("90°" + (rot == 90 ? " ✓" : "")) {
                    activePlayer?.setExactRotation(90)
                }
                Button("180°" + (rot == 180 ? " ✓" : "")) {
                    activePlayer?.setExactRotation(180)
                }
                Button("270°" + (rot == 270 ? " ✓" : "")) {
                    activePlayer?.setExactRotation(270)
                }
            }
            .disabled(!isLoaded || activePlayer?.isAudioOnly == true)
        }

        // MARK: - Window Menu (injected into native system Window menu to avoid duplicate "Window" menus)
        CommandGroup(before: .windowList) {
            Button(L10n.mediaInspectorTitle + (activePlayer?.isInspectorVisible == true ? " ✓" : "")) {
                activePlayer?.toggleInspectorToStreams()
            }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(!isLoaded)

            Button(L10n.playlist + (activePlayer?.isPlaylistDrawerVisible == true ? " ✓" : "")) {
                activePlayer?.togglePlaylistDrawer()
            }
            .keyboardShortcut("p", modifiers: .command)
            .disabled(activePlayer == nil)

            Button(
                settings.isMusicQueueCollapsed
                    ? L10n.tr("Expand Music Queue", "展开音乐列表")
                    : L10n.tr("Collapse Music Queue", "收起音乐列表")
            ) {
                activePlayer?.toggleMusicQueueCollapsed()
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(activePlayer?.isProMusicModeActive != true)

            Divider()

            Button(L10n.floatOnTop + (windowManager.isAlwaysOnTop ? " ✓" : "")) {
                windowManager.toggleAlwaysOnTop()
            }

            Divider()
        }

        // MARK: - Help Menu
        CommandGroup(replacing: .help) {
            Button(L10n.keyboardShortcuts + "...") {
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
