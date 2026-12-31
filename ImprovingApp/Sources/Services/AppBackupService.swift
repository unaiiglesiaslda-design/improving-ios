import CommonCrypto
import CryptoKit
import Foundation
import Security

/// Self-contained compressed full backup & restore archive (`.improvingbak`) for AltStore / SideStore / device migrations.
/// Bundles all store state (excluding API keys & bearer secrets!) plus MealPhotos and ProfileAvatars into a single portable file.
/// Supports optional passphrase-protected AES-256-GCM AEAD encryption (`IMPBK2ENC`, PBKDF2-HMAC-SHA256 600,000 rounds).
enum AppBackupService {
    static let currentArchiveVersion = 1
    static let fileExtension = "improvingbak"
    static let encryptedEnvelopeMagic = Data("IMPBK2ENC".utf8)
    static let defaultPbkdf2Rounds: UInt32 = 600_000

    struct BackupEnvelope: Codable {
        let archiveVersion: Int
        let createdAtIso: String
        let appVersion: String
        let snapshotJsonBase64: String
        let mealPhotos: [String: String]     // filename -> base64 JPEG
        let avatarPhotos: [String: String]   // filename -> base64 JPEG
    }

    struct RestoreSummary {
        let snapshotData: Data
        let restoredMealPhotos: Int
        let restoredAvatarPhotos: Int
        let createdAtIso: String
    }

    struct ParsedBackupPayload {
        let snapshotData: Data
        let mealPhotos: [String: String]
        let avatarPhotos: [String: String]
        let createdAtIso: String
    }

    enum BackupError: LocalizedError {
        case invalidFile
        case fileTooLarge
        case decompressionFailed
        case corruptedArchive
        case passphraseRequired
        case invalidPassphrase

        var errorDescription: String? {
            switch self {
            case .invalidFile: return "No se pudo leer el archivo de copia de seguridad."
            case .fileTooLarge: return "El archivo de copia de seguridad supera el límite seguro de tamaño."
            case .decompressionFailed: return "El archivo .improvingbak está dañado o tiene un formato no compatible."
            case .corruptedArchive: return "La copia de seguridad no contiene datos válidos de Improving."
            case .passphraseRequired: return "Esta copia de seguridad está cifrada. Introduce tu contraseña para restaurarla."
            case .invalidPassphrase: return "Contraseña incorrecta o copia cifrada manipulada."
            }
        }
    }

    static func deriveBackupKey(passphrase: String, salt: Data, rounds: UInt32 = defaultPbkdf2Rounds) throws -> SymmetricKey {
        guard !passphrase.isEmpty, salt.count >= 16, rounds >= 100_000, rounds <= 2_000_000 else {
            throw BackupError.invalidPassphrase
        }
        var derived = [UInt8](repeating: 0, count: 32)
        var passChars = Array(passphrase.utf8).map { Int8(bitPattern: $0) }
        defer {
            passChars.withUnsafeMutableBytes { buf in
                _ = buf.initializeMemory(as: UInt8.self, repeating: 0)
            }
            derived.withUnsafeMutableBytes { buf in
                _ = buf.initializeMemory(as: UInt8.self, repeating: 0)
            }
        }
        let rc: Int32 = passChars.withUnsafeBufferPointer { passPtr in
            salt.withUnsafeBytes { saltPtr in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passPtr.baseAddress, passChars.count,
                    saltPtr.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    rounds,
                    &derived, derived.count
                )
            }
        }
        guard rc == Int32(kCCSuccess) else { throw BackupError.corruptedArchive }
        return SymmetricKey(data: derived)
    }

    static func encryptArchiveBytes(_ compressed: Data, passphrase: String, rounds: UInt32 = defaultPbkdf2Rounds) throws -> Data {
        var saltBytes = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, saltBytes.count, &saltBytes) == errSecSuccess else {
            throw BackupError.corruptedArchive
        }
        let salt = Data(saltBytes)
        let key = try deriveBackupKey(passphrase: passphrase, salt: salt, rounds: rounds)

        var header = Data(capacity: encryptedEnvelopeMagic.count + 4 + salt.count)
        header.append(encryptedEnvelopeMagic)
        var roundsBE = rounds.bigEndian
        withUnsafeBytes(of: &roundsBE) { header.append(contentsOf: $0) }
        header.append(salt)

        // Bind magic + rounds + salt as AES-256-GCM AAD so header/KDF tampering fails authentication
        let sealed = try AES.GCM.seal(compressed, using: key, authenticating: header)
        guard let combined = sealed.combined else { throw BackupError.corruptedArchive }
        var out = Data(capacity: header.count + combined.count)
        out.append(header)
        out.append(combined)
        return out
    }

    static func decryptArchiveBytes(_ encrypted: Data, passphrase: String) throws -> Data {
        let headerLen = encryptedEnvelopeMagic.count + 4 + 16
        guard encrypted.count > headerLen + 28,
              encrypted.prefix(encryptedEnvelopeMagic.count) == encryptedEnvelopeMagic else {
            throw BackupError.corruptedArchive
        }
        let roundsStart = encryptedEnvelopeMagic.count
        let r0 = UInt32(encrypted[roundsStart]) << 24
        let r1 = UInt32(encrypted[roundsStart + 1]) << 16
        let r2 = UInt32(encrypted[roundsStart + 2]) << 8
        let r3 = UInt32(encrypted[roundsStart + 3])
        let rounds = r0 | r1 | r2 | r3
        let salt = Data(encrypted[(roundsStart + 4)..<headerLen])
        let header = Data(encrypted.prefix(headerLen))
        let payload = encrypted.dropFirst(headerLen)
        let key = try deriveBackupKey(passphrase: passphrase, salt: salt, rounds: rounds)
        do {
            let box = try AES.GCM.SealedBox(combined: payload)
            return try AES.GCM.open(box, using: key, authenticating: header)
        } catch {
            throw BackupError.invalidPassphrase
        }
    }

    static func isEncryptedArchive(_ data: Data) -> Bool {
        data.count > encryptedEnvelopeMagic.count + 48
            && data.prefix(encryptedEnvelopeMagic.count) == encryptedEnvelopeMagic
    }

    static func createBackupFile(snapshotData: Data, passphrase: String? = nil) throws -> URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory

        let mealDir = appSupport.appendingPathComponent("MealPhotos", isDirectory: true)
        let avatarDir = appSupport.appendingPathComponent("ProfileAvatars", isDirectory: true)

        func collectPhotos(in dir: URL, maxTotalBytes: Int) -> [String: String] {
            guard let files = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else {
                return [:]
            }
            // Prioritize newest photos first and skip oversized single files instead of aborting the whole loop
            let sortedFiles = files.sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
            var map: [String: String] = [:]
            var used = 0
            for f in sortedFiles where f.pathExtension.lowercased() == "jpg" || f.pathExtension.lowercased() == "jpeg" || f.pathExtension.lowercased() == "png" {
                guard let data = try? Data(contentsOf: f), !data.isEmpty else { continue }
                guard used + data.count <= maxTotalBytes else { continue }
                used += data.count
                map[f.lastPathComponent] = data.base64EncodedString()
            }
            return map
        }

        let mealPhotos = collectPhotos(in: mealDir, maxTotalBytes: 25 * 1024 * 1024)
        let avatarPhotos = collectPhotos(in: avatarDir, maxTotalBytes: 4 * 1024 * 1024)

        let isoFmt = ISO8601DateFormatter()
        let nowIso = isoFmt.string(from: Date())
        let appVer = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"

        let envelope = BackupEnvelope(
            archiveVersion: currentArchiveVersion,
            createdAtIso: nowIso,
            appVersion: appVer,
            snapshotJsonBase64: snapshotData.base64EncodedString(),
            mealPhotos: mealPhotos,
            avatarPhotos: avatarPhotos
        )

        let rawJson = try JSONEncoder().encode(envelope)
        let compressed = try (rawJson as NSData).compressed(using: .lzfse) as Data
        let finalBytes: Data
        if let pass = passphrase?.trimmingCharacters(in: .whitespacesAndNewlines), !pass.isEmpty {
            finalBytes = try encryptArchiveBytes(compressed, passphrase: pass)
        } else {
            finalBytes = compressed
        }

        let stampFmt = DateFormatter()
        stampFmt.locale = Locale(identifier: "en_US_POSIX")
        stampFmt.dateFormat = "yyyy-MM-dd_HHmmss"
        let dateStamp = stampFmt.string(from: Date())
        let outURL = fm.temporaryDirectory.appendingPathComponent("Improving_Backup_\(dateStamp).\(fileExtension)")
        try finalBytes.write(to: outURL, options: [.atomic, .completeFileProtection])
        AppSecurityGuard.excludeFromBackup(outURL)
        return outURL
    }

    /// Parses and validates the backup envelope without mutating local disk photos yet.
    static func parseBackupFile(at url: URL, passphrase: String? = nil) throws -> ParsedBackupPayload {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        if let sz = AppSecurityGuard.fileSizeBytes(at: url), sz > Int64(AppSecurityGuard.maxBackupCompressedBytes) {
            throw BackupError.fileTooLarge
        }

        guard let rawOnDisk = try? Data(contentsOf: url), !rawOnDisk.isEmpty else {
            throw BackupError.invalidFile
        }
        guard rawOnDisk.count <= AppSecurityGuard.maxBackupCompressedBytes else {
            throw BackupError.fileTooLarge
        }

        let raw: Data
        if isEncryptedArchive(rawOnDisk) {
            guard let pass = passphrase?.trimmingCharacters(in: .whitespacesAndNewlines), !pass.isEmpty else {
                throw BackupError.passphraseRequired
            }
            raw = try decryptArchiveBytes(rawOnDisk, passphrase: pass)
        } else {
            raw = rawOnDisk
        }

        // Accept either LZFSE-compressed `.improvingbak` (bounded streaming anti-bomb decompression) or raw JSON backup/snapshot
        let decodedEnvelope: BackupEnvelope
        if let decompressed = try? AppSecurityGuard.boundedDecompressLZFSE(raw, maxOutputBytes: AppSecurityGuard.maxBackupDecompressedBytes),
           let env = try? JSONDecoder().decode(BackupEnvelope.self, from: decompressed) {
            decodedEnvelope = env
        } else if let env = try? JSONDecoder().decode(BackupEnvelope.self, from: raw) {
            decodedEnvelope = env
        } else {
            // Legacy raw `improving_store_v3.json` fallback!
            if (try? JSONSerialization.jsonObject(with: raw)) != nil {
                return ParsedBackupPayload(
                    snapshotData: raw,
                    mealPhotos: [:],
                    avatarPhotos: [:],
                    createdAtIso: ""
                )
            }
            throw BackupError.decompressionFailed
        }

        guard let snapData = Data(base64Encoded: decodedEnvelope.snapshotJsonBase64),
              !snapData.isEmpty,
              snapData.count <= AppSecurityGuard.maxBackupDecompressedBytes else {
            throw BackupError.corruptedArchive
        }

        return ParsedBackupPayload(
            snapshotData: snapData,
            mealPhotos: decodedEnvelope.mealPhotos,
            avatarPhotos: decodedEnvelope.avatarPhotos,
            createdAtIso: decodedEnvelope.createdAtIso
        )
    }

    /// Writes photos from an already-validated backup payload with strict filename allowlist,
    /// JPEG/PNG magic-byte verification, size/count caps, and iOS Data Protection.
    static func writeRestoredPhotos(from payload: ParsedBackupPayload) -> (mealPhotos: Int, avatarPhotos: Int) {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let mealDir = appSupport.appendingPathComponent("MealPhotos", isDirectory: true)
        let avatarDir = appSupport.appendingPathComponent("ProfileAvatars", isDirectory: true)
        try? fm.createDirectory(at: mealDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: avatarDir, withIntermediateDirectories: true)

        var mealCount = 0
        for (name, b64) in payload.mealPhotos {
            guard mealCount < AppSecurityGuard.maxRestoredMealPhotosCount else { break }
            guard let d = Data(base64Encoded: b64) else { continue }
            guard case .success(let safeName) = AppSecurityGuard.validateRestoredImage(filename: name, data: d) else {
                continue
            }
            let dst = mealDir.appendingPathComponent(safeName)
            if (try? d.write(to: dst, options: [.atomic, .completeFileProtection])) != nil {
                mealCount += 1
            }
        }

        var avatarCount = 0
        for (name, b64) in payload.avatarPhotos {
            guard avatarCount < AppSecurityGuard.maxRestoredAvatarPhotosCount else { break }
            guard let d = Data(base64Encoded: b64) else { continue }
            guard case .success(let safeName) = AppSecurityGuard.validateRestoredImage(filename: name, data: d) else {
                continue
            }
            let dst = avatarDir.appendingPathComponent(safeName)
            if (try? d.write(to: dst, options: [.atomic, .completeFileProtection])) != nil {
                avatarCount += 1
            }
        }

        MealPhotoStorage.clearCache()
        ProfilePhotoStorage.clearCache()
        return (mealCount, avatarCount)
    }

    static func unpackBackupFile(at url: URL, passphrase: String? = nil) throws -> RestoreSummary {
        let parsed = try parseBackupFile(at: url, passphrase: passphrase)
        // Validate snapshot decodability BEFORE writing photos to disk so corrupt archives never clobber local images
        _ = try JSONDecoder().decode(ImprovingStore.PersistedSnapshot.self, from: parsed.snapshotData)
        let counts = writeRestoredPhotos(from: parsed)
        return RestoreSummary(
            snapshotData: parsed.snapshotData,
            restoredMealPhotos: counts.mealPhotos,
            restoredAvatarPhotos: counts.avatarPhotos,
            createdAtIso: parsed.createdAtIso
        )
    }
}
