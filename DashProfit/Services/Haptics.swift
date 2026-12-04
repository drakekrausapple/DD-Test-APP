import DashProfitCore
import UIKit

enum Haptics {
    @MainActor
    static func play(for analysis: OfferAnalysis) {
        let generator = UINotificationFeedbackGenerator()
        switch analysis.verdict {
        case .accept?: generator.notificationOccurred(.success)
        case .consider?: generator.notificationOccurred(.warning)
        case .decline?: generator.notificationOccurred(.error)
        case nil: generator.notificationOccurred(.warning)
        }
    }

    @MainActor
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @MainActor
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
