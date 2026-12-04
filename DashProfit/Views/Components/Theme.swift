import DashProfitCore
import SwiftUI
import UIKit

/// DashProfit's look: black surfaces, thin purple outlines, white and purple text.
///
/// Every color adapts to light mode (Settings › Appearance) so the app stays readable
/// there too. Text colors meet WCAG AA contrast on their background in both modes.
enum Theme {
    // MARK: Brand

    /// Purple for text, icons and controls (7.7:1 on black, 7.1:1 on white).
    static let purple = Color(uiColor: .dp(dark: 0xA78BFA, light: 0x6D28D9))
    /// Solid purple behind white text: primary buttons and selected states.
    static let purpleFill = Color(uiColor: .dp(dark: 0x7C3AED, light: 0x6D28D9))
    /// Card outlines.
    static let outline = Color(uiColor: .dp(dark: 0x8B5CF6, light: 0x7C3AED, darkAlpha: 0.55, lightAlpha: 0.35))
    /// Dividers and quieter outlines (tiles inside cards).
    static let hairline = Color(uiColor: .dp(dark: 0x8B5CF6, light: 0x7C3AED, darkAlpha: 0.28, lightAlpha: 0.18))

    // MARK: Surfaces

    static let background = Color(uiColor: .dpBackground)
    /// Cards are the same black as the screen; the outline separates them.
    static let surface = Color(uiColor: .dpBackground)
    /// Rows of lists and forms: black with a hint of purple.
    static let rowBackground = Color(uiColor: .dpRow)
    /// Small tiles inside a card.
    static let tileBackground = Color(uiColor: .dp(dark: 0x09070F, light: 0xFAF8FF))
    static let cardBackground = surface
    /// Text drawn on `purpleFill` or on a verdict color.
    static let onFill = Color.white
    static let onVerdict = Color(uiColor: .dp(dark: 0x000000, light: 0xFFFFFF))

    // MARK: Verdicts
    //
    // ACCEPT / CONSIDER / DECLINE keep their own colors so a result can be read at a
    // glance; everything else in the app is purple, black and white.

    static let accept = Color(uiColor: .dp(dark: 0x34D399, light: 0x047857))
    static let consider = Color(uiColor: .dp(dark: 0xFBBF24, light: 0xB45309))
    static let decline = Color(uiColor: .dp(dark: 0xF87171, light: 0xB91C1C))
    static let verify = purple

    // MARK: Shapes

    static let cornerRadius: CGFloat = 16
    static let tileCornerRadius: CGFloat = 12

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

    /// Black navigation and tab bars with purple accents. Called once at launch.
    @MainActor
    static func applyGlobalAppearance() {
        let label = UIColor.label
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = .dpBackground
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: label]
        nav.largeTitleTextAttributes = [.foregroundColor: label]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().tintColor = .dpPurple

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = .dpBackground
        tab.shadowColor = .dp(dark: 0x8B5CF6, light: 0x7C3AED, darkAlpha: 0.35, lightAlpha: 0.25)
        for item in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            item.normal.iconColor = .secondaryLabel
            item.normal.titleTextAttributes = [.foregroundColor: UIColor.secondaryLabel]
            item.selected.iconColor = .dpPurple
            item.selected.titleTextAttributes = [.foregroundColor: UIColor.dpPurple]
        }
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        let segmented = UISegmentedControl.appearance()
        segmented.selectedSegmentTintColor = .dp(dark: 0x7C3AED, light: 0x6D28D9)
        segmented.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
        segmented.setTitleTextAttributes([.foregroundColor: label], for: .normal)
    }
}

extension UIColor {
    /// A color with separate dark- and light-mode values, given as 0xRRGGBB.
    static func dp(dark: UInt32, light: UInt32, darkAlpha: CGFloat = 1, lightAlpha: CGFloat = 1) -> UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(rgb: dark, alpha: darkAlpha)
                : UIColor(rgb: light, alpha: lightAlpha)
        }
    }

    convenience init(rgb: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: alpha
        )
    }

    static let dpBackground = UIColor.dp(dark: 0x000000, light: 0xFFFFFF)
    static let dpRow = UIColor.dp(dark: 0x0E0B16, light: 0xF7F5FC)
    static let dpPurple = UIColor.dp(dark: 0xA78BFA, light: 0x6D28D9)
}

// MARK: - Building blocks

extension View {
    /// Black card with a thin purple outline.
    func dpCard(padding: CGFloat = 16, outline: Color = Theme.outline) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(outline, lineWidth: 1)
            )
    }

    /// Small tile inside a card.
    func dpTile(padding: CGFloat = 10) -> some View {
        self
            .padding(padding)
            .background(Theme.tileBackground, in: RoundedRectangle(cornerRadius: Theme.tileCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.tileCornerRadius, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 1)
            )
    }

    /// Black screen background (behind scroll views, lists and forms).
    func dpScreenBackground() -> some View {
        background(Theme.background.ignoresSafeArea())
    }

    /// Turns a button row in a form into the screen's solid purple main action.
    func dpPrimaryRow(enabled: Bool = true) -> some View {
        self
            .foregroundStyle(Theme.onFill)
            .listRowBackground(Theme.purpleFill.opacity(enabled ? 1 : 0.35))
    }
}

/// Section title in purple.
struct DPHeader: View {
    var title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title).foregroundStyle(Theme.purple)
    }
}

extension Section where Parent == DPHeader, Footer == EmptyView, Content: View {
    /// A form section with a purple title.
    init(dp title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { DPHeader(title) })
    }
}

extension Section where Parent == DPHeader, Content: View, Footer: View {
    init(dp title: String, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.init(content: content, header: { DPHeader(title) }, footer: footer)
    }
}

/// `Form` on a black background with near-black rows.
struct DPForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form {
            Group { content }
                .listRowBackground(Theme.rowBackground)
        }
        .scrollContentBackground(.hidden)
        .dpScreenBackground()
    }
}

/// `List` (grouped) on a black background with near-black rows.
struct DPList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        List {
            Group { content }
                .listRowBackground(Theme.rowBackground)
        }
        .scrollContentBackground(.hidden)
        .dpScreenBackground()
    }
}

/// Solid purple button with white text.
struct DPPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.onFill)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 12)
            .background(
                Theme.purpleFill.opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.35),
                in: RoundedRectangle(cornerRadius: Theme.tileCornerRadius, style: .continuous)
            )
            .contentShape(Rectangle())
    }
}

/// Purple outline with purple text.
struct DPOutlineButtonStyle: ButtonStyle {
    var selected = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(selected ? Theme.onFill : Theme.purple)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 12)
            .background(
                (selected ? Theme.purpleFill : Theme.background).opacity(configuration.isPressed ? 0.75 : 1),
                in: RoundedRectangle(cornerRadius: Theme.tileCornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.tileCornerRadius, style: .continuous)
                    .strokeBorder(Theme.outline, lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Rectangle())
    }
}

// MARK: - Shared views

struct VerdictBadge: View {
    var verdict: Verdict?
    var compact = false

    var body: some View {
        Label(Theme.label(for: verdict), systemImage: Theme.symbol(for: verdict))
            .font(compact ? .caption.weight(.bold) : .subheadline.weight(.heavy))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 3 : 5)
            .foregroundStyle(Theme.onVerdict)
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
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Theme.purple)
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
        .dpTile()
        .accessibilityElement(children: .combine)
    }
}

struct BannerView: View {
    var banner: Banner
    var dismiss: () -> Void

    private var color: Color {
        switch banner.style {
        case .info: return Theme.purple
        case .success: return Theme.purple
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
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(color.opacity(0.8), lineWidth: 1))
        .padding(.horizontal)
        .shadow(color: .black.opacity(0.5), radius: 10)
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
