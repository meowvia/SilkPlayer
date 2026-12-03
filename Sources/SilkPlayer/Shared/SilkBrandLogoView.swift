import SwiftUI
import AppKit
import SilkCoreKit

/// Unified cinema prime-lens brand emblem for SilkPlayer (Proposal 041).
/// Directly renders the built-in AppIcon raster asset matching the macOS Dock & About panel 1:1.
@MainActor
public struct SilkBrandLogoView: View {
    public var size: CGFloat = 84
    public var isInteractive: Bool = true
    public var forceProTheme: Bool? = nil

    @ObservedObject private var licenseEngine = SilkProLicenseEngine.shared
    @State private var isHovered: Bool = false

    public init(size: CGFloat = 84, isInteractive: Bool = true, forceProTheme: Bool? = nil) {
        self.size = size
        self.isInteractive = isInteractive
        self.forceProTheme = forceProTheme
    }

    private var isPro: Bool {
        forceProTheme ?? licenseEngine.isProActive
    }

    public var body: some View {
        ZStack {
            // Subtle optical ambient glow behind the lens housing
            RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: isPro ? [
                            Color(red: 0.90, green: 0.16, blue: 0.20).opacity(isHovered ? 0.34 : 0.16),
                            Color.clear
                        ] : [
                            Color(red: 0.30, green: 0.68, blue: 0.96).opacity(isHovered ? 0.34 : 0.16),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: size * 0.12,
                        endRadius: size * 0.72
                    )
                )
                .frame(width: size * 1.28, height: size * 1.28)
                .blur(radius: size * 0.16)
                .animation(.easeOut(duration: 0.25), value: isHovered)

            if let iconImage = SilkProIconManager.currentDisplayIcon(isProActive: isPro) {
                // AppIcon 1024px canvas uses standard macOS squircle padding (824/1024 ≈ 0.805).
                // Scaling frame by 1.24 makes the visible squircle body match `size` cleanly without clipping shadow.
                Image(nsImage: iconImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size * 1.24, height: size * 1.24)
            } else {
                // Minimal test-runner fallback when bundle resources are unavailable
                RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                    .fill(Color(red: 0.09, green: 0.11, blue: 0.16))
                    .frame(width: size, height: size)
                    .overlay(
                        SilkGlassIcon(.play, size: size * 0.36, tint: .white)
                    )
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(isInteractive && isHovered ? 1.05 : 1.0)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: isHovered)
        .onHover { hovering in
            if isInteractive {
                isHovered = hovering
            }
        }
    }
}

/// Shared obsidian-and-crimson glass PRO badge matching the Pro emblem palette.
@MainActor
public struct SilkProBadgeView: View {
    public var fontSize: CGFloat = 10
    public var horizontalPadding: CGFloat = 8
    public var verticalPadding: CGFloat = 2.5
    public var cornerRadius: CGFloat = 5
    public var isCapsule: Bool = false
    public var showsLockIcon: Bool = false
    public var isUnlocked: Bool = true

    public init(
        fontSize: CGFloat = 10,
        horizontalPadding: CGFloat = 8,
        verticalPadding: CGFloat = 2.5,
        cornerRadius: CGFloat = 5,
        isCapsule: Bool = false,
        showsLockIcon: Bool = false,
        isUnlocked: Bool = true
    ) {
        self.fontSize = fontSize
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.cornerRadius = cornerRadius
        self.isCapsule = isCapsule
        self.showsLockIcon = showsLockIcon
        self.isUnlocked = isUnlocked
    }

    public var body: some View {
        let shape = AnyShape(isCapsule ? AnyShape(Capsule()) : AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
        HStack(spacing: 3) {
            if showsLockIcon {
                SilkGlassSystemIcon("lock.fill", size: fontSize + 1.5, tint: Color(red: 0.96, green: 0.72, blue: 0.74))
            }
            Text("PRO")
                .font(.system(size: fontSize, weight: .heavy, design: .rounded))
        }
        .foregroundStyle(
            LinearGradient(
                colors: [
                    Color(red: 0.99, green: 0.94, blue: 0.95),
                    Color(red: 0.94, green: 0.68, blue: 0.71)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .background(
            shape.fill(Color(red: 0.16, green: 0.06, blue: 0.08).opacity(isUnlocked ? 0.88 : 0.72))
        )
        .overlay(
            shape.stroke(
                LinearGradient(
                    colors: [
                        Color(red: 0.90, green: 0.24, blue: 0.28).opacity(isUnlocked ? 0.72 : 0.55),
                        Color(red: 0.55, green: 0.14, blue: 0.18).opacity(isUnlocked ? 0.36 : 0.28)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.75
            )
        )
        .shadow(color: Color(red: 0.82, green: 0.15, blue: 0.19).opacity(0.22), radius: 3, x: 0, y: 1)
        .fixedSize()
    }
}
