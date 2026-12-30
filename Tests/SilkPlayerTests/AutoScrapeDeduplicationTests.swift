import XCTest
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class AutoScrapeDeduplicationTests: XCTestCase {
    private var isCIMockEnvironment: Bool {
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkAutoScrapeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    private func makeMockSession(
        handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    ) -> URLSession {
        MockScraperURLProtocol.setHandler(handler)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockScraperURLProtocol.self]
        return URLSession(configuration: config)
    }

    override func tearDown() {
        MockScraperURLProtocol.setHandler(nil)
        super.tearDown()
    }

    func testSelectAutoScrapeCandidatesSkipsPreviouslyAttemptedRecords() {
        let localSource = SilkLibrarySource(
            id: "local-1",
            kind: .local,
            displayName: "Local Movies",
            path: "/Volumes/Movies"
        )
        let jellyfinSource = SilkLibrarySource(
            id: "jf-1",
            kind: .jellyfin,
            displayName: "Jellyfin",
            path: "http://localhost:8096"
        )

        let attemptedNoResult = SilkMediaLibraryRecord(
            sourceId: localSource.id,
            path: "/Volumes/Movies/DemoNoMatch.mkv",
            fileName: "DemoNoMatch.mkv",
            title: "DemoNoMatch",
            kind: .movie,
            autoScrapeAttemptedAt: 1_700_000_000
        )
        let attemptedEmptyCredits = SilkMediaLibraryRecord(
            sourceId: localSource.id,
            path: "/Volumes/Movies/DocShort.mkv",
            fileName: "DocShort.mkv",
            title: "DocShort",
            kind: .movie,
            tmdbId: 999001,
            posterUrl: "https://example.com/poster.jpg",
            credits: [],
            autoScrapeAttemptedAt: 1_700_000_000
        )
        let neverAttemptedMissing = SilkMediaLibraryRecord(
            sourceId: localSource.id,
            path: "/Volumes/Movies/NeverScraped.mkv",
            fileName: "NeverScraped.mkv",
            title: "NeverScraped",
            kind: .movie,
            autoScrapeAttemptedAt: 0
        )
        let newlyAddedMissing = SilkMediaLibraryRecord(
            sourceId: localSource.id,
            path: "/Volumes/Movies/NewArrival.mkv",
            fileName: "NewArrival.mkv",
            title: "NewArrival",
            kind: .movie,
            autoScrapeAttemptedAt: 1_700_000_000
        )
        let newlyAddedComplete = SilkMediaLibraryRecord(
            sourceId: localSource.id,
            path: "/Volumes/Movies/Complete.mkv",
            fileName: "Complete.mkv",
            title: "Complete",
            kind: .movie,
            tmdbId: 123,
            posterUrl: "https://example.com/complete.jpg",
            credits: [SilkMediaCreditPerson(tmdbPersonId: 1, name: "Alice", roleKind: .cast)],
            autoScrapeAttemptedAt: 0
        )
        let audioItem = SilkMediaLibraryRecord(
            sourceId: localSource.id,
            path: "/Volumes/Movies/Track01.flac",
            fileName: "Track01.flac",
            title: "Track 01",
            kind: .audio,
            autoScrapeAttemptedAt: 0
        )
        let mediaServerItem = SilkMediaLibraryRecord(
            sourceId: jellyfinSource.id,
            path: "jellyfin://item/1",
            fileName: "RemoteMovie.mkv",
            title: "RemoteMovie",
            kind: .movie,
            autoScrapeAttemptedAt: 0
        )

        let selected = SilkMediaLibraryEngine.selectAutoScrapeCandidates(
            items: [
                attemptedNoResult,
                attemptedEmptyCredits,
                neverAttemptedMissing,
                newlyAddedMissing,
                newlyAddedComplete,
                audioItem,
                mediaServerItem
            ],
            sources: [localSource, jellyfinSource],
            newlyAddedPaths: [newlyAddedMissing.path, newlyAddedComplete.path]
        )

        XCTAssertEqual(
            Set(selected.map(\.path)),
            Set([neverAttemptedMissing.path, newlyAddedMissing.path])
        )
    }

    func testDefinitiveNoResultIsPersistedAndManualScrapeStillWorks() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let mediaDir = tempDir.appendingPathComponent("Videos", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let clipURL = mediaDir.appendingPathComponent("NoResultClip.mkv")
        try Data("clip".utf8).write(to: clipURL)

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: mediaDir, displayName: "Videos")
        XCTAssertEqual(engine.items.count, 1)
        XCTAssertEqual(engine.items[0].autoScrapeAttemptedAt, 0)

        let counter = RequestCounter()
        let scraper = SilkMetadataScraperService.shared
        scraper.libraryEngineOverride = engine
        scraper.sessionOverride = makeMockSession { req in
            counter.increment()
            let res = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            let body = Data(#"{"ok":true,"total_results":0,"results":[]}"#.utf8)
            return (res, body)
        }
        defer {
            scraper.libraryEngineOverride = nil
            scraper.sessionOverride = nil
        }

        await scraper.scrapeBatch(records: engine.items, forceAll: false)
        XCTAssertGreaterThan(counter.value, 0)

        // Reload engine to simulate app restart
        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()
        let reloadedItem = try XCTUnwrap(reloaded.items.first)
        XCTAssertGreaterThan(reloadedItem.autoScrapeAttemptedAt, 0)

        // Rescan must preserve autoScrapeAttemptedAt and skip previously attempted records
        await reloaded.rescanAll()
        let afterRescanItem = try XCTUnwrap(reloaded.items.first)
        XCTAssertGreaterThan(afterRescanItem.autoScrapeAttemptedAt, 0)
        XCTAssertTrue(
            SilkMediaLibraryEngine.selectAutoScrapeCandidates(
                items: reloaded.items,
                sources: reloaded.sources,
                newlyAddedPaths: []
            ).isEmpty
        )

        // Manual "Match Missing" (forceAll: false) and "Rematch" (forceAll: true) must still query TMDB
        scraper.libraryEngineOverride = reloaded
        let countBeforeManual = counter.value
        await scraper.scrapeBatch(records: reloaded.items, forceAll: false)
        XCTAssertGreaterThan(counter.value, countBeforeManual)

        let countBeforeRematch = counter.value
        await scraper.scrapeBatch(records: reloaded.items, forceAll: true)
        XCTAssertGreaterThan(counter.value, countBeforeRematch)
    }

    func testEmptyCreditsDetailIsPersistedAndSkippedAfterReload() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let mediaDir = tempDir.appendingPathComponent("Movies", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let docURL = mediaDir.appendingPathComponent("DocShort.mkv")
        try Data("doc".utf8).write(to: docURL)

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: mediaDir, displayName: "Movies")
        let item = try XCTUnwrap(engine.items.first)

        await engine.updateRecordMetadata(
            path: item.path,
            genres: ["Documentary"],
            overview: "A short documentary.",
            releaseYear: 2024,
            rating: 7.0,
            tmdbId: 999001,
            posterUrl: "https://example.com/doc.jpg",
            credits: []
        )

        let scraper = SilkMetadataScraperService.shared
        scraper.libraryEngineOverride = engine
        scraper.sessionOverride = makeMockSession { req in
            let res = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            let body = Data(#"{"ok":true,"tmdb_id":999001,"title":"DocShort","media_type":"movie","cast":[],"directors":[]}"#.utf8)
            return (res, body)
        }
        defer {
            scraper.libraryEngineOverride = nil
            scraper.sessionOverride = nil
        }

        await scraper.scrapeBatch(records: engine.items, forceAll: false)

        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()
        let reloadedItem = try XCTUnwrap(reloaded.items.first)
        XCTAssertTrue(reloadedItem.credits.isEmpty)
        XCTAssertGreaterThan(reloadedItem.autoScrapeAttemptedAt, 0)
        XCTAssertTrue(
            SilkMediaLibraryEngine.selectAutoScrapeCandidates(
                items: reloaded.items,
                sources: reloaded.sources,
                newlyAddedPaths: []
            ).isEmpty
        )
    }

    func testNetworkFailureDoesNotMarkRecordAsAttempted() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let mediaDir = tempDir.appendingPathComponent("Movies", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let clipURL = mediaDir.appendingPathComponent("TransientFail.mkv")
        try Data("video".utf8).write(to: clipURL)

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: mediaDir, displayName: "Movies")

        let scraper = SilkMetadataScraperService.shared
        scraper.libraryEngineOverride = engine
        scraper.sessionOverride = makeMockSession { req in
            let res = HTTPURLResponse(url: req.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
            return (res, Data())
        }
        defer {
            scraper.libraryEngineOverride = nil
            scraper.sessionOverride = nil
        }

        await scraper.scrapeBatch(records: engine.items, forceAll: false)

        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()
        let reloadedItem = try XCTUnwrap(reloaded.items.first)
        XCTAssertEqual(reloadedItem.autoScrapeAttemptedAt, 0)
        XCTAssertEqual(
            SilkMediaLibraryEngine.selectAutoScrapeCandidates(
                items: reloaded.items,
                sources: reloaded.sources,
                newlyAddedPaths: []
            ).map(\.path),
            [reloadedItem.path]
        )
    }

    func testSeriesNoResultPropagatesAttemptedStateToSiblings() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let showDir = tempDir.appendingPathComponent("Shows/ObscureShow", isDirectory: true)
        try FileManager.default.createDirectory(at: showDir, withIntermediateDirectories: true)

        for ep in 1...3 {
            let fileURL = showDir.appendingPathComponent("ObscureShow.S01E0\(ep).mkv")
            try Data("ep\(ep)".utf8).write(to: fileURL)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(
            url: tempDir.appendingPathComponent("Shows", isDirectory: true),
            displayName: "Shows"
        )
        XCTAssertEqual(engine.items.count, 3)

        let scraper = SilkMetadataScraperService.shared
        scraper.libraryEngineOverride = engine
        scraper.sessionOverride = makeMockSession { req in
            let res = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            let body = Data(#"{"ok":true,"total_results":0,"results":[]}"#.utf8)
            return (res, body)
        }
        defer {
            scraper.libraryEngineOverride = nil
            scraper.sessionOverride = nil
        }

        await scraper.scrapeBatch(records: engine.items, forceAll: false)

        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()
        XCTAssertEqual(reloaded.items.count, 3)
        XCTAssertTrue(reloaded.items.allSatisfy { $0.autoScrapeAttemptedAt > 0 })
        XCTAssertTrue(
            SilkMediaLibraryEngine.selectAutoScrapeCandidates(
                items: reloaded.items,
                sources: reloaded.sources,
                newlyAddedPaths: []
            ).isEmpty
        )
    }

    func testDetailFailureBackoffBlocksImmediateRetryWithoutMarkingAttemptedOnFirstFailure() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let mediaDir = tempDir.appendingPathComponent("Movies", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let clipURL = mediaDir.appendingPathComponent("DetailFailMovie.mkv")
        try Data("video".utf8).write(to: clipURL)

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: mediaDir, displayName: "Movies")
        let item = try XCTUnwrap(engine.items.first)
        let uniqueTMDBId = Int.random(in: 800_000_000...899_999_999)

        await engine.updateRecordMetadata(
            path: item.path,
            genres: ["Drama"],
            overview: nil,
            releaseYear: 2024,
            rating: 7.5,
            tmdbId: uniqueTMDBId,
            posterUrl: "https://example.com/poster.jpg",
            credits: nil
        )
        let seededItem = try XCTUnwrap(engine.items.first)

        let detailCounter = RequestCounter()
        let scraper = SilkMetadataScraperService.shared
        scraper.libraryEngineOverride = engine
        scraper.sessionOverride = makeMockSession { req in
            let urlStr = req.url?.absoluteString ?? ""
            if urlStr.contains("/detail") || urlStr.contains("tmdb_id=") {
                detailCounter.increment()
                let res = HTTPURLResponse(url: req.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
                return (res, Data())
            }
            detailCounter.increment()
            let res = HTTPURLResponse(url: req.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
            return (res, Data())
        }
        defer {
            scraper.libraryEngineOverride = nil
            scraper.sessionOverride = nil
        }

        _ = await scraper.enrichDetailMetadataIfNeeded(for: seededItem)
        let afterFirstAttempt = detailCounter.value
        XCTAssertGreaterThanOrEqual(afterFirstAttempt, 1)

        // Immediate retry must be suppressed by the 60s detail failure backoff window.
        let secondOutcome = await scraper.enrichDetailMetadataIfNeeded(for: seededItem)
        XCTAssertFalse(secondOutcome)
        XCTAssertEqual(detailCounter.value, afterFirstAttempt)

        // First detail failure must not permanently mark autoScrapeAttemptedAt before hitting the 3-failure cap.
        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()
        let reloadedItem = try XCTUnwrap(reloaded.items.first)
        XCTAssertEqual(reloadedItem.autoScrapeAttemptedAt, 0)
    }
}

private final class RequestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.withLock { count }
    }

    func increment() {
        lock.withLock { count += 1 }
    }
}

private final class MockScraperURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    static func setHandler(_ newHandler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?) {
        lock.withLock {
            handler = newHandler
        }
    }

    private static func currentHandler() -> (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))? {
        lock.withLock { handler }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.currentHandler() else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
