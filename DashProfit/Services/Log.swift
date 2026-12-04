import os

/// Unified logging. Never log money amounts, coordinates, screenshot text or other
/// personal data: messages describe what happened, not the driver's data.
enum Log {
    private static let subsystem = "app.dashprofit"
    static let storage = Logger(subsystem: subsystem, category: "storage")
    static let mileage = Logger(subsystem: subsystem, category: "mileage")
    static let store = Logger(subsystem: subsystem, category: "purchases")
    static let ads = Logger(subsystem: subsystem, category: "ads")
    static let goals = Logger(subsystem: subsystem, category: "goals")
}
