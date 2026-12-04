import DashProfitCore
import StoreKit
import StoreKitTest
import XCTest
@testable import DashProfit

/// Purchases against the local StoreKit configuration (DashProfit.storekit), with no
/// App Store account involved.
@MainActor
final class StoreKitTests: XCTestCase {
    private var session: SKTestSession!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        try await super.setUp()
        session = try SKTestSession(contentsOf: Self.configurationURL())
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        suiteName = "dashprofit.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        session?.clearTransactions()
        defaults?.removePersistentDomain(forName: suiteName)
        try await super.tearDown()
    }

    private static func configurationURL() throws -> URL {
        if let url = Bundle(for: StoreKitTests.self).url(forResource: "DashProfit", withExtension: "storekit") {
            return url
        }
        // The simulator can read the source folder directly.
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("DashProfit.storekit")
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw NSError(domain: "StoreKitTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "DashProfit.storekit not found"])
        }
        return source
    }

    private func makeService() -> StoreService {
        StoreService(store: MonetizationStore(defaults: defaults))
    }

    private func loadedService() async throws -> StoreService {
        let service = makeService()
        await service.loadProducts()
        XCTAssertEqual(service.loadState, .loaded)
        return service
    }

    /// StoreKit applies test-session changes asynchronously; re-check for a few seconds.
    private func eventually(_ service: StoreService, _ condition: () -> Bool) async {
        for _ in 0..<20 {
            await service.refreshEntitlements()
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    // MARK: - Products

    func testProductsLoadWithAppStorePricesAndPeriods() async throws {
        let service = try await loadedService()
        XCTAssertEqual(Set(service.products.map(\.id)), Set(ProProducts.all))
        let monthly = try XCTUnwrap(service.product(ProProducts.monthly))
        let yearly = try XCTUnwrap(service.product(ProProducts.yearly))
        XCTAssertEqual(monthly.price, Decimal(string: "4.99"))
        XCTAssertEqual(yearly.price, Decimal(string: "39.99"))
        XCTAssertEqual(monthly.periodName, "month")
        XCTAssertEqual(yearly.periodName, "year")
        XCTAssertEqual(service.products.first?.id, ProProducts.yearly, "Yearly is listed first")
        XCTAssertEqual(monthly.subscription?.subscriptionGroupID, yearly.subscription?.subscriptionGroupID)
    }

    // MARK: - Purchases

    func testFreeUserHasNoProFeatures() async throws {
        let service = try await loadedService()
        await service.refreshEntitlements()
        XCTAssertFalse(service.isPro)
        for feature in ProFeature.allCases {
            XCTAssertFalse(service.allows(feature), feature.rawValue)
        }
        XCTAssertEqual(service.snapshot?.status, EntitlementSnapshot.Status.none)
    }

    func testPurchaseUnlocksProAndIsCachedForOfflineUse() async throws {
        let service = try await loadedService()
        let product = try XCTUnwrap(service.product(ProProducts.monthly))
        let outcome = try await service.handle(try await product.purchase())
        XCTAssertEqual(outcome, .purchased)
        XCTAssertTrue(service.isPro)
        XCTAssertEqual(service.snapshot?.status, .active)
        XCTAssertEqual(service.snapshot?.productID, ProProducts.monthly)
        for feature in ProFeature.allCases {
            XCTAssertTrue(service.allows(feature), feature.rawValue)
        }
        // The next launch reads the cached entitlement before StoreKit answers.
        XCTAssertTrue(makeService().isPro)
    }

    func testExpiredSubscriptionEndsPro() async throws {
        let service = try await loadedService()
        let product = try XCTUnwrap(service.product(ProProducts.yearly))
        _ = try await service.handle(try await product.purchase())
        XCTAssertTrue(service.isPro)

        try session.expireSubscription(productIdentifier: ProProducts.yearly)
        await eventually(service) { !service.isPro }
        XCTAssertFalse(service.isPro)
        XCTAssertEqual(service.snapshot?.status, .expired)
    }

    func testRefundRevokesPro() async throws {
        let service = try await loadedService()
        let product = try XCTUnwrap(service.product(ProProducts.monthly))
        _ = try await service.handle(try await product.purchase())
        XCTAssertTrue(service.isPro)

        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: transaction.identifier)
        await eventually(service) { !service.isPro }
        XCTAssertFalse(service.isPro)
        XCTAssertEqual(service.snapshot?.status, .revoked)
    }

    func testAskToBuyStaysLockedUntilApproved() async throws {
        session.askToBuyEnabled = true
        let service = try await loadedService()
        let product = try XCTUnwrap(service.product(ProProducts.monthly))
        let outcome = try await service.handle(try await product.purchase())
        XCTAssertEqual(outcome, .pending)
        await service.refreshEntitlements()
        XCTAssertFalse(service.isPro)
    }

    // MARK: - Rewarded unlocks

    func testRewardUnlocksOnlyRewardFeaturesForAnHour() throws {
        let service = makeService()
        let now = Date()
        let token = service.beginRewardedPresentation()
        XCTAssertTrue(service.grantReward(token: token, now: now))
        XCTAssertFalse(service.grantReward(token: token, now: now), "A repeated callback grants nothing")
        XCTAssertFalse(service.isPro)
        XCTAssertTrue(service.allows(.hotspots))
        XCTAssertTrue(service.allows(.advancedAnalytics))
        XCTAssertFalse(service.allows(.csvExport))
        XCTAssertFalse(service.allows(.adFree))
        XCTAssertFalse(service.allows(.advancedMileage))
        let until = try XCTUnwrap(service.rewardUnlockedUntil)
        XCTAssertEqual(until.timeIntervalSince(now), RewardLedger.unlockDuration, accuracy: 1)
        // Survives a relaunch.
        XCTAssertTrue(makeService().allows(.hotspots))
    }

    func testRewardsStopAtTheDailyLimit() {
        let service = makeService()
        // Noon, so the grants never straddle midnight.
        let now = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
        for index in 0..<RewardLedger.dailyLimit {
            let token = service.beginRewardedPresentation()
            XCTAssertTrue(service.grantReward(token: token, now: now.addingTimeInterval(Double(index) * 300)))
        }
        let token = service.beginRewardedPresentation()
        XCTAssertFalse(service.grantReward(token: token, now: now.addingTimeInterval(3_600)))
    }

    // MARK: - Paywall text

    func testPlanStatusLinesAreSpecific() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(PaywallView.statusLine(.none(at: date)))
        let renewing = EntitlementSnapshot(status: .active, productID: ProProducts.monthly, expirationDate: date, willAutoRenew: true, verifiedAt: date)
        XCTAssertTrue(PaywallView.statusLine(renewing)?.hasPrefix("Pro is active. Renews") == true)
        let ending = EntitlementSnapshot(status: .active, productID: ProProducts.monthly, expirationDate: date, willAutoRenew: false, verifiedAt: date)
        XCTAssertTrue(PaywallView.statusLine(ending)?.contains("won't renew") == true)
        XCTAssertTrue(PaywallView.statusLine(EntitlementSnapshot(status: .billingRetry, verifiedAt: date))?.contains("paused") == true)
        XCTAssertTrue(PaywallView.statusLine(EntitlementSnapshot(status: .revoked, verifiedAt: date))?.contains("refunded") == true)
    }
}
