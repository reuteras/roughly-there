/// What the partner gets when checking, as the phone is set up now. Told to the owner in plain words, so that
/// nobody believes that sharing goes both ways when it doesn't.
public enum SharingReach: Hashable, Sendable {
    public enum LocationAccess: Hashable, Sendable { case off, whileUsing, always }

    /// Never a position, since the app has none.
    case noLocation
    /// Never a position, by the owner's own choice.
    case nothing
    /// Only when the owner taps Share now.
    case byHand
    /// By itself while the app is open.
    case whileOpen
    /// By itself, also when the app is closed.
    case automatic

    public init(location: LocationAccess, canNotify: Bool, settings: SharingSettings) {
        if location == .off {
            self = .noLocation
        } else if settings.precision == .nothing, settings.places.isEmpty {
            self = .nothing
        } else if !settings.answersAutomatically || !canNotify {
            self = .byHand
        } else {
            self = location == .always ? .automatic : .whileOpen
        }
    }

    public var sharesPosition: Bool { self != .noLocation && self != .nothing }
}
