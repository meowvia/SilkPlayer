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

