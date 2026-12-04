import Foundation

/// Earnings the driver recorded: one delivery, or a summary of several (`deliveryCount`).
public struct EarningFact: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var date: Date
    public var platform: PlatformRef
    /// Total paid for the entry, tips included.
    public var pay: Decimal
    /// The part of `pay` that was tips, when known.
    public var tips: Decimal?
    public var deliveryCount: Int
    /// Active minutes for the entry, when known.
    public var minutes: Decimal?
    /// Miles typed on the entry. Only used for days without tracked trips.
    public var miles: Decimal?
    public var merchants: [String]
    /// Wait at the restaurant(s), when recorded.
    public var waitMinutes: Decimal?
    /// Where the driver was when logging it (completed-delivery location).
    public var location: GeoPoint?
    /// Time zone the entry was recorded in; hour-of-day statistics use it.
    public var timeZone: TimeZone?
    /// Linked analyzed offer, when the delivery came from one.
    public var offerID: UUID?

    public init(
        id: UUID = UUID(), date: Date, platform: PlatformRef = .doordash, pay: Decimal, tips: Decimal? = nil,
        deliveryCount: Int = 1, minutes: Decimal? = nil, miles: Decimal? = nil, merchants: [String] = [],
        waitMinutes: Decimal? = nil, location: GeoPoint? = nil, timeZone: TimeZone? = nil, offerID: UUID? = nil
    ) {
        self.id = id
        self.date = date
        self.platform = platform
        self.pay = pay
        self.tips = tips
        self.deliveryCount = max(1, deliveryCount)
        self.minutes = minutes
        self.miles = miles
        self.merchants = merchants
        self.waitMinutes = waitMinutes
        self.location = location
        self.timeZone = timeZone
        self.offerID = offerID
    }
}

/// A tracked (or manually entered) trip.
public struct TripFact: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var start: Date
    /// `nil` while the trip is still running.
    public var end: Date?
    public var miles: Decimal
    public var purpose: TripPurpose
    public var timeZone: TimeZone?

    public init(id: UUID = UUID(), start: Date, end: Date?, miles: Decimal, purpose: TripPurpose, timeZone: TimeZone? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.miles = max(0, miles)
        self.purpose = purpose
        self.timeZone = timeZone
    }

    /// Minutes from start to end (or to `now` for a running trip).
    public func minutes(now: Date) -> Decimal {
        let seconds = max(0, (end ?? now).timeIntervalSince(start))
        return DecimalMath.fromDouble(seconds / 60, scale: 2) ?? 0
    }
}

public struct ExpenseFact: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var date: Date
    public var category: ExpenseCategory
    public var amount: Decimal

    public init(id: UUID = UUID(), date: Date, category: ExpenseCategory, amount: Decimal) {
        self.id = id
        self.date = date
        self.category = category
        self.amount = max(0, amount)
    }
}

/// Where a period's business miles came from.
public enum MilesSource: String, Equatable, Sendable {
    /// No miles at all.
    case none
    /// Tracked trips only.
    case tracked
    /// Miles typed on earnings only.
    case reported
    /// Tracked on some days, typed on others.
    case mixed
}

/// Money, miles and time for a period. Three kinds of figure are kept apart:
/// - **estimated** profit (gross minus estimated and recorded costs),
/// - **recorded** expenses (what the driver entered),
/// - the **estimated mileage deduction** (business miles × the driver's tax rate).
public struct ProfitSummary: Equatable, Sendable {
    public var interval: DateInterval
    public var gross: Decimal = 0
    public var tips: Decimal = 0
    public var deliveries = 0
    public var entries = 0
    public var businessMiles: Decimal = 0
    public var personalMiles: Decimal = 0
    public var unclassifiedMiles: Decimal = 0
    public var milesSource: MilesSource = .none
    /// Active (working) minutes: business trip time, or typed minutes on days without trips.
    public var activeMinutes: Decimal = 0
    /// Minutes recorded on earnings (time spent on deliveries).
    public var deliveryMinutes: Decimal = 0
    /// Business miles × operating cost per mile (per-mile method only).
    public var estimatedVehicleCost: Decimal = 0
    /// Every recorded expense in the period.
    public var recordedExpenses: Decimal = 0
    /// Recorded expenses subtracted in estimated net.
    public var expensesInNet: Decimal = 0
    /// Recorded expenses not subtracted because the per-mile estimate covers them.
    public var expensesCoveredByEstimate: Decimal = 0
    public var parkingAndTolls: Decimal = 0
    /// Business miles × the configured rate; `nil` when no rate is set.
    public var mileageDeductionEstimate: Decimal?
    public var daysWorked = 0

    public init(interval: DateInterval) {
        self.interval = interval
    }

    public var estimatedNet: Decimal { gross - estimatedVehicleCost - expensesInNet }
    public var activeHours: Decimal { activeMinutes / 60 }

    public var grossPerMile: Decimal? { businessMiles > 0 ? gross / businessMiles : nil }
    public var netPerMile: Decimal? { businessMiles > 0 ? estimatedNet / businessMiles : nil }
    public var grossHourly: Decimal? { activeMinutes > 0 ? gross * 60 / activeMinutes : nil }
    public var netHourly: Decimal? { activeMinutes > 0 ? estimatedNet * 60 / activeMinutes : nil }
    public var averagePerDelivery: Decimal? { deliveries > 0 ? gross / Decimal(deliveries) : nil }

    /// Active minutes not spent on deliveries (only when both are known).
    public var unpaidMinutes: Decimal? {
        guard activeMinutes > 0, deliveryMinutes > 0 else { return nil }
        return max(0, activeMinutes - deliveryMinutes)
    }

    public var hasActivity: Bool { entries > 0 || businessMiles > 0 || recordedExpenses > 0 || activeMinutes > 0 }
}

/// Totals for one platform.
public struct PlatformTotal: Equatable, Sendable, Identifiable {
    public var platform: PlatformRef
    public var gross: Decimal
    public var tips: Decimal
    public var deliveries: Int
    /// Minutes recorded on this platform's entries (entries without minutes are left out
    /// of `hourly`).
    public var minutes: Decimal
    public var grossWithMinutes: Decimal
    public var miles: Decimal

    public var id: String { platform.groupKey }
    public var averagePerDelivery: Decimal? { deliveries > 0 ? gross / Decimal(deliveries) : nil }
    public var hourly: Decimal? { minutes > 0 ? grossWithMinutes * 60 / minutes : nil }
}

/// One day of a daily series (charts, records).
public struct DayProfit: Equatable, Sendable, Identifiable {
    public var day: Date
    public var summary: ProfitSummary
    public var id: Date { day }
}

public enum ProfitCalculator {
    /// Summary for `interval`. Trips are attributed to the day they start; tracked miles
    /// take priority over miles typed on earnings for the same day, so miles are never
    /// counted twice.
    public static func summary(
        earnings: [EarningFact], trips: [TripFact], expenses: [ExpenseFact],
        settings: ProfitSettings, interval: DateInterval, now: Date = Date(), calendar: Calendar = .current
    ) -> ProfitSummary {
        var result = ProfitSummary(interval: interval)
        let periodEarnings = earnings.filter { contains(interval, $0.date) }
        let periodTrips = trips.filter { contains(interval, $0.start) }
        let periodExpenses = expenses.filter { contains(interval, $0.date) }

        var workedDays = Set<Date>()
        var trackedDays = Set<Date>()
        var businessMinutesByDay: [Date: Decimal] = [:]
        for trip in periodTrips {
            let day = calendar.startOfDay(for: trip.start)
            switch trip.purpose {
            case .business:
                result.businessMiles += trip.miles
                businessMinutesByDay[day, default: 0] += trip.minutes(now: now)
                trackedDays.insert(day)
                workedDays.insert(day)
            case .personal:
                result.personalMiles += trip.miles
            case .unclassified:
                result.unclassifiedMiles += trip.miles
            }
        }

        var reportedMiles: Decimal = 0
        var typedMinutesWithoutTrips: Decimal = 0
        for entry in periodEarnings {
            let day = calendar.startOfDay(for: entry.date)
            workedDays.insert(day)
            result.gross += entry.pay
            result.tips += entry.tips ?? 0
            result.deliveries += entry.deliveryCount
            result.entries += 1
            if let minutes = entry.minutes, minutes > 0 {
                result.deliveryMinutes += minutes
                if !trackedDays.contains(day) { typedMinutesWithoutTrips += minutes }
            }
            if let miles = entry.miles, miles > 0, !trackedDays.contains(day) {
                reportedMiles += miles
            }
        }
        result.businessMiles += reportedMiles
        result.activeMinutes = businessMinutesByDay.values.reduce(0, +) + typedMinutesWithoutTrips
        switch (trackedDays.isEmpty, reportedMiles > 0) {
        case (true, false): result.milesSource = result.businessMiles > 0 ? .tracked : .none
        case (true, true): result.milesSource = .reported
        case (false, false): result.milesSource = .tracked
        case (false, true): result.milesSource = .mixed
        }
        result.daysWorked = workedDays.count

        for expense in periodExpenses {
            result.recordedExpenses += expense.amount
            if expense.category == .parkingTolls { result.parkingAndTolls += expense.amount }
            if settings.netMethod == .perMileEstimate && settings.vehicle.covers(expense.category) {
                result.expensesCoveredByEstimate += expense.amount
            } else {
                result.expensesInNet += expense.amount
            }
        }
        if settings.netMethod == .perMileEstimate {
            result.estimatedVehicleCost = DecimalMath.round(result.businessMiles * settings.vehicle.operatingCostPerMile, scale: 2)
        }
        if let rate = settings.tax.mileageRate {
            result.mileageDeductionEstimate = DecimalMath.round(result.businessMiles * rate, scale: 2)
        }
        return result
    }

    /// One summary per calendar day in `interval` (days without activity included).
    public static func dailySeries(
        earnings: [EarningFact], trips: [TripFact], expenses: [ExpenseFact],
        settings: ProfitSettings, interval: DateInterval, now: Date = Date(), calendar: Calendar = .current
    ) -> [DayProfit] {
        var days: [DayProfit] = []
        var day = calendar.startOfDay(for: interval.start)
        var guardCount = 0
        while day < interval.end && guardCount < 3660 {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            let dayInterval = DateInterval(start: day, end: next)
            days.append(DayProfit(day: day, summary: summary(
                earnings: earnings, trips: trips, expenses: expenses, settings: settings,
                interval: dayInterval, now: now, calendar: calendar
            )))
            day = next
            guardCount += 1
        }
        return days
    }

    public static func byPlatform(_ earnings: [EarningFact], interval: DateInterval? = nil) -> [PlatformTotal] {
        var totals: [String: PlatformTotal] = [:]
        for entry in earnings where interval.map({ contains($0, entry.date) }) ?? true {
            let key = entry.platform.groupKey
            var total = totals[key] ?? PlatformTotal(platform: entry.platform, gross: 0, tips: 0, deliveries: 0, minutes: 0, grossWithMinutes: 0, miles: 0)
            total.gross += entry.pay
            total.tips += entry.tips ?? 0
            total.deliveries += entry.deliveryCount
            if let minutes = entry.minutes, minutes > 0 {
                total.minutes += minutes
                total.grossWithMinutes += entry.pay
            }
            total.miles += entry.miles ?? 0
            totals[key] = total
        }
        return totals.values.sorted { $0.gross == $1.gross ? $0.platform.displayName < $1.platform.displayName : $0.gross > $1.gross }
    }

    public static func expensesByCategory(_ expenses: [ExpenseFact], interval: DateInterval? = nil) -> [(category: ExpenseCategory, amount: Decimal)] {
        var totals: [ExpenseCategory: Decimal] = [:]
        for expense in expenses where interval.map({ contains($0, expense.date) }) ?? true {
            totals[expense.category, default: 0] += expense.amount
        }
        return ExpenseCategory.allCases.compactMap { category in
            totals[category].map { (category, $0) }
        }
    }

    /// `DateInterval.contains` includes the end; periods here are half-open [start, end).
    static func contains(_ interval: DateInterval, _ date: Date) -> Bool {
        date >= interval.start && date < interval.end
    }
}
