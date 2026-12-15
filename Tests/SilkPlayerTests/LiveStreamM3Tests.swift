import XCTest
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class LiveStreamM3Tests: XCTestCase {

    private var tempDirectories: [URL] = []

    override func tearDown() async throws {
        for dir in tempDirectories {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirectories.removeAll()
    }

    private var isCIMockEnvironment: Bool {
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    }

    private func makeTempDir(prefix: String = "SilkLiveM3Tests") throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirectories.append(dir)
        return dir
    }

    private func makeSyntheticPNGData(width: Int, height: Int, seed: UInt8) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw NSError(domain: "LiveStreamM3Tests", code: -1)
        }

        // Draw deterministic multi-color stripes & noise blocks so compressed PNG has realistic non-trivial byte size
        for y in stride(from: 0, to: height, by: 16) {
            for x in stride(from: 0, to: width, by: 16) {
                let r = CGFloat((x &+ Int(seed) &* 37) % 255) / 255.0
                let g = CGFloat((y &+ Int(seed) &* 73) % 255) / 255.0
                let b = CGFloat(((x ^ y) &+ Int(seed) &* 19) % 255) / 255.0
                ctx.setFillColor(red: r, green: g, blue: b, alpha: 1.0)
                ctx.fill(CGRect(x: x, y: y, width: 16, height: 16))
            }
        }

        guard let cgImage = ctx.makeImage() else {
            throw NSError(domain: "LiveStreamM3Tests", code: -2)
        }
        let mutable = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutable, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "LiveStreamM3Tests", code: -3)
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "LiveStreamM3Tests", code: -4)
        }
        return mutable as Data
    }

    // MARK: - 1. Domain Decoupling, Toolbar Subtraction & Mock/Real API Parity

    func testLiveDomainBypassesLocalZeroStateAndTrimsToolbar() {
        XCTAssertTrue(SilkLibraryDomain.allCases.contains(.live))

        XCTAssertTrue(SilkProLibraryView.shouldShowLocalZeroState(domain: .video, localSourceCount: 0))
        XCTAssertTrue(SilkProLibraryView.shouldShowLocalZeroState(domain: .audio, localSourceCount: 0))
        XCTAssertFalse(SilkProLibraryView.shouldShowLocalZeroState(domain: .live, localSourceCount: 0))
        XCTAssertFalse(SilkProLibraryView.shouldShowLocalZeroState(domain: .video, localSourceCount: 1))

        let liveToolbar = SilkProLibraryView.visibleToolbarActions(for: .live)
        XCTAssertEqual(liveToolbar, [.liveSourceManager, .liveRefresh, .theme, .settings])
        XCTAssertFalse(liveToolbar.contains(.scrape))
        XCTAssertFalse(liveToolbar.contains(.batch))
        XCTAssertFalse(liveToolbar.contains(.sourceFilter))
        XCTAssertFalse(liveToolbar.contains(.localRescan))

        let livePlaceholder = SilkProLibraryView.searchPlaceholder(for: .live)
        let videoPlaceholder = SilkProLibraryView.searchPlaceholder(for: .video)
        let audioPlaceholder = SilkProLibraryView.searchPlaceholder(for: .audio)
        XCTAssertFalse(livePlaceholder.isEmpty)
        XCTAssertNotEqual(livePlaceholder, videoPlaceholder)
        XCTAssertNotEqual(livePlaceholder, audioPlaceholder)
    }

    // MARK: - 2. Logo Cache Service: 20MB Cap / 128px Downsample / LRU / 30d TTL / 24h Negative Cache / L2 / L3

    func testLogoCacheServicePoliciesDownsamplingLRUTTLAndNegativeCache() async throws {
        XCTAssertEqual(SilkLiveLogoCacheService.defaultMaxDiskBytes, 20 * 1024 * 1024)
        XCTAssertEqual(SilkLiveLogoCacheService.defaultMaxPixelSize, 128)
        XCTAssertEqual(SilkLiveLogoCacheService.defaultDiskTTLSeconds, 30 * 86_400)
        XCTAssertEqual(SilkLiveLogoCacheService.defaultNegativeCacheTTLSeconds, 24 * 3600)
        XCTAssertEqual(SilkLiveLogoCacheService.defaultMaxRemoteResponseBytes, 5 * 1024 * 1024)

        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir(prefix: "SilkLogoCacheTest")
        let cacheDir = tempDir.appendingPathComponent("cache", isDirectory: true)
        let customDir = tempDir.appendingPathComponent("custom", isDirectory: true)

        let png512A = try makeSyntheticPNGData(width: 512, height: 512, seed: 11)
        let png512B = try makeSyntheticPNGData(width: 512, height: 512, seed: 22)
        let png512C = try makeSyntheticPNGData(width: 512, height: 512, seed: 33)

        final class FetchTracker: @unchecked Sendable {
            private let lock = NSLock()
            private var counts: [String: Int] = [:]
            func record(_ url: String) {
                lock.lock()
                counts[url, default: 0] += 1
                lock.unlock()
            }
            func count(for url: String) -> Int {
                lock.lock()
                defer { lock.unlock() }
                return counts[url, default: 0]
            }
        }

        let tracker = FetchTracker()
        let urlA = URL(string: "https://logos.example.invalid/a.png")!
        let urlB = URL(string: "https://logos.example.invalid/b.png")!
        let urlC = URL(string: "https://logos.example.invalid/c.png")!
        let url404 = URL(string: "https://logos.example.invalid/missing.png")!

        // Step A: Verify 128px downsampling and 24h negative cache
        let service = SilkLiveLogoCacheService(
            cacheDirectory: cacheDir,
            customLogosDirectory: customDir,
            maxDiskBytes: 20 * 1024 * 1024,
            maxPixelSize: 128,
            diskTTLSeconds: 30 * 86_400,
            negativeCacheTTLSeconds: 24 * 3600
        ) { url in
            tracker.record(url.absoluteString)
            switch url.absoluteString {
            case urlA.absoluteString: return (png512A, 200)
            case urlB.absoluteString: return (png512B, 200)
            case urlC.absoluteString: return (png512C, 200)
            default: return (Data(), 404)
            }
        }

        let loadedA = await service.loadRemoteLogo(url: urlA)
        let imgA = try XCTUnwrap(loadedA)
        XCTAssertLessThanOrEqual(Int(imgA.size.width), 128)
        XCTAssertLessThanOrEqual(Int(imgA.size.height), 128)

        let cachedFileA = try XCTUnwrap(service.cachedFileURLIfPresent(for: urlA.absoluteString))
        let diskBytesA = Int64((try FileManager.default.attributesOfItem(atPath: cachedFileA.path)[.size] as? NSNumber)?.int64Value ?? 0)
        XCTAssertGreaterThan(diskBytesA, 0)

        let diskSource = try XCTUnwrap(CGImageSourceCreateWithURL(cachedFileA as CFURL, nil))
        let diskProps = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(diskSource, 0, nil) as? [CFString: Any])
        let pixelW = (diskProps[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let pixelH = (diskProps[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        XCTAssertEqual(pixelW, 128)
        XCTAssertEqual(pixelH, 128)

        // Negative cache verification on 404 URL
        let missingFirst = await service.loadRemoteLogo(url: url404)
        XCTAssertNil(missingFirst)
        XCTAssertTrue(service.isNegativelyCached(urlString: url404.absoluteString))
        XCTAssertEqual(tracker.count(for: url404.absoluteString), 1)

        let missingSecond = await service.loadRemoteLogo(url: url404)
        XCTAssertNil(missingSecond)
        XCTAssertEqual(tracker.count(for: url404.absoluteString), 1, "Negatively cached URL must not re-fetch within 24h")

        await service.clearNegativeCache()
        XCTAssertFalse(service.isNegativelyCached(urlString: url404.absoluteString))

        // Step B: Verify LRU disk eviction using a tight budget that holds 2 thumbnails (~2.5x one thumbnail)
        await service.clearAllCache()
        let lruCacheDir = tempDir.appendingPathComponent("lru_cache", isDirectory: true)
        let capForTwo = Int64(Double(diskBytesA) * 2.3)
        let lruService = SilkLiveLogoCacheService(
            cacheDirectory: lruCacheDir,
            customLogosDirectory: customDir,
            maxDiskBytes: capForTwo,
            maxPixelSize: 128,
            diskTTLSeconds: 30 * 86_400,
            negativeCacheTTLSeconds: 24 * 3600
        ) { url in
            switch url.absoluteString {
            case urlA.absoluteString: return (png512A, 200)
            case urlB.absoluteString: return (png512B, 200)
            case urlC.absoluteString: return (png512C, 200)
            default: return (Data(), 404)
            }
        }

        _ = await lruService.loadRemoteLogo(url: urlA)
        let fileA = try XCTUnwrap(lruService.cachedFileURLIfPresent(for: urlA.absoluteString))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -200)], ofItemAtPath: fileA.path)

        _ = await lruService.loadRemoteLogo(url: urlB)
        let fileB = try XCTUnwrap(lruService.cachedFileURLIfPresent(for: urlB.absoluteString))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -100)], ofItemAtPath: fileB.path)

        // Touch A via a fresh service instance (bypasses memoryCache, updates fileA mtime to now)
        let readerService = SilkLiveLogoCacheService(
            cacheDirectory: lruCacheDir,
            customLogosDirectory: customDir,
            maxDiskBytes: capForTwo,
            maxPixelSize: 128
        )
        let touchedA = await readerService.loadRemoteLogo(url: urlA)
        XCTAssertNotNil(touchedA)

        // Adding C exceeds capForTwo -> B (oldest mtime) must be evicted while A & C remain
        _ = await lruService.loadRemoteLogo(url: urlC)
        let totalUsage = await lruService.currentDiskUsageBytes()
        XCTAssertLessThanOrEqual(totalUsage, capForTwo)
        XCTAssertNotNil(lruService.cachedFileURLIfPresent(for: urlA.absoluteString))
        XCTAssertNil(lruService.cachedFileURLIfPresent(for: urlB.absoluteString))
        XCTAssertNotNil(lruService.cachedFileURLIfPresent(for: urlC.absoluteString))

        // Step C: Verify 30-day TTL expiration
        if let fileC = lruService.cachedFileURLIfPresent(for: urlC.absoluteString) {
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -(31 * 86_400))],
                ofItemAtPath: fileC.path
            )
            await lruService.enforceDiskLimits(now: Date())
            XCTAssertNil(lruService.cachedFileURLIfPresent(for: urlC.absoluteString))
        }

        // Step D: Verify L2 Custom Logo override, durable save, and hidden sentinel
        let rawCustomFile = tempDir.appendingPathComponent("user_logo.png")
        try png512C.write(to: rawCustomFile)
        let savedCustomPath = await service.saveCustomLogo(from: rawCustomFile, channelId: "ch-custom-1")
        let customPath = try XCTUnwrap(savedCustomPath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: customPath))

        let customLoaded = await service.loadLogo(customLogoPath: customPath, remoteLogoURL: url404.absoluteString)
        XCTAssertNotNil(customLoaded)

        let hiddenResult = await service.loadLogo(
            customLogoPath: SilkLiveLogoCacheService.hiddenLogoSentinel,
            remoteLogoURL: urlA.absoluteString
        )
        XCTAssertNil(hiddenResult)

        service.removeManagedCustomLogoIfOwned(atPath: customPath)
        XCTAssertFalse(FileManager.default.fileExists(atPath: customPath))

        // Step E: Verify L3 Monogram & deterministic palette index
        XCTAssertEqual(SilkLiveLogoCacheService.fallbackMonogram(for: "CCTV-1 综合"), "C1")
        XCTAssertEqual(SilkLiveLogoCacheService.fallbackMonogram(for: "CCTV-5+"), "C5+")
        XCTAssertEqual(SilkLiveLogoCacheService.fallbackMonogram(for: "ESPN HD"), "ESP")
        XCTAssertEqual(SilkLiveLogoCacheService.fallbackMonogram(for: "湖南卫视"), "湖南")
        XCTAssertEqual(SilkLiveLogoCacheService.fallbackMonogram(for: ""), "TV")

        let idx1 = SilkLiveLogoCacheService.fallbackPaletteIndex(for: "cctv1综合", paletteCount: 6)
        let idx2 = SilkLiveLogoCacheService.fallbackPaletteIndex(for: "cctv1综合", paletteCount: 6)
        XCTAssertEqual(idx1, idx2)
        XCTAssertTrue((0..<6).contains(idx1))

        // Step F: Verify Imgur removed.png URL & SHA-256 placeholder guard + L3 fallback
        XCTAssertTrue(
            SilkLiveLogoCacheService.blockedPlaceholderSHA256Digests.contains(
                "9b5936f4006146e4e1e9025b474c02863c0b5614132ad40db4b925a10e8bfbb9"
            )
        )
        let removedURL = URL(string: "https://i.imgur.com/removed.png")!
        XCTAssertTrue(SilkLiveLogoCacheService.isBlockedPlaceholderURL(removedURL))
        XCTAssertTrue(SilkLiveLogoCacheService.isBlockedPlaceholderURL(URL(string: "https://i.imgur.com/REMOVED.PNG?1")!))
        XCTAssertFalse(SilkLiveLogoCacheService.isBlockedPlaceholderURL(URL(string: "https://iptv.example.invalid/logo-cache/ch1")!))
        XCTAssertTrue(SilkLiveLogoCacheService.isBlockedPlaceholderData(Data()))
        XCTAssertFalse(SilkLiveLogoCacheService.isBlockedPlaceholderData(png512A))

        let blockedLogo = await service.loadRemoteLogo(url: removedURL)
        XCTAssertNil(blockedLogo)
        XCTAssertTrue(service.isNegativelyCached(urlString: removedURL.absoluteString))
        XCTAssertEqual(tracker.count(for: removedURL.absoluteString), 0, "removed.png URL must be rejected before network fetch")

        // Step G: Verify ISSUE-041 remote logo response byte cap rejects oversized payloads
        let oversizedDir = tempDir.appendingPathComponent("oversized_cache", isDirectory: true)
        let cappedService = SilkLiveLogoCacheService(
            cacheDirectory: oversizedDir,
            customLogosDirectory: customDir,
            maxDiskBytes: 1024 * 1024,
            maxPixelSize: 128,
            diskTTLSeconds: 30 * 86_400,
            negativeCacheTTLSeconds: 24 * 3600,
            maxRemoteResponseBytes: 1024
        ) { _ in
            (png512A, 200)
        }
        let oversizedURL = URL(string: "https://logos.example.invalid/oversized.png")!
        XCTAssertGreaterThan(png512A.count, 1024)
        let oversizedResult = await cappedService.loadRemoteLogo(url: oversizedURL)
        XCTAssertNil(oversizedResult)
        XCTAssertTrue(cappedService.isNegativelyCached(urlString: oversizedURL.absoluteString))
    }

    // MARK: - 3. Live View Group Pin/Hide, Filtering, Card Sizing & Hidden Reset

    func testLiveGroupPinHideFilteringAndCardDimensions() {
        guard !isCIMockEnvironment else { return }

        XCTAssertEqual(SilkProLiveView.minCardWidth, 220)
        XCTAssertEqual(SilkProLiveView.maxGridColumns, 5)
        XCTAssertEqual(SilkProLiveView.cardHeight, 72)

        XCTAssertEqual(SilkProLiveView.cardGridColumnCount(viewportWidth: 680), 2)
        XCTAssertEqual(SilkProLiveView.cardGridColumnCount(viewportWidth: 960), 3)
        XCTAssertEqual(SilkProLiveView.cardGridColumnCount(viewportWidth: 1200), 4)
        XCTAssertEqual(SilkProLiveView.cardGridColumnCount(viewportWidth: 1440), 5)
        XCTAssertEqual(SilkProLiveView.cardGridColumnCount(viewportWidth: 2200), 5)

        for viewport in [CGFloat(680), 960, 1200, 1440, 2200] {
            let cols = SilkProLiveView.cardGridColumnCount(viewportWidth: viewport)
            let padding: CGFloat = viewport < 760 ? 32 : 56
            let usable = min(viewport, SilkProLiveView.maxContentWidth) - padding
            let widthPerCard = (usable - SilkProLiveView.gridHorizontalSpacing * CGFloat(cols - 1)) / CGFloat(cols)
            XCTAssertGreaterThanOrEqual(widthPerCard, SilkProLiveView.minCardWidth)
        }

        let now = Date()
        let ch1 = SilkLiveChannel(
            id: "ch1",
            sourceId: "s1",
            canonicalKey: "cctv1",
            name: "CCTV-1",
            groupName: "央视频道",
            isFavorite: true,
            lastWatchedAt: now.addingTimeInterval(-60),
            pinyinTokens: "cctv1 ys"
        )
        let ch2 = SilkLiveChannel(
            id: "ch2",
            sourceId: "s1",
            canonicalKey: "hunan",
            name: "湖南卫视",
            groupName: "卫视频道",
            lastWatchedAt: now.addingTimeInterval(-10),
            pinyinTokens: "hunanweishi hnws"
        )
        let ch3 = SilkLiveChannel(
            id: "ch3",
            sourceId: "s2",
            canonicalKey: "shop",
            name: "购物测试",
            groupName: "购物频道",
            pinyinTokens: "gouwutest"
        )
        let ch4 = SilkLiveChannel(
            id: "ch4",
            sourceId: "s1",
            canonicalKey: "hidden",
            name: "隐藏台",
            groupName: "体育",
            isHidden: true,
            pinyinTokens: "yincang"
        )
        let all = [ch1, ch2, ch3, ch4]

        // Pin "卫视频道", hide "购物频道"
        let pinned = SilkProLiveView.togglePinGroup("卫视频道", pinnedGroups: [])
        XCTAssertEqual(pinned, ["卫视频道"])
        let groups = SilkProLiveView.orderedGroupNames(
            from: all,
            pinnedGroups: pinned,
            hiddenGroups: ["购物频道"]
        )
        XCTAssertEqual(groups, ["卫视频道", "央视频道"])

        // Filter: All excludes ch4 (isHidden) and ch3 (hiddenGroup)
        let visibleAll = SilkProLiveView.filteredChannels(
            from: all,
            filter: .all,
            hiddenGroups: ["购物频道"]
        )
        XCTAssertEqual(visibleAll.map(\.id), ["ch1", "ch2"])

        // Filter: Favorites
        let favs = SilkProLiveView.filteredChannels(from: all, filter: .favorites, hiddenGroups: ["购物频道"])
        XCTAssertEqual(favs.map(\.id), ["ch1"])

        // Filter: Recent sorted descending by lastWatchedAt
        let recent = SilkProLiveView.filteredChannels(from: all, filter: .recent, hiddenGroups: ["购物频道"])
        XCTAssertEqual(recent.map(\.id), ["ch2", "ch1"])

        // Search via pinyin initials
        let pinyinSearch = SilkProLiveView.filteredChannels(
            from: all,
            filter: .all,
            hiddenGroups: ["购物频道"],
            searchQuery: "hnws"
        )
        XCTAssertEqual(pinyinSearch.map(\.id), ["ch2"])

        // Unpin toggles back cleanly
        XCTAssertTrue(SilkProLiveView.togglePinGroup("卫视频道", pinnedGroups: pinned).isEmpty)
    }

    func testResetAllHiddenLiveChannelsPersistsInSQLite() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir(prefix: "SilkLiveM3Reset")
        let dbURL = tempDir.appendingPathComponent("live_m3.sqlite")
        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)

        let playlist = """
        #EXTM3U
        #EXTINF:-1 group-title="央视频道",CCTV-1
        https://example.invalid/cctv1.m3u8
        #EXTINF:-1 group-title="卫视频道",北京卫视
        https://example.invalid/btv1.m3u8
        """
        _ = try await engine.importLivePlaylistText(sourceName: "M3 Test", content: playlist)
        XCTAssertEqual(engine.liveChannels.count, 2)

        for ch in engine.liveChannels {
            await engine.setLiveChannelHidden(channelId: ch.id, isHidden: true)
        }
        XCTAssertTrue(engine.liveChannels.allSatisfy(\.isHidden))

        await engine.resetAllHiddenLiveChannels()
        XCTAssertTrue(engine.liveChannels.allSatisfy { !$0.isHidden })

        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()
        XCTAssertEqual(reloaded.liveChannels.count, 2)
        XCTAssertTrue(reloaded.liveChannels.allSatisfy { !$0.isHidden })
    }
}
