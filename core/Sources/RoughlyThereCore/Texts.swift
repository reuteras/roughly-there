import Foundation

/// The texts of this package, in the language of the app. English texts are their own keys.
enum Texts {
    static let bundle = Bundle.module

    static func resources(in language: String) -> Bundle? {
        bundle.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))
    }

    /// What went wrong, by the code from the server. Nil for codes that only a programmer meets.
    static func error(_ code: String, bundle: Bundle = Texts.bundle) -> String? {
        errors[code].map { String(localized: $0, bundle: bundle) }
    }

    static let errors: [String: String.LocalizationValue] = [
        "already_paired": "One of you is already paired.",
        "bad_response": "The server could not be reached.",
        "check_closed": "This check already has an answer or has expired.",
        "check_pending": "Your last check is still waiting for an answer.",
        "daily_limit": "No checks left today.",
        "invite_not_found": "This invite is used or has expired.",
        "nobody_waiting": "They are no longer waiting for you.",
        "not_paired": "You are not paired.",
        "partner_app_old": "Your partner needs to update the app and open it first.",
        "rate_limited": "Too many attempts. Try again later."
    ]
}
