import DashProfitCore
import SwiftUI

enum Theme {
    static let accept = Color(red: 0.20, green: 0.78, blue: 0.38)
    static let consider = Color(red: 1.00, green: 0.72, blue: 0.05)
    static let decline = Color(red: 0.96, green: 0.30, blue: 0.26)
    static let verify = Color(red: 0.35, green: 0.62, blue: 1.00)
    static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)

    static func color(for verdict: Verdict?) -> Color {
        switch verdict {
        case .accept?: return accept
        case .consider?: return consider
        case .decline?: return decline
        case nil: return verify
        }
    }

    static func symbol(for verdict: Verdict?) -> String {
        switch verdict {
        case .accept?: return "checkmark.circle.fill"
        case .consider?: return "exclamationmark.circle.fill"
        case .decline?: return "xmark.octagon.fill"
        case nil: return "questionmark.circle.fill"
        }
    }

    static func label(for verdict: Verdict?) -> String {
        verdict?.label ?? "VERIFY"
    }

    static func color(for kind: Reason.Kind) -> Color {
        switch kind {
        case .positive: return accept
        case .negative: return decline
        case .caution: return consider
        case .info: return .secondary
        }
    }

    static func symbol(for kind: Reason.Kind) -> String {
        switch kind {
        case .positive: return "plus.circle.fill"
        case .negative: return "minus.circle.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }
}

struct VerdictBadge: View {
    var verdict: Verdict?
    var compact = false

    var body: some View {
        Label(Theme.label(for: verdict), systemImage: Theme.symbol(for: verdict))
            .font(compact ? .caption.weight(.bold) : .subheadline.weight(.heavy))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 3 : 5)
            .foregroundStyle(.black)
            .background(Theme.color(for: verdict), in: Capsule())
            .accessibilityLabel("Recommendation: \(Theme.label(for: verdict))")
    }
}

struct MetricTile: View {
    var title: String
    var value: String
    var caption: String?
    var tint: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let caption {
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

struct BannerView: View {
    var banner: Banner
    var dismiss: () -> Void

    private var color: Color {
        switch banner.style {
        case .info: return Theme.verify
        case .success: return Theme.accept
        case .warning: return Theme.consider
        case .error: return Theme.decline
        }
    }

    private var symbol: String {
        switch banner.style {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(banner.message)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.caption.weight(.bold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(color.opacity(0.6), lineWidth: 1))
        .padding(.horizontal)
        .shadow(radius: 8)
    }
}

extension Date {
    var shortTime: String { formatted(date: .omitted, time: .shortened) }
    var shortDateTime: String { formatted(date: .abbreviated, time: .shortened) }
}

extension AppOptions.Appearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}
