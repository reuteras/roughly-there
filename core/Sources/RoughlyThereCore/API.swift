import Foundation

public struct Account: Codable, Hashable, Sendable {
    public var userId: String
    public var token: String

    public init(userId: String, token: String) {
        self.userId = userId
        self.token = token
    }
}

public struct InviteTicket: Codable, Hashable, Sendable {
    public var inviteId: String
    public var expiresAt: Date
}

public struct PairState: Codable, Hashable, Sendable {
    /// Someone has joined, but the one who sent the invite has not approved them yet.
    public enum Waiting: String, Codable, Sendable { case yourApproval, partnerApproval }

    public var paired: Bool
    public var waiting: Waiting?
    public var partnerId: String?
    public var partnerPublicKey: Data?
    public var myDailyMax: Int?
    public var dailyLimit: Int?
    public var remaining: Int?
    /// The highest number the server has seen from this phone. Missing from an older server.
    public var statusRevision: Int?

    public init(paired: Bool, waiting: Waiting? = nil, partnerId: String? = nil, partnerPublicKey: Data? = nil,
                myDailyMax: Int? = nil, dailyLimit: Int? = nil, remaining: Int? = nil,
                statusRevision: Int? = nil) {
        self.paired = paired
        self.waiting = waiting
        self.partnerId = partnerId
        self.partnerPublicKey = partnerPublicKey
        self.myDailyMax = myDailyMax
        self.dailyLimit = dailyLimit
        self.remaining = remaining
        self.statusRevision = statusRevision
    }
}

public struct Check: Codable, Hashable, Identifiable, Sendable {
    public enum Direction: String, Codable, Sendable { case outgoing, incoming }
    public enum State: String, Codable, Sendable { case pending, answered, expired }
    public enum Source: String, Codable, Sendable { case live, status }
    public enum Kind: String, Codable, Sendable {
        case usual
        /// A request for the exact position. Only its owner can answer it, one time.
        case exact
        case other

        /// A kind from a newer server is `other`, so that the check can still be read.
        public init(from decoder: Decoder) throws {
            self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
        }
    }
    /// Why the partner's phone left the check open. Says nothing about where it is.
    public enum Waiting: String, Codable, Sendable {
        case noPosition = "no_position", byHand = "by_hand", other

        /// A reason from a newer server is `other`, so that the check can still be read.
        public init(from decoder: Decoder) throws {
            self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
        }
    }

    public var id: String
    public var direction: Direction
    /// Missing from an older server, which only has usual checks.
    public var kind: Kind?
    public var state: State
    public var source: Source?
    public var answer: Data?
    public var createdAt: Date
    public var answeredAt: Date?
    public var waiting: Waiting?
    /// Whether Apple has accepted the notification to the owner of this phone. Missing for the owner's own checks.
    public var notified: Bool?

    /// Whether the owner's settings decide the answer. Nothing else may be answered without asking the owner.
    public var isUsual: Bool { (kind ?? .usual) == .usual }

    public init(id: String, direction: Direction, kind: Kind? = nil, state: State, source: Source? = nil,
                answer: Data? = nil, createdAt: Date, answeredAt: Date? = nil, waiting: Waiting? = nil) {
        self.id = id
        self.direction = direction
        self.kind = kind
        self.state = state
        self.source = source
        self.answer = answer
        self.createdAt = createdAt
        self.answeredAt = answeredAt
        self.waiting = waiting
    }

    /// Both people can open an answer: one to read it, the other to see what was shown.
    public func open(with cipher: PairCipher, me: String, partner: String) -> Answer? {
        guard let answer, let source,
            let opened = try? cipher.open(answer, purpose: source == .live ? .check(id: id) : .status,
                author: direction == .outgoing ? partner : me),
            opened.isPlausible else { return nil }
        return opened
    }
}

/// The newest part of the history, or a part further back.
public struct CheckPage: Codable, Hashable, Sendable {
    public var checks: [Check]
    /// Whether there are older ones. Missing from a server that is older than this app.
    public var more: Bool?

    public init(checks: [Check] = [], more: Bool? = nil) {
        self.checks = checks
        self.more = more
    }

    /// This page with an older one after it.
    public func followed(by older: CheckPage) -> CheckPage {
        let known = Set(checks.map(\.id))
        return CheckPage(checks: checks + older.checks.filter { !known.contains($0.id) }, more: older.more)
    }

    /// The newest page, with what was already read further back, so that a refresh doesn't close the history.
    public func keeping(_ old: CheckPage) -> CheckPage {
        guard more == true, let last = checks.last,
            let index = old.checks.firstIndex(where: { $0.id == last.id }) else {
            return self
        }
        return followed(by: CheckPage(checks: Array(old.checks[(index + 1)...]), more: old.more))
    }
}

public struct APIError: LocalizedError, Codable, Hashable, Sendable {
    public var error: String
    public var message: String

    public init(error: String, message: String) {
        self.error = error
        self.message = message
    }
    public var errorDescription: String? { Texts.error(error) ?? message }
}

/// Apple's address for location pushes to this phone.
public enum LocationPushAddress: Hashable, Sendable {
    /// Not known now. The server keeps what it has.
    case unknown
    /// The owner doesn't allow them. The server removes what it has.
    case notAllowed
    case token(String)
}

struct Device: Encodable {
    var apnsToken: String
    var environment: String
    var location: LocationPushAddress

    private enum Key: CodingKey { case apnsToken, environment, locationToken }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        try container.encode(apnsToken, forKey: .apnsToken)
        try container.encode(environment, forKey: .environment)
        switch location {
        case .unknown: break
        case .notAllowed: try container.encodeNil(forKey: .locationToken)
        case .token(let token): try container.encode(token, forKey: .locationToken)
        }
    }
}

public struct API: Sendable {
    public var baseURL: URL
    public var token: String?
    private let session: URLSession

    public init(baseURL: URL, token: String? = nil) {
        self.baseURL = baseURL
        self.token = token
        let configuration = URLSessionConfiguration.ephemeral
        // A background wake-up lasts about 30 seconds.
        configuration.timeoutIntervalForRequest = 12
        session = URLSession(configuration: configuration)
    }

    private struct Empty: Codable {}

    private func call<Result: Decodable>(
        _ method: String, _ path: String, _ body: (any Encodable)? = nil, query: [URLQueryItem] = []
    ) async throws -> Result {
        let url = baseURL.appending(path: path)
        var request = URLRequest(url: query.isEmpty ? url : url.appending(queryItems: query))
        request.httpMethod = method
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .custom { date, encoder in
                var container = encoder.singleValueContainer()
                try container.encode(Int64(date.timeIntervalSince1970 * 1000))
            }
            request.httpBody = try encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw (try? decoder.decode(APIError.self, from: data))
                ?? APIError(error: "bad_response", message: "The server could not be reached")
        }
        return try decoder.decode(Result.self, from: data)
    }

    public func register(publicKey: Data) async throws -> Account {
        try await call("POST", "v1/register", ["publicKey": publicKey])
    }

    public func deleteAccount() async throws { let _: Empty = try await call("DELETE", "v1/me") }

    public func setDevice(apnsToken: String, environment: String, location: LocationPushAddress) async throws {
        let device = Device(apnsToken: apnsToken, environment: environment, location: location)
        let _: Empty = try await call("PUT", "v1/device", device)
    }

    public func createInvite(timeZone: TimeZone = .current) async throws -> InviteTicket {
        try await call("POST", "v1/invites", ["timeZone": timeZone.identifier])
    }

    public func acceptInvite(_ id: String) async throws -> PairState {
        try await call("POST", "v1/invites/\(id)/accept")
    }

    public func pair() async throws -> PairState { try await call("GET", "v1/pair") }

    /// Names the partner, so that it applies only to the person whose code was compared.
    public func approvePair(partnerId: String) async throws -> PairState {
        try await call("POST", "v1/pair/approve", ["partnerId": partnerId])
    }

    public func unpair() async throws { let _: Empty = try await call("DELETE", "v1/pair") }

    public func setDailyMax(_ value: Int) async throws -> PairState {
        try await call("PUT", "v1/pair/limit", ["dailyMax": value])
    }

    public func createCheck(_ kind: Check.Kind = .usual) async throws -> Check {
        try await call("POST", "v1/checks", ["kind": kind])
    }

    /// Whether the partner's requests for the exact position give a notification. The partner is never told.
    public func setExactRequests(allowed: Bool) async throws {
        let _: Empty = try await call("PUT", "v1/exact-requests", ["allowed": allowed])
    }

    public func check(_ id: String) async throws -> Check { try await call("GET", "v1/checks/\(id)") }

    /// The newest checks, or those older than the check `id`.
    public func checks(before id: String? = nil) async throws -> CheckPage {
        try await call("GET", "v1/checks", query: id.map { [URLQueryItem(name: "before", value: $0)] } ?? [])
    }

    public func answer(_ id: String, with sealed: Data) async throws -> Check {
        try await call("POST", "v1/checks/\(id)/answer", ["answer": sealed])
    }

    /// Tells the person who asked why this phone has not answered yet.
    /// - Parameter revision: of the last status this phone left. Any up to that one is then refused.
    public func markWaiting(_ id: String, reason: Check.Waiting, revision: Int?) async throws {
        struct Body: Encodable { var reason: String; var revision: Int? }
        let body = Body(reason: reason.rawValue, revision: revision)
        let _: Check = try await call("POST", "v1/checks/\(id)/waiting", body)
    }

    /// - Parameter revision: higher each time, so that the server can refuse one that arrives late.
    public func setStatus(_ sealed: Data, expiresAt: Date, revision: Int) async throws {
        struct Body: Encodable { var status: Data; var expiresAt: Date; var revision: Int }
        let body = Body(status: sealed, expiresAt: expiresAt, revision: revision)
        let _: Empty = try await call("PUT", "v1/status", body)
    }

    public func clearStatus(revision: Int) async throws {
        let query = [URLQueryItem(name: "revision", value: String(revision))]
        let _: Empty = try await call("DELETE", "v1/status", query: query)
    }
}
