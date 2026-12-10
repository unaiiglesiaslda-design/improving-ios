import Foundation

// Whoop4RawOptical.swift — Hardware-verified ~437 Hz raw green-LED AC-coupled PPG optical decoder
// for WHOOP 4.0 (`REALTIME_RAW_DATA`, packet type 43 / 0x2B, payload data_len = 1921).
//
// Verified WHOOP 4.0 layout (from `whoop_protocol.json` variant "1921", Gen4 optical_capture.jsonl):
//   @0     0xAA SOF, @1..2 u16 LE length (= 1928 -> data_len = 1921), @3 CRC8, @4 = 43 (0x2B), @5 seq
//   @11    u32 LE device epoch seconds
//   @15..41 optical config header (kept raw)
//   @42    419 × 4-byte records:
//            bytes[0..2] = signed 24-bit LE AC-coupled PPG sample (`s24`)
//            byte[3]     = aux status/exposure byte (kept raw)
//   sample rate ≈ 437 Hz (~0.96 s per packet).

/// One decoded ~437 Hz raw optical PPG packet from WHOOP 4.0 (`REALTIME_RAW_DATA` variant `1921`).
public struct WhoopOpticalBatch: Equatable, Sendable {
    public let baseTs: Int
    public let sampleRateHz: Int
    /// Signed 24-bit AC-coupled green-LED PPG samples (`~419` samples/pkt @ `~437 Hz`).
    public let samples: [Int32]
    /// Raw aux byte[3] from each 4-byte record.
    public let auxBytes: [UInt8]
    /// Decimated normalized waveform (`-1.0 ... +1.0`, ~42 points/pkt ≈ 44 Hz) ready for smooth 60 FPS rendering.
    public let normalizedWave: [Float]
    /// Robust peak-to-peak AC amplitude (raw s24 counts, p95 - p05 to ignore single-sample spikes).
    public let peakToPeakRaw: Double
    /// Instantaneous pulse strength / perfusion score (`0...100`), 0 on air flatline.
    public let perfusionPct: Int
    /// True when rhythmic AC pulsatility clearly exceeds off-wrist / air noise floor.
    public let pulseDetected: Bool

    public init(
        baseTs: Int,
        sampleRateHz: Int = Whoop4RawOptical.sampleRateHz,
        samples: [Int32],
        auxBytes: [UInt8] = [],
        normalizedWave: [Float] = [],
        peakToPeakRaw: Double = 0,
        perfusionPct: Int = 0,
        pulseDetected: Bool = false
    ) {
        self.baseTs = baseTs
        self.sampleRateHz = sampleRateHz
        self.samples = samples
        self.auxBytes = auxBytes
        self.normalizedWave = normalizedWave
        self.peakToPeakRaw = peakToPeakRaw
        self.perfusionPct = perfusionPct
        self.pulseDetected = pulseDetected
    }
}

public enum Whoop4RawOptical {
    public static let packetType: UInt8 = 43 // 0x2B REALTIME_RAW_DATA
    public static let expectedDataLen: Int = 1921
    public static let sampleCount: Int = 419
    public static let sampleRateHz: Int = 437

    // Frame-absolute offsets (including 4-byte WHOOP 4.0 SOF/len/CRC8 header)
    static let tsOff = 11
    static let ppgOff = 42
    static let ppgStride = 4
    static let minRequiredBytes = ppgOff + ppgStride * 32 // require at least 32 valid samples

    /// Decodes a WHOOP 4.0 type-43 optical frame (`data_len == 1921`) into 419 signed 24-bit PPG samples
    /// plus a decimated ~44 Hz normalized waveform and pulse-strength metrics.
    public static func decode(_ f: [UInt8]) -> WhoopOpticalBatch? {
        guard f.count >= minRequiredBytes,
              f[0] == 0xAA,
              f[4] == packetType else {
            return nil
        }
        let declaredLen = u16(f, 1)
        let dataLen = declaredLen - 7
        guard dataLen == expectedDataLen else { return nil }

        // Respect D7 payload limit so we never read out of the 4-byte CRC32 trailer
        let limit = min(declaredLen, f.count)
        guard limit >= ppgOff + ppgStride * 32 else { return nil }

        let baseTs = Int(u32(f, tsOff))
        let maxReadable = min(sampleCount, (limit - ppgOff) / ppgStride)
        guard maxReadable >= 32 else { return nil }

        var samples: [Int32] = []
        var auxBytes: [UInt8] = []
        samples.reserveCapacity(maxReadable)
        auxBytes.reserveCapacity(maxReadable)

        for i in 0..<maxReadable {
            let off = ppgOff + i * ppgStride
            let v = s24(f, off)
            samples.append(Int32(v))
            auxBytes.append(f[off + 3])
        }

        let summary = summarizeBatch(samples)
        return WhoopOpticalBatch(
            baseTs: baseTs,
            sampleRateHz: sampleRateHz,
            samples: samples,
            auxBytes: auxBytes,
            normalizedWave: summary.normalizedWave,
            peakToPeakRaw: summary.peakToPeakRaw,
            perfusionPct: summary.perfusionPct,
            pulseDetected: summary.pulseDetected
        )
    }

    /// Computes robust AC amplitude, perfusion score, and 10x decimated normalized waveform (~44 Hz) from raw s24 samples.
    public static func summarizeBatch(_ samples: [Int32]) -> (
        normalizedWave: [Float],
        peakToPeakRaw: Double,
        perfusionPct: Int,
        pulseDetected: Bool
    ) {
        guard !samples.isEmpty else { return ([], 0, 0, false) }

        let doubles = samples.map(Double.init)
        let mean = doubles.reduce(0.0, +) / Double(doubles.count)
        let centered = doubles.map { $0 - mean }

        let sorted = centered.sorted()
        let n = sorted.count
        let p05 = sorted[max(0, min(n - 1, Int(Double(n - 1) * 0.05)))]
        let p95 = sorted[max(0, min(n - 1, Int(Double(n - 1) * 0.95)))]
        let peakToPeak = max(0.0, p95 - p05)

        // Air / off-wrist flatline stays near ~0–120 counts; solid wrist green PPG pulses range ~600–25,000+ counts.
        let pulseDetected = peakToPeak >= 240.0
        let perfusionPct: Int = {
            guard peakToPeak >= 120.0 else { return 0 }
            // Logarithmic perceptual scale: 250 -> ~15%, 1,500 -> ~50%, 6,000 -> ~78%, >= 18,000 -> 100%
            let logNorm = (log10(peakToPeak) - 2.08) / (4.26 - 2.08)
            return min(100, max(5, Int((logNorm * 100.0).rounded())))
        }()

        // 10× boxcar decimation (~437 Hz -> ~43.7 Hz, ~42 smooth points per second)
        let strideLen = 10
        let halfRange = max(peakToPeak * 0.55, 250.0)
        var wave: [Float] = []
        wave.reserveCapacity((centered.count + strideLen - 1) / strideLen)
        var idx = 0
        while idx < centered.count {
            let end = min(idx + strideLen, centered.count)
            var sum = 0.0
            for j in idx..<end { sum += centered[j] }
            let avg = sum / Double(end - idx)
            let clamped = max(-1.0, min(1.0, avg / halfRange))
            wave.append(Float(clamped))
            idx = end
        }
        return (wave, peakToPeak, perfusionPct, pulseDetected)
    }

    private static func u16(_ f: [UInt8], _ o: Int) -> Int {
        Int(f[o]) | (Int(f[o + 1]) << 8)
    }

    private static func u32(_ f: [UInt8], _ o: Int) -> UInt32 {
        UInt32(f[o]) | (UInt32(f[o + 1]) << 8) | (UInt32(f[o + 2]) << 16) | (UInt32(f[o + 3]) << 24)
    }

    private static func s24(_ f: [UInt8], _ o: Int) -> Int {
        let v = Int(f[o]) | (Int(f[o + 1]) << 8) | (Int(f[o + 2]) << 16)
        return (v & 0x800000) != 0 ? v - 0x1000000 : v
    }
}

/// Rolling analyzer over ~8 seconds of decimated ~44 Hz WHOOP 4.0 optical PPG samples to estimate
/// live pulse rate (BPM), optical signal clarity (0...100%), and respiratory baseline modulation (rpm).
public struct WhoopOpticalLiveMetrics: Equatable, Sendable {
    public let estimatedBpm: Int?
    public let estimatedRespRpm: Double?
    public let signalQualityPct: Int
    public let perfusionPct: Int
    public let pulseDetected: Bool
    public let waveformTail: [Float]

    public static let empty = WhoopOpticalLiveMetrics(
        estimatedBpm: nil,
        estimatedRespRpm: nil,
        signalQualityPct: 0,
        perfusionPct: 0,
        pulseDetected: false,
        waveformTail: []
    )
}

public struct WhoopOpticalWaveAnalyzer: Sendable {
    /// Decimated sample rate (`437 Hz / 10 ≈ 43.7 Hz`).
    public let decimatedRateHz: Double = 43.7
    private var ring: [Double] = []
    private var lastPerfusionPct: Int = 0
    private var lastPulseDetected: Bool = false
    private let maxSamples: Int = 360 // ~8.2 s at 43.7 Hz
    private let displaySamples: Int = 132 // ~3.0 s oscilloscope sweep

    public init() {}

    public mutating func reset() {
        ring.removeAll(keepingCapacity: true)
        lastPerfusionPct = 0
        lastPulseDetected = false
    }

    /// Appends one decoded `WhoopOpticalBatch` and returns updated live PPG pulse/respiration/waveform metrics.
    @discardableResult
    public mutating func ingest(_ batch: WhoopOpticalBatch) -> WhoopOpticalLiveMetrics {
        lastPerfusionPct = batch.perfusionPct
        lastPulseDetected = batch.pulseDetected
        let pts = batch.normalizedWave
        if !pts.isEmpty {
            ring.append(contentsOf: pts.map(Double.init))
            if ring.count > maxSamples {
                ring.removeFirst(ring.count - maxSamples)
            }
        }
        return currentMetrics()
    }

    public func currentMetrics() -> WhoopOpticalLiveMetrics {
        let tail = ring.suffix(displaySamples).map(Float.init)
        guard lastPulseDetected, ring.count >= 80 else {
            return WhoopOpticalLiveMetrics(
                estimatedBpm: nil,
                estimatedRespRpm: nil,
                signalQualityPct: lastPulseDetected ? max(15, lastPerfusionPct / 2) : 0,
                perfusionPct: lastPerfusionPct,
                pulseDetected: lastPulseDetected,
                waveformTail: tail
            )
        }

        // Remove slow linear drift / DC offset over the current analysis buffer
        let n = ring.count
        let mean = ring.reduce(0.0, +) / Double(n)
        let centered = ring.map { $0 - mean }
        let energy = centered.reduce(0.0) { $0 + $1 * $1 }
        guard energy > 1e-6 else {
            return WhoopOpticalLiveMetrics(
                estimatedBpm: nil,
                estimatedRespRpm: nil,
                signalQualityPct: 0,
                perfusionPct: lastPerfusionPct,
                pulseDetected: false,
                waveformTail: tail
            )
        }

        // 1. Autocorrelation for cardiac pulse rate in [38, 195] bpm -> lag in [13, 69] samples @ 43.7 Hz
        let minLag = max(12, Int((decimatedRateHz * 60.0 / 195.0).rounded(.down)))
        let maxLag = min(n / 2 - 2, Int((decimatedRateHz * 60.0 / 38.0).rounded(.up)))
        var bestLag = -1
        var bestCorr = -1.0
        if maxLag > minLag {
            for lag in minLag...maxLag {
                let count = n - lag
                var dot = 0.0
                var normA = 0.0
                var normB = 0.0
                for i in 0..<count {
                    let a = centered[i]
                    let b = centered[i + lag]
                    dot += a * b
                    normA += a * a
                    normB += b * b
                }
                let denom = sqrt(normA * normB)
                guard denom > 1e-9 else { continue }
                let r = dot / denom
                if r > bestCorr {
                    bestCorr = r
                    bestLag = lag
                }
            }
        }

        let estimatedBpm: Int?
        let qualityPct: Int
        if bestLag > 0 && bestCorr >= 0.30 {
            let bpm = (decimatedRateHz * 60.0) / Double(bestLag)
            estimatedBpm = (35.0...205.0).contains(bpm) ? Int(bpm.rounded()) : nil
            let corrScore = min(1.0, max(0.0, (bestCorr - 0.20) / 0.72))
            qualityPct = min(100, max(10, Int((corrScore * 75.0 + Double(lastPerfusionPct) * 0.25).rounded())))
        } else {
            estimatedBpm = nil
            qualityPct = min(45, max(5, lastPerfusionPct / 2))
        }

        // 2. Low-frequency respiratory modulation (0.12–0.42 Hz = 7.2–25.2 rpm) on ~6+ seconds of PPG envelope
        let estimatedRespRpm: Double? = {
            guard n >= 240, estimatedBpm != nil else { return nil }
            // Smooth moving-average envelope (~0.5 s window = 22 samples) to suppress cardiac fundamental
            let win = 22
            guard n > win + 40 else { return nil }
            var env: [Double] = []
            env.reserveCapacity(n - win)
            var runSum = 0.0
            for i in 0..<win { runSum += abs(centered[i]) }
            env.append(runSum / Double(win))
            for i in win..<n {
                runSum += abs(centered[i]) - abs(centered[i - win])
                env.append(runSum / Double(win))
            }
            let envMean = env.reduce(0.0, +) / Double(env.count)
            let envZero = env.map { $0 - envMean }
            let m = envZero.count
            // Coarse DFT sweep across 8...24 rpm (0.133...0.400 Hz)
            var bestFreq = 0.0
            var bestPow = 0.0
            var allPows: [Double] = []
            let steps = 33
            for k in 0..<steps {
                let freq = 0.133 + (0.400 - 0.133) * Double(k) / Double(steps - 1)
                let omega = 2.0 * Double.pi * freq / decimatedRateHz
                var re = 0.0
                var im = 0.0
                for i in 0..<m {
                    let ang = omega * Double(i)
                    let v = envZero[i]
                    re += v * cos(ang)
                    im -= v * sin(ang)
                }
                let p = re * re + im * im
                allPows.append(p)
                if p > bestPow {
                    bestPow = p
                    bestFreq = freq
                }
            }
            let sortedP = allPows.sorted()
            let medP = sortedP[sortedP.count / 2]
            guard medP > 1e-9, bestPow / medP >= 2.6 else { return nil }
            let rpm = bestFreq * 60.0
            guard (8.5...24.0).contains(rpm) else { return nil }
            return (rpm * 10.0).rounded() / 10.0
        }()

        return WhoopOpticalLiveMetrics(
            estimatedBpm: estimatedBpm,
            estimatedRespRpm: estimatedRespRpm,
            signalQualityPct: qualityPct,
            perfusionPct: lastPerfusionPct,
            pulseDetected: lastPulseDetected,
            waveformTail: tail
        )
    }
}
