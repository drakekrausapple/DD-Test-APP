import Foundation

/// Locates the App Group shared by the app and the Live Scan broadcast extension.
///
/// The identifier is injected into Info.plist from the `DASHPROFIT_BUNDLE_ID_PREFIX`
/// build setting (`group.<prefix>.dashprofit`). If the App Group is not provisioned
/// (for example the capability was removed for a free developer account), everything
/// falls back to the app's own container and Live Scan reports that it cannot share data.
enum AppGroup {
    static let identifier: String? = {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "DashProfitAppGroupIdentifier") as? String,
              !value.isEmpty, !value.contains("$(") else { return nil }
        return value
    }()

    static let containerURL: URL? = {
        guard let identifier else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }()

    static var isAvailable: Bool { containerURL != nil }

    static let defaults: UserDefaults = {
        if let identifier, containerURL != nil, let shared = UserDefaults(suiteName: identifier) {
            return shared
        }
        return .standard
    }()

    /// Shared directory for small JSON files (restaurant snapshot, Live Scan inbox).
    static let directory: URL = {
        let base = containerURL
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let url = base.appendingPathComponent("DashProfit", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// Bundle identifier of the broadcast extension, for the system broadcast picker.
    static let broadcastExtensionBundleID: String? = {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "DashProfitBroadcastExtensionBundleID") as? String,
              !value.isEmpty, !value.contains("$(") else { return nil }
        return value
    }()
}
