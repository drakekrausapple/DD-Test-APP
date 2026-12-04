import Foundation

/// Parts of the day used to group historical hotspots.
public enum DayPart: String, CaseIterable, Sendable, Identifiable {
    case morning, lunch, afternoon, dinner, lateNight

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .morning: return "Morning"
        case .lunch: return "Lunch"
        case .afternoon: return "Afternoon"
        case .dinner: return "Dinner"
        case .lateNight: return "Late night"
        }
    }

    /// Hours covered, e.g. "11 AM–2 PM".
    public var hoursLabel: String {
        let r = range
        return AnalyticsEngine.hourRange(r.start, length: (r.end - r.start + 24) % 24)
    }

    var range: (start: Int, end: Int) {
        switch self {
        case .morning: return (5, 11)
        case .lunch: return (11, 14)
        case .afternoon: return (14, 17)
        case .dinner: return (17, 21)
        case .lateNight: return (21, 5)
        }
    }

    public static func of(hour: Int) -> DayPart {
        switch hour {
        case 5..<11: return .morning
        case 11..<14: return .lunch
        case 14..<17: return .afternoon
        case 17..<21: return .dinner
        default: return .lateNight
        }
    }
}

/// An area where the driver completed deliveries in the past.
public struct HotspotCell: Equatable, Sendable, Identifiable {
    public var id: String
    /// Average position of the deliveries in the cell.
    public var center: GeoPoint
    public var deliveries: Int
    public var gross: Decimal
    /// 0…1 relative to the busiest cell (for the heat map).
    public var intensity: Double
    public var distinctDays: Int

    public var averagePay: Decimal { deliveries > 0 ? gross / Decimal(deliveries) : 0 }
}

/// Historical hotspots from the driver's own completed deliveries. These describe the
/// past, not current demand: DashProfit has no access to live order data.
public enum HotspotEngine {
    /// Cells with fewer deliveries are not shown (noise and privacy).
    public static let minimumDeliveriesPerCell = 2

    public static func cells(
        earnings: [EarningFact], dayPart: DayPart? = nil, cellSizeMeters: Double = 800, calendar: Calendar = .current
    ) -> [HotspotCell] {
        let located = earnings.filter { entry in
            guard let point = entry.location, point.isValid else { return false }
            guard let dayPart else { return true }
            var cal = calendar
            if let tz = entry.timeZone { cal.timeZone = tz }
            return DayPart.of(hour: cal.component(.hour, from: entry.date)) == dayPart
        }
        guard !located.isEmpty else { return [] }
        let meanLat = located.compactMap { $0.location?.latitude }.reduce(0, +) / Double(located.count)
        let latStep = cellSizeMeters / 111_320
        let lonStep = cellSizeMeters / max(1, 111_320 * cos(meanLat * .pi / 180))

        struct Accumulator {
            var lat = 0.0, lon = 0.0, count = 0, deliveries = 0
            var gross: Decimal = 0
            var days = Set<Date>()
        }
        var grid: [String: Accumulator] = [:]
        for entry in located {
            guard let p = entry.location else { continue }
            let key = "\(Int((p.latitude / latStep).rounded(.down))):\(Int((p.longitude / lonStep).rounded(.down)))"
            var acc = grid[key] ?? Accumulator()
            acc.lat += p.latitude
            acc.lon += p.longitude
            acc.count += 1
            acc.deliveries += entry.deliveryCount
            acc.gross += entry.pay
            var cal = calendar
            if let tz = entry.timeZone { cal.timeZone = tz }
            acc.days.insert(cal.startOfDay(for: entry.date))
            grid[key] = acc
        }
        let kept = grid.filter { $0.value.deliveries >= minimumDeliveriesPerCell }
        let maxDeliveries = kept.values.map(\.deliveries).max() ?? 1
        return kept.map { key, acc in
            HotspotCell(
                id: key,
                center: GeoPoint(latitude: acc.lat / Double(acc.count), longitude: acc.lon / Double(acc.count)),
                deliveries: acc.deliveries,
                gross: acc.gross,
                intensity: Double(acc.deliveries) / Double(maxDeliveries),
                distinctDays: acc.days.count
            )
        }
        .sorted { $0.deliveries == $1.deliveries ? $0.id < $1.id : $0.deliveries > $1.deliveries }
    }

    /// The busiest historical area for each part of the day, when it has enough history
    /// (at least 3 deliveries on 2 different days).
    public static func bestAreas(earnings: [EarningFact], calendar: Calendar = .current) -> [(dayPart: DayPart, cell: HotspotCell)] {
        DayPart.allCases.compactMap { part in
            guard let top = cells(earnings: earnings, dayPart: part, calendar: calendar).first,
                  top.deliveries >= 3, top.distinctDays >= 2 else { return nil }
            return (part, top)
        }
    }
}
