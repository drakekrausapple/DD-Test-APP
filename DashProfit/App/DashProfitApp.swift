import SwiftData
import SwiftUI

@main
struct DashProfitApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.shared
    @State private var store = StoreService.shared
    @State private var ads = AdService.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(store)
                .environment(ads)
                .modelContainer(Persistence.container)
                .task {
                    model.performMaintenance()
                    LiveScanSignal.startObserving()
                    await model.refresh()
                    // Results arrive as notifications while the Dasher app is open, so ask on
                    // first launch instead of waiting for the Dashboard button.
                    let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
                    if model.notificationAuthorization == .notDetermined && !isTesting {
                        await model.requestNotificationPermission()
                    }
                }
                .onChange(of: store.isPro) { _, _ in
                    // Automatic trips are a Pro feature; start or stop drive detection to match.
                    MileageTracker.shared.refreshAccess()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await model.refresh()
                    await store.refreshEntitlements()
                }
            }
        }
    }
}
