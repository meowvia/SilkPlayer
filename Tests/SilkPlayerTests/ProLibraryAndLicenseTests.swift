import XCTest
import Foundation
import CryptoKit
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class ProLibraryAndLicenseTests: XCTestCase {

    private var tempDirectories: [URL] = []

    override func tearDown() async throws {
        for dir in tempDirectories {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirectories.removeAll()
    }

    private func makeTempDir() throws -> URL {
        let raw = FileManager.default.temporaryDirectory
            .appendingPathComponent("SilkProTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
        let dir = raw.standardizedFileURL.resolvingSymlinksInPath()
        tempDirectories.append(dir)
        return dir
    }

    private var isCIMockEnvironment: Bool {
        isSilkCIMockEnvironment
    }

    private func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func signTestReceipt(
        privateKey: Curve25519.Signing.PrivateKey,
        hardwareId: String,
        expiresAt: TimeInterval? = nil,
        keyId: String = "key_test_01"
    ) throws -> String {
        struct Payload: Encodable {
            let v: Int
            let keyId: String
            let mask: String
            let plan: String
            let maxDevices: Int
            let deviceCount: Int
            let hw: String
            let iat: Double
            let exp: Double?
        }

        let payload = Payload(
            v: 1,
            keyId: keyId,
            mask: "SILK-****-TEST",
            plan: "SilkPlayer Pro",
            maxDevices: 3,
            deviceCount: 1,
            hw: hardwareId,
            iat: Date().timeIntervalSince1970,
            exp: expiresAt
        )
        let payloadData = try JSONEncoder().encode(payload)
        let signature = try privateKey.signature(for: payloadData)
        return "SILK1.\(base64URLEncode(payloadData)).\(base64URLEncode(signature))"
    }

    // MARK: - 1. Asymmetric Ed25519 License Verification Tests

    func testEd25519LicenseVerificationAcceptanceAndRejections() async throws {
        guard !isCIMockEnvironment else { return }

        let privateKey = Curve25519.Signing.PrivateKey()
        let pubBase64 = privateKey.publicKey.rawRepresentation.base64EncodedString()

        let engine = SilkProLicenseEngine(
            publicKeyBase64: pubBase64,
            endpointBase: "https://example.invalid",
            hardwareId: "hw-mac-alpha",
            usePersistentStorage: false
        )

        // Default purchase URL must be empty / nil until store is published
        XCTAssertNil(engine.purchaseURL)
        XCTAssertFalse(engine.isProActive)

        // 1. Valid hardware-bound Ed25519 receipt activates Pro cleanly
        let validToken = try signTestReceipt(privateKey: privateKey, hardwareId: "hw-mac-alpha")
        let outcome = await engine.activate(licenseKey: validToken)
        if case .success(let receipt) = outcome {
            XCTAssertEqual(receipt.keyId, "key_test_01")
            XCTAssertEqual(receipt.hardwareId, "hw-mac-alpha")
            XCTAssertTrue(engine.isProActive)
        } else {
            XCTFail("Expected valid Ed25519 token to succeed, got \(outcome)")
        }

        // 2. Deactivate restores unlicensed state
        await engine.deactivate()
        XCTAssertFalse(engine.isProActive)
        XCTAssertNil(engine.activeReceipt)

        // 3. Tampered payload fails cryptographic signature verification
        let segments = validToken.split(separator: ".").map(String.init)
        var flipped = segments[1]
        let replacementChar: Character = (flipped.first == "A") ? "B" : "A"
        flipped.replaceSubrange(flipped.startIndex...flipped.startIndex, with: String(replacementChar))
        let tamperedToken = "SILK1.\(flipped).\(segments[2])"
        let tamperedVerify = engine.verifySignedToken(tamperedToken)
        XCTAssertEqual(tamperedVerify, .failure(.invalidSignature))

        // 4. Hardware mismatch rejection
        let otherMacToken = try signTestReceipt(privateKey: privateKey, hardwareId: "hw-mac-other")
        XCTAssertEqual(engine.verifySignedToken(otherMacToken), .failure(.hardwareMismatch))

        // 5. Expired token rejection
        let expiredToken = try signTestReceipt(
            privateKey: privateKey,
            hardwareId: "hw-mac-alpha",
            expiresAt: Date().timeIntervalSince1970 - 60
        )
        XCTAssertEqual(engine.verifySignedToken(expiredToken), .failure(.expired))

        // 6. Configurable checkout URL parsing (enforces HTTPS)
        engine.purchaseURLString = "http://insecure.1999909.xyz/buy/silkplayer-pro"
        XCTAssertNil(engine.purchaseURL, "Non-HTTPS URL must be rejected")
        engine.purchaseURLString = "https://checkout.1999909.xyz/buy/silkplayer-pro"
        XCTAssertEqual(engine.purchaseURL?.absoluteString, "https://checkout.1999909.xyz/buy/silkplayer-pro")
    }

    // MARK: - 2. SQLite + FTS5 Stat-Only Indexing, Audio/Video Split, Pinyin Search & Watch Memory

    func testMediaLibraryIndexingSeparationPinyinAndWatchMemoryPersistence() async throws {
        guard !isCIMockEnvironment else { return }

        let root = try makeTempDir()
        let dbURL = root.appendingPathComponent("test_library.sqlite")
        let mediaRoot = root.appendingPathComponent("MediaRoot", isDirectory: true)

        let moviesDir = mediaRoot.appendingPathComponent("Movies", isDirectory: true)
        let seriesDir = mediaRoot.appendingPathComponent("Series/Three Body/Season 01", isDirectory: true)
        let audioDir = mediaRoot.appendingPathComponent("Music/Jay Chou/Fantasy", isDirectory: true)
        try FileManager.default.createDirectory(at: moviesDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: seriesDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: audioDir, withIntermediateDirectories: true)

        let movieFile = moviesDir.appendingPathComponent("流浪地球2.2023.2160p.WEB-DL.HEVC.Atmos.mkv")
        let moviePoster = moviesDir.appendingPathComponent("poster.jpg")
        let ep1File = seriesDir.appendingPathComponent("Three.Body.S01E01.1080p.x265.mp4")
        let ep2File = seriesDir.appendingPathComponent("Three.Body.S01E02.1080p.x265.mp4")
        let track1File = audioDir.appendingPathComponent("01 - 爱在西元前.flac")
        let track2File = audioDir.appendingPathComponent("02 - 简单爱.flac")
        let albumCover = audioDir.appendingPathComponent("cover.jpg")

        for f in [movieFile, moviePoster, ep1File, ep2File, track1File, track2File, albumCover] {
            try Data("dummy-media-bytes".utf8).write(to: f)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        let added = await engine.addLocalSource(url: mediaRoot, displayName: "TestNAS")
        XCTAssertNotNil(added)
        XCTAssertEqual(engine.sources.count, 1)
        XCTAssertEqual(engine.items.count, 5)

        // Verify automatic Movie / Series / Audio classification
        let movies = engine.items.filter { $0.kind == .movie }
        let episodes = engine.items.filter { $0.kind == .seriesEpisode }
        let tracks = engine.items.filter { $0.kind == .audio }
        XCTAssertEqual(movies.count, 1)
        XCTAssertEqual(episodes.count, 2)
        XCTAssertEqual(tracks.count, 2)

        let movie = try XCTUnwrap(movies.first)
        // Spec tags stay empty on initial file scan (populated later via FFmpeg header probing, never guessed from filename)
        XCTAssertEqual(movie.resolutionTag, "")
        XCTAssertEqual(movie.videoCodecTag, "")
        XCTAssertEqual(movie.audioSpecTag, "")
        XCTAssertEqual(movie.posterPath, moviePoster.path)

        let ep1 = try XCTUnwrap(episodes.first(where: { $0.episodeNumber == 1 }))
        XCTAssertEqual(ep1.seasonNumber, 1)
        XCTAssertEqual(ep1.seriesName, "Three Body")

        let track2 = try XCTUnwrap(tracks.first(where: { $0.trackNumber == 2 }))
        XCTAssertEqual(track2.albumName, "Fantasy")
        XCTAssertEqual(track2.artistName, "Jay Chou")
        XCTAssertEqual(track2.audioSpecTag, "FLAC")
        XCTAssertEqual(track2.posterPath, albumCover.path)

        // Verify FTS5 + Pinyin & Initials Instant Search
        let pinyinMatches = await engine.search(query: "lldq")
        XCTAssertEqual(pinyinMatches.map(\.path), [movieFile.path])

        let audioMatches = await engine.search(query: "jiandan")
        XCTAssertEqual(audioMatches.map(\.path), [track2File.path])

        let codecMatches = await engine.search(query: "Atmos")
        XCTAssertEqual(codecMatches.map(\.path), [movieFile.path])

        // Verify Watch Memory transitions & persistence across incremental re-scan
        await engine.recordPlaybackProgress(path: ep1File.path, position: 620, duration: 2400)
        let afterProgress = engine.items.first(where: { $0.path == ep1File.path })
        XCTAssertEqual(afterProgress?.watchState, .inProgress)
        XCTAssertEqual(afterProgress?.positionSeconds ?? 0, 620, accuracy: 0.1)

        // Add episode 3 and remove episode 2, then rescan
        let ep3File = seriesDir.appendingPathComponent("Three.Body.S01E03.1080p.x265.mp4")
        try Data("ep3".utf8).write(to: ep3File)
        try FileManager.default.removeItem(at: ep2File)
        await engine.rescanAll()

        XCTAssertEqual(engine.items.count, 5)
        XCTAssertNil(engine.items.first(where: { $0.path == ep2File.path }))
        XCTAssertNotNil(engine.items.first(where: { $0.path == ep3File.path }))

        let preservedEp1 = try XCTUnwrap(engine.items.first(where: { $0.path == ep1File.path }))
        XCTAssertEqual(preservedEp1.watchState, .inProgress)
        XCTAssertEqual(preservedEp1.positionSeconds, 620, accuracy: 0.1)

        // Reaching near end transitions cleanly to .watched
        await engine.recordPlaybackProgress(path: ep1File.path, position: 2395, duration: 2400)
        let watchedEp1 = try XCTUnwrap(engine.items.first(where: { $0.path == ep1File.path }))
        XCTAssertEqual(watchedEp1.watchState, .watched)
        XCTAssertEqual(watchedEp1.positionSeconds, 0, accuracy: 0.1)

        // Reopen fresh engine instance pointing to same SQLite file to verify durable disk persistence
        let reloadedEngine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloadedEngine.loadFromDatabase()
        XCTAssertEqual(reloadedEngine.items.count, 5)
        XCTAssertEqual(reloadedEngine.items.first(where: { $0.path == ep1File.path })?.watchState, .watched)
    }

    // MARK: - 3. AppSettings Pro Toggles & Window Integration Tests

    func testProSettingsTogglesAndInitialTabRouting() {
        let settings = AppSettings.shared
        let prevHome = settings.proLibraryHomeEnabled
        let prevHideDrawer = settings.proHideLegacyPlaylistDrawer
        let prevDedicatedAudio = settings.proDedicatedAudioLibrary
        let prevAutoScan = settings.proAutoScanOnLaunch

        defer {
            settings.proLibraryHomeEnabled = prevHome
            settings.proHideLegacyPlaylistDrawer = prevHideDrawer
            settings.proDedicatedAudioLibrary = prevDedicatedAudio
            settings.proAutoScanOnLaunch = prevAutoScan
            settings.requestedSettingsTab = nil
            PlayerWindowManager.shared.closeSettings()
        }

        settings.proLibraryHomeEnabled = false
        XCTAssertFalse(settings.proLibraryHomeEnabled)
        settings.proHideLegacyPlaylistDrawer = false
        XCTAssertFalse(settings.proHideLegacyPlaylistDrawer)
        settings.proDedicatedAudioLibrary = false
        XCTAssertFalse(settings.proDedicatedAudioLibrary)
        settings.proAutoScanOnLaunch = false
        XCTAssertFalse(settings.proAutoScanOnLaunch)

        PlayerWindowManager.shared.openSettings(initialTab: 2)
        XCTAssertEqual(settings.requestedSettingsTab, 2)
        if let win = PlayerWindowManager.shared.settingsWindow {
            XCTAssertEqual(win.minSize.width, 580, accuracy: 0.5)
            XCTAssertEqual(win.maxSize.width, 580, accuracy: 0.5)
            let initialTopEdge = win.frame.maxY
            PlayerWindowManager.shared.updateSettingsWindowHeight(420, animated: false)
            XCTAssertEqual(win.frame.maxY, initialTopEdge, accuracy: 0.5)
        }
    }

    func testAppearanceAndThemeSeparationAndUnifiedDriving() {
        let settings = AppSettings.shared
        let origMode = settings.appearanceMode
        let origTheme = settings.proLibraryTheme

        defer {
            settings.appearanceMode = origMode
            settings.proLibraryTheme = origTheme
            settings.applyAppearance()
        }

        // 1. When Pro is inactive: appearanceMode directly dictates effectiveScheme & effectiveAppearance
        if !SilkProLicenseEngine.shared.isProActive {
            settings.appearanceMode = .light
            XCTAssertEqual(settings.effectiveColorScheme, .light)
            XCTAssertEqual(settings.effectiveNSAppearance, NSAppearance(named: .aqua))

            settings.appearanceMode = .dark
            XCTAssertEqual(settings.effectiveColorScheme, .dark)
            XCTAssertEqual(settings.effectiveNSAppearance, NSAppearance(named: .darkAqua))

            settings.appearanceMode = .system
            XCTAssertNil(settings.effectiveColorScheme)
            XCTAssertNil(settings.effectiveNSAppearance)
        }

        // 2. Pro Theme property validation and persistence
        settings.proLibraryTheme = .nuanbai
        XCTAssertEqual(settings.proLibraryTheme, .nuanbai)
        XCTAssertTrue(settings.proLibraryTheme.isLight)

        settings.proLibraryTheme = .shenghui
        XCTAssertEqual(settings.proLibraryTheme, .shenghui)
        XCTAssertFalse(settings.proLibraryTheme.isLight)

        settings.proLibraryTheme = .iceBlue
        XCTAssertEqual(settings.proLibraryTheme, .iceBlue)
        XCTAssertFalse(settings.proLibraryTheme.isLight)

        settings.proLibraryTheme = .qingci
        XCTAssertEqual(settings.proLibraryTheme, .qingci)
        XCTAssertTrue(settings.proLibraryTheme.isLight)
    }

    // MARK: - 4. SMB Input Parsing & Share Enumeration Tests

    func testSMBInputParsingAndSmbutilShareParsing() {
        guard !isCIMockEnvironment else { return }

        let fullURL = SilkSMBMountService.parseSMBInput("smb://root:s3cr3t@192.168.100.234/HDD1T")
        XCTAssertEqual(fullURL.host, "192.168.100.234")
        XCTAssertEqual(fullURL.share, "HDD1T")
        XCTAssertEqual(fullURL.username, "root")
        XCTAssertEqual(fullURL.password, "s3cr3t")

        let hostOnly = SilkSMBMountService.parseSMBInput("smb://192.168.100.234")
        XCTAssertEqual(hostOnly.host, "192.168.100.234")
        XCTAssertNil(hostOnly.share)
        XCTAssertNil(hostOnly.username)
        XCTAssertNil(hostOnly.password)

        let hostAndShare = SilkSMBMountService.parseSMBInput("192.168.100.234/Cloud")
        XCTAssertEqual(hostAndShare.host, "192.168.100.234")
        XCTAssertEqual(hostAndShare.share, "Cloud")

        let sampleSmbutilOutput = """
        Share                                           Type       Comments
        -------------------------------------------------------------------------------
        Cloud                                           Disk      CloudDrive2
        HDD2T                                           Disk      2TB Media
        HDD1T                                           Disk      1TB Media
        IPC$                                            Pipe      IPC Service (Samba)

        4 shares listed
        """
        let shares = SilkSMBMountService.parseSmbutilViewOutput(sampleSmbutilOutput)
        XCTAssertEqual(shares.map(\.name), ["Cloud", "HDD2T", "HDD1T"])
        XCTAssertFalse(shares.contains(where: { $0.name == "IPC$" }))
    }

    // MARK: - 5. Interactive Tree Folder Whitelist/Blacklist & Lazy Listing Tests

    func testFolderSelectionTreeRulesAndExports() {
        guard !isCIMockEnvironment else { return }
        var rule = SilkFolderSelectionRule(emptyUnselected: true)
        XCTAssertFalse(rule.isActive)
        XCTAssertEqual(rule.state(for: ""), .unchecked)

        // Check only two specific subfolders (whitelist mode)
        rule.toggle("Movies")
        rule.toggle("Anime")
        XCTAssertTrue(rule.isActive)
        XCTAssertEqual(rule.state(for: ""), .mixed)
        XCTAssertEqual(rule.state(for: "Movies"), .checked)
        XCTAssertEqual(rule.state(for: "Private"), .unchecked)
        XCTAssertEqual(rule.exportedIncludedRelativePaths, ["Anime", "Movies"])
        XCTAssertEqual(rule.exportedExcludedRelativePaths, [])

        // Toggle whole root -> becomes checked (no partial exclusions)
        rule.toggle("")
        XCTAssertEqual(rule.state(for: ""), .checked)
        XCTAssertEqual(rule.exportedIncludedRelativePaths, [])
        XCTAssertEqual(rule.exportedExcludedRelativePaths, [])

        // Exclude sensitive folder while keeping root checked
        rule.toggle("Private")
        XCTAssertEqual(rule.state(for: ""), .mixed)
        XCTAssertEqual(rule.state(for: "Private"), .unchecked)
        XCTAssertEqual(rule.state(for: "Movies"), .checked)
        XCTAssertEqual(rule.exportedIncludedRelativePaths, [])
        XCTAssertEqual(rule.exportedExcludedRelativePaths, ["Private"])

        // Re-include one subfolder nested inside excluded folder
        rule.toggle("Private/TravelVideos")
        XCTAssertEqual(rule.state(for: "Private"), .mixed)
        XCTAssertEqual(rule.state(for: "Private/Docs"), .unchecked)
        XCTAssertEqual(rule.state(for: "Private/TravelVideos"), .checked)
        XCTAssertEqual(rule.exportedIncludedRelativePaths, [".", "Private/TravelVideos"])
        XCTAssertEqual(rule.exportedExcludedRelativePaths, ["Private"])
    }

    func testFolderWhitelistBlacklistScanningAndInstantPrune() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("tree_filter.sqlite")
        let rootDir = tempDir.appendingPathComponent("NASShare", isDirectory: true)
        let moviesDir = rootDir.appendingPathComponent("Movies", isDirectory: true)
        let privateDir = rootDir.appendingPathComponent("Private", isDirectory: true)
        let travelDir = privateDir.appendingPathComponent("TravelVideos", isDirectory: true)
        let workDir = rootDir.appendingPathComponent("Work", isDirectory: true)
        let eaDir = rootDir.appendingPathComponent("@eaDir", isDirectory: true)
        let recycleDir = rootDir.appendingPathComponent("#recycle", isDirectory: true)

        for dir in [moviesDir, travelDir, workDir, eaDir, recycleDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let publicMovie = moviesDir.appendingPathComponent("Dune.2021.2160p.mkv")
        let secretClip = privateDir.appendingPathComponent("SecretClip.mp4")
        let tripVideo = travelDir.appendingPathComponent("Trip2025.mkv")
        let workDemo = workDir.appendingPathComponent("MeetingDemo.mp4")
        let eaThumb = eaDir.appendingPathComponent("SYNOINDEX.mp4")
        let deleted = recycleDir.appendingPathComponent("Trash.mkv")
        for f in [publicMovie, secretClip, tripVideo, workDemo, eaThumb, deleted] {
            try Data("m".utf8).write(to: f)
        }

        // Lazy 1-level listing ignores NAS junk directories and does not descend recursively
        let topDirs = SilkSMBMountService.listImmediateSubfolders(rootPath: rootDir.path)
        XCTAssertEqual(topDirs.map(\.name), ["Movies", "Private", "Work"])

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        let addedOpt = await engine.addLocalSource(
            url: rootDir,
            displayName: "FilteredNAS",
            includedRelativePaths: ["Movies"],
            excludedRelativePaths: []
        )
        let added = try XCTUnwrap(addedOpt)
        XCTAssertEqual(engine.items.map(\.fileName), ["Dune.2021.2160p.mkv"])

        // Switch to root scan minus Private/Work, keeping Private/TravelVideos re-included
        await engine.updateSourceFolderFilters(
            id: added.id,
            includedRelativePaths: [".", "Private/TravelVideos"],
            excludedRelativePaths: ["Private", "Work"],
            rescan: false
        )
        await engine.rescanSource(id: added.id)
        XCTAssertEqual(Set(engine.items.map(\.fileName)), ["Dune.2021.2160p.mkv", "Trip2025.mkv"])

        // Updating filter immediately prunes excluded items without requiring a rescan
        await engine.updateSourceFolderFilters(
            id: added.id,
            includedRelativePaths: ["Movies"],
            excludedRelativePaths: [],
            rescan: false
        )
        XCTAssertEqual(engine.items.map(\.fileName), ["Dune.2021.2160p.mkv"])
        XCTAssertEqual(engine.sources.first?.itemCount, 1)
    }

    // MARK: - 6. NFS Parsing & Folder-First Movie/Series Separation Tests

    func testNFSInputAndShowmountParsing() {
        guard !isCIMockEnvironment else { return }

        let nfsURL = SilkSMBMountService.parseNetworkInput("nfs://192.168.100.234/mnt/hdd1t/media")
        XCTAssertEqual(nfsURL.shareProtocol, .nfs)
        XCTAssertEqual(nfsURL.host, "192.168.100.234")
        XCTAssertEqual(nfsURL.share, "/mnt/hdd1t/media")

        let showmountSample = """
        Exports list on 192.168.100.234:
        /mnt/hdd1t                          192.168.100.0/24
        /mnt/hdd2t                          Everyone
        """
        let exports = SilkSMBMountService.parseShowmountOutput(showmountSample)
        XCTAssertEqual(exports.map(\.name), ["/mnt/hdd1t", "/mnt/hdd2t"])
    }

    func testFolderFirstNamingForMoviesAndSeries() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("folder_first.sqlite")
        let rootDir = tempDir.appendingPathComponent("LANRoot", isDirectory: true)

        let singleMovieFolder = rootDir.appendingPathComponent("Inception (2010)", isDirectory: true)
        let collectionFolder = rootDir.appendingPathComponent("Movies", isDirectory: true)
        let seriesSeasonFolder = rootDir.appendingPathComponent("三体 (2023)/Season 01", isDirectory: true)

        for dir in [singleMovieFolder, collectionFolder, seriesSeasonFolder] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let singleMovieFile = singleMovieFolder.appendingPathComponent("bdr_remux_2160p_x265_dts.mkv")
        let multiMovieA = collectionFolder.appendingPathComponent("Dune.Part.Two.2024.2160p.WEB-DL.mkv")
        let multiMovieB = collectionFolder.appendingPathComponent("Oppenheimer.2023.1080p.x264.mkv")
        let ep1 = seriesSeasonFolder.appendingPathComponent("01.mkv")
        let ep2 = seriesSeasonFolder.appendingPathComponent("02.mkv")

        for f in [singleMovieFile, multiMovieA, multiMovieB, ep1, ep2] {
            try Data("video".utf8).write(to: f)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        let added = await engine.addLocalSource(url: rootDir, displayName: "LAN")
        XCTAssertNotNil(added)

        let singleMovie = try XCTUnwrap(engine.items.first(where: { $0.path == singleMovieFile.path }))
        XCTAssertEqual(singleMovie.kind, .movie)
        XCTAssertEqual(singleMovie.title, "Inception")

        let movieA = try XCTUnwrap(engine.items.first(where: { $0.path == multiMovieA.path }))
        XCTAssertEqual(movieA.kind, .movie)
        XCTAssertEqual(movieA.title, "Dune Part Two 2024")

        let movieB = try XCTUnwrap(engine.items.first(where: { $0.path == multiMovieB.path }))
        XCTAssertEqual(movieB.kind, .movie)
        XCTAssertEqual(movieB.title, "Oppenheimer 2023")

        let seriesEp1 = try XCTUnwrap(engine.items.first(where: { $0.path == ep1.path }))
        XCTAssertEqual(seriesEp1.kind, .seriesEpisode)
        XCTAssertEqual(seriesEp1.seriesName, "三体")
        XCTAssertEqual(seriesEp1.seasonNumber, 1)
        XCTAssertEqual(seriesEp1.episodeNumber, 1)

        let seriesEp2 = try XCTUnwrap(engine.items.first(where: { $0.path == ep2.path }))
        XCTAssertEqual(seriesEp2.kind, .seriesEpisode)
        XCTAssertEqual(seriesEp2.seriesName, "三体")
        XCTAssertEqual(seriesEp2.seasonNumber, 1)
        XCTAssertEqual(seriesEp2.episodeNumber, 2)
    }

    func testAdNoiseStrippingAndSeriesFolderMerge() async throws {
        guard !isCIMockEnvironment else { return }

        XCTAssertEqual(SilkLibraryTheme.allCases.map(\.displayName).count, 4)
        XCTAssertTrue(SilkLibraryTheme.allCases.contains(.shenghui))
        XCTAssertTrue(SilkLibraryTheme.allCases.contains(.iceBlue))
        XCTAssertTrue(SilkLibraryTheme.allCases.contains(.nuanbai))
        XCTAssertTrue(SilkLibraryTheme.allCases.contains(.qingci))

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("noise_merge.sqlite")
        let rootDir = tempDir.appendingPathComponent("MediaRoot", isDirectory: true)

        let wedAdFolder = rootDir.appendingPathComponent("【高清剧集网发布 www.TTHDTT.com】星期三 第二季 Wednesday S02 2022 NF DDP5 1 H 265-ColorTV", isDirectory: true)
        let wedCleanFolder = rootDir.appendingPathComponent("星期三 第二季", isDirectory: true)
        let moviesDir = rootDir.appendingPathComponent("电影", isDirectory: true)

        for dir in [wedAdFolder, wedCleanFolder, moviesDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let wedEp1 = wedAdFolder.appendingPathComponent("S02E05.【高清剧集网发布 www.TTHDTT.com】星期三 第二季 Wednesday S02 2022 NF DDP5 1 H 265-ColorTV.mkv")
        let wedEp2 = wedCleanFolder.appendingPathComponent("S02E01.mkv")
        let moviePromo = moviesDir.appendingPathComponent("wp.6v电影.地址发布页.www.6v123.net.收藏不迷路.4K.mkv")
        let movieHan = moviesDir.appendingPathComponent("哈尔滨.韩语中字.1080p.mp4")
        let movieTech = moviesDir.appendingPathComponent("zl2.iT.H.265.DDP5.1.WEB.mkv")

        for f in [wedEp1, wedEp2, moviePromo, movieHan, movieTech] {
            try Data("video".utf8).write(to: f)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: rootDir, displayName: "LAN")

        let ep1Item = try XCTUnwrap(engine.items.first(where: { $0.path == wedEp1.path }))
        let ep2Item = try XCTUnwrap(engine.items.first(where: { $0.path == wedEp2.path }))
        XCTAssertEqual(ep1Item.seriesName, "星期三")
        XCTAssertEqual(ep1Item.seriesName, ep2Item.seriesName)
        XCTAssertEqual(ep1Item.seasonNumber, 2)
        XCTAssertEqual(ep2Item.seasonNumber, 2)

        let promoItem = try XCTUnwrap(engine.items.first(where: { $0.path == moviePromo.path }))
        XCTAssertEqual(promoItem.title, "wp")

        let hanItem = try XCTUnwrap(engine.items.first(where: { $0.path == movieHan.path }))
        XCTAssertEqual(hanItem.title, "哈尔滨")

        let techItem = try XCTUnwrap(engine.items.first(where: { $0.path == movieTech.path }))
        XCTAssertEqual(techItem.title, "zl2")
    }

    func testNestedEpisodeFolderInFolderGrouping() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("nested_grouping.sqlite")
        let rootDir = tempDir.appendingPathComponent("MediaRoot", isDirectory: true)

        let seriesRoot = rootDir.appendingPathComponent("电视剧/嗜血法医：杀魔复生 第二季", isDirectory: true)
        let batchFolder1 = seriesRoot.appendingPathComponent("嗜血法医：杀魔复生.Dexter.Resurrection.S02E01-02.6v电影 地址发布页 www.6v123.net 收藏不迷路", isDirectory: true)
        let batchFolder2 = seriesRoot.appendingPathComponent("嗜血法医：杀魔复生.Dexter.Resurrection.S02E03.6v电影 地址发布页 www.6v123.net 收藏不迷路", isDirectory: true)

        for dir in [batchFolder1, batchFolder2] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let ep1 = batchFolder1.appendingPathComponent("嗜血法医：杀魔复生.Dexter.Resurrection.S02E01.Risky.Business.1080p.HD中英双字[最新电影www.dyg7.com].mp4")
        let ep2 = batchFolder1.appendingPathComponent("嗜血法医：杀魔复生.Dexter.Resurrection.S02E02.Fallen.1080p.HD中英双字[最新电影www.dyg7.com].mp4")
        let ep3 = batchFolder2.appendingPathComponent("嗜血法医：杀魔复生.Dexter.Resurrection.S02E03.Live.Free.and.Die.1080p.HD中英双字[最新电影www.dyg7.com].mp4")

        for f in [ep1, ep2, ep3] {
            try Data("video".utf8).write(to: f)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: rootDir, displayName: "LAN")

        XCTAssertEqual(engine.items.count, 3)

        let item1 = try XCTUnwrap(engine.items.first(where: { $0.path == ep1.path }))
        let item2 = try XCTUnwrap(engine.items.first(where: { $0.path == ep2.path }))
        let item3 = try XCTUnwrap(engine.items.first(where: { $0.path == ep3.path }))

        // All 3 episodes must share the exact same seriesName without any episode/batch or ad tokens!
        XCTAssertEqual(item1.seriesName, "嗜血法医：杀魔复生")
        XCTAssertEqual(item2.seriesName, "嗜血法医：杀魔复生")
        XCTAssertEqual(item3.seriesName, "嗜血法医：杀魔复生")
        XCTAssertFalse(item1.seriesName?.contains("S02E01") == true)
        XCTAssertFalse(item3.seriesName?.contains("S02E03") == true)
        XCTAssertFalse(item1.seriesName?.contains("第二季") == true)

        XCTAssertEqual(item1.seasonNumber, 2)
        XCTAssertEqual(item1.episodeNumber, 1)
        XCTAssertEqual(item2.seasonNumber, 2)
        XCTAssertEqual(item2.episodeNumber, 2)
        XCTAssertEqual(item3.seasonNumber, 2)
        XCTAssertEqual(item3.episodeNumber, 3)
    }

    func testMultiSeasonAggregationAndSeasonPillsGrouping() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("multi_season.sqlite")
        let rootDir = tempDir.appendingPathComponent("MediaRoot", isDirectory: true)

        let season1 = rootDir.appendingPathComponent("电视剧/怪奇物语 第一季", isDirectory: true)
        let season2 = rootDir.appendingPathComponent("电视剧/怪奇物语 第二季", isDirectory: true)
        let season3 = rootDir.appendingPathComponent("电视剧/怪奇物语 第三季", isDirectory: true)
        let season4 = rootDir.appendingPathComponent("电视剧/怪奇物语 第四季", isDirectory: true)
        let season5 = rootDir.appendingPathComponent("电视剧/怪奇物语 第五季", isDirectory: true)

        for d in [season1, season2, season3, season4, season5] {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }

        // Write sample episodes across all 5 seasons
        let s1e1 = season1.appendingPathComponent("Stranger.Things.S01E01.mkv")
        let s1e8 = season1.appendingPathComponent("Stranger.Things.S01E08.mkv")
        let s2e1 = season2.appendingPathComponent("怪奇物语.S02E01.mkv")
        let s2e9 = season2.appendingPathComponent("怪奇物语.S02E09.mkv")
        let s3e1 = season3.appendingPathComponent("怪奇物语.S03E01.mkv")
        let s4e1 = season4.appendingPathComponent("怪奇物语.S04E01.mkv")
        let s5e8 = season5.appendingPathComponent("怪奇物语.S05E08.mkv")

        for f in [s1e1, s1e8, s2e1, s2e9, s3e1, s4e1, s5e8] {
            try Data("mock video content".utf8).write(to: f)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: rootDir, displayName: "LAN")

        XCTAssertEqual(engine.items.count, 7)

        // All 7 episodes across all 5 seasons MUST collapse under one pure seriesName
        for item in engine.items {
            XCTAssertEqual(item.seriesName, "怪奇物语")
        }

        let seasons = Set(engine.items.compactMap(\.seasonNumber))
        XCTAssertEqual(seasons, [1, 2, 3, 4, 5])
    }

    func testNestedSeasonSubfoldersAndTMDBSeriesGrouping() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("nested_series.sqlite")
        let rootDir = tempDir.appendingPathComponent("MediaRoot", isDirectory: true)

        // 1) Show root -> Season folder -> nested release/ad subfolders (no episode marker in subfolder name)
        let hpSeason1 = rootDir.appendingPathComponent("电视剧/潜能探案组/第一季", isDirectory: true)
        let hpSeason2Nested = rootDir.appendingPathComponent("电视剧/潜能探案组/第二季/High Potential 1080p 6v电影", isDirectory: true)
        let hpSeason2EpDir = rootDir.appendingPathComponent("电视剧/潜能探案组/第二季/潜能探案组.S02E03-04.6v电影", isDirectory: true)
        // 2) Season folder directly under generic root -> distinct series subfolders must NOT collapse together
        let distinctShowA = rootDir.appendingPathComponent("电视剧/第一季/流人", isDirectory: true)
        let distinctShowB = rootDir.appendingPathComponent("电视剧/第一季/人生切割术", isDirectory: true)

        for d in [hpSeason1, hpSeason2Nested, hpSeason2EpDir, distinctShowA, distinctShowB] {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }

        let files = [
            hpSeason1.appendingPathComponent("High.Potential.S01E01.mkv"),
            hpSeason2Nested.appendingPathComponent("01.mkv"),
            hpSeason2EpDir.appendingPathComponent("潜能探案组.S02E03.mkv"),
            distinctShowA.appendingPathComponent("Slow.Horses.S01E01.mkv"),
            distinctShowB.appendingPathComponent("Severance.S01E01.mkv")
        ]
        for f in files {
            try Data("mock video".utf8).write(to: f)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: rootDir, displayName: "LAN")
        XCTAssertEqual(engine.items.count, 5)

        let hpItems = engine.items.filter { $0.seriesName == "潜能探案组" }
        XCTAssertEqual(hpItems.count, 3)
        XCTAssertEqual(Set(hpItems.compactMap(\.seasonNumber)), [1, 2])
        XCTAssertEqual(Set(hpItems.compactMap(\.episodeNumber)), [1, 3])

        XCTAssertEqual(engine.items.filter { $0.seriesName == "流人" }.count, 1)
        XCTAssertEqual(engine.items.filter { $0.seriesName == "人生切割术" }.count, 1)

        // 3) Verify TMDB ID unification merges bilingual/variant seriesName cards & two-pass unscraped siblings
        let variantA = SilkMediaLibraryRecord(
            sourceId: "src1",
            path: "/tmp/hp_s1e1.mkv",
            fileName: "S01E01.mkv",
            title: "S01E01 · 潜能探案组",
            kind: .seriesEpisode,
            seriesName: "潜能探案组",
            seasonNumber: 1,
            episodeNumber: 1,
            tmdbId: 237480
        )
        let variantAUnscraped = SilkMediaLibraryRecord(
            sourceId: "src1",
            path: "/tmp/hp_s1e2.mkv",
            fileName: "S01E02.mkv",
            title: "S01E02 · 潜能探案组",
            kind: .seriesEpisode,
            seriesName: "潜能探案组",
            seasonNumber: 1,
            episodeNumber: 2,
            tmdbId: nil
        )
        let variantB = SilkMediaLibraryRecord(
            sourceId: "src1",
            path: "/tmp/hp_s2e1.mkv",
            fileName: "S02E01.mkv",
            title: "S02E01 · 潜能探案组 High Potential",
            kind: .seriesEpisode,
            seriesName: "潜能探案组 High Potential",
            seasonNumber: 2,
            episodeNumber: 1,
            tmdbId: 237480
        )
        let buckets = SilkSeriesGroupingHelper.groupEpisodes([variantA, variantAUnscraped, variantB])
        XCTAssertEqual(buckets.count, 1)
        XCTAssertEqual(buckets[0].tmdbId, 237480)
        XCTAssertEqual(buckets[0].displayName, "潜能探案组")
        XCTAssertEqual(buckets[0].episodes.count, 3)
    }

    // MARK: - 6. Mount-Index-Playback Stability Tests

    func testLargeScale4000FileIndexingAndImmediateResolve() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("scale4k.sqlite")
        let rootDir = tempDir.appendingPathComponent("ScaleRoot", isDirectory: true)
        try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)

        let totalFiles = 4050
        let batchFolders = 20
        for b in 0..<batchFolders {
            let sub = rootDir.appendingPathComponent(String(format: "ClipFolder_%02d", b), isDirectory: true)
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        }
        let emptyData = Data()
        for idx in 0..<totalFiles {
            let folderIdx = idx % batchFolders
            let fileURL = rootDir
                .appendingPathComponent(String(format: "ClipFolder_%02d", folderIdx), isDirectory: true)
                .appendingPathComponent(String(format: "SampleClip_%04d.mp4", idx))
            _ = FileManager.default.createFile(atPath: fileURL.path, contents: emptyData)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        let added = await engine.addLocalSource(url: rootDir, displayName: "Scale4K")
        XCTAssertNotNil(added)
        XCTAssertEqual(engine.items.count, totalFiles)

        // Immediately resolve first, middle, and last items cleanly without stalling
        for checkIdx in [0, totalFiles / 2, totalFiles - 1] {
            let target = engine.items[checkIdx]
            let resolved = await engine.resolvePlayableURL(for: target.path)
            XCTAssertNotNil(resolved)
            XCTAssertEqual(resolved?.standardizedFileURL.path, URL(fileURLWithPath: target.path).standardizedFileURL.path)
        }
    }

    func testRemoveSourceMidScanDoesNotResurrectRecords() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("remove_race.sqlite")
        let rootDir = tempDir.appendingPathComponent("RaceRoot", isDirectory: true)
        try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)

        for idx in 0..<400 {
            let f = rootDir.appendingPathComponent("Clip_\(idx).mp4")
            _ = FileManager.default.createFile(atPath: f.path, contents: Data())
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        let addedSource = await engine.addLocalSource(url: rootDir, displayName: "RaceSource")
        let source = try XCTUnwrap(addedSource)
        XCTAssertEqual(engine.items.count, 400)

        engine.enqueueBackgroundRescan(sourceIds: [source.id])
        await engine.removeSource(id: source.id)
        await engine.rescanAll()

        XCTAssertTrue(engine.sources.isEmpty)
        XCTAssertTrue(engine.items.isEmpty)

        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()
        XCTAssertTrue(reloaded.sources.isEmpty)
        XCTAssertTrue(reloaded.items.isEmpty)
    }

    func testResolvePlayableURLReturnsNilForMissingFile() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("missing_file.sqlite")
        let rootDir = tempDir.appendingPathComponent("MissingRoot", isDirectory: true)
        try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)

        let mediaFile = rootDir.appendingPathComponent("TemporaryClip.mkv")
        try Data("video".utf8).write(to: mediaFile)

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: rootDir, displayName: "MissingRoot")
        XCTAssertEqual(engine.items.count, 1)

        try FileManager.default.removeItem(at: mediaFile)
        let resolved = await engine.resolvePlayableURL(for: mediaFile.path)
        XCTAssertNil(resolved)
    }

    func testPlaylistManager4000ItemSetPlaylistThroughput() {
        let items = (0..<4050).map { idx in
            PlaylistItem(
                path: String(format: "/tmp/silk_scale/Clip_%04d.mp4", idx),
                title: "Clip \(idx)",
                duration: 120.0
            )
        }
        let manager = PlaylistManager(isPersistenceEnabled: false, autoRestore: false)
        let start = CFAbsoluteTimeGetCurrent()
        manager.setPlaylist(playlistItems: items, startingIndex: 2025)
        let elapsed = CFAbsoluteTimeGetCurrent() - start

        XCTAssertEqual(manager.count, 4050)
        XCTAssertEqual(manager.currentIndex, 2025)
        XCTAssertLessThan(elapsed, 0.5)
    }

    func testCardOnlyRenameAndLibraryRemovalPersistAcrossRescans() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("rename_remove.sqlite")
        let rootDir = tempDir.appendingPathComponent("MediaRoot", isDirectory: true)
        try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)

        let movieA = rootDir.appendingPathComponent("Movie.Alpha.2024.1080p.mkv")
        let movieB = rootDir.appendingPathComponent("Movie.Beta.2024.1080p.mkv")
        try Data("alpha".utf8).write(to: movieA)
        try Data("beta".utf8).write(to: movieB)

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: rootDir, displayName: "MediaRoot")
        XCTAssertEqual(engine.items.count, 2)
        XCTAssertTrue(engine.items.allSatisfy { $0.createdTimestamp > 0 })

        await engine.renameMediaItem(path: movieA.path, newTitle: "Custom Alpha Display")
        XCTAssertEqual(engine.items.first(where: { $0.path == movieA.path })?.title, "Custom Alpha Display")

        await engine.removeMediaItemFromLibrary(path: movieB.path)
        XCTAssertEqual(engine.items.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: movieB.path))

        // Rescan & reload must preserve custom card title and keep removed-from-library item hidden
        await engine.rescanAll()
        XCTAssertEqual(engine.items.count, 1)
        XCTAssertEqual(engine.items.first?.title, "Custom Alpha Display")

        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.loadFromDatabase()
        XCTAssertEqual(reloaded.items.count, 1)
        XCTAssertEqual(reloaded.items.first?.title, "Custom Alpha Display")
        XCTAssertTrue(reloaded.items.first?.createdTimestamp ?? 0 > 0)
    }

    func testSilkCloudSyncRecordSerializationAndKeyGeneration() {
        let key = SilkCloudSyncService.makeSyncKey(fileName: "Inception.2010.2160p.mkv", durationSeconds: 8880.4)
        XCTAssertEqual(key, "inception.2010.2160p.mkv::8880")

        let record = SilkCloudSyncRecord(
            key: key,
            fileName: "Inception.2010.2160p.mkv",
            positionSeconds: 4200.5,
            durationSeconds: 8880.4,
            watchState: "inProgress",
            lastPlayedAt: 1731500000.0
        )
        let data = try? JSONEncoder().encode(record)
        XCTAssertNotNil(data)
        if let data {
            let decoded = try? JSONDecoder().decode(SilkCloudSyncRecord.self, from: data)
            XCTAssertEqual(decoded, record)
        }
    }

    func testMultiChannelAudioOutputChannelsPreference() {
        let engine = SilkPlayerEngine()
        XCTAssertEqual(engine.preferredAudioOutputChannels, 0)
        engine.preferredAudioOutputChannels = 8
        XCTAssertEqual(engine.preferredAudioOutputChannels, 8)
        engine.preferredAudioOutputChannels = 6
        XCTAssertEqual(engine.preferredAudioOutputChannels, 6)
    }

    func testNFOParserModernKodiTMMNestedRatingsAndCDATA() throws {
        try XCTSkipIf(isCIMockEnvironment, "Real SilkNFOParser requires SilkCoreKit binary framework.")
        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <movie>
            <title><![CDATA[星际穿越 & 探索]]></title>
            <originaltitle>Interstellar &amp; Beyond</originaltitle>
            <plot />
            <plot lang="zh-CN"><![CDATA[地球农作物枯萎，宇航员穿越虫洞寻找"新家园"。]]></plot>
            <premiered>2014-11-07</premiered>
            <ratings>
                <rating name="metacritic" max="100">
                    <value>74</value>
                </rating>
                <rating name="themoviedb" max="10" default="true">
                    <value>8.64</value>
                    <votes>35210</votes>
                </rating>
            </ratings>
            <genre>科幻 / 冒险</genre>
            <genre>剧情、科幻</genre>
            <uniqueid type="imdb">tt0816692</uniqueid>
            <uniqueid type="tmdb" default="true">157336</uniqueid>
            <thumb aspect="poster">https://image.tmdb.org/t/p/original/interstellar.jpg</thumb>
        </movie>
        """
        let meta = SilkNFOParser.parse(content: xml)
        XCTAssertEqual(meta.title, "星际穿越 & 探索")
        XCTAssertEqual(meta.originalTitle, "Interstellar & Beyond")
        XCTAssertEqual(meta.overview, "地球农作物枯萎，宇航员穿越虫洞寻找\"新家园\"。")
        XCTAssertEqual(meta.releaseYear, 2014)
        XCTAssertEqual(meta.rating, 8.6)
        XCTAssertEqual(meta.genres, ["科幻", "冒险", "剧情"])
        XCTAssertEqual(meta.tmdbId, 157336)
        XCTAssertEqual(meta.posterUrl, "https://image.tmdb.org/t/p/original/interstellar.jpg")
    }

    func testNFOParserTVEpisodeUTF16AndHundredScaleRating() throws {
        try XCTSkipIf(isCIMockEnvironment, "Real SilkNFOParser requires SilkCoreKit binary framework.")
        let dir = try makeTempDir()
        let nfoURL = dir.appendingPathComponent("S01E03.nfo")
        let xml = """
        <episodedetails>
            <title>The Long Night</title>
            <showtitle>Sample Chronicles</showtitle>
            <season>1</season>
            <episode>3</episode>
            <aired>2023-05-19</aired>
            <outline>Episode summary via outline fallback.</outline>
            <ratings>
                <rating name="rotten" max="100"><value>88</value></rating>
            </ratings>
        </episodedetails>
        """
        guard let utf16Data = xml.data(using: .utf16) else {
            XCTFail("Failed to encode UTF-16 test fixture")
            return
        }
        try utf16Data.write(to: nfoURL)

        let parsed = SilkNFOParser.parse(fileURL: nfoURL)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.title, "The Long Night")
        XCTAssertEqual(parsed?.seriesName, "Sample Chronicles")
        XCTAssertEqual(parsed?.seasonNumber, 1)
        XCTAssertEqual(parsed?.episodeNumber, 3)
        XCTAssertEqual(parsed?.releaseYear, 2023)
        XCTAssertEqual(parsed?.overview, "Episode summary via outline fallback.")
        XCTAssertEqual(parsed?.rating, 8.8)
    }

    func testNFOParserMalformedInputAndMissingFileResilience() throws {
        let dir = try makeTempDir()
        let missing = dir.appendingPathComponent("nonexistent.nfo")
        XCTAssertNil(SilkNFOParser.parse(fileURL: missing))

        try XCTSkipIf(isCIMockEnvironment, "Real SilkNFOParser requires SilkCoreKit binary framework.")
        let broken = "<movie><year>1820</year><rating>-5.0</rating><title>Unclosed"
        let meta = SilkNFOParser.parse(content: broken)
        XCTAssertNil(meta.releaseYear)
        XCTAssertNil(meta.rating)
        XCTAssertNil(meta.title)
    }

    // MARK: - 9. External File Routing: Idle Primary Reuse, Dual-Window Cap & Detail Close Hierarchy

    func testDualWindowRoutingAndIdleLibraryReuse() {
        let winMgr = PlayerWindowManager.shared
        let settings = AppSettings.shared
        let library = SilkMediaLibraryEngine.shared
        let originalSingleWindow = settings.singleWindowMode
        defer {
            settings.singleWindowMode = originalSingleWindow
            library.activeDetailPath = nil
            winMgr.resetForTesting()
        }

        winMgr.resetForTesting()

        @MainActor final class BoolBox { var value = false }
        let primaryLoaded = BoolBox()
        var primaryOpenedPath: String?
        var primaryClosePlaybackCount = 0
        let primarySession = PlayerWindowSession(id: UUID(), isLoadedProvider: { primaryLoaded.value })
        primarySession.openPathHandler = { path in primaryOpenedPath = path }
        primarySession.closePlaybackHandler = { primaryClosePlaybackCount += 1 }
        winMgr.registerSession(primarySession)

        var spawnedWindowCount = 0
        winMgr.openWindowAction = { spawnedWindowCount += 1 }

        // 1. Even with Dual-Window mode enabled, when primary (e.g. Media Library) is idle (!isLoaded),
        // external file reuses primary window directly without spawning a second window.
        settings.dualWindowPlaybackEnabled = true
        XCTAssertFalse(settings.singleWindowMode)
        winMgr.openExternalFiles(["/tmp/external_idle.mp4"])
        XCTAssertEqual(primaryOpenedPath, "/tmp/external_idle.mp4")
        XCTAssertEqual(spawnedWindowCount, 0)

        // 2. When primary IS playing and Dual-Window mode is enabled, opening an external file spawns 2nd window.
        primaryLoaded.value = true
        primaryOpenedPath = nil
        winMgr.openExternalFiles(["/tmp/external_second.mp4"])
        XCTAssertNil(primaryOpenedPath)
        XCTAssertEqual(spawnedWindowCount, 1)
        XCTAssertEqual(winMgr.dequeuePendingFiles(), ["/tmp/external_second.mp4"])

        // 3. Once 2nd window exists (maxConcurrentWindows = 2), 3rd external file reuses 2nd window without spawning 3rd.
        var secondaryOpenedPath: String?
        let secondarySession = PlayerWindowSession(id: UUID(), isLoadedProvider: { true })
        secondarySession.isSecondaryWindow = true
        secondarySession.openPathHandler = { path in secondaryOpenedPath = path }
        winMgr.registerSession(secondarySession)

        winMgr.openExternalFiles(["/tmp/external_third.mp4"])
        XCTAssertEqual(secondaryOpenedPath, "/tmp/external_third.mp4")
        XCTAssertEqual(spawnedWindowCount, 1)

        // 4. Close hierarchy: while playing (isLoaded == true), closePlaybackOrReturnToEmpty stops playback FIRST
        // even if activeDetailPath is populated; once idle, it clears activeDetailPath back to poster wall.
        winMgr.unregisterSession(id: secondarySession.id)
        library.activeDetailPath = "/nas/movies/Inception.mkv"
        primaryLoaded.value = true
        winMgr.closePlaybackOrReturnToEmpty()
        XCTAssertEqual(primaryClosePlaybackCount, 1)
        XCTAssertEqual(library.activeDetailPath, "/nas/movies/Inception.mkv")

        primaryLoaded.value = false
        winMgr.closePlaybackOrReturnToEmpty()
        XCTAssertNil(library.activeDetailPath)
    }

    func testSessionDrivenWindowSpawningAndPureRootViewInit() {
        let winMgr = PlayerWindowManager.shared
        let settings = AppSettings.shared
        let originalSingleWindow = settings.singleWindowMode
        defer {
            settings.singleWindowMode = originalSingleWindow
            winMgr.resetForTesting()
        }

        winMgr.resetForTesting()

        // 1. Pure PlayerWindowRootView.init() must NOT mutate pendingQueue or prepared launches.
        winMgr.enqueuePendingFiles(["/tmp/pure_init_guard.mp4"])
        let probeId = UUID()
        _ = PlayerWindowRootView(requestedSessionId: probeId)
        XCTAssertTrue(winMgr.hasPendingFiles, "PlayerWindowRootView.init() must not consume pending files during layout/init.")
        _ = winMgr.dequeuePendingFiles()

        // 2. Dual-window mode: primary idle window still allows user-initiated openNewWindow() to spawn secondary session.
        settings.dualWindowPlaybackEnabled = true
        let primarySession = PlayerWindowSession(id: UUID(), isLoadedProvider: { false })
        winMgr.registerSession(primarySession)

        var openedSessionIds: [UUID] = []
        winMgr.openSessionWindowAction = { id in openedSessionIds.append(id) }

        winMgr.openNewWindow()
        XCTAssertEqual(openedSessionIds.count, 1)
        let secondId = openedSessionIds[0]
        let preparedSecond = winMgr.peekPreparedWindowLaunch(for: secondId)
        XCTAssertNotNil(preparedSecond)
        XCTAssertEqual(preparedSecond?.isSecondaryWindow, true)
        XCTAssertEqual(preparedSecond?.initialFiles, [])

        // 3. Pre-gate cap at maxConcurrentWindows = 2 prevents spawning a 3rd window before or after session registration.
        winMgr.openNewWindow()
        XCTAssertEqual(openedSessionIds.count, 1, "Pending prepared launch + primary session already hit cap of 2.")

        _ = winMgr.consumePreparedWindowLaunch(for: secondId)
        let secondarySession = PlayerWindowSession(id: secondId, isLoadedProvider: { false })
        secondarySession.isSecondaryWindow = true
        winMgr.registerSession(secondarySession)

        winMgr.openNewWindow()
        XCTAssertEqual(openedSessionIds.count, 1, "Active 2 sessions must block 3rd window upfront.")

        // 4. Single-window mode blocks openNewWindow() upfront when a session already exists.
        winMgr.unregisterSession(id: secondarySession.id)
        settings.dualWindowPlaybackEnabled = false
        XCTAssertTrue(settings.singleWindowMode)
        winMgr.openNewWindow()
        XCTAssertEqual(openedSessionIds.count, 1)

        // 5. Closing the primary window (e.g. keepInDockOnClose) must unregister session via windowWillClose
        // and reopen as a primary window (isSecondaryWindow == false), not a secondary blank window.
        settings.dualWindowPlaybackEnabled = true
        winMgr.unregisterSession(id: primarySession.id)
        let closingWindow = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 960, height: 540),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        let closingSession = PlayerWindowSession(id: UUID(), window: closingWindow, isLoadedProvider: { false })
        let closingDelegate = PlayerWindowDelegate(session: closingSession, player: nil)
        closingSession.windowDelegate = closingDelegate
        closingWindow.delegate = closingDelegate
        winMgr.registerSession(closingSession)
        closingDelegate.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: closingWindow))
        XCTAssertTrue(winMgr.sessions.isEmpty)

        winMgr.openNewWindow()
        XCTAssertEqual(openedSessionIds.count, 2)
        let reopenedLaunch = winMgr.peekPreparedWindowLaunch(for: openedSessionIds[1])
        XCTAssertEqual(reopenedLaunch?.isSecondaryWindow, false)
    }

    func testSubtitleParserMultiFormatEncodingsAndTopPositioning() throws {
        try XCTSkipIf(isCIMockEnvironment, "Real SilkSubtitleParser requires SilkCoreKit binary framework.")

        // 1. SRT {\an8} top positioning + stripped tag
        let srt = """
        1
        00:00:01,000 --> 00:00:04,000
        {\\an8}Top Title Note

        2
        00:00:02,000 --> 00:00:05,000
        Bottom Dialogue
        """
        let srtCues = SilkSubtitleParser.parseSRT(srt)
        XCTAssertEqual(srtCues.count, 2)
        XCTAssertEqual(srtCues[0].position?.verticalAlign, .top)
        XCTAssertEqual(srtCues[0].text, "Top Title Note")
        XCTAssertNil(srtCues[1].position)

        // 2. VTT line:0 top positioning
        let vtt = """
        WEBVTT

        00:00:01.000 --> 00:00:03.000 line:0
        Top VTT Cue
        """
        let vttCues = SilkSubtitleParser.parseVTT(vtt)
        XCTAssertEqual(vttCues.count, 1)
        XCTAssertEqual(vttCues[0].position?.verticalAlign, .top)

        // 3. \pos(x,y) heuristic
        XCTAssertEqual(SilkSubtitleParser.parseASSPosition(from: "{\\pos(640,90)}Top Sign")?.verticalAlign, .top)

        // 4. Language suffixes with modifiers and bilingual tags
        let zhForced = SilkSubtitleModel.parseLanguageAndName(from: "Inception.2010.zh-cn.forced")
        XCTAssertEqual(zhForced.languageCode, "zh-Hans")
        XCTAssertTrue(zhForced.displayName.contains("简体中文"))
        XCTAssertTrue(zhForced.displayName.contains("Forced"))

        let bilingual = SilkSubtitleModel.parseLanguageAndName(from: "Dune.chs&eng")
        XCTAssertEqual(bilingual.languageCode, "zh-Hans")
        XCTAssertTrue(bilingual.displayName.contains("简英双语"))

        // 5. Shift-JIS & EUC-KR decoding
        let jpString = "こんにちは字幕テスト"
        if let sjisData = jpString.data(using: .shiftJIS) {
            XCTAssertEqual(SilkSubtitleParser.decodeString(from: sjisData), jpString)
        }
        let eucKREnc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.EUC_KR.rawValue)))
        let krString = "안녕하세요 자막 테스트"
        if let krData = krString.data(using: eucKREnc) {
            XCTAssertEqual(SilkSubtitleParser.decodeString(from: krData), krString)
        }

        // 6. Subs/<MovieName>/2_English.srt nested directory matching
        let tempDir = try makeTempDir()
        let movieURL = tempDir.appendingPathComponent("Arrival.2016.2160p.mkv")
        FileManager.default.createFile(atPath: movieURL.path, contents: Data())
        let nestedSubsDir = tempDir.appendingPathComponent("Subs/Arrival.2016.2160p", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedSubsDir, withIntermediateDirectories: true)
        let engSub = nestedSubsDir.appendingPathComponent("2_English.srt")
        FileManager.default.createFile(atPath: engSub.path, contents: Data("1\n00:00:01,000 --> 00:00:02,000\nHi\n".utf8))
        let found = SilkSubtitleModel.findCompanionSubtitles(for: movieURL)
        XCTAssertTrue(found.contains(where: { $0.lastPathComponent == "2_English.srt" }))
    }

    func testPlaylistProgressAndMusicModeSnapshotPersistence() {
        let settings = AppSettings.shared
        let testMovie = "/tmp/silk_progress_test_movie.mkv"
        let originalSnapshot = settings.loadMusicModeSnapshot()
        defer {
            settings.clearAllHistory()
            if let orig = originalSnapshot {
                settings.saveMusicModeSnapshot(orig)
            } else {
                settings.clearMusicModeSnapshot()
            }
        }

        // 1. Mid-playback progress fraction & completion state
        settings.savePosition(for: testMovie, position: 120.0, duration: 480.0)
        XCTAssertEqual(settings.getSavedProgressFraction(for: testMovie, duration: 480.0), 0.25, accuracy: 0.001)
        XCTAssertFalse(settings.isPlaybackCompleted(for: testMovie))

        settings.savePosition(for: testMovie, position: 478.0, duration: 480.0)
        XCTAssertTrue(settings.isPlaybackCompleted(for: testMovie))
        XCTAssertEqual(settings.getSavedProgressFraction(for: testMovie, duration: 480.0), 1.0, accuracy: 0.001)

        // 2. MusicModeSessionSnapshot round-trip
        let snap = MusicModeSessionSnapshot(
            queuePaths: ["/tmp/track1.flac", "/tmp/track2.flac"],
            activeTrackPath: "/tmp/track2.flac",
            positionSeconds: 83.5,
            playbackModeRaw: PlaybackMode.shuffle.rawValue,
            isQueueCollapsed: true
        )
        settings.saveMusicModeSnapshot(snap)
        XCTAssertEqual(settings.loadMusicModeSnapshot(), snap)
    }

    func testMinimumVideoFileSizeFilterSkipsSmallVideoSamplesButKeepsAudio() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("min_size.sqlite")
        let rootDir = tempDir.appendingPathComponent("FilterRoot", isDirectory: true)
        try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)

        let smallSample = rootDir.appendingPathComponent("Trailer.Sample.mkv")
        let fullFeature = rootDir.appendingPathComponent("Feature.Film.2025.mkv")
        let losslessAudio = rootDir.appendingPathComponent("Soundtrack.flac")

        try Data("small sample".utf8).write(to: smallSample)
        try Data("audio track".utf8).write(to: losslessAudio)

        FileManager.default.createFile(atPath: fullFeature.path, contents: nil)
        let fh = try FileHandle(forWritingTo: fullFeature)
        try fh.truncate(atOffset: 60 * 1024 * 1024)
        try fh.close()

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)

        // Default (0 MB): indexes all 3 files
        _ = await engine.addLocalSource(url: rootDir, displayName: "FilterRoot")
        XCTAssertEqual(engine.items.count, 3)

        // Threshold 50 MB: skips small video sample, keeps 60 MB feature video AND small FLAC audio
        engine.minimumVideoFileSizeMBOverride = 50
        await engine.rescanAll()
        XCTAssertEqual(engine.items.count, 2)
        let indexedNames = Set(engine.items.map(\.fileName))
        XCTAssertEqual(indexedNames, ["Feature.Film.2025.mkv", "Soundtrack.flac"])
    }

    func testStalePosterCacheSelfHealingOnLaunchAndSeriesMetadataPropagation() async throws {
        guard !isCIMockEnvironment else { return }

        let tempDir = try makeTempDir()
        let dbURL = tempDir.appendingPathComponent("poster_heal.sqlite")
        let rootDir = tempDir.appendingPathComponent("MediaRoot", isDirectory: true)
        let movieDir = rootDir.appendingPathComponent("Movies", isDirectory: true)
        let sidecarDir = rootDir.appendingPathComponent("SidecarMovie", isDirectory: true)
        let seriesDir = rootDir.appendingPathComponent("电视剧/三体 第一季", isDirectory: true)
        for d in [movieDir, sidecarDir, seriesDir] {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }

        let movieFile = movieDir.appendingPathComponent("Inception.2010.mkv")
        let sidecarMovie = sidecarDir.appendingPathComponent("Dune.2021.mkv")
        let sidecarPoster = sidecarDir.appendingPathComponent("poster.jpg")
        let ep1 = seriesDir.appendingPathComponent("ThreeBody.S01E01.mkv")
        let ep2 = seriesDir.appendingPathComponent("ThreeBody.S01E02.mkv")
        for f in [movieFile, sidecarMovie, sidecarPoster, ep1, ep2] {
            try Data("fixture".utf8).write(to: f)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: rootDir, displayName: "HealRoot")
        XCTAssertEqual(engine.items.count, 4)

        // Simulate a cached poster inside .../Caches/SilkPlayer/Posters/ that later gets wiped
        let fakeCacheDir = tempDir.appendingPathComponent("Caches/SilkPlayer/Posters", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeCacheDir, withIntermediateDirectories: true)
        let cachedMovieWebp = fakeCacheDir.appendingPathComponent("27205.webp")
        let cachedSeriesWebp = fakeCacheDir.appendingPathComponent("135934.webp")
        try Data("webpdata".utf8).write(to: cachedMovieWebp)
        try Data("webpseries".utf8).write(to: cachedSeriesWebp)

        let remoteMovieURL = "https://silkplayer.1999909.xyz/api/poster?path=/inception.jpg&size=w500"
        let remoteSeriesURL = "https://silkplayer.1999909.xyz/api/poster?path=/threebody.jpg&size=w500"

        await engine.updateRecordMetadata(
            path: movieFile.path,
            genres: ["科幻"],
            overview: "Dream heist",
            releaseYear: 2010,
            rating: 8.4,
            tmdbId: 27205,
            posterUrl: remoteMovieURL,
            localPosterPath: cachedMovieWebp.path
        )

        // Scraping Episode 1 must propagate series metadata & poster to Episode 2 automatically
        await engine.updateRecordMetadata(
            path: ep1.path,
            genres: ["科幻", "悬疑"],
            overview: "Three-Body Problem",
            releaseYear: 2023,
            rating: 8.7,
            tmdbId: 135934,
            posterUrl: remoteSeriesURL,
            localPosterPath: cachedSeriesWebp.path
        )

        let ep2Record = try XCTUnwrap(engine.items.first(where: { $0.path == ep2.path }))
        XCTAssertEqual(ep2Record.tmdbId, 135934)
        XCTAssertEqual(ep2Record.posterUrl, remoteSeriesURL)
        XCTAssertEqual(ep2Record.posterPath, cachedSeriesWebp.path)
        XCTAssertTrue(ep2Record.hasValidLocalPoster)

        // Simulate external cache wipe or version reinstall removing Caches/SilkPlayer/Posters/*
        try FileManager.default.removeItem(at: cachedMovieWebp)
        try FileManager.default.removeItem(at: cachedSeriesWebp)

        let movieBeforeReload = try XCTUnwrap(engine.items.first(where: { $0.path == movieFile.path }))
        XCTAssertFalse(movieBeforeReload.hasValidLocalPoster)
        // Must immediately fall back to remote posterUrl instead of returning deleted local path
        XCTAssertEqual(movieBeforeReload.effectivePosterSource, remoteMovieURL)

        // Startup self-healing on new engine launch must null stale cache posterPath in SQLite while keeping NAS sidecar poster intact
        let upgradedEngine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await upgradedEngine.loadFromDatabase()

        let healedMovie = try XCTUnwrap(upgradedEngine.items.first(where: { $0.path == movieFile.path }))
        XCTAssertNil(healedMovie.posterPath)
        XCTAssertEqual(healedMovie.posterUrl, remoteMovieURL)
        XCTAssertEqual(healedMovie.effectivePosterSource, remoteMovieURL)

        let healedSidecar = try XCTUnwrap(upgradedEngine.items.first(where: { $0.path == sidecarMovie.path }))
        XCTAssertEqual(healedSidecar.posterPath, sidecarPoster.path)
        XCTAssertTrue(healedSidecar.hasValidLocalPoster)
    }

    func testProposal044LiquidGlassIconSystemSymbolMapping() {
        XCTAssertEqual(SilkGlassSymbol.fromSystemSymbol("play.fill"), .play)
        XCTAssertEqual(SilkGlassSymbol.fromSystemSymbol("pause.fill"), .pause)
        XCTAssertEqual(SilkGlassSymbol.fromSystemSymbol("goforward.10"), .seekForward10)
        XCTAssertEqual(SilkGlassSymbol.fromSystemSymbol("gobackward.10"), .seekBackward10)
        XCTAssertEqual(SilkGlassSymbol.fromSystemSymbol("speaker.slash.fill"), .volumeMuted)
        XCTAssertEqual(SilkGlassSymbol.fromSystemSymbol("speaker.wave.3.fill"), .volumeHigh)
        XCTAssertEqual(SilkGlassSymbol.fromSystemSymbol("captions.bubble"), .subtitlesAndSync)
        XCTAssertEqual(SilkGlassSymbol.fromSystemSymbol("film.stack"), .cinema)
        XCTAssertEqual(SilkGlassSymbol.fromSystemSymbol("music.note"), .vinylAudio)
        XCTAssertEqual(SilkGlassSymbol.fromSystemSymbol("sparkles"), .smartScrape)
        XCTAssertEqual(SilkGlassSymbol.fromSystemSymbol("externaldrive.connected.to.line.below"), .nasSmb)
        XCTAssertNil(SilkGlassSymbol.fromSystemSymbol("nonexistent.symbol.key"))
    }

    func testProposal040TelemetryWhitelistSanitizationAndUpdaterURL() throws {
        // 1. Updater download endpoint marks source=updater without duplicating parameters
        let updaterURL = UpdateService.updaterDownloadURLString()
        XCTAssertTrue(updaterURL.contains("arch=universal"))
        XCTAssertTrue(updaterURL.contains("source=updater"))
        let deduplicated = UpdateService.updaterDownloadURLString(base: "https://silkplayer.com/api/download?arch=universal&source=web")
        XCTAssertTrue(deduplicated.contains("source=updater"))
        XCTAssertFalse(deduplicated.contains("source=web"))

        // 2. Sanitizer redacts paths, URLs, and email-like strings
        XCTAssertEqual(SilkTelemetrySanitizer.sanitizeCode("/Volumes/Movies/Secret.mkv"), "REDACTED")
        XCTAssertEqual(SilkTelemetrySanitizer.sanitizeCode("smb://nas.local/share"), "REDACTED")
        XCTAssertEqual(SilkTelemetrySanitizer.sanitizeCode("user@example.com"), "REDACTED")
        XCTAssertEqual(SilkTelemetrySanitizer.sanitizeCode("SIG_11"), "SIG_11")

        // 3. Whitelist Codable encoding emits strictly permitted fields
        let summary = SilkRedactedMetricSummary(
            crashCount: 1,
            hangCount: 2,
            diskWriteExceptionCount: 0,
            cpuExceptionCount: 0,
            peakMemoryMB: 412,
            terminationCodes: ["EXC_BAD_ACCESS", "/Users/foo/private.mp4"]
        )
        XCTAssertEqual(summary.terminationCodes, ["EXC_BAD_ACCESS", "REDACTED"])

        let payload = SilkUsageAnalytics.makePayload(
            installID: "11111111-2222-3333-4444-555555555555",
            appVersion: "2.3.0",
            osMajor: "macOS 15",
            arch: "arm64",
            edr: true,
            event: .fault,
            fault: .demuxTimeout8s,
            metrickitSummary: summary
        )
        let data = try JSONEncoder().encode(payload)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["os_major"] as? String, "macOS 15")
        XCTAssertEqual(obj["arch"] as? String, "arm64")
        XCTAssertEqual(obj["edr"] as? Bool, true)
        XCTAssertEqual(obj["app_version"] as? String, "2.3.0")
        XCTAssertEqual(obj["fault"] as? String, "demux_timeout_8s")
        XCTAssertNil(obj["file_path"])
        XCTAssertNil(obj["media_title"])
    }

    func testSubtitleSmartGatingAndMenuIconRendering() {
        // 1. Subtitle Sync naming reflects bidirectional timing
        XCTAssertFalse(L10n.subtitleDelay.contains("延迟"))

        // 2. Smart gating detects inactive / bitmap / soft text tracks
        let core = PlayerCore.shared
        core.subtitleTracks = []
        core.selectedSubtitleTrackId = 0
        XCTAssertFalse(core.hasActiveSoftSubtitleTrack)
        XCTAssertFalse(core.isActiveSubtitleBitmapBased)

        core.subtitleTracks = [
            TrackItem(id: 1, type: "sub", title: "CHS/ENG", lang: "chi", codec: "subrip", isExternal: false, isSelected: true),
            TrackItem(id: 2, type: "sub", title: "Blu-ray PGS", lang: "eng", codec: "hdmv_pgs_subtitle", isExternal: false, isSelected: false)
        ]
        core.selectedSubtitleTrackId = 1
        XCTAssertTrue(core.hasActiveSoftSubtitleTrack)
        XCTAssertFalse(core.isActiveSubtitleBitmapBased)

        core.selectedSubtitleTrackId = 2
        XCTAssertTrue(core.hasActiveSoftSubtitleTrack)
        XCTAssertTrue(core.isActiveSubtitleBitmapBased)

        // Restore clean state
        core.subtitleTracks = []
        core.selectedSubtitleTrackId = 0

        // 3. Menu NSImage renderer returns non-empty image
        let menuIcon = SilkGlassIconRenderer.renderedSystemNSImage("captions.bubble", pointSize: 20, tint: .white)
        XCTAssertGreaterThan(menuIcon.size.width, 0)
    }

    func testSMBDisconnectProtectionAndSuddenDropGuard() async throws {
        // 1. Verify fatal I/O vs non-fatal permission error classification
        XCTAssertTrue(SilkMediaLibraryEngine.isFatalScanIOError(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOTCONN))))
        XCTAssertTrue(SilkMediaLibraryEngine.isFatalScanIOError(NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))))
        XCTAssertTrue(SilkMediaLibraryEngine.isFatalScanIOError(NSError(domain: NSPOSIXErrorDomain, code: Int(ETIMEDOUT))))
        XCTAssertTrue(
            SilkMediaLibraryEngine.isFatalScanIOError(
                NSError(
                    domain: NSCocoaErrorDomain,
                    code: NSFileReadUnknownError,
                    userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EHOSTDOWN))]
                )
            )
        )
        XCTAssertFalse(SilkMediaLibraryEngine.isFatalScanIOError(NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))))

        // 2. Verify sudden-drop guard thresholds (protects >=10 -> 0 or >=20 -> >80% drop, allows normal edits)
        XCTAssertTrue(SilkMediaLibraryEngine.shouldAbortSyncForSuddenDrop(existingCount: 10, scannedCount: 0))
        XCTAssertTrue(SilkMediaLibraryEngine.shouldAbortSyncForSuddenDrop(existingCount: 25, scannedCount: 4))
        XCTAssertFalse(SilkMediaLibraryEngine.shouldAbortSyncForSuddenDrop(existingCount: 25, scannedCount: 5))
        XCTAssertFalse(SilkMediaLibraryEngine.shouldAbortSyncForSuddenDrop(existingCount: 5, scannedCount: 0))

        guard !isCIMockEnvironment else { return }

        // 3. End-to-end rescan protection: unreachable root or >80% sudden drop preserves cached SQLite rows
        let root = try makeTempDir()
        let dbURL = root.appendingPathComponent("smb_guard_library.sqlite")
        let mediaRoot = root.appendingPathComponent("ShareRoot", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaRoot, withIntermediateDirectories: true)

        var createdFiles: [URL] = []
        for idx in 1...25 {
            let f = mediaRoot.appendingPathComponent(String(format: "Movie.%02d.2026.mkv", idx))
            try Data("fixture".utf8).write(to: f)
            createdFiles.append(f)
        }

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        let addedSource = await engine.addLocalSource(url: mediaRoot, displayName: "SMBGuardShare")
        let source = try XCTUnwrap(addedSource)
        XCTAssertEqual(engine.items.count, 25)
        XCTAssertNil(engine.lastScanError)

        // Case A: Remove 24/25 files (>95% sudden drop) -> sudden-drop guard must abort and preserve all 25 rows
        for f in createdFiles.dropFirst() {
            try FileManager.default.removeItem(at: f)
        }
        await engine.rescanSource(id: source.id)
        XCTAssertNotNil(engine.lastScanError)
        XCTAssertEqual(engine.items.count, 25)

        // Case B: Unreachable root directory -> pre/post reachability check must abort and preserve all 25 rows
        try FileManager.default.removeItem(at: mediaRoot)
        await engine.rescanSource(id: source.id)
        XCTAssertNotNil(engine.lastScanError)
        XCTAssertEqual(engine.items.count, 25)
    }

    func testPlaybackSuppressionSuspendsAndResumesBackgroundScan() async throws {
        guard !isCIMockEnvironment else { return }

        let root = try makeTempDir()
        let dbURL = root.appendingPathComponent("suppression_library.sqlite")
        let mediaRoot = root.appendingPathComponent("MediaRoot", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaRoot, withIntermediateDirectories: true)

        let movie1 = mediaRoot.appendingPathComponent("Sample.Movie.2026.mkv")
        try Data("video1".utf8).write(to: movie1)

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        let added = await engine.addLocalSource(url: mediaRoot, displayName: "SuppressionShare", scanImmediately: false)
        let source = try XCTUnwrap(added)
        XCTAssertEqual(engine.items.count, 0)

        let suppressionKey = "test-playback-\(UUID().uuidString)"
        engine.setBackgroundScanSuppressed(true, key: suppressionKey)
        XCTAssertTrue(engine.isBackgroundScanSuppressed)

        // Enqueue scan while suppressed: must not scan or write SQLite rows until suppression is released
        engine.enqueueBackgroundRescan(sourceIds: [source.id])
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(engine.items.count, 0)
        XCTAssertFalse(engine.isScanning)

        // Release suppression: pending scan resumes and populates library item
        engine.setBackgroundScanSuppressed(false, key: suppressionKey)
        XCTAssertFalse(engine.isBackgroundScanSuppressed)

        let deadline = Date().addingTimeInterval(3.0)
        while engine.items.isEmpty && Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(engine.items.count, 1)
    }

    func testRegionFilterMatchingAndNFOCountryParsing() async throws {
        // 1. Verify 7-bucket region classification and co-production matching (both Mock and real binary)
        XCTAssertEqual(SilkMediaRegionFilter.allCases.count, 7)
        XCTAssertTrue(SilkMediaRegionFilter.all.matches(countryCodes: []))
        XCTAssertTrue(SilkMediaRegionFilter.mainlandChina.matches(countryCodes: ["CN", "HK"]))
        XCTAssertTrue(SilkMediaRegionFilter.hongKong.matches(countryCodes: ["CN", "HK"]))
        XCTAssertFalse(SilkMediaRegionFilter.taiwan.matches(countryCodes: ["CN", "HK"]))
        XCTAssertTrue(SilkMediaRegionFilter.taiwan.matches(countryCodes: ["TW"]))
        XCTAssertTrue(SilkMediaRegionFilter.japanKorea.matches(countryCodes: ["JP"]))
        XCTAssertTrue(SilkMediaRegionFilter.japanKorea.matches(countryCodes: ["KR"]))
        XCTAssertTrue(SilkMediaRegionFilter.europeAmerica.matches(countryCodes: ["US"]))
        XCTAssertTrue(SilkMediaRegionFilter.europeAmerica.matches(countryCodes: ["GB", "FR", "DE"]))
        XCTAssertTrue(SilkMediaRegionFilter.other.matches(countryCodes: []))
        XCTAssertTrue(SilkMediaRegionFilter.other.matches(countryCodes: ["IN"]))
        XCTAssertFalse(SilkMediaRegionFilter.other.matches(countryCodes: ["JP"]))

        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true" else { return }

        // 2. Verify NFO <country> parsing and SQLite persistence on real SilkCoreKit
        let nfoContent = """
        <movie>
          <title>Sample Co-Production</title>
          <country>中国大陆 / 香港</country>
          <country>Japan</country>
        </movie>
        """
        let parsedNFO = SilkNFOParser.parse(content: nfoContent)
        XCTAssertEqual(parsedNFO.countryCodes, ["CN", "HK", "JP"])

        let root = try makeTempDir()
        let dbURL = root.appendingPathComponent("region_library.sqlite")
        let mediaRoot = root.appendingPathComponent("RegionMedia", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaRoot, withIntermediateDirectories: true)

        let movieURL = mediaRoot.appendingPathComponent("Sample.Movie.2026.mkv")
        let nfoURL = mediaRoot.appendingPathComponent("Sample.Movie.2026.nfo")
        try Data("video".utf8).write(to: movieURL)
        try Data(nfoContent.utf8).write(to: nfoURL)

        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        _ = await engine.addLocalSource(url: mediaRoot, displayName: "RegionTest", scanImmediately: true)
        let deadline = Date().addingTimeInterval(3.0)
        while engine.items.isEmpty && Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(engine.items.count, 1)
        XCTAssertEqual(engine.items.first?.countryCodes, ["CN", "HK", "JP"])

        // Reload from fresh SQLite engine instance to verify persisted column round-trip
        let reloaded = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)
        await reloaded.reloadItems()
        XCTAssertEqual(reloaded.items.first?.countryCodes, ["CN", "HK", "JP"])
    }

    func testMemoryReclaimForSourceSwitchAndWindowCleanup() async throws {
        let root = try makeTempDir()
        let dbURL = root.appendingPathComponent("reclaim_test.sqlite")
        let engine = SilkMediaLibraryEngine(databaseURL: dbURL, usePersistentBookmarkStorage: false)

        await engine.reclaimMemory(clearPosterCache: false)
        await engine.reclaimMemory(clearPosterCache: true)
        await engine.reclaimMemoryForSourceSwitch(to: "source-next")

        let manager = PlayerWindowManager.shared
        manager.openSettings(initialTab: 0)
        let openedWindow = try XCTUnwrap(manager.settingsWindow)
        XCTAssertNotNil(openedWindow.contentView)
        manager.closeSettings()
        XCTAssertNil(manager.settingsWindow)
        XCTAssertNil(openedWindow.contentView)

        let session = PlayerWindowSession()
        manager.registerSession(session)
        manager.enqueuePendingFiles(["/tmp/reclaim_pending.mkv"])
        XCTAssertTrue(manager.hasPendingFiles)
        manager.unregisterSession(id: session.id)
        XCTAssertFalse(manager.hasPendingFiles)
    }

    func testProTrialActivationAdvanceWarningSilentExpiryAndPaidOverride() async throws {
        guard !isCIMockEnvironment else { return }

        let privateKey = Curve25519.Signing.PrivateKey()
        let pubBase64 = privateKey.publicKey.rawRepresentation.base64EncodedString()
        let engine = SilkProLicenseEngine(
            publicKeyBase64: pubBase64,
            endpointBase: "https://example.invalid",
            hardwareId: "hw-trial-unit",
            usePersistentStorage: false
        )

        // 1. Default-locked initial state
        XCTAssertFalse(engine.isProActive)
        XCTAssertFalse(engine.isPaidProActive)
        XCTAssertFalse(engine.isTrialActive)
        XCTAssertEqual(engine.pendingTrialEvent, .none)

        let now = Date().timeIntervalSince1970

        // 2. First-time trial activation emits welcomeStarted
        engine.applyTrialSyncOutcome(
            serverStatus: "active",
            active: true,
            isNew: true,
            scope: "test_unit",
            durationSeconds: 1800,
            warnBeforeSeconds: 2,
            startedAt: now,
            expiresAt: now + 3,
            remainingSeconds: 3,
            serverTime: now
        )
        XCTAssertTrue(engine.isProActive)
        XCTAssertTrue(engine.isTrialActive)
        XCTAssertFalse(engine.isPaidProActive)
        XCTAssertEqual(engine.pendingTrialEvent, .welcomeStarted(durationSeconds: 1800))

        // 3. Re-sync with isNew=false does not re-emit welcomeStarted
        engine.consumePendingTrialEvent()
        engine.applyTrialSyncOutcome(
            serverStatus: "active",
            active: true,
            isNew: false,
            scope: "test_unit",
            durationSeconds: 1800,
            warnBeforeSeconds: 2,
            startedAt: now,
            expiresAt: now + 3,
            remainingSeconds: 3,
            serverTime: now
        )
        XCTAssertEqual(engine.pendingTrialEvent, .none)

        // 4. Advance warning fires once while trial is still active (remaining <= 2s)
        let warnDeadline = Date().addingTimeInterval(2.5)
        while engine.pendingTrialEvent == .none && Date() < warnDeadline {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard case .expiringSoon(let warnRemaining) = engine.pendingTrialEvent else {
            XCTFail("Expected expiringSoon event, got \(engine.pendingTrialEvent)")
            return
        }
        XCTAssertGreaterThan(warnRemaining, 0)
        XCTAssertLessThanOrEqual(warnRemaining, 2)
        XCTAssertTrue(engine.isProActive)
        engine.consumePendingTrialEvent()

        // 5. Actual expiry switches silently back to basic edition (NO popup event)
        let expiryDeadline = Date().addingTimeInterval(3.5)
        while engine.isTrialActive && Date() < expiryDeadline {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertFalse(engine.isProActive)
        XCTAssertFalse(engine.isTrialActive)
        XCTAssertEqual(engine.trialRemainingSeconds, 0)
        XCTAssertEqual(engine.pendingTrialEvent, .none)

        // 6. Server disabled immediately locks an active trial silently
        engine.applyTrialSyncOutcome(
            serverStatus: "active",
            active: true,
            isNew: false,
            scope: "test_unit_disabled",
            durationSeconds: 1800,
            warnBeforeSeconds: 180,
            remainingSeconds: 1800,
            serverTime: now
        )
        XCTAssertTrue(engine.isTrialActive)
        engine.applyTrialSyncOutcome(
            serverStatus: "disabled",
            active: false,
            isNew: false,
            scope: "test_unit_disabled",
            durationSeconds: 1800,
            warnBeforeSeconds: 180,
            remainingSeconds: 0,
            serverTime: now
        )
        XCTAssertFalse(engine.isProActive)
        XCTAssertFalse(engine.isTrialActive)
        XCTAssertEqual(engine.pendingTrialEvent, .none)

        // 7. Paid Ed25519 receipt overrides trial and is never downgraded by expired trial response
        let validToken = try signTestReceipt(privateKey: privateKey, hardwareId: "hw-trial-unit")
        let outcome = await engine.activate(licenseKey: validToken)
        if case .success = outcome {
            XCTAssertTrue(engine.isPaidProActive)
            XCTAssertFalse(engine.isTrialActive)
            XCTAssertTrue(engine.isProActive)
        } else {
            XCTFail("Expected valid Ed25519 token to succeed, got \(outcome)")
        }

        engine.applyTrialSyncOutcome(
            serverStatus: "expired",
            active: false,
            isNew: false,
            scope: "test_unit",
            durationSeconds: 1800,
            warnBeforeSeconds: 180,
            remainingSeconds: 0,
            serverTime: now
        )
        XCTAssertTrue(engine.isPaidProActive)
        XCTAssertTrue(engine.isProActive)
    }

    @MainActor
    func testTrialMissedAdvanceReminderMutualExclusionAndSingleFire() {
        let now = Date().timeIntervalSince1970

        // Case A: Trial was active, app closed before advance warning, next launch returns expired -> emit expiredNotice once
        let missedEngine = SilkProLicenseEngine(
            endpointBase: "https://example.invalid",
            hardwareId: "hw-missed-warn",
            usePersistentStorage: false
        )
        missedEngine.applyTrialSyncOutcome(
            serverStatus: "active",
            active: true,
            isNew: true,
            scope: "test_missed_1d",
            durationSeconds: 86400,
            warnBeforeSeconds: 7200,
            remainingSeconds: 86400,
            serverTime: now
        )
        XCTAssertEqual(missedEngine.pendingTrialEvent, .welcomeStarted(durationSeconds: 86400))
        missedEngine.consumePendingTrialEvent()

        missedEngine.applyTrialSyncOutcome(
            serverStatus: "expired",
            active: false,
            isNew: false,
            scope: "test_missed_1d",
            durationSeconds: 86400,
            warnBeforeSeconds: 7200,
            remainingSeconds: 0,
            serverTime: now + 90000
        )
        XCTAssertEqual(missedEngine.pendingTrialEvent, .expiredNotice)
        XCTAssertFalse(missedEngine.isProActive)
        missedEngine.consumePendingTrialEvent()

        // Repeating expired sync must never re-emit expiredNotice
        missedEngine.applyTrialSyncOutcome(
            serverStatus: "expired",
            active: false,
            isNew: false,
            scope: "test_missed_1d",
            durationSeconds: 86400,
            warnBeforeSeconds: 7200,
            remainingSeconds: 0,
            serverTime: now + 95000
        )
        XCTAssertEqual(missedEngine.pendingTrialEvent, .none)

        // Case B: Advance warning already fired -> subsequent expired sync stays silent (strict mutual exclusion)
        let warnedEngine = SilkProLicenseEngine(
            endpointBase: "https://example.invalid",
            hardwareId: "hw-warned-first",
            usePersistentStorage: false
        )
        warnedEngine.applyTrialSyncOutcome(
            serverStatus: "active",
            active: true,
            isNew: false,
            scope: "test_warned_1d",
            durationSeconds: 86400,
            warnBeforeSeconds: 7200,
            remainingSeconds: 3600,
            serverTime: now
        )
        XCTAssertEqual(warnedEngine.pendingTrialEvent, .expiringSoon(remainingSeconds: 3600))
        warnedEngine.consumePendingTrialEvent()

        warnedEngine.applyTrialSyncOutcome(
            serverStatus: "expired",
            active: false,
            isNew: false,
            scope: "test_warned_1d",
            durationSeconds: 86400,
            warnBeforeSeconds: 7200,
            remainingSeconds: 0,
            serverTime: now + 4000
        )
        XCTAssertEqual(warnedEngine.pendingTrialEvent, .none)

        // Case C: Fresh/wiped install with no local wasActive flag returning expired stays silent
        let wipedEngine = SilkProLicenseEngine(
            endpointBase: "https://example.invalid",
            hardwareId: "hw-wiped-expired",
            usePersistentStorage: false
        )
        wipedEngine.applyTrialSyncOutcome(
            serverStatus: "expired",
            active: false,
            isNew: false,
            scope: "test_wiped_1d",
            durationSeconds: 86400,
            warnBeforeSeconds: 7200,
            remainingSeconds: 0,
            serverTime: now
        )
        XCTAssertEqual(wipedEngine.pendingTrialEvent, .none)
    }

    @MainActor
    func testRevokeProPlaybackFeaturesOnExpiryResetsActiveEffects() {
        let player = PlayerCore()
        player.isHDREnabled = true
        let renderView = SilkMetalRenderView()
        renderView.isQualityEnhancementEnabled = true
        renderView.isAmbientLetterboxEnabled = true

        player.revokeProPlaybackFeaturesOnExpiry()

        XCTAssertFalse(player.isHDREnabled)
        XCTAssertFalse(player.isEnhanceTrialCountdownVisible)
        XCTAssertFalse(player.isEnhanceTrialUpsellVisible)
        XCTAssertNil(player.enhanceTrialRemainingSeconds)
    }

    func testTrialCountdownPublishThrottleReducesMultiDayRedrawsWhilePreservingFinalHourPrecision() {
        // 剩余 >= 1 小时：跨分钟边界（604800 -> 604799）刷新，同分钟内不重复触发发布
        XCTAssertTrue(SilkProLicenseEngine.shouldPublishTrialRemainingUpdate(previous: 604800, newSeconds: 604799))
        XCTAssertFalse(SilkProLicenseEngine.shouldPublishTrialRemainingUpdate(previous: 604799, newSeconds: 604750))
        XCTAssertTrue(SilkProLicenseEngine.shouldPublishTrialRemainingUpdate(previous: 604740, newSeconds: 604739))
        // 从 1 小时边界进入最后 1 小时：必须刷新
        XCTAssertTrue(SilkProLicenseEngine.shouldPublishTrialRemainingUpdate(previous: 3600, newSeconds: 3599))
        // 最后 1 小时内每秒变化都刷新，相同值不刷新
        XCTAssertTrue(SilkProLicenseEngine.shouldPublishTrialRemainingUpdate(previous: 120, newSeconds: 119))
        XCTAssertTrue(SilkProLicenseEngine.shouldPublishTrialRemainingUpdate(previous: 3, newSeconds: 2))
        XCTAssertFalse(SilkProLicenseEngine.shouldPublishTrialRemainingUpdate(previous: 2, newSeconds: 2))
    }

    #if !GITHUB_ACTIONS
    func testWorkLevelPrimaryCategoryAndModelHelpers() {
        let movie = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "https://nas.local/%E7%94%B5%E5%BD%B1/Arrival%20(2016).mkv",
            fileName: "Arrival (2016).mkv",
            title: "Arrival",
            kind: .movie,
            genres: ["科幻", "剧情"],
            userTags: [],
            releaseYear: nil,
            tmdbId: 329865
        )
        XCTAssertEqual(SilkVideoPrimaryCategory.classify(item: movie), .movie)
        XCTAssertEqual(movie.effectiveYear, 2016)
        XCTAssertEqual(movie.allClassificationTags, ["科幻", "剧情"])

        let movieTitleYearOverridesFile = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "/Movies/Demo.2020.mkv",
            fileName: "Demo.2020.mkv",
            title: "Demo (2024)",
            kind: .movie,
            genres: ["Action"],
            userTags: ["Action", "Fav"],
            releaseYear: 1800
        )
        XCTAssertEqual(movieTitleYearOverridesFile.effectiveYear, 2024)
        XCTAssertEqual(movieTitleYearOverridesFile.allClassificationTags, ["Action", "Fav"])

        let manyTags = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "/Movies/Many.mkv",
            fileName: "Many.mkv",
            title: "Many",
            kind: .movie,
            genres: ["G1", "G2", "G3", "G4", "G5"],
            userTags: ["G2", "U1", "U2", "U3", "U4", "U1"],
            releaseYear: 2023
        )
        XCTAssertEqual(manyTags.effectiveYear, 2023)
        XCTAssertEqual(manyTags.allClassificationTags, ["G1", "G2", "G3", "G4", "G5", "U1", "U2", "U3", "U4"])

        let animeByPercentEncodedDir = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "https://nas.local/%E5%8A%A8%E6%BC%AB/Frieren/S01E01.mkv",
            fileName: "S01E01.mkv",
            title: "Frieren",
            kind: .seriesEpisode
        )
        XCTAssertEqual(SilkVideoPrimaryCategory.classify(item: animeByPercentEncodedDir), .anime)

        let docEp = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "/Shows/Nature/S01E01.mkv",
            fileName: "S01E01.mkv",
            title: "Nature",
            kind: .seriesEpisode,
            genres: ["Documentary"]
        )
        let docEp2 = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "/Shows/Nature/S01E02.mkv",
            fileName: "S01E02.mkv",
            title: "Nature",
            kind: .seriesEpisode,
            genres: ["Documentary"]
        )
        let mixedEp = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "/Shows/Nature/S01E03.mkv",
            fileName: "S01E03.mkv",
            title: "Nature",
            kind: .seriesEpisode,
            genres: ["Drama"]
        )
        XCTAssertEqual(SilkVideoPrimaryCategory.classify(episodes: [docEp, docEp2, mixedEp]), .documentary)

        let variety = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "/Shows/Talk/E01.mkv",
            fileName: "E01.mkv",
            title: "Late Show",
            kind: .seriesEpisode,
            genres: ["Talk"]
        )
        XCTAssertEqual(SilkVideoPrimaryCategory.classify(item: variety), .variety)

        let concert = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "https://nas.local/%E6%BC%94%E5%94%B1%E4%BC%9A/Live2025.mkv",
            fileName: "Live2025.mkv",
            title: "Live Tour",
            kind: .movie
        )
        XCTAssertEqual(SilkVideoPrimaryCategory.classify(item: concert), .concert)

        let unknown = SilkMediaLibraryRecord(
            sourceId: "s1",
            path: "/Misc/RandomClip.mkv",
            fileName: "RandomClip.mkv",
            title: "RandomClip",
            kind: .movie
        )
        XCTAssertEqual(SilkVideoPrimaryCategory.classify(item: unknown), .other)
    }
    #endif
}
