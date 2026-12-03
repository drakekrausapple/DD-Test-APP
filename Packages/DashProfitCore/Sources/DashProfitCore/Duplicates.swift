import Foundation

/// A stable identity for an offer built from the values that define it. Two captures
/// of the same offer screen (for example a double Back Tap, or Live Scan seeing the same
/// screen again) produce the same fingerprint even if OCR confidences differ.
public enum OfferFingerprint {
    public static func make(_ offer: Offer) -> String {
        let payout = offer.payout.map { String(DecimalMath.cents($0)) } ?? "?"
        let miles = offer.miles.map { String(DecimalMath.round($0, scale: 1).description) } ?? "?"
        let merchants = offer.merchants.map(MerchantName.key).filter { !$0.isEmpty }.sorted().joined(separator: ",")
        return [
            "p" + payout,
            "m" + miles,
            "r" + merchants,
            "u\(offer.effectivePickupCount)",
            "d\(offer.effectiveDropoffCount)",
            offer.isShopping ? "s1" : "s0",
            offer.isAddOn ? "a1" : "a0",
        ].joined(separator: "|")
    }
}

/// Remembers recently analyzed fingerprints so identical offers are not re-processed or
/// re-notified within a time window. Codable so it can persist between App Intent
/// launches and be shared with the Live Scan extension.
public struct DuplicateDetector: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var fingerprint: String
        public var date: Date
        public var analysisID: UUID?
    }

    public private(set) var entries: [Entry] = []
    public var maximumEntries = 50

    public init() {}

    /// Returns the earlier entry when `fingerprint` was seen within `window` seconds.
    public func duplicate(of fingerprint: String, now: Date, window: TimeInterval) -> Entry? {
        entries.last { $0.fingerprint == fingerprint && now.timeIntervalSince($0.date) >= 0 && now.timeIntervalSince($0.date) <= window }
    }

    public mutating func register(_ fingerprint: String, analysisID: UUID?, now: Date) {
        entries.append(Entry(fingerprint: fingerprint, date: now, analysisID: analysisID))
        if entries.count > maximumEntries {
            entries.removeFirst(entries.count - maximumEntries)
        }
    }

    /// Removes entries older than `window`.
    public mutating func prune(now: Date, window: TimeInterval) {
        entries.removeAll { now.timeIntervalSince($0.date) > window }
    }
}
