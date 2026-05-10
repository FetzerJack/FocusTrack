import XCTest
@testable import FocusTrack

final class PermissionsManagerTests: XCTestCase {

    private var ax: MockAXBridge!
    private var manager: PermissionsManager!

    override func setUp() {
        super.setUp()
        ax = MockAXBridge()
        ax.trusted = true
        manager = PermissionsManager(axBridge: ax)
    }

    override func tearDown() {
        manager.stop()
        manager = nil
        ax = nil
        super.tearDown()
    }

    // MARK: -

    func testInitialTrustReflectsBridge() {
        XCTAssertTrue(manager.isTrusted)

        ax.trusted = false
        let m2 = PermissionsManager(axBridge: ax)
        XCTAssertFalse(m2.isTrusted)
    }

    func testFlipPostsNotificationOnMain() {
        let exp = expectation(forNotification: PermissionsManager.trustStateChanged, object: nil) { _ in
            XCTAssertTrue(Thread.isMainThread, "notifications must be delivered on main")
            return true
        }

        ax.trusted = false
        manager._testPoll()

        wait(for: [exp], timeout: 1.0)
        XCTAssertFalse(manager.isTrusted)
    }

    func testNoSpuriousNotificationWhenStateUnchanged() {
        var fireCount = 0
        let token = NotificationCenter.default.addObserver(
            forName: PermissionsManager.trustStateChanged,
            object: nil,
            queue: .main
        ) { _ in fireCount += 1 }
        defer { NotificationCenter.default.removeObserver(token) }

        // Several polls with no state change.
        manager._testPoll()
        manager._testPoll()
        manager._testPoll()

        // Drain the main queue so any pending notifications land before assert.
        let drain = expectation(description: "drain main queue")
        DispatchQueue.main.async { drain.fulfill() }
        wait(for: [drain], timeout: 1.0)

        XCTAssertEqual(fireCount, 0)
    }

    func testStopHaltsPolling() {
        manager.start()
        manager.stop()
        // Calling _testPoll directly still works (poll() just checks state).
        // What we really verify: after stop(), the timer no longer ticks.
        // Since the mock timer is the real DispatchSourceTimer wrapped in
        // PermissionsManager, we can only assert by inspecting that
        // start() / stop() are idempotent and that subsequent state flips
        // do not auto-fire without calling _testPoll.
        var fireCount = 0
        let token = NotificationCenter.default.addObserver(
            forName: PermissionsManager.trustStateChanged,
            object: nil,
            queue: .main
        ) { _ in fireCount += 1 }
        defer { NotificationCenter.default.removeObserver(token) }

        ax.trusted = false
        // Wait briefly — if a tick were to fire, it'd happen within ~1.2s.
        let exp = expectation(description: "wait")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { exp.fulfill() }
        wait(for: [exp], timeout: 2.0)

        XCTAssertEqual(fireCount, 0, "stopped manager must not poll")
    }
}
