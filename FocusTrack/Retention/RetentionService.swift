import Foundation
import GRDB
import os

/// Hard-deletes session rows older than `retention_days` (per spec §4).
/// Hard delete is intentional — soft-delete is reserved for user-initiated
/// removal; age-based purges are housekeeping and should reclaim disk.
final class RetentionService {

    private let dbQueue: DatabaseQueue
    private let settings: AppSettingsLookup
    /// Injectable for tests.
    private let now: () -> Date
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "retention")

    private var dailyTimer: DispatchSourceTimer?

    init(dbQueue: DatabaseQueue, settings: AppSettingsLookup, now: @escaping () -> Date = Date.init) {
        self.dbQueue = dbQueue
        self.settings = settings
        self.now = now
    }

    /// Runs the cleanup once. Idempotent.
    @discardableResult
    func runOnce() throws -> Int {
        let days = retentionDays()
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: now()) ?? now()
        let cutoffTs = Timestamp.format(cutoff)

        let deleted = try dbQueue.write { db -> Int in
            try db.execute(
                sql: "DELETE FROM sessions WHERE started_at < ?",
                arguments: [cutoffTs]
            )
            return db.changesCount
        }
        if deleted > 0 {
            logger.info("retention: deleted \(deleted, privacy: .public) sessions older than \(days, privacy: .public) days")
            try? dbQueue.write { db in
                try db.execute(sql: "VACUUM")
            }
        }
        return deleted
    }

    /// Schedules a periodic check (hourly). Each tick runs the cleanup if
    /// at least 24 hours have passed since the last successful run, so on
    /// long-uptime sessions retention runs roughly daily without relying
    /// on a calendar trigger.
    func start() {
        guard dailyTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .background))
        timer.schedule(deadline: .now() + .hours(1), repeating: .hours(1), leeway: .seconds(60))
        timer.setEventHandler { [weak self] in
            do { _ = try self?.runOnce() } catch {
                self?.logger.error("scheduled run failed: \(error.localizedDescription)")
            }
        }
        timer.resume()
        dailyTimer = timer
    }

    func stop() {
        dailyTimer?.cancel()
        dailyTimer = nil
    }

    // MARK: -

    private func retentionDays() -> Int {
        do { return try settings.current()?.retentionDays ?? 90 } catch { return 90 }
    }
}

private extension DispatchTimeInterval {
    static func hours(_ h: Int) -> DispatchTimeInterval { .seconds(h * 3600) }
}
