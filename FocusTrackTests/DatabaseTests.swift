import XCTest
import GRDB
@testable import FocusTrack

final class DatabaseTests: XCTestCase {

    private var dbDir: URL!
    private var dbURL: URL!
    private var manager: DatabaseManager!

    override func setUpWithError() throws {
        try super.setUpWithError()
        dbDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FocusTrackTests-\(UUID().uuidString)")
        dbURL = dbDir.appendingPathComponent("focustrack.sqlite")
        manager = try DatabaseManager(databaseURL: dbURL)
    }

    override func tearDownWithError() throws {
        manager = nil
        try? FileManager.default.removeItem(at: dbDir)
        try super.tearDownWithError()
    }

    // MARK: - Migration

    func testMigrationCreatesAllTables() throws {
        try manager.dbQueue.read { db in
            for table in ["tracked_apps", "parse_rules", "projects", "sessions", "settings"] {
                XCTAssertTrue(try db.tableExists(table), "table \(table) should exist")
            }
        }
    }

    func testParseRulesHasBundleIdPatternColumn() throws {
        try manager.dbQueue.read { db in
            let columns = try db.columns(in: "parse_rules").map(\.name)
            XCTAssertTrue(columns.contains("bundle_id_pattern"))
        }
    }

    // MARK: - Round-trip

    func testTrackedAppRoundTripAndSoftDelete() throws {
        let repo = TrackedAppRepository(manager.dbQueue)
        let app = TrackedApp(bundleId: "com.example.test", displayName: "Test App")
        try repo.insert(app)

        let fetched = try repo.fetchById(app.id)
        XCTAssertEqual(fetched, app)
        XCTAssertEqual(try repo.findByBundleId("com.example.test")?.id, app.id)

        try repo.softDelete(app.id)
        XCTAssertNil(try repo.fetchById(app.id))
        XCTAssertNil(try repo.findByBundleId("com.example.test"))
    }

    func testProjectRoundTripAndSoftDelete() throws {
        let repo = ProjectRepository(manager.dbQueue)
        let project = Project(name: "Acme", colorHex: "#FF8800")
        try repo.insert(project)

        XCTAssertEqual(try repo.fetchById(project.id), project)
        XCTAssertEqual(try repo.findActiveByName("acme")?.id, project.id)
        XCTAssertEqual(try repo.findActiveByName("ACME")?.id, project.id)

        try repo.softDelete(project.id)
        XCTAssertNil(try repo.fetchById(project.id))
        XCTAssertNil(try repo.findActiveByName("Acme"))
    }

    func testSessionRoundTripFindOpenAndSoftDelete() throws {
        let repo = SessionRepository(manager.dbQueue)
        let session = Session(
            bundleId: "com.example.test",
            windowTitle: "Hello.swift — MyProject",
            startedAt: Timestamp.now()
        )
        try repo.insert(session)

        XCTAssertEqual(try repo.fetchById(session.id), session)
        XCTAssertEqual(try repo.findOpen()?.id, session.id)

        var closed = session
        closed.endedAt = Timestamp.now()
        try repo.update(closed)
        XCTAssertNil(try repo.findOpen())

        try repo.softDelete(session.id)
        XCTAssertNil(try repo.fetchById(session.id))
    }

    func testParseRuleRoundTripAndFindForBundleId() throws {
        let repo = ParseRuleRepository(manager.dbQueue)
        let rule = ParseRule(
            bundleId: "com.example.editor",
            name: "Test rule",
            titleRegex: #"^(.+)$"#,
            projectCaptureGroup: 1,
            priority: 7
        )
        try repo.insert(rule)

        XCTAssertEqual(try repo.fetchById(rule.id), rule)
        let matches = try repo.findActiveForBundleId("com.example.editor")
        XCTAssertTrue(matches.contains(where: { $0.id == rule.id }))

        try repo.softDelete(rule.id)
        XCTAssertNil(try repo.fetchById(rule.id))
        let matchesAfter = try repo.findActiveForBundleId("com.example.editor")
        XCTAssertFalse(matchesAfter.contains(where: { $0.id == rule.id }))
    }

    func testParseRulePatternMatchesGlobBundleId() throws {
        let repo = ParseRuleRepository(manager.dbQueue)
        let rule = ParseRule(
            bundleId: "com.adobe.PremierePro.13",
            bundleIdPattern: "com.adobe.PremierePro.*",
            name: "Premiere glob",
            titleRegex: ".*",
            projectCaptureGroup: 0,
            isBuiltin: false
        )
        // Use a fresh id so this doesn't collide with the seeded builtin.
        var custom = rule
        custom.id = UUID().uuidString
        try repo.insert(custom)

        let hits = try repo.findActiveForBundleId("com.adobe.PremierePro.25")
        XCTAssertTrue(hits.contains { $0.id == custom.id })
    }

    func testAppSettingsRoundTripAndSoftDelete() throws {
        let repo = AppSettingsRepository(manager.dbQueue)
        // Settings singleton is already seeded; test update + soft delete on it.
        let current = try repo.current()
        XCTAssertNotNil(current)

        var updated = current!
        updated.idleTimeoutMinutes = 12
        try repo.update(updated)

        let reread = try repo.current()
        XCTAssertEqual(reread?.idleTimeoutMinutes, 12)

        try repo.softDelete(AppSettings.singletonId)
        XCTAssertNil(try repo.current())
    }
}
