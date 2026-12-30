import XCTest
import Foundation
import CryptoKit
import SQLite3
import Network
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
        XCTAssertTrue(film.hasStoredOverview)
        XCTAssertFalse(film.isDetailLoaded)
        let filmDetail = await engine.loadDetailFields(for: film)
        XCTAssertEqual(filmDetail.overview, "An overview parsed directly from WebDAV NFO.")
        XCTAssertEqual(film.posterUrl, "https://mock.webdav.nfo.test/Library/Film/poster.jpg")

        let episodes = engine.items.filter { $0.fileName.hasPrefix("Show.S01E") }
        XCTAssertEqual(episodes.count, 2)
        XCTAssertEqual(tvShowNFOCount.value, 1, "tvshow.nfo must be fetched only once across sibling episodes")
        for ep in episodes {
            XCTAssertEqual(ep.seriesName, "Sample Show")
            XCTAssertTrue(ep.hasStoredOverview)
            let epDetail = await engine.loadDetailFields(for: ep)
            XCTAssertEqual(epDetail.overview, "Shared show NFO fetched once.")
        }
    }

    @MainActor
    func testWebDAV405HintIncludePruningAnd429Retry() async throws {
        // 1. 405 error hint mentions subpath (e.g. /dav)
        let err405 = SilkWebDAVError.httpError(statusCode: 405, message: "method not allowed")
        let desc = err405.errorDescription ?? ""
        XCTAssertTrue(desc.contains("405"), "Expected status code in 405 error description")
        XCTAssertTrue(desc.contains("/dav"), "Expected /dav subpath hint in 405 error description")

        guard !isCIMockEnvironment else { return }

        // 2. includedRelativePaths prunes sibling directories and 429 retries once on subdirectory
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWebDAVURLProtocol.self]

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkWebDAVPruneRetry-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = SilkMediaLibraryEngine(
            databaseURL: tempDir.appendingPathComponent("library.sqlite"),
            usePersistentBookmarkStorage: false
        )
        engine.webDAVSessionOverride = URLSession(configuration: config)

        let skippedHit = LockedFlag()
        let retryCounter = LockedCounter()
        MockWebDAVURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let path = SilkWebDAVClient.decodedPath(for: url)
            if path == "/dav" || path == "/dav/" {
                let xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/dav/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/Daily/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/HugeArchive/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
                return (HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(xml.utf8))
            }
            if path.contains("/HugeArchive") {
                skippedHit.set(true)
                return (HTTPURLResponse(url: url, statusCode: 500, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            }
            if path == "/dav/Daily" || path == "/dav/Daily/" {
                let xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/dav/Daily/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/Daily/Movies/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
                return (HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(xml.utf8))
            }
            if path == "/dav/Daily/Movies" || path == "/dav/Daily/Movies/" {
                retryCounter.increment()
                if retryCounter.value == 1 {
                    return (HTTPURLResponse(url: url, statusCode: 429, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
                }
                let xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/dav/Daily/Movies/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/Daily/Movies/Test.2026.2160p.mkv</D:href><D:propstat><D:prop><D:getcontentlength>52428800</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
                return (HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(xml.utf8))
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
        }

        let addResult = await engine.addWebDAVSource(
            url: "https://mock.prune.test/dav",
            displayName: "PruneDAV",
            includedRelativePaths: ["Daily/Movies"],
            scanImmediately: true
        )
        guard case .success = addResult else {
            return XCTFail("Expected addWebDAVSource with includedRelativePaths and 429 retry to succeed")
        }
        XCTAssertFalse(skippedHit.value, "Unselected sibling directory HugeArchive must be pruned")
        XCTAssertEqual(retryCounter.value, 2, "Subdirectory 429 should retry once and succeed")
        XCTAssertEqual(engine.items.count, 1)
        XCTAssertNil(engine.lastScanError)
    }

    @MainActor
    func testWebDAVUpdateFolderFiltersPreservesEncodedMatchesAndParsesFansubAnime() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkWebDAVPrune-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = SilkMediaLibraryEngine(
            databaseURL: tempDir.appendingPathComponent("library.sqlite"),
            usePersistentBookmarkStorage: false
        )
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWebDAVURLProtocol.self]
        engine.webDAVSessionOverride = URLSession(configuration: config)

        let encDaily = "%E6%AF%8F%E6%97%A5%E6%9B%B4%E6%96%B0"
        let encAnime = "%E5%8A%A8%E6%BC%AB"
        let encMovies = "%E7%94%B5%E5%BD%B1"
        let encOther = "%E5%85%B6%E4%BB%96"

        MockWebDAVURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let path = SilkWebDAVClient.decodedPath(for: url)
            if request.httpMethod == "HEAD" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            }
            let xml: String
            if path == "/dav" || path == "/dav/" {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/dav/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/\(encDaily)/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/\(encOther)/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
            } else if path == "/dav/每日更新" || path == "/dav/每日更新/" {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/dav/\(encDaily)/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/\(encDaily)/\(encAnime)/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/\(encDaily)/\(encMovies)/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
            } else if path == "/dav/每日更新/动漫" || path == "/dav/每日更新/动漫/" {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/dav/\(encDaily)/\(encAnime)/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/\(encDaily)/\(encAnime)/%5BANi%5D%20%E4%BE%86%E8%87%AA%E9%81%A0%E6%96%B9%20-%2004%20%5B1080P%5D%5BBaha%5D.mp4</D:href><D:propstat><D:prop><D:getcontentlength>52428800</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
            } else if path == "/dav/每日更新/电影" || path == "/dav/每日更新/电影/" {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/dav/\(encDaily)/\(encMovies)/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/\(encDaily)/\(encMovies)/%E5%A4%A7%E5%94%90%E5%A6%96%E6%8E%A2%20%282026%29%20-%202160p.mp4</D:href><D:propstat><D:prop><D:getcontentlength>52428800</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
            } else if path == "/dav/其他" || path == "/dav/其他/" {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/dav/\(encOther)/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/\(encOther)/Skip.2025.1080p.mkv</D:href><D:propstat><D:prop><D:getcontentlength>52428800</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
            } else {
                return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            }
            return (HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(xml.utf8))
        }

        let addResult = await engine.addWebDAVSource(
            url: "https://mock.prune-filter.test/dav",
            displayName: "PruneFilterDAV",
            scanImmediately: true
        )
        let source = try addResult.get()
        XCTAssertEqual(engine.items.count, 3)

        let animeItem = try XCTUnwrap(engine.items.first { $0.fileName.contains("來自遠方") })
        XCTAssertEqual(animeItem.kind, .seriesEpisode, "Fansub `Title - 04` naming must classify as series episode")
        XCTAssertEqual(animeItem.seriesName, "來自遠方")
        XCTAssertEqual(animeItem.episodeNumber, 4)

        let movieItem = try XCTUnwrap(engine.items.first { $0.fileName.contains("大唐妖探") })
        XCTAssertEqual(movieItem.kind, .movie, "Movie `Title (2026) - 2160p.mp4` must remain movie")

        await engine.updateSourceFolderFilters(
            id: source.id,
            includedRelativePaths: ["每日更新"],
            excludedRelativePaths: [],
            rescan: false
        )

        XCTAssertEqual(engine.items.count, 2, "Encoded WebDAV items inside included folder must be preserved")
        XCTAssertFalse(engine.items.contains { $0.fileName == "Skip.2025.1080p.mkv" })
        XCTAssertTrue(engine.items.contains { $0.fileName.contains("來自遠方") })
        XCTAssertTrue(engine.items.contains { $0.fileName.contains("大唐妖探") })
    }

    @MainActor
    func testFansubBracketEpisodeClassificationAndRescanKindCorrection() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkFansubBracket-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let mediaDir = tempDir.appendingPathComponent("Media", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let dora923 = mediaDir.appendingPathComponent("[YYQ字幕组&夜莺家族]哆啦A梦新番New Doraemon[923][2026.06.20].mp4")
        let dora932 = mediaDir.appendingPathComponent("[YYQ字幕组&夜莺家族]哆啦A梦新番New Doraemon[932][生日特别篇].mp4")
        let revengers = mediaDir.appendingPathComponent("[orion origin] Tokyo Revengers：Santen Sensou Hen [01] [1080p] [H265 AAC] [CHS_JPN].mp4")
        let movie = mediaDir.appendingPathComponent("ExampleFilm [2026] 1080p.mkv")
        for url in [dora923, dora932, revengers, movie] {
            try Data("dummy".utf8).write(to: url)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        let added = await engine.addLocalSource(url: mediaDir, displayName: "FansubTest")
        XCTAssertNotNil(added)
        XCTAssertEqual(engine.items.count, 4)

        let rec923 = try XCTUnwrap(engine.items.first { $0.fileName.contains("[923]") })
        let rec932 = try XCTUnwrap(engine.items.first { $0.fileName.contains("[932]") })
        let recRev = try XCTUnwrap(engine.items.first { $0.fileName.contains("Tokyo Revengers") })
        let recMov = try XCTUnwrap(engine.items.first { $0.fileName.contains("ExampleFilm") })

        XCTAssertEqual(rec923.kind, .seriesEpisode)
        XCTAssertEqual(rec923.episodeNumber, 923)
        XCTAssertEqual(rec932.kind, .seriesEpisode)
        XCTAssertEqual(rec932.episodeNumber, 932)
        XCTAssertEqual(recRev.kind, .seriesEpisode)
        XCTAssertEqual(recRev.episodeNumber, 1)
        XCTAssertEqual(recMov.kind, .movie, "Four-digit release year inside brackets must remain movie")

        // Simulate stale pre-fix record misclassified as movie with scraped metadata + user watch progress
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
        defer { if let db { sqlite3_close(db) } }
        let updateSQL = """
            UPDATE media_items
            SET kind = 'movie',
                tmdb_id = 1542261,
                poster_url = 'https://stale.example/poster.jpg',
                overview = 'stale movie overview',
                auto_scrape_attempted_at = 1700000000,
                position_seconds = 123,
                duration_seconds = 1400,
                watch_state = 'inProgress',
                custom_title = 'Custom Name'
            WHERE path = ?;
        """
        var stmt: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(db, updateSQL, -1, &stmt, nil), SQLITE_OK)
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt, 1, rec923.path, -1, transient)
        XCTAssertEqual(sqlite3_step(stmt), SQLITE_DONE)
        sqlite3_finalize(stmt)

        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()
        XCTAssertEqual(reloaded.items.first { $0.path == rec923.path }?.kind, .movie)

        await reloaded.rescanAll()
        let fixed = try XCTUnwrap(reloaded.items.first { $0.path == rec923.path })
        XCTAssertEqual(fixed.kind, .seriesEpisode, "Rescan must correct stale movie kind to seriesEpisode")
        XCTAssertNil(fixed.tmdbId, "Rescan kind change must clear stale TMDB ID")
        XCTAssertNil(fixed.posterUrl, "Rescan kind change must clear stale poster URL")
        XCTAssertEqual(fixed.autoScrapeAttemptedAt, 0, "Rescan kind change must reset auto-scrape attempt timestamp")
        XCTAssertEqual(fixed.positionSeconds, 123, accuracy: 0.1, "Rescan kind change must preserve playback progress")
        XCTAssertEqual(fixed.watchState, .inProgress, "Rescan kind change must preserve watch state")
        XCTAssertEqual(fixed.title, "Custom Name", "Rescan kind change must preserve custom title")
    }

    #if !GITHUB_ACTIONS
    @MainActor
    func testMovieVersionGroupingAndSharedProgressSync() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkMovieVersions-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dirA = tempDir.appendingPathComponent("SourceA", isDirectory: true)
        let dirB = tempDir.appendingPathComponent("SourceB", isDirectory: true)
        try FileManager.default.createDirectory(at: dirA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirB, withIntermediateDirectories: true)

        let v4kURL = dirA.appendingPathComponent("OldHero (2026) - 2160p.mp4")
        let v1080URL = dirA.appendingPathComponent("OldHero (2026) - 1080p.mkv")
        let otherSourceURL = dirB.appendingPathComponent("OldHero (2026) - 1080p.mp4")
        for url in [v4kURL, v1080URL, otherSourceURL] {
            try Data("dummy".utf8).write(to: url)
        }

        let engine = SilkMediaLibraryEngine(
            databaseURL: tempDir.appendingPathComponent("library.sqlite"),
            usePersistentBookmarkStorage: false
        )
        let addedA = await engine.addLocalSource(url: dirA, displayName: "SourceA")
        let addedB = await engine.addLocalSource(url: dirB, displayName: "SourceB")
        let srcA = try XCTUnwrap(addedA)
        let srcB = try XCTUnwrap(addedB)
        XCTAssertEqual(engine.items.count, 3)

        let v4kPath = try XCTUnwrap(engine.items.first { $0.sourceId == srcA.id && $0.fileName.contains("2160p") }?.path)
        let v1080Path = try XCTUnwrap(engine.items.first { $0.sourceId == srcA.id && $0.fileName.contains("1080p") }?.path)
        let otherPath = try XCTUnwrap(engine.items.first { $0.sourceId == srcB.id }?.path)

        for p in [v4kPath, v1080Path, otherPath] {
            await engine.updateRecordMetadata(
                path: p,
                genres: ["Drama"],
                overview: "Shared film",
                releaseYear: 2026,
                rating: 8.1,
                tmdbId: 1086176,
                posterUrl: "https://example.com/1086176.jpg"
            )
        }

        let groups = SilkMovieVersionGroupingHelper.groupMovies(engine.items)
        XCTAssertEqual(groups.count, 2, "Same-source same-tmdbId movies merge into one card; cross-source remains separate")
        let groupA = try XCTUnwrap(groups.first { $0.sourceId == srcA.id })
        XCTAssertEqual(groupA.versionCount, 2)
        XCTAssertTrue(groupA.hasMultipleVersions)
        XCTAssertEqual(groupA.primary.path, v4kPath, "Higher spec version must sort first")
        XCTAssertEqual(groupA.highestSpecBadge, "4K")

        // Seed shorter duration on 1080p version, then record progress on 4K version to verify clamp & sync
        await engine.recordPlaybackProgress(path: v1080Path, position: 100, duration: 500)
        await engine.recordPlaybackProgress(path: v4kPath, position: 600, duration: 3600)

        let updated4k = try XCTUnwrap(engine.items.first { $0.path == v4kPath })
        let updated1080 = try XCTUnwrap(engine.items.first { $0.path == v1080Path })
        let updatedOther = try XCTUnwrap(engine.items.first { $0.path == otherPath })
        XCTAssertEqual(updated4k.watchState, .inProgress)
        XCTAssertEqual(updated4k.positionSeconds, 600, accuracy: 0.1)
        XCTAssertEqual(updated1080.watchState, .inProgress)
        XCTAssertEqual(updated1080.positionSeconds, 499, accuracy: 0.1, "Sibling progress must clamp to sibling duration")
        XCTAssertEqual(updatedOther.watchState, .unwatched, "Cross-source record must not sync progress")

        await engine.setWatchState(path: v1080Path, state: .watched)
        XCTAssertEqual(engine.items.first { $0.path == v4kPath }?.watchState, .watched)
        XCTAssertEqual(engine.items.first { $0.path == v1080Path }?.watchState, .watched)
        XCTAssertEqual(engine.items.first { $0.path == otherPath }?.watchState, .unwatched)
    }
    #endif

    @MainActor
    func testWebDAVIncrementalFolderFilterDiffScan() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkWebDAVDiffScan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = SilkMediaLibraryEngine(
            databaseURL: tempDir.appendingPathComponent("library.sqlite"),
            usePersistentBookmarkStorage: false
        )
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWebDAVURLProtocol.self]
        engine.webDAVSessionOverride = URLSession(configuration: config)

        let dirAHits = LockedCounter()
        let dirBHits = LockedCounter()
        let rootHits = LockedCounter()

        MockWebDAVURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let path = SilkWebDAVClient.decodedPath(for: url)
            if path == "/dav" || path == "/dav/" {
                rootHits.increment()
                let xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/dav/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/DirA/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/DirB/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
                return (HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(xml.utf8))
            }
            if path == "/dav/DirA" || path == "/dav/DirA/" {
                dirAHits.increment()
                let xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/dav/DirA/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/DirA/MovieA.2026.1080p.mkv</D:href><D:propstat><D:prop><D:getcontentlength>52428800</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
                return (HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(xml.utf8))
            }
            if path == "/dav/DirB" || path == "/dav/DirB/" {
                dirBHits.increment()
                let xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response><D:href>/dav/DirB/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                  <D:response><D:href>/dav/DirB/MovieB.2026.2160p.mkv</D:href><D:propstat><D:prop><D:getcontentlength>82428800</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
                </D:multistatus>
                """
                return (HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(xml.utf8))
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
        }

        let addResult = await engine.addWebDAVSource(
            url: "https://mock.diffscan.test/dav",
            displayName: "DiffScanDAV",
            includedRelativePaths: ["DirA"],
            scanImmediately: true
        )
        let source = try addResult.get()
        XCTAssertEqual(engine.items.map(\.fileName), ["MovieA.2026.1080p.mkv"])
        XCTAssertEqual(dirAHits.value, 1)
        XCTAssertEqual(dirBHits.value, 0)

        let movieAPath = try XCTUnwrap(engine.items.first?.path)
        await engine.updateRecordMetadata(
            path: movieAPath,
            genres: ["Sci-Fi"],
            overview: "Keep me",
            releaseYear: 2026,
            rating: 8.5,
            tmdbId: 777001,
            posterUrl: "https://example.com/a.jpg"
        )
        await engine.recordPlaybackProgress(path: movieAPath, position: 300, duration: 3600)

        let dirABeforeAdd = dirAHits.value
        let rootBeforeAdd = rootHits.value

        // Add DirB -> should incrementally scan only DirB without re-scanning DirA or root
        await engine.updateSourceFolderFilters(
            id: source.id,
            includedRelativePaths: ["DirA", "DirB"],
            excludedRelativePaths: [],
            rescan: true
        )
        for _ in 0..<250 {
            if !engine.isScanning && engine.items.contains(where: { $0.fileName == "MovieB.2026.2160p.mkv" }) {
                break
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }

        XCTAssertEqual(Set(engine.items.map(\.fileName)), Set(["MovieA.2026.1080p.mkv", "MovieB.2026.2160p.mkv"]))
        XCTAssertEqual(dirAHits.value, dirABeforeAdd, "Incremental folder add must not re-scan existing DirA")
        XCTAssertEqual(rootHits.value, rootBeforeAdd, "Incremental folder add must not re-scan root")
        XCTAssertEqual(dirBHits.value, 1, "Incremental folder add must scan newly added DirB")
        let keptA = try XCTUnwrap(engine.items.first { $0.path == movieAPath })
        XCTAssertEqual(keptA.tmdbId, 777001)
        XCTAssertEqual(keptA.positionSeconds, 300, accuracy: 0.1)

        // Remove DirA -> should prune locally with zero network requests
        let dirABeforeRemove = dirAHits.value
        let dirBBeforeRemove = dirBHits.value
        let rootBeforeRemove = rootHits.value
        await engine.updateSourceFolderFilters(
            id: source.id,
            includedRelativePaths: ["DirB"],
            excludedRelativePaths: [],
            rescan: true
        )
        try await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertEqual(engine.items.map(\.fileName), ["MovieB.2026.2160p.mkv"])
        XCTAssertEqual(dirAHits.value, dirABeforeRemove, "Removing a folder must issue zero requests to DirA")
        XCTAssertEqual(dirBHits.value, dirBBeforeRemove, "Removing a folder must issue zero requests to DirB")
        XCTAssertEqual(rootHits.value, rootBeforeRemove, "Removing a folder must issue zero requests to root")
    }

    @MainActor
    func testDatedProgramMergesAsYearSeasonSeriesAndRescanMigrates() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkDatedProgram-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let mediaDir = tempDir.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let ep2017a = mediaDir.appendingPathComponent("《国宝档案》 20170102 展翅之初——第一面五星红旗.mp4")
        let ep2017b = mediaDir.appendingPathComponent("《国宝档案》 20170202 三坊七巷——《与妻书》里的家国大义.mp4")
        let ep2018a = mediaDir.appendingPathComponent("《国宝档案》 20180109 探秘西陵.mp4")
        let invalidDate = mediaDir.appendingPathComponent("《测试》 20170231 无效日期.mp4")
        let normalMovie = mediaDir.appendingPathComponent("Example (2017) 1080p.mkv")
        for url in [ep2017a, ep2017b, ep2018a, invalidDate, normalMovie] {
            try Data("dummy".utf8).write(to: url)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        let added = await engine.addLocalSource(url: mediaDir, displayName: "DocsTest")
        XCTAssertNotNil(added)
        XCTAssertEqual(engine.items.count, 5)

        let r1 = try XCTUnwrap(engine.items.first { $0.fileName.contains("20170102") })
        let r2 = try XCTUnwrap(engine.items.first { $0.fileName.contains("20170202") })
        let r3 = try XCTUnwrap(engine.items.first { $0.fileName.contains("20180109") })
        let rInvalid = try XCTUnwrap(engine.items.first { $0.fileName.contains("20170231") })
        let rMovie = try XCTUnwrap(engine.items.first { $0.fileName.contains("Example") })

        XCTAssertEqual(r1.kind, .seriesEpisode)
        XCTAssertEqual(r1.seriesName, "国宝档案")
        XCTAssertEqual(r1.seasonNumber, 2017)
        XCTAssertEqual(r1.episodeNumber, 102)
        XCTAssertEqual(r1.title, "01-02 · 展翅之初——第一面五星红旗")

        XCTAssertEqual(r2.kind, .seriesEpisode)
        XCTAssertEqual(r2.seriesName, "国宝档案")
        XCTAssertEqual(r2.seasonNumber, 2017)
        XCTAssertEqual(r2.episodeNumber, 202)

        XCTAssertEqual(r3.kind, .seriesEpisode)
        XCTAssertEqual(r3.seriesName, "国宝档案")
        XCTAssertEqual(r3.seasonNumber, 2018)
        XCTAssertEqual(r3.episodeNumber, 109)

        XCTAssertEqual(rInvalid.kind, .movie, "Invalid calendar date must not classify as dated series")
        XCTAssertEqual(rMovie.kind, .movie, "Four-digit release year must remain movie")

        let buckets = SilkSeriesGroupingHelper.groupEpisodes(engine.items.filter { $0.kind == .seriesEpisode })
        XCTAssertEqual(buckets.count, 1, "All dated episodes of 国宝档案 must merge into one series card")
        XCTAssertEqual(buckets.first?.displayName, "国宝档案")
        XCTAssertEqual(buckets.first?.episodes.count, 3)

        // Simulate legacy movie row in SQLite and verify rescan migrates kind + season + episode while preserving progress
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
        defer { if let db { sqlite3_close(db) } }
        let sql = """
            UPDATE media_items
            SET kind = 'movie',
                series_name = NULL,
                season_number = NULL,
                episode_number = NULL,
                tmdb_id = 99999,
                auto_scrape_attempted_at = 1700000000,
                position_seconds = 95,
                duration_seconds = 1500,
                watch_state = 'inProgress'
            WHERE path = ?;
        """
        var stmt: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(db, sql, -1, &stmt, nil), SQLITE_OK)
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt, 1, r2.path, -1, transient)
        XCTAssertEqual(sqlite3_step(stmt), SQLITE_DONE)
        sqlite3_finalize(stmt)

        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()
        XCTAssertEqual(reloaded.items.first { $0.path == r2.path }?.kind, .movie)

        await reloaded.rescanAll()
        let migrated = try XCTUnwrap(reloaded.items.first { $0.path == r2.path })
        XCTAssertEqual(migrated.kind, .seriesEpisode)
        XCTAssertEqual(migrated.seriesName, "国宝档案")
        XCTAssertEqual(migrated.seasonNumber, 2017)
        XCTAssertEqual(migrated.episodeNumber, 202)
        XCTAssertNil(migrated.tmdbId)
        XCTAssertEqual(migrated.autoScrapeAttemptedAt, 0)
        XCTAssertEqual(migrated.positionSeconds, 95, accuracy: 0.1)
        XCTAssertEqual(migrated.watchState, .inProgress)
    }

    #if !GITHUB_ACTIONS
    @MainActor
    func testBatchAssignToSeriesPreservesTitlesAndLocksAcrossRescan() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkBatchMergeSeries-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("library.sqlite")
        let mediaDir = tempDir.appendingPathComponent("Clips", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let clip1 = mediaDir.appendingPathComponent("颂簋.mp4")
        let clip2 = mediaDir.appendingPathComponent("唐代公主金冠.mp4")
        let unrelated = mediaDir.appendingPathComponent("OtherFilm (2025).mkv")
        for url in [clip1, clip2, unrelated] {
            try Data("dummy".utf8).write(to: url)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        let added = await engine.addLocalSource(url: mediaDir, displayName: "ClipsTest")
        XCTAssertNotNil(added)
        XCTAssertEqual(engine.items.filter { $0.kind == .movie }.count, 3)

        let p1 = try XCTUnwrap(engine.items.first { $0.fileName == "颂簋.mp4" }?.path)
        let p2 = try XCTUnwrap(engine.items.first { $0.fileName == "唐代公主金冠.mp4" }?.path)
        let pOther = try XCTUnwrap(engine.items.first { $0.fileName.contains("OtherFilm") }?.path)

        await engine.recordPlaybackProgress(path: p1, position: 88, duration: 900)
        await engine.batchAssignToSeries(paths: [p1, p2], seriesName: "国宝档案", seasonNumber: 0)

        let m1 = try XCTUnwrap(engine.items.first { $0.path == p1 })
        let m2 = try XCTUnwrap(engine.items.first { $0.path == p2 })
        let mOther = try XCTUnwrap(engine.items.first { $0.path == pOther })

        XCTAssertEqual(m1.kind, .seriesEpisode)
        XCTAssertEqual(m1.seriesName, "国宝档案")
        XCTAssertEqual(m1.title, "颂簋", "Original title must be preserved")
        XCTAssertEqual(m1.seasonNumber, 0)
        XCTAssertEqual(m1.positionSeconds, 88, accuracy: 0.1)

        XCTAssertEqual(m2.kind, .seriesEpisode)
        XCTAssertEqual(m2.seriesName, "国宝档案")
        XCTAssertEqual(m2.title, "唐代公主金冠", "Original title must be preserved")
        XCTAssertEqual(m2.seasonNumber, 0)
        XCTAssertEqual(Set([m1.episodeNumber, m2.episodeNumber]), Set([1, 2]))

        XCTAssertEqual(mOther.kind, .movie)

        let buckets = SilkSeriesGroupingHelper.groupEpisodes(engine.items.filter { $0.kind == .seriesEpisode })
        XCTAssertEqual(buckets.count, 1)
        XCTAssertEqual(buckets.first?.displayName, "国宝档案")

        // Rescan must not revert manually assigned series items back to movie
        await engine.rescanAll()
        let r1 = try XCTUnwrap(engine.items.first { $0.path == p1 })
        let r2 = try XCTUnwrap(engine.items.first { $0.path == p2 })
        XCTAssertEqual(r1.kind, .seriesEpisode)
        XCTAssertEqual(r1.seriesName, "国宝档案")
        XCTAssertEqual(r1.title, "颂簋")
        XCTAssertEqual(r1.seasonNumber, 0)
        XCTAssertEqual(r2.kind, .seriesEpisode)
        XCTAssertEqual(r2.seriesName, "国宝档案")
        XCTAssertEqual(r2.title, "唐代公主金冠")
    }

    @MainActor
    func testFolderDominantSeriesAutoFoldsOrphansWithoutTouchingMixedFolders() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkFolderAutoFold-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let showDir = tempDir.appendingPathComponent("国宝档案·探秘紫禁城 (2015) {tmdbid-234977}", isDirectory: true)
        let mixedDir = tempDir.appendingPathComponent("每日更新", isDirectory: true)
        try FileManager.default.createDirectory(at: showDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mixedDir, withIntermediateDirectories: true)

        for name in [
            "《国宝档案》 20170102 展翅之初.mp4",
            "《国宝档案》 20170103 古巷往事.mp4",
            "《国宝档案》 20170104 丝路传奇.mp4",
            "《国宝档案》 20170105 探秘西陵.mp4",
            "《国宝档案》 20170106 三坊七巷.mp4",
            "《国宝档案》 20170107 晚清往事.mp4",
            "颂簋.mp4",
            "唐代公主金冠.mp4"
        ] {
            try Data("dummy".utf8).write(to: showDir.appendingPathComponent(name))
        }

        for name in [
            "[ANi] ShowOne - 01 [1080P].mp4",
            "[ANi] ShowTwo - 01 [1080P].mp4",
            "[ANi] ShowThree - 01 [1080P].mp4",
            "StandaloneMovie (2025) 1080p.mkv"
        ] {
            try Data("dummy".utf8).write(to: mixedDir.appendingPathComponent(name))
        }

        let engine = SilkMediaLibraryEngine(
            databaseURL: tempDir.appendingPathComponent("library.sqlite"),
            usePersistentBookmarkStorage: false
        )
        let added = await engine.addLocalSource(url: tempDir, displayName: "AutoFoldTest")
        XCTAssertNotNil(added)

        let orphan1 = try XCTUnwrap(engine.items.first { $0.fileName == "颂簋.mp4" })
        let orphan2 = try XCTUnwrap(engine.items.first { $0.fileName == "唐代公主金冠.mp4" })
        XCTAssertEqual(orphan1.kind, .seriesEpisode, "Orphan clip in dominant series folder must auto-fold into series")
        XCTAssertEqual(orphan1.seriesName, "国宝档案")
        XCTAssertEqual(orphan1.title, "颂簋", "Original title must be preserved")
        XCTAssertEqual(orphan1.seasonNumber, 0)
        XCTAssertEqual(orphan2.kind, .seriesEpisode)
        XCTAssertEqual(orphan2.seriesName, "国宝档案")
        XCTAssertEqual(orphan2.title, "唐代公主金冠")
        XCTAssertEqual(orphan2.seasonNumber, 0)

        let guobaoBuckets = SilkSeriesGroupingHelper.groupEpisodes(engine.items.filter { $0.seriesName == "国宝档案" })
        XCTAssertEqual(guobaoBuckets.count, 1)
        XCTAssertEqual(guobaoBuckets.first?.episodes.count, 8)

        let mixedMovie = try XCTUnwrap(engine.items.first { $0.fileName.contains("StandaloneMovie") })
        XCTAssertEqual(mixedMovie.kind, .movie, "Standalone movie inside mixed folder must remain movie")
    }

    @MainActor
    func testRecognitionCleanupRangeFoldersTopPrefixAndTrailingEpisodes() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkRecognitionCleanup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fm = FileManager.default
        let rangeShowDir = tempDir.appendingPathComponent("电视剧/猪猪侠 (2006) {tmdbid-217772}/001-420集4K", isDirectory: true)
        let trailingShowDir = tempDir.appendingPathComponent("电视剧/小宝与康熙", isDirectory: true)
        let topMoviesDir = tempDir.appendingPathComponent("电影", isDirectory: true)
        let langShowDir = tempDir.appendingPathComponent("动漫/灵剑尊（2019）", isDirectory: true)
        for d in [rangeShowDir, trailingShowDir, topMoviesDir, langShowDir] {
            try fm.createDirectory(at: d, withIntermediateDirectories: true)
        }
        let dummyData = Data(repeating: 0, count: 16)
        try dummyData.write(to: rangeShowDir.appendingPathComponent("E01.mp4"))
        try dummyData.write(to: rangeShowDir.appendingPathComponent("E02.mp4"))
        try dummyData.write(to: trailingShowDir.appendingPathComponent("小宝与康熙01.mkv"))
        try dummyData.write(to: trailingShowDir.appendingPathComponent("小宝与康熙02.mkv"))
        try dummyData.write(to: trailingShowDir.appendingPathComponent("小宝与康熙10.mkv"))
        try dummyData.write(to: trailingShowDir.appendingPathComponent("16完结.mp4"))
        try dummyData.write(to: langShowDir.appendingPathComponent("S01E01.mp4"))
        try dummyData.write(to: topMoviesDir.appendingPathComponent("Top002.这个杀手不太冷(导演剪辑版).Leon.1994.Bluray.1080p.x265.GREENOTEA.mkv"))
        try dummyData.write(to: topMoviesDir.appendingPathComponent("终结者 2.mkv"))

        let engine = SilkMediaLibraryEngine(
            databaseURL: tempDir.appendingPathComponent("library.sqlite"),
            usePersistentBookmarkStorage: false
        )
        let added = await engine.addLocalSource(url: tempDir, displayName: "CleanupTest")
        XCTAssertNotNil(added)

        let pigEp = try XCTUnwrap(engine.items.first { $0.path.contains("217772") && $0.fileName == "E01.mp4" })
        XCTAssertEqual(pigEp.kind, .seriesEpisode)
        XCTAssertEqual(pigEp.seriesName, "猪猪侠", "Range folder must climb to parent and strip {tmdbid-...} + (year)")

        let xiaobao10 = try XCTUnwrap(engine.items.first { $0.fileName == "小宝与康熙10.mkv" })
        XCTAssertEqual(xiaobao10.kind, .seriesEpisode)
        XCTAssertEqual(xiaobao10.episodeNumber, 10)
        let ep16End = try XCTUnwrap(engine.items.first { $0.fileName == "16完结.mp4" })
        XCTAssertEqual(ep16End.kind, .seriesEpisode)
        XCTAssertEqual(ep16End.episodeNumber, 16)

        let ling = try XCTUnwrap(engine.items.first { $0.path.contains("灵剑尊") })
        XCTAssertEqual(ling.seriesName, "灵剑尊", "Fullwidth year parens must be stripped from seriesName")

        let leon = try XCTUnwrap(engine.items.first { $0.fileName.contains("Top002") })
        XCTAssertEqual(leon.kind, .movie)
        XCTAssertFalse(leon.title.lowercased().contains("top002"))
        XCTAssertFalse(leon.title.contains("导演剪辑版"))

        let term2 = try XCTUnwrap(engine.items.first { $0.fileName == "终结者 2.mkv" })
        XCTAssertEqual(term2.kind, .movie, "Single-digit movie sequel inside 电影 must stay movie")
    }

    func testPropfindHTTP2StatusWithoutReasonPhraseAndRejectsInvalidStatus() throws {
        let requestURL = try XCTUnwrap(SilkWebDAVClient.normalizeBaseURL("https://nas.local/dav/"))
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/dav/</D:href>
            <D:propstat>
              <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
              <D:status>HTTP/2 200</D:status>
            </D:propstat>
          </D:response>
          <D:response>
            <D:href>/dav/NoReasonPhrase.mkv</D:href>
            <D:propstat>
              <D:prop>
                <D:resourcetype/>
                <D:getcontentlength>4096</D:getcontentlength>
              </D:prop>
              <D:status>HTTP/2 200</D:status>
            </D:propstat>
          </D:response>
          <D:response>
            <D:href>/dav/Invalid2000.mkv</D:href>
            <D:propstat>
              <D:prop>
                <D:resourcetype/>
                <D:getcontentlength>8192</D:getcontentlength>
              </D:prop>
              <D:status>HTTP/2 2000 OK</D:status>
            </D:propstat>
          </D:response>
          <D:response>
            <D:href>/dav/NotFound404.mkv</D:href>
            <D:propstat>
              <D:prop>
                <D:resourcetype/>
                <D:getcontentlength>1024</D:getcontentlength>
              </D:prop>
              <D:status>HTTP/2 404</D:status>
            </D:propstat>
          </D:response>
        </D:multistatus>
        """
        let entries = try SilkWebDAVClient.parsePropfindResponse(data: Data(xml.utf8), requestURL: requestURL)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.name, "NoReasonPhrase.mkv")
        XCTAssertEqual(entries.first?.contentLength, 4096)
    }

    func testWebDAVCancellationPropagatesAsCancellationError() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWebDAVURLProtocol.self]
        let client = SilkWebDAVClient(session: URLSession(configuration: config))
        let baseURL = try XCTUnwrap(SilkWebDAVClient.normalizeBaseURL("https://cancel.local/dav/"))
        let fileURL = baseURL.appendingPathComponent("movie.mkv")

        MockWebDAVURLProtocol.handler = { _ in
            throw URLError(.cancelled)
        }

        do {
            _ = try await client.listDirectory(at: baseURL, username: "u", password: "p")
            XCTFail("Expected CancellationError from listDirectory")
        } catch is CancellationError {
            // Expected
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }

        do {
            _ = try await client.fetchData(at: fileURL, username: "u", password: "p")
            XCTFail("Expected CancellationError from fetchData")
        } catch is CancellationError {
            // Expected
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }

        let probe = await client.testConnection(baseURL: baseURL, username: "u", password: "p")
        XCTAssertEqual(probe, .failure(.cancelled))
    }

    func testDigestNonceCountIncrementsAndMultiChallengePrefersDigestThenFallsBackToBasic() async throws {
        // 1. Multi-challenge helper: Basic before Digest selects Digest; auth-int-only returns nil.
        let multiHeader = #"Basic realm="WebDAV", Digest realm="NAS", nonce="abc123", qop="auth", opaque="op1""#
        let parsedDigest = SilkWebDAVClient.buildDigestAuthorizationHeader(
            challengeHeader: multiHeader,
            method: "PROPFIND",
            uriPath: "/dav/",
            username: "alice",
            password: "secret",
            nc: "00000001",
            cnonce: "deadbeef"
        )
        XCTAssertNotNil(parsedDigest)
        XCTAssertTrue(parsedDigest?.hasPrefix("Digest ") == true)
        XCTAssertTrue(parsedDigest?.contains("nc=00000001") == true)

        let unsupportedQop = #"Basic realm="WebDAV", Digest realm="NAS", nonce="abc123", qop="auth-int""#
        XCTAssertNil(
            SilkWebDAVClient.buildDigestAuthorizationHeader(
                challengeHeader: unsupportedQop,
                method: "PROPFIND",
                uriPath: "/dav/",
                username: "alice",
                password: "secret"
            )
        )

        // 2. End-to-end client cache: nc increments 1 -> 2 without extra 401, stale=true resets to new nonce + nc=1.
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWebDAVURLProtocol.self]
        let client = SilkWebDAVClient(session: URLSession(configuration: config))
        let baseURL = try XCTUnwrap(SilkWebDAVClient.normalizeBaseURL("https://digest-nc.local/dav/"))
        let sentAuths = LockedStrings()
        let requestIndex = LockedCounter()
        let emptyMultiStatus = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/dav/</D:href>
            <D:propstat>
              <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
        </D:multistatus>
        """.utf8)

        MockWebDAVURLProtocol.handler = { req in
            let auth = req.value(forHTTPHeaderField: "Authorization") ?? ""
            sentAuths.append(auth)
            let idx = requestIndex.incrementAndGet()
            let url = req.url ?? baseURL
            if idx == 1 {
                let res = HTTPURLResponse(
                    url: url,
                    statusCode: 401,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["WWW-Authenticate": multiHeader]
                )!
                return (res, Data())
            }
            if idx == 4 {
                let staleHeader = #"Digest realm="NAS", nonce="nonce2", qop="auth", stale=true, opaque="op1""#
                let res = HTTPURLResponse(
                    url: url,
                    statusCode: 401,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["WWW-Authenticate": staleHeader]
                )!
                return (res, Data())
            }
            let res = HTTPURLResponse(
                url: url,
                statusCode: 207,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/xml"]
            )!
            return (res, emptyMultiStatus)
        }

        _ = try await client.listDirectory(at: baseURL, username: "alice", password: "secret")
        _ = try await client.listDirectory(at: baseURL, username: "alice", password: "secret")
        _ = try await client.listDirectory(at: baseURL, username: "alice", password: "secret")

        let captured = sentAuths.snapshot()
        XCTAssertEqual(captured.count, 5)
        XCTAssertTrue(captured[0].hasPrefix("Basic "))
        XCTAssertTrue(captured[1].contains(#"nonce="abc123""#) && captured[1].contains("nc=00000001"))
        XCTAssertTrue(captured[2].contains(#"nonce="abc123""#) && captured[2].contains("nc=00000002"))
        XCTAssertTrue(captured[3].contains(#"nonce="abc123""#) && captured[3].contains("nc=00000003"))
        XCTAssertTrue(captured[4].contains(#"nonce="nonce2""#) && captured[4].contains("nc=00000001"))

        // 3. auth-int-only Digest with Basic offered falls back to Basic on an unprimed public HTTP origin.
        let basicFallbackClient = SilkWebDAVClient(session: URLSession(configuration: config))
        let fallbackURL = try XCTUnwrap(SilkWebDAVClient.normalizeBaseURL("http://basic-fallback.example/dav/"))
        let fallbackAuths = LockedStrings()
        let fallbackCount = LockedCounter()
        MockWebDAVURLProtocol.handler = { req in
            fallbackAuths.append(req.value(forHTTPHeaderField: "Authorization") ?? "")
            let idx = fallbackCount.incrementAndGet()
            let url = req.url ?? fallbackURL
            if idx == 1 {
                let res = HTTPURLResponse(
                    url: url,
                    statusCode: 401,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["WWW-Authenticate": unsupportedQop]
                )!
                return (res, Data())
            }
            let res = HTTPURLResponse(
                url: url,
                statusCode: 207,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/xml"]
            )!
            return (res, emptyMultiStatus)
        }
        _ = try await basicFallbackClient.listDirectory(at: fallbackURL, username: "alice", password: "secret")
        let fallbackCaptured = fallbackAuths.snapshot()
        XCTAssertEqual(fallbackCaptured.count, 2)
        XCTAssertEqual(fallbackCaptured[0], "")
        XCTAssertTrue(fallbackCaptured[1].hasPrefix("Basic "))
    }

    @MainActor
    func testWebDAVScanRetries429WithRetryAfterHeader() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkRetryAfter-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWebDAVURLProtocol.self]
        let engine = SilkMediaLibraryEngine(
            databaseURL: tempDir.appendingPathComponent("library.sqlite"),
            usePersistentBookmarkStorage: false
        )
        engine.webDAVSessionOverride = URLSession(configuration: config)
        let baseURLString = "https://retry-after-test.local/dav/"
        defer {
            SilkWebDAVClient.deleteCredential(url: baseURLString, username: "tester")
        }

        let attempts = LockedCounter()
        let okXML = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/dav/</D:href>
            <D:propstat>
              <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
              <D:status>HTTP/2 200</D:status>
            </D:propstat>
          </D:response>
          <D:response>
            <D:href>/dav/RetryMovie%20(2025).mkv</D:href>
            <D:propstat>
              <D:prop>
                <D:resourcetype/>
                <D:getcontentlength>1048576</D:getcontentlength>
              </D:prop>
              <D:status>HTTP/2 200</D:status>
            </D:propstat>
          </D:response>
        </D:multistatus>
        """.utf8)

        MockWebDAVURLProtocol.handler = { req in
            let idx = attempts.incrementAndGet()
            let url = req.url ?? URL(string: baseURLString)!
            // Call 1: connectivity test inside addWebDAVSource succeeds; Call 2: scan gets 429 + Retry-After: 0; Call 3: retry succeeds.
            if idx == 2 {
                let res = HTTPURLResponse(
                    url: url,
                    statusCode: 429,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Retry-After": "0"]
                )!
                return (res, Data())
            }
            let res = HTTPURLResponse(
                url: url,
                statusCode: 207,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/xml"]
            )!
            return (res, okXML)
        }

        let result = await engine.addWebDAVSource(
            url: baseURLString,
            username: "tester",
            password: "pw",
            displayName: "RetryDAV"
        )
        if case .failure(let err) = result {
            XCTFail("Expected WebDAV source add + scan retry to succeed, got \(err)")
        }
        XCTAssertGreaterThanOrEqual(attempts.value, 3)
        XCTAssertEqual(engine.items.count, 1)
        XCTAssertEqual(engine.items.first?.fileName, "RetryMovie (2025).mkv")
    }

    @MainActor
    func testSearchItemsEscapesFTSOperatorsAndSingleCharCJKFallback() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkSearchEscape-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try Data("a".utf8).write(to: tempDir.appendingPathComponent("流浪地球2.mkv"))
        try Data("b".utf8).write(to: tempDir.appendingPathComponent("100% Real.mkv"))
        try Data("c".utf8).write(to: tempDir.appendingPathComponent("1000 Real.mkv"))
        try Data("d".utf8).write(to: tempDir.appendingPathComponent("foo_bar.mkv"))
        try Data("e".utf8).write(to: tempDir.appendingPathComponent("fooxbar.mkv"))

        let engine = SilkMediaLibraryEngine(
            databaseURL: tempDir.appendingPathComponent("library.sqlite"),
            usePersistentBookmarkStorage: false
        )
        _ = await engine.addLocalSource(url: tempDir, displayName: "SearchTest")
        XCTAssertEqual(engine.items.count, 5)

        let singleChar = await engine.search(query: "流")
        XCTAssertEqual(singleChar.map(\.fileName), ["流浪地球2.mkv"])

        let percentHits = await engine.search(query: "100%")
        XCTAssertEqual(percentHits.map(\.fileName), ["100% Real.mkv"])

        let underscoreHits = await engine.search(query: "foo_bar")
        XCTAssertEqual(underscoreHits.map(\.fileName), ["foo_bar.mkv"])

        let operatorQuery = await engine.search(query: "\"foo\" OR NOT (bar)*")
        XCTAssertNotNil(operatorQuery)
    }

    @MainActor
    func testAuthenticatedWebDAVSubtitleDiscoveryViaLoopbackServer() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        let queue = DispatchQueue(label: "com.silkplayer.tests.webdav-sub-loopback")
        let expectedAuth = "Basic " + Data("subuser:subpass".utf8).base64EncodedString()
        let authHeaderHits = LockedCounter()
        let ready = XCTestExpectation(description: "Loopback listener ready")

        listener.stateUpdateHandler = { state in
            if case .ready = state {
                ready.fulfill()
            }
        }

        let srtText = """
        1
        00:00:01,000 --> 00:00:03,000
        Hello Auth Subtitles
        """

        listener.newConnectionHandler = { conn in
            conn.start(queue: queue)
            conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, _, _ in
                guard let data, let raw = String(data: data, encoding: .utf8) else {
                    conn.cancel()
                    return
                }
                let lines = raw.components(separatedBy: "\r\n")
                let requestLine = lines.first ?? ""
                let parts = requestLine.split(separator: " ")
                let method = parts.first.map(String.init) ?? "GET"
                let reqPath = parts.dropFirst().first.map(String.init) ?? "/"
                let authHeader = lines.first { $0.lowercased().hasPrefix("authorization:") }
                    .map { String($0.dropFirst("authorization:".count)).trimmingCharacters(in: .whitespaces) } ?? ""

                func sendResponse(status: String, headers: [String: String], body: Data) {
                    var head = "HTTP/1.1 \(status)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n"
                    for (k, v) in headers {
                        head += "\(k): \(v)\r\n"
                    }
                    head += "\r\n"
                    var packet = Data(head.utf8)
                    packet.append(body)
                    conn.send(content: packet, completion: .contentProcessed { _ in
                        conn.cancel()
                    })
                }

                if authHeader != expectedAuth {
                    sendResponse(
                        status: "401 Unauthorized",
                        headers: ["WWW-Authenticate": #"Basic realm="SubTest""#],
                        body: Data()
                    )
                    return
                }
                authHeaderHits.increment()

                if method == "PROPFIND" && reqPath.hasSuffix("/Subs/") {
                    let subXML = """
                    <?xml version="1.0" encoding="utf-8"?>
                    <D:multistatus xmlns:D="DAV:">
                      <D:response>
                        <D:href>/dav/Subs/</D:href>
                        <D:propstat>
                          <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                          <D:status>HTTP/2 200</D:status>
                        </D:propstat>
                      </D:response>
                      <D:response>
                        <D:href>/dav/Subs/Clip%20A%26B.en.srt</D:href>
                        <D:propstat>
                          <D:prop><D:resourcetype/><D:getcontentlength>\(srtText.utf8.count)</D:getcontentlength></D:prop>
                          <D:status>HTTP/2 200</D:status>
                        </D:propstat>
                      </D:response>
                    </D:multistatus>
                    """
                    sendResponse(status: "207 Multi-Status", headers: ["Content-Type": "application/xml"], body: Data(subXML.utf8))
                    return
                }

                if method == "PROPFIND" {
                    let rootXML = """
                    <?xml version="1.0" encoding="utf-8"?>
                    <D:multistatus xmlns:D="DAV:">
                      <D:response>
                        <D:href>/dav/</D:href>
                        <D:propstat>
                          <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                          <D:status>HTTP/2 200</D:status>
                        </D:propstat>
                      </D:response>
                      <D:response>
                        <D:href>/dav/Clip%20A%26B.mkv</D:href>
                        <D:propstat>
                          <D:prop><D:resourcetype/><D:getcontentlength>4096</D:getcontentlength></D:prop>
                          <D:status>HTTP/2 200</D:status>
                        </D:propstat>
                      </D:response>
                      <D:response>
                        <D:href>/dav/Subs/</D:href>
                        <D:propstat>
                          <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                          <D:status>HTTP/2 200</D:status>
                        </D:propstat>
                      </D:response>
                    </D:multistatus>
                    """
                    sendResponse(status: "207 Multi-Status", headers: ["Content-Type": "application/xml"], body: Data(rootXML.utf8))
                    return
                }

                if method == "GET" && reqPath.contains("Clip%20A%26B.en.srt") {
                    sendResponse(status: "200 OK", headers: ["Content-Type": "text/plain; charset=utf-8"], body: Data(srtText.utf8))
                    return
                }

                sendResponse(status: "404 Not Found", headers: [:], body: Data())
            }
        }

        listener.start(queue: queue)
        await fulfillment(of: [ready], timeout: 5.0)
        defer { listener.cancel() }

        let port = try XCTUnwrap(listener.port?.rawValue)
        let baseURLString = "http://127.0.0.1:\(port)/dav/"
        let addResult = await SilkMediaLibraryEngine.shared.addWebDAVSource(
            url: baseURLString,
            username: "subuser",
            password: "subpass",
            displayName: "SubLoopback",
            scanImmediately: false
        )
        let addedSource = try addResult.get()
        defer {
            let sourceId = addedSource.id
            Task { @MainActor in
                await SilkMediaLibraryEngine.shared.removeSource(id: sourceId)
            }
            SilkWebDAVClient.deleteCredential(url: baseURLString, username: "subuser")
        }

        let model = SilkSubtitleModel()
        let loadedExp = expectation(description: "Authenticated WebDAV subtitle loaded")
        model.onExternalSubtitlesLoaded = {
            loadedExp.fulfill()
        }
        model.url = URL(string: "http://127.0.0.1:\(port)/dav/Clip%20A%26B.mkv")!
        await fulfillment(of: [loadedExp], timeout: 5.0)

        XCTAssertEqual(model.subtitleInfos.count, 1)
        XCTAssertGreaterThanOrEqual(authHeaderHits.value, 3)
        model.selectedSubtitleInfo = model.subtitleInfos.first
        let parts = model.subtitle(currentTime: 1.5)
        XCTAssertFalse(parts.isEmpty)
        XCTAssertTrue(parts.first?.text?.string.contains("Hello Auth Subtitles") == true)

        await SilkMediaLibraryEngine.shared.removeSource(id: addedSource.id)
    }
    #endif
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

    func incrementAndGet() -> Int {
        lock.lock()
        defer { lock.unlock() }
        storage += 1
        return storage
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private final class LockedStrings: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    func append(_ value: String) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }

    func snapshot() -> [String] {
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
