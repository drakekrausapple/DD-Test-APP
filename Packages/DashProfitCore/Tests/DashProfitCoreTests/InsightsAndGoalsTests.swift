import XCTest
@testable import DashProfitCore

final class AnalyticsTests: XCTestCase {
    private let cal = TestSupport.utcCalendar
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { TestSupport.date(hour: hour, minute: minute, day: day) }

    /// Ten days of work: 11 AM–1 PM pays $15/hr, 5–8 PM pays $30/hr, with some day-to-day variation.
    private func history() -> (earnings: [EarningFact], trips: [TripFact]) {
        var earnings: [EarningFact] = []
        var trips: [TripFact] = []
        for day in 1...10 {
            let wobble = Decimal(day % 3)
            trips.append(TripFact(start: at(day, 11), end: at(day, 13), miles: 20, purpose: .business))
            earnings.append(EarningFact(date: at(day, 11, 50), pay: 14 + wobble, minutes: 40, merchants: ["Taco Spot"], waitMinutes: 14))
            earnings.append(EarningFact(date: at(day, 12, 50), pay: 15 + wobble, minutes: 40, merchants: ["Burger Barn"], waitMinutes: 4))
            trips.append(TripFact(start: at(day, 17), end: at(day, 20), miles: 30, purpose: .business))
            for hour in 17..<20 {
                earnings.append(EarningFact(date: at(day, hour, 45), pay: 29 + wobble, minutes: 45, merchants: ["Burger Barn"], waitMinutes: 5))
            }
        }
        return (earnings, trips)
    }

    func testRecommendsTheBestHoursWithConfidence() {
        let (earnings, trips) = history()
        let interval = DateInterval(start: at(1, 0), end: at(11, 0))
        let report = AnalyticsEngine.report(earnings: earnings, trips: trips, expenses: [], settings: ProfitSettings(), interval: interval, now: at(11, 0), calendar: cal)
        XCTAssertNil(report.insufficientDataMessage)
        XCTAssertEqual(report.distinctDays, 10)
        let best = report.recommendations.first { $0.kind == .bestHours }
        XCTAssertNotNil(best)
        XCTAssertEqual(best?.title, "Your best hours: 5 PM–8 PM")
        XCTAssertGreaterThanOrEqual(best?.confidence ?? .low, .medium)
        XCTAssertEqual(report.byHour[18].activeHours, 10, accuracy: 0.001)
        XCTAssertEqual(report.byHour[12].deliveries, 10)
    }

    func testFlagsSlowMerchant() {
        let (earnings, trips) = history()
        let report = AnalyticsEngine.report(earnings: earnings, trips: trips, expenses: [], settings: ProfitSettings(), interval: DateInterval(start: at(1, 0), end: at(11, 0)), calendar: cal)
        let slow = report.recommendations.first { $0.kind == .slowMerchant }
        XCTAssertEqual(slow?.title, "Long waits at Taco Spot")
        XCTAssertEqual(report.merchants.first?.displayName, "Burger Barn")
    }

    func testInsufficientDataMessageInsteadOfGuessing() {
        let earnings = (0..<5).map { EarningFact(date: at(12, 10 + $0), pay: 10) }
        let report = AnalyticsEngine.report(earnings: earnings, trips: [], expenses: [], settings: ProfitSettings(), interval: ReportPeriod.day(at(12, 12)).interval(calendar: cal), calendar: cal)
        XCTAssertTrue(report.recommendations.isEmpty)
        XCTAssertEqual(report.insufficientDataMessage, "Not enough data for personalized recommendations yet. Log 10 more deliveries over 2 more days of work. So far: 5 deliveries on 1 day.")
    }

    func testNoRecommendationWhenHoursAreEqual() {
        var earnings: [EarningFact] = []
        var trips: [TripFact] = []
        for day in 1...6 {
            trips.append(TripFact(start: at(day, 10), end: at(day, 16), miles: 40, purpose: .business))
            for hour in 10..<16 { earnings.append(EarningFact(date: at(day, hour, 30), pay: 20, minutes: 40)) }
        }
        let report = AnalyticsEngine.report(earnings: earnings, trips: trips, expenses: [], settings: ProfitSettings(), interval: DateInterval(start: at(1, 0), end: at(7, 0)), calendar: cal)
        XCTAssertFalse(report.recommendations.contains { $0.kind == .bestHours || $0.kind == .bestDay })
    }

    func testHourBucketsUseTheEntrysTimeZone() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        // 03:00 UTC is noon in Tokyo.
        let entry = EarningFact(date: at(12, 3), pay: 10, minutes: 30, timeZone: tokyo)
        let (hours, _) = AnalyticsEngine.timeBuckets(earnings: [entry], trips: [], now: at(13, 0), calendar: cal)
        XCTAssertEqual(hours[12].deliveries, 1)
        XCTAssertEqual(hours[11].activeHours + hours[12].activeHours, 0.5, accuracy: 0.0001)
    }

    func testTripTimeIsSplitAcrossClockHours() {
        let trip = TripFact(start: at(12, 10, 30), end: at(12, 12, 15), miles: 10, purpose: .business)
        let (hours, weekdays) = AnalyticsEngine.timeBuckets(earnings: [], trips: [trip], now: at(13, 0), calendar: cal)
        XCTAssertEqual(hours[10].activeHours, 0.5, accuracy: 0.0001)
        XCTAssertEqual(hours[11].activeHours, 1, accuracy: 0.0001)
        XCTAssertEqual(hours[12].activeHours, 0.25, accuracy: 0.0001)
        XCTAssertEqual(weekdays.map(\.activeHours).reduce(0, +), 1.75, accuracy: 0.0001)
    }

    func testPlatformComparisonNeedsEnoughData() {
        var earnings: [EarningFact] = []
        for i in 0..<12 {
            earnings.append(EarningFact(date: at(1 + i % 4, 12), platform: .doordash, pay: 10, minutes: 20))
            earnings.append(EarningFact(date: at(1 + i % 4, 14), platform: PlatformRef(.uberEats), pay: 10, minutes: 30))
        }
        let report = AnalyticsEngine.report(earnings: earnings, trips: [], expenses: [], settings: ProfitSettings(), interval: DateInterval(start: at(1, 0), end: at(6, 0)), calendar: cal)
        let platform = report.recommendations.first { $0.kind == .platform }
        XCTAssertEqual(platform?.title, "DoorDash paid more per hour")
        XCTAssertEqual(platform?.confidence, .low)
    }

    func testStats() {
        XCTAssertEqual(Stats.mean([1, 2, 3]), 2)
        XCTAssertEqual(Stats.standardDeviation([2, 4, 4, 4, 5, 5, 7, 9])!, 2.138, accuracy: 0.001)
        XCTAssertNil(Stats.standardDeviation([1]))
        XCTAssertEqual(Stats.median([5, 1, 3, 2]), 2.5)
        XCTAssertGreaterThan(Stats.welchT([30, 31, 29, 30], [15, 16, 14, 15])!, 10)
        XCTAssertEqual(AnalyticsEngine.hourRange(23, length: 3), "11 PM–2 AM")
    }
}

final class HotspotTests: XCTestCase {
    private let cal = TestSupport.utcCalendar

    func testClustersNearbyDeliveriesAndDropsSingletons() {
        let downtown = GeoPoint(latitude: 38.5816, longitude: -121.4944)
        let earnings = (0..<6).map { i in
            EarningFact(date: TestSupport.date(hour: 18, minute: i, day: 10 + i % 3), pay: 10, location: GeoPoint(latitude: downtown.latitude + Double(i) * 0.0003, longitude: downtown.longitude))
        } + [
            EarningFact(date: TestSupport.date(hour: 12, minute: 0), pay: 50, location: GeoPoint(latitude: 38.7, longitude: -121.2)),
            EarningFact(date: TestSupport.date(hour: 12, minute: 0), pay: 50, location: nil),
        ]
        let cells = HotspotEngine.cells(earnings: earnings, calendar: cal)
        XCTAssertEqual(cells.count, 1, "The lone delivery far away is not a hotspot")
        XCTAssertEqual(cells[0].deliveries, 6)
        XCTAssertEqual(cells[0].intensity, 1)
        XCTAssertEqual(cells[0].center.latitude, downtown.latitude + 0.00075, accuracy: 0.0001)
        XCTAssertEqual(cells[0].distinctDays, 3)
        XCTAssertTrue(HotspotEngine.cells(earnings: earnings, dayPart: .lunch, calendar: cal).isEmpty)
        XCTAssertEqual(HotspotEngine.bestAreas(earnings: earnings, calendar: cal).map(\.dayPart), [.dinner])
    }

    func testDayParts() {
        XCTAssertEqual(DayPart.of(hour: 4), .lateNight)
        XCTAssertEqual(DayPart.of(hour: 12), .lunch)
        XCTAssertEqual(DayPart.of(hour: 18), .dinner)
        XCTAssertEqual(DayPart.lateNight.hoursLabel, "9 PM–5 AM")
    }
}

final class GoalTests: XCTestCase {
    private func summary(gross: Decimal, miles: Decimal = 0, minutes: Decimal = 0) -> ProfitSummary {
        var s = ProfitSummary(interval: DateInterval(start: TestSupport.now, duration: 86_400))
        s.gross = gross
        s.entries = gross > 0 ? 1 : 0
        s.businessMiles = miles
        s.activeMinutes = minutes
        return s
    }

    func testProgressStatuses() {
        var goals = GoalSettings()
        goals.dailyEarnings = 150
        goals.weeklyEarnings = 1000
        goals.minimumPerMile = dec("1.50")
        goals.minimumHourly = 25
        goals.maximumDailyMiles = 100
        goals.setAsidePercent = 25
        goals.monthlySetAsideTarget = 500
        let today = summary(gross: 160, miles: 120, minutes: 480)
        let progress = GoalEvaluator.progress(goals: goals, today: today, week: summary(gross: 600), month: summary(gross: 2400))
        func item(_ kind: GoalKind) -> GoalProgress? { progress.first { $0.kind == kind } }
        XCTAssertEqual(item(.dailyEarnings)?.status, .reached)
        XCTAssertEqual(item(.weeklyEarnings)?.status, .inProgress)
        XCTAssertEqual(item(.weeklyEarnings)?.fraction ?? 0, 0.6, accuracy: 0.0001)
        XCTAssertEqual(item(.minimumPerMile)?.status, .belowMinimum, "$160 / 120 mi = $1.33/mi")
        XCTAssertEqual(item(.minimumHourly)?.status, .belowMinimum, "$20/hr")
        XCTAssertEqual(item(.maximumDailyMiles)?.status, .overLimit)
        XCTAssertEqual(item(.setAside)?.current, 600)
        XCTAssertEqual(item(.setAside)?.status, .reached)
        XCTAssertNil(item(.monthlyEarnings), "Unset goals are not shown")
    }

    func testRateGoalWithoutDataIsNoData() {
        var goals = GoalSettings()
        goals.dailyEarnings = nil
        goals.minimumHourly = 20
        let progress = GoalEvaluator.progress(goals: goals, today: summary(gross: 0), week: summary(gross: 0), month: summary(gross: 0))
        XCTAssertEqual(progress.map(\.status), [.noData])
    }

    func testMilestonesAreAnnouncedOnce() {
        var ledger = MilestoneLedger()
        var goals = GoalSettings()
        goals.dailyEarnings = 100
        let progress = GoalEvaluator.progress(goals: goals, today: summary(gross: 120), week: summary(gross: 120), month: summary(gross: 120))
        let first = ledger.newMilestones(progress) { _ in "2026-06-12" }
        XCTAssertEqual(first.map(\.kind), [.dailyEarnings])
        XCTAssertTrue(ledger.newMilestones(progress) { _ in "2026-06-12" }.isEmpty)
        XCTAssertEqual(ledger.newMilestones(progress) { _ in "2026-06-13" }.count, 1, "A new day can be celebrated again")
    }

    func testNoDaysGiveEmptyRecords() {
        let records = PersonalRecords.compute(days: [], dailyGoal: 100)
        XCTAssertEqual(records, PersonalRecords())
        XCTAssertNil(records.bestDayGross)
        XCTAssertEqual(records.longestGoalStreak, 0)
    }

    func testRecordsAndStreaks() {
        let cal = TestSupport.utcCalendar
        let grosses: [Decimal] = [120, 160, 170, 0, 155, 200]
        let days = grosses.enumerated().map { i, gross -> DayProfit in
            let day = TestSupport.date(hour: 0, minute: 0, day: 1 + i)
            var s = ProfitSummary(interval: DateInterval(start: day, duration: 86_400))
            s.gross = gross
            s.entries = gross > 0 ? 1 : 0
            s.deliveries = Int(truncating: gross as NSNumber) / 10
            s.activeMinutes = 300
            s.businessMiles = 50
            return DayProfit(day: day, summary: s)
        }
        let records = PersonalRecords.compute(days: days, dailyGoal: 150, calendar: cal)
        XCTAssertEqual(records.bestDayGross?.value, 200)
        XCTAssertEqual(records.mostDeliveries?.count, 20)
        XCTAssertEqual(records.bestHourly?.value, 40)
        XCTAssertEqual(records.bestPerMile?.value, 4)
        XCTAssertEqual(records.longestGoalStreak, 4, "160, 170, (day off), 155, 200")
        XCTAssertEqual(records.currentGoalStreak, 4, "Days off don't break a streak; only worked days below the goal do")
    }

    func testWeeklySummary() {
        let cal = TestSupport.utcCalendar
        var settings = ProfitSettings()
        settings.goals.dailyEarnings = 100
        let earnings = [
            EarningFact(date: TestSupport.date(hour: 12, minute: 0, day: 9), pay: 120),
            EarningFact(date: TestSupport.date(hour: 12, minute: 0, day: 10), pay: 80),
            EarningFact(date: TestSupport.date(hour: 12, minute: 0, day: 3), pay: 100),
        ]
        let weekly = WeeklySummary.make(weekContaining: TestSupport.date(hour: 12, minute: 0, day: 10), earnings: earnings, trips: [], expenses: [], settings: settings, calendar: cal)
        XCTAssertEqual(weekly.current.gross, 200)
        XCTAssertEqual(weekly.previous.gross, 100)
        XCTAssertEqual(weekly.daysWorked, 2)
        XCTAssertEqual(weekly.daysGoalReached, 1)
        XCTAssertEqual(weekly.bestDay?.summary.gross, 120)
        XCTAssertEqual(WeeklySummary.change(200, 100), 1)
        XCTAssertNil(WeeklySummary.change(5, 0))
    }
}

final class MonetizationTests: XCTestCase {
    private let now = TestSupport.now

    func testActiveSubscription() {
        let tx = ProTransaction(productID: ProProducts.monthly, purchaseDate: now.addingTimeInterval(-86_400), expirationDate: now.addingTimeInterval(86_400 * 29))
        let snapshot = EntitlementResolver.resolve(transactions: [tx], renewalState: .subscribed, willAutoRenew: true, now: now)
        XCTAssertEqual(snapshot.status, .active)
        XCTAssertTrue(snapshot.grantsPro)
        XCTAssertEqual(snapshot.productID, ProProducts.monthly)
    }

    func testRevokedTransactionNeverGrantsAccess() {
        let tx = ProTransaction(productID: ProProducts.yearly, purchaseDate: now.addingTimeInterval(-86_400), expirationDate: now.addingTimeInterval(86_400 * 300), revocationDate: now.addingTimeInterval(-60))
        let snapshot = EntitlementResolver.resolve(transactions: [tx], renewalState: .revoked, willAutoRenew: false, now: now)
        XCTAssertEqual(snapshot.status, .revoked)
        XCTAssertFalse(snapshot.grantsPro)
    }

    func testUpgradedTransactionIsIgnoredInFavorOfTheNewOne() {
        let old = ProTransaction(productID: ProProducts.monthly, purchaseDate: now.addingTimeInterval(-86_400), expirationDate: now.addingTimeInterval(86_400), isUpgraded: true)
        let new = ProTransaction(productID: ProProducts.yearly, purchaseDate: now, expirationDate: now.addingTimeInterval(86_400 * 365))
        let snapshot = EntitlementResolver.resolve(transactions: [old, new], renewalState: .subscribed, willAutoRenew: true, now: now)
        XCTAssertEqual(snapshot.productID, ProProducts.yearly)
    }

    func testGracePeriodKeepsAccessBillingRetryDoesNot() {
        let lapsed = ProTransaction(productID: ProProducts.monthly, purchaseDate: now.addingTimeInterval(-86_400 * 31), expirationDate: now.addingTimeInterval(-3600))
        let grace = EntitlementResolver.resolve(transactions: [lapsed], renewalState: .inGracePeriod, willAutoRenew: true, now: now)
        XCTAssertEqual(grace.status, .gracePeriod)
        XCTAssertTrue(grace.grantsPro)
        let retry = EntitlementResolver.resolve(transactions: [], renewalState: .inBillingRetryPeriod, willAutoRenew: true, latestKnownTransaction: lapsed, now: now)
        XCTAssertEqual(retry.status, .billingRetry)
        XCTAssertFalse(retry.grantsPro)
    }

    func testExpiredAndNeverSubscribed() {
        let old = ProTransaction(productID: ProProducts.monthly, purchaseDate: now.addingTimeInterval(-86_400 * 60), expirationDate: now.addingTimeInterval(-86_400 * 30))
        XCTAssertEqual(EntitlementResolver.resolve(transactions: [old], renewalState: .expired, willAutoRenew: false, now: now).status, .expired)
        XCTAssertEqual(EntitlementResolver.resolve(transactions: [], renewalState: nil, willAutoRenew: nil, now: now).status, .none)
        let unknown = ProTransaction(productID: "something.else", purchaseDate: now, expirationDate: now.addingTimeInterval(9999))
        XCTAssertEqual(EntitlementResolver.resolve(transactions: [unknown], renewalState: nil, willAutoRenew: nil, now: now).status, .none, "Other products never unlock Pro")
    }

    func testOfflineCachedAccess() {
        let expiry = now.addingTimeInterval(3600)
        let renewing = EntitlementSnapshot(status: .active, productID: ProProducts.monthly, expirationDate: expiry, willAutoRenew: true, verifiedAt: now)
        XCTAssertTrue(EntitlementResolver.cachedAccess(renewing, now: now))
        XCTAssertTrue(EntitlementResolver.cachedAccess(renewing, now: expiry.addingTimeInterval(86_400)), "Renewal may have happened offline")
        XCTAssertFalse(EntitlementResolver.cachedAccess(renewing, now: expiry.addingTimeInterval(4 * 86_400)))
        var cancelled = renewing
        cancelled.willAutoRenew = false
        XCTAssertFalse(EntitlementResolver.cachedAccess(cancelled, now: expiry.addingTimeInterval(60)))
        XCTAssertFalse(EntitlementResolver.cachedAccess(.none(at: now), now: now))
        XCTAssertFalse(EntitlementResolver.cachedAccess(nil, now: now))
    }

    func testSnapshotCodableRoundTrip() throws {
        let snapshot = EntitlementSnapshot(status: .gracePeriod, productID: ProProducts.yearly, expirationDate: now, willAutoRenew: true, verifiedAt: now)
        XCTAssertEqual(try JSONDecoder().decode(EntitlementSnapshot.self, from: JSONEncoder().encode(snapshot)), snapshot)
    }

    func testRewardIsGrantedOncePerToken() {
        var ledger = RewardLedger()
        let token = ledger.beginPresentation()
        XCTAssertTrue(ledger.redeem(token: token, now: now))
        XCTAssertFalse(ledger.redeem(token: token, now: now), "A duplicate reward callback must not grant twice")
        XCTAssertFalse(ledger.redeem(token: UUID(), now: now), "Unknown tokens are rejected")
        XCTAssertTrue(ledger.isUnlocked(now: now.addingTimeInterval(3599)))
        XCTAssertFalse(ledger.isUnlocked(now: now.addingTimeInterval(3601)))
    }

    func testRewardDailyLimitAndCap() {
        var ledger = RewardLedger()
        for _ in 0..<RewardLedger.dailyLimit {
            let token = ledger.beginPresentation()
            XCTAssertTrue(ledger.redeem(token: token, now: now))
        }
        XCTAssertEqual(ledger.remainingUnlock(now: now), RewardLedger.maximumUnlock)
        XCTAssertFalse(ledger.canEarnReward(now: now, calendar: TestSupport.utcCalendar))
        let extra = ledger.beginPresentation()
        XCTAssertFalse(ledger.redeem(token: extra, now: now, calendar: TestSupport.utcCalendar))
        XCTAssertTrue(ledger.canEarnReward(now: now.addingTimeInterval(86_400), calendar: TestSupport.utcCalendar))
    }

    func testCancelledPresentationGrantsNothing() {
        var ledger = RewardLedger()
        let token = ledger.beginPresentation()
        ledger.cancelPresentation()
        XCTAssertFalse(ledger.redeem(token: token, now: now))
    }

    func testFeatureAccess() {
        XCTAssertTrue(AccessContext(isPro: true, now: now).allows(.csvExport))
        let free = AccessContext(isPro: false, now: now)
        XCTAssertFalse(free.allows(.hotspots))
        let rewarded = AccessContext(isPro: false, rewardUnlockedUntil: now.addingTimeInterval(60), now: now)
        XCTAssertTrue(rewarded.allows(.advancedAnalytics))
        XCTAssertTrue(rewarded.allows(.hotspots))
        XCTAssertFalse(rewarded.allows(.csvExport), "Rewards unlock analytics only")
        XCTAssertFalse(rewarded.allows(.adFree))
    }

    private func context(pro: Bool = false, trip: Bool = false, offerAgo: TimeInterval? = nil, offerOpen: Bool = false, user: Bool = false, consent: Bool = true, available: Bool = true) -> AdContext {
        AdContext(isPro: pro, adsAvailable: available, canRequestAds: consent, isTripActive: trip, lastOfferAnalysisAt: offerAgo.map { now.addingTimeInterval(-$0) }, isOfferScreenOpen: offerOpen, userInitiated: user, now: now)
    }

    func testAdPolicy() {
        let ledger = RewardLedger()
        func reason(_ p: AdPlacement, _ c: AdContext, last: Date? = nil) -> AdBlockReason? {
            AdPolicy.blockReason(p, context: c, ledger: ledger, lastRewardedAt: last, calendar: TestSupport.utcCalendar)
        }
        XCTAssertNil(reason(.insightsBanner, context()))
        XCTAssertEqual(reason(.insightsBanner, context(pro: true)), .pro)
        XCTAssertEqual(reason(.insightsBanner, context(trip: true)), .driving)
        XCTAssertEqual(reason(.insightsBanner, context(offerAgo: 30)), .offerDecision)
        XCTAssertNil(reason(.insightsBanner, context(offerAgo: 600)))
        XCTAssertEqual(reason(.insightsBanner, context(offerOpen: true)), .offerDecision)
        XCTAssertEqual(reason(.insightsBanner, context(consent: false)), .noConsent)
        XCTAssertEqual(reason(.insightsBanner, context(available: false)), .notConfigured)
        XCTAssertEqual(reason(.rewardedAnalytics, context()), .notUserInitiated)
        XCTAssertNil(reason(.rewardedAnalytics, context(user: true)))
        XCTAssertEqual(reason(.rewardedAnalytics, context(user: true), last: now.addingTimeInterval(-30)), .tooSoon)
        XCTAssertEqual(reason(.rewardedAnalytics, context(trip: true, user: true)), .driving, "Never during driving, even when asked")
    }
}
