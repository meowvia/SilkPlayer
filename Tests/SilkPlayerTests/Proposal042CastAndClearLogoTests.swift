import XCTest
@testable import SilkPlayer
import SilkCoreKit

@MainActor
final class Proposal042CastAndClearLogoTests: XCTestCase {
    private var isCIMockEnvironment: Bool {
        #if GITHUB_ACTIONS
        return true
        #else
        return ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != nil
        #endif
    }

    func testCreditPersonAndRecordClearLogoFallbackAndOrdering() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Proposal042ModelTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let backdropCacheDir = tempDir.appendingPathComponent("Caches/SilkPlayer/Backdrops", isDirectory: true)
        let castCacheDir = tempDir.appendingPathComponent("Caches/SilkPlayer/Cast", isDirectory: true)
        let logoCacheDir = tempDir.appendingPathComponent("Caches/SilkPlayer/ClearLogos", isDirectory: true)
        try FileManager.default.createDirectory(at: backdropCacheDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: castCacheDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: logoCacheDir, withIntermediateDirectories: true)

        let cachedBackdrop = backdropCacheDir.appendingPathComponent("27205_backdrop.jpg")
        let cachedAvatar = castCacheDir.appendingPathComponent("person_100.jpg")
        let cachedLogo = logoCacheDir.appendingPathComponent("27205_clearlogo.png")
        try Data("backdrop".utf8).write(to: cachedBackdrop)
        try Data("avatar".utf8).write(to: cachedAvatar)
        try Data("logo".utf8).write(to: cachedLogo)

        let remoteBackdrop = "https://silkplayer.com/api/poster?path=/backdrop27205.jpg&size=w780"
        let remoteAvatar = "https://silkplayer.com/api/poster?path=/avatar100.jpg&size=w185"
        let remoteLogo = "https://silkplayer.com/api/poster?path=/logo27205.png&size=w500"

        let cast1 = SilkMediaCreditPerson(
            tmdbPersonId: 100,
            name: "Leonardo DiCaprio",
            character: "Dom Cobb",
            roleKind: .cast,
            profileUrl: remoteAvatar,
            profilePath: cachedAvatar.path
        )
        let director1 = SilkMediaCreditPerson(
            tmdbPersonId: 525,
            name: "Christopher Nolan",
            character: nil,
            roleKind: .director,
            profileUrl: "https://silkplayer.com/api/poster?path=/nolan.jpg&size=w185"
        )
        let directorDup = SilkMediaCreditPerson(
            tmdbPersonId: 525,
            name: "Christopher Nolan",
            character: nil,
            roleKind: .director
        )

        XCTAssertTrue(cast1.hasValidLocalProfile)
        XCTAssertEqual(cast1.effectiveProfileSource, cachedAvatar.path)

        try FileManager.default.removeItem(at: cachedAvatar)
        XCTAssertFalse(cast1.hasValidLocalProfile)
        XCTAssertEqual(cast1.effectiveProfileSource, remoteAvatar)

        let record = SilkMediaLibraryRecord(
            sourceId: "src-1",
            path: "/tmp/Inception.2010.mkv",
            fileName: "Inception.2010.mkv",
            title: "Inception",
            kind: .movie,
            tmdbId: 27205,
            backdropPath: cachedBackdrop.path,
            backdropUrl: remoteBackdrop,
            clearLogoPath: cachedLogo.path,
            clearLogoUrl: remoteLogo,
            credits: [cast1, director1, directorDup]
        )

        XCTAssertTrue(record.hasValidLocalBackdrop)
        XCTAssertEqual(record.effectiveBackdropSource, cachedBackdrop.path)
        XCTAssertTrue(record.hasValidLocalClearLogo)
        XCTAssertEqual(record.effectiveClearLogoSource, cachedLogo.path)

        try FileManager.default.removeItem(at: cachedBackdrop)
        try FileManager.default.removeItem(at: cachedLogo)
        XCTAssertFalse(record.hasValidLocalBackdrop)
        XCTAssertEqual(record.effectiveBackdropSource, remoteBackdrop)
        XCTAssertFalse(record.hasValidLocalClearLogo)
        XCTAssertEqual(record.effectiveClearLogoSource, remoteLogo)

        XCTAssertEqual(record.directorNames, ["Christopher Nolan"])
        XCTAssertEqual(record.castMembers.map(\.name), ["Leonardo DiCaprio"])
        XCTAssertEqual(record.orderedCreditsForDisplay.map(\.name), ["Christopher Nolan", "Leonardo DiCaprio"])

        // Codable round-trip check
        let encoded = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(SilkMediaLibraryRecord.self, from: encoded)
        XCTAssertEqual(decoded.clearLogoUrl, remoteLogo)
        XCTAssertEqual(decoded.credits, [cast1, director1, directorDup])
    }

    func testEdgeDetailPayloadDecodingAndCreditsBuilding() throws {
        let json = """
        {
          "ok": true,
          "tmdb_id": 27205,
          "title": "盗梦空间",
          "media_type": "movie",
          "year": 2010,
          "genres": ["动作", "科幻"],
          "overview": "Dream heist",
          "poster_url": "https://silkplayer.com/api/poster?path=/poster.jpg&size=w500",
          "clear_logo_path": "/clearlogo.png",
          "clear_logo_url": "https://silkplayer.com/api/poster?path=/clearlogo.png&size=w500",
          "directors": [
            {
              "tmdb_person_id": 525,
              "name": "Christopher Nolan",
              "role": "Director",
              "profile_path": "/nolan.jpg",
              "profile_url": "https://silkplayer.com/api/poster?path=/nolan.jpg&size=w185"
            },
            {
              "tmdb_person_id": 525,
              "name": "Christopher Nolan",
              "role": "Director"
            }
          ],
          "cast": [
            {
              "tmdb_person_id": 6193,
              "name": "Leonardo DiCaprio",
              "character": "Dom Cobb",
              "profile_path": "/leo.jpg",
              "profile_url": "https://silkplayer.com/api/poster?path=/leo.jpg&size=w185"
            },
            {
              "tmdb_person_id": 24045,
              "name": "Joseph Gordon-Levitt",
              "character": "Arthur",
              "profile_path": null,
              "profile_url": null
            }
          ],
          "rating": 8.4
        }
        """

        let detail = try XCTUnwrap(SilkMetadataScraperService.parseEdgeDetailResponse(from: Data(json.utf8)))
        XCTAssertEqual(detail.clearLogoUrl, "https://silkplayer.com/api/poster?path=/clearlogo.png&size=w500")

        let credits = SilkMetadataScraperService.buildCredits(from: detail)
        XCTAssertEqual(credits.count, 3)
        XCTAssertEqual(credits[0].roleKind, .director)
        XCTAssertEqual(credits[0].name, "Christopher Nolan")
        XCTAssertEqual(credits[1].roleKind, .cast)
        XCTAssertEqual(credits[1].name, "Leonardo DiCaprio")
        XCTAssertEqual(credits[1].character, "Dom Cobb")
        XCTAssertEqual(credits[2].name, "Joseph Gordon-Levitt")
        XCTAssertNil(credits[2].profileUrl)

        let logoFilename = SilkMetadataScraperService.stableImageCacheFilename(
            preferredKey: "27205_clearlogo",
            urlString: detail.clearLogoUrl ?? "",
            defaultExtension: "png"
        )
        XCTAssertEqual(logoFilename, "27205_clearlogo.png")

        // Backward compatibility with legacy detail payload missing clear_logo_url & credits
        let legacyJSON = """
        {
          "ok": true,
          "tmdb_id": 27205,
          "title": "盗梦空间",
          "genres": ["动作"]
        }
        """
        let legacy = try XCTUnwrap(SilkMetadataScraperService.parseEdgeDetailResponse(from: Data(legacyJSON.utf8)))
        XCTAssertNil(legacy.clearLogoUrl)
        XCTAssertTrue(SilkMetadataScraperService.buildCredits(from: legacy).isEmpty)
    }

    func testNFOParserExtractsDirectorsActorsAndClearLogo() throws {
        try XCTSkipIf(isCIMockEnvironment, "Real SilkNFOParser requires SilkCoreKit binary framework.")

        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <movie>
          <title>盗梦空间</title>
          <year>2010</year>
          <tmdbid>27205</tmdbid>
          <director>Christopher Nolan</director>
          <director>Christopher Nolan</director>
          <thumb aspect="clearlogo">https://silkplayer.com/api/poster?path=/inception_logo.png&amp;size=w500</thumb>
          <fanart><thumb>https://silkplayer.com/api/poster?path=/inception_backdrop.jpg&amp;size=w780</thumb></fanart>
          <actor>
            <name>Leonardo DiCaprio</name>
            <role>Dom Cobb</role>
            <thumb>https://silkplayer.com/api/poster?path=/leo.jpg&amp;size=w185</thumb>
          </actor>
          <actor>
            <name>Marion Cotillard</name>
            <role>Mal</role>
          </actor>
        </movie>
        """

        let parsed = SilkNFOParser.parse(content: xml)
        XCTAssertEqual(parsed.tmdbId, 27205)
        XCTAssertEqual(parsed.backdropUrl, "https://silkplayer.com/api/poster?path=/inception_backdrop.jpg&size=w780")
        XCTAssertEqual(parsed.clearLogoUrl, "https://silkplayer.com/api/poster?path=/inception_logo.png&size=w500")
        XCTAssertEqual(parsed.credits.count, 3)
        XCTAssertEqual(parsed.credits[0].roleKind, .director)
        XCTAssertEqual(parsed.credits[0].name, "Christopher Nolan")
        XCTAssertEqual(parsed.credits[1].roleKind, .cast)
        XCTAssertEqual(parsed.credits[1].name, "Leonardo DiCaprio")
        XCTAssertEqual(parsed.credits[1].character, "Dom Cobb")
        XCTAssertEqual(parsed.credits[1].profileUrl, "https://silkplayer.com/api/poster?path=/leo.jpg&size=w185")
        XCTAssertEqual(parsed.credits[2].name, "Marion Cotillard")
        XCTAssertEqual(parsed.credits[2].character, "Mal")
    }

    func testSQLitePersistenceSeriesPropagationAndCacheSelfHealing() async throws {
        try XCTSkipIf(isCIMockEnvironment, "SQLite Pro media library persistence test requires real SilkCoreKit binary framework.")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Proposal042SQLiteTest-\(UUID().uuidString)", isDirectory: true)
        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let rootDir = tempDir.appendingPathComponent("MediaRoot", isDirectory: true)
        let movieDir = rootDir.appendingPathComponent("电影/Inception", isDirectory: true)
        let sidecarDir = rootDir.appendingPathComponent("电影/Dune", isDirectory: true)
        let seriesDir = rootDir.appendingPathComponent("电视剧/三体", isDirectory: true)
        for dir in [movieDir, sidecarDir, seriesDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let movieFile = movieDir.appendingPathComponent("Inception.2010.mkv")
        let sidecarMovie = sidecarDir.appendingPathComponent("Dune.2021.mkv")
        let sidecarLogo = sidecarDir.appendingPathComponent("clearlogo.png")
        let ep1 = seriesDir.appendingPathComponent("ThreeBody.S01E01.mkv")
        let ep2 = seriesDir.appendingPathComponent("ThreeBody.S01E02.mkv")
        for f in [movieFile, sidecarMovie, sidecarLogo, ep1, ep2] {
            try Data("fixture".utf8).write(to: f)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: rootDir, displayName: "Proposal042Root")
        XCTAssertEqual(engine.items.count, 4)

        let fakeLogoCacheDir = tempDir.appendingPathComponent("Caches/SilkPlayer/ClearLogos", isDirectory: true)
        let fakeCastCacheDir = tempDir.appendingPathComponent("Caches/SilkPlayer/Cast", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeLogoCacheDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fakeCastCacheDir, withIntermediateDirectories: true)

        let cachedMovieLogo = fakeLogoCacheDir.appendingPathComponent("27205_clearlogo.png")
        let cachedSeriesLogo = fakeLogoCacheDir.appendingPathComponent("135934_clearlogo.png")
        let cachedActorAvatar = fakeCastCacheDir.appendingPathComponent("person_6193.jpg")
        try Data("png".utf8).write(to: cachedMovieLogo)
        try Data("png".utf8).write(to: cachedSeriesLogo)
        try Data("jpg".utf8).write(to: cachedActorAvatar)

        let remoteMovieLogo = "https://silkplayer.com/api/poster?path=/inception_logo.png&size=w500"
        let remoteSeriesLogo = "https://silkplayer.com/api/poster?path=/threebody_logo.png&size=w500"
        let remoteActorUrl = "https://silkplayer.com/api/poster?path=/leo.jpg&size=w185"

        let movieCredits = [
            SilkMediaCreditPerson(tmdbPersonId: 525, name: "Christopher Nolan", roleKind: .director),
            SilkMediaCreditPerson(
                tmdbPersonId: 6193,
                name: "Leonardo DiCaprio",
                character: "Dom Cobb",
                roleKind: .cast,
                profileUrl: remoteActorUrl,
                profilePath: cachedActorAvatar.path
            )
        ]
        let seriesCredits = [
            SilkMediaCreditPerson(tmdbPersonId: 9001, name: "张鲁一", character: "汪淼", roleKind: .cast)
        ]

        await engine.updateRecordMetadata(
            path: movieFile.path,
            genres: ["科幻"],
            overview: "Dream heist",
            releaseYear: 2010,
            rating: 8.4,
            tmdbId: 27205,
            posterUrl: nil,
            clearLogoUrl: remoteMovieLogo,
            localClearLogoPath: cachedMovieLogo.path,
            credits: movieCredits
        )

        await engine.updateRecordMetadata(
            path: ep1.path,
            genres: ["科幻"],
            overview: "Three-Body Problem",
            releaseYear: 2023,
            rating: 8.7,
            tmdbId: 135934,
            posterUrl: nil,
            clearLogoUrl: remoteSeriesLogo,
            localClearLogoPath: cachedSeriesLogo.path,
            credits: seriesCredits
        )

        // Ep2 should inherit series ClearLogo & credits (heavy credits loaded on demand)
        let ep2Record = try XCTUnwrap(engine.items.first(where: { $0.path == ep2.path }))
        XCTAssertEqual(ep2Record.clearLogoUrl, remoteSeriesLogo)
        XCTAssertEqual(ep2Record.clearLogoPath, cachedSeriesLogo.path)
        XCTAssertTrue(ep2Record.hasStoredCredits)
        let ep2Detail = await engine.loadDetailFields(for: ep2Record)
        XCTAssertEqual(ep2Detail.credits.map(\.name), ["张鲁一"])

        // Sidecar movie should pick up local clearlogo.png automatically
        let sidecarRecord = try XCTUnwrap(engine.items.first(where: { $0.path == sidecarMovie.path }))
        XCTAssertEqual(sidecarRecord.clearLogoPath, sidecarLogo.path)
        XCTAssertTrue(sidecarRecord.hasValidLocalClearLogo)

        // Delete cached files from Caches/SilkPlayer/... and verify SQLite self-healing on reload
        try FileManager.default.removeItem(at: cachedMovieLogo)
        try FileManager.default.removeItem(at: cachedActorAvatar)

        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()

        let healedMovie = try XCTUnwrap(reloaded.items.first(where: { $0.path == movieFile.path }))
        XCTAssertNil(healedMovie.clearLogoPath)
        XCTAssertEqual(healedMovie.effectiveClearLogoSource, remoteMovieLogo)
        XCTAssertTrue(healedMovie.hasStoredCredits)
        XCTAssertFalse(healedMovie.isDetailLoaded)
        XCTAssertTrue(healedMovie.credits.isEmpty)
        let healedDetail = await reloaded.loadDetailFields(for: healedMovie)
        var hydratedMovie = healedMovie
        hydratedMovie.overview = healedDetail.overview
        hydratedMovie.credits = healedDetail.credits
        XCTAssertEqual(hydratedMovie.directorNames, ["Christopher Nolan"])
        let healedActor = try XCTUnwrap(hydratedMovie.castMembers.first)
        XCTAssertNil(healedActor.profilePath)
        XCTAssertEqual(healedActor.effectiveProfileSource, remoteActorUrl)

        let healedSidecar = try XCTUnwrap(reloaded.items.first(where: { $0.path == sidecarMovie.path }))
        XCTAssertEqual(healedSidecar.clearLogoPath, sidecarLogo.path)
    }
}
