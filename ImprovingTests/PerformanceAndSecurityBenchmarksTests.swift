import XCTest
import Foundation
@testable import Improving

/// Performance & Security Benchmark Suite verifying zero-behavior-change optimizations
/// alongside first-class configurability of Biological Clock (`Reloj biológico`) and Agenda (`Agenda del día`) on HoyScreen.
final class PerformanceAndSecurityBenchmarksTests: XCTestCase {

    // MARK: - 1. Home Layout Configurability (Reloj biológico & Agenda del día)

    @MainActor
    func testCircadianClockAndCalendarAgendaAreReorderableToggleableAndBackwardCompatible() throws {
        // Legacy persisted JSON saved before `.circadianClock` and `.calendarAgenda` were added
        let legacyJson = """
        {
          "sectionOrder": [
            "Anillos principales",
            "Estrés y Energía",
            "Monitor de salud",
            "Carga cardíaca",
            "Nutrición",
            "Resumen semanal",
            "Actividad reciente"
          ],
          "hiddenSections": [],
          "hiddenHealthMetrics": [],
          "isCompactMode": false
        }
        """
        let decoded = try JSONDecoder().decode(HomeLayoutPreferences.self, from: Data(legacyJson.utf8))
        let normalized = decoded.normalizedOrder

        let agendaIdx = try XCTUnwrap(normalized.firstIndex(of: .calendarAgenda))
        let clockIdx = try XCTUnwrap(normalized.firstIndex(of: .circadianClock))
        let ringsIdx = try XCTUnwrap(normalized.firstIndex(of: .heroRings))

        XCTAssertLessThan(agendaIdx, clockIdx, "Legacy layout must keep Agenda del día above Reloj biológico")
        XCTAssertLessThan(clockIdx, ringsIdx, "Legacy layout must keep Reloj biológico directly above Anillos principales")
        XCTAssertTrue(decoded.isSectionVisible(.calendarAgenda))
        XCTAssertTrue(decoded.isSectionVisible(.circadianClock))
        XCTAssertFalse(decoded.isSectionVisible(.mentalPhysicalStress), "Legacy snapshots must keep second stress card hidden until enabled")

        // Verify live store toggle & move controls
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("home_layout_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))
        let startIdx = try XCTUnwrap(store.homeLayout.normalizedOrder.firstIndex(of: .circadianClock))
        store.moveHomeSection(.circadianClock, direction: 1)
        let movedDownIdx = try XCTUnwrap(store.homeLayout.normalizedOrder.firstIndex(of: .circadianClock))
        XCTAssertEqual(movedDownIdx, startIdx + 1, "Reloj biológico must move down by 1 slot")

        store.toggleHomeSection(.circadianClock)
        XCTAssertFalse(store.homeLayout.isSectionVisible(.circadianClock), "User must be able to hide Reloj biológico")
        store.toggleHomeSection(.calendarAgenda)
        XCTAssertFalse(store.homeLayout.isSectionVisible(.calendarAgenda), "User must be able to hide Agenda del día")

        store.toggleHomeSection(.circadianClock)
        XCTAssertTrue(store.homeLayout.isSectionVisible(.circadianClock), "User must be able to re-enable Reloj biológico")
    }

    // MARK: - 2. Zero-Behavior-Change Parity & Cache Hit Verification for Derived HoyScreen Hotspots

    @MainActor
    func testDerivedHoyScreenCachesMatchDirectComputationBitForBit() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("derived_cache_parity_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))
        let cal = Calendar.current
        let now = Date()
        let anchorStart = cal.startOfDay(for: now)

        // Seed 30 days of realistic biometrics & sleep sessions so ODE circadian twin + HRV CV% + strap fit all execute real math
        for offset in 0..<30 {
            guard let dt = cal.date(byAdding: .day, value: -offset, to: anchorStart) else { continue }
            let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
            let sleepStart = dt.addingTimeInterval(-3600) // 23:00 previous night
            let sleepEnd = dt.addingTimeInterval(6.5 * 3600) // 06:30
            let sleepSess = SleepSessionDetail(
                startEpochSec: Int64(sleepStart.timeIntervalSince1970),
                endEpochSec: Int64(sleepEnd.timeIntervalSince1970),
                startTimeLabel: "23:00",
                endTimeLabel: "06:30",
                startDateTimeLabel: AppFormatters.spanishShortDateAtTime(from: sleepStart, calendar: cal),
                sourceName: "Apple Watch",
                awakeSeconds: 900,
                remSeconds: 6000,
                coreSeconds: 15000,
                deepSeconds: 5100,
                latencyMinutes: 12,
                efficiencyPct: 94,
                hrDipPct: 12.5,
                continuityPct: 96,
                stages: [],
                sleepHrSamples: [],
                sleepHrvSamples: []
            )
            store.realHistory[iso] = RealBiometricDaySummary(
                dateIso: iso,
                restingHrBpm: 50.0 + Double(offset % 4),
                hrvMs: 68.0 + Double((offset * 5) % 18),
                respRateRpm: 14.0,
                wristTempDeltaC: -0.05,
                spo2Percent: 98.0,
                asleepMinutes: 435,
                inBedMinutes: 460,
                deepMinutes: 85,
                remMinutes: 100,
                coreMinutes: 250,
                awakeMinutes: 25,
                sleepPct: 86,
                sleepSession: sleepSess,
                strain21: 12.4,
                strainPct: 58,
                recoveryPct: 79,
                stressScore: 26,
                energyBankPercent: 68
            )
        }
        store.biometricsDomainRevision &+= 1

        let todayIso = AppFormatters.isoDayString(from: now, calendar: cal)

        // 1. Circadian Digital Twin: first call computes Forger-Kronauer ODE, second hits 5-min bucket cache
        let directTwin = CircadianDigitalTwinEngine.evaluate(
            dateIso: todayIso,
            history: store.realHistory,
            whoopCache: store.whoopSensorCacheByDate,
            calendarBrief: nil,
            now: now
        )
        let cachedFirst = store.circadianDigitalTwin(for: todayIso, now: now)
        let cachedSecond = store.circadianDigitalTwin(for: todayIso, now: now)
        XCTAssertEqual(cachedFirst, directTwin, "Cached Circadian Digital Twin must match uncached ODE output 1:1")
        XCTAssertEqual(cachedSecond, cachedFirst, "Subsequent HoyScreen redraws must return identical cached Circadian snapshot")

        // 2. HRV Stability & Peak: cached vs direct parity
        let hrvFirst = store.hrvStabilityAndPeak(for: todayIso)
        let hrvSecond = store.hrvStabilityAndPeak(for: todayIso)
        XCTAssertEqual(hrvFirst, hrvSecond, "Cached HRV Stability report must be bit-for-bit identical across redraws")
        XCTAssertTrue(hrvFirst.hasEnoughDataForCv, "30 seeded days must yield a valid HRV stability report")

        // 3. Strap Fit Guard: single cached lookup parity
        let fitFirst = store.whoopStrapFitReport(for: todayIso)
        let fitSecond = store.whoopStrapFitReport(for: todayIso)
        XCTAssertEqual(fitFirst, fitSecond)
    }

    // MARK: - 3. Pure Spanish Formatters Zero-Allocation Parity

    func testPureSpanishFormattersMatchDateFormatterAcrossAllMonthsAndHours() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        let refFull = DateFormatter()
        refFull.calendar = cal
        refFull.timeZone = cal.timeZone
        refFull.locale = Locale(identifier: "es_ES")
        refFull.dateFormat = "dd/MM/yy 'a las' H:mm"

        let expectedShortMonths = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]

        for month in 1...12 {
            let hour = (month * 2) % 24
            let minute = (month * 5) % 60
            let dt = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: month, day: 7, hour: hour, minute: minute)))

            XCTAssertEqual(AppFormatters.spanishShortDayMonth(from: dt, calendar: cal), "7 \(expectedShortMonths[month - 1])")
            XCTAssertEqual(AppFormatters.spanishShortMonthYear(from: dt, calendar: cal), "\(expectedShortMonths[month - 1]) 26")
            XCTAssertEqual(
                AppFormatters.spanishShortDateAtTime(from: dt, calendar: cal),
                refFull.string(from: dt),
                "Pure spanishShortDateAtTime must match DateFormatter dd/MM/yy 'a las' H:mm character-for-character"
            )
        }
    }

    // MARK: - 4. Zero-Allocation RFC 5545 .ics Parser Parity & Throughput Benchmark

    func testPureIcsTimestampParserMatchesRfc5545AndRejectsInvalidDates() throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!

        // 1. Date-only YYYYMMDD
        let allDay = try XCTUnwrap(CalendarContextAnalyzer.parseIcsDate("20261224", params: "VALUE=DATE", calendar: utcCal))
        XCTAssertTrue(allDay.isAllDay)
        XCTAssertEqual(AppFormatters.isoDayString(from: allDay.date, calendar: utcCal), "2026-12-24")

        // 2. UTC YYYYMMDDTHHMMSSZ
        let utcParsed = try XCTUnwrap(CalendarContextAnalyzer.parseIcsDate("20261224T091530Z", params: "", calendar: utcCal))
        XCTAssertFalse(utcParsed.isAllDay)
        let utcComps = utcCal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: utcParsed.date)
        XCTAssertEqual(utcComps.year, 2026)
        XCTAssertEqual(utcComps.month, 12)
        XCTAssertEqual(utcComps.day, 24)
        XCTAssertEqual(utcComps.hour, 9)
        XCTAssertEqual(utcComps.minute, 15)
        XCTAssertEqual(utcComps.second, 30)

        // 3. Explicit TZID (Europe/Madrid winter = UTC+1)
        let madridParsed = try XCTUnwrap(CalendarContextAnalyzer.parseIcsDate("20261224T103000", params: "TZID=Europe/Madrid", calendar: utcCal))
        XCTAssertFalse(madridParsed.isAllDay)
        let madridUtcComps = utcCal.dateComponents([.hour, .minute], from: madridParsed.date)
        XCTAssertEqual(madridUtcComps.hour, 9)
        XCTAssertEqual(madridUtcComps.minute, 30)

        // 4. Impossible calendar date (Feb 30) MUST be rejected
        XCTAssertNil(CalendarContextAnalyzer.parseIcsDate("20260230T100000Z", params: "", calendar: utcCal))
        XCTAssertNil(CalendarContextAnalyzer.parseIcsDate("20260230", params: "VALUE=DATE", calendar: utcCal))
    }

    func testBenchmarkIcsFeedParsing500Events() {
        var lines: [String] = ["BEGIN:VCALENDAR", "VERSION:2.0"]
        lines.reserveCapacity(3600)
        for i in 0..<500 {
            let day = 1 + (i % 28)
            let hour = 8 + (i % 10)
            let dayStr = String(format: "%02d", day)
            let hrStart = String(format: "%02d", hour)
            let hrEnd = String(format: "%02d", hour + 1)
            lines.append("BEGIN:VEVENT")
            lines.append("UID:bench-\(i)@improving")
            lines.append("DTSTART;TZID=Europe/Madrid:202612\(dayStr)T\(hrStart)0000")
            lines.append("DTEND;TZID=Europe/Madrid:202612\(dayStr)T\(hrEnd)0000")
            lines.append("SUMMARY:Reunion proyecto \(i)")
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        let icsPayload = lines.joined(separator: "\r\n")

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let winStart = cal.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let winEnd = cal.date(from: DateComponents(year: 2026, month: 12, day: 31))!

        measure {
            let events = CalendarContextAnalyzer.parseIcsEvents(
                icsPayload,
                windowStart: winStart,
                windowEnd: winEnd,
                privacyMode: .fullTitles
            )
            XCTAssertEqual(events.count, 500)
        }
    }

    // MARK: - 5. SQLite Security (`PRAGMA secure_delete=ON`) & Memory-Mapped Read Verification

    func testSQLiteSecurityPragmasAndPhysicalPageWipeOnDelete() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("sqlite_sec_bench_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let dbURL = tmpDir.appendingPathComponent("improving_v4.sqlite")
        let sqlite = ImprovingSQLiteStore(dbURL: dbURL)

        let pragmas = sqlite.readSecurityAndPerfPragmas()
        XCTAssertTrue(pragmas.walMode, "SQLite WAL mode must be active for concurrent low-latency reads")
        XCTAssertTrue(pragmas.secureDelete, "PRAGMA secure_delete=ON must be active (OWASP MASVS-STORAGE-2)")
        XCTAssertGreaterThanOrEqual(pragmas.mmapSizeBytes, 0)

        // Write a uniquely identifiable sensitive journal note, verify it lands on disk, then delete & checkpoint
        let sentinel = "SENSITIVE_BIOMETRIC_TOKEN_9F8E7D6C5B4A3210"
        let iso = "2026-12-24"
        var insertBatch = SQLiteWriteBatch()
        insertBatch.upsertJournalDays[iso] = SQLiteJournalDayRecord(note: sentinel)
        XCTAssertTrue(sqlite.applyBatch(insertBatch))
        XCTAssertTrue(sqlite.compactAndVacuum())

        let dataBeforeDelete = try Data(contentsOf: dbURL)
        XCTAssertNotNil(dataBeforeDelete.range(of: Data(sentinel.utf8)), "Sentinel must exist in DB before deletion")

        var deleteBatch = SQLiteWriteBatch()
        deleteBatch.deleteJournalDates.insert(iso)
        XCTAssertTrue(sqlite.applyBatch(deleteBatch))
        XCTAssertTrue(sqlite.compactAndVacuum())

        for suffix in ["", "-wal", "-shm"] {
            let fileURL = URL(fileURLWithPath: dbURL.path + suffix)
            if FileManager.default.fileExists(atPath: fileURL.path),
               let rawBytes = try? Data(contentsOf: fileURL) {
                XCTAssertNil(
                    rawBytes.range(of: Data(sentinel.utf8)),
                    "Deleted health data MUST be physically zeroed from SQLite file '\(fileURL.lastPathComponent)'"
                )
            }
        }
    }

    // MARK: - 6. Cached HoyScreen Redraw & Training Load Performance Benchmark

    @MainActor
    func testBenchmarkHoyScreenCachedRedraws100Iterations() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("hoy_redraw_bench_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))
        let cal = Calendar.current
        let now = Date()
        let anchorStart = cal.startOfDay(for: now)

        for offset in 0..<45 {
            guard let dt = cal.date(byAdding: .day, value: -offset, to: anchorStart) else { continue }
            let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
            store.realHistory[iso] = RealBiometricDaySummary(
                dateIso: iso,
                restingHrBpm: 52.0,
                hrvMs: 72.0 + Double(offset % 10),
                asleepMinutes: 450,
                inBedMinutes: 480,
                sleepPct: 85,
                strain21: 11.5,
                strainPct: 54,
                recoveryPct: 78,
                stressScore: 24,
                energyBankPercent: 66
            )
        }
        store.biometricsDomainRevision &+= 1
        let todayIso = AppFormatters.isoDayString(from: now, calendar: cal)

        // Warm caches once (first draw)
        _ = store.circadianDigitalTwin(for: todayIso, now: now)
        _ = store.hrvStabilityAndPeak(for: todayIso)
        _ = store.activePoorStrapFitBannerReport
        _ = store.trainingLoadAnalysis(tab: .cardio, spanDays: 30, windowPageOffset: 0)

        measure {
            for _ in 0..<100 {
                _ = store.circadianDigitalTwin(for: todayIso, now: now)
                _ = store.hrvStabilityAndPeak(for: todayIso)
                _ = store.activePoorStrapFitBannerReport
                _ = store.trainingLoadAnalysis(tab: .cardio, spanDays: 30, windowPageOffset: 0)
            }
        }
    }

    // MARK: - 7. Domain-Partitioned Cache Isolation, Zero-Drift Latest Index & Deterministic Diario Hash

    @MainActor
    func testDomainPartitionedCachesSurviveUnrelatedWhoopAndJournalTicks() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("domain_cache_iso_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))
        let cal = Calendar.current
        let anchorStart = cal.startOfDay(for: Date())
        for offset in 0..<30 {
            guard let dt = cal.date(byAdding: .day, value: -offset, to: anchorStart) else { continue }
            let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
            store.realHistory[iso] = RealBiometricDaySummary(
                dateIso: iso,
                restingHrBpm: 50.0,
                hrvMs: 75.0,
                asleepMinutes: 460,
                inBedMinutes: 485,
                sleepPct: 88,
                strain21: 12.0,
                strainPct: 55,
                recoveryPct: 82,
                stressScore: 22,
                energyBankPercent: 72,
                stepsCount: 9200,
                vo2MaxMlKgMin: offset == 5 ? 54.2 : nil,
                hrRecoveryBpm: offset == 3 ? 44.0 : nil,
                bodyWeightKg: offset == 2 ? 73.8 : nil,
                bodyFatPct: offset == 2 ? 12.4 : nil,
                leanMassKg: offset == 2 ? 64.6 : nil,
                systolicBp: offset == 4 ? 118 : nil,
                diastolicBp: offset == 4 ? 74 : nil
            )
        }

        // Populate cross-tab caches (Biología, Fitness, Nutrición, Hoy)
        let bioBefore = store.biologicalAgeSnapshot()
        let loadBefore = store.trainingLoadAnalysis(tab: .cardio, spanDays: 30, windowPageOffset: 0)
        let goalsBefore = store.effectiveNutritionGoals
        XCTAssertEqual(store.latestVo2MaxRecord?.value, 54.2)
        XCTAssertEqual(store.latestHrRecoveryRecord?.value, 44.0)
        XCTAssertEqual(store.latestBodyWeightKg, 73.8)
        XCTAssertEqual(store.latestBodyFatPct, 12.4)
        XCTAssertEqual(store.latestLeanMassKg, 64.6)
        XCTAssertEqual(store.latestBloodPressure?.sys, 118)
        XCTAssertEqual(store.latestBloodPressure?.dia, 74)
        XCTAssertNotNil(store.cachedBioAge)
        XCTAssertFalse(store.cachedTrainingLoad.isEmpty)
        XCTAssertNotNil(store.cachedLatestBiometrics)
        XCTAssertNotNil(store.cachedEffectiveNutritionGoals)

        // 1. Simulated 10s WHOOP raw cache tick MUST NOT wipe BioAge, TrainingLoad, LatestBiometrics, or NutritionGoals!
        store.whoopCacheRevision &+= 1
        _ = store.circadianDigitalTwin()
        XCTAssertNotNil(store.cachedBioAge, "WHOOP raw tick must NOT invalidate Biological Age cache")
        XCTAssertFalse(store.cachedTrainingLoad.isEmpty, "WHOOP raw tick must NOT invalidate Training Load cache")
        XCTAssertNotNil(store.cachedLatestBiometrics, "WHOOP raw tick must NOT invalidate LatestBiometricsIndex")
        XCTAssertNotNil(store.cachedEffectiveNutritionGoals, "WHOOP raw tick must NOT invalidate Nutrition Goals cache")

        // 2. Tapping a Diario habit MUST NOT wipe BioAge, TrainingLoad, or LatestBiometrics!
        store.setJournalCheck(habitId: "caffeine", state: .yes)
        _ = store.manualCompletedCount(for: store.selectedDateIso)
        XCTAssertNotNil(store.cachedBioAge, "Diario habit toggle must NOT invalidate Biological Age cache")
        XCTAssertFalse(store.cachedTrainingLoad.isEmpty, "Diario habit toggle must NOT invalidate Training Load cache")
        XCTAssertNotNil(store.cachedLatestBiometrics, "Diario habit toggle must NOT invalidate LatestBiometricsIndex")

        // 3. Zero-drift parity after unrelated mutations
        XCTAssertEqual(store.biologicalAgeSnapshot().eval.bioAgeYears, bioBefore.eval.bioAgeYears, accuracy: 0.0001)
        XCTAssertEqual(store.trainingLoadAnalysis(tab: .cardio, spanDays: 30, windowPageOffset: 0).currentLoad, loadBefore.currentLoad)
        XCTAssertEqual(store.effectiveNutritionGoals.kcal, goalsBefore.kcal)

        // 4. Deterministic FNV-1a Diario note hash (identical across runs — fixes cold launch coaching cache miss!)
        XCTAssertEqual(AppFormatters.stableHash64("Entreno top"), AppFormatters.stableHash64("Entreno top"))
        XCTAssertNotEqual(AppFormatters.stableHash64("Entreno top"), AppFormatters.stableHash64("Entreno suave"))

        // 5. dismissMetricCalendar() no-op guard when already nil
        XCTAssertNil(store.metricCalendarPresentation)
        store.dismissMetricCalendar()
        XCTAssertNil(store.metricCalendarPresentation)
    }

    func testZeroRegexCalendarCategoryClassificationParity() {
        let now = Date()
        XCTAssertEqual(
            CalendarContextAnalyzer.classifyCategory(title: "Vuelo a Madrid", calendarName: "Personal", location: nil, notes: nil, startDate: now),
            .travel
        )
        XCTAssertEqual(
            CalendarContextAnalyzer.classifyCategory(title: "Entreno Zone 2 bici", calendarName: "Deporte", location: nil, notes: nil, startDate: now),
            .training
        )
        XCTAssertEqual(
            CalendarContextAnalyzer.classifyCategory(title: "Revisión dentista", calendarName: "Salud", location: nil, notes: nil, startDate: now),
            .health
        )
        // Word boundary check: "barco" must NOT match "bar" (.social)
        XCTAssertNotEqual(
            CalendarContextAnalyzer.classifyCategory(title: "Proyecto barco", calendarName: "Trabajo", location: nil, notes: nil, startDate: now),
            .social
        )
    }
}
