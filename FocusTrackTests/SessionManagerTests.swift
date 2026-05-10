import XCTest
import GRDB
@testable import FocusTrack

final class SessionManagerTests: XCTestCase {

    private var dbDir: URL!
    private var dbURL: URL!
    private var manager: DatabaseManager!
    private var sessionManager: SessionManager!
    private var sessions: SessionRepository!

    override func setUpWithError() throws {
        try super.setUpWithError()
        dbDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FocusTrackTests-\(UUID().uuidString)")
        dbURL = dbDir.appendingPathComponent("focustrack.sqlite")
        manager = try DatabaseManager(databaseURL: dbURL)
        sessions = SessionRepository(manager.dbQueue)
        sessionManager = SessionManager(sessions: sessions)
    }

    override func tearDownWithError() throws {
        sessionManager = nil
        sessions = nil
        manager = nil
        try? FileManager.default.removeItem(at: dbDir)
        try super.tearDownWithError()
    }

    private func event(_ bundle: String, _ title: String, _ ts: Date = Date()) -> FocusEvent {
        FocusEvent(bundleId: bundle, windowTitle: title, timestamp: ts)
    }

    private func openSessionCount() throws -> Int {
        try manager.dbQueue.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM sessions WHERE ended_at IS NULL AND deleted_at IS NULL"
            ) ?? -1
        }
    }

    // MARK: -

    func testFirstEventOpensSessionWithNullEndedAt() throws {
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift"))

        let open = try XCTUnwrap(try sessions.findOpen())
        XCTAssertEqual(open.bundleId, "com.apple.dt.Xcode")
        XCTAssertEqual(open.windowTitle, "Hello.swift")
        XCTAssertNil(open.endedAt)
        XCTAssertNil(open.projectId, "Pass 2 leaves project_id NULL")
    }

    func testSecondEventClosesFirstAndOpensSecond() throws {
        let t0 = Date()
        let t1 = t0.addingTimeInterval(60)

        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift", t0))
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Goodbye.swift", t1))

        let all = try sessions.fetchAll()
        XCTAssertEqual(all.count, 2)

        // newest first by SessionRepository.fetchAll's ordering
        let newest = all[0]
        let oldest = all[1]

        XCTAssertEqual(oldest.windowTitle, "Hello.swift")
        XCTAssertNotNil(oldest.endedAt, "first session must be closed")
        XCTAssertEqual(oldest.endedAt, Timestamp.format(t1))

        XCTAssertEqual(newest.windowTitle, "Goodbye.swift")
        XCTAssertNil(newest.endedAt, "second session is now open")

        XCTAssertEqual(try openSessionCount(), 1, "single-open invariant holds")
    }

    func testDuplicateEventIsIgnored() throws {
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift"))
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift"))

        XCTAssertEqual(try sessions.fetchAll().count, 1, "duplicate event must not open a second session")
    }

    func testNormalizedDuplicateEventIsIgnored() throws {
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift"))
        // Editor adds a "● " modified marker — normalizes to same title.
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "● Hello.swift"))

        XCTAssertEqual(try sessions.fetchAll().count, 1)
    }

    func testFinalizeOpenSessionClosesIt() throws {
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift"))
        XCTAssertEqual(try openSessionCount(), 1)

        try sessionManager.finalizeOpenSession()
        XCTAssertEqual(try openSessionCount(), 0)
    }

    func testFinalizeWithNoOpenSessionIsNoop() throws {
        try sessionManager.finalizeOpenSession()
        XCTAssertEqual(try sessions.fetchAll().count, 0)
    }

    func testInvariantSingleOpenSessionAcrossManyEvents() throws {
        for i in 0..<20 {
            try sessionManager.handle(event: event(
                "com.apple.dt.Xcode",
                "File\(i).swift",
                Date().addingTimeInterval(Double(i))
            ))
            XCTAssertEqual(try openSessionCount(), 1, "after event \(i)")
        }
        XCTAssertEqual(try sessions.fetchAll().count, 20)
    }
}
