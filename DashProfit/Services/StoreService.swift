import DashProfitCore
import Foundation
import Observation
import StoreKit

/// DashProfit Pro through StoreKit 2: products, purchases, restore, entitlement and
/// rewarded-ad unlocks. Access is decided by `EntitlementResolver` (DashProfitCore) from
/// verified transactions only, and cached so Pro keeps working offline.
@MainActor
@Observable
final class StoreService {
    static let shared = StoreService()

    enum LoadState: Equatable {
        case idle, loading, loaded
        /// No products came back (no network, or a build that isn't from the App Store).
        case unavailable(String)
    }

    enum PurchaseOutcome: Equatable {
        case purchased, pending, cancelled
    }

    enum StoreError: LocalizedError {
        case failedVerification

        var errorDescription: String? {
            "The App Store couldn't verify this purchase, so Pro wasn't unlocked. If you were charged, use Restore Purchases or contact Apple support."
        }
    }

    private(set) var products: [Product] = []
    private(set) var loadState: LoadState = .idle
    private(set) var snapshot: EntitlementSnapshot?
    private(set) var rewards: RewardLedger
    private(set) var lastRewardedAt: Date?
    /// Changes when a rewarded unlock or a subscription expires, so gated screens update.
    private(set) var clock = Date()
    /// Owner build only: show the app as a free user sees it (ads and locks included).
    var previewAsFree: Bool {
        didSet { store.previewAsFree = previewAsFree }
    }

    @ObservationIgnored private let store: MonetizationStore
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var expiryTask: Task<Void, Never>?

    init(store: MonetizationStore = .shared) {
        self.store = store
        snapshot = store.loadEntitlement()
        rewards = store.loadRewards()
        lastRewardedAt = store.lastRewardedAt
        previewAsFree = store.previewAsFree
        scheduleExpiryRefresh()
    }

    /// A build made for the owner's own iPhone (the CI sideload build). Pro is unlocked
    /// there because App Store purchases can't work in a sideloaded app. Never set for
    /// App Store builds.
    static var isOwnerBuild: Bool {
        #if DASHPROFIT_OWNER_BUILD
        return true
        #else
        return false
        #endif
    }

    // MARK: - Access

    /// Paid Pro (or the owner build), not counting rewarded unlocks.
    var isPro: Bool {
        _ = clock
        if Self.isOwnerBuild && !previewAsFree { return true }
        return EntitlementResolver.cachedAccess(snapshot, now: Date())
    }

    func allows(_ feature: ProFeature) -> Bool {
        _ = clock
        return AccessContext(isPro: isPro, rewardUnlockedUntil: rewards.unlockedUntil, now: Date()).allows(feature)
    }

    /// End of the current rewarded unlock, if one is running.
    var rewardUnlockedUntil: Date? {
        _ = clock
        guard rewards.isUnlocked(now: Date()) else { return nil }
        return rewards.unlockedUntil
    }

    // MARK: - Lifecycle

    /// Starts listening for transactions (renewals, refunds, Ask to Buy approvals,
    /// purchases made on another device) and loads products and entitlements.
    func start() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self?.refreshEntitlements()
            }
        }
        Task {
            for await result in Transaction.unfinished {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
            }
            await loadProducts()
            await refreshEntitlements()
        }
    }

    func loadProducts() async {
        loadState = .loading
        do {
            let loaded = try await Product.products(for: ProProducts.all)
            products = loaded.sorted { $0.price > $1.price }
            loadState = loaded.isEmpty
                ? .unavailable("Subscriptions aren't available right now. This happens without an internet connection, and in builds that weren't installed from the App Store.")
                : .loaded
        } catch {
            Log.store.error("Loading products failed: \(error.localizedDescription, privacy: .public)")
            loadState = .unavailable("Couldn't reach the App Store. Check your connection and try again.")
        }
    }

    func product(_ id: String) -> Product? {
        products.first { $0.id == id }
    }

    /// Re-reads the subscription from StoreKit. Keeps the cached status when StoreKit
    /// returns nothing because it can't be reached.
    func refreshEntitlements(now: Date = Date()) async {
        var transactions: [ProTransaction] = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, ProProducts.all.contains(transaction.productID) else { continue }
            transactions.append(ProTransaction(transaction))
        }

        var renewalState: ProRenewalState?
        var willAutoRenew: Bool?
        var statusFailed = false
        if let subscription = products.first?.subscription {
            do {
                let statuses = try await subscription.status
                if let best = statuses.max(by: { Self.rank($0.state) < Self.rank($1.state) }) {
                    renewalState = ProRenewalState(best.state)
                    if case .verified(let info) = best.renewalInfo {
                        willAutoRenew = info.willAutoRenew
                    }
                }
            } catch {
                statusFailed = true
                Log.store.error("Subscription status failed: \(error.localizedDescription, privacy: .public)")
            }
        }

        var latest: ProTransaction?
        for id in ProProducts.all {
            if case .verified(let transaction)? = await Transaction.latest(for: id) {
                let candidate = ProTransaction(transaction)
                if (candidate.expirationDate ?? .distantPast) > (latest?.expirationDate ?? .distantPast) {
                    latest = candidate
                }
            }
        }

        let resolved = EntitlementResolver.resolve(
            transactions: transactions, renewalState: renewalState, willAutoRenew: willAutoRenew,
            latestKnownTransaction: latest, now: now
        )
        if !resolved.grantsPro, statusFailed, transactions.isEmpty, EntitlementResolver.cachedAccess(snapshot, now: now) {
            // Offline: keep what was last verified until it expires.
            return
        }
        snapshot = resolved
        store.saveEntitlement(resolved)
        scheduleExpiryRefresh()
    }

    // MARK: - Purchases

    /// Handles the result of `purchase(product)` (SwiftUI's purchase action).
    func handle(_ result: Product.PurchaseResult) async throws -> PurchaseOutcome {
        switch result {
        case .success(let verification):
            guard case .verified(let transaction) = verification else {
                throw StoreError.failedVerification
            }
            await transaction.finish()
            await refreshEntitlements()
            return .purchased
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    /// Restore Purchases: asks the App Store for this Apple ID's transactions.
    func restore() async throws {
        try await AppStore.sync()
        await refreshEntitlements()
    }

    // MARK: - Rewarded unlocks

    func beginRewardedPresentation() -> UUID {
        let token = rewards.beginPresentation()
        store.saveRewards(rewards)
        return token
    }

    /// Grants the unlock for `token`. Returns false for a repeated or over-limit grant.
    @discardableResult
    func grantReward(token: UUID, now: Date = Date()) -> Bool {
        let granted = rewards.redeem(token: token, now: now)
        if granted {
            lastRewardedAt = now
            store.lastRewardedAt = now
        }
        store.saveRewards(rewards)
        scheduleExpiryRefresh()
        return granted
    }

    func cancelRewardedPresentation() {
        rewards.cancelPresentation()
        store.saveRewards(rewards)
    }

    // MARK: - Helpers

    /// Wakes gated screens when the next unlock or subscription period ends.
    private func scheduleExpiryRefresh() {
        expiryTask?.cancel()
        let now = Date()
        let candidates = [rewards.unlockedUntil, snapshot?.expirationDate].compactMap { $0 }.filter { $0 > now }
        guard let next = candidates.min() else { return }
        let delay = next.timeIntervalSince(now) + 1
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.clock = Date()
            if let expiration = self.snapshot?.expirationDate, expiration <= Date() {
                await self.refreshEntitlements()
            }
            self.scheduleExpiryRefresh()
        }
    }

    private static func rank(_ state: Product.SubscriptionInfo.RenewalState) -> Int {
        switch state {
        case .subscribed: return 5
        case .inGracePeriod: return 4
        case .inBillingRetryPeriod: return 3
        case .expired: return 2
        case .revoked: return 1
        default: return 0
        }
    }
}

extension ProTransaction {
    init(_ transaction: Transaction) {
        self.init(
            productID: transaction.productID, purchaseDate: transaction.purchaseDate,
            expirationDate: transaction.expirationDate, revocationDate: transaction.revocationDate,
            isUpgraded: transaction.isUpgraded
        )
    }
}

extension ProRenewalState {
    init(_ state: Product.SubscriptionInfo.RenewalState) {
        switch state {
        case .subscribed: self = .subscribed
        case .expired: self = .expired
        case .inBillingRetryPeriod: self = .inBillingRetryPeriod
        case .inGracePeriod: self = .inGracePeriod
        case .revoked: self = .revoked
        default: self = .unknown
        }
    }
}

extension Product {
    /// "month" or "year".
    var periodName: String {
        guard let period = subscription?.subscriptionPeriod else { return "" }
        switch period.unit {
        case .day: return period.value == 7 ? "week" : "day"
        case .week: return "week"
        case .month: return period.value == 12 ? "year" : "month"
        case .year: return "year"
        @unknown default: return ""
        }
    }

    var isYearly: Bool { periodName == "year" }
}
