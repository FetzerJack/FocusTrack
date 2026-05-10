import XCTest
import GRDB
@testable import FocusTrack

final class SessionCSVExporterTests: XCTestCase {

    private var dbDir: URL!
    private var dbURL: URL!
    private var manager: DatabaseManager!
    private var exporter: SessionCSVExporter!

    override func setUpWithError() throws {
        try super.setUpWithError()
        dbDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FocusTrackTests-\(UUID().uuidString)")
        dbURL = dbDir.appendingPathComponent("focustrack.sqlite")
        manager = try DatabaseManager(databaseURL: dbURL)
        exporter = SessionCSVExporter(dbQueue: manager.dbQueue)
    }

    override func tearDownWithError() throws {
        manager = nil
        try? FileManager.default.removeItem(at: dbDir)
        try super.tearDownWithError()
    }

    // MARK: - Helpers

    private func iso(_ date: Date) -> String { Timestamp.format(date) }

    private func insertSession(
        bundleId: String = "com.example.app",
        title: String = "title",
        projectId: String? = nil,
        startedAt: Date,
        endedAt: Date?,
        idleSeconds: Int = 0,
        wasIdleTruncated: Bool = false
    ) throws {
        var s = Session(
            bundleId: bundleId,
            windowTitle: title,
            projectId: projectId,
            startedAt: iso(startedAt),
            endedAt: endedAt.map(iso),
            idleSeconds: idleSeconds,
            wasIdleTruncated: wasIdleTruncated
        )
        try manager.dbQueue.write { db in try s.insert(db) }
    }

    private func insertProject(id: String = UUID().uuidString, name: String) throws -> String {
        var p = Project(id: id, name: name, colorHex: "#3B82F6")
        try manager.dbQueue.write { db in try p.insert(db) }
        return p.id
    }

    private func insertTrackedApp(bundleId: String, displayName: String) throws {
        var app = TrackedApp(bundleId: bundleId, displayName: displayName)
        try manager.dbQueue.write { db in try app.insert(db) }
    }

    // MARK: -

    func testHeaderOnlyForEmptyRange() throws {
        let range = DateRange(start: Date(), end: Date().addingTimeInterval(60))
        let rows = try exporter.renderRows(range: range)
        XCTAssertTrue(rows.isEmpty)
    }

    func testSimpleSessionRow() throws {
        let pid = try insertProject(name: "Acme")
        try insertTrackedApp(bundleId: "com.example.app", displayName: "Example")
        let start = Date()
        let end = start.addingTimeInterval(120)
        try insertSession(
            title: "Hello.swift",
            projectId: pid,
            startedAt: start,
            endedAt: end
        )

        let range = DateRange(start: start.addingTimeInterval(-60), end: end.addingTimeInterval(60))
        let rows = try exporter.renderRows(range: range)
        XCTAssertEqual(rows.count, 1)
        let row = rows[0]
        XCTAssertEqual(row[1], "Acme")
        XCTAssertEqual(row[2], "Example")
        XCTAssertEqual(row[3], "Hello.swift")
        XCTAssertEqual(row[6], "120")
        XCTAssertEqual(row[7], "0")
        XCTAssertEqual(row[8], "false")
    }

    func testEscapingCommaQuoteNewline() throws {
        try insertSession(
            title: "weird, title \"with\" quote\nand newline",
            startedAt: Date(),
            endedAt: Date().addingTimeInterval(10)
        )
        let range = DateRange(start: Date().addingTimeInterval(-3600), end: Date().addingTimeInterval(3600))
        let data = try exporter.render(range: range)
        // strip BOM, decode
        var bytes = data
        bytes.removeFirst(3)
        let csv = String(decoding: bytes, as: UTF8.self)
        XCTAssertTrue(csv.contains("\"weird, title \"\"with\"\" quote\nand newline\""),
                      "comma + quote + newline must be RFC4180-quoted/escaped")
    }

    func testNullProjectRendersAsEmptyString() throws {
        try insertSession(startedAt: Date(), endedAt: Date().addingTimeInterval(10))
        let range = DateRange(start: Date().addingTimeInterval(-3600), end: Date().addingTimeInterval(3600))
        let rows = try exporter.renderRows(range: range)
        XCTAssertEqual(rows.first?[1], "")
    }

    func testRangeFiltersOutSessionsBeforeAndAfter() throws {
        let mid = Date()
        let before = mid.addingTimeInterval(-7200)
        let after = mid.addingTimeInterval(7200)
        try insertSession(title: "before", startedAt: before, endedAt: before.addingTimeInterval(60))
        try insertSession(title: "in", startedAt: mid, endedAt: mid.addingTimeInterval(60))
        try insertSession(title: "after", startedAt: after, endedAt: after.addingTimeInterval(60))

        let range = DateRange(start: mid.addingTimeInterval(-60), end: mid.addingTimeInterval(120))
        let rows = try exporter.renderRows(range: range)
        let titles = rows.map { $0[3] }
        XCTAssertEqual(Set(titles), ["in"])
    }

    func testIdleTruncatedFlagPropagates() throws {
        try insertSession(
            startedAt: Date(),
            endedAt: Date().addingTimeInterval(60),
            idleSeconds: 30,
            wasIdleTruncated: true
        )
        let range = DateRange(start: Date().addingTimeInterval(-3600), end: Date().addingTimeInterval(3600))
        let row = try XCTUnwrap(exporter.renderRows(range: range).first)
        XCTAssertEqual(row[7], "30")
        XCTAssertEqual(row[8], "true")
    }
}
