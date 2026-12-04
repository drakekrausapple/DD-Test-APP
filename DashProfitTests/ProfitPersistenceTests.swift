import DashProfitCore
import SwiftData
import XCTest
@testable import DashProfit

/// The schema exactly as version 1 of the app stored it (before earnings, trips and
/// expenses). Used to check that existing users' data opens with the new schema.
enum SchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [OfferRecord.self, DeliveryRecord.self, WaitRecord.self, RestaurantRecord.self] }

    @Model
    final class OfferRecord {
        @Attribute(.unique) var id: UUID
        var date: Date
        var sourceRaw: String
        var verdictRaw: String?
        var headline: String
        var score: Int?
        var payoutCents: Int?
        var milesHundredths: Int?
        var merchantSummary: String
        var fingerprint: String
        var analysisData: Data
        var userDecisionRaw: String?
        var screenshotFileName: String?
        var recognizedText: String?

        init(id: UUID, date: Date, payoutCents: Int) {
            self.id = id
            self.date = date
            sourceRaw = "manual"
            verdictRaw = "accept"
            headline = "ACCEPT"
            score = 80
            self.payoutCents = payoutCents
            milesHundredths = 400
            merchantSummary = "Chipotle"
            fingerprint = "fp"
            analysisData = Data()
            userDecisionRaw = "accepted"
        }
    }

    @Model
    final class DeliveryRecord {
        @Attribute(.unique) var id: UUID
        var date: Date
        var offerID: UUID?
        var merchantNamesText: String
        var actualPayCents: Int
        var actualMinutesHundredths: Int
        var actualMilesHundredths: Int?
        var note: String

        init(id: UUID, date: Date, offerID: UUID?, payCents: Int) {
            self.id = id
            self.date = date
            self.offerID = offerID
            merchantNamesText = "Chipotle"
            actualPayCents = payCents
            actualMinutesHundredths = 2_500
            actualMilesHundredths = 410
            note = "v1"
        }
    }

    @Model
    final class WaitRecord {
        @Attribute(.unique) var id: UUID
        var merchantKey: String
        var displayName: String
        var minutesHundredths: Int
        var date: Date
        var deliveryID: UUID?

        init(id: UUID, date: Date, deliveryID: UUID?) {
            self.id = id
            merchantKey = "chipotle"
            displayName = "Chipotle"
            minutesHundredths = 600
            self.date = date
            self.deliveryID = deliveryID
        }
    }

    @Model
    final class RestaurantRecord {
        @Attribute(.unique) var key: String
        var displayName: String
        var ratingRaw: String
        var note: String

        init() {
            key = "chipotle"
            displayName = "Chipotle"
            ratingRaw = "fast"
            note = ""
        }
    }
}

@MainActor
final class MigrationTests: XCTestCase {
    func testVersion1StoreOpensWithCurrentSchemaAndKeepsData() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("default.store")

        let offerID = UUID(), deliveryID = UUID(), waitID = UUID()
        let date = Date(timeIntervalSince1970: 1_750_000_000)
        do {
            let schema = Schema(versionedSchema: SchemaV1.self)
            let v1 = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let context = ModelContext(v1)
            context.insert(SchemaV1.OfferRecord(id: offerID, date: date, payoutCents: 950))
            context.insert(SchemaV1.DeliveryRecord(id: deliveryID, date: date, offerID: offerID, payCents: 1_025))
            context.insert(SchemaV1.WaitRecord(id: waitID, date: date, deliveryID: deliveryID))
            context.insert(SchemaV1.RestaurantRecord())
            try context.save()
        }

        let container = try Persistence.makeContainer(url: url)
        let context = ModelContext(container)
        let offers = try context.fetch(FetchDescriptor<OfferRecord>())
        let deliveries = try context.fetch(FetchDescriptor<DeliveryRecord>())
        XCTAssertEqual(offers.count, 1)
        XCTAssertEqual(offers.first?.payout, dec("9.50"))
        XCTAssertEqual(offers.first?.userDecision, .accepted)
        let delivery = try XCTUnwrap(deliveries.first)
        XCTAssertEqual(delivery.id, deliveryID)
        XCTAssertEqual(delivery.actualPay, dec("10.25"))
        XCTAssertEqual(delivery.actualMinutes, 25)
        XCTAssertEqual(delivery.actualMiles, dec("4.10"))
        XCTAssertEqual(delivery.offerID, offerID)
        // New fields default sensibly for old rows.
        XCTAssertEqual(delivery.platform, .doordash)
        XCTAssertEqual(delivery.deliveryCount, 1)
        XCTAssertNil(delivery.tips)
        XCTAssertNil(delivery.location)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WaitRecord>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<RestaurantRecord>()).first?.rating, .fast)
        // New entities work in the migrated store.
        let repository = ProfitRepository(context: context)
        repository.addManualTrip(start: date, end: date.addingTimeInterval(600), miles: 3, purpose: .business, note: "")
        XCTAssertEqual(repository.trips().count, 1)
        let facts = repository.earningFacts()
        XCTAssertEqual(facts.first?.waitMinutes, 6)
    }

    func testStoreBackupCopiesOnceBeforeANewVersion() throws {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: directory) }
        let suite = "dashprofit.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = directory.appendingPathComponent("default.store")
        let backups = directory.appendingPathComponent("StoreBackups", isDirectory: true)
        try Data("v1".utf8).write(to: store)
        try Data("wal".utf8).write(to: URL(fileURLWithPath: store.path + "-wal"))

        StoreBackup.backupBeforeMigration(version: 2, defaults: defaults, storeURL: store, backupDirectory: backups)
        let copy = backups.appendingPathComponent("before-v2/default.store")
        XCTAssertEqual(try Data(contentsOf: copy), Data("v1".utf8))
        XCTAssertTrue(fileManager.fileExists(atPath: copy.path + "-wal"))
        XCTAssertEqual(defaults.integer(forKey: StoreBackup.versionKey), 2)

        // Same version again: the backup is not overwritten with newer data.
        try Data("v2 data".utf8).write(to: store)
        StoreBackup.backupBeforeMigration(version: 2, defaults: defaults, storeURL: store, backupDirectory: backups)
        XCTAssertEqual(try Data(contentsOf: copy), Data("v1".utf8))
    }
}

@MainActor
final class ProfitRepositoryTests: XCTestCase {
    private func makeRepository() -> ProfitRepository {
        ProfitRepository(context: ModelContext(Persistence.makeContainer(inMemory: true)))
    }

    private func input(pay: Decimal, platform: PlatformRef = .doordash, date: Date = Date(), tips: Decimal? = nil, count: Int = 1, minutes: Decimal? = nil, miles: Decimal? = nil) -> ProfitRepository.EarningInput {
        ProfitRepository.EarningInput(date: date, platform: platform, pay: pay, tips: tips, deliveryCount: count, minutes: minutes, miles: miles, merchants: [], note: "", location: nil)
    }

    func testLogEarningStoresPlatformTipsAndCount() throws {
        let repository = makeRepository()
        let record = try repository.logEarning(input(pay: dec("42.50"), platform: PlatformRef(.uberEats), tips: 12, count: 3, minutes: 95, miles: 18))
        XCTAssertEqual(record.platform, PlatformRef(.uberEats))
        XCTAssertEqual(record.tips, 12)
        XCTAssertEqual(record.deliveryCount, 3)
        let fact = try XCTUnwrap(repository.earningFacts().first)
        XCTAssertEqual(fact.pay, dec("42.50"))
        XCTAssertEqual(fact.minutes, 95)
        XCTAssertEqual(fact.deliveryCount, 3)
    }

    func testEarningValidation() {
        let repository = makeRepository()
        XCTAssertThrowsError(try repository.logEarning(input(pay: 0)))
        XCTAssertThrowsError(try repository.logEarning(input(pay: 10, tips: 11)))
        XCTAssertThrowsError(try repository.logEarning(input(pay: 10, count: 0)))
        XCTAssertTrue(repository.deliveries().isEmpty)
    }

    func testLikelyDuplicateNeedsSamePlatformAmountAndTime() throws {
        let repository = makeRepository()
        let now = Date()
        let first = try repository.logEarning(input(pay: dec("8.75"), date: now))
        XCTAssertEqual(repository.likelyDuplicate(of: input(pay: dec("8.75"), date: now.addingTimeInterval(60)))?.id, first.id)
        XCTAssertNil(repository.likelyDuplicate(of: input(pay: dec("8.75"), date: now.addingTimeInterval(600))))
        XCTAssertNil(repository.likelyDuplicate(of: input(pay: dec("8.75"), platform: PlatformRef(.grubhub), date: now)))
        XCTAssertNil(repository.likelyDuplicate(of: input(pay: dec("8.75"), date: now), excluding: first.id))
    }

    func testTripsAndClassification() {
        let repository = makeRepository()
        let start = Date().addingTimeInterval(-3_600)
        let entered = repository.addManualTrip(start: start, end: start.addingTimeInterval(1_800), miles: dec("12.4"), purpose: .unclassified, note: "")
        XCTAssertEqual(entered.miles, dec("12.4"))
        XCTAssertFalse(entered.isActive)
        let live = repository.startTrip(at: Date(), purpose: .business, source: .manual)
        XCTAssertEqual(repository.activeTrips().map(\.id), [live.id])
        repository.classify([entered], as: .business)
        XCTAssertEqual(repository.trip(id: entered.id)?.purpose, .business)
        XCTAssertEqual(repository.tripFacts().count, 2)
    }

    func testCorrectedMilesReplaceTrackedDistance() {
        let repository = makeRepository()
        let trip = repository.startTrip(at: Date(), purpose: .business, source: .manual)
        trip.trackedMeters = 16_093.44
        XCTAssertEqual(trip.miles, 10)
        trip.correctedMilesHundredths = 1_150
        XCTAssertEqual(trip.miles, dec("11.5"))
        XCTAssertEqual(trip.fact.miles, dec("11.5"))
    }

    func testExpensesValidateAndUpdate() throws {
        let repository = makeRepository()
        XCTAssertThrowsError(try repository.addExpense(date: Date(), category: .fuel, amount: 0, note: ""))
        let expense = try repository.addExpense(date: Date(), category: .fuel, amount: dec("45.10"), note: "Shell", gallons: dec("12.3"))
        XCTAssertEqual(expense.gallons, dec("12.3"))
        try repository.update(expense, date: expense.date, category: .parkingTolls, amount: 6, note: "Garage", gallons: nil)
        XCTAssertEqual(repository.expense(id: expense.id)?.category, .parkingTolls)
        XCTAssertEqual(repository.expenseFacts().first?.amount, 6)
        repository.delete(expense)
        XCTAssertTrue(repository.expenses().isEmpty)
    }

    func testTrackedMilesWinOverTypedMilesWithRealRecords() throws {
        let repository = makeRepository()
        let calendar = Calendar.current
        let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
        try repository.logEarning(input(pay: 60, date: morning.addingTimeInterval(3_600), miles: 40))
        repository.addManualTrip(start: morning, end: morning.addingTimeInterval(7_200), miles: 25, purpose: .business, note: "")
        let summary = ProfitCalculator.summary(
            earnings: repository.earningFacts(), trips: repository.tripFacts(), expenses: repository.expenseFacts(),
            settings: ProfitSettings(), interval: ReportPeriod.day(morning).interval()
        )
        XCTAssertEqual(summary.businessMiles, 25)
        XCTAssertEqual(summary.milesSource, .tracked)
        XCTAssertEqual(summary.gross, 60)
    }

    func testOtherPlatformsDoNotChangeDoorDashRestaurantHistory() throws {
        let context = ModelContext(Persistence.makeContainer(inMemory: true))
        let offers = OfferRepository(context: context, screenshots: ScreenshotStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)))
        let profit = ProfitRepository(context: context)
        offers.logDelivery(offerID: nil, date: Date(), merchantNames: ["Taco Spot"], actualPay: 10, actualMinutes: 30, actualMiles: 4, waits: [], note: "")
        var other = input(pay: 40, platform: PlatformRef(.uberEats), minutes: 30, miles: 4)
        other.merchants = ["Taco Spot"]
        try profit.logEarning(other)
        let insight = offers.buildKnowledge(settings: DecisionSettings()).insight(for: "Taco Spot")
        XCTAssertEqual(insight?.completedOrders, 1)
        XCTAssertEqual(insight?.historicalHourly, 20)
    }
}

final class ProfitStoreTests: XCTestCase {
    func testSettingsRoundTripAndReset() throws {
        let suite = "dashprofit.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ProfitStore(defaults: defaults)
        XCTAssertEqual(store.loadSettings(), ProfitSettings())
        var settings = ProfitSettings()
        settings.vehicle.milesPerGallon = 41
        settings.tax.mileageRate = dec("0.70")
        settings.goals.dailyEarnings = nil
        settings.customPlatforms = ["Roadie"]
        store.saveSettings(settings)
        XCTAssertEqual(store.loadSettings(), settings)
        store.resetAll()
        XCTAssertEqual(store.loadSettings(), ProfitSettings())
    }

    func testDamagedSettingsFallBackToDefaults() throws {
        let suite = "dashprofit.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("not json".utf8), forKey: ProfitStore.Key.settings)
        XCTAssertEqual(ProfitStore(defaults: defaults).loadSettings(), ProfitSettings())
    }
}

@MainActor
final class MileageRecoveryTests: XCTestCase {
    func testInterruptedTripIsOfferedForRecoveryAndEndsAtLastReading() throws {
        let suite = "dashprofit.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let container = Persistence.makeContainer(inMemory: true)
        let repository = ProfitRepository(context: container.mainContext)
        let now = Date()
        let older = repository.startTrip(at: now.addingTimeInterval(-10_000), purpose: .business, source: .manual)
        older.lastReadingAt = now.addingTimeInterval(-9_000)
        let trip = repository.startTrip(at: now.addingTimeInterval(-5_400), purpose: .business, source: .manual)
        trip.trackedMeters = 8_046.72
        trip.lastReadingAt = now.addingTimeInterval(-3_600)
        repository.save()

        let tracker = MileageTracker(container: container, store: ProfitStore(defaults: defaults))
        tracker.restoreOnLaunch(now: now)
        // The leftover older trip is closed at its last reading.
        XCTAssertEqual(older.endedAt, older.lastReadingAt)
        let prompt = try XCTUnwrap(tracker.recoveryPrompt)
        XCTAssertEqual(prompt.id, trip.id)
        XCTAssertEqual(prompt.miles, 5)
        XCTAssertFalse(tracker.isRecording)

        tracker.endRecoveredTrip()
        XCTAssertNil(tracker.recoveryPrompt)
        XCTAssertEqual(trip.endedAt, trip.lastReadingAt)
        XCTAssertTrue(trip.wasInterrupted)
        XCTAssertTrue(repository.activeTrips().isEmpty)
    }
}
