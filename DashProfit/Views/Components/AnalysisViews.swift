import DashProfitCore
import SwiftUI

/// Compact result card: verdict, key numbers and the top reasons.
struct AnalysisCard: View {
    var analysis: OfferAnalysis
    var settings: DecisionSettings
    var maxReasons = 3

    private var color: Color { Theme.color(for: analysis.verdict) }

    private var title: String {
        if let rec = analysis.recommendation { return rec.titleOverride ?? rec.tier.title }
        return "Check Offer Details"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VerdictBadge(verdict: analysis.verdict)
                Spacer()
                if let score = analysis.score, analysis.scoreApplies {
                    Text("Score \(score.score)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    if analysis.confidence.scoreUncertainty > 0 {
                        Text("± \(analysis.confidence.scoreUncertainty)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Text(title)
                .font(.title2.weight(.bold))
                .foregroundStyle(color)
            Text(NotificationComposer.keyLine(for: analysis.offer, settings: settings))
                .font(.headline.monospacedDigit())

            if let metrics = analysis.metrics {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    MetricTile(
                        title: "Est. gross / hour",
                        value: Fmt.rate(metrics.grossHourly, unit: "hr", thresholds: [settings.minimumGrossHourly])
                    )
                    MetricTile(
                        title: "Est. net profit",
                        value: Fmt.money(metrics.netProfit),
                        caption: "after \(Fmt.money(metrics.vehicleCost)) vehicle cost",
                        tint: metrics.netProfit > 0 ? .primary : Theme.decline
                    )
                    MetricTile(
                        title: "Effective $ / mile",
                        value: Fmt.rate(metrics.effectivePayoutPerMile, unit: "mi", thresholds: [settings.minimumPayoutPerMile]),
                        caption: metrics.reposition.miles.map { "incl. \(Fmt.miles($0)) return" } ?? "return not estimated"
                    )
                    MetricTile(
                        title: "Est. time",
                        value: Fmt.minutes(metrics.totalMinutes),
                        caption: metrics.time.usedOfferTime ? "from the offer + extras" : "estimated"
                    )
                }
            }

            if case .needsVerification(_, let message) = analysis.outcome {
                Label(message, systemImage: "questionmark.circle")
                    .font(.subheadline)
            }

            ForEach(Array(analysis.reasons.prefix(maxReasons).enumerated()), id: \.offset) { _, reason in
                ReasonRow(reason: reason)
            }

            Text("\(analysis.confidence.level.title) confidence · \(analysis.offer.source.displayName) · \(analysis.evaluatedAt.shortTime)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16)
                .fill(color)
                .frame(width: 6)
        }
    }
}

struct ReasonRow: View {
    var reason: Reason

    var body: some View {
        Label {
            Text(reason.message).font(.subheadline)
        } icon: {
            Image(systemName: Theme.symbol(for: reason.kind))
                .foregroundStyle(Theme.color(for: reason.kind))
        }
    }
}

struct DetailSection<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct ValueRow: View {
    var title: String
    var value: String
    var note: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(value)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

/// The full explanation of an analysis: inputs, money, time, score and confidence.
struct AnalysisDetailContent: View {
    var analysis: OfferAnalysis
    var settings: DecisionSettings

    var body: some View {
        VStack(spacing: 14) {
            AnalysisCard(analysis: analysis, settings: settings, maxReasons: 0)
            if !analysis.reasons.isEmpty {
                DetailSection(title: "Why") {
                    ForEach(Array(analysis.reasons.enumerated()), id: \.offset) { _, reason in
                        ReasonRow(reason: reason)
                    }
                }
            }
            offerSection
            if let metrics = analysis.metrics {
                moneySection(metrics)
                timeSection(metrics)
            }
            if let score = analysis.score {
                scoreSection(score)
            }
            confidenceSection
            Text("Estimates only. DashProfit uses the guaranteed payout shown on the offer and never assumes extra tips. It does not accept or decline offers for you.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var offerSection: some View {
        let offer = analysis.offer
        let low = lowConfidenceFields
        return DetailSection(title: "Offer") {
            ValueRow(title: "Payout", value: offer.payout.map(Fmt.money) ?? "Not read", note: low.contains(.payout) ? "Low reading confidence" : nil)
            ValueRow(title: "Miles", value: offer.miles.map(Fmt.miles) ?? "Not read", note: low.contains(.miles) ? "Low reading confidence" : nil)
            if let payout = offer.payout, let miles = offer.miles, miles > 0 {
                ValueRow(title: "Advertised $ / mile", value: Fmt.rate(payout / miles, unit: "mi", thresholds: [settings.minimumPayoutPerMile]))
            }
            ValueRow(title: offer.effectivePickupCount > 1 ? "Restaurants" : "Restaurant", value: offer.merchants.isEmpty ? "Unknown" : offer.merchants.joined(separator: ", "))
            ValueRow(title: "Pickups / drop-offs", value: "\(offer.effectivePickupCount) / \(offer.effectiveDropoffCount)")
            if let minutes = offer.displayedMinutes {
                ValueRow(title: "Offer's time estimate", value: Fmt.minutes(minutes))
            }
            if offer.isShopping {
                ValueRow(title: "Shopping order", value: offer.shoppingItemCount.map { "\($0) items" } ?? "Item count unknown")
            }
            if offer.isAddOn {
                ValueRow(title: "Add-on", value: "Yes")
            }
            ValueRow(title: "Destination", value: offer.destinationText ?? "Unknown")
            ValueRow(title: "Source", value: offer.source.displayName)
        }
    }

    private func moneySection(_ m: OfferMetrics) -> some View {
        DetailSection(title: "Profitability (estimated)") {
            ValueRow(title: "Advertised miles", value: Fmt.miles(m.advertisedMiles))
            ValueRow(title: "Return / repositioning", value: m.reposition.miles.map(Fmt.miles) ?? "Unknown", note: m.reposition.description)
            ValueRow(title: "Effective miles", value: Fmt.miles(m.effectiveMiles))
            ValueRow(title: "Effective $ / mile", value: Fmt.rate(m.effectivePayoutPerMile, unit: "mi", thresholds: [settings.minimumPayoutPerMile]))
            ValueRow(title: "Vehicle cost", value: Fmt.money(m.vehicleCost), note: "\(Fmt.money(settings.vehicleCostPerMile))/mi × effective miles")
            ValueRow(title: "Net profit", value: Fmt.money(m.netProfit))
            ValueRow(title: "Gross / hour", value: Fmt.rate(m.grossHourly, unit: "hr", thresholds: [settings.minimumGrossHourly]))
            ValueRow(title: "Net / hour", value: Fmt.rate(m.netHourly, unit: "hr"))
            ValueRow(title: "Expected wait per pickup", value: Fmt.minutes(m.expectedWaitPerPickup))
        }
    }

    private func timeSection(_ m: OfferMetrics) -> some View {
        DetailSection(title: "Time estimate") {
            ForEach(Array(m.time.components.enumerated()), id: \.offset) { _, component in
                ValueRow(title: component.kind.title, value: Fmt.minutes(component.minutes), note: component.fromOffer ? "From the offer" : nil)
            }
            Divider()
            ValueRow(title: "Total", value: Fmt.minutes(m.totalMinutes), note: "Reliability: \(m.time.reliability.rawValue)")
        }
    }

    private func scoreSection(_ score: ScoreBreakdown) -> some View {
        DetailSection(title: "Score") {
            if !analysis.scoreApplies {
                Text("A hard requirement failed, so the score did not decide this recommendation.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(score.components, id: \.kind) { component in
                ValueRow(
                    title: component.kind.title,
                    value: component.points.map { "\(Int($0.rounded())) / 100" } ?? "Not scored",
                    note: "Weight \(Int(component.appliedWeight.rounded()))% · \(component.note)"
                )
            }
            ForEach(Array(score.adjustments.enumerated()), id: \.offset) { _, adjustment in
                ValueRow(title: adjustment.reason, value: String(format: "%+.0f", adjustment.points))
            }
            if score.redistributedWeight > 0 {
                Text("\(Int(score.redistributedWeight.rounded()))% of the weight was moved to known factors because some information was missing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            ValueRow(title: "Total", value: "\(score.score)", note: "ACCEPT ≥ \(settings.thresholds.sanitized.good), CONSIDER ≥ \(settings.thresholds.sanitized.consider)")
            if !analysis.failedRequirements.isEmpty {
                ValueRow(title: "Failed requirements", value: "\(analysis.failedRequirements.count)")
            }
            if !analysis.appliedCaps.isEmpty {
                ValueRow(title: "ACCEPT limited by", value: analysis.appliedCaps.map(capTitle).joined(separator: ", "))
            }
        }
    }

    private var confidenceSection: some View {
        DetailSection(title: "Confidence") {
            ValueRow(title: "Level", value: "\(analysis.confidence.level.title) (\(Fmt.percent(analysis.confidence.value)))")
            ForEach(Array(analysis.confidence.factors.enumerated()), id: \.offset) { _, factor in
                Label(factor, systemImage: "minus.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var lowConfidenceFields: Set<OfferField> {
        Set(analysis.offer.fieldConfidence.values.filter { $0.value < 0.8 }.map(\.key))
    }

    private func capTitle(_ cap: AcceptCap) -> String {
        switch cap {
        case .effectivePayoutPerMileBelowMinimum: return "effective $/mi"
        case .hourlyBelowMinimum: return "hourly"
        case .lowConfidence: return "low confidence"
        }
    }
}
