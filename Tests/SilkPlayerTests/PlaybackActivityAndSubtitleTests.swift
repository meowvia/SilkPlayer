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

    func testUpdateService231FormattedAlertIncludesPromoBeforeDeadline() {
        let service = UpdateService.shared
        let prevNotes = service.latestReleaseNotes
        service.latestReleaseNotes = nil
        defer { service.latestReleaseNotes = prevNotes }

        let message = service.formattedAlertMessage(for: "2.3.1")
        XCTAssertTrue(message.contains("SILK15X1"), "Expected promo code SILK15X1 in 2.3.1 alert message before deadline, got: \(message)")
        XCTAssertTrue(message.contains("SILK15X3"), "Expected promo code SILK15X3 in 2.3.1 alert message before deadline, got: \(message)")
    }
}
