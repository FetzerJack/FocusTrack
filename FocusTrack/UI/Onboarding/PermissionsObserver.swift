import Foundation
import Combine

/// SwiftUI-friendly wrapper around `PermissionsManager`. Mirrors the
/// `isTrusted` flag onto a `@Published` property so views can observe.
@MainActor
final class PermissionsObserver: ObservableObject {
    @Published private(set) var isTrusted: Bool

    private let manager: PermissionsManager
    private var token: NSObjectProtocol?

    init(manager: PermissionsManager) {
        self.manager = manager
        self.isTrusted = manager.isTrusted
        token = NotificationCenter.default.addObserver(
            forName: PermissionsManager.trustStateChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.isTrusted = self.manager.isTrusted
            }
        }
    }

    deinit {
        if let token = token { NotificationCenter.default.removeObserver(token) }
    }
}
