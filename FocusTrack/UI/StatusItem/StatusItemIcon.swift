import AppKit

enum StatusItemIcon {
    enum IconState: Equatable {
        case inactive
        case active
        case error
    }

    /// Pure resolver. Tested in StatusItemIconTests; do not change without
    /// updating the matrix in the test.
    static func resolveIconState(
        trusted: Bool,
        paused: Bool,
        hasOpenSession: Bool
    ) -> IconState {
        if !trusted { return .error }
        if paused { return .inactive }
        return hasOpenSession ? .active : .inactive
    }

    /// SF Symbol-backed template image so the menu bar tints it correctly
    /// for light + dark.
    static func image(for state: IconState) -> NSImage {
        let symbolName: String
        let accessibilityDescription: String
        switch state {
        case .inactive:
            symbolName = "clock"
            accessibilityDescription = "FocusTrack — idle"
        case .active:
            symbolName = "clock.badge.fill"
            accessibilityDescription = "FocusTrack — tracking"
        case .error:
            symbolName = "exclamationmark.triangle.fill"
            accessibilityDescription = "FocusTrack — accessibility permission required"
        }
        let image = NSImage(
            systemSymbolName: symbolName,
            accessibilityDescription: accessibilityDescription
        ) ?? NSImage()
        image.isTemplate = true
        return image
    }
}
