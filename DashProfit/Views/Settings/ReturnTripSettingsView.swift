import DashProfitCore
import MapKit
import SwiftUI

extension ReturnTripSettings.UnknownDestinationPolicy {
    var title: String {
        switch self {
        case .fractionOfTrip: return "Assume part of the trip"
        case .fixedMiles: return "Assume fixed miles"
        case .markUnknown: return "Don't guess"
        }
    }
}

struct ReturnTripSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        DPForm {
            Section {
                NavigationLink { AreasEditorView() } label: {
                    SettingsRow(title: "Areas", detail: "\(model.settings.returnTrip.areas.count) defined", symbol: "map")
                }
                NavigationLink { HotspotsEditorView() } label: {
                    SettingsRow(title: "Hotspots", detail: "\(model.settings.returnTrip.hotspots.count) defined", symbol: "mappin.and.ellipse")
                }
            } footer: {
                Text("Preferred areas need no drive back. Outlying areas have a known drive back to busy zones. Hotspots are places you like to wait for orders.")
            }

            Section {
                Picker("Policy", selection: $model.settings.returnTrip.unknownPolicy) {
                    ForEach(ReturnTripSettings.UnknownDestinationPolicy.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                switch model.settings.returnTrip.unknownPolicy {
                case .fractionOfTrip:
                    DecimalField(title: "Share of trip", value: $model.settings.returnTrip.unknownFraction, suffix: "×", fractionDigits: 2, range: 0...2)
                    DecimalField(title: "At most", value: $model.settings.returnTrip.unknownFractionCapMiles, suffix: "mi", fractionDigits: 1, range: 0...100)
                case .fixedMiles:
                    DecimalField(title: "Return miles", value: $model.settings.returnTrip.unknownFixedMiles, suffix: "mi", fractionDigits: 1, range: 0...100)
                case .markUnknown:
                    EmptyView()
                }
            } header: {
                DPHeader("When the destination is unknown")
            } footer: {
                Text("Assumed return miles lower the confidence of the result. “Don't guess” leaves the return out of the score and moves its weight to known factors.")
            }

            Section {
                DecimalField(title: "Road vs straight line", value: $model.settings.returnTrip.roadCircuityFactor, suffix: "×", fractionDigits: 2, range: 1...3)
                DecimalField(title: "Hotspot radius", value: $model.settings.returnTrip.hotspotRadiusMiles, suffix: "mi", fractionDigits: 1, range: 0...20)
                Toggle("Look up destinations (network)", isOn: $model.settings.returnTrip.useGeocoding)
            } header: {
                DPHeader("Coordinates")
            } footer: {
                Text("Used when a destination has a known location: straight-line distance × this factor estimates road miles.")
            }
        }
        .navigationTitle("Return Trips")
    }
}

struct AreasEditorView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: DeliveryArea?

    var body: some View {
        DPList {
            ForEach(DeliveryArea.Kind.allCases, id: \.self) { kind in
                let areas = model.settings.returnTrip.areas.filter { $0.kind == kind }
                Section(dp: kind == .preferred ? "Preferred areas" : "Outlying areas") {
                    if areas.isEmpty {
                        Text(kind == .preferred ? "None yet. Add the busy areas you like to work." : "None yet. Add areas where you usually have to drive back.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(areas) { area in
                        Button {
                            editing = area
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(area.name).foregroundStyle(.primary)
                                Text(areaDetail(area)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { areas[$0].id }
                        model.settings.returnTrip.areas.removeAll { ids.contains($0.id) }
                    }
                }
            }
        }
        .navigationTitle("Areas")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editing = DeliveryArea(name: "", kind: .preferred)
                } label: {
                    Label("Add Area", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editing) { area in
            AreaEditView(area: area) { saved in
                if let index = model.settings.returnTrip.areas.firstIndex(where: { $0.id == saved.id }) {
                    model.settings.returnTrip.areas[index] = saved
                } else {
                    model.settings.returnTrip.areas.append(saved)
                }
            }
        }
    }

    private func areaDetail(_ area: DeliveryArea) -> String {
        var parts: [String] = []
        if !area.keywords.isEmpty { parts.append(area.keywords.joined(separator: ", ")) }
        if let radius = area.radiusMiles, area.center != nil { parts.append("\(Fmt.miles(radius)) radius") }
        if area.kind == .outlying { parts.append("\(Fmt.miles(area.returnMiles)) back") }
        return parts.isEmpty ? "No keywords or map location yet" : parts.joined(separator: " · ")
    }
}

struct AreaEditView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var area: DeliveryArea
    @State private var keywordsText: String
    var onSave: (DeliveryArea) -> Void

    init(area: DeliveryArea, onSave: @escaping (DeliveryArea) -> Void) {
        _area = State(initialValue: area)
        _keywordsText = State(initialValue: area.keywords.joined(separator: ", "))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            DPForm {
                Section {
                    TextField("Name (e.g. Downtown)", text: $area.name)
                        .textInputAutocapitalization(.words)
                    Picker("Type", selection: $area.kind) {
                        Text("Preferred").tag(DeliveryArea.Kind.preferred)
                        Text("Outlying").tag(DeliveryArea.Kind.outlying)
                    }
                    .pickerStyle(.segmented)
                    if area.kind == .outlying {
                        DecimalField(title: "Drive back to a busy area", value: $area.returnMiles, suffix: "mi", fractionDigits: 1, range: 0...100)
                    }
                }
                Section {
                    TextField("City, neighborhood or ZIP, comma separated", text: $keywordsText)
                        .textInputAutocapitalization(.words)
                } header: {
                    DPHeader("Matching words")
                } footer: {
                    Text("Matched against the destination text on the offer, e.g. “Elk Grove, 95757”.")
                }
                Section {
                    PinPickerMap(point: $area.center, radiusMiles: area.radiusMiles)
                    OptionalDecimalField(title: "Radius", value: $area.radiusMiles, suffix: "mi", placeholder: "optional", fractionDigits: 1)
                    if area.center != nil {
                        Button("Remove Map Location", role: .destructive) { area.center = nil }
                    }
                } header: {
                    DPHeader("Map location (optional)")
                } footer: {
                    Text("Tap the map to place the center. Used when a destination has coordinates.")
                }
            }
            .navigationTitle(area.name.isEmpty ? "New Area" : area.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var saved = area
                        saved.name = saved.name.trimmingCharacters(in: .whitespaces)
                        saved.keywords = keywordsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        if saved.center != nil && saved.radiusMiles == nil { saved.radiusMiles = 2 }
                        onSave(saved)
                        dismiss()
                    }
                    .disabled(area.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct HotspotsEditorView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Hotspot?

    var body: some View {
        DPList {
            Section {
                if model.settings.returnTrip.hotspots.isEmpty {
                    Text("No hotspots yet. Add places where you like to wait for orders.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(model.settings.returnTrip.hotspots) { hotspot in
                    Button {
                        editing = hotspot
                    } label: {
                        VStack(alignment: .leading) {
                            Text(hotspot.name).foregroundStyle(.primary)
                            Text(String(format: "%.4f, %.4f", hotspot.location.latitude, hotspot.location.longitude))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { model.settings.returnTrip.hotspots.remove(atOffsets: $0) }
            } footer: {
                Text("When an offer's destination has a location, DashProfit estimates the drive back to the nearest hotspot.")
            }
        }
        .navigationTitle("Hotspots")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editing = Hotspot(name: "", location: GeoPoint(latitude: 0, longitude: 0))
                } label: {
                    Label("Add Hotspot", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editing) { hotspot in
            HotspotEditView(hotspot: hotspot) { saved in
                if let index = model.settings.returnTrip.hotspots.firstIndex(where: { $0.id == saved.id }) {
                    model.settings.returnTrip.hotspots[index] = saved
                } else {
                    model.settings.returnTrip.hotspots.append(saved)
                }
            }
        }
    }
}

struct HotspotEditView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var point: GeoPoint?
    private let id: UUID
    var onSave: (Hotspot) -> Void

    init(hotspot: Hotspot, onSave: @escaping (Hotspot) -> Void) {
        id = hotspot.id
        _name = State(initialValue: hotspot.name)
        _point = State(initialValue: hotspot.location.isValid && !(hotspot.location.latitude == 0 && hotspot.location.longitude == 0) ? hotspot.location : nil)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            DPForm {
                TextField("Name (e.g. Downtown food court)", text: $name)
                    .textInputAutocapitalization(.words)
                Section {
                    PinPickerMap(point: $point, radiusMiles: nil)
                } footer: {
                    Text("Tap the map to place the hotspot, or use your current location.")
                }
            }
            .navigationTitle(name.isEmpty ? "New Hotspot" : name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let point else { return }
                        onSave(Hotspot(id: id, name: name.trimmingCharacters(in: .whitespaces), location: point))
                        dismiss()
                    }
                    .disabled(point == nil || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// A map where tapping sets a coordinate. "Use My Location" asks for When In Use location
/// only at that moment.
struct PinPickerMap: View {
    @Binding var point: GeoPoint?
    var radiusMiles: Decimal?

    @State private var position: MapCameraPosition = .automatic
    @State private var locator: LocationProvider?
    @State private var locationError: String?
    @State private var locating = false

    private var coordinate: CLLocationCoordinate2D? {
        point.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MapReader { proxy in
                Map(position: $position) {
                    if let coordinate {
                        Marker("", coordinate: coordinate)
                            .tint(Theme.purpleFill)
                        if let radiusMiles, radiusMiles > 0 {
                            MapCircle(center: coordinate, radius: DecimalMath.double(radiusMiles) * 1609.344)
                                .foregroundStyle(Theme.purpleFill.opacity(0.2))
                                .stroke(Theme.purple, lineWidth: 1)
                        }
                    }
                }
                .onTapGesture { location in
                    if let tapped = proxy.convert(location, from: .local) {
                        point = GeoPoint(latitude: tapped.latitude, longitude: tapped.longitude)
                    }
                }
            }
            .frame(height: 240)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            Button {
                Task { await useCurrentLocation() }
            } label: {
                Label(locating ? "Locating…" : "Use My Current Location", systemImage: "location")
            }
            .disabled(locating)
            if let locationError {
                Text(locationError).font(.caption).foregroundStyle(Theme.consider)
            }
        }
        .onAppear {
            if let coordinate {
                position = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 8000, longitudinalMeters: 8000))
            }
        }
    }

    private func useCurrentLocation() async {
        locating = true
        defer { locating = false }
        let provider = locator ?? LocationProvider()
        locator = provider
        do {
            let current = try await provider.currentLocation()
            point = current
            locationError = nil
            position = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: current.latitude, longitude: current.longitude),
                latitudinalMeters: 8000, longitudinalMeters: 8000
            ))
        } catch {
            locationError = error.localizedDescription
        }
    }
}
