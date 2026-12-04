import DashProfitCore
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @Query private var todayOffers: [OfferRecord]
    @Query private var todayDeliveries: [DeliveryRecord]

    @State private var photoItem: PhotosPickerItem?
    @State private var showManualEntry = false

    init() {
        let start = Calendar.current.startOfDay(for: Date())
        _todayOffers = Query(filter: #Predicate<OfferRecord> { $0.date >= start }, sort: \.date, order: .reverse)
        _todayDeliveries = Query(filter: #Predicate<DeliveryRecord> { $0.date >= start }, sort: \.date, order: .reverse)
    }

    /// The setup card stays until notifications are allowed and the shortcut guide was opened.
    private var showsSetup: Bool {
        let notificationsReady: Bool
        switch model.notificationAuthorization {
        case .authorized, .provisional, .ephemeral: notificationsReady = true
        case .notDetermined, .denied: notificationsReady = false
        }
        return !(notificationsReady && model.options.hasSeenShortcutGuide)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    latestSection
                    captureSection
                    if showsSetup {
                        SetupChecklist()
                    }
                    todaySection
                }
                .padding()
            }
            .dpScreenBackground()
            .navigationTitle("DashProfit")
            .overlay {
                if model.isAnalyzing {
                    ProgressView("Reading offer…")
                        .tint(Theme.purple)
                        .padding(24)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1))
                }
            }
            .sheet(isPresented: $showManualEntry) {
                ManualEntryView()
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                Task {
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            model.banner = Banner(style: .error, message: "That photo could not be loaded.")
                            return
                        }
                        await model.analyzeInApp(imageData: data, source: .importedScreenshot)
                    } catch {
                        model.banner = Banner(style: .error, message: "That photo could not be loaded: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    // MARK: Latest

    @ViewBuilder
    private var latestSection: some View {
        if let latest = model.latest {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Latest Offer")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.purple)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(latest.evaluatedAt.shortDateTime).font(.caption).foregroundStyle(.secondary)
                }
                Button {
                    if model.repository.offer(id: latest.id) != nil {
                        model.open(analysisID: latest.id)
                    } else {
                        model.presentedResult = latest
                    }
                } label: {
                    AnalysisCard(analysis: latest, settings: model.settings)
                }
                .buttonStyle(.plain)
                if let decision = model.latestNotification, decision.needsFallback {
                    Label(decision.explanation, systemImage: "bell.slash")
                        .font(.caption)
                        .foregroundStyle(Theme.consider)
                }
                if let timings = model.latestTimings, timings.totalMs > 0 {
                    Text("Analyzed on this iPhone in \(timings.summary)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            DetailSection(title: "No offers yet") {
                Text("Set up the Back Tap or Action Button shortcut, then trigger it while an offer is on screen. You can also import a screenshot or enter an offer below.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Capture

    private var captureSection: some View {
        DetailSection(title: "Check an Offer") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                    CaptureTile(title: "Import Screenshot", symbol: "photo.on.rectangle")
                }
                .buttonStyle(.plain)

                Button { showManualEntry = true } label: {
                    CaptureTile(title: "Enter Manually", symbol: "keyboard")
                }
                .buttonStyle(.plain)

                Menu {
                    ForEach(SampleScreens.all, id: \.id) { screen in
                        Button(screen.title) {
                            Task { await model.analyzeSampleScreenshot(screen) }
                        }
                    }
                } label: {
                    CaptureTile(title: "Try a Sample", symbol: "wand.and.stars")
                }
                .buttonStyle(.plain)

                NavigationLink {
                    LiveScanView()
                } label: {
                    CaptureTile(title: "Live Scan (Beta)", symbol: "record.circle")
                }
                .buttonStyle(.plain)
            }
            PasteButton(supportedContentTypes: [.image]) { providers in
                guard let provider = providers.first else { return }
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    Task { @MainActor in
                        guard let data else {
                            model.banner = Banner(style: .error, message: "The clipboard does not contain an image.")
                            return
                        }
                        await model.analyzeInApp(imageData: data, source: .pastedImage)
                    }
                }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.capsule)
            .tint(Theme.purpleFill)
            .frame(maxWidth: .infinity)
            Text("Screenshots are read on this iPhone and are not kept unless you turn that on in Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Today

    private var todaySection: some View {
        let accepts = todayOffers.filter { $0.verdict == .accept }.count
        let considers = todayOffers.filter { $0.verdict == .consider }.count
        let declines = todayOffers.filter { $0.verdict == .decline }.count
        let earned = todayDeliveries.reduce(Decimal(0)) { $0 + $1.actualPay }
        return DetailSection(title: "Today") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                MetricTile(title: "Offers analyzed", value: "\(todayOffers.count)", caption: "\(accepts) accept · \(considers) consider · \(declines) decline")
                MetricTile(title: "Logged earnings", value: Fmt.money(earned), caption: "\(todayDeliveries.count) deliveries you logged")
            }
            Text("Analyzed offers are not income. Earnings only count deliveries you log with actual pay.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct CaptureTile: View {
    var title: String
    var symbol: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Theme.purple)
            Text(title)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .dpTile(padding: 8)
        .contentShape(Rectangle())
    }
}

/// Permissions and setup status, with the fix for each item.
struct SetupChecklist: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        DetailSection(title: "Setup") {
            notificationRow
            Divider()
            NavigationLink {
                ShortcutGuideView()
            } label: {
                ChecklistRow(
                    symbol: "hand.tap",
                    title: "Back Tap / Action Button shortcut",
                    detail: "The fastest way to check an offer without leaving the Dasher app.",
                    state: model.options.hasSeenShortcutGuide ? .done : .todo
                )
            }
            .buttonStyle(.plain)
            Divider()
            NavigationLink {
                AreasEditorView()
            } label: {
                ChecklistRow(
                    symbol: "map",
                    title: "Preferred and outlying areas",
                    detail: "Lets DashProfit estimate the drive back after a delivery.",
                    state: model.settings.returnTrip.areas.isEmpty ? .optional : .done
                )
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var notificationRow: some View {
        switch model.notificationAuthorization {
        case .authorized, .provisional, .ephemeral:
            ChecklistRow(symbol: "bell.badge", title: "Notifications allowed", detail: "Results appear as notifications over the Dasher app.", state: .done)
        case .notDetermined:
            Button {
                Task { await model.requestNotificationPermission() }
            } label: {
                ChecklistRow(symbol: "bell.badge", title: "Allow notifications", detail: "Needed to see results while the Dasher app is open. Tap to allow.", state: .todo)
            }
            .buttonStyle(.plain)
        case .denied:
            Button {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            } label: {
                ChecklistRow(symbol: "bell.slash", title: "Notifications are off", detail: "Results will only show in DashProfit and in Shortcuts. Tap to open Settings.", state: .problem)
            }
            .buttonStyle(.plain)
        }
    }
}

struct ChecklistRow: View {
    enum Status { case done, todo, optional, problem }
    var symbol: String
    var title: String
    var detail: String
    var state: Status

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .frame(width: 26)
                .foregroundStyle(Theme.purple)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: stateSymbol)
                .foregroundStyle(stateColor)
        }
        .contentShape(Rectangle())
    }

    private var stateSymbol: String {
        switch state {
        case .done: return "checkmark.circle.fill"
        case .todo: return "chevron.right.circle"
        case .optional: return "circle.dashed"
        case .problem: return "exclamationmark.triangle.fill"
        }
    }

    private var stateColor: Color {
        switch state {
        case .done: return Theme.purple
        case .todo: return .secondary
        case .optional: return .secondary
        case .problem: return Theme.consider
        }
    }
}
