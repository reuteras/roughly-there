import UserNotifications

extension UNUserNotificationCenter {
    /// Whether the owner would see that a check was made.
    func showsChecks() async -> Bool {
        let options = await notificationSettings()
        let places = [options.alertSetting, options.lockScreenSetting, options.notificationCenterSetting]
        return options.authorizationStatus == .authorized && places.contains(.enabled)
    }
}
