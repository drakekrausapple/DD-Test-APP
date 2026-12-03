import XCTest
@testable import DashProfitCore

final class OfferTextParserTests: XCTestCase {
    typealias T = TestSupport

    func testAllSampleScreensParseAsExpected() {
        for screen in SampleScreens.all {
            let result = T.parse(screen)
            let o = result.offer
            let e = screen.expected
            XCTAssertEqual(o.payout, e.payout, "\(screen.id) payout")
            XCTAssertEqual(o.miles, e.miles, "\(screen.id) miles")
            XCTAssertEqual(o.merchants, e.merchants, "\(screen.id) merchants")
            XCTAssertEqual(o.pickupCount, e.pickups, "\(screen.id) pickups")
            XCTAssertEqual(o.dropoffCount, e.dropoffs, "\(screen.id) dropoffs")
            XCTAssertEqual(o.displayedMinutes, e.minutes, "\(screen.id) minutes")
            XCTAssertEqual(o.isShopping, e.isShopping, "\(screen.id) shopping")
            XCTAssertEqual(o.shoppingItemCount, e.items, "\(screen.id) items")
            XCTAssertEqual(o.isAddOn, e.isAddOn, "\(screen.id) add-on")
            XCTAssertEqual(o.destinationText, e.destination, "\(screen.id) destination")
            XCTAssertEqual(result.looksLikeOffer, e.looksLikeOffer, "\(screen.id) looksLikeOffer")
            XCTAssertEqual(result.hasStrongEvidence, e.strongEvidence, "\(screen.id) strong evidence")
        }
    }

    func testSampleScreensProduceConfidentEssentialFields() {
        for screen in SampleScreens.all where screen.expected.strongEvidence {
            let o = T.parse(screen).offer
            XCTAssertGreaterThanOrEqual(o.fieldConfidence[.payout], OfferEvaluator.essentialConfidenceThreshold, screen.id)
            XCTAssertGreaterThanOrEqual(o.fieldConfidence[.miles], OfferEvaluator.essentialConfidenceThreshold, screen.id)
            XCTAssertFalse(OfferEvaluator.evaluate(o).needsVerification, screen.id)
        }
    }

    func testNonOfferScreenRequiresVerification() {
        let result = T.parse(SampleScreens.earnings)
        XCTAssertFalse(result.hasStrongEvidence)
        XCTAssertTrue(OfferEvaluator.evaluate(result.offer).needsVerification)
    }

    func testInputOrderDoesNotMatter() {
        let screen = SampleScreens.stacked
        let expected = T.parse(screen).offer
        var lines = screen.lines
        lines.reverse()
        let parser = OfferTextParser(referenceDate: screen.referenceDate(calendar: T.utcCalendar), calendar: T.utcCalendar)
        XCTAssertEqual(parser.parse(lines).offer, expected)
        lines.shuffle()
        XCTAssertEqual(parser.parse(lines).offer, expected)
    }

    // MARK: - Never confuse units

    func testMinutesAreNeverMiles() {
        let result = T.parse([
            OCRLine("$8.00", y: 0.4, h: 0.05),
            OCRLine("Guaranteed (incl. tips)", y: 0.46),
            OCRLine("12 min", y: 0.5),
            OCRLine("Accept", y: 0.8),
        ])
        XCTAssertNil(result.offer.miles, "12 min must never be read as 12 miles")
        XCTAssertTrue(OfferEvaluator.evaluate(result.offer).needsVerification)
    }

    func testRatesAreNeverPayout() {
        let result = T.parse([
            OCRLine("$2.38/mi", y: 0.3, h: 0.06),
            OCRLine("$28.50/hr", y: 0.36, h: 0.06),
            OCRLine("$9.50", y: 0.45, h: 0.04),
            OCRLine("Guaranteed (incl. tips)", y: 0.5),
            OCRLine("4.0 mi", y: 0.54),
        ])
        XCTAssertEqual(result.offer.payout, dec("9.50"))
        XCTAssertEqual(result.offer.miles, dec("4.0"))
    }

    func testPayoutNumberIsNotMileage() {
        let result = T.parse([
            OCRLine("$7.25", y: 0.4, h: 0.05),
            OCRLine("Guaranteed", y: 0.46),
            OCRLine("5.2 mi · 21 min", y: 0.5),
        ])
        XCTAssertEqual(result.offer.payout, dec("7.25"))
        XCTAssertEqual(result.offer.miles, dec("5.2"))
        XCTAssertEqual(result.offer.displayedMinutes, 21)
    }

    func testPeakPayCashAndOrderTotalsAreIgnored() {
        let result = T.parse(SampleScreens.distractors)
        XCTAssertEqual(result.offer.payout, dec("11.25"))
        XCTAssertEqual(result.offer.miles, dec("3.5"))
        XCTAssertEqual(result.offer.displayedMinutes, 18, "The 32 sec timer must be ignored")
    }

    // MARK: - OCR confusions

    func testRepairsCommonOCRConfusions() {
        let result = T.parse([
            OCRLine("S9.5O", y: 0.4, h: 0.05),
            OCRLine("Guaranteed (incl. tips)", y: 0.46),
            OCRLine("4,2 mi", y: 0.5),
            OCRLine("Accept", y: 0.8),
        ])
        XCTAssertEqual(result.offer.payout, dec("9.50"))
        XCTAssertEqual(result.offer.miles, dec("4.2"))
    }

    func testRepairsLetterLInNumbers() {
        let result = T.parse([
            OCRLine("$l2.75", y: 0.4, h: 0.05),
            OCRLine("Guaranteed", y: 0.46),
            OCRLine("l0.1 mi", y: 0.5),
        ])
        XCTAssertEqual(result.offer.payout, dec("12.75"))
        XCTAssertEqual(result.offer.miles, dec("10.1"))
    }

    func testDollarSignMissingNextToGuaranteed() {
        let result = T.parse([
            OCRLine("9.50", y: 0.4, h: 0.05),
            OCRLine("Guaranteed (incl. tips)", y: 0.46),
            OCRLine("3.1 mi", y: 0.5),
        ])
        XCTAssertEqual(result.offer.payout, dec("9.50"))
        XCTAssertLessThanOrEqual(result.offer.fieldConfidence[.payout], 0.65)
        XCTAssertFalse(result.notes.isEmpty)
    }

    func testMissingDecimalPointLowersConfidence() {
        // "$950" is far more likely "$9.50" with a lost decimal point than a $950 offer.
        let result = T.parse([
            OCRLine("$950", y: 0.4, h: 0.05),
            OCRLine("Guaranteed (incl. tips)", y: 0.46),
            OCRLine("4.0 mi", y: 0.5),
            OCRLine("Accept", y: 0.8),
        ])
        XCTAssertLessThan(result.offer.fieldConfidence[.payout], OfferEvaluator.essentialConfidenceThreshold)
        XCTAssertTrue(OfferEvaluator.evaluate(result.offer).needsVerification)
    }

    func testAmbiguousPayoutsLowerConfidence() {
        let result = T.parse([
            OCRLine("$9.50", y: 0.40, h: 0.03),
            OCRLine("$12.00", y: 0.60, h: 0.03),
            OCRLine("4.0 mi", y: 0.70),
        ])
        XCTAssertLessThan(result.offer.fieldConfidence[.payout], OfferEvaluator.essentialConfidenceThreshold)
    }

    func testPayoutRangeUsesGuaranteedLowerBound() {
        let result = T.parse([
            OCRLine("$8.50 - $10.50", y: 0.4, h: 0.05),
            OCRLine("Guaranteed", y: 0.46),
            OCRLine("4.0 mi", y: 0.5),
        ])
        XCTAssertEqual(result.offer.payout, dec("8.50"))
    }

    func testLowRecognitionConfidencePropagates() {
        let result = T.parse([
            OCRLine("$9.50", y: 0.4, h: 0.05, confidence: 0.4),
            OCRLine("Guaranteed", y: 0.46),
            OCRLine("4.0 mi", y: 0.5),
        ])
        XCTAssertLessThan(result.offer.fieldConfidence[.payout], 0.5)
        XCTAssertTrue(OfferEvaluator.evaluate(result.offer).needsVerification)
    }

    func testNoTextYieldsNothing() {
        let result = T.parse([])
        XCTAssertNil(result.offer.payout)
        XCTAssertNil(result.offer.miles)
        XCTAssertFalse(result.looksLikeOffer)
    }

    // MARK: - Mileage selection

    func testTotalMileageChosenOverLegs() {
        let result = T.parse([
            OCRLine("$15.00", y: 0.3, h: 0.05),
            OCRLine("Guaranteed", y: 0.36),
            OCRLine("Pickup · 2.1 mi", y: 0.5),
            OCRLine("Dropoff · 3.4 mi", y: 0.55),
            OCRLine("5.5 mi", y: 0.6),
        ])
        XCTAssertEqual(result.offer.miles, dec("5.5"))
        XCTAssertGreaterThanOrEqual(result.offer.fieldConfidence[.miles], 0.8)
    }

    func testTotalKeywordWins() {
        let result = T.parse([
            OCRLine("$15.00", y: 0.3, h: 0.05),
            OCRLine("Guaranteed", y: 0.36),
            OCRLine("1.4 mi away", y: 0.45),
            OCRLine("Total 6.8 mi", y: 0.5),
        ])
        XCTAssertEqual(result.offer.miles, dec("6.8"))
    }

    // MARK: - Time

    func testDeliverByAcrossMidnight() {
        let result = T.parse([
            OCRLine("$10.00", y: 0.3, h: 0.05),
            OCRLine("Guaranteed", y: 0.36),
            OCRLine("3.0 mi · Deliver by 12:20 AM", y: 0.4),
        ], at: 23, minute: 55)
        XCTAssertEqual(result.offer.displayedMinutes, 25)
    }

    func testDeliverByWithoutMeridiemPicksNearestFuture() {
        let result = T.parse([
            OCRLine("$10.00", y: 0.3, h: 0.05),
            OCRLine("Guaranteed", y: 0.36),
            OCRLine("3.0 mi", y: 0.4),
            OCRLine("Deliver by 6:35", y: 0.44),
        ], at: 18, minute: 5)
        XCTAssertEqual(result.offer.displayedMinutes, 30)
    }

    func testHoursAndMinutes() {
        let result = T.parse([
            OCRLine("$40.00", y: 0.3, h: 0.05),
            OCRLine("Guaranteed", y: 0.36),
            OCRLine("24.0 mi · 1 hr 5 min", y: 0.4),
        ])
        XCTAssertEqual(result.offer.displayedMinutes, 65)
    }

    // MARK: - Order types

    func testAddOnDetection() {
        let result = T.parse(SampleScreens.addOn)
        XCTAssertTrue(result.offer.isAddOn)
        XCTAssertEqual(result.offer.miles, dec("1.3"))
    }

    func testAddressLinesAreNotRestaurants() {
        let result = T.parse([
            OCRLine("$9.00", y: 0.3, h: 0.05),
            OCRLine("Guaranteed", y: 0.36),
            OCRLine("4.0 mi", y: 0.4),
            OCRLine("Pickup", y: 0.45),
            OCRLine("Thai Basil", y: 0.48),
            OCRLine("1234 J St", y: 0.51),
            OCRLine("Customer dropoff", y: 0.56),
        ])
        XCTAssertEqual(result.offer.merchants, ["Thai Basil"])
        XCTAssertEqual(result.offer.pickupCount, 1)
    }

    func testMerchantFallbackWithoutLabels() {
        let result = T.parse([
            OCRLine("$9.00", y: 0.3, h: 0.05),
            OCRLine("Guaranteed", y: 0.36),
            OCRLine("4.0 mi", y: 0.4),
            OCRLine("Sushi Palace", y: 0.48),
            OCRLine("Accept", y: 0.8),
        ])
        XCTAssertEqual(result.offer.merchants, ["Sushi Palace"])
        XCTAssertLessThan(result.offer.fieldConfidence[.merchants], 0.6)
    }

    func testDestinationZipCodeFallback() {
        let result = T.parse([
            OCRLine("$9.00", y: 0.3, h: 0.05),
            OCRLine("Guaranteed", y: 0.36),
            OCRLine("4.0 mi", y: 0.4),
            OCRLine("Elk Grove, CA 95757", y: 0.5),
        ])
        XCTAssertNotNil(result.offer.destinationText)
        let area = RepositionEstimator.matchArea(text: result.offer.destinationText!, areas: SampleOffers.demoAreas)
        XCTAssertEqual(area?.name, "Elk Grove")
    }

    func testParserPerformance() {
        let screen = SampleScreens.distractors
        let parser = OfferTextParser(referenceDate: screen.referenceDate(calendar: T.utcCalendar), calendar: T.utcCalendar)
        let start = Date()
        for _ in 0..<200 {
            let parsed = parser.parse(screen.lines)
            _ = OfferEvaluator.evaluate(parsed.offer)
        }
        let perOffer = Date().timeIntervalSince(start) / 200
        // Generous bound: parsing + evaluation must be negligible next to OCR (< 20 ms).
        XCTAssertLessThan(perOffer, 0.02, "parse+evaluate took \(perOffer * 1000) ms")
    }
}
