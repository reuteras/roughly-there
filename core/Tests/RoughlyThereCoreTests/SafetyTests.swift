import CryptoKit
import XCTest
@testable import RoughlyThereCore

/// One test for each way the app could share, or fail, against its owner's wishes.
final class SafetyTests: XCTestCase {
    typealias Agreement = Curve25519.KeyAgreement
    let now = Date(timeIntervalSince1970: 1_766_400_000)
    let here = Point(latitude: 59.3, longitude: 18)

    func testNothingIsLeftWithTheServerWhenChecksWouldBeSilent() {
        var settings = SharingSettings()
        settings.privateTime = PrivateTime(message: "Busy", precision: .km10, start: now, end: now + 600)
        XCTAssertNotNil(AnswerBuilder.deposit(settings: settings, departure: nil, canNotify: true, now: now))
        XCTAssertNil(AnswerBuilder.deposit(settings: settings, departure: nil, canNotify: false, now: now))
    }

    func testTheCodeIsSharedByTheTwoAndNobodyElse() throws {
        let (a, b, thief) = (Agreement.PrivateKey(), Agreement.PrivateKey(), Agreement.PrivateKey())
        let secret = Invite.newSecret()
        func code(_ mine: Agreement.PrivateKey, _ other: Agreement.PrivateKey) throws -> String {
            try PairCipher(privateKey: mine, partnerPublicKey: other.publicKey.rawRepresentation, secret: secret).code
        }
        XCTAssertEqual(try code(a, b), try code(b, a))
        XCTAssertNotNil(try code(a, b).range(of: "^[0-9]{3} [0-9]{3}$", options: .regularExpression))
        // Two thieves, since one could have the same code by chance.
        let others = [try code(a, thief), try code(a, Agreement.PrivateKey())]
        XCTAssertNotEqual(others, [try code(a, b), try code(a, b)])
    }

    func testImpossibleAnswersAreNotShown() throws {
        let (a, b) = (Agreement.PrivateKey(), Agreement.PrivateKey())
        let cipher = try PairCipher(privateKey: a, partnerPublicKey: b.publicKey.rawRepresentation, secret: Data())
        func received(_ content: Answer.Content, madeAt: Date? = nil) throws -> Answer? {
            let answer = Answer(content: content, madeAt: madeAt ?? now)
            let sealed = try cipher.seal(answer, purpose: .check(id: "1"), author: "bo")
            return Check(id: "1", direction: .outgoing, state: .answered, source: .live, answer: sealed, createdAt: now)
                .open(with: cipher, me: "anna", partner: "bo")
        }
        func route(minutes: Int) -> Answer.Content {
            .onRoute(RouteStatus(from: "Home", to: "Work", leftAt: now, usualMinutes: minutes))
        }
        let nowhere = Point(latitude: 999, longitude: 18)
        let bad: [Answer.Content] = [
            .area(Area(center: here, sizeMeters: 1e300)), .area(Area(center: here, sizeMeters: -1)),
            .area(Area(center: nowhere, sizeMeters: 500)), .exact(point: nowhere, accuracy: 10),
            .exact(point: here, accuracy: 1e300), .privateTime(message: "Out", area: Area(center: here, sizeMeters: 0)),
            .place(label: String(repeating: "x", count: 5_000)), route(minutes: .max), route(minutes: -1)
        ]
        for content in bad { XCTAssertNil(try received(content), "\(content)") }
        XCTAssertNil(try received(.unavailable, madeAt: Date(timeIntervalSince1970: 1e15)))

        let good: [Answer.Content] = [
            .unavailable, .place(label: "Work"), .exact(point: here, accuracy: 10), route(minutes: 35),
            .privateTime(message: "Out", area: nil)
        ]
        for content in good { XCTAssertEqual(try received(content)?.content, content) }
        for size in Precision.allCases.compactMap(\.cellMeters) {
            XCTAssertNotNil(try received(.area(Area(containing: here, sizeMeters: size))))
        }
    }

    func testAWaitingReasonFromANewerServerStillReads() throws {
        func waiting(_ json: String) throws -> Check.Waiting? {
            let check = #"{"id":"1","direction":"outgoing","state":"pending","createdAt":0"#
            return try JSONDecoder().decode(Check.self, from: Data((check + json + "}").utf8)).waiting
        }
        XCTAssertNil(try waiting(""))
        XCTAssertNil(try waiting(#","waiting":null"#))
        XCTAssertEqual(try waiting(#","waiting":"no_position""#), .noPosition)
        XCTAssertEqual(try waiting(#","waiting":"by_hand""#), .byHand)
        XCTAssertEqual(try waiting(#","waiting":"asleep""#), .other)
    }

    func testALongNameIsCutSoThatItCanBeRead() {
        var settings = SharingSettings()
        settings.places = [Place(label: String(repeating: "x", count: 500), center: here, radius: 100)]
        let answer = AnswerBuilder.answer(settings: settings, fix: Fix(point: here, accuracy: 10, date: now),
            departure: nil, now: now)
        XCTAssertEqual(answer.content, .place(label: String(repeating: "x", count: Place.maxLabelLength)))
    }

    func testLostSettingsAreNeverReplacedByMoreOpenOnes() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(LocalState.read(from: url), .missing)
        XCTAssertEqual(LocalState.restored(from: .missing, hasAccount: false), LocalState())
        XCTAssertNil(LocalState.restored(from: .missing, hasAccount: true), "the app was removed and installed again")

        try Data("{\"settings\":{}}".utf8).write(to: url)
        XCTAssertEqual(LocalState.read(from: url), .unreadable)
        XCTAssertNil(LocalState.restored(from: .unreadable, hasAccount: true))

        var state = LocalState()
        state.settings.precision = .km50
        try JSONEncoder().encode(state).write(to: url)
        XCTAssertEqual(LocalState.restored(from: LocalState.read(from: url), hasAccount: true), state)

        XCTAssertEqual(LocalState.closed.settings.precision, .nothing)
        XCTAssertFalse(LocalState.closed.settings.answersAutomatically)
    }
}
