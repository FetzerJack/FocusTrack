import XCTest
@testable import FocusTrack

/// Placeholder smoke test. Real coverage lives in DatabaseTests / SeedDataTests.
final class FocusTrackSmokeTests: XCTestCase {
    func testTimestampFormatRoundtrips() throws {
        let now = Timestamp.now()
        XCTAssertNotNil(Timestamp.parse(now))
    }
}
