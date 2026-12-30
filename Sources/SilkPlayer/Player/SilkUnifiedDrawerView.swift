import SwiftUI
import AppKit
import UniformTypeIdentifiers
import SilkCoreKit

/// Dedicated Pure Playlist Sidebar Drawer for SilkPlayer.
/// Focused entirely on playlist duties: drag-and-drop, playback queue management,
/// track switching, and local/SMB file actions.
@MainActor
public struct SilkPlaylistDrawerView: View {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    private var settings = AppSettings.shared
    @ObservedObject var player: PlayerCore
    @ObservedObject private var epgService = SilkLiveEPGService.shared
    var playlist: PlaylistManager
    public var drawerWidth: CGFloat
    public var onSelectPlaylistItem: (PlaylistItem) -> Void
    public var onClose: () -> Void

    @AppStorage(SilkLibraryTheme.userDefaultsKey) var selectedThemeRaw: String = SilkLibraryTheme.shenghui.rawValue

    var theme: SilkLibraryTheme {
        SilkLibraryTheme(rawValue: selectedThemeRaw) ?? .shenghui
    }

    var isLight: Bool {
        theme.isLight
    }

    @State private var hoveredIndex: Int? = nil
    @State var draggedItemID: UUID? = nil
    @State var dropTarget: PlaylistDropTarget? = nil
    @State private var rowHeights: [UUID: CGFloat] = [:]
    @State private var isFooterClearHovered: Bool = false
    @State private var isDrawerDropTargeted: Bool = false
    @State private var isAwaitingClearConfirm: Bool = false
    @State private var clearConfirmResetTask: Task<Void, Never>? = nil
    @State private var isSearchExpanded: Bool = false
    @State private var searchText: String = ""
    @State private var selectedLiveGroup: String = "__all__"
    @FocusState private var isSearchFocused: Bool

    private var isLiveChannelDrawerActive: Bool {
        player.isLiveStream && (!player.liveChannelsContext.isEmpty || player.currentLiveChannel != nil)
    }

    private var liveContextChannels: [SilkLiveChannel] {
        if !player.liveChannelsContext.isEmpty {
            return player.liveChannelsContext
        }
        if let current = player.currentLiveChannel {
            return [current]
        }
        return []
    }

    private var availableLiveGroups: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for ch in liveContextChannels {
            let group = ch.groupName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !group.isEmpty, !seen.contains(group) else { continue }
            seen.insert(group)
            result.append(group)
        }
        return result
    }

    public static func filterLiveChannels(
        _ channels: [SilkLiveChannel],
        group: String,
        query: String
    ) -> [SilkLiveChannel] {
        let base: [SilkLiveChannel]
        if group == "__all__" || group.isEmpty {
            base = channels
        } else {
            base = channels.filter { $0.groupName == group }
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else {
            return base
        }
        return base.filter { ch in
            let nameLower = ch.name.lowercased()
            if nameLower.contains(trimmed) { return true }
            if ch.groupName.lowercased().contains(trimmed) { return true }
            if ch.pinyinTokens.lowercased().contains(trimmed) { return true }
            let tokens = SilkPinyinMatcher.pinyinTokens(for: ch.name)
            return tokens.contains(trimmed)
        }
    }

    private var filteredLiveChannels: [SilkLiveChannel] {
        let activeGroup = (selectedLiveGroup == "__all__" || !availableLiveGroups.contains(selectedLiveGroup))
            ? "__all__"
            : selectedLiveGroup
        return Self.filterLiveChannels(
            liveContextChannels,
            group: activeGroup,
            query: isSearchExpanded ? searchText : ""
        )
    }

    public init(
        player: PlayerCore,
        playlist: PlaylistManager,
        drawerWidth: CGFloat = 240,
        onSelectPlaylistItem: @escaping (PlaylistItem) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.player = player
        self.playlist = playlist
        self.drawerWidth = drawerWidth
        self.onSelectPlaylistItem = onSelectPlaylistItem
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 0) {
            if isLiveChannelDrawerActive {
                liveHeaderBar
                Divider()
                    .opacity(isLight ? 0.35 : 0.18)
                liveChannelScrollView
                liveFooterToolbar
            } else {
                // Pure Header Bar: Clean Centered Title + Count Badge
                headerBar

                Divider()
                    .opacity(isLight ? 0.35 : 0.18)

                // Playlist Body
                if playlist.isEmpty {
                    emptyPlaylistPlaceholder
                } else {
                    playlistScrollView
                }

                // Playlist Footer Toolbar
                playlistFooterToolbar
            }
        }
        .frame(width: drawerWidth)
        .frame(maxHeight: .infinity)
        .background(
            ZStack {
                if isLight {
                    theme.backgroundBase.opacity(0.96)
                    VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                    Rectangle().fill(.ultraThinMaterial)
                } else {
                    Color.black.opacity(0.76)
                    VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                    Rectangle().fill(.ultraThinMaterial)
                }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isLight
                        ? AnyShapeStyle(theme.borderColor.opacity(0.85))
                        : AnyShapeStyle(LinearGradient(
                            colors: [
                                Color.white.opacity(0.32),
                                Color.white.opacity(0.12),
                                Color.white.opacity(0.06),
                                Color.white.opacity(0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )),
                    lineWidth: 0.8
                )
        )
        .shadow(color: isLight ? Color.black.opacity(0.12) : Color.black.opacity(0.45), radius: 24, x: -6, y: 4)
        .shadow(color: isLight ? Color.black.opacity(0.06) : Color.black.opacity(0.20), radius: 6, x: -2, y: 2)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard !isLiveChannelDrawerActive else { return false }
            return handleDrop(providers: providers)
        }
    }

    // MARK: - Header Bar
    private var headerBar: some View {
        Group {
            if settings.dualPlaylistMode {
                HStack(alignment: .center, spacing: 4) {
                    categoryTab(for: .video, count: playlist.videoCount)
                    categoryTab(for: .audio, count: playlist.audioCount)
                }
            } else {
                HStack(alignment: .center, spacing: 6) {
                    SilkGlassSystemIcon("list.bullet", size: 13.5, tint: isLight ? theme.secondaryText : .white.opacity(0.70))
                    Text(L10n.localized("silk.app.ui.playlist", defaultValue: "Playlist"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(isLight ? theme.primaryText : .white.opacity(0.90))
                    if playlist.count > 0 {
                        Text("\(playlist.count)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundColor(isLight ? theme.accentColor : .cyan)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(isLight ? theme.accentColor.opacity(0.18) : Color.cyan.opacity(0.18)))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 28)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func categoryTab(for category: MediaCategory, count: Int) -> some View {
        let isSelected = playlist.activeCategory == category
        return Button {
            withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                playlist.switchCategory(category)
            }
        } label: {
            HStack(spacing: 5) {
                SilkGlassSystemIcon(category.iconName, size: 13.5, tint: isSelected ? (isLight ? theme.primaryText : .white) : (isLight ? theme.secondaryText : .white.opacity(0.68)))
                Text(category.title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(isSelected ? (isLight ? theme.accentColor : .cyan) : (isLight ? theme.secondaryText.opacity(0.7) : .white.opacity(0.40)))
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(isSelected ? (isLight ? theme.accentColor.opacity(0.18) : Color.cyan.opacity(0.20)) : (isLight ? theme.pillSurface : Color.white.opacity(0.08))))
                }
            }
            .foregroundColor(isSelected ? (isLight ? theme.accentColor : .cyan) : (isLight ? theme.secondaryText : .white.opacity(0.65)))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? (isLight ? theme.pillSurface : Color.white.opacity(0.12)) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
    }

    // MARK: - Empty Placeholder
    private var emptyPlaylistPlaceholder: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 8)
            ZStack {
                Circle()
                    .fill(isLight ? theme.pillSurface : Color.white.opacity(0.05))
                    .frame(width: 52, height: 52)
                SilkGlassSystemIcon(settings.dualPlaylistMode ? (playlist.activeCategory == .video ? "film.stack" : "music.note.list") : "list.bullet.rectangle", size: 24.5, tint: isLight ? theme.secondaryText.opacity(0.60) : .white.opacity(0.35))
            }
            Text(settings.dualPlaylistMode ? (playlist.activeCategory == .video ? L10n.localized("silk.app.ui.video_playlist_empty", defaultValue: "Video Playlist Empty") : L10n.localized("silk.app.ui.music_playlist_empty", defaultValue: "Music Playlist Empty")) : L10n.localized("silk.app.ui.playlist_is_empty", defaultValue: "Playlist is Empty"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(isLight ? theme.primaryText : .white.opacity(0.75))
            Text(settings.dualPlaylistMode ? (playlist.activeCategory == .video ? L10n.localized("silk.app.ui.drop_video_files_or_folders_here_to_add", defaultValue: "Drop video files or folders here to add") : L10n.localized("silk.app.ui.drop_audio_files_or_folders_here_to_add", defaultValue: "Drop audio files or folders here to add")) : L10n.localized("silk.app.ui.drop_media_files_or_folders_here_to_add", defaultValue: "Drop media files or folders here to add"))
                .font(.system(size: 11))
                .foregroundColor(isLight ? theme.secondaryText : .white.opacity(0.40))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)

            Spacer(minLength: 8)
        }
        .frame(minHeight: 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Filtered Playlist Items & Pinyin Matcher
    private var filteredItems: [(index: Int, item: PlaylistItem)] {
        let enumerated = Array(playlist.items.enumerated().map { ($0.offset, $0.element) })
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard isSearchExpanded, !query.isEmpty else {
            return enumerated
        }
        return enumerated.filter { _, item in
            matchPlaylistItem(item, query: query)
        }
    }

    private func matchPlaylistItem(_ item: PlaylistItem, query: String) -> Bool {
        let titleLower = item.title.lowercased()
        if titleLower.contains(query) { return true }
        let fileNameLower = (item.path as NSString).lastPathComponent.lowercased()
        if fileNameLower.contains(query) { return true }

        let tokens = SilkPinyinMatcher.pinyinTokens(for: item.title)
        if tokens.contains(query) { return true }

        let queryParts = query.split(separator: " ").map(String.init)
        if queryParts.count > 1 {
            let matchesAll = queryParts.allSatisfy { part in
                titleLower.contains(part) || fileNameLower.contains(part) || tokens.contains(part)
            }
            if matchesAll { return true }
        }
        return false
    }

    private var isPlaylistReorderingEnabled: Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isFiltered = isSearchExpanded && !query.isEmpty
        return !isLiveChannelDrawerActive && !isFiltered && playlist.count > 1
    }

    // MARK: - Playlist Scroll View
    private var playlistScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                let itemsToDisplay = filteredItems
                let canReorder = isPlaylistReorderingEnabled
                if itemsToDisplay.isEmpty && !searchText.isEmpty {
                    VStack(spacing: 8) {
                        Spacer(minLength: 24)
                        SilkGlassSystemIcon("magnifyingglass", size: 22.5, tint: isLight ? theme.secondaryText.opacity(0.60) : .white.opacity(0.35))
                        Text(L10n.localized("silk.app.ui.no_matching_items", defaultValue: "No matching items"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(isLight ? theme.secondaryText : .white.opacity(0.60))
                        Spacer(minLength: 24)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(itemsToDisplay, id: \.item.id) { index, item in
                            let lastPlayedPath = UserDefaults.standard.string(forKey: "lastPlayedFilePath")
                            let isCurrentRow = (item.path == player.currentFilePath) || (player.currentFilePath == nil && index == playlist.currentIndex)
                            let isLastPlayedRow = !isCurrentRow && (lastPlayedPath == item.path)
                            let targetEdge: PlaylistDropEdge? = (dropTarget?.itemID == item.id) ? dropTarget?.edge : nil
                            let rowView = PlaylistItemRowView(
                                index: index,
                                item: item,
                                isCurrent: isCurrentRow,
                                isLastPlayed: isLastPlayedRow,
                                isPlaying: player.isPlaying && (item.path == player.currentFilePath),
                                isHovered: hoveredIndex == index,
                                dropIndicatorEdge: targetEdge,
                                theme: theme,
                                onSelect: {
                                    onSelectPlaylistItem(item)
                                },
                                onReveal: {
                                    let url = URL(fileURLWithPath: item.path)
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                },
                                onDelete: {
                                    withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                        playlist.removeItem(at: index)
                                    }
                                },
                                onHoverChange: { isInside in
                                    hoveredIndex = isInside ? index : nil
                                }
                            )
                            .background(
                                GeometryReader { geo in
                                    Color.clear
                                        .onAppear { rowHeights[item.id] = geo.size.height }
                                        .onChange(of: geo.size.height) { _, newHeight in
                                            rowHeights[item.id] = newHeight
                                        }
                                }
                            )
                            .id(item.id)

                            if canReorder {
                                rowView
                                    .onDrag {
                                        draggedItemID = item.id
                                        dropTarget = nil
                                        return NSItemProvider(object: item.id.uuidString as NSString)
                                    }
                                    .onDrop(
                                        of: [.plainText],
                                        delegate: PlaylistRowDropDelegate(
                                            targetItemID: item.id,
                                            targetIndex: index,
                                            rowHeight: rowHeights[item.id] ?? 42,
                                            playlist: playlist,
                                            draggedItemID: $draggedItemID,
                                            dropTarget: $dropTarget,
                                            reduceMotion: reduceMotion
                                        )
                                    )
                            } else {
                                rowView
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                }
            }
            .onAppear {
                if let current = playlist.currentItem {
                    proxy.scrollTo(current.id, anchor: .center)
                }
            }
            .onChange(of: playlist.currentIndex) { _, newIndex in
                if newIndex >= 0 && newIndex < playlist.items.count {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(playlist.items[newIndex].id, anchor: .center)
                    }
                }
            }
        }
    }

    // MARK: - Footer Toolbar
    private var playlistFooterToolbar: some View {
        VStack(spacing: 0) {
            Divider().opacity(isLight ? 0.30 : 0.15)
            if isSearchExpanded {
                HStack(spacing: 6) {
                    SilkGlassSystemIcon("magnifyingglass", size: 13, tint: isLight ? theme.secondaryText : .white.opacity(0.60))
                    TextField(L10n.localized("silk.app.ui.search_playlist_or_initials", defaultValue: "Search playlist or initials..."), text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundColor(isLight ? theme.primaryText : .white)
                        .focused($isSearchFocused)
                        .onExitCommand {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                if !searchText.isEmpty {
                                    searchText = ""
                                } else {
                                    isSearchExpanded = false
                                    isSearchFocused = false
                                }
                            }
                        }
                    if !searchText.isEmpty {
                        Button(action: {
                            searchText = ""
                        }) {
                            SilkGlassSystemIcon("xmark.circle.fill", size: 13, tint: isLight ? theme.secondaryText : .white.opacity(0.55))
                                .frame(width: 20, height: 20)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    Button(action: {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            searchText = ""
                            isSearchExpanded = false
                            isSearchFocused = false
                        }
                    }) {
                        SilkGlassSystemIcon("chevron.right.circle.fill", size: 14.5, tint: isLight ? theme.secondaryText : .white.opacity(0.65))
                            .frame(width: 20, height: 20)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.localized("silk.app.ui.close_search_esc", defaultValue: "Close search (Esc)"))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(isLight ? theme.pillSurface : Color.white.opacity(0.08)))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            } else {
                HStack(spacing: 6) {
                    Button(action: {
                        addMediaViaPicker()
                    }) {
                        HStack(spacing: 3.5) {
                            SilkGlassSystemIcon("plus", size: 12.5, tint: isLight ? theme.primaryText : .white.opacity(0.88))
                            Text(L10n.localized("silk.app.ui.add_media", defaultValue: "Add Media..."))
                                .font(.system(size: 10.5, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundColor(isLight ? theme.primaryText : .white.opacity(0.85))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4.5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(isLight ? theme.pillSurface : Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .focusEffectDisabled()
                    .help(L10n.localized("silk.app.ui.add_media", defaultValue: "Add Media..."))

                    Spacer(minLength: 4)

                    // PROPOSAL-022: Quick search trigger button with ⌘F
                    Button(action: {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            isSearchExpanded = true
                            isSearchFocused = true
                        }
                    }) {
                        SilkGlassSystemIcon("magnifyingglass", size: 13, tint: isLight ? theme.secondaryText : .white.opacity(0.70))
                            .frame(width: 24, height: 24)
                            .background(RoundedRectangle(cornerRadius: 6).fill(isLight ? theme.pillSurface : Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .focusEffectDisabled()
                    .keyboardShortcut("f", modifiers: .command)
                    .help(L10n.localized("silk.app.ui.search_playlist_f", defaultValue: "Search playlist (⌘F)"))

                    if !playlist.isEmpty {
                        Button(action: {
                            if isAwaitingClearConfirm {
                                clearConfirmResetTask?.cancel()
                                clearConfirmResetTask = nil
                                isAwaitingClearConfirm = false
                                withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                    playlist.clear()
                                }
                            } else {
                                isAwaitingClearConfirm = true
                                clearConfirmResetTask?.cancel()
                                clearConfirmResetTask = Task { @MainActor in
                                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                                    guard !Task.isCancelled else { return }
                                    withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
                                        isAwaitingClearConfirm = false
                                    }
                                }
                            }
                        }) {
                            HStack(spacing: 3.5) {
                                SilkGlassSystemIcon(isAwaitingClearConfirm ? "exclamationmark.triangle.fill" : "trash", size: 12, tint: isAwaitingClearConfirm ? .red : (isLight ? theme.secondaryText : .white.opacity(0.75)))
                                Text(isAwaitingClearConfirm ? L10n.localized("silk.app.ui.confirm_clear", defaultValue: "Confirm Clear") : L10n.clearAll)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .minimumScaleFactor(0.85)
                            }
                            .foregroundColor(isAwaitingClearConfirm ? Color(nsColor: .systemRed) : (isFooterClearHovered ? Color(nsColor: .systemRed) : (isLight ? theme.secondaryText : .white.opacity(0.65))))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(isAwaitingClearConfirm ? Color.red.opacity(0.24) : (isFooterClearHovered ? Color.red.opacity(0.14) : (isLight ? theme.pillSurface : Color.white.opacity(0.06))))
                            )
                        }
                        .buttonStyle(.plain)
                        .focusable(false)
                        .focusEffectDisabled()
                        .onHover { isFooterClearHovered = $0 }
                        .help(isAwaitingClearConfirm ? L10n.localized("silk.app.ui.click_again_to_confirm_clearing_playlist", defaultValue: "Click again to confirm clearing playlist") : L10n.localized("silk.app.ui.clear_all_empty_playlist", defaultValue: "Clear All (Empty Playlist)"))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
    }

    // MARK: - Live Channel Switcher Drawer Mode (M4 Reuse)
    private var liveHeaderBar: some View {
        VStack(spacing: 6) {
            HStack(alignment: .center, spacing: 6) {
                Circle()
                    .fill(Color(red: 0.94, green: 0.25, blue: 0.25))
                    .frame(width: 7, height: 7)
                Text(L10n.localized("silk.app.ui.live_channels", defaultValue: "Live Channels"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(isLight ? theme.primaryText : .white.opacity(0.92))
                Text("\(liveContextChannels.count)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(isLight ? theme.accentColor : .cyan)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(isLight ? theme.accentColor.opacity(0.18) : Color.cyan.opacity(0.18)))
                Spacer()
                Button(action: onClose) {
                    SilkGlassSystemIcon("xmark", size: 11.5, tint: isLight ? theme.secondaryText : .white.opacity(0.65))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(isLight ? theme.pillSurface : Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
            .frame(minHeight: 26)

            if availableLiveGroups.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        liveGroupPill(title: L10n.localized("silk.app.ui.all", defaultValue: "All"), value: "__all__")
                        ForEach(availableLiveGroups, id: \.self) { group in
                            liveGroupPill(title: group, value: group)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func liveGroupPill(title: String, value: String) -> some View {
        let isSelected = selectedLiveGroup == value || (value == "__all__" && !availableLiveGroups.contains(selectedLiveGroup))
        return Button {
            selectedLiveGroup = value
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                .foregroundColor(isSelected ? (isLight ? theme.accentColor : .cyan) : (isLight ? theme.secondaryText : .white.opacity(0.68)))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    Capsule()
                        .fill(isSelected ? (isLight ? theme.accentColor.opacity(0.18) : Color.cyan.opacity(0.18)) : (isLight ? theme.pillSurface : Color.white.opacity(0.07)))
                )
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .focusable(false)
    }

    private var liveChannelScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                let channels = filteredLiveChannels
                if channels.isEmpty {
                    VStack(spacing: 8) {
                        Spacer(minLength: 28)
                        SilkGlassSystemIcon("tv", size: 22.5, tint: isLight ? theme.secondaryText.opacity(0.60) : .white.opacity(0.35))
                        Text(isSearchExpanded && !searchText.isEmpty ? L10n.localized("silk.app.ui.no_matching_channels", defaultValue: "No matching channels") : L10n.localized("silk.app.ui.no_channels_in_queue", defaultValue: "No channels in queue"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(isLight ? theme.secondaryText : .white.opacity(0.60))
                        Spacer(minLength: 28)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    LazyVStack(spacing: 3) {
                        let _ = epgService.snapshotVersion
                        ForEach(Array(channels.enumerated()), id: \.element.id) { index, channel in
                            let isCurrent = channel.id == player.currentLiveChannel?.id
                            LiveChannelDrawerRowView(
                                channel: channel,
                                isCurrent: isCurrent,
                                isHovered: hoveredIndex == index,
                                theme: theme,
                                epgSnapshot: epgService.snapshot(for: channel),
                                onSelect: {
                                    player.switchLiveChannel(to: channel)
                                },
                                onHoverChange: { isInside in
                                    hoveredIndex = isInside ? index : nil
                                }
                            )
                            .id(channel.id)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                }
            }
            .onAppear {
                if let currentId = player.currentLiveChannel?.id {
                    proxy.scrollTo(currentId, anchor: .center)
                }
            }
            .onChange(of: player.currentLiveChannel?.id) { _, newId in
                if let newId {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        proxy.scrollTo(newId, anchor: .center)
                    }
                }
            }
        }
    }

    private var liveFooterToolbar: some View {
        VStack(spacing: 0) {
            Divider().opacity(isLight ? 0.30 : 0.15)
            if isSearchExpanded {
                HStack(spacing: 6) {
                    SilkGlassSystemIcon("magnifyingglass", size: 13, tint: isLight ? theme.secondaryText : .white.opacity(0.60))
                    TextField(L10n.localized("silk.app.ui.search_channels_or_initials", defaultValue: "Search channels or initials..."), text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundColor(isLight ? theme.primaryText : .white)
                        .focused($isSearchFocused)
                        .onExitCommand {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                if !searchText.isEmpty {
                                    searchText = ""
                                } else {
                                    isSearchExpanded = false
                                    isSearchFocused = false
                                }
                            }
                        }
                    if !searchText.isEmpty {
                        Button(action: { searchText = "" }) {
                            SilkGlassSystemIcon("xmark.circle.fill", size: 13, tint: isLight ? theme.secondaryText : .white.opacity(0.55))
                                .frame(width: 20, height: 20)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    Button(action: {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            searchText = ""
                            isSearchExpanded = false
                            isSearchFocused = false
                        }
                    }) {
                        SilkGlassSystemIcon("chevron.right.circle.fill", size: 14.5, tint: isLight ? theme.secondaryText : .white.opacity(0.65))
                            .frame(width: 20, height: 20)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(isLight ? theme.pillSurface : Color.white.opacity(0.08)))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            } else {
                HStack(spacing: 6) {
                    Button(action: {
                        player.reconnectCurrentStream()
                    }) {
                        HStack(spacing: 3.5) {
                            SilkGlassSystemIcon("arrow.clockwise", size: 12, tint: isLight ? theme.primaryText : .white.opacity(0.88))
                            Text(L10n.localized("silk.app.ui.reconnect_2", defaultValue: "Reconnect"))
                                .font(.system(size: 10.5, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundColor(isLight ? theme.primaryText : .white.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(isLight ? theme.pillSurface : Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .help(L10n.localized("silk.app.ui.reconnect_current_stream_r", defaultValue: "Reconnect current stream (R)"))

                    Spacer(minLength: 4)

                    Text("Cmd+←/→")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(isLight ? theme.secondaryText.opacity(0.75) : .white.opacity(0.45))

                    Button(action: {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            isSearchExpanded = true
                            isSearchFocused = true
                        }
                    }) {
                        SilkGlassSystemIcon("magnifyingglass", size: 13, tint: isLight ? theme.secondaryText : .white.opacity(0.70))
                            .frame(width: 24, height: 24)
                            .background(RoundedRectangle(cornerRadius: 6).fill(isLight ? theme.pillSurface : Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .keyboardShortcut("f", modifiers: .command)
                    .help(L10n.localized("silk.app.ui.search_channels_f", defaultValue: "Search channels (⌘F)"))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
    }

    nonisolated private static func buildPlaylistItems(from paths: [String]) -> [PlaylistItem] {
        paths.map { path in
            let title = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
            let item = MediaItem(path: path, title: title, fileSize: size)
            return PlaylistItem(from: item)
        }
    }

    private func applyImportedMedia(expansion: MediaImportExpansion, newItems: [PlaylistItem]) {
        guard !newItems.isEmpty else { return }
        let wasEmpty = playlist.isEmpty
        let needsAutoPlay = wasEmpty || !player.isLoaded
        playlist.appendItems(
            newItems,
            deduplicatingPaths: expansion.didExpandSeries,
            sortVideoNaturally: expansion.didExpandSeries
        )
        if needsAutoPlay {
            let preferredStdPath = expansion.preferredPlayPath.map {
                URL(fileURLWithPath: $0).standardizedFileURL.path
            }
            let preferredItem = preferredStdPath.flatMap { stdTarget in
                playlist.items.first(where: {
                    URL(fileURLWithPath: $0.path).standardizedFileURL.path == stdTarget
                }) ?? newItems.first(where: {
                    URL(fileURLWithPath: $0.path).standardizedFileURL.path == stdTarget
                })
            }
            let target: PlaylistItem?
            if expansion.didExpandSeries, let preferredItem {
                target = preferredItem
            } else if wasEmpty && playlist.playbackMode == .shuffle {
                target = playlist.currentItem ?? newItems.first
            } else {
                target = preferredItem ?? newItems.first
            }
            if let item = target {
                onSelectPlaylistItem(item)
            }
        }
    }

    private func addMediaViaPicker() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.message = L10n.chooseVideoDialog
        panel.prompt = L10n.localized("silk.app.ui.add", defaultValue: "Add")
        if panel.runModal() == .OK {
            let paths = panel.urls.map(\.path)
            let expansion = PlayerWindowManager.expandImportPaths(paths)
            let newItems = Self.buildPlaylistItems(from: expansion.paths)
            applyImportedMedia(expansion: expansion, newItems: newItems)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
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
            let paths = collectedURLs.map { $0.path }
            guard !paths.isEmpty else { return }

            Task.detached(priority: .userInitiated) {
                let expansion = PlayerWindowManager.expandImportPaths(paths)
                guard !expansion.paths.isEmpty else { return }
                let newItems = Self.buildPlaylistItems(from: expansion.paths)

                await MainActor.run {
                    self.applyImportedMedia(expansion: expansion, newItems: newItems)
                }
            }
        }
        return true
    }
}
