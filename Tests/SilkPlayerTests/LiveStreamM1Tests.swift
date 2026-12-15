import XCTest
import Foundation
import Darwin
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class LiveStreamM1Tests: XCTestCase {

    func testNetworkStreamURLValidationAndClassification() {
        XCTAssertTrue(MediaFileClassifier.isNetworkStreamPath("https://example.com/live/stream.m3u8"))
        XCTAssertTrue(MediaFileClassifier.isNetworkStreamPath("http://192.168.1.2:35455/cctv1.ts"))
        XCTAssertTrue(MediaFileClassifier.isNetworkStreamPath("rtsp://10.0.0.5:554/stream1"))
        XCTAssertTrue(MediaFileClassifier.isNetworkStreamPath("rtmp://live.example.com/app/key"))
        XCTAssertTrue(MediaFileClassifier.isNetworkStreamPath("udp://@239.0.0.1:5000"))
        XCTAssertTrue(MediaFileClassifier.isNetworkStreamPath("rtp://239.0.0.2:1234"))

        XCTAssertFalse(MediaFileClassifier.isNetworkStreamPath("/Volumes/NAS/Movies/demo.mkv"))
        XCTAssertFalse(MediaFileClassifier.isNetworkStreamPath("file:///Users/demo/video.mp4"))
        XCTAssertFalse(MediaFileClassifier.isNetworkStreamPath(""))

        XCTAssertNotNil(MediaFileClassifier.validatedNetworkStreamURL(from: "  https://example.com/live.m3u8  "))
        XCTAssertNotNil(MediaFileClassifier.validatedNetworkStreamURL(from: "rtsp://camera.local/live"))
        XCTAssertNotNil(MediaFileClassifier.validatedNetworkStreamURL(from: "udp://@239.0.0.1:5000"))
        XCTAssertNil(MediaFileClassifier.validatedNetworkStreamURL(from: "ftp://example.com/file.mp4"))
        XCTAssertNil(MediaFileClassifier.validatedNetworkStreamURL(from: "file:///tmp/test.mp4"))
        XCTAssertNil(MediaFileClassifier.validatedNetworkStreamURL(from: "https://"))
        XCTAssertNil(MediaFileClassifier.validatedNetworkStreamURL(from: "   "))
    }

    func testMediaAndPlaylistItemPreserveRemoteURLs() {
        let remotePath = "https://stream.example.com/live/index.m3u8?token=abc"
        let mediaItem = MediaItem(path: remotePath, title: "Channel 1", fileSize: 0)
        XCTAssertEqual(mediaItem.url.absoluteString, remotePath)
        XCTAssertFalse(mediaItem.url.isFileURL)

        let playlistItem = PlaylistItem(from: mediaItem)
        XCTAssertEqual(playlistItem.url.absoluteString, remotePath)
        XCTAssertFalse(playlistItem.url.isFileURL)

        let localPath = "/tmp/sample.mkv"
        let localItem = PlaylistItem(path: localPath, title: "Sample")
        XCTAssertTrue(localItem.url.isFileURL)
        XCTAssertEqual(localItem.url.path, localPath)
    }

    func testStreamOpenOptionsDefaultsAndOverrides() {
        let defaults = SilkStreamOpenOptions()
        XCTAssertNil(defaults.userAgent)
        XCTAssertNil(defaults.referer)
        XCTAssertTrue(defaults.customHeaders.isEmpty)
        XCTAssertFalse(defaults.isLiveHint)

        let custom = SilkStreamOpenOptions(
            userAgent: "SilkPlayer/2.5.0",
            referer: "https://example.com/",
            customHeaders: ["X-Token": "123"],
            isLiveHint: true
        )
        XCTAssertEqual(custom.userAgent, "SilkPlayer/2.5.0")
        XCTAssertEqual(custom.referer, "https://example.com/")
        XCTAssertEqual(custom.customHeaders["X-Token"], "123")
        XCTAssertTrue(custom.isLiveHint)
    }

    func testPlayerCoreLiveStreamGuardsBlockSeekAndStep() {
        let core = PlayerCore()
        core.isLiveStream = true
        core.isSeekable = false
        core.duration = 0.0
        core.currentTime = 12.0

        core.step(seconds: 5.0)
        XCTAssertEqual(core.currentTime, 12.0)

        core.stepFrame(forward: true)
        XCTAssertEqual(core.currentTime, 12.0)

        core.startScrubbing()
        XCTAssertFalse(core.isScrubbing)

        core.updateScrubbing(to: 42.0)
        XCTAssertFalse(core.isScrubbing)
        XCTAssertEqual(core.currentTime, 12.0)

        core.startFastForward2x()
        XCTAssertFalse(core.isFastForwarding2x)

        if !SilkProLicenseEngine.shared.isProActive {
            core.loadFile(path: "https://example.com/live/channel.m3u8")
            XCTAssertEqual(core.playbackState, .error)
            XCTAssertFalse(core.isPlaying)
        }

        core.stop()
        XCTAssertFalse(core.isLiveStream)
        XCTAssertTrue(core.isSeekable)
    }

    func testDemuxerNetworkOptionsDisableStimeoutAndReconnectAtEOFForHLS() {
        let m3u8URL = URL(string: "https://example.com/live/stream.m3u8")!
        let m3u8Opts = SilkPlayerEngine.networkOpenOptionsDictionary(for: m3u8URL, isLive: true)
        XCTAssertNil(m3u8Opts["stimeout"])
        XCTAssertNil(m3u8Opts["timeout"])
        XCTAssertEqual(m3u8Opts["rw_timeout"], "8000000")
        XCTAssertEqual(m3u8Opts["reconnect"], "1")
        XCTAssertEqual(m3u8Opts["reconnect_streamed"], "1")
        XCTAssertEqual(m3u8Opts["reconnect_delay_max"], "4")
        XCTAssertEqual(m3u8Opts["extension_picky"], "0")
        XCTAssertEqual(m3u8Opts["allowed_extensions"], "ALL")
        XCTAssertEqual(m3u8Opts["allowed_segment_extensions"], "ALL")
        XCTAssertNotNil(m3u8Opts["user_agent"])
        XCTAssertNil(m3u8Opts["reconnect_at_eof"])

        let customUAOpts = SilkPlayerEngine.networkOpenOptionsDictionary(
            for: m3u8URL,
            options: SilkStreamOpenOptions(userAgent: "CustomPlayer/1.0"),
            isLive: true
        )
        XCTAssertEqual(customUAOpts["user_agent"], "CustomPlayer/1.0")

        let hlsSchemeURL = URL(string: "hls://example.com/live/channel1")!
        let hlsSchemeOpts = SilkPlayerEngine.networkOpenOptionsDictionary(for: hlsSchemeURL, isLive: true)
        XCTAssertNil(hlsSchemeOpts["stimeout"])
        XCTAssertNil(hlsSchemeOpts["timeout"])
        XCTAssertEqual(hlsSchemeOpts["rw_timeout"], "8000000")
        XCTAssertNil(hlsSchemeOpts["reconnect_at_eof"])

        let unknownExtURL = URL(string: "http://192.168.100.234:35455/ysp/cctv1")!
        let unknownExtOpts = SilkPlayerEngine.networkOpenOptionsDictionary(for: unknownExtURL, isLive: true)
        XCTAssertNil(unknownExtOpts["stimeout"])
        XCTAssertNil(unknownExtOpts["timeout"])
        XCTAssertEqual(unknownExtOpts["rw_timeout"], "8000000")
        XCTAssertNil(unknownExtOpts["reconnect_at_eof"])

        let tsURL = URL(string: "http://192.168.1.2:35455/live/cctv1.ts")!
        let tsOpts = SilkPlayerEngine.networkOpenOptionsDictionary(for: tsURL, isLive: true)
        XCTAssertNil(tsOpts["stimeout"])
        XCTAssertNil(tsOpts["timeout"])
        XCTAssertEqual(tsOpts["rw_timeout"], "8000000")
        XCTAssertEqual(tsOpts["reconnect_at_eof"], "1")

        let rtspURL = URL(string: "rtsp://10.0.0.5:554/stream1")!
        let rtspOpts = SilkPlayerEngine.networkOpenOptionsDictionary(for: rtspURL, isLive: true)
        XCTAssertNil(rtspOpts["stimeout"])
        XCTAssertEqual(rtspOpts["rw_timeout"], "8000000")
        XCTAssertEqual(rtspOpts["timeout"], "8000000")
        XCTAssertNil(rtspOpts["reconnect_at_eof"])
    }

    // Minimal 1.2s 64x64 H.264 + AAC MPEG-TS segment (3 segments = 3.6s > 2.0s max_analyze_duration)
    private static let loopbackTSBase64 = "R0AREABC8CUAAcEAAP8B/wAB/IAUSBIBBkZGbXBlZwlTZXJ2aWNlMDF3fEPK//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////9HQAAQAACwDQABwQAAAAHwACqxBLL//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////0dQABAAArAXAAHBAADhAPAAG+EA8AAP4QHwAC9EuZv/////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////R0EAMAdQAAB/IX4AAAAB4AAAgIAFIQAH6LUAAAABCfAAAAABZ0LACtoQmwEQAAADABAAAAMAqPEiagAAAAFozjyAAAABBgX//1zcRem95tlIt5Ys2CDZI+7veDI2NCAtIGNvcmUgMTY1IHIzMjIyIGIzNTYwNWEgLSBILjI2NC9NUEVHLTQgQVZDIGNvZGVjIC0gQ29weWxlZnQgMjAwMy0yMDI1IC0gaHR0cDovL3d3dy52aWRlb2xhbi5HAQARb3JnL3gyNjQuaHRtbCAtIG9wdGlvbnM6IGNhYmFjPTAgcmVmPTEgZGVibG9jaz0wOjA6MCBhbmFseXNlPTA6MCBtZT1kaWEgc3VibWU9MCBwc3k9MSBwc3lfcmQ9MS4wMDowLjAwIG1peGVkX3JlZj0wIG1lX3JhbmdlPTE2IGNocm9tYV9tZT0xIHRyZWxsaXM9MCA4eDhkY3Q9MCBjcW09MCBkZWFkem9uZT0yMSwxMSBmYXN0X0cBABJwc2tpcD0xIGNocm9tYV9xcF9vZmZzZXQ9MCB0aHJlYWRzPTEgbG9va2FoZWFkX3RocmVhZHM9MSBzbGljZWRfdGhyZWFkcz0wIG5yPTAgZGVjaW1hdGU9MSBpbnRlcmxhY2VkPTAgYmx1cmF5X2NvbXBhdD0wIGNvbnN0cmFpbmVkX2ludHJhPTAgYmZyYW1lcz0wIHdlaWdodHA9MCBrZXlpbnQ9MjUwIGtleWludF9taW49NSBzRwEAMyMA/////////////////////////////////////////////2NlbmVjdXQ9MCBpbnRyYV9yZWZyZXNoPTAgcmM9YWJyIG1idHJlZT0wIGJpdHJhdGU9OCByYXRldG9sPTEuMCBxY29tcD0wLjYwIHFwbWluPTAgcXBtYXg9NjkgcXBzdGVwPTQgaXBfcmF0aW89MS40MCBhcT0wAIAAAAFliIQGqJMKAAP78k8nJ1111111111114BHQAARAACwDQABwQAAAAHwACqxBLL//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////0dQABEAArAXAAHBAADhAPAAG+EA8AAP4QHwAC9EuZv/////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////R0EANJkQAACiSX4A//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////8AAAHgAACAgAUhAAl1VQAAAAEJ8AAAAAFBmiAToIxHQQEwAUAAAAHAAMeAgAUhAAfYYf/xUEADX/zcAExhdmM2My4xLjEwMgACMEAO//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIEcBATGgAP///////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////wf/8VBAAX/8ARggB//xUEABf/wBGCAHR0AAEgAAsA0AAcEAAAAB8AAqsQSy//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////9HUAASAAKwFwABwQAA4QDwABvhAPAAD+EB8AAvRLmb/////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////0dBADWZEAAAxXF+AP//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////AAAB4AAAgIAFIQALAfUAAAABCfAAAAABQZpAF6CMR0AREQBC8CUAAcEAAP8B/wAB/IAUSBIBBkZGbXBlZwlTZXJ2aWNlMDF3fEPK//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////9HQAATAACwDQABwQAAAAHwACqxBLL//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////0dQABMAArAXAAHBAADhAPAAG+EA8AAP4QHwAC9EuZv/////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////R0EANpkQAADomX4A//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////8AAAHgAACAgAUhAAuOlQAAAAEJ8AAAAAFBmmAaoIxHQQEyAUAAAAHAALiAgAUhAAndm//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEcBATOvAP///////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////0ABf/wBGCAHR0AAFAAAsA0AAcEAAAAB8AAqsQSy//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////9HUAAUAAKwFwABwQAA4QDwABvhAPAAD+EB8AAvRLmb/////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////0dBADeZEAABC8F+AP//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////AAAB4AAAgIAFIQANGzUAAAABCfAAAAABQZqAGqCMR0AAFQAAsA0AAcEAAAAB8AAqsQSy//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////9HUAAVAAKwFwABwQAA4QDwABvhAPAAD+EB8AAvRLmb/////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////0dBADiZEAABLul+AP//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////AAAB4AAAgIAFIQANp9UAAAABCfAAAAABQZqgGqCMR0EBNAFAAAABwAC4gIAFIQAL4tX/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBHAQE1rwD///////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////9AAX/8ARggB0dBATZyQP//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////AAABwAA/gIAFIQAN6A3/8VBAAX/8ARggB//xUEABf/wBGCAH//FQQAF//AEYIAf/8VBAAX/8ARggB//xUEABf/wBGCAH"

    func testLoopbackHTTPHLSRealDemuxingRegression() throws {
        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true" else { return }

        let tsData = try XCTUnwrap(Data(base64Encoded: Self.loopbackTSBase64))
        let segments = (0..<4).map { "#EXTINF:1.200,\nseg\($0).ts" }.joined(separator: "\n")
        let m3u8Playlist = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:2
        #EXT-X-MEDIA-SEQUENCE:0
        \(segments)
        """
        let m3u8Data = Data(m3u8Playlist.utf8)

        let server = try LoopbackHTTPHLSServer(m3u8Data: m3u8Data, tsData: tsData)
        defer { server.stop() }

        let hlsURL = URL(string: "http://127.0.0.1:\(server.port)/live/stream.m3u8")!
        let probe = SilkPlayerEngine.probeLoopbackHLSDemuxForTesting(
            url: hlsURL,
            streamOptions: SilkStreamOpenOptions(isLiveHint: true)
        )
        XCTAssertTrue(probe.opened, "HLS .m3u8 stream must open cleanly without reconnect_at_eof loop")
        XCTAssertTrue(probe.isLiveStream)
        XCTAssertTrue(probe.hasVideo)
        XCTAssertEqual(probe.videoWidth, 64)
        XCTAssertEqual(probe.videoHeight, 64)
    }

    func testLoopbackHTTPHLSExtensionlessProxySegmentsRegression() throws {
        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true" else { return }

        let tsData = try XCTUnwrap(Data(base64Encoded: Self.loopbackTSBase64))
        let segments = (0..<4).map { "#EXTINF:1.200,\n/proxy/seg?id=\($0)" }.joined(separator: "\n")
        let m3u8Playlist = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:2
        #EXT-X-MEDIA-SEQUENCE:0
        \(segments)
        """
        let m3u8Data = Data(m3u8Playlist.utf8)

        let server = try LoopbackHTTPHLSServer(m3u8Data: m3u8Data, tsData: tsData)
        defer { server.stop() }

        let hlsURL = URL(string: "http://127.0.0.1:\(server.port)/live/proxy_stream.m3u8")!
        let probe = SilkPlayerEngine.probeLoopbackHLSDemuxForTesting(
            url: hlsURL,
            streamOptions: SilkStreamOpenOptions(isLiveHint: true)
        )
        XCTAssertTrue(probe.opened, "HLS proxy stream with extensionless /proxy/seg?id=N segments must open with extension_picky=0")
        XCTAssertTrue(probe.isLiveStream)
        XCTAssertTrue(probe.hasVideo)
        XCTAssertEqual(probe.videoWidth, 64)
        XCTAssertEqual(probe.videoHeight, 64)
    }
}

private final class LoopbackHTTPHLSServer: @unchecked Sendable {
    let port: UInt16
    private let listenFD: Int32
    private let queue = DispatchQueue(label: "org.silkplayer.tests.hlsserver", qos: .userInitiated)
    private let m3u8Data: Data
    private let tsData: Data
    private var isStopped = false

    init(m3u8Data: Data, tsData: Data) throws {
        self.m3u8Data = m3u8Data
        self.tsData = tsData

        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: "LoopbackHTTPHLSServer", code: Int(errno))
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
            Darwin.close(fd)
            throw NSError(domain: "LoopbackHTTPHLSServer", code: Int(errno))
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

        queue.async { [weak self] in
            self?.acceptLoop()
        }
    }

    func stop() {
        isStopped = true
        Darwin.close(listenFD)
    }

    private func acceptLoop() {
        while !isStopped {
            var clientAddr = sockaddr_in()
            var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.accept(listenFD, $0, &addrLen)
                }
            }
            if clientFD < 0 { break }
            handleClient(clientFD)
        }
    }

    private func handleClient(_ clientFD: Int32) {
        defer { Darwin.close(clientFD) }
        var buf = [UInt8](repeating: 0, count: 4096)
        let n = Darwin.recv(clientFD, &buf, buf.count, 0)
        guard n > 0 else { return }
        let reqText = String(decoding: buf.prefix(n), as: UTF8.self)
        let firstLine = reqText.split(separator: "\r\n", maxSplits: 1).first ?? ""
        let path = firstLine.split(separator: " ").dropFirst().first.map(String.init) ?? ""

        let (contentType, body): (String, Data)
        if path.hasSuffix(".m3u8") {
            contentType = "application/vnd.apple.mpegurl"
            body = m3u8Data
        } else if path.hasSuffix(".ts") || path.hasPrefix("/proxy/seg") {
            contentType = "video/mp2t"
            body = tsData
        } else {
            let notFound = Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
            _ = notFound.withUnsafeBytes { Darwin.send(clientFD, $0.baseAddress, notFound.count, 0) }
            return
        }

        let header = "HTTP/1.1 200 OK\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        _ = payload.withUnsafeBytes { ptr in
            var sent = 0
            while sent < payload.count {
                let wrote = Darwin.send(clientFD, ptr.baseAddress!.advanced(by: sent), payload.count - sent, 0)
                if wrote <= 0 { break }
                sent += wrote
            }
        }
    }
}
