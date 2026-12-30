import SwiftUI
import AppKit
import UniformTypeIdentifiers
import SilkCoreKit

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

enum PlaylistDropEdge: Equatable {
    case top
    case bottom
}

struct PlaylistDropTarget: Equatable {
    let itemID: UUID
    let edge: PlaylistDropEdge
}

struct PlaylistRowDropDelegate: DropDelegate {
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
struct PlaylistItemRowView: View {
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

    var isLight: Bool {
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
struct LiveChannelDrawerRowView: View {
    let channel: SilkLiveChannel
    let isCurrent: Bool
    let isHovered: Bool
    var theme: SilkLibraryTheme = .shenghui
    var epgSnapshot: SilkLiveChannelEPGSnapshot? = nil
    let onSelect: () -> Void
    let onHoverChange: (Bool) -> Void

    var isLight: Bool {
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

    @AppStorage(SilkLibraryTheme.userDefaultsKey) var selectedThemeRaw: String = SilkLibraryTheme.shenghui.rawValue

    var theme: SilkLibraryTheme {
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

    var isHovered: Bool = false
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

