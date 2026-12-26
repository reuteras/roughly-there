import CryptoKit
import XCTest
@testable import RoughlyThereCore

final class CryptoTests: XCTestCase {
    typealias Agreement = Curve25519.KeyAgreement
    let answer = Answer(content: .place(label: "Work"), madeAt: Date(timeIntervalSince1970: 1_766_400_000))

    func testInviteSurvivesTheTrip() throws {
        let invite = Invite(inviteID: "abc_DEF-123", secret: Invite.newSecret())
        for site in ["https://roughlythere.app", "https://roughlythere.app/sv"] {
            let url = invite.url(site: try XCTUnwrap(URL(string: site)))
            XCTAssertEqual(Invite("  \(url.absoluteString)\n"), invite)
            // The site must not see any of it, and only what is after "#" stays in the browser.
            let sent = try XCTUnwrap(url.absoluteString.split(separator: "#").first)
            XCTAssertEqual(String(sent), "\(site)/join")
        }
        let secret = String(repeating: "A", count: 43)
        XCTAssertNotNil(Invite("https://roughlythere.app/join#abcdefgh.\(secret)"))
        let invalid = ["", "https://roughlythere.app/join", "https://roughlythere.app/join#abcdefgh",
            "https://roughlythere.app/join#abcdefgh.AAAA", "https://roughlythere.app/join#a/b/c/d/e.\(secret)",
            "https://roughlythere.app/join#abcdefgh.\(secret).x", "https://roughlythere.app/guide#abcdefgh.\(secret)",
            "http://roughlythere.app/join#abcdefgh.\(secret)",
            "roughlythere://join#abcdefgh.\(secret)"]
        for bad in invalid {
            XCTAssertNil(Invite(bad), bad)
        }
    }

    func testOnlyThePartnerCanOpen() throws {
        let (a, b, secret) = (Agreement.PrivateKey(), Agreement.PrivateKey(), Invite.newSecret())
        let anna = try PairCipher(privateKey: a, partnerPublicKey: b.publicKey.rawRepresentation, secret: secret)
        let bo = try PairCipher(privateKey: b, partnerPublicKey: a.publicKey.rawRepresentation, secret: secret)
        let sealed = try bo.seal(answer, purpose: .check(id: "1"), author: "bo")
        XCTAssertEqual(try anna.open(sealed, purpose: .check(id: "1"), author: "bo"), answer)
        XCTAssertThrowsError(try anna.open(sealed, purpose: .check(id: "2"), author: "bo"))
        XCTAssertThrowsError(try anna.open(sealed, purpose: .status, author: "bo"))
        XCTAssertThrowsError(try anna.open(sealed, purpose: .check(id: "1"), author: "anna"))

        // A server that swaps in its own key still lacks the secret from the invite.
        let server = try PairCipher(privateKey: b, partnerPublicKey: a.publicKey.rawRepresentation,
                                    secret: Invite.newSecret())
        XCTAssertThrowsError(try server.open(sealed, purpose: .check(id: "1"), author: "bo"))
    }

    func testLengthDoesNotTellAnswersApart() throws {
        let (a, b) = (Agreement.PrivateKey(), Agreement.PrivateKey())
        let cipher = try PairCipher(privateKey: a, partnerPublicKey: b.publicKey.rawRepresentation, secret: Data())
        let area = Answer(content: .privateTime(message: "Need some time to myself", area: Area(
            containing: Point(latitude: 59.3, longitude: 18), sizeMeters: 10_000)), madeAt: Date())
        XCTAssertEqual(try cipher.seal(answer, purpose: .status, author: "a").count,
            try cipher.seal(area, purpose: .status, author: "a").count)
    }
}
