#if DEBUG
import CryptoKit
import Foundation
import RoughlyThereCore

/// Sample content for screenshots.
struct Demo {
    let identity: Identity
    private(set) var state = LocalState()
    private(set) var checks: [Check] = []

    /// Where the phone is in screenshots: Mariatorget, outside the sample places.
    static var position: Fix {
        Fix(point: Point(latitude: 59.3171, longitude: 18.0637), accuracy: 10, date: Date())
    }

    /// - Parameter waiting: someone has used the invite, but is not approved yet.
    /// - Parameter asked: the partner asks for the exact position.
    init(waiting: Bool, asked: Bool = false) {
        let key = Curve25519.KeyAgreement.PrivateKey(), secret = Invite.newSecret()
        identity = Identity(account: Account(userId: "me", token: "demo"), privateKey: key.rawRepresentation,
                            pairSecret: secret)
        let swedish = Bundle.main.preferredLocalizations.first == "sv"
        let atWork = swedish ? "På jobbet" : "At work"
        let work = Place(label: atWork, center: Point(latitude: 59.3326, longitude: 18.0649), radius: 250)
        let home = Place(label: swedish ? "Hemma" : "Home",
            center: Point(latitude: 59.2930, longitude: 18.0830), radius: 80)
        let gym = Place(label: swedish ? "På gymmet" : "At the gym",
            center: Point(latitude: 59.3155, longitude: 18.0340), radius: 60)
        if waiting {
            state.pair = PairState(paired: false, waiting: .yourApproval, partnerId: "partner",
                partnerPublicKey: key.publicKey.rawRepresentation)
            return
        }
        state.partnerName = "Anna"
        state.isSetUp = AppDelegate.demo != "setup"
        state.settings.places = [work, home, gym]
        state.settings.routes = [Route(from: home.id, to: work.id, stations: [
            Station(name: "Slussen", center: Point(latitude: 59.3195, longitude: 18.0722))], usualMinutes: 35)]
        state.pair = PairState(paired: true, partnerId: "partner", partnerPublicKey: key.publicKey.rawRepresentation,
            myDailyMax: 5, dailyLimit: 3, remaining: 2)
        let now = Date()
        let cipher = try? identity.cipher(partnerPublicKey: key.publicKey.rawRepresentation)
        // swiftlint:disable:next large_tuple
        let samples: [(Check.Direction, Double, Answer.Content)] = [
            (.outgoing, 60, .area(Area(containing: Point(latitude: 59.3155, longitude: 18.0340), sizeMeters: 2_000))),
            (.incoming, 4_000, .place(label: atWork, outline: work.outline)),
            (.incoming, 90_000, .privateTime(
                message: swedish ? "Handlar" : "Shopping", area: Area(containing: work.center, sizeMeters: 10_000)))
        ]
        checks = samples.enumerated().compactMap { index, sample in
            let id = "demo\(index)", date = now - sample.1
            let author = sample.0 == .outgoing ? "partner" : "me"
            let sealed = try? cipher?.seal(Answer(content: sample.2, madeAt: date), purpose: .check(id: id),
                author: author)
            return Check(id: id, direction: sample.0, state: .answered, source: .live, answer: sealed,
                createdAt: date, answeredAt: date)
        }
        if asked {
            let request = Check(id: "asked", direction: .incoming, kind: .exact, state: .pending, createdAt: now)
            checks.insert(request, at: 0)
        }
    }
}
#endif
