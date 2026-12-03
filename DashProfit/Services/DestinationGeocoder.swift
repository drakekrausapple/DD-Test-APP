import CoreLocation
import DashProfitCore
import Foundation

/// Optional destination lookup. Off by default because Apple's geocoder needs a network
/// connection; the decision engine itself always works offline. Results are cached.
struct DestinationGeocoder {
    var store: SharedStore = .shared
    var timeout: TimeInterval = 1.5

    /// Returns a coordinate for the destination text, or nil (never blocks longer than `timeout`).
    func locate(_ text: String, near areas: [DeliveryArea]) async -> GeoPoint? {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 3 else { return nil }
        if let cached = store.cachedLocation(for: query) { return cached }

        let region: CLCircularRegion? = areas.compactMap(\.center).first.map {
            CLCircularRegion(center: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude), radius: 50_000, identifier: "dashprofit.areas")
        }
        let limit = timeout
        let point: GeoPoint? = await withTaskGroup(of: GeoPoint?.self) { group in
            group.addTask {
                let geocoder = CLGeocoder()
                guard let placemark = try? await geocoder.geocodeAddressString(query, in: region, preferredLocale: Locale(identifier: "en_US")).first,
                      let location = placemark.location else { return nil }
                return GeoPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(limit * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        if let point {
            store.cacheLocation(point, for: query)
        }
        return point
    }
}
