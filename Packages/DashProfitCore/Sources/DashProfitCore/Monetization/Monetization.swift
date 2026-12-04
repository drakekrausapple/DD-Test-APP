import Foundation

/// App Store product identifiers. Create subscriptions with exactly these IDs in App
/// Store Connect (one subscription group, "DashProfit Pro").
public enum ProProducts {
    public static let monthly = "dashprofit.pro.monthly"
    public static let yearly = "dashprofit.pro.yearly"
    public static let all = [monthly, yearly]
}

/// Features of DashProfit Pro. Everything that existed before Pro (offer analysis,
/// notifications, history, statistics, restaurants, Live Scan) stays free.
public enum ProFeature: String, CaseIterable, Sendable, Identifiable {
    case advancedAnalytics, hotspots, advancedMileage, unlimitedHistory, restaurantDetails
    case advancedReports, csvExport, weeklyReports, adFree

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .advancedAnalytics: return "Advanced analytics and recommendations"
        case .hotspots: return "Historical hotspot map"
        case .advancedMileage: return "Automatic trip detection and bulk classification"
        case .unlimitedHistory: return "Analytics over your whole history"
        case .restaurantDetails: return "Restaurant profitability details"
        case .advancedReports: return "Yearly and custom-range reports"
        case .csvExport: return "CSV export"
        case .weeklyReports: return "Weekly reports"
        case .adFree: return "No ads"
        }
    }

    /// One line about what the feature does, for the paywall and lock cards.
    public var detail: String {
        switch self {
        case .advancedAnalytics: return "Recommendations, best hours and best days from your own records."
        case .hotspots: return "A map of the areas where your past deliveries were."
        case .advancedMileage: return "Trips start and stop automatically when you drive; classify many trips at once."
        case .unlimitedHistory: return "Insights over 90 days or your whole history. Free shows the last 7 or 30 days."
        case .restaurantDetails: return "Earnings, deliveries and waits per restaurant from earnings you logged."
        case .advancedReports: return "Reports for a whole year or any date range."
        case .csvExport: return "Export a report period as CSV for a spreadsheet or tax preparer."
        case .weeklyReports: return "A weekly summary comparing last week with the week before, with a Monday reminder."
        case .adFree: return "No banner ads anywhere in DashProfit."
        }
    }

    public var symbol: String {
        switch self {
        case .advancedAnalytics: return "chart.xyaxis.line"
        case .hotspots: return "map"
        case .advancedMileage: return "car.side"
        case .unlimitedHistory: return "clock.arrow.circlepath"
        case .restaurantDetails: return "fork.knife"
        case .advancedReports: return "doc.text.magnifyingglass"
        case .csvExport: return "tablecells"
        case .weeklyReports: return "calendar"
        case .adFree: return "nosign"
        }
    }

    /// Watching a rewarded ad unlocks these for a while.
    public var unlockableByReward: Bool {
        switch self {
        case .advancedAnalytics, .hotspots, .unlimitedHistory, .restaurantDetails: return true
        default: return false
        }
    }
}

/// Free users see analytics for this many recent days.
public enum FreeTier {
    public static let analyticsDays = 30
}

// MARK: - Entitlements

/// A verified App Store transaction, reduced to what entitlement decisions need.
public struct ProTransaction: Equatable, Sendable {
    public var productID: String
    public var purchaseDate: Date
    public var expirationDate: Date?
    public var revocationDate: Date?
    public var isUpgraded: Bool

    public init(productID: String, purchaseDate: Date, expirationDate: Date?, revocationDate: Date? = nil, isUpgraded: Bool = false) {
        self.productID = productID
        self.purchaseDate = purchaseDate
        self.expirationDate = expirationDate
        self.revocationDate = revocationDate
        self.isUpgraded = isUpgraded
    }
}

/// Renewal state reported by StoreKit for the subscription group.
public enum ProRenewalState: String, Codable, Sendable {
    case subscribed, expired, inBillingRetryPeriod, inGracePeriod, revoked, unknown
}

/// What the app knows about the driver's Pro subscription. Cached so Pro keeps working
/// offline.
public struct EntitlementSnapshot: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        /// Paid and current.
        case active
        /// Payment failed, Apple is retrying and the driver keeps access (billing grace period).
        case gracePeriod
        /// Payment failed, Apple is retrying, no access.
        case billingRetry
        case expired
        /// Refunded or revoked by Apple.
        case revoked
        /// Never subscribed.
        case none
    }

    public var status: Status
    public var productID: String?
    public var expirationDate: Date?
    public var willAutoRenew: Bool?
    /// When StoreKit last confirmed this.
    public var verifiedAt: Date

    public init(status: Status, productID: String? = nil, expirationDate: Date? = nil, willAutoRenew: Bool? = nil, verifiedAt: Date) {
        self.status = status
        self.productID = productID
        self.expirationDate = expirationDate
        self.willAutoRenew = willAutoRenew
        self.verifiedAt = verifiedAt
    }

    public static func none(at date: Date) -> EntitlementSnapshot { EntitlementSnapshot(status: .none, verifiedAt: date) }

    public var grantsPro: Bool { status == .active || status == .gracePeriod }
}

public enum EntitlementResolver {
    /// Resolves access from verified current-entitlement transactions and the group's
    /// renewal state. Revoked and upgraded transactions never grant access.
    public static func resolve(
        transactions: [ProTransaction], renewalState: ProRenewalState?, willAutoRenew: Bool?,
        latestKnownTransaction: ProTransaction? = nil, now: Date
    ) -> EntitlementSnapshot {
        let relevant = transactions.filter { ProProducts.all.contains($0.productID) && !$0.isUpgraded }
        let valid = relevant.filter { $0.revocationDate == nil }
        if let best = valid.max(by: { ($0.expirationDate ?? .distantFuture) < ($1.expirationDate ?? .distantFuture) }) {
            let notExpired = (best.expirationDate ?? .distantFuture) > now
            if renewalState == .inGracePeriod {
                return EntitlementSnapshot(status: .gracePeriod, productID: best.productID, expirationDate: best.expirationDate, willAutoRenew: willAutoRenew, verifiedAt: now)
            }
            if notExpired {
                return EntitlementSnapshot(status: .active, productID: best.productID, expirationDate: best.expirationDate, willAutoRenew: willAutoRenew, verifiedAt: now)
            }
        }
        if relevant.contains(where: { $0.revocationDate != nil }) || renewalState == .revoked || latestKnownTransaction?.revocationDate != nil {
            return EntitlementSnapshot(status: .revoked, productID: relevant.first?.productID ?? latestKnownTransaction?.productID, verifiedAt: now)
        }
        switch renewalState {
        case .inBillingRetryPeriod?:
            return EntitlementSnapshot(status: .billingRetry, productID: latestKnownTransaction?.productID, expirationDate: latestKnownTransaction?.expirationDate, willAutoRenew: willAutoRenew, verifiedAt: now)
        case .expired?:
            return EntitlementSnapshot(status: .expired, productID: latestKnownTransaction?.productID, expirationDate: latestKnownTransaction?.expirationDate, willAutoRenew: false, verifiedAt: now)
        default:
            if let latest = latestKnownTransaction {
                return EntitlementSnapshot(status: .expired, productID: latest.productID, expirationDate: latest.expirationDate, willAutoRenew: false, verifiedAt: now)
            }
            return .none(at: now)
        }
    }

    /// Whether a cached snapshot still grants Pro when StoreKit cannot be reached.
    /// Access lasts until the cached expiration; a subscription that was set to renew
    /// keeps working for `offlineGrace` after that, in case the renewal happened while
    /// the phone was offline.
    public static func cachedAccess(_ snapshot: EntitlementSnapshot?, now: Date, offlineGrace: TimeInterval = 3 * 86_400) -> Bool {
        guard let snapshot, snapshot.grantsPro else { return false }
        guard let expiration = snapshot.expirationDate else { return true }
        if now < expiration { return true }
        return snapshot.willAutoRenew == true && now < expiration.addingTimeInterval(offlineGrace)
    }
}

// MARK: - Rewarded unlock

/// Rewarded-ad unlocks of Pro analytics. Each ad presentation gets a token; a reward is
/// granted at most once per token, so a repeated callback cannot grant twice.
public struct RewardLedger: Codable, Equatable, Sendable {
    public static let unlockDuration: TimeInterval = 60 * 60
    public static let maximumUnlock: TimeInterval = 3 * 60 * 60
    public static let dailyLimit = 3

    public private(set) var unlockedUntil: Date?
    public private(set) var pendingToken: UUID?
    public private(set) var redeemedTokens: [UUID] = []
    public private(set) var grantDates: [Date] = []

    public init() {}

    public func isUnlocked(now: Date) -> Bool {
        (unlockedUntil ?? .distantPast) > now
    }

    public func remainingUnlock(now: Date) -> TimeInterval {
        max(0, (unlockedUntil ?? now).timeIntervalSince(now))
    }

    public func grantsToday(now: Date, calendar: Calendar = .current) -> Int {
        grantDates.filter { calendar.isDate($0, inSameDayAs: now) }.count
    }

    public func canEarnReward(now: Date, calendar: Calendar = .current) -> Bool {
        grantsToday(now: now, calendar: calendar) < Self.dailyLimit
    }

    /// Call right before showing a rewarded ad; pass the token to `redeem`.
    public mutating func beginPresentation() -> UUID {
        let token = UUID()
        pendingToken = token
        return token
    }

    /// Grants the reward for `token`. Returns `false` for an unknown, already used or
    /// over-limit token.
    @discardableResult
    public mutating func redeem(token: UUID, now: Date, calendar: Calendar = .current) -> Bool {
        guard token == pendingToken, !redeemedTokens.contains(token), canEarnReward(now: now, calendar: calendar) else {
            return false
        }
        pendingToken = nil
        redeemedTokens.append(token)
        if redeemedTokens.count > 50 { redeemedTokens.removeFirst(redeemedTokens.count - 50) }
        grantDates.append(now)
        grantDates = grantDates.filter { now.timeIntervalSince($0) < 7 * 86_400 }
        let base = max(now, unlockedUntil ?? now)
        unlockedUntil = min(base.addingTimeInterval(Self.unlockDuration), now.addingTimeInterval(Self.maximumUnlock))
        return true
    }

    public mutating func cancelPresentation() {
        pendingToken = nil
    }
}

/// Decides whether a feature is available.
public struct AccessContext: Equatable, Sendable {
    public var isPro: Bool
    public var rewardUnlockedUntil: Date?
    public var now: Date

    public init(isPro: Bool, rewardUnlockedUntil: Date? = nil, now: Date = Date()) {
        self.isPro = isPro
        self.rewardUnlockedUntil = rewardUnlockedUntil
        self.now = now
    }

    public func allows(_ feature: ProFeature) -> Bool {
        if isPro { return true }
        if feature.unlockableByReward, let until = rewardUnlockedUntil, until > now { return true }
        return false
    }
}

// MARK: - Ads

public enum AdPlacement: String, CaseIterable, Sendable {
    /// Banners on screens about past data, never on offer, driving or tracking screens.
    case insightsBanner, reportsBanner, activityBanner
    /// Shown only when the driver taps "Watch an ad".
    case rewardedAnalytics
}

public enum AdBlockReason: String, Equatable, Sendable {
    case pro, notConfigured, noConsent, driving, offerDecision, notUserInitiated, dailyLimit, tooSoon
}

/// Facts that decide whether an ad may be shown right now.
public struct AdContext: Equatable, Sendable {
    public var isPro: Bool
    /// The SDK is linked, initialized and has ad unit IDs for this build.
    public var adsAvailable: Bool
    /// UMP consent allows requesting ads.
    public var canRequestAds: Bool
    /// A mileage trip is being recorded (driving or on shift).
    public var isTripActive: Bool
    /// Time of the most recent offer analysis.
    public var lastOfferAnalysisAt: Date?
    /// An offer result, verification or entry screen is open.
    public var isOfferScreenOpen: Bool
    public var userInitiated: Bool
    public var now: Date

    public init(
        isPro: Bool, adsAvailable: Bool, canRequestAds: Bool, isTripActive: Bool, lastOfferAnalysisAt: Date?,
        isOfferScreenOpen: Bool, userInitiated: Bool = false, now: Date = Date()
    ) {
        self.isPro = isPro
        self.adsAvailable = adsAvailable
        self.canRequestAds = canRequestAds
        self.isTripActive = isTripActive
        self.lastOfferAnalysisAt = lastOfferAnalysisAt
        self.isOfferScreenOpen = isOfferScreenOpen
        self.userInitiated = userInitiated
        self.now = now
    }
}

public enum AdPolicy {
    /// No ads within this many seconds of an offer analysis: the driver may still be
    /// deciding.
    public static let offerQuietSeconds: TimeInterval = 180
    /// Minimum time between rewarded ads.
    public static let rewardedMinimumInterval: TimeInterval = 120

    /// `nil` = allowed.
    public static func blockReason(_ placement: AdPlacement, context: AdContext, ledger: RewardLedger, lastRewardedAt: Date?, calendar: Calendar = .current) -> AdBlockReason? {
        if context.isPro { return .pro }
        if !context.adsAvailable { return .notConfigured }
        if !context.canRequestAds { return .noConsent }
        if context.isTripActive { return .driving }
        if context.isOfferScreenOpen { return .offerDecision }
        if let last = context.lastOfferAnalysisAt, context.now.timeIntervalSince(last) < offerQuietSeconds { return .offerDecision }
        if placement == .rewardedAnalytics {
            if !context.userInitiated { return .notUserInitiated }
            if !ledger.canEarnReward(now: context.now, calendar: calendar) { return .dailyLimit }
            if let last = lastRewardedAt, context.now.timeIntervalSince(last) < rewardedMinimumInterval { return .tooSoon }
        }
        return nil
    }

    public static func explanation(_ reason: AdBlockReason) -> String {
        switch reason {
        case .pro: return "No ads with DashProfit Pro."
        case .notConfigured: return "Ads are not available in this build."
        case .noConsent: return "Ads need your consent choice first."
        case .driving: return "Ads are paused while a trip is being recorded."
        case .offerDecision: return "Ads are paused right after an offer check."
        case .notUserInitiated: return "Rewarded ads only play when you ask."
        case .dailyLimit: return "You've used today's \(RewardLedger.dailyLimit) rewarded unlocks. Try again tomorrow."
        case .tooSoon: return "Please wait a moment before watching another ad."
        }
    }
}
