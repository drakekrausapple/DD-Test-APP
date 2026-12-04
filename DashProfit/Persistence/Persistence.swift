import Foundation
import os
import SwiftData

enum Persistence {
    static let schema = Schema([
        OfferRecord.self, DeliveryRecord.self, WaitRecord.self, RestaurantRecord.self,
        TripRecord.self, ExpenseRecord.self,
    ])

    /// Bumped whenever the schema changes; a copy of the store is kept before the first
    /// launch with a new version.
    static let schemaVersion = 2

    /// Set when the on-disk store could not be opened and an in-memory store is used.
    private(set) static var loadError: String?

    /// One container for the whole app process (UI, App Intents, notification actions).
    static let container: ModelContainer = {
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        return makeContainer(inMemory: isTesting)
    }()

    static func makeContainer(inMemory: Bool) -> ModelContainer {
        if !inMemory {
            StoreBackup.backupBeforeMigration(version: schemaVersion)
        }
        do {
            let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            // Keep the app usable (analysis still works) and explain the problem in Settings.
            // The store on disk and its backup are left untouched so no data is lost.
            Log.storage.error("Store could not be opened: \(error.localizedDescription, privacy: .public)")
            loadError = error.localizedDescription
            return inMemoryFallback()
        }
    }

    /// Opens (or creates) a store at a specific file, used by migration tests.
    static func makeContainer(url: URL) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, url: url)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    private static func inMemoryFallback() -> ModelContainer {
        let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        do {
            return try ModelContainer(for: schema, configurations: [memory])
        } catch {
            fatalError("Could not create an in-memory SwiftData store: \(error)")
        }
    }
}

/// Copies the SwiftData store before the first launch with a new schema version, so an
/// unexpected migration problem can never destroy the driver's history.
enum StoreBackup {
    static let versionKey = "dashprofit.storeSchemaVersion"

    static var storeURL: URL { URL.applicationSupportDirectory.appending(path: "default.store") }
    static var backupDirectory: URL { URL.applicationSupportDirectory.appending(path: "StoreBackups", directoryHint: .isDirectory) }

    static func backupBeforeMigration(
        version: Int, defaults: UserDefaults = .standard, fileManager: FileManager = .default,
        storeURL: URL = StoreBackup.storeURL, backupDirectory: URL = StoreBackup.backupDirectory
    ) {
        let previous = defaults.integer(forKey: versionKey)
        guard previous < version else { return }
        defer { defaults.set(version, forKey: versionKey) }
        guard fileManager.fileExists(atPath: storeURL.path) else { return }
        let target = backupDirectory.appending(path: "before-v\(version)", directoryHint: .isDirectory)
        do {
            try? fileManager.removeItem(at: target)
            try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
            for suffix in ["", "-shm", "-wal"] {
                let source = URL(fileURLWithPath: storeURL.path + suffix)
                guard fileManager.fileExists(atPath: source.path) else { continue }
                try fileManager.copyItem(at: source, to: target.appending(path: "default.store" + suffix))
            }
            // Keep only the newest backup.
            let others = (try? fileManager.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)) ?? []
            for url in others where url.lastPathComponent != target.lastPathComponent {
                try? fileManager.removeItem(at: url)
            }
            Log.storage.info("Store backed up before schema v\(version, privacy: .public)")
        } catch {
            Log.storage.error("Store backup failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
