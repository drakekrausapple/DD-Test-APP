import DashProfitCore
import Foundation
import Observation
import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case dashboard, activity, mileage, insights, settings
}

/// Screens pushed on the Insights tab.
enum InsightsDestination: Hashable {
    case hotspots, reports, weeklySummary, records, offerStatistics, restaurants
}

/// The three lists on the Activity tab.
enum ActivitySegment: String, CaseIterable, Identifiable {
    case offers, earnings, expenses

    var id: String { rawValue }

    var title: String {
        switch self {
        case .offers: return "Offers"
        case .earnings: return "Earnings"
        case .expenses: return "Expenses"
        }
    }
}

struct Banner: Identifiable, Equatable {
    enum Style { case info, success, warning, error }
    let id = UUID()
    var style: Style
    var message: String
}

/// An analysis the driver needs to confirm or correct.
struct VerificationRequest: Identifiable {
    /// The history record id (same as the analysis id).
    var id: UUID
    var analysis: OfferAnalysis
    var recognizedText: String?
}

/// App-wide state and the entry points used by the UI, App Intents and notification actions.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    @ObservationIgnored let store: SharedStore
    @ObservationIgnored let repository: OfferRepository
    @ObservationIgnored let notifications = NotificationService.shared
    @ObservationIgnored let profitStore: ProfitStore
    @ObservationIgnored let profit: ProfitRepository
    @ObservationIgnored let tracker: MileageTracker
    /// Kept so the database outlives every context taken from it (a context does not keep
    /// its container alive; one freed early makes the next save crash).
    @ObservationIgnored let container: ModelContainer

    var settings: DecisionSettings
    var preferences: NotificationPreferences
    var options: AppOptions
    /// Vehicle, tax, goals, tracking and platforms (app only).
    var profitSettings: ProfitSettings

    private(set) var knowledge: RestaurantKnowledge = .empty
    private(set) var latest: OfferAnalysis?
    private(set) var latestTimings: PipelineTimings?
    private(set) var latestNotification: NotificationDecision?
    private(set) var notificationAuthorization: NotificationAuthorization = .notDetermined
    private(set) var liveScanStatus: LiveScanStatus?
    private(set) var isAnalyzing = false

    var banner: Banner?
    var selectedTab: AppTab = .dashboard
    var historyPath: [UUID] = []
    var activitySegment: ActivitySegment = .offers
    var insightsPath: [InsightsDestination] = []
    /// Monday reminder that the weekly summary is ready.
    private(set) var weeklyReportEnabled: Bool
    /// Result sheet for analyses started inside the app.
    var presentedResult: OfferAnalysis?
    var verification: VerificationRequest?

    init(store: SharedStore = .shared, profitStore: ProfitStore = .shared, container: ModelContainer = Persistence.container, tracker: MileageTracker? = nil) {
        self.store = store
        self.profitStore = profitStore
        self.container = container
        repository = OfferRepository(context: container.mainContext)
        profit = ProfitRepository(context: container.mainContext)
        self.tracker = tracker ?? MileageTracker.shared
        settings = store.loadSettings()
        preferences = store.loadPreferences()
        options = store.loadOptions()
        profitSettings = profitStore.loadSettings()
        weeklyReportEnabled = profitStore.weeklyReportEnabled
        latest = store.loadLatest()
        liveScanStatus = store.loadLiveScanStatus()
        rebuildKnowledge()
        self.tracker.onTripEnded = { [weak self] in self?.checkGoals() }
    }

    // MARK: - Persistence of preferences

    func settingsDidChange() {
        store.saveSettings(settings)
        rebuildKnowledge()
    }

    func preferencesDidChange() { store.savePreferences(preferences) }
    func optionsDidChange() { store.saveOptions(options) }

    func profitSettingsDidChange() {
        profitStore.saveSettings(profitSettings)
        tracker.apply(tracking: profitSettings.tracking)
    }

    func setWeeklyReport(_ enabled: Bool) {
        weeklyReportEnabled = enabled
        profitStore.weeklyReportEnabled = enabled
        ProfitNotifications.scheduleWeeklyReport(enabled)
        if enabled && notificationAuthorization == .notDetermined {
            Task { await requestNotificationPermission() }
        }
    }

    func rebuildKnowledge() {
        knowledge = repository.buildKnowledge(settings: settings)
        store.saveRestaurantKnowledge(knowledge)
    }

    // MARK: - Lifecycle

    /// Launch housekeeping: history retention, temporary files, notification categories.
    func performMaintenance() {
        notifications.registerCategories()
        repository.pruneOffers(olderThanDays: options.historyRetentionDays)
        ScreenshotStore.cleanTemporaryFiles()
    }

    /// Called whenever the app becomes active.
    func refresh() async {
        notificationAuthorization = await notifications.authorization()
        importInbox()
        checkGoals()
        if let stored = store.loadLatest(), stored.evaluatedAt > (latest?.evaluatedAt ?? .distantPast) {
            latest = stored
        }
    }

    func requestNotificationPermission() async {
        notificationAuthorization = await notifications.requestAuthorization()
    }

    /// Imports results the Live Scan extension queued while the app was in the background.
    func importInbox() {
        let imported = repository.importInbox(from: store)
        if let newest = imported.last, newest.evaluatedAt > (latest?.evaluatedAt ?? .distantPast) {
            latest = newest
        }
        liveScanStatus = store.loadLiveScanStatus()
    }

    // MARK: - Analysis entry points

    func makePipeline() -> OfferAnalysisPipeline {
        OfferAnalysisPipeline(
            settings: settings,
            restaurants: knowledge,
            recognitionLevel: options.recognitionMode == .fast ? .fast : .accurate
        )
    }

    /// Screenshot from Shortcuts or the share sheet (may run while the app is in the background).
    func processScreenshot(data: Data, source: CaptureSource, sendNotification: Bool, saveToHistory: Bool = true) async throws -> ProcessingOutcome {
        notifications.registerCategories()
        let pipeline = makePipeline()
        var result = try await pipeline.analyze(imageData: data, source: source)
        result = await enrichDestination(result)
        let outcome = await OfferProcessor.finish(result, sendNotification: sendNotification, store: store, notifications: notifications)
        if saveToHistory {
            record(outcome, imageData: data)
        }
        latestTimings = outcome.timings
        latestNotification = outcome.notification
        if !outcome.isDuplicate {
            latest = outcome.analysis
        }
        return outcome
    }

    /// Manual entry, Siri and verified values. Never de-duplicated or notified (the
    /// driver is looking at the screen or listening to Siri).
    func processOffer(_ offer: Offer, saveToHistory: Bool = true) async -> ProcessingOutcome {
        let result = makePipeline().analyze(offer: offer)
        let outcome = await OfferProcessor.finish(result, sendNotification: false, store: store, notifications: notifications)
        if saveToHistory {
            record(outcome, imageData: nil)
        }
        latestTimings = outcome.timings
        latest = outcome.analysis
        return outcome
    }

    /// Image picked or pasted inside the app: the result is shown on screen.
    func analyzeInApp(imageData: Data, source: CaptureSource, saveToHistory: Bool = true) async {
        guard !isAnalyzing else { return }
        isAnalyzing = true
        defer { isAnalyzing = false }
        do {
            let outcome = try await processScreenshot(data: imageData, source: source, sendNotification: false, saveToHistory: saveToHistory)
            if outcome.recognizedLines.isEmpty {
                banner = Banner(style: .warning, message: "No text was found in that image. Use a screenshot of the offer screen, or enter the offer manually.")
            }
            present(outcome, savedToHistory: saveToHistory)
        } catch {
            banner = Banner(style: .error, message: error.localizedDescription)
        }
    }

    func analyzeManualInApp(_ offer: Offer, saveToHistory: Bool = true) async {
        let outcome = await processOffer(offer, saveToHistory: saveToHistory)
        present(outcome, savedToHistory: saveToHistory)
    }

    /// Runs the built-in sample screenshot through the full on-device pipeline.
    func analyzeSampleScreenshot(_ screen: SampleScreen) async {
        guard let data = SampleScreenshotRenderer.pngData(for: screen) else { return }
        await analyzeInApp(imageData: data, source: .importedScreenshot, saveToHistory: false)
    }

    private func present(_ outcome: ProcessingOutcome, savedToHistory: Bool) {
        if outcome.isDuplicate {
            banner = Banner(style: .info, message: "You analyzed this same offer a moment ago.")
        }
        if outcome.analysis.needsVerification && savedToHistory && !outcome.isDuplicate {
            verification = VerificationRequest(id: outcome.analysis.id, analysis: outcome.analysis, recognizedText: outcome.recognizedText)
        } else {
            presentedResult = outcome.analysis
        }
        if preferences.inAppHaptics {
            Haptics.play(for: outcome.analysis)
        }
    }

    private func record(_ outcome: ProcessingOutcome, imageData: Data?) {
        guard !outcome.isDuplicate else { return }
        var fileName: String?
        if options.retainScreenshots, let imageData {
            fileName = repository.screenshots.save(imageData: imageData, id: outcome.analysis.id)
        }
        repository.insert(outcome.analysis, recognizedText: outcome.recognizedText, screenshotFileName: fileName)
    }

    /// Optional destination lookup (Settings › Return Trips › Look Up Destinations).
    private func enrichDestination(_ result: PipelineResult) async -> PipelineResult {
        let analysis = result.analysis
        let offer = analysis.offer
        guard settings.returnTrip.useGeocoding,
              !analysis.needsVerification,
              offer.destinationLocation == nil,
              offer.destinationAreaID == nil,
              let text = offer.destinationText,
              (analysis.metrics?.reposition.reliability ?? Reliability.none) < .medium
        else { return result }
        guard let point = await DestinationGeocoder(store: store).locate(text, near: settings.returnTrip.areas) else { return result }
        var updated = offer
        updated.destinationLocation = point
        var copy = result
        copy.analysis = OfferEvaluator.evaluate(updated, settings: settings, restaurants: knowledge, now: analysis.evaluatedAt, id: analysis.id)
        return copy
    }

    // MARK: - Verification and re-checks

    func beginVerification(recordID: UUID) {
        guard let record = repository.offer(id: recordID), let analysis = record.analysis else { return }
        verification = VerificationRequest(id: recordID, analysis: analysis, recognizedText: record.recognizedText)
    }

    /// The driver confirmed or corrected the values: re-evaluate with full confidence.
    /// The caller shows the returned result.
    @discardableResult
    func applyVerification(_ request: VerificationRequest, offer: Offer) -> OfferAnalysis {
        var confirmed = offer
        confirmed.fieldConfidence = .certain
        let analysis = OfferEvaluator.evaluate(confirmed, settings: settings, restaurants: knowledge, now: Date(), id: request.id)
        if repository.offer(id: request.id) != nil {
            repository.update(id: request.id, with: analysis)
        } else {
            repository.insert(analysis, recognizedText: request.recognizedText, screenshotFileName: nil)
        }
        store.saveLatest(analysis)
        latest = analysis
        notifications.removeDelivered(analysisID: request.id)
        if preferences.inAppHaptics { Haptics.play(for: analysis) }
        return analysis
    }

    /// Re-runs a stored offer with the current settings and restaurant history.
    func recheck(recordID: UUID) -> OfferAnalysis? {
        guard let record = repository.offer(id: recordID), let old = record.analysis else { return nil }
        let analysis = OfferEvaluator.evaluate(old.offer, settings: settings, restaurants: knowledge, now: Date(), id: old.id)
        record.update(with: analysis)
        repository.save()
        return analysis
    }

    // MARK: - Decisions, deliveries and restaurants

    func setDecision(_ decision: UserDecision?, for id: UUID) {
        repository.setDecision(decision, for: id)
    }

    func logDelivery(
        offerID: UUID?, date: Date, merchantNames: [String], actualPay: Decimal, actualMinutes: Decimal,
        actualMiles: Decimal?, waits: [(name: String, minutes: Decimal)], note: String
    ) {
        let delivery = repository.logDelivery(
            offerID: offerID, date: date, merchantNames: merchantNames, actualPay: actualPay,
            actualMinutes: actualMinutes, actualMiles: actualMiles, waits: waits, note: note
        )
        if let point = tracker.deliveryLocation() {
            delivery.latitude = point.latitude
            delivery.longitude = point.longitude
            repository.save()
        }
        rebuildKnowledge()
        banner = Banner(style: .success, message: "Delivery logged. Restaurant history updated.")
        checkGoals()
    }

    func recordWait(merchantName: String, minutes: Decimal) {
        repository.recordWait(merchantName: merchantName, minutes: minutes)
        rebuildKnowledge()
    }

    func setRating(_ rating: RestaurantRating, for name: String) {
        repository.setRating(rating, for: name)
        rebuildKnowledge()
    }

    // MARK: - Notifications

    func handleNotificationResponse(actionIdentifier: String, analysisID: UUID?) {
        importInbox()
        guard let id = analysisID else { return }
        switch actionIdentifier {
        case NotificationIDs.actionAccepted:
            setDecision(.accepted, for: id)
        case NotificationIDs.actionDeclined:
            setDecision(.declined, for: id)
        default:
            open(analysisID: id)
        }
    }

    /// A goal or weekly-summary notification was tapped.
    func open(route: ProfitNotifications.Route) {
        switch route {
        case .dashboard:
            selectedTab = .dashboard
        case .weeklySummary:
            selectedTab = .insights
            insightsPath = [.weeklySummary]
        }
    }

    func open(analysisID id: UUID) {
        guard let record = repository.offer(id: id), let analysis = record.analysis else {
            selectedTab = .dashboard
            return
        }
        if analysis.needsVerification {
            verification = VerificationRequest(id: id, analysis: analysis, recognizedText: record.recognizedText)
        } else {
            selectedTab = .activity
            activitySegment = .offers
            historyPath = [id]
        }
    }

    // MARK: - Reset

    func deleteAllHistory() {
        repository.deleteAllOffers()
        store.clearLatest()
        store.clearDuplicates()
        latest = nil
    }

    func resetEverything() {
        tracker.stopAll()
        repository.deleteAllData()
        profit.deleteAll()
        store.resetAll()
        profitStore.resetAll()
        settings = DecisionSettings()
        preferences = NotificationPreferences()
        options = AppOptions()
        profitSettings = ProfitSettings()
        weeklyReportEnabled = false
        ProfitNotifications.scheduleWeeklyReport(false)
        latest = nil
        rebuildKnowledge()
    }

    // MARK: - Goals

    /// Sends one notification per newly reached goal or limit (per day, week or month).
    func checkGoals(now: Date = Date()) {
        let goals = profitSettings.goals
        guard goals.notificationsEnabled else { return }
        // Not while the driver may be deciding on an offer; it is announced on a later check.
        if isAnalyzing { return }
        if let latest, now.timeIntervalSince(latest.evaluatedAt) < AdPolicy.offerQuietSeconds { return }
        let calendar = Calendar.current
        let day = ReportPeriod.day(now).interval(calendar: calendar)
        let week = ReportPeriod.week(now).interval(calendar: calendar)
        let month = ReportPeriod.month(now).interval(calendar: calendar)
        let range = DateInterval(start: min(week.start, month.start), end: max(week.end, month.end))
        let earnings = profit.earningFacts(in: range)
        let trips = profit.tripFacts(in: range)
        let expenses = profit.expenseFacts(in: range)
        let settings = profitSettings
        let summarize = { (interval: DateInterval) in
            ProfitCalculator.summary(earnings: earnings, trips: trips, expenses: expenses, settings: settings, interval: interval, now: now, calendar: calendar)
        }
        let progress = GoalEvaluator.progress(goals: goals, today: summarize(day), week: summarize(week), month: summarize(month))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let periodKey = { (kind: GoalKind) -> String in
            switch kind {
            case .weeklyEarnings, .weeklyNetProfit: return "w" + formatter.string(from: week.start)
            case .monthlyEarnings, .setAside: return "m" + formatter.string(from: month.start)
            default: return "d" + formatter.string(from: day.start)
            }
        }
        var ledger = profitStore.loadMilestones()
        let milestones = ledger.newMilestones(progress, periodKey: periodKey)
        profitStore.saveMilestones(ledger)
        for milestone in milestones {
            ProfitNotifications.deliverGoal(milestone, periodKey: periodKey(milestone.kind))
        }
    }

    // MARK: - Export

    /// Every offer, earning, trip and expense as CSV files (Settings › Data).
    func exportAllData() throws -> [URL] {
        let offers = repository.offers().sorted { $0.date < $1.date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let offerRows = offers.map { offer -> [String] in
            [
                CSV.field(formatter.string(from: offer.date)),
                CSV.field(offer.verdict.map { $0.rawValue.uppercased() } ?? "VERIFY"),
                offer.score.map(String.init) ?? "",
                CSV.number(offer.payout),
                CSV.number(offer.miles, scale: 1),
                CSV.field(offer.merchantSummary),
                CSV.field(offer.userDecision?.title ?? ""),
            ]
        }
        let offersCSV = CSV.document(header: ["Date", "Recommendation", "Score", "Payout", "Miles", "Merchants", "Your decision"], rows: offerRows)
        let trips = profit.trips()
        let expenses = profit.expenses()
        return try ExportWriter.write([
            ("Gigvanta-offers.csv", offersCSV),
            ("Gigvanta-earnings.csv", ReportBuilder.earningsCSV(profit.earningFacts())),
            ("Gigvanta-trips.csv", ReportBuilder.tripsCSV(trips.map(\.fact), notes: Dictionary(trips.map { ($0.id, $0.note) }, uniquingKeysWith: { first, _ in first }))),
            ("Gigvanta-expenses.csv", ReportBuilder.expensesCSV(expenses.map(\.fact), notes: Dictionary(expenses.map { ($0.id, $0.note) }, uniquingKeysWith: { first, _ in first }))),
        ])
    }

    // MARK: - Earnings, expenses and trips

    /// Logs earnings typed by the driver (any platform).
    @discardableResult
    func logEarning(_ input: ProfitRepository.EarningInput) -> Bool {
        var input = input
        if input.location == nil { input.location = tracker.deliveryLocation() }
        do {
            try profit.logEarning(input)
            if !input.merchants.isEmpty { rebuildKnowledge() }
            banner = Banner(style: .success, message: "Earnings saved.")
            checkGoals()
            return true
        } catch {
            banner = Banner(style: .error, message: error.localizedDescription)
            return false
        }
    }

    func deleteTrips() {
        if tracker.isRecording { tracker.stopTrip() }
        tracker.recoveryPrompt = nil
        profit.deleteAllTrips()
    }

    func deleteExpenses() {
        profit.deleteAllExpenses()
    }

    /// Copies the vehicle's per-mile estimate into the offer analysis settings.
    func useVehicleCostForOffers() {
        settings.vehicleCostPerMile = DecimalMath.round(profitSettings.vehicle.operatingCostPerMile, scale: 2)
    }
}
