import Foundation
import GRDB

enum Migrations {

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_initial_schema") { db in
            try db.create(table: "tracked_apps") { t in
                t.column("id", .text).primaryKey()
                t.column("bundle_id", .text).notNull().unique()
                t.column("display_name", .text).notNull()
                t.column("app_path", .text)
                t.column("icon_data", .blob)
                t.column("enabled", .integer).notNull().defaults(to: 1)
                t.column("created_at", .text).notNull()
                t.column("updated_at", .text).notNull()
                t.column("deleted_at", .text)
            }

            try db.create(table: "parse_rules") { t in
                t.column("id", .text).primaryKey()
                t.column("bundle_id", .text).notNull()
                t.column("bundle_id_pattern", .text)
                t.column("name", .text).notNull()
                t.column("title_regex", .text).notNull()
                t.column("project_capture_group", .integer).notNull()
                t.column("priority", .integer).notNull().defaults(to: 0)
                t.column("is_builtin", .integer).notNull().defaults(to: 0)
                t.column("created_at", .text).notNull()
                t.column("updated_at", .text).notNull()
                t.column("deleted_at", .text)
            }

            try db.create(table: "projects") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("color_hex", .text).notNull()
                t.column("archived", .integer).notNull().defaults(to: 0)
                t.column("created_at", .text).notNull()
                t.column("updated_at", .text).notNull()
                t.column("deleted_at", .text)
            }

            try db.create(table: "sessions") { t in
                t.column("id", .text).primaryKey()
                t.column("bundle_id", .text).notNull()
                t.column("window_title", .text)
                t.column("project_id", .text)
                t.column("started_at", .text).notNull()
                t.column("ended_at", .text)
                t.column("idle_seconds", .integer).notNull().defaults(to: 0)
                t.column("was_idle_truncated", .integer).notNull().defaults(to: 0)
                t.column("created_at", .text).notNull()
                t.column("updated_at", .text).notNull()
                t.column("deleted_at", .text)
            }

            try db.create(table: "settings") { t in
                t.column("id", .text).primaryKey()
                t.column("idle_timeout_minutes", .integer).notNull().defaults(to: 5)
                t.column("idle_handling_mode", .text).notNull().defaults(to: "truncate")
                t.column("heartbeat_interval_seconds", .integer).notNull().defaults(to: 5)
                t.column("retention_days", .integer).notNull().defaults(to: 90)
                t.column("launch_at_login", .integer).notNull().defaults(to: 1)
                t.column("show_seconds_in_summaries", .integer).notNull().defaults(to: 0)
                t.column("created_at", .text).notNull()
                t.column("updated_at", .text).notNull()
                t.column("deleted_at", .text)
            }

            try db.create(index: "idx_sessions_started_at", on: "sessions", columns: ["started_at"])
            try db.create(index: "idx_sessions_ended_at", on: "sessions", columns: ["ended_at"])
            try db.create(index: "idx_sessions_project_id", on: "sessions", columns: ["project_id"])
            try db.create(index: "idx_sessions_bundle_id", on: "sessions", columns: ["bundle_id"])
            try db.create(index: "idx_parse_rules_bundle", on: "parse_rules", columns: ["bundle_id", "priority"])
        }

        return migrator
    }
}
