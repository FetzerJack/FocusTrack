import Foundation
import GRDB

struct TrackedApp: Codable, Equatable, Identifiable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "tracked_apps"

    var id: String
    var bundleId: String
    var displayName: String
    var appPath: String?
    var iconData: Data?
    var enabled: Bool
    var createdAt: String
    var updatedAt: String
    var deletedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case bundleId = "bundle_id"
        case displayName = "display_name"
        case appPath = "app_path"
        case iconData = "icon_data"
        case enabled
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }

    init(
        id: String = UUID().uuidString,
        bundleId: String,
        displayName: String,
        appPath: String? = nil,
        iconData: Data? = nil,
        enabled: Bool = true,
        createdAt: String = Timestamp.now(),
        updatedAt: String = Timestamp.now(),
        deletedAt: String? = nil
    ) {
        self.id = id
        self.bundleId = bundleId
        self.displayName = displayName
        self.appPath = appPath
        self.iconData = iconData
        self.enabled = enabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}
