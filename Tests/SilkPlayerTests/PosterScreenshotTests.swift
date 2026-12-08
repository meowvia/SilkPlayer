import XCTest
import AppKit
import CoreGraphics
@testable import SilkPlayer
import SilkCoreKit

final class PosterScreenshotTests: XCTestCase {

    private func makeSolidImage(width: Int, height: Int, gray: UInt8) -> CGImage {
        let pixels = [UInt8](repeating: gray, count: width * height)
        let space = CGColorSpaceCreateDeviceGray()
        let data = Data(pixels) as CFData
        let provider = CGDataProvider(data: data)!
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }

    private func makeSharpPatternImage(width: Int, height: Int, blockSize: Int = 8, tintOffset: UInt8 = 0) -> CGImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let isLight = ((x / blockSize) + (y / blockSize)) % 2 == 0
                let base: UInt8 = isLight ? 225 : 35
                let idx = (y * width + x) * 4
                pixels[idx] = min(255, base &+ tintOffset)
                pixels[idx + 1] = base
                pixels[idx + 2] = isLight ? 190 : 50
                pixels[idx + 3] = 255
            }
        }
        let space = CGColorSpaceCreateDeviceRGB()
        let data = Data(pixels) as CFData
        let provider = CGDataProvider(data: data)!
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }

    private func makeDistinctSceneImage(
        width: Int,
        height: Int,
        variant: Int,
        letterboxRatio: Double = 0.0
    ) -> CGImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let barRows = Int((Double(height) * letterboxRatio).rounded())
        for y in 0..<height {
            let inBar = (y < barRows) || (y >= height - barRows)
            for x in 0..<width {
                let idx = (y * width + x) * 4
                if inBar {
                    pixels[idx] = 2
                    pixels[idx + 1] = 2
                    pixels[idx + 2] = 2
                    pixels[idx + 3] = 255
                    continue
                }
                let nx = Double(x) / Double(max(1, width))
                let ny = Double(y) / Double(max(1, height))
                let r: UInt8
                let g: UInt8
                let b: UInt8
                switch variant % 4 {
                case 0:
                    let v = nx < 0.45 ? 230 : 30
                    let checker = ((x / 6 + y / 6) % 2 == 0) ? 20 : 0
                    r = UInt8(min(255, v + checker))
                    g = UInt8(min(255, max(0, v - 35)))
                    b = UInt8(min(255, max(0, v - 70)))
                case 1:
                    let v = ny > 0.5 ? 220 : 25
                    let stripe = (x / 8) % 2 == 0 ? 18 : 0
                    r = UInt8(max(0, v - 80))
                    g = UInt8(min(255, v + stripe))
                    b = UInt8(min(255, v + 30))
                case 2:
                    let dx = nx - 0.5
                    let dy = ny - 0.5
                    let inside = (dx * dx + dy * dy) < 0.09
                    let v = inside ? 235 : 20
                    let tex = ((x / 5) % 2 == 0 && (y / 5) % 2 == 0) ? 15 : 0
                    r = UInt8(min(255, v + tex))
                    g = UInt8(min(255, v))
                    b = UInt8(min(255, max(0, v - 40)))
                default:
                    let v = (nx + ny) > 1.0 ? 225 : 35
                    let tex = ((x + y) / 7) % 2 == 0 ? 20 : 0
                    r = UInt8(min(255, v + tex))
                    g = UInt8(max(0, v - 90))
                    b = UInt8(min(255, v + 25))
                }
                pixels[idx] = r
                pixels[idx + 1] = g
                pixels[idx + 2] = b
                pixels[idx + 3] = 255
            }
        }
        let space = CGColorSpaceCreateDeviceRGB()
        let data = Data(pixels) as CFData
        let provider = CGDataProvider(data: data)!
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }

    private func makeSoftGradientImage(width: Int, height: Int) -> CGImage {
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                pixels[y * width + x] = UInt8(80 + (x * 80) / max(1, width))
            }
        }
        let space = CGColorSpaceCreateDeviceGray()
        let data = Data(pixels) as CFData
        let provider = CGDataProvider(data: data)!
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )!
    }

    func testSharpnessAndBlackFrameEvaluation() {
        let black = makeSolidImage(width: 160, height: 90, gray: 0)
        let flatWhite = makeSolidImage(width: 160, height: 90, gray: 252)
        let soft = makeSoftGradientImage(width: 160, height: 90)
        let sharp = makeSharpPatternImage(width: 160, height: 90)

        let blackMetrics = SilkPosterScreenshotBuilder.evaluateFrameMetrics(black)
        let whiteMetrics = SilkPosterScreenshotBuilder.evaluateFrameMetrics(flatWhite)
        let softMetrics = SilkPosterScreenshotBuilder.evaluateFrameMetrics(soft)
        let sharpMetrics = SilkPosterScreenshotBuilder.evaluateFrameMetrics(sharp)

        XCTAssertTrue(blackMetrics.isBlackOrFlat)
        XCTAssertTrue(whiteMetrics.isBlackOrFlat)
        XCTAssertFalse(sharpMetrics.isBlackOrFlat)
        XCTAssertEqual(sharpMetrics.structureFingerprint.count, 144)
        XCTAssertEqual(sharpMetrics.colorFingerprint.count, 3)
        XCTAssertGreaterThan(sharpMetrics.laplacianVariance, softMetrics.laplacianVariance * 5.0)
        XCTAssertGreaterThan(sharpMetrics.qualityScore, softMetrics.qualityScore)
        XCTAssertGreaterThan(softMetrics.qualityScore, blackMetrics.qualityScore)
    }

    func testCommonLetterboxDetectionCropsSafeIntersection() {
        let frameWithBars = makeDistinctSceneImage(width: 320, height: 180, variant: 0, letterboxRatio: 0.12)
        let frameWithLargerTop = makeDistinctSceneImage(width: 320, height: 180, variant: 1, letterboxRatio: 0.14)
        let (top, bottom) = SilkPosterScreenshotBuilder.detectCommonLetterboxCrop(for: [frameWithBars, frameWithLargerTop])
        XCTAssertGreaterThan(top, 0.09)
        XCTAssertGreaterThan(bottom, 0.09)
        XCTAssertLessThanOrEqual(top, 0.15)
    }

    func testSparseSampleTimestampsStayWithinBounds() {
        let movieSamples = SilkPosterScreenshotBuilder.sparseSampleTimestamps(centerTime: 1200, duration: 5400)
        XCTAssertEqual(movieSamples.count, 10)
        XCTAssertTrue(movieSamples.allSatisfy { $0 >= 0.5 && $0 <= 5399.5 })

        let headSamples = SilkPosterScreenshotBuilder.sparseSampleTimestamps(centerTime: 2.0, duration: 5400)
        XCTAssertEqual(headSamples.count, 10)
        XCTAssertTrue(headSamples.allSatisfy { $0 >= 0.5 && $0 <= 5399.5 })

        let shortSamples = SilkPosterScreenshotBuilder.sparseSampleTimestamps(centerTime: 15.0, duration: 30.0)
        XCTAssertEqual(shortSamples.count, 10)
        XCTAssertTrue(shortSamples.allSatisfy { $0 >= 0.5 && $0 <= 29.5 })
    }

    func testSelectStoryFramesDeduplicatesIdenticalShotsAndFallsBackToModeB() {
        let heroImg = makeDistinctSceneImage(width: 160, height: 90, variant: 0)
        let hero = SilkPosterCandidateFrame(time: 100.0, image: heroImg)
        let identicalCandidates = (0..<8).map { idx in
            SilkPosterCandidateFrame(time: 70.0 + Double(idx) * 8.0, image: heroImg)
        }

        let selection = SilkPosterScreenshotBuilder.selectStoryFrames(hero: hero, candidates: identicalCandidates)
        XCTAssertFalse(selection.isGalleryGrid)
        XCTAssertTrue(selection.triptych.isEmpty)
    }

    func testSelectStoryFramesPicksThreeDistinctFramesInChronologicalOrder() {
        let hero = SilkPosterCandidateFrame(time: 100.0, image: makeDistinctSceneImage(width: 160, height: 90, variant: 0))
        let black = SilkPosterCandidateFrame(time: 85.0, image: makeSolidImage(width: 160, height: 90, gray: 0))
        let cand3 = SilkPosterCandidateFrame(time: 132.0, image: makeDistinctSceneImage(width: 160, height: 90, variant: 3))
        let cand1 = SilkPosterCandidateFrame(time: 68.0, image: makeDistinctSceneImage(width: 160, height: 90, variant: 1))
        let cand2 = SilkPosterCandidateFrame(time: 112.0, image: makeDistinctSceneImage(width: 160, height: 90, variant: 2))

        let selection = SilkPosterScreenshotBuilder.selectStoryFrames(
            hero: hero,
            candidates: [black, cand3, cand1, cand2]
        )

        XCTAssertTrue(selection.isGalleryGrid)
        XCTAssertEqual(selection.triptych.count, 3)
        XCTAssertLessThan(selection.triptych[0].time, selection.triptych[1].time)
        XCTAssertLessThan(selection.triptych[1].time, selection.triptych[2].time)
    }

    func testRenderGalleryPosterAllStylesLayoutsAndSubtitles() {
        for style in SilkPosterMatStyle.allCases {
            for layout in SilkPosterLayoutMode.allCases {
                let metadata = SilkPosterMetadata(
                    title: "Blade Runner 2049",
                    resolutionText: "4K UHD",
                    formatSummary: "HEVC · DOLBY VISION",
                    captureTimestampText: "01:14:28",
                    isProActive: true,
                    subtitleLines: ["All those moments will be lost in time.", "所有的过往都将消逝在时间里。"],
                    matStyle: style,
                    layoutMode: layout
                )

                let hero = makeDistinctSceneImage(width: 320, height: 180, variant: 0, letterboxRatio: 0.12)
                let triptych = (1...3).map {
                    makeDistinctSceneImage(width: 320, height: 180, variant: $0, letterboxRatio: 0.12)
                }
                guard let poster = SilkPosterScreenshotBuilder.renderGalleryPoster(
                    hero: hero,
                    triptych: triptych,
                    metadata: metadata,
                    displayAspectRatio: 16.0 / 9.0
                ) else {
                    XCTFail("renderGalleryPoster failed for style=\(style) layout=\(layout)")
                    return
                }

                XCTAssertEqual(poster.width, 2400)
                XCTAssertEqual(poster.height, 1800)

                let rep = NSBitmapImageRep(cgImage: poster)
                let pngData = rep.representation(using: .png, properties: [:])
                XCTAssertNotNil(pngData)
                XCTAssertGreaterThan(pngData?.count ?? 0, 10_000)
            }
        }
    }

    @MainActor
    func testPosterFreeTrialQuotaLocksAfterThreeUses() {
        let settings = AppSettings.shared
        let original = settings.posterFreeTrialUsedCount
        defer { settings.posterFreeTrialUsedCount = original }

        settings.posterFreeTrialUsedCount = 0
        XCTAssertTrue(settings.hasPosterAccess(isProActive: false))
        XCTAssertEqual(settings.posterFreeTrialRemaining, 3)

        settings.posterFreeTrialUsedCount = 3
        XCTAssertFalse(settings.hasPosterAccess(isProActive: false))
        XCTAssertEqual(settings.posterFreeTrialRemaining, 0)
        XCTAssertTrue(settings.hasPosterAccess(isProActive: true))
    }

    func testBurstFrameModelPublicAPI() {
        let img = makeSharpPatternImage(width: 64, height: 36)
        let frame = SilkBurstFrame(time: 12.5, image: img)
        XCTAssertEqual(frame.time, 12.5, accuracy: 0.0001)
        XCTAssertEqual(frame.image.width, 64)
    }
}
