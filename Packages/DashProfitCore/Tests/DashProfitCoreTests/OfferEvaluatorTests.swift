import XCTest
@testable import DashProfitCore

final class OfferEvaluatorTests: XCTestCase {
    typealias T = TestSupport

    private func evaluate(_ offer: Offer, _ settings: DecisionSettings = .default, restaurants: RestaurantKnowledge = .empty) -> OfferAnalysis {
        OfferEvaluator.evaluate(offer, settings: settings, restaurants: restaurants, now: T.now)
    }

    private var midtownSettings: DecisionSettings {
        T.settings { $0.returnTrip.areas = [DeliveryArea(name: "Midtown", kind: .preferred, keywords: ["midtown"])] }
    }

    // MARK: - Examples from the specification

    func testSpecAcceptExampleProducesExactNotification() {
        let analysis = evaluate(T.offer("9.50", "4.0", minutes: 20, destination: "Midtown"), midtownSettings)
        XCTAssertEqual(analysis.headline, "ACCEPT — Excellent Offer")
        XCTAssertEqual(
            NotificationComposer.body(for: analysis, settings: midtownSettings),
            "$9.50 | 4.0 mi | $2.38/mi\n$28.50/hr estimated gross\n$8.10 estimated net profit"
        )
    }

    func testSpecDeclineExampleProducesExactNotification() {
        let settings = DecisionSettings()
        let analysis = evaluate(T.offer("5.50", "7.0", minutes: 30), settings)
        XCTAssertEqual(analysis.headline, "DECLINE — Low Profitability")
        XCTAssertEqual(analysis.failedRequirements.first, .minimumPayoutPerMile)
        XCTAssertEqual(
            NotificationComposer.body(for: analysis, settings: settings),
            "$5.50 | 7.0 mi | $0.79/mi\nBelow your $1.50/mi minimum requirement."
        )
    }

    // MARK: - Formulas

    func testFormulasMatchSpecification() {
        let settings = T.settings {
            $0.returnTrip.unknownPolicy = .fixedMiles
            $0.returnTrip.unknownFixedMiles = 2
        }
        let analysis = evaluate(T.offer("10.00", "4.0", minutes: 20), settings)
        let m = try! XCTUnwrap(analysis.metrics)
        XCTAssertEqual(m.advertisedPayoutPerMile, dec("2.5"))              // payout / advertised miles
        XCTAssertEqual(m.reposition.miles, 2)
        XCTAssertEqual(m.effectiveMiles, 6)                                 // advertised + return
        XCTAssertEqual(DecimalMath.round(m.effectivePayoutPerMile, scale: 4), dec("1.6667"))
        XCTAssertEqual(m.vehicleCost, dec("2.10"))                          // effective miles × $0.35
        XCTAssertEqual(m.netProfit, dec("7.90"))                            // payout − vehicle cost
        XCTAssertEqual(m.totalMinutes, 25)                                  // 20 offer + 5 repositioning at 24 mph
        XCTAssertEqual(m.grossHourly, 24)                                   // 10 / 25 × 60
        XCTAssertEqual(DecimalMath.round(m.netHourly, scale: 2), dec("18.96")) // 7.90 / 25 × 60
    }

    func testTipsAreNeverAssumed() {
        let analysis = evaluate(T.offer("7.00", "3.0", minutes: 15))
        XCTAssertEqual(analysis.metrics?.payout, dec("7.00"))
        XCTAssertEqual(analysis.metrics?.netProfit, dec("7.00") - (analysis.metrics?.vehicleCost ?? 0))
    }

    // MARK: - Hard requirements

    func testFloatingPointTrapAtThresholdPasses() {
        // 4.05 / 2.7 is 1.4999999999999998 as a Double.
        let analysis = evaluate(T.offer("8.10", "5.4", minutes: 22))
        XCTAssertFalse(analysis.failedRequirements.contains(.minimumPayoutPerMile))
        let trap = evaluate(T.offer("4.05", "2.7", minutes: 12))
        XCTAssertFalse(trap.failedRequirements.contains(.minimumPayoutPerMile))
        XCTAssertEqual(NotificationComposer.keyLine(for: trap.offer, settings: .default), "$4.05 | 2.7 mi | $1.50/mi")
    }

    func testOfferExactlyAtMinimumPerMilePassesRequirement() {
        let atMinimum = evaluate(T.offer("9.00", "6.0", minutes: 26))
        XCTAssertFalse(atMinimum.failedRequirements.contains(.minimumPayoutPerMile))
        let decimalTrap = evaluate(T.offer("4.65", "3.1", minutes: 18))
        XCTAssertFalse(decimalTrap.failedRequirements.contains(.minimumPayoutPerMile), "4.65 / 3.1 is exactly 1.50")
        XCTAssertEqual(decimalTrap.failedRequirements, [.minimumPayout])
    }

    func testOfferJustBelowMinimumPerMileDeclines() {
        let analysis = evaluate(T.offer("8.99", "6.0", minutes: 26, destination: "Midtown"), midtownSettings)
        XCTAssertEqual(analysis.verdict, .decline)
        XCTAssertEqual(analysis.failedRequirements, [.minimumPayoutPerMile])
        XCTAssertTrue(NotificationComposer.keyLine(for: analysis.offer, settings: midtownSettings).hasSuffix("$1.49/mi"))
    }

    func testHighScoreCannotOverrideFailedRequirement() {
        // Very short and quick: every score component is strong, but payout < $5.
        let analysis = evaluate(T.offer("4.99", "0.6", minutes: 8, destination: "Midtown"), midtownSettings)
        XCTAssertEqual(analysis.verdict, .decline)
        XCTAssertEqual(analysis.recommendation?.tier, .failedRequirement)
        XCTAssertGreaterThanOrEqual(analysis.score?.score ?? 0, 60, "Score is high but must not matter")
        XCTAssertFalse(analysis.scoreApplies)
    }

    func testNonPositiveNetProfitDeclines() {
        let settings = T.settings {
            $0.vehicleCostPerMile = 2
            $0.enforceMinimumPayoutPerMile = false
        }
        let analysis = evaluate(T.offer("6.00", "4.0", minutes: 20), settings)
        XCTAssertEqual(analysis.verdict, .decline)
        XCTAssertTrue(analysis.failedRequirements.contains(.positiveNetProfit))
        XCTAssertEqual(analysis.headline, "DECLINE — Not Profitable")
    }

    func testNetProfitExactlyZeroDeclines() {
        let settings = T.settings {
            $0.vehicleCostPerMile = dec("1.50")
            $0.returnTrip.unknownPolicy = .markUnknown
        }
        let analysis = evaluate(T.offer("6.00", "4.0", minutes: 20), settings)
        XCTAssertEqual(analysis.metrics?.netProfit, 0)
        XCTAssertTrue(analysis.failedRequirements.contains(.positiveNetProfit))
    }

    func testRequirementsCanBeDisabled() {
        let settings = T.settings {
            $0.enforceMinimumPayoutPerMile = false
            $0.enforceMinimumPayout = false
        }
        let analysis = evaluate(T.offer("4.00", "7.0", minutes: 30), settings)
        XCTAssertTrue(analysis.failedRequirements.isEmpty)
        XCTAssertEqual(analysis.verdict, .decline, "Still a poor offer by score")
        XCTAssertEqual(analysis.recommendation?.tier, .poor)
    }

    func testConfigurableMinimums() {
        let settings = T.settings { $0.minimumPayoutPerMile = dec("2.00") }
        let analysis = evaluate(T.offer("7.60", "4.0", minutes: 15), settings)
        XCTAssertEqual(analysis.failedRequirements, [.minimumPayoutPerMile])
        XCTAssertEqual(analysis.primaryReason, "Below your $2.00/mi minimum requirement.")
    }

    func testAvoidedRestaurantDeclinesWhenEnabled() {
        let knowledge = RestaurantStatsCalculator.insights(
            waits: [], outcomes: [], ratings: ["chipotle": .avoid], displayNames: ["chipotle": "Chipotle"],
            settings: .default, now: T.now)
        let offer = T.offer("12.00", "3.0", minutes: 15, merchants: ["Chipotle Mexican Grill"])
        let declined = evaluate(offer, restaurants: knowledge)
        XCTAssertEqual(declined.verdict, .decline)
        XCTAssertEqual(declined.failedRequirements, [.avoidedRestaurant])
        XCTAssertEqual(declined.headline, "DECLINE — Avoided Restaurant")

        let allowed = evaluate(offer, T.settings { $0.declineAvoidedRestaurants = false }, restaurants: knowledge)
        XCTAssertFalse(allowed.failedRequirements.contains(.avoidedRestaurant))
    }

    func testMaximumDistanceIsPreferenceByDefaultAndOptionallyHard() {
        let offer = T.offer("30.00", "12.0", minutes: 35)
        let soft = evaluate(offer)
        XCTAssertTrue(soft.failedRequirements.isEmpty)
        XCTAssertEqual(soft.score?.adjustments.first?.points ?? 0, -6, accuracy: 0.001)

        let hard = evaluate(offer, T.settings { $0.treatMaximumMilesAsHardLimit = true })
        XCTAssertEqual(hard.failedRequirements, [.maximumDistance])
        XCTAssertEqual(hard.headline, "DECLINE — Too Far")
    }

    func testHourlyHardLimitIsOptional() {
        let sample = SampleOffers.all.first { $0.id == "high-pay-poor-hourly" }!
        let soft = evaluate(sample.offer, SampleOffers.settings())
        XCTAssertNotEqual(soft.verdict, .accept)
        let hard = evaluate(sample.offer, SampleOffers.settings(base: T.settings { $0.enforceMinimumHourlyAsHardLimit = true }))
        XCTAssertEqual(hard.verdict, .decline)
        XCTAssertEqual(hard.failedRequirements, [.minimumHourly])
    }

    // MARK: - Verification

    func testZeroOrMissingMileageRequestsVerification() {
        for miles in ["0", "0.0"] {
            let analysis = evaluate(T.offer("8.00", miles))
            XCTAssertTrue(analysis.needsVerification, "miles \(miles)")
            XCTAssertNil(analysis.verdict)
            XCTAssertNil(analysis.metrics)
        }
        let missing = evaluate(T.offer("8.00", nil))
        guard case .needsVerification(let fields, _) = missing.outcome else { return XCTFail() }
        XCTAssertEqual(fields, [.miles])
        XCTAssertEqual(missing.headline, "VERIFY — Check Offer Details")
    }

    func testInvalidPayoutRequestsVerification() {
        for payout in ["0", "-3.00", "1500.00"] {
            let analysis = evaluate(T.offer(payout, "3.0"))
            guard case .needsVerification(let fields, _) = analysis.outcome else { return XCTFail("payout \(payout)") }
            XCTAssertEqual(fields, [.payout])
        }
        let both = evaluate(T.offer(nil, nil))
        XCTAssertEqual(both.primaryReason, "Couldn't confidently read the payout and mileage. Tap to verify.")
    }

    func testImplausibleCombinationRequestsVerification() {
        // $50 for 0.5 mi ($100/mi) is almost certainly an OCR error (e.g. a missed decimal point).
        let analysis = evaluate(T.offer("50.00", "0.5"))
        XCTAssertTrue(analysis.needsVerification)
        XCTAssertTrue(analysis.primaryReason.contains("inconsistent"))
        XCTAssertTrue(evaluate(T.offer("9.00", "250")).needsVerification)
    }

    func testUncertainOCRRequestsVerificationInsteadOfGuessing() {
        var offer = T.offer("9.50", "4.0", minutes: 20, source: .shortcut)
        offer.fieldConfidence = FieldConfidence([.payout: 0.95, .miles: 0.5])
        let analysis = evaluate(offer)
        XCTAssertTrue(analysis.needsVerification)
    }

    func testLowConfidenceCapsAccept() {
        var offer = T.offer("12.00", "3.0", source: .shortcut)
        offer.fieldConfidence = FieldConfidence([.payout: 0.62, .miles: 0.62])
        let analysis = evaluate(offer)
        XCTAssertEqual(analysis.confidence.level, .low)
        XCTAssertEqual(analysis.verdict, .consider)
        XCTAssertTrue(analysis.appliedCaps.contains(.lowConfidence))
        XCTAssertGreaterThan(analysis.confidence.scoreUncertainty, 10)

        var certain = offer
        certain.fieldConfidence = .certain
        XCTAssertEqual(evaluate(certain).verdict, .accept)
    }

    // MARK: - Return trips

    func testEffectiveCapWithReliableReturnEstimate() {
        let sample = SampleOffers.all.first { $0.id == "effective-cap" }!
        let analysis = evaluate(sample.offer, SampleOffers.settings())
        XCTAssertGreaterThanOrEqual(analysis.score?.score ?? 0, 60, "Would be ACCEPT by score")
        XCTAssertEqual(analysis.verdict, .consider)
        XCTAssertEqual(analysis.appliedCaps, [.effectivePayoutPerMileBelowMinimum])
        XCTAssertTrue(analysis.metrics!.effectivePayoutPerMile < dec("1.50"))
        XCTAssertTrue(analysis.primaryReason.contains("$1.43/mi"))
    }

    func testAssumedReturnDoesNotCapAccept() {
        // Effective $/mi < $1.50 only because of the generic (low reliability) assumption.
        let analysis = evaluate(T.offer("9.00", "5.0", minutes: 12))
        XCTAssertEqual(analysis.metrics?.reposition.reliability, .low)
        XCTAssertTrue(analysis.metrics!.effectivePayoutPerMile < dec("1.50"))
        XCTAssertEqual(analysis.verdict, .accept)
        XCTAssertTrue(analysis.appliedCaps.isEmpty)
    }

    func testUnknownDestinationPolicies() {
        let longTrip = T.offer("60.00", "40.0", minutes: 70)
        let fraction = evaluate(longTrip)
        XCTAssertEqual(fraction.metrics?.reposition.miles, 8, "25% of 40 mi = 10, capped at 8")
        XCTAssertEqual(fraction.metrics?.reposition.basis, .assumedFractionOfTrip)

        let short = evaluate(T.offer("8.00", "4.0", minutes: 15))
        XCTAssertEqual(short.metrics?.reposition.miles, 1)
        XCTAssertNotEqual(short.metrics?.effectiveMiles, 8, "Never doubles the mileage")

        let fixed = evaluate(T.offer("8.00", "4.0", minutes: 15), T.settings { $0.returnTrip.unknownPolicy = .fixedMiles })
        XCTAssertEqual(fixed.metrics?.reposition.miles, 2)

        let unknown = evaluate(T.offer("8.00", "4.0", minutes: 15), T.settings { $0.returnTrip.unknownPolicy = .markUnknown })
        XCTAssertNil(unknown.metrics?.reposition.miles)
        XCTAssertEqual(unknown.metrics?.effectiveMiles, 4)
        XCTAssertTrue(unknown.confidence.factors.contains("Return trip unknown"))
        XCTAssertLessThan(unknown.confidence.value, short.confidence.value)
    }

    func testMissingDestinationRedistributesWeight() {
        let analysis = evaluate(T.offer("8.00", "4.0", minutes: 15))
        let breakdown = try! XCTUnwrap(analysis.score)
        let destination = breakdown.components.first { $0.kind == .destinationEfficiency }!
        XCTAssertNil(destination.points)
        XCTAssertEqual(destination.appliedWeight, 0)
        XCTAssertEqual(breakdown.redistributedWeight, 0.1, accuracy: 1e-9)
        let applied = breakdown.components.reduce(0) { $0 + $1.appliedWeight }
        XCTAssertEqual(applied, 1, accuracy: 1e-9)
    }

    func testPreferredDestinationScoresWell() {
        let analysis = evaluate(T.offer("8.00", "4.0", minutes: 15, destination: "Deliver to Midtown, Sacramento"), midtownSettings)
        XCTAssertEqual(analysis.metrics?.reposition.miles, 0)
        XCTAssertEqual(analysis.metrics?.reposition.reliability, .medium)
        XCTAssertTrue(analysis.metrics?.reposition.endsInPreferredArea ?? false)
        let destination = analysis.score!.components.first { $0.kind == .destinationEfficiency }!
        XCTAssertEqual(destination.points, 100)
    }

    func testOutlyingDestinationAddsReturnMiles() {
        let sample = SampleOffers.all.first { $0.id == "outlying-destination" }!
        let analysis = evaluate(sample.offer, SampleOffers.settings())
        XCTAssertEqual(analysis.metrics?.reposition.miles, 5)
        XCTAssertTrue(analysis.metrics?.reposition.endsOutsidePreferredZones ?? false)
        XCTAssertEqual(analysis.verdict, .decline)
        XCTAssertTrue(analysis.reasons.contains { $0.message.contains("Elk Grove") })
    }

    func testExplicitAreaIsHighReliability() {
        let area = DeliveryArea(name: "Rancho", kind: .outlying, keywords: [], returnMiles: 4)
        let settings = T.settings { $0.returnTrip.areas = [area] }
        var offer = T.offer("10.00", "4.0", minutes: 15)
        offer.destinationAreaID = area.id
        let analysis = evaluate(offer, settings)
        XCTAssertEqual(analysis.metrics?.reposition.reliability, .high)
        XCTAssertEqual(analysis.metrics?.reposition.miles, 4)
    }

    // MARK: - Time model

    func testOfferTimeIsNotDoubleCounted() {
        let analysis = evaluate(T.offer("9.00", "4.0", minutes: 20), T.settings { $0.returnTrip.unknownPolicy = .markUnknown })
        let time = try! XCTUnwrap(analysis.metrics?.time)
        XCTAssertTrue(time.usedOfferTime)
        XCTAssertEqual(time.components.map(\.kind), [.offerEstimate])
        XCTAssertEqual(time.totalMinutes, 20)
    }

    func testSlowRestaurantAddsOnlyExtraWaitToOfferTime() {
        let samples = (0..<6).map { WaitSample(merchantKey: "slow burger", minutes: 15, date: T.now.addingTimeInterval(Double(-$0) * 3600)) }
        let knowledge = RestaurantStatsCalculator.insights(waits: samples, outcomes: [], ratings: [:], displayNames: [:], settings: .default, now: T.now)
        let analysis = evaluate(T.offer("9.00", "4.0", minutes: 20, merchants: ["Slow Burger"]),
                                T.settings { $0.returnTrip.unknownPolicy = .markUnknown }, restaurants: knowledge)
        let time = try! XCTUnwrap(analysis.metrics?.time)
        let expectedWait = knowledge.insight(for: "Slow Burger")!.expectedWait
        XCTAssertEqual(time.minutes(of: .extraRestaurantWait), expectedWait - 5)
        XCTAssertEqual(time.minutes(of: .offerEstimate), 20)
        XCTAssertEqual(time.minutes(of: .restaurantWait), 0, "Offer time already includes the normal wait")
    }

    func testTimeBuiltFromPartsWithoutOfferTime() {
        let analysis = evaluate(T.offer("9.00", "4.0"), T.settings { $0.returnTrip.unknownPolicy = .markUnknown })
        let time = try! XCTUnwrap(analysis.metrics?.time)
        XCTAssertFalse(time.usedOfferTime)
        XCTAssertEqual(time.minutes(of: .driving), 10)       // 4 mi at 24 mph
        XCTAssertEqual(time.minutes(of: .pickupOverhead), 4)
        XCTAssertEqual(time.minutes(of: .restaurantWait), 5)
        XCTAssertEqual(time.minutes(of: .dropoff), 3)
        XCTAssertEqual(time.totalMinutes, 22)
        XCTAssertTrue(analysis.confidence.factors.contains("Delivery time estimated from distance"))
    }

    func testImplausibleOfferTimeIsIgnored() {
        // 2 minutes for 10 miles cannot be right (OCR misread); fall back to the model.
        let analysis = evaluate(T.offer("25.00", "10.0", minutes: 2))
        XCTAssertFalse(analysis.metrics!.time.usedOfferTime)
        XCTAssertGreaterThan(analysis.metrics!.totalMinutes, 25)
    }

    func testRepositioningTimeIsIncluded() {
        let analysis = evaluate(T.offer("10.00", "4.0", minutes: 20), T.settings {
            $0.returnTrip.unknownPolicy = .fixedMiles
            $0.returnTrip.unknownFixedMiles = 3
        })
        XCTAssertEqual(analysis.metrics?.time.minutes(of: .repositioning), dec("7.5"))
    }

    // MARK: - Special orders

    func testStackedOrderEvaluatesCombinedJob() {
        let offer = T.offer("18.00", "8.0", merchants: ["A Place", "B Place"]) {
            $0.pickupCount = 2
            $0.dropoffCount = 3
        }
        let analysis = evaluate(offer, T.settings { $0.returnTrip.unknownPolicy = .markUnknown })
        let time = try! XCTUnwrap(analysis.metrics?.time)
        XCTAssertEqual(time.minutes(of: .pickupOverhead), 8)
        XCTAssertEqual(time.minutes(of: .restaurantWait), 10)
        XCTAssertEqual(time.minutes(of: .dropoff), 9)
        XCTAssertEqual(time.minutes(of: .driving), 20)
        XCTAssertEqual(analysis.metrics?.payout, 18, "Whole guaranteed payout")
        let complexity = analysis.score!.components.first { $0.kind == .waitAndComplexity }!
        XCTAssertEqual(complexity.points ?? 0, 70 - 8 - 10, accuracy: 0.001)
        XCTAssertTrue(analysis.reasons.contains { $0.message.hasPrefix("Stacked:") })
    }

    func testShoppingOrderUsesShoppingTime() {
        let offer = T.offer("16.00", "5.0", merchants: ["Safeway"]) {
            $0.isShopping = true
            $0.shoppingItemCount = 20
        }
        let analysis = evaluate(offer, T.settings { $0.returnTrip.unknownPolicy = .markUnknown })
        let time = try! XCTUnwrap(analysis.metrics?.time)
        XCTAssertEqual(time.minutes(of: .shopping), 36)       // 6 + 20 × 1.5
        XCTAssertEqual(time.minutes(of: .checkout), 5)
        XCTAssertEqual(time.minutes(of: .restaurantWait), 0)
        XCTAssertEqual(time.reliability, .medium)

        var unknownItems = offer
        unknownItems.shoppingItemCount = nil
        let assumed = evaluate(unknownItems)
        XCTAssertEqual(assumed.metrics?.time.minutes(of: .shopping), dec("28.5")) // 6 + 15 × 1.5
        XCTAssertEqual(assumed.metrics?.time.reliability, .low)
        XCTAssertTrue(assumed.confidence.factors.contains("Shopping item count unknown"))
    }

    func testHighPayoutWithPoorHourlyIsNeverAccept() {
        let sample = SampleOffers.all.first { $0.id == "high-pay-poor-hourly" }!
        let analysis = evaluate(sample.offer, SampleOffers.settings())
        XCTAssertGreaterThan(analysis.metrics!.advertisedPayoutPerMile, dec("2.00"))
        XCTAssertLessThan(analysis.metrics!.grossHourly, dec("12"))
        XCTAssertNotEqual(analysis.verdict, .accept)
    }

    func testAddOnUsesIncrementalValuesAndDoesNotGuessReturn() {
        let offer = T.offer("5.75", "1.3", minutes: 10) { $0.isAddOn = true }
        let analysis = evaluate(offer)
        XCTAssertNil(analysis.metrics?.reposition.miles)
        XCTAssertEqual(analysis.metrics?.reposition.basis, .unknown)
        XCTAssertEqual(analysis.metrics?.advertisedPayoutPerMile.description.prefix(4), "4.42")
        XCTAssertTrue(analysis.reasons.contains { $0.message.hasPrefix("Add-on") })
    }

    func testVeryShortDelivery() {
        let analysis = evaluate(T.offer("5.25", "0.3", minutes: 7))
        XCTAssertEqual(analysis.verdict, .accept)
        XCTAssertGreaterThan(analysis.metrics!.advertisedPayoutPerMile, 17)
    }

    func testExtremelyLongDelivery() {
        let analysis = evaluate(T.offer("95.00", "60.0", minutes: 100))
        XCTAssertNotNil(analysis.verdict)
        XCTAssertEqual(analysis.score?.adjustments.first?.points ?? 0, -20, accuracy: 0.001, "Penalty capped")
        XCTAssertEqual(analysis.metrics?.reposition.miles, 8)
        XCTAssertNotEqual(analysis.verdict, .accept)
    }

    func testCustomThresholds() {
        let settings = SampleOffers.settings(base: T.settings { $0.thresholds = ScoreThresholds(excellent: 95, good: 85, consider: 50) })
        let sample = SampleOffers.all.first { $0.id == "excellent-short" }!
        let analysis = evaluate(sample.offer, settings)
        XCTAssertEqual(analysis.headline, "ACCEPT — Good Offer")
    }

    func testThresholdsAreSanitized() {
        let messy = ScoreThresholds(excellent: 10, good: 200, consider: -5).sanitized
        XCTAssertLessThan(messy.consider, messy.good)
        XCTAssertLessThan(messy.good, messy.excellent)
        XCTAssertLessThanOrEqual(messy.excellent, 100)
    }

    func testEvaluationIsDeterministic() {
        let offer = T.offer("11.25", "3.5", minutes: 18)
        let id = UUID()
        let a = OfferEvaluator.evaluate(offer, now: T.now, id: id)
        let b = OfferEvaluator.evaluate(offer, now: T.now, id: id)
        XCTAssertEqual(a, b)
    }

    func testEverySampleOfferMatchesItsExpectedRecommendation() {
        let settings = SampleOffers.settings()
        for sample in SampleOffers.all {
            let analysis = evaluate(sample.offer, settings)
            XCTAssertEqual(analysis.verdict, sample.expectedVerdict, "\(sample.id): \(analysis.headline) — \(analysis.primaryReason)")
            if sample.expectedVerdict == nil { XCTAssertTrue(analysis.needsVerification, sample.id) }
            XCTAssertFalse(analysis.primaryReason.isEmpty, sample.id)
        }
    }

    func testScoreAnchors() {
        XCTAssertEqual(ScoringEngine.anchoredPoints(value: 1.5, minimum: 1.5, target: 2.0), 40, accuracy: 1e-9)
        XCTAssertEqual(ScoringEngine.anchoredPoints(value: 2.0, minimum: 1.5, target: 2.0), 70, accuracy: 1e-9)
        XCTAssertEqual(ScoringEngine.anchoredPoints(value: 10, minimum: 1.5, target: 2.0), 100)
        XCTAssertEqual(ScoringEngine.anchoredPoints(value: -5, minimum: 1.5, target: 2.0), 0)
        // Degenerate anchors do not divide by zero.
        XCTAssertEqual(ScoringEngine.anchoredPoints(value: 2, minimum: 2, target: 2), 40, accuracy: 1e-9)
    }

    func testOfferMeetingExactlyAllTargetsScoresGood() {
        // $2.00/mi, 0 return (preferred area), gross $22/hr → every component at its target.
        let settings = midtownSettings
        let analysis = evaluate(T.offer("11.00", "5.5", minutes: 30, destination: "Midtown"), settings)
        XCTAssertEqual(analysis.headline, "ACCEPT — Good Offer")
    }
}
