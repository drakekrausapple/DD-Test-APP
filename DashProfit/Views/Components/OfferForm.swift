import DashProfitCore
import SwiftUI

/// Editable offer values shared by manual entry and verification.
struct OfferDraft: Equatable {
    var payout: Decimal?
    var miles: Decimal?
    var minutes: Decimal?
    var merchantsText = ""
    var pickups = 1
    var dropoffs = 1
    var isShopping = false
    var itemsText = ""
    var isAddOn = false
    var destinationText = ""
    var areaID: UUID?
    var source: CaptureSource
    var destinationLocation: GeoPoint?

    init(source: CaptureSource) {
        self.source = source
    }

    init(offer: Offer) {
        payout = offer.payout
        miles = offer.miles
        minutes = offer.displayedMinutes
        merchantsText = offer.merchants.joined(separator: ", ")
        pickups = offer.effectivePickupCount
        dropoffs = offer.effectiveDropoffCount
        isShopping = offer.isShopping
        itemsText = offer.shoppingItemCount.map(String.init) ?? ""
        isAddOn = offer.isAddOn
        destinationText = offer.destinationText ?? ""
        areaID = offer.destinationAreaID
        source = offer.source
        destinationLocation = offer.destinationLocation
    }

    var merchants: [String] {
        merchantsText
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var validationMessage: String? {
        guard let payout, payout > 0 else { return "Enter the guaranteed payout." }
        guard payout <= OfferEvaluator.maximumPlausiblePayout else { return "That payout looks too large." }
        guard let miles, miles > 0 else { return "Enter the total miles." }
        guard miles <= OfferEvaluator.maximumPlausibleMiles else { return "That mileage looks too large." }
        if let minutes, minutes <= 0 || minutes > 300 { return "Minutes should be between 1 and 300, or empty." }
        return nil
    }

    func makeOffer() -> Offer {
        let destination = destinationText.trimmingCharacters(in: .whitespaces)
        return Offer(
            payout: payout,
            miles: miles,
            merchants: merchants,
            pickupCount: max(pickups, merchants.count, 1),
            dropoffCount: max(dropoffs, 1),
            displayedMinutes: minutes,
            isShopping: isShopping,
            shoppingItemCount: isShopping ? Int(itemsText.trimmingCharacters(in: .whitespaces)) : nil,
            isAddOn: isAddOn,
            destinationText: destination.isEmpty ? nil : destination,
            destinationLocation: destinationLocation,
            destinationAreaID: areaID,
            fieldConfidence: .certain,
            source: source
        )
    }
}

struct OfferFormSections: View {
    @Binding var draft: OfferDraft
    var areas: [DeliveryArea]
    var lowConfidence: Set<OfferField> = []

    var body: some View {
        Section {
            OptionalDecimalField(title: "Payout", value: $draft.payout, prefix: "$", placeholder: "0.00", highlight: lowConfidence.contains(.payout))
            OptionalDecimalField(title: "Total miles", value: $draft.miles, suffix: "mi", placeholder: "0.0", fractionDigits: 1, highlight: lowConfidence.contains(.miles))
            OptionalDecimalField(title: "Offer's minutes", value: $draft.minutes, suffix: "min", placeholder: "optional", fractionDigits: 0, highlight: lowConfidence.contains(.time))
        } header: {
            DPHeader("Offer")
        } footer: {
            Text("Use the guaranteed amount shown on the offer. DashProfit never assumes extra tips.")
        }

        Section(dp: "Pickup and drop-off") {
            TextField("Restaurant(s), separated by commas", text: $draft.merchantsText)
                .textInputAutocapitalization(.words)
            Stepper("Pickups: \(draft.pickups)", value: $draft.pickups, in: 1...6)
            Stepper("Drop-offs: \(draft.dropoffs)", value: $draft.dropoffs, in: 1...8)
            Toggle("Add-on to current order", isOn: $draft.isAddOn)
        }

        Section(dp: "Shopping") {
            Toggle("Shopping order", isOn: $draft.isShopping)
            if draft.isShopping {
                TextField("Number of items (optional)", text: $draft.itemsText)
                    .keyboardType(.numberPad)
            }
        }

        Section {
            TextField("Destination (city, neighborhood or ZIP)", text: $draft.destinationText)
                .textInputAutocapitalization(.words)
            if !areas.isEmpty {
                Picker("Ends in area", selection: $draft.areaID) {
                    Text("Match automatically").tag(UUID?.none)
                    ForEach(areas) { area in
                        Text("\(area.name) (\(area.kind == .preferred ? "preferred" : "outlying"))").tag(UUID?.some(area.id))
                    }
                }
            }
        } header: {
            DPHeader("Destination")
        } footer: {
            Text("Used to estimate the drive back to a busy area after the drop-off.")
        }
    }
}
