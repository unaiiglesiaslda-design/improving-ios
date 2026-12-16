import Foundation
import WhoopProtocol

// MARK: - 1. 437 Hz PPG Systolic Peak & Beat-to-Beat IBI Extractor (~2.29 ms Precision)

struct PpgDetectedBeat: Equatable, Sendable {
    let timeSec: Double
    let ibiMs: Double
    var hrBpm: Double { 60_000.0 / max(ibiMs, 250.0) }
}

/// Streaming high-resolution systolic peak detector operating directly on WHOOP 4.0's ~437 Hz raw green PPG.
/// Extracts beat-to-beat IBIs with parabolic sub-sample interpolation (~2.3 ms precision) and captures
/// normalized cardiac cycles for ensemble arterial waveform analysis.
struct Ppg437SystolicPeakExtractor: Sendable {
    private let sampleRateHz: Double
    private var totalSampleCount: Int = 0
    private var recentSignal: [Double] = []
    private var lastPeakGlobalIndex: Double? = nil
    private(set) var capturedCycles: [[Double]] = []
    private(set) var capturedCycleDurationsMs: [Double] = []

    init(sampleRateHz: Double = Double(Whoop4RawOptical.sampleRateHz)) {
        self.sampleRateHz = max(sampleRateHz, 50.0)
    }

    mutating func reset() {
        totalSampleCount = 0
        recentSignal.removeAll(keepingCapacity: true)
        lastPeakGlobalIndex = nil
        capturedCycles.removeAll(keepingCapacity: true)
        capturedCycleDurationsMs.removeAll(keepingCapacity: true)
    }

    /// Processes one `WhoopOpticalBatch` (419 raw s24 samples @ ~437 Hz) and returns newly detected clean beats.
    mutating func ingest(_ batch: WhoopOpticalBatch) -> [PpgDetectedBeat] {
        guard batch.pulseDetected, batch.samples.count >= 32 else {
            totalSampleCount += batch.samples.count
            return []
        }

        let rawDoubles = batch.samples.map(Double.init)
        let prevCount = recentSignal.count
        recentSignal.append(contentsOf: rawDoubles)

        // Keep trailing 4 seconds (~1748 samples) for smooth baseline & cycle extraction
        let maxBuf = Int(sampleRateHz * 4.0)
        var droppedPrefix = 0
        if recentSignal.count > maxBuf {
            droppedPrefix = recentSignal.count - maxBuf
            recentSignal.removeFirst(droppedPrefix)
        }
        let bufferStartGlobal = totalSampleCount + rawDoubles.count - recentSignal.count
        totalSampleCount += rawDoubles.count

        let n = recentSignal.count
        guard n >= 80 else { return [] }

        // 7-sample boxcar smoothing (~16 ms @ 437 Hz) suppresses high-frequency ADC jitter while keeping dicrotic notch
        var smooth = [Double](repeating: 0.0, count: n)
        let halfWin = 3
        for i in 0..<n {
            let lo = max(0, i - halfWin)
            let hi = min(n - 1, i + halfWin)
            var sum = 0.0
            for j in lo...hi { sum += recentSignal[j] }
            smooth[i] = sum / Double(hi - lo + 1)
        }

        // Robust amplitude window on the newly arrived region + short context
        let scanStart = max(2, prevCount - droppedPrefix - 4)
        let scanEnd = n - 3
        guard scanEnd > scanStart else { return [] }

        let statsSlice = Array(smooth.suffix(min(n, Int(sampleRateHz * 1.8)))).sorted()
        let p10 = statsSlice[max(0, Int(Double(statsSlice.count - 1) * 0.10))]
        let p90 = statsSlice[max(0, Int(Double(statsSlice.count - 1) * 0.90))]
        let peakRange = max(p90 - p10, 1.0)
        let threshold = p10 + 0.58 * peakRange
        let minGapSamples = sampleRateHz * 0.32 // >= 320 ms (<= 187.5 bpm)

        var newBeats: [PpgDetectedBeat] = []
        for i in scanStart..<scanEnd {
            let y0 = smooth[i - 1]
            let y1 = smooth[i]
            let y2 = smooth[i + 1]
            guard y1 >= threshold, y1 >= y0, y1 > y2 else { continue }

            // Parabolic sub-sample refinement
            let denom = (y0 - 2.0 * y1 + y2)
            let delta = abs(denom) > 1e-6 ? max(-0.5, min(0.5, 0.5 * (y0 - y2) / denom)) : 0.0
            let peakGlobal = Double(bufferStartGlobal + i) + delta

            if let prevPeak = lastPeakGlobalIndex {
                let gap = peakGlobal - prevPeak
                guard gap >= minGapSamples else { continue }
                let ibiMs = (gap / sampleRateHz) * 1000.0
                if (320.0...1800.0).contains(ibiMs) {
                    newBeats.append(PpgDetectedBeat(timeSec: peakGlobal / sampleRateHz, ibiMs: ibiMs))
                    // Extract normalized 100-point cardiac cycle [prevPeak ..< peakGlobal] for morphology ensemble
                    let prevLocal = Int((prevPeak - Double(bufferStartGlobal)).rounded())
                    let curLocal = i
                    if prevLocal >= 0 && curLocal > prevLocal + 40 && curLocal < n {
                        let cycle = resampleCycle(smooth, start: prevLocal, end: curLocal, points: 100)
                        if let cycle {
                            capturedCycles.append(cycle)
                            capturedCycleDurationsMs.append(ibiMs)
                            if capturedCycles.count > 90 {
                                capturedCycles.removeFirst(capturedCycles.count - 90)
                                capturedCycleDurationsMs.removeFirst(capturedCycleDurationsMs.count - 90)
                            }
                        }
                    }
                }
                lastPeakGlobalIndex = peakGlobal
            } else {
                lastPeakGlobalIndex = peakGlobal
            }
        }
        return newBeats
    }

    private func resampleCycle(_ signal: [Double], start: Int, end: Int, points: Int) -> [Double]? {
        let len = end - start
        guard len >= 20 else { return nil }
        var out = [Double](repeating: 0.0, count: points)
        var minV = Double.greatestFiniteMagnitude
        var maxV = -Double.greatestFiniteMagnitude
        for k in 0..<points {
            let pos = Double(start) + Double(k) * Double(len - 1) / Double(points - 1)
            let idx = min(max(Int(pos.rounded(.down)), start), end - 2)
            let frac = pos - Double(idx)
            let v = signal[idx] + frac * (signal[idx + 1] - signal[idx])
            out[k] = v
            if v < minV { minV = v }
            if v > maxV { maxV = v }
        }
        let span = maxV - minV
        guard span > 50.0 else { return nil }
        for k in 0..<points {
            out[k] = (out[k] - minV) / span
        }
        return out
    }
}

// MARK: - 2. Closed-Loop Vagal Resonance Biofeedback Engine (437 Hz PPG + Haptics)

enum VagalBreathPhase: String, Equatable, Sendable {
    case inhale
    case exhale

    var spanishLabel: String {
        switch self {
        case .inhale: return "Inhala suave"
        case .exhale: return "Exhala largo"
        }
    }
}

struct VagalSweepStageResult: Identifiable, Codable, Equatable, Sendable {
    var id: Double { rpm }
    let rpm: Double
    let coherencePct: Int
    let rsaSwingBpm: Double
    let rmssdMs: Double?
    let compositeScore: Double
}

struct VagalCoherenceLiveMetrics: Equatable, Sendable {
    let targetRpm: Double
    let breathPhase: VagalBreathPhase
    let phaseProgress: Double          // 0...1 within current inhale or exhale
    let coherencePct: Int              // 0...100 respiratory-cardiac Fourier lock
    let rsaSwingBpm: Double            // Peak-to-trough HR oscillation (bpm)
    let liveRmssdMs: Double?
    let liveBeatHrBpm: Int?
    let beatCount: Int

    static let empty = VagalCoherenceLiveMetrics(
        targetRpm: 5.5,
        breathPhase: .inhale,
        phaseProgress: 0,
        coherencePct: 0,
        rsaSwingBpm: 0,
        liveRmssdMs: nil,
        liveBeatHrBpm: nil,
        beatCount: 0
    )
}

enum VagalResonanceAnalyzer {
    /// Standard clinical Vaschillo/Lehrer resonance sweep frequencies (breaths/min).
    static let sweepFrequenciesRpm: [Double] = [6.5, 6.0, 5.5, 5.0, 4.5]
    static let inhaleFraction: Double = 0.42 // Longer exhale (58%) maximizes vagal efferent tone

    static func breathState(elapsedSec: Double, targetRpm: Double) -> (phase: VagalBreathPhase, progress: Double, cycleIndex: Int) {
        let clampedRpm = min(max(targetRpm, 4.0), 8.0)
        let periodSec = 60.0 / clampedRpm
        let cycleIdx = max(0, Int(floor(elapsedSec / periodSec)))
        let inCycle = elapsedSec - Double(cycleIdx) * periodSec
        let frac = min(max(inCycle / periodSec, 0.0), 0.9999)
        if frac < inhaleFraction {
            return (.inhale, frac / inhaleFraction, cycleIdx)
        } else {
            return (.exhale, (frac - inhaleFraction) / (1.0 - inhaleFraction), cycleIdx)
        }
    }

    /// Computes phase-invariant respiratory-cardiac coherence (0...100%), peak-trough RSA HR swing,
    /// and live RMSSD from trailing beat-to-beat IBIs at `targetRpm`.
    static func evaluateCoherence(
        beats: [PpgDetectedBeat],
        targetRpm: Double,
        elapsedSec: Double
    ) -> VagalCoherenceLiveMetrics {
        let breath = breathState(elapsedSec: elapsedSec, targetRpm: targetRpm)
        guard beats.count >= 8 else {
            return VagalCoherenceLiveMetrics(
                targetRpm: targetRpm,
                breathPhase: breath.phase,
                phaseProgress: breath.progress,
                coherencePct: 0,
                rsaSwingBpm: 0,
                liveRmssdMs: nil,
                liveBeatHrBpm: beats.last.map { Int($0.hrBpm.rounded()) },
                beatCount: beats.count
            )
        }

        // Use trailing 35 seconds of beats
        let latestT = beats.last?.timeSec ?? 0
        let windowBeats = beats.filter { latestT - $0.timeSec <= 35.0 }
        let hrs = windowBeats.map(\.hrBpm)
        let sortedHrs = hrs.sorted()
        let p08 = sortedHrs[max(0, Int(Double(sortedHrs.count - 1) * 0.08))]
        let p92 = sortedHrs[max(0, Int(Double(sortedHrs.count - 1) * 0.92))]
        let rsaSwing = max(0.0, (p92 - p08))

        // Live RMSSD on clean consecutive IBIs (diff <= 280 ms)
        var sumSqDiff = 0.0
        var diffCount = 0
        for i in 1..<windowBeats.count {
            let d = windowBeats[i].ibiMs - windowBeats[i - 1].ibiMs
            if abs(d) <= 280.0 {
                sumSqDiff += d * d
                diffCount += 1
            }
        }
        let rmssd: Double? = diffCount >= 6 ? ((sqrt(sumSqDiff / Double(diffCount)) * 10.0).rounded() / 10.0) : nil

        // Phase-invariant Fourier coherence at `fTarget = targetRpm / 60` Hz (Lomb-style uneven beat projection)
        let meanHr = hrs.reduce(0.0, +) / Double(hrs.count)
        let centered = hrs.map { $0 - meanHr }
        let variance = centered.reduce(0.0) { $0 + $1 * $1 }
        var coherencePct = 0
        if variance > 1e-4 && windowBeats.count >= 10 {
            let fTarget = targetRpm / 60.0
            let omega = 2.0 * Double.pi * fTarget
            var cSum = 0.0
            var sSum = 0.0
            var cc = 0.0
            var ss = 0.0
            for i in 0..<windowBeats.count {
                let ang = omega * (windowBeats[i].timeSec - windowBeats[0].timeSec)
                let cv = cos(ang)
                let sv = sin(ang)
                cSum += centered[i] * cv
                sSum += centered[i] * sv
                cc += cv * cv
                ss += sv * sv
            }
            let powerAtTarget = (cc > 1e-6 ? (cSum * cSum) / cc : 0.0) + (ss > 1e-6 ? (sSum * sSum) / ss : 0.0)
            let spectralRatio = min(1.0, max(0.0, powerAtTarget / variance))
            // Blend spectral lock (70%) + physiological amplitude swing (30%, saturating at 16 bpm RSA)
            let ampFactor = min(1.0, rsaSwing / 16.0)
            coherencePct = min(100, max(0, Int(((0.70 * spectralRatio + 0.30 * ampFactor) * 100.0).rounded())))
        }

        return VagalCoherenceLiveMetrics(
            targetRpm: targetRpm,
            breathPhase: breath.phase,
            phaseProgress: breath.progress,
            coherencePct: coherencePct,
            rsaSwingBpm: (rsaSwing * 10.0).rounded() / 10.0,
            liveRmssdMs: rmssd,
            liveBeatHrBpm: windowBeats.last.map { Int($0.hrBpm.rounded()) },
            beatCount: windowBeats.count
        )
    }

    /// Picks the optimal personal Vagal Resonance Frequency from completed sweep stages.
    static func pickBestResonanceStage(_ stages: [VagalSweepStageResult]) -> VagalSweepStageResult? {
        stages.max { $0.compositeScore < $1.compositeScore }
    }

    static func makeStageResult(rpm: Double, metrics: VagalCoherenceLiveMetrics) -> VagalSweepStageResult {
        let swingScore = min(100.0, metrics.rsaSwingBpm * 4.5)
        let composite = 0.60 * Double(metrics.coherencePct) + 0.40 * swingScore
        return VagalSweepStageResult(
            rpm: rpm,
            coherencePct: metrics.coherencePct,
            rsaSwingBpm: metrics.rsaSwingBpm,
            rmssdMs: metrics.liveRmssdMs,
            compositeScore: (composite * 10.0).rounded() / 10.0
        )
    }
}

// MARK: - 3. Morning Orthostatic Test & 437 Hz Arterial Dicrotic Morphology

struct ArterialWaveformMetrics: Codable, Equatable, Sendable {
    /// Dicrotic Reflection Index (`dicroticHeight / systolicPeak * 100`, experimental wrist PPG trend metric).
    let reflectionIndexPct: Double
    /// Peak-to-dicrotic-wave delay in milliseconds.
    let peakToDicroticMs: Int
    /// Number of coherent cardiac cycles averaged (`>= 15` required).
    let averagedCyclesCount: Int
    /// Mean ensemble correlation (`0...1`) verifying clean pulse morphology.
    let waveformConsistency: Double
    let trendLabel: String
}

enum OrthostaticCnsVerdict: String, Codable, Equatable, Sendable {
    case optimal = "SNC óptimo"
    case moderateFatigue = "Fatiga moderada"
    case sympatheticOverload = "Sobrecarga simpática"
    case parasympatheticFatigue = "Fatiga parasimpática"
}

struct OrthostaticTestRecord: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let dateIso: String
    let timestampEpoch: Double
    let supineHrBpm: Double
    let standingHrBpm: Double
    let deltaHrBpm: Double
    let supineRmssdMs: Double?
    let standingRmssdMs: Double?
    /// Ewing 30:15 orthostatic baroreflex ratio (`max RR around beat 30 / min RR around beat 15`).
    let ewingRatio3015: Double?
    let verdict: OrthostaticCnsVerdict
    let interpretation: String
    let arterialWaveform: ArterialWaveformMetrics?
    let sourceLabel: String
}

enum ArterialWaveformAnalyzer {

    /// Ensemble-averages normalized cardiac cycles from 437 Hz supine PPG to extract experimental
    /// dicrotic reflection index (RI %) and peak-to-dicrotic delay. Returns `nil` if quality or cycle count is insufficient.
    static func analyze(cycles: [[Double]], cycleDurationsMs: [Double]) -> ArterialWaveformMetrics? {
        guard cycles.count >= 15, cycles.count == cycleDurationsMs.count else { return nil }
        let points = cycles[0].count
        guard points == 100, cycles.allSatisfy({ $0.count == points }) else { return nil }

        // 1. Compute ensemble average waveform
        var meanWave = [Double](repeating: 0.0, count: points)
        for cyc in cycles {
            for i in 0..<points { meanWave[i] += cyc[i] }
        }
        let invN = 1.0 / Double(cycles.count)
        for i in 0..<points { meanWave[i] *= invN }

        // 2. Check cycle-to-cycle correlation against ensemble mean (rejects motion noise)
        var corrSum = 0.0
        for cyc in cycles {
            corrSum += pearsonCorrelation(cyc, meanWave)
        }
        let consistency = corrSum * invN
        guard consistency >= 0.65 else { return nil }

        // 3. Locate systolic peak (in first 35% of cycle; cycles start at peak so peak is near 0 or normalized apex)
        // Re-center wave so index 0 is minimum foot and systolic peak is around index 15..35
        let footIdx = meanWave.enumerated().min(by: { $0.element < $1.element })?.offset ?? 0
        var aligned = [Double](repeating: 0.0, count: points)
        for i in 0..<points {
            aligned[i] = meanWave[(footIdx + i) % points]
        }
        let minV = aligned.min() ?? 0.0
        let maxV = aligned.max() ?? 1.0
        let span = maxV - minV
        guard span > 0.15 else { return nil }
        for i in 0..<points { aligned[i] = (aligned[i] - minV) / span }

        let sysIdx = aligned.prefix(48).enumerated().max(by: { $0.element < $1.element })?.offset ?? 20
        let searchLo = min(points - 12, sysIdx + 12)
        let searchHi = min(points - 6, sysIdx + 55)
        guard searchHi > searchLo + 4 else { return nil }

        // Look for local dicrotic peak or shallowest slope inflection in diastolic decay `[searchLo...searchHi]`
        var dicroticIdx: Int? = nil
        var bestDicroticAmp = -1.0
        for i in (searchLo + 1)..<(searchHi - 1) {
            if aligned[i] >= aligned[i - 1] && aligned[i] >= aligned[i + 1] && aligned[i] >= 0.12 && aligned[i] <= 0.88 {
                if aligned[i] > bestDicroticAmp {
                    bestDicroticAmp = aligned[i]
                    dicroticIdx = i
                }
            }
        }
        // Fallback to point of maximum second derivative (dicrotic inflection shoulder when notch is smooth)
        if dicroticIdx == nil {
            var bestSlopeRise = -Double.greatestFiniteMagnitude
            for i in (searchLo + 2)..<(searchHi - 2) {
                let slope = aligned[i + 1] - aligned[i - 1]
                if slope > bestSlopeRise && aligned[i] >= 0.15 && aligned[i] <= 0.85 {
                    bestSlopeRise = slope
                    dicroticIdx = i
                }
            }
        }
        guard let dIdx = dicroticIdx else { return nil }

        let riPct = (min(max(aligned[dIdx] * 100.0, 10.0), 90.0) * 10.0).rounded() / 10.0
        let sortedDur = cycleDurationsMs.sorted()
        let medDurMs = sortedDur[sortedDur.count / 2]
        let deltaMs = Int((Double(dIdx - sysIdx) / Double(points) * medDurMs).rounded())
        guard (90...520).contains(deltaMs) else { return nil }

        let trendLabel: String
        if riPct <= 45.0 {
            trendLabel = "Tono vascular relajado (exp.)"
        } else if riPct <= 62.0 {
            trendLabel = "Tono vascular equilibrado (exp.)"
        } else {
            trendLabel = "Tono vascular elevado (exp.)"
        }

        return ArterialWaveformMetrics(
            reflectionIndexPct: riPct,
            peakToDicroticMs: deltaMs,
            averagedCyclesCount: cycles.count,
            waveformConsistency: (consistency * 100.0).rounded() / 100.0,
            trendLabel: trendLabel
        )
    }

    private static func pearsonCorrelation(_ a: [Double], _ b: [Double]) -> Double {
        let n = min(a.count, b.count)
        guard n >= 10 else { return 0 }
        let ma = a.reduce(0.0, +) / Double(n)
        let mb = b.reduce(0.0, +) / Double(n)
        var num = 0.0; var da = 0.0; var db = 0.0
        for i in 0..<n {
            let xa = a[i] - ma
            let xb = b[i] - mb
            num += xa * xb
            da += xa * xa
            db += xb * xb
        }
        let denom = sqrt(da * db)
        return denom > 1e-9 ? num / denom : 0
    }
}

enum OrthostaticTestEvaluator {

    static func evaluate(
        dateIso: String,
        supineIbIs: [Double],
        standingIbIs: [Double],
        arterialWaveform: ArterialWaveformMetrics?,
        sourceLabel: String = "WHOOP 4.0 PPG 437 Hz",
        timestampEpoch: Double = Date().timeIntervalSince1970
    ) -> OrthostaticTestRecord? {
        let cleanSup = supineIbIs.filter { (350.0...1800.0).contains($0) }
        let cleanStd = standingIbIs.filter { (320.0...1600.0).contains($0) }
        guard cleanSup.count >= 15, cleanStd.count >= 15 else { return nil }

        let supMeanRr = cleanSup.reduce(0.0, +) / Double(cleanSup.count)
        let stdMeanRr = cleanStd.reduce(0.0, +) / Double(cleanStd.count)
        let supHr = ((60_000.0 / supMeanRr) * 10.0).rounded() / 10.0
        let stdHr = ((60_000.0 / stdMeanRr) * 10.0).rounded() / 10.0
        let deltaHr = ((stdHr - supHr) * 10.0).rounded() / 10.0

        func calcRmssd(_ arr: [Double]) -> Double? {
            var sumSq = 0.0; var cnt = 0
            for i in 1..<arr.count {
                let d = arr[i] - arr[i - 1]
                if abs(d) <= 260.0 { sumSq += d * d; cnt += 1 }
            }
            guard cnt >= 8 else { return nil }
            return (sqrt(sumSq / Double(cnt)) * 10.0).rounded() / 10.0
        }
        let supRmssd = calcRmssd(cleanSup)
        let stdRmssd = calcRmssd(cleanStd)

        // Ewing 30:15 ratio when >= 35 beats captured after standing
        let ratio3015: Double? = {
            guard cleanStd.count >= 35 else { return nil }
            let minAround15 = cleanStd[9..<21].min() ?? 0
            let maxAround30 = cleanStd[24..<min(36, cleanStd.count)].max() ?? 0
            guard minAround15 > 250.0 else { return nil }
            return ((maxAround30 / minAround15) * 100.0).rounded() / 100.0
        }()

        let roundedDelta = Int(deltaHr.rounded())
        let deltaLabel = roundedDelta >= 0 ? "+\(roundedDelta)" : "\(roundedDelta)"
        let verdict: OrthostaticCnsVerdict
        let interp: String
        if deltaHr >= 26.0 || (ratio3015 != nil && ratio3015! < 1.00 && deltaHr >= 20.0) {
            verdict = .sympatheticOverload
            interp = "Subida ortostática elevada (\(deltaLabel) ppm): posible sobrecarga simpática, falta de sueño o deshidratación. Prioriza volumen moderado e hidratación."
        } else if deltaHr <= 5.0 && (supRmssd ?? 50.0) < 25.0 {
            verdict = .parasympatheticFatigue
            interp = "Respuesta ortostática aplanada (\(deltaLabel) ppm) con VFC baja: signo clásico de fatiga acumulada del SNC. Ideal día de descarga o Zona 2 suave."
        } else if deltaHr <= 19.0 && (ratio3015 ?? 1.06) >= 1.03 {
            verdict = .optimal
            interp = "Respuesta barorrefleja limpia (\(deltaLabel) ppm): sistema nervioso autónomo equilibrado y listo para carga intensa o VBT."
        } else {
            verdict = .moderateFatigue
            interp = "Respuesta ortostática intermedia (\(deltaLabel) ppm): toleras entreno normal, vigilando fatiga y descansos entre series."
        }

        return OrthostaticTestRecord(
            id: "ortho_\(dateIso)_\(Int(timestampEpoch))",
            dateIso: dateIso,
            timestampEpoch: timestampEpoch,
            supineHrBpm: supHr,
            standingHrBpm: stdHr,
            deltaHrBpm: deltaHr,
            supineRmssdMs: supRmssd,
            standingRmssdMs: stdRmssd,
            ewingRatio3015: ratio3015,
            verdict: verdict,
            interpretation: interp,
            arterialWaveform: arterialWaveform,
            sourceLabel: sourceLabel
        )
    }
}

// MARK: - 4. Silent Haptic Cardio HR-Zone Coach State Machine

enum CardioZoneTargetPreset: Int, CaseIterable, Identifiable, Codable, Sendable {
    case zone1 = 1
    case zone2 = 2
    case zone3 = 3
    case zone4 = 4
    case zone5 = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .zone1: return "Z1 · Recuperación"
        case .zone2: return "Z2 · Base aeróbica"
        case .zone3: return "Z3 · Tempo"
        case .zone4: return "Z4 · Umbral"
        case .zone5: return "Z5 · VO₂ máx."
        }
    }

    var shortLabel: String { "Z\(rawValue)" }

    /// Karvonen HRR bounds (`rhr + frac * (maxHr - rhr)`).
    func bpmRange(restingHr: Double, maxHr: Double) -> (minBpm: Int, maxBpm: Int) {
        let rhr = min(max(restingHr, 40.0), 85.0)
        let hrr = max(maxHr - rhr, 55.0)
        let (loF, hiF): (Double, Double) = {
            switch self {
            case .zone1: return (0.50, 0.60)
            case .zone2: return (0.60, 0.70)
            case .zone3: return (0.70, 0.80)
            case .zone4: return (0.80, 0.90)
            case .zone5: return (0.90, 1.00)
            }
        }()
        return (Int((rhr + hrr * loF).rounded()), Int((rhr + hrr * hiF).rounded()))
    }
}

enum CardioZoneCue: Equatable, Sendable {
    case pushFaster   // Below target zone -> 2 soft wrist taps
    case easeOff      // Above target zone -> 3 firm wrist taps
    case backInZone   // Returned inside target zone -> 1 subtle confirm tap

    var spanishMessage: String {
        switch self {
        case .pushFaster: return "Por debajo de zona · sube ritmo (2 toques suaves)"
        case .easeOff: return "Por encima de zona · baja ritmo (3 toques firmes)"
        case .backInZone: return "De vuelta en zona objetivo"
        }
    }
}

enum CardioZoneCurrentStatus: Equatable, Sendable {
    case below
    case inZone
    case above

    var spanishLabel: String {
        switch self {
        case .below: return "Bajo zona"
        case .inZone: return "En zona"
        case .above: return "Sobre zona"
        }
    }
}

/// Deterministic, hysteresis-protected cardio HR-zone state machine that prevents border flapping
/// and BLE haptic spam (`±2 bpm` hysteresis, `≥ 12 s` sustained excursion, `≥ 35 s` cue cooldown).
struct CardioZoneHapticStateMachine: Sendable {
    let minBpm: Int
    let maxBpm: Int
    let hysteresisBpm: Int
    let persistenceSec: TimeInterval
    let cooldownSec: TimeInterval

    private(set) var currentStatus: CardioZoneCurrentStatus = .inZone
    private(set) var timeInZoneSec: TimeInterval = 0
    private(set) var timeBelowSec: TimeInterval = 0
    private(set) var timeAboveSec: TimeInterval = 0
    private(set) var cuesSentCount: Int = 0
    private var lastSampleEpoch: TimeInterval? = nil
    private var outOfZoneSinceEpoch: TimeInterval? = nil
    private var outOfZoneDirection: CardioZoneCurrentStatus? = nil
    private var lastCueSentEpoch: TimeInterval? = nil
    private var wasAlertedOutOfZone: Bool = false

    init(
        minBpm: Int,
        maxBpm: Int,
        hysteresisBpm: Int = 2,
        persistenceSec: TimeInterval = 12.0,
        cooldownSec: TimeInterval = 35.0
    ) {
        self.minBpm = min(minBpm, maxBpm)
        self.maxBpm = max(minBpm, maxBpm)
        self.hysteresisBpm = max(0, hysteresisBpm)
        self.persistenceSec = max(1.0, persistenceSec)
        self.cooldownSec = max(5.0, cooldownSec)
    }

    var totalTrackedSec: TimeInterval {
        timeInZoneSec + timeBelowSec + timeAboveSec
    }

    var inZonePct: Int {
        guard totalTrackedSec >= 1.0 else { return 0 }
        return min(100, max(0, Int((timeInZoneSec / totalTrackedSec * 100.0).rounded())))
    }

    mutating func ingest(hrBpm: Int, timestampEpoch: TimeInterval) -> CardioZoneCue? {
        guard (30...235).contains(hrBpm) else { return nil }

        let dt: TimeInterval = {
            guard let prev = lastSampleEpoch else { return 1.0 }
            let raw = timestampEpoch - prev
            return (raw > 0 && raw <= 15.0) ? raw : 1.0
        }()
        lastSampleEpoch = timestampEpoch

        if hrBpm < minBpm {
            currentStatus = .below
            timeBelowSec += dt
        } else if hrBpm > maxBpm {
            currentStatus = .above
            timeAboveSec += dt
        } else {
            currentStatus = .inZone
            timeInZoneSec += dt
        }

        // Strict hysteresis thresholds for firing wrist haptics
        let clearlyBelow = hrBpm < (minBpm - hysteresisBpm)
        let clearlyAbove = hrBpm > (maxBpm + hysteresisBpm)
        let clearlyInZone = (hrBpm >= minBpm && hrBpm <= maxBpm)

        if clearlyBelow || clearlyAbove {
            let dir: CardioZoneCurrentStatus = clearlyBelow ? .below : .above
            if outOfZoneDirection != dir {
                outOfZoneDirection = dir
                outOfZoneSinceEpoch = timestampEpoch
            }
            if let since = outOfZoneSinceEpoch, (timestampEpoch - since) >= persistenceSec {
                let cooldownOk = lastCueSentEpoch.map { (timestampEpoch - $0) >= cooldownSec } ?? true
                if cooldownOk {
                    lastCueSentEpoch = timestampEpoch
                    wasAlertedOutOfZone = true
                    cuesSentCount += 1
                    return clearlyBelow ? .pushFaster : .easeOff
                }
            }
            return nil
        }

        if clearlyInZone {
            outOfZoneDirection = nil
            outOfZoneSinceEpoch = nil
            if wasAlertedOutOfZone {
                wasAlertedOutOfZone = false
                cuesSentCount += 1
                return .backInZone
            }
        }
        return nil
    }
}
