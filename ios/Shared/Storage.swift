import CryptoKit
import Foundation
import RoughlyThereCore
import Security

/// Secrets, in the keychain. Readable while the phone is locked, since checks
/// arrive then too, but never copied to another device or a backup.
struct Identity: Codable {
    var account: Account
    var privateKey: Data
    /// From the invite. Kept with the account because one is useless without the other.
    var pairSecret: Data?
    /// Shown as an invite until the partner has joined.
    var openInviteID: String?
    /// The owner has chosen to leave. Also in `LocalState`, but either is enough if the other can't be saved.
    var ending: LocalState.Ending?

    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "roughlythere",
        kSecAttrAccount as String: "identity"
    ]

    enum Stored {
        case found(Identity)
        case missing
        /// Before the first unlock after a restart, when iOS can already start the app.
        case locked
    }

    static func load() -> Stored {
        var result: CFTypeRef?
        let query = query.merging([kSecReturnData as String: true]) { $1 }
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status != errSecItemNotFound else { return .missing }
        guard status == errSecSuccess, let data = result as? Data else {
            Log.storage.notice("Keys not readable yet (keychain status \(status, privacy: .public))")
            return .locked
        }
        do {
            return .found(try JSONDecoder().decode(Identity.self, from: data))
        } catch {
            // The app then starts over as if never paired.
            Log.storage.fault("Stored keys could not be read: \(error.localizedDescription, privacy: .public)")
            return .missing
        }
    }

    func save() throws {
        let values: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(self),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(Self.query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(Self.query.merging(values) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw APIError(error: "keychain", message: String(
                localized: "The keychain could not be written (\(Int(status)))"))
        }
    }

    static func delete() { SecItemDelete(query as CFDictionary) }

    func cipher(partnerPublicKey: Data) throws -> PairCipher? {
        guard let pairSecret else { return nil }
        return try PairCipher(privateKey: .init(rawRepresentation: privateKey), partnerPublicKey: partnerPublicKey,
            secret: pairSecret)
    }
}

extension LocalState {
    private static let fileName = "state.json"

    /// In the folder that the app shares with its extension. Nil when the build has no such folder.
    static let sharedURL: URL? = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String,
            let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            Log.storage.error("No shared folder, so the extension can't answer checks")
            return nil
        }
        return folder.appending(path: fileName)
    }()

    /// Where the app keeps the file. The first use moves it from where builds before the extension kept it, so
    /// not before the phone has been unlocked. The extension uses `sharedURL`, since it must not move anything.
    static let url: URL = {
        let old = URL.applicationSupportDirectory.appending(path: fileName)
        do { return try moved(from: old, to: sharedURL) } catch {
            Log.storage.error("Settings not moved: \(error.localizedDescription, privacy: .public)")
            return old
        }
    }()

    func save() -> Saved {
        let (saved, error) = save(to: Self.url)
        if let error {
            let reason = error.localizedDescription
            Log.storage.error("Settings not saved, \("\(saved)", privacy: .public): \(reason, privacy: .public)")
        }
        return saved
    }
}
