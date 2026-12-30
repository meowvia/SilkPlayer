import XCTest
import Foundation
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class LiveStreamM2Tests: XCTestCase {

    private var tempDirectories: [URL] = []

    override func setUp() async throws {
        let syncDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkLiveM2Sync-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: syncDir, withIntermediateDirectories: true)
        tempDirectories.append(syncDir)
        SilkCloudSyncService.shared.storageDirectoryOverride = syncDir
        _ = SilkCloudSyncService.shared.clearCloudSyncStorage()
    }

    override func tearDown() async throws {
        SilkCloudSyncService.shared.storageDirectoryOverride = nil
        for dir in tempDirectories {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirectories.removeAll()
    }

    private func makeTempDBURL() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkLiveM2Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirectories.append(dir)
        return dir.appendingPathComponent("live_test.sqlite")
    }

    private var isCIMockEnvironment: Bool {
        isSilkCIMockEnvironment
    }

    // MARK: - 1. M3U/M3U8 Parsing, EXTVLCOPT, Noise Cleaning & Multi-Route Aggregation

    func testM3UParsingExtVLCOptAndMultiRouteAggregation() {
        guard !isCIMockEnvironment else { return }

        let priorLanguage = AppSettings.shared.appLanguage
        defer { AppSettings.shared.appLanguage = priorLanguage }
        AppSettings.shared.appLanguage = .zhHans

        let playlist = """
        \u{FEFF}#EXTM3U x-tvg-url="https://epg.example.invalid/guide.xml"
        #EXTINF:-1 tvg-id="cctv1" tvg-name="CCTV-1" tvg-logo="https://img.example.invalid/cctv1.png" group-title="CCTV",CCTV-1 综合 [4K]
        #EXTVLCOPT:http-user-agent=SilkTestUA/1.0
        #EXTVLCOPT:http-referrer=https://origin.example.invalid/
        https://stream.example.invalid/cctv1_4k.m3u8

        #EXTINF:-1 tvg-id="cctv1" group-title="央视",CCTV01 综合 (1080P)
        https://stream.example.invalid/cctv1_1080.m3u8|User-Agent=PipeUA%2F2.0&Referer=https%3A%2F%2Fpipe.example.invalid%2F

        #EXTINF:-1 group-title="CCTV",CCTV-5+ 体育赛事 [HD]
        https://stream.example.invalid/cctv5plus.m3u8

        #EXTINF:-1 group-title="Sports",ESPN HD
        rtsp://stream.example.invalid:554/espn
        """

        let parsed = SilkLivePlaylistParser.parse(text: playlist)
        XCTAssertEqual(parsed.epgUrl, "https://epg.example.invalid/guide.xml")
        XCTAssertEqual(parsed.rawEntryCount, 4)
        XCTAssertEqual(parsed.channels.count, 3)

        let cctv1 = parsed.channels[0]
        XCTAssertEqual(cctv1.canonicalKey, "cctv1综合")
        XCTAssertEqual(cctv1.displayName, "CCTV-1 综合")
        XCTAssertEqual(cctv1.groupName, "央视频道")
        XCTAssertEqual(cctv1.tvgId, "cctv1")
        XCTAssertEqual(cctv1.tvgLogoUrl, "https://img.example.invalid/cctv1.png")
        XCTAssertEqual(cctv1.streams.count, 2)
        XCTAssertEqual(cctv1.streams[0].label, "线路 1 · 4K")
        XCTAssertEqual(cctv1.streams[0].userAgent, "SilkTestUA/1.0")
        XCTAssertEqual(cctv1.streams[0].referer, "https://origin.example.invalid/")
        XCTAssertEqual(cctv1.streams[1].label, "线路 2 · 1080P")
        XCTAssertEqual(cctv1.streams[1].url, "https://stream.example.invalid/cctv1_1080.m3u8")
        XCTAssertEqual(cctv1.streams[1].userAgent, "PipeUA/2.0")
        XCTAssertEqual(cctv1.streams[1].referer, "https://pipe.example.invalid/")

        let cctv5Plus = parsed.channels[1]
        XCTAssertEqual(cctv5Plus.canonicalKey, "cctv5+体育赛事")
        XCTAssertEqual(cctv5Plus.displayName, "CCTV-5+ 体育赛事")

        let espn = parsed.channels[2]
        XCTAssertEqual(espn.groupName, "体育")
        XCTAssertEqual(espn.displayName, "ESPN")
        XCTAssertEqual(espn.streams.first?.url, "rtsp://stream.example.invalid:554/espn")

        // Verify live group & legacy route labels adapt dynamically across locales
        AppSettings.shared.appLanguage = .en
        let parsedEn = SilkLivePlaylistParser.parse(text: playlist)
        XCTAssertEqual(parsedEn.channels[0].streams[0].label, "Route 1 · 4K")
        XCTAssertEqual(SilkLivePlaylistParser.localizedRouteLabel(from: "线路 1 · 4K"), "Route 1 · 4K")
        XCTAssertEqual(SilkLivePlaylistParser.localizedGroupName("央视频道"), "CCTV")
        XCTAssertEqual(SilkLivePlaylistParser.localizedGroupName("体育"), "Sports")

        AppSettings.shared.appLanguage = .de
        XCTAssertEqual(SilkLivePlaylistParser.localizedGroupName("体育"), "Sport")

        AppSettings.shared.appLanguage = .fr
        XCTAssertEqual(SilkLivePlaylistParser.localizedGroupName("体育"), "Sports")
        XCTAssertEqual(SilkLivePlaylistParser.localizedGroupName("未分组"), "Non classé")
    }

    // MARK: - 2. TXT Playlist & Malformed Input Fault Tolerance

    func testTXTParsingAndMalformedResilience() {
        guard !isCIMockEnvironment else { return }

        let mixedAndMalformed = """
        #EXTINF:-1 group-title="新闻",Broken No URL Line
        not a valid url at all

        卫视频道,#genre#
        湖南卫视 [HD],https://example.invalid/hunan1.m3u8#https://example.invalid/hunan2.m3u8
        江苏卫视，http://example.invalid/js.ts
        BadLineWithoutURL,ftp://unsupported.invalid/file.mp4
        EmptyURLChannel,

        #EXTGRP:纪录片
        https://example.invalid/doc_channel.m3u8
        """

        let parsed = SilkLivePlaylistParser.parse(text: mixedAndMalformed)
        XCTAssertEqual(parsed.channels.count, 3)

        let hunan = parsed.channels[0]
        XCTAssertEqual(hunan.displayName, "湖南卫视")
        XCTAssertEqual(hunan.groupName, "卫视频道")
        XCTAssertEqual(hunan.streams.count, 2)

        let jiangsu = parsed.channels[1]
        XCTAssertEqual(jiangsu.displayName, "江苏卫视")
        XCTAssertEqual(jiangsu.groupName, "卫视频道")

        let doc = parsed.channels[2]
        XCTAssertEqual(doc.groupName, "纪录片")
        XCTAssertEqual(doc.displayName, "doc_channel")

        // Ensure HLS media segment playlists are not misparsed as IPTV channels
        let hlsMediaPlaylist = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:6
        #EXTINF:6.0,
        segment001.ts
        """
        let hlsParsed = SilkLivePlaylistParser.parse(text: hlsMediaPlaylist)
        XCTAssertTrue(hlsParsed.channels.isEmpty)
    }

    // MARK: - 3. SQLite 4-Table Persistence, FTS5 Pinyin Search & Resync State Preservation

    func testSQLiteLiveTablesPersistenceSearchAndStatePreservation() async throws {
        guard !isCIMockEnvironment else { return }

        let dbURL = try makeTempDBURL()
        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)

        let initialPlaylist = """
        #EXTM3U x-tvg-url="https://epg.example.invalid/epg.xml"
        #EXTINF:-1 group-title="央视",凤凰卫视中文台 [4K]
        https://example.invalid/phoenix_4k.m3u8
        #EXTINF:-1 group-title="央视",凤凰卫视中文台 (1080P)
        https://example.invalid/phoenix_1080.m3u8
        #EXTINF:-1 group-title="体育",广东体育
        https://example.invalid/gdsports.m3u8
        """

        let source = try await engine.importLivePlaylistText(
            sourceName: "Test IPTV",
            urlOrPath: "https://example.invalid/list.m3u",
            kind: .remoteM3U,
            content: initialPlaylist
        )
        XCTAssertEqual(source.channelCount, 2)
        XCTAssertEqual(source.epgUrl, "https://epg.example.invalid/epg.xml")
        XCTAssertEqual(engine.liveChannels.count, 2)

        let phoenix = try XCTUnwrap(engine.liveChannels.first { $0.name == "凤凰卫视中文台" })
        XCTAssertEqual(phoenix.streams.count, 2)

        // Toggle favorite, set custom logo, and mark stream 2 as last succeeded
        await engine.toggleLiveChannelFavorite(channelId: phoenix.id)
        await engine.setLiveChannelCustomLogo(channelId: phoenix.id, logoPath: "/tmp/custom_phoenix.png")
        let stream2 = phoenix.streams[1]
        await engine.recordLiveStreamAttemptResult(
            channelId: phoenix.id,
            streamId: stream2.id,
            health: .ok,
            latencyMs: 120
        )

        // Search via FTS5 pinyin initials ("fhws") and CJK substring ("广东")
        let pinyinMatches = await engine.searchLiveChannels(query: "fhws")
        XCTAssertEqual(pinyinMatches.map(\.id), [phoenix.id])

        let cjkMatches = await engine.searchLiveChannels(query: "广东")
        XCTAssertEqual(cjkMatches.count, 1)
        XCTAssertEqual(cjkMatches.first?.name, "广东体育")

        // Reload into a fresh engine instance sharing the same SQLite DB
        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()
        XCTAssertEqual(reloaded.liveSources.count, 1)
        XCTAssertEqual(reloaded.liveChannels.count, 2)

        let reloadedPhoenix = try XCTUnwrap(reloaded.liveChannels.first { $0.id == phoenix.id })
        XCTAssertTrue(reloadedPhoenix.isFavorite)
        XCTAssertEqual(reloadedPhoenix.customLogoPath, "/tmp/custom_phoenix.png")
        XCTAssertEqual(reloadedPhoenix.lastSucceededStreamId, stream2.id)

        // Re-sync local file source and ensure favorite, custom logo, and lastSucceededStreamId survive
        let tempM3U = dbURL.deletingLastPathComponent().appendingPathComponent("local_iptv.m3u")
        try initialPlaylist.write(to: tempM3U, atomically: true, encoding: .utf8)
        let localSource = try await reloaded.importLocalLiveFile(name: "Local IPTV", fileURL: tempM3U)
        let localPhoenix = try XCTUnwrap(reloaded.liveChannels.first { $0.sourceId == localSource.id && $0.name == "凤凰卫视中文台" })
        await reloaded.toggleLiveChannelFavorite(channelId: localPhoenix.id)
        await reloaded.setLiveChannelCustomLogo(channelId: localPhoenix.id, logoPath: "/tmp/local_phoenix.png")
        let localStream2 = localPhoenix.streams[1]
        await reloaded.recordLiveStreamAttemptResult(
            channelId: localPhoenix.id,
            streamId: localStream2.id,
            health: .ok,
            latencyMs: 88
        )

        let updatedLocalPlaylist = """
        #EXTM3U
        #EXTINF:-1 group-title="港澳台",凤凰卫视中文台 [4K]
        https://example.invalid/phoenix_4k.m3u8
        #EXTINF:-1 group-title="港澳台",凤凰卫视中文台 (1080P)
        https://example.invalid/phoenix_1080.m3u8
        """
        try updatedLocalPlaylist.write(to: tempM3U, atomically: true, encoding: .utf8)
        let syncedSource = try await reloaded.syncLiveSource(id: localSource.id)
        XCTAssertEqual(syncedSource.channelCount, 1)

        let syncedPhoenix = try XCTUnwrap(reloaded.liveChannels.first { $0.id == localPhoenix.id })
        XCTAssertEqual(syncedPhoenix.groupName, "港澳台")
        XCTAssertTrue(syncedPhoenix.isFavorite)
        XCTAssertEqual(syncedPhoenix.customLogoPath, "/tmp/local_phoenix.png")
        XCTAssertEqual(syncedPhoenix.lastSucceededStreamId, localStream2.id)

        // Delete remote source and verify clean removal
        try await reloaded.deleteLiveSource(id: source.id)
        XCTAssertEqual(reloaded.liveSources.count, 1)

        // Add manual channel and verify search & cleanup
        let manual = try await reloaded.addManualLiveChannel(
            name: "Custom Test Live",
            streamURL: "https://example.invalid/custom.m3u8",
            groupName: "News",
            userAgent: "ManualUA/1.0"
        )
        XCTAssertEqual(manual.groupName, "新闻")
        XCTAssertEqual(manual.streams.first?.userAgent, "ManualUA/1.0")

        // Test manual group reassignment & persistence
        await reloaded.setLiveChannelGroup(channelId: manual.id, groupName: "自定义4K")
        let updatedManual = try XCTUnwrap(reloaded.liveChannels.first { $0.id == manual.id })
        XCTAssertEqual(updatedManual.groupName, "自定义4K")

        // Test custom channel ordering in group
        await reloaded.moveLiveChannelInGroup(channelId: manual.id, toTop: true)
        let reorderedManual = try XCTUnwrap(reloaded.liveChannels.first { $0.id == manual.id })
        XCTAssertLessThanOrEqual(reorderedManual.sortWeight, 0)
    }

    // MARK: - 4. Multi-Route Auto-Failover & Last-Succeeded Memory

    func testFailoverSequenceTimeoutAndLastSucceededPriority() async throws {
        guard !isCIMockEnvironment else { return }

        let priorLanguage = AppSettings.shared.appLanguage
        defer { AppSettings.shared.appLanguage = priorLanguage }
        AppSettings.shared.appLanguage = .zhHans

        let channelId = "ch-failover"
        let r1 = SilkLiveStreamRoute(
            id: "r1",
            channelId: channelId,
            sourceId: "src1",
            url: "https://example.invalid/r1.m3u8",
            label: "线路 1",
            priority: 0
        )
        let r2 = SilkLiveStreamRoute(
            id: "r2",
            channelId: channelId,
            sourceId: "src1",
            url: "https://example.invalid/r2.m3u8",
            label: "线路 2",
            priority: 1
        )
        let r3 = SilkLiveStreamRoute(
            id: "r3",
            channelId: channelId,
            sourceId: "src1",
            url: "https://example.invalid/r3.m3u8",
            label: "线路 3",
            userAgent: "Route3UA",
            priority: 2
        )

        var channel = SilkLiveChannel(
            id: channelId,
            sourceId: "src1",
            canonicalKey: "testchannel",
            name: "测试频道",
            groupName: "央视频道",
            streams: [r1, r2, r3]
        )

        let coordinator = SilkLiveFailoverCoordinator()
        var attemptedIds: [String] = []

        // First open: r1 hangs (> 0.05s timeout), r2 fails immediately, r3 succeeds
        let result1 = await coordinator.attemptOpen(
            channel: channel,
            sourceDefaultReferer: "https://default.example.invalid/",
            attemptTimeout: 0.05
        ) { route, options in
            attemptedIds.append(route.id)
            switch route.id {
            case "r1":
                try? await Task.sleep(nanoseconds: 250_000_000)
                return .succeeded(latencyMs: 250)
            case "r2":
                return .failed("HTTP 404")
            case "r3":
                XCTAssertEqual(options.userAgent, "Route3UA")
                XCTAssertEqual(options.referer, "https://default.example.invalid/")
                XCTAssertTrue(options.isLiveHint)
                return .succeeded(latencyMs: 42)
            default:
                return .failed("Unexpected")
            }
        }

        XCTAssertEqual(attemptedIds, ["r1", "r2", "r3"])
        guard case .succeeded(let updatedChannel, let chosenStream, let notice, let attempts) = result1 else {
            XCTFail("Expected failover to succeed on r3, got \(result1)")
            return
        }
        XCTAssertEqual(chosenStream.id, "r3")
        XCTAssertEqual(updatedChannel.lastSucceededStreamId, "r3")
        XCTAssertEqual(attempts.count, 3)
        XCTAssertEqual(notice?.fromLabel, "线路 1")
        XCTAssertEqual(notice?.toLabel, "线路 3")
        XCTAssertEqual(notice?.osdMessage, "线路 1 超时 · 已自动切换至 线路 3")

        AppSettings.shared.appLanguage = .en
        XCTAssertEqual(
            SilkLiveFailoverNotice(
                fromLabel: "线路 1",
                fromReason: "Timed out",
                toStreamId: "r3",
                toLabel: "线路 3",
                attemptIndex: 2,
                totalAttempts: 3
            ).osdMessage,
            "Route 1 Timed out · Switched to Route 3"
        )
        AppSettings.shared.appLanguage = .zhHans

        // Second open on updated channel: r3 must be tried FIRST (zero failover notice)
        channel = updatedChannel
        var secondAttemptedIds: [String] = []
        let result2 = await coordinator.attemptOpen(
            channel: channel,
            attemptTimeout: 0.1
        ) { route, _ in
            secondAttemptedIds.append(route.id)
            return .succeeded(latencyMs: 30)
        }

        XCTAssertEqual(secondAttemptedIds, ["r3"])
        if case .succeeded(_, let stream, let secondNotice, _) = result2 {
            XCTAssertEqual(stream.id, "r3")
            XCTAssertNil(secondNotice)
        } else {
            XCTFail("Expected immediate success on remembered route r3")
        }
    }
}
