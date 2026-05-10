import Foundation
import GRDB

/// Idempotent seed data for first launch.
/// Uses `INSERT OR IGNORE` keyed on stable primary keys so calling repeatedly is safe.
enum Seeder {

    static func seedIfNeeded(in dbQueue: DatabaseQueue) throws {
        try dbQueue.write { db in
            try seedSettings(db: db)
            try seedBuiltinRules(db: db)
        }
    }

    private static func seedSettings(db: Database) throws {
        let now = Timestamp.now()
        try db.execute(
            sql: """
            INSERT OR IGNORE INTO settings
                (id, idle_timeout_minutes, idle_handling_mode, heartbeat_interval_seconds,
                 retention_days, launch_at_login, show_seconds_in_summaries,
                 created_at, updated_at, deleted_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
            """,
            arguments: [
                AppSettings.singletonId,
                5,
                IdleHandlingMode.truncate.rawValue,
                5,
                90,
                1,
                0,
                now,
                now,
            ]
        )
    }

    private static func seedBuiltinRules(db: Database) throws {
        for rule in BuiltinRules.all {
            try db.execute(
                sql: """
                INSERT OR IGNORE INTO parse_rules
                    (id, bundle_id, bundle_id_pattern, name, title_regex,
                     project_capture_group, priority, is_builtin,
                     created_at, updated_at, deleted_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
                """,
                arguments: [
                    rule.id,
                    rule.bundleId,
                    rule.bundleIdPattern,
                    rule.name,
                    rule.titleRegex,
                    rule.projectCaptureGroup,
                    rule.priority,
                    rule.isBuiltin ? 1 : 0,
                    rule.createdAt,
                    rule.updatedAt,
                ]
            )
        }
    }
}
