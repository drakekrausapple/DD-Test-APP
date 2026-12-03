import Foundation

/// Synthetic offer-card layouts (generic styling, no DoorDash branding) used to test the
/// parser directly and, on iOS, rendered to images and read back with Apple Vision.
public struct SampleScreen: Sendable {
    public struct Expected: Sendable {
        public var payout: Decimal?
        public var miles: Decimal?
        public var merchants: [String]
        public var pickups: Int
        public var dropoffs: Int
        public var minutes: Decimal?
        public var isShopping: Bool
        public var items: Int?
        public var isAddOn: Bool
        public var destination: String?
        public var looksLikeOffer: Bool
        public var strongEvidence: Bool
    }

    public let id: String
    public let title: String
    public let lines: [OCRLine]
    /// The clock time the screenshot is "taken" at (for "Deliver by" parsing).
    public let hour: Int
    public let minute: Int
    public let expected: Expected

    /// A reference date on a fixed day at `hour:minute` in `calendar`'s time zone.
    public func referenceDate(calendar: Calendar) -> Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 6
        components.day = 12
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }
}

public enum SampleScreens {
    static func row(_ text: String, _ y: Double, h: Double = 0.022, x: Double = 0.06, w: Double = 0.7) -> OCRLine {
        OCRLine(text, y: y, h: h, x: x, w: w)
    }

    static func buttons(_ y: Double) -> [OCRLine] {
        [OCRLine("Decline", y: y, h: 0.024, x: 0.1, w: 0.3), OCRLine("Accept", y: y, h: 0.024, x: 0.6, w: 0.3)]
    }

    public static let single = SampleScreen(
        id: "single",
        title: "Single order",
        lines: [
            row("$9.50", 0.50, h: 0.05, w: 0.35),
            row("Guaranteed (incl. tips)", 0.565, h: 0.02),
            row("4.0 mi · Deliver by 7:45 PM", 0.60),
            row("Pickup", 0.66, h: 0.018, w: 0.2),
            row("Chipotle Mexican Grill", 0.685, h: 0.024),
            row("Customer dropoff", 0.73, h: 0.018, w: 0.4),
            row("Midtown", 0.755, h: 0.022, w: 0.3),
        ] + buttons(0.86),
        hour: 19, minute: 25,
        expected: .init(payout: dec("9.50"), miles: dec("4.0"), merchants: ["Chipotle Mexican Grill"], pickups: 1, dropoffs: 1,
                        minutes: 20, isShopping: false, items: nil, isAddOn: false, destination: "Midtown",
                        looksLikeOffer: true, strongEvidence: true)
    )

    public static let stacked = SampleScreen(
        id: "stacked",
        title: "Stacked order",
        lines: [
            row("$14.75", 0.46, h: 0.05, w: 0.4),
            row("Guaranteed (incl. tips)", 0.525, h: 0.02),
            row("8.2 mi · 2 orders", 0.56),
            row("Deliver by 8:10 PM", 0.595, w: 0.5),
            row("Pickups (2)", 0.645, h: 0.018, w: 0.3),
            row("Panda Express", 0.67, h: 0.024, w: 0.5),
            row("Taco Bell", 0.70, h: 0.024, w: 0.4),
            row("Customer dropoffs (2)", 0.745, h: 0.018, w: 0.5),
        ] + buttons(0.86),
        hour: 19, minute: 28,
        expected: .init(payout: dec("14.75"), miles: dec("8.2"), merchants: ["Panda Express", "Taco Bell"], pickups: 2, dropoffs: 2,
                        minutes: 42, isShopping: false, items: nil, isAddOn: false, destination: nil,
                        looksLikeOffer: true, strongEvidence: true)
    )

    public static let shopping = SampleScreen(
        id: "shopping",
        title: "Shop & deliver",
        lines: [
            row("$16.00", 0.48, h: 0.05, w: 0.4),
            row("Guaranteed (incl. tips)", 0.545, h: 0.02),
            row("Shop & Deliver · 25 items", 0.58),
            row("5.5 mi", 0.615, w: 0.25),
            row("Pickup", 0.665, h: 0.018, w: 0.2),
            row("Safeway", 0.69, h: 0.024, w: 0.3),
        ] + buttons(0.86),
        hour: 18, minute: 0,
        expected: .init(payout: dec("16.00"), miles: dec("5.5"), merchants: ["Safeway"], pickups: 1, dropoffs: 1,
                        minutes: nil, isShopping: true, items: 25, isAddOn: false, destination: nil,
                        looksLikeOffer: true, strongEvidence: true)
    )

    public static let addOn = SampleScreen(
        id: "addon",
        title: "Add-on order",
        lines: [
            row("Add-on to your current delivery", 0.44, h: 0.02),
            row("$5.75", 0.48, h: 0.05, w: 0.35),
            row("Guaranteed (incl. tips)", 0.545, h: 0.02),
            row("1.3 mi added · 10 min", 0.58),
            row("Pickup", 0.63, h: 0.018, w: 0.2),
            row("Wingstop", 0.655, h: 0.024, w: 0.3),
        ] + buttons(0.86),
        hour: 20, minute: 0,
        expected: .init(payout: dec("5.75"), miles: dec("1.3"), merchants: ["Wingstop"], pickups: 1, dropoffs: 1,
                        minutes: 10, isShopping: false, items: nil, isAddOn: true, destination: nil,
                        looksLikeOffer: true, strongEvidence: true)
    )

    /// Many distracting numbers: peak pay, order total, cash, per-stop distance, timer.
    public static let distractors = SampleScreen(
        id: "distractors",
        title: "Distracting numbers",
        lines: [
            row("+$2.00 Peak Pay", 0.40, h: 0.02, w: 0.5),
            row("Accept within 32 sec", 0.43, h: 0.018, w: 0.5),
            row("$11.25", 0.47, h: 0.05, w: 0.4),
            row("Guaranteed (incl. tips)", 0.535, h: 0.02),
            row("3.5 mi · 18 min", 0.57),
            row("Pickup", 0.62, h: 0.018, w: 0.2),
            row("Five Guys", 0.645, h: 0.024, w: 0.4),
            row("1.1 mi away", 0.675, h: 0.018, w: 0.3),
            row("Order total $46.12 · Collect cash", 0.705, h: 0.018),
            row("Customer dropoff", 0.74, h: 0.018, w: 0.4),
        ] + buttons(0.86),
        hour: 12, minute: 10,
        expected: .init(payout: dec("11.25"), miles: dec("3.5"), merchants: ["Five Guys"], pickups: 1, dropoffs: 1,
                        minutes: 18, isShopping: false, items: nil, isAddOn: false, destination: nil,
                        looksLikeOffer: true, strongEvidence: true)
    )

    public static let lowPay = SampleScreen(
        id: "lowpay",
        title: "Low pay",
        lines: [
            row("$5.50", 0.50, h: 0.05, w: 0.35),
            row("Guaranteed (incl. tips)", 0.565, h: 0.02),
            row("7.0 mi · 32 min", 0.60),
            row("Pickup", 0.65, h: 0.018, w: 0.2),
            row("McDonald's", 0.675, h: 0.024, w: 0.35),
        ] + buttons(0.86),
        hour: 13, minute: 0,
        expected: .init(payout: dec("5.50"), miles: dec("7.0"), merchants: ["McDonald's"], pickups: 1, dropoffs: 1,
                        minutes: 32, isShopping: false, items: nil, isAddOn: false, destination: nil,
                        looksLikeOffer: true, strongEvidence: true)
    )

    /// Not an offer: a weekly earnings summary. Live Scan must ignore it.
    public static let earnings = SampleScreen(
        id: "earnings",
        title: "Earnings summary (not an offer)",
        lines: [
            row("This week", 0.20, h: 0.02, w: 0.3),
            row("$412.50", 0.24, h: 0.05, w: 0.4),
            row("38.2 mi driven", 0.31, w: 0.4),
            row("Active time 14 hr 5 min", 0.35, w: 0.5),
        ],
        hour: 21, minute: 0,
        expected: .init(payout: dec("412.50"), miles: dec("38.2"), merchants: [], pickups: 1, dropoffs: 1,
                        minutes: nil, isShopping: false, items: nil, isAddOn: false, destination: nil,
                        looksLikeOffer: true, strongEvidence: false)
    )

    public static let all: [SampleScreen] = [single, stacked, shopping, addOn, distractors, lowPay, earnings]
}
