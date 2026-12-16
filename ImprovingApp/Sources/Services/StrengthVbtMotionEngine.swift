import Foundation

// MARK: - Load-Velocity Profile (LVP) & Automatic Daily 1RM Engine (Zero Max Testing!)

/// Pure sports-science Load-Velocity Profile engine (González-Badillo / Banyard / Jovanović):
/// - Fits individual linear `v(load) = a + b * load` from just 2 warm-up sets at distinct loads (or 1-set projection).
/// - Solves today's real Daily 1RM at the AI-interpreted exercise Minimal Velocity Threshold (`mvtMs`).
/// - Compares against the athlete's 30–90 day historical baseline 1RM & today's CNS readiness (`recoveryScore`),
///   then recommends exact practical load adjustments (`+2.5 kg` / `-2.5 kg`) for the active goal.
enum VbtLoadVelocityEngine {
    struct ObservedSetPoint: Equatable, Sendable {
        let loadKg: Double
        let bestVelMs: Double
        let setNumber: Int
        let isFromToday: Bool
    }

    static func normalizeExerciseKey(_ name: String) -> String {
        let folded = name
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return folded
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func computeDaily1RmEstimate(
        exerciseName: String,
        profile: VbtAiExerciseProfile,
        todaySets: [ObservedSetPoint],
        historicalSets: [ObservedSetPoint],
        currentLoadKg: Double,
        userBodyMassKg: Double,
        recoveryScore: Int?,
        hrvDeltaPct: Double? = nil,
        goal: VbtTrainingGoal
    ) -> VbtDaily1RmEstimate? {
        let bwMass = max(userBodyMassKg, 45.0)
        let bwOffset = max(profile.bodyweightFactor, 0.0) * bwMass
        let mvt = min(max(profile.mvtMs, 0.14), 0.50)
        let typicalSlopePerPct = min(max(profile.typicalSlopePerPct1Rm < 0 ? profile.typicalSlopePerPct1Rm : -profile.typicalSlopePerPct1Rm, -0.020), -0.008)

        let validToday = todaySets.filter { ($0.loadKg + bwOffset) >= 2.0 && $0.bestVelMs >= 0.08 && $0.bestVelMs <= 2.6 }
        guard !validToday.isEmpty else { return nil }

        // Group identical loads (within 0.5 kg) taking the fastest/freshest concentric velocity per load
        // (González-Badillo LVP protocol: warm-up/best rep velocity represents non-fatigued neuromuscular capacity).
        var loadBestMap: [Int: ObservedSetPoint] = [:]
        for pt in validToday {
            let bucket = Int((pt.loadKg * 2.0).rounded())
            if let existing = loadBestMap[bucket] {
                if pt.bestVelMs > existing.bestVelMs {
                    loadBestMap[bucket] = pt
                }
            } else {
                loadBestMap[bucket] = pt
            }
        }
        let groupedToday = loadBestMap.values.sorted { $0.loadKg < $1.loadKg }
        let distinctLoads = groupedToday.count
        let minEffLoad = (groupedToday.first?.loadKg ?? 0.0) + bwOffset
        let maxEffLoad = (groupedToday.last?.loadKg ?? 0.0) + bwOffset
        let loadSpread = maxEffLoad - minEffLoad

        var slope: Double = 0.0
        var intercept: Double = 0.0
        var rSquared: Double? = nil
        var daily1RmEffKg: Double = 0.0
        var usedMultiLoad = false

        // Multi-load OLS regression when >= 2 distinct loads with meaningful spread (>= 4 kg or >= 6% spread)
        if distinctLoads >= 2 && loadSpread >= max(4.0, 0.06 * maxEffLoad) {
            let xs = groupedToday.map { $0.loadKg + bwOffset }
            let ys = groupedToday.map(\.bestVelMs)
            let n = Double(xs.count)
            let meanX = xs.reduce(0, +) / n
            let meanY = ys.reduce(0, +) / n
            var covXY = 0.0
            var varX = 0.0
            for i in 0..<xs.count {
                let dx = xs[i] - meanX
                let dy = ys[i] - meanY
                covXY += dx * dy
                varX += dx * dx
            }

            if varX > 1e-6 {
                let candidateSlope = covXY / varX
                let candidateIntercept = meanY - candidateSlope * meanX
                if candidateSlope < -0.0006 {
                    let est1Rm = (mvt - candidateIntercept) / candidateSlope
                    // Sanity bounds: 1RM must exceed heaviest load (unless velocity <= mvt) and stay physiological
                    let lowerBound = max(maxEffLoad * 1.01, 5.0)
                    let upperBound = max(maxEffLoad * 2.5, lowerBound + 10.0)
                    if est1Rm.isFinite && est1Rm >= lowerBound && est1Rm <= upperBound {
                        slope = candidateSlope
                        intercept = candidateIntercept
                        daily1RmEffKg = est1Rm
                        usedMultiLoad = true

                        if xs.count >= 3 {
                            var ssRes = 0.0
                            var ssTot = 0.0
                            for i in 0..<xs.count {
                                let pred = intercept + slope * xs[i]
                                ssRes += (ys[i] - pred) * (ys[i] - pred)
                                ssTot += (ys[i] - meanY) * (ys[i] - meanY)
                            }
                            rSquared = ssTot > 1e-6 ? min(max(1.0 - (ssRes / ssTot), 0.0), 1.0) : 1.0
                        } else {
                            rSquared = 1.0 // Exact 2-point LVP calibration line
                        }
                    }
                }
            }
        }

        // Single-load (or flat/inverted warm-up) fallback: use heaviest non-fatigued today set + exercise LVP slope
        if !usedMultiLoad {
            guard let anchor = groupedToday.last else { return nil }
            let effLoad = anchor.loadKg + bwOffset
            let deltaVelAboveMvt = max(anchor.bestVelMs - mvt, 0.0)
            let pctBelowMax = deltaVelAboveMvt / abs(typicalSlopePerPct)
            let estPct1Rm = min(max(100.0 - pctBelowMax, 32.0), 99.0)
            daily1RmEffKg = effLoad / (estPct1Rm / 100.0)
            slope = -(abs(typicalSlopePerPct) * 100.0) / max(daily1RmEffKg, 5.0)
            intercept = mvt - slope * daily1RmEffKg
            rSquared = nil
        }

        let daily1RmExternal = max(daily1RmEffKg - bwOffset, 0.0)
        let roundedDaily1Rm = (daily1RmExternal * 2.0).rounded() / 2.0

        // Historical 30–90d baseline 1RM from prior logged sets of this same exercise
        var baseline1RmExternal: Double? = nil
        var deltaVsBaselinePct: Double? = nil
        let validHist = historicalSets.filter { ($0.loadKg + bwOffset) >= 2.0 && $0.bestVelMs >= 0.08 && $0.bestVelMs <= 2.6 }
        if !validHist.isEmpty {
            let histEstimates: [Double] = validHist.map { pt in
                let effL = pt.loadKg + bwOffset
                let pctBelow = max(pt.bestVelMs - mvt, 0.0) / abs(typicalSlopePerPct)
                let pct = min(max(100.0 - pctBelow, 32.0), 99.0)
                return max((effL / (pct / 100.0)) - bwOffset, 0.0)
            }.sorted()
            let p70Idx = min(max(Int(Double(histEstimates.count - 1) * 0.70), 0), histEstimates.count - 1)
            let base = (histEstimates[p70Idx] * 2.0).rounded() / 2.0
            if base >= 2.0 {
                baseline1RmExternal = base
                let rawDelta = ((roundedDaily1Rm - base) / base) * 100.0
                deltaVsBaselinePct = (rawDelta * 10.0).rounded() / 10.0
            }
        }

        // CNS Readiness adjustment from WHOOP/Apple Watch recovery score + HRV delta
        let cnsLabel: String
        let cnsAdjPct: Double
        if let rec = recoveryScore {
            let hrvBoost = (hrvDeltaPct ?? 0.0) >= 6.0 ? 0.5 : ((hrvDeltaPct ?? 0.0) <= -10.0 ? -1.0 : 0.0)
            if rec >= 78 {
                cnsLabel = "SNC verde (\(rec) %)"
                cnsAdjPct = 2.0 + hrvBoost
            } else if rec >= 62 {
                cnsLabel = "SNC óptimo (\(rec) %)"
                cnsAdjPct = 0.5 + hrvBoost
            } else if rec >= 42 {
                cnsLabel = "SNC moderado (\(rec) %)"
                cnsAdjPct = -1.0 + min(hrvBoost, 0.0)
            } else {
                cnsLabel = "Fatiga SNC (\(rec) %)"
                cnsAdjPct = -3.5 + min(hrvBoost, 0.0)
            }
        } else {
            cnsLabel = "SNC neutro"
            cnsAdjPct = 0.0
        }

        // Compute actionable next-set load suggestion rounded to practical gym increments (2.5 kg or 1.0 kg < 15 kg)
        let targetEffLoad = daily1RmEffKg * goal.targetLoadFractionOf1Rm * (1.0 + cnsAdjPct / 100.0)
        let rawSuggestedExt = min(max(targetEffLoad - bwOffset, 0.0), max(daily1RmExternal * 0.94, 0.0))
        let increment = rawSuggestedExt < 15.0 ? 1.0 : 2.5
        let suggestedLoadKg = max((rawSuggestedExt / increment).rounded() * increment, 0.0)
        let suggestedDeltaKg = ((suggestedLoadKg - currentLoadKg) * 2.0).rounded() / 2.0
        let targetZoneVel = max(mvt, min(intercept + slope * (suggestedLoadKg + bwOffset), 1.45))

        let fmtKg: (Double) -> String = { val in
            let r = (val * 10.0).rounded() / 10.0
            return abs(r - r.rounded()) < 0.05 ? "\(Int(r.rounded()))" : String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",")
        }

        let headline: String
        if suggestedDeltaKg >= 1.0 {
            headline = "Sube +\(fmtKg(suggestedDeltaKg)) kg → \(fmtKg(suggestedLoadKg)) kg"
        } else if suggestedDeltaKg <= -1.0 {
            headline = "Baja −\(fmtKg(abs(suggestedDeltaKg))) kg → \(fmtKg(suggestedLoadKg)) kg"
        } else {
            headline = "Mantén \(fmtKg(currentLoadKg)) kg (carga óptima)"
        }

        var detailParts: [String] = []
        if usedMultiLoad {
            detailParts.append("Perfil calibrado con \(distinctLoads) cargas hoy (MVT \(String(format: "%.2f", mvt)) m/s)")
        } else {
            detailParts.append("Estimación preliminar con 1 carga (haz otra serie con distinto peso para curva exacta)")
        }
        if let dPct = deltaVsBaselinePct {
            let sign = dPct >= 0 ? "+" : ""
            detailParts.append(String(format: "%@%.1f %% vs tu media", sign, dPct))
        }
        detailParts.append("\(cnsLabel) · objetivo \(goal.shortTitle.lowercased()) a ~\(String(format: "%.2f", targetZoneVel)) m/s")

        let plotPoints = validToday.enumerated().map { idx, pt in
            VbtLoadVelocityPoint(
                id: "today_\(pt.setNumber)_\(idx)",
                loadKg: pt.loadKg,
                bestVelMs: (pt.bestVelMs * 100.0).rounded() / 100.0,
                setNumber: pt.setNumber,
                isFromToday: true
            )
        }

        return VbtDaily1RmEstimate(
            exerciseName: exerciseName,
            daily1RmKg: roundedDaily1Rm,
            baseline1RmKg: baseline1RmExternal,
            deltaVsBaselinePct: deltaVsBaselinePct,
            mvtMs: mvt,
            regressionSlope: slope,
            regressionIntercept: intercept,
            rSquared: rSquared,
            sampleCount: validToday.count,
            distinctLoadsCount: distinctLoads,
            isMultiLoadProfile: usedMultiLoad,
            cnsReadinessLabel: cnsLabel,
            cnsAdjustmentPct: (cnsAdjPct * 10.0).rounded() / 10.0,
            currentLoadKg: currentLoadKg,
            suggestedLoadKg: suggestedLoadKg,
            suggestedDeltaKg: suggestedDeltaKg,
            targetZoneVelMs: (targetZoneVel * 100.0).rounded() / 100.0,
            targetGoal: goal,
            recommendationHeadline: headline,
            recommendationDetail: detailParts.joined(separator: " · ") + ".",
            points: plotPoints
        )
    }
}

/// Real-time 20 Hz waveform point used by the live 60 fps Canvas view.
struct LiveVbtWavePoint: Identifiable, Equatable, Sendable {
    let id: Int
    let timeSec: Double
    let displacementCm: Double
    let velocityMs: Double
    let phase: StrengthRepPhase
}

/// Phase 3 Smart Rest state driven by live Heart Rate Recovery (HRR) + previous set velocity loss.
struct SmartHrrRestState: Equatable, Sendable {
    let restStartedAt: Date
    let elapsedSec: Int
    let peakHrAtSetEnd: Int
    let currentHrBpm: Int
    let targetReadyHrBpm: Int
    let minRestSec: Int
    let hrDropBpm: Int
    let readinessFraction: Double
    let isReadyForNextSet: Bool
    let statusText: String
}

enum SmartHrrRestCalculator {
    static func evaluate(
        restStartedAt: Date,
        now: Date,
        peakHrAtSetEnd: Int,
        currentHrBpm: Int,
        restingHrBpm: Double,
        velocityLossPct: Double
    ) -> SmartHrrRestState {
        let elapsed = max(Int(now.timeIntervalSince(restStartedAt)), 0)
        let effRhr = min(max(restingHrBpm, 40.0), 85.0)
        let effPeak = max(peakHrAtSetEnd, currentHrBpm, Int(effRhr) + 25)
        let effCurrent = currentHrBpm > 30 ? currentHrBpm : effPeak

        let targetExcessFrac: Double
        let minRestSec: Int
        if velocityLossPct < 15.0 {
            targetExcessFrac = 0.72
            minRestSec = 45
        } else if velocityLossPct < 30.0 {
            targetExcessFrac = 0.62
            minRestSec = 75
        } else {
            targetExcessFrac = 0.52
            minRestSec = 105
        }

        let excess = max(Double(effPeak) - effRhr, 18.0)
        let rawTarget = Int((effRhr + excess * targetExcessFrac).rounded())
        let targetHr = min(max(rawTarget, Int(effRhr) + 16), max(effPeak - 10, Int(effRhr) + 18))

        let hrDrop = max(effPeak - effCurrent, 0)
        let neededDrop = max(effPeak - targetHr, 10)
        let hrFrac = min(max(Double(hrDrop) / Double(neededDrop), 0.0), 1.0)
        let timeFrac = min(max(Double(elapsed) / Double(max(minRestSec, 1)), 0.0), 1.0)

        let ready = (elapsed >= minRestSec && effCurrent <= targetHr) || elapsed >= 210
        let readiness = ready ? 1.0 : min(0.96, 0.58 * hrFrac + 0.42 * timeFrac)

        let status: String
        if ready {
            status = "Corazón recuperado (\(effCurrent) lpm) · Listo para rendir al 100 %"
        } else if elapsed < minRestSec {
            let rem = minRestSec - elapsed
            status = "Recuperando pulso (\(effCurrent) → \(targetHr) lpm) · mín. \(rem) s"
        } else {
            status = "Bajando pulso hacia \(targetHr) lpm (actual \(effCurrent) lpm)"
        }

        return SmartHrrRestState(
            restStartedAt: restStartedAt,
            elapsedSec: elapsed,
            peakHrAtSetEnd: effPeak,
            currentHrBpm: effCurrent,
            targetReadyHrBpm: targetHr,
            minRestSec: minRestSec,
            hrDropBpm: hrDrop,
            readinessFraction: readiness,
            isReadyForNextSet: ready,
            statusText: status
        )
    }
}

// MARK: - Deterministic Spanish Biomechanical Interpreter

enum VbtSetInterpreter {
    struct StimulusClassification: Equatable, Sendable {
        let rir: Int
        let rpe: Int
        let stimulusLabel: String
    }

    /// González-Badillo / Sánchez-Medina velocity-loss -> RIR/RPE mapping.
    static func classifyStimulus(velocityLossPct: Double, repCount: Int) -> StimulusClassification {
        let vl = max(velocityLossPct, 0.0)
        if repCount <= 1 {
            return StimulusClassification(rir: 3, rpe: 7, stimulusLabel: "Fuerza / técnica")
        }
        switch vl {
        case ..<10.0:
            return StimulusClassification(rir: 4, rpe: 6, stimulusLabel: "Potencia / técnica")
        case 10.0..<20.0:
            return StimulusClassification(rir: 3, rpe: 7, stimulusLabel: "Fuerza limpia")
        case 20.0..<30.0:
            return StimulusClassification(rir: 2, rpe: 8, stimulusLabel: "Hipertrofia óptima")
        case 30.0..<40.0:
            return StimulusClassification(rir: 1, rpe: 9, stimulusLabel: "Alta intensidad")
        default:
            return StimulusClassification(rir: 0, rpe: 10, stimulusLabel: "Fallo muscular")
        }
    }

    static func computeFormQualityScore(reps: [VbtRepMetric], avgJerkMs3: Double) -> Int {
        guard !reps.isEmpty else { return 85 }
        let romMean = reps.map { Double(min($0.depthPct, 105)) }.reduce(0, +) / Double(reps.count)
        let partialPenalty = Double(reps.filter(\.isPartialRep).count) * 9.0
        let romScore = max(0.0, min(100.0, romMean - partialPenalty))

        let bounceCount = reps.filter(\.hadBounceOrImpulse).count
        let avgEcc = reps.map(\.eccentricDurationSec).reduce(0, +) / Double(reps.count)
        let eccControlScore: Double = {
            var base = avgEcc >= 1.1 ? 96.0 : (avgEcc >= 0.75 ? 82.0 : 64.0)
            base -= Double(bounceCount) * 14.0
            return max(25.0, min(100.0, base))
        }()

        // Lower high-frequency jerk = cleaner bar/wrist path
        let stabilityScore = max(35.0, min(100.0, 100.0 - max(avgJerkMs3 - 18.0, 0.0) * 1.1))
        let total = 0.45 * romScore + 0.30 * eccControlScore + 0.25 * stabilityScore
        return min(max(Int(total.rounded()), 20), 100)
    }

    static func buildSummary(
        stimulus: StimulusClassification,
        velocityLossPct: Double,
        avgDepthPct: Int,
        partialRepsCount: Int,
        avgEccentricSec: Double,
        bounceCount: Int,
        avgAsymmetryPct: Double?,
        dominantSide: String?,
        collapseRepNumber: Int? = nil,
        weakerSideLabel: String? = nil
    ) -> String {
        var parts: [String] = []
        let vlInt = Int(velocityLossPct.rounded())
        parts.append("\(stimulus.stimulusLabel) (RIR \(stimulus.rir) · caída de velocidad −\(vlInt) %)")

        if partialRepsCount > 0 {
            let repWord = partialRepsCount == 1 ? "rep parcial" : "reps parciales"
            parts.append("Profundidad media \(avgDepthPct) % con \(partialRepsCount) \(repWord) (<82 % ROM)")
        } else {
            parts.append("Profundidad sólida (\(avgDepthPct) % ROM medio, recorrido completo)")
        }

        if bounceCount > 0 {
            parts.append("Se detectó impulso/rebote en \(bounceCount) rep(s); controla un poco más la bajada")
        } else if avgEccentricSec >= 1.4 {
            parts.append(String(format: "Buen control excéntrico (%.1f s/rep)", avgEccentricSec))
        }

        if let cRep = collapseRepNumber, let weak = weakerSideLabel {
            parts.append("Colapso unilateral detectado en la rep \(cRep) (brazo \(weak.lowercased()) cede antes)")
        } else if let asym = avgAsymmetryPct {
            let absA = abs(asym)
            if absA >= 10.0, let side = dominantSide {
                parts.append(String(format: "Asimetría notable (%.0f %% más rápido lado %@)", absA, side.lowercased()))
            } else if absA <= 5.5 {
                parts.append(String(format: "Simetría bilateral 200 Hz excelente (%.0f %%)", absA))
            }
        }

        return parts.joined(separator: " · ") + "."
    }
}

// MARK: - Single-Wrist 6-Axis VBT DSP Processor (100 Hz WHOOP / 20–50 Hz Watch)

/// Real-time 6-axis inertial processor implementing:
/// - Gyro-aided gravity vector tracking (handles wrist rotation cleanly)
/// - Adaptive vertical + dominant horizontal axis projection (supports both vertical presses and horizontal rows)
/// - Band-limited velocity & displacement integration with Zero-Velocity Update (ZUPT)
/// - Full rep phase segmentation (eccentric / pause / concentric), ROM (cm & deg), power (W), and auto set completion.
final class SingleWristVbtProcessor {
    struct InputSample: Sendable {
        let timestampSec: Double
        let ax: Double // g
        let ay: Double // g
        let az: Double // g
        let gx: Double // deg/s
        let gy: Double // deg/s
        let gz: Double // deg/s
    }

    struct CompletedRepEvent: Sendable {
        let rep: VbtRepMetric
        let completedAtSec: Double
    }

    private(set) var exerciseName: String = "Remo con mancuerna"
    private(set) var weightKg: Double = 20.0
    private(set) var pattern: VbtExercisePattern = .pullFromBottom
    private(set) var dominantAxisOverride: VbtDominantAxis = .auto
    private(set) var bodyweightFactor: Double = 0.0
    private(set) var userBodyMassKg: Double = 75.0
    /// Live instantaneous absolute velocity (m/s) exposed for real-time bilateral L/R UI meters.
    var liveAbsVelocityMs: Double { abs(velocityMs) }
    /// Live linear acceleration magnitude (g) for instant sensor-alive visual feedback.
    var liveLinearAccelG: Double { abs(filtAccelMs2) / 9.80665 }
    /// Dynamic start-phase adaptation per set so seated machines & home simulations never drop Rep 1
    /// if the athlete initiates by pushing/pulling first.
    private var activeSetPattern: VbtExercisePattern? = nil

    // Gravity unit vector estimate in sensor body frame + learned MEMS resting gravity norm (~0.97..1.03 g)
    private var gravX: Double = 0.0
    private var gravY: Double = 0.0
    private var gravZ: Double = 1.0
    private var calibratedGravityMag: Double = 1.0
    private var gravityInitialized: Bool = false

    // Adaptive horizontal axis tracking (gyro-stabilized & axis-locked once per set!)
    private var horizAxisX: Double = 1.0
    private var horizAxisY: Double = 0.0
    private var horizAxisZ: Double = 0.0
    private var horizAxisLocked: Bool = false
    /// Once a set starts moving, lock vertical vs horizontal for the entire set so it NEVER flickers mid-rep!
    private var lockedUseHorizontal: Bool? = nil
    private var vertEnergyEma: Double = 0.02
    private var horizEnergyEma: Double = 0.01

    /// Arming toggle so the user can get into position on machines / load plates without counting phantom reps.
    var isCountingArmed: Bool = true
    /// Lever-arm kinematic scale (`1.0` wrist, `1.18` bicep sleeve via `cmd 84` auto-calibration).
    var placementVelocityScale: Double = 1.0

    // Filtered kinematics (DC-blocked accel -> leaky velocity -> drift-centered displacement)
    private var lastSampleTs: Double? = nil
    private var accelDcBiasMs2: Double = 0.0
    private var filtAccelMs2: Double = 0.0
    private var prevFiltAccelMs2: Double = 0.0
    private var velocityMs: Double = 0.0
    private var displacementCm: Double = 0.0
    private var stillnessSec: Double = 0.0
    private var jerkSum: Double = 0.0
    private var jerkCount: Int = 0
    private var lastRepFinalizedTs: Double = 0.0

    // Rep state machine
    private(set) var currentPhase: StrengthRepPhase = .rest
    private var setStartTs: Double? = nil
    private var lastActiveMotionTs: Double? = nil
    private var phaseStartTs: Double = 0.0

    // In-progress rep accumulators
    private var repStartTs: Double? = nil
    private var hasSeenFirstHalf: Bool = false
    private var firstHalfKind: StrengthRepPhase = .rest
    private var firstHalfDispCm: Double = 0.0
    private var secondHalfDispCm: Double = 0.0
    private var eccDurSec: Double = 0.0
    private var pauseDurSec: Double = 0.0
    private var conDurSec: Double = 0.0
    private var conVelSum: Double = 0.0
    private var conVelCount: Int = 0
    private var conPeakVelMs: Double = 0.0
    private var conPeakAccelMs2: Double = 0.0
    private var minDispCm: Double = 0.0
    private var maxDispCm: Double = 0.0
    private var repArcDeg: Double = 0.0
    private var turnaroundPeakG: Double = 0.0
    private var totalPowerSumW: Double = 0.0
    private var totalPowerCount: Int = 0
    private var totalWorkJ: Double = 0.0

    // Outputs for current active set
    private(set) var currentSetReps: [VbtRepMetric] = []
    private(set) var liveWaveBuffer: [LiveVbtWavePoint] = []
    private(set) var savedSetWave: [VbtSavedWavePoint] = []
    private var nextWaveId: Int = 1
    private var lastLiveWaveTs: Double = 0.0
    private var lastSavedWaveTs: Double = 0.0
    private var setPeakHrBpm: Int = 0
    private var setStartHrBpm: Int? = nil

    static let autoCloseStillnessSec: Double = 3.2

    func configure(
        exerciseName: String,
        weightKg: Double,
        userBodyMassKg: Double = 75.0,
        placementScale: Double = 1.0,
        patternOverride: VbtExercisePattern? = nil,
        dominantAxis: VbtDominantAxis = .auto,
        bodyweightFactor: Double = 0.0
    ) {
        self.exerciseName = exerciseName
        self.weightKg = max(weightKg, 0.0)
        self.userBodyMassKg = max(userBodyMassKg, 40.0)
        self.pattern = patternOverride ?? VbtExercisePattern.infer(from: exerciseName)
        self.dominantAxisOverride = dominantAxis
        self.bodyweightFactor = min(max(bodyweightFactor, 0.0), 1.0)
        self.placementVelocityScale = min(max(placementScale, 0.8), 1.4)
    }

    func updateLiveHr(_ bpm: Int) {
        guard bpm > 30 else { return }
        if setStartTs != nil {
            if setStartHrBpm == nil { setStartHrBpm = bpm }
            if bpm > setPeakHrBpm { setPeakHrBpm = bpm }
        }
    }

    func resetSetState(keepWaveHistory: Bool = false) {
        currentPhase = .rest
        setStartTs = nil
        lastActiveMotionTs = nil
        activeSetPattern = nil
        horizAxisLocked = false
        lockedUseHorizontal = nil
        vertEnergyEma = 0.02
        horizEnergyEma = 0.01
        accelDcBiasMs2 = 0.0
        filtAccelMs2 = 0.0
        prevFiltAccelMs2 = 0.0
        velocityMs = 0.0
        displacementCm = 0.0
        stillnessSec = 0.0
        jerkSum = 0.0
        jerkCount = 0
        lastRepFinalizedTs = 0.0
        resetRepAccumulators()
        currentSetReps.removeAll()
        savedSetWave.removeAll()
        setPeakHrBpm = 0
        setStartHrBpm = nil
        totalWorkJ = 0.0
        if !keepWaveHistory {
            liveWaveBuffer.removeAll()
            lastLiveWaveTs = 0.0
        }
    }

    private func resetRepAccumulators() {
        repStartTs = nil
        hasSeenFirstHalf = false
        firstHalfKind = .rest
        firstHalfDispCm = 0.0
        secondHalfDispCm = 0.0
        eccDurSec = 0.0
        pauseDurSec = 0.0
        conDurSec = 0.0
        conVelSum = 0.0
        conVelCount = 0
        conPeakVelMs = 0.0
        conPeakAccelMs2 = 0.0
        minDispCm = displacementCm
        maxDispCm = displacementCm
        repArcDeg = 0.0
        turnaroundPeakG = 0.0
        totalPowerSumW = 0.0
        totalPowerCount = 0
    }

    /// Processes a single 6-axis IMU sample and returns any newly completed rep + whether the set auto-closed.
    func process(_ s: InputSample) -> (completedRep: CompletedRepEvent?, shouldAutoCloseSet: Bool) {
        let dt: Double
        if let prev = lastSampleTs {
            let rawDt = s.timestampSec - prev
            if rawDt <= 0.0005 { return (nil, false) }
            dt = min(rawDt, 0.12)
        } else {
            dt = 0.01
        }
        lastSampleTs = s.timestampSec

        let degToRad = Double.pi / 180.0
        let wx = s.gx * degToRad
        let wy = s.gy * degToRad
        let wz = s.gz * degToRad
        let gyroMag = (s.gx * s.gx + s.gy * s.gy + s.gz * s.gz).squareRoot()

        // 1. Update gravity estimate & resting MEMS norm (never let dynamic lifting accel tilt the gravity vector!)
        let accelMag = (s.ax * s.ax + s.ay * s.ay + s.az * s.az).squareRoot()
        if !gravityInitialized && accelMag > 0.5 {
            gravX = s.ax / accelMag
            gravY = s.ay / accelMag
            gravZ = s.az / accelMag
            calibratedGravityMag = min(max(accelMag, 0.90), 1.12)
            gravityInitialized = true
        } else if gravityInitialized {
            // Propagate gravity vector inversely by gyro rotation: dg = -(w x g) * dt
            let dgx = -(wy * gravZ - wz * gravY) * dt
            let dgy = -(wz * gravX - wx * gravZ) * dt
            let dgz = -(wx * gravY - wy * gravX) * dt
            gravX += dgx
            gravY += dgy
            gravZ += dgz

            // Also rotate locked horizontal axis with gyro so wrist pronation/supination NEVER corrupts horizontal rows/presses!
            if horizAxisLocked {
                let dhx = -(wy * horizAxisZ - wz * horizAxisY) * dt
                let dhy = -(wz * horizAxisX - wx * horizAxisZ) * dt
                let dhz = -(wx * horizAxisY - wy * horizAxisX) * dt
                horizAxisX += dhx
                horizAxisY += dhy
                horizAxisZ += dhz
            }

            // Only trust accelerometer to pull gravity when near true 1g stasis (tight gate prevents lifting tilt!)
            let magErr = abs(accelMag - calibratedGravityMag)
            if magErr < 0.12 && gyroMag < 40.0 {
                // Faster gravity convergence while disarmed (countdown/positioning) so posture locks in < 0.5 s!
                let rate = isCountingArmed ? 1.1 : 4.5
                let alpha = min(max(dt * rate, 0.008), 0.18)
                let nx = s.ax / max(accelMag, 1e-6)
                let ny = s.ay / max(accelMag, 1e-6)
                let nz = s.az / max(accelMag, 1e-6)
                gravX = (1.0 - alpha) * gravX + alpha * nx
                gravY = (1.0 - alpha) * gravY + alpha * ny
                gravZ = (1.0 - alpha) * gravZ + alpha * nz
                // Learn the exact MEMS resting magnitude (~0.97–1.03 g) when truly still -> kills constant offset drift!
                if magErr < 0.06 && gyroMag < 14.0 {
                    let normAlpha = min(max(dt * (isCountingArmed ? 0.6 : 3.0), 0.005), 0.15)
                    calibratedGravityMag = (1.0 - normAlpha) * calibratedGravityMag + normAlpha * min(max(accelMag, 0.90), 1.12)
                }
            }
            let gNorm = max((gravX * gravX + gravY * gravY + gravZ * gravZ).squareRoot(), 1e-6)
            gravX /= gNorm; gravY /= gNorm; gravZ /= gNorm

            // Keep horizontal axis strictly orthogonal to gravity after gyro propagation
            if horizAxisLocked {
                let hDotG = horizAxisX * gravX + horizAxisY * gravY + horizAxisZ * gravZ
                horizAxisX -= hDotG * gravX
                horizAxisY -= hDotG * gravY
                horizAxisZ -= hDotG * gravZ
                let hNorm = max((horizAxisX * horizAxisX + horizAxisY * horizAxisY + horizAxisZ * horizAxisZ).squareRoot(), 1e-6)
                horizAxisX /= hNorm; horizAxisY /= hNorm; horizAxisZ /= hNorm
            }
        }

        // 2. Gravity-free linear acceleration using calibrated MEMS norm (standard specific force: f = a_linear + up_g)
        let linAx = s.ax - gravX * calibratedGravityMag
        let linAy = s.ay - gravY * calibratedGravityMag
        let linAz = s.az - gravZ * calibratedGravityMag

        // Vertical acceleration (positive upward = same direction as MEMS specific-force gravity vector)
        let dotG = linAx * gravX + linAy * gravY + linAz * gravZ
        let vertG = dotG

        // Horizontal residual acceleration (orthogonal to gravity)
        let hx = linAx - dotG * gravX
        let hy = linAy - dotG * gravY
        let hz = linAz - dotG * gravZ
        let hMag = (hx * hx + hy * hy + hz * hz).squareRoot()

        // When disarmed (user getting into machine / countdown / resting), keep gravity & norm calibrated,
        // keep waveform dead flat at 0 cm, and NEVER lock axes or count phantom reps!
        guard isCountingArmed else {
            if currentSetReps.isEmpty {
                horizAxisLocked = false
                lockedUseHorizontal = nil
                activeSetPattern = nil
                vertEnergyEma = 0.02
                horizEnergyEma = 0.01
            }
            accelDcBiasMs2 = 0.0
            filtAccelMs2 *= exp(-dt / 0.05)
            prevFiltAccelMs2 = filtAccelMs2
            velocityMs = 0.0
            displacementCm *= exp(-dt / 0.12)
            if abs(displacementCm) < 0.2 { displacementCm = 0.0 }
            currentPhase = .rest
            if s.timestampSec - lastLiveWaveTs >= 0.05 {
                lastLiveWaveTs = s.timestampSec
                liveWaveBuffer.append(LiveVbtWavePoint(
                    id: nextWaveId,
                    timeSec: setStartTs.map { max(s.timestampSec - $0, 0.0) } ?? s.timestampSec,
                    displacementCm: 0.0,
                    velocityMs: 0.0,
                    phase: .rest
                ))
                nextWaveId += 1
                if liveWaveBuffer.count > 180 {
                    liveWaveBuffer.removeFirst(liveWaveBuffer.count - 180)
                }
            }
            return (nil, false)
        }

        let energyAlpha = min(dt * 2.2, 0.16)
        vertEnergyEma = (1.0 - energyAlpha) * vertEnergyEma + energyAlpha * abs(vertG)
        horizEnergyEma = (1.0 - energyAlpha) * horizEnergyEma + energyAlpha * hMag

        if hMag > 0.12 {
            if !horizAxisLocked && hMag > 0.16 {
                // Lock horizontal axis polarity on the first real armed push/pull impulse
                horizAxisX = hx / hMag
                horizAxisY = hy / hMag
                horizAxisZ = hz / hMag
                horizAxisLocked = true
            } else if !horizAxisLocked {
                let proj = hx * horizAxisX + hy * horizAxisY + hz * horizAxisZ
                let sign = proj >= 0 ? 1.0 : -1.0
                let axAlpha = min(dt * 2.0, 0.12)
                horizAxisX = (1.0 - axAlpha) * horizAxisX + axAlpha * (sign * hx / hMag)
                horizAxisY = (1.0 - axAlpha) * horizAxisY + axAlpha * (sign * hy / hMag)
                horizAxisZ = (1.0 - axAlpha) * horizAxisZ + axAlpha * (sign * hz / hMag)
                let hNorm = max((horizAxisX * horizAxisX + horizAxisY * horizAxisY + horizAxisZ * horizAxisZ).squareRoot(), 1e-6)
                horizAxisX /= hNorm; horizAxisY /= hNorm; horizAxisZ /= hNorm
            }
        }

        let horizG = hx * horizAxisX + hy * horizAxisY + hz * horizAxisZ

        // Choose vertical vs horizontal cleanly and LOCK it once the set begins so the waveform NEVER jumps mid-rep!
        let useHorizontalDominant: Bool
        if let locked = lockedUseHorizontal {
            useHorizontalDominant = locked
        } else {
            let candidate: Bool = {
                switch dominantAxisOverride {
                case .horizontal:
                    return !(vertEnergyEma > horizEnergyEma * 1.8 && vertEnergyEma > 0.14)
                case .vertical:
                    return horizEnergyEma > vertEnergyEma * 1.40 && horizEnergyEma > 0.10
                case .auto:
                    return horizEnergyEma > vertEnergyEma * 1.30 && horizEnergyEma > 0.10
                }
            }()
            useHorizontalDominant = candidate
            if setStartTs != nil && max(vertEnergyEma, horizEnergyEma) > 0.10 {
                lockedUseHorizontal = candidate
            }
        }

        let rawAccelMs2 = (useHorizontalDominant ? horizG : vertG) * 9.80665 * placementVelocityScale

        // 3. Band-pass filter: high-pass DC blocker (~0.18 Hz) kills residual accel bias before integration,
        //    low-pass (~3.8 Hz) removes machine/hand tremor for a buttery-smooth real waveform!
        let dcAlpha = min(max(dt / (dt + 0.90), 0.002), 0.08)
        accelDcBiasMs2 = accelDcBiasMs2 + dcAlpha * (rawAccelMs2 - accelDcBiasMs2)
        let zeroMeanAccelMs2 = rawAccelMs2 - accelDcBiasMs2

        let lpfAlpha = min(max(dt / (dt + 0.042), 0.06), 0.55)
        prevFiltAccelMs2 = filtAccelMs2
        filtAccelMs2 = filtAccelMs2 + lpfAlpha * (zeroMeanAccelMs2 - filtAccelMs2)

        let isStillNow = abs(filtAccelMs2) < 0.28 && gyroMag < 14.0
        if isStillNow {
            stillnessSec += dt
        } else {
            stillnessSec = 0.0
        }

        // 4. Leaky velocity & drift-centered displacement integration with crisp ZUPT
        if stillnessSec >= 0.13 {
            velocityMs *= exp(-dt / 0.05)
            if abs(velocityMs) < 0.015 { velocityMs = 0.0 }
        } else {
            // Soft dead-zone below 0.12 m/s^2 prevents micro-jitter from integrating when holding the bar still
            let effectiveAccel = abs(filtAccelMs2) < 0.12 ? 0.0 : filtAccelMs2
            velocityMs = (velocityMs + effectiveAccel * dt) * exp(-dt / 1.45)
            velocityMs = min(max(velocityMs, -2.8), 2.8)
        }

        // Gentle elastic centering (tau ~ 2.4 s) guarantees the displacement curve NEVER runs away to ±140 cm!
        displacementCm = (displacementCm + velocityMs * dt * 100.0) * exp(-dt / 2.4)
        if currentPhase == .rest && stillnessSec >= 0.20 {
            displacementCm *= exp(-dt / 0.18)
            if abs(displacementCm) < 0.3 { displacementCm = 0.0 }
        }
        displacementCm = min(max(displacementCm, -110.0), 110.0)

        // Track high-frequency jerk while actively moving
        if !isStillNow && setStartTs != nil {
            let jerk = abs(filtAccelMs2 - prevFiltAccelMs2) / max(dt, 0.005)
            jerkSum += min(jerk, 180.0)
            jerkCount += 1
        }

        // 5. Phase segmentation & rep detection (requires true bidirectional out-and-back excursion!)
        let velStartThreshold = 0.11 // m/s
        let velStopThreshold = 0.045 // m/s
        let signedPhase: StrengthRepPhase = {
            if velocityMs >= velStartThreshold {
                return .concentric
            } else if velocityMs <= -velStartThreshold {
                return .eccentric
            } else if abs(velocityMs) <= velStopThreshold {
                return (repStartTs != nil) ? .pause : .rest
            } else {
                return currentPhase == .rest ? .rest : currentPhase
            }
        }()

        var completedRepEvent: CompletedRepEvent? = nil
        let effectivePattern = activeSetPattern ?? pattern
        var expectedFirst: StrengthRepPhase = (effectivePattern == .pullFromBottom) ? .concentric : .eccentric
        var expectedSecond: StrengthRepPhase = (effectivePattern == .pullFromBottom) ? .eccentric : .concentric

        if signedPhase == .concentric || signedPhase == .eccentric {
            if setStartTs == nil {
                setStartTs = s.timestampSec
                displacementCm = 0.0
                minDispCm = 0.0
                maxDispCm = 0.0
            }
            lastActiveMotionTs = s.timestampSec

            if repStartTs == nil {
                // Refractory guard (0.15 s) prevents turnaround tremor from immediately spawning a phantom rep
                let pastRefractory = (s.timestampSec - lastRepFinalizedTs) >= 0.15
                if pastRefractory {
                    // Auto-adapt Rep 1 start direction if athlete starts pushing from chest (seated machine / home sim)
                    if currentSetReps.isEmpty && activeSetPattern == nil && signedPhase != expectedFirst {
                        activeSetPattern = (signedPhase == .concentric) ? .pullFromBottom : .pushFromTop
                        expectedFirst = signedPhase
                        expectedSecond = (signedPhase == .concentric) ? .eccentric : .concentric
                    }
                    if signedPhase == expectedFirst {
                        repStartTs = s.timestampSec
                        hasSeenFirstHalf = true
                        firstHalfKind = signedPhase
                        firstHalfDispCm = 0.0
                        secondHalfDispCm = 0.0
                        minDispCm = displacementCm
                        maxDispCm = displacementCm
                        phaseStartTs = s.timestampSec
                    }
                }
            } else {
                // Check for transition back to firstHalf after completing a real secondHalf return -> finalize rep!
                let hadSecondHalf = (expectedSecond == .concentric ? conDurSec >= 0.20 : eccDurSec >= 0.20)
                if hasSeenFirstHalf && hadSecondHalf && signedPhase == expectedFirst {
                    if let ev = finalizeCurrentRep(at: s.timestampSec) {
                        completedRepEvent = ev
                        lastRepFinalizedTs = s.timestampSec
                        // Re-center baseline cleanly between consecutive reps so wave stays tight around 0
                        displacementCm *= 0.25
                    }
                    // Immediately start next rep in this same sample!
                    repStartTs = s.timestampSec
                    hasSeenFirstHalf = true
                    firstHalfKind = signedPhase
                    firstHalfDispCm = 0.0
                    secondHalfDispCm = 0.0
                    minDispCm = displacementCm
                    maxDispCm = displacementCm
                    phaseStartTs = s.timestampSec
                } else if signedPhase != currentPhase {
                    // Turnaround peak check (detect bounce/jerk at bottom)
                    turnaroundPeakG = max(turnaroundPeakG, abs(filtAccelMs2) / 9.80665)
                    phaseStartTs = s.timestampSec
                }
            }

            if repStartTs != nil {
                minDispCm = min(minDispCm, displacementCm)
                maxDispCm = max(maxDispCm, displacementCm)
                repArcDeg += gyroMag * dt
                let stepDispCm = abs(velocityMs) * dt * 100.0
                if signedPhase == expectedFirst {
                    firstHalfDispCm += stepDispCm
                } else {
                    secondHalfDispCm += stepDispCm
                }

                if signedPhase == .concentric {
                    conDurSec += dt
                    let absV = abs(velocityMs)
                    let posAccelMs2 = max(filtAccelMs2, 0.0)
                    let effGravityMs2 = (lockedUseHorizontal == true) ? 0.0 : 9.80665
                    conVelSum += absV
                    conVelCount += 1
                    conPeakVelMs = max(conPeakVelMs, absV)
                    conPeakAccelMs2 = max(conPeakAccelMs2, posAccelMs2)
                    let effMass = effectiveMovedMassKg()
                    let instPower = effMass * max(effGravityMs2 + filtAccelMs2, 1.0) * absV
                    totalPowerSumW += instPower
                    totalPowerCount += 1
                    totalWorkJ += instPower * dt
                } else {
                    eccDurSec += dt
                }
            }
            currentPhase = signedPhase
        } else if signedPhase == .pause {
            if repStartTs != nil {
                pauseDurSec += dt
                // If user finished second half and rested cleanly for >= 0.30s, finalize last rep!
                let hadSecondHalf = (expectedSecond == .concentric ? conDurSec >= 0.20 : eccDurSec >= 0.20)
                if hasSeenFirstHalf && hadSecondHalf && stillnessSec >= 0.30 {
                    if let ev = finalizeCurrentRep(at: s.timestampSec) {
                        completedRepEvent = ev
                        lastRepFinalizedTs = s.timestampSec
                        displacementCm *= 0.25
                    }
                    currentPhase = .rest
                } else {
                    currentPhase = .pause
                }
            } else {
                currentPhase = .rest
            }
        } else {
            currentPhase = .rest
        }

        // 5. Append subsampled live wave (~20 Hz) and persisted set wave (~12 Hz)
        if s.timestampSec - lastLiveWaveTs >= 0.05 {
            lastLiveWaveTs = s.timestampSec
            let relT = setStartTs.map { max(s.timestampSec - $0, 0.0) } ?? s.timestampSec
            liveWaveBuffer.append(LiveVbtWavePoint(
                id: nextWaveId,
                timeSec: relT,
                displacementCm: (displacementCm * 10.0).rounded() / 10.0,
                velocityMs: (velocityMs * 100.0).rounded() / 100.0,
                phase: currentPhase
            ))
            nextWaveId += 1
            if liveWaveBuffer.count > 180 {
                liveWaveBuffer.removeFirst(liveWaveBuffer.count - 180)
            }
        }

        if let sStart = setStartTs, s.timestampSec - lastSavedWaveTs >= 0.085, savedSetWave.count < 520 {
            lastSavedWaveTs = s.timestampSec
            savedSetWave.append(VbtSavedWavePoint(
                idx: savedSetWave.count,
                timeSec: ((s.timestampSec - sStart) * 100.0).rounded() / 100.0,
                displacementCm: (displacementCm * 10.0).rounded() / 10.0,
                velocityMs: (velocityMs * 100.0).rounded() / 100.0,
                phase: currentPhase
            ))
        }

        // 6. Auto-close set check after >= 3.2 s of stillness with at least 1 completed rep
        var shouldAutoClose = false
        if !currentSetReps.isEmpty, let lastAct = lastActiveMotionTs,
           (s.timestampSec - lastAct) >= Self.autoCloseStillnessSec {
            shouldAutoClose = true
        }

        return (completedRepEvent, shouldAutoClose)
    }

    private func effectiveMovedMassKg() -> Double {
        if bodyweightFactor > 0.05 {
            return max(weightKg + userBodyMassKg * bodyweightFactor, 20.0)
        }
        if weightKg >= 2.0 { return weightKg }
        // Bodyweight exercise fallback (~65% of body mass for pull-ups / dips / push-ups)
        return max(userBodyMassKg * 0.65, 35.0)
    }

    private func finalizeCurrentRep(at nowSec: Double) -> CompletedRepEvent? {
        defer { resetRepAccumulators() }
        guard let rStart = repStartTs else { return nil }
        let totalDur = nowSec - rStart
        let romCm = max(maxDispCm - minDispCm, max(firstHalfDispCm, secondHalfDispCm) * 0.85, 0.0)
        // Bidirectional excursion validation: a real rep MUST go out AND come back (>= 45% return ratio),
        // rejecting one-way machine-setup motions (grabbing handles, sitting down, putting phone on floor)!
        let outExcursion = max(firstHalfDispCm, 1.0)
        let returnRatio = secondHalfDispCm / outExcursion
        guard totalDur >= 0.60 && totalDur <= 14.0 else { return nil }
        guard conDurSec >= 0.20 && eccDurSec >= 0.20 else { return nil }
        guard romCm >= 11.0 || repArcDeg >= 28.0 else { return nil }
        guard secondHalfDispCm >= 6.0 && returnRatio >= 0.42 else { return nil }
        guard conVelCount > 0 else { return nil }

        let meanConVel = max(conVelSum / Double(conVelCount), 0.06)
        let peakConVel = max(conPeakVelMs, meanConVel)
        let effMass = effectiveMovedMassKg()
        let effGravityMs2 = (lockedUseHorizontal == true) ? 0.0 : 9.80665
        let peakPower = effMass * max(effGravityMs2 + conPeakAccelMs2, effGravityMs2, 1.0) * peakConVel
        let meanPower = totalPowerCount > 0 ? (totalPowerSumW / Double(totalPowerCount)) : (effMass * 9.80665 * meanConVel)
        let bounce = (eccDurSec < 0.65 && turnaroundPeakG > 1.35)
        let repNum = currentSetReps.count + 1
        let offsetInSet = setStartTs.map { max(rStart - $0, 0.0) } ?? 0.0

        let newRep = VbtRepMetric(
            repNumber: repNum,
            offsetSecInSet: (offsetInSet * 10.0).rounded() / 10.0,
            concentricMeanVelMs: (meanConVel * 100.0).rounded() / 100.0,
            concentricPeakVelMs: (peakConVel * 100.0).rounded() / 100.0,
            eccentricDurationSec: (max(eccDurSec, 0.25) * 10.0).rounded() / 10.0,
            pauseDurationSec: (min(pauseDurSec, 5.0) * 10.0).rounded() / 10.0,
            concentricDurationSec: (max(conDurSec, 0.25) * 10.0).rounded() / 10.0,
            romCm: (romCm * 10.0).rounded() / 10.0,
            romArcDeg: (min(repArcDeg, 240.0) * 10.0).rounded() / 10.0,
            depthPct: 100,
            peakPowerW: peakPower.rounded(),
            meanPowerW: meanPower.rounded(),
            velocityLossPct: 0.0,
            isPartialRep: false,
            hadBounceOrImpulse: bounce
        )
        currentSetReps.append(newRep)
        recomputeSetRelativeMetrics()
        guard let updated = currentSetReps.last else { return nil }
        return CompletedRepEvent(rep: updated, completedAtSec: nowSec)
    }

    private func recomputeSetRelativeMetrics() {
        guard !currentSetReps.isEmpty else { return }
        let sortedRoms = currentSetReps.map(\.romCm).sorted()
        let p90Idx = min(max(Int(Double(sortedRoms.count - 1) * 0.90), 0), sortedRoms.count - 1)
        let refRom = max(sortedRoms[p90Idx], 10.0)
        let bestVel = max(currentSetReps.map(\.concentricMeanVelMs).max() ?? 0.2, 0.05)

        for i in currentSetReps.indices {
            let depth = min(max(Int(((currentSetReps[i].romCm / refRom) * 100.0).rounded()), 15), 115)
            let vLoss = max(((bestVel - currentSetReps[i].concentricMeanVelMs) / bestVel) * 100.0, 0.0)
            currentSetReps[i].depthPct = depth
            currentSetReps[i].isPartialRep = (currentSetReps.count >= 2 && depth < 82)
            currentSetReps[i].velocityLossPct = (vLoss * 10.0).rounded() / 10.0
        }
    }

    /// Attaches 200 Hz bilateral Watch velocity, ROM, and ms phase-lag to the matching rep index,
    /// respecting physical WHOOP wrist placement (`left` vs `right`) and detecting unilateral collapse reps.
    func attachBiWristReading(
        repIndex: Int,
        watchVelMs: Double,
        watchRomCm: Double,
        whoopWristSide: WhoopWristSide = .left,
        phaseLagMs: Int? = nil
    ) {
        guard currentSetReps.indices.contains(repIndex) else { return }
        let whoopV = max(currentSetReps[repIndex].concentricMeanVelMs, 0.05)
        let whoopRom = max(currentSetReps[repIndex].romCm, 1.0)
        let watchV = max(watchVelMs, 0.05)
        let watchRom = max(watchRomCm, 1.0)

        let leftV: Double = (whoopWristSide == .left) ? whoopV : watchV
        let rightV: Double = (whoopWristSide == .left) ? watchV : whoopV
        let leftR: Double = (whoopWristSide == .left) ? whoopRom : watchRom
        let rightR: Double = (whoopWristSide == .left) ? watchRom : whoopRom

        // Consistent anatomical convention: + = right faster (left lags), - = left faster (right lags)
        let asym = ((rightV - leftV) / max(rightV, leftV)) * 100.0
        currentSetReps[repIndex].watchPairedVelMs = (watchV * 100.0).rounded() / 100.0
        currentSetReps[repIndex].watchPairedRomCm = (watchRom * 10.0).rounded() / 10.0
        currentSetReps[repIndex].leftVelMs = (leftV * 100.0).rounded() / 100.0
        currentSetReps[repIndex].rightVelMs = (rightV * 100.0).rounded() / 100.0
        currentSetReps[repIndex].leftRomCm = (leftR * 10.0).rounded() / 10.0
        currentSetReps[repIndex].rightRomCm = (rightR * 10.0).rounded() / 10.0
        currentSetReps[repIndex].asymmetryPct = (asym * 10.0).rounded() / 10.0
        currentSetReps[repIndex].phaseLagMs = phaseLagMs
        recomputeBilateralCollapseFlags()
    }

    /// Detects the exact repetition where one arm begins collapsing significantly relative to Rep 1 baseline.
    private func recomputeBilateralCollapseFlags() {
        let pairedIndices = currentSetReps.indices.filter { currentSetReps[$0].asymmetryPct != nil }
        guard !pairedIndices.isEmpty else { return }
        let firstIdx = pairedIndices[0]
        let baselineAbsAsym = min(abs(currentSetReps[firstIdx].asymmetryPct ?? 0.0), 6.5)

        for idx in currentSetReps.indices {
            guard let asym = currentSetReps[idx].asymmetryPct else {
                currentSetReps[idx].isAsymmetryCollapseRep = false
                continue
            }
            let absA = abs(asym)
            let lagAbs = abs(currentSetReps[idx].phaseLagMs ?? 0)
            let repNum = currentSetReps[idx].repNumber
            let jumpedFromBaseline = (repNum >= 2 && absA >= 10.0 && (absA - baselineAbsAsym) >= 4.0)
            let severeCollapse = (repNum >= 2 && absA >= 12.0) || (absA >= 15.0) || (repNum >= 2 && lagAbs >= 90 && absA >= 8.0)
            currentSetReps[idx].isAsymmetryCollapseRep = jumpedFromBaseline || severeCollapse
        }
    }

    /// Builds a complete persisted `VbtSetTelemetry` snapshot when closing the set.
    func buildTelemetrySnapshot(
        sensorsUsedLabel: String,
        restBeforeSec: Int?,
        hrrDropBpm: Int? = nil,
        whoopWristSide: WhoopWristSide = .left,
        targetVelocityLossPct: Double? = nil,
        aiProfileNote: String? = nil
    ) -> (startedAtSec: Int64, endedAtSec: Int64, telemetry: VbtSetTelemetry)? {
        guard !currentSetReps.isEmpty else { return nil }
        recomputeSetRelativeMetrics()
        recomputeBilateralCollapseFlags()

        let reps = currentSetReps
        let n = Double(reps.count)
        let meanVel = reps.map(\.concentricMeanVelMs).reduce(0, +) / n
        let peakVel = reps.map(\.concentricPeakVelMs).max() ?? meanVel
        let firstVel = reps.first?.concentricMeanVelMs ?? meanVel
        let lastVel = reps.last?.concentricMeanVelMs ?? meanVel
        let bestVel = max(reps.map(\.concentricMeanVelMs).max() ?? meanVel, 0.05)
        let vLoss = max(((bestVel - lastVel) / bestVel) * 100.0, 0.0)
        let targetReached: Bool = {
            guard let target = targetVelocityLossPct, reps.count >= 2 else { return false }
            return vLoss >= target
        }()

        let stimulus = VbtSetInterpreter.classifyStimulus(velocityLossPct: vLoss, repCount: reps.count)
        let avgRomCm = reps.map(\.romCm).reduce(0, +) / n
        let avgRomArc = reps.map(\.romArcDeg).reduce(0, +) / n
        let avgDepthPct = Int((reps.map { Double($0.depthPct) }.reduce(0, +) / n).rounded())
        let partials = reps.filter(\.isPartialRep).count

        let eccTut = reps.map(\.eccentricDurationSec).reduce(0, +)
        let conTut = reps.map(\.concentricDurationSec).reduce(0, +)
        let pauseTut = reps.map(\.pauseDurationSec).reduce(0, +)
        let totalTut = eccTut + conTut + pauseTut

        let peakPow = reps.map(\.peakPowerW).max() ?? 0.0
        let meanPow = reps.map(\.meanPowerW).reduce(0, +) / n
        let avgJerk = jerkCount > 0 ? (jerkSum / Double(jerkCount)) : 14.0
        let formScore = VbtSetInterpreter.computeFormQualityScore(reps: reps, avgJerkMs3: avgJerk)
        let bounceCount = reps.filter(\.hadBounceOrImpulse).count

        // 200 Hz Bi-wrist anatomical aggregate + unilateral collapse analysis
        let pairedReps = reps.filter { $0.asymmetryPct != nil }
        let dualUsed = !pairedReps.isEmpty
        var avgAsym: Double? = nil
        var dominantSide: String? = nil
        var leftVelMean: Double? = nil
        var rightVelMean: Double? = nil
        var leftRomMean: Double? = nil
        var rightRomMean: Double? = nil
        var collapseRepNumber: Int? = nil
        var weakerSideLabel: String? = nil
        var maxAsymmetryPct: Double? = nil
        var avgPhaseLagMs: Int? = nil
        var asymmetryAlertMsg: String? = nil

        if dualUsed {
            let pCount = Double(pairedReps.count)
            let aMean = pairedReps.compactMap(\.asymmetryPct).reduce(0, +) / pCount
            avgAsym = (aMean * 10.0).rounded() / 10.0
            if abs(aMean) <= 5.5 {
                dominantSide = "Equilibrado"
            } else {
                dominantSide = aMean > 0 ? "Derecha" : "Izquierda"
            }
            let leftVels = pairedReps.compactMap { $0.leftVelMs ?? (whoopWristSide == .left ? $0.concentricMeanVelMs : $0.watchPairedVelMs) }
            let rightVels = pairedReps.compactMap { $0.rightVelMs ?? (whoopWristSide == .left ? $0.watchPairedVelMs : $0.concentricMeanVelMs) }
            let leftRoms = pairedReps.compactMap { $0.leftRomCm ?? (whoopWristSide == .left ? $0.romCm : $0.watchPairedRomCm) }
            let rightRoms = pairedReps.compactMap { $0.rightRomCm ?? (whoopWristSide == .left ? $0.watchPairedRomCm : $0.romCm) }

            if !leftVels.isEmpty {
                leftVelMean = ((leftVels.reduce(0, +) / Double(leftVels.count)) * 100.0).rounded() / 100.0
            }
            if !rightVels.isEmpty {
                rightVelMean = ((rightVels.reduce(0, +) / Double(rightVels.count)) * 100.0).rounded() / 100.0
            }
            if !leftRoms.isEmpty {
                leftRomMean = ((leftRoms.reduce(0, +) / Double(leftRoms.count)) * 10.0).rounded() / 10.0
            }
            if !rightRoms.isEmpty {
                rightRomMean = ((rightRoms.reduce(0, +) / Double(rightRoms.count)) * 10.0).rounded() / 10.0
            }

            if let worstRep = pairedReps.max(by: { abs($0.asymmetryPct ?? 0) < abs($1.asymmetryPct ?? 0) }),
               let wAsym = worstRep.asymmetryPct {
                maxAsymmetryPct = (abs(wAsym) * 10.0).rounded() / 10.0
            }
            let lags = pairedReps.compactMap(\.phaseLagMs)
            if !lags.isEmpty {
                avgPhaseLagMs = Int((Double(lags.reduce(0, +)) / Double(lags.count)).rounded())
            }
            if let firstCollapse = pairedReps.first(where: \.isAsymmetryCollapseRep),
               let cAsym = firstCollapse.asymmetryPct {
                collapseRepNumber = firstCollapse.repNumber
                // + asymmetry => right faster => LEFT is weaker; - asymmetry => RIGHT is weaker
                let weak = cAsym >= 0 ? "Izquierdo" : "Derecho"
                weakerSideLabel = weak
                let pctTxt = String(format: "%.0f %%", abs(cAsym))
                let lagTxt = firstCollapse.phaseLagMs.map { abs($0) >= 20 ? " y \(abs($0)) ms de retraso" : "" } ?? ""
                asymmetryAlertMsg = "El brazo \(weak.lowercased()) empezó a colapsar en la rep \(firstCollapse.repNumber) (−\(pctTxt) de velocidad\(lagTxt)). Vigila la estabilidad de hombro/escápula o descarga 2,5 kg."
            }
        }

        let summary = VbtSetInterpreter.buildSummary(
            stimulus: stimulus,
            velocityLossPct: vLoss,
            avgDepthPct: avgDepthPct,
            partialRepsCount: partials,
            avgEccentricSec: eccTut / n,
            bounceCount: bounceCount,
            avgAsymmetryPct: avgAsym,
            dominantSide: dominantSide,
            collapseRepNumber: collapseRepNumber,
            weakerSideLabel: weakerSideLabel
        )

        let nowSec = lastActiveMotionTs ?? lastSampleTs ?? Date().timeIntervalSince1970
        let startSec = setStartTs ?? (nowSec - max(totalTut, 5.0))

        let telemetry = VbtSetTelemetry(
            sensorsUsedLabel: sensorsUsedLabel,
            meanConcentricVelMs: (meanVel * 100.0).rounded() / 100.0,
            peakConcentricVelMs: (peakVel * 100.0).rounded() / 100.0,
            firstRepVelMs: (firstVel * 100.0).rounded() / 100.0,
            lastRepVelMs: (lastVel * 100.0).rounded() / 100.0,
            velocityLossPct: (vLoss * 10.0).rounded() / 10.0,
            estimatedRir: stimulus.rir,
            estimatedRpe: stimulus.rpe,
            avgRomCm: (avgRomCm * 10.0).rounded() / 10.0,
            avgRomArcDeg: (avgRomArc * 10.0).rounded() / 10.0,
            avgDepthPct: avgDepthPct,
            partialRepsCount: partials,
            totalTutSec: (totalTut * 10.0).rounded() / 10.0,
            eccentricTutSec: (eccTut * 10.0).rounded() / 10.0,
            concentricTutSec: (conTut * 10.0).rounded() / 10.0,
            peakPowerW: peakPow.rounded(),
            meanPowerW: meanPow.rounded(),
            totalWorkJ: totalWorkJ.rounded(),
            formQualityScore: formScore,
            stimulusLabel: stimulus.stimulusLabel,
            interpretationSummary: summary,
            startHrBpm: setStartHrBpm,
            peakHrBpm: setPeakHrBpm > 30 ? setPeakHrBpm : nil,
            hrrDropBpm: hrrDropBpm,
            restBeforeSec: restBeforeSec,
            dualWristFusionUsed: dualUsed,
            avgAsymmetryPct: avgAsym,
            dominantSideLabel: dominantSide,
            leftMeanVelMs: leftVelMean,
            rightMeanVelMs: rightVelMean,
            leftAvgRomCm: leftRomMean,
            rightAvgRomCm: rightRomMean,
            whoopWristSide: dualUsed ? whoopWristSide : nil,
            targetVelocityLossPct: targetVelocityLossPct,
            targetVelocityLossReached: targetReached,
            collapseRepNumber: collapseRepNumber,
            weakerSideLabel: weakerSideLabel,
            maxAsymmetryPct: maxAsymmetryPct,
            avgPhaseLagMs: avgPhaseLagMs,
            asymmetryAlertMessage: asymmetryAlertMsg,
            aiVbtProfileNote: aiProfileNote,
            reps: reps,
            waveSamples: savedSetWave
        )

        return (Int64(startSec.rounded()), Int64(nowSec.rounded()), telemetry)
    }
}

// MARK: - 200 Hz Dual-Wrist Bilateral Coordinator (WHOOP 100 Hz + Apple Watch 100 Hz = 12 Axes)

final class DualWristVbtCoordinator {
    let whoopProcessor = SingleWristVbtProcessor()
    let watchProcessor = SingleWristVbtProcessor()

    private(set) var lastWhoopSampleAt: Double = 0
    private(set) var lastWatchSampleAt: Double = 0
    private(set) var watchSampleRateHz: Int = 100
    private var lastWhoopReceivedWallAt: Double = 0
    private var lastWatchReceivedWallAt: Double = 0
    private var recentWhoopReps: [(repIdx: Int, ts: Double, paired: Bool)] = []
    private var recentWatchReps: [(velMs: Double, romCm: Double, ts: Double, paired: Bool)] = []
    /// Learned RTC clock offset (`watchTs - whoopTs`) compensating BLE vs WCSession latency to millisecond precision.
    private var estimatedClockOffsetSec: Double? = nil

    var whoopPlacement: WhoopEffectivePlacement = .wrist
    var whoopWristSide: WhoopWristSide = .left

    private static let sensorActiveTimeoutSec: Double = 5.0

    var isWhoopActive: Bool {
        lastWhoopReceivedWallAt > 0 && (Date().timeIntervalSince1970 - lastWhoopReceivedWallAt < Self.sensorActiveTimeoutSec)
    }

    var isWatchActive: Bool {
        lastWatchReceivedWallAt > 0 && (Date().timeIntervalSince1970 - lastWatchReceivedWallAt < Self.sensorActiveTimeoutSec)
    }

    var isDualWristActive: Bool {
        isWhoopActive && isWatchActive
    }

    /// Uses WHOOP (100 Hz) as primary whenever active or carrying captured reps; falls back at 5.0 s to Apple Watch without losing bilateral reps!
    var primaryProcessor: SingleWristVbtProcessor {
        if isWhoopActive {
            return whoopProcessor
        }
        if isWatchActive && !watchProcessor.currentSetReps.isEmpty {
            return watchProcessor
        }
        if !whoopProcessor.currentSetReps.isEmpty {
            return whoopProcessor
        }
        if isWatchActive || lastWhoopReceivedWallAt == 0 {
            return watchProcessor
        }
        return whoopProcessor
    }

    /// Live instantaneous anatomical left & right velocities (m/s) for real-time 200 Hz bilateral gauges.
    var liveLeftVelMs: Double {
        let raw = (whoopWristSide == .left) ? whoopProcessor.liveAbsVelocityMs : watchProcessor.liveAbsVelocityMs
        return (raw * 100.0).rounded() / 100.0
    }

    var liveRightVelMs: Double {
        let raw = (whoopWristSide == .left) ? watchProcessor.liveAbsVelocityMs : whoopProcessor.liveAbsVelocityMs
        return (raw * 100.0).rounded() / 100.0
    }

    var currentSetCollapseRep: Int? {
        primaryProcessor.currentSetReps.first(where: \.isAsymmetryCollapseRep)?.repNumber
    }

    var currentSetWeakerSide: String? {
        guard let rep = primaryProcessor.currentSetReps.first(where: \.isAsymmetryCollapseRep),
              let asym = rep.asymmetryPct else { return nil }
        return asym >= 0 ? "Izquierdo" : "Derecho"
    }

    var currentSetLatestAsymmetryPct: Double? {
        primaryProcessor.currentSetReps.last(where: { $0.asymmetryPct != nil })?.asymmetryPct
    }

    var currentSetLatestPhaseLagMs: Int? {
        primaryProcessor.currentSetReps.last(where: { $0.phaseLagMs != nil })?.phaseLagMs
    }

    var activeSensorsLabel: String {
        let whoopTag = (whoopPlacement == .bicep) ? "WHOOP Bíceps" : "WHOOP"
        if isDualWristActive {
            let combinedHz = 100 + max(watchSampleRateHz, 20)
            return "\(whoopTag) + Apple Watch (\(combinedHz) Hz · 12 ejes)"
        }
        if isWhoopActive { return "\(whoopTag) 100 Hz (6 ejes)" }
        if isWatchActive { return "Apple Watch \(max(watchSampleRateHz, 50)) Hz (6 ejes)" }
        return "Sensor en espera"
    }

    func configure(
        exerciseName: String,
        weightKg: Double,
        userBodyMassKg: Double = 75.0,
        whoopPlacement: WhoopEffectivePlacement = .wrist,
        whoopWristSide: WhoopWristSide = .left,
        aiProfile: VbtAiExerciseProfile? = nil
    ) {
        self.whoopPlacement = whoopPlacement
        self.whoopWristSide = whoopWristSide
        let pat = aiProfile?.pattern
        let axis = aiProfile?.dominantAxis ?? .auto
        let bw = aiProfile?.bodyweightFactor ?? 0.0
        whoopProcessor.configure(
            exerciseName: exerciseName,
            weightKg: weightKg,
            userBodyMassKg: userBodyMassKg,
            placementScale: whoopPlacement.vbtVelocityScale,
            patternOverride: pat,
            dominantAxis: axis,
            bodyweightFactor: bw
        )
        watchProcessor.configure(
            exerciseName: exerciseName,
            weightKg: weightKg,
            userBodyMassKg: userBodyMassKg,
            placementScale: 1.0,
            patternOverride: pat,
            dominantAxis: axis,
            bodyweightFactor: bw
        )
    }

    func setCountingArmed(_ armed: Bool) {
        whoopProcessor.isCountingArmed = armed
        watchProcessor.isCountingArmed = armed
    }

    func updateLiveHr(_ bpm: Int) {
        whoopProcessor.updateLiveHr(bpm)
        watchProcessor.updateLiveHr(bpm)
    }

    func resetSet(keepWaveHistory: Bool = false) {
        whoopProcessor.resetSetState(keepWaveHistory: keepWaveHistory)
        watchProcessor.resetSetState(keepWaveHistory: keepWaveHistory)
        recentWhoopReps.removeAll()
        recentWatchReps.removeAll()
    }

    func resetSession() {
        estimatedClockOffsetSec = nil
        lastWhoopSampleAt = 0
        lastWatchSampleAt = 0
        lastWhoopReceivedWallAt = 0
        lastWatchReceivedWallAt = 0
        resetSet(keepWaveHistory: false)
    }

    func ingestWhoopSamples(_ samples: [SingleWristVbtProcessor.InputSample]) -> (newRepCount: Int, shouldAutoClose: Bool) {
        guard !samples.isEmpty else { return (0, false) }
        lastWhoopReceivedWallAt = Date().timeIntervalSince1970
        var newReps = 0
        var autoClose = false
        for s in samples {
            lastWhoopSampleAt = max(lastWhoopSampleAt, s.timestampSec)
            let res = whoopProcessor.process(s)
            if let ev = res.completedRep {
                newReps += 1
                let idx = whoopProcessor.currentSetReps.count - 1
                recentWhoopReps.append((repIdx: idx, ts: ev.completedAtSec, paired: false))
                pairBiWristRepsIfMatched()
            }
            if res.shouldAutoCloseSet {
                autoClose = true
            }
        }
        return (newReps, autoClose)
    }

    func ingestWatchSamples(
        _ samples: [SingleWristVbtProcessor.InputSample],
        sampleRateHz: Int = 100
    ) -> (newRepCount: Int, shouldAutoClose: Bool) {
        guard !samples.isEmpty else { return (0, false) }
        lastWatchReceivedWallAt = Date().timeIntervalSince1970
        if sampleRateHz > 0 { watchSampleRateHz = sampleRateHz }
        var newReps = 0
        var autoClose = false
        let watchIsPrimary = !isWhoopActive
        for s in samples {
            lastWatchSampleAt = max(lastWatchSampleAt, s.timestampSec)
            let res = watchProcessor.process(s)
            if let ev = res.completedRep {
                if watchIsPrimary { newReps += 1 }
                recentWatchReps.append((velMs: ev.rep.concentricMeanVelMs, romCm: ev.rep.romCm, ts: ev.completedAtSec, paired: false))
                pairBiWristRepsIfMatched()
            }
            if watchIsPrimary && res.shouldAutoCloseSet {
                autoClose = true
            }
        }
        return (newReps, autoClose)
    }

    /// Pairs WHOOP 100 Hz and Apple Watch 100 Hz reps with learned millisecond RTC clock-offset calibration
    /// so we separate transport/RTC skew from genuine inter-limb fatigue lag (`phaseLagMs`).
    private func pairBiWristRepsIfMatched() {
        for wIdx in recentWatchReps.indices where !recentWatchReps[wIdx].paired {
            let wRep = recentWatchReps[wIdx]
            let offset = estimatedClockOffsetSec ?? 0.0
            let maxWindow = estimatedClockOffsetSec == nil ? 2.4 : 0.85

            let unpairedWhoopIndices = recentWhoopReps.indices.filter { !recentWhoopReps[$0].paired }
            guard let bestWhoopListIdx = unpairedWhoopIndices.min(by: {
                abs((recentWhoopReps[$0].ts + offset) - wRep.ts) < abs((recentWhoopReps[$1].ts + offset) - wRep.ts)
            }) else { continue }

            let match = recentWhoopReps[bestWhoopListIdx]
            let alignedDiffSec = wRep.ts - (match.ts + offset)
            guard abs(alignedDiffSec) <= maxWindow else { continue }

            let computedPhaseLagMs: Int
            if estimatedClockOffsetSec == nil {
                // Anchor initial RTC offset on Rep 1 (WHOOP RTC vs Watch NTP wall clock)
                let initialOffset = wRep.ts - match.ts
                if abs(initialOffset) <= 2.4 {
                    estimatedClockOffsetSec = initialOffset
                }
                computedPhaseLagMs = 0
            } else {
                // True millisecond inter-limb lag (+ = Watch finished after WHOOP)
                let rawLagMs = Int((alignedDiffSec * 1000.0).rounded())
                let clampedRaw = min(max(rawLagMs, -450), 450)
                // Anatomical convention: + = Right arm lagged behind Left arm; - = Left arm lagged behind Right arm
                computedPhaseLagMs = (whoopWristSide == .left) ? clampedRaw : -clampedRaw

                // Gently track tiny RTC quartz drift only when reps are symmetrical (< 8%)
                let whoopV = whoopProcessor.currentSetReps.indices.contains(match.repIdx)
                    ? whoopProcessor.currentSetReps[match.repIdx].concentricMeanVelMs : wRep.velMs
                let approxAsym = abs((wRep.velMs - whoopV) / max(wRep.velMs, whoopV, 0.05)) * 100.0
                if approxAsym < 8.0 && abs(alignedDiffSec) < 0.25 {
                    estimatedClockOffsetSec = offset + alignedDiffSec * 0.12
                }
            }

            whoopProcessor.attachBiWristReading(
                repIndex: match.repIdx,
                watchVelMs: wRep.velMs,
                watchRomCm: wRep.romCm,
                whoopWristSide: whoopWristSide,
                phaseLagMs: computedPhaseLagMs
            )
            recentWhoopReps[bestWhoopListIdx].paired = true
            recentWatchReps[wIdx].paired = true
        }
    }

    func closeCurrentSet(
        restBeforeSec: Int?,
        targetVelocityLossPct: Double? = nil,
        aiProfileNote: String? = nil
    ) -> (startedAtSec: Int64, endedAtSec: Int64, telemetry: VbtSetTelemetry)? {
        let label = activeSensorsLabel
        let out = primaryProcessor.buildTelemetrySnapshot(
            sensorsUsedLabel: label,
            restBeforeSec: restBeforeSec,
            whoopWristSide: whoopWristSide,
            targetVelocityLossPct: targetVelocityLossPct,
            aiProfileNote: aiProfileNote
        )
        resetSet(keepWaveHistory: true)
        return out
    }
}
