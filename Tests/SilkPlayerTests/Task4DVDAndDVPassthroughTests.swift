import XCTest
import AppKit
import Foundation
@testable import SilkPlayer
import SilkCoreKit

final class Task4DVDAndDVPassthroughTests: XCTestCase {

    // MARK: - 4.1 DVD Empty / Navigation VOB Filtering

    func testEmptyOrNavigationDVDVOBFilteringRules() {
        // Empty or navigation-menu VOB (< 512 KB) must be filtered
        XCTAssertTrue(SilkMediaLibraryEngine.isEmptyOrNavigationDVDVOB(
            fileName: "VIDEO_TS.VOB",
            fileSizeBytes: 128 * 1024,
            isKnownFileSize: true
        ))
        XCTAssertTrue(SilkMediaLibraryEngine.isEmptyOrNavigationDVDVOB(
            fileName: "vts_01_0.vob",
            fileSizeBytes: 512 * 1024 - 1,
            isKnownFileSize: true
        ))

        // Large VOB with ultra-short (< 0.5s) menu duration must be filtered
        XCTAssertTrue(SilkMediaLibraryEngine.isEmptyOrNavigationDVDVOB(
            fileName: "VTS_02_0.VOB",
            fileSizeBytes: 2 * 1024 * 1024,
            durationSeconds: 0.35,
            isKnownFileSize: true
        ))

        // Main-feature VOB (>= 512 KB, normal or unknown duration) must be preserved
        XCTAssertFalse(SilkMediaLibraryEngine.isEmptyOrNavigationDVDVOB(
            fileName: "VTS_01_1.VOB",
            fileSizeBytes: 512 * 1024,
            durationSeconds: 120.0,
            isKnownFileSize: true
        ))
        XCTAssertFalse(SilkMediaLibraryEngine.isEmptyOrNavigationDVDVOB(
            fileName: "VTS_01_1.VOB",
            fileSizeBytes: 0,
            durationSeconds: nil,
            isKnownFileSize: false
        ))

        // Non-VOB video files must never be filtered by VOB rule
        XCTAssertFalse(SilkMediaLibraryEngine.isEmptyOrNavigationDVDVOB(
            fileName: "clip.mkv",
            fileSizeBytes: 64 * 1024,
            durationSeconds: 0.2,
            isKnownFileSize: true
        ))
    }

    func testMediaFileClassifierSkipsEmptyNavigationVOBs() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkPlayer_VOBFilter_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let navVOB = tempDir.appendingPathComponent("VIDEO_TS.VOB")
        let menuVOB = tempDir.appendingPathComponent("VTS_01_0.VOB")
        let featureVOB = tempDir.appendingPathComponent("VTS_01_1.VOB")
        let mkvClip = tempDir.appendingPathComponent("bonus.mkv")

        try Data(repeating: 0x00, count: 64 * 1024).write(to: navVOB)
        try Data(repeating: 0x00, count: 256 * 1024).write(to: menuVOB)
        try Data(repeating: 0x00, count: 600 * 1024).write(to: featureVOB)
        try Data(repeating: 0x00, count: 32 * 1024).write(to: mkvClip)

        let found = MediaFileClassifier.findVideos(in: tempDir)
        let names = Set(found.map(\.lastPathComponent))
        XCTAssertEqual(names, ["VTS_01_1.VOB", "bonus.mkv"])
    }

    // MARK: - 4.2 Bitmap Subtitle Signature & Deduplication

    private func makeSolidTestImage(width: Int = 32, height: Int = 16, color: NSColor) -> NSImage {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: width * 4,
            bitsPerPixel: 32
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: NSSize(width: width, height: height))
        img.addRepresentation(rep)
        return img
    }

    func testBitmapSubtitleSignatureAndMergeDeduplication() {
        let imgA1 = makeSolidTestImage(color: .white)
        let imgA2 = makeSolidTestImage(color: .white)
        let imgB = makeSolidTestImage(color: .yellow)

        let cue1 = SubtitleCue(
            startTime: 10.0,
            endTime: 12.0,
            text: "",
            image: imgA1,
            origin: CGPoint(x: 120, y: 60)
        )
        let cue1Repeat = SubtitleCue(
            startTime: 10.15,
            endTime: 12.8,
            text: "",
            image: imgA2,
            origin: CGPoint(x: 120, y: 60)
        )
        let cue2 = SubtitleCue(
            startTime: 12.3,
            endTime: 15.0,
            text: "",
            image: imgB,
            origin: CGPoint(x: 120, y: 60)
        )

        XCTAssertNotNil(cue1.bitmapSignature)
        XCTAssertEqual(cue1.bitmapSignature, cue1Repeat.bitmapSignature)
        XCTAssertNotEqual(cue1.bitmapSignature, cue2.bitmapSignature)

        let resizedRange = cue1.withTimeRange(endTime: 13.0)
        XCTAssertEqual(resizedRange.bitmapSignature, cue1.bitmapSignature)
        XCTAssertEqual(resizedRange.endTime, 13.0, accuracy: 0.0001)

        var cues: [SubtitleCue] = []
        XCTAssertTrue(SilkSubtitleModel.mergeIncomingCue(cue1, into: &cues))
        // Repeated SPU frame with identical bitmap signature merges into existing cue instead of duplicating
        XCTAssertTrue(SilkSubtitleModel.mergeIncomingCue(cue1Repeat, into: &cues))
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues[0].startTime, 10.0, accuracy: 0.0001)
        XCTAssertEqual(cues[0].endTime, 12.8, accuracy: 0.0001)

        // Exact duplicate returns false (no change)
        XCTAssertFalse(SilkSubtitleModel.mergeIncomingCue(cue1, into: &cues))

        // Distinct next bitmap subtitle trims previous overlapping endTime to prevent flash
        XCTAssertTrue(SilkSubtitleModel.mergeIncomingCue(cue2, into: &cues))
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].endTime, 12.3, accuracy: 0.0001)
        XCTAssertEqual(cues[1].startTime, 12.3, accuracy: 0.0001)
    }

    // MARK: - 4.3 HEVC CRA / RASL Detection & Audio-less Remote Cushion Fast-Path

    private func makeAnnexBPacket(nalTypes: [UInt8]) -> Data {
        var data = Data()
        for t in nalTypes {
            data.append(contentsOf: [0x00, 0x00, 0x00, 0x01])
            data.append((t & 0x3F) << 1)
            data.append(0x01)
            data.append(contentsOf: [0xAA, 0xBB])
        }
        return data
    }

    func testHEVCPackagerTagsCRAAssociatedRASLLeadingPictures() throws {
        let craPacket = makeAnnexBPacket(nalTypes: [32, 33, 34, 21])
        let packagedCRA = try XCTUnwrap(
            SilkDynamicVisionPackager.packageHEVCSamplePayload(
                packetData: craPacket,
                sourceNalLengthSize: 0,
                packetIsKeyFlag: true
            )
        )
        XCTAssertTrue(packagedCRA.isSyncSample)
        XCTAssertTrue(packagedCRA.hasVCLSlice)
        XCTAssertTrue(packagedCRA.isCRAPicture)
        XCTAssertFalse(packagedCRA.isRASLPicture)

        let raslNPacket = makeAnnexBPacket(nalTypes: [8])
        let packagedRASLN = try XCTUnwrap(
            SilkDynamicVisionPackager.packageHEVCSamplePayload(
                packetData: raslNPacket,
                sourceNalLengthSize: 0,
                packetIsKeyFlag: false
            )
        )
        XCTAssertFalse(packagedRASLN.isCRAPicture)
        XCTAssertTrue(packagedRASLN.isRASLPicture)

        let raslRPacket = makeAnnexBPacket(nalTypes: [9])
        let packagedRASLR = try XCTUnwrap(
            SilkDynamicVisionPackager.packageHEVCSamplePayload(
                packetData: raslRPacket,
                sourceNalLengthSize: 0,
                packetIsKeyFlag: false
            )
        )
        XCTAssertFalse(packagedRASLR.isCRAPicture)
        XCTAssertTrue(packagedRASLR.isRASLPicture)

        let trailPacket = makeAnnexBPacket(nalTypes: [1])
        let packagedTrail = try XCTUnwrap(
            SilkDynamicVisionPackager.packageHEVCSamplePayload(
                packetData: trailPacket,
                sourceNalLengthSize: 0,
                packetIsKeyFlag: false
            )
        )
        XCTAssertFalse(packagedTrail.isCRAPicture)
        XCTAssertFalse(packagedTrail.isRASLPicture)
    }
}
