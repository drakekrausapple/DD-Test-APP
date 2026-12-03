import Foundation

/// Estimates total minutes for an offer without double counting.
///
/// * If the offer shows its own time estimate (minutes or "Deliver by"), that covers
///   driving, the platform's expected wait and drop-off. DashProfit only adds the
///   *extra* wait it has learned for slow restaurants (history minus default) and the
///   repositioning time, which the offer never includes.
/// * Otherwise the time is built from parts: driving at the configured average speed,
///   pickup overhead and wait per pickup (or shopping and checkout), drop-off per
///   delivery, plus repositioning.
public enum TimeEstimator {
    public struct WaitInfo: Equatable, Sendable {
        public var perPickup: [Decimal]
        public var usedDefaults: Bool
        public var avoidedMerchants: [String]
    }

    public static func waits(offer: Offer, settings: DecisionSettings, restaurants: RestaurantKnowledge) -> WaitInfo {
        let pickups = offer.effectivePickupCount
        var waits: [Decimal] = []
        var usedDefaults = false
        var avoided: [String] = []
        for index in 0..<pickups {
            if index < offer.merchants.count, let insight = restaurants.insight(for: offer.merchants[index]) {
                waits.append(max(0, insight.expectedWait))
                if !insight.hasInformedWait { usedDefaults = true }
                if insight.isAvoided { avoided.append(offer.merchants[index]) }
            } else {
                waits.append(max(0, settings.defaultRestaurantWaitMinutes))
                usedDefaults = true
            }
        }
        return WaitInfo(perPickup: waits, usedDefaults: usedDefaults, avoidedMerchants: avoided)
    }

    public static func estimate(
        offer: Offer,
        miles: Decimal,
        repositionMiles: Decimal?,
        waits: WaitInfo,
        settings: DecisionSettings
    ) -> TimeEstimate {
        let speed = settings.averageSpeedMph > 0 ? settings.averageSpeedMph : 24
        let driving = miles * 60 / speed
        var components: [TimeComponent] = []
        var usedOfferTime = false

        // Offer-provided time is used only when it is plausible (not shorter than half of
        // the pure driving time at the configured speed, and under 5 hours).
        if let shown = offer.displayedMinutes, shown > 0, shown <= 300, shown >= driving / 2 {
            usedOfferTime = true
            components.append(TimeComponent(kind: .offerEstimate, minutes: shown, fromOffer: true))
            if !offer.isShopping {
                let extra = waits.perPickup.reduce(Decimal(0)) { $0 + max(0, $1 - settings.defaultRestaurantWaitMinutes) }
                if extra > 0 {
                    components.append(TimeComponent(kind: .extraRestaurantWait, minutes: extra, fromOffer: false))
                }
            }
        } else {
            components.append(TimeComponent(kind: .driving, minutes: driving, fromOffer: false))
            let pickups = Decimal(offer.effectivePickupCount)
            components.append(TimeComponent(kind: .pickupOverhead, minutes: pickups * max(0, settings.pickupOverheadMinutes), fromOffer: false))
            if offer.isShopping {
                let items = Decimal(offer.shoppingItemCount ?? settings.shoppingAssumedItems)
                let shopping = max(0, settings.shoppingBaseMinutes) + items * max(0, settings.shoppingMinutesPerItem)
                components.append(TimeComponent(kind: .shopping, minutes: shopping, fromOffer: false))
                components.append(TimeComponent(kind: .checkout, minutes: max(0, settings.shoppingCheckoutMinutes), fromOffer: false))
            } else {
                let wait = waits.perPickup.reduce(Decimal(0), +)
                components.append(TimeComponent(kind: .restaurantWait, minutes: wait, fromOffer: false))
            }
            let dropoffs = Decimal(offer.effectiveDropoffCount)
            components.append(TimeComponent(kind: .dropoff, minutes: dropoffs * max(0, settings.dropoffMinutes), fromOffer: false))
        }

        if let repositionMiles, repositionMiles > 0 {
            components.append(TimeComponent(kind: .repositioning, minutes: repositionMiles * 60 / speed, fromOffer: false))
        }

        let reliability: Reliability
        if usedOfferTime {
            reliability = .high
        } else if offer.isShopping && offer.shoppingItemCount == nil {
            reliability = .low
        } else {
            reliability = .medium
        }
        return TimeEstimate(components: components, usedOfferTime: usedOfferTime, usedDefaultWaits: waits.usedDefaults, reliability: reliability)
    }
}
