import DashProfitCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            DPForm {
                if !model.settings.validationIssues.isEmpty {
                    Section {
                        ForEach(model.settings.validationIssues, id: \.self) { issue in
                            Label(issue, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(Theme.consider)
                        }
                    }
                }

                ProSettingsSection()

                Section {
                    NavigationLink { RequirementsSettingsView() } label: {
                        SettingsRow(title: "Requirements", detail: "Min \(Fmt.money(model.settings.minimumPayoutPerMile))/mi · \(Fmt.money(model.settings.minimumPayout)) payout", symbol: "hand.raised.fill")
                    }
                    NavigationLink { TargetsSettingsView() } label: {
                        SettingsRow(title: "Targets and Costs", detail: "\(Fmt.money(model.settings.targetGrossHourly))/hr target · \(Fmt.money(model.settings.vehicleCostPerMile))/mi cost", symbol: "target")
                    }
                    NavigationLink { TimeSettingsView() } label: {
                        SettingsRow(title: "Time Assumptions", detail: "\(Fmt.decimalNumber(model.settings.averageSpeedMph, minFraction: 0, maxFraction: 1)) mph · \(Fmt.minutes(model.settings.defaultRestaurantWaitMinutes)) default wait", symbol: "clock")
                    }
                    NavigationLink { ReturnTripSettingsView() } label: {
                        SettingsRow(title: "Return Trips and Areas", detail: "\(model.settings.returnTrip.areas.count) areas · \(model.settings.returnTrip.hotspots.count) hotspots", symbol: "map")
                    }
                    NavigationLink { ScoringSettingsView() } label: {
                        SettingsRow(title: "Scoring", detail: "ACCEPT ≥ \(model.settings.thresholds.sanitized.good) · CONSIDER ≥ \(model.settings.thresholds.sanitized.consider)", symbol: "slider.horizontal.3")
                    }
                } header: {
                    DPHeader("Decision rules")
                }

                ProfitSettingsSection()

                Section(dp: "Alerts and capture") {
                    NavigationLink { NotificationSettingsView() } label: {
                        SettingsRow(title: "Notifications", detail: model.preferences.enabled ? "On" : "Off", symbol: "bell.badge")
                    }
                    NavigationLink { ShortcutGuideView() } label: {
                        SettingsRow(title: "Back Tap and Action Button Setup", detail: "Run the analysis without leaving the Dasher app", symbol: "hand.tap")
                    }
                    NavigationLink { CaptureSettingsView() } label: {
                        SettingsRow(title: "Screenshots and Privacy", detail: model.options.retainScreenshots ? "Keeping screenshots" : "Screenshots not kept", symbol: "lock.shield")
                    }
                    NavigationLink { LiveScanView() } label: {
                        SettingsRow(title: "Live Scan (Beta)", detail: "Screen broadcast to this iPhone only", symbol: "record.circle")
                    }
                }

                Section(dp: "Appearance") {
                    Picker("Theme", selection: $model.options.appearance) {
                        ForEach(AppOptions.Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }

                Section(dp: "Help") {
                    NavigationLink { SampleOffersView() } label: {
                        SettingsRow(title: "Sample Offers", detail: "See how each kind of offer is judged", symbol: "list.bullet.clipboard")
                    }
                    NavigationLink { AboutView() } label: {
                        SettingsRow(title: "About and Limitations", detail: "What DashProfit can and cannot do", symbol: "info.circle")
                    }
                    NavigationLink { DataSettingsView() } label: {
                        SettingsRow(title: "Data", detail: "Delete and reset", symbol: "externaldrive")
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}

struct SettingsRow: View {
    var title: String
    var detail: String
    var symbol: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(Theme.purple)
        }
    }
}

struct RequirementsSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        DPForm {
            Section {
                Toggle("Require minimum $ per mile", isOn: $model.settings.enforceMinimumPayoutPerMile)
                DecimalField(title: "Minimum", value: $model.settings.minimumPayoutPerMile, prefix: "$", suffix: "/mi", range: 0...20)
            } footer: {
                Text("Offers below this advertised payout per mile are always DECLINE, whatever the score. Default $1.50.")
            }
            Section {
                Toggle("Require minimum payout", isOn: $model.settings.enforceMinimumPayout)
                DecimalField(title: "Minimum", value: $model.settings.minimumPayout, prefix: "$", range: 0...200)
            } footer: {
                Text("Default $5.00.")
            }
            Section {
                Toggle("Decline when net profit is zero or less", isOn: $model.settings.declineNonPositiveNetProfit)
                Toggle("Decline restaurants I marked Avoid", isOn: $model.settings.declineAvoidedRestaurants)
            }
            Section {
                DecimalField(title: "Maximum preferred distance", value: $model.settings.maximumPreferredMiles, suffix: "mi", fractionDigits: 1, range: 0...200)
                Toggle("Decline offers over this distance", isOn: $model.settings.treatMaximumMilesAsHardLimit)
            } footer: {
                Text("When off, longer offers lose points instead of being declined.")
            }
            Section {
                Toggle("Don't ACCEPT below minimum hourly", isOn: $model.settings.capAcceptBelowMinimumHourly)
                Toggle("Decline below minimum hourly", isOn: $model.settings.enforceMinimumHourlyAsHardLimit)
            } footer: {
                Text("Minimum hourly is set in Targets and Costs.")
            }
        }
        .navigationTitle("Requirements")
    }
}

struct TargetsSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        DPForm {
            Section {
                DecimalField(title: "Preferred $ per mile", value: $model.settings.preferredPayoutPerMile, prefix: "$", suffix: "/mi", range: 0...20)
                DecimalField(title: "Target gross hourly", value: $model.settings.targetGrossHourly, prefix: "$", suffix: "/hr", range: 0...200)
                DecimalField(title: "Minimum gross hourly", value: $model.settings.minimumGrossHourly, prefix: "$", suffix: "/hr", range: 0...200)
            } header: {
                DPHeader("Targets")
            } footer: {
                Text("A value at your minimum scores 40; at your target or preferred value it scores 70.")
            }
            Section {
                DecimalField(title: "Vehicle cost", value: $model.settings.vehicleCostPerMile, prefix: "$", suffix: "/mi", fractionDigits: 3, range: 0...5)
            } header: {
                DPHeader("Costs")
            } footer: {
                Text("Fuel, maintenance, tires and depreciation per mile. Used for net profit. The IRS business rate is higher than most drivers' actual cost; use your own estimate.")
            }
        }
        .navigationTitle("Targets and Costs")
    }
}

struct TimeSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        DPForm {
            Section {
                DecimalField(title: "Average speed", value: $model.settings.averageSpeedMph, suffix: "mph", fractionDigits: 1, range: 5...80)
                DecimalField(title: "Pickup overhead", value: $model.settings.pickupOverheadMinutes, suffix: "min", fractionDigits: 1, range: 0...60)
                DecimalField(title: "Default restaurant wait", value: $model.settings.defaultRestaurantWaitMinutes, suffix: "min", fractionDigits: 1, range: 0...60)
                DecimalField(title: "Drop-off time", value: $model.settings.dropoffMinutes, suffix: "min", fractionDigits: 1, range: 0...60)
            } header: {
                DPHeader("Driving and stops")
            } footer: {
                Text("When the offer shows its own time estimate, DashProfit uses it and only adds what the offer cannot know (extra wait at slow restaurants, the drive back).")
            }
            Section(dp: "Shopping orders") {
                DecimalField(title: "Base shopping time", value: $model.settings.shoppingBaseMinutes, suffix: "min", fractionDigits: 1, range: 0...120)
                DecimalField(title: "Per item", value: $model.settings.shoppingMinutesPerItem, suffix: "min", fractionDigits: 2, range: 0...10)
                DecimalField(title: "Checkout", value: $model.settings.shoppingCheckoutMinutes, suffix: "min", fractionDigits: 1, range: 0...60)
                Stepper("Assumed items when unknown: \(model.settings.shoppingAssumedItems)", value: $model.settings.shoppingAssumedItems, in: 1...100)
            }
            Section {
                Stepper("Minimum visits: \(model.settings.restaurantMinimumSamples)", value: $model.settings.restaurantMinimumSamples, in: 1...20)
                Stepper("Recent waits used: \(model.settings.restaurantMaxSamples)", value: $model.settings.restaurantMaxSamples, in: 5...200, step: 5)
                Stepper("Half-life: \(Int(model.settings.restaurantHalfLifeDays)) days", value: $model.settings.restaurantHalfLifeDays, in: 7...365, step: 7)
            } header: {
                DPHeader("Restaurant learning")
            } footer: {
                Text("History is used once a restaurant has the minimum number of recorded waits. Recent waits count more than old ones.")
            }
        }
        .navigationTitle("Time Assumptions")
    }
}

struct ScoringSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        DPForm {
            Section {
                weightStepper("Effective $/mile", value: $model.settings.weights.effectivePayoutPerMile)
                weightStepper("Net hourly", value: $model.settings.weights.netHourly)
                weightStepper("Net profit", value: $model.settings.weights.netProfit)
                weightStepper("Destination & return", value: $model.settings.weights.destinationEfficiency)
                weightStepper("Wait & complexity", value: $model.settings.weights.waitAndComplexity)
                ValueRow(title: "Total", value: "\(Int(model.settings.weights.total.rounded()))")
            } header: {
                DPHeader("Weights")
            } footer: {
                Text("Weights are relative; they do not need to add up to 100. When a factor is unknown its weight moves to the known factors and confidence drops.")
            }
            Section {
                Stepper("Excellent (ACCEPT): \(model.settings.thresholds.excellent)", value: $model.settings.thresholds.excellent, in: 1...100)
                Stepper("Good (ACCEPT): \(model.settings.thresholds.good)", value: $model.settings.thresholds.good, in: 1...100)
                Stepper("Marginal (CONSIDER): \(model.settings.thresholds.consider)", value: $model.settings.thresholds.consider, in: 0...100)
            } header: {
                DPHeader("Thresholds")
            } footer: {
                Text("Below the CONSIDER threshold is DECLINE. Hard requirements always win over the score.")
            }
            Section {
                Stepper("Long-distance penalty: \(Int(model.settings.longDistancePenaltyPerMile)) pts/mi", value: $model.settings.longDistancePenaltyPerMile, in: 0...20)
                Stepper("Penalty cap: \(Int(model.settings.longDistancePenaltyCap)) pts", value: $model.settings.longDistancePenaltyCap, in: 0...100, step: 5)
                Stepper("Duplicate window: \(Int(model.settings.duplicateWindowSeconds)) s", value: $model.settings.duplicateWindowSeconds, in: 10...900, step: 10)
            } header: {
                DPHeader("Other")
            }
            Section {
                Button("Restore Default Scoring") {
                    model.settings.weights = ScoringWeights()
                    model.settings.thresholds = ScoreThresholds()
                    model.settings.longDistancePenaltyPerMile = DecisionSettings().longDistancePenaltyPerMile
                    model.settings.longDistancePenaltyCap = DecisionSettings().longDistancePenaltyCap
                }
            }
        }
        .navigationTitle("Scoring")
    }

    private func weightStepper(_ title: String, value: Binding<Double>) -> some View {
        Stepper("\(title): \(Int(value.wrappedValue.rounded()))", value: value, in: 0...100, step: 5)
    }
}

struct NotificationSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var model = model
        DPForm {
            Section {
                switch model.notificationAuthorization {
                case .authorized, .provisional, .ephemeral:
                    Label("Allowed in iOS Settings", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.purple)
                case .notDetermined:
                    Button("Allow Notifications") { Task { await model.requestNotificationPermission() } }
                case .denied:
                    Label("Turned off in iOS Settings", systemImage: "bell.slash.fill").foregroundStyle(Theme.consider)
                    Button("Open iOS Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                }
            } header: {
                DPHeader("Permission")
            } footer: {
                Text("Without permission, results still appear in DashProfit and as the Shortcut's result. Use the “Analyze Offer Screenshot and Show Result” Shortcut action to see results without notifications.")
            }
            Section(dp: "DashProfit notifications") {
                Toggle("Send notifications", isOn: $model.preferences.enabled)
                Toggle("ACCEPT results", isOn: $model.preferences.notifyOnAccept)
                Toggle("CONSIDER results", isOn: $model.preferences.notifyOnConsider)
                Toggle("DECLINE results", isOn: $model.preferences.notifyOnDecline)
                Toggle("Verification requests", isOn: $model.preferences.notifyOnVerification)
            }
            Section {
                Toggle("Sound", isOn: $model.preferences.playSound)
                Toggle("Only keep the latest offer", isOn: $model.preferences.keepOnlyLatest)
                Toggle("Haptics in the app", isOn: $model.preferences.inAppHaptics)
                Toggle("Time Sensitive for ACCEPT", isOn: $model.preferences.timeSensitive)
            } header: {
                DPHeader("Style")
            } footer: {
                Text("Focus modes can silence DashProfit; allow it in your Driving Focus. Time Sensitive only breaks through Focus if the app was built with the Time Sensitive Notifications capability (see docs/PERMISSIONS.md) and you allow it in iOS Settings.")
            }
        }
        .navigationTitle("Notifications")
        .task { await model.refresh() }
    }
}

struct CaptureSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        DPForm {
            Section {
                Picker("Text recognition", selection: $model.options.recognitionMode) {
                    ForEach(AppOptions.RecognitionMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Accurate reads small numbers more reliably. Fast uses less time and battery. Both run entirely on this iPhone.")
            }
            Section {
                Toggle("Keep screenshots", isOn: $model.options.retainScreenshots)
            } footer: {
                Text("Off by default. When on, a reduced copy of each analyzed screenshot is stored privately on this iPhone (excluded from backups) and deleted with its history entry. Live Scan frames are never stored.")
            }
            Section {
                Picker("Keep offer history", selection: $model.options.historyRetentionDays) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                    Text("Forever").tag(0)
                }
            } footer: {
                Text("Older analyzed offers are deleted automatically. Logged deliveries and restaurant history are kept.")
            }
            Section {
                Toggle("Look up destinations", isOn: $model.settings.returnTrip.useGeocoding)
            } footer: {
                Text("Off by default. When on, destination text that does not match one of your areas is looked up with Apple's geocoder, which needs a network connection. Results are cached. Everything else works offline.")
            }
        }
        .navigationTitle("Screenshots and Privacy")
    }
}

struct DataSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmHistory = false
    @State private var confirmReset = false
    @State private var confirmTrips = false
    @State private var confirmExpenses = false
    @State private var export: ExportFiles?

    var body: some View {
        DPForm {
            if let error = Persistence.loadError {
                Section(dp: "Storage problem") {
                    Text("History could not be opened and is temporarily kept in memory only: \(error)")
                        .foregroundStyle(Theme.decline)
                }
            }
            Section {
                Button {
                    do {
                        export = ExportFiles(urls: try model.exportAllData())
                    } catch {
                        model.banner = Banner(style: .error, message: "The export could not be created: \(error.localizedDescription)")
                    }
                } label: {
                    Label("Export All Data (CSV)", systemImage: "square.and.arrow.up")
                }
            } footer: {
                Text("Offers, earnings, trips and expenses as spreadsheet files. Your data stays on this iPhone unless you share these files.")
            }
            Section {
                Button("Delete Offer History", role: .destructive) { confirmHistory = true }
            } footer: {
                Text("Removes analyzed offers and kept screenshots. Logged deliveries and restaurant history stay.")
            }
            Section {
                Button("Delete All Trips", role: .destructive) { confirmTrips = true }
                Button("Delete All Expenses", role: .destructive) { confirmExpenses = true }
            } footer: {
                Text("Trips include their routes. Earnings and offers stay.")
            }
            Section {
                Button("Reset Everything", role: .destructive) { confirmReset = true }
            } footer: {
                Text("Deletes all offers, earnings, trips, expenses and restaurant data and restores default settings.")
            }
        }
        .navigationTitle("Data")
        .confirmationDialog("Delete all analyzed offers?", isPresented: $confirmHistory, titleVisibility: .visible) {
            Button("Delete History", role: .destructive) { model.deleteAllHistory() }
        }
        .confirmationDialog("Reset DashProfit completely?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset Everything", role: .destructive) { model.resetEverything() }
        }
        .confirmationDialog("Delete all trips and routes?", isPresented: $confirmTrips, titleVisibility: .visible) {
            Button("Delete Trips", role: .destructive) { model.deleteTrips() }
        }
        .confirmationDialog("Delete all expenses?", isPresented: $confirmExpenses, titleVisibility: .visible) {
            Button("Delete Expenses", role: .destructive) { model.deleteExpenses() }
        }
        .sheet(item: $export) { files in
            ShareSheet(items: files.urls)
                .ignoresSafeArea()
        }
    }
}
