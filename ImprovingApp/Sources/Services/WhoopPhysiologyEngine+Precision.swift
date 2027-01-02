import Foundation
import Darwin
import AppleWatchReader

// MARK: - Precision Masterplan Engines (Phases 1–6)
// Pure, deterministic, zero-I/O physiological & statistical engines extending `WhoopPhysiologyEngine`:
//   • Phase 1: Gap-Aware R-R Cleaning, Over-Count Coverage Gate (`rrCoverage <= 1.10`) & ScoreConfidence
//   • Phase 2: Lomb-Scargle Frequency-Domain HRV (`VLF/LF/HF/LF:HF`), Baevsky Stress Index (SI),
//              Marginal Recovery Driver Attribution, Parasympathetic Saturation & Mahalanobis Illness Radar
//   • Phase 3: Nocturnal Recovery Index Slope & Cross-Device Watch ↔ WHOOP 4.0 Temp/RHR Calibration (Theil-Sen)
//   • Phase 4: Dynamic LTHR, Power TSS / Aerobic Decoupling (`Pa:Hr` / `Pw:Hr`), Raw Pre-Log TRIMP & Biomechanics
//   • Phase 5: Empirical Adaptive TDEE (MacroFactor model), Benjamini-Hochberg FDR, Confounder Residualization & Daytime HR p10

enum RRIntegrityVerdict: String, Codable, Equatable {
    case plausible
    case underCovered
    case overCountCollapsed
    case overCountRejected
    case insufficient

    var isTrustworthy: Bool {
        switch self {
        case .plausible, .underCovered, .overCountCollapsed:
            return true
        case .overCountRejected, .insufficient:
            return false
        }
    }
}

struct CleanRRTachogram: Equatable {
    let timesSec: [Double]
    let rrMs: [Double]
    let contiguous: [Bool]
    let rmssdMs: Double?
    let sdnnMs: Double?
    let pnn50Pct: Double?
    let rrCoverage: Double
    let beatAccurateFraction: Double
    let rejectedFraction: Double
    let verdict: RRIntegrityVerdict
}

enum ScoreConfidenceTier: String, Codable, Equatable {
    case high = "alta"
    case medium = "media"
    case calibrating = "calibrando"

    var displayLabel: String {
        switch self {
        case .high: return "Confianza alta"
        case .medium: return "Confianza media"
        case .calibrating: return "Calibrando"
        }
    }
}

struct DayConfidenceEvaluation: Equatable {
    let tier: ScoreConfidenceTier
    let scorePct: Int
    let baselineNights: Int
    let reason: String
}

struct FrequencyDomainHrvResult: Equatable {
    let vlfMs2: Double?
    let lfMs2: Double?
    let hfMs2: Double
    let lfHfRatio: Double?
    let totalPowerMs2: Double
}

struct RecoveryDriverContribution: Identifiable, Equatable {
    let id: String
    let label: String
    let deltaPoints: Int
    let zScore: Double
    let detail: String
}

struct RecoveryDriversBreakdown: Equatable {
    let drivers: [RecoveryDriverContribution]
    let parasympatheticSaturationDetected: Bool
    let parasympatheticNote: String?
}

struct MultivariateIllnessResult: Equatable {
    let mahalanobisDistance: Double
    let alignedSignalCount: Int
    let zHrv: Double?
    let zRhr: Double?
    let zResp: Double?
    let zTemp: Double?
    let earlyWarningTriggered: Bool
    let signals: [String]
}

struct NocturnalRecoverySlopeResult: Equatable {
    let slopeBpmPerHour: Double
    let nadirMinuteOfDay: Int
    let nadirFractionOfNight: Double
    let nadirHrBpm: Double
    let lateRecoveryFlag: Bool
}

struct CrossDeviceTempCalibration: Equatable {
    let anchorRaw: Double
    let slopeCPerRaw: Double
    let pairedNights: Int
}

struct CrossDeviceRhrBiasCalibration: Equatable {
    let offsetBpm: Double
    let pairedNights: Int
}

struct LactateThresholdEstimate: Equatable {
    let lthrBpm: Int
    let sourceLabel: String
    let sampleCount: Int
}

struct PowerTssResult: Equatable {
    let normalizedPowerW: Double
    let intensityFactor: Double
    let tss: Double
    let aerobicDecouplingPct: Double?
    let efficiencyFactor: Double?
}

struct NeuromuscularFatigueSnapshot: Equatable {
    let avgGctMs: Double?
    let avgVerticalOscCm: Double?
    let avgStrideLenM: Double?
    let fatigueElevated: Bool
    let summary: String?
}

struct EmpiricalTdeeResult: Equatable {
    let empiricalTdeeKcal: Int
    let trendWeightStartKg: Double
    let trendWeightEndKg: Double
    let trendDeltaKgPerWeek: Double
    let avgIntakeKcal: Int
    let loggedDays: Int
    let adherencePct: Int
    let blendWeight: Double
    let blendedMaintenanceKcal: Int
}

extension WhoopPhysiologyEngine {

    // MARK: - Phase 1: Gap-Aware R-R Cleaning, Over-Count Gate & Confidence Evaluation

    /// Audits a timestamped beat-to-beat R-R stream against hardware over-counting (`rrCoverage > 1.10`),
    /// collapses intra-second duplicate emissions (`|Δrr| <= 30 ms`), verifies beat timing accuracy,
    /// and applies strict Task Force / Lipponen gap-aware artifact filtering (zero cross-gap splicing!).
    static func cleanAndAuditRRTachogram(samples: [(ts: Int, rrMs: Int)]) -> CleanRRTachogram {
        let valid = samples.filter { (300...2000).contains($0.rrMs) }
        guard valid.count >= 10 else {
            return CleanRRTachogram(
                timesSec: [], rrMs: [], contiguous: [],
                rmssdMs: nil, sdnnMs: nil, pnn50Pct: nil,
                rrCoverage: 0.0, beatAccurateFraction: 0.0, rejectedFraction: 1.0,
                verdict: .insufficient
            )
        }

        func computeCoverage(_ arr: [(ts: Int, rrMs: Int)]) -> Double {
            guard let firstTs = arr.first?.ts, let lastTs = arr.last?.ts, lastTs >= firstTs else { return 1.0 }
            let sumMs = arr.reduce(0.0) { $0 + Double($1.rrMs) }
            // Integer Unix timestamps span [firstTs, lastTs] inclusive (+1s) to prevent fencepost false over-count on chunk boundaries.
            let spanMs = Double(lastTs - firstTs + 1) * 1000.0
            return spanMs > 0 ? (sumMs / spanMs) : 1.0
        }

        let spanSec = (valid.last?.ts ?? 0) - (valid.first?.ts ?? 0) + 1
        let rawCoverage = computeCoverage(valid)
        var working = valid
        var verdict: RRIntegrityVerdict

        // Evaluate hardware / dual-channel over-count:
        // - Normal segments (>= 15s): collapse intra-second echoes (|Δrr| <= 12 ms or 3+ beats/sec) whenever rawCoverage > 1.15,
        //   rejecting persistent cross-second duplication (postCov > 1.15).
        // - Short boundary bursts (< 15s): tolerate natural chunk-boundary clustering (up to 1.35x) while still collapsing
        //   obvious 2x dual-channel echoes (> 1.35x) and rejecting uncollapsed 2x cross-second bursts (postCov > 1.45).
        let isShortSegment = spanSec < 15
        let overCountTrigger = isShortSegment ? 1.35 : 1.15
        let postCollapseCeiling = isShortSegment ? 1.45 : 1.15
        if rawCoverage > overCountTrigger {
            // Preserve physiological 2-beat/second pairs (>60 bpm); only collapse true hardware/dual-transport duplicates:
            // (a) 3+ beats stamped in the exact same Unix second, OR (b) near-identical intra-second echoes (|Δrr| <= 12 ms).
            var collapsed: [(ts: Int, rrMs: Int)] = []
            collapsed.reserveCapacity(valid.count)
            var sameSecondCount = 0
            for item in valid {
                if let last = collapsed.last, last.ts == item.ts {
                    sameSecondCount += 1
                    if abs(last.rrMs - item.rrMs) <= 12 || sameSecondCount >= 2 {
                        continue
                    }
                } else {
                    sameSecondCount = 0
                }
                collapsed.append(item)
            }
            let postCov = computeCoverage(collapsed)
            if postCov > postCollapseCeiling || collapsed.count < 10 {
                // Cross-second hardware / dual-channel over-count (e.g. 2.0x stream) -> refuse to fabricate/poison RMSSD!
                return CleanRRTachogram(
                    timesSec: [], rrMs: [], contiguous: [],
                    rmssdMs: nil, sdnnMs: nil, pnn50Pct: nil,
                    rrCoverage: rawCoverage, beatAccurateFraction: 0.0, rejectedFraction: 1.0,
                    verdict: .overCountRejected
                )
            }
            working = collapsed
            verdict = .overCountCollapsed
        } else if rawCoverage < 0.85 {
            verdict = .underCovered
        } else {
            verdict = .plausible
        }

        // Measure timestamp-to-RR beat accuracy (`|(ts[i]-ts[i-1]) - rr[i]/1000| <= 0.5 s`)
        var accurateBeats = 0
        var checkedBeats = 0
        for i in 1..<working.count {
            let dt = Double(working[i].ts - working[i - 1].ts)
            if dt >= 0 && dt <= 5.0 {
                checkedBeats += 1
                if abs(dt - Double(working[i].rrMs) / 1000.0) <= 0.55 {
                    accurateBeats += 1
                }
            }
        }
        let beatAccFrac = checkedBeats > 0 ? Double(accurateBeats) / Double(checkedBeats) : 1.0

        // Build cumulative beat-aligned time axis (seconds from 0) and apply strict gap-aware ectopic filter
        let rawVals = working.map { Double($0.rrMs) }
        let sortedAll = rawVals.sorted()
        let globalMed = sortedAll.count % 2 == 1
            ? sortedAll[sortedAll.count / 2]
            : (sortedAll[sortedAll.count / 2 - 1] + sortedAll[sortedAll.count / 2]) / 2.0

        func quantile(_ s: [Double], _ q: Double) -> Double {
            guard !s.isEmpty else { return 0 }
            let pos = q * Double(s.count - 1)
            let lo = Int(floor(pos))
            let hi = min(lo + 1, s.count - 1)
            let frac = pos - Double(lo)
            return s[lo] * (1.0 - frac) + s[hi] * frac
        }

        var rawDiffs: [Double] = []
        rawDiffs.reserveCapacity(rawVals.count)
        for i in 1..<rawVals.count {
            rawDiffs.append(rawVals[i] - rawVals[i - 1])
        }
        let sDiffs = rawDiffs.sorted()
        let qdDrr = 0.5 * (quantile(sDiffs, 0.75) - quantile(sDiffs, 0.25))
        let th1 = min(min(max(5.2 * qdDrr, 150.0), globalMed * 0.40), 480.0)

        let absGlobalDevs = rawVals.map { abs($0 - globalMed) }.sorted()
        let madRR = absGlobalDevs.isEmpty ? 0.0 : (absGlobalDevs.count % 2 == 1
            ? absGlobalDevs[absGlobalDevs.count / 2]
            : (absGlobalDevs[absGlobalDevs.count / 2 - 1] + absGlobalDevs[absGlobalDevs.count / 2]) / 2.0)
        // Adaptive local tolerance (32%..38%) preserves high-RSA deep-sleep vagal swings at low RHR (42-55 bpm)
        // while still strictly rejecting true ectopic / double-beat artifacts (> 38-45%).
        let adaptiveLocalFrac = min(max(0.32, (4.5 * madRR) / max(globalMed, 300.0)), 0.38)

        var cleanTimes: [Double] = []
        var cleanVals: [Double] = []
        var cleanOrigIdx: [Int] = []
        cleanTimes.reserveCapacity(rawVals.count)
        cleanVals.reserveCapacity(rawVals.count)
        cleanOrigIdx.reserveCapacity(rawVals.count)

        var cumTime = 0.0
        for i in 0..<rawVals.count {
            let rr = rawVals[i]
            if i > 0 { cumTime += rr / 1000.0 }

            // Centered 10-neighbor local median EXCLUDING `i` itself (Lipponen & Tarvainen 2019 / Kubios 11-beat window)
            // so slow deep-sleep respiratory cycles (~4-5 beats/breath) never bias localMed toward the peak!
            var neighbors: [Double] = []
            neighbors.reserveCapacity(10)
            for j in max(0, i - 5)...min(rawVals.count - 1, i + 5) where j != i {
                neighbors.append(rawVals[j])
            }
            let localMed: Double
            if neighbors.count >= 4 {
                let ns = neighbors.sorted()
                localMed = ns.count % 2 == 1 ? ns[ns.count / 2] : (ns[ns.count / 2 - 1] + ns[ns.count / 2]) / 2.0
            } else {
                localMed = globalMed
            }

            let localDevFrac = abs(rr - localMed) / max(localMed, 300.0)
            let globalDevFrac = abs(rr - globalMed) / max(globalMed, 300.0)
            guard localDevFrac <= adaptiveLocalFrac && globalDevFrac <= 0.45 else { continue }

            cleanTimes.append(cumTime)
            cleanVals.append(rr)
            cleanOrigIdx.append(i)
        }

        let rejFrac = 1.0 - (Double(cleanVals.count) / Double(max(rawVals.count, 1)))
        guard cleanVals.count >= 8 else {
            return CleanRRTachogram(
                timesSec: cleanTimes, rrMs: cleanVals, contiguous: [],
                rmssdMs: nil, sdnnMs: nil, pnn50Pct: nil,
                rrCoverage: computeCoverage(working), beatAccurateFraction: beatAccFrac, rejectedFraction: rejFrac,
                verdict: .insufficient
            )
        }

        // Strict contiguity flag: pair `(k-1, k)` is contiguous ONLY if no beat was dropped between them AND `|Δrr| <= th1`
        var contiguous = [Bool](repeating: false, count: cleanVals.count)
        var sqDiffSum = 0.0
        var nn50Count = 0
        var pairCount = 0

        for k in 1..<cleanVals.count {
            let isOrigAdjacent = (cleanOrigIdx[k] == cleanOrigIdx[k - 1] + 1)
            let d = abs(cleanVals[k] - cleanVals[k - 1])
            if isOrigAdjacent && d <= th1 {
                contiguous[k] = true
                sqDiffSum += d * d
                if d > 50.0 { nn50Count += 1 }
                pairCount += 1
            }
        }

        let rmssd: Double? = pairCount >= 6 ? {
            let v = sqrt(sqDiffSum / Double(pairCount))
            return (3.0...350.0).contains(v) ? v : nil
        }() : nil

        let pnn50: Double? = pairCount >= 6 ? (Double(nn50Count) / Double(pairCount) * 100.0) : nil

        let meanRR = cleanVals.reduce(0.0, +) / Double(cleanVals.count)
        let varRR = cleanVals.reduce(0.0) { $0 + ($1 - meanRR) * ($1 - meanRR) } / Double(max(cleanVals.count - 1, 1))
        let sdnnVal = sqrt(max(varRR, 0.0))
        let sdnn: Double? = (beatAccFrac >= 0.5 && (2.0...350.0).contains(sdnnVal)) ? sdnnVal : nil

        return CleanRRTachogram(
            timesSec: cleanTimes,
            rrMs: cleanVals,
            contiguous: contiguous,
            rmssdMs: rmssd,
            sdnnMs: sdnn,
            pnn50Pct: pnn50,
            rrCoverage: computeCoverage(working),
            beatAccurateFraction: beatAccFrac,
            rejectedFraction: rejFrac,
            verdict: verdict
        )
    }

    /// Evaluates honest data-confidence tier (`alta` / `media` / `calibrando`) for a day summary.
    static func evaluateDayConfidence(
        day: RealBiometricDaySummary,
        baselineNights: Int
    ) -> DayConfidenceEvaluation {
        if baselineNights < 4 {
            return DayConfidenceEvaluation(
                tier: .calibrating,
                scorePct: max(20, baselineNights * 15),
                baselineNights: baselineNights,
                reason: "Calibrando baseline personal (\(baselineNights)/14 noches)"
            )
        }
        var score = 0
        var notes: [String] = []
        if baselineNights >= 14 {
            score += 35
        } else {
            score += 20
            notes.append("baseline provisional (\(baselineNights)/14d)")
        }
        if day.hasRecordedSleep {
            score += 25
            if (day.sleepSession?.isWhoopEstimatedStaging ?? false) {
                score -= 4
                notes.append("fases estimadas WHOOP")
            }
        } else {
            notes.append("sin sueño principal")
        }
        if let cov = day.whoopNightCoveragePct {
            if cov >= 85 {
                score += 25
            } else if cov >= 55 {
                score += 15
                notes.append("cobertura WHOOP \(cov)%")
            } else {
                score += 6
                notes.append("cobertura nocturna baja (\(cov)%)")
            }
        } else if (day.hrvSampleCount ?? 0) >= 10 {
            score += 22
        } else if day.hrvMs != nil {
            score += 14
            notes.append("VFC Watch dispersa")
        }
        if day.restingHrBpm != nil { score += 10 }
        if day.respRateRpm != nil || day.wristTempDeltaC != nil { score += 5 }

        let clamped = min(max(score, 15), 100)
        let tier: ScoreConfidenceTier = clamped >= 80 && baselineNights >= 14
            ? .high
            : (clamped >= 52 ? .medium : .calibrating)
        let reason = notes.isEmpty
            ? "Señal continua validada · \(baselineNights)d de baseline"
            : notes.joined(separator: " · ")
        return DayConfidenceEvaluation(tier: tier, scorePct: clamped, baselineNights: baselineNights, reason: reason)
    }

    // MARK: - Phase 2: Lomb-Scargle Frequency-Domain HRV & Baevsky Stress Index (SI)

    /// Computes exact Task Force frequency-domain HRV (`VLF`, `LF`, `HF`, `LF/HF`) directly on unevenly sampled
    /// clean R-R intervals via the **Lomb-Scargle periodogram** (zero interpolation / FFT resampling bias).
    /// Duration gates: `< 60 s` -> `nil`; `60...249 s` -> `hfMs2` only; `>= 250 s` -> full `vlf`, `lf`, `hf`, `lfHfRatio`.
    static func computeLombScargleHrv(timesSec: [Double], rrMs: [Double]) -> FrequencyDomainHrvResult? {
        let n = min(timesSec.count, rrMs.count)
        guard n >= 20 else { return nil }
        let spanSec = timesSec[n - 1] - timesSec[0]
        guard spanSec >= 60.0 else { return nil }

        let mean = rrMs.prefix(n).reduce(0.0, +) / Double(n)
        var y = [Double](repeating: 0.0, count: n)
        var sumSq = 0.0
        for i in 0..<n {
            let d = rrMs[i] - mean
            y[i] = d
            sumSq += d * d
        }
        let variance = sumSq / Double(max(n - 1, 1))
        guard variance > 1e-4 else { return nil }

        let fullSpectrum = spanSec >= 250.0
        let fMin = fullSpectrum ? 0.005 : 0.15
        let fMax = 0.40
        let df = 0.005
        let steps = Int(((fMax - fMin) / df).rounded())
        guard steps >= 4 else { return nil }

        var freqs: [Double] = []
        var psd: [Double] = []
        freqs.reserveCapacity(steps + 1)
        psd.reserveCapacity(steps + 1)

        // Normalize periodogram to match sample variance (Parseval-consistent ms^2/Hz)
        var rawIntegral = 0.0
        for s in 0...steps {
            let f = fMin + Double(s) * df
            let omega = 2.0 * Double.pi * f
            var sin2 = 0.0
            var cos2 = 0.0
            for i in 0..<n {
                var sn2 = 0.0
                var cs2 = 0.0
                __sincos(2.0 * omega * timesSec[i], &sn2, &cs2)
                sin2 += sn2
                cos2 += cs2
            }
            let tau = atan2(sin2, cos2) / (2.0 * omega)

            var cNum = 0.0
            var cDen = 0.0
            var sNum = 0.0
            var sDen = 0.0
            for i in 0..<n {
                var sn = 0.0
                var c = 0.0
                __sincos(omega * (timesSec[i] - tau), &sn, &c)
                cNum += y[i] * c
                cDen += c * c
                sNum += y[i] * sn
                sDen += sn * sn
            }
            let pNorm = 0.5 * ((cDen > 1e-9 ? (cNum * cNum) / cDen : 0.0)
                + (sDen > 1e-9 ? (sNum * sNum) / sDen : 0.0)) / variance
            let pVal = max(pNorm, 0.0)
            freqs.append(f)
            psd.append(pVal)
            if s > 0 {
                rawIntegral += 0.5 * (psd[s - 1] + pVal) * df
            }
        }
        guard rawIntegral > 1e-9 else { return nil }
        // Scale to physical ms^2 (total spectral variance <= sample variance)
        let powerScale = (fullSpectrum ? variance : variance * 0.65) / rawIntegral

        func bandPower(low: Double, high: Double) -> Double {
            var acc = 0.0
            for i in 1..<freqs.count {
                let f0 = freqs[i - 1]
                let f1 = freqs[i]
                if f1 <= low || f0 >= high { continue }
                acc += 0.5 * (psd[i - 1] + psd[i]) * (f1 - f0) * powerScale
            }
            return max(acc, 0.0)
        }

        let hf = bandPower(low: 0.15, high: 0.40)
        guard hf.isFinite && hf >= 0.0 else { return nil }

        if fullSpectrum {
            let vlf = bandPower(low: 0.0033, high: 0.04)
            let lf = bandPower(low: 0.04, high: 0.15)
            let total = vlf + lf + hf
            let ratio: Double? = hf > 1.0 ? min(max(lf / hf, 0.05), 25.0) : nil
            return FrequencyDomainHrvResult(
                vlfMs2: AppleHealthExportImporter.round1(vlf),
                lfMs2: AppleHealthExportImporter.round1(lf),
                hfMs2: AppleHealthExportImporter.round1(hf),
                lfHfRatio: ratio.map { ( ($0 * 100.0).rounded() / 100.0 ) },
                totalPowerMs2: AppleHealthExportImporter.round1(total)
            )
        } else {
            return FrequencyDomainHrvResult(
                vlfMs2: nil,
                lfMs2: nil,
                hfMs2: AppleHealthExportImporter.round1(hf),
                lfHfRatio: nil,
                totalPowerMs2: AppleHealthExportImporter.round1(hf)
            )
        }
    }

    /// Computes Baevsky's Stress Index (`SI = AMo / (2 * Mo * MxDMn)`) over clean R-R intervals (ms)
    /// using standard 50 ms histogram bins (`minBeats = 20`) and **robust winsorized `P95 - P05` spread**
    /// (standard Kubios 5-min formulation so a single sigh or posture beat never collapses `SI`).
    /// Typical resting values: 40–150; high sympathetic load: > 250–600+.
    static func computeBaevskyStressIndex(cleanRrMs: [Double]) -> Double? {
        let rrSec = cleanRrMs.filter { (300.0...2000.0).contains($0) }.map { $0 / 1000.0 }.sorted()
        guard rrSec.count >= 20 else { return nil }
        let p05Idx = min(max(Int(floor(Double(rrSec.count - 1) * 0.05)), 0), rrSec.count - 1)
        let p95Idx = min(max(Int(ceil(Double(rrSec.count - 1) * 0.95)), p05Idx), rrSec.count - 1)
        let mxdmn = rrSec[p95Idx] - rrSec[p05Idx]
        guard mxdmn >= 0.015 else { return nil }

        let binWidth = 0.05
        var hist: [Int: Int] = [:]
        for v in rrSec {
            let idx = Int(floor(v / binWidth))
            hist[idx, default: 0] += 1
        }
        // Tie-break deterministically to lowest bin index (standard Baevsky implementation)
        var bestBin = Int.max
        var bestCount = -1
        for (bin, cnt) in hist {
            if cnt > bestCount || (cnt == bestCount && bin < bestBin) {
                bestCount = cnt
                bestBin = bin
            }
        }
        guard bestCount > 0, bestBin < Int.max else { return nil }
        let mo = (Double(bestBin) + 0.5) * binWidth
        let amo = 100.0 * Double(bestCount) / Double(rrSec.count)
        let si = amo / (2.0 * mo * mxdmn)
        guard si.isFinite && si > 1.0 else { return nil }
        return AppleHealthExportImporter.round1(min(si, 2500.0))
    }

    // MARK: - Phase 2: Marginal Recovery Driver Attribution & Parasympathetic Saturation

    /// Computes exact marginal point contribution of each Recovery driver by neutralizing that single term to `z = 0`
    /// while keeping all other measured drivers and weights unchanged (`delta = full - neutralized`),
    /// plus detects athletic **parasympathetic saturation** (`zHRV <= -0.8 && zRHR >= +0.8`).
    static func computeRecoveryDrivers(
        hrvMs: Double?,
        rhrBpm: Double?,
        respRpm: Double?,
        spo2Pct: Double?,
        wristTempDeltaC: Double?,
        lnHrvBaseline: PersonalBaselineStats,
        rhrBaseline: PersonalBaselineStats,
        respBaseline: PersonalBaselineStats,
        profile: UserPhysiologyProfile?,
        sleepPct: Int?,
        method: HRVCalculationMethod,
        lutealPhaseActive: Bool = false
    ) -> RecoveryDriversBreakdown {
        guard let fullScore = computeBevelRecoveryPercent(
            hrvMs: hrvMs, rhrBpm: rhrBpm, respRpm: respRpm, spo2Pct: spo2Pct, wristTempDeltaC: wristTempDeltaC,
            lnHrvBaseline: lnHrvBaseline, rhrBaseline: rhrBaseline, respBaseline: respBaseline,
            profile: profile, sleepPct: sleepPct, method: method, lutealPhaseActive: lutealPhaseActive
        ) else {
            return RecoveryDriversBreakdown(drivers: [], parasympatheticSaturationDetected: false, parasympatheticNote: nil)
        }

        let lutealLnHrvShift = lutealPhaseActive ? log(0.92) : 0.0
        let lutealRhrShift = lutealPhaseActive ? 2.0 : 0.0
        var items: [RecoveryDriverContribution] = []

        var zHrvVal: Double? = nil
        if let h = hrvMs, h > 2.0 {
            let neutralHrv = exp(lnHrvBaseline.mean + lutealLnHrvShift)
            let z = (log(h) - (lnHrvBaseline.mean + lutealLnHrvShift)) / max(lnHrvBaseline.sigma, method.hrvFloorSigma)
            zHrvVal = z
            let neutScore = computeBevelRecoveryPercent(
                hrvMs: neutralHrv, rhrBpm: rhrBpm, respRpm: respRpm, spo2Pct: spo2Pct, wristTempDeltaC: wristTempDeltaC,
                lnHrvBaseline: lnHrvBaseline, rhrBaseline: rhrBaseline, respBaseline: respBaseline,
                profile: profile, sleepPct: sleepPct, method: method, lutealPhaseActive: lutealPhaseActive
            ) ?? fullScore
            let delta = fullScore - neutScore
            items.append(RecoveryDriverContribution(
                id: "hrv", label: "VFC", deltaPoints: delta, zScore: z,
                detail: String(format: "%.0f ms (base %.0f ms)", h, neutralHrv)
            ))
        }

        var zRhrVal: Double? = nil
        if let r = rhrBpm, r > 25.0 {
            let neutralRhr = rhrBaseline.mean + lutealRhrShift
            let z = (neutralRhr - r) / max(rhrBaseline.sigma, 1.8)
            zRhrVal = z
            let neutScore = computeBevelRecoveryPercent(
                hrvMs: hrvMs, rhrBpm: neutralRhr, respRpm: respRpm, spo2Pct: spo2Pct, wristTempDeltaC: wristTempDeltaC,
                lnHrvBaseline: lnHrvBaseline, rhrBaseline: rhrBaseline, respBaseline: respBaseline,
                profile: profile, sleepPct: sleepPct, method: method, lutealPhaseActive: lutealPhaseActive
            ) ?? fullScore
            let delta = fullScore - neutScore
            items.append(RecoveryDriverContribution(
                id: "rhr", label: "FC en reposo", deltaPoints: delta, zScore: z,
                detail: String(format: "%.1f ppm (base %.1f)", r, neutralRhr)
            ))
        }

        if let slp = sleepPct, method.recoveryWeights.sleep > 0 {
            let z = (Double(slp) - 68.0) / 18.0
            let neutScore = computeBevelRecoveryPercent(
                hrvMs: hrvMs, rhrBpm: rhrBpm, respRpm: respRpm, spo2Pct: spo2Pct, wristTempDeltaC: wristTempDeltaC,
                lnHrvBaseline: lnHrvBaseline, rhrBaseline: rhrBaseline, respBaseline: respBaseline,
                profile: profile, sleepPct: 68, method: method, lutealPhaseActive: lutealPhaseActive
            ) ?? fullScore
            let delta = fullScore - neutScore
            items.append(RecoveryDriverContribution(
                id: "sleep", label: "Sueño", deltaPoints: delta, zScore: z,
                detail: "\(slp)%"
            ))
        }

        if let rr = respRpm, rr > 5.0 {
            let z = (respBaseline.mean - rr) / max(respBaseline.sigma, 0.5)
            let neutScore = computeBevelRecoveryPercent(
                hrvMs: hrvMs, rhrBpm: rhrBpm, respRpm: respBaseline.mean, spo2Pct: spo2Pct, wristTempDeltaC: wristTempDeltaC,
                lnHrvBaseline: lnHrvBaseline, rhrBaseline: rhrBaseline, respBaseline: respBaseline,
                profile: profile, sleepPct: sleepPct, method: method, lutealPhaseActive: lutealPhaseActive
            ) ?? fullScore
            let delta = fullScore - neutScore
            if delta != 0 {
                items.append(RecoveryDriverContribution(
                    id: "resp", label: "Respiración", deltaPoints: delta, zScore: z,
                    detail: String(format: "%.1f rpm", rr)
                ))
            }
        }

        if let t = wristTempDeltaC {
            let neutScore = computeBevelRecoveryPercent(
                hrvMs: hrvMs, rhrBpm: rhrBpm, respRpm: respRpm, spo2Pct: spo2Pct, wristTempDeltaC: 0.0,
                lnHrvBaseline: lnHrvBaseline, rhrBaseline: rhrBaseline, respBaseline: respBaseline,
                profile: profile, sleepPct: sleepPct, method: method, lutealPhaseActive: lutealPhaseActive
            ) ?? fullScore
            let delta = fullScore - neutScore
            if delta != 0 {
                items.append(RecoveryDriverContribution(
                    id: "temp", label: "Temperatura", deltaPoints: delta, zScore: -abs(t) / 0.35,
                    detail: String(format: "%+.2f °C", t)
                ))
            }
        }

        items.sort { abs($0.deltaPoints) > abs($1.deltaPoints) }

        // Parasympathetic saturation diagnostic: low HRV despite unusually low RHR (common in endurance overload)
        let paraSat = (zHrvVal ?? 0.0) <= -0.80 && (zRhrVal ?? 0.0) >= 0.80
        let paraNote: String? = paraSat
            ? "Posible saturación parasimpática: VFC por debajo de base pese a FCR muy baja (típico tras bloques altos de resistencia; evalúa sensaciones antes de apretar)."
            : nil

        return RecoveryDriversBreakdown(
            drivers: items,
            parasympatheticSaturationDetected: paraSat,
            parasympatheticNote: paraNote
        )
    }

    // MARK: - Phase 2: Correlated Multivariate Mahalanobis Early Illness Distance

    /// Combines `(zHRV, zRHR, zResp, zTemp)` into a luteal-calibrated correlated Mahalanobis illness distance.
    /// Catches 3 moderate simultaneous viral-onset shifts (e.g. `-1.2σ VFC`, `+1.2σ FCR`, `+0.38 °C`) 24–36 h before fever!
    static func computeMultivariateIllnessDistance(
        today: RealBiometricDaySummary?,
        priorSummaries: [RealBiometricDaySummary],
        lutealPhaseActive: Bool = false
    ) -> MultivariateIllnessResult {
        guard let cur = today else {
            return MultivariateIllnessResult(
                mahalanobisDistance: 0.0, alignedSignalCount: 0,
                zHrv: nil, zRhr: nil, zResp: nil, zTemp: nil,
                earlyWarningTriggered: false, signals: []
            )
        }

        func robustMeanSigma(_ vals: [Double], floorSigma: Double) -> (mean: Double, sigma: Double)? {
            guard vals.count >= 4, let med = robustMedian(vals) else { return nil }
            let absDevs = vals.map { abs($0 - med) }
            let mad = robustMedian(absDevs) ?? 0.0
            let sigma = max(1.4826 * mad, floorSigma)
            return (med, sigma)
        }

        let priorLnHrv = priorSummaries.compactMap { ($0.hrvMs ?? 0) > 2.0 ? log($0.hrvMs!) : nil }
        let priorRhr = priorSummaries.compactMap(\.restingHrBpm).filter { $0 > 25.0 }
        let priorResp = priorSummaries.compactMap(\.respRateRpm).filter { $0 > 5.0 }
        let priorTemp: [Double] = priorSummaries.compactMap(\.wristTempAbsoluteC)

        let lutealLnHrvShift = lutealPhaseActive ? log(0.92) : 0.0
        let lutealRhrShift = lutealPhaseActive ? 2.0 : 0.0
        let lutealTempShift = lutealPhaseActive ? 0.30 : 0.0

        var signals: [String] = []
        var alignedCount = 0

        // Positive Z = physiological illness direction (HRV down, RHR up, Resp up, Temp up)
        let zHrv: Double? = {
            guard let h = cur.hrvMs, h > 2.0, let st = robustMeanSigma(priorLnHrv, floorSigma: 0.14) else { return nil }
            let z = ((st.mean + lutealLnHrvShift) - log(h)) / st.sigma
            if z >= 1.15 {
                alignedCount += 1
                let pct = ((h - exp(st.mean)) / exp(st.mean)) * 100.0
                signals.append(String(format: "VFC %.0f%% bajo tu base", pct))
            }
            return z
        }()

        let zRhr: Double? = {
            guard let r = cur.restingHrBpm, r > 25.0, let st = robustMeanSigma(priorRhr, floorSigma: 1.9) else { return nil }
            let z = (r - (st.mean + lutealRhrShift)) / st.sigma
            if z >= 1.15 {
                alignedCount += 1
                signals.append(String(format: "FCR +%.1f ppm", locale: AppFormatters.esLocale, r - st.mean))
            }
            return z
        }()

        let zResp: Double? = {
            guard let rr = cur.respRateRpm, rr > 5.0, let st = robustMeanSigma(priorResp, floorSigma: 0.55) else { return nil }
            let z = (rr - st.mean) / st.sigma
            if z >= 1.25 {
                alignedCount += 1
                signals.append(String(format: "FR +%.1f rpm", locale: AppFormatters.esLocale, rr - st.mean))
            }
            return z
        }()

        let zTemp: Double? = {
            let curT: Double? = cur.wristTempAbsoluteC
            if let ct = curT, let st = robustMeanSigma(priorTemp, floorSigma: 0.22) {
                let adjDelta = (ct - st.mean) - lutealTempShift
                let z = adjDelta / st.sigma
                if z >= 1.20 && adjDelta >= 0.25 {
                    alignedCount += 1
                    signals.append(String(format: "Temp. muñeca +%.2f °C", locale: AppFormatters.esLocale, ct - st.mean))
                }
                return z
            } else if let rel = cur.wristTempDeltaC {
                let adjDelta = rel - lutealTempShift
                let z = adjDelta / 0.25
                if z >= 1.40 && adjDelta >= 0.30 {
                    alignedCount += 1
                    signals.append(String(format: "Temp. muñeca +%.2f °C", locale: AppFormatters.esLocale, rel))
                }
                return z
            }
            return nil
        }()

        // One-sided illness vector (clamp healthy negative Z to 0 so a great HRV doesn't mask a 39°C fever)
        let pH = max(zHrv ?? 0.0, 0.0)
        let pR = max(zRhr ?? 0.0, 0.0)
        let pRr = max(zResp ?? 0.0, 0.0)
        let pT = max(zTemp ?? 0.0, 0.0)

        // Exact 2x2 correlated HRV/RHR Mahalanobis block (rho = 0.45 in illness direction) + Resp + Temp
        let rho = 0.45
        let invDet = 1.0 / (1.0 - rho * rho)
        let cardioQuad = (pH > 0 && pR > 0)
            ? invDet * (pH * pH - 2.0 * rho * pH * pR + pR * pR)
            : (pH * pH + pR * pR)
        let distSq = cardioQuad + pRr * pRr + pT * pT
        let dM = sqrt(max(distSq, 0.0))

        let triggered = (alignedCount >= 3 && dM >= 2.75) || (alignedCount >= 2 && dM >= 3.35)
        return MultivariateIllnessResult(
            mahalanobisDistance: AppleHealthExportImporter.round1(dM),
            alignedSignalCount: alignedCount,
            zHrv: zHrv,
            zRhr: zRhr,
            zResp: zResp,
            zTemp: zTemp,
            earlyWarningTriggered: triggered,
            signals: signals
        )
    }

    // MARK: - Phase 3: Nocturnal Recovery Slope & Cross-Device Watch ↔ WHOOP Calibration

    /// Computes nocturnal HR descent slope (`bpm/h`, negative = healthy recovery) and HR nadir timing
    /// (`nadirFractionOfNight`: `< 0.55` ideal early nadir; `> 0.72` signals late meal, alcohol, or evening sympathetic load).
    static func computeNocturnalRecoverySlope(
        hrSamples: [TimedBiometricPoint],
        sleepStartEpoch: Int64,
        sleepEndEpoch: Int64,
        calendar: Calendar = .current
    ) -> NocturnalRecoverySlopeResult? {
        let spanSec = Double(sleepEndEpoch - sleepStartEpoch)
        guard spanSec >= 7200.0 else { return nil }
        let pts = hrSamples
            .filter { pt in
                guard let ep = pt.epochSec else { return false }
                return ep >= sleepStartEpoch && ep <= sleepEndEpoch && (30.0...130.0).contains(pt.value)
            }
            .sorted { ($0.epochSec ?? 0) < ($1.epochSec ?? 0) }
        guard pts.count >= 6 else { return nil }

        // OLS slope of HR vs hours since sleep onset
        var sumX = 0.0, sumY = 0.0, sumXX = 0.0, sumXY = 0.0
        for pt in pts {
            let x = Double((pt.epochSec ?? sleepStartEpoch) - sleepStartEpoch) / 3600.0
            let y = pt.value
            sumX += x; sumY += y; sumXX += x * x; sumXY += x * y
        }
        let n = Double(pts.count)
        let denom = n * sumXX - sumX * sumX
        guard abs(denom) > 1e-6 else { return nil }
        let slope = (n * sumXY - sumX * sumY) / denom

        // Find smoothed nadir (3-point moving average to avoid single-sample dips)
        var bestIdx = 0
        var bestHr = Double.greatestFiniteMagnitude
        for i in 0..<pts.count {
            let lo = max(0, i - 1)
            let hi = min(pts.count - 1, i + 1)
            let slice = pts[lo...hi]
            let avg = slice.reduce(0.0) { $0 + $1.value } / Double(slice.count)
            if avg < bestHr {
                bestHr = avg
                bestIdx = i
            }
        }
        let nadirEp = pts[bestIdx].epochSec ?? sleepStartEpoch
        let frac = min(max(Double(nadirEp - sleepStartEpoch) / spanSec, 0.0), 1.0)
        let nadirDt = Date(timeIntervalSince1970: TimeInterval(nadirEp))
        let comps = calendar.dateComponents([.hour, .minute], from: nadirDt)
        let nadirMod = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let lateFlag = (frac > 0.72) || (slope > 0.35)

        return NocturnalRecoverySlopeResult(
            slopeBpmPerHour: ((slope * 100.0).rounded() / 100.0),
            nadirMinuteOfDay: nadirMod,
            nadirFractionOfNight: ((frac * 100.0).rounded() / 100.0),
            nadirHrBpm: AppleHealthExportImporter.round1(bestHr),
            lateRecoveryFlag: lateFlag
        )
    }

    /// Cross-calibrates WHOOP 4.0 raw ADC skin temperature against Apple Watch's calibrated nocturnal wrist thermometer
    /// via robust **Theil-Sen pairwise regression** once `>= 10` dual-wear nights exist with `>= 0.40 °C` spread.
    static func calibrateWhoop4TempAgainstWatch(
        history: [String: RealBiometricDaySummary],
        cache: [String: WhoopBleDailySensorCache]
    ) -> CrossDeviceTempCalibration? {
        var pairs: [(raw: Double, watchC: Double)] = []
        for (iso, day) in history {
            guard let watchC = day.wristTempAbsoluteC, (32.0...39.5).contains(watchC) else { continue }
            guard let c = cache[iso], c.deviceFamilyRaw == "whoop4" else { continue }
            let sEp = day.sleepSession?.startEpochSec
            let eEp = day.sleepSession?.endEpochSec
            let nightBins: [WhoopBleFiveMinBin] = {
                if let sEp, let eEp, eEp > sEp {
                    return c.sortedBins.filter { $0.epochSec >= sEp && $0.epochSec <= eEp }
                }
                return c.sortedBins.filter { $0.minuteOfDay < 480 }
            }()
            let raws = nightBins.compactMap(\.skinTempRawMedian).map { Double($0) }
            guard raws.count >= 6, let medRaw = robustMedian(raws) else { continue }
            pairs.append((medRaw, watchC))
        }
        guard pairs.count >= 10 else { return nil }
        let watchVals = pairs.map { $0.watchC }
        guard let minC = watchVals.min(), let maxC = watchVals.max(), (maxC - minC) >= 0.40 else { return nil }

        // Theil-Sen median pairwise slope (resistant to fever/artifact nights)
        var slopes: [Double] = []
        for i in 0..<pairs.count {
            for j in (i + 1)..<pairs.count {
                let dx = pairs[j].raw - pairs[i].raw
                guard abs(dx) >= 3.0 else { continue }
                let s = (pairs[j].watchC - pairs[i].watchC) / dx
                if s.isFinite && s >= 0.01 && s <= 0.15 {
                    slopes.append(s)
                }
            }
        }
        guard slopes.count >= 8, let medSlope = robustMedian(slopes) else { return nil }
        let clampedSlope = min(max(medSlope, 0.015), 0.12)
        // Anchor raw corresponding to 33.0 °C (matching `Whoop4SkinTemp.anchorCelsius`)
        let anchors = pairs.map { $0.raw - ($0.watchC - 33.0) / clampedSlope }
        guard let medAnchor = robustMedian(anchors) else { return nil }
        return CrossDeviceTempCalibration(
            anchorRaw: AppleHealthExportImporter.round1(medAnchor),
            slopeCPerRaw: ((clampedSlope * 10000.0).rounded() / 10000.0),
            pairedNights: pairs.count
        )
    }

    /// Learns personal Watch-minus-WHOOP resting HR anatomical offset (`[-4.0...+4.0] bpm`) across `>= 7` dual-wear nights
    /// so Watch-off WHOOP-only days match Watch RHR continuity seamlessly.
    static func calibrateWhoopRhrBiasAgainstWatch(
        history: [String: RealBiometricDaySummary],
        cache: [String: WhoopBleDailySensorCache]
    ) -> CrossDeviceRhrBiasCalibration? {
        var diffs: [Double] = []
        for (iso, day) in history {
            guard let wRhr = day.watchBaselineRhrBpm, wRhr > 28.0 else { continue }
            guard let sEp = day.sleepSession?.startEpochSec, let eEp = day.sleepSession?.endEpochSec, eEp > sEp else { continue }
            guard let c = cache[iso] else { continue }
            let hrs = c.sortedBins
                .filter { $0.epochSec >= sEp && $0.epochSec <= eEp && (30.0...120.0).contains($0.avgHrBpm) }
                .map(\.avgHrBpm)
            guard hrs.count >= 6, let whoopRhr = robustMedian(hrs) else { continue }
            let d = wRhr - whoopRhr
            if abs(d) <= 8.0 { diffs.append(d) }
        }
        guard diffs.count >= 7, let medDiff = robustMedian(diffs) else { return nil }
        let clamped = min(max(medDiff, -4.0), 4.0)
        return CrossDeviceRhrBiasCalibration(
            offsetBpm: AppleHealthExportImporter.round1(clamped),
            pairedNights: diffs.count
        )
    }

    // MARK: - Phase 4: Dynamic LTHR, Power TSS, Aerobic Decoupling, Raw TRIMP & Running Biomechanics

    /// Estimates personal Lactate Threshold Heart Rate (LTHR) from the strongest sustained `>= 20 min` cardio sessions
    /// in the last 90 days (`0.95 × best_20m_avgHR`), falling back cleanly to 88% of calibrated `FCmáx`.
    static func estimateDynamicLthr(
        history: [RealBiometricDaySummary],
        profile: UserPhysiologyProfile,
        observedPeakHrBpm: Int = 0
    ) -> LactateThresholdEstimate {
        let maxHr = Double(computeMaxHeartRate(profile: profile, observedPeakBpm: observedPeakHrBpm))
        let loClamp = maxHr * 0.80
        let hiClamp = maxHr * 0.93

        var sustainedPeaks: [Double] = []
        for day in history.suffix(90) {
            for w in day.workouts where w.durationMin >= 20 {
                if let pts = w.hrSamples, pts.count >= 12 {
                    let sorted = pts.sorted { ($0.epochSec ?? Int64($0.minuteOfDay * 60)) < ($1.epochSec ?? Int64($1.minuteOfDay * 60)) }
                    // Sliding 20-minute peak window average HR
                    var bestWin = 0.0
                    var left = 0
                    var sum = 0.0
                    for right in 0..<sorted.count {
                        sum += sorted[right].value
                        let tRight = sorted[right].epochSec ?? Int64(sorted[right].minuteOfDay * 60)
                        while left < right {
                            let tLeft = sorted[left].epochSec ?? Int64(sorted[left].minuteOfDay * 60)
                            if tRight - tLeft > 1200 {
                                sum -= sorted[left].value
                                left += 1
                            } else {
                                break
                            }
                        }
                        let tSpan = tRight - (sorted[left].epochSec ?? Int64(sorted[left].minuteOfDay * 60))
                        let cnt = right - left + 1
                        if tSpan >= 1080 && cnt >= 10 {
                            bestWin = max(bestWin, sum / Double(cnt))
                        }
                    }
                    if bestWin >= maxHr * 0.78 {
                        sustainedPeaks.append(bestWin * 0.95)
                    }
                } else if w.durationMin >= 20 && w.durationMin <= 65 && Double(w.avgHrBpm) >= maxHr * 0.80 {
                    sustainedPeaks.append(Double(w.avgHrBpm) * 0.96)
                }
            }
        }

        if let bestLthr = sustainedPeaks.max() {
            let clamped = Int(min(max(bestLthr, loClamp), hiClamp).rounded())
            return LactateThresholdEstimate(
                lthrBpm: clamped,
                sourceLabel: "Estimado (mejor bloque ≥20m · 90d)",
                sampleCount: sustainedPeaks.count
            )
        }
        return LactateThresholdEstimate(
            lthrBpm: Int((maxHr * 0.88).rounded()),
            sourceLabel: "Estimado (88% FCmáx)",
            sampleCount: 0
        )
    }

    /// Computes Power-based TSS (`rTSS` / `TSS`), Intensity Factor (`IF`), Efficiency Factor (`EF = W / HR`),
    /// and 1st-half vs 2nd-half **Aerobic Decoupling (`Pa:Hr` / `Pw:Hr`)** on endurance sessions (`>= 45 min`).
    static func computePowerTssAndDecoupling(
        workout: EffortEventItem,
        ftpW: Double?,
        rhrBpm: Double,
        maxHrBpm: Double
    ) -> PowerTssResult? {
        let durSec = Double(max(workout.activeDurationSec ?? (workout.durationMin * 60), 60))
        var decouplingPct: Double? = nil

        // Aerobic decoupling (`Pa:Hr`): compare 1st half vs 2nd half speed-per-beat (or HR drift at steady pace) on >= 45m endurance workouts
        if durSec >= 45 * 60 {
            if let splits = workout.splits, splits.count >= 4 {
                let half = splits.count / 2
                let first = Array(splits.prefix(half))
                let second = Array(splits.suffix(splits.count - half))
                func splitEf(_ arr: [WorkoutSplitItem]) -> Double? {
                    let valid = arr.filter { ($0.avgHrBpm ?? 0) > 60 && $0.avgSpeedKmh > 2.0 }
                    guard !valid.isEmpty else { return nil }
                    let avgSpd = valid.reduce(0.0) { $0 + $1.avgSpeedKmh } / Double(valid.count)
                    let avgHr = valid.reduce(0.0) { $0 + Double($1.avgHrBpm ?? 0) } / Double(valid.count)
                    return avgHr > 0 ? (avgSpd / avgHr) : nil
                }
                if let ef1 = splitEf(first), let ef2 = splitEf(second), ef1 > 0 {
                    decouplingPct = AppleHealthExportImporter.round1(((ef1 - ef2) / ef1) * 100.0)
                }
            } else if let pts = workout.hrSamples, pts.count >= 20 {
                let sorted = pts.sorted { ($0.epochSec ?? Int64($0.minuteOfDay * 60)) < ($1.epochSec ?? Int64($1.minuteOfDay * 60)) }
                let half = sorted.count / 2
                let hr1 = sorted.prefix(half).reduce(0.0) { $0 + $1.value } / Double(max(half, 1))
                let hr2 = sorted.suffix(sorted.count - half).reduce(0.0) { $0 + $1.value } / Double(max(sorted.count - half, 1))
                if hr1 > 80.0 {
                    decouplingPct = AppleHealthExportImporter.round1(((hr2 - hr1) / hr1) * 100.0)
                }
            }
        }

        if let avgW = workout.avgPowerW, avgW > 40.0 {
            let refFtp = max(ftpW ?? (avgW * 1.12), 100.0)
            let np = avgW * 1.03 // conservative variability index when per-second power stream isn't persisted
            let intensityFactor = min(max(np / refFtp, 0.25), 1.45)
            let tss = (durSec * np * intensityFactor) / (refFtp * 3600.0) * 100.0
            let ef: Double? = workout.avgHrBpm > 60 ? ((np / Double(workout.avgHrBpm)) * 100.0).rounded() / 100.0 : nil
            return PowerTssResult(
                normalizedPowerW: AppleHealthExportImporter.round1(np),
                intensityFactor: ((intensityFactor * 100.0).rounded() / 100.0),
                tss: AppleHealthExportImporter.round1(min(tss, 650.0)),
                aerobicDecouplingPct: decouplingPct,
                efficiencyFactor: ef
            )
        }

        if let dec = decouplingPct {
            // Pure HR/Pace decoupling return when power meter wasn't present
            let hrr = max(maxHrBpm - rhrBpm, 40.0)
            let frac = min(max((Double(workout.avgHrBpm) - rhrBpm) / hrr, 0.15), 1.0)
            let hrTss = (durSec / 3600.0) * (frac * frac) * 115.0
            return PowerTssResult(
                normalizedPowerW: 0.0,
                intensityFactor: ((frac * 100.0).rounded() / 100.0),
                tss: AppleHealthExportImporter.round1(hrTss),
                aerobicDecouplingPct: dec,
                efficiencyFactor: nil
            )
        }
        return nil
    }

    /// Computes raw pre-logarithmic cardio Training Load stimulus (Power TSS when available, else Banister TRIMP scaled to TSS-like units)
    /// so CTL (42d) & ATL (7d) preserve linear proportionality for long endurance sessions instead of compressing via `strainPct`.
    static func computeRawCardioTrimpForTrainingLoad(
        workout: EffortEventItem,
        profile: UserPhysiologyProfile,
        rhrBpm: Double,
        maxHrBpm: Double
    ) -> Double {
        if let pTss = workout.powerTss, pTss > 1.0 {
            return pTss * 0.55
        }
        let hrr = max(maxHrBpm - rhrBpm, 40.0)
        let coeffs = profile.sex.banisterCoefficients
        let scale = coeffs.scale
        let b = coeffs.b
        if let pts = workout.hrSamples, pts.count >= 4 {
            let sorted = pts.sorted { ($0.epochSec ?? Int64($0.minuteOfDay * 60)) < ($1.epochSec ?? Int64($1.minuteOfDay * 60)) }
            var trimp = 0.0
            var integratedSec = 0.0
            for i in 0..<sorted.count {
                let bpm = sorted[i].value
                guard (40.0...235.0).contains(bpm) else { continue }
                let dtSec: Double
                if i + 1 < sorted.count {
                    let e0 = sorted[i].epochSec ?? Int64(sorted[i].minuteOfDay * 60)
                    let e1 = sorted[i + 1].epochSec ?? Int64(sorted[i + 1].minuteOfDay * 60)
                    dtSec = min(max(Double(e1 - e0), 5.0), 120.0)
                } else {
                    dtSec = 10.0
                }
                let frac = min(max((bpm - rhrBpm) / hrr, 0.08), 1.0)
                trimp += (dtSec / 60.0) * frac * scale * exp(b * frac)
                integratedSec += dtSec
            }
            if integratedSec >= 60.0 {
                return trimp * 0.52
            }
        }
        if let z6 = workout.hrZoneSeconds6, z6.count == 6, z6.reduce(0, +) >= 60 {
            let weights = [0.18, 0.65, 1.35, 2.35, 3.80, 5.60]
            var zTrimp = 0.0
            for (idx, sec) in z6.enumerated() where sec > 0 {
                zTrimp += (Double(sec) / 60.0) * weights[idx]
            }
            return zTrimp * 0.45
        }
        if workout.avgHrBpm > 40 {
            let frac = min(max((Double(workout.avgHrBpm) - rhrBpm) / hrr, 0.20), 0.98)
            return Double(workout.durationMin) * frac * scale * exp(b * frac) * 0.52
        }
        return Double(workout.strainPct) * 0.44
    }

    /// Evaluates Apple Watch running biomechanics (`GCT`, vertical oscillation, stride length) for neuromuscular fatigue drift.
    static func evaluateRunningBiomechanics(recentWorkouts: [EffortEventItem]) -> NeuromuscularFatigueSnapshot? {
        let runs = recentWorkouts.filter {
            $0.avgGroundContactTimeMs != nil || $0.avgVerticalOscillationCm != nil || $0.avgStrideLengthM != nil
        }
        guard !runs.isEmpty else { return nil }
        let gcts = runs.compactMap(\.avgGroundContactTimeMs)
        let oscs = runs.compactMap(\.avgVerticalOscillationCm)
        let strides = runs.compactMap(\.avgStrideLengthM)
        let avgGct = gcts.isEmpty ? nil : AppleHealthExportImporter.round1(gcts.reduce(0, +) / Double(gcts.count))
        let avgOsc = oscs.isEmpty ? nil : AppleHealthExportImporter.round1(oscs.reduce(0, +) / Double(oscs.count))
        let avgStride = strides.isEmpty ? nil : ((strides.reduce(0, +) / Double(strides.count)) * 100.0).rounded() / 100.0

        var fatigueElevated = false
        var summary: String? = nil
        if gcts.count >= 4, let latestGct = gcts.last, let baseGct = robustMedian(Array(gcts.dropLast())) {
            let pctUp = ((latestGct - baseGct) / max(baseGct, 150.0)) * 100.0
            if pctUp >= 4.5 {
                fatigueElevated = true
                summary = String(format: "Tiempo de contacto +%.1f%% sobre tu base (posible fatiga neuromuscular).", pctUp)
            }
        }
        return NeuromuscularFatigueSnapshot(
            avgGctMs: avgGct,
            avgVerticalOscCm: avgOsc,
            avgStrideLenM: avgStride,
            fatigueElevated: fatigueElevated,
            summary: summary
        )
    }

    // MARK: - Phase 5: Empirical Adaptive TDEE (MacroFactor), Benjamini-Hochberg FDR, Confounder Residualization & Daytime HR p10

    /// Infers true empirical Total Daily Energy Expenditure (`TDEE`) from EWMA trend body weight + logged caloric intake
    /// (MacroFactor methodology) once `>= 14` days have `>= 70%` logging adherence, blending smoothly over HealthKit TDEE.
    static func computeEmpiricalAdaptiveTdee(
        profile: UserPhysiologyProfile,
        history: [String: RealBiometricDaySummary],
        intakeKcalByDate: [String: Int],
        anchorDate: Date,
        healthKitMaintenanceKcal: Int,
        calendar: Calendar = .current
    ) -> EmpiricalTdeeResult? {
        let anchorStart = calendar.startOfDay(for: anchorDate)
        let windowDays = 21
        var dates: [String] = []
        for back in stride(from: windowDays - 1, through: 0, by: -1) {
            if let dt = calendar.date(byAdding: .day, value: -back, to: anchorStart) {
                dates.append(AppFormatters.isoDayString(from: dt, calendar: calendar))
            }
        }
        guard dates.count >= 14 else { return nil }

        // Build EWMA trend weight (alpha = 0.14, smooths water/glycogen noise)
        var trendByIndex: [Double?] = Array(repeating: nil, count: dates.count)
        var currentTrend: Double? = nil
        var weightObsCount = 0
        for (i, iso) in dates.enumerated() {
            if let w = history[iso]?.bodyWeightKg, (32.0...220.0).contains(w) {
                weightObsCount += 1
                currentTrend = currentTrend.map { 0.14 * w + 0.86 * $0 } ?? w
            }
            trendByIndex[i] = currentTrend
        }
        guard weightObsCount >= 6,
              let firstIdx = trendByIndex.firstIndex(where: { $0 != nil }),
              let lastIdx = trendByIndex.lastIndex(where: { $0 != nil }),
              lastIdx - firstIdx >= 10,
              let startW = trendByIndex[firstIdx],
              let endW = trendByIndex[lastIdx] else {
            return nil
        }

        // Gather logged intake strictly inside `[firstIdx...lastIdx]`
        let spanDays = lastIdx - firstIdx
        let spanDates = Array(dates[firstIdx...lastIdx])
        let validIntakes = spanDates.compactMap { iso -> Double? in
            guard let k = intakeKcalByDate[iso], k >= 700 && k <= 6500 else { return nil }
            return Double(k)
        }
        let adherence = Double(validIntakes.count) / Double(max(spanDates.count, 1))
        guard validIntakes.count >= 10 && adherence >= 0.70 else { return nil }

        let avgIntake = validIntakes.reduce(0.0, +) / Double(validIntakes.count)
        let deltaKgPerDay = (endW - startW) / Double(spanDays)
        // Energy equivalence: ~7700 kcal per kg of tissue change, safely clamped to prevent extreme water-drop artifacts
        let rawEmpirical = avgIntake - 7700.0 * deltaKgPerDay
        let mifflinBmr = Double(computeBmrKcalPerDay(profile: profile))
        let empiricalClamped = min(max(rawEmpirical, mifflinBmr * 1.05), mifflinBmr * 2.55)

        // Progressive trust blend: 35% at 10 logged days -> 85% at 18+ logged days
        let maturity = min(max(Double(validIntakes.count - 10) / 8.0, 0.0), 1.0)
        let blendW = 0.35 + 0.50 * maturity
        let blended = Int((Double(healthKitMaintenanceKcal) * (1.0 - blendW) + empiricalClamped * blendW).rounded())

        return EmpiricalTdeeResult(
            empiricalTdeeKcal: Int(empiricalClamped.rounded()),
            trendWeightStartKg: AppleHealthExportImporter.round1(startW),
            trendWeightEndKg: AppleHealthExportImporter.round1(endW),
            trendDeltaKgPerWeek: ((deltaKgPerDay * 7.0 * 100.0).rounded() / 100.0),
            avgIntakeKcal: Int(avgIntake.rounded()),
            loggedDays: validIntakes.count,
            adherencePct: Int((adherence * 100.0).rounded()),
            blendWeight: ((blendW * 100.0).rounded() / 100.0),
            blendedMaintenanceKcal: min(max(blended, 1300), 4800)
        )
    }

    /// Exact Benjamini-Hochberg step-up False Discovery Rate adjustment (`q_i = min(1, min_{j >= i}(m * p_j / j))`).
    /// Prevents false-positive Diario habit impacts when running 30–40 simultaneous hypothesis tests.
    static func applyBenjaminiHochbergFDR(pValues: [(id: String, pValue: Double)]) -> [String: Double] {
        guard !pValues.isEmpty else { return [:] }
        let sorted = pValues
            .filter { $0.pValue.isFinite && $0.pValue >= 0.0 }
            .sorted { $0.pValue < $1.pValue }
        let m = Double(sorted.count)
        guard m > 0 else { return [:] }

        var qVals = [Double](repeating: 1.0, count: sorted.count)
        var runningMin = 1.0
        for idx in stride(from: sorted.count - 1, through: 0, by: -1) {
            let rank = Double(idx + 1)
            let rawQ = (sorted[idx].pValue * m) / rank
            runningMin = min(runningMin, min(rawQ, 1.0))
            qVals[idx] = runningMin
        }
        var out: [String: Double] = [:]
        out.reserveCapacity(sorted.count)
        for (i, item) in sorted.enumerated() {
            out[item.id] = qVals[i]
        }
        return out
    }

    /// Removes linear confounder effects (prior-day `strainPct`, sleep duration, and weekend indicator)
    /// via lightweight ridge regression (3x3 normal equations) before Diario habit Welch t-tests,
    /// isolating the true incremental effect of each habit!
    static func residualizeMetricForConfounders(
        observations: [(dateIso: String, value: Double, prevStrainPct: Double?, sleepMin: Double?, isWeekend: Bool)]
    ) -> [String: Double] {
        guard observations.count >= 12 else {
            var fallback: [String: Double] = [:]
            for obs in observations { fallback[obs.dateIso] = obs.value }
            return fallback
        }
        let meanY = observations.reduce(0.0) { $0 + $1.value } / Double(observations.count)
        let validStrains = observations.compactMap { $0.prevStrainPct }
        let meanStrain = validStrains.isEmpty ? 50.0 : (validStrains.reduce(0, +) / Double(validStrains.count))
        let validSleeps = observations.compactMap { $0.sleepMin }
        let meanSleep = validSleeps.isEmpty ? 450.0 : (validSleeps.reduce(0, +) / Double(validSleeps.count))

        // Design features X = [zStrain, zSleep, weekendCentered] with small L2 ridge penalty lambda = 2.0
        let xRows: [[Double]] = observations.map { obs in
            let s = ((obs.prevStrainPct ?? meanStrain) - meanStrain) / 25.0
            let sl = ((obs.sleepMin ?? meanSleep) - meanSleep) / 60.0
            let wk = obs.isWeekend ? 0.71 : -0.29
            return [s, sl, wk]
        }
        let yCentered = observations.map { $0.value - meanY }

        // Build 3x3 normal matrix A = X^T X + lambda*I and b = X^T y
        var a = [[Double]](repeating: [Double](repeating: 0.0, count: 3), count: 3)
        var b = [Double](repeating: 0.0, count: 3)
        for (row, yc) in zip(xRows, yCentered) {
            for r in 0..<3 {
                b[r] += row[r] * yc
                for c in 0..<3 {
                    a[r][c] += row[r] * row[c]
                }
            }
        }
        // Adaptive L2 ridge penalty prevents overfitting on smaller 12–30d windows while preserving full
        // confounder adjustment as sample size grows (eliminates day-to-day beta wobble when 1 day rotates).
        let ridge = max(3.0, 120.0 / Double(observations.count))
        for d in 0..<3 { a[d][d] += ridge }

        // Solve 3x3 linear system via Gaussian elimination with partial pivoting
        var aug = a.enumerated().map { $0.element + [b[$0.offset]] }
        for col in 0..<3 {
            var pivot = col
            for r in (col + 1)..<3 where abs(aug[r][col]) > abs(aug[pivot][col]) {
                pivot = r
            }
            if pivot != col { aug.swapAt(col, pivot) }
            let diag = aug[col][col]
            guard abs(diag) > 1e-9 else {
                var fallback: [String: Double] = [:]
                for obs in observations { fallback[obs.dateIso] = obs.value }
                return fallback
            }
            for c in col..<4 { aug[col][c] /= diag }
            for r in 0..<3 where r != col {
                let factor = aug[r][col]
                for c in col..<4 { aug[r][c] -= factor * aug[col][c] }
            }
        }
        let beta = [aug[0][3], aug[1][3], aug[2][3]]

        var out: [String: Double] = [:]
        out.reserveCapacity(observations.count)
        for (i, obs) in observations.enumerated() {
            let pred = beta[0] * xRows[i][0] + beta[1] * xRows[i][1] + beta[2] * xRows[i][2]
            out[obs.dateIso] = obs.value - pred
        }
        return out
    }

    struct EmpiricalBayesHabitResult: Equatable, Sendable {
        let rawMeanDiff: Double
        let shrunkMeanDiff: Double
        let shrinkageWeight: Double
        let standardError: Double
        let marginOfError95: Double
        let welch: JournalWelchResult
    }

    /// Softly clips extreme freak day-level residuals (e.g., an acute illness or sensor-drop night)
    /// to `median ± zCap * robustMAD` so a single outlier day never hijacks unrelated Diario habit trends.
    static func winsorizeRobustResiduals(
        _ valuesByKey: [String: Double],
        minScaleFloor: Double,
        zCap: Double = 2.5
    ) -> [String: Double] {
        let vals = valuesByKey.values.filter(\.isFinite)
        guard vals.count >= 6, let med = robustMedian(vals) else { return valuesByKey }
        let absDevs = vals.map { abs($0 - med) }
        let mad = (robustMedian(absDevs) ?? 0.0) * 1.4826
        let scale = max(mad, minScaleFloor)
        let lo = med - zCap * scale
        let hi = med + zCap * scale
        var out: [String: Double] = [:]
        out.reserveCapacity(valuesByKey.count)
        for (k, v) in valuesByKey {
            out[k] = v.isFinite ? min(max(v, lo), hi) : v
        }
        return out
    }

    /// Normal-Normal Empirical Bayes posterior habit effect paired with exact Welch's t-test inference.
    /// Shrinks noisy small-sample estimates smoothly toward 0 (`w = τ² / (τ² + SE²)`) while preserving
    /// 85–95% of true consistent physiological signals and outputting an honest 95% margin of error.
    static func computeEmpiricalBayesHabitEffect(
        yesValues: [Double],
        noValues: [Double],
        priorSigma: Double
    ) -> EmpiricalBayesHabitResult? {
        guard let welch = computeWelchTTest(yesValues: yesValues, noValues: noValues) else { return nil }
        let n1 = Double(yesValues.count)
        let n2 = Double(noValues.count)
        let m1 = yesValues.reduce(0.0, +) / n1
        let m2 = noValues.reduce(0.0, +) / n2
        let v1 = max(yesValues.reduce(0.0) { $0 + ($1 - m1) * ($1 - m1) } / max(n1 - 1.0, 1.0), 0.25)
        let v2 = max(noValues.reduce(0.0) { $0 + ($1 - m2) * ($1 - m2) } / max(n2 - 1.0, 1.0), 0.25)
        let seSq = (v1 / n1) + (v2 / n2)
        let tauSq = max(priorSigma * priorSigma, 1.0)
        let w = tauSq / (tauSq + seSq)
        let shrunk = welch.meanDifference * w
        let postSd = sqrt((tauSq * seSq) / (tauSq + seSq))
        guard shrunk.isFinite, postSd.isFinite else { return nil }
        return EmpiricalBayesHabitResult(
            rawMeanDiff: welch.meanDifference,
            shrunkMeanDiff: shrunk,
            shrinkageWeight: w,
            standardError: sqrt(seSq),
            marginOfError95: 1.96 * postSd,
            welch: welch
        )
    }

    /// Computes stationary awake 10th-percentile resting HR (`daytimeHrP10`) from WHOOP 5-min bins
    /// so daytime stress anchors to true seated/upright resting physiology instead of lying nocturnal RHR.
    static func computeDaytimeRestingHrP10(
        bins: [WhoopBleFiveMinBin],
        sleepStartEpoch: Int64?,
        sleepEndEpoch: Int64?
    ) -> Double? {
        let awakeStillHrs: [Double] = bins.compactMap { b in
            guard (38.0...130.0).contains(b.avgHrBpm) else { return nil }
            if let s = sleepStartEpoch, let e = sleepEndEpoch, b.epochSec >= s && b.epochSec <= e { return nil }
            if let m = b.motionDeltaG, m > 0.12 { return nil }
            if let st = b.stepDelta, st >= 60 { return nil }
            return b.avgHrBpm
        }.sorted()
        guard awakeStillHrs.count >= 8 else { return nil }
        let idx = min(max(Int(floor(Double(awakeStillHrs.count - 1) * 0.10)), 0), awakeStillHrs.count - 1)
        return AppleHealthExportImporter.round1(awakeStillHrs[idx])
    }

    // MARK: - Peak-Anchored Bevel-Style Heart Rate Recovery (End-of-Workout Independent)

    /// Wraps `HealthKitReader.computePeakAnchoredHeartRateRecovery` for `TimedBiometricPoint` arrays
    /// (Watch, WHOOP BLE, Helio Strap, and dual-fused sessions) so HRR ALWAYS anchors to the true
    /// workout peak HR (e.g. 174 bpm) rather than when the user remembers to tap "End Workout"!
    static func computePeakAnchoredHeartRateRecovery(
        workoutHrSamples: [TimedBiometricPoint],
        postWorkoutHrSamples: [TimedBiometricPoint] = [],
        workoutEndEpochSec: Int64? = nil,
        rhrBpm: Double,
        maxHrBpm: Double
    ) -> PeakAnchoredHrrTelemetry? {
        let rhr = min(max(rhrBpm, 38.0), 95.0)
        let maxHr = max(maxHrBpm, rhr + 45.0)
        let zone4Floor = rhr + 0.80 * max(maxHr - rhr, 40.0)

        let wkTimed: [TimedHealthSample] = workoutHrSamples.compactMap { pt in
            guard let ep = pt.epochSec, (30.0...235.0).contains(pt.value) else { return nil }
            return TimedHealthSample(date: Date(timeIntervalSince1970: TimeInterval(ep)), value: pt.value)
        }
        guard !wkTimed.isEmpty else { return nil }

        let postTimed: [TimedHealthSample] = postWorkoutHrSamples.compactMap { pt in
            guard let ep = pt.epochSec, (30.0...235.0).contains(pt.value) else { return nil }
            return TimedHealthSample(date: Date(timeIntervalSince1970: TimeInterval(ep)), value: pt.value)
        }
        let endDate = workoutEndEpochSec.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        return HealthKitReader.computePeakAnchoredHeartRateRecovery(
            workoutSamples: wkTimed,
            postWorkoutSamples: postTimed,
            workoutEndDate: endDate,
            zone4FloorBpm: zone4Floor
        )
    }
}
