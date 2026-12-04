import DashProfitCore
import GoogleMobileAds
import SwiftUI

/// A banner at the end of a screen about past results (Insights, Reports, earnings and
/// expenses). Disappears for Pro, while a trip records and on or right after an offer
/// check, and when no ad loads.
struct AdBannerSection: View {
    @Environment(AdService.self) private var ads
    @Environment(StoreService.self) private var store
    @Environment(AppModel.self) private var model
    var placement: AdPlacement
    @State private var failed = false
    @State private var showPaywall = false

    var body: some View {
        if !failed, let unitID = ads.unitID(for: placement), ads.blockReason(placement, store: store, model: model) == nil {
            Section {
                GeometryReader { proxy in
                    BannerAdView(unitID: unitID, width: proxy.size.width, failed: $failed)
                }
                .frame(height: AdBannerSection.height)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .accessibilityLabel("Advertisement")
            } header: {
                HStack {
                    Text(ads.usesTestAds ? "Test ad" : "Ad")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Remove ads") { showPaywall = true }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.purple)
                        .buttonStyle(.borderless)
                }
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView(highlight: .adFree, inSheet: true)
            }
        }
    }

    /// Height of an anchored adaptive banner for the list's width.
    static var height: CGFloat {
        let width = (AdService.topViewController()?.view.bounds.width ?? 390) - 40
        return max(50, currentOrientationAnchoredAdaptiveBanner(width: width).size.height)
    }
}

/// Google's banner view, loaded once when it appears.
struct BannerAdView: UIViewRepresentable {
    var unitID: String
    var width: CGFloat
    @Binding var failed: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(failed: $failed)
    }

    func makeUIView(context: Context) -> GoogleMobileAds.BannerView {
        let banner = GoogleMobileAds.BannerView(adSize: currentOrientationAnchoredAdaptiveBanner(width: max(width, 300)))
        banner.adUnitID = unitID
        banner.rootViewController = AdService.topViewController()
        banner.delegate = context.coordinator
        banner.load(Request())
        return banner
    }

    func updateUIView(_ banner: GoogleMobileAds.BannerView, context: Context) {}

    final class Coordinator: NSObject, BannerViewDelegate {
        private var failed: Binding<Bool>

        init(failed: Binding<Bool>) {
            self.failed = failed
        }

        func bannerView(_ bannerView: GoogleMobileAds.BannerView, didFailToReceiveAdWithError error: Error) {
            Log.ads.info("No banner: \(error.localizedDescription, privacy: .public)")
            failed.wrappedValue = true
        }
    }
}

/// Asks for ad consent (and then tracking) the first time a screen with a banner opens,
/// if an ad could be shown there right now.
struct AdPreparation: ViewModifier {
    @Environment(AdService.self) private var ads
    @Environment(StoreService.self) private var store
    @Environment(AppModel.self) private var model
    var placement: AdPlacement

    func body(content: Content) -> some View {
        content.task {
            guard ads.blockReason(placement, store: store, model: model, assumeConsent: true) == nil else { return }
            await ads.prepareIfNeeded()
        }
    }
}

extension View {
    func preparesAds(for placement: AdPlacement) -> some View {
        modifier(AdPreparation(placement: placement))
    }
}

/// "Watch an ad to unlock for 1 hour" on lock cards of features that allow it.
struct RewardUnlockButton: View {
    @Environment(AdService.self) private var ads
    @Environment(StoreService.self) private var store
    @Environment(AppModel.self) private var model
    var feature: ProFeature
    @State private var message: String?

    var body: some View {
        if feature.unlockableByReward && !store.isPro && ads.unitID(for: .rewardedAnalytics) != nil {
            let reason = ads.blockReason(.rewardedAnalytics, store: store, model: model, userInitiated: true, assumeConsent: true)
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    Task { await watch() }
                } label: {
                    if ads.rewardedState != .idle {
                        ProgressView()
                    } else {
                        Label("Watch an Ad to Unlock for 1 Hour", systemImage: "play.rectangle")
                    }
                }
                .buttonStyle(DPOutlineButtonStyle())
                .disabled(reason != nil || ads.rewardedState != .idle)
                Text(reason.map(AdPolicy.explanation) ?? "Unlocks recommendations, longer ranges, restaurant details and the hotspot map for an hour, up to \(RewardLedger.dailyLimit) times a day.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(Theme.consider)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func watch() async {
        message = nil
        switch await ads.showRewardedAd(store: store, model: model) {
        case .unlocked:
            Haptics.success()
        case .notCompleted:
            message = "The ad was closed before the end, so nothing was unlocked."
        case .failed(let text):
            message = text
        }
    }
}

/// Settings row for Google's consent choices, where they're required.
struct AdPrivacyRow: View {
    @Environment(AdService.self) private var ads

    var body: some View {
        if ads.privacyOptionsRequired {
            Button {
                Task { await ads.presentPrivacyOptions() }
            } label: {
                SettingsRow(title: "Ad Privacy Choices", detail: "Review how ads use your data", symbol: "hand.raised")
            }
            .foregroundStyle(.primary)
        }
    }
}
