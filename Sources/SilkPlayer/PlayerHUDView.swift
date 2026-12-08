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
        let inspectorWidth: CGFloat = tier != .minimal ? 38 : 0
        let estimatedTrailingWidth: CGFloat = clockWidth + 30 + inspectorWidth + 82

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
                .foregroundColor(.white.opacity(0.92))
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(
                    ZStack {
                        Capsule().fill(.ultraThinMaterial)
                        Capsule().fill(Color.black.opacity(0.20))
                    }
                )
                .shadow(color: Color.black.opacity(0.25), radius: 6, x: 0, y: 2)
        }
        .allowsHitTesting(false)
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
                .frame(height: player.isFullscreen ? 80 : 96)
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
                        .padding(.top, player.isFullscreen ? 16 : (player.isEffectiveVertical ? 12 : 40))
                        .allowsHitTesting(isHUDActive || player.isEnhanceTrialUpsellVisible)
                    Spacer()
                        .allowsHitTesting(false)

                    bottomControls(tier: tier, width: availableWidth)
                        .opacity(isHUDActive ? 1.0 : 0.0)
                        .allowsHitTesting(isHUDActive)
                }
                .padding(player.isFullscreen ? 0 : 8)
                .animation(.easeInOut(duration: 0.22), value: isHUDActive)
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: tier)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            setupMouseMonitor()
            registerUserActivity()
        }
        .onDisappear {
            teardownMouseMonitor()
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
        let hasCenterTitle = !isVertical && !player.mediaTitle.isEmpty && !player.isAudioOnly
        let topBarWidth = max(0, availableWidth - (player.isFullscreen ? 0 : 16) - 32)
        let effectiveHDRLabel: String? = (player.isHDRContent || player.isDolbyVision)
            ? (player.hdrFormatString.isEmpty ? (player.isDolbyVision ? "Dolby Vision" : "HDR") : player.hdrFormatString)
            : nil
        let hasResolution = player.videoWidth > 0 && player.videoHeight > 0 && !player.isEffectiveVertical
        let hasCodec = !player.isAudioOnly && !player.videoCodec.isEmpty && player.videoCodec != "Unknown"
        let visibility = HUDTopBarLayoutEngine.specVisibility(
            topBarWidth: topBarWidth,
            tier: tier,
            isFullscreen: player.isFullscreen,
            isVertical: isVertical,
            isAudioOnly: player.isAudioOnly,
            hasTitle: hasCenterTitle,
            hdrLabel: effectiveHDRLabel,
            hasResolution: hasResolution,
            hasCodec: hasCodec,
            showClockInTrailing: settings.showLocalTimeInFullscreen
        )
        let hasSpecBadges = !player.shouldHideFormatBadgesForEnhanceTrial && (
            visibility.showHDR || visibility.showResolution || visibility.showCodec || visibility.showMetal
        )
        let hasTrialCountdown = player.isEnhanceTrialCountdownVisible && player.enhanceTrialRemainingSeconds != nil
        let showLeadingSlot = !isVertical && (hasSpecBadges || hasTrialCountdown)
        let maxCenterWidth: CGFloat = max(160, tier == .expanded ? 460 : 280)

        return HUDTopBarLayout(maxCenterWidth: maxCenterWidth) {
            if showLeadingSlot {
                ZStack(alignment: .leading) {
                    if hasSpecBadges {
                        specBadgesRow(tier: tier, visibility: visibility, effectiveHDRLabel: effectiveHDRLabel)
                            .opacity(isHUDActive ? 1.0 : 0.0)
                            .allowsHitTesting(false)
                    }

                    enhanceTrialTopLeftOverlay
                }
                .padding(.leading, player.isFullscreen ? 0 : (tier == .minimal ? 54 : 70)) // Avoid traffic lights in windowed mode
                .animation(.easeInOut(duration: 0.22), value: player.shouldHideFormatBadgesForEnhanceTrial)
                .animation(.easeInOut(duration: 0.22), value: player.isEnhanceTrialCountdownVisible)
                .animation(.easeInOut(duration: 0.22), value: player.isEnhanceTrialUpsellVisible)
                .layoutValue(key: HUDTopBarSlotKey.self, value: .leading)
            }

            if hasCenterTitle {
                let sanitized = MediaFilenameSanitizer.sanitize(player.mediaTitle)
                Text(sanitized.headerTitle)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.90))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        ZStack {
                            Capsule().fill(.ultraThinMaterial)
                            Capsule().fill(Color.black.opacity(0.28))
                        }
                    )
                    .overlay(
                        Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
                    )
                    .shadow(color: Color.black.opacity(0.30), radius: 6, x: 0, y: 2)
                    .frame(maxWidth: maxCenterWidth)
                    .help(player.mediaTitle)
                    .opacity(isHUDActive ? 1.0 : 0.0)
                    .allowsHitTesting(false)
                    .layoutValue(key: HUDTopBarSlotKey.self, value: .center)
            }

            // Trailing: Optional Fullscreen Clock + Quick Action Buttons
            HStack(spacing: 8) {
                if player.isFullscreen && settings.showLocalTimeInFullscreen {
                    FullscreenClockView()
                        .opacity(isHUDActive ? 1.0 : 0.60)
                        .allowsHitTesting(false)
                }

                // Trailing Quick Action Buttons: Pin, Inspector, Close
                HStack(spacing: 8) {
                    // Window Pin / Always on Top Button
                    HUDCircleButton(
                        icon: settings.keepWindowOnTop ? "pin.fill" : "pin",
                        isActive: settings.keepWindowOnTop,
                        helpText: settings.keepWindowOnTop ? L10n.tr("Unpin Window", "取消窗口置顶") : L10n.tr("Keep Window on Top", "保持窗口置顶")
                    ) {
                        PlayerWindowManager.shared.toggleAlwaysOnTop()
                        let next = PlayerWindowManager.shared.isAlwaysOnTop
                        player.showOSD(.pictureAdjustment(name: L10n.tr("Always on Top", "窗口置顶"), value: next ? L10n.tr("On", "开启") : L10n.tr("Off", "关闭")))
                    }

                    // Media Inspector Button
                    if tier != .minimal && !isVertical {
                        HUDCircleButton(
                            icon: player.isInspectorVisible ? "info.circle.fill" : "info.circle",
                            isActive: player.isInspectorVisible,
                            helpText: L10n.tr("Media Properties (I)", "媒体属性 (I)")
                        ) {
                            player.toggleInspector()
                        }
                    }

                    // Return / Exit Playback Capsule Button
                    HUDReturnCapsuleButton(
                        helpText: L10n.tr("Return (Esc / Cmd+W)", "返回 (Esc / Cmd+W)")
                    ) {
                        player.isPlaylistDrawerVisible = false
                        player.isInspectorVisible = false
                        onClosePlayback?()
                    }
                }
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
                Text(L10n.tr("Picture Enhance Pro Preview · \(sec)s", "画质增强 Pro 试看剩余 \(sec)s"))
                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundColor(.white.opacity(0.95))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(Color.black.opacity(0.34))
                }
            )
            .overlay(
                Capsule().strokeBorder(Color.cyan.opacity(0.35), lineWidth: 0.7)
            )
            .shadow(color: Color.black.opacity(0.28), radius: 6, x: 0, y: 2)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    // MARK: - Real-time Media Spec Badges (HDR / 4K / Codec / Audio)
    private func specBadgesRow(
        tier: HUDLayoutTier,
        visibility: HUDTopBarSpecVisibility,
        effectiveHDRLabel: String?
    ) -> some View {
        HStack(spacing: 6) {
            // 1. Dynamic HDR / Dolby Vision Spec Badge (Read-only media specification indicator)
            if visibility.showHDR, let hdrLabel = effectiveHDRLabel {
                HStack(spacing: 4.5) {
                    SilkGlassSystemIcon(player.isDolbyVision ? "sparkles.tv" : "sun.max.fill", size: 13.5, tint: .orange)

                    Text(hdrLabel)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(
                    ZStack {
                        Capsule().fill(.ultraThinMaterial)
                        Capsule().fill(Color.black.opacity(0.28))
                    }
                )
                .overlay(
                    Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6)
                )
                .help(player.isDolbyVision ? "Dolby Vision" : "High Dynamic Range (HDR)")
            }

            // 2. Resolution Badge (e.g. 4K UHD, 1080p HD, 8K)
            if visibility.showResolution {
                Text(resolutionText)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundColor(.white.opacity(0.92))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4.5)
                    .background(
                        ZStack {
                            Capsule().fill(.ultraThinMaterial)
                            Capsule().fill(Color.black.opacity(0.28))
                        }
                    )
                    .overlay(
                        Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.6)
                    )
            }

            // 3. Codec Badge (e.g. HEVC, H.264, AV1, ProRes)
            if visibility.showCodec {
                Text(cleanCodecText)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundColor(.cyan.opacity(0.95))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4.5)
                    .background(
                        ZStack {
                            Capsule().fill(.ultraThinMaterial)
                            Capsule().fill(Color.cyan.opacity(0.12))
                        }
                    )
                    .overlay(
                        Capsule().strokeBorder(Color.cyan.opacity(0.30), lineWidth: 0.6)
                    )
            }

            // 4. Hardware Direct Zero-Copy Badge
            if visibility.showMetal {
                HStack(spacing: 3.5) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 5.5, height: 5.5)
                        .shadow(color: Color.green.opacity(0.8), radius: 3)
                    Text("METAL")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                        .foregroundColor(.green.opacity(0.95))
                }
                .fixedSize()
                .padding(.horizontal, 6.5)
                .padding(.vertical, 4.5)
                .background(
                    ZStack {
                        Capsule().fill(.ultraThinMaterial)
                        Capsule().fill(Color.black.opacity(0.28))
                    }
                )
                .overlay(
                    Capsule().strokeBorder(Color.green.opacity(0.30), lineWidth: 0.6)
                )
            }
        }
        .shadow(color: Color.black.opacity(0.25), radius: 6, x: 0, y: 2)
    }

    private var resolutionText: String {
        SilkMediaFormatHelper.resolutionText(width: player.videoWidth, height: player.videoHeight)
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
                .overlay(alignment: .topLeading) {
                    if showPosterProHint {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color(red: 0.86, green: 0.20, blue: 0.24))
                                .frame(width: 6, height: 6)
                            Text(L10n.tr("Poster Screenshot · Pro", "海报截图 · Pro 专属"))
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
                                Text(L10n.tr("Unlock Pro to Continue Picture Enhance", "解锁 Pro，继续使用画质增强"))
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
        HStack(spacing: spacing) {
            // 1. 上一集
            HUDTransportButton(
                icon: "backward.end.fill",
                size: (tier == .minimal || tier == .compact) ? 12 : 13,
                weight: .medium,
                disabled: !playlist.hasPrevious && !player.canRewindToStart,
                helpText: playlist.hasPrevious ? (playlist.previousItem.map { "\($0.title) (Cmd+Left)" } ?? L10n.previousTrack) : (player.canRewindToStart ? "\(L10n.previousTrack) (0:00)" : L10n.noPreviousTrack)
            ) {
                onPlayPrevious?()
            }
            .accessibilityLabel(L10n.previousTrack)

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

            // 3. 下一集
            HUDTransportButton(
                icon: "forward.end.fill",
                size: (tier == .minimal || tier == .compact) ? 12 : 13,
                weight: .medium,
                disabled: !playlist.hasNext,
                helpText: playlist.hasNext ? (playlist.nextItem.map { "\($0.title) (Cmd+Right)" } ?? L10n.nextTrack) : L10n.noNextTrack
            ) {
                onPlayNext?()
            }
            .accessibilityLabel(L10n.nextTrack)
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
                // 1. 倍速 (1.0x 常态弱化次级色，非 1.0x 高亮)
                HUDSpeedMenuButton(player: player)

                // 2. 截屏（单帧截图 / 海报截图双选项菜单）
                HUDMenuButton(
                    icon: "camera",
                    size: 14,
                    weight: .medium,
                    color: .white.opacity(0.90),
                    helpText: L10n.tr("Screenshot", "截图")
                ) {
                    Button(L10n.tr("Single Frame", "单帧截图")) {
                        triggerScreenshot()
                    }
                    Button(posterMenuTitle(includeShortcut: false)) {
                        triggerPosterScreenshot()
                    }
                }
                .accessibilityLabel(L10n.tr("Screenshot", "截图"))

                // 3. 画质增强 Pro
                let enhanceLabel = L10n.tr("Picture Enhance Pro", "画质增强 Pro")
                HUDTransportButton(
                    icon: player.isHDREnabled ? "sparkles.tv.fill" : "sparkles.tv",
                    size: 14,
                    weight: .medium,
                    color: player.isHDREnabled ? .cyan : .white.opacity(0.90),
                    helpText: "\(enhanceLabel) (H)"
                ) {
                    player.toggleHDR()
                }
                .accessibilityLabel(enhanceLabel)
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
                    helpText: L10n.tr("Audio Track Selection (A)", "音轨选择 (A)")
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
                    helpText: L10n.tr("Preferences (Cmd+,)", "偏好设置 (Cmd+,)")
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
                    helpText: L10n.tr("Toggle Fullscreen (F / Return)", "切换全屏 (F / 回车)"),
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
            Button("＋ " + L10n.loadExternalSubtitle) {
                player.openSubtitleDialog()
            }
            Divider()
            Text(L10n.tr("No Embedded Subtitles", "无内封字幕"))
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
            Menu(L10n.subtitleDelay + " (\(delayValStr))") {
                Button(L10n.tr("Earlier -1.0s", "提前 1.0 秒")) { player.adjustSubtitleDelay(by: -1.0) }
                Button(L10n.tr("Earlier -0.5s", "提前 0.5 秒")) { player.adjustSubtitleDelay(by: -0.5) }
                Button(L10n.tr("Earlier -0.1s", "提前 0.1 秒")) { player.adjustSubtitleDelay(by: -0.1) }
                Divider()
                Button(L10n.tr("Later +0.1s", "延后 0.1 秒")) { player.adjustSubtitleDelay(by: 0.1) }
                Button(L10n.tr("Later +0.5s", "延后 0.5 秒")) { player.adjustSubtitleDelay(by: 0.5) }
                Button(L10n.tr("Later +1.0s", "延后 1.0 秒")) { player.adjustSubtitleDelay(by: 1.0) }
                Divider()
                Button(L10n.tr("Reset Sync (0.0s)", "重置时间轴 (0.0s)")) { player.resetSubtitleDelay() }
                    .disabled(abs(player.subtitleDelay) < 0.05)
            }
            .disabled(!canAdjustSync)

            let scalePct = Int(round(player.subtitleScale * 100))
            let scaleTitle = (isSubtitleActive && player.isActiveSubtitleBitmapBased)
                ? "\(L10n.subtitleScale) (\(L10n.tr("Bitmap", "图形字幕")))"
                : "\(L10n.subtitleScale) (\(scalePct)%)"
            Menu(scaleTitle) {
                ForEach([0.75, 0.85, 1.0, 1.15, 1.30, 1.50], id: \.self) { scaleOption in
                    let pct = Int(round(scaleOption * 100))
                    let isCurrent = abs(player.subtitleScale - scaleOption) < 0.04
                    let title = scaleOption == 1.0
                        ? "\(pct)% (\(L10n.speedNormal))"
                        : "\(pct)%"
                    Button(isCurrent ? "✓ \(title)" : title) {
                        let delta = scaleOption - player.subtitleScale
                        player.adjustSubtitleScale(by: delta)
                    }
                }
                Divider()
                Button(L10n.tr("Reset Scale (100%)", "恢复默认大小 (100%)")) { player.resetSubtitleScale() }
                    .disabled(abs(player.subtitleScale - 1.0) < 0.04)
            }
            .disabled(!canAdjustScale)

            Divider()
            Button("＋ " + L10n.loadExternalSubtitle) {
                player.openSubtitleDialog()
            }
            Divider()
            ForEach(player.subtitleTracks) { track in
                Button(track.id == player.selectedSubtitleTrackId ? "✓ \(track.displayName)" : track.displayName) {
                    player.setSubtitleTrack(id: track.id, notifyOSD: true)
                }
            }
        }
    }

    @ViewBuilder
    private func moreMenuContent(tier: HUDLayoutTier) -> some View {
        // 1. 如果在 minimal 模式下，包含倍速与静音切换
        if tier == .minimal {
            Menu(L10n.playbackSpeed + " (\(String(format: "%.2fx", player.speed)))") {
                ForEach([0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                    Button(abs(player.speed - rate) < 0.04 ? "✓ \(String(format: "%.2fx", rate))\(rate == 1.0 ? " (" + L10n.speedNormal + ")" : "")" : "\(String(format: "%.2fx", rate))\(rate == 1.0 ? " (" + L10n.speedNormal + ")" : "")") {
                        player.setSpeed(rate)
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

        // 4. 剧集切换 (在 compact / minimal 模式)
        if tier == .compact || tier == .minimal {
            Divider()
            Button(L10n.previousTrack + " (Cmd+Left)") {
                onPlayPrevious?()
            }
            .disabled(!playlist.hasPrevious)

            Button(L10n.nextTrack + " (Cmd+Right)") {
                onPlayNext?()
            }
            .disabled(!playlist.hasNext)
        }

        if !player.isAudioOnly {
            Divider()

            // 5. 逐帧微调 (在 standard, compact, minimal 模式)
            Menu(L10n.frameStep) {
                Button(L10n.tr("Previous Frame ( [ )", "上一帧 ( [ )")) {
                    player.stepFrame(forward: false)
                }
                Button(L10n.tr("Next Frame ( ] )", "下一帧 ( ] )")) {
                    player.stepFrame(forward: true)
                }
            }

            // 6. 画面旋转 (在 standard, compact, minimal 模式)
            Button(L10n.tr("Rotate Video", "画面旋转") + " (\(player.videoRotation)°) [R]") {
                player.rotateVideo()
            }

            // 7. 截屏 (在 compact, minimal 模式)
            if tier == .compact || tier == .minimal {
                Menu(L10n.tr("Screenshot", "截图")) {
                    Button(L10n.tr("Single Frame (Cmd+S)", "单帧截图 (Cmd+S)")) {
                        triggerScreenshot()
                    }
                    Button(posterMenuTitle(includeShortcut: true)) {
                        triggerPosterScreenshot()
                    }
                }
            }

            // 7.5 画质增强 Pro（单一管线）
            let enhanceMenuTitle = L10n.tr("Picture Enhance Pro (H)", "画质增强 Pro (H)")
            Button(enhanceMenuTitle + (player.isHDREnabled ? " ✓" : "")) {
                player.toggleHDR()
            }
        }

        Divider()

        // 8. 媒体检查器与偏好设置
        Button(L10n.mediaInspectorTitle + " (I)") {
            player.toggleInspector()
        }

        Button(L10n.settings + "... (Cmd+,)") {
            PlayerWindowManager.shared.openSettings()
        }
    }

    public func cycleSpeed() {
        let speeds: [Double] = [1.0, 1.25, 1.5, 2.0, 0.25, 0.5, 0.75]
        let current = player.speed
        if let idx = speeds.firstIndex(where: { abs($0 - current) < 0.05 }) {
            let nextIdx = (idx + 1) % speeds.count
            player.setSpeed(speeds[nextIdx])
        } else {
            player.setSpeed(1.0)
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
                if let evWin = event.window, evWin !== hostWin {
                    return event
                }

                // ISSUE-021: Multi-screen / Fullscreen protection
                // Ignore cursor movement on secondary screens or outside the player window
                let mouseScreenLocation = NSEvent.mouseLocation
                guard hostWin.frame.contains(mouseScreenLocation) else {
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

    private func triggerScreenshot() {
        player.takeScreenshot()
    }

    private func posterMenuTitle(includeShortcut: Bool) -> String {
        let isPro = SilkProLicenseEngine.shared.isProActive
        let remaining = AppSettings.shared.posterFreeTrialRemaining
        let shortcut = includeShortcut ? " (Cmd+Shift+S)" : ""
        if isPro {
            return L10n.tr("Poster Grid", "海报截图") + shortcut
        } else if remaining > 0 {
            return L10n.tr("Poster Grid (Trial \(remaining)/\(AppSettings.posterFreeTrialLimit))", "海报截图 (试用 \(remaining)/\(AppSettings.posterFreeTrialLimit))") + shortcut
        } else {
            return L10n.tr("Poster Grid (PRO)", "海报截图 (PRO)") + shortcut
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

