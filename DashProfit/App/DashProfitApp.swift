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
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await model.refresh() }
            }
        }
    }
}
