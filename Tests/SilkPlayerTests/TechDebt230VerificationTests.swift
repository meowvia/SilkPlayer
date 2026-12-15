import XCTest
import Foundation
import CoreVideo
@testable import SilkPlayer
import SilkCoreKit

final class TechDebt230VerificationTests: XCTestCase {
    private var isCIMockEnvironment: Bool {
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    }

    func testSwsFallback422And444Conversion() throws {
        try XCTSkipIf(isCIMockEnvironment, "SwsContext native libswscale pixel conversion requires real SilkCoreKit binary framework.")

        let cases: [(kind: String, expectedCVFmt: OSType)] = [
            ("yuv422p", kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
            ("yuv422p10le", kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange),
            ("yuv444p", kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
            ("yuv444p10le", kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        ]

        for entry in cases {
            let result = SilkSoftwareFrameConverter.testConvertSyntheticFrame(
                width: 64,
                height: 64,
                pixelFormatKind: entry.kind
            )
            XCTAssertNotNil(result, "Expected SwsContext fallback conversion to succeed for \(entry.kind)")
            if let res = result {
                XCTAssertEqual(res.pixelFormat, entry.expectedCVFmt, "Unexpected CVPixelFormat for \(entry.kind)")
                XCTAssertEqual(res.width, 64)
                XCTAssertEqual(res.height, 64)
                XCTAssertGreaterThan(res.ySample, 0, "Expected non-zero luma sample for \(entry.kind)")
                XCTAssertGreaterThan(res.uvSample, 0, "Expected non-zero chroma sample for \(entry.kind)")
            }
        }
    }

    func testDolbyVisionMMRUniformStrideAndMath() throws {
        try XCTSkipIf(isCIMockEnvironment, "DolbyVision MMR evaluation requires real SilkCoreKit binary framework.")

        // Must remain <= 4096 bytes for Metal setFragmentBytes limit
        XCTAssertEqual(SilkDolbyVisionMMRBridge.uniformsByteStride, 2944)
        XCTAssertLessThanOrEqual(SilkDolbyVisionMMRBridge.uniformsByteStride, 4096)

        let rgb = SIMD3<Float>(0.5, 0.25, 0.75)

        // Order 1: constant(0.1) + 0.2*s0 + 0.4*s1 - 0.1*s2 + 0.8*(s0*s1) + 0.0 + 0.0 + 1.0*(s0*s1*s2)
        let out1 = SilkDolbyVisionMMRBridge.evaluateSinglePiece(
            s: 0.25,
            rgb: rgb,
            order: 1,
            constant: 0.1,
            coefsOrder1: [0.2, 0.4, -0.1, 0.8, 0.0, 0.0, 1.0]
        )
        let expected1: Float = 0.1 + 0.2 * 0.5 + 0.4 * 0.25 - 0.1 * 0.75 + 0.8 * (0.5 * 0.25) + 1.0 * (0.5 * 0.25 * 0.75)
        XCTAssertEqual(out1, expected1, accuracy: 1e-5)

        // Order 3 + clamping check
        let out3 = SilkDolbyVisionMMRBridge.evaluateSinglePiece(
            s: 0.5,
            rgb: SIMD3<Float>(0.5, 0.5, 0.5),
            lo: 0.0,
            hi: 1.0,
            order: 3,
            constant: 0.05,
            coefsOrder1: [0.1, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
            coefsOrder2: [0.4, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
            coefsOrder3: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 2.0]
        )
        let expected3: Float = 0.05 + 0.1 * 0.5 + 0.4 * 0.25 + 2.0 * (0.125 * 0.125 * 0.125)
        XCTAssertEqual(out3, expected3, accuracy: 1e-5)

        let clamped = SilkDolbyVisionMMRBridge.evaluateSinglePiece(
            s: 0.5,
            rgb: SIMD3<Float>(1.0, 1.0, 1.0),
            lo: 0.0,
            hi: 0.9,
            order: 1,
            constant: 0.8,
            coefsOrder1: [0.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
        )
        XCTAssertEqual(clamped, 0.9, accuracy: 1e-5)
    }

    func testSMBURLMountMappingAndCompanionSubtitleDiscovery() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("SilkSMBSubProbe_\(UUID().uuidString)", isDirectory: true)
        let shareMount = tempRoot.appendingPathComponent("Media", isDirectory: true)
        let movieDir = shareMount.appendingPathComponent("Movies", isDirectory: true)
        let subsNestedDir = movieDir.appendingPathComponent("Subs/Inception.2010", isDirectory: true)
        try fm.createDirectory(at: subsNestedDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let localMovie = movieDir.appendingPathComponent("Inception.2010.mkv")
        let localSub = subsNestedDir.appendingPathComponent("2_Chinese.srt")
        try Data("video".utf8).write(to: localMovie)
        try Data("1\n00:00:01,000 --> 00:00:02,000\nHello\n".utf8).write(to: localSub)

        let smbURL = URL(string: "smb://nas.local/Media/Movies/Inception.2010.mkv")!
        let remountURL = URL(string: "smb://guest@nas/Media")!
        let resolved = SilkSubtitleModel.resolveMountedVolumeURL(
            forSMBURL: smbURL,
            mountedVolumes: [(mountPoint: shareMount, remountURL: remountURL)]
        )
        XCTAssertEqual(resolved?.standardizedFileURL, localMovie.standardizedFileURL)

        if !isCIMockEnvironment, let mapped = resolved {
            let found = SilkSubtitleModel.findCompanionSubtitles(for: mapped)
            XCTAssertTrue(found.contains(where: { $0.lastPathComponent == "2_Chinese.srt" }))
        }
    }

    @MainActor
    func testSubtitlePopoverProtectedHUDZoneAndContinuousDelay() {
        let player = PlayerCore()
        XCTAssertFalse(player.isSubtitlePopoverVisible)

        player.isSubtitlePopoverVisible = true
        XCTAssertTrue(player.isMouseInProtectedHUDZone(), "HUD auto-hide must remain blocked while subtitle popover is open")

        player.adjustSubtitleDelay(by: 0.1)
        player.adjustSubtitleDelay(by: 0.1)
        XCTAssertEqual(player.subtitleDelay, 0.2, accuracy: 1e-6)
        player.adjustSubtitleDelay(by: -0.2)
        XCTAssertEqual(player.subtitleDelay, 0.0, accuracy: 1e-6)

        player.setSubtitleScale(3.0)
        XCTAssertEqual(player.subtitleScale, 2.5, accuracy: 1e-6)
        player.resetSubtitleScale()
        XCTAssertEqual(player.subtitleScale, 1.0, accuracy: 1e-6)

        player.isSubtitlePopoverVisible = false
    }

    @MainActor
    func testKeepInDockOnCloseLifecycleBehavior() {
        let defaults = UserDefaults.standard
        let original = defaults.object(forKey: "keepInDockOnClose")
        defer {
            if let original {
                defaults.set(original, forKey: "keepInDockOnClose")
            } else {
                defaults.removeObject(forKey: "keepInDockOnClose")
            }
            AppSettings.shared.keepInDockOnClose = defaults.bool(forKey: "keepInDockOnClose")
        }

        let delegate = AppDelegate()
        AppSettings.shared.keepInDockOnClose = false
        XCTAssertTrue(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApp))

        AppSettings.shared.keepInDockOnClose = true
        XCTAssertFalse(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApp))
    }
}
