import XCTest
@testable import DashProfitCore

final class DecimalAndFormattingTests: XCTestCase {
    func testExactPerMileArithmeticAtThreshold() {
        // $4.05 / 2.7 mi is exactly $1.50/mi, but Double computes 1.4999999999999998,
        // which would wrongly fail a ">= 1.50" requirement. Decimal must be exact.
        let floatingRate: Double = 4.05 / 2.7
        XCTAssertLessThan(floatingRate, 1.5, "Sanity check: Double is inexact here")
        XCTAssertEqual(dec("4.05") / dec("2.7"), dec("1.50"))
        XCTAssertEqual(dec("4.65") / dec("3.1"), dec("1.50"))
        XCTAssertEqual(dec("10.50") / dec("7.0"), dec("1.5"))
        XCTAssertEqual(dec("9.00") / dec("6.0"), dec("1.5"))
        XCTAssertFalse(dec("4.65") / dec("3.1") < dec("1.50"))
    }

    func testParseRejectsGarbage() {
        XCTAssertNil(DecimalMath.parse(""))
        XCTAssertNil(DecimalMath.parse("abc"))
        XCTAssertNil(DecimalMath.parse("1.2.3"))
        XCTAssertNil(DecimalMath.parse("$5"))
        XCTAssertEqual(DecimalMath.parse(" 7.25 "), dec("7.25"))
        XCTAssertEqual(DecimalMath.parse("-1.5"), dec("-1.5"))
    }

    func testFromDoubleUsesShortestRepresentation() {
        XCTAssertEqual(DecimalMath.fromDouble(9.5), dec("9.5"))
        XCTAssertEqual(DecimalMath.fromDouble(0.35), dec("0.35"))
        XCTAssertEqual(DecimalMath.fromDouble(4.1), dec("4.1"))
        XCTAssertNil(DecimalMath.fromDouble(.nan))
        XCTAssertNil(DecimalMath.fromDouble(.infinity))
    }

    func testCentsRoundTrip() {
        XCTAssertEqual(DecimalMath.cents(dec("9.50")), 950)
        XCTAssertEqual(DecimalMath.cents(dec("0.005")), 1)
        XCTAssertEqual(DecimalMath.fromCents(1234), dec("12.34"))
        XCTAssertEqual(DecimalMath.hundredths(dec("4.25")), 425)
    }

    func testFloor() {
        XCTAssertEqual(DecimalMath.floor(dec("1.4983"), scale: 2), dec("1.49"))
        XCTAssertEqual(DecimalMath.floor(dec("1.50"), scale: 2), dec("1.50"))
        XCTAssertEqual(DecimalMath.floor(dec("-0.004"), scale: 2), dec("-0.01"))
    }

    func testMoneyFormatting() {
        XCTAssertEqual(Fmt.money(dec("9.5")), "$9.50")
        XCTAssertEqual(Fmt.money(dec("0")), "$0.00")
        XCTAssertEqual(Fmt.money(dec("-1.2")), "-$1.20")
        XCTAssertEqual(Fmt.money(dec("1250")), "$1,250.00")
        XCTAssertEqual(Fmt.money(dec("8.105")), "$8.11")
        XCTAssertEqual(Fmt.wholeMoney(dec("28.5")), "$29")
    }

    func testMilesFormatting() {
        XCTAssertEqual(Fmt.miles(dec("4")), "4.0 mi")
        XCTAssertEqual(Fmt.miles(dec("4.25")), "4.25 mi")
        XCTAssertEqual(Fmt.miles(dec("12.3")), "12.3 mi")
        XCTAssertEqual(Fmt.miles(dec("0.8")), "0.8 mi")
    }

    func testRateFormattingNeverContradictsThreshold() {
        // Normal rounding.
        XCTAssertEqual(Fmt.rate(dec("5.50") / dec("7.0"), unit: "mi", thresholds: [dec("1.50")]), "$0.79/mi")
        XCTAssertEqual(Fmt.rate(dec("9.50") / dec("4.0"), unit: "mi", thresholds: [dec("1.50")]), "$2.38/mi")
        // Just below the threshold: must not display as $1.50.
        XCTAssertEqual(Fmt.rate(dec("8.99") / dec("6.0"), unit: "mi", thresholds: [dec("1.50")]), "$1.49/mi")
        // Exactly at the threshold.
        XCTAssertEqual(Fmt.rate(dec("4.65") / dec("3.1"), unit: "mi", thresholds: [dec("1.50")]), "$1.50/mi")
        // Without thresholds, normal rounding applies.
        XCTAssertEqual(Fmt.rate(dec("8.99") / dec("6.0"), unit: "mi"), "$1.50/mi")
    }

    func testMinutesFormatting() {
        XCTAssertEqual(Fmt.minutes(dec("18.4")), "18 min")
        XCTAssertEqual(Fmt.minutes(dec("65")), "1 hr 5 min")
        XCTAssertEqual(Fmt.minutes(dec("120")), "2 hr")
        XCTAssertEqual(Fmt.minutes(dec("-3")), "0 min")
    }

    func testDecimalNumberFormatting() {
        XCTAssertEqual(Fmt.decimalNumber(dec("1234.5"), minFraction: 1, maxFraction: 2), "1,234.5")
        XCTAssertEqual(Fmt.decimalNumber(dec("2"), minFraction: 0, maxFraction: 2), "2")
        XCTAssertEqual(Fmt.percent(0.755), "76%")
    }

    func testGeoDistance() {
        let sacramento = GeoPoint(latitude: 38.5816, longitude: -121.4944)
        let elkGrove = GeoPoint(latitude: 38.4088, longitude: -121.3716)
        let miles = sacramento.miles(to: elkGrove)
        XCTAssertEqual(miles, 13.9, accuracy: 0.5)
        XCTAssertEqual(sacramento.miles(to: sacramento), 0, accuracy: 1e-9)
        XCTAssertFalse(GeoPoint(latitude: 91, longitude: 0).isValid)
    }
}
