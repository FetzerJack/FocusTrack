import Foundation
@testable import FocusTrack

final class MockWorkspaceNotifier: WorkspaceNotifier {
    var running: [RunningAppInfo] = []

    private var onActivate: ((RunningAppInfo) -> Void)?
    private var onTerminate: ((RunningAppInfo) -> Void)?

    private(set) var startCount = 0
    private(set) var stopCount = 0

    func startObserving(
        onActivate: @escaping (RunningAppInfo) -> Void,
        onTerminate: @escaping (RunningAppInfo) -> Void
    ) {
        startCount += 1
        self.onActivate = onActivate
        self.onTerminate = onTerminate
    }

    func stopObserving() {
        stopCount += 1
        onActivate = nil
        onTerminate = nil
    }

    func runningApps() -> [RunningAppInfo] { running }

    // MARK: - Test triggers

    func activate(_ info: RunningAppInfo) { onActivate?(info) }
    func terminate(_ info: RunningAppInfo) { onTerminate?(info) }
}
