import DashProfitCore
import SwiftData
import SwiftUI

/// Sheets opened from the Activity tab.
enum ActivitySheet: Identifiable {
    case logEarnings
    case editEarning(UUID)
    case logDelivery
    case addExpense
    case editExpense(UUID)

    var id: String {
        switch self {
        case .logEarnings: return "logEarnings"
        case .editEarning(let id): return "editEarning-\(id)"
        case .logDelivery: return "logDelivery"
        case .addExpense: return "addExpense"
        case .editExpense(let id): return "editExpense-\(id)"
        }
    }
}

/// Offers, earnings and expenses in one place.
struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: ActivitySheet?

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.historyPath) {
            Group {
                switch model.activitySegment {
                case .offers:
                    OfferHistoryList()
                case .earnings:
                    EarningsListView { sheet = .editEarning($0) }
                case .expenses:
                    ExpensesListView { sheet = .editExpense($0) }
                }
            }
            .navigationTitle("Activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Show", selection: $model.activitySegment) {
                        ForEach(ActivitySegment.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 260)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { sheet = .logEarnings } label: {
                            Label("Log Earnings", systemImage: "dollarsign.circle")
                        }
                        Button { sheet = .logDelivery } label: {
                            Label("Log DoorDash Delivery with Waits", systemImage: "takeoutbag.and.cup.and.straw")
                        }
                        Button { sheet = .addExpense } label: {
                            Label("Add Expense", systemImage: "creditcard")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Theme.purple)
                            .accessibilityLabel("Add")
                    }
                }
            }
            .navigationDestination(for: UUID.self) { id in
                OfferDetailView(recordID: id)
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .logEarnings: LogEarningsView()
                case .editEarning(let id): LogEarningsView(recordID: id)
                case .logDelivery: LogDeliveryView()
                case .addExpense: AddExpenseView()
                case .editExpense(let id): AddExpenseView(recordID: id)
                }
            }
        }
    }
}

// MARK: - Earnings

struct EarningsListView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \DeliveryRecord.date, order: .reverse) private var records: [DeliveryRecord]
    var onEdit: (UUID) -> Void

    private var groups: [(day: Date, records: [DeliveryRecord])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: records) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0] ?? []) }
    }

    var body: some View {
        DPList {
            if !records.isEmpty {
                Section {
                    weekSummary
                }
            }
            ForEach(groups, id: \.day) { group in
                Section {
                    ForEach(group.records) { record in
                        Button { onEdit(record.id) } label: {
                            EarningRow(record: record)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                model.repository.delete(record)
                                model.rebuildKnowledge()
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    HStack {
                        DPHeader(group.day.formatted(date: .complete, time: .omitted))
                        Spacer()
                        Text(Fmt.money(group.records.reduce(Decimal(0)) { $0 + $1.actualPay }))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                }
            }
            if !records.isEmpty {
                AdBannerSection(placement: .activityBanner)
            }
        }
        .preparesAds(for: .activityBanner)
        .overlay {
            if records.isEmpty {
                ContentUnavailableView(
                    "No Earnings Yet",
                    systemImage: "dollarsign.circle",
                    description: Text("Tap + to log what you were actually paid, on any platform. Analyzed offers are not counted as earnings.")
                )
            }
        }
    }

    private var weekSummary: some View {
        let week = ReportPeriod.week(Date()).interval()
        let inWeek = records.filter { week.contains($0.date) && $0.date < week.end }
        let gross = inWeek.reduce(Decimal(0)) { $0 + $1.actualPay }
        let deliveries = inWeek.reduce(0) { $0 + $1.deliveryCount }
        let platforms = ProfitCalculator.byPlatform(inWeek.map { $0.fact() })
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("This week")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.purple)
                Spacer()
                Text(Fmt.money(gross))
                    .font(.title3.weight(.bold).monospacedDigit())
            }
            Text("\(deliveries) \(deliveries == 1 ? "delivery" : "deliveries")")
                .font(.caption)
                .foregroundStyle(.secondary)
            if platforms.count > 1 {
                ForEach(platforms) { total in
                    HStack {
                        Label(total.platform.displayName, systemImage: total.platform.platform.symbol)
                            .font(.caption)
                        Spacer()
                        Text(Fmt.money(total.gross)).font(.caption.monospacedDigit())
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct EarningRow: View {
    var record: DeliveryRecord

    private var details: String {
        var parts: [String] = []
        let count = record.deliveryCount
        parts.append("\(count) \(count == 1 ? "delivery" : "deliveries")")
        if record.actualMinutes > 0 { parts.append(Fmt.minutes(record.actualMinutes)) }
        if let miles = record.actualMiles { parts.append(Fmt.miles(miles)) }
        if let tips = record.tips { parts.append("\(Fmt.money(tips)) tips") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: record.platform.platform.symbol)
                .font(.title3)
                .foregroundStyle(Theme.purple)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(record.platform.displayName)
                        .font(.subheadline.weight(.semibold))
                    if record.offerID != nil {
                        Text("OFFER")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1))
                            .foregroundStyle(Theme.purple)
                            .accessibilityLabel("Linked to an analyzed offer")
                    }
                    Spacer()
                    Text(Fmt.money(record.actualPay))
                        .font(.headline.monospacedDigit())
                }
                HStack {
                    Text(details)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text(record.date.shortTime)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !record.merchantNames.isEmpty {
                    Text(record.merchantNames.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the entry to edit it")
    }
}

// MARK: - Expenses

struct ExpensesListView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \ExpenseRecord.date, order: .reverse) private var records: [ExpenseRecord]
    var onEdit: (UUID) -> Void

    private var groups: [(month: Date, records: [ExpenseRecord])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: records) { calendar.dateInterval(of: .month, for: $0.date)?.start ?? calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0] ?? []) }
    }

    var body: some View {
        DPList {
            ForEach(groups, id: \.month) { group in
                Section {
                    ForEach(group.records) { record in
                        Button { onEdit(record.id) } label: {
                            ExpenseRow(record: record, coveredByEstimate: covered(record.category))
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                model.profit.delete(record)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    HStack {
                        DPHeader(group.month.formatted(.dateTime.month(.wide).year()))
                        Spacer()
                        Text(Fmt.money(group.records.reduce(Decimal(0)) { $0 + $1.amount }))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                }
            }
            if !records.isEmpty && model.profitSettings.netMethod == .perMileEstimate {
                Section {
                    Text("Expenses marked “in per-mile cost” are already part of your vehicle's per-mile estimate, so estimated net does not subtract them a second time. Change this in Settings › Vehicle and Costs.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !records.isEmpty {
                AdBannerSection(placement: .activityBanner)
            }
        }
        .preparesAds(for: .activityBanner)
        .overlay {
            if records.isEmpty {
                ContentUnavailableView(
                    "No Expenses Yet",
                    systemImage: "creditcard",
                    description: Text("Tap + to record gas, maintenance, insurance, parking and other costs with their actual amounts.")
                )
            }
        }
    }

    private func covered(_ category: ExpenseCategory) -> Bool {
        model.profitSettings.netMethod == .perMileEstimate && model.profitSettings.vehicle.covers(category)
    }
}

struct ExpenseRow: View {
    var record: ExpenseRecord
    var coveredByEstimate: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: record.category.symbol)
                .font(.title3)
                .foregroundStyle(Theme.purple)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(record.category.displayName)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(Fmt.money(record.amount))
                        .font(.headline.monospacedDigit())
                }
                HStack {
                    Text(record.note.isEmpty ? record.date.formatted(date: .abbreviated, time: .omitted) : record.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    if coveredByEstimate {
                        Text("in per-mile cost")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the expense to edit it")
    }
}
