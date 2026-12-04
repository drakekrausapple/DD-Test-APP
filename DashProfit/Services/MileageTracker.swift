import CoreLocation
import DashProfitCore
import Foundation
import Observation
import SwiftData

/// Records business mileage with Core Location.
///
/// - A trip started by the driver keeps recording in the background (iOS shows the
///   location indicator) until the driver stops it.
/// - Optional automatic trips: with Always access, significant-change monitoring wakes the
///   app after the iPhone moves roughly 500 m; GPS then runs briefly and a trip starts only
///   once driving speed is confirmed. The first stretch of such a drive can be missed.
/// - Readings are filtered (accuracy, jumps, parked drift) by `TripDistanceAccumulator`.
/// - When parked for a while the GPS drops to a low-power mode, and goes back to full
///   accuracy as soon as the car moves.
/// - Progress is saved every 30 seconds, so a trip interrupted by the app being stopped
///   can be resumed or ended at its last reading on the next launch.
@MainActor
@Observable
final class MileageTracker: NSObject, CLLocationManagerDelegate {
    static let shared = MileageTracker()

    enum Signal: Equatable {
        case searching, good, weak, unavailable
    }

    /// A trip that was still recording when the app stopped, too long ago to continue.
    struct RecoveryPrompt: Identifiable, Equatable {
        var id: UUID
        var startedAt: Date
        var lastReadingAt: Date
        var miles: Decimal
    }

    private(set) var activeTripID: UUID?
    private(set) var activeTripStartedAt: Date?
    private(set) var activeTripSource: TripSource?
    private(set) var activeTripPurpose: TripPurpose = .business
    /// Distance of the active trip, updated with every accepted reading.
    private(set) var liveMeters: Double = 0
    private(set) var signal: Signal = .searching
    private(set) var power: TrackingPower = .precise
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var hasFullAccuracy = true
    private(set) var isMonitoringForDrives = false
    private(set) var problem: String?
    var recoveryPrompt: RecoveryPrompt?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let repository: ProfitRepository
    @ObservationIgnored private let store: ProfitStore
    @ObservationIgnored private(set) var tracking = TrackingSettings()
    @ObservationIgnored private var accumulator = TripDistanceAccumulator()
    @ObservationIgnored private var route: [GeoPoint] = []
    @ObservationIgnored private var detector = AutoTripDetector()
    @ObservationIgnored private var lastFlush = Date.distantPast
    @ObservationIgnored private var lastReadingAt: Date?
    @ObservationIgnored private var lastPreciseReadingAt: Date?
    @ObservationIgnored private var lastLocation: (point: GeoPoint, at: Date)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var probeDeadline: Date?
    @ObservationIgnored private var standardUpdatesRunning = false
    @ObservationIgnored private var pendingStart: TripPurpose?
    @ObservationIgnored private var restored = false
    /// Called after a trip ends (for goal and limit checks).
    @ObservationIgnored var onTripEnded: (() -> Void)?
    /// Whether automatic trips are included in the driver's plan (DashProfit Pro).
    @ObservationIgnored var autoDetectEntitled: () -> Bool = { true }
    /// Kept so the database outlives the repository's context.
    @ObservationIgnored private let container: ModelContainer

    init(container: ModelContainer = Persistence.container, store: ProfitStore = .shared) {
        self.container = container
        repository = ProfitRepository(context: container.mainContext)
        self.store = store
        super.init()
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        authorization = manager.authorizationStatus
        hasFullAccuracy = manager.accuracyAuthorization == .fullAccuracy
        tracking = store.loadSettings().tracking
    }

    var isRecording: Bool { activeTripID != nil }
    var liveMiles: Decimal { Mileage.miles(fromMeters: liveMeters) }
    var canTrack: Bool { authorization == .authorizedAlways || authorization == .authorizedWhenInUse }

    // MARK: - Launch and settings

    /// Called once at launch (including a background launch by a location event): picks
    /// up a trip that was recording and restarts drive monitoring.
    func restoreOnLaunch(now: Date = Date()) {
        guard !restored else { return }
        restored = true
        let open = repository.activeTrips()
        // Only one trip can record; close any older leftovers at their last reading.
        for stale in open.dropFirst() {
            stale.endedAt = max(stale.startedAt, stale.lastReadingAt ?? stale.startedAt)
            stale.wasInterrupted = true
        }
        repository.save()
        if let trip = open.first {
            switch TripRecovery.decide(startedAt: trip.startedAt, lastReadingAt: trip.lastReadingAt, now: now, canTrack: canTrack) {
            case .resume:
                trip.wasInterrupted = true
                repository.save()
                resume(trip)
            case .ask(let endAt):
                recoveryPrompt = RecoveryPrompt(id: trip.id, startedAt: trip.startedAt, lastReadingAt: endAt, miles: trip.miles)
            }
        }
        updateDriveMonitoring()
    }

    func apply(tracking newValue: TrackingSettings) {
        guard newValue != tracking else { return }
        tracking = newValue
        updateDriveMonitoring()
    }

    /// Saves progress before the app is terminated (the trip stays open for recovery).
    func prepareForTermination() {
        flush(force: true)
    }

    // MARK: - Permissions

    func requestWhenInUse() {
        manager.requestWhenInUseAuthorization()
    }

    /// Needed for automatic trips. iOS shows this prompt at most once; afterwards the
    /// driver changes it in iOS Settings.
    func requestAlways() {
        manager.requestAlwaysAuthorization()
    }

    // MARK: - Manual trips

    func startTrip(purpose: TripPurpose) {
        guard activeTripID == nil else { return }
        switch authorization {
        case .notDetermined:
            pendingStart = purpose
            manager.requestWhenInUseAuthorization()
            return
        case .denied, .restricted:
            problem = "Location access is off for Gigvanta (or Location Services are off). Allow it in iOS Settings › Gigvanta › Location, or add the trip's miles by hand."
            return
        default:
            break
        }
        resolveRecoveryByEnding()
        beginTrip(at: Date(), purpose: purpose, source: .manual, backfill: [])
    }

    func stopTrip() {
        endActiveTrip(at: Date())
    }

    /// Changes the purpose of the trip that is recording.
    func setActivePurpose(_ purpose: TripPurpose) {
        guard let id = activeTripID, let trip = repository.trip(id: id) else { return }
        trip.purpose = purpose
        activeTripPurpose = purpose
        repository.save()
    }

    // MARK: - Recovery

    func continueRecoveredTrip() {
        guard let prompt = recoveryPrompt, let trip = repository.trip(id: prompt.id) else {
            recoveryPrompt = nil
            return
        }
        recoveryPrompt = nil
        trip.wasInterrupted = true
        repository.save()
        if canTrack {
            resume(trip)
        } else {
            problem = "Allow location access to continue recording this trip."
        }
    }

    func endRecoveredTrip() {
        resolveRecoveryByEnding()
    }

    private func resolveRecoveryByEnding() {
        guard let prompt = recoveryPrompt else { return }
        recoveryPrompt = nil
        guard let trip = repository.trip(id: prompt.id), trip.isActive else { return }
        trip.endedAt = prompt.lastReadingAt
        trip.wasInterrupted = true
        repository.save()
        if store.loadTrackerState()?.tripID == prompt.id { store.saveTrackerState(nil) }
    }

    // MARK: - Delivery locations

    /// Where the driver is right now, for attaching to a delivery they log. Only while a
    /// trip is recording, only if the driver allows it, and only if the fix is recent.
    func deliveryLocation(now: Date = Date()) -> GeoPoint? {
        guard tracking.saveDeliveryLocations, isRecording, let last = lastLocation,
              now.timeIntervalSince(last.at) <= 300 else { return nil }
        return last.point
    }

    /// Stops everything (used by Reset). Deletes nothing.
    func stopAll() {
        if isRecording { endActiveTrip(at: Date()) }
        recoveryPrompt = nil
        isMonitoringForDrives = false
        detector.reset()
        manager.stopMonitoringSignificantLocationChanges()
        stopStandardUpdates()
        store.saveTrackerState(nil)
    }

    // MARK: - Trip lifecycle

    private func beginTrip(at date: Date, purpose: TripPurpose, source: TripSource, backfill: [LocationSample]) {
        let trip = repository.startTrip(at: date, purpose: purpose, source: source)
        activeTripID = trip.id
        activeTripStartedAt = date
        activeTripSource = source
        activeTripPurpose = purpose
        accumulator = TripDistanceAccumulator()
        route = []
        liveMeters = 0
        problem = nil
        signal = .searching
        lastReadingAt = nil
        for sample in backfill { addToTrip(sample) }
        power = .precise
        startStandardUpdates()
        if authorization == .authorizedAlways && CLLocationManager.significantLocationChangeMonitoringAvailable() {
            // Lets iOS relaunch DashProfit if it is stopped during the trip.
            manager.startMonitoringSignificantLocationChanges()
        }
        if !hasFullAccuracy {
            manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "MileageTracking")
        }
        flush(force: true)
        Log.mileage.info("Trip started (\(source.rawValue, privacy: .public))")
    }

    private func resume(_ trip: TripRecord) {
        activeTripID = trip.id
        activeTripStartedAt = trip.startedAt
        activeTripSource = trip.source
        activeTripPurpose = trip.purpose
        if let saved = store.loadTrackerState(), saved.tripID == trip.id {
            accumulator = saved.accumulator
        } else {
            accumulator = TripDistanceAccumulator(meters: trip.trackedMeters)
        }
        route = trip.route
        liveMeters = accumulator.meters
        lastReadingAt = trip.lastReadingAt
        if trip.source == .automatic {
            // Treat the car as moving now, so the trip still ends if it stays parked.
            detector.resumeDriving(at: Date())
        }
        power = .precise
        startStandardUpdates()
        if authorization == .authorizedAlways && CLLocationManager.significantLocationChangeMonitoringAvailable() {
            manager.startMonitoringSignificantLocationChanges()
        }
        Log.mileage.info("Trip resumed")
    }

    private func endActiveTrip(at end: Date) {
        guard let id = activeTripID else { return }
        flush(force: true)
        if let trip = repository.trip(id: id) {
            trip.endedAt = max(trip.startedAt, end)
            if let readingAt = lastReadingAt { trip.lastReadingAt = readingAt }
            // A detected "trip" that went nowhere is noise, not a drive.
            if trip.source == .automatic && !trip.isCorrected && trip.trackedMeters < Mileage.meters(fromMiles: dec("0.2")) {
                repository.delete(trip)
            } else {
                repository.save()
            }
        }
        activeTripID = nil
        activeTripStartedAt = nil
        activeTripSource = nil
        accumulator = TripDistanceAccumulator()
        route = []
        liveMeters = 0
        lastReadingAt = nil
        store.saveTrackerState(nil)
        detector.reset()
        Log.mileage.info("Trip ended")
        onTripEnded?()
        if isMonitoringForDrives {
            stopStandardUpdates()
        } else {
            stopStandardUpdates()
            manager.stopMonitoringSignificantLocationChanges()
        }
    }

    // MARK: - Automatic trips

    private var autoDetectAllowed: Bool {
        tracking.autoDetectTrips && autoDetectEntitled() && authorization == .authorizedAlways
            && CLLocationManager.significantLocationChangeMonitoringAvailable()
    }

    /// Re-checks drive detection after Pro access changed.
    func refreshAccess() {
        updateDriveMonitoring()
    }

    private func updateDriveMonitoring() {
        if autoDetectAllowed {
            if !isMonitoringForDrives {
                isMonitoringForDrives = true
                detector.reset()
                manager.startMonitoringSignificantLocationChanges()
                Log.mileage.info("Drive detection on")
            }
        } else if isMonitoringForDrives {
            isMonitoringForDrives = false
            detector.reset()
            probeDeadline = nil
            if !isRecording {
                manager.stopMonitoringSignificantLocationChanges()
                stopStandardUpdates()
            }
            Log.mileage.info("Drive detection off")
        }
    }

    private var detectorConfig: AutoTripDetector.Config { AutoTripDetector.Config(settings: tracking) }

    private func handle(_ event: AutoTripDetector.Event) {
        switch event {
        case .started(let at, let backfill):
            guard !isRecording else { return }
            resolveRecoveryByEnding()
            probeDeadline = nil
            beginTrip(at: at, purpose: tracking.autoTripPurpose, source: .automatic, backfill: backfill)
        case .ended(let at):
            if isRecording && activeTripSource == .automatic {
                endActiveTrip(at: at)
            }
        }
    }

    // MARK: - Location updates

    private func startStandardUpdates() {
        applyPower()
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        if !standardUpdatesRunning {
            manager.startUpdatingLocation()
            standardUpdatesRunning = true
        }
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
        }
    }

    private func stopStandardUpdates() {
        if standardUpdatesRunning {
            manager.stopUpdatingLocation()
            standardUpdatesRunning = false
        }
        manager.allowsBackgroundLocationUpdates = isMonitoringForDrives
        timer?.invalidate()
        timer = nil
        probeDeadline = nil
        if !isRecording { signal = .searching }
    }

    private func applyPower() {
        switch power {
        case .precise:
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.distanceFilter = 10
        case .saver:
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            manager.distanceFilter = 50
        }
    }

    private func process(_ samples: [LocationSample], now: Date = Date()) {
        for sample in samples {
            // iOS can hand over an old cached position first.
            guard now.timeIntervalSince(sample.timestamp) < 600 else { continue }
            if let start = activeTripStartedAt, sample.timestamp < start { continue }
            if sample.horizontalAccuracy >= 0 && sample.horizontalAccuracy <= 100 {
                lastLocation = (sample.point, sample.timestamp)
            }
            if isRecording {
                let moved = addToTrip(sample)
                if activeTripSource == .automatic, let event = detector.process(sample, config: detectorConfig) {
                    handle(event)
                }
                adjustPower(for: sample, moved: moved, now: now)
            } else if isMonitoringForDrives {
                if !standardUpdatesRunning {
                    // Woken by a significant change: look closely for a few minutes.
                    probeDeadline = now.addingTimeInterval(240)
                    power = .precise
                    startStandardUpdates()
                }
                if let event = detector.process(sample, config: detectorConfig) {
                    handle(event)
                }
            }
        }
        flush()
    }

    /// Returns whether the reading looks like movement (for the power level).
    @discardableResult
    private func addToTrip(_ sample: LocationSample) -> Bool {
        let config = LocationFilterConfig(maximumAccuracy: tracking.maximumAccuracyMeters)
        let previousAnchor = accumulator.anchor
        let result = accumulator.add(sample, config: config)
        lastReadingAt = sample.timestamp
        switch result {
        case .success(let distance):
            route.append(sample.point)
            if route.count > 6000 {
                route = RouteSimplifier.simplify(route, toleranceMeters: 10, maximumPoints: 3000)
            }
            lastPreciseReadingAt = sample.timestamp
            signal = .good
            liveMeters = accumulator.meters
            return distance > 0
        case .failure(let error):
            switch error.reason {
            case .stationary, .outOfOrder:
                lastPreciseReadingAt = sample.timestamp
                if signal != .unavailable { signal = .good }
            case .inaccurate:
                if power == .precise { signal = .weak }
            case .implausibleJump:
                break
            }
            // In low-power mode readings are coarse: a clear move away from the last
            // position still means the car is driving again.
            if power == .saver, let anchor = previousAnchor, sample.horizontalAccuracy >= 0, sample.horizontalAccuracy <= 150 {
                return anchor.meters(to: sample) > 100 + sample.horizontalAccuracy
            }
            return false
        }
    }

    private func adjustPower(for sample: LocationSample, moved: Bool, now: Date) {
        let lastMovement = accumulator.lastMovementAt ?? activeTripStartedAt ?? now
        let speed = moved && sample.speed < 0 ? 5 : sample.speed
        let next = TrackingPower.level(current: power, lastMovementAt: lastMovement, now: now, rawSpeed: moved ? max(speed, 2) : speed)
        if next != power {
            power = next
            applyPower()
            Log.mileage.info("GPS power: \(next.rawValue, privacy: .public)")
        }
    }

    private func tick(now: Date = Date()) {
        if isRecording {
            if activeTripSource == .automatic, let event = detector.tick(now: now, config: detectorConfig) {
                handle(event)
            }
            if power == .precise, let last = lastPreciseReadingAt, now.timeIntervalSince(last) > 60 {
                signal = .weak
            }
            if power == .precise {
                let lastMovement = accumulator.lastMovementAt ?? activeTripStartedAt ?? now
                let next = TrackingPower.level(current: power, lastMovementAt: lastMovement, now: now, rawSpeed: -1)
                if next != power {
                    power = next
                    applyPower()
                }
            }
            flush()
        } else if isMonitoringForDrives {
            _ = detector.tick(now: now, config: detectorConfig)
            if let deadline = probeDeadline, now >= deadline, detector.state == .idle {
                // Not driving: go back to low-power significant-change monitoring.
                stopStandardUpdates()
            }
        } else {
            stopStandardUpdates()
        }
    }

    /// Saves the trip's distance, last reading and route (at most every 30 seconds).
    private func flush(force: Bool = false, now: Date = Date()) {
        guard let id = activeTripID else { return }
        guard force || now.timeIntervalSince(lastFlush) >= 30 else { return }
        lastFlush = now
        guard let trip = repository.trip(id: id) else {
            // The trip was deleted while recording.
            activeTripID = nil
            activeTripStartedAt = nil
            activeTripSource = nil
            liveMeters = 0
            store.saveTrackerState(nil)
            if !isMonitoringForDrives { manager.stopMonitoringSignificantLocationChanges() }
            stopStandardUpdates()
            return
        }
        trip.trackedMeters = accumulator.meters
        if let lastReadingAt { trip.lastReadingAt = lastReadingAt }
        trip.routeData = route.isEmpty ? nil : RouteSimplifier.encode(RouteSimplifier.simplify(route))
        repository.save()
        store.saveTrackerState(TrackerState(tripID: id, accumulator: accumulator))
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let samples = locations.map {
            LocationSample(
                latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude, timestamp: $0.timestamp,
                horizontalAccuracy: $0.horizontalAccuracy, speed: $0.speed
            )
        }
        Task { @MainActor in self.process(samples) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        let full = manager.accuracyAuthorization == .fullAccuracy
        Task { @MainActor in self.authorizationChanged(status, fullAccuracy: full) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let code = (error as? CLError)?.code
        Task { @MainActor in
            if code == .denied {
                self.signal = .unavailable
            } else if self.isRecording {
                self.signal = .weak
            }
        }
    }

    private func authorizationChanged(_ status: CLAuthorizationStatus, fullAccuracy: Bool) {
        authorization = status
        hasFullAccuracy = fullAccuracy
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            problem = nil
            if let purpose = pendingStart {
                pendingStart = nil
                startTrip(purpose: purpose)
            } else if isRecording && !standardUpdatesRunning {
                startStandardUpdates()
            }
        case .denied, .restricted:
            pendingStart = nil
            if isRecording {
                signal = .unavailable
                problem = "Location access was turned off, so this trip is not recording. Allow location in iOS Settings, or stop the trip and correct its miles."
                flush(force: true)
            }
        case .notDetermined:
            break
        @unknown default:
            break
        }
        updateDriveMonitoring()
    }
}

/// What the mileage tracker needs to continue a trip after the app was stopped: the
/// distance so far and the last accepted position.
struct TrackerState: Codable, Equatable {
    var tripID: UUID
    var accumulator: TripDistanceAccumulator
}
