import Foundation
import GRDB

/// Per-session CSV export. Spec §8.1.
///
/// Each session whose interval overlaps `range` produces one row. The
/// `date` column is the literal local date of `started_at` (no pro-rating
/// across midnight) — matches the spec's wording and makes round-trips
/// predictable for power users who reimport the CSV.
struct SessionCSVExporter {

    let dbQueue: DatabaseQueue

    static let header: [String] = [
        "date", "project", "app", "window_title",
        "started_at", "ended_at",
        "duration_seconds", "idle_seconds", "was_idle_truncated",
    ]

    func render(range: DateRange) throws -> Data {
        let rows = try renderRows(range: range)
        var writer = CSVWriter()
        writer.appendRow(Self.header)
        for row in rows { writer.appendRow(row) }
        return writer.data()
    }

    func export(range: DateRange, to url: URL) throws {
        try render(range: range).write(to: url)
    }

    /// Exposed for tests — returns the data rows (no header) as raw fields.
    func renderRows(range: DateRange) throws -> [[String]] {
        let sessions = try fetchSessions(in: range)
        let projects = try projectsById()
        let apps = try appsByBundleId()

        let dayFmt = Self.dayFormatter
        let isoFmt = Self.localISOFormatter

        return sessions.map { s -> [String] in
            let start = Timestamp.parse(s.startedAt)
            let end = s.endedAt.flatMap(Timestamp.parse)

            let date = start.map { dayFmt.string(from: $0) } ?? ""
            let startedISO = start.map { isoFmt.string(from: $0) } ?? s.startedAt
            let endedISO = end.map { isoFmt.string(from: $0) } ?? ""

            let durationSeconds: Int = {
                guard let s = start, let e = end else { return 0 }
                return max(0, Int(e.timeIntervalSince(s).rounded()))
            }()

            // Project NULL renders as empty string for per-session export
            // (Pass 5 spec-confirmed). Daily rollup uses "(Unattributed)".
            let projectName = s.projectId.flatMap { projects[$0]?.name } ?? ""
            let appName = apps[s.bundleId]?.displayName ?? s.bundleId

            return [
                date,
                projectName,
                appName,
                s.windowTitle ?? "",
                startedISO,
                endedISO,
                String(durationSeconds),
                String(s.idleSeconds),
                s.wasIdleTruncated ? "true" : "false",
            ]
        }
    }

    static func suggestedFilename(range: DateRange) -> String {
        let fmt = dayFormatter
        let s = fmt.string(from: range.start)
        let endIncluded = range.end.addingTimeInterval(-1)
        let e = fmt.string(from: endIncluded)
        return "focustrack_sessions_\(s)_\(e).csv"
    }

    // MARK: - Helpers

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        return f
    }()

    static let localISOFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXX"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        return f
    }()

    private func fetchSessions(in range: DateRange) throws -> [Session] {
        let startTs = Timestamp.format(range.start)
        let endTs = Timestamp.format(range.end)
        return try dbQueue.read { db in
            try Session.fetchAll(
                db,
                sql: """
                SELECT * FROM sessions
                WHERE deleted_at IS NULL
                  AND started_at < :endTs
                  AND (ended_at IS NULL OR ended_at >= :startTs)
                ORDER BY started_at ASC
                """,
                arguments: ["startTs": startTs, "endTs": endTs]
            )
        }
    }

    private func projectsById() throws -> [String: Project] {
        try dbQueue.read { db in
            // Include deleted projects so historical sessions still resolve.
            let projects = try Project.fetchAll(db)
            return Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        }
    }

    private func appsByBundleId() throws -> [String: TrackedApp] {
        try dbQueue.read { db in
            let apps = try TrackedApp.fetchAll(db)
            return Dictionary(uniqueKeysWithValues: apps.map { ($0.bundleId, $0) })
        }
    }
}
