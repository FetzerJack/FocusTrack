import Foundation
@testable import FocusTrack

final class MockTrackedAppLookup: TrackedAppLookup {
    var apps: [String: TrackedApp] = [:]
    var error: Error?

    func findByBundleId(_ bundleId: String) throws -> TrackedApp? {
        if let error = error { throw error }
        return apps[bundleId]
    }

    func allow(_ bundleId: String, displayName: String = "Test", enabled: Bool = true) {
        apps[bundleId] = TrackedApp(bundleId: bundleId, displayName: displayName, enabled: enabled)
    }
}

final class MockAppSettingsLookup: AppSettingsLookup {
    var settings: AppSettings? = AppSettings()
    func current() throws -> AppSettings? { settings }
}
