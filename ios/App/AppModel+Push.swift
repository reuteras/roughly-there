import Foundation
import RoughlyThereCore

/// Telling the server how to reach this phone through Apple.
extension AppModel {
    func received(deviceToken: Data) async {
        self.deviceToken = deviceToken.hex
        await sendDeviceToken()
    }

    /// Follows the location permission, so that the server only starts the extension when it can work.
    func received(locationPush address: LocationPushAddress) {
        guard address != locationPush else { return }
        locationPush = address
        Task { await sendDeviceToken() }
    }

    func sendDeviceToken() async {
        guard let deviceToken, identity != nil else { return }
        let environment = API.pushEnvironment
        do {
            try await api.setDevice(apnsToken: deviceToken, environment: environment, location: locationPush)
            Log.push.info("Device token sent to the server (\(environment, privacy: .public))")
        } catch {
            // Without it the server can't wake this phone. Sent again at the next launch.
            Log.push.error("Device token not sent: \(error.localizedDescription, privacy: .public)")
        }
    }
}
