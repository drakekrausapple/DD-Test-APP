import DashProfitCore
import SwiftUI

/// Log or edit earnings from any platform. Every number is typed by the driver;
/// DashProfit never reads them from a delivery platform.
struct LogEarningsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var recordID: UUID?

    @State private var platform: PlatformRef = .doordash
    @State private var pay: Decimal?
    @State private var tips: Decimal?
    @State private var deliveries = 1
    @State private var minutes: Decimal?
    @State private var miles: Decimal?
    @State private var date = Date()
    @State private var merchantsText = ""
    @State private var note = ""
    @State private var loaded = false
    @State private var duplicate: DeliveryRecord?
    @State private var confirmDelete = false

    init(recordID: UUID? = nil) {
        self.recordID = recordID
    }

    private var isEditing: Bool { recordID != nil }

    private var merchants: [String] {
        merchantsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private var input: ProfitRepository.EarningInput {
        ProfitRepository.EarningInput(
            date: date, platform: platform, pay: pay ?? 0, tips: tips, deliveryCount: deliveries,
            minutes: minutes, miles: miles, merchants: merchants, note: note, location: nil
        )
    }

    private var validation: String? {
        if let error = ProfitRepository.validate(input) { return error.localizedDescription }
        if let minutes, minutes < 0 || minutes > 1440 { return "Active time must be between 0 and 1,440 minutes." }
        if let miles, miles < 0 || miles > 2000 { return "Miles look wrong." }
        return nil
    }

    var body: some View {
        NavigationStack {
            DPForm {
                Section(dp: "Platform") {
                    Picker("Platform", selection: $platform) {
                        ForEach(choices) { choice in
                            Label(choice.displayName, systemImage: choice.platform.symbol).tag(choice)
                        }
                    }
                }

                Section {
                    OptionalDecimalField(title: "Total pay", value: $pay, prefix: "$", placeholder: "0.00")
                    OptionalDecimalField(title: "Tips included", value: $tips, prefix: "$", placeholder: "optional")
                    Stepper(value: $deliveries, in: 1...200) {
                        HStack {
                            Text("Deliveries")
                            Spacer()
                            Text("\(deliveries)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    DatePicker("Date", selection: $date)
                } header: {
                    DPHeader("What you were paid")
                } footer: {
                    Text("Enter the total exactly as the platform paid it, including tips. One entry can cover a single delivery or a whole shift.")
                }

                Section {
                    OptionalDecimalField(title: "Active time", value: $minutes, suffix: "min", placeholder: "optional", fractionDigits: 0)
                    OptionalDecimalField(title: "Miles", value: $miles, suffix: "mi", placeholder: "optional", fractionDigits: 1)
                } header: {
                    DPHeader("Time and miles")
                } footer: {
                    Text("Optional. On days with tracked business trips, tracked miles and trip time are used instead, so nothing is counted twice.")
                }

                Section(dp: "Restaurants or stores") {
                    TextField("Optional, separated by commas", text: $merchantsText)
                        .textInputAutocapitalization(.words)
                }

                Section(dp: "Note") {
                    TextField("Optional", text: $note, axis: .vertical)
                }

                if isEditing {
                    Section {
                        Button("Delete Entry", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Earnings" : "Log Earnings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { attemptSave() }
                        .disabled(validation != nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let validation, pay != nil {
                    Text(validation)
                        .font(.caption)
                        .foregroundStyle(Theme.consider)
                        .padding(8)
                }
            }
            .confirmationDialog(
                "Already logged?",
                isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } }),
                titleVisibility: .visible,
                presenting: duplicate
            ) { _ in
                Button("Save Anyway") { save() }
                Button("Cancel", role: .cancel) {}
            } message: { existing in
                Text("You logged \(Fmt.money(existing.actualPay)) from \(existing.platform.displayName) at \(existing.date.shortTime). Save this as a separate entry?")
            }
            .confirmationDialog("Delete this entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete() }
            }
            .onAppear(perform: load)
        }
    }

    private var choices: [PlatformRef] {
        var list = model.profitSettings.platformChoices
        if !list.contains(platform) { list.append(platform) }
        return list
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let recordID, let record = model.profit.delivery(id: recordID) else {
            platform = model.profitSettings.defaultPlatform
            return
        }
        platform = record.platform
        pay = record.actualPay
        tips = record.tips
        deliveries = record.deliveryCount
        minutes = record.actualMinutes > 0 ? record.actualMinutes : nil
        miles = record.actualMiles
        date = record.date
        merchantsText = record.merchantNames.joined(separator: ", ")
        note = record.note
    }

    private func attemptSave() {
        guard validation == nil else { return }
        if let existing = model.profit.likelyDuplicate(of: input, excluding: recordID) {
            duplicate = existing
        } else {
            save()
        }
    }

    private func save() {
        guard validation == nil else { return }
        if let recordID, let record = model.profit.delivery(id: recordID) {
            var updated = input
            updated.location = record.location
            do {
                try model.profit.update(record, with: updated)
                model.rebuildKnowledge()
                Haptics.tap()
                dismiss()
            } catch {
                model.banner = Banner(style: .error, message: error.localizedDescription)
            }
        } else if model.logEarning(input) {
            Haptics.tap()
            dismiss()
        }
    }

    private func delete() {
        if let recordID, let record = model.profit.delivery(id: recordID) {
            model.repository.delete(record)
            model.rebuildKnowledge()
        }
        dismiss()
    }
}

/// Add or edit an expense with its actual amount.
struct AddExpenseView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var recordID: UUID?

    @State private var category: ExpenseCategory = .fuel
    @State private var amount: Decimal?
    @State private var gallons: Decimal?
    @State private var date = Date()
    @State private var note = ""
    @State private var loaded = false
    @State private var confirmDelete = false

    init(recordID: UUID? = nil) {
        self.recordID = recordID
    }

    private var isEditing: Bool { recordID != nil }

    private var validation: String? {
        guard let amount, amount > 0, amount <= 100_000 else { return "Enter the amount you paid." }
        if let gallons, gallons < 0 || gallons > 500 { return "Gallons look wrong." }
        return nil
    }

    private var coveredByEstimate: Bool {
        model.profitSettings.netMethod == .perMileEstimate && model.profitSettings.vehicle.covers(category)
    }

    var body: some View {
        NavigationStack {
            DPForm {
                Section {
                    Picker("Category", selection: $category) {
                        ForEach(ExpenseCategory.allCases) { item in
                            Label(item.displayName, systemImage: item.symbol).tag(item)
                        }
                    }
                    OptionalDecimalField(title: "Amount", value: $amount, prefix: "$", placeholder: "0.00")
                    if category == .fuel {
                        OptionalDecimalField(title: "Gallons", value: $gallons, suffix: "gal", placeholder: "optional", fractionDigits: 2)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                } header: {
                    DPHeader("Expense")
                } footer: {
                    if coveredByEstimate {
                        Text("Your vehicle's per-mile estimate already includes \(category.displayName.lowercased()), so estimated net will not subtract this again. It still counts in your expense totals and reports.")
                    } else {
                        Text("Subtracted from estimated net for the day it was paid.")
                    }
                }

                Section(dp: "Note") {
                    TextField("Optional", text: $note, axis: .vertical)
                }

                if isEditing {
                    Section {
                        Button("Delete Expense", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Expense" : "Add Expense")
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
            .confirmationDialog("Delete this expense?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let recordID, let record = model.profit.expense(id: recordID) {
                        model.profit.delete(record)
                    }
                    dismiss()
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let recordID, let record = model.profit.expense(id: recordID) else { return }
        category = record.category
        amount = record.amount
        gallons = record.gallons
        date = record.date
        note = record.note
    }

    private func save() {
        guard validation == nil, let amount else { return }
        let fuelGallons = category == .fuel ? gallons : nil
        do {
            if let recordID, let record = model.profit.expense(id: recordID) {
                try model.profit.update(record, date: date, category: category, amount: amount, note: note, gallons: fuelGallons)
            } else {
                try model.profit.addExpense(date: date, category: category, amount: amount, note: note, gallons: fuelGallons)
                model.banner = Banner(style: .success, message: "Expense saved.")
            }
            Haptics.tap()
            dismiss()
        } catch {
            model.banner = Banner(style: .error, message: error.localizedDescription)
        }
    }
}
