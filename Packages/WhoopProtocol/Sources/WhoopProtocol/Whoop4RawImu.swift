import Foundation

// Whoop4RawImu.swift — Hardware-verified 100 Hz 6-axis raw IMU decoder for WHOOP 4.0
// (`REALTIME_RAW_DATA`, packet type 43 / 0x2B, payload data_len = 1917) plus unified
// dual-family dispatcher (`WhoopRawImuDecoder`) supporting both WHOOP 4.0 and WHOOP 5.0/MG.
//
// Verified WHOOP 4.0 layout (from `whoop_protocol.json` variant "1917", Gen4 motion_capture + 720 deg gyro calib):
//   @0    0xAA SOF, @1..2 u16 LE length (= 1924 -> data_len = 1917), @3 CRC8, @4 = 43 (0x2B), @5 seq
//   @11   u32 LE device epoch seconds
//   @21   u8     heart_rate (bpm)
//   @22   u8     rr_count (0...4)
//   @23   4×u16  rr_intervals (ms)
//   @89   100×i16 accelX   @289 100×i16 accelY   @489 100×i16 accelZ   scale 1/4096 g/LSB
//   @692  100×i16 gyroX    @892 100×i16 gyroY    @1092 100×i16 gyroZ   scale 2000/32768 (°/s)/LSB (±2000 dps)

/// Unified 1-second 100 Hz 6-axis IMU batch decoded from either WHOOP 4.0 or WHOOP 5.0/MG.
public struct WhoopImuBatch: Equatable, Sendable {
    public let baseTs: Int
    public let sampleRateHz: Int
    public let samples: [RawImuSample]
    public let hrBpm: Int?
    public let rrMs: [Int]

    public init(
        baseTs: Int,
        sampleRateHz: Int,
        samples: [RawImuSample],
        hrBpm: Int? = nil,
        rrMs: [Int] = []
    ) {
        self.baseTs = baseTs
        self.sampleRateHz = sampleRateHz
        self.samples = samples
        self.hrBpm = hrBpm
        self.rrMs = rrMs
    }
}

public enum Whoop4RawImu {
    public static let packetType: UInt8 = 43 // 0x2B REALTIME_RAW_DATA
    public static let expectedDataLen: Int = 1917
    public static let sampleCount: Int = 100
    public static let accelScale: Double = 1.0 / 4096.0       // g per LSB
    public static let gyroScale: Double = 2000.0 / 32768.0    // deg/s per LSB (±2000 dps)

    // Frame-absolute offsets (including 4-byte WHOOP 4.0 SOF/len/CRC8 header)
    static let tsOff = 11
    static let hrOff = 21
    static let rrCountOff = 22
    static let rrFirstOff = 23
    static let axOff = 89
    static let ayOff = 289
    static let azOff = 489
    static let gxOff = 692
    static let gyOff = 892
    static let gzOff = 1092
    static let minRequiredBytes = gzOff + 2 * sampleCount // 1292

    /// Decodes a validated WHOOP 4.0 type-43 (1917-byte payload) frame into 100 6-axis IMU samples + HR/RR.
    public static func decode(_ f: [UInt8]) -> WhoopImuBatch? {
        guard f.count >= minRequiredBytes,
              f[0] == 0xAA,
              f[4] == packetType else {
            return nil
        }
        let declaredLen = u16(f, 1)
        let dataLen = declaredLen - 7
        guard dataLen == expectedDataLen else { return nil }

        let baseTs = Int(u32(f, tsOff))
        let rawHr = Int(f[hrOff])
        let hrBpm: Int? = (28...235).contains(rawHr) ? rawHr : nil

        let rrCount = min(Int(f[rrCountOff]), 4)
        var rrMs: [Int] = []
        rrMs.reserveCapacity(rrCount)
        for i in 0..<rrCount {
            let v = u16(f, rrFirstOff + i * 2)
            if (250...2200).contains(v) {
                rrMs.append(v)
            }
        }

        var samples: [RawImuSample] = []
        samples.reserveCapacity(sampleCount)
        for i in 0..<sampleCount {
            let o = 2 * i
            samples.append(RawImuSample(
                ax: Double(i16(f, axOff + o)) * accelScale,
                ay: Double(i16(f, ayOff + o)) * accelScale,
                az: Double(i16(f, azOff + o)) * accelScale,
                gx: Double(i16(f, gxOff + o)) * gyroScale,
                gy: Double(i16(f, gyOff + o)) * gyroScale,
                gz: Double(i16(f, gzOff + o)) * gyroScale
            ))
        }

        return WhoopImuBatch(
            baseTs: baseTs,
            sampleRateHz: sampleCount,
            samples: samples,
            hrBpm: hrBpm,
            rrMs: rrMs
        )
    }

    private static func u16(_ f: [UInt8], _ o: Int) -> Int {
        Int(f[o]) | (Int(f[o + 1]) << 8)
    }

    private static func u32(_ f: [UInt8], _ o: Int) -> UInt32 {
        UInt32(f[o]) | (UInt32(f[o + 1]) << 8) | (UInt32(f[o + 2]) << 16) | (UInt32(f[o + 3]) << 24)
    }

    private static func i16(_ f: [UInt8], _ o: Int) -> Int {
        let v = u16(f, o)
        return v >= 32768 ? v - 65536 : v
    }
}

/// Family-aware 100 Hz 6-axis IMU frame decoder supporting both WHOOP 4.0 and WHOOP 5.0/MG.
public enum WhoopRawImuDecoder {
    public static func decode(rawFrame: [UInt8], family: DeviceFamily) -> WhoopImuBatch? {
        switch family {
        case .whoop4:
            return Whoop4RawImu.decode(rawFrame)
        case .whoop5:
            guard let f5 = Whoop5RawImu.decode(rawFrame) else { return nil }
            return WhoopImuBatch(
                baseTs: f5.baseTs,
                sampleRateHz: f5.sampleRateHz,
                samples: f5.samples,
                hrBpm: nil,
                rrMs: []
            )
        }
    }
}
