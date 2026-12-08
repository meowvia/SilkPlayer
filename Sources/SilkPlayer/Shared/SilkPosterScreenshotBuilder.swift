import Foundation
import AppKit
import CoreGraphics
import CoreImage

public enum SilkPosterMatStyle: String, CaseIterable, Identifiable, Sendable {
    case adaptiveMist
    case galleryIvory

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .adaptiveMist: return L10n.tr("Adaptive Mist", "自适应轻雾")
        case .galleryIvory: return L10n.tr("Warm Linen", "暖亚麻")
        }
    }
}

public enum SilkPosterLayoutMode: String, CaseIterable, Identifiable, Sendable {
    case storyboard
    case singleFrame

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .storyboard: return L10n.tr("1+3 Storyboard", "1+3 故事板")
        case .singleFrame: return L10n.tr("Single Frame", "极简单帧")
        }
    }
}

public struct SilkPosterCandidateFrame: @unchecked Sendable {
    public let time: Double
    public let image: CGImage

    public init(time: Double, image: CGImage) {
        self.time = time
        self.image = image
    }
}

public struct SilkPosterFrameMetrics: Sendable, Equatable {
    public let meanLuminance: Double
    public let luminanceStdDev: Double
    public let laplacianVariance: Double
    public let isBlackOrFlat: Bool
    public let qualityScore: Double
    public let structureFingerprint: [Double]
    public let colorFingerprint: [Double]

    public init(
        meanLuminance: Double,
        luminanceStdDev: Double,
        laplacianVariance: Double,
        isBlackOrFlat: Bool,
        qualityScore: Double,
        structureFingerprint: [Double] = [],
        colorFingerprint: [Double] = []
    ) {
        self.meanLuminance = meanLuminance
        self.luminanceStdDev = luminanceStdDev
        self.laplacianVariance = laplacianVariance
        self.isBlackOrFlat = isBlackOrFlat
        self.qualityScore = qualityScore
        self.structureFingerprint = structureFingerprint
        self.colorFingerprint = colorFingerprint
    }
}

public struct SilkPosterStorySelection: @unchecked Sendable {
    public let hero: SilkPosterCandidateFrame
    public let triptych: [SilkPosterCandidateFrame]
    public let isGalleryGrid: Bool

    public init(hero: SilkPosterCandidateFrame, triptych: [SilkPosterCandidateFrame], isGalleryGrid: Bool) {
        self.hero = hero
        self.triptych = triptych
        self.isGalleryGrid = isGalleryGrid
    }
}

public struct SilkPosterMetadata: @unchecked Sendable {
    public let title: String
    public let resolutionText: String
    public let formatSummary: String
    public let captureTimestampText: String
    public let isProActive: Bool
    public let logoImage: NSImage?
    public let subtitleLines: [String]
    public let matStyle: SilkPosterMatStyle
    public let layoutMode: SilkPosterLayoutMode

    public init(
        title: String,
        resolutionText: String,
        formatSummary: String,
        captureTimestampText: String = "",
        isProActive: Bool = false,
        logoImage: NSImage? = nil,
        subtitleLines: [String] = [],
        matStyle: SilkPosterMatStyle = .adaptiveMist,
        layoutMode: SilkPosterLayoutMode = .storyboard
    ) {
        self.title = title
        self.resolutionText = resolutionText
        self.formatSummary = formatSummary
        self.captureTimestampText = captureTimestampText
        self.isProActive = isProActive
        self.logoImage = logoImage
        self.subtitleLines = subtitleLines
        self.matStyle = matStyle
        self.layoutMode = layoutMode
    }
}

private struct GalleryPalette {
    let bgTop: CGColor
    let bgBottom: CGColor
    let inkPrimary: NSColor
    let inkSecondary: NSColor
    let divider: CGColor
    let frameBorder: CGColor
}

/// Evaluates frame sharpness, detects common letterbox black bars, computes visual fingerprints,
/// and renders fixed 2400x1800 (4:3) Gallery posters.
public enum SilkPosterScreenshotBuilder {

    public static let canvasWidth = 2400
    public static let canvasHeight = 1800
    private static let fingerprintWidth = 16
    private static let fingerprintHeight = 9

    // MARK: - Sparse Sampling Schedule

    /// Computes 10 sparse keyframe timestamps around `centerTime` within the same scene (±40s for standard movies).
    public static func sparseSampleTimestamps(centerTime: Double, duration: Double) -> [Double] {
        let offsets: [Double] = [-0.90, -0.68, -0.46, -0.26, -0.10, 0.10, 0.26, 0.46, 0.68, 0.90]
        let radius: Double
        if duration > 0 && duration < 120.0 {
            radius = min(40.0, max(6.0, duration * 0.35))
        } else {
            radius = 40.0
        }

        guard duration > 1.0 else {
            return [max(0.0, centerTime)]
        }

        let minT = 0.5
        let maxT = max(minT, duration - 0.5)
        let availableSpan = maxT - minT
        if availableSpan < 1.0 {
            return [max(0.0, min(duration * 0.5, centerTime))]
        }

        if availableSpan >= radius * 2.0 {
            let clampedCenter = min(max(centerTime, minT + radius), maxT - radius)
            return offsets.map { min(maxT, max(minT, clampedCenter + $0 * radius)) }
        }

        return (0..<10).map { idx in
            let ratio = Double(idx) / 9.0
            return minT + ratio * availableSpan
        }
    }

    // MARK: - Auto Letterbox Crop (Common Safe Intersection)

    public static func detectCommonLetterboxCrop(for images: [CGImage]) -> (topRatio: CGFloat, bottomRatio: CGFloat) {
        guard !images.isEmpty else { return (0, 0) }
        var minTop: CGFloat = 1.0
        var minBottom: CGFloat = 1.0

        for img in images {
            let (t, b) = detectSingleLetterbox(img)
            minTop = min(minTop, t)
            minBottom = min(minBottom, b)
        }

        guard minTop > 0.005 || minBottom > 0.005 else { return (0, 0) }
        guard abs(minTop - minBottom) <= 0.03,
              minTop <= 0.18,
              minBottom <= 0.18 else {
            return (0, 0)
        }

        if let first = images.first, first.height > 0 {
            let remainingH = CGFloat(first.height) * (1.0 - minTop - minBottom)
            if remainingH > 0 {
                let effectiveRatio = CGFloat(first.width) / remainingH
                if effectiveRatio > 2.65 {
                    return (0, 0)
                }
            }
        }
        return (minTop, minBottom)
    }

    private static func detectSingleLetterbox(_ image: CGImage) -> (topRatio: CGFloat, bottomRatio: CGFloat) {
        let srcW = max(1, image.width)
        let srcH = max(1, image.height)
        let scanW = min(160, srcW)
        let scanH = max(24, Int((Double(scanW) * Double(srcH) / Double(srcW)).rounded()))

        var gray = [UInt8](repeating: 0, count: scanW * scanH)
        let graySpace = CGColorSpaceCreateDeviceGray()
        let ok = gray.withUnsafeMutableBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: scanW,
                      height: scanH,
                      bitsPerComponent: 8,
                      bytesPerRow: scanW,
                      space: graySpace,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: scanW, height: scanH))
            return true
        }
        guard ok else { return (0, 0) }

        func isBlackRow(_ row: Int) -> Bool {
            let start = row * scanW
            var sum = 0.0
            var sqSum = 0.0
            for x in 0..<scanW {
                let v = Double(gray[start + x]) / 255.0
                sum += v
                sqSum += v * v
            }
            let n = Double(scanW)
            let mean = sum / n
            let std = sqrt(max(0.0, (sqSum / n) - (mean * mean)))
            return mean < (14.0 / 255.0) && std < (6.0 / 255.0)
        }

        // CoreGraphics buffer row 0 is top of image
        var topRows = 0
        let maxScanRows = Int(Double(scanH) * 0.22)
        while topRows < maxScanRows && isBlackRow(topRows) {
            topRows += 1
        }

        var bottomRows = 0
        while bottomRows < maxScanRows && isBlackRow(scanH - 1 - bottomRows) {
            bottomRows += 1
        }

        return (CGFloat(topRows) / CGFloat(scanH), CGFloat(bottomRows) / CGFloat(scanH))
    }

    private static func croppingLetterbox(_ image: CGImage, topRatio: CGFloat, bottomRatio: CGFloat) -> CGImage {
        guard topRatio > 0.005 || bottomRatio > 0.005 else { return image }
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let cropTop = (h * topRatio).rounded(.down)
        let cropBottom = (h * bottomRatio).rounded(.down)
        let newH = h - cropTop - cropBottom
        guard newH > 16 else { return image }
        // CGImage.cropping uses top-left origin
        let rect = CGRect(x: 0, y: cropTop, width: w, height: newH)
        return image.cropping(to: rect) ?? image
    }

    // MARK: - Sharpness, Black-Frame Filtering & Visual Fingerprint

    public static func evaluateFrameMetrics(_ cgImage: CGImage) -> SilkPosterFrameMetrics {
        let srcW = max(1, cgImage.width)
        let srcH = max(1, cgImage.height)
        let maxSampleDim = 128
        let sampleW: Int
        let sampleH: Int
        if srcW >= srcH {
            sampleW = min(maxSampleDim, max(16, srcW))
            sampleH = max(12, Int((Double(sampleW) * Double(srcH) / Double(srcW)).rounded()))
        } else {
            sampleH = min(maxSampleDim, max(16, srcH))
            sampleW = max(12, Int((Double(sampleH) * Double(srcW) / Double(srcH)).rounded()))
        }

        let pixelCount = sampleW * sampleH
        var grayPixels = [UInt8](repeating: 0, count: pixelCount)
        let graySpace = CGColorSpaceCreateDeviceGray()
        let ok = grayPixels.withUnsafeMutableBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: sampleW,
                      height: sampleH,
                      bitsPerComponent: 8,
                      bytesPerRow: sampleW,
                      space: graySpace,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))
            return true
        }

        guard ok else {
            return SilkPosterFrameMetrics(
                meanLuminance: 0,
                luminanceStdDev: 0,
                laplacianVariance: 0,
                isBlackOrFlat: true,
                qualityScore: 0
            )
        }

        var sumLuma = 0.0
        var sumSqLuma = 0.0
        for p in grayPixels {
            let v = Double(p) / 255.0
            sumLuma += v
            sumSqLuma += v * v
        }
        let n = Double(pixelCount)
        let meanLuma = sumLuma / n
        let varianceLuma = max(0.0, (sumSqLuma / n) - (meanLuma * meanLuma))
        let stdDevLuma = sqrt(varianceLuma)

        var lapSum = 0.0
        var lapSqSum = 0.0
        var lapCount = 0
        if sampleW >= 3 && sampleH >= 3 {
            for y in 1..<(sampleH - 1) {
                let row = y * sampleW
                for x in 1..<(sampleW - 1) {
                    let idx = row + x
                    let c = Double(grayPixels[idx]) / 255.0
                    let l = Double(grayPixels[idx - 1]) / 255.0
                    let r = Double(grayPixels[idx + 1]) / 255.0
                    let u = Double(grayPixels[idx - sampleW]) / 255.0
                    let d = Double(grayPixels[idx + sampleW]) / 255.0
                    let lap = 4.0 * c - l - r - u - d
                    lapSum += lap
                    lapSqSum += lap * lap
                    lapCount += 1
                }
            }
        }
        let lapMean = lapCount > 0 ? (lapSum / Double(lapCount)) : 0.0
        let lapVar = lapCount > 0 ? max(0.0, (lapSqSum / Double(lapCount)) - (lapMean * lapMean)) : 0.0

        let isBlackOrFlat = (meanLuma < 0.045) || (meanLuma > 0.965) || (stdDevLuma < 0.025)
        let contrastWeight = 0.65 + 0.35 * min(stdDevLuma / 0.20, 1.0)
        let rawScore = lapVar * contrastWeight
        let qualityScore = isBlackOrFlat ? (rawScore * 0.005) : max(1e-7, rawScore)

        let (structureFP, colorFP) = computeVisualFingerprint(cgImage)

        return SilkPosterFrameMetrics(
            meanLuminance: meanLuma,
            luminanceStdDev: stdDevLuma,
            laplacianVariance: lapVar,
            isBlackOrFlat: isBlackOrFlat,
            qualityScore: qualityScore,
            structureFingerprint: structureFP,
            colorFingerprint: colorFP
        )
    }

    private static func computeVisualFingerprint(_ cgImage: CGImage) -> ([Double], [Double]) {
        let fpW = fingerprintWidth
        let fpH = fingerprintHeight
        let fpCount = fpW * fpH
        var rgba = [UInt8](repeating: 0, count: fpCount * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)

        let drawn = rgba.withUnsafeMutableBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: fpW,
                      height: fpH,
                      bitsPerComponent: 8,
                      bytesPerRow: fpW * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: fpW, height: fpH))
            return true
        }

        guard drawn else {
            return ([Double](repeating: 0, count: fpCount), [0, 0, 0])
        }

        var luma = [Double](repeating: 0, count: fpCount)
        var sumY = 0.0
        var sumR = 0.0
        var sumG = 0.0
        var sumB = 0.0

        for i in 0..<fpCount {
            let offset = i * 4
            let r = Double(rgba[offset]) / 255.0
            let g = Double(rgba[offset + 1]) / 255.0
            let b = Double(rgba[offset + 2]) / 255.0
            let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            luma[i] = y
            sumY += y
            sumR += r
            sumG += g
            sumB += b
        }

        let countD = Double(fpCount)
        let meanY = sumY / countD
        var sqDiff = 0.0
        for y in luma {
            let d = y - meanY
            sqDiff += d * d
        }
        let stdY = max(0.05, sqrt(sqDiff / countD))
        let normalizedStruct = luma.map { ($0 - meanY) / stdY }
        let colorAvg = [sumR / countD, sumG / countD, sumB / countD]
        return (normalizedStruct, colorAvg)
    }

    /// Computes normalized visual difference in [0.0, 1.0] combining structure L1 (75%) and color L1 (25%).
    public static func visualDifference(_ lhs: SilkPosterFrameMetrics, _ rhs: SilkPosterFrameMetrics) -> Double {
        let structCount = min(lhs.structureFingerprint.count, rhs.structureFingerprint.count)
        let structDiff: Double
        if structCount > 0 {
            var sumAbs = 0.0
            for i in 0..<structCount {
                sumAbs += abs(lhs.structureFingerprint[i] - rhs.structureFingerprint[i])
            }
            structDiff = min(1.0, (sumAbs / Double(structCount)) / 1.6)
        } else {
            structDiff = 0.0
        }

        let colorCount = min(lhs.colorFingerprint.count, rhs.colorFingerprint.count)
        let colorDiff: Double
        if colorCount > 0 {
            var sumColor = 0.0
            for i in 0..<colorCount {
                sumColor += abs(lhs.colorFingerprint[i] - rhs.colorFingerprint[i])
            }
            colorDiff = min(1.0, sumColor / Double(colorCount))
        } else {
            colorDiff = 0.0
        }

        return min(1.0, max(0.0, 0.75 * structDiff + 0.25 * colorDiff))
    }

    // MARK: - Cross-Shot Story Frame Selection

    public static func selectStoryFrames(
        hero: SilkPosterCandidateFrame,
        candidates: [SilkPosterCandidateFrame]
    ) -> SilkPosterStorySelection {
        let heroMetrics = evaluateFrameMetrics(hero.image)
        var pool: [(frame: SilkPosterCandidateFrame, metrics: SilkPosterFrameMetrics)] = candidates.compactMap { candidate in
            let metrics = evaluateFrameMetrics(candidate.image)
            guard !metrics.isBlackOrFlat else { return nil }
            return (candidate, metrics)
        }

        var selectedMetrics: [SilkPosterFrameMetrics] = [heroMetrics]
        var triptych: [SilkPosterCandidateFrame] = []
        triptych.reserveCapacity(3)

        for _ in 0..<3 {
            var bestIdx: Int?
            var bestScore = -1.0

            for (idx, item) in pool.enumerated() {
                let minDiff = selectedMetrics.map { visualDifference(item.metrics, $0) }.min() ?? 0.0
                guard minDiff >= 0.11 else { continue }
                let diffWeight = 0.35 + 0.65 * min(minDiff / 0.28, 1.0)
                let combinedScore = item.metrics.qualityScore * diffWeight
                if combinedScore > bestScore {
                    bestScore = combinedScore
                    bestIdx = idx
                }
            }

            guard let chosenIdx = bestIdx else { break }
            let chosen = pool.remove(at: chosenIdx)
            selectedMetrics.append(chosen.metrics)
            triptych.append(chosen.frame)
        }

        if triptych.count == 3 {
            triptych.sort { $0.time < $1.time }
            return SilkPosterStorySelection(hero: hero, triptych: triptych, isGalleryGrid: true)
        }
        return SilkPosterStorySelection(hero: hero, triptych: [], isGalleryGrid: false)
    }

    public static func selectBestNineFrames(from candidates: [SilkPosterCandidateFrame]) -> [SilkPosterCandidateFrame] {
        guard !candidates.isEmpty else { return [] }
        let sorted = candidates.sorted { $0.time < $1.time }
        let scored = sorted.enumerated().map { ($0, $1, evaluateFrameMetrics($1.image)) }
        let minT = sorted.first!.time
        let maxT = sorted.last!.time
        let span = max(0.001, maxT - minT)
        let segCount = 9
        var used = Set<Int>()
        var chosen: [SilkPosterCandidateFrame] = []

        for seg in 0..<segCount {
            let segStart = minT + (span * Double(seg)) / Double(segCount)
            let segEnd = minT + (span * Double(seg + 1)) / Double(segCount)
            let inSeg = scored.filter { entry in
                guard !used.contains(entry.0) else { return false }
                if seg == segCount - 1 {
                    return entry.1.time >= segStart - 1e-6 && entry.1.time <= segEnd + 1e-6
                }
                return entry.1.time >= segStart - 1e-6 && entry.1.time < segEnd
            }
            let nonBlack = inSeg.filter { !$0.2.isBlackOrFlat }
            if let best = (nonBlack.isEmpty ? inSeg : nonBlack).max(by: { $0.2.qualityScore < $1.2.qualityScore }) {
                used.insert(best.0)
                chosen.append(best.1)
            }
        }
        if chosen.count < segCount {
            let remaining = scored.filter { !used.contains($0.0) }.sorted { $0.2.qualityScore > $1.2.qualityScore }
            for item in remaining where chosen.count < segCount {
                chosen.append(item.1)
            }
        }
        chosen.sort { $0.time < $1.time }
        return Array(chosen.prefix(segCount))
    }

    // MARK: - Transform Alignment

    public static func applyingTransform(
        to image: CGImage,
        rotationDegrees: Int,
        flipH: Bool,
        flipV: Bool
    ) -> CGImage {
        guard rotationDegrees != 0 || flipH || flipV else { return image }
        let ci = CIImage(cgImage: image)
        var xform = CGAffineTransform.identity
        if rotationDegrees != 0 {
            let rad = -CGFloat(rotationDegrees) * .pi / 180.0
            xform = xform.rotated(by: rad)
        }
        if flipH {
            xform = xform.scaledBy(x: -1, y: 1)
        }
        if flipV {
            xform = xform.scaledBy(x: 1, y: -1)
        }
        let transformed = ci.transformed(by: xform)
        let ctx = CIContext()
        return ctx.createCGImage(transformed, from: transformed.extent) ?? image
    }

    // MARK: - 4:3 Gallery Poster Compositor (v2)

    public static func renderGalleryPoster(
        hero: CGImage,
        triptych: [CGImage],
        metadata: SilkPosterMetadata,
        displayAspectRatio: Double? = nil
    ) -> CGImage? {
        guard hero.width > 0, hero.height > 0 else { return nil }

        // 1. Common Letterbox Auto-Crop across hero + triptych
        let allInputFrames = [hero] + triptych
        let (cropTop, cropBottom) = detectCommonLetterboxCrop(for: allInputFrames)
        let croppedHero = croppingLetterbox(hero, topRatio: cropTop, bottomRatio: cropBottom)
        let croppedTriptych = triptych.map { croppingLetterbox($0, topRatio: cropTop, bottomRatio: cropBottom) }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)

        guard let ctx = CGContext(
            data: nil,
            width: canvasWidth,
            height: canvasHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.setShouldAntialias(true)

        // 2. Resolve Mat Palette (Adaptive Mist 86%-89%, Gallery Ivory, or Obsidian)
        let palette = resolvePalette(style: metadata.matStyle, hero: croppedHero, colorSpace: colorSpace)
        drawMatBackground(in: ctx, width: canvasWidth, height: canvasHeight, palette: palette, colorSpace: colorSpace)

        // 3. Layout Constants
        let sideMargin: CGFloat = 168
        let topMargin: CGFloat = 104
        let bottomMargin: CGFloat = 88
        let contentWidth: CGFloat = CGFloat(canvasWidth) - sideMargin * 2.0 // 2064
        let footerHeight: CGFloat = 128
        let dividerY: CGFloat = bottomMargin + footerHeight + 24 // 240
        let galleryBottomY: CGFloat = dividerY + 32 // 272
        let galleryTopY: CGFloat = CGFloat(canvasHeight) - topMargin // 1696
        let galleryHeight: CGFloat = galleryTopY - galleryBottomY // 1424

        let rawCroppedRatio = Double(croppedHero.width) / Double(max(1, croppedHero.height))
        let baseAspect: Double
        if cropTop > 0.005 || cropBottom > 0.005 {
            // Adjust display aspect ratio by the exact fraction of height removed
            let baseDisplay = (displayAspectRatio ?? 0) > 0.1 ? displayAspectRatio! : (Double(hero.width) / Double(max(1, hero.height)))
            baseAspect = baseDisplay / max(0.4, 1.0 - Double(cropTop + cropBottom))
        } else {
            baseAspect = (displayAspectRatio ?? 0) > 0.1 ? displayAspectRatio! : rawCroppedRatio
        }
        let aspectRatio = max(0.35, min(3.2, baseAspect))
        let useModeA = (metadata.layoutMode == .storyboard) && (croppedTriptych.count == 3) && (aspectRatio >= 1.25)

        var activeGridX: CGFloat = sideMargin
        var activeGridW: CGFloat = contentWidth

        if useModeA {
            let stripGap: CGFloat = 32.0
            let tileGap: CGFloat = 28.0
            let maxW = ((galleryHeight - stripGap) * CGFloat(aspectRatio) + (2.0 * tileGap / 3.0)) * 0.75
            let targetW = min(contentWidth, max(600.0, maxW))
            let tileW = ((targetW - tileGap * 2.0) / 3.0).rounded(.down)
            let usedRowW = tileW * 3.0 + tileGap * 2.0
            let rowStartX = (CGFloat(canvasWidth) - usedRowW) * 0.5

            let heroW = usedRowW
            let heroX = rowStartX
            let heroH = (heroW / CGFloat(aspectRatio)).rounded()
            let tileH = (tileW / CGFloat(aspectRatio)).rounded()

            activeGridX = rowStartX
            activeGridW = usedRowW

            let totalBlockH = heroH + stripGap + tileH
            let blockBottomY = galleryBottomY + max(0.0, (galleryHeight - totalBlockH) * 0.5)
            let heroY = blockBottomY + tileH + stripGap
            let heroRect = CGRect(x: heroX, y: heroY, width: heroW, height: heroH)

            drawGalleryFrame(croppedHero, in: heroRect, ctx: ctx, aspectFillMode: false, borderColor: palette.frameBorder)
            if !metadata.subtitleLines.isEmpty {
                drawHeroSubtitles(metadata.subtitleLines, in: heroRect, ctx: ctx)
            }

            for idx in 0..<3 {
                let tileX = rowStartX + CGFloat(idx) * (tileW + tileGap)
                let tileRect = CGRect(x: tileX, y: blockBottomY, width: tileW, height: tileH)
                drawGalleryFrame(
                    croppedTriptych[idx],
                    in: tileRect,
                    ctx: ctx,
                    aspectFillMode: true,
                    borderColor: palette.frameBorder,
                    shadowBlur: 10,
                    shadowAlpha: 0.08,
                    shadowOffsetY: -4
                )
            }
        } else {
            let maxBoxW = contentWidth
            let maxBoxH: CGFloat = min(1320.0, galleryHeight)
            let fitScale = min(maxBoxW / CGFloat(aspectRatio), maxBoxH)
            let drawW = (fitScale * CGFloat(aspectRatio)).rounded()
            let drawH = fitScale.rounded()
            let drawX = sideMargin + (contentWidth - drawW) * 0.5
            let drawY = galleryBottomY + (galleryHeight - drawH) * 0.5
            let heroRect = CGRect(x: drawX, y: drawY, width: drawW, height: drawH)

            drawGalleryFrame(croppedHero, in: heroRect, ctx: ctx, aspectFillMode: false, borderColor: palette.frameBorder)
            if !metadata.subtitleLines.isEmpty {
                drawHeroSubtitles(metadata.subtitleLines, in: heroRect, ctx: ctx)
            }
        }

        // 4. Divider Above Footer
        ctx.setFillColor(palette.divider)
        ctx.fill(CGRect(x: activeGridX, y: dividerY, width: activeGridW, height: 1.0))

        // 5. Minimalist Leica Footer & Burgundy SilkPlayer Cinema Still Nameplate
        drawMinimalFooterBar(
            in: ctx,
            x: activeGridX,
            y: bottomMargin,
            width: activeGridW,
            height: footerHeight,
            metadata: metadata,
            palette: palette
        )

        return ctx.makeImage()
    }

    public static func renderPosterImage(
        frames: [CGImage],
        metadata: SilkPosterMetadata,
        displayAspectRatio: Double? = nil
    ) -> CGImage? {
        guard let hero = frames.first else { return nil }
        let triptych = frames.count >= 4 ? Array(frames[1...3]) : []
        return renderGalleryPoster(
            hero: hero,
            triptych: triptych,
            metadata: metadata,
            displayAspectRatio: displayAspectRatio
        )
    }

    // MARK: - Palette & Background

    private static func resolvePalette(
        style: SilkPosterMatStyle,
        hero: CGImage,
        colorSpace: CGColorSpace
    ) -> GalleryPalette {
        switch style {
        case .galleryIvory:
            return GalleryPalette(
                bgTop: CGColor(colorSpace: colorSpace, components: [0.910, 0.875, 0.815, 1.0])!,
                bgBottom: CGColor(colorSpace: colorSpace, components: [0.878, 0.839, 0.773, 1.0])!,
                inkPrimary: NSColor(red: 0.145, green: 0.125, blue: 0.106, alpha: 1.0),
                inkSecondary: NSColor(red: 0.435, green: 0.396, blue: 0.349, alpha: 1.0),
                divider: CGColor(colorSpace: colorSpace, components: [0.765, 0.718, 0.651, 1.0])!,
                frameBorder: CGColor(colorSpace: colorSpace, components: [0.22, 0.17, 0.12, 0.10])!
            )
        case .adaptiveMist:
            let hue = extractDominantHue(from: hero) ?? (40.0 / 360.0) // Warm neutral fallback
            let bgTopRGB = hslToRGB(h: hue, s: 0.10, l: 0.89)
            let bgBotRGB = hslToRGB(h: hue, s: 0.10, l: 0.86)
            let ink1RGB = hslToRGB(h: hue, s: 0.12, l: 0.12)
            let ink2RGB = hslToRGB(h: hue, s: 0.08, l: 0.42)
            let divRGB = hslToRGB(h: hue, s: 0.08, l: 0.77)

            return GalleryPalette(
                bgTop: CGColor(colorSpace: colorSpace, components: [bgTopRGB.r, bgTopRGB.g, bgTopRGB.b, 1.0])!,
                bgBottom: CGColor(colorSpace: colorSpace, components: [bgBotRGB.r, bgBotRGB.g, bgBotRGB.b, 1.0])!,
                inkPrimary: NSColor(red: ink1RGB.r, green: ink1RGB.g, blue: ink1RGB.b, alpha: 1.0),
                inkSecondary: NSColor(red: ink2RGB.r, green: ink2RGB.g, blue: ink2RGB.b, alpha: 1.0),
                divider: CGColor(colorSpace: colorSpace, components: [divRGB.r, divRGB.g, divRGB.b, 1.0])!,
                frameBorder: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.07])!
            )
        }
    }

    private static func extractDominantHue(from image: CGImage) -> CGFloat? {
        let w = 64
        let h = 36
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)

        let ok = rgba.withUnsafeMutableBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }

        var sumCos = 0.0
        var sumSin = 0.0
        var totalWeight = 0.0

        for i in 0..<(w * h) {
            let offset = i * 4
            let r = Double(rgba[offset]) / 255.0
            let g = Double(rgba[offset + 1]) / 255.0
            let b = Double(rgba[offset + 2]) / 255.0
            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let delta = maxC - minC
            let luma = 0.5 * (maxC + minC)
            guard delta > 0.04, luma > 0.06, luma < 0.94 else { continue }
            let sat = delta / (1.0 - abs(2.0 * luma - 1.0))
            guard sat > 0.08 else { continue }

            var hue: Double
            if maxC == r {
                hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxC == g {
                hue = ((b - r) / delta) + 2.0
            } else {
                hue = ((r - g) / delta) + 4.0
            }
            hue /= 6.0
            if hue < 0 { hue += 1.0 }

            let angle = hue * 2.0 * Double.pi
            sumCos += cos(angle) * sat
            sumSin += sin(angle) * sat
            totalWeight += sat
        }

        guard totalWeight > 0.5 else { return nil }
        var avgHue = atan2(sumSin, sumCos) / (2.0 * Double.pi)
        if avgHue < 0 { avgHue += 1.0 }
        return CGFloat(avgHue)
    }

    private static func hslToRGB(h: CGFloat, s: CGFloat, l: CGFloat) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let x = c * (1.0 - abs((h * 6.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = l - c * 0.5
        let sector = Int((h * 6.0).rounded(.down)) % 6
        let (r1, g1, b1): (CGFloat, CGFloat, CGFloat)
        switch sector {
        case 0: (r1, g1, b1) = (c, x, 0)
        case 1: (r1, g1, b1) = (x, c, 0)
        case 2: (r1, g1, b1) = (0, c, x)
        case 3: (r1, g1, b1) = (0, x, c)
        case 4: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }
        return (r1 + m, g1 + m, b1 + m)
    }

    private static func drawMatBackground(
        in ctx: CGContext,
        width: Int,
        height: Int,
        palette: GalleryPalette,
        colorSpace: CGColorSpace
    ) {
        if let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [palette.bgTop, palette.bgBottom] as CFArray,
            locations: [0.0, 1.0]
        ) {
            // CoreGraphics origin is bottom-left: top is height, bottom is 0
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: CGFloat(height)),
                end: CGPoint(x: 0, y: 0),
                options: []
            )
        } else {
            ctx.setFillColor(palette.bgTop)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        drawSubtlePaperGrain(in: ctx, width: width, height: height)
    }

    private static func drawSubtlePaperGrain(in ctx: CGContext, width: Int, height: Int) {
        let tileDim = 64
        var grainBytes = [UInt8](repeating: 0, count: tileDim * tileDim * 4)
        var seed: UInt32 = 0x517C_A109
        for i in 0..<(tileDim * tileDim) {
            seed = seed &* 1664525 &+ 1013904223
            let val = UInt8((seed >> 24) & 0xFF)
            let offset = i * 4
            grainBytes[offset] = val
            grainBytes[offset + 1] = val
            grainBytes[offset + 2] = val
            grainBytes[offset + 3] = 3 // ~1.2% opacity
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        let data = Data(grainBytes) as CFData
        guard let provider = CGDataProvider(data: data),
              let tileImg = CGImage(
                  width: tileDim,
                  height: tileDim,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: tileDim * 4,
                  space: space,
                  bitmapInfo: bitmapInfo,
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ) else {
            return
        }
        ctx.saveGState()
        for y in stride(from: 0, to: height, by: tileDim) {
            for x in stride(from: 0, to: width, by: tileDim) {
                ctx.draw(tileImg, in: CGRect(x: x, y: y, width: tileDim, height: tileDim))
            }
        }
        ctx.restoreGState()
    }

    // MARK: - Frame, Subtitles & Minimalist Footer

    private static func drawGalleryFrame(
        _ image: CGImage,
        in rect: CGRect,
        ctx: CGContext,
        aspectFillMode: Bool,
        borderColor: CGColor,
        shadowBlur: CGFloat = 24,
        shadowAlpha: CGFloat = 0.14,
        shadowOffsetY: CGFloat = -10
    ) {
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: shadowOffsetY),
            blur: shadowBlur,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: shadowAlpha)
        )
        ctx.setFillColor(CGColor(red: 0.965, green: 0.961, blue: 0.941, alpha: 1.0))
        ctx.fill(rect)
        ctx.restoreGState()

        if aspectFillMode {
            drawAspectFill(image, in: rect, ctx: ctx)
        } else {
            ctx.saveGState()
            ctx.clip(to: rect)
            ctx.draw(image, in: rect)
            ctx.restoreGState()
        }

        ctx.setStrokeColor(borderColor)
        ctx.setLineWidth(1.0)
        ctx.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
    }

    private static func drawAspectFill(_ image: CGImage, in targetRect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.clip(to: targetRect)

        let imgW = CGFloat(image.width)
        let imgH = CGFloat(image.height)
        guard imgW > 0, imgH > 0 else {
            ctx.restoreGState()
            return
        }
        let scale = max(targetRect.width / imgW, targetRect.height / imgH)
        let drawW = imgW * scale
        let drawH = imgH * scale
        let drawRect = CGRect(
            x: targetRect.midX - drawW * 0.5,
            y: targetRect.midY - drawH * 0.5,
            width: drawW,
            height: drawH
        )
        ctx.draw(image, in: drawRect)
        ctx.restoreGState()
    }

    private static func drawHeroSubtitles(_ lines: [String], in heroRect: CGRect, ctx: CGContext) {
        let trimmed = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !trimmed.isEmpty else { return }

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        let prevCtx = NSGraphicsContext.current
        NSGraphicsContext.current = nsCtx
        defer { NSGraphicsContext.current = prevCtx }

        ctx.saveGState()
        ctx.clip(to: heroRect)

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.82)
        shadow.shadowBlurRadius = 6.0
        shadow.shadowOffset = NSSize(width: 0, height: -1.5)

        let centerAlign = NSMutableParagraphStyle()
        centerAlign.alignment = .center
        centerAlign.lineBreakMode = .byWordWrapping

        let primarySize: CGFloat = max(24, min(38, heroRect.height * 0.042))
        let secondarySize: CGFloat = (primarySize * 0.78).rounded()
        let bottomSafe = heroRect.minY + max(24, heroRect.height * 0.05)
        let maxTextWidth = heroRect.width * 0.86
        let textX = heroRect.midX - maxTextWidth * 0.5

        if trimmed.count >= 2 {
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: secondarySize, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(0.92),
                .shadow: shadow,
                .paragraphStyle: centerAlign
            ]
            let subStr = trimmed[1] as NSString
            let subBox = subStr.boundingRect(
                with: NSSize(width: maxTextWidth, height: 120),
                options: [.usesLineFragmentOrigin],
                attributes: subAttrs
            )
            subStr.draw(
                in: CGRect(x: textX, y: bottomSafe, width: maxTextWidth, height: ceil(subBox.height) + 4),
                withAttributes: subAttrs
            )

            let mainAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: primarySize, weight: .semibold),
                .foregroundColor: NSColor.white,
                .shadow: shadow,
                .paragraphStyle: centerAlign
            ]
            let mainStr = trimmed[0] as NSString
            let mainBox = mainStr.boundingRect(
                with: NSSize(width: maxTextWidth, height: 140),
                options: [.usesLineFragmentOrigin],
                attributes: mainAttrs
            )
            mainStr.draw(
                in: CGRect(x: textX, y: bottomSafe + ceil(subBox.height) + 8, width: maxTextWidth, height: ceil(mainBox.height) + 4),
                withAttributes: mainAttrs
            )
        } else {
            let mainAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: primarySize, weight: .semibold),
                .foregroundColor: NSColor.white,
                .shadow: shadow,
                .paragraphStyle: centerAlign
            ]
            let mainStr = trimmed[0] as NSString
            let mainBox = mainStr.boundingRect(
                with: NSSize(width: maxTextWidth, height: 140),
                options: [.usesLineFragmentOrigin],
                attributes: mainAttrs
            )
            mainStr.draw(
                in: CGRect(x: textX, y: bottomSafe, width: maxTextWidth, height: ceil(mainBox.height) + 4),
                withAttributes: mainAttrs
            )
        }

        ctx.restoreGState()
    }

    private static func makeSharpenedIcon(from src: CGImage, targetSize: CGFloat) -> CGImage {
        let ciContext = CIContext(options: [.useSoftwareRenderer: false])
        let ciImage = CIImage(cgImage: src)
        let scale = targetSize / CGFloat(max(1, src.width))

        let lanczos = CIFilter(name: "CILanczosScaleTransform")!
        lanczos.setValue(ciImage, forKey: kCIInputImageKey)
        lanczos.setValue(scale, forKey: kCIInputScaleKey)
        lanczos.setValue(1.0, forKey: kCIInputAspectRatioKey)

        var output = lanczos.outputImage ?? ciImage
        if let sharpen = CIFilter(name: "CISharpenLuminance") {
            sharpen.setValue(output, forKey: kCIInputImageKey)
            sharpen.setValue(0.55, forKey: kCIInputSharpnessKey)
            if let sOut = sharpen.outputImage { output = sOut }
        }
        if let unsharp = CIFilter(name: "CIUnsharpMask") {
            unsharp.setValue(output, forKey: kCIInputImageKey)
            unsharp.setValue(0.8, forKey: kCIInputRadiusKey)
            unsharp.setValue(0.35, forKey: kCIInputIntensityKey)
            if let uOut = unsharp.outputImage { output = uOut }
        }

        let rect = CGRect(x: 0, y: 0, width: targetSize, height: targetSize)
        return ciContext.createCGImage(output, from: rect) ?? src
    }

    private static func drawMinimalFooterBar(
        in ctx: CGContext,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        height: CGFloat,
        metadata: SilkPosterMetadata,
        palette: GalleryPalette
    ) {
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        let prevCtx = NSGraphicsContext.current
        NSGraphicsContext.current = nsCtx
        defer { NSGraphicsContext.current = prevCtx }

        // Spec line Y (bottom baseline anchor for left spec text)
        let specBaselineY = y + height * 0.5 - 32

        // Right side: Burgundy SilkPlayer Cinema Still Nameplate with sharpened Pro Logo
        let badgeHeight: CGFloat = 114
        let iconPadding: CGFloat = max(3.0, badgeHeight * 0.045)
        let iconBoxSize = badgeHeight - iconPadding * 2
        let hasLogo = metadata.logoImage?.cgImage(forProposedRect: nil, context: nil, hints: nil) != nil
        let textPadLeft = badgeHeight * 0.24
        let textPadRight = badgeHeight * 0.28
        let cornerRadius = badgeHeight * 0.14

        let wineRed = NSColor(red: 0.54, green: 0.11, blue: 0.15, alpha: 0.96)
        let inkSub = NSColor(red: 0.36, green: 0.32, blue: 0.28, alpha: 0.88)

        let brandStr = "SilkPlayer" as NSString
        let brandAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: badgeHeight * 0.34, weight: .semibold),
            .foregroundColor: wineRed,
            .kern: -0.2
        ]
        let brandSize = brandStr.size(withAttributes: brandAttrs)

        let subStr = "CINEMA STILL" as NSString
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: badgeHeight * 0.165, weight: .medium),
            .foregroundColor: inkSub,
            .kern: badgeHeight * 0.042
        ]
        let subSize = subStr.size(withAttributes: subAttrs)

        let textBlockW = max(brandSize.width, subSize.width)
        let leftBlockW = hasLogo ? (iconPadding + iconBoxSize + iconPadding) : 0
        let badgeW = leftBlockW + textPadLeft + textBlockW + textPadRight
        let badgeRect = CGRect(
            x: x + width - badgeW,
            y: y + (height - badgeHeight) * 0.5,
            width: badgeW,
            height: badgeHeight
        )

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -badgeHeight * 0.02),
            blur: badgeHeight * 0.08,
            color: CGColor(gray: 0.1, alpha: 0.10)
        )
        let outerPath = CGPath(roundedRect: badgeRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
        ctx.addPath(outerPath)
        ctx.setFillColor(CGColor(red: 0.985, green: 0.975, blue: 0.955, alpha: 0.72))
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)

        ctx.addPath(outerPath)
        ctx.setStrokeColor(CGColor(red: 0.145, green: 0.125, blue: 0.106, alpha: 0.26))
        ctx.setLineWidth(max(1.0, badgeHeight * 0.018))
        ctx.strokePath()

        var textStartX = badgeRect.minX + textPadLeft
        if let logoCG = metadata.logoImage?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let sharpenedIcon = makeSharpenedIcon(from: logoCG, targetSize: iconBoxSize * 2.0)
            let iconRect = CGRect(
                x: badgeRect.minX + iconPadding,
                y: badgeRect.minY + iconPadding,
                width: iconBoxSize,
                height: iconBoxSize
            )
            let iconRadius = max(4.0, cornerRadius - iconPadding * 0.6)
            let iconPath = CGPath(roundedRect: iconRect, cornerWidth: iconRadius, cornerHeight: iconRadius, transform: nil)

            ctx.saveGState()
            ctx.addPath(iconPath)
            ctx.clip()
            ctx.interpolationQuality = .high
            ctx.draw(sharpenedIcon, in: iconRect)

            let rimRect = iconRect.insetBy(dx: 0.75, dy: 0.75)
            let rimPath = CGPath(roundedRect: rimRect, cornerWidth: max(2.0, iconRadius - 0.75), cornerHeight: max(2.0, iconRadius - 0.75), transform: nil)
            ctx.addPath(rimPath)
            ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.14))
            ctx.setLineWidth(max(0.8, badgeHeight * 0.012))
            ctx.strokePath()
            ctx.restoreGState()

            let sepX = iconRect.maxX + iconPadding
            ctx.setStrokeColor(CGColor(red: 0.145, green: 0.125, blue: 0.106, alpha: 0.14))
            ctx.setLineWidth(max(0.8, badgeHeight * 0.014))
            ctx.move(to: CGPoint(x: sepX, y: badgeRect.minY + badgeHeight * 0.14))
            ctx.addLine(to: CGPoint(x: sepX, y: badgeRect.maxY - badgeHeight * 0.14))
            ctx.strokePath()

            textStartX = sepX + textPadLeft
        }

        let dividerRuleY = badgeRect.minY + badgeHeight * 0.42
        brandStr.draw(
            at: NSPoint(x: textStartX, y: dividerRuleY + badgeHeight * 0.06),
            withAttributes: brandAttrs
        )

        ctx.setStrokeColor(CGColor(red: 0.145, green: 0.125, blue: 0.106, alpha: 0.18))
        ctx.setLineWidth(max(0.8, badgeHeight * 0.014))
        ctx.move(to: CGPoint(x: textStartX, y: dividerRuleY))
        ctx.addLine(to: CGPoint(x: textStartX + textBlockW, y: dividerRuleY))
        ctx.strokePath()

        ctx.setStrokeColor(wineRed.cgColor)
        ctx.setLineWidth(max(1.2, badgeHeight * 0.022))
        ctx.move(to: CGPoint(x: textStartX, y: dividerRuleY))
        ctx.addLine(to: CGPoint(x: textStartX + badgeHeight * 0.34, y: dividerRuleY))
        ctx.strokePath()

        subStr.draw(
            at: NSPoint(x: textStartX, y: badgeRect.minY + badgeHeight * 0.16),
            withAttributes: subAttrs
        )
        ctx.restoreGState()

        // Left side: Cleaned Title & 4-Segment Spec Line
        let leftWidth = max(480, (badgeRect.minX - x) - 40)
        let leftAlign = NSMutableParagraphStyle()
        leftAlign.alignment = .left
        leftAlign.lineBreakMode = .byTruncatingTail

        let displayTitle = (metadata.title.isEmpty ? "SilkPlayer" : metadata.title) as NSString
        let hasCJK = (displayTitle as String).unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
        }
        let titleFont: NSFont = hasCJK
            ? NSFont.systemFont(ofSize: 42, weight: .semibold)
            : (NSFont(name: "Georgia-Bold", size: 42) ?? NSFont.systemFont(ofSize: 42, weight: .semibold))
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: palette.inkPrimary,
            .kern: 0.4,
            .paragraphStyle: leftAlign
        ]
        displayTitle.draw(
            in: CGRect(x: x, y: y + height * 0.5 + 4, width: leftWidth, height: 52),
            withAttributes: titleAttrs
        )

        var specComponents = [metadata.resolutionText, metadata.formatSummary]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let ts = metadata.captureTimestampText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ts.isEmpty {
            specComponents.append(ts)
        }
        let specText = specComponents.joined(separator: " · ") as NSString
        let specAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 20, weight: .medium),
            .foregroundColor: palette.inkSecondary,
            .kern: 0.6,
            .paragraphStyle: leftAlign
        ]
        specText.draw(
            in: CGRect(x: x, y: specBaselineY, width: leftWidth, height: 28),
            withAttributes: specAttrs
        )
    }
}
