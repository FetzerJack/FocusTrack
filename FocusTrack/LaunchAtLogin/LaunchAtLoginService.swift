import Foundation
import ServiceManagement
import os

/// Wraps `SMAppService.mainApp` (macOS 13+). Requires the app to be in
/// `/Applications` for `register()` to succeed reliably; the failure
/// surface is exposed to the General settings UI so we can show a helpful
/// alert when registration is denied.
final class LaunchAtLoginService {

    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "settings")

    var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    enum LaunchAtLoginError: LocalizedError {
        case registerFailed(Error)
        case unregisterFailed(Error)
        case requiresApplicationsFolder

        var errorDescription: String? {
            switch self {
            case .registerFailed(let e):
                return "Couldn't enable launch at login: \(e.localizedDescription)"
            case .unregisterFailed(let e):
                return "Couldn't disable launch at login: \(e.localizedDescription)"
            case .requiresApplicationsFolder:
                return "Move FocusTrack to /Applications to enable launch at login."
            }
        }
    }

    func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            do {
                try service.register()
                logger.info("launch at login enabled")
            } catch {
                if !Bundle.main.bundlePath.hasPrefix("/Applications") {
                    throw LaunchAtLoginError.requiresApplicationsFolder
                }
                throw LaunchAtLoginError.registerFailed(error)
            }
        } else {
            do {
                try service.unregister()
                logger.info("launch at login disabled")
            } catch {
                throw LaunchAtLoginError.unregisterFailed(error)
            }
        }
    }
}
