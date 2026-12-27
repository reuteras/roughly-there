import RoughlyThereCore
import UserNotifications

/// iOS starts this for each notification about a check, before showing it. It takes the sound away during private
/// time, which only the phone knows about. If it can't, iOS shows the notification as it was sent, with sound.
final class NotificationService: UNNotificationServiceExtension {
    override func didReceive(
        _ request: UNNotificationRequest, withContentHandler show: @escaping (UNNotificationContent) -> Void
    ) {
        guard let url = LocalState.sharedURL, case .found(let state) = LocalState.read(from: url),
            state.settings.activePrivateTime(at: Date()) != nil,
            let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            return show(request.content)
        }
        content.sound = nil
        Log.push.debug("Notification without sound")
        show(content)
    }
}
