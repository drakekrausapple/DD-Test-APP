import Foundation
@testable import DashProfitCore

enum TestSupport {
    static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// 2026-06-12 at the given UTC time.
    static func date(hour: Int, minute: Int, day: Int = 12) -> Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 6
        components.day = day
        components.hour = hour
        components.minute = minute
        return utcCalendar.date(from: components)!
    }

    static let now = date(hour: 18, minute: 0)

    /// Default settings, but with a deterministic "unknown destination" policy chosen per test.
    static func settings(_ configure: (inout DecisionSettings) -> Void = { _ in }) -> DecisionSettings {
        var settings = DecisionSettings()
        configure(&settings)
        return settings
    }

    static func offer(
        _ payout: String?,
        _ miles: String?,
        minutes: Decimal? = nil,
        merchants: [String] = ["Test Kitchen"],
        destination: String? = nil,
        source: CaptureSource = .manual,
        configure: (inout Offer) -> Void = { _ in }
    ) -> Offer {
        var offer = Offer(
            payout: payout.map { dec($0) },
            miles: miles.map { dec($0) },
            merchants: merchants,
            displayedMinutes: minutes,
            destinationText: destination,
            source: source
        )
        configure(&offer)
        return offer
    }

    static func parse(_ screen: SampleScreen) -> OfferParseResult {
        let parser = OfferTextParser(referenceDate: screen.referenceDate(calendar: utcCalendar), calendar: utcCalendar)
        return parser.parse(screen.lines)
    }

    static func parse(_ lines: [OCRLine], at hour: Int = 18, minute: Int = 0) -> OfferParseResult {
        OfferTextParser(referenceDate: date(hour: hour, minute: minute), calendar: utcCalendar).parse(lines)
    }
}
