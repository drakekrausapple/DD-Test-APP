import DashProfitCore
import Foundation
import SwiftData

// Money and distances are stored as integer cents / hundredths so nothing is ever
// rounded through floating point. The complete analysis is kept as JSON so the
// detail screen can show exactly what the engine computed at the time.

@Model
final class OfferRecord {
    @Attribute(.unique) var id: UUID
    var date: Date
    var sourceRaw: String
    /// "accept" / "consider" / "decline", or nil when verification was needed.
    var verdictRaw: String?
    var headline: String
    var score: Int?
    var payoutCents: Int?
    var milesHundredths: Int?
    var merchantSummary: String
    var fingerprint: String
    var analysisData: Data
    /// What the driver says they did (DashProfit never acts in the DoorDash app).
    var userDecisionRaw: String?
    /// Downscaled screenshot file name, only when "Keep Screenshots" is on.
    var screenshotFileName: String?
    /// Recognized text, kept for the verification screen (only for screen captures).
    var recognizedText: String?

    init(analysis: OfferAnalysis, recognizedText: String? = nil, screenshotFileName: String? = nil) {
        id = analysis.id
        date = analysis.evaluatedAt
        sourceRaw = analysis.offer.source.rawValue
        verdictRaw = analysis.verdict?.rawValue
        headline = analysis.headline
        score = analysis.score?.score
        payoutCents = analysis.offer.payout.map(DecimalMath.cents)
        milesHundredths = analysis.offer.miles.map(DecimalMath.hundredths)
        merchantSummary = analysis.offer.merchantSummary
        fingerprint = analysis.fingerprint
        analysisData = (try? JSONEncoder().encode(analysis)) ?? Data()
        self.recognizedText = recognizedText
        self.screenshotFileName = screenshotFileName
    }

    /// Replaces the stored analysis (after verification or a settings re-check).
    func update(with analysis: OfferAnalysis) {
        date = analysis.evaluatedAt
        verdictRaw = analysis.verdict?.rawValue
        headline = analysis.headline
        score = analysis.score?.score
        payoutCents = analysis.offer.payout.map(DecimalMath.cents)
        milesHundredths = analysis.offer.miles.map(DecimalMath.hundredths)
        merchantSummary = analysis.offer.merchantSummary
        fingerprint = analysis.fingerprint
        analysisData = (try? JSONEncoder().encode(analysis)) ?? analysisData
    }

    var analysis: OfferAnalysis? { try? JSONDecoder().decode(OfferAnalysis.self, from: analysisData) }
    var verdict: Verdict? { verdictRaw.flatMap(Verdict.init(rawValue:)) }
    var source: CaptureSource { CaptureSource(rawValue: sourceRaw) ?? .manual }
    var payout: Decimal? { payoutCents.map(DecimalMath.fromCents) }
    var miles: Decimal? { milesHundredths.map(DecimalMath.fromHundredths) }

    var userDecision: UserDecision? {
        get { userDecisionRaw.flatMap(UserDecision.init(rawValue:)) }
        set { userDecisionRaw = newValue?.rawValue }
    }

    var summary: OfferSummary {
        OfferSummary(date: date, verdict: verdict, payout: payout, miles: miles, userDecision: userDecision)
    }
}

/// A delivery the driver completed and logged with actual values. These are the only
/// numbers that count as earnings.
@Model
final class DeliveryRecord {
    @Attribute(.unique) var id: UUID
    var date: Date
    var offerID: UUID?
    /// Merchant display names joined by "\n".
    var merchantNamesText: String
    var actualPayCents: Int
    /// Minutes from accepting to the final drop-off, in hundredths of a minute.
    var actualMinutesHundredths: Int
    var actualMilesHundredths: Int?
    var note: String
    // Added with earnings tracking. All optional so existing stores migrate automatically.
    /// `PlatformRef.key`; nil = DoorDash (everything logged before platforms existed).
    var platformKey: String?
    /// Part of the pay that was tips.
    var tipCents: Int?
    /// Number of deliveries this entry covers; nil = 1.
    var deliveryCountRaw: Int?
    /// Where the driver was when logging it (for historical hotspots).
    var latitude: Double?
    var longitude: Double?
    var timeZoneID: String?

    init(id: UUID = UUID(), date: Date, offerID: UUID?, merchantNames: [String], actualPay: Decimal, actualMinutes: Decimal, actualMiles: Decimal?, note: String = "") {
        self.id = id
        self.date = date
        self.offerID = offerID
        merchantNamesText = merchantNames.joined(separator: "\n")
        actualPayCents = DecimalMath.cents(actualPay)
        actualMinutesHundredths = DecimalMath.hundredths(actualMinutes)
        actualMilesHundredths = actualMiles.map(DecimalMath.hundredths)
        self.note = note
        timeZoneID = TimeZone.current.identifier
    }

    var platform: PlatformRef {
        get { PlatformRef(key: platformKey) }
        set { platformKey = newValue.key }
    }

    var tips: Decimal? { tipCents.map(DecimalMath.fromCents) }
    var deliveryCount: Int { max(1, deliveryCountRaw ?? 1) }

    var location: GeoPoint? {
        guard let latitude, let longitude else { return nil }
        let point = GeoPoint(latitude: latitude, longitude: longitude)
        return point.isValid ? point : nil
    }

    var timeZone: TimeZone? { timeZoneID.flatMap(TimeZone.init(identifier:)) }

    /// For the profit engine. `waitMinutes` comes from the waits recorded with it.
    func fact(waitMinutes: Decimal? = nil) -> EarningFact {
        EarningFact(
            id: id, date: date, platform: platform, pay: actualPay, tips: tips, deliveryCount: deliveryCount,
            minutes: actualMinutes > 0 ? actualMinutes : nil, miles: actualMiles, merchants: merchantNames,
            waitMinutes: waitMinutes, location: location, timeZone: timeZone, offerID: offerID
        )
    }

    var merchantNames: [String] { merchantNamesText.split(separator: "\n").map(String.init) }
    var actualPay: Decimal { DecimalMath.fromCents(actualPayCents) }
    var actualMinutes: Decimal { DecimalMath.fromHundredths(actualMinutesHundredths) }
    var actualMiles: Decimal? { actualMilesHundredths.map(DecimalMath.fromHundredths) }

    var summary: DeliverySummary {
        DeliverySummary(date: date, actualPay: actualPay, actualMinutes: actualMinutes, actualMiles: actualMiles, count: deliveryCount)
    }

    var outcome: DeliveryOutcome {
        DeliveryOutcome(
            merchantKeys: merchantNames.map(MerchantName.key), actualPay: actualPay,
            actualMinutes: actualMinutes, actualMiles: actualMiles, date: date
        )
    }
}

/// A measured wait at a restaurant (arrival to food in hand).
@Model
final class WaitRecord {
    @Attribute(.unique) var id: UUID
    var merchantKey: String
    var displayName: String
    var minutesHundredths: Int
    var date: Date
    var deliveryID: UUID?

    init(id: UUID = UUID(), merchantName: String, minutes: Decimal, date: Date, deliveryID: UUID? = nil) {
        self.id = id
        merchantKey = MerchantName.key(merchantName)
        displayName = merchantName
        minutesHundredths = DecimalMath.hundredths(minutes)
        self.date = date
        self.deliveryID = deliveryID
    }

    var minutes: Decimal { DecimalMath.fromHundredths(minutesHundredths) }
    var sample: WaitSample { WaitSample(merchantKey: merchantKey, minutes: minutes, date: date) }
}

/// The driver's own rating of a restaurant.
@Model
final class RestaurantRecord {
    @Attribute(.unique) var key: String
    var displayName: String
    var ratingRaw: String
    var note: String

    init(name: String, rating: RestaurantRating, note: String = "") {
        key = MerchantName.key(name)
        displayName = name
        ratingRaw = rating.rawValue
        self.note = note
    }

    var rating: RestaurantRating {
        get { RestaurantRating(rawValue: ratingRaw) ?? .unrated }
        set { ratingRaw = newValue.rawValue }
    }
}
