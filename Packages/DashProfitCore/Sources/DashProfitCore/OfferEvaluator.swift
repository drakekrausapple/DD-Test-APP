import Foundation

/// The deterministic decision engine.
///
/// 1. If essential data (payout, mileage) is missing or uncertain → VERIFY, no recommendation.
/// 2. Compute known and estimated metrics.
/// 3. Hard requirements: any failure → DECLINE. The score can never override this.
/// 4. Weighted 0–100 score → ACCEPT (≥ 60) / CONSIDER (≥ 40) / DECLINE.
/// 5. Caps that prevent ACCEPT: effective $/mi below the minimum with a reliable return
///    estimate, gross hourly below the minimum, or low overall confidence.
public enum OfferEvaluator {
    /// Minimum per-field confidence for payout and mileage before a recommendation is made.
    public static let essentialConfidenceThreshold = 0.6
    public static let maximumPlausiblePayout: Decimal = 1000
    public static let maximumPlausibleMiles: Decimal = 200
    public static let maximumPlausiblePayoutPerMile: Decimal = 40

    public static func evaluate(
        _ offer: Offer,
        settings: DecisionSettings = .default,
        restaurants: RestaurantKnowledge = .empty,
        now: Date = Date(),
        id: UUID = UUID()
    ) -> OfferAnalysis {
        let fingerprint = OfferFingerprint.make(offer)

        // 1. Essential data validation.
        if let problem = verificationProblem(offer) {
            return OfferAnalysis(
                id: id, offer: offer,
                outcome: .needsVerification(missing: problem.fields, message: problem.message),
                metrics: nil, score: nil,
                confidence: Confidence(value: 0, factors: [problem.message]),
                reasons: [Reason(.caution, problem.message, priority: 100)],
                failedRequirements: [], appliedCaps: [], evaluatedAt: now, fingerprint: fingerprint
            )
        }
        let payout = offer.payout!
        let miles = offer.miles!

        // 2. Metrics.
        let reposition = RepositionEstimator.estimate(offer: offer, advertisedMiles: miles, settings: settings.returnTrip)
        let effectiveMiles = miles + (reposition.miles ?? 0)
        let vehicleCost = effectiveMiles * max(0, settings.vehicleCostPerMile)
        let netProfit = payout - vehicleCost
        let waits = TimeEstimator.waits(offer: offer, settings: settings, restaurants: restaurants)
        let time = TimeEstimator.estimate(offer: offer, miles: miles, repositionMiles: reposition.miles, waits: waits, settings: settings)
        let totalMinutes = max(time.totalMinutes, 1)
        let averageWait = waits.perPickup.isEmpty ? 0 : waits.perPickup.reduce(0, +) / Decimal(waits.perPickup.count)

        let metrics = OfferMetrics(
            payout: payout,
            advertisedMiles: miles,
            advertisedPayoutPerMile: payout / miles,
            reposition: reposition,
            effectiveMiles: effectiveMiles,
            effectivePayoutPerMile: payout / effectiveMiles,
            vehicleCost: vehicleCost,
            netProfit: netProfit,
            time: time,
            grossHourly: payout * 60 / totalMinutes,
            netHourly: netProfit * 60 / totalMinutes,
            expectedWaitPerPickup: averageWait
        )

        // 3. Confidence.
        let confidence = confidenceFor(offer: offer, time: time, reposition: reposition, waits: waits)

        // 4. Hard requirements.
        var failures: [HardRequirement] = []
        var reasons: [Reason] = []
        let perMileThresholds = [settings.minimumPayoutPerMile]
        if settings.enforceMinimumPayoutPerMile && metrics.advertisedPayoutPerMile < settings.minimumPayoutPerMile {
            failures.append(.minimumPayoutPerMile)
            reasons.append(Reason(.negative, "Below your \(Fmt.rate(settings.minimumPayoutPerMile, unit: "mi")) minimum requirement.", priority: 100))
        }
        if settings.enforceMinimumPayout && payout < settings.minimumPayout {
            failures.append(.minimumPayout)
            reasons.append(Reason(.negative, "Payout is below your \(Fmt.money(settings.minimumPayout)) minimum.", priority: 99))
        }
        if settings.declineNonPositiveNetProfit && netProfit <= 0 {
            failures.append(.positiveNetProfit)
            reasons.append(Reason(.negative, "Estimated vehicle costs (\(Fmt.money(vehicleCost))) wipe out the payout.", priority: 98))
        }
        if settings.declineAvoidedRestaurants, let avoided = waits.avoidedMerchants.first {
            failures.append(.avoidedRestaurant)
            reasons.append(Reason(.negative, "You marked \(avoided) as Avoid.", priority: 97))
        }
        if settings.enforceMinimumHourlyAsHardLimit && metrics.grossHourly < settings.minimumGrossHourly {
            failures.append(.minimumHourly)
            reasons.append(Reason(.negative, "Est. \(Fmt.rate(metrics.grossHourly, unit: "hr", thresholds: [settings.minimumGrossHourly])) gross is below your \(Fmt.rate(settings.minimumGrossHourly, unit: "hr")) minimum.", priority: 95))
        }
        if settings.treatMaximumMilesAsHardLimit && miles > settings.maximumPreferredMiles {
            failures.append(.maximumDistance)
            reasons.append(Reason(.negative, "\(Fmt.miles(miles)) exceeds your \(Fmt.miles(settings.maximumPreferredMiles)) limit.", priority: 96))
        }

        // 5. Score (always computed for transparency; it only decides when no requirement failed).
        let breakdown = ScoringEngine.score(offer: offer, metrics: metrics, settings: settings)
        var caps: [AcceptCap] = []
        let recommendation: Recommendation

        if let firstFailure = failures.first {
            let override: String?
            switch firstFailure {
            case .avoidedRestaurant: override = "Avoided Restaurant"
            case .maximumDistance: override = "Too Far"
            case .minimumHourly: override = "Low Hourly"
            case .positiveNetProfit: override = "Not Profitable"
            case .minimumPayoutPerMile, .minimumPayout: override = nil
            }
            recommendation = Recommendation(verdict: .decline, tier: .failedRequirement, titleOverride: override)
        } else {
            var (verdict, tier) = ScoringEngine.tier(for: breakdown.score, thresholds: settings.thresholds)

            // Caps only matter (and are only reported) when they stop an ACCEPT.
            if verdict == .accept {
                if reposition.reliability.isReliable && metrics.effectivePayoutPerMile < settings.minimumPayoutPerMile {
                    caps.append(.effectivePayoutPerMileBelowMinimum)
                    let returnText = reposition.miles.map { " after the estimated \(Fmt.miles($0)) return" } ?? ""
                    reasons.append(Reason(.caution, "Only \(Fmt.rate(metrics.effectivePayoutPerMile, unit: "mi", thresholds: perMileThresholds))\(returnText) — below your \(Fmt.rate(settings.minimumPayoutPerMile, unit: "mi")) minimum.", priority: 90))
                }
                if settings.capAcceptBelowMinimumHourly && time.reliability != .low && metrics.grossHourly < settings.minimumGrossHourly {
                    caps.append(.hourlyBelowMinimum)
                    reasons.append(Reason(.caution, "Est. \(Fmt.rate(metrics.grossHourly, unit: "hr", thresholds: [settings.minimumGrossHourly])) gross is below your \(Fmt.rate(settings.minimumGrossHourly, unit: "hr")) minimum.", priority: 89))
                }
                if confidence.level == .low {
                    caps.append(.lowConfidence)
                    reasons.append(Reason(.caution, "Low confidence — verify the details before accepting.", priority: 88))
                }
                if !caps.isEmpty {
                    verdict = .consider
                    tier = .marginal
                }
            }
            recommendation = Recommendation(verdict: verdict, tier: tier)
            reasons.append(contentsOf: scoreReasons(verdict: verdict, offer: offer, metrics: metrics, breakdown: breakdown, settings: settings))
        }

        reasons.append(contentsOf: contextReasons(offer: offer, metrics: metrics, breakdown: breakdown))
        let sorted = reasons.enumerated().sorted {
            $0.element.priority != $1.element.priority ? $0.element.priority > $1.element.priority : $0.offset < $1.offset
        }.map(\.element)
        var seen = Set<String>()
        let uniqueReasons = sorted.filter { seen.insert($0.message).inserted }

        return OfferAnalysis(
            id: id, offer: offer, outcome: .recommendation(recommendation), metrics: metrics, score: breakdown,
            confidence: confidence, reasons: uniqueReasons, failedRequirements: failures, appliedCaps: caps,
            evaluatedAt: now, fingerprint: fingerprint
        )
    }

    // MARK: - Verification

    struct VerificationProblem {
        var fields: [OfferField]
        var message: String
    }

    static func verificationProblem(_ offer: Offer) -> VerificationProblem? {
        var missing: [OfferField] = []
        let payoutOK: Bool = {
            guard let payout = offer.payout, payout > 0, payout <= maximumPlausiblePayout else { return false }
            return offer.fieldConfidence[.payout] >= essentialConfidenceThreshold
        }()
        let milesOK: Bool = {
            guard let miles = offer.miles, miles > 0, miles <= maximumPlausibleMiles else { return false }
            return offer.fieldConfidence[.miles] >= essentialConfidenceThreshold
        }()
        if !payoutOK { missing.append(.payout) }
        if !milesOK { missing.append(.miles) }
        if !missing.isEmpty {
            let names = missing.map(\.displayName).joined(separator: " and ")
            return VerificationProblem(fields: missing, message: "Couldn't confidently read the \(names). Tap to verify.")
        }
        if let payout = offer.payout, let miles = offer.miles, payout / miles > maximumPlausiblePayoutPerMile {
            return VerificationProblem(fields: [.payout, .miles], message: "Payout and mileage look inconsistent. Tap to verify.")
        }
        return nil
    }

    // MARK: - Confidence

    static func confidenceFor(offer: Offer, time: TimeEstimate, reposition: RepositionEstimate, waits: TimeEstimator.WaitInfo) -> Confidence {
        var value = 1.0
        var factors: [String] = []
        if offer.source.isOCR {
            let ocr = min(offer.fieldConfidence[.payout], offer.fieldConfidence[.miles])
            if ocr < 0.95 {
                value -= (0.95 - ocr)
                factors.append("Text recognition certainty \(Fmt.percent(ocr))")
            }
        }
        if !time.usedOfferTime {
            value -= 0.10
            factors.append("Delivery time estimated from distance")
        }
        switch reposition.reliability {
        case .none:
            value -= 0.15
            factors.append("Return trip unknown")
        case .low:
            value -= 0.10
            factors.append("Return trip assumed (destination unknown)")
        case .medium, .high:
            break
        }
        if waits.usedDefaults && !offer.isShopping {
            value -= 0.05
            factors.append("Default restaurant wait used")
        }
        if offer.isShopping && offer.shoppingItemCount == nil {
            value -= 0.10
            factors.append("Shopping item count unknown")
        }
        if offer.isAddOn {
            value -= 0.05
            factors.append("Add-on: combined route not fully known")
        }
        return Confidence(value: value, factors: factors)
    }

    // MARK: - Reasons

    static func scoreReasons(verdict: Verdict, offer: Offer, metrics: OfferMetrics, breakdown: ScoreBreakdown, settings: DecisionSettings) -> [Reason] {
        var reasons: [Reason] = []
        let available = breakdown.components.filter { $0.points != nil && $0.appliedWeight > 0 }
        switch verdict {
        case .accept:
            let perMile = Fmt.rate(metrics.advertisedPayoutPerMile, unit: "mi", thresholds: [settings.minimumPayoutPerMile])
            let hourly = Fmt.rate(metrics.grossHourly, unit: "hr", thresholds: [settings.minimumGrossHourly])
            reasons.append(Reason(.positive, "Strong \(perMile) with ~\(hourly) estimated gross.", priority: 70))
        case .consider, .decline:
            if let weakest = available.min(by: { ($0.points ?? 0) < ($1.points ?? 0) }), (weakest.points ?? 100) < 55 {
                reasons.append(Reason(.negative, weaknessMessage(weakest.kind, offer: offer, metrics: metrics, settings: settings), priority: 70))
            } else {
                reasons.append(Reason(.caution, "Meets your minimums but not your targets.", priority: 60))
            }
        }
        // Secondary strengths/weaknesses.
        for component in available where component.kind != .effectivePayoutPerMile {
            guard let points = component.points else { continue }
            if points >= 85 && verdict != .accept {
                reasons.append(Reason(.positive, strengthMessage(component.kind, metrics: metrics), priority: 40))
            } else if points < 35 && verdict == .accept {
                reasons.append(Reason(.caution, weaknessMessage(component.kind, offer: offer, metrics: metrics, settings: settings), priority: 45))
            }
        }
        return reasons
    }

    static func weaknessMessage(_ kind: ScoreComponent.Kind, offer: Offer, metrics: OfferMetrics, settings: DecisionSettings) -> String {
        switch kind {
        case .effectivePayoutPerMile:
            let rate = Fmt.rate(metrics.effectivePayoutPerMile, unit: "mi", thresholds: [settings.minimumPayoutPerMile])
            if let repo = metrics.reposition.miles, repo > 0 {
                return "Only \(rate) including the estimated \(Fmt.miles(repo)) return."
            }
            return "Only \(rate) — close to your \(Fmt.rate(settings.minimumPayoutPerMile, unit: "mi")) minimum."
        case .netHourly:
            return "Estimated net is only \(Fmt.rate(metrics.netHourly, unit: "hr")) for ~\(Fmt.minutes(metrics.totalMinutes))."
        case .netProfit:
            return "Small estimated net profit (\(Fmt.money(metrics.netProfit)))."
        case .destinationEfficiency:
            let returnText = metrics.reposition.miles.map { " (~\(Fmt.miles($0)) return)" } ?? ""
            return metrics.reposition.description + returnText + "."
        case .waitAndComplexity:
            if offer.isShopping { return "Shopping order adds significant time." }
            if offer.isStacked { return "Multiple stops add time and risk." }
            return "Long expected restaurant wait (~\(Fmt.minutes(metrics.expectedWaitPerPickup)))."
        }
    }

    static func strengthMessage(_ kind: ScoreComponent.Kind, metrics: OfferMetrics) -> String {
        switch kind {
        case .effectivePayoutPerMile: return "Good \(Fmt.rate(metrics.effectivePayoutPerMile, unit: "mi")) effective."
        case .netHourly: return "Good estimated net hourly (\(Fmt.rate(metrics.netHourly, unit: "hr")))."
        case .netProfit: return "Solid estimated net profit (\(Fmt.money(metrics.netProfit)))."
        case .destinationEfficiency: return metrics.reposition.description + "."
        case .waitAndComplexity: return "Quick, simple pickup."
        }
    }

    static func contextReasons(offer: Offer, metrics: OfferMetrics, breakdown: ScoreBreakdown) -> [Reason] {
        var reasons: [Reason] = []
        for adjustment in breakdown.adjustments {
            reasons.append(Reason(.caution, adjustment.reason + ".", priority: 50))
        }
        if metrics.reposition.endsOutsidePreferredZones, !reasons.contains(where: { $0.message.hasPrefix(metrics.reposition.description) }) {
            let returnText = metrics.reposition.miles.map { " (~\(Fmt.miles($0)) return)" } ?? ""
            reasons.append(Reason(.caution, metrics.reposition.description + returnText + ".", priority: 48))
        } else if metrics.reposition.endsInPreferredArea {
            reasons.append(Reason(.positive, metrics.reposition.description + ".", priority: 30))
        }
        if offer.isAddOn {
            reasons.append(Reason(.info, "Add-on: evaluated on the added pay and added miles.", priority: 20))
        }
        if offer.isStacked {
            reasons.append(Reason(.info, "Stacked: \(offer.effectivePickupCount) pickup(s), \(offer.effectiveDropoffCount) drop-off(s) evaluated together.", priority: 15))
        }
        if offer.isShopping {
            reasons.append(Reason(.info, "Shop & deliver: shopping and checkout time included.", priority: 15))
        }
        return reasons
    }
}
