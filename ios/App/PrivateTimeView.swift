import RoughlyThereCore
import SwiftUI

/// Starts and ends private time, and sets the detail that it starts with.
struct PrivateTimeSection: View {
    @Environment(AppModel.self) private var model
    @State private var isEditing = AppDelegate.demo == "private"
    @State private var now = Date()

    private var period: PrivateTime? { model.settings.activePrivateTime(at: max(now, Date())) }

    var body: some View {
        Section {
            if let period {
                LabeledContent("Message", value: period.message)
                LabeledContent("Shows", value: period.precision.title)
                LabeledContent("Until") { Text(period.end, format: .dateTime.weekday().hour().minute()) }
                Button("End private time") { model.update { $0.privateTime = nil } }
            } else {
                Button { isEditing = true } label: { Label("Start private time", systemImage: "moon") }
                    .sheet(isPresented: $isEditing) { PrivateTimeEditor() }
                Picker("Detail", selection: Binding(
                    get: { model.settings.privatePrecision },
                    set: { new in model.update { $0.usualPrivatePrecision = new } }
                )) {
                    ForEach(model.settings.privateChoices, id: \.self) { Text($0.title) }
                }
            }
        } header: {
            Text("Private time")
        } footer: {
            if period == nil {
                Text("""
                    Share a message of your choice, and less detail than usual, for a while. The detail is for every \
                    message, and never finer than 500 m, or than your usual one.
                    """)
            }
        }
        .redrawn(at: period?.end, $now)
    }
}

extension View {
    /// For what ends by itself while someone looks at it.
    func redrawn(at end: Date?, _ now: Binding<Date>) -> some View {
        task(id: end) {
            guard let end else { return }
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            if !Task.isCancelled { now.wrappedValue = max(end, Date()) }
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
                    Picker("Position", selection: $precision) {
                        ForEach(model.settings.privateChoices, id: \.self) { Text($0.title) }
                    }
                    DatePicker("Until", selection: $end, in: Date()...Date().addingTimeInterval(7 * 86_400))
                } footer: {
                    Text("""
                    Your places and routes are hidden meanwhile. \
                    \(model.partnerNameFirst) sees the message only when checking. \
                    You are still notified, but without sound.
                    """)
                }
            }
            .navigationTitle("Private time").navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard original == nil else { return }
                precision = model.settings.privatePrecision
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
