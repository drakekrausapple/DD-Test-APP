import DashProfitCore
import SwiftData
import XCTest
@testable import DashProfit

/// Goal notifications, notification routes, the Insights ranges and Export All Data.
@MainActor
final class InsightsAndGoalsTests: XCTestCase {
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

    /// An app model with its own stores, database and tracker, so nothing touches the
    /// real app's data.
    private func makeModel(latest: OfferAnalysis? = nil) -> AppModel {
        let store = SharedStore(defaults: defaults, directory: directory)
        if let latest { store.saveLatest(latest) }
        let profitStore = ProfitStore(defaults: defaults)
        let container = Persistence.makeContainer(inMemory: true)
        let tracker = MileageTracker(container: container, store: profitStore)
        return AppModel(store: store, profitStore: profitStore, container: container, tracker: tracker)
    }

    /// Noon today, so a test never straddles midnight.
    private var noon: Date {
        Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
    }

    private func key(_ prefix: String, _ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return prefix + formatter.string(from: date)
    }

    private func earning(_ pay: Decimal, at date: Date, miles: Decimal? = nil) -> ProfitRepository.EarningInput {
        ProfitRepository.EarningInput(date: date, platform: .doordash, pay: pay, tips: nil, deliveryCount: 1, minutes: 30, miles: miles, merchants: [], note: "", location: nil)
    }

    // MARK: - Goals

    func testReachedDailyGoalIsAnnouncedOncePerDay() throws {
        let model = makeModel()
        model.profitSettings.goals = GoalSettings()
        model.profitSettings.goals.dailyEarnings = 50
        try model.profit.logEarning(earning(30, at: noon))
        model.checkGoals(now: noon)
        XCTAssertNil(model.profitStore.loadMilestones().announced[key("d", noon)], "Not reached yet")

        try model.profit.logEarning(earning(25, at: noon.addingTimeInterval(600)))
        model.checkGoals(now: noon.addingTimeInterval(700))
        XCTAssertEqual(model.profitStore.loadMilestones().announced[key("d", noon)], [GoalKind.dailyEarnings.rawValue])

        // A later check the same day does not announce it again.
        try model.profit.logEarning(earning(40, at: noon.addingTimeInterval(1_200)))
        model.checkGoals(now: noon.addingTimeInterval(1_300))
        XCTAssertEqual(model.profitStore.loadMilestones().announced[key("d", noon)], [GoalKind.dailyEarnings.rawValue])
    }

    func testWeeklyGoalUsesTheWeekAsItsPeriod() throws {
        let model = makeModel()
        model.profitSettings.goals = GoalSettings()
        model.profitSettings.goals.dailyEarnings = nil
        model.profitSettings.goals.weeklyEarnings = 100
        try model.profit.logEarning(earning(120, at: noon))
        model.checkGoals(now: noon)
        let weekStart = ReportPeriod.week(noon).interval().start
        let announced = model.profitStore.loadMilestones().announced
        XCTAssertEqual(announced[key("w", weekStart)], [GoalKind.weeklyEarnings.rawValue])
        XCTAssertNil(announced[key("d", noon)])
    }

    func testGoalsAreNotAnnouncedWhileAnOfferMayBeBeingDecided() throws {
        let analyzedAt = noon
        let model = makeModel(latest: OfferEvaluator.evaluate(Offer(payout: 9, miles: 4), now: analyzedAt))
        model.profitSettings.goals = GoalSettings()
        model.profitSettings.goals.dailyEarnings = 50
        try model.profit.logEarning(earning(60, at: analyzedAt.addingTimeInterval(-600)))

        model.checkGoals(now: analyzedAt.addingTimeInterval(60))
        XCTAssertTrue(model.profitStore.loadMilestones().announced.isEmpty, "Quiet right after an offer analysis")

        model.checkGoals(now: analyzedAt.addingTimeInterval(AdPolicy.offerQuietSeconds + 1))
        XCTAssertEqual(model.profitStore.loadMilestones().announced[key("d", noon)], [GoalKind.dailyEarnings.rawValue])
    }

    func testGoalNotificationsCanBeTurnedOff() throws {
        let model = makeModel()
        model.profitSettings.goals = GoalSettings()
        model.profitSettings.goals.dailyEarnings = 10
        model.profitSettings.goals.notificationsEnabled = false
        try model.profit.logEarning(earning(60, at: noon))
        model.checkGoals(now: noon)
        XCTAssertTrue(model.profitStore.loadMilestones().announced.isEmpty)
    }

    // MARK: - Routes and settings

    func testWeeklySummaryNotificationOpensTheSummary() {
        let model = makeModel()
        model.open(route: .weeklySummary)
        XCTAssertEqual(model.selectedTab, .insights)
        XCTAssertEqual(model.insightsPath, [.weeklySummary])
        model.open(route: .dashboard)
        XCTAssertEqual(model.selectedTab, .dashboard)
    }

    func testWeeklyReportSettingPersistsAndResets() {
        let store = ProfitStore(defaults: defaults)
        XCTAssertFalse(store.weeklyReportEnabled)
        store.weeklyReportEnabled = true
        XCTAssertTrue(ProfitStore(defaults: defaults).weeklyReportEnabled)
        store.resetAll()
        XCTAssertFalse(store.weeklyReportEnabled)
    }

    // MARK: - Insights ranges

    func testInsightsRangesEndTonightAndCoverTheirDays() {
        let calendar = Calendar.current
        let tonight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: noon))!
        for (range, days) in [(InsightsRange.week, 7), (.month, FreeTier.analyticsDays), (.quarter, 90)] {
            let interval = range.interval(earliest: nil, now: noon, calendar: calendar)
            XCTAssertEqual(interval.end, tonight, range.title)
            XCTAssertEqual(calendar.dateComponents([.day], from: interval.start, to: interval.end).day, days, range.title)
        }
        let first = calendar.date(byAdding: .day, value: -400, to: noon)!
        let all = InsightsRange.all.interval(earliest: first, now: noon, calendar: calendar)
        XCTAssertEqual(all.start, calendar.startOfDay(for: first))
        XCTAssertEqual(all.end, tonight)
        XCTAssertFalse(InsightsRange.month.isExtended)
        XCTAssertTrue(InsightsRange.quarter.isExtended)
    }

    // MARK: - Export

    func testExportAllDataWritesEveryRecordType() throws {
        let model = makeModel()
        try model.profit.logEarning(earning(dec("23.75"), at: noon))
        model.profit.addManualTrip(start: noon, end: noon.addingTimeInterval(1_800), miles: dec("12.4"), purpose: .business, note: "Lunch rush")
        try model.profit.addExpense(date: noon, category: .fuel, amount: dec("41.20"), note: "Fill-up", gallons: 11)

        let urls = try model.exportAllData()
        XCTAssertEqual(urls.map(\.lastPathComponent), ["DashProfit-offers.csv", "DashProfit-earnings.csv", "DashProfit-trips.csv", "DashProfit-expenses.csv"])
        let contents = try urls.map { try String(contentsOf: $0, encoding: .utf8) }
        XCTAssertTrue(contents[0].hasPrefix("Date,Recommendation,Score,Payout,Miles,Merchants,Your decision"))
        XCTAssertTrue(contents[1].contains("23.75"))
        XCTAssertTrue(contents[2].contains("12.4"))
        XCTAssertTrue(contents[2].contains("Lunch rush"))
        XCTAssertTrue(contents[3].contains("41.20"))
        XCTAssertTrue(contents[3].contains("Fill-up"))
        for url in urls { try? FileManager.default.removeItem(at: url) }
    }
}
