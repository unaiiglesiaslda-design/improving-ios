import Foundation
import WhoopProtocol

/// One timed motor burst for precision WHOOP 4.0 haptics (`RUN_HAPTICS_PATTERN` cmd 79
/// followed by `STOP_HAPTICS` cmd 122 after `onMs` milliseconds).
public struct WhoopHapticPulseStep: Equatable, Sendable {
    public let onMs: Int
    public let gapAfterMs: Int

    public init(onMs: Int, gapAfterMs: Int) {
        self.onMs = onMs
        self.gapAfterMs = gapAfterMs
    }
}

/// The 7 native preset haptic patterns exposed by WHOOP 4.0 (`RUN_HAPTICS_PATTERN`, cmd 79, `patternId 0...6`),
/// enhanced with precision `STOP_HAPTICS` (cmd 122) timed rhythms so alerts feel crisp and distinct instead of
/// running multi-second alarm loops, plus Maverick notification-buzz fallback on WHOOP 5.0 / MG.
public enum WhoopHapticPattern: UInt8, CaseIterable, Identifiable, Sendable {
    case pulseSoft = 0
    case doubleTap = 1
    case restReady = 2
    case velocityLossAlert = 3
    case zoneAlert = 4
    case longCue = 5
    case strongAlarm = 6

    public var id: UInt8 { rawValue }

    public var spanishName: String {
        switch self {
        case .pulseSoft: return "Pulso suave"
        case .doubleTap: return "Serie cerrada"
        case .restReady: return "Descanso listo"
        case .velocityLossAlert: return "Alerta VBT"
        case .zoneAlert: return "Colapso / Zona"
        case .longCue: return "Pulso medio"
        case .strongAlarm: return "Alarma fuerte"
        }
    }

    public var subtitle: String {
        switch self {
        case .pulseSoft: return "1 toque corto (180 ms)"
        case .doubleTap: return "Doble toque rápido (2×160 ms)"
        case .restReady: return "Doble toque medio (2×240 ms)"
        case .velocityLossAlert: return "Triple toque rápido (3×150 ms)"
        case .zoneAlert: return "1 pulso firme (420 ms)"
        case .longCue: return "1 pulso largo (650 ms)"
        case .strongAlarm: return "Alarma larga sin corte"
        }
    }

    public var defaultLoops: Int {
        switch self {
        case .pulseSoft, .doubleTap: return 1
        case .restReady, .velocityLossAlert, .zoneAlert, .longCue: return 2
        case .strongAlarm: return 3
        }
    }

    /// Single-loop official WHOOP 4.0 trigger payload (`patternId = 2`, `loops = 1`) used by precision
    /// timed sequences that cut off the motor cleanly via `STOP_HAPTICS` (cmd 122).
    public static let whoop4TimedTriggerPayload: [UInt8] = [0x02, 0x01, 0x00, 0x00, 0x00]

    /// Distinct short rhythmic pulse schedule for WHOOP 4.0 (cut cleanly with `STOP_HAPTICS` cmd 122).
    /// Returns `nil` only for `.strongAlarm`, which intentionally runs the full uncut alarm preset.
    public func whoop4TimedPulses(explicitLoops: Int? = nil) -> [WhoopHapticPulseStep]? {
        if self == .strongAlarm { return nil }
        let base: [WhoopHapticPulseStep]
        switch self {
        case .pulseSoft:
            base = [WhoopHapticPulseStep(onMs: 180, gapAfterMs: 0)]
        case .doubleTap:
            base = [
                WhoopHapticPulseStep(onMs: 160, gapAfterMs: 220),
                WhoopHapticPulseStep(onMs: 160, gapAfterMs: 0)
            ]
        case .restReady:
            base = [
                WhoopHapticPulseStep(onMs: 240, gapAfterMs: 260),
                WhoopHapticPulseStep(onMs: 240, gapAfterMs: 0)
            ]
        case .velocityLossAlert:
            base = [
                WhoopHapticPulseStep(onMs: 150, gapAfterMs: 180),
                WhoopHapticPulseStep(onMs: 150, gapAfterMs: 180),
                WhoopHapticPulseStep(onMs: 150, gapAfterMs: 0)
            ]
        case .zoneAlert:
            base = [WhoopHapticPulseStep(onMs: 420, gapAfterMs: 0)]
        case .longCue:
            base = [WhoopHapticPulseStep(onMs: 650, gapAfterMs: 0)]
        case .strongAlarm:
            return nil
        }

        // If caller explicitly requests a loop count on a single-pulse pattern (e.g. `.pulseSoft, loops: 2`),
        // expand cleanly into short discrete taps instead of a multi-second buzz!
        if let req = explicitLoops, base.count == 1 {
            let count = min(max(req, 1), 3)
            let on = base[0].onMs
            return (0..<count).map { idx in
                WhoopHapticPulseStep(onMs: on, gapAfterMs: idx < count - 1 ? 220 : 0)
            }
        }
        return base
    }

    /// Hardware-verified 5-byte WHOOP 4.0 `RUN_HAPTICS_PATTERN` (cmd 79) payload: `[patternId, numLoops, 0, 0, 0]`.
    public func whoop4Payload(loops: Int? = nil) -> [UInt8] {
        let clampedLoops = UInt8(min(max(loops ?? defaultLoops, 1), 5))
        return [rawValue, clampedLoops, 0x00, 0x00, 0x00]
    }

    /// Loop count mapped for WHOOP 5.0 / MG `MaverickHaptics.notificationBuzz(loops:)`.
    public func maverickLoops(loops: Int? = nil) -> Int {
        min(max(loops ?? defaultLoops, 1), 3)
    }
}

/// Decoded result of `GET_BODY_LOCATION_AND_STATUS` (cmd 84 / 0x54) combining `BodyLocationProbe.format(...)`
/// with structured WHOOP 4.0 fields (`revision`, `location`, `confidence`, `status`).
public struct WhoopBodyLocationReading: Equatable, Sendable {
    public let locationCode: Int?
    public let locationRawLabel: String
    public let spanishLabel: String
    public let confidenceRaw: Int?
    public let statusRaw: Int?
    public let rawReport: String
    public let payloadHex: String?
    public let timestamp: Date

    public init(
        locationCode: Int?,
        locationRawLabel: String,
        spanishLabel: String,
        confidenceRaw: Int?,
        statusRaw: Int?,
        rawReport: String,
        payloadHex: String?,
        timestamp: Date = Date()
    ) {
        self.locationCode = locationCode
        self.locationRawLabel = locationRawLabel
        self.spanishLabel = spanishLabel
        self.confidenceRaw = confidenceRaw
        self.statusRaw = statusRaw
        self.rawReport = rawReport
        self.payloadHex = payloadHex
        self.timestamp = timestamp
    }

    public static func spanishName(forRawLocation code: Int) -> (rawLabel: String, spanish: String) {
        switch code {
        case 1: return ("WRIST", "Muñeca")
        case 2: return ("BICEP", "Bíceps")
        case 3: return ("CALF", "Gemelo")
        case 4: return ("SIDE_TORSO", "Torso lateral")
        case 5: return ("GLUTE", "Glúteo")
        case 7: return ("ANKLE", "Tobillo")
        case 128: return ("NOT_CONCLUSIVE", "No concluyente")
        case 160: return ("UNKNOWN_GARMENT", "Prenda desconocida")
        default: return ("raw\(code)", "Ubicación #\(code)")
        }
    }

    public static func decode(
        frame: [UInt8],
        family: DeviceFamily,
        prevPayloadHex: String?,
        timestamp: Date = Date()
    ) -> WhoopBodyLocationReading {
        let isWhoop5 = (family == .whoop5)
        let cmdOff = isWhoop5 ? 10 : 6
        let (report, payHex) = BodyLocationProbe.format(
            frame: frame,
            cmdOff: cmdOff,
            isWhoop5: isWhoop5,
            prevPayloadHex: prevPayloadHex
        )

        let payStart = cmdOff + 1
        let payEnd = max(payStart, frame.count - 4)
        let payload = payEnd > payStart ? Array(frame[payStart..<payEnd]) : []

        if !isWhoop5 && payload.count >= 4 {
            let locCode = Int(payload[1])
            let conf = Int(payload[2])
            let status = Int(payload[3])
            let names = spanishName(forRawLocation: locCode)
            return WhoopBodyLocationReading(
                locationCode: locCode,
                locationRawLabel: names.rawLabel,
                spanishLabel: names.spanish,
                confidenceRaw: conf,
                statusRaw: status,
                rawReport: report,
                payloadHex: payHex,
                timestamp: timestamp
            )
        }

        if payload.isEmpty {
            return WhoopBodyLocationReading(
                locationCode: nil,
                locationRawLabel: "BARE_STUB",
                spanishLabel: "Sin payload en firmware",
                confidenceRaw: nil,
                statusRaw: nil,
                rawReport: report,
                payloadHex: payHex,
                timestamp: timestamp
            )
        }

        return WhoopBodyLocationReading(
            locationCode: nil,
            locationRawLabel: isWhoop5 ? "WHOOP5_RAW" : "PARTIAL",
            spanishLabel: isWhoop5 ? "Respuesta cruda (WHOOP 5/MG)" : "Payload parcial (\(payload.count) B)",
            confidenceRaw: nil,
            statusRaw: nil,
            rawReport: report,
            payloadHex: payHex,
            timestamp: timestamp
        )
    }
}

/// Real-time WHOOP live HR sanitizer eliminating three real-world wrist-optical failure modes:
/// 1. Off-wrist / zero / physiologically impossible readings (`< 28` or `> 235` bpm).
/// 2. Firmware cadence-lock / harmonic-lock divergence where scalar `heart_rate` reports a ~2x spike
///    (e.g. 155 bpm walking post-workout) while beat-to-beat R-R intervals clearly measure ~90 bpm (~665 ms).
/// 3. Single-packet / transient motion spikes (`>= 32 bpm` jump in `< 5 s`) until 3 consecutive beats confirm.
public struct WhoopLiveHrSanitizer: Sendable {
    public static let staleTimeoutSeconds: TimeInterval = 20.0

    private var lastAcceptedBpm: Int? = nil
    private var lastAcceptedAt: TimeInterval = 0
    private var recentRrBuffer: [(ts: TimeInterval, rrMs: Int)] = []
    private var pendingJumpSamples: [(ts: TimeInterval, bpm: Int)] = []

    public init() {}

    public mutating func reset() {
        lastAcceptedBpm = nil
        lastAcceptedAt = 0
        recentRrBuffer.removeAll(keepingCapacity: true)
        pendingJumpSamples.removeAll(keepingCapacity: true)
    }

    /// Returns the sanitized live HR (or `nil` when off-wrist / invalid / unconfirmed initial glitch).
    public mutating func ingest(
        rawBpm: Int,
        rrMs: [Int] = [],
        skinContactLost: Bool = false,
        now: TimeInterval
    ) -> Int? {
        if skinContactLost {
            reset()
            return nil
        }

        // Maintain rolling 4-second beat-to-beat R-R buffer for cadence-lock cross-verification
        recentRrBuffer.removeAll { now - $0.ts > 4.0 }
        for rr in rrMs where (300...2000).contains(rr) {
            recentRrBuffer.append((ts: now, rrMs: rr))
        }
        if recentRrBuffer.count > 12 {
            recentRrBuffer.removeFirst(recentRrBuffer.count - 12)
        }

        let rrDerivedBpm: Int? = {
            guard recentRrBuffer.count >= 2 else { return nil }
            let sorted = recentRrBuffer.map(\.rrMs).sorted()
            let med = Double(sorted[sorted.count / 2])
            guard med >= 280.0 && med <= 2100.0 else { return nil }
            let spread = Double(sorted.last! - sorted.first!) / med
            // Require tight beat-to-beat consistency (<= 22% spread) so ectopic noise never overrides real HR
            guard spread <= 0.22 else { return nil }
            let derived = Int((60_000.0 / med).rounded())
            return (28...235).contains(derived) ? derived : nil
        }()

        guard (28...235).contains(rawBpm) else {
            if let fallback = rrDerivedBpm {
                return acceptOrConfirm(candidate: fallback, now: now)
            }
            return lastAcceptedBpm.flatMap { (now - lastAcceptedAt) <= Self.staleTimeoutSeconds ? $0 : nil }
        }

        // Cross-check scalar HR against clean beat-to-beat R-R intervals:
        // catches 2x optical cadence-lock / lagged post-workout scalar HR (e.g. 155 bpm vs 665 ms = 90 bpm).
        let candidate: Int
        if let rrBpm = rrDerivedBpm, abs(rawBpm - rrBpm) >= 22 {
            candidate = rrBpm
        } else {
            candidate = rawBpm
        }

        return acceptOrConfirm(candidate: candidate, now: now)
    }

    private mutating func acceptOrConfirm(candidate: Int, now: TimeInterval) -> Int? {
        guard let prev = lastAcceptedBpm, (now - lastAcceptedAt) <= 8.0 else {
            lastAcceptedBpm = candidate
            lastAcceptedAt = now
            pendingJumpSamples.removeAll(keepingCapacity: true)
            return candidate
        }

        let delta = abs(candidate - prev)
        if delta < 32 {
            lastAcceptedBpm = candidate
            lastAcceptedAt = now
            pendingJumpSamples.removeAll(keepingCapacity: true)
            return candidate
        }

        // Abrupt >= 32 bpm jump within <= 8 s: require 3 consistent consecutive samples within 5 s before switching!
        pendingJumpSamples.removeAll { now - $0.ts > 5.0 }
        pendingJumpSamples.append((ts: now, bpm: candidate))
        if pendingJumpSamples.count >= 3 {
            let vals = pendingJumpSamples.map(\.bpm).sorted()
            if (vals.last! - vals.first!) <= 14 {
                let confirmed = vals[vals.count / 2]
                lastAcceptedBpm = confirmed
                lastAcceptedAt = now
                pendingJumpSamples.removeAll(keepingCapacity: true)
                return confirmed
            }
            if pendingJumpSamples.count > 4 {
                pendingJumpSamples.removeFirst(pendingJumpSamples.count - 3)
            }
        }
        return prev
    }
}
