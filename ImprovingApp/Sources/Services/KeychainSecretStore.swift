import Foundation
import Security

/// Secure Keychain storage for sensitive credentials (e.g., user's Gemini API Key).
/// Uses `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` so keys never leak into plaintext JSON
/// backups or unencrypted exports, while remaining accessible to background intents after first unlock.
enum KeychainSecretStore {
    private static let defaultService = "com.improving.health.ios.secrets"

    @discardableResult
    static func saveString(_ value: String, account: String, service: String = defaultService) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            delete(account: account, service: service)
            return true
        }
        guard let data = trimmed.data(using: .utf8) else { return false }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        // Update if existing, otherwise add
        let updateAttrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, updateAttrs as CFDictionary)
        if status == errSecSuccess {
            return true
        }
        if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
        return false
    }

    static func loadString(account: String, service: String = defaultService) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let str = String(data: data, encoding: .utf8) else {
            return nil
        }
        return str
    }

    @discardableResult
    static func delete(account: String, service: String = defaultService) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// Saves binary secret (e.g. 256-bit AES vault key) with iCloud Keychain synchronization (`kSecAttrSynchronizable`),
    /// falling back cleanly to device-local Keychain on simulators or accounts without iCloud Keychain enabled.
    @discardableResult
    static func saveSynchronizableData(_ data: Data, account: String, service: String = defaultService) -> Bool {
        let syncBase: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanTrue as Any
        ]
        let syncUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let updStatus = SecItemUpdate(syncBase as CFDictionary, syncUpdate as CFDictionary)
        if updStatus == errSecSuccess { return true }
        if updStatus == errSecItemNotFound {
            var addQuery = syncBase
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            if SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess {
                return true
            }
        }
        // Graceful local fallback (e.g. unit tests / simulator without iCloud Keychain)
        let localBase: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let localUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let localUpd = SecItemUpdate(localBase as CFDictionary, localUpdate as CFDictionary)
        if localUpd == errSecSuccess { return true }
        if localUpd == errSecItemNotFound {
            var addLocal = localBase
            addLocal[kSecValueData as String] = data
            addLocal[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(addLocal as CFDictionary, nil) == errSecSuccess
        }
        return false
    }

    static func loadSynchronizableData(account: String, service: String = defaultService) -> Data? {
        let syncQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        if SecItemCopyMatching(syncQuery as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data {
            return data
        }
        return nil
    }
}
