import Foundation

// MARK: - Exercise Motion Pattern & Profile

enum VbtExercisePattern: String, Equatable, Sendable {
    /// Starts with controlled lowering (eccentric) then pushes up (concentric): bench press, OHP, squat, dips.
    case pushFromTop
    /// Starts with pulling/lifting (concentric) then returns (eccentric): rows, pull-ups, deadlift, curls, lateral raises.
    case pullFromBottom

    static func infer(from exerciseName: String) -> VbtExercisePattern {
        let low = exerciseName.folding(options: .diacriticInsensitive, locale: .current).lowercased()
        if low.contains("remo") || low.contains("row") || low.contains("jalon") || low.contains("pulldown")
            || low.contains("dominada") || low.contains("pull up") || low.contains("pull-up")
            || low.contains("curl") || low.contains("bicep") || low.contains("peso muerto") || low.contains("deadlift")
            || low.contains("elevacion") || low.contains("lateral") || low.contains("face pull")
            || low.contains("hip thrust") || low.contains("encogimiento") || low.contains("shrug")
            || low.contains("clean") || low.contains("snatch") || low.contains("kettlebell") || low.contains("swing") {
            return .pullFromBottom
        }
        return .pushFromTop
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
        dominantSide: String?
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

        if let asym = avgAsymmetryPct {
            let absA = abs(asym)
            if absA >= 10.0, let side = dominantSide {
                parts.append(String(format: "Asimetría notable (%.0f %% más rápido lado %@)", absA, side.lowercased()))
            } else if absA <= 5.5 {
                parts.append(String(format: "Simetría bi-muñeca excelente (%.0f %%)", absA))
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
    private(set) var userBodyMassKg: Double = 75.0

    // Gravity unit vector estimate in sensor body frame
    private var gravX: Double = 0.0
    private var gravY: Double = 0.0
    private var gravZ: Double = 1.0
    private var gravityInitialized: Bool = false

    // Adaptive horizontal axis tracking (for seated cable/machine rows, polarity-locked per set!)
    private var horizAxisX: Double = 1.0
    private var horizAxisY: Double = 0.0
    private var horizAxisZ: Double = 0.0
    private var horizAxisLocked: Bool = false
    private var vertEnergyEma: Double = 0.05
    private var horizEnergyEma: Double = 0.02

    /// Arming toggle so the user can pause rep detection while walking between machines or loading plates
    /// while keeping 6-axis gravity estimation continuously aligned.
    var isCountingArmed: Bool = true
    /// Lever-arm kinematic scale (`1.0` wrist, `1.18` bicep sleeve via `cmd 84` auto-calibration).
    var placementVelocityScale: Double = 1.0

    // Filtered kinematics
    private var lastSampleTs: Double? = nil
    private var filtAccelMs2: Double = 0.0
    private var prevFiltAccelMs2: Double = 0.0
    private var velocityMs: Double = 0.0
    private var displacementCm: Double = 0.0
    private var stillnessSec: Double = 0.0
    private var jerkSum: Double = 0.0
    private var jerkCount: Int = 0

    // Rep state machine
    private(set) var currentPhase: StrengthRepPhase = .rest
    private var setStartTs: Double? = nil
    private var lastActiveMotionTs: Double? = nil
    private var phaseStartTs: Double = 0.0

    // In-progress rep accumulators
    private var repStartTs: Double? = nil
    private var hasSeenFirstHalf: Bool = false
    private var firstHalfKind: StrengthRepPhase = .rest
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

    func configure(exerciseName: String, weightKg: Double, userBodyMassKg: Double = 75.0, placementScale: Double = 1.0) {
        self.exerciseName = exerciseName
        self.weightKg = max(weightKg, 0.0)
        self.userBodyMassKg = max(userBodyMassKg, 40.0)
        self.pattern = VbtExercisePattern.infer(from: exerciseName)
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
        horizAxisLocked = false
        velocityMs = 0.0
        displacementCm = 0.0
        stillnessSec = 0.0
        jerkSum = 0.0
        jerkCount = 0
        resetRepAccumulators()
        currentSetReps.removeAll()
        savedSetWave.removeAll()
        setPeakHrBpm = 0
        setStartHrBpm = nil
        if !keepWaveHistory {
            liveWaveBuffer.removeAll()
            lastLiveWaveTs = 0.0
        }
    }

    private func resetRepAccumulators() {
        repStartTs = nil
        hasSeenFirstHalf = false
        firstHalfKind = .rest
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

        // 1. Update gravity estimate using complementary 6-axis filter (gyro propagation + accel correction)
        let accelMag = (s.ax * s.ax + s.ay * s.ay + s.az * s.az).squareRoot()
        if !gravityInitialized && accelMag > 0.4 {
            gravX = s.ax / accelMag
            gravY = s.ay / accelMag
            gravZ = s.az / accelMag
            gravityInitialized = true
        } else if gravityInitialized {
            let degToRad = Double.pi / 180.0
            let wx = s.gx * degToRad
            let wy = s.gy * degToRad
            let wz = s.gz * degToRad
            // Rotate gravity vector inversely by gyro delta: dg = -(w x g) * dt
            let dgx = -(wy * gravZ - wz * gravY) * dt
            let dgy = -(wz * gravX - wx * gravZ) * dt
            let dgz = -(wx * gravY - wy * gravX) * dt
            gravX += dgx
            gravY += dgy
            gravZ += dgz

            if accelMag > 0.72 && accelMag < 1.32 {
                let alpha = min(max(dt * 3.0, 0.015), 0.15)
                let nx = s.ax / accelMag
                let ny = s.ay / accelMag
                let nz = s.az / accelMag
                gravX = (1.0 - alpha) * gravX + alpha * nx
                gravY = (1.0 - alpha) * gravY + alpha * ny
                gravZ = (1.0 - alpha) * gravZ + alpha * nz
            }
            let gNorm = max((gravX * gravX + gravY * gravY + gravZ * gravZ).squareRoot(), 1e-6)
            gravX /= gNorm; gravY /= gNorm; gravZ /= gNorm
        }

        // 2. Gravity-free linear acceleration (g -> m/s^2)
        let linAx = s.ax - gravX
        let linAy = s.ay - gravY
        let linAz = s.az - gravZ

        // Vertical acceleration (positive upward = opposite gravity direction)
        let dotG = linAx * gravX + linAy * gravY + linAz * gravZ
        let vertG = -dotG

        // Horizontal residual acceleration (crucial for seated cable/machine horizontal rows!)
        let hx = linAx - dotG * gravX
        let hy = linAy - dotG * gravY
        let hz = linAz - dotG * gravZ
        let hMag = (hx * hx + hy * hy + hz * hz).squareRoot()

        let energyAlpha = min(dt * 1.6, 0.12)
        vertEnergyEma = (1.0 - energyAlpha) * vertEnergyEma + energyAlpha * abs(vertG)
        horizEnergyEma = (1.0 - energyAlpha) * horizEnergyEma + energyAlpha * hMag

        if hMag > 0.16 {
            if isCountingArmed && !horizAxisLocked && hMag > 0.22 {
                // Lock horizontal polarity to the very first strong armed pull/push impulse of the set
                // so seated cable rows NEVER invert concentric vs eccentric depending on body heading!
                let polaritySign: Double = (pattern == .pullFromBottom) ? 1.0 : -1.0
                horizAxisX = polaritySign * hx / hMag
                horizAxisY = polaritySign * hy / hMag
                horizAxisZ = polaritySign * hz / hMag
                horizAxisLocked = true
            } else {
                let proj = hx * horizAxisX + hy * horizAxisY + hz * horizAxisZ
                let sign = proj >= 0 ? 1.0 : -1.0
                let axAlpha = horizAxisLocked ? min(dt * 0.8, 0.04) : min(dt * 2.5, 0.15)
                horizAxisX = (1.0 - axAlpha) * horizAxisX + axAlpha * (sign * hx / hMag)
                horizAxisY = (1.0 - axAlpha) * horizAxisY + axAlpha * (sign * hy / hMag)
                horizAxisZ = (1.0 - axAlpha) * horizAxisZ + axAlpha * (sign * hz / hMag)
                let hNorm = max((horizAxisX * horizAxisX + horizAxisY * horizAxisY + horizAxisZ * horizAxisZ).squareRoot(), 1e-6)
                horizAxisX /= hNorm; horizAxisY /= hNorm; horizAxisZ /= hNorm
            }
        }

        let horizG = hx * horizAxisX + hy * horizAxisY + hz * horizAxisZ
        let useHorizontalDominant = horizEnergyEma > vertEnergyEma * 1.45 && horizEnergyEma > 0.12
        let activeAccelMs2 = (useHorizontalDominant ? horizG : vertG) * 9.80665 * placementVelocityScale

        // Low-pass filter (~5.5 Hz)
        let lpfAlpha = min(max(dt / (dt + 0.028), 0.08), 0.65)
        prevFiltAccelMs2 = filtAccelMs2
        filtAccelMs2 = filtAccelMs2 + lpfAlpha * (activeAccelMs2 - filtAccelMs2)

        // When disarmed (user walking / loading plates), keep gravity locked & live wave calm without counting phantom reps!
        guard isCountingArmed else {
            if currentSetReps.isEmpty {
                horizAxisLocked = false
            }
            velocityMs *= exp(-dt / 0.08)
            displacementCm *= exp(-dt / 0.15)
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

        let gyroMag = (s.gx * s.gx + s.gy * s.gy + s.gz * s.gz).squareRoot()
        let isStillNow = abs(filtAccelMs2) < 0.45 && gyroMag < 24.0
        if isStillNow {
            stillnessSec += dt
        } else {
            stillnessSec = 0.0
        }

        // 3. Velocity & displacement integration with Zero-Velocity Update (ZUPT)
        if stillnessSec >= 0.11 {
            velocityMs *= exp(-dt / 0.055)
            if abs(velocityMs) < 0.02 { velocityMs = 0.0 }
        } else {
            velocityMs = (velocityMs + filtAccelMs2 * dt) * exp(-dt / 1.9)
            velocityMs = min(max(velocityMs, -3.2), 3.2)
        }

        displacementCm += velocityMs * dt * 100.0
        if currentPhase == .rest && stillnessSec >= 0.25 {
            displacementCm *= exp(-dt / 0.25)
        }
        displacementCm = min(max(displacementCm, -140.0), 140.0)

        // Track high-frequency jerk while actively moving
        if !isStillNow && setStartTs != nil {
            let jerk = abs(filtAccelMs2 - prevFiltAccelMs2) / max(dt, 0.005)
            jerkSum += min(jerk, 180.0)
            jerkCount += 1
        }

        // 4. Phase segmentation & rep detection
        let velStartThreshold = 0.13 // m/s
        let velStopThreshold = 0.055 // m/s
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
        let expectedFirst: StrengthRepPhase = (pattern == .pullFromBottom) ? .concentric : .eccentric
        let expectedSecond: StrengthRepPhase = (pattern == .pullFromBottom) ? .eccentric : .concentric

        if signedPhase == .concentric || signedPhase == .eccentric {
            if setStartTs == nil {
                setStartTs = s.timestampSec
                displacementCm = 0.0
                minDispCm = 0.0
                maxDispCm = 0.0
            }
            lastActiveMotionTs = s.timestampSec

            if repStartTs == nil {
                if signedPhase == expectedFirst {
                    repStartTs = s.timestampSec
                    hasSeenFirstHalf = true
                    firstHalfKind = signedPhase
                    minDispCm = displacementCm
                    maxDispCm = displacementCm
                    phaseStartTs = s.timestampSec
                }
            } else {
                // Check for transition back to firstHalf after completing secondHalf -> finalize rep!
                let hadSecondHalf = (expectedSecond == .concentric ? conDurSec >= 0.20 : eccDurSec >= 0.20)
                if hasSeenFirstHalf && hadSecondHalf && signedPhase == expectedFirst {
                    if let ev = finalizeCurrentRep(at: s.timestampSec) {
                        completedRepEvent = ev
                    }
                    // Immediately start next rep in this same sample!
                    repStartTs = s.timestampSec
                    hasSeenFirstHalf = true
                    firstHalfKind = signedPhase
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

                if signedPhase == .concentric {
                    conDurSec += dt
                    let absV = abs(velocityMs)
                    conVelSum += absV
                    conVelCount += 1
                    conPeakVelMs = max(conPeakVelMs, absV)
                    conPeakAccelMs2 = max(conPeakAccelMs2, abs(filtAccelMs2))
                    let effMass = effectiveMovedMassKg()
                    let instPower = effMass * max(9.80665 + filtAccelMs2, 1.0) * absV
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
                // If user finished second half and rested cleanly for >= 0.35s, finalize last rep!
                let hadSecondHalf = (expectedSecond == .concentric ? conDurSec >= 0.20 : eccDurSec >= 0.20)
                if hasSeenFirstHalf && hadSecondHalf && stillnessSec >= 0.35 {
                    if let ev = finalizeCurrentRep(at: s.timestampSec) {
                        completedRepEvent = ev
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
        if weightKg >= 2.0 { return weightKg }
        // Bodyweight exercise fallback (~65% of body mass for pull-ups / dips / push-ups)
        return max(userBodyMassKg * 0.65, 35.0)
    }

    private func finalizeCurrentRep(at nowSec: Double) -> CompletedRepEvent? {
        defer { resetRepAccumulators() }
        guard let rStart = repStartTs else { return nil }
        let totalDur = nowSec - rStart
        let romCm = max(maxDispCm - minDispCm, 0.0)
        // Reject walking-gait arm swings & casual plate-loading jolts:
        // Genuine resistance reps last >= 0.70s with both concentric & eccentric phases >= 0.22s and >= 12 cm ROM (or >= 28 deg arc).
        guard totalDur >= 0.70 && totalDur <= 16.0 else { return nil }
        guard conDurSec >= 0.22 && eccDurSec >= 0.22 else { return nil }
        guard romCm >= 12.0 || repArcDeg >= 28.0 else { return nil }
        guard conVelCount > 0 else { return nil }

        let meanConVel = max(conVelSum / Double(conVelCount), 0.06)
        let peakConVel = max(conPeakVelMs, meanConVel)
        let effMass = effectiveMovedMassKg()
        let peakPower = effMass * max(9.80665 + conPeakAccelMs2, 9.80665) * peakConVel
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

    /// Attaches Phase 3 bi-wrist Watch velocity & ROM measurements to the matching rep index.
    func attachBiWristReading(repIndex: Int, watchVelMs: Double, watchRomCm: Double) {
        guard currentSetReps.indices.contains(repIndex) else { return }
        let leftV = max(currentSetReps[repIndex].concentricMeanVelMs, 0.05)
        let rightV = max(watchVelMs, 0.05)
        let asym = ((rightV - leftV) / max(rightV, leftV)) * 100.0
        currentSetReps[repIndex].watchPairedVelMs = (rightV * 100.0).rounded() / 100.0
        currentSetReps[repIndex].watchPairedRomCm = (watchRomCm * 10.0).rounded() / 10.0
        currentSetReps[repIndex].asymmetryPct = (asym * 10.0).rounded() / 10.0
    }

    /// Builds a complete persisted `VbtSetTelemetry` snapshot when closing the set.
    func buildTelemetrySnapshot(
        sensorsUsedLabel: String,
        restBeforeSec: Int?,
        hrrDropBpm: Int? = nil
    ) -> (startedAtSec: Int64, endedAtSec: Int64, telemetry: VbtSetTelemetry)? {
        guard !currentSetReps.isEmpty else { return nil }
        recomputeSetRelativeMetrics()

        let reps = currentSetReps
        let n = Double(reps.count)
        let meanVel = reps.map(\.concentricMeanVelMs).reduce(0, +) / n
        let peakVel = reps.map(\.concentricPeakVelMs).max() ?? meanVel
        let firstVel = reps.first?.concentricMeanVelMs ?? meanVel
        let lastVel = reps.last?.concentricMeanVelMs ?? meanVel
        let bestVel = max(reps.map(\.concentricMeanVelMs).max() ?? meanVel, 0.05)
        let vLoss = max(((bestVel - lastVel) / bestVel) * 100.0, 0.0)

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

        // Phase 3 Bi-wrist aggregate
        let pairedReps = reps.filter { $0.asymmetryPct != nil && $0.watchPairedVelMs != nil }
        let dualUsed = !pairedReps.isEmpty
        var avgAsym: Double? = nil
        var dominantSide: String? = nil
        var leftVelMean: Double? = nil
        var rightVelMean: Double? = nil
        var leftRomMean: Double? = nil
        var rightRomMean: Double? = nil
        if dualUsed {
            let pCount = Double(pairedReps.count)
            let aMean = pairedReps.compactMap(\.asymmetryPct).reduce(0, +) / pCount
            avgAsym = (aMean * 10.0).rounded() / 10.0
            if abs(aMean) <= 5.5 {
                dominantSide = "Equilibrado"
            } else {
                dominantSide = aMean > 0 ? "Derecha" : "Izquierda"
            }
            leftVelMean = ((pairedReps.map(\.concentricMeanVelMs).reduce(0, +) / pCount) * 100.0).rounded() / 100.0
            rightVelMean = ((pairedReps.compactMap(\.watchPairedVelMs).reduce(0, +) / pCount) * 100.0).rounded() / 100.0
            leftRomMean = ((pairedReps.map(\.romCm).reduce(0, +) / pCount) * 10.0).rounded() / 10.0
            rightRomMean = ((pairedReps.compactMap(\.watchPairedRomCm).reduce(0, +) / pCount) * 10.0).rounded() / 10.0
        }

        let summary = VbtSetInterpreter.buildSummary(
            stimulus: stimulus,
            velocityLossPct: vLoss,
            avgDepthPct: avgDepthPct,
            partialRepsCount: partials,
            avgEccentricSec: eccTut / n,
            bounceCount: bounceCount,
            avgAsymmetryPct: avgAsym,
            dominantSide: dominantSide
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
            reps: reps,
            waveSamples: savedSetWave
        )

        return (Int64(startSec.rounded()), Int64(nowSec.rounded()), telemetry)
    }
}

// MARK: - Phase 3 Dual-Wrist Coordinator (WHOOP 4.0 Left + Apple Watch Right = 12 Axes)

final class DualWristVbtCoordinator {
    let whoopProcessor = SingleWristVbtProcessor()
    let watchProcessor = SingleWristVbtProcessor()

    private(set) var lastWhoopSampleAt: Double = 0
    private(set) var lastWatchSampleAt: Double = 0
    private var lastWhoopReceivedWallAt: Double = 0
    private var lastWatchReceivedWallAt: Double = 0
    private var recentWhoopReps: [(repIdx: Int, ts: Double)] = []
    private var recentWatchReps: [(velMs: Double, romCm: Double, ts: Double, paired: Bool)] = []

    var isWhoopActive: Bool {
        lastWhoopReceivedWallAt > 0 && (Date().timeIntervalSince1970 - lastWhoopReceivedWallAt < 5.0)
    }

    var isWatchActive: Bool {
        lastWatchReceivedWallAt > 0 && (Date().timeIntervalSince1970 - lastWatchReceivedWallAt < 5.0)
    }

    var isDualWristActive: Bool {
        isWhoopActive && isWatchActive
    }

    /// Uses WHOOP 4.0 (100 Hz) as primary whenever present; seamlessly falls back to Apple Watch when WHOOP isn't streaming!
    var primaryProcessor: SingleWristVbtProcessor {
        if lastWhoopReceivedWallAt > 0 && (Date().timeIntervalSince1970 - lastWhoopReceivedWallAt < 6.0 || lastWatchReceivedWallAt == 0) {
            return whoopProcessor
        }
        return watchProcessor
    }

    var whoopPlacement: WhoopEffectivePlacement = .wrist

    var activeSensorsLabel: String {
        let whoopTag = (whoopPlacement == .bicep) ? "WHOOP Bíceps" : "WHOOP"
        if isDualWristActive { return "\(whoopTag) + Apple Watch (12 ejes)" }
        if isWhoopActive { return "\(whoopTag) 100 Hz (6 ejes)" }
        if isWatchActive { return "Apple Watch 50 Hz (6 ejes)" }
        return "Sensor en espera"
    }

    func configure(exerciseName: String, weightKg: Double, userBodyMassKg: Double = 75.0, whoopPlacement: WhoopEffectivePlacement = .wrist) {
        self.whoopPlacement = whoopPlacement
        whoopProcessor.configure(
            exerciseName: exerciseName,
            weightKg: weightKg,
            userBodyMassKg: userBodyMassKg,
            placementScale: whoopPlacement.vbtVelocityScale
        )
        watchProcessor.configure(
            exerciseName: exerciseName,
            weightKg: weightKg,
            userBodyMassKg: userBodyMassKg,
            placementScale: 1.0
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
                recentWhoopReps.append((repIdx: idx, ts: ev.completedAtSec))
                pairBiWristRepsIfMatched()
            }
            if res.shouldAutoCloseSet {
                autoClose = true
            }
        }
        return (newReps, autoClose)
    }

    func ingestWatchSamples(_ samples: [SingleWristVbtProcessor.InputSample]) -> (newRepCount: Int, shouldAutoClose: Bool) {
        guard !samples.isEmpty else { return (0, false) }
        lastWatchReceivedWallAt = Date().timeIntervalSince1970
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

    private func pairBiWristRepsIfMatched() {
        for wIdx in recentWatchReps.indices where !recentWatchReps[wIdx].paired {
            let wRep = recentWatchReps[wIdx]
            if let match = recentWhoopReps.min(by: { abs($0.ts - wRep.ts) < abs($1.ts - wRep.ts) }),
               abs(match.ts - wRep.ts) <= 1.4 {
                whoopProcessor.attachBiWristReading(
                    repIndex: match.repIdx,
                    watchVelMs: wRep.velMs,
                    watchRomCm: wRep.romCm
                )
                recentWatchReps[wIdx].paired = true
            }
        }
    }

    func closeCurrentSet(restBeforeSec: Int?) -> (startedAtSec: Int64, endedAtSec: Int64, telemetry: VbtSetTelemetry)? {
        let label = activeSensorsLabel
        let out = primaryProcessor.buildTelemetrySnapshot(sensorsUsedLabel: label, restBeforeSec: restBeforeSec)
        resetSet(keepWaveHistory: true)
        return out
    }
}
