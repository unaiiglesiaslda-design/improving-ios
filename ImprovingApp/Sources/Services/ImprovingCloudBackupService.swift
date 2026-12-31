import Foundation
import CryptoKit

// MARK: - AES-256-GCM Encrypted iCloud Sync & Conflict-Free Merge Service

enum CloudBackupTransportMode: Equatable, Sendable {
    case nativeICloudContainer
    case linkedICloudDriveFolder(String)
    case unconfigured

    var isConfigured: Bool {
        switch self {
        case .nativeICloudContainer, .linkedICloudDriveFolder: return true
        case .unconfigured: return false
        }
    }

    var badgeText: String {
        switch self {
        case .nativeICloudContainer: return "iCloud nativo cifrado"
        case .linkedICloudDriveFolder(let name): return "iCloud Drive · \(name)"
        case .unconfigured: return "Sin carpeta iCloud vinculada"
        }
    }
}

struct CloudSyncStatusSnapshot: Equatable, Sendable {
    var mode: CloudBackupTransportMode = .unconfigured
    var lastSyncedAt: Date? = nil
    var lastVaultSizeBytes: Int64 = 0
    var statusMessage: String = "Vincula tu carpeta de iCloud Drive para activar la copia automática cifrada AES-256."
    var isSyncing: Bool = false
}

enum ImprovingCloudBackupError: LocalizedError {
    case invalidEnvelopeHeader
    case decompressionFailed
    case cloudUnavailable
    case remoteVaultNotFound
    case missingVaultKey
    case keychainUnavailable(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidEnvelopeHeader:
            return "El archivo cifrado de iCloud no tiene una cabecera válida de Improving."
        case .decompressionFailed:
            return "No se pudo descomprimir la copia cifrada de iCloud."
        case .cloudUnavailable:
            return "No hay ningún destino de iCloud configurado todavía."
        case .remoteVaultNotFound:
            return "Todavía no existe ninguna copia cifrada en tu carpeta de iCloud."
        case .missingVaultKey:
            return "No se encontró todavía tu clave de cifrado en el Llavero de iCloud. Comprueba que Llavero de iCloud esté activo y espera unos segundos, o restaura desde una copia .improvingbak."
        case .keychainUnavailable(let status):
            return "El Llavero de iOS no está disponible temporalmente (código \(status)). Desbloquea el iPhone y reintenta para proteger tu copia cifrada."
        }
    }
}

/// End-to-end encrypted (`AES-256-GCM` + `LZFSE`) iCloud automatic backup & cross-device merge engine.
/// - Encryption key is stored in Apple iCloud Keychain (`kSecAttrSynchronizable = true`), requiring zero
///   extra provisioning entitlements while syncing securely across the user's own iPhones.
/// - Automatically prefers native iCloud ubiquity container when provisioned, or uses a user-selected
///   iCloud Drive folder bookmark (works out-of-the-box on TestFlight with zero signing changes).
enum ImprovingCloudBackupService {
    private static let vaultMagicV4 = Data("IMPV4ENC".utf8)
    private static let vaultMagicV5 = Data("IMPV5ENC".utf8)
    private static let vaultFileName = "Improving_CloudVault_v4.enc"
    private static let vaultKeyAccount = "improving_icloud_vault_aes256_v1"
    private static let folderBookmarkKey = "improving_icloud_folder_bookmark_v1"
    private static let folderNameKey = "improving_icloud_folder_name_v1"
    private static let lastSyncEpochKey = "improving_icloud_last_sync_epoch_v1"

    // MARK: - 1. AES-256-GCM (AEAD Header-Bound) + Bounded LZFSE Envelope Encryption (Pure & Testable)

    static func loadExistingVaultKey() -> SymmetricKey? {
        guard let raw = KeychainSecretStore.loadSynchronizableData(account: vaultKeyAccount),
              raw.count == 32 else {
            return nil
        }
        return SymmetricKey(data: raw)
    }

    static func loadOrCreateVaultKey() throws -> SymmetricKey {
        switch KeychainSecretStore.lookupSynchronizableData(account: vaultKeyAccount) {
        case .found(let raw):
            guard raw.count == 32 else {
                throw ImprovingCloudBackupError.missingVaultKey
            }
            return SymmetricKey(data: raw)
        case .error(let status):
            // NEVER generate a throwaway key on transient Keychain lock/error (would overwrite the real iCloud vault!)
            throw ImprovingCloudBackupError.keychainUnavailable(status)
        case .notFound:
            let fresh = SymmetricKey(size: .bits256)
            let raw = fresh.withUnsafeBytes { Data($0) }
            guard KeychainSecretStore.saveSynchronizableData(raw, account: vaultKeyAccount) else {
                throw ImprovingCloudBackupError.keychainUnavailable(errSecIO)
            }
            return fresh
        }
    }

    static func encryptSnapshot(_ snapshot: ImprovingStore.PersistedSnapshot, using key: SymmetricKey) throws -> Data {
        var sanitized = snapshot
        // Never leak user's Gemini API key or private calendar bearer URL into cloud vault files (stored in Keychain)
        sanitized.geminiApiKey = ""
        sanitized.googleCalendarIcsUrl = nil
        let jsonData = try JSONEncoder().encode(sanitized)
        let compressed = try (jsonData as NSData).compressed(using: .lzfse) as Data
        // Bind v5 magic header as AES-GCM Additional Authenticated Data (AEAD) so header tampering fails verification!
        let sealed = try AES.GCM.seal(compressed, using: key, authenticating: vaultMagicV5)
        guard let combined = sealed.combined else {
            throw ImprovingCloudBackupError.invalidEnvelopeHeader
        }
        var envelope = Data(capacity: vaultMagicV5.count + combined.count)
        envelope.append(vaultMagicV5)
        envelope.append(combined)
        return envelope
    }

    static func decryptSnapshot(from encryptedData: Data, using key: SymmetricKey) throws -> ImprovingStore.PersistedSnapshot {
        guard encryptedData.count <= AppSecurityGuard.maxCloudVaultRawBytes else {
            throw ImprovingCloudBackupError.decompressionFailed
        }
        let compressed: Data
        if encryptedData.count > vaultMagicV5.count + 28 && encryptedData.prefix(vaultMagicV5.count) == vaultMagicV5 {
            let payload = encryptedData.dropFirst(vaultMagicV5.count)
            let box = try AES.GCM.SealedBox(combined: payload)
            compressed = try AES.GCM.open(box, using: key, authenticating: vaultMagicV5)
        } else if encryptedData.count > vaultMagicV4.count + 28 && encryptedData.prefix(vaultMagicV4.count) == vaultMagicV4 {
            // 100% seamless backward-compatible decryption for existing v4 vaults
            let payload = encryptedData.dropFirst(vaultMagicV4.count)
            let box = try AES.GCM.SealedBox(combined: payload)
            compressed = try AES.GCM.open(box, using: key)
        } else {
            throw ImprovingCloudBackupError.invalidEnvelopeHeader
        }
        guard let jsonData = try? AppSecurityGuard.boundedDecompressLZFSE(
            compressed,
            maxOutputBytes: AppSecurityGuard.maxCloudVaultDecompressedBytes
        ) else {
            throw ImprovingCloudBackupError.decompressionFailed
        }
        return try JSONDecoder().decode(ImprovingStore.PersistedSnapshot.self, from: jsonData)
    }

    // MARK: - 2. Transport Detection & iCloud Drive Folder Bookmark

    static func currentTransportMode() -> CloudBackupTransportMode {
        if FileManager.default.url(forUbiquityContainerIdentifier: nil) != nil {
            return .nativeICloudContainer
        }
        if UserDefaults.standard.data(forKey: folderBookmarkKey) != nil {
            let name = UserDefaults.standard.string(forKey: folderNameKey) ?? "iCloud Drive"
            return .linkedICloudDriveFolder(name)
        }
        return .unconfigured
    }

    static func lastSyncedDate() -> Date? {
        let ep = UserDefaults.standard.double(forKey: lastSyncEpochKey)
        return ep > 1_600_000_000 ? Date(timeIntervalSince1970: ep) : nil
    }

    @discardableResult
    static func saveLinkedFolderBookmark(for folderURL: URL) -> Result<String, Error> {
        let accessed = folderURL.startAccessingSecurityScopedResource()
        defer { if accessed { folderURL.stopAccessingSecurityScopedResource() } }
        do {
            #if os(iOS)
            let bookmark = try folderURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            #else
            let bookmark = try folderURL.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            #endif
            let name = folderURL.lastPathComponent.isEmpty ? "iCloud Drive" : folderURL.lastPathComponent
            UserDefaults.standard.set(bookmark, forKey: folderBookmarkKey)
            UserDefaults.standard.set(name, forKey: folderNameKey)
            return .success(name)
        } catch {
            return .failure(error)
        }
    }

    static func clearLinkedFolderBookmark() {
        UserDefaults.standard.removeObject(forKey: folderBookmarkKey)
        UserDefaults.standard.removeObject(forKey: folderNameKey)
    }

    private static func resolveActiveVaultURL() -> (url: URL, stopScope: () -> Void)? {
        if let ubiquity = FileManager.default.url(forUbiquityContainerIdentifier: nil) {
            let docs = ubiquity.appendingPathComponent("Documents", isDirectory: true)
            try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
            return (docs.appendingPathComponent(vaultFileName), {})
        }
        guard let bookmarkData = UserDefaults.standard.data(forKey: folderBookmarkKey) else {
            return nil
        }
        var isStale = false
        guard let folderURL = try? URL(
            resolvingBookmarkData: bookmarkData,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return nil
        }
        let accessed = folderURL.startAccessingSecurityScopedResource()
        if isStale {
            _ = saveLinkedFolderBookmark(for: folderURL)
        }
        let vaultURL = folderURL.appendingPathComponent(vaultFileName)
        return (vaultURL, {
            if accessed { folderURL.stopAccessingSecurityScopedResource() }
        })
    }

    // MARK: - 3. Coordinated Upload & Download

    static func uploadEncryptedSnapshot(_ snapshot: ImprovingStore.PersistedSnapshot) -> Result<Int64, Error> {
        guard let resolved = resolveActiveVaultURL() else {
            return .failure(ImprovingCloudBackupError.cloudUnavailable)
        }
        defer { resolved.stopScope() }

        do {
            let key = try loadOrCreateVaultKey()
            let encrypted = try encryptSnapshot(snapshot, using: key)
            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordError: NSError?
            var writeError: Error?
            coordinator.coordinate(writingItemAt: resolved.url, options: .forReplacing, error: &coordError) { destURL in
                do {
                    try encrypted.write(to: destURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                } catch {
                    writeError = error
                }
            }
            if let err = coordError ?? writeError {
                return .failure(err)
            }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastSyncEpochKey)
            return .success(Int64(encrypted.count))
        } catch {
            return .failure(error)
        }
    }

    static func remoteVaultExistsOrIsUbiquitous() -> Bool {
        guard let resolved = resolveActiveVaultURL() else { return false }
        defer { resolved.stopScope() }
        if FileManager.default.fileExists(atPath: resolved.url.path) { return true }
        let evictedURL = resolved.url
            .deletingLastPathComponent()
            .appendingPathComponent(".\(vaultFileName).icloud")
        if FileManager.default.fileExists(atPath: evictedURL.path) { return true }
        return FileManager.default.isUbiquitousItem(at: resolved.url)
    }

    static func downloadEncryptedSnapshot() -> Result<ImprovingStore.PersistedSnapshot, Error> {
        guard let resolved = resolveActiveVaultURL() else {
            return .failure(ImprovingCloudBackupError.cloudUnavailable)
        }
        defer { resolved.stopScope() }

        let fileExistsLocally = FileManager.default.fileExists(atPath: resolved.url.path)
        let evictedURL = resolved.url
            .deletingLastPathComponent()
            .appendingPathComponent(".\(vaultFileName).icloud")
        let hasEvictedPlaceholder = FileManager.default.fileExists(atPath: evictedURL.path)
        let isUbiquitous = FileManager.default.isUbiquitousItem(at: resolved.url)
        guard fileExistsLocally || hasEvictedPlaceholder || isUbiquitous else {
            return .failure(ImprovingCloudBackupError.remoteVaultNotFound)
        }
        if !fileExistsLocally || hasEvictedPlaceholder || isUbiquitous {
            try? FileManager.default.startDownloadingUbiquitousItem(at: resolved.url)
        }

        do {
            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordError: NSError?
            var readData: Data?
            var readError: Error?
            coordinator.coordinate(readingItemAt: resolved.url, options: [], error: &coordError) { srcURL in
                do {
                    if let sz = AppSecurityGuard.fileSizeBytes(at: srcURL),
                       sz > Int64(AppSecurityGuard.maxCloudVaultRawBytes) {
                        readError = ImprovingCloudBackupError.decompressionFailed
                        return
                    }
                    readData = try Data(contentsOf: srcURL)
                } catch {
                    readError = error
                }
            }
            if let err = coordError ?? readError {
                return .failure(err)
            }
            guard let data = readData else {
                return .failure(ImprovingCloudBackupError.remoteVaultNotFound)
            }
            // Read-only key lookup on download: NEVER overwrite iCloud Keychain with a fresh random key
            // when the device hasn't finished syncing Keychain yet!
            guard let key = loadExistingVaultKey() else {
                return .failure(ImprovingCloudBackupError.missingVaultKey)
            }
            let snap = try decryptSnapshot(from: data, using: key)
            return .success(snap)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - 4. Non-Destructive Conflict-Free Snapshot Merge (Multi-Device Safe!)

    static func mergeSnapshots(
        local: ImprovingStore.PersistedSnapshot,
        remote: ImprovingStore.PersistedSnapshot,
        preferRemoteSettings: Bool = false
    ) -> ImprovingStore.PersistedSnapshot {
        var merged = local
        merged.hasImportedOrPairedRealData = local.hasImportedOrPairedRealData || remote.hasImportedOrPairedRealData

        // 1. Merge biometric days (keep richer day per dateIso + union workouts by id)
        var bio = local.realHistory
        for (iso, rDay) in remote.realHistory {
            if let lDay = bio[iso] {
                bio[iso] = mergeBiometricDay(local: lDay, remote: rDay)
            } else {
                bio[iso] = rDay
            }
        }
        merged.realHistory = bio

        // 2. Merge WHOOP 5-min sensor caches at bin granularity so disjoint bins from two devices are both preserved!
        var wCache = local.whoopSensorCacheByDate ?? [:]
        for (iso, rCache) in (remote.whoopSensorCacheByDate ?? [:]) {
            if var lCache = wCache[iso] {
                for (minKey, rBin) in rCache.binsByMinute {
                    if let lBin = lCache.binsByMinute[minKey] {
                        let rScore = rBin.hrSampleCount + rBin.rrBeatCount + (rBin.skinTempRawMedian != nil ? 1 : 0) + (rBin.rsaRespRpm != nil ? 1 : 0) + (rBin.meanSignalQuality != nil ? 1 : 0) + ((rBin.isHistoricalAuthoritative ?? false) ? 1000 : 0)
                        let lScore = lBin.hrSampleCount + lBin.rrBeatCount + (lBin.skinTempRawMedian != nil ? 1 : 0) + (lBin.rsaRespRpm != nil ? 1 : 0) + (lBin.meanSignalQuality != nil ? 1 : 0) + ((lBin.isHistoricalAuthoritative ?? false) ? 1000 : 0)
                        if rScore > lScore {
                            lCache.binsByMinute[minKey] = rBin
                        }
                    } else {
                        lCache.binsByMinute[minKey] = rBin
                    }
                }
                lCache.lastUpdatedEpoch = max(lCache.lastUpdatedEpoch, rCache.lastUpdatedEpoch)
                wCache[iso] = lCache
            } else {
                wCache[iso] = rCache
            }
        }
        merged.whoopSensorCacheByDate = wCache

        // 2b. Merge immutable WatchRaw snapshots non-regressively
        var watchRaw = local.watchRawByDate ?? [:]
        for (iso, rRaw) in (remote.watchRawByDate ?? [:]) {
            watchRaw[iso] = WatchRawDaySnapshot.mergeNonRegressively(existing: watchRaw[iso], incoming: rRaw)
        }
        merged.watchRawByDate = watchRaw.isEmpty ? nil : watchRaw

        // 3. Merge meals per day deduplicated by id
        var meals = local.mealsByDate
        for (iso, rMeals) in remote.mealsByDate {
            var cur = meals[iso] ?? []
            let existingIds = Set(cur.map(\.id))
            for m in rMeals where !existingIds.contains(m.id) {
                cur.append(m)
            }
            meals[iso] = cur
        }
        merged.mealsByDate = meals

        // 3b. Merge hydration & manual nutrients per date
        var hyd = local.hydrationGlassesByDate
        for (iso, g) in remote.hydrationGlassesByDate {
            hyd[iso] = max(hyd[iso] ?? 0, g)
        }
        merged.hydrationGlassesByDate = hyd

        var manNut = local.manualNutrientsByDate ?? [:]
        for (iso, rMap) in (remote.manualNutrientsByDate ?? [:]) {
            var cur = manNut[iso] ?? [:]
            for (k, v) in rMap where cur[k] == nil { cur[k] = v }
            manNut[iso] = cur
        }
        merged.manualNutrientsByDate = manNut.isEmpty ? nil : manNut

        // 4. Merge journal checkins, moods, notes, quantities, event times, custom/hidden habits & naps
        var jCheck = local.journalCheckins
        for (iso, rMap) in remote.journalCheckins {
            var cur = jCheck[iso] ?? [:]
            for (k, v) in rMap where cur[k] == nil { cur[k] = v }
            jCheck[iso] = cur
        }
        merged.journalCheckins = jCheck

        var jMood = local.journalMoodByDate
        for (iso, m) in remote.journalMoodByDate where jMood[iso] == nil { jMood[iso] = m }
        merged.journalMoodByDate = jMood

        var jNotes = local.journalNotesByDate ?? [:]
        for (iso, n) in (remote.journalNotesByDate ?? [:]) where (jNotes[iso]?.isEmpty ?? true) && !n.isEmpty {
            jNotes[iso] = n
        }
        merged.journalNotesByDate = jNotes

        var jQty = local.journalQuantitiesByDate ?? [:]
        for (iso, rMap) in (remote.journalQuantitiesByDate ?? [:]) {
            var cur = jQty[iso] ?? [:]
            for (k, v) in rMap where cur[k] == nil { cur[k] = v }
            jQty[iso] = cur
        }
        merged.journalQuantitiesByDate = jQty.isEmpty ? nil : jQty

        var jTimes = local.journalEventTimesByDate ?? [:]
        for (iso, rMap) in (remote.journalEventTimesByDate ?? [:]) {
            var cur = jTimes[iso] ?? [:]
            for (k, v) in rMap where (cur[k]?.isEmpty ?? true) { cur[k] = v }
            jTimes[iso] = cur
        }
        merged.journalEventTimesByDate = jTimes.isEmpty ? nil : jTimes

        merged.customJournalHabits = unionById(local.customJournalHabits ?? [], remote.customJournalHabits ?? [], id: \.id)
        let hiddenSet = Set(local.hiddenJournalHabitIds ?? []).union(remote.hiddenJournalHabitIds ?? [])
        merged.hiddenJournalHabitIds = hiddenSet.isEmpty ? nil : Array(hiddenSet).sorted()

        let deletedIds = Set(local.deletedWorkoutIds ?? []).union(remote.deletedWorkoutIds ?? [])
        merged.deletedWorkoutIds = deletedIds.isEmpty ? nil : Array(deletedIds).sorted()
        let mergedExclusions = unionById(local.deletedWorkoutExclusions ?? [], remote.deletedWorkoutExclusions ?? [], id: \.id)
        merged.deletedWorkoutExclusions = mergedExclusions.isEmpty ? nil : mergedExclusions
        if !deletedIds.isEmpty {
            for iso in merged.realHistory.keys {
                merged.realHistory[iso]?.workouts.removeAll { deletedIds.contains($0.id) }
            }
        }

        var naps = local.napMinutesByDate ?? [:]
        for (iso, m) in (remote.napMinutesByDate ?? [:]) {
            naps[iso] = max(naps[iso] ?? 0, m)
        }
        merged.napMinutesByDate = naps

        // 5. Merge strength logs, routines, lab reports, saved foods, recipes, biofeedback & memories deduplicated by id
        merged.strengthLogs = unionById(local.strengthLogs ?? [], remote.strengthLogs ?? [], id: \.id)
        merged.workoutRoutines = unionById(local.workoutRoutines ?? [], remote.workoutRoutines ?? [], id: \.id)
        merged.labReports = unionById(local.labReports ?? [], remote.labReports ?? [], id: \.id)
        merged.savedFoodsLibrary = unionById(local.savedFoodsLibrary ?? [], remote.savedFoodsLibrary ?? [], id: \.id)
        merged.nutritionRecipes = unionById(local.nutritionRecipes ?? [], remote.nutritionRecipes ?? [], id: \.id)
        merged.orthostaticTestHistory = unionById(local.orthostaticTestHistory ?? [], remote.orthostaticTestHistory ?? [], id: \.id)
        merged.archivedAiInsights = unionById(local.archivedAiInsights ?? [], remote.archivedAiInsights ?? [], id: \.id)
        if merged.personalVagalResonanceRpm == nil {
            merged.personalVagalResonanceRpm = remote.personalVagalResonanceRpm
        }
        // Merge Coach threads AND merge individual messages by id inside shared threads so neither device loses replies
        var mergedThreads: [CoachChatThread] = []
        var threadIdxById: [String: Int] = [:]
        for t in (local.coachThreads ?? []) {
            threadIdxById[t.id] = mergedThreads.count
            mergedThreads.append(t)
        }
        for rt in (remote.coachThreads ?? []) {
            if let idx = threadIdxById[rt.id] {
                var lt = mergedThreads[idx]
                lt.messages = unionById(lt.messages, rt.messages, id: \.id)
                if lt.title.isEmpty && !rt.title.isEmpty { lt.title = rt.title }
                if rt.dateIso > lt.dateIso { lt.dateIso = rt.dateIso }
                if !rt.updatedAtLabel.isEmpty && rt.messages.count > mergedThreads[idx].messages.count {
                    lt.updatedAtLabel = rt.updatedAtLabel
                }
                mergedThreads[idx] = lt
            } else {
                threadIdxById[rt.id] = mergedThreads.count
                mergedThreads.append(rt)
            }
        }
        merged.coachThreads = Array(mergedThreads.prefix(30))

        var memSet = Set(local.coachMemoryNotes ?? [])
        var mems = local.coachMemoryNotes ?? []
        for note in (remote.coachMemoryNotes ?? []) where !memSet.contains(note) {
            memSet.insert(note)
            mems.append(note)
        }
        merged.coachMemoryNotes = mems

        // 5b. Merge structured Coach Conscious Memories by id (newest `updatedAtEpoch` wins, preserving archives/pins)
        var memById: [String: CoachMemoryRecord] = [:]
        for m in (local.coachMemories ?? []) { memById[m.id] = m }
        for r in (remote.coachMemories ?? []) {
            if let existing = memById[r.id] {
                if r.updatedAtEpoch > existing.updatedAtEpoch {
                    memById[r.id] = r
                }
            } else {
                memById[r.id] = r
            }
        }
        if !memById.isEmpty {
            merged.coachMemories = memById.values.sorted { $0.updatedAtEpoch > $1.updatedAtEpoch }
            merged.coachMemoryNotes = merged.coachMemories!.filter { !$0.isArchived && !$0.isExpired() }.map(\.content)
        }

        // 5c. Merge Coach Episodic Summaries by thread id
        var epById: [String: CoachEpisodeSummary] = [:]
        for e in (local.coachEpisodes ?? []) { epById[e.id] = e }
        for r in (remote.coachEpisodes ?? []) {
            if let existing = epById[r.id] {
                if r.updatedAtEpoch > existing.updatedAtEpoch { epById[r.id] = r }
            } else {
                epById[r.id] = r
            }
        }
        if !epById.isEmpty {
            merged.coachEpisodes = Array(epById.values.sorted { $0.updatedAtEpoch > $1.updatedAtEpoch }.prefix(12))
        }

        // Inherit remote profile & user preferences cleanly on new-device restores or when local settings are empty/default
        let localLooksFresh = preferRemoteSettings
            || !local.userProfile.onboardingCompleted
            || (local.realHistory.isEmpty && local.mealsByDate.isEmpty && local.userProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        if localLooksFresh && remote.userProfile.onboardingCompleted {
            merged.userProfile = remote.userProfile
        } else if merged.userProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !remote.userProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            merged.userProfile = remote.userProfile
        }

        if merged.customNutritionGoals == nil { merged.customNutritionGoals = remote.customNutritionGoals }
        if merged.activeGoalEventPlan == nil { merged.activeGoalEventPlan = remote.activeGoalEventPlan }
        if (merged.weatherCityName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
           let rCity = remote.weatherCityName, !rCity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            merged.weatherCityName = rCity
        }
        if (merged.googleCalendarIcsUrl?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
           let rIcs = remote.googleCalendarIcsUrl, !rIcs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            merged.googleCalendarIcsUrl = rIcs
        }

        if localLooksFresh {
            if let rGoals = remote.customNutritionGoals { merged.customNutritionGoals = rGoals }
            if let rCycle = remote.cycleTrackingSettings { merged.cycleTrackingSettings = rCycle }
            if let rPlan = remote.activeGoalEventPlan { merged.activeGoalEventPlan = rPlan }
            if let rGlobal = remote.globalGoalMode { merged.globalGoalMode = rGlobal }
            if let rDeload = remote.autoDeloadModeActive { merged.autoDeloadModeActive = rDeload }
            if let rDyn = remote.dynamicStrainNutritionEnabled { merged.dynamicStrainNutritionEnabled = rDyn }
            if let rNotif = remote.notificationSettings { merged.notificationSettings = rNotif }
            merged.smartAlarmEnabled = remote.smartAlarmEnabled
            merged.wakeOffsetMinutes = remote.wakeOffsetMinutes
            merged.sleepGoalPct = remote.sleepGoalPct
            if let rLayout = remote.homeLayout { merged.homeLayout = rLayout }
            if !remote.visibleTabs.isEmpty { merged.visibleTabs = remote.visibleTabs }
            if let rHrv = remote.hrvCalculationMethod { merged.hrvCalculationMethod = rHrv }
            if let rMindful = remote.useMindfulMorningHrv { merged.useMindfulMorningHrv = rMindful }
            if let rFusion = remote.dualSensorFusionMode { merged.dualSensorFusionMode = rFusion }
            if let rAutoSw = remote.autoSensorModeSwitchingEnabled { merged.autoSensorModeSwitchingEnabled = rAutoSw }
            if let rTone = remote.coachPersonalityTone { merged.coachPersonalityTone = rTone }
            if let rDetail = remote.coachDetailLevel { merged.coachDetailLevel = rDetail }
            if let rEngine = remote.coachAIEngine { merged.coachAIEngine = rEngine }
            if let rHideAi = remote.hideAiMessages { merged.hideAiMessages = rHideAi }
            if let rExtraH = remote.enabledExtraJournalHabitIds { merged.enabledExtraJournalHabitIds = rExtraH }
            if let rVoice = remote.voiceReadoutAutoEnabled { merged.voiceReadoutAutoEnabled = rVoice }
            if let rCalEn = remote.calendarSyncEnabled { merged.calendarSyncEnabled = rCalEn }
            if let rCalPriv = remote.calendarPrivacyMode { merged.calendarPrivacyMode = rCalPriv }
            if let rCalIds = remote.selectedCalendarIds { merged.selectedCalendarIds = rCalIds }
            if let rCalWrites = remote.calendarAllowCoachWrites { merged.calendarAllowCoachWrites = rCalWrites }
            if let rCalEmpty = remote.calendarSelectionExplicitlyEmpty { merged.calendarSelectionExplicitlyEmpty = rCalEmpty }
            if let rModel = remote.preferredWhoopModelRaw { merged.preferredWhoopModelRaw = rModel }
            if let rWhoopBr = remote.whoopBroadcastHrEnabled { merged.whoopBroadcastHrEnabled = rWhoopBr }
            if let rWhoopAl = remote.whoopFirmwareAlarmSyncEnabled { merged.whoopFirmwareAlarmSyncEnabled = rWhoopAl }
            if let rWhoopHp = remote.whoopWorkoutHapticsEnabled { merged.whoopWorkoutHapticsEnabled = rWhoopHp }
            if let rDlmo = remote.whoopCircadianDlmoHapticEnabled { merged.whoopCircadianDlmoHapticEnabled = rDlmo }
            if let rPlace = remote.whoopWearPlacementMode { merged.whoopWearPlacementMode = rPlace }
            merged.isDarkMode = remote.isDarkMode
        }
        return merged
    }

    private static func unionById<T>(_ primary: [T], _ secondary: [T], id: KeyPath<T, String>) -> [T] {
        var out = primary
        var seen = Set(primary.map { $0[keyPath: id] })
        for item in secondary {
            let key = item[keyPath: id]
            if !seen.contains(key) {
                seen.insert(key)
                out.append(item)
            }
        }
        return out
    }

    private static func mergeBiometricDay(local: RealBiometricDaySummary, remote: RealBiometricDaySummary) -> RealBiometricDaySummary {
        var out = local
        if out.liveHrBpm == nil { out.liveHrBpm = remote.liveHrBpm }
        if out.hrvMs == nil { out.hrvMs = remote.hrvMs }
        if out.hrvMethodLabel == nil { out.hrvMethodLabel = remote.hrvMethodLabel }
        if out.restingHrBpm == nil { out.restingHrBpm = remote.restingHrBpm }
        if out.respRateRpm == nil { out.respRateRpm = remote.respRateRpm }
        if out.spo2Percent == nil { out.spo2Percent = remote.spo2Percent }
        if out.wristTempAbsoluteC == nil { out.wristTempAbsoluteC = remote.wristTempAbsoluteC }
        if out.wristTempDeltaC == nil { out.wristTempDeltaC = remote.wristTempDeltaC }
        if out.asleepMinutes == nil { out.asleepMinutes = remote.asleepMinutes }
        if out.inBedMinutes == nil { out.inBedMinutes = remote.inBedMinutes }
        if out.deepMinutes == nil { out.deepMinutes = remote.deepMinutes }
        if out.remMinutes == nil { out.remMinutes = remote.remMinutes }
        if out.coreMinutes == nil { out.coreMinutes = remote.coreMinutes }
        if out.awakeMinutes == nil { out.awakeMinutes = remote.awakeMinutes }
        if out.sleepPct == nil { out.sleepPct = remote.sleepPct }
        if out.sleepPerformancePct == nil { out.sleepPerformancePct = remote.sleepPerformancePct }
        if out.sleepNeedMinutes == nil { out.sleepNeedMinutes = remote.sleepNeedMinutes }
        if out.sleepDebtMinutes == nil { out.sleepDebtMinutes = remote.sleepDebtMinutes }
        if out.sleepSession == nil { out.sleepSession = remote.sleepSession }
        if out.recoveryPct == nil { out.recoveryPct = remote.recoveryPct }
        if out.strainPct == nil { out.strainPct = remote.strainPct }
        if out.strain21 == nil { out.strain21 = remote.strain21 }
        if out.stressScore == nil { out.stressScore = remote.stressScore }
        if out.energyBankPercent == nil { out.energyBankPercent = remote.energyBankPercent }
        if out.daylightMinutes == nil { out.daylightMinutes = remote.daylightMinutes }
        if out.sleepNoiseOver50Db == nil { out.sleepNoiseOver50Db = remote.sleepNoiseOver50Db }
        if out.vo2MaxMlKgMin == nil { out.vo2MaxMlKgMin = remote.vo2MaxMlKgMin }
        if out.hrRecoveryBpm == nil { out.hrRecoveryBpm = remote.hrRecoveryBpm }
        if out.glucoseMgDl == nil { out.glucoseMgDl = remote.glucoseMgDl }
        if out.bodyWeightKg == nil { out.bodyWeightKg = remote.bodyWeightKg }
        if out.bodyFatPct == nil { out.bodyFatPct = remote.bodyFatPct }
        if out.leanMassKg == nil { out.leanMassKg = remote.leanMassKg }
        if out.systolicBp == nil { out.systolicBp = remote.systolicBp }
        if out.diastolicBp == nil { out.diastolicBp = remote.diastolicBp }
        if let rBasal = remote.basalKcal {
            out.basalKcal = max(out.basalKcal ?? 0, rBasal)
        }
        if let rSteps = remote.stepsCount {
            out.stepsCount = max(out.stepsCount ?? 0, rSteps)
        }
        if let rKcal = remote.activeKcal {
            out.activeKcal = max(out.activeKcal ?? 0, rKcal)
        }
        if out.distanceKm == nil, let rDist = remote.distanceKm { out.distanceKm = rDist }
        if out.elevationM == nil, let rElev = remote.elevationM { out.elevationM = rElev }
        if out.avgPowerW == nil, let rPow = remote.avgPowerW { out.avgPowerW = rPow }
        if out.avgCadenceRpm == nil, let rCad = remote.avgCadenceRpm { out.avgCadenceRpm = rCad }
        if out.hrZoneMinutes.isEmpty && !remote.hrZoneMinutes.isEmpty { out.hrZoneMinutes = remote.hrZoneMinutes }
        if out.hrZone0Minutes == nil { out.hrZone0Minutes = remote.hrZone0Minutes }
        if out.strengthMinutes == 0 && remote.strengthMinutes > 0 { out.strengthMinutes = remote.strengthMinutes }
        if out.stressSeries24h.count < remote.stressSeries24h.count { out.stressSeries24h = remote.stressSeries24h }
        if out.energySeries24h.count < remote.energySeries24h.count { out.energySeries24h = remote.energySeries24h }
        if out.stressSamples5m.count < remote.stressSamples5m.count { out.stressSamples5m = remote.stressSamples5m }
        if out.energySamples5m.count < remote.energySamples5m.count { out.energySamples5m = remote.energySamples5m }
        if out.sleepSourceLabel == nil { out.sleepSourceLabel = remote.sleepSourceLabel }
        if out.stressSourceLabel == nil { out.stressSourceLabel = remote.stressSourceLabel }
        if out.hrvSourceDeviceLabel == nil { out.hrvSourceDeviceLabel = remote.hrvSourceDeviceLabel }
        if out.dualSensorFusionLabel == nil { out.dualSensorFusionLabel = remote.dualSensorFusionLabel }
        if out.fusionProvenance == nil { out.fusionProvenance = remote.fusionProvenance }
        out.workouts = unionById(out.workouts, remote.workouts, id: \.id)
        // Merge automatic/manual nap sessions honoring explicit user `.dismissed` and `.confirmed` states
        let localNaps = out.napSessions ?? []
        let remoteNaps = remote.napSessions ?? []
        if !localNaps.isEmpty || !remoteNaps.isEmpty {
            var napById: [String: NapSessionRecord] = Dictionary(uniqueKeysWithValues: localNaps.map { ($0.id, $0) })
            for rn in remoteNaps {
                if let ln = napById[rn.id] {
                    // Explicit user decision (dismissed or confirmed) always takes precedence over pendingConfirmation
                    if ln.status == .pendingConfirmation && rn.status != .pendingConfirmation {
                        napById[rn.id] = rn
                    }
                } else {
                    napById[rn.id] = rn
                }
            }
            let mergedNaps = napById.values.sorted { $0.startEpochSec < $1.startEpochSec }
            out.napSessions = mergedNaps
            let confirmed = mergedNaps.filter { $0.status == .confirmed }
            out.detectedNapMinutes = confirmed.isEmpty ? nil : confirmed.reduce(0) { $0 + $1.durationMinutes }
            out.detectedNapSpans = confirmed.isEmpty ? nil : confirmed.map {
                SleepStageBlock(id: "nap_\($0.id)", stage: .core, startEpochSec: $0.startEpochSec, endEpochSec: $0.endEpochSec)
            }
        }
        return out
    }
}
