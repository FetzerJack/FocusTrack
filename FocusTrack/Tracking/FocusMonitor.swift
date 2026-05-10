import Foundation
import AppKit
import os

/// Hybrid focus tracker: AX-event-driven for primary detection, with a
/// repeating heartbeat that catches missed notifications. See spec §5.1.
///
/// Threading: all observer callbacks and the heartbeat handler fire on the
/// main run loop, so internal state is touched only from the main thread.
final class FocusMonitor {

    private let axBridge: AXBridge
    private let workspace: WorkspaceNotifier
    private let heartbeat: HeartbeatScheduler
    private let trackedApps: TrackedAppLookup
    private let settings: AppSettingsLookup
    private let onFocusChange: (FocusEvent) -> Void
    private let onLostFocus: (() -> Void)?
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "tracking")

    private struct AppObservers {
        let focused: AXObserverHandle
        let title: AXObserverHandle
    }

    private var observers: [pid_t: AppObservers] = [:]
    private var lastEmitted: (bundleId: String, normalizedTitle: String)?
    private var started = false
    private var paused = false

    /// True when the user is currently focused on an allowlisted app.
    /// `StatusItemController` reads this to decide whether to render the
    /// "active" icon. Mutated only on the main thread.
    private(set) var hasOpenSession: Bool = false

    /// Posted (no userInfo) when `hasOpenSession` flips. Coarse-grained on
    /// purpose — `onFocusChange` is too granular for status-icon updates.
    static let openSessionStateChanged = Notification.Name("FocusTrack.FocusMonitor.openSessionStateChanged")

    init(
        axBridge: AXBridge,
        workspace: WorkspaceNotifier,
        heartbeat: HeartbeatScheduler,
        trackedApps: TrackedAppLookup,
        settings: AppSettingsLookup,
        onFocusChange: @escaping (FocusEvent) -> Void,
        onLostFocus: (() -> Void)? = nil
    ) {
        self.axBridge = axBridge
        self.workspace = workspace
        self.heartbeat = heartbeat
        self.trackedApps = trackedApps
        self.settings = settings
        self.onFocusChange = onFocusChange
        self.onLostFocus = onLostFocus
    }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true

        workspace.startObserving(
            onActivate: { [weak self] info in self?.handleAppActivation(info) },
            onTerminate: { [weak self] info in self?.handleAppTermination(info) }
        )

        // Catch already-running allowlisted apps that won't fire activation.
        for app in workspace.runningApps() where isAllowlisted(app.bundleId) {
            installObservers(for: app)
        }

        let interval = TimeInterval(currentHeartbeatInterval())
        heartbeat.start(interval: interval) { [weak self] in self?.handleHeartbeat() }
    }

    func stop() {
        guard started else { return }
        started = false
        heartbeat.stop()
        workspace.stopObserving()
        for (_, handles) in observers {
            axBridge.removeObserver(handles.focused)
            axBridge.removeObserver(handles.title)
        }
        observers.removeAll()
        lastEmitted = nil
        setHasOpenSession(false)
    }

    func pause() {
        paused = true
        setHasOpenSession(false)
        // Same reasoning as onLostFocus: pause finalizes the open session
        // externally, so the dedup memo would otherwise prevent the next
        // resume+activation from opening a new session for the same window.
        lastEmitted = nil
    }
    func resume() { paused = false }

    // MARK: - Workspace events

    private func handleAppActivation(_ info: RunningAppInfo) {
        guard !paused else {
            setHasOpenSession(false)
            return
        }
        let allowed = isAllowlisted(info.bundleId)
        if !allowed, hasOpenSession {
            // User actively switched FROM allowlisted TO non-allowlisted.
            // Close the open session AND clear the dedup memo — otherwise
            // returning to the same window later would silently dedup
            // against the just-closed session and never reopen one.
            onLostFocus?()
            lastEmitted = nil
        }
        setHasOpenSession(allowed)
        guard allowed else { return }
        installObservers(for: info)
        emitCurrentFocus(pid: info.pid, bundleId: info.bundleId)
    }

    private func handleAppTermination(_ info: RunningAppInfo) {
        guard let handles = observers.removeValue(forKey: info.pid) else { return }
        axBridge.removeObserver(handles.focused)
        axBridge.removeObserver(handles.title)
    }

    // MARK: - AX observer fires

    private func handleObserverFire(pid: pid_t) {
        // Defensive: AX callbacks can race with stop() — observer removal is
        // not synchronous in all cases. Drop any fire that arrives after
        // stop() so we don't reopen a session on a torn-down monitor.
        guard started, !paused else { return }
        guard let app = NSRunningApplicationAdapter.bundleId(forPid: pid),
              isAllowlisted(app) else { return }
        emitCurrentFocus(pid: pid, bundleId: app)
    }

    // MARK: - Heartbeat

    private func handleHeartbeat() {
        guard !paused, started else { return }
        guard let front = axBridge.frontmostApp(), isAllowlisted(front.bundleId) else { return }
        emitCurrentFocus(pid: front.pid, bundleId: front.bundleId)
    }

    /// Internal hook used by tests to fire the heartbeat synchronously.
    func _testFireHeartbeat() { handleHeartbeat() }

    // MARK: - Emission

    private func emitCurrentFocus(pid: pid_t, bundleId: String) {
        let raw = axBridge.focusedWindowTitle(forPid: pid) ?? ""
        let normalized = TitleNormalizer.normalize(raw)
        if let last = lastEmitted,
           last.bundleId == bundleId,
           last.normalizedTitle == normalized {
            return
        }
        lastEmitted = (bundleId, normalized)
        onFocusChange(FocusEvent(bundleId: bundleId, windowTitle: raw, timestamp: Date()))
    }

    // MARK: - Helpers

    private func installObservers(for app: RunningAppInfo) {
        guard observers[app.pid] == nil else { return }
        let focused = axBridge.installFocusedWindowObserver(pid: app.pid) { [weak self] pid in
            self?.handleObserverFire(pid: pid)
        }
        let title = axBridge.installTitleChangedObserver(pid: app.pid) { [weak self] pid in
            self?.handleObserverFire(pid: pid)
        }
        guard let focused = focused, let title = title else {
            if let f = focused { axBridge.removeObserver(f) }
            if let t = title { axBridge.removeObserver(t) }
            logger.warning("Failed to install AX observers for pid \(app.pid)")
            return
        }
        observers[app.pid] = AppObservers(focused: focused, title: title)
    }

    private func isAllowlisted(_ bundleId: String) -> Bool {
        do {
            return try trackedApps.findByBundleId(bundleId)?.enabled == true
        } catch {
            logger.error("Allowlist lookup failed: \(error.localizedDescription)")
            return false
        }
    }

    private func currentHeartbeatInterval() -> Int {
        do {
            return try settings.current()?.heartbeatIntervalSeconds ?? 5
        } catch {
            logger.error("Settings lookup failed: \(error.localizedDescription)")
            return 5
        }
    }

    private func setHasOpenSession(_ value: Bool) {
        guard hasOpenSession != value else { return }
        hasOpenSession = value
        NotificationCenter.default.post(name: FocusMonitor.openSessionStateChanged, object: self)
    }
}

/// Tiny seam over `NSRunningApplication` so the AX observer-fire path can
/// resolve a pid → bundleId without coupling FocusMonitor to AppKit in tests
/// that exercise the workspace path. (Tests bypass observer fires entirely
/// by going through the WorkspaceNotifier mock.)
enum NSRunningApplicationAdapter {
    static var bundleIdResolver: (pid_t) -> String? = { pid in
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

    static func bundleId(forPid pid: pid_t) -> String? {
        bundleIdResolver(pid)
    }
}
