import XCTest
import AppKit
import SilkCoreKit
@testable import SilkPlayer

final class CinemaEmblemAndSubtitlePositionTests: XCTestCase {

    // MARK: - 1. Detail Badge Parsing & Ordering
    func testParseDetailBadgesCoversAllTiersAndSeparatesTail() {
        let input = [
            "MKV",
            "HEVC",
            "4K UHD",
            "Dolby Vision",
            "Dolby Atmos",
            "42.3 GB",
            "1080p",
            "720p",
            "HDR10+",
            "HLG",
            "DTS:X",
            "TrueHD",
            "FLAC",
            "DSD64",
            "AV1"
        ]

        let result = SilkCinemaBadgeParser.parseDetailBadges(input)

        XCTAssertEqual(result.tailMetadata, ["MKV", "42.3 GB"])
        XCTAssertEqual(
            result.emblems.first,
            .resolution(primary: "4K", upper: "ULTRA", lower: "HD")
        )
        XCTAssertTrue(result.emblems.contains(.resolution(primary: "1080p", upper: "FULL", lower: "HD")))
        XCTAssertTrue(result.emblems.contains(.resolution(primary: "720p", upper: "HD", lower: nil)))
        XCTAssertTrue(result.emblems.contains(.dynamicVision(subtitle: "DYNAMIC", title: "VISION", isActive: true)))
        XCTAssertTrue(result.emblems.contains(.hdr(label: "HDR", tierText: "10", hasPlus: true)))
        XCTAssertTrue(result.emblems.contains(.hdr(label: "HLG", tierText: nil, hasPlus: false)))
        XCTAssertTrue(result.emblems.contains(.spatialAudio(title: "ATMOS", subtitle: "SPATIAL AUDIO", isActive: true)))
        XCTAssertTrue(result.emblems.contains(.spatialAudio(title: "DTS:X", subtitle: "IMMERSIVE", isActive: true)))
        XCTAssertTrue(result.emblems.contains(.losslessAudio(codec: "TRUEHD", subtitle: "MASTER AUDIO")))
        XCTAssertTrue(result.emblems.contains(.losslessAudio(codec: "FLAC", subtitle: "LOSSLESS")))
        XCTAssertTrue(result.emblems.contains(.losslessAudio(codec: "DSD64", subtitle: "LOSSLESS")))
        XCTAssertTrue(result.emblems.contains(.technicalTag("HEVC")))
        XCTAssertTrue(result.emblems.contains(.technicalTag("AV1")))
    }

    // MARK: - 2. Playback Ceremony Emblems
    func testBuildMacPlaybackCeremonyEmblemsCropped4KDVP7Atmos() {
        let telemetry = SilkMediaTelemetrySnapshot(
            videoCodecDescription: "HEVC Main 10",
            videoDecoderMode: "AVSampleBufferDisplayLayer (DV P7 -> P8.1)",
            isHardwareDecoding: true,
            colorDynamicRange: "Dolby Vision P7 -> P8.1",
            audioCodecDescription: "TrueHD Atmos 7.1",
            audioChannelLayout: "7.1"
        )

        let emblems = SilkCinemaBadgeParser.buildMacPlaybackCeremonyEmblems(
            videoWidth: 3832,
            videoHeight: 1600,
            isDolbyVision: true,
            isHDRContent: true,
            hdrFormatString: "Dolby Vision P7 -> P8.1",
            isHardwareDynamicVisionActive: true,
            isSpatialAudioEnabled: true,
            isLiveStream: false,
            isAudioOnly: false,
            videoCodec: "hevc",
            activeAudioCodec: "truehd",
            telemetry: telemetry
        )

        XCTAssertLessThanOrEqual(emblems.count, 3)
        XCTAssertEqual(emblems[0], .resolution(primary: "4K", upper: "ULTRA", lower: "HD"))
        XCTAssertEqual(emblems[1], .dynamicVision(subtitle: "P7→8.1", title: "VISION", isActive: true))
        XCTAssertEqual(emblems[2], .spatialAudio(title: "ATMOS", subtitle: "SPATIAL AUDIO", isActive: true))
    }

    func testBuildMacPlaybackCeremonyEmblemsAudioOnlyFLAC() {
        let telemetry = SilkMediaTelemetrySnapshot(
            audioCodecDescription: "FLAC",
            audioSampleFormat: "s32",
            audioSampleRateHz: 96_000
        )

        let emblems = SilkCinemaBadgeParser.buildMacPlaybackCeremonyEmblems(
            videoWidth: 0,
            videoHeight: 0,
            isDolbyVision: false,
            isHDRContent: false,
            hdrFormatString: "",
            isHardwareDynamicVisionActive: false,
            isSpatialAudioEnabled: false,
            isLiveStream: false,
            isAudioOnly: true,
            videoCodec: "",
            activeAudioCodec: "flac",
            telemetry: telemetry
        )

        XCTAssertEqual(emblems, [.losslessAudio(codec: "FLAC", subtitle: "24-BIT / 96 kHz")])
    }

    func testBuildMacPlaybackCeremonyEmblemsLiveStream() {
        let telemetry = SilkMediaTelemetrySnapshot(videoExactFps: 50.0)

        let emblems = SilkCinemaBadgeParser.buildMacPlaybackCeremonyEmblems(
            videoWidth: 1920,
            videoHeight: 1080,
            isDolbyVision: false,
            isHDRContent: false,
            hdrFormatString: "",
            isHardwareDynamicVisionActive: false,
            isSpatialAudioEnabled: false,
            isLiveStream: true,
            isAudioOnly: false,
            videoCodec: "h264",
            activeAudioCodec: "aac",
            telemetry: telemetry
        )

        XCTAssertEqual(emblems, [.liveBroadcast(fpsText: "50FPS")])
    }

    // MARK: - 3. Subtitle Vertical Position Math (Text & Bitmap)
    @MainActor
    func testResolvedBottomTextPaddingAndHUDAvoidance() {
        let defaultPad = SubtitleOverlayView.resolvedBottomTextPadding(
            viewH: 900,
            videoBottomMargin: 120,
            verticalOffset: 0.0,
            isHUDVisible: false,
            isAdjustingPosition: false
        )
        XCTAssertEqual(defaultPad, 138.0, accuracy: 0.01)

        let fullyLowered = SubtitleOverlayView.resolvedBottomTextPadding(
            viewH: 900,
            videoBottomMargin: 120,
            verticalOffset: -1.0,
            isHUDVisible: false,
            isAdjustingPosition: false
        )
        XCTAssertEqual(fullyLowered, 8.0, accuracy: 0.01)

        let raisedWithHUD = SubtitleOverlayView.resolvedBottomTextPadding(
            viewH: 900,
            videoBottomMargin: 0,
            verticalOffset: -1.0,
            isHUDVisible: true,
            isAdjustingPosition: false
        )
        XCTAssertGreaterThanOrEqual(raisedWithHUD, 92.0)

        let previewWhileDragging = SubtitleOverlayView.resolvedBottomTextPadding(
            viewH: 900,
            videoBottomMargin: 120,
            verticalOffset: -1.0,
            isHUDVisible: true,
            isAdjustingPosition: true
        )
        XCTAssertEqual(previewWhileDragging, 8.0, accuracy: 0.01)

        let flushVideoDefault = SubtitleOverlayView.resolvedBottomTextPadding(
            viewH: 900,
            videoBottomMargin: 0,
            verticalOffset: 0.0,
            isHUDVisible: false,
            isAdjustingPosition: false
        )
        let flushVideoLowered = SubtitleOverlayView.resolvedBottomTextPadding(
            viewH: 900,
            videoBottomMargin: 0,
            verticalOffset: -1.0,
            isHUDVisible: false,
            isAdjustingPosition: false
        )
        XCTAssertEqual(flushVideoDefault, 26.0, accuracy: 0.01)
        XCTAssertEqual(flushVideoLowered, 8.0, accuracy: 0.01)
    }

    @MainActor
    func testResolveBitmapFramesMovesCroppedWidescreenSubRectIntoBlackBar() {
        let img = NSImage(size: NSSize(width: 400, height: 60))
        let part = SubtitlePart(
            image: img,
            origin: CGPoint(x: 760, y: 820)
        )

        // 16:9 viewport (1920x1080) hosting a 2.40:1 cropped movie (renderedH=800, originY=140, bottom margin=140)
        let defaultFrames = SubtitleOverlayView.resolveBitmapFrames(
            bitmapParts: [part],
            videoW: 3840,
            videoH: 1600,
            renderedW: 1920,
            renderedH: 800,
            originX: 0,
            originY: 140,
            viewW: 1920,
            viewH: 1080,
            subtitleScale: 1.0,
            isHUDVisible: false,
            isFullscreen: true,
            subtitleVerticalOffset: 0.0,
            isAdjustingSubtitlePosition: false
        )

        let loweredFrames = SubtitleOverlayView.resolveBitmapFrames(
            bitmapParts: [part],
            videoW: 3840,
            videoH: 1600,
            renderedW: 1920,
            renderedH: 800,
            originX: 0,
            originY: 140,
            viewW: 1920,
            viewH: 1080,
            subtitleScale: 1.0,
            isHUDVisible: false,
            isFullscreen: true,
            subtitleVerticalOffset: -1.0,
            isAdjustingSubtitlePosition: false
        )

        let hudAvoidFrames = SubtitleOverlayView.resolveBitmapFrames(
            bitmapParts: [part],
            videoW: 3840,
            videoH: 1600,
            renderedW: 1920,
            renderedH: 800,
            originX: 0,
            originY: 140,
            viewW: 1920,
            viewH: 1080,
            subtitleScale: 1.0,
            isHUDVisible: true,
            isFullscreen: true,
            subtitleVerticalOffset: -1.0,
            isAdjustingSubtitlePosition: false
        )

        XCTAssertEqual(defaultFrames.count, 1)
        XCTAssertEqual(loweredFrames.count, 1)
        XCTAssertEqual(hudAvoidFrames.count, 1)

        XCTAssertGreaterThan(loweredFrames[0].frame.maxY, defaultFrames[0].frame.maxY)
        XCTAssertGreaterThan(loweredFrames[0].frame.maxY, 940.0) // Entered bottom black bar (below y=940)
        XCTAssertLessThanOrEqual(loweredFrames[0].frame.maxY, 1072.0) // Above safe 8pt bottom floor
        XCTAssertLessThanOrEqual(hudAvoidFrames[0].frame.maxY, 986.0) // Clears 94pt HUD floor
    }

    @MainActor
    func testResolveBitmapFramesFlush16x9SubRectAndCase3ContinuousNegativeRange() {
        let img = NSImage(size: NSSize(width: 400, height: 60))

        // Case 2: Flush 16:9 sub-rect (origin y=920, bottom y=980 in 1080p viewport) can move down toward 1072.
        let subPart = SubtitlePart(image: img, origin: CGPoint(x: 760, y: 920))
        let subDefault = SubtitleOverlayView.resolveBitmapFrames(
            bitmapParts: [subPart],
            videoW: 1920,
            videoH: 1080,
            renderedW: 1920,
            renderedH: 1080,
            originX: 0,
            originY: 0,
            viewW: 1920,
            viewH: 1080,
            subtitleScale: 1.0,
            isHUDVisible: false,
            isFullscreen: true,
            subtitleVerticalOffset: 0.0,
            isAdjustingSubtitlePosition: false
        )
        let subHalfDown = SubtitleOverlayView.resolveBitmapFrames(
            bitmapParts: [subPart],
            videoW: 1920,
            videoH: 1080,
            renderedW: 1920,
            renderedH: 1080,
            originX: 0,
            originY: 0,
            viewW: 1920,
            viewH: 1080,
            subtitleScale: 1.0,
            isHUDVisible: false,
            isFullscreen: true,
            subtitleVerticalOffset: -0.5,
            isAdjustingSubtitlePosition: false
        )
        let subFullDown = SubtitleOverlayView.resolveBitmapFrames(
            bitmapParts: [subPart],
            videoW: 1920,
            videoH: 1080,
            renderedW: 1920,
            renderedH: 1080,
            originX: 0,
            originY: 0,
            viewW: 1920,
            viewH: 1080,
            subtitleScale: 1.0,
            isHUDVisible: false,
            isFullscreen: true,
            subtitleVerticalOffset: -1.0,
            isAdjustingSubtitlePosition: false
        )
        XCTAssertGreaterThan(subHalfDown[0].frame.maxY, subDefault[0].frame.maxY)
        XCTAssertGreaterThan(subFullDown[0].frame.maxY, subHalfDown[0].frame.maxY)
        XCTAssertEqual(subFullDown[0].frame.maxY, 1072.0, accuracy: 0.5)

        // Case 3: Cropped widescreen bitmap with origin == .zero interpolates smoothly across negative offsets.
        let cropPart = SubtitlePart(image: img, origin: .zero)
        let offsets: [Double] = [0.0, -0.05, -0.5, -1.0]
        let maxYs = offsets.map { offset -> CGFloat in
            SubtitleOverlayView.resolveBitmapFrames(
                bitmapParts: [cropPart],
                videoW: 3840,
                videoH: 1600,
                renderedW: 1920,
                renderedH: 800,
                originX: 0,
                originY: 140,
                viewW: 1920,
                viewH: 1080,
                subtitleScale: 1.0,
                isHUDVisible: false,
                isFullscreen: true,
                subtitleVerticalOffset: offset,
                isAdjustingSubtitlePosition: false
            )[0].frame.maxY
        }
        XCTAssertEqual(maxYs[0], 922.0, accuracy: 0.5)
        XCTAssertLessThan(maxYs[1] - maxYs[0], 15.0) // No sudden jump at -0.05
        XCTAssertGreaterThan(maxYs[2], maxYs[1])
        XCTAssertGreaterThan(maxYs[3], maxYs[2])
        XCTAssertEqual(maxYs[3], 1072.0, accuracy: 0.5)
    }

    // MARK: - 3.5 Soft Subtitle Line-Ending Normalization & Deduplication
    func testCleanSubtitleTextNormalizesCRLFAndCR() {
        let crlfOnly = SilkSubtitleParser.cleanSubtitleText("Hello\r\nWorld")
        XCTAssertEqual(crlfOnly, "Hello\nWorld")
        let cleaned = SilkSubtitleParser.cleanSubtitleText("<i>第一行</i>\r\n{\\an2}第二行\r第三行")
        XCTAssertEqual(cleaned, "第一行\n第二行\n第三行")
    }

    func testMergeIncomingCueDeduplicatesNormalizedMultilineTextAndMergesRange() {
        var cues: [SubtitleCue] = []
        let crlfCue = SubtitleCue(startTime: 10.0, endTime: 12.0, text: "Hello\r\nWorld", position: TextPosition(verticalAlign: .bottom))
        let lfNearStart = SubtitleCue(startTime: 10.15, endTime: 12.5, text: "Hello\nWorld", position: TextPosition(verticalAlign: .bottom))
        let lfOverlapLater = SubtitleCue(startTime: 10.6, endTime: 13.0, text: "Hello\nWorld", position: TextPosition(verticalAlign: .bottom))
        let lfDistinctLater = SubtitleCue(startTime: 13.4, endTime: 15.0, text: "Hello\nWorld", position: TextPosition(verticalAlign: .bottom))
        let topAligned = SubtitleCue(startTime: 10.0, endTime: 12.0, text: "Hello\nWorld", position: TextPosition(verticalAlign: .top))

        XCTAssertTrue(SilkSubtitleModel.mergeIncomingCue(crlfCue, into: &cues))
        XCTAssertEqual(cues.count, 1)

        // Same normalized text within 0.25s start delta merges interval instead of duplicating.
        XCTAssertTrue(SilkSubtitleModel.mergeIncomingCue(lfNearStart, into: &cues))
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues[0].startTime, 10.0, accuracy: 0.0001)
        XCTAssertEqual(cues[0].endTime, 12.5, accuracy: 0.0001)

        // Identical cue already covered returns false.
        XCTAssertFalse(SilkSubtitleModel.mergeIncomingCue(crlfCue, into: &cues))

        // Overlapping cue with start delta > 0.25s still merges interval.
        XCTAssertTrue(SilkSubtitleModel.mergeIncomingCue(lfOverlapLater, into: &cues))
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues[0].endTime, 13.0, accuracy: 0.0001)

        // Non-overlapping later repeat remains a separate cue.
        XCTAssertTrue(SilkSubtitleModel.mergeIncomingCue(lfDistinctLater, into: &cues))
        XCTAssertEqual(cues.count, 2)

        // Different vertical alignment remains a separate cue.
        XCTAssertTrue(SilkSubtitleModel.mergeIncomingCue(topAligned, into: &cues))
        XCTAssertEqual(cues.count, 3)
    }

    @MainActor
    func testSubtitleModelDeduplicatesDuplicateActiveTextCues() {
        let model = SilkSubtitleModel()
        let info = SubtitleInfo(
            subtitleID: "1",
            name: "English",
            languageCode: "eng",
            isExternal: false,
            cues: [
                SubtitleCue(startTime: 5.0, endTime: 8.0, text: "Line 1\r\nLine 2", position: TextPosition(verticalAlign: .bottom)),
                SubtitleCue(startTime: 5.1, endTime: 8.1, text: "Line 1\nLine 2", position: TextPosition(verticalAlign: .bottom)),
                SubtitleCue(startTime: 5.0, endTime: 8.0, text: "Line 1\nLine 2", position: TextPosition(verticalAlign: .top))
            ]
        )
        model.addSubtitle(info: info)
        model.selectedSubtitleInfo = info

        let activeParts = model.subtitle(currentTime: 6.0)
        XCTAssertEqual(activeParts.count, 2)
        XCTAssertEqual(activeParts.filter { $0.textPosition?.verticalAlign == .bottom }.count, 1)
        XCTAssertEqual(activeParts.filter { $0.textPosition?.verticalAlign == .top }.count, 1)
    }

    // MARK: - 4. MediaFilenameSanitizer Real Library Regression Cases
    func testMediaFilenameSanitizerRealLibraryCases() {
        let exactCases: [(raw: String, expectedHeader: String)] = [
            ("All Quiet on the Western Front 2022 2160p HDR Netflix WEBRip DD+ Atmos 5.1 x265-TrollUHD.mkv", "All Quiet on the Western Front"),
            ("Wednesday.S02E01.2022.2160p.NF.WEB-DL.DDP5.1.Atmos.HDR.AV1-ColorTV.mkv", "Wednesday · S02E01"),
            ("Trigger.S01E01.2025.2160p.NF.WEB-DL.DDP5.1.Atmos.HDR.H.265-ColorTV.mkv", "Trigger · S01E01"),
            ("Detective.Hole.S01E01.36.Seconds.2160p.NF.WEB-DL.DDP.5.1.Atmos.H.265-BlackTV.mkv", "Detective Hole · S01E01 · 36 Seconds"),
            ("Stranger.Things.S02E01.2017.NF.WEB-DL.2160p.HEVC.HDR.DDP-Xiaomi.mkv", "Stranger Things · S02E01"),
            ("Fargo.S01E01.The.Crocodiles.Dilemma.1080p.AMZN.WEB-DL.DDP.5.1.H.264-BlackTV.mkv", "Fargo · S01E01 · The Crocodiles Dilemma"),
            ("Lock.Stock.and.Two.Smoking.Barrels.1998.1080p.AMZN.WEB-DL.DDP5.1.H264-MOMOWEB.mkv", "Lock Stock and Two Smoking Barrels"),
            ("Macbeth.2015.Bluray.1080p.DTS-HDMA5.1.x265.10bit-DreamHD.mkv", "Macbeth"),
            ("Titanic.1997.2160p.HQ.WEB-DL.H265.DDP5.1.2Audio-DreamHD.mkv", "Titanic"),
            ("Decision.to.Leave.2022.KOREAN.2160p.WEB-DL.x265.10bit.HDR.DTS-HD.MA.TrueHD.7.1.Atmos-NOGRP.mkv", "Decision to Leave"),
            ("Sinners.2025.2160p.MAX.WEB-DL.DDP5.1.Atmos.H.265-PandaQT.mkv", "Sinners"),
            ("Two.Thumbs.Up.2015.1080p.MyTVS.WEB-DL.H265.AAC-TAGWEB.mkv", "Two Thumbs Up"),
            ("Furiosa.A.Mad.Max.Saga.2024.4K.HDR.DV.2160p.WEBDL Ita Eng x265-NAHOM.mkv", "Furiosa A Mad Max Saga"),
            ("送院途中.1080p.BD粤语中字.mp4", "送院途中"),
            ("奥德赛.1080p.BD修正中英双字.mp4", "奥德赛"),
            ("我的世界大电影.1080p.国粤英三语.BD中英双字.mp4", "我的世界大电影"),
            ("哈尔滨韩语中字.mp4", "哈尔滨"),
            ("LAST MAN -初恋-.1080p.BD中字.mp4", "LAST MAN -初恋"),
            ("泰坦尼克号-白星加长版.mp4", "泰坦尼克号-白星加长版"),
            ("Blade Runner 2049.mkv", "Blade Runner 2049")
        ]

        for entry in exactCases {
            let result = MediaFilenameSanitizer.sanitize(entry.raw)
            XCTAssertEqual(result.headerTitle, entry.expectedHeader, "Failed for raw: \(entry.raw)")
        }

        let redSparrow = MediaFilenameSanitizer.sanitize("红雀.Red.Sparrow.2018.2160p.DSNP.WEB-DL.DDP5.1.Atmos.H265.HDR.DV-ParkHD.mkv")
        XCTAssertEqual(redSparrow.cleanTitle, "红雀 Red Sparrow")

        let pufferfish = MediaFilenameSanitizer.sanitize("HDR Pufferfish.m2ts")
        XCTAssertFalse(pufferfish.headerTitle.isEmpty)
        XCTAssertTrue(pufferfish.headerTitle.contains("Pufferfish"))
    }
}
