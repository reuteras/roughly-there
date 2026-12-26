import Foundation

/// What a phone does with a check when nobody has tapped anything. The app and its location push
/// extension both ask here, so that they never differ.
public enum AutomaticAnswer: Hashable, Sendable {
    case send(Answer)
    case leaveOpen(Reason)

    public enum Reason: String, Sendable {
        case byHand = "automatic answers are off"
        case notTold = "notifications are off"
        case noPosition = "no position"

        /// What the person who asked is told.
        public var waiting: Check.Waiting { self == .noPosition ? .noPosition : .byHand }
    }

    /// - Parameters:
    ///   - canNotify: whether the owner would see that a check was made.
    ///   - position: only asked for when the check may be answered.
    public static func decide(
        settings: SharingSettings, departure: Departure?,
        canNotify: @Sendable () async -> Bool, position: @Sendable () async -> Fix?
    ) async -> AutomaticAnswer {
        guard settings.answersAutomatically else { return .leaveOpen(.byHand) }
        // An answer that nobody here was told about would be a silent check.
        guard await canNotify() else { return .leaveOpen(.notTold) }
        let fix = await position()
        let answer = AnswerBuilder.answer(settings: settings, fix: fix, departure: departure, now: Date())
        // Left open, so that Share still works.
        if answer.content == .unavailable, settings.precision != .nothing { return .leaveOpen(.noPosition) }
        return .send(answer)
    }
}
