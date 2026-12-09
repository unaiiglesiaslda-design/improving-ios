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
        newestUnix: Int?,
        currentChunkUnix: Int?,
        startBacklogPages: Int?,
        currentBacklogPages: Int?,
        chunksAckedInSession: Int,
        framesInSession: Int,
        previousProgress: Double?
    ) -> Double {
        let floorPrev = max(0.02, min(0.99, previousProgress ?? 0.02))
        var candidates: [Double] = [floorPrev]

        if let o = oldestUnix, let n = newestUnix, let cur = currentChunkUnix,
           n > o + 120, cur >= o - 3600, cur <= n + 3600 {
            let ratio = Double(cur - o) / Double(n - o)
            candidates.append(min(0.98, max(0.03, ratio)))
        }

        if let startP = startBacklogPages, startP > 0, let curP = currentBacklogPages, curP >= 0 {
            let drained = max(0, startP - curP)
            let ratio = Double(drained) / Double(startP)
            candidates.append(min(0.98, max(0.03, ratio)))
        }

        // Smooth intra-batch pulse so the progress bar moves visibly while chunks save
        if chunksAckedInSession > 0 {
            let asymptotic = 0.06 + 0.88 * (1.0 - exp(-Double(chunksAckedInSession) / 28.0))
            if oldestUnix == nil || newestUnix == nil || startBacklogPages == nil {
                candidates.append(min(0.95, asymptotic))
            } else {
                // Tiny intra-batch nudge capped at +0.02 so real page/time cursor remains dominant
                candidates.append(min(0.98, floorPrev + 0.004))
            }
        } else if framesInSession > 0 {
            let frameWarmup = min(0.05, 0.02 + Double(framesInSession) * 0.001)
            candidates.append(frameWarmup)
        }

        return min(0.99, max(0.02, candidates.max() ?? 0.02))
    }

    public static func shouldContinueBatch(
        receivedRecords: Bool,
        trimAdvanced: Bool,
        backlogPagesBehind: Int?,
        currentChunkUnix: Int?,
        newestUnix: Int?,
        chunksInBatch: Int,
        batchIndex: Int,
        maxBatchesPerSession: Int = 40,
        liveImuStreaming: Bool,
        isReady: Bool
    ) -> Bool {
        guard receivedRecords, trimAdvanced, !liveImuStreaming, isReady else { return false }
        guard batchIndex < maxBatchesPerSession else { return false }
        if let behind = backlogPagesBehind {
            return behind > 4
        }
        // Fallback when strap firmware omits W/U/T page counters in GET_DATA_RANGE
        if let cur = currentChunkUnix, let newest = newestUnix, newest > cur + 180 {
            return chunksInBatch >= 6
        }
        return false
    }

    public static func stallRetryBackoffSeconds(attempt: Int) -> TimeInterval {
        switch attempt {
        case ...0: return 8.0
        case 1:    return 16.0
        default:   return 30.0
        }
    }
}
