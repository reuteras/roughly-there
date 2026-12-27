import RoughlyThereCore
import SwiftUI

/// Shown when Apple has given the phone no address, so that nobody waits for an answer without knowing why.
struct UnreachableSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isUnreachable {
            Section {
                Label("Checks can't reach this phone while the app is closed", systemImage: "bell.slash")
            } footer: {
                Text("""
                    iOS has not given the app an address for notifications. The app keeps asking, and looks for checks \
                    while it is open. Restarting the iPhone can help.
                    """)
            }
        }
    }
}

/// Shown while the server can't be told about a choice, and may hand over what was left with it before.
struct OutdatedStatusSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let until = model.state.outdatedStatus(canNotify: model.notificationsAllowed, now: Date())
        // When the phone doesn't know what it left, there may be something.
        if model.isServerBehind, until != nil || model.state.leftStatuses == nil {
            Section {
                Label("The server doesn't know about your latest choice yet", systemImage: "icloud.slash")
                ActionButton("Try again") { await model.syncDeposit(); return true }
            } footer: {
                if let until {
                    Text("""
                        Until it does, \(model.partnerName) may get a status that this phone left earlier, \
                        but not after \(until.formatted(.dateTime.weekday().hour().minute())).
                        """)
                } else {
                    Text("""
                        Until it does, \(model.partnerName) may get a status that this phone left earlier, \
                        for at most 24 hours.
                        """)
                }
            }
        }
    }
}
