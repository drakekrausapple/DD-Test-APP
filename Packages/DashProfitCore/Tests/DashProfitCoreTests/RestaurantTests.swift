import XCTest
@testable import DashProfitCore

final class RestaurantTests: XCTestCase {
    typealias T = TestSupport

    func testMerchantKeyNormalization() {
        XCTAssertEqual(MerchantName.key("Chipotle Mexican Grill #1234"), "chipotle mexican grill")
        XCTAssertEqual(MerchantName.key("CHIPOTLE (Main St)"), "chipotle")
        XCTAssertEqual(MerchantName.key("McDonald's"), "mcdonalds")
        XCTAssertEqual(MerchantName.key("Raising Cane’s"), "raising canes")
        XCTAssertEqual(MerchantName.key("Café Rio"), "cafe rio")
        XCTAssertEqual(MerchantName.key("Ben & Jerry's"), "ben and jerrys")
        XCTAssertEqual(MerchantName.key("  "), "")
    }

    private func samples(_ key: String, _ minutes: [Int], daysAgo: Double = 0) -> [WaitSample] {
        minutes.enumerated().map { index, m in
            WaitSample(merchantKey: key, minutes: Decimal(m), date: T.now.addingTimeInterval(-(daysAgo * 86_400) - Double(index) * 3600))
        }
    }

    private func insights(_ waits: [WaitSample], ratings: [String: RestaurantRating] = [:], outcomes: [DeliveryOutcome] = []) -> RestaurantKnowledge {
        RestaurantStatsCalculator.insights(waits: waits, outcomes: outcomes, ratings: ratings, displayNames: [:], settings: .default, now: T.now)
    }

    func testBelowMinimumSamplesUsesPrior() {
        let knowledge = insights(samples("taco hut", [25, 30]))
        let insight = knowledge.insights["taco hut"]!
        XCTAssertEqual(insight.sampleCount, 2)
        XCTAssertEqual(insight.expectedWait, 5, "Two bad visits must not change the estimate yet")
        XCTAssertFalse(insight.hasInformedWait)
        XCTAssertEqual(insight.medianWait, 25)
    }

    func testSingleBadExperienceDoesNotDominate() {
        let knowledge = insights(samples("pizza place", [4, 5, 4, 6, 45]))
        let insight = knowledge.insights["pizza place"]!
        XCTAssertEqual(insight.medianWait, 5)
        XCTAssertLessThan(insight.expectedWait, 6)
        XCTAssertTrue(insight.hasInformedWait)
    }

    func testConsistentlySlowRestaurantRaisesEstimate() {
        let knowledge = insights(samples("slow wok", Array(repeating: 18, count: 10)))
        let insight = knowledge.insights["slow wok"]!
        XCTAssertGreaterThan(insight.expectedWait, 13)
        XCTAssertLessThan(insight.expectedWait, 18, "Still shrunk slightly toward the prior")
        XCTAssertEqual(insight.longWaitShare, 1)
    }

    func testRecentHistoryOutweighsOldHistory() {
        // Old: slow (200 days ago). Recent: fast. Weighted median should follow recent visits.
        let old = samples("bistro", Array(repeating: 20, count: 6), daysAgo: 200)
        let recent = samples("bistro", [4, 5, 4, 5], daysAgo: 1)
        let insight = insights(old + recent).insights["bistro"]!
        XCTAssertLessThanOrEqual(insight.medianWait!, 5)
    }

    func testOnlyMostRecentSamplesAreKept() {
        var settings = DecisionSettings()
        settings.restaurantMaxSamples = 5
        let waits = samples("deli", [5, 5, 5, 5, 5], daysAgo: 0) + samples("deli", [40, 40, 40, 40, 40], daysAgo: 30)
        let knowledge = RestaurantStatsCalculator.insights(waits: waits, outcomes: [], ratings: [:], displayNames: [:], settings: settings, now: T.now)
        XCTAssertEqual(knowledge.insights["deli"]?.sampleCount, 5)
        XCTAssertEqual(knowledge.insights["deli"]?.medianWait, 5)
    }

    func testRatingsSetPriors() {
        let knowledge = insights([], ratings: ["fast one": .fast, "slow one": .slow, "bad one": .avoid])
        XCTAssertEqual(knowledge.insights["fast one"]?.expectedWait, 3)
        XCTAssertEqual(knowledge.insights["slow one"]?.expectedWait, 12)
        XCTAssertTrue(knowledge.insights["bad one"]!.isAvoided)
        XCTAssertTrue(knowledge.insights["fast one"]!.hasInformedWait)
    }

    func testInvalidWaitsAreIgnored() {
        let waits = [WaitSample(merchantKey: "x", minutes: -5, date: T.now), WaitSample(merchantKey: "x", minutes: 500, date: T.now)]
        XCTAssertEqual(insights(waits).insights["x"]?.sampleCount, 0)
    }

    func testHistoricalEarnings() {
        let outcomes = [
            DeliveryOutcome(merchantKeys: ["noodle bar"], actualPay: dec("10.00"), actualMinutes: 30, actualMiles: 4, date: T.now),
            DeliveryOutcome(merchantKeys: ["noodle bar"], actualPay: dec("8.00"), actualMinutes: 30, actualMiles: 2, date: T.now),
        ]
        let insight = insights([], outcomes: outcomes).insights["noodle bar"]!
        XCTAssertEqual(insight.completedOrders, 2)
        XCTAssertEqual(insight.historicalHourly, 18)            // $18 over 60 minutes
        XCTAssertEqual(insight.averageNetProfit, dec("7.95"))   // (10 − 1.40 + 8 − 0.70) / 2
    }

    func testLookupMatchesPrefixesConservatively() {
        let knowledge = insights(samples("chipotle", [5, 5, 5]))
        XCTAssertNotNil(knowledge.insight(for: "Chipotle Mexican Grill"))
        XCTAssertNotNil(knowledge.insight(for: "CHIPOTLE #55"))
        XCTAssertNil(knowledge.insight(for: "Chip"))
        XCTAssertNil(knowledge.insight(for: "Chipotles Bakery"), "Must match on a word boundary")
        XCTAssertNil(RestaurantKnowledge.empty.insight(for: "Chipotle"))
    }

    func testWeightedQuantile() {
        let values: [(Decimal, Double)] = [(1, 1), (2, 1), (3, 1), (10, 1)]
        XCTAssertEqual(RestaurantStatsCalculator.weightedQuantile(values, 0.5), 2)
        XCTAssertEqual(RestaurantStatsCalculator.weightedQuantile(values, 0.75), 3)
        XCTAssertNil(RestaurantStatsCalculator.weightedQuantile([], 0.5))
    }
}
