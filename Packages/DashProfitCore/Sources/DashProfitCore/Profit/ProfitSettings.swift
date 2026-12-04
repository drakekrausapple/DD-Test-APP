import Foundation

/// Business expenses the driver records with actual amounts.
public enum ExpenseCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case fuel, maintenance, tires, insurance, depreciation, parkingTolls, other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fuel: return "Gas"
        case .maintenance: return "Maintenance"
        case .tires: return "Tires"
        case .insurance: return "Insurance"
        case .depreciation: return "Depreciation"
        case .parkingTolls: return "Parking & Tolls"
        case .other: return "Other"
        }
    }

    public var symbol: String {
        switch self {
        case .fuel: return "fuelpump"
        case .maintenance: return "wrench.and.screwdriver"
        case .tires: return "circle.circle"
        case .insurance: return "shield"
        case .depreciation: return "chart.line.downtrend.xyaxis"
        case .parkingTolls: return "parkingsign"
        case .other: return "ellipsis.circle"
        }
    }
}

/// The driver's vehicle and its estimated running cost per mile.
public struct VehicleProfile: Codable, Equatable, Sendable {
    public var name = "My vehicle"
    public var milesPerGallon: Decimal = 25
    public var fuelPricePerGallon: Decimal = dec("3.50")
    public var maintenancePerMile: Decimal = dec("0.08")
    public var tiresPerMile: Decimal = dec("0.03")
    public var depreciationPerMile: Decimal = dec("0.10")

    public init() {}

    public var fuelCostPerMile: Decimal {
        milesPerGallon > 0 ? fuelPricePerGallon / milesPerGallon : 0
    }

    /// Fuel + maintenance + tires + depreciation, per mile.
    public var operatingCostPerMile: Decimal {
        max(0, fuelCostPerMile) + max(0, maintenancePerMile) + max(0, tiresPerMile) + max(0, depreciationPerMile)
    }

    /// Whether the per-mile estimate already includes this kind of expense. Recorded
    /// expenses of a covered category are not subtracted again (no double counting).
    public func covers(_ category: ExpenseCategory) -> Bool {
        switch category {
        case .fuel: return fuelCostPerMile > 0
        case .maintenance: return maintenancePerMile > 0
        case .tires: return tiresPerMile > 0
        case .depreciation: return depreciationPerMile > 0
        case .insurance, .parkingTolls, .other: return false
        }
    }

    public var validationIssues: [String] {
        var issues: [String] = []
        if milesPerGallon <= 0 { issues.append("Miles per gallon must be more than 0.") }
        if fuelPricePerGallon < 0 || maintenancePerMile < 0 || tiresPerMile < 0 || depreciationPerMile < 0 {
            issues.append("Costs cannot be negative.")
        }
        return issues
    }

    enum CodingKeys: String, CodingKey {
        case name, milesPerGallon, fuelPricePerGallon, maintenancePerMile, tiresPerMile, depreciationPerMile
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = VehicleProfile()
        name = c.value(String.self, .name, default: d.name)
        milesPerGallon = c.decimal(.milesPerGallon, default: d.milesPerGallon)
        fuelPricePerGallon = c.decimal(.fuelPricePerGallon, default: d.fuelPricePerGallon)
        maintenancePerMile = c.decimal(.maintenancePerMile, default: d.maintenancePerMile)
        tiresPerMile = c.decimal(.tiresPerMile, default: d.tiresPerMile)
        depreciationPerMile = c.decimal(.depreciationPerMile, default: d.depreciationPerMile)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encodeDecimal(milesPerGallon, forKey: .milesPerGallon)
        try c.encodeDecimal(fuelPricePerGallon, forKey: .fuelPricePerGallon)
        try c.encodeDecimal(maintenancePerMile, forKey: .maintenancePerMile)
        try c.encodeDecimal(tiresPerMile, forKey: .tiresPerMile)
        try c.encodeDecimal(depreciationPerMile, forKey: .depreciationPerMile)
    }
}

/// How estimated net profit is calculated.
public enum NetProfitMethod: String, Codable, CaseIterable, Sendable {
    /// Business miles × operating cost per mile, plus recorded expenses the per-mile
    /// estimate does not include (insurance, parking and tolls, other, and any category
    /// whose per-mile cost is set to 0).
    case perMileEstimate
    /// Only the expenses the driver recorded.
    case recordedExpenses

    public var title: String {
        switch self {
        case .perMileEstimate: return "Per-mile estimate"
        case .recordedExpenses: return "Recorded expenses only"
        }
    }
}

/// Tax-related settings. DashProfit ships without a mileage rate on purpose: rates change
/// every year and differ by country, so the driver enters the one that applies.
public struct TaxSettings: Codable, Equatable, Sendable {
    /// Business mileage rate per mile, as published for the tax year. `nil` = not set.
    public var mileageRate: Decimal?
    /// The tax year the rate is for (shown next to the rate).
    public var rateYear: Int?

    public init() {}

    enum CodingKeys: String, CodingKey { case mileageRate, rateYear }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mileageRate = c.optionalDecimal(.mileageRate).flatMap { $0 >= 0 ? $0 : nil }
        rateYear = (try? c.decodeIfPresent(Int.self, forKey: .rateYear)) ?? nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeDecimalIfPresent(mileageRate, forKey: .mileageRate)
        try c.encodeIfPresent(rateYear, forKey: .rateYear)
    }
}

public enum TripPurpose: String, Codable, CaseIterable, Sendable, Identifiable {
    case business, personal, unclassified

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .business: return "Business"
        case .personal: return "Personal"
        case .unclassified: return "Unclassified"
        }
    }
}

/// Mileage tracking preferences.
public struct TrackingSettings: Codable, Equatable, Sendable {
    /// Start and stop trips automatically when driving is detected (needs Always location).
    public var autoDetectTrips = false
    /// Purpose given to automatically detected trips.
    public var autoTripPurpose: TripPurpose = .unclassified
    /// Readings less accurate than this are ignored, in meters.
    public var maximumAccuracyMeters: Double = 50
    /// Driving speed that starts an automatic trip, in mph.
    public var autoStartSpeedMph: Double = 10
    /// An automatic trip ends after this many minutes without movement.
    public var autoStopMinutes: Double = 5
    /// Save the location of each delivery you log (for hotspots), when a trip is active.
    public var saveDeliveryLocations = true

    public init() {}

    enum CodingKeys: String, CodingKey {
        case autoDetectTrips, autoTripPurpose, maximumAccuracyMeters, autoStartSpeedMph, autoStopMinutes, saveDeliveryLocations
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TrackingSettings()
        autoDetectTrips = c.value(Bool.self, .autoDetectTrips, default: d.autoDetectTrips)
        autoTripPurpose = c.value(TripPurpose.self, .autoTripPurpose, default: d.autoTripPurpose)
        maximumAccuracyMeters = min(200, max(10, c.value(Double.self, .maximumAccuracyMeters, default: d.maximumAccuracyMeters)))
        autoStartSpeedMph = min(40, max(3, c.value(Double.self, .autoStartSpeedMph, default: d.autoStartSpeedMph)))
        autoStopMinutes = min(30, max(1, c.value(Double.self, .autoStopMinutes, default: d.autoStopMinutes)))
        saveDeliveryLocations = c.value(Bool.self, .saveDeliveryLocations, default: d.saveDeliveryLocations)
    }
}

/// Everything about profit tracking the driver can configure. Stored as one JSON value;
/// missing or invalid keys fall back to defaults so older data always loads.
public struct ProfitSettings: Codable, Equatable, Sendable {
    public var vehicle = VehicleProfile()
    public var netMethod: NetProfitMethod = .perMileEstimate
    public var tax = TaxSettings()
    public var goals = GoalSettings()
    public var tracking = TrackingSettings()
    /// Platform preselected when logging earnings.
    public var defaultPlatform: PlatformRef = .doordash
    /// Names of the driver's custom platforms.
    public var customPlatforms: [String] = []

    public init() {}

    /// Every platform the driver can pick, built-ins first.
    public var platformChoices: [PlatformRef] {
        var result = GigPlatform.allCases.filter { $0 != .other }.map { PlatformRef($0) }
        for name in customPlatforms {
            let ref = PlatformRef(.other, customName: name)
            if ref.customName != nil && !result.contains(ref) { result.append(ref) }
        }
        return result
    }

    enum CodingKeys: String, CodingKey {
        case vehicle, netMethod, tax, goals, tracking, defaultPlatform, customPlatforms
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ProfitSettings()
        vehicle = c.value(VehicleProfile.self, .vehicle, default: d.vehicle)
        netMethod = c.value(NetProfitMethod.self, .netMethod, default: d.netMethod)
        tax = c.value(TaxSettings.self, .tax, default: d.tax)
        goals = c.value(GoalSettings.self, .goals, default: d.goals)
        tracking = c.value(TrackingSettings.self, .tracking, default: d.tracking)
        defaultPlatform = c.value(PlatformRef.self, .defaultPlatform, default: d.defaultPlatform)
        customPlatforms = c.value([String].self, .customPlatforms, default: d.customPlatforms)
    }
}
