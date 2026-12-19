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
                let rate = frac * 0.64 * exp(banisterB * frac)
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
            return Double(durationMin) * frac * 0.64 * exp(banisterB * frac) * 1.15 * ageZoneFactor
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
        observedPeakHrBpm: Int = 0
    ) -> DailyStrainBreakdown? {
        let activeZoneMin = hrZoneMinutes.prefix(5).reduce(0) { $0 + max($1, 0) }
        let hasZones = activeZoneMin > 0
        let hasWorkouts = !workouts.isEmpty
        let kcal = max(activeKcal ?? 0, 0)
        guard hasZones || hasWorkouts || kcal >= 25 else { return nil }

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
        let passiveKcalLoad = nonWorkoutKcal > 0 ? (nonWorkoutKcal / max(bmr, 1100.0)) * 36.0 : 0.0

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
        observedPeakHrBpm: Int = 0
    ) -> (strain21: Double, strainPct: Int)? {
        guard let breakdown = computeBevelStrainBreakdown(
            profile: profile,
            rhrBpm: rhrBpm,
            hrZoneMinutes: hrZoneMinutes,
            workouts: workouts,
            activeKcal: activeKcal,
            historicalBest1RMByExercise: historicalBest1RMByExercise,
            observedPeakHrBpm: observedPeakHrBpm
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
                : Double(max(20, min(100, 100 - awakeCount * 7 - Int(Double(aw) * 0.8))))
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

    // MARK: - Preview Simulator (ONLY used before user imports Apple Health or connects a device; continuous energy!)

    static func generateTwoYearSimulatedHistory(profile: UserPhysiologyProfile, endDate: Date = Date()) -> [String: RealBiometricDaySummary] {
        let totalDays = 90 // Lightweight 90-day preview before real data is imported
        let norms = computePersonalizedNorms(profile: profile)
        let targetSleepMin = norms.sleepTargetHours * 60.0
        let cal = Calendar.current
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        let shortDtFmt = DateFormatter()
        shortDtFmt.locale = Locale(identifier: "es_ES")
        shortDtFmt.dateFormat = "dd/MM/yy"

        var map: [String: RealBiometricDaySummary] = [:]
        map.reserveCapacity(totalDays)
        var carriedEnergy: Double = 36.0

        for i in 0..<totalDays {
            let dayOffset = (totalDays - 1) - i
            guard let date = cal.date(byAdding: .day, value: -dayOffset, to: endDate) else { continue }
            let iso = fmt.string(from: date)
            let dayStartEpoch = Int64(cal.startOfDay(for: date).timeIntervalSince1970)

            let progress = Double(i) / Double(totalDays)
            let w1 = sin(Double(i) * 2.0 * .pi / 7.0)
            let w2 = cos(Double(i) * 2.0 * .pi / 28.0)
            let hash = ((i &* 1_103_515_245 &+ 12_345) >> 16) & 0x7FFF
            let noise = Double((hash % 200) - 100) / 100.0

            let hrv = AppleHealthExportImporter.round1(min(max(norms.hrvExpectedMs * 0.96 + progress * 6.5 + w2 * 4.0 + noise * 5.5, 18.0), 125.0))
            let rhr = AppleHealthExportImporter.round1(min(max(norms.restingHrExpected - progress * 2.0 - w2 * 1.1 + noise * 1.8, 40.0), 78.0))
            let respCenter = (norms.respLowRpm + norms.respHighRpm) / 2.0
            let resp = AppleHealthExportImporter.round1(min(max(respCenter + noise * 0.4, 11.5), 19.0))
            let spo2 = AppleHealthExportImporter.round1(min(max(norms.spo2LowPct + 1.4 + noise * 0.9, 93.5), 99.5))
            let tempDelta = AppleHealthExportImporter.round1(min(max(w2 * 0.14 + noise * 0.18, -0.4), 0.5))
            let tempAbs = AppleHealthExportImporter.round1(((norms.wristTempLowC + norms.wristTempHighC) / 2.0) + tempDelta)

            let weekday = cal.component(.weekday, from: date)
            let isWeekend = (weekday == 1 || weekday == 7)
            let asleepMin = min(max(Int((targetSleepMin * 0.94 + (isWeekend ? 26.0 : 0.0) + w1 * 16.0 + noise * 20.0).rounded()), 330), 600)
            let inBedMin = asleepMin + 16 + (hash % 12)
            let deepMin = Int((Double(asleepMin) * (norms.deepTargetPct / 100.0)).rounded())
            let remMin = Int((Double(asleepMin) * (norms.remTargetPct / 100.0)).rounded())
            let awakeMin = max(inBedMin - asleepMin, 6)
            let coreMin = max(asleepMin - deepMin - remMin, 110)
            let sleepPct = computeBevelSleepScore(
                asleepMinutes: asleepMin, inBedMinutes: inBedMin,
                deepMinutes: deepMin, remMinutes: remMin,
                awakeMinutes: awakeMin, awakeCount: 2, hrDipPct: 13.5,
                targetMinutes: targetSleepMin,
                deepTargetPct: norms.deepTargetPct,
                remTargetPct: norms.remTargetPct
            )

            let trainFactor: Double = switch weekday {
            case 2, 4, 6: 0.65
            case 3, 5: 0.48
            case 7: 0.78
            default: 0.22
            }
            let z1 = max(Int((14.0 + trainFactor * 22.0).rounded()), 4)
            let z2 = max(Int((8.0 + trainFactor * 18.0).rounded()), 0)
            let z3 = max(Int((trainFactor * 12.0).rounded()), 0)
            let z4 = max(Int(((trainFactor - 0.5) * 10.0).rounded()), 0)
            let zones = [z1, z2, z3, z4, 0]

            let wTitle: String? = switch weekday {
            case 2: "Entrenamiento de fuerza"
            case 3: "Carrera base"
            case 4: "Fuerza tren inferior"
            case 6: "Cardio + intervalos"
            case 7: "Tirada larga"
            default: nil
            }
            let wDur = wTitle != nil ? min(max(z1 + z2 + z3 + z4, 35), 82) : 0
            let wKcal = wTitle != nil ? (wDur * 8 + 60) : 0
            let wStrain = wTitle != nil ? computeWorkoutStrain(durationMin: wDur, kcal: wKcal, avgHrBpm: 142, rhrBpm: rhr) : (0.0, 0)
            let workouts: [EffortEventItem] = wTitle.map {
                [EffortEventItem(
                    id: "sim_\(dayOffset)",
                    title: $0,
                    timeRange: "18:00 - \(18 + wDur / 60):\(String(format: "%02d", wDur % 60))",
                    durationMin: wDur,
                    avgHrBpm: 142,
                    strainScore: wStrain.0,
                    strainPct: wStrain.1,
                    categoryLabel: $0.contains("Fuerza") || $0.contains("fuerza") ? "Fuerza" : "Cardio",
                    kcal: wKcal,
                    dateIso: iso
                )]
            } ?? []

            let activeKcal = wKcal + 280 + (hash % 180)
            let strainTuple = computeBevelStrain(profile: profile, rhrBpm: rhr, hrZoneMinutes: zones, workouts: workouts, activeKcal: Double(activeKcal)) ?? (4.0, 20)

            let recPct = computeBevelRecoveryPercent(
                hrvMs: hrv, rhrBpm: rhr, respRpm: resp, spo2Pct: spo2,
                wristTempDeltaC: tempDelta,
                lnHrvBaseline: PersonalBaselineStats(mean: log(max(norms.hrvExpectedMs, 15.0)), sigma: 0.20, count: 30),
                rhrBaseline: PersonalBaselineStats(mean: norms.restingHrExpected, sigma: 3.0, count: 30),
                respBaseline: PersonalBaselineStats(mean: respCenter, sigma: 0.7, count: 30),
                profile: profile
            ) ?? 65
            let stressBase = min(max(Int((22.0 + (100.0 - Double(recPct)) * 0.22 + Double(strainTuple.strainPct) * 0.18).rounded()), 12), 68)

            // Continuous 5-minute stress & energy (carries carriedEnergy seamlessly across midnight!)
            var stress5m: [TimedBiometricPoint] = []
            var energy5m: [TimedBiometricPoint] = []
            var curE = carriedEnergy
            let sleepPeakTarget = min(max(Double(recPct) * 0.96 + 8.0, 62.0), 99.0)

            if dayOffset <= 14 {
                stress5m.reserveCapacity(288)
                energy5m.reserveCapacity(288)
                let sleepEndSlot = 96 // 08:00
                let sleepStartSlot = 6 // 00:30
                let chargeStep = max((sleepPeakTarget - curE) / Double(sleepEndSlot - sleepStartSlot), 0.25)

                for slot in 0..<288 {
                    let minOfDay = slot * 5
                    let isSleep = slot >= sleepStartSlot && slot <= sleepEndSlot
                    let isWk = wTitle != nil && slot >= 216 && slot <= 228
                    let wave = sin(Double(slot) * 0.35 + Double(dayOffset)) * 5.0 + cos(Double(slot) * 0.14) * 3.0
                    let st = AppleHealthExportImporter.round1(min(max((isSleep ? 9.0 : (isWk ? 74.0 : Double(stressBase))) + wave, 2.0), 94.0))
                    let ep = dayStartEpoch + Int64(minOfDay * 60)
                    stress5m.append(TimedBiometricPoint(minuteOfDay: minOfDay, value: st, epochSec: ep))

                    if isSleep {
                        curE = min(sleepPeakTarget, curE + chargeStep)
                    } else {
                        let drain = 0.08 + (st / 100.0) * 0.62 + (isWk ? 0.55 : 0.0)
                        curE = max(5.0, curE - drain)
                    }
                    energy5m.append(TimedBiometricPoint(minuteOfDay: minOfDay, value: AppleHealthExportImporter.round1(curE), epochSec: ep))
                }
            } else {
                curE = max(12.0, min(95.0, sleepPeakTarget - Double(strainTuple.strainPct) * 0.72))
            }
            carriedEnergy = curE

            var sleepDetail: SleepSessionDetail? = nil
            if dayOffset <= 14 {
                let startMin = 30
                let sleepStartEpoch = dayStartEpoch + Int64(startMin * 60)
                let sleepEndEpoch = sleepStartEpoch + Int64(inBedMin * 60)
                let endMin = (startMin + inBedMin) % 1440
                let startLabel = String(format: "%d:%02d", startMin / 60, startMin % 60)
                let endLabel = String(format: "%d:%02d", endMin / 60, endMin % 60)

                var stages: [SleepStageBlock] = []
                let pattern: [(SleepStageKind, Double)] = [
                    (.core, 0.08), (.deep, 0.11), (.core, 0.10), (.awake, 0.02),
                    (.core, 0.12), (.rem, 0.09), (.core, 0.13), (.deep, 0.07),
                    (.core, 0.11), (.rem, 0.08), (.awake, 0.02), (.core, 0.07)
                ]
                var cursor = sleepStartEpoch
                let totalSpan = Double(sleepEndEpoch - sleepStartEpoch)
                for (pIdx, seg) in pattern.enumerated() {
                    let dur = Int64((totalSpan * seg.1).rounded())
                    let next = min(cursor + dur, sleepEndEpoch)
                    stages.append(SleepStageBlock(id: "sim_st_\(dayOffset)_\(pIdx)", stage: seg.0, startEpochSec: cursor, endEpochSec: next))
                    cursor = next
                }

                var hrPts: [TimedBiometricPoint] = []
                for m in stride(from: 0, through: inBedMin, by: 6) {
                    let ep = sleepStartEpoch + Int64(m * 60)
                    let v = AppleHealthExportImporter.round1(rhr + 1.5 + sin(Double(m) * 0.04) * 3.4)
                    hrPts.append(TimedBiometricPoint(minuteOfDay: (startMin + m) % 1440, value: v, epochSec: ep))
                }
                var hrvPts: [TimedBiometricPoint] = []
                for m in stride(from: 45, through: max(inBedMin - 20, 45), by: 95) {
                    let ep = sleepStartEpoch + Int64(m * 60)
                    let v = AppleHealthExportImporter.round1(hrv + sin(Double(m) * 0.02) * 12.0)
                    hrvPts.append(TimedBiometricPoint(minuteOfDay: (startMin + m) % 1440, value: v, epochSec: ep))
                }
                var respPts: [TimedBiometricPoint] = []
                for m in stride(from: 10, through: inBedMin, by: 16) {
                    let ep = sleepStartEpoch + Int64(m * 60)
                    let v = AppleHealthExportImporter.round1(resp + sin(Double(m) * 0.06) * 0.9)
                    respPts.append(TimedBiometricPoint(minuteOfDay: (startMin + m) % 1440, value: v, epochSec: ep))
                }
                var spo2Pts: [TimedBiometricPoint] = []
                for m in stride(from: 35, through: inBedMin, by: 55) {
                    let ep = sleepStartEpoch + Int64(m * 60)
                    let v = AppleHealthExportImporter.round1(min(max(spo2 + cos(Double(m) * 0.05) * 1.2, 93.5), 99.5))
                    spo2Pts.append(TimedBiometricPoint(minuteOfDay: (startMin + m) % 1440, value: v, epochSec: ep))
                }

                sleepDetail = SleepSessionDetail(
                    startEpochSec: sleepStartEpoch,
                    endEpochSec: sleepEndEpoch,
                    startTimeLabel: startLabel,
                    endTimeLabel: endLabel,
                    startDateTimeLabel: "\(shortDtFmt.string(from: date)) a las \(startLabel)",
                    sourceName: "Vista previa",
                    awakeSeconds: awakeMin * 60,
                    remSeconds: remMin * 60,
                    coreSeconds: coreMin * 60,
                    deepSeconds: deepMin * 60,
                    latencyMinutes: 7,
                    efficiencyPct: min(max(Int((Double(asleepMin) / Double(max(inBedMin, 1)) * 100.0).rounded()), 60), 99),
                    hrDipPct: 13.5,
                    continuityPct: 92,
                    stages: stages,
                    sleepHrSamples: hrPts,
                    sleepHrvSamples: hrvPts,
                    sleepRespSamples: respPts,
                    sleepSpo2Samples: spo2Pts
                )
            }

            map[iso] = RealBiometricDaySummary(
                dateIso: iso,
                liveHrBpm: Int(rhr.rounded()) + 16,
                restingHrBpm: rhr,
                hrvMs: hrv,
                respRateRpm: resp,
                wristTempDeltaC: tempDelta,
                wristTempAbsoluteC: tempAbs,
                spo2Percent: spo2,
                asleepMinutes: asleepMin,
                inBedMinutes: inBedMin,
                deepMinutes: deepMin,
                remMinutes: remMin,
                coreMinutes: coreMin,
                awakeMinutes: awakeMin,
                sleepPct: sleepPct,
                sleepDebtMinutes: max(Int(targetSleepMin.rounded()) - asleepMin, 0),
                sleepSession: sleepDetail,
                strain21: strainTuple.strain21,
                strainPct: strainTuple.strainPct,
                recoveryPct: recPct,
                stressScore: stressBase,
                energyBankPercent: Int(curE.rounded()),
                stepsCount: max(norms.dailyStepsGoal - 1200 + (hash % 3800), 3000),
                vo2MaxMlKgMin: AppleHealthExportImporter.round1(norms.vo2GoodThreshold + progress * 2.2),
                hrRecoveryBpm: AppleHealthExportImporter.round1(Double(norms.hrrGoodThresholdBpm) + progress * 2.5),
                activeKcal: activeKcal,
                daylightMinutes: 25 + (hash % 30),
                sleepNoiseOver50Db: (hash % 5 == 0),
                bodyWeightKg: profile.weightKg,
                hrZoneMinutes: zones,
                stressSeries24h: [],
                energySeries24h: [],
                stressSamples5m: stress5m,
                energySamples5m: energy5m,
                strengthMinutes: (wTitle?.localizedCaseInsensitiveContains("fuerza") == true) ? wDur : 0,
                workouts: workouts
            )
        }
        return map
    }

    // MARK: - Acute/Chronic EWMA Training Load Engine (Cardio & Muscular — Matches Bevel 7-State Breakdown!)

    /// Computes genuine Bevel-style Acute (7d EWMA) vs Chronic (42d EWMA) Cardio or Muscular Training Load
    /// strictly from real pre-logarithmic TRIMP / Power TSS, HR zones, real profile body weight, and logged strength sets.
    static func computeTrainingLoadAnalysis(
        tab: TrainingLoadTab,
        history: [String: RealBiometricDaySummary],
        strengthLogs: [StrengthLoggedSet],
        anchorDate: Date,
        spanDays: Int,
        windowPageOffset: Int,
        profile: UserPhysiologyProfile = UserPhysiologyProfile()
    ) -> TrainingLoadAnalysis {
        let cal = Calendar.current
        let anchorStart = cal.startOfDay(for: anchorDate)
        let windowEnd = cal.date(byAdding: .day, value: -(windowPageOffset * spanDays), to: anchorStart) ?? anchorStart
        let windowStart = cal.date(byAdding: .day, value: -(spanDays - 1), to: windowEnd) ?? windowEnd
        // Warmup 56 days prior to windowStart so 42-day chronic CTL EWMA & calibration status are causal and smooth
        let warmupDays = 56
        let simStart = cal.date(byAdding: .day, value: -warmupDays, to: windowStart) ?? windowStart
        let totalSimDays = (cal.dateComponents([.day], from: simStart, to: windowEnd).day ?? (spanDays + warmupDays)) + 1

        let isoFmt = DateFormatter()
        isoFmt.locale = Locale(identifier: "en_US_POSIX")
        isoFmt.dateFormat = "yyyy-MM-dd"
        let shortFmt = DateFormatter()
        shortFmt.locale = Locale(identifier: "es_ES")
        shortFmt.dateFormat = spanDays >= 180 ? "MMM yy" : "d MMM"

        let setsByDay = Dictionary(grouping: strengthLogs.filter(\.completed), by: \.dateIso)
        let firstHistoryIso = history.keys.sorted().first ?? isoFmt.string(from: anchorStart)
        let observedPeak = computeObservedPeakHrBpm(history: Array(history.values), profile: profile)
        let norms = computePersonalizedNorms(profile: profile, observedPeakHrBpm: observedPeak)
        let maxHr = Double(norms.maxHrBpm)
        let defaultRhr = norms.restingHrExpected
        let userWeightKg = max(profile.weightKg, 40.0)

        // Bevel / Banister standard: ATL = 7 days, CTL = 42 days (6 weeks)
        let alphaAcute = 2.0 / (7.0 + 1.0)
        let alphaChronic = 2.0 / (42.0 + 1.0)
        var acute = 0.0
        var chronic = 0.0
        var activeDaysSeen = 0
        var anyDataFound = false

        var windowPoints: [TrainingLoadDayPoint] = []
        windowPoints.reserveCapacity(spanDays)

        for offset in 0..<max(totalSimDays, 1) {
            guard let dt = cal.date(byAdding: .day, value: offset, to: simStart) else { continue }
            let iso = isoFmt.string(from: dt)
            let summary = history[iso]

            let dailyStimulus: Double
            if tab == .cardio {
                if let d = summary {
                    let dayRhr = d.restingHrBpm ?? defaultRhr
                    // Pre-logarithmic Power TSS / Banister TRIMP preserves linear proportionality for long endurance sessions!
                    let workoutStim = d.workouts.reduce(0.0) { acc, w in
                        acc + computeRawCardioTrimpForTrainingLoad(
                            workout: w,
                            profile: profile,
                            rhrBpm: dayRhr,
                            maxHrBpm: maxHr
                        )
                    }
                    let zoneSum = d.hrZoneMinutes.reduce(0, +)
                    let zoneStim: Double = {
                        guard zoneSum > 0 else { return 0 }
                        let weights = [0.22, 0.48, 0.85, 1.35, 1.95]
                        return d.hrZoneMinutes.prefix(5).enumerated().reduce(0.0) { $0 + Double($1.element) * weights[$1.offset] } * 0.55
                    }()
                    dailyStimulus = workoutStim > 0 ? max(workoutStim, zoneStim * 0.85) : zoneStim
                } else {
                    dailyStimulus = 0.0
                }
            } else {
                // Muscular load: biomechanical logged exercises (using real userWeightKg!) + real strength workouts + logged sets
                let wkStrengthStim: Double = (summary?.workouts ?? []).reduce(0.0) { acc, w in
                    if let exList = w.loggedExercises, !exList.isEmpty {
                        let bioLoad = computeBiomechanicalMuscularLoad(for: w, userWeightKg: userWeightKg)
                        return acc + bioLoad * 0.85
                    }
                    let isStr = w.categoryLabel.localizedCaseInsensitiveContains("fuerza")
                        || w.title.localizedCaseInsensitiveContains("fuerza")
                        || w.title.localizedCaseInsensitiveContains("strength")
                        || w.title.localizedCaseInsensitiveContains("core")
                    guard isStr else { return acc }
                    let base = max(Double(w.strainPct) * 1.45, Double(w.durationMin) * 0.88)
                    return acc + base
                }
                let daySets = setsByDay[iso] ?? []
                let loggedStim: Double = daySets.isEmpty ? 0.0 : (Double(daySets.count) * 1.85 + daySets.reduce(0.0) { $0 + Double($1.reps) * $1.weightKg } / 260.0)
                let minFallback = (wkStrengthStim == 0 && (summary?.strengthMinutes ?? 0) > 0) ? Double(summary?.strengthMinutes ?? 0) * 0.85 : 0.0
                dailyStimulus = max(wkStrengthStim, max(loggedStim, minFallback))
            }

            if dailyStimulus > 0.5 {
                activeDaysSeen += 1
                anyDataFound = true
            }

            acute = alphaAcute * dailyStimulus + (1.0 - alphaAcute) * acute
            chronic = alphaChronic * dailyStimulus + (1.0 - alphaChronic) * chronic

            let optLow = max((chronic * 0.78).rounded(), chronic > 0.4 ? 1.0 : 0.0)
            let optHigh = max((chronic * 1.32).rounded(), optLow + (chronic > 0.4 ? 1.0 : 0.0))

            let daysSinceFirst: Int = {
                guard let fDt = isoFmt.date(from: firstHistoryIso) else { return 0 }
                return max(cal.dateComponents([.day], from: cal.startOfDay(for: fDt), to: dt).day ?? 0, 0)
            }()

            let state: TrainingLoadState
            if daysSinceFirst < 21 || activeDaysSeen < 5 || chronic < 1.2 {
                state = .calibrating
            } else {
                let ratio = acute / max(chronic, 0.8)
                if ratio < 0.65 {
                    state = .detraining
                } else if ratio < 0.82 && chronic >= 10.0 {
                    state = .peaking
                } else if ratio < 1.02 {
                    state = .maintaining
                } else if ratio <= 1.32 {
                    state = .productive
                } else if tab == .cardio && ratio <= 1.56 {
                    state = .fatigued
                } else {
                    state = .overtraining
                }
            }

            if dt >= windowStart && dt <= windowEnd {
                windowPoints.append(
                    TrainingLoadDayPoint(
                        dateIso: iso,
                        shortDateLabel: shortFmt.string(from: dt).replacingOccurrences(of: ".", with: ""),
                        load: AppleHealthExportImporter.round1(acute),
                        optLow: optLow,
                        optHigh: optHigh,
                        state: state
                    )
                )
            }
        }

        let order = tab == .cardio ? TrainingLoadState.cardioOrder : TrainingLoadState.muscularOrder
        let totalPts = max(windowPoints.count, 1)
        let breakdown: [TrainingLoadBreakdownRow] = order.map { st in
            let cnt = windowPoints.filter { $0.state == st }.count
            let pct = windowPoints.isEmpty ? 0 : Int((Double(cnt) / Double(totalPts) * 100.0).rounded())
            return TrainingLoadBreakdownRow(state: st, days: cnt, percent: pct)
        }

        let latest = windowPoints.last
        let curLoad = Int((latest?.load ?? 0).rounded())
        let optL = Int((latest?.optLow ?? 0).rounded())
        let optH = max(Int((latest?.optHigh ?? 0).rounded()), optL + (anyDataFound ? 1 : 0))
        let peakInWindow = Int(ceil(max(Double(max(curLoad, optH)) * 1.4, (windowPoints.map(\.load).max() ?? 0) * 1.15)))
        let gaugeMax = max(peakInWindow, tab == .cardio ? 6 : 12)

        return TrainingLoadAnalysis(
            tab: tab,
            currentLoad: curLoad,
            currentState: latest?.state ?? .calibrating,
            optimalLow: optL,
            optimalHigh: optH,
            gaugeMax: gaugeMax,
            points: windowPoints,
            breakdown: breakdown,
            hasAnyData: anyDataFound,
            chronicLoad: AppleHealthExportImporter.round1(chronic)
        )
    }

    // MARK: - 5-Segment Standardized Cohort Evaluators (VO₂ máx. & HRR — Exact Bevel Thresholds)

    static func standardizeVo2Max(_ value: Double, profile: UserPhysiologyProfile) -> StandardizedBandEvaluation {
        let age = profile.effectiveAgeYears
        let isFemale = profile.sex == .female
        let isNonBinary = profile.sex == .nonBinary
        let decadeShift = (max(0.0, age - 24.0) / 10.0) * 3.2
        // FRIEND / ACSM / Bevel 5-band thresholds (20-29 Male 40.1..61.8, Female 33.0..51.0, NonBinary midpoint)
        let b1 = isNonBinary ? 36.55 : (isFemale ? 33.0 : 40.1)
        let b2 = isNonBinary ? 43.75 : (isFemale ? 39.5 : 48.0)
        let b3 = isNonBinary ? 50.20 : (isFemale ? 45.2 : 55.2)
        let b4 = isNonBinary ? 56.40 : (isFemale ? 51.0 : 61.8)
        let t1 = AppleHealthExportImporter.round1(max(b1 - decadeShift, 18.0))
        let t2 = AppleHealthExportImporter.round1(max(b2 - decadeShift, 22.0))
        let t3 = AppleHealthExportImporter.round1(max(b3 - decadeShift, 26.0))
        let t4 = AppleHealthExportImporter.round1(max(b4 - decadeShift, 30.0))

        let fmt: (Double) -> String = { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) }
        let labels = ["<\(fmt(t1))", fmt(t1), fmt(t2), fmt(t3), ">\(fmt(t4))"]

        let segIdx: Int
        let title: String
        let color: Color
        let ptr: Double
        if value < t1 {
            segIdx = 0; title = "Bajo"; color = BevelColors.coralHigh
            ptr = min(max(value / max(t1, 1.0) * 0.19, 0.04), 0.19)
        } else if value < t2 {
            segIdx = 1; title = "Aceptable"; color = BevelColors.amberStart
            ptr = 0.20 + min(max((value - t1) / max(t2 - t1, 1.0), 0), 1) * 0.20
        } else if value < t3 {
            segIdx = 2; title = "Bueno"; color = BevelColors.greenPrimary
            ptr = 0.40 + min(max((value - t2) / max(t3 - t2, 1.0), 0), 1) * 0.20
        } else if value < t4 {
            segIdx = 3; title = "Excelente"; color = BevelColors.bioTeal
            ptr = 0.60 + min(max((value - t3) / max(t4 - t3, 1.0), 0), 1) * 0.20
        } else {
            segIdx = 4; title = "Superior"; color = BevelColors.skyBlue
            ptr = 0.80 + min(max((value - t4) / 10.0, 0), 1) * 0.16
        }

        let ageBand: String = {
            if age < 20 { return "0 - 19" }
            if age < 30 { return "20 - 29" }
            if age < 40 { return "30 - 39" }
            if age < 50 { return "40 - 49" }
            if age < 60 { return "50 - 59" }
            return "60+"
        }()
        let sexWord = isFemale ? "mujeres" : (profile.sex == .male ? "hombres" : "adultos")
        return StandardizedBandEvaluation(
            labels: labels,
            activeSegmentIndex: segIdx,
            categoryTitle: title,
            pointerFraction: ptr,
            cohortSubtitle: "Estandarizado para \(ageBand) \(sexWord)",
            activeColor: color
        )
    }

    static func standardizeHrRecovery(_ bpm: Double, profile: UserPhysiologyProfile) -> StandardizedBandEvaluation {
        let age = profile.effectiveAgeYears
        let ageDrop = max(0.0, age - 29.0) * 0.22
        let t1 = AppleHealthExportImporter.round1(max(15.0 - ageDrop * 0.4, 10.0))
        let t2 = AppleHealthExportImporter.round1(max(32.0 - ageDrop * 0.7, 20.0))
        let t3 = AppleHealthExportImporter.round1(max(40.0 - ageDrop * 0.8, 28.0))
        let t4 = AppleHealthExportImporter.round1(max(49.0 - ageDrop * 0.9, 36.0))

        let fmt: (Double) -> String = { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) }
        let labels = ["<\(fmt(t1))", fmt(t1), fmt(t2), fmt(t3), ">\(fmt(t4))"]

        let segIdx: Int
        let title: String
        let color: Color
        let ptr: Double
        if bpm < t1 {
            segIdx = 0; title = "Bajo"; color = BevelColors.coralHigh
            ptr = min(max(bpm / max(t1, 1.0) * 0.19, 0.04), 0.19)
        } else if bpm < t2 {
            segIdx = 1; title = "Aceptable"; color = BevelColors.amberStart
            ptr = 0.20 + min(max((bpm - t1) / max(t2 - t1, 1.0), 0), 1) * 0.20
        } else if bpm < t3 {
            segIdx = 2; title = "Bueno"; color = BevelColors.greenPrimary
            ptr = 0.40 + min(max((bpm - t2) / max(t3 - t2, 1.0), 0), 1) * 0.20
        } else if bpm < t4 {
            segIdx = 3; title = "Excelente"; color = BevelColors.bioTeal
            ptr = 0.60 + min(max((bpm - t3) / max(t4 - t3, 1.0), 0), 1) * 0.20
        } else {
            segIdx = 4; title = "Superior"; color = BevelColors.skyBlue
            ptr = 0.80 + min(max((bpm - t4) / 14.0, 0), 1) * 0.16
        }

        let ageBand: String = {
            if age < 30 { return "0 - 29" }
            if age < 40 { return "30 - 39" }
            if age < 50 { return "40 - 49" }
            if age < 60 { return "50 - 59" }
            return "60+"
        }()
        return StandardizedBandEvaluation(
            labels: labels,
            activeSegmentIndex: segIdx,
            categoryTitle: title,
            pointerFraction: ptr,
            cohortSubtitle: "Estandarizado para \(ageBand)",
            activeColor: color
        )
    }

    // MARK: - 7-Day Rolling Average Multi-Period Trend Analysis (3d / 7d / 14d / 30d / 90d)

    static func computeMultiPeriodTrendRows(
        history: [String: RealBiometricDaySummary],
        anchorDate: Date,
        extractor: (RealBiometricDaySummary) -> Double?
    ) -> [MetricTrendPeriodRow] {
        let cal = Calendar.current
        let isoFmt = DateFormatter()
        isoFmt.locale = Locale(identifier: "en_US_POSIX")
        isoFmt.dateFormat = "yyyy-MM-dd"
        let anchor = cal.startOfDay(for: anchorDate)

        // Extract dated values up to anchorDate across last 120 days
        var dated: [(dayIndex: Int, value: Double)] = []
        for back in (0..<120).reversed() {
            guard let dt = cal.date(byAdding: .day, value: -back, to: anchor) else { continue }
            let iso = isoFmt.string(from: dt)
            if let v = history[iso].flatMap(extractor), v.isFinite {
                dated.append((119 - back, v))
            }
        }

        let periods = [3, 7, 14, 30, 90]
        guard !dated.isEmpty else {
            return periods.map { MetricTrendPeriodRow(id: $0, periodDays: $0, delta: nil, sparklinePoints: []) }
        }

        // Build daily linearly interpolated series across short gaps (<= 14 days) so multi-month gaps never fabricate fake straight lines!
        guard let firstDay = dated.first?.dayIndex, let lastDay = dated.last?.dayIndex else {
            return periods.map { MetricTrendPeriodRow(id: $0, periodDays: $0, delta: nil, sparklinePoints: []) }
        }
        var daily: [Double?] = Array(repeating: nil, count: 120)
        for idx in 0..<dated.count {
            let cur = dated[idx]
            daily[cur.dayIndex] = cur.value
            if idx + 1 < dated.count {
                let nxt = dated[idx + 1]
                let gap = nxt.dayIndex - cur.dayIndex
                if gap > 1 && gap <= 14 {
                    for step in 1..<gap {
                        let frac = Double(step) / Double(gap)
                        daily[cur.dayIndex + step] = cur.value + (nxt.value - cur.value) * frac
                    }
                }
            }
        }

        // 7-day trailing rolling average at each day
        var rolling7: [Double?] = Array(repeating: nil, count: 120)
        for d in firstDay...lastDay {
            let lo = max(firstDay, d - 6)
            let vals = (lo...d).compactMap { daily[$0] }
            if !vals.isEmpty {
                rolling7[d] = vals.reduce(0, +) / Double(vals.count)
            }
        }

        return periods.map { p in
            let endIdx = lastDay
            let startIdx = max(firstDay, endIdx - p)
            let slice = (startIdx...endIdx).compactMap { rolling7[$0] }
            guard slice.count >= 2, let firstV = slice.first, let lastV = slice.last else {
                return MetricTrendPeriodRow(id: p, periodDays: p, delta: nil, sparklinePoints: [])
            }
            let delta = AppleHealthExportImporter.round1(lastV - firstV)
            return MetricTrendPeriodRow(id: p, periodDays: p, delta: delta, sparklinePoints: slice)
        }
    }

    // MARK: - 6-Zone Heart Rate Thresholds (Z0..Z5 Karvonen / Tanaka + Observed FCmax)

    static func hrZoneRangesBpm(
        profile: UserPhysiologyProfile,
        restingHrBpm: Double?,
        observedPeakHrBpm: Int = 0
    ) -> [(zone: Int, low: Int, high: Int)] {
        let maxHr = Double(computeMaxHeartRate(profile: profile, observedPeakBpm: observedPeakHrBpm))
        let rawRhr = restingHrBpm ?? computePersonalizedNorms(profile: profile, observedPeakHrBpm: observedPeakHrBpm).restingHrExpected
        let rhr = min(max(rawRhr, 38.0), 95.0)
        let hrr = max(maxHr - rhr, 40.0)
        let z1Low = Int((rhr + hrr * 0.50).rounded())
        let z2Low = Int((rhr + hrr * 0.60).rounded())
        let z3Low = Int((rhr + hrr * 0.70).rounded())
        let z4Low = Int((rhr + hrr * 0.80).rounded())
        let z5Low = Int((rhr + hrr * 0.90).rounded())
        let zMax = Int(maxHr.rounded())
        return [
            (0, Int(rhr.rounded()), max(z1Low - 1, Int(rhr.rounded()) + 10)),
            (1, z1Low, max(z2Low - 1, z1Low + 5)),
            (2, z2Low, max(z3Low - 1, z2Low + 5)),
            (3, z3Low, max(z4Low - 1, z3Low + 5)),
            (4, z4Low, max(z5Low - 1, z4Low + 5)),
            (5, z5Low, max(zMax, z5Low + 5))
        ]
    }

    // MARK: - 20-Muscle Anatomical Freshness & Load Engine (Zero Fabricated Workouts!)

    static func computeMuscleGroupSnapshots(
        history: [String: RealBiometricDaySummary],
        strengthLogs: [StrengthLoggedSet],
        anchorDate: Date,
        recentProteinGPerKg: Double? = nil
    ) -> [MuscleGroupSnapshot] {
        let cal = Calendar.current
        let anchorStart = cal.startOfDay(for: anchorDate)
        let isoFmt = DateFormatter()
        isoFmt.locale = Locale(identifier: "en_US_POSIX")
        isoFmt.dateFormat = "yyyy-MM-dd"

        // Anatomical muscle recovery time constants (tau in hours):
        // Large compound groups recover slower (~66–72h) vs smaller isolation/stabilizer groups (~40–48h)
        func recoveryTauHours(for muscle: MuscleGroupKind) -> Double {
            switch muscle {
            case .cuadriceps, .isquiotibiales, .gluteos, .lumbares:
                return 68.0
            case .pectorales, .dorsales, .espaldaAlta, .aductores, .abductores:
                return 58.0
            case .hombros, .trapecio, .triceps, .flexoresCadera:
                return 48.0
            case .biceps, .antebrazo, .pantorrillas, .abdominales, .oblicuos, .cuello, .manguitoRotador:
                return 42.0
            }
        }

        // Modulate recovery speed modestly by recent 3-day Recovery % & protein adequacy (g/kg)
        let recent3Recs: [Double] = (0..<3).compactMap { back -> Double? in
            guard let dt = cal.date(byAdding: .day, value: -back, to: anchorStart),
                  let r = history[isoFmt.string(from: dt)]?.recoveryPct else { return nil }
            return Double(r)
        }
        let recSpeedFactor: Double = {
            guard !recent3Recs.isEmpty else { return 1.0 }
            let avgRec = recent3Recs.reduce(0, +) / Double(recent3Recs.count)
            // 85% recovery -> ~10% faster clearance; 35% recovery -> ~15% slower clearance
            return min(max(1.0 + (avgRec - 65.0) * 0.0045, 0.82), 1.15)
        }()
        let proteinSpeedFactor: Double = {
            guard let gkg = recentProteinGPerKg, gkg > 0.3 else { return 1.0 }
            if gkg >= 1.6 { return 1.06 }
            if gkg < 1.1 { return 0.90 }
            return 1.0
        }()
        let globalSpeedMult = recSpeedFactor * proteinSpeedFactor

        var fatigueMap: [MuscleGroupKind: Double] = [:]
        var setsMap: [MuscleGroupKind: Int] = [:]
        var volMap: [MuscleGroupKind: Double] = [:]
        var trainedCountMap: [MuscleGroupKind: Int] = [:]
        var loadMap: [MuscleGroupKind: Double] = [:]

        // Look back 14 days for anatomical freshness decay and 30 days for volume/load
        let setsByDay = Dictionary(grouping: strengthLogs.filter(\.completed), by: \.dateIso)

        for back in 0..<30 {
            guard let dt = cal.date(byAdding: .day, value: -back, to: anchorStart) else { continue }
            let iso = isoFmt.string(from: dt)
            let hoursAgo = Double(back * 24 + 12)
            let loadDecay = exp(-Double(back) / 10.0)

            // 1. Explicit logged strength sets (exact exercise -> muscle mapping!)
            if let daySets = setsByDay[iso] {
                for s in daySets {
                    let vol = Double(s.reps) * max(s.weightKg, 10.0)
                    for m in s.primaryMuscles {
                        let decay = exp(-(hoursAgo * globalSpeedMult) / recoveryTauHours(for: m))
                        setsMap[m, default: 0] += 1
                        volMap[m, default: 0] += vol
                        trainedCountMap[m, default: 0] += 1
                        loadMap[m, default: 0] += (4.5 + vol / 220.0) * loadDecay
                        if back < 14 {
                            fatigueMap[m, default: 0] += (11.5 + min(vol / 180.0, 9.0)) * decay
                        }
                    }
                    for m in s.secondaryMuscles {
                        let decay = exp(-(hoursAgo * globalSpeedMult) / recoveryTauHours(for: m))
                        volMap[m, default: 0] += vol * 0.4
                        trainedCountMap[m, default: 0] += 1
                        loadMap[m, default: 0] += (2.0 + vol / 440.0) * loadDecay
                        if back < 14 {
                            fatigueMap[m, default: 0] += (5.2 + min(vol / 380.0, 4.5)) * decay
                        }
                    }
                }
            }

            // 2. Synced HealthKit / Shortcuts workouts (skip logged strength workouts when explicit setsByDay already accounted for them to avoid 2× fatigue!)
            let hasExplicitStrengthSets = !(setsByDay[iso]?.isEmpty ?? true)
            if let day = history[iso] {
                for w in day.workouts {
                    if hasExplicitStrengthSets && w.categoryLabel == "Fuerza" && (w.totalSets != nil || w.targetMuscles != nil) {
                        continue
                    }
                    let mapping = inferMusclesForWorkout(w)
                    let baseStim = max(Double(w.strainPct) * 1.15, Double(w.durationMin) * 0.65)
                    for m in mapping.primary {
                        let decay = exp(-(hoursAgo * globalSpeedMult) / recoveryTauHours(for: m))
                        trainedCountMap[m, default: 0] += 1
                        loadMap[m, default: 0] += baseStim * 0.45 * loadDecay
                        if back < 14 {
                            fatigueMap[m, default: 0] += baseStim * 1.05 * decay
                        }
                    }
                    for m in mapping.secondary {
                        let decay = exp(-(hoursAgo * globalSpeedMult) / recoveryTauHours(for: m))
                        trainedCountMap[m, default: 0] += 1
                        loadMap[m, default: 0] += baseStim * 0.22 * loadDecay
                        if back < 14 {
                            fatigueMap[m, default: 0] += baseStim * 0.48 * decay
                        }
                    }
                }
            }
        }

        return MuscleGroupKind.allCases.map { muscle in
            let trained = trainedCountMap[muscle, default: 0] > 0
            let rawFatigue = fatigueMap[muscle, default: 0]
            let freshness = min(max(Int((100.0 - min(rawFatigue, 88.0)).rounded()), 12), 100)
            let state: MuscleFreshnessState
            if !trained {
                state = .calibrating
            } else if freshness >= 80 {
                state = .recovered
            } else if freshness >= 45 {
                state = .fatigued
            } else {
                state = .exhausted
            }
            return MuscleGroupSnapshot(
                muscle: muscle,
                freshnessPct: trained ? freshness : 100,
                state: state,
                recentSets: setsMap[muscle, default: 0],
                recentVolumeKg: AppleHealthExportImporter.round1(volMap[muscle, default: 0]),
                loadScore: Int(loadMap[muscle, default: 0].rounded())
            )
        }
    }

    static func inferMusclesForWorkout(_ w: EffortEventItem) -> (primary: [MuscleGroupKind], secondary: [MuscleGroupKind]) {
        if let explicit = w.targetMuscles, !explicit.isEmpty {
            let parsed = explicit.compactMap { MuscleGroupKind(rawValue: $0) }
            if !parsed.isEmpty { return (parsed, []) }
        }
        let low = "\(w.title) \(w.categoryLabel)".lowercased()
        if low.contains("pierna") || low.contains("inferior") || low.contains("sentadilla") {
            return ([.cuadriceps, .gluteos, .isquiotibiales], [.pantorrillas, .abdominales, .lumbares])
        }
        if low.contains("empuje") || low.contains("pecho") || low.contains("push") {
            return ([.pectorales, .triceps, .hombros], [.abdominales])
        }
        if low.contains("tirón") || low.contains("espalda") || low.contains("pull") {
            return ([.dorsales, .espaldaAlta, .biceps], [.antebrazo, .trapecio])
        }
        if low.contains("fuerza") || low.contains("strength") {
            return ([.pectorales, .dorsales, .triceps], [.hombros, .abdominales])
        }
        if low.contains("bici") || low.contains("ciclismo") || low.contains("cycling") {
            return ([.cuadriceps, .gluteos, .pantorrillas], [.isquiotibiales, .flexoresCadera])
        }
        if low.contains("carrera") || low.contains("run") || low.contains("caminat") || low.contains("hiit") {
            return ([.cuadriceps, .pantorrillas, .isquiotibiales], [.gluteos, .flexoresCadera, .abdominales])
        }
        if low.contains("nataci") || low.contains("swim") || low.contains("remo") || low.contains("row") {
            return ([.dorsales, .hombros, .espaldaAlta], [.abdominales, .triceps, .biceps])
        }
        if low.contains("core") || low.contains("abdom") || low.contains("pilates") {
            return ([.abdominales, .oblicuos], [.lumbares, .flexoresCadera])
        }
        return ([.cuadriceps, .gluteos], [.abdominales, .pantorrillas])
    }

    // MARK: - Apartado 1.1: Strength Builder Progressive Overload, PR & 1RM Engine

    static func computeExercisePerformanceSnapshot(
        exerciseName: String,
        logs: [StrengthLoggedSet],
        recoveryPct: Int,
        deloadActive: Bool = false
    ) -> ExercisePerformanceSnapshot {
        let key = exerciseName.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = logs.filter {
            $0.completed &&
            $0.setKind != .warmup &&
            $0.exercise.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).trimmingCharacters(in: .whitespacesAndNewlines) == key
        }
        let catalogDefault = StrengthCatalogExercise.all.first {
            $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")) == key
        }

        guard !matching.isEmpty else {
            let defW = catalogDefault?.defaultWeightKg ?? 40.0
            let defR = catalogDefault?.defaultReps ?? 10
            return ExercisePerformanceSnapshot(
                exerciseName: exerciseName,
                lastDateIso: nil,
                lastWeightKg: nil,
                lastReps: nil,
                bestWeightKg: 0,
                bestOneRepMaxKg: 0,
                totalHistoricalSets: 0,
                suggestedWeightKg: defW,
                suggestedReps: defR,
                progressionBadge: "Base inicial",
                progressionAdvice: "Primer registro de este ejercicio: empieza con \(Int(defW)) kg × \(defR) reps a RIR 2."
            )
        }

        let sortedByDate = matching.sorted { $0.dateIso > $1.dateIso }
        let latestIso = sortedByDate.first?.dateIso
        let latestSessionSets = sortedByDate.filter { $0.dateIso == latestIso }
        let topLastSet = latestSessionSets.max(by: { $0.estimatedOneRepMaxKg < $1.estimatedOneRepMaxKg }) ?? sortedByDate[0]
        let bestWeight = matching.map(\.weightKg).max() ?? topLastSet.weightKg
        let best1RM = AppleHealthExportImporter.round1(matching.map(\.estimatedOneRepMaxKg).max() ?? topLastSet.estimatedOneRepMaxKg)

        var sugW = topLastSet.weightKg
        var sugR = topLastSet.reps
        let badge: String
        let advice: String

        if deloadActive {
            sugW = max(0, (topLastSet.weightKg * 0.85 / 2.5).rounded() * 2.5)
            badge = "Descarga −15%"
            advice = "Modo descarga activo: reduce carga a \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), sugW)) kg × \(sugR) reps para disipar fatiga neuromuscular."
        } else if recoveryPct >= 67 {
            if topLastSet.weightKg > 0 {
                sugW = topLastSet.weightKg + 2.5
                badge = "Sobrecarga +2,5 kg"
                advice = "Recuperación óptima (\(recoveryPct)%): sube de \(Int(topLastSet.weightKg)) kg a \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), sugW)) kg o añade +1 rep para superar tu 1RM (\(String(format: "%.1f", locale: Locale(identifier: "es_ES"), best1RM)) kg)."
            } else {
                sugR = topLastSet.reps + 2
                badge = "Sobrecarga +2 reps"
                advice = "Recuperación óptima (\(recoveryPct)%): busca \(sugR) repeticiones (+2 vs última sesión)."
            }
        } else if recoveryPct >= 34 {
            badge = "Consolidar (+1 rep)"
            sugR = min(topLastSet.reps + 1, 20)
            advice = "Recuperación moderada (\(recoveryPct)%): mantén \(Int(topLastSet.weightKg)) kg e intenta \(sugR) reps limpias."
        } else {
            sugW = max(0, (topLastSet.weightKg * 0.90 / 2.5).rounded() * 2.5)
            badge = "Protección −10%"
            advice = "Recuperación baja (\(recoveryPct)%): prioriza técnica con \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), sugW)) kg (RPE ≤ 7)."
        }

        return ExercisePerformanceSnapshot(
            exerciseName: exerciseName,
            lastDateIso: latestIso,
            lastWeightKg: topLastSet.weightKg,
            lastReps: topLastSet.reps,
            bestWeightKg: bestWeight,
            bestOneRepMaxKg: best1RM,
            totalHistoricalSets: matching.count,
            suggestedWeightKg: sugW,
            suggestedReps: sugR,
            progressionBadge: badge,
            progressionAdvice: advice
        )
    }

    // MARK: - Apartado 1.2 & 1.5: Caffeine Half-Life (5h) & Meal-to-Bedtime / Fasting Window Engine

    static func parseTimeLabelToMinutes(_ label: String) -> Int? {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":")
        guard parts.count >= 2,
              let h = Int(parts[0].filter(\.isNumber)),
              let m = Int(parts[1].prefix(2).filter(\.isNumber)),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }

    static func computeCaffeineAndMealTiming(
        meals: [NutritionMealItem],
        bedtimeMinutesOfDay: Int = 23 * 60,
        manualCaffeineMg: Double? = nil,
        manualCaffeineTime: String? = nil,
        halfLifeHours: Double = 5.0
    ) -> CaffeineAndMealTimingSnapshot {
        // Pharmacokinetic half-life (defaults to 5.0h, aligned with personalSensitivityTwinSnapshot)
        let halfLifeMin = max(halfLifeHours, 1.5) * 60.0
        let bedAdj = bedtimeMinutesOfDay < 360 ? bedtimeMinutesOfDay + 1440 : bedtimeMinutesOfDay

        var totalCaff = 0.0
        var residualAtBed = 0.0
        var latestCaffMin: Int? = nil
        var latestCaffLabel: String? = nil

        var mealMinutes: [(min: Int, label: String)] = []

        for m in meals {
            let tMin = parseTimeLabelToMinutes(m.timeLabel)
            if let tm = tMin, m.kcal >= 40 {
                mealMinutes.append((tm, m.timeLabel))
            }
            if let c = m.caffeineMg, c > 0 {
                totalCaff += c
                let intakeMin = tMin ?? (10 * 60)
                let elapsedMin = Double(max(bedAdj - intakeMin, 30))
                residualAtBed += c * pow(0.5, elapsedMin / halfLifeMin)
                if latestCaffMin == nil || intakeMin > (latestCaffMin ?? 0) {
                    latestCaffMin = intakeMin
                    latestCaffLabel = m.timeLabel
                }
            }
        }

        if totalCaff == 0, let manC = manualCaffeineMg, manC > 0 {
            totalCaff = manC
            let intakeMin = manualCaffeineTime.flatMap(parseTimeLabelToMinutes) ?? (14 * 60)
            let elapsedMin = Double(max(bedAdj - intakeMin, 30))
            residualAtBed = manC * pow(0.5, elapsedMin / halfLifeMin)
            latestCaffLabel = manualCaffeineTime ?? "14:00"
        }

        let sortedMeals = mealMinutes.sorted { $0.min < $1.min }
        let firstMeal = sortedMeals.first
        let lastMeal = sortedMeals.last

        let eatingWindowH: Double? = {
            guard let f = firstMeal, let l = lastMeal, l.min >= f.min else { return nil }
            return AppleHealthExportImporter.round1(Double(l.min - f.min) / 60.0)
        }()
        let fastingH: Double? = eatingWindowH.map { AppleHealthExportImporter.round1(max(24.0 - $0, 8.0)) }
        let mealToBedH: Double? = lastMeal.map { l in
            let diffMin = max(bedAdj - l.min, 0)
            return AppleHealthExportImporter.round1(Double(diffMin) / 60.0)
        }

        let rBedCaff = AppleHealthExportImporter.round1(residualAtBed)
        let isCaffClear = rBedCaff <= 35.0

        var summaryParts: [String] = []
        if totalCaff > 0 {
            summaryParts.append(isCaffClear
                ? "Cafeína al dormir: \(Int(rBedCaff)) mg (óptimo ≤35 mg)"
                : "Alerta cafeína: ~\(Int(rBedCaff)) mg activos al acostarte")
        }
        if let fast = fastingH, let win = eatingWindowH, sortedMeals.count >= 2 {
            summaryParts.append("Ayuno \(Int(fast.rounded())):\(Int(win.rounded()))")
        }

        return CaffeineAndMealTimingSnapshot(
            totalCaffeineTodayMg: AppleHealthExportImporter.round1(totalCaff),
            lastCaffeineTimeLabel: latestCaffLabel,
            estimatedCaffeineAtBedtimeMg: rBedCaff,
            caffeineClearForSleep: isCaffClear,
            firstMealTimeLabel: firstMeal?.label,
            lastMealTimeLabel: lastMeal?.label,
            eatingWindowHours: eatingWindowH,
            fastingHours: fastingH,
            hoursFromLastMealToBedtime: mealToBedH,
            statusSummary: summaryParts.isEmpty ? "Sin cafeína registrada hoy" : summaryParts.joined(separator: " · ")
        )
    }

    // MARK: - Apartado 1.7: Sleep Onset Latency & Circadian Midpoint Alignment Engine

    static func computeCircadianAndLatency(
        currentDay: RealBiometricDaySummary?,
        recentSessions: [SleepSessionDetail]
    ) -> CircadianAndLatencySnapshot {
        let sess = currentDay?.sleepSession
        let latencyOpt: Int? = {
            guard let lat = sess?.latencyMinutes, lat > 0 else { return nil }
            return min(max(lat, 1), 180)
        }()

        let latStatus: String = {
            guard let lat = latencyOpt else { return "Sin datos" }
            if lat < 8 { return "Muy rápida (posible deuda)" }
            if lat <= 22 { return "Óptima (8–22 min)" }
            if lat <= 35 { return "Moderada" }
            return "Prolongada (>35 min)"
        }()

        func midpointMinutes(_ s: SleepSessionDetail) -> Int? {
            guard let start = s.startTimeLabel.flatMap(parseTimeLabelToMinutes),
                  let end = s.endTimeLabel.flatMap(parseTimeLabelToMinutes) else { return nil }
            let adjStart = start < 720 ? start + 1440 : start
            let adjEnd = end < adjStart ? end + 1440 : end
            return ((adjStart + adjEnd) / 2) % 1440
        }

        func formatMinutes(_ m: Int) -> String {
            let norm = ((m % 1440) + 1440) % 1440
            return String(format: "%02d:%02d", norm / 60, norm % 60)
        }

        let validMidpoints = recentSessions.compactMap(midpointMinutes)
        let currentMid = sess.flatMap(midpointMinutes)

        var alignPct: Int? = nil
        var devMin: Int? = nil
        var typLabel: String? = nil
        var curLabel: String? = currentMid.map(formatMinutes)

        if validMidpoints.count >= 2, let curM = currentMid {
            // Circular-safe average around midnight (00:00..06:00)
            let shifted = validMidpoints.map { $0 > 720 ? $0 - 1440 : $0 }
            let avgShifted = Int((Double(shifted.reduce(0, +)) / Double(shifted.count)).rounded())
            let curShifted = curM > 720 ? curM - 1440 : curM
            let diff = abs(curShifted - avgShifted)
            devMin = diff
            typLabel = formatMinutes(avgShifted)
            let score = 100.0 * exp(-Double(diff) / 85.0)
            alignPct = min(max(Int(score.rounded()), 15), 100)
        }

        let summary: String = {
            if let a = alignPct, let d = devMin, let typ = typLabel {
                return "Alineación circadiana \(a)% (desviación \(d) min vs punto medio habitual \(typ))"
            }
            if let lat = latencyOpt {
                return "Latencia estimada para conciliar el sueño: \(lat) min (\(latStatus))"
            }
            return "Registra varias noches con horario para calibrar tu ritmo circadiano."
        }()

        return CircadianAndLatencySnapshot(
            estimatedLatencyMinutes: latencyOpt,
            latencyStatus: latStatus,
            alignmentPct: alignPct,
            midpointDeviationMinutes: devMin,
            typicalMidpointLabel: typLabel,
            lastNightMidpointLabel: curLabel,
            summaryText: summary
        )
    }

    // MARK: - Apartado 1.8: Menstrual Cycle Phase & Luteal Physiological Calibration Engine

    static func computeCyclePhase(
        settings: CycleTrackingSettings,
        referenceDate: Date = Date()
    ) -> CyclePhaseSnapshot? {
        guard settings.isEnabled,
              !settings.lastPeriodStartIso.isEmpty,
              let startDt = AppFormatters.parseIsoDay(settings.lastPeriodStartIso) else {
            return nil
        }
        let cal = Calendar.current
        let cycleLen = min(max(settings.cycleLengthDays, 21), 38)
        let periodLen = min(max(settings.periodDurationDays, 3), 8)
        let rawDays = cal.dateComponents([.day], from: cal.startOfDay(for: startDt), to: cal.startOfDay(for: referenceDate)).day ?? 0
        let dayOfCycle = ((rawDays % cycleLen) + cycleLen) % cycleLen + 1
        let daysUntilNext = max(cycleLen - dayOfCycle + 1, 1)
        let ovulationDay = max(cycleLen - 14, periodLen + 3)

        let phase: MenstrualCyclePhase
        let tempShift: Double
        let trainAdv: String
        let nutAdv: String
        let lutealCal: Bool

        if dayOfCycle <= periodLen {
            phase = .menstrual
            tempShift = 0.0
            lutealCal = false
            trainAdv = "Fase menstrual (Día \(dayOfCycle)): hormonas en nivel basal. Buena tolerancia a fuerza moderada y Zona 2; escucha tu energía."
            nutAdv = "Prioriza hierro biodisponible, vitamina C, magnesio y omega-3 antiinflamatorio."
        } else if dayOfCycle < ovulationDay - 1 {
            phase = .follicular
            tempShift = -0.05
            lutealCal = false
            trainAdv = "Fase folicular (Día \(dayOfCycle)): máxima sensibilidad a la insulina y recuperación rápida. Ideal para PRs de fuerza y HIIT."
            nutAdv = "Aprovecha mayor tolerancia a carbohidratos complejos peri-entreno y proteína alta."
        } else if dayOfCycle <= ovulationDay + 1 {
            phase = .ovulatory
            tempShift = 0.10
            lutealCal = false
            trainAdv = "Fase ovulatoria (Día \(dayOfCycle)): pico de fuerza máxima. Cuida calentamiento articular y estabilidad de rodilla/hombro."
            nutAdv = "Mantén hidratación alta (+400 ml) y antioxidantes naturales."
        } else {
            phase = .luteal
            tempShift = 0.32
            lutealCal = true
            trainAdv = "Fase lútea (Día \(dayOfCycle)): progesterona alta eleva tu temperatura basal (+\(String(format: "%.2f", locale: Locale(identifier: "es_ES"), tempShift)) °C) y FCR. Prioriza Zona 2 y controla el RPE."
            nutAdv = "Tu gasto basal sube ~100–200 kcal/día: prioriza proteína, fibra, magnesio y electrolitos antes de dormir."
        }

        return CyclePhaseSnapshot(
            phase: phase,
            dayOfCycle: dayOfCycle,
            cycleLengthDays: cycleLen,
            daysUntilNextPeriod: daysUntilNext,
            expectedTempShiftC: tempShift,
            trainingAdvice: trainAdv,
            nutritionAdvice: nutAdv,
            isLutealCalibrationActive: lutealCal
        )
    }

    // MARK: - Apartado 2.2: Predictive Overtraining & Auto-Deload Engine

    static func computeOvertrainingDeloadAssessment(
        recentDays: [RealBiometricDaySummary],
        acwr: Double,
        deloadModeActive: Bool = false
    ) -> OvertrainingDeloadAssessment {
        let sorted = recentDays.sorted { $0.dateIso < $1.dateIso }
        let last3Hrv = sorted.suffix(4).compactMap(\.hrvMs)
        var hrvSlope = 0.0
        if last3Hrv.count >= 3 {
            let n = last3Hrv.count
            hrvSlope = AppleHealthExportImporter.round1((last3Hrv[n - 1] - last3Hrv[0]) / Double(max(n - 1, 1)))
        }

        let recentWorkouts = sorted.suffix(7).flatMap(\.workouts)
        let rpeValues = recentWorkouts.compactMap(\.rpe)
        let avgRpe: Double? = rpeValues.isEmpty ? nil : AppleHealthExportImporter.round1(Double(rpeValues.reduce(0, +)) / Double(rpeValues.count))
        let latestDebt = sorted.last?.sleepDebtMinutes ?? 0

        var triggers: [String] = []
        var score = 0

        if acwr > 1.32 {
            score += 2
            triggers.append(String(format: "Ratio Agudo/Crónico alto (ACWR %.2f > 1,30)", locale: Locale(identifier: "es_ES"), acwr))
        } else if acwr > 1.18 {
            score += 1
            triggers.append(String(format: "Carga aguda creciente (ACWR %.2f)", locale: Locale(identifier: "es_ES"), acwr))
        }

        if last3Hrv.count >= 3 && hrvSlope <= -2.2 {
            score += 2
            triggers.append(String(format: "VFC descendente 3 noches (%+.1f ms/día)", locale: Locale(identifier: "es_ES"), hrvSlope))
        }

        if let avgRpe, avgRpe >= 8.4, rpeValues.count >= 2 {
            score += 1
            triggers.append(String(format: "RPE medio exigente (%.1f/10)", locale: Locale(identifier: "es_ES"), avgRpe))
        }

        if latestDebt >= 75 {
            score += 1
            triggers.append("Deuda de sueño acumulada (\(latestDebt) min)")
        }

        let riskLevel: Int
        let title: String
        let rec: String
        if deloadModeActive {
            riskLevel = 2
            title = "Semana de Descarga Activa (−15%)"
            rec = "El modo Auto-Deload está protegiendo tu sistema nervioso: las cargas del Strength Builder y tu objetivo de esfuerzo se han reducido un 15% para supercompensar."
        } else if score >= 3 {
            riskLevel = 2
            title = "Descarga Recomendada (Riesgo de Sobreentrenamiento)"
            rec = "Se acumulan señales de fatiga neuromuscular y autónoma. Activa la Semana de Descarga (−15% peso/esfuerzo durante 4–5 días) para evitar estancamiento o lesión."
        } else if score >= 1 {
            riskLevel = 1
            title = "Carga Exigente en Vigilancia"
            rec = "Tu carga de entrenamiento es alta pero asimilable si mantienes el sueño al 100% y moderas el RPE en sesiones accesorias."
        } else {
            riskLevel = 0
            title = "Asimilación Neuromuscular Óptima"
            rec = "Equilibrio agudo/crónico saludable y VFC estable: tienes vía libre para aplicar sobrecarga progresiva."
        }

        return OvertrainingDeloadAssessment(
            riskLevel: riskLevel,
            statusTitle: title,
            acwr: AppleHealthExportImporter.round1(acwr),
            hrv3DaySlopeMs: hrvSlope,
            recentAvgRpe: avgRpe,
            triggers: triggers,
            recommendation: rec,
            deloadWeightFactor: (deloadModeActive || riskLevel == 2) ? 0.85 : 1.0
        )
    }

    // MARK: - Apartado 2.1: Unified Cross-Domain Causal Engine (Nutrition + Blood + Strength + Sleep D -> D+1)

    static func computeUnifiedCausalInsights(
        history: [String: RealBiometricDaySummary],
        mealsByDate: [String: [NutritionMealItem]],
        strengthLogs: [StrengthLoggedSet],
        labReports: [LabReportRecord],
        profile: UserPhysiologyProfile,
        weather: WeatherPhysiologySnapshot? = nil
    ) -> [UnifiedCausalInsight] {
        let sortedIsos = history.keys.sorted()
        let cal = Calendar.current
        var insights: [UnifiedCausalInsight] = []

        func nextDaySummary(after iso: String) -> RealBiometricDaySummary? {
            guard let dt = AppFormatters.isoDay.date(from: iso),
                  let nextDt = cal.date(byAdding: .day, value: 1, to: dt) else { return nil }
            let nextIso = AppFormatters.isoDay.string(from: nextDt)
            return history[nextIso]
        }

        // 1. Protein adequacy (D) -> Next-Day Recovery & HRV (D+1), Dinner timing -> Deep Sleep & RHR, Caffeine -> Deep Sleep & HRV, Nutrition Quality -> Stress
        let targetProt = Int((profile.weightKg * 1.65).rounded())
        var highProtRec: [Double] = []
        var lowProtRec: [Double] = []
        var highProtHrv: [Double] = []
        var lowProtHrv: [Double] = []
        var earlyMealDeep: [Double] = []
        var lateMealDeep: [Double] = []
        var earlyMealRhr: [Double] = []
        var lateMealRhr: [Double] = []
        var cleanCaffHrv: [Double] = []
        var lateCaffHrv: [Double] = []
        var cleanCaffRec: [Double] = []
        var lateCaffRec: [Double] = []
        var highQualStress: [Double] = []
        var lowQualStress: [Double] = []

        for (iso, rawMeals) in mealsByDate where !rawMeals.isEmpty {
            let foodMeals = rawMeals.filter { !($0.kcal == 0 && $0.proteinG == 0 && $0.carbsG == 0 && $0.fatG == 0 && ($0.caffeineMg ?? 0) > 0) }
            guard let nextDay = nextDaySummary(after: iso) else { continue }
            let totalProt = foodMeals.reduce(0) { $0 + $1.proteinG }
            if !foodMeals.isEmpty {
                if let rec = nextDay.recoveryPct {
                    if totalProt >= targetProt { highProtRec.append(Double(rec)) }
                    else { lowProtRec.append(Double(rec)) }
                }
                if let hrv = nextDay.hrvMs, hrv > 2 {
                    if totalProt >= targetProt { highProtHrv.append(hrv) }
                    else { lowProtHrv.append(hrv) }
                }
                let totalKcal = max(foodMeals.reduce(0) { $0 + max($1.kcal, 50) }, 1)
                let avgScore = foodMeals.reduce(0.0) { $0 + Double($1.qualityScore) * Double(max($1.kcal, 50)) } / Double(totalKcal)
                if let st = history[iso]?.stressScore ?? nextDay.stressScore {
                    if avgScore >= 75.0 { highQualStress.append(Double(st)) }
                    else if avgScore < 65.0 { lowQualStress.append(Double(st)) }
                }
            }

            let timing = computeCaffeineAndMealTiming(meals: rawMeals)
            if let gap = timing.hoursFromLastMealToBedtime {
                if let deepSec = nextDay.sleepSession?.deepSeconds ?? nextDay.deepMinutes.map({ $0 * 60 }) {
                    let deepMin = Double(deepSec) / 60.0
                    if gap >= 2.8 { earlyMealDeep.append(deepMin) }
                    else { lateMealDeep.append(deepMin) }
                }
                if let rhr = nextDay.restingHrBpm, rhr > 25 {
                    if gap >= 2.8 { earlyMealRhr.append(rhr) }
                    else { lateMealRhr.append(rhr) }
                }
            }

            if timing.totalCaffeineTodayMg > 0 {
                let isClean = timing.estimatedCaffeineAtBedtimeMg <= 25.0
                if let hrv = nextDay.hrvMs, hrv > 2 {
                    if isClean { cleanCaffHrv.append(hrv) }
                    else { lateCaffHrv.append(hrv) }
                }
                if let rec = nextDay.recoveryPct {
                    if isClean { cleanCaffRec.append(Double(rec)) }
                    else { lateCaffRec.append(Double(rec)) }
                }
            }
        }

        if highProtRec.count >= 2 && lowProtRec.count >= 2 {
            let avgH = highProtRec.reduce(0, +) / Double(highProtRec.count)
            let avgL = lowProtRec.reduce(0, +) / Double(lowProtRec.count)
            let diff = Int((avgH - avgL).rounded())
            if abs(diff) >= 2 {
                var extraHrv = ""
                if highProtHrv.count >= 2 && lowProtHrv.count >= 2 {
                    let hDiff = AppleHealthExportImporter.round1((highProtHrv.reduce(0, +) / Double(highProtHrv.count)) - (lowProtHrv.reduce(0, +) / Double(lowProtHrv.count)))
                    if abs(hDiff) >= 1.0 {
                        extraHrv = String(format: " y tu VFC varía %+.1f ms", locale: Locale(identifier: "es_ES"), hDiff)
                    }
                }
                insights.append(UnifiedCausalInsight(
                    id: "cross_protein_recovery",
                    categoryBadge: "NUTRICIÓN → RECUPERACIÓN (D+1)",
                    icon: "fork.knife",
                    title: "Proteína ≥ \(targetProt) g y Recuperación al día siguiente",
                    impactBadge: String(format: "%+d%% Rec.", diff),
                    isPositive: diff >= 0,
                    detail: "En tus días alcanzando ≥\(targetProt) g de proteína, tu Recuperación del día siguiente promedia \(Int(avgH.rounded()))% frente a \(Int(avgL.rounded()))%\(extraHrv).",
                    sampleDays: highProtRec.count + lowProtRec.count
                ))
            }
        }

        // Dinner-timing causal card removed per user preference (only keep protein/caffeine/zone2/lab correlations).
        _ = earlyMealDeep
        _ = lateMealDeep
        _ = earlyMealRhr
        _ = lateMealRhr

        if cleanCaffHrv.count >= 2 && lateCaffHrv.count >= 2 {
            let avgC = cleanCaffHrv.reduce(0, +) / Double(cleanCaffHrv.count)
            let avgL = lateCaffHrv.reduce(0, +) / Double(lateCaffHrv.count)
            let diff = AppleHealthExportImporter.round1(avgC - avgL)
            if abs(diff) >= 1.5 {
                var recBit = ""
                if cleanCaffRec.count >= 2 && lateCaffRec.count >= 2 {
                    let avgCleanRec = cleanCaffRec.reduce(0, +) / Double(cleanCaffRec.count)
                    let avgLateRec = lateCaffRec.reduce(0, +) / Double(lateCaffRec.count)
                    let rDiff = Int((avgCleanRec - avgLateRec).rounded())
                    if abs(rDiff) >= 2 {
                        recBit = String(format: " (%+d%% Recuperación)", rDiff)
                    }
                }
                let avgCStr = String(format: "%.1f", locale: Locale(identifier: "es_ES"), avgC)
                let avgLStr = String(format: "%.1f", locale: Locale(identifier: "es_ES"), avgL)
                insights.append(UnifiedCausalInsight(
                    id: "cross_caffeine_hrv",
                    categoryBadge: "CAFEÍNA → VFC NOCTURNA (D+1)",
                    icon: "cup.and.saucer.fill",
                    title: "Acostarte con <25 mg de cafeína residual",
                    impactBadge: String(format: "%+.1f ms VFC", locale: Locale(identifier: "es_ES"), diff),
                    isPositive: diff >= 0,
                    detail: "Cuando llegas a dormir con cafeína residual baja, tu VFC nocturna promedia \(avgCStr) ms frente a \(avgLStr) ms con cafeína tardía\(recBit).",
                    sampleDays: cleanCaffHrv.count + lateCaffHrv.count
                ))
            }
        }

        if highQualStress.count >= 2 && lowQualStress.count >= 2 {
            let avgH = highQualStress.reduce(0, +) / Double(highQualStress.count)
            let avgL = lowQualStress.reduce(0, +) / Double(lowQualStress.count)
            let diff = Int((avgH - avgL).rounded())
            if abs(diff) >= 3 {
                insights.append(UnifiedCausalInsight(
                    id: "cross_quality_stress",
                    categoryBadge: "CALIDAD NUTRICIONAL → ESTRÉS",
                    icon: "leaf.fill",
                    title: "Comida real (calidad ≥75) y Estrés diario",
                    impactBadge: String(format: "%+d pts Estrés", diff),
                    isPositive: diff <= 0,
                    detail: "Los días con puntuación nutricional ≥75 tu estrés medio es \(Int(avgH.rounded()))/100 frente a \(Int(avgL.rounded()))/100 cuando bajas de 65.",
                    sampleDays: highQualStress.count + lowQualStress.count
                ))
            }
        }

        // 2. Zone 2 Aerobic Sessions (D) -> Next-Day HRV (D+1)
        var z2Hrv: [Double] = []
        var noZ2Hrv: [Double] = []
        for iso in sortedIsos {
            guard let day = history[iso], let nextDay = nextDaySummary(after: iso), let nextHrv = nextDay.hrvMs else { continue }
            let zm = day.hrZoneMinutes
            let z2Min = (zm.count > 0 ? zm[0] : 0) + (zm.count > 1 ? zm[1] : 0)
            if z2Min >= 25 { z2Hrv.append(nextHrv) }
            else { noZ2Hrv.append(nextHrv) }
        }
        if z2Hrv.count >= 2 && noZ2Hrv.count >= 2 {
            let avgZ = z2Hrv.reduce(0, +) / Double(z2Hrv.count)
            let avgN = noZ2Hrv.reduce(0, +) / Double(noZ2Hrv.count)
            let diff = AppleHealthExportImporter.round1(avgZ - avgN)
            if abs(diff) >= 1.0 {
                insights.append(UnifiedCausalInsight(
                    id: "cross_zone2_hrv",
                    categoryBadge: "CARDIO ZONA 2 → VFC (D+1)",
                    icon: "figure.run",
                    title: "Sesiones en Zona 2 (≥25 min) y tono vagal",
                    impactBadge: String(format: "%+.1f ms VFC", locale: Locale(identifier: "es_ES"), diff),
                    isPositive: diff >= 0,
                    detail: "Tras días con ≥25 min aeróbicos en Zona 1–2, tu VFC nocturna promedia \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), avgZ)) ms frente a \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), avgN)) ms.",
                    sampleDays: z2Hrv.count + noZ2Hrv.count
                ))
            }
        }

        // 3. Blood Biomarkers × Biometrics & Nutrition cross-insight (multi-marker clinical correlation)
        if let latestLab = labReports.sorted(by: { $0.dateIso > $1.dateIso }).first, !latestLab.biomarkers.isEmpty {
            let recent14 = sortedIsos.suffix(14).compactMap { history[$0] }
            let hrvVals14 = recent14.compactMap(\.hrvMs)
            let rhrVals14 = recent14.compactMap(\.restingHrBpm)
            let avgHrv14: Double? = hrvVals14.isEmpty ? nil : (hrvVals14.reduce(0, +) / Double(hrvVals14.count))
            let avgRhr14: Double? = rhrVals14.isEmpty ? nil : (rhrVals14.reduce(0, +) / Double(rhrVals14.count))
            let outOfRange = latestLab.biomarkers.filter { $0.status == .high || $0.status == .low }
            var bioBits: [String] = []
            if let h = avgHrv14 { bioBits.append(String(format: "VFC 14d %.0f ms", h)) }
            if let r = avgRhr14 { bioBits.append(String(format: "FCR 14d %.0f ppm", r)) }
            let bioContext = bioBits.isEmpty ? "" : " Cruzado con tu \(bioBits.joined(separator: " y ")):"
            for flag in outOfRange.prefix(2) {
                let valStr = String(format: "%.1f", locale: Locale(identifier: "es_ES"), flag.value)
                insights.append(UnifiedCausalInsight(
                    id: "cross_blood_\(flag.id)",
                    categoryBadge: "SANGRE × BIOMETRÍA × NUTRICIÓN",
                    icon: "cross.case.fill",
                    title: "Analítica: \(flag.name) (\(valStr) \(flag.unit))",
                    impactBadge: flag.status.rawValue,
                    isPositive: false,
                    detail: "Fuera de rango en tu analítica (\(latestLab.dateIso)).\(bioContext) priorizar micronutrientes clave, sueño ≥85% y carga controlada acelerará su normalización y mejorará tu Edad Biológica.",
                    sampleDays: max(recent14.count, 1)
                ))
            }
        }

        // 4. Real-Time Weather × Cardiovascular Drift insight
        if let w = weather, w.heatStressLevel >= 1 {
            insights.append(UnifiedCausalInsight(
                id: "cross_weather_thermal",
                categoryBadge: "CLIMA × PULSO Y RECUPERACIÓN",
                icon: w.sfSymbol,
                title: "\(w.cityName): \(Int(w.temperatureC.rounded())) °C · \(w.humidityPct)% hum. · UV \(Int(w.uvIndex.rounded()))",
                impactBadge: w.estimatedHrDriftBpm > 0 ? "+\(w.estimatedHrDriftBpm) ppm FC" : "Clima",
                isPositive: false,
                detail: w.effortImpactSummary,
                sampleDays: 1
            ))
        }

        if insights.isEmpty {
            insights.append(UnifiedCausalInsight(
                id: "cross_ready_calibration",
                categoryBadge: "MOTOR CAUSAL UNIFICADO",
                icon: "sparkles",
                title: "Cruce Nutrición × Analíticas × Biometría activo",
                impactBadge: "100 % Local",
                isPositive: true,
                detail: "A medida que registres comidas, cafeína, hábitos y sueño en días consecutivos, verás aquí cómo tu proteína, cafeína residual y analíticas modifican tu VFC, FCR y sueño profundo.",
                sampleDays: sortedIsos.count
            ))
        }

        return insights
    }

    // MARK: - Caffeine Pharmacokinetic Window Engine (5.5h Half-Life, 20 mg Sleep Threshold)

    static let caffeineHalfLifeHours: Double = 5.5
    static let caffeineSleepThresholdMg: Double = 20.0

    /// Exact clearance time in minutes for a caffeine load (`totalMg`) to fall below `thresholdMg` (20 mg) using T½ = 5.5 h.
    /// Matches clinical pharmacokinetic benchmarks: 28 mg -> 2h 40m, 80 mg -> 11h, 160 mg -> 16h 30m, 200 mg -> 18h 16m.
    static func caffeineClearanceMinutes(
        totalMg: Double,
        halfLifeHours: Double = caffeineHalfLifeHours,
        thresholdMg: Double = caffeineSleepThresholdMg
    ) -> Int {
        guard totalMg > thresholdMg, halfLifeHours > 0.5 else { return 0 }
        let hours = halfLifeHours * log2(totalMg / thresholdMg)
        return max(0, Int((hours * 60.0).rounded()))
    }

    static func formatClearanceDuration(_ totalMinutes: Int) -> String {
        guard totalMinutes > 0 else { return "0 min" }
        let h = totalMinutes / 60
        let m = totalMinutes % 60
        if h == 0 { return "\(m) min" }
        if m == 0 { return "\(h) h" }
        return "\(h) h \(m) min"
    }

    static func computeCaffeineWindowTimeline(
        meals: [NutritionMealItem],
        wakeMinuteOfDay: Int,
        bedtimeMinuteOfDay: Int,
        nowMinuteOfDay: Int,
        manualCaffeineMg: Double? = nil,
        manualCaffeineTime: String? = nil,
        halfLifeHours: Double = caffeineHalfLifeHours,
        sleepThresholdMg: Double = caffeineSleepThresholdMg
    ) -> CaffeineWindowTimelineSnapshot {
        let wake = ((wakeMinuteOfDay % 1440) + 1440) % 1440
        var bedAdj = ((bedtimeMinuteOfDay % 1440) + 1440) % 1440
        if bedAdj <= wake + 360 { bedAdj += 1440 }
        // Clamp awake span to realistic 12..18h window
        let span = min(max(bedAdj - wake, 720), 1080)
        bedAdj = wake + span

        // Normalize current clock minute onto [wake ... bedAdj] timeline
        var nowAdj = ((nowMinuteOfDay % 1440) + 1440) % 1440
        if nowAdj < wake - 120 { nowAdj += 1440 }
        let nowClamped = min(max(nowAdj, wake), bedAdj)

        // Physiological phase boundaries:
        // 1. Delay (0..90m post-wake)
        // 2. Optimal window (wake+90m .. bedtime-10h, minimum 3h wide)
        // 3. Caution window (~2h after cutoff)
        // 4. Too late / sleep-risk zone (final ~8h before bedtime)
        let optStart = wake + 90
        let cutoff = min(max(optStart + 180, bedAdj - 600), bedAdj - 360)
        let cautionEnd = min(cutoff + 135, bedAdj - 240)

        let halfLifeMin = halfLifeHours * 60.0
        var intakes: [CaffeineLoggedIntake] = []
        for m in meals {
            guard let mg = m.caffeineMg, mg > 0 else { continue }
            var tMin = parseTimeLabelToMinutes(m.timeLabel) ?? (wake + 120)
            if tMin < wake - 120 { tMin += 1440 }
            intakes.append(CaffeineLoggedIntake(
                id: m.id,
                title: m.title,
                mg: mg,
                timeLabel: m.timeLabel,
                minuteOfDay: tMin
            ))
        }
        if intakes.isEmpty, let manMg = manualCaffeineMg, manMg > 0 {
            let lbl = manualCaffeineTime ?? CaffeineWindowTimelineSnapshot.formatMinuteOfDay(wake + 120)
            var tMin = parseTimeLabelToMinutes(lbl) ?? (wake + 120)
            if tMin < wake - 120 { tMin += 1440 }
            intakes.append(CaffeineLoggedIntake(
                id: "manual_caffeine",
                title: "Cafeína registrada (Diario)",
                mg: manMg,
                timeLabel: lbl,
                minuteOfDay: tMin
            ))
        }
        intakes.sort { $0.minuteOfDay < $1.minuteOfDay }

        func concentration(at minute: Double) -> Double {
            var sum = 0.0
            for item in intakes {
                let dt = minute - Double(item.minuteOfDay)
                if dt >= 0 {
                    // Rapid 25-min absorption ramp + 5.5h exponential decay
                    let absorption = dt < 25.0 ? (0.35 + 0.65 * (dt / 25.0)) : 1.0
                    sum += item.mg * absorption * pow(0.5, dt / halfLifeMin)
                }
            }
            return sum
        }

        let steps = 64
        var curve: [CaffeineDecayCurvePoint] = []
        curve.reserveCapacity(steps + 1)
        for i in 0...steps {
            let frac = Double(i) / Double(steps)
            let offset = frac * Double(span)
            let t = Double(wake) + offset
            curve.append(CaffeineDecayCurvePoint(minuteOffsetFromWake: offset, mg: concentration(at: t)))
        }

        let nowBody = AppleHealthExportImporter.round1(concentration(at: Double(nowClamped)))
        let bedResidual = AppleHealthExportImporter.round1(concentration(at: Double(bedAdj)))
        let totalToday = AppleHealthExportImporter.round1(intakes.reduce(0.0) { $0 + $1.mg })

        let phase: CaffeineWindowPhase
        if nowClamped < optStart {
            phase = .postWakeDelay
        } else if nowClamped <= cutoff {
            phase = .optimal
        } else if nowClamped <= cautionEnd {
            phase = .caution
        } else {
            phase = .tooLate
        }

        let remOpt = phase == .optimal ? max(cutoff - nowClamped, 0) : 0
        let waitOpt = phase == .postWakeDelay ? max(optStart - nowClamped, 0) : 0

        return CaffeineWindowTimelineSnapshot(
            wakeMinute: wake,
            optimalStartMinute: optStart,
            cutoffMinute: cutoff,
            cautionEndMinute: cautionEnd,
            bedtimeMinute: bedAdj,
            nowMinute: nowClamped,
            currentBodyMg: nowBody,
            totalTodayMg: totalToday,
            residualAtBedtimeMg: bedResidual,
            phase: phase,
            minutesRemainingInOptimal: remOpt,
            minutesUntilOptimalStarts: waitOpt,
            sleepThresholdMg: sleepThresholdMg,
            curvePoints: curve,
            intakes: intakes
        )
    }

    static func isDrinkSafeForSleepNow(
        drinkMg: Double,
        snapshot: CaffeineWindowTimelineSnapshot,
        halfLifeHours: Double = caffeineHalfLifeHours
    ) -> Bool {
        let halfLifeMin = halfLifeHours * 60.0
        let minutesUntilBed = Double(max(snapshot.bedtimeMinute - snapshot.nowMinute, 0))
        let addedResidualAtBed = drinkMg * pow(0.5, minutesUntilBed / halfLifeMin)
        return (snapshot.residualAtBedtimeMg + addedResidualAtBed) <= snapshot.sleepThresholdMg
    }

    // MARK: - Hyper-Personalized Physiological Twin, Proactive Immunity Radar, Simulator, Post-Workout Audit & Periodization

    static func computePersonalSensitivityTwin(
        history: [String: RealBiometricDaySummary],
        mealsByDate: [String: [NutritionMealItem]],
        profile: UserPhysiologyProfile,
        bedtimeMinuteOfDay: Int = 23 * 60 + 15
    ) -> PersonalSensitivityTwinSnapshot {
        let norms = computePersonalizedNorms(profile: profile)
        let sortedIsos = history.keys.sorted()
        let cal = Calendar(identifier: .gregorian)
        func nextIso(_ iso: String) -> String? {
            guard let dt = AppFormatters.parseIsoDay(iso),
                  let nx = cal.date(byAdding: .day, value: 1, to: dt) else { return nil }
            return AppFormatters.isoDayString(from: nx)
        }

        var cleanCaffHrv: [Double] = []
        var modCaffHrv: [Double] = []
        var cleanCaffDeep: [Double] = []
        var modCaffDeep: [Double] = []
        var dinnerShortRec: [Double] = []
        var dinnerMedRec: [Double] = []
        var dinnerLongRec: [Double] = []
        var sleepBuckets: [Int: [Double]] = [:]
        var strainPairs: [(strain: Double, nextHrv: Double)] = []
        var pairedDays = 0

        for iso in sortedIsos {
            if let cur = history[iso], let asleep = cur.asleepMinutes, asleep >= 240, let rec = cur.recoveryPct {
                let halfHourBucket = min(max(Int((Double(asleep) / 30.0).rounded()), 10), 20)
                sleepBuckets[halfHourBucket, default: []].append(Double(rec))
            }
            guard let nxIso = nextIso(iso), let nextDay = history[nxIso] else { continue }
            if let cur = history[iso], let st = cur.strain21, st > 1.0, let nh = nextDay.hrvMs, nh > 5 {
                strainPairs.append((st, nh))
            }
            let meals = mealsByDate[iso] ?? []
            guard !meals.isEmpty else { continue }
            pairedDays += 1

            let timing = computeCaffeineAndMealTiming(meals: meals, bedtimeMinutesOfDay: bedtimeMinuteOfDay)
            if timing.totalCaffeineTodayMg >= 40 {
                let hasAfternoonLoad = timing.estimatedCaffeineAtBedtimeMg >= 18.0
                if let nh = nextDay.hrvMs, nh > 5 {
                    if hasAfternoonLoad { modCaffHrv.append(nh) } else { cleanCaffHrv.append(nh) }
                }
                if let dp = nextDay.deepMinutes, dp > 5 {
                    if hasAfternoonLoad { modCaffDeep.append(Double(dp)) } else { cleanCaffDeep.append(Double(dp)) }
                }
            }
            if let gap = timing.hoursFromLastMealToBedtime, let nRec = nextDay.recoveryPct {
                if gap < 2.3 { dinnerShortRec.append(Double(nRec)) }
                else if gap < 3.3 { dinnerMedRec.append(Double(nRec)) }
                else { dinnerLongRec.append(Double(nRec)) }
            }
        }

        var halfLife = 5.5
        var caffLabel = "Metabolismo medio (~5,5 h)"
        if cleanCaffHrv.count >= 3 && modCaffHrv.count >= 3 {
            let cMean = cleanCaffHrv.reduce(0, +) / Double(cleanCaffHrv.count)
            let mMean = modCaffHrv.reduce(0, +) / Double(modCaffHrv.count)
            let dropPct = cMean > 1 ? ((cMean - mMean) / cMean) * 100.0 : 0
            var deepDrop = 0.0
            if cleanCaffDeep.count >= 2 && modCaffDeep.count >= 2 {
                let cd = cleanCaffDeep.reduce(0, +) / Double(cleanCaffDeep.count)
                let md = modCaffDeep.reduce(0, +) / Double(modCaffDeep.count)
                deepDrop = cd - md
            }
            if dropPct >= 9.0 || deepDrop >= 14.0 {
                halfLife = 7.0
                caffLabel = "Sensible / lento (~7,0 h)"
            } else if dropPct <= 2.5 && deepDrop <= 4.0 {
                halfLife = 4.3
                caffLabel = "Metabolizador rápido (~4,3 h)"
            }
        }

        let clearanceMin95 = caffeineClearanceMinutes(totalMg: 95.0, halfLifeHours: halfLife, thresholdMg: 20.0)
        let normBed = ((bedtimeMinuteOfDay % 1440) + 1440) % 1440
        let cutoffMin = (((normBed - clearanceMin95) % 1440) + 1440) % 1440
        let cutoffLabel = String(format: "%02d:%02d", cutoffMin / 60, cutoffMin % 60)

        var optDinnerH = 3.0
        let shortAvg = dinnerShortRec.count >= 2 ? (dinnerShortRec.reduce(0, +) / Double(dinnerShortRec.count)) : nil
        let medAvg = dinnerMedRec.count >= 2 ? (dinnerMedRec.reduce(0, +) / Double(dinnerMedRec.count)) : nil
        let longAvg = dinnerLongRec.count >= 2 ? (dinnerLongRec.reduce(0, +) / Double(dinnerLongRec.count)) : nil
        if let l = longAvg, let m = medAvg, l >= m + 4.0 {
            optDinnerH = 3.5
        } else if let s = shortAvg, let m = medAvg, s >= m - 1.5 && (longAvg == nil || s >= longAvg! - 1.5) {
            optDinnerH = 2.3
        }

        var optSleepH = norms.sleepTargetHours
        let validSleepBuckets = sleepBuckets.filter { $0.value.count >= 3 }
        if let best = validSleepBuckets.max(by: {
            ($0.value.reduce(0, +) / Double($0.value.count)) < ($1.value.reduce(0, +) / Double($1.value.count))
        }) {
            optSleepH = min(max(Double(best.key) * 0.5, 6.5), 9.5)
        }

        var strainSweet = 14.5
        if strainPairs.count >= 8 {
            let allHrvMean = strainPairs.map(\.nextHrv).reduce(0, +) / Double(strainPairs.count)
            let safeHigh = strainPairs.filter { $0.strain >= 12.0 && $0.nextHrv >= allHrvMean * 0.92 }.map(\.strain)
            if safeHigh.count >= 2 {
                let topSlice = safeHigh.sorted().suffix(4)
                let topMean = topSlice.reduce(0, +) / Double(topSlice.count)
                strainSweet = min(max(AppleHealthExportImporter.round1(topMean), 11.5), 18.5)
            }
        }

        let calibrated = pairedDays >= 6 || validSleepBuckets.count >= 2
        let optSleepStr = String(format: "%.1f h", locale: Locale(identifier: "es_ES"), optSleepH)
        let sweetStr = String(format: "%.1f", locale: Locale(identifier: "es_ES"), strainSweet)
        let summary = calibrated
            ? "Tu gemelo fisiológico rinde mejor durmiendo \(optSleepStr), cortando café a las \(cutoffLabel) (\(caffLabel.lowercased())) y con techo dulce de Strain \(sweetStr)."
            : "Calibrando tu gemelo personal (\(pairedDays)/6 días cruzados): referencia actual \(optSleepStr) de sueño y corte de café \(cutoffLabel)."

        return PersonalSensitivityTwinSnapshot(
            isCalibrated: calibrated,
            pairedDaysCount: pairedDays,
            caffeineHalfLifeHours: halfLife,
            caffeineSensitivityLabel: caffLabel,
            recommendedCaffeineCutoffLabel: cutoffLabel,
            optimalDinnerLeadHours: optDinnerH,
            personalOptimalSleepHours: optSleepH,
            personalStrainSweetSpot: strainSweet,
            summaryText: summary
        )
    }

    static func computeProactiveImmunityRadar(
        todaySummary: RealBiometricDaySummary?,
        trailing60Summaries: [RealBiometricDaySummary],
        acwr: Double,
        journalToday: [String: JournalCheckState],
        moodToday: Int?,
        noteToday: String,
        lutealPhaseActive: Bool = false
    ) -> ProactiveImmunityRadarSnapshot {
        let prior = Array(trailing60Summaries.dropLast())
        let multi = computeMultivariateIllnessDistance(
            today: todaySummary,
            priorSummaries: prior,
            lutealPhaseActive: lutealPhaseActive
        )
        var signals = multi.signals
        var score = multi.earlyWarningTriggered ? 4 : (multi.alignedSignalCount >= 2 && multi.mahalanobisDistance >= 2.6 ? 3 : 0)

        // Retain fallback single-vital checks when < 4 prior nights exist for robust personal sigma
        if prior.count < 4, let relDelta = todaySummary?.wristTempDeltaC {
            let effTemp = lutealPhaseActive ? (relDelta - 0.30) : relDelta
            if effTemp >= 0.45 {
                score += 2
                let txt = String(format: "Temp. muñeca +%.2f °C", locale: Locale(identifier: "es_ES"), relDelta)
                if !signals.contains(txt) { signals.append(txt) }
            }
        }
        let lowNote = noteToday.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
        let illnessNoteHit = ["enferm", "fiebre", "garganta", "escalofrio", "gripe", "constipad", "catarro", "anginas"]
            .contains(where: { lowNote.contains($0) })
        let hasFeverOrIllness = journalToday["fever"] == .yes || journalToday["illness"] == .yes

        if hasFeverOrIllness {
            score += 4
            signals.append("Síntomas de enfermedad marcados en Diario")
        } else if illnessNoteHit {
            score += 2
            signals.append("Posibles síntomas descritos en nota")
        }

        // Strict illness-only detection: trigger when explicit illness/fever OR multivariate Mahalanobis distance confirms multi-vital deviation
        let riskLevel: Int = (hasFeverOrIllness || multi.earlyWarningTriggered || score >= 4) ? 2 : 0

        var mismatch: String? = nil
        if riskLevel == 2, let rec = todaySummary?.recoveryPct, todaySummary?.hasRecordedSleep == true,
           rec >= 65 && (hasFeverOrIllness || illnessNoteHit) {
            mismatch = "Tu biometría marca \(rec)% en verde, pero reportas síntomas de posible enfermedad: priorizamos el descanso y recortamos el esfuerzo objetivo."
        }

        let confidence = min(96, 56 + signals.count * 9 + (multi.earlyWarningTriggered ? 8 : 0))
        let strainCut = riskLevel == 2 ? 32 : 0
        let extraWater = riskLevel == 2 ? 750 : 0
        let earlyBed = riskLevel == 2 ? 45 : 0

        let headline: String
        let summary: String
        if riskLevel == 2 {
            headline = "Posible enfermedad detectada"
            let dmNote = multi.mahalanobisDistance >= 2.0 ? String(format: " (distancia multivariable %.1fσ)", locale: Locale(identifier: "es_ES"), multi.mahalanobisDistance) : ""
            summary = "Señales reales detectadas\(dmNote): \(signals.joined(separator: ", ")). Reduce el esfuerzo físico hoy, prioriza descanso y vigila tu evolución."
        } else {
            headline = "Sin señales de enfermedad"
            summary = "Tus constantes nocturnas reales están dentro de tu rango habitual."
        }

        return ProactiveImmunityRadarSnapshot(
            riskLevel: riskLevel,
            headline: headline,
            summary: summary,
            confidencePct: confidence,
            signals: signals,
            strainReductionPct: strainCut,
            extraHydrationMl: extraWater,
            earlierBedtimeMin: earlyBed,
            subjectiveMismatchText: mismatch
        )
    }

    static func simulateWhatIfScenario(
        input: WhatIfScenarioInput,
        currentRecoveryPct: Int,
        baseHrvMs: Double,
        baseRhrBpm: Double,
        twin: PersonalSensitivityTwinSnapshot,
        bedtimeMinuteOfDay: Int = 23 * 60 + 15
    ) -> WhatIfSimulationResult {
        var recDelta = 0.0
        var hrvDelta = 0.0
        var deepDelta = 0.0
        var rhrDelta = 0.0

        let sleepDiff = input.sleepHours - twin.personalOptimalSleepHours
        if sleepDiff < 0 {
            recDelta += sleepDiff * 9.5
            hrvDelta += sleepDiff * 4.2
            deepDelta += sleepDiff * 14.0
            rhrDelta += abs(sleepDiff) * 1.4
        } else {
            recDelta += min(sleepDiff * 5.0, 9.0)
            hrvDelta += min(sleepDiff * 2.4, 5.0)
            deepDelta += min(sleepDiff * 9.0, 16.0)
            rhrDelta -= min(sleepDiff * 0.8, 1.8)
        }

        if input.alcoholDrinks > 0 {
            let d = input.alcoholDrinks
            recDelta -= (d * 7.5 + max(0, d - 2.0) * 3.5)
            hrvDelta -= (d * 4.8 + max(0, d - 2.0) * 2.2)
            deepDelta -= d * 6.5
            rhrDelta += d * 2.1
        }

        let normBed = ((bedtimeMinuteOfDay % 1440) + 1440) % 1440
        let caffMin = min(max(input.caffeineHour, 5), 23) * 60
        let elapsedMin = Double(normBed >= caffMin ? (normBed - caffMin) : (normBed + 1440 - caffMin))
        let residualCaff = input.caffeineMg > 0
            ? AppleHealthExportImporter.round1(input.caffeineMg * pow(0.5, elapsedMin / (twin.caffeineHalfLifeHours * 60.0)))
            : 0.0
        if residualCaff > 20.0 {
            let excess = residualCaff - 20.0
            recDelta -= min(excess * 0.22, 16.0)
            hrvDelta -= min(excess * 0.12, 9.0)
            deepDelta -= min(excess * 0.45, 28.0)
            rhrDelta += min(excess * 0.05, 3.0)
        }

        if input.highStrainSession {
            recDelta -= 5.5
            hrvDelta -= 2.8
            deepDelta += 5.0
            rhrDelta += 1.5
        }
        if input.magnesiumOrSauna {
            recDelta += 4.5
            hrvDelta += 2.8
            deepDelta += 9.0
            rhrDelta -= 0.9
        }

        let baseRec = min(max(currentRecoveryPct, 35), 92)
        let predRec = min(max(Int((Double(baseRec) + recDelta).rounded()), 12), 99)
        let cleanRecDelta = predRec - baseRec
        let cleanHrvDelta = AppleHealthExportImporter.round1(hrvDelta)
        let cleanDeepDelta = Int(deepDelta.rounded())
        let cleanRhrDelta = AppleHealthExportImporter.round1(rhrDelta)

        var mitigations: [String] = []
        if input.alcoholDrinks >= 1 {
            mitigations.append("Añade 600–800 ml de agua con electrolitos antes de dormir y termina la última copa ≥3 h antes de acostarte.")
        }
        if residualCaff > 20 {
            mitigations.append("Con tu metabolismo (\(twin.caffeineSensitivityLabel.lowercased())), llegarías a la cama con \(Int(residualCaff)) mg de cafeína: adelanta el café antes de las \(twin.recommendedCaffeineCutoffLabel) o pasa a descafeinado.")
        }
        if input.sleepHours < twin.personalOptimalSleepHours - 0.4 {
            mitigations.append("Programa 20 min de siesta o NSDR mañana antes de las 15:30 para compensar el recorte de sueño.")
        }
        if mitigations.isEmpty {
            mitigations.append("Protocolo excelente: mantén habitación fresca (18 °C) y sin pantallas los últimos 30 min para consolidar esa recarga.")
        }

        let verdict: String = predRec >= 67
            ? "Mañana en verde estimado (\(predRec)%)"
            : (predRec >= 34 ? "Recuperación moderada estimada (\(predRec)%)" : "Riesgo alto de día en rojo (\(predRec)%)")
        let hrvSign = String(format: "%+.1f ms VFC", locale: Locale(identifier: "es_ES"), cleanHrvDelta)
        let deepSign = String(format: "%+d min sueño profundo", cleanDeepDelta)
        let rhrSign = String(format: "%+.1f ppm FCR", locale: Locale(identifier: "es_ES"), cleanRhrDelta)
        let recSign = cleanRecDelta >= 0 ? "+\(cleanRecDelta)" : "\(cleanRecDelta)"
        let explanation = "Partiendo de tu base personal (\(Int(baseHrvMs.rounded())) ms VFC · \(Int(baseRhrBpm.rounded())) ppm FCR), este escenario mueve tu recuperación \(recSign)% (\(hrvSign), \(deepSign), \(rhrSign))."

        return WhatIfSimulationResult(
            predictedRecoveryPct: predRec,
            recoveryDeltaPct: cleanRecDelta,
            hrvDeltaMs: cleanHrvDelta,
            deepSleepDeltaMin: cleanDeepDelta,
            rhrDeltaBpm: cleanRhrDelta,
            residualCaffeineAtBedMg: residualCaff,
            verdictTitle: verdict,
            explanation: explanation,
            mitigationSteps: mitigations
        )
    }

    static func computePostWorkoutAudit(
        workout: EffortEventItem,
        recoveryPct: Int?,
        profile: UserPhysiologyProfile,
        weather: WeatherPhysiologySnapshot?,
        intradayHrSamples: [TimedBiometricPoint] = []
    ) -> PostWorkoutPhysiologyAudit {
        let norms = computePersonalizedNorms(profile: profile)
        let maxHr = Double(max(norms.maxHrBpm, 150))
        let hrPct = workout.avgHrBpm > 0 ? (Double(workout.avgHrBpm) / maxHr) * 100.0 : 0

        var measuredDrift = 0
        if intradayHrSamples.count >= 6 {
            let mid = intradayHrSamples.count / 2
            let firstHalf = intradayHrSamples.prefix(mid).map(\.value)
            let secondHalf = intradayHrSamples.suffix(intradayHrSamples.count - mid).map(\.value)
            let m1 = firstHalf.reduce(0, +) / Double(firstHalf.count)
            let m2 = secondHalf.reduce(0, +) / Double(secondHalf.count)
            measuredDrift = max(0, Int((m2 - m1).rounded()))
        }
        let thermalBpm = weather?.estimatedHrDriftBpm ?? 0
        let totalDrift = max(measuredDrift, workout.durationMin >= 35 ? thermalBpm : thermalBpm / 2)

        let durHours = Double(max(workout.durationMin, 10)) / 60.0
        let highIntensity = hrPct >= 76.0 || workout.strainScore >= 13.0 || (workout.rpe ?? 0) >= 8
        let carbsPerKgHour = highIntensity ? 0.95 : 0.55
        let refillCarbs = max(20, Int((profile.weightKg * carbsPerKgHour * min(durHours, 2.5)).rounded()))
        let refillProt = max(25, Int((profile.weightKg * 0.38).rounded()))
        let baseSweatMl = Int((durHours * (highIntensity ? 720.0 : 480.0)).rounded())
        let weatherSweatExtra = Int((Double(weather?.extraHydrationMl ?? 0) * min(durHours, 1.5) * 0.65).rounded())
        let rehydMl = max(350, baseSweatMl + weatherSweatExtra)
        let sodiumMg = Int((Double(rehydMl) * (thermalBpm >= 5 ? 0.85 : 0.55)).rounded())

        let rec = recoveryPct ?? 65
        let effLabel: String
        let effHex: UInt64
        let matchLabel: String
        if rec < 40 && highIntensity {
            effLabel = "Sobrecarga sobre fatiga"
            effHex = 0xF97316
            matchLabel = "Exigente con recuperación baja (\(rec)%)"
        } else if totalDrift >= 8 {
            effLabel = "Deriva cardíaca elevada (+\(totalDrift) ppm)"
            effHex = 0xF5B942
            matchLabel = thermalBpm >= 4 ? "Impacto térmico por clima (\(thermalBpm) ppm)" : "Desacoplamiento aeróbico en 2ª mitad"
        } else {
            effLabel = "Asimilación fisiológica óptima"
            effHex = 0x3BD671
            matchLabel = recoveryPct != nil ? "Alineado con tu recuperación (\(rec)%)" : "Estímulo bien tolerado"
        }

        var summary = "Estímulo \(matchLabel.lowercased())."
        if totalDrift >= 4 {
            let thermNote = thermalBpm >= 4 ? " (incluye +\(thermalBpm) ppm por calor/humedad)" : ""
            summary += " Deriva estimada de +\(totalDrift) ppm\(thermNote)."
        }
        summary += " Ventana post-entreno ideal: \(refillCarbs) g de carbohidratos + \(refillProt) g de proteína y \(rehydMl) ml de agua con ~\(sodiumMg) mg de sodio."

        return PostWorkoutPhysiologyAudit(
            efficiencyLabel: effLabel,
            efficiencyColorHex: effHex,
            cardiacDriftBpm: totalDrift,
            thermalContributionBpm: thermalBpm,
            intensityMatchLabel: matchLabel,
            glycogenRefillCarbsG: refillCarbs,
            proteinRefillG: refillProt,
            rehydrationMl: rehydMl,
            sodiumMg: sodiumMg,
            summaryText: summary
        )
    }

    static func computeAdaptiveMicrocycle(
        plan: GoalEventPlan,
        anchorDate: Date,
        recoveryPct: Int?,
        freshMuscles: [String],
        autoDeload: Bool
    ) -> AdaptiveMicrocycleSnapshot {
        let cal = Calendar(identifier: .gregorian)
        let startToday = cal.startOfDay(for: anchorDate)
        let targetDt = AppFormatters.parseIsoDay(plan.targetDateIso).map { cal.startOfDay(for: $0) } ?? cal.date(byAdding: .day, value: 42, to: startToday)!
        let daysRem = max(0, cal.dateComponents([.day], from: startToday, to: targetDt).day ?? 0)
        let rec = recoveryPct ?? 65

        let (phaseName, badgeHex): (String, UInt64) = {
            if autoDeload || (recoveryPct != nil && rec < 36) { return ("Descarga Adaptativa", 0xF97316) }
            if daysRem <= 10 { return ("Taper Pre-Evento (\(daysRem)d)", 0x38BDF8) }
            if daysRem <= 24 { return ("Pico Específico", 0xA78BFA) }
            if daysRem <= 49 { return ("Construcción Progresiva", 0x3BD671) }
            return ("Base Aeróbica y Fuerza", 0x60A5FA)
        }()

        let wdShort = ["Dom", "Lun", "Mar", "Mié", "Jue", "Vie", "Sáb"]
        let focusLow = plan.sportFocus.lowercased()
        let isEndurance = focusLow.contains("carrer") || focusLow.contains("marat") || focusLow.contains("resist") || focusLow.contains("cicl") || focusLow.contains("triat")
        let isStrength = focusLow.contains("fuerza") || focusLow.contains("hipertrof") || focusLow.contains("muscul") || focusLow.contains("volumen")
        let topMuscle = freshMuscles.first ?? "tren superior"

        var dayPlans: [AdaptiveMicrocycleDayPlan] = []
        var todayRx = ""

        for offset in 0..<7 {
            guard let dt = cal.date(byAdding: .day, value: offset, to: startToday) else { continue }
            let iso = AppFormatters.isoDayString(from: dt)
            let wdIdx = max(0, min(6, cal.component(.weekday, from: dt) - 1))
            let isToday = (offset == 0)

            var title: String
            var tag: String
            var strainRng: String
            var hex: UInt64

            switch wdIdx {
            case 1:
                title = isEndurance ? "Rodaje Zona 2 + Core" : "Fuerza Principal (\(topMuscle))"
                tag = "Moderado"; strainRng = "11–14"; hex = 0x38BDF8
            case 2:
                title = isStrength ? "Hipertrofia Tracción / Pierna" : "Series Umbral / Calidad"
                tag = "Clave"; strainRng = "14–17"; hex = 0xF59E0B
            case 3:
                title = "Zona 2 suave o Movilidad activa"
                tag = "Recuperación"; strainRng = "6–9"; hex = 0x34D399
            case 4:
                title = isEndurance ? "Tempo específico + Fuerza preventiva" : "Fuerza Empuje / Sobrecarga"
                tag = "Moderado-Alto"; strainRng = "13–16"; hex = 0x60A5FA
            case 5:
                title = "Descanso activo · Paseo + Estiramientos"
                tag = "Ligero"; strainRng = "4–7"; hex = 0x34D399
            case 6:
                title = isEndurance ? "Tirada larga aeróbica" : "Sesión completa / Metabólico"
                tag = "Sesión Reina"; strainRng = "15–18"; hex = 0xA78BFA
            default:
                title = "Descanso total y recarga de sueño"
                tag = "Descanso"; strainRng = "3–6"; hex = 0x64748B
            }

            if daysRem <= 10 && tag == "Sesión Reina" {
                title = "Activación corta al ritmo objetivo (-40% vol.)"
                tag = "Taper"; strainRng = "9–12"; hex = 0x38BDF8
            }

            if isToday {
                if autoDeload || (recoveryPct != nil && rec < 38) {
                    title = "Movilidad + 25 min Zona 1 (adaptado a tu recuperación)"
                    tag = "Adaptado"; strainRng = "5–8"; hex = 0xF97316
                } else if recoveryPct != nil && rec >= 75 && tag == "Moderado" {
                    tag = "Verde Óptimo"; strainRng = "14–17"; hex = 0x3BD671
                }
                todayRx = "Hoy (\(phaseName)): \(title) · Strain objetivo \(strainRng)."
            }

            dayPlans.append(AdaptiveMicrocycleDayPlan(
                id: iso,
                dayShortLabel: wdShort[wdIdx],
                isToday: isToday,
                sessionTitle: title,
                intensityTag: tag,
                targetStrainRange: strainRng,
                accentHex: hex
            ))
        }

        return AdaptiveMicrocycleSnapshot(
            plan: plan,
            daysRemaining: daysRem,
            phaseName: phaseName,
            phaseBadgeColorHex: badgeHex,
            todayPrescription: todayRx,
            days: dayPlans
        )
    }
}
