import Foundation

/// Self-contained compressed full backup & restore archive (`.improvingbak`) for AltStore / SideStore / device migrations.
/// Bundles all store state (excluding API keys!) plus MealPhotos and ProfileAvatars into a single portable file.
enum AppBackupService {
    static let currentArchiveVersion = 1
    static let fileExtension = "improvingbak"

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

        var errorDescription: String? {
            switch self {
            case .invalidFile: return "No se pudo leer el archivo de copia de seguridad."
            case .fileTooLarge: return "El archivo de copia de seguridad supera el límite seguro de tamaño."
            case .decompressionFailed: return "El archivo .improvingbak está dañado o tiene un formato no compatible."
            case .corruptedArchive: return "La copia de seguridad no contiene datos válidos de Improving."
            }
        }
    }

    static func createBackupFile(snapshotData: Data) throws -> URL {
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

        let stampFmt = DateFormatter()
        stampFmt.locale = Locale(identifier: "en_US_POSIX")
        stampFmt.dateFormat = "yyyy-MM-dd_HHmmss"
        let dateStamp = stampFmt.string(from: Date())
        let outURL = fm.temporaryDirectory.appendingPathComponent("Improving_Backup_\(dateStamp).\(fileExtension)")
        try compressed.write(to: outURL, options: [.atomic, .completeFileProtection])
        return outURL
    }

    /// Parses and validates the backup envelope without mutating local disk photos yet.
    static func parseBackupFile(at url: URL) throws -> ParsedBackupPayload {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        if let sz = AppSecurityGuard.fileSizeBytes(at: url), sz > Int64(AppSecurityGuard.maxBackupCompressedBytes) {
            throw BackupError.fileTooLarge
        }

        guard let raw = try? Data(contentsOf: url), !raw.isEmpty else {
            throw BackupError.invalidFile
        }
        guard raw.count <= AppSecurityGuard.maxBackupCompressedBytes else {
            throw BackupError.fileTooLarge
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
            if (try? d.write(to: dst, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil {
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
            if (try? d.write(to: dst, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil {
                avatarCount += 1
            }
        }

        MealPhotoStorage.clearCache()
        ProfilePhotoStorage.clearCache()
        return (mealCount, avatarCount)
    }

    static func unpackBackupFile(at url: URL) throws -> RestoreSummary {
        let parsed = try parseBackupFile(at: url)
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
