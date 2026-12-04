import DashProfitCore
import SwiftUI

/// Shown when OCR could not read essential values confidently. The driver confirms or
/// corrects them; DashProfit never guesses a recommendation from uncertain numbers.
struct VerificationView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var request: VerificationRequest

    @State private var draft: OfferDraft
    @State private var result: OfferAnalysis?
    @State private var showText = false

    init(request: VerificationRequest) {
        self.request = request
        _draft = State(initialValue: OfferDraft(offer: request.analysis.offer))
    }

    private var lowConfidence: Set<OfferField> {
        var fields = Set(request.analysis.offer.fieldConfidence.values.filter { $0.value < 0.8 }.map(\.key))
        if case .needsVerification(let missing, _) = request.analysis.outcome {
            fields.formUnion(missing)
        }
        return fields
    }

    var body: some View {
        NavigationStack {
            DPForm {
                Section {
                    if case .needsVerification(_, let message) = request.analysis.outcome {
                        Label(message, systemImage: "questionmark.circle.fill")
                            .foregroundStyle(Theme.verify)
                    } else {
                        Label("Check the values read from the screenshot.", systemImage: "checkmark.circle")
                    }
                    Text("Fields marked with ⚠︎ were hard to read. Correct them using the offer screen, then analyze.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                OfferFormSections(draft: $draft, areas: model.settings.returnTrip.areas, lowConfidence: lowConfidence)
                if let text = request.recognizedText, !text.isEmpty {
                    Section {
                        DisclosureGroup("Text DashProfit read", isExpanded: $showText) {
                            Text(text)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                }
                Section {
                    Button {
                        result = model.applyVerification(request, offer: draft.makeOffer())
                    } label: {
                        Label("Analyze Verified Offer", systemImage: "bolt.fill")
                            .frame(maxWidth: .infinity)
                            .font(.headline)
                    }
                    .disabled(draft.validationMessage != nil)
                    .dpPrimaryRow(enabled: draft.validationMessage == nil)
                } footer: {
                    if let message = draft.validationMessage { Text(message) }
                }
            }
            .navigationTitle("Verify Offer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { close() }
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
                        Button("Done") { close() }
                    }
                }
            }
        }
        .interactiveDismissDisabled(result == nil && draft != OfferDraft(offer: request.analysis.offer))
    }

    private func close() {
        model.verification = nil
        dismiss()
    }
}
