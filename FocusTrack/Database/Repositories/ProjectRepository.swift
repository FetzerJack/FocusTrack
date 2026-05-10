import Foundation
import GRDB

struct ProjectRepository {
    let dbQueue: DatabaseQueue

    init(_ dbQueue: DatabaseQueue) { self.dbQueue = dbQueue }

    func insert(_ project: Project) throws {
        var project = project
        try dbQueue.write { db in try project.insert(db) }
    }

    func fetchById(_ id: String) throws -> Project? {
        try dbQueue.read { db in
            try Project
                .filter(Column("id") == id && Column("deleted_at") == nil)
                .fetchOne(db)
        }
    }

    func update(_ project: Project) throws {
        var project = project
        project.updatedAt = Timestamp.now()
        try dbQueue.write { db in try project.update(db) }
    }

    func softDelete(_ id: String) throws {
        let now = Timestamp.now()
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE projects SET deleted_at = ?, updated_at = ? WHERE id = ?",
                arguments: [now, now, id]
            )
        }
    }

    func findActiveByName(_ name: String) throws -> Project? {
        try dbQueue.read { db in
            try Project.fetchOne(
                db,
                sql: """
                SELECT * FROM projects
                WHERE deleted_at IS NULL
                  AND archived = 0
                  AND LOWER(name) = LOWER(?)
                LIMIT 1
                """,
                arguments: [name]
            )
        }
    }

    func fetchAll() throws -> [Project] {
        try dbQueue.read { db in
            try Project
                .filter(Column("deleted_at") == nil)
                .order(Column("name"))
                .fetchAll(db)
        }
    }

    enum MergeError: Error { case targetMissing }

    /// Reassigns every session pointing at `sourceId` to `targetId`, then
    /// soft-deletes the source project. Both writes happen inside a single
    /// transaction so a partial failure cannot leave orphaned sessions.
    func merge(sourceId: String, into targetId: String) throws {
        guard sourceId != targetId else { return }
        let now = Timestamp.now()
        try dbQueue.write { db in
            // Sanity: target must exist and be active.
            let targetExists = try Bool.fetchOne(
                db,
                sql: "SELECT 1 FROM projects WHERE id = ? AND deleted_at IS NULL LIMIT 1",
                arguments: [targetId]
            ) ?? false
            guard targetExists else { throw MergeError.targetMissing }
            try db.execute(
                sql: """
                UPDATE sessions
                SET project_id = ?, updated_at = ?
                WHERE project_id = ?
                  AND deleted_at IS NULL
                """,
                arguments: [targetId, now, sourceId]
            )
            try db.execute(
                sql: """
                UPDATE projects
                SET deleted_at = ?, updated_at = ?
                WHERE id = ?
                """,
                arguments: [now, now, sourceId]
            )
        }
    }
}
