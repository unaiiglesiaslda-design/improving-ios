import XCTest
import Foundation
import UserNotifications
import AppleWatchReader
import WhoopProtocol
import WhoopBLE
@testable import Improving

final class MasterplanM1ToM4Tests: XCTestCase {

    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeWhoopBin(
        dayStartEp: Int64,
        minute: Int,
        bpm: Double,
        rmssd: Double? = nil,
        rrBeats: Int = 0,
        motion: Double? = nil,
        steps: Int? = nil,
        rsaResp: Double? = nil
    ) -> WhoopBleFiveMinBin {
        WhoopBleFiveMinBin(
            minuteOfDay: minute,
            epochSec: dayStartEp + Int64(minute * 60),
            avgHrBpm: bpm,
            minHrBpm: bpm - 2,
            maxHrBpm: bpm + 2,
            hrSampleCount: 120,
            rmssdMs: rmssd,
            rrBeatCount: rrBeats,
            rsaRespRpm: rsaResp,
            motionDeltaG: motion,
            stepDelta: steps,
            isHistoricalAuthoritative: true
        )
    }

    // MARK: - M1: Multi-Sensor Automatic Nap Detection & Confirmation

    func testM1WhoopNapDetectionMicroTurnBridgeStepVetoAndCouchRejection() throws {
        let cal = utcCalendar
        let iso = "2026-12-05"
        let dayDt = try XCTUnwrap(AppFormatters.parseIsoDay(iso, calendar: cal))
        let dayStart = Int64(cal.startOfDay(for: dayDt).timeIntervalSince1970)

        var bins: [WhoopBleFiveMinBin] = []
        // Daytime awake baseline: 10:00-14:00 at 68 bpm, 0.08g
        for m in stride(from: 10 * 60, to: 14 * 60, by: 5) {
            bins.append(makeWhoopBin(dayStartEp: dayStart, minute: m, bpm: 68, rmssd: 44, rrBeats: 240, motion: 0.08))
        }
        // Real 40-min afternoon nap 15:00-15:40 (with 1-bin micro-turn at 15:20!)
        for m in stride(from: 15 * 60, to: 15 * 60 + 40, by: 5) {
            let isMicroTurn = (m == 15 * 60 + 20)
            bins.append(makeWhoopBin(
                dayStartEp: dayStart,
                minute: m,
                bpm: isMicroTurn ? 59 : 51,
                rmssd: isMicroTurn ? 55 : 74,
                rrBeats: 220,
                motion: isMicroTurn ? 0.07 : 0.012
            ))
        }
        // Movie on sofa 18:00-19:30: still-ish (0.04g) but elevated HR 67 bpm -> MUST NOT trigger false nap!
        for m in stride(from: 18 * 60, to: 19 * 60 + 30, by: 5) {
            bins.append(makeWhoopBin(dayStartEp: dayStart, minute: m, bpm: 67, rmssd: 42, rrBeats: 220, motion: 0.04))
        }

        // 1. Without walking steps -> detects the 40-min afternoon nap cleanly as pendingConfirmation (couch ignored!)
        let detected = NapDetectionEngine.detectAndReconcileNaps(
            dateIso: iso,
            watchRaw: nil,
            whoopDayBins: bins,
            primarySleepStartEpoch: dayStart - 3600,
            primarySleepEndEpoch: dayStart + 7 * 3600,
            workouts: [],
            restingHrHint: 50.0,
            daytimeHrRef: 68.0,
            existingNaps: [],
            autoDetectionEnabled: true,
            requireConfirmation: true,
            calendar: cal
        )
        XCTAssertEqual(detected.count, 1, "Must detect exactly the real afternoon nap and ignore the sofa movie")
        let nap = try XCTUnwrap(detected.first)
        XCTAssertEqual(nap.status, .pendingConfirmation)
        XCTAssertGreaterThanOrEqual(nap.durationMinutes, 35)
        XCTAssertLessThanOrEqual(nap.durationMinutes, 45)
        XCTAssertEqual(nap.source, .whoopBLE)

        // 2. Apple Watch step veto during 15:00-15:40 blocks false nap detection
        var watchSteps: [Int: Int] = [:]
        for m in stride(from: 15 * 60, to: 15 * 60 + 40, by: 5) {
            watchSteps[m / 5] = 65
        }
        let watchWithSteps = WatchRawDaySnapshot(
            dateIso: iso,
            capturedAtEpoch: Double(dayStart + 20 * 3600),
            stepBuckets5m: watchSteps
        )
        let vetoed = NapDetectionEngine.detectAndReconcileNaps(
            dateIso: iso,
            watchRaw: watchWithSteps,
            whoopDayBins: bins,
            primarySleepStartEpoch: dayStart - 3600,
            primarySleepEndEpoch: dayStart + 7 * 3600,
            workouts: [],
            restingHrHint: 50.0,
            daytimeHrRef: 68.0,
            existingNaps: [],
            autoDetectionEnabled: true,
            requireConfirmation: true,
            calendar: cal
        )
        XCTAssertTrue(vetoed.isEmpty, "Watch steps during candidate window must veto false nap detection")

        // 3. Dismissed nap stays dismissed across re-reconciliations (never nags again!)
        var dismissedNap = nap
        dismissedNap.status = .dismissed
        let afterDismiss = NapDetectionEngine.detectAndReconcileNaps(
            dateIso: iso,
            watchRaw: nil,
            whoopDayBins: bins,
            primarySleepStartEpoch: dayStart - 3600,
            primarySleepEndEpoch: dayStart + 7 * 3600,
            workouts: [],
            restingHrHint: 50.0,
            daytimeHrRef: 68.0,
            existingNaps: [dismissedNap],
            autoDetectionEnabled: true,
            requireConfirmation: true,
            calendar: cal
        )
        XCTAssertEqual(afterDismiss.count, 1)
        XCTAssertEqual(afterDismiss.first?.status, .dismissed)
    }

    func testM1DualSensorNapDeduplicationAndWatchInferredTier3() throws {
        let cal = utcCalendar
        let iso = "2026-12-06"
        let dayDt = try XCTUnwrap(AppFormatters.parseIsoDay(iso, calendar: cal))
        let dayStart = Int64(cal.startOfDay(for: dayDt).timeIntervalSince1970)
        let napStart = dayStart + 15 * 3600
        let napEnd = napStart + 35 * 60

        // Both Apple Watch HealthKit AND WHOOP BLE record overlapping 15:00-15:35 nap
        let watchRaw = WatchRawDaySnapshot(
            dateIso: iso,
            capturedAtEpoch: Double(dayStart + 18 * 3600),
            healthKitNaps: [
                WatchRawNapSpan(startEpochSec: napStart, endEpochSec: napEnd, asleepMinutes: 35, sourceName: "Apple Watch")
            ],
            stepBuckets5m: [:]
        )
        var whoopBins: [WhoopBleFiveMinBin] = []
        for m in stride(from: 10 * 60, to: 14 * 60, by: 5) {
            whoopBins.append(makeWhoopBin(dayStartEp: dayStart, minute: m, bpm: 70, motion: 0.08))
        }
        for m in stride(from: 15 * 60, to: 15 * 60 + 35, by: 5) {
            whoopBins.append(makeWhoopBin(dayStartEp: dayStart, minute: m, bpm: 51, rmssd: 72, rrBeats: 210, motion: 0.012))
        }

        let fusedNaps = NapDetectionEngine.detectAndReconcileNaps(
            dateIso: iso,
            watchRaw: watchRaw,
            whoopDayBins: whoopBins,
            primarySleepStartEpoch: dayStart - 3600,
            primarySleepEndEpoch: dayStart + 7 * 3600,
            workouts: [],
            restingHrHint: 50.0,
            daytimeHrRef: 70.0,
            existingNaps: [],
            autoDetectionEnabled: true,
            requireConfirmation: true,
            calendar: cal
        )
        XCTAssertEqual(fusedNaps.count, 1, "Overlapping Watch + WHOOP nap must fuse into ONE Dual Fusion session, never double-counted")
        XCTAssertEqual(fusedNaps.first?.source, .dualFusion)
        XCTAssertGreaterThanOrEqual(fusedNaps.first?.confidencePct ?? 0, 90)

        // Tier 3 Watch-only inferred nap (no HealthKit nap, no WHOOP bins: pure HR dip + 0 steps + basal kcal)
        var watchHr: [TimedBiometricPoint] = []
        var watchSteps: [Int: Int] = [:]
        var watchKcal: [Int: Double] = [:]
        for m in stride(from: 10 * 60, to: 13 * 60, by: 5) {
            watchHr.append(TimedBiometricPoint(minuteOfDay: m, value: 72.0, epochSec: dayStart + Int64(m * 60)))
            watchSteps[m / 5] = 45
            watchKcal[m / 5] = 8.0
        }
        for m in stride(from: 14 * 60, to: 14 * 60 + 40, by: 5) {
            watchHr.append(TimedBiometricPoint(minuteOfDay: m, value: 52.0, epochSec: dayStart + Int64(m * 60)))
            watchSteps[m / 5] = 0
            watchKcal[m / 5] = 0.2
        }
        let watchOnlyRaw = WatchRawDaySnapshot(
            dateIso: iso,
            capturedAtEpoch: Double(dayStart + 18 * 3600),
            restingHrBpm: 51.0,
            intradayHr5m: watchHr,
            stepBuckets5m: watchSteps,
            activeKcalBuckets5m: watchKcal
        )
        let inferred = NapDetectionEngine.detectAndReconcileNaps(
            dateIso: iso,
            watchRaw: watchOnlyRaw,
            whoopDayBins: [],
            primarySleepStartEpoch: dayStart - 3600,
            primarySleepEndEpoch: dayStart + 7 * 3600,
            workouts: [],
            restingHrHint: 51.0,
            daytimeHrRef: 72.0,
            existingNaps: [],
            autoDetectionEnabled: true,
            requireConfirmation: true,
            calendar: cal
        )
        XCTAssertEqual(inferred.count, 1, "Watch-only Tier 3 quiet HR dip + 0 steps should infer a candidate nap")
        XCTAssertEqual(inferred.first?.source, .watchInferred)
        XCTAssertEqual(inferred.first?.status, .pendingConfirmation)
    }

    // MARK: - M2: Bulletproof Immutable Dual-Sensor Fusion (Morning Bug, Commutativity, Idempotence, Mode Switching)

    func testM2MorningAppleHealthBugFixedCommutativeIdempotentAndLossless() throws {
        let cal = utcCalendar
        let prevIso = "2026-12-07"
        let wakeIso = "2026-12-08"
        let prevDt = try XCTUnwrap(AppFormatters.parseIsoDay(prevIso, calendar: cal))
        let wakeDt = try XCTUnwrap(AppFormatters.parseIsoDay(wakeIso, calendar: cal))
        let prevStart = Int64(cal.startOfDay(for: prevDt).timeIntervalSince1970)
        let wakeStart = Int64(cal.startOfDay(for: wakeDt).timeIntervalSince1970)

        // Build complete WHOOP overnight cache (23:00 -> 07:00, 8h): HRV ~78 ms, RHR ~49 bpm
        var prevBins: [Int: WhoopBleFiveMinBin] = [:]
        var wakeBins: [Int: WhoopBleFiveMinBin] = [:]
        for m in stride(from: 23 * 60, to: 24 * 60, by: 5) {
            prevBins[m] = makeWhoopBin(dayStartEp: prevStart, minute: m, bpm: 50, rmssd: 76, rrBeats: 240, motion: 0.01, rsaResp: 14.2)
        }
        for m in stride(from: 0, to: 7 * 60, by: 5) {
            let isLateSws = (m >= 4 * 60 && m < 4 * 60 + 20)
            wakeBins[m] = makeWhoopBin(
                dayStartEp: wakeStart,
                minute: m,
                bpm: isLateSws ? 48 : 50,
                rmssd: isLateSws ? 82 : 76,
                rrBeats: 240,
                motion: 0.01,
                rsaResp: 14.3
            )
        }
        for m in stride(from: 8 * 60, to: 12 * 60, by: 5) {
            wakeBins[m] = makeWhoopBin(dayStartEp: wakeStart, minute: m, bpm: 68, rmssd: 48, rrBeats: 220, motion: 0.09)
        }
        let whoopCache: [String: WhoopBleDailySensorCache] = [
            prevIso: WhoopBleDailySensorCache(dateIso: prevIso, deviceFamilyRaw: "whoop4", binsByMinute: prevBins, lastUpdatedEpoch: wakeStart),
            wakeIso: WhoopBleDailySensorCache(dateIso: wakeIso, deviceFamilyRaw: "whoop4", binsByMinute: wakeBins, lastUpdatedEpoch: wakeStart + 12 * 3600)
        ]

        // Build Apple Watch HealthKit snapshot arriving AFTER waking up (e.g. user opens Apple Health):
        // Watch reports DIFFERENT HRV (54 ms), DIFFERENT RHR (56 bpm), and a short 10-min final Deep block (only 2 bins!)
        let slStart = prevStart + 23 * 3600 + 5 * 60
        let slEnd = wakeStart + 7 * 3600
        let watchSleep = SleepSessionDetail(
            startEpochSec: slStart,
            endEpochSec: slEnd,
            startTimeLabel: "23:05",
            endTimeLabel: "07:00",
            sourceName: "Apple Watch",
            awakeSeconds: 20 * 60,
            remSeconds: 110 * 60,
            coreSeconds: 265 * 60,
            deepSeconds: 80 * 60,
            efficiencyPct: 96,
            stages: [
                SleepStageBlock(id: "s1", stage: .deep, startEpochSec: wakeStart + 3600, endEpochSec: wakeStart + 3600 + 70 * 60),
                SleepStageBlock(id: "s2", stage: .core, startEpochSec: wakeStart + 2 * 3600 + 10 * 60, endEpochSec: wakeStart + 4 * 3600),
                // Only 10 min (2 bins) in final SWS block — previously starved RHR (< 3 bins) and dropped to Watch!
                SleepStageBlock(id: "s3", stage: .deep, startEpochSec: wakeStart + 4 * 3600, endEpochSec: wakeStart + 4 * 3600 + 10 * 60),
                SleepStageBlock(id: "s4", stage: .rem, startEpochSec: wakeStart + 4 * 3600 + 10 * 60, endEpochSec: wakeStart + 6 * 3600),
                SleepStageBlock(id: "s5", stage: .core, startEpochSec: wakeStart + 6 * 3600, endEpochSec: slEnd)
            ]
        )
        let watchRaw = WatchRawDaySnapshot(
            dateIso: wakeIso,
            capturedAtEpoch: Double(wakeStart + 8 * 3600),
            asleepMinutes: 455,
            inBedMinutes: 475,
            deepMinutes: 80,
            remMinutes: 110,
            coreMinutes: 265,
            awakeMinutes: 20,
            sleepSession: watchSleep,
            hrvMs: 54.0,
            hrvMethodLabel: "Apple Watch SDNN",
            hrvSampleCount: 4,
            restingHrBpm: 56.0,
            spo2Percent: 98.0,
            wristTempAbsoluteC: 36.4,
            stepsCount: 6420
        )

        let profile = UserPhysiologyProfile(ageYears: 29, sex: .male, weightKg: 75, heightCm: 178)

        // SCENARIO A: `.whoopPrimary` — Morning WHOOP readout BEFORE vs AFTER opening Apple Health!
        let cfgWhoopPrimary = DualSensorFusionEngine.ReconcileConfig(
            profile: profile, fusionMode: .whoopPrimary, hrvMethod: .whoop, calendar: cal
        )
        let morningWhoopOnly = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [:],
            whoopCacheByDate: whoopCache,
            existingHistory: [:],
            config: cfgWhoopPrimary
        )
        let afterHealthOpenWhoopPrimary = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw],
            whoopCacheByDate: whoopCache,
            existingHistory: morningWhoopOnly,
            config: cfgWhoopPrimary
        )
        let beforeW = try XCTUnwrap(morningWhoopOnly[wakeIso])
        let afterW = try XCTUnwrap(afterHealthOpenWhoopPrimary[wakeIso])
        XCTAssertEqual(afterW.hrvMs ?? 0, beforeW.hrvMs ?? 0, accuracy: 0.01, "WHOOP Primary HRV MUST NOT change when Apple Health opens")
        XCTAssertEqual(afterW.restingHrBpm ?? 0, beforeW.restingHrBpm ?? 0, accuracy: 0.01, "WHOOP Primary RHR MUST NOT change when Apple Health opens")
        XCTAssertEqual(afterW.asleepMinutes, beforeW.asleepMinutes, "WHOOP Primary Sleep MUST stay locked to WHOOP")
        XCTAssertEqual(afterW.recoveryPct, beforeW.recoveryPct, "WHOOP Primary Recovery MUST have 0 drift when Apple Health opens")
        XCTAssertEqual(afterW.spo2Percent, 98.0, "Apple Watch SpO2 complement must still enrich WHOOP Primary")
        XCTAssertEqual(afterW.stepsCount, 6420, "Apple Watch steps complement must still enrich WHOOP Primary")

        // SCENARIO B: `.autoBestOfBoth` (User's confirmed preference!) — Sleep from Apple Watch, HRV & RHR 100% locked to WHOOP!
        let cfgAuto = DualSensorFusionEngine.ReconcileConfig(
            profile: profile, fusionMode: .autoBestOfBoth, hrvMethod: .whoop, calendar: cal
        )
        let orderWhoopThenWatch = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw],
            whoopCacheByDate: whoopCache,
            existingHistory: morningWhoopOnly,
            config: cfgAuto
        )
        let watchOnlyFirst = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw],
            whoopCacheByDate: [:],
            existingHistory: [:],
            config: cfgAuto
        )
        let orderWatchThenWhoop = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw],
            whoopCacheByDate: whoopCache,
            existingHistory: watchOnlyFirst,
            config: cfgAuto
        )
        let a1 = try XCTUnwrap(orderWhoopThenWatch[wakeIso])
        let a2 = try XCTUnwrap(orderWatchThenWhoop[wakeIso])

        // Sleep comes from Apple Watch; HRV & RHR stay 100% locked to WHOOP (NEVER 54 ms / 56 bpm!)
        XCTAssertEqual(a1.sleepSourceLabel, "Apple Watch")
        XCTAssertEqual(a1.asleepMinutes, 455)
        XCTAssertEqual(a1.deepMinutes, 80)
        XCTAssertEqual(a1.remMinutes, 110)
        XCTAssertEqual(a1.hrvSourceDeviceLabel, "WHOOP 4.0 BLE")
        XCTAssertGreaterThan(a1.hrvMs ?? 0, 74.0, "Auto mode MUST keep WHOOP HRV even when final Watch SWS block only has 2 bins")
        XCTAssertLessThan(a1.restingHrBpm ?? 99, 51.5, "Decoupled WHOOP RHR MUST NEVER fall back to Apple Watch 56 bpm")
        XCTAssertNotNil(a1.fusionProvenance)
        XCTAssertEqual(a1.fusionProvenance?.sleepSource, "Apple Watch")

        // Exact Commutativity: WHOOP->Watch == Watch->WHOOP
        XCTAssertEqual(a1.asleepMinutes, a2.asleepMinutes)
        XCTAssertEqual(a1.hrvMs ?? 0, a2.hrvMs ?? 0, accuracy: 0.01)
        XCTAssertEqual(a1.restingHrBpm ?? 0, a2.restingHrBpm ?? 0, accuracy: 0.01)
        XCTAssertEqual(a1.recoveryPct, a2.recoveryPct)

        // Exact Idempotence across repeated Apple Health syncs
        var repeated = orderWhoopThenWatch
        for _ in 0..<5 {
            repeated = DualSensorFusionEngine.reconcileHistory(
                watchRawByDate: [wakeIso: watchRaw],
                whoopCacheByDate: whoopCache,
                existingHistory: repeated,
                config: cfgAuto
            )
        }
        let a5 = try XCTUnwrap(repeated[wakeIso])
        XCTAssertEqual(a5.hrvMs ?? 0, a1.hrvMs ?? 0, accuracy: 0.001)
        XCTAssertEqual(a5.restingHrBpm ?? 0, a1.restingHrBpm ?? 0, accuracy: 0.001)
        XCTAssertEqual(a5.recoveryPct, a1.recoveryPct)
        XCTAssertEqual(a5.energyPercent, a1.energyPercent)

        // Non-regressive partial Watch snapshot (e.g. locked screen returns only steps, nil sleep/HRV) NEVER wipes Watch sleep!
        let partialBurst = WatchRawDaySnapshot(
            dateIso: wakeIso,
            capturedAtEpoch: Double(wakeStart + 9 * 3600),
            stepsCount: 7100
        )
        let mergedRaw = WatchRawDaySnapshot.mergeNonRegressively(existing: watchRaw, incoming: partialBurst)
        XCTAssertEqual(mergedRaw.asleepMinutes, 455, "Partial HealthKit burst must NEVER erase captured Watch sleep")
        XCTAssertEqual(mergedRaw.hrvMs, 54.0, "Partial HealthKit burst must NEVER erase captured Watch HRV")
        XCTAssertEqual(mergedRaw.stepsCount, 7100, "Newer higher steps must update cleanly")

        // Lossless offline mode switching round-trip: .whoopPrimary -> .appleWatchPrimary -> .autoBestOfBoth -> .whoopPrimary
        let cfgWatch = DualSensorFusionEngine.ReconcileConfig(profile: profile, fusionMode: .appleWatchPrimary, hrvMethod: .bevel, calendar: cal)
        let switchedWatch = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw], whoopCacheByDate: whoopCache, existingHistory: afterHealthOpenWhoopPrimary, config: cfgWatch
        )
        XCTAssertEqual(switchedWatch[wakeIso]?.hrvMs, 54.0)
        XCTAssertEqual(switchedWatch[wakeIso]?.restingHrBpm, 56.0)

        let backToWhoop = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw], whoopCacheByDate: whoopCache, existingHistory: switchedWatch, config: cfgWhoopPrimary
        )
        XCTAssertEqual(backToWhoop[wakeIso]?.hrvMs ?? 0, afterW.hrvMs ?? 0, accuracy: 0.01)
        XCTAssertEqual(backToWhoop[wakeIso]?.restingHrBpm ?? 0, afterW.restingHrBpm ?? 0, accuracy: 0.01)
        XCTAssertEqual(backToWhoop[wakeIso]?.asleepMinutes, afterW.asleepMinutes)
    }

    // MARK: - M3: Real Calibrated Stress v3 & Body Battery v3 (Bevel / Firstbeat Parity)

    func testM3CalibratedStressAndRealisticEndOfDayBodyBattery() throws {
        let dayStart: Int64 = 1_765_000_000

        // 1. Winsorized Baevsky SI (P95 - P05) resists a single ectopic outlier beat
        var cleanRr = Array(repeating: 950.0, count: 80)
        for i in cleanRr.indices { cleanRr[i] += Double((i % 5) - 2) * 18.0 }
        var withOutlier = cleanRr
        withOutlier[0] = 1480.0 // single artifact beat
        let siClean = try XCTUnwrap(WhoopPhysiologyEngine.computeBaevskyStressIndex(cleanRrMs: cleanRr))
        let siOutlier = try XCTUnwrap(WhoopPhysiologyEngine.computeBaevskyStressIndex(cleanRrMs: withOutlier))
        XCTAssertEqual(siClean, siOutlier, accuracy: siClean * 0.25, "Winsorized P95-P05 Baevsky SI must stay stable against 1 ectopic beat")

        // 2. Seated mental stress (calm 66 bpm HR + dropped daytime RMSSD -1.6 sigma) elevates stress via additive vagal axis
        let t1100 = dayStart + 11 * 3600
        let calmSeatedHr: [(Int64, Int, Double)] = [(t1100, 11 * 60, 66.0)]
        let stressedVagal = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: calmSeatedHr,
            rhrRef: 52.0,
            maxHr: 190.0,
            hrvFactor: 1.0,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            daytimeHrvSamples: [(t1100, 26.0)],
            daytimeLnHrvBaselineMean: log(52.0),
            method: .bevel,
            daytimeLnHrvSigma: 0.35
        ).first?.value ?? 0
        let relaxedVagal = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: calmSeatedHr,
            rhrRef: 52.0,
            maxHr: 190.0,
            hrvFactor: 1.0,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            daytimeHrvSamples: [(t1100, 74.0)],
            daytimeLnHrvBaselineMean: log(52.0),
            method: .bevel,
            daytimeLnHrvSigma: 0.35
        ).first?.value ?? 0
        XCTAssertGreaterThan(stressedVagal, 42.0, "Additive vagal withdrawal must surface real mental stress even at 66 bpm")
        XCTAssertGreaterThan(stressedVagal, relaxedVagal + 15.0)

        // 3. Brisk walk (105 bpm + 300 steps/5m) reads realistic moderate stress (35..65) AND drains Body Battery (never recharges!)
        var walkHr: [(Int64, Int, Double)] = []
        var walkSteps: [Int: Int] = [:]
        for m in stride(from: 10 * 60, to: 11 * 60, by: 5) {
            walkHr.append((dayStart + Int64(m * 60), m, 105.0))
            walkSteps[m / 5] = 300
        }
        let walkStress = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: walkHr,
            rhrRef: 52.0,
            maxHr: 190.0,
            hrvFactor: 1.0,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            stepBuckets5m: walkSteps,
            method: .bevel
        )
        let avgWalkStress = walkStress.map(\.value).reduce(0, +) / Double(max(walkStress.count, 1))
        XCTAssertGreaterThanOrEqual(avgWalkStress, 35.0, "Brisk walking must NOT drop to fake rest (< 35)")
        XCTAssertLessThanOrEqual(avgWalkStress, 65.0)

        let walkEnergy = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
            stressSamples: walkStress,
            startingEnergy: 80.0,
            recoveryPct: 80,
            sleepPct: 82,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            dayStartEpoch: dayStart,
            stepBuckets5m: walkSteps
        )
        XCTAssertLessThan(walkEnergy.last?.value ?? 99, 77.5, "1 hour of brisk walking MUST drain Body Battery, never recharge it")

        // 4. Full-day 3 archetypes (07:30 -> 23:30) produce Bevel-realistic bedtime Body Battery (no longer ending at 75–85%!)
        func runFullDay(awakeStressVal: Double, stepsPer5m: Int, workoutStrain: Int?) -> Double {
            var sPts: [TimedBiometricPoint] = []
            var stepMap: [Int: Int] = [:]
            for m in stride(from: 7 * 60 + 30, through: 23 * 60 + 30, by: 5) {
                let isWk = workoutStrain != nil && (m >= 18 * 60 && m < 19 * 60)
                sPts.append(TimedBiometricPoint(minuteOfDay: m, value: isWk ? 82.0 : awakeStressVal, epochSec: dayStart + Int64(m * 60), isWorkout: isWk))
                if !isWk && stepsPer5m > 0 { stepMap[m / 5] = stepsPer5m }
            }
            let wkSpans: [(span: ClosedRange<Int64>, strainPct: Int)] = workoutStrain.map {
                [((dayStart + 18 * 3600)...(dayStart + 19 * 3600), $0)]
            } ?? []
            let curve = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
                stressSamples: sPts,
                startingEnergy: 88.0,
                recoveryPct: 82,
                sleepPct: 84,
                sleepStartEpoch: nil,
                sleepEndEpoch: nil,
                dayStartEpoch: dayStart,
                workoutLoadSpans: wkSpans,
                stepBuckets5m: stepMap
            )
            return curve.last?.value ?? 100.0
        }

        let calmDeskBedtime = runFullDay(awakeStressVal: 26.0, stepsPer5m: 25, workoutStrain: nil)
        let normalWorkoutBedtime = runFullDay(awakeStressVal: 36.0, stepsPer5m: 45, workoutStrain: 58)
        let hardDayBedtime = runFullDay(awakeStressVal: 54.0, stepsPer5m: 55, workoutStrain: 84)

        XCTAssertLessThanOrEqual(calmDeskBedtime, 52.0, "Even a calm 16h desk day must spend realistic homeostatic energy by 23:30")
        XCTAssertGreaterThanOrEqual(calmDeskBedtime, 20.0)
        XCTAssertLessThan(normalWorkoutBedtime, calmDeskBedtime - 10.0)
        XCTAssertLessThanOrEqual(normalWorkoutBedtime, 34.0)
        XCTAssertLessThan(hardDayBedtime, normalWorkoutBedtime - 5.0)
        XCTAssertGreaterThanOrEqual(hardDayBedtime, 5.0)

        // 5. Elevated nocturnal stress (alcohol/late meal: HR +14 bpm above RHR) breaks old 26 cap and reduces sleep recharge
        let sleepS = dayStart
        let sleepE = dayStart + 7 * 3600
        var calmSleepHr: [(Int64, Int, Double)] = []
        var alcoholSleepHr: [(Int64, Int, Double)] = []
        for m in stride(from: 0, to: 7 * 60, by: 5) {
            calmSleepHr.append((dayStart + Int64(m * 60), m, 51.0))
            alcoholSleepHr.append((dayStart + Int64(m * 60), m, 66.0))
        }
        let calmSleepStress = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: calmSleepHr, rhrRef: 50.0, maxHr: 190.0, hrvFactor: 1.0,
            sleepStartEpoch: sleepS, sleepEndEpoch: sleepE
        )
        let alcoholSleepStress = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: alcoholSleepHr, rhrRef: 50.0, maxHr: 190.0, hrvFactor: 1.18,
            sleepStartEpoch: sleepS, sleepEndEpoch: sleepE
        )
        let avgAlcSleepStress = alcoholSleepStress.map(\.value).reduce(0, +) / Double(alcoholSleepStress.count)
        XCTAssertGreaterThan(avgAlcSleepStress, 30.0, "Elevated nocturnal HR must exceed old artificial 26 ceiling")

        let calmWakeEnergy = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
            stressSamples: calmSleepStress, startingEnergy: 20.0, recoveryPct: 80, sleepPct: 82,
            sleepStartEpoch: sleepS, sleepEndEpoch: sleepE, dayStartEpoch: dayStart
        ).last?.value ?? 0
        let alcWakeEnergy = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
            stressSamples: alcoholSleepStress, startingEnergy: 20.0, recoveryPct: 80, sleepPct: 82,
            sleepStartEpoch: sleepS, sleepEndEpoch: sleepE, dayStartEpoch: dayStart
        ).last?.value ?? 0
        XCTAssertGreaterThan(calmWakeEnergy, alcWakeEnergy + 5.0, "High nocturnal stress must blunt overnight Body Battery recharge")
    }

    // MARK: - M4: AI Coach Conscious Memory (Filter, Dedup, Resolve, TTL, Ranking & Persistence)

    func testM4ConsciousMemoryFilterDedupResolveTTLAndRanking() throws {
        // 1. Instant zero-token anti-noise filter
        XCTAssertFalse(CoachConsciousnessEngine.shouldDistill(userPrompt: "hola"))
        XCTAssertFalse(CoachConsciousnessEngine.shouldDistill(userPrompt: "gracias!"))
        XCTAssertFalse(CoachConsciousnessEngine.shouldDistill(userPrompt: "qué tal mi sueño hoy?"))
        XCTAssertTrue(CoachConsciousnessEngine.shouldDistill(userPrompt: "Me duele la rodilla derecha al correr y estoy preparando una media maratón en octubre"))
        XCTAssertTrue(CoachConsciousnessEngine.shouldDistill(userPrompt: "Soy intolerante a la lactosa y esta semana estoy con catarro"))

        let nowEp: Double = 1_765_000_000

        // 2. Apply operations: add permanent + temporary + Jaccard dedup + resolve contradiction
        let op1 = CoachMemoryOperation(
            action: .add,
            content: "Dolor en rodilla derecha al correr",
            category: .healthInjury,
            importance: .high,
            ttlDays: nil,
            matchText: nil
        )
        let op2 = CoachMemoryOperation(
            action: .add,
            content: "Resfriado leve esta semana",
            category: .temporaryContext,
            importance: .normal,
            ttlDays: 7,
            matchText: nil
        )
        let firstPass = CoachConsciousnessEngine.applyOperations([op1, op2], to: [], threadId: "t1", autoSave: true, nowEpoch: nowEp)
        XCTAssertEqual(firstPass.memories.count, 2)
        XCTAssertEqual(firstPass.events.count, 2)
        XCTAssertEqual(firstPass.events.first?.kind, .added)

        // Near-duplicate must update existing instead of creating duplicate row
        let dupOp = CoachMemoryOperation(
            action: .add,
            content: "Dolor en rodilla derecha al correr en bajadas",
            category: .healthInjury,
            importance: .high,
            ttlDays: nil,
            matchText: nil
        )
        let afterDup = CoachConsciousnessEngine.applyOperations([dupOp], to: firstPass.memories, threadId: "t2", autoSave: true, nowEpoch: nowEp + 3600)
        XCTAssertEqual(afterDup.memories.filter { !$0.isArchived }.count, 2, "Similar memory must merge/update rather than duplicate")

        // Resolve archives the knee injury cleanly
        let resolveOp = CoachMemoryOperation(
            action: .resolve,
            content: "Rodilla derecha recuperada",
            category: .healthInjury,
            importance: .normal,
            ttlDays: nil,
            matchText: "rodilla derecha"
        )
        let afterResolve = CoachConsciousnessEngine.applyOperations([resolveOp], to: afterDup.memories, threadId: "t3", autoSave: true, nowEpoch: nowEp + 7200)
        XCTAssertEqual(afterResolve.memories.filter { !$0.isArchived }.count, 1)
        XCTAssertEqual(afterResolve.events.first?.kind, .resolved)

        // 3. Automatic TTL expiration archives expired temporary memory while preserving pinned ones
        var pinnedTemp = CoachMemoryRecord(
            content: "Viaje largo fijado",
            category: .temporaryContext,
            importance: .high,
            origin: .userManual,
            createdAtEpoch: nowEp,
            updatedAtEpoch: nowEp,
            expiresAtEpoch: nowEp + 3 * 86_400,
            isPinned: true
        )
        pinnedTemp.isPinned = true
        let listBeforeExpire = afterResolve.memories + [pinnedTemp]
        let pruned = CoachConsciousnessEngine.pruneAndExpire(memories: listBeforeExpire, nowEpoch: nowEp + 10 * 86_400)
        XCTAssertTrue(pruned.changed)
        XCTAssertTrue(pruned.memories.first(where: { $0.content.contains("Resfriado") })?.isArchived == true, "Expired temporary memory must auto-archive")
        XCTAssertTrue(pruned.memories.first(where: { $0.content.contains("Viaje largo fijado") })?.isArchived == false, "Pinned memory must never auto-expire")

        // 4. Context ranking prioritizes relevant categories & keywords
        let memAllergy = CoachMemoryRecord(content: "Intolerante a la lactosa y sin gluten", category: .nutrition, importance: .critical, updatedAtEpoch: nowEp)
        let memRun = CoachMemoryRecord(content: "Prepara maratón de Valencia", category: .goals, importance: .high, updatedAtEpoch: nowEp)
        let memCoach = CoachMemoryRecord(content: "Prefiere respuestas directas", category: .coachPreferences, importance: .normal, updatedAtEpoch: nowEp)
        let rankedFood = CoachConsciousnessEngine.rankForContext(
            memories: [memCoach, memRun, memAllergy],
            query: "qué desayuno rico en proteína sin lactosa?",
            section: .diario,
            maxCount: 2,
            nowEpoch: nowEp
        )
        XCTAssertEqual(rankedFood.count, 2)
        XCTAssertEqual(rankedFood.first?.id, memAllergy.id, "Nutrition allergy matching query must rank #1")
    }

    @MainActor
    func testM1ToM4CloudMergeAndSqliteWalPersistence() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_m1m4_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let iso = "2026-12-08"
        let localNap = NapSessionRecord(
            id: "nap_1", startEpochSec: 1_765_054_000, endEpochSec: 1_765_056_100,
            durationMinutes: 35, source: .whoopBLE, confidencePct: 88, status: .dismissed
        )
        let remoteNap = NapSessionRecord(
            id: "nap_1", startEpochSec: 1_765_054_000, endEpochSec: 1_765_056_100,
            durationMinutes: 35, source: .whoopBLE, confidencePct: 88, status: .pendingConfirmation
        )
        let localMem = CoachMemoryRecord(id: "m1", content: "Sin lactosa", category: .nutrition, importance: .high, updatedAtEpoch: 2000)
        let remoteMem = CoachMemoryRecord(id: "m2", content: "Entreno fuerza 4 días", category: .training, importance: .high, updatedAtEpoch: 2500)
        let epLocal = CoachEpisodeSummary(id: "th1", dateIso: iso, summary: "Plan de semana de descarga", topics: [.training], updatedAtEpoch: 2000)
        let rawLocal = WatchRawDaySnapshot(dateIso: iso, capturedAtEpoch: 2000, asleepMinutes: 440, hrvMs: 60, stepsCount: 5000)
        let rawRemote = WatchRawDaySnapshot(dateIso: iso, capturedAtEpoch: 2600, stepsCount: 8200)

        let localUrl = tmpDir.appendingPathComponent("local.json")
        let localStore = ImprovingStore(persistenceURL: localUrl)
        localStore.hasImportedOrPairedRealData = true
        localStore.realHistory[iso] = RealBiometricDaySummary(dateIso: iso, napSessions: [localNap])
        localStore.watchRawByDate[iso] = rawLocal
        localStore.watchRawRevision &+= 1
        localStore.coachMemories = [localMem]
        localStore.coachEpisodes = [epLocal]
        localStore.coachAutoMemoryMode = .automatic
        localStore.physiologyCalibrationVersion = ImprovingStore.currentPhysiologyCalibrationVersion
        localStore.persistState(immediate: true)

        // 1. SQLite WAL cold-boot persistence round-trip preserves watch_raw_days, napSessions, coachMemories & coachEpisodes!
        let reloadedStore = ImprovingStore(persistenceURL: localUrl)
        XCTAssertEqual(reloadedStore.watchRawByDate[iso]?.asleepMinutes, 440)
        XCTAssertEqual(reloadedStore.realHistory[iso]?.napSessions?.first?.status, .dismissed)
        XCTAssertEqual(reloadedStore.coachMemories.count, 1)
        XCTAssertEqual(reloadedStore.coachMemories.first?.content, "Sin lactosa")
        XCTAssertEqual(reloadedStore.coachEpisodes.count, 1)
        XCTAssertEqual(reloadedStore.coachAutoMemoryMode, .automatic)

        // 2. Encrypted iCloud merge preserves dismissed nap status, non-regressive WatchRaw, and both memory records!
        let remoteStore = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("remote.json"))
        remoteStore.hasImportedOrPairedRealData = true
        remoteStore.realHistory[iso] = RealBiometricDaySummary(dateIso: iso, napSessions: [remoteNap])
        remoteStore.watchRawByDate[iso] = rawRemote
        remoteStore.coachMemories = [remoteMem]
        remoteStore.coachEpisodes = []

        let merged = ImprovingCloudBackupService.mergeSnapshots(
            local: localStore.buildPersistedSnapshot(),
            remote: remoteStore.buildPersistedSnapshot()
        )
        XCTAssertEqual(merged.realHistory[iso]?.napSessions?.first?.status, .dismissed)
        XCTAssertEqual(merged.watchRawByDate?[iso]?.asleepMinutes, 440)
        XCTAssertEqual(merged.watchRawByDate?[iso]?.stepsCount, 8200)
        XCTAssertEqual(merged.coachMemories?.count, 2)
        XCTAssertEqual(merged.coachEpisodes?.count, 1)
    }

    // MARK: - Follow-up Improvements (#2 Message Deletion, #3 Auto-New Chat, #4 Post-Workout Notification, #5 Tap Routing, #6 Auto Wear Mode)

    @MainActor
    func testMessageDeletionAndAutoNewChatPreservesPriorThread() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_chat_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))
        let m1 = CoachChatMessage(id: "u1", isUser: true, text: "¿Cómo fue mi sueño?", timestampLabel: "09:00", isSuggestionChip: false)
        let m2 = CoachChatMessage(id: "a1", isUser: false, text: "Dormiste 7h 45m con buena VFC.", timestampLabel: "09:00", isSuggestionChip: false)
        store.coachMessages = [m1, m2]

        // 1. Auto-new chat from bottom bar MUST archive current conversation before starting fresh
        store.startNewCleanChat()
        XCTAssertTrue(store.coachMessages.isEmpty)
        XCTAssertNil(store.activeCoachThreadId)
        XCTAssertEqual(store.coachThreads.count, 1, "Prior conversation must be preserved in coachThreads")
        XCTAssertEqual(store.coachThreads.first?.messages.count, 2)

        // 2. Delete individual messages cleanly
        store.coachMessages = [m1, m2]
        store.deleteCoachMessage(id: "a1")
        XCTAssertEqual(store.coachMessages.map(\.id), ["u1"])

        store.deleteCoachMessage(id: "u1")
        XCTAssertTrue(store.coachMessages.isEmpty)

        // 3. Dismiss 4h coaching card for current slot
        XCTAssertFalse(store.isCoachingMessageDismissed(for: .hoy))
        store.dismissCoachingMessage(for: .hoy)
        XCTAssertTrue(store.isCoachingMessageDismissed(for: .hoy))
    }

    @MainActor
    func testNotificationColdLaunchBufferingAndWorkoutDeepLinkRouting() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_notif_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))
        let iso = "2026-12-08"
        let wk = EffortEventItem(
            id: "wk_run_42",
            title: "Carrera en exterior",
            timeRange: "18:00 - 18:45",
            durationMin: 45,
            avgHrBpm: 158,
            strainScore: 13.4,
            strainPct: 48,
            categoryLabel: "Carrera",
            kcal: 540,
            distanceKm: 8.5,
            dateIso: iso,
            startEpochSec: 1_765_216_800
        )
        store.hasImportedOrPairedRealData = true
        store.realHistory[iso] = RealBiometricDaySummary(dateIso: iso, workouts: [wk])

        LocalNotificationManager.shared.clearPendingLaunchRoute()
        LocalNotificationManager.shared.handleNotificationResponsePayload(
            actionId: UNNotificationDefaultActionIdentifier,
            route: "workout:wk_run_42",
            workoutId: "wk_run_42",
            napId: nil,
            dateIso: iso,
            targetStore: store
        )

        XCTAssertEqual(store.pendingDeepLinkRoute?.destination, .workoutDetail)
        XCTAssertEqual(store.pendingDeepLinkRoute?.workoutId, "wk_run_42")
        XCTAssertEqual(store.pendingDeepLinkRoute?.dateIso, iso)

        // Cold-launch buffer must hold route until consumed once
        let consumed = LocalNotificationManager.shared.consumePendingLaunchRoute()
        XCTAssertEqual(consumed?.route, "workout:wk_run_42")
        XCTAssertEqual(consumed?.dateIso, iso)
        XCTAssertNil(LocalNotificationManager.shared.consumePendingLaunchRoute())

        // Workout lookup selects exact workout and date
        XCTAssertTrue(store.selectWorkoutById("wk_run_42", preferredDateIso: iso))
        XCTAssertEqual(store.selectedWorkoutItem?.id, "wk_run_42")
    }

    func testPersonalizedPostWorkoutNotificationCopyAndCrossSourceDeduplication() {
        let now = Date(timeIntervalSince1970: 1_765_220_400) // 19:00 UTC
        let nowEp = Int64(now.timeIntervalSince1970)
        let iso = "2026-12-08"

        let freshWatchStrength = EffortEventItem(
            id: "watch_str_1",
            title: "Fuerza Tren Superior",
            timeRange: "18:05 - 18:55",
            durationMin: 50,
            avgHrBpm: 132,
            strainScore: 11.2,
            strainPct: 38,
            categoryLabel: "Fuerza",
            kcal: 380,
            dateIso: iso,
            startEpochSec: nowEp - 55 * 60,
            totalSets: 16
        )
        let duplicateHealthKitCopy = EffortEventItem(
            id: "hk_uuid_999",
            title: "Entrenamiento de fuerza",
            timeRange: "18:06 - 18:56",
            durationMin: 50,
            avgHrBpm: 132,
            strainScore: 11.2,
            strainPct: 38,
            categoryLabel: "Fuerza",
            kcal: 380,
            dateIso: iso,
            startEpochSec: nowEp - 54 * 60
        )
        let oldMorningRun = EffortEventItem(
            id: "wk_old_morning",
            title: "Carrera",
            timeRange: "08:00 - 08:40",
            durationMin: 40,
            avgHrBpm: 150,
            strainScore: 10.5,
            strainPct: 35,
            categoryLabel: "Carrera",
            kcal: 420,
            dateIso: iso,
            startEpochSec: nowEp - 11 * 3600
        )
        let tinyWarmup = EffortEventItem(
            id: "wk_tiny",
            title: "Estiramiento",
            timeRange: "18:50 - 18:54",
            durationMin: 4,
            avgHrBpm: 95,
            strainScore: 1.0,
            strainPct: 3,
            categoryLabel: "Movilidad",
            kcal: 20,
            dateIso: iso,
            startEpochSec: nowEp - 10 * 60
        )

        let selected = ImprovingStore.selectNewlyFinishedWorkoutsToNotify(
            candidates: [
                (dateIso: iso, workout: freshWatchStrength),
                (dateIso: iso, workout: duplicateHealthKitCopy),
                (dateIso: iso, workout: oldMorningRun),
                (dateIso: iso, workout: tinyWarmup)
            ],
            previousWorkoutIds: [],
            alreadyNotifiedIds: [],
            alreadyNotifiedSignatures: [],
            now: now
        )
        XCTAssertEqual(selected.count, 1, "Only 1 fresh non-duplicate workout >= 8 min should trigger a notification")
        XCTAssertEqual(selected.first?.workout.id, "watch_str_1")

        // Verify personalized Spanish copy
        let copy = LocalNotificationManager.buildWorkoutFinishedNotificationContent(
            workout: freshWatchStrength,
            userName: "Aitor",
            recoveryPct: 78,
            energyRemainingPct: 54,
            dailyStrainPct: 62,
            hourOfDay: 19
        )
        XCTAssertTrue(copy.title.contains("🏋️"))
        XCTAssertTrue(copy.subtitle.contains("50 min"))
        XCTAssertTrue(copy.subtitle.contains("Esfuerzo +38%"))
        XCTAssertTrue(copy.body.contains("Aitor"))
        XCTAssertTrue(copy.body.contains("proteína"))

        let lateCopy = LocalNotificationManager.buildWorkoutFinishedNotificationContent(
            workout: freshWatchStrength,
            userName: "Aitor",
            recoveryPct: 78,
            energyRemainingPct: 45,
            dailyStrainPct: 70,
            hourOfDay: 21
        )
        XCTAssertTrue(lateCopy.body.contains("VFC"), "Late-evening workout advice should protect overnight HRV")
    }

    @MainActor
    func testAutoDeviceWearDetectionAndHysteresisModeSwitching() throws {
        let nowEp: Double = 1_765_220_400

        // 1. Both worn -> .autoBestOfBoth
        let bothWorn = DeviceWearModeEngine.evaluate(SensorWearEvaluationInput(
            nowEpoch: nowEp,
            hasWatchConfigured: true,
            watchLastHrEpoch: nowEp - 8 * 60,
            watchHasTodayPrimarySleep: true,
            whoopHasStrapOrData: true,
            whoopConnected: true,
            whoopSkinContactDetected: true,
            whoopOffWristSinceEpoch: nil,
            whoopLastWornEpoch: nowEp - 5,
            whoopHasTodayPrimarySleep: true,
            currentMode: .whoopPrimary
        ))
        XCTAssertEqual(bothWorn.watchStatus, .worn)
        XCTAssertEqual(bothWorn.whoopStatus, .worn)
        XCTAssertEqual(bothWorn.recommendedMode, .autoBestOfBoth)

        // 2a. Watch quiet for 35 min (normal HealthKit delivery gap) -> MUST remain .worn (NO false off-wrist!)
        let watchNormalGap = DeviceWearModeEngine.evaluate(SensorWearEvaluationInput(
            nowEpoch: nowEp,
            hasWatchConfigured: true,
            watchLastHrEpoch: nowEp - 35 * 60,
            watchHasTodayPrimarySleep: true,
            whoopHasStrapOrData: true,
            whoopConnected: true,
            whoopSkinContactDetected: true,
            whoopOffWristSinceEpoch: nil,
            whoopLastWornEpoch: nowEp - 3,
            whoopHasTodayPrimarySleep: true,
            currentMode: .autoBestOfBoth
        ))
        XCTAssertEqual(watchNormalGap.watchStatus, .worn, "35-min HealthKit gap must NOT mark Apple Watch as off-wrist")
        XCTAssertEqual(watchNormalGap.recommendedMode, .autoBestOfBoth)

        // 2a-bis. Watch quiet for 55 min -> .unknown hysteresis (NEVER premature flip!)
        let watchHysteresisGap = DeviceWearModeEngine.evaluate(SensorWearEvaluationInput(
            nowEpoch: nowEp,
            hasWatchConfigured: true,
            watchLastHrEpoch: nowEp - 55 * 60,
            watchHasTodayPrimarySleep: true,
            whoopHasStrapOrData: true,
            whoopConnected: true,
            whoopSkinContactDetected: true,
            whoopOffWristSinceEpoch: nil,
            whoopLastWornEpoch: nowEp - 3,
            whoopHasTodayPrimarySleep: true,
            currentMode: .autoBestOfBoth
        ))
        XCTAssertEqual(watchHysteresisGap.watchStatus, .unknown)
        XCTAssertNil(watchHysteresisGap.recommendedMode, "Hysteresis gap between 45-70 min must not prematurely switch mode")

        // 2b. Watch removed or dead (>70 min silence) + WHOOP worn -> .whoopPrimary
        let watchRemoved = DeviceWearModeEngine.evaluate(SensorWearEvaluationInput(
            nowEpoch: nowEp,
            hasWatchConfigured: true,
            watchLastHrEpoch: nowEp - 80 * 60,
            watchHasTodayPrimarySleep: false,
            whoopHasStrapOrData: true,
            whoopConnected: true,
            whoopSkinContactDetected: true,
            whoopOffWristSinceEpoch: nil,
            whoopLastWornEpoch: nowEp - 3,
            whoopHasTodayPrimarySleep: true,
            currentMode: .autoBestOfBoth
        ))
        XCTAssertEqual(watchRemoved.watchStatus, .offWrist)
        XCTAssertEqual(watchRemoved.whoopStatus, .worn)
        XCTAssertEqual(watchRemoved.recommendedMode, .whoopPrimary)

        // 2c. Watch charging on puck or 0% battery -> IMMEDIATE .offWrist even if last HR was 2 min ago!
        let watchCharging = DeviceWearModeEngine.evaluate(SensorWearEvaluationInput(
            nowEpoch: nowEp,
            hasWatchConfigured: true,
            watchLastHrEpoch: nowEp - 120,
            watchHasTodayPrimarySleep: true,
            whoopHasStrapOrData: true,
            whoopConnected: true,
            whoopSkinContactDetected: true,
            whoopOffWristSinceEpoch: nil,
            whoopLastWornEpoch: nowEp - 3,
            whoopHasTodayPrimarySleep: true,
            currentMode: .autoBestOfBoth,
            watchIsCharging: true,
            watchBatteryPct: 45
        ))
        XCTAssertEqual(watchCharging.watchStatus, .offWrist, "Charging Apple Watch must immediately be marked off-wrist")
        XCTAssertEqual(watchCharging.recommendedMode, .whoopPrimary)

        let watchDeadBattery = DeviceWearModeEngine.evaluate(SensorWearEvaluationInput(
            nowEpoch: nowEp,
            hasWatchConfigured: true,
            watchLastHrEpoch: nowEp - 180,
            watchHasTodayPrimarySleep: true,
            whoopHasStrapOrData: true,
            whoopConnected: true,
            whoopSkinContactDetected: true,
            whoopOffWristSinceEpoch: nil,
            whoopLastWornEpoch: nowEp - 3,
            whoopHasTodayPrimarySleep: true,
            currentMode: .autoBestOfBoth,
            watchIsCharging: false,
            watchBatteryPct: 0
        ))
        XCTAssertEqual(watchDeadBattery.watchStatus, .offWrist, "0% battery Apple Watch must immediately be marked off-wrist")
        XCTAssertEqual(watchDeadBattery.recommendedMode, .whoopPrimary)

        // 2d. No Watch signal yet (cold start / midnight rollover) with WHOOP worn -> .unknown, NEVER false .offWrist!
        let watchNoSignalYet = DeviceWearModeEngine.evaluate(SensorWearEvaluationInput(
            nowEpoch: nowEp,
            hasWatchConfigured: true,
            watchLastHrEpoch: nil,
            watchHasTodayPrimarySleep: false,
            whoopHasStrapOrData: true,
            whoopConnected: true,
            whoopSkinContactDetected: true,
            whoopOffWristSinceEpoch: nil,
            whoopLastWornEpoch: nowEp - 3,
            whoopHasTodayPrimarySleep: false,
            currentMode: .autoBestOfBoth,
            watchIsReachable: true,
            hasRecentHealthKitSync: false
        ))
        XCTAssertEqual(watchNoSignalYet.watchStatus, .unknown, "Missing signal before HealthKit sync must NOT falsely mark worn Watch as off-wrist")
        XCTAssertNil(watchNoSignalYet.recommendedMode)

        // 3. WHOOP briefly lifted for 60s (< 120s hysteresis) -> nil (NO premature flip!)
        let whoopBriefLift = DeviceWearModeEngine.evaluate(SensorWearEvaluationInput(
            nowEpoch: nowEp,
            hasWatchConfigured: true,
            watchLastHrEpoch: nowEp - 5 * 60,
            watchHasTodayPrimarySleep: true,
            whoopHasStrapOrData: true,
            whoopConnected: true,
            whoopSkinContactDetected: false,
            whoopOffWristSinceEpoch: nowEp - 60,
            whoopLastWornEpoch: nowEp - 65,
            whoopHasTodayPrimarySleep: true,
            currentMode: .autoBestOfBoth
        ))
        XCTAssertEqual(whoopBriefLift.whoopStatus, .unknown)
        XCTAssertNil(whoopBriefLift.recommendedMode, "Hysteresis must prevent switching on < 2 min strap adjustments")

        // 4. WHOOP off-wrist for 180s (>= 120s) + Watch worn -> .appleWatchPrimary
        let whoopRemoved = DeviceWearModeEngine.evaluate(SensorWearEvaluationInput(
            nowEpoch: nowEp,
            hasWatchConfigured: true,
            watchLastHrEpoch: nowEp - 5 * 60,
            watchHasTodayPrimarySleep: true,
            whoopHasStrapOrData: true,
            whoopConnected: true,
            whoopSkinContactDetected: false,
            whoopOffWristSinceEpoch: nowEp - 180,
            whoopLastWornEpoch: nowEp - 185,
            whoopHasTodayPrimarySleep: true,
            currentMode: .autoBestOfBoth
        ))
        XCTAssertEqual(whoopRemoved.whoopStatus, .offWrist)
        XCTAssertEqual(whoopRemoved.recommendedMode, .appleWatchPrimary)

        // 5. End-to-end store auto-switch + manual override respect + SQLite WAL persistence
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_wear_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let url = tmpDir.appendingPathComponent("wear.json")
        let store = ImprovingStore(persistenceURL: url)
        store.healthKitAuthorized = true
        store.whoopConnected = true
        store.whoopSkinContactDetected = true
        store.whoopLastWornSignalEpoch = nowEp - 10
        store.lastWatchWornSignalEpoch = nowEp - 135 * 60 // Watch off-wrist > 2 hours
        store.dualSensorFusionMode = .autoBestOfBoth
        store.autoSensorModeSwitchingEnabled = true

        store.evaluateAutoSensorFusionModeIfNeeded(now: Date(timeIntervalSince1970: nowEp), force: true)
        XCTAssertEqual(store.dualSensorFusionMode, .whoopPrimary, "Store must auto-switch to Solo WHOOP when Watch is off-wrist > 70 min")

        // iPhone pedometer steps in stepBuckets5m MUST NOT trick a dead/off-wrist Watch into appearing worn!
        let todayIso = store.isoFormatter.string(from: Date(timeIntervalSince1970: nowEp))
        let cal = Calendar.current
        let nowDate = Date(timeIntervalSince1970: nowEp)
        let currentBin = min(max((cal.component(.hour, from: nowDate) * 60 + cal.component(.minute, from: nowDate)) / 5, 0), 287)
        store.watchRawByDate[todayIso] = WatchRawDaySnapshot(
            dateIso: todayIso,
            capturedAtEpoch: nowEp,
            stepBuckets5m: [currentBin: 140],
            activeKcalBuckets5m: [currentBin: 8.5],
            latestWatchWearEpoch: nowEp - 90 * 60
        )
        store.evaluateAutoSensorFusionModeIfNeeded(now: Date(timeIntervalSince1970: nowEp + 10), force: true)
        XCTAssertEqual(store.currentSensorWearSnapshot.watchStatus, .offWrist, "iPhone-only steps/unfiltered kcal must NEVER keep a dead Apple Watch marked as worn")
        XCTAssertEqual(store.dualSensorFusionMode, .whoopPrimary)

        // User puts Apple Watch back on -> automatically returns to Fusión Dual!
        store.recordWatchWornSignal(at: Date(timeIntervalSince1970: nowEp + 30))
        XCTAssertEqual(store.dualSensorFusionMode, .autoBestOfBoth, "Store must return to Fusión Dual when both devices are worn again")

        // Watch placed on charger -> immediately switches to Solo WHOOP!
        store.recordWatchDeviceStatus(batteryPct: 62, isCharging: true, at: Date(timeIntervalSince1970: nowEp + 45))
        XCTAssertEqual(store.currentSensorWearSnapshot.watchStatus, .offWrist)
        XCTAssertEqual(store.dualSensorFusionMode, .whoopPrimary)

        // Watch taken off charger & worn again -> returns to Fusión Dual!
        store.recordWatchDeviceStatus(batteryPct: 98, isCharging: false, at: Date(timeIntervalSince1970: nowEp + 50))
        XCTAssertEqual(store.currentSensorWearSnapshot.watchStatus, .worn)
        XCTAssertEqual(store.dualSensorFusionMode, .autoBestOfBoth)

        // Manual override in same wear state must be respected
        store.setDualSensorFusionMode(.whoopPrimary, userInitiated: true)
        store.evaluateAutoSensorFusionModeIfNeeded(now: Date(timeIntervalSince1970: nowEp + 60), force: true)
        XCTAssertEqual(store.dualSensorFusionMode, .whoopPrimary, "Manual user override must not be overwritten while wear state is unchanged")

        // Setting persists across SQLite WAL reload
        store.setAutoSensorModeSwitching(false)
        store.persistState(immediate: true)
        let reloaded = ImprovingStore(persistenceURL: url)
        XCTAssertFalse(reloaded.autoSensorModeSwitchingEnabled)
    }

    // MARK: - HRV Stability (0.0 ms Daytime Drift), WHOOP 4.0 RR Audit & Sleep Per-Vital Sources

    func testMorningLockZeroDaytimeDriftAndSleepWhoopCardioWatchVitals() throws {
        let cal = utcCalendar
        let profile = UserPhysiologyProfile(ageYears: 29, sex: .male, weightKg: 75, heightCm: 178)
        let prevIso = "2026-12-08"
        let wakeIso = "2026-12-09"
        let prevDt = try XCTUnwrap(AppFormatters.parseIsoDay(prevIso, calendar: cal))
        let wakeDt = try XCTUnwrap(AppFormatters.parseIsoDay(wakeIso, calendar: cal))
        let prevStart = Int64(cal.startOfDay(for: prevDt).timeIntervalSince1970)
        let wakeStart = Int64(cal.startOfDay(for: wakeDt).timeIntervalSince1970)

        // Complete WHOOP 4.0 overnight cache (23:30 -> 07:30, 8h): HRV ~83 ms, RHR ~48 bpm, historical authoritative
        var prevBins: [Int: WhoopBleFiveMinBin] = [:]
        var wakeBins: [Int: WhoopBleFiveMinBin] = [:]
        for m in stride(from: 23 * 60 + 30, to: 24 * 60, by: 5) {
            prevBins[m] = WhoopBleFiveMinBin(
                minuteOfDay: m, epochSec: prevStart + Int64(m * 60),
                avgHrBpm: 50.0, minHrBpm: 47.0, maxHrBpm: 54.0, hrSampleCount: 280,
                rmssdMs: 81.0, rrBeatCount: 240, motionDeltaG: 0.008, isHistoricalAuthoritative: true
            )
        }
        for m in stride(from: 0, to: 7 * 60 + 30, by: 5) {
            let isLastSws = (m >= 5 * 60 && m < 5 * 60 + 40)
            wakeBins[m] = WhoopBleFiveMinBin(
                minuteOfDay: m, epochSec: wakeStart + Int64(m * 60),
                avgHrBpm: isLastSws ? 47.5 : 49.5, minHrBpm: 46.0, maxHrBpm: 53.0, hrSampleCount: 285,
                rmssdMs: isLastSws ? 83.0 : 82.5, rrBeatCount: 245, motionDeltaG: 0.007, isHistoricalAuthoritative: true
            )
        }
        var whoopCache: [String: WhoopBleDailySensorCache] = [
            prevIso: WhoopBleDailySensorCache(dateIso: prevIso, deviceFamilyRaw: "whoop4", binsByMinute: prevBins, lastUpdatedEpoch: wakeStart + 28_000),
            wakeIso: WhoopBleDailySensorCache(dateIso: wakeIso, deviceFamilyRaw: "whoop4", binsByMinute: wakeBins, lastUpdatedEpoch: wakeStart + 28_000)
        ]

        // Apple Watch raw sleep with >180 HR samples (denser count than WHOOP's 96 5-min bins!), stages, FR & SpO2,
        // and deliberately lower Watch HRV (61 ms) + higher Watch RHR (55 bpm).
        let sleepStart = prevStart + Int64((23 * 60 + 30) * 60)
        let sleepEnd = wakeStart + Int64((7 * 60 + 30) * 60)
        var watchSleepHr: [TimedBiometricPoint] = []
        for step in 0..<190 {
            let ep = sleepStart + Int64(step * 150)
            let mod = Int(((ep - wakeStart + 86_400) % 86_400) / 60)
            watchSleepHr.append(TimedBiometricPoint(minuteOfDay: mod, value: 56.0, epochSec: ep))
        }
        let watchResp = [
            TimedBiometricPoint(minuteOfDay: 60, value: 14.2, epochSec: wakeStart + 3600),
            TimedBiometricPoint(minuteOfDay: 180, value: 13.8, epochSec: wakeStart + 10_800),
            TimedBiometricPoint(minuteOfDay: 300, value: 14.0, epochSec: wakeStart + 18_000)
        ]
        let watchSpo2 = [
            TimedBiometricPoint(minuteOfDay: 90, value: 98.0, epochSec: wakeStart + 5400),
            TimedBiometricPoint(minuteOfDay: 240, value: 97.5, epochSec: wakeStart + 14_400),
            TimedBiometricPoint(minuteOfDay: 360, value: 98.5, epochSec: wakeStart + 21_600)
        ]
        let watchStages: [SleepStageBlock] = [
            SleepStageBlock(id: "st1", stage: .core, startEpochSec: sleepStart, endEpochSec: wakeStart + 3600),
            SleepStageBlock(id: "st2", stage: .deep, startEpochSec: wakeStart + 3600, endEpochSec: wakeStart + 7200),
            SleepStageBlock(id: "st3", stage: .rem, startEpochSec: wakeStart + 7200, endEpochSec: wakeStart + 5 * 3600),
            SleepStageBlock(id: "st4", stage: .deep, startEpochSec: wakeStart + 5 * 3600, endEpochSec: wakeStart + 5 * 3600 + 2400),
            SleepStageBlock(id: "st5", stage: .core, startEpochSec: wakeStart + 5 * 3600 + 2400, endEpochSec: sleepEnd)
        ]
        let watchRaw = WatchRawDaySnapshot(
            dateIso: wakeIso,
            capturedAtEpoch: Double(sleepEnd + 1800),
            asleepMinutes: 465,
            inBedMinutes: 480,
            deepMinutes: 100,
            remMinutes: 120,
            coreMinutes: 245,
            awakeMinutes: 15,
            sleepSession: SleepSessionDetail(
                startEpochSec: sleepStart,
                endEpochSec: sleepEnd,
                startTimeLabel: "23:30",
                endTimeLabel: "07:30",
                sourceName: "Apple Watch",
                awakeSeconds: 900,
                remSeconds: 7200,
                coreSeconds: 14_700,
                deepSeconds: 6000,
                stages: watchStages,
                sleepHrSamples: watchSleepHr,
                sleepHrvSamples: [TimedBiometricPoint(minuteOfDay: 180, value: 61.0, epochSec: wakeStart + 10_800)],
                sleepRespSamples: watchResp,
                sleepSpo2Samples: watchSpo2
            ),
            hrvMs: 61.0,
            hrvMethodLabel: "RMSSD · Bevel (Todo el sueño)",
            hrvSampleCount: 14,
            restingHrBpm: 55.0,
            sleepingMeanHrBpm: 56.0,
            respRateRpm: 14.0,
            spo2Percent: 98.0,
            stepsCount: 3200
        )

        // 1. Morning 08:00 reconciliation -> seals Final Morning Lock (~83 ms) + WHOOP FC/VFC curves in Sleep screen!
        let morningCfg = DualSensorFusionEngine.ReconcileConfig(
            profile: profile,
            fusionMode: .autoBestOfBoth,
            hrvMethod: .whoop,
            clockDriftSeconds: 210,
            calendar: cal,
            autoSensorModeSwitchingEnabled: true,
            isManualFusionModeOverride: false,
            isWhoopOffloadInFlight: false,
            bypassMorningLock: false,
            nowEpoch: Double(sleepEnd + 30 * 60)
        )
        let at0800 = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw],
            whoopCacheByDate: whoopCache,
            existingHistory: [:],
            config: morningCfg
        )
        let d0800 = try XCTUnwrap(at0800[wakeIso])
        XCTAssertEqual(d0800.hrvMs ?? 0, 83.0, accuracy: 0.5)
        XCTAssertEqual(d0800.morningLock?.isFinal, true, "Settled Watch sleep + complete WHOOP overnight must lock as final")
        // Sleep screen per-vital source assertions (Bloque 5):
        XCTAssertEqual(d0800.sleepSession?.sleepHrSourceLabel, "WHOOP 4.0 BLE", "Sleep FC chart MUST use WHOOP even when Watch has 190 raw samples")
        XCTAssertEqual(d0800.sleepSession?.sleepHrvSourceLabel, "WHOOP 4.0 BLE", "Sleep VFC chart MUST use WHOOP")
        XCTAssertEqual(d0800.sleepSession?.sleepRespSourceLabel, "Apple Watch", "Sleep FR chart MUST stay on Apple Watch")
        XCTAssertEqual(d0800.sleepSession?.sleepSpo2SourceLabel, "Apple Watch", "Sleep SpO2 chart MUST stay on Apple Watch")
        XCTAssertEqual(d0800.sleepSession?.stages.count, watchStages.count, "Sleep stages MUST stay on Apple Watch")
        XCTAssertEqual(d0800.deepMinutes, 100)
        XCTAssertEqual(d0800.sleepSession?.sleepSpo2Samples.count, 3)
        XCTAssertLessThan(d0800.sleepSession?.sleepHrSamples.map(\.value).reduce(0, +) ?? 99_999, Double(d0800.sleepSession?.sleepHrSamples.count ?? 1) * 52.0, "Sleep HR values must come from WHOOP (~49 bpm), not Watch (56 bpm)")

        // 2. Simulate 5.5 hours of daytime WHOOP bins (07:35 -> 13:05) with low awake RMSSD (~32 ms) & high HR (~82 bpm)
        //    PLUS daytime BLE disconnect (`clockDriftSeconds = 0`)
        //    PLUS daytime auto-switch to `.appleWatchPrimary` (WHOOP removed for shower at 12:30!)
        for m in stride(from: 7 * 60 + 35, to: 13 * 60 + 5, by: 5) {
            wakeBins[m] = WhoopBleFiveMinBin(
                minuteOfDay: m, epochSec: wakeStart + Int64(m * 60),
                avgHrBpm: 82.0, minHrBpm: 74.0, maxHrBpm: 94.0, hrSampleCount: 290,
                rmssdMs: 32.0, rrBeatCount: 380, motionDeltaG: 0.09, isHistoricalAuthoritative: true
            )
        }
        whoopCache[wakeIso] = WhoopBleDailySensorCache(
            dateIso: wakeIso, deviceFamilyRaw: "whoop4", binsByMinute: wakeBins, lastUpdatedEpoch: wakeStart + 47_200
        )

        let middayAutoSwitchedCfg = DualSensorFusionEngine.ReconcileConfig(
            profile: profile,
            fusionMode: .appleWatchPrimary, // Daytime auto-switch because WHOOP removed in shower!
            hrvMethod: .whoop,
            clockDriftSeconds: 0,           // BLE disconnected!
            calendar: cal,
            autoSensorModeSwitchingEnabled: true,
            isManualFusionModeOverride: false,
            isWhoopOffloadInFlight: false,
            bypassMorningLock: false,
            nowEpoch: Double(wakeStart + 13 * 3600 + 8 * 60)
        )
        let at1308 = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw],
            whoopCacheByDate: whoopCache,
            existingHistory: at0800,
            config: middayAutoSwitchedCfg
        )
        let d1308 = try XCTUnwrap(at1308[wakeIso])
        XCTAssertEqual(d1308.hrvMs ?? 0, d0800.hrvMs ?? -1, accuracy: 0.001, "Daytime WHOOP bins, BLE disconnect & daytime auto-switch MUST cause 0.0 ms HRV drift!")
        XCTAssertEqual(d1308.restingHrBpm ?? 0, d0800.restingHrBpm ?? -1, accuracy: 0.001, "RHR MUST have 0.0 drift at 13:08")
        XCTAssertEqual(d1308.recoveryPct, d0800.recoveryPct, "Recovery % MUST have 0 drift at 13:08")
        XCTAssertEqual(d1308.sleepSession?.sleepHrSourceLabel, "WHOOP 4.0 BLE")
        XCTAssertEqual(d1308.sleepSession?.sleepHrvSourceLabel, "WHOOP 4.0 BLE")

        // 3. Verify WHOOP standalone sleep detector is immune to 5h of daytime awake bins (07:35 -> 13:05)
        let standaloneMorningOnly = DualSensorFusionEngine.detectStandaloneWhoopSleep(
            wakeDateIso: wakeIso,
            cache: [
                prevIso: whoopCache[prevIso]!,
                wakeIso: WhoopBleDailySensorCache(
                    dateIso: wakeIso,
                    deviceFamilyRaw: "whoop4",
                    binsByMinute: wakeBins.filter { $0.key < 7 * 60 + 30 },
                    lastUpdatedEpoch: wakeStart + 28_000
                )
            ],
            restingHrHint: 49.0,
            calendar: cal
        )
        let standaloneAt1308 = DualSensorFusionEngine.detectStandaloneWhoopSleep(
            wakeDateIso: wakeIso,
            cache: whoopCache,
            restingHrHint: 49.0,
            calendar: cal
        )
        XCTAssertEqual(standaloneMorningOnly?.asleepMinutes, standaloneAt1308?.asleepMinutes, "Daytime awake bins 08:00–13:00 must NOT shift standalone WHOOP sleep duration")
        XCTAssertEqual(standaloneMorningOnly?.endEpochSec, standaloneAt1308?.endEpochSec, "Daytime awake bins 08:00–13:00 must NOT shift standalone WHOOP wake time")

        // 4. Verify WHOOP 4.0 RR fencepost fix (16 beats over 14 Unix seconds at 66 bpm) & idempotent overlapping chunk merge
        var boundaryBeats: [(ts: Int, rrMs: Int)] = []
        let baseTs = Int(wakeStart + 4 * 3600)
        for i in 0..<16 {
            // 16 beats spanning [baseTs, baseTs + 13]: physiological ~66 bpm (910 ms alternating with 860 ms)
            let t = baseTs + (i * 13) / 15
            boundaryBeats.append((ts: t, rrMs: i % 2 == 0 ? 910 : 860))
        }
        let boundaryAudit = WhoopPhysiologyEngine.cleanAndAuditRRTachogram(samples: boundaryBeats)
        XCTAssertNotEqual(boundaryAudit.verdict, .overCountRejected, "16 physiological beats across 14s chunk boundary must NOT trigger false overCountRejected")
        XCTAssertNotNil(boundaryAudit.rmssdMs)

        // Idempotent overlapping chunk re-ingestion
        var idempCache: [String: WhoopBleDailySensorCache] = [:]
        var rrChunk: [RRInterval] = []
        for i in 0..<90 {
            rrChunk.append(RRInterval(ts: baseTs + i, rrMs: i % 2 == 0 ? 980 : 910, srcChannel: .whoop4Historical))
        }
        let stream = Streams(rr: rrChunk)
        _ = DualSensorFusionEngine.ingestStreamsIntoCache(stream, family: .whoop4, cache: &idempCache, isHistoricalOffload: true, calendar: cal)
        let firstBin = try XCTUnwrap(idempCache[wakeIso]?.binsByMinute[240])
        _ = DualSensorFusionEngine.ingestStreamsIntoCache(stream, family: .whoop4, cache: &idempCache, isHistoricalOffload: true, calendar: cal)
        let secondBin = try XCTUnwrap(idempCache[wakeIso]?.binsByMinute[240])
        XCTAssertEqual(secondBin.rrBeatCount, firstBin.rrBeatCount, "Re-ingesting identical historical chunk must NOT double-count RR beats")
        XCTAssertEqual(secondBin.rmssdMs, firstBin.rmssdMs, "Re-ingesting identical historical chunk must produce identical RMSSD")
    }

    @MainActor
    func testExtendedSleepReopenPartialRrMergeAndContinuousLiveRr() throws {
        let cal = utcCalendar
        let profile = UserPhysiologyProfile(ageYears: 29, sex: .male, weightKg: 75, heightCm: 178)
        let prevIso = "2026-12-08"
        let wakeIso = "2026-12-09"
        let prevDt = try XCTUnwrap(AppFormatters.parseIsoDay(prevIso, calendar: cal))
        let wakeDt = try XCTUnwrap(AppFormatters.parseIsoDay(wakeIso, calendar: cal))
        let prevStart = Int64(cal.startOfDay(for: prevDt).timeIntervalSince1970)
        let wakeStart = Int64(cal.startOfDay(for: wakeDt).timeIntervalSince1970)

        // 1. Partial RR span overlap merge: [0..179] + [170..299] (10s overlap + 120s novel) must merge proportionally without dropping the second half
        let binStartTs = Int(wakeStart + 3 * 3600) // 03:00 UTC (minuteOfDay = 180)
        var partialCache: [String: WhoopBleDailySensorCache] = [:]
        var chunk1: [RRInterval] = []
        for s in 0..<180 {
            chunk1.append(RRInterval(ts: binStartTs + s, rrMs: s % 2 == 0 ? 1040 : 960, srcChannel: .whoop4Historical))
        }
        var chunk2: [RRInterval] = []
        for s in 170..<300 {
            chunk2.append(RRInterval(ts: binStartTs + s, rrMs: s % 2 == 0 ? 1050 : 950, srcChannel: .whoop4Historical))
        }
        _ = DualSensorFusionEngine.ingestStreamsIntoCache(Streams(rr: chunk1), family: .whoop4, cache: &partialCache, isHistoricalOffload: true, calendar: cal)
        _ = DualSensorFusionEngine.ingestStreamsIntoCache(Streams(rr: chunk2), family: .whoop4, cache: &partialCache, isHistoricalOffload: true, calendar: cal)
        let mergedBin = try XCTUnwrap(partialCache[wakeIso]?.binsByMinute[180])
        XCTAssertGreaterThan(mergedBin.rrBeatCount, 240, "Partial 10s overlap chunk must merge novel 120s instead of discarding second half")
        XCTAssertLessThanOrEqual(mergedBin.rrBeatCount, 315, "Partial overlap merge must not double-count the 10s overlap")
        XCTAssertEqual(mergedBin.rrSpanStartSec, binStartTs)
        XCTAssertEqual(mergedBin.rrSpanEndSec, binStartTs + 299)
        XCTAssertNotNil(mergedBin.rmssdMs)

        // 2. Live BLE overnight RR accumulator produces continuous 5-min RMSSD bins from 1-beat/sec live stream
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_liverr_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("liverr.json"))
        let liveBaseTs = Int(wakeStart + 2 * 3600) // 02:00 UTC
        for s in 0..<420 {
            let rr = (s % 2 == 0) ? 1080 : 960 // ~120 ms high-RSA vagal swing (11% around mean)
            store.appendLiveWhoopRrSamples([(ts: liveBaseTs + s, rrMs: rr)], family: .whoop4, calendar: cal)
        }
        let liveDayBins = store.whoopSensorCacheByDate[wakeIso]?.binsByMinute ?? [:]
        XCTAssertNotNil(liveDayBins[120]?.rmssdMs, "Live BLE 1-beat/s overnight stream must populate 5-min RMSSD for first bin (02:00)")
        XCTAssertNotNil(liveDayBins[125]?.rmssdMs, "Live BLE 1-beat/s overnight stream must populate 5-min RMSSD for rolled-over bin (02:05)")

        // 3. High-RSA short 12-beat chunk slice is preserved (never clipped by overly tight 0.22 ectopic gate)
        var shortHighRsa: [(ts: Int, rrMs: Int)] = []
        for i in 0..<12 {
            shortHighRsa.append((ts: liveBaseTs + i, rrMs: i % 2 == 0 ? 1280 : 1020))
        }
        let rsaAudit = WhoopPhysiologyEngine.cleanAndAuditRRTachogram(samples: shortHighRsa)
        XCTAssertNotNil(rsaAudit.rmssdMs, "12-beat high-RSA chunk slice must compute valid RMSSD instead of dropping bin")

        // 4. Extended morning sleep reopens a Final Morning Lock cleanly & preserves Apple Watch comparison curves
        var prevBins: [Int: WhoopBleFiveMinBin] = [:]
        var wakeBins: [Int: WhoopBleFiveMinBin] = [:]
        for m in stride(from: 23 * 60 + 30, to: 24 * 60, by: 5) {
            prevBins[m] = makeWhoopBin(dayStartEp: prevStart, minute: m, bpm: 50, rmssd: 78, rrBeats: 240, motion: 0.01)
        }
        for m in stride(from: 0, to: 8 * 60 + 30, by: 5) {
            let isLateExtension = (m >= 7 * 60)
            wakeBins[m] = makeWhoopBin(dayStartEp: wakeStart, minute: m, bpm: isLateExtension ? 47 : 49, rmssd: isLateExtension ? 92 : 79, rrBeats: 245, motion: 0.008)
        }
        let whoopCache: [String: WhoopBleDailySensorCache] = [
            prevIso: WhoopBleDailySensorCache(dateIso: prevIso, deviceFamilyRaw: "whoop4", binsByMinute: prevBins, lastUpdatedEpoch: wakeStart + 32_000),
            wakeIso: WhoopBleDailySensorCache(dateIso: wakeIso, deviceFamilyRaw: "whoop4", binsByMinute: wakeBins, lastUpdatedEpoch: wakeStart + 32_000)
        ]

        let slStart = prevStart + Int64((23 * 60 + 30) * 60)
        let earlyEnd = wakeStart + Int64((6 * 60 + 30) * 60)
        let extendedEnd = wakeStart + Int64((8 * 60 + 30) * 60)
        let watch4Hrv = [
            TimedBiometricPoint(minuteOfDay: 60, value: 64.0, epochSec: wakeStart + 3600),
            TimedBiometricPoint(minuteOfDay: 180, value: 68.0, epochSec: wakeStart + 10_800),
            TimedBiometricPoint(minuteOfDay: 300, value: 62.0, epochSec: wakeStart + 18_000),
            TimedBiometricPoint(minuteOfDay: 380, value: 60.0, epochSec: wakeStart + 22_800)
        ]

        let earlyWatch = WatchRawDaySnapshot(
            dateIso: wakeIso,
            capturedAtEpoch: Double(earlyEnd + 1200),
            asleepMinutes: 400,
            inBedMinutes: 420,
            deepMinutes: 90,
            remMinutes: 95,
            coreMinutes: 215,
            awakeMinutes: 20,
            sleepSession: SleepSessionDetail(
                startEpochSec: slStart,
                endEpochSec: earlyEnd,
                startTimeLabel: "23:30",
                endTimeLabel: "06:30",
                sourceName: "Apple Watch",
                stages: [
                    SleepStageBlock(id: "e1", stage: .deep, startEpochSec: wakeStart + 4 * 3600, endEpochSec: wakeStart + 5 * 3600),
                    SleepStageBlock(id: "e2", stage: .core, startEpochSec: wakeStart + 5 * 3600, endEpochSec: earlyEnd)
                ],
                sleepHrSamples: [TimedBiometricPoint(minuteOfDay: 180, value: 55.0, epochSec: wakeStart + 10_800)],
                sleepHrvSamples: watch4Hrv
            ),
            hrvMs: 63.5,
            restingHrBpm: 55.0
        )
        let cfg0650 = DualSensorFusionEngine.ReconcileConfig(
            profile: profile, fusionMode: .autoBestOfBoth, hrvMethod: .whoop, calendar: cal,
            nowEpoch: Double(earlyEnd + 20 * 60)
        )
        let at0650 = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: earlyWatch],
            whoopCacheByDate: whoopCache,
            existingHistory: [:],
            config: cfg0650
        )
        let d0650 = try XCTUnwrap(at0650[wakeIso])
        XCTAssertEqual(d0650.morningLock?.isFinal, true)
        XCTAssertGreaterThan(d0650.sleepSession?.sleepHrvSamples.count ?? 0, 70, "WHOOP must populate continuous 5-min overnight HRV curve (not Watch's 4 samples!)")
        XCTAssertEqual(d0650.sleepSession?.watchComparisonHrvSamples?.count, 4, "Watch 4-sample HRV must be preserved separately for optional overlay comparison")

        // User sleeps again 07:00 -> 08:30 (Watch extends primary sleep by +120 min and asleepMinutes by +100 min!)
        let extendedWatch = WatchRawDaySnapshot(
            dateIso: wakeIso,
            capturedAtEpoch: Double(extendedEnd + 1200),
            asleepMinutes: 500,
            inBedMinutes: 540,
            deepMinutes: 130,
            remMinutes: 130,
            coreMinutes: 240,
            awakeMinutes: 40,
            sleepSession: SleepSessionDetail(
                startEpochSec: slStart,
                endEpochSec: extendedEnd,
                startTimeLabel: "23:30",
                endTimeLabel: "08:30",
                sourceName: "Apple Watch",
                stages: [
                    SleepStageBlock(id: "x1", stage: .deep, startEpochSec: wakeStart + 4 * 3600, endEpochSec: wakeStart + 5 * 3600),
                    SleepStageBlock(id: "x2", stage: .deep, startEpochSec: wakeStart + 7 * 3600, endEpochSec: wakeStart + 8 * 3600),
                    SleepStageBlock(id: "x3", stage: .core, startEpochSec: wakeStart + 8 * 3600, endEpochSec: extendedEnd)
                ],
                sleepHrSamples: [TimedBiometricPoint(minuteOfDay: 180, value: 55.0, epochSec: wakeStart + 10_800)],
                sleepHrvSamples: watch4Hrv
            ),
            hrvMs: 65.0,
            restingHrBpm: 54.0
        )
        let cfg0850 = DualSensorFusionEngine.ReconcileConfig(
            profile: profile, fusionMode: .autoBestOfBoth, hrvMethod: .whoop, calendar: cal,
            nowEpoch: Double(extendedEnd + 20 * 60)
        )
        let at0850 = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: extendedWatch],
            whoopCacheByDate: whoopCache,
            existingHistory: at0650,
            config: cfg0850
        )
        let d0850 = try XCTUnwrap(at0850[wakeIso])
        XCTAssertGreaterThan(d0850.hrvMs ?? 0, (d0650.hrvMs ?? 999) + 2.5, "Extended morning sleep (+2h) must legitimately reopen Final Morning Lock and pull weighted WHOOP HRV toward the 92 ms final SWS")
        XCTAssertLessThanOrEqual(d0850.hrvMs ?? 999, 92.5)
        XCTAssertEqual(d0850.fusionProvenance?.whoopHrvMs ?? 0, d0850.hrvMs ?? -1, accuracy: 0.1, "Provenance whoopHrvMs must stay 100% aligned with locked HRV")
        XCTAssertTrue(d0850.hrvAuditEvents?.contains(where: { $0.reason.contains("Sueño extendido") }) == true, "Extended sleep reopen must be logged in hrvAuditEvents")
    }

    // MARK: - B.5, B.7 & C.9 Regressions: Dismissed Coaching Persistence, Chat Cleanup & Short-Phrase Memory Undo

    @MainActor
    func testDismissedCoachingKeysPersistAcrossSqliteReload() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_dismiss_coach_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let url = tmpDir.appendingPathComponent("state.json")

        let store = ImprovingStore(persistenceURL: url)
        XCTAssertFalse(store.isCoachingMessageDismissed(for: .hoy))
        store.dismissedCoachingSlotKeys.insert("hoy_2025-01-01_b2_2025-01-01_stale")
        store.dismissCoachingMessage(for: .hoy)
        XCTAssertTrue(store.isCoachingMessageDismissed(for: .hoy))
        XCTAssertFalse(store.dismissedCoachingSlotKeys.contains("hoy_2025-01-01_b2_2025-01-01_stale"), "Stale >7d dismissed coaching keys must be pruned")

        store.persistState(immediate: true)
        let reloaded = ImprovingStore(persistenceURL: url)
        XCTAssertTrue(reloaded.isCoachingMessageDismissed(for: .hoy), "Dismissed coaching banners must persist across SQLite WAL restarts")
        XCTAssertFalse(reloaded.dismissedCoachingSlotKeys.contains("hoy_2025-01-01_b2_2025-01-01_stale"))
        XCTAssertFalse(reloaded.isCoachingMessageDismissed(for: .sueno))
    }

    @MainActor
    func testShortHighSignalMemoriesAndUndoUpdateRollback() throws {
        // 1. Short high-signal personal statements (>= 8 chars) pass zero-token pre-filter while greetings stay blocked
        XCTAssertTrue(CoachConsciousnessEngine.shouldDistill(userPrompt: "Soy celíaco"))
        XCTAssertEqual(CoachConsciousnessEngine.inferCategory(for: "Soy celíaco"), .nutrition)
        XCTAssertTrue(CoachConsciousnessEngine.shouldDistill(userPrompt: "Tengo gripe"))
        XCTAssertEqual(CoachConsciousnessEngine.inferCategory(for: "Tengo gripe"), .temporaryContext)
        XCTAssertTrue(CoachConsciousnessEngine.shouldDistill(userPrompt: "Tengo hernia"))
        XCTAssertEqual(CoachConsciousnessEngine.inferCategory(for: "Tengo hernia"), .healthInjury)
        XCTAssertFalse(CoachConsciousnessEngine.shouldDistill(userPrompt: "Hola qué tal"))
        XCTAssertFalse(CoachConsciousnessEngine.shouldDistill(userPrompt: "ok"))

        // 2. Updating a memory stores previousContent & undo rolls it back instead of deleting!
        let existing = CoachMemoryRecord(
            id: "mem_shoulder_1",
            content: "Dolor leve en hombro derecho",
            category: .healthInjury,
            importance: .high,
            origin: .autoExtracted,
            expiresAtEpoch: nil
        )
        let updateOp = CoachMemoryOperation(
            action: .update,
            content: "Dolor moderado en hombro derecho al hacer press de banca",
            category: .healthInjury,
            importance: .critical,
            ttlDays: 14,
            matchText: "hombro derecho"
        )
        let applied = CoachConsciousnessEngine.applyOperations(
            [updateOp],
            to: [existing],
            threadId: "thread_1",
            autoSave: true,
            nowEpoch: 1_765_250_000
        )
        let ev = try XCTUnwrap(applied.events.first)
        XCTAssertEqual(ev.kind, .updated)
        XCTAssertEqual(ev.previousContent, "Dolor leve en hombro derecho")
        XCTAssertEqual(ev.previousCategory, .healthInjury)
        XCTAssertNil(ev.previousExpiresAtEpoch)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_mem_undo_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))
        store.coachMemories = applied.memories
        let msg = CoachChatMessage(
            id: "msg_ai_1",
            isUser: false,
            text: "Tomo nota de la molestia en el hombro.",
            timestampLabel: "10:15",
            isSuggestionChip: false,
            memoryEvents: [ev]
        )
        store.coachMessages = [msg]

        store.undoMemoryChatEvent(messageId: "msg_ai_1", eventId: ev.id)
        let restored = try XCTUnwrap(store.coachMemories.first(where: { $0.id == "mem_shoulder_1" }))
        XCTAssertEqual(restored.content, "Dolor leve en hombro derecho", "Undoing an .updated memory event must roll back previousContent instead of wiping the record")
        XCTAssertEqual(restored.category, .healthInjury)
        XCTAssertNil(restored.expiresAtEpoch)
    }

    @MainActor
    func testStartNewCleanChatStripsEmptyStreamingPlaceholderAndRefreshesTitleOnDelete() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_chat_clean_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))

        let m1 = CoachChatMessage(id: "u1", isUser: true, text: "Primer mensaje de prueba", timestampLabel: "09:00", isSuggestionChip: false)
        let m2 = CoachChatMessage(id: "u2", isUser: true, text: "Segundo mensaje importante", timestampLabel: "09:01", isSuggestionChip: false)
        let emptyStream = CoachChatMessage(id: "a_stream", isUser: false, text: "   ", timestampLabel: "09:01", isSuggestionChip: false, isStreaming: true)
        store.coachMessages = [m1, m2, emptyStream]

        store.startNewCleanChat()
        XCTAssertTrue(store.coachMessages.isEmpty)
        let archived = try XCTUnwrap(store.coachThreads.first)
        XCTAssertEqual(archived.messages.count, 2, "Empty unfinished streaming placeholder must be stripped before archiving thread")
        XCTAssertEqual(archived.title, "Primer mensaje de prueba")

        store.selectCoachThread(archived.id)
        store.deleteCoachMessage(id: "u1")
        XCTAssertEqual(store.coachThreads.first?.title, "Segundo mensaje importante", "Deleting the first user message must refresh the archived thread title")
    }

    func testWhoopPerCharacteristicReassemblyAndSetClockPayloads() throws {
        // Build two valid WHOOP 4.0 frames: a multi-fragment DATA frame (40 bytes payload) and an EVENT frame
        let dataPayload = [UInt8](repeating: 0x2A, count: 40)
        let dataFrame = frameFromPayload(dataPayload, type: 47, seq: 24, cmd: 0) // HISTORICAL_DATA
        let eventPayload: [UInt8] = [0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08]
        let eventFrame = frameFromPayload(eventPayload, type: 48, seq: 1, cmd: 3) // EVENT

        XCTAssertTrue(verifyFrame(dataFrame, family: .whoop4).ok)
        XCTAssertTrue(verifyFrame(eventFrame, family: .whoop4).ok)

        // Split DATA across two 20-byte BLE notifications and interleave EVENT from another characteristic mid-frame!
        let frag1 = Array(dataFrame.prefix(20))
        let frag2 = Array(dataFrame.dropFirst(20))
        let interleaved: [(characteristicId: String, bytes: [UInt8])] = [
            ("61080005", frag1),
            ("61080004", eventFrame),
            ("61080005", frag2)
        ]

        let recovered = WhoopBLEReader.reassemblePerCharacteristic(interleaved, family: .whoop4)
        XCTAssertEqual(recovered.count, 2, "Per-characteristic reassembly must preserve both interleaved DATA and EVENT frames")
        XCTAssertEqual(recovered[0], eventFrame)
        XCTAssertEqual(recovered[1], dataFrame)
        XCTAssertTrue(verifyFrame(recovered[0], family: .whoop4).ok)
        XCTAssertTrue(verifyFrame(recovered[1], family: .whoop4).ok)

        // Verify SET_CLOCK 8-byte (modern 4.0 & 5.0/MG) and 9-byte legacy (4.0 fw 41.17.x) payloads & framing
        let epoch: UInt32 = 1_765_290_000
        let modern = WhoopCommand.setClockPayload(epochSec: epoch)
        let legacy = WhoopCommand.setClockPayloadLegacy(epochSec: epoch)
        XCTAssertEqual(modern.count, 8)
        XCTAssertEqual(legacy.count, 9)
        XCTAssertEqual(Array(modern.prefix(4)), Array(legacy.prefix(4)))
        XCTAssertTrue(verifyFrame(WhoopCommand.setClock.frame(seq: 1, payload: modern), family: .whoop4).ok)
        XCTAssertTrue(verifyFrame(WhoopCommand.setClock.frame(seq: 2, payload: legacy), family: .whoop4).ok)

        // Compile-time Sendable check for WhoopModel (clears Swift 6 warning in WhoopBLE)
        let sendableCheck: @Sendable () -> WhoopModel = { .whoop4 }
        XCTAssertEqual(sendableCheck(), .whoop4)
    }

    // MARK: - v1.1.5 Regressions: Provisional Lock Finalization, Dual-Channel Live RR Dedup & WHOOP Weighted SWS HRV

    @MainActor
    func testLiveRrDualChannelDeduplicationDeepSleepRsaAndSliverAuthority() throws {
        let cal = utcCalendar
        let wakeIso = "2026-12-10"
        let wakeDt = try XCTUnwrap(AppFormatters.parseIsoDay(wakeIso, calendar: cal))
        let wakeStart = Int64(cal.startOfDay(for: wakeDt).timeIntervalSince1970)
        let baseTs = Int(wakeStart + 2 * 3600) // 02:00 UTC (bin 120)

        // 1. Simultaneous REALTIME_DATA + 0x2A37 live beats must NOT interleave duplicates or slash RMSSD by ~30%!
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_rr_dedup_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("rr_dedup.json"))

        for s in 0..<120 {
            let rr = (s % 2 == 0) ? 1050 : 950 // True RMSSD = 100.0 ms
            let nowEp = Double(baseTs + s)
            store.appendLiveWhoopRrSamples([(ts: baseTs + s, rrMs: rr)], family: .whoop4, sourceChannel: .whoop4Realtime, nowEpoch: nowEp, calendar: cal)
            // Duplicate 0x2A37 echo arriving 0.1s later with 2ms 1/1024s rounding offset
            store.appendLiveWhoopRrSamples([(ts: baseTs + s, rrMs: rr + 2)], family: .whoop4, sourceChannel: .whoop4Standard, nowEpoch: nowEp + 0.1, calendar: cal)
        }
        let liveBin = try XCTUnwrap(store.whoopSensorCacheByDate[wakeIso]?.binsByMinute[120])
        XCTAssertNotNil(liveBin.rmssdMs, "Deduplicated dual-channel live RR must never trigger false overCountRejected")
        XCTAssertEqual(liveBin.rmssdMs ?? 0, 100.0, accuracy: 6.0, "Deduplicated live RMSSD must stay near true 100 ms (not ~70 ms from duplicate interleaving)")

        // 2. Short (<15s) 2x cross-second duplicated burst must still be rejected by cleanAndAuditRRTachogram
        var dupBurst: [(ts: Int, rrMs: Int)] = []
        for i in 0..<12 {
            dupBurst.append((ts: baseTs + i, rrMs: i % 2 == 0 ? 1040 : 960))
            dupBurst.append((ts: baseTs + i, rrMs: i % 2 == 0 ? 1010 : 930)) // >12ms delta so not collapsed -> 2x over-count!
        }
        let dupAudit = WhoopPhysiologyEngine.cleanAndAuditRRTachogram(samples: dupBurst)
        XCTAssertEqual(dupAudit.verdict, .overCountRejected, "Uncollapsed 2x burst (<15s) must be rejected instead of saving corrupted low RMSSD")
        XCTAssertNil(dupAudit.rmssdMs)

        // 3. Deep-sleep low-RHR (48 bpm) strong respiratory sinus arrhythmia (RSA ~110-130 ms) is preserved without clipping!
        var rsaSamples: [(ts: Int, rrMs: Int)] = []
        var tAccum = 0.0
        for i in 0..<120 {
            // Smooth 5-beat breathing wave around 1250 ms (±260 ms -> 990..1510 ms)
            let phase = Double(i) * (2.0 * Double.pi / 5.0)
            let rr = Int((1250.0 + 240.0 * sin(phase)).rounded())
            rsaSamples.append((ts: baseTs + Int(tAccum), rrMs: rr))
            tAccum += Double(rr) / 1000.0
        }
        let rsaAudit = WhoopPhysiologyEngine.cleanAndAuditRRTachogram(samples: rsaSamples)
        XCTAssertEqual(rsaAudit.verdict, .plausible)
        XCTAssertGreaterThan(rsaAudit.rmssdMs ?? 0, 140.0, "10-neighbor Lipponen filter must preserve deep-sleep high-RSA swings without clipping")
        XCTAssertLessThan(rsaAudit.rejectedFraction, 0.05, "Genuine high-RSA breathing wave must have near-zero false rejections")

        // 4. Historical boundary sliver (< 10 beats) must NOT mark inherited live RMSSD as historical authoritative!
        var sliverCache: [String: WhoopBleDailySensorCache] = [:]
        var liveBeats: [RRInterval] = []
        for s in 0..<60 {
            liveBeats.append(RRInterval(ts: baseTs + s, rrMs: s % 2 == 0 ? 980 : 920, srcChannel: .whoop4Standard)) // ~60 ms live
        }
        _ = DualSensorFusionEngine.ingestStreamsIntoCache(Streams(rr: liveBeats), family: .whoop4, cache: &sliverCache, isHistoricalOffload: false, calendar: cal)
        XCTAssertEqual(sliverCache[wakeIso]?.binsByMinute[120]?.isHistoricalAuthoritative, false)

        // Historical boundary sliver (only 4 beats -> computedRmssd == nil)
        let sliverBeats = (0..<4).map { RRInterval(ts: baseTs + $0, rrMs: 1000, srcChannel: .whoop4Historical) }
        _ = DualSensorFusionEngine.ingestStreamsIntoCache(Streams(rr: sliverBeats), family: .whoop4, cache: &sliverCache, isHistoricalOffload: true, calendar: cal)
        XCTAssertEqual(sliverCache[wakeIso]?.binsByMinute[120]?.isHistoricalAuthoritative, false, "Boundary sliver with <10 beats must NOT promote live RMSSD to authoritative")

        // Subsequent full historical chunk cleanly supersedes live RMSSD (~100 ms) without blending with live (~60 ms)
        let fullHistBeats = (10..<190).map { RRInterval(ts: baseTs + $0, rrMs: $0 % 2 == 0 ? 1050 : 950, srcChannel: .whoop4Historical) }
        _ = DualSensorFusionEngine.ingestStreamsIntoCache(Streams(rr: fullHistBeats), family: .whoop4, cache: &sliverCache, isHistoricalOffload: true, calendar: cal)
        let finalBin = try XCTUnwrap(sliverCache[wakeIso]?.binsByMinute[120])
        XCTAssertEqual(finalBin.isHistoricalAuthoritative, true)
        XCTAssertEqual(finalBin.rmssdMs ?? 0, 100.0, accuracy: 3.0, "Full historical chunk must cleanly replace prior live RMSSD")
    }

    @MainActor
    func testWhoopDynamicSwsWeightedHrvAndProvisionalLockFinalization() throws {
        let cal = utcCalendar
        let profile = UserPhysiologyProfile(ageYears: 29, sex: .male, weightKg: 75, heightCm: 178)
        let prevIso = "2026-12-09"
        let wakeIso = "2026-12-10"
        let prevDt = try XCTUnwrap(AppFormatters.parseIsoDay(prevIso, calendar: cal))
        let wakeDt = try XCTUnwrap(AppFormatters.parseIsoDay(wakeIso, calendar: cal))
        let prevStart = Int64(cal.startOfDay(for: prevDt).timeIntervalSince1970)
        let wakeStart = Int64(cal.startOfDay(for: wakeDt).timeIntervalSince1970)
        let sleepStart = prevStart + Int64((23 * 60 + 30) * 60) // 23:30
        let sleepEnd = wakeStart + Int64((7 * 60) * 60)         // 07:00

        // A. Short late Watch Deep block (05:10-05:20, RMSSD 60 ms) followed immediately by post-SWS arousal (05:20, RMSSD 32 ms, HR 72 bpm)
        //    while the rest of the night sits solidly around 84 ms -> weighted WHOOP HRV MUST stay coherent with chart (~77-85 ms), NOT crash to 45-58 ms!
        var prevBins: [Int: WhoopBleFiveMinBin] = [:]
        var wakeBins: [Int: WhoopBleFiveMinBin] = [:]
        for m in stride(from: 23 * 60 + 30, to: 24 * 60, by: 5) {
            prevBins[m] = makeWhoopBin(dayStartEp: prevStart, minute: m, bpm: 50, rmssd: 82, rrBeats: 240, motion: 0.008)
        }
        for m in stride(from: 0, to: 7 * 60, by: 5) {
            let isShortLateDeep = (m == 5 * 60 + 10 || m == 5 * 60 + 15)
            let isPostDeepArousal = (m == 5 * 60 + 20)
            let bpm: Double = isPostDeepArousal ? 72.0 : (isShortLateDeep ? 51.0 : 49.0)
            let rmssd: Double = isPostDeepArousal ? 32.0 : (isShortLateDeep ? 60.0 : 84.0)
            wakeBins[m] = makeWhoopBin(dayStartEp: wakeStart, minute: m, bpm: bpm, rmssd: rmssd, rrBeats: 240, motion: isPostDeepArousal ? 0.08 : 0.008)
        }
        let whoopCache: [String: WhoopBleDailySensorCache] = [
            prevIso: WhoopBleDailySensorCache(dateIso: prevIso, deviceFamilyRaw: "whoop4", binsByMinute: prevBins, lastUpdatedEpoch: sleepEnd),
            wakeIso: WhoopBleDailySensorCache(dateIso: wakeIso, deviceFamilyRaw: "whoop4", binsByMinute: wakeBins, lastUpdatedEpoch: sleepEnd)
        ]
        let watchStages: [SleepStageBlock] = [
            SleepStageBlock(id: "d1", stage: .core, startEpochSec: sleepStart, endEpochSec: wakeStart + 3600),
            SleepStageBlock(id: "d2", stage: .deep, startEpochSec: wakeStart + 3600, endEpochSec: wakeStart + 2 * 3600),
            SleepStageBlock(id: "d3", stage: .rem, startEpochSec: wakeStart + 2 * 3600, endEpochSec: wakeStart + 5 * 3600 + 10 * 60),
            SleepStageBlock(id: "d4", stage: .deep, startEpochSec: wakeStart + 5 * 3600 + 10 * 60, endEpochSec: wakeStart + 5 * 3600 + 20 * 60),
            SleepStageBlock(id: "d5", stage: .awake, startEpochSec: wakeStart + 5 * 3600 + 20 * 60, endEpochSec: wakeStart + 5 * 3600 + 25 * 60),
            SleepStageBlock(id: "d6", stage: .core, startEpochSec: wakeStart + 5 * 3600 + 25 * 60, endEpochSec: sleepEnd)
        ]
        let watchRaw = WatchRawDaySnapshot(
            dateIso: wakeIso,
            capturedAtEpoch: Double(sleepEnd + 900),
            asleepMinutes: 445,
            inBedMinutes: 450,
            deepMinutes: 70,
            remMinutes: 190,
            coreMinutes: 185,
            awakeMinutes: 5,
            sleepSession: SleepSessionDetail(
                startEpochSec: sleepStart,
                endEpochSec: sleepEnd,
                startTimeLabel: "23:30",
                endTimeLabel: "07:00",
                sourceName: "Apple Watch",
                stages: watchStages
            ),
            hrvMs: 65.0,
            restingHrBpm: 54.0
        )

        let resA = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw],
            whoopCacheByDate: whoopCache,
            existingHistory: [:],
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: profile, fusionMode: .autoBestOfBoth, hrvMethod: .whoop, calendar: cal,
                nowEpoch: Double(sleepEnd + 20 * 60)
            )
        )
        let dayA = try XCTUnwrap(resA[wakeIso])
        XCTAssertGreaterThan(dayA.hrvMs ?? 0, 76.0, "Weighted WHOOP HRV must stay coherent with the 84 ms overnight curve instead of crashing to 45-60 ms on 2 late Deep bins + post-SWS arousal")
        XCTAssertLessThan(dayA.hrvMs ?? 999, 85.0)
        XCTAssertEqual(dayA.fusionProvenance?.hrvCascadeLevel, 1)
        XCTAssertEqual(dayA.morningLock?.isFinal, true)

        // B. Watch-only night on a day with daytime WHOOP wear (10:00-18:00) MUST finalize cleanly (never stuck Provisional!)
        var daytimeOnlyWhoop: [Int: WhoopBleFiveMinBin] = [:]
        for m in stride(from: 10 * 60, to: 18 * 60, by: 5) {
            daytimeOnlyWhoop[m] = makeWhoopBin(dayStartEp: wakeStart, minute: m, bpm: 74, rmssd: 42, rrBeats: 240, motion: 0.08)
        }
        let resWatchNight = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw],
            whoopCacheByDate: [wakeIso: WhoopBleDailySensorCache(dateIso: wakeIso, deviceFamilyRaw: "whoop4", binsByMinute: daytimeOnlyWhoop, lastUpdatedEpoch: wakeStart + 18 * 3600)],
            existingHistory: [:],
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: profile, fusionMode: .autoBestOfBoth, hrvMethod: .whoop, calendar: cal,
                nowEpoch: Double(sleepEnd + 130 * 60) // 2h10m post-wake
            )
        )
        let dayWatchNight = try XCTUnwrap(resWatchNight[wakeIso])
        XCTAssertEqual(dayWatchNight.hrvSourceDeviceLabel, "Apple Watch")
        XCTAssertEqual(dayWatchNight.morningLock?.isFinal, true, "Watch-only night with daytime WHOOP wear must seal as Final after 2h instead of staying Provisional forever")

        // C. Live-only WHOOP overnight (isHistoricalAuthoritative = false) seals after 90 min, then upgrades ONCE when flash history arrives!
        var livePrevBins: [Int: WhoopBleFiveMinBin] = [:]
        var liveWakeBins: [Int: WhoopBleFiveMinBin] = [:]
        for (k, orig) in prevBins {
            var b = orig
            b.isHistoricalAuthoritative = false
            b.rmssdMs = 74.0
            livePrevBins[k] = b
        }
        for (k, orig) in wakeBins {
            var b = orig
            b.isHistoricalAuthoritative = false
            b.rmssdMs = 74.0
            liveWakeBins[k] = b
        }
        let liveCache: [String: WhoopBleDailySensorCache] = [
            prevIso: WhoopBleDailySensorCache(dateIso: prevIso, deviceFamilyRaw: "whoop4", binsByMinute: livePrevBins, lastUpdatedEpoch: sleepEnd),
            wakeIso: WhoopBleDailySensorCache(dateIso: wakeIso, deviceFamilyRaw: "whoop4", binsByMinute: liveWakeBins, lastUpdatedEpoch: sleepEnd)
        ]
        let resLiveSealed = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw],
            whoopCacheByDate: liveCache,
            existingHistory: [:],
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: profile, fusionMode: .autoBestOfBoth, hrvMethod: .whoop, calendar: cal,
                nowEpoch: Double(sleepEnd + 100 * 60) // 100 min post-wake
            )
        )
        let dayLiveSealed = try XCTUnwrap(resLiveSealed[wakeIso])
        XCTAssertEqual(dayLiveSealed.morningLock?.isFinal, true, "Complete live BLE WHOOP night must finalize after 90 min settle")
        XCTAssertEqual(dayLiveSealed.morningLock?.hasAuthoritativeWhoopHistory, false)

        // Later, authoritative historical offload catches up -> clean single-shot upgrade to historical HRV!
        let resAuthUpgrade = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw],
            whoopCacheByDate: whoopCache,
            existingHistory: resLiveSealed,
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: profile, fusionMode: .autoBestOfBoth, hrvMethod: .whoop, calendar: cal,
                nowEpoch: Double(sleepEnd + 180 * 60)
            )
        )
        let dayAuthUpgraded = try XCTUnwrap(resAuthUpgrade[wakeIso])
        XCTAssertEqual(dayAuthUpgraded.morningLock?.isFinal, true)
        XCTAssertEqual(dayAuthUpgraded.morningLock?.hasAuthoritativeWhoopHistory, true)
        XCTAssertGreaterThan(dayAuthUpgraded.hrvMs ?? 0, (dayLiveSealed.hrvMs ?? 999) + 3.0, "First-time authoritative historical flash arrival must upgrade a live-sealed lock once")

        // D. Past day with partial 55% coverage MUST finalize even while TODAY has an active WHOOP offload in flight!
        let partialWakeBins = wakeBins.filter { $0.key < 4 * 60 } // ~53% coverage
        let nextDayNow = Double(wakeStart + 36 * 3600) // Next day noon -> wakeIso is yesterday!
        let resPastDuringOffload = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [wakeIso: watchRaw],
            whoopCacheByDate: [
                prevIso: WhoopBleDailySensorCache(dateIso: prevIso, deviceFamilyRaw: "whoop4", binsByMinute: prevBins, lastUpdatedEpoch: sleepEnd),
                wakeIso: WhoopBleDailySensorCache(dateIso: wakeIso, deviceFamilyRaw: "whoop4", binsByMinute: partialWakeBins, lastUpdatedEpoch: sleepEnd)
            ],
            existingHistory: [:],
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: profile, fusionMode: .autoBestOfBoth, hrvMethod: .whoop, calendar: cal,
                isWhoopOffloadInFlight: true, // Today is offloading!
                nowEpoch: nextDayNow
            )
        )
        XCTAssertEqual(resPastDuringOffload[wakeIso]?.morningLock?.isFinal, true, "Past days must seal even with partial coverage and even while today has an active offload")

        // E. UI morningLockDisplayStatus NEVER degrades an already-final today lock back to Provisional during daytime offload!
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_lock_ui_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("lock_ui.json"))
        let todayIso = store.isoFormatter.string(from: Date())
        var sealedToday = dayA
        sealedToday.dateIso = todayIso
        store.realHistory[todayIso] = sealedToday
        store.dayOffset = 0
        store.whoopOffloadingHistory = true
        let status = try XCTUnwrap(store.morningLockDisplayStatus)
        XCTAssertTrue(status.isFinal, "An already-sealed morning lock MUST remain Final even while daytime WHOOP offload runs")
        XCTAssertFalse(status.isProvisional)
        XCTAssertTrue(status.summary.hasPrefix("Sellada"))
    }

    func testWhoop4RawOpticalDecoderAndWaveAnalyzer() throws {
        // Build a synthetic WHOOP 4.0 type-43 optical packet (`data_len == 1921`, `declaredLen == 1928`)
        func makeOpticalFrame(baseTs: UInt32, amplitude: Double, freqHz: Double, phaseOffset: Double = 0) -> [UInt8] {
            let declaredLen = 1928
            var f = [UInt8](repeating: 0, count: declaredLen + 4)
            f[0] = 0xAA
            f[1] = UInt8(declaredLen & 0xFF)
            f[2] = UInt8((declaredLen >> 8) & 0xFF)
            f[4] = Whoop4RawOptical.packetType // 43
            f[11] = UInt8(baseTs & 0xFF)
            f[12] = UInt8((baseTs >> 8) & 0xFF)
            f[13] = UInt8((baseTs >> 16) & 0xFF)
            f[14] = UInt8((baseTs >> 24) & 0xFF)
            for i in 0..<Whoop4RawOptical.sampleCount {
                let t = Double(i) / Double(Whoop4RawOptical.sampleRateHz)
                let val = Int((amplitude * sin(2.0 * Double.pi * freqHz * t + phaseOffset)).rounded())
                let raw24 = val < 0 ? (val + 0x1000000) : val
                let off = 42 + i * 4
                f[off] = UInt8(raw24 & 0xFF)
                f[off + 1] = UInt8((raw24 >> 8) & 0xFF)
                f[off + 2] = UInt8((raw24 >> 16) & 0xFF)
                f[off + 3] = 0x01
            }
            return f
        }

        // 1. Pulsatile 60 BPM (1.0 Hz) green PPG waveform decodes 419 s24 samples and estimates ~60 bpm
        var analyzer = WhoopOpticalWaveAnalyzer()
        var lastMetrics: WhoopOpticalLiveMetrics = .empty
        for sec in 0..<4 {
            let phase = Double(sec) * Double(Whoop4RawOptical.sampleCount) / Double(Whoop4RawOptical.sampleRateHz) * 2.0 * Double.pi * 1.0
            let raw = makeOpticalFrame(baseTs: 1_765_300_000 + UInt32(sec), amplitude: 4500.0, freqHz: 1.0, phaseOffset: phase)
            let batch = try XCTUnwrap(Whoop4RawOptical.decode(raw))
            XCTAssertEqual(batch.samples.count, 419)
            XCTAssertTrue(batch.pulseDetected)
            XCTAssertGreaterThanOrEqual(batch.perfusionPct, 40)
            lastMetrics = analyzer.ingest(batch)
        }
        let estBpm = try XCTUnwrap(lastMetrics.estimatedBpm)
        XCTAssertTrue((55...65).contains(estBpm), "1.0 Hz synthetic PPG must estimate ~60 bpm (got \(estBpm))")
        XCTAssertGreaterThanOrEqual(lastMetrics.signalQualityPct, 50)

        // 2. Air / off-wrist flatline must report pulseDetected = false and perfusion = 0
        let airFrame = makeOpticalFrame(baseTs: 1_765_300_010, amplitude: 15.0, freqHz: 1.0)
        let airBatch = try XCTUnwrap(Whoop4RawOptical.decode(airFrame))
        XCTAssertFalse(airBatch.pulseDetected)
        XCTAssertEqual(airBatch.perfusionPct, 0)
    }

    func testWhoop4HistoricalSkinContactWristEventsSignalQualityAndAmbientLight() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let wakeDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 0, minute: 0))!
        let dayStart = Int(wakeDate.timeIntervalSince1970)
        let wakeIso = "2026-12-10"

        // Bin A (01:00..01:05): On-wrist (`skinContact = 64`), high `signalQuality = 3000`, valid HR = 54 & clean RR -> KEPT!
        let binAStart = dayStart + 60 * 60
        var hrSamples: [HRSample] = []
        var rrSamples: [RRInterval] = []
        var scSamples: [SkinContactSample] = []
        var sqSamples: [SignalQualitySample] = []
        var ambSamples: [AmbientLightSample] = []
        for s in 0..<45 {
            let ts = binAStart + s
            hrSamples.append(HRSample(ts: ts, bpm: 54))
            rrSamples.append(RRInterval(ts: ts, rrMs: (s % 2 == 0) ? 1080 : 1140, srcChannel: .whoop4Historical))
            scSamples.append(SkinContactSample(ts: ts, raw: 64))
            sqSamples.append(SignalQualitySample(ts: ts, raw: 3000))
            ambSamples.append(AmbientLightSample(ts: ts, raw: 8))
        }

        // Bin B (01:05..01:10): Off-wrist (`skinContact = 0`), bogus HR = 138 & bogus RR -> REJECTED!
        let binBStart = dayStart + 65 * 60
        for s in 0..<200 {
            let ts = binBStart + s
            hrSamples.append(HRSample(ts: ts, bpm: 138))
            rrSamples.append(RRInterval(ts: ts, rrMs: 440, srcChannel: .whoop4Historical))
            scSamples.append(SkinContactSample(ts: ts, raw: 0))
        }

        // Bin C (01:10..01:15): Inside WRIST_OFF(10) -> WRIST_ON(9) event span -> bogus HR REJECTED!
        let binCStart = dayStart + 70 * 60
        let events: [WhoopEvent] = [
            WhoopEvent(ts: binCStart, kind: "WRIST_OFF(10)", payload: [:]),
            WhoopEvent(ts: binCStart + 240, kind: "WRIST_ON(9)", payload: [:])
        ]
        for s in 10..<60 {
            hrSamples.append(HRSample(ts: binCStart + s, bpm: 118))
        }

        // Bin D (01:15..01:20): On-wrist (`skinContact = 64`), optical dropout (`signalQuality = 10`) -> HR kept, RMSSD gated nil!
        let binDStart = dayStart + 75 * 60
        for s in 0..<45 {
            let ts = binDStart + s
            hrSamples.append(HRSample(ts: ts, bpm: 58))
            rrSamples.append(RRInterval(ts: ts, rrMs: (s % 2 == 0) ? 980 : 1060, srcChannel: .whoop4Historical))
            scSamples.append(SkinContactSample(ts: ts, raw: 64))
            sqSamples.append(SignalQualitySample(ts: ts, raw: 10))
        }

        let streams = Streams(
            hr: hrSamples,
            rr: rrSamples,
            events: events,
            skinContact: scSamples,
            ambientLight: ambSamples,
            signalQuality: sqSamples
        )

        var cache: [String: WhoopBleDailySensorCache] = [:]
        _ = DualSensorFusionEngine.ingestStreamsIntoCache(
            streams,
            family: .whoop4,
            cache: &cache,
            isHistoricalOffload: true,
            calendar: cal,
            nowEpoch: Int64(dayStart + 12 * 3600)
        )

        let bins = try XCTUnwrap(cache[wakeIso]?.binsByMinute)
        let binA = try XCTUnwrap(bins[60])
        XCTAssertEqual(binA.avgHrBpm, 54.0, accuracy: 0.2)
        XCTAssertNotNil(binA.rmssdMs, "On-wrist high signal_quality bin must preserve RMSSD")
        XCTAssertEqual(binA.meanSignalQuality, 3000)
        XCTAssertEqual(binA.ambientLightMedian, 8)

        let binB = try XCTUnwrap(bins[65])
        XCTAssertEqual(binB.avgHrBpm, 0.0, "Off-wrist skin_contact==0 HR must be completely filtered out")
        XCTAssertNil(binB.rmssdMs, "Off-wrist skin_contact==0 RR must not compute RMSSD")
        XCTAssertEqual(binB.offWristSec, 200)

        let binC = try XCTUnwrap(bins[70])
        XCTAssertEqual(binC.avgHrBpm, 0.0, "WRIST_OFF -> WRIST_ON event span must filter bogus HR")
        XCTAssertGreaterThanOrEqual(binC.offWristSec ?? 0, 40)

        let binD = try XCTUnwrap(bins[75])
        XCTAssertEqual(binD.avgHrBpm, 58.0, accuracy: 0.2)
        XCTAssertNil(binD.rmssdMs, "Low optical signal_quality <= 50 must gate RMSSD out")

        // Ambient light intelligence: lit room until 23:00 -> dark 23:05..07:00 with 1 spike at 02:30 -> sleepStart 23:20
        let prevStart = Int64(dayStart - 24 * 3600)
        let sleepStart = prevStart + 23 * 3600 + 20 * 60 // 23:20
        let sleepEnd = Int64(dayStart) + 7 * 3600        // 07:00
        var nightBins: [WhoopBleFiveMinBin] = []
        // 22:30..23:00 lit bedroom (ambient ~320)
        for m in stride(from: 22 * 60 + 30, to: 23 * 60 + 5, by: 5) {
            nightBins.append(WhoopBleFiveMinBin(
                minuteOfDay: m, epochSec: prevStart + Int64(m * 60),
                avgHrBpm: 62, minHrBpm: 60, maxHrBpm: 65, hrSampleCount: 60,
                ambientLightMedian: 320, ambientLightMax: 360
            ))
        }
        // 23:05..07:00 dark bedroom (ambient ~8), with one bright phone/bathroom spike at 02:30 (max 450)
        var ep = prevStart + 23 * 3600 + 5 * 60
        while ep <= sleepEnd {
            let isSpike = (ep == Int64(dayStart) + 2 * 3600 + 30 * 60)
            let mod = Int(((ep - prevStart) / 60) % 1440)
            nightBins.append(WhoopBleFiveMinBin(
                minuteOfDay: mod, epochSec: ep,
                avgHrBpm: 52, minHrBpm: 50, maxHrBpm: 55, hrSampleCount: 60,
                ambientLightMedian: isSpike ? 180 : 8,
                ambientLightMax: isSpike ? 450 : 12
            ))
            ep += 300
        }

        let detectedLightsOut = try XCTUnwrap(
            DualSensorFusionEngine.detectAmbientLightsOutEpoch(sleepStartEpoch: sleepStart, nightBins: nightBins)
        )
        XCTAssertEqual(detectedLightsOut, prevStart + 23 * 3600 + 5 * 60, "Lights-out must lock onto the first dark 5-min bin (23:05)")

        let resolvedAmb = try XCTUnwrap(SmartWakeEngine.resolveSleepLatency(
            explicitLightsOutDate: nil,
            asleepStartDate: Date(timeIntervalSince1970: TimeInterval(sleepStart)),
            ambientLightsOutDate: Date(timeIntervalSince1970: TimeInterval(detectedLightsOut))
        ))
        XCTAssertEqual(resolvedAmb.latencyMinutes, 15)
        XCTAssertEqual(resolvedAmb.sourceLabel, "Luz ambiental WHOOP")

        // Explicit manual lights-out still takes priority over ambient sensor!
        let resolvedManual = try XCTUnwrap(SmartWakeEngine.resolveSleepLatency(
            explicitLightsOutDate: Date(timeIntervalSince1970: TimeInterval(sleepStart - 10 * 60)),
            asleepStartDate: Date(timeIntervalSince1970: TimeInterval(sleepStart)),
            ambientLightsOutDate: Date(timeIntervalSince1970: TimeInterval(detectedLightsOut))
        ))
        XCTAssertEqual(resolvedManual.latencyMinutes, 10)
        XCTAssertEqual(resolvedManual.sourceLabel, "Luces apagadas")

        let spikes = try XCTUnwrap(DualSensorFusionEngine.countNocturnalLightSpikes(
            sleepStartEpoch: sleepStart, sleepEndEpoch: sleepEnd, nightBins: nightBins
        ))
        XCTAssertEqual(spikes, 1, "Single nocturnal bright-light interruption at 02:30 must count as 1 spike")

        // Daytime outdoor daylight fallback (6 bright bins >= 2500 ADC = 30 min)
        let brightDayBins = (0..<6).map { i in
            WhoopBleFiveMinBin(
                minuteOfDay: 12 * 60 + i * 5,
                epochSec: Int64(dayStart + (12 * 60 + i * 5) * 60),
                avgHrBpm: 72, minHrBpm: 68, maxHrBpm: 78, hrSampleCount: 60,
                ambientLightMedian: 4200, ambientLightMax: 5000
            )
        }
        XCTAssertEqual(
            DualSensorFusionEngine.estimateWhoopDaylightMinutes(dayBins: brightDayBins, sleepStartEpoch: sleepStart, sleepEndEpoch: sleepEnd),
            30
        )
    }

    func testWhoop4HapticsBodyLocationAndAdvertisingRenamePayloads() {
        // 1. All 7 native WHOOP 4.0 preset haptic patterns (`RUN_HAPTICS_PATTERN` cmd 79)
        XCTAssertEqual(WhoopHapticPattern.allCases.count, 7)
        XCTAssertEqual(WhoopHapticPattern.velocityLossAlert.whoop4Payload(), [0x03, 0x02, 0x00, 0x00, 0x00])
        XCTAssertEqual(WhoopHapticPattern.restReady.whoop4Payload(loops: 3), [0x02, 0x03, 0x00, 0x00, 0x00])
        XCTAssertEqual(WhoopHapticPattern.strongAlarm.whoop4Payload(loops: 9), [0x06, 0x05, 0x00, 0x00, 0x00], "Loops must clamp cleanly to 1...5")
        XCTAssertEqual(WhoopHapticPattern.whoop4TimedTriggerPayload, [0x02, 0x01, 0x00, 0x00, 0x00])
        XCTAssertEqual(WhoopHapticPattern.pulseSoft.whoop4TimedPulses(), [WhoopHapticPulseStep(onMs: 180, gapAfterMs: 0)])
        XCTAssertEqual(WhoopHapticPattern.doubleTap.whoop4TimedPulses()?.count, 2)
        XCTAssertEqual(WhoopHapticPattern.velocityLossAlert.whoop4TimedPulses()?.count, 3)
        XCTAssertEqual(WhoopHapticPattern.zoneAlert.whoop4TimedPulses(), [WhoopHapticPulseStep(onMs: 420, gapAfterMs: 0)])
        XCTAssertNil(WhoopHapticPattern.strongAlarm.whoop4TimedPulses(), "Alarm must remain uncut long hardware buzz")

        // 2. Body Location Probe (`GET_BODY_LOCATION_AND_STATUS` cmd 84) WHOOP 4.0 decoding
        let wristFrame: [UInt8] = [0xAA, 0x09, 0x00, 0x00, 0x24, 0x00, 0x54, 0x01, 0x01, 0x5A, 0x00, 0xDE, 0xAD, 0xBE, 0xEF]
        let wristLoc = WhoopBodyLocationReading.decode(frame: wristFrame, family: .whoop4, prevPayloadHex: nil)
        XCTAssertEqual(wristLoc.locationCode, 1)
        XCTAssertEqual(wristLoc.locationRawLabel, "WRIST")
        XCTAssertEqual(wristLoc.spanishLabel, "Muñeca")
        XCTAssertEqual(wristLoc.confidenceRaw, 90)
        XCTAssertTrue(wristLoc.rawReport.contains("location:   1  (WRIST)"))

        var bicepFrame = wristFrame
        bicepFrame[8] = 0x02 // BICEP
        let bicepLoc = WhoopBodyLocationReading.decode(frame: bicepFrame, family: .whoop4, prevPayloadHex: wristLoc.payloadHex)
        XCTAssertEqual(bicepLoc.spanishLabel, "Bíceps")
        XCTAssertTrue(bicepLoc.rawReport.contains("@01:01→02"))

        // 3. BLE Advertising Name (`SET_ADVERTISING_NAME_HARVARD` cmd 77) UTF-8 clamping
        let shortPayload = WhoopCommand.advertisingNamePayload("WHOOP Aitor")
        XCTAssertEqual(Array(shortPayload.prefix(2)), [0x00, 0x00])
        XCTAssertEqual(shortPayload.last, 0x00)
        XCTAssertEqual(shortPayload.count, 2 + "WHOOP Aitor".utf8.count + 1)

        let longPayload = WhoopCommand.advertisingNamePayload("WHOOP Aitor Entrenamiento Fuerza 2026")
        XCTAssertLessThanOrEqual(longPayload.count, 2 + WhoopCommand.maxAdvertisingNameBytes + 1)
        XCTAssertEqual(longPayload.last, 0x00)
    }

    func testCircadianDigitalTwinForgerKronauerCalendarAndStrapFitGuard() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let targetDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 0, minute: 0))!
        let targetIso = "2026-12-10"
        let targetDayStart = Int64(targetDate.timeIntervalSince1970)

        // Build 3 days of real sleep (23:30 -> 07:00, HR nadir 04:30) + WHOOP ambient light (bright morning, dim evening)
        var history: [String: RealBiometricDaySummary] = [:]
        var cache: [String: WhoopBleDailySensorCache] = [:]
        for offset in -2...0 {
            let dt = cal.date(byAdding: .day, value: offset, to: targetDate)!
            let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
            let dayStart = Int64(dt.timeIntervalSince1970)
            let sleepStart = dayStart - 30 * 60      // 23:30 prev night
            let sleepEnd = dayStart + 7 * 3600       // 07:00 wake
            var d = RealBiometricDaySummary(dateIso: iso)
            d.asleepMinutes = 430
            if offset == 0 {
                d.daylightMinutes = 42 // Real Apple Watch `timeInDaylight`
            }
            d.sleepSession = SleepSessionDetail(
                startEpochSec: sleepStart,
                endEpochSec: sleepEnd,
                nadirMinuteOfDay: 4 * 60 + 30
            )
            history[iso] = d

            var bins: [Int: WhoopBleFiveMinBin] = [:]
            for m in stride(from: 0, to: 1440, by: 5) {
                let amb: Int
                if m >= 7 * 60 + 15 && m <= 8 * 60 + 30 {
                    amb = 4200 // Strong morning sunlight anchor
                } else if m >= 9 * 60 && m <= 20 * 60 {
                    amb = 350  // Normal indoor daylight
                } else {
                    amb = 6    // Dark evening & sleep
                }
                bins[m] = WhoopBleFiveMinBin(
                    minuteOfDay: m,
                    epochSec: dayStart + Int64(m * 60),
                    avgHrBpm: (m < 7 * 60) ? 52.0 : 68.0,
                    minHrBpm: 50.0,
                    maxHrBpm: 74.0,
                    hrSampleCount: 60,
                    meanSignalQuality: 2850,
                    ambientLightMedian: amb,
                    ambientLightMax: amb + 10
                )
            }
            cache[iso] = WhoopBleDailySensorCache(dateIso: iso, deviceFamilyRaw: "whoop4", binsByMinute: bins, lastUpdatedEpoch: dayStart + 86_000)
        }

        // Calendar day brief with a meeting 15:00-16:00 -> Peak Strength window (around 15:00-18:00) aligns cleanly with 16:00+!
        let meeting = CalendarEventDigest(
            id: "ev_1",
            calendarId: "cal_work",
            calendarName: "Trabajo",
            startEpoch: TimeInterval(targetDayStart + 15 * 3600),
            endEpoch: TimeInterval(targetDayStart + 16 * 3600),
            isAllDay: false,
            category: .work,
            redactedTitle: "Reunión equipo",
            hasLocation: false,
            sourceTag: "Apple"
        )
        let nowAfternoon = Date(timeIntervalSince1970: TimeInterval(targetDayStart + 13 * 3600))
        let calBrief = CalendarContextAnalyzer.buildDayBrief(
            date: targetDate,
            allEvents: [meeting],
            now: nowAfternoon,
            calendar: cal
        )
        let twin = try XCTUnwrap(CircadianDigitalTwinEngine.evaluate(
            dateIso: targetIso,
            history: history,
            whoopCache: cache,
            calendarBrief: calBrief,
            now: nowAfternoon,
            calendar: cal
        ))

        XCTAssertFalse(twin.hasAmbientLightData, "WHOOP rear photodiode light must not drive circadian metrics")
        XCTAssertNil(twin.lightHygieneScore, "Photodiode light hygiene score must stay nil")
        XCTAssertEqual(twin.watchDaylightMinutes, 42, "Real Apple Watch timeInDaylight must surface cleanly")
        XCTAssertEqual(twin.morningAnchorLightMinutes, 0)
        XCTAssertEqual(twin.eveningBrightLightMinutes, 0)
        XCTAssertEqual(twin.nocturnalLightSpikes, 0)
        XCTAssertNotNil(twin.calendarAlignedSummary, "Peak Strength window must intersect with free calendar slot")
        XCTAssertFalse(twin.shouldTriggerDlmoHapticNow, "Afternoon must not trigger evening DLMO haptic")

        // Verify DLMO evening haptic fires cleanly on schedule when entering the DLMO window (without relying on WHOOP photodiode)
        let dlmoMod = twin.dlmoMinuteOfDay
        let nowAtDlmo = Date(timeIntervalSince1970: TimeInterval(targetDayStart + Int64(dlmoMod) * 60))
        let twinAtDlmo = try XCTUnwrap(CircadianDigitalTwinEngine.evaluate(
            dateIso: targetIso,
            history: history,
            whoopCache: cache,
            calendarBrief: calBrief,
            now: nowAtDlmo,
            calendar: cal
        ))
        XCTAssertTrue(twinAtDlmo.shouldTriggerDlmoHapticNow, "Entering DLMO evening window must arm the gentle wrist reminder")

        // Verify Strap Fit Guard: healthy 2850 quality -> .optimal; 2 consecutive low-quality nights -> .poorFit
        let optFit = try XCTUnwrap(WhoopStrapFitEvaluator.evaluate(dateIso: targetIso, history: history, whoopCache: cache, calendar: cal))
        XCTAssertEqual(optFit.severity, .optimal)

        var poorCache = cache
        for iso in ["2026-12-09", "2026-12-10"] {
            if var dayC = poorCache[iso] {
                for m in stride(from: 0, to: 7 * 60, by: 5) {
                    dayC.binsByMinute[m]?.meanSignalQuality = 110
                }
                poorCache[iso] = dayC
            }
        }
        let poorFit = try XCTUnwrap(WhoopStrapFitEvaluator.evaluate(dateIso: targetIso, history: history, whoopCache: poorCache, calendar: cal))
        XCTAssertEqual(poorFit.severity, .poorFit)
        XCTAssertGreaterThanOrEqual(poorFit.consecutiveDegradedNights, 2)
    }

    func testPpg437SystolicPeaksVagalResonanceCardioCoachAndOrthostaticMorphology() throws {
        // 1. Generate 32 seconds of synthetic 437 Hz PPG with heart rate modulated sinusoidally at 5.5 rpm (62 ± 10 bpm)
        let fs = Double(Whoop4RawOptical.sampleRateHz)
        let totalSamples = Int(fs * 32.0)
        var phase = 0.0
        var allSamples: [Int32] = []
        allSamples.reserveCapacity(totalSamples)
        for i in 0..<totalSamples {
            let t = Double(i) / fs
            let hrInst = 62.0 + 10.0 * sin(2.0 * Double.pi * (5.5 / 60.0) * t)
            phase += 2.0 * Double.pi * (hrInst / 60.0) / fs
            // Sharp systolic peak + smaller secondary dicrotic harmonic
            let pMod = phase.truncatingRemainder(dividingBy: 2.0 * Double.pi)
            let sys = 4500.0 * exp(-pow((pMod - 1.0) / 0.28, 2.0))
            let dic = 1800.0 * exp(-pow((pMod - 2.6) / 0.42, 2.0))
            allSamples.append(Int32((sys + dic - 1200.0).rounded()))
        }

        var extractor = Ppg437SystolicPeakExtractor(sampleRateHz: fs)
        var beats: [PpgDetectedBeat] = []
        var offset = 0
        while offset + 419 <= allSamples.count {
            let slice = Array(allSamples[offset..<(offset + 419)])
            let sum = Whoop4RawOptical.summarizeBatch(slice)
            let batch = WhoopOpticalBatch(
                baseTs: 1_765_300_000 + offset / 419,
                sampleRateHz: 437,
                samples: slice,
                normalizedWave: sum.normalizedWave,
                peakToPeakRaw: sum.peakToPeakRaw,
                perfusionPct: sum.perfusionPct,
                pulseDetected: sum.pulseDetected
            )
            beats.append(contentsOf: extractor.ingest(batch))
            offset += 419
        }
        XCTAssertGreaterThanOrEqual(beats.count, 24, "437 Hz systolic peak extractor must detect ~30 beats across 32 s")

        let metricsAt55 = VagalResonanceAnalyzer.evaluateCoherence(beats: beats, targetRpm: 5.5, elapsedSec: 32.0)
        let metricsAt75 = VagalResonanceAnalyzer.evaluateCoherence(beats: beats, targetRpm: 7.5, elapsedSec: 32.0)
        XCTAssertGreaterThanOrEqual(metricsAt55.coherencePct, 70, "Coherence at true 5.5 rpm modulation must be high (got \(metricsAt55.coherencePct))")
        XCTAssertGreaterThan(metricsAt55.coherencePct, metricsAt75.coherencePct + 20, "Matched 5.5 rpm must beat off-resonance 7.5 rpm")
        XCTAssertGreaterThanOrEqual(metricsAt55.rsaSwingBpm, 12.0)

        let sweepBest = try XCTUnwrap(VagalResonanceAnalyzer.pickBestResonanceStage([
            VagalResonanceAnalyzer.makeStageResult(rpm: 6.5, metrics: metricsAt75),
            VagalResonanceAnalyzer.makeStageResult(rpm: 5.5, metrics: metricsAt55)
        ]))
        XCTAssertEqual(sweepBest.rpm, 5.5)

        // 2. Arterial Dicrotic Reflection Index on ensemble-averaged clean cardiac cycles
        let cleanCycle: [Double] = (0..<100).map { idx in
            let x = Double(idx)
            let sys = exp(-pow((x - 20.0) / 8.0, 2.0))
            let dic = 0.44 * exp(-pow((x - 52.0) / 11.0, 2.0))
            return min(1.0, sys + dic)
        }
        let morphology = try XCTUnwrap(ArterialWaveformAnalyzer.analyze(
            cycles: Array(repeating: cleanCycle, count: 25),
            cycleDurationsMs: Array(repeating: 960.0, count: 25)
        ))
        XCTAssertGreaterThanOrEqual(morphology.waveformConsistency, 0.95)
        XCTAssertTrue((35.0...55.0).contains(morphology.reflectionIndexPct), "Dicrotic RI should match synthetic ~44% (got \(morphology.reflectionIndexPct))")

        // 3. Morning Orthostatic Test Evaluator (optimal vs sympathetic overload)
        let supineHealthy = (0..<40).map { i in (i % 2 == 0) ? 1060.0 : 1120.0 } // ~55 bpm
        let standingHealthy: [Double] = (0..<40).map { i in
            if (9..<21).contains(i) { return 780.0 }   // Shortest RR around beat 15
            if (24..<36).contains(i) { return 930.0 }  // Longest rebound RR around beat 30 -> Ewing 30:15 = 1.19
            return 880.0                               // ~68 bpm (+13 bpm delta)
        }
        let orthoOpt = try XCTUnwrap(OrthostaticTestEvaluator.evaluate(
            dateIso: "2026-12-10",
            supineIbIs: supineHealthy,
            standingIbIs: standingHealthy,
            arterialWaveform: morphology
        ))
        XCTAssertEqual(orthoOpt.verdict, .optimal)
        XCTAssertGreaterThanOrEqual(orthoOpt.ewingRatio3015 ?? 0, 1.10)

        let standingOverload = Array(repeating: 680.0, count: 40) // ~88 bpm (+33 bpm jump!)
        let orthoOver = try XCTUnwrap(OrthostaticTestEvaluator.evaluate(
            dateIso: "2026-12-10",
            supineIbIs: supineHealthy,
            standingIbIs: standingOverload,
            arterialWaveform: nil
        ))
        XCTAssertEqual(orthoOver.verdict, .sympatheticOverload)

        // 4. Silent Haptic Cardio Zone Coach state machine (hysteresis, 12s persistence, 35s cooldown)
        var cardio = CardioZoneHapticStateMachine(minBpm: 130, maxBpm: 145, hysteresisBpm: 2, persistenceSec: 12.0, cooldownSec: 35.0)
        XCTAssertNil(cardio.ingest(hrBpm: 138, timestampEpoch: 0))
        XCTAssertNil(cardio.ingest(hrBpm: 129, timestampEpoch: 15), "1 bpm inside hysteresis margin must NOT buzz")
        XCTAssertNil(cardio.ingest(hrBpm: 150, timestampEpoch: 20))
        XCTAssertNil(cardio.ingest(hrBpm: 150, timestampEpoch: 28), "8 s excursion (< 12 s) must NOT buzz yet")
        XCTAssertEqual(cardio.ingest(hrBpm: 150, timestampEpoch: 33), .easeOff, "Sustained > 12 s above zone must emit .easeOff")
        XCTAssertNil(cardio.ingest(hrBpm: 151, timestampEpoch: 45), "Inside 35 s cooldown must NOT spam")
        XCTAssertEqual(cardio.ingest(hrBpm: 138, timestampEpoch: 50), .backInZone, "Returning to target zone emits .backInZone")
        XCTAssertNil(cardio.ingest(hrBpm: 122, timestampEpoch: 70))
        XCTAssertEqual(cardio.ingest(hrBpm: 122, timestampEpoch: 84), .pushFaster, "Sustained below zone after cooldown emits .pushFaster")
    }

    @MainActor
    func testWhoopBicepPlacementCalibrationAndBioLabPersistence() throws {
        XCTAssertEqual(WhoopEffectivePlacement.wrist.sleepStillnessMotionThresholdG, 0.025, accuracy: 0.0001)
        XCTAssertEqual(WhoopEffectivePlacement.bicep.sleepStillnessMotionThresholdG, 0.020, accuracy: 0.0001)
        XCTAssertEqual(WhoopEffectivePlacement.bicep.vbtVelocityScale, 1.0, accuracy: 0.001)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_biolab_persist_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let url = tmpDir.appendingPathComponent("state.json")

        let store = ImprovingStore(persistenceURL: url)
        let bicepFrame: [UInt8] = [0xAA, 0x09, 0x00, 0x00, 0x24, 0x00, 0x54, 0x01, 0x02, 0x5A, 0x00, 0xDE, 0xAD, 0xBE, 0xEF]
        let loc = WhoopBodyLocationReading.decode(frame: bicepFrame, family: .whoop4, prevPayloadHex: nil)
        store.handleBodyLocationCalibration(loc)
        XCTAssertEqual(store.effectiveWhoopPlacement, .bicep)

        store.personalVagalResonanceRpm = 5.5
        store.whoopCircadianDlmoHapticEnabled = false
        let sampleOrtho = try XCTUnwrap(OrthostaticTestEvaluator.evaluate(
            dateIso: "2026-12-10",
            supineIbIs: Array(repeating: 1050.0, count: 25),
            standingIbIs: Array(repeating: 880.0, count: 25),
            arterialWaveform: nil
        ))
        store.orthostaticTestHistory = [sampleOrtho]
        store.persistState(immediate: true)

        let reloaded = ImprovingStore(persistenceURL: url)
        XCTAssertEqual(reloaded.effectiveWhoopPlacement, .bicep)
        XCTAssertEqual(reloaded.personalVagalResonanceRpm, 5.5)
        XCTAssertFalse(reloaded.whoopCircadianDlmoHapticEnabled)
        XCTAssertEqual(reloaded.orthostaticTestHistory.first?.id, sampleOrtho.id)
    }

    // MARK: - v1.3.1 Regressions: Fast Pipelined WHOOP Sync, WRF1 Binary WAL Codec & Zero-Alloc Decoder Parity

    private func makeSyntheticWhoop4V24Frame(
        unix: UInt32,
        hr: UInt8,
        rrs: [UInt16],
        gx: Float = 0.12,
        gy: Float = 0.98,
        gz: Float = -0.05,
        skinContact: UInt8 = 1,
        spo2Red: UInt16 = 1240,
        spo2Ir: UInt16 = 3420,
        skinTempRaw: UInt16 = 845,
        ambient: UInt16 = 18,
        respRaw: UInt16 = 1420,
        signalQuality: UInt16 = 94
    ) -> [UInt8] {
        // Payload starts at frame offset 7 (after [SOF, lenL, lenH, crc8, type=47, seq=24, cmd=0])
        var pay = [UInt8](repeating: 0, count: 80) // frame[7..<87] covers offsets up to 84
        func writeU16(_ frameOff: Int, _ v: UInt16) {
            let p = frameOff - 7
            pay[p] = UInt8(v & 0xFF)
            pay[p + 1] = UInt8((v >> 8) & 0xFF)
        }
        func writeU32(_ frameOff: Int, _ v: UInt32) {
            let p = frameOff - 7
            pay[p] = UInt8(v & 0xFF)
            pay[p + 1] = UInt8((v >> 8) & 0xFF)
            pay[p + 2] = UInt8((v >> 16) & 0xFF)
            pay[p + 3] = UInt8((v >> 24) & 0xFF)
        }
        writeU32(11, unix)
        pay[21 - 7] = hr
        pay[22 - 7] = UInt8(min(rrs.count, 4))
        for (idx, rr) in rrs.prefix(4).enumerated() {
            writeU16(23 + idx * 2, rr)
        }
        writeU32(40, gx.bitPattern)
        writeU32(44, gy.bitPattern)
        writeU32(48, gz.bitPattern)
        pay[55 - 7] = skinContact
        writeU16(68, spo2Red)
        writeU16(70, spo2Ir)
        writeU16(72, skinTempRaw)
        writeU16(74, ambient)
        writeU16(80, respRaw)
        writeU16(82, signalQuality)
        return frameFromPayload(pay, type: 47, seq: 24, cmd: 0)
    }

    func testWhoopRawChunkBinaryCodecRoundTripAndFastDecoderParity() throws {
        let baseUnix: UInt32 = 1_765_320_000
        var frames: [[UInt8]] = []
        for s in 0..<24 {
            frames.append(makeSyntheticWhoop4V24Frame(
                unix: baseUnix + UInt32(s),
                hr: UInt8(54 + (s % 5)),
                rrs: [UInt16(980 + (s % 2 == 0 ? 35 : -35)), UInt16(1005)],
                skinContact: 1,
                ambient: UInt16(10 + s),
                signalQuality: UInt16(90 + (s % 7))
            ))
        }
        // Append a real WHOOP 4.0 WRIST_ON EVENT frame (type 48, cmd=9, event_timestamp@8) to verify mixed chunks!
        var evPay = [UInt8](repeating: 0, count: 8)
        let evTs = baseUnix + 10
        evPay[1] = UInt8(evTs & 0xFF)
        evPay[2] = UInt8((evTs >> 8) & 0xFF)
        evPay[3] = UInt8((evTs >> 16) & 0xFF)
        evPay[4] = UInt8((evTs >> 24) & 0xFF)
        frames.append(frameFromPayload(evPay, type: 48, seq: 1, cmd: 9))

        // 1. WRF1 binary codec round-trip & size advantage over JSON
        let env = WhoopRawChunkEnvelope(
            family: .whoop4,
            deviceClockRef: Int(baseUnix + 30),
            wallClockRef: Int(baseUnix + 30),
            sessionOldestUnix: Int(baseUnix - 3600),
            sessionNewestUnix: Int(baseUnix + 30),
            rawFrames: frames
        )
        let encoded = WhoopRawChunkCodec.encode(env)
        XCTAssertTrue(WhoopRawChunkCodec.isRawChunkBlob(encoded))
        let decodedEnv = try XCTUnwrap(WhoopRawChunkCodec.decode(encoded))
        XCTAssertEqual(decodedEnv, env)

        // 2. Zero-allocation fast decoder must match full schema parseFrame + extractHistoricalStreams bit-for-bit!
        let referenceParsed = frames.compactMap { f -> ParsedFrame? in
            let p = parseFrame(f, family: .whoop4)
            return p.ok ? p : nil
        }
        let referenceStreams = extractHistoricalStreams(
            referenceParsed,
            deviceClockRef: env.deviceClockRef,
            wallClockRef: env.wallClockRef,
            family: .whoop4,
            sessionOldestUnix: env.sessionOldestUnix,
            sessionNewestUnix: env.sessionNewestUnix,
            wallNow: env.wallClockRef + 60
        )
        let fastStreams = extractHistoricalStreamsFast(
            rawFrames: frames,
            deviceClockRef: env.deviceClockRef,
            wallClockRef: env.wallClockRef,
            family: .whoop4,
            sessionOldestUnix: env.sessionOldestUnix,
            sessionNewestUnix: env.sessionNewestUnix,
            wallNow: env.wallClockRef + 60
        )
        XCTAssertEqual(fastStreams, referenceStreams, "Fast WHOOP 4.0 historical decoder must be 100% bit-identical to parseFrame + extractHistoricalStreams")
        XCTAssertEqual(fastStreams.hr.count, 24)
        XCTAssertEqual(fastStreams.rr.count, 48)
        XCTAssertEqual(fastStreams.skinContact.count, 24)
        XCTAssertEqual(fastStreams.ambientLight.count, 24)
        XCTAssertEqual(fastStreams.signalQuality.count, 24)
        XCTAssertEqual(fastStreams.events.count, 1)

        // Binary wire envelope must be dramatically smaller than text JSON encoding of Streams
        let jsonBytes = try JSONEncoder().encode(fastStreams).count
        XCTAssertLessThan(encoded.count * 2, jsonBytes, "WRF1 raw binary chunk must be >2x smaller than Streams JSON")
    }

    func testWhoopFastBatchContinuationAckRetryAndThroughputEta() throws {
        // 1. Fast batch continuation skips redundant GET_DATA_RANGE on batches 0..3 when backlog > 64,
        //    forces hardware recalibration on batch 4 (every 5th), and never skips near the tail (<= 64 pages).
        for idx in 0..<4 {
            XCTAssertTrue(WhoopOffloadProgressCalculator.shouldFastContinueWithoutRangeProbe(
                receivedRecords: true,
                trimAdvanced: true,
                chunksInBatch: 12,
                batchIndex: idx,
                remainingPagesEstimate: 12_000,
                liveImuStreaming: false,
                isReady: true
            ))
        }
        XCTAssertFalse(WhoopOffloadProgressCalculator.shouldFastContinueWithoutRangeProbe(
            receivedRecords: true,
            trimAdvanced: true,
            chunksInBatch: 12,
            batchIndex: 4,
            remainingPagesEstimate: 12_000,
            liveImuStreaming: false,
            isReady: true
        ), "Every 5th batch must force a fresh GET_DATA_RANGE calibration probe")
        XCTAssertFalse(WhoopOffloadProgressCalculator.shouldFastContinueWithoutRangeProbe(
            receivedRecords: true,
            trimAdvanced: true,
            chunksInBatch: 12,
            batchIndex: 1,
            remainingPagesEstimate: 48,
            liveImuStreaming: false,
            isReady: true
        ), "Near tail (<= 64 pages) must run GET_DATA_RANGE before launching another batch")
        XCTAssertFalse(WhoopOffloadProgressCalculator.shouldFastContinueWithoutRangeProbe(
            receivedRecords: true,
            trimAdvanced: false,
            chunksInBatch: 12,
            batchIndex: 1,
            remainingPagesEstimate: 12_000,
            liveImuStreaming: false,
            isReady: true
        ), "Stagnant trim cursor must NEVER fast-continue")

        // 2. Fast ACK retry cuts dead-air timeout from 3.5s to 1.0s
        XCTAssertEqual(WhoopOffloadProgressCalculator.ackRetryDelaySeconds(usedFastNoResponse: true), 1.0, accuracy: 0.001)
        XCTAssertEqual(WhoopOffloadProgressCalculator.ackRetryDelaySeconds(usedFastNoResponse: false), 2.5, accuracy: 0.001)

        // 3. Throughput & ETA calculator suppresses noisy early flashes and computes truthful rate/ETA
        XCTAssertNil(WhoopOffloadProgressCalculator.estimateThroughputAndEta(
            startBacklogPages: 1000, currentBacklogPages: 995, elapsedSeconds: 1.0
        ))
        let stats = try XCTUnwrap(WhoopOffloadProgressCalculator.estimateThroughputAndEta(
            startBacklogPages: 10_000, currentBacklogPages: 8_000, elapsedSeconds: 100.0
        ))
        XCTAssertEqual(stats.pagesPerSecond, 20.0, accuracy: 0.01)
        XCTAssertEqual(stats.estimatedSecondsRemaining, 400)

        let formatted = try XCTUnwrap(WhoopOffloadProgressCard.formatThroughputAndEta(
            pagesPerSecond: stats.pagesPerSecond,
            etaSeconds: stats.estimatedSecondsRemaining
        ))
        XCTAssertTrue(formatted.contains("20 págs/s"))
        XCTAssertTrue(formatted.contains("~7 min"))
    }

    @MainActor
    func testSqliteWalRawChunkReplayZeroLossRecovery() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_wrf1_replay_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let url = tmpDir.appendingPathComponent("state.json")

        let nowSec = Int(Date().timeIntervalSince1970) - 600
        var frames: [[UInt8]] = []
        for s in 0..<20 {
            frames.append(makeSyntheticWhoop4V24Frame(
                unix: UInt32(nowSec + s),
                hr: 61,
                rrs: [980, 995],
                skinContact: 1,
                ambient: 42,
                signalQuality: 96
            ))
        }
        let env = WhoopRawChunkEnvelope(
            family: .whoop4,
            deviceClockRef: nowSec + 20,
            wallClockRef: nowSec + 20,
            sessionOldestUnix: nowSec - 3600,
            sessionNewestUnix: nowSec + 20,
            rawFrames: frames
        )

        let store = ImprovingStore(persistenceURL: url)
        store.persistState(immediate: true)
        let rowId = store.sqliteStore.appendWhoopPendingRawChunk(env)
        XCTAssertNotNil(rowId, "Binary WRF1 chunk must insert into SQLite WAL whoop_pending_chunks cleanly")

        // Simulate abrupt app termination before compaction: fresh store reload must replay & decode WRF1 losslessly!
        let reloaded = ImprovingStore(persistenceURL: url)
        let totalHrSamples = reloaded.whoopSensorCacheByDate.values
            .flatMap { $0.binsByMinute.values }
            .reduce(0) { $0 + $1.hrCount }
        XCTAssertEqual(totalHrSamples, 20, "All 20 HR records from uncompacted WRF1 binary WAL chunk must survive cold restart")
    }

    func testWhoopSyncFollowUpBatchLiveWriteToleranceAndManualStaleRangeGuard() {
        // 1. Hardware range comparison: if trim advanced and strap recorded +5 live pages during a short batch,
        //    shouldLaunchFollowUpBatch must CONTINUE draining instead of aborting prematurely!
        XCTAssertTrue(WhoopOffloadProgressCalculator.shouldLaunchFollowUpBatch(
            freshBacklogPages: 45_505,
            previousBatchBacklogPages: 45_500,
            currentChunkUnix: nil,
            newestUnix: nil,
            trimAdvanced: true
        ), "Active drain with advancing trim cursor and +5 live-written pages must NOT prematurely abort")

        // Stagnant trim cursor with non-decreasing backlog must STILL stop to prevent infinite loops
        XCTAssertFalse(WhoopOffloadProgressCalculator.shouldLaunchFollowUpBatch(
            freshBacklogPages: 45_505,
            previousBatchBacklogPages: 45_500,
            currentChunkUnix: nil,
            newestUnix: nil,
            trimAdvanced: false
        ), "Stagnant trim cursor with fresh >= prev must stop cleanly")

        // Strictly shrinking hardware backlog continues regardless
        XCTAssertTrue(WhoopOffloadProgressCalculator.shouldLaunchFollowUpBatch(
            freshBacklogPages: 45_000,
            previousBatchBacklogPages: 46_000,
            currentChunkUnix: nil,
            newestUnix: nil,
            trimAdvanced: true
        ))

        // 2. Manual sync must NEVER skip on stale cached `pagesBehind == 0` before fresh GET_DATA_RANGE arrives
        XCTAssertFalse(WhoopIncrementalSyncGate.shouldSkipOffload(
            trigger: .manual,
            pagesBehind: 0,
            newestUnix: nil,
            lastSyncedChunkUnix: 1_765_300_000,
            nowUnix: 1_765_300_100,
            hasFreshDataRange: false
        ), "Stale 0-page backlog must NEVER skip a user-initiated manual sync")

        XCTAssertTrue(WhoopIncrementalSyncGate.shouldSkipOffload(
            trigger: .manual,
            pagesBehind: 0,
            newestUnix: nil,
            lastSyncedChunkUnix: 1_765_300_000,
            nowUnix: 1_765_300_100,
            hasFreshDataRange: true
        ), "Fresh GET_DATA_RANGE confirming 0 pages cleanly skips empty manual offload")
    }

    // MARK: - v1.4.0: 200 Hz Bilateral Strength Lab, AI Free-Text Exercise Interpreter & Daily 1RM LVP

    func testWatchPackedImu100HzCodecRoundTripAndPayloadDecoding() throws {
        let baseEpoch: Double = 1_765_400_000.125
        let samples: [WatchLiveMotionSample] = (0..<50).map { i in
            let t = baseEpoch + Double(i) * 0.01 // 100 Hz
            return WatchLiveMotionSample(
                t: t,
                ax: sin(Double(i) * 0.15) * 1.4,
                ay: cos(Double(i) * 0.12) * 0.65,
                az: 0.98 + sin(Double(i) * 0.25) * 0.45,
                gx: sin(Double(i) * 0.10) * 180.0,
                gy: -cos(Double(i) * 0.08) * 95.0,
                gz: 42.5
            )
        }

        let encoded = try XCTUnwrap(WatchPackedImuCodec.encode(samples))
        XCTAssertEqual(encoded.data.count, 50 * WatchPackedImuCodec.bytesPerSample, "50 samples at 100 Hz must pack into exactly 700 bytes")

        let payload = WatchLiveWorkoutPayload(
            sessionId: "sess_200hz",
            workoutTitle: "Fuerza funcional",
            isFunctionalStrength: true,
            isStrength: true,
            startedAtEpoch: baseEpoch,
            elapsedSec: 120,
            liveHrBpm: 138,
            activeKcal: 92,
            liveZoneIndex: 3,
            isPaused: false,
            currentExerciseName: "Press banca",
            completedSetsCount: 1,
            motionBatch: nil,
            packedMotion100Hz: encoded.data,
            packedBaseEpoch: encoded.baseEpoch,
            packedSampleRateHz: 100
        )

        XCTAssertEqual(payload.effectiveMotionSampleRateHz, 100)
        let decoded = payload.decodedMotionSamples()
        XCTAssertEqual(decoded.count, 50)
        for i in 0..<50 {
            XCTAssertEqual(decoded[i].t, samples[i].t, accuracy: 0.002)
            XCTAssertEqual(decoded[i].ax, samples[i].ax, accuracy: 0.002)
            XCTAssertEqual(decoded[i].ay, samples[i].ay, accuracy: 0.002)
            XCTAssertEqual(decoded[i].az, samples[i].az, accuracy: 0.002)
            XCTAssertEqual(decoded[i].gx, samples[i].gx, accuracy: 0.15)
            XCTAssertEqual(decoded[i].gy, samples[i].gy, accuracy: 0.15)
            XCTAssertEqual(decoded[i].gz, samples[i].gz, accuracy: 0.15)
        }

        // Backwards-compatible Codable round-trip
        let wire = try JSONEncoder().encode(payload)
        let restored = try JSONDecoder().decode(WatchLiveWorkoutPayload.self, from: wire)
        XCTAssertEqual(restored.decodedMotionSamples().count, 50)
        XCTAssertEqual(restored.effectiveMotionSampleRateHz, 100)
    }

    func testAiFreeTextVbtExerciseInterpreterCustomExercises() throws {
        // 1. Custom machine bench press with free-text weight & goal
        let p1 = GeminiCoachService.interpretLiveVbtExerciseLocally("Press inclinado en máquina convergente 70kg hipertrofia")
        XCTAssertEqual(p1.canonicalName, "Press inclinado en máquina convergente")
        XCTAssertEqual(p1.extractedWeightKg, 70.0)
        XCTAssertEqual(p1.suggestedGoal, .hypertrophy)
        XCTAssertEqual(p1.pattern, .pushFromTop)
        XCTAssertTrue(p1.isBilateral)
        XCTAssertEqual(p1.mvtMs, 0.19, accuracy: 0.02)
        XCTAssertEqual(p1.muscleBreakdown.reduce(0) { $0 + $1.sharePct }, 100)
        XCTAssertTrue(p1.muscleBreakdown.contains { $0.muscle == .pectorales })

        // 2. Unilateral horizontal cable row
        let p2 = GeminiCoachService.interpretLiveVbtExerciseLocally("Remo unilateral en polea baja 28kg")
        XCTAssertFalse(p2.isBilateral)
        XCTAssertEqual(p2.pattern, .pullFromBottom)
        XCTAssertEqual(p2.dominantAxis, .horizontal)
        XCTAssertEqual(p2.extractedWeightKg, 28.0)
        XCTAssertGreaterThanOrEqual(p2.mvtMs, 0.35)

        // 3. Bodyweight + added load pull-ups
        let p3 = GeminiCoachService.interpretLiveVbtExerciseLocally("Dominadas supinas 15kg fuerza")
        XCTAssertTrue(p3.isBilateral)
        XCTAssertEqual(p3.pattern, .pullFromBottom)
        XCTAssertGreaterThan(p3.bodyweightFactor, 0.8)
        XCTAssertEqual(p3.extractedWeightKg, 15.0)
        XCTAssertEqual(p3.suggestedGoal, .strength)

        // 4. Live Gemini JSON parsing contract
        let rawJson = """
        {
          "canonical_name": "Remo Pendlay con barra",
          "motion_pattern": "pull_from_bottom",
          "dominant_axis": "vertical",
          "is_bilateral": true,
          "mvt_ms": 0.41,
          "typical_slope_per_pct_1rm": -0.015,
          "bodyweight_factor": 0.0,
          "suggested_goal": "power",
          "extracted_weight_kg": 82.5,
          "muscles": [
            {"muscle": "Espalda alta", "share_pct": 45, "is_primary": true},
            {"muscle": "Dorsales", "share_pct": 35, "is_primary": true},
            {"muscle": "Bíceps", "share_pct": 20, "is_primary": false}
          ],
          "biomechanical_cue": "Despega explosivo desde el suelo sin balanceo lumbar."
        }
        """
        let parsed = try XCTUnwrap(GeminiCoachService.parseLiveVbtExerciseProfileJson(
            rawJson,
            fallbackQuery: "Remo Pendlay 82.5kg",
            usedLiveAI: true,
            modelUsed: "gemini-2.5-flash"
        ))
        XCTAssertEqual(parsed.canonicalName, "Remo Pendlay con barra")
        XCTAssertEqual(parsed.pattern, .pullFromBottom)
        XCTAssertEqual(parsed.dominantAxis, .vertical)
        XCTAssertTrue(parsed.isBilateral)
        XCTAssertEqual(parsed.mvtMs, 0.41, accuracy: 0.005)
        XCTAssertEqual(parsed.suggestedGoal, .power)
        XCTAssertEqual(parsed.extractedWeightKg, 82.5)
        XCTAssertTrue(parsed.usedLiveAI)
        XCTAssertEqual(parsed.muscleBreakdown.reduce(0) { $0 + $1.sharePct }, 100)
    }

    func testBilateralCollapseDetectionWristSwapAndTelemetryCodable() throws {
        // Test anatomical Left/Right mapping when WHOOP is on Left vs Right wrist + collapse rep detection
        let proc = SingleWristVbtProcessor()
        proc.configure(exerciseName: "Press banca", weightKg: 80.0, userBodyMassKg: 78.0, patternOverride: .pushFromTop, dominantAxis: .vertical)

        // Helper to drive 3 clean synthetic pushFromTop reps at 100 Hz on the processor
        var t = 1_765_401_000.0
        func feedQuiet(_ sec: Double) {
            let n = Int((sec * 100.0).rounded())
            for _ in 0..<n {
                _ = proc.process(.init(timestampSec: t, ax: 0, ay: 0, az: 1.0, gx: 0, gy: 0, gz: 0))
                t += 0.01
            }
        }
        func feedPushRep(durSec: Double, ampM: Double) {
            // Physically exact full pushFromTop rep: starts at rest (top), lowers -ampM (eccentric),
            // returns +ampM (concentric), ends at rest (top).
            // Displacement z(u) = -(A/2)*(1 - cos(w*u)) -> accel a(u) = -(A/2)*w^2*cos(w*u).
            let steps = Int((durSec * 100.0).rounded())
            let omega = 2.0 * Double.pi / durSec
            for i in 0..<steps {
                let u = Double(i) * 0.01
                let aUpMs2 = -(ampM * 0.5) * omega * omega * cos(omega * u)
                let az = 1.0 + (aUpMs2 / 9.80665)
                let gx = 32.0 * sin(omega * u)
                _ = proc.process(.init(timestampSec: t, ax: 0, ay: 0, az: az, gx: gx, gy: 0, gz: 0))
                t += 0.01
            }
            feedQuiet(0.45)
        }

        feedQuiet(0.4)
        feedPushRep(durSec: 1.5, ampM: 0.44)
        feedPushRep(durSec: 1.7, ampM: 0.43)
        feedPushRep(durSec: 2.0, ampM: 0.42)
        XCTAssertGreaterThanOrEqual(proc.currentSetReps.count, 3, "3 clean synthetic bench reps must be segmented")

        // Attach paired Watch readings: Rep 1 balanced (~2% asym), Rep 2 mild (~5%), Rep 3 LEFT collapses (-18% slower, -65 ms lag!)
        let v1 = proc.currentSetReps[0].concentricMeanVelMs
        let v2 = proc.currentSetReps[1].concentricMeanVelMs
        let v3 = proc.currentSetReps[2].concentricMeanVelMs
        proc.attachBiWristReading(repIndex: 0, watchVelMs: v1 * 1.02, watchRomCm: 42.0, whoopWristSide: .left, phaseLagMs: 0)
        proc.attachBiWristReading(repIndex: 1, watchVelMs: v2 * 1.05, watchRomCm: 41.0, whoopWristSide: .left, phaseLagMs: -15)
        proc.attachBiWristReading(repIndex: 2, watchVelMs: v3 * 1.24, watchRomCm: 41.0, whoopWristSide: .left, phaseLagMs: -65)

        let closed = try XCTUnwrap(proc.buildTelemetrySnapshot(
            sensorsUsedLabel: "WHOOP + Apple Watch (200 Hz · 12 ejes)",
            restBeforeSec: 90,
            whoopWristSide: .left,
            targetVelocityLossPct: 20.0,
            aiProfileNote: "Empuja simétrico"
        ))
        XCTAssertTrue(closed.telemetry.dualWristFusionUsed)
        XCTAssertEqual(closed.telemetry.collapseRepNumber, 3, "Must pinpoint Rep 3 as the exact collapse repetition")
        XCTAssertEqual(closed.telemetry.weakerSideLabel, "Izquierdo")
        XCTAssertNotNil(closed.telemetry.asymmetryAlertMessage)
        XCTAssertTrue(closed.telemetry.reps[2].isAsymmetryCollapseRep)
        XCTAssertFalse(closed.telemetry.reps[0].isAsymmetryCollapseRep)
        XCTAssertEqual(closed.telemetry.reps[2].phaseLagMs, -65)

        // Codable round-trip must preserve all new bilateral & LVP fields
        let encoded = try JSONEncoder().encode(closed.telemetry)
        let decoded = try JSONDecoder().decode(VbtSetTelemetry.self, from: encoded)
        XCTAssertEqual(decoded.collapseRepNumber, 3)
        XCTAssertEqual(decoded.weakerSideLabel, "Izquierdo")
        XCTAssertEqual(decoded.whoopWristSide, .left)
        XCTAssertEqual(decoded.targetVelocityLossPct, 20.0)
    }

    func testLoadVelocityProfileDaily1RmMultiLoadAndCnsSuggestion() throws {
        let benchProfile = GeminiCoachService.interpretLiveVbtExerciseLocally("Press banca")
        XCTAssertEqual(benchProfile.mvtMs, 0.17, accuracy: 0.01)

        // Exact 2 warm-up sets: 60 kg @ 0.77 m/s, 80 kg @ 0.57 m/s -> slope = -0.01 m/s/kg, intercept = 1.37 -> 1RM at 0.17 m/s = 120.0 kg!
        let todayWarmups: [VbtLoadVelocityEngine.ObservedSetPoint] = [
            .init(loadKg: 60.0, bestVelMs: 0.77, setNumber: 1, isFromToday: true),
            .init(loadKg: 80.0, bestVelMs: 0.57, setNumber: 2, isFromToday: true)
        ]
        // Historical baseline around ~114 kg (80 kg @ 0.52 m/s)
        let hist: [VbtLoadVelocityEngine.ObservedSetPoint] = [
            .init(loadKg: 80.0, bestVelMs: 0.52, setNumber: 1, isFromToday: false),
            .init(loadKg: 85.0, bestVelMs: 0.47, setNumber: 2, isFromToday: false)
        ]

        // Green CNS recovery (84%): suggests stepping UP load cleanly in 2.5 kg steps
        let greenEst = try XCTUnwrap(VbtLoadVelocityEngine.computeDaily1RmEstimate(
            exerciseName: "Press banca",
            profile: benchProfile,
            todaySets: todayWarmups,
            historicalSets: hist,
            currentLoadKg: 80.0,
            userBodyMassKg: 78.0,
            recoveryScore: 84,
            hrvDeltaPct: 8.0,
            goal: .strength
        ))
        XCTAssertTrue(greenEst.isMultiLoadProfile)
        XCTAssertEqual(greenEst.daily1RmKg, 120.0, accuracy: 0.6, "Exact 2-load OLS LVP must solve daily 1RM at MVT = 0.17 m/s -> 120 kg")
        XCTAssertGreaterThan(greenEst.suggestedLoadKg, 90.0, "Green CNS with 120 kg Daily 1RM should recommend higher working weight for strength")
        XCTAssertEqual(greenEst.suggestedLoadKg.truncatingRemainder(dividingBy: 2.5), 0.0, accuracy: 0.001, "Suggested gym load must round to 2.5 kg increments")
        XCTAssertTrue(greenEst.recommendationHeadline.contains("Sube"))

        // Red CNS fatigue (32%): reduces suggested working load relative to green CNS!
        let fatiguedEst = try XCTUnwrap(VbtLoadVelocityEngine.computeDaily1RmEstimate(
            exerciseName: "Press banca",
            profile: benchProfile,
            todaySets: todayWarmups,
            historicalSets: hist,
            currentLoadKg: 100.0,
            userBodyMassKg: 78.0,
            recoveryScore: 32,
            hrvDeltaPct: -14.0,
            goal: .strength
        ))
        XCTAssertLessThan(fatiguedEst.suggestedLoadKg, greenEst.suggestedLoadKg, "Red CNS fatigue must pull back suggested working weight")
        XCTAssertLessThan(fatiguedEst.cnsAdjustmentPct, 0.0)
    }

    func testStandingHorizontalMachineSimulationAutoAdaptsAxisAndStartPhase() throws {
        // Simulates a seated chest-press machine or standing dry-run bench press:
        // exercise profile says `.pushFromTop` + `.vertical`, yet athlete pushes HORIZONTALLY first!
        let proc = SingleWristVbtProcessor()
        proc.configure(
            exerciseName: "Press pecho en máquina",
            weightKg: 50.0,
            userBodyMassKg: 75.0,
            patternOverride: .pushFromTop,
            dominantAxis: .vertical
        )
        var t = 1_765_402_000.0
        for _ in 0..<40 {
            _ = proc.process(.init(timestampSec: t, ax: 0, ay: 0, az: 1.0, gx: 0, gy: 0, gz: 0))
            t += 0.01
        }
        // 3 physically exact horizontal push-and-return reps (pure X axis, gravity constant on Z = +1g)
        // x(u) = (A/2)*(1 - cos(w*u)) -> ax(u) = (A/2)*w^2*cos(w*u) (starts & ends at zero velocity!)
        let dur = 1.6
        let ampM = 0.44
        let omega = 2.0 * Double.pi / dur
        let steps = Int((dur * 100.0).rounded())
        for _ in 0..<3 {
            for i in 0..<steps {
                let u = Double(i) * 0.01
                let aXMs2 = (ampM * 0.5) * omega * omega * cos(omega * u)
                let axG = aXMs2 / 9.80665
                _ = proc.process(.init(timestampSec: t, ax: axG, ay: 0, az: 1.0, gx: 0, gy: 25.0 * sin(omega * u), gz: 0))
                t += 0.01
            }
            for _ in 0..<45 {
                _ = proc.process(.init(timestampSec: t, ax: 0, ay: 0, az: 1.0, gx: 0, gy: 0, gz: 0))
                t += 0.01
            }
        }
        XCTAssertGreaterThanOrEqual(proc.currentSetReps.count, 3, "Seated horizontal machine / standing simulation must auto-adapt axis & start phase and count all 3 reps")
    }

    func testMemsGravityBiasDriftRejectionAndOneWaySetupMotionRejection() {
        // 1. Real MEMS straps often read |g| = 1.028 g at rest (not 1.000 g!).
        //    Sitting still for 6 seconds must stay dead flat near 0 cm and count ZERO phantom reps.
        let proc = SingleWristVbtProcessor()
        proc.configure(exerciseName: "Press pecho en máquina", weightKg: 50.0, userBodyMassKg: 76.0)
        var t = 1_765_403_000.0
        for _ in 0..<600 {
            let res = proc.process(.init(timestampSec: t, ax: 0.015, ay: -0.010, az: 1.028, gx: 0.5, gy: -0.4, gz: 0.3))
            XCTAssertNil(res.completedRep, "Resting strap with 1.028 g MEMS norm bias must NEVER count a rep")
            t += 0.01
        }
        let maxAbsDriftCm = proc.liveWaveBuffer.map { abs($0.displacementCm) }.max() ?? 0.0
        XCTAssertLessThan(maxAbsDriftCm, 2.0, "Calibrated gravity norm + DC blocker must keep stillness waveform flat within ±2 cm")

        // 2. One-way machine setup motion (lifting arm once to grab handles and staying there without returning) -> 0 reps!
        for i in 0..<70 {
            let u = Double(i) * 0.01
            // Single unidirectional lift to grab overhead/forward handle (starts at 0, stops at +30 cm)
            let aUp = 2.8 * sin(2.0 * Double.pi * u / 0.70)
            _ = proc.process(.init(timestampSec: t, ax: 0.015, ay: -0.010, az: 1.028 + aUp / 9.80665, gx: 15, gy: 0, gz: 0))
            t += 0.01
        }
        for _ in 0..<100 {
            _ = proc.process(.init(timestampSec: t, ax: 0.015, ay: -0.010, az: 1.028, gx: 0, gy: 0, gz: 0))
            t += 0.01
        }
        XCTAssertEqual(proc.currentSetReps.count, 0, "One-way setup motion (grabbing handles without return phase) must NEVER count as a rep")
    }

    @MainActor
    func testWhoopLiveHrSanitizerWatchWorkoutParityAndInstantLoadUpdates() throws {
        // 1. WhoopLiveHrSanitizer passes exact real hardware BPM immediately (zero artificial delay or RR override)
        //    and returns nil ONLY on off-wrist skin-contact loss or invalid (<28 / >235) hardware values.
        var sanitizer = WhoopLiveHrSanitizer()
        var t = 1_765_410_000.0
        XCTAssertEqual(sanitizer.ingest(rawBpm: 90, rrMs: [662, 668], now: t), 90)
        t += 1.0
        // Immediate real jump/drop passes straight through with ZERO 3-beat lag or RR override
        XCTAssertEqual(sanitizer.ingest(rawBpm: 142, rrMs: [665, 670], now: t), 142, "Real hardware BPM must pass directly without artificial filtering")
        t += 1.0
        XCTAssertEqual(sanitizer.ingest(rawBpm: 95, rrMs: [], now: t), 95)
        // Invalid 0 bpm returns nil
        t += 1.0
        XCTAssertNil(sanitizer.ingest(rawBpm: 0, rrMs: [], now: t))
        // Loss of skin contact immediately clears HR to nil
        t += 1.0
        XCTAssertNil(sanitizer.ingest(rawBpm: 155, rrMs: [], skinContactLost: true, now: t))

        // 2. Normal Apple Watch gym workout (110s rest gap between sets, < 25% missing) must NEVER be altered by WHOOP!
        let cal = utcCalendar
        let dayDt = try XCTUnwrap(AppFormatters.parseIsoDay("2026-12-10", calendar: cal))
        let dayStart = Int64(cal.startOfDay(for: dayDt).timeIntervalSince1970)
        let wkStart = dayStart + 18 * 3600
        var watchPts: [TimedBiometricPoint] = []
        for m in 0...40 {
            if m == 15 { continue } // ~120s gap while resting at a machine (< 180s & < 25%)
            watchPts.append(TimedBiometricPoint(minuteOfDay: 18 * 60 + m, value: 118, epochSec: wkStart + Int64(m * 60)))
        }
        let watchWorkout = EffortEventItem(
            id: UUID().uuidString,
            title: "Fuerza funcional",
            timeRange: "18:00 - 18:40",
            durationMin: 40,
            avgHrBpm: 118,
            strainScore: 8.4,
            strainPct: 38,
            categoryLabel: "Fuerza",
            kcal: 280,
            dateIso: "2026-12-10",
            startEpochSec: wkStart,
            activeDurationSec: 40 * 60,
            totalDurationSec: 40 * 60,
            maxHrBpm: 142,
            sourceName: "Apple Watch",
            hrZoneSeconds6: [600, 1200, 600, 0, 0, 0],
            hrSamples: watchPts
        )
        var whoopSpikedHrs: [HRSample] = []
        for s in stride(from: 0, to: 40 * 60, by: 5) {
            whoopSpikedHrs.append(HRSample(ts: Int(wkStart) + s, bpm: 155))
        }
        var cache: [String: WhoopBleDailySensorCache] = [:]
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: whoopSpikedHrs), family: .whoop4, cache: &cache, isHistoricalOffload: true, calendar: cal)
        let afterEnrich = DualSensorFusionEngine.enrichWorkoutWithWhoop(
            workout: watchWorkout,
            bins: cache["2026-12-10"]?.sortedBins ?? [],
            rhrRef: 54.0,
            maxHr: 192.0,
            profile: UserPhysiologyProfile()
        )
        XCTAssertEqual(afterEnrich.avgHrBpm, 118, "Official Apple Watch avgHrBpm must stay 1:1 with Apple Fitness")
        XCTAssertEqual(afterEnrich.maxHrBpm, 142, "WHOOP optical spike must NEVER overwrite Apple Watch maxHrBpm")
        XCTAssertEqual(afterEnrich.hrSamples?.count, watchPts.count)

        // 3. Instant Strain, Cardio Load & Muscular Load updates on strength workouts & saveWorkoutExercises
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("instant_load_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))
        let todayIso = store.isoFormatter.string(from: Date())
        store.hasImportedOrPairedRealData = true
        store.dayOffset = 0
        var seedDay = RealBiometricDaySummary(dateIso: todayIso)
        seedDay.restingHrBpm = 54.0
        seedDay.activeKcal = 120
        store.realHistory[todayIso] = seedDay

        let beforeStrain = store.strainPercent
        let beforeCardio = store.trainingLoadAnalysis(tab: .cardio, spanDays: 14).currentLoad
        let beforeMusc = store.trainingLoadAnalysis(tab: .muscular, spanDays: 14).currentLoad

        var todayWatchWk = watchWorkout
        todayWatchWk.dateIso = todayIso
        store.updateWorkout(todayWatchWk, originalDateIso: todayIso)

        let afterWorkoutStrain = store.strainPercent
        let afterWorkoutCardio = store.trainingLoadAnalysis(tab: .cardio, spanDays: 14).currentLoad
        let afterWorkoutMusc = store.trainingLoadAnalysis(tab: .muscular, spanDays: 14).currentLoad
        XCTAssertGreaterThan(afterWorkoutStrain, beforeStrain, "Esfuerzo must sum immediately after workout")
        XCTAssertGreaterThan(afterWorkoutCardio, beforeCardio, "Carga cardiovascular must sum immediately after workout")
        XCTAssertGreaterThan(afterWorkoutMusc, beforeMusc, "Carga muscular must sum immediately after Watch strength workout")

        let rawPhys = store.workoutPhysiologyDetail(for: store.realHistory[todayIso]!.workouts[0])
        XCTAssertGreaterThan(rawPhys.muscularLoadDelta, 0, "Apple Watch strength workout must show non-zero muscular delta before logging exercises")
        XCTAssertTrue(rawPhys.muscleShares.isEmpty, "Per-muscle breakdown remains empty until exercises are logged")

        // Logging exercises immediately boosts workout strain, daily strain & biomechanical muscular load!
        let benchSets = (0..<4).map { _ in WorkoutExerciseSetEntry(weightKg: 85.0, reps: 8, completed: true) }
        let bench = WorkoutExerciseEntry(
            name: "Press banca",
            sets: benchSets,
            muscleBreakdown: [
                MuscleShareEntry(muscle: .pectorales, sharePct: 65, isPrimary: true),
                MuscleShareEntry(muscle: .triceps, sharePct: 20, isPrimary: false),
                MuscleShareEntry(muscle: .hombros, sharePct: 15, isPrimary: false)
            ]
        )
        store.saveWorkoutExercises(workoutId: todayWatchWk.id, dateIso: todayIso, exercises: [bench])
        let updatedWk = try XCTUnwrap(store.realHistory[todayIso]?.workouts.first(where: { $0.id == todayWatchWk.id }))
        XCTAssertGreaterThan(updatedWk.strainPct, 0)
        XCTAssertGreaterThanOrEqual(store.strainPercent, afterWorkoutStrain, "saveWorkoutExercises must recompute daily Strain immediately")
        XCTAssertFalse(store.workoutPhysiologyDetail(for: updatedWk).muscleShares.isEmpty)

        // 4. Watch strength workout routes to event.dateIso (even if iPhone is browsing another day!)
        //    and deduplicates cleanly when the matching Apple Watch HealthKit UUID workout arrives!
        store.dayOffset = -2 // User left iPhone browsing 2 days ago
        let watchEnd = Date(timeIntervalSince1970: Double(wkStart + 40 * 60))
        let watchStrengthEvent = WatchInboundEvent(
            kind: .completeStrengthSession,
            dateIso: "2026-12-10",
            createdAt: watchEnd,
            workoutTitle: "Fuerza · Apple Watch",
            durationMin: 40,
            kcal: 280,
            rpe: 8,
            completedSets: [
                WatchCompletedSetPayload(
                    exercise: "Press banca",
                    reps: 8,
                    weightKg: 80.0,
                    primaryMuscleRawValues: [MuscleGroupKind.pectorales.rawValue]
                )
            ]
        )
        WatchConnectivityBridge.shared.resetForTests()
        let applied = WatchConnectivityBridge.shared.handleInboundEvent(watchStrengthEvent, into: store)
        XCTAssertTrue(applied)
        XCTAssertEqual(store.realHistory["2026-12-10"]?.workouts.count, 1, "Watch strength event must save onto event.dateIso, not selectedDateIso")
        XCTAssertEqual(store.realHistory["2026-12-10"]?.workouts.first?.rpe, 8)

        // Now HealthKit delivers the official Apple Watch UUID HKWorkout for the exact same session
        store.watchRawByDate["2026-12-10"] = WatchRawDaySnapshot(
            dateIso: "2026-12-10",
            capturedAtEpoch: Double(wkStart + 45 * 60),
            workouts: [watchWorkout]
        )
        store.reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: false)
        let mergedDay = try XCTUnwrap(store.realHistory["2026-12-10"])
        XCTAssertEqual(mergedDay.workouts.count, 1, "Provisional watch_strength_* must merge into real HKWorkout with ZERO duplicates")
        XCTAssertEqual(mergedDay.workouts.first?.id, watchWorkout.id)
        XCTAssertEqual(mergedDay.workouts.first?.rpe, 8, "Watch RPE must survive HKWorkout merge")
        XCTAssertEqual(mergedDay.workouts.first?.totalSets, 1, "Watch logged sets must survive HKWorkout merge")
        XCTAssertEqual(mergedDay.strengthMinutes, 40)
    }

    @MainActor
    func testHardeningPhase1To3VbtCoachPdfAndWhoopRingGate() throws {
        // 1. SingleWristVbtProcessor.resetSetState() resets cumulative work Joules cleanly
        let vbt = SingleWristVbtProcessor()
        let freshVbt = SingleWristVbtProcessor()
        vbt.configure(exerciseName: "Press banca", weightKg: 80.0, userBodyMassKg: 78.0, patternOverride: .pushFromTop, dominantAxis: .vertical)
        freshVbt.configure(exerciseName: "Press banca", weightKg: 80.0, userBodyMassKg: 78.0, patternOverride: .pushFromTop, dominantAxis: .vertical)
        func driveRep(_ p: SingleWristVbtProcessor, startSec: inout Double) {
            let dur = 1.5
            let steps = 150
            let omega = 2.0 * Double.pi / dur
            for _ in 0..<40 {
                _ = p.process(.init(timestampSec: startSec, ax: 0, ay: 0, az: 1.0, gx: 0, gy: 0, gz: 0))
                startSec += 0.01
            }
            for i in 0..<steps {
                let u = Double(i) * 0.01
                let aUpMs2 = -(0.44 * 0.5) * omega * omega * cos(omega * u)
                let az = 1.0 + (aUpMs2 / 9.80665)
                _ = p.process(.init(timestampSec: startSec, ax: 0, ay: 0, az: az, gx: 30.0 * sin(omega * u), gy: 0, gz: 0))
                startSec += 0.01
            }
            for _ in 0..<45 {
                _ = p.process(.init(timestampSec: startSec, ax: 0, ay: 0, az: 1.0, gx: 0, gy: 0, gz: 0))
                startSec += 0.01
            }
        }
        var t1 = 1_765_402_000.0
        driveRep(vbt, startSec: &t1)
        XCTAssertGreaterThan(vbt.buildTelemetrySnapshot(sensorsUsedLabel: "WHOOP", restBeforeSec: nil)?.telemetry.totalWorkJ ?? 0, 0)
        vbt.resetSetState()
        XCTAssertTrue(vbt.currentSetReps.isEmpty)
        driveRep(vbt, startSec: &t1)
        var t2 = 1_765_402_100.0
        driveRep(freshVbt, startSec: &t2)
        let resetWork = try XCTUnwrap(vbt.buildTelemetrySnapshot(sensorsUsedLabel: "WHOOP", restBeforeSec: nil)?.telemetry.totalWorkJ)
        let freshWork = try XCTUnwrap(freshVbt.buildTelemetrySnapshot(sensorsUsedLabel: "WHOOP", restBeforeSec: nil)?.telemetry.totalWorkJ)
        XCTAssertEqual(resetWork, freshWork, accuracy: 2.0)

        // 2. AskFirst mode preserves .resolve / .update proposedAction and acceptProposedMemoryChatEvent applies it
        let seedMem = CoachMemoryRecord(
            id: "mem_knee",
            content: "Dolor leve en rodilla derecha al bajar en sentadilla",
            category: .healthInjury,
            importance: .high,
            origin: .autoExtracted,
            createdAtEpoch: 1_765_000_000,
            updatedAtEpoch: 1_765_000_000
        )
        let resOp = CoachMemoryOperation(
            action: .resolve,
            content: "Ya recuperado de la rodilla derecha",
            category: .healthInjury,
            importance: .normal,
            ttlDays: nil,
            matchText: "rodilla derecha"
        )
        let applied = CoachConsciousnessEngine.applyOperations(
            [resOp],
            to: [seedMem],
            autoSave: false,
            threadId: "t1",
            nowEpoch: 1_765_100_000
        )
        XCTAssertEqual(applied.events.first?.kind, .proposed)
        XCTAssertEqual(applied.events.first?.proposedAction, .resolve)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("hardening_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.coachMemories = [seedMem]
        let msg = CoachChatMessage(
            id: "m1",
            isUser: false,
            verdictTitle: "Coach",
            text: "Genial que estés mejor",
            bullets: [],
            timestampLabel: "10:00",
            isSuggestionChip: false,
            memoryEvents: applied.events
        )
        store.coachMessages = [msg]
        store.acceptProposedMemoryChatEvent(messageId: "m1", eventId: applied.events[0].id)
        XCTAssertTrue(store.coachMemories[0].isArchived)
        XCTAssertEqual(store.coachMessages[0].memoryEvents[0].kind, .resolved)

        // 3. Local PDF parser ignores "25-OH" prefix on Vitamin D and distinguishes HbA1c from Hemoglobin
        let labTxt = """
        BIOQUÍMICA SANGUÍNEA
        Vitamina D (25-OH): 44.5 ng/mL
        Hemoglobina glicosilada HbA1c: 5.1 %
        Hemoglobina: 15.2 g/dL
        """
        let rep = try XCTUnwrap(GeminiCoachService.parseLabReportFromPlainTextLocally(labTxt))
        let vitD = try XCTUnwrap(rep.biomarkers.first(where: { $0.name.contains("Vitamina D") }))
        let hb = try XCTUnwrap(rep.biomarkers.first(where: { $0.name == "Hemoglobina" }))
        let a1c = try XCTUnwrap(rep.biomarkers.first(where: { $0.name == "HbA1c" }))
        XCTAssertEqual(vitD.value, 44.5, accuracy: 0.01)
        XCTAssertEqual(hb.value, 15.2, accuracy: 0.01)
        XCTAssertEqual(a1c.value, 5.1, accuracy: 0.01)

        // 4. WhoopIncrementalSyncGate handles 131,072 ring wraparound cleanly
        XCTAssertTrue(WhoopIncrementalSyncGate.isAlreadySavedChunk(
            unix: 1_765_000_000,
            trimCursor: 131_050,
            lastSyncedChunkUnix: 1_765_010_000,
            lastSyncedTrimCursor: 100,
            ringCapacity: 131_072
        ))
    }

    @MainActor
    func testAntiFabricationAndAuditRegressions() throws {
        // 1. Unmeasured micronutrients stay 0 (never estimated/fabricated)
        let plainMeal = NutritionMealItem(
            id: "m_nomicro",
            title: "Pollo con arroz",
            timeLabel: "13:00",
            kcal: 480,
            proteinG: 42,
            carbsG: 50,
            fatG: 8,
            qualityScore: 90
        )
        XCTAssertEqual(plainMeal.effectiveFiberG, 0, accuracy: 0.001)
        XCTAssertEqual(plainMeal.effectiveSugarG, 0, accuracy: 0.001)
        XCTAssertEqual(plainMeal.effectiveSodiumMg, 0, accuracy: 0.001)
        XCTAssertEqual(plainMeal.effectivePotassiumMg, 0, accuracy: 0.001)
        XCTAssertEqual(plainMeal.effectiveMagnesiumMg, 0, accuracy: 0.001)
        XCTAssertEqual(plainMeal.effectiveIronMg, 0, accuracy: 0.001)
        XCTAssertEqual(plainMeal.effectiveVitaminDMcg, 0, accuracy: 0.001)
        XCTAssertEqual(plainMeal.effectiveOmega3G, 0, accuracy: 0.001)

        // 2. Overtraining assessment leaves recentAvgRpe nil when no RPE was logged
        let overtrain = WhoopPhysiologyEngine.computeOvertrainingDeloadAssessment(
            recentDays: [],
            acwr: 1.0,
            deloadModeActive: false
        )
        XCTAssertNil(overtrain.recentAvgRpe)

        // 3. Body location raw code 0 resolves cleanly to UNKNOWN / Desconocida
        let loc0 = WhoopBodyLocationReading.spanishName(forRawLocation: 0)
        XCTAssertEqual(loc0.rawLabel, "UNKNOWN")
        XCTAssertEqual(loc0.spanish, "Desconocida")

        // 4. Negative orthostatic delta formats "-N ppm" without "+-"
        let negOrtho = try XCTUnwrap(OrthostaticTestEvaluator.evaluate(
            dateIso: "2026-12-10",
            supineIbIs: Array(repeating: 800.0, count: 25),
            standingIbIs: Array(repeating: 900.0, count: 25),
            arterialWaveform: nil
        ))
        XCTAssertFalse(negOrtho.interpretation.contains("+-"))
        XCTAssertTrue(negOrtho.interpretation.contains("-8 ppm"))

        // 5. Post-midnight notifyHour (< 5 AM) personalizes next day's 00:15 bedtime as tonight
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let latePlan = LocalNotificationManager.computeSleepNotificationPlan(
            wakeHour: 8,
            wakeMinute: 30,
            sleepNeedMinutes: 480,
            leadMinutes: 15
        )
        XCTAssertEqual(latePlan.notifyHour, 0)
        XCTAssertEqual(latePlan.notifyMinute, 15)
        let afternoon = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 14, minute: 0)))
        let schedule = LocalNotificationManager.buildRollingBedtimeSchedule(
            now: afternoon,
            calendar: utc,
            plan: latePlan,
            sleepDebtMinutes: 30,
            strainPercent: 65,
            hasStrainData: true,
            userName: "Aitor",
            daysAhead: 3
        )
        XCTAssertEqual(schedule.count, 3)
        XCTAssertEqual(schedule[0].identifier, "com.improving.notif.sleep.bedtime.today")
        XCTAssertTrue(schedule[0].isPersonalizedTonight)
        XCTAssertFalse(schedule[1].isPersonalizedTonight)

        // 6. SingleWristVbtProcessor preserves cumulative totalWorkJ across multiple reps
        let vbt = SingleWristVbtProcessor()
        vbt.configure(exerciseName: "Press banca", weightKg: 80.0, userBodyMassKg: 78.0, patternOverride: .pushFromTop, dominantAxis: .vertical)
        func driveRep(_ p: SingleWristVbtProcessor, startSec: inout Double) {
            let dur = 1.5
            let steps = 150
            let omega = 2.0 * Double.pi / dur
            for _ in 0..<40 {
                _ = p.process(.init(timestampSec: startSec, ax: 0, ay: 0, az: 1.0, gx: 0, gy: 0, gz: 0))
                startSec += 0.01
            }
            for i in 0..<steps {
                let u = Double(i) * 0.01
                let aUpMs2 = -(0.44 * 0.5) * omega * omega * cos(omega * u)
                let az = 1.0 + (aUpMs2 / 9.80665)
                _ = p.process(.init(timestampSec: startSec, ax: 0, ay: 0, az: az, gx: 30.0 * sin(omega * u), gy: 0, gz: 0))
                startSec += 0.01
            }
            for _ in 0..<45 {
                _ = p.process(.init(timestampSec: startSec, ax: 0, ay: 0, az: 1.0, gx: 0, gy: 0, gz: 0))
                startSec += 0.01
            }
        }
        var ts = 1_765_403_000.0
        driveRep(vbt, startSec: &ts)
        let oneRepWork = try XCTUnwrap(vbt.buildTelemetrySnapshot(sensorsUsedLabel: "WHOOP", restBeforeSec: nil)?.telemetry.totalWorkJ)
        driveRep(vbt, startSec: &ts)
        let twoRepWork = try XCTUnwrap(vbt.buildTelemetrySnapshot(sensorsUsedLabel: "WHOOP", restBeforeSec: nil)?.telemetry.totalWorkJ)
        XCTAssertGreaterThan(twoRepWork, oneRepWork)

        // 7. Cloud backup mergeSnapshots combines local-only and remote-only biometric days non-destructively
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("merge_audit_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let localStore = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("local.json"))
        let remoteStore = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("remote.json"))
        localStore.hasImportedOrPairedRealData = true
        remoteStore.hasImportedOrPairedRealData = true
        localStore.realHistory["2026-12-09"] = RealBiometricDaySummary(dateIso: "2026-12-09", hrvMs: 70)
        remoteStore.realHistory["2026-12-10"] = RealBiometricDaySummary(dateIso: "2026-12-10", hrvMs: 82)
        let merged = ImprovingCloudBackupService.mergeSnapshots(
            local: localStore.buildPersistedSnapshot(),
            remote: remoteStore.buildPersistedSnapshot()
        )
        XCTAssertEqual(merged.realHistory["2026-12-09"]?.hrvMs, 70)
        XCTAssertEqual(merged.realHistory["2026-12-10"]?.hrvMs, 82)
    }
}
