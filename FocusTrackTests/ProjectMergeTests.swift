import XCTest
import GRDB
@testable import FocusTrack

final class ProjectMergeTests: XCTestCase {

    private var dbDir: URL!
    private var dbURL: URL!
    private var manager: DatabaseManager!
    private var repo: ProjectRepository!
    private var sessions: SessionRepository!

    override func setUpWithError() throws {
        try super.setUpWithError()
        dbDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FocusTrackTests-\(UUID().uuidString)")
        dbURL = dbDir.appendingPathComponent("focustrack.sqlite")
        manager = try DatabaseManager(databaseURL: dbURL)
        repo = ProjectRepository(manager.dbQueue)
        sessions = SessionRepository(manager.dbQueue)
    }

    override func tearDownWithError() throws {
        manager = nil
        try? FileManager.default.removeItem(at: dbDir)
        try super.tearDownWithError()
    }

    private func insertProject(name: String) throws -> String {
        var p = Project(name: name, colorHex: "#3B82F6")
        try manager.dbQueue.write { db in try p.insert(db) }
        return p.id
    }

    private func insertSession(projectId: String?) throws -> String {
        var s = Session(
            bundleId: "com.x",
            projectId: projectId,
            startedAt: Timestamp.now()
        )
        try manager.dbQueue.write { db in try s.insert(db) }
        return s.id
    }

    private func sessionsFor(projectId: String) throws -> [Session] {
        try manager.dbQueue.read { db in
            try Session
                .filter(Column("project_id") == projectId && Column("deleted_at") == nil)
                .fetchAll(db)
        }
    }

    // MARK: -

    func testMergeReassignsSessionsAndSoftDeletesSource() throws {
        let source = try insertProject(name: "Source")
        let target = try insertProject(name: "Target")

        let s1 = try insertSession(projectId: source)
        let s2 = try insertSession(projectId: source)
        _ = try insertSession(projectId: target)

        try repo.merge(sourceId: source, into: target)

        // Source has no remaining sessions.
        XCTAssertEqual(try sessionsFor(projectId: source).count, 0)
        // Target has all three.
        XCTAssertEqual(try sessionsFor(projectId: target).count, 3)
        // Specific reassigned sessions point at target.
        let reassigned = try sessionsFor(projectId: target).map(\.id)
        XCTAssertTrue(reassigned.contains(s1))
        XCTAssertTrue(reassigned.contains(s2))
        // Source is soft-deleted.
        XCTAssertNil(try repo.fetchById(source))
    }

    func testMergeIntoSelfIsNoop() throws {
        let p = try insertProject(name: "Solo")
        let sid = try insertSession(projectId: p)
        try repo.merge(sourceId: p, into: p)
        XCTAssertNotNil(try repo.fetchById(p))
        XCTAssertEqual(try sessionsFor(projectId: p).map(\.id), [sid])
    }

    func testMergeFailsWhenTargetMissingAndRollsBackAtomically() throws {
        let source = try insertProject(name: "Source")
        let sid = try insertSession(projectId: source)
        let nonExistentTarget = UUID().uuidString

        do {
            try repo.merge(sourceId: source, into: nonExistentTarget)
            XCTFail("expected merge to throw")
        } catch ProjectRepository.MergeError.targetMissing {
            // expected
        } catch {
            XCTFail("unexpected error: \(error)")
        }

        // Both writes must have rolled back: source still active and the
        // session still points at source.
        XCTAssertNotNil(try repo.fetchById(source))
        let stillThere = try sessionsFor(projectId: source).map(\.id)
        XCTAssertEqual(stillThere, [sid])
    }
}
