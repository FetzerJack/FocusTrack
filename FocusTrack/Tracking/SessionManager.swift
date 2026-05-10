import Foundation
import GRDB
import os

/// Transactionally closes the open session and opens a new one on every
/// `FocusEvent`. Spec §5.2.
///
/// Pass 2 inserts every session with `project_id = NULL`. Pass 3 will plug
/// the RulesEngine in here.
final class SessionManager {

    private let sessions: SessionRepository
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "sessions")

    init(sessions: SessionRepository) {
        self.sessions = sessions
    }

    /// Closes any open session and opens a new one for `event`. Both writes
    /// happen inside a single GRDB transaction so the "at most one open
    /// session" invariant cannot be violated by a partial failure.
    func handle(event: FocusEvent) throws {
        let now = Timestamp.format(event.timestamp)
        let normalizedNew = TitleNormalizer.normalize(event.windowTitle)

        try sessions.dbQueue.write { db in
            let openSession = try Session
                .filter(Column("ended_at") == nil && Column("deleted_at") == nil)
                .fetchOne(db)

            if let openSession = openSession {
                let normalizedOpen = TitleNormalizer.normalize(openSession.windowTitle ?? "")
                if openSession.bundleId == event.bundleId, normalizedOpen == normalizedNew {
                    return  // Defensive dedup; FocusMonitor already filters duplicates.
                }
                try db.execute(
                    sql: "UPDATE sessions SET ended_at = ?, updated_at = ? WHERE id = ?",
                    arguments: [now, now, openSession.id]
                )
            }

            var newSession = Session(
                bundleId: event.bundleId,
                windowTitle: event.windowTitle,
                projectId: nil,
                startedAt: now,
                createdAt: now,
                updatedAt: now
            )
            try newSession.insert(db)
        }
    }

    /// Sets `ended_at = now` on any open session. Called during app shutdown
    /// and on AX permission revocation.
    func finalizeOpenSession() throws {
        let now = Timestamp.now()
        try sessions.dbQueue.write { db in
            try db.execute(
                sql: """
                UPDATE sessions
                SET ended_at = ?, updated_at = ?
                WHERE ended_at IS NULL AND deleted_at IS NULL
                """,
                arguments: [now, now]
            )
        }
    }
}
