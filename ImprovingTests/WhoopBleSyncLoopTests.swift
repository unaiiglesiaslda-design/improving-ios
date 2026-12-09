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

    func testOffloadProgressMonotonicReaches98PctWithoutOldestUnixAndStallBackoff() {
        // Real WHOOP 4.0 frames often have oldestUnix == nil; firstChunkUnix anchors the real span
        let p1 = WhoopOffloadProgressCalculator.computeProgress(
            oldestUnix: nil,
            firstChunkUnix: 1_760_000_000,
            newestUnix: 1_760_010_000,
            wallNowUnix: 1_760_010_000,
            currentChunkUnix: 1_760_002_500,
            startBacklogPages: 200,
            currentBacklogPages: 160,
            chunksAckedInSession: 4,
            framesInSession: 40,
            previousProgress: 0.02
        )
        XCTAssertGreaterThanOrEqual(p1, 0.24)
        XCTAssertLessThanOrEqual(p1, 0.99)

        // Near end of real span reaches >= 98% (never stuck at 93% asymptotic ceiling!)
        let pNearEnd = WhoopOffloadProgressCalculator.computeProgress(
            oldestUnix: nil,
            firstChunkUnix: 1_760_000_000,
            newestUnix: 1_760_010_000,
            wallNowUnix: 1_760_010_000,
            currentChunkUnix: 1_760_009_850,
            startBacklogPages: 200,
            currentBacklogPages: 10,
            chunksAckedInSession: 95,
            framesInSession: 950,
            previousProgress: p1
        )
        XCTAssertGreaterThanOrEqual(pNearEnd, 0.98)

        // Never regresses even if currentChunkUnix lags behind prior progress
        let p2 = WhoopOffloadProgressCalculator.computeProgress(
            oldestUnix: nil,
            firstChunkUnix: 1_760_000_000,
            newestUnix: 1_760_010_000,
            wallNowUnix: 1_760_010_000,
            currentChunkUnix: 1_760_001_000,
            startBacklogPages: 200,
            currentBacklogPages: 170,
            chunksAckedInSession: 96,
            framesInSession: 960,
            previousProgress: pNearEnd
        )
        XCTAssertGreaterThanOrEqual(p2, pNearEnd)

        XCTAssertEqual(WhoopOffloadProgressCalculator.stallRetryBackoffSeconds(attempt: 0), 6.0)
        XCTAssertEqual(WhoopOffloadProgressCalculator.stallRetryBackoffSeconds(attempt: 1), 12.0)
        XCTAssertEqual(WhoopOffloadProgressCalculator.stallRetryBackoffSeconds(attempt: 2), 24.0)
    }

    func testFollowUpProbeOnlyContinuesWhenFreshBacklogActuallyDecreasedAndRemainsHigh() {
        // Small tail batch (< 6 chunks) finishes immediately without extra GET_DATA_RANGE round-trip
        XCTAssertFalse(WhoopOffloadProgressCalculator.shouldQueryMoreAfterComplete(
            receivedRecords: true,
            trimAdvanced: true,
            chunksInBatch: 3,
            batchIndex: 0,
            liveImuStreaming: false,
            isReady: true
        ))
        // Substantial batch probes fresh GET_DATA_RANGE
        XCTAssertTrue(WhoopOffloadProgressCalculator.shouldQueryMoreAfterComplete(
            receivedRecords: true,
            trimAdvanced: true,
            chunksInBatch: 14,
            batchIndex: 2,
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
        // Caught up (<= 10 pages): STOP immediately
        XCTAssertFalse(WhoopOffloadProgressCalculator.shouldLaunchFollowUpBatch(
            freshBacklogPages: 6,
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
}
