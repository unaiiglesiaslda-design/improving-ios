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
        if let loops { return min(max(loops, 1), 3) }
        switch self {
        case .pulseSoft, .zoneAlert: return 1
        case .doubleTap, .restReady: return 2
        case .velocityLossAlert, .longCue, .strongAlarm: return 3
        }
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
        case 0: return ("UNKNOWN", "Desconocida")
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

        // Real WHOOP 4.0 COMMAND_RESPONSE (type 36) carries `[origin_seq@7, result@8, rev@9, loc@10, conf@11, status@12]`
        // (`payload.count >= 6`). Retain 4-byte legacy synthetic fallback only when `payload.count == 4...5`.
        if !isWhoop5 && payload.count >= 6 {
            guard payload[1] == 1 else {
                return WhoopBodyLocationReading(
                    locationCode: nil,
                    locationRawLabel: "RESULT_\(payload[1])",
                    spanishLabel: "Sin ubicación (resultado \(payload[1]))",
                    confidenceRaw: nil,
                    statusRaw: Int(payload[1]),
                    rawReport: report,
                    payloadHex: payHex,
                    timestamp: timestamp
                )
            }
            let locCode = Int(payload[3])
            let conf = Int(payload[4])
            let status = Int(payload[5])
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

        // WHOOP 5/MG 50.42.1.0: `[origin_seq@11, result@12, rev=1@13, 0@14, 255@15, on_body@16]`.
        if isWhoop5 && payload.count >= 6 && payload[1] == 1 && payload[2] == 1 && payload[3] == 0 && payload[4] == 255 && payload[5] <= 1 {
            let onBody = Int(payload[5])
            return WhoopBodyLocationReading(
                locationCode: nil,
                locationRawLabel: onBody != 0 ? "ON_BODY" : "OFF_BODY",
                spanishLabel: onBody != 0 ? "Colocada en cuerpo (WHOOP 5/MG)" : "Fuera del cuerpo (WHOOP 5/MG)",
                confidenceRaw: nil,
                statusRaw: onBody,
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

/// Real-time WHOOP live HR gate: passes the strap's exact real hardware BPM directly
/// with ZERO artificial smoothing, ZERO jump-delay, and ZERO R-R override.
/// Rejects ONLY off-wrist (`skinContactLost == true`) or uninitialized/impossible sensor values (`< 28` or `> 235` bpm).
public struct WhoopLiveHrSanitizer: Sendable {
    public static let staleTimeoutSeconds: TimeInterval = 20.0

    private var lastAcceptedBpm: Int? = nil
    private var lastAcceptedAt: TimeInterval = 0

    public init() {}

    public mutating func reset() {
        lastAcceptedBpm = nil
        lastAcceptedAt = 0
    }

    /// Returns the exact real hardware BPM immediately, or `nil` when off-wrist or invalid (`< 28` / `> 235`).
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

        guard (28...235).contains(rawBpm) else {
            return nil
        }

        lastAcceptedBpm = rawBpm
        lastAcceptedAt = now
        return rawBpm
    }
}
