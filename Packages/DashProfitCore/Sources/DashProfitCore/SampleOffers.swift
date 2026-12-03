import Foundation

/// A sample offer with the recommendation DashProfit is expected to produce under
/// `SampleOffers.settings()`. Used by unit tests, the CLI, the docs table and the
/// in-app "Try a sample offer" screen.
public struct SampleOffer: Sendable {
    public let id: String
    public let title: String
    public let offer: Offer
    /// `nil` means a verification request is expected.
    public let expectedVerdict: Verdict?
    public let note: String
}

public enum SampleOffers {
    // Fixed identifiers so samples are reproducible.
    public static let midtownID = UUID(uuidString: "6F1D2C3B-0000-4000-8000-000000000001")!
    public static let elkGroveID = UUID(uuidString: "6F1D2C3B-0000-4000-8000-000000000002")!
    public static let folsomID = UUID(uuidString: "6F1D2C3B-0000-4000-8000-000000000003")!

    /// Demo areas used by the samples (the app never adds them to a driver's settings).
    public static let demoAreas: [DeliveryArea] = [
        DeliveryArea(id: midtownID, name: "Midtown", kind: .preferred, keywords: ["midtown", "downtown", "95816"]),
        DeliveryArea(id: elkGroveID, name: "Elk Grove", kind: .outlying, keywords: ["elk grove", "95757"], returnMiles: 5),
        DeliveryArea(id: folsomID, name: "Folsom", kind: .outlying, keywords: ["folsom", "95630"], returnMiles: 3),
    ]

    /// Default settings plus the demo areas.
    public static func settings(base: DecisionSettings = .default) -> DecisionSettings {
        var settings = base
        let existing = Set(settings.returnTrip.areas.map(\.id))
        settings.returnTrip.areas += demoAreas.filter { !existing.contains($0.id) }
        return settings
    }

    public static let all: [SampleOffer] = [
        SampleOffer(
            id: "excellent-short",
            title: "Short, well-paid single order",
            offer: Offer(payout: dec("9.50"), miles: dec("4.0"), merchants: ["Chipotle"], displayedMinutes: 20,
                         destinationText: "Midtown", source: .sample),
            expectedVerdict: .accept,
            note: "$2.38/mi, ends in a preferred area."
        ),
        SampleOffer(
            id: "low-per-mile",
            title: "Low pay for the distance",
            offer: Offer(payout: dec("5.50"), miles: dec("7.0"), merchants: ["McDonald's"], displayedMinutes: 32, source: .sample),
            expectedVerdict: .decline,
            note: "$0.79/mi fails the $1.50/mi hard requirement."
        ),
        SampleOffer(
            id: "below-min-payout",
            title: "Tiny payout",
            offer: Offer(payout: dec("4.00"), miles: dec("1.2"), merchants: ["Starbucks"], displayedMinutes: 12, source: .sample),
            expectedVerdict: .decline,
            note: "$3.33/mi, but below the $5.00 minimum payout."
        ),
        SampleOffer(
            id: "exactly-1-50",
            title: "Exactly $1.50 per mile",
            offer: Offer(payout: dec("4.65"), miles: dec("3.1"), merchants: ["Subway"], displayedMinutes: 18, source: .sample),
            expectedVerdict: .decline,
            note: "Passes the $1.50/mi requirement exactly (no rounding error) but $4.65 is below the $5 minimum."
        ),
        SampleOffer(
            id: "exactly-1-50-larger",
            title: "Exactly $1.50 per mile, larger order",
            offer: Offer(payout: dec("9.00"), miles: dec("6.0"), merchants: ["Panera Bread"], displayedMinutes: 26,
                         destinationText: "Midtown", source: .sample),
            expectedVerdict: .consider,
            note: "Meets the minimum exactly (no rounding error) and ends in a preferred area: marginal."
        ),
        SampleOffer(
            id: "just-under-1-50",
            title: "One cent under $1.50 per mile",
            offer: Offer(payout: dec("8.99"), miles: dec("6.0"), merchants: ["Panera Bread"], displayedMinutes: 26,
                         destinationText: "Midtown", source: .sample),
            expectedVerdict: .decline,
            note: "$1.4983/mi is shown as $1.49/mi and fails the hard requirement despite the good destination."
        ),
        SampleOffer(
            id: "very-short",
            title: "Very short delivery",
            offer: Offer(payout: dec("6.25"), miles: dec("0.8"), merchants: ["Jersey Mike's"], displayedMinutes: 11, source: .sample),
            expectedVerdict: .accept,
            note: "$7.81/mi and a quick trip."
        ),
        SampleOffer(
            id: "stacked-double",
            title: "Stacked order, two restaurants",
            offer: Offer(payout: dec("18.50"), miles: dec("7.4"), merchants: ["Panda Express", "Taco Bell"],
                         pickupCount: 2, dropoffCount: 2, displayedMinutes: 38, source: .sample),
            expectedVerdict: .accept,
            note: "Evaluated as one job: combined payout, mileage and time."
        ),
        SampleOffer(
            id: "stacked-mediocre",
            title: "Stacked order, mediocre pay",
            offer: Offer(payout: dec("14.75"), miles: dec("8.2"), merchants: ["Panda Express", "Taco Bell"],
                         pickupCount: 2, dropoffCount: 2, displayedMinutes: 42, source: .sample),
            expectedVerdict: .consider,
            note: "$1.80/mi looks fine, but two stops and ~47 minutes make it marginal."
        ),
        SampleOffer(
            id: "shopping-large",
            title: "Shop & deliver, 25 items",
            offer: Offer(payout: dec("16.00"), miles: dec("5.5"), merchants: ["Safeway"], isShopping: true,
                         shoppingItemCount: 25, source: .sample),
            expectedVerdict: .consider,
            note: "Good per mile, but shopping time drags the hourly rate down."
        ),
        SampleOffer(
            id: "high-pay-poor-hourly",
            title: "High payout, poor hourly",
            offer: Offer(payout: dec("22.00"), miles: dec("9.0"), merchants: ["Costco"], isShopping: true,
                         shoppingItemCount: 60, source: .sample),
            expectedVerdict: .consider,
            note: "$2.44/mi looks great, but ~2 hours of work pays under $10/hr: never ACCEPT (DECLINE if the hourly hard limit is on)."
        ),
        SampleOffer(
            id: "long-distance",
            title: "Long-distance delivery",
            offer: Offer(payout: dec("28.00"), miles: dec("16.5"), merchants: ["Olive Garden"], displayedMinutes: 45, source: .sample),
            expectedVerdict: .consider,
            note: "$1.70/mi beyond the 10 mi preferred maximum, likely long return."
        ),
        SampleOffer(
            id: "outlying-destination",
            title: "$2/mi offer ending far from restaurants",
            offer: Offer(payout: dec("12.00"), miles: dec("6.0"), merchants: ["Chick-fil-A"], displayedMinutes: 22,
                         destinationText: "Elk Grove", source: .sample),
            expectedVerdict: .decline,
            note: "$2.00/mi advertised, but only $1.09/mi after the 5 mi return from an outlying area."
        ),
        SampleOffer(
            id: "effective-cap",
            title: "Strong offer capped by its return trip",
            offer: Offer(payout: dec("10.00"), miles: dec("4.0"), merchants: ["Raising Cane's"], displayedMinutes: 12,
                         destinationText: "Folsom", source: .sample),
            expectedVerdict: .consider,
            note: "Scores as ACCEPT, but $1.43/mi after a reliable 3 mi return is below $1.50/mi, so it is capped at CONSIDER."
        ),
        SampleOffer(
            id: "add-on",
            title: "Add-on during an active delivery",
            offer: Offer(payout: dec("5.75"), miles: dec("1.3"), merchants: ["Wingstop"], displayedMinutes: 10, isAddOn: true, source: .sample),
            expectedVerdict: .accept,
            note: "Evaluated on the added pay and added miles."
        ),
        SampleOffer(
            id: "unreadable-miles",
            title: "Mileage not readable",
            offer: Offer(payout: dec("8.25"), miles: nil, merchants: ["Five Guys"],
                         fieldConfidence: FieldConfidence([.payout: 0.95, .miles: 0]), source: .importedScreenshot),
            expectedVerdict: nil,
            note: "No recommendation without mileage: a verification request is shown."
        ),
    ]
}
