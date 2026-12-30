import XCTest
import CryptoKit
@testable import SilkPlayer
import SilkCoreKit

final class BugFixVerificationTests: XCTestCase {

    private struct TestAudioTrackItem: SilkAudioTrackItem {
        let id: UUID = UUID()
        let path: String
        let title: String
        let duration: Double = 0
    }

    func testTruncatedWAVAndAIFFHeadersDoNotCrash() async throws {
        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true" else { return }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("silk_truncated_audio_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // Minimal truncated WAV where chunkSize (0x7FFF_FFFE) exceeds fileSize
        var wavData = Data("RIFF".utf8)
        wavData.append(contentsOf: [0x24, 0x00, 0x00, 0x00])
        wavData.append(Data("WAVE".utf8))
        wavData.append(Data("fmt ".utf8))
        wavData.append(contentsOf: [0xFE, 0xFF, 0xFF, 0x7F]) // huge chunkSize > fileSize
        wavData.append(Data(repeating: 0, count: 16))
        let wavURL = tmpDir.appendingPathComponent("truncated.wav")
        try wavData.write(to: wavURL)

        let wavItem = TestAudioTrackItem(path: wavURL.path, title: "truncated")
        let wavMeta = await AudioTrackMetadataService.extractMetadataFromDisk(item: wavItem)
        XCTAssertEqual(wavMeta.formatLabel, "WAV")

        // Minimal truncated AIFF where chunkSize (0x7FFF_FFFE) exceeds fileSize
        var aiffData = Data("FORM".utf8)
        aiffData.append(contentsOf: [0x00, 0x00, 0x00, 0x24])
        aiffData.append(Data("AIFF".utf8))
        aiffData.append(Data("COMM".utf8))
        aiffData.append(contentsOf: [0x7F, 0xFF, 0xFF, 0xFE]) // huge BE chunkSize > fileSize
        aiffData.append(Data(repeating: 0, count: 18))
        let aiffURL = tmpDir.appendingPathComponent("truncated.aiff")
        try aiffData.write(to: aiffURL)

        let aiffItem = TestAudioTrackItem(path: aiffURL.path, title: "truncated")
        let aiffMeta = await AudioTrackMetadataService.extractMetadataFromDisk(item: aiffItem)
        XCTAssertEqual(aiffMeta.formatLabel, "AIFF")
    }

    func testUpdateServiceSHA256Verification() throws {
        let tmpFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("silk_sha256_test_\(UUID().uuidString).dmg")
        defer { try? FileManager.default.removeItem(at: tmpFile) }

        let payload = Data("SilkPlayer integrity test payload".utf8)
        try payload.write(to: tmpFile)

        let expectedHex = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(try UpdateService.computeFileSHA256(at: tmpFile), expectedHex)
        XCTAssertTrue(UpdateService.verifyFileSHA256(at: tmpFile, expectedHex: expectedHex))
        XCTAssertTrue(UpdateService.verifyFileSHA256(at: tmpFile, expectedHex: expectedHex.uppercased()))
        XCTAssertTrue(UpdateService.verifyFileSHA256(at: tmpFile, expectedHex: "sha256:\(expectedHex)"))
        XCTAssertTrue(UpdateService.verifyFileSHA256(at: tmpFile, expectedHex: nil))
        XCTAssertTrue(UpdateService.verifyFileSHA256(at: tmpFile, expectedHex: "  "))
        XCTAssertFalse(UpdateService.verifyFileSHA256(at: tmpFile, expectedHex: String(repeating: "0", count: 64)))

        XCTAssertEqual(
            UpdateService.extractSHA256(from: ["sha256": expectedHex.uppercased()]),
            expectedHex
        )
        XCTAssertEqual(
            UpdateService.extractSHA256(from: ["assets": ["universal": ["sha256": expectedHex]]]),
            expectedHex
        )
        XCTAssertNil(UpdateService.extractSHA256(from: ["sha256": ""]))
    }

    func testUpdateNotesParserSeparatesHeadingBulletsAndParagraphs() {
        let zh = """
        SilkPlayer 2.6.0 更新内容：
        • 媒体库新增 WebDAV、Jellyfin、Emby 协议支持
        • 新增 7 天全功能 SilkPlayer Pro 免费体验

        - IPTV 节目单（EPG）
        补充说明
        """
        XCTAssertEqual(SilkUpdateNotesParser.parse(zh), [
            .heading("SilkPlayer 2.6.0 更新内容："),
            .bullet("媒体库新增 WebDAV、Jellyfin、Emby 协议支持"),
            .bullet("新增 7 天全功能 SilkPlayer Pro 免费体验"),
            .bullet("IPTV 节目单（EPG）"),
            .paragraph("补充说明")
        ])

        let en = """
        What's New in 2.6.0:
        * Redesigned media spec icons
        """
        XCTAssertEqual(SilkUpdateNotesParser.parse(en), [
            .heading("What's New in 2.6.0:"),
            .bullet("Redesigned media spec icons")
        ])
    }

    @MainActor
    func testAppendLiveCuePreservesTextBeyond300AndCapsBitmap() {
        let model = SilkSubtitleModel()
        let info = SubtitleInfo(subtitleID: "sub-test", name: "English")
        model.subtitleInfos = [info]
        model.selectedSubtitleInfo = info

        for i in 0..<350 {
            let start = Double(i) * 2.0
            let cue = SubtitleCue(startTime: start, endTime: start + 1.5, text: "Line \(i)")
            model.appendLiveCue(cue)
        }
        XCTAssertEqual(info.cues.count, 350)

        let dummyImage = NSImage(size: NSSize(width: 8, height: 8))
        _ = model.subtitle(currentTime: 2000.0)
        for j in 0..<180 {
            let start = 1000.0 + Double(j) * 3.0
            let cue = SubtitleCue(startTime: start, endTime: start + 2.0, text: "", image: dummyImage)
            model.appendLiveCue(cue)
        }
        let bitmapCount = info.cues.filter { $0.image != nil }.count
        let textCount = info.cues.filter { $0.image == nil }.count
        XCTAssertEqual(textCount, 350)
        XCTAssertLessThanOrEqual(bitmapCount, 160)
    }

    @MainActor
    func testSubtitleModelTrackSwitchUpdatesPartsAndLogsSafely() {
        let model = SilkSubtitleModel()
        let track1 = FFmpegAssetTrack(trackID: 2, name: "English", languageCode: "eng", codecName: "SUBRIP")
        track1.cues = [
            SubtitleCue(startTime: 10.0, endTime: 14.0, text: "First track line")
        ]
        let track2 = FFmpegAssetTrack(trackID: 3, name: "Chinese", languageCode: "chi", codecName: "ASS")
        track2.cues = [
            SubtitleCue(startTime: 10.0, endTime: 14.0, text: "Second track line")
        ]

        model.subtitleInfos = [track1, track2]
        model.selectedSubtitleInfo = track1
        let firstParts = model.subtitle(currentTime: 12.0)
        XCTAssertEqual(firstParts.first?.text?.string, "First track line")

        model.parts.removeAll()
        model.selectedSubtitleInfo = track2
        let secondParts = model.subtitle(currentTime: 12.0)
        XCTAssertEqual(secondParts.first?.text?.string, "Second track line")

        SilkStabilityDiagnostics.shared.log("SUB", "unitTest trackSwitch verified")
    }

    @MainActor
    func testLiveSubtitleCallbacksFilterStaleStreamIndex() {
        let model = SilkSubtitleModel()
        let track4 = FFmpegAssetTrack(trackID: 4, name: "English", languageCode: "eng", codecName: "SUBRIP")
        let track5 = FFmpegAssetTrack(trackID: 5, name: "Chinese", languageCode: "chi", codecName: "PGS", isImageSubtitle: true)
        let img = NSImage(size: NSSize(width: 8, height: 8))
        track5.cues = [
            SubtitleCue(startTime: 10.0, endTime: 18.0, text: "", image: img)
        ]

        model.subtitleInfos = [track4, track5]
        model.selectedSubtitleInfo = track5

        // Stale callbacks from previously active track 4 must be ignored.
        model.appendLiveCue(SubtitleCue(startTime: 12.0, endTime: 15.0, text: "Stale line"), streamIndex: 4)
        model.clearLiveBitmapCues(at: 11.0, streamIndex: 4)
        XCTAssertEqual(track5.cues.count, 1)
        XCTAssertEqual(track5.cues[0].endTime, 18.0, accuracy: 0.001)

        // Matching streamIndex callbacks must apply normally.
        model.clearLiveBitmapCues(at: 11.0, streamIndex: 5)
        XCTAssertEqual(track5.cues[0].endTime, 11.0, accuracy: 0.001)
    }

    @MainActor
    func testThumbnailEngineSessionResetIsolation() {
        let sessionA = UUID()
        let sessionB = UUID()

        // 1. Verify session ownership isolation logic across both Mock and binary tracks
        var sessions: [UUID: String] = [
            sessionA: "/tmp/movieA.mp4",
            sessionB: "/tmp/movieB.mp4"
        ]
        // When sessionA is currently previewing movieA, stopping sessionB must NOT reset movieA.
        XCTAssertFalse(
            SilkThumbnailEngine.shouldResetActivePath(
                activeSessionPaths: &sessions,
                stoppingSessionID: sessionB,
                currentFilePath: "/tmp/movieA.mp4"
            )
        )
        XCTAssertEqual(sessions.count, 1)

        // When both sessions opened the same file, stopping sessionB must NOT reset it while sessionA remains.
        sessions[sessionB] = "/tmp/movieA.mp4"
        XCTAssertFalse(
            SilkThumbnailEngine.shouldResetActivePath(
                activeSessionPaths: &sessions,
                stoppingSessionID: sessionB,
                currentFilePath: "/tmp/movieA.mp4"
            )
        )

        // When sessionB owned the active movieB preview, stopping sessionB resets movieB cleanly.
        sessions[sessionB] = "/tmp/movieB.mp4"
        XCTAssertTrue(
            SilkThumbnailEngine.shouldResetActivePath(
                activeSessionPaths: &sessions,
                stoppingSessionID: sessionB,
                currentFilePath: "/tmp/movieB.mp4"
            )
        )

        // Stopping the final active session resets everything.
        XCTAssertTrue(
            SilkThumbnailEngine.shouldResetActivePath(
                activeSessionPaths: &sessions,
                stoppingSessionID: sessionA,
                currentFilePath: "/tmp/movieA.mp4"
            )
        )
        XCTAssertTrue(sessions.isEmpty)

        // 2. Verify instance API end-to-end when running under Mock or authorized bundle ID
        let bundleID = Bundle.main.bundleIdentifier
        if ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
            || bundleID == nil
            || bundleID == "com.silkplayer.SilkPlayer"
            || bundleID == "org.silkplayer.SilkPlayer" {
            let engine = SilkThumbnailEngine()
            engine.prepare(for: "/tmp/movieA.mp4", sessionID: sessionA)
            engine.prepare(for: "/tmp/movieB.mp4", sessionID: sessionB)
            engine.prepare(for: "/tmp/movieA.mp4", sessionID: sessionA)
            engine.reset(forSession: sessionB)
            XCTAssertEqual(engine.currentFilePath, "/tmp/movieA.mp4")
            engine.reset(forSession: sessionA)
            XCTAssertNil(engine.currentFilePath)
        }
    }

    @MainActor
    func testRenderingPipelineLabelMatchesDecoderMode() {
        let passthroughLabel = SilkMediaFormatHelper.renderingPipelineText(
            videoDecoderMode: "AVSampleBufferDisplayLayer (DV P7 -> P8.1)"
        )
        XCTAssertTrue(passthroughLabel.contains("AVSampleBufferDisplayLayer"))

        let metalLabel = SilkMediaFormatHelper.renderingPipelineText(
            videoDecoderMode: "VideoToolbox (Zero-Copy)"
        )
        XCTAssertEqual(
            metalLabel,
            L10n.localized("silk.mediainfo.pipeline.metal", defaultValue: "Metal Hardware Direct (Zero-Copy)")
        )

        let fallbackLabel = SilkMediaFormatHelper.renderingPipelineText(videoDecoderMode: nil)
        XCTAssertEqual(fallbackLabel, metalLabel)
    }

    @MainActor
    func testUpdateServiceClearsStalePendingUpdateOnInitAndNotifiesObservation() {
        let defaults = UserDefaults.standard
        let latestKey = "SilkPlayer.Update.LatestVersion"
        let pendingKey = "SilkPlayer.Update.HasPendingUpdate"
        let prevLatest = defaults.object(forKey: latestKey)
        let prevPending = defaults.object(forKey: pendingKey)
        defer {
            if let prevLatest { defaults.set(prevLatest, forKey: latestKey) } else { defaults.removeObject(forKey: latestKey) }
            if let prevPending { defaults.set(prevPending, forKey: pendingKey) } else { defaults.removeObject(forKey: pendingKey) }
        }

        // 1. Stale pending flag with version <= currentAppVersion must self-heal to false on init
        defaults.set("0.0.1", forKey: latestKey)
        defaults.set(true, forKey: pendingKey)
        let staleService = UpdateService()
        XCTAssertFalse(staleService.hasPendingUpdate)
        XCTAssertFalse(defaults.bool(forKey: pendingKey))

        // 2. Newer remote version retains pending state and fires Observation tracking on toggle
        defaults.set("99.0.0", forKey: latestKey)
        defaults.set(true, forKey: pendingKey)
        let activeService = UpdateService()
        XCTAssertTrue(activeService.hasPendingUpdate)

        let trackedChanged = expectation(description: "Observation fired for hasPendingUpdate")
        withObservationTracking {
            _ = activeService.hasPendingUpdate
        } onChange: {
            trackedChanged.fulfill()
        }
        activeService.hasPendingUpdate = false
        wait(for: [trackedChanged], timeout: 1.0)
        XCTAssertFalse(activeService.hasPendingUpdate)
    }
}
