import Foundation
import RoughlyThereCore

/// Being checked.
extension AppModel {
    /// Exactly what the partner would get right now.
    func preview() async -> Answer {
        let fix = await location.currentFix()
        return AnswerBuilder.answer(settings: settings, fix: fix, departure: state.departure, now: Date())
    }

    /// - Parameter confirmed: the user tapped Share, so an empty answer is fine to send.
    func respond(to id: String, confirmed: Bool) async throws {
        load()
        // Woken after the owner chose to leave: a chance to tell the server.
        guard state.ending == nil else {
            await finishEnding()
            return
        }
        // Only shareExactly(_:for:) answers those.
        guard checks.first(where: { $0.id == id })?.isUsual != false else { return }
        // Before `answering`, which would make a tap on Share do nothing while the partner is told.
        guard confirmed || settings.answersAutomatically else { return await leftOpen(id, .byHand) }
        guard answering.insert(id).inserted else { return }
        defer { answering.remove(id) }
        unsent.remove(id)
        guard let answer = await answer(to: id, confirmed: confirmed) else { return }
        do { try await send(answer, to: id) } catch let error as APIError where error.error == "check_closed" {
            // For an automatic answer, the extension was most likely first.
            guard !confirmed else { throw error }
            return Log.checks.info("Check \(id, privacy: .private) already had an answer")
        } catch {
            Log.checks.error("Check \(id, privacy: .private) failed: \(error.localizedDescription, privacy: .public)")
            if !confirmed { unsent.insert(id) }
            throw error
        }
        Log.checks.info("Check \(id, privacy: .private) answered \(confirmed ? "by hand" : "automatically")")
    }

    /// - Returns: nil when the check was left open.
    private func answer(to id: String, confirmed: Bool) async -> Answer? {
        if confirmed { return await preview() }
        let decision = await AutomaticAnswer.decide(state: { await self.state },
            canNotify: { await self.canNotify(about: id) }, position: { await self.location.currentFix() })
        switch decision {
        case .send(let automatic): return automatic
        case .leaveOpen(let reason):
            await leftOpen(id, reason)
            return nil
        }
    }

    /// Tells the partner why there is no answer yet, so that they don't only see "Waiting".
    private func leftOpen(_ id: String, _ reason: AutomaticAnswer.Reason) async {
        Log.checks.notice("Check \(id, privacy: .private) left open: \(reason.rawValue, privacy: .public)")
        do {
            try await api.markWaiting(id, reason: reason.waiting, revision: state.statusRevision)
        } catch {
            Log.checks.error("Could not say why: \(error.localizedDescription, privacy: .public)")
        }
        // An earlier try to remove a status may have failed.
        await syncDeposit()
    }

    func decline(_ id: String) async throws {
        try await send(Answer(content: .unavailable, madeAt: Date()), to: id)
    }

    func send(_ answer: Answer, to id: String) async throws {
        load()
        // The approval may have come after the last look.
        if !isPaired { try await loadPair() }
        guard isPaired, let identity, let cipher else { return }
        let sealed = try cipher.seal(answer, purpose: .check(id: id), author: identity.account.userId)
        let check = try await api.answer(id, with: sealed)
        if let index = checks.firstIndex(where: { $0.id == id }) {
            checks[index] = check
        } else {
            checks.insert(check, at: 0)
        }
    }

    func answerPending() async {
        for check in checks where check.direction == .incoming && check.state == .pending && check.isUsual {
            await tell(about: check)
            // respond(to:) logs why a check failed or was left open.
            try? await respond(to: check.id, confirmed: false)
        }
    }
}
