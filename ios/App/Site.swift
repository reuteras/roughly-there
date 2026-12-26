import Foundation

/// The site, in the app's language: `SiteURL` from project.yml.
enum Site {
    static var root: URL {
        let address = Bundle.main.object(forInfoDictionaryKey: "SiteURL") as? String ?? ""
        guard let url = URL(string: address) else { fatalError("SiteURL in project.yml is not an address") }
        return Bundle.main.preferredLocalizations.first == "sv" ? url.appending(path: "sv") : url
    }

    static func page(_ name: String) -> URL { root.appending(path: name) }
}
