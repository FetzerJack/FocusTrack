import XCTest
import GRDB
@testable import FocusTrack

final class DailyRollupCSVExporterTests: XCTestCase {

    private var dbDir: URL!
    private var dbURL: URL!
    private var manager: DatabaseManager!
    private var exporter: DailyRollupCSVExporter!

    override func setUpWithError() throws {
        try super.setUpWithError()
        dbDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FocusTrackTests-\(UUID().uuidString)")
        dbURL = dbDir.appendingPathComponent("focustrack.sqlite")
        manager = try DatabaseManager(databaseURL: dbURL)
        exporter = DailyRollupCSVExporter(dbQueue: manager.dbQueue)
    }

    override func tearDownWithError() throws {
        manager = nil
        try? FileManager.default.removeItem(at: dbDir)
        try super.tearDownWithError()
    }

    // MARK: - Helpers

    private func iso(_ date: Date) -> String { Timestamp.format(date) }

    private func insertSession(
        bundleId: String,
        projectId: String? = nil,
        startedAt: Date,
        endedAt: Date,
        idleSeconds: Int = 0
    ) throws {
        var s = Session(
            bundleId: bundleId,
            windowTitle: "t",
            projectId: projectId,
            startedAt: iso(startedAt),
            endedAt: iso(endedAt),
            idleSeconds: idleSeconds
        )
        try manager.dbQueue.write { db in try s.insert(db) }
    }

    private func insertProject(name: String) throws -> String {
        var p = Project(name: name, colorHex: "#3B82F6")
        try manager.dbQueue.write { db in try p.insert(db) }
        return p.id
    }

    private func insertTrackedApp(bundleId: String, name: String) throws {
        var app = TrackedApp(bundleId: bundleId, displayName: name)
        try manager.dbQueue.write { db in try app.insert(db) }
    }

    private func dayString(_ date: Date) -> String {
        SessionCSVExporter.dayFormatter.string(from: date)
    }

    /// Local midnight for a date `dayOffset` days from today.
    private func localMidnight(daysFromToday: Int) -> Date {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return cal.date(byAdding: .day, value: daysFromToday, to: today)!
    }

    // MARK: -

    func testSingleDaySession() throws {
        let pid = try insertProject(name: "Acme")
        try insertTrackedApp(bundleId: "com.example.app", name: "Example")
        let start = localMidnight(daysFromToday: 0).addingTimeInterval(9 * 3600)  // 9am
        let end = start.addingTimeInterval(3600)  // 10am
        try insertSession(bundleId: "com.example.app", projectId: pid, startedAt: start, endedAt: end)

        let range = DateRange(
            start: localMidnight(daysFromToday: 0),
            end: localMidnight(daysFromToday: 1)
        )
        let rows = try exporter.renderRows(range: range)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0][0], dayString(start))
        XCTAssertEqual(rows[0][1], "Acme")
        XCTAssertEqual(rows[0][2], "3600")
        XCTAssertEqual(rows[0][3], "1")
        XCTAssertEqual(rows[0][4], "Example")
    }

    func testMidnightCrossingProRates() throws {
        let pid = try insertProject(name: "Cross")
        try insertTrackedApp(bundleId: "com.example.app", name: "Example")

        let mondayMidnight = localMidnight(daysFromToday: -1)
        let start = mondayMidnight.addingTimeInterval(23 * 3600 + 55 * 60)  // 11:55pm Mon
        let end = mondayMidnight.addingTimeInterval(24 * 3600 + 30 * 60)    // 12:30am Tue (35 min total)
        try insertSession(bundleId: "com.example.app", projectId: pid, startedAt: start, endedAt: end)

        let range = DateRange(
            start: localMidnight(daysFromToday: -1),
            end: localMidnight(daysFromToday: 1)
        )
        let rows = try exporter.renderRows(range: range)
        XCTAssertEqual(rows.count, 2, "session crossing midnight produces 2 rows")

        let monRow = rows.first { $0[0] == dayString(mondayMidnight) }!
        let tueRow = rows.first { $0[0] == dayString(localMidnight(daysFromToday: 0)) }!

        XCTAssertEqual(monRow[2], "300")  // 5 minutes
        XCTAssertEqual(tueRow[2], "1800") // 30 minutes
        XCTAssertEqual(Int(monRow[2])! + Int(tueRow[2])!, 2100, "totals sum to 35 min")
    }

    func testExactMidnightStartDoesNotDoubleCount() throws {
        let pid = try insertProject(name: "Edge")
        try insertTrackedApp(bundleId: "com.example.app", name: "Example")
        let start = localMidnight(daysFromToday: 0)  // exactly 00:00
        let end = start.addingTimeInterval(60)
        try insertSession(bundleId: "com.example.app", projectId: pid, startedAt: start, endedAt: end)

        let range = DateRange(
            start: localMidnight(daysFromToday: -1),
            end: localMidnight(daysFromToday: 1)
        )
        let rows = try exporter.renderRows(range: range)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0][0], dayString(start))
        XCTAssertEqual(rows[0][2], "60")
    }

    func testMultipleSessionsSameProjectSameDay() throws {
        let pid = try insertProject(name: "Stack")
        try insertTrackedApp(bundleId: "com.example.app", name: "Example")
        let day = localMidnight(daysFromToday: 0)

        try insertSession(
            bundleId: "com.example.app",
            projectId: pid,
            startedAt: day.addingTimeInterval(3600),
            endedAt: day.addingTimeInterval(3600 + 600)
        )
        try insertSession(
            bundleId: "com.example.app",
            projectId: pid,
            startedAt: day.addingTimeInterval(7200),
            endedAt: day.addingTimeInterval(7200 + 1200)
        )

        let range = DateRange(start: day, end: localMidnight(daysFromToday: 1))
        let rows = try exporter.renderRows(range: range)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0][2], "1800")
        XCTAssertEqual(rows[0][3], "2")
    }

    func testMultipleAppsAreSortedAndJoined() throws {
        let pid = try insertProject(name: "Multi")
        try insertTrackedApp(bundleId: "com.a.app", name: "Xcode")
        try insertTrackedApp(bundleId: "com.b.app", name: "Visual Studio Code")
        let day = localMidnight(daysFromToday: 0)

        try insertSession(
            bundleId: "com.a.app", projectId: pid,
            startedAt: day.addingTimeInterval(3600),
            endedAt: day.addingTimeInterval(3600 + 60)
        )
        try insertSession(
            bundleId: "com.b.app", projectId: pid,
            startedAt: day.addingTimeInterval(7200),
            endedAt: day.addingTimeInterval(7200 + 60)
        )

        let range = DateRange(start: day, end: localMidnight(daysFromToday: 1))
        let rows = try exporter.renderRows(range: range)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0][4], "Visual Studio Code|Xcode",
                       "apps must be sorted alphabetically, pipe-joined")
    }

    func testNullProjectRendersAsUnattributed() throws {
        try insertTrackedApp(bundleId: "com.x.app", name: "X")
        let day = localMidnight(daysFromToday: 0)
        try insertSession(
            bundleId: "com.x.app",
            startedAt: day.addingTimeInterval(60),
            endedAt: day.addingTimeInterval(120)
        )
        let range = DateRange(start: day, end: localMidnight(daysFromToday: 1))
        let rows = try exporter.renderRows(range: range)
        XCTAssertEqual(rows.first?[1], "(Unattributed)")
    }
}
