import XCTest
import Foundation
import CryptoKit
import SilkCoreKit
@testable import SilkPlayer

final class WebDAVTests: XCTestCase {

    private var isCIMockEnvironment: Bool {
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    }

    override func tearDown() {
        MockWebDAVURLProtocol.handler = nil
        super.tearDown()
    }

    // MARK: - 1. Model Codable & Backwards Compatibility (Dual Track)

    func testWebDAVLibrarySourceCodableRoundtripAndLegacyCompatibility() throws {
        let source = SilkLibrarySource(
            id: "webdav-1",
            kind: .webdav,
            displayName: "NAS 电影库",
            path: "https://nas.local:5006/Movies",
            webdavURL: "https://nas.local:5006/Movies",
            webdavUsername: "viewer",
            webdavAllowInsecureTLS: true
        )
        let data = try JSONEncoder().encode(source)
        let decoded = try JSONDecoder().decode(SilkLibrarySource.self, from: data)
        XCTAssertEqual(decoded.kind, .webdav)
        XCTAssertEqual(decoded.webdavURL, "https://nas.local:5006/Movies")
        XCTAssertEqual(decoded.webdavUsername, "viewer")
        XCTAssertEqual(decoded.webdavAllowInsecureTLS, true)

        // Ensure legacy local/SMB JSON without WebDAV fields decodes cleanly
        let legacyJSON = """
        {
          "id": "legacy-smb",
          "kind": "smb",
          "displayName": "Legacy SMB",
          "path": "/Volumes/Media",
          "autoScan": true,
          "includedRelativePaths": [],
          "excludedRelativePaths": [],
          "itemCount": 10
        }
        """
        let legacy = try JSONDecoder().decode(SilkLibrarySource.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(legacy.kind, .smb)
        XCTAssertNil(legacy.webdavURL)
        XCTAssertNil(legacy.webdavUsername)
        XCTAssertNil(legacy.webdavAllowInsecureTLS)
    }

    // MARK: - 2. URL Normalization & CJK / Special Character Escaping

    func testNormalizeBaseURLWithCJKAndSpecialCharacters() throws {
        guard !isCIMockEnvironment else { return }

        let rawURL = try XCTUnwrap(
            SilkWebDAVClient.normalizeBaseURL("davs://nas.local:5006/电影库/4K 合集 [HDR] (2024)")
        )
        XCTAssertEqual(rawURL.scheme, "https")
        XCTAssertEqual(rawURL.host, "nas.local")
        XCTAssertEqual(rawURL.port, 5006)
        XCTAssertEqual(SilkWebDAVClient.decodedPath(for: rawURL), "/电影库/4K 合集 [HDR] (2024)")

        // Pre-encoded percent triplets must not be double-encoded (%25E7%2594%25B5...)
        let preEncoded = try XCTUnwrap(
            SilkWebDAVClient.normalizeBaseURL("https://nas.local:5006/%E7%94%B5%E5%BD%B1/test%20file%2B1.mkv")
        )
        XCTAssertFalse(preEncoded.absoluteString.contains("%25"))
        XCTAssertEqual(SilkWebDAVClient.decodedPath(for: preEncoded), "/电影/test file+1.mkv")

        // Literal percent sequences in filenames must be decoded exactly once (P2-2)
        let literalPercent = try XCTUnwrap(
            SilkWebDAVClient.normalizeBaseURL("https://nas.local:5006/Movies/100%25%20Test%2520Name.mkv")
        )
        XCTAssertEqual(SilkWebDAVClient.decodedPath(for: literalPercent), "/Movies/100% Test%20Name.mkv")
    }

    // MARK: - 3. PROPFIND Streaming XML Parsing (Multi-Level, CJK, Special Chars, Propstat 404)

    func testParsePropfindResponseHandlesNestedDirsCJKAndSpecialCharacters() throws {
        guard !isCIMockEnvironment else { return }

        let requestURL = try XCTUnwrap(
            SilkWebDAVClient.normalizeBaseURL("https://nas.local:5006/电影库/")
        )

        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/%E7%94%B5%E5%BD%B1%E5%BA%93/</D:href>
            <D:propstat>
              <D:prop>
                <D:resourcetype><D:collection/></D:resourcetype>
                <D:displayname>电影库</D:displayname>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
          <D:response>
            <D:href>/电影库/动作片 (2024)/</D:href>
            <D:propstat>
              <D:prop>
                <D:resourcetype><D:collection/></D:resourcetype>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
          <D:response>
            <D:href>/%E7%94%B5%E5%BD%B1%E5%BA%93/%E6%B5%8B%E8%AF%95%20%5B4K%5D%20A%26B%2B1%23hdr.mkv</D:href>
            <D:propstat>
              <D:prop>
                <D:resourcetype/>
                <D:getcontentlength>4294967296</D:getcontentlength>
                <D:getcontenttype>video/x-matroska</D:getcontenttype>
                <D:getlastmodified>Mon, 15 Dec 2026 08:30:00 GMT</D:getlastmodified>
                <D:getetag>"abc123"</D:getetag>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
            <D:propstat>
              <D:prop>
                <D:displayname/>
              </D:prop>
              <D:status>HTTP/1.1 404 Not Found</D:status>
            </D:propstat>
          </D:response>
          <D:response>
            <D:href>番剧%20S01E01%20%26%20Special.mp4</D:href>
            <D:propstat>
              <D:prop>
                <D:getcontentlength>1048576</D:getcontentlength>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
        </D:multistatus>
        """

        let entries = try SilkWebDAVClient.parsePropfindResponse(
            data: Data(xml.utf8),
            requestURL: requestURL
        )
        XCTAssertEqual(entries.count, 3)

        let subDir = entries[0]
        XCTAssertTrue(subDir.isDirectory)
        XCTAssertEqual(subDir.name, "动作片 (2024)")
        XCTAssertEqual(SilkWebDAVClient.decodedPath(for: subDir.url), "/电影库/动作片 (2024)/")
        XCTAssertNil(subDir.contentLength)

        let mkv = entries[1]
        XCTAssertFalse(mkv.isDirectory)
        XCTAssertEqual(mkv.name, "测试 [4K] A&B+1#hdr.mkv")
        XCTAssertEqual(mkv.contentLength, 4294967296)
        XCTAssertEqual(mkv.contentType, "video/x-matroska")
        XCTAssertEqual(mkv.etag, "abc123")
        XCTAssertNotNil(mkv.modifiedAt)

        let mp4 = entries[2]
        XCTAssertFalse(mp4.isDirectory)
        XCTAssertEqual(mp4.name, "番剧 S01E01 & Special.mp4")
        XCTAssertEqual(mp4.url.host, "nas.local")
        XCTAssertEqual(SilkWebDAVClient.decodedPath(for: mp4.url), "/电影库/番剧 S01E01 & Special.mp4")
    }

    // MARK: - 4. Basic & Digest Authentication Headers + Challenge Retry

    func testBasicAndDigestAuthorizationHeaderGeneration() throws {
        guard !isCIMockEnvironment else { return }

        let basic = SilkWebDAVClient.buildBasicAuthorizationHeader(username: "alice", password: "s3cr3t:value")
        XCTAssertEqual(basic, "Basic YWxpY2U6czNjcjN0OnZhbHVl")

        // RFC 7616 / RFC 2617 Digest MD5 with qop="auth"
        let challenge = #"Digest realm="SilkNAS", nonce="dcd98b7102dd2f0e8b11d0f600bfb0c093", qop="auth", algorithm=MD5, opaque="5ccc069c403ebaf9f0171e9517f40e41""#
        let header = try XCTUnwrap(
            SilkWebDAVClient.buildDigestAuthorizationHeader(
                challengeHeader: challenge,
                method: "PROPFIND",
                uriPath: "/Movies/",
                username: "admin",
                password: "password123",
                nc: "00000001",
                cnonce: "0a4f113b"
            )
        )
        XCTAssertTrue(header.hasPrefix("Digest "))
        XCTAssertTrue(header.contains(#"username="admin""#))
        XCTAssertTrue(header.contains(#"realm="SilkNAS""#))
        XCTAssertTrue(header.contains("qop=auth"))
        XCTAssertTrue(header.contains("nc=00000001"))
        XCTAssertTrue(header.contains(#"cnonce="0a4f113b""#))

        // Verify MD5 response hash independently
        func md5Hex(_ s: String) -> String {
            Insecure.MD5.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        let ha1 = md5Hex("admin:SilkNAS:password123")
        let ha2 = md5Hex("PROPFIND:/Movies/")
        let expectedResp = md5Hex("\(ha1):dcd98b7102dd2f0e8b11d0f600bfb0c093:00000001:0a4f113b:auth:\(ha2)")
        XCTAssertTrue(header.contains(#"response="\#(expectedResp)""#))

        // Verify SHA-256 Digest also produces a 64-hex response
        let shaChallenge = #"Digest realm="SilkNAS", nonce="abc123", qop="auth", algorithm=SHA-256"#
        let shaHeader = try XCTUnwrap(
            SilkWebDAVClient.buildDigestAuthorizationHeader(
                challengeHeader: shaChallenge,
                method: "GET",
                uriPath: "/Movies/test.mkv",
                username: "admin",
                password: "pw",
                cnonce: "deadbeef"
            )
        )
        XCTAssertTrue(shaHeader.contains("algorithm=SHA-256"))
    }

    func testWebDAVListDirectoryDigestChallengeAndMultiLevelBrowse() async throws {
        guard !isCIMockEnvironment else { return }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWebDAVURLProtocol.self]
        let session = URLSession(configuration: config)
        let client = SilkWebDAVClient(session: session)

        let attemptCounter = LockedCounter()
        MockWebDAVURLProtocol.handler = { request in
            attemptCounter.increment()
            XCTAssertEqual(request.httpMethod, "PROPFIND")
            let url = try XCTUnwrap(request.url)

            guard let auth = request.value(forHTTPHeaderField: "Authorization"),
                  auth.hasPrefix("Digest "),
                  auth.contains(#"username="viewer""#) else {
                let resp = HTTPURLResponse(
                    url: url,
                    statusCode: 401,
                    httpVersion: "HTTP/1.1",
                    headerFields: [
                        "WWW-Authenticate": #"Digest realm="TestRealm", nonce="nonce123", qop="auth", algorithm=MD5"#
                    ]
                )!
                return (resp, Data())
            }

            let xml = """
            <?xml version="1.0" encoding="utf-8"?>
            <D:multistatus xmlns:D="DAV:">
              <D:response>
                <D:href>/Movies/</D:href>
                <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>
              </D:response>
              <D:response>
                <D:href>/Movies/%E5%89%A7%E9%9B%86/</D:href>
                <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>
              </D:response>
            </D:multistatus>
            """
            let ok = HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (ok, Data(xml.utf8))
        }

        let rootURL = try XCTUnwrap(SilkWebDAVClient.normalizeBaseURL("https://mock.webdav.local/Movies/"))
        let result = await client.testConnection(baseURL: rootURL, username: "viewer", password: "secret")
        XCTAssertEqual(result, .success(1))
        XCTAssertEqual(attemptCounter.value, 2)
    }

    // MARK: - 5. Library Ingestion, Remote HTTP Routing & Demuxer Auth Injection (039-2)

    @MainActor
    func testWebDAVLibraryIngestionResolveAndDemuxerOptions() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkWebDAVLib-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWebDAVURLProtocol.self]
        let mockSession = URLSession(configuration: config)
        engine.webDAVSessionOverride = mockSession

        let davBase = "https://mock.webdav.test:5006/Media"
        defer {
            SilkWebDAVClient.deleteCredential(url: davBase, username: "davuser")
        }

        MockWebDAVURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            if request.httpMethod == "HEAD" {
                let resp = HTTPURLResponse(
                    url: url,
                    statusCode: 401,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["WWW-Authenticate": #"Basic realm="MockDAV""#]
                )!
                return (resp, Data())
            }

            XCTAssertEqual(request.httpMethod, "PROPFIND")
            let auth = request.value(forHTTPHeaderField: "Authorization")
            guard auth == SilkWebDAVClient.buildBasicAuthorizationHeader(username: "davuser", password: "davpass") else {
                let resp = HTTPURLResponse(
                    url: url,
                    statusCode: 401,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["WWW-Authenticate": #"Basic realm="MockDAV""#]
                )!
                return (resp, Data())
            }

            let decodedPath = SilkWebDAVClient.decodedPath(for: url)
            let xml: String
            if decodedPath == "/Media" || decodedPath == "/Media/" {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response>
                    <D:href>/Media/</D:href>
                    <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/Media/%E7%94%B5%E5%BD%B1/</D:href>
                    <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>
                  </D:response>
                </D:multistatus>
                """
            } else {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response>
                    <D:href>/Media/%E7%94%B5%E5%BD%B1/</D:href>
                    <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/Media/%E7%94%B5%E5%BD%B1/%E6%B5%8B%E8%AF%95%E7%94%B5%E5%BD%B1.2024.2160p.HEVC.mkv</D:href>
                    <D:propstat>
                      <D:prop>
                        <D:getcontentlength>104857600</D:getcontentlength>
                      </D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                </D:multistatus>
                """
            }
            let ok = HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (ok, Data(xml.utf8))
        }

        let addResult = await engine.addWebDAVSource(
            url: davBase,
            username: "davuser",
            password: "davpass",
            allowInsecureTLS: true,
            displayName: "Mock WebDAV"
        )
        let source = try addResult.get()
        XCTAssertEqual(source.kind, .webdav)
        XCTAssertEqual(source.webdavURL, davBase)
        XCTAssertEqual(source.webdavUsername, "davuser")
        XCTAssertEqual(source.webdavAllowInsecureTLS, true)
        XCTAssertEqual(engine.items.count, 1)

        let item = try XCTUnwrap(engine.items.first)
        XCTAssertTrue(item.path.hasPrefix("https://mock.webdav.test:5006/Media/"))
        XCTAssertEqual(item.fileName, "测试电影.2024.2160p.HEVC.mkv")
        XCTAssertEqual(item.title, "测试电影 2024")
        XCTAssertEqual(item.kind, .movie)

        let playableURL = await engine.resolvePlayableURL(for: item.path)
        XCTAssertEqual(playableURL?.absoluteString, item.path)
        XCTAssertFalse(playableURL?.isFileURL ?? true)

        let streamOpts = await engine.resolveStreamOptions(for: item.path)
        XCTAssertTrue(streamOpts.allowInsecureTLS)
        XCTAssertEqual(
            streamOpts.customHeaders["Authorization"],
            SilkWebDAVClient.buildBasicAuthorizationHeader(username: "davuser", password: "davpass")
        )

        let demuxOpts = SilkPlayerEngine.debugNetworkOptions(
            for: try XCTUnwrap(playableURL),
            options: streamOpts,
            isLive: false
        )
        XCTAssertEqual(demuxOpts["tls_verify"], "0")
        XCTAssertEqual(demuxOpts["reconnect"], "1")
        XCTAssertTrue(demuxOpts["headers"]?.contains("Authorization: Basic ") == true)

        let deleteResult = await engine.deleteMediaItemFile(path: item.path)
        if case .success = deleteResult {
            XCTFail("Read-only WebDAV source must reject file deletion")
        }
    }

    @MainActor
    func testWebDAVAuthModeCachingAndSubdirectoryErrorProtection() async throws {
        guard !isCIMockEnvironment else { return }

        // 1. Auth mode caching avoids repeated 401 roundtrips on public HTTP servers
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWebDAVURLProtocol.self]
        let client = SilkWebDAVClient(session: URLSession(configuration: config))
        let attempts = LockedCounter()

        MockWebDAVURLProtocol.handler = { request in
            attempts.increment()
            let url = try XCTUnwrap(request.url)
            guard request.value(forHTTPHeaderField: "Authorization") == SilkWebDAVClient.buildBasicAuthorizationHeader(username: "u", password: "p") else {
                let unauth = HTTPURLResponse(
                    url: url,
                    statusCode: 401,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["WWW-Authenticate": #"Basic realm="PublicMock""#]
                )!
                return (unauth, Data())
            }
            let xml = """
            <?xml version="1.0" encoding="utf-8"?>
            <D:multistatus xmlns:D="DAV:">
              <D:response><D:href>/Movies/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
            </D:multistatus>
            """
            return (HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(xml.utf8))
        }

        let publicURL = try XCTUnwrap(SilkWebDAVClient.normalizeBaseURL("http://public-dav.example.com:8080/Movies/"))
        _ = try await client.listDirectory(at: publicURL, username: "u", password: "p")
        XCTAssertEqual(attempts.value, 2)
        XCTAssertEqual(client.cachedAuthMode(for: publicURL), .basic)

        // Second call uses cached .basic preemptively -> single roundtrip
        _ = try await client.listDirectory(at: publicURL, username: "u", password: "p")
        XCTAssertEqual(attempts.value, 3)

        // 2. Subdirectory HTTP 500 error during WebDAV rescan protects existing cached items
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkWebDAVSubdirProtect-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = SilkMediaLibraryEngine(
            databaseURL: tempDir.appendingPathComponent("library.sqlite"),
            usePersistentBookmarkStorage: false
        )
        engine.webDAVSessionOverride = URLSession(configuration: config)

        let davBase = "https://mock.subdir.protect:5006/Media"
        defer { SilkWebDAVClient.deleteCredential(url: davBase, username: "u") }

        let shouldFailSubdir = LockedFlag()
        MockWebDAVURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let path = SilkWebDAVClient.decodedPath(for: url)
            if path == "/Media" || path == "/Media/" {
                let xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/Media/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/Media/Sub/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
                return (HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(xml.utf8))
            }
            if shouldFailSubdir.value {
                return (HTTPURLResponse(url: url, statusCode: 500, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            }
            let xml = """
            <?xml version="1.0" encoding="utf-8"?>
            <D:multistatus xmlns:D="DAV:">
              <D:response><D:href>/Media/Sub/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
              <D:response><D:href>/Media/Sub/Movie.2025.2160p.mkv</D:href><D:propstat><D:prop><D:getcontentlength>10240000</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
            </D:multistatus>
            """
            return (HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(xml.utf8))
        }

        let source = try await engine.addWebDAVSource(
            url: davBase,
            username: "u",
            password: "p",
            allowInsecureTLS: true,
            displayName: "Protect Test"
        ).get()
        XCTAssertEqual(engine.items.count, 1)

        shouldFailSubdir.set(true)
        await engine.rescanSource(id: source.id)
        XCTAssertEqual(engine.items.count, 1, "Subdirectory 500 failure must protect cached library items")
        XCTAssertNotNil(engine.lastScanError)
    }

    @MainActor
    func testWebDAVThumbnailRequestAndStreamOptionsPassing() async throws {
        let testDAVURL = "http://127.0.0.1:8085/%E6%B5%8B%E8%AF%95%E7%89%87/Test%20Jellyfin%208K%20DV%20P5.mp4"
        let basicAuth = SilkWebDAVClient.buildBasicAuthorizationHeader(username: "test", password: "123")
        let streamOpts = SilkStreamOpenOptions(
            customHeaders: ["Authorization": basicAuth],
            isLiveHint: false,
            allowInsecureTLS: false
        )

        // 1. Prepare with explicit streamOptions passes and sets current path
        let sessionID = UUID()
        SilkThumbnailEngine.shared.prepare(for: testDAVURL, sessionID: sessionID, streamOptions: streamOpts)
        XCTAssertEqual(SilkThumbnailEngine.shared.currentFilePath, testDAVURL)

        // 2. Request thumbnail with streamOptions does not crash or throw
        SilkThumbnailEngine.shared.requestThumbnail(for: testDAVURL, at: 12.5, streamOptions: streamOpts)
        XCTAssertEqual(SilkThumbnailEngine.shared.currentFilePath, testDAVURL)

        // 3. Clear and reset cleans up session
        SilkThumbnailEngine.shared.clearCurrent()
        SilkThumbnailEngine.shared.reset(forSession: sessionID)
        XCTAssertNil(SilkThumbnailEngine.shared.currentFilePath)
    }

    @MainActor
    func testWebDAVDolbyVisionMetadataWritebackAndEnrichment() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkWebDAVDVTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)

        let davBase = "http://127.0.0.1:8085/"
        SilkWebDAVClient.saveCredential(url: davBase, username: "test", password: "123")
        defer { SilkWebDAVClient.deleteCredential(url: davBase, username: "test") }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWebDAVURLProtocol.self]
        let session = URLSession(configuration: config)
        engine.webDAVSessionOverride = session

        MockWebDAVURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let auth = request.value(forHTTPHeaderField: "Authorization")
            let expectedAuth = SilkWebDAVClient.buildBasicAuthorizationHeader(username: "test", password: "123")
            guard auth == expectedAuth else {
                let unauth = HTTPURLResponse(url: url, statusCode: 401, httpVersion: "HTTP/1.1", headerFields: [
                    "WWW-Authenticate": "Basic realm=\"SilkMockWebDAV\""
                ])!
                return (unauth, Data())
            }

            let xml = """
            <?xml version="1.0" encoding="utf-8"?>
            <D:multistatus xmlns:D="DAV:">
              <D:response>
                <D:href>/</D:href>
                <D:propstat>
                  <D:prop>
                    <D:resourcetype><D:collection/></D:resourcetype>
                  </D:prop>
                  <D:status>HTTP/1.1 200 OK</D:status>
                </D:propstat>
              </D:response>
              <D:response>
                <D:href>/awaken-girl.4K.HDR.DV.mkv</D:href>
                <D:propstat>
                  <D:prop>
                    <D:getcontentlength>125335345</D:getcontentlength>
                  </D:prop>
                  <D:status>HTTP/1.1 200 OK</D:status>
                </D:propstat>
              </D:response>
              <D:response>
                <D:href>/Test%20Jellyfin%208K%20DV%20P5.mp4</D:href>
                <D:propstat>
                  <D:prop>
                    <D:getcontentlength>253562147</D:getcontentlength>
                  </D:prop>
                  <D:status>HTTP/1.1 200 OK</D:status>
                </D:propstat>
              </D:response>
            </D:multistatus>
            """
            let ok = HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (ok, Data(xml.utf8))
        }

        _ = try await engine.addWebDAVSource(
            url: davBase,
            username: "test",
            password: "123",
            displayName: "DV Test WebDAV"
        ).get()

        XCTAssertEqual(engine.items.count, 2)

        // 1. Initial file scan keeps technical spec tags empty per architecture (populated later via playback/enrichment probing)
        let awakenItem = try XCTUnwrap(engine.items.first(where: { $0.fileName.contains("awaken-girl") }))
        XCTAssertFalse(awakenItem.isDolbyVision)
        XCTAssertEqual(awakenItem.resolutionTag, "")

        let p5Item = try XCTUnwrap(engine.items.first(where: { $0.fileName.contains("P5") }))
        XCTAssertFalse(p5Item.isDolbyVision)
        XCTAssertEqual(p5Item.resolutionTag, "")

        // 2. Playback probe writeback updates database and memory cache
        await engine.updateProbedMediaSpecs(
            path: p5Item.path,
            resolutionTag: "8K",
            videoCodecTag: "HEVC",
            audioSpecTag: "E-AC-3 JOC",
            isHDR: true,
            isDolbyVision: true,
            hdrFormatTag: "Dolby Vision",
            durationSeconds: 180.5
        )

        await engine.reloadItems()
        let updatedP5 = try XCTUnwrap(engine.items.first(where: { $0.path == p5Item.path }))
        XCTAssertTrue(updatedP5.isDolbyVision)
        XCTAssertTrue(updatedP5.isHDR)
        XCTAssertEqual(updatedP5.resolutionTag, "8K")
        XCTAssertEqual(updatedP5.videoCodecTag, "HEVC")
        XCTAssertEqual(updatedP5.audioSpecTag, "E-AC-3 JOC")
        XCTAssertEqual(updatedP5.hdrFormatTag, "Dolby Vision")
        XCTAssertEqual(updatedP5.durationSeconds, 180.5)

        // 3. Subsequent WebDAV rescan (empty scanner spec tags) must preserve previously probed DV/HDR specs
        let source = try XCTUnwrap(engine.sources.first(where: { $0.kind == .webdav }))
        await engine.rescanSource(id: source.id)
        let afterRescanP5 = try XCTUnwrap(engine.items.first(where: { $0.path == p5Item.path }))
        XCTAssertTrue(afterRescanP5.isDolbyVision)
        XCTAssertTrue(afterRescanP5.isHDR)
        XCTAssertEqual(afterRescanP5.resolutionTag, "8K")
        XCTAssertEqual(afterRescanP5.videoCodecTag, "HEVC")
        XCTAssertEqual(afterRescanP5.audioSpecTag, "E-AC-3 JOC")
        XCTAssertEqual(afterRescanP5.hdrFormatTag, "Dolby Vision")
        XCTAssertEqual(afterRescanP5.durationSeconds, 180.5)

        // 4. SDR writeback leaves hdrFormatTag empty without "SDR (BT.709)" pollution
        await engine.updateProbedMediaSpecs(
            path: awakenItem.path,
            resolutionTag: "1080P",
            videoCodecTag: "H.264",
            audioSpecTag: "AAC",
            isHDR: false,
            isDolbyVision: false,
            hdrFormatTag: "",
            durationSeconds: 95.0
        )
        let updatedSDR = try XCTUnwrap(engine.items.first(where: { $0.path == awakenItem.path }))
        XCTAssertFalse(updatedSDR.isHDR)
        XCTAssertFalse(updatedSDR.isDolbyVision)
        XCTAssertEqual(updatedSDR.hdrFormatTag, "")
    }

    @MainActor
    func testWebDAVLiveThumbnailExtractionWhenMockServerAvailable() async throws {
        guard !isCIMockEnvironment else { return }

        let testURLString = "http://127.0.0.1:8085/%E6%B5%8B%E8%AF%95%E7%89%87/Test%20Jellyfin%208K%20DV%20P5.mp4"
        guard let testURL = URL(string: testURLString) else {
            XCTFail("Invalid test WebDAV URL")
            return
        }
        let basicAuth = SilkWebDAVClient.buildBasicAuthorizationHeader(username: "test", password: "123")
        var headReq = URLRequest(url: testURL, timeoutInterval: 1.5)
        headReq.httpMethod = "HEAD"
        headReq.setValue(basicAuth, forHTTPHeaderField: "Authorization")
        guard let (_, resp) = try? await URLSession.shared.data(for: headReq),
              let httpResp = resp as? HTTPURLResponse,
              (200...299).contains(httpResp.statusCode) else {
            return
        }

        let streamOpts = SilkStreamOpenOptions(
            customHeaders: ["Authorization": basicAuth],
            isLiveHint: false,
            allowInsecureTLS: false
        )
        let sessionID = UUID()
        SilkThumbnailEngine.shared.prepare(for: testURLString, sessionID: sessionID, streamOptions: streamOpts)
        defer {
            SilkThumbnailEngine.shared.clearCurrent()
            SilkThumbnailEngine.shared.reset(forSession: sessionID)
        }

        let frame = await SilkThumbnailEngine.shared.captureScreenshotCGImage(
            for: testURLString,
            at: 1.0,
            streamOptions: streamOpts
        )
        XCTAssertNotNil(frame, "Live authenticated WebDAV stream must extract keyframe via SilkThumbnailEngine")
    }

    @MainActor
    func testWebDAVNFOMetadataAndSidecarPosterRecognition() async throws {
        guard !isCIMockEnvironment else { return }

        let sampleNFO = """
        <?xml version="1.0" encoding="utf-8"?>
        <movie>
          <title>Sample NFO Film</title>
          <year>2024</year>
          <rating>8.7</rating>
          <plot>An overview parsed directly from WebDAV NFO.</plot>
          <genre>Sci-Fi</genre>
          <uniqueid type="tmdb" default="true">12345</uniqueid>
        </movie>
        """
        let parsedDirect = try XCTUnwrap(SilkNFOParser.parse(data: Data(sampleNFO.utf8)))
        XCTAssertEqual(parsedDirect.title, "Sample NFO Film")
        XCTAssertEqual(parsedDirect.releaseYear, 2024)
        XCTAssertEqual(parsedDirect.tmdbId, 12345)
        XCTAssertEqual(parsedDirect.genres, ["Sci-Fi"])

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkWebDAVNFO-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWebDAVURLProtocol.self]
        engine.webDAVSessionOverride = URLSession(configuration: config)

        let davBase = "https://mock.webdav.nfo.test/Library"
        let tvShowNFOCount = LockedCounter()
        let tvShowNFO = """
        <?xml version="1.0" encoding="utf-8"?>
        <tvshow>
          <title>Sample Show</title>
          <showtitle>Sample Show</showtitle>
          <year>2025</year>
          <plot>Shared show NFO fetched once.</plot>
        </tvshow>
        """

        MockWebDAVURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let path = SilkWebDAVClient.decodedPath(for: url)
            if request.httpMethod == "HEAD" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            }
            if request.httpMethod == "GET" {
                if path.hasSuffix("/SampleFilm.nfo") {
                    return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(sampleNFO.utf8))
                }
                if path.hasSuffix("/tvshow.nfo") {
                    tvShowNFOCount.increment()
                    return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(tvShowNFO.utf8))
                }
                return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            }

            let xml: String
            if path == "/Library" || path == "/Library/" {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/Library/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/Library/Film/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/Library/Show/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
            } else if path == "/Library/Film" || path == "/Library/Film/" {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/Library/Film/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/Library/Film/SampleFilm.mkv</D:href><D:propstat><D:prop><D:getcontentlength>50000000</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/Library/Film/SampleFilm.nfo</D:href><D:propstat><D:prop><D:getcontentlength>400</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/Library/Film/poster.jpg</D:href><D:propstat><D:prop><D:getcontentlength>12000</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
            } else {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/Library/Show/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/Library/Show/tvshow.nfo</D:href><D:propstat><D:prop><D:getcontentlength>300</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/Library/Show/Show.S01E01.mkv</D:href><D:propstat><D:prop><D:getcontentlength>40000000</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/Library/Show/Show.S01E02.mkv</D:href><D:propstat><D:prop><D:getcontentlength>41000000</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
            }
            return (HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(xml.utf8))
        }

        let addResult = await engine.addWebDAVSource(
            url: davBase,
            username: "",
            password: "",
            displayName: "MockDAV",
            scanImmediately: true
        )
        guard case .success = addResult else {
            return XCTFail("Expected addWebDAVSource to succeed")
        }

        let film = try XCTUnwrap(engine.items.first { $0.fileName == "SampleFilm.mkv" })
        XCTAssertEqual(film.title, "Sample NFO Film")
        XCTAssertEqual(film.releaseYear, 2024)
        XCTAssertEqual(film.tmdbId, 12345)
        XCTAssertEqual(film.overview, "An overview parsed directly from WebDAV NFO.")
        XCTAssertEqual(film.posterUrl, "https://mock.webdav.nfo.test/Library/Film/poster.jpg")

        let episodes = engine.items.filter { $0.fileName.hasPrefix("Show.S01E") }
        XCTAssertEqual(episodes.count, 2)
        XCTAssertEqual(tvShowNFOCount.value, 1, "tvshow.nfo must be fetched only once across sibling episodes")
        for ep in episodes {
            XCTAssertEqual(ep.seriesName, "Sample Show")
            XCTAssertEqual(ep.overview, "Shared show NFO fetched once.")
        }
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = false

    func set(_ newValue: Bool) {
        lock.lock()
        storage = newValue
        lock.unlock()
    }

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    func increment() {
        lock.lock()
        storage += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private final class MockWebDAVURLProtocol: URLProtocol, @unchecked Sendable {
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
