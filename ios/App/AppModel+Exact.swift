import Foundation
import RoughlyThereCore

/// The partner's requests for the exact position. Nothing here runs by itself, except telling the server about
/// the setting.
extension AppModel {
    /// The one that the owner should be asked about.
    var exactRequest: Check? { state.exactRequest(in: checks) }

    /// What a yes would send. Nil without a new position, and in private time.
    func exactAnswer(from fix: Fix?) -> Answer? {
        AnswerBuilder.exact(settings: settings, fix: fix, now: Date())
    }

    /// The owner has seen this position on the map, and said yes.
    func shareExactly(_ fix: Fix, for request: Check) async throws {
        // Private time may have started, and the position grown old, since it was shown.
        guard exactRequest?.id == request.id, let answer = exactAnswer(from: fix) else { return }
        try await send(answer, to: request.id)
        Log.checks.info("Request \(request.id, privacy: .private) answered by hand")
    }

    /// Sends nothing, so that the partner can't tell a no from a phone that nobody looked at.
    func refuse(_ request: Check) {
        state.refuse(request, among: checks)
        save()
    }

    func allowExactRequests(_ allowed: Bool) {
        update { $0.allowsExactRequests = allowed }
        Task { await syncExactRequests() }
    }

    /// Until the server knows, a notification can still come, but the app doesn't show the request.
    func syncExactRequests() async {
        // Again if the owner changes it meanwhile.
        while identity != nil, state.ending == nil, isLoaded,
            state.toldExactRequests != settings.allowsExactRequests {
            let allowed = settings.allowsExactRequests
            // Not known until the server has answered.
            state.toldExactRequests = nil
            save(quietly: true)
            do { try await api.setExactRequests(allowed: allowed) } catch {
                // Tried again while the app is open.
                return Log.sync.error("Setting not sent: \(error.localizedDescription, privacy: .public)")
            }
            state.toldExactRequests = allowed
            save(quietly: true)
        }
    }
}
