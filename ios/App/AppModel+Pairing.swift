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

    /// Also turns down someone who used the invite.
    func unpair() async throws {
        try await api.unpair()
        endPairing()
    }

    func endPairing() {
        state.pair = nil
        state.partnerName = ""
        save()
        checks = []
        identity?.pairSecret = nil
        identity?.openInviteID = nil
        do { try identity?.save() } catch {
            Log.storage.error("Keys not saved after unpairing: \(error.localizedDescription, privacy: .public)")
        }
    }

    func deleteAccount() async throws {
        try await api.deleteAccount()
        forgetEverything()
    }

    func forgetEverything() {
        Identity.delete()
        identity = nil
        checks = []
        state = LocalState()
        save()
        updateWatchedRegions()
    }
}
