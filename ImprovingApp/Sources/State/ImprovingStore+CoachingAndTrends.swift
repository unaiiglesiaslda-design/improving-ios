import Foundation
import Combine
import SwiftUI
import UIKit
import AppleWatchReader
import WhoopBLE
import WhoopProtocol

extension ImprovingStore {
    // MARK: - 4-Hour Time-Aware Section Coaching Engine

    func currentFourHourBlockInfo(for date: Date = Date()) -> (blockIndex: Int, slotId: String, generatedAtLabel: String, nextUpdateLabel: String) {
        let cal = Calendar.current
        let hour = cal.component(.hour, from: date)
        let minute = cal.component(.minute, from: date)
        let blockIdx = hour / 4 // 0..5 -> 00:00, 04:00, 08:00, 12:00, 16:00, 20:00
        let todayIso = isoFormatter.string(from: date)
        let generatedAt = String(format: "%02d:%02d", hour, minute)
        let nextHour = ((blockIdx + 1) * 4) % 24
        let nextUpdate = String(format: "%02d:00", nextHour)
        return (blockIdx, "\(todayIso)_b\(blockIdx)", generatedAt, nextUpdate)
    }

    /// Domain-scoped signature so logging a glass of water or meal NEVER invalidates unrelated sections (e.g. Sueño or Fitness), saving Gemini quota!
    func sectionDataSignature(for section: CoachingSection) -> String {
        let d = currentDaySummary
        let wSig = (dayOffset == 0) ? "\(weatherSnapshot?.heatStressLevel ?? -1)" : "h"
        let calSig = (dayOffset == 0 && effectiveCalendarPrivacyMode != .disabled)
            ? "\(calendarContextSnapshot?.todayBrief.eventCount ?? 0)_\(calendarContextSnapshot?.todayBrief.cognitiveLoadIndex ?? 0)_\(calendarContextSnapshot?.tomorrowBrief.eventCount ?? 0)"
            : "nc"
        let styleSig = "\(coachAIEngine.rawValue)_\(coachPersonalityTone.rawValue)_\(coachDetailLevel.rawValue)_\(globalGoalMode.rawValue)_\(calSig)"
        switch section {
        case .sueno:
            return "\(styleSig)_slp_\(d?.hasRecordedSleep == true ? (d?.asleepMinutes ?? -1) : -1)_\(validSleepPct(for: d) ?? -1)_\(d?.deepMinutes ?? -1)_\(d?.remMinutes ?? -1)"
        case .recuperacion:
            return "\(styleSig)_rec_\(validRecoveryPct(for: d) ?? -1)_\(Int((d?.hrvMs ?? -1) * 10))_\(Int((d?.restingHrBpm ?? -1) * 10))_\(wSig)"
        case .esfuerzo:
            return "\(styleSig)_str_\(d?.strainPct ?? -1)_\(d?.workouts.count ?? 0)_\(d?.stepsCount ?? -1)_\(autoDeloadModeActive)_\(wSig)"
        case .estres:
            return "\(styleSig)_sts_\(d?.stressScore ?? -1)_\(d?.stressSamples5m.count ?? 0)"
        case .energia:
            return "\(styleSig)_eng_\(d?.energyBankPercent ?? -1)_\(d?.energySamples5m.count ?? 0)_\(totalCaloriesToday)"
        case .fitness:
            return "\(styleSig)_fit_\(d?.workouts.count ?? 0)_\(strengthLogs.count)_\(activeGoalEventPlan?.id ?? "none")_\(autoDeloadModeActive)"
        case .diario:
            let nHash = AppFormatters.stableHash64(journalNote(for: selectedDateIso))
            let jMood = journalMoodByDate[selectedDateIso] ?? 0
            return "\(styleSig)_dia_\(nHash)_\(jMood)_\(totalCaloriesToday)_\(Int(totalHydrationTodayMl))_\(labReports.count)_\(wSig)"
        case .hoy:
            let jMood = journalMoodByDate[selectedDateIso] ?? 0
            return "\(styleSig)_hoy_\(validRecoveryPct(for: d) ?? -1)_\(d?.strainPct ?? -1)_\(validSleepPct(for: d) ?? -1)_\(d?.workouts.count ?? 0)_\(totalCaloriesToday)_\(jMood)"
        }
    }

    /// Compact Diario facts (today + causal prior-day habits, mood, note, and verified 90d correlations)
    /// injected across sections so every inline AI message reflects the user's real lifestyle & habits.
    private func diarioRelevantFacts(for section: CoachingSection) -> [String] {
        var out: [String] = []
        let cal = Calendar.current
        let prevDate = cal.date(byAdding: .day, value: -1, to: selectedDate) ?? selectedDate
        let prevIso = isoFormatter.string(from: prevDate)
        let moodLabels = ["Agotado", "Bajo", "Normal", "Bien", "Excelente"]

        let allManual = allCatalogAndCustomEntries.filter { !$0.isAuto }
        let todayYes = allManual.compactMap { spec -> String? in
            let eff = effectiveJournalHabitState(id: spec.id, for: selectedDateIso)
            return eff.state == .yes ? spec.title : nil
        }
        let prevYes = allManual.compactMap { spec -> String? in
            let eff = effectiveJournalHabitState(id: spec.id, for: prevIso)
            return eff.state == .yes ? spec.title : nil
        }

        if let m = journalMoodByDate[selectedDateIso] {
            out.append("Estado de ánimo Diario: \(m)/5 (\(moodLabels[max(0, min(4, m - 1))]))")
        }

        switch section {
        case .hoy, .recuperacion, .sueno:
            if !prevYes.isEmpty {
                out.append("Hábitos del Diario de ayer (clave para hoy): \(prevYes.prefix(5).joined(separator: ", "))")
            }
            if !todayYes.isEmpty {
                out.append("Hábitos marcados hoy en Diario: \(todayYes.prefix(4).joined(separator: ", "))")
            }
            let target: JournalImpactTarget = (section == .sueno) ? .sleep : .recovery
            let topCorr = computeJournalImpacts(for: target, windowDays: 90)
                .filter { $0.reliability == .high && ($0.isStatisticallySignificant || ($0.pValue ?? 1.0) < 0.15) && abs($0.impactPct) >= 2 }
                .prefix(2)
            if !topCorr.isEmpty {
                let txt = topCorr.map { "\($0.title) \($0.formattedImpactText) en \(target.rawValue)" }.joined(separator: "; ")
                out.append("Correlaciones reales de tu Diario (90d): \(txt)")
            }
        case .estres, .energia:
            if !todayYes.isEmpty {
                out.append("Hábitos del Diario hoy: \(todayYes.prefix(5).joined(separator: ", "))")
            }
            let topStress = computeJournalImpacts(for: .stress, windowDays: 90)
                .filter { $0.reliability == .high && ($0.isStatisticallySignificant || ($0.pValue ?? 1.0) < 0.15) && abs($0.impactPct) >= 2 }
                .prefix(2)
            if !topStress.isEmpty {
                let txt = topStress.map { "\($0.title) \($0.formattedImpactText) en Estrés" }.joined(separator: "; ")
                out.append("Correlaciones de tu Diario (90d): \(txt)")
            }
        case .esfuerzo, .fitness:
            let fitRelevantIds: Set<String> = ["illness", "fever", "injury", "muscle_soreness", "creatine", "pre_workout", "alcohol", "caffeine", "electrolytes", "rest_day", "heavy_leg_day"]
            let todayFit = allManual.compactMap { spec -> String? in
                guard fitRelevantIds.contains(spec.id) else { return nil }
                return effectiveJournalHabitState(id: spec.id, for: selectedDateIso).state == .yes ? spec.title : nil
            }
            let prevFit = allManual.compactMap { spec -> String? in
                guard fitRelevantIds.contains(spec.id) else { return nil }
                return effectiveJournalHabitState(id: spec.id, for: prevIso).state == .yes ? spec.title : nil
            }
            if !todayFit.isEmpty {
                out.append("Contexto Diario hoy: \(todayFit.prefix(5).joined(separator: ", "))")
            } else if !prevFit.isEmpty {
                out.append("Contexto Diario ayer: \(prevFit.prefix(4).joined(separator: ", "))")
            }
        case .diario:
            break
        }

        if section != .diario && !redactPIIFromAI {
            let note = AppSecurityGuard.sanitizeUntrustedTextForAI(journalNote(for: selectedDateIso), maxLength: 140)
            if !note.isEmpty {
                out.append("Nota personal del Diario hoy: «\(note)»")
            }
        }
        return out
    }

    func coachingSlotKey(for section: CoachingSection, now: Date = Date()) -> String {
        let info = currentFourHourBlockInfo(for: now)
        return "\(section.rawValue)_\(info.slotId)_\(selectedDateIso)_\(sectionDataSignature(for: section))"
    }

    func coachingCard(for section: CoachingSection) -> SectionCoachingCard? {
        guard isAIEnabled else { return nil }
        return sectionCoachingCache[coachingSlotKey(for: section)]
    }

    func isLoadingCoaching(for section: CoachingSection) -> Bool {
        guard isAIEnabled else { return false }
        return loadingCoachingSections.contains(section)
    }

    func buildSectionFacts(for section: CoachingSection) -> (facts: [String], hasData: Bool) {
        let av = dataAvailability
        let d = currentDaySummary
        var facts: [String] = []

        switch section {
        case .hoy:
            if av.hasRecoveryData {
                let rec30 = trailingCalendarSummaries(days: 30).compactMap { validRecoveryPct(for: $0.summary) }
                if !rec30.isEmpty {
                    let avgRec = Int((Double(rec30.reduce(0, +)) / Double(rec30.count)).rounded())
                    let dRec = recoveryPercent - avgRec
                    facts.append("Recuperación \(recoveryPercent)% (\(dRec >= 0 ? "+" : "")\(dRec)% vs media \(avgRec)%, \(recoveryStatusText))")
                } else {
                    facts.append("Recuperación \(recoveryPercent)% (\(recoveryStatusText))")
                }
            }
            if av.hasStrainData { facts.append("Esfuerzo \(strainPercent)% (rango objetivo \(effortTargetRangeText))") }
            if av.hasSleepData {
                let debt = d?.sleepDebtMinutes ?? 0
                let debtPart = debt >= 20 ? ", deuda \(debt) min" : ""
                facts.append("Sueño \(sleepDurationText) (\(sleepPercent)%\(debtPart))")
            }
            if av.hasHrvData {
                let recentHrv = trailingCalendarSummaries(days: 30).compactMap { $0.summary?.hrvMs }
                if !recentHrv.isEmpty {
                    let avgH = recentHrv.reduce(0, +) / Double(recentHrv.count)
                    let pct = avgH > 1 ? Int(((hrvMs - avgH) / avgH * 100.0).rounded()) : 0
                    facts.append(String(format: "VFC %.1f ms (%@%d%% vs media %.1f ms)", locale: AppFormatters.esLocale, hrvMs, pct >= 0 ? "+" : "", pct, avgH))
                } else {
                    facts.append(String(format: "VFC %.1f ms", locale: AppFormatters.esLocale, hrvMs))
                }
            }
            if av.hasRestingHrData {
                let recentRhr = trailingCalendarSummaries(days: 30).compactMap { $0.summary?.restingHrBpm }
                if !recentRhr.isEmpty {
                    let avgR = recentRhr.reduce(0, +) / Double(recentRhr.count)
                    let diffR = restingHrBpm - avgR
                    facts.append(String(format: "FCR %.1f ppm (%@%.1f vs media)", locale: AppFormatters.esLocale, restingHrBpm, diffR >= 0 ? "+" : "", diffR))
                } else {
                    facts.append(String(format: "FCR %.1f ppm", locale: AppFormatters.esLocale, restingHrBpm))
                }
            }
            if av.hasEnergyData { facts.append("Batería al \(energyPercent)%") }
            if av.hasStressData {
                if dayOffset == 0 && !stressSamplesToday.isEmpty {
                    facts.append("Estrés actual \(currentStressScore)/100 (\(stressStatusLabel)) con media \(stressAvg ?? stressScore)/100")
                } else {
                    facts.append("Estrés medio \(stressScore)/100 (\(stressStatusLabel))")
                }
            }
            if totalCaloriesToday > 0 {
                let g = effectiveNutritionGoals
                let remP = max(g.proteinG - totalProteinToday, 0)
                facts.append("Nutrición: \(totalCaloriesToday)/\(g.kcal) kcal, faltan \(remP) g de proteína")
            }
            if let steps = stepsCount { facts.append("\(steps) pasos") }
            let hrvStabHoy = hrvStabilityAndPeak(for: selectedDateIso)
            if hrvStabHoy.isPossibleParasympatheticSaturation {
                facts.append("Alerta VFC: posible saturación parasimpática (falso verde) — \(hrvStabHoy.triggers.joined(separator: ", "))")
            } else if hrvStabHoy.isPeakSupercompensationWindow, let cv = hrvStabHoy.lnHrvCvPct7d {
                facts.append(String(format: "Ventana de Pico real detectada: VFC estable (CV %.1f%%)", locale: AppFormatters.esLocale, cv))
            }
            let mpHoy = mentalPhysicalStress(for: selectedDateIso)
            if mpHoy.hasData && mpHoy.activeStressMinutes >= 15 {
                facts.append("Estrés separado por movimiento: \(mpHoy.mentalStressMinutes) min mental en reposo (\(mpHoy.peaks.count) picos) vs \(mpHoy.physicalLoadMinutes) min físico")
            }
            if dayOffset == 0, effectiveCalendarPrivacyMode != .disabled, let calSnap = calendarContextSnapshot {
                var calParts: [String] = []
                if calSnap.todayBrief.eventCount > 0 {
                    calParts.append("\(calSnap.todayBrief.eventCount) eventos hoy (carga cognitiva \(calSnap.todayBrief.cognitiveLoadIndex)/100)")
                }
                if let win = calSnap.todayBrief.bestWorkoutWindow {
                    let ws = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.startEpoch))
                    let we = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.endEpoch))
                    calParts.append("mejor hueco libre \(ws)–\(we)")
                }
                if let early = upcomingEarlyWakeWarning() {
                    calParts.append("mañana compromiso temprano (\(AppSecurityGuard.sanitizeUntrustedTextForAI(early.label, maxLength: 80)))")
                }
                if !calParts.isEmpty { facts.append("Agenda real: " + calParts.joined(separator: ", ")) }
            }
            facts.append(contentsOf: diarioRelevantFacts(for: .hoy))
            return (facts, av.hasAnyRecordedData)

        case .esfuerzo:
            if av.hasStrainData { facts.append("Esfuerzo diario \(strainPercent)% (Strain \(String(format: "%.1f", strain21))/21, estado \(strainStatusText))") }
            if av.hasRecoveryData { facts.append("Rango objetivo óptimo según recuperación \(recoveryPercent)%: \(effortTargetRangeText)") }
            if let kcal = d?.activeKcal { facts.append("Calorías activas: \(kcal) kcal") }
            if let steps = stepsCount { facts.append("Pasos: \(steps)") }
            if let hr = liveHrBpm { facts.append("FC diurna media: \(hr) ppm") }
            if !workoutsToday.isEmpty {
                let wDesc = workoutsToday.map { w in
                    var s = "\(AppSecurityGuard.sanitizeUntrustedTextForAI(w.title, maxLength: 60)) de \(w.durationMin) min (\(w.strainPct)% esfuerzo"
                    if w.kcal > 0 { s += ", \(w.kcal) kcal" }
                    if w.avgHrBpm > 0 { s += ", FC media \(w.avgHrBpm) ppm" }
                    s += ")"
                    return s
                }.joined(separator: "; ")
                facts.append("Entrenamientos: \(wDesc)")
            }
            let z = d?.hrZoneMinutes ?? []
            if z.reduce(0, +) > 0 {
                facts.append("Minutos por zonas de FC Z1-Z5: \(z.enumerated().map { "Z\($0.offset + 1) \($0.element)m" }.joined(separator: ", "))")
            }
            if dayOffset == 0, let w = weatherSnapshot {
                let cityLabel = redactPIIFromAI ? "tu zona" : AppSecurityGuard.sanitizeUntrustedTextForAI(w.cityName, maxLength: 60)
                facts.append("Clima local (\(cityLabel)): \(w.effortImpactSummary)")
            }
            if dayOffset == 0, effectiveCalendarPrivacyMode != .disabled, let win = calendarContextSnapshot?.todayBrief.bestWorkoutWindow {
                let ws = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.startEpoch))
                let we = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.endEpoch))
                facts.append("Ventana libre real en tu calendario para entrenar hoy: \(ws)–\(we) (\(win.durationMinutes) min)")
            }
            facts.append(contentsOf: diarioRelevantFacts(for: .esfuerzo))
            return (facts, av.hasStrainData || av.hasWorkoutData)

        case .recuperacion:
            if av.hasRecoveryData { facts.append("Recuperación \(recoveryPercent)% (\(recoveryStatusText))") }
            if av.hasHrvData {
                let recentHrv = trailingCalendarSummaries(days: 30).compactMap { $0.summary?.hrvMs }
                let avg30 = recentHrv.isEmpty ? nil : (recentHrv.reduce(0, +) / Double(recentHrv.count))
                if let a = avg30 {
                    facts.append(String(format: "VFC nocturna %.1f ms frente a tu media de 30 días de %.1f ms", locale: AppFormatters.esLocale, hrvMs, a))
                } else {
                    facts.append(String(format: "VFC nocturna %.1f ms", locale: AppFormatters.esLocale, hrvMs))
                }
            }
            if av.hasRestingHrData {
                let recentRhr = trailingCalendarSummaries(days: 30).compactMap { $0.summary?.restingHrBpm }
                let avg30 = recentRhr.isEmpty ? nil : (recentRhr.reduce(0, +) / Double(recentRhr.count))
                if let a = avg30 {
                    facts.append(String(format: "FC en reposo durmiendo %.1f ppm frente a tu media de 30 días de %.1f ppm", locale: AppFormatters.esLocale, restingHrBpm, a))
                } else {
                    facts.append(String(format: "FC en reposo durmiendo %.1f ppm", locale: AppFormatters.esLocale, restingHrBpm))
                }
            }
            if av.hasRespData { facts.append(String(format: "Frecuencia respiratoria %.1f rpm", locale: AppFormatters.esLocale, respRateRpm)) }
            if let sp = spo2Value { facts.append(String(format: "SpO2 nocturna %.1f%%", locale: AppFormatters.esLocale, sp)) }
            if let td = resolvedWristTempDeltaC(for: d) {
                facts.append("Desviación térmica de la muñeca \(ImprovingStore.formatTempDelta(td)) respecto a tu línea base nocturna")
            }
            if dayOffset == 0, let w = weatherSnapshot {
                let cityLabel = redactPIIFromAI ? "tu zona" : AppSecurityGuard.sanitizeUntrustedTextForAI(w.cityName, maxLength: 60)
                facts.append("Clima y recuperación (\(cityLabel)): \(w.recoveryImpactSummary)")
            }
            let hrvStabRec = hrvStabilityAndPeak(for: selectedDateIso)
            if hrvStabRec.hasEnoughDataForCv, let cv = hrvStabRec.lnHrvCvPct7d, let band = hrvStabRec.stabilityBand {
                facts.append(String(format: "Estabilidad VFC 7 días: CV %.1f%% (%@) — estado: %@", locale: AppFormatters.esLocale, cv, band.title, hrvStabRec.readinessState.title))
                if hrvStabRec.isPossibleParasympatheticSaturation {
                    facts.append("Aviso de posible falso verde (saturación parasimpática): \(hrvStabRec.triggers.joined(separator: "; "))")
                } else if hrvStabRec.isPeakSupercompensationWindow {
                    facts.append("Ventana de supercompensación / pico activa")
                }
            }
            facts.append(contentsOf: diarioRelevantFacts(for: .recuperacion))
            return (facts, av.hasRecoveryData || av.hasHrvData || av.hasRestingHrData)

        case .sueno:
            let sess = d?.sleepSession
            if av.hasSleepData {
                let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile)
                let targetMin = Int((norms.sleepTargetHours * 60.0).rounded())
                let actualMin = d?.asleepMinutes ?? 0
                let deltaMin = actualMin - targetMin
                let deltaStr = actualMin > 0 ? ", \(deltaMin >= 0 ? "+" : "")\(deltaMin) min vs meta \(targetMin / 60)h \(String(format: "%02d", targetMin % 60))m" : ""
                facts.append("Sueño \(sleepDurationText) (\(sleepPercent)%, \(sleepStatusText)\(deltaStr))")
            }
            if let bed = d?.inBedMinutes, bed > 0 { facts.append("Tiempo en cama \(sleepInBedText)") }
            if let s = sess?.startTimeLabel, let e = sess?.endTimeLabel { facts.append("Horario real: acostado \(s) hasta despertar \(e)") }
            if let eff = sess?.efficiencyPct { facts.append("Eficiencia del sueño \(eff)%") }
            if let deep = d?.deepMinutes, deep > 0 { facts.append("Sueño profundo \(deep) min") }
            if let rem = d?.remMinutes, rem > 0 { facts.append("Sueño REM \(rem) min") }
            if let lat = sess?.latencyMinutes { facts.append("Latencia para dormirse \(lat) min") }
            if let dip = sess?.hrDipPct { facts.append(String(format: "Disminución nocturna de FC %.1f%%", locale: AppFormatters.esLocale, dip)) }
            if let debt = d?.sleepDebtMinutes, debt > 0 { facts.append("Deuda de sueño acumulada \(debt) min") }
            if let noc = nocturnalHrMorphology(for: selectedDateIso) {
                let dipStr = noc.dipPct.map { String(format: "Dip %.1f%% (%@)", locale: AppFormatters.esLocale, $0, noc.dipClass?.shortBadge ?? "") } ?? ""
                facts.append("Curva nocturna de FC: patrón \(noc.pattern.title), nadir \(Int(noc.nadirHrBpm.rounded())) ppm a las \(noc.nadirTimeLabel) (\(noc.minutesToNadirFormatted))\(dipStr.isEmpty ? "" : ", \(dipStr)")")
                facts.append("Sueño verdaderamente restaurador: \(noc.restorativeFormatted) (\(noc.restorativePct)% del tiempo dormido) con \(noc.silentArousalsCount) micro-despertares autonómicos ocultos")
            }
            if dayOffset == 0, let early = upcomingEarlyWakeWarning() {
                facts.append("Mañana tienes compromiso temprano en agenda: \(AppSecurityGuard.sanitizeUntrustedTextForAI(early.label, maxLength: 80))")
            }
            facts.append(contentsOf: diarioRelevantFacts(for: .sueno))
            return (facts, av.hasSleepData)

        case .estres:
            let samples = stressSamplesToday
            if av.hasStressData {
                facts.append("Estrés actual \(displayStressScore)/100 (\(stressStatusLabel)), media diaria \(stressAvg ?? stressScore)/100 con \(samples.count) muestras reales")
            }
            if let mx = stressMax, let mn = stressMin { facts.append("Rango del día: mínimo \(mn) y pico máximo \(mx)") }
            if let peak = samples.max(by: { $0.value < $1.value }) {
                let hhmm = String(format: "%02d:%02d", (peak.minuteOfDay / 60) % 24, peak.minuteOfDay % 60)
                facts.append("Pico más alto alrededor de las \(hhmm) con \(Int(peak.value.rounded()))/100")
            }
            let stepMin = samples.count > 40 ? 5 : 60
            let highMin = samples.filter { $0.value >= 65 }.count * stepMin
            let lowMin = samples.filter { $0.value < 35 }.count * stepMin
            if !samples.isEmpty {
                facts.append("Tiempo en estrés alto: \(highMin) min; en estrés bajo: \(lowMin / 60) h \(lowMin % 60) min")
            }
            if dayOffset == 0, let corr = calendarStressPeakCorrelationToday(day: d) {
                let hhmm = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: corr.peakEpoch))
                let label = AppSecurityGuard.sanitizeUntrustedTextForAI(corr.event.promptTitle(privacyMode: effectiveCalendarPrivacyMode), maxLength: 80)
                facts.append("Tu pico máximo (\(corr.peakStress)/100 a las \(hhmm)) coincidió con «\(label)» en tu calendario")
            }
            let mpSt = mentalPhysicalStress(for: selectedDateIso)
            if mpSt.hasData {
                facts.append("Separación real mental vs físico: \(mpSt.mentalStressMinutes) min de estrés mental en reposo (\(mpSt.mentalSharePct)%, score \(mpSt.mentalStressScore)/100) y \(mpSt.physicalLoadMinutes) min de carga física (\(mpSt.physicalSharePct)%)")
                if let topPeak = mpSt.peaks.max(by: { $0.peakIntensity < $1.peakIntensity }) {
                    let safeHint = topPeak.contextHint.map { ", \(AppSecurityGuard.sanitizeUntrustedTextForAI($0, maxLength: 80))" } ?? ""
                    facts.append("Mayor pico mental en reposo: \(topPeak.timeRangeLabel) (+\(Int(topPeak.excessHrBpm.rounded())) ppm sentado, \(topPeak.stepsInWindow) pasos\(safeHint))")
                }
            }
            facts.append(contentsOf: diarioRelevantFacts(for: .estres))
            return (facts, av.hasStressData)

        case .energia:
            let samples = energySamplesToday
            if av.hasEnergyData { facts.append("Nivel actual de batería de energía: \(energyPercent)%") }
            if let first = samples.first {
                let t = String(format: "%02d:%02d", (first.minuteOfDay / 60) % 24, first.minuteOfDay % 60)
                facts.append("Inicio continuo a las \(t) desde \(Int(first.value.rounded()))% heredado de la jornada previa")
            }
            if let peak = samples.max(by: { $0.value < $1.value }) {
                let t = String(format: "%02d:%02d", (peak.minuteOfDay / 60) % 24, peak.minuteOfDay % 60)
                facts.append("Pico de recarga de \(Int(peak.value.rounded()))% a las \(t)")
                if let first = samples.first, let last = samples.last {
                    let charged = max(Int((peak.value - first.value).rounded()), 0)
                    let drained = max(Int((peak.value - last.value).rounded()), 0)
                    facts.append("Balance del día: +\(charged)% cargado y -\(drained)% gastado")
                }
            }
            facts.append(contentsOf: diarioRelevantFacts(for: .energia))
            return (facts, av.hasEnergyData)

        case .fitness:
            let last30 = trailingCalendarSummaries(days: 30)
            let w30 = last30.flatMap { $0.summary?.workouts ?? [] }
            let last7 = trailingCalendarSummaries(days: 7)
            let strain7 = last7.compactMap { $0.summary?.strainPct }
            let strMin7 = last7.compactMap { $0.summary?.strengthMinutes }.reduce(0, +)
            let cardioLoad = trainingLoadAnalysis(tab: .cardio, spanDays: 31, windowPageOffset: 0)
            let muscularLoad = trainingLoadAnalysis(tab: .muscular, spanDays: 31, windowPageOffset: 0)
            if av.hasRecoveryData {
                facts.append("Recuperación \(recoveryPercent)% (\(recoveryStatusText)) · Esfuerzo hoy \(strainPercent)% (rango objetivo \(effortTargetRangeText))")
            }
            if cardioLoad.hasAnyData {
                facts.append("Carga cardio: \(cardioLoad.currentLoad) (\(cardioLoad.currentState.rawValue), rango óptimo \(cardioLoad.optimalLow)–\(cardioLoad.optimalHigh))")
            }
            if muscularLoad.hasAnyData {
                facts.append("Carga muscular: \(muscularLoad.currentLoad) (\(muscularLoad.currentState.rawValue))")
            }
            let muscleSnaps = muscleGroupSnapshots()
            let freshMuscles = muscleSnaps.filter { $0.state == .recovered && $0.freshnessPct >= 85 }.prefix(3).map { "\($0.muscle.rawValue) \($0.freshnessPct)%" }
            let tiredMuscles = muscleSnaps.filter { $0.state == .fatigued || $0.state == .exhausted }.prefix(3).map { "\($0.muscle.rawValue) \($0.freshnessPct)%" }
            if !freshMuscles.isEmpty {
                facts.append("Músculos frescos listos: \(freshMuscles.joined(separator: ", "))")
            }
            if !tiredMuscles.isEmpty {
                facts.append("Músculos fatigados: \(tiredMuscles.joined(separator: ", "))")
            }
            if !workoutsToday.isEmpty {
                facts.append("Entrenos hoy: \(workoutsToday.map { "\(AppSecurityGuard.sanitizeUntrustedTextForAI($0.title, maxLength: 60)) \($0.durationMin) min (\($0.strainPct)% esfuerzo)" }.joined(separator: ", "))")
            } else if let lastWk = w30.last {
                facts.append("Última sesión reciente: \(AppSecurityGuard.sanitizeUntrustedTextForAI(lastWk.title, maxLength: 60)) \(lastWk.durationMin) min (\(lastWk.strainPct)% esfuerzo)")
            }
            if !w30.isEmpty {
                let mins30 = w30.reduce(0) { $0 + $1.durationMin }
                let kcal30 = w30.reduce(0) { $0 + $1.kcal }
                facts.append("30 días: \(w30.count) sesiones, \(mins30 / 60)h \(mins30 % 60)m y \(kcal30) kcal")
            }
            if !strain7.isEmpty {
                let avg7 = Int((Double(strain7.reduce(0, +)) / Double(strain7.count)).rounded())
                facts.append("Esfuerzo medio 7d: \(avg7)% · fuerza 7d: \(strMin7) min")
            }
            if let vo2 = latestVo2Max { facts.append(String(format: "VO2 máx. %.1f", locale: AppFormatters.esLocale, vo2)) }
            if let hrr = latestHrRecoveryBpm { facts.append("HRR 1 min: \(Int(hrr.rounded())) ppm") }
            let hasFitData = !facts.isEmpty
            facts.append(contentsOf: diarioRelevantFacts(for: .fitness))
            return (facts, hasFitData)

        case .diario:
            let allManual = allCatalogAndCustomEntries.filter { !$0.isAuto }
            let dayTimes = journalEventTimesByDate[selectedDateIso] ?? [:]
            let yesTitles = allManual.compactMap { spec -> String? in
                let eff = effectiveJournalHabitState(id: spec.id, for: selectedDateIso)
                guard eff.state == .yes else { return nil }
                if let t = dayTimes[spec.id], !t.isEmpty { return "\(spec.title) (\(t))" }
                return spec.title
            }
            let noTitles = allManual.compactMap { spec -> String? in
                let eff = effectiveJournalHabitState(id: spec.id, for: selectedDateIso)
                return eff.state == .no ? spec.title : nil
            }
            let prevIso = isoFormatter.string(from: Calendar.current.date(byAdding: .day, value: -1, to: selectedDate) ?? selectedDate)
            let prevYesTitles = allManual.compactMap { spec -> String? in
                effectiveJournalHabitState(id: spec.id, for: prevIso).state == .yes ? spec.title : nil
            }
            if !yesTitles.isEmpty {
                facts.append("Hábitos SÍ hoy (\(yesTitles.count)): \(yesTitles.prefix(7).joined(separator: ", "))")
            }
            if !noTitles.isEmpty {
                facts.append("Hábitos NO hoy: \(noTitles.prefix(4).joined(separator: ", "))")
            }
            if !prevYesTitles.isEmpty {
                facts.append("Hábitos de ayer (efecto en hoy): \(prevYesTitles.prefix(5).joined(separator: ", "))")
            }
            let moodLabels = ["Agotado", "Bajo", "Normal", "Bien", "Excelente"]
            if let moodVal = journalMoodByDate[selectedDateIso] {
                facts.append("Estado de ánimo hoy: \(moodVal)/5 (\(moodLabels[max(0, min(4, moodVal - 1))]))")
            }
            let topRecTrends = computeJournalImpacts(for: .recovery, windowDays: 90)
                .filter { $0.reliability != .locked && abs($0.impactPct) >= 2 }
                .prefix(2)
            let topSlpTrends = computeJournalImpacts(for: .sleep, windowDays: 90)
                .filter { $0.reliability != .locked && abs($0.impactPct) >= 2 }
                .prefix(2)
            let combinedTrends = topRecTrends.map { "\($0.title) \($0.formattedImpactText) Rec" }
                + topSlpTrends.map { "\($0.title) \($0.formattedImpactText) Sueño" }
            if !combinedTrends.isEmpty {
                facts.append("Tendencias reales de tu Diario (90d): \(combinedTrends.joined(separator: "; "))")
            }
            let note = journalNote(for: selectedDateIso)
            if !note.isEmpty && !redactPIIFromAI {
                facts.append("Nota personal del Diario: «\(AppSecurityGuard.sanitizeUntrustedTextForAI(note, maxLength: 200))»")
            }
            let timing = caffeineAndMealTimingToday
            if timing.totalCaffeineTodayMg > 0 {
                facts.append("Cafeína hoy \(Int(timing.totalCaffeineTodayMg)) mg, residual al acostarse \(Int(timing.estimatedCaffeineAtBedtimeMg)) mg")
            }
            if totalCaloriesToday > 0 {
                let goals = effectiveNutritionGoals
                facts.append("Nutrición hoy: \(totalCaloriesToday)/\(goals.kcal) kcal, proteína \(totalProteinToday)/\(goals.proteinG) g, carbos \(totalCarbsToday)/\(goals.carbsG) g")
            }
            let dyn = dynamicStrainNutritionSnapshot
            if dyn.isEnabled && (dyn.isHighLoad || dyn.isRestDay) {
                facts.append("Carb Cycling activo: \(dyn.phaseTitle) · \(dyn.summaryText)")
            }
            if av.hasRecoveryData || av.hasHrvData {
                var bio: [String] = []
                if av.hasRecoveryData { bio.append("Recuperación \(recoveryPercent)%") }
                if av.hasHrvData { bio.append(String(format: "VFC %.1f ms", locale: AppFormatters.esLocale, hrvMs)) }
                if av.hasSleepData { bio.append("Sueño \(sleepPercent)%") }
                facts.append("Biometría actual: \(bio.joined(separator: ", "))")
            }
            if !redactPIIFromAI && !latestBiomarkersByName.isEmpty {
                let flagged = latestBiomarkersByName.filter { $0.status != .normal }.prefix(3)
                if !flagged.isEmpty {
                    facts.append("Analíticas fuera de rango: \(flagged.map { "\($0.name) \(String(format: "%.1f", $0.value)) \($0.unit) (\($0.status.rawValue))" }.joined(separator: ", "))")
                }
            }
            if let topCausal = unifiedCausalInsights.first, topCausal.id != "cross_ready_calibration" {
                facts.append("Hallazgo causal cruzado: \(topCausal.title) (\(topCausal.impactBadge))")
            }
            if dayOffset == 0, let w = weatherSnapshot {
                let cityLabel = redactPIIFromAI ? "tu zona" : AppSecurityGuard.sanitizeUntrustedTextForAI(w.cityName, maxLength: 60)
                facts.append("Clima hoy (\(cityLabel)): \(w.effortImpactSummary)")
            }
            if dayOffset == 0, effectiveCalendarPrivacyMode != .disabled, let calSnap = calendarContextSnapshot, calSnap.todayBrief.eventCount > 0 {
                facts.append("Carga de agenda hoy: \(calSnap.todayBrief.eventCount) eventos (\(calSnap.todayBrief.cognitiveLoadIndex)/100)")
            }
            return (facts, !facts.isEmpty)
        }
    }

    func refreshCoachingIfNeeded(for section: CoachingSection, force: Bool = false) {
        guard shouldShowEmbeddedAiMessages else { return }
        let now = Date()
        let info = currentFourHourBlockInfo(for: now)
        let key = coachingSlotKey(for: section, now: now)
        if !force && sectionCoachingCache[key] != nil { return }

        coachingTasks[section]?.cancel()
        loadingCoachingSections.insert(section)

        let ctx = buildBiometricContextJson()
        let secFacts = buildSectionFacts(for: section)
        let missing = dataAvailability.missingCategoryNames
        let prevHead = lastHeadlineBySection[section] ?? sectionCoachingCache[key]?.headline
        let engine = coachAIEngine
        let apiKey = geminiApiKey
        let model = selectedGeminiModel
        let allowCloud = effectiveCloudAIAllowed
        let allowKeyless = engine.allowsCloudGemini && allowKeylessAIFallback
        let tone = coachPersonalityTone
        let detail = coachDetailLevel
        let gMode = globalGoalMode
        pruneExpiredCoachMemoriesIfNeeded()
        let memories = redactPIIFromAI ? [] : CoachConsciousnessEngine.formatCompactDigestForPrompt(
            memories: coachMemories,
            episodes: coachEpisodes,
            section: section,
            maxMemories: 6
        )
        let userName = redactPIIFromAI ? "Usuario" : userProfile.userName
        let selIso = selectedDateIso
        let isToday = dayOffset == 0

        coachingTasks[section] = Task { [weak self] in
            var card: SectionCoachingCard? = nil
            if engine.usesAppleIntelligence && secFacts.hasData && AppleIntelligenceCoachService.isAvailableNow {
                card = await AppleIntelligenceCoachService.shared.generateSectionCoaching(
                    section: section,
                    fullContextJson: ctx.json,
                    sectionFacts: secFacts.facts,
                    previousHeadline: prevHead,
                    userName: userName,
                    tone: tone,
                    detailLevel: detail,
                    memoryNotes: memories,
                    goalMode: gMode,
                    slotKey: key,
                    generatedAtLabel: info.generatedAtLabel,
                    nextUpdateLabel: info.nextUpdateLabel,
                    now: now
                )
            }
            let resolvedCard: SectionCoachingCard
            if let appleCard = card {
                resolvedCard = appleCard
            } else {
                resolvedCard = await GeminiCoachService.shared.generateSectionCoaching(
                    section: section,
                    currentDate: now,
                    selectedDateIso: selIso,
                    isViewingToday: isToday,
                    userName: userName,
                    biometricContextJson: ctx.json,
                    sectionFacts: secFacts.facts,
                    missingCategories: missing,
                    previousHeadline: prevHead,
                    hasSectionData: secFacts.hasData,
                    slotKey: key,
                    generatedAtLabel: info.generatedAtLabel,
                    nextUpdateLabel: info.nextUpdateLabel,
                    apiKey: engine.allowsCloudGemini ? apiKey : "",
                    selectedModel: model,
                    allowCloudAI: allowCloud,
                    allowKeylessFallback: allowKeyless,
                    tone: tone,
                    detailLevel: detail
                )
            }
            await MainActor.run {
                guard let self, !Task.isCancelled, self.isAIEnabled else { return }
                self.sectionCoachingCache[key] = resolvedCard
                self.sectionCoachingTimestamps[key] = Date().timeIntervalSince1970
                self.lastHeadlineBySection[section] = resolvedCard.headline
                self.loadingCoachingSections.remove(section)
                self.archiveAiInsight(section: section, emoji: resolvedCard.emoji, headline: resolvedCard.headline, body: resolvedCard.body)
                // Evict oldest entries by real LRU timestamp (never alphabetical, which previously evicted energia/esfuerzo!)
                if self.sectionCoachingCache.count > 35 {
                    let dropCount = self.sectionCoachingCache.count - 35
                    let oldestKeys = self.sectionCoachingCache.keys.sorted { lhs, rhs in
                        (self.sectionCoachingTimestamps[lhs] ?? 0) < (self.sectionCoachingTimestamps[rhs] ?? 0)
                    }.prefix(dropCount)
                    for k in oldestKeys {
                        self.sectionCoachingCache.removeValue(forKey: k)
                        self.sectionCoachingTimestamps.removeValue(forKey: k)
                    }
                }
                self.persistState()
            }
        }
    }

    /// Unified metric insight generator respecting the 4-mode `CoachAIEngine`:
    /// returns `nil` in `.disabled` (`Sin IA`) so zero AI cards appear, and upgrades with on-device Apple Intelligence in `.appleIntelligence`/`.hybrid`.
    func fetchMetricFloatingInsight(
        metricId: String,
        metricTitle: String,
        currentValueText: String,
        normalRangeText: String,
        recoveryPct: Int?,
        strainPct: Int?,
        hrvMs: Double?,
        restingHrBpm: Double?,
        sleepDurationText: String?,
        energyPct: Int?,
        stressScore: Int?,
        hasData: Bool,
        seed: Int? = nil
    ) async -> MetricFloatingAiInsight? {
        guard isAIEnabled else { return nil }
        let engine = coachAIEngine
        let profile = userProfile
        var insight = await GeminiCoachService.shared.buildMetricFloatingInsight(
            metricId: metricId,
            metricTitle: metricTitle,
            currentValueText: currentValueText,
            normalRangeText: normalRangeText,
            recoveryPct: recoveryPct,
            strainPct: strainPct,
            hrvMs: hrvMs,
            restingHrBpm: restingHrBpm,
            sleepDurationText: sleepDurationText,
            energyPct: energyPct,
            stressScore: stressScore,
            profile: profile,
            hasData: hasData,
            seed: seed
        )
        if engine.usesAppleIntelligence && hasData && AppleIntelligenceCoachService.isAvailableNow {
            if let appleText = await AppleIntelligenceCoachService.shared.buildMetricInsight(
                metricName: metricTitle,
                latestValueText: currentValueText,
                baselineText: normalRangeText,
                trendNote: insight.shortExpandedMessage
            ) {
                insight = MetricFloatingAiInsight(
                    shortPillText: insight.shortPillText,
                    expandedHeadline: "LECTURA EN VIVO · APPLE INT.",
                    shortExpandedMessage: appleText,
                    expandedMessage: appleText,
                    structureIndex: insight.structureIndex,
                    variationSeed: insight.variationSeed
                )
            }
        }
        return insight
    }

    // MARK: - Trailing Calendar Days Helper (Sparse, Zero-Fabrication!)

    func trailingCalendarSummaries(days: Int, endingAt endDate: Date? = nil) -> [(iso: String, summary: RealBiometricDaySummary?)] {
        if endDate == nil {
            ensureDerivedCacheFresh(observing: .biometrics)
            let cacheKey = "\(selectedDateIso)_\(days)"
            if let cached = cachedTrailingSummaries[cacheKey] {
                return cached
            }
            let cal = Calendar.current
            let anchor = cal.startOfDay(for: selectedDate)
            let result: [(iso: String, summary: RealBiometricDaySummary?)] = (0..<days).reversed().compactMap { back in
                guard let d = cal.date(byAdding: .day, value: -back, to: anchor) else { return nil }
                let iso = isoFormatter.string(from: d)
                return (iso, activeHistory[iso])
            }
            cachedTrailingSummaries[cacheKey] = result
            return result
        }
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: endDate!)
        return (0..<days).reversed().compactMap { back in
            guard let d = cal.date(byAdding: .day, value: -back, to: anchor) else { return nil }
            let iso = isoFormatter.string(from: d)
            return (iso, activeHistory[iso])
        }
    }

    func buildTrendItem(
        id: String,
        title: String,
        currentValue: Double?,
        valueFormatter: (Double) -> String,
        unitText: String,
        series: [Double?],
        bandLow: Double,
        bandHigh: Double,
        lineColorHex: UInt64,
        detailNote: String,
        polarity: TrendPolarity = .higherIsBetter
    ) -> EffortTrendItem {
        let realVals = series.compactMap { $0 }
        guard let cur = currentValue else {
            return EffortTrendItem(
                id: id,
                title: title,
                valueText: "No hay datos",
                unitText: "",
                statusText: "No hay tendencias disponibles",
                statusTone: .noData,
                points: series,
                bandLow: bandLow,
                bandHigh: bandHigh,
                lineColorHex: lineColorHex,
                detailNote: detailNote,
                hasData: false
            )
        }
        let tone: TrendStatusTone
        let status: String
        if realVals.count < 2 {
            tone = .normal
            status = "Dato registrado"
        } else if cur < bandLow {
            switch polarity {
            case .lowerIsBetter:
                tone = .optimalLow
                status = "Óptimo"
            case .higherIsBetter:
                tone = .warningLow
                status = "Debajo de lo normal"
            case .inBandOptimal:
                tone = .warningLow
                status = "Debajo de lo habitual"
            }
        } else if cur > bandHigh {
            switch polarity {
            case .higherIsBetter:
                tone = .optimalHigh
                status = "Óptimo"
            case .lowerIsBetter:
                tone = .warningHigh
                status = "Por encima de lo normal"
            case .inBandOptimal:
                tone = .warningHigh
                status = "Por encima de lo habitual"
            }
        } else {
            tone = .normal
            status = "Rango normal"
        }
        return EffortTrendItem(
            id: id,
            title: title,
            valueText: valueFormatter(cur),
            unitText: unitText,
            statusText: status,
            statusTone: tone,
            points: series,
            bandLow: bandLow,
            bandHigh: bandHigh,
            lineColorHex: lineColorHex,
            detailNote: detailNote,
            hasData: true
        )
    }

    var effortTrends: [EffortTrendItem] {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness, .nutrition])
        if let hit = cachedEffortTrends { return hit }
        let window = trailingCalendarSummaries(days: 14)
        let bmr = Double(WhoopPhysiologyEngine.computeBmrKcalPerDay(profile: userProfile))
        let workoutMinToday: Double? = workoutsToday.isEmpty ? nil : Double(workoutsToday.reduce(0) { $0 + $1.durationMin })
        let hasEnergyToday = currentDaySummary?.activeKcal != nil || currentDaySummary?.basalKcal != nil || !workoutsToday.isEmpty
        let totalEnergyToday: Double? = hasEnergyToday ? Double(burnedCalories(for: selectedDateIso)) : nil
        let perfDeltaToday: Double? = (currentDaySummary?.strainPct != nil && validRecoveryPct(for: currentDaySummary) != nil)
            ? Double(strainPercent) - (optimalEffortRange.lowerBound * 100.0 + optimalEffortRange.upperBound * 100.0) / 2.0
            : nil

        let items: [EffortTrendItem] = [
            buildTrendItem(
                id: "t_strain", title: "Puntuación del Esfuerzo",
                currentValue: currentDaySummary?.strainPct.map { Double($0) },
                valueFormatter: { "\(Int($0.rounded()))" }, unitText: "%",
                series: window.map { $0.summary?.strainPct.map { Double($0) } },
                bandLow: 25, bandHigh: 84, lineColorHex: 0xF5B942,
                detailNote: "Evolución de tu esfuerzo cardiovascular y muscular diario.",
                polarity: .inBandOptimal
            ),
            buildTrendItem(
                id: "t_dur", title: "Duración del ejercicio",
                currentValue: workoutMinToday,
                valueFormatter: { "\(Int($0.rounded()))" }, unitText: "min",
                series: window.map { item in
                    guard let ws = item.summary?.workouts, !ws.isEmpty else { return nil }
                    return Double(ws.reduce(0) { $0 + $1.durationMin })
                },
                bandLow: 25, bandHigh: 90, lineColorHex: 0xEC7D42,
                detailNote: "Minutos activos acumulados en tus sesiones.",
                polarity: .higherIsBetter
            ),
            buildTrendItem(
                id: "t_day_hr", title: "FC diurna",
                currentValue: liveHrBpm.map { Double($0) },
                valueFormatter: { "\(Int($0.rounded()))" }, unitText: "ppm",
                series: window.map { $0.summary?.liveHrBpm.map { Double($0) } },
                bandLow: 55, bandHigh: 78, lineColorHex: 0xEC7D42,
                detailNote: "Frecuencia cardíaca media durante tus horas de vigilia.",
                polarity: .lowerIsBetter
            ),
            buildTrendItem(
                id: "t_kcal", title: "Energía total",
                currentValue: totalEnergyToday,
                valueFormatter: { "\(Int($0.rounded()))" }, unitText: "kcal",
                series: window.map { item in
                    guard let s = item.summary, (s.activeKcal != nil || s.basalKcal != nil || !s.workouts.isEmpty) else { return nil }
                    return Double(burnedCalories(for: item.iso))
                },
                bandLow: bmr + 300, bandHigh: bmr + 1100, lineColorHex: 0xEC7D42,
                detailNote: "Suma de metabolismo basal y energía activa registrada.",
                polarity: .inBandOptimal
            ),
            buildTrendItem(
                id: "t_steps", title: "Número de pasos",
                currentValue: stepsCount.map { Double($0) },
                valueFormatter: { "\(Int($0.rounded()))" }, unitText: "",
                series: window.map { $0.summary?.stepsCount.map { Double($0) } },
                bandLow: 7000, bandHigh: 13000, lineColorHex: 0xEC7D42,
                detailNote: "Pasos reales acumulados diariamente.",
                polarity: .higherIsBetter
            ),
            buildTrendItem(
                id: "t_perf", title: "Rendimiento del Esfuerzo",
                currentValue: perfDeltaToday,
                valueFormatter: { String(format: "%+.0f", $0) }, unitText: "%",
                series: window.map { item in
                    guard let st = item.summary?.strainPct, validRecoveryPct(for: item.summary) != nil else { return nil }
                    let r = personalizedEffortTarget(for: item.iso, includeCardioLoad: false).range
                    return Double(st) - (r.lowerBound + r.upperBound) * 50.0
                },
                bandLow: -12, bandHigh: 14, lineColorHex: 0x7FA8F8,
                detailNote: "Desviación frente a tu zona óptima según recuperación.",
                polarity: .inBandOptimal
            )
        ]
        cachedEffortTrends = items
        return items
    }

    /// Returns Bevel-style 60-day personal normal range for a Health Monitor vital (falling back to clinical
    /// age/sex/height/weight norms when fewer than 5 real readings exist in the trailing 60-day window).
    func personalVitalNormalBand(for kind: HealthMetricKind, endingAtDateIso dateIso: String? = nil) -> (low: Double, high: Double, isPersonal: Bool) {
        ensureDerivedCacheFresh(observing: [.biometrics])
        if dateIso == nil, let hit = cachedVitalBands[kind] {
            return hit
        }
        let activeMethod = hrvCalculationMethod
        let endDate = dateIso.flatMap { isoFormatter.date(from: $0) }
        let window = trailingCalendarSummaries(days: activeMethod.baselineWindowDays, endingAt: endDate)
        let extractor: (RealBiometricDaySummary) -> Double? = { [weak self] d in
            switch kind {
            case .respiratoryRate: return d.respRateRpm
            case .restingHeartRate: return d.restingHrBpm
            case .hrv: return d.hrvMs
            case .oxygenSaturation: return d.spo2Percent
            case .wristTemperature: return self?.resolvedWristTempDeltaC(for: d) ?? d.wristTempDeltaC
            case .sleepDuration:
                return d.hasRecordedSleep ? d.asleepMinutes.map { Double($0) / 60.0 } : nil
            }
        }
        // Prefer strictly prior days when >= 7 prior days exist so today's anomaly doesn't mask itself
        let priorOnly = window.dropLast().compactMap { $0.summary.flatMap(extractor) }
        let pool = priorOnly.count >= 7 ? priorOnly : window.compactMap { $0.summary.flatMap(extractor) }
        let band = WhoopPhysiologyEngine.computePersonalVitalNormalBand(
            kind: kind,
            trailingValues: pool,
            profile: userProfile,
            method: activeMethod
        )
        if dateIso == nil { cachedVitalBands[kind] = band }
        return band
    }

    var recoveryTrends: [EffortTrendItem] {
        ensureDerivedCacheFresh(observing: .biometrics)
        if let hit = cachedRecoveryTrends { return hit }
        let window = trailingCalendarSummaries(days: 14)
        let hrvBand = personalVitalNormalBand(for: .hrv)
        let rhrBand = personalVitalNormalBand(for: .restingHeartRate)
        let respBand = personalVitalNormalBand(for: .respiratoryRate)
        let spo2Band = personalVitalNormalBand(for: .oxygenSaturation)
        let tempBand = personalVitalNormalBand(for: .wristTemperature)
        let items: [EffortTrendItem] = [
            buildTrendItem(
                id: "r_rec", title: "Puntuación de Recuperación",
                currentValue: validRecoveryPct(for: currentDaySummary).map { Double($0) },
                valueFormatter: { "\(Int($0.rounded()))" }, unitText: "%",
                series: window.map { validRecoveryPct(for: $0.summary).map { Double($0) } },
                bandLow: 55, bandHigh: 92, lineColorHex: 0x3BD671,
                detailNote: "Capacidad de tu sistema nervioso autónomo para asimilar carga (requiere sueño registrado)."
            ),
            buildTrendItem(
                id: "r_hrv", title: "VFC en reposo",
                currentValue: currentDaySummary?.hrvMs,
                valueFormatter: { String(format: "%.1f", locale: AppFormatters.esLocale, $0) }, unitText: "ms",
                series: window.map { $0.summary?.hrvMs },
                bandLow: hrvBand.low, bandHigh: hrvBand.high, lineColorHex: 0x3BD671,
                detailNote: "Variabilidad de la frecuencia cardíaca consolidada durante el sueño."
            ),
            buildTrendItem(
                id: "r_rhr", title: "FC en reposo",
                currentValue: currentDaySummary?.restingHrBpm,
                valueFormatter: { String(format: "%.1f", locale: AppFormatters.esLocale, $0) }, unitText: "ppm",
                series: window.map { $0.summary?.restingHrBpm },
                bandLow: rhrBand.low, bandHigh: rhrBand.high, lineColorHex: 0x3BD671,
                detailNote: "Frecuencia cardíaca media sostenida durante el descanso nocturno.",
                polarity: .lowerIsBetter
            ),
            buildTrendItem(
                id: "r_resp", title: "Frecuencia respiratoria",
                currentValue: currentDaySummary?.respRateRpm,
                valueFormatter: { String(format: "%.1f", locale: AppFormatters.esLocale, $0) }, unitText: "rpm",
                series: window.map { $0.summary?.respRateRpm },
                bandLow: respBand.low, bandHigh: respBand.high, lineColorHex: 0x3BD671,
                detailNote: "Respiraciones por minuto registradas durante el sueño.",
                polarity: .lowerIsBetter
            ),
            buildTrendItem(
                id: "r_spo2", title: "Saturación de oxígeno",
                currentValue: currentDaySummary?.spo2Percent,
                valueFormatter: { String(format: "%.1f", locale: AppFormatters.esLocale, $0) }, unitText: "%",
                series: window.map { $0.summary?.spo2Percent },
                bandLow: spo2Band.low, bandHigh: spo2Band.high, lineColorHex: 0x3BD671,
                detailNote: "Porcentaje de saturación capilar periférica de oxígeno.",
                polarity: .higherIsBetter
            ),
            buildTrendItem(
                id: "r_temp", title: "Temperatura de la muñeca",
                currentValue: resolvedWristTempDeltaCToday,
                valueFormatter: { ImprovingStore.formatTempDelta($0, includeUnit: false) },
                unitText: "°C",
                series: window.map { item in resolvedWristTempDeltaC(for: item.summary) },
                bandLow: tempBand.low, bandHigh: tempBand.high, lineColorHex: 0x3BD671,
                detailNote: "Desviación térmica nocturna frente a tu línea base (unificada entre Apple Watch y WHOOP). Valores cercanos o por debajo de 0,0 °C son normales/óptimos; subidas sostenidas alertan de estrés o fiebre.",
                polarity: .lowerIsBetter
            )
        ]
        cachedRecoveryTrends = items
        return items
    }

    var sleepTrends: [EffortTrendItem] {
        ensureDerivedCacheFresh(observing: .biometrics)
        if let hit = cachedSleepTrends { return hit }
        let window = trailingCalendarSummaries(days: 14)
        let norms = personalizedNorms
        let hmFmt: (Double) -> String = { mins in
            let m = Int(mins.rounded())
            return "\(m / 60) h \(m % 60) min"
        }
        let curSleepDay = (currentDaySummary?.hasRecordedSleep == true) ? currentDaySummary : nil
        let items: [EffortTrendItem] = [
            buildTrendItem(
                id: "s_score", title: "Puntuación del Sueño",
                currentValue: validSleepPct(for: curSleepDay).map { Double($0) },
                valueFormatter: { "\(Int($0.rounded()))" }, unitText: "%",
                series: window.map { validSleepPct(for: $0.summary).map { Double($0) } },
                bandLow: 75, bandHigh: 96, lineColorHex: 0xA78BFA,
                detailNote: "Puntuación combinada de duración, eficiencia y fases reparadoras."
            ),
            buildTrendItem(
                id: "s_dur", title: "Duración del sueño",
                currentValue: curSleepDay?.asleepMinutes.map { Double($0) },
                valueFormatter: hmFmt, unitText: "",
                series: window.map { ($0.summary?.hasRecordedSleep == true) ? $0.summary?.asleepMinutes.map { Double($0) } : nil },
                bandLow: norms.sleepLowHours * 60.0, bandHigh: norms.sleepHighHours * 60.0, lineColorHex: 0x93A8F8,
                detailNote: "Horas netas de sueño excluyendo despertares nocturnos."
            ),
            buildTrendItem(
                id: "s_rem", title: "Sueño REM",
                currentValue: curSleepDay?.remMinutes.flatMap { $0 > 0 ? Double($0) : nil },
                valueFormatter: hmFmt, unitText: "",
                series: window.map { ($0.summary?.hasRecordedSleep == true) ? $0.summary?.remMinutes.flatMap { $0 > 0 ? Double($0) : nil } : nil },
                bandLow: 70, bandHigh: 130, lineColorHex: 0x93A8F8,
                detailNote: "Tiempo en fase de movimiento ocular rápido (REM)."
            ),
            buildTrendItem(
                id: "s_deep", title: "Sueño profundo",
                currentValue: curSleepDay?.deepMinutes.flatMap { $0 > 0 ? Double($0) : nil },
                valueFormatter: hmFmt, unitText: "",
                series: window.map { ($0.summary?.hasRecordedSleep == true) ? $0.summary?.deepMinutes.flatMap { $0 > 0 ? Double($0) : nil } : nil },
                bandLow: 55, bandHigh: 115, lineColorHex: 0x93A8F8,
                detailNote: "Sueño de ondas lentas restaurador."
            ),
            buildTrendItem(
                id: "s_dip", title: "Disminución de la FC",
                currentValue: curSleepDay?.sleepSession?.hrDipPct,
                valueFormatter: { String(format: "%.0f", $0) }, unitText: "%",
                series: window.map { ($0.summary?.hasRecordedSleep == true) ? $0.summary?.sleepSession?.hrDipPct : nil },
                bandLow: 10, bandHigh: 20, lineColorHex: 0x93A8F8,
                detailNote: "Descenso de la frecuencia cardíaca nocturna respecto al día."
            ),
            buildTrendItem(
                id: "s_eff", title: "Eficiencia del sueño",
                currentValue: curSleepDay?.sleepSession?.efficiencyPct.map { Double($0) },
                valueFormatter: { "\(Int($0.rounded()))" }, unitText: "%",
                series: window.map { ($0.summary?.hasRecordedSleep == true) ? $0.summary?.sleepSession?.efficiencyPct.map { Double($0) } : nil },
                bandLow: 85, bandHigh: 98, lineColorHex: 0x3BD671,
                detailNote: "Porcentaje del tiempo en cama que pasaste dormido."
            ),
            buildTrendItem(
                id: "s_cons", title: "Consistencia horaria",
                currentValue: sleepConsistencyPct.map { Double($0) },
                valueFormatter: { "\(Int($0.rounded()))" }, unitText: "%",
                series: window.map { item in
                    guard let dt = isoFormatter.date(from: item.iso), item.summary?.hasRecordedSleep == true else { return nil }
                    return sleepConsistencyPercent(on: dt).map { Double($0) }
                },
                bandLow: 75, bandHigh: 100, lineColorHex: 0x60A5FA,
                detailNote: "Regularidad de tu hora de acostarte y despertarte en los últimos días."
            ),
            buildTrendItem(
                id: "s_lat", title: "Tiempo que tardas en dormirte",
                currentValue: curSleepDay?.sleepSession?.latencyMinutes.map { Double($0) },
                valueFormatter: { "\(Int($0.rounded())) min" }, unitText: "",
                series: window.map { ($0.summary?.hasRecordedSleep == true) ? $0.summary?.sleepSession?.latencyMinutes.map { Double($0) } : nil },
                bandLow: 5, bandHigh: 25, lineColorHex: 0x93A8F8,
                detailNote: "Latencia desde que te acuestas hasta conciliar el sueño.",
                polarity: .lowerIsBetter
            )
        ]
        cachedSleepTrends = items
        return items
    }

    var stressTrends: [EffortTrendItem] {
        ensureDerivedCacheFresh(observing: .biometrics)
        if let hit = cachedStressTrends { return hit }
        let window = trailingCalendarSummaries(days: 14)
        let sleepStressToday: Double? = {
            guard let sw = sleepWindowMinutes else { return nil }
            let vals = stressSamplesToday.filter { sw.contains($0.minuteOfDay) }.map(\.value)
            guard !vals.isEmpty else { return nil }
            return vals.reduce(0, +) / Double(vals.count)
        }()
        let items: [EffortTrendItem] = [
            buildTrendItem(
                id: "st_score", title: "Puntuación del Estrés",
                currentValue: stressAvg.map { Double($0) },
                valueFormatter: { "\(Int($0.rounded()))" }, unitText: "",
                series: window.map { $0.summary?.stressScore.map { Double($0) } },
                bandLow: 15, bandHigh: 45, lineColorHex: 0x56D5C6,
                detailNote: "Nivel medio diario de estrés fisiológico.",
                polarity: .lowerIsBetter
            ),
            buildTrendItem(
                id: "st_sleep", title: "Estrés del sueño",
                currentValue: sleepStressToday,
                valueFormatter: { "\(Int($0.rounded()))" }, unitText: "",
                series: window.map { item in
                    guard let s = item.summary, !s.stressSamples5m.isEmpty else { return nil }
                    let night: [Double]
                    if let sess = s.sleepSession, let stEp = sess.startEpochSec, let enEp = sess.endEpochSec, enEp > stEp {
                        let byEpoch = s.stressSamples5m.filter { pt in
                            guard let ep = pt.epochSec else { return false }
                            return ep >= stEp && ep <= enEp
                        }.map(\.value)
                        if !byEpoch.isEmpty {
                            night = byEpoch
                        } else {
                            let cal = Calendar.current
                            let sc = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(stEp)))
                            let ec = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(enEp)))
                            let sMin = (sc.hour ?? 0) * 60 + (sc.minute ?? 0)
                            let eMin = (ec.hour ?? 0) * 60 + (ec.minute ?? 0)
                            let clampedS = sMin > eMin ? 0 : sMin
                            night = s.stressSamples5m.filter { $0.minuteOfDay >= clampedS && $0.minuteOfDay <= max(eMin, clampedS + 30) }.map(\.value)
                        }
                    } else {
                        night = s.stressSamples5m.filter { $0.minuteOfDay < 480 }.map(\.value)
                    }
                    guard !night.isEmpty else { return nil }
                    return night.reduce(0, +) / Double(night.count)
                },
                bandLow: 2, bandHigh: 18, lineColorHex: 0x56D5C6,
                detailNote: "Activación simpática durante tus horas de sueño.",
                polarity: .lowerIsBetter
            )
        ]
        cachedStressTrends = items
        return items
    }

    func trendExtractor(for trendId: String) -> (RealBiometricDaySummary) -> Double? {
        let bmr = Double(WhoopPhysiologyEngine.computeBmrKcalPerDay(profile: userProfile))
        switch trendId {
        case "t_strain":
            return { $0.strainPct.map { Double($0) } }
        case "t_dur":
            return { d in d.workouts.isEmpty ? nil : Double(d.workouts.reduce(0) { $0 + $1.durationMin }) }
        case "t_day_hr":
            return { $0.liveHrBpm.map { Double($0) } }
        case "t_kcal":
            return { [weak self] d in
                guard d.activeKcal != nil || d.basalKcal != nil || !d.workouts.isEmpty else { return nil }
                if let self {
                    return Double(self.burnedCalories(for: d.dateIso))
                }
                return Double((d.basalKcal ?? Int(bmr)) + (d.activeKcal ?? 0))
            }
        case "t_steps":
            return { $0.stepsCount.map { Double($0) } }
        case "t_perf":
            return { [weak self] d in
                guard let st = d.strainPct, let rec = self?.validRecoveryPct(for: d) else { return nil }
                let r = self?.personalizedEffortTarget(for: d.dateIso, includeCardioLoad: false).range ?? WhoopPhysiologyEngine.optimalTargetRange(for: rec)
                return Double(st) - (r.lowerBound + r.upperBound) * 50.0
            }
        case "r_rec":
            return { [weak self] d in
                guard let self else { return d.hasRecordedSleep ? d.recoveryPct.map { Double($0) } : nil }
                return self.validRecoveryPct(for: d).map { Double($0) }
            }
        case "r_hrv":
            return { $0.hrvMs }
        case "r_rhr":
            return { $0.restingHrBpm }
        case "r_resp":
            return { $0.respRateRpm }
        case "r_spo2":
            return { $0.spo2Percent }
        case "r_temp":
            return { [weak self] d in self?.resolvedWristTempDeltaC(for: d) ?? d.wristTempDeltaC }
        case "s_score":
            return { [weak self] d in
                guard let self else { return d.hasRecordedSleep ? d.sleepPct.map { Double($0) } : nil }
                return self.validSleepPct(for: d).map { Double($0) }
            }
        case "s_dur":
            return { $0.hasRecordedSleep ? $0.asleepMinutes.map { Double($0) } : nil }
        case "s_rem":
            return { $0.hasRecordedSleep ? $0.remMinutes.flatMap { $0 > 0 ? Double($0) : nil } : nil }
        case "s_deep":
            return { $0.hasRecordedSleep ? $0.deepMinutes.flatMap { $0 > 0 ? Double($0) : nil } : nil }
        case "s_dip":
            return { $0.hasRecordedSleep ? $0.sleepSession?.hrDipPct : nil }
        case "s_eff":
            return { $0.hasRecordedSleep ? $0.sleepSession?.efficiencyPct.map { Double($0) } : nil }
        case "s_cons":
            return { [weak self] d in
                guard let self, d.hasRecordedSleep, let dt = self.isoFormatter.date(from: d.dateIso) else { return nil }
                return self.sleepConsistencyPercent(on: dt).map { Double($0) }
            }
        case "s_lat":
            return { $0.hasRecordedSleep ? $0.sleepSession?.latencyMinutes.map { Double($0) } : nil }
        case "st_score":
            return { $0.stressScore.map { Double($0) } }
        case "st_sleep":
            return { d in
                guard !d.stressSamples5m.isEmpty else { return nil }
                let night: [Double]
                if let sess = d.sleepSession, let stEp = sess.startEpochSec, let enEp = sess.endEpochSec, enEp > stEp {
                    let byEpoch = d.stressSamples5m.filter { pt in
                        guard let ep = pt.epochSec else { return false }
                        return ep >= stEp && ep <= enEp
                    }.map(\.value)
                    if !byEpoch.isEmpty {
                        night = byEpoch
                    } else {
                        let cal = Calendar.current
                        let sc = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(stEp)))
                        let ec = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(enEp)))
                        let sMin = (sc.hour ?? 0) * 60 + (sc.minute ?? 0)
                        let eMin = (ec.hour ?? 0) * 60 + (ec.minute ?? 0)
                        let clampedS = sMin > eMin ? 0 : sMin
                        night = d.stressSamples5m.filter { $0.minuteOfDay >= clampedS && $0.minuteOfDay <= max(eMin, clampedS + 30) }.map(\.value)
                    }
                } else {
                    night = d.stressSamples5m.filter { $0.minuteOfDay < 480 }.map(\.value)
                }
                guard !night.isEmpty else { return nil }
                return night.reduce(0, +) / Double(night.count)
            }
        default:
            return { $0.recoveryPct.map { Double($0) } }
        }
    }

    // MARK: - Paginated Time-Window Metric Series (7 d | 30 d | 3 M | 6 M | 1 A with < / > arrows!)

    func metricWindowSeries(
        for kind: HealthMetricKind,
        spanDays: Int,
        windowPageOffset: Int
    ) -> MetricWindowSeries {
        ensureDerivedCacheFresh(observing: .biometrics)
        let cacheKey = "\(kind.rawValue)#\(spanDays)#\(windowPageOffset)"
        if let hit = cachedMetricWindowSeries[cacheKey] {
            return hit
        }

        let cal = Calendar.current
        let anchorToday = cal.startOfDay(for: selectedDate)
        let endDate = cal.date(byAdding: .day, value: -(windowPageOffset * spanDays), to: anchorToday) ?? anchorToday
        let startDate = cal.date(byAdding: .day, value: -(spanDays - 1), to: endDate) ?? endDate

        let outFmt = spanDays >= 180 ? AppFormatters.shortMonthYYEs : AppFormatters.dMMM
        let rangeFmt = spanDays >= 180 ? AppFormatters.dMMMyyyy : AppFormatters.dMMM

        let extractForKind: (RealBiometricDaySummary?) -> Double? = { [weak self] summary in
            switch kind {
            case .respiratoryRate: return summary?.respRateRpm
            case .restingHeartRate: return summary?.restingHrBpm
            case .hrv: return summary?.hrvMs
            case .oxygenSaturation: return summary?.spo2Percent
            case .wristTemperature: return self?.resolvedWristTempDeltaC(for: summary)
            case .sleepDuration: return (summary?.hasRecordedSleep == true) ? summary?.asleepMinutes.map { Double($0) / 60.0 } : nil
            }
        }

        let priorLookback = 28
        var priorVals: [Double?] = []
        priorVals.reserveCapacity(priorLookback)
        for back in stride(from: priorLookback, through: 1, by: -1) {
            if let pd = cal.date(byAdding: .day, value: -back, to: startDate) {
                let pIso = isoFormatter.string(from: pd)
                priorVals.append(extractForKind(activeHistory[pIso]))
            }
        }

        var labels: [String] = []
        var values: [Double?] = []
        var realPts: [Double] = []
        labels.reserveCapacity(spanDays)
        values.reserveCapacity(spanDays)

        for i in 0..<spanDays {
            guard let d = cal.date(byAdding: .day, value: i, to: startDate) else { continue }
            let iso = isoFormatter.string(from: d)
            let lbl = outFmt.string(from: d).replacingOccurrences(of: ".", with: "")
            labels.append(lbl)
            let v = extractForKind(activeHistory[iso])
            values.append(v)
            if let v { realPts.append(v) }
        }

        let rangeLabel = "\(rangeFmt.string(from: startDate).replacingOccurrences(of: ".", with: "")) – \(rangeFmt.string(from: endDate).replacingOccurrences(of: ".", with: ""))"
        let earliestIso = latestBiometricsIndex.earliestDateIso ?? "2020-01-01"
        let earliestDt = isoFormatter.date(from: earliestIso) ?? earliestAvailableDate
        let canBack = startDate > earliestDt

        let series = MetricWindowSeries(
            dates: labels,
            values: values,
            realPoints: realPts,
            windowRangeLabel: rangeLabel,
            canStepForward: windowPageOffset > 0,
            canStepBackward: canBack,
            priorValues: priorVals
        )
        if cachedMetricWindowSeries.count >= 36 {
            cachedMetricWindowSeries.removeAll(keepingCapacity: true)
        }
        cachedMetricWindowSeries[cacheKey] = series
        return series
    }

    func customWindowSeries(
        spanDays: Int,
        windowPageOffset: Int,
        extractor: (RealBiometricDaySummary) -> Double?
    ) -> MetricWindowSeries {
        let cal = Calendar.current
        let anchorToday = cal.startOfDay(for: selectedDate)
        let endDate = cal.date(byAdding: .day, value: -(windowPageOffset * spanDays), to: anchorToday) ?? anchorToday
        let startDate = cal.date(byAdding: .day, value: -(spanDays - 1), to: endDate) ?? endDate

        let outFmt = spanDays >= 180 ? AppFormatters.shortMonthYYEs : AppFormatters.dMMM
        let rangeFmt = spanDays >= 180 ? AppFormatters.dMMMyyyy : AppFormatters.dMMM

        let priorLookback = 28
        var priorVals: [Double?] = []
        priorVals.reserveCapacity(priorLookback)
        for back in stride(from: priorLookback, through: 1, by: -1) {
            if let pd = cal.date(byAdding: .day, value: -back, to: startDate) {
                let pIso = isoFormatter.string(from: pd)
                priorVals.append(activeHistory[pIso].flatMap(extractor))
            }
        }

        var labels: [String] = []
        var values: [Double?] = []
        var realPts: [Double] = []
        labels.reserveCapacity(spanDays)
        values.reserveCapacity(spanDays)
        for i in 0..<spanDays {
            guard let d = cal.date(byAdding: .day, value: i, to: startDate) else { continue }
            let iso = isoFormatter.string(from: d)
            labels.append(outFmt.string(from: d).replacingOccurrences(of: ".", with: ""))
            let v = activeHistory[iso].flatMap(extractor)
            values.append(v)
            if let v { realPts.append(v) }
        }
        let rangeLabel = "\(rangeFmt.string(from: startDate).replacingOccurrences(of: ".", with: "")) – \(rangeFmt.string(from: endDate).replacingOccurrences(of: ".", with: ""))"
        let earliestIso = latestBiometricsIndex.earliestDateIso ?? "2020-01-01"
        let earliestDt = isoFormatter.date(from: earliestIso) ?? earliestAvailableDate
        return MetricWindowSeries(
            dates: labels,
            values: values,
            realPoints: realPts,
            windowRangeLabel: rangeLabel,
            canStepForward: windowPageOffset > 0,
            canStepBackward: startDate > earliestDt,
            priorValues: priorVals
        )
    }

}
