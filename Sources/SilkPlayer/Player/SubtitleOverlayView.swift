import SwiftUI
import AppKit
import SilkCoreKit

/// Native Cinema Subtitle Overlay View for SilkPlayer.
/// Conforms to macOS Human Interface Guidelines & Professional Video Standards:
/// 1. PGS / SUP Blu-ray bitmap subtitles scale proportionally to exact video coordinates,
///    never stretched, never cut off, maintaining pixel-perfect Blu-ray master layout.
/// 2. Text subtitles (SRT, ASS, VTT) render in authentic cinema style:
///    - Dynamic font scaling proportional to video height (never miniature on 4K, never huge on small windows)
///    - Pure white typography with multi-directional high-contrast drop shadow (no machine-translation dark box)
///    - Adaptive bottom clearance that clears the HUD progress bar smoothly.
@MainActor
public struct SubtitleOverlayView: View {
    @ObservedObject var player: PlayerCore
    @ObservedObject var subtitleModel: SubtitleModel
    @State private var anchoredBottomTexts: [String] = []

    public init(player: PlayerCore) {
        self.player = player
        self.subtitleModel = player.subtitleModel
    }

    private func stabilizedBottomParts(_ rawParts: [SubtitlePart]) -> [SubtitlePart] {
        guard rawParts.count > 1 else { return rawParts }
        // Keep previously anchored bottom-most lines pinned at the end of the VStack so newly arriving
        // concurrent cues stack ABOVE rather than bouncing the primary reading line upward.
        return rawParts.sorted { lhs, rhs in
            let lText = lhs.text?.string ?? ""
            let rText = rhs.text?.string ?? ""
            let lIdx = anchoredBottomTexts.firstIndex(of: lText) ?? Int.min
            let rIdx = anchoredBottomTexts.firstIndex(of: rText) ?? Int.min
            return lIdx < rIdx
        }
    }

    public var body: some View {
        GeometryReader { geometry in
            let viewW = max(1.0, geometry.size.width)
            let viewH = max(1.0, geometry.size.height)

            // Compute exact aspect-fitted video display rectangle within view using transform
            let rawVideoW = CGFloat(player.displayVideoWidth > 0 ? player.displayVideoWidth : (player.videoWidth > 0 ? player.videoWidth : 1920))
            let rawVideoH = CGFloat(player.displayVideoHeight > 0 ? player.displayVideoHeight : (player.videoHeight > 0 ? player.videoHeight : 1080))
            let videoRect = player.transform.renderedVideoRect(
                in: CGSize(width: viewW, height: viewH),
                rawWidth: Int(rawVideoW),
                rawHeight: Int(rawVideoH),
                ratioSetting: player.videoAspectRatio
            )
            let renderedW = videoRect.width
            let renderedH = videoRect.height
            let originX = videoRect.minX
            let originY = videoRect.minY

            let canvasBitmaps = subtitleModel.parts.filter { $0.image != nil && $0.canvasSize != nil }
            let bitmapParts = subtitleModel.parts.filter { $0.image != nil && $0.canvasSize == nil }
            let resolvedBitmaps = Self.resolveBitmapFrames(
                bitmapParts: bitmapParts,
                videoW: rawVideoW,
                videoH: rawVideoH,
                renderedW: renderedW,
                renderedH: renderedH,
                originX: originX,
                originY: originY,
                viewW: viewW,
                viewH: viewH,
                subtitleScale: player.subtitleScale,
                isHUDVisible: player.isHUDVisible,
                isFullscreen: player.isFullscreen,
                subtitleVerticalOffset: player.subtitleVerticalOffset,
                isAdjustingSubtitlePosition: player.isAdjustingSubtitlePosition
            )
            let textParts = subtitleModel.parts.filter { $0.text != nil }
            let topTextParts = textParts.filter { $0.textPosition?.verticalAlign == .top }
            let centerTextParts = textParts.filter { $0.textPosition?.verticalAlign == .center }
            let bottomTextParts = textParts.filter { $0.textPosition?.verticalAlign != .top && $0.textPosition?.verticalAlign != .center }

            ZStack {
                // 0. libass ASS/SSA rendered effect subtitles (aligned 1:1 with videoRect)
                ForEach(canvasBitmaps) { part in
                    if let image = part.image,
                       let canvas = part.canvasSize,
                       canvas.width > 0,
                       canvas.height > 0 {
                        let scaleX = renderedW / canvas.width
                        let scaleY = renderedH / canvas.height
                        let drawW = image.size.width * scaleX
                        let drawH = image.size.height * scaleY
                        let drawX = originX + (part.origin.x * scaleX) + (drawW * 0.5)
                        let baseCenterY = originY + (part.origin.y * scaleY) + (drawH * 0.5)
                        let drawY = Self.resolvedCanvasBitmapCenterY(
                            baseCenterY: baseCenterY,
                            drawH: drawH,
                            partOriginY: part.origin.y,
                            canvasHeight: canvas.height,
                            renderedH: renderedH,
                            viewH: viewH,
                            verticalOffset: player.subtitleVerticalOffset,
                            isHUDVisible: player.isHUDVisible,
                            isAdjustingPosition: player.isAdjustingSubtitlePosition
                        )
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: drawW, height: drawH)
                            .position(x: drawX, y: drawY)
                    }
                }

                // 1. PGS / Bitmap subtitles (spatially positioned by origin with vertical collision avoidance)
                ForEach(resolvedBitmaps) { item in
                    Image(nsImage: item.image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: item.isFullFrame ? .fit : .fill)
                        .frame(width: item.frame.width, height: item.frame.height)
                        .position(x: item.frame.midX, y: item.frame.midY)
                }

                // 2. Cinema Text subtitles (SRT, ASS, VTT) with multi-cue vertical stacking defense
                if !textParts.isEmpty {
                    VStack(spacing: 0) {
                        if !topTextParts.isEmpty {
                            VStack(spacing: 6) {
                                ForEach(topTextParts) { part in
                                    if let attrText = part.text {
                                        renderTextSubtitleContent(
                                            attrText: attrText,
                                            renderedW: renderedW,
                                            renderedH: renderedH
                                        )
                                    }
                                }
                            }
                            .padding(.top, max(originY + 16.0, player.isFullscreen ? 24.0 : 48.0))
                        }

                        Spacer()

                        if !centerTextParts.isEmpty {
                            VStack(spacing: 6) {
                                ForEach(centerTextParts) { part in
                                    if let attrText = part.text {
                                        renderTextSubtitleContent(
                                            attrText: attrText,
                                            renderedW: renderedW,
                                            renderedH: renderedH
                                        )
                                    }
                                }
                            }
                            Spacer()
                        }

                        if !bottomTextParts.isEmpty {
                            let videoBottomMargin = max(0.0, viewH - (originY + renderedH))
                            let effectiveBottomPadding = Self.resolvedBottomTextPadding(
                                viewH: viewH,
                                videoBottomMargin: videoBottomMargin,
                                verticalOffset: player.subtitleVerticalOffset,
                                isHUDVisible: player.isHUDVisible,
                                isAdjustingPosition: player.isAdjustingSubtitlePosition
                            )
                            let stableBottom = stabilizedBottomParts(bottomTextParts)

                            VStack(spacing: 2) {
                                ForEach(stableBottom) { part in
                                    if let attrText = part.text {
                                        renderTextSubtitleContent(
                                            attrText: attrText,
                                            renderedW: renderedW,
                                            renderedH: renderedH
                                        )
                                    }
                                }
                            }
                            .padding(.bottom, effectiveBottomPadding)
                        }
                    }
                    .frame(width: viewW, height: viewH)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.18), value: player.isHUDVisible)
        .animation(.easeInOut(duration: 0.12), value: player.isAdjustingSubtitlePosition)
        .onChange(of: subtitleModel.parts.map { $0.text?.string ?? "" }) { _, newTexts in
            let bottomKeys = subtitleModel.parts
                .filter { $0.text != nil && $0.textPosition?.verticalAlign != .top && $0.textPosition?.verticalAlign != .center }
                .compactMap { $0.text?.string }
            if bottomKeys.isEmpty {
                anchoredBottomTexts.removeAll()
            } else {
                var kept = anchoredBottomTexts.filter { bottomKeys.contains($0) }
                for k in bottomKeys where !kept.contains(k) {
                    kept.insert(k, at: 0)
                }
                anchoredBottomTexts = kept
            }
            _ = newTexts
        }
    }

    // MARK: - PGS / Bitmap Subtitle Rendering (e.g. Red Sparrow, Blu-ray Remux)
    public struct ResolvedBitmapFrame: Identifiable {
        public let id: UUID
        public let image: NSImage
        public let frame: CGRect
        public let isFullFrame: Bool
    }

    /// Computes effective bottom padding for bottom-aligned text subtitles.
    /// Negative `verticalOffset` moves subtitles down into the bottom black bar (clamped to a safe 8pt floor).
    /// When the HUD is visible and the user is not actively adjusting position, raises the floor to 92pt.
    public static func resolvedBottomTextPadding(
        viewH: CGFloat,
        videoBottomMargin: CGFloat,
        verticalOffset: Double,
        isHUDVisible: Bool,
        isAdjustingPosition: Bool
    ) -> CGFloat {
        let minBottom: CGFloat = 8.0
        let defaultBottom = max(26.0, videoBottomMargin + 18.0)
        let maxBottom = max(defaultBottom + 100.0, min(viewH * 0.45, defaultBottom + viewH * 0.25))
        let clamped = max(-1.0, min(1.0, verticalOffset))
        let userBottom: CGFloat
        if clamped < 0 {
            userBottom = defaultBottom + CGFloat(clamped) * max(0.0, defaultBottom - minBottom)
        } else {
            userBottom = defaultBottom + CGFloat(clamped) * max(0.0, maxBottom - defaultBottom)
        }
        let shouldAvoidHUD = isHUDVisible && !isAdjustingPosition
        return shouldAvoidHUD ? max(userBottom, 92.0) : max(minBottom, userBottom)
    }

    /// Computes vertical center adjustment for libass ASS/SSA dialogue in the bottom half of the canvas.
    /// Top/mid-screen positioned signs stay anchored at their original video coordinates.
    public static func resolvedCanvasBitmapCenterY(
        baseCenterY: CGFloat,
        drawH: CGFloat,
        partOriginY: CGFloat,
        canvasHeight: CGFloat,
        renderedH: CGFloat,
        viewH: CGFloat,
        verticalOffset: Double,
        isHUDVisible: Bool,
        isAdjustingPosition: Bool
    ) -> CGFloat {
        let clamped = max(-1.0, min(1.0, verticalOffset))
        guard abs(clamped) >= 0.01, partOriginY >= canvasHeight * 0.50 else {
            return baseCenterY
        }
        let minTopCenterY = 14.0 + (drawH * 0.5)
        let safeBottomFloorY = viewH - ((isHUDVisible && !isAdjustingPosition) ? 94.0 : 14.0)
        let maxBottomCenterY = max(minTopCenterY, safeBottomFloorY - (drawH * 0.5))

        let targetCenterY: CGFloat
        if clamped < 0 {
            let maxDownRoom = max(0.0, (viewH - 14.0 - drawH * 0.5) - baseCenterY)
            targetCenterY = baseCenterY + CGFloat(-clamped) * maxDownRoom
        } else {
            let upRange = max(60.0, renderedH * 0.22)
            targetCenterY = baseCenterY - CGFloat(clamped) * upRange
        }
        return min(maxBottomCenterY, max(minTopCenterY, targetCenterY))
    }

    /// Computes view-space rects for all active bitmap subtitles and resolves vertical collisions
    /// when multiple cues share horizontal space (e.g. bilingual multi-rect PGS or HUD-clamped lines).
    public static func resolveBitmapFrames(
        bitmapParts: [SubtitlePart],
        videoW: CGFloat,
        videoH: CGFloat,
        renderedW: CGFloat,
        renderedH: CGFloat,
        originX: CGFloat,
        originY: CGFloat,
        viewW: CGFloat,
        viewH: CGFloat,
        subtitleScale: CGFloat,
        isHUDVisible: Bool,
        isFullscreen: Bool,
        subtitleVerticalOffset: Double = 0.0,
        isAdjustingSubtitlePosition: Bool = false
    ) -> [ResolvedBitmapFrame] {
        var items: [(part: SubtitlePart, image: NSImage, frame: CGRect, isFullFrame: Bool, minTopY: CGFloat)] = []
        items.reserveCapacity(bitmapParts.count)

        let clampedOffset = max(-1.0, min(1.0, subtitleVerticalOffset))
        let shouldAvoidHUD = isHUDVisible && !isAdjustingSubtitlePosition
        let minTopY = max(originY + 12.0, isFullscreen ? 16.0 : 44.0)
        let hudFloorY = viewH - (shouldAvoidHUD ? 94.0 : 14.0)
        let videoBottomEdge = originY + renderedH
        let allowBlackBar = clampedOffset < -0.005

        let userShiftY: CGFloat = {
            if clampedOffset < 0 {
                let bottomLimit = viewH - 14.0
                let roomDown = max(0.0, bottomLimit - (videoBottomEdge - 12.0))
                return CGFloat(-clampedOffset) * roomDown
            } else if clampedOffset > 0 {
                let upRange = max(60.0, renderedH * 0.22)
                return -CGFloat(clampedOffset) * upRange
            }
            return 0.0
        }()

        for part in bitmapParts {
            guard let image = part.image else { continue }
            let imgW = image.size.width
            let imgH = image.size.height

            // Case 1: Full-frame PGS composite (spans majority of Blu-ray 1080p / 2160p canvas)
            if (imgW >= videoW * 0.75 || imgW >= 1440.0) && imgH >= 360.0 {
                let pgsAspect = imgW / max(1.0, imgH)
                let fitW = renderedW * subtitleScale
                let fitH = fitW / pgsAspect
                let videoBottomMargin = max(0.0, viewH - videoBottomEdge)
                let hudLiftOffset: CGFloat = shouldAvoidHUD
                    ? min(renderedH * 0.22, max(0.0, 94.0 - videoBottomMargin))
                    : 0.0
                let baseCenterY = max(originY + fitH * 0.5, originY + (renderedH / 2.0) - hudLiftOffset)
                let shiftedCenterY = baseCenterY + userShiftY
                let minCenterY = 14.0 + fitH * 0.5
                let maxCenterY = max(minCenterY, viewH - 14.0 - fitH * 0.5)
                let centerY = min(maxCenterY, max(minCenterY, shiftedCenterY))
                let rect = CGRect(
                    x: (viewW / 2.0) - (fitW / 2.0),
                    y: centerY - (fitH / 2.0),
                    width: fitW,
                    height: fitH
                )
                items.append((part, image, rect, true, originY))
            }
            // Case 2: Sub-rectangle with explicit video-relative origin
            else if part.origin != .zero {
                let standard169Height = videoW * 9.0 / 16.0
                let isCropped = videoH < standard169Height * 0.90
                let pgsCanvasW: CGFloat = 1920.0
                let pgsCanvasH: CGFloat = isCropped ? (pgsCanvasW / (videoW / max(1.0, videoH))) : 1080.0
                let topLetterboxOffset = isCropped ? ((1080.0 - pgsCanvasH) / 2.0) : 0.0
                let adjustedOriginY = max(0.0, part.origin.y - topLetterboxOffset)

                let normX = part.origin.x / pgsCanvasW
                let normY = adjustedOriginY / pgsCanvasH
                let normW = imgW / pgsCanvasW
                let normH = imgH / pgsCanvasH

                let subW = normW * renderedW * subtitleScale
                let subH = normH * renderedH * subtitleScale
                let subCenterX = originX + (normX * renderedW) + (subW / 2.0)

                let isBottomZone = adjustedOriginY >= pgsCanvasH * 0.45
                let baseCenterY = originY + (normY * renderedH) + (subH / 2.0)
                let baseBottomY = baseCenterY + (subH / 2.0)
                let safeBottomY = viewH - 8.0
                let effectiveShiftY: CGFloat
                if !isBottomZone {
                    effectiveShiftY = 0.0
                } else if clampedOffset < 0 {
                    let roomDown = max(0.0, safeBottomY - baseBottomY)
                    effectiveShiftY = CGFloat(-clampedOffset) * roomDown
                } else if clampedOffset > 0 {
                    let upRange = max(60.0, renderedH * 0.22)
                    effectiveShiftY = -CGFloat(clampedOffset) * upRange
                } else {
                    effectiveShiftY = 0.0
                }
                let computedCenterY = baseCenterY + effectiveShiftY
                let minTopCenterY = minTopY + (subH / 2.0)
                let subFloorY = viewH - (shouldAvoidHUD ? 94.0 : 8.0)
                let lowerBound = (allowBlackBar && isBottomZone) ? subFloorY : min(videoBottomEdge - 12.0, hudFloorY)
                let maxBottomCenterY = lowerBound - (subH / 2.0)
                let subCenterY = min(max(minTopCenterY, maxBottomCenterY), max(minTopCenterY, computedCenterY))
                let rect = CGRect(
                    x: subCenterX - (subW / 2.0),
                    y: subCenterY - (subH / 2.0),
                    width: subW,
                    height: subH
                )
                items.append((part, image, rect, false, minTopY))
            }
            // Case 3: Cropped bitmap subtitle without origin (render proportionally at bottom-center of video)
            else {
                let fitScale = min(renderedW / max(1.0, imgW), renderedH / max(1.0, imgH))
                let subW = min(renderedW * 0.85, imgW * fitScale)
                let subH = max(1.0, subW * (imgH / max(1.0, imgW)))
                let safeBottomY = viewH - 8.0
                let defaultFloorY = viewH - 26.0
                let defaultBottomY = min(videoBottomEdge - 18.0, defaultFloorY)
                let hudFloorYCase3 = viewH - 94.0
                let minTopCenterY = minTopY + (subH / 2.0)
                let desiredBottomY: CGFloat
                if clampedOffset < 0 {
                    let roomDown = max(0.0, safeBottomY - defaultBottomY)
                    desiredBottomY = defaultBottomY + CGFloat(-clampedOffset) * roomDown
                } else if clampedOffset > 0 {
                    let upRange = max(60.0, renderedH * 0.22)
                    desiredBottomY = defaultBottomY - CGFloat(clampedOffset) * upRange
                } else {
                    desiredBottomY = defaultBottomY
                }
                let effectiveFloorY = shouldAvoidHUD ? hudFloorYCase3 : safeBottomY
                let targetBottomY = min(effectiveFloorY, desiredBottomY)
                let targetCenterY = max(minTopCenterY, targetBottomY - (subH / 2.0))
                let rect = CGRect(
                    x: (viewW / 2.0) - (subW / 2.0),
                    y: targetCenterY - (subH / 2.0),
                    width: subW,
                    height: subH
                )
                items.append((part, image, rect, false, minTopY))
            }
        }

        // Resolve vertical overlaps among non-full-frame sub-rects bottom-up so lower lines stay anchored
        // and upper/clamped lines stack cleanly above with a 6pt gap.
        let subRectIndices = items.indices.filter { !items[$0].isFullFrame }
        if subRectIndices.count > 1 {
            let bottomUpOrder = subRectIndices.sorted { lhsIdx, rhsIdx in
                let lhsY = items[lhsIdx].frame.midY
                let rhsY = items[rhsIdx].frame.midY
                if abs(lhsY - rhsY) > 0.5 {
                    return lhsY > rhsY
                }
                return lhsIdx > rhsIdx
            }
            let verticalGap: CGFloat = 6.0
            var placedRects: [CGRect] = []
            for idx in bottomUpOrder {
                var candidate = items[idx].frame
                let topLimit = items[idx].minTopY
                for existing in placedRects.sorted(by: { $0.minY > $1.minY }) {
                    let horizOverlap = min(candidate.maxX, existing.maxX) - max(candidate.minX, existing.minX)
                    if horizOverlap > 4.0 && candidate.maxY + verticalGap > existing.minY && candidate.minY < existing.maxY {
                        let shiftedY = existing.minY - verticalGap - candidate.height
                        candidate.origin.y = max(topLimit, shiftedY)
                    }
                }
                items[idx].frame = candidate
                placedRects.append(candidate)
            }
        }

        return items.map {
            ResolvedBitmapFrame(id: $0.part.id, image: $0.image, frame: $0.frame, isFullFrame: $0.isFullFrame)
        }
    }

    // MARK: - Text Subtitle Rendering (e.g. Spider-Man, Red Sparrow, SRT, ASS, VTT)
    @ViewBuilder
    private func renderTextSubtitleContent(
        attrText: NSAttributedString,
        renderedW: CGFloat,
        renderedH: CGFloat
    ) -> some View {
        let textStr = attrText.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if !textStr.isEmpty {
            // Dynamic cinema font size: ~5.0% of visible video height, scaled by user preference
            let baseFontSize = max(26.0, min(68.0, renderedH * 0.050))
            let finalFontSize = baseFontSize * player.subtitleScale
            let maxContentWidth = max(200.0, min(renderedW * 0.88, 1200.0))

            if let subtitleImage = generateCinemaSubtitleImage(
                attrText: attrText,
                fontSize: finalFontSize,
                maxWidth: maxContentWidth
            ) {
                Image(nsImage: subtitleImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: subtitleImage.size.width, height: subtitleImage.size.height)
            }
        }
    }

    /// Renders cinema-grade typography with 8-directional solid fill dilation,
    /// soft ambient drop shadow, and generous descender padding to guarantee zero Lego wireframe artifacts.
    private func generateCinemaSubtitleImage(
        attrText: NSAttributedString,
        fontSize: CGFloat,
        maxWidth: CGFloat
    ) -> NSImage? {
        let textStr = attrText.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !textStr.isEmpty else { return nil }

        let cacheKey = SubtitleCacheKey(text: textStr, fontSize: Int(fontSize), maxWidth: Int(maxWidth))
        if let cached = SubtitleImageCache.shared.image(for: cacheKey) {
            return cached
        }

        return autoreleasepool {
            let baseFont = SilkSubtitleParser.resolveCinemaSubtitleFont(size: fontSize, weight: .bold)
            // Dilation distance: solid outline thickness (8-way expansion)
            let d: CGFloat = max(1.5, fontSize * 0.035)
            // Generous vertical and horizontal padding for dilation, descenders (g, j, p, q, y) and ambient shadow
            let strokeMargin: CGFloat = ceil(d) + ceil(abs(baseFont.descender)) + 10.0

            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.alignment = .center
            paragraphStyle.lineBreakMode = .byWordWrapping
            paragraphStyle.lineSpacing = max(1.0, fontSize * 0.03)

            let blackAttrText = NSMutableAttributedString(attributedString: attrText)
            let whiteAttrText = NSMutableAttributedString(attributedString: attrText)
            let fullRange = NSRange(location: 0, length: attrText.length)

            // Normalize font while preserving existing style traits (e.g. italics from ASS / VTT) and CJK fallback chain
            blackAttrText.enumerateAttribute(.font, in: fullRange, options: []) { value, range, _ in
                var traits: NSFontDescriptor.SymbolicTraits = [.bold]
                if let existingFont = value as? NSFont {
                    if existingFont.fontDescriptor.symbolicTraits.contains(.italic) {
                        traits.insert(.italic)
                    }
                }
                let targetFont = SilkSubtitleParser.resolveCinemaSubtitleFont(size: fontSize, weight: .bold, traits: traits)
                blackAttrText.removeAttribute(.font, range: range)
                blackAttrText.addAttribute(.font, value: targetFont, range: range)

                whiteAttrText.removeAttribute(.font, range: range)
                whiteAttrText.addAttribute(.font, value: targetFont, range: range)
            }

            // CRITICAL FIX: Strictly ZERO .strokeWidth!
            // CJK characters in Apple CoreText must use pure solid fill to avoid composite glyph outline cross-stitching.
            blackAttrText.removeAttribute(.strokeWidth, range: fullRange)
            blackAttrText.removeAttribute(.strokeColor, range: fullRange)
            blackAttrText.addAttribute(.paragraphStyle, value: paragraphStyle, range: fullRange)
            blackAttrText.addAttribute(.foregroundColor, value: NSColor.black, range: fullRange)

            whiteAttrText.removeAttribute(.strokeWidth, range: fullRange)
            whiteAttrText.removeAttribute(.strokeColor, range: fullRange)
            whiteAttrText.addAttribute(.paragraphStyle, value: paragraphStyle, range: fullRange)
            whiteAttrText.addAttribute(.foregroundColor, value: NSColor.white, range: fullRange)

            let constraintWidth = max(100.0, maxWidth - (strokeMargin * 2.0))
            let textBounds = whiteAttrText.boundingRect(
                with: NSSize(width: constraintWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )

            let contentW = ceil(textBounds.width)
            let contentH = ceil(textBounds.height)
            let totalW = contentW + (strokeMargin * 2.0)
            let totalH = contentH + (strokeMargin * 2.0)
            let totalSize = NSSize(width: totalW, height: totalH)

            // Support full 2.0x / 3.0x Retina backing resolution
            let backingScale = NSScreen.main?.backingScaleFactor ?? 2.0
            let pixelW = max(1, Int(ceil(totalW * backingScale)))
            let pixelH = max(1, Int(ceil(totalH * backingScale)))

            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelW,
                pixelsHigh: pixelH,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) else { return nil }

            rep.size = totalSize
            let image = NSImage(size: totalSize)
            image.addRepresentation(rep)

            image.lockFocus()
            guard let ctx = NSGraphicsContext.current?.cgContext else {
                image.unlockFocus()
                return nil
            }

            let drawRect = NSRect(x: strokeMargin, y: strokeMargin, width: contentW, height: contentH)

            // Phase 1: High-contrast ambient shadow for bright HDR/SDR scenes
            ctx.saveGState()
            let shadowColor = NSColor.black.withAlphaComponent(0.80).cgColor
            ctx.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 3.0, color: shadowColor)
            blackAttrText.draw(in: drawRect.offsetBy(dx: 0, dy: -d))
            ctx.restoreGState()

            // Phase 2: 8-Directional Solid Fill Dilation (Pure Fill, Zero Stroke)
            // Eliminates all inner glyph wireframes while producing a solid, uniform outer border
            let offsets: [(CGFloat, CGFloat)] = [
                (-d, 0), (d, 0), (0, -d), (0, d),
                (-d, -d), (-d, d), (d, -d), (d, d)
            ]
            for (dx, dy) in offsets {
                blackAttrText.draw(in: drawRect.offsetBy(dx: dx, dy: dy))
            }

            // Phase 3: Pure white core text fill at center
            whiteAttrText.draw(in: drawRect)

            image.unlockFocus()

            SubtitleImageCache.shared.set(image, for: cacheKey)
            return image
        }
    }
}

// MARK: - Subtitle Memory Optimization: Zero-Allocation Image Cache
struct SubtitleCacheKey: Hashable, Sendable {
    let text: String
    let fontSize: Int
    let maxWidth: Int
}

final class SubtitleImageCache: @unchecked Sendable {
    static let shared = SubtitleImageCache()
    private let lock = NSLock()
    private var cache: [SubtitleCacheKey: NSImage] = [:]
    private var keysOrder: [SubtitleCacheKey] = []
    private let maxEntries = 8

    func image(for key: SubtitleCacheKey) -> NSImage? {
        lock.lock()
        defer { lock.unlock() }
        return cache[key]
    }

    func set(_ image: NSImage, for key: SubtitleCacheKey) {
        lock.lock()
        defer { lock.unlock() }
        if cache[key] == nil {
            if keysOrder.count >= maxEntries {
                let oldest = keysOrder.removeFirst()
                cache.removeValue(forKey: oldest)
            }
            keysOrder.append(key)
        }
        cache[key] = image
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll()
        keysOrder.removeAll()
    }
}
