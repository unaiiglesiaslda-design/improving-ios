import Foundation

/// What prompted a sync attempt. Mirrors WHOOP (15-min periodic floor + event-triggered "process now"
/// syncs + the strap's own prompt events + manual), adapted to iOS.
public enum BackfillTrigger: Sendable {
    case periodic      // the repeating timer while connected+bonded
    case connect       // a (re)connect / bond confirmation
    case foreground    // the app became active (scenePhase .active)
    case manual        // the user tapped "Sync now"
    case strap         // an incoming strap EVENT packet (WHOOP's HighFreqSyncPrompt analog)
    case autoContinue  // #364: an immediate back-to-back continuation of a deep oldest-first backlog,
                       // fired right after a 60s idle-cap exit while still connected. Like .manual it
                       // bypasses the floor — the whole point is to NOT wait the 15-min periodic floor —
                       // but it's separately bounded by BLEManager's consecutive-cap + trim spin-detector,
                       // so it can't loop forever the way an un-floored periodic could.
}

/// Pure rate-limiter for historical-offload kicks. No BLE/store deps. Floors match WHOOP
/// (observed: ~15-min periodic + expedited event syncs).
public enum BackfillPolicy: Sendable {
    public static let periodicFloorSeconds: TimeInterval = 900   // 15 min
    public static let eventFloorSeconds: TimeInterval = 90       // absorbs reconnect-flaps / event bursts
    public static let emptyBackoffThreshold = 3                  // empties before the floor starts stretching
    public static let maxEmptyBackoff: Double = 4                // cap → ~6-min event / 1-hr periodic floor

    public static func shouldRun(trigger: BackfillTrigger, now: TimeInterval,
                          lastBackfillAt: TimeInterval?, emptyStreak: Int = 0,
                          clockUntrusted: Bool = false) -> Bool {
        guard let last = lastBackfillAt else { return true }
        let elapsed = now - last
        let backoff: Double = emptyStreak >= emptyBackoffThreshold
            ? min(pow(2.0, Double(emptyStreak - emptyBackoffThreshold + 1)), maxEmptyBackoff)
            : 1.0
        switch trigger {
        // .manual (user-tapped) and .autoContinue (#364 expedited backlog drain) always run — both are
        // deliberately un-floored; .autoContinue's runaway protection lives in BLEManager's cap, not here.
        case .manual, .autoContinue: return true
        case .connect, .foreground:  return elapsed >= eventFloorSeconds
        // #160: a future-dated-clock strap's recurring automatic offloads are near-useless (#1012 won't
        // trust the range) but each holds the link ~60s and starves the WHOOP4 realtime-HR re-arm, so skip
        // them entirely — not just stretch the floor. The .connect pass above still re-checks the clock.
        case .strap:                 return !clockUntrusted && elapsed >= eventFloorSeconds * backoff
        case .periodic:              return !clockUntrusted && elapsed >= periodicFloorSeconds * backoff
        }
    }
}
