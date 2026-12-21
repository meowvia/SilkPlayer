import XCTest
import Foundation
import zlib
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class LiveStreamTier2Tests: XCTestCase {

    private var tempDirectories: [URL] = []

    override func tearDown() async throws {
        for dir in tempDirectories {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirectories.removeAll()
        SilkCloudSyncService.shared.storageDirectoryOverride = nil
        SilkLiveEPGService.shared.cacheDirectoryOverride = nil
    }

    private var isCIMockEnvironment: Bool {
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    }

    private func makeTempDir(prefix: String = "SilkTier2Tests") throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirectories.append(dir)
        return dir
    }

    // MARK: - 1. Lightweight iCloud Sync for IPTV Sources & Favorites

    func testLiveCloudSyncPayloadMergeAndSQLiteApplication() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir(prefix: "SilkLiveCloudSync")
        let syncDir = tempDir.appendingPathComponent("iCloud", isDirectory: true)
        let dbURL = tempDir.appendingPathComponent("library.sqlite")

        SilkCloudSyncService.shared.storageDirectoryOverride = syncDir
        _ = SilkCloudSyncService.shared.clearCloudSyncStorage()

        let srcA = SilkLiveCloudSyncSource(
            id: "src-remote-1",
            name: "Provider A",
            urlOrPath: "https://example.invalid/a.m3u",
            refreshPolicy: .every24Hours,
            epgUrl: "https://example.invalid/epg.xml",
            createdAt: 1000,
            updatedAt: 1100,
            isDeleted: false
        )
        let srcB = SilkLiveCloudSyncSource(
            id: "src-remote-1",
            name: "Provider A Renamed",
            urlOrPath: "https://example.invalid/a.m3u",
            refreshPolicy: .onLaunch,
            epgUrl: "https://example.invalid/epg.xml",
            createdAt: 1000,
            updatedAt: 1500,
            isDeleted: false
        )

        let favOld = SilkLiveCloudSyncFavorite(
            sourceId: "src-remote-1",
            canonicalKey: "cctv1",
            channelName: "CCTV-1",
            isFavorite: false,
            updatedAt: 1000
        )
        let favNew = SilkLiveCloudSyncFavorite(
            sourceId: "src-remote-1",
            canonicalKey: "cctv1",
            channelName: "CCTV-1",
            isFavorite: true,
            updatedAt: 2000
        )

        let merged = SilkLiveCloudSyncPayload.merge(
            local: SilkLiveCloudSyncPayload(updatedAt: 1100, sources: [srcA], favorites: [favOld]),
            remote: SilkLiveCloudSyncPayload(updatedAt: 2000, sources: [srcB], favorites: [favNew])
        )
        XCTAssertEqual(merged.sources.first?.name, "Provider A Renamed")
        XCTAssertEqual(merged.favorites.first?.isFavorite, true)

        SilkCloudSyncService.shared.publishLiveState(merged)
        let syncFile = syncDir.appendingPathComponent("silk_live_sync_state.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: syncFile.path))

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await engine.applyRemoteLiveSyncPayload(merged, syncNewSources: false)
        XCTAssertEqual(engine.liveSources.count, 1)
        XCTAssertEqual(engine.liveSources.first?.name, "Provider A Renamed")
        XCTAssertEqual(engine.liveSources.first?.epgUrl, "https://example.invalid/epg.xml")
    }

    // MARK: - 2. Manual Single-Group Probe Options & One-Click Hide Failed Channels

    func testSingleGroupProbeOptionsAndBatchHideFailedChannels() async throws {
        let groupOpts = SilkLiveChannelCheckOptions.liveGroupProbe(concurrency: 5, timeoutSeconds: 3.5)
        XCTAssertTrue(groupOpts.fastMode)
        XCTAssertEqual(groupOpts.maxConcurrency, 5)
        XCTAssertEqual(groupOpts.requestTimeoutSeconds, 3.5, accuracy: 0.01)

        let chFailed = SilkLiveChannel(
            sourceId: "s1",
            canonicalKey: "dead1",
            name: "Dead Channel",
            groupName: "News",
            streams: [
                SilkLiveStreamRoute(channelId: "s1::dead1", sourceId: "s1", url: "http://127.0.0.1:9/dead.m3u8", label: "Route 1", health: .failed)
            ]
        )
        let chHealthy = SilkLiveChannel(
            sourceId: "s1",
            canonicalKey: "ok1",
            name: "Healthy Channel",
            groupName: "News",
            streams: [
                SilkLiveStreamRoute(channelId: "s1::ok1", sourceId: "s1", url: "http://127.0.0.1:9/ok.m3u8", label: "Route 1", health: .ok)
            ]
        )

        let detectedFailed = SilkProLiveView.failedChannels(in: [chFailed, chHealthy])
        XCTAssertEqual(detectedFailed.map(\.canonicalKey), ["dead1"])

        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir(prefix: "SilkGroupHideFailed")
        let engine = SilkMediaLibraryEngine(
            databaseURL: tempDir.appendingPathComponent("live.sqlite"),
            usePersistentBookmarkStorage: false
        )
        _ = try await engine.importLivePlaylistText(
            sourceName: "Test Source",
            content: """
            #EXTM3U
            #EXTINF:-1 group-title="News",Dead Channel
            http://127.0.0.1:1/dead.m3u8
            #EXTINF:-1 group-title="News",Healthy Channel
            http://127.0.0.1:1/ok.m3u8
            """
        )
        XCTAssertEqual(engine.liveChannels.count, 2)

        if let dead = engine.liveChannels.first(where: { $0.name == "Dead Channel" }),
           let deadRoute = dead.streams.first {
            await engine.recordLiveStreamAttemptResult(channelId: dead.id, streamId: deadRoute.id, health: .failed, markAsWatched: false)
        }
        if let ok = engine.liveChannels.first(where: { $0.name == "Healthy Channel" }),
           let okRoute = ok.streams.first {
            await engine.recordLiveStreamAttemptResult(channelId: ok.id, streamId: okRoute.id, health: .ok, markAsWatched: false)
        }

        let hiddenCount = await engine.hideFailedLiveChannels()
        XCTAssertEqual(hiddenCount, 1)
        XCTAssertEqual(engine.liveChannels.first(where: { $0.name == "Dead Channel" })?.isHidden, true)
        XCTAssertEqual(engine.liveChannels.first(where: { $0.name == "Healthy Channel" })?.isHidden, false)
    }

    // MARK: - 3. Lightweight XMLTV EPG Parsing, 24h Window Pruning & Channel Matching

    func testXMLTVStreamingParserAnd24HourWindowPruning() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir(prefix: "SilkEPGTest")
        let epg = SilkLiveEPGService.shared
        epg.cacheDirectoryOverride = tempDir
        epg.clearCache()

        let now = try XCTUnwrap(SilkLiveXMLTVParser.parseXMLTVDate("20261215120000 +0000"))
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
          <channel id="cctv1.cn">
            <display-name>CCTV-1 综合</display-name>
          </channel>
          <programme start="20261214060000 +0000" stop="20261214070000 +0000" channel="cctv1.cn">
            <title>Expired Yesterday Show</title>
          </programme>
          <programme start="20261215113000 +0000" stop="20261215123000 +0000" channel="cctv1.cn">
            <title>Midday News</title>
          </programme>
          <programme start="20261215123000 +0000" stop="20261215133000 +0000" channel="cctv1.cn">
            <title>Afternoon Drama</title>
          </programme>
          <programme start="20261217120000 +0000" stop="20261217130000 +0000" channel="cctv1.cn">
            <title>Far Future Show</title>
          </programme>
        </tv>
        """

        let retained = epg.ingestXMLTVData(Data(xml.utf8), sourceKey: "test", referenceDate: now)
        XCTAssertEqual(retained, 2)

        let channelById = SilkLiveChannel(
            sourceId: "s1",
            canonicalKey: "cctv1",
            name: "CCTV-1",
            groupName: "央视",
            tvgId: "cctv1.cn"
        )
        let snap1 = try XCTUnwrap(epg.snapshot(for: channelById, at: now))
        XCTAssertEqual(snap1.current?.title, "Midday News")
        XCTAssertEqual(snap1.next?.title, "Afternoon Drama")

        let channelByDisplayName = SilkLiveChannel(
            sourceId: "s1",
            canonicalKey: "cctv1zonghe",
            name: "CCTV-1 综合",
            groupName: "央视"
        )
        let snap2 = try XCTUnwrap(epg.snapshot(for: channelByDisplayName, at: now))
        XCTAssertEqual(snap2.current?.title, "Midday News")

        let futureDate = now.addingTimeInterval(36 * 3600)
        let pruned = epg.pruneExpiredPrograms(referenceDate: futureDate)
        XCTAssertEqual(pruned, 2)
        XCTAssertNil(epg.snapshot(for: channelById, at: futureDate))
    }

    func testDecompressGzipMultipleBlocksExceeding64KBWithoutTruncation() throws {
        guard !isCIMockEnvironment else { return }

        let now = try XCTUnwrap(SilkLiveXMLTVParser.parseXMLTVDate("20261215120000 +0000"))
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><tv>\n"
        xml += "<channel id=\"ch.large\"><display-name>Large Channel</display-name></channel>\n"
        let channelCount = 600
        for i in 0..<channelCount {
            xml += "<channel id=\"ch.\(i)\"><display-name>Channel \(i) HD</display-name></channel>\n"
            xml += "<programme start=\"20261215113000 +0000\" stop=\"20261215123000 +0000\" channel=\"ch.\(i)\">"
            xml += "<title>Program \(i) - " + String(repeating: "X", count: 160) + "</title>"
            xml += "</programme>\n"
        }
        xml += "</tv>"
        let originalData = Data(xml.utf8)
        XCTAssertGreaterThan(originalData.count, 130_000, "Fixture must span multiple 64KB inflate buffers")

        let compressedData = try gzipCompress(originalData)
        let decompressed = SilkLiveXMLTVParser.decompressGzipIfNeeded(compressedData)
        XCTAssertEqual(decompressed, originalData)

        let parsed = SilkLiveXMLTVParser.parse(data: compressedData, referenceDate: now)
        XCTAssertEqual(parsed.retainedCount, channelCount)
        XCTAssertEqual(parsed.programsByChannelKey["ch.\(channelCount - 1)"]?.first?.title.hasPrefix("Program \(channelCount - 1)"), true)
    }

    private func gzipCompress(_ input: Data) throws -> Data {
        var stream = z_stream()
        let initRet = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            15 + 16,
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initRet == Z_OK else {
            throw NSError(domain: "GzipTest", code: Int(initRet))
        }
        defer { deflateEnd(&stream) }

        var output = Data()
        let chunkSize = 16 * 1024
        var outBuf = [UInt8](repeating: 0, count: chunkSize)

        let ok = input.withUnsafeBytes { rawPtr -> Bool in
            guard let base = rawPtr.bindMemory(to: Bytef.self).baseAddress else { return false }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(input.count)
            while true {
                var ret: Int32 = Z_OK
                let produced: Int = outBuf.withUnsafeMutableBytes { outPtr in
                    stream.next_out = outPtr.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    ret = deflate(&stream, Z_FINISH)
                    return chunkSize - Int(stream.avail_out)
                }
                if produced > 0 {
                    output.append(outBuf, count: produced)
                }
                if ret == Z_STREAM_END { return true }
                if ret != Z_OK { return false }
            }
        }
        if !ok {
            throw NSError(domain: "GzipTest", code: -1)
        }
        return output
    }

    // MARK: - 4. Apple TV-Style Quick Channel Dock Layout & Avoidance

    func testQuickChannelDockVisibilityAndDrawerAvoidance() {
        XCTAssertTrue(
            LiveQuickChannelDockLayout.shouldDisplayDock(
                isLiveStream: true,
                hasChannelContext: true,
                isHUDActive: true,
                isDrawerVisible: false,
                isDockVisible: true,
                isHoveringDock: false
            )
        )
        XCTAssertFalse(
            LiveQuickChannelDockLayout.shouldDisplayDock(
                isLiveStream: true,
                hasChannelContext: true,
                isHUDActive: true,
                isDrawerVisible: true,
                isDockVisible: true,
                isHoveringDock: false
            )
        )
        XCTAssertFalse(
            LiveQuickChannelDockLayout.shouldDisplayDock(
                isLiveStream: true,
                hasChannelContext: true,
                isHUDActive: false,
                isDrawerVisible: false,
                isDockVisible: true,
                isHoveringDock: false
            )
        )
        XCTAssertTrue(
            LiveQuickChannelDockLayout.shouldDisplayDock(
                isLiveStream: true,
                hasChannelContext: true,
                isHUDActive: false,
                isDrawerVisible: false,
                isDockVisible: true,
                isHoveringDock: true
            )
        )

        let clearanceOpen = LiveQuickChannelDockLayout.trailingClearance(drawerWidth: 260, isDrawerVisible: true)
        XCTAssertEqual(clearanceOpen, 280)
        XCTAssertEqual(LiveQuickChannelDockLayout.trailingClearance(drawerWidth: 260, isDrawerVisible: false), 0)

        let player = PlayerCore()
        let ch = SilkLiveChannel(
            sourceId: "s1",
            canonicalKey: "ch1",
            name: "Channel 1",
            groupName: "News",
            streams: [SilkLiveStreamRoute(channelId: "s1::ch1", sourceId: "s1", url: "https://example.invalid/1.m3u8", label: "Route 1")]
        )
        player.setLivePlaybackContext(channel: ch, stream: ch.streams[0], contextChannels: [ch])
        player.isLiveStream = true
        player.toggleQuickChannelDock()
        XCTAssertTrue(player.isQuickChannelDockVisible)

        player.isPlaylistDrawerVisible = true
        XCTAssertFalse(player.isQuickChannelDockVisible)
    }
}
