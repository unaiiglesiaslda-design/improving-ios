import Foundation
import Security

enum KeychainLookupResult: Equatable {
    case found(Data)
    case notFound
    case error(OSStatus)
}

/// Secure Keychain storage for sensitive credentials (e.g., user's Gemini API Key, social session, calendar URL).
/// Uses `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` so keys never leak into plaintext JSON
/// backups or unencrypted exports, while remaining accessible to background intents after first unlock.
enum KeychainSecretStore {
    private static let defaultService = "com.improving.health.ios.secrets"
    private static let installSentinelKey = "improving_install_sentinel_v1"

    /// Purges orphaned device-local Keychain credentials left behind after an app uninstall + reinstall
    /// (OWASP MASVS-STORAGE-2 / Apple Keychain persistence behavior).
    /// Safely preserves existing credentials when upgrading from an older version (checks existing SQLite DB)
    /// and NEVER deletes iCloud-synchronized vault keys (`kSecAttrSynchronizable = true`).
    static func purgeStaleLocalSecretsOnFreshInstall(sqliteURL: URL) {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: installSentinelKey) { return }
        let hasExistingLocalDB = FileManager.default.fileExists(atPath: sqliteURL.path)
        if !hasExistingLocalDB {
            let localAccounts = [
                "gemini_api_key_v1",
                "google_calendar_ics_url_v1",
                "supabase_friends_session_v1",
                "biometric_lock_enabled_sentinel_v1"
            ]
            for acc in localAccounts {
                delete(account: acc)
            }
            _ = HelioKeychainStore.deleteAuthKey()
        }
        defaults.set(true, forKey: installSentinelKey)
    }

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

        // Atomic update-or-add (with single retry on concurrent errSecDuplicateItem race)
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
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus == errSecSuccess { return true }
            if addStatus == errSecDuplicateItem {
                return SecItemUpdate(baseQuery as CFDictionary, updateAttrs as CFDictionary) == errSecSuccess
            }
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
    static func delete(account: String, service: String = defaultService, includeSynchronizable: Bool = false) -> Bool {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if includeSynchronizable {
            query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        }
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
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus == errSecSuccess { return true }
            if addStatus == errSecDuplicateItem,
               SecItemUpdate(syncBase as CFDictionary, syncUpdate as CFDictionary) == errSecSuccess {
                return true
            }
        }
        // Graceful local fallback (e.g. unit tests / simulator without iCloud Keychain)
        let localBase: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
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
            let addLocalStatus = SecItemAdd(addLocal as CFDictionary, nil)
            if addLocalStatus == errSecSuccess { return true }
            if addLocalStatus == errSecDuplicateItem {
                return SecItemUpdate(localBase as CFDictionary, localUpdate as CFDictionary) == errSecSuccess
            }
        }
        return false
    }

    /// Distinguishes `.found(Data)`, `.notFound`, and transient Keychain errors (e.g. `errSecInteractionNotAllowed`)
    /// while strictly prioritizing the iCloud-synchronized item over any stale local fallback.
    static func lookupSynchronizableData(account: String, service: String = defaultService) -> KeychainLookupResult {
        for syncFlag in [kCFBooleanTrue as Any, kCFBooleanFalse as Any] {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: syncFlag,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            var result: AnyObject?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecSuccess, let data = result as? Data {
                return .found(data)
            }
            if status != errSecItemNotFound {
                return .error(status)
            }
        }
        return .notFound
    }

    static func loadSynchronizableData(account: String, service: String = defaultService) -> Data? {
        if case .found(let data) = lookupSynchronizableData(account: account, service: service) {
            return data
        }
        return nil
    }
}
