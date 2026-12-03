import AppIntents
import DashProfitCore
import Foundation

/// Hands-free check: "Hey Siri, check an offer in DashProfit" → Siri asks for the payout
/// and miles and speaks the recommendation. Nothing is read from the screen.
struct CheckOfferIntent: AppIntent {
    static var title: LocalizedStringResource = "Check Offer"
    static var description = IntentDescription(
        "Evaluates an offer from its payout, miles and (optionally) minutes, and speaks the recommendation. Advisory only.",
        categoryName: "Offers"
    )
    static var openAppWhenRun = false

    @Parameter(title: "Payout", description: "Guaranteed payout in dollars", requestValueDialog: "What's the payout?")
    var payout: Double

    @Parameter(title: "Miles", description: "Total miles shown on the offer", requestValueDialog: "How many miles?")
    var miles: Double

    @Parameter(title: "Minutes", description: "Optional: the offer's estimated minutes")
    var minutes: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Check a \(\.$payout) offer for \(\.$miles) miles") {
            \.$minutes
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard payout > 0, payout <= 1000, let payoutValue = DecimalMath.fromDouble(payout, scale: 2) else {
            throw $payout.needsValueError("Please say a payout between $0.01 and $1,000.")
        }
        guard miles > 0, miles <= 200, let milesValue = DecimalMath.fromDouble(miles, scale: 2) else {
            throw $miles.needsValueError("Please say the number of miles.")
        }
        let shownMinutes: Decimal? = minutes.flatMap { $0 > 0 && $0 <= 300 ? Decimal($0) : nil }
        let offer = Offer(payout: payoutValue, miles: milesValue, displayedMinutes: shownMinutes, source: .siri)
        let model = AppModel.shared
        let outcome = await model.processOffer(offer)
        let spoken = NotificationComposer.spokenSummary(for: outcome.analysis, settings: model.settings)
        return .result(value: outcome.summaryText(settings: model.settings), dialog: "\(spoken)")
    }
}

/// "What was my last offer in DashProfit?"
struct LastOfferIntent: AppIntent {
    static var title: LocalizedStringResource = "Last Offer Result"
    static var description = IntentDescription("Tells you DashProfit's most recent recommendation.", categoryName: "Offers")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let model = AppModel.shared
        model.importInbox()
        guard let latest = model.store.loadLatest() else {
            return .result(value: "No offers analyzed yet.", dialog: "DashProfit hasn't analyzed any offers yet.")
        }
        let summary = NotificationComposer.shortSummary(for: latest, settings: model.settings)
        let spoken = NotificationComposer.spokenSummary(for: latest, settings: model.settings)
        return .result(value: summary, dialog: "\(spoken)")
    }
}

struct DashProfitShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CheckOfferIntent(),
            phrases: [
                "Check an offer in \(.applicationName)",
                "Check a delivery offer with \(.applicationName)",
                "\(.applicationName) check offer",
            ],
            shortTitle: "Check Offer",
            systemImageName: "dollarsign.circle"
        )
        AppShortcut(
            intent: LastOfferIntent(),
            phrases: [
                "What was my last offer in \(.applicationName)",
                "Last offer in \(.applicationName)",
            ],
            shortTitle: "Last Offer",
            systemImageName: "clock.arrow.circlepath"
        )
    }
}
