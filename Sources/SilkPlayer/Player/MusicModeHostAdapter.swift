import SwiftUI
import AppKit
import Combine
import SilkCoreKit

/// Open-source host bridge forwarding playback, playlist, window, and shared HUD chrome into `SilkMusicModeView`.
@MainActor
public final class SilkMusicPlayerHost: SilkMusicModeHost {
    public let player: PlayerCore
    public let playlist: PlaylistManager
    public var onSelectPlaylistItem: (PlaylistItem) -> Void
    public var onClosePlayback: () -> Void

    private var settings = AppSettings.shared
    private var cancellables: Set<AnyCancellable> = []
    private var hasAttemptedSessionRestore = false

    public init(
        player: PlayerCore,
        playlist: PlaylistManager,
        onSelectPlaylistItem: @escaping (PlaylistItem) -> Void,
        onClosePlayback: @escaping () -> Void
    ) {
        self.player = player
        self.playlist = playlist
        self.onSelectPlaylistItem = onSelectPlaylistItem
        self.onClosePlayback = onClosePlayback

        player.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    public static func persistSnapshot(
        player: PlayerCore,
        playlist: PlaylistManager,
        settings: AppSettings = .shared,
        activePathOverride: String? = nil,
        positionOverride: Double? = nil
    ) {
        let paths = playlist.audioItems.map(\.path)
        guard !paths.isEmpty else { return }
        let activePath: String? = {
            if let override = activePathOverride, paths.contains(override) {
                return override
            }
            if player.isAudioOnly, let current = player.currentFilePath, paths.contains(current) {
                return current
            }
            if playlist.playbackCategory == .audio, let itemPath = playlist.currentItem?.path, paths.contains(itemPath) {
                return itemPath
            }
            if playlist.audioCurrentIndex >= 0 && playlist.audioCurrentIndex < paths.count {
                return paths[playlist.audioCurrentIndex]
            }
            return paths.first
        }()
        let pos: Double = {
            if let positionOverride {
                return max(0.0, positionOverride)
            }
            if let ap = activePath, ap == player.currentFilePath, player.currentTime > 0 {
                return player.currentTime
            } else if let ap = activePath {
                return settings.getSavedPosition(for: ap)
            }
            return 0.0
        }()
        let snapshot = MusicModeSessionSnapshot(
            queuePaths: paths,
            activeTrackPath: activePath,
            positionSeconds: pos,
            playbackModeRaw: playlist.playbackMode.rawValue,
            isQueueCollapsed: settings.isMusicQueueCollapsed
        )
        settings.saveMusicModeSnapshot(snapshot)
    }

    /// Resolves initial track & resume position for audio batches: resumes remembered track on matching queue, or follows playbackMode on a new queue.
    public static func resolveAudioBatchTarget(
        defaultTarget: SilkMediaLibraryRecord,
        queue: [SilkMediaLibraryRecord],
        forceFromBeginning: Bool,
        playbackMode: PlaybackMode,
        snapshot: MusicModeSessionSnapshot?
    ) -> (target: SilkMediaLibraryRecord, startTime: Double) {
        guard defaultTarget.kind == .audio, !forceFromBeginning, queue.count > 1 else {
            return (defaultTarget, 0.0)
        }

        if let snapshot, !snapshot.queuePaths.isEmpty {
            let queuePaths = queue.map(\.path)
            let isExactSameQueue = queuePaths.count == snapshot.queuePaths.count
                && Set(queuePaths) == Set(snapshot.queuePaths)
            let queueFilenames = queuePaths.map { URL(fileURLWithPath: $0).lastPathComponent }
            let snapshotFilenames = snapshot.queuePaths.map { URL(fileURLWithPath: $0).lastPathComponent }
            let isRemappedSameQueue = !isExactSameQueue
                && queueFilenames.count == snapshotFilenames.count
                && Set(queueFilenames) == Set(snapshotFilenames)

            if (isExactSameQueue || isRemappedSameQueue), let savedActivePath = snapshot.activeTrackPath {
                let matchedRecord: SilkMediaLibraryRecord? = {
                    if let exact = queue.first(where: { $0.path == savedActivePath }) {
                        return exact
                    }
                    if isRemappedSameQueue {
                        let savedFilename = URL(fileURLWithPath: savedActivePath).lastPathComponent
                        return queue.first(where: {
                            URL(fileURLWithPath: $0.path).lastPathComponent == savedFilename
                        })
                    }
                    return nil
                }()

                if let matchedRecord {
                    let nearEOF = matchedRecord.durationSeconds > 5.0
                        && snapshot.positionSeconds >= matchedRecord.durationSeconds - 2.0
                    let startTime = nearEOF ? 0.0 : max(0.0, snapshot.positionSeconds)
                    return (matchedRecord, startTime)
                }
            }
        }

        if playbackMode == .shuffle {
            let randomIndex = Int.random(in: 0..<queue.count)
            return (queue[randomIndex], 0.0)
        }
        return (defaultTarget, 0.0)
    }

    public func persistMusicSnapshot() {
        Self.persistSnapshot(player: player, playlist: playlist, settings: settings)
    }

    public func restoreSavedMusicSessionIfNeeded() {
        guard !hasAttemptedSessionRestore else { return }
        hasAttemptedSessionRestore = true
        guard !player.isLoaded && player.playbackState != .loading && player.currentFilePath == nil else {
            persistMusicSnapshot()
            return
        }
        guard let snapshot = settings.loadMusicModeSnapshot(),
              !snapshot.queuePaths.isEmpty else { return }

        let validPaths = snapshot.queuePaths.filter { FileManager.default.fileExists(atPath: $0) }
        guard !validPaths.isEmpty else {
            player.showOSD(.track(type: L10n.localized("silk.app.ui.music_queue", defaultValue: "Music Queue"), title: L10n.localized("silk.app.ui.previous_music_files_are_unavailable", defaultValue: "Previous music files are unavailable")))
            return
        }

        if validPaths.count < snapshot.queuePaths.count {
            player.showOSD(.track(type: L10n.localized("silk.app.ui.music_queue", defaultValue: "Music Queue"), title: L10n.localized("silk.app.ui.skipped_unavailable_tracks_from_previ_8b3e22", defaultValue: "Skipped unavailable tracks from previous session")))
        }

        if let mode = PlaybackMode(rawValue: snapshot.playbackModeRaw) {
            playlist.setPlaybackMode(mode)
        }
        settings.isMusicQueueCollapsed = snapshot.isQueueCollapsed

        let items = validPaths.map { path in
            let url = URL(fileURLWithPath: path)
            let title = url.deletingPathExtension().lastPathComponent
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
            return PlaylistItem(from: MediaItem(path: path, title: title, fileSize: size))
        }
        let targetIdx: Int
        if let active = snapshot.activeTrackPath,
           let idx = validPaths.firstIndex(of: active) {
            targetIdx = idx
        } else {
            targetIdx = 0
        }
        playlist.setPlaylist(playlistItems: items, startingIndex: targetIdx)

        let targetPath = validPaths[targetIdx]
        let resumePos = max(0.0, snapshot.positionSeconds)
        player.loadMediaWithCrossfade(path: targetPath, startTime: resumePos, autoPlay: false)
        objectWillChange.send()
    }

    public var isPlaying: Bool { player.isPlaying }
    public var isAudioOnly: Bool { player.isAudioOnly }
    public var isMuted: Bool { player.isMuted }
    public var volume: Double { player.volume }
    public var maxVolumeLimit: Double { 100.0 }
    public var duration: Double { player.duration }
    public var mediaTitle: String { player.mediaTitle }
    public var currentFilePath: String? { player.currentFilePath }
    public var artworkImage: NSImage? { player.artworkImage }
    public var audioRhythmLevels: [CGFloat] { player.audioRhythmLevels }
    public var canRewindToStart: Bool { player.canRewindToStart }
    public var isFullscreen: Bool { player.isFullscreen }
    public var hostWindow: NSWindow? { player.hostWindow }

    public var activeAudioCodec: String? {
        if let codec = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })?.codec,
           !codec.isEmpty {
            return codec.uppercased()
        }
        return nil
    }

    public var isMusicQueueCollapsed: Bool { settings.isMusicQueueCollapsed }
    public var keepWindowOnTop: Bool { settings.keepWindowOnTop }
    public var dualPlaylistMode: Bool { settings.dualPlaylistMode }
    public var activeMediaCategory: SilkMusicMediaCategory {
        Self.mapCategory(playlist.activeCategory)
    }

    public var audioCount: Int { playlist.audioCount }
    public var videoCount: Int { playlist.videoCount }
    public var audioCurrentIndex: Int { playlist.audioCurrentIndex }
    public var audioQueueItems: [SilkMusicQueueEntry] { playlist.audioItems.map(Self.makeEntry) }
    public var videoQueueItems: [SilkMusicQueueEntry] { playlist.videoItems.map(Self.makeEntry) }
    public var unifiedQueueItems: [SilkMusicQueueEntry] { playlist.unifiedItems.map(Self.makeEntry) }
    public var currentPlaylistEntry: SilkMusicQueueEntry? { playlist.currentItem.map(Self.makeEntry) }
    public var upcomingQueueEntry: SilkMusicQueueEntry? { playlist.upcomingItem.map(Self.makeEntry) }
    public var hasPreviousTrack: Bool { playlist.hasPrevious }
    public var hasNextTrack: Bool { playlist.hasNext }

    public var isSingleLoopMode: Bool { playlist.playbackMode == .singleLoop }
    public var isNonSequentialPlaybackMode: Bool { playlist.playbackMode != .sequential }
    public var playbackModeIconName: String { playlist.playbackMode.iconName }
    public var playbackModeTitle: String { playlist.playbackMode.title }

    public var sortOptions: [SilkMusicSortOptionItem] {
        PlaylistSortOrder.allCases.map {
            SilkMusicSortOptionItem(id: $0.rawValue, title: $0.title, iconName: "")
        }
    }

    public var currentSortOptionID: String { playlist.audioSortOrder.rawValue }
    public var isSortAscending: Bool { playlist.audioSortDirection == .ascending }

    public func isSettingsWindow(_ window: NSWindow) -> Bool {
        if let settingsWin = PlayerWindowManager.shared.settingsWindow {
            return window === settingsWin
        }
        return false
    }

    public func toggleAlwaysOnTop() {
        PlayerWindowManager.shared.toggleAlwaysOnTop()
        objectWillChange.send()
    }

    public func togglePlayPause() {
        player.togglePlayPause()
        persistMusicSnapshot()
    }

    public func seek(to time: Double) {
        player.seek(to: time)
        persistMusicSnapshot()
    }

    public func toggleMute() {
        player.toggleMute()
    }

    public func setVolume(_ volume: Double, maxLimit: Double, showOSD: Bool) {
        let cappedLimit = min(100.0, maxLimit)
        player.setVolume(min(volume, cappedLimit), maxLimit: cappedLimit, showOSD: showOSD)
    }

    public func cyclePlaybackModeAndShowOSD() {
        playlist.togglePlaybackMode()
        persistMusicSnapshot()
        objectWillChange.send()
    }

    public func toggleMusicQueueCollapsed() {
        player.toggleMusicQueueCollapsed()
        persistMusicSnapshot()
        objectWillChange.send()
    }

    public func setMusicQueueCollapsed(_ collapsed: Bool, animated: Bool) {
        player.setMusicQueueCollapsed(collapsed, animated: animated)
        persistMusicSnapshot()
        objectWillChange.send()
    }

    public func openSettings() {
        PlayerWindowManager.shared.openSettings()
    }

    public func dismissAuxiliaryDrawersForClose() {
        player.isPlaylistDrawerVisible = false
        player.isInspectorVisible = false
    }

    public func minimizeToStatusBar() {
        SilkStatusBarManager.shared.enterBackgroundMode(window: player.hostWindow)
    }

    public func beginWindowDrag(on window: NSWindow, with event: NSEvent) {
        MusicWindowDragCoordinator.shared.beginDrag(on: window, with: event)
    }

    public func cleanDisplayTitle(_ raw: String) -> String {
        MediaFilenameSanitizer.sanitize(raw).cleanTitle
    }

    public func switchPlaylistCategory(_ category: SilkMusicMediaCategory) {
        playlist.switchCategory(Self.unmapCategory(category))
        objectWillChange.send()
    }

    public func importMediaPaths(_ paths: [String], onAdded: @escaping @MainActor ([SilkMusicQueueEntry]) -> Void) {
        Task.detached(priority: .userInitiated) { [weak self] in
            let expanded = PlayerWindowManager.expandFilesAndDirectories(paths)
            guard !expanded.isEmpty else { return }

            var newItems: [PlaylistItem] = []
            newItems.reserveCapacity(expanded.count)
            for p in expanded {
                let title = URL(fileURLWithPath: p).deletingPathExtension().lastPathComponent
                let size = (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? Int64) ?? 0
                let item = MediaItem(path: p, title: title, fileSize: size)
                newItems.append(PlaylistItem(from: item))
            }

            let itemsToImport = newItems
            await MainActor.run {
                guard let self else { return }
                let wasEmpty = self.playlist.isEmpty
                let needsAutoPlay = wasEmpty || !self.player.isLoaded
                self.playlist.appendItems(itemsToImport)
                let entries = itemsToImport.map { Self.makeEntry($0) }
                self.objectWillChange.send()
                onAdded(entries)
                if needsAutoPlay, let target = itemsToImport.first {
                    let category = PlaylistManager.category(for: target.url)
                    self.selectQueueItem(id: target.id, in: Self.mapCategory(category))
                }
                self.persistMusicSnapshot()
            }
        }
    }

    public func clearPlaylist(category: SilkMusicMediaCategory?) {
        if let category {
            playlist.clearCategory(Self.unmapCategory(category))
        } else {
            playlist.clear()
        }
        if playlist.audioItems.isEmpty {
            settings.clearMusicModeSnapshot()
        } else {
            persistMusicSnapshot()
        }
        objectWillChange.send()
    }

    public func removePlaylistItem(id: UUID, in category: SilkMusicMediaCategory?) {
        if let category {
            playlist.removeItem(id: id, inCategory: Self.unmapCategory(category))
        } else {
            playlist.removeItem(id: id)
        }
        persistMusicSnapshot()
        objectWillChange.send()
    }

    public func movePlaylistItem(id: UUID, toOffset destination: Int, in category: SilkMusicMediaCategory?) {
        let mapped = category.map { Self.unmapCategory($0) }
        guard playlist.moveItem(id: id, toOffset: destination, inCategory: mapped) else { return }
        persistMusicSnapshot()
        objectWillChange.send()
    }

    public func selectQueueItem(id: UUID, in category: SilkMusicMediaCategory) {
        let mappedCategory = Self.unmapCategory(category)
        if settings.dualPlaylistMode && playlist.activeCategory != mappedCategory {
            playlist.switchCategory(mappedCategory)
        }
        let pool = mappedCategory == .video ? playlist.videoItems : playlist.audioItems
        if let item = pool.first(where: { $0.id == id })
            ?? playlist.unifiedItems.first(where: { $0.id == id }) {
            onSelectPlaylistItem(item)
        }
        persistMusicSnapshot()
        objectWillChange.send()
    }

    public func sortAudioQueue(optionID: String, forceDirectionAscending: Bool?) {
        let order = PlaylistSortOrder(rawValue: optionID) ?? .manual
        let direction: SortDirection? = forceDirectionAscending.map { $0 ? .ascending : .descending }
        let metadataService = AudioTrackMetadataService.shared
        playlist.sortAudioItems(
            by: order,
            direction: direction,
            metadataProvider: { metadataService.metadata(for: $0) }
        )
        objectWillChange.send()
    }

    public func toggleAudioSortDirection() {
        let metadataService = AudioTrackMetadataService.shared
        playlist.sortAudioItems(
            by: playlist.audioSortOrder,
            direction: playlist.audioSortDirection.toggled,
            metadataProvider: { metadataService.metadata(for: $0) }
        )
        objectWillChange.send()
    }

    public func makeProgressSectionView(windowWidth: CGFloat, isCollapsed: Bool) -> AnyView {
        let scrubberTier = HUDLayoutTier.determine(width: windowWidth, isFullscreen: false)
        return AnyView(
            PlayerProgressSection(
                player: player,
                clock: player.clock,
                playlist: playlist,
                tier: scrubberTier,
                showsHoverPreview: false,
                compactScrubberHeight: isCollapsed ? 18 : 20
            )
        )
    }

    public func makeSpeedMenuButtonView() -> AnyView {
        AnyView(HUDSpeedMenuButton(player: player))
    }

    public func makeVinylDiscView(diameter: CGFloat, isPlaying: Bool) -> AnyView {
        AnyView(
            FloatingVinylDiscView(
                diameter: diameter,
                isPlaying: isPlaying,
                rhythm: player.audioRhythm
            )
        )
    }

    private static func mapCategory(_ category: MediaCategory) -> SilkMusicMediaCategory {
        category == .video ? .video : .audio
    }

    private static func unmapCategory(_ category: SilkMusicMediaCategory) -> MediaCategory {
        category == .video ? .video : .audio
    }

    private static func makeEntry(_ item: PlaylistItem) -> SilkMusicQueueEntry {
        SilkMusicQueueEntry(
            id: item.id,
            path: item.path,
            title: item.title,
            duration: item.duration,
            isAudio: PlaylistManager.category(for: item.url) == .audio
        )
    }
}

/// Thin wrapper presenting the closed-source `SilkMusicModeView` with SilkPlayer's playback host.
@MainActor
public struct MusicModeView: View {
    @StateObject private var host: SilkMusicPlayerHost
    private let onPlayNext: () -> Void
    private let onPlayPrevious: () -> Void
    private let onClosePlayback: () -> Void

    public init(
        player: PlayerCore,
        playlist: PlaylistManager,
        onPlayNext: @escaping () -> Void,
        onPlayPrevious: @escaping () -> Void,
        onSelectPlaylistItem: @escaping (PlaylistItem) -> Void,
        onClosePlayback: @escaping () -> Void
    ) {
        _host = StateObject(
            wrappedValue: SilkMusicPlayerHost(
                player: player,
                playlist: playlist,
                onSelectPlaylistItem: onSelectPlaylistItem,
                onClosePlayback: onClosePlayback
            )
        )
        self.onPlayNext = onPlayNext
        self.onPlayPrevious = onPlayPrevious
        self.onClosePlayback = onClosePlayback
    }

    public var body: some View {
        SilkMusicModeView(
            host: host,
            onPlayNext: onPlayNext,
            onPlayPrevious: onPlayPrevious,
            onClosePlayback: onClosePlayback
        )
        .onAppear {
            host.restoreSavedMusicSessionIfNeeded()
        }
        .onDisappear {
            host.persistMusicSnapshot()
        }
    }

    public static func shouldSuppressAutoScroll(
        suppressedID: UUID?,
        deadline: Date,
        selectedID: UUID?,
        now: Date = Date()
    ) -> Bool {
        SilkMusicModeScrollPolicy.shouldSuppressAutoScroll(
            suppressedID: suppressedID,
            deadline: deadline,
            selectedID: selectedID,
            now: now
        )
    }
}
