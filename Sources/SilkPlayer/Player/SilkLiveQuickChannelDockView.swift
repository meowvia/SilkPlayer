import SwiftUI
import AppKit
import SilkCoreKit

public enum LiveQuickChannelDockLayout {
    public static let minimumBottomBarClearance: CGFloat = 10

    public static func shouldDisplayDock(
        isLiveStream: Bool,
        hasChannelContext: Bool,
        isHUDActive: Bool,
        isDrawerVisible: Bool,
        isDockVisible: Bool,
        isHoveringDock: Bool
    ) -> Bool {
        guard isLiveStream, hasChannelContext, isDockVisible, !isDrawerVisible else {
            return false
        }
        return isHUDActive || isHoveringDock
    }

    public static func trailingClearance(drawerWidth: CGFloat, isDrawerVisible: Bool) -> CGFloat {
        isDrawerVisible ? (drawerWidth + 20) : 0
    }

    public static func dockWidth(
        availableWidth: CGFloat,
        drawerWidth: CGFloat,
        isDrawerVisible: Bool
    ) -> CGFloat {
        let reservedTrailing = trailingClearance(drawerWidth: drawerWidth, isDrawerVisible: isDrawerVisible)
        let horizontalMargins: CGFloat = availableWidth < 600 ? 24 : 48
        return max(260, min(980, availableWidth - reservedTrailing - horizontalMargins))
    }

    public static func tileWidth(for tier: HUDLayoutTier) -> CGFloat {
        switch tier {
        case .expanded: return 172
        case .standard: return 156
        case .compact, .minimal: return 138
        }
    }
}

@MainActor
public struct SilkLiveQuickChannelDockView: View {
    @ObservedObject var player: PlayerCore
    @ObservedObject private var epgService = SilkLiveEPGService.shared

    let tier: HUDLayoutTier
    let availableWidth: CGFloat
    let onHoverChange: (Bool) -> Void
    let onInteraction: () -> Void
    let onClose: () -> Void

    @State private var selectedGroup: String = "__all__"
    @State private var hoveredChannelId: String? = nil

    private var channels: [SilkLiveChannel] {
        if !player.liveChannelsContext.isEmpty {
            return player.liveChannelsContext
        }
        if let current = player.currentLiveChannel {
            return [current]
        }
        return []
    }

    private var availableGroups: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for ch in channels {
            let group = ch.groupName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !group.isEmpty, !seen.contains(group) else { continue }
            seen.insert(group)
            result.append(group)
        }
        return result
    }

    private var hasFavorites: Bool {
        channels.contains(where: \.isFavorite)
    }

    private var filteredChannels: [SilkLiveChannel] {
        if selectedGroup == "__favorites__" {
            let favs = channels.filter(\.isFavorite)
            return favs.isEmpty ? channels : favs
        }
        if selectedGroup == "__all__" || !availableGroups.contains(selectedGroup) {
            return channels
        }
        return channels.filter { $0.groupName == selectedGroup }
    }

    public var body: some View {
        let drawerWidth = PlaylistDrawerDimensions.drawerWidth(for: availableWidth, isFullscreen: player.isFullscreen)
        let maxDockW = LiveQuickChannelDockLayout.dockWidth(
            availableWidth: availableWidth,
            drawerWidth: drawerWidth,
            isDrawerVisible: player.isPlaylistDrawerVisible
        )
        let trailingAvoidance = LiveQuickChannelDockLayout.trailingClearance(
            drawerWidth: drawerWidth,
            isDrawerVisible: player.isPlaylistDrawerVisible
        )
        let tileW = LiveQuickChannelDockLayout.tileWidth(for: tier)
        let tileH: CGFloat = tier == .minimal ? 56 : 64
        let _ = epgService.snapshotVersion

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(red: 0.94, green: 0.25, blue: 0.25))
                        .frame(width: 6, height: 6)
                    Text(L10n.localized("silk.app.ui.channel_dock", defaultValue: "Channels"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.92))
                }

                if availableGroups.count > 1 || hasFavorites {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            dockGroupPill(
                                title: L10n.localized("silk.app.ui.all", defaultValue: "All"),
                                value: "__all__"
                            )
                            if hasFavorites {
                                dockGroupPill(
                                    title: L10n.localized("silk.app.ui.favorites", defaultValue: "Favorites"),
                                    value: "__favorites__"
                                )
                            }
                            ForEach(availableGroups, id: \.self) { group in
                                dockGroupPill(
                                    title: SilkLivePlaylistParser.localizedGroupName(group),
                                    value: group
                                )
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Spacer(minLength: 4)
                }

                Text("C")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.white.opacity(0.08)))

                Button(action: onClose) {
                    SilkGlassSystemIcon("xmark", size: 10.5, tint: .white.opacity(0.75))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .focusable(false)
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 9) {
                        ForEach(filteredChannels) { channel in
                            let isCurrent = channel.id == player.currentLiveChannel?.id
                            let isHovered = hoveredChannelId == channel.id
                            let snapshot = epgService.snapshot(for: channel)
                            dockChannelTile(
                                channel: channel,
                                isCurrent: isCurrent,
                                isHovered: isHovered,
                                epgSnapshot: snapshot,
                                width: tileW,
                                height: tileH
                            )
                            .id(channel.id)
                            .onTapGesture {
                                onInteraction()
                                player.switchLiveChannel(to: channel)
                            }
                            .onHover { inside in
                                hoveredChannelId = inside ? channel.id : (hoveredChannelId == channel.id ? nil : hoveredChannelId)
                            }
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 2)
                }
                .onAppear {
                    if let currentId = player.currentLiveChannel?.id {
                        proxy.scrollTo(currentId, anchor: .center)
                    }
                }
                .onChange(of: player.currentLiveChannel?.id) { _, newId in
                    if let newId {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo(newId, anchor: .center)
                        }
                    }
                }
            }
            .frame(height: tileH + 4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: maxDockW)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.black.opacity(0.62))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 8)
        .padding(.trailing, trailingAvoidance)
        .onHover { hovering in
            onHoverChange(hovering)
        }
    }

    private func dockGroupPill(title: String, value: String) -> some View {
        let isSelected = selectedGroup == value || (value == "__all__" && selectedGroup != "__favorites__" && !availableGroups.contains(selectedGroup))
        return Button {
            onInteraction()
            selectedGroup = value
        } label: {
            Text(title)
                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                .foregroundColor(isSelected ? .cyan : .white.opacity(0.72))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(isSelected ? Color.cyan.opacity(0.20) : Color.white.opacity(0.08))
                )
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .focusable(false)
    }

    private func dockChannelTile(
        channel: SilkLiveChannel,
        isCurrent: Bool,
        isHovered: Bool,
        epgSnapshot: SilkLiveChannelEPGSnapshot?,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let secondaryText: String = {
            if let cur = epgSnapshot?.current {
                return cur.title
            }
            let grp = channel.localizedGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
            return grp.isEmpty ? L10n.localizedFormat("silk.app.plural.live_routes", defaultFormat: "%lld routes", channel.streams.count) : grp
        }()

        let logoSize: CGFloat = height >= 60 ? 34 : 28
        let titleWeight: Font.Weight = isCurrent ? .semibold : .medium
        let titleColor: Color = isCurrent ? .cyan : .white.opacity(0.94)
        let tileFill: Color = isCurrent ? Color.cyan.opacity(0.18) : (isHovered ? Color.white.opacity(0.14) : Color.white.opacity(0.07))
        let tileStroke: Color = isCurrent ? Color.cyan.opacity(0.75) : (isHovered ? Color.white.opacity(0.32) : Color.white.opacity(0.10))
        let strokeWidth: CGFloat = isCurrent ? 1.1 : 0.75
        let tileScale: CGFloat = isHovered ? 1.02 : 1.0
        let tileShape = RoundedRectangle(cornerRadius: 11, style: .continuous)

        return HStack(spacing: 8) {
            SilkLiveChannelLogoView(
                channel: channel,
                theme: .shenghui,
                size: logoSize,
                cornerRadius: 7
            )

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 4) {
                    if isCurrent {
                        Circle()
                            .fill(Color.cyan)
                            .frame(width: 5, height: 5)
                    }
                    Text(channel.name)
                        .font(.system(size: 11.5, weight: titleWeight))
                        .foregroundColor(titleColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Text(secondaryText)
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.60))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 9)
        .frame(width: width, height: height, alignment: .leading)
        .background(tileShape.fill(tileFill))
        .overlay(tileShape.strokeBorder(tileStroke, lineWidth: strokeWidth))
        .scaleEffect(tileScale)
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .contentShape(tileShape)
    }
}
