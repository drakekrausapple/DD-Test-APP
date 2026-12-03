import DashProfitCore
import Foundation

// Developer tool for checking the engine without an iPhone.
//
//   swift run dashprofit-cli samples            # every sample offer with its result
//   swift run dashprofit-cli markdown           # the sample table used in docs/SAMPLE_OFFERS.md
//   swift run dashprofit-cli evaluate 9.50 4.0 [minutes]
//   swift run dashprofit-cli screens            # parse the synthetic OCR screens

let arguments = Array(CommandLine.arguments.dropFirst())
let settings = SampleOffers.settings()

func describe(_ analysis: OfferAnalysis) -> String {
    var lines = [analysis.headline]
    lines.append(NotificationComposer.body(for: analysis, settings: settings))
    if let score = analysis.score {
        let suffix = analysis.scoreApplies ? "" : " (not used: hard requirement failed)"
        lines.append("Score \(score.score) ± \(analysis.confidence.scoreUncertainty), confidence \(analysis.confidence.level.title) (\(Fmt.percent(analysis.confidence.value)))\(suffix)")
        for component in score.components {
            let points = component.points.map { String(Int($0.rounded())) } ?? "n/a"
            lines.append("  - \(component.kind.title): \(points) × \(Fmt.percent(component.appliedWeight)) — \(component.note)")
        }
        for adjustment in score.adjustments {
            lines.append("  - Adjustment \(Int(adjustment.points)): \(adjustment.reason)")
        }
    }
    if let m = analysis.metrics {
        lines.append("Known: \(Fmt.money(m.payout)) | \(Fmt.miles(m.advertisedMiles)) | \(Fmt.rate(m.advertisedPayoutPerMile, unit: "mi", thresholds: [settings.minimumPayoutPerMile]))")
        let repo = m.reposition.miles.map(Fmt.miles) ?? "unknown"
        lines.append("Estimated: return \(repo), effective \(Fmt.miles(m.effectiveMiles)) @ \(Fmt.rate(m.effectivePayoutPerMile, unit: "mi")), costs \(Fmt.money(m.vehicleCost)), net \(Fmt.money(m.netProfit)), \(Fmt.minutes(m.totalMinutes)), \(Fmt.rate(m.grossHourly, unit: "hr")) gross / \(Fmt.rate(m.netHourly, unit: "hr")) net")
    }
    lines.append("Reasons: " + analysis.reasons.prefix(4).map(\.message).joined(separator: " | "))
    return lines.joined(separator: "\n")
}

switch arguments.first ?? "samples" {
case "samples":
    var mismatches = 0
    for sample in SampleOffers.all {
        let analysis = OfferEvaluator.evaluate(sample.offer, settings: settings)
        let expected = sample.expectedVerdict?.label ?? "VERIFY"
        let actual = analysis.verdict?.label ?? "VERIFY"
        print("== \(sample.title) [\(sample.id)] expected \(expected), got \(actual)\(expected == actual ? "" : "  <-- MISMATCH")")
        print(describe(analysis))
        print("")
        if expected != actual { mismatches += 1 }
    }
    if mismatches > 0 {
        print("\(mismatches) sample(s) did not produce the expected verdict.")
        exit(1)
    }
case "markdown":
    print("| Sample | Payout | Miles | Shown time | Recommendation | Score | Main reason |")
    print("|---|---|---|---|---|---|---|")
    for sample in SampleOffers.all {
        let analysis = OfferEvaluator.evaluate(sample.offer, settings: settings)
        let payout = sample.offer.payout.map(Fmt.money) ?? "?"
        let miles = sample.offer.miles.map(Fmt.miles) ?? "?"
        let time = sample.offer.displayedMinutes.map(Fmt.minutes) ?? "—"
        let score = analysis.score.map { analysis.scoreApplies ? "\($0.score)" : "— (failed requirement)" } ?? "—"
        print("| \(sample.title) | \(payout) | \(miles) | \(time) | **\(analysis.headline)** | \(score) | \(analysis.primaryReason) |")
    }
case "evaluate":
    guard arguments.count >= 3, let payout = DecimalMath.parse(arguments[1]), let miles = DecimalMath.parse(arguments[2]) else {
        print("usage: dashprofit-cli evaluate <payout> <miles> [minutes]")
        exit(2)
    }
    let minutes = arguments.count >= 4 ? DecimalMath.parse(arguments[3]) : nil
    let analysis = OfferEvaluator.evaluate(Offer(payout: payout, miles: miles, displayedMinutes: minutes), settings: settings)
    print(describe(analysis))
case "screens":
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    for screen in SampleScreens.all {
        let parser = OfferTextParser(referenceDate: screen.referenceDate(calendar: calendar), calendar: calendar)
        let result = parser.parse(screen.lines)
        let o = result.offer
        print("== \(screen.title): payout \(o.payout.map(Fmt.money) ?? "nil") (\(Fmt.percent(o.fieldConfidence[.payout]))), miles \(o.miles.map(Fmt.miles) ?? "nil") (\(Fmt.percent(o.fieldConfidence[.miles]))), minutes \(o.displayedMinutes.map { "\($0)" } ?? "nil"), merchants \(o.merchants), pickups \(o.pickupCount), dropoffs \(o.dropoffCount), shopping \(o.isShopping) items \(o.shoppingItemCount.map(String.init) ?? "nil"), addOn \(o.isAddOn), destination \(o.destinationText ?? "nil"), offer \(result.looksLikeOffer), strong \(result.hasStrongEvidence)")
        if !result.notes.isEmpty { print("   notes: \(result.notes)") }
    }
default:
    print("usage: dashprofit-cli [samples|markdown|evaluate <payout> <miles> [minutes]|screens]")
}
