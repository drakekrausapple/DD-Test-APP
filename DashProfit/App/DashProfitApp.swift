import SwiftData
import SwiftUI

@main
struct DashProfitApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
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
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await model.refresh() }
            }
        }
    }
}
