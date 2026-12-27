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

    // Set only by AppModel and its extensions, also those in AppModel+Pairing.swift.
    var state: LocalState
    var identity: Identity?
    var checks: [Check] = []
    /// The server has more of the history than `checks`.
    var hasOlderChecks = false
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var notificationsAllowed = true
    var busy = false
    var errorMessage: String?
    /// The keychain outlives the app: an account without settings means that the app was removed and installed again.
    var isReinstalled = false
    var incomingInvite = ""
    /// The last try to update the stored status failed. Set only in AppModel+Status.swift.
    var isServerBehind = false
    /// Apple has given no address for notifications. Set only in AppModel+Push.swift.
    var isUnreachable = false

    @ObservationIgnored let location = LocationService()
    // Apple's addresses for this phone. Set only in AppModel+Push.swift.
    @ObservationIgnored var deviceToken: String?
    /// Whether the server has it, with the latest location address.
    @ObservationIgnored var isDeviceSent = false
    @ObservationIgnored var locationPush = LocationPushAddress.unknown
    /// The latest update of the stored status. Set only in AppModel+Status.swift.
    @ObservationIgnored var syncing: Task<Void, Never>?
    /// The server is being told that the owner leaves. Set only in AppModel+Pairing.swift.
    @ObservationIgnored var isFinishing = false
    @ObservationIgnored private var lastSaved = LocalState.Saved.saved
    @ObservationIgnored private var answering: Set<String> = []
    @ObservationIgnored private(set) var isLoaded = false

    private init() {
        state = .closed
        load()
        authorization = location.status
        location.onAuthorization = { [weak self] status in
            self?.authorization = status
            self?.updateWatchedRegions()
            self?.location.updateLocationPush()
        }
        location.onLocationPush = { [weak self] address in self?.received(locationPush: address) }
        location.onEvent = { [weak self] event in self?.handle(event) }
        updateWatchedRegions()
    }

    /// Reads what is stored. Tried again on each use, since iOS can start the app while nothing can be read.
    func load() {
        guard !isLoaded else { return }
        switch Identity.load() {
        case .locked: return
        case .missing: identity = nil
        case .found(let stored): identity = stored
        }
        isLoaded = true
        let stored = LocalState.read(from: LocalState.url)
        if let restored = LocalState.restored(from: stored, hasAccount: identity != nil) {
            state = restored
            skipSetupIfDone()
        } else if identity?.ending != nil {
            Log.storage.notice("No settings, but the owner has chosen to leave")
        } else if stored == .missing {
            isReinstalled = true
        } else {
            errorMessage = String(localized: """
                Your sharing settings could not be read. Nothing is shared until you choose again under I share.
                """)
        }
        state.ending = state.ending ?? identity?.ending
        Task { await sendDeviceToken() }
    }

    /// Never writes over stored settings that have not been read yet.
    /// - Parameter quietly: when it doesn't matter to the owner if this fails.
    func save(quietly: Bool = false) {
        guard isLoaded else { return }
        let saved = state.save()
        defer { lastSaved = saved }
        guard !quietly, saved == .outdated || saved != lastSaved else { return }
        switch saved {
        case .saved: break
        case .removed:
            errorMessage = String(localized: """
                Your choices could not be saved. The iPhone may be full. They apply while the app is running. After \
                that nothing is shared until you choose again under I share.
                """)
        case .outdated:
            errorMessage = String(localized: """
                Your choices could not be saved, so earlier ones may still apply when the app is closed. Turn off \
                location for Roughly There in iPhone Settings, and try again.
                """)
        }
    }

    // MARK: Reading

    /// False as soon as the owner has chosen to leave, also before the server knows.
    var isPaired: Bool { state.ending == nil && state.pair?.paired == true && identity?.pairSecret != nil }
    /// Inside a sentence.
    var partnerName: String { state.partnerName.isEmpty ? String(localized: "your partner") : state.partnerName }
    /// First in a sentence, or alone.
    var partnerNameFirst: String { state.partnerName.isEmpty ? String(localized: "Your partner") : state.partnerName }
    /// On the tab about the partner.
    var partnerTitle: String { state.partnerName.isEmpty ? String(localized: "Partner") : state.partnerName }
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

    var cipher: PairCipher? {
        guard let identity, let key = state.pair?.partnerPublicKey else { return nil }
        return try? identity.cipher(partnerPublicKey: key)
    }

    var api: API { .forApp(token: identity?.account.token) }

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
        // First, since leaving should wait for nothing.
        if state.ending != nil, !(await finishEnding()) { return }
        // For the screens. Not waited for, since iOS can take a minute to answer on a new phone.
        Task { await canNotify() }
        guard identity != nil else { return }
        do {
            try await loadPair()
            if isPaired {
                let newest = try await api.checks()
                show(newest.keeping(CheckPage(checks: checks, more: hasOlderChecks)))
            }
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

    func loadPair() async throws {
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

    func loadOlderChecks() async throws {
        guard let last = checks.last else { return }
        let older = try await api.checks(before: last.id)
        show(CheckPage(checks: checks).followed(by: older))
    }

    func show(_ page: CheckPage) { (checks, hasOlderChecks) = (page.checks, page.more == true) }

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
        // Woken after the owner chose to leave: a chance to tell the server.
        guard state.ending == nil else {
            await finishEnding()
            return
        }
        // Before `answering`, which would make a tap on Share do nothing while the partner is told.
        guard confirmed || settings.answersAutomatically else { return await leftOpen(id, .byHand) }
        guard answering.insert(id).inserted else { return }
        defer { answering.remove(id) }
        let answer: Answer
        if confirmed {
            answer = await preview()
        } else {
            let decision = await AutomaticAnswer.decide(state: { await self.state },
                canNotify: { await self.canNotify() }, position: { await self.location.currentFix() })
            switch decision {
            case .send(let automatic): answer = automatic
            case .leaveOpen(let reason): return await leftOpen(id, reason)
            }
        }
        do { try await send(answer, to: id) } catch let error as APIError where error.error == "check_closed" {
            // For an automatic answer, the extension was most likely first.
            guard !confirmed else { throw error }
            return Log.checks.info("Check \(id, privacy: .private) already had an answer")
        } catch {
            Log.checks.error("Check \(id, privacy: .private) failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
        Log.checks.info("Check \(id, privacy: .private) answered \(confirmed ? "by hand" : "automatically")")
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

    // MARK: Notifications

    /// Whether the owner would see that a check was made.
    @discardableResult func canNotify() async -> Bool {
        notificationsAllowed = await UNUserNotificationCenter.current().showsChecks()
        return notificationsAllowed
    }

    func askForNotifications() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        _ = await canNotify()
        UIApplication.shared.registerForRemoteNotifications()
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
