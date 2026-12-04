import DashProfitCore
import Foundation
import SwiftData

/// Reads and writes earnings, trips and expenses. Uses the same main context as
/// `OfferRepository`.
@MainActor
final class ProfitRepository {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func save() {
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            Log.storage.error("Save failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Earnings (stored as DeliveryRecord so offer-linked deliveries and other
    // platforms share one history)

    struct EarningInput: Equatable {
        var date: Date
        var platform: PlatformRef
        var pay: Decimal
        var tips: Decimal?
        var deliveryCount: Int
        var minutes: Decimal?
        var miles: Decimal?
        var merchants: [String]
        var note: String
        var location: GeoPoint?
    }

    enum EarningError: LocalizedError, Equatable {
        case invalidPay, tipsExceedPay, invalidCount

        var errorDescription: String? {
            switch self {
            case .invalidPay: return "Enter the amount you were paid (more than $0, up to $10,000)."
            case .tipsExceedPay: return "Tips are part of the total pay, so they can't be more than the pay."
            case .invalidCount: return "Deliveries must be between 1 and 200."
            }
        }
    }

    static func validate(_ input: EarningInput) -> EarningError? {
        guard input.pay > 0, input.pay <= 10_000 else { return .invalidPay }
        if let tips = input.tips, tips > input.pay { return .tipsExceedPay }
        guard (1...200).contains(input.deliveryCount) else { return .invalidCount }
        return nil
    }

    /// An entry with the same platform and pay within two minutes, which is most likely
    /// the same earnings logged twice.
    func likelyDuplicate(of input: EarningInput, excluding id: UUID? = nil) -> DeliveryRecord? {
        let cents = DecimalMath.cents(input.pay)
        let from = input.date.addingTimeInterval(-120)
        let to = input.date.addingTimeInterval(120)
        let descriptor = FetchDescriptor<DeliveryRecord>(predicate: #Predicate<DeliveryRecord> {
            $0.actualPayCents == cents && $0.date >= from && $0.date <= to
        })
        let matches = (try? context.fetch(descriptor)) ?? []
        return matches.first { $0.id != id && $0.platform == input.platform }
    }

    @discardableResult
    func logEarning(_ input: EarningInput) throws -> DeliveryRecord {
        if let error = Self.validate(input) { throw error }
        let record = DeliveryRecord(
            date: input.date, offerID: nil, merchantNames: input.merchants, actualPay: input.pay,
            actualMinutes: max(0, input.minutes ?? 0), actualMiles: input.miles, note: input.note
        )
        apply(input, to: record)
        context.insert(record)
        save()
        return record
    }

    func update(_ record: DeliveryRecord, with input: EarningInput) throws {
        if let error = Self.validate(input) { throw error }
        record.date = input.date
        record.merchantNamesText = input.merchants.joined(separator: "\n")
        record.actualPayCents = DecimalMath.cents(input.pay)
        record.actualMinutesHundredths = DecimalMath.hundredths(max(0, input.minutes ?? 0))
        record.actualMilesHundredths = input.miles.map(DecimalMath.hundredths)
        record.note = input.note
        apply(input, to: record)
        save()
    }

    private func apply(_ input: EarningInput, to record: DeliveryRecord) {
        record.platform = input.platform
        record.tipCents = input.tips.map(DecimalMath.cents)
        record.deliveryCountRaw = input.deliveryCount == 1 ? nil : input.deliveryCount
        record.latitude = input.location?.latitude
        record.longitude = input.location?.longitude
    }

    func deliveries(in interval: DateInterval? = nil) -> [DeliveryRecord] {
        var descriptor = FetchDescriptor<DeliveryRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        if let interval {
            let start = interval.start, end = interval.end
            descriptor.predicate = #Predicate<DeliveryRecord> { $0.date >= start && $0.date < end }
        }
        return (try? context.fetch(descriptor)) ?? []
    }

    func delivery(id: UUID) -> DeliveryRecord? {
        let target = id
        var descriptor = FetchDescriptor<DeliveryRecord>(predicate: #Predicate<DeliveryRecord> { $0.id == target })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    /// Earnings as facts, with each delivery's recorded waits added up.
    func earningFacts(in interval: DateInterval? = nil) -> [EarningFact] {
        let records = deliveries(in: interval)
        let waits = (try? context.fetch(FetchDescriptor<WaitRecord>())) ?? []
        var waitByDelivery: [UUID: Decimal] = [:]
        for wait in waits {
            if let id = wait.deliveryID { waitByDelivery[id, default: 0] += wait.minutes }
        }
        return records.map { $0.fact(waitMinutes: waitByDelivery[$0.id]) }
    }

    // MARK: - Trips

    func trips(in interval: DateInterval? = nil) -> [TripRecord] {
        var descriptor = FetchDescriptor<TripRecord>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        if let interval {
            let start = interval.start, end = interval.end
            descriptor.predicate = #Predicate<TripRecord> { $0.startedAt >= start && $0.startedAt < end }
        }
        return (try? context.fetch(descriptor)) ?? []
    }

    func trip(id: UUID) -> TripRecord? {
        let target = id
        var descriptor = FetchDescriptor<TripRecord>(predicate: #Predicate<TripRecord> { $0.id == target })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    /// Trips still marked as recording, newest first.
    func activeTrips() -> [TripRecord] {
        let descriptor = FetchDescriptor<TripRecord>(
            predicate: #Predicate<TripRecord> { $0.endedAt == nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func tripFacts(in interval: DateInterval? = nil) -> [TripFact] {
        trips(in: interval).map(\.fact)
    }

    @discardableResult
    func startTrip(at date: Date, purpose: TripPurpose, source: TripSource) -> TripRecord {
        let trip = TripRecord(startedAt: date, purpose: purpose, source: source)
        context.insert(trip)
        save()
        return trip
    }

    /// A trip the driver types in (no GPS).
    @discardableResult
    func addManualTrip(start: Date, end: Date, miles: Decimal, purpose: TripPurpose, note: String) -> TripRecord {
        let trip = TripRecord(startedAt: start, purpose: purpose, source: .entered, endedAt: max(start, end), note: note)
        trip.correctedMilesHundredths = DecimalMath.hundredths(max(0, miles))
        context.insert(trip)
        save()
        return trip
    }

    func classify(_ trips: [TripRecord], as purpose: TripPurpose) {
        for trip in trips { trip.purpose = purpose }
        save()
    }

    func delete(_ trip: TripRecord) {
        context.delete(trip)
        save()
    }

    // MARK: - Expenses

    func expenses(in interval: DateInterval? = nil) -> [ExpenseRecord] {
        var descriptor = FetchDescriptor<ExpenseRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        if let interval {
            let start = interval.start, end = interval.end
            descriptor.predicate = #Predicate<ExpenseRecord> { $0.date >= start && $0.date < end }
        }
        return (try? context.fetch(descriptor)) ?? []
    }

    func expense(id: UUID) -> ExpenseRecord? {
        let target = id
        var descriptor = FetchDescriptor<ExpenseRecord>(predicate: #Predicate<ExpenseRecord> { $0.id == target })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    func expenseFacts(in interval: DateInterval? = nil) -> [ExpenseFact] {
        expenses(in: interval).map(\.fact)
    }

    enum ExpenseError: LocalizedError {
        case invalidAmount
        var errorDescription: String? { "Enter an amount between $0.01 and $100,000." }
    }

    @discardableResult
    func addExpense(date: Date, category: ExpenseCategory, amount: Decimal, note: String, gallons: Decimal? = nil) throws -> ExpenseRecord {
        guard amount > 0, amount <= 100_000 else { throw ExpenseError.invalidAmount }
        let record = ExpenseRecord(date: date, category: category, amount: amount, note: note, gallons: gallons)
        context.insert(record)
        save()
        return record
    }

    func update(_ record: ExpenseRecord, date: Date, category: ExpenseCategory, amount: Decimal, note: String, gallons: Decimal?) throws {
        guard amount > 0, amount <= 100_000 else { throw ExpenseError.invalidAmount }
        record.date = date
        record.category = category
        record.amount = amount
        record.note = note
        record.gallonsHundredths = gallons.map(DecimalMath.hundredths)
        save()
    }

    func delete(_ expense: ExpenseRecord) {
        context.delete(expense)
        save()
    }

    // MARK: - Reset

    func deleteAllTrips() {
        try? context.delete(model: TripRecord.self)
        save()
    }

    func deleteAllExpenses() {
        try? context.delete(model: ExpenseRecord.self)
        save()
    }

    func deleteAll() {
        deleteAllTrips()
        deleteAllExpenses()
    }
}
