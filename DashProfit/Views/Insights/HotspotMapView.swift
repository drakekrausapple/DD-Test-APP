import CoreLocation
import DashProfitCore
import MapKit
import SwiftData
import SwiftUI

/// Where the driver's past deliveries were, from earnings logged with a location.
/// Historical only: DashProfit has no access to live demand.
struct HotspotMapView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<DeliveryRecord> { $0.latitude != nil }, sort: \DeliveryRecord.date) private var located: [DeliveryRecord]
    @State private var dayPart: DayPart?
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: String?

    var body: some View {
        let facts = located.map { $0.fact() }
        let cells = HotspotEngine.cells(earnings: facts, dayPart: dayPart)
        DPList {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip(nil, title: "All day")
                        ForEach(DayPart.allCases) { part in
                            chip(part, title: part.title)
                        }
                    }
                    .padding(.vertical, 2)
                }
                if let dayPart {
                    Text(dayPart.hoursLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                if cells.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(located.isEmpty ? "No delivery locations yet" : "No area has enough deliveries yet")
                            .font(.subheadline.weight(.semibold))
                        Text(located.isEmpty
                            ? "Locations are saved when you log earnings while a mileage trip is recording (Settings › Mileage Tracking › Save delivery locations)."
                            : "An area appears once it has at least \(HotspotEngine.minimumDeliveriesPerCell) deliveries\(dayPart == nil ? "" : " in this part of the day").")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } else {
                    Map(position: $position) {
                        ForEach(cells) { cell in
                            MapCircle(center: coordinate(cell.center), radius: 420)
                                .foregroundStyle(Theme.purpleFill.opacity(0.15 + 0.5 * cell.intensity))
                                .stroke(selected == cell.id ? Theme.onFill : Theme.purple, lineWidth: selected == cell.id ? 2 : 1)
                        }
                    }
                    .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
                    .frame(height: 300)
                    .listRowInsets(EdgeInsets())
                    .accessibilityLabel("Map of areas with your past deliveries")
                }
            } footer: {
                Text("Historical areas from your own logged deliveries (about 800 m squares). This is not live demand; Gigvanta can't see current orders on any platform.")
            }

            if !cells.isEmpty {
                Section(dp: "Busiest areas") {
                    ForEach(Array(cells.prefix(8).enumerated()), id: \.element.id) { index, cell in
                        Button {
                            selected = cell.id
                            withAnimation(.snappy) {
                                position = .region(MKCoordinateRegion(center: coordinate(cell.center), latitudinalMeters: 3_000, longitudinalMeters: 3_000))
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(Theme.purple)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(cell.deliveries) deliveries on \(cell.distinctDays) \(cell.distinctDays == 1 ? "day" : "days")")
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(Fmt.money(cell.averagePay)) average · \(Fmt.money(cell.gross)) total")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "scope").foregroundStyle(Theme.purple)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows this area on the map")
                    }
                }
            }

            let best = HotspotEngine.bestAreas(earnings: facts)
            if !best.isEmpty && dayPart == nil {
                Section {
                    ForEach(best, id: \.dayPart) { item in
                        LabeledContent(item.dayPart.title, value: "\(item.cell.deliveries) deliveries · \(Fmt.money(item.cell.averagePay)) avg")
                    }
                } header: {
                    DPHeader("Busiest area by time of day")
                } footer: {
                    Text("Shown when an area has at least 3 deliveries on 2 different days in that part of the day.")
                }
            }
        }
        .navigationTitle("Hotspot Map")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: dayPart) { _, _ in
            selected = nil
            position = .automatic
        }
    }

    private func coordinate(_ point: GeoPoint) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
    }

    private func chip(_ part: DayPart?, title: String) -> some View {
        Button(title) {
            dayPart = part
            Haptics.tap()
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .foregroundStyle(dayPart == part ? Theme.onFill : Theme.purple)
        .background(dayPart == part ? Theme.purpleFill : Color.clear, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1))
        .buttonStyle(.plain)
        .accessibilityAddTraits(dayPart == part ? .isSelected : [])
    }
}
