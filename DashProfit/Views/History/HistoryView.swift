import DashProfitCore
import SwiftData
import SwiftUI

enum HistoryFilter: String, CaseIterable, Identifiable {
    case all, accept, consider, decline, verify, iAccepted, iDeclined

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All Offers"
        case .accept: return "ACCEPT"
        case .consider: return "CONSIDER"
        case .decline: return "DECLINE"
        case .verify: return "Needed Verification"
        case .iAccepted: return "I Accepted"
        case .iDeclined: return "I Declined"
        }
    }

    func matches(_ record: OfferRecord) -> Bool {
        switch self {
        case .all: return true
        case .accept: return record.verdict == .accept
        case .consider: return record.verdict == .consider
        case .decline: return record.verdict == .decline
        case .verify: return record.verdict == nil
        case .iAccepted: return record.userDecision == .accepted
        case .iDeclined: return record.userDecision == .declined
        }
    }
}

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \OfferRecord.date, order: .reverse) private var records: [OfferRecord]
    @State private var filter: HistoryFilter = .all
    @State private var search = ""

    private var filtered: [OfferRecord] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return records.filter { record in
            filter.matches(record) && (query.isEmpty || record.merchantSummary.lowercased().contains(query))
        }
    }

    private var groups: [(day: Date, records: [OfferRecord])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0] ?? []) }
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.historyPath) {
            DPList {
                ForEach(groups, id: \.day) { group in
                    Section(dp: group.day.formatted(date: .complete, time: .omitted)) {
                        ForEach(group.records) { record in
                            NavigationLink(value: record.id) {
                                HistoryRow(record: record, settings: model.settings)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    model.repository.delete(record)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    model.setDecision(.accepted, for: record.id)
                                } label: {
                                    Label("I Accepted", systemImage: "checkmark")
                                }
                                .tint(Theme.accept)
                                Button {
                                    model.setDecision(.declined, for: record.id)
                                } label: {
                                    Label("I Declined", systemImage: "xmark")
                                }
                                .tint(Theme.decline)
                            }
                        }
                    }
                }
            }
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView(
                        records.isEmpty ? "No Offers Yet" : "No Matches",
                        systemImage: "tray",
                        description: Text(records.isEmpty ? "Offers you analyze appear here." : "Try another filter or search.")
                    )
                }
            }
            .searchable(text: $search, prompt: "Restaurant")
            .navigationTitle("Offer History")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Filter", selection: $filter) {
                            ForEach(HistoryFilter.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        Label("Filter", systemImage: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                }
            }
            .navigationDestination(for: UUID.self) { id in
                OfferDetailView(recordID: id)
            }
        }
    }
}

struct HistoryRow: View {
    var record: OfferRecord
    var settings: DecisionSettings

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: Theme.symbol(for: record.verdict))
                .font(.title2)
                .foregroundStyle(Theme.color(for: record.verdict))
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(Theme.label(for: record.verdict))
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Theme.color(for: record.verdict))
                    if let score = record.score, record.verdict != nil {
                        Text("· \(score)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(record.date.shortTime)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(NotificationComposer.keyLine(for: Offer(payout: record.payout, miles: record.miles), settings: settings))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                HStack {
                    Text(record.merchantSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    if let decision = record.userDecision {
                        Label(decision.title, systemImage: decision == .accepted ? "checkmark.circle" : "xmark.circle")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}
