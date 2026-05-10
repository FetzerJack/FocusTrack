import XCTest
import GRDB
@testable import FocusTrack

final class RetentionServiceTests: XCTestCase {

    private var dbDir: URL!
    private var dbURL: URL!
    private var manager: DatabaseManager!
    private var settings: MockAppSettingsLookup!
    private var fixedNow: Date!

    override func setUpWithError() throws {
        try super.setUpWithError()
        dbDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FocusTrackTests-\(UUID().uuidString)")
        dbURL = dbDir.appendingPathComponent("focustrack.sqlite")
        manager = try DatabaseManager(databaseURL: dbURL)
        settings = MockAppSettingsLookup()
        var s = AppSettings()
        s.retentionDays = 90
        settings.settings = s
        fixedNow = Date(timeIntervalSinceReferenceDate: 800_000_000)  // arbitrary fixed point
    }

    override func tearDownWithError() throws {
        manager = nil
        try? FileManager.default.removeItem(at: dbDir)
        try super.tearDownWithError()
    }

    private func service() -> RetentionService {
        RetentionService(dbQueue: manager.dbQueue, settings: settings) { [unowned self] in self.fixedNow }
    }

    private func insertSession(daysAgo: Int) throws {
        let start = Calendar.current.date(byAdding: .day, value: -daysAgo, to: fixedNow)!
        var s = Session(
            bundleId: "com.x",
            startedAt: Timestamp.format(start),
            endedAt: Timestamp.format(start.addingTimeInterval(60))
        )
        try manager.dbQueue.write { db in try s.insert(db) }
    }

    private func sessionCount() throws -> Int {
        try manager.dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sessions") ?? -1
        }
    }

    // MARK: -

    func testDeletesOnlyOlderThanRetention() throws {
        try insertSession(daysAgo: 30)
        try insertSession(daysAgo: 89)
        try insertSession(daysAgo: 91)
        try insertSession(daysAgo: 200)

        XCTAssertEqual(try sessionCount(), 4)
        let deleted = try service().runOnce()
        XCTAssertEqual(deleted, 2)
        XCTAssertEqual(try sessionCount(), 2)
    }

    func testIdempotent() throws {
        try insertSession(daysAgo: 5)
        try insertSession(daysAgo: 95)

        let svc = service()
        let first = try svc.runOnce()
        let second = try svc.runOnce()
        XCTAssertEqual(first, 1)
        XCTAssertEqual(second, 0)
        XCTAssertEqual(try sessionCount(), 1)
    }

    func testCustomRetentionDays() throws {
        var s = AppSettings()
        s.retentionDays = 7
        settings.settings = s

        try insertSession(daysAgo: 6)
        try insertSession(daysAgo: 10)

        let deleted = try service().runOnce()
        XCTAssertEqual(deleted, 1)
        XCTAssertEqual(try sessionCount(), 1)
    }

    func testNoOpWhenNothingExpired() throws {
        try insertSession(daysAgo: 1)
        let deleted = try service().runOnce()
        XCTAssertEqual(deleted, 0)
        XCTAssertEqual(try sessionCount(), 1)
    }
}
