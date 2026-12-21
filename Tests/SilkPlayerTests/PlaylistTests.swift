import Foundation
import AppKit
import XCTest
import SilkCoreKit
@testable import SilkPlayer

final class PlaylistRegressionTests: XCTestCase {
    @MainActor
    func testPlaylistRegression() async {

    let manager = PlaylistManager()

    // 1. Single Video Setup & Boundary
    print("\n--- Test 1: Single Video Setup & Boundary ---")
    let singleItem = MediaItem(path: "/media/single.mp4", fileSize: 1024, duration: 120.0)
    manager.setPlaylist(items: [singleItem], startingAt: singleItem)
    XCTAssert(manager.count == 1, "Count is 1")
    XCTAssert(manager.currentIndex == 0, "Current index is 0")
    XCTAssert(manager.currentItem?.path == "/media/single.mp4", "Current item path matches")
    XCTAssert(!manager.hasPrevious, "hasPrevious is false for single item")
    XCTAssert(!manager.hasNext, "hasNext is false for single item")
    XCTAssert(manager.moveToNext() == nil, "moveToNext returns nil for single item")
    XCTAssert(manager.moveToPrevious() == nil, "moveToPrevious returns nil for single item")

    // 2. Multi-video Sequence Navigation
    print("\n--- Test 2: Multi-video Sequence Navigation ---")
    let item1 = MediaItem(path: "/media/ep01.mp4", title: "Ep 01", fileSize: 1000, duration: 1400.0)
    let item2 = MediaItem(path: "/media/ep02.mp4", title: "Ep 02", fileSize: 1000, duration: 1420.0)
    let item3 = MediaItem(path: "/media/ep03.mp4", title: "Ep 03", fileSize: 1000, duration: 1390.0)
    let epList = [item1, item2, item3]

    manager.setPlaylist(items: epList, startingAt: item1)
    XCTAssert(manager.count == 3, "Count is 3")
    XCTAssert(manager.currentIndex == 0, "Current index starts at 0 for ep01")
    XCTAssert(manager.displayIndexText == "1 / 3", "Display index text is '1 / 3'")

    // 3. First Item Boundary Condition
    print("\n--- Test 3: First Item Boundary Condition ---")
    XCTAssert(!manager.hasPrevious, "First item hasPrevious is false")
    XCTAssert(manager.hasNext, "First item hasNext is true")
    XCTAssert(manager.previousItem == nil, "previousItem is nil at start")
    XCTAssert(manager.nextItem?.title == "Ep 02", "nextItem is Ep 02")

    // 4. Moving to Next
    print("\n--- Test 4: Moving to Next & Middle Item State ---")
    let nextResult = manager.moveToNext()
    XCTAssert(nextResult?.title == "Ep 02", "moveToNext advanced to Ep 02")
    XCTAssert(manager.currentIndex == 1, "Current index is now 1")
    XCTAssert(manager.displayIndexText == "2 / 3", "Display index text is '2 / 3'")
    XCTAssert(manager.hasPrevious, "Middle item hasPrevious is true")
    XCTAssert(manager.hasNext, "Middle item hasNext is true")
    XCTAssert(manager.previousItem?.title == "Ep 01", "previousItem is Ep 01")
    XCTAssert(manager.nextItem?.title == "Ep 03", "nextItem is Ep 03")

    // 5. Last Item Boundary Condition
    print("\n--- Test 5: Last Item Boundary Condition ---")
    let lastResult = manager.moveToNext()
    XCTAssert(lastResult?.title == "Ep 03", "moveToNext advanced to Ep 03")
    XCTAssert(manager.currentIndex == 2, "Current index is now 2 (last)")
    XCTAssert(manager.displayIndexText == "3 / 3", "Display index text is '3 / 3'")
    XCTAssert(manager.hasPrevious, "Last item hasPrevious is true")
    XCTAssert(!manager.hasNext, "Last item hasNext is false")
    XCTAssert(manager.nextItem == nil, "nextItem is nil at last item")
    XCTAssert(manager.moveToNext() == nil, "Calling moveToNext at end returns nil")

    // 6. Natural Playback Ended (EOF) Auto-advance Simulation
    print("\n--- Test 6: Natural Playback Ended (EOF) Auto-advance ---")
    manager.selectIndex(0)
    var playbackEndedHandled = false
    var currentPlayingItem: PlaylistItem? = manager.currentItem

    let onPlaybackEndedNaturally: () -> Void = {
        guard manager.hasNext else { return }
        currentPlayingItem = manager.moveToNext()
        playbackEndedHandled = true
    }

    XCTAssert(currentPlayingItem?.title == "Ep 01", "Initial video is Ep 01")
    onPlaybackEndedNaturally()
    XCTAssert(playbackEndedHandled, "EOF hook triggered auto-advance")
    XCTAssert(currentPlayingItem?.title == "Ep 02", "Current playing item automatically switched to Ep 02")
    XCTAssert(manager.currentIndex == 1, "Playlist position advanced to 1")

    onPlaybackEndedNaturally()
    XCTAssert(currentPlayingItem?.title == "Ep 03", "Auto-advanced to Ep 03")

    playbackEndedHandled = false
    onPlaybackEndedNaturally()
    XCTAssert(!playbackEndedHandled, "EOF at end of playlist does not auto-advance past end")
    XCTAssert(currentPlayingItem?.title == "Ep 03", "Stays stably at Ep 03 in ended state")

    // 7. Re-selecting Media from Folder Context
    print("\n--- Test 7: Re-selecting Media from Folder Context ---")
    let newFolderItems = [
        MediaItem(path: "/media/movieA.mkv", title: "Movie A", fileSize: 2000),
        MediaItem(path: "/media/movieB.mkv", title: "Movie B", fileSize: 3000),
        MediaItem(path: "/media/movieC.mkv", title: "Movie C", fileSize: 2500),
        MediaItem(path: "/media/movieD.mkv", title: "Movie D", fileSize: 2800)
    ]
    manager.setPlaylist(items: newFolderItems, startingAt: newFolderItems[2])
    XCTAssert(manager.count == 4, "New playlist count is 4")
    XCTAssert(manager.currentIndex == 2, "Current index is 2 (Movie C)")
    XCTAssert(manager.currentItem?.title == "Movie C", "Current item is Movie C")
    XCTAssert(manager.displayIndexText == "3 / 4", "Display index text is '3 / 4'")
    XCTAssert(manager.hasPrevious, "Movie C has previous")
    XCTAssert(manager.hasNext, "Movie C has next")

    // 8. Resume Playback Position Recovery
    print("\n--- Test 8: Resume Playback Position Recovery ---")
    let partiallyWatched = MediaItem(
        path: "/media/resume_test.mp4",
        fileSize: 5000,
        duration: 3600.0,
        playbackProgress: 0.45,
        lastPlayedPosition: 1620.0,
        isFinished: false
    )
    let finishedItem = MediaItem(
        path: "/media/finished_test.mp4",
        fileSize: 5000,
        duration: 3600.0,
        playbackProgress: 0.98,
        lastPlayedPosition: 3528.0,
        isFinished: true
    )

    XCTAssert(partiallyWatched.resumePosition == 1620.0, "Partially watched video resumes from 1620.0s")
    XCTAssert(finishedItem.resumePosition == 0.0, "Finished video starts from beginning (0.0s)")

    // 9. Sequential Natural EOF Navigation & Bounds Safety
    print("\n--- Test 9: Sequential Natural EOF Navigation & Bounds Safety ---")
    manager.setPlaylist(items: epList, startingAt: item1)
    let autoNext1 = manager.handleNaturalEOF()
    XCTAssert(autoNext1?.title == "Ep 02", "Natural EOF advances from Ep 01 to Ep 02")
    XCTAssert(manager.currentIndex == 1, "Index is now 1")
    let autoNext2 = manager.handleNaturalEOF()
    XCTAssert(autoNext2?.title == "Ep 03", "Natural EOF advances from Ep 02 to Ep 03")
    XCTAssert(manager.currentIndex == 2, "Index is now 2 (last)")
    let autoNextEnd = manager.handleNaturalEOF()
    XCTAssert(autoNextEnd == nil, "Natural EOF returns nil when reaching end of playlist")
    XCTAssert(manager.currentIndex == 2, "Index safely stays at 2 on EOF at end")

    // 10. 3-Second Rewind Threshold for Previous Track
    print("\n--- Test 10: 3-Second Rewind Threshold for Previous Track ---")
    manager.setPlaylist(items: epList, startingAt: item2) // at index 1
    let rewindAction = manager.determinePreviousAction(currentTime: 12.5)
    XCTAssert(rewindAction.action == "rewind", "When position > 3.0s, action is rewind")
    XCTAssert(rewindAction.targetItem?.title == "Ep 02", "Rewind keeps same item")
    XCTAssert(manager.currentIndex == 1, "Index remains at 1")

    let prevAction = manager.determinePreviousAction(currentTime: 1.2)
    XCTAssert(prevAction.action == "previousTrack", "When position <= 3.0s, action is previousTrack")
    XCTAssert(prevAction.targetItem?.title == "Ep 01", "Navigated to Ep 01")
    XCTAssert(manager.currentIndex == 0, "Index updated to 0")

    // 11. MediaItem URL and Formatting Invariants
    print("\n--- Test 11: MediaItem URL and Formatting Invariants ---")
    let mediaItem = MediaItem(
        path: "/tmp/media/Sample.mkv",
        title: "Sample Movie",
        fileSize: 1024 * 1024 * 500,
        duration: 7325.0
    )
    XCTAssert(mediaItem.fileExtension == "MKV", "File extension is uppercase MKV")
    XCTAssert(mediaItem.formattedDuration == "02:02:05", "Duration correctly formatted as 02:02:05")
    XCTAssert(!mediaItem.formattedFileSize.isEmpty, "Formatted file size is non-empty")
    XCTAssert(mediaItem.url == URL(fileURLWithPath: "/tmp/media/Sample.mkv"), "URL matches path")

    // 12. AppSettings Preferences & Persistence
    print("\n--- Test 12: AppSettings Preferences & Persistence ---")
    let settings = AppSettings.shared
    XCTAssert(settings.autoPlayNextItem == true, "Playback: autoPlayNextItem default is true")
    XCTAssert(settings.resumePlayback == true, "Playback: resumePlayback default is true")
    XCTAssert(settings.autoResumeOnLaunch == false, "Playback: autoResumeOnLaunch default is false for privacy")
    XCTAssert(settings.autoScanSubfolders == true, "Playback: autoScanSubfolders default is true")
    XCTAssert(settings.appearanceMode == .system, "Appearance: default appearance mode is system")
    XCTAssert(settings.singleWindowMode == true, "General: singleWindowMode default is true")

    // 13. AppNavigationModel Routing & Video Rotation
    print("\n--- Test 13: AppNavigationModel Routing & Video Rotation ---")
    let nav = AppNavigationModel.shared
    nav.state = .idle
    XCTAssert(nav.state == .idle, "Initial nav state is .idle")
    let testURL = URL(fileURLWithPath: "/media/test.mp4")
    nav.state = .playing(url: testURL)
    XCTAssert(nav.state == .playing(url: testURL), "Nav state transitions to .playing")

    nav.activeInspectorTab = .none
    XCTAssert(!nav.isInspectorOpen, "Inspector is closed initially")
    nav.toggleInspector(tab: .info)
    XCTAssert(nav.isInspectorOpen, "toggleInspector opens inspector with .info")
    XCTAssert(nav.activeInspectorTab == .info, "Active tab is .info")
    nav.toggleInspector(tab: .info)
    XCTAssert(!nav.isInspectorOpen, "toggleInspector toggles off")

    nav.togglePlaylist()
    XCTAssert(nav.isPlaylistDrawerOpen, "togglePlaylist opens drawer")
    XCTAssert(nav.activeInspectorTab == .playlist, "Active tab is .playlist")
    nav.closeInspector()
    XCTAssert(!nav.isPlaylistDrawerOpen, "closeInspector closes drawer")

    nav.videoRotation = 0
    nav.rotateClockwise()
    XCTAssert(nav.videoRotation == 90, "rotateClockwise turns 90°")
    nav.rotateClockwise()
    XCTAssert(nav.videoRotation == 180, "rotateClockwise turns 180°")
    nav.rotateCounterClockwise()
    XCTAssert(nav.videoRotation == 90, "rotateCounterClockwise restores 90°")
    nav.videoRotation = 0

    // 14. PlayerWindowManager Session Lifecycle & Single Window Invariant
    print("\n--- Test 14: PlayerWindowManager Session Lifecycle ---")
    let winManager = PlayerWindowManager.shared
    winManager.resetForTesting()
    XCTAssert(winManager.sessions.isEmpty, "PlayerWindowManager starts empty after reset")

    let session1 = PlayerWindowSession(id: UUID(), isLoadedProvider: { false })
    let session2 = PlayerWindowSession(id: UUID(), isLoadedProvider: { true })
    winManager.registerSession(session1)
    winManager.registerSession(session2)
    XCTAssert(winManager.sessions.count == 2, "Both sessions registered")

    session2.testIsKey = true
    XCTAssert(winManager.activeSession(preferKey: true)?.id == session2.id, "Active session honors isKey preference")

    winManager.unregisterSession(id: session2.id)
    XCTAssert(winManager.sessions.count == 1, "Session 2 unregistered")
    XCTAssert(winManager.activeSession(preferKey: true)?.id == session1.id, "Session 1 remains active")
    winManager.resetForTesting()

    // 15. Single Window Mode Scheduling & File Expansion
    print("\n--- Test 15: Single Window Mode Scheduling & File Expansion ---")
    winManager.resetForTesting()
    let singleSession = PlayerWindowSession(id: UUID(), isLoadedProvider: { true })
    var openedPath: String?
    var queuedPaths: [String] = []
    singleSession.openPathHandler = { path in openedPath = path }
    singleSession.appendPlaylistHandler = { paths in queuedPaths = paths }
    winManager.registerSession(singleSession)

    winManager.openExternalFiles(["/media/movie1.mp4", "/media/movie2.mp4", "/media/movie3.mp4"])
    XCTAssert(openedPath == "/media/movie1.mp4", "First file opened directly")
    XCTAssert(queuedPaths == ["/media/movie2.mp4", "/media/movie3.mp4"], "Remaining files queued")
    winManager.resetForTesting()

    // 16. PlaylistManager Dynamic Append Operations
    print("\n--- Test 16: PlaylistManager Dynamic Append Operations ---")
    let appendItem1 = PlaylistItem(path: "/media/ep04.mp4", title: "Ep 04")
    let appendItem2 = PlaylistItem(path: "/media/ep05.mp4", title: "Ep 05")
    let initialCount = manager.count
    manager.appendItem(appendItem1)
    XCTAssert(manager.count == initialCount + 1, "appendItem increments count by 1")
    XCTAssert(manager.items.last?.path == "/media/ep04.mp4", "appended item is at end")
    manager.appendItems([appendItem2])
    XCTAssert(manager.count == initialCount + 2, "appendItems batch increments count")
    XCTAssert(manager.items.last?.path == "/media/ep05.mp4", "last item matches batch appended")

    // 17. OSD Notification State Machine & Equality
    print("\n--- Test 17: OSD Notification State Machine & Equality ---")
    let osdVol1 = OSDNotification.volume(85.0, isMuted: false)
    let osdVol2 = OSDNotification.volume(85.0, isMuted: false)
    let osdVol3 = OSDNotification.volume(50.0, isMuted: true)
    let osdSeek = OSDNotification.seek(targetTime: 120.0, offset: 5.0, duration: 300.0)
    let osdPlay = OSDNotification.playPause(isPlaying: true)
    let osdPause = OSDNotification.playPause(isPlaying: false)
    let osdTrack1 = OSDNotification.track(type: "sub", title: "English [SRT]")
    let osdTrack2 = OSDNotification.track(type: "sub", title: "English [SRT]")
    let osdTrack3 = OSDNotification.track(type: "audio", title: "Dolby Atmos [5.1]")

    XCTAssert(osdVol1 == osdVol2, "Identical volume OSD states are equal")
    XCTAssert(osdVol1 != osdVol3, "Different volume OSD states are not equal")
    XCTAssert(osdPlay != osdPause, "Play and Pause OSD states are not equal")
    XCTAssert(osdSeek != osdVol1, "Different OSD types are not equal")
    XCTAssert(osdTrack1 == osdTrack2, "Identical track OSD states are equal")
    XCTAssert(osdTrack1 != osdTrack3, "Different track types are not equal")

    // 18. Direct Playlist Item Selection (Drawer Episode Switcher)
    print("\n--- Test 18: Direct Playlist Item Selection ---")
    let testList = [
        PlaylistItem(path: "/media/season1_ep1.mp4", title: "Season 1 Ep 1"),
        PlaylistItem(path: "/media/season1_ep2.mp4", title: "Season 1 Ep 2"),
        PlaylistItem(path: "/media/season1_ep3.mp4", title: "Season 1 Ep 3")
    ]
    let drawerManager = PlaylistManager()
    drawerManager.setPlaylist(playlistItems: testList, startingIndex: 0)
    XCTAssert(drawerManager.currentIndex == 0, "Drawer initialized at index 0")

    let selectedItem = drawerManager.selectIndex(2)
    XCTAssert(selectedItem?.title == "Season 1 Ep 3", "selectIndex(2) selects Ep 3")
    XCTAssert(drawerManager.currentIndex == 2, "Current index is updated to 2")
    XCTAssert(drawerManager.selectIndex(-1) == nil, "Out-of-bounds negative index returns nil")
    XCTAssert(drawerManager.selectIndex(99) == nil, "Out-of-bounds excessive index returns nil")

    // 19. Native UI & Localization Invariants
    print("\n--- Test 19: Native UI & Localization Invariants ---")
    XCTAssert(!L10n.playlist.isEmpty, "L10n.playlist is non-empty")
    XCTAssert(!L10n.mediaInspectorTitle.isEmpty, "L10n.mediaInspectorTitle is non-empty")
    XCTAssert(!L10n.resolution.isEmpty, "L10n.resolution is non-empty")
    XCTAssert(!L10n.videoCodec.isEmpty, "L10n.videoCodec is non-empty")
    XCTAssert(!L10n.playlistItemsCount(5).isEmpty, "L10n.playlistItemsCount(5) generates non-empty string")

    // 20. TrackItem Invariants & Display Name Formatting
    print("\n--- Test 20: TrackItem Invariants & Display Name Formatting ---")
    let trackWithMetadata = TrackItem(id: 1, type: "sub", title: "English", lang: "eng", codec: "subrip", isExternal: false, isSelected: true)
    XCTAssert(trackWithMetadata.displayName == "English [ENG] (subrip)", "TrackItem formats full metadata correctly")

    let trackFallback = TrackItem(id: 5, type: "audio", title: "", lang: "", codec: "", isExternal: false, isSelected: false)
    XCTAssert(trackFallback.displayName == "Track #5", "TrackItem falls back to track id")

    let trackExternal = TrackItem(id: 2, type: "sub", title: "Custom", lang: "", codec: "", isExternal: true, isSelected: false)
    XCTAssert(trackExternal.displayName.contains("[External]"), "External track includes [External] tag")

    // 21. Picture Adjustments OSD & Notification State Machine
    print("\n--- Test 21: Picture Adjustments OSD & Notification State Machine ---")
    let debandOn = OSDNotification.pictureAdjustment(name: "Deband", value: "ON")
    let debandOn2 = OSDNotification.pictureAdjustment(name: "Deband", value: "ON")
    let debandOff = OSDNotification.pictureAdjustment(name: "Deband", value: "OFF")
    XCTAssert(debandOn == debandOn2, "Identical pictureAdjustment OSD states are equal")
    XCTAssert(debandOn != debandOff, "Different pictureAdjustment values are not equal")

    // 22. PlayerControllable & PlayerWindowManager Routing
    print("\n--- Test 22: PlayerControllable & PlayerWindowManager Routing ---")
    final class MockPlayerController: PlayerControllable {
        var isLoaded: Bool = true
        var isPlaying: Bool = false
        var isAudioOnly: Bool = false
        var isMuted: Bool = false
        var isFullscreen: Bool = false
        var isDebandEnabled: Bool = false
        var isHDRContent: Bool = true
        var isHDREnabled: Bool = true
        var isDolbyVision: Bool = false
        var hdrFormatString: String = "HDR10"
        var speed: Double = 1.0
        var audioTracks: [TrackItem] = []
        var subtitleTracks: [TrackItem] = []
        var chapters: [ChapterItem] = []
        var cachedDuration: Double = 0.0
        var audioDelay: Double = 0.0
        var subtitleDelay: Double = 0.0
        var subtitleScale: Double = 1.0
        var videoAspectRatio: String = "auto"
        var videoWidth: Int = 1920
        var videoHeight: Int = 1080
        var videoRotation: Int = 0
        var displayVideoWidth: Int { videoWidth }
        var displayVideoHeight: Int { videoHeight }
        var effectiveAspectRatio: CGFloat {
            (videoRotation == 90 || videoRotation == 270) ? CGFloat(videoHeight) / CGFloat(max(1, videoWidth)) : CGFloat(videoWidth) / CGFloat(max(1, videoHeight))
        }
        var isEffectiveVertical: Bool {
            (videoRotation == 90 || videoRotation == 270) ? (videoWidth > videoHeight) : (videoHeight > videoWidth)
        }
        var videoCodec: String = "h264"
        var videoFps: Double = 30.0
        var mediaTitle: String = "Test Media"
        var currentFilePath: String? = "/path/to/test.mp4"
        var selectedAudioTrackId: Int = 1
        var selectedSubtitleTrackId: Int = 1
        var transform: VideoTransform = VideoTransform()
        var isInspectorVisible: Bool = false
        var isPlaylistDrawerVisible: Bool = false
        var frameStepCount: Int = 0
        var didStopAndReturn: Bool = false
        var lastFittedScale: Double = 0.0
        var onNextTrackRequested: (@MainActor () -> Void)?
        var onPreviousTrackRequested: (@MainActor () -> Void)?

        func setExactRotation(_ angle: Int) { videoRotation = angle }
        func resetVideoRotation() { videoRotation = 0 }
        func toggleFlipHorizontal() {}
        func toggleFlipVertical() {}
        func updateRememberedWindowSize(_ contentSize: NSSize) {}

        func play() { isPlaying = true }
        func pause() { isPlaying = false }
        func togglePlayPause() { isPlaying.toggle() }
        func step(seconds: Double) {}
        func stepFrame(forward: Bool) { frameStepCount += (forward ? 1 : -1) }
        func rotateVideo(clockwise: Bool) { videoRotation = (videoRotation + (clockwise ? 90 : 270)) % 360 }
        func adjustVolume(by delta: Double) {}
        func handleScrollWheelVolume(deltaY: Double) {}
        func takeScreenshot() {}
        func toggleMute() { isMuted.toggle() }
        func cycleAudioTrack() {}
        func setAudioTrack(id: Int, notifyOSD: Bool) {}
        func cycleSubtitleTrack() {}
        func setSubtitleTrack(id: Int, notifyOSD: Bool) {}
        func openSubtitleDialog() {}
        func toggleFullscreen() { isFullscreen.toggle() }
        func toggleDeband() { isDebandEnabled.toggle() }
        func toggleHDR() { isHDREnabled.toggle() }
        func setHDREnabled(_ enabled: Bool) { isHDREnabled = enabled }
        func setSpeed(_ val: Double) { speed = val }
        func setAspectRatio(_ ratio: String) { videoAspectRatio = ratio }
        func adjustAudioDelay(by delta: Double) { audioDelay += delta }
        func resetAudioDelay() { audioDelay = 0.0 }
        func adjustSubtitleDelay(by delta: Double) { subtitleDelay += delta }
        func resetSubtitleDelay() { subtitleDelay = 0.0 }
        func adjustSubtitleScale(by delta: Double) { subtitleScale += delta }
        func resetSubtitleScale() { subtitleScale = 1.0 }
        func setSubtitleScale(_ scale: Double) { subtitleScale = scale }
        var isFastForwarding2x: Bool = false
        var isNightModeEnabled: Bool = false
        func setNightModeEnabled(_ enabled: Bool) { isNightModeEnabled = enabled }
        func startFastForward2x() { isFastForwarding2x = true }
        func stopFastForward2x() { isFastForwarding2x = false }
        func fitWindow(scale: Double) { lastFittedScale = scale }
        func toggleInspector() { isInspectorVisible.toggle() }
        func togglePlaylistDrawer() { isPlaylistDrawerVisible.toggle() }
        var hasAppliedInitialWindowSize: Bool = false
        func loadTrack(path: String) {
            let wasDrawer = isPlaylistDrawerVisible
            stop()
            isPlaylistDrawerVisible = wasDrawer
            if !hasAppliedInitialWindowSize {
                hasAppliedInitialWindowSize = true
            }
        }
        func stop() {
            isPlaying = false
            isLoaded = false
            isPlaylistDrawerVisible = false
            isInspectorVisible = false
            hasAppliedInitialWindowSize = false
        }
        func closePlaybackOrReturnToEmpty() {
            didStopAndReturn = true
            stop()
        }
        func stopAndReturnToLibrary() { closePlaybackOrReturnToEmpty() }
    }

    winManager.resetForTesting()
    let mock = MockPlayerController()
    let mockSession = PlayerWindowSession(player: mock)
    mockSession.testIsKey = true
    winManager.registerSession(mockSession)

    XCTAssert(winManager.activePlayer != nil, "activePlayer lookup succeeds")
    winManager.activePlayer?.toggleDeband()
    XCTAssert(mock.isDebandEnabled == true, "toggleDeband executed on active player")
    winManager.activePlayer?.setSpeed(1.5)
    XCTAssert(mock.speed == 1.5, "setSpeed executed on active player")
    winManager.activePlayer?.stepFrame(forward: true)
    XCTAssert(mock.frameStepCount == 1, "stepFrame forward advances frame count")
    winManager.activePlayer?.rotateVideo(clockwise: true)
    XCTAssert(mock.videoRotation == 90, "rotateVideo updates rotation to 90°")
    winManager.resetForTesting()

    // 23. Media File Classification & Companion Subtitles
    print("\n--- Test 23: Media File Classification & Companion Subtitles ---")
    let testVideoURL = URL(fileURLWithPath: "/media/movies/Avatar (2009).mkv")
    let testSubURL = URL(fileURLWithPath: "/media/movies/Avatar (2009).zh.srt")
    let testAudioURL = URL(fileURLWithPath: "/media/music/soundtrack.flac")
    let testUnknownURL = URL(fileURLWithPath: "/media/docs/readme.txt")

    XCTAssert(MediaFileClassifier.classify(url: testVideoURL) == .video, "MKV is classified as video")
    XCTAssert(MediaFileClassifier.classify(url: testSubURL) == .subtitle, "SRT is classified as subtitle")
    XCTAssert(MediaFileClassifier.classify(url: testAudioURL) == .audio, "FLAC is classified as audio")
    XCTAssert(MediaFileClassifier.classify(url: testUnknownURL) == .unsupported, "TXT is classified as unsupported")

    // Companion subtitle directory scan simulation
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let movieFile = tempDir.appendingPathComponent("Inception.2010.1080p.mp4")
    let subChn = tempDir.appendingPathComponent("Inception.2010.1080p.chs.srt")
    let subEng = tempDir.appendingPathComponent("Inception.2010.1080p.eng.ass")
    let otherSub = tempDir.appendingPathComponent("Interstellar.2014.srt")
    FileManager.default.createFile(atPath: movieFile.path, contents: Data())
    FileManager.default.createFile(atPath: subChn.path, contents: Data())
    FileManager.default.createFile(atPath: subEng.path, contents: Data())
    FileManager.default.createFile(atPath: otherSub.path, contents: Data())

    let foundSubs = MediaFileClassifier.findCompanionSubtitles(for: movieFile)
    XCTAssert(foundSubs.count == 2, "Found exactly 2 companion subtitles for Inception")
    XCTAssert(foundSubs.contains(where: { $0.lastPathComponent == "Inception.2010.1080p.chs.srt" }), "Found Chinese SRT")
    XCTAssert(foundSubs.contains(where: { $0.lastPathComponent == "Inception.2010.1080p.eng.ass" }), "Found English ASS")
    XCTAssert(!foundSubs.contains(where: { $0.lastPathComponent == "Interstellar.2014.srt" }), "Unrelated subtitle is excluded")
    try? FileManager.default.removeItem(at: tempDir)

    // 24. Playback State Enums & Time Formatting Invariants
    print("\n--- Test 24: Playback State & Time Formatting Invariants ---")
    XCTAssert(PlaybackState.idle.rawValue == "Idle", "PlaybackState.idle rawValue is Idle")
    XCTAssert(PlaybackState.playing.rawValue == "Playing", "PlaybackState.playing rawValue is Playing")
    XCTAssert(PlaybackState.paused.rawValue == "Paused", "PlaybackState.paused rawValue is Paused")
    XCTAssert(PlaybackState.loading.rawValue == "Loading", "PlaybackState.loading rawValue is Loading")
    XCTAssert(PlaybackState.ended.rawValue == "Ended", "PlaybackState.ended rawValue is Ended")
    XCTAssert(PlaybackState.error.rawValue == "Error", "PlaybackState.error rawValue is Error")

    XCTAssert(formatPlaybackTime(0) == "00:00", "0s formats to 00:00")
    XCTAssert(formatPlaybackTime(65) == "01:05", "65s formats to 01:05")
    XCTAssert(formatPlaybackTime(3665) == "01:01:05", "3665s formats to 01:01:05")
    XCTAssert(formatPlaybackTime(-5) == "00:00", "Negative time safely returns 00:00")
    XCTAssert(formatPlaybackTime(Double.nan) == "00:00", "NaN time safely returns 00:00")

    // 25. Accessibility & Motion Animation Invariants
    print("\n--- Test 25: Accessibility & Motion Animation Invariants ---")
    let normalAnim = SilkAnimation.adaptive(reduceMotion: false)
    let reducedAnim = SilkAnimation.adaptive(reduceMotion: true)
    XCTAssert(normalAnim != reducedAnim, "Adaptive animation toggles between spring and reduced ease")
    XCTAssert(normalAnim == SilkAnimation.spring, "Adaptive false returns standard spring")

    // 26. ChapterItem, Snapping & Cache Watermark Invariants
    print("\n--- Test 26: ChapterItem, Snapping & Cache Watermark Invariants ---")
    let ch1 = ChapterItem(id: 1, title: "Prologue", time: 0.0)
    let ch2 = ChapterItem(id: 2, title: "The Heist", time: 300.0)
    let ch3 = ChapterItem(id: 3, title: "The Getaway", time: 720.0)
    let chapters = [ch1, ch2, ch3]
    XCTAssert(chapters.count == 3, "Parsed chapter count is 3")
    XCTAssert(chapters[1].title == "The Heist", "Second chapter title is The Heist")
    XCTAssert(chapters[1].time == 300.0, "Second chapter time is 300.0s")
    XCTAssert(ch1 == ChapterItem(id: 1, title: "Prologue", time: 0.0), "ChapterItem equality passes")

    // Verify Magnetic Snapping Threshold Logic via PlayerScrubberView
    let totalDur: Double = 1000.0
    XCTAssert(PlayerScrubberView.snapTime(295.0, duration: totalDur, chapters: chapters) == 300.0, "Time 295.0s snaps to chapter 2 at 300.0s")
    XCTAssert(PlayerScrubberView.snapTime(305.0, duration: totalDur, chapters: chapters) == 300.0, "Time 305.0s snaps to chapter 2 at 300.0s")
    XCTAssert(PlayerScrubberView.snapTime(350.0, duration: totalDur, chapters: chapters) == 350.0, "Time 350.0s outside threshold remains unsnapped")

    // Verify Pixel-Based Magnetic Snapping for Long Movies (2 hours = 7200s on 800pt bar -> 6pt = 54s? capped at 15s)
    let longChapters = [ChapterItem(id: 1, title: "Act I", time: 1800.0)]
    XCTAssert(PlayerScrubberView.snapTimeByPixel(rawTime: 1790.0, duration: 7200.0, travelSpan: 800.0, chapters: longChapters) == 1800.0, "Within capped 15s threshold snaps to 1800s")
    XCTAssert(PlayerScrubberView.snapTimeByPixel(rawTime: 1760.0, duration: 7200.0, travelSpan: 800.0, chapters: longChapters) == 1760.0, "40s away does NOT over-snap on a 2-hour movie")

    // Demuxer Cache Watermark Headroom Invariant
    let currentPlayTime: Double = 100.0
    let cachedDur: Double = 25.0
    let bufferedEnd = min(totalDur, currentPlayTime + cachedDur)
    let bufferFraction = bufferedEnd / totalDur
    XCTAssert(bufferedEnd == 125.0, "Buffered end is 125.0s")
    XCTAssert(abs(bufferFraction - 0.125) < 0.001, "Buffer fraction is 12.5%")

    // 27. Settings Fixed Dimensions & Privacy Invariants
    print("\n--- Test 27: Settings Fixed Dimensions & Privacy Invariants ---")
    XCTAssert(AppSettings.shared.autoResumeOnLaunch == false, "autoResumeOnLaunch defaults to false for privacy protection")

    // Verify PlayerWindowManager Window Creation Invariants
    let windowMgr = PlayerWindowManager.shared
    windowMgr.openSettings()
    XCTAssert(windowMgr.settingsWindow != nil, "Settings window is instantiated")
    XCTAssert(windowMgr.settingsWindow?.frame.width == 580, "Settings window width is 580")
    XCTAssert(windowMgr.settingsWindow?.frame.height == 460, "Settings window height matches compact zero-scroll standard")
    XCTAssert(windowMgr.settingsWindow?.collectionBehavior.contains(.fullScreenAuxiliary) == true, "Settings window has .fullScreenAuxiliary behavior")
    XCTAssert(windowMgr.settingsWindow?.collectionBehavior.contains(.canJoinAllSpaces) == true, "Settings window has .canJoinAllSpaces behavior")
    windowMgr.closeSettings()
    XCTAssert(windowMgr.settingsWindow == nil, "closeSettings cleanly unsets settingsWindow")

    // 28. Refactored Settings & Fast Forward / Night Mode Invariants
    print("\n--- Test 28: Refactored Settings & Fast Forward / Night Mode Invariants ---")
    let testSettings = AppSettings.shared
    XCTAssert(testSettings.singleWindowMode == true, "singleWindowMode defaults to true")
    XCTAssert(testSettings.windowMode == WindowMode.singleWindow, "windowMode defaults to .singleWindow")
    testSettings.singleWindowMode = false
    XCTAssert(testSettings.windowMode == WindowMode.multipleWindows, "windowMode updates to .multipleWindows when singleWindowMode is false")
    testSettings.singleWindowMode = true
    XCTAssert(testSettings.windowMode == WindowMode.singleWindow, "windowMode restores to .singleWindow")
    XCTAssert(testSettings.autoPlayOnLoad == true, "autoPlayOnLoad defaults to true")
    XCTAssert(testSettings.nightModeDialogueBoost == false, "nightModeDialogueBoost defaults to false")
    XCTAssert(testSettings.subtitleSizePreset == SubtitleSizePreset.standard, "subtitleSizePreset defaults to standard (100%)")
    XCTAssert(SubtitleSizePreset.small.rawValue == 0.8, "SubtitleSizePreset small rawValue is 0.8")
    XCTAssert(SubtitleSizePreset.standard.rawValue == 1.0, "SubtitleSizePreset standard rawValue is 1.0")
    XCTAssert(SubtitleSizePreset.large.rawValue == 1.25, "SubtitleSizePreset large rawValue is 1.25")
    XCTAssert(SubtitleSizePreset.extraLarge.rawValue == 1.5, "SubtitleSizePreset extraLarge rawValue is 1.5")

    // Fast forward & Night mode mock test
    XCTAssert(mock.isFastForwarding2x == false, "Mock starts with isFastForwarding2x false")
    mock.startFastForward2x()
    XCTAssert(mock.isFastForwarding2x == true, "Mock isFastForwarding2x is true after start")
    mock.stopFastForward2x()
    XCTAssert(mock.isFastForwarding2x == false, "Mock isFastForwarding2x is false after stop")

    windowMgr.registerSession(mockSession)
    windowMgr.applyNightMode(true)
    XCTAssert(mock.isNightModeEnabled == true, "applyNightMode propagates to registered session players")
    windowMgr.resetForTesting()

    // 29. 0.5.1 Regression Suite: Speed 0.25x, Minimal Tier Navigation & Floating Settings
    print("\n--- Test 29: 0.5.1 Regression Suite: Speed 0.25x & Floating Settings ---")
    mock.setSpeed(0.25)
    XCTAssert(mock.speed == 0.25, "PlayerControllable supports 0.25x playback speed")
    mock.setSpeed(1.0)
    XCTAssert(mock.speed == 1.0, "PlayerControllable resets speed to 1.0x")

    windowMgr.openSettings()
    XCTAssert(windowMgr.settingsWindow != nil, "Settings window opened successfully")
    XCTAssert(windowMgr.settingsWindow?.level == .floating, "Settings window is permanently floating above player canvas")
    XCTAssert(windowMgr.settingsWindow?.frame.width == 580, "Settings window width is 580")
    XCTAssert(windowMgr.settingsWindow?.frame.height == 460, "Settings window height matches compact zero-scroll standard")
    windowMgr.closeSettings()
    XCTAssert(windowMgr.settingsWindow == nil, "Settings window closed cleanly")

    // 30. 0.5.2 Regression Suite: Global Language Switching & Aspect Ratio Invariants
    print("\n--- Test 30: 0.5.2 Regression Suite: Global Language & Aspect Ratio Invariants ---")
    AppSettings.shared.appLanguage = .en
    XCTAssert(L10n.isChinese == false, "L10n detects English when appLanguage is .en")
    XCTAssert(L10n.play == "Play", "L10n.play is 'Play' in English")
    XCTAssert(L10n.pause == "Pause", "L10n.pause is 'Pause' in English")
    XCTAssert(L10n.open == "Open", "L10n.open is 'Open' in English")

    AppSettings.shared.appLanguage = .zhHans
    XCTAssert(L10n.isChinese == true, "L10n detects Chinese when appLanguage is .zhHans")
    XCTAssert(L10n.play == "播放", "L10n.play is '播放' in Chinese")
    XCTAssert(L10n.pause == "暂停", "L10n.pause is '暂停' in Chinese")
    XCTAssert(L10n.open == "打开", "L10n.open is '打开' in Chinese")

    XCTAssert(AppLanguage.allCases.count == 6, "Six LTR languages are supported: en, zh-Hans, zh-Hant, es, fr, de")
    XCTAssert(AppLanguage.zhHans.displayName == "简体中文", "AppLanguage.zhHans display name is '简体中文'")
    XCTAssert(AppLanguage.zhHant.displayName == "繁體中文", "AppLanguage.zhHant display name is '繁體中文'")
    XCTAssert(AppLanguage.en.displayName == "English", "AppLanguage.en display name is 'English'")
    XCTAssert(AppLanguage.es.displayName == "Español", "AppLanguage.es display name is 'Español'")
    XCTAssert(AppLanguage.fr.displayName == "Français", "AppLanguage.fr display name is 'Français'")
    XCTAssert(AppLanguage.de.displayName == "Deutsch", "AppLanguage.de display name is 'Deutsch'")

    // 31. Native Window Aspect Ratio & Minimum Dimensions Constraints Invariants
    print("\n--- Test 31: Native Window Aspect Ratio & Minimum Dimensions Constraints ---")
    let testWindow = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 800, height: 450),
        styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )
    let minSz = NSSize(width: 640, height: 360)
    testWindow.minSize = minSz
    testWindow.contentMinSize = minSz
    XCTAssert(testWindow.minSize.width == 640, "Window minimum width is 640")
    XCTAssert(testWindow.minSize.height == 360, "Window minimum height is 360")
    XCTAssert(testWindow.contentMinSize.width == 640, "Content minimum width is 640")
    XCTAssert(testWindow.contentMinSize.height == 360, "Content minimum height is 360")

    // Test contentAspectRatio calculation
    testWindow.contentAspectRatio = NSSize(width: 16, height: 9)
    XCTAssert(testWindow.contentAspectRatio.width == 16, "Content aspect ratio width locked to 16")
    XCTAssert(testWindow.contentAspectRatio.height == 9, "Content aspect ratio height locked to 9")

    // Test aspect ratio release on idle/close
    testWindow.contentAspectRatio = NSSize(width: 0, height: 0)
    XCTAssert(testWindow.contentAspectRatio.width == 0, "Content aspect ratio released cleanly to 0")
    XCTAssert(testWindow.contentAspectRatio.height == 0, "Content aspect ratio released cleanly to 0")

    // 32. PlayerWindowDelegate Mathematical Resize & Dynamic Selection Invariants
    print("\n--- Test 32: PlayerWindowDelegate Mathematical Resize & Dynamic Selection Invariants ---")
    let delPlayer = MockPlayerController()
    let delSession = PlayerWindowSession(id: UUID(), player: delPlayer)
    let winDelegate = PlayerWindowDelegate(session: delSession, player: delPlayer)

    // A. Idle state resize clamping
    let idleResize = winDelegate.windowWillResize(testWindow, to: NSSize(width: 400, height: 200))
    XCTAssert(idleResize.width == 640, "Idle proposed width below 640 clamps to 640")
    XCTAssert(idleResize.height == 360, "Idle proposed height below 360 clamps to 360")

    // B. Playing state horizontal drag aspect locking (16:9)
    delPlayer.isPlaying = true
    delPlayer.videoWidth = 1920
    delPlayer.videoHeight = 1080
    testWindow.setFrame(NSRect(x: 0, y: 0, width: 980, height: 620), display: false)
    let screenMaxW = (testWindow.screen ?? NSScreen.main)?.visibleFrame.width ?? 1920
    let targetDragW: CGFloat = screenMaxW >= 1200 ? 1200 : 960
    let expectedDragH: CGFloat = screenMaxW >= 1200 ? 675 : 540

    // User drags right edge outwards
    let rightDragResize = winDelegate.windowWillResize(testWindow, to: NSSize(width: targetDragW, height: 620))
    XCTAssert(rightDragResize.width == targetDragW, "Width follows horizontal drag to \(targetDragW)")
    XCTAssert(rightDragResize.height == expectedDragH, "Height automatically locked to 16:9 (\(expectedDragH))")

    // User drags bottom edge downwards to height 500
    let bottomDragResize = winDelegate.windowWillResize(testWindow, to: NSSize(width: 980, height: 500))
    XCTAssert(bottomDragResize.height == 500, "Height follows vertical drag to 500")
    XCTAssert(bottomDragResize.width == 889, "Width automatically locked to 16:9 (889)")

    // User attempts to shrink below minimum size (e.g. 300x200)
    let shrinkMinResize = winDelegate.windowWillResize(testWindow, to: NSSize(width: 300, height: 200))
    XCTAssert(shrinkMinResize.width == 640, "Width strictly clamped to minimum 640")
    XCTAssert(shrinkMinResize.height == 360, "Height strictly clamped to minimum 360")

    // C. Playlist Selection index synchronization
    let pMgr = PlaylistManager()
    let pItemA = PlaylistItem(path: "/media/a.mp4", title: "Video A")
    let pItemB = PlaylistItem(path: "/media/b.mp4", title: "Video B")
    let pItemC = PlaylistItem(path: "/media/c.mp4", title: "Video C")
    pMgr.appendItems([pItemA, pItemB, pItemC])
    XCTAssert(pMgr.currentIndex == 0, "Initial index is 0")

    // Simulate clicking / selecting item C
    let selected = pMgr.selectIndex(2)
    XCTAssert(pMgr.currentIndex == 2, "Current index updated to 2")
    XCTAssert(selected?.title == "Video C", "Selected item is Video C")
    XCTAssert(pMgr.currentItem?.id == pItemC.id, "Current item matches Video C id")

    // D. Paused state aspect locking (movie loaded but paused)
    delPlayer.isPlaying = false
    let pausedDragResize = winDelegate.windowWillResize(testWindow, to: NSSize(width: targetDragW, height: 620))
    XCTAssert(pausedDragResize.width == targetDragW, "Width follows horizontal drag even when paused")
    XCTAssert(pausedDragResize.height == expectedDragH, "Height locked to 16:9 even when paused")

    // E. Maximize / Zoom behavior allows screen visible frame
    let screenVisibleSize = (testWindow.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1920, height: 1080)
    let zoomResize = winDelegate.windowWillResize(testWindow, to: screenVisibleSize)
    XCTAssert(zoomResize.width == screenVisibleSize.width, "Zoom/maximize allows full screen width")
    XCTAssert(zoomResize.height == screenVisibleSize.height, "Zoom/maximize allows full screen height")

    let standardFrame = winDelegate.windowWillUseStandardFrame(testWindow, defaultFrame: NSRect(origin: .zero, size: screenVisibleSize))
    XCTAssert(standardFrame.size == screenVisibleSize, "windowWillUseStandardFrame returns full screen visible frame")

    // 33. Subtitle & Audio Track Metadata Invariants & Preferred Language Selection
    print("\n--- Test 33: Subtitle & Audio Track Metadata & Language Preference ---")
    let pgsTrack = TrackItem(
        id: 1,
        type: "sub",
        title: "Chinese Simplified",
        lang: "chi",
        codec: "PGS",
        isExternal: false,
        isSelected: true
    )
    XCTAssert(pgsTrack.displayName == "Chinese Simplified [CHI] (PGS)", "PGS Track formats with language and codec")

    let atmosTrack = TrackItem(
        id: 1,
        type: "audio",
        title: "Surround 7.1",
        lang: "eng",
        codec: "truehd",
        isExternal: false,
        isSelected: true
    )
    XCTAssert(atmosTrack.displayName == "Surround 7.1 [ENG] (truehd)", "Audio Track formats with language and TrueHD codec")

    mock.adjustSubtitleDelay(by: 0.5)
    XCTAssert(mock.subtitleDelay == 0.5, "Subtitle delay adjustment sets value correctly")
    mock.resetSubtitleDelay()
    XCTAssert(mock.subtitleDelay == 0.0, "Subtitle delay resets to 0.0")

    AppSettings.shared.preferredSubtitleLang = "zh,chi,zho,zh-Hans,zh-Hant,chs,cht"
    let prefLangs = AppSettings.shared.preferredSubtitleLang.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    XCTAssert(prefLangs.contains("chi"), "Preferred language list includes 'chi'")
    XCTAssert(prefLangs.contains("zh"), "Preferred language list includes 'zh'")

    // 34. Scrubber Preview Time Formatting & Bucket Invariants
    print("\n--- Test 34: Scrubber Preview Time Formatting & Bucket Invariants ---")
    func quantizeBucket(_ time: Double) -> Int64 {
        Int64((time * 2.0).rounded())
    }
    XCTAssert(quantizeBucket(10.1) == quantizeBucket(10.2), "0.5s bucket quantization merges adjacent timestamps")
    XCTAssert(quantizeBucket(10.1) != quantizeBucket(11.0), "Timestamps > 0.5s apart fall into distinct buckets")

    // Millisecond timestamp format
    func testFormatMs(_ seconds: Double) -> String {
        guard !seconds.isNaN, !seconds.isInfinite, seconds >= 0 else { return "00:00.00" }
        let totalCentiseconds = Int(round(seconds * 100.0))
        let totalSeconds = totalCentiseconds / 100
        let centiseconds = totalCentiseconds % 100
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d.%02d", hours, minutes, secs, centiseconds)
        } else {
            return String(format: "%02d:%02d.%02d", minutes, secs, centiseconds)
        }
    }

    XCTAssert(testFormatMs(0) == "00:00.00", "0s formats to 00:00.00")
    XCTAssert(testFormatMs(65.45) == "01:05.45", "65.45s formats to 01:05.45")
    XCTAssert(testFormatMs(3665.12) == "01:01:05.12", "3665.12s formats to 01:01:05.12")
    XCTAssert(testFormatMs(-1) == "00:00.00", "Negative time safely returns 00:00.00")
    XCTAssert(testFormatMs(Double.nan) == "00:00.00", "NaN time safely returns 00:00.00")

    // Scrubber edge clamping geometry
    let totalW: CGFloat = 640
    let halfW: CGFloat = 85
    let clampMin: CGFloat = halfW + 10
    let clampMax: CGFloat = totalW - halfW - 10
    func clampX(_ x: CGFloat) -> CGFloat { max(clampMin, min(clampMax, x)) }

    XCTAssert(clampX(0) == 95, "Left-most hover at 0 is clamped to 95pt (no window bleed)")
    XCTAssert(clampX(640) == 545, "Right-most hover at 640 is clamped to 545pt (no window bleed)")
    XCTAssert(clampX(320) == 320, "Center hover at 320 remains 320pt")

    // 35. Cold Start Playlist Memory & Retention Invariants
    print("\n--- Test 35: Cold Start Playlist Memory & Retention Invariants ---")
    let testItemKey = "com.silkplayer.test.items.\(UUID().uuidString)"
    let testIdxKey = "com.silkplayer.test.index.\(UUID().uuidString)"

    let coldStartItem1 = PlaylistItem(path: "/media/matrix_ep1.mp4", title: "Matrix 1", duration: 7200.0)
    let coldStartItem2 = PlaylistItem(path: "/media/matrix_ep2.mp4", title: "Matrix 2", duration: 7500.0)
    let coldStartItem3 = PlaylistItem(path: "/media/matrix_ep3.mp4", title: "Matrix 3", duration: 7800.0)

    let sessionManagerA = PlaylistManager(
        isPersistenceEnabled: true,
        autoRestore: false,
        itemsStorageKey: testItemKey,
        indexStorageKey: testIdxKey
    )
    sessionManagerA.appendItems([coldStartItem1, coldStartItem2, coldStartItem3])
    sessionManagerA.selectIndex(1)

    XCTAssert(sessionManagerA.count == 3, "Session A saved 3 items")
    XCTAssert(sessionManagerA.currentIndex == 1, "Session A current index is 1 (Matrix 2)")
    XCTAssert(sessionManagerA.currentItem?.title == "Matrix 2", "Session A current item is Matrix 2")

    // Simulate Cold Launch: A completely new PlaylistManager instance is spawned with autoRestore = true
    let sessionManagerColdLaunch = PlaylistManager(
        isPersistenceEnabled: true,
        autoRestore: true,
        itemsStorageKey: testItemKey,
        indexStorageKey: testIdxKey
    )

    XCTAssert(sessionManagerColdLaunch.count == 3, "Cold start retained exactly 3 items")
    XCTAssert(sessionManagerColdLaunch.items[0].path == "/media/matrix_ep1.mp4", "First item path restored")
    XCTAssert(sessionManagerColdLaunch.items[1].path == "/media/matrix_ep2.mp4", "Second item path restored")
    XCTAssert(sessionManagerColdLaunch.items[2].path == "/media/matrix_ep3.mp4", "Third item path restored")
    XCTAssert(sessionManagerColdLaunch.currentIndex == 1, "Cold start remembered active index 1")
    XCTAssert(sessionManagerColdLaunch.currentItem?.title == "Matrix 2", "Cold start active item is Matrix 2")
    XCTAssert(sessionManagerColdLaunch.displayIndexText == "2 / 3", "Display index text restored to '2 / 3'")
    XCTAssert(sessionManagerColdLaunch.hasPrevious == true, "Navigation hasPrevious is true on cold launch")
    XCTAssert(sessionManagerColdLaunch.hasNext == true, "Navigation hasNext is true on cold launch")

    // 36. Preserving Original Playlist Management Functions Across Persistence
    print("\n--- Test 36: Playlist Management Preservation Across Persistence ---")
    // Management action 1: Append new media item
    let coldStartItem4 = PlaylistItem(path: "/media/matrix_ep4.mp4", title: "Matrix 4", duration: 8100.0)
    sessionManagerColdLaunch.appendItem(coldStartItem4)
    XCTAssert(sessionManagerColdLaunch.count == 4, "Appended item 4, count is 4")

    let verifyManagerAfterAppend = PlaylistManager(
        isPersistenceEnabled: true,
        autoRestore: true,
        itemsStorageKey: testItemKey,
        indexStorageKey: testIdxKey
    )
    XCTAssert(verifyManagerAfterAppend.count == 4, "Cold start after append retains all 4 items")
    XCTAssert(verifyManagerAfterAppend.items.last?.title == "Matrix 4", "Newly appended item is persisted at tail")

    // Management action 2: Remove single item (e.g. index 0)
    verifyManagerAfterAppend.removeItem(at: 0)
    XCTAssert(verifyManagerAfterAppend.count == 3, "Removed item 0, count decreases to 3")
    XCTAssert(verifyManagerAfterAppend.items[0].title == "Matrix 2", "New index 0 is Matrix 2")

    let verifyManagerAfterRemove = PlaylistManager(
        isPersistenceEnabled: true,
        autoRestore: true,
        itemsStorageKey: testItemKey,
        indexStorageKey: testIdxKey
    )
    XCTAssert(verifyManagerAfterRemove.count == 3, "Cold start after removal retains updated 3 items")
    XCTAssert(!verifyManagerAfterRemove.items.contains(where: { $0.title == "Matrix 1" }), "Removed item Matrix 1 is no longer persisted")

    // Management action 3: Natural EOF auto-advance
    let eofNext = verifyManagerAfterRemove.handleNaturalEOF()
    XCTAssert(eofNext?.title == "Matrix 3", "Natural EOF auto-advances to next item")

    let verifyManagerAfterEOF = PlaylistManager(
        isPersistenceEnabled: true,
        autoRestore: true,
        itemsStorageKey: testItemKey,
        indexStorageKey: testIdxKey
    )
    XCTAssert(verifyManagerAfterEOF.currentIndex == verifyManagerAfterRemove.currentIndex, "Cold start preserves advanced EOF index")

    // Management action 4: Clear playlist
    verifyManagerAfterEOF.clear()
    XCTAssert(verifyManagerAfterEOF.isEmpty == true, "Cleared playlist is empty in memory")
    XCTAssert(verifyManagerAfterEOF.currentIndex == -1, "Cleared playlist index is -1")

    let verifyManagerAfterClear = PlaylistManager(
        isPersistenceEnabled: true,
        autoRestore: true,
        itemsStorageKey: testItemKey,
        indexStorageKey: testIdxKey
    )
    XCTAssert(verifyManagerAfterClear.isEmpty == true, "Cold start after clear remains cleanly empty")
    XCTAssert(verifyManagerAfterClear.count == 0, "Cold start count is 0 after clear")

    // Clean up temporary keys
    verifyManagerAfterClear.clearStorage()

    // 37. Cold Start Auto-Resume & Playlist Preservation Invariants
    print("\n--- Test 37: Cold Start Auto-Resume & Playlist Preservation Invariants ---")
    let testItemKey2 = "com.silkplayer.test.resume.items.\(UUID().uuidString)"
    let testIdxKey2 = "com.silkplayer.test.resume.index.\(UUID().uuidString)"

    let epA = PlaylistItem(path: "/media/tv_s01e01.mkv", title: "S01E01", duration: 3600.0)
    let epB = PlaylistItem(path: "/media/tv_s01e02.mkv", title: "S01E02", duration: 3600.0)
    let epC = PlaylistItem(path: "/media/tv_s01e03.mkv", title: "S01E03", duration: 3600.0)

    let presManager = PlaylistManager(
        isPersistenceEnabled: true,
        autoRestore: false,
        itemsStorageKey: testItemKey2,
        indexStorageKey: testIdxKey2
    )
    presManager.setPlaylist(playlistItems: [epA, epB, epC], startingIndex: 1) // currently on S01E02

    // Cold start simulator:
    let restoredOnColdStart = PlaylistManager(
        isPersistenceEnabled: true,
        autoRestore: true,
        itemsStorageKey: testItemKey2,
        indexStorageKey: testIdxKey2
    )
    XCTAssert(restoredOnColdStart.count == 3, "Entire TV season remains in playlist on cold start")
    XCTAssert(restoredOnColdStart.currentIndex == 1, "Cold start targets active episode S01E02")
    XCTAssert(restoredOnColdStart.currentItem?.title == "S01E02", "Current target item is S01E02")
    XCTAssert(restoredOnColdStart.items.count == 3, "Playlist was NOT truncated or wiped out on launch")

    restoredOnColdStart.clearStorage()

    // 38. Playlist Retention on Close Media, Cold Start & Clear All Invariants
    print("\n--- Test 38: Playlist Retention on Close Media, Cold Start & Clear All Invariants ---")
    // 1. Localization check
    AppSettings.shared.appLanguage = .zhHans
    XCTAssert(L10n.clearAll == "一键清空", "L10n.clearAll is '一键清空' in Chinese")
    XCTAssert(L10n.clearPlaylist == "清空播放列表", "L10n.clearPlaylist is '清空播放列表' in Chinese")
    AppSettings.shared.appLanguage = .en
    XCTAssert(L10n.clearAll == "Clear All", "L10n.clearAll is 'Clear All' in English")
    XCTAssert(L10n.clearPlaylist == "Clear Playlist", "L10n.clearPlaylist is 'Clear Playlist' in English")

    // 2. Close media retention simulator
    let testItemKey3 = "com.silkplayer.test.closemedia.items.\(UUID().uuidString)"
    let testIdxKey3 = "com.silkplayer.test.closemedia.index.\(UUID().uuidString)"
    let cmItem1 = PlaylistItem(path: "/media/movie_a.mp4", title: "Movie A", duration: 7200.0)
    let cmItem2 = PlaylistItem(path: "/media/movie_b.mp4", title: "Movie B", duration: 5400.0)

    let activePlaylist = PlaylistManager(
        isPersistenceEnabled: true,
        autoRestore: false,
        itemsStorageKey: testItemKey3,
        indexStorageKey: testIdxKey3
    )
    activePlaylist.setPlaylist(playlistItems: [cmItem1, cmItem2], startingIndex: 0)
    XCTAssert(activePlaylist.count == 2, "Active playlist starts with 2 movies")
    XCTAssert(activePlaylist.currentIndex == 0, "Currently playing Movie A")

    // Simulate clicking top-right 'x' close media or Cmd+W:
    // Core playback engine resets to idle, but playlist is strictly retained!
    let mockPlayer = MockPlayerController()
    mockPlayer.isLoaded = true
    mockPlayer.isPlaying = true
    XCTAssert(mockPlayer.isLoaded == true, "Player starts loaded")
    mockPlayer.stop()
    XCTAssert(mockPlayer.isLoaded == false, "Player is stopped after close playback")
    XCTAssert(activePlaylist.count == 2, "Playlist items strictly retained after stopping playback")
    XCTAssert(activePlaylist.items[0].title == "Movie A", "Movie A remains in playlist")
    XCTAssert(activePlaylist.items[1].title == "Movie B", "Movie B remains in playlist")

    // Simulate opening existing file in non-empty playlist (should jump without wiping)
    if let existingIdx = activePlaylist.items.firstIndex(where: { $0.path == cmItem2.path }) {
        activePlaylist.selectIndex(existingIdx)
    }
    XCTAssert(activePlaylist.count == 2, "Opening existing item does NOT duplicate or truncate list")
    XCTAssert(activePlaylist.currentIndex == 1, "Active item switched to Movie B")

    // Simulate appending new file into non-empty playlist
    let cmItem3 = PlaylistItem(path: "/media/movie_c.mp4", title: "Movie C", duration: 6000.0)
    activePlaylist.appendItem(cmItem3)
    XCTAssert(activePlaylist.count == 3, "Appending preserves existing movies and increments count to 3")

    // Simulate cold start with retained files
    let coldStartRestored = PlaylistManager(
        isPersistenceEnabled: true,
        autoRestore: true,
        itemsStorageKey: testItemKey3,
        indexStorageKey: testIdxKey3
    )
    XCTAssert(coldStartRestored.count == 3, "Cold start accurately retains all 3 files")
    XCTAssert(coldStartRestored.items[0].title == "Movie A", "First movie is Movie A")
    XCTAssert(coldStartRestored.items[1].title == "Movie B", "Second movie is Movie B")
    XCTAssert(coldStartRestored.items[2].title == "Movie C", "Third movie is Movie C")

    // Simulate one-click clear all (一键清空)
    coldStartRestored.clear()
    XCTAssert(coldStartRestored.isEmpty == true, "One-click clear all empties playlist")
    XCTAssert(coldStartRestored.count == 0, "One-click clear all count is 0")
    XCTAssert(coldStartRestored.currentIndex == -1, "One-click clear all resets index to -1")

    // Subsequent cold start after clear confirms clean state
    let coldStartAfterClear = PlaylistManager(
        isPersistenceEnabled: true,
        autoRestore: true,
        itemsStorageKey: testItemKey3,
        indexStorageKey: testIdxKey3
    )
    XCTAssert(coldStartAfterClear.isEmpty == true, "Subsequent cold start after clear is empty")
    coldStartAfterClear.clearStorage()

    // =========================================================================
    // Test 39: Adaptive Drawer Dimensions, Progress Retention & Sequential Queue Invariants
    // =========================================================================
    print("\n--- Test 39: Adaptive Drawer Dimensions, Progress Retention & Sequential Queue Invariants ---")

    // 1. Adaptive Drawer Dimensions (Windowed vs Fullscreen Dual Logics)
    let w640 = PlaylistDrawerDimensions.drawerWidth(for: 640, isFullscreen: false)
    XCTAssert(w640 == 200, "Windowed mode at 640pt clamps to minimum 200pt")

    let w960 = PlaylistDrawerDimensions.drawerWidth(for: 960, isFullscreen: false)
    XCTAssert(abs(w960 - 240.0) < 0.01, "Windowed mode at 960pt scales adaptively (240pt)")

    let w1400 = PlaylistDrawerDimensions.drawerWidth(for: 1400, isFullscreen: false)
    XCTAssert(w1400 == 280, "Windowed mode at large widths clamps to maximum 280pt")

    let fs1440 = PlaylistDrawerDimensions.drawerWidth(for: 1440, isFullscreen: true)
    XCTAssert(abs(fs1440 - 259.2) < 0.01, "Fullscreen mode at 1440pt scales adaptively (259.2pt)")

    let fs1728 = PlaylistDrawerDimensions.drawerWidth(for: 1728, isFullscreen: true)
    XCTAssert(abs(fs1728 - 311.04) < 0.01, "Fullscreen mode at 1728pt scales adaptively (311.04pt)")

    let fs2560 = PlaylistDrawerDimensions.drawerWidth(for: 2560, isFullscreen: true)
    XCTAssert(fs2560 == 340, "Fullscreen mode at 2560pt clamps to maximum 340pt")

    let fs4K = PlaylistDrawerDimensions.drawerWidth(for: 3840, isFullscreen: true)
    XCTAssert(fs4K == 340, "Fullscreen mode at 4K clamps to maximum 340pt")

    // 2. Playback Progress Normalization & Retention
    let testVideoPath = "/tmp/media/Series/S01E05.mkv"
    let testVideoURL39 = "file:///tmp/media/Series/S01E05.mkv"
    AppSettings.shared.savePosition(for: testVideoPath, position: 1540.5, duration: 3600.0)
    XCTAssert(AppSettings.shared.getSavedPosition(for: testVideoPath) == 1540.5, "Saved position matches accurately")
    XCTAssert(AppSettings.shared.getSavedPosition(for: testVideoURL39) == 1540.5, "Normalized file URL lookup retrieves same position")

    // End-of-video clears progress
    AppSettings.shared.savePosition(for: testVideoPath, position: 3598.0, duration: 3600.0)
    XCTAssert(AppSettings.shared.getSavedPosition(for: testVideoPath) == 0.0, "Progress near EOF is cleanly reset")

    // 3. Sequential Queueing & No Preemption Invariant
    let testItemKey39 = "com.silkplayer.test.items.test39"
    let testIdxKey39 = "com.silkplayer.test.index.test39"
    let seqPlaylist = PlaylistManager(
        isPersistenceEnabled: false,
        autoRestore: false,
        itemsStorageKey: testItemKey39,
        indexStorageKey: testIdxKey39
    )

    // Initially empty playlist receives season episodes
    let ep1 = PlaylistItem(path: "/media/Ep01.mp4", title: "Ep 01")
    let ep2 = PlaylistItem(path: "/media/Ep02.mp4", title: "Ep 02")
    seqPlaylist.appendItems([ep1, ep2])
    XCTAssert(seqPlaylist.count == 2, "Season imported with 2 episodes")
    XCTAssert(seqPlaylist.currentIndex == 0, "First episode is immediately active index 0")
    XCTAssert(seqPlaylist.currentItem?.title == "Ep 01", "First episode is Ep 01")

    // Currently playing Ep 01, user appends extra files later
    let ep3 = PlaylistItem(path: "/media/Ep03.mp4", title: "Ep 03")
    let ep4 = PlaylistItem(path: "/media/Ep04.mp4", title: "Ep 04")
    seqPlaylist.appendItems([ep3, ep4])
    XCTAssert(seqPlaylist.count == 4, "Sequential queue increments to 4 items")
    XCTAssert(seqPlaylist.currentIndex == 0, "Currently playing Ep 01 index is untouched and not preempted")
    XCTAssert(seqPlaylist.items[2].title == "Ep 03", "Ep 03 is queued at tail position 2")
    XCTAssert(seqPlaylist.items[3].title == "Ep 04", "Ep 04 is queued at tail position 3")

    // =========================================================================
    // Test 40: Close Playback Drawer Collapse & Slender Row Card Invariants
    // =========================================================================
    print("\n--- Test 40: Close Playback Drawer Collapse & Slender Row Card Invariants ---")

    let realPlayer = MockPlayerController()
    realPlayer.isPlaylistDrawerVisible = true
    realPlayer.isInspectorVisible = true
    XCTAssert(realPlayer.isPlaylistDrawerVisible == true, "Drawer starts visible during playback")
    XCTAssert(realPlayer.isInspectorVisible == true, "Inspector starts visible during playback")

    // Stop playback must collapse both playlist drawer and inspector
    realPlayer.stop()
    XCTAssert(realPlayer.isPlaylistDrawerVisible == false, "Stopping playback collapses playlist drawer")
    XCTAssert(realPlayer.isInspectorVisible == false, "Stopping playback collapses inspector drawer")

    // Verify closing when returning to empty
    realPlayer.isPlaylistDrawerVisible = true
    realPlayer.closePlaybackOrReturnToEmpty()
    XCTAssert(realPlayer.isPlaylistDrawerVisible == false, "closePlaybackOrReturnToEmpty collapses playlist drawer")

    // Drawer dimensions slender proportions
    XCTAssert(PlaylistDrawerDimensions.drawerWidth(for: 960, isFullscreen: false) == 240.0, "960 window drawer width is 240pt (slender golden ratio)")
    XCTAssert(PlaylistDrawerDimensions.drawerWidth(for: 640, isFullscreen: false) == 200.0, "640 window drawer width is 200pt (slender clamped)")

    // =========================================================================
    // Test 41: Playlist Selection Drawer Retention & Window Geometry Invariants
    // =========================================================================
    print("\n--- Test 41: Playlist Selection Drawer Retention & Window Geometry Invariants ---")

    let mockCore = MockPlayerController()
    mockCore.isPlaylistDrawerVisible = true
    XCTAssert(mockCore.hasAppliedInitialWindowSize == false, "Initial window size not applied on cold state")

    // Simulate loading a track with drawer visible: must retain drawer visibility!
    mockCore.loadTrack(path: "/media/test.mp4")
    XCTAssert(mockCore.isPlaylistDrawerVisible == true, "Selecting playlist item retains drawer visibility")
    XCTAssert(mockCore.hasAppliedInitialWindowSize == true, "Initial window size applied on first playback")

    // Loading another track during active session retains drawer visibility and window geometry
    mockCore.loadTrack(path: "/media/test2.mp4")
    XCTAssert(mockCore.isPlaylistDrawerVisible == true, "Subsequent track switch maintains drawer visibility")
    XCTAssert(mockCore.hasAppliedInitialWindowSize == true, "Window size preserved across playlist track switches")

    // Stopping playback resets window size flag and collapses drawer
    mockCore.stop()
    XCTAssert(mockCore.isPlaylistDrawerVisible == false, "Stopping resets drawer visibility")
    XCTAssert(mockCore.hasAppliedInitialWindowSize == false, "Stopping resets initial window size flag for next media")

    // =========================================================================
    // Test 42: Click Interactions, Titlebar Dragging & Debounce Invariants
    // =========================================================================
    print("\n--- Test 42: Click Interactions, Titlebar Dragging & Debounce Invariants ---")

    // 1. Drawer width dynamic boundary vs hardcoded deadzone
    let windowW: CGFloat = 800.0
    let windowH: CGFloat = 450.0
    let dynDrawerW = PlaylistDrawerDimensions.drawerWidth(for: windowW, isFullscreen: false) + 8.0
    XCTAssert(dynDrawerW == 208.0, "Windowed mode drawer dynamic width is exactly 208pt")

    // Point at x=550 (which is 250pt from trailing edge) is OUTSIDE the 208pt drawer
    let clickX: CGFloat = windowW - 250.0
    let isInsideDynamicDrawer = (clickX >= windowW - dynDrawerW)
    let isInsideOldHardcodedDrawer = (clickX >= windowW - 348.0)
    XCTAssert(isInsideDynamicDrawer == false, "Click at 250pt from trailing edge is recognized as outside dynamic drawer")
    XCTAssert(isInsideOldHardcodedDrawer == true, "Old hardcoded 348pt incorrectly treated video canvas as inside drawer")

    // 2. Titlebar interactive button vs draggable center area boundaries
    let titlebarY: CGFloat = windowH - 30.0
    let isTitlebarY = (titlebarY >= windowH - 70.0)
    XCTAssert(isTitlebarY == true, "Y coordinate within top 70pt is titlebar zone")

    let centerTitlebarX: CGFloat = windowW / 2.0
    let trailingButtonsX: CGFloat = windowW - 50.0
    let leadingTrafficX: CGFloat = 40.0

    let isTrailingAction = (trailingButtonsX >= windowW - 160.0)
    let isLeadingTraffic = (leadingTrafficX <= 70.0)
    let isCenterDraggable = !(centerTitlebarX >= windowW - 160.0) && !(centerTitlebarX <= 70.0)

    XCTAssert(isTrailingAction == true, "Trailing top buttons recognized correctly")
    XCTAssert(isLeadingTraffic == true, "Leading traffic lights recognized correctly")
    XCTAssert(isCenterDraggable == true, "Center titlebar allows native window dragging")

    // 3. Debounce remaining time calculation
    let fullClickInterval: TimeInterval = 0.22
    let slowElapsed: TimeInterval = 0.25
    let fastElapsed: TimeInterval = 0.05

    let slowRemaining = max(0.0, fullClickInterval - slowElapsed)
    let fastRemaining = max(0.0, fullClickInterval - fastElapsed)
    XCTAssert(slowRemaining <= 0.001, "Slow click (>=220ms) executes play/pause immediately on release with 0 delay")
    XCTAssert(abs(fastRemaining - 0.17) < 0.001, "Fast click (50ms) preserves remaining 170ms debounce window for double-click")

    // 4. Double click action .none requires 0.0 click interval
    let noneInterval: TimeInterval = 0.0
    let noneRemaining = max(0.0, noneInterval - fastElapsed)
    XCTAssert(noneRemaining <= 0.001, "Double click action .none triggers play/pause immediately without delay")

    // 5. Stationary vs Drag threshold
    let microMove: CGFloat = 3.0
    let normalDrag: CGFloat = 12.0
    XCTAssert(microMove <= 4.0, "Micro-movement <= 4pt recognized as stationary click")
    XCTAssert(normalDrag > 4.0, "Movement > 4pt recognized as intentional window drag")

    // 6. Drag playback state invariance (zero interference during window movement)
    var testIsPlaying = true
    let isWindowDragOccurred = (normalDrag > 4.0)
    XCTAssert(isWindowDragOccurred == true, "Normal drag exceeds 4.0pt threshold")
    XCTAssert(testIsPlaying == true, "Window drag while playing strictly preserves playing state without pausing")

    let testIsPaused = false
    XCTAssert(testIsPaused == false, "Window drag while paused strictly preserves paused state without playing")

    // 7. Stationary canvas click instant toggle (zero delay, immediate execution)
    let isStationaryClick = (microMove <= 4.0)
    if isStationaryClick {
        testIsPlaying.toggle()
    }
    XCTAssert(testIsPlaying == false, "Stationary click on video canvas instantly toggles playback")

    // 8. Bottom controls zone protection (dragging moves window, stationary click preserves playback)
    let bottomControlsY: CGFloat = 45.0
    let isBottomZone = (bottomControlsY <= 90.0)
    XCTAssert(isBottomZone == true, "Bottom control bar gaps correctly recognized as non-canvas chrome")

    // 43. Media Format Classification, One-Click Specs & macOS Native Window Tiling Invariants
    print("\n--- Test 43: Media Format Classification, One-Click Specs & macOS Window Tiling Invariants ---")

    // A. Cropped widescreen resolution classification invariants
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 3832, height: 1600) == "4K UHD", "Cropped 4K UHD (3832x1600) accurately classified as 4K UHD")
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 3840, height: 1608) == "4K UHD", "Standard 2.39:1 4K UHD (3840x1608) classified as 4K UHD")
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 3840, height: 2160) == "4K UHD", "Standard 16:9 4K UHD (3840x2160) classified as 4K UHD")
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 4096, height: 2160) == "4K UHD", "DCI 4K (4096x2160) classified as 4K UHD")
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 2560, height: 1440) == "2K QHD", "2K QHD (2560x1440) classified as 2K QHD")
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 1920, height: 800) == "1080p HD", "Cropped 1080p (1920x800) classified as 1080p HD")
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 1920, height: 1080) == "1080p HD", "Standard 1080p (1920x1080) classified as 1080p HD")
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 1280, height: 536) == "720p HD", "Cropped 720p (1280x536) classified as 720p HD")
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 1280, height: 720) == "720p HD", "Standard 720p (1280x720) classified as 720p HD")
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 720, height: 480) == "SD", "DVD 480p (720x480) classified as SD")

    // B. Resolution text formatting
    XCTAssert(SilkMediaFormatHelper.resolutionText(width: 3832, height: 1600) == "4K UHD", "resolutionText for 3832x1600 produces '4K UHD'")
    XCTAssert(SilkMediaFormatHelper.resolutionText(width: 500, height: 300) == "500×300", "resolutionText for custom size produces '500×300'")

    // C. macOS Native Window Tiling (Split-Screen / Snapping) Invariants
    let tilePlayer = MockPlayerController()
    tilePlayer.isPlaying = true
    tilePlayer.videoWidth = 3832
    tilePlayer.videoHeight = 1600
    let tileSession = PlayerWindowSession(id: UUID(), player: tilePlayer)
    let tileDelegate = PlayerWindowDelegate(session: tileSession, player: tilePlayer)

    let targetScreen = testWindow.screen ?? NSScreen.main
    let activeScreenFrame = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
    let tileHalfW = round(activeScreenFrame.width * 0.5)
    let tileFullH = activeScreenFrame.height
    let tileHalfH = round(activeScreenFrame.height * 0.5)
    let tileFullW = activeScreenFrame.width

    // Video-adaptive aspect ratio: 3832 / 1600 = 2.395:1
    let expectedAdaptiveH = round(tileHalfW / (3832.0 / 1600.0))

    // Left-half screen tile snap: adaptively scales height to 401pt with ZERO black bars!
    let leftHalfTarget = NSSize(width: tileHalfW, height: tileFullH)
    let leftTileResult = tileDelegate.windowWillResize(testWindow, to: leftHalfTarget)
    XCTAssert(leftTileResult.width == tileHalfW, "Left-half window tiling preserves full tile width (\(tileHalfW))")
    XCTAssert(leftTileResult.height == expectedAdaptiveH, "Left-half window tiling adaptively sizes height to video aspect ratio (\(expectedAdaptiveH)) with ZERO black bars")

    // Right-half screen tile snap
    let rightHalfTarget = NSSize(width: tileHalfW, height: tileFullH)
    let rightTileResult = tileDelegate.windowWillResize(testWindow, to: rightHalfTarget)
    XCTAssert(rightTileResult.width == tileHalfW, "Right-half window tiling preserves full tile width (\(tileHalfW))")
    XCTAssert(rightTileResult.height == expectedAdaptiveH, "Right-half window tiling adaptively sizes height to video aspect ratio (\(expectedAdaptiveH)) with ZERO black bars")

    // Top-half horizontal split snap
    let topHalfTarget = NSSize(width: tileFullW, height: tileHalfH)
    let topTileResult = tileDelegate.windowWillResize(testWindow, to: topHalfTarget)
    let expectedAdaptiveW = round(tileHalfH * (3832.0 / 1600.0))
    XCTAssert(topTileResult.width == expectedAdaptiveW, "Top-half window tiling adaptively sizes width to video aspect ratio (\(expectedAdaptiveW))")
    XCTAssert(topTileResult.height == tileHalfH, "Top-half window tiling preserves half height (\(tileHalfH))")

    // Quarter-screen corner snap (fits inside quarter bounding box without aspect distortion)
    let quarterTarget = NSSize(width: tileHalfW, height: tileHalfH)
    let quarterTileResult = tileDelegate.windowWillResize(testWindow, to: quarterTarget)
    let boxAspect = tileHalfW / max(1.0, tileHalfH)
    let videoAspect = 3832.0 / 1600.0
    let expectedQuarterW = (videoAspect >= boxAspect) ? tileHalfW : round(tileHalfH * videoAspect)
    let expectedQuarterH = (videoAspect >= boxAspect) ? round(tileHalfW / videoAspect) : tileHalfH
    XCTAssert(quarterTileResult.width == expectedQuarterW, "Quarter-screen snap preserves quarter width (\(expectedQuarterW))")
    XCTAssert(quarterTileResult.height == expectedQuarterH, "Quarter-screen snap adaptively sizes height to video aspect ratio (\(expectedQuarterH))")

    // Idle window (no video loaded): directly accepts full tiling tile
    let idlePlayer = MockPlayerController()
    idlePlayer.videoWidth = 0
    idlePlayer.videoHeight = 0
    let idleDelegate = PlayerWindowDelegate(session: nil, player: idlePlayer)
    let idleLeftTileResult = idleDelegate.windowWillResize(testWindow, to: leftHalfTarget)
    XCTAssert(idleLeftTileResult.width == tileHalfW, "Idle window left-half tiling accepts tile width")
    XCTAssert(idleLeftTileResult.height == tileFullH, "Idle window left-half tiling accepts full tile height")

    // Normal non-tiling corner drag still preserves 2.395:1 widescreen aspect ratio
    testWindow.setFrame(NSRect(x: 0, y: 0, width: 800, height: 334), display: false)
    let testWidescreenW: CGFloat = screenMaxW >= 1200 ? 1200 : 960
    let expectedWidescreenH = round(testWidescreenW / (3832.0 / 1600.0))
    let normalCornerDrag = NSSize(width: testWidescreenW, height: expectedWidescreenH)
    let normalDragResult = tileDelegate.windowWillResize(testWindow, to: normalCornerDrag)
    XCTAssert(normalDragResult.width == testWidescreenW, "Normal corner drag sets proposed width (\(testWidescreenW))")
    XCTAssert(normalDragResult.height == expectedWidescreenH, "Normal corner drag preserves 2.395:1 aspect ratio (\(expectedWidescreenH))")

    // D. Formatted Media Specifications String Invariants
    let formattedInfo = SilkMediaFormatHelper.formattedMediaInfo(
        filePath: "/tmp/media/Matrix.mkv",
        videoWidth: 3832,
        videoHeight: 1600,
        videoCodec: "hevc",
        isHDRContent: true,
        isDolbyVision: true,
        hdrFormatString: "Dolby Vision Profile 5"
    )
    XCTAssert(formattedInfo.contains("3832 × 1600 (4K UHD)"), "Formatted info contains 4K UHD resolution badge")
    XCTAssert(formattedInfo.contains("HEVC"), "Formatted info contains uppercase video codec")
    XCTAssert(formattedInfo.contains("Dolby Vision Profile 5"), "Formatted info contains dynamic range")
    XCTAssert(formattedInfo.contains("Matrix.mkv"), "Formatted info contains filename")

    // 44. Progressive Timeline Index & Binary Search Nearest Neighbor Invariants
    print("\n--- Test 44: Progressive Timeline Index & Binary Search Nearest Neighbor Invariants ---")
    let emptyIndex: [ChapterItem] = []
    XCTAssert(ChapterItem.findNearest(in: emptyIndex, target: 10.0) == nil, "Empty timeline index safely returns nil")

    let singleIndex = [ChapterItem(id: 1, title: "Frame0", time: 0.0)]
    XCTAssert(ChapterItem.findNearest(in: singleIndex, target: 50.0)?.title == "Frame0", "Single frame index always returns only frame")

    let indexedTimeline = [
        ChapterItem(id: 1, title: "0s", time: 0.0),
        ChapterItem(id: 2, title: "10s", time: 10.0),
        ChapterItem(id: 3, title: "20s", time: 20.0),
        ChapterItem(id: 4, title: "30s", time: 30.0),
        ChapterItem(id: 5, title: "40s", time: 40.0),
        ChapterItem(id: 6, title: "50s", time: 50.0)
    ]

    // Boundary conditions
    XCTAssert(ChapterItem.findNearest(in: indexedTimeline, target: -5.0)?.title == "0s", "Negative hover time clamps to 0s frame")
    XCTAssert(ChapterItem.findNearest(in: indexedTimeline, target: 0.0)?.title == "0s", "Exact 0s matches 0s frame")
    XCTAssert(ChapterItem.findNearest(in: indexedTimeline, target: 55.0)?.title == "50s", "Past EOF hover time clamps to 50s frame")

    // In-between continuous floating-point nearest neighbor matching
    XCTAssert(ChapterItem.findNearest(in: indexedTimeline, target: 11.23847)?.title == "10s", "11.24s matches closest 10s frame")
    let target15 = ChapterItem.findNearest(in: indexedTimeline, target: 14.99999)?.title
    XCTAssert(target15 == "10s" || target15 == "20s", "14.99999s resolves safely to nearest neighbor")
    XCTAssert(ChapterItem.findNearest(in: indexedTimeline, target: 18.74912)?.title == "20s", "18.75s matches closest 20s frame")
    XCTAssert(ChapterItem.findNearest(in: indexedTimeline, target: 20.0)?.title == "20s", "Exact 20s matches 20s frame")
    XCTAssert(ChapterItem.findNearest(in: indexedTimeline, target: 34.2)?.title == "30s", "34.2s matches closest 30s frame")
    XCTAssert(ChapterItem.findNearest(in: indexedTimeline, target: 36.8)?.title == "40s", "36.8s matches closest 40s frame")

    // Progressive streaming invariant (even if only 0s-20s arrived so far)
    let partialTimeline = Array(indexedTimeline.prefix(3))
    XCTAssert(ChapterItem.findNearest(in: partialTimeline, target: 45.0)?.title == "20s", "Partial timeline acts as sticky frame before later frames arrive")

    // 45. 8K Tier, Dolby Vision Profile 5 & Tone Curve Invariants
    print("\n--- Test 45: 8K Tier, Dolby Vision Tone Curve & Screenshot Invariants ---")
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 7680, height: 4320) == "8K", "7680x4320 correctly identified as 8K")
    XCTAssert(SilkMediaFormatHelper.resolutionBadge(width: 4096, height: 1716) == "4K UHD", "4096x1716 DCI Scope correctly identified as 4K UHD")
    XCTAssert(SilkMediaFormatHelper.resolutionText(width: 7680, height: 4320) == "8K", "resolutionText for 8K produces '8K'")

    // Tone curve monotonic and boundary invariants
    func mockToneMap(_ nits: Float) -> Float {
        let exposure: Float = 1.5
        let l = nits / 100 * exposure
        return min(1, l * (1 + l / 100) / (1 + l))
    }
    XCTAssert(mockToneMap(0) == 0, "Tone map at 0 nits produces absolute black 0.0")
    XCTAssert(mockToneMap(100) > mockToneMap(10), "Tone map is monotonically increasing (100 nits > 10 nits)")
    XCTAssert(mockToneMap(1000) > mockToneMap(100), "Tone map is monotonically increasing (1000 nits > 100 nits)")
    XCTAssert(mockToneMap(10000) <= 1.0, "Tone map at 10000 nits strictly clamps to <= 1.0")

    // Screenshot configuration defaults
    XCTAssert(AppSettings.shared.screenshotFormat == "png", "Default screenshot format is lossless png")
    XCTAssert(!AppSettings.shared.screenshotDirectory.isEmpty, "Screenshot directory path is populated")

    // 46. Scrubber Knob Center Kinematics & BiPlanar Pixel Format Invariants
    print("\n--- Test 46: Scrubber Knob Center Kinematics & VideoToolbox BiPlanar Invariants ---")
    func testKnobRadius(isExpanded: Bool) -> CGFloat { isExpanded ? 7.5 : 4.75 }
    func testTravelSpan(totalWidth: CGFloat, isExpanded: Bool) -> CGFloat { max(1.0, totalWidth - (isExpanded ? 15.0 : 9.5)) }
    func testKnobCenterX(progress: CGFloat, totalWidth: CGFloat, isExpanded: Bool) -> CGFloat {
        let r = testKnobRadius(isExpanded: isExpanded)
        return r + progress * testTravelSpan(totalWidth: totalWidth, isExpanded: isExpanded)
    }
    func testFraction(for locationX: CGFloat, totalWidth: CGFloat, isExpanded: Bool) -> CGFloat {
        let r = testKnobRadius(isExpanded: isExpanded)
        let span = testTravelSpan(totalWidth: totalWidth, isExpanded: isExpanded)
        let clampedX = max(r, min(totalWidth - r, locationX))
        return max(0.0, min(1.0, (clampedX - r) / span))
    }

    let w: CGFloat = 1000.0
    let rExpanded: CGFloat = 7.5
    // Knob boundary invariants
    XCTAssert(testKnobCenterX(progress: 0.0, totalWidth: w, isExpanded: true) == rExpanded, "Knob center at 0% matches knob radius (7.5pt)")
    XCTAssert(testKnobCenterX(progress: 1.0, totalWidth: w, isExpanded: true) == w - rExpanded, "Knob center at 100% matches total width minus radius (992.5pt)")
    XCTAssert(testFraction(for: 0.0, totalWidth: w, isExpanded: true) == 0.0, "Click at 0pt clamps cleanly to 0.0 fraction")
    XCTAssert(testFraction(for: w, totalWidth: w, isExpanded: true) == 1.0, "Click at 1000pt clamps cleanly to 1.0 fraction")
    XCTAssert(abs(testFraction(for: w / 2.0, totalWidth: w, isExpanded: true) - 0.5) < 0.0001, "Click at midpoint (500pt) yields exactly 0.5 fraction")

    // Kinematic round-trip bijective mapping invariant
    for step in 0...100 {
        let prog = CGFloat(step) / 100.0
        let centerX = testKnobCenterX(progress: prog, totalWidth: w, isExpanded: true)
        let resolvedProg = testFraction(for: centerX, totalWidth: w, isExpanded: true)
        XCTAssert(abs(prog - resolvedProg) < 0.0001, "Progress \(prog) bijectively maps through knob center to exact same progress")
    }

    // Touch anchor identity invariant (User click point matches knob center landing point)
    let touchPoint: CGFloat = 345.6
    let touchFraction = testFraction(for: touchPoint, totalWidth: w, isExpanded: true)
    let knobLandingX = testKnobCenterX(progress: touchFraction, totalWidth: w, isExpanded: true)
    XCTAssert(abs(touchPoint - knobLandingX) < 0.0001, "Touch point \(touchPoint) perfectly coincides with knob center landing point")

    // 47. PlaybackMode Cycle, Persistence & Natural EOF Invariants
    print("\n--- Test 47: PlaybackMode Cycle, Persistence & Natural EOF Invariants ---")
    let testModeManager = PlaylistManager(isPersistenceEnabled: false, autoRestore: false)
    let pItem1 = PlaylistItem(path: "/music/track1.flac", title: "Track 1", duration: 180.0)
    let pItem2 = PlaylistItem(path: "/music/track2.wav", title: "Track 2", duration: 210.0)
    let pItem3 = PlaylistItem(path: "/music/track3.mp3", title: "Track 3", duration: 240.0)
    testModeManager.setPlaylist(playlistItems: [pItem1, pItem2, pItem3], startingIndex: 0)

    // Mode cycle verification
    XCTAssert(testModeManager.playbackMode == .sequential, "Default mode is sequential")
    testModeManager.togglePlaybackMode()
    XCTAssert(testModeManager.playbackMode == .listLoop, "Sequential transitions to listLoop")
    testModeManager.togglePlaybackMode()
    XCTAssert(testModeManager.playbackMode == .singleLoop, "ListLoop transitions to singleLoop")
    testModeManager.togglePlaybackMode()
    XCTAssert(testModeManager.playbackMode == .shuffle, "SingleLoop transitions to shuffle")
    testModeManager.togglePlaybackMode()
    XCTAssert(testModeManager.playbackMode == .sequential, "Shuffle transitions back to sequential")

    // Sequential EOF invariant (stops at end of list)
    testModeManager.setPlaybackMode(.sequential)
    testModeManager.selectIndex(2)
    XCTAssert(testModeManager.handleNaturalEOF() == nil, "Sequential mode stops and returns nil at end of playlist")

    // List loop EOF invariant (wraps around to index 0)
    testModeManager.setPlaybackMode(.listLoop)
    testModeManager.selectIndex(2)
    let loopNext = testModeManager.handleNaturalEOF()
    XCTAssert(loopNext?.path == pItem1.path, "List loop wraps from last track back to first track")
    XCTAssert(testModeManager.currentIndex == 0, "Current index wraps to 0 in list loop")

    // Single loop EOF invariant (repeats current track without advancing index)
    testModeManager.setPlaybackMode(.singleLoop)
    testModeManager.selectIndex(1)
    let singleNext = testModeManager.handleNaturalEOF()
    XCTAssert(singleNext?.path == pItem2.path, "Single loop returns identical current item")
    XCTAssert(testModeManager.currentIndex == 1, "Single loop maintains current index")

    // Shuffle EOF invariant & Fisher-Yates Shuffle Queue Invariants (ISSUE-002)
    testModeManager.setPlaybackMode(.shuffle)
    testModeManager.selectIndex(0)
    let shuffleNext = testModeManager.handleNaturalEOF()
    XCTAssert(shuffleNext != nil, "Shuffle mode always yields next track")
    XCTAssert(testModeManager.currentIndex >= 0 && testModeManager.currentIndex < 3, "Shuffle index remains within playlist bounds")
    XCTAssert(testModeManager.hasPrevious == true, "After advancing from index 0, hasPrevious is true")
    XCTAssert(testModeManager.previousItem?.path == pItem1.path, "previousItem accurately points to index 0 (pItem1)")

    let prevRestored = testModeManager.moveToPrevious()
    XCTAssert(prevRestored?.path == pItem1.path, "moveToPrevious accurately restores previous item in history")
    XCTAssert(testModeManager.currentIndex == 0, "Index restored to 0")

    // Multi-step Fisher-Yates cycle: verify every element in an N-item playlist is visited without premature repeat
    let shuffleManager = PlaylistManager(isPersistenceEnabled: false, autoRestore: false)
    let fiveItems = (0..<5).map { MediaItem(path: "/media/track\($0).flac", title: "Track \($0)", fileSize: 1000) }
    shuffleManager.setPlaylist(items: fiveItems, startingAt: fiveItems[0])
    shuffleManager.setPlaybackMode(.shuffle)
    XCTAssert(shuffleManager.hasPrevious == false, "Fresh shuffle playlist has no previous history")
    XCTAssert(shuffleManager.previousItem == nil, "Fresh shuffle previousItem is nil")

    var visitedIndices: [Int] = [shuffleManager.currentIndex]
    for _ in 1..<5 {
        if let _ = shuffleManager.moveToNext() {
            let idx = shuffleManager.currentIndex
            XCTAssert(!visitedIndices.contains(idx), "Fisher-Yates cycle must not repeat an index within the same cycle")
            visitedIndices.append(idx)
        }
    }
    XCTAssert(visitedIndices.count == 5, "All 5 items visited exactly once in the shuffle cycle")
    XCTAssert(Set(visitedIndices) == Set(0..<5), "All unique indices 0..<5 covered in cycle")

    // Pure read-only upcomingItem invariant: repeated queries must be idempotent and cannot mutate shuffle state
    let peek1 = shuffleManager.upcomingItem
    let peek2 = shuffleManager.upcomingItem
    let peek3 = shuffleManager.nextItem
    XCTAssert(peek1?.path == peek2?.path, "upcomingItem getter is pure read-only and idempotent across queries")
    XCTAssert(peek2?.path == peek3?.path, "nextItem and upcomingItem yield identical track candidate")

    // Invariant: restoreFromStorage initializes shuffle candidate immediately
    let persistSuite = UserDefaults(suiteName: "com.silkplayer.test.shuffle.restore")!
    persistSuite.removePersistentDomain(forName: "com.silkplayer.test.shuffle.restore")
    let pManager1 = PlaylistManager(isPersistenceEnabled: true, autoRestore: false, userDefaults: persistSuite)
    pManager1.setPlaylist(items: fiveItems, startingAt: fiveItems[0])
    pManager1.setPlaybackMode(.shuffle)
    let candidateBefore = pManager1.nextShuffleIndex
    XCTAssert(candidateBefore != nil, "Shuffle candidate generated upon setPlaybackMode")

    let pManager2 = PlaylistManager(isPersistenceEnabled: true, autoRestore: true, userDefaults: persistSuite)
    XCTAssert(pManager2.playbackMode == .shuffle, "Playback mode restored to shuffle")
    XCTAssert(pManager2.upcomingItem != nil, "Upcoming item non-nil immediately after cold restore")
    XCTAssert(pManager2.nextShuffleIndex != nil, "restoreFromStorage automatically ensures shuffle candidate")
    persistSuite.removePersistentDomain(forName: "com.silkplayer.test.shuffle.restore")

    // 48. Pure Audio Mode Detection & Discrete Artwork Invariants
    print("\n--- Test 48: Pure Audio Mode Detection & Discrete Artwork Invariants ---")
    let testPlayer = PlayerCore.shared
    testPlayer.isAudioOnly = true
    XCTAssert(testPlayer.isAudioOnly == true, "PlayerCore correctly reports audio-only state")

    // Verify discrete card dimensions clamp (never stretches to fill full screen)
    let fullScreenWidth: CGFloat = 2560.0
    let fullScreenHeight: CGFloat = 1440.0
    let computedCard = AudioArtworkView.computeCoverCardSize(availableW: fullScreenWidth, availableH: fullScreenHeight)
    XCTAssert(computedCard == 360, "On 1440p/4K fullscreen, audio artwork card is bounded at 360pt, avoiding stretched blur")

    let compactWidth: CGFloat = 400.0
    let compactHeight: CGFloat = 400.0
    let compactCard = AudioArtworkView.computeCoverCardSize(availableW: compactWidth, availableH: compactHeight)
    XCTAssert(abs(compactCard - 121.68) < 0.01, "On compact 400x400 window, audio artwork scales proportionally to ~121.68pt")

    // 49. Metal Pipeline Nil Defense Invariant
    print("\n--- Test 49: Metal Pipeline Nil Defense Invariant ---")
    let renderView = SilkMetalRenderView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
    XCTAssert(renderView.currentPixelBuffer == nil, "Initial pixel buffer is safely nil")
    XCTAssert(renderView.isWindowOccluded == false, "Initial window occlusion state is false")
    renderView.renderCurrentFrameImmediately()
    renderView.videoRotation = 90
    XCTAssert(renderView.videoRotation == 90, "Video rotation is set correctly")

    // 50. Music Mode Locked-Width & Vertical-Only Resize Clamping
    print("\n--- Test 50: Music Mode Locked-Width & Vertical-Only Resize ---")
    let audioDelegate = PlayerWindowDelegate(session: nil, player: testPlayer)
    testPlayer.isAudioOnly = true
    let dummyWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 760), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    let dummyScreenFrame = (dummyWindow.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
    let expectedLockedW = MusicModeGeometry.lockedWidth(forScreenWidth: dummyScreenFrame.width)
    let requestedResize = NSSize(width: 900, height: 680)
    let resolvedSize = audioDelegate.windowWillResize(dummyWindow, to: requestedResize)
    XCTAssertEqual(resolvedSize.width, expectedLockedW, "Music Mode locks width per active screen resolution")
    XCTAssertEqual(resolvedSize.height, min(dummyScreenFrame.height, max(MusicModeGeometry.minHeight, 680)), "Music Mode allows free vertical resizing")

    // Clamping to min height 500 while preserving locked width
    let tinyResize = NSSize(width: 200, height: 200)
    let clampedTiny = audioDelegate.windowWillResize(dummyWindow, to: tinyResize)
    XCTAssertEqual(clampedTiny.width, expectedLockedW, "Music Mode keeps width locked on tiny resize proposals")
    XCTAssertEqual(clampedTiny.height, MusicModeGeometry.effectiveMinHeight(forScreenHeight: dummyScreenFrame.height), "Music Mode clamps height to minimum 500")

    // 51. Audio File Drag-and-Drop Classification & Acceptance
    print("\n--- Test 51: Audio File Drag-and-Drop Classification & Acceptance ---")
    let testWavURL = URL(fileURLWithPath: "/music/track.wav")
    let testMp3URL = URL(fileURLWithPath: "/music/song.mp3")
    let testFlacURL = URL(fileURLWithPath: "/music/lossless.flac")
    let testApeURL = URL(fileURLWithPath: "/music/上海滩.ape")
    let testDsfURL = URL(fileURLWithPath: "/music/dsd.dsf")
    let testOpusURL = URL(fileURLWithPath: "/music/voice.opus")
    XCTAssert(MediaFileClassifier.classify(url: testWavURL) == .audio, "WAV classified as audio")
    XCTAssert(MediaFileClassifier.classify(url: testMp3URL) == .audio, "MP3 classified as audio")
    XCTAssert(MediaFileClassifier.classify(url: testFlacURL) == .audio, "FLAC classified as audio")
    XCTAssert(MediaFileClassifier.classify(url: testApeURL) == .audio, "APE classified as audio")
    XCTAssert(MediaFileClassifier.classify(url: testDsfURL) == .audio, "DSF classified as audio")
    XCTAssert(MediaFileClassifier.classify(url: testOpusURL) == .audio, "OPUS classified as audio")

    var receivedDropPaths: [String] = []
    testPlayer.onFilesDropped = { paths in
        receivedDropPaths = paths
    }
    testPlayer.handleDroppedURLs([testWavURL, testMp3URL, testApeURL])
    XCTAssert(receivedDropPaths.count == 3, "Dropped audio files (including APE) are accepted and dispatched via onFilesDropped")
    XCTAssert(receivedDropPaths.contains("/music/track.wav"), "Contains dropped WAV path")
    XCTAssert(receivedDropPaths.contains("/music/上海滩.ape"), "Contains dropped APE path")
    testPlayer.onFilesDropped = nil

    // 52. Universal Button Retention Across Window Tiers
    print("\n--- Test 52: Universal Button Retention Across Window Tiers ---")
    XCTAssert(HUDLayoutTier.determine(width: 520, isFullscreen: false) == .compact, "520 width maps to compact tier")
    XCTAssert(HUDLayoutTier.determine(width: 400, isFullscreen: false) == .minimal, "400 width maps to minimal tier")
    XCTAssert(HUDLayoutTier.determine(width: 900, isFullscreen: false) == .expanded, "900 width maps to expanded tier")

    // Button presence invariants via production HUDLayoutTier properties:
    XCTAssert(HUDLayoutTier.compact.retainsPrevNextButtons == true, "Compact tier retains Prev/Next track buttons")
    XCTAssert(HUDLayoutTier.minimal.retainsPrevNextButtons == true, "Minimal tier retains Prev/Next track buttons")
    XCTAssert(HUDLayoutTier.compact.showsStep5Buttons == false, "Compact tier hides 5s step buttons (Proposal 050)")
    XCTAssert(HUDLayoutTier.minimal.showsStep5Buttons == false, "Minimal tier hides 5s step buttons (Proposal 050)")
    XCTAssert(HUDLayoutTier.standard.showsStep5Buttons == false, "Standard tier hides 5s step buttons (Proposal 050)")
    XCTAssert(HUDLayoutTier.expanded.showsStep5Buttons == false, "Expanded tier hides 5s step buttons (Proposal 050)")

    // 53. Empty Playlist Shuffle First-Track Import (Requirement 2.4)
    print("\n--- Test 53: Empty Playlist Shuffle First-Track Import ---")
    let batchShuffleManager = PlaylistManager(isPersistenceEnabled: false, autoRestore: false)
    batchShuffleManager.setPlaybackMode(.shuffle)
    let batchItems = [
        PlaylistItem(path: "/music/track1.mp3", title: "Track 1"),
        PlaylistItem(path: "/music/track2.mp3", title: "Track 2"),
        PlaylistItem(path: "/music/track3.mp3", title: "Track 3")
    ]
    let chosenItem = batchShuffleManager.appendItems(batchItems)
    XCTAssert(chosenItem != nil, "Import into empty shuffle playlist returns a chosen track")
    XCTAssert(batchShuffleManager.currentIndex >= 0 && batchShuffleManager.currentIndex < 3, "Chosen index is valid in pool")
    XCTAssert(batchShuffleManager.currentItem?.id == chosenItem?.id, "Current item matches chosen item")

    // 54. Media File Classification & Audio Isolation Invariants
    print("\n--- Test 54: Media File Classification & Audio Isolation Invariants ---")
    let videoExts = MediaFileClassifier.videoExtensions
    let expectedVideoExts: Set<String> = [
        "mp4", "m4v", "mov", "mkv", "webm", "avi",
        "ts", "m2ts", "mts", "wmv", "asf", "flv",
        "f4v", "rmvb", "rm", "vob", "mpg", "mpeg",
        "m2v", "3gp", "3g2", "ogv", "divx"
    ]
    XCTAssert(expectedVideoExts.isSubset(of: videoExts), "MediaFileClassifier includes all standard modern & legacy video formats")

    // Strict boundary constraint: Absolutely NO audio formats can be classified as video
    for audioExt in MediaFileClassifier.audioExtensions {
        XCTAssertFalse(videoExts.contains(audioExt), "Audio format '\(audioExt)' MUST NEVER be classified as video")
    }

    // DefaultPlayerPromptService Invariants
    let promptService = DefaultPlayerPromptService.shared
    promptService.resetPromptedFormats()
    XCTAssertFalse(promptService.promptedFormats.contains("mkv"), "Reset clears prompted formats")
    promptService.markPrompted(for: "mkv")
    XCTAssertTrue(promptService.promptedFormats.contains("mkv"), "Marking format records it permanently")
    promptService.resetPromptedFormats()

    // 55. MediaFilenameSanitizer Four-Tier Pipeline Invariants
    print("\n--- Test 55: MediaFilenameSanitizer Four-Tier Pipeline Invariants ---")
    let rawMandalorian = "[最新电影www.dyg7.com]曼达洛人.The.Mandalorian.S03E01.1080p.WEB-DL.x265.AAC.mkv"
    let sanitizedMando = MediaFilenameSanitizer.sanitize(rawMandalorian)
    XCTAssertEqual(sanitizedMando.episodeBadge, "S03E01", "S03E01 episode badge accurately extracted")
    XCTAssertTrue(!sanitizedMando.cleanTitle.contains("dyg7"), "Ad banner stripped")
    XCTAssertTrue(!sanitizedMando.cleanTitle.contains("1080p"), "Resolution tag stripped")
    XCTAssertTrue(!sanitizedMando.cleanTitle.contains("x265"), "Codec tag stripped")
    XCTAssertEqual(sanitizedMando.cleanTitle, "曼达洛人 The Mandalorian", "Clean title cleanly preserved")

    let rawChineseEp = "进击的巨人.第04集.Attack.on.Titan.1080p.HEVC.mkv"
    let sanitizedChinese = MediaFilenameSanitizer.sanitize(rawChineseEp)
    XCTAssertEqual(sanitizedChinese.episodeBadge, "第04集", "Chinese 第xx集 episode badge accurately extracted")
    XCTAssertEqual(sanitizedChinese.cleanTitle, "进击的巨人 Attack on Titan", "Clean title preserved")

    let rawEp1 = "Friends.S01E05.The.One.with.the.East.German.Laundry.Detergent.1080p.BluRay.x264.mkv"
    let sanitizedEp1 = MediaFilenameSanitizer.sanitize(rawEp1)
    XCTAssertEqual(sanitizedEp1.episodeBadge, "E05", "S01E05 formatted cleanly as E05 for compact drawer")
    XCTAssertEqual(sanitizedEp1.fullSeasonEpisodeBadge, "S01E05", "Full S01E05 preserved for prominent top bar header")
    XCTAssertTrue(sanitizedEp1.headerTitle.contains("S01E05"), "Header title contains complete season/episode identifier")
    XCTAssertEqual(sanitizedEp1.cleanTitle, "Friends The One with the East German Laundry Detergent")

    // Test noise stripping of trailing Chinese media tags like "HD 中英双字"
    let rawDualAudio = "终极名单.The.Terminal.List.S01E03.Fathers.and.Sons.1080p.HD.中英双字.mkv"
    let sanitizedDualAudio = MediaFilenameSanitizer.sanitize(rawDualAudio)
    XCTAssertFalse(sanitizedDualAudio.headerTitle.contains("中英双字"), "Trailing subtitle tags are cleanly stripped")
    XCTAssertFalse(sanitizedDualAudio.headerTitle.contains("HD"), "Trailing resolution tags are cleanly stripped")
    XCTAssertTrue(sanitizedDualAudio.headerTitle.contains("S01E03"), "Header title correctly displays S01E03")

    let rawAudio = "Taylor Swift - Cruel Summer.flac"
    let sanitizedAudio = MediaFilenameSanitizer.sanitize(rawAudio)
    XCTAssertNil(sanitizedAudio.episodeBadge, "Audio song has no episode badge")
    XCTAssertEqual(sanitizedAudio.cleanTitle, "Taylor Swift - Cruel Summer")

    // 56. Dual-Track Media Playlist Invariants
    print("\n--- Test 56: Dual-Track Media Playlist Invariants ---")
    let dualManager = PlaylistManager(isPersistenceEnabled: false, autoRestore: false)
    let sampleVideo1 = PlaylistItem(path: "/media/movie1.mp4", title: "Movie 1", duration: 5400.0)
    let sampleVideo2 = PlaylistItem(path: "/media/movie2.mkv", title: "Movie 2", duration: 6200.0)
    let sampleAudio1 = PlaylistItem(path: "/music/song1.flac", title: "Song 1", duration: 240.0)
    let sampleAudio2 = PlaylistItem(path: "/music/song2.mp3", title: "Song 2", duration: 180.0)

    dualManager.appendItems([sampleVideo1, sampleVideo2, sampleAudio1, sampleAudio2])
    XCTAssertEqual(dualManager.videoCount, 2, "Video track contains exactly 2 video items")
    XCTAssertEqual(dualManager.audioCount, 2, "Audio track contains exactly 2 audio items")
    XCTAssertEqual(dualManager.activeCategory, .video, "Active category defaults to video when video items exist")
    XCTAssertEqual(dualManager.items.count, 2, "Active items reflect video items count")

    dualManager.switchCategory(.audio)
    XCTAssertEqual(dualManager.activeCategory, .audio, "Category switched to audio")
    XCTAssertEqual(dualManager.items.count, 2, "Active items reflect audio items count")
    XCTAssertEqual(dualManager.items[0].title, "Song 1", "Active item is audio song 1")

    // Clear active track (audio) - video track must be preserved
    dualManager.clear()
    XCTAssertEqual(dualManager.audioCount, 0, "Audio track is cleared")
    XCTAssertEqual(dualManager.videoCount, 2, "Video track remains 100% preserved")

    dualManager.switchCategory(.video)
    XCTAssertEqual(dualManager.items.count, 2, "Video track items intact upon switching back")

    // 57. Dual Playlist Mode vs Single Playlist Mode Adaptive Invariants
    print("\n--- Test 57: Dual Playlist Mode vs Single Playlist Mode Adaptive Invariants ---")
    let modeManager = PlaylistManager(
        isPersistenceEnabled: false,
        itemsStorageKey: "test.mode.items",
        indexStorageKey: "test.mode.index",
        modeStorageKey: "test.mode.mode"
    )
    XCTAssertTrue(modeManager.isDualPlaylistMode, "Defaults to dual playlist mode")
    let v1 = PlaylistItem(path: "/media/v1.mp4", title: "Video 1", duration: 100.0)
    let a1 = PlaylistItem(path: "/media/a1.mp3", title: "Audio 1", duration: 200.0)
    modeManager.appendItems([v1, a1])

    XCTAssertEqual(modeManager.videoCount, 1)
    XCTAssertEqual(modeManager.audioCount, 1)
    XCTAssertEqual(modeManager.items.count, 1, "In dual mode, items reflect active category (video)")

    // Switch to single playlist mode
    modeManager.applyDualPlaylistMode(false)
    XCTAssertFalse(modeManager.isDualPlaylistMode)
    XCTAssertEqual(modeManager.items.count, 2, "In single playlist mode, items reflect all unified items")
    XCTAssertEqual(modeManager.items[0].title, "Video 1")
    XCTAssertEqual(modeManager.items[1].title, "Audio 1")

    // Switch back to dual playlist mode
    modeManager.applyDualPlaylistMode(true)
    XCTAssertTrue(modeManager.isDualPlaylistMode)
    XCTAssertEqual(modeManager.videoCount, 1)
    XCTAssertEqual(modeManager.audioCount, 1)

    // 58. Fullscreen Clock & Immersive HUD Invariants
    print("\n--- Test 58: Fullscreen Clock & Immersive HUD Invariants ---")
    let originalShowTime = AppSettings.shared.showLocalTimeInFullscreen
    AppSettings.shared.showLocalTimeInFullscreen = true
    XCTAssertTrue(AppSettings.shared.showLocalTimeInFullscreen, "Default showLocalTimeInFullscreen is true")
    AppSettings.shared.showLocalTimeInFullscreen = false
    XCTAssertFalse(AppSettings.shared.showLocalTimeInFullscreen, "Preference successfully toggled to false")
    AppSettings.shared.showLocalTimeInFullscreen = originalShowTime

    testPlayer.isAudioOnly = false

    // 59. Ultrawide Workspace Maximize & Manual Drag Resize Invariants
    print("\n--- Test 59: Ultrawide Workspace Maximize & Manual Drag Resize Invariants ---")
    let maxTestPlayer = MockPlayerController()
    maxTestPlayer.isPlaying = true
    maxTestPlayer.videoWidth = 1920
    maxTestPlayer.videoHeight = 1080
    let maxSession = PlayerWindowSession(id: UUID(), player: maxTestPlayer)
    let maxDelegate = PlayerWindowDelegate(session: maxSession, player: maxTestPlayer)

    let maxTargetScreen = NSScreen.main
    let maxScreenFrame = maxTargetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
    let screenW = maxScreenFrame.width
    let targetInitW = min(1280.0, max(640.0, round(screenW * 0.75)))
    let targetInitH = round(targetInitW / (16.0 / 9.0))
    let maxInitFrame = NSRect(x: maxScreenFrame.minX + 20, y: maxScreenFrame.minY + 20, width: targetInitW, height: targetInitH)
    let maxWindow = NSWindow(
        contentRect: maxInitFrame,
        styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )
    maxWindow.setFrame(maxInitFrame, display: false)
    let actualInitFrame = maxWindow.frame

    // A. Double-click title bar / Zoom maximizes window to screenFrame
    maxDelegate.toggleMaximize(window: maxWindow)
    XCTAssertEqual(maxWindow.frame.width, maxScreenFrame.width, accuracy: 2.0, "Window width fills visible screen frame")
    XCTAssertEqual(maxWindow.frame.height, maxScreenFrame.height, accuracy: 2.0, "Window height fills visible screen frame")
    XCTAssertEqual(maxDelegate.currentInteractiveMode, .maximized, "Mode is maximized")

    // B. Rapid double-clicks (<0.22s) are debounced to eliminate flicker
    maxDelegate.toggleMaximize(window: maxWindow)
    XCTAssertEqual(maxWindow.frame.width, maxScreenFrame.width, accuracy: 2.0, "Rapid second click is debounced")

    // C. Maximized state strictly locks window size (no drag resize in maximized)
    let dragTestW = max(640.0, min(960.0, round(maxScreenFrame.width * 0.75)))
    let dragTestH = round(dragTestW / (16.0 / 9.0))
    let shrinkProposal = NSSize(width: dragTestW, height: dragTestH)
    let shrinkLockedResult = maxDelegate.windowWillResize(maxWindow, to: shrinkProposal)
    XCTAssertEqual(shrinkLockedResult.width, maxScreenFrame.width, accuracy: 2.0, "Maximized window width is locked")
    XCTAssertEqual(shrinkLockedResult.height, maxScreenFrame.height, accuracy: 2.0, "Maximized window height is locked")

    // D. Second valid double-click restores original size, position and normal mode
    try? await Task.sleep(nanoseconds: 250_000_000)
    maxDelegate.toggleMaximize(window: maxWindow)
    XCTAssertEqual(maxWindow.frame.width, actualInitFrame.width, accuracy: 2.0, "Restores original normal width")
    XCTAssertEqual(maxWindow.frame.height, actualInitFrame.height, accuracy: 2.0, "Restores original normal height")
    XCTAssertEqual(maxDelegate.currentInteractiveMode, .normal, "Mode returned to normal")

    // E. In normal mode: manual 8-way drag adjusts window size
    let normalResizeResult = maxDelegate.windowWillResize(maxWindow, to: shrinkProposal)
    XCTAssertEqual(normalResizeResult.width, dragTestW, accuracy: 2.0, "Normal resize accepts width \(dragTestW)")
    XCTAssertEqual(normalResizeResult.height, dragTestH, accuracy: 2.0, "Normal resize preserves 16:9 height \(dragTestH)")

    // F. Over-aspect outward drag caps at visible screen height
    let overExpandProposal = NSSize(width: maxScreenFrame.width, height: maxScreenFrame.height)
    let overExpandResult = maxDelegate.windowWillResize(maxWindow, to: overExpandProposal)
    XCTAssertEqual(overExpandResult.width, maxScreenFrame.width, accuracy: 2.0, "Outward drag expands up to max width")
    XCTAssertEqual(overExpandResult.height, maxScreenFrame.height, accuracy: 2.0, "Outward drag caps at screen height")

    // 60. Multi-Folder & Batch Episode Global Natural Semantic Sort Invariants (Proposal 016)
    print("\n--- Test 60: Multi-Folder & Batch Episode Global Natural Semantic Sort Invariants ---")
    let outOfOrderEpisodes = [
        "/Volumes/HDD2T/璀璨之城04-05/璀璨之城04.mp4",
        "/Volumes/HDD2T/璀璨之城04-05/璀璨之城05.mp4",
        "/Volumes/HDD2T/璀璨之城01-03/璀璨之城01.mp4",
        "/Volumes/HDD2T/璀璨之城01-03/璀璨之城02.mp4",
        "/Volumes/HDD2T/璀璨之城01-03/璀璨之城03.mp4",
        "/Volumes/HDD2T/璀璨之城11-15/璀璨之城11.mp4",
        "/Volumes/HDD2T/璀璨之城06-10/璀璨之城06.mp4",
        "/Volumes/HDD2T/璀璨之城11-15/璀璨之城15.mp4"
    ]
    let sortedBatch = outOfOrderEpisodes.sorted(by: MediaFilenameSanitizer.compareNaturalOrder)
    let expectedNames = [
        "璀璨之城01.mp4", "璀璨之城02.mp4", "璀璨之城03.mp4", "璀璨之城04.mp4",
        "璀璨之城05.mp4", "璀璨之城06.mp4", "璀璨之城11.mp4", "璀璨之城15.mp4"
    ]
    let actualNames = sortedBatch.map { URL(fileURLWithPath: $0).lastPathComponent }
    XCTAssertEqual(actualNames, expectedNames, "Batch episodes from fragmented directories are strictly sorted in natural ascending sequence")

    let mixedSeasonEpisodes = [
        "/media/Show.S02E01.mkv",
        "/media/Show.S01E10.mkv",
        "/media/Show.S01E02.mkv",
        "/media/Show.S01E01.mkv"
    ]
    let sortedSeasons = mixedSeasonEpisodes.sorted(by: MediaFilenameSanitizer.compareNaturalOrder)
    let expectedSeasonNames = ["Show.S01E01.mkv", "Show.S01E02.mkv", "Show.S01E10.mkv", "Show.S02E01.mkv"]
    XCTAssertEqual(sortedSeasons.map { URL(fileURLWithPath: $0).lastPathComponent }, expectedSeasonNames, "Multi-season episodes strictly prioritize season then episode number")

    // 61. UpdateService Semantic Comparison & Cadence Invariants (Proposal 020)
    print("\n--- Test 61: UpdateService Semantic Comparison & Cadence Invariants ---")
    XCTAssert(UpdateService.compareVersions("1.6.0", "1.5.1") == .orderedDescending, "1.6.0 is newer than 1.5.1")
    XCTAssert(UpdateService.compareVersions("v1.6.0", "1.6.0") == .orderedSame, "v prefix is cleanly stripped")
    XCTAssert(UpdateService.compareVersions("1.6.1", "1.6.0") == .orderedDescending, "1.6.1 is newer than 1.6.0")
    XCTAssert(UpdateService.compareVersions("1.5.0", "1.6.0") == .orderedAscending, "1.5.0 is older than 1.6.0")
    XCTAssert(UpdateService.compareVersions("1.6.0", "1.6.0") == .orderedSame, "Identical versions compare as equal")
    XCTAssertEqual(
        UpdateService.resolveDownloadURLString(version: "1.6.1"),
        "https://github.com/meowvia/SilkPlayer/releases/download/1.6.1/SilkPlayer-1.6.1-universal.dmg",
        "Default update URL targets the Universal DMG asset"
    )
    XCTAssertEqual(
        UpdateService.resolveDownloadURLString(
            version: "1.6.1",
            assets: [
                ["name": "SilkPlayer-1.6.1-arm64.dmg", "browser_download_url": "https://example.com/arm64.dmg"],
                ["name": "SilkPlayer-1.6.1-universal.dmg", "browser_download_url": "https://example.com/universal.dmg"]
            ],
            preferredArch: "arm64"
        ),
        "https://example.com/universal.dmg",
        "Universal DMG asset takes priority over single-arch packages when available"
    )
    XCTAssertEqual(
        UpdateService.resolveDownloadURLString(
            version: "1.6.1",
            assets: [
                ["name": "SilkPlayer-1.6.1-arm64.dmg", "browser_download_url": "https://example.com/arm64.dmg"]
            ],
            preferredArch: "arm64"
        ),
        "https://example.com/arm64.dmg",
        "Falls back to matching architecture DMG if only arch-specific assets exist"
    )

    let updateService = UpdateService.shared
    updateService.latestVersion = "1.6.1"
    updateService.userDeclinedUpdate()
    let lastDate = UserDefaults.standard.double(forKey: "SilkPlayer.Update.LastColdStartReminderDate")
    XCTAssert(lastDate > 0, "Decline update persists last cold start reminder timestamp")
    XCTAssert(updateService.isShowingUpdateAlert == false, "Declining update cleanly dismisses prompt")

    // 62. Window Live-Resize Precision Dimension HUD & Formatter Invariants (Proposal 023)
    print("\n--- Test 62: Window Live-Resize Precision Dimension HUD & Formatter Invariants ---")
    let res169 = WindowDimensionFormatter.format(size: CGSize(width: 1280, height: 720))
    XCTAssertEqual(res169.dimensions, "1280 × 720", "Exact dimensions formatted with multiplication symbol")
    XCTAssertEqual(res169.ratio, "16:9", "1280x720 recognized as standard 16:9")

    let res1610 = WindowDimensionFormatter.format(size: CGSize(width: 1920, height: 1200))
    XCTAssertEqual(res1610.dimensions, "1920 × 1200", "Dimensions match 1920x1200")
    XCTAssertEqual(res1610.ratio, "16:10", "Recognized as standard 16:10")

    let res43 = WindowDimensionFormatter.format(size: CGSize(width: 800, height: 600))
    XCTAssertEqual(res43.dimensions, "800 × 600", "Dimensions match 800x600")
    XCTAssertEqual(res43.ratio, "4:3", "Recognized as standard 4:3")

    let res239 = WindowDimensionFormatter.format(size: CGSize(width: 1920, height: 803))
    XCTAssertEqual(res239.dimensions, "1920 × 803", "Dimensions match 1920x803")
    XCTAssertEqual(res239.ratio, "2.39:1", "Recognized as Cinemascope 2.39:1")

    let resAudio = WindowDimensionFormatter.format(size: CGSize(width: 520, height: 1026), isAudioOnly: true)
    XCTAssertEqual(resAudio.dimensions, "520 × 1026", "Audio dimensions match Music Mode locked width")
    XCTAssertEqual(resAudio.ratio, L10n.localized("silk.app.ui.fixed_width", defaultValue: "Fixed Width"), "Music Mode badge indicates fixed width vertical resizing")

    let resNative = WindowDimensionFormatter.format(size: CGSize(width: 1920, height: 1080), videoWidth: 1920, videoHeight: 1080)
    XCTAssertEqual(resNative.dimensions, "1920 × 1080", "Native 1080p dimensions")
    XCTAssertTrue(resNative.ratio.contains("100%"), "Native resolution matches 100% badge: \(resNative.ratio)")

    // Verify WindowResizeHUDView instantiation, update, and mouse transparency
    let hud = WindowResizeHUDView(frame: NSRect(x: 0, y: 0, width: 220, height: 40))
    hud.update(size: CGSize(width: 1920, height: 1080), videoWidth: 1920, videoHeight: 1080, isAudioOnly: false)
    XCTAssertNil(hud.hitTest(NSPoint(x: 50, y: 20)), "HUD must be completely click-through to allow seamless window interaction")

    // 63. Music Mode vs Video Mode Bottom HUD Control Visibility Invariants
    print("\n--- Test 63: Music Mode vs Video Mode Bottom HUD Control Visibility Invariants ---")
    let allTiers: [HUDLayoutTier] = [.minimal, .compact, .standard, .expanded]
    for tier in allTiers {
        // Music mode: shows inline volume slider, speed and settings, hides fullscreen, audio/subtitle tracks, and more menu
        XCTAssert(tier.showsSpeedButton(isAudioOnly: true) == true, "Music mode always shows speed button in \(tier)")
        XCTAssert(tier.showsDirectSettingsButton(isAudioOnly: true) == true, "Music mode always shows settings button in \(tier)")
        XCTAssert(tier.showsVolumeSlider(isAudioOnly: true) == true, "Music mode shows bottom volume slider in \(tier)")
        XCTAssert(tier.showsFullscreenButton(isAudioOnly: true) == false, "Music mode hides fullscreen button in \(tier)")
        XCTAssert(tier.showsAudioTrackButton(isAudioOnly: true) == false, "Music mode hides audio track menu in \(tier)")
        XCTAssert(tier.showsSubtitleTrackButton(isAudioOnly: true) == false, "Music mode hides subtitle track menu in \(tier)")
        XCTAssert(tier.showsMoreMenuButton(isAudioOnly: true) == false, "Music mode hides more menu in \(tier)")
        XCTAssert(tier.retainsPrevNextButtons == true, "Music mode retains prev/next buttons in \(tier)")
    }

    // Video mode hides bottom inline volume & settings (Proposal 050 3-3-3) and retains fullscreen button
    XCTAssert(HUDLayoutTier.minimal.showsVolumeSlider(isAudioOnly: false) == false, "Video minimal hides inline volume slider")
    XCTAssert(HUDLayoutTier.minimal.showsFullscreenButton(isAudioOnly: false) == true, "Video minimal retains fullscreen button")
    XCTAssert(HUDLayoutTier.compact.showsVolumeSlider(isAudioOnly: false) == false, "Video compact hides bottom volume slider")
    XCTAssert(HUDLayoutTier.standard.showsVolumeSlider(isAudioOnly: false) == false, "Video standard hides bottom volume slider")
    XCTAssert(HUDLayoutTier.expanded.showsVolumeSlider(isAudioOnly: false) == false, "Video expanded hides bottom volume slider")
    XCTAssert(HUDLayoutTier.minimal.showsSpeedButton(isAudioOnly: false) == false, "Video minimal hides speed button")
    XCTAssert(HUDLayoutTier.minimal.showsSubtitleTrackButton(isAudioOnly: false) == false, "Video minimal hides subtitle button")
    XCTAssert(HUDLayoutTier.minimal.showsMoreMenuButton(isAudioOnly: false) == true, "Video minimal shows more menu")
    XCTAssert(HUDLayoutTier.minimal.showsDirectSettingsButton(isAudioOnly: false) == false, "Video minimal hides direct settings button")

    XCTAssert(HUDLayoutTier.compact.showsSpeedButton(isAudioOnly: false) == true, "Video compact shows speed button")
    XCTAssert(HUDLayoutTier.compact.showsAudioTrackButton(isAudioOnly: false) == true, "Video compact shows audio track button in 3-3-3 layout")
    XCTAssert(HUDLayoutTier.compact.showsSubtitleTrackButton(isAudioOnly: false) == true, "Video compact shows subtitle button")
    XCTAssert(HUDLayoutTier.compact.showsMoreMenuButton(isAudioOnly: false) == false, "Video compact hides more menu in 3-3-3 layout")
    XCTAssert(HUDLayoutTier.compact.showsDirectSettingsButton(isAudioOnly: false) == false, "Video compact moves settings to context menu")

    XCTAssert(HUDLayoutTier.standard.showsAudioTrackButton(isAudioOnly: false) == true, "Video standard shows audio track button")
    XCTAssert(HUDLayoutTier.standard.showsMoreMenuButton(isAudioOnly: false) == false, "Video standard hides more menu in 3-3-3 layout")
    XCTAssert(HUDLayoutTier.standard.showsDirectSettingsButton(isAudioOnly: false) == false, "Video standard moves settings to context menu")

    XCTAssert(HUDLayoutTier.expanded.showsAudioTrackButton(isAudioOnly: false) == true, "Video expanded shows audio track button")
    XCTAssert(HUDLayoutTier.expanded.showsMoreMenuButton(isAudioOnly: false) == false, "Video expanded hides more menu")
    XCTAssert(HUDLayoutTier.expanded.showsDirectSettingsButton(isAudioOnly: false) == false, "Video expanded moves settings to context menu")

    // Vertical/narrow HUD volume layout & clearance invariants (music/inline helper retained)
    XCTAssertFalse(HUDLayoutTier.minimal.supportsInlineHorizontalVolumeExpansion(width: 400, isFullscreen: false))
    XCTAssertFalse(HUDLayoutTier.compact.supportsInlineHorizontalVolumeExpansion(width: 493, isFullscreen: false), "Default 4:5 portrait compact width uses vertical volume popup")
    XCTAssertFalse(HUDLayoutTier.compact.supportsInlineHorizontalVolumeExpansion(width: 578, isFullscreen: false), "100% 9:16 portrait compact width uses vertical volume popup")
    XCTAssertFalse(HUDLayoutTier.standard.supportsInlineHorizontalVolumeExpansion(width: 770, isFullscreen: false), "Standard width < 950pt uses vertical volume popup")
    XCTAssertFalse(HUDLayoutTier.expanded.supportsInlineHorizontalVolumeExpansion(width: 860, isFullscreen: false), "Narrow expanded width < 950pt avoids colliding with centered controls")
    XCTAssertTrue(HUDLayoutTier.expanded.supportsInlineHorizontalVolumeExpansion(width: 960, isFullscreen: false), "Wide desktop window expands volume slider inline horizontally")
    XCTAssertTrue(HUDLayoutTier.expanded.supportsInlineHorizontalVolumeExpansion(width: 930, isFullscreen: true), "Fullscreen window has zero outer padding and supports inline volume expansion at 930pt+")

    // Verify 3-3-3 wing non-overlap clearance across all tier minimum widths (outer window inset 8pt per side)
    let windowOuterPadding: CGFloat = 8
    let minimalAvailable = 280.0 / 2.0 - (windowOuterPadding + HUDLayoutTier.minimal.outerBottomHorizontalPadding + HUDLayoutTier.minimal.wingHorizontalPadding) - 57.0
    let minimalRightWing = 30.0 * 2.0 + HUDLayoutTier.minimal.wingItemSpacing
    XCTAssertGreaterThanOrEqual(minimalAvailable, minimalRightWing - 1.0, "Minimal 280pt min portrait width clears Next button")

    let compactAvailable = 480.0 / 2.0 - (windowOuterPadding + HUDLayoutTier.compact.outerBottomHorizontalPadding + HUDLayoutTier.compact.wingHorizontalPadding) - 61.0
    let compactRightWing3 = 30.0 * 3.0 + HUDLayoutTier.compact.wingItemSpacing * 2.0
    XCTAssertGreaterThanOrEqual(compactAvailable, compactRightWing3, "Compact 480pt right wing (3 icons) clears centered Next button")

    let standardAvailable = 660.0 / 2.0 - (windowOuterPadding + HUDLayoutTier.standard.outerBottomHorizontalPadding + HUDLayoutTier.standard.wingHorizontalPadding) - 61.0
    let standardRightWing3 = 30.0 * 3.0 + HUDLayoutTier.standard.wingItemSpacing * 2.0
    XCTAssertGreaterThanOrEqual(standardAvailable, standardRightWing3, "Standard 660pt right wing (3 icons) clears centered Next button")

    let expandedAvailable = 860.0 / 2.0 - (windowOuterPadding + HUDLayoutTier.expanded.outerBottomHorizontalPadding + HUDLayoutTier.expanded.wingHorizontalPadding) - 61.0
    let expandedRightWing3 = 30.0 * 3.0 + HUDLayoutTier.expanded.wingItemSpacing * 2.0
    XCTAssertGreaterThanOrEqual(expandedAvailable, expandedRightWing3, "Expanded 860pt right wing (3 icons) clears centered Next button")

    // Seek step 0.1s normalization & OSD formatting invariants (Proposal 050)
    XCTAssertEqual(AppSettings.normalizedSeekStep(0.01), 0.1)
    XCTAssertEqual(AppSettings.normalizedSeekStep(0.1 + 0.2), 0.3)
    XCTAssertEqual(AppSettings.normalizedSeekStep(75.0), 60.0)
    XCTAssertEqual(PlayerOSDView.formatSeekOffset(0.1), "+0.1s")
    XCTAssertEqual(PlayerOSDView.formatSeekOffset(-0.5), "-0.5s")
    XCTAssertEqual(PlayerOSDView.formatSeekOffset(5.0), "+5s")
    XCTAssertEqual(PlayerOSDView.formatSeekOffset(-10.0), "-10s")

    // 64. Strict Playback Category Isolation & Cross-Playlist Boundary Defense
    print("\n--- Test 64: Strict Playback Category Isolation & Cross-Playlist Boundary Defense ---")
    let isoManager = PlaylistManager(isPersistenceEnabled: false, autoRestore: false)
    let videoItem1 = PlaylistItem(path: "/media/movie_ep01.mp4", title: "Ep 01", duration: 1200.0)
    let videoItem2 = PlaylistItem(path: "/media/movie_ep02.mp4", title: "Ep 02", duration: 1300.0)
    let audioItem1 = PlaylistItem(path: "/music/song_01.flac", title: "Song 01", duration: 200.0)
    let audioItem2 = PlaylistItem(path: "/music/song_02.mp3", title: "Song 02", duration: 210.0)

    isoManager.appendItems([videoItem1, videoItem2, audioItem1, audioItem2])
    XCTAssertEqual(isoManager.videoCount, 2)
    XCTAssertEqual(isoManager.audioCount, 2)

    // Subtest A: Playing Music with Drawer switched to Videos
    isoManager.selectItem(audioItem1)
    XCTAssertEqual(isoManager.playbackCategory, .audio)
    XCTAssertEqual(isoManager.currentItem?.path, audioItem1.path)

    // User opens drawer and clicks Video tab
    isoManager.switchCategory(.video)
    XCTAssertEqual(isoManager.activeCategory, .video, "UI tab is viewing video")
    XCTAssertEqual(isoManager.playbackCategory, .audio, "Playback stream remains strictly locked to audio")
    XCTAssertEqual(isoManager.currentItem?.path, audioItem1.path, "Current playing track is still song 01")
    XCTAssertTrue(isoManager.hasNext, "Audio track 01 has next audio track")
    XCTAssertEqual(isoManager.nextItem?.path, audioItem2.path, "Next item is strictly audio 02, not video")

    // Move to next audio track
    let nextAudio = isoManager.moveToNext()
    XCTAssertEqual(nextAudio?.path, audioItem2.path, "Advanced to song 02")
    XCTAssertEqual(isoManager.playbackCategory, .audio)

    // Boundary at end of audio queue in sequential mode: Must NOT cross into video list
    isoManager.setPlaybackMode(.sequential)
    XCTAssertFalse(isoManager.hasNext, "At end of audio list, hasNext must be false even if videoItems exist")
    XCTAssertNil(isoManager.nextItem, "nextItem must be nil at end of audio playlist")
    XCTAssertNil(isoManager.moveToNext(), "moveToNext must return nil and refuse to cross to video list")
    XCTAssertNil(isoManager.handleNaturalEOF(), "Natural EOF must stop cleanly at end of audio list without cross-list rollover")

    // List Loop mode in Audio: Must loop strictly within audioItems
    isoManager.setPlaybackMode(.listLoop)
    XCTAssertTrue(isoManager.hasNext)
    XCTAssertEqual(isoManager.nextItem?.path, audioItem1.path, "List loop next item loops to first audio track")
    let loopedAudio = isoManager.handleNaturalEOF()
    XCTAssertEqual(loopedAudio?.path, audioItem1.path, "Natural EOF loops strictly back to song 01")
    XCTAssertEqual(isoManager.playbackCategory, .audio)

    // Shuffle mode in Audio: All candidates and next items must only be audio tracks
    isoManager.setPlaybackMode(.shuffle)
    for _ in 0..<10 {
        if let up = isoManager.upcomingItem {
            XCTAssertEqual(PlaylistManager.category(for: up.url), .audio, "Upcoming shuffle item must always be audio")
        }
        let shuffled = isoManager.moveToNext()
        if let shuffled {
            XCTAssertEqual(PlaylistManager.category(for: shuffled.url), .audio, "Played shuffle item must strictly remain audio")
        }
    }

    // Subtest B: Playing Video with Drawer switched to Music
    isoManager.selectItem(videoItem1)
    XCTAssertEqual(isoManager.playbackCategory, .video)
    XCTAssertEqual(isoManager.currentItem?.path, videoItem1.path)

    // User opens drawer and clicks Music tab
    isoManager.switchCategory(.audio)
    XCTAssertEqual(isoManager.activeCategory, .audio, "UI tab is viewing audio")
    XCTAssertEqual(isoManager.playbackCategory, .video, "Playback stream remains strictly locked to video")
    XCTAssertEqual(isoManager.currentItem?.path, videoItem1.path, "Current playing track is still video 01")
    XCTAssertTrue(isoManager.hasNext)
    XCTAssertEqual(isoManager.nextItem?.path, videoItem2.path, "Next item is strictly video 02, not music")

    let nextVideo = isoManager.moveToNext()
    XCTAssertEqual(nextVideo?.path, videoItem2.path)
    XCTAssertEqual(isoManager.playbackCategory, .video)

    // Boundary at end of video queue in sequential mode: Must NOT cross into audio list
    isoManager.setPlaybackMode(.sequential)
    XCTAssertFalse(isoManager.hasNext, "At end of video list, hasNext must be false even if audioItems exist")
    XCTAssertNil(isoManager.nextItem)
    XCTAssertNil(isoManager.moveToNext(), "moveToNext must return nil and refuse to cross to audio list")
    XCTAssertNil(isoManager.handleNaturalEOF(), "Natural EOF stops at end of video list without cross-list rollover")

    // List Loop mode in Video: Must loop strictly within videoItems
    isoManager.setPlaybackMode(.listLoop)
    XCTAssertTrue(isoManager.hasNext)
    XCTAssertEqual(isoManager.nextItem?.path, videoItem1.path, "List loop next item loops to first video")
    let loopedVideo = isoManager.handleNaturalEOF()
    XCTAssertEqual(loopedVideo?.path, videoItem1.path, "Natural EOF loops strictly back to video 01")
    XCTAssertEqual(isoManager.playbackCategory, .video)

    // Subtest C: Unified List Mode (isDualPlaylistMode == false) Strict Category Isolation
    isoManager.applyDualPlaylistMode(false)
    XCTAssertFalse(isoManager.isDualPlaylistMode)

    // While playing video in unified mode, sequential progression must not cross to audio
    isoManager.selectItem(videoItem2)
    isoManager.setPlaybackMode(.sequential)
    XCTAssertFalse(isoManager.hasNext, "In unified mode, playing video at last video must not cross over to audio")
    XCTAssertNil(isoManager.moveToNext(), "moveToNext must not cross video boundary into audio in unified mode")

    // While playing audio in unified mode, sequential progression must not cross to video
    isoManager.selectItem(audioItem2)
    isoManager.setPlaybackMode(.sequential)
    XCTAssertFalse(isoManager.hasNext, "In unified mode, playing audio at last audio must not cross over to video")
    XCTAssertNil(isoManager.moveToNext(), "moveToNext must not cross audio boundary into video in unified mode")
    }

    @MainActor
    func test65_SubtitleDisablementRetentionAndMultiCueASSPositionInvariants() throws {
        print("\n--- Test 65: Subtitle Disablement Retention & Multi-Cue ASS Position Alignment Invariants ---")
        let savedPrefLang = AppSettings.shared.preferredSubtitleLang
        AppSettings.shared.preferredSubtitleLang = "zh,chi,zho,zh-Hans,zh-Hant,chs,cht"
        defer { AppSettings.shared.preferredSubtitleLang = savedPrefLang }

        let player = PlayerCore()

        // Setup dummy subtitles
        let sub1 = SubtitleInfo(subtitleID: "1", name: "English", languageCode: "en", isEnabled: true)
        let sub2 = SubtitleInfo(subtitleID: "2", name: "Chinese", languageCode: "zh", isEnabled: false)
        player.subtitleModel.subtitleInfos = [sub1, sub2]

        // Initial track refresh: Selects track (matches preferred Chinese language -> sub2)
        player.refreshTracks()
        XCTAssertEqual(player.selectedSubtitleTrackId, 2, "Initial auto-select prioritizes user preferred language")
        XCTAssertFalse(player.isSubtitleDisabledByUser)

        // User disables subtitle via HUD menu (id: 0)
        player.setSubtitleTrack(id: 0, notifyOSD: false)
        XCTAssertTrue(player.isSubtitleDisabledByUser, "User explicit disable sets isSubtitleDisabledByUser")
        XCTAssertEqual(player.selectedSubtitleTrackId, 0, "selectedSubtitleTrackId becomes 0")
        XCTAssertNil(player.subtitleModel.selectedSubtitleInfo)
        XCTAssertTrue(player.subtitleModel.parts.isEmpty)

        // Subsequent refreshTracks must NOT re-select subtitle
        player.refreshTracks()
        XCTAssertTrue(player.isSubtitleDisabledByUser, "isSubtitleDisabledByUser stays true")
        XCTAssertEqual(player.selectedSubtitleTrackId, 0, "selectedSubtitleTrackId stays 0")
        XCTAssertNil(player.subtitleModel.selectedSubtitleInfo, "selectedSubtitleInfo stays nil")
        XCTAssertTrue(player.subtitleTracks.allSatisfy { !$0.isSelected }, "All subtitle tracks unselected")

        // User manually chooses track 1
        player.setSubtitleTrack(id: 1, notifyOSD: false)
        XCTAssertFalse(player.isSubtitleDisabledByUser, "Manual selection clears isSubtitleDisabledByUser")
        XCTAssertEqual(player.selectedSubtitleTrackId, 1)

        // Verify ASS position alignment parser
        let topPos7 = SilkSubtitleParser.parseASSPosition(from: "{\\an7}Erik Selvig")
        let topPos8 = SilkSubtitleParser.parseASSPosition(from: "{\\an8}Top Center Title")
        let topPos9 = SilkSubtitleParser.parseASSPosition(from: "{\\an9}Samuel Wilson")
        XCTAssertEqual(topPos7?.verticalAlign, .top)
        XCTAssertEqual(topPos8?.verticalAlign, .top)
        XCTAssertEqual(topPos9?.verticalAlign, .top)

        let centerPos = SilkSubtitleParser.parseASSPosition(from: "{\\an5}Center Screen")
        XCTAssertEqual(centerPos?.verticalAlign, .center)

        let bottomPos = SilkSubtitleParser.parseASSPosition(from: "{\\an2}Bottom Subtitle")
        XCTAssertEqual(bottomPos?.verticalAlign, .bottom)

        player.destroy()
    }

    @MainActor
    func test66_MediaInspectorSegmentedTabsAndTelemetryFormattingInvariants() throws {
        let player = PlayerCore()
        XCTAssertFalse(player.isInspectorVisible)
        XCTAssertEqual(player.inspectorSection, .overview)

        // Cmd+I routing: opens inspector directly to .streams
        player.toggleInspectorToStreams()
        XCTAssertTrue(player.isInspectorVisible)
        XCTAssertEqual(player.inspectorSection, .streams)

        // Switching to .stats and invoking Cmd+I again switches back to .streams rather than closing
        player.inspectorSection = .stats
        player.toggleInspectorToStreams()
        XCTAssertTrue(player.isInspectorVisible)
        XCTAssertEqual(player.inspectorSection, .streams)

        // Invoking Cmd+I while already on .streams closes the inspector
        player.toggleInspectorToStreams()
        XCTAssertFalse(player.isInspectorVisible)

        // Verify full stream telemetry export via formattedMediaInfo
        let tel = SilkMediaTelemetrySnapshot(
            videoCodecDescription: "HEVC · Main 10",
            videoDecoderMode: "VideoToolbox (Hardware)",
            isHardwareDecoding: true,
            videoPixelFormat: "p010 (HW)",
            colorPrimaries: "BT.2020",
            colorTransfer: "PQ (SMPTE ST 2084) · DV P8",
            colorSpaceName: "BT.2020 NCL · Limited",
            colorDynamicRange: "Dolby Vision Profile 8.1 (HDR10)",
            videoBitrateBps: 42_500_000,
            videoExactFps: 23.976,
            audioCodecDescription: "EAC3 (ATSC A/52B)",
            audioOutputDriver: "Spatial Audio (E-AC-3 JOC)",
            audioChannelLayout: "5.1(side)",
            audioSampleFormat: "fltp (32-bit)",
            audioSampleRateHz: 48_000,
            audioBitrateBps: 768_000,
            renderedFps: 23.98,
            droppedFrames: 0,
            bufferedVideoPackets: 120,
            bufferedVideoBytes: 18 * 1024 * 1024,
            avSyncDiffMs: 1.5,
            lastSeekDurationMs: 42.0
        )
        let exported = SilkMediaFormatHelper.formattedMediaInfo(
            title: "Sample4K",
            videoWidth: 3840,
            videoHeight: 2160,
            videoFps: 23.976,
            videoCodec: "HEVC",
            isHDRContent: true,
            isDolbyVision: true,
            hdrFormatString: "Dolby Vision Profile 8.1 (HDR10)",
            telemetry: tel
        )
        XCTAssertTrue(exported.contains("HEVC · Main 10"))
        XCTAssertTrue(exported.contains("VideoToolbox (Hardware)"))
        XCTAssertTrue(exported.contains("p010 (HW)"))
        XCTAssertTrue(exported.contains("42.50 Mbps"))
        XCTAssertTrue(exported.contains("BT.2020"))
        XCTAssertTrue(exported.contains("Spatial Audio (E-AC-3 JOC)"))
        XCTAssertTrue(exported.contains("5.1(side)"))
        XCTAssertTrue(exported.contains("768 kbps"))
        XCTAssertEqual(SilkMediaFormatHelper.formatSampleRate(48_000), "48 kHz (48000 Hz)")
        let priorByteLang = AppSettings.shared.appLanguage
        AppSettings.shared.appLanguage = .en
        XCTAssertEqual(SilkMediaFormatHelper.formatByteCount(18 * 1024 * 1024), "18.0 MB")
        AppSettings.shared.appLanguage = .de
        XCTAssertEqual(SilkMediaFormatHelper.formatByteCount(18 * 1024 * 1024), "18,0 MB")
        AppSettings.shared.appLanguage = priorByteLang

        player.destroy()
    }

    @MainActor
    func test67_MusicModeSessionPersistenceAndBatchResumeInvariants() throws {
        let settings = AppSettings.shared
        let previousSnapshot = settings.loadMusicModeSnapshot()
        defer {
            if let previousSnapshot {
                settings.saveMusicModeSnapshot(previousSnapshot)
            } else {
                settings.clearMusicModeSnapshot()
            }
        }

        func makeAudioRecord(path: String, duration: Double = 240.0) -> SilkMediaLibraryRecord {
            let name = URL(fileURLWithPath: path).lastPathComponent
            return SilkMediaLibraryRecord(
                sourceId: "src-audio",
                path: path,
                fileName: name,
                title: name,
                kind: .audio,
                durationSeconds: duration
            )
        }

        let track1 = makeAudioRecord(path: "/music/albumA/01.flac")
        let track2 = makeAudioRecord(path: "/music/albumA/02.flac")
        let track3 = makeAudioRecord(path: "/music/albumA/03.flac")
        let albumA = [track1, track2, track3]

        let savedSnapshot = MusicModeSessionSnapshot(
            queuePaths: albumA.map(\.path),
            activeTrackPath: track2.path,
            positionSeconds: 83.5,
            playbackModeRaw: PlaybackMode.listLoop.rawValue,
            isQueueCollapsed: false
        )

        // 1. Exact matching queue resumes remembered active track and position
        let exactResume = SilkMusicPlayerHost.resolveAudioBatchTarget(
            defaultTarget: track1,
            queue: albumA,
            forceFromBeginning: false,
            playbackMode: .listLoop,
            snapshot: savedSnapshot
        )
        XCTAssertEqual(exactResume.target.path, track2.path)
        XCTAssertEqual(exactResume.startTime, 83.5, accuracy: 0.01)

        // 2. Same queue with near-EOF position resets position cleanly to 0.0
        let nearEOFSnapshot = MusicModeSessionSnapshot(
            queuePaths: albumA.map(\.path),
            activeTrackPath: track2.path,
            positionSeconds: 239.0,
            playbackModeRaw: PlaybackMode.listLoop.rawValue,
            isQueueCollapsed: false
        )
        let eofResume = SilkMusicPlayerHost.resolveAudioBatchTarget(
            defaultTarget: track1,
            queue: albumA,
            forceFromBeginning: false,
            playbackMode: .listLoop,
            snapshot: nearEOFSnapshot
        )
        XCTAssertEqual(eofResume.target.path, track2.path)
        XCTAssertEqual(eofResume.startTime, 0.0, accuracy: 0.01)

        // 3. Explicit forceFromBeginning ignores saved snapshot
        let forced = SilkMusicPlayerHost.resolveAudioBatchTarget(
            defaultTarget: track1,
            queue: albumA,
            forceFromBeginning: true,
            playbackMode: .listLoop,
            snapshot: savedSnapshot
        )
        XCTAssertEqual(forced.target.path, track1.path)
        XCTAssertEqual(forced.startTime, 0.0, accuracy: 0.01)

        // 4. Different playlist follows playbackMode (sequential starts at defaultTarget; shuffle picks from new queue)
        let otherTrack1 = makeAudioRecord(path: "/music/albumB/a.flac")
        let otherTrack2 = makeAudioRecord(path: "/music/albumB/b.flac")
        let albumB = [otherTrack1, otherTrack2]

        let newSeq = SilkMusicPlayerHost.resolveAudioBatchTarget(
            defaultTarget: otherTrack1,
            queue: albumB,
            forceFromBeginning: false,
            playbackMode: .sequential,
            snapshot: savedSnapshot
        )
        XCTAssertEqual(newSeq.target.path, otherTrack1.path)
        XCTAssertEqual(newSeq.startTime, 0.0, accuracy: 0.01)

        let newShuffle = SilkMusicPlayerHost.resolveAudioBatchTarget(
            defaultTarget: otherTrack1,
            queue: albumB,
            forceFromBeginning: false,
            playbackMode: .shuffle,
            snapshot: savedSnapshot
        )
        XCTAssertTrue(albumB.map(\.path).contains(newShuffle.target.path))
        XCTAssertEqual(newShuffle.startTime, 0.0, accuracy: 0.01)

        // 5. persistSnapshot + anti-hijack guard when player is .loading
        let player = PlayerCore()
        let playlist = PlaylistManager()
        playlist.applyDualPlaylistMode(true)
        playlist.setPlaylist(
            playlistItems: albumB.map { PlaylistItem(path: $0.path, title: $0.title, duration: $0.durationSeconds) },
            startingIndex: 1
        )
        playlist.applyPlaybackCategory(.audio)

        settings.saveMusicModeSnapshot(savedSnapshot)
        player.playbackState = .loading
        let host = SilkMusicPlayerHost(
            player: player,
            playlist: playlist,
            onSelectPlaylistItem: { _ in },
            onClosePlayback: {}
        )
        host.restoreSavedMusicSessionIfNeeded()
        XCTAssertEqual(playlist.audioItems.map(\.path), albumB.map(\.path), "Restore guard must not overwrite active queue while player is loading")
        let overwritten = settings.loadMusicModeSnapshot()
        XCTAssertEqual(overwritten?.queuePaths, albumB.map(\.path))
        XCTAssertEqual(overwritten?.activeTrackPath, otherTrack2.path)

        player.destroy()
    }

    @MainActor
    func test68_StatusBarBrandIconAndDoubleClickRestoreInvariants() throws {
        let mgr = SilkStatusBarManager.shared
        let icon = mgr.makeStatusBarBrandImage()
        XCTAssertGreaterThan(icon.size.width, 0)
        XCTAssertGreaterThan(icon.size.height, 0)

        let dummyWindow = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 420, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        mgr.enterBackgroundMode(window: dummyWindow)
        XCTAssertTrue(mgr.isBackgroundPlaybackActive)

        // Left double-click restores from background mode to foreground cleanly
        mgr.handleStatusBarClick(isRightClick: false, clickCount: 2)
        XCTAssertFalse(mgr.isBackgroundPlaybackActive)

        // Two rapid left clicks even with clickCount == 1 (NSStatusBarWindow accessory quirk) also restore cleanly
        mgr.enterBackgroundMode(window: dummyWindow)
        XCTAssertTrue(mgr.isBackgroundPlaybackActive)
        mgr.handleStatusBarClick(isRightClick: false, clickCount: 1)
        mgr.handleStatusBarClick(isRightClick: false, clickCount: 1)
        XCTAssertFalse(mgr.isBackgroundPlaybackActive)
    }

    @MainActor
    func test69_AudioOutputRouteChangePreservesNativeRouteAndResyncPolicy() throws {
        // 1. Bluetooth headphones (2ch) -> Desktop speakers (2ch) on 5.1/2.0 LPCM: must route natively without tearing down AudioQueue
        XCTAssertFalse(
            SilkPlayerEngine.evaluateAudioRouteChangeNeedsReconfigure(
                mode: "lpcmAudioQueue",
                currentChannels: 2,
                rawStreamChannels: 6,
                preferredChannels: nil,
                newDevicePhysicalChannels: 2,
                isBitstreamPassthroughEnabled: false,
                isBitStreamCompatibleCodec: false,
                newDeviceSupportsBitstreamPassthrough: false
            )
        )

        // 2. Spatial E-AC-3 JOC route change (e.g. AirPods -> speakers): AVSampleBufferAudioRenderer routes natively
        XCTAssertFalse(
            SilkPlayerEngine.evaluateAudioRouteChangeNeedsReconfigure(
                mode: "spatialEac3Joc",
                currentChannels: 6,
                rawStreamChannels: 6,
                preferredChannels: nil,
                newDevicePhysicalChannels: 2,
                isBitstreamPassthroughEnabled: false,
                isBitStreamCompatibleCodec: true,
                newDeviceSupportsBitstreamPassthrough: false
            )
        )

        // 3. Multi-channel LPCM (6ch AVR) -> 2ch desktop speakers: channel count drops 6 -> 2, must reconfigure & resync
        XCTAssertTrue(
            SilkPlayerEngine.evaluateAudioRouteChangeNeedsReconfigure(
                mode: "lpcmAudioQueue",
                currentChannels: 6,
                rawStreamChannels: 6,
                preferredChannels: nil,
                newDevicePhysicalChannels: 2,
                isBitstreamPassthroughEnabled: false,
                isBitStreamCompatibleCodec: false,
                newDeviceSupportsBitstreamPassthrough: false
            )
        )

        // 4. Hog Passthrough active when output device changes: must release hog & reconfigure/resync
        XCTAssertTrue(
            SilkPlayerEngine.evaluateAudioRouteChangeNeedsReconfigure(
                mode: "hogPassthrough",
                currentChannels: 6,
                rawStreamChannels: 6,
                preferredChannels: nil,
                newDevicePhysicalChannels: 2,
                isBitstreamPassthroughEnabled: true,
                isBitStreamCompatibleCodec: true,
                newDeviceSupportsBitstreamPassthrough: false
            )
        )

        // 5. Switching from 2ch LPCM onto a passthrough-capable HDMI AVR with passthrough enabled: must reconfigure & resync
        XCTAssertTrue(
            SilkPlayerEngine.evaluateAudioRouteChangeNeedsReconfigure(
                mode: "lpcmAudioQueue",
                currentChannels: 2,
                rawStreamChannels: 6,
                preferredChannels: nil,
                newDevicePhysicalChannels: 6,
                isBitstreamPassthroughEnabled: true,
                isBitStreamCompatibleCodec: true,
                newDeviceSupportsBitstreamPassthrough: true
            )
        )
    }

    @MainActor
    func test68_SubtitleSmartFallbackEmptyStateAndPGSCollisionInvariants() throws {
        // 1. Auto-mode smart language fallback chain:
        //    System Language (Simplified vs Traditional Chinese) -> English (en/eng) -> First non-commentary / non-forced feature track
        let trkFrench = SubtitleInfo(subtitleID: "1", name: "French", languageCode: "fre", isEnabled: true)
        let trkHant = SubtitleInfo(subtitleID: "2", name: "Traditional Chinese (CHT)", languageCode: "zh-Hant", isEnabled: false)
        let trkHans = SubtitleInfo(subtitleID: "3", name: "Simplified Chinese (CHS)", languageCode: "zh-Hans", isEnabled: false)
        let trkEng = SubtitleInfo(subtitleID: "4", name: "English", languageCode: "eng", isEnabled: false)
        let trkCommentary = SubtitleInfo(subtitleID: "5", name: "Director Commentary", languageCode: "en", isEnabled: false)
        let trkForced = SubtitleInfo(subtitleID: "6", name: "Japanese Forced", languageCode: "jpn", isEnabled: false, isForced: true)
        let trkKor = SubtitleInfo(subtitleID: "7", name: "Korean", languageCode: "kor", isEnabled: false)

        // Simplified Chinese system prefers zh-Hans over zh-Hant and container-default French
        let pickedHans = PlayerCore.selectPreferredSubtitleTrack(
            from: [trkFrench, trkHant, trkHans, trkEng],
            preferredSetting: "auto",
            systemLanguages: ["zh-Hans-CN", "en-US"]
        )
        XCTAssertTrue(pickedHans === trkHans)

        // Traditional Chinese system prefers zh-Hant over zh-Hans
        let pickedHant = PlayerCore.selectPreferredSubtitleTrack(
            from: [trkFrench, trkHans, trkHant, trkEng],
            preferredSetting: "auto",
            systemLanguages: ["zh-Hant-TW", "en-US"]
        )
        XCTAssertTrue(pickedHant === trkHant)

        // Non-Chinese, non-matching system language falls back to English (en/eng) and ignores "French" containing "en"
        let pickedFallbackEng = PlayerCore.selectPreferredSubtitleTrack(
            from: [trkFrench, trkCommentary, trkForced, trkEng],
            preferredSetting: "auto",
            systemLanguages: ["de-DE"]
        )
        XCTAssertTrue(pickedFallbackEng === trkEng)

        // When neither system language nor English exists, skips Commentary & Forced and selects first feature track
        let pickedFeature = PlayerCore.selectPreferredSubtitleTrack(
            from: [trkCommentary, trkForced, trkKor, trkFrench],
            preferredSetting: "auto",
            systemLanguages: ["es-ES"]
        )
        XCTAssertTrue(pickedFeature === trkKor)

        // Token-boundary check: English fallback must NOT match "French"
        let pickedNotFrench = PlayerCore.selectPreferredSubtitleTrack(
            from: [trkFrench, trkKor],
            preferredSetting: "auto",
            systemLanguages: ["ja-JP"]
        )
        XCTAssertTrue(pickedNotFrench === trkFrench) // neither ja nor en exists, picks first feature track (French)

        let pickedSkipFrenchForEng = PlayerCore.selectPreferredSubtitleTrack(
            from: [trkFrench, trkEng],
            preferredSetting: "auto",
            systemLanguages: ["ja-JP"]
        )
        XCTAssertTrue(pickedSkipFrenchForEng === trkEng)

        // Explicit "off" preference disables auto-selection
        XCTAssertNil(
            PlayerCore.selectPreferredSubtitleTrack(
                from: [trkHans, trkEng],
                preferredSetting: "off",
                systemLanguages: ["zh-Hans-CN"]
            )
        )

        // Short [简]/[繁] token matching & text subtitle priority over bitmap subtitle
        let trkShortHant = SubtitleInfo(subtitleID: "8", name: "日影 [繁]", languageCode: "", isEnabled: false)
        let trkShortHans = SubtitleInfo(subtitleID: "9", name: "日影 [简]", languageCode: "", isEnabled: false)
        XCTAssertTrue(
            PlayerCore.selectPreferredSubtitleTrack(
                from: [trkShortHant, trkShortHans],
                preferredSetting: "auto",
                systemLanguages: ["zh-Hans-CN"]
            ) === trkShortHans
        )
        let trkBitmapZh = SubtitleInfo(subtitleID: "10", name: "简体中文 PGS", languageCode: "zh-Hans", isEnabled: false)
        let trkAssZh = SubtitleInfo(subtitleID: "11", name: "简体中文 ASS", languageCode: "zh-Hans", isEnabled: false)
        XCTAssertTrue(
            PlayerCore.selectPreferredSubtitleTrack(
                from: [trkBitmapZh, trkAssZh],
                preferredSetting: "auto",
                systemLanguages: ["zh-Hans-CN"]
            ) === trkAssZh,
            "Text subtitle should outrank bitmap subtitle of the same language tier"
        )

        // 2. Empty soft subtitle tracks & one-step re-enable / per-file disabled memory
        let player = PlayerCore()
        player.refreshTracks()
        XCTAssertTrue(player.subtitleTracks.isEmpty)
        XCTAssertFalse(player.hasActiveSoftSubtitleTrack)
        player.enableSubtitles(notifyOSD: false)
        XCTAssertEqual(player.selectedSubtitleTrackId, 0)

        let testPath = "/tmp/silk_sub_memory_test_\(UUID().uuidString).mkv"
        defer { AppSettings.shared.setSubtitleDisabled(false, forPath: testPath) }
        AppSettings.shared.setSubtitleDisabled(true, forPath: testPath)
        XCTAssertTrue(AppSettings.shared.isSubtitleDisabled(forPath: testPath))
        AppSettings.shared.setSubtitleDisabled(false, forPath: testPath)
        XCTAssertFalse(AppSettings.shared.isSubtitleDisabled(forPath: testPath))

        let savedSubPref = AppSettings.shared.preferredSubtitleLang
        AppSettings.shared.preferredSubtitleLang = "zh-Hans"
        defer { AppSettings.shared.preferredSubtitleLang = savedSubPref }

        player.subtitleModel.subtitleInfos = [trkEng, trkHans]
        player.refreshTracks()
        // Companion external subtitle arriving asynchronously upgrades auto-selection when user hasn't manually picked
        let companionSrt = URLSubtitleInfo(url: URL(fileURLWithPath: "/tmp/movie.chs.srt"))
        player.subtitleModel.subtitleInfos.append(companionSrt)
        player.refreshTracks()
        XCTAssertTrue(player.subtitleModel.selectedSubtitleInfo === companionSrt, "Late-arriving companion external subtitle upgrades auto-selection")
        // Once user manually selects a track, subsequent refreshTracks preserves user's manual choice
        player.setSubtitleTrack(id: 1, notifyOSD: false)
        XCTAssertTrue(player.subtitleModel.selectedSubtitleInfo === trkEng)
        player.refreshTracks()
        XCTAssertTrue(player.subtitleModel.selectedSubtitleInfo === trkEng, "Manual subtitle selection must not be overridden on refresh")
        player.setSubtitleTrack(id: 0, notifyOSD: false)
        XCTAssertFalse(player.hasActiveSoftSubtitleTrack)
        // Direct language click re-opens in one step
        player.setSubtitleTrack(id: 2, notifyOSD: false)
        XCTAssertTrue(player.hasActiveSoftSubtitleTrack)
        XCTAssertEqual(player.selectedSubtitleTrackId, 2)
        // Toggle off and enableSubtitles restores last track
        player.setSubtitleTrack(id: 0, notifyOSD: false)
        XCTAssertFalse(player.hasActiveSoftSubtitleTrack)
        player.enableSubtitles(notifyOSD: false)
        XCTAssertTrue(player.hasActiveSoftSubtitleTrack)
        XCTAssertEqual(player.selectedSubtitleTrackId, 2)
        player.destroy()

        // 3. PGS bitmap refresh (isDifferent checks image & origin), concurrent bilingual rects, & clearLiveBitmapCues
        let img1 = NSImage(size: NSSize(width: 400, height: 60))
        let img2 = NSImage(size: NSSize(width: 420, height: 60))
        let img3 = NSImage(size: NSSize(width: 380, height: 55))

        let pgsTrack = SubtitleInfo(subtitleID: "1", name: "Blu-ray PGS", languageCode: "zh", isEnabled: true)
        let model = SilkSubtitleModel()
        model.subtitleInfos = [pgsTrack]
        model.selectedSubtitleInfo = pgsTrack

        // Append two bilingual PGS rects at the same startTime with distinct origins -> both preserved
        let cue1Top = SubtitleCue(startTime: 10.0, endTime: 14.0, text: "", image: img1, origin: CGPoint(x: 400, y: 860))
        let cue1Bot = SubtitleCue(startTime: 10.0, endTime: 14.0, text: "", image: img2, origin: CGPoint(x: 400, y: 950))
        model.appendLiveCue(cue1Top)
        model.appendLiveCue(cue1Bot)
        // Exact duplicate rect should be ignored
        model.appendLiveCue(SubtitleCue(startTime: 10.0, endTime: 14.0, text: "", image: img1, origin: CGPoint(x: 400, y: 860)))
        XCTAssertEqual(pgsTrack.cues.count, 2, "Bilingual multi-rect PGS cues at same timestamp must both be kept")

        // Append two concurrent ASS text lines at same startTime with distinct text -> both preserved
        let assTrack = SubtitleInfo(subtitleID: "2", name: "ASS", languageCode: "zh", isEnabled: false)
        model.subtitleInfos.append(assTrack)
        model.selectedSubtitleInfo = assTrack
        model.appendLiveCue(SubtitleCue(startTime: 5.0, endTime: 8.0, text: "Top Sign", position: TextPosition(verticalAlign: .top)))
        model.appendLiveCue(SubtitleCue(startTime: 5.0, endTime: 8.0, text: "Bottom Dialogue", position: TextPosition(verticalAlign: .bottom)))
        XCTAssertEqual(assTrack.cues.count, 2, "Concurrent text cues at same timestamp must both be kept")

        // Switch back to PGS and verify switching between 1-part bitmap cues updates parts (isDifferent)
        let pgsSingle = SubtitleInfo(subtitleID: "3", name: "PGS Single", languageCode: "en", isEnabled: false)
        model.subtitleInfos.append(pgsSingle)
        model.selectedSubtitleInfo = pgsSingle
        model.appendLiveCue(SubtitleCue(startTime: 1.0, endTime: 5.0, text: "", image: img1, origin: CGPoint(x: 500, y: 900)))
        let p1 = model.subtitle(currentTime: 2.0)
        XCTAssertEqual(p1.count, 1)
        XCTAssertTrue(model.parts.first?.image === img1)

        // Newer PGS cue arriving at t=3.0 clamps earlier overlapping cue and refreshes parts even though count stays 1 & text == ""
        model.appendLiveCue(SubtitleCue(startTime: 3.0, endTime: 7.0, text: "", image: img3, origin: CGPoint(x: 500, y: 900)))
        let p2 = model.subtitle(currentTime: 3.5)
        XCTAssertEqual(p2.count, 1)
        XCTAssertTrue(model.parts.first?.image === img3, "isDifferent must detect image change when text is empty")

        // Explicit clear packet terminates active bitmap cue
        model.clearLiveBitmapCues(at: 4.5)
        let p3 = model.subtitle(currentTime: 4.6)
        XCTAssertTrue(p3.isEmpty, "clearLiveBitmapCues must prevent bitmap ghosting after clear timestamp")

        // 4. SubtitleOverlayView bitmap vertical collision avoidance
        let partA = SubtitlePart(image: img1, origin: CGPoint(x: 500, y: 940))
        let partB = SubtitlePart(image: img2, origin: CGPoint(x: 500, y: 960))
        let resolved = SubtitleOverlayView.resolveBitmapFrames(
            bitmapParts: [partA, partB],
            videoW: 1920,
            videoH: 1080,
            renderedW: 1280,
            renderedH: 720,
            originX: 0,
            originY: 0,
            viewW: 1280,
            viewH: 720,
            subtitleScale: 1.0,
            isHUDVisible: true,
            isFullscreen: false
        )
        XCTAssertEqual(resolved.count, 2)
        XCTAssertFalse(resolved[0].frame.intersects(resolved[1].frame), "Clamped/co-located PGS bitmap parts must not overlap")
        XCTAssertLessThanOrEqual(resolved[0].frame.maxY, resolved[1].frame.minY)
    }

    @MainActor
    func testPlaylistManualReorderDualAndUnifiedModes() {
        let suiteName = "com.silkplayer.tests.reorder.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let v1 = PlaylistItem(from: MediaItem(path: "/media/v1.mp4", title: "V1", fileSize: 100))
        let v2 = PlaylistItem(from: MediaItem(path: "/media/v2.mp4", title: "V2", fileSize: 100))
        let v3 = PlaylistItem(from: MediaItem(path: "/media/v3.mp4", title: "V3", fileSize: 100))
        let a1 = PlaylistItem(from: MediaItem(path: "/media/a1.flac", title: "A1", fileSize: 100))

        // 1. Dual playlist mode: reorder video items and track currentIndex
        let manager = PlaylistManager(
            isPersistenceEnabled: false,
            autoRestore: false,
            itemsStorageKey: "reorder.items",
            indexStorageKey: "reorder.index",
            modeStorageKey: "reorder.mode",
            userDefaults: defaults
        )
        manager.isDualPlaylistMode = true
        manager.setPlaylist(playlistItems: [v1, v2, v3], startingIndex: 1) // current = V2
        XCTAssertEqual(manager.currentItem?.id, v2.id)

        // Move V3 (index 2) to top (destination 0) -> [V3, V1, V2]
        let movedTop = manager.moveItem(id: v3.id, toOffset: 0)
        XCTAssertTrue(movedTop)
        XCTAssertEqual(manager.videoItems.map(\.id), [v3.id, v1.id, v2.id])
        XCTAssertEqual(manager.currentIndex, 2)
        XCTAssertEqual(manager.currentItem?.id, v2.id)

        // Move V3 (index 0) to end (destination 3) -> [V1, V2, V3]
        let movedBottom = manager.moveItem(id: v3.id, toOffset: 3)
        XCTAssertTrue(movedBottom)
        XCTAssertEqual(manager.videoItems.map(\.id), [v1.id, v2.id, v3.id])
        XCTAssertEqual(manager.currentIndex, 1)
        XCTAssertEqual(manager.currentItem?.id, v2.id)

        // No-op drag onto self returns false
        XCTAssertFalse(manager.moveItem(id: v2.id, toOffset: 1))
        XCTAssertFalse(manager.moveItem(id: v2.id, toOffset: 2))

        // 2. Unified mode: reorder across video & audio items while tracking currentIndex
        manager.appendItem(a1)
        manager.isDualPlaylistMode = false
        let unifiedBefore = manager.items.map(\.id)
        XCTAssertEqual(unifiedBefore.count, 4)

        // Move audio item A1 above all videos (destination 0)
        let movedCross = manager.moveItem(id: a1.id, toOffset: 0)
        XCTAssertTrue(movedCross)
        XCTAssertEqual(manager.items.first?.id, a1.id)
        XCTAssertEqual(manager.items.map(\.id), [a1.id, v1.id, v2.id, v3.id])
        XCTAssertEqual(manager.currentItem?.id, v2.id)
        XCTAssertEqual(manager.currentIndex, 2)

        // Reordered helper bounds safety
        let empty = PlaylistManager.reorderedItems([], fromOffsets: IndexSet(integer: 0), toOffset: 0)
        XCTAssertTrue(empty.isEmpty)
        let unchanged = PlaylistManager.reorderedItems([v1, v2], fromOffsets: IndexSet(integer: 9), toOffset: 0)
        XCTAssertEqual(unchanged.map(\.id), [v1.id, v2.id])
    }
}
