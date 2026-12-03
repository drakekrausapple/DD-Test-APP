import DashProfitCore
import Foundation
import UserNotifications

enum NotificationIDs {
    static let analysisIDKey = "analysisID"
    static let actionAccepted = "DASHPROFIT_ACTION_ACCEPTED"
    static let actionDeclined = "DASHPROFIT_ACTION_DECLINED"
    static let actionVerify = "DASHPROFIT_ACTION_VERIFY"
}

/// Thin wrapper around `UNUserNotificationCenter`. What to send (and whether) is decided
/// by `NotificationComposer` in DashProfitCore, which is unit tested on every platform.
final class NotificationService {
    static let shared = NotificationService()

    private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    /// Quick actions on the notification. Recording a decision never accepts or declines
    /// anything in the DoorDash app; it only labels DashProfit's own history.
    func registerCategories() {
        let accepted = UNNotificationAction(identifier: NotificationIDs.actionAccepted, title: "I Accepted It", options: [])
        let declined = UNNotificationAction(identifier: NotificationIDs.actionDeclined, title: "I Declined It", options: [])
        let verify = UNNotificationAction(identifier: NotificationIDs.actionVerify, title: "Verify Details", options: [.foreground])
        let offer = UNNotificationCategory(
            identifier: NotificationPayload.Category.offer.rawValue,
            actions: [accepted, declined], intentIdentifiers: [], options: []
        )
        let verifyCategory = UNNotificationCategory(
            identifier: NotificationPayload.Category.verify.rawValue,
            actions: [verify], intentIdentifiers: [], options: []
        )
        center.setNotificationCategories([offer, verifyCategory])
    }

    func authorization() async -> NotificationAuthorization {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .authorized: return .authorized
        case .provisional: return .provisional
        case .ephemeral: return .ephemeral
        @unknown default: return .denied
        }
    }

    /// Asks for permission (only shows the system prompt the first time).
    @discardableResult
    func requestAuthorization() async -> NotificationAuthorization {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        return await authorization()
    }

    /// Decides and, when allowed, delivers the notification for an analysis.
    func notify(analysis: OfferAnalysis, isDuplicate: Bool, settings: DecisionSettings, preferences: NotificationPreferences) async -> NotificationDecision {
        let authorization = await authorization()
        let decision = NotificationComposer.decide(
            analysis: analysis, isDuplicate: isDuplicate, authorization: authorization,
            preferences: preferences, settings: settings
        )
        guard case .deliver(let payload) = decision else { return decision }
        do {
            try await deliver(payload, keepOnlyLatest: preferences.keepOnlyLatest)
            return decision
        } catch {
            return .deliveryFailed(error.localizedDescription)
        }
    }

    private func deliver(_ payload: NotificationPayload, keepOnlyLatest: Bool) async throws {
        if keepOnlyLatest {
            // Older offers are stale by the time a new one arrives; keep the list short.
            let delivered = await center.deliveredNotifications()
            let old = delivered
                .filter { $0.request.content.threadIdentifier == payload.threadIdentifier }
                .map(\.request.identifier)
            if !old.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: old)
            }
        }
        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.body = payload.body
        content.categoryIdentifier = payload.category.rawValue
        content.threadIdentifier = payload.threadIdentifier
        content.userInfo = [NotificationIDs.analysisIDKey: payload.analysisID.uuidString]
        content.sound = payload.playSound ? .default : nil
        // Time Sensitive only breaks through Focus when the app has that capability and the
        // user allowed it; otherwise iOS delivers it as a normal (active) notification.
        content.interruptionLevel = payload.timeSensitive ? .timeSensitive : .active
        content.relevanceScore = payload.relevance
        let request = UNNotificationRequest(identifier: payload.identifier, content: content, trigger: nil)
        try await center.add(request)
    }

    func removeDelivered(analysisID: UUID) {
        center.removeDeliveredNotifications(withIdentifiers: ["offer-" + analysisID.uuidString])
    }

    func removeAllDelivered() {
        center.removeAllDeliveredNotifications()
    }
}
