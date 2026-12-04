import CoreLocation
import DashProfitCore
import MapKit
import SwiftUI

/// One trip: route, purpose, miles correction and note.
struct TripDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Bindable var trip: TripRecord
    @State private var confirmDelete = false

    private var correctedMiles: Binding<Decimal?> {
        Binding(
            get: { trip.correctedMilesHundredths.map(DecimalMath.fromHundredths) },
            set: { trip.correctedMilesHundredths = $0.map { DecimalMath.hundredths(max(0, min($0, 2000))) } }
        )
    }

    private var endBinding: Binding<Date> {
        Binding(get: { trip.endedAt ?? trip.startedAt }, set: { trip.endedAt = max(trip.startedAt, $0) })
    }

    var body: some View {
        DPForm {
            let route = trip.route
            if route.count >= 2 {
                Section {
                    TripMap(route: route)
                        .frame(height: 220)
                        .listRowInsets(EdgeInsets())
                }
            }

            Section {
                HStack {
                    Text("Distance")
                    Spacer()
                    Text(Fmt.miles(trip.miles))
                        .font(.title3.weight(.bold).monospacedDigit())
                }
                if trip.source != .entered {
                    HStack {
                        Text("Measured by GPS")
                        Spacer()
                        Text(Fmt.miles(trip.trackedMiles)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                OptionalDecimalField(title: trip.source == .entered ? "Miles" : "Corrected miles", value: correctedMiles, suffix: "mi", placeholder: trip.source == .entered ? "0.0" : "optional", fractionDigits: 1)
            } header: {
                DPHeader("Miles")
            } footer: {
                Text(trip.source == .entered ? "Entered by hand." : "Enter a correction if GPS missed part of the drive (for example, the app was stopped or the signal was weak). Leave it empty to use the GPS distance.")
            }

            Section(dp: "Purpose") {
                Picker("Purpose", selection: $trip.purpose) {
                    ForEach(TripPurpose.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section(dp: "Time") {
                if trip.isActive {
                    LabeledContent("Started", value: trip.startedAt.shortDateTime)
                    Text("Recording now. End it from the Mileage tab.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    DatePicker("Started", selection: $trip.startedAt)
                    DatePicker("Ended", selection: endBinding, in: trip.startedAt...)
                }
                LabeledContent("Recorded", value: sourceText)
                if trip.wasInterrupted {
                    Label("Recording was interrupted while DashProfit was stopped. Miles driven during the gap may be missing.", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                        .font(.caption)
                        .foregroundStyle(Theme.consider)
                }
            }

            Section(dp: "Note") {
                TextField("Optional", text: $trip.note, axis: .vertical)
            }

            if !trip.isActive {
                Section {
                    Button("Delete Trip", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .navigationTitle(trip.startedAt.formatted(date: .abbreviated, time: .omitted))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { model.profit.save() }
        .confirmationDialog("Delete this trip?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Trip", role: .destructive) {
                model.profit.delete(trip)
                dismiss()
            }
        }
    }

    private var sourceText: String {
        switch trip.source {
        case .manual: return "Started by you"
        case .automatic: return "Detected automatically"
        case .entered: return "Entered by hand"
        }
    }
}

struct TripMap: View {
    var route: [GeoPoint]

    private var coordinates: [CLLocationCoordinate2D] {
        route.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    var body: some View {
        let coords = coordinates
        Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
            MapPolyline(coordinates: coords)
                .stroke(Theme.purple, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            if let first = coords.first {
                Annotation("Start", coordinate: first) {
                    Circle().fill(Theme.onFill).frame(width: 10, height: 10)
                        .overlay(Circle().strokeBorder(Theme.purpleFill, lineWidth: 2))
                }
            }
            if let last = coords.last {
                Annotation("End", coordinate: last) {
                    Circle().fill(Theme.purpleFill).frame(width: 12, height: 12)
                        .overlay(Circle().strokeBorder(Theme.onFill, lineWidth: 2))
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .accessibilityLabel("Map of the trip's route")
    }
}

/// A trip typed in by the driver, without GPS.
struct AddTripView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var start = Calendar.current.date(byAdding: .hour, value: -1, to: Date()) ?? Date()
    @State private var end = Date()
    @State private var miles: Decimal?
    @State private var purpose: TripPurpose = .business
    @State private var note = ""

    private var validation: String? {
        guard let miles, miles > 0, miles <= 2000 else { return "Enter the miles driven." }
        guard end >= start else { return "The trip must end after it starts." }
        return nil
    }

    var body: some View {
        NavigationStack {
            DPForm {
                Section {
                    OptionalDecimalField(title: "Miles", value: $miles, suffix: "mi", placeholder: "0.0", fractionDigits: 1)
                    DatePicker("Started", selection: $start)
                    DatePicker("Ended", selection: $end, in: start...)
                } header: {
                    DPHeader("Trip")
                } footer: {
                    Text("Use your odometer or a map for the distance. Typed trips count like tracked ones.")
                }
                Section(dp: "Purpose") {
                    Picker("Purpose", selection: $purpose) {
                        ForEach(TripPurpose.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section(dp: "Note") {
                    TextField("Optional", text: $note, axis: .vertical)
                }
            }
            .navigationTitle("Add Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard validation == nil, let miles else { return }
                        model.profit.addManualTrip(start: start, end: end, miles: miles, purpose: purpose, note: note)
                        Haptics.tap()
                        dismiss()
                    }
                    .disabled(validation != nil)
                }
            }
        }
    }
}

/// What iOS allows, in plain words.
struct TrackingHelpView: View {
    var body: some View {
        DPForm {
            Section(dp: "Recording a trip") {
                HelpRow(symbol: "location.fill", title: "Start and end it yourself", text: "Tap Start Trip when you begin driving for work and End Trip when you're done. Recording continues while you use the Dasher app or the screen is off; iOS shows a location indicator the whole time.")
                HelpRow(symbol: "line.3.horizontal.decrease", title: "Filtered readings", text: "Readings less accurate than your limit, sudden GPS jumps and the drift of a parked phone are ignored, so sitting at a restaurant does not add miles.")
                HelpRow(symbol: "battery.75percent", title: "Battery", text: "GPS uses battery. When you stay parked for a few minutes DashProfit switches to low-power location and returns to full accuracy as soon as you drive. Keep the iPhone charging on long shifts.")
            }
            Section(dp: "iOS limits") {
                HelpRow(symbol: "xmark.app", title: "If DashProfit is closed", text: "Swiping DashProfit away in the app switcher stops location updates. Open DashProfit again to keep recording or end the trip at its last reading. With Always access, iOS may reopen DashProfit in the background after you move a significant distance.")
                HelpRow(symbol: "car.side", title: "Automatic trips", text: "Need Always location access. iOS only wakes DashProfit after the iPhone moves several hundred meters, so the first part of a drive can be missed; correct the trip's miles if needed. Short drives may not be detected.")
                HelpRow(symbol: "location.slash", title: "Weak signal", text: "Parking garages, tunnels and dense downtown areas give poor GPS. Distance during those stretches may be lower than the real drive.")
                HelpRow(symbol: "scope", title: "Precise Location", text: "Must be on (iOS Settings › DashProfit › Location). Approximate location can't measure driving distance.")
            }
            Section(dp: "Privacy") {
                HelpRow(symbol: "lock.shield", title: "Stays on this iPhone", text: "Routes and locations are stored only on this iPhone and are never uploaded. Delete any trip, or all trips in Settings › Data.")
            }
        }
        .navigationTitle("How Tracking Works")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct HelpRow: View {
    var symbol: String
    var title: String
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.purple)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
