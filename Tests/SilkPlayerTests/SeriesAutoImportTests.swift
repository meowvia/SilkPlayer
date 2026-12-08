import Foundation
import XCTest
@testable import SilkPlayer

final class SeriesAutoImportTests: XCTestCase {

    private func makeTempDirectory() throws -> URL {
        let baseTmp = FileManager.default.temporaryDirectory.path
        let realTmp: URL
        if let resolved = realpath(baseTmp, nil) {
            defer { free(resolved) }
            realTmp = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
        } else {
            realTmp = FileManager.default.temporaryDirectory
        }
        let dir = realTmp.appendingPathComponent("SilkSeriesAutoImport_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func touchFile(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data("test".utf8))
    }

    func testSeriesEpisodeSignatureDetectionAndFalsePositiveRejection() {
        let s1 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "Breaking.Bad.S01E01.Pilot.1080p.mkv")
        let s2 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "Breaking.Bad.S01E02.Cats.in.the.Bag.720p.mp4")
        XCTAssertNotNil(s1)
        XCTAssertNotNil(s2)
        XCTAssertEqual(s1?.seriesKey, s2?.seriesKey)
        XCTAssertEqual(s1?.season, 1)
        XCTAssertEqual(s1?.episode, 1)
        XCTAssertEqual(s2?.episode, 2)
        XCTAssertEqual(s1?.isExplicitMarker, true)

        let cn1 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "繁花第01集.mp4")
        let cn2 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "繁花第12集.mp4")
        XCTAssertEqual(cn1?.seriesKey, "繁花")
        XCTAssertEqual(cn1?.seriesKey, cn2?.seriesKey)
        XCTAssertEqual(cn1?.episode, 1)
        XCTAssertEqual(cn2?.episode, 12)

        let ep1 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "Show.EP03.mkv")
        let ep2 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "Show.E04.1080p.mkv")
        XCTAssertEqual(ep1?.seriesKey, "show")
        XCTAssertEqual(ep1?.seriesKey, ep2?.seriesKey)
        XCTAssertEqual(ep1?.episode, 3)
        XCTAssertEqual(ep2?.episode, 4)

        let anime1 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "[Fansub] Frieren - 01 [1080p].mkv")
        let anime2 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "[Fansub] Frieren - 02 [1080p].mkv")
        XCTAssertNotNil(anime1)
        XCTAssertEqual(anime1?.seriesKey, anime2?.seriesKey)
        XCTAssertEqual(anime1?.episode, 1)
        XCTAssertEqual(anime2?.episode, 2)

        let seq1 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "璀璨之城01.mp4")
        let seq2 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "璀璨之城04.1080p.mp4")
        XCTAssertEqual(seq1?.seriesKey, "璀璨之城")
        XCTAssertEqual(seq1?.seriesKey, seq2?.seriesKey)
        XCTAssertEqual(seq1?.isExplicitMarker, false)
        XCTAssertEqual(seq2?.episode, 4)

        let trilogy1 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "Toy.Story.1.1080p.mkv")
        let trilogy2 = MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "Toy.Story.2.2160p.mkv")
        XCTAssertEqual(trilogy1?.seriesKey, "toy story")
        XCTAssertEqual(trilogy1?.seriesKey, trilogy2?.seriesKey)

        // Screen recordings, dates, timestamps, camera clips, and standalone movies must be rejected
        XCTAssertNil(MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "Screen Recording 2026-12-01 at 18.30.05.mov"))
        XCTAssertNil(MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "屏幕录制 2026-12-01 18.30.05.mov"))
        XCTAssertNil(MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "录屏 01.mov"))
        XCTAssertNil(MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "2026-12-01.mp4"))
        XCTAssertNil(MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "20261201_183005.mp4"))
        XCTAssertNil(MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "IMG_001.MOV"))
        XCTAssertNil(MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "Inception.2010.1080p.BluRay.x265.mkv"))
        XCTAssertNil(MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "Blade Runner 2049.mkv"))
        XCTAssertNil(MediaFilenameSanitizer.extractSeriesEpisodeSignature(from: "01.mp4"))
    }

    func testExpandImportPathsSingleSeriesVideoInSingleDirectoryLevel() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let e01 = root.appendingPathComponent("Show.S01E01.Zebra.1080p.mkv")
        let e02 = root.appendingPathComponent("Show.S01E02.Apple.720p.mp4")
        let e10 = root.appendingPathComponent("Show.S01E10.Finale.mkv")
        let sub = root.appendingPathComponent("Show.S01E03.srt")
        let otherShow = root.appendingPathComponent("OtherShow.S01E01.mkv")
        let movie = root.appendingPathComponent("RandomMovie.mkv")
        let screenRec = root.appendingPathComponent("Screen Recording 2026-12-01 at 10.00.00.mov")
        let nested = root.appendingPathComponent("Season 1/Show.S01E04.Nested.mkv")

        for url in [e01, e02, e10, sub, otherShow, movie, screenRec, nested] {
            try touchFile(url)
        }

        let expansion = PlayerWindowManager.expandImportPaths([e02.path])
        XCTAssertTrue(expansion.didExpandSeries)
        XCTAssertEqual(expansion.preferredPlayPath, e02.path)
        XCTAssertEqual(expansion.paths, [e01.path, e02.path, e10.path])
    }

    func testExpandImportPathsBoundariesAndNonTriggers() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let lonelyEp = root.appendingPathComponent("LonelyShow.S01E01.mkv")
        let movie1 = root.appendingPathComponent("Inception.2010.1080p.mkv")
        let movie2 = root.appendingPathComponent("Dune.2024.1080p.mkv")
        let rec1 = root.appendingPathComponent("录屏 01.mov")
        let rec2 = root.appendingPathComponent("录屏 02.mov")
        let audio1 = root.appendingPathComponent("Album 01.mp3")
        let audio2 = root.appendingPathComponent("Album 02.mp3")
        let seq1 = root.appendingPathComponent("璀璨之城01.mp4")
        let seq2 = root.appendingPathComponent("璀璨之城02.mp4")
        let seq3 = root.appendingPathComponent("璀璨之城03.mp4")
        let nested = root.appendingPathComponent("Extra/Other.mp4")

        for url in [lonelyEp, movie1, movie2, rec1, rec2, audio1, audio2, seq1, seq2, seq3, nested] {
            try touchFile(url)
        }

        // Only 1 matching episode in folder (< 2 episodes) -> no series expansion
        let lonelyRes = PlayerWindowManager.expandImportPaths([lonelyEp.path])
        XCTAssertFalse(lonelyRes.didExpandSeries)
        XCTAssertEqual(lonelyRes.paths, [lonelyEp.path])

        // Standalone movie -> no series expansion
        let movieRes = PlayerWindowManager.expandImportPaths([movie1.path])
        XCTAssertFalse(movieRes.didExpandSeries)
        XCTAssertEqual(movieRes.paths, [movie1.path])

        // Screen recordings -> no series expansion
        let recRes = PlayerWindowManager.expandImportPaths([rec1.path])
        XCTAssertFalse(recRes.didExpandSeries)
        XCTAssertEqual(recRes.paths, [rec1.path])

        // Audio single file -> no series expansion
        let audioRes = PlayerWindowManager.expandImportPaths([audio1.path])
        XCTAssertFalse(audioRes.didExpandSeries)
        XCTAssertEqual(audioRes.paths, [audio1.path])

        // Multi-file selection -> preserves exact selected list without expanding seq3
        let multiRes = PlayerWindowManager.expandImportPaths([seq2.path, seq1.path])
        XCTAssertFalse(multiRes.didExpandSeries)
        XCTAssertEqual(multiRes.paths, [seq1.path, seq2.path])

        // Folder drop -> preserves recursive directory expansion
        let dirRes = PlayerWindowManager.expandImportPaths([root.path])
        XCTAssertFalse(dirRes.didExpandSeries)
        XCTAssertTrue(dirRes.paths.contains(nested.path))
        XCTAssertTrue(dirRes.paths.contains(movie1.path))
    }

    @MainActor
    func testOpenExternalFilesPreservesSelectedEpisode() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let e01 = root.appendingPathComponent("Drama.EP01.mp4")
        let e02 = root.appendingPathComponent("Drama.EP02.mp4")
        let e03 = root.appendingPathComponent("Drama.EP03.mp4")
        for url in [e01, e02, e03] {
            try touchFile(url)
        }

        let winManager = PlayerWindowManager.shared
        winManager.resetForTesting()
        defer { winManager.resetForTesting() }

        // 1. Session with openPathsHandler (AppShellView flow)
        let session = PlayerWindowSession(id: UUID(), isLoadedProvider: { false })
        var receivedPaths: [String] = []
        var receivedPreferred: String?
        var receivedExpanded = false
        session.openPathsHandler = { paths, preferred, expanded in
            receivedPaths = paths
            receivedPreferred = preferred
            receivedExpanded = expanded
        }
        winManager.registerSession(session)

        winManager.openExternalFiles([e02.path])
        XCTAssertEqual(receivedPaths, [e01.path, e02.path, e03.path])
        XCTAssertEqual(receivedPreferred, e02.path)
        XCTAssertTrue(receivedExpanded)

        // 2. Fallback session with openPathHandler + appendPlaylistHandler only
        winManager.resetForTesting()
        let fallbackSession = PlayerWindowSession(id: UUID(), isLoadedProvider: { false })
        var fallbackOpened: String?
        var fallbackQueued: [String] = []
        fallbackSession.openPathHandler = { fallbackOpened = $0 }
        fallbackSession.appendPlaylistHandler = { fallbackQueued = $0 }
        winManager.registerSession(fallbackSession)

        winManager.openExternalFiles([e02.path])
        XCTAssertEqual(fallbackOpened, e02.path)
        XCTAssertEqual(fallbackQueued, [e01.path, e03.path])
    }

    @MainActor
    func testPlaylistManagerDeduplicatesAndSortsNaturallyOnSeriesMerge() {
        let manager = PlaylistManager()
        let movie = PlaylistItem(path: "/tmp/OtherMovie.mkv", title: "OtherMovie")
        let e10 = PlaylistItem(path: "/tmp/Show.S01E10.mkv", title: "Show S01E10")
        manager.setPlaylist(playlistItems: [movie, e10], startingIndex: 1)
        XCTAssertEqual(manager.currentItem?.path, e10.path)

        let e01 = PlaylistItem(path: "/tmp/Show.S01E01.mkv", title: "Show S01E01")
        let e02 = PlaylistItem(path: "/tmp/Show.S01E02.mkv", title: "Show S01E02")
        let e10Dup = PlaylistItem(path: "/tmp/./Show.S01E10.mkv", title: "Show S01E10")

        manager.appendItems(
            [e01, e02, e10Dup],
            deduplicatingPaths: true,
            sortVideoNaturally: true
        )

        XCTAssertEqual(manager.videoItems.map(\.path), [
            "/tmp/OtherMovie.mkv",
            "/tmp/Show.S01E01.mkv",
            "/tmp/Show.S01E02.mkv",
            "/tmp/Show.S01E10.mkv"
        ])
        XCTAssertEqual(manager.currentItem?.id, e10.id)
        XCTAssertEqual(manager.videoCurrentIndex, 3)
    }
}
