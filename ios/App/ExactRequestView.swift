import RoughlyThereCore
import SwiftUI

/// The partner asks for the exact position. Shows what a yes would send, before it is sent.
struct ExactRequestSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    let request: Check
    @State private var fix: Fix?
    @State private var isLooking = true
    @State private var now = Date()

    private var period: PrivateTime? { model.settings.activePrivateTime(at: max(now, Date())) }
    private var answer: Answer? { model.exactAnswer(from: fix) }

    var body: some View {
        Section {
            if period != nil {
                Label("Private time is on. End it first, if you want to share your exact position.",
                    systemImage: "moon")
                Button("End private time") { model.update { $0.privateTime = nil } }
            } else if let fix, let answer {
                AnswerView(answer: answer)
                ActionButton("Share once") { await model.run { try await model.shareExactly(fix, for: request) } }
            } else if isLooking {
                Label { Text("Finding your position") } icon: { ProgressView() }
            } else {
                Label("Your phone has no position right now.", systemImage: "location.slash")
            }
            Button("Not now") { model.refuse(request) }
        } header: {
            Text("\(model.partnerNameFirst) asks for your exact position")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if model.location.isApproximate, !AppDelegate.isDemo {
                    Text("Precise Location is off for this app, so the position is far from exact.")
                }
                Text("""
                    The map shows exactly what \(model.partnerName) gets, also when you are at one of your places. \
                    If you choose Not now, nothing is sent, and \(model.partnerName) isn't told.
                    """)
            }
        }
        .redrawn(at: period?.end, $now)
        .task(id: phase) {
            // The position on the map is the one that is sent, so it is kept new.
            while phase == .active, !Task.isCancelled {
                let new = await model.location.exactFix()
                // Without a new one, the last is shown until it is too old to send.
                if new != nil || answer == nil { fix = new }
                isLooking = false
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

/// Asks the partner for the exact position, and tells how it went.
struct ExactRequestRow: View {
    @Environment(AppModel.self) private var model

    private var latest: Check? { model.checks.first { $0.direction == .outgoing && $0.kind == .exact } }
    /// Until the owner of this phone asks for something else.
    private var isUnanswered: Bool {
        latest?.state == .expired && latest?.id == model.checks.first { $0.direction == .outgoing }?.id
    }

    var body: some View {
        Group {
            if latest?.state == .pending {
                Label {
                    Text("""
                        You have asked \(model.partnerName) for the exact position. \
                        The request ends after 15 minutes.
                        """)
                } icon: { ProgressView() }
            } else {
                if isUnanswered {
                    Text("""
                        You didn't get the exact position. \(model.partnerNameFirst) may not have seen the request, \
                        may have turned such requests off, or may not want to share it right now.
                        """)
                        .foregroundStyle(.secondary)
                }
                ActionButton { await model.run { try await model.checkPartner(.exact) } } label: {
                    Label("Ask for the exact position", systemImage: "scope")
                }
                .disabled(model.busy || model.state.pair?.remaining == 0)
            }
        }
        .task(id: latest?.state == .pending ? latest?.id : nil) {
            if let latest, latest.state == .pending { await model.follow(latest.id, every: .seconds(10)) }
        }
    }
}

/// Whether the owner wants to be asked at all.
struct ExactRequestsSetting: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle("Allow requests for my exact position", isOn: Binding(
                get: { model.settings.allowsExactRequests },
                set: { model.allowExactRequests($0) }
            ))
        } footer: {
            Text("""
                \(model.partnerNameFirst) can ask, and gets it only if you say yes, one time at a time. When off, you \
                aren't notified, but the requests are in History. \(model.partnerNameFirst) isn't told that it is off.
                """)
        }
    }
}
