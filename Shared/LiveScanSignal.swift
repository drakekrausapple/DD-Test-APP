import Foundation

/// A cross-process "new Live Scan result" ping using Darwin notifications (public
/// CoreFoundation API). It carries no data; the app then reads the shared inbox.
enum LiveScanSignal {
    static let name = "com.dashprofit.livescan.inbox" as CFString

    static func post() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(name), nil, nil, true
        )
    }

    #if !DASHPROFIT_EXTENSION
    private static var isObserving = false

    /// App only: import queued Live Scan results as soon as they arrive.
    static func startObserving() {
        guard !isObserving else { return }
        isObserving = true
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), nil,
            { _, _, _, _, _ in
                Task { @MainActor in
                    AppModel.shared.importInbox()
                }
            },
            name, nil, .deliverImmediately
        )
    }
    #endif
}
