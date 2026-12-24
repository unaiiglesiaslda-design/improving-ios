import XCTest
import Foundation
import AppleWatchReader
import WhoopProtocol
@testable import Improving

final class HrrFusionAndCoachContextTests: XCTestCase {

    // MARK: - 1. Bevel-Style Peak-Anchored HRR (Independent of End-of-Workout Timing)

    func testPeakAnchoredHrrCaptures174PeakEvenWhenWorkoutEndsFiveMinutesLate() throws {
        // User hits 174 bpm at t = 900s (15:00 into workout), recovers to 132 bpm at +60s and 118 bpm at +120s,
        // then keeps walking/chatting until t = 1260s (106 bpm) before tapping "End Workout".
        let baseEpoch: TimeInterval = 1_766_500_000
        var samples: [TimedHealthSample] = []

        // Warmup & build-up (0...840s)
        for sec in stride(from: 0, through: 840, by: 15) {
            let hr = 110.0 + (Double(sec) / 840.0) * 52.0
            samples.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + Double(sec)), value: hr))
        }
        // Peak burst at 885...900s reaching 174 bpm
        samples.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 885), value: 171.0))
        samples.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 895), value: 174.0))
        samples.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 900), value: 173.0)) // plateau end

        // Recovery after peak (915...1260s — 6 minutes AFTER peak before user ends workout!)
        samples.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 930), value: 150.0))
        samples.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 955), value: 133.0))
        samples.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 960), value: 132.0)) // +60s from plateau end
        samples.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 965), value: 131.0))
        samples.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 1020), value: 118.0)) // +120s
        samples.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 1140), value: 110.0))
        samples.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 1260), value: 106.0)) // late workout end!

        let workoutEnd = Date(timeIntervalSince1970: baseEpoch + 1260)
        // Post-workout samples near late end (106 -> 101 bpm, which old end-anchored code wrongly returned as 5 bpm!)
        let postSamples = [
            TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 1320), value: 101.0)
        ]

        let res = try XCTUnwrap(HealthKitReader.computePeakAnchoredHeartRateRecovery(
            workoutSamples: samples,
            postWorkoutSamples: postSamples,
            workoutEndDate: workoutEnd,
            zone4FloorBpm: 165.0
        ))

        XCTAssertEqual(res.peakHrBpm, 174, "Must anchor strictly to the true 174 bpm peak")
        XCTAssertEqual(res.hrAt1MinBpm, 132, "Must read real HR 1 minute after peak plateau release")
        XCTAssertEqual(res.hrr1MinBpm, 42.0, accuracy: 0.5, "1-min drop must be ~42 bpm regardless of late workout stop")
        XCTAssertEqual(try XCTUnwrap(res.hrr2MinBpm), 56.0, accuracy: 0.5, "2-min drop must be ~56 bpm from peak")
        XCTAssertEqual(res.peakEpochSec, Int64(baseEpoch + 900), "Recovery clock must start at end of 174/173 peak plateau")
    }

    func testPeakAnchoredHrrRequiresZone4AndUsesPostWorkoutTelemetryWhenPeakAtEnd() throws {
        let baseEpoch: TimeInterval = 1_766_510_000

        // 1. Sub-Zone-4 easy walk (max 138 < Z4 floor 165) -> must return nil!
        let easySamples = [
            TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch), value: 120),
            TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 60), value: 138),
            TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 120), value: 100)
        ]
        XCTAssertNil(HealthKitReader.computePeakAnchoredHeartRateRecovery(
            workoutSamples: easySamples,
            postWorkoutSamples: [],
            workoutEndDate: Date(timeIntervalSince1970: baseEpoch + 120),
            zone4FloorBpm: 165.0
        ))

        // 2. Peak 176 bpm right at workout end, recovery measured in post-workout samples (+60s = 136 bpm)
        let sprintWorkout = [
            TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch), value: 145),
            TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 120), value: 176)
        ]
        let postRecovery = [
            TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 150), value: 154),
            TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 180), value: 136),
            TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + 240), value: 120)
        ]
        let res = try XCTUnwrap(HealthKitReader.computePeakAnchoredHeartRateRecovery(
            workoutSamples: sprintWorkout,
            postWorkoutSamples: postRecovery,
            workoutEndDate: Date(timeIntervalSince1970: baseEpoch + 120),
            zone4FloorBpm: 165.0
        ))
        XCTAssertEqual(res.peakHrBpm, 176)
        XCTAssertEqual(res.hrr1MinBpm, 40.0, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(res.hrr2MinBpm), 56.0, accuracy: 0.5)
    }

    // MARK: - 2. Extrema-Preserving Downsampler

    func testExtremaPreservingDownsamplerNeverDropsExactPeakOrMin() {
        let baseEpoch: TimeInterval = 1_766_520_000
        var dense: [TimedHealthSample] = []
        for i in 0..<720 {
            let bpm: Double
            if i == 413 {
                bpm = 174.0 // sharp single-sample peak
            } else if i == 17 {
                bpm = 84.0 // exact workout min
            } else {
                bpm = 128.0 + 18.0 * sin(Double(i) / 25.0)
            }
            dense.append(TimedHealthSample(date: Date(timeIntervalSince1970: baseEpoch + Double(i * 5)), value: bpm))
        }

        let compact = HealthKitReader.downsampleTimedSamples(dense, maxPoints: 140)
        XCTAssertLessThanOrEqual(compact.count, 144)
        XCTAssertEqual(compact.map(\.value).max(), 174.0, "Downsampler must NEVER drop the exact 174 bpm peak")
        XCTAssertEqual(compact.map(\.value).min(), 84.0, "Downsampler must NEVER drop the exact minimum")
        for i in 1..<compact.count {
            XCTAssertLessThanOrEqual(compact[i - 1].date, compact[i].date, "Output must remain strictly chronological")
        }
    }

    // MARK: - 3. Dual-Sensor Fusion (WHOOP + Apple Watch) Workout HR Curve vs Max/Min Consistency

    func testDualSensorFusionNeverMixesWatchCurveWithWhoopMaxAndPreservesWhoop1HzPeak() throws {
        let startEp: Int64 = 1_766_530_000
        let profile = UserPhysiologyProfile()

        // Case A: Watch has valid hrSamples peaking at 174 bpm (min 104) while missing hrZoneSeconds6;
        // simultaneous WHOOP bins only reach 158 bpm. Fusion MUST NOT overwrite Watch max with 158!
        var watchPts: [TimedBiometricPoint] = []
        for step in 0..<40 {
            let ep = startEp + Int64(step * 30)
            let val: Double = {
                if step == 20 { return 174.0 }
                if step == 22 { return 134.0 } // +60s drop = 40 bpm
                if step == 0 { return 104.0 }
                return 136.0
            }()
            watchPts.append(TimedBiometricPoint(minuteOfDay: 1080 + (step / 2), value: val, epochSec: ep))
        }
        let watchWorkout = EffortEventItem(
            id: "wk_watch_dual_1",
            title: "Fuerza",
            timeRange: "18:00 - 18:20",
            durationMin: 20,
            avgHrBpm: 136,
            strainScore: 8.5,
            strainPct: 40,
            categoryLabel: "Fuerza",
            kcal: 180,
            dateIso: "2026-12-23",
            startEpochSec: startEp,
            activeDurationSec: 1200,
            totalDurationSec: 1200,
            minHrBpm: 104,
            maxHrBpm: 174,
            sourceName: "Apple Watch",
            hrZoneSeconds6: nil,
            hrSamples: watchPts
        )
        let whoopBinsLower: [WhoopBleFiveMinBin] = (0..<5).map { b in
            WhoopBleFiveMinBin(
                minuteOfDay: 1080 + b * 5,
                epochSec: startEp + Int64(b * 300),
                avgHrBpm: 132.0,
                minHrBpm: 112.0,
                maxHrBpm: 158.0,
                hrSampleCount: 200,
                isHistoricalAuthoritative: true,
                minuteHrValues: [0: 130, 1: 132, 2: 135, 3: 132, 4: 131]
            )
        }

        let fusedA = DualSensorFusionEngine.enrichWorkoutWithWhoop(
            workout: watchWorkout,
            bins: whoopBinsLower,
            rhrRef: 54.0,
            maxHr: 194.0,
            profile: profile
        )
        XCTAssertEqual(fusedA.maxHrBpm, 174, "Must preserve Watch's true 174 bpm max instead of overwriting with WHOOP's 158")
        XCTAssertEqual(fusedA.minHrBpm, 104)
        XCTAssertEqual(Int((fusedA.hrSamples?.map(\.value).max() ?? 0).rounded()), fusedA.maxHrBpm)
        XCTAssertEqual(fusedA.hrRecoveryPeakHrBpm, 174)
        XCTAssertEqual(try XCTUnwrap(fusedA.hrRecovery1MinBpm), 40.0, accuracy: 0.5)

        // Case B: Watch has NO HR samples -> WHOOP full rescue.
        // Bin 1-min means top out at 156, while real 1 Hz bin maxHrBpm == 174 -> curve MUST reach 174 == maxHrBpm!
        let emptyHrWorkout = EffortEventItem(
            id: "wk_watch_empty_hr",
            title: "Cardio",
            timeRange: "18:00 - 18:20",
            durationMin: 20,
            avgHrBpm: 0,
            strainScore: 0,
            strainPct: 0,
            categoryLabel: "Cardio",
            kcal: 200,
            dateIso: "2026-12-23",
            startEpochSec: startEp,
            activeDurationSec: 1200,
            totalDurationSec: 1200,
            hrSamples: nil
        )
        let whoopBinsPeak174: [WhoopBleFiveMinBin] = (0..<4).map { b in
            WhoopBleFiveMinBin(
                minuteOfDay: 1080 + b * 5,
                epochSec: startEp + Int64(b * 300),
                avgHrBpm: b == 2 ? 150.0 : 132.0,
                minHrBpm: b == 0 ? 96.0 : 120.0,
                maxHrBpm: b == 2 ? 174.0 : 148.0,
                hrSampleCount: 250,
                isHistoricalAuthoritative: true,
                minuteHrValues: b == 2 ? [0: 145, 1: 156, 2: 132, 3: 126, 4: 124] : [0: 130, 1: 132, 2: 134, 3: 133, 4: 131]
            )
        }

        let fusedB = DualSensorFusionEngine.enrichWorkoutWithWhoop(
            workout: emptyHrWorkout,
            bins: whoopBinsPeak174,
            rhrRef: 54.0,
            maxHr: 194.0,
            profile: profile
        )
        let curveMaxB = try XCTUnwrap(fusedB.hrSamples?.map(\.value).max())
        let curveMinB = try XCTUnwrap(fusedB.hrSamples?.map(\.value).min())
        XCTAssertEqual(fusedB.maxHrBpm, 174, "WHOOP rescue must preserve real 1 Hz 174 bpm peak")
        XCTAssertEqual(Int(curveMaxB.rounded()), fusedB.maxHrBpm, "Curve peak MUST equal header maxHrBpm 1:1")
        XCTAssertEqual(Int(curveMinB.rounded()), fusedB.minHrBpm, "Curve min MUST equal header minHrBpm 1:1")
    }

    // MARK: - 4. Full-App AI Coach Context & PII Privacy Boundary

    @MainActor
    func testFullAppAiCoachContextIncludesAllDomainsAndRespectsPiiRedaction() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("coach_full_ctx_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))
        let iso = store.selectedDateIso

        let wk = EffortEventItem(
            id: "wk_ctx_1",
            title: "Series 400m",
            timeRange: "18:00 - 18:35",
            durationMin: 35,
            avgHrBpm: 152,
            strainScore: 14.2,
            strainPct: 68,
            categoryLabel: "Cardio",
            kcal: 410,
            dateIso: iso,
            startEpochSec: Int64(Date().timeIntervalSince1970) - 7200,
            hrRecovery1MinBpm: 42.0,
            minHrBpm: 108,
            maxHrBpm: 174,
            hrRecovery2MinBpm: 56.0,
            hrRecoveryPeakHrBpm: 174,
            hrRecoveryAfter1MinBpm: 132
        )
        let day = RealBiometricDaySummary(
            dateIso: iso,
            restingHrBpm: 51.0,
            hrvMs: 74.0,
            respRateRpm: 13.8,
            wristTempDeltaC: -0.1,
            spo2Percent: 98.2,
            asleepMinutes: 465,
            inBedMinutes: 495,
            deepMinutes: 95,
            remMinutes: 110,
            coreMinutes: 260,
            awakeMinutes: 30,
            sleepPct: 86,
            strain21: 14.2,
            strainPct: 68,
            recoveryPct: 81,
            stressScore: 28,
            energyBankPercent: 64,
            stepsCount: 9400,
            vo2MaxMlKgMin: 52.4,
            hrRecoveryBpm: 42.0,
            bodyWeightKg: 74.5,
            bodyFatPct: 12.8,
            leanMassKg: 65.0,
            systolicBp: 116,
            diastolicBp: 72,
            workouts: [wk]
        )
        store.realHistory[iso] = day
        store.labReports = [
            LabReportRecord(
                id: "lab_1",
                dateIso: iso,
                title: "Analítica anual",
                sourceLabel: "Laboratorio",
                summary: "Perfil lipídico y ferritina óptimos",
                biomarkers: [
                    LabBiomarkerItem(id: "b1", name: "Ferritina", value: 92, unit: "ng/mL", refMin: 30, refMax: 300, optimalMin: 70, optimalMax: 150, status: .optimal, category: "Hierro")
                ]
            )
        ]
        store.savedFoodsLibrary = [
            SavedFoodLibraryItem(id: "sf_1", kind: .favorite, emoji: "🥣", title: "Avena con proteína", kcal: 420, proteinG: 34, carbsG: 52, fatG: 8, qualityScore: 92)
        ]
        store.journalNotesByDate[iso] = "Entreno muy fluido, cero fatiga en gemelos"
        store.journalMoodByDate[iso] = 5

        // 1. Standard mode: full visibility across ALL app domains
        store.redactPIIFromAI = false
        let fullCtx = store.buildBiometricContextJson()
        let jsonObj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(fullCtx.json.utf8)) as? [String: Any])

        XCTAssertNotNil(jsonObj["biologia_y_salud_clinica"], "Must expose clinical biology & peak-anchored HRR")
        XCTAssertNotNil(jsonObj["sueno_detallado_hoy"], "Must expose detailed sleep, tonight plan & caffeine window")
        XCTAssertNotNil(jsonObj["estres_y_energia_intradia"], "Must expose intraday stress & energy profile")
        XCTAssertNotNil(jsonObj["fitness_y_cargas_completo"], "Must expose cardio + muscular load & weekly longevity")
        XCTAssertNotNil(jsonObj["entrenamientos_ultimos_14d"], "Must expose 14-day workouts with peak HRR")
        XCTAssertNotNil(jsonObj["nutricion_completa_7d_y_biblioteca"], "Must expose saved foods, recipes & 7d nutrition")
        XCTAssertNotNil(jsonObj["diario_historial_14d"], "Must expose 14-day Diario history")
        XCTAssertNotNil(jsonObj["dispositivos_sensores_y_seguridad"], "Must expose wear state, fusion & security posture")
        XCTAssertNotNil(jsonObj["analiticas_historial_completo"], "Must expose full lab reports when PII redaction is off")

        let bioClin = try XCTUnwrap(jsonObj["biologia_y_salud_clinica"] as? [String: Any])
        XCTAssertEqual((bioClin["hrr_ultima_1m_ppm"] as? NSNumber)?.doubleValue, 42.0)

        // 2. PII Redaction enabled: sensitive notes & lab reports MUST be scrubbed cleanly!
        store.redactPIIFromAI = true
        let redactedCtx = store.buildBiometricContextJson()
        let redObj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(redactedCtx.json.utf8)) as? [String: Any])
        XCTAssertNil(redObj["analiticas_historial_completo"], "Lab reports must be excluded when redactPIIFromAI == true")
        XCTAssertNil(redObj["analiticas_recientes"], "Recent biomarkers must be excluded when redactPIIFromAI == true")
        let diarioRed = try XCTUnwrap(redObj["diario_hoy"] as? [String: Any])
        XCTAssertEqual(diarioRed["nota_del_dia"] as? String, "OMITIDA_POR_PRIVACIDAD")
    }

    // MARK: - 5. Sleep-Need Smart Alarm Live Recommended Wake-Up Time

    func testSleepNeedRecommendedWakeTimeMatchesBedtimeMomentAndNeed() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let bedtime = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 1, minute: 12)))

        let cfg = WatchSmartAlarmConfig(
            enabled: true,
            targetHour: 7,
            targetMinute: 30,
            windowMinutes: 20,
            mode: .sleepGoal,
            sleepNeedMinutes: 495 // 8h 15m
        )
        let rec = cfg.recommendedSleepNeedWakeTime(from: bedtime, latencyMinutes: 12, calendar: cal)
        XCTAssertEqual(rec.hour, 9)
        XCTAssertEqual(rec.minute, 39)
        XCTAssertEqual(rec.timeText, "09:39")
        XCTAssertEqual(rec.windowRangeText, "09:19–09:39")
        XCTAssertEqual(rec.nowText, "01:12")
    }

    // MARK: - 6. In-App TestFlight Update Checker (Semver, Build Fallback & Safe URL Allowlist)

    func testAppUpdateCheckerSemverBuildComparisonAndSafeURLAllowlist() {
        XCTAssertTrue(AppUpdateChecker.isRemoteNewer(remoteVersion: "1.12.2", remoteBuild: 205, installedVersion: "1.12.1", installedBuild: 204))
        XCTAssertTrue(AppUpdateChecker.isRemoteNewer(remoteVersion: "1.12.10", remoteBuild: 210, installedVersion: "1.12.2", installedBuild: 205))
        XCTAssertTrue(AppUpdateChecker.isRemoteNewer(remoteVersion: "1.12.2", remoteBuild: 206, installedVersion: "1.12.2", installedBuild: 205))
        XCTAssertFalse(AppUpdateChecker.isRemoteNewer(remoteVersion: "1.12.2", remoteBuild: 205, installedVersion: "1.12.2", installedBuild: 205))
        XCTAssertFalse(AppUpdateChecker.isRemoteNewer(remoteVersion: "1.12.1", remoteBuild: 999, installedVersion: "1.12.2", installedBuild: 205))
        XCTAssertFalse(AppUpdateChecker.isRemoteNewer(remoteVersion: "bad.ver", remoteBuild: 300, installedVersion: "1.12.1", installedBuild: 200))

        XCTAssertEqual(AppUpdateChecker.resolvedSafeUpdateURL(from: "itms-beta://").absoluteString, "itms-beta://")
        XCTAssertEqual(
            AppUpdateChecker.resolvedSafeUpdateURL(from: "https://testflight.apple.com/join/abc").absoluteString,
            "https://testflight.apple.com/join/abc"
        )
        // Untrusted redirect / scheme must strictly fall back to itms-beta://
        XCTAssertEqual(AppUpdateChecker.resolvedSafeUpdateURL(from: "https://evil.example/phish").absoluteString, "itms-beta://")
        XCTAssertEqual(AppUpdateChecker.resolvedSafeUpdateURL(from: "javascript:alert(1)").absoluteString, "itms-beta://")
    }
}
