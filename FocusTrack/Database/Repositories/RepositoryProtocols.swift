import Foundation

/// Minimal protocol surface used by the tracking layer. Defined here (not on
/// the repos themselves in Pass 1) so tracking code can be unit-tested
/// against in-memory mocks without touching the GRDB-backed implementations.
protocol TrackedAppLookup {
    func findByBundleId(_ bundleId: String) throws -> TrackedApp?
}

protocol AppSettingsLookup {
    func current() throws -> AppSettings?
}

extension TrackedAppRepository: TrackedAppLookup {}
extension AppSettingsRepository: AppSettingsLookup {}
