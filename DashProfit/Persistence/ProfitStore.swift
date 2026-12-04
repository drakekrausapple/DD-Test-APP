import DashProfitCore
import Foundation

/// App-only settings for profit tracking (the Live Scan extension never needs them), kept
/// in the app's own UserDefaults as JSON. Missing or damaged values fall back to defaults.
final class ProfitStore {
    static let shared = ProfitStore()

    enum Key {
        static let settings = "dashprofit.profitSettings.v1"
        static let trackerState = "dashprofit.trackerState.v1"
        static let milestones = "dashprofit.milestones.v1"
        static let weeklyReport = "dashprofit.weeklyReportNotification.v1"
    }

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadSettings() -> ProfitSettings { load(ProfitSettings.self, Key.settings) ?? ProfitSettings() }
    func saveSettings(_ settings: ProfitSettings) { save(settings, Key.settings) }

    func loadTrackerState() -> TrackerState? { load(TrackerState.self, Key.trackerState) }
    func saveTrackerState(_ state: TrackerState?) {
        if let state { save(state, Key.trackerState) } else { defaults.removeObject(forKey: Key.trackerState) }
    }

    func loadMilestones() -> MilestoneLedger { load(MilestoneLedger.self, Key.milestones) ?? MilestoneLedger() }
    func saveMilestones(_ ledger: MilestoneLedger) { save(ledger, Key.milestones) }

    var weeklyReportEnabled: Bool {
        get { defaults.bool(forKey: Key.weeklyReport) }
        set { defaults.set(newValue, forKey: Key.weeklyReport) }
    }

    func resetAll() {
        for key in [Key.settings, Key.trackerState, Key.milestones, Key.weeklyReport] {
            defaults.removeObject(forKey: key)
        }
    }

    private func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? encoder.encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}
