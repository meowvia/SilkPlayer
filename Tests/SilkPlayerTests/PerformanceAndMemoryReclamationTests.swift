import XCTest
@testable import SilkPlayer
import SilkCoreKit

final class PerformanceAndMemoryReclamationTests: XCTestCase {
    func testPacketQueueFIFOBehaviorCompactionAndDrain() {
        var queue = SilkPacketQueue<Int>()
        XCTAssertTrue(queue.isEmpty)
        XCTAssertEqual(queue.count, 0)
        XCTAssertNil(queue.first)
        XCTAssertNil(queue.last)
        XCTAssertNil(queue.dequeue())

        for i in 0..<200 {
            queue.append(i)
        }
        XCTAssertEqual(queue.count, 200)
        XCTAssertEqual(queue.first, 0)
        XCTAssertEqual(queue.last, 199)

        // Dequeue 150 elements to trigger head-cursor compaction without losing order.
        for expected in 0..<150 {
            XCTAssertEqual(queue.dequeue(), expected)
        }
        XCTAssertEqual(queue.count, 50)
        XCTAssertEqual(queue.first, 150)
        XCTAssertEqual(queue.last, 199)

        // Append another batch and verify continuous FIFO ordering.
        for i in 200..<230 {
            queue.append(i)
        }
        XCTAssertEqual(queue.count, 80)

        var drained: [Int] = []
        queue.drain { drained.append($0) }
        XCTAssertEqual(drained, Array(150..<230))
        XCTAssertTrue(queue.isEmpty)
        XCTAssertEqual(queue.count, 0)
        XCTAssertNil(queue.first)
        XCTAssertNil(queue.last)
    }

    func testAudioSoftLimiterFastPathAndPeakClamping() {
        // Below 0.80 threshold: fast path leaves samples bit-for-bit untouched.
        let originalQuiet: [Float] = [-0.75, -0.4, 0.0, 0.25, 0.79]
        var quiet = originalQuiet
        SilkPlayerEngine.applyAudioSoftLimiterForTesting(samples: &quiet)
        XCTAssertEqual(quiet, originalQuiet)

        // Above 0.90 threshold: smoothly compresses peaks within [-1.0, 1.0].
        var hot: [Float] = [-3.0, -1.2, -0.5, 0.0, 0.5, 0.95, 2.5]
        SilkPlayerEngine.applyAudioSoftLimiterForTesting(samples: &hot)
        for sample in hot {
            XCTAssertTrue(sample.isFinite)
            XCTAssertLessThanOrEqual(abs(sample), 1.0)
        }
        XCTAssertLessThan(hot[0], -0.9)
        XCTAssertEqual(hot[2], -0.5, accuracy: 1e-6)
        XCTAssertEqual(hot[3], 0.0, accuracy: 1e-6)
        XCTAssertEqual(hot[4], 0.5, accuracy: 1e-6)
        XCTAssertGreaterThan(hot[6], 0.9)
    }

    func testSharedURLSessionsSeparationAndIsolation() {
        let standard = SilkSharedURLSessions.standard
        let insecure = SilkSharedURLSessions.insecureTLS
        XCTAssertTrue(standard !== insecure)
        XCTAssertTrue(SilkSharedURLSessions.session(allowInsecureTLS: false) === standard)
        XCTAssertTrue(SilkSharedURLSessions.session(allowInsecureTLS: true) === insecure)

        XCTAssertEqual(standard.configuration.httpMaximumConnectionsPerHost, 6)
        XCTAssertEqual(insecure.configuration.httpMaximumConnectionsPerHost, 6)
        XCTAssertFalse(standard.configuration.httpShouldSetCookies)
        XCTAssertFalse(insecure.configuration.httpShouldSetCookies)
        XCTAssertNil(standard.configuration.urlCache)
        XCTAssertNil(insecure.configuration.urlCache)
    }

    @MainActor
    func testThumbnailEngineTrimMemoryClearsIdleState() {
        let engine = SilkThumbnailEngine.shared
        engine.trimMemory()
        XCTAssertNil(engine.activeThumbnail)
        XCTAssertEqual(engine.activeThumbnailTime, -1.0)
    }

    @MainActor
    func testPlayerCoreTrimMemoryForMemoryPressureSafeWhenIdle() {
        let key = SubtitleCacheKey(text: "__trim_test__", fontSize: 18, maxWidth: 640)
        SubtitleImageCache.shared.set(NSImage(size: NSSize(width: 8, height: 8)), for: key)
        XCTAssertNotNil(SubtitleImageCache.shared.image(for: key))

        let core = PlayerCore()
        core.trimMemoryForMemoryPressure()
        XCTAssertFalse(core.isPlaying)
        XCTAssertNil(SubtitleImageCache.shared.image(for: key))
        core.stop(resetUI: false)
    }
}
