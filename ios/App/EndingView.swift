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
                VStack(spacing: 8) {
                    Text("""
                        This phone no longer answers checks, but the server could not be told yet. The app keeps \
                        trying while it is open.
                        """)
                    if model.state.leftStatuses == nil {
                        Text("""
                            Until then, your partner may see a status that this phone left earlier, \
                            for at most 24 hours.
                            """)
                    } else if let until = model.state.outdatedStatus(canNotify: true, now: Date()) {
                        Text("""
                            Until then, your partner may see a status that this phone left earlier, but not after \
                            \(until.formatted(.dateTime.weekday().hour().minute())).
                            """)
                    }
                }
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
