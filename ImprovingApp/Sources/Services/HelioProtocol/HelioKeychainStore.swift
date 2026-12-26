import Foundation
import Security

/// Hardware-backed iOS Keychain storage for the user's Amazfit Helio Strap 16-byte (32-hex) BLE Auth Key.
///
/// Security invariants:
/// - Stored strictly with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` so overnight background BLE
///   restoration succeeds while the key NEVER leaves this iPhone via iCloud Keychain or unencrypted backups.
/// - Never written to `UserDefaults`, SQLite, diagnostic JSON exports, BLE logs, or AI Coach context.
enum HelioKeychainStore {
    private static let service = "com.improving.health.helio.authkey.v1"
    private static let account = "amazfit_helio_strap_auth_key"

    /// Parses a user-supplied 32-hex-character Auth Key (accepts optional `0x` prefix, spaces, colons, or hyphens).
    /// Returns exactly 16 non-zero bytes or `nil` if malformed.
    nonisolated static func parseHexAuthKey(_ input: String) -> Data? {
        var cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.lowercased().hasPrefix("0x") {
            cleaned = String(cleaned.dropFirst(2))
        }
        cleaned = cleaned.filter { !$0.isWhitespace && $0 != ":" && $0 != "-" }
        guard cleaned.count == 32 else { return nil }
        var bytes = Data(capacity: 16)
        var idx = cleaned.startIndex
        for _ in 0..<16 {
            let next = cleaned.index(idx, offsetBy: 2)
            guard let b = UInt8(cleaned[idx..<next], radix: 16) else { return nil }
            bytes.append(b)
            idx = next
        }
        // Reject all-zero keys
        guard bytes.contains(where: { $0 != 0 }) else { return nil }
        return bytes
    }

    /// Masked non-sensitive fingerprint (`••••A1F4`) safe for UI display.
    nonisolated static func maskedFingerprint(for keyData: Data) -> String {
        guard keyData.count >= 2 else { return "••••" }
        let tail = keyData.suffix(2).map { String(format: "%02X", $0) }.joined()
        return "••••\(tail)"
    }

    /// Loads the 16-byte Auth Key from the iOS Keychain, or `nil` if not configured.
    nonisolated static func loadAuthKey() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, data.count == 16 else {
            return nil
        }
        return data
    }

    nonisolated static var hasAuthKey: Bool {
        loadAuthKey() != nil
    }

    nonisolated static var savedMaskedFingerprint: String? {
        loadAuthKey().map(maskedFingerprint(for:))
    }

    /// Saves or replaces the 16-byte Auth Key in the iOS Keychain.
    @discardableResult
    nonisolated static func saveAuthKey(_ keyData: Data) -> Bool {
        guard keyData.count == 16, keyData.contains(where: { $0 != 0 }) else { return false }
        deleteAuthKey()
        let attrs: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: keyData,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemAdd(attrs as CFDictionary, nil)
        return status == errSecSuccess
    }

    @discardableResult
    nonisolated static func deleteAuthKey() -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
