import SwiftUI
import UIKit

/// A button for work that takes a moment, such as a request to the server or a GPS fix.
/// While the work runs it shows a spinner and can't be tapped again. When it is done the
/// phone gives a short vibration, for success or for failure. The work shows its own errors.
struct ActionButton<Label: View>: View {
    private let role: ButtonRole?
    private let action: () async -> Bool
    private let label: Label
    @State private var running = false
    @Environment(\.isEnabled) private var isEnabled

    /// `action` returns whether the work succeeded.
    init(role: ButtonRole? = nil, action: @escaping () async -> Bool, @ViewBuilder label: () -> Label) {
        self.role = role
        self.action = action
        self.label = label()
    }

    var body: some View {
        Button(role: role) {
            guard !running else { return }
            running = true
            Task {
                let succeeded = await action()
                running = false
                // Not .sensoryFeedback: the button is often gone by now, such as "Share now".
                UINotificationFeedbackGenerator().notificationOccurred(succeeded ? .success : .error)
            }
        } label: {
            HStack {
                // A label with an icon would turn black, and look more like a button than one that works.
                if isEnabled { label } else { label.foregroundStyle(.secondary) }
                if running {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(running)
    }
}

extension ActionButton where Label == Text {
    init(_ title: LocalizedStringKey, role: ButtonRole? = nil, action: @escaping () async -> Bool) {
        self.init(role: role, action: action) { Text(title) }
    }
}
