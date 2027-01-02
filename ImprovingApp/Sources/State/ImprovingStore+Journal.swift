import Foundation
import Combine
import SwiftUI
import UIKit
import AppleWatchReader
import WhoopBLE
import WhoopProtocol

extension ImprovingStore {
    // MARK: - Diario Completion (>= 20 Manual Items) & Strict 30-Day Real Insight Engine

    static let diarioRequiredManualCount: Int = 20
    static let diarioRequiredTrackingDays: Int = 30

    static let journalCatalog: [(id: String, emoji: String, title: String, isAuto: Bool)] = [
        // Manual daily & nightly habits (strictly ignoring .unset!)
        ("fish_oil", "💊", "Aceite de pescado", false),
        ("sexual_activity", "❣️", "Actividad sexual", false),
        ("alcohol", "🍷", "Alcohol", false),
        ("ashwagandha", "💊", "Ashwagandha", false),
        ("added_sugar", "🍬", "Azúcar añadido", false),
        ("caffeine", "☕", "Cafeína", false),
        ("creatine", "💊", "Creatina", false),
        ("turmeric", "🫚", "Cúrcuma", false),
        ("low_carb", "🥖", "Dieta baja en carbohidratos", false),
        ("keto", "🥑", "Dieta keto", false),
        ("illness", "😷", "Enfermedad", false),
        ("fever", "🤒", "Fiebre", false),
        ("physio", "🚶", "Fisioterapia", false),
        ("injury", "🩹", "Lesión", false),
        ("morning_sun", "☀️", "Luz del sol por la mañana", false),
        ("dairy", "🥛", "Lácteos", false),
        ("magnesium", "💊", "Magnesio", false),
        ("pain_meds", "℞", "Medicación para el dolor", false),
        ("probiotic", "🦠", "Probiótico", false),
        ("shared_bed", "🛏️", "Cama compartida", false),
        ("late_meal", "🍽️", "Comer tarde", false),
        ("device_bed", "📱", "Dispositivo en la cama", false),
        ("sleep_interrupt", "🥱", "Interrupción del sueño", false),
        ("reading_bed", "📖", "Lectura en la cama", false),
        // Automatic habits evaluated from real watch / Apple Health data
        ("a_noise", "🔊", "Ruido al dormir de 50+ dB", true),
        ("a_strength", "🏋️", "20+ minutos de fuerza", true),
        ("a_daylight", "☀️", "20+ minutos de luz natural", true),
        ("a_steps", "👟", "10.000+ pasos", true),
        ("a_cardio", "🏃", "20+ minutos de cardio", true),
        ("a_z2", "🟠", "30+ minutos en la zona 2", true),
        ("a_stress", "💢", "50+ puntuación del Estrés", true),
        ("a_strain", "😮‍💨", "Objetivo de Esfuerzo superado", true),
    ]

    static let manualHabitIds: [String] = journalCatalog.filter { !$0.isAuto }.map(\.id)

    var allCatalogAndCustomEntries: [(id: String, emoji: String, title: String, isAuto: Bool)] {
        ensureDerivedCacheFresh(observing: .journal)
        if let hit = cachedAllCatalogEntries { return hit }
        var seen = Set<String>()
        var result: [(id: String, emoji: String, title: String, isAuto: Bool)] = []
        result.reserveCapacity(JournalCatalog.allItems.count + Self.journalCatalog.count + customJournalHabits.count)
        for item in JournalCatalog.allItems where !item.isMoodSpecial && !item.isHydrationSpecial {
            if seen.insert(item.id).inserted {
                result.append((id: item.id, emoji: item.emoji, title: item.title, isAuto: false))
            }
        }
        for legacy in Self.journalCatalog {
            if seen.insert(legacy.id).inserted {
                result.append(legacy)
            }
        }
        for custom in customJournalHabits {
            if seen.insert(custom.id).inserted {
                result.append((id: custom.id, emoji: custom.emoji, title: custom.title, isAuto: false))
            }
        }
        cachedAllCatalogEntries = result
        return result
    }

    func isJournalCatalogItemActive(_ item: JournalCatalogItem) -> Bool {
        if item.isDefaultSelected {
            return !hiddenJournalHabitIds.contains(item.id)
        }
        return enabledExtraJournalHabitIds.contains(item.id) && !hiddenJournalHabitIds.contains(item.id)
    }

    func setJournalCatalogItemActive(_ item: JournalCatalogItem, active: Bool) {
        if active {
            hiddenJournalHabitIds.remove(item.id)
            if !item.isDefaultSelected {
                enabledExtraJournalHabitIds.insert(item.id)
            }
        } else {
            if item.isDefaultSelected {
                hiddenJournalHabitIds.insert(item.id)
            } else {
                enabledExtraJournalHabitIds.remove(item.id)
            }
        }
        journalDomainRevision += 1
        dataRevision += 1
        persistState()
    }

    func toggleJournalCatalogItemActive(_ item: JournalCatalogItem) {
        setJournalCatalogItemActive(item, active: !isJournalCatalogItemActive(item))
    }

    /// Enables (or turns off extra) all auto-trackable catalog habits in 1 tap so users get zero-friction Diario automation.
    func setAllAutoTrackableJournalHabitsActive(_ active: Bool) {
        for item in JournalCatalog.autoTrackableItems {
            if active {
                hiddenJournalHabitIds.remove(item.id)
                if !item.isDefaultSelected {
                    enabledExtraJournalHabitIds.insert(item.id)
                }
            } else if !item.isDefaultSelected {
                enabledExtraJournalHabitIds.remove(item.id)
            }
        }
        journalDomainRevision += 1
        dataRevision += 1
        persistState()
    }

    var activeJournalCatalogItems: [JournalCatalogItem] {
        ensureDerivedCacheFresh(observing: .journal)
        if let hit = cachedActiveJournalCatalogItems { return hit }
        let items = JournalCatalog.allItems.filter { isJournalCatalogItemActive($0) }
        cachedActiveJournalCatalogItems = items
        return items
    }

    var allTrackableManualHabitIds: [String] {
        ensureDerivedCacheFresh(observing: .journal)
        if let hit = cachedAllTrackableManualHabitIds { return hit }
        let activeCatalogIds = activeJournalCatalogItems
            .filter { !$0.isMoodSpecial && !$0.isHydrationSpecial }
            .map(\.id)
        let activeCustomIds = customJournalHabits
            .filter { !hiddenJournalHabitIds.contains($0.id) }
            .map(\.id)
        let ids = activeCatalogIds + activeCustomIds
        cachedAllTrackableManualHabitIds = ids
        return ids
    }

    var requiredManualCountForCompletion: Int {
        let visibleManualTriStates = allTrackableManualHabitIds.count
        let moodVisible = JournalCatalog.byId["mood"].map { isJournalCatalogItemActive($0) } ?? !hiddenJournalHabitIds.contains("mood")
        let hydVisible = JournalCatalog.byId["hydration"].map { isJournalCatalogItemActive($0) } ?? !hiddenJournalHabitIds.contains("hydration")
        let totalVisibleSlots = max(visibleManualTriStates + (moodVisible ? 1 : 0) + (hydVisible ? 1 : 0), 1)
        return min(Self.diarioRequiredManualCount, totalVisibleSlots)
    }

    /// Counts active Diario items completed on `dateIso` (explicit manual checks + auto-evaluated active habits + mood + hydration).
    /// Memoized per derived-cache fingerprint with an O(1) empty-day fast-path so the Diario carousel scrolls at 120 FPS with zero launch lag!
    func manualCompletedCount(for dateIso: String) -> Int {
        ensureDerivedCacheFresh(observing: [.biometrics, .journal, .nutrition, .fitness])
        if let hit = cachedManualCompletedCounts[dateIso] { return hit }

        let hasExplicit = journalCheckinsByDate[dateIso] != nil
        let hasHistory = activeHistory[dateIso] != nil
        let hasMeals = !(mealsByDate[dateIso]?.isEmpty ?? true)
        let hasMood = journalMoodByDate[dateIso] != nil
        let hasHyd = (hydrationGlassesByDate[dateIso] ?? 0) > 0 || (manualNutrientsByDate[dateIso]?["hidratacion_extra_ml"] ?? 0) > 0
        let hasNote = !(journalNotesByDate[dateIso]?.isEmpty ?? true)
        let hasManualNut = !(manualNutrientsByDate[dateIso]?.isEmpty ?? true)
        if !hasExplicit && !hasHistory && !hasMeals && !hasMood && !hasHyd && !hasNote && !hasManualNut {
            cachedManualCompletedCounts[dateIso] = 0
            return 0
        }

        var count = 0
        for id in allTrackableManualHabitIds {
            if effectiveJournalHabitState(id: id, for: dateIso).state != .unset {
                count += 1
            }
        }
        if !hiddenJournalHabitIds.contains("mood"), hasMood {
            count += 1
        }
        if !hiddenJournalHabitIds.contains("hydration"), hasHyd {
            count += 1
        }
        cachedManualCompletedCounts[dateIso] = count
        return count
    }

    /// Trailing 14-day personal median wake time (minute of day) prior to `dateIso`,
    /// falling back to smart alarm ONLY when the user actively configured bedtime/alarm notifications.
    private func trailingPersonalWakeBaselineMinute(before dateIso: String, windowDays: Int = 14) -> Int? {
        let cal = Calendar.current
        if let anchorDt = isoFormatter.date(from: dateIso) {
            var wakeMins: [Double] = []
            for back in 1...windowDays {
                guard let dt = cal.date(byAdding: .day, value: -back, to: anchorDt) else { continue }
                let k = isoFormatter.string(from: dt)
                guard let day = activeHistory[k], day.hasRecordedSleep, let endEp = day.sleepSession?.endEpochSec else { continue }
                let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(endEp)))
                wakeMins.append(Double((c.hour ?? 0) * 60 + (c.minute ?? 0)))
            }
            if wakeMins.count >= 4, let med = WhoopPhysiologyEngine.robustMedian(wakeMins) {
                return Int(med.rounded())
            }
        }
        if notificationSettings.bedtimeReminderEnabled || notificationSettings.smartAlarmWatchArmedTargetEpoch != nil {
            return notificationSettings.smartAlarmHour * 60 + notificationSettings.smartAlarmMinute
        }
        return nil
    }

    /// Evaluates real automatic state for any auto-trackable catalog habit on `dateIso` strictly from wearable/HealthKit/Nutrition/Weather/Sleep/Note data.
    /// Memoized per `(dateIso, id)` and lazy-evaluated so zero expensive physiology engines run for unrelated habits or empty carousel days!
    func autoEvaluatedCatalogHabitState(id: String, for dateIso: String) -> JournalCheckState {
        ensureDerivedCacheFresh(observing: [.biometrics, .journal, .nutrition, .fitness])
        let cacheKey = "\(dateIso)#\(id)"
        if let hit = cachedAutoJournalStates[cacheKey] { return hit }
        let evaluated = evaluateAutoCatalogHabitUncached(id: id, for: dateIso)
        cachedAutoJournalStates[cacheKey] = evaluated
        return evaluated
    }

    private func evaluateAutoCatalogHabitUncached(id: String, for dateIso: String) -> JournalCheckState {
        let d = activeHistory[dateIso]
        let dayMeals = mealsByDate[dateIso] ?? []
        let workouts = d?.workouts ?? []
        let todayIso = isoFormatter.string(from: Date())
        let isPastDay = dateIso < todayIso
        let nowHour = Calendar.current.component(.hour, from: Date())
        let resolveBedtimeMin: () -> Int = {
            let plan = self.computedSleepPlan
            return plan.bedtimeHour * 60 + plan.bedtimeMinute
        }

        switch id {
        case "zone2_cardio":
            let z2FromDay = (d?.hrZoneMinutes.count ?? 0) > 1 ? (d?.hrZoneMinutes[1] ?? 0) : 0
            let z2FromWorkouts = workouts.reduce(0) { acc, w in
                if let z6 = w.hrZoneMinutes6, z6.count > 2 { return acc + z6[2] }
                return acc
            }
            let z2Min = max(z2FromDay, z2FromWorkouts)
            if z2Min >= 20 { return .yes }
            if isPastDay && (d?.hrZoneMinutes.reduce(0, +) ?? 0) > 0 { return .no }
            return .unset

        case "strength_training":
            let strW = workouts.filter { $0.categoryLabel == "Fuerza" || ($0.totalSets ?? 0) > 0 || !($0.loggedExercises ?? []).isEmpty }
            let strMin = max(d?.strengthMinutes ?? 0, strW.reduce(0) { $0 + $1.durationMin })
            let hasLoggedSets = strengthLogs.contains { $0.dateIso == dateIso && $0.completed }
            if strMin >= 15 || !strW.isEmpty || hasLoggedSets { return .yes }
            if isPastDay && d != nil { return .no }
            return .unset

        case "late_workout":
            guard !workouts.isEmpty else { return isPastDay && d != nil ? .no : .unset }
            let cal = Calendar.current
            for w in workouts {
                let endMin: Int? = {
                    if let sEp = w.startEpochSec {
                        let endDt = Date(timeIntervalSince1970: TimeInterval(sEp) + Double(w.durationMin * 60))
                        let c = cal.dateComponents([.hour, .minute], from: endDt)
                        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
                    }
                    let parts = w.timeRange.components(separatedBy: CharacterSet(charactersIn: "-–"))
                    return parts.count >= 2 ? WhoopPhysiologyEngine.parseTimeLabelToMinutes(parts[1].trimmingCharacters(in: .whitespaces)) : nil
                }()
                if let em = endMin {
                    let bedtimeMin = resolveBedtimeMin()
                    if em >= 20 * 60 + 30 || (bedtimeMin > em && bedtimeMin - em <= 180) {
                        return .yes
                    }
                }
            }
            return .no

        case "morning_workout":
            guard !workouts.isEmpty else { return isPastDay && d != nil ? .no : .unset }
            let cal = Calendar.current
            for w in workouts {
                let startMin: Int? = {
                    if let sEp = w.startEpochSec {
                        let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(sEp)))
                        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
                    }
                    let parts = w.timeRange.components(separatedBy: CharacterSet(charactersIn: "-–"))
                    return parts.first.flatMap { WhoopPhysiologyEngine.parseTimeLabelToMinutes($0.trimmingCharacters(in: .whitespaces)) }
                }()
                if let sm = startMin, sm < 11 * 60 { return .yes }
            }
            return .no

        case "hiit_intervals":
            let z45 = ((d?.hrZoneMinutes.count ?? 0) > 3 ? (d?.hrZoneMinutes[3] ?? 0) : 0)
                + ((d?.hrZoneMinutes.count ?? 0) > 4 ? (d?.hrZoneMinutes[4] ?? 0) : 0)
            let namedHiit = workouts.contains { w in
                let t = "\(w.title) \(w.categoryLabel)".lowercased()
                return t.contains("hiit") || t.contains("interval") || t.contains("sprint") || t.contains("tabata") || t.contains("crossfit")
            }
            if namedHiit || z45 >= 8 { return .yes }
            if isPastDay && !workouts.isEmpty { return .no }
            return .unset

        case "long_endurance":
            let maxCardio = workouts.filter { $0.categoryLabel != "Fuerza" }.map(\.durationMin).max() ?? 0
            if maxCardio >= 60 { return .yes }
            if isPastDay && d != nil { return .no }
            return .unset

        case "double_session":
            if workouts.count >= 2 { return .yes }
            if isPastDay && d != nil { return .no }
            return .unset

        case "rest_day":
            guard let d else { return .unset }
            if !workouts.isEmpty || (d.strainPct ?? 0) >= 35 { return .no }
            if (isPastDay || nowHour >= 20) && workouts.isEmpty && (d.strainPct ?? 0) <= 25 { return .yes }
            return .unset

        case "step_goal_met":
            guard let steps = d?.stepsCount else { return .unset }
            let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile)
            if steps >= norms.dailyStepsGoal { return .yes }
            if isPastDay { return .no }
            return .unset

        case "yoga":
            let hasYoga = workouts.contains { $0.title.localizedCaseInsensitiveContains("yoga") || $0.categoryLabel.localizedCaseInsensitiveContains("yoga") }
            if hasYoga { return .yes }
            return .unset

        case "active_recovery":
            let hasRecoveryWk = workouts.contains { w in
                let t = "\(w.title) \(w.categoryLabel)".lowercased()
                return t.contains("caminar") || t.contains("paseo") || t.contains("movilidad") || t.contains("estir") || t.contains("recuper")
            }
            if hasRecoveryWk { return .yes }
            return .unset

        case "fasted_training":
            guard !workouts.isEmpty, !dayMeals.isEmpty else { return .unset }
            let cal = Calendar.current
            let firstWorkoutMin = workouts.compactMap { w -> Int? in
                if let ep = w.startEpochSec {
                    let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(ep)))
                    return (c.hour ?? 0) * 60 + (c.minute ?? 0)
                }
                return w.timeRange.components(separatedBy: CharacterSet(charactersIn: "-–")).first.flatMap {
                    WhoopPhysiologyEngine.parseTimeLabelToMinutes($0.trimmingCharacters(in: .whitespaces))
                }
            }.min()
            let firstMealMin = dayMeals.filter { $0.kcal >= 80 }.compactMap { WhoopPhysiologyEngine.parseTimeLabelToMinutes($0.timeLabel) }.min()
            if let fw = firstWorkoutMin, let fm = firstMealMin, fw < fm { return .yes }
            return .unset

        case "heat_training":
            if dateIso == todayIso, !workouts.isEmpty, let wx = weatherSnapshot, wx.temperatureC >= 27.0 {
                return .yes
            }
            return .unset

        case "nap":
            let napMin = (d?.napSessions ?? []).filter { $0.status == .confirmed }.reduce(0) { $0 + $1.durationMinutes }
            let legacyNap = max(napMinutesByDate[dateIso] ?? 0, d?.detectedNapMinutes ?? 0)
            if max(napMin, legacyNap) >= 15 { return .yes }
            if isPastDay && d != nil { return .no }
            return .unset

        case "morning_sun":
            if let dl = d?.daylightMinutes {
                if dl >= 15 { return .yes }
                if isPastDay { return .no }
            }
            return .unset

        case "consistent_bedtime":
            guard d?.hasRecordedSleep == true else { return .unset }
            if let dt = isoFormatter.date(from: dateIso), let c = sleepConsistencyPercent(on: dt) {
                return c >= 80 ? .yes : .no
            }
            return .unset

        case "slept_in":
            guard let endEp = d?.sleepSession?.endEpochSec,
                  let baselineWake = trailingPersonalWakeBaselineMinute(before: dateIso) else { return .unset }
            let wakeC = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(endEp)))
            let wakeMin = (wakeC.hour ?? 0) * 60 + (wakeC.minute ?? 0)
            if wakeMin - baselineWake >= 60 { return .yes }
            if isPastDay { return .no }
            return .unset

        case "same_wake_time":
            guard let endEp = d?.sleepSession?.endEpochSec,
                  let baselineWake = trailingPersonalWakeBaselineMinute(before: dateIso) else { return .unset }
            let wakeC = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(endEp)))
            let wakeMin = (wakeC.hour ?? 0) * 60 + (wakeC.minute ?? 0)
            return abs(wakeMin - baselineWake) <= 30 ? .yes : .no

        case "sleep_interrupt":
            guard let d, d.hasRecordedSleep else { return .unset }
            if let awakeSec = d.sleepSession?.awakeSeconds, awakeSec >= 25 * 60 { return .yes }
            let awakeCnt = WhoopPhysiologyEngine.computeSleepContinuity(
                stages: d.sleepSession?.stages ?? [],
                awakeMinutes: d.awakeMinutes ?? 0
            ).significantAwakeCount
            if awakeCnt >= 3 { return .yes }
            return .unset

        case "nocturnal_noise":
            if let noisy = d?.sleepNoiseOver50Db { return noisy ? .yes : .no }
            return .unset

        case "protein_goal_met":
            guard !dayMeals.isEmpty else { return .unset }
            let totP = dayMeals.reduce(0) { $0 + $1.proteinG }
            let goalP = max(effectiveNutritionGoals.proteinG, 60)
            if Double(totP) >= Double(goalP) * 0.90 { return .yes }
            if isPastDay { return .no }
            return .unset

        case "time_restricted_eating":
            let calMeals = dayMeals.filter { !$0.isZeroCalorieCaffeineOnlyDrink }
            guard calMeals.count >= 2 else { return .unset }
            let timing = WhoopPhysiologyEngine.computeCaffeineAndMealTiming(meals: calMeals, bedtimeMinutesOfDay: resolveBedtimeMin())
            if let fast = timing.fastingHours, fast >= 14.0 { return .yes }
            if isPastDay, let fast = timing.fastingHours, fast < 13.0 { return .no }
            return .unset

        case "prolonged_fasting":
            let calMeals = dayMeals.filter { !$0.isZeroCalorieCaffeineOnlyDrink }
            guard !calMeals.isEmpty else { return .unset }
            let timing = WhoopPhysiologyEngine.computeCaffeineAndMealTiming(meals: calMeals, bedtimeMinutesOfDay: resolveBedtimeMin())
            if let fast = timing.fastingHours, fast >= 18.0 { return .yes }
            return .unset

        case "heavy_dinner":
            let hasHeavy = dayMeals.contains { m in
                guard m.kcal >= 800, let mins = WhoopPhysiologyEngine.parseTimeLabelToMinutes(m.timeLabel) else { return false }
                return mins >= 19 * 60 + 30
            }
            if hasHeavy { return .yes }
            return .unset

        case "high_fiber":
            guard !dayMeals.isEmpty else { return .unset }
            let totFiber = dayMeals.reduce(0.0) { $0 + $1.effectiveFiberG }
            if totFiber >= 25.0 { return .yes }
            return .unset

        case "low_carb":
            let totKcal = dayMeals.reduce(0) { $0 + $1.kcal }
            guard totKcal >= 1000 else { return .unset }
            let totCarbs = dayMeals.reduce(0) { $0 + $1.carbsG }
            if totCarbs <= 100 { return .yes }
            if isPastDay && totCarbs >= 160 { return .no }
            return .unset

        case "high_carb_dinner":
            let hasHighCarb = dayMeals.contains { m in
                guard m.carbsG >= 75, let mins = WhoopPhysiologyEngine.parseTimeLabelToMinutes(m.timeLabel) else { return false }
                return mins >= 19 * 60 + 30
            }
            if hasHighCarb { return .yes }
            return .unset

        case "green_tea_matcha":
            let hasMatcha = dayMeals.contains {
                let t = $0.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
                return t.contains("matcha") || t.contains("te verde")
            }
            return hasMatcha ? .yes : .unset

        case "energy_drink":
            let hasEnergy = dayMeals.contains {
                let t = $0.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
                return t.contains("red bull") || t.contains("monster") || t.contains("energetica") || t.contains("celsius") || t.contains("burn")
            }
            return hasEnergy ? .yes : .unset

        case "sugary_drinks":
            let hasSugary = dayMeals.contains {
                let t = $0.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
                return (t.contains("refresco") || t.contains("coca") || t.contains("fanta") || t.contains("soda") || t.contains("zumo")) && $0.effectiveSugarG >= 15
            }
            return hasSugary ? .yes : .unset

        case "caffeine":
            let mealCaff = dayMeals.compactMap(\.caffeineMg).reduce(0.0, +)
            let extraCaff = manualNutrientsByDate[dateIso]?["cafeina"] ?? 0.0
            if (mealCaff + extraCaff) >= 25.0 { return .yes }
            if isPastDay && !dayMeals.isEmpty { return .no }
            return .unset

        case "alcohol":
            let mealAlc = dayMeals.compactMap(\.alcoholDrinks).reduce(0.0, +)
            let extraAlc = manualNutrientsByDate[dateIso]?["alcohol"] ?? 0.0
            if (mealAlc + extraAlc) >= 0.5 { return .yes }
            if isPastDay && !dayMeals.isEmpty { return .no }
            return .unset

        case "added_sugar":
            guard !dayMeals.isEmpty else { return .unset }
            let totSugar = dayMeals.reduce(0.0) { $0 + $1.effectiveSugarG }
            let hasExcessSugarFactor = dayMeals.contains { abs($0.qualityFactors?.excessSugar ?? 0) > 0 }
            if hasExcessSugarFactor || totSugar >= 40.0 { return .yes }
            if isPastDay { return .no }
            return .unset

        case "late_meal":
            let calMeals = dayMeals.filter { !$0.isZeroCalorieCaffeineOnlyDrink }
            guard !calMeals.isEmpty else { return .unset }
            let timing = WhoopPhysiologyEngine.computeCaffeineAndMealTiming(meals: calMeals, bedtimeMinutesOfDay: resolveBedtimeMin())
            if let gap = timing.hoursFromLastMealToBedtime, gap < 2.8 { return .yes }
            if let lastT = timing.lastMealTimeLabel,
               let minDay = WhoopPhysiologyEngine.parseTimeLabelToMinutes(lastT),
               minDay >= (20 * 60 + 45) {
                return .yes
            }
            if isPastDay { return .no }
            return .unset

        case "journaling":
            let note = (journalNotesByDate[dateIso] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return !note.isEmpty ? .yes : .unset

        // MARK: Expanded Real Sensor / Nutrition / Watch / Calendar Auto-Tracking
        case "creatine":
            let hit = dayMeals.contains { mealTextContains($0.title, keywords: ["creatina", "creatine"]) }
            return hit ? .yes : .unset

        case "electrolytes":
            let hit = dayMeals.contains { mealTextContains($0.title, keywords: ["electrolit", "suero", "isoton", "aquarius", "gatorade", "powerade", "lmnt", "sales minerales"]) }
            return hit ? .yes : .unset

        case "protein_powder":
            let hit = dayMeals.contains { mealTextContains($0.title, keywords: ["proteina en polvo", "whey", "batido de prote", "aislado", "isolate", "caseina", "proteina iso"]) }
            return hit ? .yes : .unset

        case "collagen":
            let hit = dayMeals.contains { mealTextContains($0.title, keywords: ["colageno", "collagen"]) }
            return hit ? .yes : .unset

        case "pre_workout":
            let hit = dayMeals.contains { mealTextContains($0.title, keywords: ["pre-entreno", "preentreno", "pre workout", "preworkout"]) }
            return hit ? .yes : .unset

        case "veggie_servings":
            guard !dayMeals.isEmpty else { return .unset }
            let hasVeggies = dayMeals.contains { m in
                (m.qualityFactors?.vegetables ?? 0) > 0
                    || mealTextContains(m.title, keywords: ["ensalada", "brocoli", "espinaca", "verdura", "calabacin", "judia", "pimiento", "tomate", "zanahoria", "coliflor", "esparrago", "acelga", "lechuga", "pepino", "berenjena", "aguacate"])
            }
            if hasVeggies { return .yes }
            if isPastDay { return .no }
            return .unset

        case "ultraprocessed":
            guard !dayMeals.isEmpty else { return .unset }
            let hasUltra = dayMeals.contains { m in
                abs(m.qualityFactors?.processedMeat ?? 0) > 0
                    || (!m.isZeroCalorieCaffeineOnlyDrink && m.qualityScore <= 38)
                    || mealTextContains(m.title, keywords: ["bolleria", "galleta", "donut", "patatas fritas", "pizza", "hamburguesa", "burger", "kebab", "nuggets", "ultraproces", "fast food", "salchicha", "bacon", "chorizo", "fuet", "embutido"])
            }
            if hasUltra { return .yes }
            if isPastDay { return .no }
            return .unset

        case "spicy_night":
            let hasSpicy = dayMeals.contains { m in
                guard let mins = WhoopPhysiologyEngine.parseTimeLabelToMinutes(m.timeLabel), mins >= 19 * 60 + 30 else { return false }
                return mealTextContains(m.title, keywords: ["picante", "jalapeno", "guindilla", "cayena", "chile", "tabasco", "sriracha", "curry", "mexican"])
            }
            return hasSpicy ? .yes : .unset

        case "red_meat":
            guard !dayMeals.isEmpty else { return .unset }
            let hasRed = dayMeals.contains { m in
                abs(m.qualityFactors?.redMeat ?? 0) > 0
                    || mealTextContains(m.title, keywords: ["ternera", "vaca", "buey", "chuleton", "entrecot", "solomillo", "carne roja", "cordero", "cerdo", "lomo", "costilla", "bistec", "filete de ternera"])
            }
            if hasRed { return .yes }
            if isPastDay { return .no }
            return .unset

        case "fermented_foods":
            let hasFerm = dayMeals.contains { mealTextContains($0.title, keywords: ["yogur", "kefir", "kimchi", "chucrut", "kombucha", "miso", "tempeh", "encurtid", "pepinillo"]) }
            return hasFerm ? .yes : .unset

        case "fatty_fish":
            guard !dayMeals.isEmpty else { return .unset }
            let hasFish = dayMeals.contains { m in
                (m.qualityFactors?.omega3 ?? 0) > 0
                    || m.effectiveOmega3G >= 1.0
                    || mealTextContains(m.title, keywords: ["salmon", "sardina", "atun", "caballa", "boqueron", "anchoa", "trucha", "arenque", "pescado azul"])
            }
            if hasFish { return .yes }
            if isPastDay { return .no }
            return .unset

        case "dairy":
            guard !dayMeals.isEmpty else { return .unset }
            let hasDairy = dayMeals.contains { mealTextContains($0.title, keywords: ["leche", "yogur", "queso", "kefir", "cuajada", "requeson", "skyr", "cottage", "mantequilla", "nata", "helado", "lacteo"]) }
            if hasDairy { return .yes }
            if isPastDay { return .no }
            return .unset

        case "keto":
            let totKcal = dayMeals.reduce(0) { $0 + $1.kcal }
            guard totKcal >= 1000 else { return .unset }
            let totCarbs = dayMeals.reduce(0) { $0 + $1.carbsG }
            if totCarbs <= 50 { return .yes }
            if isPastDay && totCarbs >= 80 { return .no }
            return .unset

        case "overeating":
            let totKcal = dayMeals.reduce(0) { $0 + $1.kcal }
            guard totKcal > 0 else { return .unset }
            let kcalGoal = max(effectiveNutritionGoals.kcal, 1400)
            if Double(totKcal) >= Double(kcalGoal) * 1.25 { return .yes }
            if isPastDay && Double(totKcal) <= Double(kcalGoal) * 1.05 { return .no }
            return .unset

        case "bedtime_herbal_tea":
            let hasHerbal = dayMeals.contains { m in
                guard let mins = WhoopPhysiologyEngine.parseTimeLabelToMinutes(m.timeLabel), mins >= 19 * 60 else { return false }
                return mealTextContains(m.title, keywords: ["infusion", "manzanilla", "tila", "valeriana", "poleo", "melisa", "rooibos", "menta poleo", "te sin teina"])
            }
            return hasHerbal ? .yes : .unset

        case "beetroot_juice":
            let hasBeet = dayMeals.contains { mealTextContains($0.title, keywords: ["remolacha", "beetroot"]) }
            return hasBeet ? .yes : .unset

        case "alarm_wake":
            if notificationSettings.smartAlarmWakeHistory.contains(where: { $0.dateIso == dateIso }) {
                return .yes
            }
            return .unset

        case "stretching_mobility":
            let hasMob = workouts.contains { w in
                mealTextContains("\(w.title) \(w.categoryLabel)", keywords: ["estiram", "movilidad", "mobility", "stretch", "pilates", "enfriamiento", "cooldown", "flexibilidad"])
            }
            return hasMob ? .yes : .unset

        case "breathwork":
            let hasBreath = workouts.contains { w in
                mealTextContains("\(w.title) \(w.categoryLabel)", keywords: ["respirac", "breath", "coherencia", "box breathing"])
            }
            return hasBreath ? .yes : .unset

        case "nsdr_yoga_nidra":
            let hasNsdr = workouts.contains { w in
                mealTextContains("\(w.title) \(w.categoryLabel)", keywords: ["nsdr", "nidra"])
            }
            return hasNsdr ? .yes : .unset

        case "heavy_leg_day":
            let legKeywords = ["cuadriceps", "isquio", "gluteo", "gemelo", "pierna", "sentadilla", "prensa", "peso muerto", "zancada", "bulgara", "hip thrust", "leg"]
            let hasHardLeg = workouts.contains { w in
                let muscles = (w.targetMuscles ?? []).joined(separator: " ")
                let exNames = (w.loggedExercises ?? []).map(\.name).joined(separator: " ")
                let combined = "\(w.title) \(muscles) \(exNames)"
                guard mealTextContains(combined, keywords: legKeywords) else { return false }
                return w.durationMin >= 30 || (w.totalSets ?? 0) >= 8 || (w.loggedExercises ?? []).reduce(0) { $0 + $1.sets.count } >= 8
            }
            if hasHardLeg { return .yes }
            let legSetsFromLog = strengthLogs.filter {
                $0.dateIso == dateIso && $0.completed && mealTextContains($0.exercise, keywords: legKeywords)
            }.count
            if legSetsFromLog >= 8 { return .yes }
            return .unset

        case "race_competition":
            let compKeywords = ["carrera", "competicion", "maraton", "10k", "5k", "triatlon", "hyrox", "torneo", "partido", "race"]
            let wkHit = workouts.contains { mealTextContains("\($0.title) \($0.categoryLabel)", keywords: compKeywords) }
            if wkHit { return .yes }
            if let calDay = calendarDayBriefForJournal(dateIso: dateIso),
               calDay.events.contains(where: { $0.category == .training && mealTextContains($0.redactedTitle ?? "", keywords: compKeywords) }) {
                return .yes
            }
            return .unset

        case "post_meal_walk":
            let mealMins = dayMeals
                .filter { !$0.isZeroCalorieCaffeineOnlyDrink && $0.kcal >= 150 }
                .compactMap { WhoopPhysiologyEngine.parseTimeLabelToMinutes($0.timeLabel) }
            guard !mealMins.isEmpty else { return .unset }
            let cal = Calendar.current
            let walkAfterMeal = workouts.contains { w in
                guard mealTextContains("\(w.title) \(w.categoryLabel)", keywords: ["caminar", "paseo", "walk", "senderismo"]) else { return false }
                let startMin: Int? = {
                    if let sEp = w.startEpochSec {
                        let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(sEp)))
                        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
                    }
                    return w.timeRange.components(separatedBy: CharacterSet(charactersIn: "-–")).first.flatMap {
                        WhoopPhysiologyEngine.parseTimeLabelToMinutes($0.trimmingCharacters(in: .whitespaces))
                    }
                }()
                guard let sm = startMin else { return false }
                return mealMins.contains { mm in sm >= mm && (sm - mm) <= 90 }
            }
            return walkAfterMeal ? .yes : .unset

        case "meditation":
            let hasMed = workouts.contains { mealTextContains("\($0.title) \($0.categoryLabel)", keywords: ["meditac", "mindfulness", "atencion plena"]) }
            return hasMed ? .yes : .unset

        case "time_in_nature":
            let hasNatureWk = workouts.contains { mealTextContains("\($0.title) \($0.categoryLabel)", keywords: ["senderismo", "hiking", "montana", "trail", "bosque", "parque", "playa", "aire libre", "naturaleza"]) }
            if hasNatureWk || ((d?.daylightMinutes ?? 0) >= 60 && !workouts.isEmpty) { return .yes }
            return .unset

        case "travel":
            guard calendarSyncEnabled, let calDay = calendarDayBriefForJournal(dateIso: dateIso) else { return .unset }
            return calDay.events.contains(where: { $0.category == .travel }) ? .yes : .unset

        case "social_life":
            guard calendarSyncEnabled, let calDay = calendarDayBriefForJournal(dateIso: dateIso) else { return .unset }
            return calDay.events.contains(where: { $0.category == .social }) ? .yes : .unset

        case "worked_late":
            guard calendarSyncEnabled, let calDay = calendarDayBriefForJournal(dateIso: dateIso) else { return .unset }
            let cal = Calendar.current
            let lateWork = calDay.events.contains { ev in
                guard ev.category == .work, !ev.isAllDay else { return false }
                let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: ev.endEpoch))
                return ((c.hour ?? 0) * 60 + (c.minute ?? 0)) >= 20 * 60
            }
            return lateWork ? .yes : .unset

        case "long_workday":
            guard calendarSyncEnabled, let calDay = calendarDayBriefForJournal(dateIso: dateIso) else { return .unset }
            let workMin = calDay.events.filter { $0.category == .work && !$0.isAllDay }.reduce(0) { $0 + $1.durationMinutes }
            if workMin >= 360 || calDay.busyMinutes >= 420 { return .yes }
            return .unset

        case "important_event":
            guard calendarSyncEnabled, let calDay = calendarDayBriefForJournal(dateIso: dateIso) else { return .unset }
            return calDay.topMilestoneTitle != nil ? .yes : .unset

        case "high_altitude":
            let maxElev = max(d?.elevationM ?? 0, workouts.compactMap(\.elevationM).max() ?? 0)
            if maxElev >= 1500 { return .yes }
            return .unset

        case "fever":
            if let delta = d?.wristTempDeltaC ?? resolvedWristTempDeltaC(for: d) {
                return delta >= 1.0 ? .yes : .unset
            }
            return .unset

        default:
            return .unset
        }
    }

    private func mealTextContains(_ raw: String, keywords: [String]) -> Bool {
        let norm = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
        return keywords.contains { norm.contains($0) }
    }

    private func calendarDayBriefForJournal(dateIso: String) -> CalendarDayBrief? {
        guard let snap = calendarContextSnapshot else { return nil }
        if snap.todayBrief.dateIso == dateIso { return snap.todayBrief }
        if snap.tomorrowBrief.dateIso == dateIso { return snap.tomorrowBrief }
        return snap.upcomingDays.first(where: { $0.dateIso == dateIso })
    }

    /// Returns the effective habit state for `id` on `dateIso`, prioritizing ANY explicit manual/Coach IA choice
    /// (including explicitly clearing an auto-tracked item back to neutral `.unset`) over automatic evaluation.
    func effectiveJournalHabitState(id: String, for dateIso: String? = nil) -> (state: JournalCheckState, isAuto: Bool) {
        let iso = dateIso ?? selectedDateIso
        if let explicit = journalCheckinsByDate[iso]?[id] {
            return (explicit, false)
        }
        if let item = JournalCatalog.byId[id], item.supportsAutoTrack {
            let autoState = autoEvaluatedCatalogHabitState(id: id, for: iso)
            if autoState != .unset {
                return (autoState, true)
            }
        }
        return (.unset, false)
    }

    /// A day receives the Diario checkmark badge when the user completes >= `requiredManualCountForCompletion` manual entries (20 by default, or all active habits if customized < 20).
    func isDiarioDayCompleted(for dateIso: String) -> Bool {
        manualCompletedCount(for: dateIso) >= requiredManualCountForCompletion
    }

    func hasAnyJournalActivity(for dateIso: String) -> Bool {
        if manualCompletedCount(for: dateIso) > 0 { return true }
        let note = (journalNotesByDate[dateIso] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return !note.isEmpty
    }

    /// Number of distinct dates on which the user has logged at least one manual Diario entry.
    var totalManualDiarioDaysLogged: Int {
        ensureDerivedCacheFresh(observing: .journal)
        if let hit = cachedTotalManualDiarioDays { return hit }
        let validIds = allTrackableManualHabitIds
        var dates = Set<String>()
        for (iso, map) in journalCheckinsByDate {
            if validIds.contains(where: { (map[$0] ?? .unset) != .unset }) {
                dates.insert(iso)
            }
        }
        for iso in journalMoodByDate.keys { dates.insert(iso) }
        for (iso, g) in hydrationGlassesByDate where g > 0 { dates.insert(iso) }
        for (iso, m) in manualNutrientsByDate where (m["hidratacion_extra_ml"] ?? 0) > 0 { dates.insert(iso) }
        for (iso, n) in journalNotesByDate where !n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { dates.insert(iso) }
        let count = dates.count
        cachedTotalManualDiarioDays = count
        return count
    }

    /// Calendar span (in days, inclusive) from the user's earliest manual Diario entry up to today (independent of selected day browsing).
    var manualDiarioSpanDays: Int {
        ensureDerivedCacheFresh(observing: .journal)
        if let hit = cachedManualDiarioSpanDays { return hit }
        let validIds = allTrackableManualHabitIds
        var earliestIso: String? = nil
        for (iso, map) in journalCheckinsByDate {
            if validIds.contains(where: { (map[$0] ?? .unset) != .unset }) {
                if earliestIso == nil || iso < earliestIso! { earliestIso = iso }
            }
        }
        for iso in journalMoodByDate.keys {
            if earliestIso == nil || iso < earliestIso! { earliestIso = iso }
        }
        guard let firstIso = earliestIso, let firstDate = isoFormatter.date(from: firstIso) else {
            cachedManualDiarioSpanDays = 0
            return 0
        }
        let cal = Calendar.current
        let diff = cal.dateComponents([.day], from: cal.startOfDay(for: firstDate), to: cal.startOfDay(for: Date())).day ?? 0
        let span = max(diff + 1, 1)
        cachedManualDiarioSpanDays = span
        return span
    }

    func automaticHabitState(id: String, day: RealBiometricDaySummary?) -> JournalCheckState {
        guard let d = day else { return .unset }
        let todayIso = isoFormatter.string(from: Date())
        let isPastDay = d.dateIso < todayIso
        switch id {
        case "a_steps":
            guard let s = d.stepsCount else { return .unset }
            if s >= 10000 { return .yes }
            return isPastDay ? .no : .unset
        case "a_cardio":
            let cardioMin = d.workouts.filter { $0.categoryLabel != "Fuerza" }.reduce(0) { $0 + $1.durationMin }
            if cardioMin >= 20 { return .yes }
            if d.workouts.isEmpty && d.activeKcal == nil && d.stepsCount == nil { return .unset }
            return isPastDay ? .no : .unset
        case "a_strength":
            if d.strengthMinutes >= 20 { return .yes }
            if d.workouts.isEmpty && d.strengthMinutes == 0 && d.activeKcal == nil && d.stepsCount == nil { return .unset }
            return isPastDay ? .no : .unset
        case "a_daylight":
            guard let dl = d.daylightMinutes else { return .unset }
            if dl >= 20 { return .yes }
            return isPastDay ? .no : .unset
        case "a_z2":
            let totalZ = d.hrZoneMinutes.reduce(0, +)
            guard totalZ > 0 else { return .unset }
            if (d.hrZoneMinutes.count > 1 ? d.hrZoneMinutes[1] : 0) >= 30 { return .yes }
            return isPastDay ? .no : .unset
        case "a_stress":
            guard let st = d.stressScore else { return .unset }
            if st >= 50 { return .yes }
            return isPastDay ? .no : .unset
        case "a_strain":
            guard let st = d.strainPct, d.recoveryPct != nil else { return .unset }
            let upper = personalizedEffortTarget(for: d.dateIso, includeCardioLoad: false).range.upperBound * 100.0
            if Double(st) > upper { return .yes }
            return isPastDay ? .no : .unset
        case "a_noise":
            guard d.hasRecordedSleep, let n = d.sleepNoiseOver50Db else { return .unset }
            return n ? .yes : .no
        default:
            return .unset
        }
    }

    /// Classifies habits that belong to the sleep session ending on morning `D` (shown under "Hábitos de sueño · ayer – hoy")
    /// vs daytime habits of day `D` that causally affect the following night (`D+1`).
    func isSameMorningNightHabit(_ habitId: String) -> Bool {
        if habitId == "a_noise" || habitId == "nocturnal_noise" || habitId == "cool_room"
            || habitId == "hot_room" || habitId == "slept_away_home" || habitId == "woken_by_child" {
            return true
        }
        if let item = JournalCatalog.byId[habitId] {
            if item.section == .sleepHabits {
                return habitId != "morning_sun" && habitId != "nap"
            }
            return false
        }
        if let custom = customJournalHabits.first(where: { $0.id == habitId }) {
            return custom.isNightHabit
        }
        return false
    }

    /// Anchors Diario Insights strictly to the latest COMPLETE physiological outcome day (never `selectedDate`,
    /// and never an unfinished midnight day at 00:30 before sleep is recorded or before daytime stress closes).
    func resolvedJournalInsightsAnchorDate(for target: JournalImpactTarget, referenceNow: Date = Date()) -> Date {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: referenceNow)
        let todayIso = isoFormatter.string(from: todayStart)

        let bestIso: String? = activeHistory.keys
            .filter { iso in
                switch target {
                case .stress:
                    // Daytime stress is only complete once the calendar day has closed (`iso < todayIso`).
                    guard iso < todayIso else { return false }
                    return activeHistory[iso]?.stressScore != nil
                case .recovery:
                    guard iso <= todayIso else { return false }
                    return validRecoveryPct(for: activeHistory[iso]) != nil
                case .sleep:
                    guard iso <= todayIso else { return false }
                    return validSleepPct(for: activeHistory[iso]) != nil
                case .hrv:
                    guard iso <= todayIso else { return false }
                    guard let d = activeHistory[iso], (iso < todayIso || d.hasRecordedSleep), let h = d.hrvMs, h.isFinite, h > 2.0 else { return false }
                    return true
                }
            }
            .max()

        if let bestIso, let dt = AppFormatters.parseIsoDay(bestIso, calendar: cal) {
            return cal.startOfDay(for: dt)
        }
        return cal.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart
    }

    func journalInsightsAnchorDateLabel(for target: JournalImpactTarget) -> String {
        let dt = resolvedJournalInsightsAnchorDate(for: target)
        return AppFormatters.dMMM.string(from: dt).replacingOccurrences(of: ".", with: "")
    }

    /// High-precision causal Diario Insights engine:
    /// 1. Anchors strictly to the latest COMPLETE physiological outcome day (immune to 00:30 partial days & `selectedDate` browsing).
    /// 2. Uses a 14-day pre-window baseline buffer so ALL days in the active window (including 30d) have a valid personal rolling median baseline.
    /// 3. Aligns daytime habits causally (`D → D+1` for Recovery/Sleep/HRV; closed `D → D` for Stress) and nocturnal sleep habits to their actual morning (`night D → morning D`).
    /// 4. Applies adaptive ridge confounder adjustment (prior strain, sleep duration, weekend) + robust MAD winsorization (±2.5σ) + Normal-Normal Empirical Bayes shrinkage + Welch t-test + Benjamini-Hochberg FDR.
    func computeJournalImpacts(for target: JournalImpactTarget, windowDays: Int = 90) -> [JournalHabitImpactItem] {
        ensureDerivedCacheFresh(observing: [.biometrics, .journal, .nutrition, .fitness])
        let cacheKey = "\(target.rawValue)#\(windowDays)"
        if let hit = cachedJournalImpacts[cacheKey] {
            return hit
        }
        let hasUserFilledForm = totalManualDiarioDaysLogged > 0
        let cal = Calendar.current
        let anchor = resolvedJournalInsightsAnchorDate(for: target)
        let anchorIso = isoFormatter.string(from: anchor)
        let todayIso = isoFormatter.string(from: Date())

        // Clamp `all` (3650d) cleanly to the user's real history span (min 30d, max 1095d) for speed & exactness.
        let effectiveWindow: Int = {
            if windowDays >= 365 {
                let earliestBioIso = activeHistory.keys.min()
                let earliestJournalIso = journalCheckinsByDate.keys.min()
                let earliestIso = [earliestBioIso, earliestJournalIso].compactMap { $0 }.min()
                if let eIso = earliestIso, let eDt = AppFormatters.parseIsoDay(eIso, calendar: cal) {
                    let span = (cal.dateComponents([.day], from: cal.startOfDay(for: eDt), to: anchor).day ?? 30) + 1
                    return min(max(span, 30), min(windowDays, 1095))
                }
                return 365
            }
            return min(max(windowDays, 14), 730)
        }()

        // Pre-window buffer: 14 days for trailing personal baseline + 1 extra day so the first active outcome day
        // always has its preceding daytime habit day (`outcomeIdx - 1`) in bounds.
        let preBuffer = 15
        let totalDays = preBuffer + effectiveWindow
        var allIsos: [String] = []
        allIsos.reserveCapacity(totalDays)
        for back in (0..<totalDays).reversed() {
            if let d = cal.date(byAdding: .day, value: -back, to: anchor) {
                allIsos.append(isoFormatter.string(from: d))
            }
        }
        guard allIsos.count > preBuffer else { return [] }

        // 1. Outcome value indexed directly by the OUTCOME calendar day `k` (allIsos[k])
        var rawOutcomes: [Double?] = Array(repeating: nil, count: allIsos.count)
        for k in 0..<allIsos.count {
            let iso = allIsos[k]
            let day = activeHistory[iso]
            switch target {
            case .recovery:
                if let v = validRecoveryPct(for: day) { rawOutcomes[k] = Double(v) }
            case .sleep:
                if let v = validSleepPct(for: day) { rawOutcomes[k] = Double(v) }
            case .hrv:
                if let d = day, (iso < todayIso || d.hasRecordedSleep), let v = d.hrvMs, v.isFinite, v > 2.0 { rawOutcomes[k] = v }
            case .stress:
                if let v = day?.stressScore { rawOutcomes[k] = Double(v) }
            }
        }

        // Fallback personal center across active window if a brand-new user has < 5 pre-buffer days
        let activeWindowValidOutcomes = (preBuffer..<allIsos.count).compactMap { rawOutcomes[$0] }
        let fallbackCenter = WhoopPhysiologyEngine.robustMedian(activeWindowValidOutcomes)

        // 2. Consistent personal 14-day rolling robust-median baseline detrending for EVERY active-window outcome day
        var detrendedByOutcomeIso: [String: Double] = [:]
        detrendedByOutcomeIso.reserveCapacity(effectiveWindow)
        var confounderObs: [(dateIso: String, value: Double, prevStrainPct: Double?, sleepMin: Double?, isWeekend: Bool)] = []
        confounderObs.reserveCapacity(effectiveWindow)

        for k in preBuffer..<allIsos.count {
            guard let cur = rawOutcomes[k] else { continue }
            let outcomeIso = allIsos[k]
            let trailStart = max(0, k - 14)
            var trail: [Double] = []
            trail.reserveCapacity(14)
            for j in trailStart..<k {
                if let v = rawOutcomes[j] { trail.append(v) }
            }
            let baseCenter: Double? = (trail.count >= 5) ? WhoopPhysiologyEngine.robustMedian(trail) : fallbackCenter
            guard let baseline = baseCenter else { continue }
            let centered = cur - baseline
            detrendedByOutcomeIso[outcomeIso] = centered

            // Confounders causing morning `outcomeIso`: prior-day strain (or same-day strain for stress),
            // sleep duration of `outcomeIso` (when target != .sleep), and weekend indicator.
            let strainSourceIso = (target == .stress) ? outcomeIso : allIsos[k - 1]
            let prevStrain = activeHistory[strainSourceIso]?.strainPct.map { Double($0) }
            let sleepMin: Double? = (target != .sleep) ? activeHistory[outcomeIso]?.asleepMinutes.map { Double($0) } : nil
            let isWknd: Bool = {
                guard let dt = AppFormatters.parseIsoDay(outcomeIso, calendar: cal) else { return false }
                let wd = cal.component(.weekday, from: dt)
                return wd == 1 || wd == 7
            }()
            confounderObs.append((
                dateIso: outcomeIso,
                value: centered,
                prevStrainPct: prevStrain,
                sleepMin: sleepMin,
                isWeekend: isWknd
            ))
        }

        // 3. Adaptive ridge confounder residualization + robust MAD winsorization (±2.5σ)
        let didAdjustConfounders = confounderObs.count >= 12
        let preWinsorResiduals: [String: Double] = didAdjustConfounders
            ? WhoopPhysiologyEngine.residualizeMetricForConfounders(observations: confounderObs)
            : detrendedByOutcomeIso

        let (minScaleFloor, priorSigma): (Double, Double) = {
            switch target {
            case .recovery: return (6.0, 6.0)
            case .sleep: return (6.0, 6.0)
            case .hrv: return (5.0, 6.0)
            case .stress: return (6.0, 7.0)
            }
        }()
        let finalResidualsByOutcomeIso = WhoopPhysiologyEngine.winsorizeRobustResiduals(
            preWinsorResiduals,
            minScaleFloor: minScaleFloor,
            zCap: 2.5
        )

        // 4. Precompute true lifetime earliest date & logged day count per explicit manual habit so viewing
        //    the 30-day window NEVER falsely re-locks a habit that has 30+ real days of history!
        var earliestExplicitByHabit: [String: String] = [:]
        var lifetimeExplicitCountByHabit: [String: Int] = [:]
        for (iso, map) in journalCheckinsByDate where iso <= anchorIso {
            for (hid, st) in map where st != .unset {
                lifetimeExplicitCountByHabit[hid, default: 0] += 1
                if let prev = earliestExplicitByHabit[hid] {
                    if iso < prev { earliestExplicitByHabit[hid] = iso }
                } else {
                    earliestExplicitByHabit[hid] = iso
                }
            }
        }
        let earliestHistoryBioIso = activeHistory.keys.filter { $0 <= anchorIso }.min()

        var items: [JournalHabitImpactItem] = []
        var fdrInput: [(id: String, pValue: Double)] = []
        var tStatByHabitId: [String: Double] = [:]

        for entry in allCatalogAndCustomEntries {
            // Skip pure tautology: "50+ puntuación del Estrés" predicting same-day Stress score
            if target == .stress && entry.id == "a_stress" { continue }

            let sameMorningNight = isSameMorningNightHabit(entry.id)
            let useSameDayAlignment = (target == .stress) || sameMorningNight
            let alignmentLabel: String = {
                if target == .stress { return "Mismo día cerrado" }
                return sameMorningNight ? "Misma noche" : "D → D+1"
            }()

            var yesVals: [Double] = []
            var noVals: [Double] = []
            var windowFirstLoggedIso: String? = nil
            var windowLoggedDays = 0

            for k in preBuffer..<allIsos.count {
                let outcomeIso = allIsos[k]
                let habitIdx = useSameDayAlignment ? k : (k - 1)
                let habitIso = allIsos[habitIdx]

                let state: JournalCheckState
                if entry.isAuto {
                    guard hasUserFilledForm, let day = activeHistory[habitIso] else { continue }
                    state = automaticHabitState(id: entry.id, day: day)
                } else {
                    state = effectiveJournalHabitState(id: entry.id, for: habitIso).state
                }

                guard state != .unset else { continue }
                if windowFirstLoggedIso == nil { windowFirstLoggedIso = habitIso }
                windowLoggedDays += 1

                guard let residual = finalResidualsByOutcomeIso[outcomeIso] else { continue }
                if state == .yes {
                    yesVals.append(residual)
                } else if state == .no {
                    noVals.append(residual)
                }
            }

            // Determine true tracking span across lifetime history (fallback to window / bio span for auto habits)
            let trueEarliestIso: String? = {
                let explicitFirst = earliestExplicitByHabit[entry.id]
                let isCatalogAuto = entry.isAuto || (JournalCatalog.byId[entry.id]?.supportsAutoTrack == true)
                if isCatalogAuto && hasUserFilledForm && windowLoggedDays > 0 {
                    return [explicitFirst, windowFirstLoggedIso, earliestHistoryBioIso].compactMap { $0 }.min()
                }
                return [explicitFirst, windowFirstLoggedIso].compactMap { $0 }.min()
            }()

            let spanDays: Int = {
                guard let fIso = trueEarliestIso, let fDate = AppFormatters.parseIsoDay(fIso, calendar: cal) else { return 0 }
                let d = cal.dateComponents([.day], from: cal.startOfDay(for: fDate), to: anchor).day ?? 0
                return max(d + 1, 1)
            }()

            let totalLoggedDays = max(windowLoggedDays, lifetimeExplicitCountByHabit[entry.id] ?? 0)
            let yCount = yesVals.count
            let nCount = noVals.count
            let reachedThreshold = hasUserFilledForm
                && totalLoggedDays >= 4
                && (spanDays >= Self.diarioRequiredTrackingDays || totalLoggedDays >= Self.diarioRequiredTrackingDays)

            let eb = WhoopPhysiologyEngine.computeEmpiricalBayesHabitEffect(
                yesValues: yesVals,
                noValues: noVals,
                priorSigma: priorSigma
            )

            let tier: JournalReliabilityTier
            let impact: Int
            var pVal: Double? = nil
            var sig95 = false
            var statBadge: String? = nil
            var moe: Int? = nil

            if reachedThreshold && yCount >= 5 && nCount >= 5, let eb {
                tier = .high
                impact = Int(eb.shrunkMeanDiff.rounded())
                pVal = eb.welch.pValue
                sig95 = eb.welch.isSignificant95
                moe = max(1, Int(eb.marginOfError95.rounded()))
                tStatByHabitId[entry.id] = abs(eb.welch.tStatistic)
                if eb.welch.pValue < 0.01 {
                    statBadge = "Muy fiable (p < 0,01)"
                } else if eb.welch.pValue < 0.05 {
                    statBadge = "Significativo (p < 0,05)"
                } else if eb.welch.pValue < 0.15 {
                    statBadge = "Tendencia leve"
                } else {
                    statBadge = "Sin efecto claro"
                }
                fdrInput.append((id: entry.id, pValue: eb.welch.pValue))
            } else if reachedThreshold && yCount >= 2 && nCount >= 2, let eb {
                tier = .low
                impact = Int(eb.shrunkMeanDiff.rounded())
                pVal = eb.welch.pValue
                moe = max(1, Int(eb.marginOfError95.rounded()))
                tStatByHabitId[entry.id] = abs(eb.welch.tStatistic)
                statBadge = "Preliminar"
            } else {
                tier = .locked
                impact = 0
            }

            items.append(JournalHabitImpactItem(
                id: entry.id,
                emoji: entry.emoji,
                title: entry.title,
                impactPct: impact,
                yesCount: yCount,
                noCount: nCount,
                loggedDaysCount: totalLoggedDays,
                daysSpanCount: spanDays,
                reliability: tier,
                isAutomatic: entry.isAuto,
                unitSuffix: target.unitSuffix,
                higherIsBetter: target.higherIsBetter,
                pValue: pVal,
                isStatisticallySignificant: sig95,
                statisticalBadge: statBadge,
                fdrQValue: nil,
                isConfounderAdjusted: didAdjustConfounders,
                marginOfError: moe,
                rawImpactDelta: eb?.rawMeanDiff,
                shrinkageWeight: eb?.shrinkageWeight,
                anchorDateIso: anchorIso,
                causalAlignmentLabel: alignmentLabel
            ))
        }

        // 5. Benjamini-Hochberg FDR multiple-testing control across all high-tier habits
        if fdrInput.count >= 2 {
            let qMap = WhoopPhysiologyEngine.applyBenjaminiHochbergFDR(pValues: fdrInput)
            for idx in 0..<items.count where items[idx].reliability == .high {
                if let q = qMap[items[idx].id] {
                    items[idx].fdrQValue = q
                    items[idx].isStatisticallySignificant = (q < 0.10)
                    if q < 0.05 {
                        items[idx].statisticalBadge = "Muy fiable (FDR q<0,05)"
                    } else if q < 0.10 {
                        items[idx].statisticalBadge = "Significativo (q<0,10)"
                    } else if (items[idx].pValue ?? 1.0) < 0.05 {
                        items[idx].statisticalBadge = "Tendencia probable"
                    } else if (items[idx].pValue ?? 1.0) < 0.15 {
                        items[idx].statisticalBadge = "Tendencia leve"
                    } else {
                        items[idx].statisticalBadge = "Sin efecto claro"
                    }
                }
            }
        }

        let sortedItems = items.sorted { a, b in
            if a.reliability != b.reliability {
                let rank: (JournalReliabilityTier) -> Int = { $0 == .high ? 0 : ($0 == .low ? 1 : 2) }
                return rank(a.reliability) < rank(b.reliability)
            }
            if a.reliability == .high {
                // Prioritize statistically significant drivers over noise/flat habits
                let evidenceRank: (JournalHabitImpactItem) -> Int = { item in
                    if item.isStatisticallySignificant { return 0 }
                    if (item.pValue ?? 1.0) < 0.15 { return 1 }
                    return 2
                }
                let ra = evidenceRank(a)
                let rb = evidenceRank(b)
                if ra != rb { return ra < rb }
            }
            if a.reliability != .locked && abs(a.impactPct) != abs(b.impactPct) {
                return abs(a.impactPct) > abs(b.impactPct)
            }
            if a.reliability != .locked {
                let ta = Int(((tStatByHabitId[a.id] ?? 0) * 100.0).rounded())
                let tb = Int(((tStatByHabitId[b.id] ?? 0) * 100.0).rounded())
                if ta != tb { return ta > tb }
            }
            if a.isAutomatic != b.isAutomatic {
                return !a.isAutomatic // Show manual habits first when locked
            }
            let totalA = a.yesCount + a.noCount
            let totalB = b.yesCount + b.noCount
            if totalA != totalB {
                return totalA > totalB
            }
            return a.id < b.id
        }
        cachedJournalImpacts[cacheKey] = sortedItems
        return sortedItems
    }

    /// Compact summary of 90-day and 6-month (180d) Journal habit correlations across Recovery, HRV, Sleep & Stress for AI context.
    func computeLongTermJournalTrendsSummaryForAI() -> [[String: Any]] {
        var rows: [[String: Any]] = []
        for (winLabel, winDays) in [("90d", 90), ("6m", 180)] {
            for tgt in [JournalImpactTarget.recovery, .hrv, .sleep, .stress] {
                let top = computeJournalImpacts(for: tgt, windowDays: winDays)
                    .filter { item in
                        guard item.reliability != .locked else { return false }
                        let hasEffect = abs(item.impactPct) >= 2
                        let notable = item.isStatisticallySignificant || (item.pValue ?? 1.0) < 0.20 || item.reliability == .low
                        return hasEffect && notable
                    }
                    .prefix(3)
                for item in top {
                    var row: [String: Any] = [
                        "ventana": winLabel,
                        "habito": item.title,
                        "metrica": tgt.rawValue,
                        "impacto": item.formattedImpactText,
                        "fiabilidad": item.statisticalBadge ?? "Preliminar",
                        "significativo": item.isStatisticallySignificant,
                        "dias_si": item.yesCount,
                        "dias_no": item.noCount
                    ]
                    if let moe = item.marginOfError { row["margen_error"] = "±\(moe)\(item.unitSuffix)" }
                    if let align = item.causalAlignmentLabel { row["alineacion"] = align }
                    if let cutoff = item.anchorDateIso { row["datos_cerrados_hasta"] = cutoff }
                    rows.append(row)
                }
            }
        }
        return rows
    }

    // MARK: - User Actions & Date Selection

    func completeOnboarding(_ profile: UserPhysiologyProfile) {
        var p = profile
        p.onboardingCompleted = true
        p.profileSetupVersion = max(p.profileSetupVersion, 2)
        userProfile = p
        syncHealthKitConfiguration()
        recomputeMetricsForCurrentProfile()
        persistState()
    }

    func replayOnboarding() {
        userProfile.onboardingCompleted = false
        persistState()
    }

    func updateProfile(_ profile: UserPhysiologyProfile) {
        var p = profile
        p.ageYears = p.effectiveAgeYears
        userProfile = p
        syncHealthKitConfiguration()
        recomputeMetricsForCurrentProfile()
        persistState()
    }

    /// Recalculates Sleep Score, Sleep Debt, Recovery %, Strain % / Strain 21, Workout Strain,
    /// and Energy Bank across stored days immediately whenever age/birthDate, sex, height, or weight changes!
    func recomputeMetricsForCurrentProfile() {
        // When immutable dual-layer raw sources exist, delegate to the single unified commutative reconciler (M1 + M2 + M3)!
        if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
            let config = makeReconcileConfig()
            realHistory = DualSensorFusionEngine.reconcileHistory(
                watchRawByDate: watchRawByDate,
                whoopCacheByDate: whoopSensorCacheByDate,
                existingHistory: realHistory,
                config: config
            )
            physiologyCalibrationVersion = Self.currentPhysiologyCalibrationVersion
            sectionCoachingCache.removeAll()
            dataRevision += 1
            return
        }
        let profile = userProfile
        let observedPeak = WhoopPhysiologyEngine.computeObservedPeakHrBpm(
            history: Array(realHistory.values),
            profile: profile
        )
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(
            profile: profile,
            observedPeakHrBpm: observedPeak
        )
        let targetSleepMin = norms.sleepTargetHours * 60.0
        let maxHr = Double(norms.maxHrBpm)
        let respCenter = (norms.respLowRpm + norms.respHighRpm) / 2.0

        if !realHistory.isEmpty {
            let activeMethod = hrvCalculationMethod
            let sortedIsos = realHistory.keys.sorted()
            let learnedBaseSleepMin = WhoopPhysiologyEngine.computeLearnedBaseSleepMinutes(
                history: Array(realHistory.values),
                fallbackMinutes: Int(targetSleepMin.rounded())
            )
            var priorLnHrvBevel: [Double] = []
            var priorLnHrvBevelHighDensity: [Double] = []
            var priorLnHrvWhoop: [Double] = []
            var priorLnHrvWhoopHighDensity: [Double] = []
            var priorLnHrvWhoopBle: [Double] = []
            var priorLnHrvMindful: [Double] = []
            var priorLnHrvSdnn: [Double] = []
            var priorRhr: [Double] = []
            var priorResp: [Double] = []
            var priorSleepSchedules: [(startMinuteOfDay: Int, endMinuteOfDay: Int)] = []
            var runningSleepDebtMin: Double = 0.0
            var prevDayStrain21: Double = 0.0
            var prevDayStrainPct: Int = 0
            var prevDayNapMin: Int = 0
            var prevDayNapCredit: Int = 0
            var prevDayDate: Date? = nil
            let cal = Calendar.current
            var histBest1RM: [String: Double] = [:]
            for s in strengthLogs where s.completed && s.weightKg > 0 && s.reps > 0 {
                let k = s.exercise.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let e1rm = s.weightKg * (1.0 + Double(s.reps) / 30.0)
                if e1rm > (histBest1RM[k] ?? 0) { histBest1RM[k] = e1rm }
            }
            var updated: [String: RealBiometricDaySummary] = [:]
            updated.reserveCapacity(realHistory.count)

            for iso in sortedIsos {
                guard var day = realHistory[iso] else { continue }
                let curDate = isoFormatter.date(from: iso)
                if let prevDt = prevDayDate, let cDt = curDate {
                    let gap = cal.dateComponents([.day], from: prevDt, to: cDt).day ?? 1
                    if gap > 1 {
                        runningSleepDebtMin = WhoopPhysiologyEngine.decaySleepDebtAcrossUnrecordedDays(
                            previousDebtMinutes: runningSleepDebtMin,
                            missedDays: gap - 1
                        )
                        prevDayNapMin = 0
                        prevDayNapCredit = 0
                    }
                }
                prevDayDate = curDate

                // 1. Strictly causal Sleep Score, WHOOP Sleep Performance & Cumulative Rolling 7d Sleep Debt (strictly gated on real primary sleep >= 120 min!)
                let stagedMin = (day.deepMinutes ?? 0) + (day.remMinutes ?? 0) + (day.coreMinutes ?? 0)
                let recordedAsleepMin: Int? = {
                    if let a = day.asleepMinutes, a >= RealBiometricDaySummary.minimumPrimarySleepMinutes { return a }
                    if stagedMin >= RealBiometricDaySummary.minimumPrimarySleepMinutes { return stagedMin }
                    return nil
                }()
                let todayNapMin = max(napMinutesByDate[iso] ?? 0, day.detectedNapMinutes ?? 0)
                let todayNapCredit = todayNapMin > 0 ? min(Int((Double(todayNapMin) * 0.85).rounded()), 90) : 0
                if let asleep = recordedAsleepMin {
                    let sleepNeedToday = WhoopPhysiologyEngine.computeDynamicSleepNeed(
                        baseTargetMinutes: learnedBaseSleepMin,
                        accumulatedDebtMinutes: Int(runningSleepDebtMin.rounded()),
                        strain21: prevDayStrain21,
                        strainPct: prevDayStrainPct,
                        napCreditMinutes: prevDayNapCredit,
                        method: activeMethod,
                        goalPct: 100
                    )
                    let awakeCnt = WhoopPhysiologyEngine.computeSleepContinuity(
                        stages: day.sleepSession?.stages ?? [],
                        awakeMinutes: day.awakeMinutes ?? 0
                    ).significantAwakeCount
                    let todaySched: (startMinuteOfDay: Int, endMinuteOfDay: Int)? = {
                        guard let sEp = day.sleepSession?.startEpochSec, let eEp = day.sleepSession?.endEpochSec, eEp > sEp else { return nil }
                        let sc = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(sEp)))
                        let ec = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(eEp)))
                        return ((sc.hour ?? 0) * 60 + (sc.minute ?? 0), (ec.hour ?? 0) * 60 + (ec.minute ?? 0))
                    }()
                    let trailingSchedules = todaySched.map { priorSleepSchedules + [$0] } ?? priorSleepSchedules
                    let consistencyToday = WhoopPhysiologyEngine.computeSleepConsistencyPercent(
                        sessions: trailingSchedules,
                        method: activeMethod
                    )
                    if let ts = todaySched { priorSleepSchedules.append(ts) }

                    day.sleepPerformancePct = WhoopPhysiologyEngine.computeWhoopSleepPerformancePercent(
                        asleepMinutes: asleep,
                        sleepNeedMinutes: sleepNeedToday.totalMin
                    )
                    day.sleepNeedMinutes = sleepNeedToday.totalMin
                    day.sleepPct = WhoopPhysiologyEngine.computeBevelSleepScore(
                        asleepMinutes: asleep,
                        inBedMinutes: day.inBedMinutes,
                        deepMinutes: day.deepMinutes,
                        remMinutes: day.remMinutes,
                        awakeMinutes: day.awakeMinutes,
                        awakeCount: awakeCnt,
                        hrDipPct: day.sleepSession?.hrDipPct,
                        targetMinutes: Double(sleepNeedToday.totalMin),
                        deepTargetPct: norms.deepTargetPct,
                        remTargetPct: norms.remTargetPct,
                        consistencyPct: consistencyToday
                    )
                    let debt = WhoopPhysiologyEngine.updateCumulativeSleepDebt(
                        previousDebtMinutes: runningSleepDebtMin,
                        asleepMinutes: asleep,
                        targetMinutes: Double(learnedBaseSleepMin),
                        napMinutes: prevDayNapMin
                    )
                    runningSleepDebtMin = Double(debt)
                    day.sleepDebtMinutes = debt
                } else {
                    day.asleepMinutes = nil
                    day.inBedMinutes = nil
                    day.deepMinutes = nil
                    day.remMinutes = nil
                    day.coreMinutes = nil
                    day.awakeMinutes = nil
                    day.sleepPct = nil
                    day.sleepPerformancePct = nil
                    day.sleepNeedMinutes = nil
                    day.sleepDebtMinutes = nil
                    day.sleepSession = nil
                    day.recoveryPct = nil
                    let decayedDebt = WhoopPhysiologyEngine.decaySleepDebtAcrossUnrecordedDays(
                        previousDebtMinutes: runningSleepDebtMin,
                        missedDays: 1
                    )
                    runningSleepDebtMin = max(0.0, decayedDebt - Double(prevDayNapCredit))
                }
                prevDayNapMin = todayNapMin
                prevDayNapCredit = todayNapCredit

                // Recompute awake-only stress score when 5m stress samples exist
                if !day.stressSamples5m.isEmpty {
                    day.stressScore = WhoopPhysiologyEngine.computeAwakeDailyStressScore(
                        stressSamples5m: day.stressSamples5m,
                        sleepStartEpoch: day.sleepSession?.startEpochSec,
                        sleepEndEpoch: day.sleepSession?.endEpochSec
                    )
                }

                // 2. Causal Method-Calibrated Recovery % with 5 separate HRV pools (including dedicated WHOOP 4.0/5.0 BLE pool!) + high-density AFib separation + EWMA + Luteal Calibration
                let dayIsMindful = (day.hrvMethodLabel?.uppercased().contains("MINDFULNESS") == true)
                let dayIsWhoopBle = Self.isWhoopBleHrvLabel(day.hrvMethodLabel)
                let dayIsAfibHighDensity = (day.hrvSampleCount ?? 0) >= 12
                let poolMethod = HRVCalculationMethod.inferFromLabel(day.hrvMethodLabel, fallback: activeMethod)
                let activePriorHrv: [Double] = {
                    if dayIsMindful { return priorLnHrvMindful }
                    if dayIsWhoopBle {
                        return priorLnHrvWhoopBle.count >= 7 ? priorLnHrvWhoopBle : (!priorLnHrvWhoopBle.isEmpty ? priorLnHrvWhoopBle : priorLnHrvWhoop)
                    }
                    switch poolMethod {
                    case .appleHealth:
                        return priorLnHrvSdnn
                    case .whoop:
                        return (dayIsAfibHighDensity && priorLnHrvWhoopHighDensity.count >= 7)
                            ? priorLnHrvWhoopHighDensity
                            : priorLnHrvWhoop
                    case .bevel:
                        return (dayIsAfibHighDensity && priorLnHrvBevelHighDensity.count >= 7)
                            ? priorLnHrvBevelHighDensity
                            : priorLnHrvBevel
                    }
                }()
                let effectiveHrvScale = dayIsMindful ? 1.15 : poolMethod.hrvPopulationScale
                let hrvExpected = norms.hrvExpectedMs * effectiveHrvScale
                let lnHrvBase = WhoopPhysiologyEngine.computeRollingBaseline(
                    priorValues: activePriorHrv,
                    populationMean: log(max(hrvExpected, 15.0)),
                    populationSigma: poolMethod.hrvPopulationSigma,
                    floorSigma: poolMethod.hrvFloorSigma,
                    windowDays: activeMethod.baselineWindowDays,
                    useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                    ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
                )
                let rhrBase = WhoopPhysiologyEngine.computeRollingBaseline(
                    priorValues: priorRhr,
                    populationMean: norms.restingHrExpected,
                    populationSigma: WhoopPhysiologyEngine.baselinePopulationRhrSigma,
                    floorSigma: WhoopPhysiologyEngine.baselineFloorRhrSigma,
                    windowDays: activeMethod.baselineWindowDays,
                    useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                    ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
                )
                let respBase = WhoopPhysiologyEngine.computeRollingBaseline(
                    priorValues: priorResp,
                    populationMean: respCenter,
                    populationSigma: WhoopPhysiologyEngine.baselinePopulationRespSigma,
                    floorSigma: WhoopPhysiologyEngine.baselineFloorRespSigma,
                    windowDays: activeMethod.baselineWindowDays,
                    useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                    ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
                )

                let dayDate = curDate ?? Date()
                let lutealActive = WhoopPhysiologyEngine.computeCyclePhase(
                    settings: cycleTrackingSettings,
                    referenceDate: dayDate
                )?.isLutealCalibrationActive == true
                let recoverySleepMetric = (activeMethod == .whoop) ? (day.sleepPerformancePct ?? day.sleepPct) : day.sleepPct

                if day.hasRecordedSleep,
                   let newRec = WhoopPhysiologyEngine.computeBevelRecoveryPercent(
                    hrvMs: day.hrvMs,
                    rhrBpm: day.restingHrBpm,
                    respRpm: day.respRateRpm,
                    spo2Pct: day.spo2Percent,
                    wristTempDeltaC: day.wristTempDeltaC,
                    lnHrvBaseline: lnHrvBase,
                    rhrBaseline: rhrBase,
                    respBaseline: respBase,
                    profile: profile,
                    sleepPct: recoverySleepMetric,
                    method: activeMethod,
                    hrvScaleOverride: effectiveHrvScale,
                    lutealPhaseActive: lutealActive
                   ) {
                    day.recoveryPct = newRec
                } else if !day.hasRecordedSleep {
                    day.recoveryPct = nil
                }

                if let h = day.hrvMs, h > 2.0 {
                    if dayIsMindful {
                        priorLnHrvMindful.append(log(h))
                    } else if dayIsWhoopBle {
                        priorLnHrvWhoopBle.append(log(h))
                    } else {
                        switch poolMethod {
                        case .appleHealth:
                            priorLnHrvSdnn.append(log(h))
                        case .whoop:
                            priorLnHrvWhoop.append(log(h))
                            if dayIsAfibHighDensity { priorLnHrvWhoopHighDensity.append(log(h)) }
                        case .bevel:
                            priorLnHrvBevel.append(log(h))
                            if dayIsAfibHighDensity { priorLnHrvBevelHighDensity.append(log(h)) }
                        }
                    }
                }
                if let r = day.restingHrBpm { priorRhr.append(r) }
                if let rr = day.respRateRpm { priorResp.append(rr) }

                // 3. High-Resolution Sample/Zone TRIMP & Biomechanical Strength Strain
                let rhrRef = day.restingHrBpm ?? rhrBase.mean
                if !day.workouts.isEmpty {
                    day.workouts = day.workouts.map { w in
                        let bioMuscular = WhoopPhysiologyEngine.computeBiomechanicalMuscularLoad(
                            for: w,
                            userWeightKg: profile.weightKg,
                            historicalBest1RMByExercise: histBest1RM
                        )
                        let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
                            durationMin: w.durationMin,
                            kcal: w.kcal,
                            avgHrBpm: w.avgHrBpm,
                            rhrBpm: rhrRef,
                            maxHrBpm: maxHr,
                            banisterB: profile.sex.banisterB,
                            totalSets: w.totalSets ?? 0,
                            totalVolumeKg: w.totalVolumeKg ?? 0,
                            rpe: w.rpe,
                            hrSamples: w.hrSamples,
                            hrZoneSeconds6: w.hrZoneSeconds6,
                            muscularLoadOverride: bioMuscular > 0 ? bioMuscular : nil
                        )
                        var copy = w
                        copy.strainScore = ws.strain21
                        copy.strainPct = ws.strainPct
                        return copy
                    }
                }

                if let st = WhoopPhysiologyEngine.computeBevelStrain(
                    profile: profile,
                    rhrBpm: rhrRef,
                    hrZoneMinutes: day.hrZoneMinutes,
                    workouts: day.workouts,
                    activeKcal: day.activeKcal.map { Double($0) },
                    historicalBest1RMByExercise: histBest1RM,
                    observedPeakHrBpm: observedPeak,
                    hrZone0Minutes: day.hrZone0Minutes,
                    stepsCount: day.stepsCount
                ) {
                    day.strain21 = st.strain21
                    day.strainPct = st.strainPct
                    prevDayStrain21 = st.strain21
                    prevDayStrainPct = st.strainPct
                } else {
                    day.strain21 = nil
                    day.strainPct = nil
                    prevDayStrain21 = 0.0
                    prevDayStrainPct = 0
                }

                updated[iso] = day
            }
            recomputeContinuousEnergy(in: &updated)
            realHistory = updated
        }

        sectionCoachingCache.removeAll()
        dataRevision += 1
    }

    /// Re-integrates the continuous cross-day Body Battery timeline across all stored days
    /// (preserves exact midnight handoff, handles Apple Watch Low Power Mode sleep gaps, and eliminates stale curve seams).
    func recomputeContinuousEnergy(in history: inout [String: RealBiometricDaySummary]) {
        let sortedIsos = history.keys.sorted()
        var prevDayDate: Date? = nil
        var prevDayEndEnergy: Double? = nil
        var prevDayEndEpoch: Int64? = nil
        let cal = Calendar.current

        for (dayIdx, iso) in sortedIsos.enumerated() {
            guard var day = history[iso] else { continue }
            let curDate = AppFormatters.parseIsoDay(iso, calendar: cal)
            let dayStartEp: Int64? = curDate.map { Int64(cal.startOfDay(for: $0).timeIntervalSince1970) }
            let hasRealSleep = (day.sleepSession != nil) || ((day.asleepMinutes ?? 0) > 0)
            let nextSleepStartEp: Int64? = {
                guard dayIdx + 1 < sortedIsos.count else { return nil }
                return history[sortedIsos[dayIdx + 1]]?.sleepSession?.startEpochSec
            }()

            guard !day.stressSamples5m.isEmpty || hasRealSleep else {
                if let lastE = day.energySamples5m.last?.value ?? day.energyBankPercent.map({ Double($0) }) {
                    prevDayEndEnergy = lastE
                    prevDayEndEpoch = day.energySamples5m.last?.epochSec
                    prevDayDate = curDate
                }
                continue
            }

            let isContinuous: Bool = {
                guard let prevE = prevDayEndEnergy, let pDate = prevDayDate, let cDate = curDate, prevE.isFinite else { return false }
                let gapDays = cal.dateComponents([.day], from: pDate, to: cDate).day ?? 99
                guard gapDays == 1 else { return false }
                if let pEp = prevDayEndEpoch, let firstEp = day.stressSamples5m.first?.epochSec {
                    return (firstEp - pEp) <= 24 * 3600
                }
                return true
            }()

            let initialEnergy: Double = {
                if isContinuous, let carried = prevDayEndEnergy {
                    return carried
                }
                if hasRealSleep {
                    return Double(max(min((day.recoveryPct ?? day.sleepPct ?? 65) - 34, 48), 22))
                }
                return Double(max(min((day.recoveryPct ?? 65) - 24, 65), 22))
            }()

            let workoutLoadSpans: [(span: ClosedRange<Int64>, strainPct: Int)] = day.workouts.compactMap { w in
                guard let sp = Self.workoutSpanEpochs(for: w, dayStartEpoch: dayStartEp) else { return nil }
                return (sp, max(w.strainPct, 1))
            }
            let heatLevelToday = (curDate.map { cal.isDateInToday($0) } == true) ? (weatherSnapshot?.heatStressLevel ?? 0) : 0

            let napSpans: [ClosedRange<Int64>] = {
                if let sessions = day.napSessions {
                    return sessions.filter { $0.status == .confirmed }.map { $0.startEpochSec...$0.endEpochSec }
                }
                return (day.detectedNapSpans ?? []).map { $0.startEpochSec...$0.endEpochSec }
            }()
            let stepB = watchRawByDate[iso]?.stepBuckets5m ?? [:]
            let kcalB = watchRawByDate[iso]?.activeKcalBuckets5m ?? [:]
            var motionB: [Int: Double] = [:]
            if let wc = whoopSensorCacheByDate[iso] {
                motionB.reserveCapacity(wc.binsByMinute.count)
                for b in wc.binsByMinute.values {
                    if let m = b.motionDeltaG { motionB[min(max(b.minuteOfDay / 5, 0), 287)] = m }
                }
            }
            let energy5m = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
                stressSamples: day.stressSamples5m,
                startingEnergy: initialEnergy,
                recoveryPct: day.recoveryPct,
                sleepPct: day.sleepPct,
                sleepStartEpoch: day.sleepSession?.startEpochSec,
                sleepEndEpoch: day.sleepSession?.endEpochSec,
                workoutSpans: [],
                asleepMinutes: day.asleepMinutes,
                dayStartEpoch: dayStartEp,
                nextSleepStartEpoch: nextSleepStartEp,
                napSpans: napSpans,
                workoutLoadSpans: workoutLoadSpans,
                heatStressLevel: heatLevelToday,
                stepBuckets5m: stepB,
                activeKcalBuckets5m: kcalB,
                motionBuckets5m: motionB
            )

            if let lastE = energy5m.last {
                day.energySamples5m = energy5m
                day.energyBankPercent = Int(lastE.value.rounded())
                prevDayEndEnergy = lastE.value
                prevDayEndEpoch = lastE.epochSec
                prevDayDate = curDate
                history[iso] = day
            }
        }
    }

    func shiftDay(_ delta: Int) {
        dayOffset = max(dayOffset + delta, 0)
    }

    func selectDayOffset(_ offset: Int) {
        dayOffset = max(offset, 0)
    }

    func selectDate(iso: String) {
        let cal = Calendar.current
        guard let target = AppFormatters.parseIsoDay(iso, calendar: cal) else { return }
        let todayStart = cal.startOfDay(for: Date())
        let targetStart = cal.startOfDay(for: target)
        let diff = cal.dateComponents([.day], from: targetStart, to: todayStart).day ?? 0
        selectDayOffset(max(diff, 0))
    }

    @discardableResult
    func selectWorkoutById(_ id: String, preferredDateIso: String? = nil) -> Bool {
        if let pref = preferredDateIso,
           let wk = activeHistory[pref]?.workouts.first(where: { $0.id == id }) {
            selectDate(iso: pref)
            var enriched = wk
            enriched.dateIso = pref
            selectedWorkoutItem = enriched
            return true
        }
        for iso in activeHistory.keys.sorted(by: >) {
            if let wk = activeHistory[iso]?.workouts.first(where: { $0.id == id }) {
                selectDate(iso: iso)
                var enriched = wk
                enriched.dateIso = iso
                selectedWorkoutItem = enriched
                return true
            }
        }
        return false
    }

    func selectDate(_ date: Date) {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let targetStart = cal.startOfDay(for: date)
        let diff = cal.dateComponents([.day], from: targetStart, to: todayStart).day ?? 0
        dayOffset = max(diff, 0)
    }

    func setDarkMode(_ dark: Bool) {
        BevelColors.isDarkMode = dark
        isDarkModeActive = dark
        persistState()
    }

    func toggleTabVisibility(_ tab: MainTab) {
        if visibleTabs.contains(tab) && visibleTabs.count > 1 {
            visibleTabs.remove(tab)
        } else {
            visibleTabs.insert(tab)
        }
        persistState()
    }

    func setJournalCheck(habitId: String, state: JournalCheckState, for dateIso: String? = nil, eventTime: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        var map = journalCheckinsByDate[iso] ?? [:]
        map[habitId] = state
        journalCheckinsByDate[iso] = map

        if state != .yes {
            // Clearing or marking No removes any optional event timestamp and dosage for this habit on this day
            journalEventTimesByDate[iso]?.removeValue(forKey: habitId)
            if journalEventTimesByDate[iso]?.isEmpty == true {
                journalEventTimesByDate.removeValue(forKey: iso)
            }
            journalQuantitiesByDate[iso]?.removeValue(forKey: habitId)
            if journalQuantitiesByDate[iso]?.isEmpty == true {
                journalQuantitiesByDate.removeValue(forKey: iso)
            }
        } else {
            if let spec = JournalHabitDosageSpec.spec(for: habitId),
               journalQuantitiesByDate[iso]?[habitId] == nil {
                var qMap = journalQuantitiesByDate[iso] ?? [:]
                qMap[habitId] = spec.defaultYesValue
                journalQuantitiesByDate[iso] = qMap
            }
            if let rawTime = eventTime {
                let clean = rawTime.trimmingCharacters(in: .whitespacesAndNewlines)
                if clean.isEmpty {
                    journalEventTimesByDate[iso]?.removeValue(forKey: habitId)
                } else {
                    var tMap = journalEventTimesByDate[iso] ?? [:]
                    tMap[habitId] = clean
                    journalEventTimesByDate[iso] = tMap
                }
            }
        }
        invalidateSectionCoachingCache(sections: [.hoy, .recuperacion, .sueno])
        dataRevision += 1
        persistState()
        if iso == isoFormatter.string(from: Date()) {
            refreshSmartNotificationSchedules(promptPermission: false)
        }
    }

    func journalEventTime(habitId: String, for dateIso: String? = nil) -> String? {
        let iso = dateIso ?? selectedDateIso
        let t = journalEventTimesByDate[iso]?[habitId]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (t?.isEmpty == false) ? t : nil
    }

    func setJournalEventTime(habitId: String, timeLabel: String?, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        let clean = timeLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if clean.isEmpty {
            journalEventTimesByDate[iso]?.removeValue(forKey: habitId)
            if journalEventTimesByDate[iso]?.isEmpty == true {
                journalEventTimesByDate.removeValue(forKey: iso)
            }
        } else {
            var tMap = journalEventTimesByDate[iso] ?? [:]
            tMap[habitId] = clean
            journalEventTimesByDate[iso] = tMap
        }
        dataRevision += 1
        persistState()
    }

    func setJournalMood(_ mood: Int, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        journalMoodByDate[iso] = min(max(mood, 1), 5)
        invalidateSectionCoachingCache(sections: [.hoy, .recuperacion, .sueno])
        dataRevision += 1
        persistState()
        if iso == isoFormatter.string(from: Date()) {
            refreshSmartNotificationSchedules(promptPermission: false)
        }
    }

    func isHabitHidden(_ id: String) -> Bool {
        hiddenJournalHabitIds.contains(id)
    }

    func toggleHabitHidden(_ id: String) {
        if hiddenJournalHabitIds.contains(id) {
            hiddenJournalHabitIds.remove(id)
        } else {
            hiddenJournalHabitIds.insert(id)
        }
        persistState()
    }

    func resetHiddenHabits() {
        hiddenJournalHabitIds.removeAll()
        persistState()
    }

    func addCustomJournalHabit(emoji: String, title: String, isNightHabit: Bool) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let cleanEmoji = emoji.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "✨" : String(emoji.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2))
        let item = CustomJournalHabit(
            id: "custom_\(UUID().uuidString.prefix(8))",
            emoji: cleanEmoji,
            title: cleanTitle,
            isNightHabit: isNightHabit
        )
        customJournalHabits.append(item)
        persistState()
    }

    func deleteCustomJournalHabit(id: String) {
        customJournalHabits.removeAll { $0.id == id }
        hiddenJournalHabitIds.remove(id)
        persistState()
    }

    func journalNote(for dateIso: String? = nil) -> String {
        journalNotesByDate[dateIso ?? selectedDateIso] ?? ""
    }

    func setJournalNote(_ note: String, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            journalNotesByDate.removeValue(forKey: iso)
        } else {
            journalNotesByDate[iso] = trimmed
        }
        invalidateSectionCoachingCache(sections: [.hoy, .recuperacion, .sueno, .estres])
        dataRevision += 1
        persistState()
        if iso == isoFormatter.string(from: Date()) {
            refreshSmartNotificationSchedules(promptPermission: false)
        }
    }

    // MARK: - Quantified Journal Dosages, Auto-Fill & Caffeine Half-Life (Apartado 1.2)

    func journalQuantity(habitId: String, for dateIso: String? = nil) -> Double? {
        let iso = dateIso ?? selectedDateIso
        return journalQuantitiesByDate[iso]?[habitId]
    }

    func setJournalQuantity(habitId: String, quantity: Double?, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        if let q = quantity, q > 0 {
            var qMap = journalQuantitiesByDate[iso] ?? [:]
            qMap[habitId] = q
            journalQuantitiesByDate[iso] = qMap
            var cMap = journalCheckinsByDate[iso] ?? [:]
            cMap[habitId] = .yes
            journalCheckinsByDate[iso] = cMap
        } else {
            journalQuantitiesByDate[iso]?.removeValue(forKey: habitId)
            if journalQuantitiesByDate[iso]?.isEmpty == true {
                journalQuantitiesByDate.removeValue(forKey: iso)
            }
        }
        dataRevision += 1
        persistState()
    }

    /// Automatically populates Diario habits (`caffeine`, `alcohol`, `late_meal`, `added_sugar`) from logged meals without double entry.
    func syncAutoJournalHabits(
        for dateIso: String? = nil,
        clearMissingFromDeletedMeal: Bool = false,
        deletedMeals: [NutritionMealItem] = [],
        deletedHadCaffeine deletedHadCaffeineOverride: Bool? = nil
    ) {
        let iso = dateIso ?? selectedDateIso
        let meals = mealsByDate[iso] ?? []
        if meals.isEmpty && !clearMissingFromDeletedMeal { return }

        var checkMap = journalCheckinsByDate[iso] ?? [:]
        var quantMap = journalQuantitiesByDate[iso] ?? [:]
        var timeMap = journalEventTimesByDate[iso] ?? [:]

        let timing = WhoopPhysiologyEngine.computeCaffeineAndMealTiming(
            meals: meals,
            bedtimeMinutesOfDay: computedSleepPlan.bedtimeHour * 60 + computedSleepPlan.bedtimeMinute
        )

        let explicitCaffeineClearOnly = deletedHadCaffeineOverride == true && deletedMeals.isEmpty
        let deletedHadCaffeine = deletedHadCaffeineOverride ?? (deletedMeals.isEmpty || deletedMeals.contains { ($0.caffeineMg ?? 0) > 0 || $0.title.localizedCaseInsensitiveContains("cafe") || $0.title.localizedCaseInsensitiveContains("espresso") || $0.title.localizedCaseInsensitiveContains("matcha") })
        let deletedHadAlcohol = !explicitCaffeineClearOnly && (deletedMeals.isEmpty || deletedMeals.contains { ($0.alcoholDrinks ?? 0) > 0 })
        let deletedHadSugar = !explicitCaffeineClearOnly && (deletedMeals.isEmpty || deletedMeals.contains { $0.effectiveSugarG > 0 || abs($0.qualityFactors?.excessSugar ?? 0) > 0 })
        let deletedWasLate = !explicitCaffeineClearOnly && (deletedMeals.isEmpty || deletedMeals.contains { m in
            guard let mins = WhoopPhysiologyEngine.parseTimeLabelToMinutes(m.timeLabel) else { return false }
            let rawBed = computedSleepPlan.bedtimeHour * 60 + computedSleepPlan.bedtimeMinute
            // Unwrap post-midnight bedtimes (e.g. 00:30 -> 1470) so deleting a 08:00 breakfast never triggers false `bed - mins < 168`!
            let unwrappedBed = rawBed < 720 ? (rawBed + 1440) : rawBed
            let unwrappedMeal = mins < 360 ? (mins + 1440) : mins
            let delta = unwrappedBed - unwrappedMeal
            return mins >= (20 * 60 + 45) || (delta >= 0 && delta < 168)
        })

        // 1. Caffeine auto-sync
        if timing.totalCaffeineTodayMg >= 25 {
            checkMap["caffeine"] = .yes
            quantMap["caffeine"] = timing.totalCaffeineTodayMg
            if let t = timing.lastCaffeineTimeLabel {
                timeMap["caffeine"] = t
            }
        } else if clearMissingFromDeletedMeal && deletedHadCaffeine {
            checkMap.removeValue(forKey: "caffeine")
            quantMap.removeValue(forKey: "caffeine")
            timeMap.removeValue(forKey: "caffeine")
        }

        // 2. Alcohol auto-sync
        let totalAlc = meals.reduce(0.0) { $0 + ($1.alcoholDrinks ?? 0) }
        if totalAlc >= 0.5 {
            checkMap["alcohol"] = .yes
            quantMap["alcohol"] = totalAlc
            if let lastAlcMeal = meals.first(where: { ($0.alcoholDrinks ?? 0) > 0 }) {
                timeMap["alcohol"] = lastAlcMeal.timeLabel
            }
        } else if clearMissingFromDeletedMeal && deletedHadAlcohol {
            checkMap.removeValue(forKey: "alcohol")
            quantMap.removeValue(forKey: "alcohol")
            timeMap.removeValue(forKey: "alcohol")
        }

        // 3. Late meal auto-sync (meal < 2.8h before bedtime or >= 20:45)
        if let gap = timing.hoursFromLastMealToBedtime, gap < 2.8, let lastT = timing.lastMealTimeLabel {
            checkMap["late_meal"] = .yes
            quantMap["late_meal"] = max(0.5, gap)
            timeMap["late_meal"] = lastT
        } else if let lastT = timing.lastMealTimeLabel,
                  let minDay = WhoopPhysiologyEngine.parseTimeLabelToMinutes(lastT),
                  minDay >= (20 * 60 + 45) {
            checkMap["late_meal"] = .yes
            quantMap["late_meal"] = timing.hoursFromLastMealToBedtime ?? 1.5
            timeMap["late_meal"] = lastT
        } else if clearMissingFromDeletedMeal && deletedWasLate {
            checkMap.removeValue(forKey: "late_meal")
            quantMap.removeValue(forKey: "late_meal")
            timeMap.removeValue(forKey: "late_meal")
        }

        // 4. Added sugar auto-sync
        let totalSugar = meals.reduce(0.0) { $0 + $1.effectiveSugarG }
        let hasExcessSugarFactor = meals.contains { abs($0.qualityFactors?.excessSugar ?? 0) > 0 }
        if hasExcessSugarFactor || totalSugar >= 40 {
            checkMap["added_sugar"] = .yes
        } else if clearMissingFromDeletedMeal && deletedHadSugar {
            checkMap.removeValue(forKey: "added_sugar")
        }

        if checkMap.isEmpty { journalCheckinsByDate.removeValue(forKey: iso) } else { journalCheckinsByDate[iso] = checkMap }
        if quantMap.isEmpty { journalQuantitiesByDate.removeValue(forKey: iso) } else { journalQuantitiesByDate[iso] = quantMap }
        if timeMap.isEmpty { journalEventTimesByDate.removeValue(forKey: iso) } else { journalEventTimesByDate[iso] = timeMap }
    }

    func resolvedManualCaffeine(for dateIso: String) -> (mg: Double?, time: String?) {
        let journalMg = journalQuantitiesByDate[dateIso]?["caffeine"] ?? (journalCheckinsByDate[dateIso]?["caffeine"] == .yes ? 95.0 : nil)
        let manualNutMg = manualNutrientsByDate[dateIso]?["cafeina"] ?? 0.0
        let mealsCaff = (mealsByDate[dateIso] ?? []).compactMap(\.caffeineMg).reduce(0, +)
        // Combine any legacy manual nutrient caffeine + excess Diario caffeine beyond what meals already account for
        let journalExtra = max((journalMg ?? 0.0) - mealsCaff, 0.0)
        let combinedExtra = manualNutMg + (mealsCaff > 0 ? journalExtra : (journalMg ?? 0.0))
        let tm = journalEventTimesByDate[dateIso]?["caffeine"]
        return (combinedExtra > 0.5 ? combinedExtra : nil, tm)
    }

    var caffeineAndMealTimingToday: CaffeineAndMealTimingSnapshot {
        let iso = selectedDateIso
        let meals = mealsByDate[iso] ?? []
        let plan = computedSleepPlan
        let bedMin = plan.bedtimeHour * 60 + plan.bedtimeMinute
        let man = resolvedManualCaffeine(for: iso)
        return WhoopPhysiologyEngine.computeCaffeineAndMealTiming(
            meals: meals,
            bedtimeMinutesOfDay: bedMin,
            manualCaffeineMg: man.mg,
            manualCaffeineTime: man.time,
            halfLifeHours: personalSensitivityTwinSnapshot.caffeineHalfLifeHours
        )
    }
}
