import Foundation

// MARK: - 1. Nocturnal HR Curve Morphology & Truly Restorative Sleep

enum NocturnalDipClass: String, Codable, Equatable, Sendable {
    case optimalDipper
    case deepDipper
    case mildDipper
    case nonDipper

    var title: String {
        switch self {
        case .optimalDipper: return "Dip óptimo (10–20%)"
        case .deepDipper: return "Dip profundo (>22%)"
        case .mildDipper: return "Dip leve (6–10%)"
        case .nonDipper: return "Non-dipper (<6%)"
        }
    }

    var shortBadge: String {
        switch self {
        case .optimalDipper: return "Dipper óptimo"
        case .deepDipper: return "Dip profundo"
        case .mildDipper: return "Dip leve"
        case .nonDipper: return "Non-dipper"
        }
    }

    var accentHex: UInt64 {
        switch self {
        case .optimalDipper: return 0x3BD671
        case .deepDipper: return 0x56A8FF
        case .mildDipper: return 0xF5A623
        case .nonDipper: return 0xEF5A6F
        }
    }
}

enum NocturnalHrCurvePattern: String, Codable, Equatable, Sendable {
    case hammock
    case steadyLow
    case downwardSlope
    case earlyRebound
    case flatElevated

    var title: String {
        switch self {
        case .hammock: return "Hamaca óptima"
        case .steadyLow: return "Estable y baja"
        case .downwardSlope: return "Pendiente tardía"
        case .earlyRebound: return "Rebote temprano"
        case .flatElevated: return "Curva plana alta"
        }
    }

    var shortHint: String {
        switch self {
        case .hammock:
            return "Tu FC bajó pronto, tocó suelo en mitad de la noche y subió suave antes de despertar."
        case .steadyLow:
            return "Pulso nocturno bajo y constante desde el inicio hasta el despertar."
        case .downwardSlope:
            return "El mínimo de FC llegó tarde en la noche: digestión tardía, entreno nocturno, cafeína o estrés residual."
        case .earlyRebound:
            return "El pulso tocó mínimo pronto pero repuntó en la segunda mitad: posible cortisol temprano o fragmentación."
        case .flatElevated:
            return "Descenso cardíaco muy limitado durante la noche: señal de carga simpática sostenida."
        }
    }

    var icon: String {
        switch self {
        case .hammock: return "checkmark.seal.fill"
        case .steadyLow: return "waveform.path.ecg"
        case .downwardSlope: return "arrow.down.right"
        case .earlyRebound: return "arrow.up.right"
        case .flatElevated: return "exclamationmark.triangle.fill"
        }
    }

    var accentHex: UInt64 {
        switch self {
        case .hammock: return 0x3BD671
        case .steadyLow: return 0x56A8FF
        case .downwardSlope: return 0xF5A623
        case .earlyRebound: return 0xF97316
        case .flatElevated: return 0xEF5A6F
        }
    }
}

struct NocturnalHrCurvePoint: Identifiable, Equatable, Sendable {
    let id: Int
    let elapsedMinutes: Double
    let minuteOfDay: Int
    let hrBpm: Double
    let isRestorative: Bool
    let isSilentArousal: Bool
}

struct NocturnalHrMorphologyReport: Equatable, Sendable {
    let points: [NocturnalHrCurvePoint]
    let totalDurationMinutes: Int
    let totalAsleepMinutes: Int
    let restorativeMinutes: Int
    let restorativePct: Int
    let delayedRecoveryMinutes: Int
    let restorativeThresholdBpm: Double

    let startHrBpm: Double
    let nadirHrBpm: Double
    let endHrBpm: Double
    let sleepingMeanHrBpm: Double
    let daytimeReferenceHrBpm: Double?
    let dipPct: Double?
    let dipClass: NocturnalDipClass?

    let nadirMinuteOfDay: Int
    let nadirTimeLabel: String
    let minutesToNadir: Int
    let nadirFractionOfNight: Double
    let preWakeRiseBpm: Double

    let pattern: NocturnalHrCurvePattern
    let silentArousalsCount: Int
    let hasHighDensitySampling: Bool
    let sourceLabel: String

    var restorativeFormatted: String {
        let h = restorativeMinutes / 60
        let m = restorativeMinutes % 60
        return "\(h) h \(String(format: "%02d", m)) min"
    }

    var minutesToNadirFormatted: String {
        let h = minutesToNadir / 60
        let m = minutesToNadir % 60
        return h > 0 ? "\(h)h \(String(format: "%02d", m))m" : "\(m) min"
    }
}

// MARK: - 2. Mental (Non-Metabolic) vs. Physical Stress Separation

enum StressChannelKind: String, Codable, Equatable, Sendable {
    case sleep
    case calm
    case physical
    case mental

    var label: String {
        switch self {
        case .sleep: return "Sueño"
        case .calm: return "Calma"
        case .physical: return "Físico"
        case .mental: return "Mental"
        }
    }
}

struct MentalPhysicalStressBin: Identifiable, Equatable, Sendable {
    var id: Int { minuteOfDay }
    let minuteOfDay: Int
    let channel: StressChannelKind
    let intensity: Double // 0...100
    let hrBpm: Double
    let excessHrBpm: Double
    let steps: Int
    let activeKcal: Double
}

struct NonMetabolicStressPeak: Identifiable, Equatable, Sendable {
    let id: String
    let startMinute: Int
    let endMinute: Int
    let durationMinutes: Int
    let avgHrBpm: Double
    let excessHrBpm: Double
    let peakIntensity: Int
    let stepsInWindow: Int
    let contextHint: String?

    var timeRangeLabel: String {
        "\(AutonomicDeepInsightsEngine.formatMinute(startMinute))–\(AutonomicDeepInsightsEngine.formatMinute(endMinute))"
    }
}

struct MentalPhysicalStressReport: Equatable, Sendable {
    let bins: [MentalPhysicalStressBin]
    let peaks: [NonMetabolicStressPeak]

    let quietBaselineHrBpm: Double
    let mentalStressMinutes: Int
    let physicalLoadMinutes: Int
    let calmAwakeMinutes: Int
    let trackedAwakeMinutes: Int

    /// 0...100 autonomic non-metabolic load index (mental/cognitive/digestive/sympathetic while still)
    let mentalStressScore: Int
    /// 0...100 movement & exercise physiological load index
    let physicalLoadScore: Int

    /// Share of active stress time (`mental + physical`) belonging to each channel (0...100)
    let mentalSharePct: Int
    let physicalSharePct: Int

    let dominantLabel: String
    let lastSampleTimeLabel: String?
    let hasMotionSeparation: Bool
    let sourceLabel: String

    var hasData: Bool { trackedAwakeMinutes >= 15 && !bins.isEmpty }
    var activeStressMinutes: Int { mentalStressMinutes + physicalLoadMinutes }

    static func formatCompactDuration(_ minutes: Int) -> String {
        guard minutes > 0 else { return "0m" }
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 {
            return m > 0 ? "\(h)h \(String(format: "%02d", m))m" : "\(h)h"
        }
        return "\(m)m"
    }
}

// MARK: - 3. HRV Stability (lnRMSSD CV%), False-Green Parasympathetic Saturation & Peak Window

enum HrvStabilityBand: String, Codable, Equatable, Sendable {
    case rockSolid
    case normal
    case elevatedVariance
    case unstable

    var title: String {
        switch self {
        case .rockSolid: return "Muy estable"
        case .normal: return "Estable"
        case .elevatedVariance: return "Oscilante"
        case .unstable: return "Inestable"
        }
    }

    var subtitle: String {
        switch self {
        case .rockSolid: return "Adaptación sólida y sistema nervioso sereno"
        case .normal: return "Variabilidad diaria dentro de tu ritmo habitual"
        case .elevatedVariance: return "Tu organismo está peleando por absorber la carga"
        case .unstable: return "Oscilación alta: señal temprana de fatiga o estrés"
        }
    }

    var accentHex: UInt64 {
        switch self {
        case .rockSolid: return 0x3BD671
        case .normal: return 0x56A8FF
        case .elevatedVariance: return 0xF5A623
        case .unstable: return 0xEF5A6F
        }
    }
}

enum HrvReadinessState: String, Codable, Equatable, Sendable {
    case peakWindow
    case adapted
    case watchVariance
    case possibleFalseGreenSaturation
    case suppressed
    case insufficientData

    var title: String {
        switch self {
        case .peakWindow: return "Ventana de Pico"
        case .adapted: return "Adaptado"
        case .watchVariance: return "Asimilando carga"
        case .possibleFalseGreenSaturation: return "Posible falso verde"
        case .suppressed: return "SNC fatigado"
        case .insufficientData: return "Calibrando estabilidad"
        }
    }

    var accentHex: UInt64 {
        switch self {
        case .peakWindow: return 0x3BD671
        case .adapted: return 0x56A8FF
        case .watchVariance: return 0xF5A623
        case .possibleFalseGreenSaturation: return 0xF97316
        case .suppressed: return 0xEF5A6F
        case .insufficientData: return 0x8E95A8
        }
    }
}

struct HrvDailyStabilityPoint: Identifiable, Equatable, Sendable {
    var id: String { dateIso }
    let dateIso: String
    let dayShortLabel: String
    let hrvMs: Double
    let lnHrv: Double
}

struct HrvStabilityAndPeakReport: Equatable, Sendable {
    let validDays7d: Int
    let validDays30d: Int
    let hasEnoughDataForCv: Bool

    let lnMean7d: Double?
    let lnSd7d: Double?
    /// Standard sports-science `ln(HRV) CV% = (SD / Mean) * 100` (Plews / Buchheit).
    let lnHrvCvPct7d: Double?
    /// Intuitive raw ms CV% over the same 7-day rolling window.
    let rawHrvCvPct7d: Double?
    let rawMean7dMs: Double?
    let rawMean30dMs: Double?
    let todayHrvMs: Double?
    let todayLnZScore: Double?
    let rhrDeltaVs30dBpm: Double?

    let stabilityBand: HrvStabilityBand?
    let readinessState: HrvReadinessState
    let isPossibleParasympatheticSaturation: Bool
    let isPeakSupercompensationWindow: Bool

    let headline: String
    let detailMessage: String
    let triggers: [String]
    let points7d: [HrvDailyStabilityPoint]
}

// MARK: - Core Pure Computation Engine (100% Real Sensor Telemetry, Zero Fabrication)

enum AutonomicDeepInsightsEngine {

    nonisolated static func formatMinute(_ minute: Int) -> String {
        let clamped = ((minute % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    // MARK: 1. Nocturnal HR Curve Morphology + Truly Restorative Sleep

    nonisolated static func computeNocturnalHrMorphology(
        daySummary: RealBiometricDaySummary?,
        whoopNightBins: [WhoopBleFiveMinBin],
        daytimeReferenceHrBpm: Double?,
        personalRhrBaselineBpm: Double?,
        personalHrvBaselineMs: Double?
    ) -> NocturnalHrMorphologyReport? {
        guard let d = daySummary, d.hasRecordedSleep else { return nil }
        let sess = d.sleepSession

        // Build chronological nocturnal HR samples strictly from real sensor recordings
        struct RawSample {
            let elapsedMin: Double
            let minuteOfDay: Int
            let epochSec: Int64?
            let hrBpm: Double
        }

        var rawSamples: [RawSample] = []
        let sleepStartEpoch = sess?.startEpochSec
        let sleepEndEpoch = sess?.endEpochSec

        if let sessHr = sess?.sleepHrSamples, sessHr.count >= 6 {
            let sorted: [TimedBiometricPoint]
            if sessHr.allSatisfy({ $0.epochSec != nil }) {
                sorted = sessHr.sorted { ($0.epochSec ?? 0) < ($1.epochSec ?? 0) }
            } else {
                // Unwrap overnight minuteOfDay around noon (12:00 = 720) so 23:00 precedes 01:00
                sorted = sessHr.sorted { unwrapNocturnalMinute($0.minuteOfDay) < unwrapNocturnalMinute($1.minuteOfDay) }
            }
            let firstEpoch = sleepStartEpoch ?? sorted.first?.epochSec
            let firstUnwrapped = unwrapNocturnalMinute(sorted.first?.minuteOfDay ?? 0)
            for p in sorted where (28.0...165.0).contains(p.value) {
                let elapsed: Double
                if let fe = firstEpoch, let pe = p.epochSec {
                    elapsed = max(0, Double(pe - fe) / 60.0)
                } else {
                    elapsed = max(0, Double(unwrapNocturnalMinute(p.minuteOfDay) - firstUnwrapped))
                }
                rawSamples.append(RawSample(elapsedMin: elapsed, minuteOfDay: p.minuteOfDay, epochSec: p.epochSec, hrBpm: p.value))
            }
        } else if whoopNightBins.count >= 6 {
            let sortedBins = whoopNightBins
                .filter { (28.0...165.0).contains($0.avgHrBpm) && $0.hrSampleCount > 0 }
                .sorted { $0.epochSec < $1.epochSec }
            if let firstEp = sleepStartEpoch ?? sortedBins.first?.epochSec {
                for b in sortedBins {
                    rawSamples.append(RawSample(
                        elapsedMin: max(0, Double(b.epochSec - firstEp) / 60.0),
                        minuteOfDay: b.minuteOfDay,
                        epochSec: b.epochSec,
                        hrBpm: b.avgHrBpm
                    ))
                }
            }
        }

        guard rawSamples.count >= 6 else { return nil }
        let spanMin = (rawSamples.last?.elapsedMin ?? 0) - (rawSamples.first?.elapsedMin ?? 0)
        guard spanMin >= 90 else { return nil }

        let totalDurMin = max(
            Int(spanMin.rounded()),
            (sleepStartEpoch != nil && sleepEndEpoch != nil) ? Int((sleepEndEpoch! - sleepStartEpoch!) / 60) : 0,
            d.asleepMinutes ?? 0
        )
        let totalAsleepMin = max(d.asleepMinutes ?? totalDurMin, 60)

        // Index WHOOP night bins by minuteOfDay and epochSec for motion/RMSSD/maxHr micro-arousal checks
        var whoopByEpoch: [Int64: WhoopBleFiveMinBin] = [:]
        var whoopByMod: [Int: WhoopBleFiveMinBin] = [:]
        for b in whoopNightBins {
            whoopByEpoch[b.epochSec] = b
            whoopByMod[b.minuteOfDay] = b
        }

        // Index overnight HRV samples for parasympathetic gating
        let overnightHrvPoints = (sess?.sleepHrvSamples ?? []).filter { (8.0...260.0).contains($0.value) }
        let overnightHrvMedian = WhoopPhysiologyEngine.robustMedian(overnightHrvPoints.map(\.value))
        let hrvFloorMs: Double? = {
            if let base = personalHrvBaselineMs, base >= 15 { return base * 0.72 }
            if let med = overnightHrvMedian, med >= 15 { return med * 0.75 }
            return nil
        }()

        // Awake stage spans (already marked awake in hypnogram)
        let awakeSpans: [ClosedRange<Int64>] = (sess?.stages ?? [])
            .filter { $0.stage == .awake && $0.endEpochSec > $0.startEpochSec }
            .map { $0.startEpochSec...$0.endEpochSec }

        let allHrs = rawSamples.map(\.hrBpm)
        let sleepingMeanHr = allHrs.reduce(0, +) / Double(allHrs.count)
        let sleepingMedianHr = WhoopPhysiologyEngine.robustMedian(allHrs) ?? sleepingMeanHr

        // Robust 3-point smoothed HR to locate true physiological Nadir (resistant to 1-sample optical glitch)
        var smoothedHr: [Double] = Array(repeating: 0, count: rawSamples.count)
        for i in rawSamples.indices {
            let lo = max(0, i - 1)
            let hi = min(rawSamples.count - 1, i + 1)
            let slice = rawSamples[lo...hi].map(\.hrBpm)
            smoothedHr[i] = WhoopPhysiologyEngine.robustMedian(slice) ?? rawSamples[i].hrBpm
        }

        // Find nadir index (exclude first 10 min and last 10 min when night >= 3h so edge noise doesn't win)
        var bestIdx = 0
        var bestVal = Double.greatestFiniteMagnitude
        for i in rawSamples.indices {
            let e = rawSamples[i].elapsedMin
            if spanMin >= 180 && (e < 10 || e > spanMin - 10) { continue }
            if smoothedHr[i] < bestVal {
                bestVal = smoothedHr[i]
                bestIdx = i
            }
        }
        if !bestVal.isFinite || bestVal == Double.greatestFiniteMagnitude {
            for i in rawSamples.indices where smoothedHr[i] < bestVal {
                bestVal = smoothedHr[i]
                bestIdx = i
            }
        }
        let nadirSample = rawSamples[bestIdx]
        let nadirHr = bestVal.isFinite ? bestVal : sleepingMedianHr
        let minutesToNadir = max(0, Int(nadirSample.elapsedMin.rounded()))
        let nadirFrac = min(max(nadirSample.elapsedMin / max(spanMin, 1.0), 0.0), 1.0)

        // Segment medians: start (first 18%), end (last 18%), pre-wake (last 45 min)
        let startCutoff = spanMin * 0.18
        let endCutoff = spanMin * 0.82
        let preWakeCutoff = max(spanMin - 45.0, spanMin * 0.75)

        let startSlice = rawSamples.filter { $0.elapsedMin <= startCutoff }.map(\.hrBpm)
        let endSlice = rawSamples.filter { $0.elapsedMin >= endCutoff }.map(\.hrBpm)
        let preWakeSlice = rawSamples.filter { $0.elapsedMin >= preWakeCutoff }.map(\.hrBpm)

        let startHr = WhoopPhysiologyEngine.robustMedian(startSlice) ?? rawSamples.first!.hrBpm
        let endHr = WhoopPhysiologyEngine.robustMedian(endSlice) ?? rawSamples.last!.hrBpm
        let preWakeHr = WhoopPhysiologyEngine.robustMedian(preWakeSlice) ?? endHr
        let preWakeRise = preWakeHr - nadirHr

        // Nocturnal Dip %
        let dipPct: Double? = {
            if let existing = sess?.hrDipPct, (-10.0...42.0).contains(existing) {
                return existing
            }
            if let dayRef = daytimeReferenceHrBpm, dayRef >= 45 {
                let raw = ((dayRef - sleepingMeanHr) / dayRef) * 100.0
                return min(max(raw, -15.0), 42.0)
            }
            return nil
        }()

        let dipClass: NocturnalDipClass? = dipPct.map { pct in
            if pct > 22.0 { return .deepDipper }
            if pct >= 10.0 { return .optimalDipper }
            if pct >= 6.0 { return .mildDipper }
            return .nonDipper
        }

        // Curve morphology classification
        let dropFromStart = startHr - nadirHr
        let riseToEnd = endHr - nadirHr
        let rhrBase = personalRhrBaselineBpm ?? sleepingMedianHr
        let pattern: NocturnalHrCurvePattern = {
            if nadirFrac > 0.62 && dropFromStart >= 3.5 {
                return .downwardSlope
            }
            if nadirFrac < 0.28 && riseToEnd >= 4.5 {
                return .earlyRebound
            }
            if (0.24...0.64).contains(nadirFrac) && dropFromStart >= 2.5 && riseToEnd >= 1.2 {
                return .hammock
            }
            if let dip = dipPct, dip < 7.0 && dropFromStart < 3.0 {
                return .flatElevated
            }
            if sleepingMeanHr >= rhrBase + 3.5 && dropFromStart < 3.0 {
                return .flatElevated
            }
            return .steadyLow
        }()

        // Restorative threshold & silent autonomic micro-arousal detection
        let restorativeThreshold = min(rhrBase + 4.5, sleepingMedianHr + 3.5)
        var silentArousalsCount = 0
        var lastArousalElapsed = -999.0
        var restorativeWeightedMin = 0.0
        var totalWeightedAsleepMin = 0.0
        var firstRestorativeElapsed: Double? = nil
        var curvePoints: [NocturnalHrCurvePoint] = []
        curvePoints.reserveCapacity(rawSamples.count)

        let avgStepMin = spanMin / Double(max(rawSamples.count - 1, 1))
        let hasHighDensity = rawSamples.count >= 24 && avgStepMin <= 12.0

        var winLo = 0
        var winHi = 0
        var localBuf: [Double] = []
        localBuf.reserveCapacity(32)

        for i in rawSamples.indices {
            let s = rawSamples[i]
            // O(N) two-pointer sliding window within ±25 min on chronologically sorted `rawSamples`
            let minElapsed = s.elapsedMin - 25.0
            let maxElapsed = s.elapsedMin + 25.0
            while winLo < rawSamples.count && rawSamples[winLo].elapsedMin < minElapsed {
                winLo += 1
            }
            if winHi < winLo { winHi = winLo }
            while winHi < rawSamples.count && rawSamples[winHi].elapsedMin <= maxElapsed {
                winHi += 1
            }
            localBuf.removeAll(keepingCapacity: true)
            for j in winLo..<winHi {
                localBuf.append(rawSamples[j].hrBpm)
            }
            let localMed = WhoopPhysiologyEngine.robustMedian(localBuf) ?? sleepingMedianHr

            // Check if already marked awake in hypnogram
            let isMarkedAwake: Bool = {
                guard let ep = s.epochSec else { return false }
                return awakeSpans.contains { $0.contains(ep) }
            }()

            // Check matching WHOOP bin for motion & beat spike
            let matchedWhoop: WhoopBleFiveMinBin? = {
                if let ep = s.epochSec, let exact = whoopByEpoch[ep] { return exact }
                let roundedMod = ((s.minuteOfDay / 5) * 5) % 1440
                return whoopByMod[roundedMod]
            }()

            // Silent arousal detection (strictly while asleep, NOT already in awake stage)
            let hrJump = s.hrBpm - localMed
            let whoopMicroSpike: Bool = {
                guard let wb = matchedWhoop else { return false }
                let intrabinJump = wb.maxHrBpm - wb.avgHrBpm
                let moved = (wb.motionDeltaG ?? 0) >= 0.018
                return intrabinJump >= 14.0 && moved
            }()
            let isSpike = !isMarkedAwake && (hrJump >= 9.5 || (hrJump >= 7.0 && whoopMicroSpike))
            var countedArousal = false
            if isSpike && (s.elapsedMin - lastArousalElapsed) >= 12.0 {
                silentArousalsCount += 1
                lastArousalElapsed = s.elapsedMin
                countedArousal = true
            }

            // Check overlapping overnight HRV if present
            let hrvOk: Bool = {
                guard let floor = hrvFloorMs, !overnightHrvPoints.isEmpty else { return true }
                if let ep = s.epochSec,
                   let nearest = overnightHrvPoints.min(by: { abs(Double(($0.epochSec ?? 0) - ep)) < abs(Double(($1.epochSec ?? 0) - ep)) }),
                   let nEp = nearest.epochSec,
                   abs(nEp - ep) <= 900 {
                    return nearest.value >= floor
                }
                if let wb = matchedWhoop, let rm = wb.rmssdMs, rm > 0 {
                    return rm >= floor
                }
                return true
            }()

            let isRestorative = !isMarkedAwake && !isSpike && s.hrBpm <= restorativeThreshold && hrvOk
            if isRestorative && firstRestorativeElapsed == nil {
                firstRestorativeElapsed = s.elapsedMin
            }

            // Interval duration weight for this sample
            let stepW: Double = {
                let prevGap = i > 0 ? (s.elapsedMin - rawSamples[i - 1].elapsedMin) : avgStepMin
                let nextGap = i + 1 < rawSamples.count ? (rawSamples[i + 1].elapsedMin - s.elapsedMin) : avgStepMin
                return min(max((prevGap + nextGap) * 0.5, 1.0), 30.0)
            }()
            if !isMarkedAwake {
                totalWeightedAsleepMin += stepW
                if isRestorative {
                    restorativeWeightedMin += stepW
                }
            }

            curvePoints.append(NocturnalHrCurvePoint(
                id: i,
                elapsedMinutes: s.elapsedMin,
                minuteOfDay: s.minuteOfDay,
                hrBpm: s.hrBpm,
                isRestorative: isRestorative,
                isSilentArousal: countedArousal || isSpike
            ))
        }

        let restRatio = totalWeightedAsleepMin > 0 ? min(max(restorativeWeightedMin / totalWeightedAsleepMin, 0.0), 1.0) : 0.0
        let restorativeMin = min(totalAsleepMin, Int((Double(totalAsleepMin) * restRatio).rounded()))
        let restorativePct = totalAsleepMin > 0 ? Int((Double(restorativeMin) / Double(totalAsleepMin) * 100.0).rounded()) : 0
        let delayedMin = Int((firstRestorativeElapsed ?? Double(minutesToNadir)).rounded())

        let srcLabel: String = {
            if let s = sess?.sleepHrSourceLabel, !s.isEmpty {
                return s.replacingOccurrences(of: " BLE", with: "")
            }
            if !whoopNightBins.isEmpty { return "WHOOP" }
            return d.sleepSourceLabel ?? "Sensor cardíaco"
        }()

        return NocturnalHrMorphologyReport(
            points: curvePoints,
            totalDurationMinutes: totalDurMin,
            totalAsleepMinutes: totalAsleepMin,
            restorativeMinutes: restorativeMin,
            restorativePct: restorativePct,
            delayedRecoveryMinutes: delayedMin,
            restorativeThresholdBpm: restorativeThreshold,
            startHrBpm: startHr,
            nadirHrBpm: nadirHr,
            endHrBpm: endHr,
            sleepingMeanHrBpm: sleepingMeanHr,
            daytimeReferenceHrBpm: daytimeReferenceHrBpm,
            dipPct: dipPct,
            dipClass: dipClass,
            nadirMinuteOfDay: nadirSample.minuteOfDay,
            nadirTimeLabel: formatMinute(nadirSample.minuteOfDay),
            minutesToNadir: minutesToNadir,
            nadirFractionOfNight: nadirFrac,
            preWakeRiseBpm: preWakeRise,
            pattern: pattern,
            silentArousalsCount: silentArousalsCount,
            hasHighDensitySampling: hasHighDensity,
            sourceLabel: srcLabel
        )
    }

    private nonisolated static func unwrapNocturnalMinute(_ mod: Int) -> Int {
        // Treat times >= 12:00 (720) as evening (0...719), and < 12:00 as after midnight (720...1439)
        return mod >= 720 ? (mod - 720) : (mod + 720)
    }

    // MARK: 2. Mental (Non-Metabolic) vs. Physical Stress Separation

    nonisolated static func computeMentalPhysicalStress(
        daySummary: RealBiometricDaySummary?,
        watchRaw: WatchRawDaySnapshot?,
        whoopCache: WhoopBleDailySensorCache?,
        personalRhrBpm: Double,
        personalHrvMs: Double?,
        sleepWindowMinutes: ClosedRange<Int>?,
        workoutRanges: [ClosedRange<Int>],
        calendarEvents: [CalendarEventDigest] = [],
        calendarPrivacyMode: CalendarPrivacyMode = .categoriesOnly,
        meals: [NutritionMealItem] = [],
        dayStartEpoch: TimeInterval? = nil
    ) -> MentalPhysicalStressReport {
        let rhr = (personalRhrBpm >= 35 && personalRhrBpm <= 100) ? personalRhrBpm : 58.0

        // Index all real 5-min telemetry sources by 5-min bin start (0, 5, 10, ..., 1435)
        let whoopBins = whoopCache?.binsByMinute ?? [:]
        var watchHrByBin: [Int: (hr: Double, isWorkout: Bool)] = [:]
        for pt in (watchRaw?.intradayHr5m ?? []) where (32.0...220.0).contains(pt.value) {
            let key = (pt.minuteOfDay / 5) * 5
            if let existing = watchHrByBin[key] {
                watchHrByBin[key] = ((existing.hr + pt.value) * 0.5, existing.isWorkout || (pt.isWorkout == true))
            } else {
                watchHrByBin[key] = (pt.value, pt.isWorkout == true)
            }
        }
        var stressByBin: [Int: Double] = [:]
        for pt in (daySummary?.stressSamples5m ?? []) {
            let key = (pt.minuteOfDay / 5) * 5
            stressByBin[key] = pt.value
        }
        var daytimeHrvByBin: [Int: Double] = [:]
        for pt in (watchRaw?.daytimeHrvSamples ?? []) where (6.0...250.0).contains(pt.value) {
            let key = (pt.minuteOfDay / 5) * 5
            daytimeHrvByBin[key] = pt.value
        }
        let stepBuckets = watchRaw?.stepBuckets5m ?? [:]
        let kcalBuckets = watchRaw?.activeKcalBuckets5m ?? [:]

        // Check whether we have ANY real motion / steps / kcal / workout signal
        let hasWhoopMotion = whoopBins.values.contains { $0.motionDeltaG != nil || $0.dynAccelG != nil || ($0.stepDelta ?? 0) > 0 }
        let hasWatchMotion = !stepBuckets.isEmpty || !kcalBuckets.isEmpty || !workoutRanges.isEmpty
        let hasMotionSeparation = hasWhoopMotion || hasWatchMotion

        // Helper: is minute inside sleep window (handles overnight wrapping e.g. 1380...420 or clamped)
        func isInSleep(_ mod: Int) -> Bool {
            guard let sw = sleepWindowMinutes else { return false }
            return sw.contains(mod)
        }
        func isInWorkout(_ mod: Int) -> Bool {
            workoutRanges.contains { $0.contains(mod) }
        }

        // Gather all 5-min bins that have a real HR measurement
        let allBinKeys = Set(whoopBins.keys).union(watchHrByBin.keys).sorted()
        guard !allBinKeys.isEmpty else {
            return MentalPhysicalStressReport(
                bins: [],
                peaks: [],
                quietBaselineHrBpm: rhr + 10.0,
                mentalStressMinutes: 0,
                physicalLoadMinutes: 0,
                calmAwakeMinutes: 0,
                trackedAwakeMinutes: 0,
                mentalStressScore: 0,
                physicalLoadScore: 0,
                mentalSharePct: 0,
                physicalSharePct: 0,
                dominantLabel: "Sin datos",
                lastSampleTimeLabel: nil,
                hasMotionSeparation: hasMotionSeparation,
                sourceLabel: "Sin datos"
            )
        }

        struct MergedBin {
            let minuteOfDay: Int
            let hrBpm: Double
            let steps: Int
            let activeKcal: Double
            let motionDeltaG: Double?
            let dynAccelG: Double?
            let rmssdMs: Double?
            let baevskySi: Double?
            let stressVal: Double?
            let isWorkoutFlag: Bool
            let isSleeping: Bool
        }

        var merged: [MergedBin] = []
        merged.reserveCapacity(allBinKeys.count)

        for mod in allBinKeys {
            let wb = whoopBins[mod]
            let wh = watchHrByBin[mod]
            let hr: Double
            if let w = wb, w.hrSampleCount > 0, (32.0...220.0).contains(w.avgHrBpm) {
                hr = w.avgHrBpm
            } else if let wh = wh {
                hr = wh.hr
            } else {
                continue
            }
            let binIdx = mod / 5
            let steps = max(stepBuckets[binIdx] ?? 0, wb?.stepDelta ?? 0)
            let kcal = kcalBuckets[binIdx] ?? 0.0
            let isWk = (wh?.isWorkout == true) || isInWorkout(mod)
            let isSlp = isInSleep(mod)

            merged.append(MergedBin(
                minuteOfDay: mod,
                hrBpm: hr,
                steps: steps,
                activeKcal: kcal,
                motionDeltaG: wb?.motionDeltaG,
                dynAccelG: wb?.dynAccelG,
                rmssdMs: wb?.rmssdMs ?? daytimeHrvByBin[mod],
                baevskySi: wb?.baevskySi,
                stressVal: stressByBin[mod],
                isWorkoutFlag: isWk,
                isSleeping: isSlp
            ))
        }

        // Derive personal quiet waking baseline HR (20th percentile of calm sedentary waking bins)
        let sedentaryWakingHrs: [Double] = merged.compactMap { b in
            guard !b.isSleeping && !b.isWorkoutFlag else { return nil }
            let quietSteps = b.steps < 22
            let quietKcal = b.activeKcal < 9.0
            let quietAccel = (b.motionDeltaG ?? 0.0) < 0.032 && (b.dynAccelG ?? 0.0) < 0.06
            return (quietSteps && quietKcal && quietAccel) ? b.hrBpm : nil
        }.sorted()

        let quietBaselineHr: Double = {
            if sedentaryWakingHrs.count >= 6 {
                let p20 = sedentaryWakingHrs[Int(Double(sedentaryWakingHrs.count - 1) * 0.20)]
                return min(max(p20, rhr + 3.0), rhr + 24.0)
            }
            if let p10 = daySummary?.daytimeHrP10Bpm, (42.0...105.0).contains(p10) {
                return min(max(p10, rhr + 3.0), rhr + 24.0)
            }
            return rhr + 10.0
        }()

        // Classify every 5-min bin into Sleep / Physical / Mental (non-metabolic) / Calm
        var outBins: [MentalPhysicalStressBin] = []
        outBins.reserveCapacity(merged.count)

        var mentalMin = 0
        var physicalMin = 0
        var calmMin = 0
        var trackedAwakeMin = 0
        var mentalIntensityWeighted = 0.0
        var physicalIntensityWeighted = 0.0

        for b in merged {
            if b.isSleeping {
                outBins.append(MentalPhysicalStressBin(
                    minuteOfDay: b.minuteOfDay,
                    channel: .sleep,
                    intensity: 10,
                    hrBpm: b.hrBpm,
                    excessHrBpm: b.hrBpm - quietBaselineHr,
                    steps: b.steps,
                    activeKcal: b.activeKcal
                ))
                continue
            }

            trackedAwakeMin += 5
            let excessHr = b.hrBpm - quietBaselineHr
            let hasStrongMovement = b.isWorkoutFlag
                || b.steps >= 38
                || b.activeKcal >= 11.5
                || (b.motionDeltaG ?? 0.0) >= 0.045
                || (b.dynAccelG ?? 0.0) >= 0.085
            let hasLightMovement = b.steps >= 22 || b.activeKcal >= 8.5 || (b.motionDeltaG ?? 0.0) >= 0.032

            let autonomicActivated: Bool = {
                if excessHr >= 9.0 { return true }
                if excessHr >= 6.0 {
                    if let sv = b.stressVal, sv >= 52 { return true }
                    if let si = b.baevskySi, si >= 220 { return true }
                    if let rm = b.rmssdMs, let baseHrv = personalHrvMs, baseHrv >= 18, rm < baseHrv * 0.62 {
                        return true
                    }
                }
                // High sympathetic strain from Baevsky SI / severely suppressed RMSSD even at moderate HR
                if let si = b.baevskySi, si >= 340, excessHr >= 3.5 { return true }
                return false
            }()

            if hasStrongMovement && (b.isWorkoutFlag || excessHr >= 4.0 || b.steps >= 80 || b.activeKcal >= 16.0) {
                physicalMin += 5
                let rawInt = b.isWorkoutFlag
                    ? min(max(45.0 + excessHr * 1.15, 45.0), 100.0)
                    : min(max(28.0 + excessHr * 1.1 + Double(b.steps) * 0.08 + b.activeKcal * 0.9, 25.0), 96.0)
                physicalIntensityWeighted += rawInt
                outBins.append(MentalPhysicalStressBin(
                    minuteOfDay: b.minuteOfDay,
                    channel: .physical,
                    intensity: rawInt,
                    hrBpm: b.hrBpm,
                    excessHrBpm: excessHr,
                    steps: b.steps,
                    activeKcal: b.activeKcal
                ))
            } else if !hasStrongMovement && !hasLightMovement && autonomicActivated {
                mentalMin += 5
                var rawInt = min(max(32.0 + (excessHr - 5.0) * 2.4, 30.0), 98.0)
                if let sv = b.stressVal, sv > rawInt {
                    rawInt = (rawInt * 0.65) + (sv * 0.35)
                }
                if let si = b.baevskySi, si >= 260 {
                    rawInt = min(100.0, rawInt + 8.0)
                }
                mentalIntensityWeighted += rawInt
                outBins.append(MentalPhysicalStressBin(
                    minuteOfDay: b.minuteOfDay,
                    channel: .mental,
                    intensity: rawInt,
                    hrBpm: b.hrBpm,
                    excessHrBpm: excessHr,
                    steps: b.steps,
                    activeKcal: b.activeKcal
                ))
            } else if hasLightMovement && excessHr >= 10.0 {
                // Walking / light locomotion with notable HR bump -> physical load
                physicalMin += 5
                let rawInt = min(max(26.0 + excessHr * 1.0, 25.0), 85.0)
                physicalIntensityWeighted += rawInt
                outBins.append(MentalPhysicalStressBin(
                    minuteOfDay: b.minuteOfDay,
                    channel: .physical,
                    intensity: rawInt,
                    hrBpm: b.hrBpm,
                    excessHrBpm: excessHr,
                    steps: b.steps,
                    activeKcal: b.activeKcal
                ))
            } else {
                calmMin += 5
                let calmInt = min(max(8.0 + max(0, excessHr) * 1.4, 5.0), 28.0)
                outBins.append(MentalPhysicalStressBin(
                    minuteOfDay: b.minuteOfDay,
                    channel: .calm,
                    intensity: calmInt,
                    hrBpm: b.hrBpm,
                    excessHrBpm: excessHr,
                    steps: b.steps,
                    activeKcal: b.activeKcal
                ))
            }
        }

        // Cluster contiguous quiet non-metabolic `.mental` bins (>= 10 min, allowing 1-bin 5-min bridge)
        let mentalOnlyBins = outBins.filter { $0.channel == .mental }
        var peaks: [NonMetabolicStressPeak] = []
        if !mentalOnlyBins.isEmpty {
            var cluster: [MentalPhysicalStressBin] = [mentalOnlyBins[0]]

            func flushCluster(_ group: [MentalPhysicalStressBin]) {
                guard group.count >= 2 else { return } // >= 10 min real sustained quiet stress
                let startM = group.first!.minuteOfDay
                let endM = min(1439, group.last!.minuteOfDay + 5)
                let dur = max(10, group.count * 5)
                let avgHr = group.map(\.hrBpm).reduce(0, +) / Double(group.count)
                let avgExcess = group.map(\.excessHrBpm).reduce(0, +) / Double(group.count)
                let peakInt = Int((group.map(\.intensity).max() ?? 50.0).rounded())
                let totSteps = group.map(\.steps).reduce(0, +)

                let hint = inferPeakContextHint(
                    startMinute: startM,
                    endMinute: endM,
                    calendarEvents: calendarEvents,
                    calendarPrivacyMode: calendarPrivacyMode,
                    meals: meals,
                    dayStartEpoch: dayStartEpoch
                )

                peaks.append(NonMetabolicStressPeak(
                    id: "mp_peak_\(startM)_\(endM)",
                    startMinute: startM,
                    endMinute: endM,
                    durationMinutes: dur,
                    avgHrBpm: avgHr,
                    excessHrBpm: avgExcess,
                    peakIntensity: peakInt,
                    stepsInWindow: totSteps,
                    contextHint: hint
                ))
            }

            for i in 1..<mentalOnlyBins.count {
                let prev = mentalOnlyBins[i - 1]
                let cur = mentalOnlyBins[i]
                if cur.minuteOfDay - prev.minuteOfDay <= 10 {
                    cluster.append(cur)
                } else {
                    flushCluster(cluster)
                    cluster = [cur]
                }
            }
            flushCluster(cluster)
        }
        // Keep highest-signal peaks first (chronological order for display)
        peaks.sort { $0.startMinute < $1.startMinute }

        // Compute balanced 0...100 scores combining duration fraction + mean intensity
        let awakeDenom = max(Double(trackedAwakeMin), 60.0)
        let mentalFrac = min(Double(mentalMin) / awakeDenom, 1.0)
        let physFrac = min(Double(physicalMin) / awakeDenom, 1.0)
        let mentalMeanInt = mentalMin > 0 ? (mentalIntensityWeighted / Double(mentalMin / 5)) : 0.0
        let physMeanInt = physicalMin > 0 ? (physicalIntensityWeighted / Double(physicalMin / 5)) : 0.0

        let mentalScore = mentalMin == 0 ? 0 : min(100, max(5, Int((mentalFrac * 115.0 + mentalMeanInt * 0.42).rounded())))
        let physicalScore = physicalMin == 0 ? 0 : min(100, max(5, Int((physFrac * 115.0 + physMeanInt * 0.42).rounded())))

        let activeTotal = mentalMin + physicalMin
        let mentalShare: Int
        let physicalShare: Int
        if activeTotal > 0 {
            mentalShare = Int((Double(mentalMin) / Double(activeTotal) * 100.0).rounded())
            physicalShare = max(0, 100 - mentalShare)
        } else {
            mentalShare = 0
            physicalShare = 0
        }

        let dominant: String = {
            guard trackedAwakeMin >= 15 else { return "Sin datos" }
            if activeTotal < 10 { return "Calma" }
            if mentalShare >= 62 { return "Mental" }
            if physicalShare >= 62 { return "Físico" }
            return "Equilibrio"
        }()

        let lastMod = outBins.last?.minuteOfDay
        let hkSrcName: String = {
            if let prim = watchRaw?.primaryWearableSourceLabel, !prim.isEmpty { return prim }
            if let slSrc = daySummary?.sleepSourceLabel, slSrc.uppercased().contains("HELIO") || slSrc.uppercased().contains("AMAZFIT") {
                return "Amazfit Helio Strap"
            }
            return "Apple Watch"
        }()
        let hkShort = hkSrcName.uppercased().contains("HELIO") ? "Helio" : "Watch"
        let src: String = {
            if !whoopBins.isEmpty && !watchHrByBin.isEmpty { return "WHOOP + \(hkShort)" }
            if !whoopBins.isEmpty { return "WHOOP BLE" }
            if !watchHrByBin.isEmpty { return hkSrcName }
            return "Sensor diario"
        }()

        return MentalPhysicalStressReport(
            bins: outBins,
            peaks: peaks,
            quietBaselineHrBpm: quietBaselineHr,
            mentalStressMinutes: mentalMin,
            physicalLoadMinutes: physicalMin,
            calmAwakeMinutes: calmMin,
            trackedAwakeMinutes: trackedAwakeMin,
            mentalStressScore: mentalScore,
            physicalLoadScore: physicalScore,
            mentalSharePct: mentalShare,
            physicalSharePct: physicalShare,
            dominantLabel: dominant,
            lastSampleTimeLabel: lastMod.map(formatMinute),
            hasMotionSeparation: hasMotionSeparation,
            sourceLabel: src
        )
    }

    private nonisolated static func inferPeakContextHint(
        startMinute: Int,
        endMinute: Int,
        calendarEvents: [CalendarEventDigest],
        calendarPrivacyMode: CalendarPrivacyMode,
        meals: [NutritionMealItem],
        dayStartEpoch: TimeInterval?
    ) -> String? {
        // 1. Check overlapping real Calendar events (respecting user's privacy setting!)
        if calendarPrivacyMode != .disabled, let baseEp = dayStartEpoch {
            let peakStartEp = baseEp + Double(startMinute * 60)
            let peakEndEp = baseEp + Double(endMinute * 60)
            for ev in calendarEvents where !ev.isAllDay {
                if ev.startEpoch <= peakEndEp && ev.endEpoch >= peakStartEp {
                    let title = ev.promptTitle(privacyMode: calendarPrivacyMode)
                    if !title.isEmpty {
                        return "Coincide con: \(title)"
                    }
                }
            }
        }

        // 2. Check caffeine intake 15...90 min prior
        for m in meals {
            guard let caff = m.caffeineMg, caff >= 40,
                  let mealMin = WhoopPhysiologyEngine.parseTimeLabelToMinutes(m.timeLabel) else { continue }
            let delta = startMinute - mealMin
            if (15...90).contains(delta) {
                return "\(delta) min tras cafeína (\(Int(caff.rounded())) mg)"
            }
        }

        // 3. Check heavy meal (>= 550 kcal) 15...95 min prior (postprandial autonomic shift)
        for m in meals {
            guard m.kcal >= 550,
                  let mealMin = WhoopPhysiologyEngine.parseTimeLabelToMinutes(m.timeLabel) else { continue }
            let delta = startMinute - mealMin
            if (15...95).contains(delta) {
                return "\(delta) min tras comida (\(m.kcal) kcal)"
            }
        }

        return nil
    }

    // MARK: 3. HRV Stability (lnRMSSD CV%), False-Green Parasympathetic Saturation & Peak Window

    nonisolated static func computeHrvStabilityAndPeak(
        history: [String: RealBiometricDaySummary],
        anchorDate: Date,
        cardioLoad: TrainingLoadAnalysis,
        overtraining: OvertrainingDeloadAssessment?
    ) -> HrvStabilityAndPeakReport {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let esWeekdays2 = ["Do", "Lu", "Ma", "Mi", "Ju", "Vi", "Sá"]

        func isoDaysAgo(_ offset: Int) -> String {
            let dt = cal.date(byAdding: .day, value: -offset, to: anchorDate) ?? anchorDate
            return AppFormatters.isoDayString(from: dt, calendar: cal)
        }

        func isoAndShortDayAgo(_ offset: Int) -> (iso: String, shortLabel: String) {
            let dt = cal.date(byAdding: .day, value: -offset, to: anchorDate) ?? anchorDate
            let wd = cal.component(.weekday, from: dt) // 1 = Sun ... 7 = Sat
            let lbl = esWeekdays2[max(0, min(6, wd - 1))]
            return (AppFormatters.isoDayString(from: dt, calendar: cal), lbl)
        }

        // Gather real HRV values in last 7 days (chronological) and last 30..60 days
        var points7d: [HrvDailyStabilityPoint] = []
        var recent3dStrains: [Int] = []
        var rhr30d: [Double] = []
        var hrv30d: [Double] = []
        var lnHrv30d: [Double] = []

        for offset in stride(from: 6, through: 0, by: -1) {
            let (iso, shortLbl) = isoAndShortDayAgo(offset)
            guard let s = history[iso] else { continue }
            if let h = s.hrvMs, (8.0...280.0).contains(h) {
                points7d.append(HrvDailyStabilityPoint(dateIso: iso, dayShortLabel: shortLbl, hrvMs: h, lnHrv: log(h)))
            }
            if offset <= 2, let st = s.strainPct, st > 0 {
                recent3dStrains.append(st)
            }
        }

        for offset in 0..<45 {
            let iso = isoDaysAgo(offset)
            guard let s = history[iso] else { continue }
            if let h = s.hrvMs, (8.0...280.0).contains(h) {
                hrv30d.append(h)
                lnHrv30d.append(log(h))
            }
            if let r = s.restingHrBpm, (30.0...115.0).contains(r) {
                rhr30d.append(r)
            }
        }

        let todayIso = isoDaysAgo(0)
        let todaySummary = history[todayIso]
        let todayHrv = todaySummary?.hrvMs.flatMap { (8.0...280.0).contains($0) ? $0 : nil }
        let todayRhr = todaySummary?.restingHrBpm.flatMap { (30.0...115.0).contains($0) ? $0 : nil }
        let sleepDebtMin = todaySummary?.sleepDebtMinutes ?? 0

        let rhrMean30d: Double? = rhr30d.count >= 5 ? (rhr30d.reduce(0, +) / Double(rhr30d.count)) : nil
        let rhrDeltaVs30d: Double? = (todayRhr != nil && rhrMean30d != nil) ? (todayRhr! - rhrMean30d!) : nil
        let rawMean30d: Double? = hrv30d.count >= 5 ? (hrv30d.reduce(0, +) / Double(hrv30d.count)) : nil

        let lnMean30d: Double? = lnHrv30d.count >= 5 ? (lnHrv30d.reduce(0, +) / Double(lnHrv30d.count)) : nil
        let lnSd30d: Double? = {
            guard lnHrv30d.count >= 5, let mu = lnMean30d else { return nil }
            let variance = lnHrv30d.reduce(0.0) { $0 + pow($1 - mu, 2) } / Double(lnHrv30d.count - 1)
            return sqrt(max(variance, 0.0))
        }()

        let todayLnZ: Double? = {
            guard let h = todayHrv, let mu = lnMean30d, let sd = lnSd30d else { return nil }
            return (log(h) - mu) / max(sd, 0.08)
        }()

        guard points7d.count >= 4 else {
            let remaining = max(1, 4 - points7d.count)
            return HrvStabilityAndPeakReport(
                validDays7d: points7d.count,
                validDays30d: hrv30d.count,
                hasEnoughDataForCv: false,
                lnMean7d: nil,
                lnSd7d: nil,
                lnHrvCvPct7d: nil,
                rawHrvCvPct7d: nil,
                rawMean7dMs: points7d.isEmpty ? nil : (points7d.map(\.hrvMs).reduce(0, +) / Double(points7d.count)),
                rawMean30dMs: rawMean30d,
                todayHrvMs: todayHrv,
                todayLnZScore: todayLnZ,
                rhrDeltaVs30dBpm: rhrDeltaVs30d,
                stabilityBand: nil,
                readinessState: .insufficientData,
                isPossibleParasympatheticSaturation: false,
                isPeakSupercompensationWindow: false,
                headline: "Calibrando estabilidad VFC",
                detailMessage: "Necesitas al menos 4 noches reales con VFC en los últimos 7 días (llevas \(points7d.count); faltan \(remaining)) para calcular tu coeficiente de variación (CV%).",
                triggers: [],
                points7d: points7d
            )
        }

        let lnVals = points7d.map(\.lnHrv)
        let rawVals = points7d.map(\.hrvMs)
        let lnMean7 = lnVals.reduce(0, +) / Double(lnVals.count)
        let lnVar7 = lnVals.reduce(0.0) { $0 + pow($1 - lnMean7, 2) } / Double(lnVals.count - 1)
        let lnSd7 = sqrt(max(lnVar7, 0.0))
        let lnCvPct = lnMean7 > 0 ? (lnSd7 / lnMean7) * 100.0 : 0.0

        let rawMean7 = rawVals.reduce(0, +) / Double(rawVals.count)
        let rawVar7 = rawVals.reduce(0.0) { $0 + pow($1 - rawMean7, 2) } / Double(rawVals.count - 1)
        let rawSd7 = sqrt(max(rawVar7, 0.0))
        let rawCvPct = rawMean7 > 0 ? (rawSd7 / rawMean7) * 100.0 : 0.0

        let band: HrvStabilityBand = {
            if lnCvPct <= 5.0 { return .rockSolid }
            if lnCvPct <= 8.0 { return .normal }
            if lnCvPct <= 11.5 { return .elevatedVariance }
            return .unstable
        }()

        // False-Green / Parasympathetic Saturation Detection (100% real multi-signal corroboration)
        let acwr = overtraining?.acwr ?? {
            if let ctl = cardioLoad.chronicLoad, ctl >= 10 {
                return Double(cardioLoad.currentLoad) / ctl
            }
            return 1.0
        }()
        let mean3dStrain = recent3dStrains.isEmpty ? 0.0 : (Double(recent3dStrains.reduce(0, +)) / Double(recent3dStrains.count))
        let todayPctAbove30d: Double = {
            guard let h = todayHrv, let m30 = rawMean30d, m30 > 0 else { return 0 }
            return ((h - m30) / m30) * 100.0
        }()

        let isExtremeHrvSpike = (todayLnZ ?? 0) >= 1.50 && todayPctAbove30d >= 20.0
        var fatigueTriggers: [String] = []
        if acwr >= 1.25 {
            fatigueTriggers.append(String(format: "Carga aguda elevada (ACWR %.2f)", locale: Locale(identifier: "es_ES"), acwr))
        }
        if mean3dStrain >= 65.0 {
            fatigueTriggers.append("Esfuerzo medio 3 días alto (\(Int(mean3dStrain.rounded()))%)")
        }
        if lnCvPct >= 9.0 {
            fatigueTriggers.append(String(format: "VFC 7d oscilante (CV %.1f%%)", locale: Locale(identifier: "es_ES"), lnCvPct))
        }
        if sleepDebtMin >= 75 {
            fatigueTriggers.append("Deuda de sueño acumulada (\(sleepDebtMin) min)")
        }

        let isFalseGreen = isExtremeHrvSpike && !fatigueTriggers.isEmpty
        let hasSubstantialChronicLoad = (cardioLoad.chronicLoad ?? Double(cardioLoad.currentLoad)) >= 22.0
        let acwrInPeakBand = (0.72...1.15).contains(acwr)
        let rhrCalm = (rhrDeltaVs30d ?? 0.0) <= 1.0
        let hrvStrongNotSpiked = (todayLnZ ?? 0.0) >= -0.15 && (todayLnZ ?? 0.0) <= 1.45

        let isPeakWindow = !isFalseGreen
            && lnCvPct <= 6.5
            && hrvStrongNotSpiked
            && hasSubstantialChronicLoad
            && acwrInPeakBand
            && rhrCalm
            && (overtraining?.riskLevel ?? 0) == 0

        let isSuppressed = (todayLnZ ?? 0.0) <= -1.25 || (band == .unstable && (todayLnZ ?? 0.0) < -0.5)

        let readiness: HrvReadinessState
        let headline: String
        let detail: String
        var finalTriggers = fatigueTriggers

        if isFalseGreen {
            readiness = .possibleFalseGreenSaturation
            headline = "Posible saturación parasimpática (falso verde)"
            detail = String(
                format: "Tu VFC hoy subió +%d%% sobre tu media de 30 días (z=+%.1f) tras carga acumulada. Este rebote vagal puede enmascarar fatiga profunda en lugar de frescura real: escucha tus sensaciones antes de buscar máximos.",
                locale: Locale(identifier: "es_ES"),
                Int(todayPctAbove30d.rounded()),
                todayLnZ ?? 1.5
            )
        } else if isPeakWindow {
            readiness = .peakWindow
            headline = "Ventana de Pico · Supercompensación"
            detail = String(
                format: "VFC muy estable durante 7 días (CV %.1f%%), base de carga consolidada (ACWR %.2f) y FCR en rango bajo. Momento fisiológico ideal para sesión clave o récord personal.",
                locale: Locale(identifier: "es_ES"),
                lnCvPct,
                acwr
            )
            finalTriggers = [
                String(format: "CV 7d muy estable (%.1f%%)", locale: Locale(identifier: "es_ES"), lnCvPct),
                String(format: "Carga en zona óptima (ACWR %.2f)", locale: Locale(identifier: "es_ES"), acwr)
            ]
        } else if isSuppressed {
            readiness = .suppressed
            headline = "Sistema nervioso bajo presión"
            detail = String(
                format: "VFC por debajo de tu banda habitual con variación semanal de %.1f%% (CV). Prioriza sueño, carga suave y recuperación activa.",
                locale: Locale(identifier: "es_ES"),
                lnCvPct
            )
        } else if band == .elevatedVariance || band == .unstable {
            readiness = .watchVariance
            headline = "Estabilidad reducida · Asimilando carga"
            detail = String(
                format: "Aunque tu media de 7 días parezca normal (%.0f ms), el coeficiente de variación subió a %.1f%%. Tu organismo está ajustándose a la carga reciente.",
                locale: Locale(identifier: "es_ES"),
                rawMean7,
                lnCvPct
            )
        } else {
            readiness = .adapted
            headline = "Adaptación autonómica estable"
            detail = String(
                format: "Tu VFC se mantiene consistente esta semana (CV %.1f%% sobre %d noches reales, media %.0f ms). Buena asimilación del entrenamiento.",
                locale: Locale(identifier: "es_ES"),
                lnCvPct,
                points7d.count,
                rawMean7
            )
        }

        return HrvStabilityAndPeakReport(
            validDays7d: points7d.count,
            validDays30d: hrv30d.count,
            hasEnoughDataForCv: true,
            lnMean7d: lnMean7,
            lnSd7d: lnSd7,
            lnHrvCvPct7d: lnCvPct,
            rawHrvCvPct7d: rawCvPct,
            rawMean7dMs: rawMean7,
            rawMean30dMs: rawMean30d,
            todayHrvMs: todayHrv,
            todayLnZScore: todayLnZ,
            rhrDeltaVs30dBpm: rhrDeltaVs30d,
            stabilityBand: band,
            readinessState: readiness,
            isPossibleParasympatheticSaturation: isFalseGreen,
            isPeakSupercompensationWindow: isPeakWindow,
            headline: headline,
            detailMessage: detail,
            triggers: finalTriggers,
            points7d: points7d
        )
    }
}
