import XCTest
import GRDB
@testable import FocusTrack

final class SeedDataTests: XCTestCase {

    private var dbDir: URL!
    private var dbURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        dbDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FocusTrackTests-\(UUID().uuidString)")
        dbURL = dbDir.appendingPathComponent("focustrack.sqlite")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dbDir)
        try super.tearDownWithError()
    }

    func testSeedingProducesOneSettingsRowAndAllBuiltinRules() throws {
        let manager = try DatabaseManager(databaseURL: dbURL)

        try manager.dbQueue.read { db in
            let settingsCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM settings") ?? -1
            XCTAssertEqual(settingsCount, 1)

            let builtinCount = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM parse_rules WHERE is_builtin = 1"
            ) ?? -1
            XCTAssertEqual(builtinCount, BuiltinRules.all.count,
                           "every shipped builtin rule should land in the DB on first launch")
        }
    }

    func testBootstrappingTwiceIsIdempotent() throws {
        // Bootstrap = migrate + seed. Running both twice on the same queue
        // exercises the same idempotency surface as two DatabaseManager opens
        // without forcing GRDB to tear down and re-open the SQLite handle.
        let manager = try DatabaseManager(databaseURL: dbURL)

        try assertExpectedSeedState(in: manager.dbQueue)

        // Re-run migrations + seeding (the work bootstrap does on every launch).
        try Migrations.migrator.migrate(manager.dbQueue)
        try Seeder.seedIfNeeded(in: manager.dbQueue)

        // Counts must be unchanged — neither migrate nor seed should duplicate rows.
        try assertExpectedSeedState(in: manager.dbQueue)
    }

    private func assertExpectedSeedState(in dbQueue: GRDB.DatabaseQueue) throws {
        try dbQueue.read { db in
            let settingsCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM settings") ?? -1
            XCTAssertEqual(settingsCount, 1, "settings row should not be duplicated")

            let builtinCount = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM parse_rules WHERE is_builtin = 1"
            ) ?? -1
            XCTAssertEqual(builtinCount, BuiltinRules.all.count, "builtin rules should not be duplicated")
        }
    }

    func testSeededSettingsHaveDefaults() throws {
        let manager = try DatabaseManager(databaseURL: dbURL)
        let repo = AppSettingsRepository(manager.dbQueue)
        let settings = try XCTUnwrap(try repo.current())

        XCTAssertEqual(settings.id, AppSettings.singletonId)
        XCTAssertEqual(settings.idleTimeoutMinutes, 5)
        XCTAssertEqual(settings.idleHandlingMode, IdleHandlingMode.truncate.rawValue)
        XCTAssertEqual(settings.heartbeatIntervalSeconds, 5)
        XCTAssertEqual(settings.retentionDays, 90)
        XCTAssertTrue(settings.launchAtLogin)
        XCTAssertFalse(settings.showSecondsInSummaries)
    }
}
