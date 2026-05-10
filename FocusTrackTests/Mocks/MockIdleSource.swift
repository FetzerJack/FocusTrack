import Foundation
@testable import FocusTrack

final class MockIdleSource: IdleSource {
    var seconds: TimeInterval = 0
    func secondsSinceLastInput() -> TimeInterval { seconds }
}
