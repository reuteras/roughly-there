import Foundation

/// What a phone does with a check when nobody has tapped anything. The app and its location push
/// extension both ask here, so that they never differ.
public enum AutomaticAnswer: Hashable, Sendable {
    case send(Answer)
    case leaveOpen(Reason)

    public enum Reason: String, Sendable {
        case stopped = "sharing has stopped"
        case byHand = "automatic answers are off"
        case notTold = "notifications are off"
        case noPosition = "no position"

        /// What the person who asked is told.
        public var waiting: Check.Waiting { self == .noPosition ? .noPosition : .byHand }
    }

    /// - Parameters:
    ///   - state: read again after the wait for a position, in which the owner may have changed their mind.
    ///   - canNotify: whether the owner would see that a check was made.
    ///   - position: only asked for when the check may be answered.
    public static func decide(
        state: @Sendable () async -> LocalState,
        canNotify: @Sendable () async -> Bool, position: @Sendable () async -> Fix?
    ) async -> AutomaticAnswer {
        if let reason = await refusal(state, canNotify) { return .leaveOpen(reason) }
        let fix = await position()
        if let reason = await refusal(state, canNotify) { return .leaveOpen(reason) }
        let latest = await state()
        let answer = AnswerBuilder.answer(
            settings: latest.settings, fix: fix, departure: latest.departure, now: Date())
        // Left open, so that Share still works.
        if answer.content == .unavailable, latest.settings.precision != .nothing { return .leaveOpen(.noPosition) }
        return .send(answer)
    }

    private static func refusal(
        _ state: @Sendable () async -> LocalState, _ canNotify: @Sendable () async -> Bool
    ) async -> Reason? {
        // An answer that nobody here was told about would be a silent check.
        let isTold = await canNotify()
        let state = await state()
        if state.ending != nil { return .stopped }
        if !state.settings.answersAutomatically { return .byHand }
        return isTold ? nil : .notTold
    }
}
