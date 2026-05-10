import Foundation
import GRDB

enum IdleHandlingMode: String, Codable {
    case truncate
    case include
}

struct AppSettings: Codable, Equatable, Identifiable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "settings"

    /// Singleton row id. There is exactly one settings row.
    static let singletonId = "singleton"

    var id: String
    var idleTimeoutMinutes: Int
    var idleHandlingMode: String
    var heartbeatIntervalSeconds: Int
    var retentionDays: Int
    var launchAtLogin: Bool
    var showSecondsInSummaries: Bool
    var createdAt: String
    var updatedAt: String
    var deletedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case idleTimeoutMinutes = "idle_timeout_minutes"
        case idleHandlingMode = "idle_handling_mode"
        case heartbeatIntervalSeconds = "heartbeat_interval_seconds"
        case retentionDays = "retention_days"
        case launchAtLogin = "launch_at_login"
        case showSecondsInSummaries = "show_seconds_in_summaries"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }

    init(
        id: String = AppSettings.singletonId,
        idleTimeoutMinutes: Int = 5,
        idleHandlingMode: IdleHandlingMode = .truncate,
        heartbeatIntervalSeconds: Int = 5,
        retentionDays: Int = 90,
        launchAtLogin: Bool = true,
        showSecondsInSummaries: Bool = false,
        createdAt: String = Timestamp.now(),
        updatedAt: String = Timestamp.now(),
        deletedAt: String? = nil
    ) {
        self.id = id
        self.idleTimeoutMinutes = idleTimeoutMinutes
        self.idleHandlingMode = idleHandlingMode.rawValue
        self.heartbeatIntervalSeconds = heartbeatIntervalSeconds
        self.retentionDays = retentionDays
        self.launchAtLogin = launchAtLogin
        self.showSecondsInSummaries = showSecondsInSummaries
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}
