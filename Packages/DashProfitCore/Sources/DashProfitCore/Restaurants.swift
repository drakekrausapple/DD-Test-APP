import Foundation

/// Normalizes merchant names so "Chipotle Mexican Grill #1234", "CHIPOTLE" and
/// "Chipotle (Main St)" map to stable keys.
public enum MerchantName {
    public static func key(_ name: String) -> String {
        var text = name.lowercased()
        text = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        // Remove parenthetical location hints and store numbers.
        text = text.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"#\s*\d+"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\bstore\s+\d+\b"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "&", with: " and ")
        text = text.replacingOccurrences(of: "'s", with: "s")
        text = text.replacingOccurrences(of: "’s", with: "s")
        // Keep letters, digits and spaces.
        text = String(text.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " })
        let words = text.split(separator: " ").filter { !$0.isEmpty }
        return words.joined(separator: " ")
    }
}

public enum RestaurantRating: String, Codable, CaseIterable, Sendable {
    case unrated, fast, average, slow, avoid

    public var title: String {
        switch self {
        case .unrated: return "Not rated"
        case .fast: return "Fast"
        case .average: return "Average"
        case .slow: return "Slow"
        case .avoid: return "Avoid"
        }
    }

    /// Prior expected wait used until enough history exists.
    public func priorWait(defaultWait: Decimal) -> Decimal {
        switch self {
        case .unrated, .average: return defaultWait
        case .fast: return max(0, defaultWait - 2)
        case .slow, .avoid: return defaultWait + 7
        }
    }
}

/// One observed wait at a restaurant, recorded by the driver.
public struct WaitSample: Codable, Equatable, Sendable {
    public var merchantKey: String
    public var minutes: Decimal
    public var date: Date

    public init(merchantKey: String, minutes: Decimal, date: Date) {
        self.merchantKey = merchantKey
        self.minutes = minutes
        self.date = date
    }
}

/// A completed delivery the driver recorded (actual earnings, not offer estimates).
public struct DeliveryOutcome: Codable, Equatable, Sendable {
    public var merchantKeys: [String]
    public var actualPay: Decimal
    public var actualMinutes: Decimal
    public var actualMiles: Decimal?
    public var date: Date

    public init(merchantKeys: [String], actualPay: Decimal, actualMinutes: Decimal, actualMiles: Decimal?, date: Date) {
        self.merchantKeys = merchantKeys
        self.actualPay = actualPay
        self.actualMinutes = actualMinutes
        self.actualMiles = actualMiles
        self.date = date
    }
}

/// What DashProfit knows about one restaurant.
public struct RestaurantInsight: Codable, Equatable, Sendable {
    public var key: String
    public var displayName: String
    public var rating: RestaurantRating
    public var sampleCount: Int
    /// Recency-weighted median of recorded waits (nil until any sample exists).
    public var medianWait: Decimal?
    /// 75th percentile wait: a "typical bad day".
    public var p75Wait: Decimal?
    /// Share of waits longer than 10 minutes.
    public var longWaitShare: Double?
    /// The wait the engine uses: rating/default prior blended with history once
    /// `restaurantMinimumSamples` samples exist.
    public var expectedWait: Decimal
    /// True when `expectedWait` is informed by history or a rating (not just the default).
    public var hasInformedWait: Bool
    public var completedOrders: Int
    public var historicalHourly: Decimal?
    public var averageNetProfit: Decimal?

    public init(
        key: String, displayName: String, rating: RestaurantRating, sampleCount: Int,
        medianWait: Decimal?, p75Wait: Decimal?, longWaitShare: Double?, expectedWait: Decimal,
        hasInformedWait: Bool, completedOrders: Int, historicalHourly: Decimal?, averageNetProfit: Decimal?
    ) {
        self.key = key
        self.displayName = displayName
        self.rating = rating
        self.sampleCount = sampleCount
        self.medianWait = medianWait
        self.p75Wait = p75Wait
        self.longWaitShare = longWaitShare
        self.expectedWait = expectedWait
        self.hasInformedWait = hasInformedWait
        self.completedOrders = completedOrders
        self.historicalHourly = historicalHourly
        self.averageNetProfit = averageNetProfit
    }

    public var isAvoided: Bool { rating == .avoid }
}

/// A snapshot of restaurant insights handed to the engine. Cheap to look up and
/// serializable so the Live Scan extension can read it from the App Group.
public struct RestaurantKnowledge: Codable, Equatable, Sendable {
    public var insights: [String: RestaurantInsight]

    public init(insights: [String: RestaurantInsight] = [:]) {
        self.insights = insights
    }

    public static let empty = RestaurantKnowledge()

    /// Exact key match first, then a conservative prefix match (≥ 5 characters) so that
    /// "Chipotle Mexican Grill" finds "Chipotle".
    public func insight(for merchantName: String) -> RestaurantInsight? {
        let key = MerchantName.key(merchantName)
        guard !key.isEmpty else { return nil }
        if let exact = insights[key] { return exact }
        var best: RestaurantInsight?
        var bestLength = 0
        for (candidateKey, insight) in insights {
            let shorter = candidateKey.count < key.count ? candidateKey : key
            let longer = candidateKey.count < key.count ? key : candidateKey
            guard shorter.count >= 5, longer.hasPrefix(shorter + " ") || longer == shorter else { continue }
            if shorter.count > bestLength {
                best = insight
                bestLength = shorter.count
            }
        }
        return best
    }
}

public enum RestaurantStatsCalculator {
    /// Builds insights from recorded history. Pure and deterministic for testing.
    public static func insights(
        waits: [WaitSample],
        outcomes: [DeliveryOutcome],
        ratings: [String: RestaurantRating],
        displayNames: [String: String],
        settings: DecisionSettings,
        now: Date
    ) -> RestaurantKnowledge {
        var keys = Set(waits.map(\.merchantKey))
        keys.formUnion(ratings.keys)
        keys.formUnion(outcomes.flatMap(\.merchantKeys))

        var result: [String: RestaurantInsight] = [:]
        for key in keys where !key.isEmpty {
            let rating = ratings[key] ?? .unrated
            let samples = waits
                .filter { $0.merchantKey == key && $0.minutes >= 0 && $0.minutes <= 180 }
                .sorted { $0.date > $1.date }
                .prefix(max(1, settings.restaurantMaxSamples))
            let prior = rating.priorWait(defaultWait: settings.defaultRestaurantWaitMinutes)

            var median: Decimal?
            var p75: Decimal?
            var longShare: Double?
            var expected = prior
            var informed = rating != .unrated

            if !samples.isEmpty {
                let weighted = samples.map { sample -> (Decimal, Double) in
                    let ageDays = max(0, now.timeIntervalSince(sample.date) / 86_400)
                    let halfLife = max(1, settings.restaurantHalfLifeDays)
                    return (sample.minutes, pow(0.5, ageDays / halfLife))
                }
                median = weightedQuantile(weighted, 0.5)
                p75 = weightedQuantile(weighted, 0.75)
                longShare = Double(samples.filter { $0.minutes > 10 }.count) / Double(samples.count)

                let minimum = max(1, settings.restaurantMinimumSamples)
                if samples.count >= minimum, let median {
                    // Shrink toward the prior so a handful of samples cannot dominate,
                    // while letting history take over as samples accumulate.
                    let effectiveCount = weighted.reduce(0.0) { $0 + $1.1 }
                    let n = DecimalMath.fromDouble(effectiveCount, scale: 3) ?? Decimal(samples.count)
                    let k = Decimal(minimum)
                    expected = DecimalMath.round((n * median + k * prior) / (n + k), scale: 1)
                    informed = true
                }
            }

            let restaurantOutcomes = outcomes.filter { $0.merchantKeys.contains(key) && $0.actualMinutes > 0 }
            var hourly: Decimal?
            var avgNet: Decimal?
            if !restaurantOutcomes.isEmpty {
                let pay = restaurantOutcomes.reduce(Decimal(0)) { $0 + $1.actualPay }
                let minutes = restaurantOutcomes.reduce(Decimal(0)) { $0 + $1.actualMinutes }
                if minutes > 0 { hourly = DecimalMath.round(pay * 60 / minutes, scale: 2) }
                let net = restaurantOutcomes.reduce(Decimal(0)) { total, outcome in
                    total + outcome.actualPay - (outcome.actualMiles ?? 0) * settings.vehicleCostPerMile
                }
                avgNet = DecimalMath.round(net / Decimal(restaurantOutcomes.count), scale: 2)
            }

            result[key] = RestaurantInsight(
                key: key,
                displayName: displayNames[key] ?? key.capitalized,
                rating: rating,
                sampleCount: samples.count,
                medianWait: median.map { DecimalMath.round($0, scale: 1) },
                p75Wait: p75.map { DecimalMath.round($0, scale: 1) },
                longWaitShare: longShare,
                expectedWait: expected,
                hasInformedWait: informed,
                completedOrders: restaurantOutcomes.count,
                historicalHourly: hourly,
                averageNetProfit: avgNet
            )
        }
        return RestaurantKnowledge(insights: result)
    }

    /// Weighted quantile: the smallest value whose cumulative weight reaches `q`.
    static func weightedQuantile(_ values: [(Decimal, Double)], _ q: Double) -> Decimal? {
        let sorted = values.filter { $0.1 > 0 }.sorted { $0.0 < $1.0 }
        let total = sorted.reduce(0.0) { $0 + $1.1 }
        guard total > 0 else { return nil }
        var cumulative = 0.0
        for (value, weight) in sorted {
            cumulative += weight
            if cumulative / total >= q - 1e-9 { return value }
        }
        return sorted.last?.0
    }
}
