import Observation
import Foundation
import Combine
import SilkCoreKit

public enum MediaCategory: String, CaseIterable, Codable, Sendable {
    case video = "video"
    case audio = "audio"

    public var title: String {
        switch self {
        case .video: return L10n.localized("silk.app.ui.videos", defaultValue: "Videos")
        case .audio: return L10n.localized("silk.app.ui.music", defaultValue: "Music")
        }
    }

    public var iconName: String {
        switch self {
        case .video: return "film"
        case .audio: return "music.note"
        }
    }
}

@MainActor
@Observable public final class PlaylistManager {
    public nonisolated static let defaultItemsStorageKey = "com.silkplayer.playlist.items"
    public nonisolated static let defaultIndexStorageKey = "com.silkplayer.playlist.currentIndex"
    public nonisolated static let defaultModeStorageKey = "com.silkplayer.playlist.playbackMode"
    public nonisolated static let defaultCategoryStorageKey = "com.silkplayer.playlist.activeCategory"
    public nonisolated static let defaultVideoItemsStorageKey = "com.silkplayer.playlist.video.items"
    public nonisolated static let defaultAudioItemsStorageKey = "com.silkplayer.playlist.audio.items"
    public nonisolated static let defaultVideoIndexStorageKey = "com.silkplayer.playlist.video.currentIndex"
    public nonisolated static let defaultAudioIndexStorageKey = "com.silkplayer.playlist.audio.currentIndex"
    public nonisolated static let defaultVideoShuffleQueueKey = "com.silkplayer.playlist.video.shuffleQueue"
    public nonisolated static let defaultAudioShuffleQueueKey = "com.silkplayer.playlist.audio.shuffleQueue"
    public nonisolated static let defaultVideoPlayHistoryKey = "com.silkplayer.playlist.video.playHistory"
    public nonisolated static let defaultAudioPlayHistoryKey = "com.silkplayer.playlist.audio.playHistory"
    public nonisolated static let defaultVideoRecentKeysStorageKey = "com.silkplayer.playlist.video.recentTrackKeys"
    public nonisolated static let defaultAudioRecentKeysStorageKey = "com.silkplayer.playlist.audio.recentTrackKeys"
    private nonisolated static let maxRecentTrackKeysCount = 500

    public static let shared = PlaylistManager(isPersistenceEnabled: true, autoRestore: true)

    // MARK: - Dual-Track Category State
    public var isDualPlaylistMode: Bool = true {
        didSet {
            handleDualPlaylistModeChange()
        }
    }
    public private(set) var activeCategory: MediaCategory = .video
    public private(set) var playbackCategory: MediaCategory = .video
    public private(set) var videoItems: [PlaylistItem] = []
    public private(set) var audioItems: [PlaylistItem] = []
    public private(set) var unifiedItems: [PlaylistItem] = []
    public private(set) var videoCurrentIndex: Int = -1
    public private(set) var audioCurrentIndex: Int = -1
    public private(set) var unifiedCurrentIndex: Int = -1

    public var videoCount: Int { videoItems.count }
    public var audioCount: Int { audioItems.count }

    public var playbackItems: [PlaylistItem] {
        playbackCategory == .video ? videoItems : audioItems
    }

    public var playbackIndex: Int {
        get {
            playbackCategory == .video ? videoCurrentIndex : audioCurrentIndex
        }
        set {
            if playbackCategory == .video {
                videoCurrentIndex = newValue
            } else {
                audioCurrentIndex = newValue
            }
            syncUnifiedCurrentIndex()
        }
    }

    public func applyPlaybackCategory(_ category: MediaCategory) {
        guard playbackCategory != category else { return }
        playbackCategory = category
        nextShuffleIndex = nil
        if playbackMode == .shuffle {
            ensureShuffleCandidate()
        }
    }

    public private(set) var items: [PlaylistItem] {
        get {
            if !isDualPlaylistMode {
                return unifiedItems
            }
            return activeCategory == .video ? videoItems : audioItems
        }
        set {
            if !isDualPlaylistMode {
                unifiedItems = newValue
                videoItems = newValue.filter { Self.category(for: $0.url) == .video }
                audioItems = newValue.filter { Self.category(for: $0.url) == .audio }
            } else {
                if activeCategory == .video {
                    videoItems = newValue
                } else {
                    audioItems = newValue
                }
                syncUnifiedItems()
            }
        }
    }

    public private(set) var currentIndex: Int {
        get {
            if !isDualPlaylistMode {
                return unifiedCurrentIndex
            }
            return activeCategory == .video ? videoCurrentIndex : audioCurrentIndex
        }
        set {
            if !isDualPlaylistMode {
                unifiedCurrentIndex = newValue
                if newValue >= 0 && newValue < unifiedItems.count {
                    let cur = unifiedItems[newValue]
                    if Self.category(for: cur.url) == .audio {
                        activeCategory = .audio
                        audioCurrentIndex = audioItems.firstIndex(where: { $0.id == cur.id })
                            ?? audioItems.firstIndex(where: { $0.path == cur.path }) ?? -1
                    } else {
                        activeCategory = .video
                        videoCurrentIndex = videoItems.firstIndex(where: { $0.id == cur.id })
                            ?? videoItems.firstIndex(where: { $0.path == cur.path }) ?? -1
                    }
                } else {
                    videoCurrentIndex = -1
                    audioCurrentIndex = -1
                }
            } else {
                if activeCategory == .video {
                    videoCurrentIndex = newValue
                } else {
                    audioCurrentIndex = newValue
                }
                syncUnifiedCurrentIndex()
            }
        }
    }

    public func applyDualPlaylistMode(_ enabled: Bool) {
        guard isDualPlaylistMode != enabled else { return }
        isDualPlaylistMode = enabled
        saveToStorage()
    }

    private func handleDualPlaylistModeChange() {
        if !isDualPlaylistMode {
            syncUnifiedItems()
            syncUnifiedCurrentIndex()
            if unifiedRecentTrackKeys.isEmpty {
                var seeded: [String] = []
                for path in audioRecentTrackKeys + videoRecentTrackKeys {
                    recordRecentTrack(path: path, in: &seeded)
                }
                if let currentPath = currentItem?.path {
                    recordRecentTrack(path: currentPath, in: &seeded)
                }
                unifiedRecentTrackKeys = seeded
            }
            if playbackMode == .shuffle {
                unifiedShuffleQueue.removeAll()
                ensureShuffleCandidate()
            }
        } else {
            if unifiedCurrentIndex >= 0 && unifiedCurrentIndex < unifiedItems.count {
                let cur = unifiedItems[unifiedCurrentIndex]
                activeCategory = Self.category(for: cur.url)
                if activeCategory == .video {
                    videoCurrentIndex = videoItems.firstIndex(where: { $0.id == cur.id })
                        ?? videoItems.firstIndex(where: { $0.path == cur.path }) ?? -1
                } else {
                    audioCurrentIndex = audioItems.firstIndex(where: { $0.id == cur.id })
                        ?? audioItems.firstIndex(where: { $0.path == cur.path }) ?? -1
                }
            }
            if playbackMode == .shuffle {
                ensureShuffleCandidate()
            }
        }
    }

    private func syncUnifiedItems() {
        unifiedItems = videoItems + audioItems
    }

    private func syncUnifiedCurrentIndex() {
        if activeCategory == .video {
            if videoCurrentIndex >= 0 && videoCurrentIndex < videoItems.count {
                unifiedCurrentIndex = videoCurrentIndex
            } else {
                unifiedCurrentIndex = -1
            }
        } else {
            if audioCurrentIndex >= 0 && audioCurrentIndex < audioItems.count {
                unifiedCurrentIndex = videoItems.count + audioCurrentIndex
            } else {
                unifiedCurrentIndex = -1
            }
        }
    }

    public private(set) var playbackMode: PlaybackMode = .sequential

    public var isPersistenceEnabled: Bool
    private let itemsStorageKey: String
    private let indexStorageKey: String
    private let modeStorageKey: String
    private let userDefaults: UserDefaults
    private var pendingSaveTask: Task<Void, Never>? = nil

    public init(
        isPersistenceEnabled: Bool = true,
        autoRestore: Bool = false,
        itemsStorageKey: String = defaultItemsStorageKey,
        indexStorageKey: String = defaultIndexStorageKey,
        modeStorageKey: String = defaultModeStorageKey,
        userDefaults: UserDefaults = .standard
    ) {
        self.isPersistenceEnabled = isPersistenceEnabled
        self.itemsStorageKey = itemsStorageKey
        self.indexStorageKey = indexStorageKey
        self.modeStorageKey = modeStorageKey
        self.userDefaults = userDefaults

        if isPersistenceEnabled && autoRestore {
            self.restoreFromStorage()
        }
    }

    public var currentItem: PlaylistItem? {
        let pool = playbackItems
        let idx = playbackIndex
        guard idx >= 0 && idx < pool.count else { return nil }
        return pool[idx]
    }

    public var count: Int {
        items.count
    }

    public var isEmpty: Bool {
        items.isEmpty
    }

    public var hasPrevious: Bool {
        let pool = playbackItems
        let idx = playbackIndex
        guard !pool.isEmpty, idx >= 0 else { return false }
        switch playbackMode {
        case .shuffle:
            return !playbackPlayHistory.isEmpty
        case .listLoop:
            return pool.count > 1
        case .sequential, .singleLoop:
            return idx > 0
        }
    }

    public var hasNext: Bool {
        let pool = playbackItems
        let idx = playbackIndex
        guard !pool.isEmpty, idx >= 0 else { return false }
        switch playbackMode {
        case .shuffle, .listLoop:
            return pool.count > 1
        case .sequential, .singleLoop:
            return idx < pool.count - 1
        }
    }

    public var previousItem: PlaylistItem? {
        guard hasPrevious else { return nil }
        let pool = playbackItems
        let idx = playbackIndex
        switch playbackMode {
        case .shuffle:
            guard let lastIndex = playbackPlayHistory.last, lastIndex >= 0, lastIndex < pool.count else {
                return nil
            }
            return pool[lastIndex]
        case .listLoop:
            let prevIdx = (idx - 1 + pool.count) % pool.count
            return pool[prevIdx]
        case .sequential, .singleLoop:
            return idx > 0 ? pool[idx - 1] : nil
        }
    }

    public var nextItem: PlaylistItem? {
        upcomingItem
    }

    // MARK: - Upcoming Track Determination & Shuffle Deck State
    public private(set) var videoNextShuffleIndex: Int? = nil
    public private(set) var audioNextShuffleIndex: Int? = nil

    public var nextShuffleIndex: Int? {
        get {
            playbackCategory == .video ? videoNextShuffleIndex : audioNextShuffleIndex
        }
        set {
            if playbackCategory == .video {
                videoNextShuffleIndex = newValue
            } else {
                audioNextShuffleIndex = newValue
            }
        }
    }

    private var videoShuffleQueue: [Int] = []
    private var audioShuffleQueue: [Int] = []
    private var unifiedShuffleQueue: [Int] = []
    private var videoPlayHistory: [Int] = []
    private var audioPlayHistory: [Int] = []
    private var unifiedPlayHistory: [Int] = []
    private var videoRecentTrackKeys: [String] = []
    private var audioRecentTrackKeys: [String] = []
    private var unifiedRecentTrackKeys: [String] = []

    private var playbackShuffleQueue: [Int] {
        get {
            playbackCategory == .video ? videoShuffleQueue : audioShuffleQueue
        }
        set {
            if playbackCategory == .video {
                videoShuffleQueue = newValue
            } else {
                audioShuffleQueue = newValue
            }
        }
    }

    private var playbackPlayHistory: [Int] {
        get {
            playbackCategory == .video ? videoPlayHistory : audioPlayHistory
        }
        set {
            if playbackCategory == .video {
                videoPlayHistory = newValue
            } else {
                audioPlayHistory = newValue
            }
        }
    }

    private var playbackRecentTrackKeys: [String] {
        get {
            playbackCategory == .video ? videoRecentTrackKeys : audioRecentTrackKeys
        }
        set {
            if playbackCategory == .video {
                videoRecentTrackKeys = newValue
            } else {
                audioRecentTrackKeys = newValue
            }
        }
    }

    private var currentShuffleQueue: [Int] {
        get {
            if !isDualPlaylistMode { return unifiedShuffleQueue }
            return activeCategory == .video ? videoShuffleQueue : audioShuffleQueue
        }
        set {
            if !isDualPlaylistMode {
                unifiedShuffleQueue = newValue
            } else if activeCategory == .video {
                videoShuffleQueue = newValue
            } else {
                audioShuffleQueue = newValue
            }
        }
    }

    private var currentPlayHistory: [Int] {
        get {
            if !isDualPlaylistMode { return unifiedPlayHistory }
            return activeCategory == .video ? videoPlayHistory : audioPlayHistory
        }
        set {
            if !isDualPlaylistMode {
                unifiedPlayHistory = newValue
            } else if activeCategory == .video {
                videoPlayHistory = newValue
            } else {
                audioPlayHistory = newValue
            }
        }
    }

    private var currentRecentTrackKeys: [String] {
        get {
            if !isDualPlaylistMode { return unifiedRecentTrackKeys }
            return activeCategory == .video ? videoRecentTrackKeys : audioRecentTrackKeys
        }
        set {
            if !isDualPlaylistMode {
                unifiedRecentTrackKeys = newValue
            } else if activeCategory == .video {
                videoRecentTrackKeys = newValue
            } else {
                audioRecentTrackKeys = newValue
            }
        }
    }

    public var upcomingItem: PlaylistItem? {
        let pool = playbackItems
        let idx = playbackIndex
        guard !pool.isEmpty, idx >= 0, idx < pool.count else { return nil }
        switch playbackMode {
        case .singleLoop:
            return currentItem
        case .listLoop:
            guard pool.count > 1 else { return currentItem }
            let nextIdx = (idx + 1) % pool.count
            return pool[nextIdx]
        case .sequential:
            if idx < pool.count - 1 {
                return pool[idx + 1]
            }
            return nil
        case .shuffle:
            if pool.count == 1 { return currentItem }
            if let candidate = nextShuffleIndex, candidate >= 0, candidate < pool.count {
                return pool[candidate]
            }
            if let first = playbackShuffleQueue.first, first >= 0, first < pool.count {
                return pool[first]
            }
            let fallbackIdx = (idx + 1) % pool.count
            return pool[fallbackIdx]
        }
    }

    private func recordRecentTrack(path: String, in recentKeys: inout [String]) {
        guard !path.isEmpty else { return }
        recentKeys.removeAll { $0 == path }
        recentKeys.append(path)
        if recentKeys.count > Self.maxRecentTrackKeysCount {
            recentKeys.removeFirst(recentKeys.count - Self.maxRecentTrackKeysCount)
        }
    }

    private func recordRecentTrack(path: String, inCategory category: MediaCategory) {
        if category == .video {
            recordRecentTrack(path: path, in: &videoRecentTrackKeys)
        } else {
            recordRecentTrack(path: path, in: &audioRecentTrackKeys)
        }
    }

    private func recordRecentTrack(at index: Int, inCategory category: MediaCategory) {
        let pool = category == .video ? videoItems : audioItems
        guard index >= 0 && index < pool.count else { return }
        recordRecentTrack(path: pool[index].path, inCategory: category)
    }

    private func recordRecentTrack(path: String) {
        if !isDualPlaylistMode {
            recordRecentTrack(path: path, in: &unifiedRecentTrackKeys)
        } else {
            recordRecentTrack(path: path, inCategory: playbackCategory)
        }
    }

    private func recordRecentTrack(at index: Int) {
        let pool = playbackItems
        guard index >= 0 && index < pool.count else { return }
        recordRecentTrack(path: pool[index].path, inCategory: playbackCategory)
    }

    /// Generates a weighted random permutation (Efraimidis-Spirakis) that suppresses
    /// recently played and manually selected tracks during their cooldown window while
    /// preserving full-cycle coverage across all candidates.
    private func weightedShuffledIndices(
        from candidateIndices: [Int],
        in pool: [PlaylistItem]? = nil,
        recentKeys: [String]? = nil,
        currentIdx: Int? = nil
    ) -> [Int] {
        let targetPool = pool ?? playbackItems
        let targetRecentKeys = recentKeys ?? playbackRecentTrackKeys
        let targetCurrentIdx = currentIdx ?? playbackIndex
        let filtered = candidateIndices.filter { $0 >= 0 && $0 < targetPool.count && $0 != targetCurrentIdx }
        guard filtered.count > 1 else { return filtered }

        let totalCount = targetPool.count
        let currentPath = (targetCurrentIdx >= 0 && targetCurrentIdx < targetPool.count) ? targetPool[targetCurrentIdx].path : nil

        var orderedHistoryPaths = targetRecentKeys
        if let currentPath, orderedHistoryPaths.last == currentPath {
            orderedHistoryPaths.removeLast()
        }
        var ageByPath: [String: Int] = [:]
        for (offsetFromTail, path) in orderedHistoryPaths.reversed().enumerated() {
            if ageByPath[path] == nil {
                ageByPath[path] = offsetFromTail + 1
            }
        }

        let cooldownWindow: Int = {
            guard totalCount > 2 else { return 0 }
            return min(totalCount - 2, max(1, min(totalCount / 2, 100)))
        }()

        var scored: [(index: Int, key: Double)] = []
        scored.reserveCapacity(filtered.count)

        for idx in filtered {
            let path = targetPool[idx].path
            let weight: Double
            if let currentPath, path == currentPath {
                weight = 0.0002
            } else if cooldownWindow > 0, let age = ageByPath[path], age <= cooldownWindow {
                let progress = Double(age) / Double(cooldownWindow + 1)
                let quartic = progress * progress * progress * progress
                weight = max(0.0005, quartic)
            } else {
                weight = 1.0
            }

            let u = Double.random(in: 1e-12...(1.0 - 1e-12))
            scored.append((index: idx, key: -log(u) / weight))
        }

        scored.sort { $0.key < $1.key }
        var result = scored.map(\.index)

        // Prevent immediate ping-pong repeats among the most recent tracks whenever alternatives exist.
        let hardGuardSteps = min(4, max(0, result.count - 1))
        if hardGuardSteps > 0, result.count > 1 {
            let headPath = targetPool[result[0]].path
            let headIsTooRecent = (currentPath != nil && headPath == currentPath)
                || (ageByPath[headPath].map { $0 <= hardGuardSteps } ?? false)
            if headIsTooRecent {
                if let betterPos = result.indices.dropFirst().first(where: { pos in
                    let p = targetPool[result[pos]].path
                    if let currentPath, p == currentPath { return false }
                    return ageByPath[p].map { $0 > hardGuardSteps } ?? true
                }) {
                    let chosen = result.remove(at: betterPos)
                    result.insert(chosen, at: 0)
                }
            }
        }

        return result
    }

    public func ensureShuffleCandidate() {
        let pool = playbackItems
        let idx = playbackIndex
        guard playbackMode == .shuffle, pool.count > 1 else {
            nextShuffleIndex = nil
            playbackShuffleQueue.removeAll()
            return
        }

        // Clean out invalid indices
        var q = playbackShuffleQueue
        q.removeAll { $0 < 0 || $0 >= pool.count }

        // If queue is exhausted, generate a fresh cooldown-weighted cycle
        if q.isEmpty {
            let candidatePool = Array(0..<pool.count).filter { $0 != idx }
            q = weightedShuffledIndices(from: candidatePool, in: pool, recentKeys: playbackRecentTrackKeys, currentIdx: idx)
        }

        // Boundary protection: If head of queue matches current track, swap or move to end
        if let first = q.first, first == idx, q.count > 1 {
            let dup = q.removeFirst()
            q.append(dup)
        }

        playbackShuffleQueue = q
        nextShuffleIndex = q.first
    }

    public var displayIndexText: String {
        let pool = playbackItems
        let idx = playbackIndex
        guard !pool.isEmpty && idx >= 0 else { return "" }
        return "\(idx + 1) / \(pool.count)"
    }

    // MARK: - Dual-Track Routing & Category Switching
    public func category(for url: URL) -> MediaCategory {
        let type = MediaFileClassifier.classify(url: url)
        if type == .audio { return .audio }
        if type == .video { return .video }
        return activeCategory
    }

    public static func category(for url: URL) -> MediaCategory {
        let type = MediaFileClassifier.classify(url: url)
        return type == .audio ? .audio : .video
    }

    public func switchCategory(_ category: MediaCategory) {
        guard activeCategory != category else { return }
        activeCategory = category
        saveToStorage()
    }

    // MARK: - Playlist Configuration
    public func setPlaylist(items: [MediaItem], startingAt item: MediaItem) {
        let startingCategory = category(for: item.url)
        self.activeCategory = startingCategory
        self.playbackCategory = startingCategory

        var vList: [PlaylistItem] = []
        var aList: [PlaylistItem] = []
        for m in items {
            let p = PlaylistItem(from: m)
            if category(for: m.url) == .audio {
                aList.append(p)
            } else {
                vList.append(p)
            }
        }

        self.videoItems = vList
        self.audioItems = aList
        self.videoPlayHistory.removeAll()
        self.videoShuffleQueue.removeAll()
        self.videoRecentTrackKeys.removeAll()
        self.audioPlayHistory.removeAll()
        self.audioShuffleQueue.removeAll()
        self.audioRecentTrackKeys.removeAll()
        self.unifiedPlayHistory.removeAll()
        self.unifiedShuffleQueue.removeAll()
        self.unifiedRecentTrackKeys.removeAll()
        self.videoNextShuffleIndex = nil
        self.audioNextShuffleIndex = nil

        if startingCategory == .video {
            if let idx = videoItems.firstIndex(where: { $0.id == item.id })
                ?? videoItems.firstIndex(where: { $0.path == item.path }) {
                self.videoCurrentIndex = idx
            } else {
                self.videoCurrentIndex = videoItems.isEmpty ? -1 : 0
            }
        } else {
            if let idx = audioItems.firstIndex(where: { $0.id == item.id })
                ?? audioItems.firstIndex(where: { $0.path == item.path }) {
                self.audioCurrentIndex = idx
            } else {
                self.audioCurrentIndex = audioItems.isEmpty ? -1 : 0
            }
        }

        if playbackCategory == .video && videoItems.isEmpty && !audioItems.isEmpty {
            playbackCategory = .audio
        } else if playbackCategory == .audio && audioItems.isEmpty && !videoItems.isEmpty {
            playbackCategory = .video
        }

        syncUnifiedItems()
        syncUnifiedCurrentIndex()
        recordRecentTrack(at: currentIndex)
        if playbackMode == .shuffle {
            ensureShuffleCandidate()
        }
        saveToStorage()
        probeMissingDurations()
    }

    public func setPlaylist(playlistItems: [PlaylistItem], startingIndex: Int = 0) {
        if playlistItems.isEmpty {
            self.items = []
            self.currentIndex = -1
            self.videoCurrentIndex = -1
            self.audioCurrentIndex = -1
            self.videoPlayHistory.removeAll()
            self.videoShuffleQueue.removeAll()
            self.videoRecentTrackKeys.removeAll()
            self.audioPlayHistory.removeAll()
            self.audioShuffleQueue.removeAll()
            self.audioRecentTrackKeys.removeAll()
            self.unifiedPlayHistory.removeAll()
            self.unifiedShuffleQueue.removeAll()
            self.unifiedRecentTrackKeys.removeAll()
            self.videoNextShuffleIndex = nil
            self.audioNextShuffleIndex = nil
            saveToStorage()
            return
        }

        let targetIndex = max(0, min(playlistItems.count - 1, startingIndex))
        let targetCategory = category(for: playlistItems[targetIndex].url)
        self.activeCategory = targetCategory
        self.playbackCategory = targetCategory

        var vList: [PlaylistItem] = []
        var aList: [PlaylistItem] = []
        for it in playlistItems {
            if category(for: it.url) == .audio {
                aList.append(it)
            } else {
                vList.append(it)
            }
        }

        self.videoItems = vList
        self.audioItems = aList
        self.videoPlayHistory.removeAll()
        self.videoShuffleQueue.removeAll()
        self.videoRecentTrackKeys.removeAll()
        self.audioPlayHistory.removeAll()
        self.audioShuffleQueue.removeAll()
        self.audioRecentTrackKeys.removeAll()
        self.unifiedPlayHistory.removeAll()
        self.unifiedShuffleQueue.removeAll()
        self.unifiedRecentTrackKeys.removeAll()
        self.videoNextShuffleIndex = nil
        self.audioNextShuffleIndex = nil

        let targetItem = playlistItems[targetIndex]
        if targetCategory == .video {
            if let idx = videoItems.firstIndex(where: { $0.id == targetItem.id })
                ?? videoItems.firstIndex(where: { $0.path == targetItem.path }) {
                self.videoCurrentIndex = idx
            } else {
                self.videoCurrentIndex = videoItems.isEmpty ? -1 : 0
            }
        } else {
            if let idx = audioItems.firstIndex(where: { $0.id == targetItem.id })
                ?? audioItems.firstIndex(where: { $0.path == targetItem.path }) {
                self.audioCurrentIndex = idx
            } else {
                self.audioCurrentIndex = audioItems.isEmpty ? -1 : 0
            }
        }

        if playbackCategory == .video && videoItems.isEmpty && !audioItems.isEmpty {
            playbackCategory = .audio
        } else if playbackCategory == .audio && audioItems.isEmpty && !videoItems.isEmpty {
            playbackCategory = .video
        }

        syncUnifiedItems()
        syncUnifiedCurrentIndex()
        recordRecentTrack(at: currentIndex)
        if playbackMode == .shuffle {
            ensureShuffleCandidate()
        }
        saveToStorage()
        probeMissingDurations()
    }

    public func setSingleItem(path: String, title: String? = nil, duration: Double = 0.0) {
        let url = URL(fileURLWithPath: path)
        let cat = category(for: url)
        self.activeCategory = cat
        self.playbackCategory = cat
        let name = title ?? url.deletingPathExtension().lastPathComponent
        let item = PlaylistItem(path: path, title: name, duration: duration)
        self.items = [item]
        self.currentIndex = 0
        self.currentPlayHistory.removeAll()
        self.currentShuffleQueue.removeAll()
        self.currentRecentTrackKeys.removeAll()
        recordRecentTrack(path: path)
        self.nextShuffleIndex = nil
        saveToStorage()
    }

    public func setSingleItem(_ item: MediaItem) {
        let cat = category(for: item.url)
        self.activeCategory = cat
        self.playbackCategory = cat
        self.items = [PlaylistItem(from: item)]
        self.currentIndex = 0
        self.currentPlayHistory.removeAll()
        self.currentShuffleQueue.removeAll()
        self.currentRecentTrackKeys.removeAll()
        recordRecentTrack(path: item.path)
        self.nextShuffleIndex = nil
        saveToStorage()
    }

    public func appendItem(_ item: PlaylistItem) {
        let cat = category(for: item.url)
        if cat == .audio {
            let newIdx = audioItems.count
            audioItems.append(item)
            if audioCurrentIndex < 0 {
                audioCurrentIndex = 0
                recordRecentTrack(path: item.path, inCategory: .audio)
            } else if isDualPlaylistMode && playbackCategory == .audio && playbackMode == .shuffle && !audioShuffleQueue.isEmpty {
                audioShuffleQueue.append(newIdx)
                syncUnifiedItems()
                syncUnifiedCurrentIndex()
                audioShuffleQueue = weightedShuffledIndices(from: audioShuffleQueue, in: audioItems, recentKeys: audioRecentTrackKeys, currentIdx: audioCurrentIndex)
                audioNextShuffleIndex = audioShuffleQueue.first
                saveToStorage()
                return
            }
            syncUnifiedItems()
            syncUnifiedCurrentIndex()
            if playbackCategory == .audio && playbackMode == .shuffle {
                ensureShuffleCandidate()
            }
        } else {
            let newIdx = videoItems.count
            videoItems.append(item)
            if videoCurrentIndex < 0 {
                videoCurrentIndex = 0
                recordRecentTrack(path: item.path, inCategory: .video)
            } else if isDualPlaylistMode && playbackCategory == .video && playbackMode == .shuffle && !videoShuffleQueue.isEmpty {
                videoShuffleQueue.append(newIdx)
                syncUnifiedItems()
                syncUnifiedCurrentIndex()
                videoShuffleQueue = weightedShuffledIndices(from: videoShuffleQueue, in: videoItems, recentKeys: videoRecentTrackKeys, currentIdx: videoCurrentIndex)
                videoNextShuffleIndex = videoShuffleQueue.first
                saveToStorage()
                return
            }
            syncUnifiedItems()
            syncUnifiedCurrentIndex()
            if playbackCategory == .video && playbackMode == .shuffle {
                ensureShuffleCandidate()
            }
        }
        saveToStorage()
        probeMissingDurations()
    }

    private static func normalizedPathKey(for path: String) -> String {
        if let resolved = realpath(path, nil) {
            defer { free(resolved) }
            return String(cString: resolved)
        }
        return URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    @discardableResult
    public func appendItems(
        _ newItems: [PlaylistItem],
        deduplicatingPaths: Bool = false,
        sortVideoNaturally: Bool = false
    ) -> PlaylistItem? {
        guard !newItems.isEmpty else { return currentItem }

        var existingVideoKeys = deduplicatingPaths
            ? Set(videoItems.map { Self.normalizedPathKey(for: $0.path) })
            : []
        var existingAudioKeys = deduplicatingPaths
            ? Set(audioItems.map { Self.normalizedPathKey(for: $0.path) })
            : []

        var videoToAdd: [PlaylistItem] = []
        var audioToAdd: [PlaylistItem] = []

        for item in newItems {
            if category(for: item.url) == .audio {
                if deduplicatingPaths {
                    let key = Self.normalizedPathKey(for: item.path)
                    guard existingAudioKeys.insert(key).inserted else { continue }
                }
                audioToAdd.append(item)
            } else {
                if deduplicatingPaths {
                    let key = Self.normalizedPathKey(for: item.path)
                    guard existingVideoKeys.insert(key).inserted else { continue }
                }
                videoToAdd.append(item)
            }
        }

        if videoToAdd.isEmpty && audioToAdd.isEmpty {
            if sortVideoNaturally && videoItems.count > 1 {
                sortVideoItemsInNaturalOrder()
            }
            return currentItem
        }

        if activeCategory == .video && videoItems.isEmpty && !audioToAdd.isEmpty && videoToAdd.isEmpty {
            activeCategory = .audio
            playbackCategory = .audio
        } else if activeCategory == .audio && audioItems.isEmpty && !videoToAdd.isEmpty && audioToAdd.isEmpty {
            activeCategory = .video
            playbackCategory = .video
        }

        var videoNewRange: Range<Int>? = nil
        var audioNewRange: Range<Int>? = nil

        if !videoToAdd.isEmpty {
            let wasEmpty = videoItems.isEmpty
            let oldCount = videoItems.count
            videoItems.append(contentsOf: videoToAdd)
            if wasEmpty && playbackMode == .shuffle && videoItems.count > 1 && playbackCategory == .video {
                var pool = Array(0..<videoItems.count)
                pool.shuffle()
                let chosenIndex = pool.removeFirst()
                videoCurrentIndex = chosenIndex
                recordRecentTrack(path: videoItems[chosenIndex].path, in: &videoRecentTrackKeys)
                videoShuffleQueue = pool
                videoNextShuffleIndex = pool.first
            } else if videoCurrentIndex < 0 {
                videoCurrentIndex = 0
                recordRecentTrack(path: videoItems[0].path, in: &videoRecentTrackKeys)
                if playbackCategory == .video && playbackMode == .shuffle {
                    ensureShuffleCandidate()
                }
            } else if !wasEmpty && oldCount < videoItems.count {
                videoNewRange = oldCount..<videoItems.count
            }
        }

        if !audioToAdd.isEmpty {
            let wasEmpty = audioItems.isEmpty
            let oldCount = audioItems.count
            audioItems.append(contentsOf: audioToAdd)
            if wasEmpty && playbackMode == .shuffle && audioItems.count > 1 && playbackCategory == .audio {
                var pool = Array(0..<audioItems.count)
                pool.shuffle()
                let chosenIndex = pool.removeFirst()
                audioCurrentIndex = chosenIndex
                recordRecentTrack(path: audioItems[chosenIndex].path, in: &audioRecentTrackKeys)
                audioShuffleQueue = pool
                audioNextShuffleIndex = pool.first
            } else if audioCurrentIndex < 0 {
                audioCurrentIndex = 0
                recordRecentTrack(path: audioItems[0].path, in: &audioRecentTrackKeys)
                if playbackCategory == .audio && playbackMode == .shuffle {
                    ensureShuffleCandidate()
                }
            } else if !wasEmpty && oldCount < audioItems.count {
                audioNewRange = oldCount..<audioItems.count
            }
        }

        if playbackCategory == .video && videoItems.isEmpty && !audioItems.isEmpty {
            playbackCategory = .audio
        } else if playbackCategory == .audio && audioItems.isEmpty && !videoItems.isEmpty {
            playbackCategory = .video
        }

        syncUnifiedItems()
        syncUnifiedCurrentIndex()

        if sortVideoNaturally && videoItems.count > 1 {
            sortVideoItemsInNaturalOrder()
            return currentItem
        }

        if isDualPlaylistMode && playbackMode == .shuffle {
            if playbackCategory == .video, let range = videoNewRange {
                if !videoShuffleQueue.isEmpty {
                    videoShuffleQueue = weightedShuffledIndices(from: videoShuffleQueue + Array(range), in: videoItems, recentKeys: videoRecentTrackKeys, currentIdx: videoCurrentIndex)
                }
                ensureShuffleCandidate()
            } else if playbackCategory == .audio, let range = audioNewRange {
                if !audioShuffleQueue.isEmpty {
                    audioShuffleQueue = weightedShuffledIndices(from: audioShuffleQueue + Array(range), in: audioItems, recentKeys: audioRecentTrackKeys, currentIdx: audioCurrentIndex)
                }
                ensureShuffleCandidate()
            }
        } else if !isDualPlaylistMode && playbackMode == .shuffle {
            ensureShuffleCandidate()
        }

        saveToStorage()
        probeMissingDurations()
        return currentItem
    }

    private func sortVideoItemsInNaturalOrder() {
        guard videoItems.count > 1 else { return }
        let previousVideoItems = videoItems
        let previousUnifiedItems = unifiedItems
        let playingId: UUID? = (videoCurrentIndex >= 0 && videoCurrentIndex < videoItems.count)
            ? videoItems[videoCurrentIndex].id
            : nil

        videoItems.sort { lhs, rhs in
            MediaFilenameSanitizer.compareNaturalOrder(path1: lhs.path, path2: rhs.path)
        }
        finalizeCategoryReorder(
            for: .video,
            previousCategoryItems: previousVideoItems,
            previousUnifiedItems: previousUnifiedItems,
            playingId: playingId
        )
    }

    /// Evaluates previous track action against the 3.0s threshold:
    /// If playback position > 3.0s, rewinds current track; otherwise moves to previous track.
    public func determinePreviousAction(currentTime: Double) -> (action: String, targetItem: PlaylistItem?) {
        if currentTime > 3.0 {
            return ("rewind", currentItem)
        } else {
            let prev = moveToPrevious()
            return ("previousTrack", prev)
        }
    }

    // MARK: - Navigation
    @discardableResult
    public func moveToNext() -> PlaylistItem? {
        let pool = playbackItems
        guard !pool.isEmpty else { return nil }
        let idx = playbackIndex
        recordRecentTrack(at: idx, inCategory: playbackCategory)
        switch playbackMode {
        case .shuffle:
            if pool.count == 1 { return currentItem }
            ensureShuffleCandidate()
            if idx >= 0 && idx < pool.count {
                var hist = playbackPlayHistory
                hist.append(idx)
                if hist.count > 200 { hist.removeFirst() }
                playbackPlayHistory = hist
            }
            let targetIdx: Int
            var q = playbackShuffleQueue
            if !q.isEmpty {
                targetIdx = q.removeFirst()
                playbackShuffleQueue = q
            } else {
                targetIdx = nextShuffleIndex ?? ((idx + 1) % pool.count)
            }
            playbackIndex = targetIdx
            recordRecentTrack(at: targetIdx, inCategory: playbackCategory)
            nextShuffleIndex = nil
            ensureShuffleCandidate()
        case .listLoop:
            playbackIndex = (idx + 1) % pool.count
            recordRecentTrack(at: playbackIndex, inCategory: playbackCategory)
        case .sequential:
            guard hasNext else { return nil }
            playbackIndex = idx + 1
            recordRecentTrack(at: playbackIndex, inCategory: playbackCategory)
        case .singleLoop:
            if idx < pool.count - 1 {
                playbackIndex = idx + 1
            } else {
                playbackIndex = 0
            }
            recordRecentTrack(at: playbackIndex, inCategory: playbackCategory)
        }
        saveToStorage()
        probeMissingDurations()
        return currentItem
    }

    @discardableResult
    public func moveToPrevious() -> PlaylistItem? {
        let pool = playbackItems
        guard !pool.isEmpty else { return nil }
        let idx = playbackIndex
        switch playbackMode {
        case .shuffle:
            if pool.count == 1 { return currentItem }
            var hist = playbackPlayHistory
            guard let prevIdx = hist.popLast(), prevIdx >= 0, prevIdx < pool.count else {
                return nil
            }
            playbackPlayHistory = hist
            if idx >= 0 && idx < pool.count {
                var q = playbackShuffleQueue
                q.removeAll { $0 == idx }
                q.insert(idx, at: 0)
                playbackShuffleQueue = q
            }
            playbackIndex = prevIdx
            nextShuffleIndex = nil
            ensureShuffleCandidate()
        case .listLoop:
            playbackIndex = (idx - 1 + pool.count) % pool.count
        case .sequential:
            guard hasPrevious else { return nil }
            playbackIndex = idx - 1
        case .singleLoop:
            if idx > 0 {
                playbackIndex = idx - 1
            } else {
                playbackIndex = max(0, pool.count - 1)
            }
        }
        saveToStorage()
        probeMissingDurations()
        return currentItem
    }

    public func togglePlaybackMode() {
        self.playbackMode = self.playbackMode.next
        if self.playbackMode == .shuffle {
            playbackShuffleQueue.removeAll()
            ensureShuffleCandidate()
        } else {
            nextShuffleIndex = nil
            playbackShuffleQueue.removeAll()
        }
        saveToStorage()
    }

    public func setPlaybackMode(_ mode: PlaybackMode) {
        self.playbackMode = mode
        if self.playbackMode == .shuffle {
            playbackShuffleQueue.removeAll()
            ensureShuffleCandidate()
        } else {
            nextShuffleIndex = nil
            playbackShuffleQueue.removeAll()
        }
        saveToStorage()
    }

    // MARK: - Natural EOF Navigation
    public func handleNaturalEOF() -> PlaylistItem? {
        let pool = playbackItems
        guard !pool.isEmpty else { return nil }
        let idx = playbackIndex
        recordRecentTrack(at: idx, inCategory: playbackCategory)
        switch playbackMode {
        case .singleLoop:
            return currentItem
        case .shuffle:
            if pool.count == 1 { return currentItem }
            ensureShuffleCandidate()
            if idx >= 0 && idx < pool.count {
                var hist = playbackPlayHistory
                hist.append(idx)
                if hist.count > 200 { hist.removeFirst() }
                playbackPlayHistory = hist
            }
            let targetIdx: Int
            var q = playbackShuffleQueue
            if !q.isEmpty {
                targetIdx = q.removeFirst()
                playbackShuffleQueue = q
            } else {
                targetIdx = nextShuffleIndex ?? ((idx + 1) % pool.count)
            }
            playbackIndex = targetIdx
            recordRecentTrack(at: targetIdx, inCategory: playbackCategory)
            saveToStorage()
            nextShuffleIndex = nil
            ensureShuffleCandidate()
            return currentItem
        case .listLoop:
            playbackIndex = (idx + 1) % pool.count
            recordRecentTrack(at: playbackIndex, inCategory: playbackCategory)
            saveToStorage()
            return currentItem
        case .sequential:
            guard hasNext else { return nil }
            playbackIndex = idx + 1
            recordRecentTrack(at: playbackIndex, inCategory: playbackCategory)
            saveToStorage()
            return currentItem
        }
    }

    @discardableResult
    public func selectIndex(_ index: Int) -> PlaylistItem? {
        guard index >= 0 && index < items.count else { return nil }
        if isDualPlaylistMode {
            self.playbackCategory = activeCategory
        } else if index < unifiedItems.count {
            self.playbackCategory = Self.category(for: unifiedItems[index].url)
        }
        let pool = playbackItems
        let prevIdx = playbackIndex
        let isManualIntervention = (prevIdx != index)
        if isManualIntervention && prevIdx >= 0 && prevIdx < pool.count {
            var hist = playbackPlayHistory
            hist.append(prevIdx)
            if hist.count > 200 { hist.removeFirst() }
            playbackPlayHistory = hist
            recordRecentTrack(at: prevIdx, inCategory: playbackCategory)
        }
        currentIndex = index
        recordRecentTrack(at: index, inCategory: playbackCategory)
        if playbackMode == .shuffle {
            var q = playbackShuffleQueue
            q.removeAll { $0 == index }
            if isManualIntervention && !q.isEmpty {
                q = weightedShuffledIndices(from: q, in: pool, recentKeys: playbackRecentTrackKeys, currentIdx: index)
            }
            playbackShuffleQueue = q
            nextShuffleIndex = nil
            ensureShuffleCandidate()
        }
        saveToStorage()
        probeMissingDurations()
        return currentItem
    }

    @discardableResult
    public func selectItem(_ item: PlaylistItem) -> PlaylistItem? {
        let cat = Self.category(for: item.url)
        self.playbackCategory = cat
        if cat == .video {
            if let idx = videoItems.firstIndex(where: { $0.id == item.id })
                ?? videoItems.firstIndex(where: { $0.path == item.path }) {
                let isManualIntervention = (videoCurrentIndex != idx)
                if isManualIntervention && videoCurrentIndex >= 0 && videoCurrentIndex < videoItems.count {
                    videoPlayHistory.append(videoCurrentIndex)
                    if videoPlayHistory.count > 200 { videoPlayHistory.removeFirst() }
                    recordRecentTrack(at: videoCurrentIndex, inCategory: .video)
                }
                videoCurrentIndex = idx
                recordRecentTrack(at: idx, inCategory: .video)
                if playbackMode == .shuffle {
                    var q = videoShuffleQueue
                    q.removeAll { $0 == idx }
                    if isManualIntervention && !q.isEmpty {
                        q = weightedShuffledIndices(from: q, in: videoItems, recentKeys: videoRecentTrackKeys, currentIdx: idx)
                    }
                    videoShuffleQueue = q
                    videoNextShuffleIndex = nil
                    ensureShuffleCandidate()
                }
                syncUnifiedCurrentIndex()
                saveToStorage()
                probeMissingDurations()
                return videoItems[idx]
            }
        } else {
            if let idx = audioItems.firstIndex(where: { $0.id == item.id })
                ?? audioItems.firstIndex(where: { $0.path == item.path }) {
                let isManualIntervention = (audioCurrentIndex != idx)
                if isManualIntervention && audioCurrentIndex >= 0 && audioCurrentIndex < audioItems.count {
                    audioPlayHistory.append(audioCurrentIndex)
                    if audioPlayHistory.count > 200 { audioPlayHistory.removeFirst() }
                    recordRecentTrack(at: audioCurrentIndex, inCategory: .audio)
                }
                audioCurrentIndex = idx
                recordRecentTrack(at: idx, inCategory: .audio)
                if playbackMode == .shuffle {
                    var q = audioShuffleQueue
                    q.removeAll { $0 == idx }
                    if isManualIntervention && !q.isEmpty {
                        q = weightedShuffledIndices(from: q, in: audioItems, recentKeys: audioRecentTrackKeys, currentIdx: idx)
                    }
                    audioShuffleQueue = q
                    audioNextShuffleIndex = nil
                    ensureShuffleCandidate()
                }
                syncUnifiedCurrentIndex()
                saveToStorage()
                probeMissingDurations()
                return audioItems[idx]
            }
        }
        return nil
    }

    public func removeItem(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        removeItem(at: idx)
    }

    public func removeItem(id: UUID, inCategory category: MediaCategory) {
        if category == activeCategory {
            removeItem(id: id)
            return
        }
        if category == .video {
            guard let index = videoItems.firstIndex(where: { $0.id == id }) else { return }
            videoItems.remove(at: index)
            videoPlayHistory = videoPlayHistory.compactMap { $0 == index ? nil : ($0 > index ? $0 - 1 : $0) }
            videoShuffleQueue = videoShuffleQueue.compactMap { $0 == index ? nil : ($0 > index ? $0 - 1 : $0) }
            if videoItems.isEmpty {
                videoCurrentIndex = -1
            } else if index < videoCurrentIndex {
                videoCurrentIndex -= 1
            } else if videoCurrentIndex >= videoItems.count {
                videoCurrentIndex = videoItems.count - 1
            }
        } else {
            guard let index = audioItems.firstIndex(where: { $0.id == id }) else { return }
            audioItems.remove(at: index)
            audioPlayHistory = audioPlayHistory.compactMap { $0 == index ? nil : ($0 > index ? $0 - 1 : $0) }
            audioShuffleQueue = audioShuffleQueue.compactMap { $0 == index ? nil : ($0 > index ? $0 - 1 : $0) }
            if audioItems.isEmpty {
                audioCurrentIndex = -1
            } else if index < audioCurrentIndex {
                audioCurrentIndex -= 1
            } else if audioCurrentIndex >= audioItems.count {
                audioCurrentIndex = audioItems.count - 1
            }
        }
        if playbackCategory == .video && videoItems.isEmpty && !audioItems.isEmpty {
            playbackCategory = .audio
        } else if playbackCategory == .audio && audioItems.isEmpty && !videoItems.isEmpty {
            playbackCategory = .video
        }

        syncUnifiedItems()
        syncUnifiedCurrentIndex()
        saveToStorage()
    }

    public func removeItem(at index: Int) {
        guard index >= 0 && index < items.count else { return }
        var currentItems = items
        currentItems.remove(at: index)
        items = currentItems

        var history = currentPlayHistory
        history = history.compactMap { idx in
            if idx == index { return nil }
            return idx > index ? idx - 1 : idx
        }
        currentPlayHistory = history

        var q = currentShuffleQueue
        q = q.compactMap { idx in
            if idx == index { return nil }
            return idx > index ? idx - 1 : idx
        }
        currentShuffleQueue = q

        if items.isEmpty {
            currentIndex = -1
        } else if index < currentIndex {
            currentIndex -= 1
        } else if currentIndex >= items.count {
            currentIndex = items.count - 1
        }
        if playbackMode == .shuffle {
            nextShuffleIndex = nil
            ensureShuffleCandidate()
        }
        saveToStorage()
    }

    public func clear() {
        items = []
        currentIndex = -1
        currentPlayHistory.removeAll()
        currentShuffleQueue.removeAll()
        currentRecentTrackKeys.removeAll()
        nextShuffleIndex = nil
        saveToStorage()
    }

    /// Clears a specific track category cleanly even while another category is actively playing.
    public func clearCategory(_ category: MediaCategory) {
        if category == activeCategory {
            clear()
            return
        }
        if category == .video {
            videoItems = []
            videoCurrentIndex = -1
            videoPlayHistory.removeAll()
            videoShuffleQueue.removeAll()
            videoRecentTrackKeys.removeAll()
        } else {
            audioItems = []
            audioCurrentIndex = -1
            audioPlayHistory.removeAll()
            audioShuffleQueue.removeAll()
            audioRecentTrackKeys.removeAll()
        }
        if playbackCategory == .video && videoItems.isEmpty && !audioItems.isEmpty {
            playbackCategory = .audio
        } else if playbackCategory == .audio && audioItems.isEmpty && !videoItems.isEmpty {
            playbackCategory = .video
        }

        syncUnifiedItems()
        syncUnifiedCurrentIndex()
        if !isDualPlaylistMode && playbackMode == .shuffle {
            nextShuffleIndex = nil
            ensureShuffleCandidate()
        }
        saveToStorage()
    }

    // MARK: - Queue Sorting & Reordering

    public private(set) var audioSortOrder: PlaylistSortOrder = .manual
    public private(set) var audioSortDirection: SortDirection = .ascending

    private func remapIndexSequence(_ indices: [Int], from previousItems: [PlaylistItem], to idToNewIndex: [UUID: Int]) -> [Int] {
        indices.compactMap { idx in
            guard idx >= 0 && idx < previousItems.count else { return nil }
            return idToNewIndex[previousItems[idx].id]
        }
    }

    private func finalizeCategoryReorder(
        for category: MediaCategory,
        previousCategoryItems: [PlaylistItem],
        previousUnifiedItems: [PlaylistItem],
        playingId: UUID?
    ) {
        let currentList = (category == .video) ? videoItems : audioItems
        let updatedCurrentIndex: Int
        if let playingId = playingId,
           let newIdx = currentList.firstIndex(where: { $0.id == playingId }) {
            updatedCurrentIndex = newIdx
        } else {
            updatedCurrentIndex = (category == .video) ? videoCurrentIndex : audioCurrentIndex
        }

        let categoryIDMap = Dictionary(
            uniqueKeysWithValues: currentList.enumerated().map { ($0.element.id, $0.offset) }
        )

        if category == .video {
            videoCurrentIndex = updatedCurrentIndex
            videoPlayHistory = remapIndexSequence(videoPlayHistory, from: previousCategoryItems, to: categoryIDMap)
            videoShuffleQueue = remapIndexSequence(videoShuffleQueue, from: previousCategoryItems, to: categoryIDMap)
                .filter { $0 != videoCurrentIndex }
        } else {
            audioCurrentIndex = updatedCurrentIndex
            audioPlayHistory = remapIndexSequence(audioPlayHistory, from: previousCategoryItems, to: categoryIDMap)
            audioShuffleQueue = remapIndexSequence(audioShuffleQueue, from: previousCategoryItems, to: categoryIDMap)
                .filter { $0 != audioCurrentIndex }
        }

        if playbackCategory == .video && videoItems.isEmpty && !audioItems.isEmpty {
            playbackCategory = .audio
        } else if playbackCategory == .audio && audioItems.isEmpty && !videoItems.isEmpty {
            playbackCategory = .video
        }

        syncUnifiedItems()
        syncUnifiedCurrentIndex()

        let unifiedIDMap = Dictionary(
            uniqueKeysWithValues: unifiedItems.enumerated().map { ($0.element.id, $0.offset) }
        )
        unifiedPlayHistory = remapIndexSequence(unifiedPlayHistory, from: previousUnifiedItems, to: unifiedIDMap)
        unifiedShuffleQueue = remapIndexSequence(unifiedShuffleQueue, from: previousUnifiedItems, to: unifiedIDMap)
            .filter { $0 != unifiedCurrentIndex }

        if activeCategory == category || !isDualPlaylistMode {
            nextShuffleIndex = nil
            if playbackMode == .shuffle {
                ensureShuffleCandidate()
            }
        }
        saveToStorage()
        probeMissingDurations()
    }

    /// Sorts the audio track queue in-place while keeping the currently playing item tracked cleanly.
    public func sortAudioItems(
        by order: PlaylistSortOrder,
        direction: SortDirection? = nil,
        metadataProvider: (PlaylistItem) -> AudioTrackMetadata
    ) {
        let resolvedDirection = direction ?? audioSortDirection
        audioSortOrder = order
        audioSortDirection = resolvedDirection

        guard order != .manual, audioItems.count > 1 else {
            saveToStorage()
            return
        }

        let previousAudioItems = audioItems
        let previousUnifiedItems = unifiedItems
        let playingId: UUID? = (audioCurrentIndex >= 0 && audioCurrentIndex < audioItems.count)
            ? audioItems[audioCurrentIndex].id
            : nil

        let metadataMap: [UUID: AudioTrackMetadata] = Dictionary(
            uniqueKeysWithValues: audioItems.map { ($0.id, metadataProvider($0)) }
        )

        audioItems = audioItems.sorted { lhs, rhs in
            let metaA = metadataMap[lhs.id] ?? AudioTrackMetadataService.fallbackMetadata(for: lhs)
            let metaB = metadataMap[rhs.id] ?? AudioTrackMetadataService.fallbackMetadata(for: rhs)
            let comparison = compareItems(lhs, rhs, metaA: metaA, metaB: metaB, by: order)
            if resolvedDirection == .ascending {
                return comparison == .orderedAscending
            } else {
                return comparison == .orderedDescending
            }
        }
        finalizeCategoryReorder(
            for: .audio,
            previousCategoryItems: previousAudioItems,
            previousUnifiedItems: previousUnifiedItems,
            playingId: playingId
        )
    }

    /// Moves an audio item in manual custom order while preserving current track index.
    public func moveAudioItem(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard !audioItems.isEmpty else { return }
        let previousAudioItems = audioItems
        let previousUnifiedItems = unifiedItems
        let playingId: UUID? = (audioCurrentIndex >= 0 && audioCurrentIndex < audioItems.count)
            ? audioItems[audioCurrentIndex].id
            : nil

        let updated = Self.reorderedItems(audioItems, fromOffsets: source, toOffset: destination)
        guard updated.map(\.id) != previousAudioItems.map(\.id) else { return }

        audioSortOrder = .manual
        audioItems = updated
        finalizeCategoryReorder(
            for: .audio,
            previousCategoryItems: previousAudioItems,
            previousUnifiedItems: previousUnifiedItems,
            playingId: playingId
        )
    }

    /// Returns a copy of `list` with elements at `source` moved to `destination` (SwiftUI `onMove` convention).
    public static func reorderedItems(_ list: [PlaylistItem], fromOffsets source: IndexSet, toOffset destination: Int) -> [PlaylistItem] {
        guard !list.isEmpty, !source.isEmpty else { return list }
        let validSource = source.filter { $0 >= 0 && $0 < list.count }.sorted()
        guard !validSource.isEmpty else { return list }

        var updated = list
        let moving = validSource.map { updated[$0] }
        for index in validSource.reversed() {
            updated.remove(at: index)
        }
        let clampedDestination = max(0, min(list.count, destination))
        let adjustedDest = max(0, min(updated.count, clampedDestination - validSource.filter { $0 < clampedDestination }.count))
        updated.insert(contentsOf: moving, at: adjustedDest)
        return updated
    }

    /// Moves one or more items in the currently visible playlist (dual-category or unified mode)
    /// while remapping playback indices, shuffle queues, play history, and persisting the custom order.
    public func moveItem(fromOffsets source: IndexSet, toOffset destination: Int) {
        if isDualPlaylistMode {
            if activeCategory == .audio {
                moveAudioItem(fromOffsets: source, toOffset: destination)
                return
            }
            guard !videoItems.isEmpty else { return }
            let previousVideoItems = videoItems
            let previousUnifiedItems = unifiedItems
            let playingId: UUID? = (videoCurrentIndex >= 0 && videoCurrentIndex < videoItems.count)
                ? videoItems[videoCurrentIndex].id
                : nil

            let updated = Self.reorderedItems(videoItems, fromOffsets: source, toOffset: destination)
            guard updated.map(\.id) != previousVideoItems.map(\.id) else { return }

            videoItems = updated
            finalizeCategoryReorder(
                for: .video,
                previousCategoryItems: previousVideoItems,
                previousUnifiedItems: previousUnifiedItems,
                playingId: playingId
            )
            return
        }

        // Unified playlist mode
        guard !unifiedItems.isEmpty else { return }
        let previousUnifiedItems = unifiedItems
        let previousVideoItems = videoItems
        let previousAudioItems = audioItems

        let updatedUnified = Self.reorderedItems(unifiedItems, fromOffsets: source, toOffset: destination)
        guard updatedUnified.map(\.id) != previousUnifiedItems.map(\.id) else { return }

        let unifiedPlayingId: UUID? = (unifiedCurrentIndex >= 0 && unifiedCurrentIndex < previousUnifiedItems.count)
            ? previousUnifiedItems[unifiedCurrentIndex].id
            : nil
        let videoPlayingId: UUID? = (videoCurrentIndex >= 0 && videoCurrentIndex < previousVideoItems.count)
            ? previousVideoItems[videoCurrentIndex].id
            : nil
        let audioPlayingId: UUID? = (audioCurrentIndex >= 0 && audioCurrentIndex < previousAudioItems.count)
            ? previousAudioItems[audioCurrentIndex].id
            : nil

        let updatedVideoItems = updatedUnified.filter { Self.category(for: $0.url) == .video }
        let updatedAudioItems = updatedUnified.filter { Self.category(for: $0.url) == .audio }
        if updatedAudioItems.map(\.id) != previousAudioItems.map(\.id) {
            audioSortOrder = .manual
        }

        unifiedItems = updatedUnified
        videoItems = updatedVideoItems
        audioItems = updatedAudioItems

        let unifiedIDMap = Dictionary(uniqueKeysWithValues: updatedUnified.enumerated().map { ($0.element.id, $0.offset) })
        let videoIDMap = Dictionary(uniqueKeysWithValues: updatedVideoItems.enumerated().map { ($0.element.id, $0.offset) })
        let audioIDMap = Dictionary(uniqueKeysWithValues: updatedAudioItems.enumerated().map { ($0.element.id, $0.offset) })

        if let unifiedPlayingId, let idx = unifiedIDMap[unifiedPlayingId] {
            unifiedCurrentIndex = idx
        }
        if let videoPlayingId, let idx = videoIDMap[videoPlayingId] {
            videoCurrentIndex = idx
        }
        if let audioPlayingId, let idx = audioIDMap[audioPlayingId] {
            audioCurrentIndex = idx
        }

        unifiedPlayHistory = remapIndexSequence(unifiedPlayHistory, from: previousUnifiedItems, to: unifiedIDMap)
        unifiedShuffleQueue = remapIndexSequence(unifiedShuffleQueue, from: previousUnifiedItems, to: unifiedIDMap)
            .filter { $0 != unifiedCurrentIndex }
        videoPlayHistory = remapIndexSequence(videoPlayHistory, from: previousVideoItems, to: videoIDMap)
        videoShuffleQueue = remapIndexSequence(videoShuffleQueue, from: previousVideoItems, to: videoIDMap)
            .filter { $0 != videoCurrentIndex }
        audioPlayHistory = remapIndexSequence(audioPlayHistory, from: previousAudioItems, to: audioIDMap)
        audioShuffleQueue = remapIndexSequence(audioShuffleQueue, from: previousAudioItems, to: audioIDMap)
            .filter { $0 != audioCurrentIndex }

        if playbackMode == .shuffle {
            nextShuffleIndex = nil
            ensureShuffleCandidate()
        }
        saveToStorage()
    }

    /// Convenience helper moving a single item identified by `id` to `destination` (SwiftUI `onMove` convention).
    @discardableResult
    public func moveItem(id: UUID, toOffset destination: Int) -> Bool {
        guard let sourceIndex = items.firstIndex(where: { $0.id == id }) else { return false }
        let before = items.map(\.id)
        moveItem(fromOffsets: IndexSet(integer: sourceIndex), toOffset: destination)
        return items.map(\.id) != before
    }

    /// Moves a single item inside the specified category (even when it is not the active tab in dual-playlist mode).
    @discardableResult
    public func moveItem(id: UUID, toOffset destination: Int, inCategory category: MediaCategory?) -> Bool {
        guard let category, isDualPlaylistMode, category != activeCategory else {
            return moveItem(id: id, toOffset: destination)
        }
        if category == .audio {
            guard let sourceIndex = audioItems.firstIndex(where: { $0.id == id }) else { return false }
            let before = audioItems.map(\.id)
            moveAudioItem(fromOffsets: IndexSet(integer: sourceIndex), toOffset: destination)
            return audioItems.map(\.id) != before
        } else {
            guard let sourceIndex = videoItems.firstIndex(where: { $0.id == id }) else { return false }
            let previousVideoItems = videoItems
            let previousUnifiedItems = unifiedItems
            let playingId: UUID? = (videoCurrentIndex >= 0 && videoCurrentIndex < videoItems.count)
                ? videoItems[videoCurrentIndex].id
                : nil
            let updated = Self.reorderedItems(videoItems, fromOffsets: IndexSet(integer: sourceIndex), toOffset: destination)
            guard updated.map(\.id) != previousVideoItems.map(\.id) else { return false }
            videoItems = updated
            finalizeCategoryReorder(
                for: .video,
                previousCategoryItems: previousVideoItems,
                previousUnifiedItems: previousUnifiedItems,
                playingId: playingId
            )
            return true
        }
    }

    /// Selects a track inside a target category without disturbing an active category until playback triggers.
    @discardableResult
    public func selectItemInCategory(_ item: PlaylistItem, category: MediaCategory) -> PlaylistItem? {
        self.playbackCategory = category
        if activeCategory != category {
            switchCategory(category)
        }
        return selectItem(item)
    }

    private func compareItems(
        _ lhs: PlaylistItem,
        _ rhs: PlaylistItem,
        metaA: AudioTrackMetadata,
        metaB: AudioTrackMetadata,
        by order: PlaylistSortOrder
    ) -> ComparisonResult {
        switch order {
        case .manual:
            return .orderedSame
        case .title:
            let cmp = metaA.title.localizedStandardCompare(metaB.title)
            if cmp != .orderedSame { return cmp }
        case .artist:
            let cmp = metaA.artist.localizedStandardCompare(metaB.artist)
            if cmp != .orderedSame { return cmp }
        case .album:
            let cmp = metaA.album.localizedStandardCompare(metaB.album)
            if cmp != .orderedSame { return cmp }
        case .duration:
            let dA = metaA.duration ?? lhs.duration
            let dB = metaB.duration ?? rhs.duration
            if dA != dB {
                return dA < dB ? .orderedAscending : .orderedDescending
            }
        case .format:
            let cmp = metaA.formatLabel.localizedStandardCompare(metaB.formatLabel)
            if cmp != .orderedSame { return cmp }
        case .dateModified:
            let dateA = metaA.modificationDate ?? .distantPast
            let dateB = metaB.modificationDate ?? .distantPast
            if dateA != dateB {
                return dateA < dateB ? .orderedAscending : .orderedDescending
            }
        }
        return lhs.title.localizedStandardCompare(rhs.title)
    }

    // MARK: - Persistence & Storage Management
    private nonisolated var customShuffleQueueStorageKey: String { "\(itemsStorageKey).shuffleQueue" }
    private nonisolated var customPlayHistoryStorageKey: String { "\(itemsStorageKey).playHistory" }
    private nonisolated var customRecentKeysStorageKey: String { "\(itemsStorageKey).recentTrackKeys" }

    private func decodedIndices(forKey key: String, in list: [PlaylistItem]) -> [Int]? {
        guard let data = userDefaults.data(forKey: key),
              let ids = try? JSONDecoder().decode([UUID].self, from: data) else {
            return nil
        }
        var idMap: [UUID: Int] = [:]
        idMap.reserveCapacity(list.count)
        for (idx, item) in list.enumerated() {
            idMap[item.id] = idx
        }
        return ids.compactMap { idMap[$0] }
    }

    private func decodedStrings(forKey key: String) -> [String]? {
        guard let data = userDefaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode([String].self, from: data)
    }

    public func saveToStorage() {
        guard isPersistenceEnabled else { return }
        pendingSaveTask?.cancel()
        pendingSaveTask = nil

        let totalItemCount = videoItems.count + audioItems.count
        let shouldPersistAsync = itemsStorageKey == Self.defaultItemsStorageKey
            && userDefaults === UserDefaults.standard
            && totalItemCount >= 200

        let modeRaw = playbackMode.rawValue
        let activeCatRaw = activeCategory.rawValue
        let playbackCatRaw = playbackCategory.rawValue
        let dualMode = isDualPlaylistMode
        let vItems = videoItems
        let vIndex = videoCurrentIndex
        let aItems = audioItems
        let aIndex = audioCurrentIndex
        let vShuffleIDs = vItems.isEmpty ? [] : videoShuffleQueue.compactMap { ($0 >= 0 && $0 < vItems.count) ? vItems[$0].id : nil }
        let aShuffleIDs = aItems.isEmpty ? [] : audioShuffleQueue.compactMap { ($0 >= 0 && $0 < aItems.count) ? aItems[$0].id : nil }
        let vHistoryIDs = vItems.isEmpty ? [] : videoPlayHistory.compactMap { ($0 >= 0 && $0 < vItems.count) ? vItems[$0].id : nil }
        let aHistoryIDs = aItems.isEmpty ? [] : audioPlayHistory.compactMap { ($0 >= 0 && $0 < aItems.count) ? aItems[$0].id : nil }
        let vRecent = videoRecentTrackKeys
        let aRecent = audioRecentTrackKeys

        let activeItemsSnapshot = items
        let curIdx = currentIndex
        let activeShuffleIDs = activeItemsSnapshot.isEmpty ? [] : currentShuffleQueue.compactMap { ($0 >= 0 && $0 < activeItemsSnapshot.count) ? activeItemsSnapshot[$0].id : nil }
        let activeHistoryIDs = activeItemsSnapshot.isEmpty ? [] : currentPlayHistory.compactMap { ($0 >= 0 && $0 < activeItemsSnapshot.count) ? activeItemsSnapshot[$0].id : nil }
        let activeRecent = currentRecentTrackKeys

        let modeKey = modeStorageKey
        let itemsKey = itemsStorageKey
        let idxKey = indexStorageKey
        let cShuffleKey = customShuffleQueueStorageKey
        let cHistoryKey = customPlayHistoryStorageKey
        let cRecentKey = customRecentKeysStorageKey

        @Sendable func writeAll(to defaults: UserDefaults) {
            do {
                let encoder = JSONEncoder()
                defaults.set(modeRaw, forKey: modeKey)
                defaults.set(activeCatRaw, forKey: Self.defaultCategoryStorageKey)
                defaults.set(playbackCatRaw, forKey: "com.silkplayer.playlist.playbackCategory")
                defaults.set(dualMode, forKey: "dualPlaylistMode")

                let videoData = try encoder.encode(vItems)
                defaults.set(videoData, forKey: Self.defaultVideoItemsStorageKey)
                defaults.set(vIndex, forKey: Self.defaultVideoIndexStorageKey)

                let audioData = try encoder.encode(aItems)
                defaults.set(audioData, forKey: Self.defaultAudioItemsStorageKey)
                defaults.set(aIndex, forKey: Self.defaultAudioIndexStorageKey)

                if let data = try? encoder.encode(vShuffleIDs) {
                    defaults.set(data, forKey: Self.defaultVideoShuffleQueueKey)
                }
                if let data = try? encoder.encode(aShuffleIDs) {
                    defaults.set(data, forKey: Self.defaultAudioShuffleQueueKey)
                }
                if let data = try? encoder.encode(vHistoryIDs) {
                    defaults.set(data, forKey: Self.defaultVideoPlayHistoryKey)
                }
                if let data = try? encoder.encode(aHistoryIDs) {
                    defaults.set(data, forKey: Self.defaultAudioPlayHistoryKey)
                }
                if let data = try? encoder.encode(vRecent) {
                    defaults.set(data, forKey: Self.defaultVideoRecentKeysStorageKey)
                }
                if let data = try? encoder.encode(aRecent) {
                    defaults.set(data, forKey: Self.defaultAudioRecentKeysStorageKey)
                }

                // Reuse encoded track buffer when in dual-playlist mode to avoid double-encoding thousands of items
                let activeData: Data
                if dualMode {
                    activeData = (activeCatRaw == MediaCategory.video.rawValue) ? videoData : audioData
                } else {
                    activeData = try encoder.encode(activeItemsSnapshot)
                }
                defaults.set(activeData, forKey: itemsKey)
                defaults.set(curIdx, forKey: idxKey)
                if let data = try? encoder.encode(activeShuffleIDs) {
                    defaults.set(data, forKey: cShuffleKey)
                }
                if let data = try? encoder.encode(activeHistoryIDs) {
                    defaults.set(data, forKey: cHistoryKey)
                }
                if let data = try? encoder.encode(activeRecent) {
                    defaults.set(data, forKey: cRecentKey)
                }
            } catch {
                // Silently fail-safe
            }
        }

        if shouldPersistAsync {
            pendingSaveTask = Task.detached(priority: .utility) {
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard !Task.isCancelled else { return }
                writeAll(to: UserDefaults.standard)
            }
        } else {
            writeAll(to: userDefaults)
        }
    }

    @discardableResult
    public func restoreFromStorage() -> Bool {
        guard isPersistenceEnabled else { return false }
        if let modeRaw = userDefaults.string(forKey: modeStorageKey),
           let mode = PlaybackMode(rawValue: modeRaw) {
            self.playbackMode = mode
        }
        if let dualPref = userDefaults.object(forKey: "dualPlaylistMode") as? Bool {
            self.isDualPlaylistMode = dualPref
        }

        // Custom test keys handling: if non-default storage keys were provided
        if itemsStorageKey != Self.defaultItemsStorageKey {
            guard let data = userDefaults.data(forKey: itemsStorageKey) else { return false }
            do {
                let decoded = try JSONDecoder().decode([PlaylistItem].self, from: data)
                self.items = decoded
                if decoded.isEmpty {
                    self.currentIndex = -1
                } else {
                    let savedIndex = userDefaults.integer(forKey: indexStorageKey)
                    self.currentIndex = max(0, min(decoded.count - 1, savedIndex))
                }
                if let cur = currentItem {
                    self.playbackCategory = Self.category(for: cur.url)
                    self.activeCategory = self.playbackCategory
                } else if !decoded.isEmpty {
                    self.playbackCategory = Self.category(for: decoded[0].url)
                    self.activeCategory = self.playbackCategory
                }
                self.currentPlayHistory = decodedIndices(forKey: customPlayHistoryStorageKey, in: decoded) ?? []
                self.currentRecentTrackKeys = decodedStrings(forKey: customRecentKeysStorageKey) ?? []
                if currentRecentTrackKeys.isEmpty, currentIndex >= 0, currentIndex < decoded.count {
                    recordRecentTrack(path: decoded[currentIndex].path)
                }
                if let restoredQueue = decodedIndices(forKey: customShuffleQueueStorageKey, in: decoded) {
                    self.currentShuffleQueue = restoredQueue.filter { $0 != currentIndex }
                }
                if playbackMode == .shuffle {
                    ensureShuffleCandidate()
                }
                return true
            } catch {
                return false
            }
        }

        // Normal dual-track persistence
        var restoredAny = false

        if let pCatRaw = userDefaults.string(forKey: "com.silkplayer.playlist.playbackCategory"),
           let pCat = MediaCategory(rawValue: pCatRaw) {
            self.playbackCategory = pCat
        } else if let catRaw = userDefaults.string(forKey: Self.defaultCategoryStorageKey),
                  let cat = MediaCategory(rawValue: catRaw) {
            self.playbackCategory = cat
        }

        if let catRaw = userDefaults.string(forKey: Self.defaultCategoryStorageKey),
           let cat = MediaCategory(rawValue: catRaw) {
            self.activeCategory = cat
        }

        if let vData = userDefaults.data(forKey: Self.defaultVideoItemsStorageKey),
           let vDecoded = try? JSONDecoder().decode([PlaylistItem].self, from: vData) {
            self.videoItems = vDecoded
            self.videoCurrentIndex = vDecoded.isEmpty ? -1 : max(0, min(vDecoded.count - 1, userDefaults.integer(forKey: Self.defaultVideoIndexStorageKey)))
            self.videoPlayHistory = decodedIndices(forKey: Self.defaultVideoPlayHistoryKey, in: vDecoded) ?? []
            self.videoRecentTrackKeys = decodedStrings(forKey: Self.defaultVideoRecentKeysStorageKey) ?? []
            if videoRecentTrackKeys.isEmpty, videoCurrentIndex >= 0, videoCurrentIndex < vDecoded.count {
                recordRecentTrack(path: vDecoded[videoCurrentIndex].path, in: &videoRecentTrackKeys)
            }
            if let vQueue = decodedIndices(forKey: Self.defaultVideoShuffleQueueKey, in: vDecoded) {
                self.videoShuffleQueue = vQueue.filter { $0 != videoCurrentIndex }
            }
            restoredAny = true
        }

        if let aData = userDefaults.data(forKey: Self.defaultAudioItemsStorageKey),
           let aDecoded = try? JSONDecoder().decode([PlaylistItem].self, from: aData) {
            self.audioItems = aDecoded
            self.audioCurrentIndex = aDecoded.isEmpty ? -1 : max(0, min(aDecoded.count - 1, userDefaults.integer(forKey: Self.defaultAudioIndexStorageKey)))
            self.audioPlayHistory = decodedIndices(forKey: Self.defaultAudioPlayHistoryKey, in: aDecoded) ?? []
            self.audioRecentTrackKeys = decodedStrings(forKey: Self.defaultAudioRecentKeysStorageKey) ?? []
            if audioRecentTrackKeys.isEmpty, audioCurrentIndex >= 0, audioCurrentIndex < aDecoded.count {
                recordRecentTrack(path: aDecoded[audioCurrentIndex].path, in: &audioRecentTrackKeys)
            }
            if let aQueue = decodedIndices(forKey: Self.defaultAudioShuffleQueueKey, in: aDecoded) {
                self.audioShuffleQueue = aQueue.filter { $0 != audioCurrentIndex }
            }
            restoredAny = true
        }

        // Legacy migration fallback from defaultItemsStorageKey
        if !restoredAny, let legacyData = userDefaults.data(forKey: itemsStorageKey) {
            if let decoded = try? JSONDecoder().decode([PlaylistItem].self, from: legacyData) {
                var vList: [PlaylistItem] = []
                var aList: [PlaylistItem] = []
                for it in decoded {
                    if category(for: it.url) == .audio {
                        aList.append(it)
                    } else {
                        vList.append(it)
                    }
                }
                self.videoItems = vList
                self.audioItems = aList
                let savedIndex = userDefaults.integer(forKey: indexStorageKey)
                if !vList.isEmpty {
                    self.activeCategory = .video
                    self.videoCurrentIndex = max(0, min(vList.count - 1, savedIndex))
                    self.audioCurrentIndex = aList.isEmpty ? -1 : 0
                } else if !aList.isEmpty {
                    self.activeCategory = .audio
                    self.audioCurrentIndex = max(0, min(aList.count - 1, savedIndex))
                    self.videoCurrentIndex = -1
                } else {
                    self.videoCurrentIndex = -1
                    self.audioCurrentIndex = -1
                }
                restoredAny = true
            }
        }

        if playbackCategory == .video && videoItems.isEmpty && !audioItems.isEmpty {
            playbackCategory = .audio
        } else if playbackCategory == .audio && audioItems.isEmpty && !videoItems.isEmpty {
            playbackCategory = .video
        }

        syncUnifiedItems()
        syncUnifiedCurrentIndex()
        if !isDualPlaylistMode {
            // Preserve custom unified order when saved items match the restored video+audio set
            if let uData = userDefaults.data(forKey: itemsStorageKey),
               let uDecoded = try? JSONDecoder().decode([PlaylistItem].self, from: uData),
               uDecoded.count == unifiedItems.count,
               Set(uDecoded.map(\.id)) == Set(unifiedItems.map(\.id)) {
                let activeID: UUID? = (unifiedCurrentIndex >= 0 && unifiedCurrentIndex < unifiedItems.count)
                    ? unifiedItems[unifiedCurrentIndex].id
                    : nil
                self.unifiedItems = uDecoded
                if let activeID, let idx = uDecoded.firstIndex(where: { $0.id == activeID }) {
                    self.unifiedCurrentIndex = idx
                }
            }
            self.unifiedPlayHistory = decodedIndices(forKey: customPlayHistoryStorageKey, in: unifiedItems) ?? []
            self.unifiedRecentTrackKeys = decodedStrings(forKey: customRecentKeysStorageKey) ?? []
            if unifiedRecentTrackKeys.isEmpty, unifiedCurrentIndex >= 0, unifiedCurrentIndex < unifiedItems.count {
                recordRecentTrack(path: unifiedItems[unifiedCurrentIndex].path, in: &unifiedRecentTrackKeys)
            }
            if let uQueue = decodedIndices(forKey: customShuffleQueueStorageKey, in: unifiedItems) {
                self.unifiedShuffleQueue = uQueue.filter { $0 != unifiedCurrentIndex }
            }
        }
        if playbackMode == .shuffle {
            ensureShuffleCandidate()
        }
        return restoredAny
    }

    public func clearStorage() {
        userDefaults.removeObject(forKey: itemsStorageKey)
        userDefaults.removeObject(forKey: indexStorageKey)
        userDefaults.removeObject(forKey: modeStorageKey)
        userDefaults.removeObject(forKey: Self.defaultCategoryStorageKey)
        userDefaults.removeObject(forKey: Self.defaultVideoItemsStorageKey)
        userDefaults.removeObject(forKey: Self.defaultAudioItemsStorageKey)
        userDefaults.removeObject(forKey: Self.defaultVideoIndexStorageKey)
        userDefaults.removeObject(forKey: Self.defaultAudioIndexStorageKey)
        userDefaults.removeObject(forKey: Self.defaultVideoShuffleQueueKey)
        userDefaults.removeObject(forKey: Self.defaultAudioShuffleQueueKey)
        userDefaults.removeObject(forKey: Self.defaultVideoPlayHistoryKey)
        userDefaults.removeObject(forKey: Self.defaultAudioPlayHistoryKey)
        userDefaults.removeObject(forKey: Self.defaultVideoRecentKeysStorageKey)
        userDefaults.removeObject(forKey: Self.defaultAudioRecentKeysStorageKey)
        userDefaults.removeObject(forKey: customShuffleQueueStorageKey)
        userDefaults.removeObject(forKey: customPlayHistoryStorageKey)
        userDefaults.removeObject(forKey: customRecentKeysStorageKey)
    }

    // MARK: - Asynchronous Missing Duration Probing
    private var durationProbeTask: Task<Void, Never>? = nil

    /// Updates the duration for any playlist item matching the specified path.
    public func updateDuration(forPath path: String, duration: Double) {
        guard duration > 0 else { return }
        var changed = false
        for i in 0..<videoItems.count {
            if videoItems[i].path == path && videoItems[i].duration <= 0 {
                videoItems[i].duration = duration
                changed = true
            }
        }
        for i in 0..<audioItems.count {
            if audioItems[i].path == path && audioItems[i].duration <= 0 {
                audioItems[i].duration = duration
                changed = true
            }
        }
        if changed {
            syncUnifiedItems()
        }
    }

    /// Asynchronously probes file durations in the background for items missing duration info.
    public func probeMissingDurations() {
        let missing = items.filter { $0.duration <= 0.0 }
        guard !missing.isEmpty else { return }

        durationProbeTask?.cancel()
        durationProbeTask = Task.detached(priority: .utility) { [weak self] in
            for item in missing {
                guard !Task.isCancelled else { break }
                let dur = await MediaDurationProbe.probeDuration(at: item.path)
                guard dur > 0, !Task.isCancelled else { continue }
                await MainActor.run { [weak self] in
                    self?.updateDuration(forPath: item.path, duration: dur)
                }
            }
        }
    }
}
