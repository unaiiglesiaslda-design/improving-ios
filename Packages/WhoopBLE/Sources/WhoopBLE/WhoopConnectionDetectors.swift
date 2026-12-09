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
        let floorPrev = max(0.02, min(0.99, previousProgress ?? 0.02))
        var candidates: [Double] = [floorPrev]
        var hasRealSpan = false

        // On real WHOOP 4.0 frames `DataRange.oldestUnix` is often nil, while the strap drains
        // strictly oldest-first — so the very first HISTORY_END chunk's unix anchors the real span!
        let effectiveStart: Int? = {
            if let o = oldestUnix, let f = firstChunkUnix { return min(o, f) }
            return oldestUnix ?? firstChunkUnix
        }()
        let effectiveEnd: Int? = {
            if let n = newestUnix, let w = wallNowUnix { return max(n, min(w, n + 600)) }
            return newestUnix ?? wallNowUnix
        }()

        if let startU = effectiveStart, let endU = effectiveEnd, let cur = currentChunkUnix,
           endU > startU + 120, cur >= startU - 3600, cur <= endU + 3600 {
            hasRealSpan = true
            let ratio = Double(cur - startU) / Double(endU - startU)
            candidates.append(min(0.99, max(0.03, ratio)))
        }

        if let startP = startBacklogPages, startP > 0, let curP = currentBacklogPages, curP >= 0 {
            hasRealSpan = true
            let drained = max(0, startP - curP)
            let ratio = Double(drained) / Double(startP)
            candidates.append(min(0.99, max(0.03, ratio)))
        }

        if !hasRealSpan {
            if chunksAckedInSession > 0 {
                // Smooth fallback ONLY when neither time span nor page backlog is known yet
                let asymptotic = 0.06 + 0.90 * (1.0 - exp(-Double(chunksAckedInSession) / 22.0))
                candidates.append(min(0.96, asymptotic))
            } else if framesInSession > 0 {
                candidates.append(min(0.05, 0.02 + Double(framesInSession) * 0.001))
            }
        } else if chunksAckedInSession > 0 {
            // Subtle intra-batch advance so the bar visibly moves between page-counter refreshes
            candidates.append(min(0.99, floorPrev + 0.003))
        }

        return min(0.99, max(0.02, candidates.max() ?? 0.02))
    }

    /// Decide on `HISTORY_COMPLETE` whether it is worth querying a fresh `GET_DATA_RANGE`
    /// to see if substantial backlog still remains on the strap.
    /// Small tail batches (< 6 chunks) or stagnant trim cursors finish immediately at 100%.
    public static func shouldQueryMoreAfterComplete(
        receivedRecords: Bool,
        trimAdvanced: Bool,
        chunksInBatch: Int,
        batchIndex: Int,
        maxBatchesPerSession: Int = 25,
        liveImuStreaming: Bool,
        isReady: Bool
    ) -> Bool {
        guard receivedRecords, trimAdvanced, !liveImuStreaming, isReady else { return false }
        guard batchIndex < maxBatchesPerSession else { return false }
        return chunksInBatch >= 6
    }

    /// Decide after a fresh post-`HISTORY_COMPLETE` `GET_DATA_RANGE` reply whether to start another batch.
    /// Requires real remaining pages (> 10) AND verified downward progress so we NEVER spin on stale counters.
    public static func shouldLaunchFollowUpBatch(
        freshBacklogPages: Int?,
        previousBatchBacklogPages: Int?,
        currentChunkUnix: Int?,
        newestUnix: Int?
    ) -> Bool {
        if let fresh = freshBacklogPages {
            guard fresh > 10 else { return false }
            if let prev = previousBatchBacklogPages, fresh >= prev {
                return false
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
