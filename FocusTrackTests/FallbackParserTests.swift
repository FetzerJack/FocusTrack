import XCTest
@testable import FocusTrack

final class FallbackParserTests: XCTestCase {

    private let parser = FallbackParser()

    // MARK: - Separator splitting

    func testEmDashSplit() {
        XCTAssertEqual(parser.parse("file.swift — MyProject"), "file.swift")
    }

    func testEnDashSplit() {
        XCTAssertEqual(parser.parse("file.swift – MyProject"), "file.swift")
    }

    func testHyphenSplit() {
        XCTAssertEqual(parser.parse("file.swift - MyProject"), "file.swift")
    }

    func testPipeSplit() {
        XCTAssertEqual(parser.parse("file.swift | MyProject"), "file.swift")
    }

    func testDoubleColonSplit() {
        XCTAssertEqual(parser.parse("file.swift :: MyProject"), "file.swift")
    }

    // MARK: - Match precedence

    func testFileExtensionWinsOverLongerSegment() {
        // Longer segment "Some Project Name" comes second; file extension wins.
        XCTAssertEqual(parser.parse("a.swift — Some Project Name Here"), "a.swift")
    }

    func testPathLikeSegmentMatchesWhenNoExtensionHits() {
        XCTAssertEqual(parser.parse("Project | /Users/me/repo"), "/Users/me/repo")
    }

    func testLongestSegmentFallbackWhenNoExtensionOrPath() {
        // No extension, no path. Longest non-generic segment wins.
        XCTAssertEqual(parser.parse("X — Acme Corp"), "Acme Corp")
    }

    // MARK: - Reject cases

    func testGenericTitleReturnsNil() {
        XCTAssertNil(parser.parse("Untitled"))
        XCTAssertNil(parser.parse("New Tab"))
        XCTAssertNil(parser.parse("Window"))
    }

    func testNoSeparatorReturnsNil() {
        XCTAssertNil(parser.parse("just a title"))
    }

    func testEmptyReturnsNil() {
        XCTAssertNil(parser.parse(""))
        XCTAssertNil(parser.parse("   "))
    }

    func testTooShortSegmentsReturnNil() {
        XCTAssertNil(parser.parse("ab — cd"))  // both ≤2 chars after split
    }
}
