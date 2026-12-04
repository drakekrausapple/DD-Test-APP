import DashProfitCore
import StoreKit
import SwiftUI

/// Small "PRO" tag for rows that open a Pro feature.
struct ProBadge: View {
    var body: some View {
        Text("PRO")
            .font(.caption2.weight(.heavy))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(Theme.purple)
            .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1))
            .accessibilityLabel("Pro feature")
    }
}

/// Shown in place of a Pro feature: what it does, and how to get it.
struct ProLockCard: View {
    @Environment(StoreService.self) private var store
    var feature: ProFeature
    @State private var showPaywall = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill").foregroundStyle(Theme.purple)
                    .accessibilityHidden(true)
                Text(feature.title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                ProBadge()
            }
            .accessibilityElement(children: .combine)
            Text(feature.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("See Gigvanta Pro") { showPaywall = true }
                .buttonStyle(DPOutlineButtonStyle())
            RewardUnlockButton(feature: feature)
        }
        .padding(.vertical, 6)
        .sheet(isPresented: $showPaywall) {
            PaywallView(highlight: feature, inSheet: true)
        }
    }
}

/// A whole screen that needs Pro: the screen itself, or a lock card in its place.
struct ProGateScreen<Content: View>: View {
    @Environment(StoreService.self) private var store
    var feature: ProFeature
    var title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        if store.allows(feature) {
            content()
        } else {
            DPList {
                Section {
                    ProLockCard(feature: feature)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Paywall

struct PaywallView: View {
    @Environment(StoreService.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    var highlight: ProFeature?
    var inSheet = false

    @State private var selectedID = ProProducts.yearly
    @State private var isWorking = false
    @State private var message: String?
    @State private var introEligible: [String: Bool] = [:]
    @State private var showManage = false

    private static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    var body: some View {
        if inSheet {
            NavigationStack {
                content
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { dismiss() }
                        }
                    }
            }
        } else {
            content
        }
    }

    private var content: some View {
        @Bindable var store = store
        return DPList {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Gigvanta Pro")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Theme.purple)
                    Text("Deeper insights from your own records. Everything you use today stays free.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            if StoreService.isOwnerBuild {
                Section {
                    Toggle("Preview as Free", isOn: $store.previewAsFree)
                } header: {
                    DPHeader("Owner build")
                } footer: {
                    Text("This copy was built for your own iPhone, so Pro is unlocked: App Store purchases can't work in a sideloaded app. Turn on Preview as Free to see locks and test ads as a free user would. App Store builds don't include this.")
                }
            }

            statusSection

            Section(dp: "Pro includes") {
                ForEach(ProFeature.allCases) { feature in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: feature.symbol)
                            .foregroundStyle(Theme.purple)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(feature.title).font(.subheadline.weight(.semibold))
                            Text(feature.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    .listRowBackground(feature == highlight ? Theme.purpleFill.opacity(0.18) : Theme.rowBackground)
                    .accessibilityElement(children: .combine)
                }
            }

            Section {
                Text("Offer screenshot analysis and notifications, Live Scan, offer history and statistics, restaurant insights, logging earnings and expenses, manual mileage tracking, the dashboard, goals, 7- and 30-day insights, personal records and Export All Data.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                DPHeader("Always free")
            }

            if !store.isPro {
                plansSection
            } else if !StoreService.isOwnerBuild {
                Section {
                    Button("Manage Subscription") { showManage = true }
                        .buttonStyle(DPOutlineButtonStyle())
                } footer: {
                    Text("Change plans or cancel in your Apple ID subscriptions.")
                }
            }

            Section {
                Button {
                    Task { await restore() }
                } label: {
                    Text("Restore Purchases")
                }
                .disabled(isWorking)
                Link("Terms of Use (EULA)", destination: Self.termsURL)
                NavigationLink("Privacy Policy") { PrivacyPolicyView() }
            } footer: {
                Text("Subscriptions renew automatically at the price shown unless cancelled at least 24 hours before the end of the current period. Payment is charged to your Apple ID when you confirm. Manage or cancel anytime in Settings › your name › Subscriptions.")
            }
        }
        .navigationTitle("Gigvanta Pro")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.purple)
        .task {
            if store.products.isEmpty { await store.loadProducts() }
            for product in store.products {
                introEligible[product.id] = await product.subscription?.isEligibleForIntroOffer ?? false
            }
        }
        .manageSubscriptionsSheet(isPresented: $showManage)
        .alert("Gigvanta Pro", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        if let snapshot = store.snapshot, !(StoreService.isOwnerBuild && !store.previewAsFree) {
            let line = Self.statusLine(snapshot)
            if let line {
                Section(dp: "Your plan") {
                    Text(line).font(.subheadline)
                }
            }
        }
    }

    @ViewBuilder
    private var plansSection: some View {
        switch store.loadState {
        case .idle, .loading:
            Section {
                HStack {
                    ProgressView()
                    Text("Loading plans…").foregroundStyle(.secondary)
                }
            }
        case .unavailable(let reason):
            Section {
                Text(reason).font(.subheadline)
                Button("Try Again") { Task { await store.loadProducts() } }
                    .buttonStyle(DPOutlineButtonStyle())
            } header: {
                DPHeader("Plans")
            }
        case .loaded:
            Section {
                ForEach(store.products, id: \.id) { product in
                    planRow(product)
                }
                if let product = store.product(selectedID) ?? store.products.first {
                    Button {
                        Task { await buy(product) }
                    } label: {
                        if isWorking {
                            ProgressView().tint(Theme.onFill)
                        } else {
                            Text("Subscribe for \(product.displayPrice) per \(product.periodName)")
                        }
                    }
                    .buttonStyle(DPPrimaryButtonStyle())
                    .disabled(isWorking)
                    .listRowBackground(Color.clear)
                }
            } header: {
                DPHeader("Choose a plan")
            }
        }
    }

    private func planRow(_ product: Product) -> some View {
        let selected = (store.product(selectedID) ?? store.products.first)?.id == product.id
        return Button {
            selectedID = product.id
            Haptics.tap()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(Theme.purple)
                    .font(.title3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(product.isYearly ? "Yearly" : "Monthly").font(.headline)
                    Text("\(product.displayPrice) per \(product.periodName)")
                        .font(.subheadline)
                    if let extra = detail(for: product) {
                        Text(extra).font(.caption).foregroundStyle(Theme.purple)
                    }
                    if let intro = introText(for: product) {
                        Text(intro).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .contentShape(Rectangle())
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// For the yearly plan: its monthly equivalent and the saving against monthly, from
    /// the App Store prices (nothing hardcoded).
    private func detail(for product: Product) -> String? {
        guard product.isYearly else { return nil }
        let perMonth = (product.price / 12).formatted(product.priceFormatStyle)
        guard let monthly = store.products.first(where: { $0.periodName == "month" }), monthly.price > 0 else {
            return "\(perMonth) per month"
        }
        let saving = 1 - product.price / (monthly.price * 12)
        let percent = NSDecimalNumber(decimal: saving * 100).intValue
        return percent > 0 ? "\(perMonth) per month · save \(percent)%" : "\(perMonth) per month"
    }

    private func introText(for product: Product) -> String? {
        guard introEligible[product.id] == true, let offer = product.subscription?.introductoryOffer else { return nil }
        let period = Self.periodText(offer.period)
        switch offer.paymentMode {
        case .freeTrial: return "Free for \(period), then \(product.displayPrice) per \(product.periodName)"
        case .payAsYouGo: return "\(offer.displayPrice) per period for \(period), then \(product.displayPrice)"
        case .payUpFront: return "\(offer.displayPrice) for \(period), then \(product.displayPrice) per \(product.periodName)"
        default: return nil
        }
    }

    private static func periodText(_ period: Product.SubscriptionPeriod) -> String {
        let unit: String
        switch period.unit {
        case .day: unit = "day"
        case .week: unit = "week"
        case .month: unit = "month"
        case .year: unit = "year"
        @unknown default: unit = "period"
        }
        return period.value == 1 ? "1 \(unit)" : "\(period.value) \(unit)s"
    }

    static func statusLine(_ snapshot: EntitlementSnapshot) -> String? {
        let date = snapshot.expirationDate.map { $0.formatted(date: .abbreviated, time: .omitted) }
        switch snapshot.status {
        case .active:
            if snapshot.willAutoRenew == false, let date { return "Pro is active until \(date) and won't renew." }
            if let date { return "Pro is active. Renews \(date)." }
            return "Pro is active."
        case .gracePeriod:
            return "Apple couldn't charge your last payment. Pro stays on while Apple retries\(date.map { " (until \($0))" } ?? ""). Check your payment method in Settings."
        case .billingRetry:
            return "Apple couldn't charge your last payment, so Pro is paused. Update your payment method in Settings to continue."
        case .expired:
            return date.map { "Your Pro subscription ended \($0)." } ?? "Your Pro subscription has ended."
        case .revoked:
            return "Your Pro purchase was refunded or revoked."
        case .none:
            return nil
        }
    }

    private func buy(_ product: Product) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await purchase(product)
            switch try await store.handle(result) {
            case .purchased:
                Haptics.success()
                if inSheet { dismiss() }
            case .pending:
                message = "Your purchase is waiting for approval (for example Ask to Buy). Pro unlocks as soon as it's approved."
            case .cancelled:
                break
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func restore() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await store.restore()
            message = store.isPro ? "Gigvanta Pro is active on this iPhone." : "No active Gigvanta Pro subscription was found for this Apple ID."
        } catch {
            message = "Couldn't restore purchases: \(error.localizedDescription)"
        }
    }
}

/// Settings row that opens the paywall or the subscription status.
struct ProSettingsSection: View {
    @Environment(StoreService.self) private var store
    @Environment(AdService.self) private var ads

    var body: some View {
        Section {
            NavigationLink { PaywallView() } label: {
                SettingsRow(title: "Gigvanta Pro", detail: detail, symbol: "sparkles")
            }
            .onAppear { ads.refreshConsentState() }
            AdPrivacyRow()
        }
    }

    private var detail: String {
        if StoreService.isOwnerBuild {
            return store.previewAsFree ? "Owner build · previewing Free" : "Owner build · Pro unlocked"
        }
        if store.isPro {
            if let snapshot = store.snapshot, snapshot.status == .gracePeriod { return "Active · payment issue" }
            return "Active"
        }
        if let until = store.rewardUnlockedUntil {
            return "Free · analytics unlocked until \(until.formatted(date: .omitted, time: .shortened))"
        }
        return "Free plan · see what Pro adds"
    }
}

// MARK: - Privacy policy

struct PrivacyPolicyView: View {
    var body: some View {
        DPList {
            policy("Your data stays on your iPhone",
                   "Offers, screenshots you choose to keep, earnings, trips and their routes, expenses, goals and settings are stored only on this iPhone. Gigvanta has no account and no servers, and never asks for your delivery-platform login. Your data may be included in your own iPhone or iCloud backups.")
            policy("Screenshots",
                   "Text is read from screenshots on the iPhone with Apple's Vision framework. Screenshot contents are never uploaded. Screenshots are deleted after analysis unless you turn on keeping them.")
            policy("Location",
                   "Location is used only to record the mileage of trips and, if you allow it, the place of deliveries you log (for your hotspot map). It is stored on this iPhone and never shared, including with advertisers.")
            policy("Purchases",
                   "Subscriptions are processed by Apple. Gigvanta only checks the App Store transaction on this iPhone to unlock Pro; it never sees your payment details.")
            policy("Ads in the free plan",
                   "The free plan shows ads from Google AdMob on screens about past results. When an ad loads, Google receives information such as your IP address, device and app details, ad interactions and, only if you allow tracking, your device's advertising identifier. Gigvanta doesn't give Google your earnings, trips, locations or screenshots. Where required, Google's consent form lets you choose how ads are personalized; you can change your choice later in Settings › Ad Privacy Choices, and tracking in iOS Settings › Privacy & Security › Tracking. Ads never appear while a trip is recording or right after an offer check, and there are no ads with Pro.")
            policy("Export and delete",
                   "Settings › Data exports everything as CSV files and deletes your history, trips, expenses or all data. Deleting the app removes its data from this iPhone.")
        }
        .navigationTitle("Privacy Policy")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func policy(_ title: String, _ text: String) -> some View {
        Section(dp: title) {
            Text(text).font(.subheadline)
        }
    }
}
