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
    @State private var isFooterClearHovered: Bool = false
    @State private var isDrawerDropTargeted: Bool = false
    @State private var isAwaitingClearConfirm: Bool = false
    @State private var clearConfirmResetTask: Task<Void, Never>? = nil
    @State private var isSearchExpanded: Bool = false
    @State private var searchText: String = ""
    @FocusState private var isSearchFocused: Bool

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
            handleDrop(providers: providers)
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
                    Text(L10n.tr("Playlist", "播放列表"))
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
            Text(settings.dualPlaylistMode ? (playlist.activeCategory == .video ? L10n.tr("Video Playlist Empty", "视频列表为空") : L10n.tr("Music Playlist Empty", "音乐列表为空")) : L10n.tr("Playlist is Empty", "播放列表为空"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(isLight ? theme.primaryText : .white.opacity(0.75))
            Text(settings.dualPlaylistMode ? (playlist.activeCategory == .video ? L10n.tr("Drop video files or folders here to add", "拖拽视频文件或文件夹至此处即可添加") : L10n.tr("Drop audio files or folders here to add", "拖拽音频文件或文件夹至此处即可添加")) : L10n.tr("Drop media files or folders here to add", "拖拽媒体文件或文件夹至此处即可添加"))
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

    // MARK: - Playlist Scroll View
    private var playlistScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                let itemsToDisplay = filteredItems
                if itemsToDisplay.isEmpty && !searchText.isEmpty {
                    VStack(spacing: 8) {
                        Spacer(minLength: 24)
                        SilkGlassSystemIcon("magnifyingglass", size: 22.5, tint: isLight ? theme.secondaryText.opacity(0.60) : .white.opacity(0.35))
                        Text(L10n.tr("No matching items", "无匹配项目"))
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
                            PlaylistItemRowView(
                                index: index,
                                item: item,
                                isCurrent: isCurrentRow,
                                isLastPlayed: isLastPlayedRow,
                                isPlaying: player.isPlaying && (item.path == player.currentFilePath),
                                isHovered: hoveredIndex == index,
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
                            .id(item.id)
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
                    TextField(L10n.tr("Search playlist or initials...", "搜索片名、拼音简拼…"), text: $searchText)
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
                    }
                    .buttonStyle(.plain)
                    .help(L10n.tr("Close search (Esc)", "关闭搜索 (Esc)"))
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
                            Text(L10n.tr("Add Media...", "添加媒体…"))
                                .font(.system(size: 10.5, weight: .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundColor(isLight ? theme.primaryText : .white.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(isLight ? theme.pillSurface : Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .focusEffectDisabled()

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
                    .help(L10n.tr("Search playlist (⌘F)", "搜索播放列表 (⌘F)"))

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
                                Text(isAwaitingClearConfirm ? L10n.tr("Confirm Clear", "确定清空") : L10n.clearAll)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .foregroundColor(isAwaitingClearConfirm ? Color(nsColor: .systemRed) : (isFooterClearHovered ? Color(nsColor: .systemRed) : (isLight ? theme.secondaryText : .white.opacity(0.65))))
                            .padding(.horizontal, 8)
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
                        .help(isAwaitingClearConfirm ? L10n.tr("Click again to confirm clearing playlist", "再次点击以确认清空播放列表") : L10n.tr("Clear All (Empty Playlist)", "一键清空播放列表"))
                    }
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
        panel.prompt = L10n.tr("Add", "添加")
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
                SilkGlassIcon(.infoInspector, size: 15, tint: .cyan)

                Text(L10n.mediaInspectorTitle)
                    .font(.system(size: isCompactViewport ? 12.5 : 13.5, weight: .bold))
                    .foregroundColor(.white)

                Spacer()

                // One-click Copy Button
                Button(action: copyMediaInfo) {
                    HStack(spacing: 4.5) {
                        SilkGlassSystemIcon(isCopied ? "checkmark" : "doc.on.doc", size: 12, tint: isCopied ? .green : .white.opacity(0.90))
                        Text(isCopied ? L10n.copied : L10n.copyInfo)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(isCopied ? .green : .white.opacity(0.85))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule().fill(isCopied ? Color.green.opacity(0.18) : (isCopyHovered ? Color.white.opacity(0.16) : Color.white.opacity(0.08)))
                    )
                    .overlay(
                        Capsule().strokeBorder(isCopied ? Color.green.opacity(0.35) : Color.white.opacity(0.15), lineWidth: 0.6)
                    )
                }
                .buttonStyle(.plain)
                .onHover { isCopyHovered = $0 }
                .help(L10n.tr("Copy media specifications to clipboard", "一键复制完整影片参数到剪贴板"))

                Button(action: onClose) {
                    SilkGlassIcon(.closeMark, size: 12.5, tint: isCloseHovered ? .white : .white.opacity(0.75))
                        .frame(width: 22, height: 22)
                        .background(
                            Circle().fill(isCloseHovered ? Color.white.opacity(0.18) : Color.white.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .onHover { isCloseHovered = $0 }
                .help(L10n.tr("Close Media Properties (Esc / I)", "关闭媒体属性 (Esc / I)"))
            }
            .padding(.horizontal, isCompactViewport ? 12 : 16)
            .padding(.top, isCompactViewport ? 10 : 14)
            .padding(.bottom, isCompactViewport ? 8 : 12)

            Divider().opacity(0.18)

            if displayTier == .minimal {
                minimalSummaryBody
            } else {
                Picker("", selection: $player.inspectorSection) {
                    Text(L10n.tr("Overview", "概览")).tag(MediaInspectorSection.overview)
                    Text(L10n.tr("Streams", "流信息")).tag(MediaInspectorSection.streams)
                    Text(L10n.tr("Stats", "状态")).tag(MediaInspectorSection.stats)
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
                Color.black.opacity(0.76)
                VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                Rectangle().fill(.ultraThinMaterial)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.32),
                            Color.white.opacity(0.12),
                            Color.white.opacity(0.06),
                            Color.white.opacity(0.18)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        )
        .shadow(color: Color.black.opacity(0.45), radius: 24, x: -6, y: 4)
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
                Text(URL(fileURLWithPath: path).lastPathComponent)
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
                    title: L10n.tr("Video Stream", "视频流明细"),
                    icon: "film.stack",
                    tag: tel.isHardwareDecoding ? "HW" : "SW",
                    tagColor: tel.isHardwareDecoding ? .green : .orange
                ) {
                    let codecDesc = tel.videoCodecDescription.isEmpty
                        ? (player.videoCodec.isEmpty ? "—" : player.videoCodec.uppercased())
                        : tel.videoCodecDescription
                    inspectorRow(label: L10n.tr("Codec", "编码描述"), value: codecDesc)

                    let decoderText = tel.videoDecoderMode.isEmpty ? player.hwdecCurrent : tel.videoDecoderMode
                    inspectorRow(
                        label: L10n.tr("Decoder", "解码器"),
                        value: decoderText,
                        highlight: tel.isHardwareDecoding ? .green : .orange
                    )

                    if !tel.videoPixelFormat.isEmpty {
                        inspectorRow(label: L10n.tr("Pixel Format", "像素格式"), value: tel.videoPixelFormat)
                    }

                    if player.videoWidth > 0 {
                        inspectorRow(label: L10n.resolution, value: "\(player.videoWidth) × \(player.videoHeight)")
                    }

                    let exactFps = tel.videoExactFps > 0 ? tel.videoExactFps : player.videoFps
                    if exactFps > 0 {
                        inspectorRow(label: L10n.tr("Exact Frame Rate", "精确帧率"), value: String(format: "%.3f fps", exactFps))
                    }

                    if tel.videoBitrateBps > 0 {
                        inspectorRow(label: L10n.tr("Video Bitrate", "视频码率"), value: SilkMediaFormatHelper.formatBitrate(tel.videoBitrateBps))
                    }

                    let drText = tel.colorDynamicRange.isEmpty
                        ? (player.hdrFormatString.isEmpty ? "SDR" : player.hdrFormatString)
                        : tel.colorDynamicRange
                    inspectorRow(
                        label: L10n.tr("Dynamic Range", "动态范围"),
                        value: drText,
                        highlight: (player.isDolbyVision || player.isHDRContent) ? .orange : nil
                    )

                    if !tel.colorPrimaries.isEmpty {
                        inspectorRow(label: L10n.tr("Color Primaries", "色域标准"), value: tel.colorPrimaries)
                    }

                    if !tel.colorTransfer.isEmpty {
                        inspectorRow(label: L10n.tr("Transfer Curve", "传输曲线"), value: tel.colorTransfer)
                    }

                    if isFullDetail && !tel.colorSpaceName.isEmpty {
                        inspectorRow(label: L10n.tr("Color Matrix", "色彩矩阵"), value: tel.colorSpaceName)
                    }
                }
            }

            if !player.audioTracks.isEmpty || !tel.audioCodecDescription.isEmpty {
                let activeAudio = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })
                inspectorCard(
                    title: L10n.tr("Audio Stream", "音频流明细"),
                    icon: "hifispeaker.2",
                    tag: tel.audioChannelLayout.isEmpty ? nil : tel.audioChannelLayout,
                    tagColor: .cyan
                ) {
                    let aCodecDesc = tel.audioCodecDescription.isEmpty
                        ? (activeAudio?.codec.isEmpty == false ? activeAudio!.codec.uppercased() : "—")
                        : tel.audioCodecDescription
                    inspectorRow(label: L10n.tr("Codec", "编码描述"), value: aCodecDesc)

                    if !tel.audioOutputDriver.isEmpty {
                        inspectorRow(label: L10n.tr("Output Driver", "输出驱动"), value: tel.audioOutputDriver, highlight: .green)
                    }

                    if !tel.audioChannelLayout.isEmpty {
                        inspectorRow(label: L10n.tr("Channel Layout", "声道布局"), value: tel.audioChannelLayout)
                    }

                    if !tel.audioSampleFormat.isEmpty {
                        inspectorRow(label: L10n.tr("Sample Format", "采样格式"), value: tel.audioSampleFormat)
                    }

                    if tel.audioSampleRateHz > 0 {
                        inspectorRow(label: L10n.tr("Sample Rate", "采样率"), value: SilkMediaFormatHelper.formatSampleRate(tel.audioSampleRateHz))
                    }

                    if tel.audioBitrateBps > 0 {
                        inspectorRow(label: L10n.tr("Audio Bitrate", "音频码率"), value: SilkMediaFormatHelper.formatBitrate(tel.audioBitrateBps))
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
                title: L10n.tr("Playback Telemetry", "实时运行状态"),
                icon: "gauge.with.dots.needle.67percent",
                tag: player.isPlaying ? "LIVE" : "PAUSED",
                tagColor: player.isPlaying ? .green : .white.opacity(0.6)
            ) {
                let fpsText = (player.isPlaying && !player.isAudioOnly && tel.renderedFps > 0)
                    ? String(format: "%.2f fps", tel.renderedFps)
                    : "—"
                inspectorRow(label: L10n.tr("Render FPS", "当前渲染帧率"), value: fpsText)

                inspectorRow(
                    label: L10n.tr("Dropped Frames", "掉帧计数"),
                    value: "\(tel.droppedFrames)",
                    highlight: tel.droppedFrames > 0 ? .orange : .green
                )

                let bufText = "\(tel.bufferedVideoPackets) pkts (\(SilkMediaFormatHelper.formatByteCount(tel.bufferedVideoBytes)))"
                inspectorRow(label: L10n.tr("Video Buffer", "视频包缓冲"), value: bufText)

                let syncText = (player.isPlaying && !player.isAudioOnly)
                    ? String(format: "%+.1f ms", tel.avSyncDiffMs)
                    : "—"
                let syncColor: Color? = (player.isPlaying && !player.isAudioOnly)
                    ? (abs(tel.avSyncDiffMs) <= 25.0 ? .green : .orange)
                    : nil
                inspectorRow(label: L10n.tr("A/V Sync Diff", "音画同步差"), value: syncText, highlight: syncColor)

                let seekText = tel.lastSeekDurationMs.map { String(format: "%.0f ms", $0) } ?? "—"
                let seekColor: Color? = tel.lastSeekDurationMs.map { $0 > 120.0 ? .orange : .green }
                inspectorRow(label: L10n.tr("Last Seek Time", "最近 Seek 耗时"), value: seekText, highlight: seekColor)
            }

            if isFullDetail {
                inspectorCard(title: L10n.tr("Active Pipeline", "管线通道"), icon: "cpu") {
                    let decText = tel.videoDecoderMode.isEmpty ? player.hwdecCurrent : tel.videoDecoderMode
                    inspectorRow(
                        label: L10n.tr("Video Decode", "视频解码"),
                        value: decText,
                        highlight: tel.isHardwareDecoding ? .green : .orange
                    )
                    if !tel.audioOutputDriver.isEmpty {
                        inspectorRow(label: L10n.tr("Audio Output", "音频输出"), value: tel.audioOutputDriver)
                    }
                }
            }
        }
        .padding(isFullDetail ? 12 : 10)
    }

    @ViewBuilder
    private var inspectorCardsStack: some View {
        let isFullDetail = (displayTier == .full)
        VStack(alignment: .leading, spacing: isFullDetail ? 10 : 8) {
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
                    inspectorRow(label: L10n.tr("Frame Rate", "视频帧率"), value: String(format: "%.2f fps", player.videoFps))
                }

                let dynamicRangeValue: String = {
                    if player.isDolbyVision {
                        return player.hdrFormatString.isEmpty ? "Dolby Vision" : player.hdrFormatString
                    } else if player.isHDRContent {
                        return player.hdrFormatString.isEmpty ? "HDR10" : player.hdrFormatString
                    } else {
                        return isFullDetail ? "SDR (Standard Dynamic Range)" : "SDR"
                    }
                }()
                inspectorRow(
                    label: L10n.tr("Dynamic Range", "动态范围"),
                    value: dynamicRangeValue,
                    highlight: (player.isDolbyVision || player.isHDRContent) ? .orange : nil
                )

                if isFullDetail {
                    inspectorRow(
                        label: L10n.tr("Rendering Pipeline", "渲染管线"),
                        value: "Metal Hardware Direct (Zero-Copy)",
                        highlight: .green
                    )
                }

                if player.videoRotation != 0 {
                    inspectorRow(label: L10n.tr("Rotation", "画面旋转"), value: "\(player.videoRotation)°")
                }
                if !player.videoAspectRatio.isEmpty && player.videoAspectRatio != "auto" {
                    inspectorRow(label: L10n.aspectRatio, value: player.videoAspectRatio)
                }
                if player.speed != 1.0 {
                    inspectorRow(label: L10n.playbackSpeed, value: String(format: "%.2fx", player.speed))
                }
            }

            // Section 2: Audio & Subtitles
            inspectorCard(title: L10n.tr("Audio & Subtitles", "声音与字幕"), icon: "waveform") {
                HStack(alignment: .top, spacing: 8) {
                    Text(L10n.audioTrack)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.60))
                        .frame(width: 80, alignment: .leading)

                    Spacer()

                    Menu {
                        ForEach(player.audioTracks) { track in
                            Button(track.id == player.selectedAudioTrackId ? "✓ \(track.displayName)" : track.displayName) {
                                player.setAudioTrack(id: track.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            let activeName = player.audioTracks.first(where: { $0.id == player.selectedAudioTrackId })?.displayName ?? (player.audioTracks.isEmpty ? L10n.tr("No Audio", "无音频") : "#\(player.selectedAudioTrackId)")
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
                    inspectorRow(label: L10n.tr("Audio Codec", "音频编码"), value: selectedAudio.codec.uppercased())
                }

                HStack(alignment: .top, spacing: 8) {
                    Text(L10n.subtitles)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.60))
                        .frame(width: 80, alignment: .leading)

                    Spacer()

                    Menu {
                        Button("＋ " + L10n.loadExternalSubtitle) {
                            player.openSubtitleDialog()
                        }
                        Divider()
                        if player.subtitleTracks.isEmpty {
                            Text(L10n.tr("No Embedded Subtitles", "无内封字幕"))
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
                                Button(track.id == player.selectedSubtitleTrackId ? "✓ \(track.displayName)" : track.displayName) {
                                    player.setSubtitleTrack(id: track.id, notifyOSD: true)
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
                    inspectorRow(label: L10n.tr("Audio Engine", "音频引擎"), value: "Native CoreAudio (AudioQueue Low-Latency)")
                }
            }

            // Section 3: File Source (full detail shows path + Finder; focused shows filename only)
            if let path = player.currentFilePath {
                inspectorCard(title: L10n.tr("Media Source", "媒体文件源"), icon: "externaldrive.fill") {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(URL(fileURLWithPath: path).lastPathComponent)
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

                            HStack {
                                Spacer()
                                Button(action: {
                                    let url = URL(fileURLWithPath: path)
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                }) {
                                    HStack(spacing: 4) {
                                        SilkGlassSystemIcon("folder", size: 14, tint: .white.opacity(0.85))
                                        Text(L10n.tr("Finder", "访达"))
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
        .padding(isFullDetail ? 12 : 10)
    }

    private func inspectorCard<Content: View>(
        title: String,
        icon: String,
        tag: String? = nil,
        tagColor: Color = .cyan,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                SilkGlassSystemIcon(icon, size: 13.5, tint: .cyan)

                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))

                Spacer()

                if let tag = tag {
                    Text(tag)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(tagColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(tagColor.opacity(0.15)))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                content()
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
            )
        }
    }

    private func inspectorRow(label: String, value: String, highlight: Color? = nil) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundColor(.white.opacity(0.45))
            Spacer()
            Text(value)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(highlight ?? .white.opacity(0.88))
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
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

/// Standalone row view for each item in the playlist drawer to optimize SwiftUI type-checking.
private struct PlaylistItemRowView: View {
    let index: Int
    let item: PlaylistItem
    let isCurrent: Bool
    var isLastPlayed: Bool = false
    let isPlaying: Bool
    let isHovered: Bool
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
                            Text(L10n.tr("Last", "上次"))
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
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(isLight ? theme.pillSurface : Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .help(L10n.showInFinder)

            Button(action: onDelete) {
                SilkGlassSystemIcon("xmark", size: 11.5, tint: isLight ? theme.secondaryText : .white.opacity(0.70))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(isLight ? theme.pillSurface : Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .help(L10n.tr("Remove from Playlist", "从列表中移除"))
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

/// Floating Side Triangle Pull Tab Handle for toggling the playlist drawer
@MainActor
/// Three-sided border shape for drawer pull tab: top edge, left rounded edge, bottom edge.
/// Right edge is completely open (0 radius, flush against the window border).
struct DrawerHandleBorderShape: Shape {
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + cornerRadius, y: rect.minY))
        path.addArc(
            center: CGPoint(x: rect.minX + cornerRadius, y: rect.minY + cornerRadius),
            radius: cornerRadius,
            startAngle: .degrees(-90),
            endAngle: .degrees(180),
            clockwise: true
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - cornerRadius))
        path.addArc(
            center: CGPoint(x: rect.minX + cornerRadius, y: rect.maxY - cornerRadius),
            radius: cornerRadius,
            startAngle: .degrees(180),
            endAngle: .degrees(90),
            clockwise: true
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

/// Ultra-slender flattened indicator triangle: exactly 9.5pt height, 2.0pt depth
struct FlattenedIndicatorTriangle: Shape {
    let pointingLeft: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let h: CGFloat = 9.5
        let w: CGFloat = 2.0
        let cy = rect.midY
        let cx = rect.midX

        if pointingLeft {
            path.move(to: CGPoint(x: cx - w / 2, y: cy))
            path.addLine(to: CGPoint(x: cx + w / 2, y: cy - h / 2))
            path.addLine(to: CGPoint(x: cx + w / 2, y: cy + h / 2))
        } else {
            path.move(to: CGPoint(x: cx + w / 2, y: cy))
            path.addLine(to: CGPoint(x: cx - w / 2, y: cy - h / 2))
            path.addLine(to: CGPoint(x: cx - w / 2, y: cy + h / 2))
        }
        path.closeSubpath()
        return path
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
            .help(L10n.tr("Expand Playlist (P)", "展开播放列表 (P)"))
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

