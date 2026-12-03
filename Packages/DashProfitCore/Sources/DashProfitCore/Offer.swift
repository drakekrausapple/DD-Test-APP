import Foundation

/// How an offer reached DashProfit.
public enum CaptureSource: String, Codable, CaseIterable, Sendable {
    case shortcut          // Shortcuts "Take Screenshot" → Analyze (Back Tap / Action Button)
    case shareSheet        // Share sheet via a Shortcut
    case importedScreenshot
    case pastedImage
    case liveScan          // ReplayKit broadcast extension
    case manual
    case siri
    case sample

    public var displayName: String {
        switch self {
        case .shortcut: return "Shortcut"
        case .shareSheet: return "Share Sheet"
        case .importedScreenshot: return "Imported Screenshot"
        case .pastedImage: return "Pasted Image"
        case .liveScan: return "Live Scan"
        case .manual: return "Manual Entry"
        case .siri: return "Siri"
        case .sample: return "Sample"
        }
    }

    /// Whether values came from reading pixels (and therefore may contain OCR errors).
    public var isOCR: Bool {
        switch self {
        case .shortcut, .shareSheet, .importedScreenshot, .pastedImage, .liveScan: return true
        case .manual, .siri, .sample: return false
        }
    }
}

/// The fields of an offer.
public enum OfferField: String, Codable, CaseIterable, Sendable {
    case payout, miles, merchants, pickups, dropoffs, time, shopping, destination

    public var displayName: String {
        switch self {
        case .payout: return "payout"
        case .miles: return "mileage"
        case .merchants: return "restaurant"
        case .pickups: return "pickups"
        case .dropoffs: return "deliveries"
        case .time: return "delivery time"
        case .shopping: return "shopping details"
        case .destination: return "destination"
        }
    }
}

/// Confidence (0...1) that each extracted field is correct. Manual entry is 1.0.
public struct FieldConfidence: Codable, Equatable, Sendable {
    public var values: [OfferField: Double]

    public init(_ values: [OfferField: Double] = [:]) {
        self.values = values
    }

    public static let certain = FieldConfidence(Dictionary(uniqueKeysWithValues: OfferField.allCases.map { ($0, 1.0) }))

    public subscript(field: OfferField) -> Double {
        get { values[field] ?? 0 }
        set { values[field] = max(0, min(1, newValue)) }
    }

    // Encode as [String: Double] so the JSON is readable and stable.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: Double].self)
        var mapped: [OfferField: Double] = [:]
        for (key, value) in raw {
            if let field = OfferField(rawValue: key) { mapped[field] = value }
        }
        values = mapped
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) }))
    }
}

/// A delivery offer as read from a screenshot or entered by the driver.
///
/// Every value here is *known offer information* (what DoorDash displayed or the driver
/// typed). Anything DashProfit infers lives in `OfferMetrics` and is labelled estimated.
public struct Offer: Codable, Equatable, Sendable {
    /// Guaranteed total payout. Never includes assumed hidden tips.
    public var payout: Decimal?
    /// Total advertised mileage (for an add-on: the added miles).
    public var miles: Decimal?
    public var merchants: [String]
    public var pickupCount: Int
    public var dropoffCount: Int
    /// Total minutes shown on the offer (directly or derived from "Deliver by").
    public var displayedMinutes: Decimal?
    public var isShopping: Bool
    public var shoppingItemCount: Int?
    /// An additional order offered during an active delivery. Payout and miles are the
    /// incremental values shown on the add-on offer.
    public var isAddOn: Bool
    public var destinationText: String?
    public var destinationLocation: GeoPoint?
    /// A delivery area chosen explicitly by the driver (manual entry), by id.
    public var destinationAreaID: UUID?
    public var fieldConfidence: FieldConfidence
    public var source: CaptureSource

    public init(
        payout: Decimal?,
        miles: Decimal?,
        merchants: [String] = [],
        pickupCount: Int = 1,
        dropoffCount: Int = 1,
        displayedMinutes: Decimal? = nil,
        isShopping: Bool = false,
        shoppingItemCount: Int? = nil,
        isAddOn: Bool = false,
        destinationText: String? = nil,
        destinationLocation: GeoPoint? = nil,
        destinationAreaID: UUID? = nil,
        fieldConfidence: FieldConfidence = .certain,
        source: CaptureSource = .manual
    ) {
        self.payout = payout
        self.miles = miles
        self.merchants = merchants
        self.pickupCount = pickupCount
        self.dropoffCount = dropoffCount
        self.displayedMinutes = displayedMinutes
        self.isShopping = isShopping
        self.shoppingItemCount = shoppingItemCount
        self.isAddOn = isAddOn
        self.destinationText = destinationText
        self.destinationLocation = destinationLocation
        self.destinationAreaID = destinationAreaID
        self.fieldConfidence = fieldConfidence
        self.source = source
    }

    /// Pickup count sanitized to a plausible range.
    public var effectivePickupCount: Int { min(max(pickupCount, 1), 6) }
    /// Drop-off count sanitized to a plausible range.
    public var effectiveDropoffCount: Int { min(max(dropoffCount, 1), 8) }
    public var isStacked: Bool { effectivePickupCount > 1 || effectiveDropoffCount > 1 }

    public var merchantSummary: String {
        if merchants.isEmpty { return isShopping ? "Shopping order" : "Unknown restaurant" }
        if merchants.count == 1 { return merchants[0] }
        return merchants.prefix(2).joined(separator: " + ") + (merchants.count > 2 ? " +\(merchants.count - 2)" : "")
    }
}
