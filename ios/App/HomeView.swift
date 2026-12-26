import Accessibility
import MapKit
import RoughlyThereCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var editingPrivateTime = AppDelegate.demo == "private"

    @State private var now = Date()

    private var period: PrivateTime? { model.settings.activePrivateTime(at: max(now, Date())) }
    private var latest: Check? { model.checks.first { $0.direction == .outgoing } }
    private var waitingForMe: [Check] { model.checks.filter { $0.direction == .incoming && $0.state == .pending } }

    var body: some View {
        NavigationStack {
            Form {
                ReachSection()
                OutdatedStatusSection()

                ForEach(waitingForMe) { check in
                    Section("\(model.partnerNameFirst) asks where you are") {
                        ActionButton("Share now") { await model.handleAction("SHARE", check: check.id) }
                        ActionButton("Not available") { await model.handleAction("DECLINE", check: check.id) }
                    }
                }

                Section {
                    AnswerMap(content: latest.flatMap(model.answer(to:))?.content)
                    if let latest { LatestCheck(check: latest) }
                    ActionButton { await model.run { try await model.checkPartner() } } label: {
                        Label("Check where \(model.partnerName) is", systemImage: "location.magnifyingglass")
                    }
                    .disabled(model.busy || latest?.state == .pending || model.state.pair?.remaining == 0)
                } header: {
                    Text(model.partnerNameFirst)
                } footer: {
                    if let left = model.state.pair?.remaining, let limit = model.state.pair?.dailyLimit {
                        Text("\(left) of \(limit) left today. \(model.partnerNameFirst) is notified of each check.")
                    }
                }

                Section {
                    if let period {
                        LabeledContent("Message", value: period.message)
                        LabeledContent("Shows", value: period.precision.title)
                        LabeledContent("Until") { Text(period.end, format: .dateTime.weekday().hour().minute()) }
                        Button("End private time") { model.update { $0.privateTime = nil } }
                    } else {
                        Button { editingPrivateTime = true } label: { Label("Start private time", systemImage: "moon") }
                    }
                } header: {
                    Text("Private time")
                } footer: {
                    if period == nil {
                        Text("Share a message of your choice, and less detail than usual, for a while.")
                    }
                }
            }
            .navigationTitle("Now")
            .refreshable { await model.refresh() }
            .task(id: period) {
                // Redraw when private time ends.
                guard let period else { return }
                try? await Task.sleep(for: .seconds(max(0, period.end.timeIntervalSinceNow)))
                if !Task.isCancelled { now = max(period.end, Date()) }
            }
            .sheet(isPresented: $editingPrivateTime) { PrivateTimeEditor() }
            .task(id: latest?.state == .pending ? latest?.id : nil) {
                if let latest, latest.state == .pending {
                    await model.follow(latest.id)
                    announce(latest.id)
                }
            }
        }
    }

    /// Tells VoiceOver that the answer came. Others see it change on the screen.
    private func announce(_ id: String) {
        guard let check = model.checks.first(where: { $0.id == id }) else { return }
        let message: String
        switch check.state {
        case .pending: return
        case .expired: message = String(localized: "No answer")
        case .answered:
            if let answer = model.answer(to: check) {
                let text = AnswerText(answer, now: Date())
                message = [text.spokenTitle, text.detail].filter { !$0.isEmpty }.joined(separator: ". ")
            } else {
                message = String(localized: "Cannot be read on this phone")
            }
        }
        AccessibilityNotification.Announcement(message).post()
    }
}

private struct LatestCheck: View {
    @Environment(AppModel.self) private var model
    let check: Check

    /// What the other phone said about why it has not answered.
    private var waiting: Text {
        switch check.waiting {
        case .noPosition:
            Text("The other phone has no position right now. \(model.partnerNameFirst) can still tap Share now.")
        case .byHand: Text("Waiting for \(model.partnerName) to tap Share now.")
        case .other, nil: Text("Waiting for an answer")
        }
    }

    var body: some View {
        switch check.state {
        case .pending:
            Label { waiting } icon: { ProgressView() }
        case .expired:
            Text("No answer. The phone may be off or without signal.").foregroundStyle(.secondary)
        case .answered:
            if let answer = model.answer(to: check) {
                AnswerView(answer: answer, showsMap: false)
            } else {
                Text("This answer cannot be read on this phone.").foregroundStyle(.secondary)
            }
        }
    }
}

struct AnswerView: View {
    let answer: Answer
    var showsMap = true

    var body: some View {
        // Redrawn each minute, because "On route" stops being true.
        TimelineView(.everyMinute) { context in
            let text = AnswerText(answer, now: context.date)
            VStack(alignment: .leading, spacing: 4) {
                Text(text.title).font(.headline).accessibilityLabel(text.spokenTitle)
                if !text.detail.isEmpty { Text(text.detail).font(.subheadline).foregroundStyle(.secondary) }
                if showsMap { AnswerMap(content: answer.content) }
            }
        }
    }
}

private extension AnswerText {
    /// VoiceOver would read the arrow in "Work → Home" as "right arrow".
    var spokenTitle: String { title.replacingOccurrences(of: " → ", with: ", ") }
}

/// What an answer shows on a map. Gray when it has no position, so that the screen keeps its layout.
struct AnswerMap: View {
    let content: Answer.Content?

    var body: some View {
        Group {
            switch content {
            case .area(let area)?, .privateTime(_, let area?)?:
                Map(initialPosition: region(area.center, meters: area.sizeMeters * 1.6)) {
                    // A square and no pin: a pin would look like an exact position.
                    MapPolygon(coordinates: area.corners)
                        .foregroundStyle(.tint.opacity(0.2)).stroke(.tint, lineWidth: 2)
                }
                .accessibilityElement(children: .contain).accessibilityLabel("Map of the shared area")
            case let .exact(point, accuracy)?:
                Map(initialPosition: region(point, meters: max(800, accuracy * 3))) {
                    MapCircle(center: point.coordinate, radius: max(15, accuracy))
                        .foregroundStyle(.tint.opacity(0.2)).stroke(.tint, lineWidth: 2)
                }
                .accessibilityElement(children: .contain).accessibilityLabel("Map of the shared position")
            default:
                Rectangle().fill(.quaternary)
                    .overlay { Image(systemName: "map").font(.largeTitle).foregroundStyle(.secondary) }
                    .accessibilityElement().accessibilityLabel("No position to show")
            }
        }
        // A new answer gets a new map, since the camera is only set when a map is made.
        .id(content)
        .frame(height: 220).clipShape(.rect(cornerRadius: 12))
    }

    private func region(_ center: Point, meters: Double) -> MapCameraPosition {
        .region(MKCoordinateRegion(center: center.coordinate, latitudinalMeters: meters, longitudinalMeters: meters))
    }
}

private extension Area {
    var corners: [CLLocationCoordinate2D] {
        let dLat = sizeMeters / 111_320 / 2
        let dLon = dLat / cos(center.latitude * .pi / 180)
        return [(-1.0, -1.0), (-1, 1), (1, 1), (1, -1)].map {
            .init(latitude: center.latitude + $0.0 * dLat, longitude: center.longitude + $0.1 * dLon)
        }
    }
}

/// Says what the partner gets, for as long as something is missing for it to work by itself.
/// The buttons don't say "Allow", which Apple keeps for the question that iOS asks.
struct ReachSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !AppDelegate.isDemo, model.reach != .automatic || !model.notificationsAllowed {
            Section {
                Label(model.reach.text(first: model.partnerNameFirst, name: model.partnerName),
                    systemImage: model.reach.sharesPosition ? "info.circle" : "location.slash")
                switch model.authorization {
                case .authorizedAlways: EmptyView()
                case .authorizedWhenInUse:
                    ActionButton("Set location to \"Always\"") { await model.askForAlways(); return true }
                case .notDetermined:
                    Button("Turn on location") { model.location.askPermission(always: false) }
                default:
                    ActionButton("Turn on location in iPhone Settings") { await model.openSettings(); return true }
                }
                if !model.notificationsAllowed {
                    ActionButton("Turn on notifications") {
                        await model.askForNotifications()
                        if !model.notificationsAllowed { await model.openSettings() }
                        return true
                    }
                }
            } footer: {
                if !model.notificationsAllowed {
                    Text("Notifications are off, so you are not told about checks. Nothing is answered by itself.")
                } else if model.reach == .nothing {
                    Text("Choose how much to share under I share.")
                }
            }
        }
    }
}

struct PrivateTimeEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var message = PrivateTime.suggestedMessages[0]
    @State private var precision = Precision.km10
    @State private var end = Date().addingTimeInterval(2 * 3600)
    @State private var original: PrivateTime?

    private var draft: PrivateTime {
        PrivateTime(message: message, precision: precision, start: .distantPast, end: end)
    }

    private var choices: [Precision] { Precision.allCases.filter { $0 >= max(.m500, model.settings.precision) } }
    private var trimmed: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Message to \(model.partnerName)") {
                    TextField("Message", text: $message)
                        .onChange(of: message) { message = String(message.prefix(PrivateTime.maxMessageLength)) }
                    ForEach(PrivateTime.suggestedMessages, id: \.self) { suggestion in
                        Button { message = suggestion } label: {
                            HStack {
                                Text(suggestion)
                                Spacer()
                                if message == suggestion { Image(systemName: "checkmark") }
                            }
                        }
                        .accessibilityAddTraits(message == suggestion ? .isSelected : [])
                    }
                }
                Section {
                    Picker("Position", selection: $precision) { ForEach(choices, id: \.self) { Text($0.title) } }
                    DatePicker("Until", selection: $end, in: Date()...Date().addingTimeInterval(7 * 86_400))
                } footer: {
                    Text("""
                    Your places and routes are hidden meanwhile. \
                    \(model.partnerNameFirst) sees the message only when checking.
                    """)
                }
            }
            .navigationTitle("Private time").navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard original == nil else { return }
                precision = max(precision, choices[0])
                original = draft
            }
            .cancellable(hasChanges: original != nil && draft != original)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        let period = PrivateTime(message: trimmed, precision: precision, start: Date(), end: end)
                        model.update { $0.privateTime = period }
                        dismiss()
                    }
                    .disabled(trimmed.isEmpty || end <= Date())
                }
            }
        }
    }
}
