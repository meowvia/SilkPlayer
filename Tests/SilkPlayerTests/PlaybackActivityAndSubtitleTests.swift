import XCTest
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class PlaybackActivityAndSubtitleTests: XCTestCase {

    func testPlaybackActivityReleasedOnEOFAndError() {
        let core = PlayerCore()
        let layer = SilkPlayerLayer(options: SilkPlayerOptions(), delegate: core)
        let prevAutoPlay = AppSettings.shared.autoPlayOnLoad
        AppSettings.shared.autoPlayOnLoad = true
        defer { AppSettings.shared.autoPlayOnLoad = prevAutoPlay }

        XCTAssertFalse(core.hasActivePlaybackAssertion)

        core.player(layer: layer, state: .readyToPlay)
        XCTAssertTrue(core.hasActivePlaybackAssertion)

        core.player(layer: layer, state: .paused)
        XCTAssertFalse(core.hasActivePlaybackAssertion)

        core.player(layer: layer, state: .readyToPlay)
        XCTAssertTrue(core.hasActivePlaybackAssertion)

        core.player(layer: layer, state: .playedToTheEnd)
        XCTAssertFalse(core.hasActivePlaybackAssertion)

        core.player(layer: layer, state: .readyToPlay)
        XCTAssertTrue(core.hasActivePlaybackAssertion)

        core.player(layer: layer, state: .error)
        XCTAssertFalse(core.hasActivePlaybackAssertion)
    }

    func testAppendLiveCueDeduplicatesWhenPositionDiffersOnlyByNil() {
        let model = SilkSubtitleModel()
        let baseCue = SubtitleCue(startTime: 1.0, endTime: 3.0, text: "Hello World")
        let track = FFmpegAssetTrack(trackID: 1, name: "Track 1", languageCode: "eng", isImageSubtitle: false)
        track.cues = [baseCue]
        model.selectedSubtitleInfo = track

        let liveCueWithPos = SubtitleCue(
            startTime: 1.01,
            endTime: 3.0,
            text: "Hello World",
            position: TextPosition(verticalAlign: .top)
        )
        model.appendLiveCue(liveCueWithPos)
        XCTAssertEqual(track.cues.count, 1)

        let differentCue = SubtitleCue(startTime: 4.0, endTime: 6.0, text: "Next Line")
        model.appendLiveCue(differentCue)
        XCTAssertEqual(track.cues.count, 2)
    }

    func testUpdateServiceDormantPromoFrameworkAndExpiration() {
        let service = UpdateService.shared
        let prevNotes = service.latestReleaseNotes
        let prevExpiry = service.latestReleaseNotesExpiresAt
        service.latestReleaseNotes = nil
        service.latestReleaseNotesExpiresAt = nil
        defer {
            service.latestReleaseNotes = prevNotes
            service.latestReleaseNotesExpiresAt = prevExpiry
        }

        // 2.4.0 ships with no hardcoded active campaign and returns clean release notes.
        XCTAssertNil(UpdateService.activePromoCampaign)
        let default231 = service.formattedAlertMessage(for: "2.3.1")
        XCTAssertFalse(default231.contains("SILK15X1"))
        XCTAssertTrue(default231.contains("2.3.1"))

        // Reusable PromoCampaignConfig enables promo before deadline and disables at/after deadline.
        let deadline = Date(timeIntervalSince1970: 1_800_000_000)
        let campaign = UpdateService.PromoCampaignConfig(
            id: "test_promo",
            deadlineDate: deadline,
            eligibleVersions: ["2.4.0"],
            titleEN: "Test Offer",
            titleZH: "测试优惠",
            messageEN: "Use code TEST15",
            messageZH: "优惠码 TEST15"
        )
        let beforeMsg = service.formattedAlertMessage(
            for: "2.4.0",
            campaign: campaign,
            now: deadline.addingTimeInterval(-60)
        )
        XCTAssertTrue(beforeMsg.contains("TEST15"))

        let afterMsg = service.formattedAlertMessage(
            for: "2.4.0",
            campaign: campaign,
            now: deadline.addingTimeInterval(60)
        )
        XCTAssertFalse(afterMsg.contains("TEST15"))

        // Cached remote promo notes expire automatically once notesExpiresAt has passed.
        service.latestReleaseNotes = "Cached TEST15 promo"
        service.latestReleaseNotesExpiresAt = deadline
        let cachedBefore = service.formattedAlertMessage(
            for: "2.3.1",
            campaign: nil,
            now: deadline.addingTimeInterval(-10)
        )
        XCTAssertTrue(cachedBefore.contains("Cached TEST15 promo"))

        let cachedAfter = service.formattedAlertMessage(
            for: "2.3.1",
            campaign: nil,
            now: deadline.addingTimeInterval(10)
        )
        XCTAssertFalse(cachedAfter.contains("Cached TEST15 promo"))
        XCTAssertTrue(cachedAfter.contains("2.3.1"))
    }
}
