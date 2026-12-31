import Foundation
import AppleWatchReader

// Clean-room Swift implementation of the Amazfit Helio Strap (A2445) Zepp OS v2 chunked transport,
// services codecs, GDSP historical sync codec, binary parsers, and daily aggregator.
// Based on the MIT / Apache-2.0 protocol specs (sayed0am/unstrap + ciaran-png/ha-amazfit-helio-ble).

// MARK: - Little-Endian Byte Helpers (Bounds-Checked)

enum HelioByteCodec {
    @inline(__always)
    static func readU16LE(_ b: [UInt8], at i: Int) -> UInt16 {
        guard i >= 0, i + 1 < b.count else { return 0 }
        return UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    @inline(__always)
    static func readS16LE(_ b: [UInt8], at i: Int) -> Int16 {
        Int16(bitPattern: readU16LE(b, at: i))
    }

    @inline(__always)
    static func readU32LE(_ b: [UInt8], at i: Int) -> UInt32 {
        guard i >= 0, i + 3 < b.count else { return 0 }
        return UInt32(b[i])
            | (UInt32(b[i + 1]) << 8)
            | (UInt32(b[i + 2]) << 16)
            | (UInt32(b[i + 3]) << 24)
    }

    @inline(__always)
    static func readS8(_ b: [UInt8], at i: Int) -> Int8 {
        guard i >= 0, i < b.count else { return 0 }
        return Int8(bitPattern: b[i])
    }

    @inline(__always)
    static func u16LE(_ v: UInt16) -> [UInt8] {
        [UInt8(truncatingIfNeeded: v), UInt8(truncatingIfNeeded: v >> 8)]
    }

    @inline(__always)
    static func u32LE(_ v: UInt32) -> [UInt8] {
        [
            UInt8(truncatingIfNeeded: v),
            UInt8(truncatingIfNeeded: v >> 8),
            UInt8(truncatingIfNeeded: v >> 16),
            UInt8(truncatingIfNeeded: v >> 24)
        ]
    }
}

// MARK: - Channel Endpoints & Chunk Framing (0016 / 0017)

enum HelioEndpoint {
    static let services: UInt16 = 0x0000
    static let settings: UInt16 = 0x000A
    static let alarms: UInt16 = 0x000F
    static let connect: UInt16 = 0x0015
    static let realtimeActivity: UInt16 = 0x0016
    static let userInfo: UInt16 = 0x0017
    static let motorVibrate: UInt16 = 0x0018
    static let sportSession: UInt16 = 0x0019
    static let findDevice: UInt16 = 0x001A
    static let openApp: UInt16 = 0x001D
    static let pai: UInt16 = 0x0022
    static let deviceFeatures: UInt16 = 0x0028
    static let battery: UInt16 = 0x0029
    static let sleepModule: UInt16 = 0x0032
    static let time: UInt16 = 0x0047
    static let heartRate: UInt16 = 0x0048
    static let readiness: UInt16 = 0x0049
    static let history: UInt16 = 0x004B
    static let auth: UInt16 = 0x0082
}

enum HelioChunkFlags {
    static let first: UInt8 = 0x01
    static let last: UInt8 = 0x02
    static let needsAck: UInt8 = 0x04
    static let encrypted: UInt8 = 0x08
}

enum HelioPacketType {
    static let data: UInt8 = 0x03
    static let ack: UInt8 = 0x04
}

enum HelioAckStatus {
    static let success: UInt8 = 1
    static let sessionMismatch: UInt8 = 2
    static let packetLost: UInt8 = 3
    static let badFormat: UInt8 = 4
    static let unknownEndpoint: UInt8 = 5
    static let cannotDecrypt: UInt8 = 12
}

struct HelioDeviceAck: Equatable, Sendable {
    let sessionId: UInt8
    let status: UInt8
    let chunkIndex: UInt8
}

struct HelioChannelMessage: Equatable, Sendable {
    let endpoint: UInt16
    let sessionId: UInt8
    let payload: [UInt8]
    let encrypted: Bool
}

enum HelioChunkCodec {
    static let firstHeaderBytes = 11
    static let nextHeaderBytes = 5
    static let replyFrequency = 16

    static func buildChunks(
        endpoint: UInt16,
        sessionId: UInt8,
        data: [UInt8],
        plainLength: Int,
        encrypted: Bool,
        payloadMtu: Int,
        wantReply: Bool = true
    ) -> [[UInt8]] {
        let mtu = max(payloadMtu, firstHeaderBytes + 1)
        var chunks: [[UInt8]] = []
        var offset = 0
        var index = 0
        repeat {
            let isFirst = (index == 0)
            let room = mtu - (isFirst ? firstHeaderBytes : nextHeaderBytes)
            let n = min(room, data.count - offset)
            let isLast = (offset + n >= data.count)
            var flags: UInt8 = 0
            if isFirst { flags |= HelioChunkFlags.first }
            if isLast { flags |= HelioChunkFlags.last }
            if encrypted { flags |= HelioChunkFlags.encrypted }
            if (isLast && wantReply) || ((index + 1) % replyFrequency == 0) {
                flags |= HelioChunkFlags.needsAck
            }
            var pkt: [UInt8] = [
                HelioPacketType.data,
                flags,
                0x00,
                sessionId,
                UInt8(truncatingIfNeeded: index)
            ]
            if isFirst {
                pkt.append(contentsOf: HelioByteCodec.u32LE(UInt32(max(plainLength, 0))))
                pkt.append(contentsOf: HelioByteCodec.u16LE(endpoint))
            }
            if n > 0 {
                pkt.append(contentsOf: data[offset..<(offset + n)])
            }
            chunks.append(pkt)
            offset += n
            index = (index + 1) & 0xFF
        } while offset < data.count
        return chunks
    }

    static func buildAck(sessionId: UInt8, status: UInt8, chunkIndex: UInt8) -> [UInt8] {
        [HelioPacketType.ack, 0x00, sessionId, status, chunkIndex]
    }

    static func parseDeviceAck(_ packet: [UInt8]) -> HelioDeviceAck? {
        guard packet.count >= 4, packet[0] == HelioPacketType.ack else { return nil }
        if packet.count == 4 {
            return HelioDeviceAck(sessionId: packet[1], status: packet[2], chunkIndex: packet[3])
        }
        guard packet[1] == 0 else { return nil }
        return HelioDeviceAck(sessionId: packet[2], status: packet[3], chunkIndex: packet[4])
    }
}

final class HelioChunkReassembler {
    private let isKnownEndpoint: (UInt16) -> Bool
    private let decryptFn: (UInt8, [UInt8], Int) throws -> [UInt8]
    private let onMessage: (HelioChannelMessage) -> Void
    var onDecryptFailure: ((Error) -> Void)?

    private var activeSessionId: Int = -1
    private var activeEndpoint: UInt16 = 0
    private var totalLength: Int = 0
    private var encrypted: Bool = false
    private var lastIndex: UInt8 = 0
    private var buffer: [UInt8] = []

    init(
        isKnownEndpoint: @escaping (UInt16) -> Bool,
        decrypt: @escaping (UInt8, [UInt8], Int) throws -> [UInt8],
        onMessage: @escaping (HelioChannelMessage) -> Void
    ) {
        self.isKnownEndpoint = isKnownEndpoint
        self.decryptFn = decrypt
        self.onMessage = onMessage
    }

    func reset() {
        activeSessionId = -1
        buffer.removeAll(keepingCapacity: true)
    }

    func accept(_ packet: [UInt8]) -> [UInt8]? {
        guard packet.count >= HelioChunkCodec.nextHeaderBytes,
              packet[0] == HelioPacketType.data,
              packet[2] == 0 else {
            return nil
        }
        let flags = packet[1]
        let session = packet[3]
        let index = packet[4]
        let needsAck = (flags & HelioChunkFlags.needsAck) != 0

        func ack(_ status: UInt8) -> [UInt8]? {
            (needsAck || status != HelioAckStatus.success)
                ? HelioChunkCodec.buildAck(sessionId: session, status: status, chunkIndex: index)
                : nil
        }

        let bodyStart: Int
        if (flags & HelioChunkFlags.first) != 0 {
            guard packet.count >= HelioChunkCodec.firstHeaderBytes else {
                return ack(HelioAckStatus.badFormat)
            }
            activeSessionId = Int(session)
            let len32 = HelioByteCodec.readU32LE(packet, at: 5)
            guard len32 <= 4 * 1024 * 1024 else {
                reset()
                return ack(HelioAckStatus.badFormat)
            }
            totalLength = Int(len32)
            activeEndpoint = HelioByteCodec.readU16LE(packet, at: 9)
            encrypted = (flags & HelioChunkFlags.encrypted) != 0
            lastIndex = index
            buffer.removeAll(keepingCapacity: true)
            if !isKnownEndpoint(activeEndpoint) {
                reset()
                return HelioChunkCodec.buildAck(sessionId: session, status: HelioAckStatus.unknownEndpoint, chunkIndex: index)
            }
            bodyStart = HelioChunkCodec.firstHeaderBytes
        } else {
            if activeSessionId == -1 { return nil }
            if Int(session) != activeSessionId {
                reset()
                return ack(HelioAckStatus.sessionMismatch)
            }
            let expectedIdx = UInt8(truncatingIfNeeded: Int(lastIndex) + 1)
            if index != expectedIdx {
                reset()
                return ack(HelioAckStatus.packetLost)
            }
            lastIndex = index
            if (flags & HelioChunkFlags.encrypted) != 0 { encrypted = true }
            bodyStart = HelioChunkCodec.nextHeaderBytes
        }

        if bodyStart < packet.count {
            buffer.append(contentsOf: packet[bodyStart...])
        }

        let expectedLen = encrypted ? HelioChannelCipher.encryptedSize(plainLength: totalLength) : totalLength
        if buffer.count > expectedLen {
            reset()
            return ack(HelioAckStatus.badFormat)
        }

        if (flags & HelioChunkFlags.last) != 0 {
            guard buffer.count == expectedLen else {
                reset()
                return ack(HelioAckStatus.badFormat)
            }
            let raw = buffer
            let ep = activeEndpoint
            let sid = session
            let wasEnc = encrypted
            let plainLen = totalLength
            reset()

            let payload: [UInt8]
            if wasEnc {
                do {
                    payload = try decryptFn(sid, raw, plainLen)
                } catch {
                    onDecryptFailure?(error)
                    return ack(HelioAckStatus.cannotDecrypt)
                }
            } else {
                payload = raw
            }

            let reply = ack(HelioAckStatus.success)
            onMessage(HelioChannelMessage(endpoint: ep, sessionId: sid, payload: payload, encrypted: wasEnc))
            return reply
        }

        return ack(HelioAckStatus.success)
    }
}

// MARK: - Core Services Codecs (Version, Services, MTU, Time, Battery, Live HR, Steps, Vibrate)

struct HelioChannelVersion: Equatable, Sendable {
    let version: UInt8
    let encryptEnable: Bool?
    static let request: [UInt8] = [0x01]

    static func parse(_ reply: [UInt8]) -> HelioChannelVersion? {
        guard reply.count >= 2, reply[0] == 0x02 else { return nil }
        return HelioChannelVersion(version: reply[1], encryptEnable: reply.count >= 3 ? (reply[2] != 0) : nil)
    }
}

struct HelioServiceList: Equatable, Sendable {
    var endpoints: [UInt16: Bool]
    static let request: [UInt8] = [0x03]
    static let changedOp: UInt8 = 0x05

    func has(_ ep: UInt16) -> Bool { endpoints[ep] != nil }
    func requiresEncryption(_ ep: UInt16) -> Bool { endpoints[ep] == true }

    static func parse(_ reply: [UInt8]) -> HelioServiceList? {
        guard reply.count >= 3, reply[0] == 0x04 else { return nil }
        let count = Int(HelioByteCodec.readU16LE(reply, at: 1))
        guard reply.count == 3 + count * 3 else { return nil }
        var map: [UInt16: Bool] = [:]
        map.reserveCapacity(count)
        var pos = 3
        for _ in 0..<count {
            let ep = HelioByteCodec.readU16LE(reply, at: pos)
            let reqEnc = reply[pos + 2] != 0
            map[ep] = reqEnc
            pos += 3
        }
        return HelioServiceList(endpoints: map)
    }

    func applyingChange(_ push: [UInt8]) -> HelioServiceList? {
        guard push.count >= 4, push[0] == Self.changedOp else { return nil }
        let ep = HelioByteCodec.readU16LE(push, at: 2)
        var next = endpoints
        switch push[1] {
        case 1:
            next[ep] = (push.count > 4 && push[4] != 0)
            return HelioServiceList(endpoints: next)
        case 2:
            next.removeValue(forKey: ep)
            return HelioServiceList(endpoints: next)
        default:
            return nil
        }
    }
}

enum HelioConnectCodec {
    static let mtuQuery: [UInt8] = [0x01]
    static let ping: [UInt8] = [0x03]
    static let pong: [UInt8] = [0x04]

    static func parseMtuReply(_ payload: [UInt8]) -> Int? {
        guard payload.count >= 3, payload[0] == 0x02 else { return nil }
        let n = Int(HelioByteCodec.readU16LE(payload, at: 1))
        guard (20...244).contains(n) else { return nil }
        return n
    }
}

struct HelioBatteryReading: Equatable, Sendable {
    let level: Int
    let charging: Bool?

    static let versionRequest: [UInt8] = [0x01]
    static let getRequest: [UInt8] = [0x03]

    static func parseChannel(_ payload: [UInt8]) -> HelioBatteryReading? {
        guard payload.count >= 3, (payload[0] == 0x04 || payload[0] == 0x05) else { return nil }
        let flags = payload[1]
        let level = Int(payload[2])
        guard (0...100).contains(level) else { return nil }
        let charging: Bool? = ((flags & 0x01) != 0 && payload.count > 3) ? ((1...2).contains(payload[3])) : nil
        return HelioBatteryReading(level: level, charging: charging)
    }
}

enum HelioTimeSyncCodec {
    static let versionRequest: [UInt8] = [0x01]

    static func parseVersion(_ reply: [UInt8]) -> Int? {
        guard reply.count >= 2, reply[0] == 0x02 else { return nil }
        return Int(reply[1])
    }

    static func setRequest(date: Date = Date(), timeZone: TimeZone = .current) -> [UInt8] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday, .nanosecond], from: date)
        let year = UInt16(clamping: c.year ?? 2026)
        let month = UInt8(clamping: c.month ?? 1)
        let day = UInt8(clamping: c.day ?? 1)
        let hour = UInt8(clamping: c.hour ?? 0)
        let minute = UInt8(clamping: c.minute ?? 0)
        let second = UInt8(clamping: c.second ?? 0)
        // Zepp OS 0x0047 convention: 0 = Sunday ... 6 = Saturday (`Calendar.weekday` is 1 = Sunday ... 7 = Saturday).
        let wk = c.weekday ?? 1
        let dow = UInt8((wk - 1 + 7) % 7)
        let frac = UInt8(min(max((c.nanosecond ?? 0) / 1_000_000 / 4, 0), 249))
        let dst: UInt8 = timeZone.isDaylightSavingTime(for: date) ? 0x08 : 0x00
        let tzQuarters = Int8(clamping: timeZone.secondsFromGMT(for: date) / 900)
        var out: [UInt8] = [0x05]
        out.append(contentsOf: HelioByteCodec.u16LE(year))
        out.append(contentsOf: [month, day, hour, minute, second, dow, frac, dst, UInt8(bitPattern: tzQuarters)])
        return out
    }

    /// `07 u32 transition, i16 deltaSeconds`: next DST transition hint for time-module version >= 2.
    static func nextDstRequest(date: Date = Date(), timeZone: TimeZone = .current) -> [UInt8] {
        var transitionEpoch: UInt32 = 0
        var deltaSec: Int16 = 0
        if let nextDate = timeZone.nextDaylightSavingTimeTransition(after: date) {
            let before = timeZone.secondsFromGMT(for: nextDate.addingTimeInterval(-60))
            let after = timeZone.secondsFromGMT(for: nextDate.addingTimeInterval(60))
            let delta = after - before
            if delta != 0 {
                let rawEpoch = Int64(nextDate.timeIntervalSince1970) + (delta < 0 ? Int64(delta) : 0)
                if rawEpoch > 0 {
                    transitionEpoch = UInt32(clamping: rawEpoch)
                    deltaSec = Int16(clamping: delta)
                }
            }
        }
        var out: [UInt8] = [0x07]
        out.append(contentsOf: HelioByteCodec.u32LE(transitionEpoch))
        out.append(contentsOf: HelioByteCodec.u16LE(UInt16(bitPattern: deltaSec)))
        return out
    }
}

enum HelioUserProfileCodec {
    /// Channel 0x0017 UserInfo SET request (`01 mask:u32le` + fields in bit order:
    /// bit 0 birthday [year:u16, month:u8, day:u8], bit 1 gender [0=male, 1=female, 2=other],
    /// bit 2 heightCm [u16], bit 3 weight [kg*200 u16], bit 5 wearLocation [bits0-6 place, bit7 side]).
    /// Returns `nil` when nothing is set.
    static func channelPayload(
        birthYear: Int?,
        birthMonth: Int = 1,
        birthDay: Int = 1,
        genderCode: UInt8?,
        heightCm: Int?,
        weightKg: Double?,
        wearLocationByte: UInt8? = nil
    ) -> [UInt8]? {
        var mask: UInt32 = 0
        var fields: [UInt8] = []
        if let y = birthYear, (1920...2025).contains(y) {
            mask |= 0x01
            fields.append(contentsOf: HelioByteCodec.u16LE(UInt16(y)))
            fields.append(UInt8(min(max(birthMonth, 1), 12)))
            fields.append(UInt8(min(max(birthDay, 1), 31)))
        }
        if let g = genderCode {
            mask |= 0x02
            fields.append(g)
        }
        if let h = heightCm, (100...240).contains(h) {
            mask |= 0x04
            fields.append(contentsOf: HelioByteCodec.u16LE(UInt16(h)))
        }
        if let w = weightKg, (25.0...250.0).contains(w) {
            mask |= 0x08
            let units = UInt16(clamping: Int((w * 200.0).rounded()))
            fields.append(contentsOf: HelioByteCodec.u16LE(units))
        }
        if let wear = wearLocationByte {
            mask |= 0x20
            fields.append(wear)
        }
        guard mask != 0 else { return nil }
        return [0x01] + HelioByteCodec.u32LE(mask) + fields
    }
}

/// Unsolicited sleep-state push on endpoint `0x001D`: `06 01` (fell asleep) / `06 00` (woke up).
enum HelioSleepStatePushCodec {
    static let pushOp: UInt8 = 0x06

    static func parse(_ payload: [UInt8]) -> Bool? {
        guard payload.count >= 2, payload[0] == pushOp else { return nil }
        if payload[1] == 1 { return true }
        if payload[1] == 0 { return false }
        return nil
    }
}

/// Unsolicited strap health alert pushed on endpoint `0x001D`: `0D type:u8 ts:u32 value:u32`.
struct HelioHealthAlert: Equatable, Sendable {
    enum AlertType: UInt8, Equatable, Sendable {
        case highHeartRate = 1
        case lowHeartRate = 2
        case highStress = 3
        case lowSpo2 = 4
        case irregularRhythm = 5

        var spanishLabel: String {
            switch self {
            case .highHeartRate: return "FC alta"
            case .lowHeartRate: return "FC baja"
            case .highStress: return "Estrés alto"
            case .lowSpo2: return "SpO₂ bajo"
            case .irregularRhythm: return "Ritmo irregular"
            }
        }
    }

    let type: AlertType
    let timestamp: Int64
    let value: Int

    static let pushOp: UInt8 = 0x0D

    static func parse(_ payload: [UInt8]) -> HelioHealthAlert? {
        guard payload.count >= 10, payload[0] == pushOp,
              let t = AlertType(rawValue: payload[1]) else { return nil }
        let ts = Int64(HelioByteCodec.readU32LE(payload, at: 2))
        let val = Int(HelioByteCodec.readU32LE(payload, at: 6))
        return HelioHealthAlert(type: t, timestamp: ts, value: val)
    }
}

enum HelioMotorVibrateCodec {
    static let sceneAppNotify: UInt8 = 0

    /// Plays an immediate custom vibration pattern `[onMs, offMs, ...]` on endpoint `0x0018`.
    static func play(patternMs: [UInt16], scene: UInt8 = sceneAppNotify) -> [UInt8] {
        var padded = patternMs.isEmpty ? [UInt16(250), UInt16(150)] : patternMs
        if padded.count % 2 == 1 { padded.append(0) }
        var out: [UInt8] = [0x03, scene, 0x01, 0x01, UInt8(min(padded.count / 2, 255))]
        for ms in padded {
            out.append(contentsOf: HelioByteCodec.u16LE(ms))
        }
        return out
    }
}

enum HelioFindDeviceCodec {
    static let versionInit: [UInt8] = [0x01]
    static let buzz: [UInt8] = [0x03]
    static let stop: [UInt8] = [0x06]
}

enum HelioChannelLiveHrCodec {
    static let openAppStart: [UInt8] = [0x04, 0x01]
    static let openAppClose: [UInt8] = [0x04, 0x00]
    static let openAppKeepAlive: [UInt8] = [0x04, 0x02]
    static let subscribeHr: [UInt8] = [0x03, 0x01]
    static let unsubscribeHr: [UInt8] = [0x03, 0x00]

    static func parsePush(_ payload: [UInt8]) -> Int? {
        guard payload.count >= 3, payload[0] == 0x05 else { return nil }
        let bpm = Int(HelioByteCodec.readU16LE(payload, at: 1))
        return (28...245).contains(bpm) ? bpm : nil
    }
}

struct HelioStepTotals: Equatable, Sendable {
    let steps: Int
    let distanceMeters: Int?
    let calories: Int?

    /// Rejects post-OTA firmware glitches where steps explode while distance stays near zero (stride < 0.25 m).
    var isPlausible: Bool {
        guard let d = distanceMeters, steps > 200 else { return true }
        return Double(d) >= Double(steps) * 0.25
    }

    static let queryRequest: [UInt8] = [0x03]
    static let notifyOnRequest: [UInt8] = [0x05, 0x01]

    static func parseMessage(_ payload: [UInt8]) -> HelioStepTotals? {
        guard !payload.isEmpty else { return nil }
        let offset: Int
        switch payload[0] {
        case 0x04:
            guard payload.count > 2, payload[1] == 0x01 else { return nil }
            offset = 2
        case 0x07:
            offset = 1
        default:
            return nil
        }
        guard payload.count - offset >= 5 else { return nil }
        let flags = payload[offset]
        let steps = Int(HelioByteCodec.readU32LE(payload, at: offset + 1))
        var pos = offset + 5
        if (flags & 0x01) != 0 {
            guard payload.count - pos >= 4 else { return HelioStepTotals(steps: steps, distanceMeters: nil, calories: nil) }
            pos += 4
        }
        if (flags & 0x02) != 0 {
            guard payload.count - pos >= 4 else { return HelioStepTotals(steps: steps, distanceMeters: nil, calories: nil) }
            pos += 4
        }
        var dist: Int? = nil
        var kcal: Int? = nil
        if (flags & 0x04) != 0, payload.count - pos >= 4 {
            dist = Int(HelioByteCodec.readU32LE(payload, at: pos))
            pos += 4
        }
        if (flags & 0x08) != 0, payload.count - pos >= 4 {
            kcal = Int(HelioByteCodec.readU32LE(payload, at: pos))
        }
        return HelioStepTotals(steps: steps, distanceMeters: dist, calories: kcal)
    }
}

// MARK: - GDSP Historical Sync Codec (Endpoint 0x004B + HUAMI 0005)

enum HelioHistoryType: UInt8, CaseIterable, Sendable {
    case activity = 1
    case sportSummary = 5
    case sportDetail = 6
    case pai = 13
    case stressSingle = 18
    case stressAllDay = 19
    case spo2Single = 37
    case spo2Sleep = 38
    case skinTemperature = 46
    case sleepBreathRate = 56
    case restingHr = 58
    case sportEffect = 59
    case dailyMaxHr = 61
    case recoveryHr = 70
    case sleepResult = 72
    case hrvRmssd = 73
    case osaResult = 74
    case secHr = 76
    case hrvSdnn = 78
    case restHrRealtime = 86
    case secHrV2 = 87
    case todayActivityExtended = 88

    /// Priority order for Improving's direct Helio history sync (fast vitals, HRV, Stress & SportEffect BEFORE heavy activity/1 Hz HR;
    /// note `sportSummary (5)` + `sportDetail (6)` run in their own paired workout loop!).
    static let syncPlanOrder: [HelioHistoryType] = [
        .sleepResult,
        .hrvRmssd,
        .hrvSdnn,
        .restHrRealtime,
        .restingHr,
        .spo2Sleep,
        .spo2Single,
        .sleepBreathRate,
        .skinTemperature,
        .stressAllDay,
        .stressSingle,
        .sportEffect,
        .recoveryHr,
        .dailyMaxHr,
        .pai,
        .osaResult,
        .todayActivityExtended,
        .activity,
        .secHrV2,
        .secHr
    ]

    /// Optional Group-2 runtime feature bit from `0x0028` DeviceFeatures gating this history type.
    var featureGroup2Bit: Int? {
        switch self {
        case .sleepResult: return HelioDeviceFeatures.g2SleepResult
        case .hrvRmssd: return HelioDeviceFeatures.g2Hrv
        case .dailyMaxHr: return HelioDeviceFeatures.g2DailyMaxHr
        case .recoveryHr: return HelioDeviceFeatures.g2RecoveryHr
        case .osaResult: return HelioDeviceFeatures.g2Osa
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .activity: return "Actividad/FC 1m"
        case .sportSummary: return "Resumen entreno"
        case .sportDetail: return "Detalle entreno 1 Hz"
        case .pai: return "PAI / Esfuerzo"
        case .stressSingle: return "Estrés puntual"
        case .stressAllDay: return "Estrés"
        case .spo2Single: return "SpO₂ puntual"
        case .spo2Sleep: return "SpO₂ sueño"
        case .skinTemperature: return "Temp. piel"
        case .sleepBreathRate: return "Frec. respiratoria"
        case .restingHr: return "FCR diaria"
        case .sportEffect: return "Efecto entreno (EPOC/VO₂)"
        case .dailyMaxHr: return "FC máx. diaria"
        case .recoveryHr: return "FC recuperación"
        case .sleepResult: return "Fases de sueño"
        case .hrvRmssd: return "VFC RMSSD"
        case .osaResult: return "Respiración / ODI"
        case .secHr: return "FC 1 Hz"
        case .hrvSdnn: return "VFC SDNN"
        case .restHrRealtime: return "FCR tiempo real"
        case .secHrV2: return "FC 1 Hz (v2)"
        case .todayActivityExtended: return "Actividad extendida"
        }
    }
}

struct HelioGdspTime: Equatable, Sendable {
    let year: UInt16
    let month: UInt8
    let day: UInt8
    let hour: UInt8
    let minute: UInt8
    let second: UInt8
    let tzQuarters: Int8

    static let wireSize = 8

    var wireBytes: [UInt8] {
        HelioByteCodec.u16LE(year) + [month, day, hour, minute, second, UInt8(bitPattern: tzQuarters)]
    }

    func toEpochSecond() -> Int64? {
        guard (2018...2100).contains(year),
              (1...12).contains(month),
              (1...31).contains(day),
              hour <= 23, minute <= 59, second <= 59 else {
            return nil
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var comps = DateComponents()
        comps.year = Int(year)
        comps.month = Int(month)
        comps.day = Int(day)
        comps.hour = Int(hour)
        comps.minute = Int(minute)
        comps.second = Int(second)
        guard let utcDate = cal.date(from: comps) else { return nil }
        return Int64(utcDate.timeIntervalSince1970) - Int64(tzQuarters) * 900
    }

    static func of(epochSecond: Int64, timeZone: TimeZone = .current) -> HelioGdspTime {
        let dt = Date(timeIntervalSince1970: TimeInterval(epochSecond))
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: dt)
        return HelioGdspTime(
            year: UInt16(clamping: c.year ?? 2026),
            month: UInt8(clamping: c.month ?? 1),
            day: UInt8(clamping: c.day ?? 1),
            hour: UInt8(clamping: c.hour ?? 0),
            minute: UInt8(clamping: c.minute ?? 0),
            second: UInt8(clamping: c.second ?? 0),
            tzQuarters: Int8(clamping: timeZone.secondsFromGMT(for: dt) / 900)
        )
    }

    static func read(from b: [UInt8], at i: Int) -> HelioGdspTime? {
        guard i >= 0, i + wireSize <= b.count else { return nil }
        return HelioGdspTime(
            year: HelioByteCodec.readU16LE(b, at: i),
            month: b[i + 2],
            day: b[i + 3],
            hour: b[i + 4],
            minute: b[i + 5],
            second: b[i + 6],
            tzQuarters: HelioByteCodec.readS8(b, at: i + 7)
        )
    }
}

enum HelioGdspOp {
    static let queryVersion: UInt8 = 0x00
    static let start: UInt8 = 0x01
    static let transfer: UInt8 = 0x02
    static let ack: UInt8 = 0x03
    static let responseFlag: UInt8 = 0x10
    static let notifyDataAvailable: UInt8 = 0x11
    static let statusSuccess: UInt8 = 0x01
    static let statusDataSizeMismatch: UInt8 = 14
    static let statusFastRecharge: UInt8 = 51
    static let statusCyclicSync: UInt8 = 0xFA // -6 signed
}

enum HelioGdspMessage: Equatable, Sendable {
    case versionReply(status: UInt8, version: UInt8?, supportedTypes: Set<UInt8>?)
    case startReply(status: UInt8, size: UInt32, firstRecordEpoch: Int64?, isCompressed: Bool)
    case transferComplete(status: UInt8, crc32: UInt32?, extraCount: Int)
    case ackReply(status: UInt8)
    case dataAvailable(typeCode: UInt8)
    case other(opcode: UInt8, status: UInt8)
    case malformed(String)
}

enum HelioGdspCodec {
    static func queryVersion() -> [UInt8] { [HelioGdspOp.queryVersion] }

    static func startFetch(typeCode: UInt8, sinceEpoch: Int64, timeZone: TimeZone = .current) -> [UInt8] {
        [HelioGdspOp.start, typeCode] + HelioGdspTime.of(epochSecond: sinceEpoch, timeZone: timeZone).wireBytes + [0x01]
    }

    static func transfer() -> [UInt8] { [HelioGdspOp.transfer] }

    static func ack(status: UInt8) -> [UInt8] { [HelioGdspOp.ack, status] }

    static func parse(_ bytes: [UInt8]) -> HelioGdspMessage {
        guard !bytes.isEmpty else { return .malformed("empty") }
        if bytes[0] == HelioGdspOp.notifyDataAvailable {
            guard bytes.count >= 2 else { return .malformed("short data-available") }
            return .dataAvailable(typeCode: bytes[1])
        }
        guard bytes[0] == HelioGdspOp.responseFlag, bytes.count >= 3 else {
            return .malformed("bad gdsp header")
        }
        let op = bytes[1]
        let status = bytes[2]
        let data = Array(bytes[3...])

        switch op {
        case HelioGdspOp.queryVersion:
            var supported: Set<UInt8>? = nil
            if status == HelioGdspOp.statusSuccess, data.count >= 4 {
                let count = Int(HelioByteCodec.readU16LE(data, at: 2))
                if data.count >= 4 + count * 2 {
                    var set: Set<UInt8> = []
                    for i in 0..<count {
                        set.insert(data[4 + i * 2])
                    }
                    supported = set
                }
            }
            return .versionReply(status: status, version: data.first, supportedTypes: supported)

        case HelioGdspOp.start:
            guard status == HelioGdspOp.statusSuccess else {
                return .startReply(status: status, size: 0, firstRecordEpoch: nil, isCompressed: false)
            }
            guard data.count >= 4 + HelioGdspTime.wireSize else {
                return .malformed("short START reply (\(data.count))")
            }
            let size = HelioByteCodec.readU32LE(data, at: 0)
            let time = HelioGdspTime.read(from: data, at: 4)
            let compressed = (data.count > 4 + HelioGdspTime.wireSize) ? (data[4 + HelioGdspTime.wireSize] == 1) : false
            return .startReply(status: status, size: size, firstRecordEpoch: time?.toEpochSecond(), isCompressed: compressed)

        case HelioGdspOp.transfer:
            let crc: UInt32? = data.count >= 4 ? HelioByteCodec.readU32LE(data, at: 0) : nil
            return .transferComplete(status: status, crc32: crc, extraCount: data.count)

        case HelioGdspOp.ack:
            return .ackReply(status: status)

        default:
            return .other(opcode: op, status: status)
        }
    }
}

// MARK: - Binary History Record Models & Parsers

struct HelioActivityRecord: Equatable, Sendable {
    let timestamp: Int64
    let rawMode: UInt8
    let intensity: UInt8
    let steps: UInt8
    let rawHr: UInt8

    var mode: UInt8 { rawMode == 126 ? rawMode : (rawMode & 0x0F) }
    var isWorn: Bool { mode != 3 && mode != 6 && rawMode != 0xFF }
    var heartRate: Int? { (30...220).contains(Int(rawHr)) ? Int(rawHr) : nil }
}

struct HelioSleepStageRecord: Equatable, Sendable {
    let startMin: Int
    let stopMin: Int
    let rawCode: UInt8
    // 4 = Light/Core, 5 = Deep, 7 = Awake, 8 = REM
}

struct HelioShortSleepRecord: Equatable, Sendable {
    let startMin: Int
    let stopMin: Int
    let lengthMin: Int
}

struct HelioSleepResultRecord: Equatable, Sendable {
    let timestamp: Int64
    let belongTime: Int64
    let version: UInt8
    let hasMainSleep: Bool
    let mainSleepStartMin: Int
    let mainSleepEndMin: Int
    let onBedMin: Int
    let offBedMin: Int
    let averageHr: Int
    let sleepScore: Int
    let shortSleeps: [HelioShortSleepRecord]
    let mainStages: [HelioSleepStageRecord]
    var shortStages: [HelioSleepStageRecord] = []
    let remMinutes: Int
    let lightMinutes: Int
    let deepMinutes: Int
    let wakeMinutes: Int

    var mainSleepEndFixedMin: Int { version == 0 ? mainSleepEndMin + 1 : mainSleepEndMin }

    /// Local midnight of the day this sleep belongs to (`belongTime + 2h` per spec 02 §3.3).
    func dayMidnightEpoch(timeZone: TimeZone = .current) -> Int64 {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let ref = Date(timeIntervalSince1970: TimeInterval(belongTime + 7200))
        return Int64(cal.startOfDay(for: ref).timeIntervalSince1970)
    }

    /// Raw signed-16-bit times are local wall-clock minutes from midnight of the PREVIOUS day (1440 = midnight of `day`).
    /// Uses calendar minute addition so spring-forward / fall-back DST nights never shift by ±1 hour!
    func resolveEpoch(rawMinutes: Int, timeZone: TimeZone = .current) -> Int64 {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let midnight = Date(timeIntervalSince1970: TimeInterval(dayMidnightEpoch(timeZone: timeZone)))
        if let dt = cal.date(byAdding: .minute, value: rawMinutes - 1440, to: midnight) {
            return Int64(dt.timeIntervalSince1970)
        }
        return dayMidnightEpoch(timeZone: timeZone) + Int64(rawMinutes - 1440) * 60
    }
}

struct HelioHrvRmssdRecord: Equatable, Sendable {
    let timestamp: Int64
    let tzQuarters: Int8
    let rmssdMs: Int
}

struct HelioHrvSdnnRecord: Equatable, Sendable {
    let timestamp: Int64
    let tzQuarters: Int8
    let sdnnMs: Double
}

struct HelioSpo2Record: Equatable, Sendable {
    let timestamp: Int64
    let spo2Pct: Int
    let isSleepSample: Bool
    var isPlausible: Bool { (80...100).contains(spo2Pct) }
}

struct HelioBreathRateRecord: Equatable, Sendable {
    let timestamp: Int64
    let breathRateRpm: Int
}

struct HelioSkinTempRecord: Equatable, Sendable {
    let timestamp: Int64
    let skinCelsius: Double?
    let ambientCelsius: Double?
    var plausibleSkinCelsius: Double? {
        guard let c = skinCelsius, (20.0...42.0).contains(c) else { return nil }
        return c
    }
}

struct HelioRestingHrRecord: Equatable, Sendable {
    let timestamp: Int64
    let rhrBpm: Int
}

struct HelioStressRecord: Equatable, Sendable {
    let timestamp: Int64
    let stress: Int
}

struct HelioTodayExtRecord: Equatable, Sendable {
    let timestamp: Int64
    let steps: Int
    let calories: Int
    let distanceCm: Int
}

enum HelioHistoryParsers {
    static let sleepResultSize = 594

    static func detectActivityRecordSize(payload: [UInt8], sizeField: UInt32) -> Int {
        if sizeField > 0 && payload.count % Int(sizeField) == 0 {
            let unit = payload.count / Int(sizeField)
            if unit == 4 || unit == 8 { return unit }
        }
        guard payload.count >= 8 && payload.count % 8 == 0 else { return 4 }
        // Inspect the ODD 4-byte blocks (offsets 4, 12, 20...):
        // - In genuine 4-byte records, odd blocks contain valid activity mode + plausible HR (or 0xFF/0x00) just like even blocks.
        // - In 8-byte Zepp OS v2 extended records, bytes [4..7] hold extension flags/zeros rather than repeating HR values!
        let pairs = payload.count / 8
        var oddValidMode = 0
        var oddPlausibleHr = 0
        var evenPlausibleHr = 0
        for p in 0..<pairs {
            let evenO = p * 8
            let oddO = evenO + 4
            let evenHr = payload[evenO + 3]
            if (30...220).contains(Int(evenHr)) { evenPlausibleHr += 1 }

            let oddMode = payload[oddO]
            if oddMode == 0xFF || oddMode == 126 || (oddMode & 0x0F) <= 9 {
                oddValidMode += 1
            }
            let oddHr = payload[oddO + 3]
            if (30...220).contains(Int(oddHr)) { oddPlausibleHr += 1 }
        }
        let oddModeRatio = Double(oddValidMode) / Double(max(pairs, 1))
        if evenPlausibleHr >= 3 {
            // If even slots carry real heart rates while odd slots almost never do, it is unambiguously 8-byte!
            if Double(oddPlausibleHr) < Double(evenPlausibleHr) * 0.25 {
                return 8
            }
            return 4
        }
        return oddModeRatio < 0.70 ? 8 : 4
    }

    static func parseActivity(
        payload: [UInt8],
        headerTime: Int64,
        sizeField: UInt32,
        recordSizeOverride: Int? = nil
    ) -> (records: [HelioActivityRecord], nextCursor: Int64?) {
        let sz: Int
        if let ov = recordSizeOverride, ov >= 4, payload.count >= ov {
            sz = ov
        } else {
            sz = detectActivityRecordSize(payload: payload, sizeField: sizeField)
        }
        let count = payload.count / sz
        guard count > 0 else { return ([], nil) }
        var out: [HelioActivityRecord] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let o = i * sz
            let rawMode = payload[o]
            let intensity = payload[o + 1]
            let steps = payload[o + 2]
            let rawHr = payload[o + 3]
            let isBlank = (rawMode == 0xFF && intensity == 0xFF && steps == 0xFF && rawHr == 0xFF)
            if !isBlank {
                out.append(HelioActivityRecord(
                    timestamp: headerTime + Int64(i) * 60,
                    rawMode: rawMode,
                    intensity: intensity,
                    steps: steps,
                    rawHr: rawHr
                ))
            }
        }
        return (out, headerTime + Int64(count) * 60)
    }

    static func parseSleepResult(payload: [UInt8]) -> (records: [HelioSleepResultRecord], nextCursor: Int64?) {
        let count = payload.count / sleepResultSize
        guard count > 0 else { return ([], nil) }
        var out: [HelioSleepResultRecord] = []
        out.reserveCapacity(count)
        var maxTs: Int64? = nil
        for i in 0..<count {
            let base = i * sleepResultSize
            var pos = base
            let ts = Int64(HelioByteCodec.readU32LE(payload, at: pos)); pos += 4
            let belong = Int64(HelioByteCodec.readU32LE(payload, at: pos)); pos += 4
            let version = payload[pos]; pos += 1
            let hasMain = payload[pos] == 1; pos += 1
            let mainStart = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
            let mainEnd = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
            let onBed = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
            let offBed = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
            pos += 3 // remSup, shortSup, hasShort
            let aveHr = Int(payload[pos]); pos += 1
            let score = Int(payload[pos]); pos += 1
            let shortCount = min(max(Int(HelioByteCodec.readS8(payload, at: pos)), 0), 10); pos += 1
            var shorts: [HelioShortSleepRecord] = []
            for j in 0..<10 {
                let sMin = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
                let eMin = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
                let lMin = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
                if j < shortCount && lMin >= 10 {
                    shorts.append(HelioShortSleepRecord(startMin: sMin, stopMin: version == 0 ? eMin + 1 : eMin, lengthMin: lMin))
                }
            }
            let mainCount = min(max(Int(HelioByteCodec.readS8(payload, at: pos)), 0), 50); pos += 1
            pos += 1 // nap stage count (unused)
            var mainStages: [HelioSleepStageRecord] = []
            for j in 0..<50 {
                let sMin = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
                let rawStop = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
                // Stage `stop` is ALWAYS inclusive on ALL Helio firmware versions (`stop` is the last minute covered).
                let eMin = rawStop + 1
                let code = payload[pos]; pos += 1
                if j < mainCount && (code == 4 || code == 5 || code == 7 || code == 8) && eMin > sMin {
                    mainStages.append(HelioSleepStageRecord(startMin: sMin, stopMin: eMin, rawCode: code))
                }
            }
            var shortStages: [HelioSleepStageRecord] = []
            for _ in 0..<50 {
                let sMin = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
                let rawStop = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
                let eMin = rawStop + 1
                let code = payload[pos]; pos += 1
                // Per Zepp spec: ignore nap stage count and keep every slot with a valid stage code (4/5/7/8).
                if (code == 4 || code == 5 || code == 7 || code == 8) && eMin > sMin {
                    shortStages.append(HelioSleepStageRecord(startMin: sMin, stopMin: eMin, rawCode: code))
                }
            }
            let remLen = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
            let lightLen = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
            let deepLen = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
            let wakeLen = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2

            // Guard against zeroed / corrupt firmware sleep records (`belongTime == 0` -> bogus 1970-01-01!)
            guard belong > 1_577_836_800 else { continue }

            out.append(HelioSleepResultRecord(
                timestamp: ts,
                belongTime: belong,
                version: version,
                hasMainSleep: hasMain,
                mainSleepStartMin: mainStart,
                mainSleepEndMin: mainEnd,
                onBedMin: onBed,
                offBedMin: offBed,
                averageHr: aveHr,
                sleepScore: score,
                shortSleeps: shorts,
                mainStages: mainStages,
                shortStages: shortStages,
                remMinutes: max(remLen, 0),
                lightMinutes: max(lightLen, 0),
                deepMinutes: max(deepLen, 0),
                wakeMinutes: max(wakeLen, 0)
            ))
            maxTs = max(maxTs ?? ts, ts)
        }
        return (out, maxTs.map { $0 + 1 })
    }

    /// Type 73 (`0x49`): 6-byte `ts u32, tz i8, rmssd u8`.
    static func parseHrvRmssd(payload: [UInt8]) -> (records: [HelioHrvRmssdRecord], nextCursor: Int64?) {
        let count = payload.count / 6
        guard count > 0 else { return ([], nil) }
        var out: [HelioHrvRmssdRecord] = []
        out.reserveCapacity(count)
        var maxTs: Int64? = nil
        for i in 0..<count {
            let o = i * 6
            let ts = Int64(HelioByteCodec.readU32LE(payload, at: o))
            let tz = HelioByteCodec.readS8(payload, at: o + 4)
            let val = Int(payload[o + 5])
            if (3...254).contains(val) {
                out.append(HelioHrvRmssdRecord(timestamp: ts, tzQuarters: tz, rmssdMs: val))
            }
            maxTs = max(maxTs ?? ts, ts)
        }
        return (out, maxTs.map { $0 + 1 })
    }

    /// Type 78 (`0x4E`): 9-byte `ts u32, tz i8, sdnn u32` (in 0.01 ms).
    static func parseHrvSdnn(payload: [UInt8]) -> (records: [HelioHrvSdnnRecord], nextCursor: Int64?) {
        let count = payload.count / 9
        guard count > 0 else { return ([], nil) }
        var out: [HelioHrvSdnnRecord] = []
        out.reserveCapacity(count)
        var maxTs: Int64? = nil
        for i in 0..<count {
            let o = i * 9
            let ts = Int64(HelioByteCodec.readU32LE(payload, at: o))
            let tz = HelioByteCodec.readS8(payload, at: o + 4)
            let centi = HelioByteCodec.readU32LE(payload, at: o + 5)
            let ms = Double(centi) / 100.0
            if (3.0...350.0).contains(ms) {
                out.append(HelioHrvSdnnRecord(timestamp: ts, tzQuarters: tz, sdnnMs: ms))
            }
            maxTs = max(maxTs ?? ts, ts)
        }
        return (out, maxTs.map { $0 + 1 })
    }

    private static func isSpo2Versioned(payload: [UInt8], headerTime: Int64, override: Bool? = nil) -> Bool {
        if let override { return override }
        guard payload.count >= 5, (payload[0] == 1 || payload[0] == 2) else { return false }
        let near0 = abs(Int64(HelioByteCodec.readU32LE(payload, at: 0)) - headerTime) <= 2 * 86_400
        let near1 = abs(Int64(HelioByteCodec.readU32LE(payload, at: 1)) - headerTime) <= 2 * 86_400
        return near1 && !near0
    }

    /// Type 37 (`0x25`): spot/auto SpO₂ (v1 = 5 B, v2 = 65 B).
    static func parseSpo2Single(
        payload: [UInt8],
        headerTime: Int64,
        versionedOverride: Bool? = nil
    ) -> (records: [HelioSpo2Record], nextCursor: Int64?) {
        guard !payload.isEmpty else { return ([], nil) }
        let versioned = isSpo2Versioned(payload: payload, headerTime: headerTime, override: versionedOverride)
        let ver: UInt8? = versioned ? payload[0] : nil
        let offset = versioned ? 1 : 0
        let recSize: Int
        switch ver {
        case nil, 1: recSize = 5
        case 2: recSize = 65
        default: return ([], nil)
        }
        let body = payload.count - offset
        guard body >= recSize else { return ([], nil) }
        let count = body / recSize
        var out: [HelioSpo2Record] = []
        var maxTs: Int64? = nil
        for i in 0..<count {
            let o = offset + i * recSize
            let ts = Int64(HelioByteCodec.readU32LE(payload, at: o))
            let val = Int(payload[o + 4] & 0x7F)
            let rec = HelioSpo2Record(timestamp: ts, spo2Pct: val, isSleepSample: false)
            if rec.isPlausible { out.append(rec) }
            maxTs = max(maxTs ?? ts, ts)
        }
        return (out, maxTs.map { $0 + 1 })
    }

    /// Type 38 (`0x26`): sleep SpO₂ (v1 = 6 B, v2 = 30 B).
    static func parseSpo2Sleep(
        payload: [UInt8],
        headerTime: Int64,
        versionedOverride: Bool? = nil
    ) -> (records: [HelioSpo2Record], nextCursor: Int64?) {
        guard !payload.isEmpty else { return ([], nil) }
        let versioned = isSpo2Versioned(payload: payload, headerTime: headerTime, override: versionedOverride)
        let ver: UInt8? = versioned ? payload[0] : nil
        let offset = versioned ? 1 : 0
        let recSize: Int
        switch ver {
        case nil, 1: recSize = 6
        case 2: recSize = 30
        default: return ([], nil)
        }
        let body = payload.count - offset
        guard body >= recSize else { return ([], nil) }
        let count = body / recSize
        var out: [HelioSpo2Record] = []
        var maxTs: Int64? = nil
        for i in 0..<count {
            let o = offset + i * recSize
            let ts = Int64(HelioByteCodec.readU32LE(payload, at: o))
            let val = Int(payload[o + 4])
            let rec = HelioSpo2Record(timestamp: ts, spo2Pct: val, isSleepSample: true)
            if rec.isPlausible { out.append(rec) }
            maxTs = max(maxTs ?? ts, ts)
        }
        return (out, maxTs.map { $0 + 1 })
    }

    /// Type 56 (`0x38`): 8-byte `ts u32, tz i8, breathRate u8, snr u8, channel u8`.
    static func parseSleepBreathRate(payload: [UInt8]) -> (records: [HelioBreathRateRecord], nextCursor: Int64?) {
        let count = payload.count / 8
        guard count > 0 else { return ([], nil) }
        var out: [HelioBreathRateRecord] = []
        var maxTs: Int64? = nil
        for i in 0..<count {
            let o = i * 8
            let ts = Int64(HelioByteCodec.readU32LE(payload, at: o))
            let br = Int(payload[o + 5])
            if (6...40).contains(br) {
                out.append(HelioBreathRateRecord(timestamp: ts, breathRateRpm: br))
            }
            maxTs = max(maxTs ?? ts, ts)
        }
        return (out, maxTs.map { $0 + 1 })
    }

    /// Type 46 (`0x2E`, hardware-verified on Helio Strap 3.25.0.3):
    /// - Official Layout B (sequential 1-min from headerTime): `[env: s16 LE (0..1), touch: s16 LE (2..3) in 0.01 °C, reserved[4] = 0x5A5A5A5A]`
    /// - Fallback Layout A (timestamped firmware variants): `[ts: u32 LE (0..3), skinTemp: s16 LE (4..5) in 0.01 °C, flags: u16 (6..7)]`
    static func parseSkinTemperature(payload: [UInt8], headerTime: Int64) -> (records: [HelioSkinTempRecord], nextCursor: Int64?) {
        let count = payload.count / 8
        guard count > 0 else { return ([], nil) }
        var out: [HelioSkinTempRecord] = []
        out.reserveCapacity(count)
        var maxTimestamped: Int64? = nil
        let plausibleEpochRange: ClosedRange<Int64> = 1_577_836_800...2_208_988_800 // 2020-01-01 .. 2040-01-01

        for i in 0..<count {
            let o = i * 8
            let isOfficialSentinel = (payload[o + 4] == 0x5A && payload[o + 5] == 0x5A && payload[o + 6] == 0x5A && payload[o + 7] == 0x5A)
            let candidateTs = Int64(HelioByteCodec.readU32LE(payload, at: o))
            if !isOfficialSentinel && plausibleEpochRange.contains(candidateTs) {
                let rawTemp = HelioByteCodec.readS16LE(payload, at: o + 4)
                let skinC: Double? = (rawTemp != 0x7FFF && rawTemp != 0) ? (Double(rawTemp) / 100.0) : nil
                if let skinC {
                    out.append(HelioSkinTempRecord(
                        timestamp: candidateTs,
                        skinCelsius: skinC,
                        ambientCelsius: nil
                    ))
                }
                maxTimestamped = max(maxTimestamped ?? candidateTs, candidateTs)
            } else {
                let env = HelioByteCodec.readS16LE(payload, at: o)
                let touch = HelioByteCodec.readS16LE(payload, at: o + 2)
                let skinC: Double? = (touch != 0x7FFF && touch != 0) ? (Double(touch) / 100.0) : nil
                let ambC: Double? = (env != 0x7FFF && env != 0) ? (Double(env) / 100.0) : nil
                if skinC != nil || ambC != nil {
                    out.append(HelioSkinTempRecord(
                        timestamp: headerTime + Int64(i) * 60,
                        skinCelsius: skinC,
                        ambientCelsius: ambC
                    ))
                }
            }
        }
        let nextCursor = maxTimestamped.map { $0 + 1 } ?? (headerTime + Int64(count) * 60 + 1)
        return (out, nextCursor)
    }

    /// Type 58 (`0x3A`): 6-byte `ts u32, tz i8, rhr u8`.
    static func parseRestingHr(payload: [UInt8]) -> (records: [HelioRestingHrRecord], nextCursor: Int64?) {
        let count = payload.count / 6
        guard count > 0 else { return ([], nil) }
        var out: [HelioRestingHrRecord] = []
        var maxTs: Int64? = nil
        for i in 0..<count {
            let o = i * 6
            let ts = Int64(HelioByteCodec.readU32LE(payload, at: o))
            let hr = Int(payload[o + 5])
            if (30...130).contains(hr) {
                out.append(HelioRestingHrRecord(timestamp: ts, rhrBpm: hr))
            }
            maxTs = max(maxTs ?? ts, ts)
        }
        return (out, maxTs.map { $0 + 1 })
    }

    /// Type 86 (`0x56`): 8-byte `ts u32, tz i8, realtimeRestHr u8, restHrBaseline u8, level u8`.
    static func parseRestHrRealtime(payload: [UInt8]) -> (records: [HelioRestingHrRecord], nextCursor: Int64?) {
        let count = payload.count / 8
        guard count > 0 else { return ([], nil) }
        var out: [HelioRestingHrRecord] = []
        var maxTs: Int64? = nil
        for i in 0..<count {
            let o = i * 8
            let ts = Int64(HelioByteCodec.readU32LE(payload, at: o))
            let rtHr = Int(payload[o + 5])
            if (30...130).contains(rtHr) {
                out.append(HelioRestingHrRecord(timestamp: ts, rhrBpm: rtHr))
            }
            maxTs = max(maxTs ?? ts, ts)
        }
        return (out, maxTs.map { $0 + 1 })
    }

    /// Type 19 (`0x13`): 1 byte/min from headerTime.
    static func parseStressAllDay(payload: [UInt8], headerTime: Int64) -> (records: [HelioStressRecord], nextCursor: Int64?) {
        guard !payload.isEmpty else { return ([], nil) }
        var out: [HelioStressRecord] = []
        for i in 0..<payload.count {
            let v = Int(payload[i])
            if (1...100).contains(v) {
                out.append(HelioStressRecord(timestamp: headerTime + Int64(i) * 60, stress: v))
            }
        }
        return (out, headerTime + Int64(payload.count) * 60 + 1)
    }

    /// Type 88 (`0x58`): 12 bytes/min from headerTime.
    static func parseTodayActivityExtended(payload: [UInt8], headerTime: Int64) -> (records: [HelioTodayExtRecord], nextCursor: Int64?) {
        guard !payload.isEmpty, payload.count % 12 == 0 else { return ([], nil) }
        let count = payload.count / 12
        var out: [HelioTodayExtRecord] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let o = i * 12
            let steps = Int(payload[o + 8])
            let kcal = Int(payload[o + 9])
            let distCm = Int(HelioByteCodec.readU16LE(payload, at: o + 10))
            if steps > 0 || kcal > 0 || distCm > 0 {
                out.append(HelioTodayExtRecord(
                    timestamp: headerTime + Int64(i) * 60,
                    steps: steps,
                    calories: kcal,
                    distanceCm: distCm
                ))
            }
        }
        return (out, headerTime + Int64(count) * 60 + 1)
    }
}

// MARK: - Direct History Sync Bundle & Per-Day `WatchRawDaySnapshot` Aggregator

struct HelioDirectSyncBundle: Sendable {
    var sleepResults: [HelioSleepResultRecord] = []
    var hrvRmssd: [HelioHrvRmssdRecord] = []
    var hrvSdnn: [HelioHrvSdnnRecord] = []
    var restingHr: [HelioRestingHrRecord] = []
    var spo2: [HelioSpo2Record] = []
    var breathRate: [HelioBreathRateRecord] = []
    var skinTemp: [HelioSkinTempRecord] = []
    var activity: [HelioActivityRecord] = []
    var todayExt: [HelioTodayExtRecord] = []
    var stress: [HelioStressRecord] = []
    var secHr: [HelioSecondHrRecord] = []
    var workoutSummaries: [HelioWorkoutSummaryRecord] = []
    var workoutDetails: [HelioWorkoutDetailRecord] = []
    var sportEffects: [HelioSportEffectRecord] = []
    var recoveryHr: [HelioRecoveryHrRecord] = []
    var paiRecords: [HelioPaiRecord] = []
    var dailyMaxHr: [HelioDailyMaxHrRecord] = []
    var osaResults: [HelioOsaResultRecord] = []
    var strapReadiness: [HelioStrapReadiness] = []
    var updatedCursorsByType: [UInt8: Int64] = [:]

    var totalRecords: Int {
        sleepResults.count + hrvRmssd.count + hrvSdnn.count + restingHr.count
            + spo2.count + breathRate.count + skinTemp.count + activity.count
            + todayExt.count + stress.count + secHr.count + workoutSummaries.count
            + workoutDetails.count + sportEffects.count + recoveryHr.count
            + paiRecords.count + dailyMaxHr.count + osaResults.count + strapReadiness.count
    }
}

enum HelioHistoryDayAggregator {

    /// Unclamped physiological Keytel (2005) gross kcal/min without workout-floor bias so light walking
    /// and NEAT for lighter/female athletes are never zeroed out against resting metabolism!
    static func rawKeytelGrossKcalPerMin(hrBpm: Double, profile: UserPhysiologyProfile) -> Double {
        let age = Double(max(min(profile.ageYears, 95), 14))
        let wt = max(min(profile.weightKg, 200.0), 35.0)
        let kjPerMin: Double
        if profile.sex == .female {
            kjPerMin = -20.4022 + (0.4472 * hrBpm) - (0.1263 * wt) + (0.074 * age)
        } else {
            kjPerMin = -55.0969 + (0.6309 * hrBpm) + (0.1988 * wt) + (0.2017 * age)
        }
        return max(kjPerMin / 4.184, 0.85)
    }

    /// Mifflin-St Jeor resting basal burn in kcal/min (used as true resting baseline for net active kcal).
    static func restingBmrKcalPerMin(profile: UserPhysiologyProfile) -> Double {
        let wt = max(min(profile.weightKg, 200.0), 35.0)
        let ht = max(min(profile.heightCm, 230.0), 120.0)
        let age = Double(max(min(profile.ageYears, 95), 14))
        let sexOffset: Double = (profile.sex == .female) ? -161.0 : 5.0
        let bmrDay = max(900.0, 10.0 * wt + 6.25 * ht - 5.0 * age + sexOffset)
        return bmrDay / 1440.0
    }

    /// Computes MAD-cleaned nocturnal skin temperature for Amazfit Helio Strap strictly inside `[sleepStart, sleepEnd]`.
    /// Matches Zepp & OpenStrap hardware validation:
    /// - Rejects off-wrist minutes (`offWristEpochs`) and implausible cold/ambient readings (`< 29.5 °C` or `> 40.5 °C`).
    /// - Excludes `.awake` sleep stages when at least 30 asleep readings exist (prevents brief out-of-bed cold dips).
    /// - Requires `>= 30` valid readings (never lets a 3–19 min waking-edge fragment replace a full night!).
    static func computeNocturnalHelioSkinTemp(
        allTemp: [HelioSkinTempRecord],
        sleepStart: Int64,
        sleepEnd: Int64,
        stages: [SleepStageBlock],
        offWristEpochs: Set<Int64>
    ) -> (meanC: Double, sampleCount: Int)? {
        guard sleepEnd > sleepStart else { return nil }
        let awakeSpans: [ClosedRange<Int64>] = stages
            .filter { $0.stage == .awake && $0.endEpochSec > $0.startEpochSec }
            .map { $0.startEpochSec...$0.endEpochSec }
        let inSleepWorn: [(ts: Int64, temp: Double)] = allTemp.compactMap { t in
            guard t.timestamp >= sleepStart, t.timestamp <= sleepEnd,
                  !offWristEpochs.contains(t.timestamp),
                  let c = t.plausibleSkinCelsius, (29.5...40.5).contains(c) else { return nil }
            return (t.timestamp, c)
        }
        guard inSleepWorn.count >= 30 else { return nil }
        let asleepOnly = awakeSpans.isEmpty
            ? inSleepWorn
            : inSleepWorn.filter { rec in !awakeSpans.contains { $0.contains(rec.ts) } }
        let baseVals = (asleepOnly.count >= 30 ? asleepOnly : inSleepWorn).map(\.temp)
        let cleaned: [Double] = {
            guard baseVals.count >= 10,
                  let med = WhoopPhysiologyEngine.robustMedian(baseVals) else {
                return baseVals
            }
            let devs = baseVals.map { abs($0 - med) }
            let mad = WhoopPhysiologyEngine.robustMedian(devs) ?? 0.2
            let tol = max(2.5 * 1.4826 * mad, 0.75)
            let keep = baseVals.filter { abs($0 - med) <= tol }
            return keep.count >= max(30, baseVals.count / 2) ? keep : baseVals
        }()
        guard cleaned.count >= 30 else { return nil }
        let meanT = cleaned.reduce(0, +) / Double(cleaned.count)
        return (((meanT * 100.0).rounded() / 100.0), cleaned.count)
    }

    /// Aggregates Amazfit Helio Strap overnight HRV (Type 73 RMSSD / Type 78 SDNN) strictly inside `[sleepStart, sleepEnd]`
    /// to match Zepp & OpenStrap (`FINDINGS.md` F3) 1:1:
    /// - Keeps samples strictly inside the sleep span (NEVER pulls -15m pre-bed or +30m post-wake upright awake readings!).
    /// - Rejects `offWristEpochs` and excludes `.awake` sleep stages whenever `>= 10` asleep readings exist.
    /// - Uses MAD-outlier-protected arithmetic mean (`WhoopPhysiologyEngine.aggregateEntireSleepHrv`) rather than geometric mean,
    ///   eliminating the systematic -7% to -14% Jensen downward shift vs Zepp's official nocturnal RMSSD!
    static func computeNocturnalHelioHrv(
        allRmssd: [HelioHrvRmssdRecord],
        allSdnn: [HelioHrvSdnnRecord],
        sleepStart: Int64,
        sleepEnd: Int64,
        stages: [SleepStageBlock],
        offWristEpochs: Set<Int64>,
        minuteOfDayFor: (Int64) -> Int
    ) -> (hrvMs: Double, points: [TimedBiometricPoint], isRmssd: Bool)? {
        guard sleepEnd > sleepStart else { return nil }
        let awakeSpans: [ClosedRange<Int64>] = stages
            .filter { $0.stage == .awake && $0.endEpochSec > $0.startEpochSec }
            .map { $0.startEpochSec...$0.endEpochSec }

        func slicePoints(prePad: Int64, postPad: Int64) -> (pts: [TimedBiometricPoint], isRmssd: Bool) {
            let lo = sleepStart - prePad
            let hi = sleepEnd + postPad
            let rmssd: [TimedBiometricPoint] = allRmssd.compactMap { h in
                guard h.timestamp >= lo, h.timestamp <= hi, !offWristEpochs.contains(h.timestamp) else { return nil }
                return TimedBiometricPoint(
                    minuteOfDay: minuteOfDayFor(h.timestamp),
                    value: Double(h.rmssdMs),
                    epochSec: h.timestamp
                )
            }
            if !rmssd.isEmpty { return (rmssd, true) }
            let sdnn: [TimedBiometricPoint] = allSdnn.compactMap { h in
                guard h.timestamp >= lo, h.timestamp <= hi, !offWristEpochs.contains(h.timestamp) else { return nil }
                return TimedBiometricPoint(
                    minuteOfDay: minuteOfDayFor(h.timestamp),
                    value: (h.sdnnMs * 10.0).rounded() / 10.0,
                    epochSec: h.timestamp
                )
            }
            return (sdnn, false)
        }

        // Strict sleep-window slice first; tight ±5 min fallback ONLY if zero readings landed inside `[sleepStart, sleepEnd]`
        let strict = slicePoints(prePad: 0, postPad: 0)
        let chosen = !strict.pts.isEmpty ? strict : slicePoints(prePad: 300, postPad: 300)
        guard !chosen.pts.isEmpty else { return nil }

        let asleepOnly: [TimedBiometricPoint] = awakeSpans.isEmpty
            ? chosen.pts
            : chosen.pts.filter { pt in
                guard let ep = pt.epochSec else { return true }
                return !awakeSpans.contains { $0.contains(ep) }
            }
        let poolForMean = asleepOnly.count >= 10 ? asleepOnly : chosen.pts
        guard let agg = WhoopPhysiologyEngine.aggregateEntireSleepHrv(poolForMean.map(\.value)) else { return nil }
        return (((agg * 10.0).rounded() / 10.0), chosen.pts, chosen.isRmssd)
    }

    /// Converts a raw direct BLE `HelioDirectSyncBundle` into clean per-day `WatchRawDaySnapshot` patches
    /// ready to merge non-regressively into `ImprovingStore.watchRawByDate` and flow through `DualSensorFusionEngine`.
    ///
    /// Guarantees:
    /// - Deduplicates every GDSP stream by timestamp and enforces `act.isWorn` on HR.
    /// - Builds cross-day `allSleepSpans` (fresh + `knownSleepSpansByDate`) so pre-midnight sleep of day D+1
    ///   NEVER leaks into day D's `daytimeHrvSamples`, `hrDipPct`, Keytel kcal, or auto-workouts!
    /// - Preserves overnight HRV/SpO₂/Resp/SkinTemp even on incremental syncs where `sleepResult` wasn't re-sent.
    /// - Uses unclamped Keytel + step floor per 5-min bin wherever Type 88 (`todayExt`) lacks coverage.
    /// - Detects auto-workouts across `allActivities` (no midnight splitting!) with rate-based sedentary guard,
    ///   strength rest-gap bridging, bicep Zone-2 support, peak-anchored HRR, and daily `hrZoneMinutes` population.
    static func buildWatchRawSnapshots(
        from bundle: HelioDirectSyncBundle,
        profile: UserPhysiologyProfile = UserPhysiologyProfile(),
        placementIsBicep: Bool = false,
        autoWorkoutDetectionEnabled: Bool = true,
        knownSleepSpansByDate: [String: ClosedRange<Int64>] = [:],
        timeZone: TimeZone = .current,
        nowEpoch: Double = Date().timeIntervalSince1970
    ) -> [String: WatchRawDaySnapshot] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone

        var minuteCache: [Int64: (iso: String, mod: Int, hhmm: String)] = [:]
        minuteCache.reserveCapacity(2048)

        func resolvedMinute(_ epoch: Int64) -> (iso: String, mod: Int, hhmm: String) {
            let key = epoch >= 0 ? (epoch / 60) : ((epoch - 59) / 60)
            if let hit = minuteCache[key] { return hit }
            let dt = Date(timeIntervalSince1970: TimeInterval(epoch))
            let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: dt)
            let y = c.year ?? 2000
            let mo = c.month ?? 1
            let d = c.day ?? 1
            let h = c.hour ?? 0
            let m = c.minute ?? 0
            let iso = String(format: "%04d-%02d-%02d", y, mo, d)
            let mod = (h * 60 + m) % 1440
            let hhmm = String(format: "%02d:%02d", h, m)
            let val = (iso, mod, hhmm)
            minuteCache[key] = val
            return val
        }
        func isoFor(_ epoch: Int64) -> String { resolvedMinute(epoch).iso }
        func minuteOfDayFor(_ epoch: Int64) -> Int { resolvedMinute(epoch).mod }
        func hhmmFor(_ epoch: Int64) -> String { resolvedMinute(epoch).hhmm }

        // Deduplicate every time-series stream by timestamp (latest wins) so overlapping 20-min re-reads NEVER double-count!
        func dedupeByTimestamp<T>(_ items: [T], ts: (T) -> Int64) -> [T] {
            var map: [Int64: T] = [:]
            map.reserveCapacity(items.count)
            for item in items { map[ts(item)] = item }
            return map.keys.sorted().compactMap { map[$0] }
        }

        let allHrvRmssd = dedupeByTimestamp(bundle.hrvRmssd, ts: \.timestamp)
        let allHrvSdnn = dedupeByTimestamp(bundle.hrvSdnn, ts: \.timestamp)
        let allSpo2 = dedupeByTimestamp(bundle.spo2.filter { $0.isPlausible }, ts: { $0.timestamp })
        let allBreath = dedupeByTimestamp(bundle.breathRate, ts: \.timestamp)
        let allTemp = dedupeByTimestamp(bundle.skinTemp, ts: \.timestamp)
        let allAct = dedupeByTimestamp(bundle.activity, ts: \.timestamp)
        let allTodayExt = dedupeByTimestamp(bundle.todayExt, ts: \.timestamp)
        let allStress = dedupeByTimestamp(bundle.stress, ts: \.timestamp)
        let allRestingHr = dedupeByTimestamp(bundle.restingHr, ts: \.timestamp)
        let allSecHr = dedupeByTimestamp(bundle.secHr, ts: \.timestamp)
        let allWorkoutSummaries = dedupeByTimestamp(bundle.workoutSummaries, ts: \.timestamp)
        let detailByTrackId = Dictionary(bundle.workoutDetails.map { ($0.trackId, $0) }, uniquingKeysWith: { _, latest in latest })
        let recoveryHrByTrackId = Dictionary(bundle.recoveryHr.map { ($0.trackId, $0) }, uniquingKeysWith: { _, latest in latest })
        let allSportEffects = dedupeByTimestamp(bundle.sportEffects, ts: \.timestamp)

        // Group daytime activity, steps, active kcal, native stress, and RHR by local calendar ISO day
        var hrByDayBin5m: [String: [Int: [Double]]] = [:]
        var hrEpochByDayBin5m: [String: [Int: Int64]] = [:]
        var stepsByDayBin5m: [String: [Int: Int]] = [:]
        var stepsTotalByDay: [String: Int] = [:]
        var kcalByDayBin5m: [String: [Int: Double]] = [:]
        var kcalTotalByDay: [String: Int] = [:]
        var stressByDayBin5m: [String: [Int: [Double]]] = [:]
        var stressEpochByDayBin5m: [String: [Int: Int64]] = [:]
        var tempByDayBin5m: [String: [Int: [Double]]] = [:]
        var tempEpochByDayBin5m: [String: [Int: Int64]] = [:]
        var offWristEpochs: Set<Int64> = []
        var rhrByDay: [String: [Double]] = [:]
        var actByDay: [String: [HelioActivityRecord]] = [:]
        var allDayIsos: Set<String> = []

        for act in allAct {
            let iso = isoFor(act.timestamp)
            allDayIsos.insert(iso)
            actByDay[iso, default: []].append(act)
            if !act.isWorn {
                offWristEpochs.insert(act.timestamp)
            }
            let mod = minuteOfDayFor(act.timestamp)
            let bin = min(max(mod / 5, 0), 287)
            if act.isWorn, let hr = act.heartRate {
                hrByDayBin5m[iso, default: [:]][bin, default: []].append(Double(hr))
                hrEpochByDayBin5m[iso, default: [:]][bin] = act.timestamp
            }
            if act.steps > 0 {
                stepsByDayBin5m[iso, default: [:]][bin, default: 0] += Int(act.steps)
                stepsTotalByDay[iso, default: 0] += Int(act.steps)
            }
        }
        for t in allTemp {
            guard !offWristEpochs.contains(t.timestamp),
                  let c = t.plausibleSkinCelsius, (29.5...40.5).contains(c) else { continue }
            let iso = isoFor(t.timestamp)
            allDayIsos.insert(iso)
            let mod = minuteOfDayFor(t.timestamp)
            let bin = min(max(mod / 5, 0), 287)
            tempByDayBin5m[iso, default: [:]][bin, default: []].append(c)
            tempEpochByDayBin5m[iso, default: [:]][bin] = t.timestamp
        }
        for ext in allTodayExt {
            let iso = isoFor(ext.timestamp)
            allDayIsos.insert(iso)
            let mod = minuteOfDayFor(ext.timestamp)
            let bin = min(max(mod / 5, 0), 287)
            if ext.calories > 0 {
                kcalByDayBin5m[iso, default: [:]][bin, default: 0.0] += Double(ext.calories)
                kcalTotalByDay[iso, default: 0] += ext.calories
            }
            if ext.steps > 0, (stepsByDayBin5m[iso]?[bin] ?? 0) == 0 {
                stepsByDayBin5m[iso, default: [:]][bin, default: 0] += ext.steps
                stepsTotalByDay[iso, default: 0] += ext.steps
            }
        }
        for st in allStress {
            let iso = isoFor(st.timestamp)
            allDayIsos.insert(iso)
            let mod = minuteOfDayFor(st.timestamp)
            let bin = min(max(mod / 5, 0), 287)
            stressByDayBin5m[iso, default: [:]][bin, default: []].append(Double(st.stress))
            stressEpochByDayBin5m[iso, default: [:]][bin] = st.timestamp
        }
        for r in allRestingHr {
            let iso = isoFor(r.timestamp)
            allDayIsos.insert(iso)
            rhrByDay[iso, default: []].append(Double(r.rhrBpm))
        }
        // Fold 1 Hz continuous HR (Type 87 / 76) into 5-minute HR bins whenever available
        for sh in allSecHr {
            let iso = isoFor(sh.timestamp)
            allDayIsos.insert(iso)
            let mod = minuteOfDayFor(sh.timestamp)
            let bin = min(max(mod / 5, 0), 287)
            hrByDayBin5m[iso, default: [:]][bin, default: []].append(Double(sh.bpm))
            hrEpochByDayBin5m[iso, default: [:]][bin] = sh.timestamp
        }
        for wk in allWorkoutSummaries {
            allDayIsos.insert(isoFor(wk.timestamp))
        }
        for eff in allSportEffects {
            allDayIsos.insert(isoFor(eff.timestamp))
        }

        // Latest valid main SleepResult per wake-day ISO (plus preserve nap-only SleepResultRecords!)
        var sleepByDay: [String: HelioSleepResultRecord] = [:]
        var napRecordsByDay: [String: [HelioSleepResultRecord]] = [:]
        for sl in bundle.sleepResults {
            let midnight = sl.dayMidnightEpoch(timeZone: timeZone)
            let iso = isoFor(midnight)
            if sl.hasMainSleep && sl.mainSleepEndFixedMin > sl.mainSleepStartMin {
                allDayIsos.insert(iso)
                if let existing = sleepByDay[iso] {
                    if sl.timestamp >= existing.timestamp { sleepByDay[iso] = sl }
                } else {
                    sleepByDay[iso] = sl
                }
            } else if !sl.shortSleeps.isEmpty {
                allDayIsos.insert(iso)
                napRecordsByDay[iso, default: []].append(sl)
            }
        }

        // Register ALL days that carry overnight RMSSD/SDNN/SpO2/Breath/Temp even if sleepResult wasn't in this chunk
        for h in allHrvRmssd { allDayIsos.insert(isoFor(h.timestamp)) }
        for h in allHrvSdnn { allDayIsos.insert(isoFor(h.timestamp)) }
        for s in allSpo2 { allDayIsos.insert(isoFor(s.timestamp)) }
        for b in allBreath { allDayIsos.insert(isoFor(b.timestamp)) }
        for t in allTemp where t.plausibleSkinCelsius != nil { allDayIsos.insert(isoFor(t.timestamp)) }

        // Precompute ALL sleep spans across every day (fresh + persisted known spans) to prevent cross-midnight leaks into D-1!
        var sleepSpanByDay: [String: ClosedRange<Int64>] = knownSleepSpansByDate
        for (iso, sl) in sleepByDay {
            let sEp = sl.resolveEpoch(rawMinutes: sl.mainSleepStartMin, timeZone: timeZone)
            let eEp = sl.resolveEpoch(rawMinutes: sl.mainSleepEndFixedMin, timeZone: timeZone)
            if eEp > sEp {
                sleepSpanByDay[iso] = sEp...eEp
            }
        }
        let allSleepSpans: [ClosedRange<Int64>] = Array(sleepSpanByDay.values)

        func isInsideAnySleep(_ ts: Int64, prePadSeconds: Int64 = 0, postPadSeconds: Int64 = 0) -> Bool {
            allSleepSpans.contains { ts >= ($0.lowerBound - prePadSeconds) && ts <= ($0.upperBound + postPadSeconds) }
        }

        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: profile)
        let maxHr = Double(max(norms.maxHrBpm, 150))
        let bmrPerMin = restingBmrKcalPerMin(profile: profile)
        let wtScale = max(min(profile.weightKg, 160.0), 40.0) / 70.0

        // Run auto-workout detection ONCE across the full continuous `allAct` stream (so midnight-spanning sessions never split!)
        var autoWorkoutsByDay: [String: [EffortEventItem]] = [:]
        if autoWorkoutDetectionEnabled && allAct.count >= 12 {
            let globalRhrHint: Double = {
                let allRhrs = rhrByDay.values.flatMap { $0 }
                if !allRhrs.isEmpty, let med = WhoopPhysiologyEngine.robustMedian(allRhrs) {
                    return min(max(med, 38.0), 90.0)
                }
                return min(max(norms.restingHrExpected, 38.0), 90.0)
            }()
            let crossDayWks = detectAutoWorkoutsAcrossStream(
                allActivities: allAct,
                allSleepSpans: allSleepSpans,
                rhrByDay: rhrByDay,
                fallbackRhr: globalRhrHint,
                maxHr: maxHr,
                profile: profile,
                placementIsBicep: placementIsBicep,
                calendar: cal
            )
            for wk in crossDayWks {
                let wkIso = wk.dateIso ?? isoFor(wk.startEpochSec ?? 0)
                allDayIsos.insert(wkIso)
                autoWorkoutsByDay[wkIso, default: []].append(wk)
            }
        }

        var result: [String: WatchRawDaySnapshot] = [:]

        for iso in allDayIsos.sorted() {
            var snap = WatchRawDaySnapshot(
                dateIso: iso,
                capturedAtEpoch: nowEpoch,
                primaryWearableSourceLabel: "Amazfit Helio Strap"
            )
            snap.latestHelioHealthKitEpoch = nowEpoch

            // 1. Sleep Session + Overnight Vitals
            let resolvedSleepSpan = sleepSpanByDay[iso]
            if let sl = sleepByDay[iso] {
                let sEp = sl.resolveEpoch(rawMinutes: sl.mainSleepStartMin, timeZone: timeZone)
                let eEp = sl.resolveEpoch(rawMinutes: sl.mainSleepEndFixedMin, timeZone: timeZone)

                let mappedStages: [SleepStageBlock] = sl.mainStages.enumerated().compactMap { idx, st in
                    let stS = sl.resolveEpoch(rawMinutes: st.startMin, timeZone: timeZone)
                    let stE = sl.resolveEpoch(rawMinutes: st.stopMin, timeZone: timeZone)
                    guard stE > stS else { return nil }
                    let kind: SleepStageKind = switch st.rawCode {
                    case 5: .deep
                    case 8: .rem
                    case 7: .awake
                    default: .core
                    }
                    return SleepStageBlock(
                        id: "helio_st_\(stS)_\(idx)",
                        stage: kind,
                        startEpochSec: stS,
                        endEpochSec: stE
                    )
                }

                // Fallback to stage-summed durations if firmware omitted summary fields
                var deepMin = sl.deepMinutes
                var remMin = sl.remMinutes
                var lightMin = sl.lightMinutes
                var wakeMin = sl.wakeMinutes
                if deepMin + remMin + lightMin < 60 && !mappedStages.isEmpty {
                    deepMin = Int((mappedStages.filter { $0.stage == .deep }.reduce(0.0) { $0 + Double($1.endEpochSec - $1.startEpochSec) } / 60.0).rounded())
                    remMin = Int((mappedStages.filter { $0.stage == .rem }.reduce(0.0) { $0 + Double($1.endEpochSec - $1.startEpochSec) } / 60.0).rounded())
                    lightMin = Int((mappedStages.filter { $0.stage == .core }.reduce(0.0) { $0 + Double($1.endEpochSec - $1.startEpochSec) } / 60.0).rounded())
                    wakeMin = Int((mappedStages.filter { $0.stage == .awake }.reduce(0.0) { $0 + Double($1.endEpochSec - $1.startEpochSec) } / 60.0).rounded())
                }
                let totalAsleep = deepMin + remMin + lightMin
                if eEp > sEp && totalAsleep >= 60 {
                    let inBedMin = max(Int((eEp - sEp) / 60), totalAsleep + wakeMin)
                    snap.asleepMinutes = totalAsleep
                    snap.inBedMinutes = inBedMin
                    snap.deepMinutes = deepMin
                    snap.remMinutes = remMin
                    snap.coreMinutes = lightMin
                    snap.awakeMinutes = wakeMin

                    // Slice 1-min worn overnight HR from ACTIVITY inside sleep
                    let nightHrPts: [TimedBiometricPoint] = allAct.compactMap { act in
                        guard act.isWorn, act.timestamp >= sEp - 300, act.timestamp <= eEp + 300,
                              let hr = act.heartRate else { return nil }
                        return TimedBiometricPoint(
                            minuteOfDay: minuteOfDayFor(act.timestamp),
                            value: Double(hr),
                            epochSec: act.timestamp
                        )
                    }
                    if !nightHrPts.isEmpty {
                        let meanSleepHr = nightHrPts.map(\.value).reduce(0, +) / Double(nightHrPts.count)
                        snap.sleepingMeanHrBpm = (meanSleepHr * 10.0).rounded() / 10.0
                    } else if (30...130).contains(sl.averageHr) {
                        snap.sleepingMeanHrBpm = Double(sl.averageHr)
                    }

                    // Slice FULL overnight HRV RMSSD (Type 73) / SDNN (Type 78) strictly inside [sEp, eEp]
                    // (excluding off-wrist & .awake stages, using MAD-cleaned arithmetic mean matching Zepp 1:1!)
                    var chosenHrvPts: [TimedBiometricPoint] = []
                    if let nightHrv = computeNocturnalHelioHrv(
                        allRmssd: allHrvRmssd,
                        allSdnn: allHrvSdnn,
                        sleepStart: sEp,
                        sleepEnd: eEp,
                        stages: mappedStages,
                        offWristEpochs: offWristEpochs,
                        minuteOfDayFor: minuteOfDayFor
                    ) {
                        chosenHrvPts = nightHrv.points
                        snap.hrvMs = nightHrv.hrvMs
                        snap.hrvSampleCount = nightHrv.points.count
                        snap.hrvMethodLabel = nightHrv.isRmssd
                            ? "RMSSD · Helio BLE (Histórico directo)"
                            : "SDNN · Helio BLE (Histórico directo)"
                        snap.helioDirectNightHrv5m = nightHrv.points
                    }

                    // Slice FULL overnight SpO₂ (Type 38 + Type 37) inside sleep window
                    let nightSpo2Pts: [TimedBiometricPoint] = allSpo2.compactMap { sp in
                        guard sp.timestamp >= sEp - 900, sp.timestamp <= eEp + 1800 else { return nil }
                        return TimedBiometricPoint(
                            minuteOfDay: minuteOfDayFor(sp.timestamp),
                            value: Double(sp.spo2Pct),
                            epochSec: sp.timestamp
                        )
                    }
                    if !nightSpo2Pts.isEmpty {
                        let meanSpo2 = nightSpo2Pts.map(\.value).reduce(0, +) / Double(nightSpo2Pts.count)
                        snap.spo2Percent = (meanSpo2 * 10.0).rounded() / 10.0
                    }

                    // Slice FULL overnight Respiratory Rate (Type 56) inside sleep window
                    let nightRespPts: [TimedBiometricPoint] = allBreath.compactMap { br in
                        guard br.timestamp >= sEp - 900, br.timestamp <= eEp + 1800 else { return nil }
                        return TimedBiometricPoint(
                            minuteOfDay: minuteOfDayFor(br.timestamp),
                            value: Double(br.breathRateRpm),
                            epochSec: br.timestamp
                        )
                    }
                    if !nightRespPts.isEmpty {
                        let meanResp = nightRespPts.map(\.value).reduce(0, +) / Double(nightRespPts.count)
                        snap.respRateRpm = (meanResp * 10.0).rounded() / 10.0
                    }

                    // Slice nocturnal Skin Temperature (Type 46) across the full sleep session [sEp...eEp] using
                    // worn asleep readings (>= 30 min) + MAD-cleaned mean — matching Zepp & OpenStrap 1:1!
                    if let nightTemp = computeNocturnalHelioSkinTemp(
                        allTemp: allTemp,
                        sleepStart: sEp,
                        sleepEnd: eEp,
                        stages: mappedStages,
                        offWristEpochs: offWristEpochs
                    ) {
                        snap.wristTempAbsoluteC = nightTemp.meanC
                        snap.wristTempSampleCount = nightTemp.sampleCount
                        snap.wristTempSourceIsHelio = true
                    }

                    let latencyMin: Int? = {
                        let diff = sl.mainSleepStartMin - sl.onBedMin
                        return (0...180).contains(diff) ? diff : nil
                    }()
                    let effPct = inBedMin > 0 ? min(max(Int((Double(totalAsleep) / Double(inBedMin) * 100.0).rounded()), 1), 100) : nil
                    let continuityPct: Int? = {
                        guard !mappedStages.isEmpty else { return nil }
                        let hasExplicitAwake = mappedStages.contains { $0.stage == .awake }
                        if !hasExplicitAwake && wakeMin >= 4 {
                            return max(25, min(100, 100 - Int((Double(wakeMin) * 0.75).rounded())))
                        }
                        return WhoopPhysiologyEngine.computeSleepContinuity(
                            stages: mappedStages,
                            awakeMinutes: wakeMin
                        ).continuityPct
                    }()

                    // Honest HR Dip % against worn awake daytime Helio HR (excluding ALL sleep spans ±30 min!)
                    let hrDipPct: Double? = {
                        guard let sleepHr = snap.sleepingMeanHrBpm, sleepHr > 25.0 else { return nil }
                        let awakeHrs: [Double] = (actByDay[iso] ?? []).compactMap { act in
                            guard act.isWorn, !isInsideAnySleep(act.timestamp, prePadSeconds: 1800, postPadSeconds: 1800),
                                  let h = act.heartRate, (42...135).contains(h) else { return nil }
                            return Double(h)
                        }
                        guard awakeHrs.count >= 12,
                              let dayHr = WhoopPhysiologyEngine.robustMedian(awakeHrs),
                              dayHr > 35.0 else { return nil }
                        return AppleHealthExportImporter.round1(max(-10.0, min(40.0, (dayHr - sleepHr) / dayHr * 100.0)))
                    }()

                    let slopeRes = WhoopPhysiologyEngine.computeNocturnalRecoverySlope(
                        hrSamples: nightHrPts,
                        sleepStartEpoch: sEp,
                        sleepEndEpoch: eEp,
                        calendar: cal
                    )

                    let sDate = Date(timeIntervalSince1970: TimeInterval(sEp))
                    let sc = cal.dateComponents([.day, .month, .year, .hour, .minute], from: sDate)
                    let startDtFmt = String(
                        format: "%02d/%02d/%02d a las %02d:%02d",
                        sc.day ?? 1, sc.month ?? 1, (sc.year ?? 2026) % 100, sc.hour ?? 0, sc.minute ?? 0
                    )
                    snap.sleepSession = SleepSessionDetail(
                        startEpochSec: sEp,
                        endEpochSec: eEp,
                        startTimeLabel: hhmmFor(sEp),
                        endTimeLabel: hhmmFor(eEp),
                        startDateTimeLabel: startDtFmt,
                        sourceName: "Amazfit Helio Strap",
                        awakeSeconds: wakeMin * 60,
                        remSeconds: remMin * 60,
                        coreSeconds: lightMin * 60,
                        deepSeconds: deepMin * 60,
                        latencyMinutes: latencyMin,
                        efficiencyPct: effPct,
                        hrDipPct: hrDipPct,
                        continuityPct: continuityPct,
                        stages: mappedStages,
                        sleepHrSamples: nightHrPts,
                        sleepHrvSamples: chosenHrvPts,
                        sleepRespSamples: nightRespPts,
                        sleepSpo2Samples: nightSpo2Pts,
                        recoverySlopeBpmPerHour: slopeRes?.slopeBpmPerHour,
                        nadirMinuteOfDay: slopeRes?.nadirMinuteOfDay,
                        sleepHrSourceLabel: !nightHrPts.isEmpty ? "Amazfit Helio Strap" : nil,
                        sleepHrvSourceLabel: !chosenHrvPts.isEmpty ? "Amazfit Helio Strap" : nil,
                        sleepRespSourceLabel: !nightRespPts.isEmpty ? "Amazfit Helio Strap" : nil,
                        sleepSpo2SourceLabel: !nightSpo2Pts.isEmpty ? "Amazfit Helio Strap" : nil
                    )

                    if !sl.shortSleeps.isEmpty {
                        snap.healthKitNaps = sl.shortSleeps.compactMap { n in
                            let ns = sl.resolveEpoch(rawMinutes: n.startMin, timeZone: timeZone)
                            let ne = sl.resolveEpoch(rawMinutes: n.stopMin, timeZone: timeZone)
                            // Per Zepp spec: ignore naps that overlap main sleep!
                            guard ne > ns, n.lengthMin >= 15, (ne <= sEp || ns >= eEp) else { return nil }
                            return WatchRawNapSpan(
                                startEpochSec: ns,
                                endEpochSec: ne,
                                asleepMinutes: n.lengthMin,
                                sourceName: "Amazfit Helio Strap"
                            )
                        }
                    }
                }
            } else {
                // Incremental sync where `sleepResult` was already cursor-advanced in an earlier sync:
                // STILL slice overnight HRV, SpO₂, Resp, Skin Temp against `knownSleepSpansByDate[iso]` (or nocturnal window 21:00–11:00)
                // so zero nocturnal vitals are ever dropped or leaked into `daytimeHrvSamples`!
                if let napRecs = napRecordsByDay[iso], !napRecs.isEmpty {
                    snap.healthKitNaps = napRecs.flatMap { sl in
                        sl.shortSleeps.compactMap { n -> WatchRawNapSpan? in
                            let ns = sl.resolveEpoch(rawMinutes: n.startMin, timeZone: timeZone)
                            let ne = sl.resolveEpoch(rawMinutes: n.stopMin, timeZone: timeZone)
                            guard ne > ns, n.lengthMin >= 15 else { return nil }
                            return WatchRawNapSpan(startEpochSec: ns, endEpochSec: ne, asleepMinutes: n.lengthMin, sourceName: "Amazfit Helio Strap")
                        }
                    }
                }

                let nightWindow: ClosedRange<Int64>? = {
                    if let sp = resolvedSleepSpan {
                        return (sp.lowerBound - 900)...(sp.upperBound + 1800)
                    }
                    if let dayStart = AppFormatters.parseIsoDay(iso, calendar: cal) {
                        let mid = Int64(dayStart.timeIntervalSince1970)
                        return (mid - 3 * 3600)...(mid + 11 * 3600)
                    }
                    return nil
                }()

                if let sp = resolvedSleepSpan {
                    // Incremental HRV strictly inside `[sp.lowerBound, sp.upperBound]` (ZERO post-wake +30m awake tail!).
                    // Persist bins into `helioDirectNightHrv5m` always, and ONLY set headline `snap.hrvMs` when >= 6
                    // sleeping samples exist so a 1–5 point incremental edge never replaces a full night!
                    if let incHrv = computeNocturnalHelioHrv(
                        allRmssd: allHrvRmssd,
                        allSdnn: allHrvSdnn,
                        sleepStart: sp.lowerBound,
                        sleepEnd: sp.upperBound,
                        stages: [],
                        offWristEpochs: offWristEpochs,
                        minuteOfDayFor: minuteOfDayFor
                    ) {
                        snap.helioDirectNightHrv5m = incHrv.points
                        if incHrv.points.count >= 6 {
                            snap.hrvMs = incHrv.hrvMs
                            snap.hrvSampleCount = incHrv.points.count
                            snap.hrvMethodLabel = incHrv.isRmssd
                                ? "RMSSD · Helio BLE (Histórico directo)"
                                : "SDNN · Helio BLE (Histórico directo)"
                        }
                    }
                } else if let dayStart = AppFormatters.parseIsoDay(iso, calendar: cal) {
                    // Sleep span not synced yet: stage nocturnal 22:00–09:00 readings ONLY into `helioDirectNightHrv5m`
                    // (for exact slicing once `sleepResult` arrives) — NEVER set a bogus 21:00–11:00 awake headline `hrvMs`!
                    let mid = Int64(dayStart.timeIntervalSince1970)
                    let stageWin = (mid - 2 * 3600)...(mid + 9 * 3600)
                    let stagedRmssd: [TimedBiometricPoint] = allHrvRmssd.compactMap { h in
                        guard stageWin.contains(h.timestamp), !offWristEpochs.contains(h.timestamp) else { return nil }
                        return TimedBiometricPoint(minuteOfDay: minuteOfDayFor(h.timestamp), value: Double(h.rmssdMs), epochSec: h.timestamp)
                    }
                    let stagedSdnn: [TimedBiometricPoint] = stagedRmssd.isEmpty ? allHrvSdnn.compactMap { h in
                        guard stageWin.contains(h.timestamp), !offWristEpochs.contains(h.timestamp) else { return nil }
                        return TimedBiometricPoint(minuteOfDay: minuteOfDayFor(h.timestamp), value: (h.sdnnMs * 10.0).rounded() / 10.0, epochSec: h.timestamp)
                    } : []
                    let staged = !stagedRmssd.isEmpty ? stagedRmssd : stagedSdnn
                    if !staged.isEmpty {
                        snap.helioDirectNightHrv5m = staged
                    }
                }

                if let nw = nightWindow {
                    let incSpo2 = allSpo2.filter { nw.contains($0.timestamp) }
                    if !incSpo2.isEmpty {
                        let meanSpo2 = Double(incSpo2.map(\.spo2Pct).reduce(0, +)) / Double(incSpo2.count)
                        snap.spo2Percent = (meanSpo2 * 10.0).rounded() / 10.0
                    }

                    let incResp = allBreath.filter { nw.contains($0.timestamp) }
                    if !incResp.isEmpty {
                        let meanResp = Double(incResp.map(\.breathRateRpm).reduce(0, +)) / Double(incResp.count)
                        snap.respRateRpm = (meanResp * 10.0).rounded() / 10.0
                    }

                    // ONLY compute incremental nocturnal skin temp when an explicit sleep span exists AND >= 30 worn
                    // minutes are present (NEVER fall back to 21:00–11:00 awake wrist temps, which are ~1.2 °C colder!).
                    // Compact 5-min `helioDirectNightTemp5m` below still persists every synced bin for lossless unioning!
                    if let sp = resolvedSleepSpan,
                       let incTemp = computeNocturnalHelioSkinTemp(
                            allTemp: allTemp,
                            sleepStart: sp.lowerBound,
                            sleepEnd: sp.upperBound,
                            stages: [],
                            offWristEpochs: offWristEpochs
                       ) {
                        snap.wristTempAbsoluteC = incTemp.meanC
                        snap.wristTempSampleCount = incTemp.sampleCount
                        snap.wristTempSourceIsHelio = true
                    }
                }
            }

            // Daytime spot SpO₂ fallback (Type 37) when no overnight SpO₂ was recorded for this day
            if snap.spo2Percent == nil {
                let daySpo2 = allSpo2.filter { isoFor($0.timestamp) == iso }
                if !daySpo2.isEmpty {
                    let meanSpo2 = Double(daySpo2.map(\.spo2Pct).reduce(0, +)) / Double(daySpo2.count)
                    snap.spo2Percent = (meanSpo2 * 10.0).rounded() / 10.0
                }
            }

            // 2. Resting HR (explicit strap RHR > sleeping HR 10th percentile)
            if let rhrs = rhrByDay[iso], !rhrs.isEmpty {
                let med = WhoopPhysiologyEngine.robustMedian(rhrs) ?? rhrs.last!
                snap.restingHrBpm = (med * 10.0).rounded() / 10.0
            } else if let hrPts = snap.sleepSession?.sleepHrSamples, hrPts.count >= 12 {
                let sorted = hrPts.map(\.value).sorted()
                let p10 = sorted[max(0, Int(Double(sorted.count) * 0.10))]
                snap.restingHrBpm = (p10 * 10.0).rounded() / 10.0
            }
            let rhrRef = min(max(snap.restingHrBpm ?? norms.restingHrExpected, 38.0), 90.0)

            // 3. Compact 5-minute intraday HR, native Stress (type 19), steps, and active kcal (per-bin Keytel + step fallback!)
            if let dayBins = hrByDayBin5m[iso], !dayBins.isEmpty {
                snap.intradayHr5m = dayBins.keys.sorted().compactMap { bin in
                    guard let vals = dayBins[bin], !vals.isEmpty else { return nil }
                    let mean = vals.reduce(0, +) / Double(vals.count)
                    return TimedBiometricPoint(
                        minuteOfDay: bin * 5,
                        value: (mean * 10.0).rounded() / 10.0,
                        epochSec: hrEpochByDayBin5m[iso]?[bin]
                    )
                }
            }
            if let sBins = stressByDayBin5m[iso], !sBins.isEmpty {
                snap.helioDirectStress5m = sBins.keys.sorted().compactMap { bin in
                    guard let vals = sBins[bin], !vals.isEmpty else { return nil }
                    let mean = vals.reduce(0, +) / Double(vals.count)
                    return TimedBiometricPoint(
                        minuteOfDay: bin * 5,
                        value: min(max(mean.rounded(), 1.0), 100.0),
                        epochSec: stressEpochByDayBin5m[iso]?[bin]
                    )
                }
            }
            if let tBins = tempByDayBin5m[iso], !tBins.isEmpty {
                snap.helioDirectNightTemp5m = tBins.keys.sorted().compactMap { bin in
                    guard let vals = tBins[bin], !vals.isEmpty else { return nil }
                    let mean = vals.reduce(0, +) / Double(vals.count)
                    return TimedBiometricPoint(
                        minuteOfDay: bin * 5,
                        value: (mean * 100.0).rounded() / 100.0,
                        epochSec: tempEpochByDayBin5m[iso]?[bin]
                    )
                }
            }
            if let sBins = stepsByDayBin5m[iso], !sBins.isEmpty {
                snap.stepBuckets5m = sBins
            }
            if let stTotal = stepsTotalByDay[iso], stTotal > 0 {
                snap.stepsCount = stTotal
            }

            // Active kcal: preserve Type 88 bins where available AND fill uncovered awake bins with honest unclamped Keytel + step floor!
            var mergedKcalBins: [Int: Double] = kcalByDayBin5m[iso] ?? [:]
            if let dayActs = actByDay[iso], !dayActs.isEmpty {
                var estByBin: [Int: Double] = [:]
                for act in dayActs {
                    if isInsideAnySleep(act.timestamp) { continue }
                    let bin = min(max(minuteOfDayFor(act.timestamp) / 5, 0), 287)
                    if (mergedKcalBins[bin] ?? 0.0) > 0.0 { continue }
                    let stepKcal = Double(act.steps) * 0.038 * wtScale
                    let hasMove = act.steps >= 5 || act.intensity >= 16
                    var hrNetKcal = 0.0
                    if act.isWorn, let hr = act.heartRate {
                        let hrD = Double(hr)
                        if hasMove || hrD >= rhrRef + 22.0 {
                            let gross = rawKeytelGrossKcalPerMin(hrBpm: hrD, profile: profile)
                            let scale = hasMove ? 0.92 : 0.40
                            hrNetKcal = max(0.0, (gross - bmrPerMin) * scale)
                        }
                    }
                    let minuteActiveKcal = max(hrNetKcal, act.steps >= 10 ? stepKcal : 0.0)
                    if minuteActiveKcal > 0.05 {
                        estByBin[bin, default: 0.0] += minuteActiveKcal
                    }
                }
                for (bin, kc) in estByBin {
                    mergedKcalBins[bin] = max(mergedKcalBins[bin] ?? 0.0, (kc * 10.0).rounded() / 10.0)
                }
            }
            let totalActiveKcal = mergedKcalBins.values.reduce(0.0, +)
            if totalActiveKcal >= 10.0 {
                snap.activeKcalBuckets5m = mergedKcalBins
                snap.activeKcal = max(kcalTotalByDay[iso] ?? 0, Int(totalActiveKcal.rounded()))
            }

            // 4. Native GDSP Workouts (Types 5 + 6 + 59 + 70 with 1 Hz HR & 180s recovery tail) + Auto-detected fallback!
            let dayNativeSummaries = allWorkoutSummaries.filter { isoFor($0.timestamp) == iso }
            var nativeWks: [EffortEventItem] = []
            for wsRec in dayNativeSummaries {
                let startEp = wsRec.timestamp
                let activeSec = max(wsRec.exerciseTimeSec ?? wsRec.totalTimeSec ?? 60, 60)
                let totalSec = max(wsRec.totalTimeSec ?? activeSec, activeSec)
                let endEp = startEp + Int64(totalSec)
                let durMin = max(Int((Double(activeSec) / 60.0).rounded()), 1)

                // Gather 1 Hz HR from Type 6 (SPORT_DETAIL), splitting active vs 180s post-workout recovery tail
                let detail = detailByTrackId[startEp]
                let raw1HzAll = detail?.heartRateSamples ?? []
                let active1Hz = raw1HzAll.filter { $0.epochSec <= endEp }
                let tail1Hz = raw1HzAll.filter { $0.epochSec > endEp && $0.epochSec <= endEp + 300 }

                var zoneSec6 = [0, 0, 0, 0, 0, 0]
                if active1Hz.count >= 2 {
                    for idx in 0..<active1Hz.count {
                        let s = active1Hz[idx]
                        let dt = (idx + 1 < active1Hz.count) ? min(max(Int(active1Hz[idx + 1].epochSec - s.epochSec), 1), 15) : 1
                        let z = DualSensorFusionEngine.karvonenZoneIndex(bpm: Double(s.bpm), rhrRef: rhrRef, maxHr: maxHr)
                        zoneSec6[min(max(z, 0), 5)] += dt
                    }
                } else {
                    // Fallback to minute-level activity HR inside workout window when Type 6 wasn't available
                    let minActs = (actByDay[iso] ?? []).filter { $0.isWorn && $0.timestamp >= startEp && $0.timestamp <= endEp && $0.heartRate != nil }
                    for act in minActs {
                        if let h = act.heartRate {
                            let z = DualSensorFusionEngine.karvonenZoneIndex(bpm: Double(h), rhrRef: rhrRef, maxHr: maxHr)
                            zoneSec6[min(max(z, 0), 5)] += 60
                        }
                    }
                }
                let hasZones = zoneSec6.reduce(0, +) > 0
                let zoneMin6 = hasZones ? zoneSec6.map { Int((Double($0) / 60.0).rounded()) } : nil

                // Downsample 1 Hz HR to <= 240 points preserving local min/max extrema for peak-anchored HRR!
                let activeHrPts: [TimedBiometricPoint] = HelioLiveWorkoutController.downsamplePreservingExtrema(
                    samples: active1Hz.map { (epoch: $0.epochSec, bpm: $0.bpm) },
                    maxPoints: 240,
                    calendar: cal
                )
                var postPts: [TimedBiometricPoint] = tail1Hz.map { s in
                    TimedBiometricPoint(minuteOfDay: minuteOfDayFor(s.epochSec), value: Double(s.bpm), epochSec: s.epochSec)
                }
                if postPts.isEmpty, let recHr = recoveryHrByTrackId[startEp], !recHr.hrSamplesBpm.isEmpty {
                    postPts = recHr.hrSamplesBpm.enumerated().map { idx, bpm in
                        let ep = endEp + Int64(idx)
                        return TimedBiometricPoint(minuteOfDay: minuteOfDayFor(ep), value: Double(bpm), epochSec: ep)
                    }
                }

                let avgHrVal = wsRec.averageHr
                    ?? (!active1Hz.isEmpty ? Int((Double(active1Hz.map(\.bpm).reduce(0, +)) / Double(active1Hz.count)).rounded()) : 0)
                let minHrVal = wsRec.minHr ?? active1Hz.map(\.bpm).min()
                let maxHrVal = wsRec.maxHr ?? active1Hz.map(\.bpm).max()
                let kcalVal = wsRec.calories ?? (avgHrVal >= 50 ? DualSensorFusionEngine.estimateKeytelKcal(avgHr: Double(avgHrVal), durationMin: Double(activeSec) / 60.0, profile: profile) : durMin * 5)

                let wsStrain = WhoopPhysiologyEngine.computeWorkoutStrain(
                    durationMin: durMin,
                    kcal: kcalVal,
                    avgHrBpm: avgHrVal,
                    rhrBpm: rhrRef,
                    maxHrBpm: maxHr,
                    banisterB: profile.sex.banisterB,
                    hrSamples: activeHrPts,
                    hrZoneSeconds6: hasZones ? zoneSec6 : nil
                )
                let peakHrr = WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
                    workoutHrSamples: activeHrPts,
                    postWorkoutHrSamples: postPts,
                    workoutEndEpochSec: endEp,
                    rhrBpm: rhrRef,
                    maxHrBpm: maxHr
                )

                let meta = wsRec.spanishTitleAndCategory
                let item = EffortEventItem(
                    id: "helio_gdsp_wk_\(iso)_\(startEp)",
                    title: meta.title,
                    timeRange: "\(hhmmFor(startEp)) – \(hhmmFor(endEp))",
                    durationMin: durMin,
                    avgHrBpm: avgHrVal,
                    strainScore: wsStrain.strain21,
                    strainPct: wsStrain.strainPct,
                    categoryLabel: meta.category,
                    kcal: kcalVal,
                    dateIso: iso,
                    startEpochSec: startEp,
                    hrZoneMinutes6: zoneMin6,
                    hrRecovery1MinBpm: peakHrr?.hrr1MinBpm,
                    activeDurationSec: activeSec,
                    totalDurationSec: totalSec,
                    minHrBpm: minHrVal,
                    maxHrBpm: maxHrVal,
                    sourceName: "Amazfit Helio Strap",
                    hrZoneSeconds6: hasZones ? zoneSec6 : nil,
                    hrSamples: activeHrPts.isEmpty ? nil : activeHrPts,
                    hrRecovery2MinBpm: peakHrr?.hrr2MinBpm,
                    hrRecoveryPeakHrBpm: peakHrr?.peakHrBpm,
                    hrRecoveryAfter1MinBpm: peakHrr?.hrAt1MinBpm,
                    hrRecoveryPeakEpochSec: peakHrr?.peakEpochSec
                )
                nativeWks.append(item)
            }

            // Deduplicate native GDSP workouts (including near-duplicate Type 5 summaries) + auto-detected workouts
            let autoWks = autoWorkoutsByDay[iso] ?? []
            let combinedWks = WatchRawDaySnapshot.deduplicateWorkouts(nativeWks + autoWks)
            if !combinedWks.isEmpty {
                snap.workouts = combinedWks
                if let bestHrr = combinedWks.compactMap(\.hrRecovery1MinBpm).max() {
                    snap.hrRecoveryBpm = bestHrr
                }
                var wkZoneSec6 = [0, 0, 0, 0, 0, 0]
                for wk in combinedWks {
                    if let z6 = wk.hrZoneSeconds6, z6.count >= 6 {
                        for idx in 0..<6 { wkZoneSec6[idx] += z6[idx] }
                    } else if let m6 = wk.hrZoneMinutes6, m6.count >= 6 {
                        for idx in 0..<6 { wkZoneSec6[idx] += m6[idx] * 60 }
                    }
                }
                let z0Min = Int((Double(wkZoneSec6[0]) / 60.0).rounded())
                if z0Min > 0 { snap.hrZone0Minutes = z0Min }
                let z1to5 = (1...5).map { Int((Double(wkZoneSec6[$0]) / 60.0).rounded()) }
                if z1to5.reduce(0, +) > 0 { snap.hrZoneMinutes = z1to5 }
            }

            // Native strap VO₂max from SportEffect (Type 59) or WorkoutSummary (Type 5)
            let dayVo2Candidates: [Double] = allSportEffects
                .filter { isoFor($0.timestamp) == iso }
                .compactMap(\.vo2max)
                + dayNativeSummaries.compactMap { $0.vo2max.map(Double.init) }
            if let validVo2 = dayVo2Candidates.last(where: { (15.0...90.0).contains($0) }) {
                snap.vo2MaxMlKgMin = (validVo2 * 10.0).rounded() / 10.0
            }

            let todayIsoKey = isoFor(Int64(nowEpoch))
            let nowHour = cal.component(.hour, from: Date(timeIntervalSince1970: nowEpoch))
            let prevDayHasSleep: Bool = {
                guard let dayDt = AppFormatters.parseIsoDay(iso, calendar: cal),
                      let prevDt = cal.date(byAdding: .day, value: -1, to: dayDt) else { return false }
                return sleepSpanByDay[AppFormatters.isoDayString(from: prevDt, calendar: cal)] != nil
            }()
            // When the user is currently awake past midnight (00:00–05:59) before today's sleep has started,
            // retain pre-sleep awake readings so Day D-1's waking day doesn't truncate at 00:00.
            let isLivePreSleepMadrugada = (resolvedSleepSpan == nil && iso == todayIsoKey && nowHour < 6 && prevDayHasSleep)

            // 5. Awake daytime HRV samples strictly outside ALL sleep spans AND outside unrecorded nocturnal hours (22:00–08:30)
            //    Check Type 73 RMSSD first; if empty for daytime hours, fall back cleanly to Type 78 SDNN so daytime HRV is never lost!
            func isAllowedAwakeHrvTimestamp(_ ts: Int64) -> Int? {
                guard isoFor(ts) == iso else { return nil }
                if isInsideAnySleep(ts, prePadSeconds: 300, postPadSeconds: 300) { return nil }
                let mod = minuteOfDayFor(ts)
                let hrOfDay = mod / 60
                if resolvedSleepSpan == nil {
                    let keepLivePostMidnight = isLivePreSleepMadrugada && hrOfDay < 6
                    if !keepLivePostMidnight && (hrOfDay >= 22 || hrOfDay < 8 || (hrOfDay == 8 && (mod % 60) < 30)) {
                        return nil
                    }
                }
                return mod
            }
            let dayAwakeRmssd: [TimedBiometricPoint] = allHrvRmssd.compactMap { h in
                guard let mod = isAllowedAwakeHrvTimestamp(h.timestamp) else { return nil }
                return TimedBiometricPoint(minuteOfDay: mod, value: Double(h.rmssdMs), epochSec: h.timestamp)
            }
            let dayAwakeHrv: [TimedBiometricPoint] = !dayAwakeRmssd.isEmpty ? dayAwakeRmssd : allHrvSdnn.compactMap { h in
                guard let mod = isAllowedAwakeHrvTimestamp(h.timestamp) else { return nil }
                return TimedBiometricPoint(minuteOfDay: mod, value: (h.sdnnMs * 10.0).rounded() / 10.0, epochSec: h.timestamp)
            }
            if !dayAwakeHrv.isEmpty {
                snap.daytimeHrvSamples = dayAwakeHrv
            }

            // 6. Awake daytime SpO₂ (Type 37 punctual — retain late-night awake readings for cross-midnight D-1 waking day!)
            //    & Respiratory Rate strictly outside sleep spans (-15m pre-bed / +30m post-wake matching night slice)
            let dayAwakeSpo2: [TimedBiometricPoint] = allSpo2.compactMap { s in
                guard !s.isSleepSample, isoFor(s.timestamp) == iso, (60...100).contains(s.spo2Pct) else { return nil }
                if isInsideAnySleep(s.timestamp, prePadSeconds: 900, postPadSeconds: 1800) { return nil }
                let mod = minuteOfDayFor(s.timestamp)
                return TimedBiometricPoint(minuteOfDay: mod, value: Double(s.spo2Pct), epochSec: s.timestamp)
            }
            if !dayAwakeSpo2.isEmpty {
                snap.daytimeSpo2Samples = dayAwakeSpo2
            }

            let dayAwakeResp: [TimedBiometricPoint] = allBreath.compactMap { b in
                guard isoFor(b.timestamp) == iso, (5...45).contains(b.breathRateRpm) else { return nil }
                if isInsideAnySleep(b.timestamp, prePadSeconds: 900, postPadSeconds: 1800) { return nil }
                let mod = minuteOfDayFor(b.timestamp)
                let hrOfDay = mod / 60
                if resolvedSleepSpan == nil {
                    let keepLivePostMidnight = isLivePreSleepMadrugada && hrOfDay < 6
                    if !keepLivePostMidnight && (hrOfDay >= 22 || hrOfDay < 8) { return nil }
                }
                return TimedBiometricPoint(minuteOfDay: mod, value: Double(b.breathRateRpm), epochSec: b.timestamp)
            }
            if !dayAwakeResp.isEmpty {
                snap.daytimeRespSamples = dayAwakeResp
            }

            if snap.hasAnyTelemetry || !snap.helioDirectNightHrv5m.isEmpty {
                result[iso] = snap
            }
        }

        return result
    }

    /// Detects genuine physical workouts (`>= 12 min` sustained elevated HR with movement confirmation)
    /// across the continuous multi-day `allActivities` stream (no midnight splitting!), computing 6 Karvonen zones,
    /// sex-calibrated Banister Strain, Keytel kcal, and peak-anchored Heart Rate Recovery (HRR).
    static func detectAutoWorkoutsAcrossStream(
        allActivities: [HelioActivityRecord],
        allSleepSpans: [ClosedRange<Int64>],
        rhrByDay: [String: [Double]],
        fallbackRhr: Double,
        maxHr: Double,
        profile: UserPhysiologyProfile,
        placementIsBicep: Bool,
        calendar: Calendar
    ) -> [EffortEventItem] {
        func isSleeping(_ ts: Int64) -> Bool {
            allSleepSpans.contains { $0.contains(ts) }
        }
        let sorted = allActivities
            .filter { act in
                guard act.isWorn, !isSleeping(act.timestamp) else { return false }
                return act.heartRate != nil
            }
            .sorted { $0.timestamp < $1.timestamp }
        guard sorted.count >= 12 else { return [] }

        let hrrReserveBase = max(maxHr - fallbackRhr, 45.0)
        let hrEnterThr = max(fallbackRhr + 0.44 * hrrReserveBase, 105.0)
        let hrStayThr = max(fallbackRhr + 0.34 * hrrReserveBase, 96.0)

        var bouts: [[HelioActivityRecord]] = []
        var cur: [HelioActivityRecord] = []
        var lowGapMinutes = 0

        for act in sorted {
            let hr = Double(act.heartRate ?? 0)
            let isGapTooLong = cur.last.map { (act.timestamp - $0.timestamp) > 360 } ?? false
            if isGapTooLong {
                while let last = cur.last, Double(last.heartRate ?? 0) < hrStayThr { cur.removeLast() }
                if cur.count >= 12 { bouts.append(cur) }
                cur = []
                lowGapMinutes = 0
            }
            if cur.isEmpty {
                if hr >= hrEnterThr {
                    cur.append(act)
                    lowGapMinutes = 0
                }
            } else {
                if hr >= hrStayThr {
                    cur.append(act)
                    lowGapMinutes = 0
                } else {
                    lowGapMinutes += 1
                    // Allow up to 5 min rest between heavy strength sets (trimmed if bout ends without another peak!)
                    if lowGapMinutes <= 5 {
                        cur.append(act)
                    } else {
                        while let last = cur.last, Double(last.heartRate ?? 0) < hrStayThr {
                            cur.removeLast()
                        }
                        if cur.count >= 12 { bouts.append(cur) }
                        cur = []
                        lowGapMinutes = 0
                    }
                }
            }
        }
        while let last = cur.last, Double(last.heartRate ?? 0) < hrStayThr {
            cur.removeLast()
        }
        if cur.count >= 12 { bouts.append(cur) }
        guard !bouts.isEmpty else { return [] }

        var detected: [EffortEventItem] = []
        for bout in bouts {
            guard let first = bout.first, let last = bout.last else { continue }
            let startEp = first.timestamp
            let endEp = last.timestamp + 60
            let startDate = Date(timeIntervalSince1970: TimeInterval(startEp))
            let iso = AppFormatters.isoDayString(from: startDate, calendar: calendar)
            let rhrRef: Double = {
                if let vals = rhrByDay[iso], let med = WhoopPhysiologyEngine.robustMedian(vals) {
                    return min(max(med, 38.0), 90.0)
                }
                return fallbackRhr
            }()
            let hrrReserve = max(maxHr - rhrRef, 45.0)

            let durMin = max(Int((endEp - startEp) / 60), bout.count)
            guard durMin >= 12 else { continue }

            let hrs = bout.compactMap { $0.heartRate.map(Double.init) }
            guard hrs.count >= 10 else { continue }
            let meanHr = hrs.reduce(0.0, +) / Double(hrs.count)
            let minHr = Int((hrs.min() ?? meanHr).rounded())
            let maxHrBout = Int((hrs.max() ?? meanHr).rounded())
            let totalSteps = bout.reduce(0) { $0 + Int($1.steps) }
            let stepsPerMin = Double(totalSteps) / Double(max(durMin, 1))
            let activeIntensityMins = bout.filter { $0.intensity >= 20 || $0.steps >= 10 }.count
            let activeIntensityFrac = Double(activeIntensityMins) / Double(max(bout.count, 1))
            let highCardioMins = hrs.filter { $0 >= rhrRef + 0.58 * hrrReserve }.count
            let sustainedZone2Mins = hrs.filter { $0 >= rhrRef + 0.50 * hrrReserve }.count

            // Rate-based sedentary anti-false-positive guard:
            // - Rejects 30-min nervous desk stress (e.g. 45 total steps = 1.5 spm, 0% active intensity).
            // - Accepts genuine walking/running/strength (stepsPerMin >= rate floor OR activeIntensityFrac >= 0.35).
            // - Accepts stationary Zone-2+ cycling on bicep (sustainedZone2Mins >= 12 on bicep) or high cardio (highCardioMins >= 8).
            let minSpm: Double = placementIsBicep ? 3.5 : 8.0
            let isGenuineMovement = (stepsPerMin >= minSpm) || (activeIntensityFrac >= 0.35 && activeIntensityMins >= 5)
            let isUnmistakableStationaryCardio = (highCardioMins >= 8 && maxHrBout >= Int((rhrRef + 0.65 * hrrReserve).rounded()))
                || (placementIsBicep && sustainedZone2Mins >= 12 && meanHr >= rhrRef + 0.52 * hrrReserve)
            if !isGenuineMovement && !isUnmistakableStationaryCardio {
                continue
            }

            var zoneSec6 = [0, 0, 0, 0, 0, 0]
            var hrPts: [TimedBiometricPoint] = []
            hrPts.reserveCapacity(bout.count)
            for idx in 0..<bout.count {
                let act = bout[idx]
                guard let h = act.heartRate else { continue }
                let dtSec: Int = {
                    if idx + 1 < bout.count {
                        return min(max(Int(bout[idx + 1].timestamp - act.timestamp), 30), 120)
                    }
                    return 60
                }()
                let z = DualSensorFusionEngine.karvonenZoneIndex(bpm: Double(h), rhrRef: rhrRef, maxHr: maxHr)
                zoneSec6[min(max(z, 0), 5)] += dtSec
                let comps = calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(act.timestamp)))
                let mod = ((comps.hour ?? 0) * 60 + (comps.minute ?? 0)) % 1440
                hrPts.append(TimedBiometricPoint(minuteOfDay: mod, value: Double(h), epochSec: act.timestamp))
            }
            let zoneMin6 = zoneSec6.map { Int((Double($0) / 60.0).rounded()) }

            // Gather post-bout 1-min worn HR samples (up to 6 min after end) for peak-anchored HRR
            let postPts: [TimedBiometricPoint] = allActivities.compactMap { act in
                guard act.isWorn, act.timestamp > last.timestamp, act.timestamp <= endEp + 360,
                      let h = act.heartRate else { return nil }
                let comps = calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(act.timestamp)))
                let mod = ((comps.hour ?? 0) * 60 + (comps.minute ?? 0)) % 1440
                return TimedBiometricPoint(minuteOfDay: mod, value: Double(h), epochSec: act.timestamp)
            }
            let peakHrr = WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
                workoutHrSamples: hrPts,
                postWorkoutHrSamples: postPts,
                workoutEndEpochSec: endEp,
                rhrBpm: rhrRef,
                maxHrBpm: maxHr
            )

            let estKcal = DualSensorFusionEngine.estimateKeytelKcal(avgHr: meanHr, durationMin: Double(durMin), profile: profile)
            let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
                durationMin: durMin,
                kcal: estKcal,
                avgHrBpm: Int(meanHr.rounded()),
                rhrBpm: rhrRef,
                maxHrBpm: maxHr,
                banisterB: profile.sex.banisterB,
                hrSamples: hrPts,
                hrZoneSeconds6: zoneSec6
            )

            let (title, category): (String, String) = {
                if stepsPerMin >= (placementIsBicep ? 120.0 : 112.0) {
                    return ("Carrera (Helio)", "Cardio")
                }
                if !placementIsBicep && stepsPerMin >= 70.0 && meanHr < rhrRef + 0.62 * hrrReserve {
                    return ("Caminata rápida (Helio)", "Cardio")
                }
                if stepsPerMin < 28.0 && highCardioMins < durMin / 2 {
                    return ("Fuerza / Funcional (Helio)", "Fuerza")
                }
                return ("Entreno Cardio (Helio)", "Cardio")
            }()

            let sLbl = AppFormatters.hhmmString(from: startDate, calendar: calendar)
            let eLbl = AppFormatters.hhmmString(from: Date(timeIntervalSince1970: TimeInterval(endEp)), calendar: calendar)
            let item = EffortEventItem(
                id: "helio_ble_wk_\(iso)_\(startEp)",
                title: title,
                timeRange: "\(sLbl) – \(eLbl)",
                durationMin: durMin,
                avgHrBpm: Int(meanHr.rounded()),
                strainScore: ws.strain21,
                strainPct: ws.strainPct,
                categoryLabel: category,
                kcal: estKcal,
                dateIso: iso,
                startEpochSec: startEp,
                hrZoneMinutes6: zoneMin6,
                hrRecovery1MinBpm: peakHrr?.hrr1MinBpm,
                activeDurationSec: durMin * 60,
                totalDurationSec: durMin * 60,
                minHrBpm: minHr,
                maxHrBpm: maxHrBout,
                sourceName: "Amazfit Helio Strap",
                hrZoneSeconds6: zoneSec6,
                hrSamples: hrPts,
                hrRecovery2MinBpm: peakHrr?.hrr2MinBpm,
                hrRecoveryPeakHrBpm: peakHrr?.peakHrBpm,
                hrRecoveryAfter1MinBpm: peakHrr?.hrAt1MinBpm,
                hrRecoveryPeakEpochSec: peakHrr?.peakEpochSec
            )
            detected.append(item)
        }
        return detected
    }
}
