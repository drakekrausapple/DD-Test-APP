import Foundation

/// Estimates the miles needed after the last drop-off to get back to a productive area.
///
/// It never doubles the delivery mileage automatically. Order of evidence:
/// 1. An area explicitly chosen by the driver (manual entry): high reliability.
/// 2. Destination text matching an area keyword: medium reliability.
/// 3. Destination coordinate (optional geocoding) vs. areas/hotspots: medium.
/// 4. Unknown destination: the configured conservative policy (low reliability) or unknown.
public enum RepositionEstimator {
    public static func estimate(offer: Offer, advertisedMiles: Decimal, settings: ReturnTripSettings) -> RepositionEstimate {
        let areas = settings.areas

        // 1. Area chosen explicitly.
        if let areaID = offer.destinationAreaID, let area = areas.first(where: { $0.id == areaID }) {
            return estimate(for: area, reliability: .high)
        }

        // 2. Keyword match on destination text.
        if let text = offer.destinationText, let area = matchArea(text: text, areas: areas) {
            return estimate(for: area, reliability: .medium)
        }

        // 3. Coordinate match.
        if let location = offer.destinationLocation, location.isValid,
           let geoEstimate = estimate(location: location, settings: settings) {
            return geoEstimate
        }

        // 4. Unknown destination.
        if offer.isAddOn {
            // The return from an add-on depends on the combined route; don't guess.
            return RepositionEstimate(miles: nil, reliability: .none, basis: .unknown)
        }
        switch settings.unknownPolicy {
        case .fractionOfTrip:
            let raw = advertisedMiles * max(0, settings.unknownFraction)
            let capped = min(raw, max(0, settings.unknownFractionCapMiles))
            return RepositionEstimate(miles: DecimalMath.round(capped, scale: 2), reliability: .low, basis: .assumedFractionOfTrip)
        case .fixedMiles:
            return RepositionEstimate(miles: max(0, settings.unknownFixedMiles), reliability: .low, basis: .assumedFixedMiles)
        case .markUnknown:
            return RepositionEstimate(miles: nil, reliability: .none, basis: .unknown)
        }
    }

    static func estimate(for area: DeliveryArea, reliability: Reliability) -> RepositionEstimate {
        switch area.kind {
        case .preferred:
            return RepositionEstimate(miles: 0, reliability: reliability, basis: .preferredArea(name: area.name))
        case .outlying:
            return RepositionEstimate(miles: max(0, area.returnMiles), reliability: reliability, basis: .outlyingArea(name: area.name))
        }
    }

    /// Matches whole-word keywords (case-insensitive). Longest keyword wins so that
    /// "west sacramento" beats "sacramento".
    public static func matchArea(text: String, areas: [DeliveryArea]) -> DeliveryArea? {
        let haystack = " " + normalize(text) + " "
        var best: (area: DeliveryArea, length: Int)?
        for area in areas {
            for keyword in area.keywords {
                let needle = normalize(keyword)
                guard !needle.isEmpty, haystack.contains(" " + needle + " ") else { continue }
                if best == nil || needle.count > best!.length {
                    best = (area, needle.count)
                }
            }
        }
        return best?.area
    }

    static func estimate(location: GeoPoint, settings: ReturnTripSettings) -> RepositionEstimate? {
        let circuity = DecimalMath.double(max(1, settings.roadCircuityFactor))

        // Inside an area with a radius?
        for area in settings.areas {
            guard let center = area.center, let radius = area.radiusMiles else { continue }
            if location.miles(to: center) <= DecimalMath.double(radius) {
                return estimate(for: area, reliability: .medium)
            }
        }

        guard !settings.hotspots.isEmpty else { return nil }
        var nearest: (Hotspot, Double)?
        for hotspot in settings.hotspots {
            let distance = location.miles(to: hotspot.location)
            if nearest == nil || distance < nearest!.1 { nearest = (hotspot, distance) }
        }
        guard let (hotspot, distance) = nearest else { return nil }
        let threshold = DecimalMath.double(max(0, settings.hotspotRadiusMiles))
        if distance <= threshold {
            return RepositionEstimate(miles: 0, reliability: .medium, basis: .nearHotspot(name: hotspot.name, straightLineMiles: distance))
        }
        let roadMiles = DecimalMath.fromDouble(distance * circuity, scale: 2) ?? 0
        return RepositionEstimate(miles: roadMiles, reliability: .medium, basis: .farFromHotspot(name: hotspot.name, straightLineMiles: distance))
    }

    static func normalize(_ text: String) -> String {
        let lowered = text.lowercased()
        let mapped = lowered.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(mapped).split(separator: " ").joined(separator: " ")
    }
}
