import Foundation

/// How much a statistical statement can be trusted.
public enum InsightConfidence: Int, Comparable, Codable, Sendable {
    case low = 1, medium, high

    public static func < (lhs: InsightConfidence, rhs: InsightConfidence) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .low: return "Low confidence"
        case .medium: return "Medium confidence"
        case .high: return "High confidence"
        }
    }
}

/// Small statistics helpers on Doubles.
public enum Stats {
    public static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// Sample standard deviation (n − 1).
    public static func standardDeviation(_ values: [Double]) -> Double? {
        guard values.count >= 2, let m = mean(values) else { return nil }
        let variance = values.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(values.count - 1)
        return variance.squareRoot()
    }

    public static func standardError(_ values: [Double]) -> Double? {
        standardDeviation(values).map { $0 / Double(values.count).squareRoot() }
    }

    /// Welch's t statistic for "a's mean is higher than b's".
    public static func welchT(_ a: [Double], _ b: [Double]) -> Double? {
        guard a.count >= 2, b.count >= 2, let ma = mean(a), let mb = mean(b),
              let sa = standardDeviation(a), let sb = standardDeviation(b) else { return nil }
        let se = (sa * sa / Double(a.count) + sb * sb / Double(b.count)).squareRoot()
        guard se > 0 else { return ma > mb ? .infinity : 0 }
        return (ma - mb) / se
    }

    public static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}

/// Earnings in one hour of the day (0–23) or one weekday (1 = Sunday … 7 = Saturday).
public struct TimeBucket: Equatable, Sendable, Identifiable {
    public var index: Int
    public var gross: Decimal = 0
    public var deliveries = 0
    /// Active hours that fell into this bucket.
    public var activeHours: Double = 0
    /// Distinct days that contributed.
    public var days = 0
    /// Gross per active hour for each contributing day (for confidence).
    public var dailyRates: [Double] = []

    public var id: Int { index }
    public var hourly: Decimal? {
        activeHours > 0.0001 ? DecimalMath.fromDouble(DecimalMath.double(gross) / activeHours, scale: 2) : nil
    }
}

public struct MerchantStats: Equatable, Sendable, Identifiable {
    public var key: String
    public var displayName: String
    public var deliveries = 0
    public var gross: Decimal = 0
    public var minutes: Decimal = 0
    public var grossWithMinutes: Decimal = 0
    public var waits: [Double] = []

    public var id: String { key }
    public var averagePay: Decimal? { deliveries > 0 ? gross / Decimal(deliveries) : nil }
    public var hourly: Decimal? { minutes > 0 ? grossWithMinutes * 60 / minutes : nil }
    public var averageWait: Double? { Stats.mean(waits) }
}

public struct WeekPoint: Equatable, Sendable, Identifiable {
    public var weekStart: Date
    public var gross: Decimal
    public var net: Decimal
    public var miles: Decimal
    public var id: Date { weekStart }
}

/// A personalized suggestion with the evidence behind it.
public struct Insight: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        case bestHours, bestDay, platform, slowMerchant, unpaidTime, lowPerMile, mileageClassification
    }

    public var kind: Kind
    public var title: String
    public var detail: String
    public var evidence: String
    public var confidence: InsightConfidence

    public var id: String { kind.rawValue + title }
}

/// Everything the Insights screen shows, computed from the driver's own records.
public struct AnalyticsReport: Equatable, Sendable {
    public var summary: ProfitSummary
    public var byHour: [TimeBucket]
    public var byWeekday: [TimeBucket]
    public var platforms: [PlatformTotal]
    public var merchants: [MerchantStats]
    public var weeks: [WeekPoint]
    public var averageWaitMinutes: Double?
    public var averageCompletionMinutes: Double?
    public var recommendations: [Insight]
    /// Why there are no recommendations yet, when there are none.
    public var insufficientDataMessage: String?
    public var distinctDays: Int

    /// Share of tracked miles that were business miles.
    public var businessMileShare: Double? {
        let total = summary.businessMiles + summary.personalMiles + summary.unclassifiedMiles
        guard total > 0 else { return nil }
        return DecimalMath.double(summary.businessMiles / total)
    }
}

public enum AnalyticsEngine {
    /// Minimum data before any recommendation is made.
    public static let minimumDeliveries = 15
    public static let minimumDays = 3

    public static func report(
        earnings: [EarningFact], trips: [TripFact], expenses: [ExpenseFact],
        settings: ProfitSettings, decision: DecisionSettings? = nil, interval: DateInterval,
        now: Date = Date(), calendar: Calendar = .current
    ) -> AnalyticsReport {
        let periodEarnings = earnings.filter { ProfitCalculator.contains(interval, $0.date) }
        let periodTrips = trips.filter { ProfitCalculator.contains(interval, $0.start) }
        let summary = ProfitCalculator.summary(
            earnings: earnings, trips: trips, expenses: expenses, settings: settings,
            interval: interval, now: now, calendar: calendar
        )
        let (hours, weekdays) = timeBuckets(earnings: periodEarnings, trips: periodTrips, now: now, calendar: calendar)
        let merchants = merchantStats(periodEarnings)
        let waits = periodEarnings.compactMap { $0.waitMinutes.map(DecimalMath.double) }
        let completions = periodEarnings.filter { $0.deliveryCount == 1 }.compactMap { $0.minutes.map(DecimalMath.double) }
        let days = Set(periodEarnings.map { dayKey($0.date, $0.timeZone, calendar) }).count

        var report = AnalyticsReport(
            summary: summary,
            byHour: hours,
            byWeekday: weekdays,
            platforms: ProfitCalculator.byPlatform(periodEarnings),
            merchants: merchants,
            weeks: weekly(earnings: earnings, trips: trips, expenses: expenses, settings: settings, interval: interval, now: now, calendar: calendar),
            averageWaitMinutes: Stats.mean(waits),
            averageCompletionMinutes: Stats.mean(completions),
            recommendations: [],
            insufficientDataMessage: nil,
            distinctDays: days
        )
        if summary.deliveries < minimumDeliveries || days < minimumDays {
            let needDeliveries = max(0, minimumDeliveries - summary.deliveries)
            let needDays = max(0, minimumDays - days)
            var parts: [String] = []
            if needDeliveries > 0 { parts.append("\(needDeliveries) more \(needDeliveries == 1 ? "delivery" : "deliveries")") }
            if needDays > 0 { parts.append("\(needDays) more \(needDays == 1 ? "day" : "days")") }
            report.insufficientDataMessage = "Not enough data for personalized recommendations yet. Log \(parts.joined(separator: " over ")) of work. So far: \(summary.deliveries) deliveries on \(days) \(days == 1 ? "day" : "days")."
            return report
        }
        report.recommendations = recommendations(report: report, settings: settings, decision: decision)
        if report.recommendations.isEmpty {
            report.insufficientDataMessage = "No clear pattern stands out in this period. Recommendations appear when one time, day or platform is reliably better than your average."
        }
        return report
    }

    // MARK: Buckets

    static func dayKey(_ date: Date, _ timeZone: TimeZone?, _ calendar: Calendar) -> Date {
        var cal = calendar
        if let timeZone { cal.timeZone = timeZone }
        return cal.startOfDay(for: date)
    }

    /// Splits active time across clock hours and weekdays. Active time comes from business
    /// trips; days without trips use the minutes typed on earnings, ending at the entry time.
    static func timeBuckets(earnings: [EarningFact], trips: [TripFact], now: Date, calendar: Calendar) -> ([TimeBucket], [TimeBucket]) {
        var hours = (0..<24).map { TimeBucket(index: $0) }
        var weekdays = (1...7).map { TimeBucket(index: $0) }
        // Per day: [hourIndex: (gross, activeHours)] for daily rates.
        var hourDay: [Int: [Date: (gross: Double, active: Double)]] = [:]
        var weekdayDay: [Int: [Date: (gross: Double, active: Double)]] = [:]

        func calendarFor(_ tz: TimeZone?) -> Calendar {
            var cal = calendar
            if let tz { cal.timeZone = tz }
            return cal
        }

        func addActive(from start: Date, to end: Date, tz: TimeZone?) {
            guard end > start else { return }
            let cal = calendarFor(tz)
            var cursor = start
            var guardCount = 0
            while cursor < end && guardCount < 24 * 40 {
                let hourStart = cal.dateInterval(of: .hour, for: cursor)?.start ?? cursor
                let hourEnd = cal.date(byAdding: .hour, value: 1, to: hourStart) ?? end
                let sliceEnd = min(end, hourEnd)
                let slice = sliceEnd.timeIntervalSince(cursor) / 3600
                let hour = cal.component(.hour, from: cursor)
                let weekday = cal.component(.weekday, from: cursor)
                let day = cal.startOfDay(for: cursor)
                hours[hour].activeHours += slice
                weekdays[weekday - 1].activeHours += slice
                hourDay[hour, default: [:]][day, default: (0, 0)].active += slice
                weekdayDay[weekday, default: [:]][day, default: (0, 0)].active += slice
                cursor = sliceEnd
                guardCount += 1
            }
        }

        var trackedDays = Set<Date>()
        for trip in trips where trip.purpose == .business {
            trackedDays.insert(dayKey(trip.start, trip.timeZone, calendar))
            addActive(from: trip.start, to: trip.end ?? now, tz: trip.timeZone)
        }
        for entry in earnings {
            let cal = calendarFor(entry.timeZone)
            let day = cal.startOfDay(for: entry.date)
            let hour = cal.component(.hour, from: entry.date)
            let weekday = cal.component(.weekday, from: entry.date)
            hours[hour].gross += entry.pay
            hours[hour].deliveries += entry.deliveryCount
            weekdays[weekday - 1].gross += entry.pay
            weekdays[weekday - 1].deliveries += entry.deliveryCount
            let pay = DecimalMath.double(entry.pay)
            hourDay[hour, default: [:]][day, default: (0, 0)].gross += pay
            weekdayDay[weekday, default: [:]][day, default: (0, 0)].gross += pay
            if !trackedDays.contains(day), let minutes = entry.minutes, minutes > 0 {
                let seconds = DecimalMath.double(minutes) * 60
                addActive(from: entry.date.addingTimeInterval(-seconds), to: entry.date, tz: entry.timeZone)
            }
        }
        for index in hours.indices {
            let perDay = hourDay[index] ?? [:]
            hours[index].days = perDay.count
            hours[index].dailyRates = perDay.values.filter { $0.active >= 0.25 }.map { $0.gross / $0.active }
        }
        for index in weekdays.indices {
            let perDay = weekdayDay[index + 1] ?? [:]
            weekdays[index].days = perDay.count
            weekdays[index].dailyRates = perDay.values.filter { $0.active >= 0.5 }.map { $0.gross / $0.active }
        }
        return (hours, weekdays)
    }

    static func merchantStats(_ earnings: [EarningFact]) -> [MerchantStats] {
        var stats: [String: MerchantStats] = [:]
        for entry in earnings where entry.deliveryCount == 1 && !entry.merchants.isEmpty {
            let share = entry.pay / Decimal(entry.merchants.count)
            for name in entry.merchants {
                let key = MerchantName.key(name)
                guard !key.isEmpty else { continue }
                var s = stats[key] ?? MerchantStats(key: key, displayName: name)
                s.deliveries += 1
                s.gross += share
                if let minutes = entry.minutes, minutes > 0 {
                    s.minutes += minutes / Decimal(entry.merchants.count)
                    s.grossWithMinutes += share
                }
                if let wait = entry.waitMinutes { s.waits.append(DecimalMath.double(wait)) }
                stats[key] = s
            }
        }
        return stats.values.sorted { $0.deliveries == $1.deliveries ? $0.displayName < $1.displayName : $0.deliveries > $1.deliveries }
    }

    static func weekly(
        earnings: [EarningFact], trips: [TripFact], expenses: [ExpenseFact], settings: ProfitSettings,
        interval: DateInterval, now: Date, calendar: Calendar
    ) -> [WeekPoint] {
        var points: [WeekPoint] = []
        guard var week = calendar.dateInterval(of: .weekOfYear, for: interval.start) else { return [] }
        var guardCount = 0
        while week.start < interval.end && guardCount < 600 {
            let clipped = DateInterval(start: max(week.start, interval.start), end: min(week.end, interval.end))
            let s = ProfitCalculator.summary(earnings: earnings, trips: trips, expenses: expenses, settings: settings, interval: clipped, now: now, calendar: calendar)
            points.append(WeekPoint(weekStart: week.start, gross: s.gross, net: s.estimatedNet, miles: s.businessMiles))
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week.start),
                  let nextWeek = calendar.dateInterval(of: .weekOfYear, for: next) else { break }
            week = nextWeek
            guardCount += 1
        }
        return points
    }

    // MARK: Recommendations

    /// Confidence from the number of independent days and how far above the average the
    /// bucket is, in standard errors (Welch's t against the other days).
    static func confidence(days: Int, t: Double?) -> InsightConfidence? {
        guard days >= 3, let t, t > 0 else { return nil }
        if days >= 8 && t >= 2.0 { return .high }
        if days >= 5 && t >= 1.3 { return .medium }
        if t >= 0.8 { return .low }
        return nil
    }

    static func recommendations(report: AnalyticsReport, settings: ProfitSettings, decision: DecisionSettings?) -> [Insight] {
        var result: [Insight] = []
        let summary = report.summary
        let overallHourly = summary.grossHourly.map(DecimalMath.double)

        // Best block of hours: the 3-hour (else 2-hour) window of hours the driver actually
        // works with the highest gross per active hour.
        if let overallHourly {
            var best: (start: Int, length: Int, rate: Double, hours: Double, rates: [Double], days: Int)?
            for length in [3, 2] where best == nil {
                for start in 0..<24 {
                    let window = (0..<length).map { report.byHour[(start + $0) % 24] }
                    // Every hour of the window must have been worked, so a window is never
                    // credited with one good hour next to empty ones.
                    guard window.allSatisfy({ $0.activeHours >= 1 }) else { continue }
                    let active = window.reduce(0) { $0 + $1.activeHours }
                    guard active >= 3 else { continue }
                    let gross = window.reduce(0.0) { $0 + DecimalMath.double($1.gross) }
                    let rate = gross / active
                    if rate > (best?.rate ?? 0) || (rate == best?.rate && active > (best?.hours ?? 0)) {
                        best = (start, length, rate, active, window.flatMap(\.dailyRates), window.map(\.days).max() ?? 0)
                    }
                }
            }
            if let best, best.rate >= overallHourly * 1.15 {
                let hoursInWindow = (0..<best.length).map { (best.start + $0) % 24 }
                let others = report.byHour.enumerated()
                    .filter { !hoursInWindow.contains($0.offset) }
                    .flatMap(\.element.dailyRates)
                if let level = confidence(days: best.days, t: Stats.welchT(best.rates, others)) {
                    let range = hourRange(best.start, length: best.length)
                    result.append(Insight(
                        kind: .bestHours,
                        title: "Your best hours: \(range)",
                        detail: "You earned \(Fmt.rate(Decimal(best.rate), unit: "hr")) per active hour from \(range), versus \(Fmt.rate(Decimal(overallHourly), unit: "hr")) overall.",
                        evidence: "\(String(format: "%.1f", best.hours)) active hours on \(best.days) days in this period.",
                        confidence: level
                    ))
                }
            }

            // Best weekday.
            let candidates = report.byWeekday.filter { $0.activeHours >= 3 && $0.days >= 3 }
            if let bestDay = candidates.max(by: { DecimalMath.double($0.hourly ?? 0) < DecimalMath.double($1.hourly ?? 0) }),
               let rate = bestDay.hourly.map(DecimalMath.double), rate >= overallHourly * 1.15 {
                let others = report.byWeekday.filter { $0.index != bestDay.index }.flatMap(\.dailyRates)
                if let level = confidence(days: bestDay.days, t: Stats.welchT(bestDay.dailyRates, others)) {
                    let name = weekdayName(bestDay.index)
                    result.append(Insight(
                        kind: .bestDay,
                        title: "\(name)s pay best",
                        detail: "\(name)s averaged \(Fmt.rate(Decimal(rate), unit: "hr")) per active hour, versus \(Fmt.rate(Decimal(overallHourly), unit: "hr")) overall.",
                        evidence: "\(bestDay.days) \(name)s, \(String(format: "%.1f", bestDay.activeHours)) active hours.",
                        confidence: level
                    ))
                }
            }
        }

        // Platform comparison (needs minutes on entries).
        let comparable = report.platforms.filter { $0.deliveries >= 10 && $0.minutes >= 180 }
        if comparable.count >= 2 {
            let sorted = comparable.sorted { DecimalMath.double($0.hourly ?? 0) > DecimalMath.double($1.hourly ?? 0) }
            if let top = sorted.first, let second = sorted.dropFirst().first,
               let a = top.hourly, let b = second.hourly, DecimalMath.double(a) >= DecimalMath.double(b) * 1.1 {
                let deliveries = min(top.deliveries, second.deliveries)
                result.append(Insight(
                    kind: .platform,
                    title: "\(top.platform.displayName) paid more per hour",
                    detail: "\(top.platform.displayName): \(Fmt.rate(a, unit: "hr")) · \(second.platform.displayName): \(Fmt.rate(b, unit: "hr")), based on the minutes you logged.",
                    evidence: "\(top.deliveries) and \(second.deliveries) deliveries with times.",
                    confidence: deliveries >= 30 ? .high : deliveries >= 15 ? .medium : .low
                ))
            }
        }

        // Slow merchants.
        let slow = report.merchants.filter { $0.waits.count >= 3 && ($0.averageWait ?? 0) >= 12 }
            .sorted { ($0.averageWait ?? 0) > ($1.averageWait ?? 0) }
        if let worst = slow.first, let wait = worst.averageWait {
            result.append(Insight(
                kind: .slowMerchant,
                title: "Long waits at \(worst.displayName)",
                detail: "You waited \(Int(wait.rounded())) minutes on average there. Consider marking it Slow or Avoid in Restaurants.",
                evidence: "\(worst.waits.count) recorded waits.",
                confidence: worst.waits.count >= 8 ? .high : worst.waits.count >= 5 ? .medium : .low
            ))
        }

        // Unpaid time between deliveries.
        if let unpaid = summary.unpaidMinutes, summary.activeMinutes >= 300 {
            let share = DecimalMath.double(unpaid / summary.activeMinutes)
            if share >= 0.4 {
                result.append(Insight(
                    kind: .unpaidTime,
                    title: "\(Fmt.percent(share)) of active time was between deliveries",
                    detail: "Time waiting for offers or driving back is unpaid. Your best hours and areas may help cut it.",
                    evidence: "\(Fmt.minutes(summary.activeMinutes)) active, \(Fmt.minutes(summary.deliveryMinutes)) on deliveries.",
                    confidence: summary.activeMinutes >= 1200 ? .high : .medium
                ))
            }
        }

        // Per-mile below the driver's minimum.
        if let decision, let perMile = summary.grossPerMile, summary.businessMiles >= 50, perMile < decision.minimumPayoutPerMile {
            result.append(Insight(
                kind: .lowPerMile,
                title: "Earnings per mile under your minimum",
                detail: "You averaged \(Fmt.rate(perMile, unit: "mi")) over your business miles, under your \(Fmt.rate(decision.minimumPayoutPerMile, unit: "mi")) minimum. Long return drives and unpaid miles lower it.",
                evidence: "\(Fmt.miles(summary.businessMiles)) business miles.",
                confidence: summary.businessMiles >= 200 ? .high : .medium
            ))
        }

        // Unclassified miles.
        if summary.unclassifiedMiles >= 10 {
            result.append(Insight(
                kind: .mileageClassification,
                title: "Classify \(Fmt.miles(summary.unclassifiedMiles))",
                detail: "Some trips are not marked business or personal, so they are left out of your business miles and estimated costs.",
                evidence: "From trips in this period.",
                confidence: .high
            ))
        }
        return result.sorted { $0.confidence > $1.confidence }
    }

    public static func hourRange(_ start: Int, length: Int) -> String {
        "\(hourLabel(start))–\(hourLabel((start + length) % 24))"
    }

    public static func hourLabel(_ hour: Int) -> String {
        let h = ((hour % 24) + 24) % 24
        if h == 0 { return "12 AM" }
        if h == 12 { return "12 PM" }
        return h < 12 ? "\(h) AM" : "\(h - 12) PM"
    }

    public static func weekdayName(_ index: Int) -> String {
        ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][max(1, min(7, index)) - 1]
    }
}
