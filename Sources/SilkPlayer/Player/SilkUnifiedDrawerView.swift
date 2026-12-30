import SwiftUI
import AppKit
import UniformTypeIdentifiers
import SilkCoreKit

/// Dedicated Pure Playlist Sidebar Drawer for SilkPlayer.
/// Focused entirely on playlist duties: drag-and-drop, playback queue management,
/// track switching, and local/SMB file actions.
@MainActor
public struct SilkPlaylistDrawerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var settings = AppSettings.shared
    @ObservedObject var player: PlayerCore
    @ObservedObject private var epgService = SilkLiveEPGService.shared
    var playlist: PlaylistManager
    public var drawerWidth: CGFloat
    public var onSelectPlaylistItem: (PlaylistItem) -> Void
    public var onClose: () -> Void

    @AppStorage(SilkLibraryTheme.userDefaultsKey) private var selectedThemeRaw: String = SilkLibraryTheme.shenghui.rawValue

    private var theme: SilkLibraryTheme {
        SilkLibraryTheme(rawValue: selectedThemeRaw) ?? .shenghui
    }

    private var isLight: Bool {
        theme.isLight
    }

    @State private var hoveredIndex: Int? = nil
    @State private var draggedItemID: UUID? = nil
    @State private var dropTarget: PlaylistDropTarget? = nil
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

/// Dedicated Pure Media Inspector Sidebar Drawer for SilkPlayer.
/// Triggered via shortcut `I` or the top inspector button.
@MainActor
public struct SilkMediaInspectorView: View {
    @ObservedObject var player: PlayerCore
    public var availableSize: CGSize
    public var onClose: () -> Void

    @State private var isCloseHovered: Bool = false
    @State private var isCopied: Bool = false
    @State private var isCopyHovered: Bool = false

    public init(
        player: PlayerCore,
        availableSize: CGSize = CGSize(width: 960, height: 540),
        onClose: @escaping () -> Void
    ) {
        self.player = player
        self.availableSize = availableSize
        self.onClose = onClose
    }

    private enum InspectorDisplayTier {
        case full
        case focused
        case minimal
    }

    private var displayTier: InspectorDisplayTier {
        if availableSize.width < 480 || availableSize.height < 310 {
            return .minimal
        } else if availableSize.width < 820 || availableSize.height < 460 {
            return .focused
        }
        return .full
    }

    private var inspectorWidth: CGFloat {
        switch displayTier {
        case .minimal:
            return min(296, max(220, availableSize.width - 16))
        case .focused:
            return max(268, min(336, availableSize.width * 0.50))
        case .full:
            if availableSize.width >= 1280 {
                return min(400, max(356, availableSize.width * 0.24))
            }
            return 356
        }
    }

    private var isCompactViewport: Bool {
        displayTier != .full
    }

    private var maxScrollableContentHeight: CGFloat {
        max(56, availableSize.height - (isCompactViewport ? 82 : 96))
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header Bar
            HStack(spacing: 8) {
                SilkGlassIcon(.infoInspector, size: 15, tint: .cyan.opacity(0.92))

                Text(L10n.mediaInspectorTitle)
                    .font(.system(size: isCompactViewport ? 12.5 : 13.5, weight: .semibold))
                    .foregroundColor(.white.opacity(0.96))

                Spacer()

                // One-click Copy Button
                Button(action: copyMediaInfo) {
                    HStack(spacing: 4.5) {
                        SilkGlassSystemIcon(isCopied ? "checkmark" : "doc.on.doc", size: 11.5, tint: isCopied ? .green : .white.opacity(0.86))
                        Text(isCopied ? L10n.copied : L10n.copyInfo)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(isCopied ? .green : .white.opacity(0.84))
                    }
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule().fill(isCopied ? Color.green.opacity(0.18) : (isCopyHovered ? Color.white.opacity(0.16) : Color.white.opacity(0.08)))
                    )
                    .overlay(
                        Capsule().strokeBorder(isCopied ? Color.green.opacity(0.35) : Color.white.opacity(0.14), lineWidth: 0.6)
                    )
                }
                .buttonStyle(.plain)
                .onHover { isCopyHovered = $0 }
                .help(L10n.localized("silk.app.ui.copy_media_specifications_to_clipboard", defaultValue: "Copy media specifications to clipboard"))

                Button(action: onClose) {
                    SilkGlassIcon(.closeMark, size: 12, tint: isCloseHovered ? .white : .white.opacity(0.72))
                        .frame(width: 22, height: 22)
                        .background(
                            Circle().fill(isCloseHovered ? Color.white.opacity(0.18) : Color.white.opacity(0.07))
                        )
                }
                .buttonStyle(.plain)
                .onHover { isCloseHovered = $0 }
                .help(L10n.localized("silk.app.ui.close_media_properties_esc_i", defaultValue: "Close Media Properties (Esc / I)"))
            }
            .padding(.horizontal, isCompactViewport ? 12 : 16)
            .padding(.top, isCompactViewport ? 10 : 14)
            .padding(.bottom, isCompactViewport ? 8 : 11)

            Divider().opacity(0.14)

            if displayTier == .minimal {
                minimalSummaryBody
            } else {
                Picker("", selection: $player.inspectorSection) {
                    Text(L10n.localized("silk.app.ui.overview", defaultValue: "Overview")).tag(MediaInspectorSection.overview)
                    Text(L10n.localized("silk.app.ui.streams", defaultValue: "Streams")).tag(MediaInspectorSection.streams)
                    Text(L10n.localized("silk.app.ui.stats", defaultValue: "Stats")).tag(MediaInspectorSection.stats)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .padding(.horizontal, isCompactViewport ? 12 : 16)
                .padding(.vertical, isCompactViewport ? 6 : 8)

                Divider().opacity(0.16)

                ViewThatFits(in: .vertical) {
                    activeInspectorBody
                        .fixedSize(horizontal: false, vertical: true)

                    ScrollView(.vertical, showsIndicators: true) {
                        activeInspectorBody
                    }
                    .frame(maxHeight: maxScrollableContentHeight)
                }
            }
        }
        .task {
            player.refreshMediaTelemetry()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { break }
                player.refreshMediaTelemetry()
            }
        }
        .frame(width: inspectorWidth)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                Rectangle().fill(.ultraThinMaterial)
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.44),
                        Color.black.opacity(0.56)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.26),
                            Color.white.opacity(0.10),
                            Color.white.opacity(0.04),
                            Color.white.opacity(0.14)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        )
        .shadow(color: Color.black.opacity(0.38), radius: 28, x: -4, y: 8)
    }

    @ViewBuilder
    private var minimalSummaryBody: some View {
        let resTag = player.videoWidth > 0 ? SilkMediaFormatHelper.resolutionText(width: player.videoWidth, height: player.videoHeight) : "—"
        let codecTag = player.videoCodec.isEmpty ? "—" : player.videoCodec.uppercased()
        let fpsTag = player.videoFps > 0 ? String(format: "%.2f fps", player.videoFps) : nil
        let audioTag = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })?.codec.uppercased()
        let summaryParts = [resTag, codecTag, fpsTag, (audioTag?.isEmpty == false ? audioTag : nil)].compactMap { $0 }

        VStack(alignment: .leading, spacing: 6) {
            Text(summaryParts.joined(separator: " · "))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(.white.opacity(0.92))
                .lineLimit(1)
                .truncationMode(.tail)

            if let path = player.currentFilePath {
                Text(inspectorSourceDisplayName(for: path))
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.58))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var activeInspectorBody: some View {
        switch player.inspectorSection {
        case .overview:
            inspectorCardsStack
        case .streams:
            streamsDetailStack
        case .stats:
            telemetryStatsStack
        }
    }

    @ViewBuilder
    private var streamsDetailStack: some View {
        let isFullDetail = (displayTier == .full)
        let tel = player.mediaTelemetry
        VStack(alignment: .leading, spacing: isFullDetail ? 10 : 8) {
            if !player.isAudioOnly {
                inspectorCard(
                    title: L10n.localized("silk.app.ui.video_stream", defaultValue: "Video Stream"),
                    icon: "film.stack",
                    tag: tel.isHardwareDecoding ? "HW" : "SW",
                    tagColor: tel.isHardwareDecoding ? .green : .orange
                ) {
                    let codecDesc = tel.videoCodecDescription.isEmpty
                        ? (player.videoCodec.isEmpty ? "—" : player.videoCodec.uppercased())
                        : tel.videoCodecDescription
                    inspectorRow(label: L10n.localized("silk.app.ui.codec", defaultValue: "Codec"), value: codecDesc)

                    let decoderText = (tel.videoDecoderMode.isEmpty ? player.hwdecCurrent : tel.videoDecoderMode)
                        .replacingOccurrences(of: " -> ", with: " → ")
                    inspectorRow(
                        label: L10n.localized("silk.app.ui.decoder", defaultValue: "Decoder"),
                        value: decoderText,
                        highlight: tel.isHardwareDecoding ? .green : .orange,
                        singleLine: true
                    )

                    if !tel.videoPixelFormat.isEmpty {
                        inspectorRow(label: L10n.localized("silk.app.ui.pixel_format", defaultValue: "Pixel Format"), value: tel.videoPixelFormat)
                    }

                    if player.videoWidth > 0 {
                        inspectorRow(label: L10n.resolution, value: "\(player.videoWidth) × \(player.videoHeight)")
                    }

                    let exactFps = tel.videoExactFps > 0 ? tel.videoExactFps : player.videoFps
                    if exactFps > 0 {
                        inspectorRow(label: L10n.localized("silk.app.ui.exact_frame_rate", defaultValue: "Exact Frame Rate"), value: String(format: "%.3f fps", exactFps))
                    }

                    if tel.videoBitrateBps > 0 {
                        inspectorRow(label: L10n.localized("silk.app.ui.video_bitrate", defaultValue: "Video Bitrate"), value: SilkMediaFormatHelper.formatBitrate(tel.videoBitrateBps))
                    }

                    let drText = tel.colorDynamicRange.isEmpty
                        ? (player.hdrFormatString.isEmpty ? "SDR" : player.hdrFormatString)
                        : tel.colorDynamicRange
                    inspectorRow(
                        label: L10n.localized("silk.app.ui.dynamic_range", defaultValue: "Dynamic Range"),
                        value: drText,
                        highlight: (player.isDolbyVision || player.isHDRContent) ? .orange : nil
                    )

                    let isDVP5Passthrough = tel.videoDecoderMode.contains("DV P5")
                    if isDVP5Passthrough {
                        inspectorRow(
                            label: L10n.localized("silk.app.ui.color_primaries", defaultValue: "Color Primaries"),
                            value: "Dolby Vision (IPT-PQ-C2)"
                        )
                        inspectorRow(
                            label: L10n.localized("silk.app.ui.transfer_curve", defaultValue: "Transfer Curve"),
                            value: L10n.localized("silk.app.ui.dynamic_metadata_passthrough", defaultValue: "Dynamic Metadata Passthrough")
                        )
                    } else {
                        if !tel.colorPrimaries.isEmpty {
                            inspectorRow(label: L10n.localized("silk.app.ui.color_primaries", defaultValue: "Color Primaries"), value: tel.colorPrimaries)
                        }

                        if !tel.colorTransfer.isEmpty {
                            inspectorRow(label: L10n.localized("silk.app.ui.transfer_curve", defaultValue: "Transfer Curve"), value: tel.colorTransfer)
                        }
                    }

                    if isFullDetail && !tel.colorSpaceName.isEmpty {
                        let isDVP5 = isDVP5Passthrough || tel.colorPrimaries.contains("IPT-PQ-C2")
                        let colorMatrixText: String = (isDVP5 && tel.colorSpaceName.hasPrefix("Auto"))
                            ? tel.colorSpaceName.replacingOccurrences(of: "Auto", with: "IPT-PQ-C2")
                            : tel.colorSpaceName
                        inspectorRow(label: L10n.localized("silk.app.ui.color_matrix", defaultValue: "Color Matrix"), value: colorMatrixText)
                    }
                }
            }

            if !player.audioTracks.isEmpty || !tel.audioCodecDescription.isEmpty {
                let activeAudio = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })
                inspectorCard(
                    title: L10n.localized("silk.app.ui.audio_stream", defaultValue: "Audio Stream"),
                    icon: "hifispeaker.2",
                    tag: tel.audioChannelLayout.isEmpty ? nil : tel.audioChannelLayout,
                    tagColor: .cyan
                ) {
                    let aCodecDesc = tel.audioCodecDescription.isEmpty
                        ? (activeAudio?.codec.isEmpty == false ? activeAudio!.codec.uppercased() : "—")
                        : tel.audioCodecDescription
                    inspectorRow(label: L10n.localized("silk.app.ui.codec", defaultValue: "Codec"), value: aCodecDesc)

                    if !tel.audioOutputDriver.isEmpty {
                        inspectorRow(label: L10n.localized("silk.app.ui.output_driver", defaultValue: "Output Driver"), value: tel.audioOutputDriver, highlight: .green)
                    }

                    if !tel.audioChannelLayout.isEmpty {
                        inspectorRow(label: L10n.localized("silk.app.ui.channel_layout", defaultValue: "Channel Layout"), value: tel.audioChannelLayout)
                    }

                    if !tel.audioSampleFormat.isEmpty {
                        inspectorRow(label: L10n.localized("silk.app.ui.sample_format", defaultValue: "Sample Format"), value: tel.audioSampleFormat)
                    }

                    if tel.audioSampleRateHz > 0 {
                        inspectorRow(label: L10n.localized("silk.app.ui.sample_rate", defaultValue: "Sample Rate"), value: SilkMediaFormatHelper.formatSampleRate(tel.audioSampleRateHz))
                    }

                    if tel.audioBitrateBps > 0 {
                        inspectorRow(label: L10n.localized("silk.app.ui.audio_bitrate", defaultValue: "Audio Bitrate"), value: SilkMediaFormatHelper.formatBitrate(tel.audioBitrateBps))
                    }
                }
            }
        }
        .padding(isFullDetail ? 12 : 10)
    }

    @ViewBuilder
    private var telemetryStatsStack: some View {
        let isFullDetail = (displayTier == .full)
        let tel = player.mediaTelemetry
        VStack(alignment: .leading, spacing: isFullDetail ? 10 : 8) {
            inspectorCard(
                title: L10n.localized("silk.app.ui.playback_telemetry", defaultValue: "Playback Telemetry"),
                icon: "gauge.with.dots.needle.67percent",
                tag: player.isPlaying ? L10n.localized("silk.osd.live_badge", defaultValue: "LIVE") : L10n.localized("silk.osd.paused_badge", defaultValue: "PAUSED"),
                tagColor: player.isPlaying ? .green : .white.opacity(0.6)
            ) {
                let fpsText = (player.isPlaying && !player.isAudioOnly && tel.renderedFps > 0)
                    ? String(format: "%.2f fps", tel.renderedFps)
                    : "—"
                inspectorRow(label: L10n.localized("silk.app.ui.render_fps", defaultValue: "Render FPS"), value: fpsText)

                inspectorRow(
                    label: L10n.localized("silk.app.ui.dropped_frames", defaultValue: "Dropped Frames"),
                    value: "\(tel.droppedFrames)",
                    highlight: tel.droppedFrames > 0 ? .orange : .green
                )

                let pktsLabel = L10n.localizedFormat("silk.app.plural.buffer_packets", defaultFormat: "%lld pkts", tel.bufferedVideoPackets)
                let bufText = L10n.localizedFormat(
                    "silk.app.fmt.video_buffer",
                    defaultFormat: "%1$@ (%2$@)",
                    pktsLabel,
                    SilkMediaFormatHelper.formatByteCount(tel.bufferedVideoBytes)
                )
                inspectorRow(label: L10n.localized("silk.app.ui.video_buffer", defaultValue: "Video Buffer"), value: bufText)

                let syncText = (player.isPlaying && !player.isAudioOnly)
                    ? String(format: "%+.1f ms", tel.avSyncDiffMs)
                    : "—"
                let syncColor: Color? = (player.isPlaying && !player.isAudioOnly)
                    ? (abs(tel.avSyncDiffMs) <= 25.0 ? .green : .orange)
                    : nil
                inspectorRow(label: L10n.localized("silk.app.ui.a_v_sync_diff", defaultValue: "A/V Sync Diff"), value: syncText, highlight: syncColor)

                let seekText = tel.lastSeekDurationMs.map { String(format: "%.0f ms", $0) } ?? "—"
                let seekColor: Color? = tel.lastSeekDurationMs.map { $0 > 120.0 ? .orange : .green }
                inspectorRow(label: L10n.localized("silk.app.ui.last_seek_time", defaultValue: "Last Seek Time"), value: seekText, highlight: seekColor)
            }

            if isFullDetail {
                inspectorCard(title: L10n.localized("silk.app.ui.active_pipeline", defaultValue: "Active Pipeline"), icon: "cpu") {
                    let decText = tel.videoDecoderMode.isEmpty ? player.hwdecCurrent : tel.videoDecoderMode
                    inspectorRow(
                        label: L10n.localized("silk.app.ui.video_decode", defaultValue: "Video Decode"),
                        value: decText,
                        highlight: tel.isHardwareDecoding ? .green : .orange
                    )
                    if !tel.audioOutputDriver.isEmpty {
                        inspectorRow(label: L10n.localized("silk.app.ui.audio_output", defaultValue: "Audio Output"), value: tel.audioOutputDriver)
                    }
                }
            }
        }
        .padding(isFullDetail ? 12 : 10)
    }

    @ViewBuilder
    private var inspectorCardsStack: some View {
        let isFullDetail = (displayTier == .full)
        let activeAudioCodec = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })?.codec ?? ""
        let emblemBadges = SilkCinemaBadgeParser.buildMacInspectorBadges(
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
        VStack(alignment: .leading, spacing: isFullDetail ? 10 : 8) {
            if !emblemBadges.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .center, spacing: 10) {
                        ForEach(Array(emblemBadges.enumerated()), id: \.offset) { index, badge in
                            if index > 0 {
                                Rectangle()
                                    .fill(Color.white.opacity(0.18))
                                    .frame(width: 1, height: SilkCinemaEmblemScale.compact.dividerHeight)
                            }
                            SilkCinemaEmblemView(badge: badge, scale: .compact, appearance: .opticalDark)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7)
                )
            }

            // Section 1: Video Specs (Strictly aligned with top-left HUD capsule)
            inspectorCard(
                title: L10n.videoInformation,
                icon: "film",
                tag: SilkMediaFormatHelper.resolutionBadge(width: player.videoWidth, height: player.videoHeight),
                tagColor: .cyan
            ) {
                let resDetail = player.videoWidth > 0
                    ? (isFullDetail
                        ? "\(player.videoWidth) × \(player.videoHeight) (\(SilkMediaFormatHelper.resolutionText(width: player.videoWidth, height: player.videoHeight)))"
                        : "\(player.videoWidth) × \(player.videoHeight)")
                    : "—"
                inspectorRow(label: L10n.resolution, value: resDetail)
                inspectorRow(label: L10n.videoCodec, value: player.videoCodec.isEmpty ? "—" : player.videoCodec.uppercased())
                if player.videoFps > 0 {
                    inspectorRow(label: L10n.localized("silk.app.ui.frame_rate", defaultValue: "Frame Rate"), value: String(format: "%.2f fps", player.videoFps))
                }

                let dynamicRangeValue: String = {
                    if player.isDolbyVision {
                        if player.mediaTelemetry.videoDecoderMode.contains("DV P7 -> P8.1") {
                            return "Dolby Vision P7 → P8.1"
                        }
                        return player.hdrFormatString.isEmpty ? "Dolby Vision" : player.hdrFormatString
                    } else if player.isHDRContent {
                        return player.hdrFormatString.isEmpty ? "HDR10" : player.hdrFormatString
                    } else {
                        return isFullDetail ? "SDR (Standard Dynamic Range)" : "SDR"
                    }
                }()
                inspectorRow(
                    label: L10n.localized("silk.app.ui.dynamic_range", defaultValue: "Dynamic Range"),
                    value: dynamicRangeValue,
                    highlight: (player.isDolbyVision || player.isHDRContent) ? .orange : nil
                )

                if isFullDetail {
                    let activeDecoderMode = player.mediaTelemetry.videoDecoderMode.isEmpty
                        ? player.hwdecCurrent
                        : player.mediaTelemetry.videoDecoderMode
                    inspectorRow(
                        label: L10n.localized("silk.app.ui.rendering_pipeline", defaultValue: "Rendering Pipeline"),
                        value: SilkMediaFormatHelper.renderingPipelineText(videoDecoderMode: activeDecoderMode),
                        highlight: .green
                    )
                }

                if player.videoRotation != 0 {
                    inspectorRow(label: L10n.localized("silk.app.ui.rotation", defaultValue: "Rotation"), value: "\(player.videoRotation)°")
                }
                if !player.videoAspectRatio.isEmpty && player.videoAspectRatio != "auto" {
                    inspectorRow(label: L10n.aspectRatio, value: player.videoAspectRatio)
                }
                if player.speed != 1.0 {
                    inspectorRow(label: L10n.playbackSpeed, value: String(format: "%.2fx", player.speed))
                }
            }

            // Section 2: Audio & Subtitles
            inspectorCard(title: L10n.localized("silk.app.ui.audio_subtitles", defaultValue: "Audio & Subtitles"), icon: "waveform") {
                HStack(alignment: .top, spacing: 8) {
                    Text(L10n.audioTrack)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.60))
                        .frame(width: 80, alignment: .leading)

                    Spacer()

                    Menu {
                        ForEach(player.audioTracks) { track in
                            Button {
                                player.setAudioTrack(id: track.id)
                            } label: {
                                if track.id == player.selectedAudioTrackId {
                                    Label(track.displayName, systemImage: "checkmark")
                                } else {
                                    Text(track.displayName)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            let activeName = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })?.displayName ?? (player.audioTracks.isEmpty ? L10n.localized("silk.app.ui.no_audio", defaultValue: "No Audio") : "#\(player.selectedAudioTrackId)")
                            Text("\(activeName) (\(player.audioTracks.count))")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.cyan.opacity(0.95))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(nsImage: SilkGlassIconRenderer.renderedNSImage(for: .chevronUpDown, pointSize: 12, tint: .white.opacity(0.65)))
                        }
                    }
                    .menuStyle(.borderlessButton)
                }

                if isFullDetail,
                   let selectedAudio = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId }),
                   !selectedAudio.codec.isEmpty {
                    inspectorRow(label: L10n.localized("silk.app.ui.audio_codec", defaultValue: "Audio Codec"), value: selectedAudio.codec.uppercased())
                }

                HStack(alignment: .top, spacing: 8) {
                    Text(L10n.subtitles)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.60))
                        .frame(width: 80, alignment: .leading)

                    Spacer()

                    Menu {
                        Button(L10n.localized("silk.cmd.add_external_subtitle", defaultValue: "+ Load External Subtitle...")) {
                            player.openSubtitleDialog()
                        }
                        Divider()
                        if player.subtitleTracks.isEmpty {
                            Text(L10n.localized("silk.app.ui.no_embedded_subtitles", defaultValue: "No Embedded Subtitles"))
                                .foregroundStyle(.secondary)
                        } else {
                            if player.hasActiveSoftSubtitleTrack {
                                Button(L10n.turnOffSubtitles) {
                                    player.setSubtitleTrack(id: 0, notifyOSD: true)
                                }
                            } else {
                                Button(L10n.turnOnSubtitles) {
                                    player.enableSubtitles(notifyOSD: true)
                                }
                            }
                            Divider()
                            ForEach(player.subtitleTracks) { track in
                                Button {
                                    player.setSubtitleTrack(id: track.id, notifyOSD: true)
                                } label: {
                                    if track.id == player.selectedSubtitleTrackId {
                                        Label(track.displayName, systemImage: "checkmark")
                                    } else {
                                        Text(track.displayName)
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            let hasSubtitles = !player.subtitleTracks.isEmpty
                            let isSubtitleActive = player.hasActiveSoftSubtitleTrack
                            let activeSub: String = {
                                if !hasSubtitles {
                                    return L10n.subtitleStateNone
                                }
                                if isSubtitleActive {
                                    return player.subtitleTracks.first(where: { $0.id == player.selectedSubtitleTrackId })?.displayName ?? "#\(player.selectedSubtitleTrackId)"
                                }
                                return L10n.subtitleStateOff
                            }()
                            let countSuffix = hasSubtitles ? " (\(player.subtitleTracks.count))" : ""
                            let labelColor: Color = !hasSubtitles
                                ? .white.opacity(0.45)
                                : (isSubtitleActive ? .cyan.opacity(0.95) : .white.opacity(0.55))
                            Text("\(activeSub)\(countSuffix)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(labelColor)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(nsImage: SilkGlassIconRenderer.renderedNSImage(for: .chevronUpDown, pointSize: 12, tint: .white.opacity(hasSubtitles ? 0.65 : 0.40)))
                        }
                    }
                    .menuStyle(.borderlessButton)
                }

                if isFullDetail {
                    inspectorRow(
                        label: L10n.localized("silk.app.ui.audio_engine", defaultValue: "Audio Engine"),
                        value: L10n.localized("silk.mediainfo.audio_engine", defaultValue: "Native CoreAudio (AudioQueue Low-Latency)")
                    )
                }
            }

            // Section 3: File Source (full detail shows path + Finder for local files; focused shows title/filename only)
            if let path = player.currentFilePath {
                let isRemoteSource = MediaFileClassifier.isNetworkStreamPath(path)
                inspectorCard(title: L10n.localized("silk.app.ui.media_source", defaultValue: "Media Source"), icon: "externaldrive.fill") {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(inspectorSourceDisplayName(for: path))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white.opacity(0.92))
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if isFullDetail {
                            Text(path)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundColor(.white.opacity(0.48))
                                .lineLimit(2)
                                .truncationMode(.middle)
                                .textSelection(.enabled)

                            if !isRemoteSource {
                                HStack {
                                    Spacer()
                                    Button(action: {
                                        let url = URL(fileURLWithPath: path)
                                        NSWorkspace.shared.activateFileViewerSelecting([url])
                                    }) {
                                        HStack(spacing: 4) {
                                            SilkGlassSystemIcon("folder", size: 14, tint: .white.opacity(0.85))
                                            Text(L10n.localized("silk.app.ui.finder", defaultValue: "Finder"))
                                        }
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(.white.opacity(0.75))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(Color.white.opacity(0.08)))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.top, 2)
                            }
                        }
                    }
                }
            }
        }
        .padding(isFullDetail ? 12 : 10)
    }

    private func inspectorSourceDisplayName(for path: String) -> String {
        if MediaFileClassifier.isNetworkStreamPath(path) {
            let trimmed = player.mediaTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return URL(fileURLWithPath: path).lastPathComponent
    }

    private func inspectorCard<Content: View>(
        title: String,
        icon: String,
        tag: String? = nil,
        tagColor: Color = .cyan,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                SilkGlassSystemIcon(icon, size: 13, tint: .cyan.opacity(0.90))

                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.88))

                Spacer()

                if let tag = tag {
                    Text(tag)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(tagColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(tagColor.opacity(0.14)))
                }
            }
            .padding(.horizontal, 2)

            VStack(alignment: .leading, spacing: 7) {
                content()
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.055)))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5)
            )
        }
    }

    private func inspectorRow(label: String, value: String, highlight: Color? = nil, singleLine: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 10.5, weight: .regular))
                .foregroundColor(.white.opacity(0.56))
                .layoutPriority(1)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(highlight ?? .white.opacity(0.92))
                .multilineTextAlignment(.trailing)
                .lineLimit(singleLine ? 1 : 2)
                .minimumScaleFactor(singleLine ? 0.78 : 1.0)
        }
        .padding(.vertical, 1)
    }

    private func copyMediaInfo() {
        let text = SilkMediaFormatHelper.formattedMediaInfo(for: player)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        withAnimation(.easeInOut(duration: 0.2)) {
            isCopied = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation(.easeInOut(duration: 0.2)) {
                isCopied = false
            }
        }
    }
}

/// Mini 3-bar subtle playing equalizer indicator located at the trailing edge of the active item card.
private struct DrawerPlayingEqualizer: View {
    let isPlaying: Bool
    let accentColor: Color
    @State private var animating: Bool = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.8) {
            bar(minH: 3.5, maxH: 10.5, dur: 0.52)
            bar(minH: 6.0, maxH: 13.5, dur: 0.38)
            bar(minH: 4.0, maxH: 11.5, dur: 0.46)
        }
        .frame(width: 11, height: 14)
        .onAppear {
            if isPlaying { animating = true }
        }
        .onChange(of: isPlaying) { _, playing in
            animating = playing
        }
    }

    private func bar(minH: CGFloat, maxH: CGFloat, dur: Double) -> some View {
        RoundedRectangle(cornerRadius: 0.8, style: .continuous)
            .fill(accentColor)
            .frame(width: 2.0, height: (isPlaying && animating) ? maxH : minH)
            .animation(
                isPlaying ? .easeInOut(duration: dur).repeatForever(autoreverses: true) : .easeOut(duration: 0.2),
                value: animating
            )
    }
}

private enum PlaylistDropEdge: Equatable {
    case top
    case bottom
}

private struct PlaylistDropTarget: Equatable {
    let itemID: UUID
    let edge: PlaylistDropEdge
}

private struct PlaylistRowDropDelegate: DropDelegate {
    let targetItemID: UUID
    let targetIndex: Int
    let rowHeight: CGFloat
    let playlist: PlaylistManager
    @Binding var draggedItemID: UUID?
    @Binding var dropTarget: PlaylistDropTarget?
    let reduceMotion: Bool

    private func resolvedEdge(for info: DropInfo) -> PlaylistDropEdge {
        let midpoint = max(16, rowHeight) * 0.5
        return info.location.y < midpoint ? .top : .bottom
    }

    func validateDrop(info: DropInfo) -> Bool {
        draggedItemID != nil
    }

    func dropEntered(info: DropInfo) {
        guard let draggedID = draggedItemID, draggedID != targetItemID else {
            dropTarget = nil
            return
        }
        let next = PlaylistDropTarget(itemID: targetItemID, edge: resolvedEdge(for: info))
        if dropTarget != next {
            dropTarget = next
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard let draggedID = draggedItemID else { return DropProposal(operation: .forbidden) }
        guard draggedID != targetItemID else {
            if dropTarget != nil { dropTarget = nil }
            return DropProposal(operation: .move)
        }
        let next = PlaylistDropTarget(itemID: targetItemID, edge: resolvedEdge(for: info))
        if dropTarget != next {
            dropTarget = next
        }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropTarget?.itemID == targetItemID {
            dropTarget = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let draggedID = draggedItemID else {
            dropTarget = nil
            return false
        }
        let edge = resolvedEdge(for: info)
        let destination = (edge == .top) ? targetIndex : (targetIndex + 1)
        dropTarget = nil
        draggedItemID = nil

        guard draggedID != targetItemID else { return false }
        withAnimation(SilkAnimation.adaptive(reduceMotion: reduceMotion, preferred: .silkSnappy)) {
            _ = playlist.moveItem(id: draggedID, toOffset: destination)
        }
        return true
    }
}

/// Standalone row view for each item in the playlist drawer to optimize SwiftUI type-checking.
private struct PlaylistItemRowView: View {
    let index: Int
    let item: PlaylistItem
    let isCurrent: Bool
    var isLastPlayed: Bool = false
    let isPlaying: Bool
    let isHovered: Bool
    var dropIndicatorEdge: PlaylistDropEdge? = nil
    var theme: SilkLibraryTheme = .shenghui
    let onSelect: () -> Void
    let onReveal: () -> Void
    let onDelete: () -> Void
    let onHoverChange: (Bool) -> Void

    private var isLight: Bool {
        theme.isLight
    }

    private var savedPos: Double {
        AppSettings.shared.getSavedPosition(for: item.path)
    }

    private var isCompleted: Bool {
        AppSettings.shared.isPlaybackCompleted(for: item.path)
    }

    private var progressFraction: Double {
        AppSettings.shared.getSavedProgressFraction(for: item.path, duration: item.duration)
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            // Full-width clickable card button covering 100% of the row area
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        leadingIndicator
                        titleAndMeta
                        Spacer(minLength: 8)
                        if isCurrent {
                            playingIndicator
                        } else if isCompleted && !isHovered {
                            SilkGlassSystemIcon("checkmark.circle.fill", size: 13, tint: isLight ? theme.accentColor.opacity(0.75) : .cyan.opacity(0.65))
                        } else if isLastPlayed && !isHovered {
                            Text(L10n.localized("silk.app.ui.last", defaultValue: "Last"))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(isLight ? theme.accentColor : .cyan.opacity(0.85))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(isLight ? theme.accentColor.opacity(0.14) : Color.cyan.opacity(0.14)))
                        }
                    }

                    if !isCompleted && progressFraction > 0.01 && progressFraction < 0.99 {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(isLight ? theme.borderColor.opacity(0.45) : Color.white.opacity(0.10))
                                    .frame(height: 2)
                                Capsule()
                                    .fill(isLight ? theme.accentColor : Color.cyan.opacity(0.85))
                                    .frame(width: max(4, geo.size.width * progressFraction), height: 2)
                            }
                        }
                        .frame(height: 2)
                    }
                }
                .padding(.leading, 8)
                .padding(.trailing, isHovered ? 50 : 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .focusEffectDisabled()
            .help(rawFileName)

            // Trailing hover quick actions (Show in Finder & Delete)
            if isHovered {
                hoverActions
                    .padding(.trailing, 8)
            }
        }
        .background(rowBackground)
        .overlay(rowOverlay)
        .overlay(alignment: .top) {
            if dropIndicatorEdge == .top {
                Capsule()
                    .fill(isLight ? theme.accentColor : Color.cyan)
                    .frame(height: 2)
                    .padding(.horizontal, 4)
                    .offset(y: -2)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if dropIndicatorEdge == .bottom {
                Capsule()
                    .fill(isLight ? theme.accentColor : Color.cyan)
                    .frame(height: 2)
                    .padding(.horizontal, 4)
                    .offset(y: 2)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onHover { onHoverChange($0) }
    }

    private var playingIndicator: some View {
        DrawerPlayingEqualizer(
            isPlaying: isPlaying,
            accentColor: isLight ? theme.accentColor : .cyan
        )
        .opacity(isHovered ? 0.0 : 1.0)
        .animation(.easeInOut(duration: 0.15), value: isHovered)
    }

    private var rawFileName: String {
        let fn = (item.path as NSString).lastPathComponent
        return fn.isEmpty ? item.title : fn
    }

    private var sanitizedTitle: SanitizedMediaTitle {
        MediaFilenameSanitizer.sanitize(item.title)
    }

    private var leadingIndicator: some View {
        Group {
            if let badge = sanitizedTitle.episodeBadge {
                Text(badge)
                    .font(.system(size: 9.5, weight: isCurrent ? .bold : .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(isCurrent ? (isLight ? theme.accentColor : .cyan) : (isLight ? theme.accentColor.opacity(0.85) : .cyan.opacity(0.80)))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            } else {
                Text(String(format: "%02d", index + 1))
                    .font(.system(size: 10.5, weight: isCurrent ? .bold : .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(isCurrent ? (isLight ? theme.accentColor : .cyan) : (isLight ? theme.secondaryText.opacity(0.70) : .white.opacity(0.38)))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .frame(minWidth: sanitizedTitle.episodeBadge != nil ? 46 : 22, alignment: .leading)
    }

    private var titleAndMeta: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(sanitizedTitle.displayTitle)
                .font(.system(size: 11.5, weight: (isCurrent || isLastPlayed) ? .semibold : .regular))
                .foregroundColor(
                    isCurrent
                        ? (isLight ? theme.accentColor : .cyan)
                        : (isLastPlayed ? (isLight ? theme.primaryText : .white) : (isLight ? theme.primaryText : .white.opacity(0.90)))
                )
                .lineLimit(1)
                .truncationMode(.tail)

            if item.duration > 0 {
                let timeLabel: String = (!isCompleted && savedPos > 1.0)
                    ? "\(formatPlaybackTime(savedPos)) / \(formatPlaybackTime(item.duration))"
                    : formatPlaybackTime(item.duration)
                Text(timeLabel)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(isLight ? theme.secondaryText : .white.opacity(0.45))
            } else if !isCompleted && savedPos > 1.0 {
                Text(formatPlaybackTime(savedPos))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(isLight ? theme.accentColor.opacity(0.85) : .cyan.opacity(0.75))
            }
        }
    }

    private var hoverActions: some View {
        HStack(spacing: 3) {
            Button(action: onReveal) {
                SilkGlassSystemIcon("folder", size: 12.5, tint: isLight ? theme.secondaryText : .white.opacity(0.70))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(isLight ? theme.pillSurface : Color.white.opacity(0.12)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.showInFinder)

            Button(action: onDelete) {
                SilkGlassSystemIcon("xmark", size: 11.5, tint: isLight ? theme.secondaryText : .white.opacity(0.70))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(isLight ? theme.pillSurface : Color.white.opacity(0.12)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.localized("silk.app.ui.remove_from_playlist", defaultValue: "Remove from Playlist"))
        }
        .transition(.opacity)
    }

    private var rowBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(
                isCurrent
                    ? (isLight ? theme.accentColor.opacity(0.14) : Color.cyan.opacity(0.16))
                    : (isLastPlayed
                        ? (isLight ? theme.accentColor.opacity(0.06) : Color.cyan.opacity(0.07))
                        : (isHovered ? (isLight ? theme.pillSurface : Color.white.opacity(0.07)) : (isLight ? Color.clear : Color.white.opacity(0.015))))
            )
    }

    private var rowOverlay: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(
                isCurrent
                    ? (isLight ? theme.accentColor.opacity(0.45) : Color.cyan.opacity(0.38))
                    : (isLastPlayed
                        ? (isLight ? theme.accentColor.opacity(0.24) : Color.cyan.opacity(0.22))
                        : (isHovered ? (isLight ? theme.borderColor.opacity(0.65) : Color.white.opacity(0.12)) : Color.clear)),
                lineWidth: 0.75
            )
    }
}

/// Live TV channel row for the reused right-side drawer.
private struct LiveChannelDrawerRowView: View {
    let channel: SilkLiveChannel
    let isCurrent: Bool
    let isHovered: Bool
    var theme: SilkLibraryTheme = .shenghui
    var epgSnapshot: SilkLiveChannelEPGSnapshot? = nil
    let onSelect: () -> Void
    let onHoverChange: (Bool) -> Void

    private var isLight: Bool {
        theme.isLight
    }

    private var subtitleText: String {
        if let currentProgram = epgSnapshot?.current {
            return currentProgram.title
        }
        let routeCount = channel.streams.count
        let routesLabel = L10n.localizedFormat("silk.app.plural.live_routes", defaultFormat: "%lld routes", routeCount)
        let trimmedGroup = channel.localizedGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedGroup.isEmpty {
            return routesLabel
        }
        return L10n.localizedFormat(
            "silk.app.fmt.dot_pair",
            defaultFormat: "%1$@ · %2$@",
            trimmedGroup,
            routesLabel
        )
    }

    private var epgHelpText: String? {
        guard let cur = epgSnapshot?.current else { return nil }
        let line = "\(cur.formattedTimeRange()) \(cur.title)"
        guard let next = epgSnapshot?.next else { return line }
        let nextPrefix = L10n.localized("silk.app.ui.epg_next", defaultValue: "Next")
        return "\(line)\n\(nextPrefix): \(next.formattedTimeRange()) \(next.title)"
    }

    private var titleColor: Color {
        if isCurrent {
            return isLight ? theme.accentColor : .cyan
        }
        return isLight ? theme.primaryText : .white.opacity(0.92)
    }

    private var subtitleColor: Color {
        isLight ? theme.secondaryText : .white.opacity(0.48)
    }

    private var rowFillColor: Color {
        if isCurrent {
            return isLight ? theme.accentColor.opacity(0.14) : Color.cyan.opacity(0.16)
        }
        if isHovered {
            return isLight ? theme.pillSurface : Color.white.opacity(0.07)
        }
        return isLight ? Color.clear : Color.white.opacity(0.015)
    }

    private var rowStrokeColor: Color {
        if isCurrent {
            return isLight ? theme.accentColor.opacity(0.45) : Color.cyan.opacity(0.38)
        }
        if isHovered {
            return isLight ? theme.borderColor.opacity(0.65) : Color.white.opacity(0.12)
        }
        return .clear
    }

    @ViewBuilder
    private var rowContent: some View {
        HStack(spacing: 8) {
            SilkLiveChannelLogoView(
                channel: channel,
                theme: theme,
                size: 28,
                cornerRadius: 6
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(channel.name)
                    .font(.system(size: 11.5, weight: isCurrent ? .semibold : .regular))
                    .foregroundColor(titleColor)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(subtitleText)
                    .font(.system(size: 9.5))
                    .foregroundColor(subtitleColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .help(epgHelpText ?? "")

            Spacer(minLength: 6)

            if isCurrent {
                DrawerPlayingEqualizer(
                    isPlaying: true,
                    accentColor: isLight ? theme.accentColor : .cyan
                )
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    var body: some View {
        Button(action: onSelect) {
            rowContent
        }
        .buttonStyle(.plain)
        .focusable(false)
        .focusEffectDisabled()
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(rowFillColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(rowStrokeColor, lineWidth: 0.75)
        )
        .contentShape(Rectangle())
        .onHover { onHoverChange($0) }
    }
}

public struct PlaylistDrawerHandleTab: View {
    public let isDrawerVisible: Bool
    public let drawerWidth: CGFloat
    public var onHoverChange: ((Bool) -> Void)? = nil
    public let action: () -> Void

    @AppStorage(SilkLibraryTheme.userDefaultsKey) private var selectedThemeRaw: String = SilkLibraryTheme.shenghui.rawValue

    private var theme: SilkLibraryTheme {
        SilkLibraryTheme(rawValue: selectedThemeRaw) ?? .shenghui
    }

    public init(
        isDrawerVisible: Bool,
        drawerWidth: CGFloat,
        onHoverChange: ((Bool) -> Void)? = nil,
        action: @escaping () -> Void
    ) {
        self.isDrawerVisible = isDrawerVisible
        self.drawerWidth = drawerWidth
        self.onHoverChange = onHoverChange
        self.action = action
    }

    public var body: some View {
        HStack(spacing: 0) {
            Spacer()
                .allowsHitTesting(false)
            SilkDrawerHandleRepresentable(
                isDrawerVisible: isDrawerVisible,
                customFillColor: theme.isLight ? NSColor(theme.backgroundBase) : nil,
                customStrokeColor: theme.isLight ? NSColor(theme.borderColor) : nil,
                customArrowColor: theme.isLight ? NSColor(theme.accentColor) : nil,
                onHoverChange: onHoverChange,
                action: action
            )
            .frame(width: 28, height: 128)
            .help(L10n.localized("silk.app.ui.expand_playlist_p", defaultValue: "Expand Playlist (P)"))
            .opacity(isDrawerVisible ? 0.0 : 1.0)
            .allowsHitTesting(!isDrawerVisible)
        }
    }
}

public struct SilkDrawerHandleRepresentable: NSViewRepresentable {
    public let isDrawerVisible: Bool
    public var isLeadingEdge: Bool = false
    public var customHandleWidth: CGFloat? = nil
    public var customFillColor: NSColor? = nil
    public var customStrokeColor: NSColor? = nil
    public var customArrowColor: NSColor? = nil
    public var onHoverChange: ((Bool) -> Void)?
    public let action: () -> Void

    public init(
        isDrawerVisible: Bool,
        isLeadingEdge: Bool = false,
        customHandleWidth: CGFloat? = nil,
        customFillColor: NSColor? = nil,
        customStrokeColor: NSColor? = nil,
        customArrowColor: NSColor? = nil,
        onHoverChange: ((Bool) -> Void)? = nil,
        action: @escaping () -> Void
    ) {
        self.isDrawerVisible = isDrawerVisible
        self.isLeadingEdge = isLeadingEdge
        self.customHandleWidth = customHandleWidth
        self.customFillColor = customFillColor
        self.customStrokeColor = customStrokeColor
        self.customArrowColor = customArrowColor
        self.onHoverChange = onHoverChange
        self.action = action
    }

    public func makeNSView(context: Context) -> SilkDrawerHandleNSView {
        let v = SilkDrawerHandleNSView()
        v.isDrawerVisible = isDrawerVisible
        v.isLeadingEdge = isLeadingEdge
        v.customHandleWidth = customHandleWidth
        v.customFillColor = customFillColor
        v.customStrokeColor = customStrokeColor
        v.customArrowColor = customArrowColor
        v.onAction = action
        v.onHoverChange = onHoverChange
        return v
    }

    public func updateNSView(_ nsView: SilkDrawerHandleNSView, context: Context) {
        nsView.isDrawerVisible = isDrawerVisible
        nsView.isLeadingEdge = isLeadingEdge
        nsView.customHandleWidth = customHandleWidth
        nsView.customFillColor = customFillColor
        nsView.customStrokeColor = customStrokeColor
        nsView.customArrowColor = customArrowColor
        nsView.onAction = action
        nsView.onHoverChange = onHoverChange
    }
}

public final class SilkDrawerHandleNSView: NSView {
    public var isDrawerVisible: Bool = false {
        didSet {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }
    public var isLeadingEdge: Bool = false {
        didSet {
            needsDisplay = true
        }
    }
    public var customHandleWidth: CGFloat? {
        didSet { needsDisplay = true }
    }
    public var customFillColor: NSColor? {
        didSet { needsDisplay = true }
    }
    public var customStrokeColor: NSColor? {
        didSet { needsDisplay = true }
    }
    public var customArrowColor: NSColor? {
        didSet { needsDisplay = true }
    }
    public var onAction: (() -> Void)?
    public var onHoverChange: ((Bool) -> Void)?

    private var isHovered: Bool = false
    private var trackingArea: NSTrackingArea?

    override public init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        self.trackingArea = area
    }

    override public func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.invalidateCursorRects(for: self)
    }

    override public func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
    }

    // Explicit Hit-Test Override:
    // Guarantees this view exclusively captures any click or hover over the handle area,
    // permanently preventing NSThemeFrame from intercepting and starting a window resize.
    override public func hitTest(_ point: NSPoint) -> NSView? {
        guard !isDrawerVisible else { return nil }
        let loc = (superview != nil) ? convert(point, from: superview) : convert(point, from: nil)
        if bounds.contains(loc) {
            return self
        }
        return nil
    }

    // 1. AppKit Native Cursor Rect:
    // Strictly takes priority over NSThemeFrame resize border in AppKit's cursor rect dispatch hierarchy.
    override public func resetCursorRects() {
        super.resetCursorRects()
        if !isDrawerVisible {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    // 2. Cursor Update & Mouse Moved:
    // Absolute enforcement: Whenever the mouse touches even a single pixel of this handle,
    // the cursor is guaranteed to be pointingHand. The horizontal resize arrows can NEVER appear.
    override public func cursorUpdate(with event: NSEvent) {
        if !isDrawerVisible {
            NSCursor.pointingHand.set()
        }
    }

    override public func mouseEntered(with event: NSEvent) {
        if !isDrawerVisible {
            isHovered = true
            needsDisplay = true
            onHoverChange?(true)
        }
    }

    override public func mouseExited(with event: NSEvent) {
        if !isDrawerVisible {
            isHovered = false
            needsDisplay = true
            onHoverChange?(false)
        }
    }

    // 3. Mouse Down & Dragging:
    // 100% consume mouseDown & mouseDragged.
    // NSThemeFrame NEVER receives these events, so window resize dragging is IMPOSSIBLE.
    override public func mouseDown(with event: NSEvent) {
        guard !isDrawerVisible else { return }
        onAction?()
    }

    override public func mouseDragged(with event: NSEvent) {
        // Consumed, prevent window resize
    }

    override public func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    // 4. Crisp Native CoreGraphics Drawing:
    // Draw the 1.0pt 3-sided border and 9.5pt flattened indicator triangle with subtle shadow.
    override public func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard !isDrawerVisible else { return }

        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()

        let b = bounds
        let handleH: CGFloat = 112.0
        let handleW: CGFloat = customHandleWidth ?? 5.0
        let handleY = (b.height - handleH) * 0.5
        let r: CGFloat = customHandleWidth != nil ? 4.0 : 3.0

        let borderPath = CGMutablePath()
        let triPath = CGMutablePath()
        let triH: CGFloat = 9.5
        let triW: CGFloat = customHandleWidth != nil ? 3.0 : 2.0
        let triY = (b.height - triH) * 0.5

        if isLeadingEdge {
            // 3-sided border path (top, right, bottom, left open)
            borderPath.move(to: CGPoint(x: 0, y: handleY))
            borderPath.addLine(to: CGPoint(x: handleW - r, y: handleY))
            borderPath.addArc(tangent1End: CGPoint(x: handleW, y: handleY), tangent2End: CGPoint(x: handleW, y: handleY + r), radius: r)
            borderPath.addLine(to: CGPoint(x: handleW, y: handleY + handleH - r))
            borderPath.addArc(tangent1End: CGPoint(x: handleW, y: handleY + handleH), tangent2End: CGPoint(x: handleW - r, y: handleY + handleH), radius: r)
            borderPath.addLine(to: CGPoint(x: 0, y: handleY + handleH))

            if customFillColor == nil {
                ctx.setShadow(offset: CGSize(width: 0.5, height: 0), blur: 0.5, color: NSColor.black.withAlphaComponent(0.25).cgColor)
            } else {
                ctx.setShadow(offset: CGSize(width: 0.5, height: 0), blur: 1.5, color: NSColor(calibratedRed: 0.17, green: 0.12, blue: 0.07, alpha: 0.14).cgColor)
            }

            // Flattened indicator triangle pointing right
            let triX: CGFloat = max(1.5, (handleW - triW) * 0.5)
            triPath.move(to: CGPoint(x: triX + triW, y: triY + triH * 0.5)) // Right tip
            triPath.addLine(to: CGPoint(x: triX, y: triY)) // Top left
            triPath.addLine(to: CGPoint(x: triX, y: triY + triH)) // Bottom left
            triPath.closeSubpath()
        } else {
            let handleX = b.width - handleW
            // 3-sided border path (top, left, bottom, right open)
            borderPath.move(to: CGPoint(x: b.width, y: handleY))
            borderPath.addLine(to: CGPoint(x: handleX + r, y: handleY))
            borderPath.addArc(tangent1End: CGPoint(x: handleX, y: handleY), tangent2End: CGPoint(x: handleX, y: handleY + r), radius: r)
            borderPath.addLine(to: CGPoint(x: handleX, y: handleY + handleH - r))
            borderPath.addArc(tangent1End: CGPoint(x: handleX, y: handleY + handleH), tangent2End: CGPoint(x: handleX + r, y: handleY + handleH), radius: r)
            borderPath.addLine(to: CGPoint(x: b.width, y: handleY + handleH))

            ctx.setShadow(offset: CGSize(width: -0.5, height: 0), blur: 0.5, color: NSColor.black.withAlphaComponent(0.25).cgColor)

            // Flattened indicator triangle pointing left (height: 9.5, width: 2.0)
            let triX = b.width - max(1.5, (handleW - triW) * 0.5) - triW
            triPath.move(to: CGPoint(x: triX, y: triY + triH * 0.5)) // Left tip
            triPath.addLine(to: CGPoint(x: triX + triW, y: triY)) // Top right
            triPath.addLine(to: CGPoint(x: triX + triW, y: triY + triH)) // Bottom right
            triPath.closeSubpath()
        }

        // Anti-halation base fill (dark absorption base to prevent white haloing on fractional Retina displays)
        let baseFillColor = customFillColor ?? NSColor.black.withAlphaComponent(0.18)
        ctx.setFillColor(baseFillColor.cgColor)
        ctx.addPath(borderPath)
        ctx.closePath()
        ctx.fillPath()

        // Stroke 3-sided border with subtle ambient reflection and responsive hover state
        let defaultStrokeAlpha: CGFloat = isHovered ? 0.65 : 0.22
        let strokeColor = customStrokeColor ?? NSColor.white.withAlphaComponent(defaultStrokeAlpha)
        ctx.setStrokeColor(strokeColor.cgColor)
        ctx.setLineWidth(customFillColor != nil ? 1.2 : 1.0)
        ctx.addPath(borderPath)
        ctx.strokePath()

        // Subtle indicator triangle with responsive hover feedback
        let defaultArrowAlpha: CGFloat = isHovered ? 0.75 : 0.26
        let arrowColor = customArrowColor ?? NSColor.white.withAlphaComponent(defaultArrowAlpha)
        ctx.setFillColor(arrowColor.cgColor)
        ctx.addPath(triPath)
        ctx.fillPath()

        ctx.restoreGState()
    }
}

// MARK: - Lightweight Multimodal Pinyin Matcher
public enum SilkPinyinMatcher {
    public static func pinyinTokens(for input: String) -> String {
        guard !input.isEmpty else { return "" }
        let lowered = input.lowercased()
        if lowered.allSatisfy(\.isASCII) {
            return lowered
        }
        let mutable = NSMutableString(string: input)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)
        let latin = (mutable as String).lowercased()
        let words = latin.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let fullJoined = words.joined()
        let initials = words.compactMap { $0.first.map(String.init) }.joined()
        let spaced = words.joined(separator: " ")
        return "\(lowered) \(spaced) \(fullJoined) \(initials)"
    }
}

