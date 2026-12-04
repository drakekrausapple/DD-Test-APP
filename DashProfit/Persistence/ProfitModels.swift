import DashProfitCore
import Foundation
import SwiftData

/// How a trip was created.
enum TripSource: String {
    case manual, automatic, entered
}

/// A drive recorded with GPS, started by the driver or detected automatically, or a trip
/// the driver typed in. Location stays on this iPhone.
@Model
final class TripRecord {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    /// nil while recording.
    var endedAt: Date?
    /// Distance measured from GPS, in meters.
    var trackedMeters: Double
    /// A correction typed by the driver; replaces the tracked distance when set.
    var correctedMilesHundredths: Int?
    var purposeRaw: String
    var sourceRaw: String
    var note: String
    /// Time of the last accepted GPS reading (for recovering an interrupted trip).
    var lastReadingAt: Date?
    /// Simplified route, see `RouteSimplifier.encode`.
    var routeData: Data?
    var timeZoneID: String?
    /// Platform the trip was for, if the driver set one.
    var platformKey: String?
    /// The app stopped while the trip was recording and the driver resumed or ended it.
    var wasInterrupted: Bool

    init(id: UUID = UUID(), startedAt: Date, purpose: TripPurpose, source: TripSource, endedAt: Date? = nil, trackedMeters: Double = 0, note: String = "") {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.trackedMeters = max(0, trackedMeters)
        purposeRaw = purpose.rawValue
        sourceRaw = source.rawValue
        self.note = note
        timeZoneID = TimeZone.current.identifier
        wasInterrupted = false
    }

    var purpose: TripPurpose {
        get { TripPurpose(rawValue: purposeRaw) ?? .unclassified }
        set { purposeRaw = newValue.rawValue }
    }

    var source: TripSource { TripSource(rawValue: sourceRaw) ?? .manual }
    var isActive: Bool { endedAt == nil }
    var trackedMiles: Decimal { Mileage.miles(fromMeters: trackedMeters) }

    var miles: Decimal {
        correctedMilesHundredths.map(DecimalMath.fromHundredths) ?? trackedMiles
    }

    var isCorrected: Bool { correctedMilesHundredths != nil }
    var timeZone: TimeZone? { timeZoneID.flatMap(TimeZone.init(identifier:)) }
    var route: [GeoPoint] { RouteSimplifier.decode(routeData) }

    var duration: TimeInterval { max(0, (endedAt ?? Date()).timeIntervalSince(startedAt)) }

    var fact: TripFact {
        TripFact(id: id, start: startedAt, end: endedAt, miles: miles, purpose: purpose, timeZone: timeZone)
    }
}

/// A business expense with its actual amount.
@Model
final class ExpenseRecord {
    @Attribute(.unique) var id: UUID
    var date: Date
    var categoryRaw: String
    var amountCents: Int
    var note: String
    /// Optional, for fuel.
    var gallonsHundredths: Int?

    init(id: UUID = UUID(), date: Date, category: ExpenseCategory, amount: Decimal, note: String = "", gallons: Decimal? = nil) {
        self.id = id
        self.date = date
        categoryRaw = category.rawValue
        amountCents = DecimalMath.cents(max(0, amount))
        self.note = note
        gallonsHundredths = gallons.map(DecimalMath.hundredths)
    }

    var category: ExpenseCategory {
        get { ExpenseCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    var amount: Decimal {
        get { DecimalMath.fromCents(amountCents) }
        set { amountCents = DecimalMath.cents(max(0, newValue)) }
    }

    var gallons: Decimal? { gallonsHundredths.map(DecimalMath.fromHundredths) }

    var fact: ExpenseFact { ExpenseFact(id: id, date: date, category: category, amount: amount) }
}
