import Foundation
@testable import FocusTrack

final class MockIdleSink: IdleSink {
    enum Call: Equatable {
        case truncate(at: Date)
        case begin(from: Date)
        case end(at: Date)
    }
    private(set) var calls: [Call] = []

    func applyIdleTruncation(at idleStart: Date) { calls.append(.truncate(at: idleStart)) }
    func beginIdleAccumulation(from idleStart: Date) { calls.append(.begin(from: idleStart)) }
    func endIdleAccumulation(at idleEnd: Date) { calls.append(.end(at: idleEnd)) }
}
