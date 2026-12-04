import DashProfitCore
import Foundation

/// Subscription cache, rewarded-ad unlocks and the owner build's "Preview as Free"
/// switch, in UserDefaults. Nothing here leaves the iPhone.
final class MonetizationStore {
    static let shared = MonetizationStore()

    enum Key {
        static let entitlement = "dashprofit.entitlement.v1"
        static let rewards = "dashprofit.rewardLedger.v1"
        static let lastRewardedAt = "dashprofit.lastRewardedAt.v1"
        static let previewAsFree = "dashprofit.previewAsFree.v1"
    }

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadEntitlement() -> EntitlementSnapshot? { load(EntitlementSnapshot.self, Key.entitlement) }
    func saveEntitlement(_ snapshot: EntitlementSnapshot?) { save(snapshot, Key.entitlement) }

    func loadRewards() -> RewardLedger { load(RewardLedger.self, Key.rewards) ?? RewardLedger() }
    func saveRewards(_ ledger: RewardLedger) { save(ledger, Key.rewards) }

    var lastRewardedAt: Date? {
        get { defaults.object(forKey: Key.lastRewardedAt) as? Date }
        set { defaults.set(newValue, forKey: Key.lastRewardedAt) }
    }

    var previewAsFree: Bool {
        get { defaults.bool(forKey: Key.previewAsFree) }
        set { defaults.set(newValue, forKey: Key.previewAsFree) }
    }

    private func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do {
            return try decoder.decode(type, from: data)
        } catch {
            Log.store.error("Couldn't read \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func save<T: Encodable>(_ value: T?, _ key: String) {
        guard let value else {
            defaults.removeObject(forKey: key)
            return
        }
        do {
            defaults.set(try encoder.encode(value), forKey: key)
        } catch {
            Log.store.error("Couldn't save \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}
