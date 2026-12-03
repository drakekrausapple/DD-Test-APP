import DashProfitCore
import SwiftData
import XCTest
@testable import DashProfit

final class SharedStoreTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!
    private var suiteName: String!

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

    private func makeStore() -> SharedStore { SharedStore(defaults: defaults, directory: directory) }

    func testSettingsRoundTrip() {
        let store = makeStore()
        var settings = DecisionSettings()
        settings.minimumPayoutPerMile = dec("1.75")
        settings.returnTrip.areas = SampleOffers.demoAreas
        store.saveSettings(settings)
        XCTAssertEqual(makeStore().loadSettings(), settings)
    }

    func testDefaultsWhenNothingSaved() {
        XCTAssertEqual(makeStore().loadSettings(), DecisionSettings())
        XCTAssertEqual(makeStore().loadPreferences(), NotificationPreferences())
        XCTAssertFalse(makeStore().loadOptions().retainScreenshots, "Screenshots must not be kept by default")
    }

    func testCorruptSettingsFallBackToDefaults() {
        defaults.set(Data("{not json".utf8), forKey: "dashprofit.settings.v1")
        XCTAssertEqual(makeStore().loadSettings(), DecisionSettings())
    }

    func testDuplicateCheckIsAtomicAndWindowed() {
        let store = makeStore()
        let now = Date()
        XCTAssertNil(store.checkAndRegisterDuplicate(fingerprint: "p950|m4.0", analysisID: UUID(), window: 180, now: now))
        XCTAssertNotNil(store.checkAndRegisterDuplicate(fingerprint: "p950|m4.0", analysisID: UUID(), window: 180, now: now.addingTimeInterval(30)))
        XCTAssertNil(store.checkAndRegisterDuplicate(fingerprint: "p950|m4.0", analysisID: UUID(), window: 180, now: now.addingTimeInterval(400)))
        XCTAssertNil(store.checkAndRegisterDuplicate(fingerprint: "p1200|m4.0", analysisID: UUID(), window: 180, now: now.addingTimeInterval(401)))
    }

    func testInboxDrainsInOrderAndOnce() {
        let store = makeStore()
        let base = Date()
        let first = OfferEvaluator.evaluate(Offer(payout: 9, miles: 4, source: .liveScan), now: base)
        let second = OfferEvaluator.evaluate(Offer(payout: 12, miles: 5, source: .liveScan), now: base.addingTimeInterval(5))
        store.enqueueInbox(second)
        store.enqueueInbox(first)
        XCTAssertEqual(store.drainInbox().map(\.id), [first.id, second.id])
        XCTAssertTrue(store.drainInbox().isEmpty)
    }

    func testRestaurantKnowledgeRoundTrip() {
        let store = makeStore()
        let knowledge = RestaurantStatsCalculator.insights(
            waits: (0..<4).map { WaitSample(merchantKey: "chipotle", minutes: 12, date: Date().addingTimeInterval(Double(-$0) * 3600)) },
            outcomes: [], ratings: ["chipotle": .slow], displayNames: ["chipotle": "Chipotle"],
            settings: DecisionSettings(), now: Date()
        )
        store.saveRestaurantKnowledge(knowledge)
        XCTAssertEqual(store.loadRestaurantKnowledge(), knowledge)
    }

    func testOptionsDecodeOldDataWithMissingKeys() throws {
        let data = Data(#"{"retainScreenshots":true}"#.utf8)
        let options = try JSONDecoder().decode(AppOptions.self, from: data)
        XCTAssertTrue(options.retainScreenshots)
        XCTAssertEqual(options.historyRetentionDays, 90)
        XCTAssertEqual(options.appearance, .dark)
    }
}

final class OfferProcessorTests: XCTestCase {
    private func makeStore() -> SharedStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        return SharedStore(defaults: UserDefaults(suiteName: "dashprofit.tests.\(UUID().uuidString)")!, directory: directory)
    }

    private func result(payout: Decimal?, miles: Decimal?, source: CaptureSource, at date: Date = Date()) -> PipelineResult {
        var confidence = FieldConfidence.certain
        if source.isOCR {
            confidence = FieldConfidence(Dictionary(uniqueKeysWithValues: OfferField.allCases.map { ($0, 0.97) }))
        }
        let offer = Offer(payout: payout, miles: miles, fieldConfidence: confidence, source: source)
        return PipelineResult(
            analysis: OfferEvaluator.evaluate(offer, now: date),
            parse: nil, recognizedLines: [], timings: PipelineTimings()
        )
    }

    func testScreenCapturesAreDeduplicated() async {
        let store = makeStore()
        let now = Date()
        let first = await OfferProcessor.finish(result(payout: dec("9.50"), miles: 4, source: .shortcut, at: now), sendNotification: false, store: store)
        let second = await OfferProcessor.finish(result(payout: dec("9.50"), miles: 4, source: .shortcut, at: now.addingTimeInterval(20)), sendNotification: false, store: store)
        XCTAssertFalse(first.isDuplicate)
        XCTAssertTrue(second.isDuplicate)
        XCTAssertEqual(second.duplicateOf?.analysisID, first.analysis.id)
        XCTAssertEqual(store.loadLatest()?.id, first.analysis.id, "A duplicate must not replace the latest result")
        XCTAssertTrue(second.summaryText(settings: DecisionSettings()).hasPrefix("Already analyzed"))
    }

    func testManualEntriesAreNeverDeduplicated() async {
        let store = makeStore()
        let first = await OfferProcessor.finish(result(payout: dec("9.50"), miles: 4, source: .manual), sendNotification: false, store: store)
        let second = await OfferProcessor.finish(result(payout: dec("9.50"), miles: 4, source: .manual), sendNotification: false, store: store)
        XCTAssertFalse(first.isDuplicate)
        XCTAssertFalse(second.isDuplicate)
    }

    func testUnreadableScreensAreNotTreatedAsDuplicatesOfEachOther() async {
        let store = makeStore()
        let first = await OfferProcessor.finish(result(payout: nil, miles: nil, source: .shortcut), sendNotification: false, store: store)
        let second = await OfferProcessor.finish(result(payout: nil, miles: nil, source: .shortcut), sendNotification: false, store: store)
        XCTAssertTrue(first.analysis.needsVerification)
        XCTAssertFalse(second.isDuplicate)
    }

    /// In the test host notifications have never been authorized, so the result must
    /// still reach the driver through the returned text.
    func testNotificationPermissionMissingFallsBackToText() async {
        let store = makeStore()
        let outcome = await OfferProcessor.finish(result(payout: dec("9.50"), miles: 4, source: .shortcut), sendNotification: true, store: store)
        switch outcome.notification {
        case .permissionNotDetermined, .permissionDenied:
            XCTAssertTrue(outcome.notification.needsFallback)
            let text = outcome.summaryText(settings: DecisionSettings())
            XCTAssertTrue(text.contains("ACCEPT") || text.contains("CONSIDER") || text.contains("DECLINE"), text)
            XCTAssertTrue(text.contains(outcome.notification.explanation), text)
        case .deliver:
            // A simulator where permission was granted earlier; delivery succeeded.
            break
        default:
            XCTFail("Unexpected decision \(outcome.notification)")
        }
    }
}

@MainActor
final class RepositoryTests: XCTestCase {
    private func makeRepository() -> OfferRepository {
        let container = Persistence.makeContainer(inMemory: true)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        return OfferRepository(context: ModelContext(container), screenshots: ScreenshotStore(directory: directory))
    }

    func testInsertDecisionAndRecheck() throws {
        let repository = makeRepository()
        let analysis = OfferEvaluator.evaluate(Offer(payout: dec("9.50"), miles: 4, merchants: ["Chipotle"]))
        repository.insert(analysis, recognizedText: "$9.50", screenshotFileName: nil)
        let record = try XCTUnwrap(repository.offer(id: analysis.id))
        XCTAssertEqual(record.payout, dec("9.50"))
        XCTAssertEqual(record.miles, 4)
        XCTAssertEqual(record.analysis, analysis)
        repository.setDecision(.declined, for: analysis.id)
        XCTAssertEqual(repository.offer(id: analysis.id)?.userDecision, .declined)
        // Inserting the same analysis again updates instead of duplicating.
        repository.insert(analysis, recognizedText: nil, screenshotFileName: nil)
        XCTAssertEqual(repository.offers().count, 1)
    }

    func testLoggedDeliveryTeachesRestaurantWaits() {
        let repository = makeRepository()
        let settings = DecisionSettings()
        for day in 0..<3 {
            repository.logDelivery(
                offerID: nil, date: Date().addingTimeInterval(Double(-day) * 86_400), merchantNames: ["Slow Burger"],
                actualPay: dec("8.00"), actualMinutes: 30, actualMiles: 5,
                waits: [(name: "Slow Burger", minutes: 18)], note: ""
            )
        }
        let knowledge = repository.buildKnowledge(settings: settings)
        let insight = knowledge.insight(for: "Slow Burger")
        XCTAssertEqual(insight?.sampleCount, 3)
        XCTAssertEqual(insight?.completedOrders, 3)
        XCTAssertEqual(insight?.historicalHourly, dec("16.00"))
        XCTAssertTrue(insight?.hasInformedWait ?? false)
        XCTAssertGreaterThan(insight?.expectedWait ?? 0, settings.defaultRestaurantWaitMinutes)

        // The learned wait now makes the same offer slower.
        let offer = Offer(payout: dec("9.50"), miles: 4, merchants: ["Slow Burger"])
        let withHistory = OfferEvaluator.evaluate(offer, restaurants: knowledge)
        let without = OfferEvaluator.evaluate(offer)
        XCTAssertGreaterThan(withHistory.metrics?.totalMinutes ?? 0, without.metrics?.totalMinutes ?? 0)
    }

    func testAvoidRatingIsUsed() {
        let repository = makeRepository()
        repository.setRating(.avoid, for: "Bad Wings #12")
        let knowledge = repository.buildKnowledge(settings: DecisionSettings())
        let analysis = OfferEvaluator.evaluate(Offer(payout: 20, miles: 3, merchants: ["Bad Wings"]), restaurants: knowledge)
        XCTAssertEqual(analysis.verdict, .decline)
        XCTAssertTrue(analysis.failedRequirements.contains(.avoidedRestaurant))
    }

    func testRetentionPrunesOldOffersOnly() {
        let repository = makeRepository()
        let old = OfferEvaluator.evaluate(Offer(payout: 9, miles: 4), now: Date().addingTimeInterval(-40 * 86_400))
        let recent = OfferEvaluator.evaluate(Offer(payout: 9, miles: 4), now: Date())
        repository.insert(old, recognizedText: nil, screenshotFileName: nil)
        repository.insert(recent, recognizedText: nil, screenshotFileName: nil)
        repository.logDelivery(offerID: old.id, date: Date().addingTimeInterval(-40 * 86_400), merchantNames: [], actualPay: 9, actualMinutes: 20, actualMiles: nil, waits: [], note: "")
        repository.pruneOffers(olderThanDays: 30)
        XCTAssertNil(repository.offer(id: old.id))
        XCTAssertNotNil(repository.offer(id: recent.id))
        XCTAssertEqual(repository.deliveries().count, 1, "Logged earnings must survive history retention")
    }

    func testImportInboxSkipsKnownAnalyses() {
        let repository = makeRepository()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = SharedStore(defaults: UserDefaults(suiteName: "dashprofit.tests.\(UUID().uuidString)")!, directory: directory)
        let analysis = OfferEvaluator.evaluate(Offer(payout: 9, miles: 4, source: .liveScan))
        store.enqueueInbox(analysis)
        XCTAssertEqual(repository.importInbox(from: store).count, 1)
        store.enqueueInbox(analysis)
        XCTAssertEqual(repository.importInbox(from: store).count, 0)
        XCTAssertEqual(repository.offers().count, 1)
    }

    func testScreenshotStoreKeepsDownscaledCopyAndDeletes() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = ScreenshotStore(directory: directory)
        let data = try XCTUnwrap(SampleScreenshotRenderer.pngData(for: SampleScreens.single))
        let name = try XCTUnwrap(store.save(imageData: data, id: UUID()))
        let saved = try XCTUnwrap(UIImage(contentsOfFile: store.url(for: name).path))
        XCTAssertLessThanOrEqual(max(saved.size.width * saved.scale, saved.size.height * saved.scale), 1400)
        store.delete(fileName: name)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url(for: name).path))
    }
}
