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

    /// The number of the last thing this phone told the server about its status.
    public var statusRevision: Int?
    /// Statuses that the server may still have. Nil when that is not known.
    public var leftStatuses: [LeftStatus]? = []

    /// What the server has been told about requests for the exact position. Nil before that.
    public var toldExactRequests: Bool?
    /// Requests for the exact position that the owner has said no to. Only this phone knows.
    public var refusedRequests: [String]?

    public enum Ending: String, Codable, Sendable { case unpair, deleteAccount }

    public init() {}

    /// The partner's request for the exact position that the owner should be asked about.
    public func exactRequest(in checks: [Check]) -> Check? {
        guard settings.allowsExactRequests, ending == nil else { return nil }
        return checks.first {
            $0.direction == .incoming && $0.kind == .exact && $0.state == .pending
                && refusedRequests?.contains($0.id) != true
        }
    }

    /// - Parameter checks: the known ones, so that the list doesn't grow.
    public mutating func refuse(_ request: Check, among checks: [Check]) {
        let open = Set(checks.filter { $0.state == .pending }.map(\.id))
        refusedRequests = (refusedRequests ?? []).filter(open.contains) + [request.id]
    }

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

    public enum Saved: Hashable, Sendable {
        case saved
        /// Not saved, but the older choices are gone, so nothing is shared by them.
        case removed
        /// Not saved, and the older choices are still there.
        case outdated
    }

    /// The extension answers by the file, and nothing without it. So older choices must not stay in it.
    public func save(to url: URL) -> (Saved, (any Error)?) {
        do {
            try write(to: url)
            return (.saved, nil)
        } catch {
            try? FileManager.default.removeItem(at: url)
            return (Self.read(from: url) == .missing ? .removed : .outdated, error)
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
        state.leftStatuses = nil
        return state
    }
}
