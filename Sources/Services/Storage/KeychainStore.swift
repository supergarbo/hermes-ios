import Foundation
import Security

// Thin Keychain wrapper for SSH secrets (private keys, passwords, key passphrases).
// Everything is stored WhenUnlockedThisDeviceOnly so secrets never sync off-device
// and are unavailable while locked. Each item is referenced by a stable string id
// held on the ConnectionProfile (authRef).
enum KeychainStore {
    private static let service = "com.aussieskips.hermes.ssh"

    enum KeychainError: LocalizedError {
        case unexpectedStatus(OSStatus)
        var errorDescription: String? {
            switch self {
            case .unexpectedStatus(let s): return "Keychain error (\(s))."
            }
        }
    }

    @discardableResult
    static func set(_ value: String, for account: String) throws -> String {
        try set(Data(value.utf8), for: account)
    }

    @discardableResult
    static func set(_ data: Data, for account: String) throws -> String {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
        return account
    }

    static func data(for account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    static func string(for account: String) -> String? {
        guard let data = data(for: account) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    // Generate a fresh account id for a new secret.
    static func newAccountID(kind: String) -> String {
        "\(kind).\(UUID().uuidString)"
    }
}
