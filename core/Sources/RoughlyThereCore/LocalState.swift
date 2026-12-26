import Foundation

/// Everything the app remembers apart from its secrets, in one file that stays on the phone.
public struct LocalState: Codable, Hashable, Sendable {
    public var settings = SharingSettings()
    public var partnerName = ""
    public var departure: Departure?
    public var pair: PairState?
    /// Set when the owner has chosen to leave, until the server knows. Nothing is shared meanwhile.
    public var ending: Ending?
    /// Whether the owner has been through the setup for this partner. Nil before that.
    public var isSetUp: Bool?
    /// Whether iOS has been told to ask about "Always", which it only does once. Nil before that.
    public var hasAskedForAlways: Bool?

    public enum Ending: String, Codable, Sendable { case unpair, deleteAccount }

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

    /// Readable while the phone is locked, since checks arrive then too, but not in backups.
    public func write(to url: URL) throws { try Self.store(JSONEncoder().encode(self), at: url) }

    private static func store(_ data: Data, at url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    /// Moves the file, unless that is already done, and returns where it is now. An unreadable one is moved as it is.
    /// The old file is removed only when the new one is in place, so if this throws, it is still there to use.
    public static func moved(from old: URL, to new: URL?) throws -> URL {
        guard let new else { return old }
        let files = FileManager.default
        guard files.fileExists(atPath: old.path) else { return new }
        if !files.fileExists(atPath: new.path) {
            do { try store(Data(contentsOf: old), at: new) } catch {
                // A copy left here would later win over newer choices in the old file.
                try? files.removeItem(at: new)
                throw error
            }
        }
        try? files.removeItem(at: old)
        return new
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
