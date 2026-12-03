import Foundation

/// Mirrors `UNAuthorizationStatus` without importing UserNotifications.
public enum NotificationAuthorization: String, Codable, Sendable {
    case notDetermined, denied, authorized, provisional, ephemeral

    public var canDeliver: Bool {
        switch self {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined, .denied: return false
        }
    }
}

public struct NotificationPreferences: Codable, Equatable, Sendable {
    public var enabled = true
    public var playSound = true
    /// Requires the Time Sensitive Notifications capability; otherwise iOS treats it as normal.
    public var timeSensitive = false
    /// Remove older DashProfit offer notifications so only the latest is shown.
    public var keepOnlyLatest = true
    public var notifyOnAccept = true
    public var notifyOnConsider = true
    public var notifyOnDecline = true
    public var notifyOnVerification = true
    /// Play a haptic in-app when a result arrives while DashProfit is open.
    public var inAppHaptics = true

    public init() {}

    enum CodingKeys: String, CodingKey {
        case enabled, playSound, timeSensitive, keepOnlyLatest
        case notifyOnAccept, notifyOnConsider, notifyOnDecline, notifyOnVerification, inAppHaptics
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = NotificationPreferences()
        enabled = c.value(Bool.self, .enabled, default: d.enabled)
        playSound = c.value(Bool.self, .playSound, default: d.playSound)
        timeSensitive = c.value(Bool.self, .timeSensitive, default: d.timeSensitive)
        keepOnlyLatest = c.value(Bool.self, .keepOnlyLatest, default: d.keepOnlyLatest)
        notifyOnAccept = c.value(Bool.self, .notifyOnAccept, default: d.notifyOnAccept)
        notifyOnConsider = c.value(Bool.self, .notifyOnConsider, default: d.notifyOnConsider)
        notifyOnDecline = c.value(Bool.self, .notifyOnDecline, default: d.notifyOnDecline)
        notifyOnVerification = c.value(Bool.self, .notifyOnVerification, default: d.notifyOnVerification)
        inAppHaptics = c.value(Bool.self, .inAppHaptics, default: d.inAppHaptics)
    }
}

public struct NotificationPayload: Equatable, Sendable {
    public enum Category: String, Sendable {
        case offer = "DASHPROFIT_OFFER"
        case verify = "DASHPROFIT_VERIFY"
    }

    public var identifier: String
    public var title: String
    public var body: String
    public var category: Category
    public var threadIdentifier: String
    public var analysisID: UUID
    public var playSound: Bool
    public var timeSensitive: Bool
    /// 0...1, used by iOS to rank notifications in a summary.
    public var relevance: Double
}

public enum NotificationDecision: Equatable, Sendable {
    case deliver(NotificationPayload)
    case suppressedDuplicate
    case disabledByUser
    case filteredByPreference
    case permissionDenied
    case permissionNotDetermined
    /// iOS rejected the request (message from the system).
    case deliveryFailed(String)

    /// When notifications cannot be shown, the result must be surfaced another way
    /// (in-app banner and the Shortcut's returned text).
    public var needsFallback: Bool {
        switch self {
        case .permissionDenied, .permissionNotDetermined, .disabledByUser, .deliveryFailed: return true
        case .deliver, .suppressedDuplicate, .filteredByPreference: return false
        }
    }

    /// Short explanation for the UI.
    public var explanation: String {
        switch self {
        case .deliver: return "Notification sent."
        case .suppressedDuplicate: return "Same offer as a moment ago — no new notification."
        case .disabledByUser: return "DashProfit notifications are turned off in Settings."
        case .filteredByPreference: return "Notifications for this recommendation type are turned off."
        case .permissionDenied: return "Notifications are not allowed. Enable them in iOS Settings › Notifications › DashProfit."
        case .permissionNotDetermined: return "Allow notifications in DashProfit to get alerts while driving."
        case .deliveryFailed(let message): return "iOS could not show the notification: \(message)"
        }
    }
}

/// Builds compact, glanceable notification text and decides whether to deliver.
public enum NotificationComposer {
    public static let threadIdentifier = "dashprofit.offers"

    public static func payload(for analysis: OfferAnalysis, settings: DecisionSettings, preferences: NotificationPreferences) -> NotificationPayload {
        NotificationPayload(
            identifier: "offer-" + analysis.id.uuidString,
            title: analysis.headline,
            body: body(for: analysis, settings: settings),
            category: analysis.needsVerification ? .verify : .offer,
            threadIdentifier: threadIdentifier,
            analysisID: analysis.id,
            playSound: preferences.playSound,
            timeSensitive: preferences.timeSensitive && analysis.verdict == .accept,
            relevance: analysis.verdict == .accept ? 1.0 : 0.5
        )
    }

    /// The first line: `$9.50 | 4.0 mi | $2.38/mi`.
    public static func keyLine(for offer: Offer, settings: DecisionSettings) -> String {
        let payout = offer.payout.map(Fmt.money) ?? "$?"
        let miles = offer.miles.map(Fmt.miles) ?? "? mi"
        if let p = offer.payout, let m = offer.miles, m > 0 {
            let rate = Fmt.rate(p / m, unit: "mi", thresholds: [settings.minimumPayoutPerMile])
            return "\(payout) | \(miles) | \(rate)"
        }
        return "\(payout) | \(miles)"
    }

    public static func body(for analysis: OfferAnalysis, settings: DecisionSettings) -> String {
        var lines = [keyLine(for: analysis.offer, settings: settings)]
        guard let metrics = analysis.metrics, let verdict = analysis.verdict else {
            lines.append(analysis.primaryReason)
            return lines.joined(separator: "\n")
        }
        let gross = Fmt.rate(metrics.grossHourly, unit: "hr", thresholds: [settings.minimumGrossHourly])
        switch verdict {
        case .accept:
            lines.append("\(gross) estimated gross")
            lines.append("\(Fmt.money(metrics.netProfit)) estimated net profit")
            // Add the most important caution, if any (the metrics above already explain the accept).
            if let caution = analysis.reasons.first(where: { $0.kind == .caution || $0.kind == .negative }) {
                lines.append(caution.message)
            }
        case .consider:
            lines.append(analysis.primaryReason)
            lines.append("\(gross) est. gross · \(Fmt.money(metrics.netProfit)) est. net")
        case .decline:
            lines.append(analysis.primaryReason)
        }
        if analysis.confidence.level != .high && verdict != .decline {
            lines.append("\(analysis.confidence.level.title) confidence")
        }
        return lines.joined(separator: "\n")
    }

    /// One line for the Shortcut's returned value and the history list.
    public static func shortSummary(for analysis: OfferAnalysis, settings: DecisionSettings) -> String {
        var text = analysis.headline + ": " + keyLine(for: analysis.offer, settings: settings)
        if let metrics = analysis.metrics, analysis.verdict != nil {
            text += " | ~" + Fmt.rate(metrics.grossHourly, unit: "hr", thresholds: [settings.minimumGrossHourly])
        }
        if !analysis.primaryReason.isEmpty && analysis.verdict != .accept {
            text += " — " + analysis.primaryReason
        }
        return text
    }

    /// Words for Siri to speak. Avoids symbols and keeps it short for driving.
    public static func spokenSummary(for analysis: OfferAnalysis, settings: DecisionSettings) -> String {
        guard let metrics = analysis.metrics, let rec = analysis.recommendation else {
            return "Please verify the offer. " + analysis.primaryReason.replacingOccurrences(of: " Tap to verify.", with: "")
        }
        let perMile = Fmt.displayRate(metrics.advertisedPayoutPerMile, thresholds: [settings.minimumPayoutPerMile])
        let perMileText = Fmt.money(perMile).replacingOccurrences(of: "$", with: "") + " dollars per mile"
        let hourly = Fmt.wholeMoney(metrics.grossHourly).replacingOccurrences(of: "$", with: "")
        var text = "\(rec.verdict.label.capitalized). \(rec.titleOverride ?? rec.tier.title). \(perMileText), about \(hourly) dollars an hour."
        if rec.verdict != .accept, let reason = analysis.reasons.first {
            text += " " + reason.message
        }
        return text
    }

    public static func decide(
        analysis: OfferAnalysis,
        isDuplicate: Bool,
        authorization: NotificationAuthorization,
        preferences: NotificationPreferences,
        settings: DecisionSettings
    ) -> NotificationDecision {
        if isDuplicate { return .suppressedDuplicate }
        if !preferences.enabled { return .disabledByUser }
        let wanted: Bool
        switch analysis.verdict {
        case .accept?: wanted = preferences.notifyOnAccept
        case .consider?: wanted = preferences.notifyOnConsider
        case .decline?: wanted = preferences.notifyOnDecline
        case nil: wanted = preferences.notifyOnVerification
        }
        if !wanted { return .filteredByPreference }
        switch authorization {
        case .denied: return .permissionDenied
        case .notDetermined: return .permissionNotDetermined
        case .authorized, .provisional, .ephemeral:
            return .deliver(payload(for: analysis, settings: settings, preferences: preferences))
        }
    }
}
