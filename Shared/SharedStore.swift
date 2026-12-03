import DashProfitCore
import Foundation

/// App-level options that are not part of the decision engine.
struct AppOptions: Codable, Equatable {
    enum RecognitionMode: String, Codable, CaseIterable {
        case accurate, fast

        var title: String {
            switch self {
            case .accurate: return "Accurate (recommended)"
            case .fast: return "Fast"
            }
        }
    }

    enum Appearance: String, Codable, CaseIterable {
        case dark, system, light

        var title: String { rawValue.capitalized }
    }

    var recognitionMode: RecognitionMode = .accurate
    /// Dark by default: easier on the eyes in a car at night.
    var appearance: Appearance = .dark
    /// Keep a downscaled copy of analyzed screenshots (off by default).
    var retainScreenshots = false
    /// Days of offer history to keep; 0 keeps everything.
    var historyRetentionDays = 90
    /// Live Scan only reacts to screens with at least two offer keywords.
    var liveScanRequireStrongEvidence = true
    var hasSeenShortcutGuide = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case recognitionMode, appearance, retainScreenshots, historyRetentionDays, liveScanRequireStrongEvidence, hasSeenShortcutGuide
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppOptions()
        recognitionMode = (try? c.decodeIfPresent(RecognitionMode.self, forKey: .recognitionMode)) ?? d.recognitionMode
        appearance = (try? c.decodeIfPresent(Appearance.self, forKey: .appearance)) ?? d.appearance
        retainScreenshots = (try? c.decodeIfPresent(Bool.self, forKey: .retainScreenshots)) ?? d.retainScreenshots
        historyRetentionDays = (try? c.decodeIfPresent(Int.self, forKey: .historyRetentionDays)) ?? d.historyRetentionDays
        liveScanRequireStrongEvidence = (try? c.decodeIfPresent(Bool.self, forKey: .liveScanRequireStrongEvidence)) ?? d.liveScanRequireStrongEvidence
        hasSeenShortcutGuide = (try? c.decodeIfPresent(Bool.self, forKey: .hasSeenShortcutGuide)) ?? d.hasSeenShortcutGuide
    }
}

/// Status the Live Scan extension publishes for the app to display.
struct LiveScanStatus: Codable, Equatable {
    var isRunning: Bool
    var updatedAt: Date
    var framesExamined: Int
    var screensRead: Int
    var offersFound: Int
    var lastMessage: String
}

/// Small, synchronous persistence shared by the app, App Intents and the Live Scan
/// extension: settings and options in (App Group) UserDefaults, plus JSON files.
final class SharedStore {
    static let shared = SharedStore()

    private enum Key {
        static let settings = "dashprofit.settings.v1"
        static let preferences = "dashprofit.notificationPreferences.v1"
        static let options = "dashprofit.options.v1"
        static let duplicates = "dashprofit.duplicates.v1"
        static let latest = "dashprofit.latestAnalysis.v1"
        static let liveScan = "dashprofit.liveScanStatus.v1"
        static let geocodeCache = "dashprofit.geocodeCache.v1"
    }

    private let defaults: UserDefaults
    let directory: URL
    private let lock = NSLock()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = AppGroup.defaults, directory: URL = AppGroup.directory) {
        self.defaults = defaults
        self.directory = directory
        try? FileManager.default.createDirectory(at: inboxDirectory, withIntermediateDirectories: true)
    }

    // MARK: - Generic helpers

    private func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? encoder.encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    // MARK: - Settings

    func loadSettings() -> DecisionSettings { load(DecisionSettings.self, key: Key.settings) ?? DecisionSettings() }
    func saveSettings(_ settings: DecisionSettings) { save(settings, key: Key.settings) }

    func loadPreferences() -> NotificationPreferences { load(NotificationPreferences.self, key: Key.preferences) ?? NotificationPreferences() }
    func savePreferences(_ preferences: NotificationPreferences) { save(preferences, key: Key.preferences) }

    func loadOptions() -> AppOptions { load(AppOptions.self, key: Key.options) ?? AppOptions() }
    func saveOptions(_ options: AppOptions) { save(options, key: Key.options) }

    // MARK: - Duplicates

    /// Atomically checks for a recent identical offer and registers this one if new.
    /// Returns the earlier entry when it is a duplicate.
    func checkAndRegisterDuplicate(fingerprint: String, analysisID: UUID, window: TimeInterval, now: Date = Date()) -> DuplicateDetector.Entry? {
        lock.lock()
        defer { lock.unlock() }
        var detector = load(DuplicateDetector.self, key: Key.duplicates) ?? DuplicateDetector()
        detector.prune(now: now, window: max(window, 60))
        if let previous = detector.duplicate(of: fingerprint, now: now, window: window) {
            return previous
        }
        detector.register(fingerprint, analysisID: analysisID, now: now)
        save(detector, key: Key.duplicates)
        return nil
    }

    func clearDuplicates() { defaults.removeObject(forKey: Key.duplicates) }

    // MARK: - Latest analysis (quick display across processes)

    func saveLatest(_ analysis: OfferAnalysis) { save(analysis, key: Key.latest) }
    func loadLatest() -> OfferAnalysis? { load(OfferAnalysis.self, key: Key.latest) }
    func clearLatest() { defaults.removeObject(forKey: Key.latest) }

    // MARK: - Restaurant knowledge snapshot

    private var knowledgeURL: URL { directory.appendingPathComponent("restaurant-knowledge.json") }

    func loadRestaurantKnowledge() -> RestaurantKnowledge {
        guard let data = try? Data(contentsOf: knowledgeURL),
              let knowledge = try? decoder.decode(RestaurantKnowledge.self, from: data) else { return .empty }
        return knowledge
    }

    func saveRestaurantKnowledge(_ knowledge: RestaurantKnowledge) {
        guard let data = try? encoder.encode(knowledge) else { return }
        try? data.write(to: knowledgeURL, options: .atomic)
    }

    // MARK: - Live Scan inbox (extension → app)

    var inboxDirectory: URL { directory.appendingPathComponent("inbox", isDirectory: true) }

    /// Each analysis is written to its own file atomically, so the extension and the app
    /// never contend for the same file.
    func enqueueInbox(_ analysis: OfferAnalysis) {
        guard let data = try? encoder.encode(analysis) else { return }
        let url = inboxDirectory.appendingPathComponent("\(analysis.id.uuidString).json")
        try? data.write(to: url, options: .atomic)
    }

    /// Reads and removes every queued analysis, oldest first.
    func drainInbox() -> [OfferAnalysis] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: inboxDirectory, includingPropertiesForKeys: nil)) ?? []
        var result: [OfferAnalysis] = []
        for url in urls where url.pathExtension == "json" {
            if let data = try? Data(contentsOf: url), let analysis = try? decoder.decode(OfferAnalysis.self, from: data) {
                result.append(analysis)
            }
            try? FileManager.default.removeItem(at: url)
        }
        return result.sorted { $0.evaluatedAt < $1.evaluatedAt }
    }

    // MARK: - Live Scan status

    func saveLiveScanStatus(_ status: LiveScanStatus) { save(status, key: Key.liveScan) }
    func loadLiveScanStatus() -> LiveScanStatus? { load(LiveScanStatus.self, key: Key.liveScan) }

    // MARK: - Geocode cache (destination text → coordinate)

    func cachedLocation(for text: String) -> GeoPoint? {
        let cache = load([String: GeoPoint].self, key: Key.geocodeCache) ?? [:]
        return cache[text.lowercased()]
    }

    func cacheLocation(_ point: GeoPoint, for text: String) {
        lock.lock()
        defer { lock.unlock() }
        var cache = load([String: GeoPoint].self, key: Key.geocodeCache) ?? [:]
        if cache.count > 300 { cache.removeAll() }
        cache[text.lowercased()] = point
        save(cache, key: Key.geocodeCache)
    }

    // MARK: - Reset

    func resetAll() {
        for key in [Key.settings, Key.preferences, Key.options, Key.duplicates, Key.latest, Key.liveScan, Key.geocodeCache] {
            defaults.removeObject(forKey: key)
        }
        try? FileManager.default.removeItem(at: knowledgeURL)
        _ = drainInbox()
    }
}
