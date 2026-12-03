import Foundation

/// Normalized 0–100 scoring for offers that pass every hard requirement.
///
/// Each component maps its value onto the same calibrated scale:
/// a value exactly at the driver's *minimum* scores 40 (the CONSIDER boundary) and a
/// value exactly at the driver's *target* scores 70 (inside "Good"). Values are linearly
/// extrapolated and clamped to 0...100. An offer that meets every target therefore
/// scores about 70 (ACCEPT — Good); one that only meets minimums scores about 40
/// (CONSIDER — Marginal).
public enum ScoringEngine {
    static let minimumAnchorPoints = 40.0
    static let targetAnchorPoints = 70.0

    /// Linear anchor scoring, clamped to 0...100.
    public static func anchoredPoints(value: Double, minimum: Double, target: Double) -> Double {
        var span = target - minimum
        if !(span > 0) { span = max(abs(minimum) * 0.25, 0.01) }
        let raw = minimumAnchorPoints + (targetAnchorPoints - minimumAnchorPoints) * (value - minimum) / span
        return max(0, min(100, raw))
    }

    public static func score(offer: Offer, metrics: OfferMetrics, settings: DecisionSettings) -> ScoreBreakdown {
        let weights = settings.weights
        let nf = settings.netFactor
        let nfMin = settings.netFactorAtMinimum
        var components: [ScoreComponent] = []

        // 1. Effective payout per mile.
        let perMilePoints = anchoredPoints(
            value: DecimalMath.double(metrics.effectivePayoutPerMile),
            minimum: DecimalMath.double(settings.minimumPayoutPerMile),
            target: DecimalMath.double(settings.preferredPayoutPerMile)
        )
        let perMileNote = metrics.reposition.miles == nil
            ? "\(Fmt.rate(metrics.effectivePayoutPerMile, unit: "mi")) (return trip unknown)"
            : "\(Fmt.rate(metrics.effectivePayoutPerMile, unit: "mi")) incl. est. return"
        components.append(ScoreComponent(kind: .effectivePayoutPerMile, points: perMilePoints,
                                         configuredWeight: weights.weight(for: .effectivePayoutPerMile), appliedWeight: 0, note: perMileNote))

        // 2. Net hourly. Gross hourly minimum/target are converted to net using the vehicle
        // cost share at the minimum/preferred payout per mile respectively.
        let hourlyPoints = anchoredPoints(
            value: DecimalMath.double(metrics.netHourly),
            minimum: DecimalMath.double(settings.minimumGrossHourly * nfMin),
            target: DecimalMath.double(settings.targetGrossHourly * nf)
        )
        components.append(ScoreComponent(kind: .netHourly, points: hourlyPoints,
                                         configuredWeight: weights.weight(for: .netHourly), appliedWeight: 0,
                                         note: "\(Fmt.rate(metrics.netHourly, unit: "hr")) est. net"))

        // 3. Net profit. Target = half an hour (configurable) at the net target rate.
        let profitTarget = settings.targetGrossHourly * nf * settings.referenceOfferMinutes / 60
        let profitPoints = anchoredPoints(
            value: DecimalMath.double(metrics.netProfit),
            minimum: DecimalMath.double(settings.minimumPayout * nfMin),
            target: DecimalMath.double(profitTarget)
        )
        components.append(ScoreComponent(kind: .netProfit, points: profitPoints,
                                         configuredWeight: weights.weight(for: .netProfit), appliedWeight: 0,
                                         note: "\(Fmt.money(metrics.netProfit)) est. net profit"))

        // 4. Destination & repositioning efficiency — only with a reliable destination.
        var destinationPoints: Double?
        var destinationNote = metrics.reposition.description
        if metrics.reposition.reliability.isReliable, let repo = metrics.reposition.miles {
            if repo == 0 {
                destinationPoints = metrics.reposition.endsInPreferredArea ? 100 : 95
            } else {
                let share = metrics.effectiveMiles > 0 ? DecimalMath.double(repo / metrics.effectiveMiles) : 1
                destinationPoints = anchoredPoints(value: -share, minimum: -0.33, target: -0.15)
            }
        } else {
            destinationNote += " (weight redistributed)"
        }
        components.append(ScoreComponent(kind: .destinationEfficiency, points: destinationPoints,
                                         configuredWeight: weights.weight(for: .destinationEfficiency), appliedWeight: 0, note: destinationNote))

        // 5. Restaurant wait and order complexity.
        let wait = DecimalMath.double(metrics.expectedWaitPerPickup)
        var complexityPoints = anchoredPoints(value: offer.isShopping ? 0 : -wait, minimum: -15, target: -5)
        complexityPoints -= Double(offer.effectivePickupCount - 1) * 8
        complexityPoints -= Double(offer.effectiveDropoffCount - 1) * 5
        if offer.isShopping {
            let items = Double(offer.shoppingItemCount ?? settings.shoppingAssumedItems)
            complexityPoints -= 10 + min(items, 40) * 0.5
        }
        complexityPoints = max(0, min(100, complexityPoints))
        var complexityNote = offer.isShopping
            ? "Shopping, \(offer.shoppingItemCount.map { "\($0) items" } ?? "item count unknown")"
            : "~\(Fmt.minutes(metrics.expectedWaitPerPickup)) wait per pickup"
        if offer.isStacked { complexityNote += ", \(offer.effectivePickupCount) pickup(s) / \(offer.effectiveDropoffCount) drop-off(s)" }
        components.append(ScoreComponent(kind: .waitAndComplexity, points: complexityPoints,
                                         configuredWeight: weights.weight(for: .waitAndComplexity), appliedWeight: 0, note: complexityNote))

        // Redistribute unavailable weight proportionally among available components.
        let totalWeight = components.reduce(0) { $0 + $1.configuredWeight }
        let availableWeight = components.filter { $0.points != nil }.reduce(0) { $0 + $1.configuredWeight }
        var weighted = 0.0
        for index in components.indices {
            guard let points = components[index].points, availableWeight > 0 else { continue }
            let applied = components[index].configuredWeight / availableWeight
            components[index].appliedWeight = applied
            weighted += applied * points
        }
        let redistributed = totalWeight > 0 ? (totalWeight - availableWeight) / totalWeight : 0

        // Explicit adjustments.
        var adjustments: [ScoreAdjustment] = []
        if !settings.treatMaximumMilesAsHardLimit, metrics.advertisedMiles > settings.maximumPreferredMiles {
            let excess = DecimalMath.double(metrics.advertisedMiles - settings.maximumPreferredMiles)
            let penalty = min(settings.longDistancePenaltyCap, excess * settings.longDistancePenaltyPerMile)
            if penalty > 0 {
                adjustments.append(ScoreAdjustment(points: -penalty,
                    reason: "\(Fmt.miles(metrics.advertisedMiles)) exceeds your \(Fmt.miles(settings.maximumPreferredMiles)) preferred maximum"))
            }
        }

        let final = weighted + adjustments.reduce(0) { $0 + $1.points }
        let score = Int(max(0, min(100, final)).rounded(.toNearestOrAwayFromZero))
        return ScoreBreakdown(components: components, adjustments: adjustments, score: score, redistributedWeight: redistributed)
    }

    public static func tier(for score: Int, thresholds: ScoreThresholds) -> (Verdict, Tier) {
        let t = thresholds.sanitized
        if score >= t.excellent { return (.accept, .excellent) }
        if score >= t.good { return (.accept, .good) }
        if score >= t.consider { return (.consider, .marginal) }
        return (.decline, .poor)
    }
}
