import Foundation

/// The driver's goals and limits. Every goal is optional (`nil` = not set).
public struct GoalSettings: Codable, Equatable, Sendable {
    public var dailyEarnings: Decimal? = 150
    public var weeklyEarnings: Decimal?
    public var monthlyEarnings: Decimal?
    public var dailyNetProfit: Decimal?
    public var weeklyNetProfit: Decimal?
    /// Minimum gross per business mile for a day.
    public var minimumPerMile: Decimal?
    /// Minimum gross per active hour for a day.
    public var minimumHourly: Decimal?
    /// Healthy limits: a reminder when reached, never a block.
    public var maximumDailyMiles: Decimal?
    public var maximumDailyHours: Decimal?
    /// Percent of estimated net profit to set aside (taxes, savings).
    public var setAsidePercent: Decimal?
    /// Amount to set aside per month.
    public var monthlySetAsideTarget: Decimal?
    public var notificationsEnabled = true

    public init() {}

    enum CodingKeys: String, CodingKey {
        case dailyEarnings, weeklyEarnings, monthlyEarnings, dailyNetProfit, weeklyNetProfit, minimumPerMile, minimumHourly
        case maximumDailyMiles, maximumDailyHours, setAsidePercent, monthlySetAsideTarget, notificationsEnabled, hasDailyEarnings
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func positive(_ key: CodingKeys) -> Decimal? { c.optionalDecimal(key).flatMap { $0 > 0 ? $0 : nil } }
        // `dailyEarnings` defaults to 150 only when the key was never written.
        let hasDaily = c.value(Bool.self, .hasDailyEarnings, default: false)
        dailyEarnings = hasDaily ? positive(.dailyEarnings) : (positive(.dailyEarnings) ?? 150)
        weeklyEarnings = positive(.weeklyEarnings)
        monthlyEarnings = positive(.monthlyEarnings)
        dailyNetProfit = positive(.dailyNetProfit)
        weeklyNetProfit = positive(.weeklyNetProfit)
        minimumPerMile = positive(.minimumPerMile)
        minimumHourly = positive(.minimumHourly)
        maximumDailyMiles = positive(.maximumDailyMiles)
        maximumDailyHours = positive(.maximumDailyHours)
        setAsidePercent = positive(.setAsidePercent).map { min($0, 100) }
        monthlySetAsideTarget = positive(.monthlySetAsideTarget)
        notificationsEnabled = c.value(Bool.self, .notificationsEnabled, default: true)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(true, forKey: .hasDailyEarnings)
        try c.encodeDecimalIfPresent(dailyEarnings, forKey: .dailyEarnings)
        try c.encodeDecimalIfPresent(weeklyEarnings, forKey: .weeklyEarnings)
        try c.encodeDecimalIfPresent(monthlyEarnings, forKey: .monthlyEarnings)
        try c.encodeDecimalIfPresent(dailyNetProfit, forKey: .dailyNetProfit)
        try c.encodeDecimalIfPresent(weeklyNetProfit, forKey: .weeklyNetProfit)
        try c.encodeDecimalIfPresent(minimumPerMile, forKey: .minimumPerMile)
        try c.encodeDecimalIfPresent(minimumHourly, forKey: .minimumHourly)
        try c.encodeDecimalIfPresent(maximumDailyMiles, forKey: .maximumDailyMiles)
        try c.encodeDecimalIfPresent(maximumDailyHours, forKey: .maximumDailyHours)
        try c.encodeDecimalIfPresent(setAsidePercent, forKey: .setAsidePercent)
        try c.encodeDecimalIfPresent(monthlySetAsideTarget, forKey: .monthlySetAsideTarget)
        try c.encode(notificationsEnabled, forKey: .notificationsEnabled)
    }
}

public enum GoalKind: String, CaseIterable, Sendable, Identifiable {
    case dailyEarnings, weeklyEarnings, monthlyEarnings, dailyNetProfit, weeklyNetProfit
    case minimumPerMile, minimumHourly, maximumDailyMiles, maximumDailyHours, setAside

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dailyEarnings: return "Today's earnings"
        case .weeklyEarnings: return "This week's earnings"
        case .monthlyEarnings: return "This month's earnings"
        case .dailyNetProfit: return "Today's est. net"
        case .weeklyNetProfit: return "This week's est. net"
        case .minimumPerMile: return "Today's $ per mile"
        case .minimumHourly: return "Today's $ per hour"
        case .maximumDailyMiles: return "Miles today"
        case .maximumDailyHours: return "Hours today"
        case .setAside: return "Set aside this month"
        }
    }

    /// Limits are "stay under", the rest are "reach".
    public var isLimit: Bool { self == .maximumDailyMiles || self == .maximumDailyHours }
    /// Rate goals compare an average, not a running total.
    public var isRate: Bool { self == .minimumPerMile || self == .minimumHourly }
}

public struct GoalProgress: Equatable, Sendable, Identifiable {
    public enum Status: Equatable, Sendable {
        case inProgress, reached, overLimit, belowMinimum, aboveMinimum, noData
    }

    public var kind: GoalKind
    public var current: Decimal
    public var target: Decimal
    public var status: Status

    public var id: String { kind.rawValue }

    /// 0…1 for progress bars.
    public var fraction: Double {
        guard target > 0 else { return 0 }
        return min(1, max(0, DecimalMath.double(current / target)))
    }

    public var formattedCurrent: String { GoalProgress.format(current, kind) }
    public var formattedTarget: String { GoalProgress.format(target, kind) }

    static func format(_ value: Decimal, _ kind: GoalKind) -> String {
        switch kind {
        case .minimumPerMile: return Fmt.rate(value, unit: "mi")
        case .minimumHourly: return Fmt.rate(value, unit: "hr")
        case .maximumDailyMiles: return Fmt.miles(value)
        case .maximumDailyHours: return Fmt.decimalNumber(value, minFraction: 0, maxFraction: 1) + " hr"
        default: return Fmt.money(value)
        }
    }
}

public enum GoalEvaluator {
    public static func progress(goals: GoalSettings, today: ProfitSummary, week: ProfitSummary, month: ProfitSummary) -> [GoalProgress] {
        var result: [GoalProgress] = []
        func reach(_ kind: GoalKind, _ current: Decimal, _ target: Decimal?) {
            guard let target, target > 0 else { return }
            result.append(GoalProgress(kind: kind, current: current, target: target, status: current >= target ? .reached : .inProgress))
        }
        func limit(_ kind: GoalKind, _ current: Decimal, _ target: Decimal?) {
            guard let target, target > 0 else { return }
            result.append(GoalProgress(kind: kind, current: current, target: target, status: current >= target ? .overLimit : .inProgress))
        }
        func minimum(_ kind: GoalKind, _ current: Decimal?, _ target: Decimal?) {
            guard let target, target > 0 else { return }
            guard let current else {
                result.append(GoalProgress(kind: kind, current: 0, target: target, status: .noData))
                return
            }
            result.append(GoalProgress(kind: kind, current: current, target: target, status: current >= target ? .aboveMinimum : .belowMinimum))
        }
        reach(.dailyEarnings, today.gross, goals.dailyEarnings)
        reach(.weeklyEarnings, week.gross, goals.weeklyEarnings)
        reach(.monthlyEarnings, month.gross, goals.monthlyEarnings)
        reach(.dailyNetProfit, today.estimatedNet, goals.dailyNetProfit)
        reach(.weeklyNetProfit, week.estimatedNet, goals.weeklyNetProfit)
        minimum(.minimumPerMile, today.grossPerMile, goals.minimumPerMile)
        minimum(.minimumHourly, today.grossHourly, goals.minimumHourly)
        limit(.maximumDailyMiles, today.businessMiles + today.unclassifiedMiles, goals.maximumDailyMiles)
        limit(.maximumDailyHours, today.activeHours, goals.maximumDailyHours)
        if let percent = goals.setAsidePercent, let target = goals.monthlySetAsideTarget {
            let suggested = DecimalMath.round(max(0, month.estimatedNet) * percent / 100, scale: 2)
            result.append(GoalProgress(kind: .setAside, current: suggested, target: target, status: suggested >= target ? .reached : .inProgress))
        }
        return result
    }

    /// Suggested amount to set aside from a period's estimated net.
    public static func suggestedSetAside(net: Decimal, percent: Decimal?) -> Decimal? {
        guard let percent, percent > 0 else { return nil }
        return DecimalMath.round(max(0, net) * percent / 100, scale: 2)
    }
}

/// Remembers which goal milestones were already announced, so each is celebrated once
/// per day (or week, or month).
public struct MilestoneLedger: Codable, Equatable, Sendable {
    public private(set) var announced: [String: [String]] = [:]

    public init() {}

    public struct Milestone: Equatable, Sendable {
        public var kind: GoalKind
        public var message: String
    }

    /// Milestones newly reached in `progress`. `periodKeys` maps a goal to the period it
    /// belongs to (e.g. "2026-12-04" for daily goals).
    public mutating func newMilestones(_ progress: [GoalProgress], periodKey: (GoalKind) -> String) -> [Milestone] {
        var result: [Milestone] = []
        for item in progress {
            let message: String
            switch (item.kind, item.status) {
            case (.dailyEarnings, .reached), (.weeklyEarnings, .reached), (.monthlyEarnings, .reached),
                 (.dailyNetProfit, .reached), (.weeklyNetProfit, .reached):
                message = "\(item.kind.title) goal reached: \(item.formattedCurrent) of \(item.formattedTarget)."
            case (.maximumDailyMiles, .overLimit):
                message = "You've driven \(item.formattedCurrent) today, your limit is \(item.formattedTarget). Consider a break."
            case (.maximumDailyHours, .overLimit):
                message = "You've been active \(item.formattedCurrent) today, your limit is \(item.formattedTarget). Consider calling it a day."
            default:
                continue
            }
            let key = periodKey(item.kind)
            var seen = announced[key] ?? []
            guard !seen.contains(item.kind.rawValue) else { continue }
            seen.append(item.kind.rawValue)
            announced[key] = seen
            result.append(Milestone(kind: item.kind, message: message))
        }
        // Keep the ledger small.
        if announced.count > 120 {
            for key in announced.keys.sorted().prefix(announced.count - 120) { announced[key] = nil }
        }
        return result
    }
}

/// Personal bests from the daily history.
public struct PersonalRecords: Equatable, Sendable {
    public struct Record: Equatable, Sendable {
        public var day: Date
        public var value: Decimal
    }

    public var bestDayGross: Record?
    public var bestDayNet: Record?
    public var mostDeliveries: (day: Date, count: Int)?
    public var bestHourly: Record?
    public var bestPerMile: Record?
    public var bestWeekGross: Record?
    /// Consecutive worked days that reached the daily goal, ending with the last worked day.
    public var currentGoalStreak = 0
    public var longestGoalStreak = 0

    /// No records yet.
    public init() {}

    public static func == (lhs: PersonalRecords, rhs: PersonalRecords) -> Bool {
        lhs.bestDayGross == rhs.bestDayGross && lhs.bestDayNet == rhs.bestDayNet
            && lhs.mostDeliveries?.day == rhs.mostDeliveries?.day && lhs.mostDeliveries?.count == rhs.mostDeliveries?.count
            && lhs.bestHourly == rhs.bestHourly && lhs.bestPerMile == rhs.bestPerMile && lhs.bestWeekGross == rhs.bestWeekGross
            && lhs.currentGoalStreak == rhs.currentGoalStreak && lhs.longestGoalStreak == rhs.longestGoalStreak
    }

    /// - Parameter days: daily summaries in chronological order.
    public static func compute(days: [DayProfit], dailyGoal: Decimal?, calendar: Calendar = .current) -> PersonalRecords {
        var records = PersonalRecords()
        var weekTotals: [Date: Decimal] = [:]
        var streak = 0
        for day in days.sorted(by: { $0.day < $1.day }) {
            let s = day.summary
            guard s.entries > 0 else { continue }
            if s.gross > (records.bestDayGross?.value ?? -1) { records.bestDayGross = Record(day: day.day, value: s.gross) }
            if s.estimatedNet > (records.bestDayNet?.value ?? Decimal(Int.min)) { records.bestDayNet = Record(day: day.day, value: s.estimatedNet) }
            if s.deliveries > (records.mostDeliveries?.count ?? 0) { records.mostDeliveries = (day.day, s.deliveries) }
            // Rates only count on days with at least an hour / 10 miles, to avoid tiny-sample flukes.
            if let hourly = s.grossHourly, s.activeMinutes >= 60, hourly > (records.bestHourly?.value ?? 0) {
                records.bestHourly = Record(day: day.day, value: hourly)
            }
            if let perMile = s.grossPerMile, s.businessMiles >= 10, perMile > (records.bestPerMile?.value ?? 0) {
                records.bestPerMile = Record(day: day.day, value: perMile)
            }
            if let week = calendar.dateInterval(of: .weekOfYear, for: day.day)?.start {
                weekTotals[week, default: 0] += s.gross
            }
            if let goal = dailyGoal, goal > 0 {
                streak = s.gross >= goal ? streak + 1 : 0
                records.longestGoalStreak = max(records.longestGoalStreak, streak)
            }
        }
        records.currentGoalStreak = streak
        if let best = weekTotals.max(by: { $0.value < $1.value }), best.value > 0 {
            records.bestWeekGross = Record(day: best.key, value: best.value)
        }
        return records
    }
}

/// Last week compared with the week before.
public struct WeeklySummary: Equatable, Sendable {
    public var week: DateInterval
    public var current: ProfitSummary
    public var previous: ProfitSummary
    public var bestDay: DayProfit?
    public var daysGoalReached: Int
    public var daysWorked: Int

    public static func make(
        weekContaining date: Date, earnings: [EarningFact], trips: [TripFact], expenses: [ExpenseFact],
        settings: ProfitSettings, now: Date = Date(), calendar: Calendar = .current
    ) -> WeeklySummary {
        let week = ReportPeriod.week(date).interval(calendar: calendar)
        let previousWeek = ReportPeriod.week(date).previous(calendar: calendar).interval(calendar: calendar)
        let current = ProfitCalculator.summary(earnings: earnings, trips: trips, expenses: expenses, settings: settings, interval: week, now: now, calendar: calendar)
        let previous = ProfitCalculator.summary(earnings: earnings, trips: trips, expenses: expenses, settings: settings, interval: previousWeek, now: now, calendar: calendar)
        let days = ProfitCalculator.dailySeries(earnings: earnings, trips: trips, expenses: expenses, settings: settings, interval: week, now: now, calendar: calendar)
        let worked = days.filter { $0.summary.entries > 0 }
        let goal = settings.goals.dailyEarnings
        return WeeklySummary(
            week: week, current: current, previous: previous,
            bestDay: worked.max { $0.summary.gross < $1.summary.gross },
            daysGoalReached: goal.map { g in worked.filter { $0.summary.gross >= g }.count } ?? 0,
            daysWorked: worked.count
        )
    }

    /// Relative change, e.g. 0.12 for +12%; `nil` when there is nothing to compare.
    public static func change(_ current: Decimal, _ previous: Decimal) -> Double? {
        guard previous > 0 else { return nil }
        return DecimalMath.double((current - previous) / previous)
    }
}
