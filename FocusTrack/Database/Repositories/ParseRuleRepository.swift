import Foundation
import GRDB

struct ParseRuleRepository {
    let dbQueue: DatabaseQueue

    init(_ dbQueue: DatabaseQueue) { self.dbQueue = dbQueue }

    func insert(_ rule: ParseRule) throws {
        var rule = rule
        try dbQueue.write { db in try rule.insert(db) }
    }

    func fetchById(_ id: String) throws -> ParseRule? {
        try dbQueue.read { db in
            try ParseRule
                .filter(Column("id") == id && Column("deleted_at") == nil)
                .fetchOne(db)
        }
    }

    func update(_ rule: ParseRule) throws {
        var rule = rule
        rule.updatedAt = Timestamp.now()
        try dbQueue.write { db in try rule.update(db) }
    }

    func softDelete(_ id: String) throws {
        let now = Timestamp.now()
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE parse_rules SET deleted_at = ?, updated_at = ? WHERE id = ?",
                arguments: [now, now, id]
            )
        }
    }

    /// Active rules (not soft-deleted) where either `bundle_id` matches exactly or
    /// `bundle_id_pattern` GLOB-matches the supplied bundle id. Ordered by priority asc.
    func findActiveForBundleId(_ bundleId: String) throws -> [ParseRule] {
        try dbQueue.read { db in
            try ParseRule.fetchAll(
                db,
                sql: """
                SELECT * FROM parse_rules
                WHERE deleted_at IS NULL
                  AND (bundle_id = :bid
                       OR (bundle_id_pattern IS NOT NULL AND :bid GLOB bundle_id_pattern))
                ORDER BY priority ASC
                """,
                arguments: ["bid": bundleId]
            )
        }
    }

    func fetchAll() throws -> [ParseRule] {
        try dbQueue.read { db in
            try ParseRule
                .filter(Column("deleted_at") == nil)
                .order(Column("bundle_id"), Column("priority"))
                .fetchAll(db)
        }
    }
}
