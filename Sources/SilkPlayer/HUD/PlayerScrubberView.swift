import SwiftUI
import AppKit
import SilkCoreKit

// MARK: - Playback Mode Toggle Button
@MainActor
public struct PlaybackModeButton: View {
    var playlist: PlaylistManager
    @State private var isHovered: Bool = false

    public init(playlist: PlaylistManager = PlaylistManager.shared) {
        self.playlist = playlist
    }

    public var body: some View {
        Button(action: {
            playlist.togglePlaybackMode()
        }) {
            SilkGlassSystemIcon(
                playlist.playbackMode.iconName,
                size: 19,
                tint: playlist.playbackMode == .sequential ? .white.opacity(0.90) : .cyan.opacity(0.98)
            )
            .frame(width: 30, height: 30)
            .background(
                Circle()
                    .fill(Color.white.opacity(isHovered ? 0.14 : (playlist.playbackMode == .sequential ? 0.0 : 0.10)))
            )
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovered ? 1.08 : 1.0)
        .animation(.spring(response: 0.20, dampingFraction: 0.75), value: isHovered)
        .onHover { isHovered = $0 }
        .hudTooltip(
            L10n.localizedFormat(
                "silk.app.fmt.playback_mode_tooltip",
                defaultFormat: "Playback Mode: %@ (Click to switch)",
                playlist.playbackMode.title
            ),
            edge: .top,
            horizontalAlignment: .leading
        )
    }
}

// MARK: - Isolated Progress Section with Millisecond Magnetic Snap
@MainActor
public struct PlayerProgressSection: View {
    @ObservedObject var player: PlayerCore
    var clock: PlayerClock
    var playlist: PlaylistManager
    var tier: HUDLayoutTier = .expanded
    var showsHoverPreview: Bool = true
    var compactScrubberHeight: CGFloat? = nil
    @ObservedObject private var epgService = SilkLiveEPGService.shared
    @State private var showRemainingTime: Bool = false
    @State private var isLiveRoutePopoverPresented: Bool = false
    @AppStorage(SilkLibraryTheme.userDefaultsKey) private var selectedThemeRaw: String = SilkLibraryTheme.shenghui.rawValue

    private var activeTheme: SilkLibraryTheme {
        SilkLibraryTheme(rawValue: selectedThemeRaw) ?? .shenghui
    }
    private var isLightMusicMode: Bool {
        player.isAudioOnly && activeTheme.isLight
    }

    public init(
        player: PlayerCore,
        clock: PlayerClock,
        playlist: PlaylistManager = PlaylistManager.shared,
        tier: HUDLayoutTier = .expanded,
        showsHoverPreview: Bool = true,
        compactScrubberHeight: CGFloat? = nil
    ) {
        self.player = player
        self.clock = clock
        self.playlist = playlist
        self.tier = tier
        self.showsHoverPreview = showsHoverPreview
        self.compactScrubberHeight = compactScrubberHeight
    }

    public var body: some View {
        if player.isLiveStream {
            liveStatusBottomBar
                .frame(height: compactScrubberHeight ?? 24)
        } else {
            HStack(spacing: tier == .minimal ? 6 : 8) {
                // Elapsed Time
                Text(formatPlaybackTime(player.isScrubbing ? player.scrubTime : clock.currentTime))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(isLightMusicMode ? activeTheme.secondaryText : .white.opacity(0.95))
                    .shadow(color: isLightMusicMode ? .clear : .black.opacity(0.65), radius: 2, x: 0, y: 1)
                    .frame(minWidth: tier == .minimal ? 38 : 46, alignment: .trailing)

                // Progress Bar Scrubber
                PlayerScrubberView(
                    player: player,
                    clock: clock,
                    showsHoverPreview: showsHoverPreview,
                    compactHeight: compactScrubberHeight
                )

                // Clickable Duration / Remaining Time Toggle
                Button(action: { showRemainingTime.toggle() }) {
                    Text(formattedRightTime)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(
                            showRemainingTime
                                ? (isLightMusicMode ? activeTheme.accentColor : .cyan.opacity(0.98))
                                : (isLightMusicMode ? activeTheme.secondaryText : .white.opacity(0.92))
                        )
                        .shadow(color: isLightMusicMode ? .clear : .black.opacity(0.60), radius: 2, x: 0, y: 1)
                        .frame(minWidth: tier == .minimal ? 38 : 46, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(showRemainingTime ? L10n.localized("silk.app.ui.click_to_show_total_duration", defaultValue: "Click to show total duration") : L10n.localized("silk.app.ui.click_to_show_remaining_countdown", defaultValue: "Click to show remaining countdown"))
            }
        }
    }

    private var formattedRightTime: String {
        if showRemainingTime {
            let current = player.isScrubbing ? player.scrubTime : clock.currentTime
            let remaining = max(0, clock.duration - current)
            return "-\(formatPlaybackTime(remaining))"
        } else {
            return formatPlaybackTime(clock.duration)
        }
    }

    @ViewBuilder
    private var liveStatusBottomBar: some View {
        HStack(spacing: tier == .minimal ? 6 : 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color(red: 0.94, green: 0.25, blue: 0.25))
                    .frame(width: 7, height: 7)
                Text("LIVE")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .tracking(0.6)
                    .foregroundColor(.white.opacity(0.96))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.45))
                    .overlay(
                        Capsule()
                            .strokeBorder(Color(red: 0.94, green: 0.25, blue: 0.25).opacity(0.55), lineWidth: 0.8)
                    )
            )
            .fixedSize()

            if let channel = player.currentLiveChannel {
                let _ = epgService.snapshotVersion
                let epgSnapshot = epgService.snapshot(for: channel)
                if tier != .minimal {
                    SilkLiveChannelLogoView(
                        channel: channel,
                        theme: .shenghui,
                        size: 20,
                        cornerRadius: 4
                    )
                }

                Text(channel.name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white.opacity(0.94))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .shadow(color: .black.opacity(0.55), radius: 2, x: 0, y: 1)

                liveLineSwitcherCapsule(channel: channel)
                    .fixedSize()

                if (tier == .expanded || tier == .standard),
                   let currentProgram = epgSnapshot?.current {
                    Text(currentProgram.title)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundColor(.white.opacity(0.76))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: tier == .expanded ? 220 : 130, alignment: .leading)
                        .help(liveEPGHelpText(current: currentProgram, next: epgSnapshot?.next))
                }
            } else if !player.mediaTitle.isEmpty {
                Text(player.mediaTitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white.opacity(0.90))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .shadow(color: .black.opacity(0.55), radius: 2, x: 0, y: 1)
            }

            if tier != .minimal {
                Capsule()
                    .fill(Color.white.opacity(0.16))
                    .frame(minWidth: 16, maxWidth: .infinity, minHeight: 2.5, maxHeight: 2.5)
                    .overlay(
                        GeometryReader { geo in
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [Color(red: 0.94, green: 0.25, blue: 0.25).opacity(0.75), Color.cyan.opacity(0.65)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(12, geo.size.width), height: 2.5)
                        }
                    )
                    .allowsHitTesting(false)
            } else {
                Spacer(minLength: 4)
            }

            Text(formatPlaybackTime(player.liveElapsedSeconds))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(.white.opacity(0.92))
                .shadow(color: .black.opacity(0.60), radius: 2, x: 0, y: 1)
                .fixedSize()
        }
    }

    private func liveEPGHelpText(current: SilkLiveEPGProgram, next: SilkLiveEPGProgram?) -> String {
        let curLine = "\(current.formattedTimeRange()) \(current.title)"
        guard let next else { return curLine }
        let nextPrefix = L10n.localized("silk.app.ui.epg_next", defaultValue: "Next")
        return "\(curLine)\n\(nextPrefix): \(next.formattedTimeRange()) \(next.title)"
    }

    @ViewBuilder
    private func liveLineSwitcherCapsule(channel: SilkLiveChannel) -> some View {
        let streams = channel.orderedStreamsForPlayback(preferredStreamId: player.currentLiveStream?.id)
        let activeStream = player.currentLiveStream ?? streams.first
        let lineLabel = activeStream?.label ?? L10n.localized("silk.app.ui.line_1", defaultValue: "Line 1")

        Button {
            isLiveRoutePopoverPresented.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(lineLabel)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.cyan.opacity(0.96))
                    .lineLimit(1)
                if streams.count > 1 {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundColor(.cyan.opacity(0.80))
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.45))
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.cyan.opacity(0.45), lineWidth: 0.8)
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isLiveRoutePopoverPresented, arrowEdge: .top) {
            liveRoutePopoverContent(channel: channel, streams: streams, activeStream: activeStream)
                .background(HUDPopoverDarkAppearanceAnchor())
                .preferredColorScheme(.dark)
                .environment(\.colorScheme, .dark)
        }
    }

    private func liveRoutePopoverContent(
        channel: SilkLiveChannel,
        streams: [SilkLiveStreamRoute],
        activeStream: SilkLiveStreamRoute?
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(L10n.localized("silk.app.ui.signal_routes", defaultValue: "Signal Routes"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer()
                Text("\(streams.count)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)

            Divider()

            ForEach(Array(streams.enumerated()), id: \.element.id) { index, route in
                let isSelected = route.id == activeStream?.id
                Button {
                    isLiveRoutePopoverPresented = false
                    player.switchLiveRoute(route)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12))
                            .foregroundColor(isSelected ? .accentColor : .secondary.opacity(0.6))

                        VStack(alignment: .leading, spacing: 1) {
                            Text(route.label.isEmpty ? L10n.localizedFormat("silk.app.fmt.line_index", defaultFormat: "Line %lld", index + 1) : route.localizedLabel)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                .foregroundColor(.primary)
                            if let spec = routeSpecSummary(route) {
                                Text(spec)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Divider()

            Button {
                isLiveRoutePopoverPresented = false
                player.reconnectCurrentStream()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                    Text(L10n.localized("silk.app.ui.reconnect_current_route_r", defaultValue: "Reconnect Current Route (R)"))
                        .font(.system(size: 11.5, weight: .medium))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(6)
        .frame(minWidth: 210, maxWidth: 280)
    }

    private func routeSpecSummary(_ route: SilkLiveStreamRoute) -> String? {
        var parts: [String] = []
        if let w = route.resolutionWidth, let h = route.resolutionHeight, w > 0, h > 0 {
            parts.append("\(w)x\(h)")
        }
        if let codec = route.videoCodec, !codec.isEmpty {
            parts.append(codec.uppercased())
        }
        if let ms = route.lastLatencyMs, ms >= 0 {
            parts.append("\(ms)ms")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Interactive Progress Bar Scrubber (Continuous Precision)
@MainActor
public struct PlayerScrubberView: View {
    @ObservedObject var player: PlayerCore
    var clock: PlayerClock
    var showsHoverPreview: Bool = true
    var compactHeight: CGFloat? = nil
    @ObservedObject private var thumbnailEngine = SilkThumbnailEngine.shared
    @AppStorage(SilkLibraryTheme.userDefaultsKey) private var selectedThemeRaw: String = SilkLibraryTheme.shenghui.rawValue

    private var activeTheme: SilkLibraryTheme {
        SilkLibraryTheme(rawValue: selectedThemeRaw) ?? .shenghui
    }
    private var isLightMusicMode: Bool {
        player.isAudioOnly && activeTheme.isLight
    }

    @State private var isHovered: Bool = false
    @State private var hoverLocationX: CGFloat? = nil
    @State private var lastHoverRequestedTime: Double = -1.0
    @State private var hoverDebounceTask: Task<Void, Never>? = nil

    private static let bufferGradient = Gradient(colors: [
        Color.white.opacity(0.40),
        Color.white.opacity(0.36)
    ])
    private static let bufferExpandedGradient = Gradient(colors: [
        Color.white.opacity(0.54),
        Color.white.opacity(0.48)
    ])
    private static let hoverGradient = Gradient(colors: [
        Color.white.opacity(0.26),
        Color.white.opacity(0.14)
    ])
    private static let playedGradient = Gradient(colors: [
        Color.cyan.opacity(0.95),
        Color.blue.opacity(0.80)
    ])
    private static let videoRestingPlayedGradient = Gradient(colors: [
        Color(red: 0.38, green: 0.72, blue: 0.84).opacity(0.56),
        Color(red: 0.26, green: 0.54, blue: 0.78).opacity(0.48)
    ])
    private static let videoActivePlayedGradient = Gradient(colors: [
        Color(red: 0.38, green: 0.82, blue: 0.94).opacity(0.90),
        Color(red: 0.24, green: 0.62, blue: 0.88).opacity(0.84)
    ])
    private static let warmPlayedGradient = Gradient(colors: [
        Color(red: 0.88, green: 0.48, blue: 0.20),
        Color(red: 0.78, green: 0.40, blue: 0.18)
    ])

    public init(
        player: PlayerCore,
        clock: PlayerClock,
        showsHoverPreview: Bool = true,
        compactHeight: CGFloat? = nil
    ) {
        self.player = player
        self.clock = clock
        self.showsHoverPreview = showsHoverPreview
        self.compactHeight = compactHeight
    }

    public var body: some View {
        GeometryReader { geometry in
            let totalWidth = geometry.size.width
            let progress = currentProgress(totalWidth: totalWidth)
            let isExpanded = isHovered || player.isScrubbing
            let isAudio = player.isAudioOnly
            let trackHeight: CGFloat = isAudio ? (isExpanded ? 7.5 : 4.5) : (isExpanded ? 5.5 : 3.0)
            let currentKnobWidth = knobWidth(isExpanded: isExpanded, isAudio: isAudio)
            let currentKnobRadius = knobRadius(isExpanded: isExpanded, isAudio: isAudio)
            let currentTravelSpan = travelSpan(totalWidth: totalWidth, isExpanded: isExpanded, isAudio: isAudio)
            let currentKnobX = knobCenterX(progress: progress, totalWidth: totalWidth, isExpanded: isExpanded, isAudio: isAudio)

            let bufferWidth: CGFloat = {
                guard player.isRemoteStream, !player.isLiveStream, clock.duration > 0, player.cachedDuration > 0.1 else { return 0 }
                let current = player.isScrubbing ? player.scrubTime : clock.currentTime
                let bufferedEnd = min(clock.duration, current + player.cachedDuration)
                let bufferFraction = CGFloat(max(0.0, min(1.0, bufferedEnd / clock.duration)))
                return max(0, min(totalWidth, currentKnobRadius + bufferFraction * currentTravelSpan))
            }()
            let hoverX = (!player.isScrubbing && clock.duration > 0) ? hoverLocationX : nil
            let isSpeedAltered = (player.speed != 1.0 || player.isFastForwarding2x)
            let chapterPositions: [CGFloat] = {
                guard clock.duration > 0, !player.chapters.isEmpty else { return [] }
                return player.chapters.compactMap { chapter in
                    let fraction = CGFloat(max(0.0, min(1.0, chapter.time / clock.duration)))
                    guard fraction > 0.01 && fraction < 0.99 else { return nil }
                    return currentKnobRadius + fraction * currentTravelSpan
                }
            }()

            let playedWidth = max(0, min(totalWidth, currentKnobX))

            ZStack(alignment: .leading) {
                // 1-5. Track background, buffer, hover span, chapter markers, and played fill in one Canvas
                Canvas(opaque: false, rendersAsynchronously: false) { graphics, size in
                    let trackY = (size.height - trackHeight) * 0.5
                    let baseRect = CGRect(x: 0, y: trackY, width: size.width, height: trackHeight)
                    let basePath = Path(roundedRect: baseRect, cornerRadius: trackHeight * 0.5)
                    if isLightMusicMode {
                        let lightTrackColor = activeTheme == .qingci ? Color(red: 0.863, green: 0.906, blue: 0.894) : Color(red: 0.894, green: 0.827, blue: 0.749)
                        graphics.fill(basePath, with: .color(lightTrackColor))
                    } else if isAudio {
                        graphics.fill(basePath, with: .color(Color.black.opacity(0.35)))
                        graphics.fill(basePath, with: .color(Color.white.opacity(0.24)))
                    } else {
                        graphics.fill(basePath, with: .color(Color.black.opacity(isExpanded ? 0.34 : 0.24)))
                        graphics.fill(basePath, with: .color(Color.white.opacity(isExpanded ? 0.24 : 0.14)))
                    }

                    if bufferWidth > 0 {
                        let rect = CGRect(x: 0, y: trackY, width: bufferWidth, height: trackHeight)
                        let activeBufferFill: GraphicsContext.Shading = isLightMusicMode
                            ? .color(Color.black.opacity(0.18))
                            : .linearGradient(
                                isExpanded ? Self.bufferExpandedGradient : Self.bufferGradient,
                                startPoint: CGPoint(x: rect.minX, y: rect.midY),
                                endPoint: CGPoint(x: rect.maxX, y: rect.midY)
                            )
                        graphics.fill(
                            Path(roundedRect: rect, cornerRadius: min(trackHeight, bufferWidth) * 0.5),
                            with: activeBufferFill
                        )
                    }

                    if let rawHoverX = hoverX {
                        let clampedHoverX = max(currentKnobRadius, min(size.width - currentKnobRadius, rawHoverX))
                        if isSpeedAltered {
                            let pillWidth = max(10, currentKnobRadius * 2.2)
                            let rect = CGRect(
                                x: clampedHoverX - pillWidth * 0.5,
                                y: trackY,
                                width: pillWidth,
                                height: trackHeight
                            )
                            graphics.fill(
                                Path(roundedRect: rect, cornerRadius: trackHeight * 0.5),
                                with: .color(Color.white.opacity(0.32))
                            )
                        } else {
                            let spanStart = min(currentKnobX, clampedHoverX)
                            let spanWidth = max(0, abs(clampedHoverX - currentKnobX))
                            if spanWidth > 0 {
                                let rect = CGRect(x: spanStart, y: trackY, width: spanWidth, height: trackHeight)
                                graphics.fill(
                                    Path(roundedRect: rect, cornerRadius: min(trackHeight, spanWidth) * 0.5),
                                    with: .linearGradient(
                                        Self.hoverGradient,
                                        startPoint: CGPoint(x: rect.minX, y: rect.midY),
                                        endPoint: CGPoint(x: rect.maxX, y: rect.midY)
                                    )
                                )
                            }
                        }
                    }

                    if playedWidth > 0 {
                        let rect = CGRect(x: 0, y: trackY, width: playedWidth, height: trackHeight)
                        let lightPlayedGradient = Gradient(colors: [
                            activeTheme.accentColor.opacity(0.82),
                            activeTheme.accentColor
                        ])
                        let activeGradient: Gradient = isLightMusicMode
                            ? lightPlayedGradient
                            : (isAudio ? Self.playedGradient : (isExpanded ? Self.videoActivePlayedGradient : Self.videoRestingPlayedGradient))
                        graphics.fill(
                            Path(roundedRect: rect, cornerRadius: min(trackHeight, playedWidth) * 0.5),
                            with: .linearGradient(
                                activeGradient,
                                startPoint: CGPoint(x: rect.minX, y: rect.midY),
                                endPoint: CGPoint(x: rect.maxX, y: rect.midY)
                            )
                        )
                    }

                    if !chapterPositions.isEmpty {
                        let markerHeight = trackHeight + 2.0
                        let markerY = (size.height - markerHeight) * 0.5
                        for markX in chapterPositions {
                            graphics.fill(
                                Path(CGRect(x: markX - 1.25, y: markerY, width: 2.5, height: markerHeight)),
                                with: .color(Color.black.opacity(0.35))
                            )
                            graphics.fill(
                                Path(CGRect(x: markX - 0.75, y: markerY, width: 1.5, height: markerHeight)),
                                with: .color(Color.white.opacity(0.60))
                            )
                        }
                    }

                }
                .frame(width: totalWidth, height: geometry.size.height)

                // 6. Scrub Knob (Centered at knobCenterX: vertical bar in video mode, circle in music mode)
                if isAudio {
                    Circle()
                        .fill(Color.white)
                        .overlay(
                            Circle()
                                .strokeBorder(isLightMusicMode ? activeTheme.accentColor.opacity(0.85) : Color.cyan.opacity(0.85), lineWidth: isExpanded ? 1.0 : 0.5)
                        )
                        .shadow(color: Color.black.opacity(0.35), radius: isExpanded ? 4 : 2, x: 0, y: 1)
                        .frame(width: currentKnobWidth, height: currentKnobWidth)
                        .position(x: currentKnobX, y: geometry.size.height / 2.0)
                } else {
                    let thumbHeight: CGFloat = isExpanded ? 14.0 : 10.0
                    RoundedRectangle(cornerRadius: currentKnobWidth * 0.5, style: .continuous)
                        .fill(Color.white.opacity(isExpanded ? 0.96 : 0.78))
                        .overlay(
                            RoundedRectangle(cornerRadius: currentKnobWidth * 0.5, style: .continuous)
                                .strokeBorder(Color.cyan.opacity(isExpanded ? 0.55 : 0.0), lineWidth: 0.6)
                        )
                        .shadow(color: Color.black.opacity(isExpanded ? 0.42 : 0.25), radius: isExpanded ? 3 : 1.5, x: 0, y: 1)
                        .frame(width: currentKnobWidth, height: thumbHeight)
                        .position(x: currentKnobX, y: geometry.size.height / 2.0)
                }

                // 7. Hover / Scrub Floating Preview Card with I-Frame Thumbnail & High-Precision Timestamp
                if showsHoverPreview, clock.duration > 0, (isHovered || player.isScrubbing) {
                    let hoverSpan = travelSpan(totalWidth: totalWidth, isExpanded: true, isAudio: isAudio)
                    let activeAnchorX = player.isScrubbing ? currentKnobX : (hoverLocationX != nil ? max(currentKnobRadius, min(totalWidth - currentKnobRadius, hoverLocationX!)) : currentKnobX)
                    let activeFraction = fraction(for: activeAnchorX, totalWidth: totalWidth, isExpanded: isExpanded, isAudio: isAudio)
                    let rawHoverTime = max(0.0, min(clock.duration, activeFraction * clock.duration))
                    let displayTime = player.isScrubbing
                        ? player.scrubTime
                        : Self.snapTimeByPixel(rawTime: rawHoverTime, duration: clock.duration, travelSpan: hoverSpan, chapters: player.chapters)
                    let activeChapter = player.chapters.last(where: { $0.time <= displayTime + 0.001 })
                    let chapterTitle: String? = activeChapter?.title

                    let isVertical = player.isEffectiveVertical
                    let cardHalfWidth: CGFloat = (isVertical || player.transform.isPerpendicular) ? 42 : 85
                    let clampedCenterX = max(cardHalfWidth + 10, min(totalWidth - cardHalfWidth - 10, activeAnchorX))

                    ScrubberHoverCardView(
                        thumbnail: thumbnailEngine.activeThumbnail,
                        isLoading: (player.isScrubbing && (max(player.videoWidth, player.displayVideoWidth) >= 3600 || player.videoCodec.localizedCaseInsensitiveContains("av1"))) ? false : thumbnailEngine.isLoading,
                        time: displayTime,
                        chapterTitle: chapterTitle,
                        transform: player.transform,
                        isVertical: isVertical
                    )
                    .position(x: clampedCenterX, y: (isVertical || player.transform.isPerpendicular) ? -86 : -72)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    withAnimation(.spring(response: 0.18, dampingFraction: 0.75)) {
                        isHovered = true
                        hoverLocationX = location.x
                    }
                    if showsHoverPreview, clock.duration > 0 {
                        let hoverSpan = travelSpan(totalWidth: geometry.size.width, isExpanded: true, isAudio: isAudio)
                        let activeFraction = fraction(for: location.x, totalWidth: geometry.size.width, isExpanded: true, isAudio: isAudio)
                        let rawTargetTime = max(0.0, min(clock.duration, activeFraction * clock.duration))
                        let snappedTargetTime = Self.snapTimeByPixel(
                            rawTime: rawTargetTime,
                            duration: clock.duration,
                            travelSpan: hoverSpan,
                            chapters: player.chapters
                        )
                        let isSnappedJump = (snappedTargetTime != rawTargetTime) && abs(snappedTargetTime - lastHoverRequestedTime) > 0.001
                        if abs(snappedTargetTime - lastHoverRequestedTime) >= 0.05 || isSnappedJump {
                            let isInitialLanding = (lastHoverRequestedTime < 0)
                            lastHoverRequestedTime = snappedTargetTime
                            hoverDebounceTask?.cancel()
                            if isInitialLanding {
                                thumbnailEngine.requestThumbnail(for: player.currentFilePath, at: snappedTargetTime, streamOptions: player.currentStreamOptions)
                            } else {
                                hoverDebounceTask = Task { @MainActor in
                                    try? await Task.sleep(nanoseconds: 35_000_000)
                                    guard !Task.isCancelled else { return }
                                    thumbnailEngine.requestThumbnail(for: player.currentFilePath, at: snappedTargetTime, streamOptions: player.currentStreamOptions)
                                }
                            }
                        }
                    }
                case .ended:
                    hoverDebounceTask?.cancel()
                    hoverDebounceTask = nil
                    lastHoverRequestedTime = -1.0
                    withAnimation(.spring(response: 0.18, dampingFraction: 0.75)) {
                        isHovered = false
                        hoverLocationX = nil
                    }
                    if showsHoverPreview, !player.isScrubbing {
                        thumbnailEngine.clearCurrent()
                    }
                }
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !player.isScrubbing {
                            player.startScrubbing()
                        }
                        let dragSpan = travelSpan(totalWidth: geometry.size.width, isExpanded: true, isAudio: isAudio)
                        let dragFraction = fraction(for: value.location.x, totalWidth: geometry.size.width, isExpanded: true, isAudio: isAudio)
                        let rawTime = max(0.0, min(clock.duration, dragFraction * clock.duration))
                        let targetTime = Self.snapTimeByPixel(
                            rawTime: rawTime,
                            duration: clock.duration,
                            travelSpan: dragSpan,
                            chapters: player.chapters
                        )
                        player.updateScrubbing(to: targetTime)
                        if showsHoverPreview, abs(targetTime - lastHoverRequestedTime) >= 0.05 {
                            let isInitialScrub = (lastHoverRequestedTime < 0)
                            lastHoverRequestedTime = targetTime
                            hoverDebounceTask?.cancel()
                            if isInitialScrub {
                                thumbnailEngine.requestThumbnail(for: player.currentFilePath, at: targetTime, streamOptions: player.currentStreamOptions)
                            } else {
                                hoverDebounceTask = Task { @MainActor in
                                    try? await Task.sleep(nanoseconds: 35_000_000)
                                    guard !Task.isCancelled else { return }
                                    thumbnailEngine.requestThumbnail(for: player.currentFilePath, at: targetTime, streamOptions: player.currentStreamOptions)
                                }
                            }
                        }
                    }
                    .onEnded { value in
                        hoverDebounceTask?.cancel()
                        hoverDebounceTask = nil
                        lastHoverRequestedTime = -1.0
                        let dragSpan = travelSpan(totalWidth: geometry.size.width, isExpanded: true, isAudio: isAudio)
                        let dragFraction = fraction(for: value.location.x, totalWidth: geometry.size.width, isExpanded: true, isAudio: isAudio)
                        let rawTime = max(0.0, min(clock.duration, dragFraction * clock.duration))
                        let targetTime = Self.snapTimeByPixel(
                            rawTime: rawTime,
                            duration: clock.duration,
                            travelSpan: dragSpan,
                            chapters: player.chapters
                        )
                        player.finishScrubbing(to: targetTime)
                        if showsHoverPreview, !isHovered {
                            thumbnailEngine.clearCurrent()
                        }
                    }
            )
            .animation(.spring(response: 0.22, dampingFraction: 0.75), value: isExpanded)
        }
        .frame(height: compactHeight ?? (player.isAudioOnly ? 32 : 22))
    }

    // MARK: - Knob Geometry and Physical Center Kinematics
    private func knobWidth(isExpanded: Bool, isAudio: Bool) -> CGFloat {
        if isAudio {
            return isExpanded ? 15.0 : 9.5
        }
        return isExpanded ? 4.0 : 2.5
    }

    private func knobRadius(isExpanded: Bool, isAudio: Bool) -> CGFloat {
        knobWidth(isExpanded: isExpanded, isAudio: isAudio) / 2.0
    }

    private func travelSpan(totalWidth: CGFloat, isExpanded: Bool, isAudio: Bool) -> CGFloat {
        max(1.0, totalWidth - knobWidth(isExpanded: isExpanded, isAudio: isAudio))
    }

    private func knobCenterX(progress: CGFloat, totalWidth: CGFloat, isExpanded: Bool, isAudio: Bool) -> CGFloat {
        let r = knobRadius(isExpanded: isExpanded, isAudio: isAudio)
        return r + progress * travelSpan(totalWidth: totalWidth, isExpanded: isExpanded, isAudio: isAudio)
    }

    private func fraction(for locationX: CGFloat, totalWidth: CGFloat, isExpanded: Bool, isAudio: Bool) -> CGFloat {
        let r = knobRadius(isExpanded: isExpanded, isAudio: isAudio)
        let span = travelSpan(totalWidth: totalWidth, isExpanded: isExpanded, isAudio: isAudio)
        let clampedX = max(r, min(totalWidth - r, locationX))
        return max(0.0, min(1.0, (clampedX - r) / span))
    }

    private func currentProgress(totalWidth: CGFloat) -> CGFloat {
        guard clock.duration > 0 else { return 0 }
        let time = player.isScrubbing ? player.scrubTime : clock.currentTime
        return CGFloat(max(0, min(1, time / clock.duration)))
    }

    // MARK: - Chapter Snapping Kinematics
    /// Evaluates magnetic chapter snapping by physical scrubber pixel radius (default 6pt, capped at 15s).
    public static func snapTimeByPixel(
        rawTime: Double,
        duration: Double,
        travelSpan: CGFloat,
        chapters: [ChapterItem],
        snapRadiusPt: CGFloat = 6.0
    ) -> Double {
        guard duration > 0, travelSpan > 1, !chapters.isEmpty else { return rawTime }
        let maxDeltaSeconds = Double(snapRadiusPt / travelSpan) * duration
        let effectiveThreshold = min(15.0, max(0.5, maxDeltaSeconds))
        var bestTime = rawTime
        var bestDist = effectiveThreshold
        for chapter in chapters {
            let d = abs(rawTime - chapter.time)
            if d <= bestDist {
                bestDist = d
                bestTime = chapter.time
            }
        }
        return bestTime
    }

    /// Legacy wrapper for existing callers/tests; delegates to pixel-based snapping on a nominal 600pt span.
    public static func snapTime(_ rawTime: Double, duration: Double, chapters: [ChapterItem]) -> Double {
        snapTimeByPixel(rawTime: rawTime, duration: duration, travelSpan: 600.0, chapters: chapters)
    }
}

// MARK: - Scrubber Hover Preview Card View
@MainActor
public struct ScrubberHoverCardView: View {
    let thumbnail: NSImage?
    let isLoading: Bool
    let time: Double
    let chapterTitle: String?
    var transform: VideoTransform
    var isVertical: Bool

    public init(
        thumbnail: NSImage?,
        isLoading: Bool,
        time: Double,
        chapterTitle: String?,
        transform: VideoTransform = VideoTransform(),
        isVertical: Bool = false
    ) {
        self.thumbnail = thumbnail
        self.isLoading = isLoading
        self.time = time
        self.chapterTitle = chapterTitle
        self.transform = transform
        self.isVertical = isVertical
    }

    public var body: some View {
        VStack(spacing: 5) {
            let isVert = isVertical || transform.isPerpendicular
            let cardW: CGFloat = isVert ? 64 : 156
            let cardH: CGFloat = isVert ? 114 : 88

            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.black.opacity(0.85))
                    .frame(width: cardW, height: cardH)

                if let img = thumbnail {
                    if transform.isPerpendicular {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: cardH, height: cardW)
                            .rotationEffect(.degrees(Double(transform.effectiveRotation)))
                            .scaleEffect(x: transform.flipH ? -1.0 : 1.0, y: transform.flipV ? -1.0 : 1.0)
                            .frame(width: cardW, height: cardH)
                            .clipped()
                            .cornerRadius(6)
                    } else {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .rotationEffect(.degrees(Double(transform.effectiveRotation)))
                            .scaleEffect(x: transform.flipH ? -1.0 : 1.0, y: transform.flipV ? -1.0 : 1.0)
                            .frame(width: cardW, height: cardH)
                            .clipped()
                            .cornerRadius(6)
                    }
                } else {
                    ZStack {
                        if isLoading {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white.opacity(0.85))
                        } else {
                            SilkGlassSystemIcon("film", size: 24, tint: .white.opacity(0.45))
                        }
                    }
                    .frame(width: cardW, height: cardH)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.25), lineWidth: 0.8)
            )

            VStack(spacing: 1.5) {
                if let title = chapterTitle, !title.isEmpty {
                    Text(title)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.cyan.opacity(0.95))
                        .lineLimit(1)
                        .frame(maxWidth: 150)
                }
                Text(formatPlaybackTime(time))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(.white)
            }
            .padding(.bottom, 2)
        }
        .padding(6)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.60))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.45), Color.white.opacity(0.15)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
        )
        .shadow(color: Color.black.opacity(0.50), radius: 10, x: 0, y: 4)
    }
}

/// High-precision time formatter displaying hundredths of a second (millisecond level)
public func formatMillisecondsTime(_ seconds: Double) -> String {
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
