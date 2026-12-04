import Charts
import DashProfitCore
import SwiftData
import SwiftUI

enum StatsPeriod: String, CaseIterable, Identifiable {
    case today, week, month, all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today"
        case .week: return "7 Days"
        case .month: return "30 Days"
        case .all: return "All"
        }
    }

    func since(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        switch self {
        case .today: return calendar.startOfDay(for: now)
        case .week: return calendar.date(byAdding: .day, value: -7, to: now)
        case .month: return calendar.date(byAdding: .day, value: -30, to: now)
        case .all: return nil
        }
    }
}

struct StatisticsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \OfferRecord.date, order: .reverse) private var offers: [OfferRecord]
    @Query(sort: \DeliveryRecord.date, order: .reverse) private var deliveries: [DeliveryRecord]
    @State private var period: StatsPeriod = .week
    @State private var showLogDelivery = false

    var body: some View {
        let since = period.since()
        let report = StatisticsCalculator.report(
            offers: offers.map(\.summary),
            deliveries: deliveries.map(\.summary),
            vehicleCostPerMile: model.settings.vehicleCostPerMile,
            since: since
        )
        let periodDeliveries = deliveries.filter { since == nil || $0.date >= since! }

        NavigationStack {
            DPList {
                Section {
                    Picker("Period", selection: $period) {
                        ForEach(StatsPeriod.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                offersSection(report.offers)
                earningsSection(report.earnings)
                Section(dp: "Logged deliveries") {
                    if periodDeliveries.isEmpty {
                        Text("No deliveries logged in this period.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(periodDeliveries) { delivery in
                        DeliveryRow(delivery: delivery)
                    }
                    .onDelete { offsets in
                        for index in offsets { model.repository.delete(periodDeliveries[index]) }
                        model.rebuildKnowledge()
                    }
                    Button {
                        showLogDelivery = true
                    } label: {
                        Label("Log a Delivery", systemImage: "plus.circle")
                    }
                }
                Section {
                    NavigationLink {
                        RestaurantsView()
                    } label: {
                        Label("Restaurant Insights", systemImage: "fork.knife")
                    }
                }
            }
            .navigationTitle("Statistics")
            .sheet(isPresented: $showLogDelivery) {
                LogDeliveryView()
            }
        }
    }

    private func offersSection(_ stats: StatisticsReport.OfferStats) -> some View {
        Section {
            if stats.analyzed == 0 {
                Text("No offers analyzed in this period.")
                    .foregroundStyle(.secondary)
            } else {
                Chart {
                    BarMark(x: .value("Recommendation", "ACCEPT"), y: .value("Offers", stats.accept))
                        .foregroundStyle(Theme.accept)
                    BarMark(x: .value("Recommendation", "CONSIDER"), y: .value("Offers", stats.consider))
                        .foregroundStyle(Theme.consider)
                    BarMark(x: .value("Recommendation", "DECLINE"), y: .value("Offers", stats.decline))
                        .foregroundStyle(Theme.decline)
                    if stats.needsVerification > 0 {
                        BarMark(x: .value("Recommendation", "VERIFY"), y: .value("Offers", stats.needsVerification))
                            .foregroundStyle(Theme.verify)
                    }
                }
                .frame(height: 160)
                .accessibilityLabel("\(stats.accept) accept, \(stats.consider) consider, \(stats.decline) decline")
                ValueRow(title: "Offers analyzed", value: "\(stats.analyzed)")
                if let payout = stats.averagePayout {
                    ValueRow(title: "Average payout", value: Fmt.money(payout))
                }
                if let miles = stats.averageMiles {
                    ValueRow(title: "Average miles", value: Fmt.miles(miles))
                }
                if let perMile = stats.averagePayoutPerMile {
                    ValueRow(title: "Average $ / mile offered", value: Fmt.rate(perMile, unit: "mi"))
                }
                ValueRow(title: "You accepted / declined", value: "\(stats.userAccepted) / \(stats.userDeclined)")
                if let agreement = stats.agreementRate {
                    ValueRow(title: "You followed DashProfit", value: Fmt.percent(agreement), note: "Of ACCEPT/DECLINE offers where you recorded a decision")
                }
            }
        } header: {
            DPHeader("Offers analyzed")
        } footer: {
            Text("Analyzed offers are not income: you may have declined them, and the payout shown on an offer can differ from what you are paid.")
        }
    }

    private func earningsSection(_ e: StatisticsReport.EarningsStats) -> some View {
        Section {
            ValueRow(title: "Deliveries logged", value: "\(e.completedDeliveries)")
            ValueRow(title: "Actual pay", value: Fmt.money(e.totalPay))
            ValueRow(title: "Time", value: Fmt.minutes(e.totalMinutes))
            if let hourly = e.hourly {
                ValueRow(title: "Actual $ / hour", value: Fmt.rate(hourly, unit: "hr"))
            }
            if e.recordedMiles > 0 {
                ValueRow(title: "Miles recorded", value: Fmt.miles(e.recordedMiles))
                if let perMile = e.payPerMile {
                    ValueRow(title: "Actual $ / mile", value: Fmt.rate(perMile, unit: "mi"))
                }
                ValueRow(title: "Est. vehicle expenses", value: Fmt.money(e.estimatedVehicleExpenses), note: "\(Fmt.money(model.settings.vehicleCostPerMile))/mi × recorded miles")
                ValueRow(title: "Est. net", value: Fmt.money(e.estimatedNet))
                if let netHourly = e.estimatedNetHourly {
                    ValueRow(title: "Est. net / hour", value: Fmt.rate(netHourly, unit: "hr"))
                }
            }
        } header: {
            DPHeader("Earnings you logged")
        } footer: {
            Text("Only deliveries you log with actual pay count here. Time between orders is not included, so real hourly earnings over a whole shift are lower.")
        }
    }
}

struct DeliveryRow: View {
    var delivery: DeliveryRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(Fmt.money(delivery.actualPay)).font(.headline.monospacedDigit())
                Text("· \(Fmt.minutes(delivery.actualMinutes))")
                    .foregroundStyle(.secondary)
                if let miles = delivery.actualMiles {
                    Text("· \(Fmt.miles(miles))").foregroundStyle(.secondary)
                }
                Spacer()
                Text(delivery.date.shortDateTime).font(.caption).foregroundStyle(.secondary)
            }
            if !delivery.merchantNames.isEmpty {
                Text(delivery.merchantNames.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
