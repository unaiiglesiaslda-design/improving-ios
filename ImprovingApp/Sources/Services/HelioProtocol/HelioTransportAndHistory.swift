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
    static let connect: UInt16 = 0x0015
    static let realtimeActivity: UInt16 = 0x0016
    static let userInfo: UInt16 = 0x0017
    static let motorVibrate: UInt16 = 0x0018
    static let findDevice: UInt16 = 0x001A
    static let openApp: UInt16 = 0x001D
    static let battery: UInt16 = 0x0029
    static let time: UInt16 = 0x0047
    static let heartRate: UInt16 = 0x0048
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
                    return ack(HelioAckStatus.success)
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
        // 0 = Sunday ... 6 = Saturday (`Calendar.weekday` is 1 = Sunday ... 7 = Saturday)
        let dow = UInt8(((c.weekday ?? 1) - 1) % 7)
        let frac = UInt8(min(max((c.nanosecond ?? 0) / 1_000_000 / 4, 0), 249))
        let dst: UInt8 = timeZone.isDaylightSavingTime(for: date) ? 0x08 : 0x00
        let tzQuarters = Int8(clamping: timeZone.secondsFromGMT(for: date) / 900)
        var out: [UInt8] = [0x05]
        out.append(contentsOf: HelioByteCodec.u16LE(year))
        out.append(contentsOf: [month, day, hour, minute, second, dow, frac, dst, UInt8(bitPattern: tzQuarters)])
        return out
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

    static let queryRequest: [UInt8] = [0x03]
    static let notifyOnRequest: [UInt8] = [0x05, 0x01]

    static func parseMessage(_ payload: [UInt8]) -> HelioStepTotals? {
        guard !payload.isEmpty else { return nil }
        let offset: Int
        switch payload[0] {
        case 0x04:
            guard payload.count > 2, payload[1] == 0x01 else { return nil }
            offset = 2
        case 0x02, 0x06:
            return nil
        default:
            offset = 1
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
        if (flags & 0x0C) == 0x0C, payload.count - pos >= 8 {
            let dist = Int(HelioByteCodec.readU32LE(payload, at: pos))
            let kcal = Int(HelioByteCodec.readU32LE(payload, at: pos + 4))
            return HelioStepTotals(steps: steps, distanceMeters: dist, calories: kcal)
        }
        return HelioStepTotals(steps: steps, distanceMeters: nil, calories: nil)
    }
}

// MARK: - GDSP Historical Sync Codec (Endpoint 0x004B + HUAMI 0005)

enum HelioHistoryType: UInt8, CaseIterable, Sendable {
    case activity = 1
    case stressAllDay = 19
    case spo2Single = 37
    case spo2Sleep = 38
    case skinTemperature = 46
    case sleepBreathRate = 56
    case restingHr = 58
    case recoveryHr = 70
    case sleepResult = 72
    case hrvRmssd = 73
    case hrvSdnn = 78
    case restHrRealtime = 86
    case todayActivityExtended = 88

    /// Priority order for Improving's direct Helio history sync (fast vitals & HRV first!).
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
        .activity,
        .todayActivityExtended,
        .stressAllDay
    ]

    var label: String {
        switch self {
        case .activity: return "Actividad/FC 1m"
        case .stressAllDay: return "Estrés"
        case .spo2Single: return "SpO₂ puntual"
        case .spo2Sleep: return "SpO₂ sueño"
        case .skinTemperature: return "Temp. piel"
        case .sleepBreathRate: return "Frec. respiratoria"
        case .restingHr: return "FCR diaria"
        case .recoveryHr: return "Recuperación FC"
        case .sleepResult: return "Fases de sueño"
        case .hrvRmssd: return "VFC RMSSD"
        case .hrvSdnn: return "VFC SDNN"
        case .restHrRealtime: return "FCR tiempo real"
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
            if data.count >= 4 {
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

    /// Raw signed-16-bit times are minutes from midnight of the PREVIOUS day (1440 = midnight of `day`).
    func resolveEpoch(rawMinutes: Int, timeZone: TimeZone = .current) -> Int64 {
        dayMidnightEpoch(timeZone: timeZone) + Int64(rawMinutes - 1440) * 60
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
        guard payload.count % 8 == 0 else { return 4 }
        func score(_ sz: Int) -> Double {
            let n = payload.count / sz
            guard n > 0 else { return 0 }
            var good = 0
            for i in 0..<n {
                let b = payload[i * sz]
                if b == 0xFF || b == 126 || (b & 0x0F) <= 9 { good += 1 }
            }
            return Double(good) / Double(n)
        }
        return score(8) >= score(4) ? 8 : 4
    }

    static func parseActivity(payload: [UInt8], headerTime: Int64, sizeField: UInt32) -> (records: [HelioActivityRecord], nextCursor: Int64?) {
        let sz = detectActivityRecordSize(payload: payload, sizeField: sizeField)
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
                    shorts.append(HelioShortSleepRecord(startMin: sMin, stopMin: eMin, lengthMin: lMin))
                }
            }
            let mainCount = min(max(Int(HelioByteCodec.readS8(payload, at: pos)), 0), 50); pos += 1
            pos += 1 // nap stage count (unused)
            var mainStages: [HelioSleepStageRecord] = []
            for j in 0..<50 {
                let sMin = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
                let eMin = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
                let code = payload[pos]; pos += 1
                if j < mainCount && (code == 4 || code == 5 || code == 7 || code == 8) && eMin > sMin {
                    mainStages.append(HelioSleepStageRecord(startMin: sMin, stopMin: eMin, rawCode: code))
                }
            }
            pos += 50 * 5 // skip shortStages fixed array (250 B)
            let remLen = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
            let lightLen = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
            let deepLen = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2
            let wakeLen = Int(HelioByteCodec.readS16LE(payload, at: pos)); pos += 2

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

    private static func isSpo2Versioned(payload: [UInt8], headerTime: Int64) -> Bool {
        guard payload.count >= 5, (payload[0] == 1 || payload[0] == 2) else { return false }
        let near0 = abs(Int64(HelioByteCodec.readU32LE(payload, at: 0)) - headerTime) <= 2 * 86_400
        let near1 = abs(Int64(HelioByteCodec.readU32LE(payload, at: 1)) - headerTime) <= 2 * 86_400
        return near1 && !near0
    }

    /// Type 37 (`0x25`): spot/auto SpO₂ (v1 = 5 B, v2 = 65 B).
    static func parseSpo2Single(payload: [UInt8], headerTime: Int64) -> (records: [HelioSpo2Record], nextCursor: Int64?) {
        guard !payload.isEmpty else { return ([], nil) }
        let versioned = isSpo2Versioned(payload: payload, headerTime: headerTime)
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
    static func parseSpo2Sleep(payload: [UInt8], headerTime: Int64) -> (records: [HelioSpo2Record], nextCursor: Int64?) {
        guard !payload.isEmpty else { return ([], nil) }
        let versioned = isSpo2Versioned(payload: payload, headerTime: headerTime)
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

    /// Type 46 (`0x2E`): 8 bytes/min from headerTime (`env s16, touch s16, reserved[4]`, 0.01 °C, `0x7FFF` = invalid).
    static func parseSkinTemperature(payload: [UInt8], headerTime: Int64) -> (records: [HelioSkinTempRecord], nextCursor: Int64?) {
        let count = payload.count / 8
        guard count > 0 else { return ([], nil) }
        var out: [HelioSkinTempRecord] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let o = i * 8
            let env = HelioByteCodec.readS16LE(payload, at: o)
            let touch = HelioByteCodec.readS16LE(payload, at: o + 2)
            let skinC: Double? = (touch != 0x7FFF) ? (Double(touch) / 100.0) : nil
            let ambC: Double? = (env != 0x7FFF) ? (Double(env) / 100.0) : nil
            if skinC != nil || ambC != nil {
                out.append(HelioSkinTempRecord(
                    timestamp: headerTime + Int64(i) * 60,
                    skinCelsius: skinC,
                    ambientCelsius: ambC
                ))
            }
        }
        return (out, headerTime + Int64(count) * 60 + 1)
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
    var updatedCursorsByType: [UInt8: Int64] = [:]

    var totalRecords: Int {
        sleepResults.count + hrvRmssd.count + hrvSdnn.count + restingHr.count
            + spo2.count + breathRate.count + skinTemp.count + activity.count + todayExt.count + stress.count
    }
}

enum HelioHistoryDayAggregator {
    /// Converts a raw direct BLE `HelioDirectSyncBundle` into clean per-day `WatchRawDaySnapshot` patches
    /// ready to merge non-regressively into `ImprovingStore.watchRawByDate` and flow through `DualSensorFusionEngine`.
    /// Populates full sleep continuity, nocturnal HR Dip, nocturnal HR recovery slope/nadir, 24h native stress (Type 19),
    /// historical Keytel active calories fallback, and auto-detected Helio workouts with Karvonen zones + peak-anchored HRR!
    static func buildWatchRawSnapshots(
        from bundle: HelioDirectSyncBundle,
        profile: UserPhysiologyProfile = UserPhysiologyProfile(),
        placementIsBicep: Bool = false,
        autoWorkoutDetectionEnabled: Bool = true,
        timeZone: TimeZone = .current,
        nowEpoch: Double = Date().timeIntervalSince1970
    ) -> [String: WatchRawDaySnapshot] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone

        func isoFor(_ epoch: Int64) -> String {
            AppFormatters.isoDayString(from: Date(timeIntervalSince1970: TimeInterval(epoch)), calendar: cal)
        }
        func minuteOfDayFor(_ epoch: Int64) -> Int {
            let dt = Date(timeIntervalSince1970: TimeInterval(epoch))
            let c = cal.dateComponents([.hour, .minute], from: dt)
            return ((c.hour ?? 0) * 60 + (c.minute ?? 0)) % 1440
        }
        func hhmmFor(_ epoch: Int64) -> String {
            AppFormatters.hhmmString(from: Date(timeIntervalSince1970: TimeInterval(epoch)), calendar: cal)
        }

        // Index time-series records sorted chronologically
        let allHrvRmssd = bundle.hrvRmssd.sorted { $0.timestamp < $1.timestamp }
        let allHrvSdnn = bundle.hrvSdnn.sorted { $0.timestamp < $1.timestamp }
        let allSpo2 = bundle.spo2.filter { $0.isPlausible }.sorted { $0.timestamp < $1.timestamp }
        let allBreath = bundle.breathRate.sorted { $0.timestamp < $1.timestamp }
        let allTemp = bundle.skinTemp.sorted { $0.timestamp < $1.timestamp }
        let allAct = bundle.activity.sorted { $0.timestamp < $1.timestamp }
        let allStress = bundle.stress.sorted { $0.timestamp < $1.timestamp }

        // Group daytime activity, steps, active kcal, native stress, and RHR by local calendar ISO day
        var hrByDayBin5m: [String: [Int: [Double]]] = [:]
        var hrEpochByDayBin5m: [String: [Int: Int64]] = [:]
        var stepsByDayBin5m: [String: [Int: Int]] = [:]
        var stepsTotalByDay: [String: Int] = [:]
        var kcalByDayBin5m: [String: [Int: Double]] = [:]
        var kcalTotalByDay: [String: Int] = [:]
        var stressByDayBin5m: [String: [Int: [Double]]] = [:]
        var stressEpochByDayBin5m: [String: [Int: Int64]] = [:]
        var rhrByDay: [String: [Double]] = [:]
        var actByDay: [String: [HelioActivityRecord]] = [:]
        var allDayIsos: Set<String> = []

        for act in allAct {
            let iso = isoFor(act.timestamp)
            allDayIsos.insert(iso)
            actByDay[iso, default: []].append(act)
            let mod = minuteOfDayFor(act.timestamp)
            let bin = min(max(mod / 5, 0), 287)
            if let hr = act.heartRate {
                hrByDayBin5m[iso, default: [:]][bin, default: []].append(Double(hr))
                hrEpochByDayBin5m[iso, default: [:]][bin] = act.timestamp
            }
            if act.steps > 0 {
                stepsByDayBin5m[iso, default: [:]][bin, default: 0] += Int(act.steps)
                stepsTotalByDay[iso, default: 0] += Int(act.steps)
            }
        }
        for ext in bundle.todayExt {
            let iso = isoFor(ext.timestamp)
            allDayIsos.insert(iso)
            let mod = minuteOfDayFor(ext.timestamp)
            let bin = min(max(mod / 5, 0), 287)
            if ext.calories > 0 {
                kcalByDayBin5m[iso, default: [:]][bin, default: 0.0] += Double(ext.calories)
                kcalTotalByDay[iso, default: 0] += ext.calories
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
        for r in bundle.restingHr {
            let iso = isoFor(r.timestamp)
            allDayIsos.insert(iso)
            rhrByDay[iso, default: []].append(Double(r.rhrBpm))
        }

        // Latest valid main SleepResult per wake-day ISO
        var sleepByDay: [String: HelioSleepResultRecord] = [:]
        for sl in bundle.sleepResults where sl.hasMainSleep && sl.mainSleepEndFixedMin > sl.mainSleepStartMin {
            let midnight = sl.dayMidnightEpoch(timeZone: timeZone)
            let iso = isoFor(midnight)
            allDayIsos.insert(iso)
            if let existing = sleepByDay[iso] {
                if sl.timestamp >= existing.timestamp { sleepByDay[iso] = sl }
            } else {
                sleepByDay[iso] = sl
            }
        }

        // Also register any day that has overnight RMSSD/SDNN/SpO2/Temp even if sleepResult wasn't in this chunk
        for h in allHrvRmssd { allDayIsos.insert(isoFor(h.timestamp)) }
        for s in allSpo2 { allDayIsos.insert(isoFor(s.timestamp)) }
        for b in allBreath { allDayIsos.insert(isoFor(b.timestamp)) }

        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: profile)
        let maxHr = Double(max(norms.maxHrBpm, 150))

        var result: [String: WatchRawDaySnapshot] = [:]

        for iso in allDayIsos.sorted() {
            var snap = WatchRawDaySnapshot(
                dateIso: iso,
                capturedAtEpoch: nowEpoch,
                primaryWearableSourceLabel: "Amazfit Helio Strap"
            )
            snap.latestHelioHealthKitEpoch = nowEpoch

            // 1. Sleep Session + Overnight Vitals (HR, dense HRV RMSSD, SpO2, Resp, Skin Temp, Continuity, HR Dip, Recovery Slope, Naps)
            var sleepSpan: ClosedRange<Int64>? = nil
            if let sl = sleepByDay[iso] {
                let sEp = sl.resolveEpoch(rawMinutes: sl.mainSleepStartMin, timeZone: timeZone)
                let eEp = sl.resolveEpoch(rawMinutes: sl.mainSleepEndFixedMin, timeZone: timeZone)
                let totalAsleep = sl.deepMinutes + sl.remMinutes + sl.lightMinutes
                if eEp > sEp && totalAsleep >= 60 {
                    sleepSpan = sEp...eEp
                    let inBedMin = max(Int((eEp - sEp) / 60), totalAsleep + sl.wakeMinutes)
                    snap.asleepMinutes = totalAsleep
                    snap.inBedMinutes = inBedMin
                    snap.deepMinutes = sl.deepMinutes
                    snap.remMinutes = sl.remMinutes
                    snap.coreMinutes = sl.lightMinutes
                    snap.awakeMinutes = sl.wakeMinutes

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

                    // Slice 1-min overnight HR from ACTIVITY inside sleep
                    let nightHrPts: [TimedBiometricPoint] = allAct.compactMap { act in
                        guard act.timestamp >= sEp - 300, act.timestamp <= eEp + 300,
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

                    // Slice FULL overnight HRV RMSSD (Type 73) inside [sEp - 15m, eEp + 30m]!
                    let nightRmssdPts: [TimedBiometricPoint] = allHrvRmssd.compactMap { h in
                        guard h.timestamp >= sEp - 900, h.timestamp <= eEp + 1800 else { return nil }
                        return TimedBiometricPoint(
                            minuteOfDay: minuteOfDayFor(h.timestamp),
                            value: Double(h.rmssdMs),
                            epochSec: h.timestamp
                        )
                    }
                    let nightSdnnPts: [TimedBiometricPoint] = nightRmssdPts.isEmpty ? allHrvSdnn.compactMap { h in
                        guard h.timestamp >= sEp - 900, h.timestamp <= eEp + 1800 else { return nil }
                        return TimedBiometricPoint(
                            minuteOfDay: minuteOfDayFor(h.timestamp),
                            value: (h.sdnnMs * 10.0).rounded() / 10.0,
                            epochSec: h.timestamp
                        )
                    } : []
                    let chosenHrvPts = !nightRmssdPts.isEmpty ? nightRmssdPts : nightSdnnPts
                    if !chosenHrvPts.isEmpty,
                       let aggHrv = HealthKitReader.aggregateLogNormalGeometricMean(chosenHrvPts.map(\.value)) {
                        snap.hrvMs = (aggHrv * 10.0).rounded() / 10.0
                        snap.hrvSampleCount = chosenHrvPts.count
                        snap.hrvMethodLabel = !nightRmssdPts.isEmpty
                            ? "RMSSD · Helio BLE (Histórico directo)"
                            : "SDNN · Helio BLE (Histórico directo)"
                        snap.helioDirectNightHrv5m = chosenHrvPts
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

                    // Slice nocturnal Skin Temperature (Type 46) strictly inside sleep (30...42 °C)
                    let nightTemps = allTemp.compactMap { t -> Double? in
                        guard t.timestamp >= sEp - 900, t.timestamp <= eEp + 1800,
                              let c = t.plausibleSkinCelsius, (30.0...42.0).contains(c) else { return nil }
                        return c
                    }
                    if !nightTemps.isEmpty {
                        let meanT = nightTemps.reduce(0, +) / Double(nightTemps.count)
                        snap.wristTempAbsoluteC = (meanT * 100.0).rounded() / 100.0
                    }

                    // Latency from onBedMin -> mainSleepStartMin when valid
                    let latencyMin: Int? = {
                        let diff = sl.mainSleepStartMin - sl.onBedMin
                        return (0...180).contains(diff) ? diff : nil
                    }()
                    let effPct = inBedMin > 0 ? min(max(Int((Double(totalAsleep) / Double(inBedMin) * 100.0).rounded()), 1), 100) : nil
                    let continuityPct: Int? = mappedStages.isEmpty
                        ? nil
                        : WhoopPhysiologyEngine.computeSleepContinuity(
                            stages: mappedStages,
                            awakeMinutes: sl.wakeMinutes
                        ).continuityPct

                    // Honest HR Dip % against same-day awake daytime Helio HR (strictly outside sleep ±30 min)
                    let hrDipPct: Double? = {
                        guard let sleepHr = snap.sleepingMeanHrBpm, sleepHr > 25.0 else { return nil }
                        let awakeHrs: [Double] = (actByDay[iso] ?? []).compactMap { act in
                            guard act.timestamp > eEp + 1800 || act.timestamp < sEp - 1800,
                                  let h = act.heartRate, (42...135).contains(h) else { return nil }
                            return Double(h)
                        }
                        guard awakeHrs.count >= 12,
                              let dayHr = WhoopPhysiologyEngine.robustMedian(awakeHrs),
                              dayHr > 35.0 else { return nil }
                        return AppleHealthExportImporter.round1(max(-10.0, min(40.0, (dayHr - sleepHr) / dayHr * 100.0)))
                    }()

                    // Nocturnal HR recovery slope & nadir timing (matches Apple Watch & WHOOP sleep detail!)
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
                        awakeSeconds: sl.wakeMinutes * 60,
                        remSeconds: sl.remMinutes * 60,
                        coreSeconds: sl.lightMinutes * 60,
                        deepSeconds: sl.deepMinutes * 60,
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

                    // Map shortSleeps (naps)
                    if !sl.shortSleeps.isEmpty {
                        snap.healthKitNaps = sl.shortSleeps.compactMap { n in
                            let ns = sl.resolveEpoch(rawMinutes: n.startMin, timeZone: timeZone)
                            let ne = sl.resolveEpoch(rawMinutes: n.stopMin, timeZone: timeZone)
                            guard ne > ns, n.lengthMin >= 15 else { return nil }
                            return WatchRawNapSpan(
                                startEpochSec: ns,
                                endEpochSec: ne,
                                asleepMinutes: n.lengthMin,
                                sourceName: "Amazfit Helio Strap"
                            )
                        }
                    }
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

            // 3. Compact 5-minute intraday HR, native Stress (type 19), steps, and active kcal (with historical Keytel fallback!)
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
            if let sBins = stepsByDayBin5m[iso], !sBins.isEmpty {
                snap.stepBuckets5m = sBins
            }
            if let stTotal = stepsTotalByDay[iso], stTotal > 0 {
                snap.stepsCount = stTotal
            }
            if let kBins = kcalByDayBin5m[iso], !kBins.isEmpty, (kcalTotalByDay[iso] ?? 0) > 0 {
                snap.activeKcalBuckets5m = kBins
                snap.activeKcal = kcalTotalByDay[iso]
            } else if let dayActs = actByDay[iso], !dayActs.isEmpty {
                // Historical days (beyond Type 88 todayActivityExtended): derive honest net active kcal from 1-min HR + movement
                var estBins: [Int: Double] = [:]
                var estTotal = 0.0
                let restKcalPerMin = Double(DualSensorFusionEngine.estimateKeytelKcal(avgHr: rhrRef + 8.0, durationMin: 10.0, profile: profile)) / 10.0
                for act in dayActs {
                    if let sp = sleepSpan, sp.contains(act.timestamp) { continue }
                    let hasMove = act.steps >= 5 || act.intensity >= 18
                    guard let hr = act.heartRate else {
                        if act.steps >= 15 {
                            let stepKc = Double(act.steps) * 0.038
                            let bin = min(max(minuteOfDayFor(act.timestamp) / 5, 0), 287)
                            estBins[bin, default: 0.0] += stepKc
                            estTotal += stepKc
                        }
                        continue
                    }
                    let hrD = Double(hr)
                    guard hasMove || hrD >= rhrRef + 26.0 else { continue }
                    let grossPerMin = Double(DualSensorFusionEngine.estimateKeytelKcal(avgHr: hrD, durationMin: 10.0, profile: profile)) / 10.0
                    let scale = hasMove ? 0.90 : 0.35
                    let netMin = max(0.0, (grossPerMin - restKcalPerMin) * scale)
                    if netMin > 0.05 {
                        let bin = min(max(minuteOfDayFor(act.timestamp) / 5, 0), 287)
                        estBins[bin, default: 0.0] += netMin
                        estTotal += netMin
                    }
                }
                if estTotal >= 15.0 {
                    snap.activeKcalBuckets5m = estBins.mapValues { ($0 * 10.0).rounded() / 10.0 }
                    snap.activeKcal = Int(estTotal.rounded())
                }
            }

            // 4. Auto-detected Helio Workouts from 1-min activity stream (strictly outside sleep, with sedentary guard & peak-anchored HRR!)
            if autoWorkoutDetectionEnabled, let dayActs = actByDay[iso], dayActs.count >= 12 {
                let autoWks = detectAutoWorkouts(
                    iso: iso,
                    dayActivities: dayActs,
                    allActivities: allAct,
                    sleepSpan: sleepSpan,
                    rhrRef: rhrRef,
                    maxHr: maxHr,
                    profile: profile,
                    placementIsBicep: placementIsBicep,
                    calendar: cal
                )
                if !autoWks.isEmpty {
                    snap.workouts = autoWks
                    if let bestHrr = autoWks.compactMap(\.hrRecovery1MinBpm).max() {
                        snap.hrRecoveryBpm = bestHrr
                    }
                }
            }

            // 5. Awake daytime HRV samples strictly outside sleep
            let dayAwakeHrv: [TimedBiometricPoint] = allHrvRmssd.compactMap { h in
                guard isoFor(h.timestamp) == iso else { return nil }
                if let sp = sleepSpan, sp.contains(h.timestamp) { return nil }
                return TimedBiometricPoint(
                    minuteOfDay: minuteOfDayFor(h.timestamp),
                    value: Double(h.rmssdMs),
                    epochSec: h.timestamp
                )
            }
            if !dayAwakeHrv.isEmpty {
                snap.daytimeHrvSamples = dayAwakeHrv
            }

            if snap.hasAnyTelemetry || !snap.helioDirectNightHrv5m.isEmpty {
                result[iso] = snap
            }
        }

        return result
    }

    /// Detects genuine physical workouts (`>= 12 min` sustained elevated HR with movement confirmation)
    /// from Amazfit Helio Strap's 1-minute `activity` stream, computing 6 Karvonen zones, sex-calibrated
    /// Banister Strain, Keytel kcal, and peak-anchored Heart Rate Recovery (HRR).
    static func detectAutoWorkouts(
        iso: String,
        dayActivities: [HelioActivityRecord],
        allActivities: [HelioActivityRecord],
        sleepSpan: ClosedRange<Int64>?,
        rhrRef: Double,
        maxHr: Double,
        profile: UserPhysiologyProfile,
        placementIsBicep: Bool,
        calendar: Calendar
    ) -> [EffortEventItem] {
        let sorted = dayActivities
            .filter { act in
                if let sp = sleepSpan, sp.contains(act.timestamp) { return false }
                return act.heartRate != nil
            }
            .sorted { $0.timestamp < $1.timestamp }
        guard sorted.count >= 12 else { return [] }

        let hrrReserve = max(maxHr - rhrRef, 45.0)
        let hrEnterThr = max(rhrRef + 0.44 * hrrReserve, 105.0)
        let hrStayThr = max(rhrRef + 0.34 * hrrReserve, 96.0)

        var bouts: [[HelioActivityRecord]] = []
        var cur: [HelioActivityRecord] = []
        var lowGapMinutes = 0

        for act in sorted {
            let hr = Double(act.heartRate ?? 0)
            let isGapTooLong = cur.last.map { (act.timestamp - $0.timestamp) > 240 } ?? false
            if isGapTooLong {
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
                    if lowGapMinutes <= 3 {
                        cur.append(act)
                    } else {
                        // Trim trailing cool-down minutes before closing bout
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
            let durMin = max(Int(((endEp - startEp) / 60)), bout.count)
            guard durMin >= 12 else { continue }

            let hrs = bout.compactMap { $0.heartRate.map(Double.init) }
            guard hrs.count >= 10 else { continue }
            let meanHr = hrs.reduce(0.0, +) / Double(hrs.count)
            let minHr = Int((hrs.min() ?? meanHr).rounded())
            let maxHrBout = Int((hrs.max() ?? meanHr).rounded())
            let totalSteps = bout.reduce(0) { $0 + Int($1.steps) }
            let activeIntensityMins = bout.filter { $0.intensity >= 20 || $0.steps >= 10 }.count
            let highCardioMins = hrs.filter { $0 >= rhrRef + 0.58 * hrrReserve }.count

            // Sedentary anti-false-positive guard (protects against desk stress / caffeine spike without movement)
            let minStepsGuard = placementIsBicep ? 20 : 45
            let isUnmistakableStationaryCardio = (highCardioMins >= 8 && maxHrBout >= Int((rhrRef + 0.65 * hrrReserve).rounded()))
            if totalSteps < minStepsGuard && activeIntensityMins < 6 && !isUnmistakableStationaryCardio {
                continue
            }

            var zoneSec6 = [0, 0, 0, 0, 0, 0]
            var hrPts: [TimedBiometricPoint] = []
            hrPts.reserveCapacity(bout.count)
            for act in bout {
                guard let h = act.heartRate else { continue }
                let z = DualSensorFusionEngine.karvonenZoneIndex(bpm: Double(h), rhrRef: rhrRef, maxHr: maxHr)
                zoneSec6[min(max(z, 0), 5)] += 60
                let comps = calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(act.timestamp)))
                let mod = ((comps.hour ?? 0) * 60 + (comps.minute ?? 0)) % 1440
                hrPts.append(TimedBiometricPoint(minuteOfDay: mod, value: Double(h), epochSec: act.timestamp))
            }
            let zoneMin6 = zoneSec6.map { Int((Double($0) / 60.0).rounded()) }

            // Gather post-bout 1-min HR samples (up to 6 min after end) for peak-anchored HRR
            let postPts: [TimedBiometricPoint] = allActivities.compactMap { act in
                guard act.timestamp > last.timestamp, act.timestamp <= endEp + 360,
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

            // Classify workout discipline cleanly from cadence & HR profile
            let stepsPerMin = Double(totalSteps) / Double(max(durMin, 1))
            let (title, category): (String, String) = {
                if !placementIsBicep && stepsPerMin >= 112.0 {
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

            let sLbl = AppFormatters.hhmmString(from: Date(timeIntervalSince1970: TimeInterval(startEp)), calendar: calendar)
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
