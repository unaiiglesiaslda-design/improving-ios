import XCTest
import Foundation
import CoreBluetooth
import WhoopBLE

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
}
