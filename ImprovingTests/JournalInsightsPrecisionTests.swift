import XCTest
@testable import Improving

final class JournalInsightsPrecisionTests: XCTestCase {

    @MainActor
    private func makeTestStore() throws -> (store: ImprovingStore, dir: URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_journal_precision_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = ImprovingStore(persistenceURL: dir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true
        return (store, dir)
    }

    @MainActor
    func testMidnightPartialTodayVsYesterdayProducesIdenticalJournalTrends() throws {
        let (store, dir) = try makeTestStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        // Populate 55 closed past days (back = 1...55) with a true causal alcohol (-12% recovery) signal
        // and a neutral magnesium (~0%) habit.
        for back in 1...55 {
            guard let dt = cal.date(byAdding: .day, value: -back, to: today) else { continue }
            let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
            // Habit logged on day `back + 1` causes outcome on day `back`.
            let hadAlcoholPriorDay = ((back + 1) % 3 == 0)
            let jitter = (back % 5 == 0) ? 1 : ((back % 5 == 2) ? -1 : 0)
            let rec = hadAlcoholPriorDay ? (56 + jitter) : (70 + jitter)
            let sleep = hadAlcoholPriorDay ? (68 + jitter) : (82 + jitter)
            let hrv = hadAlcoholPriorDay ? 52.0 : 66.0
            let stress = (back % 4 == 0) ? 58 : 34

            store.realHistory[iso] = RealBiometricDaySummary(
                dateIso: iso,
                hrvMs: hrv,
                asleepMinutes: 440,
                sleepPct: sleep,
                strainPct: 45,
                recoveryPct: rec,
                stressScore: stress,
                stepsCount: (back % 2 == 0) ? 11_200 : 6_100
            )
            store.journalCheckinsByDate[iso] = [
                "alcohol": (back % 3 == 0) ? .yes : .no,
                "magnesium": (back % 2 == 0) ? .yes : .no
            ]
        }

        // Simulate 00:30 AM today: NO sleep recorded yet, only 15 steps and a partial early stress reading (8 pts).
        let todayIso = AppFormatters.isoDayString(from: today, calendar: cal)
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso,
            asleepMinutes: nil,
            sleepPct: nil,
            strainPct: 0,
            recoveryPct: nil,
            stressScore: 8,
            stepsCount: 15
        )

        // Compare `Hoy` (dayOffset = 0 at 00:30) vs `Ayer` (dayOffset = 1) across ALL targets and windows!
        for target in JournalImpactTarget.allCases {
            for win in [JournalTrendWindow.days30, .days90] {
                store.selectDayOffset(0)
                let todayResults = store.computeJournalImpacts(for: target, windowDays: win.rawValue)

                store.selectDayOffset(1)
                let yesterdayResults = store.computeJournalImpacts(for: target, windowDays: win.rawValue)

                XCTAssertEqual(
                    todayResults,
                    yesterdayResults,
                    "Diario trends must be 100% invariant between 00:30 today and yesterday for \(target.rawValue) (\(win.label))"
                )

                // Verify anchor stayed on yesterday (never the incomplete midnight day)
                let yesterdayIso = AppFormatters.isoDayString(
                    from: cal.date(byAdding: .day, value: -1, to: today)!,
                    calendar: cal
                )
                XCTAssertEqual(todayResults.first?.anchorDateIso, yesterdayIso)
            }
        }

        // Verify alcohol's true causal drop is detected cleanly on Recovery and unlocked even in 30d window
        store.selectDayOffset(0)
        let rec30 = store.computeJournalImpacts(for: .recovery, windowDays: 30)
        let alcohol = rec30.first(where: { $0.id == "alcohol" })
        XCTAssertEqual(alcohol?.reliability, .high)
        XCTAssertLessThan(alcohol?.impactPct ?? 0, -6)
        XCTAssertEqual(alcohol?.isStatisticallySignificant, true)

        // Verify neutral magnesium stays near 0%
        let mag = rec30.first(where: { $0.id == "magnesium" })
        XCTAssertEqual(mag?.reliability, .high)
        XCTAssertLessThanOrEqual(abs(mag?.impactPct ?? 99), 2)

        // Verify tautological `a_stress` is excluded when target == .stress
        let stress90 = store.computeJournalImpacts(for: .stress, windowDays: 90)
        XCTAssertNil(stress90.first(where: { $0.id == "a_stress" }))
    }

    @MainActor
    func testAutomaticHabitsDoNotMarkUnfinishedTodayAsNo() throws {
        let (store, dir) = try makeTestStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let todayIso = AppFormatters.isoDayString(from: today, calendar: cal)
        let yesterdayIso = AppFormatters.isoDayString(from: cal.date(byAdding: .day, value: -1, to: today)!, calendar: cal)

        let todayLowSteps = RealBiometricDaySummary(dateIso: todayIso, stressScore: 20, stepsCount: 25)
        let todayHighSteps = RealBiometricDaySummary(dateIso: todayIso, stressScore: 20, stepsCount: 11_500)
        let yesterdayLowSteps = RealBiometricDaySummary(dateIso: yesterdayIso, stressScore: 20, stepsCount: 25)

        XCTAssertEqual(store.automaticHabitState(id: "a_steps", day: todayLowSteps), .unset)
        XCTAssertEqual(store.automaticHabitState(id: "a_steps", day: todayHighSteps), .yes)
        XCTAssertEqual(store.automaticHabitState(id: "a_steps", day: yesterdayLowSteps), .no)
        XCTAssertEqual(store.automaticHabitState(id: "a_stress", day: todayLowSteps), .unset)
        XCTAssertEqual(store.automaticHabitState(id: "a_stress", day: yesterdayLowSteps), .no)
    }

    @MainActor
    func testSameMorningSleepHabitAlignsToItsOwnNightNotNextNight() throws {
        let (store, dir) = try makeTestStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        // Every odd closed morning had nocturnal noise (`a_noise == .yes`) AND lower sleep (62% vs 84% on quiet nights).
        // Under the old broken D -> D+1 alignment, noisy nights would have been paired with quiet next-nights (+22% fake positive!).
        for back in 1...45 {
            guard let dt = cal.date(byAdding: .day, value: -back, to: today) else { continue }
            let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
            let noisy = (back % 2 == 1)
            store.realHistory[iso] = RealBiometricDaySummary(
                dateIso: iso,
                hrvMs: noisy ? 55.0 : 68.0,
                asleepMinutes: noisy ? 360 : 460,
                sleepPct: noisy ? 62 : 84,
                strainPct: 45,
                recoveryPct: noisy ? 58 : 76,
                sleepNoiseOver50Db: noisy
            )
            store.journalCheckinsByDate[iso] = ["shared_bed": noisy ? .yes : .no]
        }

        let sleepImpacts = store.computeJournalImpacts(for: .sleep, windowDays: 90)
        let noiseItem = sleepImpacts.first(where: { $0.id == "a_noise" })
        let sharedBed = sleepImpacts.first(where: { $0.id == "shared_bed" })

        XCTAssertNotNil(noiseItem)
        XCTAssertLessThan(noiseItem?.impactPct ?? 0, -8, "Nocturnal noise must correlate negatively with its OWN night's sleep")
        XCTAssertEqual(noiseItem?.causalAlignmentLabel, "Misma noche")

        XCTAssertNotNil(sharedBed)
        XCTAssertLessThan(sharedBed?.impactPct ?? 0, -8, "Shared bed must correlate with the night ending on that morning")
    }

    func testEmpiricalBayesAndWinsorizationStabilizeOutliersWhilePreservingTrueSignals() {
        // 1. Single freak outlier (-55%) must be clipped by robust MAD winsorization
        var residuals: [String: Double] = [:]
        for i in 1...20 {
            residuals["d\(i)"] = (i % 2 == 0) ? 2.0 : -2.0
        }
        residuals["d_freak"] = -55.0
        let clipped = WhoopPhysiologyEngine.winsorizeRobustResiduals(residuals, minScaleFloor: 6.0, zCap: 2.5)
        XCTAssertGreaterThan(clipped["d_freak"] ?? -99.0, -20.0, "Extreme freak night must be softly clipped to ±2.5σ")

        // 2. Noisy small sample shrinks strongly toward 0; tight consistent signal retains high weight
        let noisy = WhoopPhysiologyEngine.computeEmpiricalBayesHabitEffect(
            yesValues: [-18.0, 12.0, -15.0],
            noValues: [1.0, -2.0, 3.0, -1.0, 2.0, 0.0, -3.0, 2.0],
            priorSigma: 6.0
        )
        XCTAssertNotNil(noisy)
        XCTAssertLessThan(noisy?.shrinkageWeight ?? 1.0, 0.45)
        XCTAssertGreaterThan(noisy?.shrunkMeanDiff ?? -99.0, noisy?.rawMeanDiff ?? 0.0)

        let consistent = WhoopPhysiologyEngine.computeEmpiricalBayesHabitEffect(
            yesValues: [-10.0, -9.5, -10.5, -9.0, -11.0, -10.0, -9.5, -10.5],
            noValues: [0.5, -0.5, 0.0, 0.5, -0.5, 0.0, 0.5, -0.5],
            priorSigma: 6.0
        )
        XCTAssertNotNil(consistent)
        XCTAssertGreaterThan(consistent?.shrinkageWeight ?? 0.0, 0.90)
        XCTAssertLessThan(consistent?.shrunkMeanDiff ?? 0.0, -9.0)
    }

    @MainActor
    func testCoreMascotLowRecoveryAndLowBatteryNeverShowsHighRedLiquid() throws {
        let (store, dir) = try makeTestStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 1. Critical low battery (including 0%) MUST override highStress & overreaching
        let stateZeroBattery = CoreMascotState.resolve(
            recoveryPct: 18,
            hasRecoveryData: true,
            isThinking: false,
            isHighStressActive: true,
            isLowBatteryCritical: true,
            isOverreachingActive: true,
            respectNightClock: false
        )
        XCTAssertEqual(stateZeroBattery, .lowBattery)

        // 2. Red recovery (<34%) with battery >= 20% MUST show .fatigue instead of .overreaching
        let stateRedRecovery = CoreMascotState.resolve(
            recoveryPct: 22,
            hasRecoveryData: true,
            isThinking: false,
            isHighStressActive: false,
            isLowBatteryCritical: false,
            isOverreachingActive: true,
            respectNightClock: false
        )
        XCTAssertEqual(stateRedRecovery, .fatigue)

        // 3. Even if .overreaching or .highStress is active with low reserve, liquid level stays genuinely low (never 0.78!)
        let todayIso = AppFormatters.isoDayString(from: Date())
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso,
            asleepMinutes: 300,
            sleepPct: 48,
            strainPct: 75,
            recoveryPct: 20,
            stressScore: 78,
            energyBankPercent: 10
        )
        let reserve = store.liveCoreLiquidFillFraction
        XCTAssertNotNil(reserve)
        XCTAssertLessThan(reserve ?? 1.0, 0.30)

        let overreachingFill = CoreMascotState.resolvedFillFraction(for: .overreaching, specFill: 0.34, reserveFraction: reserve)
        let stressFill = CoreMascotState.resolvedFillFraction(for: .highStress, specFill: 0.44, reserveFraction: reserve)
        XCTAssertLessThanOrEqual(overreachingFill, 0.32)
        XCTAssertLessThanOrEqual(stressFill, 0.32)
        XCTAssertEqual(store.liveCoreMascotState(), .lowBattery)

        // 4. 0% energy battery must STILL trigger .lowBattery (regression test for old `energyPercent > 0` bug)
        store.realHistory[todayIso]?.energyBankPercent = 0
        XCTAssertEqual(store.liveCoreMascotState(), .lowBattery)

        // 5. High recovery + high battery fills the tank richly
        store.realHistory[todayIso]?.recoveryPct = 90
        store.realHistory[todayIso]?.energyBankPercent = 88
        store.realHistory[todayIso]?.stressScore = 25
        store.realHistory[todayIso]?.strainPct = 30
        XCTAssertGreaterThan(store.liveCoreLiquidFillFraction ?? 0.0, 0.70)
    }

    @MainActor
    func testAiContextIncludesDiarioPriorDayAppAwarenessAndAppleBaselineDeltas() throws {
        let (store, dir) = try makeTestStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for back in 0...14 {
            guard let dt = cal.date(byAdding: .day, value: -back, to: today) else { continue }
            let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
            store.realHistory[iso] = RealBiometricDaySummary(
                dateIso: iso,
                restingHrBpm: back == 0 ? 52.0 : 56.0,
                hrvMs: back == 0 ? 78.0 : 62.0,
                asleepMinutes: 450,
                sleepPct: 84,
                strainPct: 42,
                recoveryPct: back == 0 ? 86 : 68,
                energyBankPercent: 80
            )
        }
        let todayIso = AppFormatters.isoDayString(from: today, calendar: cal)
        let yesterdayIso = AppFormatters.isoDayString(from: cal.date(byAdding: .day, value: -1, to: today)!, calendar: cal)
        store.journalCheckinsByDate[yesterdayIso] = ["magnesium": .yes, "alcohol": .no]
        store.journalCheckinsByDate[todayIso] = ["morning_sun": .yes]
        store.journalMoodByDate[todayIso] = 4

        let ctx = store.buildBiometricContextJson()
        XCTAssertTrue(ctx.json.contains("contexto_app_improving"))
        XCTAssertTrue(ctx.json.contains("estado_mascota_core"))
        XCTAssertTrue(ctx.json.contains("habitos_ayer_relevantes"))
        XCTAssertTrue(ctx.json.contains("estado_animo_texto"))

        let appleRecoverySummary = AppleIntelligenceCoachService.buildIntentScopedBiometricSummary(
            from: ctx.json,
            userName: "Aitor",
            intent: .recovery,
            maxChars: 2400
        )
        XCTAssertTrue(appleRecoverySummary.contains("vs base"), "Apple Intelligence must receive precomputed baseline deltas")
        XCTAssertTrue(appleRecoverySummary.contains("DIARIO:"), "Recovery intent must include Diario context")
        XCTAssertTrue(appleRecoverySummary.contains("Ayer (clave hoy):"))

        let appleAppSummary = AppleIntelligenceCoachService.buildIntentScopedBiometricSummary(
            from: ctx.json,
            userName: "Aitor",
            intent: .appGuide,
            maxChars: 2400
        )
        XCTAssertTrue(appleAppSummary.contains("APP IMPROVING:"))
        XCTAssertTrue(appleAppSummary.contains("CORE ahora:"))
    }

    // MARK: - 7. Live Workout Dual-Sensor Fusion Modes & Smart Defaults

    @MainActor
    func testLiveWorkoutSensorModesAndFusionDefault() {
        let tfModes = LiveWorkoutCoordinator.availableSensorModes(
            watchReady: true,
            whoopConnected: true,
            helioConnected: false,
            supportsProprietary: true
        )
        XCTAssertEqual(tfModes, [.fusionWatchWhoop, .appleWatchOnly, .whoopOnly])

        let appStoreModes = LiveWorkoutCoordinator.availableSensorModes(
            watchReady: true,
            whoopConnected: true,
            helioConnected: true,
            supportsProprietary: false
        )
        XCTAssertEqual(appStoreModes, [.fusionWatchBle, .appleWatchOnly, .bleSensorOnly])

        let allConnectedModes = LiveWorkoutCoordinator.availableSensorModes(
            watchReady: true,
            whoopConnected: true,
            helioConnected: true,
            supportsProprietary: true
        )
        XCTAssertEqual(allConnectedModes, [.fusionWatchWhoop, .fusionWatchHelio, .appleWatchOnly, .whoopOnly, .helioOnly])

        // Modo Fusión (`autoBestOfBoth`) defaults directly to Dual Fusion when Watch + WHOOP are available
        let autoDefault = LiveWorkoutCoordinator.recommendedSensorMode(
            watchReady: true,
            whoopConnected: true,
            helioConnected: false,
            fusionMode: .autoBestOfBoth,
            whoopActivelyWorn: true,
            helioActivelyWorn: false,
            watchRecentlyWorn: true,
            supportsProprietary: true
        )
        XCTAssertEqual(autoDefault, .fusionWatchWhoop)

        // Apple Watch primary defaults to Watch-only
        let watchDefault = LiveWorkoutCoordinator.recommendedSensorMode(
            watchReady: true,
            whoopConnected: true,
            helioConnected: false,
            fusionMode: .appleWatchPrimary,
            whoopActivelyWorn: true,
            helioActivelyWorn: false,
            watchRecentlyWorn: true,
            supportsProprietary: true
        )
        XCTAssertEqual(watchDefault, .appleWatchOnly)

        // WHOOP primary when Watch isn't worn defaults to WHOOP-only
        let whoopOffWatch = LiveWorkoutCoordinator.recommendedSensorMode(
            watchReady: true,
            whoopConnected: true,
            helioConnected: false,
            fusionMode: .whoopPrimary,
            whoopActivelyWorn: true,
            helioActivelyWorn: false,
            watchRecentlyWorn: false,
            supportsProprietary: true
        )
        XCTAssertEqual(whoopOffWatch, .whoopOnly)
    }

    // MARK: - 8. Live Workout Fusion HR Priority, 8s Failover & Single-Sensor Isolation

    @MainActor
    func testLiveWorkoutFusionHrPriorityFailoverAndSingleSensorIsolation() throws {
        let (store, dir) = try makeTestStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        store.dualSensorFusionMode = .autoBestOfBoth
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)

        // A. Dual Fusion (Watch + WHOOP): WHOOP leads HR; Watch stays quiet < 8s and takes over cleanly >= 8s
        store.liveWorkout.startFromPhone(
            activity: AppleWorkoutActivityCatalog.defaultStrength,
            gpsEnabled: false,
            sensorMode: .fusionWatchWhoop,
            store: store
        )
        XCTAssertEqual(store.liveWorkout.selectedSensorMode, .fusionWatchWhoop)
        XCTAssertEqual(store.liveWorkout.activeSourceLabel, LiveWorkoutSensorMode.fusionWatchWhoop.displaySourceLabel)

        store.liveWorkout.ingestLiveHeartRate(bpm: 150, sourceName: "WHOOP BLE", channel: .whoopBle, at: t0)
        XCTAssertEqual(store.liveWorkout.latestHrBpm, 150)
        XCTAssertEqual(store.liveWorkout.hrCount, 1)

        // Watch tick arrives 2s later while WHOOP is healthy -> must NOT ping-pong or double-count!
        store.liveWorkout.ingestLiveHeartRate(bpm: 142, sourceName: "Apple Watch", channel: .appleWatch, at: t0.addingTimeInterval(2))
        XCTAssertEqual(store.liveWorkout.latestHrBpm, 150)
        XCTAssertEqual(store.liveWorkout.hrCount, 1)

        // WHOOP silent for 10s (>= 8s) -> Watch seamlessly fails over as backup!
        store.liveWorkout.ingestLiveHeartRate(bpm: 155, sourceName: "Apple Watch", channel: .appleWatch, at: t0.addingTimeInterval(10))
        XCTAssertEqual(store.liveWorkout.latestHrBpm, 155)
        XCTAssertEqual(store.liveWorkout.hrCount, 2)
        XCTAssertTrue(store.liveWorkout.activeHrChannelLabel?.contains("respaldo") == true)

        // WHOOP returns at +12s -> retakes primary seamlessly!
        store.liveWorkout.ingestLiveHeartRate(bpm: 158, sourceName: "WHOOP BLE", channel: .whoopBle, at: t0.addingTimeInterval(12))
        XCTAssertEqual(store.liveWorkout.latestHrBpm, 158)
        XCTAssertEqual(store.liveWorkout.hrCount, 3)
        XCTAssertEqual(store.liveWorkout.activeSourceLabel, LiveWorkoutSensorMode.fusionWatchWhoop.displaySourceLabel)
        store.liveWorkout.discardWorkout(store: store)

        // B. Strict Watch-only mode ignores WHOOP BLE ticks
        store.liveWorkout.startFromPhone(
            activity: AppleWorkoutActivityCatalog.defaultStrength,
            gpsEnabled: false,
            sensorMode: .appleWatchOnly,
            store: store
        )
        store.liveWorkout.ingestLiveHeartRate(bpm: 164, sourceName: "WHOOP BLE", channel: .whoopBle, at: t0)
        XCTAssertNil(store.liveWorkout.latestHrBpm)
        XCTAssertEqual(store.liveWorkout.hrCount, 0)
        store.liveWorkout.ingestLiveHeartRate(bpm: 148, sourceName: "Apple Watch", channel: .appleWatch, at: t0.addingTimeInterval(1))
        XCTAssertEqual(store.liveWorkout.latestHrBpm, 148)
        XCTAssertEqual(store.liveWorkout.hrCount, 1)
        store.liveWorkout.discardWorkout(store: store)

        // C. Strict WHOOP-only mode ignores Watch ticks
        store.liveWorkout.startFromPhone(
            activity: AppleWorkoutActivityCatalog.defaultStrength,
            gpsEnabled: false,
            sensorMode: .whoopOnly,
            store: store
        )
        store.liveWorkout.ingestLiveHeartRate(bpm: 148, sourceName: "Apple Watch", channel: .appleWatch, at: t0)
        XCTAssertEqual(store.liveWorkout.hrCount, 0)
        store.liveWorkout.ingestLiveHeartRate(bpm: 162, sourceName: "WHOOP BLE", channel: .whoopBle, at: t0.addingTimeInterval(1))
        XCTAssertEqual(store.liveWorkout.latestHrBpm, 162)
        XCTAssertEqual(store.liveWorkout.hrCount, 1)
        store.liveWorkout.discardWorkout(store: store)
    }

    // MARK: - 9. Routine AI Scanner Breakdown, Backward-Compat Codable & Weighted Muscle Load

    @MainActor
    func testRoutineExerciseScannerBreakdownAndWeightedMuscleLoad() async throws {
        let (store, dir) = try makeTestStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        store.coachAIEngine = .disabled // Deterministic offline biomechanical path for zero-flake CI tests

        let rawRoutine = """
        1. Press banca inclinado 4x8 65kg
        2. Remo con mancuerna a una mano 3x10 28kg
        3. Plancha abdominal 3x60s
        """
        let scan = await store.scanRoutineExercisesWithAI(inputText: rawRoutine)
        XCTAssertEqual(scan.exercises.count, 3)

        let ex1 = scan.exercises[0]
        XCTAssertFalse(ex1.name.hasPrefix("1."))
        XCTAssertEqual(ex1.targetSets, 4)
        XCTAssertEqual(ex1.targetReps, 8)
        XCTAssertEqual(ex1.defaultWeightKg, 65.0, accuracy: 0.1)
        XCTAssertEqual(ex1.isUnilateral, false)
        XCTAssertEqual(ex1.effectiveMuscleBreakdown.reduce(0) { $0 + $1.sharePct }, 100)
        XCTAssertTrue(ex1.primaryMuscles.contains(.pectorales))
        XCTAssertTrue(ex1.effectiveMuscleBreakdown.contains { $0.muscle == .hombros })
        XCTAssertTrue(ex1.effectiveMuscleBreakdown.contains { $0.muscle == .triceps })

        let ex2 = scan.exercises[1]
        XCTAssertEqual(ex2.isUnilateral, true)
        XCTAssertEqual(ex2.targetSets, 3)
        XCTAssertEqual(ex2.targetReps, 10)
        XCTAssertEqual(ex2.defaultWeightKg, 28.0, accuracy: 0.1)
        XCTAssertEqual(ex2.effectiveMuscleBreakdown.reduce(0) { $0 + $1.sharePct }, 100)
        XCTAssertTrue(ex2.primaryMuscles.contains(.dorsales))

        let ex3 = scan.exercises[2]
        XCTAssertEqual(ex3.effectiveTrackingMode, .time)
        XCTAssertEqual(ex3.targetDurationSeconds, 60)
        XCTAssertEqual(ex3.targetSets, 3)
        XCTAssertEqual(ex3.effectiveMuscleBreakdown.reduce(0) { $0 + $1.sharePct }, 100)
        XCTAssertTrue(ex3.primaryMuscles.contains(.abdominales))

        // Backward-compatibility: legacy JSON without the 6 new optional fields decodes losslessly
        let legacyJson = """
        {"id":"old_1","name":"Press banca","targetSets":4,"targetReps":8,"defaultWeightKg":70,"primaryMuscles":["Pectorales"],"secondaryMuscles":["Tríceps","Hombros"]}
        """
        let decodedLegacy = try JSONDecoder().decode(WorkoutRoutineExercise.self, from: Data(legacyJson.utf8))
        XCTAssertEqual(decodedLegacy.name, "Press banca")
        XCTAssertEqual(decodedLegacy.effectiveTrackingMode, .reps)
        XCTAssertEqual(decodedLegacy.effectiveMuscleBreakdown.reduce(0) { $0 + $1.sharePct }, 100)

        // Exact muscleShares weighting: primary (52%) incurs higher load than minor secondary (20%)
        let today = Date()
        let todayIso = AppFormatters.isoDayString(from: today)
        let weightedSets: [StrengthLoggedSet] = (0..<4).map { idx in
            StrengthLoggedSet(
                id: "ws_\(idx)",
                dateIso: todayIso,
                exercise: ex1.name,
                reps: 8,
                weightKg: 65,
                primaryMuscles: ex1.primaryMuscles,
                secondaryMuscles: ex1.secondaryMuscles,
                completed: true,
                muscleShares: ex1.effectiveMuscleBreakdown
            )
        }
        let snaps = WhoopPhysiologyEngine.computeMuscleGroupSnapshots(
            history: [:],
            strengthLogs: weightedSets,
            anchorDate: today
        )
        let chestSnap = try XCTUnwrap(snaps.first { $0.muscle == .pectorales })
        let tricepsSnap = try XCTUnwrap(snaps.first { $0.muscle == .triceps })
        XCTAssertGreaterThan(chestSnap.loadScore, tricepsSnap.loadScore, "Primary 52% muscle must carry greater load than 20% secondary")
        XCTAssertLessThan(chestSnap.freshnessPct, tricepsSnap.freshnessPct, "Primary muscle must show higher acute fatigue than secondary")

        // Regression guards: bodyweight/time exercises reset to 0 kg despite prior fallback weight,
        // specialized variants ("Dominadas supinas") beat generic catalog substring, and normalizeMuscleShares deduplicates IDs!
        let plankScan = await store.scanRoutineExercisesWithAI(
            inputText: "Plancha abdominal 3x60s",
            fallbackSets: 3,
            fallbackReps: 10,
            fallbackWeightKg: 80,
            preferExplicitFallbackPrescription: true
        )
        XCTAssertEqual(plankScan.exercises.first?.defaultWeightKg ?? -1, 0.0, accuracy: 0.01)

        let chinupScan = await store.scanRoutineExercisesWithAI(
            inputText: "Dominadas supinas 4x8",
            fallbackWeightKg: 40,
            preferExplicitFallbackPrescription: true
        )
        let chinup = try XCTUnwrap(chinupScan.exercises.first)
        XCTAssertEqual(chinup.defaultWeightKg, 0.0, accuracy: 0.01)
        XCTAssertTrue(chinup.primaryMuscles.contains(.biceps), "Supinated pull-ups must elevate biceps to primary")

        let deduped = GeminiCoachService.normalizeMuscleShares([
            MuscleShareEntry(muscle: .hombros, sharePct: 40, isPrimary: true),
            MuscleShareEntry(muscle: .hombros, sharePct: 30, isPrimary: false),
            MuscleShareEntry(muscle: .triceps, sharePct: 30, isPrimary: false)
        ])
        XCTAssertEqual(deduped.count, 2)
        XCTAssertEqual(deduped.reduce(0) { $0 + $1.sharePct }, 100)
        XCTAssertEqual(deduped.first?.muscle, .hombros)
        XCTAssertEqual(deduped.first?.sharePct, 70)
    }
}
