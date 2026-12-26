import Foundation
import SwiftUI
import AppleWatchReader

struct PersonalizedPhysiologyNorms: Equatable {
    // 1. Anthropometry & Body Composition (Height + Weight + Age + Sex)
    let bmi: Double
    let bmiOptimalLow: Double
    let bmiOptimalHigh: Double
    let bmiStatusLabel: String
    let healthyWeightLowKg: Double
    let healthyWeightHighKg: Double
    let optimalBodyFatLowPct: Double
    let optimalBodyFatHighPct: Double
    let optimalLeanMassLowPct: Double
    let optimalLeanMassHighPct: Double

    // 2. Cardiopulmonary & Autonomic Vitals (Age + Sex + Height + BMI)
    let maxHrBpm: Int
    let bmrKcal: Int
    let hrvLowMs: Double
    let hrvHighMs: Double
    let hrvExpectedMs: Double
    let rhrLowBpm: Double
    let rhrHighBpm: Double
    let restingHrExpected: Double
    let respLowRpm: Double
    let respHighRpm: Double
    let spo2LowPct: Double
    let spo2HighPct: Double
    let wristTempLowC: Double
    let wristTempHighC: Double
    let vo2GoodThreshold: Double
    let vo2ExcellentThreshold: Double
    let hrrGoodThresholdBpm: Int
    let vo2CohortSubtitle: String

    // 3. Sleep & Longevity Movement (NSF / AASM Age & Sex Bands)
    let sleepLowHours: Double
    let sleepHighHours: Double
    let sleepTargetHours: Double
    let deepTargetPct: Double
    let remTargetPct: Double
    let dailyStepsGoal: Int
    let weeklyZone23GoalMin: Int
    let weeklyZone45GoalMin: Int
    let weeklyStrengthGoalMin: Int

    // 4. Metabolism, Macros, Hydration & Caffeine (IOM / EFSA / NIH)
    let maintenanceCaloriesKcal: Int
    let proteinGoalG: Int
    let fatGoalG: Int
    let carbsGoalG: Int
    let fiberGoalG: Int
    let hydrationGoalLiters: Double
    let caffeineLimitMg: Double
}

struct LabBiomarkerAgeImpact: Identifiable, Equatable {
    let id: String
    let biomarker: LabBiomarkerItem
    let deltaYears: Double // negative = resta edad biológica, positive = suma edad biológica
}

struct BiologicalAgeEvaluation: Equatable {
    let chronoAgeYears: Double
    let bioAgeYears: Double
    let deltaYears: Double // negative = biologically younger than chronological age
    let sleepDelta: Double
    let activityDelta: Double
    let fitnessDelta: Double
    let vo2Delta: Double
    let rhrDelta: Double
    let autonomicDelta: Double
    let bodyDelta: Double
    let bloodLabsDelta: Double
    let labImpacts: [LabBiomarkerAgeImpact]
    let hasSleep: Bool
    let hasActivity: Bool
    let hasVo2: Bool
    let hasRhr: Bool
    let hasHrv: Bool
    let hasBody: Bool
    let hasBloodLabs: Bool
    var sleepConsistencyDelta: Double = 0.0
    var weeklyZonesDelta: Double = 0.0
    var weeklyStrengthDelta: Double = 0.0
    var hasSleepConsistency: Bool = false
    var hasWeeklyZones: Bool = false
    var hasWeeklyStrength: Bool = false
}

struct PersonalBaselineStats: Equatable {
    let mean: Double
    let sigma: Double
    let count: Int
}

enum VitalRangeSeverity: String {
    case optimalExcellent
    case normal
    case borderlineWarning
    case alertOutOfRange
    case noData
}

struct VitalEvaluation {
    let statusLabel: String
    let normalizedPosition: Double
    let severity: VitalRangeSeverity
    let isAboveBand: Bool
    let isBelowBand: Bool
}

struct DailyStrainBreakdown: Equatable {
    let strain21: Double
    let strainPct: Int
    let workoutsPctPoints: Int
    let zonesPctPoints: Int
    let passivePctPoints: Int
    let nonWorkoutKcal: Int
    let activeZoneMinutes: Int
}

enum WhoopPhysiologyEngine {

    static func computeMaxHeartRate(profile: UserPhysiologyProfile, observedPeakBpm: Int = 0) -> Int {
        let age = profile.effectiveAgeYears
        let tanaka = Int((208.0 - 0.7 * age).rounded())
        return min(max(max(tanaka, observedPeakBpm), 125), 225)
    }

    /// Auto-calibrates true physiological `FCmáx` from the last 90 days of real workouts (HR samples + peaks),
    /// rejecting single-sample optical PPG spikes by taking the 2nd-highest beat per session and requiring either
    /// >= 2 independent workout peaks or >= 6 sustained high-intensity samples within 4 bpm of peak.
    /// Returns 0 when no verified sustained peak exceeds the Tanaka baseline.
    static func computeObservedPeakHrBpm(
        history: [RealBiometricDaySummary],
        profile: UserPhysiologyProfile
    ) -> Int {
        let age = profile.effectiveAgeYears
        let tanaka = Int((208.0 - 0.7 * age).rounded())
        let ceiling = min(tanaka + 22, 222)
        let candidateFloor = max(tanaka - 4, 130)

        var sessionPeaks: [Int] = []
        var sustainedMultiBeatPeak = 0

        for day in history {
            for wk in day.workouts {
                if let samples = wk.hrSamples, samples.count >= 6 {
                    let valid = samples
                        .map { Int($0.value.rounded()) }
                        .filter { $0 >= candidateFloor && $0 <= ceiling }
                        .sorted(by: >)
                    guard valid.count >= 2 else { continue }
                    // 2nd highest beat rejects isolated 1-sample PPG optical jump
                    let robustPeak = valid[1]
                    sessionPeaks.append(robustPeak)
                    // Sustained confirmation: >= 6 samples within 4 bpm of robustPeak in one intense session
                    let sustainedCount = valid.filter { $0 >= robustPeak - 4 }.count
                    if sustainedCount >= 6 {
                        sustainedMultiBeatPeak = max(sustainedMultiBeatPeak, robustPeak)
                    }
                } else if wk.avgHrBpm >= candidateFloor && wk.avgHrBpm <= ceiling && wk.durationMin >= 12 {
                    sessionPeaks.append(wk.avgHrBpm)
                }
            }
        }

        let sortedPeaks = sessionPeaks.sorted(by: >)
        // Prefer 2nd-highest independent session peak when >= 2 intense sessions exist, or sustained single-session peak
        let verifiedPeak: Int = {
            let twoSessionPeak = sortedPeaks.count >= 2 ? sortedPeaks[1] : 0
            return max(twoSessionPeak, sustainedMultiBeatPeak)
        }()
        return verifiedPeak > tanaka ? min(verifiedPeak, ceiling) : 0
    }

    /// Mifflin-St Jeor Resting Metabolic Rate (modern clinical standard, superior accuracy over 1919 Harris-Benedict).
    static func computeBmrKcalPerDay(profile: UserPhysiologyProfile) -> Int {
        let w = min(max(profile.weightKg, 32.0), 220.0)
        let h = min(max(profile.heightCm, 130.0), 225.0)
        let a = profile.effectiveAgeYears
        let base = 10.0 * w + 6.25 * h - 5.0 * a
        let bmr: Double
        switch profile.sex {
        case .male: bmr = base + 5.0
        case .female: bmr = base - 161.0
        case .nonBinary: bmr = base - 78.0
        }
        return max(Int(bmr.rounded()), 1000)
    }

    /// Calibrated daily BMR & TDEE blending real HealthKit `basalKcal` + trailing `activeKcal` median
    /// with Mifflin-St Jeor safety bounds (rejects incomplete watch-off days so calorie goals never crash!).
    static func computeCalibratedMaintenanceKcal(
        profile: UserPhysiologyProfile,
        recentHistory: [RealBiometricDaySummary]
    ) -> (bmrKcal: Int, maintenanceKcal: Int, usedRealBasal: Bool) {
        let mifflinBmr = Double(computeBmrKcalPerDay(profile: profile))
        let norms = computePersonalizedNorms(profile: profile)
        let fallbackMaint = norms.maintenanceCaloriesKcal

        // Filter strictly complete HealthKit basal energy days within physiological [0.78..1.28] x Mifflin-St Jeor
        let loBasal = mifflinBmr * 0.78
        let hiBasal = mifflinBmr * 1.28
        let validBasals: [Double] = recentHistory.compactMap { day in
            guard let b = day.basalKcal else { return nil }
            let bd = Double(b)
            return (loBasal...hiBasal).contains(bd) ? bd : nil
        }

        let calibratedBmr: Double
        let usedRealBasal: Bool
        if validBasals.count >= 3, let medBasal = robustMedian(validBasals) {
            // Smooth trust blend: 50% at 3 days -> 85% at 7+ days
            let maturity = min(max(Double(validBasals.count - 3) / 4.0, 0.0), 1.0)
            let wReal = 0.50 + 0.35 * maturity
            calibratedBmr = mifflinBmr * (1.0 - wReal) + medBasal * wReal
            usedRealBasal = true
        } else {
            calibratedBmr = mifflinBmr
            usedRealBasal = false
        }

        // Trailing active energy median from completed days (100...3200 kcal)
        let validActives: [Double] = recentHistory.compactMap { day in
            guard let a = day.activeKcal else { return nil }
            let ad = Double(a)
            return (100.0...3200.0).contains(ad) ? ad : nil
        }

        let maintenance: Int
        if validActives.count >= 3, let medActive = robustMedian(validActives) {
            let maturity = min(max(Double(validActives.count - 3) / 4.0, 0.0), 1.0)
            let wAct = 0.45 + 0.40 * maturity
            let theoreticalActive = max(Double(fallbackMaint) - mifflinBmr, 250.0)
            let blendedActive = theoreticalActive * (1.0 - wAct) + medActive * wAct
            maintenance = min(max(Int((calibratedBmr + blendedActive).rounded()), 1300), 4800)
        } else if usedRealBasal {
            let ratio = Double(fallbackMaint) / max(mifflinBmr, 1000.0)
            maintenance = min(max(Int((calibratedBmr * ratio).rounded()), 1300), 4800)
        } else {
            maintenance = fallbackMaint
        }

        return (Int(calibratedBmr.rounded()), maintenance, usedRealBasal)
    }

    // Unified rolling baseline priors across AppleHealthExportImporter, HealthKitReader & ImprovingStore
    static let baselinePopulationHrvSigma = 0.24
    static let baselineFloorHrvSigma = 0.14
    static let baselinePopulationRhrSigma = 3.8
    static let baselineFloorRhrSigma = 1.9
    static let baselinePopulationRespSigma = 0.9
    static let baselineFloorRespSigma = 0.45

    /// Robust median helper (e.g., for 30-day wrist temperature baseline resistant to multi-day fevers).
    static func robustMedian(_ values: [Double]) -> Double? {
        let valid = values.filter(\.isFinite).sorted()
        guard !valid.isEmpty else { return nil }
        return valid.count % 2 == 1
            ? valid[valid.count / 2]
            : (valid[valid.count / 2 - 1] + valid[valid.count / 2]) / 2.0
    }

    // MARK: - Welch's Two-Sample t-Test for Diario Habit Causal Significance (Detrended Rolling Baseline Deviations)

    struct JournalWelchResult: Equatable, Sendable {
        let meanDifference: Double
        let tStatistic: Double
        let degreesOfFreedom: Double
        let pValue: Double
        let cohensD: Double
        let isSignificant95: Bool
        let confidenceBadge: String
    }

    /// Evaluates unequal-variance Welch's two-sample t-test with exact Student-t p-value (incomplete beta continued fraction)
    /// and Cohen's d effect size so Diario habit impacts separate true physiological signals from random day-to-day noise!
    static func computeWelchTTest(yesValues: [Double], noValues: [Double]) -> JournalWelchResult? {
        let n1 = yesValues.count
        let n2 = noValues.count
        guard n1 >= 2, n2 >= 2 else { return nil }

        let m1 = yesValues.reduce(0.0, +) / Double(n1)
        let m2 = noValues.reduce(0.0, +) / Double(n2)
        let diff = m1 - m2

        let v1Raw = yesValues.reduce(0.0) { $0 + ($1 - m1) * ($1 - m1) } / Double(n1 - 1)
        let v2Raw = noValues.reduce(0.0) { $0 + ($1 - m2) * ($1 - m2) } / Double(n2 - 1)
        // Small floor variance prevents degenerate division by zero on constant synthetic arrays
        let v1 = max(v1Raw, 0.25)
        let v2 = max(v2Raw, 0.25)

        let se1 = v1 / Double(n1)
        let se2 = v2 / Double(n2)
        let seSum = se1 + se2
        let tStat = diff / sqrt(seSum)

        // Welch-Satterthwaite degrees of freedom
        let dfNum = seSum * seSum
        let dfDen = (se1 * se1) / Double(n1 - 1) + (se2 * se2) / Double(n2 - 1)
        let df = max(dfNum / max(dfDen, 1e-12), 1.0)

        let pVal = studentTTwoTailedPValue(absT: abs(tStat), df: df)
        let pooledSd = sqrt((v1 + v2) / 2.0)
        let dVal = diff / max(pooledSd, 0.5)
        let sig95 = pVal < 0.05 && n1 >= 5 && n2 >= 5

        let badge: String
        if sig95 {
            badge = pVal < 0.01 ? "Muy fiable (p < 0,01)" : "Significativo (p < 0,05)"
        } else if pVal < 0.15 && n1 >= 4 && n2 >= 4 {
            badge = "Tendencia (p ≈ \(String(format: "%.2f", locale: Locale(identifier: "es_ES"), pVal)))"
        } else {
            badge = "Ruido estadístico"
        }

        return JournalWelchResult(
            meanDifference: diff,
            tStatistic: tStat,
            degreesOfFreedom: df,
            pValue: pVal,
            cohensD: dVal,
            isSignificant95: sig95,
            confidenceBadge: badge
        )
    }

    static func studentTTwoTailedPValue(absT: Double, df: Double) -> Double {
        guard absT.isFinite, df.isFinite, df > 0 else { return 1.0 }
        if absT <= 1e-9 { return 1.0 }
        let x = df / (df + absT * absT)
        return min(max(regularizedIncompleteBeta(x: x, a: df / 2.0, b: 0.5), 0.0), 1.0)
    }

    private static func logGamma(_ z: Double) -> Double {
        // Pure-Swift Lanczos approximation (g = 7, 9 terms; < 1e-12 error for all z > 0).
        // Avoids Apple Darwin's `lgamma(_:) -> (Double, Int)` tuple overload ambiguity in Swift.
        let coeffs: [Double] = [
            0.99999999999980993,
            676.5203681218851,
            -1259.1392167224028,
            771.32342877765313,
            -176.61502916214059,
            12.507343278686905,
            -0.13857109526572012,
            9.9843695780195716e-6,
            1.5056327351493116e-7
        ]
        if z < 0.5 {
            return log(Double.pi / sin(Double.pi * z)) - logGamma(1.0 - z)
        }
        let zm1 = z - 1.0
        var acc = coeffs[0]
        for idx in 1..<coeffs.count {
            acc += coeffs[idx] / (zm1 + Double(idx))
        }
        let t = zm1 + 7.5
        return 0.5 * log(2.0 * Double.pi) + (zm1 + 0.5) * log(t) - t + log(acc)
    }

    private static func regularizedIncompleteBeta(x: Double, a: Double, b: Double) -> Double {
        if x <= 0.0 { return 0.0 }
        if x >= 1.0 { return 1.0 }
        let logBt = logGamma(a + b) - logGamma(a) - logGamma(b) + a * log(x) + b * log(1.0 - x)
        let bt = exp(logBt)
        if x < (a + 1.0) / (a + b + 2.0) {
            return bt * betaContinuedFraction(x: x, a: a, b: b) / a
        } else {
            return 1.0 - bt * betaContinuedFraction(x: 1.0 - x, a: b, b: a) / b
        }
    }

    private static func betaContinuedFraction(x: Double, a: Double, b: Double) -> Double {
        let eps = 3.0e-9
        let fpMin = 1.0e-30
        let qab = a + b
        let qap = a + 1.0
        let qam = a - 1.0
        var c = 1.0
        var d = 1.0 - qab * x / qap
        if abs(d) < fpMin { d = fpMin }
        d = 1.0 / d
        var h = d
        for m in 1...120 {
            let dm = Double(m)
            let m2 = 2.0 * dm
            var aa = dm * (b - dm) * x / ((qam + m2) * (a + m2))
            d = 1.0 + aa * d
            if abs(d) < fpMin { d = fpMin }
            c = 1.0 + aa / c
            if abs(c) < fpMin { c = fpMin }
            d = 1.0 / d
            h *= d * c
            aa = -(a + dm) * (qab + dm) * x / ((a + m2) * (qap + m2))
            d = 1.0 + aa * d
            if abs(d) < fpMin { d = fpMin }
            c = 1.0 + aa / c
            if abs(c) < fpMin { c = fpMin }
            d = 1.0 / d
            let del = d * c
            h *= del
            if abs(del - 1.0) < eps { break }
        }
        return h
    }

    /// Decays carried sleep debt cleanly across unrecorded/watch-off days so debt never freezes across multi-day gaps.
    static func decaySleepDebtAcrossUnrecordedDays(previousDebtMinutes: Double, missedDays: Int = 1) -> Double {
        guard previousDebtMinutes > 0, missedDays > 0 else { return max(previousDebtMinutes, 0.0) }
        return max(0.0, previousDebtMinutes * pow(0.72, Double(min(missedDays, 14))))
    }

    /// Computes awake-only mean stress score (excluding sleeping hours so 8h of sleep never artificially depresses daytime stress).
    /// By default excludes active exercise segments (`isWorkout == true`) from the resting daily autonomic baseline
    /// while falling back to all awake samples if only exercise readings exist.
    static func computeAwakeDailyStressScore(
        stressSamples5m: [TimedBiometricPoint],
        sleepStartEpoch: Int64?,
        sleepEndEpoch: Int64?,
        includeWorkoutSamples: Bool = false
    ) -> Int? {
        guard !stressSamples5m.isEmpty else { return nil }
        let awake: [TimedBiometricPoint]
        if let s = sleepStartEpoch, let e = sleepEndEpoch, e > s {
            let filtered = stressSamples5m.filter { pt in
                guard let ep = pt.epochSec else { return true }
                return ep < s || ep > e
            }
            awake = filtered.isEmpty ? stressSamples5m : filtered
        } else {
            awake = stressSamples5m
        }
        let pool: [TimedBiometricPoint]
        if includeWorkoutSamples {
            pool = awake
        } else {
            let nonWorkout = awake.filter { $0.isWorkout != true }
            pool = nonWorkout.isEmpty ? awake : nonWorkout
        }
        let mean = pool.map(\.value).reduce(0.0, +) / Double(pool.count)
        return min(max(Int(mean.rounded()), 1), 99)
    }

    /// Cumulative rolling 7-day weighted sleep debt (minutes) with exponential daily carry-over (0.72 decay)
    /// and automatic nap credit so consecutive short nights accumulate realistic debt and good nights/naps pay it back smoothly!
    static func updateCumulativeSleepDebt(
        previousDebtMinutes: Double,
        asleepMinutes: Int,
        targetMinutes: Double,
        napMinutes: Int = 0
    ) -> Int {
        let effectiveSleep = Double(asleepMinutes + max(napMinutes, 0))
        let nightlyDiff = targetMinutes - effectiveSleep // >0 deficit, <0 surplus payback
        let decayedPrev = max(0.0, previousDebtMinutes) * 0.72
        let updated: Double
        if nightlyDiff >= 0 {
            updated = min(decayedPrev + nightlyDiff, 360.0)
        } else {
            // Surplus sleep/naps pay down existing debt at 0.85x efficiency (never builds infinite sleep credit)
            updated = max(0.0, decayedPrev + nightlyDiff * 0.85)
        }
        return Int(updated.rounded())
    }

    /// Continuous method-calibrated Sleep Need breakdown (WHOOP Sleep Planner vs Bevel Sleep Needed):
    /// - Continuous Strain-to-Sleep curve (replaces 3-step staircase)
    /// - Method-specific Sleep Debt amortization (WHOOP 100% up to 120m vs Bevel 38% amortized up to 60m)
    /// - Automatic HealthKit + manual Nap credit deduction
    static func computeDynamicSleepNeed(
        baseTargetMinutes: Int,
        accumulatedDebtMinutes: Int,
        strain21: Double,
        strainPct: Int,
        napCreditMinutes: Int,
        method: HRVCalculationMethod = .bevel,
        goalPct: Int = 100
    ) -> (baseMin: Int, debtMin: Int, strainExtraMin: Int, napCreditMin: Int, goalPct: Int, totalMin: Int) {
        let baseMin = max(baseTargetMinutes, 360)
        let rawDebt = max(accumulatedDebtMinutes, 0)
        let appliedDebt: Int = {
            switch method {
            case .whoop:
                return min(rawDebt, 120)
            case .bevel:
                return min(Int((Double(rawDebt) * method.sleepDebtAmortizationFactor).rounded()), 60)
            case .appleHealth:
                return min(Int((Double(rawDebt) * method.sleepDebtAmortizationFactor).rounded()), 75)
            }
        }()

        let strainExtra: Int = {
            if method == .whoop {
                let extra = max(0.0, (strain21 - 7.5) * 6.2)
                return min(Int(extra.rounded()), 75)
            } else {
                let extra = max(0.0, (Double(strainPct) - 30.0) * 0.72)
                return min(Int(extra.rounded()), 65)
            }
        }()

        let napCredit = min(max(napCreditMinutes, 0), 120)
        let fullNeed = max(baseMin + appliedDebt + strainExtra - napCredit, 300)
        let pct = min(max(goalPct, 70), 100)
        let scaledNeed = max(Int((Double(fullNeed) * Double(pct) / 100.0).rounded()), 300)
        return (baseMin, appliedDebt, strainExtra, napCredit, pct, scaledNeed)
    }

    /// WHOOP Sleep Performance % = actual asleep minutes / dynamic Sleep Need (capped 5...100%).
    static func computeWhoopSleepPerformancePercent(asleepMinutes: Int, sleepNeedMinutes: Int) -> Int {
        guard asleepMinutes > 0 else { return 0 }
        let ratio = Double(asleepMinutes) / Double(max(sleepNeedMinutes, 300)) * 100.0
        return min(max(Int(ratio.rounded()), 5), 100)
    }

    /// Master clinical & sports-physiology personalization engine (exact parity with Android `WhoopPhysiologyEngine.kt`).
    /// Computes every optimal range, vital band, sleep duration/architecture target, VO2/HRR cohort,
    /// macro/hydration/caffeine target, and movement goal from `(birthDate/age, sex, heightCm, weightKg)`.
    static func computePersonalizedNorms(profile: UserPhysiologyProfile, observedPeakHrBpm: Int = 0) -> PersonalizedPhysiologyNorms {
        let r1 = AppleHealthExportImporter.round1
        let age = min(max(profile.effectiveAgeYears, 13.0), 95.0)
        let weight = min(max(profile.weightKg, 32.0), 220.0)
        let heightCm = min(max(profile.heightCm, 130.0), 225.0)
        let heightM = heightCm / 100.0
        let isFemale = profile.sex == .female
        let isMale = profile.sex == .male
        let isTeen = age < 18.0
        let isSenior = age >= 65.0

        // 1. BMI & Healthy Weight Range by Height & Age (WHO + geriatric lean-mass buffer)
        let bmi = r1(weight / (heightM * heightM))
        let (bmiOptLow, bmiOptHigh): (Double, Double) = {
            if isTeen { return (17.5, 23.5) }
            if isSenior { return (21.0, 27.0) }
            return (18.5, 24.9)
        }()
        let healthyWeightLow = r1(bmiOptLow * heightM * heightM)
        let healthyWeightHigh = r1(bmiOptHigh * heightM * heightM)
        let bmiStatus: String = {
            if bmi < bmiOptLow { return "Por debajo del rango" }
            if bmi <= bmiOptHigh { return "Peso óptimo" }
            if bmi <= bmiOptHigh + 4.5 { return "Por encima del rango" }
            return "Peso elevado"
        }()

        // Optimal Body Fat % & Lean Mass % (ACE / Gallagher norms by Sex & Age decade)
        let (bfLow, bfHigh): (Double, Double) = {
            switch profile.sex {
            case .male:
                if age < 20.0 { return (8.0, 17.0) }
                if age < 40.0 { return (10.0, 19.0) }
                if age < 60.0 { return (11.0, 21.0) }
                return (13.0, 24.0)
            case .female:
                if age < 20.0 { return (16.0, 25.0) }
                if age < 40.0 { return (18.0, 27.0) }
                if age < 60.0 { return (20.0, 30.0) }
                return (22.0, 33.0)
            case .nonBinary:
                if age < 20.0 { return (12.0, 21.0) }
                if age < 40.0 { return (14.0, 23.0) }
                if age < 60.0 { return (15.5, 25.5) }
                return (17.5, 28.5)
            }
        }()
        let leanLow = r1(100.0 - bfHigh)
        let leanHigh = r1(100.0 - bfLow)

        // 2. Autonomic & Cardiopulmonary Vitals (HRV RMSSD, RHR, RR, SpO2, Skin Temp)
        let maxHr = computeMaxHeartRate(profile: profile, observedPeakBpm: observedPeakHrBpm)

        // HRV RMSSD decays exponentially with age (Nunan / Shaffer & Ginsberg / WHOOP norms),
        // slightly higher in young adult women (Koenig & Thayer 2016), dampened at high BMI
        let hrvAgeBase = 88.0 * exp(-0.022 * max(0.0, age - 18.0))
        let hrvSexAdj = (isFemale && age < 52.0) ? 2.5 : 0.0
        let hrvBmiAdj = bmi > 26.5 ? -min((bmi - 26.5) * 0.85, 9.0) : 0.0
        let hrvExpected = r1(min(max(hrvAgeBase + hrvSexAdj + hrvBmiAdj, 22.0), 105.0))
        let hrvHalfBand = max(6.5, hrvExpected * 0.22)
        let hrvLow = r1(max(hrvExpected - hrvHalfBand, 15.0))
        let hrvHigh = r1(min(hrvExpected + hrvHalfBand, 135.0))

        // Resting HR: sex stroke-volume offset (+3.5 bpm female), gentle age drift, height & BMI effects
        let rhrSexBase: Double = switch profile.sex {
        case .male: 54.0
        case .female: 57.5
        case .nonBinary: 55.8
        }
        let rhrAgeAdj = max(0.0, age - 24.0) * 0.11
        let rhrHeightAdj = -min(max((heightCm - 172.0) * 0.08, -2.2), 2.2)
        let rhrBmiAdj = bmi > 25.0 ? min((bmi - 25.0) * 0.45, 6.5) : 0.0
        let rhrExpected = r1(min(max(rhrSexBase + rhrAgeAdj + rhrHeightAdj + rhrBmiAdj, 46.0), 74.0))
        let rhrLow = r1(max(rhrExpected - 5.5, 40.0))
        let rhrHigh = r1(min(rhrExpected + 6.5, 84.0))

        // Nocturnal Respiratory Rate: slightly lower in taller frames (larger vital capacity)
        let rrBase = 14.5
            + (isFemale ? 0.4 : 0.0)
            + (isTeen ? 0.5 : 0.0)
            + (isSenior ? 0.5 : 0.0)
            - min(max((heightCm - 172.0) * 0.025, -0.6), 0.6)
        let rrLow = r1(min(max(rrBase - 1.4, 11.5), 16.0))
        let rrHigh = r1(min(max(rrBase + 1.4, 14.5), 19.5))

        // SpO2 & Wrist Skin Temp
        let spo2Low = age >= 60.0 ? 94.5 : 95.5
        let spo2High = age >= 60.0 ? 99.0 : 99.5
        let tempSeniorShift = isSenior ? -0.15 : 0.0
        let wristTempLow = r1((isFemale ? 35.4 : 35.3) + tempSeniorShift)
        let wristTempHigh = r1((isFemale ? 36.3 : 36.1) + tempSeniorShift)

        // VO2max & HRR targets by Age & Sex (FRIEND / ACSM standards — nonBinary uses true midpoint!)
        let decadeDrop = (max(0.0, age - 24.0) / 10.0) * 3.2
        let vo2GoodBase: Double = switch profile.sex {
        case .male: 48.0
        case .female: 39.5
        case .nonBinary: 43.75
        }
        let vo2ExcellentBase: Double = switch profile.sex {
        case .male: 55.2
        case .female: 45.2
        case .nonBinary: 50.2
        }
        let hrrSexAdj: Double = switch profile.sex {
        case .male: 0.0
        case .female: 1.5
        case .nonBinary: 0.75
        }
        let vo2Good = r1(max(vo2GoodBase - decadeDrop, 22.0))
        let vo2Excellent = r1(max(vo2ExcellentBase - decadeDrop, 26.0))
        let hrrGood = min(max(Int((32.0 - max(0.0, age - 30.0) * 0.25 - hrrSexAdj).rounded()), 16), 36)
        let ageBandStr: String = {
            if age < 20 { return "< 20" }
            if age < 30 { return "20–29" }
            if age < 40 { return "30–39" }
            if age < 50 { return "40–49" }
            if age < 60 { return "50–59" }
            return "60+"
        }()
        let sexCohortStr = isFemale ? "mujeres" : (isMale ? "hombres" : "adultos")
        let vo2Cohort = "Estandarizado para \(ageBandStr) años · \(sexCohortStr)"

        // 3. Sleep Duration & Restorative Architecture (NSF / AASM / Ohayon age bands)
        let femaleSleepAdj = isFemale ? 0.15 : 0.0
        let (sleepLow, sleepHigh, sleepTargetRaw, deepTarget, remTarget): (Double, Double, Double, Double, Double) = {
            if age < 18.0 { return (8.0, 10.0, 9.0, 20.0, 22.0) }
            if age <= 25.0 { return (7.3, 9.0, 8.0, 18.0, 22.0) }
            if age < 45.0 { return (7.0, 8.8, 7.8, 16.0, 21.0) }
            if age < 65.0 { return (7.0, 8.5, 7.6, 13.5, 20.0) }
            return (6.8, 8.3, 7.4, 11.5, 19.0)
        }()
        let sleepTarget = r1(sleepTargetRaw + femaleSleepAdj)

        let stepsGoal: Int = {
            if age < 18.0 { return 10_000 }
            if age <= 45.0 { return 8_500 }
            if age < 65.0 { return 8_000 }
            return 7_000
        }()
        let weeklyZ23 = isTeen ? 180 : 150
        let weeklyZ45 = age >= 60.0 ? 20 : 30
        let weeklyStrength = age >= 50.0 ? 90 : 60

        // 4. Metabolism, Macros, Hydration & Caffeine (IOM / EFSA / NIH)
        let bmr = computeBmrKcalPerDay(profile: profile)
        let activityMult = age >= 65.0 ? 1.32 : (age < 25.0 ? 1.42 : 1.38)
        let maintenanceKcal = min(max(Int((Double(bmr) * activityMult).rounded()), 1300), 4500)
        let effectiveWeightForProtein = weight > healthyWeightHigh
            ? healthyWeightHigh + (weight - healthyWeightHigh) * 0.40
            : weight
        let proteinPerKg: Double = {
            if age >= 55.0 { return 1.95 } // Anabolic resistance buffer in older adults
            return isFemale ? 1.75 : 1.85
        }()
        let proteinGoal = min(max(Int((effectiveWeightForProtein * proteinPerKg).rounded()), 65), 250)
        let fatPerKg = isFemale ? 0.98 : 0.90
        let fatGoal = min(max(Int((effectiveWeightForProtein * fatPerKg).rounded()), 45), 130)
        let carbsGoal = min(max(Int((Double(maintenanceKcal - (proteinGoal * 4 + fatGoal * 9)) / 4.0).rounded()), 90), 480)
        let fiberGoal = min(max(Int((Double(maintenanceKcal) / 1000.0 * 14.0).rounded()), 22), 42)

        let rawHydrationL = (weight * 0.035) + (isMale ? 0.15 : 0.0) + (heightCm >= 182.0 ? 0.15 : 0.0)
        let hydrationL = r1(min(max(rawHydrationL, 1.8), 4.2))
        let caffeineLimit: Double = isTeen
            ? Double(Int((min(weight * 2.5, 100.0) / 10.0).rounded()) * 10)
            : Double(Int((min(weight * 5.5, 400.0) / 10.0).rounded()) * 10)

        return PersonalizedPhysiologyNorms(
            bmi: bmi,
            bmiOptimalLow: bmiOptLow,
            bmiOptimalHigh: bmiOptHigh,
            bmiStatusLabel: bmiStatus,
            healthyWeightLowKg: healthyWeightLow,
            healthyWeightHighKg: healthyWeightHigh,
            optimalBodyFatLowPct: bfLow,
            optimalBodyFatHighPct: bfHigh,
            optimalLeanMassLowPct: leanLow,
            optimalLeanMassHighPct: leanHigh,
            maxHrBpm: maxHr,
            bmrKcal: bmr,
            hrvLowMs: hrvLow,
            hrvHighMs: hrvHigh,
            hrvExpectedMs: hrvExpected,
            rhrLowBpm: rhrLow,
            rhrHighBpm: rhrHigh,
            restingHrExpected: rhrExpected,
            respLowRpm: rrLow,
            respHighRpm: rrHigh,
            spo2LowPct: spo2Low,
            spo2HighPct: spo2High,
            wristTempLowC: wristTempLow,
            wristTempHighC: wristTempHigh,
            vo2GoodThreshold: vo2Good,
            vo2ExcellentThreshold: vo2Excellent,
            hrrGoodThresholdBpm: hrrGood,
            vo2CohortSubtitle: vo2Cohort,
            sleepLowHours: sleepLow,
            sleepHighHours: sleepHigh,
            sleepTargetHours: sleepTarget,
            deepTargetPct: deepTarget,
            remTargetPct: remTarget,
            dailyStepsGoal: stepsGoal,
            weeklyZone23GoalMin: weeklyZ23,
            weeklyZone45GoalMin: weeklyZ45,
            weeklyStrengthGoalMin: weeklyStrength,
            maintenanceCaloriesKcal: maintenanceKcal,
            proteinGoalG: proteinGoal,
            fatGoalG: fatGoal,
            carbsGoalG: carbsGoal,
            fiberGoalG: fiberGoal,
            hydrationGoalLiters: hydrationL,
            caffeineLimitMg: caffeineLimit
        )
    }

    /// Evaluates clinical blood test biomarkers using 3-tier Levine PhenoAge / cardiometabolic longevity weighting
    /// + report recency decay (`reportAgeDays`) into individual and aggregate biological-age adjustments.
    static func computeBloodLabsAgeImpact(
        biomarkers: [LabBiomarkerItem],
        reportAgeDays: Int? = nil
    ) -> (totalDelta: Double, impacts: [LabBiomarkerAgeImpact]) {
        let detailed = computeBloodLabsAgeImpactDetailed(biomarkers: biomarkers, reportAgeDays: reportAgeDays)
        return (detailed.totalDelta, detailed.impacts)
    }

    private static func computeBloodLabsAgeImpactDetailed(
        biomarkers: [LabBiomarkerItem],
        reportAgeDays: Int? = nil
    ) -> (totalDelta: Double, impacts: [LabBiomarkerAgeImpact], clinicalCoverage: Double) {
        guard !biomarkers.isEmpty else { return (0.0, [], 0.0) }

        // Smooth lab freshness decay: 100% weight <= 180d, decays to 72% at 365d and 45% floor at 730d+
        let freshnessMultiplier: Double = {
            guard let days = reportAgeDays, days > 180 else { return 1.0 }
            if days <= 365 {
                let frac = Double(days - 180) / 185.0
                return 1.0 - 0.28 * frac
            }
            let extra = min(Double(days - 365) / 365.0, 1.0)
            return max(0.72 - 0.27 * extra, 0.45)
        }()

        var rawEntries: [(item: LabBiomarkerItem, rawDelta: Double, tierWeight: Double)] = []
        rawEntries.reserveCapacity(biomarkers.count)

        func hasToken(_ text: String, _ token: String) -> Bool {
            let escaped = NSRegularExpression.escapedPattern(for: token)
            let pattern = "(?:^|[^a-z0-9])\(escaped)(?:$|[^a-z0-9])"
            return text.range(of: pattern, options: .regularExpression) != nil
        }

        for item in biomarkers {
            let key = item.name
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let cat = item.category
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))

            // 1. 3-tier PhenoAge clinical longevity weighting (word-boundary safe so "alt" != "alto", "got" != "gota")
            let isHdl = hasToken(key, "hdl")
            let isVitD = key.contains("vitamina d") || key.contains("25-oh") || key.contains("vitamin d")
            let isGlucose = key.contains("glucosa") || key.contains("glucose")
            let isHigherOptimalInRef = isVitD || key.contains("albumina") ||
                hasToken(key, "egfr") || key.contains("filtrado") ||
                key.contains("omega") || key.contains("magnesio") ||
                key.contains("testosteron") || key.contains("b12") ||
                key.contains("folic") || key.contains("folato")
            let isStrictlyLowerProtective = hasToken(key, "pcr") || hasToken(key, "crp") ||
                hasToken(key, "ldl") || key.contains("apob") || key.contains("lp(a)") ||
                key.contains("homociste")
            let isLowerIsBetter = isStrictlyLowerProtective || key.contains("hba1c") ||
                key.contains("glicosilada") || key.contains("triglicer") || key.contains("insulina") ||
                hasToken(key, "homa") || key.contains("acido urico") ||
                hasToken(key, "ggt") || hasToken(key, "alt") || hasToken(key, "gpt") ||
                hasToken(key, "ast") || hasToken(key, "got")

            // Tier 1: Core Levine PhenoAge mortality markers + ApoB / HbA1c / hs-CRP / Glucose / Albumin / Renal / RDW
            let isPhenoAgeCore = hasToken(key, "pcr") || hasToken(key, "crp") ||
                key.contains("hba1c") || key.contains("glicosilada") ||
                key.contains("apob") || key.contains("lp(a)") ||
                isGlucose ||
                key.contains("albumina") || key.contains("creatinina") ||
                hasToken(key, "egfr") || key.contains("filtrado") ||
                hasToken(key, "rdw") || hasToken(key, "ade") || hasToken(key, "vcm") ||
                key.contains("leucocit") || key.contains("linfocit") ||
                key.contains("fosfatasa alcalina")

            // Tier 2: Cardio-metabolic & hepatic markers
            let isCardioMetabolic = isLowerIsBetter || isHdl || key.contains("colesterol") ||
                cat.contains("metabol") || cat.contains("lipid") || cat.contains("inflam")

            // Tier 3: Micronutrients, endocrine & general hematology
            let isModerateImpact = isVitD || key.contains("ferritin") || key.contains("b12") ||
                key.contains("folic") || key.contains("folato") || key.contains("hierro") ||
                key.contains("magnesio") || key.contains("zinc") || key.contains("omega") ||
                key.contains("tsh") || key.contains("t4") || key.contains("t3") ||
                key.contains("testosteron") || key.contains("cortisol") || key.contains("dhea") ||
                key.contains("hemoglobina") || key.contains("hematocrito") || key.contains("plaquet") ||
                cat.contains("hormon") || cat.contains("vitamin") || cat.contains("hematol")

            let tierWeight: Double = isPhenoAgeCore ? 1.28 : (isCardioMetabolic ? 0.95 : (isModerateImpact ? 0.62 : 0.38))
            let weight: Double = tierWeight * freshnessMultiplier

            // Distinguish genuine narrow clinical optimal bands from copied full lab reference intervals
            let hasDistinctOptimal: Bool = {
                guard let oLo = item.optimalMin, let oHi = item.optimalMax, oHi > oLo else { return false }
                guard let rLo = item.refMin, let rHi = item.refMax, rHi > rLo else { return true }
                return (oHi - oLo) < (rHi - rLo) * 0.92
            }()

            // Severity multiplier (1.0 .. 1.75) when outside laboratory reference bounds
            func outOfRangeSeverity(isHigh: Bool) -> Double {
                guard let lo = item.refMin, let hi = item.refMax, hi > lo else { return 1.15 }
                let span = max(hi - lo, 0.001)
                let overshoot = isHigh ? max(item.value - hi, 0.0) : max(lo - item.value, 0.0)
                let frac = overshoot / span
                return min(max(1.0 + frac * 1.1, 1.0), 1.75)
            }

            let rawDelta: Double
            switch item.status {
            case .optimal:
                if hasDistinctOptimal, let oLo = item.optimalMin, let oHi = item.optimalMax,
                   item.value >= oLo, item.value <= oHi {
                    rawDelta = -0.38 * weight
                } else {
                    rawDelta = -0.32 * weight
                }

            case .normal:
                // Evaluate actual clinical longevity position inside reference bounds:
                // sweet-spot values earn real biological youth; borderline-edge normals stay neutral/mildly positive.
                if hasDistinctOptimal, let oLo = item.optimalMin, let oHi = item.optimalMax,
                   item.value >= oLo, item.value <= oHi {
                    rawDelta = -0.28 * weight
                } else if let rLo = item.refMin, let rHi = item.refMax, rHi > rLo {
                    let frac = (item.value - rLo) / (rHi - rLo)
                    if isHdl {
                        if frac >= 0.65 {
                            rawDelta = -0.26 * weight
                        } else if frac >= 0.35 {
                            rawDelta = -0.15 * weight
                        } else if frac <= 0.15 {
                            rawDelta = 0.06 * weight
                        } else {
                            rawDelta = -0.04 * weight
                        }
                    } else if isLowerIsBetter {
                        if frac <= 0.35 {
                            rawDelta = -0.26 * weight
                        } else if frac <= 0.65 {
                            rawDelta = -0.15 * weight
                        } else if frac >= 0.88 {
                            rawDelta = 0.08 * weight
                        } else {
                            rawDelta = -0.04 * weight
                        }
                    } else if isGlucose {
                        if frac >= 0.15 && frac <= 0.60 {
                            rawDelta = -0.24 * weight
                        } else if frac > 0.60 && frac <= 0.82 {
                            rawDelta = -0.12 * weight
                        } else if frac > 0.88 {
                            rawDelta = 0.06 * weight
                        } else {
                            rawDelta = 0.0
                        }
                    } else if isHigherOptimalInRef {
                        if frac >= 0.45 {
                            rawDelta = -0.22 * weight
                        } else if frac >= 0.22 {
                            rawDelta = -0.12 * weight
                        } else if frac < 0.12 {
                            rawDelta = 0.04 * weight
                        } else {
                            rawDelta = 0.0
                        }
                    } else {
                        if frac >= 0.20 && frac <= 0.80 {
                            rawDelta = -0.16 * weight
                        } else if frac < 0.12 || frac > 0.88 {
                            rawDelta = 0.0
                        } else {
                            rawDelta = -0.08 * weight
                        }
                    }
                } else {
                    rawDelta = -0.12 * weight
                }

            case .high:
                if isHdl {
                    // High HDL is cardioprotective -> subtracts biological age!
                    rawDelta = -0.30 * weight
                } else if isVitD && item.value <= (item.unit.lowercased().contains("nmol") ? 250.0 : 100.0) {
                    rawDelta = -0.12 * weight
                } else {
                    let sev = outOfRangeSeverity(isHigh: true)
                    let highBase = isLowerIsBetter ? 0.54 : 0.44
                    rawDelta = highBase * weight * sev
                }

            case .low:
                // Only strictly protective atherogenic/inflammatory markers reward below-range lows;
                // low HbA1c, insulin, uric acid, liver enzymes or glucose are NOT rewarded as youth!
                if isStrictlyLowerProtective {
                    rawDelta = -0.16 * weight
                } else {
                    let sev = outOfRangeSeverity(isHigh: false)
                    let lowBase = isHdl ? 0.54 : 0.44
                    rawDelta = lowBase * weight * sev
                }
            }

            rawEntries.append((item, rawDelta, tierWeight))
        }

        // Prevent panel-size inflation for positive youth bonuses WITHOUT diluting real out-of-range mortality risks
        let panelCountNormalizer = rawEntries.count > 8
            ? pow(8.0 / Double(rawEntries.count), 0.35)
            : 1.0
        let rawSum = rawEntries.reduce(0.0) { $0 + $1.rawDelta }
        let effectiveNormalizer: Double = rawSum >= 0 ? 1.0 : panelCountNormalizer
        let normalizedRawSum = rawSum * effectiveNormalizer
        let capNeg = -3.5
        let capPos = 4.5
        let capScale: Double = {
            if normalizedRawSum < capNeg { return abs(capNeg / normalizedRawSum) }
            if normalizedRawSum > capPos { return capPos / normalizedRawSum }
            return 1.0
        }()
        let finalScale = effectiveNormalizer * capScale

        let impacts = rawEntries
            .map { entry -> LabBiomarkerAgeImpact in
                let scaled = AppleHealthExportImporter.round1(entry.rawDelta * finalScale)
                return LabBiomarkerAgeImpact(
                    id: entry.item.id,
                    biomarker: entry.item,
                    deltaYears: scaled
                )
            }
            .sorted { abs($0.deltaYears) > abs($1.deltaYears) }

        let totalDelta = AppleHealthExportImporter.round1(min(max(normalizedRawSum, capNeg), capPos))
        let totalClinicalWeight = rawEntries.reduce(0.0) { $0 + $1.tierWeight }
        let clinicalCoverage = min(totalClinicalWeight / 8.0, 1.0) * freshnessMultiplier
        return (totalDelta, impacts, clinicalCoverage)
    }

    /// Computes Biological Age calibrated strictly against the user's OWN age, sex, height, and weight norms
    /// (so a 62-year-old is evaluated against 62-year-old clinical norms, NOT 24-year-old norms!),
    /// incorporating real blood-test biomarkers when uploaded in Biología.
    static func computeBiologicalAge(
        profile: UserPhysiologyProfile,
        meanRhr: Double?,
        meanHrv: Double?,
        meanSleepHours: Double?,
        meanSteps: Int?,
        vo2Max: Double?,
        latestWeightKg: Double? = nil,
        latestBodyFatPct: Double? = nil,
        labBiomarkers: [LabBiomarkerItem] = [],
        sleepConsistencyPct: Int? = nil,
        weeklyZone1To3Min: Int? = nil,
        weeklyZone4To5Min: Int? = nil,
        weeklyStrengthMin: Int? = nil,
        hrvMethod: HRVCalculationMethod = .bevel,
        labReportAgeDays: Int? = nil
    ) -> BiologicalAgeEvaluation {
        let norms = computePersonalizedNorms(profile: profile)
        let chrono = profile.effectiveAgeYears

        var sleepDelta = 0.0
        if let s = meanSleepHours {
            // U-shaped clinical sleep-longevity curve:
            // - Short sleep (< target) ages progressively up to +2.2 yrs
            // - Optimal restorative window [target .. target + 0.85h] subtracts up to -1.0 yrs
            // - Chronic excessive oversleep (> target + 0.85h, e.g. >9-10h) penalizes up to +1.4 yrs
            let target = norms.sleepTargetHours
            if s < target {
                sleepDelta = min((target - s) * 0.85, 2.2)
            } else if s <= target + 0.85 {
                let extra = s - target
                // Peaks around target + 0.35h (-1.0 yrs), tapers cleanly toward -0.25 near target + 0.85h
                let distFromPeak = abs(extra - 0.35)
                sleepDelta = min(max(-1.0 + distFromPeak * 1.4, -1.0), -0.25)
            } else {
                let oversleep = s - (target + 0.85)
                sleepDelta = min(max(oversleep * 0.72, 0.05), 1.4)
            }
        }

        // WHOOP Healthspan Pillar 2: Sleep Consistency % (-0.8 to +0.8 yrs)
        var sleepConsDelta = 0.0
        if let cons = sleepConsistencyPct {
            if cons >= 78 {
                sleepConsDelta = -min(Double(cons - 74) * 0.032, 0.8)
            } else if cons < 68 {
                sleepConsDelta = min(Double(68 - cons) * 0.025, 0.8)
            }
        }

        var activityDelta = 0.0
        if let st = meanSteps {
            let ratio = Double(st) / Double(max(norms.dailyStepsGoal, 4000))
            activityDelta = min(max((1.0 - ratio) * 2.0, -1.8), 2.0)
        }

        // WHOOP Healthspan Pillars: Weekly HR Zones (1-3 aerobic >= 150m, 4-5 VO2 >= 25m) & Weekly Strength (>= 60m)
        // Starting to train must NEVER add a biological-age penalty compared to logging nil (0.0 yrs).
        var zonesDelta = 0.0
        let hasZones = (weeklyZone1To3Min != nil || weeklyZone4To5Min != nil)
        if hasZones {
            let z13 = Double(weeklyZone1To3Min ?? 0)
            let z45 = Double(weeklyZone4To5Min ?? 0)
            let aerobicScore = min(z13 / 150.0, 1.4)
            let highScore = min(z45 / 25.0, 1.4)
            let combined = aerobicScore * 0.65 + highScore * 0.35
            zonesDelta = min(max((0.85 - combined) * 1.15, -1.1), 0.0)
        }

        var strengthDelta = 0.0
        let hasStrength = weeklyStrengthMin != nil
        if let sMin = weeklyStrengthMin {
            let ratio = min(Double(sMin) / 75.0, 1.5)
            strengthDelta = min(max((0.75 - ratio) * 0.95, -0.9), 0.0)
        }

        var vo2Delta = 0.0
        if let v = vo2Max {
            vo2Delta = min(max((norms.vo2GoodThreshold - v) * 0.20, -2.8), 2.8)
        }
        var rhrDelta = 0.0
        if let r = meanRhr {
            rhrDelta = min(max((r - norms.restingHrExpected) * 0.16, -2.0), 2.2)
        }

        var autonomicDelta = 0.0
        if let h = meanHrv, h > 2.0 {
            let expectedHrv = max(norms.hrvExpectedMs * hrvMethod.hrvPopulationScale, 15.0)
            let lnDiff = log(expectedHrv) - log(h)
            autonomicDelta = min(max(lnDiff * 2.4, -2.0), 2.2)
        }

        let hasBody = latestWeightKg != nil || latestBodyFatPct != nil || (profile.profileSetupVersion >= 2 && profile.weightKg > 25 && profile.heightCm > 100)
        var bodyDelta = 0.0
        if let bf = latestBodyFatPct {
            if bf > norms.optimalBodyFatHighPct {
                bodyDelta = min((bf - norms.optimalBodyFatHighPct) * 0.18, 2.2)
            } else if bf < norms.optimalBodyFatLowPct {
                bodyDelta = min((norms.optimalBodyFatLowPct - bf) * 0.16, 1.2)
            } else {
                bodyDelta = -0.8
            }
        } else {
            let w = latestWeightKg ?? profile.weightKg
            let hm = max(profile.heightCm / 100.0, 1.2)
            let curBmi = w / (hm * hm)
            if curBmi > norms.bmiOptimalHigh {
                bodyDelta = min((curBmi - norms.bmiOptimalHigh) * 0.25, 2.2)
            } else if curBmi < norms.bmiOptimalLow {
                bodyDelta = min((norms.bmiOptimalLow - curBmi) * 0.22, 1.4)
            } else if hasBody {
                bodyDelta = -0.6
            }
        }

        let labsEval = computeBloodLabsAgeImpactDetailed(biomarkers: labBiomarkers, reportAgeDays: labReportAgeDays)
        let bloodLabsDelta = labsEval.totalDelta

        // Dynamic precision-weighted multi-modal fusion:
        // - Without blood labs (coverage = 0): wearable/body pillars carry 100% of the clinical scale so users
        //   without blood tests see their FULL real biological age (zero +3 yr artificial penalty!).
        // - With blood labs (coverage 0 -> 1 by clinical weight * recency): wearable pillars smoothly rebalance
        //   (100% -> 75%) while blood labs contribute their full clinical delta (-3.5 .. +4.5 yrs).
        // - Every visible card on screen sums cleanly to the hero total with zero hidden multipliers!
        let wearableShare: Double = labBiomarkers.isEmpty ? 1.0 : (1.0 - 0.25 * labsEval.clinicalCoverage)

        let rSleep = AppleHealthExportImporter.round1(sleepDelta * wearableShare)
        let rSleepCons = AppleHealthExportImporter.round1(sleepConsDelta * wearableShare)
        let rActivity = AppleHealthExportImporter.round1(activityDelta * wearableShare)
        let rZones = AppleHealthExportImporter.round1(zonesDelta * wearableShare)
        let rStrength = AppleHealthExportImporter.round1(strengthDelta * wearableShare)
        let rVo2 = AppleHealthExportImporter.round1(vo2Delta * wearableShare)
        let rRhr = AppleHealthExportImporter.round1(rhrDelta * wearableShare)
        let rFitness = AppleHealthExportImporter.round1(rVo2 + rRhr)
        let rAutonomic = AppleHealthExportImporter.round1(autonomicDelta * wearableShare)
        let rBody = AppleHealthExportImporter.round1(bodyDelta * wearableShare)

        let rawTotal = rSleep + rSleepCons + rActivity + rZones + rStrength + rFitness + rAutonomic + rBody + bloodLabsDelta
        let clampedDelta = AppleHealthExportImporter.round1(min(max(rawTotal, -9.5), 9.5))
        let bioAge = AppleHealthExportImporter.round1(max(14.0, chrono + clampedDelta))

        return BiologicalAgeEvaluation(
            chronoAgeYears: AppleHealthExportImporter.round1(chrono),
            bioAgeYears: bioAge,
            deltaYears: clampedDelta,
            sleepDelta: rSleep,
            activityDelta: rActivity,
            fitnessDelta: rFitness,
            vo2Delta: rVo2,
            rhrDelta: rRhr,
            autonomicDelta: rAutonomic,
            bodyDelta: rBody,
            bloodLabsDelta: bloodLabsDelta,
            labImpacts: labsEval.impacts,
            hasSleep: meanSleepHours != nil,
            hasActivity: meanSteps != nil,
            hasVo2: vo2Max != nil,
            hasRhr: meanRhr != nil,
            hasHrv: (meanHrv ?? 0) > 2.0,
            hasBody: hasBody,
            hasBloodLabs: !labBiomarkers.isEmpty,
            sleepConsistencyDelta: rSleepCons,
            weeklyZonesDelta: rZones,
            weeklyStrengthDelta: rStrength,
            hasSleepConsistency: sleepConsistencyPct != nil,
            hasWeeklyZones: hasZones,
            hasWeeklyStrength: hasStrength
        )
    }

    static func evaluateVital(
        value: Double,
        bandLow: Double,
        bandHigh: Double,
        lowerIsBetter: Bool = false,
        higherIsBetter: Bool = false,
        hasData: Bool = true
    ) -> VitalEvaluation {
        guard hasData else {
            return VitalEvaluation(statusLabel: "Sin datos", normalizedPosition: 0.5, severity: .noData, isAboveBand: false, isBelowBand: false)
        }
        let span = max(bandHigh - bandLow, 0.1)
        if value < bandLow {
            let pos = max(0.12, 0.26 - ((bandLow - value) / span) * 0.18)
            if lowerIsBetter {
                return VitalEvaluation(statusLabel: "Óptimo", normalizedPosition: pos, severity: .optimalExcellent, isAboveBand: false, isBelowBand: true)
            }
            let severe = (bandLow - value) > span * 0.65
            return VitalEvaluation(
                statusLabel: severe ? "Muy bajo" : "Bajo",
                normalizedPosition: pos,
                severity: severe ? .alertOutOfRange : .borderlineWarning,
                isAboveBand: false,
                isBelowBand: true
            )
        }
        if value > bandHigh {
            let pos = min(0.88, 0.74 + ((value - bandHigh) / span) * 0.18)
            if higherIsBetter {
                return VitalEvaluation(statusLabel: "Óptimo", normalizedPosition: pos, severity: .optimalExcellent, isAboveBand: true, isBelowBand: false)
            }
            let severe = (value - bandHigh) > span * 0.65
            return VitalEvaluation(
                statusLabel: severe ? "Elevado" : "Alto",
                normalizedPosition: pos,
                severity: severe ? .alertOutOfRange : .borderlineWarning,
                isAboveBand: true,
                isBelowBand: false
            )
        }
        let frac = (value - bandLow) / span
        let pos = 0.28 + frac * 0.44
        return VitalEvaluation(statusLabel: "Normal", normalizedPosition: pos, severity: .normal, isAboveBand: false, isBelowBand: false)
    }

    // MARK: - Bevel / WHOOP Beat-to-Beat RMSSD & Entire Sleep HRV Engine

    /// Computes true beat-to-beat RMSSD (ms) from contiguous RR interval segments (ms),
    /// applying Lipponen & Tarvainen (2019) / Kubios adaptive quartile-deviation artifact filtering (`5.2 * QD`)
    /// so ectopic/missed beats are rejected WITHOUT clipping high-HRV athletes (> 90 ms).
    static func computeRmssdFromRRSegments(_ segments: [[Double]]) -> Double? {
        var cleanSegments: [[Double]] = []
        cleanSegments.reserveCapacity(segments.count)
        for seg in segments {
            var cur: [Double] = []
            for rr in seg {
                if (300.0...2000.0).contains(rr) {
                    cur.append(rr)
                } else if !cur.isEmpty {
                    cleanSegments.append(cur)
                    cur = []
                }
            }
            if !cur.isEmpty { cleanSegments.append(cur) }
        }

        let allValid = cleanSegments.flatMap { $0 }
        guard allValid.count >= 5 else { return nil }

        let sortedAll = allValid.sorted()
        let globalMedRR = sortedAll.count % 2 == 1
            ? sortedAll[sortedAll.count / 2]
            : (sortedAll[sortedAll.count / 2 - 1] + sortedAll[sortedAll.count / 2]) / 2.0
        guard globalMedRR >= 300.0 && globalMedRR <= 2000.0 else { return nil }

        func sortedQuantile(_ s: [Double], _ q: Double) -> Double {
            guard !s.isEmpty else { return 0 }
            let pos = q * Double(s.count - 1)
            let lo = Int(floor(pos))
            let hi = min(lo + 1, s.count - 1)
            let frac = pos - Double(lo)
            return s[lo] * (1.0 - frac) + s[hi] * frac
        }

        var signedDiffs: [Double] = []
        var localDevs: [Double] = []
        var localMedsPerSeg: [[Double]] = []
        localMedsPerSeg.reserveCapacity(cleanSegments.count)

        for seg in cleanSegments {
            var lmeds: [Double] = []
            lmeds.reserveCapacity(seg.count)
            for idx in 0..<seg.count {
                let rr = seg[idx]
                let lo = max(0, idx - 5)
                let hi = min(seg.count - 1, idx + 5)
                let localSlice = seg[lo...hi].sorted()
                let lm = localSlice.count >= 5 ? localSlice[localSlice.count / 2] : globalMedRR
                lmeds.append(lm)
                localDevs.append(rr - lm)
                if idx > 0 {
                    signedDiffs.append(rr - seg[idx - 1])
                }
            }
            localMedsPerSeg.append(lmeds)
        }
        guard signedDiffs.count >= 4 else { return nil }

        let sDrr = signedDiffs.sorted()
        let qdDrr = 0.5 * (sortedQuantile(sDrr, 0.75) - sortedQuantile(sDrr, 0.25))
        let th1 = min(max(5.2 * qdDrr, 150.0), globalMedRR * 0.40, 480.0)

        let sMrr = localDevs.sorted()
        let qdMrr = 0.5 * (sortedQuantile(sMrr, 0.75) - sortedQuantile(sMrr, 0.25))
        let th2 = min(max(5.2 * qdMrr, globalMedRR * 0.22), globalMedRR * 0.35)
        let maxGlobalDev = min(max(th2 * 1.25, globalMedRR * 0.30), globalMedRR * 0.45)

        var sqDiffSum = 0.0
        var diffCount = 0

        for (segIdx, seg) in cleanSegments.enumerated() {
            let lmeds = localMedsPerSeg[segIdx]
            var prevClean: Double? = nil
            for idx in 0..<seg.count {
                let rr = seg[idx]
                let lm = lmeds[idx]
                guard abs(rr - lm) <= th2 && abs(rr - globalMedRR) <= maxGlobalDev else {
                    prevClean = nil
                    continue
                }
                if let p = prevClean {
                    let d = abs(rr - p)
                    if d <= th1 {
                        sqDiffSum += d * d
                        diffCount += 1
                        prevClean = rr
                    } else {
                        // Break contiguity on sudden artifact jump (> th1) so it cannot poison the next pair
                        prevClean = nil
                    }
                } else {
                    prevClean = rr
                }
            }
        }

        guard diffCount >= 4 else { return nil }
        let rmssd = sqrt(sqDiffSum / Double(diffCount))
        return (3.0...350.0).contains(rmssd) ? rmssd : nil
    }

    /// Computes true beat-to-beat RMSSD (ms) from Apple Health `<InstantaneousBeatsPerMinute bpm="..." time="..."/>` readings.
    /// Uses exact sub-second beat-to-beat `time` differences when available (identical to HealthKit `HKHeartbeatSeriesQuery`),
    /// splits segments across sensor dropouts (> 2.2s gaps), and falls back to `60_000 / bpm` when `time` lacks sub-second precision.
    static func computeRmssdFromBeatEntries(_ entries: [(timeSec: Double?, hasSubsecond: Bool, bpm: Double)]) -> Double? {
        guard entries.count >= 5 else { return nil }

        let subsecondCount = entries.filter { $0.timeSec != nil && $0.hasSubsecond }.count
        if subsecondCount >= 5 {
            var segments: [[Double]] = []
            var cur: [Double] = []
            var prevT: Double? = nil
            for e in entries {
                guard let t = e.timeSec else {
                    if !cur.isEmpty { segments.append(cur); cur = [] }
                    prevT = nil
                    continue
                }
                if let p = prevT {
                    var dt = t - p
                    if dt < -43_200.0 { dt += 86_400.0 } // midnight wrap
                    let rrMs = dt * 1000.0
                    if (300.0...2000.0).contains(rrMs) {
                        cur.append(rrMs)
                    } else {
                        if !cur.isEmpty { segments.append(cur); cur = [] }
                    }
                }
                prevT = t
            }
            if !cur.isEmpty { segments.append(cur) }
            if let exactRmssd = computeRmssdFromRRSegments(segments) {
                return exactRmssd
            }
        }

        // Fallback when timestamps are integer-only or absent: convert BPM -> RR and split across > 2.2s time gaps
        var segments: [[Double]] = []
        var cur: [Double] = []
        var prevT: Double? = nil
        for e in entries {
            guard (30.0...200.0).contains(e.bpm) else {
                if !cur.isEmpty { segments.append(cur); cur = [] }
                prevT = e.timeSec
                continue
            }
            if let t = e.timeSec, let p = prevT {
                var dt = t - p
                if dt < -43_200.0 { dt += 86_400.0 }
                if dt > 2.2 || dt < 0 {
                    if !cur.isEmpty { segments.append(cur); cur = [] }
                }
            }
            cur.append(60_000.0 / e.bpm)
            prevT = e.timeSec
        }
        if !cur.isEmpty { segments.append(cur) }
        return computeRmssdFromRRSegments(segments)
    }

    /// Computes true beat-to-beat RMSSD (ms) from Apple Health `<InstantaneousBeatsPerMinute>` BPM readings.
    static func computeRmssdFromBeatBpms(_ bpms: [Double]) -> Double? {
        let rr = bpms.compactMap { bpm -> Double? in
            guard (30.0...200.0).contains(bpm) else { return nil }
            return 60_000.0 / bpm
        }
        return computeRmssdFromRRSegments([rr])
    }

    /// Outlier-cleaned mean for sleeping HR:
    /// Preserves genuine REM-sleep HR rises (e.g. 60–72 bpm during dreaming) while stripping extreme
    /// optical/motion glitches (> max(4.5 * robustSigma, 28 bpm) away from night median).
    static func aggregateSleepingHr(_ samples: [Double]) -> Double? {
        let valid = samples.filter { (28.0...135.0).contains($0) && $0.isFinite }
        guard !valid.isEmpty else { return nil }
        if valid.count < 5 {
            return valid.reduce(0, +) / Double(valid.count)
        }
        let sorted = valid.sorted()
        let med = sorted.count % 2 == 1
            ? sorted[sorted.count / 2]
            : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2.0
        let absDevs = sorted.map { abs($0 - med) }.sorted()
        let mad = absDevs.count % 2 == 1
            ? absDevs[absDevs.count / 2]
            : (absDevs[absDevs.count / 2 - 1] + absDevs[absDevs.count / 2]) / 2.0
        let maxDev = max(4.5 * 1.4826 * mad, 28.0)
        let cleaned = valid.filter { abs($0 - med) <= maxDev }
        let pool = cleaned.isEmpty ? valid : cleaned
        return pool.reduce(0, +) / Double(pool.count)
    }

    /// Computes method-calibrated personal normal range for a Health Monitor vital (30d WHOOP / 60d Bevel & Apple Salud).
    /// Uses the user's own trailing rolling baseline (robust median/MAD) once >= 5 real readings exist,
    /// and seamlessly falls back to clinical age/sex/body norms when sparse (or for sleep duration target).
    static func computePersonalVitalNormalBand(
        kind: HealthMetricKind,
        trailingValues: [Double],
        profile: UserPhysiologyProfile,
        method: HRVCalculationMethod = .bevel
    ) -> (low: Double, high: Double, isPersonal: Bool) {
        let norms = computePersonalizedNorms(profile: profile)
        let r1 = AppleHealthExportImporter.round1
        let windowDays = method.baselineWindowDays
        let vals = Array(trailingValues.filter(\.isFinite).suffix(windowDays))

        switch kind {
        case .hrv:
            let valid = vals.filter { (3.0...350.0).contains($0) }
            guard valid.count >= 5 else {
                let scaledLow = r1(norms.hrvLowMs * method.hrvPopulationScale)
                let scaledHigh = r1(norms.hrvHighMs * method.hrvPopulationScale)
                return (scaledLow, scaledHigh, false)
            }
            let lnVals = valid.map { log($0) }
            let base = computeRollingBaseline(
                priorValues: lnVals,
                populationMean: log(max(norms.hrvExpectedMs * method.hrvPopulationScale, 15.0)),
                populationSigma: method.hrvPopulationSigma,
                floorSigma: method.hrvFloorSigma,
                windowDays: windowDays,
                useEwmaDecay: method.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: method.ewmaHalfLifeDays
            )
            let low = r1(max(exp(base.mean - 1.25 * base.sigma), 12.0))
            let high = r1(min(exp(base.mean + 1.25 * base.sigma), 220.0))
            return (low, max(high, low + 8.0), true)

        case .restingHeartRate:
            let valid = vals.filter { (28.0...130.0).contains($0) }
            guard valid.count >= 5 else { return (norms.rhrLowBpm, norms.rhrHighBpm, false) }
            let base = computeRollingBaseline(
                priorValues: valid,
                populationMean: norms.restingHrExpected,
                populationSigma: 3.5,
                floorSigma: 2.2,
                windowDays: windowDays,
                useEwmaDecay: method.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: method.ewmaHalfLifeDays
            )
            let low = r1(max(base.mean - 1.35 * base.sigma, 34.0))
            let high = r1(min(base.mean + 1.35 * base.sigma, 105.0))
            return (low, max(high, low + 5.0), true)

        case .respiratoryRate:
            let valid = vals.filter { (6.0...38.0).contains($0) }
            guard valid.count >= 5 else { return (norms.respLowRpm, norms.respHighRpm, false) }
            let center = (norms.respLowRpm + norms.respHighRpm) / 2.0
            let base = computeRollingBaseline(
                priorValues: valid,
                populationMean: center,
                populationSigma: 0.9,
                floorSigma: 0.55,
                windowDays: windowDays,
                useEwmaDecay: method.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: method.ewmaHalfLifeDays
            )
            let low = r1(max(base.mean - 1.35 * base.sigma, 9.0))
            let high = r1(min(base.mean + 1.35 * base.sigma, 26.0))
            return (low, max(high, low + 1.4), true)

        case .oxygenSaturation:
            let valid = vals.filter { (70.0...100.0).contains($0) }
            guard valid.count >= 5 else { return (norms.spo2LowPct, norms.spo2HighPct, false) }
            let base = computeRollingBaseline(
                priorValues: valid,
                populationMean: max(norms.spo2LowPct + 1.8, 97.0),
                populationSigma: 1.0,
                floorSigma: 0.7,
                windowDays: windowDays,
                useEwmaDecay: method.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: method.ewmaHalfLifeDays
            )
            // Keep clinical safety floor so hypoxemia (< norms.spo2LowPct) is never labeled Normal
            let low = r1(max(norms.spo2LowPct, min(base.mean - 1.35 * base.sigma, 96.5)))
            let high = r1(min(100.0, max(base.mean + 1.20 * base.sigma, norms.spo2HighPct)))
            return (low, max(high, low + 1.5), true)

        case .wristTemperature:
            // Delta-first thermal band (unifies WHOOP skin delta & Apple Watch wrist delta cleanly around 0.0 °C).
            // Falls back seamlessly to absolute band if a legacy caller explicitly passes 30...41 °C readings.
            let absValid = vals.filter { (30.0...41.0).contains($0) }
            if absValid.count >= 5 {
                let center = (norms.wristTempLowC + norms.wristTempHighC) / 2.0
                let base = computeRollingBaseline(
                    priorValues: absValid,
                    populationMean: center,
                    populationSigma: 0.35,
                    floorSigma: 0.25,
                    windowDays: windowDays,
                    useEwmaDecay: method.usesEwmaBaselineDecay,
                    ewmaHalfLifeDays: method.ewmaHalfLifeDays
                )
                let low = r1(max(base.mean - 1.40 * base.sigma, 33.5))
                let high = r1(min(base.mean + 1.40 * base.sigma, 38.5))
                return (low, max(high, low + 0.6), true)
            }
            let deltaValid = vals.filter { (-4.5...4.5).contains($0) }
            guard deltaValid.count >= 5 else { return (-0.5, 0.4, false) }
            let base = computeRollingBaseline(
                priorValues: deltaValid,
                populationMean: 0.0,
                populationSigma: 0.32,
                floorSigma: 0.24,
                windowDays: windowDays,
                useEwmaDecay: method.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: method.ewmaHalfLifeDays
            )
            let low = r1(min(max(-1.45 * base.sigma, -0.7), -0.4))
            let high = r1(min(max(1.30 * base.sigma, 0.35), 0.55))
            return (low, high, true)

        case .sleepDuration:
            // Sleep duration normal band stays anchored to clinical NSF/AASM age targets
            return (norms.sleepLowHours, norms.sleepHighHours, false)
        }
    }

    /// Aggregates HRV readings across Entire Sleep ("Todo el sueño") using Bevel's outlier-cleaned mean:
    /// strips extreme motion/artifact spikes (> 3.0 robust MAD sigma from night median) before averaging.
    static func aggregateEntireSleepHrv(_ samples: [Double]) -> Double? {
        let valid = samples.filter { (3.0...350.0).contains($0) && $0.isFinite }
        guard !valid.isEmpty else { return nil }
        if valid.count < 4 {
            return valid.reduce(0, +) / Double(valid.count)
        }
        let sorted = valid.sorted()
        let med = sorted.count % 2 == 1
            ? sorted[sorted.count / 2]
            : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2.0
        let absDevs = sorted.map { abs($0 - med) }.sorted()
        let mad = absDevs.count % 2 == 1
            ? absDevs[absDevs.count / 2]
            : (absDevs[absDevs.count / 2 - 1] + absDevs[absDevs.count / 2]) / 2.0
        let robustSigma = max(1.4826 * mad, med * 0.18, 12.0)
        let cleaned = valid.filter { abs($0 - med) <= 3.0 * robustSigma }
        let pool = cleaned.isEmpty ? valid : cleaned
        return pool.reduce(0, +) / Double(pool.count)
    }

    // MARK: - Causal Personal Rolling Baseline (30d EWMA WHOOP / 60d Winsorized Bevel & Apple Salud)

    static func computeRollingBaseline(
        priorValues: [Double],
        populationMean: Double,
        populationSigma: Double,
        floorSigma: Double,
        windowDays: Int = 60,
        useEwmaDecay: Bool = false,
        ewmaHalfLifeDays: Double = 11.0
    ) -> PersonalBaselineStats {
        let window = Array(priorValues.suffix(max(windowDays, 7)))
        let n = window.count
        guard n > 0 else {
            return PersonalBaselineStats(mean: populationMean, sigma: max(populationSigma, floorSigma), count: 0)
        }
        let sorted = window.sorted()
        let med = sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2.0
        let absDevs = sorted.map { abs($0 - med) }.sorted()
        let mad = absDevs.count % 2 == 1 ? absDevs[absDevs.count / 2] : (absDevs[absDevs.count / 2 - 1] + absDevs[absDevs.count / 2]) / 2.0
        let robustSigma = max(1.4826 * mad, floorSigma)

        // Early-life anti-anchoring (n < 8): use wider Winsor band & faster half-life so 1-2 initial outliers never lock the baseline;
        // once mature (n >= 10), reject hard outliers (> 5σ, e.g. acute fever) from dragging the baseline center!
        let isYoung = n < 8
        let winsorK = isYoung ? 3.5 : 3.0
        let hardGateK = 5.0
        let filteredWindow: [(idx: Int, val: Double)] = window.enumerated().compactMap { (i, v) in
            if !isYoung && n >= 10 && abs(v - med) > hardGateK * robustSigma {
                return nil
            }
            let wVal = min(max(v, med - winsorK * robustSigma), med + winsorK * robustSigma)
            return (idx: i, val: wVal)
        }
        let activeSeries: [(idx: Int, val: Double)] = filteredWindow.isEmpty
            ? window.enumerated().map { (idx: $0.offset, val: min(max($0.element, med - 3.0 * robustSigma), med + 3.0 * robustSigma)) }
            : filteredWindow

        let wMean: Double
        let effSigma: Double
        if useEwmaDecay && activeSeries.count >= 2 {
            // WHOOP recency-weighted exponential decay inside the rolling window (adaptive early-life half-life <= 3.5d)
            let halfLife = isYoung ? min(max(ewmaHalfLifeDays, 3.0), 3.5) : max(ewmaHalfLifeDays, 3.0)
            var weightedSum = 0.0
            var weightTotal = 0.0
            for item in activeSeries {
                let ageDays = Double(n - 1 - item.idx)
                let w = pow(0.5, ageDays / halfLife)
                weightedSum += w * item.val
                weightTotal += w
            }
            wMean = weightTotal > 0 ? (weightedSum / weightTotal) : (activeSeries.reduce(0.0) { $0 + $1.val } / Double(activeSeries.count))
            var weightedAbsDev = 0.0
            for item in activeSeries {
                let ageDays = Double(n - 1 - item.idx)
                let w = pow(0.5, ageDays / halfLife)
                weightedAbsDev += w * abs(item.val - wMean)
            }
            // MAD-EWMA Gaussian-equivalent dispersion (`sigma = 1.253 * E[|X - mu|]`) blended with rolling MAD
            let madEwmaSigma = weightTotal > 0 ? (1.253 * (weightedAbsDev / weightTotal)) : robustSigma
            effSigma = max(0.50 * robustSigma + 0.50 * madEwmaSigma, floorSigma)
        } else {
            wMean = activeSeries.reduce(0.0) { $0 + $1.val } / Double(activeSeries.count)
            effSigma = robustSigma
        }

        if n < 7 {
            let w = Double(n) / 7.0
            let blendedMean = (1.0 - w) * populationMean + w * wMean
            let blendedSigma = (1.0 - w) * populationSigma + w * effSigma
            return PersonalBaselineStats(mean: blendedMean, sigma: max(blendedSigma, floorSigma), count: n)
        }
        return PersonalBaselineStats(mean: wMean, sigma: effSigma, count: n)
    }

    /// Method-calibrated damped HRV multiplier for 5-minute intraday stress.
    /// Prevents wild ±40% stress jumps when switching between Bevel RMSSD, WHOOP SWS RMSSD, and Apple Salud SDNN.
    static func computeStressHrvFactor(
        hrvMs: Double?,
        lnHrvBaselineMean: Double,
        method: HRVCalculationMethod = .bevel
    ) -> Double {
        guard let h = hrvMs, h > 2.0, lnHrvBaselineMean.isFinite else { return 1.0 }
        let baselineMs = exp(lnHrvBaselineMean)
        guard baselineMs.isFinite && baselineMs > 2.0 else { return 1.0 }
        let rawRatio = baselineMs / h
        let damped = 1.0 + (rawRatio - 1.0) * method.stressHrvSensitivity
        let bounds = method.stressHrvGainBounds
        return min(max(damped, bounds.min), bounds.max)
    }

    // MARK: - Method-Calibrated Adaptive Recovery % (Zero Fabricated Sensors, Log-HRV + RHR + Optional Sleep Z-Score)

    /// Computes Recovery (1...99%) strictly from sensors that were ACTUALLY measured on this day,
    /// using the selected HRVCalculationMethod's weights, logistic curve, and population scale,
    /// incorporating personal rolling baselines AND optional age/sex/body cohort calibration when `profile` is provided.
    /// In Apple Watch Low Power Mode overnight (when both HRV & RHR are skipped, but a real `sleepPct` was recorded),
    /// gracefully evaluates recovery from real sleep quality + any measured secondary vitals without fabricating HRV/RHR.
    /// Returns `nil` if NEITHER HRV, RHR, nor `sleepPct` was recorded.
    static func computeBevelRecoveryPercent(
        hrvMs: Double?,
        rhrBpm: Double?,
        respRpm: Double?,
        spo2Pct: Double?,
        wristTempDeltaC: Double?,
        lnHrvBaseline: PersonalBaselineStats,
        rhrBaseline: PersonalBaselineStats,
        respBaseline: PersonalBaselineStats,
        profile: UserPhysiologyProfile? = nil,
        sleepPct: Int? = nil,
        method: HRVCalculationMethod = .bevel,
        hrvScaleOverride: Double? = nil,
        lutealPhaseActive: Bool = false
    ) -> Int? {
        guard hrvMs != nil || rhrBpm != nil || sleepPct != nil else { return nil }

        let profileNorms = profile.map { computePersonalizedNorms(profile: $0) }
        let spo2Floor = profileNorms?.spo2LowPct ?? 95.0

        // Low Power Mode overnight fallback: watchOS skipped background HRV & RHR,
        // but recorded a real sleep session (`sleepPct`). Compute grounded recovery from
        // real sleep + any measured Resp/SpO2/Temp without fabricating HRV or RHR!
        if hrvMs == nil && rhrBpm == nil, let slp = sleepPct {
            var score = 20.0 + Double(min(max(slp, 10), 100)) * 0.70
            if let resp = respRpm, resp > 5.0 {
                let zResp = (respBaseline.mean - resp) / max(respBaseline.sigma, 0.5)
                score += min(max(zResp, -2.5), 1.0) * 4.0
            }
            if let spo2 = spo2Pct, spo2 < spo2Floor {
                score -= (spo2Floor - spo2) * 3.2
            }
            if let tempD = wristTempDeltaC, tempD > 0.55 {
                score -= (tempD - 0.55) * 14.0
            }
            return min(max(Int(score.rounded()), 15), 92)
        }

        // Pure personal baseline once mature (>= 14 nights), eliminating population bias on high-HRV athletes!
        // For count < 7, `computeRollingBaseline` ALREADY blends population prior into `.mean` (avoid double-dipping!).
        // Between days 7...13, gently taper a small 8% -> 0% stabilization anchor down to pure 100% personal calibration.
        let hrvCohortWeight: Double = {
            guard profileNorms != nil else { return 0.0 }
            if lnHrvBaseline.count < 7 || lnHrvBaseline.count >= 14 { return 0.0 }
            return Double(14 - lnHrvBaseline.count) / 7.0 * 0.08
        }()
        let rhrCohortWeight: Double = {
            guard profileNorms != nil else { return 0.0 }
            if rhrBaseline.count < 7 || rhrBaseline.count >= 14 { return 0.0 }
            return Double(14 - rhrBaseline.count) / 7.0 * 0.08
        }()

        // Method-specific Recovery weights & scales (Bevel 62/33/0/5, WHOOP 55/25/15/5, Apple Salud 52/33/10/5)
        // Luteal phase calibration (progesterone shifts: -8% expected HRV, +2.0 bpm expected RHR, +0.30 °C BBT tolerance)
        let lutealLnHrvShift = lutealPhaseActive ? log(0.92) : 0.0
        let lutealRhrShift = lutealPhaseActive ? 2.0 : 0.0
        let lutealTempTolerance = lutealPhaseActive ? 0.30 : 0.0

        let weights = method.recoveryWeights
        let hrvScale = hrvScaleOverride ?? method.hrvPopulationScale
        var weightedZ = 0.0
        var totalWeight = 0.0

        if let hrv = hrvMs, hrv > 2.0 {
            let adjLnMean = lnHrvBaseline.mean + lutealLnHrvShift
            let personalZ = (log(hrv) - adjLnMean) / max(lnHrvBaseline.sigma, method.hrvFloorSigma)
            let effZ: Double
            if let norms = profileNorms, hrvCohortWeight > 0 {
                let expectedHrv = max(norms.hrvExpectedMs * hrvScale * (lutealPhaseActive ? 0.92 : 1.0), 15.0)
                let cohortZ = (log(hrv) - log(expectedHrv)) / max(method.hrvPopulationSigma, 0.24)
                effZ = (1.0 - hrvCohortWeight) * personalZ + hrvCohortWeight * cohortZ
            } else {
                effZ = personalZ
            }
            let clampedZ = min(max(effZ, -2.8), 2.8)
            weightedZ += weights.hrv * clampedZ
            totalWeight += weights.hrv
        }

        if let rhr = rhrBpm, rhr > 25.0 {
            let adjRhrMean = rhrBaseline.mean + lutealRhrShift
            let personalZ = (adjRhrMean - rhr) / max(rhrBaseline.sigma, 1.8)
            let effZ: Double
            if let norms = profileNorms, rhrCohortWeight > 0 {
                let cohortZ = ((norms.restingHrExpected + lutealRhrShift) - rhr) / 5.0
                effZ = (1.0 - rhrCohortWeight) * personalZ + rhrCohortWeight * cohortZ
            } else {
                effZ = personalZ
            }
            let clampedZ = min(max(effZ, -2.8), 2.8)
            weightedZ += weights.rhr * clampedZ
            totalWeight += weights.rhr
        }

        // Sleep contribution: weighted in WHOOP (15% Sleep Performance) & Apple Salud (10%), or Low Power Mode stabilization when HRV is nil
        if let slp = sleepPct {
            let sleepZ = min(max((Double(slp) - 68.0) / 18.0, -2.2), 2.0)
            if weights.sleep > 0 {
                let wSleep = (hrvMs == nil) ? max(weights.sleep, 0.22) : weights.sleep
                weightedZ += wSleep * sleepZ
                totalWeight += wSleep
            } else if hrvMs == nil {
                weightedZ += 0.22 * sleepZ
                totalWeight += 0.22
            }
        }

        if let resp = respRpm, resp > 5.0 {
            let zResp = (respBaseline.mean - resp) / max(respBaseline.sigma, 0.5)
            // Only penalize elevated respiratory rate or slight bonus
            let clampedZ = min(max(zResp, -2.5), 1.0)
            weightedZ += weights.resp * clampedZ
            totalWeight += weights.resp
        }

        guard totalWeight > 0 else { return nil }
        let normalizedZ = weightedZ / totalWeight

        // Method-calibrated logistic curve centered at ~63% when at personal baseline (z = 0)
        let curve = method.recoveryLogisticParams
        var score = 100.0 / (1.0 + exp(-curve.slope * (normalizedZ + curve.offset)))

        // Secondary clinical stress penalties ONLY when genuinely measured and abnormal
        if let spo2 = spo2Pct, spo2 < spo2Floor {
            score -= (spo2Floor - spo2) * 3.2
        }
        if let tempD = wristTempDeltaC, tempD > 0 {
            let effDelta = max(0.0, tempD - lutealTempTolerance)
            if effDelta > 0.55 {
                score -= (effDelta - 0.55) * 14.0
            }
        }

        return min(max(Int(score.rounded()), 1), 99)
    }

    // Legacy compatibility helper used by unit tests
    static func computeRecoveryPercent(
        hrvMs: Double,
        rhrBpm: Double,
        respRpm: Double,
        spo2Pct: Double,
        wristTempDeltaC: Double,
        sleepScorePct: Int,
        hrvMean: Double = 72.0,
        hrvSigma: Double = 8.0,
        rhrMean: Double = 51.0,
        rhrSigma: Double = 2.8,
        respMean: Double = 15.2,
        respSigma: Double = 0.6
    ) -> Int {
        let lnMean = log(max(hrvMean, 10.0))
        let lnSd = max(hrvSigma / max(hrvMean, 10.0), 0.14)
        return computeBevelRecoveryPercent(
            hrvMs: hrvMs,
            rhrBpm: rhrBpm,
            respRpm: respRpm,
            spo2Pct: spo2Pct,
            wristTempDeltaC: wristTempDeltaC,
            lnHrvBaseline: PersonalBaselineStats(mean: lnMean, sigma: lnSd, count: 30),
            rhrBaseline: PersonalBaselineStats(mean: rhrMean, sigma: rhrSigma, count: 30),
            respBaseline: PersonalBaselineStats(mean: respMean, sigma: respSigma, count: 30)
        ) ?? 50
    }

    // MARK: - High-Resolution Cardiovascular & Biomechanical Muscular Strain (Bevel 0–150%+ & WHOOP 0–21)

    /// Biomechanical systemic factor for strength exercises using AI-detected muscle shares (WHOOP Strength Trainer / Bevel Strength Builder):
    /// Heavy multi-joint lower/posterior/back/chest compounds (1.35x) carry much higher neuromuscular cost than single-joint isolations (0.65x).
    static func biomechanicalMultiplier(for exercise: WorkoutExerciseEntry) -> Double {
        let shares = exercise.muscleBreakdown
        guard !shares.isEmpty else {
            let lower = exercise.name.lowercased()
            if lower.contains("sentadilla") || lower.contains("squat") || lower.contains("peso muerto") || lower.contains("deadlift")
                || lower.contains("hip thrust") || lower.contains("zancada") || lower.contains("prensa")
                || lower.contains("dominada") || lower.contains("remo") || lower.contains("press banca") {
                return 1.35
            }
            if lower.contains("curl") || lower.contains("extensi") || lower.contains("gemelo") || lower.contains("elevac") || lower.contains("antebrazo") {
                return 0.65
            }
            return 1.0
        }
        let majorMuscles: Set<MuscleGroupKind> = [.cuadriceps, .gluteos, .isquiotibiales, .dorsales, .espaldaAlta, .pectorales, .lumbares]
        let isolationMuscles: Set<MuscleGroupKind> = [.biceps, .triceps, .pantorrillas, .antebrazo, .abductores, .aductores, .cuello, .manguitoRotador]
        var majorShare = 0
        var isoShare = 0
        for m in shares {
            if majorMuscles.contains(m.muscle) { majorShare += m.sharePct }
            else if isolationMuscles.contains(m.muscle) { isoShare += m.sharePct }
        }
        if majorShare >= 45 || (shares.count >= 3 && majorShare >= 30) { return 1.35 }
        if isoShare >= 65 && majorShare < 15 { return 0.65 }
        return 1.0
    }

    /// Computes set-by-set mechanical + neuromuscular strength load normalized to user body weight,
    /// per-set relative intensity (% of personal/session Epley 1RM), set kind (drop sets / supersets),
    /// accumulated intra-exercise fatigue, RPE, and biomechanical movement cost.
    static func computeBiomechanicalMuscularLoad(
        for workout: EffortEventItem,
        userWeightKg: Double,
        historicalBest1RMByExercise: [String: Double] = [:]
    ) -> Double {
        let bw = max(userWeightKg, 45.0)
        let rpeVal = workout.rpe.map { Double(min(max($0, 1), 10)) }
        let rpeMult = rpeVal.map { 0.72 + 0.055 * $0 } ?? 1.0

        if let exercises = workout.loggedExercises, !exercises.isEmpty {
            var totalMech = 0.0
            for ex in exercises {
                let workingSets = ex.sets.filter { $0.completed && $0.setKind != .warmup }
                guard !workingSets.isEmpty else { continue }
                let bioMult = biomechanicalMultiplier(for: ex)
                let key = ex.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let hist1RM = historicalBest1RMByExercise[key]

                // Compute session peak Epley e1RM to anchor per-set relative intensity when no historical 1RM exists
                let sessionTopE1RM: Double = workingSets.map { s -> Double in
                    let effLoad = s.weightKg > 0 ? s.weightKg : (bw * 0.55)
                    let r = Double(max(s.reps ?? 1, 1))
                    return effLoad * (1.0 + min(r, 20.0) / 30.0)
                }.max() ?? (bw * 0.70)
                let reference1RM = max(hist1RM ?? sessionTopE1RM, bw * 0.55)

                var exMech = 0.0
                for (setIdx, s) in workingSets.enumerated() {
                    let effLoad = s.weightKg > 0 ? s.weightKg : (bw * 0.55)
                    let baseSetWork: Double
                    let intensityMult: Double

                    if ex.trackingMode == .time {
                        let sec = Double(max(s.durationSeconds ?? 0, 0))
                        let equivReps = max(sec / 4.0, 1.0)
                        baseSetWork = equivReps * (0.45 + effLoad / bw)
                        intensityMult = min(max(0.85 + 0.25 * (effLoad / bw), 0.85), 1.25)
                    } else {
                        let reps = Double(max(s.reps ?? 0, 0))
                        guard reps > 0 else { continue }
                        baseSetWork = reps * (0.45 + effLoad / bw)
                        // Set-by-set relative intensity (%1RM): heavy working sets (>= 75% 1RM) drive far greater
                        // neuromuscular recruitment than light high-rep junk volume (< 55% 1RM)!
                        let pct1RM = min(max(effLoad / reference1RM, 0.30), 1.08)
                        let relCurve = 0.62 + 0.76 * pow(pct1RM, 1.35) // 45%->0.88, 70%->1.09, 85%->1.23, 95%->1.33
                        intensityMult = min(max(relCurve, 0.72), 1.38)
                    }

                    // Set-kind metabolic/neuromuscular multiplier (drop sets & supersets raise density/fatigue)
                    let kindMult: Double = {
                        switch s.setKind {
                        case .dropSet: return 1.18
                        case .superset: return 1.08
                        case .effective: return 1.00
                        case .warmup: return 0.0
                        }
                    }()

                    // Progressive intra-exercise fatigue on sets 4+ (+4% per set, capped at +16%)
                    let fatigueMult = 1.0 + min(Double(max(setIdx - 2, 0)) * 0.04, 0.16)
                    exMech += baseSetWork * intensityMult * kindMult * fatigueMult
                }

                guard exMech > 0 else { continue }
                // Calibrate mechanical work units into Banister-compatible Strain load units
                totalMech += (exMech * 0.26) * bioMult
            }
            if totalMech > 0 {
                return min(totalMech * rpeMult, 165.0)
            }
        }

        // Fallback for workouts with only summary sets / tonnage (normalized by personal bodyweight)
        let setsBonus = Double(workout.totalSets ?? 0) * 1.65
        let volBonus = min((workout.totalVolumeKg ?? 0) / max(bw * 5.5, 280.0), 28.0)
        return (setsBonus + volBonus) * rpeMult
    }

    /// Integrates true sample-by-sample Banister TRIMP when real HR samples exist (or exact zone-seconds TRIMP),
    /// capturing HIIT peaks accurately instead of flattening them into a single session mean HR.
    private static func integrateCardioTrimp(
        hrSamples: [TimedBiometricPoint]?,
        hrZoneSeconds6: [Int]?,
        durationMin: Int,
        kcal: Int,
        avgHrBpm: Int,
        rhrBpm: Double,
        maxHrBpm: Double,
        banisterB: Double,
        bmrKcal: Double? = nil,
        ageZoneFactor: Double = 1.0
    ) -> Double {
        let hrr = max(maxHrBpm - rhrBpm, 40.0)
        let banisterScale = BanisterCoefficients.forExponent(banisterB).scale

        // 1. Highest fidelity: exact sample-by-sample TRIMP integration over real Watch HR samples
        if let pts = hrSamples, pts.count >= 4 {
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
                    dtSec = min(max(Double(e1 - e0), 1.0), 120.0)
                } else if i > 0 {
                    let ePrev = sorted[i - 1].epochSec ?? Int64(sorted[i - 1].minuteOfDay * 60)
                    let eCur = sorted[i].epochSec ?? Int64(sorted[i].minuteOfDay * 60)
                    dtSec = min(max(Double(eCur - ePrev), 1.0), 60.0)
                } else {
                    dtSec = 10.0
                }
                let frac = min(max((bpm - rhrBpm) / hrr, 0.08), 1.00)
                let rate = frac * banisterScale * exp(banisterB * frac)
                trimp += (dtSec / 60.0) * rate * 1.15
                integratedSec += dtSec
            }
            if integratedSec >= 60.0 {
                // Scale proportionally if sample stream had minor mid-workout gaps vs real active duration
                let activeSec = Double(max(durationMin * 60, 60))
                let coverageScale = integratedSec < activeSec * 0.70 ? min(activeSec / integratedSec, 1.5) : 1.0
                return trimp * coverageScale * ageZoneFactor
            }
        }

        // 2. Second fidelity: exact 6-zone seconds integration [Z0, Z1, Z2, Z3, Z4, Z5]
        if let z6 = hrZoneSeconds6, z6.count == 6, z6.reduce(0, +) >= 60 {
            let zoneWeights = [0.18, 0.65, 1.35, 2.35, 3.80, 5.60]
            var zTrimp = 0.0
            for (idx, sec) in z6.enumerated() where sec > 0 {
                zTrimp += (Double(sec) / 60.0) * zoneWeights[idx]
            }
            return zTrimp * ageZoneFactor
        }

        // 3. Fallback: mean HR Banister TRIMP -> active kcal -> duration
        if avgHrBpm > 40 {
            let frac = min(max((Double(avgHrBpm) - rhrBpm) / hrr, 0.22), 0.98)
            return Double(durationMin) * frac * banisterScale * exp(banisterB * frac) * 1.15 * ageZoneFactor
        } else if kcal > 0 {
            if let bmr = bmrKcal {
                return (Double(kcal) / max(bmr, 1100.0)) * 165.0
            }
            return Double(kcal) * 0.095
        } else {
            return Double(durationMin) * 0.55 * ageZoneFactor
        }
    }

    /// Maps total physiological load to Bevel Strain % (smoothly exceeds 100% up to 150% on extreme ultra-endurance loads)
    /// and WHOOP asymptotic Strain 0.0 – 21.0.
    private static func mapLoadToStrainPair(_ totalLoad: Double, minPct: Int = 1, maxPct: Int = 150) -> (strain21: Double, strainPct: Int) {
        let clampedLoad = max(totalLoad, 0.5)
        let basePct = 100.0 * (1.0 - exp(-clampedLoad / 108.0))
        // Bevel uncapped overflow above extreme endurance threshold (~load > 260, i.e., ~91% base)
        let overflowPct = clampedLoad > 260.0 ? min(52.0, (clampedLoad - 260.0) * 0.14) : 0.0
        let pctDouble = basePct + overflowPct
        let pct = min(max(Int(pctDouble.rounded()), minPct), maxPct)
        // WHOOP 0-21 logarithmic asymptote (never exceeds 21.0)
        let s21Raw = 21.0 * (1.0 - exp(-clampedLoad / 112.0))
        let strain21 = AppleHealthExportImporter.round1(min(max(s21Raw, 0.2), 21.0))
        return (strain21, pct)
    }

    /// Computes Strain strictly from real HR samples, HR zone minutes, real workouts (cardio + biomechanical muscular load), and passive non-workout calories.
    /// Strictly monotonic across passive NEAT, residual HR zones, and logged workouts — no discontinuity cliff on rest days.
    static func computeBevelStrainBreakdown(
        profile: UserPhysiologyProfile,
        rhrBpm: Double,
        hrZoneMinutes: [Int],
        workouts: [EffortEventItem],
        activeKcal: Double?,
        historicalBest1RMByExercise: [String: Double] = [:],
        observedPeakHrBpm: Int = 0,
        hrZone0Minutes: Int? = nil,
        stepsCount: Int? = nil
    ) -> DailyStrainBreakdown? {
        let activeZoneMin = hrZoneMinutes.prefix(5).reduce(0) { $0 + max($1, 0) }
        let z0Min = max(hrZone0Minutes ?? 0, 0)
        let stepsVal = max(stepsCount ?? 0, 0)
        let hasZones = activeZoneMin > 0
        let hasWorkouts = !workouts.isEmpty
        let rawKcal = max(activeKcal ?? 0, 0)
        // Step-based passive NEAT fallback when non-workout activeEnergyBurned is absent (< 10 kcal,
        // e.g. Helio via Zepp syncing workout kcal without all-day passive NEAT, or Watch-off days);
        // smoothly capped so it never double-counts real Watch/WHOOP all-day active calories!
        let workoutKcalPreSum = workouts.reduce(0.0) { $0 + Double(max($1.kcal, 0)) }
        let rawNonWorkoutKcal = max(rawKcal - workoutKcalPreSum, 0.0)
        let stepFallbackKcal: Double = (rawNonWorkoutKcal < 10.0 && stepsVal >= 200)
            ? Double(stepsVal) * 0.038 * (max(profile.weightKg, 40.0) / 70.0)
            : 0.0
        let kcal = max(rawKcal, workoutKcalPreSum + stepFallbackKcal)
        guard hasZones || hasWorkouts || kcal >= 10.0 || z0Min >= 5 else { return nil }

        let b = profile.sex.banisterB
        let maxHr = Double(computeMaxHeartRate(profile: profile, observedPeakBpm: observedPeakHrBpm))
        let bmr = Double(computeBmrKcalPerDay(profile: profile))

        // 1. HR-zone Banister TRIMP (exact Z1..Z5 intensity weights, adjusted for age cardiovascular load)
        let age = profile.effectiveAgeYears
        let ageZoneFactor = 1.0 + min(max((age - 25.0) * 0.0045, -0.04), 0.22)
        let zoneWeights = [0.65, 1.35, 2.35, 3.80, 5.60]
        var zoneTrimp = 0.0
        for (idx, mins) in hrZoneMinutes.prefix(5).enumerated() where mins > 0 {
            zoneTrimp += Double(mins) * zoneWeights[idx] * ageZoneFactor
        }

        // 2. Workout physiological load (sample/zone TRIMP + biomechanical strength load)
        var workoutLoad = 0.0
        var workoutCardioLoad = 0.0
        for w in workouts {
            var baseLoad = integrateCardioTrimp(
                hrSamples: w.hrSamples,
                hrZoneSeconds6: w.hrZoneSeconds6,
                durationMin: w.durationMin,
                kcal: w.kcal,
                avgHrBpm: w.avgHrBpm,
                rhrBpm: rhrBpm,
                maxHrBpm: maxHr,
                banisterB: b,
                bmrKcal: bmr,
                ageZoneFactor: ageZoneFactor
            )
            if w.avgHrBpm == 0 && (w.hrSamples?.isEmpty ?? true), let rv = w.rpe {
                baseLoad *= (0.82 + 0.036 * Double(min(max(rv, 1), 10)))
            }
            workoutCardioLoad += baseLoad
            let muscularLoad = computeBiomechanicalMuscularLoad(
                for: w,
                userWeightKg: profile.weightKg,
                historicalBest1RMByExercise: historicalBest1RMByExercise
            )
            workoutLoad += muscularLoad > 0 ? (max(baseLoad, muscularLoad) + min(baseLoad, muscularLoad) * 0.35) : baseLoad
        }

        // 3. Calibrated non-workout passive daily active energy (NEAT):
        // Prevents rest days (~350-650 kcal household/walking NEAT) from inflating to 25-30% while remaining strictly monotonic.
        let workoutKcalSum = workouts.reduce(0.0) { $0 + Double(max($1.kcal, 0)) }
        let nonWorkoutKcal = max(kcal - workoutKcalSum, 0.0)
        let kcalPassiveLoad = nonWorkoutKcal > 0 ? (nonWorkoutKcal / max(bmr, 1100.0)) * 36.0 : 0.0
        // Light sub-Z1 (34-50% HRR) awake movement floor when activeKcal is missing or low (never stacks on top of higher activeKcal NEAT)
        let z0PassiveFloor = z0Min >= 5 ? min(Double(z0Min) * 0.14, 14.0) : 0.0
        let passiveKcalLoad = max(kcalPassiveLoad, z0PassiveFloor)

        // Separate Active Strain (workouts + non-workout HR zones) + Passive Strain (strictly non-workout NEAT)
        // Only subtract cardio TRIMP from zoneTrimp so biomechanical strength load never cancels real cardio zones!
        let extraZonesLoad = max(zoneTrimp - workoutCardioLoad, 0.0)
        let totalLoad = workoutLoad + extraZonesLoad + passiveKcalLoad
        let pair = mapLoadToStrainPair(totalLoad, minPct: 1, maxPct: 150)

        let denom = max(workoutLoad + extraZonesLoad + passiveKcalLoad, 0.001)
        var wPts = Int((Double(pair.strainPct) * (workoutLoad / denom)).rounded())
        var zPts = Int((Double(pair.strainPct) * (extraZonesLoad / denom)).rounded())
        var pPts = max(pair.strainPct - wPts - zPts, 0)
        if workoutLoad <= 0 { wPts = 0 }
        if extraZonesLoad <= 0 { zPts = 0 }
        if passiveKcalLoad <= 0 { pPts = 0 }
        let sumPts = wPts + zPts + pPts
        if sumPts != pair.strainPct {
            let diff = pair.strainPct - sumPts
            if workoutLoad >= extraZonesLoad && workoutLoad >= passiveKcalLoad && workoutLoad > 0 {
                wPts = max(wPts + diff, 0)
            } else if extraZonesLoad >= passiveKcalLoad && extraZonesLoad > 0 {
                zPts = max(zPts + diff, 0)
            } else {
                pPts = max(pPts + diff, 0)
            }
        }

        return DailyStrainBreakdown(
            strain21: pair.strain21,
            strainPct: pair.strainPct,
            workoutsPctPoints: wPts,
            zonesPctPoints: zPts,
            passivePctPoints: pPts,
            nonWorkoutKcal: Int(nonWorkoutKcal.rounded()),
            activeZoneMinutes: activeZoneMin
        )
    }

    static func computeBevelStrain(
        profile: UserPhysiologyProfile,
        rhrBpm: Double,
        hrZoneMinutes: [Int],
        workouts: [EffortEventItem],
        activeKcal: Double?,
        historicalBest1RMByExercise: [String: Double] = [:],
        observedPeakHrBpm: Int = 0,
        hrZone0Minutes: Int? = nil,
        stepsCount: Int? = nil
    ) -> (strain21: Double, strainPct: Int)? {
        guard let breakdown = computeBevelStrainBreakdown(
            profile: profile,
            rhrBpm: rhrBpm,
            hrZoneMinutes: hrZoneMinutes,
            workouts: workouts,
            activeKcal: activeKcal,
            historicalBest1RMByExercise: historicalBest1RMByExercise,
            observedPeakHrBpm: observedPeakHrBpm,
            hrZone0Minutes: hrZone0Minutes,
            stepsCount: stepsCount
        ) else {
            return nil
        }
        return (breakdown.strain21, breakdown.strainPct)
    }

    static func computeWorkoutStrain(
        durationMin: Int,
        kcal: Int,
        avgHrBpm: Int,
        rhrBpm: Double = 55.0,
        maxHrBpm: Double = 192.0,
        banisterB: Double = 1.92,
        totalSets: Int = 0,
        totalVolumeKg: Double = 0,
        rpe: Int? = nil,
        hrSamples: [TimedBiometricPoint]? = nil,
        hrZoneSeconds6: [Int]? = nil,
        muscularLoadOverride: Double? = nil
    ) -> (strain21: Double, strainPct: Int) {
        var cardioLoad = integrateCardioTrimp(
            hrSamples: hrSamples,
            hrZoneSeconds6: hrZoneSeconds6,
            durationMin: durationMin,
            kcal: kcal,
            avgHrBpm: avgHrBpm,
            rhrBpm: rhrBpm,
            maxHrBpm: maxHrBpm,
            banisterB: banisterB
        )
        let rpeVal = rpe.map { Double(min(max($0, 1), 10)) }
        let rpeMult = rpeVal.map { 0.72 + 0.055 * $0 } ?? 1.0
        if avgHrBpm <= 40 && (hrSamples?.isEmpty ?? true), let rv = rpeVal {
            cardioLoad *= (0.82 + 0.036 * rv)
        }
        let muscularLoad: Double = muscularLoadOverride
            ?? ((Double(max(totalSets, 0)) * 1.65 + min(max(totalVolumeKg, 0) / 400.0, 24.0)) * rpeMult)
        let load = muscularLoad > 0 ? (max(cardioLoad, muscularLoad) + min(cardioLoad, muscularLoad) * 0.35) : cardioLoad
        return mapLoadToStrainPair(max(load, 1.0), minPct: 2, maxPct: 150)
    }

    /// Sleep Consistency % (0–100%):
    /// - WHOOP protocol: rolling 4-night consecutive transition absolute drift (bedtime + wake-time night-to-night stability)
    /// - Bevel / Apple Salud: circular standard deviation across trailing nights (up to 14 nights)
    static func computeSleepConsistencyPercent(
        sessions: [(startMinuteOfDay: Int, endMinuteOfDay: Int)],
        method: HRVCalculationMethod = .bevel
    ) -> Int? {
        guard sessions.count >= 2 else { return nil }
        let windowSessions = Array(sessions.suffix(method.sleepConsistencyWindowDays))
        // Shift post-midnight bedtimes (00:00..08:00) by +1440 for circular continuity around midnight
        let beds = windowSessions.map { Double($0.startMinuteOfDay < 480 ? $0.startMinuteOfDay + 1440 : $0.startMinuteOfDay) }
        let wakes = windowSessions.map { Double($0.endMinuteOfDay) }

        if method == .whoop {
            // WHOOP 4-day consecutive transition similarity
            var bedDiffs: [Double] = []
            var wakeDiffs: [Double] = []
            for i in 1..<beds.count {
                bedDiffs.append(abs(beds[i] - beds[i - 1]))
                wakeDiffs.append(abs(wakes[i] - wakes[i - 1]))
            }
            let meanBedDrift = bedDiffs.reduce(0, +) / Double(max(bedDiffs.count, 1))
            let meanWakeDrift = wakeDiffs.reduce(0, +) / Double(max(wakeDiffs.count, 1))
            let avgDriftMin = (meanBedDrift + meanWakeDrift) / 2.0
            // 0m -> 100%, 30m -> ~85%, 60m -> ~71%, 120m -> ~50%
            let score = 100.0 * exp(-avgDriftMin / 175.0)
            return min(max(Int(score.rounded()), 10), 100)
        }

        func sd(_ vals: [Double]) -> Double {
            let mean = vals.reduce(0, +) / Double(vals.count)
            let variance = vals.reduce(0.0) { $0 + pow($1 - mean, 2) } / Double(vals.count)
            return sqrt(variance)
        }
        let avgSdMin = (sd(beds) + sd(wakes)) / 2.0
        // 0 min SD -> 100%, 20 min SD -> ~84%, 45 min SD -> ~68%, 90 min SD -> ~46%, 150 min SD -> ~27%
        let score = 100.0 * exp(-avgSdMin / 115.0)
        return min(max(Int(score.rounded()), 10), 100)
    }

    /// WHOOP Healthspan-style Pace of Aging multiplier (0.3x ... 2.5x).
    /// Compares recent 30d biological age trajectory vs prior 30d baseline when available.
    static func computePaceOfAging(
        currentEval: BiologicalAgeEvaluation,
        priorEval: BiologicalAgeEvaluation?
    ) -> PaceOfAgingSnapshot {
        // Base physiological pace anchored at 1.0x (negative bio delta slows aging below 1.0x)
        var pace = 1.0 + currentEval.deltaYears * 0.085
        let trendDelta: Double?
        if let prev = priorEval {
            let diff = AppleHealthExportImporter.round1(currentEval.deltaYears - prev.deltaYears)
            trendDelta = diff
            // Recent improvement (diff < 0) decelerates current pace; worsening accelerates it
            pace += min(max(diff * 0.35, -0.45), 0.55)
        } else {
            trendDelta = nil
        }
        let clamped = AppleHealthExportImporter.round1(min(max(pace, 0.3), 2.5))
        let status: String
        let detail: String
        if clamped <= 0.85 {
            status = "Más lento que el promedio"
            detail = "Tus hábitos y biomarcadores recientes frenan el desgaste fisiológico."
        } else if clamped <= 1.15 {
            status = "Ritmo equilibrado"
            detail = "Envejeces en línea con tu edad cronológica; mejorar sueño o VO₂ máx. reducirá este ritmo."
        } else {
            status = "Ritmo acelerado"
            detail = "Tus métricas recientes muestran carga o descanso subóptimo; prioriza sueño, VFC y actividad aeróbica."
        }
        return PaceOfAgingSnapshot(
            multiplier: clamped,
            statusLabel: status,
            deltaVsPrior30d: trendDelta,
            explanation: detail
        )
    }

    /// Learns the user's true personal baseline sleep need (in minutes) from their highest-recovery nights
    /// once >= 21 real nights exist, smoothly blending up to 75% weight by 45 nights (clamped ±60 min vs age norm).
    static func computeLearnedBaseSleepMinutes(
        history: [RealBiometricDaySummary],
        fallbackMinutes: Int
    ) -> Int {
        let valid = history.compactMap { day -> (asleep: Double, recovery: Int)? in
            guard day.hasRecordedSleep,
                  let asleep = day.asleepMinutes, asleep >= 240, asleep <= 660,
                  let rec = day.recoveryPct else { return nil }
            return (Double(asleep), rec)
        }
        guard valid.count >= 21 else { return fallbackMinutes }

        let sortedByRec = valid.sorted { $0.recovery > $1.recovery }
        let topCount = max(7, Int((Double(sortedByRec.count) * 0.35).rounded()))
        let topSlice = sortedByRec.prefix(topCount).map(\.asleep)
        guard let learnedMed = robustMedian(topSlice) else { return fallbackMinutes }

        // Blend weight ramps smoothly from 0.25 (at 21 nights) to 0.75 (at 45+ nights)
        let maturity = min(max(Double(valid.count - 21) / 24.0, 0.0), 1.0)
        let blend = 0.25 + 0.50 * maturity
        let raw = Double(fallbackMinutes) * (1.0 - blend) + learnedMed * blend
        let lo = max(390.0, Double(fallbackMinutes - 60))
        let hi = min(570.0, Double(fallbackMinutes + 60))
        return Int(min(max(raw, lo), hi).rounded())
    }

    // MARK: - Physiological Sleep Continuity (Interior WASO vs Brief Micro-Arousals)

    /// Computes sleep continuity (25–100%) and the count of significant awakenings (`>= 2 min` interior WASO)
    /// from staged sleep blocks. Excludes leading sleep-onset wake and trailing morning wake (already captured
    /// by efficiency/latency) and weights brief micro-arousals (`< 2 min`) lightly so isolated bed rollovers
    /// never collapse Continuity to "Deficiente" on an otherwise restorative night.
    static func computeSleepContinuity(
        stages: [SleepStageBlock],
        awakeMinutes: Int
    ) -> (continuityPct: Int, significantAwakeCount: Int) {
        let sorted = stages.sorted { $0.startEpochSec < $1.startEpochSec }
        let sleepBlocks = sorted.filter { $0.stage != .awake }
        guard let firstSleepStart = sleepBlocks.first?.startEpochSec,
              let lastSleepEnd = sleepBlocks.last?.endEpochSec,
              lastSleepEnd > firstSleepStart else {
            let aw = max(awakeMinutes, 0)
            let cont = aw == 0 ? 100 : max(25, min(100, 100 - Int((Double(aw) * 0.75).rounded())))
            return (cont, 0)
        }

        var significantCount = 0
        var microCount = 0
        var interiorAwakeSec: Int64 = 0
        for s in sorted where s.stage == .awake {
            let w0 = max(s.startEpochSec, firstSleepStart)
            let w1 = min(s.endEpochSec, lastSleepEnd)
            let dur = w1 - w0
            guard dur > 0 else { continue }
            interiorAwakeSec += dur
            if dur >= 120 {
                significantCount += 1
            } else {
                microCount += 1
            }
        }

        let wasoMin = Int((Double(interiorAwakeSec) / 60.0).rounded())
        if significantCount == 0 && microCount == 0 && wasoMin == 0 {
            return (100, 0)
        }
        let sigPenalty = significantCount * 6
        let microPenalty = min(12, Int((Double(microCount) * 1.5).rounded()))
        let wasoPenalty = Int((Double(wasoMin) * 0.75).rounded())
        let cont = max(25, min(100, 100 - sigPenalty - microPenalty - wasoPenalty))
        return (cont, significantCount)
    }

    // MARK: - Bevel-Calibrated Sleep Score % (Strictly Measured Components + Age/Sex Restorative Targets + Circadian Consistency!)

    static func computeBevelSleepScore(
        asleepMinutes: Int,
        inBedMinutes: Int?,
        deepMinutes: Int?,
        remMinutes: Int?,
        awakeMinutes: Int?,
        awakeCount: Int,
        hrDipPct: Double?,
        targetMinutes: Double = 480.0,
        deepTargetPct: Double = 16.0,
        remTargetPct: Double = 20.0,
        consistencyPct: Int? = nil
    ) -> Int {
        var scoreSum = 0.0
        var weightSum = 0.0

        // 1. Duration (45% weight) — 100% at personalized targetMinutes
        let durScore = min(max(Double(asleepMinutes) / max(targetMinutes, 300.0), 0.10), 1.0) * 100.0
        scoreSum += 0.45 * durScore
        weightSum += 0.45

        // 2. Efficiency (15% weight) — only if inBedMinutes exists
        if let bed = inBedMinutes, bed > 0 {
            let effPct = min(max(Double(asleepMinutes) / Double(bed) * 100.0, 40.0), 100.0)
            // Bevel treats >= 94% efficiency as 100 score, 75% as ~50
            let effScore = min(max((effPct - 60.0) / 35.0, 0.0), 1.0) * 100.0
            scoreSum += 0.15 * effScore
            weightSum += 0.15
        }

        // 3. Restorative stages (REM + Deep, 20% weight) — targets adapt cleanly with age!
        if let d = deepMinutes, let r = remMinutes, (d + r) > 0, asleepMinutes > 0 {
            let deepPct = Double(d) / Double(asleepMinutes) * 100.0
            let remPct = Double(r) / Double(asleepMinutes) * 100.0
            let deepScore = min(max(deepPct / max(deepTargetPct, 10.0), 0.0), 1.0) * 100.0
            let remScore = min(max(remPct / max(remTargetPct, 14.0), 0.0), 1.0) * 100.0
            scoreSum += 0.20 * (0.5 * deepScore + 0.5 * remScore)
            weightSum += 0.20
        }

        // 4. Continuity (10% weight) — reward uninterrupted staged nights (awakeCount == 0 -> 100%) instead of dropping the weight!
        let hasStageTracking = (deepMinutes != nil || remMinutes != nil || inBedMinutes != nil || awakeMinutes != nil)
        if hasStageTracking {
            let aw = max(awakeMinutes ?? 0, 0)
            let contScore: Double = (awakeCount == 0 && aw == 0)
                ? 100.0
                : Double(max(25, min(100, 100 - awakeCount * 6 - Int((Double(aw) * 0.75).rounded()))))
            scoreSum += 0.10 * contScore
            weightSum += 0.10
        }

        // 5. Heart Rate Dip (10% weight) — only if real HR dip was measured
        if let dip = hrDipPct {
            let dipScore = min(max(dip / 15.0, 0.0), 1.0) * 100.0
            scoreSum += 0.10 * dipScore
            weightSum += 0.10
        }

        // 6. Circadian Sleep Consistency (8% weight when trailing schedule history exists; >= 82% scores 100!)
        if let cons = consistencyPct {
            let consScore = min(max((Double(cons) - 25.0) / 57.0, 0.0), 1.0) * 100.0
            scoreSum += 0.08 * consScore
            weightSum += 0.08
        }

        let finalScore = weightSum > 0 ? (scoreSum / weightSum) : durScore
        return min(max(Int(finalScore.rounded()), 10), 100)
    }

    /// Computes a personalized, continuous daily Optimal Strain target range (0..1):
    /// 1. Smooth continuous curve driven by exact Recovery % (zero staircase jumps at 45%/70%).
    /// 2. Anchored to the user's real trailing 28-day daily Strain baseline (blended with a healthy floor so
    ///    sedentary weeks never spiral to zero while respecting each athlete's real training volume).
    /// 3. Modulated downward by accumulated Cardio Training Load fatigue (EWMA), 3-day strain spikes, and sleep debt.
    /// 4. Uses age only as an initial prior that smoothly fades out once 14+ days of real user history exist.
    static func optimalTargetRange(
        for recoveryPct: Int,
        profile: UserPhysiologyProfile? = nil,
        baselineStrainPct: Double? = nil,
        baselineSampleCount: Int = 0,
        cardioLoadState: TrainingLoadState? = nil,
        sleepDebtMinutes: Int? = nil,
        recent3DayAvgStrainPct: Double? = nil,
        unhealthyVitalsCount: Int = 0
    ) -> ClosedRange<Double> {
        let r = min(max(Double(recoveryPct), 0.0), 100.0) / 100.0

        // 1. Continuous physiological recovery midpoint (18% at 0% rec -> 52% at 70% -> 68% at 100%)
        let recoveryMid = 0.18 + 0.50 * pow(r, 1.08)

        // 2. Personal 28-day strain baseline blend (ramps smoothly to 65% personal weight at 14+ real days)
        var mid = recoveryMid
        if let rawBase = baselineStrainPct, rawBase.isFinite, baselineSampleCount >= 3 {
            let historyWeight = min(Double(baselineSampleCount) / 14.0, 1.0) * 0.65
            // Gentle floor (24%) prevents a sick/sedentary week from collapsing healthy targets to near zero
            let effectiveBase = min(max(rawBase / 100.0, 0.24), 0.78)
            // Recovery multiplier scales around 1.0x at ~60% recovery (0.58x at 0% -> 1.28x at 100%)
            let recMultiplier = 0.58 + 0.70 * r
            // Safety ceiling ensures red recovery days never ask for excessive strain even for high-volume athletes
            let recoveryCeiling = 0.32 + 0.54 * r
            let personalMid = min(max(effectiveBase * recMultiplier, 0.16), recoveryCeiling)
            mid = (1.0 - historyWeight) * recoveryMid + historyWeight * personalMid
        }

        // 3. Cumulative fatigue modulation (EWMA Cardio Load + 3-day acute spike + Sleep Debt)
        if let state = cardioLoadState {
            switch state {
            case .overtraining:
                mid -= 0.14
            case .fatigued:
                mid -= 0.08
            case .productive, .calibrating:
                break
            case .maintaining:
                mid += 0.01
            case .peaking:
                if recoveryPct >= 60 { mid += 0.03 }
            case .detraining:
                if recoveryPct >= 55 { mid += 0.04 }
            }
        }

        if let r3 = recent3DayAvgStrainPct, let base = baselineStrainPct, r3 > base + 12.0 {
            let spikePenalty = min(((r3 - base) - 12.0) * 0.003, 0.06)
            mid -= spikePenalty
        }

        if let debt = sleepDebtMinutes, debt > 30 {
            let debtPenalty = min(Double(debt - 30) / 600.0, 0.08)
            mid -= debtPenalty
        }

        // 3b. WHOOP Health Monitor illness / physiological stress auto-protection when 2+ vitals deviate negatively!
        if unhealthyVitalsCount >= 3 {
            mid = min(mid - 0.20, 0.36)
        } else if unhealthyVitalsCount == 2 {
            mid = min(mid - 0.14, 0.44)
        }

        // 4. Age acts ONLY as a gentle calibration prior when history is sparse (fades to 0 at 14+ days!)
        if let p = profile {
            let agePriorWeight = max(0.0, 1.0 - Double(baselineSampleCount) / 14.0)
            if agePriorWeight > 0.01 {
                let age = p.effectiveAgeYears
                let ageShift: Double = {
                    if age < 25.0 { return 0.015 }
                    if age <= 45.0 { return 0.0 }
                    if age < 60.0 { return -0.03 }
                    return -0.06
                }()
                mid += ageShift * agePriorWeight
            }
        }

        // Dynamic band width: slightly narrower on low recovery (±9%), wider on high recovery (±12%)
        let halfWidth = 0.09 + 0.03 * r
        let rawLo = min(max(mid - halfWidth, 0.12), 0.72)
        let rawHi = min(max(mid + halfWidth, rawLo + 0.16), 0.88)
        let lo = (rawLo * 100.0).rounded() / 100.0
        let hi = max((rawHi * 100.0).rounded() / 100.0, lo + 0.16)
        return lo...min(hi, 0.90)
    }
}
