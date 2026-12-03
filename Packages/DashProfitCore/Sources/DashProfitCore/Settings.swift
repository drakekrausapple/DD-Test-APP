import Foundation

// MARK: - Areas and hotspots

/// A user-defined delivery area. Matching is offline: by keyword (city, neighborhood,
/// ZIP code as it appears on the offer) and, optionally, by coordinate radius when a
/// destination coordinate is available.
public struct DeliveryArea: Codable, Equatable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// Busy area with restaurants nearby; no repositioning needed.
        case preferred
        /// Area far from restaurants; returning costs miles and time.
        case outlying
    }

    public var id: UUID
    public var name: String
    public var kind: Kind
    /// Lowercased keywords matched against destination text, e.g. `["midtown", "95816"]`.
    public var keywords: [String]
    public var center: GeoPoint?
    public var radiusMiles: Decimal?
    /// User estimate of the miles needed to get back to a restaurant hotspot from here.
    /// Ignored for preferred areas (treated as 0).
    public var returnMiles: Decimal

    public init(
        id: UUID = UUID(),
        name: String,
        kind: Kind,
        keywords: [String] = [],
        center: GeoPoint? = nil,
        radiusMiles: Decimal? = nil,
        returnMiles: Decimal = 0
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.keywords = keywords
        self.center = center
        self.radiusMiles = radiusMiles
        self.returnMiles = returnMiles
    }

    enum CodingKeys: String, CodingKey { case id, name, kind, keywords, center, radiusMiles, returnMiles }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(UUID.self, .id, default: UUID())
        name = c.value(String.self, .name, default: "Area")
        kind = c.value(Kind.self, .kind, default: .preferred)
        keywords = c.value([String].self, .keywords, default: [])
        center = try? c.decodeIfPresent(GeoPoint.self, forKey: .center)
        radiusMiles = c.optionalDecimal(.radiusMiles)
        returnMiles = c.decimal(.returnMiles, default: 0)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(kind, forKey: .kind)
        try c.encode(keywords, forKey: .keywords)
        try c.encodeIfPresent(center, forKey: .center)
        try c.encodeDecimalIfPresent(radiusMiles, forKey: .radiusMiles)
        try c.encodeDecimal(returnMiles, forKey: .returnMiles)
    }
}

/// A restaurant cluster the driver likes to wait near.
public struct Hotspot: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var location: GeoPoint

    public init(id: UUID = UUID(), name: String, location: GeoPoint) {
        self.id = id
        self.name = name
        self.location = location
    }
}

// MARK: - Return trip settings

public struct ReturnTripSettings: Codable, Equatable, Sendable {
    public enum UnknownDestinationPolicy: String, Codable, CaseIterable, Sendable {
        /// Assume a fraction of the advertised trip must be driven back (capped).
        case fractionOfTrip
        /// Assume a fixed number of return miles.
        case fixedMiles
        /// Do not guess: repositioning is marked unknown and excluded from scoring.
        case markUnknown
    }

    public var unknownPolicy: UnknownDestinationPolicy = .fractionOfTrip
    public var unknownFraction: Decimal = dec("0.25")
    public var unknownFractionCapMiles: Decimal = 8
    public var unknownFixedMiles: Decimal = 2
    /// Road distance is longer than straight-line distance.
    public var roadCircuityFactor: Decimal = dec("1.25")
    /// Destinations within this many straight-line miles of a hotspot need no repositioning.
    public var hotspotRadiusMiles: Decimal = dec("1.5")
    public var areas: [DeliveryArea] = []
    public var hotspots: [Hotspot] = []
    /// When enabled, the app may use Apple's geocoder (network) to locate destination text.
    public var useGeocoding: Bool = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case unknownPolicy, unknownFraction, unknownFractionCapMiles, unknownFixedMiles
        case roadCircuityFactor, hotspotRadiusMiles, areas, hotspots, useGeocoding
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ReturnTripSettings()
        unknownPolicy = c.value(UnknownDestinationPolicy.self, .unknownPolicy, default: d.unknownPolicy)
        unknownFraction = c.decimal(.unknownFraction, default: d.unknownFraction)
        unknownFractionCapMiles = c.decimal(.unknownFractionCapMiles, default: d.unknownFractionCapMiles)
        unknownFixedMiles = c.decimal(.unknownFixedMiles, default: d.unknownFixedMiles)
        roadCircuityFactor = c.decimal(.roadCircuityFactor, default: d.roadCircuityFactor)
        hotspotRadiusMiles = c.decimal(.hotspotRadiusMiles, default: d.hotspotRadiusMiles)
        areas = c.value([DeliveryArea].self, .areas, default: [])
        hotspots = c.value([Hotspot].self, .hotspots, default: [])
        useGeocoding = c.value(Bool.self, .useGeocoding, default: false)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(unknownPolicy, forKey: .unknownPolicy)
        try c.encodeDecimal(unknownFraction, forKey: .unknownFraction)
        try c.encodeDecimal(unknownFractionCapMiles, forKey: .unknownFractionCapMiles)
        try c.encodeDecimal(unknownFixedMiles, forKey: .unknownFixedMiles)
        try c.encodeDecimal(roadCircuityFactor, forKey: .roadCircuityFactor)
        try c.encodeDecimal(hotspotRadiusMiles, forKey: .hotspotRadiusMiles)
        try c.encode(areas, forKey: .areas)
        try c.encode(hotspots, forKey: .hotspots)
        try c.encode(useGeocoding, forKey: .useGeocoding)
    }
}

// MARK: - Scoring configuration

/// Relative weights of the score components. They are normalized, so they do not
/// need to add up to 100; unavailable components have their weight redistributed.
public struct ScoringWeights: Codable, Equatable, Sendable {
    public var effectivePayoutPerMile: Double = 35
    public var netHourly: Double = 30
    public var netProfit: Double = 15
    public var destinationEfficiency: Double = 10
    public var waitAndComplexity: Double = 10

    public init() {}

    public init(effectivePayoutPerMile: Double, netHourly: Double, netProfit: Double, destinationEfficiency: Double, waitAndComplexity: Double) {
        self.effectivePayoutPerMile = effectivePayoutPerMile
        self.netHourly = netHourly
        self.netProfit = netProfit
        self.destinationEfficiency = destinationEfficiency
        self.waitAndComplexity = waitAndComplexity
    }

    enum CodingKeys: String, CodingKey {
        case effectivePayoutPerMile, netHourly, netProfit, destinationEfficiency, waitAndComplexity
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ScoringWeights()
        effectivePayoutPerMile = c.value(Double.self, .effectivePayoutPerMile, default: d.effectivePayoutPerMile)
        netHourly = c.value(Double.self, .netHourly, default: d.netHourly)
        netProfit = c.value(Double.self, .netProfit, default: d.netProfit)
        destinationEfficiency = c.value(Double.self, .destinationEfficiency, default: d.destinationEfficiency)
        waitAndComplexity = c.value(Double.self, .waitAndComplexity, default: d.waitAndComplexity)
    }

    public var total: Double {
        [effectivePayoutPerMile, netHourly, netProfit, destinationEfficiency, waitAndComplexity]
            .map { max(0, $0) }
            .reduce(0, +)
    }

    public func weight(for component: ScoreComponent.Kind) -> Double {
        switch component {
        case .effectivePayoutPerMile: return max(0, effectivePayoutPerMile)
        case .netHourly: return max(0, netHourly)
        case .netProfit: return max(0, netProfit)
        case .destinationEfficiency: return max(0, destinationEfficiency)
        case .waitAndComplexity: return max(0, waitAndComplexity)
        }
    }
}

public struct ScoreThresholds: Codable, Equatable, Sendable {
    public var excellent: Int = 75
    public var good: Int = 60
    public var consider: Int = 40

    public init() {}

    public init(excellent: Int, good: Int, consider: Int) {
        self.excellent = excellent
        self.good = good
        self.consider = consider
    }

    enum CodingKeys: String, CodingKey { case excellent, good, consider }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ScoreThresholds()
        excellent = c.value(Int.self, .excellent, default: d.excellent)
        good = c.value(Int.self, .good, default: d.good)
        consider = c.value(Int.self, .consider, default: d.consider)
    }

    /// Thresholds sanitized into a strictly ordered set within 1...100.
    public var sanitized: ScoreThresholds {
        let c = min(max(consider, 1), 98)
        let g = min(max(good, c + 1), 99)
        let e = min(max(excellent, g + 1), 100)
        return ScoreThresholds(excellent: e, good: g, consider: c)
    }
}

// MARK: - Decision settings

/// Every user-configurable input of the profitability engine.
public struct DecisionSettings: Codable, Equatable, Sendable {
    // Hard requirements
    public var minimumPayoutPerMile: Decimal = dec("1.50")
    public var enforceMinimumPayoutPerMile: Bool = true
    public var minimumPayout: Decimal = dec("5.00")
    public var enforceMinimumPayout: Bool = true
    public var declineNonPositiveNetProfit: Bool = true
    public var declineAvoidedRestaurants: Bool = true
    public var maximumPreferredMiles: Decimal = 10
    public var treatMaximumMilesAsHardLimit: Bool = false

    // Targets
    public var preferredPayoutPerMile: Decimal = dec("2.00")
    public var targetGrossHourly: Decimal = dec("22.00")
    public var minimumGrossHourly: Decimal = dec("18.00")
    /// When true, an offer whose estimated gross hourly is below `minimumGrossHourly`
    /// cannot be ACCEPT (it is capped at CONSIDER).
    public var capAcceptBelowMinimumHourly: Bool = true
    /// Optional hard requirement: DECLINE when estimated gross hourly is below `minimumGrossHourly`.
    public var enforceMinimumHourlyAsHardLimit: Bool = false

    // Vehicle
    public var vehicleCostPerMile: Decimal = dec("0.35")

    // Time model (minutes unless noted)
    public var averageSpeedMph: Decimal = 24
    public var pickupOverheadMinutes: Decimal = 4
    public var defaultRestaurantWaitMinutes: Decimal = 5
    public var dropoffMinutes: Decimal = 3
    public var shoppingBaseMinutes: Decimal = 6
    public var shoppingMinutesPerItem: Decimal = dec("1.5")
    public var shoppingCheckoutMinutes: Decimal = 5
    /// Assumed item count for a shopping order whose item count is not shown.
    public var shoppingAssumedItems: Int = 15

    // Return trips / destinations
    public var returnTrip = ReturnTripSettings()

    // Scoring
    public var weights = ScoringWeights()
    public var thresholds = ScoreThresholds()
    /// Length of a "typical" offer used to derive the net-profit scoring target.
    public var referenceOfferMinutes: Decimal = 30
    /// Points removed per mile beyond `maximumPreferredMiles` (capped at `longDistancePenaltyCap`).
    public var longDistancePenaltyPerMile: Double = 3
    public var longDistancePenaltyCap: Double = 20

    // Restaurant learning
    public var restaurantMinimumSamples: Int = 3
    public var restaurantHalfLifeDays: Double = 45
    public var restaurantMaxSamples: Int = 30

    // Duplicate suppression
    public var duplicateWindowSeconds: Double = 180

    public init() {}

    public static let `default` = DecisionSettings()

    /// Net share of gross at the preferred payout per mile. Used to translate the
    /// user's gross targets into net scoring targets.
    public var netFactor: Decimal {
        Self.netShare(cost: vehicleCostPerMile, payPerMile: preferredPayoutPerMile)
    }

    /// Net share of gross at the minimum payout per mile. Used for the net scoring
    /// anchors that correspond to the user's minimums.
    public var netFactorAtMinimum: Decimal {
        Self.netShare(cost: vehicleCostPerMile, payPerMile: minimumPayoutPerMile)
    }

    static func netShare(cost: Decimal, payPerMile: Decimal) -> Decimal {
        guard payPerMile > 0 else { return 1 }
        return DecimalMath.clamp(1 - cost / payPerMile, dec("0.3"), 1)
    }

    enum CodingKeys: String, CodingKey {
        case minimumPayoutPerMile, enforceMinimumPayoutPerMile, minimumPayout, enforceMinimumPayout
        case declineNonPositiveNetProfit, declineAvoidedRestaurants, maximumPreferredMiles, treatMaximumMilesAsHardLimit
        case preferredPayoutPerMile, targetGrossHourly, minimumGrossHourly, capAcceptBelowMinimumHourly, enforceMinimumHourlyAsHardLimit
        case vehicleCostPerMile
        case averageSpeedMph, pickupOverheadMinutes, defaultRestaurantWaitMinutes, dropoffMinutes
        case shoppingBaseMinutes, shoppingMinutesPerItem, shoppingCheckoutMinutes, shoppingAssumedItems
        case returnTrip, weights, thresholds, referenceOfferMinutes, longDistancePenaltyPerMile, longDistancePenaltyCap
        case restaurantMinimumSamples, restaurantHalfLifeDays, restaurantMaxSamples
        case duplicateWindowSeconds
    }

    /// Decoding tolerates missing keys so settings saved by older versions keep working.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DecisionSettings()
        minimumPayoutPerMile = c.decimal(.minimumPayoutPerMile, default: d.minimumPayoutPerMile)
        enforceMinimumPayoutPerMile = c.value(Bool.self, .enforceMinimumPayoutPerMile, default: d.enforceMinimumPayoutPerMile)
        minimumPayout = c.decimal(.minimumPayout, default: d.minimumPayout)
        enforceMinimumPayout = c.value(Bool.self, .enforceMinimumPayout, default: d.enforceMinimumPayout)
        declineNonPositiveNetProfit = c.value(Bool.self, .declineNonPositiveNetProfit, default: d.declineNonPositiveNetProfit)
        declineAvoidedRestaurants = c.value(Bool.self, .declineAvoidedRestaurants, default: d.declineAvoidedRestaurants)
        maximumPreferredMiles = c.decimal(.maximumPreferredMiles, default: d.maximumPreferredMiles)
        treatMaximumMilesAsHardLimit = c.value(Bool.self, .treatMaximumMilesAsHardLimit, default: d.treatMaximumMilesAsHardLimit)
        preferredPayoutPerMile = c.decimal(.preferredPayoutPerMile, default: d.preferredPayoutPerMile)
        targetGrossHourly = c.decimal(.targetGrossHourly, default: d.targetGrossHourly)
        minimumGrossHourly = c.decimal(.minimumGrossHourly, default: d.minimumGrossHourly)
        capAcceptBelowMinimumHourly = c.value(Bool.self, .capAcceptBelowMinimumHourly, default: d.capAcceptBelowMinimumHourly)
        enforceMinimumHourlyAsHardLimit = c.value(Bool.self, .enforceMinimumHourlyAsHardLimit, default: d.enforceMinimumHourlyAsHardLimit)
        vehicleCostPerMile = c.decimal(.vehicleCostPerMile, default: d.vehicleCostPerMile)
        averageSpeedMph = c.decimal(.averageSpeedMph, default: d.averageSpeedMph)
        pickupOverheadMinutes = c.decimal(.pickupOverheadMinutes, default: d.pickupOverheadMinutes)
        defaultRestaurantWaitMinutes = c.decimal(.defaultRestaurantWaitMinutes, default: d.defaultRestaurantWaitMinutes)
        dropoffMinutes = c.decimal(.dropoffMinutes, default: d.dropoffMinutes)
        shoppingBaseMinutes = c.decimal(.shoppingBaseMinutes, default: d.shoppingBaseMinutes)
        shoppingMinutesPerItem = c.decimal(.shoppingMinutesPerItem, default: d.shoppingMinutesPerItem)
        shoppingCheckoutMinutes = c.decimal(.shoppingCheckoutMinutes, default: d.shoppingCheckoutMinutes)
        shoppingAssumedItems = c.value(Int.self, .shoppingAssumedItems, default: d.shoppingAssumedItems)
        returnTrip = c.value(ReturnTripSettings.self, .returnTrip, default: d.returnTrip)
        weights = c.value(ScoringWeights.self, .weights, default: d.weights)
        thresholds = c.value(ScoreThresholds.self, .thresholds, default: d.thresholds)
        referenceOfferMinutes = c.decimal(.referenceOfferMinutes, default: d.referenceOfferMinutes)
        longDistancePenaltyPerMile = c.value(Double.self, .longDistancePenaltyPerMile, default: d.longDistancePenaltyPerMile)
        longDistancePenaltyCap = c.value(Double.self, .longDistancePenaltyCap, default: d.longDistancePenaltyCap)
        restaurantMinimumSamples = c.value(Int.self, .restaurantMinimumSamples, default: d.restaurantMinimumSamples)
        restaurantHalfLifeDays = c.value(Double.self, .restaurantHalfLifeDays, default: d.restaurantHalfLifeDays)
        restaurantMaxSamples = c.value(Int.self, .restaurantMaxSamples, default: d.restaurantMaxSamples)
        duplicateWindowSeconds = c.value(Double.self, .duplicateWindowSeconds, default: d.duplicateWindowSeconds)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeDecimal(minimumPayoutPerMile, forKey: .minimumPayoutPerMile)
        try c.encode(enforceMinimumPayoutPerMile, forKey: .enforceMinimumPayoutPerMile)
        try c.encodeDecimal(minimumPayout, forKey: .minimumPayout)
        try c.encode(enforceMinimumPayout, forKey: .enforceMinimumPayout)
        try c.encode(declineNonPositiveNetProfit, forKey: .declineNonPositiveNetProfit)
        try c.encode(declineAvoidedRestaurants, forKey: .declineAvoidedRestaurants)
        try c.encodeDecimal(maximumPreferredMiles, forKey: .maximumPreferredMiles)
        try c.encode(treatMaximumMilesAsHardLimit, forKey: .treatMaximumMilesAsHardLimit)
        try c.encodeDecimal(preferredPayoutPerMile, forKey: .preferredPayoutPerMile)
        try c.encodeDecimal(targetGrossHourly, forKey: .targetGrossHourly)
        try c.encodeDecimal(minimumGrossHourly, forKey: .minimumGrossHourly)
        try c.encode(capAcceptBelowMinimumHourly, forKey: .capAcceptBelowMinimumHourly)
        try c.encode(enforceMinimumHourlyAsHardLimit, forKey: .enforceMinimumHourlyAsHardLimit)
        try c.encodeDecimal(vehicleCostPerMile, forKey: .vehicleCostPerMile)
        try c.encodeDecimal(averageSpeedMph, forKey: .averageSpeedMph)
        try c.encodeDecimal(pickupOverheadMinutes, forKey: .pickupOverheadMinutes)
        try c.encodeDecimal(defaultRestaurantWaitMinutes, forKey: .defaultRestaurantWaitMinutes)
        try c.encodeDecimal(dropoffMinutes, forKey: .dropoffMinutes)
        try c.encodeDecimal(shoppingBaseMinutes, forKey: .shoppingBaseMinutes)
        try c.encodeDecimal(shoppingMinutesPerItem, forKey: .shoppingMinutesPerItem)
        try c.encodeDecimal(shoppingCheckoutMinutes, forKey: .shoppingCheckoutMinutes)
        try c.encode(shoppingAssumedItems, forKey: .shoppingAssumedItems)
        try c.encode(returnTrip, forKey: .returnTrip)
        try c.encode(weights, forKey: .weights)
        try c.encode(thresholds, forKey: .thresholds)
        try c.encodeDecimal(referenceOfferMinutes, forKey: .referenceOfferMinutes)
        try c.encode(longDistancePenaltyPerMile, forKey: .longDistancePenaltyPerMile)
        try c.encode(longDistancePenaltyCap, forKey: .longDistancePenaltyCap)
        try c.encode(restaurantMinimumSamples, forKey: .restaurantMinimumSamples)
        try c.encode(restaurantHalfLifeDays, forKey: .restaurantHalfLifeDays)
        try c.encode(restaurantMaxSamples, forKey: .restaurantMaxSamples)
        try c.encode(duplicateWindowSeconds, forKey: .duplicateWindowSeconds)
    }

    /// Problems that would make the engine behave unexpectedly, shown in Settings.
    public var validationIssues: [String] {
        var issues: [String] = []
        if minimumPayoutPerMile < 0 { issues.append("Minimum payout per mile cannot be negative.") }
        if preferredPayoutPerMile < minimumPayoutPerMile { issues.append("Preferred payout per mile is below the minimum.") }
        if targetGrossHourly < minimumGrossHourly { issues.append("Target hourly earnings are below the minimum hourly earnings.") }
        if vehicleCostPerMile < 0 { issues.append("Vehicle cost per mile cannot be negative.") }
        if averageSpeedMph <= 0 { issues.append("Average speed must be greater than zero.") }
        if weights.total <= 0 { issues.append("At least one scoring weight must be greater than zero.") }
        if maximumPreferredMiles <= 0 { issues.append("Maximum preferred distance must be greater than zero.") }
        return issues
    }
}
