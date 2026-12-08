import XCTest
import AppKit
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class LibassSubtitleTests: XCTestCase {

    private static let sampleASS = """
    [Script Info]
    ScriptType: v4.00+
    PlayResX: 1920
    PlayResY: 1080
    ScaledBorderAndShadow: yes

    [V4+ Styles]
    Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
    Style: Default,PingFang SC,64,&H00FFFFFF,&H000000FF,&H00000000,&H80000000,0,0,0,0,100,100,0,0,1,2,1,2,20,20,40,1

    [Events]
    Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
    Dialogue: 0,0:00:01.00,0:00:04.00,Default,,0,0,0,,{\\pos(320,180)}TopLeft Sign
    Dialogue: 0,0:00:05.00,0:00:08.00,Default,,0,0,0,,Bottom Dialogue Line
    """

    func testExternalASSFileRenderingAndCachingWhenLibassAvailable() throws {
        // Skip libass bitmap assertions under GITHUB_ACTIONS mock target where SilkLibassSession is a stub.
        guard let probe = SilkLibassSession(fontAttachments: []) else {
            return
        }
        _ = probe

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("silk_libass_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let assURL = tmpDir.appendingPathComponent("test.ass")
        try Self.sampleASS.write(to: assURL, atomically: true, encoding: .utf8)

        let model = SilkSubtitleModel()
        model.videoRenderSize = CGSize(width: 1920, height: 1080)
        let info = URLSubtitleInfo(url: assURL)
        model.addSubtitle(info: info)
        model.selectedSubtitleInfo = info

        XCTAssertNotNil(info.assSession, "External .ass file should initialize a live SilkLibassSession")

        // Before start time: empty
        XCTAssertTrue(model.subtitle(currentTime: 0.2).isEmpty)

        // Active positioned sign at 1.5s
        let signParts = model.subtitle(currentTime: 1.5)
        XCTAssertEqual(signParts.count, 1)
        let signPart = try XCTUnwrap(signParts.first)
        XCTAssertNotNil(signPart.image)
        XCTAssertEqual(signPart.canvasSize, CGSize(width: 1920, height: 1080))
        // Sign is near top-left (\pos(320,180)) rather than bottom half
        XCTAssertLessThan(signPart.origin.y, 400.0)

        // Identical timestamp / state reuses cached NSImage instance via detect_change == 0
        let cachedParts = model.subtitle(currentTime: 1.5)
        XCTAssertEqual(cachedParts.count, 1)
        XCTAssertTrue(cachedParts.first?.image === signPart.image)

        // Delay shifts timeline cleanly
        model.subtitleDelay = 1.0
        XCTAssertTrue(model.subtitle(currentTime: 3.5).isEmpty, "At 3.5 + 1.0 = 4.5s, 1s-4s cue should disappear")
        let delayedParts = model.subtitle(currentTime: 4.5)
        XCTAssertEqual(delayedParts.count, 1, "At 4.5 + 1.0 = 5.5s, second cue should appear")
        let delayedPart = try XCTUnwrap(delayedParts.first)
        XCTAssertGreaterThan(delayedPart.origin.y, 700.0, "Default alignment=2 should anchor near bottom")

        // Font scale adjustment updates rendered bounds
        model.subtitleDelay = 0.0
        model.subtitleScale = 1.8
        let scaledParts = model.subtitle(currentTime: 5.5)
        let scaledImage = try XCTUnwrap(scaledParts.first?.image)
        let baseImage = try XCTUnwrap(delayedPart.image)
        XCTAssertGreaterThan(scaledImage.size.height, baseImage.size.height)
    }

    func testEmbeddedASSChunkRenderingWhenLibassAvailable() throws {
        guard let session = SilkLibassSession(fontAttachments: []) else {
            return
        }
        let codecPrivate = """
        [Script Info]
        ScriptType: v4.00+
        PlayResX: 1280
        PlayResY: 720

        [V4+ Styles]
        Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
        Style: Default,PingFang SC,48,&H00FFFFFF,&H000000FF,&H00000000,&H80000000,0,0,0,0,100,100,0,0,1,2,1,2,20,20,30,1

        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        """.data(using: .utf8)

        let chunk = "1,0,Default,,0,0,0,,{\\an8}Embedded Top Chunk".data(using: .utf8)!
        let packet = SilkASSPacket(startMs: 2000, durationMs: 2500, data: chunk)

        XCTAssertTrue(session.configureEmbeddedTrack(codecPrivate: codecPrivate, packets: [packet]))

        let before = session.renderFrame(at: 1.0, fontScale: 1.0, canvasSize: CGSize(width: 1280, height: 720), storageSize: CGSize(width: 1280, height: 720))
        XCTAssertNil(before.part)

        let during = session.renderFrame(at: 2.5, fontScale: 1.0, canvasSize: CGSize(width: 1280, height: 720), storageSize: CGSize(width: 1280, height: 720))
        let part = try XCTUnwrap(during.part)
        XCTAssertNotNil(part.image)
        XCTAssertEqual(part.canvasSize, CGSize(width: 1280, height: 720))
        XCTAssertLessThan(part.origin.y, 200.0, "\\an8 top alignment should render near top edge")
    }

    func testCanvasSubtitlePartDoesNotTriggerBitmapOnlyScaleLock() {
        let core = PlayerCore()
        let dummyImg = NSImage(size: NSSize(width: 200, height: 60))
        let track = SubtitleInfo(subtitleID: "ass-1", name: "ASS", isEnabled: true)
        core.subtitleTracks = [TrackItem(id: 1, type: "subtitle", title: "ASS", lang: "und", codec: "ASS", isExternal: false, isSelected: true)]
        core.selectedSubtitleTrackId = 1
        core.subtitleModel.selectedSubtitleInfo = track

        // libass canvas-aligned part keeps font scale adjustable
        core.subtitleModel.parts = [
            SubtitlePart(image: dummyImg, origin: CGPoint(x: 100, y: 800), canvasSize: CGSize(width: 1920, height: 1080))
        ]
        XCTAssertFalse(core.isActiveSubtitleBitmapBased)

        // Traditional PGS/bitmap part (canvasSize == nil) locks font scale as Bitmap
        core.subtitleModel.parts = [
            SubtitlePart(image: dummyImg, origin: CGPoint(x: 100, y: 800), canvasSize: nil)
        ]
        XCTAssertTrue(core.isActiveSubtitleBitmapBased)

        // Subtitle scale propagates directly to subtitleModel
        core.setSubtitleScale(1.4)
        XCTAssertEqual(core.subtitleModel.subtitleScale, 1.4, accuracy: 0.001)
    }
}
