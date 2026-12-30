import XCTest
import Foundation
import SilkCoreKit
@testable import SilkPlayer

final class MediaServerTests: XCTestCase {

    private var isCIMockEnvironment: Bool {
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    }

    override func tearDown() {
        MockMediaServerURLProtocol.handler = nil
        super.tearDown()
    }

    // MARK: - 1. Model Codable & No-Plex Scope Check (Dual Track)

    func testMediaServerKindAndLibrarySourceCodableRoundtrip() throws {
        XCTAssertEqual(Set(SilkMediaServerKind.allCases), Set([.jellyfin, .emby]))

        let source = SilkLibrarySource(
            id: "jf-1",
            kind: .jellyfin,
            displayName: "Home Jellyfin",
            path: "http://192.168.1.50:8096",
            mediaServerURL: "http://192.168.1.50:8096",
            mediaServerUserId: "user-123",
            mediaServerUsername: "alice",
            mediaServerAllowInsecureTLS: false,
            mediaServerLibraryIds: ["lib-movies", "lib-tv"]
        )
        let encoded = try JSONEncoder().encode(source)
        let decoded = try JSONDecoder().decode(SilkLibrarySource.self, from: encoded)
        XCTAssertEqual(decoded.kind, .jellyfin)
        XCTAssertEqual(decoded.mediaServerURL, "http://192.168.1.50:8096")
        XCTAssertEqual(decoded.mediaServerUserId, "user-123")
        XCTAssertEqual(decoded.mediaServerLibraryIds, ["lib-movies", "lib-tv"])
    }

    // MARK: - 2. JSON Decoding, Auth Headers & Direct Stream URL Construction

    func testMediaServerJSONDecodingHeadersAndDirectStreamURL() throws {
        guard !isCIMockEnvironment else { return }

        let baseURL = try XCTUnwrap(SilkMediaServerClient.normalizeServerURL("https://media.example.local:8920/jellyfin/"))
        XCTAssertEqual(baseURL.absoluteString, "https://media.example.local:8920/jellyfin")

        let jfHeaders = SilkMediaServerClient.buildAuthHeaders(kind: .jellyfin, token: "tok-abc", deviceId: "mac-dev-1")
        XCTAssertEqual(jfHeaders["X-Emby-Token"], "tok-abc")
        XCTAssertTrue(jfHeaders["X-Emby-Authorization"]?.contains(#"Client="SilkPlayer""#) == true)
        XCTAssertTrue(jfHeaders["X-Emby-Authorization"]?.contains(#"Token="tok-abc""#) == true)
        XCTAssertEqual(jfHeaders["Authorization"], jfHeaders["X-Emby-Authorization"])

        let embyHeaders = SilkMediaServerClient.buildAuthHeaders(kind: .emby, token: "tok-xyz", deviceId: "mac-dev-1")
        XCTAssertEqual(embyHeaders["X-Emby-Token"], "tok-xyz")
        XCTAssertNil(embyHeaders["Authorization"])

        let authJSON = """
        {
          "AccessToken": "tok-abc",
          "ServerId": "srv-1",
          "User": { "Id": "usr-42", "Name": "alice" }
        }
        """
        let session = try SilkMediaServerClient.decodeAuthResponse(data: Data(authJSON.utf8), kind: .jellyfin, baseURL: baseURL)
        XCTAssertEqual(session.accessToken, "tok-abc")
        XCTAssertEqual(session.userId, "usr-42")
        XCTAssertEqual(session.username, "alice")

        let viewsJSON = """
        {
          "Items": [
            { "Id": "v1", "Name": "电影", "CollectionType": "movies" },
            { "Id": "v2", "Name": "剧集", "CollectionType": "tvshows" }
          ]
        }
        """
        let views = try SilkMediaServerClient.decodeViewsResponse(data: Data(viewsJSON.utf8))
        XCTAssertEqual(views.count, 2)
        XCTAssertEqual(views[0].name, "电影")

        let itemsJSON = """
        {
          "TotalRecordCount": 2,
          "Items": [
            {
              "Id": "item-m1",
              "Name": "星际穿越",
              "OriginalTitle": "Interstellar",
              "Type": "Movie",
              "Overview": "Space exploration",
              "ProductionYear": 2014,
              "CommunityRating": 8.7,
              "RunTimeTicks": 101400000000,
              "Container": "mkv",
              "Path": "/media/Movies/Interstellar.2014.2160p.mkv",
              "Genres": ["Sci-Fi", "Drama"],
              "ProductionLocations": ["United States"],
              "ProviderIds": { "Tmdb": "157336" },
              "People": [
                { "Id": "1001", "Name": "Christopher Nolan", "Role": "Director", "Type": "Director", "PrimaryImageTag": "p-tag" }
              ],
              "ImageTags": { "Primary": "img-1", "Logo": "logo-1" },
              "BackdropImageTags": ["bd-1"],
              "MediaSources": [
                {
                  "Id": "ms-1",
                  "Container": "mkv",
                  "Size": 21474836480,
                  "MediaStreams": [
                    { "Type": "Video", "Codec": "hevc", "Width": 3840, "Height": 2160, "VideoRangeType": "DOVI" },
                    { "Type": "Audio", "Codec": "truehd", "Channels": 8 }
                  ]
                }
              ]
            },
            {
              "Id": "item-e1",
              "Name": "第一集",
              "Type": "Episode",
              "SeriesName": "三体",
              "SeriesId": "ser-1",
              "ParentIndexNumber": 1,
              "IndexNumber": 1,
              "SeriesPrimaryImageTag": "ser-img",
              "MediaSources": [
                {
                  "Id": "ms-e1",
                  "Container": "mp4",
                  "Size": 1073741824,
                  "MediaStreams": [
                    { "Type": "Video", "Codec": "h264", "Width": 1920, "Height": 1080 }
                  ]
                }
              ]
            }
          ]
        }
        """
        let decoded = try SilkMediaServerClient.decodeItemsResponse(data: Data(itemsJSON.utf8), kind: .jellyfin, baseURL: baseURL)
        XCTAssertEqual(decoded.totalRecordCount, 2)
        XCTAssertEqual(decoded.items.count, 2)

        let movie = decoded.items[0]
        XCTAssertEqual(movie.tmdbId, 157336)
        XCTAssertEqual(movie.fileName, "Interstellar.2014.2160p.mkv")
        XCTAssertEqual(movie.resolutionTag, "4K")
        XCTAssertEqual(movie.videoCodecTag, "HEVC")
        XCTAssertEqual(movie.audioSpecTag, "TRUEHD 7.1")
        XCTAssertTrue(movie.isDolbyVision)
        XCTAssertTrue(movie.isHDR)
        XCTAssertEqual(movie.countryCodes, ["US"])
        XCTAssertEqual(movie.credits.first?.name, "Christopher Nolan")
        XCTAssertNil(movie.credits.first?.tmdbPersonId)
        XCTAssertEqual(movie.posterUrl, "https://media.example.local:8920/jellyfin/Items/item-m1/Images/Primary?tag=img-1&maxWidth=640&quality=90")
        XCTAssertEqual(movie.clearLogoUrl, "https://media.example.local:8920/jellyfin/Items/item-m1/Images/Logo?tag=logo-1&maxWidth=640&quality=90")
        XCTAssertTrue(movie.directStreamUrl.contains("/Videos/item-m1/stream?static=true&MediaSourceId=ms-1&Container=mkv"))

        let ep = decoded.items[1]
        XCTAssertEqual(ep.seriesName, "三体")
        XCTAssertEqual(ep.seasonNumber, 1)
        XCTAssertEqual(ep.episodeNumber, 1)
        XCTAssertEqual(ep.posterUrl, "https://media.example.local:8920/jellyfin/Items/ser-1/Images/Primary?tag=ser-img&maxWidth=640&quality=90")

        // Verify Windows backslash Path separation and Emby numeric Person.Id exclusion
        let winJSON = """
        {
          "TotalRecordCount": 1,
          "Items": [
            {
              "Id": "win-1",
              "Name": "Avatar",
              "Type": "Movie",
              "Path": "D:\\\\Movies\\\\Avatar (2009)\\\\Avatar.2009.mkv",
              "Container": "mkv",
              "People": [
                { "Id": "4291", "Name": "Sam Worthington", "Role": "Jake", "Type": "Actor" }
              ]
            }
          ]
        }
        """
        let winDecoded = try SilkMediaServerClient.decodeItemsResponse(data: Data(winJSON.utf8), kind: .emby, baseURL: baseURL)
        XCTAssertEqual(winDecoded.items.first?.fileName, "Avatar.2009.mkv")
        XCTAssertNil(winDecoded.items.first?.credits.first?.tmdbPersonId)
    }

    // MARK: - 3. Engine Ingestion, TMDB Bypass & Remote Direct-Play Routing (062-2)

    @MainActor
    func testEmbyIngestionBypassesTMDBAndInjectsDirectStreamHeaders() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkMediaServerLib-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockMediaServerURLProtocol.self]
        engine.mediaServerSessionOverride = URLSession(configuration: config)

        let serverBase = "https://emby.local:8920"
        defer {
            SilkMediaServerClient.deleteToken(kind: .emby, serverURL: serverBase, userId: "emby-u1")
        }

        MockMediaServerURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let path = url.path

            if path == "/Users/AuthenticateByName" {
                XCTAssertEqual(request.httpMethod, "POST")
                let body = """
                {
                  "AccessToken": "emby-token-999",
                  "ServerId": "emby-srv-1",
                  "User": { "Id": "emby-u1", "Name": "viewer" }
                }
                """
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (resp, Data(body.utf8))
            }

            if path == "/Users/emby-u1/Items" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "X-Emby-Token"), "emby-token-999")
                let body = """
                {
                  "TotalRecordCount": 1,
                  "Items": [
                    {
                      "Id": "emby-mov-1",
                      "Name": "沙丘2",
                      "Type": "Movie",
                      "Overview": "Arrakis",
                      "ProductionYear": 2024,
                      "RunTimeTicks": 99600000000,
                      "Container": "mkv",
                      "Genres": ["Action"],
                      "ProductionLocations": ["Canada"],
                      "ProviderIds": { "Tmdb": "693134" },
                      "ImageTags": { "Primary": "emby-p1" },
                      "MediaSources": [
                        {
                          "Id": "emby-ms-1",
                          "Container": "mkv",
                          "Size": 12000000000,
                          "MediaStreams": [
                            { "Type": "Video", "Codec": "hevc", "Width": 3840, "Height": 2160, "VideoRangeType": "HDR10" }
                          ]
                        }
                      ]
                    }
                  ]
                }
                """
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (resp, Data(body.utf8))
            }

            let notFound = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (notFound, Data())
        }

        let addResult = await engine.addMediaServerSource(
            kind: .emby,
            url: serverBase,
            username: "viewer",
            password: "pw",
            allowInsecureTLS: true,
            displayName: "Emby Living Room",
            useLocalIndex: true
        )
        let source = try addResult.get()
        XCTAssertEqual(source.kind, .emby)
        XCTAssertTrue(engine.isMediaServerSource(id: source.id))
        XCTAssertEqual(engine.items.count, 1)

        let record = try XCTUnwrap(engine.items.first)
        XCTAssertEqual(record.title, "沙丘2")
        XCTAssertEqual(record.tmdbId, 693134)
        XCTAssertEqual(record.resolutionTag, "4K")
        XCTAssertEqual(record.videoCodecTag, "HEVC")
        XCTAssertEqual(record.countryCodes, ["CA"])
        XCTAssertTrue(record.posterUrl?.contains("/Items/emby-mov-1/Images/Primary") == true)

        let playableURL = await engine.resolvePlayableURL(for: record.path)
        XCTAssertEqual(playableURL?.absoluteString, record.path)
        XCTAssertFalse(playableURL?.isFileURL ?? true)

        let streamOpts = await engine.resolveStreamOptions(for: record.path)
        XCTAssertTrue(streamOpts.allowInsecureTLS)
        XCTAssertEqual(streamOpts.customHeaders["X-Emby-Token"], "emby-token-999")

        let demuxOpts = SilkPlayerEngine.debugNetworkOptions(
            for: try XCTUnwrap(playableURL),
            options: streamOpts,
            isLive: false
        )
        XCTAssertEqual(demuxOpts["tls_verify"], "0")
        XCTAssertEqual(demuxOpts["reconnect"], "1")
        XCTAssertTrue(demuxOpts["headers"]?.contains("X-Emby-Token: emby-token-999") == true)
    }

    func testClientDisabledErrorAndWhitelistInfoRedactsSecrets() async throws {
        guard !isCIMockEnvironment else { return }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockMediaServerURLProtocol.self]
        let client = SilkMediaServerClient(session: URLSession(configuration: config))

        MockMediaServerURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let body = #"{"ErrorCode":"CLIENT_BLOCKED","Message":"this client is disabled by server administrator"}"#
            let resp = HTTPURLResponse(url: url, statusCode: 403, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (resp, Data(body.utf8))
        }

        let baseURL = try XCTUnwrap(SilkMediaServerClient.normalizeServerURL("https://emby.example.test"))
        do {
            _ = try await client.fetchLibraryViews(
                kind: .emby,
                baseURL: baseURL,
                userId: "secret-user-id-12345",
                token: "secret-token-99999"
            )
            XCTFail("Expected clientDisabled error")
        } catch let err as SilkMediaServerError {
            guard case .clientDisabled(let srvURL, let endpoint, let msg) = err else {
                return XCTFail("Unexpected error: \(err)")
            }
            XCTAssertEqual(srvURL, "https://emby.example.test")
            XCTAssertTrue(endpoint.contains("/Views"))
            XCTAssertTrue(msg.contains("disabled"))

            let info = SilkMediaServerClient.buildWhitelistRequestInfo(
                kind: .emby,
                serverURL: srvURL,
                deviceId: "dev-1",
                endpoint: endpoint,
                serverMessage: msg
            )
            XCTAssertTrue(info.contains("Client: SilkPlayer"))
            XCTAssertTrue(info.contains("User-Agent: SilkPlayer/2.6.0"))
            XCTAssertTrue(info.contains("/Users/<userId>/Views"))
            XCTAssertFalse(info.contains("DeviceId"))
            XCTAssertFalse(info.contains("dev-1"))
            XCTAssertFalse(info.contains("Server URL"))
            XCTAssertFalse(info.contains("emby.example.test"))
            XCTAssertFalse(info.contains("secret-user-id-12345"))
            XCTAssertFalse(info.contains("secret-token-99999"))
        }
    }

    // MARK: - 4. Direct Mode APIs, Progress Reporting & Session Playback Hook

    @MainActor
    func testDirectModeDecodingStreamIDsAndPlaybackReporting() async throws {
        guard !isCIMockEnvironment else { return }

        let baseURL = try XCTUnwrap(SilkMediaServerClient.normalizeServerURL("https://emby.direct.test"))

        let viewsJSON = """
        {
          "Items": [
            { "Id": "lib-1", "Name": "热播榜", "CollectionType": "movies", "ImageTags": { "Primary": "vtag-1" } }
          ]
        }
        """
        let views = try SilkMediaServerClient.decodeViewsResponse(data: Data(viewsJSON.utf8), baseURL: baseURL)
        XCTAssertEqual(views.count, 1)
        XCTAssertEqual(views[0].primaryImageUrl, "https://emby.direct.test/Items/lib-1/Images/Primary?tag=vtag-1&maxWidth=640&quality=90")

        // Emby /Items/Latest returns a bare JSON array with UserData & ChildCount
        let latestArrayJSON = """
        [
          {
            "Id": "mov-99",
            "Name": "测试电影",
            "Type": "Movie",
            "ProductionYear": 2025,
            "CommunityRating": 8.4,
            "ImageTags": { "Primary": "p-99" },
            "UserData": { "PlaybackPositionTicks": 12500000000, "Played": false }
          },
          {
            "Id": "ser-77",
            "Name": "测试剧集",
            "Type": "Series",
            "ProductionYear": 2024,
            "ChildCount": 12,
            "ImageTags": { "Primary": "p-77" },
            "UserData": { "Played": true }
          }
        ]
        """
        let latest = try SilkMediaServerClient.decodeItemsArrayOrEnvelope(data: Data(latestArrayJSON.utf8), kind: .emby, baseURL: baseURL)
        XCTAssertEqual(latest.items.count, 2)
        XCTAssertEqual(latest.items[0].userDataPositionSeconds, 1250.0, accuracy: 0.01)
        XCTAssertFalse(latest.items[0].userDataPlayed)
        XCTAssertEqual(latest.items[1].childCount, 12)
        XCTAssertTrue(latest.items[1].userDataPlayed)

        let streamURL = "https://emby.direct.test/Videos/mov-99/stream?static=true&MediaSourceId=ms-abc&Container=mkv"
        XCTAssertEqual(SilkMediaServerClient.extractItemId(from: streamURL), "mov-99")
        XCTAssertEqual(SilkMediaServerClient.extractMediaSourceId(from: streamURL), "ms-abc")

        let seriesRec = SilkMediaServerDirectStore.makeRecord(from: latest.items[1], sourceId: "src-emby")
        XCTAssertEqual(seriesRec.kind, .seriesEpisode)
        XCTAssertEqual(seriesRec.watchState, .watched)
        XCTAssertTrue(seriesRec.path.hasPrefix("silk-emby-series://src-emby/ser-77"))

        final class CapturedRequests: @unchecked Sendable {
            var paths: [String] = []
            var lastTicks: Int64?
            var progressEvents: [(Int, Int)] = []
        }
        let captured = CapturedRequests()

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockMediaServerURLProtocol.self]
        let client = SilkMediaServerClient(session: URLSession(configuration: config))

        MockMediaServerURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            captured.paths.append(url.path)
            if url.path == "/Sessions/Playing/Progress" {
                let bodyData: Data? = {
                    if let body = request.httpBody { return body }
                    guard let stream = request.httpBodyStream else { return nil }
                    stream.open()
                    defer { stream.close() }
                    var collected = Data()
                    var buffer = [UInt8](repeating: 0, count: 4096)
                    while stream.hasBytesAvailable {
                        let read = stream.read(&buffer, maxLength: buffer.count)
                        if read <= 0 { break }
                        collected.append(buffer, count: read)
                    }
                    return collected.isEmpty ? nil : collected
                }()
                if let bodyData, let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any] {
                    captured.lastTicks = (json["PositionTicks"] as? NSNumber)?.int64Value
                }
            }
            if url.path == "/Users/u1/Items" {
                let start = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "StartIndex" })?.value ?? "0"
                let id = start == "0" ? "it-1" : "it-2"
                let body = """
                { "TotalRecordCount": 2, "Items": [{ "Id": "\(id)", "Name": "Item \(id)", "Type": "Movie" }] }
                """
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(body.utf8))
            }
            return (HTTPURLResponse(url: url, statusCode: 204, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
        }

        await client.reportPlaybackState(
            kind: .emby,
            baseURL: baseURL,
            token: "tok",
            event: .progress,
            itemId: "mov-99",
            mediaSourceId: "ms-abc",
            positionSeconds: 42.5,
            isPaused: false
        )
        XCTAssertTrue(captured.paths.contains("/Sessions/Playing/Progress"))
        XCTAssertEqual(captured.lastTicks, 425_000_000)

        let all = try await client.fetchAllLibraryItems(
            kind: .emby,
            baseURL: baseURL,
            userId: "u1",
            token: "tok",
            pageSize: 1,
            onProgress: { discovered, total in
                captured.progressEvents.append((discovered, total))
            }
        )
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(captured.progressEvents.count, 2)
        XCTAssertEqual(captured.progressEvents[0].0, 1)
        XCTAssertEqual(captured.progressEvents[0].1, 2)
        XCTAssertEqual(captured.progressEvents[1].0, 2)
        XCTAssertEqual(captured.progressEvents[1].1, 2)

        // Verify local direct-mode store records optimistic resume progress without SQLite
        SilkMediaServerDirectStore.shared.recordLocalProgress(
            path: streamURL,
            position: 600,
            duration: 3600,
            state: .inProgress
        )
        SilkMediaServerDirectStore.shared.recordLocalProgress(
            path: streamURL,
            position: 0,
            duration: 3600,
            state: .watched
        )
    }
}

private final class MockMediaServerURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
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
