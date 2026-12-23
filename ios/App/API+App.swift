import Foundation
import RoughlyThereCore

/// What the app's build decides about the server.
extension API {
    /// The server this build talks to: `ServerURL` from project.yml. A debug build may use
    /// `ROUGHLYTHERE_SERVER` instead, such as a server on the Mac for the simulator.
    static func forApp(token: String?) -> API {
        #if DEBUG
        let override = ProcessInfo.processInfo.environment["ROUGHLYTHERE_SERVER"]
        #else
        let override: String? = nil
        #endif
        let address = override ?? Bundle.main.object(forInfoDictionaryKey: "ServerURL") as? String ?? ""
        guard let url = URL(string: address) else { fatalError("ServerURL in project.yml is not an address") }
        return API(baseURL: url, token: token)
    }

    /// Which of Apple's push services the device token is for.
    static var pushEnvironment: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }
}
