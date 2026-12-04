import DashProfitCore
import Foundation
import UserNotifications

/// Goal and weekly-report notifications. They use their own thread and identifiers, so
/// they never replace or group with offer results.
enum ProfitNotifications {
    static let routeKey = "dashprofit.route"
    static let goalsThread = "dashprofit.goals"
    static let weeklyIdentifier = "dashprofit.weeklyReport"

    enum Route: String {
        case dashboard, weeklySummary
    }

    private static var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    static func deliverGoal(_ milestone: MilestoneLedger.Milestone, periodKey: String) {
        let content = UNMutableNotificationContent()
        content.title = milestone.kind.isLimit ? "Daily limit reached" : "Goal reached"
        content.body = milestone.message
        content.threadIdentifier = goalsThread
        content.sound = nil
        content.interruptionLevel = .passive
        content.userInfo = [routeKey: Route.dashboard.rawValue]
        let request = UNNotificationRequest(identifier: "goal-\(milestone.kind.rawValue)-\(periodKey)", content: content, trigger: nil)
        center.add(request) { error in
            if let error { Log.goals.error("Goal notification failed: \(error.localizedDescription, privacy: .public)") }
        }
    }

    /// A reminder every Monday at 9 AM that last week's summary is ready. The text is
    /// generic on purpose: the numbers are computed when the driver opens it.
    static func scheduleWeeklyReport(_ enabled: Bool) {
        center.removePendingNotificationRequests(withIdentifiers: [weeklyIdentifier])
        guard enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Your weekly summary is ready"
        content.body = "See how last week's earnings, miles and estimated net compare with the week before."
        content.threadIdentifier = goalsThread
        content.interruptionLevel = .passive
        content.userInfo = [routeKey: Route.weeklySummary.rawValue]
        var components = DateComponents()
        components.weekday = 2
        components.hour = 9
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        center.add(UNNotificationRequest(identifier: weeklyIdentifier, content: content, trigger: trigger)) { error in
            if let error { Log.goals.error("Weekly report scheduling failed: \(error.localizedDescription, privacy: .public)") }
        }
    }
}
