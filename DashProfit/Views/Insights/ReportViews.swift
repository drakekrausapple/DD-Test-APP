import DashProfitCore
import SwiftData
import SwiftUI
import UIKit

/// Files to hand to the share sheet.
struct ExportFiles: Identifiable {
    let id = UUID()
    var urls: [URL]
}

/// The system share sheet (Save to Files, AirDrop, Mail…).
struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

enum ExportWriter {
    /// Writes CSV files to a fresh temporary folder. Old exports are removed first.
    static func write(_ files: [(name: String, contents: String)]) throws -> [URL] {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try files.map { file in
            let url = folder.appendingPathComponent(file.name)
            try Data(file.contents.utf8).write(to: url, options: .atomic)
            return url
        }
    }

    static func fileStamp(_ interval: DateInterval) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: interval.start) + "_" + formatter.string(from: interval.end.addingTimeInterval(-1))
    }
}

/// Totals for a day, week, month, year or custom range, with sharing and CSV export.
struct ReportsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \DeliveryRecord.date) private var deliveries: [DeliveryRecord]
    @Query(sort: \TripRecord.startedAt) private var trips: [TripRecord]
    @Query(sort: \ExpenseRecord.date) private var expenses: [ExpenseRecord]
    @Query private var waits: [WaitRecord]

    @State private var kind: ReportPeriod.Kind = .week
    @State private var anchor = Date()
    @State private var customStart = Calendar.current.date(byAdding: .day, value: -13, to: Date()) ?? Date()
    @State private var customEnd = Date()
    @State private var export: ExportFiles?
    @Environment(StoreService.self) private var store
    @State private var paywallFeature: ProFeature?

    private var period: ReportPeriod {
        ReportPeriod.make(kind, containing: anchor, custom: DateInterval(start: min(customStart, customEnd), end: max(customStart, customEnd)))
    }

    var body: some View {
        let period = period
        let interval = period.interval()
        let settings = model.profitSettings
        let earningFacts = FactBuilder.earnings(deliveries, waits: waits)
        let tripFacts = trips.map(\.fact)
        let expenseFacts = expenses.map(\.fact)
        let summary = ProfitCalculator.summary(earnings: earningFacts, trips: tripFacts, expenses: expenseFacts, settings: settings, interval: interval)
        let previous = ProfitCalculator.summary(earnings: earningFacts, trips: tripFacts, expenses: expenseFacts, settings: settings, interval: period.previous().interval())
        let platforms = ProfitCalculator.byPlatform(earningFacts, interval: interval)
        let categories = ProfitCalculator.expensesByCategory(expenseFacts, interval: interval)
        let title = period.title()

        DPList {
            Section {
                Picker("Period", selection: $kind) {
                    ForEach(ReportPeriod.Kind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if kind == .custom {
                    DatePicker("From", selection: $customStart, displayedComponents: .date)
                    DatePicker("To", selection: $customEnd, in: customStart..., displayedComponents: .date)
                } else {
                    HStack {
                        Button { step(-1) } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel("Previous \(kind.title.lowercased())")
                        Spacer()
                        Text(title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                        Spacer()
                        Button { step(1) } label: { Image(systemName: "chevron.right") }
                            .disabled(interval.end > Date())
                            .accessibilityLabel("Next \(kind.title.lowercased())")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.purple)
                }
            }

            if (kind == .year || kind == .custom) && !store.allows(.advancedReports) {
                Section {
                    ProLockCard(feature: .advancedReports)
                }
            } else {
            Section {
                ValueRow(title: "Earned", value: Fmt.money(summary.gross), note: change(summary.gross, previous.gross))
                if summary.tips > 0 { ValueRow(title: "Tips (included)", value: Fmt.money(summary.tips)) }
                ValueRow(title: "Deliveries", value: "\(summary.deliveries)")
                ValueRow(title: "Days worked", value: "\(summary.daysWorked)")
                ValueRow(title: "Active time", value: summary.activeMinutes > 0 ? Fmt.minutes(summary.activeMinutes) : "—")
                if let hourly = summary.grossHourly { ValueRow(title: "$ per hour", value: Fmt.rate(hourly, unit: "hr")) }
                if let perMile = summary.grossPerMile { ValueRow(title: "$ per mile", value: Fmt.rate(perMile, unit: "mi")) }
            } header: {
                DPHeader("Earnings")
            }

            Section {
                ValueRow(title: "Business", value: Fmt.miles(summary.businessMiles), note: milesNote(summary.milesSource))
                ValueRow(title: "Personal", value: Fmt.miles(summary.personalMiles))
                if summary.unclassifiedMiles > 0 {
                    ValueRow(title: "Unclassified", value: Fmt.miles(summary.unclassifiedMiles), note: "Not counted as business until you classify them")
                }
            } header: {
                DPHeader("Miles")
            }

            Section {
                if settings.netMethod == .perMileEstimate {
                    ValueRow(title: "Est. vehicle cost", value: Fmt.money(summary.estimatedVehicleCost), note: "\(Fmt.money(settings.vehicle.operatingCostPerMile))/mi × business miles")
                }
                ValueRow(title: "Recorded expenses", value: Fmt.money(summary.recordedExpenses))
                if summary.expensesCoveredByEstimate > 0 {
                    ValueRow(title: "Already in per-mile cost", value: Fmt.money(summary.expensesCoveredByEstimate), note: "Not subtracted twice")
                }
                ForEach(categories, id: \.category) { item in
                    ValueRow(title: "  " + item.category.displayName, value: Fmt.money(item.amount))
                }
                ValueRow(title: "Est. net", value: Fmt.money(summary.estimatedNet))
                if let netHourly = summary.netHourly { ValueRow(title: "Est. net per hour", value: Fmt.rate(netHourly, unit: "hr")) }
                if let setAside = GoalEvaluator.suggestedSetAside(net: summary.estimatedNet, percent: settings.goals.setAsidePercent) {
                    ValueRow(title: "Suggested set-aside", value: Fmt.money(setAside), note: "\(Fmt.decimalNumber(settings.goals.setAsidePercent ?? 0, minFraction: 0, maxFraction: 1))% of est. net")
                }
            } header: {
                DPHeader("Costs and estimated net")
            }

            Section {
                if let deduction = summary.mileageDeductionEstimate {
                    ValueRow(title: "Est. mileage deduction", value: Fmt.money(deduction), note: "\(Fmt.miles(summary.businessMiles)) × \(Fmt.money(settings.tax.mileageRate ?? 0))/mi\(settings.tax.rateYear.map { " (" + String($0) + " rate)" } ?? "")")
                } else {
                    Text("Enter your mileage rate in Settings › Tax Estimates to see an estimated mileage deduction.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if summary.parkingAndTolls > 0 {
                    ValueRow(title: "Parking and tolls", value: Fmt.money(summary.parkingAndTolls))
                }
            } header: {
                DPHeader("Tax estimates")
            } footer: {
                Text("Estimates only, not tax savings or tax advice. Ask a tax professional about your situation.")
            }

            if platforms.count > 1 {
                Section(dp: "By platform") {
                    ForEach(platforms) { total in PlatformRow(total: total) }
                }
            }

            Section {
                ShareLink(item: ReportBuilder.shareText(summary, platforms: platforms, settings: settings, title: title)) {
                    Label("Share Summary", systemImage: "square.and.arrow.up")
                }
                Button {
                    if store.allows(.csvExport) {
                        exportCSV(summary: summary, platforms: platforms, interval: interval, title: title, earnings: earningFacts, trips: tripFacts, expenses: expenseFacts)
                    } else {
                        paywallFeature = .csvExport
                    }
                } label: {
                    HStack {
                        Label("Export CSV", systemImage: "tablecells")
                        if !store.allows(.csvExport) {
                            Spacer()
                            ProBadge()
                        }
                    }
                }
            } footer: {
                Text("CSV files open in Numbers, Excel or Google Sheets: a summary plus every earning, trip and expense in the period. Export All Data in Settings › Data is always free.")
            }
            }
            AdBannerSection(placement: .reportsBanner)
        }
        .preparesAds(for: .reportsBanner)
        .navigationTitle("Reports")
        .sheet(item: $paywallFeature) { feature in
            PaywallView(highlight: feature, inSheet: true)
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $export) { files in
            ShareSheet(items: files.urls)
                .ignoresSafeArea()
        }
    }

    private func step(_ direction: Int) {
        let calendar = Calendar.current
        let component: Calendar.Component
        switch kind {
        case .day: component = .day
        case .week: component = .weekOfYear
        case .month: component = .month
        case .year: component = .year
        case .custom: return
        }
        if let next = calendar.date(byAdding: component, value: direction, to: anchor) {
            anchor = min(next, Date())
        }
    }

    private func change(_ current: Decimal, _ previous: Decimal) -> String? {
        guard let change = WeeklySummary.change(current, previous) else { return nil }
        return "\(change >= 0 ? "+" : "−")\(Fmt.percent(abs(change))) vs. previous \(kind == .custom ? "period" : kind.title.lowercased())"
    }

    private func milesNote(_ source: MilesSource) -> String? {
        switch source {
        case .none: return nil
        case .tracked: return "From recorded trips"
        case .reported: return "From miles typed on earnings"
        case .mixed: return "Recorded trips, plus typed miles on days without trips"
        }
    }

    private func exportCSV(summary: ProfitSummary, platforms: [PlatformTotal], interval: DateInterval, title: String, earnings: [EarningFact], trips: [TripFact], expenses: [ExpenseFact]) {
        let inRange = { (date: Date) in date >= interval.start && date < interval.end }
        let tripNotes = Dictionary(self.trips.map { ($0.id, $0.note) }, uniquingKeysWith: { first, _ in first })
        let expenseNotes = Dictionary(self.expenses.map { ($0.id, $0.note) }, uniquingKeysWith: { first, _ in first })
        let stamp = ExportWriter.fileStamp(interval)
        do {
            let urls = try ExportWriter.write([
                ("DashProfit-summary-\(stamp).csv", ReportBuilder.summaryCSV(summary, platforms: platforms, settings: model.profitSettings, title: title)),
                ("DashProfit-earnings-\(stamp).csv", ReportBuilder.earningsCSV(earnings.filter { inRange($0.date) })),
                ("DashProfit-trips-\(stamp).csv", ReportBuilder.tripsCSV(trips.filter { inRange($0.start) }, notes: tripNotes)),
                ("DashProfit-expenses-\(stamp).csv", ReportBuilder.expensesCSV(expenses.filter { inRange($0.date) }, notes: expenseNotes)),
            ])
            export = ExportFiles(urls: urls)
        } catch {
            model.banner = Banner(style: .error, message: "The export could not be created: \(error.localizedDescription)")
        }
    }
}

/// Last full week compared with the week before, plus this week so far.
struct WeeklySummaryView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \DeliveryRecord.date) private var deliveries: [DeliveryRecord]
    @Query(sort: \TripRecord.startedAt) private var trips: [TripRecord]
    @Query(sort: \ExpenseRecord.date) private var expenses: [ExpenseRecord]
    @State private var showLastWeek = true

    var body: some View {
        let now = Date()
        let calendar = Calendar.current
        let reference = showLastWeek ? (calendar.date(byAdding: .weekOfYear, value: -1, to: now) ?? now) : now
        let summary = WeeklySummary.make(
            weekContaining: reference, earnings: deliveries.map { $0.fact() }, trips: trips.map(\.fact),
            expenses: expenses.map(\.fact), settings: model.profitSettings, now: now
        )
        DPList {
            Section {
                Picker("Week", selection: $showLastWeek) {
                    Text("Last Week").tag(true)
                    Text("This Week").tag(false)
                }
                .pickerStyle(.segmented)
                Text(ReportPeriod.week(reference).title())
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            Section(dp: "Totals") {
                comparisonRow("Earned", summary.current.gross, summary.previous.gross, format: Fmt.money)
                comparisonRow("Est. net", summary.current.estimatedNet, summary.previous.estimatedNet, format: Fmt.money)
                comparisonRow("Business miles", summary.current.businessMiles, summary.previous.businessMiles, format: Fmt.miles)
                comparisonRow("Deliveries", Decimal(summary.current.deliveries), Decimal(summary.previous.deliveries)) { "\($0)" }
                if let hourly = summary.current.grossHourly {
                    ValueRow(title: "$ per hour", value: Fmt.rate(hourly, unit: "hr"), note: summary.previous.grossHourly.map { "Week before: \(Fmt.rate($0, unit: "hr"))" })
                }
            }
            Section(dp: "Highlights") {
                ValueRow(title: "Days worked", value: "\(summary.daysWorked)")
                if let best = summary.bestDay {
                    ValueRow(title: "Best day", value: Fmt.money(best.summary.gross), note: best.day.formatted(.dateTime.weekday(.wide).month().day()))
                }
                if let goal = model.profitSettings.goals.dailyEarnings {
                    ValueRow(title: "Days at your \(Fmt.wholeMoney(goal)) goal", value: "\(summary.daysGoalReached) of \(summary.daysWorked)")
                }
            }
            Section {
                ShareLink(item: ReportBuilder.shareText(summary.current, platforms: ProfitCalculator.byPlatform(deliveries.map { $0.fact() }, interval: summary.week), settings: model.profitSettings, title: ReportPeriod.week(reference).title())) {
                    Label("Share Week", systemImage: "square.and.arrow.up")
                }
            }
        }
        .navigationTitle("Weekly Summary")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func comparisonRow(_ title: String, _ current: Decimal, _ previous: Decimal, format: (Decimal) -> String) -> some View {
        var note = "Week before: \(format(previous))"
        if let change = WeeklySummary.change(current, previous) {
            note += " (\(change >= 0 ? "+" : "−")\(Fmt.percent(abs(change))))"
        }
        return ValueRow(title: title, value: format(current), note: note)
    }
}

/// Personal bests from the whole history.
struct RecordsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \DeliveryRecord.date) private var deliveries: [DeliveryRecord]
    @Query(sort: \TripRecord.startedAt) private var trips: [TripRecord]
    @Query(sort: \ExpenseRecord.date) private var expenses: [ExpenseRecord]

    var body: some View {
        let records = compute()
        DPList {
            if records.bestDayGross == nil {
                Section {
                    Text("Log earnings to start setting records.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section(dp: "Best") {
                    record("Best day", records.bestDayGross, format: Fmt.money)
                    record("Best day, est. net", records.bestDayNet, format: Fmt.money)
                    if let most = records.mostDeliveries {
                        ValueRow(title: "Most deliveries", value: "\(most.count)", note: most.day.formatted(date: .abbreviated, time: .omitted))
                    }
                    record("Best $ per hour", records.bestHourly) { Fmt.rate($0, unit: "hr") }
                    record("Best $ per mile", records.bestPerMile) { Fmt.rate($0, unit: "mi") }
                    if let week = records.bestWeekGross {
                        ValueRow(title: "Best week", value: Fmt.money(week.value), note: "Week of " + week.day.formatted(date: .abbreviated, time: .omitted))
                    }
                }
                if model.profitSettings.goals.dailyEarnings != nil {
                    Section {
                        ValueRow(title: "Current streak", value: "\(records.currentGoalStreak) \(records.currentGoalStreak == 1 ? "day" : "days")")
                        ValueRow(title: "Longest streak", value: "\(records.longestGoalStreak) \(records.longestGoalStreak == 1 ? "day" : "days")")
                    } header: {
                        DPHeader("Daily goal streaks")
                    } footer: {
                        Text("Worked days in a row that reached your daily earnings goal. Days off don't break a streak.")
                    }
                }
            }
        }
        .navigationTitle("Personal Records")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func compute() -> PersonalRecords {
        let earningFacts = deliveries.map { $0.fact() }
        guard let first = earningFacts.map(\.date).min() else { return PersonalRecords() }
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) ?? Date()
        let days = ProfitCalculator.dailySeries(
            earnings: earningFacts, trips: trips.map(\.fact), expenses: expenses.map(\.fact),
            settings: model.profitSettings, interval: DateInterval(start: calendar.startOfDay(for: min(first, end)), end: end)
        )
        return PersonalRecords.compute(days: days, dailyGoal: model.profitSettings.goals.dailyEarnings)
    }

    @ViewBuilder
    private func record(_ title: String, _ value: PersonalRecords.Record?, format: (Decimal) -> String) -> some View {
        if let value {
            ValueRow(title: title, value: format(value.value), note: value.day.formatted(date: .abbreviated, time: .omitted))
        }
    }
}
