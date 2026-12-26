import SwiftUI

extension View {
    /// Adds Cancel to a sheet. With changes, it asks before they are lost, and swiping down doesn't close the sheet.
    func cancellable(hasChanges: Bool) -> some View { modifier(Cancellable(hasChanges: hasChanges)) }
}

private struct Cancellable: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let hasChanges: Bool
    @State private var confirming = false

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(hasChanges)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasChanges { confirming = true } else { dismiss() } }
                }
            }
            .confirmationDialog("Discard your changes?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
            }
    }
}
