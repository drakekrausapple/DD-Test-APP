import DashProfitCore
import Foundation
import SwiftData

/// All SwiftData reads and writes. Runs on the main actor with the container's main context.
@MainActor
final class OfferRepository {
    let context: ModelContext
    let screenshots: ScreenshotStore

    init(context: ModelContext, screenshots: ScreenshotStore = ScreenshotStore()) {
        self.context = context
        self.screenshots = screenshots
    }

    func save() {
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            print("DashProfit: save failed: \(error)")
        }
    }

    // MARK: - Offers

    @discardableResult
    func insert(_ analysis: OfferAnalysis, recognizedText: String?, screenshotFileName: String?) -> OfferRecord {
        if let existing = offer(id: analysis.id) {
            existing.update(with: analysis)
            save()
            return existing
        }
        let record = OfferRecord(analysis: analysis, recognizedText: recognizedText, screenshotFileName: screenshotFileName)
        context.insert(record)
        save()
        return record
    }

    func offer(id: UUID) -> OfferRecord? {
        let target = id
        var descriptor = FetchDescriptor<OfferRecord>(predicate: #Predicate<OfferRecord> { $0.id == target })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    func offers(since: Date? = nil) -> [OfferRecord] {
        var descriptor = FetchDescriptor<OfferRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        if let since {
            descriptor.predicate = #Predicate<OfferRecord> { $0.date >= since }
        }
        return (try? context.fetch(descriptor)) ?? []
    }

    func update(id: UUID, with analysis: OfferAnalysis) {
        guard let record = offer(id: id) else { return }
        record.update(with: analysis)
        save()
    }

    func setDecision(_ decision: UserDecision?, for id: UUID) {
        guard let record = offer(id: id) else { return }
        record.userDecision = decision
        save()
    }

    func delete(_ record: OfferRecord) {
        if let file = record.screenshotFileName {
            screenshots.delete(fileName: file)
        }
        context.delete(record)
        save()
    }

    /// Removes offers older than `days` (0 keeps everything). Logged deliveries are kept:
    /// they are the driver's earnings record.
    func pruneOffers(olderThanDays days: Int, now: Date = Date()) {
        guard days > 0, let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: now) else { return }
        let descriptor = FetchDescriptor<OfferRecord>(predicate: #Predicate<OfferRecord> { $0.date < cutoff })
        let old = (try? context.fetch(descriptor)) ?? []
        guard !old.isEmpty else { return }
        for record in old {
            if let file = record.screenshotFileName { screenshots.delete(fileName: file) }
            context.delete(record)
        }
        save()
    }

    /// Imports analyses queued by the Live Scan extension.
    @discardableResult
    func importInbox(from store: SharedStore) -> [OfferAnalysis] {
        let queued = store.drainInbox()
        var imported: [OfferAnalysis] = []
        for analysis in queued where offer(id: analysis.id) == nil {
            context.insert(OfferRecord(analysis: analysis))
            imported.append(analysis)
        }
        save()
        return imported
    }

    // MARK: - Deliveries and waits

    @discardableResult
    func logDelivery(
        offerID: UUID?, date: Date, merchantNames: [String], actualPay: Decimal,
        actualMinutes: Decimal, actualMiles: Decimal?, waits: [(name: String, minutes: Decimal)], note: String
    ) -> DeliveryRecord {
        let delivery = DeliveryRecord(
            date: date, offerID: offerID, merchantNames: merchantNames, actualPay: actualPay,
            actualMinutes: actualMinutes, actualMiles: actualMiles, note: note
        )
        context.insert(delivery)
        for wait in waits where !wait.name.trimmingCharacters(in: .whitespaces).isEmpty {
            context.insert(WaitRecord(merchantName: wait.name, minutes: wait.minutes, date: date, deliveryID: delivery.id))
        }
        if let offerID, let record = offer(id: offerID) {
            record.userDecision = .accepted
        }
        save()
        return delivery
    }

    func deliveries(since: Date? = nil) -> [DeliveryRecord] {
        var descriptor = FetchDescriptor<DeliveryRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        if let since {
            descriptor.predicate = #Predicate<DeliveryRecord> { $0.date >= since }
        }
        return (try? context.fetch(descriptor)) ?? []
    }

    func delivery(forOffer offerID: UUID) -> DeliveryRecord? {
        let target: UUID? = offerID
        var descriptor = FetchDescriptor<DeliveryRecord>(predicate: #Predicate<DeliveryRecord> { $0.offerID == target })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    func delete(_ delivery: DeliveryRecord) {
        let id: UUID? = delivery.id
        let waits = (try? context.fetch(FetchDescriptor<WaitRecord>(predicate: #Predicate<WaitRecord> { $0.deliveryID == id }))) ?? []
        for wait in waits { context.delete(wait) }
        context.delete(delivery)
        save()
    }

    @discardableResult
    func recordWait(merchantName: String, minutes: Decimal, date: Date = Date()) -> WaitRecord {
        let record = WaitRecord(merchantName: merchantName, minutes: minutes, date: date)
        context.insert(record)
        save()
        return record
    }

    func waits() -> [WaitRecord] {
        (try? context.fetch(FetchDescriptor<WaitRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
    }

    func delete(_ wait: WaitRecord) {
        context.delete(wait)
        save()
    }

    // MARK: - Restaurants

    func restaurants() -> [RestaurantRecord] {
        (try? context.fetch(FetchDescriptor<RestaurantRecord>(sortBy: [SortDescriptor(\.displayName)]))) ?? []
    }

    func setRating(_ rating: RestaurantRating, for name: String) {
        let key = MerchantName.key(name)
        guard !key.isEmpty else { return }
        let descriptor = FetchDescriptor<RestaurantRecord>(predicate: #Predicate<RestaurantRecord> { $0.key == key })
        if let existing = (try? context.fetch(descriptor))?.first {
            existing.rating = rating
        } else {
            context.insert(RestaurantRecord(name: name, rating: rating))
        }
        save()
    }

    /// Builds the restaurant snapshot the engine uses, from all recorded history.
    func buildKnowledge(settings: DecisionSettings, now: Date = Date()) -> RestaurantKnowledge {
        let waitRecords = waits()
        let ratingRecords = restaurants()
        let deliveryRecords = deliveries()

        var ratings: [String: RestaurantRating] = [:]
        var names: [String: String] = [:]
        for record in ratingRecords {
            ratings[record.key] = record.rating
            names[record.key] = record.displayName
        }
        for wait in waitRecords where names[wait.merchantKey] == nil {
            names[wait.merchantKey] = wait.displayName
        }
        for delivery in deliveryRecords {
            for name in delivery.merchantNames where names[MerchantName.key(name)] == nil {
                names[MerchantName.key(name)] = name
            }
        }
        return RestaurantStatsCalculator.insights(
            waits: waitRecords.map(\.sample),
            // Offer analysis is for DoorDash: pay from other platforms must not change it.
            outcomes: deliveryRecords.filter { $0.platform == .doordash }.map(\.outcome),
            ratings: ratings,
            displayNames: names,
            settings: settings,
            now: now
        )
    }

    // MARK: - Reset

    func deleteAllOffers() {
        try? context.delete(model: OfferRecord.self)
        screenshots.deleteAll()
        save()
    }

    func deleteAllData() {
        try? context.delete(model: OfferRecord.self)
        try? context.delete(model: DeliveryRecord.self)
        try? context.delete(model: WaitRecord.self)
        try? context.delete(model: RestaurantRecord.self)
        screenshots.deleteAll()
        save()
    }
}
