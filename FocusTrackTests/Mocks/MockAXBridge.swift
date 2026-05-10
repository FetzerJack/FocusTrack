import Foundation
@testable import FocusTrack

final class MockAXBridge: AXBridge {
    var trusted = true
    var trustPromptCalls: [Bool] = []

    /// Title returned by `focusedWindowTitle(forPid:)`, keyed by pid.
    var titlesByPid: [pid_t: String] = [:]
    /// Front-most app reported by `frontmostApp()`.
    var frontmost: RunningAppInfo?

    /// Records callbacks installed by `FocusMonitor` so tests can fire them.
    private(set) var focusedWindowCallbacks: [pid_t: (pid_t) -> Void] = [:]
    private(set) var titleChangedCallbacks: [pid_t: (pid_t) -> Void] = [:]

    /// Handles ever returned, in install order. `removed` tracks which were
    /// passed back through `removeObserver` — leak detection in tests.
    private(set) var installed: [AXObserverHandle] = []
    private(set) var removed: [ObjectIdentifier] = []

    func isProcessTrusted() -> Bool { trusted }
    func requestTrust(prompt: Bool) -> Bool {
        trustPromptCalls.append(prompt)
        return trusted
    }

    func frontmostApp() -> RunningAppInfo? { frontmost }

    func focusedWindowTitle(forPid pid: pid_t) -> String? { titlesByPid[pid] }

    func installFocusedWindowObserver(
        pid: pid_t,
        callback: @escaping (pid_t) -> Void
    ) -> AXObserverHandle? {
        focusedWindowCallbacks[pid] = callback
        let handle = AXObserverHandle(notification: "FocusedWindow:\(pid)")
        installed.append(handle)
        return handle
    }

    func installTitleChangedObserver(
        pid: pid_t,
        callback: @escaping (pid_t) -> Void
    ) -> AXObserverHandle? {
        titleChangedCallbacks[pid] = callback
        let handle = AXObserverHandle(notification: "TitleChanged:\(pid)")
        installed.append(handle)
        return handle
    }

    func removeObserver(_ handle: AXObserverHandle) {
        removed.append(ObjectIdentifier(handle))
    }

    // MARK: - Test helpers

    func fireFocusedWindowChanged(pid: pid_t) { focusedWindowCallbacks[pid]?(pid) }
    func fireTitleChanged(pid: pid_t) { titleChangedCallbacks[pid]?(pid) }

    var unremovedHandleCount: Int { installed.count - removed.count }
}
