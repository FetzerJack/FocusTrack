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
}
