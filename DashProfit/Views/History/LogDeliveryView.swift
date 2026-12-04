import DashProfitCore
import SwiftUI

/// Records what a delivery actually paid and took. These are the only numbers that count
/// as earnings, and restaurant waits recorded here teach DashProfit about each restaurant.
struct LogDeliveryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var offerID: UUID?
    var merchants: [String]

    @State private var pay: Decimal?
    @State private var minutes: Decimal?
    @State private var miles: Decimal?
    @State private var date = Date()
    @State private var note = ""
    @State private var merchantsText = ""
    @State private var waits: [String: Decimal] = [:]

    init(offerID: UUID? = nil, merchants: [String] = [], suggestedPay: Decimal? = nil, suggestedMiles: Decimal? = nil, suggestedMinutes: Decimal? = nil) {
        self.offerID = offerID
        self.merchants = merchants
        _pay = State(initialValue: suggestedPay)
        _miles = State(initialValue: suggestedMiles)
        _minutes = State(initialValue: suggestedMinutes)
    }

    private var merchantNames: [String] {
        if !merchants.isEmpty { return merchants }
        return merchantsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private var validation: String? {
        guard let pay, pay > 0 else { return "Enter the total you were actually paid (including tips)." }
        guard let minutes, minutes > 0, minutes <= 600 else { return "Enter how many minutes the delivery took." }
        if let miles, miles < 0 || miles > 500 { return "Miles look wrong." }
        return nil
    }

    var body: some View {
        NavigationStack {
            DPForm {
                Section {
                    OptionalDecimalField(title: "Actual pay", value: $pay, prefix: "$", placeholder: "0.00")
                    OptionalDecimalField(title: "Total time", value: $minutes, suffix: "min", placeholder: "0", fractionDigits: 0)
                    OptionalDecimalField(title: "Miles driven", value: $miles, suffix: "mi", placeholder: "optional", fractionDigits: 1)
                    DatePicker("Completed", selection: $date)
                } header: {
                    DPHeader("Actual results")
                } footer: {
                    Text("Pay is everything DoorDash paid for this delivery, including tips. Time is from accepting to the final drop-off.")
                }

                if merchants.isEmpty {
                    Section(dp: "Restaurant(s)") {
                        TextField("Names, separated by commas", text: $merchantsText)
                            .textInputAutocapitalization(.words)
                    }
                }

                if !merchantNames.isEmpty {
                    Section {
                        ForEach(merchantNames, id: \.self) { name in
                            OptionalDecimalField(
                                title: name,
                                value: Binding(get: { waits[name] }, set: { waits[name] = $0 }),
                                suffix: "min",
                                placeholder: "wait",
                                fractionDigits: 0
                            )
                        }
                    } header: {
                        DPHeader("Wait at the restaurant")
                    } footer: {
                        Text("From arriving to having the order. Optional, but it is how DashProfit learns which restaurants are slow.")
                    }
                }

                Section(dp: "Note") {
                    TextField("Optional", text: $note, axis: .vertical)
                }
            }
            .navigationTitle("Log Delivery")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(validation != nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let validation {
                    Text(validation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(8)
                }
            }
        }
    }

    private func save() {
        guard validation == nil, let pay, let minutes else { return }
        let waitList = merchantNames.compactMap { name -> (name: String, minutes: Decimal)? in
            guard let wait = waits[name], wait >= 0, wait <= 180 else { return nil }
            return (name: name, minutes: wait)
        }
        model.logDelivery(
            offerID: offerID, date: date, merchantNames: merchantNames, actualPay: pay,
            actualMinutes: minutes, actualMiles: miles, waits: waitList, note: note
        )
        dismiss()
    }
}
