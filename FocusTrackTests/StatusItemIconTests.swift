import XCTest
@testable import FocusTrack

/// Pure state-resolver coverage. The StatusItemController itself is wired
/// to AppKit + the real NSApp event loop, which we don't unit-test.
final class StatusItemIconTests: XCTestCase {

    func testUntrustedAlwaysError() {
        XCTAssertEqual(StatusItemIcon.resolveIconState(trusted: false, paused: false, hasOpenSession: false), .error)
        XCTAssertEqual(StatusItemIcon.resolveIconState(trusted: false, paused: true, hasOpenSession: false), .error)
        XCTAssertEqual(StatusItemIcon.resolveIconState(trusted: false, paused: false, hasOpenSession: true), .error)
        XCTAssertEqual(StatusItemIcon.resolveIconState(trusted: false, paused: true, hasOpenSession: true), .error)
    }

    func testTrustedPausedIsInactive() {
        XCTAssertEqual(StatusItemIcon.resolveIconState(trusted: true, paused: true, hasOpenSession: false), .inactive)
        XCTAssertEqual(StatusItemIcon.resolveIconState(trusted: true, paused: true, hasOpenSession: true), .inactive)
    }

    func testTrustedRunningWithOpenSessionIsActive() {
        XCTAssertEqual(StatusItemIcon.resolveIconState(trusted: true, paused: false, hasOpenSession: true), .active)
    }

    func testTrustedRunningWithoutOpenSessionIsInactive() {
        XCTAssertEqual(StatusItemIcon.resolveIconState(trusted: true, paused: false, hasOpenSession: false), .inactive)
    }

    func testImageIsTemplateForAllStates() {
        for state in [StatusItemIcon.IconState.inactive, .active, .error] {
            XCTAssertTrue(StatusItemIcon.image(for: state).isTemplate, "image for \(state) must be template")
        }
    }
}
