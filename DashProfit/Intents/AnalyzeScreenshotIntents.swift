import AppIntents
import DashProfitCore
import Foundation
import UniformTypeIdentifiers

enum DashProfitIntentError: LocalizedError, CustomLocalizedStringResourceConvertible {
    case missingImage
    case unreadableImage
    case analysisFailed(String)
    /// The analysis worked but iOS would not show the notification. Shortcuts shows a
    /// thrown error as an alert, so the driver still sees the result instead of nothing.
    case resultWithoutNotification(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .missingImage: return "No screenshot was passed to DashProfit. Put “Take Screenshot” before this action."
        case .unreadableImage: return "DashProfit could not read that image."
        case .analysisFailed(let message): return "DashProfit could not analyze the screenshot: \(message)"
        case .resultWithoutNotification(let result): return "\(result)"
        }
    }

    var errorDescription: String? { String(localized: localizedStringResource) }
}

/// Main Shortcut action: "Take Screenshot" → "Analyze Offer Screenshot".
/// Runs in the background (the DoorDash app stays on screen) and sends a DashProfit
/// notification. Returns the one-line result as text for further Shortcut actions.
struct AnalyzeOfferScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource = "Analyze Offer Screenshot"
    static var description = IntentDescription(
        "Reads a delivery offer screenshot on this iPhone and sends an ACCEPT / CONSIDER / DECLINE recommendation as a notification. Advisory only: it never accepts or declines anything.",
        categoryName: "Offers"
    )
    static var openAppWhenRun = false

    @Parameter(title: "Screenshot", supportedTypeIdentifiers: ["public.image"])
    var screenshot: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Analyze \(\.$screenshot)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let outcome = try await ScreenshotIntentRunner.run(screenshot, source: .shortcut, sendNotification: true)
        let text = outcome.summaryText(settings: AppModel.shared.settings)
        switch outcome.notification {
        case .permissionDenied, .permissionNotDetermined, .deliveryFailed:
            // Never finish silently: without a notification the driver would see nothing.
            throw DashProfitIntentError.resultWithoutNotification(text)
        case .deliver, .suppressedDuplicate, .disabledByUser, .filteredByPreference:
            return .result(value: text)
        }
    }
}

/// Same analysis, but the result is shown by Shortcuts itself (a banner at the top of the
/// screen, or spoken by Siri) instead of a DashProfit notification. Useful when
/// notifications are off or when DashProfit notifications are muted by a Focus.
struct AnalyzeOfferScreenshotShowResultIntent: AppIntent {
    static var title: LocalizedStringResource = "Analyze Offer Screenshot and Show Result"
    static var description = IntentDescription(
        "Reads a delivery offer screenshot on this iPhone and shows the recommendation in Shortcuts instead of sending a notification. Advisory only.",
        categoryName: "Offers"
    )
    static var openAppWhenRun = false

    @Parameter(title: "Screenshot", supportedTypeIdentifiers: ["public.image"])
    var screenshot: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Analyze \(\.$screenshot) and show the result")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let outcome = try await ScreenshotIntentRunner.run(screenshot, source: .shortcut, sendNotification: false)
        let settings = AppModel.shared.settings
        let text = outcome.summaryText(settings: settings)
        let payload = NotificationComposer.payload(
            for: outcome.analysis, settings: settings, preferences: AppModel.shared.preferences
        )
        let display = (outcome.isDuplicate ? "Already analyzed: " : "") + payload.title + "\n" + payload.body
        return .result(value: text, dialog: "\(display)")
    }
}

@MainActor
enum ScreenshotIntentRunner {
    static func run(_ file: IntentFile, source: CaptureSource, sendNotification: Bool) async throws -> ProcessingOutcome {
        let data = file.data
        guard !data.isEmpty else { throw DashProfitIntentError.missingImage }
        do {
            return try await AppModel.shared.processScreenshot(data: data, source: source, sendNotification: sendNotification)
        } catch PipelineError.unreadableImage {
            throw DashProfitIntentError.unreadableImage
        } catch {
            throw DashProfitIntentError.analysisFailed(error.localizedDescription)
        }
    }
}
