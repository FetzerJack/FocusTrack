import Foundation
import GRDB

struct ParseRule: Codable, Equatable, Identifiable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "parse_rules"

    var id: String
    var bundleId: String
    var bundleIdPattern: String?
    var name: String
    var titleRegex: String
    var projectCaptureGroup: Int
    var priority: Int
    var isBuiltin: Bool
    var createdAt: String
    var updatedAt: String
    var deletedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case bundleId = "bundle_id"
        case bundleIdPattern = "bundle_id_pattern"
        case name
        case titleRegex = "title_regex"
        case projectCaptureGroup = "project_capture_group"
        case priority
        case isBuiltin = "is_builtin"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }

    init(
        id: String = UUID().uuidString,
        bundleId: String,
        bundleIdPattern: String? = nil,
        name: String,
        titleRegex: String,
        projectCaptureGroup: Int,
        priority: Int = 0,
        isBuiltin: Bool = false,
        createdAt: String = Timestamp.now(),
        updatedAt: String = Timestamp.now(),
        deletedAt: String? = nil
    ) {
        self.id = id
        self.bundleId = bundleId
        self.bundleIdPattern = bundleIdPattern
        self.name = name
        self.titleRegex = titleRegex
        self.projectCaptureGroup = projectCaptureGroup
        self.priority = priority
        self.isBuiltin = isBuiltin
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}
