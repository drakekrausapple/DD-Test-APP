import XCTest
@testable import DashProfitCore

final class MileageTests: XCTestCase {
    private let base = TestSupport.date(hour: 10, minute: 0)
    /// ~111 m per 0.001° of latitude.
    private func sample(_ index: Int, latStep: Double = 0.001, seconds: Double = 10, accuracy: Double = 8, speed: Double = -1, lon: Double = -121.5) -> LocationSample {
        LocationSample(latitude: 38.5 + Double(index) * latStep, longitude: lon, timestamp: base.addingTimeInterval(Double(index) * seconds), horizontalAccuracy: accuracy, speed: speed)
    }

    func testStraightDriveDistance() {
        var trip = TripDistanceAccumulator()
        for i in 0...100 { trip.add(sample(i)) }
        // 100 × 111.2 m ≈ 11.12 km ≈ 6.91 mi
        XCTAssertEqual(DecimalMath.double(trip.miles), 6.91, accuracy: 0.02)
        XCTAssertEqual(trip.rejectedCount, 0)
    }

    func testInaccurateReadingsAreIgnored() {
        var trip = TripDistanceAccumulator()
        trip.add(sample(0))
        let bad = trip.add(sample(1, accuracy: 120))
        XCTAssertEqual(bad, .failure(.init(reason: .inaccurate)))
        let invalid = trip.add(LocationSample(latitude: 0, longitude: 0, timestamp: base.addingTimeInterval(5), horizontalAccuracy: -1))
        XCTAssertEqual(invalid, .failure(.init(reason: .inaccurate)))
        XCTAssertEqual(trip.meters, 0)
    }

    func testParkedDriftDoesNotAddMiles() {
        var trip = TripDistanceAccumulator()
        trip.add(sample(0, accuracy: 15))
        // 40 minutes of jitter within the reported accuracy while parked, speed unknown.
        for i in 1...240 {
            let jitter = (Double(i % 7) - 3) * 0.00003  // up to ±10 m north-south, ±8 m east-west
            let s = LocationSample(latitude: 38.5 + jitter, longitude: -121.5 - jitter, timestamp: base.addingTimeInterval(Double(i) * 10), horizontalAccuracy: 15)
            trip.add(s)
        }
        XCTAssertEqual(trip.meters, 0, "Drift while parked must not count")
    }

    func testLargeDriftIsIgnoredWhenSpeedSaysParked() {
        var trip = TripDistanceAccumulator()
        trip.add(sample(0, accuracy: 10, speed: 0))
        // Jumps of up to ~45 m (urban multipath) while the Doppler speed reads 0.
        for i in 1...120 {
            let jitter = (Double(i % 5) - 2) * 0.0002
            trip.add(LocationSample(latitude: 38.5 + jitter, longitude: -121.5, timestamp: base.addingTimeInterval(Double(i) * 10), horizontalAccuracy: 10, speed: 0.1))
        }
        XCTAssertEqual(trip.meters, 0)
        // Driving off is still counted.
        for i in 1...10 { trip.add(sample(130 + i, speed: 11)) }
        XCTAssertGreaterThan(trip.meters, 900)
    }

    func testGPSJumpIsRejectedAndTripContinues() {
        var trip = TripDistanceAccumulator()
        trip.add(sample(0))
        trip.add(sample(1))
        // A reading 5 km away one second later (18 000 km/h).
        let jump = LocationSample(latitude: 38.55, longitude: -121.5, timestamp: base.addingTimeInterval(11), horizontalAccuracy: 8)
        XCTAssertEqual(trip.add(jump), .failure(.init(reason: .implausibleJump)))
        trip.add(sample(2))
        XCTAssertEqual(trip.meters, 2 * 111.2, accuracy: 1)
    }

    func testOutOfOrderReadingIgnored() {
        var trip = TripDistanceAccumulator()
        trip.add(sample(5))
        XCTAssertEqual(trip.add(sample(4)), .failure(.init(reason: .outOfOrder)))
    }

    func testSlowMovementIsNotLostBelowTheThreshold() {
        var trip = TripDistanceAccumulator()
        // 5 m steps: each is below the 12 m drift threshold, but they add up from the anchor.
        for i in 0...40 { trip.add(sample(i, latStep: 0.000045, seconds: 5, accuracy: 5)) }
        XCTAssertEqual(trip.meters, 40 * 5.0, accuracy: 15)
    }

    func testAutoDetectorStartsAfterSustainedDrivingAndBackfills() {
        var detector = AutoTripDetector()
        let config = AutoTripDetector.Config(startSpeed: 4.5, startConfirmSeconds: 40, stopSpeed: 1.5, stopAfterSeconds: 300)
        XCTAssertNil(detector.process(sample(0, speed: 0.5), config: config))
        XCTAssertNil(detector.process(sample(1, speed: 9), config: config))
        XCTAssertNil(detector.process(sample(2, speed: 10), config: config))
        XCTAssertNil(detector.process(sample(3, speed: 10), config: config))
        let event = detector.process(sample(5, speed: 11), config: config)
        guard case .started(let at, let backfill)? = event else { return XCTFail("Expected a start, got \(String(describing: event))") }
        XCTAssertEqual(at, sample(1).timestamp)
        XCTAssertEqual(backfill.count, 4)
        XCTAssertTrue(detector.isDriving)
    }

    func testAutoDetectorIgnoresAShortBurst() {
        var detector = AutoTripDetector()
        let config = AutoTripDetector.Config(startSpeed: 4.5, startConfirmSeconds: 40)
        _ = detector.process(sample(0, speed: 6), config: config)
        _ = detector.process(sample(1, speed: 0.2), config: config)
        XCTAssertEqual(detector.state, .idle)
    }

    func testAutoDetectorEndsAtLastMovementByTick() {
        var detector = AutoTripDetector()
        let config = AutoTripDetector.Config(startSpeed: 4.5, startConfirmSeconds: 10, stopSpeed: 1.5, stopAfterSeconds: 300)
        _ = detector.process(sample(0, speed: 10), config: config)
        _ = detector.process(sample(2, speed: 10), config: config)
        _ = detector.process(sample(6, speed: 12), config: config)
        let lastMoving = sample(6).timestamp
        XCTAssertNil(detector.tick(now: lastMoving.addingTimeInterval(200), config: config))
        XCTAssertEqual(detector.tick(now: lastMoving.addingTimeInterval(301), config: config), .ended(at: lastMoving))
        XCTAssertFalse(detector.isDriving)
    }

    func testResumedAutomaticTripStillEndsWhenParked() {
        var detector = AutoTripDetector()
        let config = AutoTripDetector.Config(stopAfterSeconds: 300)
        detector.resumeDriving(at: base)
        XCTAssertTrue(detector.isDriving)
        // Parked readings after the resume do not restart anything and the trip ends by time.
        XCTAssertNil(detector.process(sample(1, latStep: 0, speed: 0), config: config))
        XCTAssertEqual(detector.tick(now: base.addingTimeInterval(301), config: config), .ended(at: base))
    }

    func testTrackerStateRoundTripsThroughJSON() throws {
        var trip = TripDistanceAccumulator()
        for i in 0..<5 { trip.add(sample(i)) }
        let data = try JSONEncoder().encode(trip)
        var restored = try JSONDecoder().decode(TripDistanceAccumulator.self, from: data)
        XCTAssertEqual(restored, trip)
        // Continues from the saved anchor: the next reading adds its distance.
        let before = restored.meters
        restored.add(sample(5))
        XCTAssertEqual(restored.meters - before, sample(4).meters(to: sample(5)), accuracy: 0.001)
    }

    func testAutoDetectorDerivesSpeedWhenUnknown() {
        var detector = AutoTripDetector()
        let config = AutoTripDetector.Config(startSpeed: 4.5, startConfirmSeconds: 20)
        // 111 m every 10 s = 11 m/s with no speed reported.
        var started = false
        for i in 0...5 {
            if case .started? = detector.process(sample(i), config: config) { started = true }
        }
        XCTAssertTrue(started)
    }

    func testDetectorConfigFromSettings() {
        var settings = TrackingSettings()
        settings.autoStartSpeedMph = 10
        settings.autoStopMinutes = 5
        let config = AutoTripDetector.Config(settings: settings)
        XCTAssertEqual(config.startSpeed, 4.47, accuracy: 0.01)
        XCTAssertEqual(config.stopAfterSeconds, 300)
    }

    func testPowerSaverWhenParked() {
        let start = base
        XCTAssertEqual(TrackingPower.level(current: .precise, lastMovementAt: start, now: start.addingTimeInterval(60), rawSpeed: 0), .precise)
        XCTAssertEqual(TrackingPower.level(current: .precise, lastMovementAt: start, now: start.addingTimeInterval(200), rawSpeed: 0), .saver)
        XCTAssertEqual(TrackingPower.level(current: .saver, lastMovementAt: start, now: start.addingTimeInterval(900), rawSpeed: 5), .precise)
    }

    func testRecoveryDecision() {
        let start = base
        XCTAssertEqual(TripRecovery.decide(startedAt: start, lastReadingAt: start.addingTimeInterval(600), now: start.addingTimeInterval(900), canTrack: true), .resume)
        XCTAssertEqual(TripRecovery.decide(startedAt: start, lastReadingAt: start.addingTimeInterval(600), now: start.addingTimeInterval(4000), canTrack: true), .ask(endAt: start.addingTimeInterval(600)))
        XCTAssertEqual(TripRecovery.decide(startedAt: start, lastReadingAt: nil, now: start.addingTimeInterval(60), canTrack: false), .ask(endAt: start), "Without permission the driver decides")
    }

    func testRouteSimplificationKeepsShapeAndRoundTrips() {
        var points: [GeoPoint] = []
        for i in 0..<200 { points.append(GeoPoint(latitude: 38.5 + Double(i) * 0.0001, longitude: -121.5)) }
        for i in 0..<200 { points.append(GeoPoint(latitude: 38.52, longitude: -121.5 + Double(i) * 0.0001)) }
        let simple = RouteSimplifier.simplify(points)
        XCTAssertLessThan(simple.count, 10)
        XCTAssertEqual(simple.first, points.first)
        XCTAssertEqual(simple.last, points.last)
        let decoded = RouteSimplifier.decode(RouteSimplifier.encode(simple))
        XCTAssertEqual(decoded.count, simple.count)
        XCTAssertEqual(decoded.last!.longitude, simple.last!.longitude, accuracy: 0.00001)
        XCTAssertTrue(RouteSimplifier.decode(Data("garbage".utf8)).isEmpty)
        XCTAssertTrue(RouteSimplifier.decode(nil).isEmpty)
    }

    func testRouteSimplificationRespectsPointCap() {
        let zigzag = (0..<5000).map { GeoPoint(latitude: 38.5 + Double($0) * 0.0001, longitude: -121.5 + ($0 % 2 == 0 ? 0 : 0.001)) }
        XCTAssertLessThanOrEqual(RouteSimplifier.simplify(zigzag, maximumPoints: 300).count, 300)
    }

    func testTrackingSettingsClampOutOfRangeValues() throws {
        let data = Data(#"{"maximumAccuracyMeters":5000,"autoStopMinutes":0}"#.utf8)
        let settings = try JSONDecoder().decode(TrackingSettings.self, from: data)
        XCTAssertEqual(settings.maximumAccuracyMeters, 200)
        XCTAssertEqual(settings.autoStopMinutes, 1)
        XCTAssertFalse(settings.autoDetectTrips, "Automatic detection is opt-in")
    }
}
