import Foundation
import AppKit

/// Abstracts `NSWorkspace`'s app activation / termination notifications and
/// the `runningApplications` snapshot so `FocusMonitor` can be unit-tested
/// against a mock.
protocol WorkspaceNotifier: AnyObject {
    func startObserving(
        onActivate: @escaping (RunningAppInfo) -> Void,
        onTerminate: @escaping (RunningAppInfo) -> Void
    )
    func stopObserving()
    func runningApps() -> [RunningAppInfo]
}

final class NSWorkspaceNotifier: WorkspaceNotifier {
    private var observers: [NSObjectProtocol] = []

    func startObserving(
        onActivate: @escaping (RunningAppInfo) -> Void,
        onTerminate: @escaping (RunningAppInfo) -> Void
    ) {
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { note in
            if let info = Self.appInfo(from: note) {
                onActivate(info)
            }
        })
        observers.append(center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { note in
            if let info = Self.appInfo(from: note) {
                onTerminate(info)
            }
        })
    }

    func stopObserving() {
        let center = NSWorkspace.shared.notificationCenter
        for token in observers { center.removeObserver(token) }
        observers.removeAll()
    }

    func runningApps() -> [RunningAppInfo] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard let bundleId = app.bundleIdentifier else { return nil }
            return RunningAppInfo(pid: app.processIdentifier, bundleId: bundleId)
        }
    }

    private static func appInfo(from note: Notification) -> RunningAppInfo? {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bundleId = app.bundleIdentifier else { return nil }
        return RunningAppInfo(pid: app.processIdentifier, bundleId: bundleId)
    }
}
