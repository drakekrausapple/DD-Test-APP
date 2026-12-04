import Foundation

/// Delivery platforms the driver can record earnings for. DashProfit never connects to
/// any of them: every amount is typed in by the driver.
public enum GigPlatform: String, Codable, CaseIterable, Sendable, Identifiable {
    case doordash, uberEats, walmartSpark, instacart, grubhub, amazonFlex, other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .doordash: return "DoorDash"
        case .uberEats: return "Uber Eats"
        case .walmartSpark: return "Walmart Spark"
        case .instacart: return "Instacart"
        case .grubhub: return "Grubhub"
        case .amazonFlex: return "Amazon Flex"
        case .other: return "Other"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch self {
        case .doordash: return "takeoutbag.and.cup.and.straw"
        case .uberEats: return "fork.knife"
        case .walmartSpark: return "cart"
        case .instacart: return "basket"
        case .grubhub: return "bag"
        case .amazonFlex: return "shippingbox"
        case .other: return "square.grid.2x2"
        }
    }
}

/// A platform, or a driver-named custom platform ("other" with a name).
public struct PlatformRef: Hashable, Codable, Sendable, Identifiable {
    public var platform: GigPlatform
    /// Only used with `.other`.
    public var customName: String?

    public init(_ platform: GigPlatform, customName: String? = nil) {
        self.platform = platform
        let trimmed = customName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customName = platform == .other && !(trimmed ?? "").isEmpty ? trimmed : nil
    }

    public static let doordash = PlatformRef(.doordash)

    /// Stable storage key: `doordash`, `uberEats`, … or `other:Name`.
    public var key: String {
        if platform == .other, let customName { return "other:" + customName }
        return platform.rawValue
    }

    /// Case-insensitive key for grouping ("other:Shipt" and "other:shipt" are one platform).
    public var groupKey: String { key.lowercased() }

    public var id: String { groupKey }

    public var displayName: String {
        if platform == .other, let customName { return customName }
        return platform.displayName
    }

    /// Parses a storage key. Unknown keys become a custom platform with that name, so
    /// data is never lost; `nil` or empty means DoorDash (records made before platforms
    /// existed came from DoorDash offers).
    public init(key: String?) {
        guard let key, !key.isEmpty else {
            self = .doordash
            return
        }
        if key.hasPrefix("other:") {
            self.init(.other, customName: String(key.dropFirst("other:".count)))
        } else if let platform = GigPlatform(rawValue: key) {
            self.init(platform)
        } else {
            self.init(.other, customName: key)
        }
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(groupKey) }
    public static func == (lhs: PlatformRef, rhs: PlatformRef) -> Bool { lhs.groupKey == rhs.groupKey }
}
