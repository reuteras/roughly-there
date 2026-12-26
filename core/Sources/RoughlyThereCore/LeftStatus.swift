import Foundation

/// A status that the server may still have, and hand over.
public struct LeftStatus: Codable, Hashable, Sendable {
    public var content: Answer.Content
    public var until: Date

    /// Whether the partner would learn the same thing. A route stays the same while it moves on.
    func says(_ other: Answer.Content) -> Bool {
        if case .onRoute = content, case .onRoute = other { return true }
        return content == other
    }
}

/// What the phone has told the server about its status, and what the server may not know yet.
extension LocalState {
    /// The server never keeps a status for longer.
    static let longestStatus: TimeInterval = 24 * 3600

    /// Call this, and save, before telling the server.
    /// - Parameter deposit: the status to leave, or nil to remove what is there.
    /// - Returns: the number to send with it. The server refuses a status with a lower number than it has seen.
    public mutating func willLeave(_ deposit: Deposit?, now: Date) -> Int {
        // The server's number counts too, since this phone may have lost its own.
        let next = max(statusRevision ?? 0, pair?.statusRevision ?? 0) + 1
        statusRevision = next
        // Without an answer from the server it may have either the new one or those from before.
        if let deposit, let left = leftStatuses {
            let others = left.filter { $0.until > now && !$0.says(deposit.answer.content) }
            leftStatuses = others + [Self.left(deposit, now)]
        }
        return next
    }

    /// The server has confirmed it.
    public mutating func hasLeft(_ deposit: Deposit?, now: Date) {
        leftStatuses = deposit.map { [Self.left($0, now)] } ?? []
    }

    /// Until when the partner may get a status that the owner no longer wants to share. Nil if there is none.
    public func outdatedStatus(canNotify: Bool, now: Date) -> Date? {
        let wanted = ending == nil
            ? AnswerBuilder.deposit(settings: settings, departure: departure, canNotify: canNotify, now: now) : nil
        return leftStatuses?.filter { status in
            status.until > now && wanted.map { status.says($0.answer.content) } != true
        }.map(\.until).max()
    }

    private static func left(_ deposit: Deposit, _ now: Date) -> LeftStatus {
        LeftStatus(content: deposit.answer.content, until: min(deposit.expiresAt, now + longestStatus))
    }
}
