import Foundation
import WhoopProtocol

/// Structured outcome of decoding a `GET_ALARM_TIME` (cmd 67) `COMMAND_RESPONSE` frame.
public enum WhoopAlarmReadbackOutcome: Equatable, Sendable {
    /// Strap confirmed a plausible Unix wake epoch is stored in firmware.
    case armed(epoch: UInt32)
    /// Strap explicitly returned epoch 0 (no alarm stored / slot cleared).
    case cleared
    /// Reply arrived with an unrecognised or truncated payload; carries lowercase hex for diagnostics.
    case unparsed(payloadHex: String)
}

/// Pure, CoreBluetooth-free decoder for WHOOP 4.0 and WHOOP 5.0 / MG `GET_ALARM_TIME` (cmd 67) readbacks.
///
/// Mirrors the field-validated response shapes:
/// - **WHOOP 4.0 fw 41.17.6.0 (11-byte GET reply)**: `[0x01][storedFlag][u32 LE epoch][00 00][04 00 20]`
///   (epoch sits at payload offset `2`, NOT offset `1` — reading offset `1` shifts by 256× into 2045!).
/// - **WHOOP 4.0 SET-mirror reply**: `[0x01][u32 LE epoch]...` (epoch at payload offset `1`).
/// - **WHOOP 5.0 / MG Rev-4 reply (21-byte)**: `[0x04][alarmId][u32 LE epoch][u16 subsec]...` (epoch at offset `2`).
/// - **Bare leading u32**: `[u32 LE epoch]...` (fallback when neither revision byte matches).
public enum WhoopAlarmReadback {

    public static let minPlausibleEpoch: UInt32 = 1_500_000_000 // 2017-07-14
    public static let maxPlausibleEpoch: UInt32 = 4_102_444_800 // 2100-01-01

    public static func isPlausibleEpoch(_ epoch: UInt32) -> Bool {
        (minPlausibleEpoch...maxPlausibleEpoch).contains(epoch)
    }

    /// Extracts the COMMAND_RESPONSE payload after `[type, seq, cmd, origin_seq, result]` and before trailing CRC-32.
    public static func commandResponsePayload(in frame: [UInt8], family: DeviceFamily) -> [UInt8]? {
        guard frame.count >= 13 else { return nil }
        let inner = (family == .whoop5) ? 8 : 4
        let start = inner + 5
        let end = frame.count - 4
        guard end > start else { return nil }
        return Array(frame[start..<end])
    }

    public static func decode(frame: [UInt8], family: DeviceFamily) -> WhoopAlarmReadbackOutcome {
        guard let payload = commandResponsePayload(in: frame, family: family), !payload.isEmpty else {
            return .unparsed(payloadHex: "")
        }
        return decodePayload(payload, family: family)
    }

    public static func decodePayload(_ payload: [UInt8], family: DeviceFamily) -> WhoopAlarmReadbackOutcome {
        func u32le(at i: Int) -> UInt32? {
            guard i >= 0, payload.count >= i + 4 else { return nil }
            return UInt32(payload[i])
                | (UInt32(payload[i + 1]) << 8)
                | (UInt32(payload[i + 2]) << 16)
                | (UInt32(payload[i + 3]) << 24)
        }

        // 1. WHOOP 5.0 / MG Revision 4 (`[0x04][alarmId][u32 LE epoch]@2...`)
        if family == .whoop5, payload.first == 0x04, let e = u32le(at: 2) {
            if isPlausibleEpoch(e) { return .armed(epoch: e) }
            if e == 0 { return .cleared }
            return .unparsed(payloadHex: payload.map { String(format: "%02x", $0) }.joined(separator: " "))
        }

        // 2. WHOOP 4.0 fw 41.17.6.0 11-byte GET reply (`[0x01][storedFlag][u32 LE epoch]@2...`)
        //    Must NEVER fall back to offset 1 on this exact shape (prevents 256x shift misdecode).
        if payload.count == 11, payload.first == 0x01 {
            if let e = u32le(at: 2) {
                if isPlausibleEpoch(e) { return .armed(epoch: e) }
                if e == 0 { return .cleared }
            }
            return .unparsed(payloadHex: payload.map { String(format: "%02x", $0) }.joined(separator: " "))
        }

        // 3. WHOOP 4.0 SET-mirror shape (`[0x01][u32 LE epoch]@1...`)
        if payload.first == 0x01, let e = u32le(at: 1) {
            if isPlausibleEpoch(e) { return .armed(epoch: e) }
            if e == 0 { return .cleared }
        }

        // 4. Bare leading u32 LE epoch
        if let e = u32le(at: 0) {
            if isPlausibleEpoch(e) { return .armed(epoch: e) }
            if e == 0 { return .cleared }
        }

        return .unparsed(payloadHex: payload.map { String(format: "%02x", $0) }.joined(separator: " "))
    }

    public static func matchesTarget(
        readbackEpoch: UInt32,
        targetEpoch: Int?,
        toleranceSeconds: Int = 90
    ) -> Bool {
        guard let targetEpoch else { return true }
        return abs(Int(readbackEpoch) - targetEpoch) <= toleranceSeconds
    }

    public static func formatLocalTime(epoch: UInt32, locale: Locale = Locale(identifier: "es_ES")) -> String {
        let fmt = DateFormatter()
        fmt.locale = locale
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: Date(timeIntervalSince1970: TimeInterval(epoch)))
    }
}
