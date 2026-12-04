import AppTrackingTransparency
import DashProfitCore
import Foundation
import GoogleMobileAds
import Observation
import UIKit
import UserMessagingPlatform

/// Google AdMob for the free plan: consent (Google's UMP form, where the law requires
/// it), App Tracking Transparency, banners and rewarded ads. Nothing here runs until an
/// ad placement is first shown, and `AdPolicy` (DashProfitCore) decides each time
/// whether an ad may appear: never for Pro, never while a trip is recording, and never
/// on or right after an offer check.
@MainActor
@Observable
final class AdService {
    static let shared = AdService()

    enum RewardedState: Equatable {
        case idle, loading, showing
    }

    enum RewardOutcome: Equatable {
        case unlocked
        case notCompleted
        case failed(String)
    }

    /// Google's consent allows requesting ads.
    private(set) var canRequestAds = false
    /// The consent form must stay reachable (Settings › Ad Privacy Choices).
    private(set) var privacyOptionsRequired = false
    private(set) var rewardedState: RewardedState = .idle

    let appID: String?
    let bannerUnitID: String?
    let rewardedUnitID: String?

    @ObservationIgnored private var preparing: Task<Void, Never>?
    @ObservationIgnored private var sdkStarted = false
    @ObservationIgnored private var presenter: RewardedPresenter?

    init(bundle: Bundle = .main) {
        func value(_ key: String) -> String? {
            guard let text = bundle.object(forInfoDictionaryKey: key) as? String else { return nil }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty || trimmed.contains("$(") ? nil : trimmed
        }
        appID = value("GADApplicationIdentifier")
        bannerUnitID = value("DashProfitAdMobBannerUnitID")
        rewardedUnitID = value("DashProfitAdMobRewardedUnitID")
    }

    /// Google's public sample IDs: ads are labeled "Test Ad" and earn nothing.
    static let sampleUnitPrefix = "ca-app-pub-3940256099942544/"

    var usesTestAds: Bool {
        [bannerUnitID, rewardedUnitID].compactMap { $0 }.allSatisfy { $0.hasPrefix(Self.sampleUnitPrefix) }
    }

    func unitID(for placement: AdPlacement) -> String? {
        guard appID != nil else { return nil }
        return placement == .rewardedAnalytics ? rewardedUnitID : bannerUnitID
    }

    /// Facts for `AdPolicy`. `assumeConsent` checks everything except consent, to decide
    /// whether it's worth asking for it.
    func context(for placement: AdPlacement, store: StoreService, model: AppModel, userInitiated: Bool = false, assumeConsent: Bool = false, now: Date = Date()) -> AdContext {
        AdContext(
            isPro: store.allows(.adFree),
            adsAvailable: unitID(for: placement) != nil,
            canRequestAds: assumeConsent || canRequestAds,
            isTripActive: model.tracker.isRecording,
            lastOfferAnalysisAt: model.latest?.evaluatedAt,
            isOfferScreenOpen: model.isAnalyzing || model.presentedResult != nil || model.verification != nil,
            userInitiated: userInitiated,
            now: now
        )
    }

    func blockReason(_ placement: AdPlacement, store: StoreService, model: AppModel, userInitiated: Bool = false, assumeConsent: Bool = false) -> AdBlockReason? {
        AdPolicy.blockReason(
            placement,
            context: context(for: placement, store: store, model: model, userInitiated: userInitiated, assumeConsent: assumeConsent),
            ledger: store.rewards, lastRewardedAt: store.lastRewardedAt
        )
    }

    // MARK: - Consent, tracking and SDK start

    /// Runs once, the first time an ad could be shown. Tries again later if consent
    /// couldn't be gathered (for example offline).
    func prepareIfNeeded() async {
        guard appID != nil else { return }
        if let preparing {
            await preparing.value
            return
        }
        let task = Task { await self.prepare() }
        preparing = task
        await task.value
        if !canRequestAds { preparing = nil }
    }

    private func prepare() async {
        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
            if let root = Self.topViewController() {
                try await ConsentForm.loadAndPresentIfRequired(from: root)
            }
        } catch {
            Log.ads.error("Consent update failed: \(error.localizedDescription, privacy: .public)")
        }
        refreshConsentState()
        guard canRequestAds else { return }
        await requestTrackingIfNeeded()
        startSDK()
    }

    /// Reads the consent status saved by Google's SDK.
    func refreshConsentState() {
        canRequestAds = ConsentInformation.shared.canRequestAds
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    }

    /// Google's form to review or change ad consent.
    func presentPrivacyOptions() async {
        guard let root = Self.topViewController() else { return }
        do {
            try await ConsentForm.presentPrivacyOptionsForm(from: root)
        } catch {
            Log.ads.error("Privacy options failed: \(error.localizedDescription, privacy: .public)")
        }
        refreshConsentState()
    }

    private func requestTrackingIfNeeded() async {
        guard ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { return }
        // iOS only shows the prompt while the app is in front.
        guard UIApplication.shared.applicationState == .active else { return }
        _ = await ATTrackingManager.requestTrackingAuthorization()
    }

    private func startSDK() {
        guard !sdkStarted else { return }
        sdkStarted = true
        MobileAds.shared.start(completionHandler: nil)
    }

    // MARK: - Rewarded ads

    /// Plays a rewarded ad the driver asked for. The unlock is granted at most once per
    /// ad (`RewardLedger`), only when Google reports the reward.
    func showRewardedAd(store: StoreService, model: AppModel) async -> RewardOutcome {
        guard rewardedState == .idle else { return .notCompleted }
        if let reason = blockReason(.rewardedAnalytics, store: store, model: model, userInitiated: true, assumeConsent: true) {
            return .failed(AdPolicy.explanation(reason))
        }
        guard let unitID = unitID(for: .rewardedAnalytics) else {
            return .failed(AdPolicy.explanation(.notConfigured))
        }
        rewardedState = .loading
        defer { rewardedState = .idle }
        await prepareIfNeeded()
        guard canRequestAds else { return .failed(AdPolicy.explanation(.noConsent)) }

        let ad: RewardedAd
        do {
            ad = try await RewardedAd.load(with: unitID, request: Request())
        } catch {
            Log.ads.error("Rewarded ad failed to load: \(error.localizedDescription, privacy: .public)")
            return .failed("No ad is available right now. Please try again later.")
        }
        // Conditions may have changed while the ad loaded (a trip started, an offer came in).
        if let reason = blockReason(.rewardedAnalytics, store: store, model: model, userInitiated: true) {
            return .failed(AdPolicy.explanation(reason))
        }
        guard let root = Self.topViewController() else {
            return .failed("Couldn't show the ad. Please try again.")
        }

        rewardedState = .showing
        let token = store.beginRewardedPresentation()
        let presenter = RewardedPresenter()
        self.presenter = presenter
        ad.fullScreenContentDelegate = presenter
        var granted = false
        await presenter.present(ad, from: root) {
            granted = store.grantReward(token: token)
        }
        self.presenter = nil
        if granted { return .unlocked }
        store.cancelRewardedPresentation()
        return .notCompleted
    }

    // MARK: - Helpers

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

/// Presents one rewarded ad and waits until it's closed.
private final class RewardedPresenter: NSObject, FullScreenContentDelegate {
    private var continuation: CheckedContinuation<Void, Never>?

    @MainActor
    func present(_ ad: RewardedAd, from root: UIViewController, onReward: @escaping () -> Void) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            self.continuation = continuation
            ad.present(from: root, userDidEarnRewardHandler: onReward)
        }
    }

    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        finish()
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        Log.ads.error("Rewarded ad failed to present: \(error.localizedDescription, privacy: .public)")
        finish()
    }

    private func finish() {
        continuation?.resume()
        continuation = nil
    }
}
