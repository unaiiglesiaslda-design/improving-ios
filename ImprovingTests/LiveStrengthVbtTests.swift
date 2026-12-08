import XCTest
import Foundation
import WhoopProtocol
import WhoopBLE
@testable import Improving

final class LiveStrengthVbtTests: XCTestCase {

    /// Builds a valid WHOOP 4.0 REALTIME_RAW_DATA (type 43, dataLen 1917) 100 Hz 6-axis frame.
    private func makeSyntheticWhoop4ImuFrame(
        baseTs: UInt32 = 1_765_220_000,
        hrBpm: UInt8 = 142,
        rrMs: [UInt16] = [422, 428],
        azRaw: Int = 4096,
        gxRaw: Int = 328
    ) -> [UInt8] {
        var f = [UInt8](repeating: 0, count: 1928)
        f[0] = 0xAA
        let declaredLen = 1917 + 7 // 1924
        f[1] = UInt8(declaredLen & 0xFF)
        f[2] = UInt8((declaredLen >> 8) & 0xFF)
        f[4] = 43 // REALTIME_RAW_DATA
        f[11] = UInt8(baseTs & 0xFF)
        f[12] = UInt8((baseTs >> 8) & 0xFF)
        f[13] = UInt8((baseTs >> 16) & 0xFF)
        f[14] = UInt8((baseTs >> 24) & 0xFF)
        f[21] = hrBpm
        f[22] = UInt8(rrMs.count)
        for (i, rr) in rrMs.prefix(4).enumerated() {
            f[23 + i * 2] = UInt8(rr & 0xFF)
            f[24 + i * 2] = UInt8((rr >> 8) & 0xFF)
        }
        func putI16(_ off: Int, _ val: Int) {
            let u = val < 0 ? val + 65536 : val
            f[off] = UInt8(u & 0xFF)
            f[off + 1] = UInt8((u >> 8) & 0xFF)
        }
        for i in 0..<100 {
            putI16(489 + i * 2, azRaw)
            putI16(692 + i * 2, gxRaw)
        }
        return f
    }

    func testWhoop4RawImu1917DecoderAndUnifiedDispatcher() throws {
        let frame = makeSyntheticWhoop4ImuFrame(baseTs: 1_765_220_000, hrBpm: 142, rrMs: [422, 428], azRaw: 4096, gxRaw: 328)
        let batch = try XCTUnwrap(WhoopRawImuDecoder.decode(rawFrame: frame, family: .whoop4))
        XCTAssertEqual(batch.sampleRateHz, 100)
        XCTAssertEqual(batch.samples.count, 100)
        XCTAssertEqual(batch.baseTs, 1_765_220_000)
        XCTAssertEqual(batch.hrBpm, 142)
        XCTAssertEqual(batch.rrMs, [422, 428])
        XCTAssertEqual(batch.samples[0].az, 1.0, accuracy: 1e-6)
        XCTAssertEqual(batch.samples[0].gx, 328.0 * 2000.0 / 32768.0, accuracy: 1e-5)

        // Rejects non-IMU frame cleanly
        var wrongType = frame
        wrongType[4] = 40
        XCTAssertNil(WhoopRawImuDecoder.decode(rawFrame: wrongType, family: .whoop4))
    }

    /// Generates clean sinusoidal 100 Hz linear acceleration along vertical world Z (gravity = +1g on az)
    /// simulating concentric + eccentric cycles with configurable displacement amplitude & duration.
    private func generateRepSamples(
        startTs: Double,
        repDurations: [Double],
        amplitudesM: [Double],
        sampleRateHz: Double = 100.0,
        trailingStillSec: Double = 3.6
    ) -> [SingleWristVbtProcessor.InputSample] {
        var out: [SingleWristVbtProcessor.InputSample] = []
        let dt = 1.0 / sampleRateHz
        var t = startTs

        // 0.4 s initial stillness so gravity vector locks cleanly to (0, 0, +1g)
        for _ in 0..<Int(0.4 * sampleRateHz) {
            out.append(.init(timestampSec: t, ax: 0, ay: 0, az: 1.0, gx: 0, gy: 0, gz: 0))
            t += dt
        }

        // Sinusoidal displacement z(u) = (A/2)*(1 - cos(2*pi*u/T)) -> a_up(u) = (A/2)*(2*pi/T)^2 * cos(2*pi*u/T)
        // Since vertical upward is -dot(a_lin, g_hat) with g_hat = (0,0,+1), upward accel is NEGATIVE in az!
        for (dur, ampM) in zip(repDurations, amplitudesM) {
            let steps = Int(dur * sampleRateHz)
            let omega = 2.0 * Double.pi / dur
            for k in 0..<steps {
                let u = Double(k) * dt
                let aUpMs2 = (ampM * 0.5) * omega * omega * cos(omega * u)
                let azG = 1.0 - (aUpMs2 / 9.80665)
                let gyroDegS = 35.0 * sin(omega * u)
                out.append(.init(timestampSec: t, ax: 0, ay: 0, az: azG, gx: gyroDegS, gy: 0, gz: 0))
                t += dt
            }
        }

        // Trailing stillness for ZUPT & auto-close detection (> 3.2 s)
        for _ in 0..<Int(trailingStillSec * sampleRateHz) {
            out.append(.init(timestampSec: t, ax: 0, ay: 0, az: 1.0, gx: 0, gy: 0, gz: 0))
            t += dt
        }
        return out
    }

    func testVbtMotionEngineRowCountsRepsDepthVelocityAndAutoCloses() throws {
        let proc = SingleWristVbtProcessor()
        proc.configure(exerciseName: "Remo con mancuerna", weightKg: 24.0, userBodyMassKg: 78.0)
        proc.updateLiveHr(138)

        // 4 reps slowing down progressively (1.4s -> 1.6s -> 1.9s -> 2.4s) + partial last rep amplitude
        let samples = generateRepSamples(
            startTs: 1_765_220_000.0,
            repDurations: [1.4, 1.6, 1.9, 2.3],
            amplitudesM: [0.46, 0.45, 0.44, 0.30],
            sampleRateHz: 100.0,
            trailingStillSec: 3.6
        )

        var repsDetected = 0
        var autoClosed = false
        for s in samples {
            let res = proc.process(s)
            if res.completedRep != nil { repsDetected += 1 }
            if res.shouldAutoCloseSet { autoClosed = true }
        }

        XCTAssertGreaterThanOrEqual(repsDetected, 3, "DSP engine should cleanly segment multiple reps at 100 Hz")
        XCTAssertTrue(autoClosed, "Engine must trigger auto-close after >= 3.2 s stillness")

        let built = try XCTUnwrap(proc.buildTelemetrySnapshot(sensorsUsedLabel: "WHOOP 100 Hz (6 ejes)", restBeforeSec: 95))
        XCTAssertGreaterThan(built.telemetry.meanConcentricVelMs, 0.10)
        XCTAssertGreaterThan(built.telemetry.avgRomCm, 12.0)
        XCTAssertGreaterThan(built.telemetry.peakPowerW, 40.0)
        XCTAssertFalse(built.telemetry.waveSamples.isEmpty, "Saved phase curve must be preserved for set detail replay")
        XCTAssertFalse(built.telemetry.interpretationSummary.isEmpty)
        XCTAssertEqual(built.telemetry.restBeforeSec, 95)
    }

    func testPhase3DualWristFusionAsymmetryDetection() throws {
        let coord = DualWristVbtCoordinator()
        coord.configure(exerciseName: "Remo con mancuerna", weightKg: 20.0, userBodyMassKg: 76.0)

        // Left wrist (WHOOP 100 Hz) moves slower/shorter (0.36m in 1.8s); Right wrist (Watch 20 Hz) moves faster/higher (0.48m in 1.8s)
        let leftSamples = generateRepSamples(
            startTs: 1_765_221_000.0,
            repDurations: [1.8, 1.8, 1.8],
            amplitudesM: [0.34, 0.34, 0.34],
            sampleRateHz: 100.0,
            trailingStillSec: 0.8
        )
        let rightSamples = generateRepSamples(
            startTs: 1_765_221_000.0,
            repDurations: [1.8, 1.8, 1.8],
            amplitudesM: [0.48, 0.48, 0.48],
            sampleRateHz: 20.0,
            trailingStillSec: 0.8
        )

        _ = coord.ingestWhoopSamples(leftSamples)
        _ = coord.ingestWatchSamples(rightSamples)

        XCTAssertTrue(coord.isDualWristActive)
        let closed = try XCTUnwrap(coord.closeCurrentSet(restBeforeSec: nil))
        XCTAssertTrue(closed.telemetry.dualWristFusionUsed)
        XCTAssertGreaterThan(closed.telemetry.avgAsymmetryPct ?? 0, 8.0, "Faster right wrist must produce positive right-dominant asymmetry")
        XCTAssertEqual(closed.telemetry.dominantSideLabel, "Derecha")
    }

    func testPhase3SmartHrrRestReadinessCalculator() {
        let start = Date(timeIntervalSince1970: 1_765_222_000)

        // Early in rest (25s elapsed, HR still high 142) -> NOT ready
        let early = SmartHrrRestCalculator.evaluate(
            restStartedAt: start,
            now: start.addingTimeInterval(25),
            peakHrAtSetEnd: 152,
            currentHrBpm: 142,
            restingHrBpm: 52,
            velocityLossPct: 24.0
        )
        XCTAssertFalse(early.isReadyForNextSet)
        XCTAssertEqual(early.minRestSec, 75)
        XCTAssertEqual(early.hrDropBpm, 10)

        // After 85s and HR dropped to 108 bpm (<= target ~114 bpm) -> READY!
        let ready = SmartHrrRestCalculator.evaluate(
            restStartedAt: start,
            now: start.addingTimeInterval(85),
            peakHrAtSetEnd: 152,
            currentHrBpm: 108,
            restingHrBpm: 52,
            velocityLossPct: 24.0
        )
        XCTAssertTrue(ready.isReadyForNextSet)
        XCTAssertEqual(ready.readinessFraction, 1.0, accuracy: 0.001)
    }

    @MainActor
    func testTimelineLinkingAndSqliteWalPersistenceOfVbtSets() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_vbt_persist_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let url = tmpDir.appendingPathComponent("vbt.json")
        let store = ImprovingStore(persistenceURL: url)
        let iso = "2026-12-09"
        let wkStart: Int64 = 1_765_230_000
        let setStart: Int64 = wkStart + 14 * 60 + 22 // Min 14:22 into workout!
        let setEnd: Int64 = setStart + 43             // Min 15:05 into workout!

        let sampleTel = VbtSetTelemetry(
            sensorsUsedLabel: "WHOOP + Apple Watch (12 ejes)",
            meanConcentricVelMs: 0.64,
            peakConcentricVelMs: 0.81,
            firstRepVelMs: 0.72,
            lastRepVelMs: 0.56,
            velocityLossPct: 22.2,
            estimatedRir: 2,
            estimatedRpe: 8,
            avgRomCm: 44.0,
            avgRomArcDeg: 58.0,
            avgDepthPct: 96,
            partialRepsCount: 0,
            totalTutSec: 28.5,
            eccentricTutSec: 17.0,
            concentricTutSec: 10.5,
            peakPowerW: 410,
            meanPowerW: 295,
            totalWorkJ: 3100,
            formQualityScore: 93,
            stimulusLabel: "Hipertrofia óptima",
            interpretationSummary: "Hipertrofia óptima (RIR 2 · caída de velocidad −22 %).",
            startHrBpm: 112,
            peakHrBpm: 146,
            hrrDropBpm: 28,
            restBeforeSec: 105,
            dualWristFusionUsed: true,
            avgAsymmetryPct: 3.2,
            dominantSideLabel: "Equilibrado",
            leftMeanVelMs: 0.63,
            rightMeanVelMs: 0.65,
            leftAvgRomCm: 43.5,
            rightAvgRomCm: 44.5,
            reps: [
                VbtRepMetric(
                    repNumber: 1, offsetSecInSet: 0.0,
                    concentricMeanVelMs: 0.72, concentricPeakVelMs: 0.81,
                    eccentricDurationSec: 2.1, pauseDurationSec: 0.2, concentricDurationSec: 0.9,
                    romCm: 45.0, romArcDeg: 60.0, depthPct: 100,
                    peakPowerW: 410, meanPowerW: 320, velocityLossPct: 0.0,
                    isPartialRep: false, hadBounceOrImpulse: false,
                    watchPairedVelMs: 0.74, watchPairedRomCm: 45.5, asymmetryPct: 2.7
                )
            ],
            waveSamples: [
                VbtSavedWavePoint(idx: 0, timeSec: 0.0, displacementCm: 0.0, velocityMs: 0.0, phase: .rest),
                VbtSavedWavePoint(idx: 1, timeSec: 0.5, displacementCm: 24.0, velocityMs: 0.68, phase: .concentric),
                VbtSavedWavePoint(idx: 2, timeSec: 1.5, displacementCm: 4.0, velocityMs: -0.35, phase: .eccentric)
            ]
        )

        let setEntry = WorkoutExerciseSetEntry(
            id: "set_vbt_1",
            weightKg: 24.0,
            reps: 10,
            setKind: .effective,
            completed: true,
            startedAtEpochSec: setStart,
            endedAtEpochSec: setEnd,
            workoutOffsetStartSec: 0,
            workoutOffsetEndSec: 43,
            restBeforeSec: 105,
            vbtTelemetry: sampleTel
        )
        let exercise = WorkoutExerciseEntry(
            name: "Remo con mancuerna",
            trackingMode: .reps,
            sets: [setEntry],
            muscleBreakdown: [MuscleShareEntry(muscle: .dorsales, sharePct: 70, isPrimary: true)]
        )

        // Archive live exercises as if Watch workout ended just before HKWorkout sync arrived
        store.liveStrengthSession.storePendingArchive(PendingLiveVbtArchive(
            sessionId: "sess_live_1",
            dateIso: iso,
            workoutTitle: "Fuerza funcional",
            startedAtEpochSec: wkStart + 120,
            endedAtEpochSec: wkStart + 2400,
            exercises: [exercise]
        ))

        let hkWorkout = EffortEventItem(
            id: "hk_func_1",
            title: "Fuerza funcional",
            timeRange: "19:00 - 19:45",
            durationMin: 45,
            avgHrBpm: 128,
            strainScore: 10.5,
            strainPct: 35,
            categoryLabel: "Fuerza",
            kcal: 340,
            dateIso: iso,
            startEpochSec: wkStart,
            activeDurationSec: 2700,
            totalDurationSec: 2700,
            sourceName: "Apple Watch"
        )
        store.hasImportedOrPairedRealData = true
        store.realHistory[iso] = RealBiometricDaySummary(dateIso: iso, workouts: [hkWorkout])

        // Reconciler must match overlapping HKWorkout & align exact offset (14:22–15:05)!
        let linked = store.liveStrengthSession.attachPendingLiveExercisesIfMatched(into: &store.realHistory)
        XCTAssertTrue(linked)

        let linkedSet = try XCTUnwrap(store.realHistory[iso]?.workouts.first?.loggedExercises?.first?.sets.first)
        XCTAssertEqual(linkedSet.workoutOffsetStartSec, 14 * 60 + 22)
        XCTAssertEqual(linkedSet.workoutOffsetEndSec, 15 * 60 + 5)
        XCTAssertEqual(linkedSet.workoutOffsetRangeLabel, "14:22–15:05")
        XCTAssertEqual(linkedSet.vbtTelemetry?.estimatedRir, 2)
        XCTAssertEqual(linkedSet.vbtTelemetry?.waveSamples.count, 3)

        // Survives SQLite WAL cold-boot persistence!
        store.persistState(immediate: true)
        let reloaded = ImprovingStore(persistenceURL: url)
        let reloadedSet = try XCTUnwrap(reloaded.realHistory[iso]?.workouts.first?.loggedExercises?.first?.sets.first)
        XCTAssertEqual(reloadedSet.workoutOffsetRangeLabel, "14:22–15:05")
        XCTAssertEqual(reloadedSet.vbtTelemetry?.meanConcentricVelMs, 0.64)
        XCTAssertEqual(reloadedSet.vbtTelemetry?.reps.count, 1)
        XCTAssertEqual(reloadedSet.vbtTelemetry?.waveSamples.count, 3)
    }

    @MainActor
    func testWatchLiveWorkoutStartedEventAndDeepLinkRoute() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_watch_live_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))
        WatchConnectivityBridge.shared.resetForTests()

        let payload = WatchLiveWorkoutPayload(
            sessionId: "watch_sess_99",
            workoutTitle: "Fuerza funcional",
            isFunctionalStrength: true,
            isStrength: true,
            startedAtEpoch: Date().timeIntervalSince1970,
            elapsedSec: 5,
            liveHrBpm: 118,
            activeKcal: 12,
            liveZoneIndex: 2,
            isPaused: false,
            currentExerciseName: "Remo con mancuerna",
            completedSetsCount: 0,
            motionBatch: nil
        )
        let ev = WatchInboundEvent(kind: .liveWorkoutStarted, dateIso: "2026-12-09", workoutTitle: "Fuerza funcional", liveWorkout: payload)
        XCTAssertTrue(WatchConnectivityBridge.shared.handleInboundEvent(ev, into: store))
        XCTAssertTrue(store.liveStrengthSession.isSessionActive)
        XCTAssertTrue(store.liveStrengthSession.startedFromWatch)
        XCTAssertEqual(store.liveStrengthSession.workoutTitle, "Fuerza funcional")
        XCTAssertEqual(store.liveStrengthSession.liveHrBpm, 118)

        store.handleDeepLinkRoute("liveworkout")
        XCTAssertEqual(store.pendingDeepLinkRoute?.destination, .liveWorkout)

        let endEv = WatchInboundEvent(kind: .liveWorkoutEnded, dateIso: "2026-12-09", workoutTitle: "Fuerza funcional", liveWorkout: payload)
        XCTAssertTrue(WatchConnectivityBridge.shared.handleInboundEvent(endEv, into: store))
        XCTAssertFalse(store.liveStrengthSession.isSessionActive)
    }
}
