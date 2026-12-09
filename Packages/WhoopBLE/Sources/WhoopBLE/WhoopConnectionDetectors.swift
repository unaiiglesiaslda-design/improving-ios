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
