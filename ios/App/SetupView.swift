import RoughlyThereCore
import SwiftUI

/// Shown once, right after pairing: a name for the partner, and then what the app needs in order to answer.
///
/// Apple wants a screen like this to lead to the question that iOS asks, so the way to say no comes after it.
struct SetupView: View {
    private enum Step: CaseIterable { case name, location, detail, always, notifications, result, more }

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var step = Step.name
    /// What the owner has picked, which iOS then asks about.
    @State private var wantsAlways = true
    /// The question of this step has been asked, so show how to go on without it.
    @State private var asked = false
    /// Waiting for iOS, which can take a while to show its question on a new phone.
    @State private var isAsking = false
    @State private var fix: Fix?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) { content }.padding(24).frame(maxWidth: 480)
        }
        .defaultScrollAnchor(.center)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) { buttons }.controlSize(.large).padding(24).frame(maxWidth: 480)
        }
        .animation(.default, value: step)
        // The answer to a question can also come from iPhone Settings.
        .onChange(of: isDone(step)) { if isDone(step) { advance() } }
        // Back from the question or from iPhone Settings. A yes has led to the next step, so this was a no.
        .onChange(of: phase) { if phase == .active, step == .always, asked, !isDone(step) { wantsAlways = false } }
    }

    @ViewBuilder private var content: some View {
        let name = model.partnerName
        switch step {
        case .name:
            page("person.crop.circle", "What do you call your partner?",
                "The name stays on this phone. Your partner doesn't see it.")
            TextField("Name", text: Binding(get: { model.state.partnerName }, set: model.setPartnerName))
                .textFieldStyle(.roundedBorder).textContentType(.nickname).submitLabel(.continue)
                .onSubmit(advance)
        case .location:
            if model.authorization == .notDetermined {
                page("location", "Share your position with \(name)?",
                    """
                    You choose how exact it is, and change that whenever you like. \
                    \(model.partnerNameFirst) only gets it by checking.
                    """)
            } else {
                page("location.slash", "Location is off",
                    "Without it, \(name) can't see where you are. You can still check where \(name) is.")
            }
        case .detail:
            page("scope", "How exactly?",
                "This is what \(name) sees when checking. You can always choose something else later.")
            DetailChoice(fix: fix).pickerStyle(.menu)
                .task { fix = await model.location.currentFix() }
        case .always:
            page("location.fill", "Answer also when the app is closed?",
                """
                That needs location set to "Always", which iOS then asks you about. \
                The app looks up your position when \(name) checks, and to follow routes you have added.
                """)
            VStack(spacing: 0) {
                choice("Also when the app is closed", always: true)
                Divider()
                choice("Only while the app is open", always: false)
            }
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
        case .notifications:
            page("bell", "Know about every check",
                """
                You are notified each time \(name) checks. Without notifications nothing is answered by itself, \
                since no check may be secret.
                """)
        case .result:
            page(model.reach.sharesPosition ? "checkmark.circle" : "hand.raised", "This is how it works now",
                verbatim: model.reach.text(first: model.partnerNameFirst, name: name))
        case .more:
            page("slider.horizontal.3", "More you can choose",
                "Whenever you like. The tabs are at the bottom of the screen.")
            MoreChoices()
        }
    }

    @ViewBuilder private var buttons: some View {
        switch step {
        case .name, .detail, .result: main("Continue", action: advance)
        case .location:
            if model.authorization == .notDetermined {
                main("Continue") { model.location.askPermission(always: false) }
            } else {
                main("Open iPhone Settings") { Task { await model.openSettings() } }
                Button("Continue without sharing") {
                    // Answers "Not available" at once, instead of leaving the partner to wait for a position.
                    model.update { $0.precision = .nothing }
                    advance()
                }
            }
        case .always:
            // iOS asks only once. After that it is changed in iPhone Settings.
            main(asked && wantsAlways ? "Open iPhone Settings" : "Continue") {
                if wantsAlways { ask { await model.askForAlways() } } else { advance() }
            }
        case .notifications:
            if asked {
                main("Open iPhone Settings") { Task { await model.openSettings() } }
                Button("Continue without notifications", action: advance)
            } else {
                main("Continue") {
                    ask { await model.askForNotifications() }
                }
            }
        case .more: main("Done") { model.finishSetup() }
        }
    }

    private func page(_ icon: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        self.page(icon, Text(title), Text(text))
    }

    private func page(_ icon: String, _ title: LocalizedStringKey, verbatim text: String) -> some View {
        self.page(icon, Text(title), Text(text))
    }

    private func page(_ icon: String, _ title: Text, _ text: Text) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: 56)).foregroundStyle(.tint).accessibilityHidden(true)
            title.font(.title.bold()).accessibilityAddTraits(.isHeader)
            text.foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private func choice(_ title: LocalizedStringKey, always: Bool) -> some View {
        Button { wantsAlways = always } label: {
            HStack {
                Text(title).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: wantsAlways == always ? "checkmark.circle.fill" : "circle").imageScale(.large)
                    .accessibilityHidden(true)
            }
            .padding().contentShape(.rect)
        }
        .buttonStyle(.plain).foregroundStyle(.tint)
        .accessibilityAddTraits(wantsAlways == always ? .isSelected : [])
    }

    private func main(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).opacity(isAsking ? 0 : 1).frame(maxWidth: .infinity)
                .overlay { if isAsking { ProgressView() } }
        }
        .buttonStyle(.borderedProminent).disabled(isAsking)
    }

    private func ask(_ question: @escaping () async -> Void) {
        let current = step
        isAsking = true
        Task {
            await question()
            // A yes has already led to the next step, which has not asked anything yet.
            if step == current { (isAsking, asked) = (false, true) }
        }
        Task {
            // Nobody should be stuck here when iOS takes long.
            try? await Task.sleep(for: .seconds(10))
            if step == current, isAsking { asked = true }
        }
    }

    private func isDone(_ step: Step) -> Bool {
        switch step {
        case .name, .result, .more: false
        case .location: model.locationAccess != .off
        case .detail: model.locationAccess == .off
        // Not asked for when there is no position to share.
        case .always: model.locationAccess != .whileUsing || model.reach == .nothing
        // Not skipped before iOS has said so. Asking again does nothing if they are allowed already.
        case .notifications: model.canNotifyNow == true
        }
    }

    /// To the next step where something is missing.
    private func advance() {
        let later = Step.allCases.drop { $0 != step }.dropFirst()
        step = later.first { !isDone($0) } ?? .more
        (isAsking, asked) = (false, false)
    }
}

/// The other settings, and where they are.
private struct MoreChoices: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            row("house", "Places",
                "Under I share. Shows a name, such as \"At work\", instead of a position.")
            row("tram", "Routes", "Under I share. Shows \"On route\" where there is no signal.")
            row("hand.tap", "Answer automatically", "Under I share. When off, you tap Share now for each check.")
            row("moon", "Private time", "Under I share. A message of your choice, and less detail, for a while.")
            row("scope", "Exact position",
                "Under I share. Your partner can ask for it, and you say yes or no each time.")
            row("number", "Checks", "Under Settings. How many a day, and the history of them all.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ icon: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: icon).foregroundStyle(.tint)
        }
        .accessibilityElement(children: .combine)
    }
}

extension SharingReach {
    /// - Parameter first: the partner's name first in a sentence.
    func text(first: String, name: String) -> String {
        switch self {
        case .automatic:
            String(localized: "\(first) gets an answer by itself, also when the app is closed.")
        case .whileOpen:
            String(localized: """
                \(first) gets an answer by itself only while you have the app open. Otherwise you tap Share now.
                """)
        case .byHand:
            String(localized: "\(first) gets an answer only when you tap Share now.")
        case .nothing:
            String(localized: """
                Location is on, but you have chosen to share no position. You can check \(name), \
                but \(name) can't see where you are.
                """)
        case .noLocation:
            String(localized: """
                You don't share your position. You can check \(name), but \(name) can't see where you are.
                """)
        }
    }
}
