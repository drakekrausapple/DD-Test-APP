import Charts
import DashProfitCore
import SwiftData
import SwiftUI

/// Turns stored records into the facts the core engines use.
enum FactBuilder {
    static func earnings(_ records: [DeliveryRecord], waits: [WaitRecord]) -> [EarningFact] {
        var waitByDelivery: [UUID: Decimal] = [:]
        for wait in waits {
            if let id = wait.deliveryID { waitByDelivery[id, default: 0] += wait.minutes }
        }
        return records.map { $0.fact(waitMinutes: waitByDelivery[$0.id]) }
    }
}

enum InsightsRange: String, CaseIterable, Identifiable {
    case week, month, quarter, all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .week: return "7 Days"
        case .month: return "30 Days"
        case .quarter: return "90 Days"
        case .all: return "All"
        }
    }

    /// Longer than the free analytics window.
    var isExtended: Bool { self == .quarter || self == .all }

    func interval(earliest: Date?, now: Date = Date(), calendar: Calendar = .current) -> DateInterval {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let days: Int
        switch self {
        case .week: days = 7
        case .month: days = FreeTier.analyticsDays
        case .quarter: days = 90
        case .all:
            let first = calendar.startOfDay(for: min(earliest ?? now, now))
            return DateInterval(start: first, end: end)
        }
        let start = calendar.date(byAdding: .day, value: -days, to: end) ?? end
        return DateInterval(start: start, end: end)
    }
}

/// Analytics from the driver's own records: what earned the most, when and where.
struct InsightsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \DeliveryRecord.date) private var deliveries: [DeliveryRecord]
    @Query(sort: \TripRecord.startedAt) private var trips: [TripRecord]
    @Query(sort: \ExpenseRecord.date) private var expenses: [ExpenseRecord]
    @Query private var waits: [WaitRecord]
    @Environment(StoreService.self) private var store
    @State private var range: InsightsRange = .month

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.insightsPath) {
            let earliest = [deliveries.first?.date, trips.first?.startedAt, expenses.first?.date].compactMap { $0 }.min()
            let rangeLocked = range.isExtended && !store.allows(.unlimitedHistory)
            let interval = (rangeLocked ? InsightsRange.month : range).interval(earliest: earliest)
            let earningFacts = FactBuilder.earnings(deliveries, waits: waits)
            let tripFacts = trips.map(\.fact)
            let expenseFacts = expenses.map(\.fact)
            let report = AnalyticsEngine.report(
                earnings: earningFacts, trips: tripFacts, expenses: expenseFacts,
                settings: model.profitSettings, decision: model.settings, interval: interval
            )
            DPList {
                Section {
                    Picker("Range", selection: $range) {
                        ForEach(InsightsRange.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if rangeLocked {
                    Section {
                        ProLockCard(feature: .unlimitedHistory)
                    }
                } else {
                Section(dp: "Summary") {
                    SummaryTiles(summary: report.summary)
                }
                if store.allows(.advancedAnalytics) {
                Section {
                    if report.recommendations.isEmpty {
                        Text(report.insufficientDataMessage ?? "No clear patterns in this range yet. Recommendations appear only when your records show a reliable difference.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(report.recommendations) { insight in
                        InsightRow(insight: insight)
                    }
                } header: {
                    DPHeader("Recommendations")
                } footer: {
                    Text("Based only on earnings, trips and waits you recorded. Past results don't guarantee future earnings, and DashProfit has no access to live demand.")
                }
                Section(dp: "Best hours") {
                    HourChart(buckets: report.byHour)
                }
                Section(dp: "Best days") {
                    WeekdayChart(buckets: report.byWeekday)
                }
                } else {
                    Section(dp: "Recommendations") {
                        ProLockCard(feature: .advancedAnalytics)
                    }
                }
                if !report.platforms.isEmpty {
                    Section(dp: "Platforms") {
                        ForEach(report.platforms) { total in
                            PlatformRow(total: total)
                        }
                    }
                }
                if report.weeks.count > 1 {
                    Section(dp: "Weekly trend") {
                        WeeklyTrendChart(weeks: report.weeks)
                    }
                }
                if !report.merchants.isEmpty && !store.allows(.restaurantDetails) {
                    Section(dp: "Restaurants and stores") {
                        ProLockCard(feature: .restaurantDetails)
                    }
                } else if !report.merchants.isEmpty {
                    Section {
                        ForEach(report.merchants.prefix(10)) { merchant in
                            MerchantRow(merchant: merchant)
                        }
                    } header: {
                        DPHeader("Restaurants and stores")
                    } footer: {
                        Text("From earnings you logged with restaurant names. Wait times come from waits you recorded.")
                    }
                }
                }
                Section(dp: "More") {
                    NavigationLink(value: InsightsDestination.hotspots) {
                        proRow(SettingsRow(title: "Hotspot Map", detail: "Where your past deliveries were", symbol: "map"), .hotspots)
                    }
                    NavigationLink(value: InsightsDestination.reports) {
                        SettingsRow(title: "Reports", detail: "Day, week, month, year or custom", symbol: "doc.text.magnifyingglass")
                    }
                    NavigationLink(value: InsightsDestination.weeklySummary) {
                        proRow(SettingsRow(title: "Weekly Summary", detail: "Last week compared with the week before", symbol: "calendar"), .weeklyReports)
                    }
                    NavigationLink(value: InsightsDestination.records) {
                        SettingsRow(title: "Personal Records", detail: "Best days, weeks and goal streaks", symbol: "trophy")
                    }
                    NavigationLink(value: InsightsDestination.offerStatistics) {
                        SettingsRow(title: "Offer Statistics", detail: "Offers analyzed and deliveries logged", symbol: "chart.bar.xaxis")
                    }
                    NavigationLink(value: InsightsDestination.restaurants) {
                        SettingsRow(title: "Restaurant Insights", detail: "Waits and ratings used in offer analysis", symbol: "fork.knife")
                    }
                }
                AdBannerSection(placement: .insightsBanner)
            }
            .preparesAds(for: .insightsBanner)
            .navigationTitle("Insights")
            .navigationDestination(for: InsightsDestination.self) { destination in
                switch destination {
                case .hotspots: ProGateScreen(feature: .hotspots, title: "Hotspot Map") { HotspotMapView() }
                case .reports: ReportsView()
                case .weeklySummary: ProGateScreen(feature: .weeklyReports, title: "Weekly Summary") { WeeklySummaryView() }
                case .records: RecordsView()
                case .offerStatistics: StatisticsView()
                case .restaurants: RestaurantsView()
                }
            }
        }
    }

    private func proRow(_ row: SettingsRow, _ feature: ProFeature) -> some View {
        HStack {
            row
            if !store.allows(feature) {
                Spacer()
                ProBadge()
            }
        }
    }
}

struct SummaryTiles: View {
    var summary: ProfitSummary

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            MetricTile(title: "Earned", value: Fmt.money(summary.gross), caption: summary.tips > 0 ? "\(Fmt.money(summary.tips)) tips" : nil)
            MetricTile(title: "Est. net", value: Fmt.money(summary.estimatedNet), caption: "After estimated costs", tint: summary.estimatedNet < 0 ? Theme.decline : .primary)
            MetricTile(title: "$ per hour", value: summary.grossHourly.map { Fmt.rate($0, unit: "hr") } ?? "—", caption: summary.netHourly.map { "\(Fmt.rate($0, unit: "hr")) est. net" })
            MetricTile(title: "$ per mile", value: summary.grossPerMile.map { Fmt.rate($0, unit: "mi") } ?? "—", caption: summary.netPerMile.map { "\(Fmt.rate($0, unit: "mi")) est. net" })
            MetricTile(title: "Business miles", value: Fmt.miles(summary.businessMiles), caption: summary.unclassifiedMiles > 0 ? "\(Fmt.miles(summary.unclassifiedMiles)) unclassified" : nil)
            MetricTile(title: "Deliveries", value: "\(summary.deliveries)", caption: "\(summary.daysWorked) \(summary.daysWorked == 1 ? "day" : "days") worked")
            MetricTile(title: "Expenses", value: Fmt.money(summary.recordedExpenses), caption: summary.estimatedVehicleCost > 0 ? "+ \(Fmt.money(summary.estimatedVehicleCost)) est. vehicle cost" : nil)
            MetricTile(title: "Active time", value: summary.activeMinutes > 0 ? Fmt.minutes(summary.activeMinutes) : "—", caption: summary.unpaidMinutes.map { "\(Fmt.minutes($0)) between orders" })
        }
        .padding(.vertical, 4)
    }
}

struct InsightRow: View {
    var insight: Insight

    private var symbol: String {
        switch insight.kind {
        case .bestHours: return "clock"
        case .bestDay: return "calendar"
        case .platform: return "square.grid.2x2"
        case .slowMerchant: return "hourglass"
        case .unpaidTime: return "pause.circle"
        case .lowPerMile: return "road.lanes"
        case .mileageClassification: return "car.side"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.purple)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(insight.title).font(.subheadline.weight(.semibold))
                Text(insight.detail).font(.subheadline).foregroundStyle(.secondary)
                Text(insight.evidence).font(.caption).foregroundStyle(.secondary)
                ConfidenceChip(confidence: insight.confidence)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct ConfidenceChip: View {
    var confidence: InsightConfidence

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...3, id: \.self) { level in
                Capsule()
                    .fill(level <= confidence.rawValue ? Theme.purple : Theme.hairline)
                    .frame(width: 10, height: 4)
            }
            Text(confidence.title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.purple)
                .padding(.leading, 3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(confidence.title)
    }
}

/// One bar: an hour of the day or a weekday, with its gross per active hour.
struct RatePoint: Identifiable {
    var id: Int
    var label: String
    var rate: Double

    static func from(_ buckets: [TimeBucket], label: (Int) -> String) -> [RatePoint] {
        buckets.compactMap { bucket in
            guard let hourly = bucket.hourly, bucket.activeHours >= 0.25 else { return nil }
            return RatePoint(id: bucket.index, label: label(bucket.index), rate: DecimalMath.double(hourly))
        }
    }
}

struct HourChart: View {
    var buckets: [TimeBucket]

    private var points: [RatePoint] { RatePoint.from(buckets) { AnalyticsEngine.hourLabel($0) } }

    var body: some View {
        if points.isEmpty {
            Text("Record trips or log active time to see which hours pay best.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            let best = points.max { $0.rate < $1.rate }?.id
            Chart(points) { point in
                BarMark(x: .value("Hour", point.id), y: .value("$ per hour", point.rate))
                    .foregroundStyle(point.id == best ? Theme.purple : Theme.purpleFill.opacity(0.55))
                    .cornerRadius(3)
            }
            .chartXScale(domain: 0...23)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                    AxisValueLabel {
                        if let hour = value.as(Int.self) { Text(AnalyticsEngine.hourLabel(hour)) }
                    }
                }
            }
            .chartYAxis { dollarAxis }
            .frame(height: 160)
            .accessibilityLabel("Gross per active hour by hour of day")
            .accessibilityValue(points.map { "\($0.label): $\(Int($0.rate)) per hour" }.joined(separator: ", "))
            Text("Gross per active hour. Hours with less than 15 minutes of activity are hidden.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct WeekdayChart: View {
    var buckets: [TimeBucket]

    private var points: [RatePoint] { RatePoint.from(buckets) { String(AnalyticsEngine.weekdayName($0).prefix(3)) } }

    var body: some View {
        if points.isEmpty {
            Text("Not enough activity yet.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            let best = points.max { $0.rate < $1.rate }?.id
            Chart(points) { point in
                BarMark(x: .value("Day", point.label), y: .value("$ per hour", point.rate))
                    .foregroundStyle(point.id == best ? Theme.purple : Theme.purpleFill.opacity(0.55))
                    .cornerRadius(3)
            }
            .chartYAxis { dollarAxis }
            .frame(height: 150)
            .accessibilityLabel("Gross per active hour by weekday")
            .accessibilityValue(points.map { "\(AnalyticsEngine.weekdayName($0.id)): $\(Int($0.rate)) per hour" }.joined(separator: ", "))
        }
    }
}

/// Dollar labels with faint purple grid lines.
@AxisContentBuilder
var dollarAxis: some AxisContent {
    AxisMarks { value in
        AxisGridLine().foregroundStyle(Theme.hairline)
        AxisValueLabel {
            if let amount = value.as(Double.self) { Text("$\(Int(amount))") }
        }
    }
}

struct WeeklyTrendChart: View {
    var weeks: [WeekPoint]

    var body: some View {
        Chart {
            ForEach(weeks) { week in
                LineMark(x: .value("Week", week.weekStart, unit: .weekOfYear), y: .value("Amount", DecimalMath.double(week.gross)), series: .value("Series", "Earned"))
                    .foregroundStyle(Theme.purple)
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Week", week.weekStart, unit: .weekOfYear), y: .value("Amount", DecimalMath.double(week.net)), series: .value("Series", "Est. net"))
                    .foregroundStyle(Color.primary)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .interpolationMethod(.monotone)
            }
        }
        .chartYAxis { dollarAxis }
        .frame(height: 170)
        .accessibilityLabel("Weekly earnings and estimated net")
        .accessibilityValue(weeks.map { "Week of \($0.weekStart.formatted(date: .abbreviated, time: .omitted)): \(Fmt.money($0.gross))" }.joined(separator: ", "))
        HStack(spacing: 14) {
            LegendDot(color: Theme.purple, text: "Earned")
            LegendDot(color: .primary, text: "Est. net")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

struct PlatformRow: View {
    var total: PlatformTotal

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: total.platform.platform.symbol)
                .foregroundStyle(Theme.purple)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(total.platform.displayName).font(.subheadline.weight(.semibold))
                Text([
                    "\(total.deliveries) \(total.deliveries == 1 ? "delivery" : "deliveries")",
                    total.averagePerDelivery.map { "\(Fmt.money($0)) avg" },
                    total.hourly.map { Fmt.rate($0, unit: "hr") },
                ].compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Fmt.money(total.gross)).font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}

struct MerchantRow: View {
    var merchant: MerchantStats

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(merchant.displayName).font(.subheadline.weight(.semibold))
                Text([
                    "\(merchant.deliveries) \(merchant.deliveries == 1 ? "delivery" : "deliveries")",
                    merchant.hourly.map { Fmt.rate($0, unit: "hr") },
                    merchant.averageWait.map { "\(Int($0.rounded())) min wait" },
                ].compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if let average = merchant.averagePay {
                Text("\(Fmt.money(average)) avg").font(.caption.weight(.semibold).monospacedDigit())
            }
        }
        .accessibilityElement(children: .combine)
    }
}
