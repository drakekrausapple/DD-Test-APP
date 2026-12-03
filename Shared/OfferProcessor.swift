import DashProfitCore
import Foundation

/// What happened to one analyzed offer after the engine ran.
struct ProcessingOutcome {
    var analysis: OfferAnalysis
    var parse: OfferParseResult?
    var recognizedLines: [OCRLine]
    var timings: PipelineTimings
    /// The earlier identical offer, when this one is a duplicate.
    var duplicateOf: DuplicateDetector.Entry?
    var notification: NotificationDecision

    var isDuplicate: Bool { duplicateOf != nil }

    /// Recognized text in reading order (top to bottom, left to right), for the
    /// verification screen.
    var recognizedText: String? {
        guard !recognizedLines.isEmpty else { return nil }
        return OfferProcessor.readingOrderText(recognizedLines)
    }

    /// Text returned to Shortcuts and shown in-app. Says when the notification could
    /// not be shown so the driver is never left without a result.
    func summaryText(settings: DecisionSettings) -> String {
        var text = NotificationComposer.shortSummary(for: analysis, settings: settings)
        if isDuplicate {
            text = "Already analyzed: " + text
        }
        if notification.needsFallback {
            text += "\n(" + notification.explanation + ")"
        }
        return text
    }
}

/// Shared post-processing used by the app, App Intents and the Live Scan extension:
/// duplicate detection, the cross-process "latest result", and notifications.
enum OfferProcessor {
    /// Only screen captures are de-duplicated: typing the same numbers twice by hand is
    /// a deliberate re-check. Completely unreadable screens are not de-duplicated either,
    /// because they all share the same empty fingerprint.
    static func shouldDeduplicate(_ offer: Offer) -> Bool {
        offer.source.isOCR && (offer.payout != nil || offer.miles != nil)
    }

    static func readingOrderText(_ lines: [OCRLine]) -> String {
        lines
            .sorted { abs($0.box.y - $1.box.y) < 0.006 ? $0.box.x < $1.box.x : $0.box.y < $1.box.y }
            .map(\.text)
            .joined(separator: "\n")
    }

    static func finish(
        _ result: PipelineResult,
        sendNotification: Bool = true,
        store: SharedStore = .shared,
        notifications: NotificationService = .shared
    ) async -> ProcessingOutcome {
        let settings = store.loadSettings()
        let preferences = store.loadPreferences()
        let analysis = result.analysis

        var duplicate: DuplicateDetector.Entry?
        if shouldDeduplicate(analysis.offer) {
            duplicate = store.checkAndRegisterDuplicate(
                fingerprint: analysis.fingerprint, analysisID: analysis.id,
                window: settings.duplicateWindowSeconds, now: analysis.evaluatedAt
            )
        }

        let decision: NotificationDecision
        if sendNotification {
            decision = await notifications.notify(
                analysis: analysis, isDuplicate: duplicate != nil,
                settings: settings, preferences: preferences
            )
        } else {
            decision = duplicate != nil ? .suppressedDuplicate : .filteredByPreference
        }

        if duplicate == nil {
            store.saveLatest(analysis)
        }
        return ProcessingOutcome(
            analysis: analysis, parse: result.parse, recognizedLines: result.recognizedLines, timings: result.timings,
            duplicateOf: duplicate, notification: decision
        )
    }
}
