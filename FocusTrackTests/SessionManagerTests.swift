import XCTest
import GRDB
@testable import FocusTrack

final class SessionManagerTests: XCTestCase {

    private var dbDir: URL!
    private var dbURL: URL!
    private var manager: DatabaseManager!
    private var sessionManager: SessionManager!
    private var sessions: SessionRepository!
    private var nameExtractor: MockNameExtractor!

    override func setUpWithError() throws {
        try super.setUpWithError()
        dbDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FocusTrackTests-\(UUID().uuidString)")
        dbURL = dbDir.appendingPathComponent("focustrack.sqlite")
        manager = try DatabaseManager(databaseURL: dbURL)
        sessions = SessionRepository(manager.dbQueue)
        nameExtractor = MockNameExtractor()
        sessionManager = SessionManager(sessions: sessions, nameExtractor: nameExtractor)
    }

    override func tearDownWithError() throws {
        sessionManager = nil
        sessions = nil
        nameExtractor = nil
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

    private func projectCount() throws -> Int {
        try manager.dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projects WHERE deleted_at IS NULL") ?? -1
        }
    }

    // MARK: - Pass 2 lifecycle (still applies)

    func testFirstEventOpensSessionWithNullEndedAt() throws {
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift"))

        let open = try XCTUnwrap(try sessions.findOpen())
        XCTAssertEqual(open.bundleId, "com.apple.dt.Xcode")
        XCTAssertEqual(open.windowTitle, "Hello.swift")
        XCTAssertNil(open.endedAt)
        XCTAssertNil(open.projectId, "no name extractor mapping → unattributed")
    }

    func testSecondEventClosesFirstAndOpensSecond() throws {
        let t0 = Date()
        let t1 = t0.addingTimeInterval(60)

        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift", t0))
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Goodbye.swift", t1))

        let all = try sessions.fetchAll()
        XCTAssertEqual(all.count, 2)
        let newest = all[0]
        let oldest = all[1]

        XCTAssertEqual(oldest.windowTitle, "Hello.swift")
        XCTAssertEqual(oldest.endedAt, Timestamp.format(t1))

        XCTAssertEqual(newest.windowTitle, "Goodbye.swift")
        XCTAssertNil(newest.endedAt)

        XCTAssertEqual(try openSessionCount(), 1)
    }

    func testDuplicateEventIsIgnored() throws {
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift"))
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift"))
        XCTAssertEqual(try sessions.fetchAll().count, 1)
    }

    func testNormalizedDuplicateEventIsIgnored() throws {
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift"))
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

    // MARK: - Project resolution

    func testEventWithResolvableNameSetsProjectId() throws {
        nameExtractor.mock(bundleId: "com.apple.dt.Xcode", title: "Hello.swift", name: "FocusTrack")

        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift"))

        let session = try XCTUnwrap(try sessions.findOpen())
        let pid = try XCTUnwrap(session.projectId)
        let project = try XCTUnwrap(try ProjectRepository(manager.dbQueue).fetchById(pid))
        XCTAssertEqual(project.name, "FocusTrack")
        XCTAssertFalse(project.colorHex.isEmpty)
    }

    func testEventWithNoResolvableNameLeavesProjectIdNil() throws {
        try sessionManager.handle(event: event("com.unknown.app", "Random title"))
        let session = try XCTUnwrap(try sessions.findOpen())
        XCTAssertNil(session.projectId)
        XCTAssertEqual(try projectCount(), 0)
    }

    func testCaseInsensitiveProjectReuseDoesNotDuplicate() throws {
        nameExtractor.mock(bundleId: "com.apple.dt.Xcode", title: "A.swift", name: "FocusTrack")
        nameExtractor.mock(bundleId: "com.apple.dt.Xcode", title: "B.swift", name: "focustrack")

        try sessionManager.handle(event: event("com.apple.dt.Xcode", "A.swift"))
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "B.swift", Date().addingTimeInterval(1)))

        XCTAssertEqual(try projectCount(), 1)
    }

    // MARK: - Idle integration

    func testApplyIdleTruncationClosesOpenSessionWithFlag() throws {
        let openTs = Date()
        let idleStart = openTs.addingTimeInterval(300)
        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift", openTs))

        sessionManager.applyIdleTruncation(at: idleStart)

        let row = try XCTUnwrap(try sessions.fetchAll().first)
        XCTAssertEqual(row.endedAt, Timestamp.format(idleStart))
        XCTAssertTrue(row.wasIdleTruncated)
        XCTAssertEqual(try openSessionCount(), 0)
    }

    func testApplyIdleTruncationWithNoOpenSessionIsNoop() throws {
        sessionManager.applyIdleTruncation(at: Date())
        XCTAssertEqual(try sessions.fetchAll().count, 0)
    }

    func testIdleAccumulationFlushesOnNextSessionClose() throws {
        let t0 = Date()
        let idleStart = t0.addingTimeInterval(60)
        let idleEnd = idleStart.addingTimeInterval(120)
        let t2 = idleEnd.addingTimeInterval(30)

        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift", t0))

        sessionManager.beginIdleAccumulation(from: idleStart)
        sessionManager.endIdleAccumulation(at: idleEnd)

        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Goodbye.swift", t2))

        let all = try sessions.fetchAll()
        let closed = all[1]
        XCTAssertEqual(closed.idleSeconds, 120)

        let stillOpen = all[0]
        XCTAssertEqual(stillOpen.idleSeconds, 0)
    }

    func testIdleAccumulationStillOpenAtCloseFlushesGap() throws {
        let t0 = Date()
        let idleStart = t0.addingTimeInterval(60)
        let t2 = idleStart.addingTimeInterval(180)

        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift", t0))

        sessionManager.beginIdleAccumulation(from: idleStart)
        // No endIdleAccumulation — IdleMonitor hasn't ticked yet.

        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Goodbye.swift", t2))

        let closed = try sessions.fetchAll()[1]
        XCTAssertEqual(closed.idleSeconds, 180, "open idle window should flush at close time")
    }

    func testFinalizeFlushesPendingIdle() throws {
        let t0 = Date()
        let idleStart = t0.addingTimeInterval(60)
        let idleEnd = idleStart.addingTimeInterval(45)

        try sessionManager.handle(event: event("com.apple.dt.Xcode", "Hello.swift", t0))
        sessionManager.beginIdleAccumulation(from: idleStart)
        sessionManager.endIdleAccumulation(at: idleEnd)

        try sessionManager.finalizeOpenSession()

        let row = try XCTUnwrap(try sessions.fetchAll().first)
        XCTAssertEqual(row.idleSeconds, 45)
    }
}
