import Foundation
import GRDB

struct Session: Codable, Equatable, Identifiable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "sessions"

    var id: String
    var bundleId: String
    var windowTitle: String?
    var projectId: String?
    var startedAt: String
    var endedAt: String?
    var idleSeconds: Int
    var wasIdleTruncated: Bool
    var createdAt: String
    var updatedAt: String
    var deletedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case bundleId = "bundle_id"
        case windowTitle = "window_title"
        case projectId = "project_id"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case idleSeconds = "idle_seconds"
        case wasIdleTruncated = "was_idle_truncated"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }

    init(
        id: String = UUID().uuidString,
        bundleId: String,
        windowTitle: String? = nil,
        projectId: String? = nil,
        startedAt: String = Timestamp.now(),
        endedAt: String? = nil,
        idleSeconds: Int = 0,
        wasIdleTruncated: Bool = false,
        createdAt: String = Timestamp.now(),
        updatedAt: String = Timestamp.now(),
        deletedAt: String? = nil
    ) {
        self.id = id
        self.bundleId = bundleId
        self.windowTitle = windowTitle
        self.projectId = projectId
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.idleSeconds = idleSeconds
        self.wasIdleTruncated = wasIdleTruncated
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}
