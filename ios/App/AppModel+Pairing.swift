import CryptoKit
import Foundation
import RoughlyThereCore

/// Pairing: an account on the server, invites, approval, and ending the pair.
extension AppModel {
    private func register() async throws {
        load()
        guard isLoaded else {
            throw APIError(error: "keychain", message: String(
                localized: "The keychain could not be read. Try again in a moment."))
        }
        guard identity == nil else { return }
        let key = Curve25519.KeyAgreement.PrivateKey()
        let account = try await api.register(publicKey: key.publicKey.rawRepresentation)
        let new = Identity(account: account, privateKey: key.rawRepresentation)
        try new.save()
        identity = new
        save()
        await sendDeviceToken()
    }

    func createInvite() async throws {
        try await register()
        let ticket = try await api.createInvite()
        identity?.pairSecret = Invite.newSecret()
        identity?.openInviteID = ticket.inviteId
        try identity?.save()
    }

    func join(_ text: String) async throws {
        guard let invite = Invite(text) else {
            throw APIError(error: "invite", message: String(
                localized: "That is not a Roughly There invite. Copy the whole link."))
        }
        try await register()
        let pair = try await api.acceptInvite(invite.inviteID)
        identity?.pairSecret = invite.secret
        identity?.openInviteID = nil
        try identity?.save()
        state.pair = pair
        save()
        incomingInvite = ""
    }

    func approve() async throws {
        guard let partner = state.pair?.partnerId else { return }
        state.pair = try await api.approvePair(partnerId: partner)
        save()
    }

    /// Leaving takes effect on this phone first, also when the server can't be reached.
    /// Unpairing also turns down someone who used the invite.
    func end(_ ending: LocalState.Ending) async {
        state.ending = ending
        // In two places, so that a full phone can't make the extension go on. Without the secret nothing can be
        // encrypted for the partner either.
        identity?.ending = ending
        identity?.pairSecret = nil
        var isKept = false
        do {
            try identity?.save()
            isKept = true
        } catch {
            Log.storage.error("Leaving not saved with the keys: \(error.localizedDescription, privacy: .public)")
        }
        save(quietly: isKept)
        busy = true
        defer { busy = false }
        await finishEnding()
    }

    /// Tells the server, and then erases what is left here. Tried again on every wake-up until it works.
    @discardableResult
    func finishEnding() async -> Bool {
        guard let ending = state.ending else { return true }
        guard identity != nil else {
            // Stopped halfway through the erasing.
            forgetEverything()
            return true
        }
        guard !isFinishing else { return false }
        isFinishing = true
        defer { isFinishing = false }
        do {
            switch ending {
            case .unpair: try await api.unpair()
            case .deleteAccount: try await api.deleteAccount()
            }
        } catch let error as APIError where error.error == "not_paired" {
            // An earlier try worked but its reply was lost, or the partner was first.
        } catch let error as APIError where error.error == "unauthorized" {
            // The account is gone already.
            forgetEverything()
            return true
        } catch {
            Log.sync.error("The server doesn't know yet: \(error.localizedDescription, privacy: .public)")
            return false
        }
        if ending == .deleteAccount { forgetEverything() } else { endPairing() }
        return true
    }

    func endPairing() {
        state.ending = nil
        state.isSetUp = nil
        state.pair = nil
        state.partnerName = ""
        // The server removes it with the pair.
        state.leftStatuses = []
        isServerBehind = false
        save()
        (checks, hasOlderChecks) = ([], false)
        identity?.ending = nil
        identity?.pairSecret = nil
        identity?.openInviteID = nil
        do { try identity?.save() } catch {
            Log.storage.error("Keys not saved after unpairing: \(error.localizedDescription, privacy: .public)")
        }
    }

    func forgetEverything() {
        Identity.delete()
        identity = nil
        (checks, hasOlderChecks) = ([], false)
        state = LocalState()
        save()
        updateWatchedRegions()
    }
}
