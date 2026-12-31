import Foundation
import SQLite3
import AppleWatchReader
import WhoopBLE
import WhoopProtocol

// MARK: - Native SQLite3 WAL Storage Engine (Zero External Dependencies, Incremental Per-Day Writes, Low Background RAM)

struct SQLiteDatabaseStats: Equatable, Sendable {
    let biometricDaysCount: Int
    let whoopCachedDaysCount: Int
    let mealDaysCount: Int
    let journalDaysCount: Int
    let coachThreadsCount: Int
    let totalBytesOnDisk: Int64
    let isWALModeActive: Bool

    static let empty = SQLiteDatabaseStats(
        biometricDaysCount: 0,
        whoopCachedDaysCount: 0,
        mealDaysCount: 0,
        journalDaysCount: 0,
        coachThreadsCount: 0,
        totalBytesOnDisk: 0,
        isWALModeActive: false
    )

    var formattedSize: String {
        if totalBytesOnDisk < 1024 {
            return "\(totalBytesOnDisk) B"
        } else if totalBytesOnDisk < 1_048_576 {
            return String(format: "%.1f KB", Double(totalBytesOnDisk) / 1024.0)
        } else {
            return String(format: "%.2f MB", Double(totalBytesOnDisk) / 1_048_576.0)
        }
    }
}

struct SQLiteStorageBreakdown: Equatable, Sendable {
    let biometricDaysBytes: Int64
    let biometricDaysCount: Int
    let whoopSensorDaysBytes: Int64
    let whoopSensorDaysCount: Int
    let watchRawDaysBytes: Int64
    let watchRawDaysCount: Int
    let mealsBytes: Int64
    let mealsDaysCount: Int
    let journalBytes: Int64
    let journalDaysCount: Int
    let coachThreadsBytes: Int64
    let coachThreadsCount: Int
    let coreSettingsBytes: Int64
    let strengthLogsBytes: Int64
    let labReportsBytes: Int64
    let savedFoodsBytes: Int64
    let aiCachesBytes: Int64
    let sqliteTotalOnDiskBytes: Int64
    let backupFilesBytes: Int64
    let mealPhotosBytes: Int64
    let mealPhotosCount: Int
    let orphanMealPhotosCount: Int
    let orphanMealPhotosBytes: Int64
    let profileAvatarsBytes: Int64
    let isWALModeActive: Bool

    static let empty = SQLiteStorageBreakdown(
        biometricDaysBytes: 0, biometricDaysCount: 0,
        whoopSensorDaysBytes: 0, whoopSensorDaysCount: 0,
        watchRawDaysBytes: 0, watchRawDaysCount: 0,
        mealsBytes: 0, mealsDaysCount: 0,
        journalBytes: 0, journalDaysCount: 0,
        coachThreadsBytes: 0, coachThreadsCount: 0,
        coreSettingsBytes: 0, strengthLogsBytes: 0,
        labReportsBytes: 0, savedFoodsBytes: 0, aiCachesBytes: 0,
        sqliteTotalOnDiskBytes: 0, backupFilesBytes: 0,
        mealPhotosBytes: 0, mealPhotosCount: 0,
        orphanMealPhotosCount: 0, orphanMealPhotosBytes: 0,
        profileAvatarsBytes: 0, isWALModeActive: false
    )

    var totalAppDataBytes: Int64 {
        sqliteTotalOnDiskBytes + backupFilesBytes + mealPhotosBytes + profileAvatarsBytes
    }

    var sensorsCacheBytes: Int64 {
        whoopSensorDaysBytes + watchRawDaysBytes
    }

    var mediaPhotosBytes: Int64 {
        mealPhotosBytes + profileAvatarsBytes
    }

    var aiAndChatsBytes: Int64 {
        aiCachesBytes + coachThreadsBytes
    }

    var logsAndLibraryBytes: Int64 {
        strengthLogsBytes + labReportsBytes + savedFoodsBytes + mealsBytes + journalBytes
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let safe = max(0, bytes)
        if safe < 1024 {
            return "\(safe) B"
        } else if safe < 1_048_576 {
            return String(format: "%.1f KB", Double(safe) / 1024.0)
        } else {
            return String(format: "%.2f MB", Double(safe) / 1_048_576.0)
        }
    }
}

struct StorageMaintenanceReport: Equatable, Sendable {
    let freedBytes: Int64
    let prunedAiCachesCount: Int
    let prunedWatchRawDaysCount: Int
    let prunedWhoopCacheDaysCount: Int
    let removedOrphanPhotosCount: Int
    let vacuumSucceeded: Bool
}

struct SQLiteAICachesPayload: Codable, Equatable {
    var sectionCoachingCache: [String: SectionCoachingCard]
    var weeklyAiInsightsCache: [String: WeeklyAiReviewInsight]
    var archivedAiInsights: [ArchivedAiInsight]
    var coachMemories: [CoachMemoryRecord]
    var coachEpisodes: [CoachEpisodeSummary]
}

struct SQLiteOlderRowsBundle: @unchecked Sendable {
    let biometricDays: [String: RealBiometricDaySummary]
    let whoopDays: [String: WhoopBleDailySensorCache]
    let watchRawDays: [String: WatchRawDaySnapshot]
    let mealDays: [String: [NutritionMealItem]]
    let journalDays: [String: SQLiteJournalDayRecord]
}

/// Compact per-day bundle stored in SQLite `journal_by_day` so editing one day's habits, note, mood, or nap
/// updates exactly 1 indexed row instead of re-encoding all historical journal dictionaries.
struct SQLiteJournalDayRecord: Codable, Equatable {
    var checkins: [String: JournalCheckState]?
    var mood: Int?
    var note: String?
    var quantities: [String: Double]?
    var eventTimes: [String: String]?
    var napMinutes: Int?
    var hydrationGlasses: Int?
    var manualNutrients: [String: Double]?

    var isEmpty: Bool {
        (checkins?.isEmpty ?? true)
            && mood == nil
            && (note?.isEmpty ?? true)
            && (quantities?.isEmpty ?? true)
            && (eventTimes?.isEmpty ?? true)
            && napMinutes == nil
            && hydrationGlasses == nil
            && (manualNutrients?.isEmpty ?? true)
    }
}

/// Lightweight core metadata/settings payload stored in `kv_state['core_v4']` (excludes heavy per-day tables).
struct SQLiteCoreStatePayload: Codable {
    var schemaVersion: Int
    var userProfile: UserPhysiologyProfile
    var isDarkMode: Bool
    var hasImportedOrPairedRealData: Bool
    var geminiApiKey: String
    var selectedGeminiModel: String
    var smartAlarmEnabled: Bool
    var wakeOffsetMinutes: Int
    var sleepGoalPct: Int
    var visibleTabs: [MainTab]
    var sectionCoachingCache: [String: SectionCoachingCard]
    var processedAutoSyncSignatures: [String]
    var lastAutoSyncStatus: String
    var shortcutSyncName: String
    var autoRunShortcutOnOpen: Bool
    var workoutRoutines: [WorkoutRoutineTemplate]
    var strengthLogs: [StrengthLoggedSet]
    var hiddenJournalHabitIds: [String]
    var customJournalHabits: [CustomJournalHabit]
    var notificationSettings: SmartNotificationSettings
    var savedFoodsLibrary: [SavedFoodLibraryItem]
    var customNutritionGoals: CustomNutritionGoals
    var homeLayout: HomeLayoutPreferences
    var activeCoachThreadId: String?
    var labReports: [LabReportRecord]
    var weeklyAiInsightsCache: [String: WeeklyAiReviewInsight]
    var cloudAIEnabled: Bool
    var allowKeylessAIFallback: Bool
    var redactPIIFromAI: Bool
    var healthKitPreviouslyAuthorized: Bool
    var coachMemoryNotes: [String]
    var globalGoalMode: GlobalGoalMode
    var nutritionRecipes: [NutritionRecipeTemplate]
    var cycleTrackingSettings: CycleTrackingSettings
    var autoDeloadModeActive: Bool
    var weatherCityName: String
    var weatherSnapshot: WeatherPhysiologySnapshot?
    var coachPersonalityTone: CoachPersonalityTone
    var coachDetailLevel: CoachDetailLevel
    var archivedAiInsights: [ArchivedAiInsight]
    var dynamicStrainNutritionEnabled: Bool
    var activeGoalEventPlan: GoalEventPlan?
    var voiceReadoutAutoEnabled: Bool
    var hrvCalculationMethod: HRVCalculationMethod
    var useMindfulMorningHrv: Bool
    var dualSensorFusionMode: DualSensorFusionMode
    var preferredWhoopModelRaw: String
    var whoopBroadcastHrEnabled: Bool
    var whoopFirmwareAlarmSyncEnabled: Bool
    var coachAIEngine: CoachAIEngine
    /// M1–M4 optional backward-compatible fields (nil when reading older SQLite core_v4 blobs).
    var coachMemories: [CoachMemoryRecord]? = nil
    var coachEpisodes: [CoachEpisodeSummary]? = nil
    var coachAutoMemoryMode: CoachAutoMemoryMode? = nil
    var physiologyCalibrationVersion: Int? = nil
    var autoSensorModeSwitchingEnabled: Bool? = nil
    var dismissedCoachingSlotKeys: [String]? = nil
    var calendarSyncEnabled: Bool? = nil
    var calendarPrivacyMode: CalendarPrivacyMode? = nil
    var selectedCalendarIds: [String]? = nil
    var googleCalendarIcsUrl: String? = nil
    var calendarAllowCoachWrites: Bool? = nil
    var calendarContextSnapshot: CalendarContextSnapshot? = nil
    var whoopWorkoutHapticsEnabled: Bool? = nil
    var whoopCircadianDlmoHapticEnabled: Bool? = nil
    var whoopWearPlacementMode: WhoopWearPlacementMode? = nil
    var whoopAutoDetectedPlacement: WhoopEffectivePlacement? = nil
    var personalVagalResonanceRpm: Double? = nil
    var orthostaticTestHistory: [OrthostaticTestRecord]? = nil
    var deletedWorkoutIds: [String]? = nil
    var deletedWorkoutExclusions: [DeletedWorkoutExclusion]? = nil
    var calendarSelectionExplicitlyEmpty: Bool? = nil
    var enabledExtraJournalHabitIds: [String]? = nil
    var hideAiMessages: Bool? = nil
    var biometricAppLockEnabled: Bool? = nil
    var privacyBlurOnBackgroundEnabled: Bool? = nil
}

/// Incremental write delta dispatched to `ImprovingSQLiteStore` on a serial background queue.
struct SQLiteWriteBatch {
    var corePayload: SQLiteCoreStatePayload? = nil
    var strengthLogs: [StrengthLoggedSet]? = nil
    var labReports: [LabReportRecord]? = nil
    var savedFoodsLibrary: [SavedFoodLibraryItem]? = nil
    var aiCaches: SQLiteAICachesPayload? = nil
    var upsertBiometricDays: [String: RealBiometricDaySummary] = [:]
    var deleteBiometricDates: Set<String> = []
    var upsertWhoopDays: [String: WhoopBleDailySensorCache] = [:]
    var deleteWhoopDates: Set<String> = []
    var upsertWatchRawDays: [String: WatchRawDaySnapshot] = [:]
    var deleteWatchRawDates: Set<String> = []
    var upsertMealDays: [String: [NutritionMealItem]] = [:]
    var deleteMealDates: Set<String> = []
    var upsertJournalDays: [String: SQLiteJournalDayRecord] = [:]
    var deleteJournalDates: Set<String> = []
    var replaceCoachThreads: [CoachChatThread]? = nil

    var isEmpty: Bool {
        corePayload == nil
            && strengthLogs == nil
            && labReports == nil
            && savedFoodsLibrary == nil
            && aiCaches == nil
            && upsertBiometricDays.isEmpty
            && deleteBiometricDates.isEmpty
            && upsertWhoopDays.isEmpty
            && deleteWhoopDates.isEmpty
            && upsertWatchRawDays.isEmpty
            && deleteWatchRawDates.isEmpty
            && upsertMealDays.isEmpty
            && deleteMealDates.isEmpty
            && upsertJournalDays.isEmpty
            && deleteJournalDates.isEmpty
            && replaceCoachThreads == nil
    }
}

/// Thread-safe native SQLite3 WAL persistence engine.
/// Every database operation is serialized through `lock` and designed to run on `persistenceQueue`
/// so `@MainActor` UI stays 100% responsive even with years of WHOOP 5-minute bins & biometrics.
final class ImprovingSQLiteStore: @unchecked Sendable {
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    /// Strict SQL identifier allowlist (defense-in-depth against CWE-89 even for internal callers).
    private static let allowedTables: Set<String> = [
        "biometric_days", "whoop_sensor_days", "watch_raw_days",
        "meals_by_day", "journal_by_day", "coach_threads",
        "kv_state", "sync_metadata", "whoop_pending_chunks"
    ]
    private static let allowedKeyCols: Set<String> = [
        "date_iso", "thread_id", "key", "chunk_id"
    ]

    static func isAllowedIdentifier(table: String, keyCol: String? = nil) -> Bool {
        guard allowedTables.contains(table) else { return false }
        if let keyCol {
            return allowedKeyCols.contains(keyCol)
        }
        return true
    }

    let dbURL: URL
    private let lock = NSLock()
    private var db: OpaquePointer?
    private var pendingChunkInsertStmt: OpaquePointer? = nil
    private var walActive: Bool = false
    private var fileProtectionApplied: Bool = false
    /// In-memory `(byteCount, fnv1a64)` per-table row fingerprint cache so SQLite WAL skips unchanged disk writes!
    private var rowFingerprints: [String: [String: (Int, UInt64)]] = [:]

    private struct SQLitePendingWhoopChunk: Codable {
        let familyRaw: String
        let streams: Streams
    }

    private static func makeDeterministicEncoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return enc
    }

    private static func blobFingerprint(_ data: Data) -> (Int, UInt64) {
        var h: UInt64 = 14695981039346656037
        data.withUnsafeBytes { raw in
            for b in raw {
                h ^= UInt64(b)
                h = h &* 1099511628211
            }
        }
        return (data.count, h)
    }

    init(dbURL: URL) {
        self.dbURL = dbURL
        try? FileManager.default.createDirectory(at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        lock.lock()
        openAndMigrateLocked()
        lock.unlock()
    }

    deinit {
        lock.lock()
        if let stmt = pendingChunkInsertStmt {
            sqlite3_finalize(stmt)
            pendingChunkInsertStmt = nil
        }
        if let handle = db {
            sqlite3_close_v2(handle)
            db = nil
        }
        lock.unlock()
    }

    static func sqliteURL(for legacyJsonURL: URL) -> URL {
        let baseName = legacyJsonURL.deletingPathExtension().lastPathComponent
        return legacyJsonURL.deletingLastPathComponent().appendingPathComponent("\(baseName)_v4.sqlite")
    }

    static func sqliteBackupURL(for dbURL: URL) -> URL {
        dbURL.appendingPathExtension("bak")
    }

    /// Reads the `updated_at` timestamp of a single indexed row (nil if missing).
    func rowUpdatedAt(table: String, keyCol: String, key: String) -> Double? {
        guard Self.isAllowedIdentifier(table: table, keyCol: keyCol) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else { return nil }
        var stmt: OpaquePointer?
        var out: Double? = nil
        let sql = "SELECT updated_at FROM \(table) WHERE \(keyCol) = ?;"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, key, -1, Self.sqliteTransient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                out = sqlite3_column_double(stmt, 0)
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    /// Creates an atomic, WAL-consistent hot backup of the SQLite database using SQLite's native Backup API.
    @discardableResult
    func writeHotBackup(to backupURL: URL? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let srcDb = db else { return false }
        let targetURL = backupURL ?? Self.sqliteBackupURL(for: dbURL)
        let tmpURL = targetURL.appendingPathExtension("tmp")
        let fm = FileManager.default
        try? fm.removeItem(at: tmpURL)

        var dstHandle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(tmpURL.path, &dstHandle, flags, nil) == SQLITE_OK, let dstDb = dstHandle else {
            if let dstHandle { sqlite3_close_v2(dstHandle) }
            try? fm.removeItem(at: tmpURL)
            return false
        }
        var ok = false
        if let backup = sqlite3_backup_init(dstDb, "main", srcDb, "main") {
            let stepRc = sqlite3_backup_step(backup, -1)
            let finishRc = sqlite3_backup_finish(backup)
            ok = (stepRc == SQLITE_DONE || stepRc == SQLITE_OK) && (finishRc == SQLITE_OK)
        }
        sqlite3_close_v2(dstDb)

        if ok {
            do {
                if fm.fileExists(atPath: targetURL.path) {
                    _ = try fm.replaceItemAt(targetURL, withItemAt: tmpURL)
                } else {
                    try fm.moveItem(at: tmpURL, to: targetURL)
                }
                #if os(iOS)
                try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: targetURL.path)
                #endif
                AppSecurityGuard.excludeFromBackup(targetURL)
                return true
            } catch {
                try? fm.removeItem(at: tmpURL)
                return false
            }
        } else {
            try? fm.removeItem(at: tmpURL)
            return false
        }
    }

    /// Checks whether the primary `.sqlite` file exists on disk yet fails integrity/schema load,
    /// quarantines the corrupt file, and restores from `.sqlite.bak` if available.
    func attemptCorruptDatabaseRecovery() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let fm = FileManager.default
        let backupURL = Self.sqliteBackupURL(for: dbURL)
        guard fm.fileExists(atPath: dbURL.path) || fm.fileExists(atPath: backupURL.path) else {
            return false
        }
        if let stmt = pendingChunkInsertStmt {
            sqlite3_finalize(stmt)
            pendingChunkInsertStmt = nil
        }
        if let handle = db {
            sqlite3_close_v2(handle)
            db = nil
        }
        fileProtectionApplied = false
        rowFingerprints.removeAll()

        if fm.fileExists(atPath: dbURL.path) {
            let dir = dbURL.deletingLastPathComponent()
            let quarantine = dir.appendingPathComponent("improving_sqlite_corrupt_\(Int(Date().timeIntervalSince1970)).sqlite")
            try? fm.copyItem(at: dbURL, to: quarantine)
            #if os(iOS)
            try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: quarantine.path)
            #endif
            AppSecurityGuard.excludeFromBackup(quarantine)
            // Prune stale quarantine copies older than 7 days
            if let existing = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
                let cutoff = Date().addingTimeInterval(-7 * 86_400)
                for f in existing where f.lastPathComponent.hasPrefix("improving_sqlite_corrupt_") {
                    let mdate = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    if mdate < cutoff { try? fm.removeItem(at: f) }
                }
            }
            for suffix in ["", "-wal", "-shm"] {
                try? fm.removeItem(atPath: dbURL.path + suffix)
            }
        }
        guard fm.fileExists(atPath: backupURL.path) else {
            openAndMigrateLocked()
            return false
        }
        do {
            try fm.copyItem(at: backupURL, to: dbURL)
            openAndMigrateLocked()
            return db != nil && (countRowsLocked(db: db!, table: "kv_state") > 0 || countRowsLocked(db: db!, table: "biometric_days") > 0)
        } catch {
            openAndMigrateLocked()
            return false
        }
    }

    // MARK: - Open, Pragmas & Schema

    private func openAndMigrateLocked() {
        guard db == nil else { return }
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(dbURL.path, &handle, flags, nil) == SQLITE_OK, let opened = handle else {
            if let handle { sqlite3_close_v2(handle) }
            return
        }
        db = opened
        sqlite3_busy_timeout(opened, 5000)

        // Enable WAL mode for fast concurrent reads & minimal write amplification
        var walStmt: OpaquePointer?
        if sqlite3_prepare_v2(opened, "PRAGMA journal_mode=WAL;", -1, &walStmt, nil) == SQLITE_OK {
            if sqlite3_step(walStmt) == SQLITE_ROW, let cStr = sqlite3_column_text(walStmt, 0) {
                walActive = String(cString: cStr).lowercased() == "wal"
            }
        }
        sqlite3_finalize(walStmt)

        execLocked("PRAGMA synchronous=NORMAL;")
        execLocked("PRAGMA temp_store=MEMORY;")
        execLocked("PRAGMA cache_size=-8000;")
        execLocked("PRAGMA mmap_size=33554432;")
        execLocked("PRAGMA secure_delete=ON;")
        execLocked("PRAGMA wal_autocheckpoint=4000;")
        execLocked("PRAGMA foreign_keys=OFF;")

        let schemaSQL = """
        CREATE TABLE IF NOT EXISTS biometric_days (
            date_iso TEXT PRIMARY KEY NOT NULL,
            updated_at REAL NOT NULL,
            payload BLOB NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_biometric_days_updated ON biometric_days(updated_at);

        CREATE TABLE IF NOT EXISTS whoop_sensor_days (
            date_iso TEXT PRIMARY KEY NOT NULL,
            updated_at REAL NOT NULL,
            bin_count INTEGER NOT NULL DEFAULT 0,
            payload BLOB NOT NULL
        );

        CREATE TABLE IF NOT EXISTS watch_raw_days (
            date_iso TEXT PRIMARY KEY NOT NULL,
            updated_at REAL NOT NULL,
            payload BLOB NOT NULL
        );

        CREATE TABLE IF NOT EXISTS meals_by_day (
            date_iso TEXT PRIMARY KEY NOT NULL,
            updated_at REAL NOT NULL,
            payload BLOB NOT NULL
        );

        CREATE TABLE IF NOT EXISTS journal_by_day (
            date_iso TEXT PRIMARY KEY NOT NULL,
            updated_at REAL NOT NULL,
            payload BLOB NOT NULL
        );

        CREATE TABLE IF NOT EXISTS coach_threads (
            thread_id TEXT PRIMARY KEY NOT NULL,
            sort_order INTEGER NOT NULL,
            updated_at REAL NOT NULL,
            payload BLOB NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_coach_threads_order ON coach_threads(sort_order);

        CREATE TABLE IF NOT EXISTS kv_state (
            key TEXT PRIMARY KEY NOT NULL,
            updated_at REAL NOT NULL,
            payload BLOB NOT NULL
        );

        CREATE TABLE IF NOT EXISTS sync_metadata (
            key TEXT PRIMARY KEY NOT NULL,
            value TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS whoop_pending_chunks (
            chunk_id INTEGER PRIMARY KEY AUTOINCREMENT,
            created_at REAL NOT NULL,
            payload BLOB NOT NULL
        );
        """
        execLocked(schemaSQL)
        applyFileProtectionLocked()
    }

    private func applyFileProtectionLocked(force: Bool = false) {
        #if os(iOS)
        guard force || !fileProtectionApplied else { return }
        let fm = FileManager.default
        let attrs: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        var allPresentAndProtected = true
        for suffix in ["", "-wal", "-shm"] {
            let path = dbURL.path + suffix
            if fm.fileExists(atPath: path) {
                if (try? fm.setAttributes(attrs, ofItemAtPath: path)) == nil {
                    allPresentAndProtected = false
                }
                if !suffix.isEmpty {
                    AppSecurityGuard.excludeFromBackup(URL(fileURLWithPath: path))
                }
            } else {
                // `-wal` / `-shm` are created lazily on first write; keep retrying until they exist too.
                allPresentAndProtected = false
            }
        }
        if allPresentAndProtected {
            fileProtectionApplied = true
        }
        #endif
    }

    @discardableResult
    private func execLocked(_ sql: String) -> Bool {
        guard let db else { return false }
        return sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    // MARK: - Incremental Write Transaction

    @discardableResult
    func applyBatch(_ batch: SQLiteWriteBatch) -> Bool {
        guard !batch.isEmpty else { return true }
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else { return false }

        let enc = Self.makeDeterministicEncoder()
        let now = Date().timeIntervalSince1970

        guard execLocked("BEGIN IMMEDIATE TRANSACTION;") else { return false }
        var ok = true

        if let core = batch.corePayload {
            if let data = try? enc.encode(core) {
                let fp = Self.blobFingerprint(data)
                let prev = rowFingerprints["kv_state"]?["core_v4"]
                if prev == nil || prev! != fp {
                    ok = ok && upsertKeyBlobLocked(db: db, table: "kv_state", keyCol: "key", key: "core_v4", updatedAt: now, data: data)
                    if ok { rowFingerprints["kv_state", default: [:]]["core_v4"] = fp }
                }
            } else {
                ok = false
            }
        }

        if ok, let logs = batch.strengthLogs {
            ok = upsertKVEncodableLocked(db: db, key: "strength_logs_v1", value: logs, updatedAt: now, encoder: enc)
        }
        if ok, let labs = batch.labReports {
            ok = upsertKVEncodableLocked(db: db, key: "lab_reports_v1", value: labs, updatedAt: now, encoder: enc)
        }
        if ok, let foods = batch.savedFoodsLibrary {
            ok = upsertKVEncodableLocked(db: db, key: "saved_foods_v1", value: foods, updatedAt: now, encoder: enc)
        }
        if ok, let caches = batch.aiCaches {
            ok = upsertKVEncodableLocked(db: db, key: "ai_caches_v1", value: caches, updatedAt: now, encoder: enc)
        }

        if ok && !batch.upsertBiometricDays.isEmpty {
            ok = upsertRowDictLocked(db: db, table: "biometric_days", sql: "INSERT OR REPLACE INTO biometric_days (date_iso, updated_at, payload) VALUES (?, ?, ?);", dict: batch.upsertBiometricDays, updatedAt: now, encoder: enc)
        }
        if ok && !batch.deleteBiometricDates.isEmpty {
            ok = deleteKeysLocked(db: db, table: "biometric_days", keyCol: "date_iso", keys: batch.deleteBiometricDates)
        }

        if ok && !batch.upsertWhoopDays.isEmpty {
            ok = upsertWhoopDictLocked(db: db, dict: batch.upsertWhoopDays, updatedAt: now, encoder: enc)
        }
        if ok && !batch.deleteWhoopDates.isEmpty {
            ok = deleteKeysLocked(db: db, table: "whoop_sensor_days", keyCol: "date_iso", keys: batch.deleteWhoopDates)
        }

        if ok && !batch.upsertWatchRawDays.isEmpty {
            ok = upsertRowDictLocked(db: db, table: "watch_raw_days", sql: "INSERT OR REPLACE INTO watch_raw_days (date_iso, updated_at, payload) VALUES (?, ?, ?);", dict: batch.upsertWatchRawDays, updatedAt: now, encoder: enc)
        }
        if ok && !batch.deleteWatchRawDates.isEmpty {
            ok = deleteKeysLocked(db: db, table: "watch_raw_days", keyCol: "date_iso", keys: batch.deleteWatchRawDates)
        }

        if ok && !batch.upsertMealDays.isEmpty {
            ok = upsertRowDictLocked(db: db, table: "meals_by_day", sql: "INSERT OR REPLACE INTO meals_by_day (date_iso, updated_at, payload) VALUES (?, ?, ?);", dict: batch.upsertMealDays, updatedAt: now, encoder: enc)
        }
        if ok && !batch.deleteMealDates.isEmpty {
            ok = deleteKeysLocked(db: db, table: "meals_by_day", keyCol: "date_iso", keys: batch.deleteMealDates)
        }

        if ok && !batch.upsertJournalDays.isEmpty {
            ok = upsertRowDictLocked(db: db, table: "journal_by_day", sql: "INSERT OR REPLACE INTO journal_by_day (date_iso, updated_at, payload) VALUES (?, ?, ?);", dict: batch.upsertJournalDays, updatedAt: now, encoder: enc)
        }
        if ok && !batch.deleteJournalDates.isEmpty {
            ok = deleteKeysLocked(db: db, table: "journal_by_day", keyCol: "date_iso", keys: batch.deleteJournalDates)
        }

        if ok, let threads = batch.replaceCoachThreads {
            ok = replaceCoachThreadsLocked(db: db, threads: threads, updatedAt: now, encoder: enc)
        }

        if ok {
            let committed = execLocked("COMMIT;")
            if committed {
                applyFileProtectionLocked()
            } else {
                _ = execLocked("ROLLBACK;")
                rowFingerprints.removeAll()
                ok = false
            }
        } else {
            _ = execLocked("ROLLBACK;")
            rowFingerprints.removeAll()
        }
        return ok
    }

    /// Ultra-fast single-table WAL commit for WHOOP historical offload chunks (< 0.5 ms per chunk!).
    @discardableResult
    func upsertWhoopDaysOnly(_ days: [String: WhoopBleDailySensorCache], deleteDates: Set<String> = []) -> Bool {
        var batch = SQLiteWriteBatch()
        batch.upsertWhoopDays = days
        batch.deleteWhoopDates = deleteDates
        return applyBatch(batch)
    }

    /// Appends ONLY the compact raw decoded `Streams` delta (< 4 KB) into `whoop_pending_chunks` in WAL mode (< 0.05 ms!)
    /// Encodes JSON completely OUTSIDE `lock` and reuses a cached prepared SQLite statement so every chunk ACK flies!
    func appendWhoopPendingChunk(streams: Streams, familyRaw: String) -> Int64? {
        let rec = SQLitePendingWhoopChunk(familyRaw: familyRaw, streams: streams)
        guard let data = try? JSONEncoder().encode(rec) else { return nil }
        return insertPendingChunkBlob(data)
    }

    /// Ultra-fast zero-JSON binary WAL journaler for raw WHOOP wire chunks (`"WRF1"`, ~5 KB vs ~40 KB JSON, ~3 µs encode).
    /// Persists 100% lossless raw frames BEFORE `CMD 23` ACK so safe-trim holds even under sudden power loss.
    func appendWhoopPendingRawChunk(_ envelope: WhoopRawChunkEnvelope) -> Int64? {
        let data = WhoopRawChunkCodec.encode(envelope)
        return insertPendingChunkBlob(data)
    }

    private func insertPendingChunkBlob(_ data: Data) -> Int64? {
        let now = Date().timeIntervalSince1970
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else { return nil }
        if pendingChunkInsertStmt == nil {
            let sql = "INSERT INTO whoop_pending_chunks (created_at, payload) VALUES (?, ?);"
            var prepared: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &prepared, nil) == SQLITE_OK, let prepared else { return nil }
            pendingChunkInsertStmt = prepared
        }
        guard let stmt = pendingChunkInsertStmt else { return nil }
        sqlite3_reset(stmt)
        sqlite3_clear_bindings(stmt)
        sqlite3_bind_double(stmt, 1, now)
        _ = data.withUnsafeBytes { buf in
            sqlite3_bind_blob(stmt, 2, buf.baseAddress, Int32(buf.count), Self.sqliteTransient)
        }
        let stepRc = sqlite3_step(stmt)
        sqlite3_reset(stmt)
        guard stepRc == SQLITE_DONE else { return nil }
        return sqlite3_last_insert_rowid(db)
    }

    /// Atomically compacts dirty `whoop_sensor_days` rows AND purges already-folded rows in `whoop_pending_chunks`.
    @discardableResult
    func commitBatchedWhoopDays(
        _ days: [String: WhoopBleDailySensorCache],
        deleteDates: Set<String> = [],
        purgeChunksUpToId maxChunkId: Int64? = nil
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else { return false }

        let enc = Self.makeDeterministicEncoder()
        let now = Date().timeIntervalSince1970
        guard execLocked("BEGIN IMMEDIATE TRANSACTION;") else { return false }
        var ok = true
        if !days.isEmpty {
            ok = upsertWhoopDictLocked(db: db, dict: days, updatedAt: now, encoder: enc)
        }
        if ok && !deleteDates.isEmpty {
            ok = deleteKeysLocked(db: db, table: "whoop_sensor_days", keyCol: "date_iso", keys: deleteDates)
        }
        if ok, let maxId = maxChunkId, maxId > 0 {
            let sql = "DELETE FROM whoop_pending_chunks WHERE chunk_id <= ?;"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
                sqlite3_bind_int64(stmt, 1, maxId)
                ok = (sqlite3_step(stmt) == SQLITE_DONE)
                sqlite3_finalize(stmt)
            } else {
                ok = false
            }
        }
        if ok {
            let committed = execLocked("COMMIT;")
            if committed {
                applyFileProtectionLocked()
                if maxChunkId != nil {
                    // Non-blocking passive WAL checkpoint off the BLE ACK path keeps the WAL compact during large backlogs.
                    _ = sqlite3_wal_checkpoint_v2(db, nil, SQLITE_CHECKPOINT_PASSIVE, nil, nil)
                }
            } else {
                _ = execLocked("ROLLBACK;")
                rowFingerprints.removeAll()
                ok = false
            }
        } else {
            _ = execLocked("ROLLBACK;")
            rowFingerprints.removeAll()
        }
        return ok
    }

    // MARK: - Full & Metadata Reads

    func hasAnyPersistedState() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else { return false }
        return countRowsLocked(db: db, table: "kv_state") > 0
            || countRowsLocked(db: db, table: "biometric_days") > 0
    }

    /// Loads the complete `PersistedSnapshot` reconstructed from all indexed SQLite tables.
    func loadFullSnapshot() -> ImprovingStore.PersistedSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        return loadSnapshotLocked(cutoffIso: nil)?.snapshot
    }

    /// Phase-1 fast cold-launch loader: loads core settings + separated collections + rows with `date_iso >= cutoffIso`
    /// plus the count of older rows still on disk for Phase-2 background hydration.
    func loadRecentSnapshot(cutoffIso: String) -> (snapshot: ImprovingStore.PersistedSnapshot, olderRowsCount: Int)? {
        lock.lock()
        defer { lock.unlock() }
        return loadSnapshotLocked(cutoffIso: cutoffIso)
    }

    /// Phase-2 background historical archive loader: loads all rows strictly older than `cutoffIso`
    /// without clobbering already-loaded recent fingerprints.
    func loadOlderRows(beforeCutoffIso cutoffIso: String) -> SQLiteOlderRowsBundle {
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else {
            return SQLiteOlderRowsBundle(biometricDays: [:], whoopDays: [:], watchRawDays: [:], mealDays: [:], journalDays: [:])
        }
        let dec = JSONDecoder()
        var ignoredCorrupt = false
        let bioDays: [String: RealBiometricDaySummary] = loadRowsFilteredLocked(
            db: db,
            table: "biometric_days",
            sql: "SELECT date_iso, payload FROM biometric_days WHERE date_iso < ?;",
            cutoffIso: cutoffIso,
            mergeIntoExistingFingerprints: true,
            type: RealBiometricDaySummary.self,
            decoder: dec,
            corrupted: &ignoredCorrupt
        )
        let whoopDays: [String: WhoopBleDailySensorCache] = loadRowsFilteredLocked(
            db: db,
            table: "whoop_sensor_days",
            sql: "SELECT date_iso, payload FROM whoop_sensor_days WHERE date_iso < ?;",
            cutoffIso: cutoffIso,
            mergeIntoExistingFingerprints: true,
            type: WhoopBleDailySensorCache.self,
            decoder: dec,
            corrupted: &ignoredCorrupt
        )
        let watchRawDays: [String: WatchRawDaySnapshot] = loadRowsFilteredLocked(
            db: db,
            table: "watch_raw_days",
            sql: "SELECT date_iso, payload FROM watch_raw_days WHERE date_iso < ?;",
            cutoffIso: cutoffIso,
            mergeIntoExistingFingerprints: true,
            type: WatchRawDaySnapshot.self,
            decoder: dec,
            corrupted: &ignoredCorrupt
        )
        let mealDays: [String: [NutritionMealItem]] = loadRowsFilteredLocked(
            db: db,
            table: "meals_by_day",
            sql: "SELECT date_iso, payload FROM meals_by_day WHERE date_iso < ?;",
            cutoffIso: cutoffIso,
            mergeIntoExistingFingerprints: true,
            type: [NutritionMealItem].self,
            decoder: dec,
            corrupted: &ignoredCorrupt
        )
        let journalDays: [String: SQLiteJournalDayRecord] = loadRowsFilteredLocked(
            db: db,
            table: "journal_by_day",
            sql: "SELECT date_iso, payload FROM journal_by_day WHERE date_iso < ?;",
            cutoffIso: cutoffIso,
            mergeIntoExistingFingerprints: true,
            type: SQLiteJournalDayRecord.self,
            decoder: dec,
            corrupted: &ignoredCorrupt
        )
        return SQLiteOlderRowsBundle(
            biometricDays: bioDays,
            whoopDays: whoopDays,
            watchRawDays: watchRawDays,
            mealDays: mealDays,
            journalDays: journalDays
        )
    }

    private func loadSnapshotLocked(cutoffIso: String?) -> (snapshot: ImprovingStore.PersistedSnapshot, olderRowsCount: Int)? {
        openAndMigrateLocked()
        guard let db else { return nil }

        let dec = JSONDecoder()
        guard let coreData = readKeyBlobLocked(db: db, table: "kv_state", keyCol: "key", key: "core_v4"),
              let core = try? dec.decode(SQLiteCoreStatePayload.self, from: coreData) else {
            return nil
        }
        rowFingerprints["kv_state", default: [:]]["core_v4"] = Self.blobFingerprint(coreData)

        // Read decoupled heavy collections from their dedicated kv_state rows, seamlessly falling back
        // to legacy embedded `core_v4` arrays when upgrading from older databases!
        var missingStrengthRow = false
        var missingLabsRow = false
        var missingFoodsRow = false
        var missingAiRow = false

        let strengthLogs: [StrengthLoggedSet] = {
            if let data = readKeyBlobLocked(db: db, table: "kv_state", keyCol: "key", key: "strength_logs_v1"),
               let decoded = try? dec.decode([StrengthLoggedSet].self, from: data) {
                rowFingerprints["kv_state", default: [:]]["strength_logs_v1"] = Self.blobFingerprint(data)
                return decoded
            }
            missingStrengthRow = true
            return core.strengthLogs
        }()
        let labReports: [LabReportRecord] = {
            if let data = readKeyBlobLocked(db: db, table: "kv_state", keyCol: "key", key: "lab_reports_v1"),
               let decoded = try? dec.decode([LabReportRecord].self, from: data) {
                rowFingerprints["kv_state", default: [:]]["lab_reports_v1"] = Self.blobFingerprint(data)
                return decoded
            }
            missingLabsRow = true
            return core.labReports
        }()
        let savedFoodsLibrary: [SavedFoodLibraryItem] = {
            if let data = readKeyBlobLocked(db: db, table: "kv_state", keyCol: "key", key: "saved_foods_v1"),
               let decoded = try? dec.decode([SavedFoodLibraryItem].self, from: data) {
                rowFingerprints["kv_state", default: [:]]["saved_foods_v1"] = Self.blobFingerprint(data)
                return decoded
            }
            missingFoodsRow = true
            return core.savedFoodsLibrary
        }()
        let aiCaches: SQLiteAICachesPayload? = {
            if let data = readKeyBlobLocked(db: db, table: "kv_state", keyCol: "key", key: "ai_caches_v1"),
               let decoded = try? dec.decode(SQLiteAICachesPayload.self, from: data) {
                rowFingerprints["kv_state", default: [:]]["ai_caches_v1"] = Self.blobFingerprint(data)
                return decoded
            }
            missingAiRow = true
            return nil
        }()

        // One-time atomic backfill for databases upgrading from pre-decoupling schemas:
        // persist the 4 dedicated KV rows BEFORE any future `persistState()` slims `core_v4`!
        if missingStrengthRow || missingLabsRow || missingFoodsRow || missingAiRow {
            let enc = JSONEncoder()
            let now = Date().timeIntervalSince1970
            let migratedAi = SQLiteAICachesPayload(
                sectionCoachingCache: core.sectionCoachingCache,
                weeklyAiInsightsCache: core.weeklyAiInsightsCache,
                archivedAiInsights: core.archivedAiInsights,
                coachMemories: core.coachMemories ?? [],
                coachEpisodes: core.coachEpisodes ?? []
            )
            if execLocked("BEGIN IMMEDIATE;") {
                var ok = true
                if missingStrengthRow {
                    ok = ok && upsertKVEncodableLocked(db: db, key: "strength_logs_v1", value: strengthLogs, updatedAt: now, encoder: enc)
                }
                if missingLabsRow {
                    ok = ok && upsertKVEncodableLocked(db: db, key: "lab_reports_v1", value: labReports, updatedAt: now, encoder: enc)
                }
                if missingFoodsRow {
                    ok = ok && upsertKVEncodableLocked(db: db, key: "saved_foods_v1", value: savedFoodsLibrary, updatedAt: now, encoder: enc)
                }
                if missingAiRow {
                    ok = ok && upsertKVEncodableLocked(db: db, key: "ai_caches_v1", value: migratedAi, updatedAt: now, encoder: enc)
                }
                _ = execLocked(ok ? "COMMIT;" : "ROLLBACK;")
            }
        }

        var readCorrupted = false
        let bioDays: [String: RealBiometricDaySummary] = loadRowsFilteredLocked(
            db: db,
            table: "biometric_days",
            sql: cutoffIso == nil ? "SELECT date_iso, payload FROM biometric_days;" : "SELECT date_iso, payload FROM biometric_days WHERE date_iso >= ?;",
            cutoffIso: cutoffIso,
            mergeIntoExistingFingerprints: false,
            type: RealBiometricDaySummary.self,
            decoder: dec,
            corrupted: &readCorrupted
        )
        var whoopDays: [String: WhoopBleDailySensorCache] = loadRowsFilteredLocked(
            db: db,
            table: "whoop_sensor_days",
            sql: cutoffIso == nil ? "SELECT date_iso, payload FROM whoop_sensor_days;" : "SELECT date_iso, payload FROM whoop_sensor_days WHERE date_iso >= ?;",
            cutoffIso: cutoffIso,
            mergeIntoExistingFingerprints: false,
            type: WhoopBleDailySensorCache.self,
            decoder: dec,
            corrupted: &readCorrupted
        )
        // Replay any un-compacted WAL chunks from an interrupted historical offload (100% zero-loss recovery!)
        var chunkStmt: OpaquePointer?
        var replayedDates: Set<String> = []
        var maxReplayedChunkId: Int64 = 0
        if sqlite3_prepare_v2(db, "SELECT chunk_id, payload FROM whoop_pending_chunks ORDER BY chunk_id ASC;", -1, &chunkStmt, nil) == SQLITE_OK, let chunkStmt {
            while sqlite3_step(chunkStmt) == SQLITE_ROW {
                let cid = sqlite3_column_int64(chunkStmt, 0)
                if cid > maxReplayedChunkId { maxReplayedChunkId = cid }
                guard let blobPtr = sqlite3_column_blob(chunkStmt, 1) else { continue }
                let len = Int(sqlite3_column_bytes(chunkStmt, 1))
                let data = Data(bytes: blobPtr, count: len)
                if let env = WhoopRawChunkCodec.decode(data) {
                    let streams = extractHistoricalStreamsFast(
                        rawFrames: env.rawFrames,
                        deviceClockRef: env.deviceClockRef,
                        wallClockRef: env.wallClockRef,
                        family: env.family,
                        sessionOldestUnix: env.sessionOldestUnix,
                        sessionNewestUnix: env.sessionNewestUnix
                    )
                    let touched = DualSensorFusionEngine.ingestStreamsIntoCache(
                        streams,
                        family: env.family,
                        cache: &whoopDays,
                        isHistoricalOffload: true,
                        enforceStrictWallClockCeiling: true
                    )
                    replayedDates.formUnion(touched)
                } else if let rec = try? dec.decode(SQLitePendingWhoopChunk.self, from: data) {
                    let family: DeviceFamily = (rec.familyRaw == "whoop5") ? .whoop5 : .whoop4
                    let touched = DualSensorFusionEngine.ingestStreamsIntoCache(
                        rec.streams,
                        family: family,
                        cache: &whoopDays,
                        isHistoricalOffload: true,
                        enforceStrictWallClockCeiling: true
                    )
                    replayedDates.formUnion(touched)
                }
            }
            sqlite3_finalize(chunkStmt)
        }
        // Durable compaction on launch: flush replayed days into `whoop_sensor_days` BEFORE deleting `whoop_pending_chunks`
        // so the next incremental sync can NEVER purge un-compacted WAL records!
        if maxReplayedChunkId > 0 {
            var replayedDaysSubset: [String: WhoopBleDailySensorCache] = [:]
            for iso in replayedDates {
                if let cached = whoopDays[iso] {
                    replayedDaysSubset[iso] = cached
                }
            }
            if execLocked("BEGIN IMMEDIATE TRANSACTION;") {
                var compactOk = true
                if !replayedDaysSubset.isEmpty {
                    compactOk = upsertWhoopDictLocked(db: db, dict: replayedDaysSubset, updatedAt: Date().timeIntervalSince1970, encoder: Self.makeDeterministicEncoder())
                }
                if compactOk {
                    var delStmt: OpaquePointer?
                    if sqlite3_prepare_v2(db, "DELETE FROM whoop_pending_chunks WHERE chunk_id <= ?;", -1, &delStmt, nil) == SQLITE_OK, let delStmt {
                        sqlite3_bind_int64(delStmt, 1, maxReplayedChunkId)
                        compactOk = (sqlite3_step(delStmt) == SQLITE_DONE)
                        sqlite3_finalize(delStmt)
                    } else {
                        compactOk = false
                    }
                }
                if compactOk {
                    if execLocked("COMMIT;") {
                        applyFileProtectionLocked()
                        _ = sqlite3_wal_checkpoint_v2(db, nil, SQLITE_CHECKPOINT_PASSIVE, nil, nil)
                    } else {
                        _ = execLocked("ROLLBACK;")
                        rowFingerprints.removeAll()
                    }
                } else {
                    _ = execLocked("ROLLBACK;")
                    rowFingerprints.removeAll()
                }
            }
        }
        let watchRawDays: [String: WatchRawDaySnapshot] = loadRowsFilteredLocked(
            db: db,
            table: "watch_raw_days",
            sql: cutoffIso == nil ? "SELECT date_iso, payload FROM watch_raw_days;" : "SELECT date_iso, payload FROM watch_raw_days WHERE date_iso >= ?;",
            cutoffIso: cutoffIso,
            mergeIntoExistingFingerprints: false,
            type: WatchRawDaySnapshot.self,
            decoder: dec,
            corrupted: &readCorrupted
        )
        let mealDays: [String: [NutritionMealItem]] = loadRowsFilteredLocked(
            db: db,
            table: "meals_by_day",
            sql: cutoffIso == nil ? "SELECT date_iso, payload FROM meals_by_day;" : "SELECT date_iso, payload FROM meals_by_day WHERE date_iso >= ?;",
            cutoffIso: cutoffIso,
            mergeIntoExistingFingerprints: false,
            type: [NutritionMealItem].self,
            decoder: dec,
            corrupted: &readCorrupted
        )
        let journalDays: [String: SQLiteJournalDayRecord] = loadRowsFilteredLocked(
            db: db,
            table: "journal_by_day",
            sql: cutoffIso == nil ? "SELECT date_iso, payload FROM journal_by_day;" : "SELECT date_iso, payload FROM journal_by_day WHERE date_iso >= ?;",
            cutoffIso: cutoffIso,
            mergeIntoExistingFingerprints: false,
            type: SQLiteJournalDayRecord.self,
            decoder: dec,
            corrupted: &readCorrupted
        )
        if readCorrupted {
            // Surface partial SQLite corruption as nil so `loadPersistedState()` triggers automatic `.sqlite.bak` recovery!
            rowFingerprints.removeAll()
            return nil
        }
        let threads: [CoachChatThread] = loadOrderedCoachThreadsLocked(db: db, decoder: dec)

        let olderCount: Int
        if let cutoff = cutoffIso {
            olderCount = countRowsBeforeCutoffLocked(db: db, table: "biometric_days", cutoffIso: cutoff)
                + countRowsBeforeCutoffLocked(db: db, table: "whoop_sensor_days", cutoffIso: cutoff)
                + countRowsBeforeCutoffLocked(db: db, table: "watch_raw_days", cutoffIso: cutoff)
                + countRowsBeforeCutoffLocked(db: db, table: "meals_by_day", cutoffIso: cutoff)
                + countRowsBeforeCutoffLocked(db: db, table: "journal_by_day", cutoffIso: cutoff)
        } else {
            olderCount = 0
        }

        var checkins: [String: [String: JournalCheckState]] = [:]
        var moods: [String: Int] = [:]
        var notes: [String: String] = [:]
        var quantities: [String: [String: Double]] = [:]
        var eventTimes: [String: [String: String]] = [:]
        var naps: [String: Int] = [:]
        var hydGlasses: [String: Int] = [:]
        var manualNuts: [String: [String: Double]] = [:]

        for (iso, rec) in journalDays {
            if let c = rec.checkins, !c.isEmpty { checkins[iso] = c }
            if let m = rec.mood { moods[iso] = m }
            if let n = rec.note, !n.isEmpty { notes[iso] = n }
            if let q = rec.quantities, !q.isEmpty { quantities[iso] = q }
            if let t = rec.eventTimes, !t.isEmpty { eventTimes[iso] = t }
            if let np = rec.napMinutes { naps[iso] = np }
            if let hg = rec.hydrationGlasses { hydGlasses[iso] = hg }
            if let mn = rec.manualNutrients, !mn.isEmpty { manualNuts[iso] = mn }
        }

        let snapshot = ImprovingStore.PersistedSnapshot(
            schemaVersion: core.schemaVersion,
            userProfile: core.userProfile,
            isDarkMode: core.isDarkMode,
            hasImportedOrPairedRealData: core.hasImportedOrPairedRealData,
            realHistory: bioDays,
            journalCheckins: checkins,
            journalMoodByDate: moods,
            geminiApiKey: core.geminiApiKey,
            selectedGeminiModel: core.selectedGeminiModel,
            mealsByDate: mealDays,
            hydrationGlassesByDate: hydGlasses,
            smartAlarmEnabled: core.smartAlarmEnabled,
            wakeOffsetMinutes: core.wakeOffsetMinutes,
            sleepGoalPct: core.sleepGoalPct,
            visibleTabs: core.visibleTabs,
            sectionCoachingCache: aiCaches?.sectionCoachingCache ?? core.sectionCoachingCache,
            processedAutoSyncSignatures: core.processedAutoSyncSignatures,
            lastAutoSyncStatus: core.lastAutoSyncStatus,
            shortcutSyncName: core.shortcutSyncName,
            autoRunShortcutOnOpen: core.autoRunShortcutOnOpen,
            workoutRoutines: core.workoutRoutines,
            strengthLogs: strengthLogs,
            manualNutrientsByDate: manualNuts,
            hiddenJournalHabitIds: core.hiddenJournalHabitIds,
            enabledExtraJournalHabitIds: core.enabledExtraJournalHabitIds,
            customJournalHabits: core.customJournalHabits,
            journalNotesByDate: notes,
            journalEventTimesByDate: eventTimes,
            notificationSettings: core.notificationSettings,
            savedFoodsLibrary: savedFoodsLibrary,
            customNutritionGoals: core.customNutritionGoals,
            homeLayout: core.homeLayout,
            coachThreads: threads,
            activeCoachThreadId: core.activeCoachThreadId,
            labReports: labReports,
            weeklyAiInsightsCache: aiCaches?.weeklyAiInsightsCache ?? core.weeklyAiInsightsCache,
            cloudAIEnabled: core.cloudAIEnabled,
            allowKeylessAIFallback: core.allowKeylessAIFallback,
            redactPIIFromAI: core.redactPIIFromAI,
            hideAiMessages: core.hideAiMessages,
            healthKitPreviouslyAuthorized: core.healthKitPreviouslyAuthorized,
            napMinutesByDate: naps,
            journalQuantitiesByDate: quantities,
            coachMemoryNotes: core.coachMemoryNotes,
            globalGoalMode: core.globalGoalMode,
            nutritionRecipes: core.nutritionRecipes,
            cycleTrackingSettings: core.cycleTrackingSettings,
            autoDeloadModeActive: core.autoDeloadModeActive,
            weatherCityName: core.weatherCityName,
            weatherSnapshot: core.weatherSnapshot,
            coachPersonalityTone: core.coachPersonalityTone,
            coachDetailLevel: core.coachDetailLevel,
            archivedAiInsights: aiCaches?.archivedAiInsights ?? core.archivedAiInsights,
            dynamicStrainNutritionEnabled: core.dynamicStrainNutritionEnabled,
            activeGoalEventPlan: core.activeGoalEventPlan,
            voiceReadoutAutoEnabled: core.voiceReadoutAutoEnabled,
            hrvCalculationMethod: core.hrvCalculationMethod,
            useMindfulMorningHrv: core.useMindfulMorningHrv,
            dualSensorFusionMode: core.dualSensorFusionMode,
            preferredWhoopModelRaw: core.preferredWhoopModelRaw,
            whoopBroadcastHrEnabled: core.whoopBroadcastHrEnabled,
            whoopFirmwareAlarmSyncEnabled: core.whoopFirmwareAlarmSyncEnabled,
            whoopWorkoutHapticsEnabled: core.whoopWorkoutHapticsEnabled,
            whoopCircadianDlmoHapticEnabled: core.whoopCircadianDlmoHapticEnabled,
            whoopWearPlacementMode: core.whoopWearPlacementMode,
            whoopAutoDetectedPlacement: core.whoopAutoDetectedPlacement,
            personalVagalResonanceRpm: core.personalVagalResonanceRpm,
            orthostaticTestHistory: core.orthostaticTestHistory,
            whoopSensorCacheByDate: whoopDays,
            coachAIEngine: core.coachAIEngine,
            watchRawByDate: watchRawDays.isEmpty ? nil : watchRawDays,
            coachMemories: aiCaches?.coachMemories ?? core.coachMemories,
            coachEpisodes: aiCaches?.coachEpisodes ?? core.coachEpisodes,
            coachAutoMemoryMode: core.coachAutoMemoryMode,
            physiologyCalibrationVersion: core.physiologyCalibrationVersion,
            autoSensorModeSwitchingEnabled: core.autoSensorModeSwitchingEnabled,
            dismissedCoachingSlotKeys: core.dismissedCoachingSlotKeys,
            calendarSyncEnabled: core.calendarSyncEnabled,
            calendarPrivacyMode: core.calendarPrivacyMode,
            selectedCalendarIds: core.selectedCalendarIds,
            googleCalendarIcsUrl: core.googleCalendarIcsUrl,
            calendarAllowCoachWrites: core.calendarAllowCoachWrites,
            calendarContextSnapshot: core.calendarContextSnapshot,
            deletedWorkoutIds: core.deletedWorkoutIds,
            deletedWorkoutExclusions: core.deletedWorkoutExclusions,
            calendarSelectionExplicitlyEmpty: core.calendarSelectionExplicitlyEmpty,
            biometricAppLockEnabled: core.biometricAppLockEnabled,
            privacyBlurOnBackgroundEnabled: core.privacyBlurOnBackgroundEnabled
        )
        return (snapshot, olderCount)
    }

    /// Replaces the entire SQLite database atomically from a full `PersistedSnapshot`
    /// (used for one-time legacy v3 JSON migration, backup restore, and iCloud restore).
    @discardableResult
    func replaceEntireDatabase(from snap: ImprovingStore.PersistedSnapshot) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else { return false }

        let enc = Self.makeDeterministicEncoder()
        let now = Date().timeIntervalSince1970
        let core = Self.extractCorePayload(from: snap, slimSeparatedDomains: true)
        let aiCaches = Self.extractAICachesPayload(from: snap)
        let journalDays = Self.buildJournalDayRecords(from: snap)

        guard let coreData = try? enc.encode(core) else {
            return false
        }

        guard execLocked("BEGIN IMMEDIATE TRANSACTION;") else { return false }
        rowFingerprints.removeAll()
        var ok = true
        for tbl in ["biometric_days", "whoop_sensor_days", "whoop_pending_chunks", "watch_raw_days", "meals_by_day", "journal_by_day", "coach_threads"] {
            ok = ok && execLocked("DELETE FROM \(tbl);")
        }
        if ok {
            ok = upsertKeyBlobLocked(db: db, table: "kv_state", keyCol: "key", key: "core_v4", updatedAt: now, data: coreData)
            if ok { rowFingerprints["kv_state", default: [:]]["core_v4"] = Self.blobFingerprint(coreData) }
        }
        if ok {
            ok = upsertKVEncodableLocked(db: db, key: "strength_logs_v1", value: snap.strengthLogs ?? [], updatedAt: now, encoder: enc)
        }
        if ok {
            ok = upsertKVEncodableLocked(db: db, key: "lab_reports_v1", value: snap.labReports ?? [], updatedAt: now, encoder: enc)
        }
        if ok {
            ok = upsertKVEncodableLocked(db: db, key: "saved_foods_v1", value: snap.savedFoodsLibrary ?? [], updatedAt: now, encoder: enc)
        }
        if ok {
            ok = upsertKVEncodableLocked(db: db, key: "ai_caches_v1", value: aiCaches, updatedAt: now, encoder: enc)
        }
        if ok && !snap.realHistory.isEmpty {
            ok = upsertRowDictLocked(db: db, table: "biometric_days", sql: "INSERT OR REPLACE INTO biometric_days (date_iso, updated_at, payload) VALUES (?, ?, ?);", dict: snap.realHistory, updatedAt: now, encoder: enc)
        }
        if ok, let wc = snap.whoopSensorCacheByDate, !wc.isEmpty {
            ok = upsertWhoopDictLocked(db: db, dict: wc, updatedAt: now, encoder: enc)
        }
        if ok, let wr = snap.watchRawByDate, !wr.isEmpty {
            ok = upsertRowDictLocked(db: db, table: "watch_raw_days", sql: "INSERT OR REPLACE INTO watch_raw_days (date_iso, updated_at, payload) VALUES (?, ?, ?);", dict: wr, updatedAt: now, encoder: enc)
        }
        if ok && !snap.mealsByDate.isEmpty {
            ok = upsertRowDictLocked(db: db, table: "meals_by_day", sql: "INSERT OR REPLACE INTO meals_by_day (date_iso, updated_at, payload) VALUES (?, ?, ?);", dict: snap.mealsByDate, updatedAt: now, encoder: enc)
        }
        if ok && !journalDays.isEmpty {
            ok = upsertRowDictLocked(db: db, table: "journal_by_day", sql: "INSERT OR REPLACE INTO journal_by_day (date_iso, updated_at, payload) VALUES (?, ?, ?);", dict: journalDays, updatedAt: now, encoder: enc)
        }
        if ok, let threads = snap.coachThreads, !threads.isEmpty {
            ok = replaceCoachThreadsLocked(db: db, threads: threads, updatedAt: now, encoder: enc)
        }

        if ok {
            let committed = execLocked("COMMIT;")
            if committed {
                applyFileProtectionLocked()
            } else {
                _ = execLocked("ROLLBACK;")
                rowFingerprints.removeAll()
                ok = false
            }
        } else {
            _ = execLocked("ROLLBACK;")
            rowFingerprints.removeAll()
        }
        return ok
    }

    /// Truncates the WAL, runs SQLite `VACUUM` + `PRAGMA optimize`, and refreshes `.sqlite.bak` to reclaim disk space.
    @discardableResult
    func compactAndVacuum() -> Bool {
        lock.lock()
        openAndMigrateLocked()
        guard let db else {
            lock.unlock()
            return false
        }
        _ = sqlite3_wal_checkpoint_v2(db, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil)
        let vacuumOk = execLocked("VACUUM;")
        _ = execLocked("PRAGMA optimize;")
        _ = sqlite3_wal_checkpoint_v2(db, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil)
        applyFileProtectionLocked(force: true)
        lock.unlock()
        if vacuumOk {
            _ = writeHotBackup()
        }
        return vacuumOk
    }

    func detailedStorageBreakdown(
        mealPhotosBytes: Int64,
        mealPhotosCount: Int,
        orphanMealPhotosCount: Int,
        orphanMealPhotosBytes: Int64,
        profileAvatarsBytes: Int64,
        legacyJsonURL: URL?
    ) -> SQLiteStorageBreakdown {
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else { return .empty }

        let fm = FileManager.default
        var sqliteDiskBytes: Int64 = 0
        for suffix in ["", "-wal", "-shm"] {
            let p = dbURL.path + suffix
            if let a = try? fm.attributesOfItem(atPath: p), let n = a[.size] as? NSNumber {
                sqliteDiskBytes += n.int64Value
            }
        }
        var backupBytes: Int64 = 0
        let bakPath = Self.sqliteBackupURL(for: dbURL).path
        if let a = try? fm.attributesOfItem(atPath: bakPath), let n = a[.size] as? NSNumber {
            backupBytes += n.int64Value
        }
        if let legacy = legacyJsonURL {
            let legacyBase = legacy.deletingPathExtension().lastPathComponent
            let legacyDir = legacy.deletingLastPathComponent()
            for candidate in [
                legacy,
                legacy.appendingPathExtension("bak"),
                legacyDir.appendingPathComponent("\(legacyBase)_biometrics.json"),
                legacyDir.appendingPathComponent("\(legacyBase)_coach.json"),
                legacyDir.appendingPathComponent("\(legacyBase)_whoopcache.json")
            ] {
                if let a = try? fm.attributesOfItem(atPath: candidate.path), let n = a[.size] as? NSNumber {
                    backupBytes += n.int64Value
                }
            }
        }

        return SQLiteStorageBreakdown(
            biometricDaysBytes: sumPayloadBytesLocked(db: db, table: "biometric_days"),
            biometricDaysCount: countRowsLocked(db: db, table: "biometric_days"),
            whoopSensorDaysBytes: sumPayloadBytesLocked(db: db, table: "whoop_sensor_days"),
            whoopSensorDaysCount: countRowsLocked(db: db, table: "whoop_sensor_days"),
            watchRawDaysBytes: sumPayloadBytesLocked(db: db, table: "watch_raw_days"),
            watchRawDaysCount: countRowsLocked(db: db, table: "watch_raw_days"),
            mealsBytes: sumPayloadBytesLocked(db: db, table: "meals_by_day"),
            mealsDaysCount: countRowsLocked(db: db, table: "meals_by_day"),
            journalBytes: sumPayloadBytesLocked(db: db, table: "journal_by_day"),
            journalDaysCount: countRowsLocked(db: db, table: "journal_by_day"),
            coachThreadsBytes: sumPayloadBytesLocked(db: db, table: "coach_threads"),
            coachThreadsCount: countRowsLocked(db: db, table: "coach_threads"),
            coreSettingsBytes: kvPayloadBytesLocked(db: db, key: "core_v4"),
            strengthLogsBytes: kvPayloadBytesLocked(db: db, key: "strength_logs_v1"),
            labReportsBytes: kvPayloadBytesLocked(db: db, key: "lab_reports_v1"),
            savedFoodsBytes: kvPayloadBytesLocked(db: db, key: "saved_foods_v1"),
            aiCachesBytes: kvPayloadBytesLocked(db: db, key: "ai_caches_v1"),
            sqliteTotalOnDiskBytes: sqliteDiskBytes,
            backupFilesBytes: backupBytes,
            mealPhotosBytes: mealPhotosBytes,
            mealPhotosCount: mealPhotosCount,
            orphanMealPhotosCount: orphanMealPhotosCount,
            orphanMealPhotosBytes: orphanMealPhotosBytes,
            profileAvatarsBytes: profileAvatarsBytes,
            isWALModeActive: walActive
        )
    }

    func setSyncMetadata(key: String, value: String) {
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else { return }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO sync_metadata (key, value) VALUES (?, ?);", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, key, -1, Self.sqliteTransient)
            sqlite3_bind_text(stmt, 2, value, -1, Self.sqliteTransient)
            _ = sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    func getSyncMetadata(key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else { return nil }
        var stmt: OpaquePointer?
        var out: String? = nil
        if sqlite3_prepare_v2(db, "SELECT value FROM sync_metadata WHERE key = ?;", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, key, -1, Self.sqliteTransient)
            if sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0) {
                out = String(cString: cStr)
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func stats() -> SQLiteDatabaseStats {
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else {
            return SQLiteDatabaseStats(biometricDaysCount: 0, whoopCachedDaysCount: 0, mealDaysCount: 0, journalDaysCount: 0, coachThreadsCount: 0, totalBytesOnDisk: 0, isWALModeActive: false)
        }
        let fm = FileManager.default
        var bytes: Int64 = 0
        for suffix in ["", "-wal", "-shm"] {
            let p = dbURL.path + suffix
            if let a = try? fm.attributesOfItem(atPath: p), let n = a[.size] as? NSNumber {
                bytes += n.int64Value
            }
        }
        return SQLiteDatabaseStats(
            biometricDaysCount: countRowsLocked(db: db, table: "biometric_days"),
            whoopCachedDaysCount: countRowsLocked(db: db, table: "whoop_sensor_days"),
            mealDaysCount: countRowsLocked(db: db, table: "meals_by_day"),
            journalDaysCount: countRowsLocked(db: db, table: "journal_by_day"),
            coachThreadsCount: countRowsLocked(db: db, table: "coach_threads"),
            totalBytesOnDisk: bytes,
            isWALModeActive: walActive
        )
    }

    /// Reads live SQLite security & performance PRAGMA states (`secure_delete`, `mmap_size`, `walActive`) for verification & telemetry.
    func readSecurityAndPerfPragmas() -> (secureDelete: Bool, mmapSizeBytes: Int64, walMode: Bool) {
        lock.lock()
        defer { lock.unlock() }
        openAndMigrateLocked()
        guard let db else { return (false, 0, false) }
        func queryInt64(_ pragmaSql: String) -> Int64 {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, pragmaSql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
            defer { sqlite3_finalize(stmt) }
            return sqlite3_step(stmt) == SQLITE_ROW ? sqlite3_column_int64(stmt, 0) : 0
        }
        let secDel = queryInt64("PRAGMA secure_delete;") != 0
        let mmapBytes = queryInt64("PRAGMA mmap_size;")
        return (secDel, mmapBytes, walActive)
    }

    // MARK: - Snapshot Decomposition Helpers

    static func extractAICachesPayload(from snap: ImprovingStore.PersistedSnapshot) -> SQLiteAICachesPayload {
        SQLiteAICachesPayload(
            sectionCoachingCache: snap.sectionCoachingCache ?? [:],
            weeklyAiInsightsCache: snap.weeklyAiInsightsCache ?? [:],
            archivedAiInsights: snap.archivedAiInsights ?? [],
            coachMemories: snap.coachMemories ?? [],
            coachEpisodes: snap.coachEpisodes ?? []
        )
    }

    static func extractCorePayload(
        from snap: ImprovingStore.PersistedSnapshot,
        slimSeparatedDomains: Bool = true
    ) -> SQLiteCoreStatePayload {
        SQLiteCoreStatePayload(
            schemaVersion: snap.schemaVersion ?? ImprovingStore.currentSchemaVersion,
            userProfile: snap.userProfile,
            isDarkMode: snap.isDarkMode,
            hasImportedOrPairedRealData: snap.hasImportedOrPairedRealData,
            geminiApiKey: snap.geminiApiKey,
            selectedGeminiModel: snap.selectedGeminiModel,
            smartAlarmEnabled: snap.smartAlarmEnabled,
            wakeOffsetMinutes: snap.wakeOffsetMinutes,
            sleepGoalPct: snap.sleepGoalPct,
            visibleTabs: snap.visibleTabs,
            sectionCoachingCache: slimSeparatedDomains ? [:] : (snap.sectionCoachingCache ?? [:]),
            processedAutoSyncSignatures: snap.processedAutoSyncSignatures ?? [],
            lastAutoSyncStatus: snap.lastAutoSyncStatus ?? "Listo · Esperando Atajos o carpeta Improving",
            shortcutSyncName: snap.shortcutSyncName ?? "Sync Improving",
            autoRunShortcutOnOpen: snap.autoRunShortcutOnOpen ?? false,
            workoutRoutines: snap.workoutRoutines ?? [],
            strengthLogs: slimSeparatedDomains ? [] : (snap.strengthLogs ?? []),
            hiddenJournalHabitIds: snap.hiddenJournalHabitIds ?? [],
            customJournalHabits: snap.customJournalHabits ?? [],
            notificationSettings: snap.notificationSettings ?? SmartNotificationSettings(),
            savedFoodsLibrary: slimSeparatedDomains ? [] : (snap.savedFoodsLibrary ?? []),
            customNutritionGoals: snap.customNutritionGoals ?? CustomNutritionGoals(),
            homeLayout: snap.homeLayout ?? HomeLayoutPreferences(),
            activeCoachThreadId: snap.activeCoachThreadId,
            labReports: slimSeparatedDomains ? [] : (snap.labReports ?? []),
            weeklyAiInsightsCache: slimSeparatedDomains ? [:] : (snap.weeklyAiInsightsCache ?? [:]),
            cloudAIEnabled: snap.cloudAIEnabled ?? true,
            allowKeylessAIFallback: snap.allowKeylessAIFallback ?? false,
            redactPIIFromAI: snap.redactPIIFromAI ?? false,
            healthKitPreviouslyAuthorized: snap.healthKitPreviouslyAuthorized ?? false,
            coachMemoryNotes: snap.coachMemoryNotes ?? [],
            globalGoalMode: snap.globalGoalMode ?? .longevidad,
            nutritionRecipes: snap.nutritionRecipes ?? [],
            cycleTrackingSettings: snap.cycleTrackingSettings ?? CycleTrackingSettings(),
            autoDeloadModeActive: snap.autoDeloadModeActive ?? false,
            weatherCityName: snap.weatherCityName ?? "",
            weatherSnapshot: snap.weatherSnapshot,
            coachPersonalityTone: snap.coachPersonalityTone ?? .directo,
            coachDetailLevel: snap.coachDetailLevel ?? .equilibrado,
            archivedAiInsights: slimSeparatedDomains ? [] : (snap.archivedAiInsights ?? []),
            dynamicStrainNutritionEnabled: snap.dynamicStrainNutritionEnabled ?? true,
            activeGoalEventPlan: snap.activeGoalEventPlan,
            voiceReadoutAutoEnabled: snap.voiceReadoutAutoEnabled ?? false,
            hrvCalculationMethod: snap.hrvCalculationMethod ?? .bevel,
            useMindfulMorningHrv: snap.useMindfulMorningHrv ?? false,
            dualSensorFusionMode: snap.dualSensorFusionMode ?? .autoBestOfBoth,
            preferredWhoopModelRaw: snap.preferredWhoopModelRaw ?? WhoopModel.whoop4.rawValue,
            whoopBroadcastHrEnabled: snap.whoopBroadcastHrEnabled ?? false,
            whoopFirmwareAlarmSyncEnabled: snap.whoopFirmwareAlarmSyncEnabled ?? true,
            coachAIEngine: snap.coachAIEngine ?? .gemini,
            coachMemories: slimSeparatedDomains ? nil : snap.coachMemories,
            coachEpisodes: slimSeparatedDomains ? nil : snap.coachEpisodes,
            coachAutoMemoryMode: snap.coachAutoMemoryMode,
            physiologyCalibrationVersion: snap.physiologyCalibrationVersion,
            autoSensorModeSwitchingEnabled: snap.autoSensorModeSwitchingEnabled,
            dismissedCoachingSlotKeys: snap.dismissedCoachingSlotKeys,
            calendarSyncEnabled: snap.calendarSyncEnabled,
            calendarPrivacyMode: snap.calendarPrivacyMode,
            selectedCalendarIds: snap.selectedCalendarIds,
            googleCalendarIcsUrl: snap.googleCalendarIcsUrl,
            calendarAllowCoachWrites: snap.calendarAllowCoachWrites,
            calendarContextSnapshot: snap.calendarContextSnapshot,
            whoopWorkoutHapticsEnabled: snap.whoopWorkoutHapticsEnabled,
            whoopCircadianDlmoHapticEnabled: snap.whoopCircadianDlmoHapticEnabled,
            whoopWearPlacementMode: snap.whoopWearPlacementMode,
            whoopAutoDetectedPlacement: snap.whoopAutoDetectedPlacement,
            personalVagalResonanceRpm: snap.personalVagalResonanceRpm,
            orthostaticTestHistory: snap.orthostaticTestHistory,
            deletedWorkoutIds: snap.deletedWorkoutIds,
            deletedWorkoutExclusions: snap.deletedWorkoutExclusions,
            calendarSelectionExplicitlyEmpty: snap.calendarSelectionExplicitlyEmpty,
            enabledExtraJournalHabitIds: snap.enabledExtraJournalHabitIds,
            hideAiMessages: snap.hideAiMessages,
            biometricAppLockEnabled: snap.biometricAppLockEnabled,
            privacyBlurOnBackgroundEnabled: snap.privacyBlurOnBackgroundEnabled
        )
    }

    static func buildJournalDayRecords(from snap: ImprovingStore.PersistedSnapshot) -> [String: SQLiteJournalDayRecord] {
        var allDates = Set<String>()
        allDates.formUnion(snap.journalCheckins.keys)
        allDates.formUnion(snap.journalMoodByDate.keys)
        allDates.formUnion((snap.journalNotesByDate ?? [:]).keys)
        allDates.formUnion((snap.journalQuantitiesByDate ?? [:]).keys)
        allDates.formUnion((snap.journalEventTimesByDate ?? [:]).keys)
        allDates.formUnion((snap.napMinutesByDate ?? [:]).keys)
        allDates.formUnion(snap.hydrationGlassesByDate.keys)
        allDates.formUnion((snap.manualNutrientsByDate ?? [:]).keys)

        var out: [String: SQLiteJournalDayRecord] = [:]
        out.reserveCapacity(allDates.count)
        for iso in allDates {
            let rec = SQLiteJournalDayRecord(
                checkins: snap.journalCheckins[iso],
                mood: snap.journalMoodByDate[iso],
                note: snap.journalNotesByDate?[iso],
                quantities: snap.journalQuantitiesByDate?[iso],
                eventTimes: snap.journalEventTimesByDate?[iso],
                napMinutes: snap.napMinutesByDate?[iso],
                hydrationGlasses: snap.hydrationGlassesByDate[iso],
                manualNutrients: snap.manualNutrientsByDate?[iso]
            )
            if !rec.isEmpty {
                out[iso] = rec
            }
        }
        return out
    }

    // MARK: - Low-Level SQLite Statement Helpers

    private func upsertKVEncodableLocked<T: Encodable>(
        db: OpaquePointer,
        key: String,
        value: T,
        updatedAt: Double,
        encoder: JSONEncoder
    ) -> Bool {
        guard let data = try? encoder.encode(value) else { return false }
        let fp = Self.blobFingerprint(data)
        if let prev = rowFingerprints["kv_state"]?[key], prev == fp {
            return true
        }
        let ok = upsertKeyBlobLocked(db: db, table: "kv_state", keyCol: "key", key: key, updatedAt: updatedAt, data: data)
        if ok {
            rowFingerprints["kv_state", default: [:]][key] = fp
        }
        return ok
    }

    private func upsertKeyBlobLocked(db: OpaquePointer, table: String, keyCol: String, key: String, updatedAt: Double, data: Data) -> Bool {
        guard Self.isAllowedIdentifier(table: table, keyCol: keyCol) else { return false }
        var stmt: OpaquePointer?
        let sql = "INSERT OR REPLACE INTO \(table) (\(keyCol), updated_at, payload) VALUES (?, ?, ?);"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, Self.sqliteTransient)
        sqlite3_bind_double(stmt, 2, updatedAt)
        _ = data.withUnsafeBytes { buf in
            sqlite3_bind_blob(stmt, 3, buf.baseAddress, Int32(buf.count), Self.sqliteTransient)
        }
        return sqlite3_step(stmt) == SQLITE_DONE
    }

    private func upsertRowDictLocked<T: Encodable>(db: OpaquePointer, table: String, sql: String, dict: [String: T], updatedAt: Double, encoder: JSONEncoder) -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
        defer { sqlite3_finalize(stmt) }
        var tableMap = rowFingerprints[table] ?? [:]
        for (key, value) in dict {
            guard let data = try? encoder.encode(value) else { return false }
            let fp = Self.blobFingerprint(data)
            if let prev = tableMap[key], prev == fp { continue }
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_text(stmt, 1, key, -1, Self.sqliteTransient)
            sqlite3_bind_double(stmt, 2, updatedAt)
            _ = data.withUnsafeBytes { buf in
                sqlite3_bind_blob(stmt, 3, buf.baseAddress, Int32(buf.count), Self.sqliteTransient)
            }
            if sqlite3_step(stmt) != SQLITE_DONE { return false }
            tableMap[key] = fp
        }
        rowFingerprints[table] = tableMap
        return true
    }

    private func upsertWhoopDictLocked(db: OpaquePointer, dict: [String: WhoopBleDailySensorCache], updatedAt: Double, encoder: JSONEncoder) -> Bool {
        let sql = "INSERT OR REPLACE INTO whoop_sensor_days (date_iso, updated_at, bin_count, payload) VALUES (?, ?, ?, ?);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
        defer { sqlite3_finalize(stmt) }
        var tableMap = rowFingerprints["whoop_sensor_days"] ?? [:]
        for (iso, cache) in dict {
            guard let data = try? encoder.encode(cache) else { return false }
            let fp = Self.blobFingerprint(data)
            if let prev = tableMap[iso], prev == fp { continue }
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_text(stmt, 1, iso, -1, Self.sqliteTransient)
            sqlite3_bind_double(stmt, 2, updatedAt)
            sqlite3_bind_int(stmt, 3, Int32(cache.binsByMinute.count))
            _ = data.withUnsafeBytes { buf in
                sqlite3_bind_blob(stmt, 4, buf.baseAddress, Int32(buf.count), Self.sqliteTransient)
            }
            if sqlite3_step(stmt) != SQLITE_DONE { return false }
            tableMap[iso] = fp
        }
        rowFingerprints["whoop_sensor_days"] = tableMap
        return true
    }

    private func deleteKeysLocked(db: OpaquePointer, table: String, keyCol: String, keys: Set<String>) -> Bool {
        guard Self.isAllowedIdentifier(table: table, keyCol: keyCol) else { return false }
        var stmt: OpaquePointer?
        let sql = "DELETE FROM \(table) WHERE \(keyCol) = ?;"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
        defer { sqlite3_finalize(stmt) }
        for key in keys {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_text(stmt, 1, key, -1, Self.sqliteTransient)
            if sqlite3_step(stmt) != SQLITE_DONE { return false }
            rowFingerprints[table]?.removeValue(forKey: key)
        }
        return true
    }

    private func replaceCoachThreadsLocked(db: OpaquePointer, threads: [CoachChatThread], updatedAt: Double, encoder: JSONEncoder) -> Bool {
        guard execLocked("DELETE FROM coach_threads;") else { return false }
        let sql = "INSERT OR REPLACE INTO coach_threads (thread_id, sort_order, updated_at, payload) VALUES (?, ?, ?, ?);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
        defer { sqlite3_finalize(stmt) }
        for (idx, t) in threads.prefix(30).enumerated() {
            guard let data = try? encoder.encode(t) else { continue }
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_text(stmt, 1, t.id, -1, Self.sqliteTransient)
            sqlite3_bind_int(stmt, 2, Int32(idx))
            sqlite3_bind_double(stmt, 3, updatedAt)
            _ = data.withUnsafeBytes { buf in
                sqlite3_bind_blob(stmt, 4, buf.baseAddress, Int32(buf.count), Self.sqliteTransient)
            }
            if sqlite3_step(stmt) != SQLITE_DONE { return false }
        }
        return true
    }

    private func readKeyBlobLocked(db: OpaquePointer, table: String, keyCol: String, key: String) -> Data? {
        guard Self.isAllowedIdentifier(table: table, keyCol: keyCol) else { return nil }
        var stmt: OpaquePointer?
        let sql = "SELECT payload FROM \(table) WHERE \(keyCol) = ?;"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, Self.sqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_blob(stmt, 0) else { return nil }
        let len = Int(sqlite3_column_bytes(stmt, 0))
        return Data(bytes: ptr, count: len)
    }

    private func loadRowsFilteredLocked<T: Decodable>(
        db: OpaquePointer,
        table: String,
        sql: String,
        cutoffIso: String?,
        mergeIntoExistingFingerprints: Bool,
        type: T.Type,
        decoder: JSONDecoder,
        corrupted: inout Bool
    ) -> [String: T] {
        var out: [String: T] = [:]
        var tableMap: [String: (Int, UInt64)] = mergeIntoExistingFingerprints ? (rowFingerprints[table] ?? [:]) : [:]
        var stmt: OpaquePointer?
        let prepRc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard prepRc == SQLITE_OK, let stmt else {
            if prepRc == SQLITE_CORRUPT || prepRc == SQLITE_NOTADB || prepRc == SQLITE_IOERR {
                corrupted = true
            }
            return out
        }
        defer { sqlite3_finalize(stmt) }
        if let cutoff = cutoffIso {
            sqlite3_bind_text(stmt, 1, cutoff, -1, Self.sqliteTransient)
        }
        var stepRc = sqlite3_step(stmt)
        while stepRc == SQLITE_ROW {
            if let keyCStr = sqlite3_column_text(stmt, 0),
               let blobPtr = sqlite3_column_blob(stmt, 1) {
                let key = String(cString: keyCStr)
                let len = Int(sqlite3_column_bytes(stmt, 1))
                let data = Data(bytes: blobPtr, count: len)
                if let decoded = try? decoder.decode(type, from: data) {
                    out[key] = decoded
                    if !mergeIntoExistingFingerprints || tableMap[key] == nil {
                        tableMap[key] = Self.blobFingerprint(data)
                    }
                }
            }
            stepRc = sqlite3_step(stmt)
        }
        if stepRc != SQLITE_DONE {
            corrupted = true
        }
        rowFingerprints[table] = tableMap
        return out
    }

    private func countRowsBeforeCutoffLocked(db: OpaquePointer, table: String, cutoffIso: String) -> Int {
        guard Self.isAllowedIdentifier(table: table) else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM \(table) WHERE date_iso < ?;", -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, cutoffIso, -1, Self.sqliteTransient)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return Int(sqlite3_column_int(stmt, 0))
        }
        return 0
    }

    private func sumPayloadBytesLocked(db: OpaquePointer, table: String) -> Int64 {
        guard Self.isAllowedIdentifier(table: table) else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COALESCE(SUM(LENGTH(payload)), 0) FROM \(table);", -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        if sqlite3_step(stmt) == SQLITE_ROW {
            return sqlite3_column_int64(stmt, 0)
        }
        return 0
    }

    private func kvPayloadBytesLocked(db: OpaquePointer, key: String) -> Int64 {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COALESCE(LENGTH(payload), 0) FROM kv_state WHERE key = ?;", -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, Self.sqliteTransient)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return sqlite3_column_int64(stmt, 0)
        }
        return 0
    }

    private func loadOrderedCoachThreadsLocked(db: OpaquePointer, decoder: JSONDecoder) -> [CoachChatThread] {
        var out: [CoachChatThread] = []
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT payload FROM coach_threads ORDER BY sort_order ASC;", -1, &stmt, nil) == SQLITE_OK, let stmt else { return out }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let blobPtr = sqlite3_column_blob(stmt, 0) else { continue }
            let len = Int(sqlite3_column_bytes(stmt, 0))
            let data = Data(bytes: blobPtr, count: len)
            if let decoded = try? decoder.decode(CoachChatThread.self, from: data) {
                out.append(decoded)
            }
        }
        return out
    }

    private func countRowsLocked(db: OpaquePointer, table: String) -> Int {
        guard Self.isAllowedIdentifier(table: table) else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM \(table);", -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        if sqlite3_step(stmt) == SQLITE_ROW {
            return Int(sqlite3_column_int(stmt, 0))
        }
        return 0
    }
}
