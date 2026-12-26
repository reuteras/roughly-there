import RoughlyThereCore
import UIKit

/// What the phone is allowed to do, and the setup that asks for it.
extension AppModel {
    var needsSetup: Bool { isPaired && state.isSetUp != true }

    var locationAccess: SharingReach.LocationAccess {
        switch authorization {
        case .authorizedAlways: .always
        case .authorizedWhenInUse: .whileUsing
        default: .off
        }
    }

    var reach: SharingReach {
        SharingReach(location: locationAccess, canNotify: notificationsAllowed, settings: settings)
    }

    /// Couples who paired before there was a setup only see it if something is missing.
    func skipSetupIfDone() {
        if state.pair?.paired == true, state.isSetUp == nil, !state.partnerName.isEmpty,
            location.status == .authorizedAlways { state.isSetUp = true }
    }

    func finishSetup() {
        state.isSetUp = true
        save()
    }

    /// iOS asks about "Always" only once, and doesn't say if it did. So the next time, this opens iPhone Settings.
    func askForAlways() async {
        if !askOnceForAlways() { await openSettings() }
    }

    /// False if iOS has no question left to ask.
    @discardableResult func askOnceForAlways() -> Bool {
        guard locationAccess == .whileUsing, state.hasAskedForAlways != true else { return false }
        state.hasAskedForAlways = true
        save()
        location.askPermission(always: true)
        return true
    }

    func openSettings() async {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        await UIApplication.shared.open(url)
    }
}
