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

    func testOffloadProgressMonotonicAndStallBackoff() {
        let p1 = WhoopOffloadProgressCalculator.computeProgress(
            oldestUnix: 1_760_000_000,
            newestUnix: 1_760_010_000,
            currentChunkUnix: 1_760_002_500,
            startBacklogPages: 200,
            currentBacklogPages: 160,
            chunksAckedInSession: 4,
            framesInSession: 40,
            previousProgress: 0.02
        )
        XCTAssertGreaterThanOrEqual(p1, 0.24)
        XCTAssertLessThanOrEqual(p1, 0.99)

        // Never regresses even if currentChunkUnix lags behind prior progress
        let p2 = WhoopOffloadProgressCalculator.computeProgress(
            oldestUnix: 1_760_000_000,
            newestUnix: 1_760_010_000,
            currentChunkUnix: 1_760_001_000,
            startBacklogPages: 200,
            currentBacklogPages: 170,
            chunksAckedInSession: 5,
            framesInSession: 50,
            previousProgress: p1
        )
        XCTAssertGreaterThanOrEqual(p2, p1)

        XCTAssertEqual(WhoopOffloadProgressCalculator.stallRetryBackoffSeconds(attempt: 0), 8.0)
        XCTAssertEqual(WhoopOffloadProgressCalculator.stallRetryBackoffSeconds(attempt: 1), 16.0)
        XCTAssertEqual(WhoopOffloadProgressCalculator.stallRetryBackoffSeconds(attempt: 2), 30.0)
    }

    func testShouldContinueBatchSupportsDeepBacklogBeyond8BatchesAndNilPagesFallback() {
        XCTAssertTrue(WhoopOffloadProgressCalculator.shouldContinueBatch(
            receivedRecords: true,
            trimAdvanced: true,
            backlogPagesBehind: 120,
            currentChunkUnix: 1_760_005_000,
            newestUnix: 1_760_010_000,
            chunksInBatch: 12,
            batchIndex: 15,
            liveImuStreaming: false,
            isReady: true
        ))
        // Fallback when firmware omits W/U/T counters (`backlogPagesBehind == nil`)
        XCTAssertTrue(WhoopOffloadProgressCalculator.shouldContinueBatch(
            receivedRecords: true,
            trimAdvanced: true,
            backlogPagesBehind: nil,
            currentChunkUnix: 1_760_005_000,
            newestUnix: 1_760_010_000,
            chunksInBatch: 8,
            batchIndex: 3,
            liveImuStreaming: false,
            isReady: true
        ))
        // Stops cleanly once backlog <= 4 pages
        XCTAssertFalse(WhoopOffloadProgressCalculator.shouldContinueBatch(
            receivedRecords: true,
            trimAdvanced: true,
            backlogPagesBehind: 2,
            currentChunkUnix: 1_760_009_900,
            newestUnix: 1_760_010_000,
            chunksInBatch: 4,
            batchIndex: 3,
            liveImuStreaming: false,
            isReady: true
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
}
