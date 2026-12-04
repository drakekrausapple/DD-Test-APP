import Charts
import DashProfitCore
import SwiftData
import SwiftUI

/// Today, goals and the week on the Dashboard. Everything here comes from earnings,
/// trips and expenses the driver recorded; analyzed offers are never counted as income.
struct ProfitDashboardSections: View {
    @Environment(AppModel.self) private var model
    @Query private var offers: [OfferRecord]
    @Query private var deliveries: [DeliveryRecord]
    @Query private var trips: [TripRecord]
    @Query private var expenses: [ExpenseRecord]

    init() {
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let month = calendar.dateInterval(of: .month, for: now)?.start ?? today
        let lastWeek = ReportPeriod.week(now).previous(calendar: calendar).interval(calendar: calendar).start
        let earliest = min(month, lastWeek, calendar.date(byAdding: .day, value: -6, to: today) ?? today)
        _offers = Query(filter: #Predicate<OfferRecord> { $0.date >= today })
        _deliveries = Query(filter: #Predicate<DeliveryRecord> { $0.date >= earliest }, sort: \.date, order: .reverse)
        _trips = Query(filter: #Predicate<TripRecord> { $0.startedAt >= earliest }, sort: \.startedAt, order: .reverse)
        _expenses = Query(filter: #Predicate<ExpenseRecord> { $0.date >= earliest }, sort: \.date, order: .reverse)
    }

    private struct Figures {
        var today: ProfitSummary
        var week: ProfitSummary
        var previousWeek: ProfitSummary
        var goals: [GoalProgress]
        var days: [DayProfit]
    }

    private func figures(now: Date = Date()) -> Figures {
        let settings = model.profitSettings
        let earningFacts = deliveries.map { $0.fact() }
        let tripFacts = trips.map(\.fact)
        let expenseFacts = expenses.map(\.fact)
        let todayInterval = ReportPeriod.day(now).interval()
        let summarize = { (interval: DateInterval) -> ProfitSummary in
            ProfitCalculator.summary(earnings: earningFacts, trips: tripFacts, expenses: expenseFacts, settings: settings, interval: interval, now: now)
        }
        let today = summarize(todayInterval)
        let week = summarize(ReportPeriod.week(now).interval())
        let month = summarize(ReportPeriod.month(now).interval())
        let previousWeek = summarize(ReportPeriod.week(now).previous().interval())
        let firstDay = Calendar.current.date(byAdding: .day, value: -6, to: todayInterval.start) ?? todayInterval.start
        let days = ProfitCalculator.dailySeries(
            earnings: earningFacts, trips: tripFacts, expenses: expenseFacts, settings: settings,
            interval: DateInterval(start: firstDay, end: todayInterval.end), now: now
        )
        return Figures(
            today: today, week: week, previousWeek: previousWeek,
            goals: GoalEvaluator.progress(goals: settings.goals, today: today, week: week, month: month),
            days: days
        )
    }

    var body: some View {
        let data = figures()
        VStack(spacing: 16) {
            TodayProfitCard(summary: data.today, offersAnalyzed: offers.count, offerBreakdown: breakdown, settings: model.profitSettings)
            if !data.goals.isEmpty {
                GoalsCard(progress: data.goals)
            }
            WeekCard(days: data.days, week: data.week, previousWeek: data.previousWeek)
        }
    }

    private var breakdown: String {
        let accepts = offers.filter { $0.verdict == .accept }.count
        let considers = offers.filter { $0.verdict == .consider }.count
        let declines = offers.filter { $0.verdict == .decline }.count
        return "\(accepts) accept · \(considers) consider · \(declines) decline"
    }
}

struct TodayProfitCard: View {
    var summary: ProfitSummary
    var offersAnalyzed: Int
    var offerBreakdown: String
    var settings: ProfitSettings

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        DetailSection(title: "Today") {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Earned")
                        .font(.caption)
                        .foregroundStyle(Theme.purple)
                    Text(Fmt.money(summary.gross))
                        .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Est. net")
                        .font(.caption)
                        .foregroundStyle(Theme.purple)
                    Text(Fmt.money(summary.estimatedNet))
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(summary.estimatedNet < 0 ? Theme.decline : .primary)
                }
            }
            .accessibilityElement(children: .combine)

            LazyVGrid(columns: columns, spacing: 8) {
                MetricTile(title: "Business miles", value: Fmt.miles(summary.businessMiles), caption: milesCaption)
                MetricTile(title: "Expenses", value: Fmt.money(summary.recordedExpenses), caption: summary.estimatedVehicleCost > 0 ? "+ \(Fmt.money(summary.estimatedVehicleCost)) est. vehicle cost" : nil)
                MetricTile(title: "$ per mile", value: summary.grossPerMile.map { Fmt.rate($0, unit: "mi") } ?? "—", caption: summary.netPerMile.map { "\(Fmt.rate($0, unit: "mi")) est. net" })
                MetricTile(title: "$ per hour", value: summary.grossHourly.map { Fmt.rate($0, unit: "hr") } ?? "—", caption: summary.netHourly.map { "\(Fmt.rate($0, unit: "hr")) est. net" })
                MetricTile(title: "Deliveries", value: "\(summary.deliveries)", caption: summary.averagePerDelivery.map { "\(Fmt.money($0)) average" })
                MetricTile(title: "Active time", value: summary.activeMinutes > 0 ? Fmt.minutes(summary.activeMinutes) : "—", caption: activeCaption)
                MetricTile(title: "Offers analyzed", value: "\(offersAnalyzed)", caption: offerBreakdown)
                if let deduction = summary.mileageDeductionEstimate {
                    MetricTile(title: "Est. mileage deduction", value: Fmt.money(deduction), caption: "Estimate, not tax advice")
                }
            }

            Text(footnote)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var milesCaption: String? {
        switch summary.milesSource {
        case .none: return nil
        case .tracked: return "Tracked trips"
        case .reported: return "Miles you typed"
        case .mixed: return "Tracked + typed"
        }
    }

    private var activeCaption: String? {
        guard let unpaid = summary.unpaidMinutes, unpaid > 0 else { return nil }
        return "\(Fmt.minutes(unpaid)) between orders"
    }

    private var footnote: String {
        switch settings.netMethod {
        case .perMileEstimate:
            return "Est. net = earnings − business miles × \(Fmt.money(settings.vehicle.operatingCostPerMile))/mi − expenses that estimate doesn't cover. Only earnings you log count; analyzed offers are not income."
        case .recordedExpenses:
            return "Est. net = earnings − expenses you recorded. Only earnings you log count; analyzed offers are not income."
        }
    }
}

struct GoalsCard: View {
    var progress: [GoalProgress]

    var body: some View {
        DetailSection(title: "Goals") {
            ForEach(progress) { goal in
                GoalRow(goal: goal)
            }
        }
    }
}

struct GoalRow: View {
    var goal: GoalProgress

    private var statusText: String {
        switch goal.status {
        case .reached: return "Reached"
        case .inProgress: return goal.kind.isLimit ? "Under limit" : "\(Int((goal.fraction * 100).rounded()))%"
        case .overLimit: return "Limit reached"
        case .belowMinimum: return "Below minimum"
        case .aboveMinimum: return "On target"
        case .noData: return "No data yet"
        }
    }

    private var tint: Color {
        switch goal.status {
        case .overLimit, .belowMinimum: return Theme.consider
        default: return Theme.purple
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(goal.kind.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(goal.status == .noData ? "goal \(goal.formattedTarget)" : "\(goal.formattedCurrent) / \(goal.formattedTarget)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.hairline)
                    Capsule().fill(tint)
                        .frame(width: max(0, geometry.size.width * goal.fraction))
                }
            }
            .frame(height: 6)
            .animation(.snappy, value: goal.fraction)
            Text(statusText)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(goal.kind.title)
        .accessibilityValue("\(goal.formattedCurrent) of \(goal.formattedTarget), \(statusText)")
    }
}

struct WeekCard: View {
    var days: [DayProfit]
    var week: ProfitSummary
    var previousWeek: ProfitSummary

    private var hasData: Bool { days.contains { $0.summary.hasActivity } }

    var body: some View {
        DetailSection(title: "Last 7 Days") {
            if hasData {
                Chart(days) { day in
                    BarMark(
                        x: .value("Day", day.day, unit: .day),
                        y: .value("Earned", DecimalMath.double(day.summary.gross))
                    )
                    .foregroundStyle(Theme.purpleFill)
                    .cornerRadius(4)
                    PointMark(
                        x: .value("Day", day.day, unit: .day),
                        y: .value("Est. net", DecimalMath.double(day.summary.estimatedNet))
                    )
                    .foregroundStyle(Color.primary)
                    .symbolSize(30)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.narrow))
                    }
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine().foregroundStyle(Theme.hairline)
                        AxisValueLabel {
                            if let amount = value.as(Double.self) { Text("$\(Int(amount))") }
                        }
                    }
                }
                .frame(height: 170)
                .accessibilityLabel("Earnings for the last 7 days")
                .accessibilityValue(days.map { "\($0.day.formatted(.dateTime.weekday(.wide))): \(Fmt.money($0.summary.gross))" }.joined(separator: ", "))
                HStack(spacing: 14) {
                    LegendDot(color: Theme.purpleFill, text: "Earned")
                    LegendDot(color: .primary, text: "Est. net")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text("Log earnings and record trips to see your week here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This week").font(.caption).foregroundStyle(Theme.purple)
                    Text(Fmt.money(week.gross)).font(.headline.monospacedDigit())
                }
                Spacer()
                if let change = WeeklySummary.change(week.gross, previousWeek.gross) {
                    Label(Fmt.percent(abs(change)) + (change >= 0 ? " more" : " less") + " than last week", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(change >= 0 ? Theme.purple : Theme.consider)
                } else {
                    Text("Last week: \(Fmt.money(previousWeek.gross))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct LegendDot: View {
    var color: Color
    var text: String

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
        }
    }
}

/// Mileage status on the Dashboard with the main start/end action.
struct TrackingCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        DetailSection(title: "Mileage") {
            TripControl(compact: true)
            Button {
                model.selectedTab = .mileage
            } label: {
                HStack {
                    Text("Trips and settings")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.purple)
            }
            .buttonStyle(.plain)
        }
    }
}
