import Foundation
import RoughlyThereCore
import UIKit
import UserNotifications

/// Telling the server how to reach this phone through Apple.
extension AppModel {
    func received(deviceToken: Data) async {
        self.deviceToken = deviceToken.hex
        isUnreachable = false
        await sendDeviceToken()
    }

    /// Follows the location permission, so that the server only starts the extension when it can work.
    func received(locationPush address: LocationPushAddress) {
        guard address != locationPush else { return }
        locationPush = address
        Task { await sendDeviceToken() }
    }

    /// While the app is open, so that a check is answered also when its notification is late or never comes.
    func lookForChecks() async {
        while true {
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            if deviceToken == nil {
                isUnreachable = true
                UIApplication.shared.registerForRemoteNotifications()
            } else if !isDeviceSent {
                await sendDeviceToken()
            }
            await syncExactRequests()
            // Offline: the next try is soon.
            guard isPaired, let newest = try? await api.checks(), isPaired else { continue }
            let known = Set(checks.map(\.id))
            show(newest.keeping(CheckPage(checks: checks, more: hasOlderChecks)))
            for check in newest.checks
            where check.direction == .incoming && check.state == .pending
                && (!known.contains(check.id) || unsent.contains(check.id)) {
                if check.isUsual || exactRequest?.id == check.id { await tell(about: check) }
                // respond(to:) logs why a check failed or was left open.
                if check.isUsual { try? await respond(to: check.id, confirmed: false) }
            }
        }
    }

    /// Whether there has been a notification about this very check, from Apple or from the app itself.
    func isTold(of id: String) -> Bool {
        told.contains(id) || checks.first { $0.id == id }?.notified == true
    }

    /// Whether this very check may be answered without a tap.
    func canNotify(about id: String) async -> Bool { await canNotify() && isTold(of: id) }

    /// No check may be silent. Shows the notification that the server sends, when Apple hasn't accepted that one.
    func tell(about check: Check) async {
        guard !isTold(of: check.id) else { return }
        let content = UNMutableNotificationContent()
        content.title = check.isUsual ? String(localized: "Location check") : String(localized: "Exact position")
        content.body = check.isUsual ? String(localized: "Your partner asked where you are.")
            : String(localized: "Your partner asks for your exact position.")
        content.sound = settings.activePrivateTime(at: Date()) == nil ? .default : nil
        content.categoryIdentifier = check.isUsual ? "CHECK" : "EXACT"
        content.userInfo = ["checkId": check.id]
        do {
            let request = UNNotificationRequest(identifier: check.id, content: content, trigger: nil)
            try await UNUserNotificationCenter.current().add(request)
            told.insert(check.id)
        } catch { Log.push.error("No notification: \(error.localizedDescription, privacy: .public)") }
    }

    func sendDeviceToken() async {
        guard let deviceToken, identity != nil else { return }
        let environment = API.pushEnvironment
        isDeviceSent = false
        do {
            try await api.setDevice(apnsToken: deviceToken, environment: environment, location: locationPush)
            isDeviceSent = true
            Log.push.info("Device token sent to the server (\(environment, privacy: .public))")
        } catch {
            // Without it the server can't wake this phone. Sent again while the app is open.
            Log.push.error("Device token not sent: \(error.localizedDescription, privacy: .public)")
        }
    }
}
