import Foundation
import GRDB

struct SessionRepository {
    let dbQueue: DatabaseQueue

    init(_ dbQueue: DatabaseQueue) { self.dbQueue = dbQueue }

    func insert(_ session: Session) throws {
        var session = session
        try dbQueue.write { db in try session.insert(db) }
    }

    func fetchById(_ id: String) throws -> Session? {
        try dbQueue.read { db in
            try Session
                .filter(Column("id") == id && Column("deleted_at") == nil)
                .fetchOne(db)
        }
    }

    func update(_ session: Session) throws {
        var session = session
        session.updatedAt = Timestamp.now()
        try dbQueue.write { db in try session.update(db) }
    }

    func softDelete(_ id: String) throws {
        let now = Timestamp.now()
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE sessions SET deleted_at = ?, updated_at = ? WHERE id = ?",
                arguments: [now, now, id]
            )
        }
    }

    /// The currently-open session row (`ended_at IS NULL`), if any.
    /// SessionManager enforces the "at most one open session" invariant.
    func findOpen() throws -> Session? {
        try dbQueue.read { db in
            try Session
                .filter(Column("ended_at") == nil && Column("deleted_at") == nil)
                .fetchOne(db)
        }
    }

    func fetchAll() throws -> [Session] {
        try dbQueue.read { db in
            try Session
                .filter(Column("deleted_at") == nil)
                .order(Column("started_at").desc)
                .fetchAll(db)
        }
    }
}
