import XCTest
import Foundation
@testable import SilkPlayer
import SilkCoreKit

final class QualityEnhanceTrialTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkEnhanceTrialTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    func testFingerprintIgnoresFilenameAndPathMoves() throws {
        try XCTSkipIf(
            ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" ||
            ProcessInfo.processInfo.environment["SILKPLAYER_CI_MOCK"] == "1",
            "Mock ledger uses stub implementation"
        )

        var payload = Data(repeating: 0x41, count: 160_000)
        payload[10] = 0x11
        payload[150_000] = 0x99

        let fileA = tempDir.appendingPathComponent("Movie.Part1.4K.mkv")
        let subDir = tempDir.appendingPathComponent("RenamedFolder", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        let fileB = subDir.appendingPathComponent("totally_different_name.mkv")

        try payload.write(to: fileA)
        try payload.write(to: fileB)

        let fpA = SilkQualityEnhanceFingerprint.compute(for: fileA)
        let fpB = SilkQualityEnhanceFingerprint.compute(for: fileB)
        XCTAssertEqual(fpA, fpB, "Same-origin file fingerprint must ignore filename and folder path")
        XCTAssertTrue(fpA.hasPrefix("f_"))

        var modified = payload
        modified[150_001] = 0x77
        let fileC = tempDir.appendingPathComponent("Movie.ModifiedTail.mkv")
        try modified.write(to: fileC)
        let fpC = SilkQualityEnhanceFingerprint.compute(for: fileC)
        XCTAssertNotEqual(fpA, fpC, "Tail content mutation must produce a distinct fingerprint")
    }

    func testTrialLedgerBlocksFastForwardSpeedSeekAndReopenBypass() throws {
        try XCTSkipIf(
            ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" ||
            ProcessInfo.processInfo.environment["SILKPLAYER_CI_MOCK"] == "1",
            "Mock ledger uses stub implementation"
        )

        let ledgerURL = tempDir.appendingPathComponent("trial_ledger.json")
        let ledger = SilkQualityEnhanceTrialLedger(storageURL: ledgerURL, usePersistentStorage: true)
        let fp = "f_test_movie_1"

        // 1. Start at 120s (after skipping intro before enabling enhancement) -> full 300s available
        let start = ledger.beginSession(fingerprint: fp, currentTime: 120.0)
        XCTAssertTrue(start.allowed)
        XCTAssertEqual(start.remainingSeconds, 300.0, accuracy: 0.01)

        // 2. Playback at 2.0x speed: 10s wall clock advances media by 20s -> consumes 20s
        let tick2x = ledger.recordTick(fingerprint: fp, currentTime: 140.0, wallElapsed: 10.0, isPlaying: true)
        XCTAssertTrue(tick2x.stillAllowed)
        XCTAssertEqual(tick2x.remainingSeconds, 280.0, accuracy: 0.01)

        // 3. Backward seek does NOT refund quota; wall time still burns quota
        let backTick = ledger.recordTick(fingerprint: fp, currentTime: 125.0, wallElapsed: 5.0, isPlaying: true)
        XCTAssertTrue(backTick.stillAllowed)
        XCTAssertEqual(backTick.remainingSeconds, 275.0, accuracy: 0.01)

        // 4. Close and reopen on a new ledger instance at an earlier/same timestamp -> preserves 275s
        ledger.endSession(fingerprint: fp, currentTime: 125.0)
        let reopenedLedger = SilkQualityEnhanceTrialLedger(storageURL: ledgerURL, usePersistentStorage: true)
        let resumeSame = reopenedLedger.beginSession(fingerprint: fp, currentTime: 125.0)
        XCTAssertTrue(resumeSame.allowed)
        XCTAssertEqual(resumeSame.remainingSeconds, 275.0, accuracy: 0.01)

        // 5. Disable, seek forward by +100s past maxMediaTime (140 -> 240), re-enable -> loses 100s (175s left)
        reopenedLedger.endSession(fingerprint: fp, currentTime: 125.0)
        let resumeAhead = reopenedLedger.beginSession(fingerprint: fp, currentTime: 240.0)
        XCTAssertTrue(resumeAhead.allowed)
        XCTAssertEqual(resumeAhead.remainingSeconds, 175.0, accuracy: 0.01)

        // 6. Forward seek > remaining 175s immediately exhausts trial
        let bigSeek = reopenedLedger.recordSeek(fingerprint: fp, fromTime: 240.0, toTime: 430.0)
        XCTAssertFalse(bigSeek.stillAllowed)
        XCTAssertEqual(bigSeek.remainingSeconds, 0.0, accuracy: 0.01)
        XCTAssertTrue(reopenedLedger.isExhausted(for: fp))

        // 7. Re-opening exhausted fingerprint stays blocked
        let retry = reopenedLedger.beginSession(fingerprint: fp, currentTime: 10.0)
        XCTAssertFalse(retry.allowed)
        XCTAssertEqual(retry.remainingSeconds, 0.0, accuracy: 0.01)
    }

    @MainActor
    func testPlayerCoreCountdownPreAvoidanceAndZeroModalUpsellTransitions() async {
        let player = PlayerCore()
        let layer = SilkPlayerLayer(options: SilkPlayerOptions(), delegate: nil)

        // T - 11s: format badges hide 1s before countdown appears
        player.player(
            layer: layer,
            didUpdateQualityEnhanceTrialStatus: SilkQualityEnhanceTrialStatus(
                isProActive: false,
                isEnabled: true,
                isTrialActive: true,
                isTrialExhausted: false,
                remainingSeconds: 10.6,
                isBypassedByDynamicVision: false,
                justExpired: false
            )
        )
        XCTAssertTrue(player.shouldHideFormatBadgesForEnhanceTrial)
        XCTAssertFalse(player.isEnhanceTrialCountdownVisible)
        XCTAssertFalse(player.isEnhanceTrialUpsellVisible)

        // T - 10s: countdown appears in top-left
        player.player(
            layer: layer,
            didUpdateQualityEnhanceTrialStatus: SilkQualityEnhanceTrialStatus(
                isProActive: false,
                isEnabled: true,
                isTrialActive: true,
                isTrialExhausted: false,
                remainingSeconds: 9.4,
                isBypassedByDynamicVision: false,
                justExpired: false
            )
        )
        XCTAssertTrue(player.shouldHideFormatBadgesForEnhanceTrial)
        XCTAssertTrue(player.isEnhanceTrialCountdownVisible)
        XCTAssertEqual(player.enhanceTrialRemainingSeconds, 10)

        // T = 0: expires -> switches to zero-modal upsell while keeping format badges hidden
        player.isHDREnabled = true
        player.player(
            layer: layer,
            didUpdateQualityEnhanceTrialStatus: SilkQualityEnhanceTrialStatus(
                isProActive: false,
                isEnabled: false,
                isTrialActive: false,
                isTrialExhausted: true,
                remainingSeconds: 0.0,
                isBypassedByDynamicVision: false,
                justExpired: true
            )
        )
        XCTAssertFalse(player.isHDREnabled)
        XCTAssertFalse(player.isEnhanceTrialCountdownVisible)
        XCTAssertTrue(player.isEnhanceTrialUpsellVisible)
        XCTAssertTrue(player.shouldHideFormatBadgesForEnhanceTrial)

        // Pro activation clears all trial & upsell overlays immediately
        player.player(
            layer: layer,
            didUpdateQualityEnhanceTrialStatus: SilkQualityEnhanceTrialStatus(
                isProActive: true,
                isEnabled: true,
                isTrialActive: false,
                isTrialExhausted: false,
                remainingSeconds: 300.0,
                isBypassedByDynamicVision: false,
                justExpired: false
            )
        )
        XCTAssertFalse(player.isEnhanceTrialCountdownVisible)
        XCTAssertFalse(player.isEnhanceTrialUpsellVisible)
        XCTAssertFalse(player.shouldHideFormatBadgesForEnhanceTrial)
    }

    @MainActor
    func testDynamicVisionPassthroughBypassCompatibility() {
        let player = PlayerCore()
        player.isHDREnabled = false
        player.player(
            layer: SilkPlayerLayer(options: SilkPlayerOptions(), delegate: nil),
            didUpdateQualityEnhanceTrialStatus: SilkQualityEnhanceTrialStatus(
                isProActive: false,
                isEnabled: false,
                isTrialActive: false,
                isTrialExhausted: false,
                remainingSeconds: 300.0,
                isBypassedByDynamicVision: true,
                justExpired: false
            )
        )
        XCTAssertFalse(player.isEnhanceTrialCountdownVisible)
        XCTAssertFalse(player.isEnhanceTrialUpsellVisible)
        XCTAssertFalse(player.shouldHideFormatBadgesForEnhanceTrial)
    }
}
