import XCTest
@testable import FocusTrack

final class IdleMonitorTests: XCTestCase {

    private var idleSource: MockIdleSource!
    private var scheduler: MockIdleScheduler!
    private var sleeper: MockSleepNotifier!
    private var settings: MockAppSettingsLookup!
    private var sink: MockIdleSink!
    private var monitor: IdleMonitor!

    override func setUp() {
        super.setUp()
        idleSource = MockIdleSource()
        scheduler = MockIdleScheduler()
        sleeper = MockSleepNotifier()
        settings = MockAppSettingsLookup()
        sink = MockIdleSink()
        // Defaults: 5 minute threshold, truncate mode (matches AppSettings()).
        settings.settings = AppSettings()
        monitor = IdleMonitor(
            idleSource: idleSource,
            scheduler: scheduler,
            sleepNotifier: sleeper,
            settings: settings,
            sink: sink
        )
        monitor.start()
    }

    override func tearDown() {
        monitor.stop()
        super.tearDown()
    }

    // MARK: - Below-threshold

    func testBelowThresholdTickDoesNothing() {
        idleSource.seconds = 60  // 1 min, threshold 5 min
        scheduler.fire()
        XCTAssertTrue(sink.calls.isEmpty)
    }

    // MARK: - Truncate mode

    func testTruncateModeAppliesOnceWhenCrossing() {
        idleSource.seconds = 360  // 6 min idle, threshold 5 min
        scheduler.fire()

        XCTAssertEqual(sink.calls.count, 1)
        if case .truncate(let at) = sink.calls.first {
            XCTAssertEqual(at.timeIntervalSinceNow, -360, accuracy: 5,
                           "idleStart ≈ now - idleSeconds")
        } else {
            XCTFail("expected .truncate")
        }

        // Second tick still idle — must not re-apply.
        idleSource.seconds = 420
        scheduler.fire()
        XCTAssertEqual(sink.calls.count, 1, "second idle tick must not re-truncate")
    }

    func testTruncateModeUserReturnIsNoop() {
        // Cross threshold.
        idleSource.seconds = 360
        scheduler.fire()
        XCTAssertEqual(sink.calls.count, 1)

        // User returns.
        idleSource.seconds = 0
        scheduler.fire()
        XCTAssertEqual(sink.calls.count, 1, ".truncate mode emits nothing on return")
    }

    // MARK: - Include mode

    func testIncludeModeBeginsAndEnds() {
        settings.settings?.idleHandlingMode = IdleHandlingMode.include.rawValue

        idleSource.seconds = 360
        scheduler.fire()

        XCTAssertEqual(sink.calls.count, 1)
        if case .begin(let from) = sink.calls.first {
            XCTAssertEqual(from.timeIntervalSinceNow, -360, accuracy: 5)
        } else {
            XCTFail("expected .begin")
        }

        // User returns.
        idleSource.seconds = 0
        scheduler.fire()

        XCTAssertEqual(sink.calls.count, 2)
        if case .end(let at) = sink.calls.last {
            XCTAssertEqual(at.timeIntervalSinceNow, 0, accuracy: 1)
        } else {
            XCTFail("expected .end")
        }
    }

    // MARK: - Sleep / wake

    func testWillSleepInTruncateApplies() {
        sleeper.fireWillSleep()

        XCTAssertEqual(sink.calls.count, 1)
        if case .truncate(let at) = sink.calls.first {
            XCTAssertEqual(at.timeIntervalSinceNow, 0, accuracy: 1)
        } else {
            XCTFail("expected .truncate from willSleep")
        }
    }

    func testWillSleepInIncludeBegins() {
        settings.settings?.idleHandlingMode = IdleHandlingMode.include.rawValue
        sleeper.fireWillSleep()

        XCTAssertEqual(sink.calls.count, 1)
        if case .begin = sink.calls.first {} else { XCTFail("expected .begin") }
    }

    func testDidWakeResetsStateAndNextTickReassesses() {
        // Cross threshold — wasIdle = true.
        idleSource.seconds = 360
        scheduler.fire()
        XCTAssertEqual(sink.calls.count, 1)

        // Wake — wasIdle resets.
        sleeper.fireDidWake()

        // Now still idle on next tick — must re-apply (because wasIdle reset).
        idleSource.seconds = 360
        scheduler.fire()
        XCTAssertEqual(sink.calls.count, 2, "didWake reset state, next tick re-applies")
    }

    func testWillSleepDoesNotDoubleApplyIfAlreadyIdle() {
        idleSource.seconds = 360
        scheduler.fire()
        XCTAssertEqual(sink.calls.count, 1)

        sleeper.fireWillSleep()
        XCTAssertEqual(sink.calls.count, 1, "already idle; willSleep is a no-op")
    }

    // MARK: - Settings change between ticks

    func testSettingsAreReadFreshEachTick() {
        // Default 5-min threshold, idle 4 min → no apply.
        idleSource.seconds = 240
        scheduler.fire()
        XCTAssertEqual(sink.calls.count, 0)

        // User lowers threshold to 1 min between ticks.
        settings.settings?.idleTimeoutMinutes = 1
        scheduler.fire()
        XCTAssertEqual(sink.calls.count, 1, "next tick uses fresh settings")
    }

    // MARK: - Lifecycle

    func testStopHaltsScheduler() {
        XCTAssertEqual(scheduler.startCount, 1)
        XCTAssertEqual(sleeper.startCount, 1)

        monitor.stop()

        XCTAssertEqual(scheduler.stopCount, 1)
        XCTAssertEqual(sleeper.stopCount, 1)

        // Scheduler shouldn't fire after stop, but if it does — verify we
        // ignore by manually clearing then re-firing has no effect.
        idleSource.seconds = 360
        scheduler.fire()
        XCTAssertTrue(sink.calls.isEmpty, "stopped monitor must not emit even on stale fire")
    }
}
