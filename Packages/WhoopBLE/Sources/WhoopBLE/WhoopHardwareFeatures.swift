import Foundation
import WhoopProtocol

/// The 7 native preset haptic patterns exposed by WHOOP 4.0 (`RUN_HAPTICS_PATTERN`, cmd 79, `patternId 0...6`),
/// with automatic Maverick notification-buzz fallback on WHOOP 5.0 / MG.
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
        case .velocityLossAlert: return "Alerta VBT >20%"
        case .zoneAlert: return "Cambio de zona"
        case .longCue: return "Pulso largo"
        case .strongAlarm: return "Alarma fuerte"
        }
    }

    public var subtitle: String {
        switch self {
        case .pulseSoft: return "Patrón 0 · toque sutil"
        case .doubleTap: return "Patrón 1 · confirmación rápida"
        case .restReady: return "Patrón 2 · estándar WHOOP"
        case .velocityLossAlert: return "Patrón 3 · pérdida de velocidad"
        case .zoneAlert: return "Patrón 4 · aviso rítmico"
        case .longCue: return "Patrón 5 · cierre de bloque"
        case .strongAlarm: return "Patrón 6 · vibración intensa"
        }
    }

    public var defaultLoops: Int {
        switch self {
        case .pulseSoft, .doubleTap: return 1
        case .restReady, .velocityLossAlert, .zoneAlert, .longCue: return 2
        case .strongAlarm: return 3
        }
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
