import DashProfitCore
import ReplayKit
import SwiftUI

struct ShortcutGuideView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        DPList {
            Section {
                Text("iOS does not let any app read another app's screen in the background. The supported way to check an offer without leaving the Dasher app is a Shortcut that takes a screenshot and hands it to DashProfit, triggered by Back Tap or the Action Button. Everything runs on this iPhone.")
                    .font(.subheadline)
            }

            Section(dp: "1. Create the shortcut") {
                GuideStep(number: 1, text: "Open the Shortcuts app and tap + to create a new shortcut.")
                GuideStep(number: 2, text: "Add the action “Take Screenshot”.")
                GuideStep(number: 3, text: "Add the action “Analyze Offer Screenshot” from DashProfit. Its Screenshot field should show the “Screenshot” from step 2.")
                GuideStep(number: 4, text: "Name the shortcut “Scan Offer” and tap Done.")
                GuideStep(number: 5, text: "Run it once from the Shortcuts app. When iOS asks whether “Scan Offer” may share the screenshot with DashProfit, choose Always Allow.")
                Button("Open Shortcuts") {
                    if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) }
                }
            }

            Section(dp: "2. Trigger it without looking") {
                GuideStep(number: 1, text: "Back Tap (iPhone 8 and later): Settings › Accessibility › Touch › Back Tap › Double Tap › Scan Offer.")
                GuideStep(number: 2, text: "Action Button (iPhone 15 Pro and later): Settings › Action Button › Shortcut › Scan Offer.")
                GuideStep(number: 3, text: "Siri: say “Hey Siri, Scan Offer” while the offer is on screen.")
                GuideStep(number: 4, text: "Pick the shortcut you made, “Scan Offer”. DashProfit's built-in “Offer by Voice” asks you to type the payout instead of reading the screen.")
            }

            Section {
                GuideStep(number: 1, text: "Open the “Scan Offer” shortcut's details (ⓘ) and turn on “Show in Share Sheet”. Set it to receive Images.")
                GuideStep(number: 2, text: "Remove “Take Screenshot” in that copy, and set the Screenshot field of “Analyze Offer Screenshot” to “Shortcut Input”.")
                GuideStep(number: 3, text: "Now you can share any screenshot (for example from the screenshot preview) to the shortcut.")
            } header: {
                DPHeader("Optional: share sheet")
            }

            Section {
                GuideStep(number: 1, text: "Allow DashProfit notifications so the result appears on top of the Dasher app.")
                GuideStep(number: 2, text: "If notifications are off, use “Analyze Offer Screenshot and Show Result” instead; Shortcuts then shows the result itself.")
                GuideStep(number: 3, text: "Hands-free without a screenshot: “Hey Siri, check an offer in DashProfit” asks for the payout and miles.")
            } header: {
                DPHeader("Results")
            }

            Section {
                Text("DashProfit only gives advice. It never taps Accept or Decline, never logs in to DoorDash and never reads data from DoorDash's servers.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Shortcut Setup")
        .onAppear { model.options.hasSeenShortcutGuide = true }
    }
}

struct GuideStep: View {
    var number: Int
    var text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.purple)
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1))
            Text(text).font(.subheadline)
        }
    }
}

/// Live Scan: an opt-in ReplayKit broadcast to DashProfit's own extension on this iPhone.
struct LiveScanView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        DPList {
            Section {
                Text("Live Scan uses the iOS Screen Broadcast feature to send your screen to DashProfit's extension on this iPhone. It looks for offer screens and sends a notification without any tap. Nothing leaves the phone and no frames are saved.")
                    .font(.subheadline)
            }

            Section(dp: "Start") {
                if AppGroup.isAvailable, let bundleID = AppGroup.broadcastExtensionBundleID {
                    HStack(spacing: 16) {
                        BroadcastPickerButton(extensionBundleID: bundleID)
                            .frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Tap to start or stop").font(.headline)
                            Text("Choose DashProfit Live Scan, then Start Broadcast. Stop it from Control Center or the red status indicator.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Label("Live Scan is unavailable in this build because the App Group is not set up (common with free developer accounts). Use the Back Tap shortcut instead. See docs/INSTALLATION.md.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.consider)
                }
            }

            Section(dp: "Status") {
                if let status = model.liveScanStatus {
                    ValueRow(title: "State", value: status.isRunning && Date().timeIntervalSince(status.updatedAt) < 30 ? "Running" : "Stopped")
                    ValueRow(title: "Screens checked", value: "\(status.screensRead)", note: "\(status.framesExamined) frames looked at")
                    ValueRow(title: "Offers found", value: "\(status.offersFound)")
                    ValueRow(title: "Last update", value: status.updatedAt.shortTime)
                    Text(status.lastMessage).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Not started yet.").foregroundStyle(.secondary)
                }
            }

            Section(dp: "Limitations — please read") {
                Label("iOS shows a red recording indicator while broadcasting.", systemImage: "record.circle")
                Label("It uses more battery than the Back Tap shortcut. Keep the phone charging while driving.", systemImage: "battery.50")
                Label("iOS can stop the broadcast at any time (for example under memory pressure, or when the screen locks).", systemImage: "stop.circle")
                Label("If an app hides its content from screen recording, Live Scan sees a blank screen. It must be tested with the real Dasher app on your iPhone.", systemImage: "eye.slash")
                Label("Your screen, including notifications, is processed on the device while broadcasting. Stop it when you're not dashing.", systemImage: "hand.raised")
            }
            .font(.caption)
        }
        .navigationTitle("Live Scan (Beta)")
        .task {
            while !Task.isCancelled {
                model.importInbox()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }
}

struct BroadcastPickerButton: UIViewRepresentable {
    var extensionBundleID: String

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        picker.preferredExtension = extensionBundleID
        picker.showsMicrophoneButton = false
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = extensionBundleID
    }
}

struct SampleOffersView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let settings = SampleOffers.settings(base: model.settings)
        DPList {
            Section {
                Text("These examples are evaluated with your current settings plus three example areas: Midtown (preferred), Elk Grove and Folsom (outlying). Nothing is saved to your history.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(SampleOffers.all, id: \.id) { sample in
                let analysis = OfferEvaluator.evaluate(sample.offer, settings: settings, restaurants: .empty, now: Date())
                NavigationLink {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(sample.note).font(.subheadline).foregroundStyle(.secondary)
                            AnalysisDetailContent(analysis: analysis, settings: settings)
                        }
                        .padding()
                    }
                    .dpScreenBackground()
                    .navigationTitle(sample.title)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sample.title)
                            Text(NotificationComposer.keyLine(for: sample.offer, settings: settings))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VerdictBadge(verdict: analysis.verdict, compact: true)
                    }
                }
            }
        }
        .navigationTitle("Sample Offers")
    }
}

struct AboutView: View {
    var body: some View {
        DPList {
            Section(dp: "What DashProfit does") {
                Text("Reads an offer from a screenshot, Live Scan or your own entry, estimates time, return miles and costs, and recommends ACCEPT, CONSIDER or DECLINE. All calculations run on this iPhone and work offline.")
            }
            Section(dp: "What it never does") {
                Text("It never accepts or declines offers, never controls or reads the Dasher app directly, never logs in to DoorDash, never contacts DoorDash's servers and never sends your screenshots anywhere.")
            }
            Section(dp: "Limitations") {
                Text("• iOS does not allow reading other apps' screens or notifications in the background. A screenshot shortcut, the share sheet, Live Scan (screen broadcast) or manual entry is needed.")
                Text("• Text recognition can misread small or unusual text. When essential values are uncertain, DashProfit asks you to verify instead of guessing.")
                Text("• Estimates depend on your settings. Tips beyond the guaranteed payout are never assumed.")
                Text("• Return-trip estimates are only as good as your areas and hotspots.")
            }
            .font(.subheadline)
            Section {
                Text("DashProfit is an independent tool and is not affiliated with or endorsed by DoorDash. Follow traffic laws: set up the shortcut so you never need to handle the phone while driving.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("About")
    }
}
