import DashProfitCore
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Must be set before launch finishes so a tap that launched the app is delivered.
        UNUserNotificationCenter.current().delegate = self
        NotificationService.shared.registerCategories()
        Theme.applyGlobalAppearance()
        // Automatic trips are a Pro feature. Uses the cached entitlement, so it also works
        // in a background launch without a network connection.
        MileageTracker.shared.autoDetectEntitled = { StoreService.shared.allows(.advancedMileage) }
        // Also runs when iOS relaunches DashProfit in the background for a location event.
        MileageTracker.shared.restoreOnLaunch()
        // Listen for renewals, refunds and purchases from other devices from launch on.
        StoreService.shared.start()
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) {
        MileageTracker.shared.prepareForTermination()
    }

    /// Show DashProfit notifications even while the app is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    /// Notification tap or quick action ("I Accepted It", "I Declined It", "Verify Details").
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let id = (info[NotificationIDs.analysisIDKey] as? String).flatMap(UUID.init(uuidString:))
        let route = (info[ProfitNotifications.routeKey] as? String).flatMap(ProfitNotifications.Route.init(rawValue:))
        let action = response.actionIdentifier
        Task { @MainActor in
            if let route {
                AppModel.shared.open(route: route)
            } else {
                AppModel.shared.handleNotificationResponse(actionIdentifier: action, analysisID: id)
            }
            completionHandler()
        }
    }
}
