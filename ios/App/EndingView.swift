import SwiftUI

/// Shown after the owner has chosen to leave, until the server knows. Usually only for a moment.
struct EndingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("Sharing has stopped", systemImage: "hand.raised")
        } description: {
            if model.busy {
                ProgressView()
            } else {
                Text("""
                    This phone no longer answers checks, but the server could not be told yet. The app keeps trying \
                    while it is open. Until then, your partner may see a status that this phone left earlier, \
                    for at most 24 hours.
                    """)
            }
        } actions: {
            if !model.busy { ActionButton("Try again") { await model.finishEnding() } }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { await model.finishEnding() }
            }
        }
    }
}
