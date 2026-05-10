import Foundation
import GRDB

struct TrackedAppRepository {
    let dbQueue: DatabaseQueue

    init(_ dbQueue: DatabaseQueue) { self.dbQueue = dbQueue }

    func insert(_ app: TrackedApp) throws {
        var app = app
        try dbQueue.write { db in try app.insert(db) }
    }

    func fetchById(_ id: String) throws -> TrackedApp? {
        try dbQueue.read { db in
            try TrackedApp
                .filter(Column("id") == id && Column("deleted_at") == nil)
                .fetchOne(db)
        }
    }

    func update(_ app: TrackedApp) throws {
        var app = app
        app.updatedAt = Timestamp.now()
        try dbQueue.write { db in try app.update(db) }
    }

    func softDelete(_ id: String) throws {
        let now = Timestamp.now()
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE tracked_apps SET deleted_at = ?, updated_at = ? WHERE id = ?",
                arguments: [now, now, id]
            )
        }
    }

    func findByBundleId(_ bundleId: String) throws -> TrackedApp? {
        try dbQueue.read { db in
            try TrackedApp
                .filter(Column("bundle_id") == bundleId && Column("deleted_at") == nil)
                .fetchOne(db)
        }
    }

    func fetchAll() throws -> [TrackedApp] {
        try dbQueue.read { db in
            try TrackedApp
                .filter(Column("deleted_at") == nil)
                .order(Column("display_name"))
                .fetchAll(db)
        }
    }
}
