import DashProfitCore
import SwiftData
import SwiftUI

struct RestaurantsView: View {
    @Environment(AppModel.self) private var model
    @State private var showAddWait = false
    @State private var search = ""

    private var insights: [RestaurantInsight] {
        let query = search.lowercased()
        return model.knowledge.insights.values
            .filter { query.isEmpty || $0.displayName.lowercased().contains(query) }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    var body: some View {
        DPList {
            Section {
                Text("DashProfit uses your own recorded waits. Until a restaurant has \(model.settings.restaurantMinimumSamples) visits, it uses the default wait (\(Fmt.minutes(model.settings.defaultRestaurantWaitMinutes))) adjusted by your rating.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if insights.isEmpty {
                ContentUnavailableView("No Restaurant History", systemImage: "fork.knife", description: Text("Log deliveries with wait times, add a wait, or rate a restaurant from an offer."))
            }
            ForEach(insights, id: \.key) { insight in
                NavigationLink {
                    RestaurantDetailView(key: insight.key)
                } label: {
                    RestaurantRow(insight: insight)
                }
            }
        }
        .searchable(text: $search, prompt: "Restaurant")
        .navigationTitle("Restaurants")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddWait = true
                } label: {
                    Label("Add Wait", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showAddWait) {
            AddWaitView()
        }
    }
}

struct RestaurantRow: View {
    var insight: RestaurantInsight

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(insight.displayName).font(.headline)
                Spacer()
                Text(insight.rating.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ratingColor)
            }
            HStack(spacing: 10) {
                if let median = insight.medianWait {
                    Text("Median \(Fmt.minutes(median))")
                }
                Text("Expected \(Fmt.minutes(insight.expectedWait))")
                Text("\(insight.sampleCount) waits")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var ratingColor: Color {
        switch insight.rating {
        case .fast: return Theme.accept
        case .average, .unrated: return .secondary
        case .slow: return Theme.consider
        case .avoid: return Theme.decline
        }
    }
}

struct RestaurantDetailView: View {
    @Environment(AppModel.self) private var model
    var key: String
    @Query(sort: \WaitRecord.date, order: .reverse) private var allWaits: [WaitRecord]

    var body: some View {
        let insight = model.knowledge.insights[key]
        let waits = allWaits.filter { $0.merchantKey == key }
        DPList {
            if let insight {
                Section(dp: "Rating") {
                    Picker("Your rating", selection: Binding(
                        get: { insight.rating },
                        set: { model.setRating($0, for: insight.displayName) }
                    )) {
                        ForEach(RestaurantRating.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if insight.rating == .avoid && model.settings.declineAvoidedRestaurants {
                        Text("Offers from this restaurant are always DECLINE (Settings › Requirements).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section(dp: "Waits") {
                    ValueRow(title: "Expected wait used in estimates", value: Fmt.minutes(insight.expectedWait), note: insight.hasInformedWait ? nil : "Default — not enough history yet")
                    if let median = insight.medianWait { ValueRow(title: "Median", value: Fmt.minutes(median)) }
                    if let p75 = insight.p75Wait { ValueRow(title: "75th percentile", value: Fmt.minutes(p75)) }
                    if let share = insight.longWaitShare { ValueRow(title: "Waits over 10 min", value: Fmt.percent(share)) }
                    ValueRow(title: "Recorded waits", value: "\(insight.sampleCount)")
                }
                if insight.completedOrders > 0 {
                    Section(dp: "Your deliveries") {
                        ValueRow(title: "Completed", value: "\(insight.completedOrders)")
                        if let hourly = insight.historicalHourly { ValueRow(title: "Actual $ / hour", value: Fmt.rate(hourly, unit: "hr")) }
                        if let net = insight.averageNetProfit { ValueRow(title: "Average est. net", value: Fmt.money(net)) }
                    }
                }
            }
            Section(dp: "Wait history") {
                if waits.isEmpty {
                    Text("No waits recorded.").foregroundStyle(.secondary)
                }
                ForEach(waits) { wait in
                    HStack {
                        Text(Fmt.minutes(wait.minutes)).monospacedDigit()
                        Spacer()
                        Text(wait.date.shortDateTime).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onDelete { offsets in
                    for index in offsets { model.repository.delete(waits[index]) }
                    model.rebuildKnowledge()
                }
            }
        }
        .navigationTitle(insight?.displayName ?? "Restaurant")
    }
}

struct AddWaitView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var minutes: Decimal?
    @State private var rating: RestaurantRating = .unrated

    var body: some View {
        NavigationStack {
            DPForm {
                Section {
                    TextField("Restaurant name", text: $name)
                        .textInputAutocapitalization(.words)
                    OptionalDecimalField(title: "Wait", value: $minutes, suffix: "min", placeholder: "optional", fractionDigits: 0)
                    Picker("Rating", selection: $rating) {
                        ForEach(RestaurantRating.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } footer: {
                    Text("Wait is from arriving at the restaurant to having the order.")
                }
            }
            .navigationTitle("Add Restaurant Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        if let minutes, minutes >= 0, minutes <= 180 {
                            model.recordWait(merchantName: trimmed, minutes: minutes)
                        }
                        if rating != .unrated {
                            model.setRating(rating, for: trimmed)
                        }
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (minutes == nil && rating == .unrated))
                }
            }
        }
    }
}
