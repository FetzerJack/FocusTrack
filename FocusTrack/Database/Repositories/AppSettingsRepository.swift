import Foundation
import GRDB

struct AppSettingsRepository {
    let dbQueue: DatabaseQueue

    init(_ dbQueue: DatabaseQueue) { self.dbQueue = dbQueue }

    func insert(_ settings: AppSettings) throws {
        var settings = settings
        try dbQueue.write { db in try settings.insert(db) }
    }

    func fetchById(_ id: String) throws -> AppSettings? {
        try dbQueue.read { db in
            try AppSettings
                .filter(Column("id") == id && Column("deleted_at") == nil)
                .fetchOne(db)
        }
    }

    func update(_ settings: AppSettings) throws {
        var settings = settings
        settings.updatedAt = Timestamp.now()
        try dbQueue.write { db in try settings.update(db) }
    }

    func softDelete(_ id: String) throws {
        let now = Timestamp.now()
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE settings SET deleted_at = ?, updated_at = ? WHERE id = ?",
                arguments: [now, now, id]
            )
        }
    }

    /// Convenience accessor — settings is a single-row table.
    func current() throws -> AppSettings? {
        try fetchById(AppSettings.singletonId)
    }
}
