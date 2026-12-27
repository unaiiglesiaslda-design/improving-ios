import Foundation

// Clean-room Swift implementation of advanced Zepp OS v2 services & GDSP parsers for Amazfit Helio Strap (A2445):
// - 0x0028 DeviceFeatures (runtime capability bitmap + exact activityRecordSize + SpO2 versioned flag)
// - 0x000F Native Hardware Alarms (version, list, add, modify, delete, clearAll, changed push)
// - 0x000A Settings (read/write Health 24h HR/Stress/SpO2/HR Push, Wear Status, Fast Recharge, Remote Restart)
// - 0x0019 SportSession (phone-driven live workout sync: caps, config, START/PAUSE/RESUME/STOP, keep-alive, pushes)
// - 0x0049 Readiness (44-byte native morning readiness sub-scores)
// - 0x0022 PAI / Daily Exertion (102-byte PAI records + GDSP Type 13)
// - GDSP Types 5 (SPORT_SUMMARY), 6 (SPORT_DETAIL 1 Hz HR + 180s recovery tail), 59 (SPORT_EFFECT),
//   70 (RECOVERY_HR), 87 (SEC_HR_V2), 76 (SEC_HR), 18 (PRESSURE_SINGLE), 61 (DAILY_MAX_HR), 39/74 (OSA).

// MARK: - Bounds-Checked Sequential Byte Reader

struct HelioSequentialReader {
    private let bytes: [UInt8]
    var pos: Int

    init(_ bytes: [UInt8], offset: Int = 0) {
        self.bytes = bytes
        self.pos = offset
    }

    var remaining: Int { max(bytes.count - pos, 0) }

    mutating func readU8() -> UInt8? {
        guard pos < bytes.count else { return nil }
        defer { pos += 1 }
        return bytes[pos]
    }

    mutating func readS8() -> Int8? {
        guard let v = readU8() else { return nil }
        return Int8(bitPattern: v)
    }

    mutating func readU16LE() -> UInt16? {
        guard pos + 2 <= bytes.count else { return nil }
        let v = UInt16(bytes[pos]) | (UInt16(bytes[pos + 1]) << 8)
        pos += 2
        return v
    }

    mutating func readS16LE() -> Int16? {
        guard let v = readU16LE() else { return nil }
        return Int16(bitPattern: v)
    }

    mutating func readU32LE() -> UInt32? {
        guard pos + 4 <= bytes.count else { return nil }
        let v = UInt32(bytes[pos])
            | (UInt32(bytes[pos + 1]) << 8)
            | (UInt32(bytes[pos + 2]) << 16)
            | (UInt32(bytes[pos + 3]) << 24)
        pos += 4
        return v
    }

    mutating func readS32LE() -> Int32? {
        guard let v = readU32LE() else { return nil }
        return Int32(bitPattern: v)
    }

    mutating func readF32LE() -> Float? {
        guard let bits = readU32LE() else { return nil }
        return Float(bitPattern: bits)
    }

    mutating func readBytes(_ count: Int) -> [UInt8]? {
        guard count >= 0, count <= bytes.count - pos else { return nil }
        let slice = Array(bytes[pos..<(pos + count)])
        pos += count
        return slice
    }

    mutating func readCStringBytes() -> [UInt8]? {
        var out: [UInt8] = []
        while pos < bytes.count {
            let b = bytes[pos]
            pos += 1
            if b == 0 { return out }
            out.append(b)
        }
        return nil
    }
}

// MARK: - 1. DeviceFeatures (Endpoint 0x0028)

struct HelioDeviceFeatures: Equatable, Sendable {
    let version: UInt8
    let mask: UInt8
    let group1: [UInt8]?
    let group2: [UInt8]?
    let group4: [UInt8]?
    let algorithm: [Int]?
    let group16: [UInt8]?

    static let queryRequest: [UInt8] = [0x01]
    static let replyOp: UInt8 = 0x02
    static let pushOp: UInt8 = 0x03

    // Verified Group-2 runtime feature bits
    static let g2SleepSpo2 = 21
    static let g2Spo2Versioned = 25
    static let g2DailyMaxHr = 52
    static let g2RecoveryHr = 62
    static let g2SleepResult = 65
    static let g2Hrv = 66
    static let g2Osa = 68

    var activityRecordSize: Int? {
        guard let alg = algorithm else { return nil }
        guard let first = alg.first else { return 4 }
        return first > 4 ? first : 4
    }

    var isSpo2Versioned: Bool? {
        group2(bit: Self.g2Spo2Versioned)
    }

    func group1(bit n: Int) -> Bool? {
        Self.bit(in: group1, at: n)
    }

    func group2(bit n: Int) -> Bool? {
        Self.bit(in: group2, at: n)
    }

    func group16(bit n: Int) -> Bool? {
        Self.bit(in: group16, at: n)
    }

    private static func bit(in bytes: [UInt8]?, at n: Int) -> Bool? {
        guard let bytes, n >= 0 else { return nil }
        let idx = n / 8
        guard idx < bytes.count else { return false }
        return ((bytes[idx] >> (n % 8)) & 1) == 1
    }

    static func parseMessage(_ payload: [UInt8]) -> HelioDeviceFeatures? {
        guard payload.count >= 3, payload[0] == replyOp || payload[0] == pushOp else { return nil }
        return parseBlob(Array(payload[1...]))
    }

    static func parseBlob(_ blob: [UInt8]) -> HelioDeviceFeatures? {
        guard blob.count >= 2 else { return nil }
        let version = blob[0]
        let mask = blob[1]
        var pos = 2

        func readBlock(maskBit: UInt8) -> [UInt8]? {
            guard (mask & maskBit) != 0 else { return nil }
            guard pos < blob.count else { return nil }
            let len = Int(blob[pos])
            pos += 1
            guard pos + len <= blob.count else { return nil }
            let slice = Array(blob[pos..<(pos + len)])
            pos += len
            return slice
        }

        let g1 = readBlock(maskBit: 0x01)
        if (mask & 0x01) != 0 && g1 == nil { return nil }
        let g2 = readBlock(maskBit: 0x02)
        if (mask & 0x02) != 0 && g2 == nil { return nil }
        let g4 = readBlock(maskBit: 0x04)
        if (mask & 0x04) != 0 && g4 == nil { return nil }
        let algRaw = readBlock(maskBit: 0x08)
        if (mask & 0x08) != 0 && algRaw == nil { return nil }
        let g16 = readBlock(maskBit: 0x10)
        if (mask & 0x10) != 0 && g16 == nil { return nil }

        let alg: [Int]? = algRaw.map { raw in
            let count = raw.count / 2
            return (0..<count).map { Int(HelioByteCodec.readU16LE(raw, at: $0 * 2)) }
        }
        return HelioDeviceFeatures(
            version: version,
            mask: mask,
            group1: g1,
            group2: g2,
            group4: g4,
            algorithm: alg,
            group16: g16
        )
    }
}

// MARK: - 2. Native Hardware Alarms (Endpoint 0x000F)

struct HelioAlarm: Equatable, Sendable {
    var index: Int
    var hour: Int
    var minute: Int
    /// Bitmask: Mon=0x01, Tue=0x02, Wed=0x04, Thu=0x08, Fri=0x10, Sat=0x20, Sun=0x40; 0 = once; 0x80 = workdays.
    var days: Int
    var enabled: Bool
    var smart: Bool = false
    var flags: Int = 0
    var source: Int = 1
    var title: String? = nil

    static let everyDay = 0x7F
    static let weekdays = 0x1F
    static let workdays = 0x80

    /// Converts Apple `Calendar.weekday` array (`1=Sun, 2=Mon..7=Sat`) into Helio's Monday-first bitmask.
    static func daysMask(fromAppleWeekdays appleWeekdays: [Int]) -> Int {
        let valid = appleWeekdays.filter { (1...7).contains($0) }
        if valid.isEmpty { return everyDay }
        var mask = 0
        for wd in valid {
            switch wd {
            case 2: mask |= 0x01 // Mon
            case 3: mask |= 0x02 // Tue
            case 4: mask |= 0x04 // Wed
            case 5: mask |= 0x08 // Thu
            case 6: mask |= 0x10 // Fri
            case 7: mask |= 0x20 // Sat
            case 1: mask |= 0x40 // Sun
            default: break
            }
        }
        return mask
    }
}

struct HelioAlarmCapabilities: Equatable, Sendable {
    let version: Int
    let maxCount: Int
    let titles: Bool
    let smartSupported: Bool
    let workdaysSupported: Bool
}

enum HelioAlarmCodec {
    static let opVersion: UInt8 = 0x01
    static let opAdd: UInt8 = 0x03
    static let opDelete: UInt8 = 0x05
    static let opModify: UInt8 = 0x07
    static let opList: UInt8 = 0x09
    static let opClearAll: UInt8 = 0x0B
    static let opChangedPush: UInt8 = 0x0F

    private static let flagSmart = 0x01
    private static let flagEnabled = 0x04

    static let versionRequest: [UInt8] = [opVersion]
    static let listRequest: [UInt8] = [opList]
    static let clearAllRequest: [UInt8] = [opClearAll]

    static func parseVersion(_ reply: [UInt8]) -> HelioAlarmCapabilities? {
        guard reply.count >= 4, reply[0] == opVersion + 1 else { return nil }
        let v = Int(reply[1])
        let maxCount = Int(reply[2])
        let titles = (reply[3] == 1)
        let workdays = v >= 2 && reply.count > 4 && reply[4] == 1
        let smart = (v < 3) ? true : (reply.count > 5 && reply[5] == 1)
        return HelioAlarmCapabilities(
            version: v,
            maxCount: maxCount,
            titles: titles,
            smartSupported: smart,
            workdaysSupported: workdays
        )
    }

    static func parseList(_ reply: [UInt8], titles: Bool) -> [HelioAlarm]? {
        guard reply.count >= 2, reply[0] == opList + 1 else { return nil }
        let count = Int(reply[1])
        var r = HelioSequentialReader(reply, offset: 2)
        var out: [HelioAlarm] = []
        out.reserveCapacity(count)
        for _ in 0..<count {
            let titleStr: String?
            if titles {
                guard let cBytes = r.readCStringBytes() else { return out }
                titleStr = String(bytes: cBytes, encoding: .utf8) ?? ""
            } else {
                titleStr = nil
            }
            guard let flagsByte = r.readU8(),
                  let idxByte = r.readU8(),
                  let hourByte = r.readU8(),
                  let minByte = r.readU8(),
                  let daysU32 = r.readU32LE(),
                  let srcByte = r.readU8(),
                  r.readU8() != nil else { // smart-wakeup minutes byte
                return out
            }
            let flags = Int(flagsByte)
            let daysRaw = Int(daysU32)
            let days = (daysRaw & 0xFF) == HelioAlarm.workdays ? HelioAlarm.workdays : (daysRaw & 0x7F)
            out.append(HelioAlarm(
                index: Int(idxByte),
                hour: min(max(Int(hourByte), 0), 23),
                minute: min(max(Int(minByte), 0), 59),
                days: days,
                enabled: (flags & flagEnabled) != 0,
                smart: (flags & flagSmart) != 0,
                flags: flags,
                source: Int(srcByte),
                title: titleStr
            ))
        }
        return out
    }

    static func add(_ alarm: HelioAlarm, titles: Bool, workdays: Bool = false) -> [UInt8] {
        [opAdd, 0x01] + encodeRecord(alarm, titles: titles, workdays: workdays)
    }

    static func modify(_ alarm: HelioAlarm, titles: Bool, workdays: Bool = false) -> [UInt8] {
        [opModify, 0x01] + encodeRecord(alarm, titles: titles, workdays: workdays)
    }

    static func delete(index: Int) -> [UInt8] {
        [opDelete, 0x01, UInt8(clamping: index)]
    }

    static func isSuccess(request: [UInt8], reply: [UInt8]) -> Bool {
        guard let op = request.first, reply.count == 2 else { return false }
        return reply[0] == (op &+ 1) && reply[1] == 1
    }

    private static func encodeRecord(_ alarm: HelioAlarm, titles: Bool, workdays: Bool) -> [UInt8] {
        var out: [UInt8] = []
        if titles {
            if let t = alarm.title, !t.isEmpty {
                out.append(contentsOf: Array(t.utf8.prefix(24)))
            }
            out.append(0x00)
        }
        let mergedFlags = (alarm.flags & ~(flagSmart | flagEnabled))
            | (alarm.smart ? flagSmart : 0)
            | (alarm.enabled ? flagEnabled : 0)
        let resolvedDays = (alarm.days == HelioAlarm.workdays && !workdays) ? HelioAlarm.weekdays : alarm.days
        out.append(UInt8(truncatingIfNeeded: mergedFlags))
        out.append(UInt8(clamping: alarm.index))
        out.append(UInt8(min(max(alarm.hour, 0), 23)))
        out.append(UInt8(min(max(alarm.minute, 0), 59)))
        out.append(contentsOf: HelioByteCodec.u32LE(UInt32(clamping: resolvedDays)))
        out.append(UInt8(clamping: alarm.source))
        out.append(0x00) // smart-wakeup minutes (Zepp always writes 0)
        return out
    }
}

// MARK: - 3. Settings Module (Endpoint 0x000A)

struct HelioSetting: Equatable, Sendable {
    let key: UInt8
    let type: UInt8
    let raw: [UInt8]
    let number: Int64?
    let choices: [Int]?

    var boolValue: Bool? {
        type == HelioSettingsCodec.typeBool ? (number != 0) : nil
    }
}

struct HelioSettingsProtocol: Equatable, Sendable {
    let version: Int
    let groups: [UInt8]
}

struct HelioSettingsGroup: Equatable, Sendable {
    let group: UInt8
    let version: UInt8
    let settings: [UInt8: HelioSetting]

    subscript(key: UInt8) -> HelioSetting? { settings[key] }

    func updated(with patch: HelioSettingsGroup) -> HelioSettingsGroup? {
        guard patch.group == group else { return nil }
        var merged = settings
        for (k, v) in patch.settings { merged[k] = v }
        return HelioSettingsGroup(group: group, version: patch.version, settings: merged)
    }
}

/// User-facing typed snapshot of Helio Strap native firmware settings (`0x000A`).
struct HelioHealthSettingsSnapshot: Equatable, Sendable {
    var hrContinuous: Bool? = nil
    var activityHrEnabled: Bool? = nil
    var stressEnabled: Bool? = nil
    var smartSpo2Enabled: Bool? = nil
    var hrPushEnabled: Bool? = nil
    var wearStatus: Bool? = nil
    var fastRechargeEnabled: Bool? = nil
    var supportsRestart: Bool = false
}

enum HelioSettingsCodec {
    static let opVersion: UInt8 = 0x01
    static let opQuery: UInt8 = 0x03
    static let opReply: UInt8 = 0x04
    static let opWrite: UInt8 = 0x05

    static let typeI16: UInt8 = 0x01
    static let typeI16List: UInt8 = 0x02
    static let typeI32: UInt8 = 0x03
    static let typeI32List: UInt8 = 0x04
    static let typeBool: UInt8 = 0x0B
    static let typeEnum: UInt8 = 0x10
    static let typeMulti: UInt8 = 0x11
    static let typeString: UInt8 = 0x20
    static let typeStringEnum: UInt8 = 0x21
    static let typeTime: UInt8 = 0x30
    static let typeI64: UInt8 = 0x40
    static let typeI32B: UInt8 = 0x50

    // Verified groups & keys
    static let groupDeviceInfo: UInt8 = 0x00
    static let keyWearStatus: UInt8 = 0x10

    static let groupHealth: UInt8 = 0x08
    static let keyHrInterval: UInt8 = 0x01
    static let keyHighHrAlert: UInt8 = 0x02
    static let keyLowHrAlert: UInt8 = 0x03
    static let keyActivityHr: UInt8 = 0x04
    static let keyStress: UInt8 = 0x13
    static let keySmartSpo2: UInt8 = 0x31
    static let keyLowSpo2Alert: UInt8 = 0x32
    static let keyCalorieTarget: UInt8 = 0x53
    static let keyHrPush: UInt8 = 0x83

    static let groupGeneral: UInt8 = 0x0A
    static let keyWearStatusAlert: UInt8 = 0x2C
    static let keyRestart: UInt8 = 0x2D
    static let keyFastRecharge: UInt8 = 0x2F

    static let hrContinuousValue: UInt8 = 0xFE

    static let versionRequest: [UInt8] = [opVersion]

    static func parseVersion(_ reply: [UInt8]) -> HelioSettingsProtocol? {
        guard reply.count >= 2, reply[0] == opVersion + 1 else { return nil }
        let ver = Int(reply[1])
        if reply.count == 2 { return HelioSettingsProtocol(version: ver, groups: []) }
        let n = Int(reply[2])
        guard reply.count >= 3 + n else { return nil }
        return HelioSettingsProtocol(version: ver, groups: Array(reply[3..<(3 + n)]))
    }

    static func flagByteCount(protocolVersion: Int?) -> Int {
        min(max((protocolVersion ?? 1) - 3, 0), 3)
    }

    static func query(group: UInt8, keys: [UInt8] = [], withOptions: Bool = true) -> [UInt8] {
        [opQuery, withOptions ? 1 : 0, group, UInt8(clamping: keys.count)] + keys
    }

    static func replyCode(_ reply: [UInt8]) -> UInt8? {
        guard reply.count >= 2, reply[0] == opReply else { return nil }
        return reply[1]
    }

    static func isReply(to group: UInt8, reply: [UInt8]) -> Bool {
        guard let code = replyCode(reply) else { return false }
        if code != 1 { return true }
        return reply.count >= 3 && reply[2] == group
    }

    static func parse(_ reply: [UInt8], protocolVersion: Int? = nil) -> HelioSettingsGroup? {
        guard replyCode(reply) == 1, reply.count >= 6 else { return nil }
        let trailer = flagByteCount(protocolVersion: protocolVersion)
        var r = HelioSequentialReader(reply, offset: 2)
        guard let group = r.readU8(),
              let grpVer = r.readU8(),
              let optsByte = r.readU8(),
              let countByte = r.readU8() else { return nil }
        let withOptions = (optsByte != 0)
        let count = Int(countByte)
        var out: [UInt8: HelioSetting] = [:]

        for _ in 0..<count {
            guard let key = r.readU8(), let type = r.readU8() else { return nil }
            let valStart = r.pos
            let number: Int64?
            switch type {
            case typeI16:
                guard let v = r.readS16LE() else { return nil }
                number = Int64(v)
            case typeI32, typeI32B:
                guard let v = r.readS32LE() else { return nil }
                number = Int64(v)
            case typeBool, typeEnum:
                guard let v = r.readU8() else { return nil }
                number = Int64(v)
            case typeI64:
                guard let lo = r.readU32LE(), let hi = r.readU32LE() else { return nil }
                number = Int64(bitPattern: UInt64(lo) | (UInt64(hi) << 32))
            case typeTime:
                guard let h = r.readU8(), let m = r.readU8() else { return nil }
                number = Int64(h) * 60 + Int64(m)
            case typeI16List:
                guard let n = r.readU8(), r.readBytes(Int(n) * 2) != nil else { return nil }
                number = nil
            case typeI32List:
                guard let n = r.readU8(), r.readBytes(Int(n) * 4) != nil else { return nil }
                number = nil
            case typeMulti:
                guard let n = r.readU8(), r.readBytes(Int(n)) != nil else { return nil }
                number = nil
            case typeString, typeStringEnum:
                guard r.readCStringBytes() != nil else { return nil }
                number = nil
            default:
                return nil
            }
            let raw = Array(reply[valStart..<r.pos])
            var choices: [Int]? = nil
            if withOptions {
                switch type {
                case typeI16: guard r.readBytes(4) != nil else { return nil }
                case typeI32: guard r.readBytes(8) != nil else { return nil }
                case typeEnum:
                    guard let n = r.readU8(), let bs = r.readBytes(Int(n)) else { return nil }
                    choices = bs.map(Int.init)
                case typeMulti:
                    guard let n = r.readU8(), r.readBytes(Int(n)) != nil else { return nil }
                case typeI16List: guard r.readBytes(6) != nil else { return nil }
                case typeI32List: guard r.readBytes(10) != nil else { return nil }
                case typeString: guard r.readBytes(1) != nil else { return nil }
                case typeStringEnum:
                    guard r.readBytes(1) != nil, let n = r.readU8() else { return nil }
                    for _ in 0..<Int(n) { guard r.readCStringBytes() != nil else { return nil } }
                default: break
                }
            }
            if trailer > 0 {
                guard r.readBytes(trailer) != nil else { return nil }
            }
            out[key] = HelioSetting(key: key, type: type, raw: raw, number: number, choices: choices)
        }
        return HelioSettingsGroup(group: group, version: grpVer, settings: out)
    }

    static func write(group: UInt8, version: UInt8, settings: [HelioSetting]) -> [UInt8] {
        let sorted = settings.sorted { $0.key < $1.key }
        var out: [UInt8] = [opWrite, group, version, 0x00, UInt8(clamping: sorted.count)]
        for s in sorted {
            out.append(s.key)
            out.append(s.type)
            out.append(contentsOf: s.raw)
        }
        return out
    }

    static func boolSetting(key: UInt8, on: Bool) -> HelioSetting {
        HelioSetting(key: key, type: typeBool, raw: [on ? 1 : 0], number: on ? 1 : 0, choices: nil)
    }

    static func enumSetting(key: UInt8, value: UInt8) -> HelioSetting {
        HelioSetting(key: key, type: typeEnum, raw: [value], number: Int64(value), choices: nil)
    }

    static func isWriteSuccess(_ reply: [UInt8]) -> Bool {
        reply.count == 2 && reply[0] == opWrite + 1 && reply[1] == 1
    }
}

// MARK: - 4. SportSession Module (Endpoint 0x0019)

enum HelioSportSessionCodec {
    static let opReply: UInt8 = 0x10
    static let opVersion: UInt8 = 0x01
    static let opConfig: UInt8 = 0x02
    static let opState: UInt8 = 0x03
    static let opPauseKeepAlive: UInt8 = 0x05
    static let opStatusQuery: UInt8 = 0x06

    static let pushDeviceState: UInt8 = 0x11
    static let pushDeviceData: UInt8 = 0x12
    static let pushDeviceStatus: UInt8 = 0x13
    static let pushDeviceData2: UInt8 = 0x14
    static let statusHrNormal: UInt8 = 0

    enum SessionState: UInt8, Equatable, Sendable {
        case start = 1
        case pause = 2
        case resume = 3
        case stop = 4
        case abandon = 5
    }

    struct Capabilities: Equatable, Sendable {
        let version: Int
        let supportsSave: Bool
        let supportsReport: Bool
        let supportsRecoveryHr: Bool
        let configFlag: UInt32
    }

    enum Push: Equatable, Sendable {
        case stateChanged(SessionState)
        case status(UInt8)
        case data(heartRate: Int?, noReading: Bool)
    }

    static let versionRequest: [UInt8] = [opVersion]
    static let pauseKeepAlive: [UInt8] = [opPauseKeepAlive]
    static let statusQuery: [UInt8] = [opStatusQuery, 0x00]

    static func isReply(to request: [UInt8], reply: [UInt8]) -> Bool {
        guard let reqOp = request.first, reply.count >= 3 else { return false }
        return reply[0] == opReply && reply[1] == reqOp
    }

    static func isOk(_ reply: [UInt8]) -> Bool {
        reply.count >= 3 && reply[2] == 1
    }

    static func parseVersion(_ reply: [UInt8]) -> Capabilities? {
        guard reply.count >= 4, reply[0] == opReply, reply[1] == opVersion, reply[2] == 1 else { return nil }
        let ver = Int(reply[3])
        guard (1...3).contains(ver) else { return nil }
        let save = reply.count > 4 && reply[4] == 1 && ver >= 2
        let rep = reply.count > 5 && reply[5] == 1
        let recHr = reply.count > 6 && reply[6] == 1
        let flag = reply.count >= 11 ? HelioByteCodec.readU32LE(reply, at: 7) : 0
        return Capabilities(version: ver, supportsSave: save, supportsReport: rep, supportsRecoveryHr: recHr, configFlag: flag)
    }

    static func deviceSportType(_ sportType: Int, caps: Capabilities) -> UInt8 {
        if caps.version >= 3 { return UInt8(min(max(sportType, 1), 255)) }
        switch sportType {
        case 2: return 2
        case 4: return 3
        case 3: return 4
        default: return 1
        }
    }

    static func config(sportType: Int, caps: Capabilities, recoveryHr: Bool = true) -> [UInt8] {
        let devType = deviceSportType(sportType, caps: caps)
        var out: [UInt8] = [opConfig, devType, 0x00]
        if caps.supportsSave { out.append((caps.version >= 3 && devType >= 4) ? 1 : 0) }
        if caps.supportsRecoveryHr { out.append(recoveryHr ? 1 : 0) }
        return out
    }

    static func state(_ state: SessionState, startTime: Int64, elapsedSeconds: Int64, caps: Capabilities?) -> [UInt8] {
        let resolved: SessionState = (state == .abandon && caps?.version == 1) ? .stop : state
        var out: [UInt8] = [opState, resolved.rawValue]
        let elapsedU32 = UInt32(clamping: max(elapsedSeconds, 0))
        if resolved == .start {
            out.append(contentsOf: HelioByteCodec.u32LE(0x06)) // BIT_START_TIME | BIT_ELAPSED
            out.append(contentsOf: HelioByteCodec.u32LE(UInt32(clamping: max(startTime, 0))))
            out.append(contentsOf: HelioByteCodec.u32LE(elapsedU32))
        } else {
            out.append(contentsOf: HelioByteCodec.u32LE(0x04)) // BIT_ELAPSED
            out.append(contentsOf: HelioByteCodec.u32LE(elapsedU32))
        }
        return out
    }

    static func parsePush(_ payload: [UInt8]) -> Push? {
        guard !payload.isEmpty else { return nil }
        switch payload[0] {
        case pushDeviceState:
            guard payload.count >= 2, let st = SessionState(rawValue: payload[1]) else { return nil }
            return .stateChanged(st)
        case pushDeviceStatus:
            guard payload.count >= 2 else { return nil }
            return .status(payload[1])
        case pushDeviceData, pushDeviceData2:
            guard payload.count > 6 else { return nil }
            var r = HelioSequentialReader(payload, offset: 2)
            guard let mask = r.readU32LE() else { return nil }
            guard (mask & (1 << 5)) != 0 else { return nil }
            for bit in 0...3 where (mask & (1 << bit)) != 0 {
                guard r.readU32LE() != nil else { return nil }
            }
            guard let hrRaw = r.readU8() else { return nil }
            let hrInt = Int(hrRaw)
            if hrInt == 0 { return .data(heartRate: nil, noReading: true) }
            return .data(heartRate: (30...240).contains(hrInt) ? hrInt : nil, noReading: false)
        default:
            return nil
        }
    }

    /// Maps `HelioLiveSportType` raw Spanish name into Zepp `SportSummary` numeric sport type ID.
    static func zeppSportTypeId(forSportRawName name: String) -> Int {
        switch name.lowercased() {
        case "correr": return 1
        case "caminata": return 3
        case "ciclismo": return 4
        case "fuerza": return 22
        case "hiit": return 60
        case "funcional": return 14
        case "remo": return 23
        default: return 14
        }
    }
}

// MARK: - 5. Native Strap Readiness (Endpoint 0x0049)

struct HelioStrapReadiness: Equatable, Sendable {
    let dayEpoch: Int64
    let updatedAtEpoch: Int64
    let tzQuarters: Int8
    let status: Int
    let score: Int?
    let hrvScore: Int?
    let restingHrScore: Int?
    let skinTemperatureScore: Int?
    let breathingScore: Int?
    let physicalScore: Int?
    let mentalScore: Int?
    let sleepHrvMs: Int?
    let sleepRestingHrBpm: Int?
    let algorithmVersion: String
}

enum HelioReadinessCodec {
    static let opVersion: UInt8 = 0x00
    static let opScore: UInt8 = 0x08
    private static let scoreRecordSize = 44

    static let versionRequest: [UInt8] = [opVersion]

    static func parseVersion(_ reply: [UInt8]) -> Int? {
        guard reply.count >= 3, reply[0] == opVersion + 1 else { return nil }
        return Int(reply[2])
    }

    static func scoreRequest(sinceEpoch: Int64) -> [UInt8] {
        [opScore] + HelioByteCodec.u32LE(UInt32(clamping: max(sinceEpoch, 0)))
    }

    static func parseScores(_ reply: [UInt8]) -> [HelioStrapReadiness]? {
        guard reply.count >= 3, reply[0] == opScore + 1 else { return nil }
        guard reply[1] == 0 else { return [] }
        let count = Int(reply[2])
        var r = HelioSequentialReader(reply, offset: 3)
        var out: [HelioStrapReadiness] = []
        out.reserveCapacity(count)

        func pct(_ v: UInt8) -> Int? { v <= 100 ? Int(v) : nil }

        for _ in 0..<count {
            guard r.remaining >= scoreRecordSize else { break }
            guard let ts = r.readU32LE(),
                  let updated = r.readU32LE(),
                  let tz = r.readS8(),
                  let status = r.readU8(),
                  let hrv = r.readU8(),
                  let rhr = r.readU8(),
                  let _ = r.readU8(), // insightId
                  let alg = r.readU8(),
                  let algSub = r.readU8(),
                  let score = r.readU8(),
                  let phy = r.readU8(),
                  let ment = r.readU8(),
                  let hrvS = r.readU8(),
                  let skinS = r.readU8(),
                  let rhrS = r.readU8(),
                  let ahiS = r.readU8(),
                  r.readBytes(scoreRecordSize - 22) != nil else {
                break
            }
            out.append(HelioStrapReadiness(
                dayEpoch: Int64(ts),
                updatedAtEpoch: Int64(updated),
                tzQuarters: tz,
                status: Int(status),
                score: pct(score),
                hrvScore: pct(hrvS),
                restingHrScore: pct(rhrS),
                skinTemperatureScore: pct(skinS),
                breathingScore: pct(ahiS),
                physicalScore: pct(phy),
                mentalScore: pct(ment),
                sleepHrvMs: (1...254).contains(hrv) ? Int(hrv) : nil,
                sleepRestingHrBpm: (25...220).contains(rhr) ? Int(rhr) : nil,
                algorithmVersion: "\(alg).\(algSub)"
            ))
        }
        return out
    }
}

// MARK: - 6. PAI / Daily Exertion (Endpoint 0x0022 & GDSP Type 13)

struct HelioPaiRecord: Equatable, Sendable {
    let timestamp: Int64
    let version: Int
    let dailyPai: Double
    let totalPai: Double
    let lowMinutes: Int
    let mediumMinutes: Int
    let highMinutes: Int
    let restingHrBpm: Int?
    let maxHrBpm: Int?
}

enum HelioPaiCodec {
    static let opQuery: UInt8 = 0x0C
    static let opReply: UInt8 = 0x0D
    private static let channelRecordSize = 102

    static let versionRequest: [UInt8] = [0x00]

    static func parseVersion(_ reply: [UInt8]) -> Int? {
        guard reply.count > 2, reply[0] == 0x01 else { return nil }
        return Int(reply[2])
    }

    static func query(sinceEpoch: Int64) -> [UInt8] {
        [opQuery] + HelioByteCodec.u32LE(UInt32(clamping: max(sinceEpoch, 0)))
    }

    static func parseChannelReply(_ reply: [UInt8]) -> [HelioPaiRecord]? {
        guard !reply.isEmpty, reply[0] == opReply else { return nil }
        guard reply.count >= 3, reply[1] == 0 else { return [] }
        var out: [HelioPaiRecord] = []
        var off = 3
        while off + channelRecordSize <= reply.count {
            var slice = Array(reply[off..<(off + channelRecordSize)])
            let origVer = Int(slice[0])
            slice[0] = 5 // Full record width on channel 0x0022
            if let rec = parseGdspSingleRecord(slice, overrideVersion: origVer) {
                out.append(rec)
            }
            off += channelRecordSize
        }
        return out
    }

    static func parseGdspSingleRecord(_ payload: [UInt8], overrideVersion: Int? = nil) -> HelioPaiRecord? {
        var r = HelioSequentialReader(payload)
        guard let vByte = r.readU8(),
              let ts = r.readU32LE(),
              let _ = r.readU32LE() else { return nil } // tz
        // 7 daily scores (f32) + low/med/high PAI floats (3 * f32)
        for _ in 0..<10 { guard r.readF32LE() != nil else { return nil } }
        guard let lowM = r.readU16LE(),
              let medM = r.readU16LE(),
              let highM = r.readU16LE(),
              let daily = r.readF32LE(),
              let total = r.readF32LE(),
              let rhr = r.readU16LE(),
              let maxHr = r.readU16LE() else { return nil }
        let ver = overrideVersion ?? Int(vByte)
        return HelioPaiRecord(
            timestamp: Int64(ts),
            version: ver,
            dailyPai: Double(daily.isFinite ? max(daily, 0) : 0),
            totalPai: Double(total.isFinite ? max(total, 0) : 0),
            lowMinutes: Int(lowM),
            mediumMinutes: Int(medM),
            highMinutes: Int(highM),
            restingHrBpm: (30...130).contains(Int(rhr)) ? Int(rhr) : nil,
            maxHrBpm: (90...230).contains(Int(maxHr)) ? Int(maxHr) : nil
        )
    }
}

// MARK: - 7. Minimal Protobuf Reader & Extended GDSP History Records (Types 5, 6, 13, 18, 39, 59, 61, 70, 74, 76, 87)

struct HelioProtoMessage {
    var ints: [Int: Int64] = [:]
    var floats: [Int: Float] = [:]
    var messages: [Int: HelioProtoMessage] = [:]

    func intValue(_ field: Int) -> Int? {
        ints[field].map { Int(clamping: $0) }
    }

    static func parse(_ bytes: [UInt8], start: Int = 0, end: Int? = nil, depth: Int = 0) -> HelioProtoMessage? {
        guard depth <= 6 else { return nil }
        let limit = min(end ?? bytes.count, bytes.count)
        guard start >= 0, start <= limit else { return nil }
        var i = start
        var msg = HelioProtoMessage()

        func readVarint() -> UInt64? {
            var res: UInt64 = 0
            var shift: UInt64 = 0
            while i < limit {
                let c = bytes[i]
                i += 1
                res |= UInt64(c & 0x7F) << shift
                if (c & 0x80) == 0 { return res }
                shift += 7
                if shift >= 64 { return nil }
            }
            return nil
        }

        while i < limit {
            guard let key = readVarint() else { return nil }
            let field = Int(key >> 3)
            let wireType = Int(key & 0x07)
            switch wireType {
            case 0: // varint
                guard let v = readVarint() else { return nil }
                msg.ints[field] = Int64(bitPattern: v)
            case 1: // 64-bit fixed
                guard i + 8 <= limit else { return nil }
                i += 8
            case 2: // length-delimited
                guard let lenU64 = readVarint() else { return nil }
                let len = Int(clamping: lenU64)
                guard len >= 0, len <= limit - i else { return nil }
                if let sub = parse(bytes, start: i, end: i + len, depth: depth + 1) {
                    msg.messages[field] = sub
                }
                i += len
            case 5: // 32-bit fixed / float
                guard i + 4 <= limit else { return nil }
                let bits = HelioByteCodec.readU32LE(bytes, at: i)
                msg.floats[field] = Float(bitPattern: bits)
                i += 4
            default:
                return nil
            }
        }
        return i == limit ? msg : nil
    }
}

struct HelioWorkoutSummaryRecord: Equatable, Sendable {
    let timestamp: Int64 // trackId (workout start epoch)
    let sportType: Int
    let subtype: Int?
    let totalTimeSec: Int?
    let exerciseTimeSec: Int?
    let calories: Int?
    let averageHr: Int?
    let maxHr: Int?
    let minHr: Int?
    let aerobicTE: Double?
    let anaerobicTE: Double?
    let trainingLoad: Int?
    let vo2max: Int?
    let steps: Int?

    var spanishTitleAndCategory: (title: String, category: String) {
        switch sportType {
        case 1: return ("Carrera al aire libre (Helio)", "Cardio")
        case 2: return ("Cinta de correr (Helio)", "Cardio")
        case 3: return ("Caminata (Helio)", "Cardio")
        case 4: return ("Ciclismo exterior (Helio)", "Cardio")
        case 5: return ("Ciclismo indoor (Helio)", "Cardio")
        case 6: return ("Natación en piscina (Helio)", "Cardio")
        case 7: return ("Natación aguas abiertas (Helio)", "Cardio")
        case 8: return ("Elíptica (Helio)", "Cardio")
        case 9: return ("Trail Running (Helio)", "Cardio")
        case 10: return ("Senderismo (Helio)", "Cardio")
        case 14: return ("Entreno libre (Helio)", "Fuerza")
        case 22: return ("Fuerza (Helio)", "Fuerza")
        case 23: return ("Remo indoor (Helio)", "Cardio")
        case 60: return ("HIIT (Helio)", "Cardio")
        default: return ("Entreno Helio (#\(sportType))", "Cardio")
        }
    }
}

struct HelioWorkoutDetailRecord: Equatable, Sendable {
    let trackId: Int64
    /// 1 Hz samples as `(epochSec, bpm)` including the strap's 180-second post-workout recovery tail.
    let heartRateSamples: [(epochSec: Int64, bpm: Int)]

    static func == (lhs: HelioWorkoutDetailRecord, rhs: HelioWorkoutDetailRecord) -> Bool {
        guard lhs.trackId == rhs.trackId, lhs.heartRateSamples.count == rhs.heartRateSamples.count else { return false }
        for (a, b) in zip(lhs.heartRateSamples, rhs.heartRateSamples) {
            if a.epochSec != b.epochSec || a.bpm != b.bpm { return false }
        }
        return true
    }
}

struct HelioSportEffectRecord: Equatable, Sendable {
    let timestamp: Int64 // workout end epoch
    let maxHr: Int?
    let epoc: Double?
    let vo2max: Double?
    let aerobicTE: Double?
    let anaerobicTE: Double?
    let recoveryTimeMinutes: Int?
    let trainingLoadWeekly: Double?
    let trainingLoadMonthly: Double?
}

struct HelioRecoveryHrRecord: Equatable, Sendable {
    let trackId: Int64
    let hrSamplesBpm: [Int]
}

struct HelioSecondHrRecord: Equatable, Sendable {
    let timestamp: Int64
    let bpm: Int
}

struct HelioDailyMaxHrRecord: Equatable, Sendable {
    let timestamp: Int64
    let maxHrBpm: Int
}

struct HelioOsaResultRecord: Equatable, Sendable {
    let belongTime: Int64
    let odiScore: Int
    let desaturationCount: Int
}

enum HelioExtendedGdspParsers {
    private static let protobufSummaryMagic: UInt16 = 0x8000

    /// Type 5 (`SPORT_SUMMARY`): `u16 version` (`0x8000` = protobuf) + `SportSummaryMessage`.
    static func parseWorkoutSummary(payload: [UInt8], headerTime: Int64) -> (record: HelioWorkoutSummaryRecord?, nextCursor: Int64?) {
        guard payload.count > 2 else { return (nil, nil) }
        let ver = HelioByteCodec.readU16LE(payload, at: 0)
        guard ver == protobufSummaryMagic,
              let m = HelioProtoMessage.parse(payload, start: 2),
              let typeMsg = m.messages[3],
              let sportType = typeMsg.intValue(1) else {
            return (nil, headerTime + 1)
        }
        let recMsg = m.messages[2]
        let timeMsg = m.messages[7]
        let hrMsg = m.messages[19]
        let otherMsg = m.messages[21]
        let start = recMsg?.ints[1].flatMap { $0 > 0 ? $0 : nil } ?? headerTime
        func validHr(_ v: Int?) -> Int? { v.flatMap { (30...235).contains($0) ? $0 : nil } }
        let rec = HelioWorkoutSummaryRecord(
            timestamp: start,
            sportType: sportType,
            subtype: typeMsg.intValue(2),
            totalTimeSec: timeMsg?.intValue(1),
            exerciseTimeSec: timeMsg?.intValue(2),
            calories: m.messages[16]?.intValue(1),
            averageHr: validHr(hrMsg?.intValue(1)),
            maxHr: validHr(hrMsg?.intValue(2)),
            minHr: validHr(hrMsg?.intValue(3)),
            aerobicTE: otherMsg?.floats[4].map(Double.init),
            anaerobicTE: otherMsg?.floats[5].map(Double.init),
            trainingLoad: otherMsg?.intValue(6),
            vo2max: otherMsg?.intValue(7).flatMap { $0 > 0 ? $0 : nil },
            steps: m.messages[11]?.intValue(4)
        )
        return (rec, start + 1)
    }

    /// Type 6 (`SPORT_DETAIL`): TLV stream (Tag 1 = TimeStamp u64 ms, Tag 8 = 1 Hz HR offset u16 ms + bpm u8).
    static func parseWorkoutDetail(payload: [UInt8], trackId: Int64) -> HelioWorkoutDetailRecord? {
        var r = HelioSequentialReader(payload)
        var baseMs: Int64? = nil
        var hrSamples: [(epochSec: Int64, bpm: Int)] = []

        while r.remaining > 0 {
            guard let b0 = r.readU8() else { break }
            var tag = Int(b0 & 0x1F)
            if tag == 0x1F {
                tag = Int(b0)
                var k = 1
                while let c = r.readU8() {
                    tag |= Int(c & 0x7F) << (8 * k)
                    k += 1
                    if (c & 0x80) == 0 || k > 3 { break }
                }
            }
            guard let l0 = r.readU8() else { break }
            let len: Int
            if (l0 & 0x80) == 0 {
                len = Int(l0)
            } else {
                let countBytes = Int(l0 & 0x7F)
                guard countBytes > 0 && countBytes <= 4 else { break }
                var acc = 0
                var ok = true
                for _ in 0..<countBytes {
                    guard let b = r.readU8() else { ok = false; break }
                    acc = (acc << 8) | Int(b)
                }
                guard ok else { break }
                len = acc
            }
            guard len >= 0, let nodeBytes = r.readBytes(len) else { break }
            if tag == 1 && len >= 12 {
                let lo = UInt64(HelioByteCodec.readU32LE(nodeBytes, at: 4))
                let hi = UInt64(HelioByteCodec.readU32LE(nodeBytes, at: 8))
                baseMs = Int64(bitPattern: lo | (hi << 32))
            } else if tag == 8 && len >= 3, let base = baseMs {
                let offMs = Int64(HelioByteCodec.readU16LE(nodeBytes, at: 0))
                let bpm = Int(nodeBytes[2])
                if (30...235).contains(bpm) {
                    hrSamples.append((epochSec: (base + offMs) / 1000, bpm: bpm))
                }
            }
        }
        guard !hrSamples.isEmpty else { return nil }
        return HelioWorkoutDetailRecord(trackId: trackId, heartRateSamples: hrSamples)
    }

    /// Type 59 (`SPORT_EFFECT`): bare `SportEffectMessage` protobuf.
    static func parseSportEffect(payload: [UInt8], headerTime: Int64) -> (records: [HelioSportEffectRecord], nextCursor: Int64?) {
        guard !payload.isEmpty, let m = HelioProtoMessage.parse(payload) else { return ([], nil) }
        let endTs = m.ints[26].flatMap { $0 > 0 ? $0 : nil } ?? headerTime
        let rec = HelioSportEffectRecord(
            timestamp: endTs,
            maxHr: m.intValue(4).flatMap { (30...235).contains($0) ? $0 : nil },
            epoc: m.floats[6].map(Double.init),
            vo2max: m.floats[7].flatMap { $0 > 0 ? Double($0) : nil },
            aerobicTE: m.floats[8].map(Double.init),
            anaerobicTE: m.floats[9].map(Double.init),
            recoveryTimeMinutes: m.intValue(11),
            trainingLoadWeekly: m.floats[15].map(Double.init),
            trainingLoadMonthly: m.floats[16].map(Double.init)
        )
        return ([rec], max(endTs, headerTime) + 1)
    }

    /// Type 70 (`RECOVERY_HR`): blocks `trackId u32, count u32, hr[count]`.
    static func parseRecoveryHr(payload: [UInt8]) -> (records: [HelioRecoveryHrRecord], nextCursor: Int64?) {
        var r = HelioSequentialReader(payload)
        var out: [HelioRecoveryHrRecord] = []
        var maxTrack: Int64? = nil
        while r.remaining >= 8 {
            guard let track = r.readU32LE(), let cnt = r.readU32LE() else { break }
            let countInt = Int(clamping: cnt)
            guard countInt >= 0, countInt <= r.remaining, let hrs = r.readBytes(countInt) else { break }
            let valid = hrs.map(Int.init).filter { (30...235).contains($0) }
            let t64 = Int64(track)
            if !valid.isEmpty {
                out.append(HelioRecoveryHrRecord(trackId: t64, hrSamplesBpm: valid))
            }
            maxTrack = max(maxTrack ?? t64, t64)
        }
        return (out, maxTrack.map { $0 + 1 })
    }

    /// Type 76 (`SEC_HR`): 5-byte `ts u32, hr u8`.
    static func parseSecondHr(payload: [UInt8]) -> (records: [HelioSecondHrRecord], nextCursor: Int64?) {
        let count = payload.count / 5
        guard count > 0 else { return ([], nil) }
        var out: [HelioSecondHrRecord] = []
        out.reserveCapacity(count)
        var maxTs: Int64? = nil
        for i in 0..<count {
            let o = i * 5
            let ts = Int64(HelioByteCodec.readU32LE(payload, at: o))
            let hr = Int(payload[o + 4])
            if (30...235).contains(hr) {
                out.append(HelioSecondHrRecord(timestamp: ts, bpm: hr))
            }
            maxTs = max(maxTs ?? ts, ts)
        }
        return (out, maxTs.map { $0 + 1 })
    }

    /// Type 87 (`SEC_HR_V2`): blocks `start_ts u32, count u16, hr[count]` with trailing 0xFF padding trimmed.
    static func parseSecondHrV2(payload: [UInt8]) -> (records: [HelioSecondHrRecord], nextCursor: Int64?) {
        var r = HelioSequentialReader(payload)
        var byTs: [Int64: Int] = [:]
        var maxTs: Int64? = nil
        while r.remaining >= 6 {
            guard let startU32 = r.readU32LE(), let cntU16 = r.readU16LE() else { break }
            let cnt = Int(cntU16)
            if cnt == 0 { continue }
            guard cnt <= r.remaining, let hrs = r.readBytes(cnt) else { break }
            var n = cnt
            while n > 0 && hrs[n - 1] == 0xFF { n -= 1 }
            let start = Int64(startU32)
            for k in 0..<n {
                let ts = start + Int64(k)
                let bpm = Int(hrs[k])
                if (30...235).contains(bpm) {
                    byTs[ts] = bpm
                }
                maxTs = max(maxTs ?? ts, ts)
            }
        }
        let sorted = byTs.keys.sorted().map { HelioSecondHrRecord(timestamp: $0, bpm: byTs[$0]!) }
        return (sorted, maxTs.map { $0 + 1 })
    }

    /// Type 18 (`PRESSURE_SINGLE`): 5-byte `ts u32, stress u8` (strict multiple of 5).
    static func parseStressSingle(payload: [UInt8]) -> (records: [HelioStressRecord], nextCursor: Int64?) {
        guard !payload.isEmpty, payload.count % 5 == 0 else { return ([], nil) }
        let count = payload.count / 5
        var out: [HelioStressRecord] = []
        var maxTs: Int64? = nil
        for i in 0..<count {
            let o = i * 5
            let ts = Int64(HelioByteCodec.readU32LE(payload, at: o))
            let v = Int(payload[o + 4])
            if (1...100).contains(v) {
                out.append(HelioStressRecord(timestamp: ts, stress: v))
            }
            maxTs = max(maxTs ?? ts, ts)
        }
        return (out, maxTs.map { $0 + 1 })
    }

    /// Type 61 (`DAILY_MAX_HR`): 6-byte `ts u32, tz i8, maxHr u8`.
    static func parseDailyMaxHr(payload: [UInt8]) -> (records: [HelioDailyMaxHrRecord], nextCursor: Int64?) {
        let count = payload.count / 6
        guard count > 0 else { return ([], nil) }
        var out: [HelioDailyMaxHrRecord] = []
        var maxTs: Int64? = nil
        for i in 0..<count {
            let o = i * 6
            let ts = Int64(HelioByteCodec.readU32LE(payload, at: o))
            let hr = Int(payload[o + 5])
            if (70...235).contains(hr) {
                out.append(HelioDailyMaxHrRecord(timestamp: ts, maxHrBpm: hr))
            }
            maxTs = max(maxTs ?? ts, ts)
        }
        return (out, maxTs.map { $0 + 1 })
    }

    /// Type 74 (`OSA_RESULT`): 2896-byte ODI record (`belongTime u32`, `valid u32`, `refined u32`, `odiScore u8`, `disp u8`, `ver u8`, `num u8`, 240 × 12B events).
    static func parseOsaResult(payload: [UInt8]) -> (records: [HelioOsaResultRecord], nextCursor: Int64?) {
        let recSize = 16 + 240 * 12
        let count = payload.count / recSize
        guard count > 0 else { return ([], nil) }
        var out: [HelioOsaResultRecord] = []
        var maxTs: Int64? = nil
        for i in 0..<count {
            let o = i * recSize
            let belong = Int64(HelioByteCodec.readU32LE(payload, at: o))
            let score = Int(payload[o + 12])
            let num = Int(payload[o + 15])
            if belong > 1_577_836_800 {
                out.append(HelioOsaResultRecord(belongTime: belong, odiScore: score, desaturationCount: num))
                maxTs = max(maxTs ?? belong, belong)
            }
        }
        return (out, maxTs.map { $0 + 1 })
    }

    /// Type 13 (`PAI`): whole payload is one PAI record.
    static func parsePai(payload: [UInt8]) -> (records: [HelioPaiRecord], nextCursor: Int64?) {
        guard let rec = HelioPaiCodec.parseGdspSingleRecord(payload) else { return ([], nil) }
        return ([rec], rec.timestamp + 1)
    }
}
