import DashProfitCore
import SwiftData
import XCTest
@testable import DashProfit

/// The ad layer as the app wires it: IDs from the built Info.plist, and `AdPolicy` fed
/// with the app's real state.
@MainActor
final class AdPlacementTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var directory: URL!

    override func setUp() {
        super.setUp()
        suiteName = "dashprofit.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func makeModel(latest: OfferAnalysis? = nil) -> AppModel {
        let store = SharedStore(defaults: defaults, directory: directory)
        if let latest { store.saveLatest(latest) }
        let profitStore = ProfitStore(defaults: defaults)
        let container = Persistence.makeContainer(inMemory: true)
        return AppModel(store: store, profitStore: profitStore, container: container, tracker: MileageTracker(container: container, store: profitStore))
    }

    private func makeStore(pro: Bool = false) -> StoreService {
        let monetization = MonetizationStore(defaults: defaults)
        if pro {
            monetization.saveEntitlement(EntitlementSnapshot(
                status: .active, productID: ProProducts.yearly, expirationDate: Date().addingTimeInterval(30 * 86_400),
                willAutoRenew: true, verifiedAt: Date()
            ))
        }
        return StoreService(store: monetization)
    }

    func testBuiltAppCarriesGoogleSampleIDsByDefault() {
        let ads = AdService(bundle: .main)
        XCTAssertEqual(ads.appID, "ca-app-pub-3940256099942544~1458002511")
        XCTAssertEqual(ads.unitID(for: .insightsBanner), "ca-app-pub-3940256099942544/2435281174")
        XCTAssertEqual(ads.unitID(for: .rewardedAnalytics), "ca-app-pub-3940256099942544/1712485313")
        XCTAssertTrue(ads.usesTestAds, "Only test ads until real IDs are configured")
    }

    func testFreeUserSeesBannersOnlyAfterConsent() {
        let ads = AdService(bundle: .main)
        let model = makeModel()
        let store = makeStore()
        XCTAssertEqual(ads.blockReason(.insightsBanner, store: store, model: model), .noConsent)
        XCTAssertNil(ads.blockReason(.insightsBanner, store: store, model: model, assumeConsent: true))
    }

    func testProNeverSeesAds() {
        let ads = AdService(bundle: .main)
        let model = makeModel()
        let store = makeStore(pro: true)
        XCTAssertTrue(store.isPro)
        for placement in AdPlacement.allCases {
            XCTAssertEqual(ads.blockReason(placement, store: store, model: model, userInitiated: true, assumeConsent: true), .pro, placement.rawValue)
        }
    }

    func testNoAdsRightAfterAnOfferCheck() {
        let ads = AdService(bundle: .main)
        let model = makeModel(latest: OfferEvaluator.evaluate(Offer(payout: 9, miles: 4), now: Date().addingTimeInterval(-30)))
        let store = makeStore()
        XCTAssertEqual(ads.blockReason(.insightsBanner, store: store, model: model, assumeConsent: true), .offerDecision)
        XCTAssertEqual(ads.blockReason(.rewardedAnalytics, store: store, model: model, userInitiated: true, assumeConsent: true), .offerDecision)
    }

    func testRewardedAdsOnlyPlayWhenAskedFor() {
        let ads = AdService(bundle: .main)
        let model = makeModel()
        let store = makeStore()
        XCTAssertEqual(ads.blockReason(.rewardedAnalytics, store: store, model: model, assumeConsent: true), .notUserInitiated)
        XCTAssertNil(ads.blockReason(.rewardedAnalytics, store: store, model: model, userInitiated: true, assumeConsent: true))
    }

    func testMissingIDsTurnAdsOff() {
        let ads = AdService(bundle: Bundle(for: AdPlacementTests.self))
        XCTAssertNil(ads.appID)
        XCTAssertNil(ads.unitID(for: .insightsBanner))
        XCTAssertEqual(ads.blockReason(.insightsBanner, store: makeStore(), model: makeModel(), assumeConsent: true), .notConfigured)
    }
}
