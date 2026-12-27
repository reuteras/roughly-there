import XCTest
@testable import RoughlyThereCore

/// Requests for the exact position.
final class ExactTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_766_400_000)
    let here = Point(latitude: 59.3326, longitude: 18.0649)

    func fix(age: Double = 0, accuracy: Double = 8) -> Fix { Fix(point: here, accuracy: accuracy, date: now - age) }

    func request(_ id: String = "a", _ state: Check.State = .pending) -> Check {
        Check(id: id, direction: .incoming, kind: .exact, state: state, createdAt: now)
    }

    func testAYesGivesTheExactPositionAlsoInsideAPlace() {
        var settings = SharingSettings()
        settings.precision = .nothing
        settings.places = [Place(label: "Work", center: here, radius: 200)]
        XCTAssertEqual(AnswerBuilder.exact(settings: settings, fix: fix(), now: now)?.content,
            .exact(point: here, accuracy: 8))
        XCTAssertEqual(AnswerBuilder.answer(settings: settings, fix: fix(), departure: nil, now: now).content,
            .place(label: "Work"), "a usual check still gets only the name")
    }

    func testPrivateTimeNeverGivesTheExactPosition() {
        var settings = SharingSettings()
        settings.privateTime = PrivateTime(message: "Busy", precision: .km10, start: now - 60, end: now + 60)
        XCTAssertNil(AnswerBuilder.exact(settings: settings, fix: fix(), now: now))
        XCTAssertNotNil(AnswerBuilder.exact(settings: settings, fix: Fix(point: here, accuracy: 8, date: now + 60),
            now: now + 60))
    }

    func testAnOldPositionIsNotGivenAsExact() {
        let settings = SharingSettings()
        XCTAssertNil(AnswerBuilder.exact(settings: settings, fix: nil, now: now))
        XCTAssertNil(AnswerBuilder.exact(settings: settings, fix: fix(age: 121), now: now))
        XCTAssertNil(AnswerBuilder.exact(settings: settings, fix: fix(accuracy: -1), now: now))
    }

    func testTheOwnerIsAskedUntilTheySayNoOrTurnRequestsOff() {
        var state = LocalState()
        let usual = Check(id: "b", direction: .incoming, state: .pending, createdAt: now)
        let mine = Check(id: "c", direction: .outgoing, kind: .exact, state: .pending, createdAt: now)
        XCTAssertNil(state.exactRequest(in: [usual, mine, request("d", .expired)]))
        XCTAssertEqual(state.exactRequest(in: [usual, request()])?.id, "a")
        state.settings.allowsExactRequests = false
        XCTAssertNil(state.exactRequest(in: [request()]))
        state.settings.allowsExactRequests = true
        state.refuse(request(), among: [request()])
        XCTAssertNil(state.exactRequest(in: [request()]))
        XCTAssertEqual(state.exactRequest(in: [request("e"), request()])?.id, "e", "a no is for one request")
        state.refuse(request("e"), among: [request("e"), request("a", .expired)])
        XCTAssertEqual(state.refusedRequests, ["e"])
        state.ending = .unpair
        XCTAssertNil(state.exactRequest(in: [request("f")]))
        XCTAssertFalse(SharingSettings.closed.allowsExactRequests)
    }

    func testOnlyUsualChecksMayBeAnsweredByTheSettings() throws {
        func kind(_ json: String) throws -> Check {
            let text = #"{"id":"a","direction":"incoming","state":"pending","createdAt":0\#(json)}"#
            return try JSONDecoder().decode(Check.self, from: Data(text.utf8))
        }
        XCTAssertTrue(try kind("").isUsual, "from an older server")
        XCTAssertTrue(try kind(#","kind":"usual""#).isUsual)
        XCTAssertFalse(try kind(#","kind":"exact""#).isUsual)
        XCTAssertFalse(try kind(#","kind":"something new""#).isUsual)
    }

    func testSettingsFromBeforeAllowRequests() throws {
        // Without a choice nothing is written, just as in a file from before.
        let coded = try JSONEncoder().encode(SharingSettings())
        XCTAssertFalse(String(bytes: coded, encoding: .utf8)?.contains("exactRequests") ?? true)
        XCTAssertTrue(try JSONDecoder().decode(SharingSettings.self, from: coded).allowsExactRequests)
    }
}
