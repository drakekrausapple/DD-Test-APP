import DashProfitCore
import SwiftUI

/// Quick manual entry. The result is shown in the same sheet.
struct ManualEntryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft = OfferDraft(source: .manual)
    @State private var result: OfferAnalysis?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            DPForm {
                OfferFormSections(draft: $draft, areas: model.settings.returnTrip.areas)
                Section {
                    Button {
                        Task { await analyze() }
                    } label: {
                        Label("Analyze Offer", systemImage: "bolt.fill")
                            .frame(maxWidth: .infinity)
                            .font(.headline)
                    }
                    .disabled(draft.validationMessage != nil)
                    .dpPrimaryRow(enabled: draft.validationMessage == nil)
                } footer: {
                    if let message = draft.validationMessage {
                        Text(message)
                    }
                }
            }
            .navigationTitle("Enter Offer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .navigationDestination(item: $result) { analysis in
                ScrollView {
                    AnalysisDetailContent(analysis: analysis, settings: model.settings)
                        .padding()
                    DecisionButtons(analysisID: analysis.id)
                        .padding([.horizontal, .bottom])
                }
                .dpScreenBackground()
                .navigationTitle("Result")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
    }

    private func analyze() async {
        guard draft.validationMessage == nil else { return }
        let outcome = await model.processOffer(draft.makeOffer())
        if model.preferences.inAppHaptics { Haptics.play(for: outcome.analysis) }
        result = outcome.analysis
    }
}
