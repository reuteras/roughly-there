import CryptoKit
import Foundation

/// What one person sends the other outside the app's server, by message or QR code.
/// The server knows `inviteID` but never `secret`, so it cannot pose as the partner.
public struct Invite: Hashable, Sendable {
    public var inviteID: String
    public var secret: Data

    public init(inviteID: String, secret: Data) {
        self.inviteID = inviteID
        self.secret = secret
    }

    public static func newSecret() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    /// A link to the site's page `join`, which iOS opens in the app. Everything is after "#", the part of
    /// an address that a browser never sends, so the site doesn't see it when the app is not installed.
    public func url(site: URL) -> URL {
        // Both parts are limited to letters, digits, "-" and "_", so this is always a URL.
        // swiftlint:disable:next force_unwrapping
        URL(string: site.appending(path: "join").absoluteString + "#\(inviteID).\(secret.base64URL)")!
    }

    public init?(_ text: String) {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
            url.scheme == "https", url.lastPathComponent == "join",
            let parts = url.fragment()?.split(separator: ".", omittingEmptySubsequences: false), parts.count == 2,
            let secret = Data(base64URL: String(parts[1])), secret.count == 32 else { return nil }
        let id = String(parts[0])
        guard id.range(of: "^[A-Za-z0-9_-]{8,64}$", options: .regularExpression) != nil else { return nil }
        self.init(inviteID: id, secret: secret)
    }
}

/// Encrypts between the two phones.
public struct PairCipher: Sendable {
    public enum Purpose: Hashable, Sendable {
        case check(id: String)
        case status
    }

    private let key: SymmetricKey

    public init(privateKey: Curve25519.KeyAgreement.PrivateKey, partnerPublicKey: Data, secret: Data) throws {
        let partner = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: partnerPublicKey)
        key = try privateKey.sharedSecretFromKeyAgreement(with: partner)
            .hkdfDerivedSymmetricKey(using: SHA256.self, salt: secret, sharedInfo: Data("roughlythere pair v1".utf8),
                outputByteCount: 32)
    }

    /// The same six digits on both phones, and other digits for anyone else who used the invite.
    public var code: String {
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: key, info: Data("roughlythere code v1".utf8), outputByteCount: 8)
        let number = derived.withUnsafeBytes { bytes in
            bytes.reduce(UInt64(0)) { total, byte in total << 8 | UInt64(byte) }
        }
        let digits = String(String(number % 1_000_000 + 1_000_000).dropFirst())
        return "\(digits.prefix(3)) \(digits.suffix(3))"
    }

    public func seal(_ answer: Answer, purpose: Purpose, author: String) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        var plain = try encoder.encode(answer)
        // Pad to equal lengths, so that size does not tell "At work" from "On route".
        let block = 2_048
        plain.append(Data(repeating: UInt8(ascii: " "), count: (block - plain.count % block) % block))
        return try ChaChaPoly.seal(plain, using: key, authenticating: context(purpose, author)).combined
    }

    public func open(_ data: Data, purpose: Purpose, author: String) throws -> Answer {
        let plain = try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: data), using: key,
                                        authenticating: context(purpose, author))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(Answer.self, from: plain)
    }

    /// Binds a message to its check and author, so the server cannot swap messages.
    private func context(_ purpose: Purpose, _ author: String) -> Data {
        switch purpose {
        case .check(let id): Data("check|\(id)|\(author)".utf8)
        case .status: Data("status|\(author)".utf8)
        }
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    init?(base64URL text: String) {
        let base = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: base + String(repeating: "=", count: (4 - base.count % 4) % 4))
    }
}
