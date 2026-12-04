import Foundation

/// A reporting period. Weeks follow the calendar's first weekday.
public enum ReportPeriod: Hashable, Sendable {
    case day(Date)
    case week(Date)
    case month(Date)
    case year(Date)
    case custom(DateInterval)

    public enum Kind: String, CaseIterable, Sendable, Identifiable {
        case day, week, month, year, custom
        public var id: String { rawValue }
        public var title: String { rawValue.capitalized }
    }

    public var kind: Kind {
        switch self {
        case .day: return .day
        case .week: return .week
        case .month: return .month
        case .year: return .year
        case .custom: return .custom
        }
    }

    public static func make(_ kind: Kind, containing date: Date, custom: DateInterval? = nil) -> ReportPeriod {
        switch kind {
        case .day: return .day(date)
        case .week: return .week(date)
        case .month: return .month(date)
        case .year: return .year(date)
        case .custom: return .custom(custom ?? DateInterval(start: date, duration: 86_400))
        }
    }

    public func interval(calendar: Calendar = .current) -> DateInterval {
        func component(_ c: Calendar.Component, _ date: Date) -> DateInterval {
            calendar.dateInterval(of: c, for: date) ?? DateInterval(start: calendar.startOfDay(for: date), duration: 86_400)
        }
        switch self {
        case .day(let d): return component(.day, d)
        case .week(let d): return component(.weekOfYear, d)
        case .month(let d): return component(.month, d)
        case .year(let d): return component(.year, d)
        case .custom(let range):
            // Whole days, end day included.
            let start = calendar.startOfDay(for: range.start)
            let lastDay = calendar.startOfDay(for: max(range.start, range.end))
            let end = calendar.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay.addingTimeInterval(86_400)
            return DateInterval(start: start, end: max(end, start.addingTimeInterval(1)))
        }
    }

    /// The period before this one (same length).
    public func previous(calendar: Calendar = .current) -> ReportPeriod {
        let current = interval(calendar: calendar)
        let before = current.start.addingTimeInterval(-1)
        switch self {
        case .day: return .day(before)
        case .week: return .week(before)
        case .month: return .month(before)
        case .year: return .year(before)
        case .custom:
            let days = calendar.dateComponents([.day], from: current.start, to: current.end).day ?? 1
            let start = calendar.date(byAdding: .day, value: -days, to: current.start) ?? current.start
            let endDay = calendar.date(byAdding: .day, value: -1, to: current.start) ?? current.start
            return .custom(DateInterval(start: start, end: max(start, endDay)))
        }
    }

    public func title(calendar: Calendar = .current) -> String {
        let range = interval(calendar: calendar)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        switch self {
        case .day:
            formatter.dateFormat = "EEE, MMM d, yyyy"
            return formatter.string(from: range.start)
        case .week, .custom:
            formatter.dateFormat = "MMM d, yyyy"
            let last = range.end.addingTimeInterval(-1)
            return formatter.string(from: range.start) + " – " + formatter.string(from: last)
        case .month:
            formatter.dateFormat = "MMMM yyyy"
            return formatter.string(from: range.start)
        case .year:
            formatter.dateFormat = "yyyy"
            return formatter.string(from: range.start)
        }
    }
}

/// RFC 4180 CSV. Text fields that a spreadsheet would treat as a formula are prefixed
/// with an apostrophe (CSV injection protection); numbers are written as plain numbers.
public enum CSV {
    public static func field(_ text: String) -> String {
        var value = text
        if let first = value.first, "=+-@\t\r".contains(first) {
            value = "'" + value
        }
        if value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    public static func number(_ value: Decimal, scale: Int = 2) -> String {
        let rounded = DecimalMath.round(value, scale: scale)
        return Fmt.decimalNumber(rounded, minFraction: scale, maxFraction: scale).replacingOccurrences(of: ",", with: "")
    }

    public static func number(_ value: Decimal?, scale: Int = 2) -> String {
        value.map { number($0, scale: scale) } ?? ""
    }

    public static func row(_ fields: [String]) -> String {
        fields.joined(separator: ",")
    }

    /// Header and rows joined with CRLF, as RFC 4180 specifies.
    public static func document(header: [String], rows: [[String]]) -> String {
        ([row(header.map(field))] + rows.map(row)).joined(separator: "\r\n") + "\r\n"
    }
}

/// CSV files and plain-text summaries for sharing.
public enum ReportBuilder {
    static func timestampFormatter(_ timeZone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }

    static func dayFormatter(_ timeZone: TimeZone) -> DateFormatter {
        let f = timestampFormatter(timeZone)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    public static func earningsCSV(_ earnings: [EarningFact], timeZone: TimeZone = .current) -> String {
        let rows = earnings.sorted { $0.date < $1.date }.map { e -> [String] in
            let tz = e.timeZone ?? timeZone
            return [
                CSV.field(timestampFormatter(tz).string(from: e.date)),
                CSV.field(e.platform.displayName),
                CSV.number(e.pay),
                CSV.number(e.tips),
                String(e.deliveryCount),
                CSV.number(e.minutes, scale: 0),
                CSV.number(e.miles, scale: 1),
                CSV.field(e.merchants.joined(separator: "; ")),
            ]
        }
        return CSV.document(header: ["Date", "Platform", "Pay", "Tips", "Deliveries", "Minutes", "Miles typed", "Merchants"], rows: rows)
    }

    /// Mileage log: one row per trip with start, end, miles and purpose.
    public static func tripsCSV(_ trips: [TripFact], notes: [UUID: String] = [:], timeZone: TimeZone = .current) -> String {
        let rows = trips.sorted { $0.start < $1.start }.map { t -> [String] in
            let tz = t.timeZone ?? timeZone
            let f = timestampFormatter(tz)
            return [
                CSV.field(dayFormatter(tz).string(from: t.start)),
                CSV.field(f.string(from: t.start)),
                CSV.field(t.end.map { f.string(from: $0) } ?? "in progress"),
                CSV.number(t.miles, scale: 1),
                CSV.field(t.purpose.title),
                CSV.field(notes[t.id] ?? ""),
            ]
        }
        return CSV.document(header: ["Date", "Start", "End", "Miles", "Purpose", "Note"], rows: rows)
    }

    public static func expensesCSV(_ expenses: [ExpenseFact], notes: [UUID: String] = [:], timeZone: TimeZone = .current) -> String {
        let rows = expenses.sorted { $0.date < $1.date }.map { e -> [String] in
            [
                CSV.field(dayFormatter(timeZone).string(from: e.date)),
                CSV.field(e.category.displayName),
                CSV.number(e.amount),
                CSV.field(notes[e.id] ?? ""),
            ]
        }
        return CSV.document(header: ["Date", "Category", "Amount", "Note"], rows: rows)
    }

    /// Period summary as CSV (label/value pairs), including the per-platform breakdown.
    public static func summaryCSV(_ summary: ProfitSummary, platforms: [PlatformTotal], settings: ProfitSettings, title: String) -> String {
        var rows: [[String]] = [
            [CSV.field("Period"), CSV.field(title)],
            [CSV.field("Gross earnings"), CSV.number(summary.gross)],
            [CSV.field("Tips (included in gross)"), CSV.number(summary.tips)],
            [CSV.field("Deliveries"), String(summary.deliveries)],
            [CSV.field("Business miles"), CSV.number(summary.businessMiles, scale: 1)],
            [CSV.field("Personal miles"), CSV.number(summary.personalMiles, scale: 1)],
            [CSV.field("Unclassified miles"), CSV.number(summary.unclassifiedMiles, scale: 1)],
            [CSV.field("Active hours"), CSV.number(summary.activeHours, scale: 2)],
            [CSV.field("Estimated vehicle cost"), CSV.number(summary.estimatedVehicleCost)],
            [CSV.field("Recorded expenses"), CSV.number(summary.recordedExpenses)],
            [CSV.field("Recorded expenses subtracted in net"), CSV.number(summary.expensesInNet)],
            [CSV.field("Estimated net profit"), CSV.number(summary.estimatedNet)],
            [CSV.field("Net profit method"), CSV.field(settings.netMethod.title)],
            [CSV.field("Parking and tolls (recorded)"), CSV.number(summary.parkingAndTolls)],
        ]
        if let deduction = summary.mileageDeductionEstimate, let rate = settings.tax.mileageRate {
            rows.append([CSV.field("Estimated mileage deduction (business miles x \(CSV.number(rate, scale: 3)))"), CSV.number(deduction)])
        } else {
            rows.append([CSV.field("Estimated mileage deduction"), CSV.field("Set your mileage rate in Settings")])
        }
        rows.append([CSV.field("Note"), CSV.field("All figures are estimates from your own records. Not tax advice.")])
        rows.append([])
        rows.append([CSV.field("Platform"), CSV.field("Gross"), CSV.field("Deliveries"), CSV.field("Average per delivery")])
        for p in platforms {
            rows.append([CSV.field(p.platform.displayName), CSV.number(p.gross), String(p.deliveries), CSV.number(p.averagePerDelivery)])
        }
        return CSV.document(header: ["Item", "Value"], rows: rows)
    }

    /// Short plain-text summary for the share sheet.
    public static func shareText(_ summary: ProfitSummary, platforms: [PlatformTotal], settings: ProfitSettings, title: String) -> String {
        var lines = ["DashProfit summary · \(title)", ""]
        lines.append("Gross: \(Fmt.money(summary.gross)) from \(summary.deliveries) deliveries")
        lines.append("Estimated net: \(Fmt.money(summary.estimatedNet))")
        lines.append("Business miles: \(Fmt.miles(summary.businessMiles))")
        if let hourly = summary.grossHourly { lines.append("Gross per hour: \(Fmt.rate(hourly, unit: "hr"))") }
        if let perMile = summary.grossPerMile { lines.append("Gross per mile: \(Fmt.rate(perMile, unit: "mi"))") }
        if summary.recordedExpenses > 0 { lines.append("Recorded expenses: \(Fmt.money(summary.recordedExpenses))") }
        if let deduction = summary.mileageDeductionEstimate {
            lines.append("Estimated mileage deduction: \(Fmt.money(deduction)) (estimate, not tax savings)")
        }
        if platforms.count > 1 {
            lines.append("")
            for p in platforms { lines.append("\(p.platform.displayName): \(Fmt.money(p.gross)) · \(p.deliveries) deliveries") }
        }
        lines.append("")
        lines.append("Estimates from my own records.")
        return lines.joined(separator: "\n")
    }
}
