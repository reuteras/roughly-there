import CoreLocation
import os
import RoughlyThereCore
import UserNotifications

/// iOS starts this when the partner checks, also when the app has been swiped away. The server sends the
/// notification about the check first. This only reads what the app has stored, and never changes it.
final class LocationPushService: NSObject, CLLocationPushServiceExtension {
    private var work: Task<Void, Never>?
    /// Tells iOS that the work is done. Taken away when used, since it may only be called once.
    private let completion = OSAllocatedUnfairLock<(() -> Void)?>(uncheckedState: nil)

    func didReceiveLocationPushPayload(_ payload: [String: Any], completion: @escaping () -> Void) {
        self.completion.withLockUnchecked { $0 = completion }
        guard let id = payload["checkId"] as? String else { return finish() }
        Log.push.info("Extension started for check \(id, privacy: .private)")
        work = Task { @MainActor in
            await Self.respond(to: id)
            self.finish()
        }
    }

    private func finish() {
        let completion = completion.withLockUnchecked { stored in
            defer { stored = nil }
            return stored
        }
        completion?()
    }

    /// The time is up. The notification is still there, so the owner can answer.
    func serviceExtensionWillTerminate() {
        Log.push.notice("Extension ran out of time")
        work?.cancel()
        finish()
    }

    @MainActor
    private static func respond(to id: String) async {
        guard case .found(let identity) = Identity.load(), identity.ending == nil, let url = LocalState.sharedURL,
            case .found(let state) = LocalState.read(from: url) else {
            Log.checks.error("Check \(id, privacy: .private) left to the app: nothing stored could be read")
            return
        }
        let api = API.forApp(token: identity.account.token)
        // The app may write new choices while this runs. If they can't be read, nothing is shared.
        let current = { @Sendable () async -> LocalState in
            guard case .found(let identity) = Identity.load(), identity.ending == nil,
                case .found(let state) = LocalState.read(from: url) else { return .closed }
            return state
        }
        let finder = PositionFinder(inBackground: false)
        do {
            // The approval may have come after the app last looked.
            let pair = state.pair?.paired == true ? state.pair : try await api.pair()
            guard pair?.paired == true, let key = pair?.partnerPublicKey,
                let cipher = try identity.cipher(partnerPublicKey: key) else { return }
            let decision = await AutomaticAnswer.decide(
                state: current,
                canNotify: { await UNUserNotificationCenter.current().showsChecks() },
                position: { await finder.currentFix() })
            switch decision {
            case .send(let answer):
                let sealed = try cipher.seal(answer, purpose: .check(id: id), author: identity.account.userId)
                _ = try await api.answer(id, with: sealed)
                Log.checks.info("Check \(id, privacy: .private) answered by the extension")
            case .leaveOpen(let reason):
                Log.checks.notice("Check \(id, privacy: .private) left open: \(reason.rawValue, privacy: .public)")
                let revision = await current().statusRevision
                try await api.markWaiting(id, reason: reason.waiting, revision: revision)
            }
        } catch let error as APIError where error.error == "check_closed" {
            Log.checks.info("Check \(id, privacy: .private) already had an answer")
        } catch {
            Log.checks.error("Check \(id, privacy: .private) failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
