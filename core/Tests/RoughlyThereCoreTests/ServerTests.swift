import CryptoKit
import XCTest
@testable import RoughlyThereCore

/// Runs the real client against the real server. CI starts one and sets the variable.
final class ServerTests: XCTestCase {
    func testPairCheckAnswerAndRead() async throws {
        guard let address = ProcessInfo.processInfo.environment["ROUGHLYTHERE_SERVER"],
            let url = URL(string: address) else {
            throw XCTSkip("ROUGHLYTHERE_SERVER is not set")
        }
        let (annaKey, boKey) = (Curve25519.KeyAgreement.PrivateKey(), Curve25519.KeyAgreement.PrivateKey())
        var (anna, bo) = (API(baseURL: url), API(baseURL: url))
        let annaAccount = try await anna.register(publicKey: annaKey.publicKey.rawRepresentation)
        let boAccount = try await bo.register(publicKey: boKey.publicKey.rawRepresentation)
        anna.token = annaAccount.token
        bo.token = boAccount.token

        let unpaired = try await anna.pair()
        XCTAssertFalse(unpaired.paired)
        let stockholm = try XCTUnwrap(TimeZone(identifier: "Europe/Stockholm"))
        let ticket = try await anna.createInvite(timeZone: stockholm)
        XCTAssertGreaterThan(ticket.expiresAt, Date())
        let invite = Invite(inviteID: ticket.inviteId, secret: Invite.newSecret())
        let boPair = try await bo.acceptInvite(invite.inviteID)
        let annaPair = try await anna.pair()
        XCTAssertEqual([boPair.waiting, annaPair.waiting], [.partnerApproval, .yourApproval])
        XCTAssertFalse(annaPair.paired)
        XCTAssertEqual(annaPair.partnerId, boAccount.userId)
        let annaCipher = try PairCipher(
            privateKey: annaKey, partnerPublicKey: XCTUnwrap(annaPair.partnerPublicKey), secret: invite.secret)
        let boCipher = try PairCipher(
            privateKey: boKey, partnerPublicKey: XCTUnwrap(boPair.partnerPublicKey), secret: invite.secret)

        XCTAssertEqual(annaCipher.code, boCipher.code)
        let approved = try await anna.approvePair(partnerId: XCTUnwrap(annaPair.partnerId))
        XCTAssertTrue(approved.paired)

        let limited = try await bo.setDailyMax(2)
        XCTAssertEqual(limited.dailyLimit, 2)
        let answer = Answer(content: .place(label: "At work"), madeAt: Date(timeIntervalSince1970: 1_766_400_000))
        let status = try boCipher.seal(answer, purpose: .status, author: boAccount.userId)
        try await assertLateStatusIsRefused(bo, status)

        let check = try await anna.createCheck()
        try await bo.markWaiting(check.id, reason: .noPosition, revision: nil)
        let waiting = try await anna.check(check.id)
        XCTAssertEqual(waiting.waiting, .noPosition)
        let sealed = try boCipher.seal(answer, purpose: .check(id: check.id), author: boAccount.userId)
        _ = try await bo.answer(check.id, with: sealed)
        let seen = try await anna.check(check.id)
        XCTAssertEqual(seen.open(with: annaCipher, me: annaAccount.userId, partner: boAccount.userId), answer)
        let log = try await wholeHistory(bo)
        XCTAssertEqual(log.first?.direction, .incoming)
        XCTAssertEqual(log.first?.open(with: boCipher, me: boAccount.userId, partner: annaAccount.userId), answer)

        try await setDevice(bo)
        try await assertExactRequestIsAnswered(from: anna, by: bo, with: sealed)
        try await assertNoChecksLeft(anna)
        try await bo.unpair()
        try await anna.deleteAccount()
    }

    private func assertLateStatusIsRefused(_ api: API, _ status: Data) async throws {
        try await api.setStatus(status, expiresAt: Date() + 600, revision: 1)
        try await api.clearStatus(revision: 3)
        do {
            try await api.setStatus(status, expiresAt: Date() + 600, revision: 2)
            XCTFail("It is older than the last word")
        } catch let error as APIError {
            XCTAssertEqual(error.error, "old_status")
        }
        let pair = try await api.pair()
        XCTAssertEqual(pair.statusRevision, 3)
    }

    private func assertExactRequestIsAnswered(from asker: API, by owner: API, with sealed: Data) async throws {
        do {
            _ = try await asker.createCheck(.exact)
            XCTFail("The owner's app has not said that it knows what this is")
        } catch let error as APIError {
            XCTAssertEqual(error.error, "partner_app_old")
        }
        try await owner.setExactRequests(allowed: true)
        let request = try await asker.createCheck(.exact)
        XCTAssertEqual(request.kind, .exact)
        let answered = try await owner.answer(request.id, with: sealed)
        XCTAssertEqual([answered.kind], [.exact])
        XCTAssertEqual(answered.state, .answered)
    }

    private func wholeHistory(_ api: API) async throws -> [Check] {
        let page = try await api.checks()
        XCTAssertEqual(page.more, false)
        let last = try XCTUnwrap(page.checks.last)
        let older = try await api.checks(before: last.id)
        XCTAssertEqual(older, CheckPage(more: false))
        return page.checks
    }

    private func setDevice(_ api: API) async throws {
        for location in [LocationPushAddress.token(String(repeating: "cd", count: 32)), .notAllowed, .unknown] {
            try await api.setDevice(apnsToken: String(repeating: "ab", count: 32), environment: "sandbox",
                location: location)
        }
    }

    private func assertNoChecksLeft(_ api: API) async throws {
        do {
            _ = try await api.createCheck()
            XCTFail("The limit was 2")
        } catch let error as APIError {
            XCTAssertEqual(error.error, "daily_limit")
        }
    }
}
