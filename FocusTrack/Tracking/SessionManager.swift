import Foundation
import GRDB
import os

/// Transactionally closes the open session and opens a new one on every
/// `FocusEvent`. Spec §5.2 + §5.3 idle integration + §5.4 project resolve.
///
/// In-memory state (idle accumulator + active idle window) is reset at app
/// launch — pending accumulation across a crash is acceptable for MVP.
final class SessionManager: IdleSink {

    private let sessions: SessionRepository
    private let nameExtractor: ProjectNameExtractor
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "sessions")

    /// Active idle window in `.include` mode. While set, the gap between
    /// `idleStart` and the next close is added to `pendingIdleSeconds`.
    private var idleStart: Date?
    /// Idle seconds accrued for the *current open session*, awaiting flush
    /// on close.
    private var pendingIdleSeconds: TimeInterval = 0

    init(sessions: SessionRepository, nameExtractor: ProjectNameExtractor) {
        self.sessions = sessions
        self.nameExtractor = nameExtractor
    }

    /// Closes any open session and opens a new one for `event`. Both the
    /// close and the project upsert + insert run inside a single GRDB
    /// transaction so the "at most one open session" invariant cannot be
    /// violated by partial failure.
    func handle(event: FocusEvent) throws {
        let nowTimestamp = Timestamp.format(event.timestamp)
        let normalizedNew = TitleNormalizer.normalize(event.windowTitle)
        let resolvedName = nameExtractor.extractName(
            bundleId: event.bundleId,
            title: event.windowTitle
        )

        try sessions.dbQueue.write { db in
            if let openSession = try Session
                .filter(Column("ended_at") == nil && Column("deleted_at") == nil)
                .fetchOne(db)
            {
                let normalizedOpen = TitleNormalizer.normalize(openSession.windowTitle ?? "")
                if openSession.bundleId == event.bundleId, normalizedOpen == normalizedNew {
                    return  // Defensive dedup; FocusMonitor already filters.
                }
                let idleSeconds = flushIdleAccumulator(closingAt: event.timestamp)
                try db.execute(
                    sql: """
                    UPDATE sessions
                    SET ended_at = ?,
                        idle_seconds = idle_seconds + ?,
                        updated_at = ?
                    WHERE id = ?
                    """,
                    arguments: [nowTimestamp, idleSeconds, nowTimestamp, openSession.id]
                )
            }

            let projectId = try resolvedName.flatMap { try upsertProject(name: $0, db: db) }

            var newSession = Session(
                bundleId: event.bundleId,
                windowTitle: event.windowTitle,
                projectId: projectId,
                startedAt: nowTimestamp,
                createdAt: nowTimestamp,
                updatedAt: nowTimestamp
            )
            try newSession.insert(db)
        }
    }

    /// Bumps `updated_at` on the open session (if any). Called periodically
    /// while the app is alive so a force-quit / crash leaves a recent
    /// timestamp we can use to retro-close the orphan on next launch.
    func touchOpenSession() {
        let now = Timestamp.now()
        do {
            try sessions.dbQueue.write { db in
                try db.execute(
                    sql: """
                    UPDATE sessions
                    SET updated_at = ?
                    WHERE ended_at IS NULL AND deleted_at IS NULL
                    """,
                    arguments: [now]
                )
            }
        } catch {
            logger.error("touchOpenSession failed: \(error.localizedDescription)")
        }
    }

    /// Closes any session left open by a previous crash / force-quit.
    /// `ended_at` is set to the row's existing `updated_at` — that's the
    /// last point in time we know the app was alive interacting with it.
    /// Idempotent; safe to call on every launch.
    func closeOrphanSessions() throws {
        try sessions.dbQueue.write { db in
            try db.execute(
                sql: """
                UPDATE sessions
                SET ended_at = updated_at
                WHERE ended_at IS NULL
                  AND deleted_at IS NULL
                """
            )
        }
    }

    /// Closes any open session at now, flushing any pending idle.
    func finalizeOpenSession() throws {
        let now = Date()
        let nowTimestamp = Timestamp.format(now)
        let idleSeconds = flushIdleAccumulator(closingAt: now)
        try sessions.dbQueue.write { db in
            try db.execute(
                sql: """
                UPDATE sessions
                SET ended_at = ?,
                    idle_seconds = idle_seconds + ?,
                    updated_at = ?
                WHERE ended_at IS NULL AND deleted_at IS NULL
                """,
                arguments: [nowTimestamp, idleSeconds, nowTimestamp]
            )
        }
    }

    // MARK: - IdleSink

    /// `.truncate` mode: end the open session at `idleStart`, set the
    /// truncation flag, and flush any pending accumulator. The next
    /// `FocusEvent` will open a fresh session.
    func applyIdleTruncation(at idleStart: Date) {
        let timestamp = Timestamp.format(idleStart)
        let idleSeconds = flushIdleAccumulator(closingAt: idleStart)
        do {
            try sessions.dbQueue.write { db in
                try db.execute(
                    sql: """
                    UPDATE sessions
                    SET ended_at = ?,
                        was_idle_truncated = 1,
                        idle_seconds = idle_seconds + ?,
                        updated_at = ?
                    WHERE ended_at IS NULL AND deleted_at IS NULL
                    """,
                    arguments: [timestamp, idleSeconds, timestamp]
                )
            }
        } catch {
            logger.error("idle truncation write failed: \(error.localizedDescription)")
        }
    }

    /// `.include` mode: mark the start of an idle gap. No DB write.
    func beginIdleAccumulation(from idleStart: Date) {
        // Keep the earlier start if already in an idle window — the idle
        // period is contiguous from the first crossing.
        if self.idleStart == nil {
            self.idleStart = idleStart
        }
    }

    /// `.include` mode: close the active idle window and add its duration
    /// to the pending accumulator for flush on next session close.
    func endIdleAccumulation(at idleEnd: Date) {
        guard let start = idleStart else { return }
        let delta = max(0, idleEnd.timeIntervalSince(start))
        pendingIdleSeconds += delta
        idleStart = nil
    }

    // MARK: -

    /// Returns idle seconds to add to the closing session's `idle_seconds`
    /// column AND clears in-memory state for the next session.
    private func flushIdleAccumulator(closingAt closeTime: Date) -> Int {
        var total = pendingIdleSeconds
        if let start = idleStart {
            total += max(0, closeTime.timeIntervalSince(start))
            idleStart = nil
        }
        pendingIdleSeconds = 0
        return Int(total.rounded())
    }

    /// Case-insensitive lookup, palette-colored insert if missing. Runs
    /// inside the caller's transaction.
    private func upsertProject(name: String, db: Database) throws -> String {
        if let existing = try Project.fetchOne(
            db,
            sql: """
            SELECT * FROM projects
            WHERE deleted_at IS NULL
              AND archived = 0
              AND LOWER(name) = LOWER(?)
            LIMIT 1
            """,
            arguments: [name]
        ) {
            return existing.id
        }
        var project = Project(name: name, colorHex: ProjectColorPalette.color(for: name))
        try project.insert(db)
        return project.id
    }
}
