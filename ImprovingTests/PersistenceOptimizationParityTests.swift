import XCTest
import AppleWatchReader
import WhoopBLE
import WhoopProtocol
@testable import Improving

@MainActor
final class PersistenceOptimizationParityTests: XCTestCase {

    private func makeTempStoreURL(_ label: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_opt_tests_\(label)_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("store.json")
    }

    // MARK: - 1. Full SQLite Field Parity (Specifically Guards hideAiMessages, enabledExtraJournalHabitIds & Separated kv_state Domains)

    func testSQLitePersistedSnapshotFullFieldParityAndMirrorCoverage() {
        let url = makeTempStoreURL("parity")
        let store = ImprovingStore(persistenceURL: url, headlessBackground: true)

        // Mutate newer settings that previously risked omission in SQLiteCoreStatePayload
        store.setHideAiMessages(true)
        store.enabledExtraJournalHabitIds = ["magnesium_glycinate", "zone2_cardio", "cold_plunge"]

        // Populate all 4 separated kv_state collections
        store.strengthLogs = [
            StrengthLoggedSet(
                id: "set_parity_1",
                dateIso: "2026-12-20",
                exercise: "Press banca",
                reps: 8,
                weightKg: 82.5,
                primaryMuscles: [.pectorales],
                secondaryMuscles: [.triceps],
                completed: true,
                rpe: 8
            )
        ]
        store.labReports = [
            LabReportRecord(
                id: "lab_parity_1",
                dateIso: "2026-12-10",
                title: "Analítica completa",
                sourceLabel: "Laboratorio",
                summary: "Valores óptimos",
                biomarkers: [
                    LabBiomarkerItem(
                        id: "bio_1",
                        name: "Vitamina D",
                        value: 52.0,
                        unit: "ng/mL",
                        refMin: 30.0,
                        refMax: 80.0,
                        optimalMin: 40.0,
                        optimalMax: 60.0,
                        status: .optimal,
                        category: "Vitaminas"
                    )
                ]
            )
        ]
        store.savedFoodsLibrary = [
            SavedFoodLibraryItem(
                id: "food_parity_1",
                kind: .favorite,
                emoji: "🥣",
                title: "Yogur griego natural",
                kcal: 140,
                proteinG: 14,
                carbsG: 6,
                fatG: 7,
                qualityScore: 92
            )
        ]
        store.sectionCoachingCache["hoy_2026-12-23_b2_2026-12-23_sig"] = SectionCoachingCard(
            section: .hoy,
            emoji: "✨",
            headline: "Buen ritmo",
            body: "Tu recuperación permite entrenar normal.",
            slotKey: "2026-12-23_b2",
            generatedAtLabel: "08:00",
            nextUpdateLabel: "12:00",
            isLiveAI: true
        )
        store.weeklyAiInsightsCache["2026-12-17_2026-12-23_r1"] = WeeklyAiReviewInsight(
            weekKey: "2026-12-17_2026-12-23_r1",
            headline: "Semana sólida",
            takeaways: ["Buena consistencia de sueño"],
            generatedAtLabel: "10:00",
            modelUsed: "gemini",
            isLiveAI: true
        )
        store.coachMemories = [
            CoachMemoryRecord(
                content: "Entrena fuerza lunes, miércoles y viernes",
                category: .training,
                importance: .high,
                origin: .userManual,
                createdAtEpoch: 1_798_000_000,
                updatedAtEpoch: 1_798_000_000
            )
        ]
        store.persistState(immediate: true)

        // Reload into a completely fresh store reading strictly from SQLite
        let reloaded = ImprovingStore(persistenceURL: url, headlessBackground: true)
        XCTAssertTrue(reloaded.hideAiMessages, "hideAiMessages must survive SQLite round-trip")
        XCTAssertEqual(
            reloaded.enabledExtraJournalHabitIds,
            Set(["magnesium_glycinate", "zone2_cardio", "cold_plunge"]),
            "enabledExtraJournalHabitIds must survive SQLite round-trip"
        )
        XCTAssertEqual(reloaded.strengthLogs.count, 1)
        XCTAssertEqual(reloaded.strengthLogs.first?.exercise, "Press banca")
        XCTAssertEqual(reloaded.labReports.count, 1)
        XCTAssertEqual(reloaded.labReports.first?.title, "Analítica completa")
        XCTAssertEqual(reloaded.savedFoodsLibrary.count, 1)
        XCTAssertEqual(reloaded.savedFoodsLibrary.first?.title, "Yogur griego natural")
        XCTAssertEqual(reloaded.sectionCoachingCache.count, 1)
        XCTAssertEqual(reloaded.weeklyAiInsightsCache.count, 1)
        XCTAssertEqual(reloaded.coachMemories.count, 1)

        // Reflection guard: ensure every field in PersistedSnapshot is accounted for in either
        // SQLiteCoreStatePayload or dedicated per-day/thread SQLite tables!
        let snap = reloaded.buildPersistedSnapshot()
        let core = ImprovingSQLiteStore.extractCorePayload(from: snap, slimSeparatedDomains: true)
        let snapLabels = Set(Mirror(reflecting: snap).children.compactMap(\.label))
        let coreLabels = Set(Mirror(reflecting: core).children.compactMap(\.label))
        let dedicatedTableFields: Set<String> = [
            "realHistory",
            "whoopSensorCacheByDate",
            "watchRawByDate",
            "mealsByDate",
            "journalCheckins",
            "journalMoodByDate",
            "journalNotesByDate",
            "journalQuantitiesByDate",
            "journalEventTimesByDate",
            "napMinutesByDate",
            "hydrationGlassesByDate",
            "manualNutrientsByDate",
            "coachThreads"
        ]
        let unmapped = snapLabels.subtracting(coreLabels).subtracting(dedicatedTableFields)
        XCTAssertTrue(
            unmapped.isEmpty,
            "PersistedSnapshot contains fields missing from SQLite persistence: \(unmapped.sorted())"
        )
    }

    // MARK: - 2. Incremental CoW Dirty-Date Writes & Deletions

    func testIncrementalCoWDirtyDateWritesUpdatesAndDeletes() {
        let url = makeTempStoreURL("cow_dirty")
        let store = ImprovingStore(persistenceURL: url, headlessBackground: true)

        var hist: [String: RealBiometricDaySummary] = [:]
        for d in 1...10 {
            let iso = String(format: "2026-12-%02d", d)
            var day = RealBiometricDaySummary(dateIso: iso)
            day.stepsCount = d * 1000
            day.restingHrBpm = 52.0
            hist[iso] = day
        }
        store.realHistory = hist
        store.mealsByDate["2026-12-05"] = [
            NutritionMealItem(id: "m_5", title: "Pollo con arroz", timeLabel: "14:00", kcal: 620, proteinG: 48, carbsG: 65, fatG: 14, qualityScore: 90)
        ]
        store.journalCheckinsByDate["2026-12-05"] = ["caffeine": .yes]
        store.persistState(immediate: true)

        // Single-day update + single-day deletion + edit-revert sequence
        var day5 = store.realHistory["2026-12-05"]!
        day5.stepsCount = 12_345
        store.realHistory["2026-12-05"] = day5
        store.realHistory.removeValue(forKey: "2026-12-02")
        store.mealsByDate["2026-12-06"] = [
            NutritionMealItem(id: "m_6", title: "Salmón", timeLabel: "20:30", kcal: 540, proteinG: 42, carbsG: 18, fatG: 30, qualityScore: 94)
        ]
        store.journalCheckinsByDate["2026-12-05"] = ["caffeine": .no]
        store.persistState(immediate: true)

        let reloaded = ImprovingStore(persistenceURL: url, headlessBackground: true)
        XCTAssertEqual(reloaded.realHistory.count, 9)
        XCTAssertNil(reloaded.realHistory["2026-12-02"])
        XCTAssertEqual(reloaded.realHistory["2026-12-05"]?.stepsCount, 12_345)
        XCTAssertEqual(reloaded.realHistory["2026-12-10"]?.stepsCount, 10_000)
        XCTAssertEqual(reloaded.mealsByDate["2026-12-05"]?.first?.title, "Pollo con arroz")
        XCTAssertEqual(reloaded.mealsByDate["2026-12-06"]?.first?.title, "Salmón")
        XCTAssertEqual(reloaded.journalCheckinsByDate["2026-12-05"]?["caffeine"], .no)
    }

    // MARK: - 3. 2-Phase Cold-Launch Load (Recent Cutoff + Older Archive Bundle)

    func testSQLiteTwoPhaseLoadSplitsRecentAndOlderRowsLosslessly() {
        let url = makeTempStoreURL("two_phase")
        let store = ImprovingStore(persistenceURL: url, headlessBackground: true)

        var oldDay = RealBiometricDaySummary(dateIso: "2026-04-10")
        oldDay.stepsCount = 8_500
        var recentDay = RealBiometricDaySummary(dateIso: "2026-12-20")
        recentDay.stepsCount = 11_200
        store.realHistory = [
            "2026-04-10": oldDay,
            "2026-12-20": recentDay
        ]
        store.mealsByDate["2026-04-10"] = [
            NutritionMealItem(id: "old_m", title: "Avena antigua", timeLabel: "08:00", kcal: 410, proteinG: 20, carbsG: 55, fatG: 10, qualityScore: 88)
        ]
        store.journalNotesByDate["2026-04-10"] = "Nota histórica"
        store.persistState(immediate: true)

        let sqlite = ImprovingSQLiteStore(dbURL: ImprovingSQLiteStore.sqliteURL(for: url))
        let phase1 = sqlite.loadRecentSnapshot(cutoffIso: "2026-09-01")
        XCTAssertNotNil(phase1)
        XCTAssertEqual(phase1?.snapshot.realHistory.keys.sorted(), ["2026-12-20"])
        XCTAssertTrue(phase1?.snapshot.mealsByDate.isEmpty ?? false)
        XCTAssertGreaterThanOrEqual(phase1?.olderRowsCount ?? 0, 3)

        let phase2 = sqlite.loadOlderRows(beforeCutoffIso: "2026-09-01")
        XCTAssertEqual(phase2.biometricDays.keys.sorted(), ["2026-04-10"])
        XCTAssertEqual(phase2.biometricDays["2026-04-10"]?.stepsCount, 8_500)
        XCTAssertEqual(phase2.mealDays["2026-04-10"]?.first?.title, "Avena antigua")
        XCTAssertEqual(phase2.journalDays["2026-04-10"]?.note, "Nota histórica")
    }

    // MARK: - 4. TTL Pruning, Storage Breakdown & SQLite VACUUM Maintenance

    func testStorageMaintenancePrunesExpiredCachesPreservingRealHistory() async {
        let url = makeTempStoreURL("maintenance")
        let store = ImprovingStore(persistenceURL: url, headlessBackground: true)

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let oldDate = cal.date(byAdding: .day, value: -160, to: today)!
        let staleAiDate = cal.date(byAdding: .day, value: -60, to: today)!
        let recentDate = cal.date(byAdding: .day, value: -3, to: today)!

        let oldIso = AppFormatters.isoDayString(from: oldDate, calendar: cal)
        let staleAiIso = AppFormatters.isoDayString(from: staleAiDate, calendar: cal)
        let recentIso = AppFormatters.isoDayString(from: recentDate, calendar: cal)
        let todayIso = AppFormatters.isoDayString(from: today, calendar: cal)

        // Historical biometric summary (160 days old) MUST survive maintenance 100% untouched!
        var ancientSummary = RealBiometricDaySummary(dateIso: oldIso)
        ancientSummary.stepsCount = 9_400
        ancientSummary.restingHrBpm = 50.0
        store.realHistory[oldIso] = ancientSummary

        // Old raw Watch layer (> 120d) should be pruned; recent raw Watch layer (< 120d) should stay
        store.watchRawByDate[oldIso] = WatchRawDaySnapshot(
            dateIso: oldIso,
            capturedAtEpoch: oldDate.timeIntervalSince1970
        )
        store.watchRawByDate[recentIso] = WatchRawDaySnapshot(
            dateIso: recentIso,
            capturedAtEpoch: recentDate.timeIntervalSince1970
        )

        // Old AI section coaching cache (> 45d) should be pruned; today's should stay
        let staleAiKey = "hoy_\(staleAiIso)_b1_\(staleAiIso)_old"
        let freshAiKey = "hoy_\(todayIso)_b2_\(todayIso)_fresh"
        store.sectionCoachingCache[staleAiKey] = SectionCoachingCard(
            section: .hoy,
            emoji: "✨",
            headline: "Viejo",
            body: "Caducado",
            slotKey: "\(staleAiIso)_b1",
            generatedAtLabel: "04:00",
            nextUpdateLabel: "08:00",
            isLiveAI: true
        )
        store.sectionCoachingCache[freshAiKey] = SectionCoachingCard(
            section: .hoy,
            emoji: "✨",
            headline: "Fresco",
            body: "Vigente",
            slotKey: "\(todayIso)_b2",
            generatedAtLabel: "08:00",
            nextUpdateLabel: "12:00",
            isLiveAI: true
        )
        store.persistState(immediate: true)

        let report = await store.runStorageMaintenanceAndOptimization()
        XCTAssertTrue(report.vacuumSucceeded)
        XCTAssertEqual(report.prunedWatchRawDaysCount, 1)
        XCTAssertEqual(report.prunedAiCachesCount, 1)

        XCTAssertNotNil(store.realHistory[oldIso], "Historical biometric daily summary must NEVER be deleted by TTL maintenance")
        XCTAssertNil(store.watchRawByDate[oldIso])
        XCTAssertNotNil(store.watchRawByDate[recentIso])
        XCTAssertNil(store.sectionCoachingCache[staleAiKey])
        XCTAssertNotNil(store.sectionCoachingCache[freshAiKey])
        XCTAssertGreaterThan(store.storageBreakdown.sqliteTotalOnDiskBytes, 0)
    }

    // MARK: - 5. Settings Search Catalog Diacritic-Insensitive Resolution

    func testSettingsSearchCatalogFindsAllCoreDestinations() {
        XCTAssertTrue(SettingsSearchCatalog.search("vfc").contains { $0.route == .settingsPhysiology })
        XCTAssertTrue(SettingsSearchCatalog.search("ocultar").contains { $0.route == .settingsAI })
        XCTAssertTrue(SettingsSearchCatalog.search("icloud").contains { $0.route == .settingsDataStorage })
        XCTAssertTrue(SettingsSearchCatalog.search("sueno").contains { $0.route == .settingsNotifications })
        XCTAssertTrue(SettingsSearchCatalog.search("whoop").contains { $0.route == .settingsWhoop })
        XCTAssertTrue(SettingsSearchCatalog.search("helio").contains { $0.route == .settingsHelio })
        XCTAssertTrue(SettingsSearchCatalog.search("cache").contains { $0.route == .settingsDataStorage })
        XCTAssertTrue(SettingsSearchCatalog.search("calendario").contains { $0.route == .settingsIntegrations })
        XCTAssertTrue(SettingsSearchCatalog.search("oscuro").contains { $0.route == .settingsAppearance })
        XCTAssertTrue(SettingsSearchCatalog.search("").isEmpty)
    }
}
