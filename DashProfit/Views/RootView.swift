import DashProfitCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            DashboardView()
                .tabItem { Label("Dashboard", systemImage: "gauge.with.dots.needle.67percent") }
                .tag(AppTab.dashboard)
            ActivityView()
                .tabItem { Label("Activity", systemImage: "list.bullet.rectangle") }
                .tag(AppTab.activity)
            MileageView()
                .tabItem { Label("Mileage", systemImage: "car") }
                .tag(AppTab.mileage)
            StatisticsView()
                .tabItem { Label("Insights", systemImage: "chart.bar.xaxis") }
                .tag(AppTab.insights)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .tint(Theme.purple)
        .preferredColorScheme(model.options.appearance.colorScheme)
        .overlay(alignment: .top) {
            if let banner = model.banner {
                BannerView(banner: banner) { model.banner = nil }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: banner.id) {
                        try? await Task.sleep(nanoseconds: 6_000_000_000)
                        if model.banner?.id == banner.id { model.banner = nil }
                    }
            }
        }
        .animation(.snappy, value: model.banner)
        .sheet(item: $model.presentedResult) { analysis in
            ResultSheet(analysisID: analysis.id, initial: analysis)
        }
        .sheet(item: $model.verification) { request in
            VerificationView(request: request)
        }
        .onChange(of: model.settings) { _, _ in model.settingsDidChange() }
        .onChange(of: model.preferences) { _, _ in model.preferencesDidChange() }
        .onChange(of: model.options) { _, _ in model.optionsDidChange() }
        .onChange(of: model.profitSettings) { _, _ in model.profitSettingsDidChange() }
    }
}

/// Result of an analysis started inside the app.
struct ResultSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var analysisID: UUID
    var initial: OfferAnalysis

    var body: some View {
        NavigationStack {
            ScrollView {
                AnalysisDetailContent(analysis: initial, settings: model.settings)
                    .padding()
                if model.repository.offer(id: analysisID) != nil {
                    DecisionButtons(analysisID: analysisID)
                        .padding(.horizontal)
                        .padding(.bottom)
                }
            }
            .dpScreenBackground()
            .navigationTitle("Offer Analysis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

/// "I accepted / I declined" — records the driver's own decision for statistics.
struct DecisionButtons: View {
    @Environment(AppModel.self) private var model
    var analysisID: UUID

    var body: some View {
        let current = model.repository.offer(id: analysisID)?.userDecision
        VStack(alignment: .leading, spacing: 6) {
            Text("What did you do in the Dasher app?")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                decisionButton(.accepted, current: current)
                decisionButton(.declined, current: current)
            }
        }
    }

    private func decisionButton(_ decision: UserDecision, current: UserDecision?) -> some View {
        Button {
            model.setDecision(current == decision ? nil : decision, for: analysisID)
            Haptics.tap()
        } label: {
            Label(decision == .accepted ? "I Accepted" : "I Declined", systemImage: current == decision ? "checkmark.circle.fill" : "circle")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(DPOutlineButtonStyle(selected: current == decision))
    }
}
