import RoughlyThereCore
import SwiftUI

/// Shown while the server can't be told about a choice, and may hand over what was left with it before.
struct OutdatedStatusSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isServerBehind,
            let until = model.state.outdatedStatus(canNotify: model.notificationsAllowed, now: Date()) {
            Section {
                Label("The server doesn't know about your latest choice yet", systemImage: "icloud.slash")
                ActionButton("Try again") { await model.syncDeposit(); return true }
            } footer: {
                Text("""
                    Until it does, \(model.partnerName) may get a status that this phone left earlier, \
                    but not after \(until.formatted(.dateTime.weekday().hour().minute())).
                    """)
            }
        }
    }
}
