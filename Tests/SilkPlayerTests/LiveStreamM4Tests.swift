import XCTest
import AppKit
import SwiftUI
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class LiveStreamM4Tests: XCTestCase {

    private func makeTestChannels(count: Int = 5) -> [SilkLiveChannel] {
        (0..<count).map { idx in
            let chId = "ch-\(idx + 1)"
            let route1 = SilkLiveStreamRoute(
                id: "r-\(idx + 1)-1",
                channelId: chId,
                sourceId: "src-test",
                url: "https://example.invalid/live/\(chId)/line1.m3u8",
                label: "Line 1 · 1080P",
                priority: 0
            )
            let route2 = SilkLiveStreamRoute(
                id: "r-\(idx + 1)-2",
                channelId: chId,
                sourceId: "src-test",
                url: "https://example.invalid/live/\(chId)/line2.m3u8",
                label: "Line 2 · Backup",
                priority: 1
            )
            let group = idx < 3 ? "News" : "Sports"
            let chineseName = idx == 0 ? "综合频道" : (idx == 1 ? "体育新闻" : "Channel \(idx + 1)")
            return SilkLiveChannel(
                id: chId,
                sourceId: "src-test",
                canonicalKey: "ch\(idx + 1)",
                name: chineseName,
                groupName: group,
                pinyinTokens: idx == 0 ? "zhpd" : (idx == 1 ? "tyxw" : "ch\(idx + 1)"),
                streams: [route1, route2]
            )
        }
    }

    // MARK: - 1. 120ms Debounce + Generation Token Anti-Crosstalk

    func testRapidChannelSwitchDebounceAndGenerationTokenPreventsCrosstalk() async throws {
        let core = PlayerCore()
        let channels = makeTestChannels(count: 5)
        core.isLiveStream = true
        core.isSeekable = false
        core.setLivePlaybackContext(
            channel: channels[0],
            stream: channels[0].streams[0],
            contextChannels: channels
        )

        var dispatched: [(channelId: String, streamId: String?, token: Int)] = []
        core.onSwitchLiveChannel = { channel, preferredStream, token in
            dispatched.append((channel.id, preferredStream?.id, token))
        }

        let initialToken = core.liveSwitchGenerationToken
        let iterations = 20
        for _ in 0..<iterations {
            core.switchLiveChannel(delta: 1)
        }

        XCTAssertEqual(core.liveSwitchGenerationToken, initialToken + iterations)
        // 20 % 5 == 0 -> cycles back cleanly to channel 0
        XCTAssertEqual(core.currentLiveChannel?.id, channels[0].id)
        // Before 120ms debounce expires, zero opens must be dispatched
        XCTAssertEqual(dispatched.count, 0)

        // Wait past 120ms debounce window
        try await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(dispatched.count, 1, "Rapid clicks must coalesce into exactly 1 switch execution")
        XCTAssertEqual(dispatched.first?.channelId, channels[0].id)
        XCTAssertEqual(dispatched.first?.token, core.liveSwitchGenerationToken)

        // Cancel before debounce completes prevents stale execution
        core.switchLiveChannel(delta: 1)
        XCTAssertEqual(core.currentLiveChannel?.id, channels[1].id)
        let pendingToken = core.liveSwitchGenerationToken
        core.cancelPendingLiveSwitch()
        XCTAssertGreaterThan(core.liveSwitchGenerationToken, pendingToken)

        try await Task.sleep(nanoseconds: 180_000_000)
        XCTAssertEqual(dispatched.count, 1, "Cancelled live switch must never fire after debounce")

        core.stop()
        XCTAssertNil(core.currentLiveChannel)
        XCTAssertNil(core.currentLiveStream)
        XCTAssertTrue(core.liveChannelsContext.isEmpty)
        XCTAssertFalse(core.isLiveStream)
    }

    // MARK: - 2. Wrap-Around Navigation, Route Switching & Live OSD

    func testWrapAroundNavigationRouteSwitchAndOSD() async throws {
        let core = PlayerCore()
        let channels = makeTestChannels(count: 3)
        core.isLiveStream = true
        core.isSeekable = false
        core.setLivePlaybackContext(
            channel: channels[0],
            stream: channels[0].streams[0],
            contextChannels: channels
        )

        // Wrap backward from index 0 -> index 2
        core.switchLiveChannel(delta: -1)
        XCTAssertEqual(core.currentLiveChannel?.id, channels[2].id)
        if case let .liveChannel(channelName, lineName, canonicalKey, _, _)? = core.activeOSD {
            XCTAssertEqual(channelName, channels[2].name)
            XCTAssertEqual(lineName, channels[2].streams[0].label)
            XCTAssertEqual(canonicalKey, channels[2].canonicalKey)
        } else {
            XCTFail("Expected liveChannel OSD notification on switchLiveChannel")
        }

        // Wrap forward from index 2 -> index 0
        core.switchLiveChannel(delta: 1)
        XCTAssertEqual(core.currentLiveChannel?.id, channels[0].id)

        // Switch route in-place
        let route2 = channels[0].streams[1]
        core.switchLiveRoute(route2)
        XCTAssertEqual(core.currentLiveStream?.id, route2.id)
        if case let .liveChannel(channelName, lineName, _, _, _)? = core.activeOSD {
            XCTAssertEqual(channelName, channels[0].name)
            XCTAssertEqual(lineName, route2.label)
        } else {
            XCTFail("Expected liveChannel OSD notification on route switch")
        }

        core.stop()
    }

    // MARK: - 3. Tail Frame Hold, Reuse Without Black Flash & 0.18s Crossfade

    func testTailFrameFreezePreservationAndCrossfadeLifecycle() {
        XCTAssertEqual(MetalPlayerContainerView.tailFrameCrossfadeDuration, 0.18, accuracy: 0.0001)
        XCTAssertEqual(PlayerCore.liveSwitchDebounceNanoseconds, 120_000_000)

        let core = PlayerCore()
        let container = MetalPlayerContainerView(playerCore: core)
        container.frame = NSRect(x: 0, y: 0, width: 800, height: 450)
        XCTAssertTrue(core.renderContainer === container)
        XCTAssertFalse(container.isTailFrameFrozen)

        // Freeze initial tail frame
        container.freezeTailFrame(
            channelName: "Channel 1",
            canonicalKey: "ch1",
            lineName: "Line 1"
        )
        XCTAssertTrue(container.isTailFrameFrozen)
        let firstOverlay = container.tailFrameOverlayContainer
        let firstImageView = container.tailFrameImageView
        XCTAssertNotNil(firstOverlay)
        XCTAssertNotNil(firstImageView)

        // Rapid channel switch updates overlay label while preserving the frozen overlay & image view
        container.freezeTailFrame(
            channelName: "Channel 2",
            canonicalKey: "ch2",
            lineName: "Line 2"
        )
        XCTAssertTrue(container.isTailFrameFrozen)
        XCTAssertTrue(container.tailFrameOverlayContainer === firstOverlay)
        XCTAssertTrue(container.tailFrameImageView === firstImageView)

        // Clear immediately (used by stop/resetUI)
        container.clearTailFrameImmediately()
        XCTAssertFalse(container.isTailFrameFrozen)
        XCTAssertNil(container.tailFrameOverlayContainer)
        XCTAssertNil(firstOverlay?.superview)

        // Freeze + animated unfreeze transitions cleanly to unfrozen state
        container.freezeTailFrame(channelName: "Channel 3", canonicalKey: "ch3")
        XCTAssertTrue(container.isTailFrameFrozen)
        container.unfreezeTailFrame(animated: true)
        XCTAssertFalse(container.isTailFrameFrozen)
        XCTAssertNil(container.tailFrameOverlayContainer)

        core.stop()
    }

    // MARK: - 4. Drawer Channel Filtering & Small-Window HUD Layout Invariants

    func testLiveDrawerGroupAndPinyinFiltering() {
        let channels = makeTestChannels(count: 5)

        let all = SilkPlaylistDrawerView.filterLiveChannels(channels, group: "__all__", query: "")
        XCTAssertEqual(all.count, 5)

        let sportsOnly = SilkPlaylistDrawerView.filterLiveChannels(channels, group: "Sports", query: "")
        XCTAssertEqual(sportsOnly.map(\.id), ["ch-4", "ch-5"])

        let pinyinMatch = SilkPlaylistDrawerView.filterLiveChannels(channels, group: "__all__", query: "zhpd")
        XCTAssertEqual(pinyinMatch.map(\.id), ["ch-1"])

        let chineseMatch = SilkPlaylistDrawerView.filterLiveChannels(channels, group: "__all__", query: "体育")
        XCTAssertEqual(chineseMatch.map(\.id), ["ch-2"])
    }

    func testSmallWindowTopBarLayoutNeverOverlaps() {
        let compactBounds = CGRect(x: 0, y: 0, width: 640, height: 360)
        let frames = HUDTopBarLayoutEngine.solveFrames(
            bounds: compactBounds,
            leadingNatural: CGSize(width: 240, height: 28),
            centerNatural: CGSize(width: 180, height: 28),
            trailingNatural: CGSize(width: 120, height: 28),
            maxCenterWidth: 320
        )

        XCTAssertGreaterThan(frames.trailingFrame.width, 0)
        if let centerFrame = frames.centerFrame {
            XCTAssertLessThanOrEqual(
                centerFrame.maxX + HUDTopBarLayoutEngine.minimumInterGroupSpacing - 0.1,
                frames.trailingFrame.minX + 0.1
            )
            if let leadingFrame = frames.leadingFrame {
                XCTAssertLessThanOrEqual(leadingFrame.maxX, centerFrame.minX + 0.1)
            }
        }
    }

    // MARK: - 5. Kernel RenderView Callback & CancelOpen Contract

    func testMetalRenderViewFirstFrameCallbackAndCancelOpen() {
        let renderView = SilkMetalRenderView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        var fireCount = 0
        renderView.onFirstFrameRendered = {
            fireCount += 1
        }
        renderView.clear()
        XCTAssertEqual(fireCount, 0)

        let layer = SilkPlayerLayer(options: SilkPlayerOptions(), delegate: nil)
        layer.player.cancelOpen()
        layer.cancelOpen()
    }

    // MARK: - 6. Live Failover Context Preservation & Reconnect Contract

    func testFailoverAllFailedPreservesLiveContextTitleAndReconnectRouting() {
        let core = PlayerCore()
        let channels = makeTestChannels(count: 2)
        let ch = channels[0]
        let route1 = ch.streams[0]
        let route2 = ch.streams[1]

        core.setLivePlaybackContext(channel: ch, stream: route1, contextChannels: channels)
        core.prepareForLiveChannelOpen(channel: ch, initialStream: route1, freezeTailFrame: false)

        let token = core.liveSwitchGenerationToken
        core.applyLiveFailoverAllFailed(channel: ch, expectedToken: token)

        XCTAssertEqual(core.playbackState, .error)
        XCTAssertFalse(core.isPlaying)
        XCTAssertTrue(core.isLiveStream)
        XCTAssertTrue(core.hasLiveChannelContext)
        XCTAssertEqual(core.currentLiveChannel?.id, ch.id)
        XCTAssertEqual(core.mediaTitle, ch.name)

        var idlePlayTriggered = false
        core.onPlayRequestedWhenIdle = {
            idlePlayTriggered = true
        }
        core.togglePlayPause()
        XCTAssertTrue(idlePlayTriggered)

        var reconnectedChannelId: String?
        var reconnectedStreamId: String?
        core.onSwitchLiveChannel = { channel, stream, _ in
            reconnectedChannelId = channel.id
            reconnectedStreamId = stream?.id
        }
        core.reconnectCurrentStream()
        XCTAssertEqual(reconnectedChannelId, ch.id)
        XCTAssertEqual(reconnectedStreamId, route1.id)

        var updatedCh = ch
        updatedCh.lastSucceededStreamId = route2.id
        let notice = SilkLiveFailoverNotice(
            fromLabel: route1.label,
            fromReason: "超时",
            toStreamId: route2.id,
            toLabel: route2.label,
            attemptIndex: 1,
            totalAttempts: 2
        )
        core.applyLiveFailoverSuccess(
            channel: updatedCh,
            stream: route2,
            notice: notice,
            expectedToken: core.liveSwitchGenerationToken
        )
        XCTAssertEqual(core.currentLiveStream?.id, route2.id)
        XCTAssertEqual(core.currentLiveChannel?.lastSucceededStreamId, route2.id)
        XCTAssertEqual(core.mediaTitle, ch.name)
        if case let .liveChannel(channelName, lineName, _, _, _)? = core.activeOSD {
            XCTAssertEqual(channelName, ch.name)
            XCTAssertEqual(lineName, notice.osdMessage)
        } else {
            XCTFail("Expected failover OSD notice")
        }

        core.stop()
    }
}
