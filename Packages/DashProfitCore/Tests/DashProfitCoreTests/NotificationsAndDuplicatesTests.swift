import XCTest
@testable import DashProfitCore

final class DuplicateDetectionTests: XCTestCase {
    typealias T = TestSupport

    func testSameOfferHasSameFingerprintDespiteConfidenceAndSource() {
        var a = T.offer("9.50", "4.0", merchants: ["Chipotle #12"], source: .shortcut)
        a.fieldConfidence = FieldConfidence([.payout: 0.9, .miles: 0.8])
        var b = T.offer("9.5", "4.00", merchants: ["CHIPOTLE"], source: .liveScan)
        b.fieldConfidence = .certain
        XCTAssertEqual(OfferFingerprint.make(a), OfferFingerprint.make(b))
    }

    func testDifferentOffersHaveDifferentFingerprints() {
        let base = OfferFingerprint.make(T.offer("9.50", "4.0"))
        XCTAssertNotEqual(base, OfferFingerprint.make(T.offer("9.75", "4.0")))
        XCTAssertNotEqual(base, OfferFingerprint.make(T.offer("9.50", "4.1")))
        XCTAssertNotEqual(base, OfferFingerprint.make(T.offer("9.50", "4.0", merchants: ["Other"])))
        XCTAssertNotEqual(base, OfferFingerprint.make(T.offer("9.50", "4.0") { $0.dropoffCount = 2 }))
    }

    func testDuplicateWindow() {
        var detector = DuplicateDetector()
        let fp = "p950|m4.0"
        XCTAssertNil(detector.duplicate(of: fp, now: T.now, window: 180))
        let id = UUID()
        detector.register(fp, analysisID: id, now: T.now)
        XCTAssertEqual(detector.duplicate(of: fp, now: T.now.addingTimeInterval(30), window: 180)?.analysisID, id)
        XCTAssertNil(detector.duplicate(of: fp, now: T.now.addingTimeInterval(181), window: 180))
        XCTAssertNil(detector.duplicate(of: "other", now: T.now.addingTimeInterval(30), window: 180))
    }

    func testDetectorIsBoundedAndPrunes() {
        var detector = DuplicateDetector()
        for i in 0..<120 { detector.register("fp\(i)", analysisID: nil, now: T.now.addingTimeInterval(Double(i))) }
        XCTAssertEqual(detector.entries.count, detector.maximumEntries)
        detector.prune(now: T.now.addingTimeInterval(1000), window: 900)
        XCTAssertTrue(detector.entries.allSatisfy { T.now.addingTimeInterval(1000).timeIntervalSince($0.date) <= 900 })
    }

    func testDetectorSurvivesPersistence() throws {
        var detector = DuplicateDetector()
        detector.register("abc", analysisID: UUID(), now: T.now)
        let data = try JSONEncoder().encode(detector)
        let restored = try JSONDecoder().decode(DuplicateDetector.self, from: data)
        XCTAssertNotNil(restored.duplicate(of: "abc", now: T.now.addingTimeInterval(10), window: 60))
    }
}

final class NotificationPlanningTests: XCTestCase {
    typealias T = TestSupport
    let settings = DecisionSettings()

    private var acceptAnalysis: OfferAnalysis {
        OfferEvaluator.evaluate(T.offer("12.00", "3.0", minutes: 15), now: T.now)
    }

    func testDeliversWhenAuthorized() {
        for status in [NotificationAuthorization.authorized, .provisional, .ephemeral] {
            let decision = NotificationComposer.decide(analysis: acceptAnalysis, isDuplicate: false, authorization: status,
                                                       preferences: NotificationPreferences(), settings: settings)
            guard case .deliver(let payload) = decision else { return XCTFail("\(status)") }
            XCTAssertEqual(payload.category, .offer)
            XCTAssertEqual(payload.title, "ACCEPT — Excellent Offer")
            XCTAssertEqual(payload.threadIdentifier, NotificationComposer.threadIdentifier)
            XCTAssertFalse(decision.needsFallback)
        }
    }

    func testPermissionDeniedRequiresFallback() {
        let decision = NotificationComposer.decide(analysis: acceptAnalysis, isDuplicate: false, authorization: .denied,
                                                   preferences: NotificationPreferences(), settings: settings)
        XCTAssertEqual(decision, .permissionDenied)
        XCTAssertTrue(decision.needsFallback)
    }

    func testPermissionNotDeterminedRequiresFallback() {
        let decision = NotificationComposer.decide(analysis: acceptAnalysis, isDuplicate: false, authorization: .notDetermined,
                                                   preferences: NotificationPreferences(), settings: settings)
        XCTAssertEqual(decision, .permissionNotDetermined)
        XCTAssertTrue(decision.needsFallback)
    }

    func testDuplicatesAreSuppressedWithoutFallback() {
        let decision = NotificationComposer.decide(analysis: acceptAnalysis, isDuplicate: true, authorization: .authorized,
                                                   preferences: NotificationPreferences(), settings: settings)
        XCTAssertEqual(decision, .suppressedDuplicate)
        XCTAssertFalse(decision.needsFallback)
    }

    func testUserPreferences() {
        var preferences = NotificationPreferences()
        preferences.enabled = false
        XCTAssertEqual(NotificationComposer.decide(analysis: acceptAnalysis, isDuplicate: false, authorization: .authorized,
                                                   preferences: preferences, settings: settings), .disabledByUser)
        preferences = NotificationPreferences()
        preferences.notifyOnDecline = false
        let decline = OfferEvaluator.evaluate(T.offer("5.50", "7.0"), now: T.now)
        XCTAssertEqual(NotificationComposer.decide(analysis: decline, isDuplicate: false, authorization: .authorized,
                                                   preferences: preferences, settings: settings), .filteredByPreference)
    }

    func testVerificationNotificationUsesVerifyCategory() {
        let analysis = OfferEvaluator.evaluate(T.offer("8.25", nil), now: T.now)
        let payload = NotificationComposer.payload(for: analysis, settings: settings, preferences: NotificationPreferences())
        XCTAssertEqual(payload.category, .verify)
        XCTAssertEqual(payload.title, "VERIFY — Check Offer Details")
        XCTAssertEqual(payload.body, "$8.25 | ? mi\nCouldn't confidently read the mileage. Tap to verify.")
    }

    func testTimeSensitiveOnlyForAccept() {
        var preferences = NotificationPreferences()
        preferences.timeSensitive = true
        XCTAssertTrue(NotificationComposer.payload(for: acceptAnalysis, settings: settings, preferences: preferences).timeSensitive)
        let decline = OfferEvaluator.evaluate(T.offer("5.50", "7.0"), now: T.now)
        XCTAssertFalse(NotificationComposer.payload(for: decline, settings: settings, preferences: preferences).timeSensitive)
    }

    func testEveryRecommendationIncludesAReason() {
        for sample in SampleOffers.all {
            let analysis = OfferEvaluator.evaluate(sample.offer, settings: SampleOffers.settings(), now: T.now)
            let body = NotificationComposer.body(for: analysis, settings: settings)
            let lines = body.split(separator: "\n")
            XCTAssertGreaterThanOrEqual(lines.count, 2, sample.id)
            XCTAssertLessThanOrEqual(lines.count, 5, "\(sample.id) notification must stay glanceable")
        }
    }

    func testConsiderBodyShowsReasonAndEstimates() {
        let sample = SampleOffers.all.first { $0.id == "effective-cap" }!
        let analysis = OfferEvaluator.evaluate(sample.offer, settings: SampleOffers.settings(), now: T.now)
        let body = NotificationComposer.body(for: analysis, settings: settings)
        XCTAssertTrue(body.hasPrefix("$10.00 | 4.0 mi | $2.50/mi\nOnly $1.43/mi after the estimated 3.0 mi return"))
        XCTAssertTrue(body.contains("est. gross"))
    }

    func testSpokenSummaryAvoidsSymbols() {
        let spoken = NotificationComposer.spokenSummary(for: acceptAnalysis, settings: settings)
        XCTAssertTrue(spoken.hasPrefix("Accept. Excellent Offer."))
        XCTAssertFalse(spoken.contains("$"))
        XCTAssertFalse(spoken.contains("/"))
        let verify = NotificationComposer.spokenSummary(for: OfferEvaluator.evaluate(T.offer(nil, "3.0")), settings: settings)
        XCTAssertTrue(verify.hasPrefix("Please verify the offer."))
    }

    func testShortSummary() {
        let summary = NotificationComposer.shortSummary(for: acceptAnalysis, settings: settings)
        XCTAssertTrue(summary.hasPrefix("ACCEPT — Excellent Offer: $12.00 | 3.0 mi | $4.00/mi | ~$"))
    }
}

final class StatisticsTests: XCTestCase {
    typealias T = TestSupport

    func testAnalyzedOffersAreSeparateFromActualEarnings() {
        let offers = [
            OfferSummary(date: T.now, verdict: .accept, payout: dec("10"), miles: dec("4"), userDecision: .accepted),
            OfferSummary(date: T.now, verdict: .decline, payout: dec("5"), miles: dec("6"), userDecision: .declined),
            OfferSummary(date: T.now, verdict: .consider, payout: dec("8"), miles: dec("4"), userDecision: nil),
            OfferSummary(date: T.now, verdict: nil, payout: nil, miles: nil, userDecision: nil),
        ]
        let deliveries = [DeliverySummary(date: T.now, actualPay: dec("10.50"), actualMinutes: 30, actualMiles: 5)]
        let report = StatisticsCalculator.report(offers: offers, deliveries: deliveries, vehicleCostPerMile: dec("0.35"))

        XCTAssertEqual(report.offers.analyzed, 4)
        XCTAssertEqual(report.offers.accept, 1)
        XCTAssertEqual(report.offers.consider, 1)
        XCTAssertEqual(report.offers.decline, 1)
        XCTAssertEqual(report.offers.needsVerification, 1)
        XCTAssertEqual(report.offers.averagePayoutPerMile, dec("1.64"))   // $23 / 14 mi
        XCTAssertEqual(report.offers.agreementRate, 1)

        // Actual earnings come only from recorded deliveries (not offer totals).
        XCTAssertEqual(report.earnings.completedDeliveries, 1)
        XCTAssertEqual(report.earnings.totalPay, dec("10.50"))
        XCTAssertEqual(report.earnings.hourly, 21)
        XCTAssertEqual(report.earnings.estimatedVehicleExpenses, dec("1.75"))
        XCTAssertEqual(report.earnings.estimatedNet, dec("8.75"))
        XCTAssertEqual(report.earnings.payPerMile, dec("2.10"))
    }

    func testEmptyStatistics() {
        let report = StatisticsCalculator.report(offers: [], deliveries: [], vehicleCostPerMile: dec("0.35"))
        XCTAssertEqual(report.offers.analyzed, 0)
        XCTAssertNil(report.offers.averagePayoutPerMile)
        XCTAssertNil(report.earnings.hourly)
        XCTAssertEqual(report.earnings.totalPay, 0)
    }

    func testSinceFilter() {
        let old = OfferSummary(date: T.now.addingTimeInterval(-86_400 * 10), verdict: .accept, payout: 10, miles: 4, userDecision: nil)
        let recent = OfferSummary(date: T.now, verdict: .decline, payout: 5, miles: 6, userDecision: nil)
        let report = StatisticsCalculator.report(offers: [old, recent], deliveries: [], vehicleCostPerMile: 0, since: T.now.addingTimeInterval(-86_400))
        XCTAssertEqual(report.offers.analyzed, 1)
        XCTAssertEqual(report.offers.decline, 1)
    }
}

final class PersistenceFormatTests: XCTestCase {
    typealias T = TestSupport

    func testSettingsRoundTripKeepsExactDecimals() throws {
        var settings = DecisionSettings()
        settings.vehicleCostPerMile = dec("0.35")
        settings.minimumPayoutPerMile = dec("1.55")
        settings.returnTrip.areas = SampleOffers.demoAreas
        settings.returnTrip.hotspots = [Hotspot(name: "Food court", location: GeoPoint(latitude: 38.57, longitude: -121.49))]
        let data = try JSONEncoder().encode(settings)
        let json = String(data: data, encoding: .utf8)!
        XCTAssertTrue(json.contains("\"0.35\""), "Decimals are stored as exact strings")
        let restored = try JSONDecoder().decode(DecisionSettings.self, from: data)
        XCTAssertEqual(restored, settings)
        XCTAssertEqual(restored.vehicleCostPerMile, dec("0.35"))
    }

    func testSettingsDecodingToleratesMissingAndLegacyValues() throws {
        let json = #"{"minimumPayoutPerMile": 1.75, "weights": {"netHourly": 50}}"#.data(using: .utf8)!
        let settings = try JSONDecoder().decode(DecisionSettings.self, from: json)
        XCTAssertEqual(settings.minimumPayoutPerMile, dec("1.75"))
        XCTAssertEqual(settings.minimumPayout, dec("5.00"))
        XCTAssertEqual(settings.vehicleCostPerMile, dec("0.35"))
        XCTAssertEqual(settings.weights.netHourly, 50)
        XCTAssertEqual(settings.weights.effectivePayoutPerMile, 35)
    }

    func testDefaultsMatchSpecification() {
        let s = DecisionSettings()
        XCTAssertEqual(s.minimumPayoutPerMile, dec("1.50"))
        XCTAssertEqual(s.preferredPayoutPerMile, dec("2.00"))
        XCTAssertEqual(s.minimumPayout, dec("5.00"))
        XCTAssertEqual(s.targetGrossHourly, dec("22.00"))
        XCTAssertEqual(s.minimumGrossHourly, dec("18.00"))
        XCTAssertEqual(s.vehicleCostPerMile, dec("0.35"))
        XCTAssertEqual(s.maximumPreferredMiles, 10)
        XCTAssertEqual(s.weights.total, 100)
        XCTAssertEqual(s.thresholds, ScoreThresholds(excellent: 75, good: 60, consider: 40))
        XCTAssertTrue(s.validationIssues.isEmpty)
    }

    func testValidationIssues() {
        var s = DecisionSettings()
        s.preferredPayoutPerMile = 1
        s.averageSpeedMph = 0
        XCTAssertEqual(s.validationIssues.count, 2)
    }

    func testAnalysisJSONRoundTrip() throws {
        for sample in SampleOffers.all {
            let analysis = OfferEvaluator.evaluate(sample.offer, settings: SampleOffers.settings(), now: T.now)
            let data = try JSONEncoder().encode(analysis)
            let restored = try JSONDecoder().decode(OfferAnalysis.self, from: data)
            XCTAssertEqual(restored.headline, analysis.headline, sample.id)
            XCTAssertEqual(restored.outcome, analysis.outcome, sample.id)
            XCTAssertEqual(restored.fingerprint, analysis.fingerprint, sample.id)
            XCTAssertEqual(restored.offer.payout, analysis.offer.payout, sample.id)
            XCTAssertEqual(restored.offer.fieldConfidence, analysis.offer.fieldConfidence, sample.id)
            if let original = analysis.metrics, let decoded = restored.metrics {
                XCTAssertEqual(Fmt.money(decoded.netProfit), Fmt.money(original.netProfit), sample.id)
                XCTAssertEqual(decoded.reposition, original.reposition, sample.id)
            }
        }
    }
}
