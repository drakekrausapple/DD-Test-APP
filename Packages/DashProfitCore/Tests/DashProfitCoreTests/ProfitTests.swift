import XCTest
@testable import DashProfitCore

final class ProfitTests: XCTestCase {
    private let cal = TestSupport.utcCalendar
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { TestSupport.date(hour: hour, minute: minute, day: day) }
    private var june12: DateInterval { ReportPeriod.day(at(12, 12)).interval(calendar: cal) }

    func testVehicleOperatingCostMatchesExistingDefault() {
        let vehicle = VehicleProfile()
        // $3.50 / 25 mpg = $0.14 + 0.08 + 0.03 + 0.10 = $0.35, the engine's default cost per mile.
        XCTAssertEqual(vehicle.fuelCostPerMile, dec("0.14"))
        XCTAssertEqual(vehicle.operatingCostPerMile, DecisionSettings().vehicleCostPerMile)
    }

    func testZeroMPGDoesNotDivideByZero() {
        var vehicle = VehicleProfile()
        vehicle.milesPerGallon = 0
        XCTAssertEqual(vehicle.fuelCostPerMile, 0)
        XCTAssertFalse(vehicle.covers(.fuel))
        XCTAssertFalse(vehicle.validationIssues.isEmpty)
    }

    func testSummaryPerMileMethodDoesNotDoubleCountCoveredExpenses() {
        let settings = ProfitSettings()
        let earnings = [
            EarningFact(date: at(12, 11), pay: dec("40.00"), tips: dec("12.00"), deliveryCount: 4),
            EarningFact(date: at(12, 13), platform: PlatformRef(.uberEats), pay: dec("25.50"), deliveryCount: 2),
        ]
        let trips = [TripFact(start: at(12, 10), end: at(12, 14), miles: dec("40"), purpose: .business)]
        let expenses = [
            ExpenseFact(date: at(12, 9), category: .fuel, amount: dec("30")),       // covered by the per-mile estimate
            ExpenseFact(date: at(12, 15), category: .parkingTolls, amount: dec("4")), // not covered
        ]
        let s = ProfitCalculator.summary(earnings: earnings, trips: trips, expenses: expenses, settings: settings, interval: june12, calendar: cal)
        XCTAssertEqual(s.gross, dec("65.50"))
        XCTAssertEqual(s.tips, dec("12.00"))
        XCTAssertEqual(s.deliveries, 6)
        XCTAssertEqual(s.businessMiles, 40)
        XCTAssertEqual(s.estimatedVehicleCost, dec("14.00"))
        XCTAssertEqual(s.recordedExpenses, 34)
        XCTAssertEqual(s.expensesCoveredByEstimate, 30)
        XCTAssertEqual(s.expensesInNet, 4)
        XCTAssertEqual(s.estimatedNet, dec("47.50"))
        XCTAssertEqual(s.activeMinutes, 240)
        XCTAssertEqual(s.grossHourly, dec("16.375"))
        XCTAssertEqual(s.parkingAndTolls, 4)
        XCTAssertEqual(s.milesSource, .tracked)
        XCTAssertNil(s.mileageDeductionEstimate, "No tax rate is built in")
    }

    func testRecordedExpensesMethodUsesOnlyRecordedExpenses() {
        var settings = ProfitSettings()
        settings.netMethod = .recordedExpenses
        let s = ProfitCalculator.summary(
            earnings: [EarningFact(date: at(12, 11), pay: 100)],
            trips: [TripFact(start: at(12, 10), end: at(12, 12), miles: 50, purpose: .business)],
            expenses: [ExpenseFact(date: at(12, 9), category: .fuel, amount: 20), ExpenseFact(date: at(12, 9), category: .insurance, amount: 5)],
            settings: settings, interval: june12, calendar: cal
        )
        XCTAssertEqual(s.estimatedVehicleCost, 0)
        XCTAssertEqual(s.expensesInNet, 25)
        XCTAssertEqual(s.expensesCoveredByEstimate, 0)
        XCTAssertEqual(s.estimatedNet, 75)
    }

    func testCategoryWithZeroPerMileCostIsSubtractedWhenRecorded() {
        var settings = ProfitSettings()
        settings.vehicle.tiresPerMile = 0
        let s = ProfitCalculator.summary(
            earnings: [], trips: [], expenses: [ExpenseFact(date: at(12, 9), category: .tires, amount: 120)],
            settings: settings, interval: june12, calendar: cal
        )
        XCTAssertEqual(s.expensesInNet, 120)
    }

    func testTrackedMilesWinOverTypedMilesOnTheSameDay() {
        let settings = ProfitSettings()
        let earnings = [
            EarningFact(date: at(12, 11), pay: 10, minutes: 30, miles: 6),  // day with a tracked trip → typed miles ignored
            EarningFact(date: at(13, 11), pay: 12, minutes: 20, miles: 5),  // no trip that day → typed miles used
        ]
        let trips = [TripFact(start: at(12, 10), end: at(12, 12), miles: 20, purpose: .business)]
        let interval = DateInterval(start: at(12, 0), end: at(14, 0))
        let s = ProfitCalculator.summary(earnings: earnings, trips: trips, expenses: [], settings: settings, interval: interval, calendar: cal)
        XCTAssertEqual(s.businessMiles, 25)
        XCTAssertEqual(s.milesSource, .mixed)
        XCTAssertEqual(s.activeMinutes, 140, "120 tracked minutes + 20 typed minutes on the untracked day")
        XCTAssertEqual(s.deliveryMinutes, 50)
        XCTAssertEqual(s.daysWorked, 2)
    }

    func testPersonalAndUnclassifiedMilesAreNotBusinessMiles() {
        let s = ProfitCalculator.summary(
            earnings: [], trips: [
                TripFact(start: at(12, 8), end: at(12, 9), miles: 12, purpose: .personal),
                TripFact(start: at(12, 10), end: at(12, 11), miles: 7, purpose: .unclassified),
            ],
            expenses: [], settings: ProfitSettings(), interval: june12, calendar: cal
        )
        XCTAssertEqual(s.businessMiles, 0)
        XCTAssertEqual(s.personalMiles, 12)
        XCTAssertEqual(s.unclassifiedMiles, 7)
        XCTAssertEqual(s.estimatedVehicleCost, 0)
        XCTAssertEqual(s.activeMinutes, 0)
    }

    func testMileageDeductionUsesConfiguredRate() {
        var settings = ProfitSettings()
        settings.tax.mileageRate = dec("0.655")
        let s = ProfitCalculator.summary(
            earnings: [], trips: [TripFact(start: at(12, 8), end: at(12, 9), miles: dec("100"), purpose: .business)],
            expenses: [], settings: settings, interval: june12, calendar: cal
        )
        XCTAssertEqual(s.mileageDeductionEstimate, dec("65.50"))
    }

    func testRunningTripCountsTimeUntilNow() {
        let trip = TripFact(start: at(12, 10), end: nil, miles: 3, purpose: .business)
        XCTAssertEqual(trip.minutes(now: at(12, 10, 45)), 45)
    }

    func testIntervalIsHalfOpen() {
        let s = ProfitCalculator.summary(
            earnings: [EarningFact(date: june12.end, pay: 50)], trips: [], expenses: [],
            settings: ProfitSettings(), interval: june12, calendar: cal
        )
        XCTAssertEqual(s.gross, 0, "Midnight belongs to the next day")
    }

    func testByPlatformGroupsCustomNamesCaseInsensitively() {
        let earnings = [
            EarningFact(date: at(12, 9), platform: PlatformRef(.other, customName: "Shipt"), pay: 10, minutes: 30),
            EarningFact(date: at(12, 10), platform: PlatformRef(.other, customName: "shipt"), pay: 20),
            EarningFact(date: at(12, 11), platform: .doordash, pay: 5, minutes: 10),
        ]
        let totals = ProfitCalculator.byPlatform(earnings)
        XCTAssertEqual(totals.count, 2)
        XCTAssertEqual(totals.first?.platform.displayName, "Shipt")
        XCTAssertEqual(totals.first?.gross, 30)
        XCTAssertEqual(totals.first?.hourly, 20, "Only entries with minutes count toward hourly")
        XCTAssertEqual(totals.last?.hourly, 30)
    }

    func testPlatformRefKeysRoundTrip() {
        XCTAssertEqual(PlatformRef(key: nil), .doordash)
        XCTAssertEqual(PlatformRef(key: "uberEats").platform, .uberEats)
        XCTAssertEqual(PlatformRef(key: "other:Gopuff").displayName, "Gopuff")
        XCTAssertEqual(PlatformRef(key: "unknownThing").displayName, "unknownThing")
        XCTAssertEqual(PlatformRef(.other, customName: "  ").key, "other")
        XCTAssertEqual(PlatformRef(.walmartSpark, customName: "ignored").customName, nil)
    }

    func testDailySeriesCoversEveryDay() {
        let week = ReportPeriod.week(at(12, 12)).interval(calendar: cal)
        let days = ProfitCalculator.dailySeries(
            earnings: [EarningFact(date: at(12, 9), pay: 10)], trips: [], expenses: [],
            settings: ProfitSettings(), interval: week, calendar: cal
        )
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.map(\.summary.gross).reduce(0, +), 10)
    }

    func testProfitSettingsDecodeOldOrPartialData() throws {
        let data = Data(#"{"vehicle":{"milesPerGallon":"31.5"},"netMethod":"bogus","tax":{"mileageRate":"-1"}}"#.utf8)
        let settings = try JSONDecoder().decode(ProfitSettings.self, from: data)
        XCTAssertEqual(settings.vehicle.milesPerGallon, dec("31.5"))
        XCTAssertEqual(settings.vehicle.fuelPricePerGallon, VehicleProfile().fuelPricePerGallon)
        XCTAssertEqual(settings.netMethod, .perMileEstimate)
        XCTAssertNil(settings.tax.mileageRate, "A negative rate is rejected")
        XCTAssertEqual(settings.goals.dailyEarnings, 150)
    }

    func testProfitSettingsRoundTrip() throws {
        var settings = ProfitSettings()
        settings.vehicle.milesPerGallon = dec("42.5")
        settings.tax.mileageRate = dec("0.70")
        settings.tax.rateYear = 2026
        settings.goals.dailyEarnings = nil
        settings.goals.weeklyEarnings = 900
        settings.tracking.autoDetectTrips = true
        settings.customPlatforms = ["Gopuff"]
        settings.defaultPlatform = PlatformRef(.other, customName: "Gopuff")
        let decoded = try JSONDecoder().decode(ProfitSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded, settings)
        XCTAssertNil(decoded.goals.dailyEarnings, "A cleared daily goal stays cleared")
        XCTAssertEqual(decoded.platformChoices.last?.displayName, "Gopuff")
    }
}

final class LegacyStatisticsTests: XCTestCase {
    func testMultiDeliveryEntriesAndEntriesWithoutTime() {
        let deliveries = [
            DeliverySummary(date: TestSupport.now, actualPay: 20, actualMinutes: 60, actualMiles: nil),
            DeliverySummary(date: TestSupport.now, actualPay: 100, actualMinutes: 0, actualMiles: nil, count: 8),
        ]
        let report = StatisticsCalculator.report(offers: [], deliveries: deliveries, vehicleCostPerMile: 0)
        XCTAssertEqual(report.earnings.completedDeliveries, 9)
        XCTAssertEqual(report.earnings.totalPay, 120)
        XCTAssertEqual(report.earnings.hourly, 20, "The entry without a time is left out of hourly")
        XCTAssertEqual(report.earnings.estimatedNetHourly, 20)
    }
}

final class ReportTests: XCTestCase {
    private let cal = TestSupport.utcCalendar

    func testPeriodsAndPrevious() {
        let date = TestSupport.date(hour: 15, minute: 0, day: 12) // Friday 2026-06-12
        let month = ReportPeriod.month(date).interval(calendar: cal)
        XCTAssertEqual(cal.component(.day, from: month.start), 1)
        XCTAssertEqual(month.duration, 30 * 86_400)
        let previous = ReportPeriod.month(date).previous(calendar: cal).interval(calendar: cal)
        XCTAssertEqual(previous.end, month.start)
        XCTAssertEqual(ReportPeriod.month(date).title(calendar: cal), "June 2026")
        XCTAssertEqual(ReportPeriod.year(date).title(calendar: cal), "2026")
    }

    func testCustomRangeIncludesTheEndDay() {
        let start = TestSupport.date(hour: 9, minute: 0, day: 1)
        let end = TestSupport.date(hour: 9, minute: 0, day: 3)
        let interval = ReportPeriod.custom(DateInterval(start: start, end: end)).interval(calendar: cal)
        XCTAssertEqual(interval.duration, 3 * 86_400)
        let previous = ReportPeriod.custom(DateInterval(start: start, end: end)).previous(calendar: cal).interval(calendar: cal)
        XCTAssertEqual(previous.end, interval.start)
        XCTAssertEqual(previous.duration, 3 * 86_400)
    }

    func testCSVEscapingAndFormulaProtection() {
        XCTAssertEqual(CSV.field("plain"), "plain")
        XCTAssertEqual(CSV.field("a,b"), "\"a,b\"")
        XCTAssertEqual(CSV.field("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(CSV.field("=HYPERLINK(\"x\")"), "\"'=HYPERLINK(\"\"x\"\")\"")
        XCTAssertEqual(CSV.field("@cmd"), "'@cmd")
        XCTAssertEqual(CSV.number(dec("-5")), "-5.00", "Numbers are not treated as formulas")
        XCTAssertEqual(CSV.number(dec("1234.5")), "1234.50", "No thousands separator")
    }

    func testEarningsCSV() {
        let csv = ReportBuilder.earningsCSV([
            EarningFact(date: TestSupport.date(hour: 18, minute: 5), platform: PlatformRef(.uberEats), pay: dec("12.5"), tips: 3, minutes: 25, merchants: ["Joe's, Diner"]),
        ], timeZone: TimeZone(identifier: "UTC")!)
        let lines = csv.components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0], "Date,Platform,Pay,Tips,Deliveries,Minutes,Miles typed,Merchants")
        XCTAssertEqual(lines[1], "2026-06-12 18:05,Uber Eats,12.50,3.00,1,25,,\"Joe's, Diner\"")
    }

    func testTripsCSVIsAMileageLog() {
        let csv = ReportBuilder.tripsCSV([
            TripFact(start: TestSupport.date(hour: 10, minute: 0), end: TestSupport.date(hour: 11, minute: 30), miles: dec("23.46"), purpose: .business),
        ], timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertTrue(csv.contains("2026-06-12,2026-06-12 10:00,2026-06-12 11:30,23.5,Business,"))
    }

    func testSummaryLabelsTaxFiguresAsEstimates() {
        var settings = ProfitSettings()
        let summary = ProfitSummary(interval: DateInterval(start: TestSupport.now, duration: 86_400))
        XCTAssertTrue(ReportBuilder.summaryCSV(summary, platforms: [], settings: settings, title: "x").contains("Set your mileage rate"))
        settings.tax.mileageRate = dec("0.7")
        var withMiles = summary
        withMiles.businessMiles = 10
        withMiles.mileageDeductionEstimate = 7
        let csv = ReportBuilder.summaryCSV(withMiles, platforms: [], settings: settings, title: "x")
        XCTAssertTrue(csv.contains("Estimated mileage deduction"))
        XCTAssertTrue(csv.contains("Not tax advice"))
        XCTAssertTrue(ReportBuilder.shareText(withMiles, platforms: [], settings: settings, title: "x").contains("estimate, not tax savings"))
    }
}
