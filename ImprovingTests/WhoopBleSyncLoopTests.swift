import XCTest
import Foundation
import CoreBluetooth
import WhoopProtocol
import WhoopBLE
@testable import Improving

final class WhoopBleSyncLoopTests: XCTestCase {

    func testBackfillPolicyBlocksImmediateReconnectBurstWithin90Seconds() {
        let t0: TimeInterval = 1_760_000_000
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .connect, now: t0, lastBackfillAt: nil))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .connect, now: t0 + 12, lastBackfillAt: t0))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .connect, now: t0 + 89, lastBackfillAt: t0))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .connect, now: t0 + 91, lastBackfillAt: t0))
        // Manual tap always overrides the 90s connect floor
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .manual, now: t0 + 5, lastBackfillAt: t0))
    }

    func testMarginalRadioDetectorTripsAfterTwoQuickArmTimeouts() {
        var detector = WhoopMarginalRadioDetector(tripThreshold: 2, quickTimeoutWindow: 20.0)
        let first = detector.connectionEnded(wasArmed: true, secondsSinceArm: 4.5, timedOut: true)
        XCTAssertFalse(first)
        XCTAssertFalse(detector.tripped)

        let second = detector.connectionEnded(wasArmed: true, secondsSinceArm: 9.0, timedOut: true)
        XCTAssertTrue(second)
        XCTAssertTrue(detector.tripped)

        detector.reset()
        XCTAssertFalse(detector.tripped)
        XCTAssertEqual(detector.consecutiveArmTimeouts, 0)
    }

    func testMarginalRadioDetectorResetsStreakOnCleanOrSlowDisconnect() {
        var detector = WhoopMarginalRadioDetector(tripThreshold: 2, quickTimeoutWindow: 20.0)
        _ = detector.connectionEnded(wasArmed: true, secondsSinceArm: 5.0, timedOut: true)
        XCTAssertEqual(detector.consecutiveArmTimeouts, 1)

        // Slow healthy disconnect resets streak
        _ = detector.connectionEnded(wasArmed: true, secondsSinceArm: 120.0, timedOut: false)
        XCTAssertEqual(detector.consecutiveArmTimeouts, 0)
        XCTAssertFalse(detector.tripped)
    }

    func testPostBondLoopDetectorTripsAndProvidesPairingGuide() {
        var detector = WhoopPostBondLoopDetector(tripThreshold: 2, quickTimeoutWindow: 12.0)
        XCTAssertFalse(detector.connectionEnded(wasBonded: true, secondsSinceBond: 3.2, isTimeoutOrPairingReset: true))
        XCTAssertTrue(detector.connectionEnded(wasBonded: true, secondsSinceBond: 4.8, isTimeoutOrPairingReset: true))
        XCTAssertTrue(detector.tripped)
        XCTAssertFalse(WhoopPostBondLoopDetector.recoveryGuideText().isEmpty)
    }

    func testConnectionDiagnosticsBackoffProgression() {
        XCTAssertEqual(WhoopConnectionDiagnostics.reconnectBackoffSeconds(rapidDropStreak: 0), 0.0)
        XCTAssertEqual(WhoopConnectionDiagnostics.reconnectBackoffSeconds(rapidDropStreak: 1), 0.0)
        XCTAssertEqual(WhoopConnectionDiagnostics.reconnectBackoffSeconds(rapidDropStreak: 2), 5.0)
        XCTAssertEqual(WhoopConnectionDiagnostics.reconnectBackoffSeconds(rapidDropStreak: 3), 15.0)
        XCTAssertEqual(WhoopConnectionDiagnostics.reconnectBackoffSeconds(rapidDropStreak: 6), 30.0)
    }

    func testConnectionDiagnosticsErrorClassification() {
        let timeoutErr = NSError(domain: CBErrorDomain, code: CBError.connectionTimeout.rawValue)
        let peerRemoved = NSError(domain: CBErrorDomain, code: CBError.peerRemovedPairingInformation.rawValue)
        XCTAssertTrue(WhoopConnectionDiagnostics.isTimeoutOrPairingError(timeoutErr))
        XCTAssertFalse(WhoopConnectionDiagnostics.isPeerRemovedPairingError(timeoutErr))
        XCTAssertTrue(WhoopConnectionDiagnostics.isTimeoutOrPairingError(peerRemoved))
        XCTAssertTrue(WhoopConnectionDiagnostics.isPeerRemovedPairingError(peerRemoved))
        XCTAssertTrue(WhoopConnectionDiagnostics.describeError(timeoutErr).contains("connectionTimeout"))
    }

    func testOffloadProgressStrictlyTracksRealPagesWithoutFalse98PctJump() {
        // Real 46,000-page WHOOP 4.0 backlog: even if a chunk timestamp jumps close to newestUnix,
        // hardware page progress MUST stay strictly truthful (~1.1%, NEVER jumping to 98%!)
        let pEarly = WhoopOffloadProgressCalculator.computeProgress(
            oldestUnix: nil,
            firstChunkUnix: 1_760_000_000,
            newestUnix: 1_760_010_000,
            wallNowUnix: 1_760_010_000,
            currentChunkUnix: 1_760_009_900, // near-now timestamp that used to fake 98%!
            startBacklogPages: 46_000,
            currentBacklogPages: 45_500,     // only 500 of 46,000 pages drained
            chunksAckedInSession: 15,
            framesInSession: 300,
            previousProgress: 0.0
        )
        XCTAssertEqual(pEarly, 500.0 / 46_000.0, accuracy: 0.001, "Page ratio must NOT be hijacked by chunk unix!")

        // Calling computeProgress 400 times with unchanged remaining pages MUST produce ZERO fake creep!
        var prev = pEarly
        for i in 1...400 {
            prev = WhoopOffloadProgressCalculator.computeProgress(
                oldestUnix: nil,
                firstChunkUnix: 1_760_000_000,
                newestUnix: 1_760_010_000,
                wallNowUnix: 1_760_010_000,
                currentChunkUnix: 1_760_009_900,
                startBacklogPages: 46_000,
                currentBacklogPages: 45_500,
                chunksAckedInSession: 15 + i,
                framesInSession: 300 + i * 16,
                previousProgress: prev
            )
        }
        XCTAssertEqual(prev, pEarly, accuracy: 0.0001, "Repeated updates without page drainage must NEVER creep to 98%!")

        // Halfway through 46k pages (23,000 left) → exact 50%
        let pHalf = WhoopOffloadProgressCalculator.computeProgress(
            oldestUnix: nil,
            firstChunkUnix: 1_760_000_000,
            newestUnix: 1_760_010_000,
            wallNowUnix: 1_760_010_000,
            currentChunkUnix: 1_760_005_000,
            startBacklogPages: 46_000,
            currentBacklogPages: 23_000,
            chunksAckedInSession: 600,
            framesInSession: 12_000,
            previousProgress: prev
        )
        XCTAssertEqual(pHalf, 0.50, accuracy: 0.001)

        // Near end (460 left out of 46,000) → 99%
        let pNearEnd = WhoopOffloadProgressCalculator.computeProgress(
            oldestUnix: nil,
            firstChunkUnix: 1_760_000_000,
            newestUnix: 1_760_010_000,
            wallNowUnix: 1_760_010_000,
            currentChunkUnix: 1_760_009_850,
            startBacklogPages: 46_000,
            currentBacklogPages: 460,
            chunksAckedInSession: 1200,
            framesInSession: 24_000,
            previousProgress: pHalf
        )
        XCTAssertEqual(pNearEnd, 0.99, accuracy: 0.001)

        // Live trim_cursor page tracking (both non-wrapped and ring-wrapped around T=131072)
        XCTAssertEqual(
            WhoopOffloadProgressCalculator.estimateRemainingPagesFromTrim(
                trimCursor: 45_000,
                writePage: 90_000,
                readPage: 44_000,
                capacity: 131_072,
                startBacklogPages: 46_000
            ),
            45_000
        )
        XCTAssertEqual(
            WhoopOffloadProgressCalculator.estimateRemainingPagesFromTrim(
                trimCursor: 1_000, // wrapped past 131,072 from readPage=110,000 (walked = 22,072)
                writePage: 24_928,
                readPage: 110_000,
                capacity: 131_072,
                startBacklogPages: 46_000
            ),
            46_000 - 22_072
        )
        // Sentinel or out-of-range trim_cursor safely returns nil
        XCTAssertNil(WhoopOffloadProgressCalculator.estimateRemainingPagesFromTrim(
            trimCursor: 0xFFFF_FFFF,
            writePage: 90_000,
            readPage: 44_000,
            capacity: 131_072,
            startBacklogPages: 46_000
        ))

        XCTAssertEqual(WhoopOffloadProgressCalculator.stallRetryBackoffSeconds(attempt: 0), 6.0)
        XCTAssertEqual(WhoopOffloadProgressCalculator.stallRetryBackoffSeconds(attempt: 1), 12.0)
        XCTAssertEqual(WhoopOffloadProgressCalculator.stallRetryBackoffSeconds(attempt: 2), 24.0)
    }

    func testFollowUpProbeOnlyContinuesWhenFreshBacklogActuallyDecreasedAndRemainsHigh() {
        // Tiny tail batch (< 2 chunks) finishes immediately without extra GET_DATA_RANGE round-trip
        XCTAssertFalse(WhoopOffloadProgressCalculator.shouldQueryMoreAfterComplete(
            receivedRecords: true,
            trimAdvanced: true,
            chunksInBatch: 1,
            batchIndex: 0,
            liveImuStreaming: false,
            isReady: true
        ))
        // Substantial batch (and even multi-day batch #60) probes fresh GET_DATA_RANGE
        XCTAssertTrue(WhoopOffloadProgressCalculator.shouldQueryMoreAfterComplete(
            receivedRecords: true,
            trimAdvanced: true,
            chunksInBatch: 4,
            batchIndex: 60,
            liveImuStreaming: false,
            isReady: true
        ))
        // Fresh GET_DATA_RANGE decreased from 200 -> 110 pages: continue!
        XCTAssertTrue(WhoopOffloadProgressCalculator.shouldLaunchFollowUpBatch(
            freshBacklogPages: 110,
            previousBatchBacklogPages: 200,
            currentChunkUnix: 1_760_005_000,
            newestUnix: 1_760_010_000
        ))
        // Stale / unchanged page count (110 -> 110): STOP immediately (prevents infinite 93% loop!)
        XCTAssertFalse(WhoopOffloadProgressCalculator.shouldLaunchFollowUpBatch(
            freshBacklogPages: 110,
            previousBatchBacklogPages: 110,
            currentChunkUnix: 1_760_005_000,
            newestUnix: 1_760_010_000
        ))
        // Caught up (<= 2 pages): STOP immediately
        XCTAssertFalse(WhoopOffloadProgressCalculator.shouldLaunchFollowUpBatch(
            freshBacklogPages: 2,
            previousBatchBacklogPages: 110,
            currentChunkUnix: 1_760_009_900,
            newestUnix: 1_760_010_000
        ))
    }

    @MainActor
    func testSQLitePendingWhoopChunkJournalSurvivesInterruptedOffload() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("whoop_wal_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let snapUrl = tmpDir.appendingPathComponent("improving.json")

        let store = ImprovingStore(persistenceURL: snapUrl)
        store.flushPersistenceNow()

        let sqlite = ImprovingSQLiteStore(dbURL: ImprovingSQLiteStore.sqliteURL(for: snapUrl))
        let nowEp = Int(Date().timeIntervalSince1970) - 3600
        let sampleStreams = Streams(
            hr: [HRSample(ts: nowEp, bpm: 62)],
            rr: [RRInterval(ts: nowEp, rrMs: 920, srcChannel: .whoop4Historical)]
        )
        let rowId = sqlite.appendWhoopPendingChunk(streams: sampleStreams, familyRaw: "whoop4")
        XCTAssertNotNil(rowId)

        let recovered = sqlite.loadFullSnapshot()
        let recoveredDays = recovered?.whoopSensorCacheByDate ?? [:]
        XCTAssertFalse(recoveredDays.isEmpty)
        XCTAssertEqual(recoveredDays.values.first?.totalHrSamples, 1)
        XCTAssertEqual(recoveredDays.values.first?.totalRrBeats, 1)

        // Compaction purges journal cleanly once folded into whoop_sensor_days
        XCTAssertTrue(sqlite.commitBatchedWhoopDays(recoveredDays, purgeChunksUpToId: rowId))
    }

    // MARK: - Incremental Sync Gates (WHOOP + HealthKit)

    func testWhoopIncrementalSyncGateSkipsAutoWhenCaughtUp() {
        let now = 1_776_000_000
        // Auto trigger with < 3 pages behind → skip offload completely
        XCTAssertTrue(WhoopIncrementalSyncGate.shouldSkipOffload(
            trigger: .connect,
            pagesBehind: 0,
            newestUnix: now,
            lastSyncedChunkUnix: now - 3600,
            nowUnix: now
        ))
        XCTAssertTrue(WhoopIncrementalSyncGate.shouldSkipOffload(
            trigger: .foreground,
            pagesBehind: 2,
            newestUnix: now,
            lastSyncedChunkUnix: now - 3600,
            nowUnix: now
        ))
        // Auto trigger with <= 5 min of new samples → skip offload
        XCTAssertTrue(WhoopIncrementalSyncGate.shouldSkipOffload(
            trigger: .connect,
            pagesBehind: 10,
            newestUnix: now,
            lastSyncedChunkUnix: now - 180,
            nowUnix: now
        ))
        // Auto trigger with genuine new pages AND > 5 min new data → allow offload
        XCTAssertFalse(WhoopIncrementalSyncGate.shouldSkipOffload(
            trigger: .connect,
            pagesBehind: 15,
            newestUnix: now,
            lastSyncedChunkUnix: now - 1800,
            nowUnix: now
        ))
        // Manual tap skips ONLY when GET_DATA_RANGE explicitly says 0 pages
        XCTAssertTrue(WhoopIncrementalSyncGate.shouldSkipOffload(
            trigger: .manual,
            pagesBehind: 0,
            newestUnix: now,
            lastSyncedChunkUnix: now - 60,
            nowUnix: now
        ))
        XCTAssertFalse(WhoopIncrementalSyncGate.shouldSkipOffload(
            trigger: .manual,
            pagesBehind: 2,
            newestUnix: now,
            lastSyncedChunkUnix: now - 60,
            nowUnix: now
        ))
    }

    func testWhoopIncrementalSyncGateFastSkipsAlreadySavedChunksOnly() {
        let savedUnix = 1_776_000_000
        // Older chunk with trim cursor at or behind last saved trim → already saved (fast-ACK only)
        XCTAssertTrue(WhoopIncrementalSyncGate.isAlreadySavedChunk(
            unix: UInt32(savedUnix - 600),
            trimCursor: 4_000,
            lastSyncedChunkUnix: savedUnix,
            lastSyncedTrimCursor: 4_500
        ))
        // Newer chunk → must be persisted
        XCTAssertFalse(WhoopIncrementalSyncGate.isAlreadySavedChunk(
            unix: UInt32(savedUnix + 120),
            trimCursor: 4_600,
            lastSyncedChunkUnix: savedUnix,
            lastSyncedTrimCursor: 4_500
        ))
        // Ring-buffer wraparound (huge gap between cursors) → never falsely skipped
        XCTAssertFalse(WhoopIncrementalSyncGate.isAlreadySavedChunk(
            unix: UInt32(savedUnix - 600),
            trimCursor: 100,
            lastSyncedChunkUnix: savedUnix,
            lastSyncedTrimCursor: 900_000
        ))
    }

    func testComputeIncrementalHealthKitDaysOnlyFetchesDelta() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let day10Noon = Date(timeIntervalSince1970: 1_775_822_400) // 2026-04-10 12:00 UTC
        // Empty local history → one-time 60d bootstrap
        XCTAssertEqual(ImprovingStore.computeIncrementalHealthKitDays(
            now: day10Noon,
            lastSyncEpoch: 0,
            hasExistingWatchHistory: false,
            dayChanged: false,
            calendar: cal
        ), 60)
        // Existing history, same-day sync 2 hours earlier → fetch ONLY 1 day (today)
        XCTAssertEqual(ImprovingStore.computeIncrementalHealthKitDays(
            now: day10Noon,
            lastSyncEpoch: day10Noon.timeIntervalSince1970 - 7200,
            hasExistingWatchHistory: true,
            dayChanged: false,
            calendar: cal
        ), 1)
        // Existing history, crossed midnight (1 day later) → fetch 2 days (yesterday + today)
        XCTAssertEqual(ImprovingStore.computeIncrementalHealthKitDays(
            now: day10Noon,
            lastSyncEpoch: day10Noon.timeIntervalSince1970 - 86_400,
            hasExistingWatchHistory: true,
            dayChanged: true,
            calendar: cal
        ), 2)
        // Existing history, app unopened for 4 days → fetch 5 days (capped at 14)
        XCTAssertEqual(ImprovingStore.computeIncrementalHealthKitDays(
            now: day10Noon,
            lastSyncEpoch: day10Noon.timeIntervalSince1970 - 4 * 86_400,
            hasExistingWatchHistory: true,
            dayChanged: false,
            calendar: cal
        ), 5)
    }

    // MARK: - Strict Zero-Phantom-Sleep Gates (Midnight Awake / Evening Sofa / Real Night)

    func testMidnightAwakeEveningSittingNeverProducesPhantomSleepOrRecovery() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let wakeIso = "2026-12-10"
        let wakeDate = try XCTUnwrap(AppFormatters.parseIsoDay(wakeIso, calendar: cal))
        let wakeStart = Int(cal.startOfDay(for: wakeDate).timeIntervalSince1970)

        // Scenario 1: Calm sitting from 20:00 -> 00:04 (4h total, ended right at 00:04 while user opens app!)
        var cache: [String: WhoopBleDailySensorCache] = [:]
        var hrs: [HRSample] = []
        for s in stride(from: -4 * 3600, to: 4 * 60, by: 30) {
            hrs.append(HRSample(ts: wakeStart + s, bpm: 56))
        }
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: hrs), family: .whoop4, cache: &cache, calendar: cal)

        let at0004 = Double(wakeStart + 4 * 60)
        XCTAssertNil(DualSensorFusionEngine.detectStandaloneWhoopSleep(
            wakeDateIso: wakeIso,
            cache: cache,
            restingHrHint: 52.0,
            daytimeHrRef: 68.0,
            calendar: cal,
            nowEpoch: at0004
        ), "Sitting awake until 00:04 AM MUST NOT produce phantom sleep!")

        // Even full reconcileHistory at 00:04 AM MUST keep Sleep & Recovery nil!
        let reconciled = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [:],
            whoopCacheByDate: cache,
            existingHistory: [:],
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: UserPhysiologyProfile(),
                fusionMode: .autoBestOfBoth,
                hrvMethod: .bevel,
                calendar: cal,
                nowEpoch: at0004
            )
        )
        let today = reconciled[wakeIso]
        XCTAssertFalse(today?.hasRecordedSleep ?? false, "Must NOT report recorded sleep at 00:04 AM before sleeping")
        XCTAssertNil(today?.sleepPct, "Sleep % MUST remain nil before real sleep")
        XCTAssertNil(today?.recoveryPct, "Recovery % MUST remain nil before real sleep")

        // Scenario 2: Awake sofa HR (~64 bpm vs 52 RHR) lasting 23:00 -> 02:30 MUST be rejected
        var sofaCache: [String: WhoopBleDailySensorCache] = [:]
        var sofaHrs: [HRSample] = []
        for s in stride(from: -3600, to: 2 * 3600 + 30 * 60, by: 30) {
            sofaHrs.append(HRSample(ts: wakeStart + s, bpm: 64))
        }
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: sofaHrs), family: .whoop4, cache: &sofaCache, calendar: cal)
        XCTAssertNil(DualSensorFusionEngine.detectStandaloneWhoopSleep(
            wakeDateIso: wakeIso,
            cache: sofaCache,
            restingHrHint: 52.0,
            daytimeHrRef: 68.0,
            calendar: cal,
            nowEpoch: Double(wakeStart + 9 * 3600)
        ), "Elevated awake sofa HR (64 bpm vs 52 RHR) MUST NOT pass as sleep!")

        // Scenario 3: Genuine completed Watch-off night (23:30 -> 07:00 at 50 bpm, checked at 07:40 AM) MUST succeed!
        var realNightCache: [String: WhoopBleDailySensorCache] = [:]
        var nightHrs: [HRSample] = []
        for s in stride(from: -30 * 60, to: 7 * 3600, by: 30) {
            nightHrs.append(HRSample(ts: wakeStart + s, bpm: 50))
        }
        for s in stride(from: 7 * 3600, to: 7 * 3600 + 35 * 60, by: 30) {
            nightHrs.append(HRSample(ts: wakeStart + s, bpm: 78))
        }
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: nightHrs), family: .whoop4, cache: &realNightCache, calendar: cal)
        let realSleep = DualSensorFusionEngine.detectStandaloneWhoopSleep(
            wakeDateIso: wakeIso,
            cache: realNightCache,
            restingHrHint: 52.0,
            daytimeHrRef: 68.0,
            calendar: cal,
            nowEpoch: Double(wakeStart + 7 * 3600 + 40 * 60)
        )
        XCTAssertNotNil(realSleep, "Genuine completed 7.5h WHOOP night MUST still be detected after waking up")
        XCTAssertGreaterThanOrEqual(realSleep?.asleepMinutes ?? 0, 420)
    }
}
