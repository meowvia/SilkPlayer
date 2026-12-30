import XCTest
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class M2TSStartOffsetAndSyncTests: XCTestCase {

    // MARK: - 1. Post-Seek Video-Ahead Sync Policy (Eliminates 651~963ms Resync Loops)

    func testVideoAheadWithinM2TSPostSeekLeadWaitsInsteadOfSeekLoop() {
        // Reproduces .m2ts open-GOP / pre-roll lead (diffMs = 651..963ms) right after seek
        for diff in [0.651, 0.780, 0.963, 1.200] {
            let actionImmediate = SilkPlayerEngine.evaluateVideoAheadDesyncActionForTesting(
                diffSeconds: diff,
                hasAudio: true,
                hasAudioOutputStarted: true,
                hasAudioSamples: true,
                secondsSinceSeekOrPreRoll: 0.15,
                secondsSinceLastAutoResync: 5.0,
                isLiveStream: false
            )
            XCTAssertEqual(actionImmediate, "waitForAudioCatchup", "diff=\(diff) must wait smoothly without seek thrash")

            let actionSteady = SilkPlayerEngine.evaluateVideoAheadDesyncActionForTesting(
                diffSeconds: diff,
                hasAudio: true,
                hasAudioOutputStarted: true,
                hasAudioSamples: true,
                secondsSinceSeekOrPreRoll: 10.0,
                secondsSinceLastAutoResync: 10.0,
                isLiveStream: false
            )
            XCTAssertEqual(actionSteady, "waitForAudioCatchup")
        }
    }

    func testModeratePostSeekLeadWaitsDuringGraceWindowAndResyncsOnlyOnSevereSustainedStall() {
        // Within 3.0s post-seek grace window, even 2.0s lead waits cleanly while pipeline settles
        let graceAction = SilkPlayerEngine.evaluateVideoAheadDesyncActionForTesting(
            diffSeconds: 2.0,
            hasAudio: true,
            hasAudioOutputStarted: true,
            hasAudioSamples: false,
            secondsSinceSeekOrPreRoll: 1.5,
            secondsSinceLastAutoResync: 10.0,
            isLiveStream: false
        )
        XCTAssertEqual(graceAction, "waitForAudioCatchup")

        // Outside post-seek grace and cooldown, empty audio queue with > 1.25s lead triggers recovery
        let vodResync = SilkPlayerEngine.evaluateVideoAheadDesyncActionForTesting(
            diffSeconds: 1.8,
            hasAudio: true,
            hasAudioOutputStarted: true,
            hasAudioSamples: false,
            secondsSinceSeekOrPreRoll: 5.0,
            secondsSinceLastAutoResync: 5.0,
            isLiveStream: false
        )
        XCTAssertEqual(vodResync, "seekResync")

        // Cooldown prevents repeated resync bursts within 4.0s
        let cooldownHold = SilkPlayerEngine.evaluateVideoAheadDesyncActionForTesting(
            diffSeconds: 1.8,
            hasAudio: true,
            hasAudioOutputStarted: true,
            hasAudioSamples: false,
            secondsSinceSeekOrPreRoll: 5.0,
            secondsSinceLastAutoResync: 2.0,
            isLiveStream: false
        )
        XCTAssertEqual(cooldownHold, "waitForAudioCatchup")

        // Live stream uses inline audio reanchor rather than seek
        let liveAction = SilkPlayerEngine.evaluateVideoAheadDesyncActionForTesting(
            diffSeconds: 3.0,
            hasAudio: true,
            hasAudioOutputStarted: true,
            hasAudioSamples: false,
            secondsSinceSeekOrPreRoll: 5.0,
            secondsSinceLastAutoResync: 5.0,
            isLiveStream: true
        )
        XCTAssertEqual(liveAction, "inlineAudioReanchor")
    }

    func testRemoteCushionFastPathResumesPassthroughClockWithoutAudio() {
        // Video-only remote stream on hardware passthrough (e.g. DV P8.1 over Emby/Jellyfin):
        // pendingAudioPlayAfterPreRoll is false because there is no audio track,
        // yet passthrough clock and .playing state must still resume on fast-path cushion release.
        let videoOnlyPassthrough = SilkPlayerEngine.evaluateRemoteCushionFastPathReleaseForTesting(
            pendingAudioPlayAfterPreRoll: false,
            hasAudioStream: false,
            isPassthrough: true
        )
        XCTAssertFalse(videoOnlyPassthrough.resumeAudio)
        XCTAssertTrue(videoOnlyPassthrough.resumePassthroughClock)
        XCTAssertTrue(videoOnlyPassthrough.notifyPlaying)

        // Video-only remote stream on Metal path must also transition out of .buffering.
        let videoOnlyMetal = SilkPlayerEngine.evaluateRemoteCushionFastPathReleaseForTesting(
            pendingAudioPlayAfterPreRoll: false,
            hasAudioStream: false,
            isPassthrough: false
        )
        XCTAssertFalse(videoOnlyMetal.resumeAudio)
        XCTAssertFalse(videoOnlyMetal.resumePassthroughClock)
        XCTAssertTrue(videoOnlyMetal.notifyPlaying)

        // Audio+video remote stream on hardware passthrough resumes audio, passthrough clock, and .playing.
        let avPassthrough = SilkPlayerEngine.evaluateRemoteCushionFastPathReleaseForTesting(
            pendingAudioPlayAfterPreRoll: true,
            hasAudioStream: true,
            isPassthrough: true
        )
        XCTAssertTrue(avPassthrough.resumeAudio)
        XCTAssertTrue(avPassthrough.resumePassthroughClock)
        XCTAssertTrue(avPassthrough.notifyPlaying)
    }

    // MARK: - 2. PlayerCore VOD Time Clamping Guard

    func testPlayerCoreClampsOutOfBoundsVODTimeBeforeReporting() {
        let core = PlayerCore()
        core.isLiveStream = false
        let layer = SilkPlayerLayer(options: SilkPlayerOptions(), delegate: nil)

        var reportedProgress: (time: Double, total: Double)?
        core.onProgressUpdate = { _, cur, tot in
            reportedProgress = (cur, tot)
        }

        // Simulate raw un-normalized timestamp (e.g. 19.5s on an 8.43s .m2ts) or negative pre-roll
        core.player(layer: layer, currentTime: 19.50, totalTime: 8.43)
        XCTAssertEqual(core.currentTime, 8.43, accuracy: 0.001)
        XCTAssertEqual(reportedProgress?.time ?? -1, 8.43, accuracy: 0.001)

        core.player(layer: layer, currentTime: -0.25, totalTime: 8.43)
        XCTAssertEqual(core.currentTime, 0.0, accuracy: 0.001)
        XCTAssertEqual(reportedProgress?.time ?? -1, 0.0, accuracy: 0.001)

        core.stop()
    }

    // MARK: - 3. Real .m2ts StartTimeOffset Demux & Decode Normalization

    func testSyntheticM2TSStartTimeOffsetNormalizesTimelineAndSeek() throws {
        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true" else { return }
        let ffmpegPath = "/opt/homebrew/bin/ffmpeg"
        guard FileManager.default.isExecutableFile(atPath: ffmpegPath) else { return }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("silk_m2ts_offset_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let m2tsURL = tmpDir.appendingPathComponent("00002.m2ts")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: ffmpegPath)
        proc.arguments = [
            "-y",
            "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=24:duration=5",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=5",
            "-c:v", "libx264", "-g", "24", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "96k",
            "-output_ts_offset", "11.650667",
            "-f", "mpegts",
            m2tsURL.path
        ]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            XCTFail("ffmpeg failed to generate synthetic m2ts (status=\(proc.terminationStatus))")
            return
        }

        let probe = SilkPlayerEngine.probeLocalDemuxNormalizationForTesting(url: m2tsURL, seekSeconds: 2.0)
        XCTAssertTrue(probe.opened)
        XCTAssertFalse(probe.isLiveStream)
        XCTAssertGreaterThan(probe.startTimeOffset, 10.0)
        XCTAssertEqual(probe.duration, 5.0, accuracy: 0.6)

        if let firstV = probe.firstVideoPacketPts {
            XCTAssertGreaterThanOrEqual(firstV, -0.25)
            XCTAssertLessThan(firstV, 1.0, "Normalized first video packet PTS must not include +11.65s offset")
        } else {
            XCTFail("Expected first video packet PTS")
        }

        if let firstA = probe.firstAudioPacketPts {
            XCTAssertGreaterThanOrEqual(firstA, -0.25)
            XCTAssertLessThan(firstA, 1.0, "Normalized first audio packet PTS must not include +11.65s offset")
        } else {
            XCTFail("Expected first audio packet PTS")
        }

        if let postSeekV = probe.postSeekVideoPacketPts {
            XCTAssertLessThan(postSeekV, 3.5, "Seek to 2.0s must land near normalized 0..2.5s, not 11.65s+")
        } else {
            XCTFail("Expected post-seek video packet PTS")
        }

        if let decodedZero = probe.decodedFramePtsAfterSeekZero {
            XCTAssertGreaterThanOrEqual(decodedZero, -0.25)
            XCTAssertLessThan(decodedZero, 0.5, "Decoded frame PTS after seek(0) must align to 0s")
        } else {
            XCTFail("Expected decoded video frame PTS after seek(0)")
        }
    }

    func testSampleBluRayM2TSNormalizesWhenPresentOnDisk() {
        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true" else { return }
        let sampleURL = URL(fileURLWithPath: "/Volumes/HDD2T/影音娱乐/TEST/00002.m2ts")
        guard FileManager.default.isReadableFile(atPath: sampleURL.path) else { return }

        let probe = SilkPlayerEngine.probeLocalDemuxNormalizationForTesting(url: sampleURL, seekSeconds: 3.0)
        XCTAssertTrue(probe.opened)
        XCTAssertFalse(probe.isLiveStream)
        XCTAssertGreaterThan(probe.startTimeOffset, 10.0)
        XCTAssertGreaterThan(probe.duration, 5.0)
        if let firstV = probe.firstVideoPacketPts {
            XCTAssertLessThan(firstV, 1.5)
        }
        if let postSeekV = probe.postSeekVideoPacketPts {
            XCTAssertLessThan(postSeekV, probe.duration + 0.5)
        }
        if let decodedZero = probe.decodedFramePtsAfterSeekZero {
            XCTAssertLessThan(decodedZero, 1.5)
        }
    }
}
