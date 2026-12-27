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
            .place(label: String(repeating: "x", count: 5_000)), route(minutes: .max), route(minutes: -1),
            .place(label: "Work", outline: PlaceOutline(center: nowhere, radius: 50)),
            .place(label: "Work", outline: PlaceOutline(center: here, radius: 1e300)),
            .place(label: "Work", outline: PlaceOutline(center: here, radius: 50,
                rectangle: Place.Rectangle(length: -1, width: 50, angle: 0)))
        ]
        for content in bad { XCTAssertNil(try received(content), "\(content)") }
        XCTAssertNil(try received(.unavailable, madeAt: Date(timeIntervalSince1970: 1e15)))

        let good: [Answer.Content] = [
            .unavailable, .place(label: "Work"),
            .place(label: "Work", outline: PlaceOutline(center: here, radius: 50)),
            .exact(point: here, accuracy: 10), route(minutes: 35),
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

    func testACheckSaysWhetherItsOwnerWasNotified() throws {
        func notified(_ json: String) throws -> Bool? {
            let check = #"{"id":"1","direction":"incoming","state":"pending","createdAt":0"#
            return try JSONDecoder().decode(Check.self, from: Data((check + json + "}").utf8)).notified
        }
        XCTAssertNil(try notified(""), "from an older server")
        XCTAssertEqual(try notified(#","notified":false"#), false)
        XCTAssertEqual(try notified(#","notified":true"#), true)
    }

    func testALongNameIsCutSoThatItCanBeRead() {
        var settings = SharingSettings()
        settings.places = [Place(label: String(repeating: "x", count: 500), center: here, radius: 100)]
        let answer = AnswerBuilder.answer(settings: settings, fix: Fix(point: here, accuracy: 10, date: now),
            departure: nil, now: now)
        XCTAssertEqual(answer.content, .place(label: String(repeating: "x", count: Place.maxLabelLength),
            outline: settings.places[0].outline))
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

    func testSettingsAreKeptWhenTheirFileMoves() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (old, new) = (folder.appending(path: "old/state.json"), folder.appending(path: "new/state.json"))
        XCTAssertEqual(try LocalState.moved(from: old, to: new), new, "nothing to move")
        XCTAssertEqual(try LocalState.moved(from: old, to: nil), old, "nowhere to move it")

        var state = LocalState()
        state.settings.precision = .nothing
        try state.write(to: old)
        XCTAssertEqual(try LocalState.moved(from: old, to: new), new)
        XCTAssertEqual(LocalState.read(from: new), .found(state))
        XCTAssertEqual(LocalState.read(from: old), .missing)

        // An old file that could not be removed must not come back.
        try LocalState().write(to: old)
        XCTAssertEqual(try LocalState.moved(from: old, to: new), new)
        XCTAssertEqual(LocalState.read(from: new), .found(state))

        // A failed move leaves the old one to use: here a file is in the way of the folder.
        try state.write(to: old)
        let blocked = old.appending(path: "state.json")
        XCTAssertThrowsError(try LocalState.moved(from: old, to: blocked))
        XCTAssertEqual(LocalState.read(from: old), .found(state))
    }

    func testAPhoneAnswersByItselfOnlyWhenItsOwnerIsTold() async {
        var settings = SharingSettings()
        let fix = Fix(point: here, accuracy: 10, date: Date())
        func decide(_ settings: SharingSettings, told: Bool = true, fix: Fix? = nil) async -> AutomaticAnswer {
            var state = LocalState()
            state.settings = settings
            return await .decide(state: { [state] in state }, canNotify: { told }, position: { fix })
        }
        guard case .send(let answer) = await decide(settings, fix: fix), case .area = answer.content else {
            return XCTFail("The usual settings give an area")
        }
        let noPosition = await decide(settings)
        XCTAssertEqual(noPosition, .leaveOpen(.noPosition))
        let silent = await AutomaticAnswer.decide(state: { LocalState() }, canNotify: { false }, position: {
            XCTFail("No reason to look for a position")
            return nil
        })
        XCTAssertEqual(silent, .leaveOpen(.notTold))

        settings.precision = .nothing
        guard case .send(let nothing) = await decide(settings, fix: fix) else {
            return XCTFail("Someone who shares no position still answers")
        }
        XCTAssertEqual(nothing.content, .unavailable)

        settings.answersAutomatically = false
        let byHand = await decide(settings, fix: fix)
        XCTAssertEqual(byHand, .leaveOpen(.byHand))
        XCTAssertEqual([AutomaticAnswer.Reason.byHand, .notTold, .noPosition].map(\.waiting),
            [.byHand, .byHand, .noPosition])
    }

    func testTheOwnerIsToldWhatThePartnerGets() {
        typealias Access = SharingReach.LocationAccess
        func reach(_ location: Access, told: Bool = true, _ change: (inout SharingSettings) -> Void = { _ in })
            -> SharingReach {
            var settings = SharingSettings()
            change(&settings)
            return SharingReach(location: location, canNotify: told, settings: settings)
        }
        XCTAssertEqual(reach(.always), .automatic)
        XCTAssertEqual(reach(.whileUsing), .whileOpen)
        XCTAssertEqual(reach(.always, told: false), .byHand)
        XCTAssertEqual(reach(.always) { $0.answersAutomatically = false }, .byHand)
        XCTAssertEqual(reach(.off, told: false), .noLocation, "says the most important thing")
        XCTAssertEqual(reach(.always) { $0 = .closed }, .nothing)
        XCTAssertEqual(reach(.always) {
            $0.precision = .nothing
            $0.places = [Place(label: "Home", center: here, radius: 100)]
        }, .automatic, "a place is still shared by its name")
    }

    func testTheHistoryStaysOpenWhenItIsRefreshed() {
        func page(_ ids: ClosedRange<Int>, more: Bool?) -> CheckPage {
            CheckPage(checks: ids.reversed().map {
                Check(id: "\($0)", direction: .incoming, state: .expired, createdAt: now + Double($0))
            }, more: more)
        }
        let all = page(4...6, more: true).followed(by: page(1...3, more: false))
        XCTAssertEqual(all, page(1...6, more: false))
        XCTAssertEqual(page(5...7, more: true).keeping(all), page(1...7, more: false), "one new check")
        XCTAssertEqual(page(20...22, more: true).keeping(all), page(20...22, more: true), "too far apart to join")
        XCTAssertEqual(page(1...2, more: false).keeping(all), page(1...2, more: false), "the server has no more")
        XCTAssertEqual(page(1...2, more: nil).keeping(CheckPage()), page(1...2, more: nil), "an older server")
    }

    func testAChangeOfMindWhileThePositionIsFoundCounts() async {
        actor Phone {
            var state = LocalState()
            func change(_ change: @Sendable (inout LocalState) -> Void) { change(&state) }
        }
        func decide(_ change: @escaping @Sendable (inout LocalState) -> Void) async -> AutomaticAnswer {
            let phone = Phone(), fix = Fix(point: here, accuracy: 10, date: Date())
            return await .decide(state: { await phone.state }, canNotify: { true }, position: {
                await phone.change(change)
                return fix
            })
        }
        let byHand = await decide { $0.settings.answersAutomatically = false }
        XCTAssertEqual(byHand, .leaveOpen(.byHand))
        let stopped = await decide { $0.ending = .unpair }
        XCTAssertEqual(stopped, .leaveOpen(.stopped))
        XCTAssertEqual(AutomaticAnswer.Reason.stopped.waiting, .byHand, "the server then drops the stored status")
        guard case .send(let answer) = await decide({ $0.settings.precision = .nothing }) else {
            return XCTFail("Someone who shares no position still answers")
        }
        XCTAssertEqual(answer.content, .unavailable)
    }

    func testTheServerIsToldWhenLocationPushesAreNoLongerAllowed() throws {
        func fields(_ location: LocationPushAddress) throws -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let device = Device(apnsToken: "ab", environment: "sandbox", location: location)
            return String(bytes: try encoder.encode(device), encoding: .utf8) ?? ""
        }
        XCTAssertEqual(try fields(.unknown), #"{"apnsToken":"ab","environment":"sandbox"}"#)
        XCTAssertEqual(try fields(.notAllowed), #"{"apnsToken":"ab","environment":"sandbox","locationToken":null}"#)
        XCTAssertEqual(try fields(.token("cd")), #"{"apnsToken":"ab","environment":"sandbox","locationToken":"cd"}"#)
    }
}
