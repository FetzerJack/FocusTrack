import Foundation
import GRDB
import os

/// Wraps a GRDB DatabaseQueue. Migrations + seed data run on init.
///
/// Default singleton points at `~/Library/Application Support/FocusTrack/focustrack.sqlite`.
/// Tests should construct an instance with an explicit URL pointing at a temp directory.
final class DatabaseManager {

    static let shared: DatabaseManager = {
        do {
            return try DatabaseManager(databaseURL: DatabaseManager.defaultDatabaseURL)
        } catch {
            fatalError("Failed to bootstrap default DatabaseManager: \(error)")
        }
    }()

    let dbQueue: DatabaseQueue

    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "DatabaseManager")

    static var defaultDatabaseURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("FocusTrack/focustrack.sqlite")
    }

    init(databaseURL: URL) throws {
        let directory = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var configuration = Configuration()
        configuration.label = "FocusTrack"
        let queue = try DatabaseQueue(path: databaseURL.path, configuration: configuration)
        self.dbQueue = queue

        try Migrations.migrator.migrate(queue)
        try Seeder.seedIfNeeded(in: queue)
    }

    /// Forces lazy initialization of the shared instance.
    static func bootstrap() {
        _ = shared
    }
}
