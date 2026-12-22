// Adapted from Swift-DocStudio with generic examples and terminology.
#if canImport(Security)
import Foundation
import Security

/// The Google Fonts API key in the Keychain. Never put the key in
/// defaults, source code, logs or web content.
public struct GoogleFontsKeychain: Sendable {
    public let service: String
    public let account: String

    /// A Keychain item, such as
    /// `GoogleFontsKeychain(service: "org.example.reader.google-fonts")`.
    public init(service: String, account: String = "developer-api-key") {
        self.service = service
        self.account = account
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    /// The stored key, if any.
    public func read() -> String? {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &value) == errSecSuccess,
            let data = value as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Stores a key, replacing any earlier one.
    ///
    /// - Throws: ``GoogleFontsFailure/invalidKey`` if it can't be a key,
    ///   ``GoogleFontsFailure/keychainUnavailable`` if saving fails.
    public func save(_ value: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12, !trimmed.contains(where: \.isWhitespace) else {
            throw GoogleFontsFailure.invalidKey
        }
        let attributes: [String: Any] = [kSecValueData as String: Data(trimmed.utf8)]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let create = query.merging(attributes) { _, new in new }
            guard SecItemAdd(create as CFDictionary, nil) == errSecSuccess else {
                throw GoogleFontsFailure.keychainUnavailable
            }
        } else if status != errSecSuccess {
            throw GoogleFontsFailure.keychainUnavailable
        }
    }

    /// Deletes the stored key.
    public func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
#endif
