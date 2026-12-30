import XCTest
import Foundation
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Darwin
import SilkCoreKit
@testable import SilkPlayer

final class VideoPosterFallbackTests: XCTestCase {

    private var tempDirectories: [URL] = []

    override func tearDown() async throws {
        for dir in tempDirectories {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirectories.removeAll()
    }

    private func makeTempDir() throws -> URL {
        let raw = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkPosterFallbackTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
        let dir = raw.standardizedFileURL.resolvingSymlinksInPath()
        tempDirectories.append(dir)
        return dir
    }

    private var isCIMockEnvironment: Bool {
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    }

    private func makeSolidImage(width: Int, height: Int, gray: UInt8) -> CGImage {
        let pixels = [UInt8](repeating: gray, count: width * height)
        let space = CGColorSpaceCreateDeviceGray()
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }

    private func makeSceneImage(
        width: Int,
        height: Int,
        letterboxRatio: Double = 0.0
    ) -> CGImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let barRows = Int((Double(height) * letterboxRatio).rounded())
        for y in 0..<height {
            let inBar = (y < barRows) || (y >= height - barRows)
            for x in 0..<width {
                let idx = (y * width + x) * 4
                if inBar {
                    pixels[idx] = 2
                    pixels[idx + 1] = 2
                    pixels[idx + 2] = 2
                    pixels[idx + 3] = 255
                    continue
                }
                let light = ((x / 8) + (y / 8)) % 2 == 0
                pixels[idx] = light ? 225 : 38
                pixels[idx + 1] = light ? 170 : 60
                pixels[idx + 2] = light ? 90 : 185
                pixels[idx + 3] = 255
            }
        }
        let space = CGColorSpaceCreateDeviceRGB()
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }

    // MARK: - 1. Eligibility & Scan-Time Non-Blocking Invariant

    func testFallbackSourceEligibilityExcludesAudio() {
        let movie = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "/tmp/movie.mkv",
            fileName: "movie.mkv",
            title: "Movie",
            kind: .movie,
            durationSeconds: 5400,
            fileSizeBytes: 1_024_000,
            modifiedTimestamp: 1_700_000_000
        )
        let episode = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "/tmp/ep01.mkv",
            fileName: "ep01.mkv",
            title: "S01E01",
            kind: .seriesEpisode,
            seriesName: "Show",
            seasonNumber: 1,
            episodeNumber: 1
        )
        let audio = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "/tmp/track.flac",
            fileName: "track.flac",
            title: "Track",
            kind: .audio
        )

        XCTAssertNotNil(SilkVideoPosterFallbackSource(record: movie))
        XCTAssertNotNil(SilkVideoPosterFallbackSource(record: episode))
        XCTAssertNil(SilkVideoPosterFallbackSource(record: audio))
        XCTAssertNil(movie.effectivePosterSource)
    }

    @MainActor
    func testScanPhaseDoesNotTriggerVideoFrameExtraction() async throws {
        guard !isCIMockEnvironment else { return }

        let root = try makeTempDir()
        let dbURL = root.appendingPathComponent("scan_only.sqlite")
        let mediaRoot = root.appendingPathComponent("Media", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaRoot, withIntermediateDirectories: true)

        let mkv = mediaRoot.appendingPathComponent("UnscrapedClip.2024.1080p.mkv")
        try Data(repeating: 0x1A, count: 4096).write(to: mkv)

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        let source = await engine.addLocalSource(url: mediaRoot, displayName: "NoPoster")
        XCTAssertNotNil(source)
        XCTAssertEqual(engine.items.count, 1)

        let item = try XCTUnwrap(engine.items.first)
        XCTAssertNil(item.posterPath)
        XCTAssertNil(item.posterUrl)
        XCTAssertNil(item.effectivePosterSource)

        let fallbackSource = try XCTUnwrap(SilkVideoPosterFallbackSource(record: item))
        let expectedCacheFile = SilkVideoPosterFallbackService.shared.cachedFileURL(for: fallbackSource)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: expectedCacheFile.path),
            "Library scan must never synchronously pre-extract fallback video posters"
        )
    }

    // MARK: - 2. Black Intro Evaluator, Letterbox Crop, Planner & 2:3 Aspect-Fill Math

    func testFrameQualityEvaluatorRejectsBlackAndFlatFrames() {
        let black = makeSolidImage(width: 160, height: 90, gray: 0)
        let nearBlack = makeSolidImage(width: 160, height: 90, gray: 8)
        let flatWhite = makeSolidImage(width: 160, height: 90, gray: 252)
        let scene = makeSceneImage(width: 320, height: 180)

        let blackMetrics = SilkVideoFrameQualityEvaluator.evaluate(black)
        let nearBlackMetrics = SilkVideoFrameQualityEvaluator.evaluate(nearBlack)
        let flatWhiteMetrics = SilkVideoFrameQualityEvaluator.evaluate(flatWhite)
        let sceneMetrics = SilkVideoFrameQualityEvaluator.evaluate(scene)

        XCTAssertTrue(blackMetrics.isBlackOrFlat)
        XCTAssertTrue(nearBlackMetrics.isBlackOrFlat)
        XCTAssertTrue(flatWhiteMetrics.isBlackOrFlat)
        XCTAssertFalse(sceneMetrics.isBlackOrFlat)
        XCTAssertGreaterThan(sceneMetrics.qualityScore, blackMetrics.qualityScore)
    }

    func testSymmetricLetterboxCropRemovesTopAndBottomBlackBars() {
        guard !isCIMockEnvironment else { return }

        let letterboxed = makeSceneImage(width: 320, height: 180, letterboxRatio: 0.14)
        let (topRatio, bottomRatio) = SilkVideoFrameQualityEvaluator.detectSymmetricLetterboxCrop(for: letterboxed)
        XCTAssertGreaterThan(topRatio, 0.10)
        XCTAssertGreaterThan(bottomRatio, 0.10)

        let cropped = SilkVideoFrameQualityEvaluator.cropSymmetricLetterboxIfNeeded(letterboxed)
        XCTAssertEqual(cropped.width, 320)
        XCTAssertLessThan(cropped.height, 150)
        XCTAssertGreaterThan(cropped.height, 110)
    }

    func testCandidateTimestampsAnd2By3AspectFillGeometry() {
        let shortCandidates = SilkVideoPosterFallbackPlanner.candidateTimestamps(duration: 8.0)
        XCTAssertFalse(shortCandidates.isEmpty)
        XCTAssertTrue(shortCandidates.allSatisfy { $0 >= 0.0 && $0 <= 7.85 })
        XCTAssertGreaterThan(shortCandidates[0], 1.0)

        let movieCandidates = SilkVideoPosterFallbackPlanner.candidateTimestamps(duration: 7200.0)
        XCTAssertGreaterThanOrEqual(movieCandidates.count, 3)
        XCTAssertGreaterThan(movieCandidates[0], 10.0)
        XCTAssertTrue(movieCandidates.allSatisfy { $0 >= 0.0 && $0 <= 7199.85 })

        // 16:9 landscape into 2:3 vertical poster card crops width uniformly without distorting height
        let cropLandscape = SilkVideoPosterFallbackPlanner.aspectFillNormalizedCropRect(
            imageSize: CGSize(width: 1920, height: 1080),
            targetAspectRatio: 2.0 / 3.0
        )
        XCTAssertEqual(cropLandscape.height, 1.0, accuracy: 0.0001)
        XCTAssertEqual(cropLandscape.width, 0.375, accuracy: 0.0001)
        XCTAssertEqual(cropLandscape.origin.x, 0.3125, accuracy: 0.0001)
        let croppedPixelAspect = (1920.0 * cropLandscape.width) / (1080.0 * cropLandscape.height)
        XCTAssertEqual(croppedPixelAspect, 2.0 / 3.0, accuracy: 0.0001)

        // Portrait 9:16 into 2:3 crops height uniformly
        let cropPortrait = SilkVideoPosterFallbackPlanner.aspectFillNormalizedCropRect(
            imageSize: CGSize(width: 1080, height: 1920),
            targetAspectRatio: 2.0 / 3.0
        )
        XCTAssertEqual(cropPortrait.width, 1.0, accuracy: 0.0001)
        XCTAssertLessThan(cropPortrait.height, 1.0)

        // Retina decode dimension scaling preserves vertical resolution for landscape fallback inside 2:3 slot
        let effectiveMax = SilkVideoPosterFallbackPlanner.effectiveThumbnailMaxPixelSize(
            imagePixelSize: CGSize(width: 960, height: 540),
            targetMaxDimension: 540,
            containerAspectRatio: 2.0 / 3.0
        )
        XCTAssertEqual(effectiveMax, 960)
    }

    // MARK: - 3. Disk Cache Persistence, Invalidation & <= 2 Concurrency Limiter

    func testDiskCacheReuseAndInvalidationOnMetadataOrFileChange() async throws {
        let dir = try makeTempDir()
        let cacheDir = dir.appendingPathComponent("Cache", isDirectory: true)
        let videoFile = dir.appendingPathComponent("sample.mkv")
        try Data("v1-bytes".utf8).write(to: videoFile)

        let extractCalls = LockedIntCounter()
        let sampleScene = makeSceneImage(width: 320, height: 180)

        let service = SilkVideoPosterFallbackService(
            cacheDirectory: cacheDir,
            maxConcurrentExtractions: 2,
            negativeCooldownSeconds: 1.0,
            urlAndOptionsResolver: { src in
                (URL(fileURLWithPath: src.path), SilkStreamOpenOptions())
            },
            frameExtractor: { _, _, _, _, _ in
                extractCalls.increment()
                return (sampleScene, 12.0)
            }
        )

        var source = SilkVideoPosterFallbackSource(
            sourceId: "s1",
            path: videoFile.path,
            modifiedTimestamp: 1000.0,
            fileSizeBytes: 8,
            durationSeconds: 30.0
        )

        // 1. Cold miss extracts and writes image + manifest
        let firstURL = await service.resolveFallbackPosterFileURL(for: source)
        XCTAssertNotNil(firstURL)
        XCTAssertEqual(extractCalls.value, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: service.manifestFileURL(for: source).path))

        // 2. Warm hit reuses disk cache without calling extractor
        let secondURL = await service.resolveFallbackPosterFileURL(for: source)
        XCTAssertEqual(secondURL, firstURL)
        XCTAssertEqual(extractCalls.value, 1)

        // 3. Modified timestamp change invalidates cache
        source = SilkVideoPosterFallbackSource(
            sourceId: "s1",
            path: videoFile.path,
            modifiedTimestamp: 2000.0,
            fileSizeBytes: 8,
            durationSeconds: 30.0
        )
        let thirdURL = await service.resolveFallbackPosterFileURL(for: source)
        XCTAssertNotNil(thirdURL)
        XCTAssertEqual(extractCalls.value, 2)

        // 4. Corrupted cached image file triggers re-extraction
        if let url = thirdURL {
            try Data("not-a-valid-jpeg".utf8).write(to: url, options: .atomic)
        }
        let fourthURL = await service.resolveFallbackPosterFileURL(for: source)
        XCTAssertNotNil(fourthURL)
        XCTAssertEqual(extractCalls.value, 3)

        // 5. Out-of-band local disk file replacement invalidates cache even with unchanged record fields
        if !isCIMockEnvironment {
            try Data("v2-much-longer-video-content".utf8).write(to: videoFile, options: .atomic)
            let fifthURL = await service.resolveFallbackPosterFileURL(for: source)
            XCTAssertNotNil(fifthURL)
            XCTAssertEqual(extractCalls.value, 4)
        }
    }

    func testConcurrencyLimiterCapsActiveExtractionsAtTwoAndDeduplicates() async throws {
        guard !isCIMockEnvironment else { return }

        let dir = try makeTempDir()
        let cacheDir = dir.appendingPathComponent("Cache", isDirectory: true)
        let tracker = ConcurrencyTracker()
        let sampleScene = makeSceneImage(width: 320, height: 180)

        var files: [URL] = []
        for idx in 0..<6 {
            let f = dir.appendingPathComponent("clip_\(idx).mkv")
            try Data("clip-\(idx)".utf8).write(to: f)
            files.append(f)
        }

        let service = SilkVideoPosterFallbackService(
            cacheDirectory: cacheDir,
            maxConcurrentExtractions: 2,
            urlAndOptionsResolver: { src in
                (URL(fileURLWithPath: src.path), SilkStreamOpenOptions())
            },
            frameExtractor: { path, _, _, _, shouldAbort in
                tracker.enter(path: path)
                defer { tracker.leave() }
                for _ in 0..<8 {
                    if shouldAbort() { return nil }
                    try? await Task.sleep(nanoseconds: 15_000_000)
                }
                return (sampleScene, 5.0)
            }
        )

        // 8 concurrent requests across 6 paths (2 duplicates for clip_0 and clip_1)
        let indices = [0, 1, 2, 3, 4, 5, 0, 1]
        let results = await withTaskGroup(of: URL?.self) { group in
            for idx in indices {
                let src = SilkVideoPosterFallbackSource(
                    sourceId: "s1",
                    path: files[idx].path,
                    modifiedTimestamp: 100.0,
                    fileSizeBytes: 6,
                    durationSeconds: 30.0
                )
                group.addTask {
                    await service.resolveFallbackPosterFileURL(for: src)
                }
            }
            var out: [URL?] = []
            for await item in group {
                out.append(item)
            }
            return out
        }

        XCTAssertEqual(results.compactMap { $0 }.count, 8)
        XCTAssertLessThanOrEqual(tracker.maxObserved, 2)
        XCTAssertEqual(tracker.totalCalls, 6)
    }

    func testCancelledQueuedExtractionSkipsFFmpegWork() async throws {
        guard !isCIMockEnvironment else { return }

        let dir = try makeTempDir()
        let cacheDir = dir.appendingPathComponent("Cache", isDirectory: true)
        let tracker = ConcurrencyTracker()
        let sampleScene = makeSceneImage(width: 320, height: 180)

        var files: [URL] = []
        for idx in 0..<4 {
            let f = dir.appendingPathComponent("q_\(idx).mkv")
            try Data("q-\(idx)".utf8).write(to: f)
            files.append(f)
        }

        let service = SilkVideoPosterFallbackService(
            cacheDirectory: cacheDir,
            maxConcurrentExtractions: 2,
            urlAndOptionsResolver: { src in
                (URL(fileURLWithPath: src.path), SilkStreamOpenOptions())
            },
            frameExtractor: { path, _, _, _, shouldAbort in
                tracker.enter(path: path)
                defer { tracker.leave() }
                for _ in 0..<12 {
                    if shouldAbort() { return nil }
                    try? await Task.sleep(nanoseconds: 20_000_000)
                }
                return (sampleScene, 5.0)
            }
        )

        let t0 = Task {
            await service.resolveFallbackPosterFileURL(
                for: SilkVideoPosterFallbackSource(sourceId: "s1", path: files[0].path)
            )
        }
        let t1 = Task {
            await service.resolveFallbackPosterFileURL(
                for: SilkVideoPosterFallbackSource(sourceId: "s1", path: files[1].path)
            )
        }
        try await Task.sleep(nanoseconds: 30_000_000)

        let t2 = Task {
            await service.resolveFallbackPosterFileURL(
                for: SilkVideoPosterFallbackSource(sourceId: "s1", path: files[2].path)
            )
        }
        let t3 = Task {
            await service.resolveFallbackPosterFileURL(
                for: SilkVideoPosterFallbackSource(sourceId: "s1", path: files[3].path)
            )
        }
        try await Task.sleep(nanoseconds: 15_000_000)
        t2.cancel()
        t3.cancel()

        let r0 = await t0.value
        let r1 = await t1.value
        let r2 = await t2.value
        let r3 = await t3.value

        XCTAssertNotNil(r0)
        XCTAssertNotNil(r1)
        XCTAssertNil(r2)
        XCTAssertNil(r3)
        XCTAssertEqual(tracker.totalCalls, 2)
    }

    // MARK: - 4. Real FFmpeg MKV/HEVC/HDR Black-Intro Skip + WebDAV Auth & Range Timeout Tests

    private func ffmpegExecutablePath() -> String? {
        for candidate in ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"] {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private func generateSyntheticHDRMKV(
        at outputURL: URL,
        blackIntroSeconds: Int = 3,
        sceneSeconds: Int = 4,
        hdrPQ: Bool = true
    ) throws -> Bool {
        guard let ffmpeg = ffmpegExecutablePath() else { return false }

        let total = blackIntroSeconds + sceneSeconds
        // First N seconds pure black, followed by high-contrast testsrc2 scene
        let filter = "color=c=black:s=640x360:r=24:d=\(blackIntroSeconds)[b];" +
            "testsrc2=s=640x360:r=24:d=\(sceneSeconds)[s];" +
            "[b][s]concat=n=2:v=1:a=0,format=\(hdrPQ ? "yuv420p10le" : "yuv420p")"

        var args = [
            "-y",
            "-v", "error",
            "-f", "lavfi",
            "-i", "nullsrc=s=640x360:d=\(total)",
            "-filter_complex", filter,
            "-c:v", "libx265",
            "-preset", "ultrafast",
            "-x265-params", "keyint=24:min-keyint=24:scenecut=0"
        ]
        if hdrPQ {
            args += [
                "-color_primaries", "bt2020",
                "-color_trc", "smpte2084",
                "-colorspace", "bt2020nc"
            ]
        }
        args.append(outputURL.path)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: ffmpeg)
        proc.arguments = args
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        return proc.terminationStatus == 0 && FileManager.default.fileExists(atPath: outputURL.path)
    }

    func testRealFFmpegMKVHEVCHDRSkipsBlackIntroAndExtractsToneMappedPoster() async throws {
        guard !isCIMockEnvironment else { return }

        let dir = try makeTempDir()
        let cacheDir = dir.appendingPathComponent("Cache", isDirectory: true)
        let mkvURL = dir.appendingPathComponent("hdr_black_intro.mkv")
        guard try generateSyntheticHDRMKV(at: mkvURL, blackIntroSeconds: 3, sceneSeconds: 4, hdrPQ: true) else {
            throw XCTSkip("ffmpeg/libx265 not available to generate synthetic HDR MKV")
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: mkvURL.path)
        let size = (attrs[.size] as? Int64) ?? 0
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0

        let service = SilkVideoPosterFallbackService(
            cacheDirectory: cacheDir,
            urlAndOptionsResolver: { src in
                (URL(fileURLWithPath: src.path), SilkStreamOpenOptions())
            }
        )

        let source = SilkVideoPosterFallbackSource(
            sourceId: "local-test",
            path: mkvURL.path,
            modifiedTimestamp: mtime,
            fileSizeBytes: size,
            durationSeconds: 7.0
        )

        let cgThumb = await service.loadFallbackPosterCGImage(
            for: source,
            maxPixelSize: 540,
            containerAspectRatio: 2.0 / 3.0
        )

        let image = try XCTUnwrap(cgThumb)
        let manifestData = try Data(contentsOf: service.manifestFileURL(for: source))
        let manifest = try JSONDecoder().decode(SilkVideoPosterFallbackCacheManifest.self, from: manifestData)
        XCTAssertGreaterThanOrEqual(manifest.frameTimestamp, 2.5, "Must skip the 0..3s black intro")
        XCTAssertFalse(
            SilkVideoFrameQualityEvaluator.evaluate(image).isBlackOrFlat,
            "Extracted and PQ->SDR tone-mapped frame must not be black or flat"
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: service.cachedFileURL(for: source).path))
    }

    @MainActor
    func testRealWebDAVAuthHeadersRangeRequestAndStallTimeoutPrevention() async throws {
        guard !isCIMockEnvironment else { return }

        let dir = try makeTempDir()
        let cacheDir = dir.appendingPathComponent("Cache", isDirectory: true)
        let dbURL = dir.appendingPathComponent("webdav_fallback.sqlite")
        let mkvURL = dir.appendingPathComponent("webdav_hdr.mkv")
        guard try generateSyntheticHDRMKV(at: mkvURL, blackIntroSeconds: 3, sceneSeconds: 4, hdrPQ: false) else {
            throw XCTSkip("ffmpeg/libx265 not available to generate synthetic MKV")
        }

        let mkvData = try Data(contentsOf: mkvURL)
        let expectedAuth = SilkWebDAVClient.buildBasicAuthorizationHeader(username: "posteruser", password: "posterpass")

        // 1. Authenticated HTTP Range server serving the synthetic MKV
        let server = try LocalTestHTTPRangeServer(
            payload: mkvData,
            expectedAuthorization: expectedAuth,
            stallGETBody: false
        )
        defer { server.stop() }

        let rootURL = "http://127.0.0.1:\(server.port)/dav"
        let itemURL = "\(rootURL)/webdav_hdr.mkv"

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        engine.webDAVSessionOverride = {
            let cfg = URLSessionConfiguration.ephemeral
            return URLSession(configuration: cfg)
        }()

        // Register credential + WebDAV source using PROPFIND via same local server
        server.propfindResponseXML = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/dav/</D:href>
            <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>
          </D:response>
          <D:response>
            <D:href>/dav/webdav_hdr.mkv</D:href>
            <D:propstat>
              <D:prop>
                <D:resourcetype/>
                <D:getcontentlength>\(mkvData.count)</D:getcontentlength>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
        </D:multistatus>
        """

        let addRes = await engine.addWebDAVSource(
            url: rootURL,
            username: "posteruser",
            password: "posterpass",
            displayName: "LocalTestDAV"
        )
        _ = try addRes.get()
        defer {
            SilkWebDAVClient.deleteCredential(url: rootURL, username: "posteruser")
        }

        let item = try XCTUnwrap(engine.items.first(where: { $0.path == itemURL }))
        XCTAssertNil(item.effectivePosterSource)

        let service = SilkVideoPosterFallbackService(
            cacheDirectory: cacheDir,
            urlAndOptionsResolver: { src in
                let url = await engine.resolvePlayableURL(for: src.path)
                let opts = await engine.resolveStreamOptions(for: src.path)
                return (url, opts)
            }
        )

        let fallbackSrc = try XCTUnwrap(SilkVideoPosterFallbackSource(record: item))
        let img = await service.loadFallbackPosterImage(for: fallbackSrc, maxPixelSize: 540, containerAspectRatio: 2.0 / 3.0)
        XCTAssertNotNil(img, "WebDAV authenticated MKV extraction must succeed")
        XCTAssertTrue(server.observedAuthHeaders.contains(expectedAuth), "FFmpeg must receive reused WebDAV Authorization header")
        XCTAssertTrue(server.observedMethods.contains("GET"))

        // 2. Stalled HTTP server verifies Range/open timeout + abort prevents hang
        let stalledServer = try LocalTestHTTPRangeServer(
            payload: mkvData,
            expectedAuthorization: expectedAuth,
            stallGETBody: true
        )
        defer { stalledServer.stop() }

        let stalledURL = "http://127.0.0.1:\(stalledServer.port)/dav/Movies/stalled.mkv"
        let stalledService = SilkVideoPosterFallbackService(
            cacheDirectory: cacheDir.appendingPathComponent("Stalled", isDirectory: true),
            extractionTimeoutSeconds: 1.5,
            urlAndOptionsResolver: { src in
                (URL(string: src.path), SilkStreamOpenOptions(customHeaders: ["Authorization": expectedAuth]))
            }
        )
        let stalledSource = SilkVideoPosterFallbackSource(
            sourceId: "stalled-dav",
            path: stalledURL,
            modifiedTimestamp: 1,
            fileSizeBytes: Int64(mkvData.count)
        )
        let start = CFAbsoluteTimeGetCurrent()
        let stalledResult = await stalledService.resolveFallbackPosterFileURL(for: stalledSource)
        let elapsed = CFAbsoluteTimeGetCurrent() - start

        XCTAssertNil(stalledResult)
        XCTAssertLessThan(elapsed, 4.5, "Stalled HTTP Range connection must abort quickly under timeout")
    }

    // MARK: - 5. P0-1 / P0-2 / P0-3 Regression Tests

    private func encodePNGData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    func testPosterURLFailureFallsBackToVideoFrame() async throws {
        let dir = try makeTempDir()
        let cacheDir = dir.appendingPathComponent("VideoFrames", isDirectory: true)
        let httpPosterCache = dir.appendingPathComponent("Posters/corrupt_test.webp")
        let videoFile = dir.appendingPathComponent("server_item.mkv")
        try Data("video-bytes".utf8).write(to: videoFile)

        let validPosterPNG = try XCTUnwrap(encodePNGData(from: makeSceneImage(width: 120, height: 180)))
        let fallbackScene = makeSceneImage(width: 640, height: 360)

        let server = try LocalTestHTTPRangeServer(
            payload: Data(),
            expectedAuthorization: "",
            stallGETBody: false,
            customRouteHandler: { method, path, headers in
                guard method == "GET" else { return nil }
                if path.contains("/Items/404/") {
                    return ("HTTP/1.1 404 Not Found", "text/plain", Data("missing".utf8))
                }
                if path.contains("/Items/corrupt/") {
                    return ("HTTP/1.1 200 OK", "text/html", Data("<html>error</html>".utf8))
                }
                if path.contains("/Items/valid/") {
                    guard headers["x-emby-token"] == "test-token-123" else {
                        return ("HTTP/1.1 401 Unauthorized", "text/plain", Data())
                    }
                    return ("HTTP/1.1 200 OK", "image/png", validPosterPNG)
                }
                return nil
            }
        )
        defer { server.stop() }

        let fallbackExtractCalls = LockedIntCounter()
        let service = SilkVideoPosterFallbackService(
            cacheDirectory: cacheDir,
            urlAndOptionsResolver: { src in
                (URL(fileURLWithPath: src.path), SilkStreamOpenOptions())
            },
            frameExtractor: { _, _, _, _, _ in
                fallbackExtractCalls.increment()
                return (fallbackScene, 9.0)
            }
        )

        let videoSource = SilkVideoPosterFallbackSource(
            sourceId: "jellyfin-1",
            path: videoFile.path,
            modifiedTimestamp: 100.0,
            fileSizeBytes: 11,
            durationSeconds: 45.0
        )

        // 1. 404 posterUrl falls back to video frame extraction and populates VideoFrames cache
        let url404 = "http://127.0.0.1:\(server.port)/Items/404/Images/Primary"
        let res404 = await service.loadPosterCGImageWithFallback(
            posterSource: url404,
            fallbackVideo: videoSource,
            maxPixelSize: 540,
            containerAspectRatio: 2.0 / 3.0,
            httpOptionsResolver: { _ in SilkStreamOpenOptions() }
        )
        let resolved404 = try XCTUnwrap(res404)
        XCTAssertTrue(resolved404.usedFallback)
        XCTAssertEqual(fallbackExtractCalls.value, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: service.cachedFileURL(for: videoSource).path))

        // 2. Corrupt 200 OK payload is not written to poster cache and falls back cleanly
        let urlCorrupt = "http://127.0.0.1:\(server.port)/Items/corrupt/Images/Primary"
        let resCorrupt = await service.loadPosterCGImageWithFallback(
            posterSource: urlCorrupt,
            fallbackVideo: videoSource,
            maxPixelSize: 540,
            containerAspectRatio: 2.0 / 3.0,
            posterCacheFileURL: httpPosterCache,
            httpOptionsResolver: { _ in SilkStreamOpenOptions() }
        )
        let resolvedCorrupt = try XCTUnwrap(resCorrupt)
        XCTAssertTrue(resolvedCorrupt.usedFallback)
        XCTAssertFalse(FileManager.default.fileExists(atPath: httpPosterCache.path))

        // 3. Authenticated MediaServer posterUrl succeeds without falling back
        let urlValid = "http://127.0.0.1:\(server.port)/Items/valid/Images/Primary"
        let resValid = await service.loadPosterCGImageWithFallback(
            posterSource: urlValid,
            fallbackVideo: videoSource,
            maxPixelSize: 540,
            containerAspectRatio: 2.0 / 3.0,
            httpOptionsResolver: { _ in
                SilkStreamOpenOptions(customHeaders: ["X-Emby-Token": "test-token-123"])
            }
        )
        let resolvedValid = try XCTUnwrap(resValid)
        XCTAssertFalse(resolvedValid.usedFallback)
        XCTAssertEqual(fallbackExtractCalls.value, 1)
    }

    @MainActor
    func testCooldownResetAndRefreshTokenRetrigger() async throws {
        let dir = try makeTempDir()
        let cacheDir = dir.appendingPathComponent("CooldownCache", isDirectory: true)
        let videoFile = dir.appendingPathComponent("retry_clip.mkv")
        try Data("clip-bytes".utf8).write(to: videoFile)

        let shouldFail = LockedBoolBox(true)
        let extractCalls = LockedIntCounter()
        let sampleScene = makeSceneImage(width: 320, height: 180)

        let service = SilkVideoPosterFallbackService(
            cacheDirectory: cacheDir,
            negativeCooldownSeconds: 60.0,
            urlAndOptionsResolver: { src in
                (URL(fileURLWithPath: src.path), SilkStreamOpenOptions())
            },
            frameExtractor: { _, _, _, _, _ in
                extractCalls.increment()
                if shouldFail.value {
                    return nil
                }
                return (sampleScene, 6.0)
            }
        )

        let src = SilkVideoPosterFallbackSource(
            sourceId: "src-1",
            path: videoFile.path,
            modifiedTimestamp: 500.0,
            fileSizeBytes: 10,
            durationSeconds: 30.0
        )

        // 1. Initial failure enters 60s negative cooldown
        let first = await service.resolveFallbackPosterFileURL(for: src)
        XCTAssertNil(first)
        XCTAssertEqual(extractCalls.value, 1)

        // 2. Subsequent attempt is skipped by cooldown without hitting extractor
        shouldFail.set(false)
        let blocked = await service.resolveFallbackPosterFileURL(for: src)
        XCTAssertNil(blocked)
        XCTAssertEqual(extractCalls.value, 1)

        // 3. Resetting a different source leaves src-1 in cooldown
        service.resetCooldowns(forSourceId: "other-src")
        let stillBlocked = await service.resolveFallbackPosterFileURL(for: src)
        XCTAssertNil(stillBlocked)
        XCTAssertEqual(extractCalls.value, 1)

        // 4. Resetting src-1 clears cooldown immediately and extraction succeeds
        service.resetCooldowns(forSourceId: "src-1")
        let unblocked = await service.resolveFallbackPosterFileURL(for: src)
        XCTAssertNotNil(unblocked)
        XCTAssertEqual(extractCalls.value, 2)

        // 5. Engine rescan & scraper batch bump posterFallbackRefreshToken to re-trigger SwiftUI .task(id:)
        let engine = SilkMediaLibraryEngine.shared
        let t0 = engine.posterFallbackRefreshToken
        await engine.rescanSource(id: "nonexistent-refresh-test")
        let t1 = engine.posterFallbackRefreshToken
        XCTAssertGreaterThan(t1, t0)

        await SilkMetadataScraperService.shared.scrapeBatch(records: [])
        let t2 = engine.posterFallbackRefreshToken
        XCTAssertGreaterThan(t2, t1)
    }

    func testVideoToolboxRuntimeFailureFallsBackToSoftwareDecode() async throws {
        guard !isCIMockEnvironment else { return }

        let dir = try makeTempDir()
        let mkvURL = dir.appendingPathComponent("vt_fallback.mkv")
        guard try generateSyntheticHDRMKV(at: mkvURL, blackIntroSeconds: 2, sceneSeconds: 3, hdrPQ: false) else {
            throw XCTSkip("ffmpeg/libx265 not available to generate synthetic MKV")
        }

        let result = await SilkThumbnailEngine.extractPosterFallbackWithSimulatedHardwareFailureForTesting(
            filePath: mkvURL.path,
            targetWidth: 640
        )
        let extracted = try XCTUnwrap(result)
        XCTAssertTrue(extracted.startedWithHardware, "Synthetic HEVC MKV should initially open with VideoToolbox")
        XCTAssertFalse(extracted.endedWithHardware, "Runtime VideoToolbox failure must switch to software decoding")
        XCTAssertFalse(
            SilkVideoFrameQualityEvaluator.evaluate(extracted.image).isBlackOrFlat,
            "Software-decoded fallback frame must be valid and non-black"
        )
    }

    func testInterruptStateHighLoopDoesNotOverflowStackOnDeinit() async {
        let passed = await Task.detached(priority: .utility) {
            SilkThumbnailEngine.exerciseInterruptStateLoopForTesting(iterations: 65_000)
        }.value
        XCTAssertTrue(passed, "Repeated shouldInterrupt checks with shouldAbort closure must not stack-overflow on deinit")
    }

    @MainActor
    func testRealMediaServerAuthHeadersAndPosterRemovalFallbackToStreamExtraction() async throws {
        guard !isCIMockEnvironment else { return }

        let dir = try makeTempDir()
        let cacheDir = dir.appendingPathComponent("MSVideoFrames", isDirectory: true)
        let httpPosterCache = dir.appendingPathComponent("MSPosters/missing.webp")
        let dbURL = dir.appendingPathComponent("ms_fallback.sqlite")
        let mkvURL = dir.appendingPathComponent("ms_hdr.mkv")
        guard try generateSyntheticHDRMKV(at: mkvURL, blackIntroSeconds: 3, sceneSeconds: 4, hdrPQ: false) else {
            throw XCTSkip("ffmpeg/libx265 not available to generate synthetic MKV")
        }

        let mkvData = try Data(contentsOf: mkvURL)
        let includePrimaryTag = LockedBoolBox(true)
        let sawStreamToken = LockedBoolBox(false)
        let expectedToken = "ms-token-260"

        let server = try LocalTestHTTPRangeServer(
            payload: mkvData,
            expectedAuthorization: "",
            stallGETBody: false,
            customRouteHandler: { method, path, headers in
                if method == "POST", path.hasPrefix("/Users/AuthenticateByName") {
                    let body = """
                    {
                      "AccessToken": "\(expectedToken)",
                      "ServerId": "ms-srv-260",
                      "User": { "Id": "u1", "Name": "tester" }
                    }
                    """
                    return ("HTTP/1.1 200 OK", "application/json", Data(body.utf8))
                }

                guard headers["x-emby-token"] == expectedToken else {
                    return ("HTTP/1.1 401 Unauthorized", "application/json", Data("{}".utf8))
                }

                if method == "GET", path.hasPrefix("/Users/u1/Views") {
                    return ("HTTP/1.1 200 OK", "application/json", Data(#"{"Items": []}"#.utf8))
                }

                if method == "GET", path.hasPrefix("/Users/u1/Items") {
                    let imageTagsJSON = includePrimaryTag.value ? #""ImageTags": { "Primary": "tag-404" },"# : ""
                    let itemsJSON = """
                    {
                      "TotalRecordCount": 1,
                      "Items": [
                        {
                          "Id": "m1",
                          "Name": "Media Server Fallback Clip",
                          "Type": "Movie",
                          "Container": "mkv",
                          "Path": "/media/ms_hdr.mkv",
                          "RunTimeTicks": 70000000,
                          \(imageTagsJSON)
                          "MediaSources": [
                            {
                              "Id": "m1",
                              "Container": "mkv",
                              "Size": \(mkvData.count)
                            }
                          ]
                        }
                      ]
                    }
                    """
                    return ("HTTP/1.1 200 OK", "application/json", Data(itemsJSON.utf8))
                }

                if method == "GET", path.contains("/Items/m1/Images/Primary") {
                    return ("HTTP/1.1 404 Not Found", "text/plain", Data("no poster".utf8))
                }

                if path.contains("/Videos/m1/stream") {
                    if headers["x-emby-token"] != expectedToken {
                        return ("HTTP/1.1 401 Unauthorized", "text/plain", Data())
                    }
                    sawStreamToken.set(true)
                }

                return nil
            }
        )
        defer { server.stop() }

        let rootURL = "http://127.0.0.1:\(server.port)"
        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        engine.mediaServerSessionOverride = URLSession(configuration: .ephemeral)
        defer {
            SilkMediaServerClient.deleteToken(kind: .jellyfin, serverURL: rootURL, userId: "u1")
        }

        let addRes = await engine.addMediaServerSource(
            kind: .jellyfin,
            url: rootURL,
            username: "tester",
            password: "secret",
            displayName: "LocalTestJellyfin",
            useLocalIndex: true
        )
        let source = try addRes.get()
        let firstRecord = try XCTUnwrap(engine.items.first(where: { $0.sourceId == source.id }))
        let rawFirstPosterURL: String? = firstRecord.posterUrl
        let firstPosterURL = try XCTUnwrap(rawFirstPosterURL)
        XCTAssertTrue(firstRecord.path.contains("/Videos/m1/stream"))

        let service = SilkVideoPosterFallbackService(
            cacheDirectory: cacheDir,
            urlAndOptionsResolver: { src in
                let url = await engine.resolvePlayableURL(for: src.path)
                let opts = await engine.resolveStreamOptions(for: src.path)
                return (url, opts)
            }
        )

        let fbSource = try XCTUnwrap(SilkVideoPosterFallbackSource(record: firstRecord))
        let loaded404Fallback = await service.loadPosterCGImageWithFallback(
            posterSource: firstPosterURL,
            fallbackVideo: fbSource,
            maxPixelSize: 540,
            containerAspectRatio: 2.0 / 3.0,
            posterCacheFileURL: httpPosterCache,
            httpOptionsResolver: { urlStr in
                await engine.resolveHTTPArtworkOptions(for: urlStr)
            },
            httpSession: URLSession(configuration: .ephemeral)
        )
        guard let extracted404 = loaded404Fallback else {
            XCTFail("Media server 404 posterUrl must fall back to /Videos/{id}/stream FFmpeg extraction")
            return
        }
        XCTAssertTrue(extracted404.usedFallback)
        XCTAssertTrue(sawStreamToken.value, "FFmpeg must send X-Emby-Token header when extracting from /Videos/{id}/stream")
        XCTAssertFalse(SilkVideoFrameQualityEvaluator.evaluate(extracted404.image).isBlackOrFlat)

        // Simulate server removing Primary ImageTag on subsequent rescan: DB posterUrl must clear instead of retaining stale URL
        includePrimaryTag.set(false)
        await engine.rescanSource(id: source.id)
        let refreshedRecord = try XCTUnwrap(engine.items.first(where: { $0.sourceId == source.id }))
        XCTAssertNil(refreshedRecord.posterUrl, "Authoritative media server rescan must clear deleted posterUrl")
        XCTAssertNil(refreshedRecord.effectivePosterSource)
    }

    func testCancelPendingExtractionsExcludingSourceId() async throws {
        let dir = try makeTempDir()
        let sceneImage = makeSceneImage(width: 320, height: 180)
        let service = SilkVideoPosterFallbackService(
            cacheDirectory: dir,
            maxConcurrentExtractions: 2,
            negativeCooldownSeconds: 0,
            urlAndOptionsResolver: { src in
                (URL(fileURLWithPath: src.path), SilkStreamOpenOptions())
            },
            frameExtractor: { path, _, _, _, shouldAbort in
                if path.contains("old_") {
                    let deadline = Date().addingTimeInterval(2.0)
                    while !shouldAbort() && Date() < deadline {
                        try? await Task.sleep(nanoseconds: 10_000_000)
                    }
                    return nil
                }
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard !shouldAbort() else { return nil }
                return (sceneImage, 5.0)
            }
        )

        await service.cancelPendingExtractionsAndWait(excludingSourceId: "source-new")
        guard !isCIMockEnvironment else { return }

        let oldFile = dir.appendingPathComponent("old_clip.mkv")
        let newFile = dir.appendingPathComponent("new_clip.mkv")
        try Data("old".utf8).write(to: oldFile)
        try Data("new".utf8).write(to: newFile)

        let oldSource = SilkVideoPosterFallbackSource(
            sourceId: "source-old",
            path: oldFile.path,
            modifiedTimestamp: 100,
            fileSizeBytes: 3
        )
        let newSource = SilkVideoPosterFallbackSource(
            sourceId: "source-new",
            path: newFile.path,
            modifiedTimestamp: 100,
            fileSizeBytes: 3
        )

        let oldTask = Task { await service.resolveFallbackPosterFileURL(for: oldSource) }
        let newTask = Task { await service.resolveFallbackPosterFileURL(for: newSource) }
        try await Task.sleep(nanoseconds: 40_000_000)

        await service.cancelPendingExtractionsAndWait(excludingSourceId: "source-new")

        let oldResult = await oldTask.value
        let newResult = await newTask.value
        XCTAssertNil(oldResult, "Non-active source extraction must be cancelled on source switch")
        XCTAssertNotNil(newResult, "Active target source extraction must complete without cancellation")
    }
}

// MARK: - Test Helpers

private final class LockedIntCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.withLock { count }
    }

    func increment() {
        lock.withLock { count += 1 }
    }
}

private final class LockedBoolBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Bool

    init(_ initialValue: Bool) {
        self.storage = initialValue
    }

    var value: Bool {
        lock.withLock { storage }
    }

    func set(_ newValue: Bool) {
        lock.withLock { storage = newValue }
    }
}

private final class LockedUInt16Box: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: UInt16 = 0

    var value: UInt16 {
        lock.withLock { storage }
    }

    func set(_ newValue: UInt16) {
        lock.withLock { storage = newValue }
    }
}

private final class ConcurrencyTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private var maxCount = 0
    private var calls = 0

    var maxObserved: Int {
        lock.withLock { maxCount }
    }

    var totalCalls: Int {
        lock.withLock { calls }
    }

    func enter(path: String) {
        lock.withLock {
            calls += 1
            active += 1
            if active > maxCount {
                maxCount = active
            }
        }
    }

    func leave() {
        lock.withLock {
            active = max(0, active - 1)
        }
    }
}

private final class LocalTestHTTPRangeServer: @unchecked Sendable {
    let port: UInt16
    var propfindResponseXML: String = ""

    private let payload: Data
    private let expectedAuthorization: String
    private let stallGETBody: Bool
    private let customRouteHandler: ((_ method: String, _ path: String, _ headers: [String: String]) -> (statusLine: String, contentType: String, body: Data)?)?
    private let listenFD: Int32
    private let acceptQueue = DispatchQueue(label: "org.silkplayer.tests.httprange.accept")
    private let clientQueue = DispatchQueue(label: "org.silkplayer.tests.httprange.client", attributes: .concurrent)
    private let stateLock = NSLock()
    private var isStopped = false
    private var activeClientFDs: Set<Int32> = []
    private var _observedAuthHeaders: [String] = []
    private var _observedMethods: [String] = []

    var observedAuthHeaders: [String] { stateLock.withLock { _observedAuthHeaders } }
    var observedMethods: [String] { stateLock.withLock { _observedMethods } }

    init(
        payload: Data,
        expectedAuthorization: String,
        stallGETBody: Bool,
        customRouteHandler: ((_ method: String, _ path: String, _ headers: [String: String]) -> (statusLine: String, contentType: String, body: Data)?)? = nil
    ) throws {
        self.payload = payload
        self.expectedAuthorization = expectedAuthorization
        self.stallGETBody = stallGETBody
        self.customRouteHandler = customRouteHandler

        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: "LocalTestHTTPRangeServer", code: Int(errno))
        }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0, Darwin.listen(fd, 16) == 0 else {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: "LocalTestHTTPRangeServer", code: Int(err))
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &boundAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = Darwin.getsockname(fd, $0, &len)
            }
        }
        self.port = UInt16(bigEndian: boundAddr.sin_port)
        self.listenFD = fd

        acceptQueue.async { [weak self] in
            self?.acceptLoop()
        }
    }

    func stop() {
        let fds: [Int32] = stateLock.withLock {
            isStopped = true
            let copy = Array(activeClientFDs)
            activeClientFDs.removeAll()
            return copy
        }
        Darwin.shutdown(listenFD, SHUT_RDWR)
        Darwin.close(listenFD)
        for fd in fds {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
    }

    private func acceptLoop() {
        while true {
            let stopped = stateLock.withLock { isStopped }
            if stopped { break }

            var clientAddr = sockaddr_in()
            var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.accept(listenFD, $0, &addrLen)
                }
            }
            if clientFD < 0 { break }
            var noSigPipe: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            stateLock.withLock { _ = activeClientFDs.insert(clientFD) }
            clientQueue.async { [weak self] in
                self?.handleClient(clientFD)
            }
        }
    }

    private func closeClient(_ clientFD: Int32) {
        let removed = stateLock.withLock { activeClientFDs.remove(clientFD) != nil }
        if removed {
            Darwin.close(clientFD)
        }
    }

    private func handleClient(_ clientFD: Int32) {
        var shouldAutoClose = true
        defer {
            if shouldAutoClose {
                closeClient(clientFD)
            }
        }

        var acc = Data()
        var buf = [UInt8](repeating: 0, count: 8192)
        while true {
            let n = Darwin.recv(clientFD, &buf, buf.count, 0)
            if n <= 0 { return }
            acc.append(contentsOf: buf.prefix(n))
            if acc.range(of: Data("\r\n\r\n".utf8)) != nil { break }
            if acc.count > 65536 { return }
        }

        guard let headerEnd = acc.range(of: Data("\r\n\r\n".utf8)) else { return }
        let headerText = String(decoding: acc[..<headerEnd.upperBound], as: UTF8.self)
        let lines = headerText.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        guard let requestLine = lines.first else { return }

        let parts = requestLine.split(separator: " ")
        let method = parts.first.map(String.init) ?? "GET"
        let requestPath = parts.count > 1 ? String(parts[1]) : "/"

        var authValue: String?
        var rangeValue: String?
        var allHeaders: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                allHeaders[name] = value
                if name == "authorization" { authValue = value }
                if name == "range" { rangeValue = value }
            }
        }

        stateLock.withLock {
            _observedMethods.append(method)
            if let authValue { _observedAuthHeaders.append(authValue) }
        }

        if let customResp = customRouteHandler?(method, requestPath, allHeaders) {
            let head = "\(customResp.statusLine)\r\nContent-Type: \(customResp.contentType)\r\nContent-Length: \(customResp.body.count)\r\nConnection: close\r\n\r\n"
            var resp = Data(head.utf8)
            resp.append(customResp.body)
            sendAll(resp, on: clientFD)
            return
        }

        if !expectedAuthorization.isEmpty && authValue != expectedAuthorization {
            let unauth = "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"SilkTest\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            sendAll(Data(unauth.utf8), on: clientFD)
            return
        }

        if method == "PROPFIND" {
            let xmlData = Data(propfindResponseXML.utf8)
            let head = "HTTP/1.1 207 Multi-Status\r\nContent-Type: application/xml\r\nContent-Length: \(xmlData.count)\r\nConnection: close\r\n\r\n"
            var resp = Data(head.utf8)
            resp.append(xmlData)
            sendAll(resp, on: clientFD)
            return
        }

        if method == "HEAD" {
            let head = "HTTP/1.1 200 OK\r\nAccept-Ranges: bytes\r\nContent-Length: \(payload.count)\r\nConnection: close\r\n\r\n"
            sendAll(Data(head.utf8), on: clientFD)
            return
        }

        if stallGETBody {
            let head = "HTTP/1.1 200 OK\r\nAccept-Ranges: bytes\r\nContent-Length: \(payload.count)\r\n\r\n"
            sendAll(Data(head.utf8), on: clientFD)
            shouldAutoClose = false
            // Keep connection open without body bytes until server stops or client times out/disconnects
            while !(stateLock.withLock { isStopped }) {
                var ping: UInt8 = 0
                let r = Darwin.recv(clientFD, &ping, 1, MSG_PEEK | MSG_DONTWAIT)
                if r == 0 { break }
                if r < 0 && errno != EAGAIN && errno != EWOULDBLOCK { break }
                Thread.sleep(forTimeInterval: 0.05)
            }
            closeClient(clientFD)
            return
        }

        let total = payload.count
        if let rangeValue,
           rangeValue.lowercased().hasPrefix("bytes=") {
            let spec = rangeValue.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
            let start = Int(spec.first ?? "") ?? 0
            let rawEnd = spec.count > 1 ? Int(spec[1]) : nil
            let end = min(total - 1, rawEnd ?? (total - 1))
            if start >= 0 && start <= end && start < total {
                let slice = payload[start...end]
                let head = "HTTP/1.1 206 Partial Content\r\nAccept-Ranges: bytes\r\nContent-Range: bytes \(start)-\(end)/\(total)\r\nContent-Length: \(slice.count)\r\nConnection: close\r\n\r\n"
                var resp = Data(head.utf8)
                resp.append(slice)
                sendAll(resp, on: clientFD)
                return
            }
        }

        let head = "HTTP/1.1 200 OK\r\nAccept-Ranges: bytes\r\nContent-Length: \(total)\r\nConnection: close\r\n\r\n"
        var resp = Data(head.utf8)
        resp.append(payload)
        sendAll(resp, on: clientFD)
    }

    private func sendAll(_ data: Data, on clientFD: Int32) {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var sent = 0
            while sent < data.count {
                let n = Darwin.send(clientFD, base.advanced(by: sent), data.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
    }
}
