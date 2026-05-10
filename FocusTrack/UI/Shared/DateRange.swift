import Foundation

/// Half-open `[start, end)` interval in absolute time. Resolves date-range
/// presets to concrete bounds, anchored to local-calendar boundaries.
struct DateRange: Equatable {
    let start: Date
    let end: Date

    var duration: TimeInterval { end.timeIntervalSince(start) }

    func clip(_ interval: (Date, Date)) -> (Date, Date)? {
        let s = max(interval.0, start)
        let e = min(interval.1, end)
        return e > s ? (s, e) : nil
    }
}

enum DateRangePreset: String, CaseIterable, Identifiable {
    case today, yesterday, thisWeek, last7Days, thisMonth, custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .today: return "Today"
        case .yesterday: return "Yesterday"
        case .thisWeek: return "This Week"
        case .last7Days: return "Last 7 Days"
        case .thisMonth: return "This Month"
        case .custom: return "Custom…"
        }
    }
}

enum DateRangeResolver {
    /// Resolves a preset (and optional custom anchors) to concrete bounds.
    /// Calendar / now are injectable for tests.
    static func resolve(
        preset: DateRangePreset,
        customStart: Date? = nil,
        customEnd: Date? = nil,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> DateRange {
        let cal = calendar
        let todayStart = cal.startOfDay(for: now)
        let tomorrowStart = cal.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart

        switch preset {
        case .today:
            return DateRange(start: todayStart, end: tomorrowStart)
        case .yesterday:
            let y = cal.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart
            return DateRange(start: y, end: todayStart)
        case .thisWeek:
            let weekStart = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? todayStart
            let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) ?? tomorrowStart
            return DateRange(start: weekStart, end: weekEnd)
        case .last7Days:
            let start = cal.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
            return DateRange(start: start, end: tomorrowStart)
        case .thisMonth:
            let monthStart = cal.dateInterval(of: .month, for: now)?.start ?? todayStart
            let monthEnd = cal.date(byAdding: .month, value: 1, to: monthStart) ?? tomorrowStart
            return DateRange(start: monthStart, end: monthEnd)
        case .custom:
            let startOfStart = customStart.map(cal.startOfDay(for:)) ?? todayStart
            let endAnchor = customEnd ?? now
            let startOfEndDay = cal.startOfDay(for: endAnchor)
            let endExclusive = cal.date(byAdding: .day, value: 1, to: startOfEndDay) ?? tomorrowStart
            // Guarantee start ≤ end (end-exclusive).
            return DateRange(
                start: min(startOfStart, endExclusive),
                end: max(startOfStart, endExclusive)
            )
        }
    }
}
