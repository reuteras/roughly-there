import RoughlyThereCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingUnpair = false
    @State private var confirmingDelete = false
    @State private var path: [String] = AppDelegate.demo == "history" ? ["history"] : []

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section {
                    TextField("Partner's name", text: Binding(
                        get: { model.state.partnerName }, set: model.setPartnerName))
                } header: { Text("Partner's name") } footer: { Text("Stays on this phone.") }

                Section {
                    let mine = model.state.pair?.myDailyMax ?? 3
                    Stepper("At most \(mine) a day", value: Binding(get: { mine }, set: { new in
                        Task { await model.run { try await model.setDailyMax(new) } }
                    }), in: 0...20)
                    .disabled(model.busy)
                    LabeledContent("Applies to both of you", value: String(
                        localized: "\(model.state.pair?.dailyLimit ?? 0) a day"))
                } header: { Text("Checks") } footer: {
                    Text("The lower of your two numbers applies to both, so raising it takes both of you.")
                }

                Section {
                    NavigationLink(value: "history") { Label("History", systemImage: "clock") }
                } footer: { Text("Every check, with exactly what was shown.") }

                Section {
                    Button("Stop sharing with \(model.partnerName)", role: .destructive) { confirmingUnpair = true }
                    Button("Delete my account", role: .destructive) { confirmingDelete = true }
                } footer: { Text("Takes effect at once and erases the shared history. No approval is needed.") }

                AboutSection()
            }
            .navigationTitle("Settings")
            .navigationDestination(for: String.self) { _ in HistoryView() }
            .toolbar {
                // The confirmation closes at once, so show here that the server is being asked.
                if model.busy { ToolbarItem(placement: .topBarTrailing) { ProgressView() } }
            }
            .confirmationDialog("Stop sharing?", isPresented: $confirmingUnpair, titleVisibility: .visible) {
                Button("Stop sharing", role: .destructive) { Task { await model.run { try await model.unpair() } } }
            } message: { Text("Neither of you can check the other after this.") }
            .confirmationDialog("Delete your account?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete account", role: .destructive) {
                    Task { await model.run { try await model.deleteAccount() } }
                }
            } message: { Text("Everything about you is removed from the server and this phone.") }
        }
    }
}

/// Pages on the site. Also shown before pairing, so that the policy can be read first. Apple requires it in the app.
struct AboutSection: View {
    private var site: String {
        Bundle.main.preferredLocalizations.first == "sv" ? "https://roughlythere.app/sv/" : "https://roughlythere.app/"
    }

    private var version: String {
        let value = { (key: String) in Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "?" }
        return "\(value("CFBundleShortVersionString")) (\(value("CFBundleVersion")))"
    }

    var body: some View {
        Section {
            link("Privacy policy", icon: "lock.doc", page: "privacy")
            link("Help", icon: "questionmark.circle", page: "support")
        } footer: {
            Text("Version \(version)")
        }
    }

    @ViewBuilder private func link(_ title: LocalizedStringKey, icon: String, page: String) -> some View {
        if let url = URL(string: site + page) {
            Link(destination: url) { Label(title, systemImage: icon) }
        }
    }
}
