import Foundation
import CoreBluetooth

/// Detects a marginal WHOOP 4.0 Bluetooth radio that drops the link immediately after
/// arming the proprietary realtime stream (`#80`), falling back cleanly to low-bandwidth `0x2A37`.
public struct WhoopMarginalRadioDetector: Equatable, Sendable {
    public let tripThreshold: Int
    public let quickTimeoutWindow: TimeInterval

    public private(set) var consecutiveArmTimeouts: Int = 0
    public private(set) var tripped: Bool = false

    public init(tripThreshold: Int = 2, quickTimeoutWindow: TimeInterval = 20.0) {
        self.tripThreshold = tripThreshold
        self.quickTimeoutWindow = quickTimeoutWindow
    }

    @discardableResult
    public mutating func connectionEnded(
        wasArmed: Bool,
        secondsSinceArm: TimeInterval?,
        timedOut: Bool
    ) -> Bool {
        let armCausedTimeout = wasArmed && timedOut && (secondsSinceArm.map { $0 <= quickTimeoutWindow } ?? false)
        guard armCausedTimeout else {
            consecutiveArmTimeouts = 0
            return false
        }
        consecutiveArmTimeouts += 1
        if !tripped && consecutiveArmTimeouts >= tripThreshold {
            tripped = true
            return true
        }
        return false
    }

    public mutating func reset() {
        consecutiveArmTimeouts = 0
        tripped = false
    }
}

/// Detects a WHOOP bond-loop (`#617`): the strap bonds/connects and immediately drops
/// with a connection timeout or stale pairing reset in a tight cycle.
public struct WhoopPostBondLoopDetector: Equatable, Sendable {
    public let tripThreshold: Int
    public let quickTimeoutWindow: TimeInterval

    public private(set) var consecutiveBondTimeouts: Int = 0
    public private(set) var tripped: Bool = false

    public init(tripThreshold: Int = 2, quickTimeoutWindow: TimeInterval = 12.0) {
        self.tripThreshold = tripThreshold
        self.quickTimeoutWindow = quickTimeoutWindow
    }

    @discardableResult
    public mutating func connectionEnded(
        wasBonded: Bool,
        secondsSinceBond: TimeInterval?,
        isTimeoutOrPairingReset: Bool
    ) -> Bool {
        let quickDrop = wasBonded && isTimeoutOrPairingReset
            && (secondsSinceBond.map { $0 <= quickTimeoutWindow } ?? false)
        guard quickDrop else {
            consecutiveBondTimeouts = 0
            return false
        }
        consecutiveBondTimeouts += 1
        if !tripped && consecutiveBondTimeouts >= tripThreshold {
            tripped = true
            return true
        }
        return false
    }

    public mutating func reset() {
        consecutiveBondTimeouts = 0
        tripped = false
    }

    public static func recoveryGuideText() -> String {
        "Tu WHOOP se conecta y cae a los pocos segundos. Suele ocurrir tras una actualización o si la app oficial / iOS retiene un emparejamiento antiguo: 1) Cierra la app oficial de WHOOP si la tuvieras, 2) Abre Ajustes del iPhone → Bluetooth y pulsa «Olvidar este dispositivo» en tu WHOOP, 3) Quítatela, tócala hasta que parpadee luz azul y pulsa «Reintentar conexión»."
    }
}

/// Pure helpers for disconnect classification, backoff cadence, and diagnostic formatting.
public enum WhoopConnectionDiagnostics: Sendable {
    /// Progressive reconnect delay after rapid involuntary drops (< 15 s link uptime) so
    /// CoreBluetooth never hammers a crashing link in a tight loop.
    public static func reconnectBackoffSeconds(rapidDropStreak: Int) -> TimeInterval {
        switch rapidDropStreak {
        case ...1: return 0.0
        case 2:    return 5.0
        case 3:    return 15.0
        default:   return 30.0
        }
    }

    public static func isTimeoutOrPairingError(_ error: Error?) -> Bool {
        guard let ns = error as NSError? else { return false }
        if ns.domain == CBErrorDomain, let code = CBError.Code(rawValue: ns.code) {
            switch code {
            case .connectionTimeout, .peripheralDisconnected, .peerRemovedPairingInformation, .operationCancelled:
                return true
            default:
                return false
            }
        }
        return false
    }

    public static func isPeerRemovedPairingError(_ error: Error?) -> Bool {
        guard let ns = error as NSError?, ns.domain == CBErrorDomain else { return false }
        return CBError.Code(rawValue: ns.code) == .peerRemovedPairingInformation
    }

    public static func describeError(_ error: Error?) -> String {
        guard let error else { return "sin error" }
        let ns = error as NSError
        if ns.domain == CBErrorDomain, let code = CBError.Code(rawValue: ns.code) {
            let token: String
            switch code {
            case .connectionTimeout: token = "connectionTimeout"
            case .peripheralDisconnected: token = "peripheralDisconnected"
            case .peerRemovedPairingInformation: token = "peerRemovedPairing"
            case .connectionFailed: token = "connectionFailed"
            case .operationCancelled: token = "operationCancelled"
            case .notConnected: token = "notConnected"
            default: token = "CBError(\(code.rawValue))"
            }
            return "\(token) [\(code.rawValue)]: \(error.localizedDescription)"
        }
        return "[\(ns.domain):\(ns.code)] \(error.localizedDescription)"
    }
}

/// Pure helpers for WHOOP historical offload progress estimation, multi-batch continuation,
/// and non-blocking stall recovery cadence.
public enum WhoopOffloadProgressCalculator: Sendable {
    /// Computes real-time remaining flash pages directly from a `HISTORY_END` chunk's `trimCursor`
    /// along the hardware ring arc `[readPage -> writePage] mod capacity` reported by `GET_DATA_RANGE`.
    /// Returns `nil` safely if the firmware's `trimCursor` is sentinel (`0xFFFFFFFF`) or out of range.
    public static func estimateRemainingPagesFromTrim(
        trimCursor: UInt32,
        writePage: Int?,
        readPage: Int?,
        capacity: Int?,
        startBacklogPages: Int?
    ) -> Int? {
        guard trimCursor != 0xFFFF_FFFF,
              let u = readPage, let w = writePage, let t = capacity,
              let startP = startBacklogPages,
              t > 0, u >= 0, u < t, w >= 0, w < t, startP > 0 else {
            return nil
        }
        let trimPage = Int(trimCursor)
        guard trimPage >= 0, trimPage < t else { return nil }
        // Distance already walked forward along the modular ring from initial readPage `u` to `trimPage`
        let walked = trimPage >= u ? (trimPage - u) : (trimPage + (t - u))
        // Guard against bogus/unrelated cursor spaces: walked must stay within [0, startP + 256]
        guard walked >= 0, walked <= startP + 256 else { return nil }
        return max(0, startP - walked)
    }

    /// Computes strictly truthful offload progress in `[0.0, 0.99]` (`1.0` is reached ONLY on `HISTORY_COMPLETE`).
    ///
    /// Rules:
    /// 1. When hardware page backlog (`startBacklogPages` + `currentBacklogPages`) is known, progress is **strictly**
    ///    `drainedPages / startBacklogPages` — NEVER overridden by chunk timestamps and NEVER inflated by fake per-chunk creep!
    /// 2. Only when page counts are unavailable does it fall back to the real timestamp span (`[oldest/first -> newest]`).
    /// 3. Only when neither pages nor timestamps exist does it use a conservative asymptotic curve (capped at 90%).
    public static func computeProgress(
        oldestUnix: Int?,
        firstChunkUnix: Int? = nil,
        newestUnix: Int?,
        wallNowUnix: Int? = nil,
        currentChunkUnix: Int?,
        startBacklogPages: Int?,
        currentBacklogPages: Int?,
        chunksAckedInSession: Int,
        framesInSession: Int,
        previousProgress: Double?
    ) -> Double {
        let floorPrev = max(0.0, min(0.99, previousProgress ?? 0.0))

        // 1. Authoritative hardware ring-page ratio (100% real, immune to timestamp jumps & zero fake creep!)
        if let startP = startBacklogPages, startP > 0, let curP = currentBacklogPages, curP >= 0 {
            let drained = max(0, startP - curP)
            let pageRatio = min(0.99, max(0.0, Double(drained) / Double(startP)))
            return max(floorPrev, pageRatio)
        }

        // 2. Timestamp span fallback ONLY when hardware page counts are absent
        let effectiveStart: Int? = {
            if let o = oldestUnix, let f = firstChunkUnix { return min(o, f) }
            return oldestUnix ?? firstChunkUnix
        }()
        let effectiveEnd: Int? = {
            if let n = newestUnix, let w = wallNowUnix { return max(n, min(w, n + 600)) }
            return newestUnix ?? wallNowUnix
        }()

        if let startU = effectiveStart, let endU = effectiveEnd, let cur = currentChunkUnix,
           endU > startU + 300, cur >= startU, cur <= endU + 300 {
            let ratio = min(0.99, max(0.0, Double(cur - startU) / Double(endU - startU)))
            return max(floorPrev, ratio)
        }

        // 3. Conservative unknown-span fallback
        if chunksAckedInSession > 0 {
            let asymptotic = 0.02 + 0.85 * (1.0 - exp(-Double(chunksAckedInSession) / 60.0))
            return max(floorPrev, min(0.90, asymptotic))
        }
        if framesInSession > 0 {
            return max(floorPrev, min(0.03, Double(framesInSession) * 0.0002))
        }
        return floorPrev
    }

    /// Decide on `HISTORY_COMPLETE` whether it is worth querying a fresh `GET_DATA_RANGE`
    /// to see if substantial backlog still remains on the strap.
    /// Tiny tail batches (< 2 chunks) or stagnant trim cursors finish immediately at 100%.
    public static func shouldQueryMoreAfterComplete(
        receivedRecords: Bool,
        trimAdvanced: Bool,
        chunksInBatch: Int,
        batchIndex: Int,
        maxBatchesPerSession: Int = 1000,
        liveImuStreaming: Bool,
        isReady: Bool
    ) -> Bool {
        guard receivedRecords, trimAdvanced, !liveImuStreaming, isReady else { return false }
        guard batchIndex < maxBatchesPerSession else { return false }
        return chunksInBatch >= 2
    }

    /// Decide on `HISTORY_COMPLETE` whether we can immediately send the next `SEND_HISTORICAL_DATA`
    /// batch WITHOUT paying an intermediate `GET_DATA_RANGE` round-trip (~400–900 ms saved per batch).
    ///
    /// Safe invariants:
    /// - Only triggers when `shouldQueryMoreAfterComplete` is already true (records arrived & trim advanced).
    /// - Requires live hardware remaining pages > 64 (computed from `trimCursor` on the ring buffer).
    /// - Forces a full `GET_DATA_RANGE` hardware recalibration every `probeEveryNBatches` (default 5)
    ///   and whenever approaching the tail (`<= 64` pages) so progress never drifts and loops are impossible.
    public static func shouldFastContinueWithoutRangeProbe(
        receivedRecords: Bool,
        trimAdvanced: Bool,
        chunksInBatch: Int,
        batchIndex: Int,
        remainingPagesEstimate: Int?,
        probeEveryNBatches: Int = 5,
        maxBatchesPerSession: Int = 1000,
        liveImuStreaming: Bool,
        isReady: Bool
    ) -> Bool {
        guard shouldQueryMoreAfterComplete(
            receivedRecords: receivedRecords,
            trimAdvanced: trimAdvanced,
            chunksInBatch: chunksInBatch,
            batchIndex: batchIndex,
            maxBatchesPerSession: maxBatchesPerSession,
            liveImuStreaming: liveImuStreaming,
            isReady: isReady
        ) else {
            return false
        }
        guard let rem = remainingPagesEstimate, rem > 64 else { return false }
        let cadence = max(2, probeEveryNBatches)
        return (batchIndex % cadence) != (cadence - 1)
    }

    /// Optimal retry timeout for an unacknowledged `HISTORICAL_DATA_RESULT` (CMD 23):
    /// fast `.withoutResponse` ACKs retry after `1.0s` (auto-promoting to `.withResponse`),
    /// avoiding multi-second radio stalls if a single unconfirmed packet drops.
    public static func ackRetryDelaySeconds(usedFastNoResponse: Bool) -> TimeInterval {
        usedFastNoResponse ? 1.0 : 2.5
    }

    /// Estimates real-time historical offload speed (`pages/s`) and remaining duration (`seconds`)
    /// strictly from hardware ring-buffer pages drained so far. Returns `nil` until at least 2s
    /// and 8 pages have drained so the UI never flashes noisy estimates.
    public static func estimateThroughputAndEta(
        startBacklogPages: Int?,
        currentBacklogPages: Int?,
        elapsedSeconds: TimeInterval
    ) -> (pagesPerSecond: Double, estimatedSecondsRemaining: Int)? {
        guard let startP = startBacklogPages, startP > 0,
              let curP = currentBacklogPages, curP >= 0,
              elapsedSeconds >= 2.0 else {
            return nil
        }
        let drained = max(0, startP - curP)
        guard drained >= 8 else { return nil }
        let rate = min(5000.0, max(0.1, Double(drained) / elapsedSeconds))
        let etaSec = curP == 0 ? 0 : min(86_400, max(1, Int((Double(curP) / rate).rounded())))
        return (pagesPerSecond: rate, estimatedSecondsRemaining: etaSec)
    }

    /// Decide after a fresh post-`HISTORY_COMPLETE` `GET_DATA_RANGE` reply whether to start another batch.
    ///
    /// - `previousBatchBacklogPages` MUST be the hardware `GET_DATA_RANGE` page count captured BEFORE the batch
    ///   (never live-decremented by `trimCursor`, otherwise 2–10 new pages logged during the batch make `fresh >= prev`
    ///   falsely abort the entire multi-batch drain!).
    /// - When `trimAdvanced == true`, tolerates up to +32 newly recorded live pages during a short batch so active
    ///   drains never abort prematurely while still blocking stagnant-cursor spin loops.
    public static func shouldLaunchFollowUpBatch(
        freshBacklogPages: Int?,
        previousBatchBacklogPages: Int?,
        currentChunkUnix: Int?,
        newestUnix: Int?,
        trimAdvanced: Bool = false
    ) -> Bool {
        if let fresh = freshBacklogPages {
            guard fresh > 2 else { return false }
            if let prev = previousBatchBacklogPages {
                if fresh < prev {
                    return true
                }
                // Strap keeps recording ~1 page every ~5-6s during offload; if trim genuinely advanced and
                // remaining pages stayed within a small live-write margin (+32 pages), keep draining!
                return trimAdvanced && fresh <= prev + 32
            }
            return true
        }
        // Only if firmware omits page counters entirely AND cursor is still > 15 min behind newest
        if let cur = currentChunkUnix, let newest = newestUnix, newest > cur + 900 {
            return true
        }
        return false
    }

    public static func stallRetryBackoffSeconds(attempt: Int) -> TimeInterval {
        switch attempt {
        case ...0: return 6.0
        case 1:    return 12.0
        default:   return 24.0
        }
    }
}

/// Pure incremental sync gate ensuring WHOOP historical offload ONLY runs when genuinely new
/// data exists on the strap, and skips disk/CPU work on any already-stored chunk while still
/// sending `CMD 23` trim ACK so the strap permanently moves past old flash records.
public enum WhoopIncrementalSyncGate: Sendable {
    public static func shouldSkipOffload(
        trigger: BackfillTrigger,
        pagesBehind: Int?,
        newestUnix: Int?,
        lastSyncedChunkUnix: Int?,
        nowUnix: Int,
        minNewSecondsForAuto: Int = 300,
        minPagesForAuto: Int = 3,
        hasFreshDataRange: Bool = true
    ) -> Bool {
        if trigger == .manual {
            // Manual tap skips ONLY when a FRESH GET_DATA_RANGE reply from this request explicitly reported 0 pages.
            if hasFreshDataRange, let pages = pagesBehind, pages == 0 {
                return true
            }
            return false
        }
        if trigger == .autoContinue {
            if let pages = pagesBehind, pages <= 2 { return true }
            return false
        }
        // Automatic triggers (.connect, .foreground, .strap, .periodic)
        if let pages = pagesBehind, pages < minPagesForAuto {
            return true
        }
        if let newest = newestUnix, let lastSaved = lastSyncedChunkUnix, lastSaved > 0 {
            if newest <= lastSaved + minNewSecondsForAuto {
                return true
            }
        }
        // When firmware omits both pagesBehind and newestUnix, stay calm for 10 min after a recent sync
        if pagesBehind == nil && newestUnix == nil,
           let lastSaved = lastSyncedChunkUnix, lastSaved > 0,
           (nowUnix - lastSaved) < 600 {
            return true
        }
        return false
    }

    /// True if a `HISTORY_END` chunk is strictly older than already-persisted history AND its trim cursor
    /// is at or behind the last acknowledged trim cursor along the ring buffer `[read -> write] mod capacity`,
    /// meaning we can ACK immediately to advance strap flash without writing duplicate records to SQLite or CPU fusion.
    public static func isAlreadySavedChunk(
        unix: UInt32,
        trimCursor: UInt32,
        lastSyncedChunkUnix: Int?,
        lastSyncedTrimCursor: UInt32?,
        ringCapacity: Int? = nil
    ) -> Bool {
        guard unix > 0, trimCursor != 0xFFFF_FFFF,
              let lastUnix = lastSyncedChunkUnix, lastUnix > 0,
              let lastTrim = lastSyncedTrimCursor, lastTrim != 0xFFFF_FFFF else {
            return false
        }
        guard Int(unix) <= lastUnix - 120 else { return false }
        let cap = (ringCapacity ?? 0) > 0 ? ringCapacity! : 131_072
        let halfCap = cap / 2
        if Int(trimCursor) < cap && Int(lastTrim) < cap {
            let backwardDelta = (Int(lastTrim) - Int(trimCursor) + cap) % cap
            return backwardDelta < halfCap
        }
        // Linear fallback if firmware uses monotonic page counters outside ring capacity
        return trimCursor <= lastTrim && (lastTrim - trimCursor) < 65_536
    }
}
