import Foundation
import SwiftUI
import AppleWatchReader

extension WhoopPhysiologyEngine {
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
        let curLabel: String? = currentMid.map(formatMinutes)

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
            guard let dt = AppFormatters.parseIsoDay(iso, calendar: cal),
                  let nextDt = cal.date(byAdding: .day, value: 1, to: dt) else { return nil }
            let nextIso = AppFormatters.isoDayString(from: nextDt, calendar: cal)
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
        if let manMg = manualCaffeineMg, manMg > 0 {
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
