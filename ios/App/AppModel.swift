import CoreLocation
import CryptoKit
import RoughlyThereCore
import SwiftUI
import UIKit
import UserNotifications

/// One instance for the screens and for background wake-ups.
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    private(set) var state: LocalState
    private(set) var identity: Identity?
    private(set) var checks: [Check] = []
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var notificationsAllowed = true
    var busy = false
    var errorMessage: String?
    var incomingInvite = ""

    @ObservationIgnored let location = LocationService()
    @ObservationIgnored private var deviceToken: String?
    @ObservationIgnored private var answering: Set<String> = []
    @ObservationIgnored private var isLoaded = false

    private init() {
        state = .closed
        load()
        authorization = location.status
        location.onAuthorization = { [weak self] status in
            self?.authorization = status
            self?.updateWatchedRegions()
        }
        location.onEvent = { [weak self] event in self?.handle(event) }
        updateWatchedRegions()
    }

    /// Reads what is stored. Tried again on each use, since iOS can start the app while nothing can be read.
    private func load() {
        guard !isLoaded else { return }
        switch Identity.load() {
        case .locked: return
        case .missing: identity = nil
        case .found(let stored): identity = stored
        }
        isLoaded = true
        if let stored = LocalState.restored(from: LocalState.read(from: LocalState.url), hasAccount: identity != nil) {
            state = stored
        } else {
            errorMessage = String(localized: """
                Your sharing settings could not be read. Nothing is shared until you choose again under I share.
                """)
        }
        Task { await sendDeviceToken() }
    }

    /// Never writes over stored settings that have not been read yet.
    private func save() {
        if isLoaded { state.save() }
    }

    // MARK: Reading

    var isPaired: Bool { state.pair?.paired == true && identity?.pairSecret != nil }
    var partnerName: String { state.partnerName.isEmpty ? String(localized: "Partner") : state.partnerName }
    var settings: SharingSettings { state.settings }

    var invite: Invite? {
        guard let id = identity?.openInviteID, let secret = identity?.pairSecret, !isPaired else { return nil }
        return Invite(inviteID: id, secret: secret)
    }

    /// To compare with the partner's phone before approving.
    var pairingCode: String? { state.pair?.waiting == nil ? nil : cipher?.code }

    func answer(to check: Check) -> Answer? {
        guard let identity, let partner = state.pair?.partnerId, let cipher else { return nil }
        return check.open(with: cipher, me: identity.account.userId, partner: partner)
    }

    private var cipher: PairCipher? {
        guard let identity, let key = state.pair?.partnerPublicKey else { return nil }
        return try? identity.cipher(partnerPublicKey: key)
    }

    private var api: API {
        #if DEBUG
        let override = ProcessInfo.processInfo.environment["ROUGHLYTHERE_SERVER"]
        #else
        let override: String? = nil
        #endif
        let address = override ?? Bundle.main.object(forInfoDictionaryKey: "ServerURL") as? String ?? ""
        guard let url = URL(string: address) else { fatalError("ServerURL in project.yml is not an address") }
        return API(baseURL: url, token: identity?.account.token)
    }

    // MARK: Running

    /// Runs something the user asked for, showing progress and errors.
    @discardableResult
    func run(_ work: () async throws -> Void) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            try await work()
            return true
        } catch {
            Log.sync.error("Failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = error.localizedDescription
            return false
        }
    }

    func refresh() async {
        load()
        updateWatchedRegions()
        _ = await canNotify()
        guard identity != nil else { return }
        do {
            try await loadPair()
            if isPaired { checks = try await api.checks() }
        } catch let error as APIError where error.error == "unauthorized" {
            Log.sync.error("The server no longer knows this account; forgetting it")
            forgetEverything()
        } catch {
            // Offline. What is on screen stays.
            Log.sync.info("Refresh failed: \(error.localizedDescription, privacy: .public)")
        }
        await syncDeposit()
        await answerPending()
    }

    private func loadPair() async throws {
        let hadPartner = isPaired || state.pair?.waiting != nil
        let pair = try await api.pair()
        state.pair = pair
        let hasPartner = pair.paired || pair.waiting != nil
        if hasPartner, identity?.openInviteID != nil {
            identity?.openInviteID = nil
            try identity?.save()
        }
        if hadPartner, !hasPartner { endPairing() }
        save()
    }

    // MARK: Checking

    func checkPartner() async throws {
        let check = try await api.createCheck()
        checks.insert(check, at: 0)
        try await loadPair()
    }

    /// Follows an open check while someone is looking at it.
    func follow(_ id: String) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let check = try? await api.check(id) else { continue }
            if let index = checks.firstIndex(where: { $0.id == id }) { checks[index] = check }
            if check.state != .pending { return }
        }
    }

    // MARK: Being checked

    /// Exactly what the partner would get right now.
    func preview() async -> Answer {
        let fix = await location.currentFix()
        return AnswerBuilder.answer(settings: settings, fix: fix, departure: state.departure, now: Date())
    }

    /// - Parameter confirmed: the user tapped Share, so an empty answer is fine to send.
    func respond(to id: String, confirmed: Bool) async throws {
        load()
        guard confirmed || settings.answersAutomatically else {
            Log.checks.notice("Check \(id, privacy: .private) left open: answering automatically is off")
            return
        }
        guard answering.insert(id).inserted else { return }
        defer { answering.remove(id) }
        // An answer that nobody here was told about would be a silent check.
        if !confirmed {
            guard await canNotify() else {
                Log.checks.notice("Check \(id, privacy: .private) left open: notifications are off")
                return
            }
        }
        let answer = await preview()
        // No position in the background: leave the check open, so that Share still works.
        if !confirmed, answer.content == .unavailable, settings.precision != .nothing {
            Log.checks.notice("Check \(id, privacy: .private) left open: no position")
            return
        }
        do {
            try await send(answer, to: id)
            Log.checks.info("Check \(id, privacy: .private) answered, \(confirmed ? "by hand" : "automatically")")
        } catch {
            Log.checks.error(
                "Check \(id, privacy: .private) not answered: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    func decline(_ id: String) async throws {
        try await send(Answer(content: .unavailable, madeAt: Date()), to: id)
    }

    private func send(_ answer: Answer, to id: String) async throws {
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

    private func answerPending() async {
        for check in checks where check.direction == .incoming && check.state == .pending {
            // respond(to:) logs why a check failed or was left open.
            try? await respond(to: check.id, confirmed: false)
        }
    }

    // MARK: Own settings

    func update(_ change: (inout SharingSettings) -> Void) {
        change(&state.settings)
        save()
        updateWatchedRegions()
        Task { await syncDeposit() }
    }

    func setPartnerName(_ name: String) {
        state.partnerName = name
        save()
    }

    func setDailyMax(_ value: Int) async throws {
        state.pair = try await api.setDailyMax(value)
        save()
    }

    // MARK: Routes

    private func updateWatchedRegions() {
        if isLoaded { location.watch(WatchedRegion.needed(for: settings)) }
    }

    private func handle(_ event: LocationService.Event) {
        load()
        switch event {
        case .left(let place):
            state.departure = Departure(place: place, leftAt: Date())
        case .arrived:
            state.departure = nil
        case .passed(let station):
            state.departure?.lastStation = station
            state.departure?.lastStationAt = Date()
        }
        save()
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            await syncDeposit()
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    /// Makes what the server holds match the current settings. Runs again on every
    /// wake-up, so a failure while offline is repaired later.
    private func syncDeposit() async {
        guard isPaired, let identity, let cipher else { return }
        let isTold = await canNotify()
        do {
            if let deposit = AnswerBuilder.deposit(settings: settings, departure: state.departure,
                canNotify: isTold, now: Date()) {
                let sealed = try cipher.seal(deposit.answer, purpose: .status, author: identity.account.userId)
                try await api.setStatus(sealed, expiresAt: deposit.expiresAt)
            } else {
                try await api.clearStatus()
            }
        } catch {
            // Repaired at the next wake-up.
            Log.sync.error("Stored status not updated: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Notifications

    /// Whether the owner would see that a check was made.
    private func canNotify() async -> Bool {
        let options = await UNUserNotificationCenter.current().notificationSettings()
        let places = [options.alertSetting, options.lockScreenSetting, options.notificationCenterSetting]
        notificationsAllowed = options.authorizationStatus == .authorized && places.contains(.enabled)
        return notificationsAllowed
    }

    func askForNotifications() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        _ = await canNotify()
        UIApplication.shared.registerForRemoteNotifications()
    }

    func received(deviceToken: Data) async {
        self.deviceToken = deviceToken.map { String(format: "%02x", $0) }.joined()
        await sendDeviceToken()
    }

    private func sendDeviceToken() async {
        guard let deviceToken, identity != nil else { return }
        #if DEBUG
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        do {
            try await api.setDevice(apnsToken: deviceToken, environment: environment)
            Log.push.info("Device token sent to the server (\(environment, privacy: .public))")
        } catch {
            // Without it the server can't wake this phone. Sent again at the next launch.
            Log.push.error("Device token not sent: \(error.localizedDescription, privacy: .public)")
        }
    }
}

// MARK: Pairing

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

    private func endPairing() {
        state.pair = nil
        state.partnerName = ""
        save()
        checks = []
        identity?.pairSecret = nil
        identity?.openInviteID = nil
        do {
            try identity?.save()
        } catch {
            Log.storage.error("Keys not saved after unpairing: \(error.localizedDescription, privacy: .public)")
        }
    }

    func deleteAccount() async throws {
        try await api.deleteAccount()
        forgetEverything()
    }

    private func forgetEverything() {
        Identity.delete()
        identity = nil
        checks = []
        state = LocalState()
        save()
        updateWatchedRegions()
    }
}

#if DEBUG
extension AppModel {
    /// Sample content for screenshots. Talks to no server.
    func loadDemo() {
        let demo = Demo(waiting: AppDelegate.demo == "approve")
        (identity, state, checks) = (demo.identity, demo.state, demo.checks)
    }
}
#endif
