import Foundation
import GRDB

struct Project: Codable, Equatable, Identifiable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "projects"

    var id: String
    var name: String
    var colorHex: String
    var archived: Bool
    var createdAt: String
    var updatedAt: String
    var deletedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case colorHex = "color_hex"
        case archived
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }

    init(
        id: String = UUID().uuidString,
        name: String,
        colorHex: String,
        archived: Bool = false,
        createdAt: String = Timestamp.now(),
        updatedAt: String = Timestamp.now(),
        deletedAt: String? = nil
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.archived = archived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}
