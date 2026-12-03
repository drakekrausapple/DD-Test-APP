import DashProfitCore
import SwiftUI

struct OfferDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var recordID: UUID

    @State private var showLogDelivery = false
    @State private var showRecognizedText = false
    @State private var confirmDelete = false

    var body: some View {
        if let record = model.repository.offer(id: recordID), let analysis = record.analysis {
            ScrollView {
                VStack(spacing: 14) {
                    AnalysisDetailContent(analysis: analysis, settings: model.settings)
                    DecisionButtons(analysisID: recordID)
                    actions(record: record, analysis: analysis)
                    if let delivery = model.repository.delivery(forOffer: recordID) {
                        DetailSection(title: "Logged delivery") {
                            ValueRow(title: "Actual pay", value: Fmt.money(delivery.actualPay))
                            ValueRow(title: "Actual time", value: Fmt.minutes(delivery.actualMinutes))
                            if let miles = delivery.actualMiles {
                                ValueRow(title: "Actual miles", value: Fmt.miles(miles))
                            }
                            if delivery.actualMinutes > 0 {
                                ValueRow(title: "Actual $ / hour", value: Fmt.rate(delivery.actualPay * 60 / delivery.actualMinutes, unit: "hr"))
                            }
                        }
                    }
                    if !analysis.offer.merchants.isEmpty {
                        restaurantSection(analysis.offer.merchants)
                    }
                    if let file = record.screenshotFileName,
                       let image = UIImage(contentsOfFile: model.repository.screenshots.url(for: file).path) {
                        DetailSection(title: "Screenshot") {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    if let text = record.recognizedText, !text.isEmpty {
                        DetailSection(title: "Recognized text") {
                            DisclosureGroup("Show text read from the screenshot", isExpanded: $showRecognizedText) {
                                Text(text)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Delete Offer", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(record.date.shortDateTime)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showLogDelivery) {
                LogDeliveryView(
                    offerID: recordID,
                    merchants: analysis.offer.merchants,
                    suggestedPay: analysis.offer.payout,
                    suggestedMiles: analysis.metrics?.advertisedMiles ?? analysis.offer.miles,
                    suggestedMinutes: analysis.metrics.map { DecimalMath.round($0.totalMinutes, scale: 0) }
                )
            }
            .confirmationDialog("Delete this offer?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    model.repository.delete(record)
                    dismiss()
                }
            }
        } else {
            ContentUnavailableView("Offer Not Found", systemImage: "questionmark.folder", description: Text("It may have been deleted."))
        }
    }

    private func actions(record: OfferRecord, analysis: OfferAnalysis) -> some View {
        DetailSection(title: "Actions") {
            Button {
                model.beginVerification(recordID: recordID)
            } label: {
                Label(analysis.needsVerification ? "Verify Offer Details" : "Correct Values and Re-analyze", systemImage: "pencil")
            }
            if !analysis.needsVerification {
                Button {
                    if model.recheck(recordID: recordID) != nil {
                        model.banner = Banner(style: .info, message: "Re-checked with your current settings and restaurant history.")
                    }
                } label: {
                    Label("Re-check With Current Settings", systemImage: "arrow.clockwise")
                }
                Button {
                    showLogDelivery = true
                } label: {
                    Label("Log Completed Delivery", systemImage: "checkmark.seal")
                }
            }
        }
    }

    private func restaurantSection(_ merchants: [String]) -> some View {
        DetailSection(title: "Restaurants") {
            ForEach(merchants, id: \.self) { name in
                let insight = model.knowledge.insight(for: name)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.subheadline.weight(.semibold))
                        if let insight, let median = insight.medianWait {
                            Text("Median wait \(Fmt.minutes(median)) · \(insight.sampleCount) visits")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("No wait history yet")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Menu {
                        ForEach(RestaurantRating.allCases, id: \.self) { rating in
                            Button(rating.title) { model.setRating(rating, for: name) }
                        }
                    } label: {
                        Text(insight?.rating.title ?? RestaurantRating.unrated.title)
                            .font(.caption.weight(.semibold))
                    }
                }
            }
        }
    }
}
