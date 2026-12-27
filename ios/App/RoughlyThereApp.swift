import RoughlyThereCore
import SwiftUI
import UserNotifications

@main
struct RoughlyThereApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(AppModel.shared)
                .onChange(of: phase, initial: true) {
                    if phase == .active, !AppDelegate.isDemo { Task { await AppModel.shared.refresh() } }
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static var demo: String? {
        #if DEBUG
        ProcessInfo.processInfo.environment["DEMO"]
        #else
        nil
        #endif
    }
    static var isDemo: Bool { demo != nil }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        #if DEBUG
        if let demo = Self.demo, demo != "pairing" { AppModel.shared.loadDemo() }
        #endif
        // Made now, also for a background launch, so that region events are received.
        _ = AppModel.shared
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "CHECK", actions: [
                // Opens the app, since iOS gives a position then even without "Always".
                UNNotificationAction(identifier: "SHARE", title: String(localized: "Share now"),
                    options: [.foreground]),
                UNNotificationAction(identifier: "DECLINE", title: String(localized: "Not available"),
                    options: [.authenticationRequired])
            ], intentIdentifiers: [])
        ])
        application.registerForRemoteNotifications()
        return true
    }

    func application(_: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        Task { await AppModel.shared.received(deviceToken: token) }
    }

    func application(_: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Log.push.error("No push: \(error.localizedDescription, privacy: .public)")
    }

    /// Wakes the app, also in the background, when the partner checks.
    /// The completion handler form, not the async one: the async form gets the notification's
    /// contents sent across actors, which Swift 6 doesn't allow.
    func application(
        _: UIApplication,
        didReceiveRemoteNotification info: [AnyHashable: Any],
        fetchCompletionHandler completion: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        // An "answer" notification also names a check, but one made by this person.
        guard let id = info["checkId"] as? String,
            (info["aps"] as? [String: Any])?["category"] as? String == "CHECK" else {
            completion(.noData)
            return
        }
        Log.push.info("Woken for check \(id, privacy: .private)")
        AppModel.shared.told.insert(id)
        Task {
            do {
                // respond(to:) logs the outcome.
                try await AppModel.shared.respond(to: id, confirmed: false)
                completion(.newData)
            } catch {
                completion(.failed)
            }
        }
    }

    func userNotificationCenter(_: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        if let id = notification.request.content.userInfo["checkId"] as? String { AppModel.shared.told.insert(id) }
        Task { await AppModel.shared.refresh() }
        return [.banner, .list, .sound]
    }

    func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["checkId"] as? String else { return }
        let action = response.actionIdentifier
        // Where the check is, or its answer.
        if action != "DECLINE" { AppModel.shared.tab = "home" }
        await AppModel.shared.handleAction(action, check: id)
    }
}

extension AppModel {
    /// Returns whether it worked. A share that comes too late counts, since the check
    /// already had an answer, most likely from this phone in the background.
    @discardableResult
    func handleAction(_ action: String, check id: String) async -> Bool {
        var succeeded = true
        do {
            switch action {
            case "SHARE": try await respond(to: id, confirmed: true)
            case "DECLINE": try await decline(id)
            default: break
            }
        } catch let error as APIError where error.error == "check_closed" {
            Log.checks.notice("\(action, privacy: .public) on check \(id, privacy: .private) came too late")
            if action == "DECLINE" {
                errorMessage = String(localized: """
                    Too late: this check already had an answer, or has expired. History shows what was sent.
                    """)
                succeeded = false
            }
        } catch {
            let reason = error.localizedDescription
            Log.checks.error("\(action, privacy: .public) \(id, privacy: .private) failed: \(reason, privacy: .public)")
            errorMessage = reason
            succeeded = false
        }
        await refresh()
        return succeeded
    }
}
