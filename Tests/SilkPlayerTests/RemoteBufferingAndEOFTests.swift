import XCTest
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class RemoteBufferingAndEOFTests: XCTestCase {
    func testFormatNetworkSpeed() {
        XCTAssertNil(PlayerCore.formatNetworkSpeed(0))
        XCTAssertEqual(PlayerCore.formatNetworkSpeed(0, showZero: true), "0 KB/s")
        XCTAssertNil(PlayerCore.formatNetworkSpeed(-1024))
        XCTAssertEqual(PlayerCore.formatNetworkSpeed(.nan, showZero: true), "0 KB/s")
        XCTAssertEqual(PlayerCore.formatNetworkSpeed(512), "< 1 KB/s")
        XCTAssertEqual(PlayerCore.formatNetworkSpeed(256 * 1024), "256 KB/s")
        XCTAssertEqual(PlayerCore.formatNetworkSpeed(2.5 * 1024 * 1024), "2.5 MB/s")
    }

    func testShouldProbeWebDAVSubtitlesExcludesMediaServers() {
        let embyStream = URL(string: "https://dedirock.890889.xyz:18097/Videos/13/stream?static=true&MediaSourceId=mediasource_13&Container=mkv")!
        XCTAssertFalse(SilkSubtitleModel.shouldProbeWebDAVSubtitles(for: embyStream))

        let jellyfinStream = URL(string: "https://dedirock.890889.xyz:18096/Videos/abc123/stream.mkv?static=true&api_key=deadbeef")!
        XCTAssertFalse(SilkSubtitleModel.shouldProbeWebDAVSubtitles(for: jellyfinStream))

        let jellyfinHLS = URL(string: "https://example.com/Videos/abc123/master.m3u8?PlaySessionId=xyz")!
        XCTAssertFalse(SilkSubtitleModel.shouldProbeWebDAVSubtitles(for: jellyfinHLS))

        let itemDownload = URL(string: "https://example.com/Items/99/Download")!
        XCTAssertFalse(SilkSubtitleModel.shouldProbeWebDAVSubtitles(for: itemDownload))

        let localFile = URL(fileURLWithPath: "/Volumes/Movies/demo.mkv")
        XCTAssertFalse(SilkSubtitleModel.shouldProbeWebDAVSubtitles(for: localFile))

        let webdavMKV = URL(string: "https://dedirock.890889.xyz:15006/4K-8K-HDR-DV/awaken-girl.4K.HDR.DV.mkv")!
        XCTAssertTrue(SilkSubtitleModel.shouldProbeWebDAVSubtitles(for: webdavMKV))

        let webdavCJK = URL(string: "https://dedirock.890889.xyz:15006/%E4%B8%AD%E6%96%87/test.mp4")!
        XCTAssertTrue(SilkSubtitleModel.shouldProbeWebDAVSubtitles(for: webdavCJK))
    }

    func testBufferingStateResetsOnStop() {
        let core = PlayerCore()
        core.isRemoteStream = true
        core.cachedDuration = 4.2
        core.networkDownloadBytesPerSecond = 2_000_000
        core.isBufferingOverlayVisible = true
        core.showZeroBufferingSpeed = true

        core.stop(resetUI: true)

        XCTAssertFalse(core.isRemoteStream)
        XCTAssertEqual(core.cachedDuration, 0.0)
        XCTAssertEqual(core.networkDownloadBytesPerSecond, 0.0)
        XCTAssertFalse(core.isBufferingOverlayVisible)
        XCTAssertFalse(core.showZeroBufferingSpeed)
    }
}
