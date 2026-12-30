import SwiftUI
import AppKit
import SilkCoreKit

/// Responsive HUD layout density tiers based on available canvas width and presentation mode.
public enum HUDLayoutTier: Equatable {
    case expanded      // >= 860: Fullscreen or large desktop window (all 15 controls fully visible)
    case standard      // 660 ..< 860: Standard window (frame steps hidden, more menu active)
    case compact       // 480 ..< 660: Compact window (e.g. 720p 4:3, secondary controls in more menu)
    case minimal       // < 480: Vertical video / ultra-compact window (essential controls only)

    public static func determine(width: CGFloat, isFullscreen: Bool = false) -> HUDLayoutTier {
        if isFullscreen || width >= 860 {
            return .expanded
        } else if width >= 660 {
            return .standard
        } else if width >= 480 {
            return .compact
        } else {
            return .minimal
        }
    }

    public var showsStep5Buttons: Bool {
        false
    }

    public var retainsPrevNextButtons: Bool {
        true
    }

    /// Whether the bottom playback speed menu is directly visible.
    public func showsSpeedButton(isAudioOnly: Bool) -> Bool {
        isAudioOnly || self != .minimal
    }

    /// Whether the inline volume slider is shown on the bottom control bar (music mode only).
    public func showsVolumeSlider(isAudioOnly: Bool) -> Bool {
        isAudioOnly
    }

    /// Whether the fullscreen toggle button is displayed on the bottom bar.
    public func showsFullscreenButton(isAudioOnly: Bool) -> Bool {
        !isAudioOnly
    }

    /// Whether the audio track selector menu is directly visible on the bottom bar.
    public func showsAudioTrackButton(isAudioOnly: Bool) -> Bool {
        !isAudioOnly && self != .minimal
    }

    /// Whether the subtitle track selector menu is directly visible on the bottom bar.
    public func showsSubtitleTrackButton(isAudioOnly: Bool) -> Bool {
        !isAudioOnly && self != .minimal
    }

    /// Whether the secondary "More" menu button is displayed on the bottom bar (ultra-narrow video fallback only).
    public func showsMoreMenuButton(isAudioOnly: Bool) -> Bool {
        !isAudioOnly && self == .minimal
    }

    /// Whether the Preferences button is directly displayed on the bottom bar (music mode only; video moves to context menu).
    public func showsDirectSettingsButton(isAudioOnly: Bool) -> Bool {
        isAudioOnly
    }

    /// Whether horizontal width permits inline leftward expansion of `HUDVolumeSlider`
    /// without colliding with centered transport controls (`Next`).
    public func supportsInlineHorizontalVolumeExpansion(width: CGFloat, isFullscreen: Bool = false) -> Bool {
        guard self == .expanded else { return false }
        let minimumSafeWidth: CGFloat = isFullscreen ? 930 : 950
        return width >= minimumSafeWidth
    }

    public var outerBottomHorizontalPadding: CGFloat {
        self == .minimal ? 10 : 16
    }

    public var wingHorizontalPadding: CGFloat {
        switch self {
        case .minimal: return 0
        case .compact: return 4
        case .standard: return 8
        case .expanded: return 16
        }
    }

    public var wingItemSpacing: CGFloat {
        switch self {
        case .minimal: return 6
        case .compact, .standard: return 8
        case .expanded: return 12
        }
    }
}

public struct HUDTopBarSpecVisibility: Equatable, Sendable {
    public let showHDR: Bool
    public let showResolution: Bool
    public let showCodec: Bool
    public let showMetal: Bool

    public init(showHDR: Bool, showResolution: Bool, showCodec: Bool, showMetal: Bool) {
        self.showHDR = showHDR
        self.showResolution = showResolution
        self.showCodec = showCodec
        self.showMetal = showMetal
    }
}

public struct HUDTopBarSolvedFrames: Equatable, Sendable {
    public let leadingFrame: CGRect?
    public let centerFrame: CGRect?
    public let trailingFrame: CGRect

    public init(leadingFrame: CGRect?, centerFrame: CGRect?, trailingFrame: CGRect) {
        self.leadingFrame = leadingFrame
        self.centerFrame = centerFrame
        self.trailingFrame = trailingFrame
    }
}

public enum HUDTopBarLayoutEngine {
    public static let minimumInterGroupSpacing: CGFloat = 10
    public static let minimumReadableCenterWidth: CGFloat = 72

    public static func specVisibility(
        topBarWidth: CGFloat,
        tier: HUDLayoutTier,
        isFullscreen: Bool,
        isVertical: Bool,
        isAudioOnly: Bool,
        hasTitle: Bool,
        hdrLabel: String?,
        hasResolution: Bool,
        hasCodec: Bool,
        showClockInTrailing: Bool
    ) -> HUDTopBarSpecVisibility {
        guard !isVertical else {
            return HUDTopBarSpecVisibility(showHDR: false, showResolution: false, showCodec: false, showMetal: false)
        }

        let trafficLightPadding: CGFloat = isFullscreen ? 0 : (tier == .minimal ? 54 : 70)
        let clockWidth: CGFloat = (isFullscreen && showClockInTrailing) ? 72 : 0
        let pinWidth: CGFloat = isFullscreen ? 0 : 30
        let estimatedTrailingWidth: CGFloat = clockWidth + pinWidth + 48

        let trimmedHDR = hdrLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hdrWidth: CGFloat = trimmedHDR.isEmpty ? 0 : (ceil(CGFloat(trimmedHDR.count) * 7.2) + 40.0)
        let resWidth: CGFloat = (hasResolution && tier != .minimal) ? 64 : 0
        let codecWidth: CGFloat = (hasCodec && !isAudioOnly && tier != .minimal) ? 52 : 0
        let metalWidth: CGFloat = (tier == .expanded) ? 64 : 0

        let secondaryBudget: CGFloat
        if hasTitle && !isAudioOnly {
            let minTitleReserve: CGFloat = {
                switch tier {
                case .expanded, .standard: return 160
                case .compact: return 120
                case .minimal: return 84
                }
            }()
            let totalGapBudget = max(0, topBarWidth - estimatedTrailingWidth - minTitleReserve - minimumInterGroupSpacing * 2)
            let centeredHalfBudget = max(0, topBarWidth * 0.5 - 95)
            secondaryBudget = min(totalGapBudget, max(centeredHalfBudget, min(totalGapBudget, 240)))
        } else {
            secondaryBudget = max(0, topBarWidth - estimatedTrailingWidth - minimumInterGroupSpacing)
        }

        var usedWidth = trafficLightPadding
        let showHDR = !trimmedHDR.isEmpty
        if showHDR {
            usedWidth += hdrWidth
        }

        var showResolution = false
        if resWidth > 0 && usedWidth + resWidth <= secondaryBudget {
            usedWidth += resWidth
            showResolution = true
        }

        var showCodec = false
        if codecWidth > 0 && usedWidth + codecWidth <= secondaryBudget {
            usedWidth += codecWidth
            showCodec = true
        }

        var showMetal = false
        if metalWidth > 0 && usedWidth + metalWidth <= secondaryBudget {
            usedWidth += metalWidth
            showMetal = true
        }

        return HUDTopBarSpecVisibility(
            showHDR: showHDR,
            showResolution: showResolution,
            showCodec: showCodec,
            showMetal: showMetal
        )
    }

    public static func solveFrames(
        bounds: CGRect,
        leadingNatural: CGSize?,
        centerNatural: CGSize?,
        trailingNatural: CGSize,
        maxCenterWidth: CGFloat,
        minSpacing: CGFloat = minimumInterGroupSpacing,
        minReadableCenterWidth: CGFloat = minimumReadableCenterWidth
    ) -> HUDTopBarSolvedFrames {
        let trailingW = min(max(0, trailingNatural.width), max(0, bounds.width))
        let trailingH = max(0, trailingNatural.height)
        let trailingX = bounds.maxX - trailingW
        let trailingFrame = CGRect(
            x: trailingX,
            y: bounds.midY - trailingH / 2,
            width: trailingW,
            height: trailingH
        )

        let leftOfTrailingMaxX = trailingW > 0 ? (trailingX - minSpacing) : bounds.maxX
        let hasCenterCandidate = (centerNatural?.width ?? 0) > 0

        let leadingFrame: CGRect?
        let centerMinX: CGFloat
        if let leadingSize = leadingNatural, leadingSize.width > 0 {
            let hardMaxLeadingW = max(0, leftOfTrailingMaxX - bounds.minX)
            let resolvedLeadingW: CGFloat
            if hasCenterCandidate {
                let targetMaxLeading = hardMaxLeadingW - minSpacing - minReadableCenterWidth
                if leadingSize.width <= targetMaxLeading {
                    resolvedLeadingW = leadingSize.width
                } else if targetMaxLeading >= 80 {
                    resolvedLeadingW = targetMaxLeading
                } else {
                    resolvedLeadingW = min(leadingSize.width, hardMaxLeadingW)
                }
            } else {
                resolvedLeadingW = min(leadingSize.width, hardMaxLeadingW)
            }

            let leadingH = max(0, leadingSize.height)
            let frame = CGRect(
                x: bounds.minX,
                y: bounds.midY - leadingH / 2,
                width: resolvedLeadingW,
                height: leadingH
            )
            leadingFrame = frame
            centerMinX = resolvedLeadingW > 0 ? (frame.maxX + minSpacing) : bounds.minX
        } else {
            leadingFrame = nil
            centerMinX = bounds.minX
        }

        let centerFrame: CGRect?
        if let centerSize = centerNatural, centerSize.width > 0 {
            let availableGap = max(0, leftOfTrailingMaxX - centerMinX)
            if availableGap >= minReadableCenterWidth {
                let centerW = min(centerSize.width, min(maxCenterWidth, availableGap))
                let centerH = max(0, centerSize.height)
                let idealX = bounds.midX - centerW / 2
                let maxCenterX = leftOfTrailingMaxX - centerW
                let clampedX = min(max(idealX, centerMinX), maxCenterX)
                centerFrame = CGRect(
                    x: clampedX,
                    y: bounds.midY - centerH / 2,
                    width: centerW,
                    height: centerH
                )
            } else {
                centerFrame = nil
            }
        } else {
            centerFrame = nil
        }

        return HUDTopBarSolvedFrames(
            leadingFrame: leadingFrame,
            centerFrame: centerFrame,
            trailingFrame: trailingFrame
        )
    }
}

enum HUDTopBarSlot: Equatable {
    case leading
    case center
    case trailing
}

struct HUDTopBarSlotKey: LayoutValueKey {
    static let defaultValue: HUDTopBarSlot = .leading
}

struct HUDTopBarLayout: Layout {
    let maxCenterWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxHeight = subviews.reduce(CGFloat(30)) { current, subview in
            max(current, subview.sizeThatFits(.unspecified).height)
        }
        return CGSize(width: proposal.width ?? 800, height: maxHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let leadingView = subviews.first { $0[HUDTopBarSlotKey.self] == .leading }
        let centerView = subviews.first { $0[HUDTopBarSlotKey.self] == .center }
        let trailingView = subviews.first { $0[HUDTopBarSlotKey.self] == .trailing }

        let leadingSize = leadingView?.sizeThatFits(.unspecified)
        let centerSize = centerView?.sizeThatFits(.unspecified)
        let trailingSize = trailingView?.sizeThatFits(.unspecified) ?? .zero

        let frames = HUDTopBarLayoutEngine.solveFrames(
            bounds: bounds,
            leadingNatural: leadingSize,
            centerNatural: centerSize,
            trailingNatural: trailingSize,
            maxCenterWidth: maxCenterWidth
        )

        if let leadingView, let leadingFrame = frames.leadingFrame {
            leadingView.place(
                at: CGPoint(x: leadingFrame.minX, y: leadingFrame.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: leadingFrame.width, height: leadingFrame.height)
            )
        }

        if let centerView {
            if let centerFrame = frames.centerFrame {
                centerView.place(
                    at: CGPoint(x: centerFrame.minX, y: centerFrame.midY),
                    anchor: .leading,
                    proposal: ProposedViewSize(width: centerFrame.width, height: centerFrame.height)
                )
            } else {
                centerView.place(
                    at: CGPoint(x: bounds.midX, y: bounds.midY),
                    anchor: .center,
                    proposal: ProposedViewSize(width: 0, height: 0)
                )
            }
        }

        if let trailingView {
            trailingView.place(
                at: CGPoint(x: frames.trailingFrame.maxX, y: frames.trailingFrame.midY),
                anchor: .trailing,
                proposal: ProposedViewSize(width: frames.trailingFrame.width, height: frames.trailingFrame.height)
            )
        }
    }
}

@MainActor
struct FullscreenClockView: View {
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            Text(Self.timeFormatter.string(from: context.date))
                .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundColor(.white.opacity(0.90))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(
                    ZStack {
                        Capsule().fill(.ultraThinMaterial)
                        Capsule().fill(Color.black.opacity(0.32))
                    }
                )
                .overlay(
                    Capsule().strokeBorder(Color.white.opacity(0.13), lineWidth: 0.65)
                )
                .shadow(color: Color.black.opacity(0.24), radius: 6, x: 0, y: 2)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Top-Left Leading Island Frame Preference Key
struct HUDLeadingIslandFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

@MainActor
public struct PlayerHUDView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var settings = AppSettings.shared
    @ObservedObject var player: PlayerCore
    var playlist: PlaylistManager
    public var onPlayNext: (() -> Void)?
    public var onPlayPrevious: (() -> Void)?
    public var onSelectPlaylistItem: ((PlaylistItem) -> Void)?
    public var onClosePlayback: (() -> Void)?

    @State private var isControlsVisible: Bool = true
    @State private var idleTask: Task<Void, Never>? = nil
    @State private var mouseMonitor: Any?
    @State private var isCursorHidden: Bool = false
    @State private var showPosterProHint: Bool = false
    @State private var posterProHintTask: Task<Void, Never>? = nil
    @State private var quickChannelDockDismissTask: Task<Void, Never>? = nil

    public init(
        player: PlayerCore,
        playlist: PlaylistManager = PlaylistManager.shared,
        onPlayNext: (() -> Void)? = nil,
        onPlayPrevious: (() -> Void)? = nil,
        onSelectPlaylistItem: ((PlaylistItem) -> Void)? = nil,
        onClosePlayback: (() -> Void)? = nil
    ) {
        self.player = player
        self.playlist = playlist
        self.onPlayNext = onPlayNext
        self.onPlayPrevious = onPlayPrevious
        self.onSelectPlaylistItem = onSelectPlaylistItem
        self.onClosePlayback = onClosePlayback
    }

    public var body: some View {
        GeometryReader { geometry in
            let availableWidth = geometry.size.width
            let tier = layoutTier(for: availableWidth)
            let isHUDActive = isControlsVisible && player.isHUDVisible

            ZStack(alignment: .top) {
                // Top Scrim Vignette Gradient (provides deep contrast for traffic lights & header badges)
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.55),
                        Color.black.opacity(0.20),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(maxWidth: .infinity)
                .frame(height: player.isFullscreen ? 76 : 72)
                .edgesIgnoringSafeArea(.all)
                .opacity(isHUDActive ? 1.0 : 0.0)
                .allowsHitTesting(false)

                // Bottom Soft Scrim Vignette (adaptive contrast on bright scenes without solid box)
                VStack(spacing: 0) {
                    Spacer()
                    LinearGradient(
                        colors: [
                            Color.clear,
                            Color.black.opacity(0.24),
                            Color.black.opacity(0.58)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: tier == .minimal ? 92 : 108)
                }
                .edgesIgnoringSafeArea(.all)
                .opacity(isHUDActive ? 1.0 : 0.0)
                .allowsHitTesting(false)

                VStack(spacing: 0) {
                    topBar(tier: tier, availableWidth: availableWidth, isHUDActive: isHUDActive)
                        .padding(.horizontal, 16)
                        .padding(.top, player.isFullscreen ? 16 : 6)
                        .allowsHitTesting(isHUDActive || player.isEnhanceTrialUpsellVisible)
                    Spacer()
                        .allowsHitTesting(false)

                    if LiveQuickChannelDockLayout.shouldDisplayDock(
                        isLiveStream: player.isLiveStream,
                        hasChannelContext: player.hasLiveChannelContext,
                        isHUDActive: isHUDActive,
                        isDrawerVisible: player.isPlaylistDrawerVisible,
                        isDockVisible: player.isQuickChannelDockVisible,
                        isHoveringDock: player.isHoveringQuickChannelDock
                    ) {
                        SilkLiveQuickChannelDockView(
                            player: player,
                            tier: tier,
                            availableWidth: availableWidth,
                            onHoverChange: { hovering in
                                player.isHoveringQuickChannelDock = hovering
                                if hovering {
                                    quickChannelDockDismissTask?.cancel()
                                    registerUserActivity()
                                } else if player.isQuickChannelDockVisible {
                                    scheduleQuickChannelDockAutoDismiss()
                                }
                            },
                            onInteraction: {
                                registerUserActivity()
                                scheduleQuickChannelDockAutoDismiss()
                            },
                            onClose: {
                                quickChannelDockDismissTask?.cancel()
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    player.setQuickChannelDockVisible(false)
                                }
                            }
                        )
                        .padding(.horizontal, tier == .minimal ? 10 : 20)
                        .padding(.bottom, LiveQuickChannelDockLayout.minimumBottomBarClearance)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(25)
                    }

                    bottomControls(tier: tier, width: availableWidth)
                        .padding(player.isFullscreen ? 0 : 8)
                        .opacity(isHUDActive ? 1.0 : 0.0)
                        .allowsHitTesting(isHUDActive)
                }
                .animation(.easeInOut(duration: 0.22), value: isHUDActive)
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: tier)
                .animation(.spring(response: 0.26, dampingFraction: 0.85), value: player.isQuickChannelDockVisible)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            setupMouseMonitor()
            registerUserActivity()
        }
        .onDisappear {
            quickChannelDockDismissTask?.cancel()
            teardownMouseMonitor()
        }
        .onChange(of: player.isQuickChannelDockVisible) { _, isVisible in
            if isVisible {
                scheduleQuickChannelDockAutoDismiss()
            } else {
                quickChannelDockDismissTask?.cancel()
            }
        }
        .onChange(of: isControlsVisible) { _, visible in
            if !visible && player.isQuickChannelDockVisible && !player.isHoveringQuickChannelDock {
                player.setQuickChannelDockVisible(false)
            }
        }
        .onChange(of: player.isPlaying) { _, isPlaying in
            if !isPlaying || player.isAudioOnly {
                showCursor()
                player.setTrafficLightsHidden(false)
                if !isControlsVisible {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isControlsVisible = true
                    }
                }
                player.isHUDVisible = true
                if !isPlaying && player.isFullscreen && !player.isAudioOnly {
                    registerUserActivity()
                }
            } else {
                registerUserActivity()
            }
        }
        .onChange(of: player.isHUDVisible) { _, isVisible in
            if isVisible && !isControlsVisible {
                showCursor()
                player.setTrafficLightsHidden(false)
                withAnimation(.easeInOut(duration: 0.2)) {
                    isControlsVisible = true
                }
                registerUserActivity()
            }
        }
        .onChange(of: player.isFullscreen) { _, _ in
            showCursor()
            player.setTrafficLightsHidden(false)
            if !isControlsVisible {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isControlsVisible = true
                }
            }
            if !player.isHUDVisible {
                player.isHUDVisible = true
            }
            registerUserActivity()
        }
        .onChange(of: player.isAudioOnly) { _, isAudio in
            if isAudio {
                showCursor()
                player.setTrafficLightsHidden(false)
                if !isControlsVisible {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isControlsVisible = true
                    }
                }
                player.isHUDVisible = true
            }
        }
    }

    private func layoutTier(for width: CGFloat) -> HUDLayoutTier {
        HUDLayoutTier.determine(width: width, isFullscreen: player.isFullscreen)
    }

    // MARK: - Top Information Bar
    private func topBar(tier: HUDLayoutTier, availableWidth: CGFloat, isHUDActive: Bool) -> some View {
        let isVertical = player.isEffectiveVertical
        let hasTitle = !isVertical && !player.mediaTitle.isEmpty && !player.isAudioOnly
        let topBarWidth = max(0, availableWidth - 32)
        let effectiveHDRLabel: String? = (player.isHDRContent || player.isDolbyVision)
            ? (player.hdrFormatString.isEmpty ? (player.isDolbyVision ? "Dolby Vision" : "HDR") : player.hdrFormatString)
            : nil
        let hasResolution = player.videoWidth > 0 && player.videoHeight > 0 && !isVertical
        let hasCodec = !player.isAudioOnly && !player.videoCodec.isEmpty && player.videoCodec != "Unknown"
        let visibility = HUDTopBarLayoutEngine.specVisibility(
            topBarWidth: topBarWidth,
            tier: tier,
            isFullscreen: player.isFullscreen,
            isVertical: isVertical,
            isAudioOnly: player.isAudioOnly,
            hasTitle: hasTitle,
            hdrLabel: effectiveHDRLabel,
            hasResolution: hasResolution,
            hasCodec: hasCodec,
            showClockInTrailing: settings.showLocalTimeInFullscreen
        )
        let showSpecTags = !player.shouldHideFormatBadgesForEnhanceTrial && (
            visibility.showHDR || visibility.showResolution || visibility.showCodec
        )
        let hasTrialCountdown = player.isEnhanceTrialCountdownVisible && player.enhanceTrialRemainingSeconds != nil
        let showLeadingSlot = hasTitle || (!isVertical && (showSpecTags || hasTrialCountdown))
        let trafficLightClearance: CGFloat = player.isFullscreen ? 0 : (tier == .minimal ? 62 : 76)
        let maxLeadingIslandWidth: CGFloat = {
            switch tier {
            case .expanded:
                return min(480, max(220, topBarWidth * 0.46))
            case .standard:
                return min(340, max(180, topBarWidth * 0.46))
            case .compact:
                return min(260, max(160, topBarWidth * 0.48))
            case .minimal:
                return max(120, topBarWidth - trafficLightClearance - 84)
            }
        }()

        return HUDTopBarLayout(maxCenterWidth: 0) {
            if showLeadingSlot {
                ZStack(alignment: .leading) {
                    if hasTitle || showSpecTags {
                        leadingInfoIsland(
                            tier: tier,
                            hasTitle: hasTitle,
                            showSpecTags: showSpecTags,
                            visibility: visibility,
                            effectiveHDRLabel: effectiveHDRLabel,
                            maxIslandWidth: maxLeadingIslandWidth
                        )
                        .opacity(isHUDActive ? 1.0 : 0.0)
                        .allowsHitTesting(false)
                    }

                    enhanceTrialTopLeftOverlay
                }
                .padding(.leading, trafficLightClearance)
                .animation(.easeInOut(duration: 0.22), value: player.shouldHideFormatBadgesForEnhanceTrial)
                .animation(.easeInOut(duration: 0.22), value: player.isEnhanceTrialCountdownVisible)
                .animation(.easeInOut(duration: 0.22), value: player.isEnhanceTrialUpsellVisible)
                .layoutValue(key: HUDTopBarSlotKey.self, value: .leading)
            }

            // Trailing: Optional Fullscreen Clock + Unified Segmented Action Capsule
            HStack(spacing: 8) {
                if player.isFullscreen && settings.showLocalTimeInFullscreen {
                    FullscreenClockView()
                        .opacity(isHUDActive ? 1.0 : 0.60)
                        .allowsHitTesting(false)
                }

                HUDTopBarSegmentedActionCapsule(
                    showPin: !player.isFullscreen,
                    isPinned: settings.keepWindowOnTop,
                    pinHelpText: settings.keepWindowOnTop ? L10n.localized("silk.app.ui.unpin_window", defaultValue: "Unpin Window") : L10n.localized("silk.app.ui.keep_window_on_top", defaultValue: "Keep Window on Top"),
                    returnHelpText: L10n.localized("silk.app.ui.return_esc_cmd_w", defaultValue: "Return (Esc / Cmd+W)"),
                    onTogglePin: {
                        PlayerWindowManager.shared.toggleAlwaysOnTop()
                        let next = PlayerWindowManager.shared.isAlwaysOnTop
                        player.showOSD(.pictureAdjustment(name: L10n.localized("silk.app.ui.always_on_top", defaultValue: "Always on Top"), value: next ? L10n.localized("silk.app.ui.on", defaultValue: "On") : L10n.localized("silk.app.ui.off_2", defaultValue: "Off")))
                    },
                    onReturn: {
                        player.isPlaylistDrawerVisible = false
                        player.isInspectorVisible = false
                        onClosePlayback?()
                    }
                )
                .opacity(isHUDActive ? 1.0 : 0.0)
                .allowsHitTesting(isHUDActive)
            }
            .fixedSize()
            .layoutValue(key: HUDTopBarSlotKey.self, value: .trailing)
        }
    }

    // MARK: - Top-Left Picture Enhance Pro Trial Countdown Pill (Zero-Modal)
    @ViewBuilder
    private var enhanceTrialTopLeftOverlay: some View {
        if player.isEnhanceTrialCountdownVisible, let sec = player.enhanceTrialRemainingSeconds {
            HStack(spacing: 5.5) {
                SilkGlassSystemIcon("sparkles.tv.fill", size: 12.5, tint: .cyan)
                Text(L10n.localizedFormat(
                    "silk.app.fmt.enhance_preview_sec",
                    defaultFormat: "Picture Enhance Pro Preview · %llds",
                    sec
                ))
                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundColor(.white.opacity(0.95))
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(Color.black.opacity(0.34))
                }
            )
            .overlay(
                Capsule().strokeBorder(Color.cyan.opacity(0.30), lineWidth: 0.65)
            )
            .shadow(color: Color.black.opacity(0.24), radius: 6, x: 0, y: 2)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    // MARK: - Unified Leading Media Island (Sanitized Title + Compact Spec Tags)
    private func leadingInfoIsland(
        tier: HUDLayoutTier,
        hasTitle: Bool,
        showSpecTags: Bool,
        visibility: HUDTopBarSpecVisibility,
        effectiveHDRLabel: String?,
        maxIslandWidth: CGFloat
    ) -> some View {
        let sanitizedTitle = hasTitle ? MediaFilenameSanitizer.sanitize(player.mediaTitle).headerTitle : ""
        let hdrBadge = (showSpecTags && visibility.showHDR)
            ? SilkCinemaBadgeParser.hudDRBadge(
                effectiveHDRLabel: effectiveHDRLabel,
                isDolbyVision: player.isDolbyVision,
                isHardwareDynamicVisionActive: player.isHardwareDynamicVisionActive
            )
            : nil
        let resBadge = (showSpecTags && visibility.showResolution)
            ? SilkCinemaBadgeParser.resolutionBadge(width: player.videoWidth, height: player.videoHeight)
            : nil
        let codecBadge: SilkCinemaSpecBadge? = {
            guard showSpecTags && visibility.showCodec && tier != .compact else { return nil }
            let text = cleanCodecText.trimmingCharacters(in: .whitespacesAndNewlines)
            return (!text.isEmpty && text != "Unknown") ? .technicalTag(text) : nil
        }()
        let hudBadges = [hdrBadge, resBadge, codecBadge].compactMap { $0 }
        let showCompactBadges = !hudBadges.isEmpty && !player.isLaunchCeremonyActive

        return HStack(spacing: 8) {
            if hasTitle {
                Text(sanitizedTitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.95))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(0)
            }

            if hasTitle && showCompactBadges {
                Rectangle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 1, height: 10)
                    .fixedSize()
                    .transition(.opacity)
            }

            if showCompactBadges {
                HStack(spacing: 6) {
                    ForEach(Array(hudBadges.enumerated()), id: \.offset) { index, badge in
                        if index > 0 {
                            Rectangle()
                                .fill(Color.white.opacity(0.18))
                                .frame(width: 1, height: SilkCinemaEmblemScale.hud.dividerHeight)
                                .fixedSize()
                        }
                        SilkCinemaEmblemView(badge: badge, scale: .hud, appearance: .opticalDark)
                    }
                }
                .layoutPriority(1)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 1.16, anchor: .leading)),
                    removal: .opacity
                ))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
        .frame(maxWidth: maxIslandWidth, alignment: .leading)
        .animation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.45), value: player.isLaunchCeremonyActive)
        .background(
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(Color.black.opacity(0.32))
            }
        )
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: HUDLeadingIslandFrameKey.self,
                    value: proxy.frame(in: .named("SilkPlayerCanvas"))
                )
            }
        )
        .overlay(
            Capsule().strokeBorder(Color.white.opacity(0.13), lineWidth: 0.65)
        )
        .shadow(color: Color.black.opacity(0.24), radius: 6, x: 0, y: 2)
        .help(player.mediaTitle)
    }

    private func compactHDRLabel(_ label: String?) -> String? {
        guard let raw = label?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let upper = raw.uppercased()
        if upper.contains("DOLBY") || upper == "DV" {
            return "DV"
        }
        if upper.contains("HDR10+") {
            return "HDR10+"
        }
        if upper.contains("HDR10") {
            return "HDR10"
        }
        if upper.contains("HLG") {
            return "HLG"
        }
        if upper.contains("HDR") {
            return "HDR"
        }
        return raw.components(separatedBy: " ").first ?? raw
    }

    private var compactResolutionText: String {
        SilkMediaFormatHelper.resolutionText(width: player.videoWidth, height: player.videoHeight)
            .replacingOccurrences(of: " UHD", with: "")
            .replacingOccurrences(of: " HD", with: "")
    }

    private var cleanCodecText: String {
        let c = player.videoCodec.uppercased()
        if c.contains("HEVC") || c.contains("H265") || c.contains("H.265") {
            return "HEVC"
        } else if c.contains("H264") || c.contains("AVC") || c.contains("H.264") {
            return "H.264"
        } else if c.contains("AV1") {
            return "AV1"
        } else if c.contains("PRORES") {
            return "ProRes"
        } else if c.contains("VP9") {
            return "VP9"
        }
        return c.components(separatedBy: " ").first ?? c
    }

    // MARK: - Bottom Cinema-Embedded HUD Controls (No Clunky Physical Bar Box)
    @ViewBuilder
    private func bottomControls(tier: HUDLayoutTier, width: CGFloat) -> some View {
        VStack(spacing: tier == .minimal ? 3 : 4) {
            // 1. Sleek Scrubber Progress Section (Directly embedded on video canvas)
            PlayerProgressSection(player: player, clock: player.clock, playlist: playlist, tier: tier)
                .padding(.horizontal, tier == .minimal ? 6 : 16)
                .opacity(player.isAdjustingSubtitlePosition ? 0.18 : 1.0)
                .animation(.easeInOut(duration: 0.15), value: player.isAdjustingSubtitlePosition)
                .overlay(alignment: .topLeading) {
                    if showPosterProHint {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color(red: 0.86, green: 0.20, blue: 0.24))
                                .frame(width: 6, height: 6)
                            Text(L10n.localized("silk.app.ui.poster_screenshot_pro", defaultValue: "Poster Screenshot · Pro"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.84))
                                .overlay(
                                    Capsule()
                                        .stroke(Color(red: 0.86, green: 0.20, blue: 0.24).opacity(0.65), lineWidth: 1)
                                )
                        )
                        .fixedSize()
                        .offset(x: tier.wingHorizontalPadding + 14, y: -34)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    } else if player.isEnhanceTrialUpsellVisible {
                        Button {
                            player.dismissEnhanceTrialUpsellAndRestoreBadgesAfterDelay()
                            PlayerWindowManager.shared.openSettings(initialTab: 3)
                        } label: {
                            HStack(spacing: 6) {
                                SilkGlassSystemIcon("sparkles.tv.fill", size: 12.5, tint: .cyan)
                                Text(L10n.localized("silk.app.ui.unlock_pro_to_continue_picture_enhance", defaultValue: "Unlock Pro to Continue Picture Enhance"))
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundColor(.white)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(.cyan.opacity(0.92))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                ZStack {
                                    Capsule().fill(.ultraThinMaterial)
                                    Capsule().fill(Color.black.opacity(0.72))
                                }
                            )
                            .overlay(
                                Capsule().strokeBorder(Color.cyan.opacity(0.55), lineWidth: 0.8)
                            )
                            .shadow(color: Color.black.opacity(0.35), radius: 8, x: 0, y: 2)
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .offset(x: tier.wingHorizontalPadding + 48, y: -34)
                        .allowsHitTesting(true)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
                    }
                }

            // 2. Cohesive Transport and Functional Controls
            ZStack(alignment: .center) {
                // Layer 1: Center Group (绝对 100% 物理居中，完美对称几何中轴)
                centerControls(tier: tier, width: width)

                // Layer 2: Left Wing & Right Wing (两翼自然贴靠，中间完全透明留空)
                HStack(alignment: .center, spacing: 0) {
                    leftWingControls(tier: tier)
                    Spacer()
                    rightWingControls(tier: tier, width: width)
                }
                .padding(.horizontal, tier.wingHorizontalPadding)
            }
            .zIndex(20)
        }
        .padding(.horizontal, tier.outerBottomHorizontalPadding)
        .padding(.top, 8)
        .padding(.bottom, player.isFullscreen ? 8 : 4)
        .background(Color.clear)
        .shadow(color: .black.opacity(0.75), radius: 3.5, x: 0, y: 1.0)
    }

    // MARK: - Center Transport Group (Symmetrical & Physically Centered: 3 items)
    @ViewBuilder
    private func centerControls(tier: HUDLayoutTier, width: CGFloat) -> some View {
        let spacing: CGFloat = tier == .minimal ? 10 : 14
        let isLiveChannelMode = player.hasLiveChannelContext
        let canSwitchChannel = isLiveChannelMode && player.liveChannelsContext.count > 1
        let prevDisabled = isLiveChannelMode ? !canSwitchChannel : (!playlist.hasPrevious && !player.canRewindToStart)
        let prevHelp = isLiveChannelMode
            ? (canSwitchChannel ? L10n.localized("silk.app.ui.previous_channel_cmd_left_shift_up", defaultValue: "Previous Channel (Cmd+Left / Shift+Up)") : L10n.localized("silk.app.ui.single_channel", defaultValue: "Single Channel"))
            : (playlist.hasPrevious ? (playlist.previousItem.map { L10n.localizedFormat("silk.app.fmt.title_shortcut_cmd_left", defaultFormat: "%@ (Cmd+Left)", $0.title) } ?? L10n.previousTrack) : (player.canRewindToStart ? L10n.localizedFormat("silk.app.fmt.title_at_zero", defaultFormat: "%@ (0:00)", L10n.previousTrack) : L10n.noPreviousTrack))
        let nextDisabled = isLiveChannelMode ? !canSwitchChannel : !playlist.hasNext
        let nextHelp = isLiveChannelMode
            ? (canSwitchChannel ? L10n.localized("silk.app.ui.next_channel_cmd_right_shift_down", defaultValue: "Next Channel (Cmd+Right / Shift+Down)") : L10n.localized("silk.app.ui.single_channel", defaultValue: "Single Channel"))
            : (playlist.hasNext ? (playlist.nextItem.map { L10n.localizedFormat("silk.app.fmt.title_shortcut_cmd_right", defaultFormat: "%@ (Cmd+Right)", $0.title) } ?? L10n.nextTrack) : L10n.noNextTrack)

        HStack(spacing: spacing) {
            // 1. 上一集 / 上一频道
            HUDTransportButton(
                icon: "backward.end.fill",
                size: (tier == .minimal || tier == .compact) ? 12 : 13,
                weight: .medium,
                disabled: prevDisabled,
                helpText: prevHelp
            ) {
                onPlayPrevious?()
            }
            .accessibilityLabel(isLiveChannelMode ? L10n.localized("silk.app.ui.previous_channel", defaultValue: "Previous Channel") : L10n.previousTrack)

            // 2. 播放 / 暂停 (核心大圆形播放键)
            Button(action: { player.togglePlayPause() }) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.24),
                                    Color.white.opacity(0.12)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 38, height: 38)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white.opacity(0.30), lineWidth: 0.8)
                        )
                        .shadow(color: Color.black.opacity(0.28), radius: 5, x: 0, y: 2)

                    SilkGlassIcon(player.isPlaying ? .pause : .play, size: 20, tint: .white)
                        .offset(x: player.isPlaying ? 0 : 1.0)
                }
                .contentShape(Circle())
            }
            .buttonStyle(HUDInteractiveButtonStyle(hoverScale: 1.08))
            .accessibilityLabel(player.isPlaying ? L10n.pause : L10n.play)
            .hudTooltip("\(player.isPlaying ? L10n.pause : L10n.play) (Space)", edge: .top)

            // 3. 下一集 / 下一频道
            HUDTransportButton(
                icon: "forward.end.fill",
                size: (tier == .minimal || tier == .compact) ? 12 : 13,
                weight: .medium,
                disabled: nextDisabled,
                helpText: nextHelp
            ) {
                onPlayNext?()
            }
            .accessibilityLabel(isLiveChannelMode ? L10n.localized("silk.app.ui.next_channel", defaultValue: "Next Channel") : L10n.nextTrack)
        }
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .center)
    }

    // MARK: - Left Wing Controls (Video: Speed, Screenshot, Picture Enhance; Music: PlaybackMode, Speed)
    @ViewBuilder
    private func leftWingControls(tier: HUDLayoutTier) -> some View {
        let isAudio = player.isAudioOnly
        HStack(spacing: tier.wingItemSpacing) {
            if isAudio {
                // 音乐模式保持现状：播放模式 + 倍速
                PlaybackModeButton(playlist: playlist)
                if tier.showsSpeedButton(isAudioOnly: true) {
                    HUDSpeedMenuButton(player: player)
                }
            } else if tier.showsSpeedButton(isAudioOnly: false) {
                if !player.isLiveStream {
                    // 1. 倍速 (1.0x 常态弱化次级色，非 1.0x 高亮；直播流隐藏倍速)
                    HUDSpeedMenuButton(player: player)
                } else {
                    // 直播态快速重连按钮与快捷频道轨道开关
                    HUDTransportButton(
                        icon: "arrow.clockwise",
                        size: 13.5,
                        weight: .medium,
                        color: .white.opacity(0.90),
                        helpText: L10n.localized("silk.app.ui.reconnect_live_stream_r", defaultValue: "Reconnect Live Stream (R)")
                    ) {
                        player.reconnectCurrentStream()
                    }
                    .accessibilityLabel(L10n.localized("silk.app.ui.reconnect_live_stream", defaultValue: "Reconnect Live Stream"))

                    if player.hasLiveChannelContext {
                        HUDTransportButton(
                            icon: player.isQuickChannelDockVisible ? "rectangle.grid.1x2.fill" : "rectangle.grid.1x2",
                            size: 13.5,
                            weight: .medium,
                            color: player.isQuickChannelDockVisible ? .cyan : .white.opacity(0.90),
                            helpText: L10n.localized("silk.app.ui.quick_channel_dock_c", defaultValue: "Quick Channel Dock (C)")
                        ) {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                                player.toggleQuickChannelDock()
                            }
                        }
                        .accessibilityLabel(L10n.localized("silk.app.ui.channel_dock", defaultValue: "Channels"))
                    }
                }

                // 2. 截屏（单帧截图 / 海报截图双选项菜单）
                HUDMenuButton(
                    icon: "camera",
                    size: 14,
                    weight: .medium,
                    color: .white.opacity(0.90),
                    helpText: L10n.localized("silk.app.ui.screenshot", defaultValue: "Screenshot")
                ) {
                    Button(L10n.localized("silk.app.ui.single_frame", defaultValue: "Single Frame")) {
                        triggerScreenshot()
                    }
                    Button(posterMenuTitle(includeShortcut: false)) {
                        triggerPosterScreenshot()
                    }
                    .disabled(player.isLiveStream)
                }
                .accessibilityLabel(L10n.localized("silk.app.ui.screenshot", defaultValue: "Screenshot"))

                // 3. 画质增强 Pro
                let enhanceLabel = L10n.localized("silk.app.ui.picture_enhance_pro", defaultValue: "Picture Enhance Pro")
                let isEnhanceBypassed = player.isHardwareDynamicVisionActive
                let bypassedLabel = L10n.localized("silk.app.ui.bypassed_dynamic_vision", defaultValue: "Bypassed (Dynamic Vision)")
                HUDTransportButton(
                    icon: (!isEnhanceBypassed && player.isHDREnabled) ? "sparkles.tv.fill" : "sparkles.tv",
                    size: 14,
                    weight: .medium,
                    color: isEnhanceBypassed ? .white.opacity(0.36) : (player.isHDREnabled ? .cyan : .white.opacity(0.90)),
                    helpText: isEnhanceBypassed ? "\(enhanceLabel) — \(bypassedLabel)" : "\(enhanceLabel) (H)"
                ) {
                    player.toggleHDR()
                }
                .opacity(isEnhanceBypassed ? 0.55 : 1.0)
                .accessibilityLabel(enhanceLabel)
                .accessibilityHint(isEnhanceBypassed ? bypassedLabel : "")
            }
        }
    }

    // MARK: - Right Wing Controls (Video: Audio, Subtitles, Fullscreen; Music: Volume, Settings)
    @ViewBuilder
    private func rightWingControls(tier: HUDLayoutTier, width: CGFloat) -> some View {
        let isAudio = player.isAudioOnly
        let inlineVolumeExpanded = tier.supportsInlineHorizontalVolumeExpansion(
            width: width,
            isFullscreen: player.isFullscreen
        )
        HStack(spacing: tier.wingItemSpacing) {
            // 音乐模式保留音量滑块与偏好设置
            if tier.showsVolumeSlider(isAudioOnly: isAudio) {
                HUDVolumeSlider(player: player, expandVertically: !inlineVolumeExpanded)
            }

            // 1. 音轨选择原生菜单
            if tier.showsAudioTrackButton(isAudioOnly: isAudio) {
                HUDMenuButton(
                    icon: "waveform",
                    size: 14,
                    weight: .medium,
                    helpText: L10n.localized("silk.app.ui.audio_track_selection_a", defaultValue: "Audio Track Selection (A)")
                ) {
                    audioTracksMenuContent
                }
            }

            // 2. 字幕选择与连续微调浮窗
            if tier.showsSubtitleTrackButton(isAudioOnly: isAudio) {
                HUDSubtitlePopoverButton(player: player)
            }

            // 极窄窗口 (< 480pt) 更多控制兜底
            if tier.showsMoreMenuButton(isAudioOnly: isAudio) {
                HUDMoreMenuButton {
                    moreMenuContent(tier: tier)
                }
            }

            // 音乐模式偏好设置 (视频模式已移入右键菜单最后一列)
            if tier.showsDirectSettingsButton(isAudioOnly: isAudio) {
                HUDTransportButton(
                    icon: "gearshape",
                    size: 14,
                    weight: .medium,
                    color: .white.opacity(0.90),
                    helpText: L10n.localized("silk.app.ui.preferences_cmd", defaultValue: "Preferences (Cmd+,)")
                ) {
                    PlayerWindowManager.shared.openSettings()
                }
                .accessibilityLabel(L10n.settings)
            }

            // 3. 全屏切换
            if tier.showsFullscreenButton(isAudioOnly: isAudio) {
                HUDTransportButton(
                    icon: player.isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    size: 13.5,
                    weight: .medium,
                    color: .white.opacity(0.90),
                    helpText: L10n.localized("silk.app.ui.toggle_fullscreen_f_return", defaultValue: "Toggle Fullscreen (F / Return)"),
                    tooltipHorizontalAlignment: .trailing
                ) {
                    player.toggleFullscreen()
                }
                .accessibilityLabel(player.isFullscreen ? L10n.exitFullscreen : L10n.enterFullscreen)
            }
        }
    }

    // MARK: - Reusable Menu Contents for Audio, Subtitles & More
    @ViewBuilder
    private var audioTracksMenuContent: some View {
        if player.audioTracks.isEmpty {
            Text(L10n.noAudioTracks)
        } else {
            ForEach(player.audioTracks) { track in
                Button(track.id == player.selectedAudioTrackId ? "✓ \(track.displayName)" : track.displayName) {
                    player.setAudioTrack(id: track.id, notifyOSD: true)
                }
            }
        }
    }

    @ViewBuilder
    private var subtitleTracksMenuContent: some View {
        let hasSubtitles = !player.subtitleTracks.isEmpty
        let isSubtitleActive = player.hasActiveSoftSubtitleTrack

        if !hasSubtitles {
            Button(L10n.localized("silk.cmd.add_external_subtitle", defaultValue: "+ Load External Subtitle...")) {
                player.openSubtitleDialog()
            }
            Divider()
            Text(L10n.localized("silk.app.ui.no_embedded_subtitles", defaultValue: "No Embedded Subtitles"))
                .foregroundStyle(.secondary)
        } else {
            if isSubtitleActive {
                Button(L10n.turnOffSubtitles) {
                    player.setSubtitleTrack(id: 0, notifyOSD: true)
                }
            } else {
                Button(L10n.turnOnSubtitles) {
                    player.enableSubtitles(notifyOSD: true)
                }
            }

            let canAdjustSync = isSubtitleActive
            let canAdjustScale = isSubtitleActive && !player.isActiveSubtitleBitmapBased
            let delayValStr = abs(player.subtitleDelay) < 0.05 ? "0.0s" : String(format: "%+.1fs", player.subtitleDelay)
            Menu(L10n.localizedFormat("silk.app.fmt.subtitle_delay_menu", defaultFormat: "%1$@ (%2$@)", L10n.subtitleDelay, delayValStr)) {
                Button(L10n.localized("silk.app.ui.earlier_1_0s", defaultValue: "Earlier -1.0s")) { player.adjustSubtitleDelay(by: -1.0) }
                Button(L10n.localized("silk.app.ui.earlier_0_5s", defaultValue: "Earlier -0.5s")) { player.adjustSubtitleDelay(by: -0.5) }
                Button(L10n.localized("silk.app.ui.earlier_0_1s", defaultValue: "Earlier -0.1s")) { player.adjustSubtitleDelay(by: -0.1) }
                Divider()
                Button(L10n.localized("silk.app.ui.later_0_1s", defaultValue: "Later +0.1s")) { player.adjustSubtitleDelay(by: 0.1) }
                Button(L10n.localized("silk.app.ui.later_0_5s", defaultValue: "Later +0.5s")) { player.adjustSubtitleDelay(by: 0.5) }
                Button(L10n.localized("silk.app.ui.later_1_0s", defaultValue: "Later +1.0s")) { player.adjustSubtitleDelay(by: 1.0) }
                Divider()
                Button(L10n.localized("silk.app.ui.reset_sync_0_0s", defaultValue: "Reset Sync (0.0s)")) { player.resetSubtitleDelay() }
                    .disabled(abs(player.subtitleDelay) < 0.05)
            }
            .disabled(!canAdjustSync)

            let scalePct = Int(round(player.subtitleScale * 100))
            let scaleTitle = (isSubtitleActive && player.isActiveSubtitleBitmapBased)
                ? L10n.localizedFormat("silk.app.fmt.subtitle_scale_bitmap", defaultFormat: "%1$@ (%2$@)", L10n.subtitleScale, L10n.localized("silk.app.ui.bitmap", defaultValue: "Bitmap"))
                : L10n.localizedFormat("silk.app.fmt.subtitle_scale_pct", defaultFormat: "%1$@ (%2$lld%%)", L10n.subtitleScale, scalePct)
            Menu(scaleTitle) {
                ForEach([0.75, 0.85, 1.0, 1.15, 1.30, 1.50], id: \.self) { scaleOption in
                    let pct = Int(round(scaleOption * 100))
                    let isCurrent = abs(player.subtitleScale - scaleOption) < 0.04
                    let title = scaleOption == 1.0
                        ? "\(pct)% (\(L10n.speedNormal))"
                        : "\(pct)%"
                    Button {
                        let delta = scaleOption - player.subtitleScale
                        player.adjustSubtitleScale(by: delta)
                    } label: {
                        if isCurrent {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
                Divider()
                Button(L10n.localized("silk.app.ui.reset_scale_100", defaultValue: "Reset Scale (100%)")) { player.resetSubtitleScale() }
                    .disabled(abs(player.subtitleScale - 1.0) < 0.04)
            }
            .disabled(!canAdjustScale)

            let posValStr = abs(player.subtitleVerticalOffset) < 0.01 ? "0%" : String(format: "%+.0f%%", player.subtitleVerticalOffset * 100.0)
            Menu(L10n.localizedFormat("silk.app.fmt.subtitle_position_menu", defaultFormat: "%1$@ (%2$@)", L10n.subtitlePosition, posValStr)) {
                Button(L10n.increaseSubtitlePosition) { player.adjustSubtitleVerticalOffset(by: 0.05) }
                Button(L10n.decreaseSubtitlePosition) { player.adjustSubtitleVerticalOffset(by: -0.05) }
                Divider()
                Button(L10n.resetSubtitlePosition) { player.resetSubtitleVerticalOffset() }
                    .disabled(abs(player.subtitleVerticalOffset) < 0.01)
            }
            .disabled(!canAdjustSync)

            Divider()
            Button(L10n.localized("silk.cmd.add_external_subtitle", defaultValue: "+ Load External Subtitle...")) {
                player.openSubtitleDialog()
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
    }

    @ViewBuilder
    private func moreMenuContent(tier: HUDLayoutTier) -> some View {
        // 1. 如果在 minimal 模式下，包含倍速与静音切换
        if tier == .minimal {
            Menu(L10n.localizedFormat("silk.app.fmt.video_buffer", defaultFormat: "%1$@ (%2$@)", L10n.playbackSpeed, String(format: "%.2fx", player.speed))) {
                ForEach([0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                    let rateTitle = "\(String(format: "%.2fx", rate))\(rate == 1.0 ? " (" + L10n.speedNormal + ")" : "")"
                    Button {
                        player.setSpeed(rate)
                    } label: {
                        if abs(player.speed - rate) < 0.04 {
                            Label(rateTitle, systemImage: "checkmark")
                        } else {
                            Text(rateTitle)
                        }
                    }
                }
            }

            if !player.isAudioOnly {
                Button((player.isMuted ? L10n.unmuteAudio : L10n.muteAudio) + " (M)") {
                    player.toggleMute()
                }
            }
        }

        // 2. 如果在 compact 或 minimal 模式下，包含音轨
        if tier == .compact || tier == .minimal {
            let audioCount = player.audioTracks.count
            Menu(audioCount > 0 ? "\(L10n.audioTrackSelection) (\(audioCount))" : L10n.audioTrackSelection) {
                audioTracksMenuContent
            }
        }

        // 3. 如果在 compact 或 minimal 模式下，包含字幕
        if tier == .compact || tier == .minimal {
            let subCount = player.subtitleTracks.count
            Menu(subCount > 0 ? "\(L10n.subtitleTrackSelection) (\(subCount))" : L10n.subtitleTrackSelection) {
                subtitleTracksMenuContent
            }
        }

        // 4. 剧集 / 频道切换 (在 compact / minimal 模式)
        if tier == .compact || tier == .minimal {
            Divider()
            if player.hasLiveChannelContext {
                let canSwitch = player.liveChannelsContext.count > 1
                Button(L10n.localized("silk.app.ui.previous_channel_cmd_left", defaultValue: "Previous Channel (Cmd+Left)")) {
                    onPlayPrevious?()
                }
                .disabled(!canSwitch)

                Button(L10n.localized("silk.app.ui.next_channel_cmd_right", defaultValue: "Next Channel (Cmd+Right)")) {
                    onPlayNext?()
                }
                .disabled(!canSwitch)

                Button(L10n.localized("silk.app.ui.reconnect_live_stream_r", defaultValue: "Reconnect Live Stream (R)")) {
                    player.reconnectCurrentStream()
                }
            } else {
                Button(L10n.previousTrack + " (Cmd+Left)") {
                    onPlayPrevious?()
                }
                .disabled(!playlist.hasPrevious)

                Button(L10n.nextTrack + " (Cmd+Right)") {
                    onPlayNext?()
                }
                .disabled(!playlist.hasNext)
            }
        }

        if !player.isAudioOnly {
            Divider()

            // 5. 逐帧微调 (在 standard, compact, minimal 模式)
            Menu(L10n.frameStep) {
                Button(L10n.localized("silk.app.ui.previous_frame", defaultValue: "Previous Frame ( [ )")) {
                    player.stepFrame(forward: false)
                }
                Button(L10n.localized("silk.app.ui.next_frame", defaultValue: "Next Frame ( ] )")) {
                    player.stepFrame(forward: true)
                }
            }
            .disabled(player.isLiveStream)

            // 6. 画面旋转 (在 standard, compact, minimal 模式)
            Button(L10n.localized("silk.app.ui.rotate_video", defaultValue: "Rotate Video") + " (\(player.videoRotation)°) (Cmd+R)") {
                player.rotateVideo()
            }

            // 7. 截屏 (在 compact, minimal 模式)
            if tier == .compact || tier == .minimal {
                Menu(L10n.localized("silk.app.ui.screenshot", defaultValue: "Screenshot")) {
                    Button(L10n.localized("silk.app.ui.single_frame_cmd_s", defaultValue: "Single Frame (Cmd+S)")) {
                        triggerScreenshot()
                    }
                    Button(posterMenuTitle(includeShortcut: true)) {
                        triggerPosterScreenshot()
                    }
                    .disabled(player.isLiveStream)
                }
            }

            // 7.5 画质增强 Pro（单一管线）
            let isEnhanceBypassed = player.isHardwareDynamicVisionActive
            let enhanceMenuTitle = isEnhanceBypassed
                ? "\(L10n.localized("silk.app.ui.picture_enhance_pro_h", defaultValue: "Picture Enhance Pro (H)")) — \(L10n.localized("silk.app.ui.bypassed_dynamic_vision", defaultValue: "Bypassed (Dynamic Vision)"))"
                : L10n.localized("silk.app.ui.picture_enhance_pro_h", defaultValue: "Picture Enhance Pro (H)")
            Button {
                player.toggleHDR()
            } label: {
                if player.isHDREnabled && !isEnhanceBypassed {
                    Label(enhanceMenuTitle, systemImage: "checkmark")
                } else {
                    Text(enhanceMenuTitle)
                }
            }
        }

        Divider()

        // 8. 媒体检查器与偏好设置
        Button(L10n.mediaInspectorTitle + " (I)") {
            player.toggleInspector()
        }

        Button(L10n.localized("silk.app.fmt.settings_menu_shortcut", defaultValue: "Settings... (Cmd+,)")) {
            PlayerWindowManager.shared.openSettings()
        }
    }

    private func setupMouseMonitor() {
        if mouseMonitor == nil {
            var lastActivityTime: TimeInterval = 0
            mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel]) { [weak player] event in
                // Strictly ignore events occurring inside auxiliary windows like Settings
                if let settingsWin = PlayerWindowManager.shared.settingsWindow, event.window === settingsWin {
                    return event
                }
                guard let p = player else { return event }
                guard let hostWin = p.hostWindow else { return event }
                let mouseScreenLocation = NSEvent.mouseLocation
                if let settingsWin = PlayerWindowManager.shared.settingsWindow,
                   settingsWin.isVisible,
                   settingsWin.frame.contains(mouseScreenLocation) {
                    return event
                }
                if let evWin = event.window, evWin !== hostWin {
                    let isFullscreenAuxWindow = p.isFullscreen
                        && evWin.parent === hostWin
                        && (hostWin.screen?.frame.contains(mouseScreenLocation) ?? hostWin.frame.contains(mouseScreenLocation))
                    if !isFullscreenAuxWindow {
                        return event
                    }
                }

                // ISSUE-021: Multi-screen / Fullscreen protection
                // Ignore cursor movement on secondary screens, outside the player window, or over Settings
                let targetFrame = p.isFullscreen ? (hostWin.screen?.frame ?? hostWin.frame) : hostWin.frame
                guard targetFrame.contains(mouseScreenLocation) else {
                    return event
                }

                if event.type == .scrollWheel {
                    Task { @MainActor in
                        self.registerUserActivity()
                    }
                    return event
                }

                if event.type == .mouseMoved {
                    let now = CACurrentMediaTime()
                    if now - lastActivityTime < 0.04 { // 40ms (~25Hz) hardware gate eliminates cursor stickiness
                        return event
                    }
                    lastActivityTime = now
                }

                Task { @MainActor in
                    self.registerUserActivity()
                }
                return event
            }
        }
    }

    private func hideCursor() {
        guard !isCursorHidden else { return }
        guard let hostWin = player.hostWindow, hostWin.isKeyWindow else { return }
        guard NSApp.modalWindow == nil else { return }
        if PlayerWindowManager.shared.settingsWindow != nil { return }
        guard hostWin.frame.contains(NSEvent.mouseLocation) else { return }
        NSCursor.setHiddenUntilMouseMoves(true)
        isCursorHidden = true
    }

    private func showCursor() {
        guard isCursorHidden else { return }
        NSCursor.unhide()
        isCursorHidden = false
    }

    private func teardownMouseMonitor() {
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
        idleTask?.cancel()
        NSCursor.setHiddenUntilMouseMoves(false)
        showCursor()
        player.setTrafficLightsHidden(false)
    }

    private func registerUserActivity() {
        showCursor()
        player.setTrafficLightsHidden(false)
        player.reportUserActivity()
        if !isControlsVisible {
            withAnimation(.easeInOut(duration: 0.2)) {
                isControlsVisible = true
            }
        }
        if !player.isHUDVisible {
            player.isHUDVisible = true
        }
        idleTask?.cancel()
        guard !player.isScrubbing else { return } // Never auto-hide while scrubbing
        if player.isAudioOnly {
            // Audio mode: progress bar and bottom controls stay permanently visible for quick track switching
            return
        }
        // In windowed mode, do not auto-hide when paused
        if !player.isPlaying && !player.isFullscreen {
            return
        }
        idleTask = Task { @MainActor in
            while true {
                try? await Task.sleep(nanoseconds: 1_800_000_000) // 1.8 seconds idle timeout
                guard !Task.isCancelled else { return }
                guard !player.isScrubbing else { return } // Guard against delayed execution while scrubbing
                // Do not auto-hide HUD or hide cursor if settings window is open, modal dialog is active, or player window is not key
                guard let hostWin = player.hostWindow, hostWin.isKeyWindow else { return }
                guard NSApp.modalWindow == nil else { return }
                if PlayerWindowManager.shared.settingsWindow != nil {
                    return
                }
                if player.isMouseInProtectedHUDZone() {
                    continue
                }
                if player.isPlaying || player.isFullscreen {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        isControlsVisible = false
                    }
                    player.isHUDVisible = false
                    player.setTrafficLightsHidden(true)
                    hideCursor()
                }
                break
            }
        }
    }

    private func scheduleQuickChannelDockAutoDismiss() {
        quickChannelDockDismissTask?.cancel()
        guard player.isQuickChannelDockVisible else { return }
        quickChannelDockDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled else { return }
            if player.isHoveringQuickChannelDock {
                scheduleQuickChannelDockAutoDismiss()
                return
            }
            withAnimation(.easeInOut(duration: 0.22)) {
                player.setQuickChannelDockVisible(false)
            }
        }
    }

    private func triggerScreenshot() {
        player.takeScreenshot()
    }

    private func posterMenuTitle(includeShortcut: Bool) -> String {
        let isPro = SilkProLicenseEngine.shared.isProActive
        let remaining = AppSettings.shared.posterFreeTrialRemaining
        if isPro {
            return includeShortcut
                ? L10n.localized("silk.app.fmt.poster_grid_menu", defaultValue: "Poster Grid (Cmd+Shift+S)")
                : L10n.localized("silk.app.ui.poster_grid", defaultValue: "Poster Grid")
        } else if remaining > 0 {
            return includeShortcut
                ? L10n.localizedFormat("silk.app.fmt.poster_trial_menu", defaultFormat: "Poster Grid (Trial %1$lld/%2$lld) (Cmd+Shift+S)", remaining, AppSettings.posterFreeTrialLimit)
                : L10n.localizedFormat("silk.app.fmt.poster_trial_remaining", defaultFormat: "Poster Grid (Trial %1$lld/%2$lld)", remaining, AppSettings.posterFreeTrialLimit)
        } else {
            return includeShortcut
                ? L10n.localized("silk.app.fmt.poster_grid_pro_menu", defaultValue: "Poster Grid (PRO) (Cmd+Shift+S)")
                : L10n.localized("silk.app.fmt.poster_grid_pro_plain", defaultValue: "Poster Grid (PRO)")
        }
    }

    private func triggerPosterScreenshot() {
        let isPro = SilkProLicenseEngine.shared.isProActive
        guard AppSettings.shared.hasPosterAccess(isProActive: isPro) else {
            posterProHintTask?.cancel()
            withAnimation(.easeOut(duration: 0.12)) {
                showPosterProHint = true
            }
            posterProHintTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    showPosterProHint = false
                }
            }
            return
        }
        player.takePosterScreenshot()
    }
}

// MARK: - Reusable HUD Controls & Components

@MainActor
struct HUDInteractiveButtonStyle: ButtonStyle {
    var hoverScale: CGFloat = 1.05

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(.interactiveSpring(response: 0.22, dampingFraction: 0.68), value: configuration.isPressed)
    }
}

