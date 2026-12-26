import Foundation
import WhoopProtocol

/// PSG-calibrated 4-stage standalone WHOOP sleep classifier (`Deep`, `REM`, `Core`, `Awake`)
/// incorporating the full evidence-backed `SleepStagerV2` architecture benchmarked against 44 PSG subjects
/// (AAUWSS + PhysioNet `sleep-accel`):
///
/// 1. **30-second epoch resolution** (`WhoopBleSleepEpoch30s`) with exact O(1) prefix-sum population HR std
///    over centred **5-minute** (`hrVar`) and **11-minute** (`hrFlat11`) windows — the strongest deep-vs-light separator.
/// 2. **11-minute HR-flatness percentile deep gate** (`deepGateThresh = 0.25`, `deepGateSlope = 5.0`).
/// 3. **Night-relative quiescent jerk floor** (`jerkScale = median(jerk)`): self-calibrates movement (`38×`)
///    and wake-burst (`55×`) thresholds to each strap's accelerometer floor and fit, plus **`motionQuiescent`**
///    clamping so motionless high-HR nights (fever, heat, late training, alcohol) never invent fake wake blocks.
/// 4. **RSA respiration regularity** (`0.15–0.40 Hz` band-limited 4 Hz DFT peakedness, `respWeight = 0.6`):
///    regular breathing favours Deep; irregular breathing favours REM.
/// 5. **PSG-calibrated base priors** (`light = 0.50`, `deep = 0.15`, `rem = 0.22`, `awake = 0.10`) and sticky
///    4-state Markov transition matrix forbidding direct **`awake → deep` (`0.0`)** and **`awake → rem` (`0.0`)**
///    entries (floored at `1e-9` before `log` → −20.7 log-odds barrier).
/// 6. **Two-pass Viterbi with 60-minute graded REM-latency guard** anchored to the night's detected sustained
///    sleep onset (first 5 consecutive minutes of sleep) rather than the raw bed-entry timestamp.
///
/// Strictly used ONLY for standalone WHOOP nights (never overrides native Apple Watch sleep stages in Dual Fusion).
enum WhoopSleepStagerV2 {

    struct StagedSleepOutput: Equatable, Sendable {
        let stages: [SleepStageBlock]
        let deepMinutes: Int
        let remMinutes: Int
        let coreMinutes: Int
        let awakeMinutes: Int
        let usedHighRes30s: Bool
    }

    // MARK: - PSG-Calibrated Constants (A Priori Physiology + 44-Subject PSG Benchmark)

    static let jerkHistogramThresholds: [Double] = [0.010, 0.020, 0.035, 0.060, 0.100, 0.180]

    // State ordering: 0 = deep, 1 = rem, 2 = core (light), 3 = awake
    private static let idxDeep = 0
    private static let idxRem = 1
    private static let idxCore = 2
    private static let idxAwake = 3

    static let baseLogPrior: [Double] = [
        log(0.15), // deep (PSG-calibrated from 0.18 -> 0.15, cuts pooled deep bias across 31 PSG subjects)
        log(0.22), // rem
        log(0.50), // light / core
        log(0.10)  // awake
    ]

    static let deepGateThresh: Double = 0.25
    static let deepGateSlope: Double = 5.0

    static let jerkFloorMoveMult: Double = 38.0
    static let jerkFloorGateMult: Double = 55.0
    /// Physical accelerometer floors (g) so ultra-quiet WHOOP 4.0 DSP gravity streams never treat
    /// 1–3° micro-twitches as full awakenings; noisier straps still self-calibrate upward.
    static let moveFloorMinG: Double = 0.025
    static let gateFloorMinG: Double = 0.075
    static let motionGateBoost: Double = 2.0
    static let respWeight: Double = 0.55

    static let remLatencyPenalty: Double = 3.0
    static let remLatencyMinutes: Double = 60.0
    static let onsetSustainedEpochs30s: Int = 10 // 5 minutes of sustained non-wake epochs

    /// Sticky 30-second 4-state transition matrix (rows = from, cols = to).
    /// Direct `awake -> deep` and `awake -> rem` are `0.0` (floored to `1e-9` before `log`).
    static let transition30s: [[Double]] = [
        // to:     deep    rem     core    awake
        /*deep */ [0.86,   0.007,  0.126,  0.007],
        /*rem  */ [0.005,  0.88,   0.10,   0.015],
        /*core */ [0.06,   0.06,   0.85,   0.03],
        /*awake*/ [0.0,    0.0,    0.10,   0.90]
    ]

    /// 5-minute step equivalent for legacy caches without 30s epochs (preserves `awake -> deep/rem = 0.0`).
    static let transition5m: [[Double]] = [
        // to:     deep    rem     core    awake
        /*deep */ [0.76,   0.015,  0.21,   0.015],
        /*rem  */ [0.01,   0.78,   0.18,   0.03],
        /*core */ [0.12,   0.12,   0.70,   0.06],
        /*awake*/ [0.0,    0.0,    0.30,   0.70]
    ]

    static let logTransition30s: [[Double]] = transition30s.map { row in row.map { log(max($0, 1e-9)) } }
    static let logTransition5m: [[Double]] = transition5m.map { row in row.map { log(max($0, 1e-9)) } }

    /// Graded REM-latency guard: `3.0` at/before sleep onset, decaying linearly to `0.0` at 60 minutes.
    static func remLatencyGuard(_ minutesSinceOnset: Double) -> Double {
        remLatencyPenalty * min(1.0, max(0.0, 1.0 - minutesSinceOnset / remLatencyMinutes))
    }

    /// Soft sleep-cycle prior (deep concentrated early; REM rises modestly toward morning minus 60-min onset guard)
    /// balanced so Core (N2) stays the neutral default (~45–60%) unless cardiorespiratory signals favor Deep or REM.
    static func cyclePrior(clockFrac c: Double, minutesSinceOnset: Double) -> [Double] {
        [
            0.95 * max(0.0, 1.0 - c / 0.55),                  // deep
            0.45 * c - remLatencyGuard(minutesSinceOnset),    // rem
            0.0,                                               // core
            0.0                                                // awake
        ]
    }

    // MARK: - Band-Limited 4 Hz RSA Respiration Regularity (Cached Twiddle DFT)

    private struct RespDFT {
        let kLo: Int
        let cosines: [[Double]]
        let sines: [[Double]]

        init(n: Int, kLo: Int, kHi: Int) {
            self.kLo = kLo
            var cTable: [[Double]] = []
            var sTable: [[Double]] = []
            cTable.reserveCapacity(max(0, kHi - kLo + 1))
            sTable.reserveCapacity(max(0, kHi - kLo + 1))
            for k in kLo...kHi {
                let w = -2.0 * Double.pi * Double(k) / Double(n)
                var c = [Double](repeating: 0, count: n)
                var s = [Double](repeating: 0, count: n)
                for j in 0..<n {
                    let a = w * Double(j)
                    c[j] = cos(a)
                    s[j] = sin(a)
                }
                cTable.append(c)
                sTable.append(s)
            }
            self.cosines = cTable
            self.sines = sTable
        }
    }

    /// Computes RSA spectral peakedness (`peak / sum` in `0.15–0.40 Hz`, i.e. 9–24 brpm) from time-sorted
    /// `(timestampSec, rrMs)` beats over a rolling window (typically 210 s `[e-90, e+120)`).
    static func computeRsaRegularity(_ beats: [(Double, Double)]) -> Double? {
        var dftCache: [Int: RespDFT] = [:]
        return computeRsaRegularity(beats, dftCache: &dftCache)
    }

    private static func computeRsaRegularity(_ beats: [(Double, Double)], dftCache: inout [Int: RespDFT]) -> Double? {
        guard beats.count >= 12 else { return nil }
        let t0 = beats[0].0
        let tN = beats[beats.count - 1].0
        guard tN > t0 else { return nil }
        let n = Int(ceil((tN - t0) / 0.25 - 1e-9))
        guard n >= 16, n <= 1200 else { return nil }

        var y = [Double](repeating: 0.0, count: n)
        var seg = 0
        for i in 0..<n {
            let t = t0 + 0.25 * Double(i)
            while seg < beats.count - 2 && beats[seg + 1].0 < t {
                seg += 1
            }
            let ta = beats[seg].0
            let tb = beats[seg + 1].0
            let va = beats[seg].1
            let vb = beats[seg + 1].1
            y[i] = tb <= ta ? va : va + min(max((t - ta) / (tb - ta), 0.0), 1.0) * (vb - va)
        }
        let mean = y.reduce(0.0, +) / Double(n)
        for i in 0..<n { y[i] -= mean }

        let kLo = Int(ceil(0.15 * 0.25 * Double(n)))
        let kHi = Int(floor(0.40 * 0.25 * Double(n)))
        guard kHi >= kLo, kLo >= 0 else { return nil }

        let table: RespDFT
        if let cached = dftCache[n] {
            table = cached
        } else {
            table = RespDFT(n: n, kLo: kLo, kHi: kHi)
            dftCache[n] = table
        }

        var maxP = 0.0
        var sumP = 0.0
        for k in kLo...kHi {
            var re = 0.0
            var im = 0.0
            let cosRow = table.cosines[k - kLo]
            let sinRow = table.sines[k - kLo]
            for j in 0..<n {
                re += y[j] * cosRow[j]
                im += y[j] * sinRow[j]
            }
            let p = re * re + im * im
            sumP += p
            if p > maxP { maxP = p }
        }
        guard sumP > 1e-9 else { return nil }
        let peakedness = maxP / sumP
        return (peakedness * 10_000.0).rounded() / 10_000.0
    }

    // MARK: - 30-Second Nocturnal Epoch Extraction & Non-Regressive Merge

    /// Extracts compact 30-second nocturnal epochs (local hours `20:00...23:59` and `00:00...12:59`)
    /// from one decoded WHOOP historical offload batch. Zero work on daytime-only chunks!
    static func extractNocturnalEpochs30s(
        sortedHr: [HRSample],
        sortedRR: [RRInterval],
        sortedGrav: [GravitySample],
        isOffWrist: (Int) -> Bool,
        isPlausibleTs: (Int) -> Bool,
        calendar: Calendar = .current
    ) -> [String: [WhoopBleSleepEpoch30s]] {
        guard !sortedHr.isEmpty || sortedGrav.count >= 2 else { return [:] }

        struct EpochAccum {
            var hrSum: Double = 0
            var hrSqSum: Double = 0
            var hrCount: Int = 0
            var jerks: [Double] = []
        }

        var byEpoch: [Int64: EpochAccum] = [:]
        var isoByEpoch: [Int64: String] = [:]

        // Cache calendar day + overnight flag per 30-minute bucket so Calendar work runs ~30x instead of ~30,000x
        var hourCache: [Int64: (iso: String, isOvernight: Bool)] = [:]
        func dayInfo(for epochSec: Int64) -> (iso: String, isOvernight: Bool) {
            let halfHourKey = epochSec / 1800
            if let cached = hourCache[halfHourKey] { return cached }
            let dt = Date(timeIntervalSince1970: TimeInterval(epochSec))
            let comps = calendar.dateComponents([.year, .month, .day, .hour], from: dt)
            let iso = String(format: "%04d-%02d-%02d", comps.year ?? 2000, comps.month ?? 1, comps.day ?? 1)
            let hr = comps.hour ?? 12
            let overnight = (hr >= 20 || hr < 13)
            let res = (iso, overnight)
            hourCache[halfHourKey] = res
            return res
        }

        for s in sortedHr where (28...235).contains(s.bpm) && isPlausibleTs(s.ts) && !isOffWrist(s.ts) {
            let e = Int64((s.ts / 30) * 30)
            let info = dayInfo(for: e)
            guard info.isOvernight else { continue }
            let bpm = Double(s.bpm)
            var acc = byEpoch[e] ?? EpochAccum()
            acc.hrSum += bpm
            acc.hrSqSum += bpm * bpm
            acc.hrCount += 1
            byEpoch[e] = acc
            isoByEpoch[e] = info.iso
        }

        if sortedGrav.count >= 2 {
            for i in 1..<sortedGrav.count {
                let prev = sortedGrav[i - 1]
                let cur = sortedGrav[i]
                let dt = cur.ts - prev.ts
                guard dt >= 1 && dt <= 3 && isPlausibleTs(cur.ts) && !isOffWrist(cur.ts) else { continue }
                let dx = cur.x - prev.x
                let dy = cur.y - prev.y
                let dz = cur.z - prev.z
                let j = sqrt(dx * dx + dy * dy + dz * dz)
                guard j.isFinite && j <= 8.0 else { continue }
                let e = Int64((cur.ts / 30) * 30)
                let info = dayInfo(for: e)
                guard info.isOvernight else { continue }
                var acc = byEpoch[e] ?? EpochAccum()
                acc.jerks.append(j)
                byEpoch[e] = acc
                isoByEpoch[e] = info.iso
            }
        }

        guard !byEpoch.isEmpty else { return [:] }

        // Index beat-to-beat RR intervals sorted by timestamp for O(log n) rolling [e-90, e+120) RSA lookup
        var cleanBeats: [(Double, Double)] = []
        cleanBeats.reserveCapacity(sortedRR.count)
        for r in sortedRR where (300...2000).contains(r.rrMs) && isPlausibleTs(r.ts) && !isOffWrist(r.ts) {
            cleanBeats.append((Double(r.ts), Double(r.rrMs)))
        }
        cleanBeats.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }

        var dftCache: [Int: RespDFT] = [:]
        var rrLoIdx = 0
        let sortedEpochKeys = byEpoch.keys.sorted()
        var outByIso: [String: [WhoopBleSleepEpoch30s]] = [:]

        for e in sortedEpochKeys {
            guard let acc = byEpoch[e], let iso = isoByEpoch[e] else { continue }
            guard acc.hrCount > 0 || !acc.jerks.isEmpty else { continue }

            let jerkMed: Double
            let jerkMax: Double
            var aboveBins: [Int]? = nil
            if !acc.jerks.isEmpty {
                let js = acc.jerks.sorted()
                let mid = js.count / 2
                jerkMed = js.count % 2 == 1 ? js[mid] : 0.5 * (js[mid - 1] + js[mid])
                jerkMax = js[js.count - 1]
                if jerkMax > jerkHistogramThresholds[0] {
                    var counts = [Int](repeating: 0, count: jerkHistogramThresholds.count)
                    for v in js {
                        for idx in 0..<jerkHistogramThresholds.count where v > jerkHistogramThresholds[idx] {
                            counts[idx] += 1
                        }
                    }
                    aboveBins = counts
                }
            } else {
                jerkMed = 0.0
                jerkMax = 0.0
            }

            // Sliding window [e - 90, e + 120) over sorted beat-to-beat RR intervals for RSA regularity
            var rsaReg: Double? = nil
            if !cleanBeats.isEmpty {
                let winLo = Double(e - 90)
                let winHi = Double(e + 120)
                while rrLoIdx < cleanBeats.count && cleanBeats[rrLoIdx].0 < winLo {
                    rrLoIdx += 1
                }
                var hi = rrLoIdx
                while hi < cleanBeats.count && cleanBeats[hi].0 < winHi {
                    hi += 1
                }
                if hi - rrLoIdx >= 12 {
                    rsaReg = computeRsaRegularity(Array(cleanBeats[rrLoIdx..<hi]), dftCache: &dftCache)
                }
            }

            let epoch = WhoopBleSleepEpoch30s(
                epochSec: e,
                hrSum: (acc.hrSum * 10.0).rounded() / 10.0,
                hrSqSum: (acc.hrSqSum * 10.0).rounded() / 10.0,
                hrCount: acc.hrCount,
                jerkMedianG: (jerkMed * 100_000.0).rounded() / 100_000.0,
                jerkMaxG: (jerkMax * 10_000.0).rounded() / 10_000.0,
                jerkCount: acc.jerks.count,
                jerkAboveBins: aboveBins,
                rsaRespReg: rsaReg
            )
            outByIso[iso, default: []].append(epoch)
        }
        return outByIso
    }

    /// Idempotent, non-regressive merge of 30-second epochs across historical chunk boundaries or re-offloads.
    static func mergeEpochs30s(
        existing: [WhoopBleSleepEpoch30s]?,
        incoming: [WhoopBleSleepEpoch30s]
    ) -> [WhoopBleSleepEpoch30s] {
        guard !incoming.isEmpty else { return existing ?? [] }
        var map: [Int64: WhoopBleSleepEpoch30s] = [:]
        map.reserveCapacity((existing?.count ?? 0) + incoming.count)
        for ep in existing ?? [] {
            map[ep.epochSec] = ep
        }
        for inc in incoming {
            if var cur = map[inc.epochSec] {
                if inc.hrCount > cur.hrCount {
                    cur.hrSum = inc.hrSum
                    cur.hrSqSum = inc.hrSqSum
                    cur.hrCount = inc.hrCount
                }
                if inc.jerkCount > cur.jerkCount {
                    cur.jerkMedianG = inc.jerkMedianG
                    cur.jerkMaxG = max(cur.jerkMaxG, inc.jerkMaxG)
                    cur.jerkCount = inc.jerkCount
                    cur.jerkAboveBins = inc.jerkAboveBins ?? cur.jerkAboveBins
                } else {
                    cur.jerkMaxG = max(cur.jerkMaxG, inc.jerkMaxG)
                }
                if let r = inc.rsaRespReg {
                    cur.rsaRespReg = r
                }
                map[inc.epochSec] = cur
            } else {
                map[inc.epochSec] = inc
            }
        }
        return map.keys.sorted().compactMap { map[$0] }
    }

    // MARK: - Path A: High-Resolution 30-Second PSG Sleep Stager (`SleepStagerV2`)

    /// Estimates `moveFrac` (`fraction of in-epoch jerks > moveThreshold`) from the compact 6-threshold exceedance histogram.
    private static func estimateMoveFrac(epoch: WhoopBleSleepEpoch30s, moveThreshold: Double) -> Double {
        guard epoch.jerkCount > 0 else { return 0.0 }
        guard epoch.jerkMaxG > moveThreshold else { return 0.0 }
        let denom = Double(max(epoch.jerkCount, 1))
        guard let bins = epoch.jerkAboveBins, bins.count == jerkHistogramThresholds.count else {
            // Peak exceeded threshold below lowest histogram bucket (rare ultra-low floor strap)
            return min(1.0, 1.0 / denom)
        }
        if moveThreshold <= jerkHistogramThresholds[0] {
            return min(1.0, Double(bins[0]) / denom)
        }
        let lastIdx = jerkHistogramThresholds.count - 1
        if moveThreshold >= jerkHistogramThresholds[lastIdx] {
            return min(1.0, Double(bins[lastIdx]) / denom)
        }
        for i in 0..<lastIdx {
            let t0 = jerkHistogramThresholds[i]
            let t1 = jerkHistogramThresholds[i + 1]
            if moveThreshold >= t0 && moveThreshold <= t1 {
                // Log-space interpolation across exceedance counts
                let frac = (log(moveThreshold) - log(t0)) / max(log(t1) - log(t0), 1e-6)
                let c0 = Double(bins[i])
                let c1 = Double(bins[i + 1])
                let interp = c0 + frac * (c1 - c0)
                return min(1.0, max(0.0, interp / denom))
            }
        }
        return 0.0
    }

    /// Runs the full PSG-calibrated 30-second 4-stage `SleepStagerV2` over `[startEp, endEp]`.
    /// `paddedEpochs` may extend ±330/390 s beyond `[startEp, endEp]` so the 11-min HR-flatness window has full edge coverage.
    static func stageHighRes30s(
        paddedEpochs: [WhoopBleSleepEpoch30s],
        startEp: Int64,
        endEp: Int64,
        wakeDateIso: String
    ) -> StagedSleepOutput? {
        let inWindow = paddedEpochs
            .filter { $0.epochSec >= startEp && $0.epochSec < endEp }
            .sorted { $0.epochSec < $1.epochSec }
        guard inWindow.count >= 40, endEp > startEp else { return nil }

        // Build O(1) prefix sums of exact 1-Hz HR (count, sum, sumSq) over the padded 30-second grid!
        let allSorted = paddedEpochs.sorted { $0.epochSec < $1.epochSec }
        let gridLo = allSorted[0].epochSec
        let gridHi = allSorted[allSorted.count - 1].epochSec
        let slotCount = Int((gridHi - gridLo) / 30) + 1
        guard slotCount > 0 && slotCount <= 4_000 else { return nil }

        var pCnt = [Int](repeating: 0, count: slotCount + 1)
        var pSum = [Double](repeating: 0.0, count: slotCount + 1)
        var pSq = [Double](repeating: 0.0, count: slotCount + 1)
        var bySlot: [Int: WhoopBleSleepEpoch30s] = [:]
        bySlot.reserveCapacity(allSorted.count)
        for ep in allSorted {
            let idx = Int((ep.epochSec - gridLo) / 30)
            if idx >= 0 && idx < slotCount {
                bySlot[idx] = ep
            }
        }
        for i in 0..<slotCount {
            if let ep = bySlot[i], ep.hrCount > 0 {
                pCnt[i + 1] = pCnt[i] + ep.hrCount
                pSum[i + 1] = pSum[i] + ep.hrSum
                pSq[i + 1] = pSq[i] + ep.hrSqSum
            } else {
                pCnt[i + 1] = pCnt[i]
                pSum[i + 1] = pSum[i]
                pSq[i + 1] = pSq[i]
            }
        }

        func meanOverWindow(loSec: Int64, hiSec: Int64) -> Double? {
            let a = max(0, Int((loSec - gridLo) / 30))
            let b = min(slotCount, Int((hiSec - gridLo) / 30))
            guard b > a else { return nil }
            let cnt = pCnt[b] - pCnt[a]
            guard cnt >= 1 else { return nil }
            return (pSum[b] - pSum[a]) / Double(cnt)
        }

        func stdOverWindow(loSec: Int64, hiSec: Int64) -> Double? {
            let a = max(0, Int((loSec - gridLo) / 30))
            let b = min(slotCount, Int((hiSec - gridLo) / 30))
            guard b > a else { return nil }
            let cnt = pCnt[b] - pCnt[a]
            guard cnt >= 2 else { return nil }
            let n = Double(cnt)
            let sv = pSum[b] - pSum[a]
            let sq = pSq[b] - pSq[a]
            let m = sv / n
            let v = (sq - 2.0 * m * sv + n * m * m) / n
            return sqrt(max(0.0, v))
        }

        // Night quiescent jerk floor (`jerkScale` = median of per-epoch jerk medians over the session)
        // guarded by physical accelerometer floors so ultra-quiet WHOOP 4.0 straps ignore 1–3° sleep twitches.
        let positiveMedJerks = inWindow.filter { $0.jerkCount > 0 }.map(\.jerkMedianG).sorted()
        let jerkScale: Double = {
            guard !positiveMedJerks.isEmpty else { return 1e-6 }
            let mid = positiveMedJerks.count / 2
            let med = positiveMedJerks.count % 2 == 1
                ? positiveMedJerks[mid]
                : 0.5 * (positiveMedJerks[mid - 1] + positiveMedJerks[mid])
            return max(med, 1e-6)
        }()
        let moveThr = max(jerkScale * jerkFloorMoveMult, moveFloorMinG)
        let gateThr = max(jerkScale * jerkFloorGateMult, gateFloorMinG)
        let spanSec = Double(max(endEp - startEp, 1))

        struct Feat {
            let epochSec: Int64
            let hr: Double?
            /// Circadian-detrended HR (`hr - 90 min centered ultradian baseline`): removes slow morning cortisol
            /// drift so sleeping late never paints the entire second half of the night solid REM.
            let hrRel: Double?
            let hrVar5m: Double?
            let hrFlat11m: Double?
            let moveFrac: Double
            let jerkMax: Double
            let respReg: Double?
            let clock: Double
            let minutesFromStart: Double
            let motionQuiescent: Bool
        }

        var feats: [Feat] = []
        feats.reserveCapacity(inWindow.count)
        for ep in inWindow {
            let e = ep.epochSec
            let hrMean = ep.meanHrBpm
            let hrBase90m = meanOverWindow(loSec: e - 2700, hiSec: e + 2700)
            let hrRel = hrMean.flatMap { h in hrBase90m.map { h - $0 } }
            let hrVar5m = stdOverWindow(loSec: e - 150, hiSec: e + 180)
            let hrFlat11m = stdOverWindow(loSec: e - 330, hiSec: e + 390)
            let mFrac = estimateMoveFrac(epoch: ep, moveThreshold: moveThr)
            let quiescent = (mFrac <= 0.0 && ep.jerkMaxG <= gateThr)
            feats.append(Feat(
                epochSec: e,
                hr: hrMean,
                hrRel: hrRel,
                hrVar5m: hrVar5m,
                hrFlat11m: hrFlat11m,
                moveFrac: mFrac,
                jerkMax: ep.jerkMaxG,
                respReg: ep.rsaRespReg,
                clock: min(max(Double(e + 15 - startEp) / spanSec, 0.0), 1.0),
                minutesFromStart: Double(e + 15 - startEp) / 60.0,
                motionQuiescent: quiescent
            ))
        }

        // Clamped z-scores prevent zero-inflated movement nights (95% still) from turning one 30s bed rollover
        // into a +12 sigma wake spike that breaks through the Viterbi transition penalty.
        let zhr = makeZScore(feats.map(\.hr), minZ: -3.0, maxZ: 3.0)
        let zhrRel = makeZScore(feats.map(\.hrRel), minZ: -3.0, maxZ: 3.0)
        let zhv = makeZScore(feats.map(\.hrVar5m), minZ: -3.0, maxZ: 3.0)
        let zmv = makeZScore(feats.map { Optional($0.moveFrac) }, minZ: -2.5, maxZ: 3.5)
        let zrg = makeZScore(feats.map(\.respReg), minZ: -2.5, maxZ: 2.5)
        let flatSorted = feats.compactMap(\.hrFlat11m).sorted()

        var emissions: [[Double]] = []
        emissions.reserveCapacity(feats.count)
        for f in feats {
            let zhrv = zhr(f.hr)
            let zhrRelV = zhrRel(f.hrRel)
            let zhvv = zhv(f.hrVar5m)
            let zmvv = zmv(f.moveFrac)
            let mvPen = max(0.0, zmvv)
            let flatRank = percentileRank(f.hrFlat11m, inSorted: flatSorted)
            let deepGate = deepGateSlope * max(0.0, flatRank - deepGateThresh)
            let awakeCardiac0 = 0.8 * zhvv + 0.4 * zhrv
            let awakeCardiac = f.motionQuiescent ? min(0.0, awakeCardiac0) : awakeCardiac0

            let prior = cyclePrior(clockFrac: f.clock, minutesSinceOnset: .infinity)
            var emDeep = -1.10 * zhvv - 0.25 * zhrRelV - 0.50 * mvPen - deepGate + baseLogPrior[idxDeep] + prior[idxDeep]
            var emRem = 0.60 * zhvv + 0.45 * zhrRelV - 0.60 * mvPen + baseLogPrior[idxRem] + prior[idxRem]
            let emCore = baseLogPrior[idxCore] + prior[idxCore]
            var emAwake = 1.0 * zmvv + awakeCardiac + baseLogPrior[idxAwake] + prior[idxAwake]

            if f.jerkMax > gateThr {
                emAwake += motionGateBoost
            }
            if let rg = f.respReg {
                let z = zrg(rg)
                emDeep += respWeight * z
                emRem -= respWeight * z
            }
            emissions.append([emDeep, emRem, emCore, emAwake])
        }

        // Pass 1: stage without REM-latency guard strictly to find sustained sleep onset (first 5 min asleep)
        let pass1 = viterbi4(emissions: emissions, logTransition: logTransition30s)
        let originMin = sustainedSleepOnsetIndex(labels: pass1, requiredRun: onsetSustainedEpochs30s)
            .map { feats[$0].minutesFromStart } ?? 0.0

        // Pass 2: apply graded 60-min REM-latency guard anchored to detected sleep onset & re-run Viterbi
        for i in feats.indices {
            emissions[i][idxRem] -= remLatencyGuard(feats[i].minutesFromStart - originMin)
        }
        let rawFinalStates = viterbi4(emissions: emissions, logTransition: logTransition30s)
        let finalStates = absorbBriefInteriorMicroArousals(
            states: rawFinalStates,
            hrs: feats.map(\.hr),
            jerkMaxes: feats.map(\.jerkMax),
            gateThr: gateThr
        )

        return buildOutputFromEpochs(
            epochStarts: feats.map(\.epochSec),
            stateIndices: finalStates,
            startEp: startEp,
            endEp: endEp,
            wakeDateIso: wakeDateIso,
            idPrefix: "wh4_v2",
            usedHighRes30s: true
        )
    }

    // MARK: - Path B: Upgraded PSG-Calibrated 5-Minute Fallback (Legacy Caches Without 30s Epochs)

    /// Upgrades older 5-minute-only WHOOP caches with the same PSG-calibrated mechanics:
    /// rolling 15-min HR-flatness deep gate (`0.25`), night-relative quiescent motion floor + `motionQuiescent`
    /// guard, PSG base prior (`deep = 0.15`), forbidden `awake -> deep / rem` transitions, and 2-pass 60-min REM guard.
    static func stageFiveMinFallback(
        sliceBins: [WhoopBleFiveMinBin],
        isAsleep: (WhoopBleFiveMinBin) -> Bool,
        startEp: Int64,
        endEp: Int64,
        wakeDateIso: String
    ) -> StagedSleepOutput {
        guard !sliceBins.isEmpty else {
            return StagedSleepOutput(stages: [], deepMinutes: 0, remMinutes: 0, coreMinutes: 0, awakeMinutes: 0, usedHighRes30s: false)
        }
        let asleepMask = sliceBins.map { isAsleep($0) }
        let asleepCount = asleepMask.filter { $0 }.count
        guard asleepCount >= 24 else {
            let states = asleepMask.map { $0 ? idxCore : idxAwake }
            return buildOutputFromEpochs(
                epochStarts: sliceBins.map(\.epochSec),
                stateIndices: states,
                startEp: startEp,
                endEp: endEp,
                wakeDateIso: wakeDateIso,
                idPrefix: "wh4_st",
                usedHighRes30s: false
            )
        }

        let motions = sliceBins.compactMap { $0.dynAccelG ?? $0.motionDeltaG }.sorted()
        let motionFloor: Double = {
            guard !motions.isEmpty else { return 0.008 }
            let mid = motions.count / 2
            let med = motions.count % 2 == 1 ? motions[mid] : 0.5 * (motions[mid - 1] + motions[mid])
            return max(med, 0.008)
        }()

        // Per-bin 5-min HR spread & rolling 15-min (3-bin) HR-flatness std
        func binHrValues(_ b: WhoopBleFiveMinBin) -> [Double] {
            if let mins = b.minuteHrValues, mins.count >= 2 {
                return mins.keys.sorted().compactMap { mins[$0] }
            }
            return [b.minHrBpm, b.avgHrBpm, b.maxHrBpm]
        }
        func popStd(_ vals: [Double]) -> Double? {
            guard vals.count >= 2 else { return nil }
            let m = vals.reduce(0.0, +) / Double(vals.count)
            let v = vals.reduce(0.0) { $0 + ($1 - m) * ($1 - m) } / Double(vals.count)
            return sqrt(max(0.0, v))
        }

        var hrRels: [Double?] = []
        var hrVars: [Double?] = []
        var hrFlats15m: [Double?] = []
        var relMotions: [Double] = []
        var rmssds: [Double?] = []
        hrRels.reserveCapacity(sliceBins.count)
        hrVars.reserveCapacity(sliceBins.count)
        hrFlats15m.reserveCapacity(sliceBins.count)
        relMotions.reserveCapacity(sliceBins.count)
        rmssds.reserveCapacity(sliceBins.count)

        for i in 0..<sliceBins.count {
            let b = sliceBins[i]
            // 90-minute centered rolling HR baseline (±9 bins of 5 min) to remove slow circadian morning drift
            let bLo = max(0, i - 9)
            let bHi = min(sliceBins.count - 1, i + 9)
            var baseSum = 0.0
            var baseCnt = 0
            for j in bLo...bHi {
                baseSum += sliceBins[j].avgHrBpm
                baseCnt += 1
            }
            let base90m = baseCnt > 0 ? (baseSum / Double(baseCnt)) : b.avgHrBpm
            hrRels.append(b.avgHrBpm - base90m)

            hrVars.append(popStd(binHrValues(b)) ?? max(0.0, (b.maxHrBpm - b.minHrBpm) * 0.35))
            var windowVals: [Double] = []
            for j in max(0, i - 1)...min(sliceBins.count - 1, i + 1) {
                windowVals.append(contentsOf: binHrValues(sliceBins[j]))
            }
            hrFlats15m.append(popStd(windowVals))
            let rawM = b.dynAccelG ?? b.motionDeltaG ?? motionFloor
            relMotions.append(max(0.0, (rawM - motionFloor) / max(motionFloor, 0.008)))
            rmssds.append(b.rmssdMs)
        }

        let zhr = makeZScore(sliceBins.map { Optional($0.avgHrBpm) }, minZ: -3.0, maxZ: 3.0)
        let zhrRel = makeZScore(hrRels, minZ: -3.0, maxZ: 3.0)
        let zhv = makeZScore(hrVars, minZ: -3.0, maxZ: 3.0)
        let zmv = makeZScore(relMotions.map { Optional($0) }, minZ: -2.5, maxZ: 3.5)
        let zrm = makeZScore(rmssds, minZ: -2.0, maxZ: 2.0)
        let flatSorted = hrFlats15m.compactMap { $0 }.sorted()
        let spanSec = Double(max(endEp - startEp, 3600))
        let wakeMotionBurstG = max(motionFloor * 3.0, 0.045)

        var emissions: [[Double]] = []
        emissions.reserveCapacity(sliceBins.count)
        var minutesFromStart: [Double] = []
        minutesFromStart.reserveCapacity(sliceBins.count)

        for i in 0..<sliceBins.count {
            let b = sliceBins[i]
            let clockFrac = min(max(Double(b.epochSec + 150 - startEp) / spanSec, 0.0), 1.0)
            let minFromStart = Double(b.epochSec + 150 - startEp) / 60.0
            minutesFromStart.append(minFromStart)

            let zhrv = zhr(b.avgHrBpm)
            let zhrRelV = zhrRel(hrRels[i])
            let zhvv = zhv(hrVars[i])
            let zmvv = zmv(relMotions[i])
            let mvPen = max(0.0, zmvv)
            let flatRank = percentileRank(hrFlats15m[i], inSorted: flatSorted)
            let deepGate = deepGateSlope * max(0.0, flatRank - deepGateThresh)
            let rawM = b.dynAccelG ?? b.motionDeltaG ?? motionFloor
            let quiescent = (rawM <= max(motionFloor * 1.45, 0.018)) && asleepMask[i]

            let awakeCardiac0 = 0.8 * zhvv + 0.4 * zhrv
            let awakeCardiac = quiescent ? min(0.0, awakeCardiac0) : awakeCardiac0
            let prior = cyclePrior(clockFrac: clockFrac, minutesSinceOnset: .infinity)

            var emDeep = -1.10 * zhvv - 0.25 * zhrRelV - 0.50 * mvPen - deepGate + baseLogPrior[idxDeep] + prior[idxDeep]
            var emRem = 0.60 * zhvv + 0.45 * zhrRelV - 0.60 * mvPen + baseLogPrior[idxRem] + prior[idxRem]
            let emCore = baseLogPrior[idxCore] + prior[idxCore]
            var emAwake = 1.0 * zmvv + awakeCardiac + baseLogPrior[idxAwake] + prior[idxAwake]

            if let rm = b.rmssdMs {
                let z = zrm(rm)
                emDeep += 0.35 * z
                emRem -= 0.25 * z
            }
            if let lfhf = b.lfHfRatio {
                if lfhf < 1.1 { emDeep += 0.25 } else if lfhf > 1.8 { emRem += 0.30; emDeep -= 0.25 }
            }
            if !asleepMask[i] {
                emAwake += 1.65
            } else if rawM > wakeMotionBurstG {
                emAwake += 1.2
            }
            emissions.append([emDeep, emRem, emCore, emAwake])
        }

        // Pass 1 -> sustained sleep onset (1 bin = 5 min) -> Pass 2 with graded 60-min REM-latency guard
        let pass1 = viterbi4(emissions: emissions, logTransition: logTransition5m)
        let originMin = sustainedSleepOnsetIndex(labels: pass1, requiredRun: 2)
            .map { minutesFromStart[$0] } ?? 0.0

        for i in sliceBins.indices {
            emissions[i][idxRem] -= remLatencyGuard(minutesFromStart[i] - originMin)
        }
        let finalStates = viterbi4(emissions: emissions, logTransition: logTransition5m)

        return buildOutputFromEpochs(
            epochStarts: sliceBins.map(\.epochSec),
            stateIndices: finalStates,
            startEp: startEp,
            endEp: endEp,
            wakeDateIso: wakeDateIso,
            idPrefix: "wh4_st",
            usedHighRes30s: false
        )
    }

    // MARK: - Shared Pure Math, Micro-Arousal Filtering & Viterbi Decoder

    /// Absorbs brief nocturnal micro-arousals / posture rollovers (`<= 60 s` without strong cardiac arousal,
    /// or `90 s` straddling at most two motion-burst epochs with modest HR) flanked by sleep into Core (N2).
    /// Leading sleep-onset wake, trailing final wake, and real awakenings (`>= 2 min` or strong sustained arousal)
    /// are preserved intact. Replacing interior `awake` with `core` preserves the PSG no-`awake -> deep/rem` invariant.
    private static func absorbBriefInteriorMicroArousals(
        states: [Int],
        hrs: [Double?],
        jerkMaxes: [Double],
        gateThr: Double
    ) -> [Int] {
        guard states.count >= 6,
              let firstSleep = states.firstIndex(where: { $0 != idxAwake }),
              let lastSleep = states.lastIndex(where: { $0 != idxAwake }),
              lastSleep > firstSleep else {
            return states
        }
        let sleepHrs = (0..<states.count).compactMap { idx -> Double? in
            states[idx] != idxAwake ? hrs[idx] : nil
        }.sorted()
        let sleepMedianHr: Double = {
            guard !sleepHrs.isEmpty else { return 52.0 }
            let mid = sleepHrs.count / 2
            return sleepHrs.count % 2 == 1 ? sleepHrs[mid] : 0.5 * (sleepHrs[mid - 1] + sleepHrs[mid])
        }()

        var out = states
        var i = firstSleep
        while i <= lastSleep {
            guard out[i] == idxAwake else { i += 1; continue }
            var j = i
            while j <= lastSleep && out[j] == idxAwake { j += 1 }
            let runLen = j - i
            let runHrs = (i..<j).compactMap { hrs[$0] }
            let meanHr = runHrs.isEmpty ? sleepMedianHr : (runHrs.reduce(0.0, +) / Double(runHrs.count))
            let burstCount = (i..<j).reduce(0) { $0 + (jerkMaxes[$1] > gateThr ? 1 : 0) }

            let isBriefRollover =
                (runLen <= 2 && meanHr < sleepMedianHr + 14.0)
                || (runLen == 3 && burstCount <= 2 && meanHr < sleepMedianHr + 12.0)

            if isBriefRollover {
                for k in i..<j { out[k] = idxCore }
            }
            i = j
        }
        return out
    }

    private static func makeZScore(_ vals: [Double?], minZ: Double = -3.0, maxZ: Double = 3.0) -> (Double?) -> Double {
        let present = vals.compactMap { $0 }
        guard !present.isEmpty else { return { _ in 0.0 } }
        let m = present.reduce(0.0, +) / Double(present.count)
        let variance = present.reduce(0.0) { $0 + ($1 - m) * ($1 - m) } / Double(present.count)
        let sd = sqrt(variance)
        let safeSd = sd > 1e-9 ? sd : 1.0
        return { v in
            guard let v else { return 0.0 }
            return min(max((v - m) / safeSd, minZ), maxZ)
        }
    }

    private static func percentileRank(_ value: Double?, inSorted sorted: [Double]) -> Double {
        guard let v = value, !sorted.isEmpty else { return 0.5 }
        var lo = 0
        var hi = sorted.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if sorted[mid] <= v { lo = mid + 1 } else { hi = mid }
        }
        return Double(lo) / Double(sorted.count)
    }

    private static func sustainedSleepOnsetIndex(labels: [Int], requiredRun: Int) -> Int? {
        var run = 0
        for i in labels.indices {
            if labels[i] == idxAwake {
                run = 0
                continue
            }
            run += 1
            if run >= requiredRun {
                return i - requiredRun + 1
            }
        }
        return nil
    }

    private static func viterbi4(emissions: [[Double]], logTransition: [[Double]]) -> [Int] {
        let count = emissions.count
        guard count > 0 else { return [] }
        var v = emissions[0]
        var back = [[Int]](repeating: [0, 1, 2, 3], count: count)

        for t in 1..<count {
            var nextV = [Double](repeating: -1e18, count: 4)
            var bp = [Int](repeating: idxCore, count: 4)
            let emT = emissions[t]
            for cur in 0..<4 {
                var bestPrev = 0
                var bestVal = v[0] + logTransition[0][cur]
                for prev in 1..<4 {
                    let cand = v[prev] + logTransition[prev][cur]
                    if cand > bestVal {
                        bestVal = cand
                        bestPrev = prev
                    }
                }
                nextV[cur] = bestVal + emT[cur]
                bp[cur] = bestPrev
            }
            v = nextV
            back[t] = bp
        }

        var last = 0
        var bestFinal = v[0]
        for s in 1..<4 where v[s] > bestFinal {
            bestFinal = v[s]
            last = s
        }
        var path = [Int](repeating: idxCore, count: count)
        path[count - 1] = last
        if count >= 2 {
            for t in stride(from: count - 1, through: 1, by: -1) {
                last = back[t][last]
                path[t - 1] = last
            }
        }
        return path
    }

    private static func stageKind(for stateIdx: Int) -> SleepStageKind {
        switch stateIdx {
        case idxDeep: return .deep
        case idxRem: return .rem
        case idxAwake: return .awake
        default: return .core
        }
    }

    private static func buildOutputFromEpochs(
        epochStarts: [Int64],
        stateIndices: [Int],
        startEp: Int64,
        endEp: Int64,
        wakeDateIso: String,
        idPrefix: String,
        usedHighRes30s: Bool
    ) -> StagedSleepOutput {
        guard !epochStarts.isEmpty, epochStarts.count == stateIndices.count else {
            return StagedSleepOutput(stages: [], deepMinutes: 0, remMinutes: 0, coreMinutes: 0, awakeMinutes: 0, usedHighRes30s: usedHighRes30s)
        }

        var stages: [SleepStageBlock] = []
        var curKind: SleepStageKind? = nil
        var curStart: Int64 = startEp
        var curEnd: Int64 = startEp

        for i in 0..<epochStarts.count {
            let kind = stageKind(for: stateIndices[i])
            let segStart = (i == 0) ? startEp : epochStarts[i]
            let segEnd = (i == epochStarts.count - 1) ? endEp : epochStarts[i + 1]
            guard segEnd > segStart else { continue }
            if curKind == kind {
                curEnd = segEnd
            } else {
                if let k = curKind, curEnd > curStart {
                    stages.append(SleepStageBlock(
                        id: "\(idPrefix)_\(wakeDateIso)_\(stages.count)",
                        stage: k,
                        startEpochSec: curStart,
                        endEpochSec: curEnd
                    ))
                }
                curKind = kind
                curStart = segStart
                curEnd = segEnd
            }
        }
        if let k = curKind, curEnd > curStart {
            stages.append(SleepStageBlock(
                id: "\(idPrefix)_\(wakeDateIso)_\(stages.count)",
                stage: k,
                startEpochSec: curStart,
                endEpochSec: curEnd
            ))
        }

        var deepSec: Int64 = 0
        var remSec: Int64 = 0
        var coreSec: Int64 = 0
        var awakeSec: Int64 = 0
        for s in stages {
            let dur = max(0, s.endEpochSec - s.startEpochSec)
            switch s.stage {
            case .deep: deepSec += dur
            case .rem: remSec += dur
            case .core: coreSec += dur
            case .awake: awakeSec += dur
            }
        }

        return StagedSleepOutput(
            stages: stages,
            deepMinutes: Int((Double(deepSec) / 60.0).rounded()),
            remMinutes: Int((Double(remSec) / 60.0).rounded()),
            coreMinutes: Int((Double(coreSec) / 60.0).rounded()),
            awakeMinutes: Int((Double(awakeSec) / 60.0).rounded()),
            usedHighRes30s: usedHighRes30s
        )
    }
}
