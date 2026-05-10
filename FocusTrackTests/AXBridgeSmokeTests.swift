import XCTest
@testable import FocusTrack

/// Sanity check that the real AX bridge is callable from a test process.
/// We do not assert on the trust value — CI may or may not have AX granted.
final class AXBridgeSmokeTests: XCTestCase {

    func testIsProcessTrustedDoesNotCrash() {
        let bridge = AXBridgeImpl()
        _ = bridge.isProcessTrusted()
    }

    func testFrontmostAppCallable() {
        let bridge = AXBridgeImpl()
        // May return nil under test runner (no NSWorkspace front-most). Just
        // assert the call shape.
        _ = bridge.frontmostApp()
    }

    func testTitleNormalizerStripsLeadingMarker() {
        XCTAssertEqual(TitleNormalizer.normalize("● file.ts"), "file.ts")
        XCTAssertEqual(TitleNormalizer.normalize("  ● ● file.ts"), "file.ts")
        XCTAssertEqual(TitleNormalizer.normalize("file.ts"), "file.ts")
        XCTAssertEqual(TitleNormalizer.normalize(""), "")
        XCTAssertEqual(TitleNormalizer.normalize("•   Untitled"), "Untitled")
    }
}
