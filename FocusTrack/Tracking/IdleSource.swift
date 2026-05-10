import Foundation
import CoreGraphics

protocol IdleSource: AnyObject {
    /// Seconds since the last user input on the combined session state
    /// (keyboard + mouse + tablet, system-wide).
    func secondsSinceLastInput() -> TimeInterval
}

final class CGEventIdleSource: IdleSource {
    func secondsSinceLastInput() -> TimeInterval {
        // `.combinedSessionState` covers the union of HID input event types.
        // Passing `.null` as the eventType requests the "any event" reading.
        return CGEventSource.secondsSinceLastEventType(
            .combinedSessionState,
            eventType: CGEventType(rawValue: ~0)!
        )
    }
}
