import Foundation
import SilkCoreKit

public struct PlaylistItem: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public let path: String
    public let title: String
    public var duration: Double
    public let mediaItemId: UUID?

    public var url: URL {
        if path.contains("://"), let remote = URL(string: path) {
            return remote
        }
        return URL(fileURLWithPath: path)
    }

    public init(
        id: UUID = UUID(),
        path: String,
        title: String,
        duration: Double = 0.0,
        mediaItemId: UUID? = nil
    ) {
        self.id = id
        self.path = path
        self.title = title
        self.duration = duration
        self.mediaItemId = mediaItemId
    }

    public init(from mediaItem: MediaItem) {
        self.id = mediaItem.id
        self.path = mediaItem.path
        self.title = mediaItem.title
        self.duration = mediaItem.duration
        self.mediaItemId = mediaItem.id
    }
}

extension PlaylistItem: SilkAudioTrackItem {}

public enum PlaybackMode: String, CaseIterable, Codable, Sendable {
    case sequential = "sequential"
    case listLoop = "listLoop"
    case singleLoop = "singleLoop"
    case shuffle = "shuffle"

    public var iconName: String {
        switch self {
        case .sequential: return "repeat"
        case .listLoop: return "repeat"
        case .singleLoop: return "repeat.1"
        case .shuffle: return "shuffle"
        }
    }

    public var next: PlaybackMode {
        switch self {
        case .sequential: return .listLoop
        case .listLoop: return .singleLoop
        case .singleLoop: return .shuffle
        case .shuffle: return .sequential
        }
    }

    public var title: String {
        switch self {
        case .sequential: return L10n.localized("silk.app.ui.sequential", defaultValue: "Sequential")
        case .listLoop: return L10n.localized("silk.app.ui.list_loop", defaultValue: "List Loop")
        case .singleLoop: return L10n.localized("silk.app.ui.single_loop", defaultValue: "Single Loop")
        case .shuffle: return L10n.localized("silk.app.ui.shuffle", defaultValue: "Shuffle")
        }
    }
}

public enum PlaylistSortOrder: String, CaseIterable, Codable, Sendable {
    case manual = "manual"
    case title = "title"
    case artist = "artist"
    case album = "album"
    case duration = "duration"
    case format = "format"
    case dateModified = "dateModified"

    public var title: String {
        switch self {
        case .manual: return L10n.localized("silk.app.ui.custom_order", defaultValue: "Custom Order")
        case .title: return L10n.localized("silk.app.ui.title_2", defaultValue: "Title")
        case .artist: return L10n.localized("silk.app.ui.artist", defaultValue: "Artist")
        case .album: return L10n.localized("silk.app.ui.album", defaultValue: "Album")
        case .duration: return L10n.localized("silk.app.ui.duration", defaultValue: "Duration")
        case .format: return L10n.localized("silk.app.ui.format", defaultValue: "Format")
        case .dateModified: return L10n.localized("silk.app.ui.date_modified", defaultValue: "Date Modified")
        }
    }
}

public enum SortDirection: String, Codable, Sendable {
    case ascending = "ascending"
    case descending = "descending"

    public var toggled: SortDirection {
        self == .ascending ? .descending : .ascending
    }
}
