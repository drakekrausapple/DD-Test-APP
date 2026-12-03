import Foundation
import SwiftData

enum Persistence {
    static let schema = Schema([OfferRecord.self, DeliveryRecord.self, WaitRecord.self, RestaurantRecord.self])

    /// Set when the on-disk store could not be opened and an in-memory store is used.
    private(set) static var loadError: String?

    /// One container for the whole app process (UI, App Intents, notification actions).
    static let container: ModelContainer = {
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        return makeContainer(inMemory: isTesting)
    }()

    static func makeContainer(inMemory: Bool) -> ModelContainer {
        do {
            let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            // Keep the app usable (analysis still works) and explain the problem in Settings.
            loadError = error.localizedDescription
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            do {
                return try ModelContainer(for: schema, configurations: [memory])
            } catch {
                fatalError("Could not create an in-memory SwiftData store: \(error)")
            }
        }
    }
}
