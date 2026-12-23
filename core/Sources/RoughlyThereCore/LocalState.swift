import Foundation

/// Everything the app remembers apart from its secrets, in one file that stays on the phone.
public struct LocalState: Codable, Hashable, Sendable {
    public var settings = SharingSettings()
    public var partnerName = ""
    public var departure: Departure?
    public var pair: PairState?

    public init() {}

    public enum Stored: Hashable, Sendable {
        case found(LocalState)
        case missing
        case unreadable
    }

    public static func read(from url: URL) -> Stored {
        do {
            return .found(try JSONDecoder().decode(LocalState.self, from: Data(contentsOf: url)))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .missing
        } catch {
            return .unreadable
        }
    }

    /// What to start with, or nil when the owner's choices are lost. The usual settings
    /// may share more than the owner had chosen, so they are only for a new account.
    public static func restored(from stored: Stored, hasAccount: Bool) -> LocalState? {
        switch stored {
        case .found(let state): state
        case .missing: hasAccount ? nil : LocalState()
        case .unreadable: nil
        }
    }

    /// Shares nothing until the owner chooses again.
    public static var closed: LocalState {
        var state = LocalState()
        state.settings = .closed
        return state
    }
}
