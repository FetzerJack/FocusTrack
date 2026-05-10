import XCTest
@testable import FocusTrack

final class FocusMonitorTests: XCTestCase {

    private var ax: MockAXBridge!
    private var workspace: MockWorkspaceNotifier!
    private var heartbeat: MockHeartbeatScheduler!
    private var tracked: MockTrackedAppLookup!
    private var settings: MockAppSettingsLookup!
    private var emitted: [FocusEvent]!
    private var monitor: FocusMonitor!

    private let xcodePid: pid_t = 1001
    private let xcodeBundle = "com.apple.dt.Xcode"
    private let mailPid: pid_t = 2002
    private let mailBundle = "com.apple.mail"

    override func setUp() {
        super.setUp()
        ax = MockAXBridge()
        workspace = MockWorkspaceNotifier()
        heartbeat = MockHeartbeatScheduler()
        tracked = MockTrackedAppLookup()
        settings = MockAppSettingsLookup()
        emitted = []

        tracked.allow(xcodeBundle)
        // Mail intentionally NOT in allowlist.

        // Override the pid → bundleId resolver so AX observer fires can
        // resolve without a real running NSRunningApplication.
        NSRunningApplicationAdapter.bundleIdResolver = { [weak self] pid in
            guard let self = self else { return nil }
            switch pid {
            case self.xcodePid: return self.xcodeBundle
            case self.mailPid: return self.mailBundle
            default: return nil
            }
        }

        monitor = FocusMonitor(
            axBridge: ax,
            workspace: workspace,
            heartbeat: heartbeat,
            trackedApps: tracked,
            settings: settings,
            onFocusChange: { [weak self] event in self?.emitted.append(event) }
        )
        monitor.start()
    }

    override func tearDown() {
        monitor?.stop()
        // Restore default resolver to avoid leaking test state to other suites.
        NSRunningApplicationAdapter.bundleIdResolver = { pid in
            NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        }
        super.tearDown()
    }

    // MARK: - Allowlist gating

    func testAllowlistedAppActivationEmitsOnce() {
        ax.titlesByPid[xcodePid] = "Hello.swift — MyProject"
        workspace.activate(.init(pid: xcodePid, bundleId: xcodeBundle))

        XCTAssertEqual(emitted.count, 1)
        XCTAssertEqual(emitted.first?.bundleId, xcodeBundle)
        XCTAssertEqual(emitted.first?.windowTitle, "Hello.swift — MyProject")
    }

    func testNonAllowlistedAppActivationDoesNotEmit() {
        ax.titlesByPid[mailPid] = "Inbox"
        workspace.activate(.init(pid: mailPid, bundleId: mailBundle))

        XCTAssertEqual(emitted.count, 0)
    }

    func testDisabledTrackedAppDoesNotEmit() {
        tracked.allow(xcodeBundle, enabled: false)
        ax.titlesByPid[xcodePid] = "Hello.swift"
        workspace.activate(.init(pid: xcodePid, bundleId: xcodeBundle))

        XCTAssertEqual(emitted.count, 0)
    }

    // MARK: - Dedup

    func testSameWindowSeenTwiceEmitsOnce() {
        ax.titlesByPid[xcodePid] = "Hello.swift"
        workspace.activate(.init(pid: xcodePid, bundleId: xcodeBundle))
        ax.fireTitleChanged(pid: xcodePid)

        XCTAssertEqual(emitted.count, 1)
    }

    func testLeadingBulletDoesNotProduceNewEmission() {
        ax.titlesByPid[xcodePid] = "Hello.swift"
        workspace.activate(.init(pid: xcodePid, bundleId: xcodeBundle))

        // Editor marks file as modified — title gains a leading "● ".
        ax.titlesByPid[xcodePid] = "● Hello.swift"
        ax.fireTitleChanged(pid: xcodePid)

        XCTAssertEqual(emitted.count, 1, "modified marker should normalize to same title")
    }

    func testDifferentTitleEmitsAgain() {
        ax.titlesByPid[xcodePid] = "Hello.swift"
        workspace.activate(.init(pid: xcodePid, bundleId: xcodeBundle))

        ax.titlesByPid[xcodePid] = "Goodbye.swift"
        ax.fireTitleChanged(pid: xcodePid)

        XCTAssertEqual(emitted.count, 2)
        XCTAssertEqual(emitted.last?.windowTitle, "Goodbye.swift")
    }

    func testEmptyTitleEmits() {
        ax.titlesByPid[xcodePid] = ""
        workspace.activate(.init(pid: xcodePid, bundleId: xcodeBundle))

        XCTAssertEqual(emitted.count, 1)
        XCTAssertEqual(emitted.first?.windowTitle, "")
    }

    // MARK: - Lifecycle

    func testStopRemovesObserversAndSilencesEmissions() {
        ax.titlesByPid[xcodePid] = "Hello.swift"
        workspace.activate(.init(pid: xcodePid, bundleId: xcodeBundle))
        XCTAssertEqual(emitted.count, 1)
        XCTAssertEqual(ax.unremovedHandleCount, 2, "focused + title observers installed")

        monitor.stop()

        XCTAssertEqual(ax.unremovedHandleCount, 0, "all AX observers removed on stop")
        XCTAssertEqual(workspace.stopCount, 1)

        // Subsequent fires must not emit.
        ax.fireTitleChanged(pid: xcodePid)
        XCTAssertEqual(emitted.count, 1)
    }

    func testTerminationRemovesObserversForThatPid() {
        ax.titlesByPid[xcodePid] = "Hello.swift"
        workspace.activate(.init(pid: xcodePid, bundleId: xcodeBundle))
        XCTAssertEqual(ax.unremovedHandleCount, 2)

        workspace.terminate(.init(pid: xcodePid, bundleId: xcodeBundle))

        XCTAssertEqual(ax.unremovedHandleCount, 0, "observers for terminated pid cleaned up")
    }

    func testReactivationDoesNotDoubleInstallObservers() {
        ax.titlesByPid[xcodePid] = "Hello.swift"
        workspace.activate(.init(pid: xcodePid, bundleId: xcodeBundle))
        let firstInstalled = ax.installed.count

        workspace.activate(.init(pid: xcodePid, bundleId: xcodeBundle))

        XCTAssertEqual(ax.installed.count, firstInstalled, "second activation reuses observers")
    }

    func testStartInstallsObserversOnAlreadyRunningAllowlistedApps() {
        // Reset and re-create with a running app present at start.
        monitor.stop()
        emitted.removeAll()
        workspace.running = [.init(pid: xcodePid, bundleId: xcodeBundle)]
        ax.titlesByPid[xcodePid] = "Hello.swift"

        monitor.start()
        ax.fireTitleChanged(pid: xcodePid)

        XCTAssertEqual(emitted.count, 1, "title-changed fired on app whose observer was installed at start()")
    }

    // MARK: - Pause / resume

    func testPauseSuppressesEmissions() {
        ax.titlesByPid[xcodePid] = "Hello.swift"
        workspace.activate(.init(pid: xcodePid, bundleId: xcodeBundle))
        XCTAssertEqual(emitted.count, 1)

        monitor.pause()
        ax.titlesByPid[xcodePid] = "Goodbye.swift"
        ax.fireTitleChanged(pid: xcodePid)
        XCTAssertEqual(emitted.count, 1, "paused monitor must not emit")

        monitor.resume()
        ax.fireTitleChanged(pid: xcodePid)
        XCTAssertEqual(emitted.count, 2)
    }

    // MARK: - Heartbeat

    func testHeartbeatEmitsWhenFrontmostStateChanges() {
        // Start with no focus emitted yet.
        ax.frontmost = .init(pid: xcodePid, bundleId: xcodeBundle)
        ax.titlesByPid[xcodePid] = "Hello.swift"

        heartbeat.fire()
        XCTAssertEqual(emitted.count, 1)

        heartbeat.fire()
        XCTAssertEqual(emitted.count, 1, "second heartbeat with same state is dedup'd")
    }

    func testHeartbeatIgnoresNonAllowlistedFrontmost() {
        ax.frontmost = .init(pid: mailPid, bundleId: mailBundle)
        ax.titlesByPid[mailPid] = "Inbox"

        heartbeat.fire()
        XCTAssertEqual(emitted.count, 0)
    }
}
