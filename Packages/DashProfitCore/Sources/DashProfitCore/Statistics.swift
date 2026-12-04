import Foundation

/// What the driver did with an offer (optional, recorded by the driver).
public enum UserDecision: String, Codable, CaseIterable, Sendable {
    case accepted, declined

    public var title: String { rawValue.capitalized }
}

/// Minimal view of an analyzed offer for statistics (decoupled from storage).
public struct OfferSummary: Equatable, Sendable {
    public var date: Date
    public var verdict: Verdict?
    public var payout: Decimal?
    public var miles: Decimal?
    public var userDecision: UserDecision?

    public init(date: Date, verdict: Verdict?, payout: Decimal?, miles: Decimal?, userDecision: UserDecision?) {
        self.date = date
        self.verdict = verdict
        self.payout = payout
        self.miles = miles
        self.userDecision = userDecision
    }
}

/// A delivery the driver actually completed and recorded.
public struct DeliverySummary: Equatable, Sendable {
    public var date: Date
    public var actualPay: Decimal
    public var actualMinutes: Decimal
    public var actualMiles: Decimal?
    /// Deliveries covered by this entry (an earnings summary can cover several).
    public var count: Int

    public init(date: Date, actualPay: Decimal, actualMinutes: Decimal, actualMiles: Decimal?, count: Int = 1) {
        self.date = date
        self.actualPay = actualPay
        self.actualMinutes = actualMinutes
        self.actualMiles = actualMiles
        self.count = max(1, count)
    }
}

/// Statistics keep **analyzed offers** (what DoorDash offered) strictly separate from
/// **actual earnings** (deliveries the driver recorded as completed).
public struct StatisticsReport: Equatable, Sendable {
    public struct OfferStats: Equatable, Sendable {
        public var analyzed = 0
        public var accept = 0
        public var consider = 0
        public var decline = 0
        public var needsVerification = 0
        /// Total offered payout / total advertised miles across analyzed offers.
        public var averagePayoutPerMile: Decimal?
        public var averagePayout: Decimal?
        public var averageMiles: Decimal?
        public var userAccepted = 0
        public var userDeclined = 0
        /// Share of recorded decisions that matched the recommendation (accept↔ACCEPT, decline↔DECLINE).
        public var agreementRate: Double?
    }

    public struct EarningsStats: Equatable, Sendable {
        public var completedDeliveries = 0
        public var totalPay: Decimal = 0
        public var totalMinutes: Decimal = 0
        public var recordedMiles: Decimal = 0
        public var hourly: Decimal?
        public var payPerMile: Decimal?
        /// recordedMiles × vehicle cost per mile.
        public var estimatedVehicleExpenses: Decimal = 0
        public var estimatedNet: Decimal = 0
        public var estimatedNetHourly: Decimal?
    }

    public var offers = OfferStats()
    public var earnings = EarningsStats()
}

public enum StatisticsCalculator {
    public static func report(
        offers: [OfferSummary],
        deliveries: [DeliverySummary],
        vehicleCostPerMile: Decimal,
        since: Date? = nil
    ) -> StatisticsReport {
        let offerSet = since.map { s in offers.filter { $0.date >= s } } ?? offers
        let deliverySet = since.map { s in deliveries.filter { $0.date >= s } } ?? deliveries
        var report = StatisticsReport()

        var o = StatisticsReport.OfferStats()
        o.analyzed = offerSet.count
        var payoutSum: Decimal = 0
        var milesSum: Decimal = 0
        var pairCount = 0
        var decisions = 0
        var agreements = 0
        for offer in offerSet {
            switch offer.verdict {
            case .accept?: o.accept += 1
            case .consider?: o.consider += 1
            case .decline?: o.decline += 1
            case nil: o.needsVerification += 1
            }
            if let p = offer.payout, let m = offer.miles, p > 0, m > 0 {
                payoutSum += p
                milesSum += m
                pairCount += 1
            }
            if let decision = offer.userDecision {
                if decision == .accepted { o.userAccepted += 1 } else { o.userDeclined += 1 }
                if let verdict = offer.verdict, verdict != .consider {
                    decisions += 1
                    if (verdict == .accept && decision == .accepted) || (verdict == .decline && decision == .declined) {
                        agreements += 1
                    }
                }
            }
        }
        if milesSum > 0 { o.averagePayoutPerMile = DecimalMath.round(payoutSum / milesSum, scale: 2) }
        if pairCount > 0 {
            o.averagePayout = DecimalMath.round(payoutSum / Decimal(pairCount), scale: 2)
            o.averageMiles = DecimalMath.round(milesSum / Decimal(pairCount), scale: 2)
        }
        if decisions > 0 { o.agreementRate = Double(agreements) / Double(decisions) }
        report.offers = o

        var e = StatisticsReport.EarningsStats()
        e.completedDeliveries = deliverySet.reduce(0) { $0 + $1.count }
        e.totalPay = deliverySet.reduce(0) { $0 + $1.actualPay }
        e.totalMinutes = deliverySet.reduce(0) { $0 + max(0, $1.actualMinutes) }
        // Hourly only uses entries that have a time, so entries without one don't inflate it.
        let payWithMinutes = deliverySet.filter { $0.actualMinutes > 0 }.reduce(Decimal(0)) { $0 + $1.actualPay }
        e.recordedMiles = deliverySet.reduce(0) { $0 + max(0, $1.actualMiles ?? 0) }
        e.estimatedVehicleExpenses = DecimalMath.round(e.recordedMiles * max(0, vehicleCostPerMile), scale: 2)
        e.estimatedNet = e.totalPay - e.estimatedVehicleExpenses
        if e.totalMinutes > 0 {
            let netWithMinutes = payWithMinutes * e.estimatedNet / max(e.totalPay, dec("0.01"))
            e.hourly = DecimalMath.round(payWithMinutes * 60 / e.totalMinutes, scale: 2)
            e.estimatedNetHourly = DecimalMath.round((e.totalPay > 0 ? netWithMinutes : e.estimatedNet) * 60 / e.totalMinutes, scale: 2)
        }
        if e.recordedMiles > 0 { e.payPerMile = DecimalMath.round(e.totalPay / e.recordedMiles, scale: 2) }
        report.earnings = e
        return report
    }
}
