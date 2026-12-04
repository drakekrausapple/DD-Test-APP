import CoreLocation
import DashProfitCore
import SwiftData
import SwiftUI

struct MileageView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TripRecord.startedAt, order: .reverse) private var trips: [TripRecord]
    @Environment(StoreService.self) private var store
    @State private var showAddTrip = false
    @State private var showPaywall = false
    @State private var confirmClassify: TripPurpose?

    private var groups: [(day: Date, trips: [TripRecord])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: trips.filter { !$0.isActive }) { calendar.startOfDay(for: $0.startedAt) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0] ?? []) }
    }

    private var unclassified: [TripRecord] { trips.filter { !$0.isActive && $0.purpose == .unclassified } }

    var body: some View {
        NavigationStack {
            DPList {
                Section(dp: "Tracking") {
                    TripControl()
                }
                Section(dp: "This week") {
                    weekTiles
                }
                ForEach(groups, id: \.day) { group in
                    Section {
                        ForEach(group.trips) { trip in
                            NavigationLink {
                                TripDetailView(trip: trip)
                            } label: {
                                TripRow(trip: trip)
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    model.profit.classify([trip], as: .business)
                                    Haptics.tap()
                                } label: {
                                    Label("Business", systemImage: "briefcase")
                                }
                                .tint(Theme.purpleFill)
                                Button {
                                    model.profit.classify([trip], as: .personal)
                                    Haptics.tap()
                                } label: {
                                    Label("Personal", systemImage: "person")
                                }
                                .tint(.gray)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    model.profit.delete(trip)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } header: {
                        HStack {
                            DPHeader(group.day.formatted(date: .complete, time: .omitted))
                            Spacer()
                            Text(Fmt.miles(group.trips.filter { $0.purpose == .business }.reduce(Decimal(0)) { $0 + $1.miles }) + " business")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.primary)
                        }
                    }
                }
                if trips.isEmpty {
                    Section {
                        Text("Trips you record appear here. Start a trip when you begin driving for work, or add one by hand.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Mileage")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        TrackingHelpView()
                    } label: {
                        Image(systemName: "info.circle")
                            .accessibilityLabel("How mileage tracking works")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showAddTrip = true } label: {
                            Label("Add Trip by Hand", systemImage: "square.and.pencil")
                        }
                        if !unclassified.isEmpty && !store.allows(.advancedMileage) {
                            Button { showPaywall = true } label: {
                                Label("Classify \(unclassified.count) at Once (Pro)", systemImage: "lock")
                            }
                        } else if !unclassified.isEmpty {
                            Button { confirmClassify = .business } label: {
                                Label("Mark \(unclassified.count) Unclassified as Business", systemImage: "briefcase")
                            }
                            Button { confirmClassify = .personal } label: {
                                Label("Mark \(unclassified.count) Unclassified as Personal", systemImage: "person")
                            }
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Theme.purple)
                            .accessibilityLabel("Add or classify trips")
                    }
                }
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView(highlight: .advancedMileage, inSheet: true)
            }
            .sheet(isPresented: $showAddTrip) {
                AddTripView()
            }
            .confirmationDialog(
                "Classify trips?",
                isPresented: Binding(get: { confirmClassify != nil }, set: { if !$0 { confirmClassify = nil } }),
                titleVisibility: .visible,
                presenting: confirmClassify
            ) { purpose in
                Button("Mark \(unclassified.count) as \(purpose.title)") {
                    model.profit.classify(unclassified, as: purpose)
                }
            }
        }
    }

    private var weekTiles: some View {
        let week = ReportPeriod.week(Date()).interval()
        let summary = ProfitCalculator.summary(
            earnings: [], trips: trips.map(\.fact), expenses: [], settings: model.profitSettings, interval: week
        )
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                MetricTile(title: "Business", value: Fmt.miles(summary.businessMiles))
                MetricTile(title: "Personal", value: Fmt.miles(summary.personalMiles))
                MetricTile(title: "Unclassified", value: Fmt.miles(summary.unclassifiedMiles), caption: unclassified.isEmpty ? nil : "Swipe right on a trip to classify it")
                if let deduction = summary.mileageDeductionEstimate {
                    MetricTile(title: "Est. mileage deduction", value: Fmt.money(deduction), caption: "Estimate at your rate, not tax advice")
                } else {
                    MetricTile(title: "Est. vehicle cost", value: Fmt.money(DecimalMath.round(summary.businessMiles * model.profitSettings.vehicle.operatingCostPerMile, scale: 2)), caption: "\(Fmt.money(model.profitSettings.vehicle.operatingCostPerMile))/mi estimate")
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Start/stop, live distance, GPS state and recovery of an interrupted trip.
struct TripControl: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var newTripPurpose: TripPurpose = .business
    var compact = false

    var body: some View {
        let tracker = model.tracker
        VStack(alignment: .leading, spacing: 12) {
            if let prompt = tracker.recoveryPrompt {
                recovery(prompt)
            } else if tracker.isRecording, let start = tracker.activeTripStartedAt {
                recording(tracker: tracker, start: start)
            } else {
                idle(tracker: tracker)
            }
            if let problem = tracker.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.consider)
            }
            if !compact {
                permissionNotes(tracker: tracker)
            }
        }
        .padding(.vertical, 4)
    }

    private func recovery(_ prompt: MileageTracker.RecoveryPrompt) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Trip interrupted", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                .font(.headline)
                .foregroundStyle(Theme.purple)
            Text("A trip started at \(prompt.startedAt.shortTime) was still recording when DashProfit stopped. It has \(Fmt.miles(prompt.miles)); its last GPS reading was at \(prompt.lastReadingAt.shortTime).")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack {
                Button("End at \(prompt.lastReadingAt.shortTime)") { model.tracker.endRecoveredTrip() }
                    .buttonStyle(DPOutlineButtonStyle())
                Button("Keep Recording") { model.tracker.continueRecoveredTrip() }
                    .buttonStyle(DPPrimaryButtonStyle())
            }
        }
    }

    private func recording(tracker: MileageTracker, start: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.miles(tracker.liveMiles))
                        .font(.system(size: compact ? 30 : 40, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                        .animation(.snappy, value: tracker.liveMeters)
                    TimelineView(.periodic(from: start, by: 1)) { context in
                        Text(Self.elapsed(from: start, to: context.date))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                SignalBadge(signal: tracker.signal, power: tracker.power)
            }
            .accessibilityElement(children: .combine)
            if !compact {
                Picker("Purpose", selection: Binding(get: { tracker.activeTripPurpose }, set: { tracker.setActivePurpose($0) })) {
                    ForEach(TripPurpose.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Text(tracker.activeTripSource == .automatic ? "Detected automatically. It ends by itself after you stay parked." : "Recording in the background until you end it. iOS shows the location indicator meanwhile.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                tracker.stopTrip()
                Haptics.tap()
            } label: {
                Label("End Trip", systemImage: "stop.fill")
            }
            .buttonStyle(DPPrimaryButtonStyle())
        }
    }

    private func idle(tracker: MileageTracker) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !compact {
                Picker("Purpose", selection: $newTripPurpose) {
                    ForEach(TripPurpose.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Button {
                tracker.startTrip(purpose: compact ? .business : newTripPurpose)
                Haptics.tap()
            } label: {
                Label(compact ? "Start Business Trip" : "Start Trip", systemImage: "location.fill")
            }
            .buttonStyle(DPPrimaryButtonStyle())
            .disabled(tracker.authorization == .denied || tracker.authorization == .restricted)
            HStack(spacing: 6) {
                Image(systemName: tracker.isMonitoringForDrives ? "car.side.fill" : "car.side")
                    .foregroundStyle(tracker.isMonitoringForDrives ? Theme.purple : .secondary)
                Text(tracker.isMonitoringForDrives ? "Automatic trips are on" : "Automatic trips are off")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func permissionNotes(tracker: MileageTracker) -> some View {
        switch tracker.authorization {
        case .denied, .restricted:
            VStack(alignment: .leading, spacing: 6) {
                Text("Location access is off for DashProfit, so trips can't be recorded. You can still add trips by hand.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open iOS Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .font(.caption.weight(.semibold))
            }
        case .notDetermined:
            Text("iOS asks for location access when you start your first trip. Location stays on this iPhone.")
                .font(.caption)
                .foregroundStyle(.secondary)
        default:
            if !tracker.hasFullAccuracy {
                Text("Precise Location is off, so distances will be rough. Turn on Precise Location in iOS Settings › DashProfit › Location.")
                    .font(.caption)
                    .foregroundStyle(Theme.consider)
            }
        }
    }

    static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

struct SignalBadge: View {
    var signal: MileageTracker.Signal
    var power: TrackingPower

    private var text: String {
        switch signal {
        case .searching: return "Finding GPS"
        case .good: return power == .saver ? "Parked · saving battery" : "GPS good"
        case .weak: return "Weak GPS"
        case .unavailable: return "No location"
        }
    }

    private var symbol: String {
        switch signal {
        case .searching: return "location.magnifyingglass"
        case .good: return power == .saver ? "parkingsign.circle" : "location.fill"
        case .weak: return "location.slash"
        case .unavailable: return "location.slash.fill"
        }
    }

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(signal == .weak || signal == .unavailable ? Theme.consider : Theme.purple)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1))
    }
}

struct TripRow: View {
    var trip: TripRecord

    private var symbol: String {
        switch trip.source {
        case .manual: return "location.fill"
        case .automatic: return "car.side"
        case .entered: return "square.and.pencil"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.purple)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(Fmt.miles(trip.miles))
                        .font(.headline.monospacedDigit())
                    if trip.isCorrected {
                        Image(systemName: "pencil")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Corrected")
                    }
                    Spacer()
                    PurposeChip(purpose: trip.purpose)
                }
                HStack {
                    Text(timeRange)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if trip.wasInterrupted {
                        Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                            .font(.caption)
                            .foregroundStyle(Theme.consider)
                            .accessibilityLabel("Recording was interrupted")
                    }
                    Spacer()
                    if !trip.note.isEmpty {
                        Text(trip.note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var timeRange: String {
        let start = trip.startedAt.shortTime
        guard let end = trip.endedAt else { return "\(start) – now" }
        let minutes = Int(end.timeIntervalSince(trip.startedAt) / 60)
        return "\(start) – \(end.shortTime) · \(minutes) min"
    }
}

struct PurposeChip: View {
    var purpose: TripPurpose

    var body: some View {
        Text(purpose.title.uppercased())
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(purpose == .business ? Theme.onFill : (purpose == .personal ? Color.primary : Theme.purple))
            .background(purpose == .business ? Theme.purpleFill : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(purpose == .business ? Color.clear : Theme.outline, lineWidth: 1))
    }
}
