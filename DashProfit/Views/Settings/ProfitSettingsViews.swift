import CoreLocation
import DashProfitCore
import SwiftUI

/// Settings › Profit tracking section.
struct ProfitSettingsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(StoreService.self) private var store

    var body: some View {
        let profit = model.profitSettings
        Section {
            NavigationLink { VehicleSettingsView() } label: {
                SettingsRow(title: "Vehicle and Costs", detail: "\(Fmt.money(profit.vehicle.operatingCostPerMile))/mi est. · \(profit.netMethod.title)", symbol: "car")
            }
            NavigationLink { GoalsSettingsView() } label: {
                SettingsRow(title: "Goals", detail: goalsDetail(profit.goals), symbol: "flag.checkered")
            }
            NavigationLink { TrackingSettingsView() } label: {
                SettingsRow(title: "Mileage Tracking", detail: profit.tracking.autoDetectTrips ? (store.allows(.advancedMileage) ? "Automatic trips on" : "Automatic trips paused (Pro)") : "Start and end trips yourself", symbol: "location")
            }
            NavigationLink { TaxSettingsView() } label: {
                SettingsRow(title: "Tax Estimates", detail: taxDetail(profit.tax), symbol: "doc.text")
            }
            NavigationLink { PlatformsSettingsView() } label: {
                SettingsRow(title: "Platforms", detail: "Default: \(profit.defaultPlatform.displayName)", symbol: "square.grid.2x2")
            }
        } header: {
            DPHeader("Profit tracking")
        }
    }

    private func taxDetail(_ tax: TaxSettings) -> String {
        guard let rate = tax.mileageRate else { return "Mileage rate not set" }
        let year = tax.rateYear.map { " (" + String($0) + ")" } ?? ""
        return Fmt.money(rate) + "/mi" + year
    }

    private func goalsDetail(_ goals: GoalSettings) -> String {
        if let daily = goals.dailyEarnings { return "\(Fmt.wholeMoney(daily)) a day" }
        if let weekly = goals.weeklyEarnings { return "\(Fmt.wholeMoney(weekly)) a week" }
        return "No earnings goal"
    }
}

struct VehicleSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let vehicle = model.profitSettings.vehicle
        DPForm {
            if !vehicle.validationIssues.isEmpty {
                Section {
                    ForEach(vehicle.validationIssues, id: \.self) { issue in
                        Label(issue, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.consider)
                    }
                }
            }
            Section(dp: "Vehicle") {
                TextField("Name", text: $model.profitSettings.vehicle.name)
                DecimalField(title: "Miles per gallon", value: $model.profitSettings.vehicle.milesPerGallon, suffix: "mpg", fractionDigits: 1, range: 1...200)
                DecimalField(title: "Fuel price", value: $model.profitSettings.vehicle.fuelPricePerGallon, prefix: "$", suffix: "/gal", fractionDigits: 2, range: 0...20)
            }
            Section {
                DecimalField(title: "Maintenance", value: $model.profitSettings.vehicle.maintenancePerMile, prefix: "$", suffix: "/mi", fractionDigits: 3, range: 0...5)
                DecimalField(title: "Tires", value: $model.profitSettings.vehicle.tiresPerMile, prefix: "$", suffix: "/mi", fractionDigits: 3, range: 0...5)
                DecimalField(title: "Depreciation", value: $model.profitSettings.vehicle.depreciationPerMile, prefix: "$", suffix: "/mi", fractionDigits: 3, range: 0...5)
            } header: {
                DPHeader("Other costs per mile")
            } footer: {
                Text("Set a cost to 0 if you'd rather record that expense with its actual amount instead.")
            }
            Section {
                ValueRow(title: "Fuel", value: Fmt.money(DecimalMath.round(vehicle.fuelCostPerMile, scale: 3)) + "/mi")
                ValueRow(title: "Total estimated cost", value: Fmt.money(DecimalMath.round(vehicle.operatingCostPerMile, scale: 3)) + "/mi")
            } header: {
                DPHeader("Estimate")
            }
            Section {
                Picker("Estimated net", selection: $model.profitSettings.netMethod) {
                    ForEach(NetProfitMethod.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } header: {
                DPHeader("How net is estimated")
            } footer: {
                Text(model.profitSettings.netMethod == .perMileEstimate
                    ? "Business miles × the cost above, plus recorded expenses the estimate doesn't include (insurance, parking and tolls, other, and any cost set to 0). Recorded gas, maintenance, tires and depreciation are not subtracted twice."
                    : "Only the expenses you record are subtracted. Use this if you record every gas fill-up and repair.")
            }
            Section {
                HStack {
                    Text("Offer analysis uses")
                    Spacer()
                    Text(Fmt.money(model.settings.vehicleCostPerMile) + "/mi").foregroundStyle(.secondary).monospacedDigit()
                }
                Button("Use \(Fmt.money(DecimalMath.round(vehicle.operatingCostPerMile, scale: 2)))/mi for Offers Too") {
                    model.useVehicleCostForOffers()
                    Haptics.tap()
                }
                .disabled(DecimalMath.round(vehicle.operatingCostPerMile, scale: 2) == model.settings.vehicleCostPerMile)
            } header: {
                DPHeader("Offer analysis")
            } footer: {
                Text("Offer recommendations keep their own cost setting (Settings › Targets and Costs) and only change if you tap the button.")
            }
        }
        .navigationTitle("Vehicle and Costs")
    }
}

struct GoalsSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(StoreService.self) private var store
    @State private var showPaywall = false

    var body: some View {
        @Bindable var model = model
        DPForm {
            Section {
                OptionalDecimalField(title: "Daily", value: $model.profitSettings.goals.dailyEarnings, prefix: "$", placeholder: "none", fractionDigits: 0)
                OptionalDecimalField(title: "Weekly", value: $model.profitSettings.goals.weeklyEarnings, prefix: "$", placeholder: "none", fractionDigits: 0)
                OptionalDecimalField(title: "Monthly", value: $model.profitSettings.goals.monthlyEarnings, prefix: "$", placeholder: "none", fractionDigits: 0)
            } header: {
                DPHeader("Earnings goals")
            } footer: {
                Text("Leave empty for no goal.")
            }
            Section {
                OptionalDecimalField(title: "Daily", value: $model.profitSettings.goals.dailyNetProfit, prefix: "$", placeholder: "none", fractionDigits: 0)
                OptionalDecimalField(title: "Weekly", value: $model.profitSettings.goals.weeklyNetProfit, prefix: "$", placeholder: "none", fractionDigits: 0)
            } header: {
                DPHeader("Estimated net goals")
            }
            Section {
                OptionalDecimalField(title: "Minimum $ per mile", value: $model.profitSettings.goals.minimumPerMile, prefix: "$", suffix: "/mi", placeholder: "none")
                OptionalDecimalField(title: "Minimum $ per hour", value: $model.profitSettings.goals.minimumHourly, prefix: "$", suffix: "/hr", placeholder: "none")
            } header: {
                DPHeader("Daily averages")
            }
            Section {
                OptionalDecimalField(title: "Maximum miles", value: $model.profitSettings.goals.maximumDailyMiles, suffix: "mi", placeholder: "none", fractionDigits: 0)
                OptionalDecimalField(title: "Maximum hours", value: $model.profitSettings.goals.maximumDailyHours, suffix: "hr", placeholder: "none", fractionDigits: 1)
            } header: {
                DPHeader("Daily limits")
            } footer: {
                Text("A reminder when you reach a limit. Nothing is ever blocked.")
            }
            Section {
                OptionalDecimalField(title: "Set aside", value: $model.profitSettings.goals.setAsidePercent, suffix: "% of est. net", placeholder: "none", fractionDigits: 0)
                OptionalDecimalField(title: "Monthly target", value: $model.profitSettings.goals.monthlySetAsideTarget, prefix: "$", placeholder: "none", fractionDigits: 0)
            } header: {
                DPHeader("Savings")
            } footer: {
                Text("A suggestion for money to put aside (for example for taxes). DashProfit doesn't move money.")
            }
            Section {
                Toggle("Goal notifications", isOn: $model.profitSettings.goals.notificationsEnabled)
                if store.allows(.weeklyReports) || model.weeklyReportEnabled {
                    Toggle("Weekly summary reminder", isOn: Binding(get: { model.weeklyReportEnabled }, set: { model.setWeeklyReport($0) }))
                } else {
                    Button {
                        showPaywall = true
                    } label: {
                        HStack {
                            Text("Weekly summary reminder").foregroundStyle(.primary)
                            Spacer()
                            ProBadge()
                        }
                    }
                }
            } header: {
                DPHeader("Notifications")
            } footer: {
                Text("One quiet notification when you reach a goal or a limit, held back for a few minutes after an offer check. The weekly reminder arrives Mondays at 9 AM.")
            }
        }
        .navigationTitle("Goals")
        .sheet(isPresented: $showPaywall) {
            PaywallView(highlight: .weeklyReports, inSheet: true)
        }
    }
}

struct TrackingSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(StoreService.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var model = model
        let tracker = model.tracker
        DPForm {
            Section {
                LabeledContent("Location access", value: accessText(tracker.authorization))
                if tracker.authorization == .denied || tracker.authorization == .restricted || (model.profitSettings.tracking.autoDetectTrips && tracker.authorization != .authorizedAlways) {
                    Button("Open iOS Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
                if !tracker.hasFullAccuracy && tracker.canTrack {
                    Text("Precise Location is off. Distances need it.")
                        .font(.caption)
                        .foregroundStyle(Theme.consider)
                }
            } header: {
                DPHeader("Permission")
            }

            if !store.allows(.advancedMileage) {
                Section {
                    ProLockCard(feature: .advancedMileage)
                } header: {
                    DPHeader("Automatic trips")
                } footer: {
                    if model.profitSettings.tracking.autoDetectTrips {
                        Text("Automatic trips are paused because DashProfit Pro isn't active. Start and end trips yourself on the Mileage tab.")
                    }
                }
            } else {
            Section {
                Toggle("Detect trips automatically", isOn: Binding(
                    get: { model.profitSettings.tracking.autoDetectTrips },
                    set: { on in
                        model.profitSettings.tracking.autoDetectTrips = on
                        if on && tracker.authorization != .authorizedAlways {
                            tracker.requestAlways()
                        }
                    }
                ))
                if model.profitSettings.tracking.autoDetectTrips {
                    Picker("Detected trips are", selection: $model.profitSettings.tracking.autoTripPurpose) {
                        ForEach(TripPurpose.allCases) { Text($0.title).tag($0) }
                    }
                    Stepper(value: $model.profitSettings.tracking.autoStartSpeedMph, in: 3...40, step: 1) {
                        LabeledContent("Starts above", value: "\(Int(model.profitSettings.tracking.autoStartSpeedMph)) mph")
                    }
                    Stepper(value: $model.profitSettings.tracking.autoStopMinutes, in: 1...30, step: 1) {
                        LabeledContent("Ends after parked", value: "\(Int(model.profitSettings.tracking.autoStopMinutes)) min")
                    }
                }
            } header: {
                DPHeader("Automatic trips")
            } footer: {
                if model.profitSettings.tracking.autoDetectTrips && tracker.authorization != .authorizedAlways {
                    Text("Needs Location set to Always in iOS Settings › DashProfit › Location. Until then, start trips yourself.")
                        .foregroundStyle(Theme.consider)
                } else {
                    Text("Uses iOS significant-location changes and briefly runs GPS to confirm driving. The first few hundred meters of a drive can be missed. Off by default.")
                }
            }
            }

            Section {
                Stepper(value: $model.profitSettings.tracking.maximumAccuracyMeters, in: 10...200, step: 10) {
                    LabeledContent("Ignore readings worse than", value: "\(Int(model.profitSettings.tracking.maximumAccuracyMeters)) m")
                }
                Toggle("Save delivery locations", isOn: $model.profitSettings.tracking.saveDeliveryLocations)
            } header: {
                DPHeader("Accuracy and privacy")
            } footer: {
                Text("50 m works for most drivers. Delivery locations are only saved while a trip is recording, stay on this iPhone, and power the historical hotspot map.")
            }

            Section {
                NavigationLink("How Tracking Works") { TrackingHelpView() }
            }
        }
        .navigationTitle("Mileage Tracking")
    }

    private func accessText(_ status: CLAuthorizationStatus) -> String {
        switch status {
        case .authorizedAlways: return "Always"
        case .authorizedWhenInUse: return "While Using"
        case .denied: return "Off"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not asked yet"
        @unknown default: return "Unknown"
        }
    }
}

struct TaxSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        DPForm {
            Section {
                OptionalDecimalField(title: "Mileage rate", value: $model.profitSettings.tax.mileageRate, prefix: "$", suffix: "/mi", placeholder: "not set", fractionDigits: 3)
                Picker("Tax year", selection: Binding(
                    get: { model.profitSettings.tax.rateYear ?? 0 },
                    set: { model.profitSettings.tax.rateYear = $0 == 0 ? nil : $0 }
                )) {
                    Text("Not set").tag(0)
                    ForEach(yearChoices, id: \.self) { Text(String($0)).tag($0) }
                }
            } header: {
                DPHeader("Business mileage rate")
            } footer: {
                Text("Enter the standard mileage rate published for your tax year (in the US, by the IRS). DashProfit doesn't include a rate because it changes every year.")
            }
            Section {
                Text("Mileage deduction figures are estimates: business miles × the rate you enter. They are not tax savings or tax advice, and your actual deduction depends on your records and tax situation. Ask a tax professional.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } header: {
                DPHeader("About these estimates")
            }
        }
        .navigationTitle("Tax Estimates")
    }

    private var yearChoices: [Int] {
        let year = Calendar.current.component(.year, from: Date())
        return Array((year - 3)...(year + 1)).reversed()
    }
}

struct PlatformsSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var newName = ""

    var body: some View {
        @Bindable var model = model
        DPForm {
            Section {
                Picker("Default platform", selection: $model.profitSettings.defaultPlatform) {
                    ForEach(model.profitSettings.platformChoices) { choice in
                        Label(choice.displayName, systemImage: choice.platform.symbol).tag(choice)
                    }
                }
            } footer: {
                Text("Preselected when you log earnings. DashProfit never connects to any platform; you type every amount.")
            }
            Section {
                ForEach(model.profitSettings.customPlatforms, id: \.self) { name in
                    Text(name)
                }
                .onDelete { offsets in
                    let removed = offsets.map { model.profitSettings.customPlatforms[$0] }
                    model.profitSettings.customPlatforms.remove(atOffsets: offsets)
                    if removed.contains(where: { PlatformRef(.other, customName: $0) == model.profitSettings.defaultPlatform }) {
                        model.profitSettings.defaultPlatform = .doordash
                    }
                }
                HStack {
                    TextField("Add a platform", text: $newName)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button("Add", action: add)
                        .disabled(trimmed.isEmpty)
                }
            } header: {
                DPHeader("Your other platforms")
            } footer: {
                Text("Removing a platform keeps the earnings you logged for it.")
            }
        }
        .navigationTitle("Platforms")
    }

    private var trimmed: String { newName.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func add() {
        let name = String(trimmed.prefix(40))
        guard !name.isEmpty else { return }
        let ref = PlatformRef(.other, customName: name)
        if !model.profitSettings.platformChoices.contains(ref) {
            model.profitSettings.customPlatforms.append(name)
        }
        newName = ""
    }
}
