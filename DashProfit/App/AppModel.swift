import DashProfitCore
import Foundation
import Observation
import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case dashboard, activity, mileage, insights, settings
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
    /// Result sheet for analyses started inside the app.
    var presentedResult: OfferAnalysis?
    var verification: VerificationRequest?

    init(store: SharedStore = .shared, profitStore: ProfitStore = .shared, container: ModelContainer = Persistence.container, tracker: MileageTracker? = nil) {
        self.store = store
        self.profitStore = profitStore
        repository = OfferRepository(context: container.mainContext)
        profit = ProfitRepository(context: container.mainContext)
        self.tracker = tracker ?? MileageTracker.shared
        settings = store.loadSettings()
        preferences = store.loadPreferences()
        options = store.loadOptions()
        profitSettings = profitStore.loadSettings()
        latest = store.loadLatest()
        liveScanStatus = store.loadLiveScanStatus()
        rebuildKnowledge()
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
        latest = nil
        rebuildKnowledge()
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
