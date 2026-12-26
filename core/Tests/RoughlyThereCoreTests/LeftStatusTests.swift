import XCTest
@testable import RoughlyThereCore

final class LeftStatusTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(_ message: String, hours: Double = 2) -> LocalState {
        var state = LocalState()
        state.settings.privateTime = PrivateTime(
            message: message, precision: .km10, start: .distantPast, end: now + hours * 3600)
        return state
    }

    private func deposit(_ state: LocalState) -> Deposit? {
        AnswerBuilder.deposit(settings: state.settings, departure: state.departure, canNotify: true, now: now)
    }

    func testChoicesThatCannotBeSavedDoNotLeaveOlderOnes() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let url = folder.appending(path: "state.json")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        XCTAssertEqual(LocalState().save(to: url).0, .saved)
        XCTAssertEqual(LocalState.read(from: url), .found(LocalState()))

        // Nothing can be written to the folder, or removed from it.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        XCTAssertEqual(LocalState.closed.save(to: url).0, .outdated)

        // A folder in the way of the file can't be written over, but it can be removed.
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(
            at: url.appending(path: "more"), withIntermediateDirectories: true)
        XCTAssertEqual(LocalState.closed.save(to: url).0, .removed)
        XCTAssertEqual(LocalState.read(from: url), .missing)
        XCTAssertNil(LocalState.restored(from: .missing, hasAccount: true))
    }

    func testEveryStatusHasAHigherNumber() {
        var state = LocalState()
        XCTAssertEqual(state.willLeave(nil, now: now), 1)
        XCTAssertEqual(state.willLeave(nil, now: now), 2)
        state.pair = PairState(paired: true, statusRevision: 7)
        XCTAssertEqual(state.willLeave(nil, now: now), 8)
        XCTAssertEqual(state.willLeave(nil, now: now), 9)
    }

    func testTheOwnerIsToldWhileTheServerMayHaveAnOlderStatus() {
        var state = state("Shopping")
        _ = state.willLeave(deposit(state), now: now)
        XCTAssertNil(state.outdatedStatus(canNotify: true, now: now), "it is what the owner wants")
        state.hasLeft(deposit(state), now: now)

        // Another message, that perhaps never reached the server.
        state.settings.privateTime = self.state("Dentist", hours: 1).settings.privateTime
        _ = state.willLeave(deposit(state), now: now)
        XCTAssertEqual(state.outdatedStatus(canNotify: true, now: now), now + 2 * 3600)
        XCTAssertNil(state.outdatedStatus(canNotify: true, now: now + 2 * 3600), "it has expired")

        state.settings.privateTime = nil
        _ = state.willLeave(nil, now: now)
        XCTAssertEqual(state.outdatedStatus(canNotify: true, now: now), now + 2 * 3600)
        state.hasLeft(nil, now: now)
        XCTAssertNil(state.outdatedStatus(canNotify: true, now: now))
    }

    func testLeavingMakesEveryStatusOutdated() {
        var state = state("Shopping", hours: 100)
        state.hasLeft(deposit(state), now: now)
        XCTAssertNil(state.outdatedStatus(canNotify: true, now: now))
        XCTAssertNotNil(state.outdatedStatus(canNotify: false, now: now))
        state.ending = .unpair
        XCTAssertEqual(state.outdatedStatus(canNotify: true, now: now), now + 24 * 3600, "the server's longest time")
    }

    func testARouteThatMovesOnIsNotOutdated() {
        func route(_ station: String?) -> Answer.Content {
            .onRoute(RouteStatus(from: "Home", to: "Work", leftAt: now, usualMinutes: 30, lastStation: station))
        }
        let left = LeftStatus(content: route(nil), until: now)
        XCTAssertTrue(left.says(route("Slussen")))
        XCTAssertFalse(left.says(.privateTime(message: "Shopping", area: nil)))
    }

    func testWhatAnEarlierBuildLeftIsNotKnown() throws {
        let new = try JSONSerialization.jsonObject(with: JSONEncoder().encode(LocalState()))
        var old = try XCTUnwrap(new as? [String: Any])
        old["leftStatuses"] = nil
        var state = try JSONDecoder().decode(LocalState.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(state.leftStatuses)
        _ = state.willLeave(deposit(self.state("Shopping")), now: now)
        XCTAssertNil(state.leftStatuses, "still not known until the server has answered")
        state.hasLeft(nil, now: now)
        XCTAssertEqual(state.leftStatuses, [])
    }
}
