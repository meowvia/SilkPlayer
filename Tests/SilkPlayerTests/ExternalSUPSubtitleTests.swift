import XCTest
import AppKit
import SilkCoreKit
@testable import SilkPlayer

final class ExternalSUPSubtitleTests: XCTestCase {
    private var isCIMockEnvironment: Bool {
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    }

    func testBinarySubtitleFormatsRejectedSafelyByParser() {
        // 64 KB synthetic Blu-ray .sup binary payload starting with "PG" magic
        var supBytes = Data([0x50, 0x47, 0x00, 0x01, 0x5F, 0x90, 0x00, 0x00, 0x00, 0x00, 0x16, 0x00, 0x0B])
        supBytes.append(Data((0..<65_536).map { UInt8(($0 * 37) & 0xFF) }))
        XCTAssertTrue(SilkSubtitleParser.parse(data: supBytes, fileExtension: "sup").isEmpty)
        // Even if mislabeled as .srt, "PG" binary header must be rejected safely
        XCTAssertTrue(SilkSubtitleParser.parse(data: supBytes, fileExtension: "srt").isEmpty)

        // Binary VobSub .idx and MPEG-PS .sub
        let idxBytes = Data([0x00, 0x01, 0x02, 0x03, 0x23, 0x20, 0x56, 0x6F, 0x62, 0x53, 0x75, 0x62])
        XCTAssertTrue(SilkSubtitleParser.parse(data: idxBytes, fileExtension: "idx").isEmpty)

        let vobSubBytes = Data([0x00, 0x00, 0x01, 0xBA, 0x44, 0x00, 0x04, 0x00, 0x04, 0x01])
        XCTAssertTrue(SilkSubtitleParser.parse(data: vobSubBytes, fileExtension: "sub").isEmpty)

        // Arbitrary NUL-containing binary data without UTF-16 BOM
        let binaryBlob = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D])
        XCTAssertTrue(SilkSubtitleParser.parse(data: binaryBlob, fileExtension: "srt").isEmpty)
    }

    @MainActor
    func testExternalSUPFileDecodesBitmapAndClearsOnTimeline() throws {
        guard !isCIMockEnvironment else { return }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkExternalSUP-\(UUID().uuidString).sup")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let supData = Self.makeSyntheticPGSData()
        try supData.write(to: tempURL)

        let model = SilkSubtitleModel()
        let urlInfo = URLSubtitleInfo(url: tempURL)
        model.addSubtitle(info: urlInfo)
        model.selectedSubtitleInfo = urlInfo

        // Before first cue (PTS 1.0s)
        XCTAssertTrue(model.subtitle(currentTime: 0.5).isEmpty)

        // During first display set (1.0s .. 3.0s)
        let activeParts = model.subtitle(currentTime: 1.5)
        XCTAssertEqual(activeParts.count, 1)
        XCTAssertNotNil(activeParts.first?.image)
        XCTAssertEqual(activeParts.first?.origin, CGPoint(x: 100, y: 900))

        // After clear display set (PTS 3.0s)
        XCTAssertTrue(model.subtitle(currentTime: 3.5).isEmpty)

        // Seeking backward re-decodes cleanly
        let seekBackParts = model.subtitle(currentTime: 1.2)
        XCTAssertEqual(seekBackParts.count, 1)
        XCTAssertNotNil(seekBackParts.first?.image)
    }

    private static func makeSyntheticPGSData() -> Data {
        var data = Data()

        // Display Set 1 at PTS = 1.0s (90,000 ticks)
        let pts1: UInt32 = 90_000
        var pcs1 = Data()
        appendBE16(&pcs1, 1920) // video width
        appendBE16(&pcs1, 1080) // video height
        pcs1.append(0x10)       // frame rate
        appendBE16(&pcs1, 1)    // composition number
        pcs1.append(0x80)       // composition state: epoch start
        pcs1.append(0x00)       // palette update flag
        pcs1.append(0x00)       // palette id
        pcs1.append(0x01)       // number of composition objects
        appendBE16(&pcs1, 0)    // object id
        pcs1.append(0x00)       // window id
        pcs1.append(0x00)       // cropped flag
        appendBE16(&pcs1, 100)  // x
        appendBE16(&pcs1, 900)  // y
        appendPGSSegment(&data, pts: pts1, dts: pts1, type: 0x16, payload: pcs1)

        var wds = Data()
        wds.append(0x01)        // num windows
        wds.append(0x00)        // window id
        appendBE16(&wds, 100)   // x
        appendBE16(&wds, 900)   // y
        appendBE16(&wds, 4)     // width
        appendBE16(&wds, 4)     // height
        appendPGSSegment(&data, pts: pts1, dts: pts1, type: 0x17, payload: wds)

        var pds = Data()
        pds.append(0x00)        // palette id
        pds.append(0x00)        // palette version
        pds.append(contentsOf: [0x01, 0xEB, 0x80, 0x80, 0xFF]) // opaque white entry 1
        appendPGSSegment(&data, pts: pts1, dts: pts1, type: 0x14, payload: pds)

        var rle = Data()
        for _ in 0..<4 {
            rle.append(contentsOf: [0x01, 0x01, 0x01, 0x01, 0x00, 0x00])
        }
        var ods = Data()
        appendBE16(&ods, 0)     // object id
        ods.append(0x00)        // version
        ods.append(0xC0)        // first & last in sequence
        let objDataLen = 4 + rle.count
        ods.append(UInt8((objDataLen >> 16) & 0xFF))
        ods.append(UInt8((objDataLen >> 8) & 0xFF))
        ods.append(UInt8(objDataLen & 0xFF))
        appendBE16(&ods, 4)     // bitmap width
        appendBE16(&ods, 4)     // bitmap height
        ods.append(rle)
        appendPGSSegment(&data, pts: pts1, dts: pts1, type: 0x15, payload: ods)

        appendPGSSegment(&data, pts: pts1, dts: pts1, type: 0x80, payload: Data())

        // Display Set 2 (clear) at PTS = 3.0s (270,000 ticks)
        let pts2: UInt32 = 270_000
        var pcsClear = Data()
        appendBE16(&pcsClear, 1920)
        appendBE16(&pcsClear, 1080)
        pcsClear.append(0x10)
        appendBE16(&pcsClear, 2)
        pcsClear.append(0x00)   // normal update
        pcsClear.append(0x00)
        pcsClear.append(0x00)
        pcsClear.append(0x00)   // 0 composition objects => clear
        appendPGSSegment(&data, pts: pts2, dts: pts2, type: 0x16, payload: pcsClear)
        appendPGSSegment(&data, pts: pts2, dts: pts2, type: 0x80, payload: Data())

        return data
    }

    private static func appendPGSSegment(_ out: inout Data, pts: UInt32, dts: UInt32, type: UInt8, payload: Data) {
        out.append(contentsOf: [0x50, 0x47]) // "PG"
        appendBE32(&out, pts)
        appendBE32(&out, dts)
        out.append(type)
        appendBE16(&out, UInt16(payload.count))
        out.append(payload)
    }

    private static func appendBE16(_ out: inout Data, _ v: UInt16) {
        out.append(UInt8((v >> 8) & 0xFF))
        out.append(UInt8(v & 0xFF))
    }

    private static func appendBE32(_ out: inout Data, _ v: UInt32) {
        out.append(UInt8((v >> 24) & 0xFF))
        out.append(UInt8((v >> 16) & 0xFF))
        out.append(UInt8((v >> 8) & 0xFF))
        out.append(UInt8(v & 0xFF))
    }
}
