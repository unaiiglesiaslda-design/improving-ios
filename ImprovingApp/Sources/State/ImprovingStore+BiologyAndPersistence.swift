import Foundation
import Combine
import SwiftUI
import UIKit
import AppleWatchReader
import WhoopBLE
import WhoopProtocol

extension ImprovingStore {
    // MARK: - Home Layout Customization (N2)

    func toggleHomeSection(_ kind: HomeSectionKind) {
        if homeLayout.hiddenSections.contains(kind) {
            homeLayout.hiddenSections.removeAll { $0 == kind }
        } else {
            // Keep at least 1 section visible
            let visibleCount = HomeSectionKind.allCases.filter { !homeLayout.hiddenSections.contains($0) }.count
            if visibleCount > 1 {
                homeLayout.hiddenSections.append(kind)
            }
        }
        persistState()
    }

    func moveHomeSection(_ kind: HomeSectionKind, direction: Int) {
        var order = homeLayout.normalizedOrder
        guard let idx = order.firstIndex(of: kind) else { return }
        let target = idx + direction
        guard order.indices.contains(target) else { return }
        order.swapAt(idx, target)
        homeLayout.sectionOrder = order
        persistState()
    }

    func toggleHealthMonitorMetric(_ kind: HealthMetricKind) {
        if homeLayout.hiddenHealthMetrics.contains(kind) {
            homeLayout.hiddenHealthMetrics.removeAll { $0 == kind }
        } else {
            let visibleCount = HealthMetricKind.allCases.filter { !homeLayout.hiddenHealthMetrics.contains($0) }.count
            if visibleCount > 1 {
                homeLayout.hiddenHealthMetrics.append(kind)
            }
        }
        persistState()
    }

    func resetHomeLayout() {
        homeLayout = HomeLayoutPreferences()
        persistState()
    }

    func toggleHomeCompactMode() {
        homeLayout.isCompactMode.toggle()
        persistState()
    }

    // MARK: - Manual Scale & Blood Pressure Logging + Lab Reports / Biomarkers (P2 & N6)

    func logManualScaleReading(
        date: Date = Date(),
        weightKg: Double?,
        bodyFatPct: Double?,
        leanMassKg: Double?,
        systolicBp: Int?,
        diastolicBp: Int?
    ) {
        let iso = isoFormatter.string(from: date)
        let todayIso = isoFormatter.string(from: Date())
        let newestWeightIso = activeHistory.filter { $0.value.bodyWeightKg != nil }.keys.max()
        let newestFatIso = activeHistory.filter { $0.value.bodyFatPct != nil }.keys.max()
        let canUpdateProfileWeight = iso >= todayIso || newestWeightIso == nil || iso >= newestWeightIso!
        let canUpdateProfileFat = iso >= todayIso || newestFatIso == nil || iso >= newestFatIso!

        var d = activeHistory[iso] ?? RealBiometricDaySummary(dateIso: iso)
        var raw = watchRawByDate[iso] ?? WatchRawDaySnapshot(dateIso: iso)
        if let w = weightKg, w > 20, w < 300 {
            let rW = AppleHealthExportImporter.round1(w)
            d.bodyWeightKg = rW
            raw.bodyWeightKg = rW
            if canUpdateProfileWeight {
                userProfile.weightKg = rW
            }
        }
        if let f = bodyFatPct, f >= 2, f <= 70 {
            let rF = AppleHealthExportImporter.round1(f)
            d.bodyFatPct = rF
            raw.bodyFatPct = rF
            if canUpdateProfileFat {
                userProfile.bodyFatPct = rF
            }
        }
        if let l = leanMassKg, l > 15, l < 220 {
            let rL = AppleHealthExportImporter.round1(l)
            d.leanMassKg = rL
            raw.leanMassKg = rL
        } else if let w = d.bodyWeightKg, let f = d.bodyFatPct {
            let rL = AppleHealthExportImporter.round1(w * (1.0 - f / 100.0))
            d.leanMassKg = rL
            raw.leanMassKg = rL
        }
        if let sys = systolicBp, let dia = diastolicBp, sys >= 70, sys <= 240, dia >= 40, dia <= 150 {
            d.systolicBp = sys
            d.diastolicBp = dia
            raw.systolicBp = sys
            raw.diastolicBp = dia
        }

        watchRawByDate[iso] = raw
        realHistory[iso] = d
        dataRevision += 1
        persistState()
    }

    func bodyMetricSeries(for kind: BodyCompositionMetricKind, spanDays: Int, windowPageOffset: Int) -> MetricWindowSeries {
        customWindowSeries(spanDays: spanDays, windowPageOffset: windowPageOffset) { day in
            switch kind {
            case .weight: return day.bodyWeightKg
            case .bodyFat: return day.bodyFatPct
            case .leanMass: return day.leanMassKg
            case .bloodPressure: return day.systolicBp.map { Double($0) }
            }
        }
    }

    func bodyMetricHistoryEntries(for kind: BodyCompositionMetricKind, limit: Int = 40) -> [(dateIso: String, primary: String, secondary: String?)] {
        let sorted = activeHistory.keys.sorted(by: >)
        var out: [(String, String, String?)] = []
        for iso in sorted {
            guard let d = activeHistory[iso] else { continue }
            switch kind {
            case .weight:
                if let v = d.bodyWeightKg {
                    out.append((iso, String(format: "%.1f kg", locale: AppFormatters.esLocale, v), d.bodyFatPct.map { String(format: "Grasa %.1f%%", locale: AppFormatters.esLocale, $0) }))
                }
            case .bodyFat:
                if let v = d.bodyFatPct {
                    out.append((iso, String(format: "%.1f %%", locale: AppFormatters.esLocale, v), d.bodyWeightKg.map { String(format: "Peso %.1f kg", locale: AppFormatters.esLocale, $0) }))
                }
            case .leanMass:
                if let v = d.leanMassKg {
                    out.append((iso, String(format: "%.1f kg", locale: AppFormatters.esLocale, v), d.bodyWeightKg.map { String(format: "Peso %.1f kg", locale: AppFormatters.esLocale, $0) }))
                }
            case .bloodPressure:
                if let sys = d.systolicBp, let dia = d.diastolicBp {
                    let tone = (sys < 125 && dia < 82) ? "Óptima" : ((sys < 135 && dia < 88) ? "Normal" : "Elevada")
                    out.append((iso, "\(sys)/\(dia) mmHg", tone))
                }
            }
            if out.count >= limit { break }
        }
        return out
    }

    /// Unified 30-day Biological Age snapshot (Wearables + Body Composition + Blood Test Biomarkers).
    func biologicalAgeSnapshot() -> (
        eval: BiologicalAgeEvaluation,
        hasData: Bool,
        meanRhr: Double?,
        meanHrv: Double?,
        meanSleep: Double?,
        meanSteps: Int?,
        vo2Val: Double?
    ) {
        ensureDerivedCacheFresh(observing: [.biometrics, .biology])
        if let hit = cachedBioAge {
            return hit
        }
        let recent30 = trailingCalendarSummaries(days: 30)
        let rhrVals = recent30.compactMap { $0.summary?.restingHrBpm }
        let hrvVals = recent30.compactMap { $0.summary?.hrvMs }
        let sleepVals = recent30.compactMap { $0.summary?.asleepMinutes.map { Double($0) / 60.0 } }
        let stepsVals = recent30.compactMap { $0.summary?.stepsCount }
        let vo2Val = latestVo2Max
        let biomarkers = latestBiomarkersByName

        let meanRhr = rhrVals.isEmpty ? nil : (rhrVals.reduce(0, +) / Double(rhrVals.count))
        let meanHrv = hrvVals.isEmpty ? nil : (hrvVals.reduce(0, +) / Double(hrvVals.count))
        let meanSleep = sleepVals.isEmpty ? nil : (sleepVals.reduce(0, +) / Double(sleepVals.count))
        let meanSteps = stepsVals.isEmpty ? nil : (stepsVals.reduce(0, +) / stepsVals.count)

        let hasData = meanRhr != nil || meanHrv != nil || meanSleep != nil || meanSteps != nil || vo2Val != nil || !biomarkers.isEmpty
        let zoneProg = longevityZoneProgress
        let hasZoneData = (zoneProg.weeklyZone1To3Minutes + zoneProg.weeklyZone4To5Minutes) > 0
        let hasStrengthData = zoneProg.weeklyStrengthMinutes > 0
        let bioHrvMethod = inferDominantBioAgeHrvMethod(in: recent30.compactMap(\.summary))
        let latestLabAgeDays: Int? = {
            guard let latestIso = labReports.sorted(by: { $0.dateIso > $1.dateIso }).first?.dateIso,
                  let reportDate = AppFormatters.parseIsoDay(latestIso) else { return nil }
            let days = Calendar.current.dateComponents([.day], from: reportDate, to: Date()).day ?? 0
            return max(days, 0)
        }()
        let eval = WhoopPhysiologyEngine.computeBiologicalAge(
            profile: userProfile,
            meanRhr: meanRhr,
            meanHrv: meanHrv,
            meanSleepHours: meanSleep,
            meanSteps: meanSteps,
            vo2Max: vo2Val,
            latestWeightKg: latestBodyWeightKg,
            latestBodyFatPct: latestBodyFatPct,
            labBiomarkers: biomarkers,
            sleepConsistencyPct: sleepConsistencyPct,
            weeklyZone1To3Min: hasZoneData ? zoneProg.weeklyZone1To3Minutes : nil,
            weeklyZone4To5Min: hasZoneData ? zoneProg.weeklyZone4To5Minutes : nil,
            weeklyStrengthMin: hasStrengthData ? zoneProg.weeklyStrengthMinutes : nil,
            hrvMethod: bioHrvMethod,
            labReportAgeDays: latestLabAgeDays
        )
        let res = (eval, hasData, meanRhr, meanHrv, meanSleep, meanSteps, vo2Val)
        cachedBioAge = res
        return res
    }

    var longevityZoneProgress: LongevityZoneProgressSnapshot {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness, .biology])
        if let hit = cachedLongevityZoneProgress { return hit }
        let recent7 = trailingCalendarSummaries(days: 7)
        var z13 = 0
        var z45 = 0
        var strengthSessions = 0
        var strengthMin = 0
        for item in recent7 {
            guard let d = item.summary else { continue }
            let zm = d.hrZoneMinutes
            z13 += (zm.count > 0 ? zm[0] : 0) + (zm.count > 1 ? zm[1] : 0) + (zm.count > 2 ? zm[2] : 0)
            z45 += (zm.count > 3 ? zm[3] : 0) + (zm.count > 4 ? zm[4] : 0)
            let sWorkouts = d.workouts.filter { $0.categoryLabel == "Fuerza" || ($0.totalSets ?? 0) > 0 }
            strengthSessions += sWorkouts.count
            strengthMin += d.strengthMinutes > 0 ? d.strengthMinutes : sWorkouts.reduce(0) { $0 + $1.durationMin }
        }
        let p1 = min(Double(z13) / 150.0, 1.0)
        let p2 = min(Double(z45) / 25.0, 1.0)
        let p3 = min(Double(strengthSessions) / 3.0, 1.0)
        let overall = Int(((p1 * 0.45 + p2 * 0.25 + p3 * 0.30) * 100.0).rounded())
        let snap = LongevityZoneProgressSnapshot(
            weeklyZone1To3Minutes: z13,
            targetZone1To3Minutes: 150,
            weeklyZone4To5Minutes: z45,
            targetZone4To5Minutes: 25,
            weeklyStrengthSessions: strengthSessions,
            targetStrengthSessions: 3,
            weeklyStrengthMinutes: strengthMin,
            overallCompliancePct: overall
        )
        cachedLongevityZoneProgress = snap
        return snap
    }

    var circadianAndLatencySnapshot: CircadianAndLatencySnapshot {
        ensureDerivedCacheFresh(observing: .biometrics)
        if let hit = cachedCircadianAndLatency { return hit }
        let recent14 = trailingCalendarSummaries(days: 14).compactMap { $0.summary?.sleepSession }
        let snap = WhoopPhysiologyEngine.computeCircadianAndLatency(
            currentDay: currentDaySummary,
            recentSessions: recent14
        )
        cachedCircadianAndLatency = snap
        return snap
    }

    /// WHOOP Healthspan-style Pace of Aging (0.3x ... 2.5x) comparing recent 30d vs prior 30d (days 31...60).
    func paceOfAgingSnapshot() -> PaceOfAgingSnapshot? {
        ensureDerivedCacheFresh(observing: [.biometrics, .biology])
        if let cached = cachedPaceOfAging {
            return cached
        }
        let cur = biologicalAgeSnapshot()
        guard cur.hasData else {
            cachedPaceOfAging = .some(nil)
            return nil
        }
        let last60 = trailingCalendarSummaries(days: 60)
        let prior30 = Array(last60.prefix(30))
        let pRhr = prior30.compactMap { $0.summary?.restingHrBpm }
        let pHrv = prior30.compactMap { $0.summary?.hrvMs }
        let pSleep = prior30.compactMap { $0.summary?.asleepMinutes.map { Double($0) / 60.0 } }
        let pSteps = prior30.compactMap { $0.summary?.stepsCount }
        let hasPrior = (pRhr.count + pHrv.count + pSleep.count + pSteps.count) >= 6

        let priorSummaries = prior30.compactMap(\.summary)
        let priorBioHrvMethod = inferDominantBioAgeHrvMethod(in: priorSummaries)
        let parseTimeMin: (String) -> Int? = { txt in
            let parts = txt.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
            return h * 60 + m
        }
        let priorSleepPairs: [(Int, Int)] = priorSummaries.compactMap { s in
            guard let sess = s.sleepSession,
                  let st = sess.startTimeLabel.flatMap(parseTimeMin),
                  let en = sess.endTimeLabel.flatMap(parseTimeMin) else { return nil }
            return (st, en)
        }
        let priorSleepConsistency = WhoopPhysiologyEngine.computeSleepConsistencyPercent(
            sessions: priorSleepPairs,
            method: priorBioHrvMethod
        )
        // Average weekly zones & strength across all active weeks of prior30 (instead of a single trailing week!)
        var priorZ13Total = 0
        var priorZ45Total = 0
        var priorStrengthTotal = 0
        var priorDaysWithData = 0
        for item in prior30 {
            guard let d = item.summary else { continue }
            priorDaysWithData += 1
            let zm = d.hrZoneMinutes
            priorZ13Total += (zm.count > 0 ? zm[0] : 0) + (zm.count > 1 ? zm[1] : 0) + (zm.count > 2 ? zm[2] : 0)
            priorZ45Total += (zm.count > 3 ? zm[3] : 0) + (zm.count > 4 ? zm[4] : 0)
            let sWorkouts = d.workouts.filter { $0.categoryLabel == "Fuerza" || ($0.totalSets ?? 0) > 0 }
            priorStrengthTotal += d.strengthMinutes > 0 ? d.strengthMinutes : sWorkouts.reduce(0) { $0 + $1.durationMin }
        }
        let priorWeeksScale = max(Double(priorDaysWithData) / 7.0, 1.0)
        let priorZ13 = Int((Double(priorZ13Total) / priorWeeksScale).rounded())
        let priorZ45 = Int((Double(priorZ45Total) / priorWeeksScale).rounded())
        let priorStrength = Int((Double(priorStrengthTotal) / priorWeeksScale).rounded())
        let hasPriorZones = (priorZ13 + priorZ45) > 0
        let hasPriorStrength = priorStrength > 0

        let priorVo2 = priorSummaries.compactMap(\.vo2MaxMlKgMin).last ?? cur.vo2Val
        let priorWeight = priorSummaries.compactMap(\.bodyWeightKg).last ?? latestBodyWeightKg
        let priorBodyFat = priorSummaries.compactMap(\.bodyFatPct).last ?? latestBodyFatPct

        // Compare wearable-only physiological trajectories across aligned 30d vs prior-30d windows so static
        // bloodwork (which doesn't change week-to-week) never distorts the 30-day Pace of Aging delta!
        let curRecent30 = Array(last60.suffix(30)).compactMap(\.summary)
        let curBioHrvMethod = inferDominantBioAgeHrvMethod(in: curRecent30)
        let zoneProg = longevityZoneProgress
        let hasCurZones = (zoneProg.weeklyZone1To3Minutes + zoneProg.weeklyZone4To5Minutes) > 0
        let hasCurStrength = zoneProg.weeklyStrengthMinutes > 0

        let curWearableEval = WhoopPhysiologyEngine.computeBiologicalAge(
            profile: userProfile,
            meanRhr: cur.meanRhr,
            meanHrv: cur.meanHrv,
            meanSleepHours: cur.meanSleep,
            meanSteps: cur.meanSteps,
            vo2Max: cur.vo2Val,
            latestWeightKg: latestBodyWeightKg,
            latestBodyFatPct: latestBodyFatPct,
            labBiomarkers: [],
            sleepConsistencyPct: sleepConsistencyPct,
            weeklyZone1To3Min: hasCurZones ? zoneProg.weeklyZone1To3Minutes : nil,
            weeklyZone4To5Min: hasCurZones ? zoneProg.weeklyZone4To5Minutes : nil,
            weeklyStrengthMin: hasCurStrength ? zoneProg.weeklyStrengthMinutes : nil,
            hrvMethod: curBioHrvMethod,
            labReportAgeDays: nil
        )
        let priorEval: BiologicalAgeEvaluation? = hasPrior
            ? WhoopPhysiologyEngine.computeBiologicalAge(
                profile: userProfile,
                meanRhr: pRhr.isEmpty ? nil : pRhr.reduce(0, +) / Double(pRhr.count),
                meanHrv: pHrv.isEmpty ? nil : pHrv.reduce(0, +) / Double(pHrv.count),
                meanSleepHours: pSleep.isEmpty ? nil : pSleep.reduce(0, +) / Double(pSleep.count),
                meanSteps: pSteps.isEmpty ? nil : pSteps.reduce(0, +) / pSteps.count,
                vo2Max: priorVo2,
                latestWeightKg: priorWeight,
                latestBodyFatPct: priorBodyFat,
                labBiomarkers: [],
                sleepConsistencyPct: priorSleepConsistency,
                weeklyZone1To3Min: hasPriorZones ? priorZ13 : nil,
                weeklyZone4To5Min: hasPriorZones ? priorZ45 : nil,
                weeklyStrengthMin: hasPriorStrength ? priorStrength : nil,
                hrvMethod: priorBioHrvMethod,
                labReportAgeDays: nil
            )
            : nil

        let result = WhoopPhysiologyEngine.computePaceOfAging(currentEval: curWearableEval, priorEval: priorEval)
        cachedPaceOfAging = .some(result)
        return result
    }

    private func inferDominantBioAgeHrvMethod(in summaries: [RealBiometricDaySummary]) -> HRVCalculationMethod {
        let hrvLabels = summaries.compactMap { s -> String? in
            guard s.hrvMs != nil else { return nil }
            return s.hrvMethodLabel
        }
        guard !hrvLabels.isEmpty else { return hrvCalculationMethod }
        let sdnnCount = hrvLabels.filter { HRVCalculationMethod.inferFromLabel($0, fallback: hrvCalculationMethod) == .appleHealth }.count
        if sdnnCount * 2 > hrvLabels.count {
            return .appleHealth
        }
        return hrvCalculationMethod
    }

    var latestBiomarkersByName: [LabBiomarkerItem] {
        ensureDerivedCacheFresh(observing: .biology)
        if let hit = cachedLatestBiomarkers { return hit }
        let sortedReports = labReports.sorted { $0.dateIso > $1.dateIso }
        var seen = Set<String>()
        var result: [LabBiomarkerItem] = []
        for rep in sortedReports {
            for b in rep.biomarkers {
                let key = b.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
                if seen.insert(key).inserted {
                    result.append(b)
                }
            }
        }
        cachedLatestBiomarkers = result
        return result
    }

    func saveLabReport(_ report: LabReportRecord) {
        if let idx = labReports.firstIndex(where: { $0.id == report.id }) {
            labReports[idx] = report
        } else {
            labReports.insert(report, at: 0)
        }
        labReports.sort { $0.dateIso > $1.dateIso }
        dataRevision += 1
        persistState()
    }

    func deleteLabReport(id: String) {
        labReports.removeAll { $0.id == id }
        dataRevision += 1
        persistState()
    }

    func addManualBiomarker(_ item: LabBiomarkerItem, dateIso: String? = nil) {
        let iso = dateIso ?? isoFormatter.string(from: Date())
        if let idx = labReports.firstIndex(where: { $0.dateIso == iso && $0.title == "Biomarcadores manuales" }) {
            labReports[idx].biomarkers.insert(item, at: 0)
        } else {
            let rep = LabReportRecord(
                id: UUID().uuidString,
                dateIso: iso,
                title: "Biomarcadores manuales",
                sourceLabel: "Registro manual",
                summary: "Registro manual de biomarcadores clínicos.",
                biomarkers: [item]
            )
            labReports.insert(rep, at: 0)
        }
        labReports.sort { $0.dateIso > $1.dateIso }
        dataRevision += 1
        persistState()
    }

    // MARK: - Weekly Review Computation & AI Analysis (N5)

    func computeWeeklyReview(anchorDate: Date? = nil) -> WeeklyReviewReport {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness, .nutrition, .journal])
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: anchorDate ?? selectedDate)
        let anchorIso = isoFormatter.string(from: anchor)
        if let hit = cachedWeeklyReviews[anchorIso] {
            return hit
        }
        let curDates: [Date] = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: anchor) }
        let prevDates: [Date] = (7..<14).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: anchor) }

        let curIsos = curDates.map { isoFormatter.string(from: $0) }
        let prevIsos = prevDates.map { isoFormatter.string(from: $0) }
        let curDays = curIsos.compactMap { activeHistory[$0] }
        let prevDays = prevIsos.compactMap { activeHistory[$0] }

        func avgInt(_ vals: [Int]) -> Int? {
            guard !vals.isEmpty else { return nil }
            return Int((Double(vals.reduce(0, +)) / Double(vals.count)).rounded())
        }
        func avgDbl(_ vals: [Double]) -> Double? {
            guard !vals.isEmpty else { return nil }
            return vals.reduce(0, +) / Double(vals.count)
        }

        let avgRec = avgInt(curDays.compactMap { validRecoveryPct(for: $0) })
        let prevRec = avgInt(prevDays.compactMap { validRecoveryPct(for: $0) })
        let avgHrv = avgDbl(curDays.compactMap(\.hrvMs))
        let prevHrv = avgDbl(prevDays.compactMap(\.hrvMs))
        let avgRhr = avgDbl(curDays.compactMap(\.restingHrBpm))
        let prevRhr = avgDbl(prevDays.compactMap(\.restingHrBpm))
        let avgSleepMin = avgInt(curDays.filter(\.hasRecordedSleep).compactMap(\.asleepMinutes))
        let prevSleepMin = avgInt(prevDays.filter(\.hasRecordedSleep).compactMap(\.asleepMinutes))
        let avgSleepPct = avgInt(curDays.compactMap { validSleepPct(for: $0) })
        let sleepDebt = curDays.last?.sleepDebtMinutes ?? curDays.compactMap(\.sleepDebtMinutes).last ?? 0
        let avgStrain = avgInt(curDays.compactMap(\.strainPct))
        let prevStrain = avgInt(prevDays.compactMap(\.strainPct))

        let curWorkouts = curDays.flatMap(\.workouts)
        let prevWorkouts = prevDays.flatMap(\.workouts)
        let totalWkMin = curWorkouts.reduce(0) { $0 + $1.durationMin }

        let cardioAnalysis = trainingLoadAnalysis(tab: .cardio, spanDays: 14, windowPageOffset: 0)

        let curNutScores = curIsos.compactMap { nutritionScore(for: $0) }
        let prevNutScores = prevIsos.compactMap { nutritionScore(for: $0) }
        let avgNut = avgInt(curNutScores)
        let prevNut = avgInt(prevNutScores)

        let curNetVals = curIsos.compactMap { iso -> Int? in
            let meals = mealsByDate[iso] ?? []
            guard !meals.isEmpty else { return nil }
            return netEnergyKcal(for: iso).net
        }
        let avgNet = avgInt(curNetVals)
        let avgSteps = avgInt(curDays.compactMap(\.stepsCount).filter { $0 > 0 })

        // Top checked habits during this 7-day window
        var habitCounts: [String: Int] = [:]
        for iso in curIsos {
            for (hid, st) in (journalCheckinsByDate[iso] ?? [:]) where st == .yes {
                habitCounts[hid, default: 0] += 1
            }
        }
        let catalogMap = Dictionary(allCatalogAndCustomEntries.map { ($0.id, ($0.emoji, $0.title)) }, uniquingKeysWith: { first, _ in first })
        let topHabits: [(emoji: String, title: String, count: Int)] = habitCounts
            .sorted { $0.value > $1.value }
            .prefix(4)
            .compactMap { k, v in
                guard let meta = catalogMap[k] else { return nil }
                return (meta.0, meta.1, v)
            }

        let startLbl = curDates.first.map { AppFormatters.dMMM.string(from: $0).replacingOccurrences(of: ".", with: "") } ?? ""
        let endLbl = curDates.last.map { AppFormatters.dMMM.string(from: $0).replacingOccurrences(of: ".", with: "") } ?? ""
        let weekKey = "\(curIsos.first ?? "")_\(curIsos.last ?? "")_r\(_dataRevMirror)_\(coachPersonalityTone.rawValue)_\(coachDetailLevel.rawValue)"

        let report = WeeklyReviewReport(
            weekKey: weekKey,
            dateRangeLabel: "\(startLbl) – \(endLbl)",
            daysWithData: curDays.count,
            avgRecovery: avgRec,
            recoveryDelta: (avgRec != nil && prevRec != nil) ? (avgRec! - prevRec!) : nil,
            avgHrv: avgHrv,
            hrvDelta: (avgHrv != nil && prevHrv != nil) ? (avgHrv! - prevHrv!) : nil,
            avgRhr: avgRhr,
            rhrDelta: (avgRhr != nil && prevRhr != nil) ? (avgRhr! - prevRhr!) : nil,
            avgSleepMinutes: avgSleepMin,
            sleepMinutesDelta: (avgSleepMin != nil && prevSleepMin != nil) ? (avgSleepMin! - prevSleepMin!) : nil,
            avgSleepPct: avgSleepPct,
            sleepDebtMinutes: sleepDebt,
            avgStrainPct: avgStrain,
            strainDelta: (avgStrain != nil && prevStrain != nil) ? (avgStrain! - prevStrain!) : nil,
            workoutsCount: curWorkouts.count,
            totalWorkoutMinutes: totalWkMin,
            workoutsDelta: curWorkouts.count - prevWorkouts.count,
            cardioLoadCurrent: cardioAnalysis.currentLoad,
            cardioLoadState: cardioAnalysis.currentState,
            avgNutritionScore: avgNut,
            nutritionScoreDelta: (avgNut != nil && prevNut != nil) ? (avgNut! - prevNut!) : nil,
            avgNetEnergyKcal: avgNet,
            avgSteps: avgSteps,
            topHabits: topHabits
        )
        cachedWeeklyReviews[anchorIso] = report
        return report
    }

    func generateWeeklyReviewAI(report: WeeklyReviewReport, force: Bool = false) {
        guard isAIEnabled else { return }
        if !force, weeklyAiInsightsCache[report.weekKey] != nil { return }
        guard !isGeneratingWeeklyReviewAI else { return }
        isGeneratingWeeklyReviewAI = true
        let engine = coachAIEngine
        let key = geminiApiKey
        let model = selectedGeminiModel
        let allowCloud = effectiveCloudAIAllowed
        let allowKeyless = engine.allowsCloudGemini && allowKeylessAIFallback
        let uName = redactPIIFromAI ? "Usuario" : userProfile.displayFirstName
        let tone = coachPersonalityTone
        let detail = coachDetailLevel
        pruneExpiredCoachMemoriesIfNeeded()
        let memories = redactPIIFromAI ? [] : CoachConsciousnessEngine.formatCompactDigestForPrompt(
            memories: coachMemories,
            episodes: coachEpisodes,
            section: .hoy,
            maxMemories: 8
        )
        let gMode = globalGoalMode

        Task { [weak self] in
            var appleInsight: WeeklyAiReviewInsight? = nil
            if engine.usesAppleIntelligence && AppleIntelligenceCoachService.isAvailableNow {
                appleInsight = await AppleIntelligenceCoachService.shared.generateWeeklyReview(
                    report: report,
                    userName: uName,
                    tone: tone,
                    detailLevel: detail,
                    memoryNotes: memories,
                    goalMode: gMode
                )
            }
            let insight: WeeklyAiReviewInsight
            if let apple = appleInsight {
                insight = apple
            } else {
                insight = await GeminiCoachService.shared.generateWeeklyReviewInsight(
                    report: report,
                    userName: uName,
                    apiKey: engine.allowsCloudGemini ? key : "",
                    selectedModel: model,
                    allowCloudAI: allowCloud,
                    allowKeylessFallback: allowKeyless,
                    tone: tone,
                    detailLevel: detail,
                    memoryNotes: memories,
                    goalMode: gMode
                )
            }
            await MainActor.run {
                guard let self else { return }
                self.isGeneratingWeeklyReviewAI = false
                guard self.isAIEnabled else { return }
                self.weeklyAiInsightsCache[report.weekKey] = insight
                self.persistState()
            }
        }
    }

    // MARK: - WidgetKit Shared Snapshot Bridge (N7)

    func publishWidgetSnapshot(triggerReload: Bool = true, forceReload: Bool = false) {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let todayIso = isoFormatter.string(from: todayStart)
        let goals = effectiveNutritionGoals

        // Strict preview-mode & midnight isolation:
        // - NEVER push fabricated `simulatedHistory` numbers onto Home/Lock Screen widgets.
        // - NEVER fall back to yesterday's Sleep % or Recovery % at 00:00–05:00 AM before today has real sleep!
        let hasReal = hasImportedOrPairedRealData || !realHistory.isEmpty
        let targetDay: RealBiometricDaySummary? = hasReal ? realHistory[todayIso] : nil
        let targetIso = todayIso
        let dateLbl = hasReal ? "Hoy" : "Sin sincronizar"

        let nutTotals = nutritionDayTotals(for: todayIso)
        let sleepDur: String = {
            if let d = targetDay, d.hasRecordedSleep, let m = d.asleepMinutes, m > 0 {
                return "\(m / 60)h \(String(format: "%02d", m % 60))m"
            }
            return "--"
        }()
        let widgetSleepPct: Int? = validSleepPct(for: targetDay)

        let optRange = personalizedEffortTarget(for: targetIso).range
        let optLo = Int((optRange.lowerBound * 100.0).rounded())
        let optHi = Int((optRange.upperBound * 100.0).rounded())
        let widgetHrvSrc = (targetDay?.morningLock?.hrvSourceDeviceLabel ?? targetDay?.hrvSourceDeviceLabel)?.replacingOccurrences(of: " BLE", with: "")
        let widgetLockFinal = targetDay?.morningLock?.isFinal

        let snap = ImprovingWidgetSnapshot(
            dateIso: targetIso,
            dateLabel: dateLbl,
            strainPct: targetDay?.strainPct ?? 0,
            recoveryPct: validRecoveryPct(for: targetDay),
            sleepPct: widgetSleepPct,
            energyPct: targetDay?.energyBankPercent,
            stressScore: targetDay?.stressSamples5m.last.map { Int($0.value.rounded()) } ?? targetDay?.stressScore,
            hrvMs: targetDay?.hrvMs,
            restingHrBpm: targetDay?.restingHrBpm,
            sleepDurationText: sleepDur,
            nutritionScore: nutTotals.score,
            caloriesToday: nutTotals.kcal,
            caloriesGoal: goals.kcal,
            proteinG: Int(nutTotals.proteinG.rounded()),
            carbsG: Int(nutTotals.carbsG.rounded()),
            fatG: Int(nutTotals.fatG.rounded()),
            stepsCount: targetDay?.stepsCount,
            optimalStrainLowPct: optLo,
            optimalStrainHighPct: optHi,
            hrvSourceShortLabel: widgetHrvSrc,
            isMorningLockFinal: widgetLockFinal,
            updatedAt: Date()
        )
        let fp = "\(snap.dateIso)|\(snap.dateLabel)|\(snap.strainPct ?? -1)|\(snap.recoveryPct ?? -1)|\(snap.sleepPct ?? -1)|\(snap.energyPct ?? -1)|\(snap.stressScore ?? -1)|\(snap.hrvMs.map { Int(($0 * 10).rounded()) } ?? -1)|\(snap.restingHrBpm.map { Int(($0 * 10).rounded()) } ?? -1)|\(snap.sleepDurationText)|\(snap.nutritionScore ?? -1)|\(snap.caloriesToday)|\(snap.caloriesGoal)|\(snap.proteinG)|\(snap.carbsG)|\(snap.fatG)|\(snap.stepsCount ?? -1)|\(snap.optimalStrainLowPct ?? -1)|\(snap.optimalStrainHighPct ?? -1)|\(snap.hrvSourceShortLabel ?? "")|\(snap.isMorningLockFinal ?? false)"
        if !forceReload && fp == lastPublishedWidgetFingerprint {
            return
        }
        lastPublishedWidgetFingerprint = fp

        if customPersistenceURL != nil {
            WidgetSnapshotStore.save(snap, triggerReload: triggerReload, forceReload: forceReload)
            return
        }

        pendingWidgetPublishWorkItem?.cancel()
        if forceReload {
            pendingWidgetPublishWorkItem = nil
            persistenceQueue.async {
                WidgetSnapshotStore.save(snap, triggerReload: triggerReload, forceReload: true)
            }
            #if os(iOS)
            pushWatchSnapshotNow(force: true)
            #endif
            return
        }

        let work = DispatchWorkItem { [weak self] in
            WidgetSnapshotStore.save(snap, triggerReload: triggerReload, forceReload: false)
            #if os(iOS)
            guard let weakTarget = self else { return }
            Task { @MainActor [weak weakTarget] in
                weakTarget?.pushWatchSnapshotNow(force: false)
            }
            #endif
        }
        pendingWidgetPublishWorkItem = work
        persistenceQueue.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    func buildWatchSnapshot() -> ImprovingWatchSnapshot {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let todayIso = isoFormatter.string(from: todayStart)
        let goals = effectiveNutritionGoals

        let hasReal = hasImportedOrPairedRealData || !realHistory.isEmpty
        let targetDay: RealBiometricDaySummary? = hasReal ? realHistory[todayIso] : nil
        let dateLbl = hasReal ? "Hoy" : "Sin sincronizar"

        let nutTotals = nutritionDayTotals(for: todayIso)
        let sleepDur: String = {
            if let d = targetDay, d.hasRecordedSleep, let m = d.asleepMinutes, m > 0 {
                return "\(m / 60)h \(String(format: "%02d", m % 60))m"
            }
            return "--"
        }()

        let needMin = tonightSleepNeedBreakdown.totalMin
        let needText = "\(needMin / 60)h \(String(format: "%02d", needMin % 60))m"

        let optRange = personalizedEffortTarget(for: todayIso).range
        let optLo = Int((optRange.lowerBound * 100.0).rounded())
        let optHi = Int((optRange.upperBound * 100.0).rounded())

        let plan = computedSleepPlan
        let bedMin = plan.bedtimeHour * 60 + plan.bedtimeMinute
        let cutoffMin = (((bedMin - 510) % 1440) + 1440) % 1440
        let cutoffText = String(format: "%02d:%02d", cutoffMin / 60, cutoffMin % 60)

        let waterGoal = max(Int((effectiveHydrationGoalMl / 250.0).rounded()), 6)
        let waterToday = hydrationGlassesByDate[todayIso] ?? 0
        let checkedToday: [String] = (journalCheckinsByDate[todayIso] ?? [:])
            .filter { $0.value == .yes }
            .map(\.key)
            .sorted()

        let sortedRoutines = workoutRoutines.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            return a.name < b.name
        }
        let watchRoutines: [WatchRoutineSummary] = sortedRoutines.prefix(6).map { rt in
            WatchRoutineSummary(
                id: rt.id,
                name: rt.name,
                category: rt.category,
                iconName: rt.iconName,
                exercises: rt.exercises.prefix(12).map { ex in
                    WatchRoutineExerciseSummary(
                        id: ex.id,
                        name: ex.name,
                        targetSets: max(ex.targetSets, 1),
                        targetReps: max(ex.targetReps, 1),
                        defaultWeightKg: max(ex.defaultWeightKg, 0.0),
                        primaryMuscleRawValues: ex.primaryMuscles.map(\.rawValue)
                    )
                }
            )
        }

        let maxHr = observedMaxHeartRateBpm
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile)
        let rhrZones = targetDay?.restingHrBpm ?? norms.restingHrExpected

        // Spanish formatted dates matching Watch screens ("2 de diciembre", "2 Dic 2026")
        let fullDateStr = AppFormatters.dayDeMonthEs.string(from: todayStart)
        let shortDateStr = AppFormatters.dMMMyyyy.string(from: todayStart).replacingOccurrences(of: ".", with: "").capitalized

        // 1. Activities & HR zones for Effort + Activity Detail (photos 007..020)
        let activitiesList: [WatchActivitySummary] = (targetDay?.workouts ?? []).prefix(8).map { w in
            let hrPts: [WatchSeriesPoint] = {
                let raw = w.hrSamples ?? []
                guard !raw.isEmpty else { return [] }
                let step = max(raw.count / 32, 1)
                var out: [WatchSeriesPoint] = []
                for idx in stride(from: 0, to: raw.count, by: step) {
                    out.append(WatchSeriesPoint(minuteOfDay: raw[idx].minuteOfDay, value: raw[idx].value))
                }
                if let last = raw.last, out.last?.minuteOfDay != last.minuteOfDay {
                    out.append(WatchSeriesPoint(minuteOfDay: last.minuteOfDay, value: last.value))
                }
                return out
            }()
            let coords: [WatchRouteCoord] = {
                let raw = w.routePoints ?? []
                guard raw.count >= 2 else { return [] }
                let step = max(raw.count / 28, 1)
                var out: [WatchRouteCoord] = []
                for idx in stride(from: 0, to: raw.count, by: step) {
                    out.append(WatchRouteCoord(lat: raw[idx].latitude, lon: raw[idx].longitude))
                }
                if let last = raw.last {
                    out.append(WatchRouteCoord(lat: last.latitude, lon: last.longitude))
                }
                return out
            }()
            let splitRows: [WatchWorkoutSplitSummary] = (w.splits ?? []).prefix(18).map { sp in
                let paceSecPerKm = sp.avgSpeedKmh > 0.5 ? Int((3600.0 / sp.avgSpeedKmh).rounded()) : sp.durationSec
                let pMin = paceSecPerKm / 60
                let pSec = paceSecPerKm % 60
                let lbl = String(format: "%.1f", locale: AppFormatters.esLocale, sp.cumulativeKm)
                return WatchWorkoutSplitSummary(
                    index: sp.index,
                    label: lbl,
                    paceText: String(format: "%d:%02d", pMin, pSec),
                    durationSec: max(sp.durationSec, 1)
                )
            }
            let avgSpd: Double? = {
                if let km = w.distanceKm, km > 0.05 {
                    let hrs = Double(max(w.activeDurationSec ?? (w.durationMin * 60), 30)) / 3600.0
                    return hrs > 0 ? ((km / hrs) * 10.0).rounded() / 10.0 : nil
                }
                return nil
            }()
            let dateTimeStr: String = {
                if let ep = w.startEpochSec {
                    let dt = Date(timeIntervalSince1970: TimeInterval(ep))
                    return AppFormatters.dayMonthYearAtTimeEs.string(from: dt)
                }
                return w.timeRange
            }()
            let resolvedZoneSec6: [Int]? = {
                if let sec6 = w.hrZoneSeconds6, sec6.reduce(0, +) > 0 { return sec6 }
                if let min6 = w.hrZoneMinutes6, min6.reduce(0, +) > 0 { return min6.map { $0 * 60 } }
                if let raw = w.hrSamples, raw.count >= 2 {
                    var buckets = [0, 0, 0, 0, 0, 0]
                    let hrr = max(Double(maxHr) - rhrZones, 40.0)
                    let totalSec = Double(max(w.activeDurationSec ?? (w.durationMin * 60), 60))
                    let perSampleSec = max(Int((totalSec / Double(raw.count)).rounded()), 5)
                    for pt in raw {
                        let frac = (pt.value - rhrZones) / hrr
                        let z: Int
                        if frac < 0.50 { z = 0 }
                        else if frac < 0.60 { z = 1 }
                        else if frac < 0.70 { z = 2 }
                        else if frac < 0.80 { z = 3 }
                        else if frac < 0.90 { z = 4 }
                        else { z = 5 }
                        buckets[z] += perSampleSec
                    }
                    return buckets
                }
                return w.hrZoneSeconds6
            }()
            return WatchActivitySummary(
                id: w.id,
                title: w.title,
                timeRange: w.timeRange,
                dateTimeLabel: dateTimeStr,
                categoryLabel: w.categoryLabel,
                durationMin: w.durationMin,
                activeDurationSec: w.activeDurationSec,
                totalDurationSec: w.totalDurationSec,
                strainPct: w.strainPct,
                kcal: w.totalKcal ?? w.kcal,
                distanceKm: w.distanceKm,
                avgSpeedKmh: avgSpd,
                elevationM: w.elevationM,
                avgHrBpm: w.avgHrBpm,
                rpe: w.rpe,
                hrRecovery1MinBpm: w.hrRecovery1MinBpm,
                sourceName: w.sourceName,
                locationName: w.locationName,
                hrZoneSeconds6: resolvedZoneSec6,
                hrCurvePoints: hrPts,
                routeCoords: coords,
                splits: splitRows
            )
        }
        let hrZoneMin6: [Int] = {
            if let d = targetDay {
                let z0 = d.hrZone0Minutes ?? 0
                let z15 = d.hrZoneMinutes
                let pad = (0..<5).map { idx in idx < z15.count ? z15[idx] : 0 }
                let daily = [z0] + pad
                if daily.reduce(0, +) > 0 { return daily }
            }
            var summedSec = [0, 0, 0, 0, 0, 0]
            for act in activitiesList {
                if let sec6 = act.hrZoneSeconds6 {
                    for i in 0..<min(sec6.count, 6) {
                        summedSec[i] += max(sec6[i], 0)
                    }
                }
            }
            return summedSec.map { Int((Double($0) / 60.0).rounded()) }
        }()
        let totalActiveMin = activitiesList.reduce(0) { $0 + $1.durationMin }
        let burnedKcalToday = burnedCalories(for: todayIso)

        // 2. Sleep & Primary Sleep Detail (photos 023..029)
        let sleepDetailObj: WatchSleepDetail? = {
            guard let d = targetDay, d.hasRecordedSleep, let asleepM = d.asleepMinutes, asleepM > 0 else { return nil }
            let sess = d.sleepSession
            let inBedM = d.inBedMinutes ?? max(asleepM + (d.awakeMinutes ?? 0), asleepM)
            let awakeM = d.awakeMinutes ?? (sess?.awakeSeconds.map { $0 / 60 } ?? 0)
            let remM = d.remMinutes ?? (sess?.remSeconds.map { $0 / 60 } ?? 0)
            let deepM = d.deepMinutes ?? (sess?.deepSeconds.map { $0 / 60 } ?? 0)
            let coreM = d.coreMinutes ?? (sess?.coreSeconds.map { $0 / 60 } ?? max(asleepM - remM - deepM, 0))
            let timeRangeStr: String = {
                if let s = sess?.startTimeLabel, let e = sess?.endTimeLabel, !s.isEmpty, !e.isEmpty {
                    return "\(s) - \(e)"
                }
                return sleepDur
            }()
            let rangeLabelStr: String = {
                let prevDt = cal.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart
                let d1 = cal.component(.day, from: prevDt)
                let d2 = cal.component(.day, from: todayStart)
                let mStr = AppFormatters.shortMonthYearEs.string(from: todayStart).replacingOccurrences(of: ".", with: "")
                return "\(d1)–\(d2) \(mStr)"
            }()
            let stageSlices: [WatchSleepStageSlice] = {
                guard let blocks = sess?.stages, !blocks.isEmpty else { return [] }
                let sEp = sess?.startEpochSec ?? blocks.first!.startEpochSec
                let eEp = sess?.endEpochSec ?? blocks.last!.endEpochSec
                let span = Double(max(eEp - sEp, 60))
                return blocks.prefix(80).map { blk in
                    let f0 = min(max(Double(blk.startEpochSec - sEp) / span, 0.0), 1.0)
                    let f1 = min(max(Double(blk.endEpochSec - sEp) / span, f0), 1.0)
                    return WatchSleepStageSlice(stage: blk.stage.rawValue, startFrac: f0, endFrac: f1)
                }
            }()
            func rate(_ pct: Double, exc: Double, good: Double, fair: Double) -> (String, String) {
                if pct >= exc { return ("Excelente", "excellent") }
                if pct >= good { return ("Bueno", "good") }
                if pct >= fair { return ("Aceptable", "fair") }
                return ("Bajo", "low")
            }
            let durPct = Double(asleepM) / Double(max(needMin, 300)) * 100.0
            let durR = rate(durPct, exc: 92, good: 80, fair: 68)
            let dipR: (String, String) = sess?.hrDipPct.map { rate($0, exc: 12.0, good: 8.5, fair: 5.0) } ?? ("Sin datos", "muted")
            let remPct = Double(remM) / Double(max(asleepM, 1)) * 100.0
            let remR = rate(remPct, exc: 20.0, good: 16.0, fair: 12.0)
            let deepPct = Double(deepM) / Double(max(asleepM, 1)) * 100.0
            let deepR = rate(deepPct, exc: 15.0, good: 12.0, fair: 8.0)
            let effPct = Double(sess?.efficiencyPct ?? Int((Double(asleepM) / Double(max(inBedM, 1)) * 100.0).rounded()))
            let effR = rate(effPct, exc: 90.0, good: 84.0, fair: 75.0)
            let contR: (String, String) = {
                if let cp = sess?.continuityPct {
                    return rate(Double(cp), exc: 88.0, good: 76.0, fair: 64.0)
                }
                if d.awakeMinutes != nil || sess?.awakeSeconds != nil {
                    return rate(Double(max(100 - awakeM * 2, 50)), exc: 88.0, good: 76.0, fair: 64.0)
                }
                return ("Sin datos", "muted")
            }()
            let ratings: [WatchSleepRatingRow] = [
                WatchSleepRatingRow(id: "dur", title: "Duración del sueño", valueLabel: durR.0, tone: durR.1),
                WatchSleepRatingRow(id: "dip", title: "Disminución de la FC", valueLabel: dipR.0, tone: dipR.1),
                WatchSleepRatingRow(id: "rem", title: "Sueño MOR", valueLabel: remR.0, tone: remR.1),
                WatchSleepRatingRow(id: "deep", title: "Sueño profundo", valueLabel: deepR.0, tone: deepR.1),
                WatchSleepRatingRow(id: "eff", title: "Eficiencia", valueLabel: effR.0, tone: effR.1),
                WatchSleepRatingRow(id: "cont", title: "Continuidad", valueLabel: contR.0, tone: contR.1)
            ]
            var napItems: [WatchNapItem] = []
            if let spans = d.detectedNapSpans, !spans.isEmpty {
                for (i, sp) in spans.prefix(3).enumerated() {
                    let sDt = Date(timeIntervalSince1970: TimeInterval(sp.startEpochSec))
                    let eDt = Date(timeIntervalSince1970: TimeInterval(sp.endEpochSec))
                    let mins = max(Int(sp.durationSec / 60), 1)
                    napItems.append(WatchNapItem(
                        id: "nap_\(i)",
                        title: "Siesta",
                        timeRange: "\(AppFormatters.hhmmString(from: sDt, calendar: cal)) - \(AppFormatters.hhmmString(from: eDt, calendar: cal))",
                        durationMin: mins
                    ))
                }
            } else {
                let nMin = napMinutes(for: todayIso)
                if nMin > 0 {
                    napItems.append(WatchNapItem(id: "nap_0", title: "Siesta", timeRange: "\(nMin) min", durationMin: nMin))
                }
            }
            return WatchSleepDetail(
                dateRangeLabel: rangeLabelStr,
                timeRangeLabel: timeRangeStr,
                inBedMinutes: inBedM,
                asleepMinutes: asleepM,
                awakeMinutes: awakeM,
                remMinutes: remM,
                coreMinutes: coreM,
                deepMinutes: deepM,
                inBedAboveNormal: inBedM > needMin + 60,
                stages: stageSlices,
                ratings: ratings,
                naps: napItems
            )
        }()

        // 3. Stress & Energy 24h curves + timelines + events (photos 002, 030..037)
        func decimateSeries(_ pts: [TimedBiometricPoint], maxCount: Int = 72) -> [WatchSeriesPoint] {
            guard !pts.isEmpty else { return [] }
            let sorted = pts.sorted { $0.minuteOfDay < $1.minuteOfDay }
            let step = max(sorted.count / maxCount, 1)
            var out: [WatchSeriesPoint] = []
            for idx in stride(from: 0, to: sorted.count, by: step) {
                out.append(WatchSeriesPoint(minuteOfDay: sorted[idx].minuteOfDay, value: AppleHealthExportImporter.round1(sorted[idx].value)))
            }
            if let last = sorted.last, out.last?.minuteOfDay != last.minuteOfDay {
                out.append(WatchSeriesPoint(minuteOfDay: last.minuteOfDay, value: AppleHealthExportImporter.round1(last.value)))
            }
            return out
        }

        let stressPtsRaw: [TimedBiometricPoint] = {
            if let s5 = targetDay?.stressSamples5m, !s5.isEmpty { return s5 }
            if let s24 = targetDay?.stressSeries24h, !s24.isEmpty {
                return s24.enumerated().map { TimedBiometricPoint(minuteOfDay: $0.offset * 60, value: $0.element) }
            }
            return []
        }()
        let stressStepMin = (targetDay?.stressSamples5m.isEmpty == false) ? 5 : 60
        let stressCurve = decimateSeries(stressPtsRaw)
        var sHigh = 0, sMed = 0, sLow = 0
        for pt in stressPtsRaw {
            if pt.value >= 55.0 { sHigh += stressStepMin }
            else if pt.value >= 26.0 { sMed += stressStepMin }
            else { sLow += stressStepMin }
        }

        let energyPtsRaw: [TimedBiometricPoint] = {
            if let e5 = targetDay?.energySamples5m, !e5.isEmpty { return e5 }
            if let e24 = targetDay?.energySeries24h, !e24.isEmpty {
                return e24.enumerated().map { TimedBiometricPoint(minuteOfDay: $0.offset * 60, value: $0.element) }
            }
            return []
        }()
        let sortedEnergyPts = energyPtsRaw.sorted { $0.minuteOfDay < $1.minuteOfDay }
        let energyCurve = decimateSeries(sortedEnergyPts)
        var chargedTotal = 0.0
        var drainedTotal = 0.0
        var rechargeSpans: [WatchSleepStageSlice] = []
        if sortedEnergyPts.count >= 2 {
            var curSpanStart: Int? = nil
            var curSpanEnd: Int = 0
            for i in 1..<sortedEnergyPts.count {
                let dVal = sortedEnergyPts[i].value - sortedEnergyPts[i - 1].value
                if dVal > 0.15 {
                    chargedTotal += dVal
                    if curSpanStart == nil { curSpanStart = sortedEnergyPts[i - 1].minuteOfDay }
                    curSpanEnd = sortedEnergyPts[i].minuteOfDay
                } else {
                    if dVal < -0.15 { drainedTotal += abs(dVal) }
                    if let st = curSpanStart, curSpanEnd > st {
                        rechargeSpans.append(WatchSleepStageSlice(
                            stage: "charge",
                            startFrac: Double(st) / 1440.0,
                            endFrac: Double(curSpanEnd) / 1440.0
                        ))
                        curSpanStart = nil
                    }
                }
            }
            if let st = curSpanStart, curSpanEnd > st {
                rechargeSpans.append(WatchSleepStageSlice(
                    stage: "charge",
                    startFrac: Double(st) / 1440.0,
                    endFrac: Double(curSpanEnd) / 1440.0
                ))
            }
        }
        func energyDeltaInWindow(startMod: Int, endMod: Int) -> Int? {
            let slice = sortedEnergyPts.filter { $0.minuteOfDay >= max(0, startMod - 10) && $0.minuteOfDay <= min(1439, endMod + 10) }
            guard slice.count >= 2, let first = slice.first, let last = slice.last else { return nil }
            let d = Int((last.value - first.value).rounded())
            return d == 0 ? nil : d
        }

        var timelineEvents: [WatchTimelineEventIcon] = []
        var energyRows: [WatchEnergyEventRow] = []
        if let sd = sleepDetailObj {
            let sleepEndMod: Int = {
                if let eEp = targetDay?.sleepSession?.endEpochSec {
                    let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(eEp)))
                    return (c.hour ?? 7) * 60 + (c.minute ?? 30)
                }
                return 450
            }()
            let sleepStartMod = max(0, sleepEndMod - sd.asleepMinutes)
            timelineEvents.append(WatchTimelineEventIcon(
                id: "ev_sleep",
                minuteOfDay: (sleepStartMod + sleepEndMod) / 2,
                endMinuteOfDay: sleepEndMod,
                kind: "sleep",
                symbolName: "moon.stars.fill"
            ))
            let sleepCharge = energyDeltaInWindow(startMod: sleepStartMod, endMod: sleepEndMod).map { max($0, 1) }
                ?? max(Int(chargedTotal.rounded()) - (sd.naps.isEmpty ? 0 : 2), min(sd.asleepMinutes / 14, 55))
            energyRows.append(WatchEnergyEventRow(
                id: "en_sleep",
                title: "Sueño principal",
                timeRange: sd.timeRangeLabel,
                deltaPct: max(sleepCharge, 1),
                showFooter: true
            ))
            for (idx, nap) in sd.naps.enumerated() {
                let napMod: Int = {
                    if let spans = targetDay?.detectedNapSpans, idx < spans.count {
                        let sp = spans[idx]
                        let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(sp.startEpochSec)))
                        return (c.hour ?? 15) * 60 + (c.minute ?? 0)
                    }
                    return 960
                }()
                timelineEvents.append(WatchTimelineEventIcon(
                    id: "ev_nap_\(idx)",
                    minuteOfDay: napMod,
                    endMinuteOfDay: min(napMod + nap.durationMin, 1435),
                    kind: "nap",
                    symbolName: "moon.fill"
                ))
                energyRows.insert(WatchEnergyEventRow(
                    id: "en_nap_\(idx)",
                    title: "Siesta",
                    timeRange: nap.timeRange,
                    deltaPct: max(nap.durationMin / 20, 1),
                    showFooter: true
                ), at: 0)
            }
        }
        for wk in activitiesList {
            let wkMod: Int = {
                if let pt = wk.hrCurvePoints.first { return pt.minuteOfDay }
                let parts = wk.timeRange.prefix(5).split(separator: ":")
                if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) { return h * 60 + m }
                return 720
            }()
            let sym: String = {
                let low = (wk.title + " " + wk.categoryLabel).lowercased()
                if low.contains("bici") || low.contains("cicl") { return "figure.outdoor.cycle" }
                if low.contains("corr") || low.contains("run") { return "figure.run" }
                if low.contains("fuerza") || low.contains("pesas") { return "dumbbell.fill" }
                return "flame.fill"
            }()
            timelineEvents.append(WatchTimelineEventIcon(
                id: "ev_wk_\(wk.id)",
                minuteOfDay: wkMod,
                endMinuteOfDay: min(wkMod + wk.durationMin, 1439),
                kind: "workout",
                symbolName: sym
            ))
            let drainEst: Int = {
                if let realD = energyDeltaInWindow(startMod: wkMod, endMod: wkMod + wk.durationMin), realD < 0 {
                    return abs(realD)
                }
                return max(Int((Double(wk.strainPct) * 0.14).rounded()), 1)
            }()
            energyRows.insert(WatchEnergyEventRow(
                id: "en_wk_\(wk.id)",
                title: wk.title,
                timeRange: wk.timeRange,
                deltaPct: -drainEst,
                showFooter: true
            ), at: 0)
        }

        // 4. Health Monitor 6 Vitals + 14-day sparklines + 3/7/14/30/90d trends (photos 003..004, 038..039)
        let trailing14Days: [RealBiometricDaySummary?] = (0..<14).reversed().map { back in
            guard let dt = cal.date(byAdding: .day, value: -back, to: todayStart) else { return nil }
            return realHistory[isoFormatter.string(from: dt)]
        }
        func makeHealthMetric(
            id: String,
            kind: HealthMetricKind,
            shortTitle: String,
            sfSymbol: String,
            unitText: String,
            lowerIsBetter: Bool,
            higherIsBetter: Bool,
            isSleepDuration: Bool = false,
            isTempDelta: Bool = false,
            extractor: @escaping (RealBiometricDaySummary) -> Double?
        ) -> WatchHealthMetricDetail {
            let band = personalVitalNormalBand(for: kind)
            let curVal = targetDay.flatMap(extractor)
            let eval = WhoopPhysiologyEngine.evaluateVital(
                value: curVal ?? 0,
                bandLow: band.low,
                bandHigh: band.high,
                lowerIsBetter: lowerIsBetter,
                higherIsBetter: higherIsBetter,
                hasData: curVal != nil
            )
            let sevStr: String = {
                switch eval.severity {
                case .optimalExcellent, .normal: return "normal"
                case .borderlineWarning: return "warning"
                case .alertOutOfRange: return "alert"
                case .noData: return "nodata"
                }
            }()
            let valStr: String = {
                guard let v = curVal else { return "—" }
                if isSleepDuration {
                    let mins = Int((v * 60.0).rounded())
                    return "\(mins / 60) h \(mins % 60) min"
                }
                if isTempDelta {
                    return ImprovingStore.formatTempDelta(v, includeUnit: false)
                }
                return String(format: "%.1f", locale: AppFormatters.esLocale, v)
            }()
            let bandStr: String = {
                if isSleepDuration {
                    let loM = Int((band.low * 60.0).rounded())
                    let hiM = Int((band.high * 60.0).rounded())
                    return "\(loM / 60)h\(String(format: "%02d", loM % 60))-\(hiM / 60)h\(String(format: "%02d", hiM % 60))"
                }
                if isTempDelta {
                    return "\(ImprovingStore.formatTempDelta(band.low, includeUnit: false)) a \(ImprovingStore.formatTempDelta(band.high, includeUnit: false))"
                }
                return String(format: "%.1f-%.1f", locale: AppFormatters.esLocale, band.low, band.high)
            }()
            let pts14 = trailing14Days.compactMap { $0.flatMap(extractor) }
            let trendRows = WhoopPhysiologyEngine.computeMultiPeriodTrendRows(
                history: realHistory,
                anchorDate: todayStart,
                extractor: extractor
            ).map { row -> WatchMetricTrendDelta in
                guard let d = row.delta else {
                    return WatchMetricTrendDelta(periodDays: row.periodDays, deltaText: "—", direction: "flat", tone: "neutral")
                }
                let sign = d >= 0 ? "+" : ""
                let txt: String
                if isSleepDuration {
                    let dm = Int((d * 60.0).rounded())
                    txt = "\(dm >= 0 ? "+" : "")\(dm) min"
                } else {
                    txt = String(format: "%@%.1f %@", locale: AppFormatters.esLocale, sign, d, unitText).trimmingCharacters(in: .whitespaces)
                }
                let thresh = isSleepDuration ? 0.25 : (isTempDelta ? 0.25 : 0.65)
                let dir: String = abs(d) < thresh ? "flat" : (d > 0 ? "up" : "down")
                let tone: String
                if dir == "flat" {
                    tone = "neutral"
                } else if (higherIsBetter && d > 0) || (lowerIsBetter && d < 0) {
                    tone = "positive"
                } else {
                    tone = "negative"
                }
                return WatchMetricTrendDelta(periodDays: row.periodDays, deltaText: txt, direction: dir, tone: tone)
            }
            return WatchHealthMetricDetail(
                id: id,
                shortTitle: shortTitle,
                sfSymbol: sfSymbol,
                valueText: valStr,
                unitText: isSleepDuration ? "" : unitText,
                statusLabel: eval.statusLabel,
                severity: sevStr,
                bandLabel: bandStr,
                bandLow: band.low,
                bandHigh: band.high,
                points: pts14,
                trends: trendRows
            )
        }

        let healthMetricsList: [WatchHealthMetricDetail] = [
            makeHealthMetric(id: "resp", kind: .respiratoryRate, shortTitle: "FR", sfSymbol: "lungs.fill", unitText: "rpm", lowerIsBetter: true, higherIsBetter: false) { $0.respRateRpm },
            makeHealthMetric(id: "rhr", kind: .restingHeartRate, shortTitle: "FCR", sfSymbol: "heart.fill", unitText: "ppm", lowerIsBetter: true, higherIsBetter: false) { $0.restingHrBpm },
            makeHealthMetric(id: "hrv", kind: .hrv, shortTitle: "VFC", sfSymbol: "waveform.path.ecg", unitText: "ms", lowerIsBetter: false, higherIsBetter: true) { $0.hrvMs },
            makeHealthMetric(id: "spo2", kind: .oxygenSaturation, shortTitle: "SpO₂", sfSymbol: "drop.fill", unitText: "%", lowerIsBetter: false, higherIsBetter: true) { $0.spo2Percent },
            makeHealthMetric(id: "temp", kind: .wristTemperature, shortTitle: "Temp.", sfSymbol: "thermometer.medium", unitText: "°C", lowerIsBetter: true, higherIsBetter: false, isTempDelta: true) { [weak self] d in
                self?.resolvedWristTempDeltaC(for: d) ?? d.wristTempDeltaC
            },
            makeHealthMetric(id: "sleep", kind: .sleepDuration, shortTitle: "Sueño", sfSymbol: "bed.double.fill", unitText: "", lowerIsBetter: false, higherIsBetter: true, isSleepDuration: true) { d in
                d.hasRecordedSleep ? d.asleepMinutes.map { Double($0) / 60.0 } : nil
            }
        ]
        let rhrBandToday = personalVitalNormalBand(for: .restingHeartRate)
        let rhrElevated: Bool? = targetDay?.restingHrBpm.map { $0 > rhrBandToday.high }
        let hrvBandToday = personalVitalNormalBand(for: .hrv)
        let hrvDirectionToday: String? = targetDay?.hrvMs.map { v in
            if v > hrvBandToday.high { return "up" }
            if v < hrvBandToday.low { return "down" }
            return "flat"
        }

        // 5. Cardio Load (reuse memoized trainingLoadAnalysis when anchored to today!)
        let cardioAnalysis: TrainingLoadAnalysis = (dayOffset == 0)
            ? trainingLoadAnalysis(tab: .cardio, spanDays: 14, windowPageOffset: 0)
            : WhoopPhysiologyEngine.computeTrainingLoadAnalysis(
                tab: .cardio,
                history: realHistory,
                strengthLogs: strengthLogs,
                anchorDate: todayStart,
                spanDays: 14,
                windowPageOffset: 0,
                profile: userProfile
            )
        let cardioDetail = WatchCardioLoadDetail(
            currentLoad: cardioAnalysis.currentLoad,
            stateTitle: cardioAnalysis.currentState.rawValue,
            optimalLow: cardioAnalysis.optimalLow,
            optimalHigh: cardioAnalysis.optimalHigh,
            points: cardioAnalysis.points.map(\.load),
            optLowSeries: cardioAnalysis.points.map(\.optLow),
            optHighSeries: cardioAnalysis.points.map(\.optHigh),
            states: TrainingLoadState.cardioOrder.map { st in
                let pct = cardioAnalysis.breakdown.first(where: { $0.state == st })?.percent ?? 0
                let cKey: String = {
                    switch st {
                    case .calibrating: return "gray"
                    case .detraining: return "orange"
                    case .peaking: return "sky"
                    case .maintaining: return "lavender"
                    case .productive: return "green"
                    case .fatigued: return "pink"
                    case .overtraining: return "magenta"
                    }
                }()
                return WatchCardioLoadStateRow(id: st.rawValue, title: st.rawValue, colorKey: cKey, percent: pct)
            }
        )

        // 6. Full 5-Page Nutrition Detail (photos 006, 042..048)
        let weekly7Kcal: [Int] = (0..<7).reversed().map { back in
            guard let dt = cal.date(byAdding: .day, value: -back, to: todayStart) else { return 0 }
            let iso = isoFormatter.string(from: dt)
            return nutritionDayTotals(for: iso).kcal
        }
        let todayMealsList: [WatchMealSummary] = (mealsByDate[todayIso] ?? []).prefix(12).map { m in
            WatchMealSummary(
                id: m.id,
                title: m.title,
                emoji: m.emoji ?? "🍽️",
                timeLabel: m.timeLabel,
                kcal: m.kcal,
                qualityScore: m.qualityScore
            )
        }
        let qf = dailyFoodQualityFactors(for: todayIso)
        let foodFactorsList: [WatchFoodFactorRow] = [
            WatchFoodFactorRow(id: "veg", emoji: "🥬", title: "Verdura", score: Int(qf.vegetables.rounded()), progress: min(max(qf.vegetables / 12.0, 0), 1), isNegative: false),
            WatchFoodFactorRow(id: "grains", emoji: "🌾", title: "Cereales integrales", score: Int(qf.wholeGrains.rounded()), progress: min(max(qf.wholeGrains / 12.0, 0), 1), isNegative: false),
            WatchFoodFactorRow(id: "fruit", emoji: "🍎", title: "Fruta", score: Int(qf.fruit.rounded()), progress: min(max(qf.fruit / 12.0, 0), 1), isNegative: false),
            WatchFoodFactorRow(id: "fats", emoji: "🥑", title: "Grasas saludables", score: Int(qf.healthyFats.rounded()), progress: min(max(qf.healthyFats / 12.0, 0), 1), isNegative: false),
            WatchFoodFactorRow(id: "nuts", emoji: "🥜", title: "Frutos secos y legumbres", score: Int(qf.nutsLegumes.rounded()), progress: min(max(qf.nutsLegumes / 12.0, 0), 1), isNegative: false),
            WatchFoodFactorRow(id: "omega3", emoji: "🐟", title: "Omega-3", score: Int(qf.omega3.rounded()), progress: min(max(qf.omega3 / 12.0, 0), 1), isNegative: false),
            WatchFoodFactorRow(id: "sugar", emoji: "🍬", title: "Azúcar añadido", score: Int(qf.excessSugar.rounded()), progress: min(max(abs(qf.excessSugar) / 14.0, 0), 1), isNegative: true),
            WatchFoodFactorRow(id: "sodium", emoji: "🧂", title: "Sodio excesivo", score: Int(qf.excessSodium.rounded()), progress: min(max(abs(qf.excessSodium) / 14.0, 0), 1), isNegative: true),
            WatchFoodFactorRow(id: "alcohol", emoji: "🍷", title: "Alcohol", score: Int(qf.alcohol.rounded()), progress: min(max(abs(qf.alcohol) / 14.0, 0), 1), isNegative: true)
        ]
        let totalWaterMl = Int(manualNutrientAmount(for: "Hidratación", dateIso: todayIso).rounded())
        let waterGlassesComputed = max(waterToday, Int((Double(totalWaterMl) / 250.0).rounded()))
        let fiberToday = Int(((mealsByDate[todayIso] ?? []).reduce(0.0) { $0 + ($1.fiberG ?? 0) } + manualNutrientAmount(for: "Fibra", dateIso: todayIso)).rounded())
        let nutrientGoalsList: [WatchNutrientGoalRow] = [
            WatchNutrientGoalRow(id: "prot", title: "Proteína", consumed: Int(nutTotals.proteinG.rounded()), goal: goals.proteinG, unit: "g"),
            WatchNutrientGoalRow(id: "carbs", title: "Carbohidratos", consumed: Int(nutTotals.carbsG.rounded()), goal: goals.carbsG, unit: "g"),
            WatchNutrientGoalRow(id: "fat", title: "Grasas", consumed: Int(nutTotals.fatG.rounded()), goal: goals.fatG, unit: "g"),
            WatchNutrientGoalRow(id: "water", title: "Hidratación", consumed: totalWaterMl, goal: Int(effectiveHydrationGoalMl.rounded()), unit: "ml"),
            WatchNutrientGoalRow(id: "fiber", title: "Fibra", consumed: fiberToday, goal: norms.fiberGoalG, unit: "g")
        ]
        let unlockKcal = max(Int((Double(goals.kcal) * 0.30).rounded()), 300)
        let nutDetail = WatchNutritionDetail(
            score: nutTotals.kcal >= unlockKcal ? nutTotals.score : nil,
            unlockKcalThreshold: unlockKcal,
            consumedKcal: nutTotals.kcal,
            goalKcal: goals.kcal,
            burnedKcal: burnedKcalToday,
            weeklyKcal7d: weekly7Kcal,
            fatG: Int(nutTotals.fatG.rounded()),
            fatGoalG: goals.fatG,
            carbsG: Int(nutTotals.carbsG.rounded()),
            carbsGoalG: goals.carbsG,
            proteinG: Int(nutTotals.proteinG.rounded()),
            proteinGoalG: goals.proteinG,
            meals: todayMealsList,
            factors: foodFactorsList,
            nutrientGoals: nutrientGoalsList
        )

        // 7. Quick Journal Habits synced bidirectionally
        let checkedSet = Set(checkedToday)
        let watchHabits: [WatchHabitSummary] = allCatalogAndCustomEntries
            .filter { !$0.isAuto && !hiddenJournalHabitIds.contains($0.id) }
            .prefix(12)
            .map { e in
                WatchHabitSummary(id: e.id, emoji: e.emoji, title: e.title, isChecked: checkedSet.contains(e.id))
            }

        let lastHrVal: Int? = targetDay?.liveHrBpm
            ?? targetDay?.workouts.last?.hrSamples?.last.map { Int($0.value.rounded()) }
            ?? targetDay?.restingHrBpm.map { Int($0.rounded()) }
        let lastHrvVal: Double? = targetDay?.hrvMs ?? targetDay?.sleepSession?.sleepHrvSamples.last?.value
        let resolvedStressScore: Int? = stressPtsRaw.last.map { min(max(Int($0.value.rounded()), 1), 100) }
            ?? targetDay?.stressScore
        let resolvedEnergyPct: Int? = targetDay?.energyBankPercent
            ?? sortedEnergyPts.last.map { min(max(Int($0.value.rounded()), 0), 100) }

        return ImprovingWatchSnapshot(
            dateIso: todayIso,
            dateLabel: dateLbl,
            strainPct: targetDay?.strainPct,
            recoveryPct: validRecoveryPct(for: targetDay),
            sleepPct: validSleepPct(for: targetDay),
            energyPct: resolvedEnergyPct,
            stressScore: resolvedStressScore,
            hrvMs: targetDay?.hrvMs,
            restingHrBpm: targetDay?.restingHrBpm,
            sleepDurationText: sleepDur,
            sleepNeedText: needText,
            optimalStrainLowPct: optLo,
            optimalStrainHighPct: optHi,
            caffeineCutoffText: cutoffText,
            caloriesToday: nutTotals.kcal,
            caloriesGoal: goals.kcal,
            waterGlassesToday: waterGlassesComputed,
            waterGoalGlasses: waterGoal,
            stepsCount: targetDay?.stepsCount,
            checkedHabitIds: checkedToday,
            routines: watchRoutines,
            maxHrBpm: maxHr,
            restingHrForZones: rhrZones,
            smartAlarm: notificationSettings.toWatchConfig(
                enabled: smartAlarmEnabled,
                sleepNeedMinutes: needMin
            ),
            activeLightsOutEpoch: activeLightsOutDate()?.timeIntervalSince1970,
            updatedAt: Date(),
            fullDateLabel: fullDateStr,
            shortDateLabel: shortDateStr,
            lastDaytimeHrvMs: lastHrvVal,
            lastDaytimeHrBpm: lastHrVal,
            totalActiveDurationMin: totalActiveMin,
            totalBurnedKcal: burnedKcalToday,
            hrZoneMinutes6: hrZoneMin6,
            activities: activitiesList,
            sleepDetail: sleepDetailObj,
            stressCurve24h: stressCurve,
            stressEvents24h: timelineEvents,
            stressHighMin: sHigh,
            stressMediumMin: sMed,
            stressLowMin: sLow,
            energyCurve24h: energyCurve,
            energyRechargeSpans: rechargeSpans,
            energyChargedPct: Int(chargedTotal.rounded()),
            energyDrainedPct: Int(drainedTotal.rounded()),
            energyEvents24h: energyRows,
            healthMetrics: healthMetricsList,
            cardioLoad: cardioDetail,
            nutrition: nutDetail,
            journalHabits: watchHabits,
            rhrAboveNormal: rhrElevated,
            hrvDeltaDirection: hrvDirectionToday,
            syncSourceLabel: targetDay?.dualSensorFusionLabel
                ?? (whoopConnected ? "Apple Watch + WHOOP" : (helioConnected ? "Watch + Helio" : (watchRawByDate[todayIso]?.primaryWearableSourceLabel ?? "Apple Watch"))),
            hrvSourceShortLabel: {
                let raw = (targetDay?.morningLock?.hrvSourceDeviceLabel ?? targetDay?.hrvSourceDeviceLabel)?.replacingOccurrences(of: " BLE", with: "")
                guard let raw else { return nil }
                if raw.uppercased().contains("HELIO") || raw.uppercased().contains("AMAZFIT") { return "Helio" }
                return raw
            }(),
            isMorningLockFinal: targetDay?.morningLock?.isFinal,
            schemaVersion: ImprovingWatchSnapshot.currentSchemaVersion
        )
    }

    func pushWatchSnapshotNow(force: Bool = false) {
        #if os(iOS)
        guard WatchConnectivityBridge.shared.canDeliverToWatch else { return }
        let snap = buildWatchSnapshot()
        WatchConnectivityBridge.shared.pushSnapshot(snap, force: force)
        #endif
    }

    func updateGeminiConfig(apiKey: String, model: String) {
        geminiApiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        selectedGeminiModel = model
        // Store API key securely in Keychain (never in plaintext JSON!)
        if customPersistenceURL == nil {
            KeychainSecretStore.saveString(geminiApiKey, account: Self.geminiKeychainAccount)
        }
        dataRevision += 1
        persistState()
    }

    func updateAIPrivacySettings(cloudAIEnabled: Bool, allowKeylessFallback: Bool, redactPII: Bool) {
        self.cloudAIEnabled = cloudAIEnabled
        self.allowKeylessAIFallback = allowKeylessFallback
        self.redactPIIFromAI = redactPII
        sectionCoachingCache.removeAll()
        sectionCoachingTimestamps.removeAll()
        dataRevision += 1
        persistState()
    }

    func setHideAiMessages(_ hide: Bool) {
        guard hideAiMessages != hide else { return }
        hideAiMessages = hide
        dataRevision += 1
        persistState()
    }

    func setCoachAIEngine(_ engine: CoachAIEngine) {
        let resolved = engine.resolvedForCurrentBuild
        coachAIEngine = resolved
        coachReplyTask?.cancel()
        coachReplyTask = nil
        isCoachThinking = false
        activeCoachInteractionId = nil
        lastCoachErrorMessage = nil
        sectionCoachingCache.removeAll()
        sectionCoachingTimestamps.removeAll()
        if resolved == .disabled {
            weeklyAiInsightsCache.removeAll()
        }
        dataRevision += 1
        persistState()
    }

    func exportFullBackupURL() throws -> URL {
        let snap = buildPersistedSnapshot()
        let data = try JSONEncoder().encode(snap)
        return try AppBackupService.createBackupFile(snapshotData: data)
    }

    func restoreFullBackup(from url: URL) -> Result<String, Error> {
        do {
            let parsed = try AppBackupService.parseBackupFile(at: url)
            let snap = try JSONDecoder().decode(PersistedSnapshot.self, from: parsed.snapshotData)
            let priorSnap = buildPersistedSnapshot()
            applyPersistedSnapshot(snap, fromDisk: false)
            let fullSnap = buildPersistedSnapshot()
            let sqlite = sqliteStore
            pendingPersistWorkItem?.cancel()
            pendingPersistWorkItem = nil
            var dbOk = false
            var bakOk = false
            persistenceQueue.sync {
                dbOk = sqlite.replaceEntireDatabase(from: fullSnap)
                if dbOk {
                    bakOk = sqlite.writeHotBackup()
                }
            }
            guard dbOk else {
                // Roll back in-memory state if SQLite failed to persist the restored backup
                applyPersistedSnapshot(priorSnap, fromDisk: false)
                return .failure(NSError(
                    domain: "ImprovingSQLiteStore",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "No se pudo escribir la copia restaurada en la base de datos SQLite (comprueba el espacio libre)."]
                ))
            }
            let photoCounts = AppBackupService.writeRestoredPhotos(from: parsed)
            whoopBleReader.resetSyncWatermarks()
            markAllDomainsPersisted()
            refreshStorageAndCloudStatus()
            refreshSmartNotificationSchedules(promptPermission: false)
            publishWidgetSnapshot(triggerReload: true, forceReload: true)
            let photoCount = photoCounts.mealPhotos + photoCounts.avatarPhotos
            let daysCount = realHistory.count
            let bakSuffix = bakOk ? "" : " (aviso: no se pudo actualizar .bak)"
            return .success("Copia restaurada: \(daysCount) días, \(mealsByDate.values.reduce(0) { $0 + $1.count }) comidas, \(labReports.count) analíticas y \(photoCount) fotos\(bakSuffix).")
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Async Debounced Background Persistence (Schema-Versioned + Partitioned Dirty-Domain Writes + .bak + File Protection!)

    func buildPersistedSnapshot(
        includeBiometrics: Bool = true,
        includeCoach: Bool = true,
        includeWhoopCache: Bool = true
    ) -> PersistedSnapshot {
        if includeBiometrics || includeWhoopCache {
            ensureFullHistoryHydratedSync()
        }
        let orderedSigs = processedAutoSyncSignaturesOrder.isEmpty
            ? Array(processedAutoSyncSignatures.prefix(80))
            : Array(processedAutoSyncSignaturesOrder.suffix(80))
        return PersistedSnapshot(
            schemaVersion: Self.currentSchemaVersion,
            userProfile: userProfile,
            isDarkMode: BevelColors.isDarkMode,
            hasImportedOrPairedRealData: hasImportedOrPairedRealData,
            realHistory: includeBiometrics ? realHistory : [:],
            journalCheckins: journalCheckinsByDate,
            journalMoodByDate: journalMoodByDate,
            // Never write API key to plaintext JSON when Keychain is active (isolated custom URL tests keep round-trip intact)
            geminiApiKey: customPersistenceURL == nil ? "" : geminiApiKey,
            selectedGeminiModel: selectedGeminiModel,
            mealsByDate: mealsByDate,
            hydrationGlassesByDate: hydrationGlassesByDate,
            smartAlarmEnabled: smartAlarmEnabled,
            wakeOffsetMinutes: wakeOffsetMinutes,
            sleepGoalPct: sleepGoalPct,
            visibleTabs: Array(visibleTabs),
            sectionCoachingCache: sectionCoachingCache,
            processedAutoSyncSignatures: orderedSigs,
            lastAutoSyncStatus: autoSyncStatusText,
            shortcutSyncName: shortcutSyncName,
            autoRunShortcutOnOpen: autoRunShortcutOnOpen,
            workoutRoutines: workoutRoutines,
            strengthLogs: strengthLogs,
            manualNutrientsByDate: manualNutrientsByDate,
            hiddenJournalHabitIds: Array(hiddenJournalHabitIds),
            enabledExtraJournalHabitIds: Array(enabledExtraJournalHabitIds).sorted(),
            customJournalHabits: customJournalHabits,
            journalNotesByDate: journalNotesByDate,
            journalEventTimesByDate: journalEventTimesByDate,
            notificationSettings: notificationSettings,
            savedFoodsLibrary: savedFoodsLibrary,
            customNutritionGoals: customNutritionGoals,
            homeLayout: homeLayout,
            coachThreads: includeCoach ? Array(coachThreads.prefix(30)) : nil,
            activeCoachThreadId: activeCoachThreadId,
            labReports: labReports,
            weeklyAiInsightsCache: weeklyAiInsightsCache,
            cloudAIEnabled: cloudAIEnabled,
            allowKeylessAIFallback: allowKeylessAIFallback,
            redactPIIFromAI: redactPIIFromAI,
            hideAiMessages: hideAiMessages,
            healthKitPreviouslyAuthorized: healthKitPreviouslyAuthorized,
            napMinutesByDate: napMinutesByDate,
            journalQuantitiesByDate: journalQuantitiesByDate,
            coachMemoryNotes: coachMemoryNotes,
            globalGoalMode: globalGoalMode,
            nutritionRecipes: nutritionRecipes,
            cycleTrackingSettings: cycleTrackingSettings,
            autoDeloadModeActive: autoDeloadModeActive,
            weatherCityName: weatherCityName,
            weatherSnapshot: weatherSnapshot,
            coachPersonalityTone: coachPersonalityTone,
            coachDetailLevel: coachDetailLevel,
            archivedAiInsights: Array(archivedAiInsights.prefix(120)),
            dynamicStrainNutritionEnabled: dynamicStrainNutritionEnabled,
            activeGoalEventPlan: activeGoalEventPlan,
            voiceReadoutAutoEnabled: voiceReadoutAutoEnabled,
            hrvCalculationMethod: hrvCalculationMethod,
            useMindfulMorningHrv: useMindfulMorningHrv,
            dualSensorFusionMode: dualSensorFusionMode,
            preferredWhoopModelRaw: preferredWhoopModel.rawValue,
            whoopBroadcastHrEnabled: whoopBroadcastHrEnabled,
            whoopFirmwareAlarmSyncEnabled: whoopFirmwareAlarmSyncEnabled,
            whoopWorkoutHapticsEnabled: whoopWorkoutHapticsEnabled,
            whoopCircadianDlmoHapticEnabled: whoopCircadianDlmoHapticEnabled,
            whoopWearPlacementMode: whoopWearPlacementMode,
            whoopAutoDetectedPlacement: whoopAutoDetectedPlacement,
            personalVagalResonanceRpm: personalVagalResonanceRpm,
            orthostaticTestHistory: orthostaticTestHistory.isEmpty ? nil : Array(orthostaticTestHistory.prefix(30)),
            whoopSensorCacheByDate: includeWhoopCache ? whoopSensorCacheByDate : nil,
            coachAIEngine: coachAIEngine,
            watchRawByDate: includeBiometrics ? watchRawByDate : nil,
            coachMemories: coachMemories,
            coachEpisodes: Array(coachEpisodes.prefix(12)),
            coachAutoMemoryMode: coachAutoMemoryMode,
            physiologyCalibrationVersion: physiologyCalibrationVersion,
            autoSensorModeSwitchingEnabled: autoSensorModeSwitchingEnabled,
            dismissedCoachingSlotKeys: Array(dismissedCoachingSlotKeys).sorted(),
            calendarSyncEnabled: calendarSyncEnabled,
            calendarPrivacyMode: calendarPrivacyMode,
            selectedCalendarIds: Array(selectedCalendarIds).sorted(),
            googleCalendarIcsUrl: customPersistenceURL == nil ? nil : (googleCalendarIcsUrl.isEmpty ? nil : googleCalendarIcsUrl),
            calendarAllowCoachWrites: calendarAllowCoachWrites,
            calendarContextSnapshot: calendarContextSnapshot,
            deletedWorkoutIds: deletedWorkoutIds.isEmpty ? nil : Array(deletedWorkoutIds).sorted(),
            deletedWorkoutExclusions: deletedWorkoutExclusions.isEmpty ? nil : deletedWorkoutExclusions.values.sorted { $0.id < $1.id },
            calendarSelectionExplicitlyEmpty: calendarSelectionExplicitlyEmpty,
            biometricAppLockEnabled: biometricAppLockEnabled,
            privacyBlurOnBackgroundEnabled: privacyBlurOnBackgroundEnabled
        )
    }

    func setBiometricAppLockEnabled(_ enabled: Bool) {
        biometricAppLockEnabled = enabled
        if customPersistenceURL == nil {
            AppBiometricLockManager.shared.isBiometricLockEnabled = enabled
        }
        persistState()
    }

    func setPrivacyBlurOnBackgroundEnabled(_ enabled: Bool) {
        privacyBlurOnBackgroundEnabled = enabled
        if customPersistenceURL == nil {
            AppBiometricLockManager.shared.isPrivacyBlurEnabled = enabled
        }
        persistState()
    }

    // MARK: - Partitioned Domain Persistence (Core + Biometrics + Coach Threads + Rolling .bak + File Protection!)

    static func companionURL(for primaryURL: URL, suffix: String) -> URL {
        let baseName = primaryURL.deletingPathExtension().lastPathComponent
        return primaryURL.deletingLastPathComponent().appendingPathComponent("\(baseName)_\(suffix).json")
    }

    static func writeAtomicProtected(_ data: Data, to url: URL) {
        let fm = FileManager.default
        let bakURL = url.appendingPathExtension("bak")
        // Use `.completeFileProtectionUntilFirstUserAuthentication` so background HealthKit,
        // BGAppRefreshTask, and Shortcuts AppIntents can read/write encrypted data while the screen is locked!
        let writeOpts: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        if fm.fileExists(atPath: url.path),
           let existing = try? Data(contentsOf: url),
           existing.count > 2 {
            try? existing.write(to: bakURL, options: writeOpts)
        }
        try? data.write(to: url, options: writeOpts)
    }

    static func loadProtectedOrBackup<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        if let d = try? Data(contentsOf: url), let v = try? JSONDecoder().decode(T.self, from: d) {
            return v
        }
        let bak = url.appendingPathExtension("bak")
        if let d = try? Data(contentsOf: bak), let v = try? JSONDecoder().decode(T.self, from: d) {
            return v
        }
        return nil
    }

    static func writeProtectedSnapshot(
        _ snap: PersistedSnapshot,
        to targetURL: URL,
        writeBiometrics: Bool = true,
        writeCoach: Bool = true,
        writeWhoopCache: Bool = true
    ) {
        let enc = JSONEncoder()
        // Partition heavy high-churn domains into dedicated sibling files and ONLY encode/write dirty partitions!
        let bioURL = companionURL(for: targetURL, suffix: "biometrics")
        let coachURL = companionURL(for: targetURL, suffix: "coach")
        let whoopURL = companionURL(for: targetURL, suffix: "whoopcache")
        var coreSnap = snap
        if writeBiometrics {
            if let bioData = try? enc.encode(snap.realHistory) {
                writeAtomicProtected(bioData, to: bioURL)
                coreSnap.realHistory = [:] // Stored in dedicated partitioned biometrics file
            }
        } else {
            coreSnap.realHistory = [:]
        }
        if writeCoach {
            if let threads = snap.coachThreads, let coachData = try? enc.encode(threads) {
                writeAtomicProtected(coachData, to: coachURL)
                coreSnap.coachThreads = nil // Stored in dedicated partitioned coach file
            }
        } else {
            coreSnap.coachThreads = nil
        }
        if writeWhoopCache {
            if let wc = snap.whoopSensorCacheByDate, let whoopData = try? enc.encode(wc) {
                writeAtomicProtected(whoopData, to: whoopURL)
                coreSnap.whoopSensorCacheByDate = nil // Stored in dedicated partitioned WHOOP cache file
            }
        } else {
            coreSnap.whoopSensorCacheByDate = nil
        }
        guard let coreData = try? enc.encode(coreSnap) else { return }
        writeAtomicProtected(coreData, to: targetURL)
    }

    func allCurrentJournalDates() -> Set<String> {
        var dates = Set<String>()
        dates.formUnion(journalCheckinsByDate.keys)
        dates.formUnion(journalMoodByDate.keys)
        dates.formUnion(journalNotesByDate.keys)
        dates.formUnion(journalQuantitiesByDate.keys)
        dates.formUnion(journalEventTimesByDate.keys)
        dates.formUnion(napMinutesByDate.keys)
        dates.formUnion(hydrationGlassesByDate.keys)
        dates.formUnion(manualNutrientsByDate.keys)
        return dates
    }

    func markAllDomainsPersisted() {
        persistedBiometricsRevision = biometricsRevision
        persistedCoachRevision = coachRevision
        persistedWhoopCacheRevision = whoopCacheRevision
        persistedWatchRawRevision = watchRawRevision
        persistedMealsRevision = mealsRevision
        persistedJournalRevision = journalRevision
        persistedStrengthLogsRevision = strengthLogsRevision
        persistedLabReportsRevision = labReportsRevision
        persistedSavedFoodsRevision = savedFoodsRevision
        persistedAiCachesRevision = aiCachesRevision
        previousRealHistoryKeys = Set(realHistory.keys)
        previousWhoopCacheKeys = Set(whoopSensorCacheByDate.keys)
        previousWatchRawKeys = Set(watchRawByDate.keys)
        previousMealKeys = Set(mealsByDate.keys)
        previousJournalKeys = allCurrentJournalDates()
        lastPersistedRealHistory = realHistory
        lastPersistedWhoopCache = whoopSensorCacheByDate
        lastPersistedWatchRaw = watchRawByDate
        lastPersistedMealsByDate = mealsByDate
        lastPersistedJournalRecords = buildCurrentJournalDayRecords()
    }

    func buildCurrentJournalDayRecords() -> [String: SQLiteJournalDayRecord] {
        let dates = allCurrentJournalDates()
        var out: [String: SQLiteJournalDayRecord] = [:]
        out.reserveCapacity(dates.count)
        for iso in dates {
            let rec = SQLiteJournalDayRecord(
                checkins: journalCheckinsByDate[iso],
                mood: journalMoodByDate[iso],
                note: journalNotesByDate[iso],
                quantities: journalQuantitiesByDate[iso],
                eventTimes: journalEventTimesByDate[iso],
                napMinutes: napMinutesByDate[iso],
                hydrationGlasses: hydrationGlassesByDate[iso],
                manualNutrients: manualNutrientsByDate[iso]
            )
            if !rec.isEmpty {
                out[iso] = rec
            }
        }
        return out
    }

    func buildIncrementalSQLiteBatch(
        includeBio: Bool,
        includeCoach: Bool,
        includeWhoop: Bool,
        includeWatchRaw: Bool,
        includeMeals: Bool,
        includeJournal: Bool,
        includeStrengthLogs: Bool,
        includeLabReports: Bool,
        includeSavedFoods: Bool,
        includeAiCaches: Bool
    ) -> (
        batch: SQLiteWriteBatch,
        bioKeys: Set<String>?,
        whoopKeys: Set<String>?,
        watchRawKeys: Set<String>?,
        mealKeys: Set<String>?,
        journalKeys: Set<String>?,
        journalRecordsSnapshot: [String: SQLiteJournalDayRecord]?
    ) {
        let coreSnap = buildPersistedSnapshot(
            includeBiometrics: false,
            includeCoach: false,
            includeWhoopCache: false
        )
        var batch = SQLiteWriteBatch()
        batch.corePayload = ImprovingSQLiteStore.extractCorePayload(from: coreSnap, slimSeparatedDomains: true)
        if includeStrengthLogs {
            batch.strengthLogs = strengthLogs
        }
        if includeLabReports {
            batch.labReports = labReports
        }
        if includeSavedFoods {
            batch.savedFoodsLibrary = savedFoodsLibrary
        }
        if includeAiCaches {
            batch.aiCaches = ImprovingSQLiteStore.extractAICachesPayload(from: coreSnap)
        }

        let hydrationCutoff = pendingHistoricalHydrationCutoffIso
        func filterDeletions(_ candidates: Set<String>) -> Set<String> {
            guard let cutoff = hydrationCutoff else { return candidates }
            // Never delete older SQLite rows that haven't finished Phase-2 background hydration yet!
            return candidates.filter { $0 >= cutoff }
        }

        var nextBioKeys: Set<String>? = nil
        var nextWhoopKeys: Set<String>? = nil
        var nextWatchRawKeys: Set<String>? = nil
        var nextMealKeys: Set<String>? = nil
        var nextJournalKeys: Set<String>? = nil
        var nextJournalRecords: [String: SQLiteJournalDayRecord]? = nil

        if includeBio {
            let curKeys = Set(realHistory.keys)
            var changed: [String: RealBiometricDaySummary] = [:]
            for (iso, day) in realHistory where lastPersistedRealHistory[iso] != day {
                changed[iso] = day
            }
            batch.upsertBiometricDays = changed
            batch.deleteBiometricDates = filterDeletions(previousRealHistoryKeys.subtracting(curKeys))
            nextBioKeys = curKeys
        }
        if includeWhoop {
            let curKeys = Set(whoopSensorCacheByDate.keys)
            var changed: [String: WhoopBleDailySensorCache] = [:]
            for (iso, cache) in whoopSensorCacheByDate where lastPersistedWhoopCache[iso] != cache {
                changed[iso] = cache
            }
            batch.upsertWhoopDays = changed
            batch.deleteWhoopDates = filterDeletions(previousWhoopCacheKeys.subtracting(curKeys))
            nextWhoopKeys = curKeys
        }
        if includeWatchRaw {
            let curKeys = Set(watchRawByDate.keys)
            var changed: [String: WatchRawDaySnapshot] = [:]
            for (iso, snap) in watchRawByDate where lastPersistedWatchRaw[iso] != snap {
                changed[iso] = snap
            }
            batch.upsertWatchRawDays = changed
            batch.deleteWatchRawDates = filterDeletions(previousWatchRawKeys.subtracting(curKeys))
            nextWatchRawKeys = curKeys
        }
        if includeMeals {
            let curKeys = Set(mealsByDate.keys)
            var changed: [String: [NutritionMealItem]] = [:]
            for (iso, list) in mealsByDate where lastPersistedMealsByDate[iso] != list {
                changed[iso] = list
            }
            batch.upsertMealDays = changed
            batch.deleteMealDates = filterDeletions(previousMealKeys.subtracting(curKeys))
            nextMealKeys = curKeys
        }
        if includeJournal {
            let records = buildCurrentJournalDayRecords()
            let curKeys = Set(records.keys)
            var changed: [String: SQLiteJournalDayRecord] = [:]
            for (iso, rec) in records where lastPersistedJournalRecords[iso] != rec {
                changed[iso] = rec
            }
            batch.upsertJournalDays = changed
            batch.deleteJournalDates = filterDeletions(previousJournalKeys.subtracting(curKeys))
            nextJournalKeys = curKeys
            nextJournalRecords = records
        }
        if includeCoach {
            batch.replaceCoachThreads = Array(coachThreads.prefix(30))
        }
        return (batch, nextBioKeys, nextWhoopKeys, nextWatchRawKeys, nextMealKeys, nextJournalKeys, nextJournalRecords)
    }

    func persistState(immediate: Bool = false) {
        pendingPersistWorkItem?.cancel()
        pendingPersistWorkItem = nil

        if immediate {
            publishWidgetSnapshot(triggerReload: true)
            commitPersistBatchNow(synchronous: true)
            return
        }

        // Debounce both WidgetKit snapshot serialization and SQLite diffing on MainActor (280 ms)
        // so rapid habit/meal/water taps NEVER run synchronous widget computation or cancel unexecuted batches!
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pendingPersistWorkItem = nil
                self.publishWidgetSnapshot(triggerReload: true)
                self.commitPersistBatchNow(synchronous: false)
            }
        }
        pendingPersistWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
    }

    private func commitPersistBatchNow(synchronous: Bool) {
        let sqlite = sqliteStore
        let bioRev = biometricsRevision
        let coachRev = coachRevision
        let whoopRev = whoopCacheRevision
        let watchRawRev = watchRawRevision
        let mealRev = mealsRevision
        let jRev = journalRevision
        let strengthRev = strengthLogsRevision
        let labsRev = labReportsRevision
        let foodsRev = savedFoodsRevision
        let aiCachesRev = aiCachesRevision

        let includeBio = (bioRev != persistedBiometricsRevision)
        let includeCoach = (coachRev != persistedCoachRevision)
        let includeWhoop = (whoopRev != persistedWhoopCacheRevision)
        let includeWatchRaw = (watchRawRev != persistedWatchRawRevision)
        let includeMeals = (mealRev != persistedMealsRevision)
        let includeJournal = (jRev != persistedJournalRevision)
        let includeStrengthLogs = (strengthRev != persistedStrengthLogsRevision)
        let includeLabReports = (labsRev != persistedLabReportsRevision)
        let includeSavedFoods = (foodsRev != persistedSavedFoodsRevision)
        let includeAiCaches = (aiCachesRev != persistedAiCachesRevision)

        if synchronous {
            let built = buildIncrementalSQLiteBatch(
                includeBio: includeBio,
                includeCoach: includeCoach,
                includeWhoop: includeWhoop,
                includeWatchRaw: includeWatchRaw,
                includeMeals: includeMeals,
                includeJournal: includeJournal,
                includeStrengthLogs: includeStrengthLogs,
                includeLabReports: includeLabReports,
                includeSavedFoods: includeSavedFoods,
                includeAiCaches: includeAiCaches
            )
            let bioSnap = includeBio ? realHistory : nil
            let whoopSnap = includeWhoop ? whoopSensorCacheByDate : nil
            let watchRawSnap = includeWatchRaw ? watchRawByDate : nil
            let mealsSnap = includeMeals ? mealsByDate : nil
            let journalSnap = built.journalRecordsSnapshot
            let batch = built.batch

            var freshStats: SQLiteDatabaseStats = sqliteStats
            var committed = false
            persistenceQueue.sync {
                committed = sqlite.applyBatch(batch)
                if committed {
                    _ = sqlite.writeHotBackup()
                }
                freshStats = sqlite.stats()
            }
            applySQLiteCommitResult(
                committed: committed,
                freshStats: freshStats,
                includeBio: includeBio, bioRev: bioRev, bioKeys: built.bioKeys, bioSnap: bioSnap,
                includeCoach: includeCoach, coachRev: coachRev,
                includeWhoop: includeWhoop, whoopRev: whoopRev, whoopKeys: built.whoopKeys, whoopSnap: whoopSnap,
                includeWatchRaw: includeWatchRaw, watchRawRev: watchRawRev, watchRawKeys: built.watchRawKeys, watchRawSnap: watchRawSnap,
                includeMeals: includeMeals, mealRev: mealRev, mealKeys: built.mealKeys, mealsSnap: mealsSnap,
                includeJournal: includeJournal, jRev: jRev, journalKeys: built.journalKeys, journalSnap: journalSnap,
                includeStrengthLogs: includeStrengthLogs, strengthRev: strengthRev,
                includeLabReports: includeLabReports, labsRev: labsRev,
                includeSavedFoods: includeSavedFoods, foodsRev: foodsRev,
                includeAiCaches: includeAiCaches, aiCachesRev: aiCachesRev
            )
            return
        }

        // Capture O(1) Copy-on-Write value-type snapshots on MainActor and perform ALL heavy deep-struct
        // diffing + SQLite batch serialization off-main on `persistenceQueue` (zero main-thread hitch!).
        let coreSnap = buildPersistedSnapshot(
            includeBiometrics: false,
            includeCoach: false,
            includeWhoopCache: false
        )
        let bioCur = includeBio ? realHistory : nil
        let bioPrev = includeBio ? lastPersistedRealHistory : nil
        let prevBioKeys = previousRealHistoryKeys

        let whoopCur = includeWhoop ? whoopSensorCacheByDate : nil
        let whoopPrev = includeWhoop ? lastPersistedWhoopCache : nil
        let prevWhoopKeys = previousWhoopCacheKeys

        let watchRawCur = includeWatchRaw ? watchRawByDate : nil
        let watchRawPrev = includeWatchRaw ? lastPersistedWatchRaw : nil
        let prevWatchRawKeys = previousWatchRawKeys

        let mealsCur = includeMeals ? mealsByDate : nil
        let mealsPrev = includeMeals ? lastPersistedMealsByDate : nil
        let prevMealKeys = previousMealKeys

        let jCheckins = includeJournal ? journalCheckinsByDate : nil
        let jMood = includeJournal ? journalMoodByDate : nil
        let jNotes = includeJournal ? journalNotesByDate : nil
        let jQty = includeJournal ? journalQuantitiesByDate : nil
        let jEvt = includeJournal ? journalEventTimesByDate : nil
        let jNap = includeJournal ? napMinutesByDate : nil
        let jHyd = includeJournal ? hydrationGlassesByDate : nil
        let jMan = includeJournal ? manualNutrientsByDate : nil
        let prevJournalRecords = includeJournal ? lastPersistedJournalRecords : nil
        let prevJournalKeys = previousJournalKeys

        let strengthSnap = includeStrengthLogs ? strengthLogs : nil
        let labsSnap = includeLabReports ? labReports : nil
        let foodsSnap = includeSavedFoods ? savedFoodsLibrary : nil
        let coachSnap = includeCoach ? Array(coachThreads.prefix(30)) : nil
        let hydrationCutoff = pendingHistoricalHydrationCutoffIso

        persistenceQueue.async { [weak self] in
            func filterDel(_ candidates: Set<String>) -> Set<String> {
                guard let cutoff = hydrationCutoff else { return candidates }
                return candidates.filter { $0 >= cutoff }
            }

            var batch = SQLiteWriteBatch()
            batch.corePayload = ImprovingSQLiteStore.extractCorePayload(from: coreSnap, slimSeparatedDomains: true)
            if let s = strengthSnap { batch.strengthLogs = s }
            if let l = labsSnap { batch.labReports = l }
            if let f = foodsSnap { batch.savedFoodsLibrary = f }
            if includeAiCaches {
                batch.aiCaches = ImprovingSQLiteStore.extractAICachesPayload(from: coreSnap)
            }

            var nextBioKeys: Set<String>? = nil
            var nextWhoopKeys: Set<String>? = nil
            var nextWatchRawKeys: Set<String>? = nil
            var nextMealKeys: Set<String>? = nil
            var nextJournalKeys: Set<String>? = nil
            var nextJournalRecords: [String: SQLiteJournalDayRecord]? = nil

            if let cur = bioCur, let prev = bioPrev {
                let curKeys = Set(cur.keys)
                var changed: [String: RealBiometricDaySummary] = [:]
                for (iso, day) in cur where prev[iso] != day {
                    changed[iso] = day
                }
                batch.upsertBiometricDays = changed
                batch.deleteBiometricDates = filterDel(prevBioKeys.subtracting(curKeys))
                nextBioKeys = curKeys
            }
            if let cur = whoopCur, let prev = whoopPrev {
                let curKeys = Set(cur.keys)
                var changed: [String: WhoopBleDailySensorCache] = [:]
                for (iso, cache) in cur where prev[iso] != cache {
                    changed[iso] = cache
                }
                batch.upsertWhoopDays = changed
                batch.deleteWhoopDates = filterDel(prevWhoopKeys.subtracting(curKeys))
                nextWhoopKeys = curKeys
            }
            if let cur = watchRawCur, let prev = watchRawPrev {
                let curKeys = Set(cur.keys)
                var changed: [String: WatchRawDaySnapshot] = [:]
                for (iso, snap) in cur where prev[iso] != snap {
                    changed[iso] = snap
                }
                batch.upsertWatchRawDays = changed
                batch.deleteWatchRawDates = filterDel(prevWatchRawKeys.subtracting(curKeys))
                nextWatchRawKeys = curKeys
            }
            if let cur = mealsCur, let prev = mealsPrev {
                let curKeys = Set(cur.keys)
                var changed: [String: [NutritionMealItem]] = [:]
                for (iso, list) in cur where prev[iso] != list {
                    changed[iso] = list
                }
                batch.upsertMealDays = changed
                batch.deleteMealDates = filterDel(prevMealKeys.subtracting(curKeys))
                nextMealKeys = curKeys
            }
            if includeJournal, let checkins = jCheckins, let mood = jMood, let notes = jNotes,
               let qty = jQty, let evt = jEvt, let nap = jNap, let hyd = jHyd, let man = jMan,
               let prevRecs = prevJournalRecords {
                var dates = Set<String>()
                dates.formUnion(checkins.keys)
                dates.formUnion(mood.keys)
                dates.formUnion(notes.keys)
                dates.formUnion(qty.keys)
                dates.formUnion(evt.keys)
                dates.formUnion(nap.keys)
                dates.formUnion(hyd.keys)
                dates.formUnion(man.keys)
                var records: [String: SQLiteJournalDayRecord] = [:]
                records.reserveCapacity(dates.count)
                for iso in dates {
                    let rec = SQLiteJournalDayRecord(
                        checkins: checkins[iso],
                        mood: mood[iso],
                        note: notes[iso],
                        quantities: qty[iso],
                        eventTimes: evt[iso],
                        napMinutes: nap[iso],
                        hydrationGlasses: hyd[iso],
                        manualNutrients: man[iso]
                    )
                    if !rec.isEmpty { records[iso] = rec }
                }
                let curKeys = Set(records.keys)
                var changed: [String: SQLiteJournalDayRecord] = [:]
                for (iso, rec) in records where prevRecs[iso] != rec {
                    changed[iso] = rec
                }
                batch.upsertJournalDays = changed
                batch.deleteJournalDates = filterDel(prevJournalKeys.subtracting(curKeys))
                nextJournalKeys = curKeys
                nextJournalRecords = records
            }
            if let threads = coachSnap {
                batch.replaceCoachThreads = threads
            }

            let committed = sqlite.applyBatch(batch)
            let freshStats = sqlite.stats()
            let fBioKeys = nextBioKeys
            let fWhoopKeys = nextWhoopKeys
            let fWatchRawKeys = nextWatchRawKeys
            let fMealKeys = nextMealKeys
            let fJournalKeys = nextJournalKeys
            let fJournalRecs = nextJournalRecords
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.applySQLiteCommitResult(
                    committed: committed,
                    freshStats: freshStats,
                    includeBio: includeBio, bioRev: bioRev, bioKeys: fBioKeys, bioSnap: bioCur,
                    includeCoach: includeCoach, coachRev: coachRev,
                    includeWhoop: includeWhoop, whoopRev: whoopRev, whoopKeys: fWhoopKeys, whoopSnap: whoopCur,
                    includeWatchRaw: includeWatchRaw, watchRawRev: watchRawRev, watchRawKeys: fWatchRawKeys, watchRawSnap: watchRawCur,
                    includeMeals: includeMeals, mealRev: mealRev, mealKeys: fMealKeys, mealsSnap: mealsCur,
                    includeJournal: includeJournal, jRev: jRev, journalKeys: fJournalKeys, journalSnap: fJournalRecs,
                    includeStrengthLogs: includeStrengthLogs, strengthRev: strengthRev,
                    includeLabReports: includeLabReports, labsRev: labsRev,
                    includeSavedFoods: includeSavedFoods, foodsRev: foodsRev,
                    includeAiCaches: includeAiCaches, aiCachesRev: aiCachesRev
                )
            }
        }
    }

    private func applySQLiteCommitResult(
        committed: Bool,
        freshStats: SQLiteDatabaseStats,
        includeBio: Bool, bioRev: UInt64, bioKeys: Set<String>?, bioSnap: [String: RealBiometricDaySummary]?,
        includeCoach: Bool, coachRev: UInt64,
        includeWhoop: Bool, whoopRev: UInt64, whoopKeys: Set<String>?, whoopSnap: [String: WhoopBleDailySensorCache]?,
        includeWatchRaw: Bool, watchRawRev: UInt64, watchRawKeys: Set<String>?, watchRawSnap: [String: WatchRawDaySnapshot]?,
        includeMeals: Bool, mealRev: UInt64, mealKeys: Set<String>?, mealsSnap: [String: [NutritionMealItem]]?,
        includeJournal: Bool, jRev: UInt64, journalKeys: Set<String>?, journalSnap: [String: SQLiteJournalDayRecord]?,
        includeStrengthLogs: Bool, strengthRev: UInt64,
        includeLabReports: Bool, labsRev: UInt64,
        includeSavedFoods: Bool, foodsRev: UInt64,
        includeAiCaches: Bool, aiCachesRev: UInt64
    ) {
        if committed {
            if includeBio && persistedBiometricsRevision <= bioRev {
                persistedBiometricsRevision = bioRev
                if let k = bioKeys { previousRealHistoryKeys = k }
                if let s = bioSnap { lastPersistedRealHistory = s }
            }
            if includeCoach && persistedCoachRevision <= coachRev {
                persistedCoachRevision = coachRev
            }
            if includeWhoop && persistedWhoopCacheRevision <= whoopRev {
                persistedWhoopCacheRevision = whoopRev
                if let k = whoopKeys { previousWhoopCacheKeys = k }
                if let s = whoopSnap { lastPersistedWhoopCache = s }
            }
            if includeWatchRaw && persistedWatchRawRevision <= watchRawRev {
                persistedWatchRawRevision = watchRawRev
                if let k = watchRawKeys { previousWatchRawKeys = k }
                if let s = watchRawSnap { lastPersistedWatchRaw = s }
            }
            if includeMeals && persistedMealsRevision <= mealRev {
                persistedMealsRevision = mealRev
                if let k = mealKeys { previousMealKeys = k }
                if let s = mealsSnap { lastPersistedMealsByDate = s }
            }
            if includeJournal && persistedJournalRevision <= jRev {
                persistedJournalRevision = jRev
                if let k = journalKeys { previousJournalKeys = k }
                if let s = journalSnap { lastPersistedJournalRecords = s }
            }
            if includeStrengthLogs && persistedStrengthLogsRevision <= strengthRev {
                persistedStrengthLogsRevision = strengthRev
            }
            if includeLabReports && persistedLabReportsRevision <= labsRev {
                persistedLabReportsRevision = labsRev
            }
            if includeSavedFoods && persistedSavedFoodsRevision <= foodsRev {
                persistedSavedFoodsRevision = foodsRev
            }
            if includeAiCaches && persistedAiCachesRevision <= aiCachesRev {
                persistedAiCachesRevision = aiCachesRev
            }
        } else {
            if includeBio { lastPersistedRealHistory.removeAll() }
            if includeWhoop { lastPersistedWhoopCache.removeAll() }
            if includeWatchRaw { lastPersistedWatchRaw.removeAll() }
            if includeMeals { lastPersistedMealsByDate.removeAll() }
            if includeJournal { lastPersistedJournalRecords.removeAll() }
        }
        if sqliteStats != freshStats {
            sqliteStats = freshStats
        }
        scheduleAutoCloudBackupIfNeeded(force: false)
    }

    /// Ultra-fast single-table SQLite WAL commit for ONLY the touched `whoop_sensor_days` rows during multi-chunk WHOOP offloads (< 0.5 ms!).
    /// Keeps 100% crash-safe durable persistence BEFORE sending `ackHistoricalChunk` while NEVER blocking `@MainActor`
    /// and NEVER re-encoding `realHistory`, `coachThreads`, or untouched WHOOP days!
    func persistWhoopCachePartitionAsync(
        touchedDates: Set<String>? = nil,
        completion: @escaping @Sendable (Bool) -> Void
    ) {
        let sqlite = sqliteStore
        let subset: [String: WhoopBleDailySensorCache]
        if let dates = touchedDates, !dates.isEmpty {
            var map: [String: WhoopBleDailySensorCache] = [:]
            map.reserveCapacity(dates.count)
            for iso in dates {
                if let cached = whoopSensorCacheByDate[iso] {
                    map[iso] = cached
                }
            }
            subset = map
        } else {
            subset = whoopSensorCacheByDate
        }
        let curKeys = Set(whoopSensorCacheByDate.keys)
        let rawDeleted = previousWhoopCacheKeys.subtracting(curKeys)
        let deletedDates = pendingHistoricalHydrationCutoffIso.map { cutoff in rawDeleted.filter { $0 >= cutoff } } ?? rawDeleted
        let targetRev = whoopCacheRevision
        let skipStats = whoopOffloadingHistory
        persistenceQueue.async { [weak self] in
            let committed = sqlite.upsertWhoopDaysOnly(subset, deleteDates: deletedDates)
            completion(committed)
            let freshStats: SQLiteDatabaseStats? = skipStats ? nil : sqlite.stats()
            guard let weakTarget = self else { return }
            Task { @MainActor [weak weakTarget] in
                guard let self = weakTarget else { return }
                if committed {
                    for (iso, cache) in subset { self.lastPersistedWhoopCache[iso] = cache }
                    for iso in deletedDates { self.lastPersistedWhoopCache.removeValue(forKey: iso) }
                    if self.persistedWhoopCacheRevision < targetRev {
                        self.persistedWhoopCacheRevision = targetRev
                        self.previousWhoopCacheKeys = curKeys
                    }
                }
                if let freshStats, self.sqliteStats != freshStats {
                    self.sqliteStats = freshStats
                }
            }
        }
    }

    /// Compacts dirty `whoop_sensor_days` rows and purges already-folded rows in `whoop_pending_chunks`
    /// completely off `@MainActor`. Called in batches during offload and once at finish/pause.
    func flushPendingWhoopCompactionAsync(skipStats: Bool = false) {
        let dates = pendingWhoopCompactionDates
        let maxChunkId = pendingWhoopCompactionMaxChunkId
        guard !dates.isEmpty || maxChunkId > 0 else { return }
        pendingWhoopCompactionDates.removeAll()
        pendingWhoopChunksSinceCompaction = 0

        let sqlite = sqliteStore
        var subset: [String: WhoopBleDailySensorCache] = [:]
        subset.reserveCapacity(dates.count)
        for iso in dates {
            if let cached = whoopSensorCacheByDate[iso] {
                subset[iso] = cached
            }
        }
        let curKeys = Set(whoopSensorCacheByDate.keys)
        let rawDeleted = previousWhoopCacheKeys.subtracting(curKeys)
        let deletedDates = pendingHistoricalHydrationCutoffIso.map { cutoff in rawDeleted.filter { $0 >= cutoff } } ?? rawDeleted
        let targetRev = whoopCacheRevision
        persistenceQueue.async { [weak self] in
            let committed = sqlite.commitBatchedWhoopDays(
                subset,
                deleteDates: deletedDates,
                purgeChunksUpToId: maxChunkId > 0 ? maxChunkId : nil
            )
            let freshStats: SQLiteDatabaseStats? = skipStats ? nil : sqlite.stats()
            guard let weakTarget = self else { return }
            Task { @MainActor [weak weakTarget] in
                guard let self = weakTarget else { return }
                if committed {
                    for (iso, cache) in subset { self.lastPersistedWhoopCache[iso] = cache }
                    for iso in deletedDates { self.lastPersistedWhoopCache.removeValue(forKey: iso) }
                    if self.persistedWhoopCacheRevision < targetRev {
                        self.persistedWhoopCacheRevision = targetRev
                        self.previousWhoopCacheKeys = curKeys
                    }
                    if self.pendingWhoopCompactionMaxChunkId == maxChunkId {
                        self.pendingWhoopCompactionMaxChunkId = 0
                    }
                } else {
                    self.pendingWhoopCompactionDates.formUnion(dates)
                }
                if let freshStats, self.sqliteStats != freshStats {
                    self.sqliteStats = freshStats
                }
            }
        }
    }

    func flushPersistenceNow() {
        persistState(immediate: true)
    }

    // MARK: - SQLite Status & AES-256-GCM Encrypted iCloud Sync

    func refreshStorageAndCloudStatus() {
        let sqlite = sqliteStore
        let isTestIsolated = (customPersistenceURL != nil)
        if isTestIsolated {
            let freshStats = sqlite.stats()
            if sqliteStats != freshStats {
                sqliteStats = freshStats
            }
            refreshDetailedStorageBreakdown()
            return
        }
        // Offload SQLite COUNT(*) stats AND FileManager.url(forUbiquityContainerIdentifier:) off the main thread
        // (Apple docs warn ubiquity container resolution blocks the calling thread during cold launch!)
        persistenceQueue.async { [weak self] in
            let freshStats = sqlite.stats()
            let mode = ImprovingCloudBackupService.currentTransportMode()
            let lastDate = ImprovingCloudBackupService.lastSyncedDate()
            guard let weakTarget = self else { return }
            Task { @MainActor [weak weakTarget] in
                guard let self = weakTarget else { return }
                if self.sqliteStats != freshStats {
                    self.sqliteStats = freshStats
                }
                var status = self.cloudSyncStatus
                status.mode = mode
                status.lastSyncedAt = lastDate
                if !status.isSyncing {
                    switch mode {
                    case .nativeICloudContainer:
                        status.statusMessage = lastDate == nil
                            ? "Contenedor iCloud cifrado listo para sincronizar."
                            : "Copia cifrada AES-256-GCM sincronizada en iCloud."
                    case .linkedICloudDriveFolder(let name):
                        status.statusMessage = lastDate == nil
                            ? "Carpeta «\(name)» vinculada. Pulsa sincronizar para crear tu bóveda cifrada."
                            : "Bóveda cifrada AES-256-GCM activa en «\(name)»."
                    case .unconfigured:
                        status.statusMessage = "Vincula tu carpeta de iCloud Drive para activar la copia automática cifrada AES-256."
                    }
                }
                if self.cloudSyncStatus != status {
                    self.cloudSyncStatus = status
                }
                self.refreshDetailedStorageBreakdown()
            }
        }
    }

    // MARK: - Storage Health Breakdown, TTL Pruning, Orphan Photo Sweep & SQLite VACUUM

    func referencedMediaPhotoFilenames() -> Set<String> {
        var names = Set<String>()
        for list in mealsByDate.values {
            for meal in list {
                if let f = meal.photoFilename, !f.isEmpty {
                    names.insert((f as NSString).lastPathComponent)
                }
            }
        }
        for thread in coachThreads {
            for msg in thread.messages {
                if let f = msg.attachedPhotoFilename, !f.isEmpty {
                    names.insert((f as NSString).lastPathComponent)
                }
            }
        }
        for msg in coachMessages {
            if let f = msg.attachedPhotoFilename, !f.isEmpty {
                names.insert((f as NSString).lastPathComponent)
            }
        }
        return names
    }

    func refreshDetailedStorageBreakdown() {
        let sqlite = sqliteStore
        let refs = referencedMediaPhotoFilenames()
        let legacyURL = persistenceURL
        let includeMediaOnDisk = (customPersistenceURL == nil)
        persistenceQueue.async { [weak self] in
            let mealStats = includeMediaOnDisk
                ? MealPhotoStorage.storageUsage(referencedFilenames: refs)
                : (totalBytes: Int64(0), fileCount: 0, orphanCount: 0, orphanBytes: Int64(0))
            let avatarBytes = includeMediaOnDisk ? ProfilePhotoStorage.totalBytesOnDisk() : 0
            let bd = sqlite.detailedStorageBreakdown(
                mealPhotosBytes: mealStats.totalBytes,
                mealPhotosCount: mealStats.fileCount,
                orphanMealPhotosCount: mealStats.orphanCount,
                orphanMealPhotosBytes: mealStats.orphanBytes,
                profileAvatarsBytes: avatarBytes,
                legacyJsonURL: legacyURL
            )
            guard let weakTarget = self else { return }
            Task { @MainActor [weak weakTarget] in
                guard let self = weakTarget else { return }
                if self.storageBreakdown != bd {
                    self.storageBreakdown = bd
                }
            }
        }
    }

    private static func extractFirstIsoDay(in rawKey: String) -> String? {
        for token in rawKey.split(separator: "_") {
            if token.count == 10, AppFormatters.parseIsoDay(String(token)) != nil {
                return String(token)
            }
        }
        return nil
    }

    @discardableResult
    func pruneExpiredCaches(
        watchRawKeepDays: Int = 120,
        whoopKeepDays: Int = 90,
        aiCacheKeepDays: Int = 45,
        maxSectionCoachingEntries: Int = 60,
        maxWeeklyAiEntries: Int = 26,
        referenceDate: Date = Date()
    ) -> (prunedAi: Int, prunedWatchRaw: Int, prunedWhoop: Int) {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: referenceDate)

        // 1. Prune raw Watch intraday layers older than 120d (keeps `realHistory` daily summaries intact forever!)
        var prunedWatchRaw = 0
        if let watchCutoffDate = cal.date(byAdding: .day, value: -watchRawKeepDays, to: todayStart) {
            let watchCutoffIso = isoFormatter.string(from: watchCutoffDate)
            let oldWatchKeys = watchRawByDate.keys.filter { $0 < watchCutoffIso }
            if !oldWatchKeys.isEmpty {
                var updated = watchRawByDate
                for k in oldWatchKeys {
                    updated.removeValue(forKey: k)
                }
                watchRawByDate = updated
                prunedWatchRaw = oldWatchKeys.count
            }
        }

        // 2. Prune WHOOP 5-min sensor cache older than 90d
        var prunedWhoop = 0
        if !whoopSensorCacheByDate.isEmpty {
            var wCache = whoopSensorCacheByDate
            let before = wCache.count
            _ = DualSensorFusionEngine.pruneOldCache(&wCache, keepDays: whoopKeepDays, referenceDate: referenceDate)
            prunedWhoop = max(0, before - wCache.count)
            if prunedWhoop > 0 {
                whoopSensorCacheByDate = wCache
            }
        }

        // 3. Prune expired AI section coaching cache (> 45d or > maxSectionCoachingEntries)
        var prunedAi = 0
        if !sectionCoachingCache.isEmpty {
            let aiCutoffIso = cal.date(byAdding: .day, value: -aiCacheKeepDays, to: todayStart).map { isoFormatter.string(from: $0) } ?? ""
            var kept = sectionCoachingCache
            let expiredKeys = kept.keys.filter { k in
                guard let iso = Self.extractFirstIsoDay(in: k), !aiCutoffIso.isEmpty else { return false }
                return iso < aiCutoffIso
            }
            for k in expiredKeys {
                kept.removeValue(forKey: k)
                prunedAi += 1
            }
            if kept.count > maxSectionCoachingEntries {
                let sortedKeys = kept.keys.sorted { lhs, rhs in
                    (Self.extractFirstIsoDay(in: lhs) ?? "") > (Self.extractFirstIsoDay(in: rhs) ?? "")
                }
                for dropKey in sortedKeys.dropFirst(maxSectionCoachingEntries) {
                    kept.removeValue(forKey: dropKey)
                    prunedAi += 1
                }
            }
            if kept.count != sectionCoachingCache.count {
                sectionCoachingCache = kept
            }
        }

        // 4. Cap weekly AI insights cache to latest 26 weeks
        if weeklyAiInsightsCache.count > maxWeeklyAiEntries {
            let sortedWeekKeys = weeklyAiInsightsCache.keys.sorted { lhs, rhs in
                (Self.extractFirstIsoDay(in: lhs) ?? lhs) > (Self.extractFirstIsoDay(in: rhs) ?? rhs)
            }
            var kept = weeklyAiInsightsCache
            for dropKey in sortedWeekKeys.dropFirst(maxWeeklyAiEntries) {
                kept.removeValue(forKey: dropKey)
                prunedAi += 1
            }
            if kept.count != weeklyAiInsightsCache.count {
                weeklyAiInsightsCache = kept
            }
        }

        return (prunedAi, prunedWatchRaw, prunedWhoop)
    }

    func schedulePeriodicTTLPruneIfNeeded() {
        guard customPersistenceURL == nil else { return }
        let sqlite = sqliteStore
        let nowEpoch = Date().timeIntervalSince1970
        let sevenDays: TimeInterval = 7 * 86_400
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard let self, !Task.isCancelled else { return }
            let shouldPrune: Bool = await Task.detached(priority: .utility) {
                if let lastStr = sqlite.getSyncMetadata(key: "last_ttl_prune_epoch"),
                   let lastEp = Double(lastStr),
                   (nowEpoch - lastEp) < sevenDays {
                    return false
                }
                return true
            }.value
            guard shouldPrune, !Task.isCancelled else { return }
            // Hydrate older rows off-main before pruning (never blocks MainActor!)
            if let cutoff = self.pendingHistoricalHydrationCutoffIso {
                let bundle: SQLiteOlderRowsBundle = await Task.detached(priority: .utility) {
                    sqlite.loadOlderRows(beforeCutoffIso: cutoff)
                }.value
                if self.pendingHistoricalHydrationCutoffIso == cutoff {
                    self.mergeHydratedOlderRows(bundle)
                }
            }
            let res = self.pruneExpiredCaches()
            let stamped = String(Int64(Date().timeIntervalSince1970))
            Task.detached(priority: .utility) {
                sqlite.setSyncMetadata(key: "last_ttl_prune_epoch", value: stamped)
            }
            if res.prunedAi > 0 || res.prunedWatchRaw > 0 || res.prunedWhoop > 0 {
                self.persistState()
            }
        }
    }

    /// Runs full safe storage optimization: ensures complete history hydration, prunes expired caches & orphan media,
    /// commits changes to SQLite, runs WAL truncate + `VACUUM` + `PRAGMA optimize`, and updates the breakdown.
    @discardableResult
    func runStorageMaintenanceAndOptimization() async -> StorageMaintenanceReport {
        isRunningStorageMaintenance = true
        defer { isRunningStorageMaintenance = false }

        ensureFullHistoryHydratedSync()
        let beforeBytes = storageBreakdown.totalAppDataBytes > 0
            ? storageBreakdown.totalAppDataBytes
            : sqliteStore.stats().totalBytesOnDisk

        let pruneRes = pruneExpiredCaches()
        let includeMediaOnDisk = (customPersistenceURL == nil)
        let refs = referencedMediaPhotoFilenames()
        let activeAvatar = userProfile.profilePhotoPath

        let photoCleanup: (removedCount: Int, freedBytes: Int64) = includeMediaOnDisk
            ? await Task.detached(priority: .utility) {
                let m = MealPhotoStorage.pruneOrphanPhotos(referencedFilenames: refs)
                let a = ProfilePhotoStorage.pruneOrphanAvatars(keeping: activeAvatar)
                return (m.removedCount + a.removedCount, m.freedBytes + a.freedBytes)
            }.value
            : (0, 0)

        // Flush any pruned tables to SQLite synchronously before VACUUM
        persistState(immediate: true)

        let sqlite = sqliteStore
        let legacyURL = persistenceURL
        let (vacuumOk, freshStats, freshBreakdown): (Bool, SQLiteDatabaseStats, SQLiteStorageBreakdown) = await withCheckedContinuation { cont in
            persistenceQueue.async {
                let ok = sqlite.compactAndVacuum()
                sqlite.setSyncMetadata(key: "last_ttl_prune_epoch", value: String(Int64(Date().timeIntervalSince1970)))
                let stats = sqlite.stats()
                let mealStats = includeMediaOnDisk
                    ? MealPhotoStorage.storageUsage(referencedFilenames: refs)
                    : (totalBytes: Int64(0), fileCount: 0, orphanCount: 0, orphanBytes: Int64(0))
                let avatarBytes = includeMediaOnDisk ? ProfilePhotoStorage.totalBytesOnDisk() : 0
                let bd = sqlite.detailedStorageBreakdown(
                    mealPhotosBytes: mealStats.totalBytes,
                    mealPhotosCount: mealStats.fileCount,
                    orphanMealPhotosCount: mealStats.orphanCount,
                    orphanMealPhotosBytes: mealStats.orphanBytes,
                    profileAvatarsBytes: avatarBytes,
                    legacyJsonURL: legacyURL
                )
                cont.resume(returning: (ok, stats, bd))
            }
        }

        sqliteStats = freshStats
        storageBreakdown = freshBreakdown
        let afterBytes = freshBreakdown.totalAppDataBytes
        let freed = max(photoCleanup.freedBytes, max(0, beforeBytes - afterBytes))
        let report = StorageMaintenanceReport(
            freedBytes: freed,
            prunedAiCachesCount: pruneRes.prunedAi,
            prunedWatchRawDaysCount: pruneRes.prunedWatchRaw,
            prunedWhoopCacheDaysCount: pruneRes.prunedWhoop,
            removedOrphanPhotosCount: photoCleanup.removedCount,
            vacuumSucceeded: vacuumOk
        )
        lastStorageMaintenanceReport = report
        return report
    }

    @discardableResult
    func linkICloudDriveFolder(url: URL) -> Result<String, Error> {
        let res = ImprovingCloudBackupService.saveLinkedFolderBookmark(for: url)
        switch res {
        case .success(let folderName):
            refreshStorageAndCloudStatus()
            if ImprovingCloudBackupService.remoteVaultExistsOrIsUbiquitous() {
                restoreAndMergeFromEncryptedCloudNow()
                return .success("Carpeta «\(folderName)» vinculada · restaurando y fusionando bóveda existente.")
            } else {
                syncEncryptedCloudBackupNow(force: true)
                return .success("Carpeta «\(folderName)» vinculada con cifrado AES-256-GCM.")
            }
        case .failure(let err):
            cloudSyncStatus.statusMessage = "No se pudo vincular la carpeta: \(err.localizedDescription)"
            return .failure(err)
        }
    }

    func unlinkICloudDriveFolder() {
        ImprovingCloudBackupService.clearLinkedFolderBookmark()
        refreshStorageAndCloudStatus()
    }

    func scheduleAutoCloudBackupIfNeeded(force: Bool = false) {
        guard customPersistenceURL == nil else { return }
        // O(1) in-memory check avoids synchronous XPC `url(forUbiquityContainerIdentifier:)` on MainActor after every save!
        guard cloudSyncStatus.mode.isConfigured else { return }
        guard !cloudSyncStatus.isSyncing else { return }
        let now = Date().timeIntervalSince1970
        if !force && (now - lastCloudSyncUploadAt) < 300 {
            return
        }
        syncEncryptedCloudBackupNow(force: force)
    }

    func syncEncryptedCloudBackupNow(force: Bool = true) {
        guard ImprovingCloudBackupService.currentTransportMode().isConfigured else {
            refreshStorageAndCloudStatus()
            return
        }
        // Always perform a non-destructive download-and-merge when a remote vault already exists,
        // preventing a fresh or second device from ever silently overwriting years of remote history!
        if ImprovingCloudBackupService.remoteVaultExistsOrIsUbiquitous() {
            if !hasImportedOrPairedRealData && realHistory.isEmpty {
                restoreAndMergeFromEncryptedCloudNow()
                return
            }
            if cloudSyncStatus.isSyncing && !force { return }
            cloudSyncTask?.cancel()
            cloudSyncStatus.isSyncing = true
            cloudSyncStatus.statusMessage = "Fusionando y cifrando bóveda en iCloud..."
            let sqlite = sqliteStore
            let nowEpoch = Date().timeIntervalSince1970
            lastCloudSyncUploadAt = nowEpoch

            cloudSyncTask = Task { @MainActor [weak self] in
                let downloadRes: Result<PersistedSnapshot, Error> = await Task.detached(priority: .utility) {
                    ImprovingCloudBackupService.downloadEncryptedSnapshot()
                }.value
                guard let self, !Task.isCancelled else { return }

                let snapToUpload: PersistedSnapshot
                switch downloadRes {
                case .success(let remoteSnap):
                    // Capture fresh local snapshot AFTER download completes so concurrent writes are never lost
                    let freshLocal = self.buildPersistedSnapshot()
                    let merged = ImprovingCloudBackupService.mergeSnapshots(local: freshLocal, remote: remoteSnap)
                    // Only apply back to memory/SQLite if remote contributed new days/meals/threads
                    if merged.realHistory.count > freshLocal.realHistory.count
                        || merged.mealsByDate.values.reduce(0, { $0 + $1.count }) > freshLocal.mealsByDate.values.reduce(0, { $0 + $1.count })
                        || (merged.whoopSensorCacheByDate?.count ?? 0) > (freshLocal.whoopSensorCacheByDate?.count ?? 0)
                        || (merged.labReports?.count ?? 0) > (freshLocal.labReports?.count ?? 0) {
                        self.applyPersistedSnapshot(merged, fromDisk: false)
                        let rebuilt = self.buildPersistedSnapshot()
                        self.persistenceQueue.async {
                            if sqlite.replaceEntireDatabase(from: rebuilt) {
                                _ = sqlite.writeHotBackup()
                            }
                        }
                        self.markAllDomainsPersisted()
                        snapToUpload = rebuilt
                    } else {
                        snapToUpload = merged
                    }
                case .failure(ImprovingCloudBackupError.remoteVaultNotFound):
                    snapToUpload = self.buildPersistedSnapshot()
                case .failure(let err):
                    // NEVER blindly overwrite an existing remote vault we failed to read/decrypt (e.g. missing Keychain sync)!
                    self.cloudSyncStatus.isSyncing = false
                    self.cloudSyncStatus.statusMessage = "Sincronización pausada para proteger tu copia remota: \(err.localizedDescription)"
                    return
                }

                let uploadRes: Result<Int64, Error> = await Task.detached(priority: .utility) {
                    ImprovingCloudBackupService.uploadEncryptedSnapshot(snapToUpload)
                }.value
                guard !Task.isCancelled else { return }
                self.cloudSyncStatus.isSyncing = false
                switch uploadRes {
                case .success(let bytes):
                    let kb = String(format: "%.1f KB", Double(bytes) / 1024.0)
                    self.cloudSyncStatus.lastSyncedAt = ImprovingCloudBackupService.lastSyncedDate() ?? Date()
                    self.cloudSyncStatus.lastVaultSizeBytes = bytes
                    self.cloudSyncStatus.statusMessage = "Bóveda cifrada AES-256 sincronizada en iCloud (\(kb))."
                    self.persistenceQueue.async {
                        sqlite.setSyncMetadata(key: "icloud_last_upload_epoch", value: String(Int64(nowEpoch)))
                    }
                case .failure(let err):
                    self.cloudSyncStatus.statusMessage = "Error iCloud: \(err.localizedDescription)"
                }
            }
            return
        }
        if cloudSyncStatus.isSyncing && !force { return }
        cloudSyncTask?.cancel()
        cloudSyncStatus.isSyncing = true
        cloudSyncStatus.statusMessage = "Cifrando y sincronizando bóveda en iCloud..."
        let snap = buildPersistedSnapshot()
        let sqlite = sqliteStore
        let nowEpoch = Date().timeIntervalSince1970
        lastCloudSyncUploadAt = nowEpoch

        cloudSyncTask = Task { @MainActor [weak self] in
            let uploadRes: Result<Int64, Error> = await Task.detached(priority: .utility) {
                ImprovingCloudBackupService.uploadEncryptedSnapshot(snap)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.cloudSyncStatus.isSyncing = false
            switch uploadRes {
            case .success(let bytes):
                let kb = String(format: "%.1f KB", Double(bytes) / 1024.0)
                self.cloudSyncStatus.lastSyncedAt = ImprovingCloudBackupService.lastSyncedDate() ?? Date()
                self.cloudSyncStatus.lastVaultSizeBytes = bytes
                self.cloudSyncStatus.statusMessage = "Bóveda cifrada AES-256 guardada en iCloud (\(kb))."
                self.persistenceQueue.async {
                    sqlite.setSyncMetadata(key: "icloud_last_upload_epoch", value: String(Int64(nowEpoch)))
                }
            case .failure(let err):
                self.cloudSyncStatus.statusMessage = "Error iCloud: \(err.localizedDescription)"
            }
        }
    }

    func restoreAndMergeFromEncryptedCloudNow(completion: ((Result<String, Error>) -> Void)? = nil) {
        guard ImprovingCloudBackupService.currentTransportMode().isConfigured else {
            let err = ImprovingCloudBackupError.cloudUnavailable
            cloudSyncStatus.statusMessage = err.localizedDescription
            completion?(.failure(err))
            return
        }
        cloudSyncTask?.cancel()
        cloudSyncStatus.isSyncing = true
        cloudSyncStatus.statusMessage = "Descargando y descifrando copia desde iCloud..."
        let sqlite = sqliteStore

        cloudSyncTask = Task { @MainActor [weak self] in
            let downloadRes: Result<PersistedSnapshot, Error> = await Task.detached(priority: .utility) {
                ImprovingCloudBackupService.downloadEncryptedSnapshot()
            }.value
            guard let self, !Task.isCancelled else { return }
            switch downloadRes {
            case .success(let remoteSnap):
                // Capture fresh local snapshot AFTER download completes so concurrent BLE/meal/journal mutations are preserved!
                let freshLocalSnap = self.buildPersistedSnapshot()
                let preferRemotePrefs = freshLocalSnap.realHistory.isEmpty && freshLocalSnap.mealsByDate.isEmpty
                let merged = ImprovingCloudBackupService.mergeSnapshots(
                    local: freshLocalSnap,
                    remote: remoteSnap,
                    preferRemoteSettings: preferRemotePrefs
                )
                self.applyPersistedSnapshot(merged, fromDisk: false)
                let finalSnap = self.buildPersistedSnapshot()
                let bioRev = self.biometricsRevision
                let coachRev = self.coachRevision
                let whoopRev = self.whoopCacheRevision
                let watchRawRev = self.watchRawRevision
                let mealRev = self.mealsRevision
                let jRev = self.journalRevision
                let bioKeys = Set(self.realHistory.keys)
                let whoopKeys = Set(self.whoopSensorCacheByDate.keys)
                let watchKeys = Set(self.watchRawByDate.keys)
                let mealKeys = Set(self.mealsByDate.keys)
                let jKeys = self.allCurrentJournalDates()

                self.pendingPersistWorkItem?.cancel()
                self.pendingPersistWorkItem = nil
                let dbOk: Bool = await withCheckedContinuation { continuation in
                    self.persistenceQueue.async {
                        let ok = sqlite.replaceEntireDatabase(from: finalSnap)
                        if ok { _ = sqlite.writeHotBackup() }
                        continuation.resume(returning: ok)
                    }
                }
                guard !Task.isCancelled else { return }
                await Task.detached(priority: .utility) {
                    _ = ImprovingCloudBackupService.uploadEncryptedSnapshot(finalSnap)
                }.value
                guard !Task.isCancelled else { return }
                if dbOk {
                    if self.biometricsRevision == bioRev { self.persistedBiometricsRevision = bioRev; self.previousRealHistoryKeys = bioKeys }
                    if self.coachRevision == coachRev { self.persistedCoachRevision = coachRev }
                    if self.whoopCacheRevision == whoopRev { self.persistedWhoopCacheRevision = whoopRev; self.previousWhoopCacheKeys = whoopKeys }
                    if self.watchRawRevision == watchRawRev { self.persistedWatchRawRevision = watchRawRev; self.previousWatchRawKeys = watchKeys }
                    if self.mealsRevision == mealRev { self.persistedMealsRevision = mealRev; self.previousMealKeys = mealKeys }
                    if self.journalRevision == jRev { self.persistedJournalRevision = jRev; self.previousJournalKeys = jKeys }
                }
                if self.biometricsRevision != self.persistedBiometricsRevision
                    || self.coachRevision != self.persistedCoachRevision
                    || self.whoopCacheRevision != self.persistedWhoopCacheRevision
                    || self.watchRawRevision != self.persistedWatchRawRevision
                    || self.mealsRevision != self.persistedMealsRevision
                    || self.journalRevision != self.persistedJournalRevision {
                    self.persistState(immediate: false)
                }
                self.whoopBleReader.resetSyncWatermarks()
                self.refreshStorageAndCloudStatus()
                self.refreshSmartNotificationSchedules(promptPermission: false)
                self.publishWidgetSnapshot(triggerReload: true, forceReload: true)
                let msg = "Fusión sin conflictos completada: \(self.realHistory.count) días biométricos, \(self.whoopSensorCacheByDate.count) días WHOOP y \(self.mealsByDate.values.reduce(0) { $0 + $1.count }) comidas."
                self.cloudSyncStatus.isSyncing = false
                self.cloudSyncStatus.statusMessage = msg
                completion?(.success(msg))
            case .failure(let err):
                self.cloudSyncStatus.isSyncing = false
                self.cloudSyncStatus.statusMessage = err.localizedDescription
                completion?(.failure(err))
            }
        }
    }

    func loadPersistedState() {
        let fm = FileManager.default
        let primaryURL = persistenceURL
        let bakURL = primaryURL.appendingPathExtension("bak")
        let dbURL = sqliteStore.dbURL
        let dbBakURL = ImprovingSQLiteStore.sqliteBackupURL(for: dbURL)

        // Load API key & private calendar ICS bearer URL from Keychain first
        if customPersistenceURL == nil, let kcKey = KeychainSecretStore.loadString(account: Self.geminiKeychainAccount), !kcKey.isEmpty {
            geminiApiKey = kcKey
        }
        if customPersistenceURL == nil, let kcIcs = KeychainSecretStore.loadString(account: Self.calendarIcsKeychainAccount), !kcIcs.isEmpty {
            googleCalendarIcsUrl = kcIcs
        }

        // 1. Primary Native SQLite3 WAL Database
        // On live app launch (`customPersistenceURL == nil`), use 2-phase hydration:
        // Phase 1 loads core settings + last 100 days immediately (instant cold start!),
        // Phase 2 streams older historical archives off the main thread right after first paint.
        if customPersistenceURL == nil {
            let cutoffDate = Calendar.current.date(byAdding: .day, value: -100, to: Calendar.current.startOfDay(for: Date())) ?? Date()
            let cutoffIso = isoFormatter.string(from: cutoffDate)
            if let recent = sqliteStore.loadRecentSnapshot(cutoffIso: cutoffIso) {
                let sqliteSnap = recent.snapshot
                let bioDaysBefore = sqliteSnap.realHistory.values.compactMap { $0.hrvMs != nil ? $0.dateIso : nil }.count
                applyPersistedSnapshot(sqliteSnap, fromDisk: true)
                if recent.olderRowsCount > 0 {
                    pendingHistoricalHydrationCutoffIso = cutoffIso
                    isHydratingHistoricalArchive = true
                    scheduleBackgroundHistoricalHydration(cutoffIso: cutoffIso)
                }
                if !whoopSensorCacheByDate.isEmpty {
                    let recheck = whoopSensorCacheByDate.keys.contains { iso in
                        (whoopSensorCacheByDate[iso]?.binsByMinute.count ?? 0) > 12 && realHistory[iso]?.hrvMs == nil
                    }
                    if recheck || bioDaysBefore < whoopSensorCacheByDate.count {
                        // Never block didFinishLaunchingWithOptions on cold launch (prevents iOS 0x8badf00d watchdog kill!)
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: 250_000_000)
                            self?.reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: false)
                        }
                    }
                }
                refreshStorageAndCloudStatus()
                schedulePeriodicTTLPruneIfNeeded()
                // Scrub any legacy plaintext v3 JSON files (which could still hold old Gemini keys) once SQLite v4 is live
                if sqliteStore.getSyncMetadata(key: "migrated_from_v3_json") != nil {
                    removeLegacyPlaintextV3Files(primaryURL: primaryURL)
                }
                return
            }
        } else if let sqliteSnap = sqliteStore.loadFullSnapshot() {
            let bioDaysBefore = sqliteSnap.realHistory.values.compactMap { $0.hrvMs != nil ? $0.dateIso : nil }.count
            applyPersistedSnapshot(sqliteSnap, fromDisk: true)
            if !whoopSensorCacheByDate.isEmpty {
                let recheck = whoopSensorCacheByDate.keys.contains { iso in
                    (whoopSensorCacheByDate[iso]?.binsByMinute.count ?? 0) > 12 && realHistory[iso]?.hrvMs == nil
                }
                if recheck || bioDaysBefore < whoopSensorCacheByDate.count {
                    reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: false)
                }
            }
            refreshStorageAndCloudStatus()
            return
        }

        // 2. SQLite corruption detection & automatic rolling `.sqlite.bak` recovery
        let dbSize = (try? fm.attributesOfItem(atPath: dbURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        if dbSize > 0 && fm.fileExists(atPath: dbBakURL.path) {
            if sqliteStore.attemptCorruptDatabaseRecovery(),
               let recoveredSnap = sqliteStore.loadFullSnapshot() {
                applyPersistedSnapshot(recoveredSnap, fromDisk: true)
                whoopBleReader.resetSyncWatermarks()
                persistenceRecoveryNotice = "Se detectó una base de datos SQLite dañada y se restauró automáticamente tu última copia de seguridad local (.bak)."
                refreshStorageAndCloudStatus()
                return
            }
        }

        // 3. One-time zero-data-loss auto-migration from legacy v3 JSON (+ partitioned siblings & `.bak`) into SQLite WAL!
        if fm.fileExists(atPath: primaryURL.path) {
            do {
                let data = try Data(contentsOf: primaryURL)
                if var snap = try? JSONDecoder().decode(PersistedSnapshot.self, from: data) {
                    hydratePartitionedDomains(into: &snap, primaryURL: primaryURL)
                    applyPersistedSnapshot(snap, fromDisk: true)
                    let migratedSnap = buildPersistedSnapshot()
                    let replaced = sqliteStore.replaceEntireDatabase(from: migratedSnap)
                    if replaced {
                        sqliteStore.setSyncMetadata(key: "migrated_from_v3_json", value: String(Int64(Date().timeIntervalSince1970)))
                        _ = sqliteStore.writeHotBackup()
                        removeLegacyPlaintextV3Files(primaryURL: primaryURL)
                    }
                    markAllDomainsPersisted()
                    refreshStorageAndCloudStatus()
                    return
                }
                // Legacy primary JSON was readable on disk but failed decoding -> truly corrupted! Quarantine cleanly.
                let corruptURL = primaryURL.deletingLastPathComponent()
                    .appendingPathComponent("improving_store_corrupt_\(Int(Date().timeIntervalSince1970)).json")
                try? fm.copyItem(at: primaryURL, to: corruptURL)
            } catch {
                // File exists but is temporarily unreadable (e.g. device locked before first unlock) — NEVER quarantine as corrupt!
                if let bakData = try? Data(contentsOf: bakURL),
                   var bakSnap = try? JSONDecoder().decode(PersistedSnapshot.self, from: bakData) {
                    hydratePartitionedDomains(into: &bakSnap, primaryURL: primaryURL)
                    applyPersistedSnapshot(bakSnap, fromDisk: true)
                }
                refreshStorageAndCloudStatus()
                return
            }

            if let bakData = try? Data(contentsOf: bakURL),
               var bakSnap = try? JSONDecoder().decode(PersistedSnapshot.self, from: bakData) {
                hydratePartitionedDomains(into: &bakSnap, primaryURL: primaryURL)
                applyPersistedSnapshot(bakSnap, fromDisk: true)
                whoopBleReader.resetSyncWatermarks()
                _ = sqliteStore.replaceEntireDatabase(from: buildPersistedSnapshot())
                _ = sqliteStore.writeHotBackup()
                markAllDomainsPersisted()
                persistenceRecoveryNotice = "Se detectó un archivo dañado y se restauró automáticamente tu última copia de seguridad local (.bak)."
                refreshStorageAndCloudStatus()
                return
            }
            persistenceRecoveryNotice = "No se pudo leer el archivo de datos local; se guardó una copia en cuarentena para evitar pérdida definitiva."
        } else if let bakData = try? Data(contentsOf: bakURL),
                  var bakSnap = try? JSONDecoder().decode(PersistedSnapshot.self, from: bakData) {
            hydratePartitionedDomains(into: &bakSnap, primaryURL: primaryURL)
            applyPersistedSnapshot(bakSnap, fromDisk: true)
            whoopBleReader.resetSyncWatermarks()
            _ = sqliteStore.replaceEntireDatabase(from: buildPersistedSnapshot())
            _ = sqliteStore.writeHotBackup()
            markAllDomainsPersisted()
            persistenceRecoveryNotice = "Se restauró tu historial desde la copia de seguridad local (.bak)."
        }
        refreshStorageAndCloudStatus()
    }

    private func removeLegacyPlaintextV3Files(primaryURL: URL) {
        let fm = FileManager.default
        let legacyCandidates = [
            primaryURL,
            primaryURL.appendingPathExtension("bak"),
            Self.companionURL(for: primaryURL, suffix: "biometrics"),
            Self.companionURL(for: primaryURL, suffix: "biometrics").appendingPathExtension("bak"),
            Self.companionURL(for: primaryURL, suffix: "coach"),
            Self.companionURL(for: primaryURL, suffix: "coach").appendingPathExtension("bak"),
            Self.companionURL(for: primaryURL, suffix: "whoopcache"),
            Self.companionURL(for: primaryURL, suffix: "whoopcache").appendingPathExtension("bak")
        ]
        for fileURL in legacyCandidates where fm.fileExists(atPath: fileURL.path) {
            try? fm.removeItem(at: fileURL)
        }
    }

    func hydratePartitionedDomains(into snap: inout PersistedSnapshot, primaryURL: URL) {
        let bioURL = Self.companionURL(for: primaryURL, suffix: "biometrics")
        if let partBio = Self.loadProtectedOrBackup([String: RealBiometricDaySummary].self, from: bioURL), !partBio.isEmpty {
            // Merge partitioned biometrics on top of any legacy embedded entries
            for (k, v) in partBio { snap.realHistory[k] = v }
        }
        let coachURL = Self.companionURL(for: primaryURL, suffix: "coach")
        if let partCoach = Self.loadProtectedOrBackup([CoachChatThread].self, from: coachURL), !partCoach.isEmpty {
            snap.coachThreads = partCoach
        }
        let whoopURL = Self.companionURL(for: primaryURL, suffix: "whoopcache")
        if let partWhoop = Self.loadProtectedOrBackup([String: WhoopBleDailySensorCache].self, from: whoopURL), !partWhoop.isEmpty {
            var mergedCache = snap.whoopSensorCacheByDate ?? [:]
            for (k, v) in partWhoop { mergedCache[k] = v }
            snap.whoopSensorCacheByDate = mergedCache
        }
    }

    func applyPersistedSnapshot(_ snap: PersistedSnapshot, fromDisk: Bool = false) {
        if fromDisk {
            isRestoringPersistedState = true
        }
        userProfile = snap.userProfile
        // One-time migration: older builds bypassed onboarding (`profileSetupVersion == 0`), so present the
        // high-craft motion graphics onboarding & profile setup once while preserving 100% of stored realHistory!
        if userProfile.profileSetupVersion < 2 {
            userProfile.onboardingCompleted = false
        }
        BevelColors.isDarkMode = snap.isDarkMode
        isDarkModeActive = snap.isDarkMode
        hasImportedOrPairedRealData = snap.hasImportedOrPairedRealData
        // Sanitize persisted history on launch: purge any stale or sub-primary (< 120 min) Sleep / Recovery scores
        // that may have been cached by earlier builds or pre-sleep madrugada syncs!
        var cleanedHistory = snap.realHistory
        var didSanitizeSleepGate = false
        for (iso, rawDay) in cleanedHistory where !rawDay.hasRecordedSleep {
            var day = rawDay
            if day.asleepMinutes != nil || day.sleepPct != nil || day.sleepPerformancePct != nil || day.recoveryPct != nil || day.sleepSession != nil {
                day.asleepMinutes = nil
                day.inBedMinutes = nil
                day.deepMinutes = nil
                day.remMinutes = nil
                day.coreMinutes = nil
                day.awakeMinutes = nil
                day.sleepPct = nil
                day.sleepPerformancePct = nil
                day.sleepDebtMinutes = nil
                day.sleepSession = nil
                day.recoveryPct = nil
                cleanedHistory[iso] = day
                didSanitizeSleepGate = true
            }
        }
        realHistory = cleanedHistory
        if fromDisk && didSanitizeSleepGate {
            biometricsRevision &+= 1
        }
        journalCheckinsByDate = snap.journalCheckins
        journalMoodByDate = snap.journalMoodByDate

        // Migrate legacy plaintext API key from JSON -> Keychain cleanly once
        let legacyKey = snap.geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if customPersistenceURL == nil {
            if geminiApiKey.isEmpty && !legacyKey.isEmpty {
                geminiApiKey = legacyKey
                KeychainSecretStore.saveString(legacyKey, account: Self.geminiKeychainAccount)
            }
        } else if !legacyKey.isEmpty {
            geminiApiKey = legacyKey
        }
        if let cloudOn = snap.cloudAIEnabled { cloudAIEnabled = cloudOn }
        if let engine = snap.coachAIEngine {
            coachAIEngine = engine.resolvedForCurrentBuild
        } else if !AppDistributionChannel.supportsCloudGemini {
            coachAIEngine = .appleIntelligence
        }
        if let keylessOn = snap.allowKeylessAIFallback { allowKeylessAIFallback = keylessOn }
        if let redactOn = snap.redactPIIFromAI { redactPIIFromAI = redactOn }
        if let hkPrev = snap.healthKitPreviouslyAuthorized { healthKitPreviouslyAuthorized = hkPrev }
        if let naps = snap.napMinutesByDate { napMinutesByDate = naps } else if !fromDisk { napMinutesByDate = [:] }
        if let jQuants = snap.journalQuantitiesByDate { journalQuantitiesByDate = jQuants } else if !fromDisk { journalQuantitiesByDate = [:] }
        if let cMem = snap.coachMemoryNotes { coachMemoryNotes = cMem } else if !fromDisk { coachMemoryNotes = [] }
        if let structuredMems = snap.coachMemories, !structuredMems.isEmpty {
            coachMemories = structuredMems
            coachMemoryNotes = structuredMems.filter { !$0.isArchived && !$0.isExpired() }.map(\.content)
        } else if !coachMemoryNotes.isEmpty {
            // One-time lossless migration from legacy `[String]` notes -> categorized `CoachMemoryRecord`
            let nowEp = Date().timeIntervalSince1970
            coachMemories = coachMemoryNotes.map { note in
                CoachMemoryRecord(
                    content: note,
                    category: Self.inferCoachMemoryCategory(for: note),
                    importance: .high,
                    origin: .userManual,
                    createdAtEpoch: nowEp,
                    updatedAtEpoch: nowEp
                )
            }
        } else if !fromDisk {
            coachMemories = []
        }
        if let eps = snap.coachEpisodes { coachEpisodes = eps } else if !fromDisk { coachEpisodes = [] }
        if let autoMem = snap.coachAutoMemoryMode { coachAutoMemoryMode = autoMem }
        if let calVer = snap.physiologyCalibrationVersion { physiologyCalibrationVersion = calVer }
        if let wr = snap.watchRawByDate, !wr.isEmpty {
            watchRawByDate = wr
        } else if !realHistory.isEmpty {
            // Seed WatchRaw layer from existing Watch-owned days so offline mode switching & M3 calibration are lossless
            var seeded: [String: WatchRawDaySnapshot] = [:]
            for (iso, day) in realHistory {
                if let raw = WatchRawDaySnapshot.seedFromLegacyDay(day) {
                    seeded[iso] = raw
                }
            }
            watchRawByDate = seeded
        } else if !fromDisk {
            watchRawByDate = [:]
        }
        if let gMode = snap.globalGoalMode { globalGoalMode = gMode }
        if let nRecs = snap.nutritionRecipes { nutritionRecipes = nRecs } else if !fromDisk { nutritionRecipes = [] }
        if let cSet = snap.cycleTrackingSettings { cycleTrackingSettings = cSet }
        if let dMode = snap.autoDeloadModeActive { autoDeloadModeActive = dMode }
        if let wCity = snap.weatherCityName { weatherCityName = wCity }
        if let wSnap = snap.weatherSnapshot { weatherSnapshot = wSnap } else if !fromDisk { weatherSnapshot = nil }
        if let cTone = snap.coachPersonalityTone { coachPersonalityTone = cTone }
        if let cDet = snap.coachDetailLevel { coachDetailLevel = cDet }
        if let arch = snap.archivedAiInsights { archivedAiInsights = arch } else if !fromDisk { archivedAiInsights = [] }
        if let dynNut = snap.dynamicStrainNutritionEnabled { dynamicStrainNutritionEnabled = dynNut }
        if let gPlan = snap.activeGoalEventPlan { activeGoalEventPlan = gPlan } else if !fromDisk { activeGoalEventPlan = nil }
        if let vAuto = snap.voiceReadoutAutoEnabled { voiceReadoutAutoEnabled = vAuto }
        if let hideMsgs = snap.hideAiMessages { hideAiMessages = hideMsgs } else if !fromDisk { hideAiMessages = false }
        if let bioLock = snap.biometricAppLockEnabled { biometricAppLockEnabled = bioLock } else if !fromDisk { biometricAppLockEnabled = false }
        if let blurBg = snap.privacyBlurOnBackgroundEnabled { privacyBlurOnBackgroundEnabled = blurBg } else if !fromDisk { privacyBlurOnBackgroundEnabled = true }
        if customPersistenceURL == nil {
            AppBiometricLockManager.shared.syncFromStore(
                biometricEnabled: biometricAppLockEnabled,
                privacyBlurEnabled: privacyBlurOnBackgroundEnabled
            )
        }
        if let hrvMethod = snap.hrvCalculationMethod { hrvCalculationMethod = hrvMethod }
        if let mindful = snap.useMindfulMorningHrv { useMindfulMorningHrv = mindful }
        if let fMode = snap.dualSensorFusionMode { dualSensorFusionMode = fMode }
        if let autoSwitch = snap.autoSensorModeSwitchingEnabled { autoSensorModeSwitchingEnabled = autoSwitch }
        if let dismissed = snap.dismissedCoachingSlotKeys {
            let cutoffIso = isoFormatter.string(from: Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date())
            dismissedCoachingSlotKeys = Self.pruneDismissedCoachingSlotKeys(Set(dismissed), cutoffIso: cutoffIso)
        }
        if let calEnabled = snap.calendarSyncEnabled { calendarSyncEnabled = calEnabled }
        if let calPrivacy = snap.calendarPrivacyMode { calendarPrivacyMode = calPrivacy }
        if let calIds = snap.selectedCalendarIds { selectedCalendarIds = Set(calIds) } else if !fromDisk { selectedCalendarIds = [] }
        let legacyIcs = (snap.googleCalendarIcsUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if customPersistenceURL == nil {
            if googleCalendarIcsUrl.isEmpty && !legacyIcs.isEmpty {
                googleCalendarIcsUrl = legacyIcs
                KeychainSecretStore.saveString(legacyIcs, account: Self.calendarIcsKeychainAccount)
            }
        } else if !legacyIcs.isEmpty {
            googleCalendarIcsUrl = legacyIcs
        } else if !fromDisk {
            googleCalendarIcsUrl = ""
        }
        if let calWrites = snap.calendarAllowCoachWrites { calendarAllowCoachWrites = calWrites }
        if let calSnap = snap.calendarContextSnapshot { calendarContextSnapshot = calSnap } else if !fromDisk { calendarContextSnapshot = nil }
        if let delIds = snap.deletedWorkoutIds { deletedWorkoutIds = Set(delIds) } else if !fromDisk { deletedWorkoutIds = [] }
        if let delEx = snap.deletedWorkoutExclusions {
            deletedWorkoutExclusions = Dictionary(delEx.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        } else if !fromDisk {
            deletedWorkoutExclusions = [:]
        }
        if let calEmpty = snap.calendarSelectionExplicitlyEmpty { calendarSelectionExplicitlyEmpty = calEmpty } else if !fromDisk { calendarSelectionExplicitlyEmpty = false }
        if calendarSyncEnabled {
            CalendarContextService.shared.startObservingChanges { [weak self] in
                guard let self else { return }
                Task { await self.refreshCalendarContext(force: true) }
            }
        }
        if let wModelRaw = snap.preferredWhoopModelRaw, let wModel = WhoopModel(rawValue: wModelRaw) {
            preferredWhoopModel = wModel
            whoopDeviceName = wModel.displayName
        }
        if let bHr = snap.whoopBroadcastHrEnabled { whoopBroadcastHrEnabled = bHr }
        if let wAlarm = snap.whoopFirmwareAlarmSyncEnabled { whoopFirmwareAlarmSyncEnabled = wAlarm }
        if let wHaptics = snap.whoopWorkoutHapticsEnabled { whoopWorkoutHapticsEnabled = wHaptics }
        if let dlmoH = snap.whoopCircadianDlmoHapticEnabled { whoopCircadianDlmoHapticEnabled = dlmoH }
        if let placeMode = snap.whoopWearPlacementMode { whoopWearPlacementMode = placeMode }
        if let autoPlace = snap.whoopAutoDetectedPlacement { whoopAutoDetectedPlacement = autoPlace }
        if let vagalRpm = snap.personalVagalResonanceRpm { personalVagalResonanceRpm = vagalRpm } else if !fromDisk { personalVagalResonanceRpm = nil }
        if let orthoHist = snap.orthostaticTestHistory { orthostaticTestHistory = Array(orthoHist.prefix(30)) } else if !fromDisk { orthostaticTestHistory = [] }
        if var wCache = snap.whoopSensorCacheByDate {
            _ = DualSensorFusionEngine.pruneOldCache(&wCache, keepDays: 90)
            whoopSensorCacheByDate = wCache
            liveBleTelemetry.cachedDaysCount = wCache.count
        } else if !fromDisk {
            whoopSensorCacheByDate = [:]
            liveBleTelemetry.cachedDaysCount = 0
        }

        // Automatically migrate retired Gemini 2.0 / 2.5-flash-lite defaults to live Auto-Discovery ("auto")
        if snap.selectedGeminiModel == "gemini-2.5-flash-lite" || snap.selectedGeminiModel == "gemini-2.0-flash" || snap.selectedGeminiModel.isEmpty {
            selectedGeminiModel = "auto"
        } else {
            selectedGeminiModel = snap.selectedGeminiModel
        }
        mealsByDate = snap.mealsByDate
        hydrationGlassesByDate = snap.hydrationGlassesByDate
        smartAlarmEnabled = snap.smartAlarmEnabled
        wakeOffsetMinutes = snap.wakeOffsetMinutes
        sleepGoalPct = snap.sleepGoalPct
        if !snap.visibleTabs.isEmpty {
            visibleTabs = Set(snap.visibleTabs)
            let amigosMigrationKey = "improving_v1170_enable_amigos_tab"
            if customPersistenceURL == nil && !UserDefaults.standard.bool(forKey: amigosMigrationKey) {
                visibleTabs.insert(.amigos)
                UserDefaults.standard.set(true, forKey: amigosMigrationKey)
            }
        }
        if let cached = snap.sectionCoachingCache { sectionCoachingCache = cached } else if !fromDisk { sectionCoachingCache = [:] }
        if let sigs = snap.processedAutoSyncSignatures {
            processedAutoSyncSignaturesOrder = sigs
            processedAutoSyncSignatures = Set(sigs)
        }
        if let status = snap.lastAutoSyncStatus, !status.isEmpty { autoSyncStatusText = status }
        if let sName = snap.shortcutSyncName, !sName.isEmpty {
            // Migrate legacy two-shortcut names cleanly to the single unified `Sync Improving` master shortcut
            if sName == "Sync Improving (Automático)" || sName == "Sync Improving (1 Toque)" {
                shortcutSyncName = "Sync Improving"
            } else {
                shortcutSyncName = sName
            }
        }
        if let autoRun = snap.autoRunShortcutOnOpen { autoRunShortcutOnOpen = autoRun }
        if let routines = snap.workoutRoutines { workoutRoutines = routines } else if !fromDisk { workoutRoutines = [] }
        if let logs = snap.strengthLogs { strengthLogs = logs } else if !fromDisk { strengthLogs = [] }
        if let manualNut = snap.manualNutrientsByDate { manualNutrientsByDate = manualNut } else if !fromDisk { manualNutrientsByDate = [:] }
        if let hiddenIds = snap.hiddenJournalHabitIds { hiddenJournalHabitIds = Set(hiddenIds) } else if !fromDisk { hiddenJournalHabitIds = [] }
        if let extraIds = snap.enabledExtraJournalHabitIds { enabledExtraJournalHabitIds = Set(extraIds) } else if !fromDisk { enabledExtraJournalHabitIds = [] }
        if let customHabits = snap.customJournalHabits { customJournalHabits = customHabits } else if !fromDisk { customJournalHabits = [] }
        if let notes = snap.journalNotesByDate { journalNotesByDate = notes } else if !fromDisk { journalNotesByDate = [:] }
        if let evTimes = snap.journalEventTimesByDate { journalEventTimesByDate = evTimes } else if !fromDisk { journalEventTimesByDate = [:] }
        if let notifCfg = snap.notificationSettings { notificationSettings = notifCfg }
        if let library = snap.savedFoodsLibrary { savedFoodsLibrary = library } else if !fromDisk { savedFoodsLibrary = [] }
        if let nutGoals = snap.customNutritionGoals { customNutritionGoals = nutGoals } else if !fromDisk { customNutritionGoals = CustomNutritionGoals() }
        if let layout = snap.homeLayout { homeLayout = layout }
        if let threads = snap.coachThreads {
            coachThreads = threads
            if let activeId = snap.activeCoachThreadId,
               let activeThread = threads.first(where: { $0.id == activeId }) {
                activeCoachThreadId = activeId
                coachMessages = activeThread.messages
            } else if let first = threads.first {
                activeCoachThreadId = first.id
                coachMessages = first.messages
            } else if !fromDisk {
                activeCoachThreadId = nil
                coachMessages = []
            }
        } else if !fromDisk {
            coachThreads = []
            activeCoachThreadId = nil
            coachMessages = []
        }
        if let labs = snap.labReports { labReports = labs } else if !fromDisk { labReports = [] }
        if let wkCache = snap.weeklyAiInsightsCache { weeklyAiInsightsCache = wkCache } else if !fromDisk { weeklyAiInsightsCache = [:] }
        if fromDisk {
            isRestoringPersistedState = false
            previousRealHistoryKeys = Set(realHistory.keys)
            previousWhoopCacheKeys = Set(whoopSensorCacheByDate.keys)
            previousWatchRawKeys = Set(watchRawByDate.keys)
            previousMealKeys = Set(mealsByDate.keys)
            previousJournalKeys = allCurrentJournalDates()
            lastPersistedRealHistory = realHistory
            lastPersistedWhoopCache = whoopSensorCacheByDate
            lastPersistedWatchRaw = watchRawByDate
            lastPersistedMealsByDate = mealsByDate
            lastPersistedJournalRecords = buildCurrentJournalDayRecords()
            if !didSanitizeSleepGate {
                persistedBiometricsRevision = biometricsRevision
            }
            persistedCoachRevision = coachRevision
            persistedWhoopCacheRevision = whoopCacheRevision
            persistedWatchRawRevision = watchRawRevision
            persistedMealsRevision = mealsRevision
            persistedJournalRevision = journalRevision
            persistedStrengthLogsRevision = strengthLogsRevision
            persistedLabReportsRevision = labReportsRevision
            persistedSavedFoodsRevision = savedFoodsRevision
            persistedAiCachesRevision = aiCachesRevision
        }

        // One-time self-healing deduplication of any pre-existing overlapping Helio/HealthKit workouts in `watchRawByDate` & `realHistory`
        for (iso, raw) in watchRawByDate where raw.workouts.count >= 2 {
            let deduped = WatchRawDaySnapshot.deduplicateWorkouts(raw.workouts)
            if deduped.count != raw.workouts.count {
                var cleanRaw = raw
                cleanRaw.workouts = deduped
                watchRawByDate[iso] = cleanRaw
            }
        }

        // One-time self-healing migration for days corrupted by the v1 3-decimal kcal multiplier (>6,000 kcal -> 100% strain)
        var sanitizedCorruptStrain = false
        for (iso, day) in realHistory {
            var clean = day
            var mutated = false
            if clean.workouts.count >= 2 {
                let deduped = WatchRawDaySnapshot.deduplicateWorkouts(clean.workouts)
                if deduped.count != clean.workouts.count {
                    clean.workouts = deduped
                    mutated = true
                }
            }
            if let k = clean.activeKcal, k > 6_000 {
                clean.activeKcal = nil
                clean.strainPct = nil
                clean.strain21 = nil
                mutated = true
                sanitizedCorruptStrain = true
            }
            // Strictly enforce real-sleep gating on ALL persisted days: never keep sleep score or recovery without real recorded sleep!
            if !clean.hasRecordedSleep && (clean.recoveryPct != nil || clean.sleepPct != nil || clean.sleepDebtMinutes != nil) {
                clean.recoveryPct = nil
                clean.sleepPct = nil
                clean.sleepDebtMinutes = nil
                mutated = true
            }
            if mutated {
                realHistory[iso] = clean
            }
        }
        if sanitizedCorruptStrain {
            processedAutoSyncSignatures.removeAll()
        }

        // Self-healing migration for nights affected by Apple Watch Low Power Mode (under-charged Body Battery
        // or missing Recovery % despite real recorded sleep): gated once per calibration version so genuine
        // high-stress low-gain nights NEVER re-run a synchronous recompute on every cold launch!
        let lowPowerHealKey = "improving_lp_energy_heal_v\(Self.currentPhysiologyCalibrationVersion)"
        let alreadyHealedThisVersion = (customPersistenceURL == nil) && UserDefaults.standard.bool(forKey: lowPowerHealKey)
        let needsLowPowerEnergyHeal = !alreadyHealedThisVersion && realHistory.values.contains { day in
            guard let asleep = day.asleepMinutes, asleep >= 180 else { return false }
            if day.recoveryPct == nil || day.energySamples5m.isEmpty { return true }
            if (day.sleepPct ?? 0) >= 65 && day.energySamples5m.count >= 2 {
                let gain = zip(day.energySamples5m, day.energySamples5m.dropFirst()).reduce(0.0) { acc, pair in
                    acc + max(pair.1.value - pair.0.value, 0.0)
                }
                if gain < 15.0 { return true }
            }
            return false
        }
        // M3/M4 One-Time Retroactive Calibration Migration (recomputes saved days with calibrated Stress/Energy, WHOOP Sleep FC/VFC curves & Morning Lock!)
        if physiologyCalibrationVersion < Self.currentPhysiologyCalibrationVersion && !realHistory.isEmpty {
            if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
                reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true, bypassMorningLock: true, forceSync: true)
            } else {
                recomputeMetricsForCurrentProfile()
                physiologyCalibrationVersion = Self.currentPhysiologyCalibrationVersion
                persistState()
            }
            if customPersistenceURL == nil {
                UserDefaults.standard.set(true, forKey: lowPowerHealKey)
            }
        } else if needsLowPowerEnergyHeal {
            recomputeMetricsForCurrentProfile()
            persistState()
            if customPersistenceURL == nil {
                UserDefaults.standard.set(true, forKey: lowPowerHealKey)
            }
        } else if !alreadyHealedThisVersion && !realHistory.isEmpty && customPersistenceURL == nil {
            UserDefaults.standard.set(true, forKey: lowPowerHealKey)
        }
    }

    // MARK: - Phase-2 Background Historical Archive Hydration

    private func scheduleBackgroundHistoricalHydration(cutoffIso: String) {
        historicalHydrationTask?.cancel()
        let sqlite = sqliteStore
        historicalHydrationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard !Task.isCancelled, let self, self.pendingHistoricalHydrationCutoffIso == cutoffIso else { return }
            let bundle: SQLiteOlderRowsBundle = await Task.detached(priority: .utility) {
                sqlite.loadOlderRows(beforeCutoffIso: cutoffIso)
            }.value
            guard !Task.isCancelled, self.pendingHistoricalHydrationCutoffIso == cutoffIso else { return }
            self.mergeHydratedOlderRows(bundle)
        }
    }

    /// Ensures any deferred Phase-2 historical archive rows are synchronously hydrated before full backups or maintenance.
    func ensureFullHistoryHydratedSync() {
        guard let cutoffIso = pendingHistoricalHydrationCutoffIso else { return }
        historicalHydrationTask?.cancel()
        historicalHydrationTask = nil
        let bundle = sqliteStore.loadOlderRows(beforeCutoffIso: cutoffIso)
        mergeHydratedOlderRows(bundle)
    }

    private func mergeHydratedOlderRows(_ bundle: SQLiteOlderRowsBundle) {
        let wasRestoring = isRestoringPersistedState
        isRestoringPersistedState = true

        var mergedBio = realHistory
        for (iso, rawDay) in bundle.biometricDays where mergedBio[iso] == nil {
            var day = rawDay
            if !day.hasRecordedSleep && (day.recoveryPct != nil || day.sleepPct != nil || day.sleepDebtMinutes != nil) {
                day.recoveryPct = nil
                day.sleepPct = nil
                day.sleepDebtMinutes = nil
            }
            mergedBio[iso] = day
            lastPersistedRealHistory[iso] = rawDay
            previousRealHistoryKeys.insert(iso)
        }
        if mergedBio.count != realHistory.count {
            realHistory = mergedBio
        }

        if !bundle.whoopDays.isEmpty {
            var mergedWhoop = whoopSensorCacheByDate
            for (iso, cache) in bundle.whoopDays where mergedWhoop[iso] == nil {
                mergedWhoop[iso] = cache
                lastPersistedWhoopCache[iso] = cache
                previousWhoopCacheKeys.insert(iso)
            }
            if mergedWhoop.count != whoopSensorCacheByDate.count {
                whoopSensorCacheByDate = mergedWhoop
            }
        }

        if !bundle.watchRawDays.isEmpty {
            var mergedWatch = watchRawByDate
            for (iso, raw) in bundle.watchRawDays where mergedWatch[iso] == nil {
                mergedWatch[iso] = raw
                lastPersistedWatchRaw[iso] = raw
                previousWatchRawKeys.insert(iso)
            }
            if mergedWatch.count != watchRawByDate.count {
                watchRawByDate = mergedWatch
            }
        }

        if !bundle.mealDays.isEmpty {
            var mergedMeals = mealsByDate
            for (iso, list) in bundle.mealDays where mergedMeals[iso] == nil {
                mergedMeals[iso] = list
                lastPersistedMealsByDate[iso] = list
                previousMealKeys.insert(iso)
            }
            if mergedMeals.count != mealsByDate.count {
                mealsByDate = mergedMeals
            }
        }

        if !bundle.journalDays.isEmpty {
            var checkins = journalCheckinsByDate
            var moods = journalMoodByDate
            var notes = journalNotesByDate
            var quantities = journalQuantitiesByDate
            var eventTimes = journalEventTimesByDate
            var naps = napMinutesByDate
            var hyds = hydrationGlassesByDate
            var manualNuts = manualNutrientsByDate
            var changedJournal = false

            for (iso, rec) in bundle.journalDays {
                if let c = rec.checkins, !c.isEmpty, checkins[iso] == nil { checkins[iso] = c; changedJournal = true }
                if let m = rec.mood, moods[iso] == nil { moods[iso] = m; changedJournal = true }
                if let n = rec.note, !n.isEmpty, notes[iso] == nil { notes[iso] = n; changedJournal = true }
                if let q = rec.quantities, !q.isEmpty, quantities[iso] == nil { quantities[iso] = q; changedJournal = true }
                if let t = rec.eventTimes, !t.isEmpty, eventTimes[iso] == nil { eventTimes[iso] = t; changedJournal = true }
                if let np = rec.napMinutes, naps[iso] == nil { naps[iso] = np; changedJournal = true }
                if let hg = rec.hydrationGlasses, hyds[iso] == nil { hyds[iso] = hg; changedJournal = true }
                if let mn = rec.manualNutrients, !mn.isEmpty, manualNuts[iso] == nil { manualNuts[iso] = mn; changedJournal = true }
                if lastPersistedJournalRecords[iso] == nil {
                    lastPersistedJournalRecords[iso] = rec
                }
                previousJournalKeys.insert(iso)
            }
            if changedJournal {
                journalCheckinsByDate = checkins
                journalMoodByDate = moods
                journalNotesByDate = notes
                journalQuantitiesByDate = quantities
                journalEventTimesByDate = eventTimes
                napMinutesByDate = naps
                hydrationGlassesByDate = hyds
                manualNutrientsByDate = manualNuts
            }
        }

        isRestoringPersistedState = wasRestoring
        pendingHistoricalHydrationCutoffIso = nil
        isHydratingHistoricalArchive = false
        historicalHydrationTask = nil
        // Bump domain revisions once so historical calendars/charts smoothly reflect hydrated older years
        biometricsDomainRevision &+= 1
        journalDomainRevision &+= 1
        nutritionDomainRevision &+= 1
    }
}
