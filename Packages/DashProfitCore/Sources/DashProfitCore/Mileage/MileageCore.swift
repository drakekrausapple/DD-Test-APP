import Foundation

/// One GPS reading, independent of Core Location.
public struct LocationSample: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var timestamp: Date
    /// Meters; negative means invalid (Core Location convention).
    public var horizontalAccuracy: Double
    /// Meters per second; negative means unknown.
    public var speed: Double

    public init(latitude: Double, longitude: Double, timestamp: Date, horizontalAccuracy: Double, speed: Double = -1) {
        self.latitude = latitude
        self.longitude = longitude
        self.timestamp = timestamp
        self.horizontalAccuracy = horizontalAccuracy
        self.speed = speed
    }

    public var point: GeoPoint { GeoPoint(latitude: latitude, longitude: longitude) }

    public func meters(to other: LocationSample) -> Double {
        point.miles(to: other.point) * Mileage.metersPerMile
    }
}

public enum Mileage {
    public static let metersPerMile = 1609.344

    public static func miles(fromMeters meters: Double) -> Decimal {
        DecimalMath.fromDouble(max(0, meters) / metersPerMile, scale: 2) ?? 0
    }

    public static func meters(fromMiles miles: Decimal) -> Double {
        DecimalMath.double(miles) * metersPerMile
    }
}

/// Rules for accepting GPS readings into a trip's distance.
public struct LocationFilterConfig: Equatable, Sendable {
    /// Readings less accurate than this are ignored.
    public var maximumAccuracy: Double = 50
    /// Implied speed above this (m/s, ~168 mph) is a GPS jump, not driving.
    public var maximumSpeed: Double = 75
    /// Movements shorter than this, or shorter than the two readings' combined accuracy,
    /// are treated as drift while parked.
    public var minimumMovement: Double = 12
    /// A reading whose own (Doppler) speed is below this is parked, m/s.
    public var parkedSpeed: Double = 0.8
    /// While the reported speed says parked, movements up to this are drift.
    public var maximumParkedDrift: Double = 60

    public init(maximumAccuracy: Double = 50, maximumSpeed: Double = 75, minimumMovement: Double = 12, parkedSpeed: Double = 0.8, maximumParkedDrift: Double = 60) {
        self.maximumAccuracy = maximumAccuracy
        self.maximumSpeed = maximumSpeed
        self.minimumMovement = minimumMovement
        self.parkedSpeed = parkedSpeed
        self.maximumParkedDrift = maximumParkedDrift
    }
}

public enum SampleRejection: String, Equatable, Sendable {
    case inaccurate, outOfOrder, implausibleJump, stationary
}

/// Adds up a trip's distance from GPS readings, ignoring inaccurate readings, jumps and
/// the drift a parked phone reports.
///
/// Each accepted reading becomes the anchor; a new reading is measured from the anchor,
/// so small movements are not lost: they add up once they exceed the drift threshold.
public struct TripDistanceAccumulator: Codable, Equatable, Sendable {
    public private(set) var meters: Double = 0
    public private(set) var anchor: LocationSample?
    public private(set) var acceptedCount = 0
    public private(set) var rejectedCount = 0
    /// Time of the last reading that moved the trip forward.
    public private(set) var lastMovementAt: Date?

    public init(meters: Double = 0, anchor: LocationSample? = nil) {
        self.meters = max(0, meters)
        self.anchor = anchor
    }

    public var miles: Decimal { Mileage.miles(fromMeters: meters) }

    /// Returns the distance added, or why the reading was ignored.
    @discardableResult
    public mutating func add(_ sample: LocationSample, config: LocationFilterConfig = LocationFilterConfig()) -> Result<Double, RejectionError> {
        guard sample.horizontalAccuracy >= 0, sample.horizontalAccuracy <= config.maximumAccuracy,
              sample.point.isValid else {
            rejectedCount += 1
            return .failure(RejectionError(reason: .inaccurate))
        }
        guard let anchor else {
            self.anchor = sample
            acceptedCount += 1
            return .success(0)
        }
        let elapsed = sample.timestamp.timeIntervalSince(anchor.timestamp)
        guard elapsed > 0 else {
            rejectedCount += 1
            return .failure(RejectionError(reason: .outOfOrder))
        }
        let distance = anchor.meters(to: sample)
        if distance / elapsed > config.maximumSpeed {
            rejectedCount += 1
            return .failure(RejectionError(reason: .implausibleJump))
        }
        // Both positions can be off by their accuracy, in opposite directions.
        var driftThreshold = max(config.minimumMovement, anchor.horizontalAccuracy + sample.horizontalAccuracy)
        if sample.speed >= 0 && sample.speed < config.parkedSpeed {
            driftThreshold = max(driftThreshold, config.maximumParkedDrift)
        }
        if distance < driftThreshold {
            rejectedCount += 1
            return .failure(RejectionError(reason: .stationary))
        }
        meters += distance
        self.anchor = sample
        acceptedCount += 1
        lastMovementAt = sample.timestamp
        return .success(distance)
    }

    public struct RejectionError: Error, Equatable, Sendable {
        public var reason: SampleRejection
    }
}

/// Starts and ends automatic trips from speed. Feed every reading to `process`, and call
/// `tick` periodically: a parked phone sends few readings, so the end of a trip is found
/// by time.
public struct AutoTripDetector: Codable, Equatable, Sendable {
    public struct Config: Equatable, Sendable {
        /// Speed that counts as driving, m/s.
        public var startSpeed: Double
        /// Driving must last this long before a trip starts (filters a short jog to the car).
        public var startConfirmSeconds: Double
        /// Below this speed the car is considered stopped, m/s.
        public var stopSpeed: Double
        /// A trip ends after this long without driving.
        public var stopAfterSeconds: Double

        public init(startSpeed: Double = 4.47, startConfirmSeconds: Double = 45, stopSpeed: Double = 1.5, stopAfterSeconds: Double = 300) {
            self.startSpeed = startSpeed
            self.startConfirmSeconds = startConfirmSeconds
            self.stopSpeed = stopSpeed
            self.stopAfterSeconds = stopAfterSeconds
        }

        public init(settings: TrackingSettings) {
            self.init(
                startSpeed: settings.autoStartSpeedMph * Mileage.metersPerMile / 3600,
                stopAfterSeconds: settings.autoStopMinutes * 60
            )
        }
    }

    public enum Event: Equatable, Sendable {
        /// A trip started at `at`. `backfill` are the readings since driving began; add
        /// them to the trip so its first stretch is counted.
        case started(at: Date, backfill: [LocationSample])
        /// The trip ended at the last moment the car was moving.
        case ended(at: Date)
    }

    public enum State: Codable, Equatable, Sendable {
        case idle
        case confirming(since: Date, samples: [LocationSample])
        case driving(lastMovingAt: Date)
    }

    public private(set) var state: State = .idle
    private var previous: LocationSample?

    public init() {}

    public var isDriving: Bool {
        if case .driving = state { return true }
        return false
    }

    /// Speed from the reading, or derived from the previous reading when unknown.
    func speed(of sample: LocationSample) -> Double {
        if sample.speed >= 0 { return sample.speed }
        guard let previous else { return 0 }
        let elapsed = sample.timestamp.timeIntervalSince(previous.timestamp)
        guard elapsed > 0 else { return 0 }
        return previous.meters(to: sample) / elapsed
    }

    public mutating func process(_ sample: LocationSample, config: Config) -> Event? {
        defer { previous = sample }
        // Readings that are hundreds of meters off say nothing reliable about speed.
        guard sample.horizontalAccuracy >= 0, sample.horizontalAccuracy <= 100 else { return nil }
        let speed = speed(of: sample)
        switch state {
        case .idle:
            if speed >= config.startSpeed {
                state = .confirming(since: sample.timestamp, samples: [sample])
            }
            return nil
        case .confirming(let since, var samples):
            if speed >= config.stopSpeed {
                samples.append(sample)
                if sample.timestamp.timeIntervalSince(since) >= config.startConfirmSeconds {
                    state = .driving(lastMovingAt: sample.timestamp)
                    return .started(at: since, backfill: samples)
                }
                state = .confirming(since: since, samples: Array(samples.suffix(200)))
            } else {
                state = .idle
            }
            return nil
        case .driving(let lastMovingAt):
            if speed >= config.stopSpeed {
                state = .driving(lastMovingAt: sample.timestamp)
                return nil
            }
            if sample.timestamp.timeIntervalSince(lastMovingAt) >= config.stopAfterSeconds {
                state = .idle
                return .ended(at: lastMovingAt)
            }
            return nil
        }
    }

    public mutating func tick(now: Date, config: Config) -> Event? {
        switch state {
        case .driving(let lastMovingAt) where now.timeIntervalSince(lastMovingAt) >= config.stopAfterSeconds:
            state = .idle
            return .ended(at: lastMovingAt)
        case .confirming(let since, _) where now.timeIntervalSince(since) > config.startConfirmSeconds * 4:
            state = .idle
            return nil
        default:
            return nil
        }
    }

    public mutating func reset() {
        state = .idle
        previous = nil
    }

    /// For an automatic trip resumed after the app was stopped: treat the car as driving
    /// from `at`, so the trip still ends after the stop delay if it stays parked.
    public mutating func resumeDriving(at date: Date) {
        state = .driving(lastMovingAt: date)
        previous = nil
    }

    enum CodingKeys: String, CodingKey { case state, previous }
}

/// GPS power level while a trip is running. Parked for a while → coarse readings save
/// battery; movement → precise again.
public enum TrackingPower: String, Equatable, Sendable {
    case precise, saver

    /// - Parameters:
    ///   - lastMovementAt: last time the trip moved (or the trip start).
    ///   - rawSpeed: speed of the newest reading, m/s (negative = unknown).
    public static func level(current: TrackingPower, lastMovementAt: Date, now: Date, rawSpeed: Double, idleSeconds: Double = 180) -> TrackingPower {
        if rawSpeed >= 2 { return .precise }
        if now.timeIntervalSince(lastMovementAt) >= idleSeconds { return .saver }
        return current
    }
}

/// What to do with a trip that was still running when the app last stopped.
public enum TripRecovery: Equatable, Sendable {
    /// The app was gone only briefly: continue tracking.
    case resume
    /// Ask the driver: continue, or end the trip at `endAt` (the last reading).
    case ask(endAt: Date)

    public static func decide(startedAt: Date, lastReadingAt: Date?, now: Date, canTrack: Bool, maximumGap: TimeInterval = 15 * 60) -> TripRecovery {
        let last = lastReadingAt ?? startedAt
        if canTrack && now.timeIntervalSince(last) <= maximumGap {
            return .resume
        }
        return .ask(endAt: max(startedAt, last))
    }
}

/// Douglas–Peucker simplification for storing and drawing routes.
public enum RouteSimplifier {
    public static func simplify(_ points: [GeoPoint], toleranceMeters: Double = 15, maximumPoints: Int = 1500) -> [GeoPoint] {
        guard points.count > 2 else { return points }
        var tolerance = toleranceMeters
        var result = run(points, tolerance: tolerance)
        var attempts = 0
        while result.count > maximumPoints && attempts < 12 {
            tolerance *= 1.6
            result = run(points, tolerance: tolerance)
            attempts += 1
        }
        return result
    }

    private static func run(_ points: [GeoPoint], tolerance: Double) -> [GeoPoint] {
        let lat0 = points.map(\.latitude).reduce(0, +) / Double(points.count) * .pi / 180
        let metersPerDegree = 111_320.0
        let xy = points.map { ($0.longitude * metersPerDegree * cos(lat0), $0.latitude * metersPerDegree) }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack: [(Int, Int)] = [(0, points.count - 1)]
        while let (first, last) = stack.popLast() {
            guard last > first + 1 else { continue }
            var maxDistance = 0.0
            var index = first
            for i in (first + 1)..<last {
                let d = perpendicular(xy[i], xy[first], xy[last])
                if d > maxDistance {
                    maxDistance = d
                    index = i
                }
            }
            if maxDistance > tolerance {
                keep[index] = true
                stack.append((first, index))
                stack.append((index, last))
            }
        }
        return points.enumerated().compactMap { keep[$0.offset] ? $0.element : nil }
    }

    private static func perpendicular(_ p: (Double, Double), _ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let dx = b.0 - a.0, dy = b.1 - a.1
        let lengthSquared = dx * dx + dy * dy
        if lengthSquared == 0 { return hypot(p.0 - a.0, p.1 - a.1) }
        let t = max(0, min(1, ((p.0 - a.0) * dx + (p.1 - a.1) * dy) / lengthSquared))
        return hypot(p.0 - (a.0 + t * dx), p.1 - (a.1 + t * dy))
    }

    /// Compact storage: [lat, lon, lat, lon, …] rounded to ~1 m.
    public static func encode(_ points: [GeoPoint]) -> Data {
        let flat = points.flatMap { [($0.latitude * 100_000).rounded() / 100_000, ($0.longitude * 100_000).rounded() / 100_000] }
        return (try? JSONEncoder().encode(flat)) ?? Data()
    }

    public static func decode(_ data: Data?) -> [GeoPoint] {
        guard let data, let flat = try? JSONDecoder().decode([Double].self, from: data), flat.count % 2 == 0 else { return [] }
        return stride(from: 0, to: flat.count, by: 2).map { GeoPoint(latitude: flat[$0], longitude: flat[$0 + 1]) }.filter(\.isValid)
    }
}
