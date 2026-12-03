import Foundation

/// The three advisory recommendations. DashProfit never accepts or declines for the driver.
public enum Verdict: String, Codable, CaseIterable, Sendable {
    case accept, consider, decline

    public var label: String { rawValue.uppercased() }

    /// Ordering used for caps: decline < consider < accept.
    public var rank: Int {
        switch self {
        case .decline: return 0
        case .consider: return 1
        case .accept: return 2
        }
    }
}

public enum Tier: String, Codable, Sendable {
    case excellent, good, marginal, poor
    case failedRequirement

    public var title: String {
        switch self {
        case .excellent: return "Excellent Offer"
        case .good: return "Good Offer"
        case .marginal: return "Marginal Offer"
        case .poor: return "Poor Offer"
        case .failedRequirement: return "Low Profitability"
        }
    }
}

public struct Recommendation: Codable, Equatable, Sendable {
    public var verdict: Verdict
    public var tier: Tier
    /// Overrides the tier title, e.g. "Avoided Restaurant".
    public var titleOverride: String?

    public init(verdict: Verdict, tier: Tier, titleOverride: String? = nil) {
        self.verdict = verdict
        self.tier = tier
        self.titleOverride = titleOverride
    }

    /// "ACCEPT — Excellent Offer"
    public var headline: String { "\(verdict.label) — \(titleOverride ?? tier.title)" }
}

/// Requirements that force a DECLINE regardless of the score.
public enum HardRequirement: String, Codable, CaseIterable, Sendable {
    case minimumPayoutPerMile
    case minimumPayout
    case positiveNetProfit
    case avoidedRestaurant
    case maximumDistance
    case minimumHourly
}

/// Rules that prevent an ACCEPT without forcing a DECLINE.
public enum AcceptCap: String, Codable, CaseIterable, Sendable {
    case effectivePayoutPerMileBelowMinimum
    case hourlyBelowMinimum
    case lowConfidence
}

public struct Reason: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case positive, negative, caution, info }
    public var kind: Kind
    public var message: String
    /// Higher is more important. Hard requirement failures are 100.
    public var priority: Int

    public init(_ kind: Kind, _ message: String, priority: Int) {
        self.kind = kind
        self.message = message
        self.priority = priority
    }
}

public struct Confidence: Codable, Equatable, Sendable {
    public enum Level: String, Codable, Sendable {
        case high, medium, low
        public var title: String { rawValue.capitalized }
    }

    /// 0...1
    public var value: Double
    /// Human-readable explanations of what reduced confidence.
    public var factors: [String]

    public init(value: Double, factors: [String] = []) {
        // Rounded to whole percent so accumulated binary error never flips a level boundary.
        self.value = (max(0, min(1, value)) * 100).rounded() / 100
        self.factors = factors
    }

    public var level: Level {
        if value >= 0.75 { return .high }
        if value >= 0.5 { return .medium }
        return .low
    }

    /// Score uncertainty in points, displayed as "70 ± 6".
    public var scoreUncertainty: Int {
        Int(((1 - value) * 20).rounded())
    }
}

/// How reliable an estimate is.
public enum Reliability: String, Codable, Comparable, Sendable {
    case none, low, medium, high

    private var order: Int {
        switch self {
        case .none: return 0
        case .low: return 1
        case .medium: return 2
        case .high: return 3
        }
    }

    public static func < (lhs: Reliability, rhs: Reliability) -> Bool { lhs.order < rhs.order }

    /// Medium or better is reliable enough to cap an ACCEPT.
    public var isReliable: Bool { self >= .medium }
}

public struct RepositionEstimate: Codable, Equatable, Sendable {
    public enum Basis: Codable, Equatable, Sendable {
        case preferredArea(name: String)
        case outlyingArea(name: String)
        case nearHotspot(name: String, straightLineMiles: Double)
        case farFromHotspot(name: String, straightLineMiles: Double)
        case assumedFractionOfTrip
        case assumedFixedMiles
        case unknown
    }

    /// Estimated miles needed after the final drop-off to get back to a good area.
    /// `nil` means unknown (not guessed).
    public var miles: Decimal?
    public var reliability: Reliability
    public var basis: Basis

    public init(miles: Decimal?, reliability: Reliability, basis: Basis) {
        self.miles = miles
        self.reliability = reliability
        self.basis = basis
    }

    public var endsInPreferredArea: Bool {
        switch basis {
        case .preferredArea, .nearHotspot: return true
        default: return false
        }
    }

    public var endsOutsidePreferredZones: Bool {
        switch basis {
        case .outlyingArea, .farFromHotspot: return true
        default: return false
        }
    }

    public var description: String {
        switch basis {
        case .preferredArea(let name): return "Ends in preferred area \(name)"
        case .outlyingArea(let name): return "Ends in \(name), outside your preferred zones"
        case .nearHotspot(let name, _): return "Ends near \(name)"
        case .farFromHotspot(let name, let miles):
            return "Ends \(Fmt.decimalNumber(DecimalMath.fromDouble(miles, scale: 1) ?? 0, minFraction: 1, maxFraction: 1)) mi (straight line) from \(name)"
        case .assumedFractionOfTrip: return "Destination unknown — assumed return share of trip"
        case .assumedFixedMiles: return "Destination unknown — assumed fixed return miles"
        case .unknown: return "Destination unknown — return trip not estimated"
        }
    }
}

public struct TimeComponent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case offerEstimate, driving, pickupOverhead, restaurantWait, extraRestaurantWait
        case shopping, checkout, dropoff, repositioning

        public var title: String {
            switch self {
            case .offerEstimate: return "Offer's time estimate"
            case .driving: return "Driving"
            case .pickupOverhead: return "Pickup (park, walk, confirm)"
            case .restaurantWait: return "Restaurant wait"
            case .extraRestaurantWait: return "Extra wait (restaurant history)"
            case .shopping: return "Shopping"
            case .checkout: return "Checkout"
            case .dropoff: return "Drop-off"
            case .repositioning: return "Return / repositioning"
            }
        }
    }

    public var kind: Kind
    public var minutes: Decimal
    /// True when the value came from the offer itself.
    public var fromOffer: Bool

    public init(kind: Kind, minutes: Decimal, fromOffer: Bool) {
        self.kind = kind
        self.minutes = minutes
        self.fromOffer = fromOffer
    }
}

public struct TimeEstimate: Codable, Equatable, Sendable {
    public var components: [TimeComponent]
    public var usedOfferTime: Bool
    /// Some restaurant waits came from defaults rather than history or ratings.
    public var usedDefaultWaits: Bool
    public var reliability: Reliability

    public init(components: [TimeComponent], usedOfferTime: Bool, usedDefaultWaits: Bool, reliability: Reliability) {
        self.components = components
        self.usedOfferTime = usedOfferTime
        self.usedDefaultWaits = usedDefaultWaits
        self.reliability = reliability
    }

    public var totalMinutes: Decimal { components.reduce(0) { $0 + $1.minutes } }

    public func minutes(of kind: TimeComponent.Kind) -> Decimal {
        components.filter { $0.kind == kind }.reduce(0) { $0 + $1.minutes }
    }
}

/// Calculated values. `payout`, `advertisedMiles` and `advertisedPayoutPerMile` are
/// known from the offer; everything else is an estimate.
public struct OfferMetrics: Codable, Equatable, Sendable {
    // Known
    public var payout: Decimal
    public var advertisedMiles: Decimal
    public var advertisedPayoutPerMile: Decimal
    // Estimated
    public var reposition: RepositionEstimate
    public var effectiveMiles: Decimal
    public var effectivePayoutPerMile: Decimal
    public var vehicleCost: Decimal
    public var netProfit: Decimal
    public var time: TimeEstimate
    public var grossHourly: Decimal
    public var netHourly: Decimal
    /// Average expected restaurant wait per pickup.
    public var expectedWaitPerPickup: Decimal

    public init(
        payout: Decimal, advertisedMiles: Decimal, advertisedPayoutPerMile: Decimal,
        reposition: RepositionEstimate, effectiveMiles: Decimal, effectivePayoutPerMile: Decimal,
        vehicleCost: Decimal, netProfit: Decimal, time: TimeEstimate,
        grossHourly: Decimal, netHourly: Decimal, expectedWaitPerPickup: Decimal
    ) {
        self.payout = payout
        self.advertisedMiles = advertisedMiles
        self.advertisedPayoutPerMile = advertisedPayoutPerMile
        self.reposition = reposition
        self.effectiveMiles = effectiveMiles
        self.effectivePayoutPerMile = effectivePayoutPerMile
        self.vehicleCost = vehicleCost
        self.netProfit = netProfit
        self.time = time
        self.grossHourly = grossHourly
        self.netHourly = netHourly
        self.expectedWaitPerPickup = expectedWaitPerPickup
    }

    public var totalMinutes: Decimal { time.totalMinutes }
}

public struct ScoreComponent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case effectivePayoutPerMile, netHourly, netProfit, destinationEfficiency, waitAndComplexity

        public var title: String {
            switch self {
            case .effectivePayoutPerMile: return "Effective $/mile"
            case .netHourly: return "Net hourly"
            case .netProfit: return "Net profit"
            case .destinationEfficiency: return "Destination & return"
            case .waitAndComplexity: return "Wait & complexity"
            }
        }
    }

    public var kind: Kind
    /// 0...100, nil when the data needed is unavailable.
    public var points: Double?
    /// Configured weight before redistribution.
    public var configuredWeight: Double
    /// Share of the final score after redistributing unavailable weights (0...1).
    public var appliedWeight: Double
    public var note: String

    public init(kind: Kind, points: Double?, configuredWeight: Double, appliedWeight: Double, note: String) {
        self.kind = kind
        self.points = points
        self.configuredWeight = configuredWeight
        self.appliedWeight = appliedWeight
        self.note = note
    }
}

public struct ScoreAdjustment: Codable, Equatable, Sendable {
    public var points: Double
    public var reason: String

    public init(points: Double, reason: String) {
        self.points = points
        self.reason = reason
    }
}

public struct ScoreBreakdown: Codable, Equatable, Sendable {
    public var components: [ScoreComponent]
    public var adjustments: [ScoreAdjustment]
    /// Final 0...100 score.
    public var score: Int
    /// Fraction of configured weight that had to be redistributed (0...1).
    public var redistributedWeight: Double

    public init(components: [ScoreComponent], adjustments: [ScoreAdjustment], score: Int, redistributedWeight: Double) {
        self.components = components
        self.adjustments = adjustments
        self.score = score
        self.redistributedWeight = redistributedWeight
    }
}

public enum AnalysisOutcome: Codable, Equatable, Sendable {
    case recommendation(Recommendation)
    /// Essential information could not be read confidently. No recommendation is made.
    case needsVerification(missing: [OfferField], message: String)
}

/// The complete result of analyzing one offer.
public struct OfferAnalysis: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var offer: Offer
    public var outcome: AnalysisOutcome
    public var metrics: OfferMetrics?
    public var score: ScoreBreakdown?
    public var confidence: Confidence
    /// Sorted by priority, most important first.
    public var reasons: [Reason]
    public var failedRequirements: [HardRequirement]
    public var appliedCaps: [AcceptCap]
    public var evaluatedAt: Date
    public var fingerprint: String

    public init(
        id: UUID = UUID(), offer: Offer, outcome: AnalysisOutcome, metrics: OfferMetrics?,
        score: ScoreBreakdown?, confidence: Confidence, reasons: [Reason],
        failedRequirements: [HardRequirement], appliedCaps: [AcceptCap], evaluatedAt: Date, fingerprint: String
    ) {
        self.id = id
        self.offer = offer
        self.outcome = outcome
        self.metrics = metrics
        self.score = score
        self.confidence = confidence
        self.reasons = reasons
        self.failedRequirements = failedRequirements
        self.appliedCaps = appliedCaps
        self.evaluatedAt = evaluatedAt
        self.fingerprint = fingerprint
    }

    public var recommendation: Recommendation? {
        if case .recommendation(let rec) = outcome { return rec }
        return nil
    }

    public var verdict: Verdict? { recommendation?.verdict }

    public var needsVerification: Bool {
        if case .needsVerification = outcome { return true }
        return false
    }

    public var headline: String {
        switch outcome {
        case .recommendation(let rec): return rec.headline
        case .needsVerification: return "VERIFY — Check Offer Details"
        }
    }

    /// The single most important reason, shown in notifications.
    public var primaryReason: String {
        if case .needsVerification(_, let message) = outcome { return message }
        return reasons.first?.message ?? ""
    }

    /// True when the score did not decide the verdict (a hard requirement failed).
    public var scoreApplies: Bool { failedRequirements.isEmpty }
}

/// Hashable by identity so analyses can drive SwiftUI navigation. Equality still compares
/// every field, so equal values always hash equally.
extension OfferAnalysis: Hashable {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
