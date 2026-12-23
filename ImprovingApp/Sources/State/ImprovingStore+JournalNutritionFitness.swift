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
        var seen = Set<String>()
        var result: [(id: String, emoji: String, title: String, isAuto: Bool)] = []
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
        JournalCatalog.allItems.filter { isJournalCatalogItemActive($0) }
    }

    var allTrackableManualHabitIds: [String] {
        let activeCatalogIds = activeJournalCatalogItems
            .filter { !$0.isMoodSpecial && !$0.isHydrationSpecial }
            .map(\.id)
        let activeCustomIds = customJournalHabits
            .filter { !hiddenJournalHabitIds.contains($0.id) }
            .map(\.id)
        return activeCatalogIds + activeCustomIds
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
            if let awakeSec = d?.sleepSession?.awakeSeconds, awakeSec >= 25 * 60 { return .yes }
            if dateIso == selectedDateIso, let noc = nocturnalHrMorphology(for: dateIso), noc.silentArousalsCount >= 4 { return .yes }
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
                let t = $0.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
                return t.contains("matcha") || t.contains("te verde")
            }
            return hasMatcha ? .yes : .unset

        case "energy_drink":
            let hasEnergy = dayMeals.contains {
                let t = $0.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
                return t.contains("red bull") || t.contains("monster") || t.contains("energetica") || t.contains("celsius") || t.contains("burn")
            }
            return hasEnergy ? .yes : .unset

        case "sugary_drinks":
            let hasSugary = dayMeals.contains {
                let t = $0.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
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
            if let delta = d?.wristTempDeltaC {
                return delta >= 1.0 ? .yes : .unset
            }
            if dateIso == selectedDateIso, let dt = resolvedWristTempDeltaC(for: d), dt >= 1.0 {
                return .yes
            }
            return .unset

        default:
            return .unset
        }
    }

    private func mealTextContains(_ raw: String, keywords: [String]) -> Bool {
        let norm = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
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
        return dates.count
    }

    /// Calendar span (in days, inclusive) from the user's earliest manual Diario entry to `selectedDate`.
    var manualDiarioSpanDays: Int {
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
        guard let firstIso = earliestIso, let firstDate = isoFormatter.date(from: firstIso) else { return 0 }
        let cal = Calendar.current
        let diff = cal.dateComponents([.day], from: cal.startOfDay(for: firstDate), to: cal.startOfDay(for: selectedDate)).day ?? 0
        return max(diff + 1, 1)
    }

    func automaticHabitState(id: String, day: RealBiometricDaySummary?) -> JournalCheckState {
        guard let d = day else { return .unset }
        switch id {
        case "a_steps":
            guard let s = d.stepsCount else { return .unset }
            return s >= 10000 ? .yes : .no
        case "a_cardio":
            let cardioMin = d.workouts.filter { $0.categoryLabel != "Fuerza" }.reduce(0) { $0 + $1.durationMin }
            if d.workouts.isEmpty && d.activeKcal == nil && d.stepsCount == nil { return .unset }
            return cardioMin >= 20 ? .yes : .no
        case "a_strength":
            if d.workouts.isEmpty && d.strengthMinutes == 0 && d.activeKcal == nil && d.stepsCount == nil { return .unset }
            return d.strengthMinutes >= 20 ? .yes : .no
        case "a_daylight":
            guard let dl = d.daylightMinutes else { return .unset }
            return dl >= 20 ? .yes : .no
        case "a_z2":
            let totalZ = d.hrZoneMinutes.reduce(0, +)
            guard totalZ > 0 else { return .unset }
            return (d.hrZoneMinutes.count > 1 ? d.hrZoneMinutes[1] : 0) >= 30 ? .yes : .no
        case "a_stress":
            guard let st = d.stressScore else { return .unset }
            return st >= 50 ? .yes : .no
        case "a_strain":
            guard let st = d.strainPct, d.recoveryPct != nil else { return .unset }
            let upper = personalizedEffortTarget(for: d.dateIso, includeCardioLoad: false).range.upperBound * 100.0
            return Double(st) > upper ? .yes : .no
        case "a_noise":
            guard let n = d.sleepNoiseOver50Db else { return .unset }
            return n ? .yes : .no
        default:
            return .unset
        }
    }

    /// Strict 30-day real tracking engine for Diario ✨ Información:
    /// - If the user has NOT filled out the Diario form (0 manual entries logged), ZERO metrics are computed or unlocked!
    /// - Each habit requires at least 30 days of elapsed tracking (daysSpanCount >= 30 || loggedDaysCount >= 30) AND both ✓ and ✕ occurrences before computing impact %.
    func computeJournalImpacts(for target: JournalImpactTarget, windowDays: Int = 90) -> [JournalHabitImpactItem] {
        ensureDerivedCacheFresh(observing: [.biometrics, .journal])
        let cacheKey = "\(target.rawValue)#\(windowDays)"
        if let hit = cachedJournalImpacts[cacheKey] {
            return hit
        }
        let hasUserFilledForm = totalManualDiarioDaysLogged > 0
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: selectedDate)
        let effectiveWindow = min(max(windowDays, 14), 730)
        var windowIsos: [String] = []
        windowIsos.reserveCapacity(effectiveWindow)
        for back in (0..<effectiveWindow).reversed() {
            if let d = cal.date(byAdding: .day, value: -back, to: anchor) {
                windowIsos.append(isoFormatter.string(from: d))
            }
        }

        // Precompute outcome value per calendar index so each day can be detrended against its own trailing 14-day
        // personal baseline (eliminates seasonal drift / vacation / training-block confounding in Diario correlations!)
        var outcomesByIdx: [Double?] = Array(repeating: nil, count: windowIsos.count)
        for idx in 0..<windowIsos.count {
            let iso = windowIsos[idx]
            switch target {
            case .recovery:
                if idx + 1 < windowIsos.count, let v = validRecoveryPct(for: activeHistory[windowIsos[idx + 1]]) {
                    outcomesByIdx[idx] = Double(v)
                }
            case .sleep:
                if idx + 1 < windowIsos.count, let v = validSleepPct(for: activeHistory[windowIsos[idx + 1]]) {
                    outcomesByIdx[idx] = Double(v)
                }
            case .hrv:
                if idx + 1 < windowIsos.count, let nextDay = activeHistory[windowIsos[idx + 1]], let v = nextDay.hrvMs, v > 2 {
                    outcomesByIdx[idx] = v
                }
            case .stress:
                let nextStress = (idx + 1 < windowIsos.count) ? activeHistory[windowIsos[idx + 1]]?.stressScore : nil
                if let v = activeHistory[iso]?.stressScore ?? nextStress {
                    outcomesByIdx[idx] = Double(v)
                }
            }
        }

        // Compute rolling 14-day baseline-centered deviation AND confounder-residualized outcomes
        // (removes prior-day strain, sleep duration, and weekend bias before running Welch t-tests!)
        var detrendedByIdx: [Double?] = Array(repeating: nil, count: windowIsos.count)
        var detrendedCount = 0
        var confounderObs: [(dateIso: String, value: Double, prevStrainPct: Double?, sleepMin: Double?, isWeekend: Bool)] = []
        for idx in 0..<windowIsos.count {
            guard let cur = outcomesByIdx[idx] else { continue }
            let iso = windowIsos[idx]
            let startIdx = max(0, idx - 14)
            var trail: [Double] = []
            if startIdx < idx {
                for j in startIdx..<idx {
                    if let v = outcomesByIdx[j] { trail.append(v) }
                }
            }
            if trail.count >= 7 {
                let baseMean = trail.reduce(0.0, +) / Double(trail.count)
                let baseCentered = cur - baseMean
                detrendedByIdx[idx] = baseCentered
                detrendedCount += 1
                let prevStrain = activeHistory[iso]?.strainPct.map { Double($0) }
                let sleepMin: Double? = {
                    guard target != .sleep else { return nil }
                    let nextOrCurSleep = (idx + 1 < windowIsos.count) ? activeHistory[windowIsos[idx + 1]]?.asleepMinutes : activeHistory[iso]?.asleepMinutes
                    return nextOrCurSleep.map { Double($0) }
                }()
                let isWknd: Bool = {
                    guard let dt = isoFormatter.date(from: iso) else { return false }
                    let wd = cal.component(.weekday, from: dt)
                    return wd == 1 || wd == 7
                }()
                confounderObs.append((dateIso: iso, value: baseCentered, prevStrainPct: prevStrain, sleepMin: sleepMin, isWeekend: isWknd))
            }
        }
        let useRollingDetrend = detrendedCount >= 14
        let residualMap = confounderObs.count >= 14
            ? WhoopPhysiologyEngine.residualizeMetricForConfounders(observations: confounderObs)
            : [:]
        let didAdjustConfounders = !residualMap.isEmpty

        var items: [JournalHabitImpactItem] = []
        var fdrInput: [(id: String, pValue: Double)] = []
        for entry in allCatalogAndCustomEntries {
            var yesVals: [Double] = []
            var noVals: [Double] = []
            var yesDevs: [Double] = []
            var noDevs: [Double] = []
            var firstLoggedIso: String? = nil
            var totalExplicitDays = 0

            for idx in 0..<windowIsos.count {
                let iso = windowIsos[idx]
                let state: JournalCheckState
                if entry.isAuto {
                    guard hasUserFilledForm, let day = activeHistory[iso] else { continue }
                    state = automaticHabitState(id: entry.id, day: day)
                } else {
                    let eff = effectiveJournalHabitState(id: entry.id, for: iso)
                    state = eff.state
                }

                guard state != .unset else { continue }
                if firstLoggedIso == nil { firstLoggedIso = iso }
                totalExplicitDays += 1

                guard let outcome = outcomesByIdx[idx] else { continue }
                let adjustedOutcome = residualMap[iso] ?? detrendedByIdx[idx]

                if state == .yes {
                    yesVals.append(outcome)
                    if let dev = adjustedOutcome { yesDevs.append(dev) }
                } else if state == .no {
                    noVals.append(outcome)
                    if let dev = adjustedOutcome { noDevs.append(dev) }
                }
            }

            let spanDays: Int = {
                guard let fIso = firstLoggedIso, let fDate = isoFormatter.date(from: fIso) else { return 0 }
                let d = cal.dateComponents([.day], from: cal.startOfDay(for: fDate), to: anchor).day ?? 0
                return max(d + 1, 1)
            }()

            let yCount = yesVals.count
            let nCount = noVals.count
            let reachedThreshold = hasUserFilledForm && totalExplicitDays >= 4 && (spanDays >= Self.diarioRequiredTrackingDays || totalExplicitDays >= Self.diarioRequiredTrackingDays)

            // Prefer confounder-adjusted rolling deviations when both groups have >= 4 observations
            let useAdjusted = (useRollingDetrend || didAdjustConfounders) && yesDevs.count >= 4 && noDevs.count >= 4
            let activeYes = useAdjusted ? yesDevs : yesVals
            let activeNo = useAdjusted ? noDevs : noVals
            let welch = WhoopPhysiologyEngine.computeWelchTTest(yesValues: activeYes, noValues: activeNo)

            let tier: JournalReliabilityTier
            let impact: Int
            var pVal: Double? = nil
            var sig95 = false
            var statBadge: String? = nil
            if reachedThreshold && yCount >= 5 && nCount >= 5 {
                tier = .high
                let diffVal = welch?.meanDifference
                    ?? ((activeYes.reduce(0, +) / Double(activeYes.count)) - (activeNo.reduce(0, +) / Double(activeNo.count)))
                impact = Int(diffVal.rounded())
                pVal = welch?.pValue
                sig95 = welch?.isSignificant95 ?? false
                statBadge = welch?.confidenceBadge
                if let pv = pVal { fdrInput.append((id: entry.id, pValue: pv)) }
            } else if reachedThreshold && yCount >= 2 && nCount >= 2 {
                tier = .low
                let diffVal = welch?.meanDifference
                    ?? ((activeYes.reduce(0, +) / Double(activeYes.count)) - (activeNo.reduce(0, +) / Double(activeNo.count)))
                impact = Int(diffVal.rounded())
                pVal = welch?.pValue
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
                loggedDaysCount: totalExplicitDays,
                daysSpanCount: spanDays,
                reliability: tier,
                isAutomatic: entry.isAuto,
                unitSuffix: target.unitSuffix,
                higherIsBetter: target.higherIsBetter,
                pValue: pVal,
                isStatisticallySignificant: sig95,
                statisticalBadge: statBadge,
                fdrQValue: nil,
                isConfounderAdjusted: useAdjusted && didAdjustConfounders
            ))
        }

        // Apply Benjamini-Hochberg FDR multiple-testing correction across all high-tier habits
        if fdrInput.count >= 2 {
            let qMap = WhoopPhysiologyEngine.applyBenjaminiHochbergFDR(pValues: fdrInput)
            for idx in 0..<items.count where items[idx].reliability == .high {
                if let q = qMap[items[idx].id] {
                    items[idx].fdrQValue = q
                    items[idx].isStatisticallySignificant = (q < 0.10)
                    if q < 0.05 {
                        items[idx].statisticalBadge = "Alta (FDR q<0.05)"
                    } else if q < 0.10 {
                        items[idx].statisticalBadge = "Significativo (q<0.10)"
                    } else if (items[idx].pValue ?? 1.0) < 0.05 {
                        items[idx].statisticalBadge = "Tendencia (no supera FDR)"
                    }
                }
            }
        }

        let sortedItems = items.sorted { a, b in
            if a.reliability != b.reliability {
                let rank: (JournalReliabilityTier) -> Int = { $0 == .high ? 0 : ($0 == .low ? 1 : 2) }
                return rank(a.reliability) < rank(b.reliability)
            }
            if a.reliability != .locked && abs(a.impactPct) != abs(b.impactPct) {
                return abs(a.impactPct) > abs(b.impactPct)
            }
            if a.isAutomatic != b.isAutomatic {
                return !a.isAutomatic // Show manual habits first when locked
            }
            return (a.yesCount + a.noCount) > (b.yesCount + b.noCount)
        }
        cachedJournalImpacts[cacheKey] = sortedItems
        return sortedItems
    }

    /// Compact summary of 30-day and 6-month (180d) Journal habit correlations across Recovery, HRV, Sleep & Stress for AI context.
    func computeLongTermJournalTrendsSummaryForAI() -> [[String: Any]] {
        var rows: [[String: Any]] = []
        for (winLabel, winDays) in [("30d", 30), ("6m", 180)] {
            for tgt in [JournalImpactTarget.recovery, .hrv, .sleep, .stress] {
                let top = computeJournalImpacts(for: tgt, windowDays: winDays)
                    .filter { $0.reliability != .locked && abs($0.impactPct) >= 2 }
                    .prefix(3)
                for item in top {
                    rows.append([
                        "ventana": winLabel,
                        "habito": item.title,
                        "metrica": tgt.rawValue,
                        "impacto": item.formattedImpactText,
                        "dias_si": item.yesCount,
                        "dias_no": item.noCount
                    ])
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
                    let awakeCnt = day.sleepSession?.stages.filter { $0.stage == .awake }.count ?? 0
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
                    observedPeakHrBpm: observedPeak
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
            let curDate = isoFormatter.date(from: iso)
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
                for b in wc.sortedBins {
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

    // MARK: - Persisted Nutrition & Nutrient Tracking

    static func normalizedNutrientBucketKey(_ raw: String) -> String {
        let low = raw
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if low.contains("carb") { return "carbohidratos" }
        if low.contains("prote") { return "proteina" }
        if low.contains("gras") || low.contains("fat") { return "grasas" }
        if low.contains("hidra") || low.contains("agua") || low.contains("water") { return "hidratacion" }
        if low.contains("cafe") || low.contains("caff") { return "cafeina" }
        if low.contains("alco") { return "alcohol" }
        if low.contains("fibr") { return "fibra" }
        if low.contains("azuc") || low.contains("sugar") { return "azucar" }
        if low.contains("sodi") { return "sodio" }
        if low.contains("potas") { return "potasio" }
        if low.contains("magnes") { return "magnesio" }
        if low.contains("hierr") || low.contains("iron") { return "hierro" }
        if low.contains("zinc") { return "zinc" }
        if low.contains("vitamina d") || low == "vitd" { return "vitamina_d" }
        if low.contains("calci") { return "calcio" }
        let slug = low
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        return slug.isEmpty ? "otro" : slug
    }

    func manualNutrientAmount(for key: String, dateIso: String? = nil) -> Double {
        let iso = dateIso ?? selectedDateIso
        let bucket = Self.normalizedNutrientBucketKey(key)
        if bucket == "hidratacion" {
            let glassesMl = Double(hydrationGlassesByDate[iso] ?? 0) * 250.0
            let extraMl = manualNutrientsByDate[iso]?["hidratacion_extra_ml"] ?? 0.0
            return max(0, glassesMl + extraMl)
        }
        return max(0, manualNutrientsByDate[iso]?[bucket] ?? 0.0)
    }

    func addNutrientAmount(key: String, amount: Double, dateIso: String? = nil) {
        guard amount > 0 else { return }
        let iso = dateIso ?? selectedDateIso
        let bucket = Self.normalizedNutrientBucketKey(key)
        if bucket == "hidratacion" {
            if abs(amount - 250.0) < 0.1 {
                hydrationGlassesByDate[iso] = (hydrationGlassesByDate[iso] ?? 0) + 1
            } else {
                var dayMap = manualNutrientsByDate[iso] ?? [:]
                dayMap["hidratacion_extra_ml"] = (dayMap["hidratacion_extra_ml"] ?? 0.0) + amount
                manualNutrientsByDate[iso] = dayMap
            }
        } else if bucket == "cafeina" {
            // Route caffeine additions through the pharmacokinetic beverage timeline so NutrientDetailScreen,
            // CaffeineWindowCard, totalCaffeineTodayMg, and Diario always stay 100% synchronized!
            logQuickCaffeineDrink(title: "Café / Cafeína", mg: amount, emoji: "☕", for: iso)
            return
        } else {
            var dayMap = manualNutrientsByDate[iso] ?? [:]
            dayMap[bucket] = (dayMap[bucket] ?? 0.0) + amount
            manualNutrientsByDate[iso] = dayMap
        }
        dataRevision += 1
        persistState()
    }

    func resetNutrientAmount(key: String, dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        let bucket = Self.normalizedNutrientBucketKey(key)
        if bucket == "hidratacion" {
            hydrationGlassesByDate.removeValue(forKey: iso)
            manualNutrientsByDate[iso]?.removeValue(forKey: "hidratacion_extra_ml")
        } else {
            manualNutrientsByDate[iso]?.removeValue(forKey: bucket)
        }
        dataRevision += 1
        persistState()
    }

    func addHydrationGlass() {
        hydrationGlassesByDate[selectedDateIso] = (hydrationGlassesByDate[selectedDateIso] ?? 0) + 1
        invalidateSectionCoachingCache(sections: [.hoy, .energia])
        dataRevision += 1
        persistState()
    }

    func saveMeal(_ meal: NutritionMealItem, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        var list = mealsByDate[iso] ?? []
        if let idx = list.firstIndex(where: { $0.id == meal.id }) {
            list[idx] = meal
        } else {
            list.insert(meal, at: 0)
        }
        mealsByDate[iso] = list
        syncAutoJournalHabits(for: iso)
        invalidateSectionCoachingCache(sections: [.hoy, .energia])
        dataRevision += 1
        persistState()
    }

    func invalidateSectionCoachingCache(sections: [CoachingSection]) {
        let prefixes = sections.map { "\($0.rawValue)_" }
        for k in Array(sectionCoachingCache.keys) {
            if prefixes.contains(where: { k.hasPrefix($0) }) {
                sectionCoachingCache.removeValue(forKey: k)
                sectionCoachingTimestamps.removeValue(forKey: k)
            }
        }
    }

    func deleteMeal(id: String, for dateIso: String? = nil, deletePhotoFromDisk: Bool = true) {
        let iso = dateIso ?? selectedDateIso
        guard var list = mealsByDate[iso] else { return }
        let deletedMeals = list.filter { $0.id == id }
        if deletePhotoFromDisk {
            for m in deletedMeals {
                if let fname = m.photoFilename, !fname.isEmpty {
                    MealPhotoStorage.deletePhoto(filename: fname)
                }
            }
        }
        list.removeAll { $0.id == id }
        if list.isEmpty {
            mealsByDate.removeValue(forKey: iso)
        } else {
            mealsByDate[iso] = list
        }
        syncAutoJournalHabits(for: iso, clearMissingFromDeletedMeal: true, deletedMeals: deletedMeals)
        invalidateSectionCoachingCache(sections: [.hoy, .energia])
        dataRevision += 1
        persistState()
    }

    func addQuickMeal(title: String, kcal: Int, protein: Int, carbs: Int, fat: Int) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        saveMeal(
            NutritionMealItem(
                id: UUID().uuidString,
                title: title,
                timeLabel: f.string(from: Date()),
                kcal: kcal,
                proteinG: protein,
                carbsG: carbs,
                fatG: fat,
                qualityScore: 85
            )
        )
    }

    // MARK: - Smart Local Notifications, Nap Credit & WHOOP Sleep Coach Planner

    var napMinutesToday: Int {
        napMinutes(for: selectedDateIso)
    }

    func napSessions(for dateIso: String) -> [NapSessionRecord] {
        (activeHistory[dateIso]?.napSessions ?? []).sorted { $0.startEpochSec < $1.startEpochSec }
    }

    func confirmedNapSessions(for dateIso: String) -> [NapSessionRecord] {
        napSessions(for: dateIso).filter { $0.status == .confirmed }
    }

    func pendingNapSessions(for dateIso: String) -> [NapSessionRecord] {
        napSessions(for: dateIso).filter { $0.status == .pendingConfirmation }
    }

    var pendingNapSessionsToday: [NapSessionRecord] {
        pendingNapSessions(for: selectedDateIso)
    }

    var confirmedNapSessionsToday: [NapSessionRecord] {
        confirmedNapSessions(for: selectedDateIso)
    }

    func napMinutes(for dateIso: String) -> Int {
        let sessions = activeHistory[dateIso]?.napSessions
        if let sessions, !sessions.isEmpty {
            let confirmedSum = sessions.filter { $0.status == .confirmed }.reduce(0) { $0 + $1.durationMinutes }
            let hasManualSession = sessions.contains { $0.source == .manual }
            if hasManualSession {
                return confirmedSum
            }
            let legacyManual = napMinutesByDate[dateIso] ?? 0
            return confirmedSum > 0 ? max(confirmedSum, legacyManual) : legacyManual
        }
        let manual = napMinutesByDate[dateIso] ?? 0
        let auto = activeHistory[dateIso]?.detectedNapMinutes ?? 0
        return max(manual, auto)
    }

    func napCreditMinutes(for dateIso: String) -> Int {
        let mins = napMinutes(for: dateIso)
        guard mins > 0 else { return 0 }
        // WHOOP-style nap credit: ~85% restorative credit, capped at 90 min so main circadian sleep stays protected
        return min(Int((Double(mins) * 0.85).rounded()), 90)
    }

    private func syncConfirmedNapAggregates(in day: inout RealBiometricDaySummary) {
        let confirmed = (day.napSessions ?? []).filter { $0.status == .confirmed }
        if confirmed.isEmpty {
            day.detectedNapMinutes = nil
            day.detectedNapSpans = nil
        } else {
            day.detectedNapMinutes = confirmed.reduce(0) { $0 + $1.durationMinutes }
            day.detectedNapSpans = confirmed.map {
                SleepStageBlock(id: "nap_\($0.id)", stage: .core, startEpochSec: $0.startEpochSec, endEpochSec: $0.endEpochSec)
            }
        }
    }

    func confirmNapSession(id: String, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        guard var day = realHistory[iso], var sessions = day.napSessions,
              let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[idx].status = .confirmed
        sessions[idx].didNotify = true
        day.napSessions = sessions
        syncConfirmedNapAggregates(in: &day)
        realHistory[iso] = day
        LocalNotificationManager.shared.removeDeliveredNapNotification(napId: id)
        if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        } else {
            recomputeContinuousEnergy(in: &realHistory)
            dataRevision += 1
            persistState()
            refreshSmartNotificationSchedules(promptPermission: false)
            publishWidgetSnapshot(triggerReload: true, forceReload: false)
        }
        invalidateSectionCoachingCache(sections: [.hoy, .sueno, .energia])
    }

    func dismissNapSession(id: String, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        guard var day = realHistory[iso], var sessions = day.napSessions,
              let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        if sessions[idx].source == .manual {
            sessions.remove(at: idx)
        } else {
            sessions[idx].status = .dismissed
            sessions[idx].didNotify = true
        }
        day.napSessions = sessions
        syncConfirmedNapAggregates(in: &day)
        realHistory[iso] = day
        LocalNotificationManager.shared.removeDeliveredNapNotification(napId: id)
        if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        } else {
            recomputeContinuousEnergy(in: &realHistory)
            dataRevision += 1
            persistState()
            refreshSmartNotificationSchedules(promptPermission: false)
            publishWidgetSnapshot(triggerReload: true, forceReload: false)
        }
        invalidateSectionCoachingCache(sections: [.hoy, .sueno, .energia])
    }

    func updateNapSession(id: String, startEpochSec: Int64, endEpochSec: Int64, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        guard endEpochSec > startEpochSec,
              var day = realHistory[iso], var sessions = day.napSessions,
              let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        let durMin = min(max(Int((endEpochSec - startEpochSec) / 60), 10), 180)
        sessions[idx].startEpochSec = startEpochSec
        sessions[idx].endEpochSec = endEpochSec
        sessions[idx].durationMinutes = durMin
        sessions[idx].status = .confirmed
        day.napSessions = sessions.sorted { $0.startEpochSec < $1.startEpochSec }
        syncConfirmedNapAggregates(in: &day)
        realHistory[iso] = day
        if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        } else {
            recomputeContinuousEnergy(in: &realHistory)
            dataRevision += 1
            persistState()
            refreshSmartNotificationSchedules(promptPermission: false)
        }
        invalidateSectionCoachingCache(sections: [.hoy, .sueno, .energia])
    }

    func addManualNapSession(startEpochSec: Int64, endEpochSec: Int64, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        guard endEpochSec > startEpochSec else { return }
        let durMin = min(max(Int((endEpochSec - startEpochSec) / 60), 10), 180)
        var day = realHistory[iso] ?? RealBiometricDaySummary(dateIso: iso)
        var sessions = day.napSessions ?? []
        let record = NapSessionRecord(
            id: "nap_manual_\(UUID().uuidString.prefix(8))",
            startEpochSec: startEpochSec,
            endEpochSec: endEpochSec,
            durationMinutes: durMin,
            source: .manual,
            confidencePct: 100,
            status: .confirmed,
            didNotify: true
        )
        sessions.append(record)
        day.napSessions = sessions.sorted { $0.startEpochSec < $1.startEpochSec }
        syncConfirmedNapAggregates(in: &day)
        realHistory[iso] = day
        napMinutesByDate.removeValue(forKey: iso)
        if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        } else {
            recomputeContinuousEnergy(in: &realHistory)
            dataRevision += 1
            persistState()
            refreshSmartNotificationSchedules(promptPermission: false)
        }
        invalidateSectionCoachingCache(sections: [.hoy, .sueno, .energia])
    }

    /// Fires a discreet interactive iOS local notification once for any newly detected nap that finished >= 10 min ago (09:00–22:00).
    func notifyPendingNapsIfNeeded(now: Date = Date(), calendar: Calendar = .current) {
        guard customPersistenceURL == nil else { return }
        guard notificationSettings.autoNapDetectionEnabled && notificationSettings.napDetectionNotificationEnabled else { return }
        let hour = calendar.component(.hour, from: now)
        guard (9..<22).contains(hour) else { return }
        let todayIso = isoFormatter.string(from: now)
        guard var day = realHistory[todayIso], var sessions = day.napSessions else { return }
        let nowEp = Int64(now.timeIntervalSince1970)
        var mutated = false
        var toNotify: [NapSessionRecord] = []
        for idx in sessions.indices {
            if sessions[idx].status == .pendingConfirmation && !sessions[idx].didNotify {
                // Only notify once the user has been awake for >= 10 minutes after nap end (never interrupt sleep!)
                if nowEp - sessions[idx].endEpochSec >= 10 * 60 {
                    sessions[idx].didNotify = true
                    toNotify.append(sessions[idx])
                    mutated = true
                }
            }
        }
        if mutated {
            day.napSessions = sessions
            realHistory[todayIso] = day
            let uName = userProfile.displayFirstName
            for nap in toNotify {
                Task {
                    await LocalNotificationManager.shared.deliverDetectedNapNotification(
                        nap: nap,
                        dateIso: todayIso,
                        userName: uName
                    )
                }
            }
        }
    }

    /// Pure deterministic eligibility & cross-source deduplication filter for post-workout notifications.
    /// Ensures only fresh workouts (ended <= 3h ago, duration >= 8 min) fire, and never double-notifies
    /// when Apple Watch + Apple HealthKit + WHOOP report the same session within ±15 min.
    nonisolated static func selectNewlyFinishedWorkoutsToNotify(
        candidates: [(dateIso: String, workout: EffortEventItem)],
        previousWorkoutIds: Set<String>,
        alreadyNotifiedIds: Set<String>,
        alreadyNotifiedSignatures: [String],
        now: Date
    ) -> [(dateIso: String, workout: EffortEventItem, timeSignature: String)] {
        let nowEp = Int64(now.timeIntervalSince1970)
        let maxAgeSec: Int64 = 3 * 3600
        let maxFutureLeadSec: Int64 = 15 * 60

        func parseSignature(_ sig: String) -> (dateIso: String, startEp: Int64)? {
            let parts = sig.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, let ep = Int64(parts[1]) else { return nil }
            return (String(parts[0]), ep)
        }

        var knownSignatures = alreadyNotifiedSignatures.compactMap(parseSignature)
        var seenIds = alreadyNotifiedIds
        var selected: [(dateIso: String, workout: EffortEventItem, timeSignature: String)] = []

        for item in candidates {
            let w = item.workout
            guard w.durationMin >= 8 else { continue }
            guard !previousWorkoutIds.contains(w.id), !seenIds.contains(w.id) else { continue }
            guard let startEp = w.startEpochSec else { continue }
            let durSec = Int64(max(w.totalDurationSec ?? (w.durationMin * 60), 60))
            let endEp = startEp + durSec
            guard endEp >= nowEp - maxAgeSec && endEp <= nowEp + maxFutureLeadSec else { continue }

            let overlapsExisting = knownSignatures.contains { existing in
                existing.dateIso == item.dateIso && abs(existing.startEp - startEp) <= 15 * 60
            }
            guard !overlapsExisting else { continue }

            let sig = "\(item.dateIso)|\(startEp)"
            seenIds.insert(w.id)
            knownSignatures.append((item.dateIso, startEp))
            selected.append((dateIso: item.dateIso, workout: w, timeSignature: sig))
        }
        return selected
    }

    /// Fires a personalized local notification whenever a fresh workout arrives in `realHistory`
    /// from Apple HealthKit live observer, Apple Watch handoff, or WHOOP BLE auto-detection.
    func notifyNewlyFinishedWorkoutsIfNeeded(
        previousWorkoutIds: Set<String>,
        allowDelivery: Bool = true,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        guard customPersistenceURL == nil else { return }
        guard !isRestoringPersistedState else { return }
        let todayIso = isoFormatter.string(from: now)
        let yesterdayIso = calendar.date(byAdding: .day, value: -1, to: now).map { isoFormatter.string(from: $0) }
        let inspectDates = [todayIso, yesterdayIso].compactMap { $0 }

        var candidates: [(dateIso: String, workout: EffortEventItem)] = []
        for iso in inspectDates {
            if let day = realHistory[iso] {
                for w in day.workouts {
                    candidates.append((dateIso: iso, workout: w))
                }
            }
        }
        guard !candidates.isEmpty else { return }

        if !allowDelivery {
            // Seed IDs silently on initial historical import so past workouts never spam notifications!
            var idSet = Set(notificationSettings.notifiedWorkoutIds)
            for c in candidates {
                if !idSet.contains(c.workout.id) {
                    idSet.insert(c.workout.id)
                    notificationSettings.notifiedWorkoutIds.append(c.workout.id)
                }
                if let startEp = c.workout.startEpochSec {
                    let sig = "\(c.dateIso)|\(startEp)"
                    if !notificationSettings.notifiedWorkoutTimeSignatures.contains(sig) {
                        notificationSettings.notifiedWorkoutTimeSignatures.append(sig)
                    }
                }
            }
            trimNotifiedWorkoutCaches()
            return
        }

        guard notificationSettings.workoutFinishedNotificationEnabled else { return }

        let eligible = Self.selectNewlyFinishedWorkoutsToNotify(
            candidates: candidates,
            previousWorkoutIds: previousWorkoutIds,
            alreadyNotifiedIds: Set(notificationSettings.notifiedWorkoutIds),
            alreadyNotifiedSignatures: notificationSettings.notifiedWorkoutTimeSignatures,
            now: now
        )
        guard !eligible.isEmpty else { return }

        let uName = userProfile.displayFirstName
        for item in eligible {
            notificationSettings.notifiedWorkoutIds.append(item.workout.id)
            notificationSettings.notifiedWorkoutTimeSignatures.append(item.timeSignature)
            let day = realHistory[item.dateIso]
            let recPct = day?.recoveryPct
            let energyPct = day?.energyBankPercent
            let dailyStrain = day?.strainPct
            Task {
                await LocalNotificationManager.shared.deliverWorkoutFinishedNotification(
                    workout: item.workout,
                    dateIso: item.dateIso,
                    userName: uName,
                    recoveryPct: recPct,
                    energyRemainingPct: energyPct,
                    dailyStrainPct: dailyStrain,
                    now: now,
                    calendar: calendar
                )
            }
        }
        trimNotifiedWorkoutCaches()
    }

    func notifySingleFinishedWorkoutIfEligible(
        _ workout: EffortEventItem,
        dateIso: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        guard customPersistenceURL == nil else { return }
        guard !isRestoringPersistedState else { return }
        guard notificationSettings.workoutFinishedNotificationEnabled else { return }
        let eligible = Self.selectNewlyFinishedWorkoutsToNotify(
            candidates: [(dateIso: dateIso, workout: workout)],
            previousWorkoutIds: [],
            alreadyNotifiedIds: Set(notificationSettings.notifiedWorkoutIds),
            alreadyNotifiedSignatures: notificationSettings.notifiedWorkoutTimeSignatures,
            now: now
        )
        guard let item = eligible.first else { return }
        notificationSettings.notifiedWorkoutIds.append(item.workout.id)
        notificationSettings.notifiedWorkoutTimeSignatures.append(item.timeSignature)
        trimNotifiedWorkoutCaches()
        persistState()

        let day = realHistory[item.dateIso]
        let uName = userProfile.displayFirstName
        let recPct = day?.recoveryPct
        let energyPct = day?.energyBankPercent
        let dailyStrain = day?.strainPct
        Task {
            await LocalNotificationManager.shared.deliverWorkoutFinishedNotification(
                workout: item.workout,
                dateIso: item.dateIso,
                userName: uName,
                recoveryPct: recPct,
                energyRemainingPct: energyPct,
                dailyStrainPct: dailyStrain,
                now: now,
                calendar: calendar
            )
        }
    }

    private func trimNotifiedWorkoutCaches() {
        if notificationSettings.notifiedWorkoutIds.count > 80 {
            notificationSettings.notifiedWorkoutIds = Array(notificationSettings.notifiedWorkoutIds.suffix(80))
        }
        if notificationSettings.notifiedWorkoutTimeSignatures.count > 80 {
            notificationSettings.notifiedWorkoutTimeSignatures = Array(notificationSettings.notifiedWorkoutTimeSignatures.suffix(80))
        }
    }

    func logNap(minutes: Int, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        let clamped = min(max(minutes, 0), 180)
        if clamped == 0 {
            napMinutesByDate.removeValue(forKey: iso)
            // Also dismiss any active automatic naps / remove manual naps so «Sin siesta» truly sets 0 min!
            if var day = realHistory[iso], var sessions = day.napSessions {
                sessions = sessions.compactMap { s in
                    if s.source == .manual { return nil }
                    var copy = s
                    copy.status = .dismissed
                    copy.didNotify = true
                    return copy
                }
                day.napSessions = sessions
                syncConfirmedNapAggregates(in: &day)
                realHistory[iso] = day
            }
        } else {
            napMinutesByDate[iso] = clamped
        }
        if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        } else {
            recomputeContinuousEnergy(in: &realHistory)
            dataRevision += 1
            persistState()
            refreshSmartNotificationSchedules(promptPermission: false)
        }
        invalidateSectionCoachingCache(sections: [.hoy, .sueno, .energia])
    }

    func clearNap(for dateIso: String? = nil) {
        logNap(minutes: 0, for: dateIso)
    }

    func setSleepGoalPct(_ pct: Int) {
        let allowed = [70, 85, 100]
        sleepGoalPct = allowed.contains(pct) ? pct : min(max(pct, 70), 100)
        dataRevision += 1
        persistState()
        refreshSmartNotificationSchedules(promptPermission: false)
    }

    var tonightSleepNeedBreakdown: (baseMin: Int, debtMin: Int, strainExtraMin: Int, napCreditMin: Int, goalPct: Int, totalMin: Int) {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness])
        if let hit = cachedTonightSleepNeed { return hit }
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile)
        let fallbackBase = Int((norms.sleepTargetHours * 60.0).rounded())
        let baseMin = WhoopPhysiologyEngine.computeLearnedBaseSleepMinutes(
            history: Array(activeHistory.values),
            fallbackMinutes: fallbackBase
        )
        let todayDate = Date()
        let todayIso = isoFormatter.string(from: todayDate)
        let refDay = activeHistory[todayIso] ?? currentDaySummary
        let debt: Int = {
            if let direct = refDay?.sleepDebtMinutes { return direct }
            let cal = Calendar.current
            for back in 1...7 {
                if let prevDt = cal.date(byAdding: .day, value: -back, to: todayDate) {
                    let prevIso = isoFormatter.string(from: prevDt)
                    if let prevDebt = activeHistory[prevIso]?.sleepDebtMinutes {
                        return Int(WhoopPhysiologyEngine.decaySleepDebtAcrossUnrecordedDays(
                            previousDebtMinutes: Double(prevDebt),
                            missedDays: back
                        ).rounded())
                    }
                }
            }
            return 0
        }()
        let st21 = refDay?.strain21 ?? 0.0
        let stPct = refDay?.strainPct ?? 0
        let napCredit = napCreditMinutes(for: todayIso)
        let res = WhoopPhysiologyEngine.computeDynamicSleepNeed(
            baseTargetMinutes: baseMin,
            accumulatedDebtMinutes: debt,
            strain21: st21,
            strainPct: stPct,
            napCreditMinutes: napCredit,
            method: hrvCalculationMethod,
            goalPct: sleepGoalPct
        )
        cachedTonightSleepNeed = res
        return res
    }

    var computedSleepPlan: ComputedSleepNotificationPlan {
        LocalNotificationManager.computeSleepNotificationPlan(
            wakeHour: notificationSettings.smartAlarmHour,
            wakeMinute: notificationSettings.smartAlarmMinute,
            sleepNeedMinutes: tonightSleepNeedBreakdown.totalMin,
            leadMinutes: notificationSettings.bedtimeLeadMinutes
        )
    }

    var currentWatchAlarmConfig: WatchSmartAlarmConfig {
        notificationSettings.toWatchConfig(
            enabled: smartAlarmEnabled,
            sleepNeedMinutes: tonightSleepNeedBreakdown.totalMin
        )
    }

    func isSmartAlarmArmedOnWatch(now: Date = Date()) -> Bool {
        guard smartAlarmEnabled,
              let targetEp = notificationSettings.smartAlarmWatchArmedTargetEpoch,
              let armedSig = notificationSettings.smartAlarmWatchArmedConfigSignature else {
            return false
        }
        let targetDate = Date(timeIntervalSince1970: targetEp)
        guard targetDate > now.addingTimeInterval(-15 * 60) else { return false }
        return armedSig == currentWatchAlarmConfig.configSignature
    }

    func setSmartAlarmEnabled(_ enabled: Bool, promptPermission: Bool = true) {
        if !enabled && smartAlarmEnabled && whoopFirmwareAlarmSyncEnabled { whoopAlarmDisarmPending = true }
        smartAlarmEnabled = enabled
        if !enabled {
            notificationSettings.smartAlarmWatchArmedTargetEpoch = nil
            notificationSettings.smartAlarmWatchArmedWindowStartEpoch = nil
            notificationSettings.smartAlarmWatchArmedConfigSignature = nil
        }
        persistState()
        refreshSmartNotificationSchedules(promptPermission: promptPermission && enabled)
        pushWatchSnapshotNow(force: true)
    }

    func updateNotificationSettings(_ updated: SmartNotificationSettings, promptPermission: Bool = true) {
        var clean = updated
        clean.smartAlarmWindowMinutes = min(max(clean.smartAlarmWindowMinutes, 0), 30)
        // If user modified alarm timing/mode on iPhone, clear stale Watch armed confirmation until re-armed
        let newSig = clean.toWatchConfig(enabled: smartAlarmEnabled, sleepNeedMinutes: tonightSleepNeedBreakdown.totalMin).configSignature
        if let prevSig = clean.smartAlarmWatchArmedConfigSignature, prevSig != newSig {
            clean.smartAlarmWatchArmedTargetEpoch = nil
            clean.smartAlarmWatchArmedWindowStartEpoch = nil
            clean.smartAlarmWatchArmedConfigSignature = nil
        }
        notificationSettings = clean
        persistState()
        refreshSmartNotificationSchedules(promptPermission: promptPermission)
        pushWatchSnapshotNow(force: true)
    }

    func activeLightsOutDate(now: Date = Date()) -> Date? {
        let wakeIso = SmartWakeEngine.wakeDateIso(forLightsOut: now)
        if let ep = notificationSettings.bedtimeLightsOutEpochByWakeDate[wakeIso] {
            let d = Date(timeIntervalSince1970: ep)
            let age = now.timeIntervalSince(d)
            if age >= -60 && age <= 14 * 3600 { return d }
        }
        return nil
    }

    func beginLightsOutSleep(at date: Date = Date()) {
        let wakeIso = SmartWakeEngine.wakeDateIso(forLightsOut: date)
        var cfg = notificationSettings
        cfg.bedtimeLightsOutEpochByWakeDate[wakeIso] = date.timeIntervalSince1970
        if cfg.bedtimeLightsOutEpochByWakeDate.count > 60 {
            let sortedKeys = cfg.bedtimeLightsOutEpochByWakeDate.keys.sorted()
            for oldKey in sortedKeys.prefix(cfg.bedtimeLightsOutEpochByWakeDate.count - 60) {
                cfg.bedtimeLightsOutEpochByWakeDate.removeValue(forKey: oldKey)
            }
        }
        notificationSettings = cfg
        dataRevision += 1
        persistState()
        pushWatchSnapshotNow(force: true)
    }

    func cancelLightsOutSleep(forWakeDateIso wakeIso: String? = nil) {
        let targetIso = wakeIso ?? SmartWakeEngine.wakeDateIso(forLightsOut: Date())
        var cfg = notificationSettings
        cfg.bedtimeLightsOutEpochByWakeDate.removeValue(forKey: targetIso)
        notificationSettings = cfg
        dataRevision += 1
        persistState()
        pushWatchSnapshotNow(force: true)
    }

    func recordWatchSmartAlarmArmed(config: WatchSmartAlarmConfig, windowStart: Date, target: Date, lightsOutDate: Date? = nil) {
        var cfg = notificationSettings
        cfg.smartAlarmHour = config.targetHour
        cfg.smartAlarmMinute = config.targetMinute
        cfg.smartAlarmWindowMinutes = config.effectiveWindowMinutes
        cfg.smartAlarmMode = config.mode
        cfg.smartAlarmHapticProfile = config.hapticProfile
        cfg.smartAlarmWeekdays = config.weekdays
        cfg.smartAlarmSnoozeMinutes = config.snoozeMinutes
        cfg.smartAlarmWatchArmedWindowStartEpoch = windowStart.timeIntervalSince1970
        cfg.smartAlarmWatchArmedTargetEpoch = target.timeIntervalSince1970
        cfg.smartAlarmWatchArmedConfigSignature = config.configSignature
        if let lo = lightsOutDate {
            let wakeIso = SmartWakeEngine.wakeDateIso(forLightsOut: lo)
            cfg.bedtimeLightsOutEpochByWakeDate[wakeIso] = lo.timeIntervalSince1970
        }
        smartAlarmEnabled = true
        notificationSettings = cfg
        dataRevision += 1
        persistState()
        refreshSmartNotificationSchedules(promptPermission: false)
    }

    func recordWatchSmartAlarmDismissed(record: WatchSmartAlarmWakeRecord) {
        var cfg = notificationSettings
        cfg.smartAlarmWatchArmedWindowStartEpoch = nil
        cfg.smartAlarmWatchArmedTargetEpoch = nil
        cfg.smartAlarmWatchArmedConfigSignature = nil
        if !cfg.smartAlarmWakeHistory.contains(where: { $0.id == record.id }) {
            cfg.smartAlarmWakeHistory.insert(record, at: 0)
            if cfg.smartAlarmWakeHistory.count > 30 {
                cfg.smartAlarmWakeHistory = Array(cfg.smartAlarmWakeHistory.prefix(30))
            }
        }
        notificationSettings = cfg
        dataRevision += 1
        persistState()
        // Cancel today's iPhone backup alarm so it doesn't ring again after Watch woke you early in light sleep!
        LocalNotificationManager.shared.cancelSmartAlarmBackupForToday(dateIso: record.dateIso)
        if whoopFirmwareAlarmSyncEnabled && whoopConnected {
            whoopBleReader.disableStrapAlarm()
            if smartAlarmEnabled {
                // Re-arm strap alarm strictly for tomorrow's occurrence if recurring smart alarm stays active
                whoopAlarmDisarmPending = false
                if let nextSched = SmartWakeEngine.computeNextSchedule(
                    config: currentWatchAlarmConfig,
                    now: record.targetWakeDate.addingTimeInterval(60)
                ) {
                    whoopBleReader.armStrapAlarm(wakeDate: nextSched.targetWakeDate)
                }
            }
        }
    }

    func recordWatchSmartAlarmDisarmed() {
        let prevTargetEpoch = notificationSettings.smartAlarmWatchArmedTargetEpoch
        var cfg = notificationSettings
        cfg.smartAlarmWatchArmedWindowStartEpoch = nil
        cfg.smartAlarmWatchArmedTargetEpoch = nil
        cfg.smartAlarmWatchArmedConfigSignature = nil
        notificationSettings = cfg
        LocalNotificationManager.shared.cancelSmartAlarmBackupForToday()
        if let prevEp = prevTargetEpoch {
            let prevIso = isoFormatter.string(from: Date(timeIntervalSince1970: prevEp))
            LocalNotificationManager.shared.cancelSmartAlarmBackupForToday(dateIso: prevIso)
        }
        if whoopFirmwareAlarmSyncEnabled {
            whoopAlarmDisarmPending = true
            syncWhoopFirmwareAlarmIfConnected()
        }
        dataRevision += 1
        persistState()
    }

    func applyWatchSmartAlarmConfigUpdate(_ config: WatchSmartAlarmConfig) {
        if !config.enabled && smartAlarmEnabled && whoopFirmwareAlarmSyncEnabled {
            whoopAlarmDisarmPending = true
        }
        var cfg = notificationSettings
        cfg.smartAlarmHour = config.targetHour
        cfg.smartAlarmMinute = config.targetMinute
        cfg.smartAlarmWindowMinutes = config.effectiveWindowMinutes
        cfg.smartAlarmMode = config.mode
        cfg.smartAlarmHapticProfile = config.hapticProfile
        cfg.smartAlarmWeekdays = config.weekdays
        cfg.smartAlarmSnoozeMinutes = config.snoozeMinutes
        cfg.smartAlarmBackupSoundEnabled = config.backupSoundEnabled
        smartAlarmEnabled = config.enabled
        if !config.enabled {
            cfg.smartAlarmWatchArmedWindowStartEpoch = nil
            cfg.smartAlarmWatchArmedTargetEpoch = nil
            cfg.smartAlarmWatchArmedConfigSignature = nil
        }
        notificationSettings = cfg
        dataRevision += 1
        persistState()
        refreshSmartNotificationSchedules(promptPermission: false)
        pushWatchSnapshotNow(force: true)
    }

    func refreshSmartNotificationSchedules(promptPermission: Bool = false) {
        let todayIso = isoFormatter.string(from: Date())
        let alreadyLogged = hasAnyJournalActivity(for: todayIso)
        let need = tonightSleepNeedBreakdown
        let todaySummary = activeHistory[todayIso] ?? currentDaySummary
        let stPct = todaySummary?.strainPct ?? 0
        let hasSt = todaySummary?.strainPct != nil
        let cfg = notificationSettings
        let alarmOn = smartAlarmEnabled
        let uName = userProfile.displayFirstName
        let liveHk = healthKitAuthorized || healthKitPreviouslyAuthorized
        let calNote = upcomingEarlyWakeWarning()?.label

        Task { @MainActor [weak self] in
            let status = await LocalNotificationManager.shared.syncAllSchedules(
                settings: cfg,
                smartAlarmEnabled: alarmOn,
                todayJournalAlreadyLogged: alreadyLogged,
                sleepNeedMinutes: need.totalMin,
                sleepDebtMinutes: need.debtMin,
                strainPercent: stPct,
                hasStrainData: hasSt,
                userName: uName,
                promptPermissionIfNeeded: promptPermission,
                usesLiveHealthKit: liveHk,
                earlyTomorrowCalendarNote: calNote
            )
            self?.notificationStatusText = status
        }
        syncWhoopFirmwareAlarmIfConnected()
    }

    func triggerTestLocalNotification() {
        let uName = userProfile.displayFirstName
        Task { @MainActor [weak self] in
            let status = await LocalNotificationManager.shared.sendTestNotification(userName: uName)
            self?.notificationStatusText = status
        }
        syncWhoopFirmwareAlarmIfConnected()
    }

    // MARK: - Individual Workout Selection, Editing & Deletion

    func selectWorkout(_ workout: EffortEventItem) {
        var enriched = workout
        if enriched.dateIso == nil {
            enriched.dateIso = selectedDateIso
        }
        selectedWorkoutItem = enriched
    }

    /// Authoritative instant recomputation of workout strain (HR TRIMP + biomechanical muscular load),
    /// daily Strain (`strain21` / `strainPct`), strength minutes, Body Battery energy, derived training-load
    /// caches, Widgets & Watch snapshots whenever any workout, exercise set, RPE, or telemetry changes.
    func recomputeWorkoutAndDayStrain(
        dateIso: String,
        mutatedWorkoutId: String? = nil,
        persist: Bool = true
    ) {
        guard var d = activeHistory[dateIso] else { return }
        let obsPeak = observedPeakHrBpm90d
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile, observedPeakHrBpm: obsPeak)
        let rhrRef = d.restingHrBpm ?? norms.restingHrExpected
        let maxHr = Double(norms.maxHrBpm)

        var histBest1RM: [String: Double] = [:]
        for s in strengthLogs where s.completed && s.weightKg > 0 && s.reps > 0 {
            let k = s.exercise.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let e1rm = s.weightKg * (1.0 + Double(s.reps) / 30.0)
            if e1rm > (histBest1RM[k] ?? 0) { histBest1RM[k] = e1rm }
        }

        if !d.workouts.isEmpty {
            d.workouts = d.workouts.map { w in
                if let onlyId = mutatedWorkoutId, w.id != onlyId, w.strainPct > 0 {
                    return w
                }
                let bioMuscular = WhoopPhysiologyEngine.computeBiomechanicalMuscularLoad(
                    for: w,
                    userWeightKg: userProfile.weightKg,
                    historicalBest1RMByExercise: histBest1RM
                )
                let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
                    durationMin: max(w.durationMin, 1),
                    kcal: max(w.kcal, 0),
                    avgHrBpm: max(w.avgHrBpm, 0),
                    rhrBpm: rhrRef,
                    maxHrBpm: maxHr,
                    banisterB: userProfile.sex.banisterB,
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

        d.strengthMinutes = d.workouts
            .filter { $0.categoryLabel == "Fuerza" || !($0.loggedExercises?.isEmpty ?? true) }
            .reduce(0) { $0 + $1.durationMin }

        if let st = WhoopPhysiologyEngine.computeBevelStrain(
            profile: userProfile,
            rhrBpm: rhrRef,
            hrZoneMinutes: d.hrZoneMinutes,
            workouts: d.workouts,
            activeKcal: d.activeKcal.map(Double.init),
            historicalBest1RMByExercise: histBest1RM,
            observedPeakHrBpm: obsPeak
        ) {
            d.strain21 = st.strain21
            d.strainPct = st.strainPct
        } else {
            d.strain21 = nil
            d.strainPct = nil
        }

        realHistory[dateIso] = d
        recomputeContinuousEnergy(in: &realHistory)
        let refreshedDay = realHistory[dateIso] ?? d
        if !hasImportedOrPairedRealData {
            simulatedHistory[dateIso] = refreshedDay
        }
        if let targetId = mutatedWorkoutId ?? selectedWorkoutItem?.id {
            if let freshW = refreshedDay.workouts.first(where: { $0.id == targetId }) {
                if selectedWorkoutItem?.id == targetId {
                    selectedWorkoutItem = freshW
                }
            } else if selectedWorkoutItem?.id == targetId {
                selectedWorkoutItem = nil
            }
        }
        invalidateSectionCoachingCache(sections: [.hoy, .esfuerzo, .fitness, .energia])
        dataRevision += 1
        if persist {
            persistState()
        }
        publishWidgetSnapshot(triggerReload: true, forceReload: false)
        pushWatchSnapshotNow(force: true)
    }

    func updateWorkout(_ updated: EffortEventItem, originalDateIso: String? = nil) {
        let targetIso = updated.dateIso ?? originalDateIso ?? selectedDateIso
        var d = activeHistory[targetIso] ?? RealBiometricDaySummary(dateIso: targetIso)
        var recalc = updated
        recalc.dateIso = targetIso

        if let idx = d.workouts.firstIndex(where: { $0.id == recalc.id }) {
            d.workouts[idx] = recalc
        } else {
            d.workouts.insert(recalc, at: 0)
        }
        realHistory[targetIso] = d
        _ = liveStrengthSession.attachPendingLiveExercisesIfMatched(into: &realHistory)
        recomputeWorkoutAndDayStrain(dateIso: targetIso, mutatedWorkoutId: recalc.id)
    }

    func updateWorkoutReflection(workoutId: String, dateIso: String?, note: String) {
        let targetIso = dateIso ?? selectedDateIso
        guard var d = activeHistory[targetIso],
              let idx = d.workouts.firstIndex(where: { $0.id == workoutId }) else { return }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        d.workouts[idx].reflectionNote = trimmed.isEmpty ? nil : trimmed
        let updated = d.workouts[idx]
        realHistory[targetIso] = d
        if !hasImportedOrPairedRealData {
            simulatedHistory[targetIso] = d
        }
        if selectedWorkoutItem?.id == workoutId {
            selectedWorkoutItem = updated
        }
        dataRevision += 1
        persistState()
    }

    func updateWorkoutRPE(workoutId: String, dateIso: String?, rpe: Int?) {
        let targetIso = dateIso ?? selectedDateIso
        guard var d = activeHistory[targetIso],
              let idx = d.workouts.firstIndex(where: { $0.id == workoutId }) else { return }
        d.workouts[idx].rpe = rpe.map { min(max($0, 1), 10) }
        realHistory[targetIso] = d
        recomputeWorkoutAndDayStrain(dateIso: targetIso, mutatedWorkoutId: workoutId)
    }

    func saveWorkoutExercises(workoutId: String, dateIso: String?, exercises: [WorkoutExerciseEntry]) {
        let targetIso = dateIso ?? selectedDateIso
        guard var d = activeHistory[targetIso],
              let idx = d.workouts.firstIndex(where: { $0.id == workoutId }) else { return }

        var w = d.workouts[idx]
        if exercises.isEmpty {
            w.loggedExercises = nil
            w.totalSets = nil
            w.totalVolumeKg = nil
            w.targetMuscles = nil
        } else {
            w.loggedExercises = exercises
            let allCompleted = exercises.flatMap { $0.sets.filter(\.completed) }
            w.totalSets = allCompleted.count
            let vol = exercises.reduce(0.0) { $0 + $1.totalVolumeKg }
            w.totalVolumeKg = vol > 0 ? AppleHealthExportImporter.round1(vol) : nil

            // Aggregate real AI-detected target muscles weighted by mechanical work
            var muscleWeight: [MuscleGroupKind: Double] = [:]
            for ex in exercises {
                let work = max(ex.mechanicalLoadScore(userWeightKg: userProfile.weightKg), 1.0)
                for m in ex.muscleBreakdown {
                    muscleWeight[m.muscle, default: 0] += work * (Double(max(m.sharePct, 1)) / 100.0)
                }
            }
            let orderedMuscles = muscleWeight.sorted { $0.value > $1.value }.map { $0.key.rawValue }
            w.targetMuscles = orderedMuscles.isEmpty ? nil : orderedMuscles
        }

        // Synchronize linked StrengthLoggedSet entries cleanly (replace only sets owned by this workoutId)
        strengthLogs.removeAll { $0.workoutId == workoutId }
        for ex in exercises {
            let primaries = ex.muscleBreakdown.filter(\.isPrimary).map(\.muscle)
            let secondaries = ex.muscleBreakdown.filter { !$0.isPrimary }.map(\.muscle)
            let resolvedPrimary = primaries.isEmpty ? (ex.muscleBreakdown.first.map { [$0.muscle] } ?? []) : primaries
            for set in ex.sets where set.completed {
                let equivReps: Int = {
                    if ex.trackingMode == .time {
                        return max(Int((Double(set.durationSeconds ?? 30) / 4.0).rounded()), 1)
                    }
                    return max(set.reps ?? 1, 1)
                }()
                strengthLogs.append(
                    StrengthLoggedSet(
                        id: "\(workoutId)_\(set.id)",
                        dateIso: targetIso,
                        exercise: ex.name,
                        reps: equivReps,
                        weightKg: max(set.weightKg, 0),
                        primaryMuscles: resolvedPrimary,
                        secondaryMuscles: secondaries,
                        completed: true,
                        setKind: set.setKind,
                        rpe: set.vbtTelemetry?.estimatedRpe ?? w.rpe,
                        rir: set.vbtTelemetry?.estimatedRir,
                        durationSeconds: ex.trackingMode == .time ? set.durationSeconds : nil,
                        workoutId: workoutId
                    )
                )
            }
        }

        d.workouts[idx] = w
        realHistory[targetIso] = d
        recomputeWorkoutAndDayStrain(dateIso: targetIso, mutatedWorkoutId: workoutId)
    }

    /// Computes strictly zero-fabrication HR zone thresholds (Karvonen HRR + observed 90-day FCmax) for this user profile.
    func userKarvonenZoneBoundaries(for dateIso: String? = nil) -> (rhr: Int, maxHr: Int, z1Low: Int, z2Low: Int, z3Low: Int, z4Low: Int, z5Low: Int) {
        let obsPeak = observedPeakHrBpm90d
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile, observedPeakHrBpm: obsPeak)
        let iso = dateIso ?? selectedDateIso
        let rhrVal = activeHistory[iso]?.restingHrBpm ?? (restingHrBpm > 30 ? restingHrBpm : norms.restingHrExpected)
        let rhr = Int(min(max(rhrVal, 38.0), 95.0).rounded())
        let maxHr = norms.maxHrBpm
        let hrr = max(Double(maxHr - rhr), 40.0)
        return (
            rhr: rhr,
            maxHr: maxHr,
            z1Low: Int((Double(rhr) + 0.50 * hrr).rounded()),
            z2Low: Int((Double(rhr) + 0.60 * hrr).rounded()),
            z3Low: Int((Double(rhr) + 0.70 * hrr).rounded()),
            z4Low: Int((Double(rhr) + 0.80 * hrr).rounded()),
            z5Low: Int((Double(rhr) + 0.90 * hrr).rounded())
        )
    }

    /// Strict zero-fabrication workout physiological summary (Muscular vs Cardio %, Muscle breakdown,
    /// Muscular load delta + sparkline, Cardiac load delta + sparkline, Cardio focus).
    func workoutPhysiologyDetail(for w: EffortEventItem) -> (
        isStrengthKind: Bool,
        isCyclingKind: Bool,
        muscularPct: Int,
        cardioPct: Int,
        muscularLoadDelta: Int,
        muscularBefore: Int,
        muscularAfter: Int,
        muscularStatusLabel: String,
        cardiacLoadDelta: Int,
        cardiacBefore: Int,
        cardiacAfter: Int,
        cardiacStatusLabel: String,
        muscleShares: [MuscleShareEntry],
        dominantRegionTitle: String,
        dominantRegionPct: Int,
        anaerobicPct: Int,
        anaerobicPts: Int,
        highAeroPct: Int,
        highAeroPts: Int,
        lowAeroPct: Int,
        lowAeroPts: Int
    ) {
        let low = "\(w.title) \(w.categoryLabel)".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
        let isStrength = w.categoryLabel == "Fuerza" || low.contains("fuerza") || low.contains("strength") || low.contains("pesa") || low.contains("gym") || low.contains("core") || !(w.loggedExercises?.isEmpty ?? true)
        let isCycling = w.categoryLabel == "Ciclismo" || low.contains("bici") || low.contains("ciclismo") || low.contains("cycling")
        let isRunning = w.categoryLabel == "Carrera" || low.contains("carrera") || low.contains("run") || low.contains("trail")
        let isSwimming = low.contains("nataci") || low.contains("swim")
        let isRowing = low.contains("remo") || low.contains("row")
        let isWalking = low.contains("caminat") || low.contains("sender") || low.contains("walk") || low.contains("hik")

        let iso = w.dateIso ?? selectedDateIso
        let daySummary = activeHistory[iso]

        // 1. Exact HR zone seconds (real only!)
        let zSec: [Int] = {
            if let zs = w.hrZoneSeconds6, zs.count == 6, zs.reduce(0, +) > 0 { return zs }
            if let zm = w.hrZoneMinutes6, zm.count == 6, zm.reduce(0, +) > 0 { return zm.map { $0 * 60 } }
            if let d = daySummary, d.workouts.count == 1 {
                let z15 = d.hrZoneMinutes
                if z15.count == 5 && z15.reduce(0, +) > 0 {
                    return [(d.hrZone0Minutes ?? 0) * 60] + z15.map { $0 * 60 }
                }
            }
            return [0, 0, 0, 0, 0, 0]
        }()
        let totalZSec = zSec.reduce(0, +)

        // Cardio Focus (Anaeróbico = Z5 + 35% Z4, Aeró. alto = 65% Z4 + Z3, Aeró. bajo = Z0 + Z1 + Z2)
        let lowSec = Double(zSec[0] + zSec[1] + zSec[2])
        let highSec = Double(zSec[3]) + Double(zSec[4]) * 0.65
        let lowPct = totalZSec > 0 ? Int((lowSec / Double(totalZSec) * 100.0).rounded()) : 0
        let highPct = totalZSec > 0 ? Int((highSec / Double(totalZSec) * 100.0).rounded()) : 0
        let anaeroPct = totalZSec > 0 ? max(0, 100 - lowPct - highPct) : 0

        let lowPts = Int(((Double(zSec[0]) * 0.15 + Double(zSec[1]) * 0.45 + Double(zSec[2]) * 0.85) / 60.0).rounded())
        let highPts = Int(((Double(zSec[3]) * 1.45 + Double(zSec[4]) * 0.65 * 2.1) / 60.0).rounded())
        let anaeroPts = Int(((Double(zSec[5]) * 3.0 + Double(zSec[4]) * 0.35 * 2.3) / 60.0).rounded())

        // 2. Real Cardiac Load Delta & Trailing EWMA context anchored on the workout's own date
        let workoutAnchorDate = AppFormatters.parseIsoDay(iso) ?? selectedDate
        let isSelectedDate = (iso == selectedDateIso)
        let rawCardioPts = lowPts + highPts + anaeroPts
        let cardiacDelta: Int = {
            if rawCardioPts > 0 { return max(1, Int((Double(rawCardioPts) * 0.50).rounded())) }
            if w.strainPct > 0 { return max(1, Int((Double(w.strainPct) * 0.25).rounded())) }
            return 0
        }()
        let cardioAnalysis: TrainingLoadAnalysis = isSelectedDate
            ? trainingLoadAnalysis(tab: .cardio, spanDays: 14, windowPageOffset: 0)
            : WhoopPhysiologyEngine.computeTrainingLoadAnalysis(
                tab: .cardio,
                history: activeHistory,
                strengthLogs: strengthLogs,
                anchorDate: workoutAnchorDate,
                spanDays: 14,
                windowPageOffset: 0,
                profile: userProfile
            )
        let cardioAfter = max(cardioAnalysis.currentLoad, cardiacDelta)
        let cardioBefore = max(cardioAfter - cardiacDelta, 0)
        let cardioStatus = cardioAnalysis.hasAnyData ? cardioAnalysis.currentState.rawValue : "Calibrando"

        // 3. Real Muscle Shares & Muscular Load Delta (STRICT ZERO-FABRICATION!)
        var shares: [MuscleShareEntry] = []
        var muscularDelta = 0
        var muscularPct = 0
        var cardioPct = 100

        if let exercises = w.loggedExercises, !exercises.isEmpty {
            var rawMap: [MuscleGroupKind: Double] = [:]
            var primarySet = Set<MuscleGroupKind>()
            var totalMechWork = 0.0
            for ex in exercises {
                let work = max(ex.mechanicalLoadScore(userWeightKg: userProfile.weightKg), 1.0)
                totalMechWork += work
                for m in ex.muscleBreakdown {
                    rawMap[m.muscle, default: 0] += work * (Double(max(m.sharePct, 1)) / 100.0)
                    if m.isPrimary { primarySet.insert(m.muscle) }
                }
            }
            let sumW = max(rawMap.values.reduce(0, +), 0.001)
            let sorted = rawMap.sorted { $0.value > $1.value }
            var remaining = 100
            for (idx, item) in sorted.enumerated() {
                let pct: Int
                if idx == sorted.count - 1 {
                    pct = max(remaining, 1)
                } else {
                    pct = max(1, Int((item.value / sumW * 100.0).rounded()))
                    remaining -= pct
                }
                shares.append(MuscleShareEntry(muscle: item.key, sharePct: pct, isPrimary: primarySet.contains(item.key)))
            }
            // Normalize exact sum to 100
            let sumPct = shares.reduce(0) { $0 + $1.sharePct }
            if sumPct != 100, !shares.isEmpty {
                shares[0].sharePct = max(1, shares[0].sharePct + (100 - sumPct))
            }
            muscularDelta = max(1, min(95, Int((totalMechWork * 0.28).rounded())))
            let denom = Double(muscularDelta) + Double(max(cardiacDelta, 1))
            muscularPct = min(max(Int((Double(muscularDelta) / denom * 100.0).rounded()), 15), 92)
            cardioPct = 100 - muscularPct
        } else if isStrength {
            // Keep per-muscle breakdown empty (zero fabrication until exercises are logged), while
            // reflecting real session muscular load consistent with `computeTrainingLoadAnalysis(.muscular)`!
            shares = []
            if w.durationMin >= 5 && (w.avgHrBpm > 0 || w.kcal > 0 || w.strainPct > 0) {
                let rawMuscStim = max(Double(w.strainPct) * 1.45, Double(w.durationMin) * 0.88)
                muscularDelta = max(1, min(65, Int((rawMuscStim * 0.28).rounded())))
                let denom = Double(muscularDelta) + Double(max(cardiacDelta, 4))
                muscularPct = min(max(Int((Double(muscularDelta) / denom * 100.0).rounded()), 28), 68)
                cardioPct = 100 - muscularPct
            } else {
                muscularDelta = 0
                muscularPct = 0
                cardioPct = 100
            }
        } else if w.durationMin > 0 && (w.avgHrBpm > 0 || (w.distanceKm ?? 0) > 0 || w.kcal > 0) {
            // Biomechanical muscle distribution ONLY for recorded endurance sports with real telemetry
            if isCycling {
                shares = [
                    MuscleShareEntry(muscle: .cuadriceps, sharePct: 40, isPrimary: true),
                    MuscleShareEntry(muscle: .gluteos, sharePct: 25, isPrimary: true),
                    MuscleShareEntry(muscle: .pantorrillas, sharePct: 15, isPrimary: false),
                    MuscleShareEntry(muscle: .isquiotibiales, sharePct: 10, isPrimary: false),
                    MuscleShareEntry(muscle: .flexoresCadera, sharePct: 10, isPrimary: false)
                ]
                let elevBoost = (w.elevationM ?? 0) * 0.12
                let distBoost = (w.distanceKm ?? 0) * 1.4
                let durBoost = Double(w.durationMin) * 0.35
                muscularDelta = max(1, Int((durBoost + distBoost + elevBoost).rounded()))
            } else if isRunning || isWalking {
                shares = [
                    MuscleShareEntry(muscle: .cuadriceps, sharePct: 35, isPrimary: true),
                    MuscleShareEntry(muscle: .pantorrillas, sharePct: 25, isPrimary: true),
                    MuscleShareEntry(muscle: .gluteos, sharePct: 20, isPrimary: false),
                    MuscleShareEntry(muscle: .isquiotibiales, sharePct: 12, isPrimary: false),
                    MuscleShareEntry(muscle: .flexoresCadera, sharePct: 8, isPrimary: false)
                ]
                muscularDelta = max(1, Int((Double(w.durationMin) * 0.45 + (w.distanceKm ?? 0) * 1.8).rounded()))
            } else if isSwimming || isRowing {
                shares = [
                    MuscleShareEntry(muscle: .dorsales, sharePct: 35, isPrimary: true),
                    MuscleShareEntry(muscle: .hombros, sharePct: 25, isPrimary: true),
                    MuscleShareEntry(muscle: .espaldaAlta, sharePct: 15, isPrimary: false),
                    MuscleShareEntry(muscle: .abdominales, sharePct: 15, isPrimary: false),
                    MuscleShareEntry(muscle: .triceps, sharePct: 10, isPrimary: false)
                ]
                muscularDelta = max(1, Int((Double(w.durationMin) * 0.40).rounded()))
            }
            if muscularDelta > 0 {
                let denom = Double(muscularDelta) + Double(max(cardiacDelta * 2, 4))
                muscularPct = min(max(Int((Double(muscularDelta) / denom * 100.0).rounded()), 10), 45)
                cardioPct = 100 - muscularPct
            }
        }

        let muscAnalysis: TrainingLoadAnalysis = isSelectedDate
            ? trainingLoadAnalysis(tab: .muscular, spanDays: 14, windowPageOffset: 0)
            : WhoopPhysiologyEngine.computeTrainingLoadAnalysis(
                tab: .muscular,
                history: activeHistory,
                strengthLogs: strengthLogs,
                anchorDate: workoutAnchorDate,
                spanDays: 14,
                windowPageOffset: 0,
                profile: userProfile
            )
        let muscAfter = max(muscAnalysis.currentLoad, muscularDelta)
        let muscBefore = max(muscAfter - muscularDelta, 0)
        let muscStatus = muscAnalysis.hasAnyData ? muscAnalysis.currentState.rawValue : "Calibrando"

        // Group region headline (e.g. "Piernas", "Torso", "Empuje", "Tirón", "Brazos", "Core")
        let regionInfo: (title: String, pct: Int) = {
            guard !shares.isEmpty else { return ("No hay datos", 0) }
            let legSet: Set<MuscleGroupKind> = [.cuadriceps, .gluteos, .pantorrillas, .isquiotibiales, .flexoresCadera, .abductores, .aductores]
            let pushSet: Set<MuscleGroupKind> = [.pectorales, .hombros, .triceps]
            let pullSet: Set<MuscleGroupKind> = [.dorsales, .espaldaAlta, .trapecio, .biceps, .antebrazo, .manguitoRotador, .lumbares, .cuello]
            let coreSet: Set<MuscleGroupKind> = [.abdominales, .oblicuos]
            var buckets: [(String, Int)] = [
                ("Piernas", shares.filter { legSet.contains($0.muscle) }.reduce(0) { $0 + $1.sharePct }),
                ("Empuje", shares.filter { pushSet.contains($0.muscle) }.reduce(0) { $0 + $1.sharePct }),
                ("Tirón", shares.filter { pullSet.contains($0.muscle) }.reduce(0) { $0 + $1.sharePct }),
                ("Core", shares.filter { coreSet.contains($0.muscle) }.reduce(0) { $0 + $1.sharePct })
            ]
            let upperTotal = buckets[1].1 + buckets[2].1
            if upperTotal >= 80 && buckets[1].1 > 20 && buckets[2].1 > 20 {
                return ("Torso", upperTotal)
            }
            buckets.sort { $0.1 > $1.1 }
            return (buckets[0].0, buckets[0].1)
        }()

        return (
            isStrengthKind: isStrength,
            isCyclingKind: isCycling,
            muscularPct: muscularPct,
            cardioPct: cardioPct,
            muscularLoadDelta: muscularDelta,
            muscularBefore: muscBefore,
            muscularAfter: muscAfter,
            muscularStatusLabel: muscStatus,
            cardiacLoadDelta: cardiacDelta,
            cardiacBefore: cardioBefore,
            cardiacAfter: cardioAfter,
            cardiacStatusLabel: cardioStatus,
            muscleShares: shares,
            dominantRegionTitle: regionInfo.title,
            dominantRegionPct: regionInfo.pct,
            anaerobicPct: anaeroPct,
            anaerobicPts: anaeroPts,
            highAeroPct: highPct,
            highAeroPts: highPts,
            lowAeroPct: lowPct,
            lowAeroPts: lowPts
        )
    }

    func deleteWorkout(id: String, dateIso: String? = nil) {
        let targetIso = dateIso ?? selectedWorkoutItem?.dateIso ?? selectedDateIso
        guard var d = activeHistory[targetIso] else { return }
        let removedWorkouts = d.workouts.filter { $0.id == id }
        deletedWorkoutIds.insert(id)
        for rem in removedWorkouts {
            let endEp: Int64? = rem.startEpochSec.map { sEp in
                sEp + Int64(max(rem.totalDurationSec ?? (rem.durationMin * 60), 60))
            }
            let exclusion = DeletedWorkoutExclusion(
                id: rem.id,
                dateIso: targetIso,
                startEpochSec: rem.startEpochSec,
                endEpochSec: endEp,
                kcal: max(rem.kcal, 0),
                hrZoneSeconds6: rem.hrZoneSeconds6,
                hrZoneMinutes6: rem.hrZoneMinutes6
            )
            deletedWorkoutExclusions[rem.id] = exclusion

            // Immediately subtract the deleted workout's HR zone minutes (Z0..Z5) and active kcal
            // so daily Strain, cardio load, and Body Battery drop cleanly to reflect its removal!
            let rmZ6 = exclusion.resolvedZoneMinutes6
            if rmZ6.reduce(0, +) > 0 {
                if let curZ0 = d.hrZone0Minutes {
                    let nextZ0 = max(curZ0 - rmZ6[0], 0)
                    d.hrZone0Minutes = nextZ0 > 0 ? nextZ0 : nil
                }
                if d.hrZoneMinutes.count >= 5 {
                    d.hrZoneMinutes = (0..<5).map { idx in
                        max(d.hrZoneMinutes[idx] - rmZ6[idx + 1], 0)
                    }
                }
            }
            if rem.kcal > 0, let curAct = d.activeKcal {
                d.activeKcal = max(curAct - rem.kcal, 0)
            }
        }
        d.workouts.removeAll { $0.id == id }
        realHistory[targetIso] = d
        if var watchRaw = watchRawByDate[targetIso] {
            watchRaw.workouts.removeAll { $0.id == id }
            watchRawByDate[targetIso] = watchRaw
        }
        let remainingStrengthExercises = Set(
            d.workouts.flatMap { ($0.loggedExercises ?? []).map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } }
        )
        let deletedExerciseNames = Set(
            removedWorkouts.flatMap { ($0.loggedExercises ?? []).map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } }
        )
        strengthLogs.removeAll { log in
            if log.workoutId == id { return true }
            if log.dateIso == targetIso && log.workoutId == nil {
                let norm = log.exercise.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return deletedExerciseNames.contains(norm) && !remainingStrengthExercises.contains(norm)
            }
            return false
        }
        _ = liveStrengthSession.attachPendingLiveExercisesIfMatched(into: &realHistory)
        if selectedWorkoutItem?.id == id {
            selectedWorkoutItem = nil
        }
        recomputeWorkoutAndDayStrain(dateIso: targetIso, mutatedWorkoutId: nil)
    }

    func restoreDeletedWorkout(
        _ workout: EffortEventItem,
        dateIso: String,
        exclusion: DeletedWorkoutExclusion?,
        previousStrengthLogs: [StrengthLoggedSet]
    ) {
        deletedWorkoutIds.remove(workout.id)
        let prevEx = exclusion ?? deletedWorkoutExclusions[workout.id]
        deletedWorkoutExclusions.removeValue(forKey: workout.id)

        var d = activeHistory[dateIso] ?? RealBiometricDaySummary(dateIso: dateIso)
        if let ex = prevEx {
            let addZ6 = ex.resolvedZoneMinutes6
            if addZ6.reduce(0, +) > 0 {
                if addZ6[0] > 0 {
                    d.hrZone0Minutes = (d.hrZone0Minutes ?? 0) + addZ6[0]
                }
                let baseZones = d.hrZoneMinutes.count >= 5 ? d.hrZoneMinutes : [0, 0, 0, 0, 0]
                d.hrZoneMinutes = (0..<5).map { idx in
                    max(baseZones[idx] + addZ6[idx + 1], 0)
                }
            }
            if ex.kcal > 0, let curAct = d.activeKcal {
                d.activeKcal = curAct + ex.kcal
            }
        }
        var restored = workout
        restored.dateIso = dateIso
        if let idx = d.workouts.firstIndex(where: { $0.id == restored.id }) {
            d.workouts[idx] = restored
        } else {
            d.workouts.insert(restored, at: 0)
        }
        realHistory[dateIso] = d

        // Restore any WatchRaw mirror if this workout originated from HealthKit / Watch
        if UUID(uuidString: restored.id) != nil, var raw = watchRawByDate[dateIso] {
            if !raw.workouts.contains(where: { $0.id == restored.id }) {
                raw.workouts.append(restored)
                watchRawByDate[dateIso] = raw
            }
        }

        // Restore previous linked strength logs cleanly without duplicates
        if !previousStrengthLogs.isEmpty {
            let existingLogIds = Set(strengthLogs.map(\.id))
            for log in previousStrengthLogs where !existingLogIds.contains(log.id) {
                strengthLogs.append(log)
            }
        } else if let exs = restored.loggedExercises, !exs.isEmpty {
            saveWorkoutExercises(workoutId: restored.id, dateIso: dateIso, exercises: exs)
            return
        }

        recomputeWorkoutAndDayStrain(dateIso: dateIso, mutatedWorkoutId: restored.id)
    }

    func workoutIntradaySamples(for workout: EffortEventItem) -> [TimedBiometricPoint] {
        let cleanDirect = (workout.hrSamples ?? []).filter { $0.value >= 35.0 }
        if cleanDirect.count >= 6 {
            return cleanDirect
        }
        let iso = workout.dateIso ?? selectedDateIso
        guard let sEp = workout.startEpochSec else { return [] }
        let eEp = sEp + Int64(max(workout.totalDurationSec ?? (workout.durationMin * 60), 60))
        if let bins = whoopSensorCacheByDate[iso]?.sortedBins, !bins.isEmpty {
            let binHrPts: [TimedBiometricPoint] = bins.compactMap { b in
                guard b.avgHrBpm >= 40.0, b.epochSec >= (sEp - 120), b.epochSec <= (eEp + 120) else { return nil }
                return TimedBiometricPoint(minuteOfDay: b.minuteOfDay, value: b.avgHrBpm, epochSec: b.epochSec)
            }
            if binHrPts.count >= 4 {
                return binHrPts
            }
        }
        return []
    }

    func addEffortEvent(title: String, durationMin: Int, kcal: Int) {
        var d = realHistory[selectedDateIso] ?? currentDaySummary ?? RealBiometricDaySummary(dateIso: selectedDateIso)
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile)
        let rhrRef = d.restingHrBpm ?? norms.restingHrExpected
        let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: max(durationMin, 1),
            kcal: max(kcal, 0),
            avgHrBpm: 0,
            rhrBpm: rhrRef,
            maxHrBpm: Double(norms.maxHrBpm),
            banisterB: userProfile.sex.banisterB
        )
        let startEp = Int64(selectedDate.timeIntervalSince1970) - Int64(max(durationMin, 1) * 60)
        let ev = EffortEventItem(
            id: UUID().uuidString,
            title: title,
            timeRange: "Hoy",
            durationMin: max(durationMin, 1),
            avgHrBpm: 0,
            strainScore: ws.strain21,
            strainPct: ws.strainPct,
            categoryLabel: "Actividad",
            kcal: max(kcal, 0),
            dateIso: selectedDateIso,
            startEpochSec: startEp
        )
        d.workouts.insert(ev, at: 0)
        if let st = WhoopPhysiologyEngine.computeBevelStrain(
            profile: userProfile,
            rhrBpm: rhrRef,
            hrZoneMinutes: d.hrZoneMinutes,
            workouts: d.workouts,
            activeKcal: d.activeKcal.map { Double($0) }
        ) {
            d.strain21 = st.strain21
            d.strainPct = st.strainPct
        }
        realHistory[selectedDateIso] = d
        if !hasImportedOrPairedRealData {
            simulatedHistory[selectedDateIso] = d
        }
        invalidateSectionCoachingCache(sections: [.hoy, .esfuerzo, .fitness])
        dataRevision += 1
        persistState()
    }

    func toggleSetCompleted(_ id: String) {
        if let idx = strengthSets.firstIndex(where: { $0.id == id }) {
            strengthSets[idx].completed.toggle()
        }
    }

    func addStrengthSet(exercise: String = "Press militar", reps: Int = 10, weightKg: Double = 45) {
        strengthSets.append((UUID().uuidString, exercise, reps, weightKg, false))
    }

    func toggleRestTimer() {
        restTimerRunning.toggle()
        timerTask?.cancel()
        if restTimerRunning {
            let startSec = restTimerSeconds > 0 ? restTimerSeconds : 90
            restTimerSeconds = startSec
            let endDate = Date().addingTimeInterval(TimeInterval(startSec))
            restTimerEndDate = endDate
            timerTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    guard let self, self.restTimerRunning, let end = self.restTimerEndDate else { break }
                    let rem = max(Int(ceil(end.timeIntervalSinceNow)), 0)
                    if self.restTimerSeconds != rem {
                        self.restTimerSeconds = rem
                    }
                    if rem == 0 {
                        self.restTimerRunning = false
                        self.restTimerEndDate = nil
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        self.triggerWhoopWorkoutHapticIfEnabled(.restReady)
                        break
                    }
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
        } else {
            restTimerEndDate = nil
            restTimerSeconds = 90
        }
    }

    func refreshBackgroundRestTimer() {
        guard restTimerRunning, let end = restTimerEndDate else { return }
        let rem = max(Int(ceil(end.timeIntervalSinceNow)), 0)
        restTimerSeconds = rem
        if rem == 0 {
            restTimerRunning = false
            restTimerEndDate = nil
            timerTask?.cancel()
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
            let bedMin = computedSleepPlan.bedtimeHour * 60 + computedSleepPlan.bedtimeMinute
            return mins >= (20 * 60 + 45) || (bedMin - mins) < 168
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

    private func resolvedManualCaffeine(for dateIso: String) -> (mg: Double?, time: String?) {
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

    // MARK: - Zero-Friction Nutrition: Repeat Yesterday, Recipes & Micronutrients (Apartado 1.5)

    var yesterdayMealsForSelectedDate: [NutritionMealItem] {
        let cal = Calendar.current
        guard let prevDate = cal.date(byAdding: .day, value: -1, to: selectedDate) else { return [] }
        let prevIso = isoFormatter.string(from: prevDate)
        return mealsByDate[prevIso] ?? []
    }

    @discardableResult
    func repeatYesterdayMeals(for targetDateIso: String? = nil) -> Int {
        let iso = targetDateIso ?? selectedDateIso
        let cal = Calendar.current
        let baseDate = isoFormatter.date(from: iso) ?? selectedDate
        guard let prevDate = cal.date(byAdding: .day, value: -1, to: baseDate) else { return 0 }
        let prevIso = isoFormatter.string(from: prevDate)
        let prevMeals = mealsByDate[prevIso] ?? []
        guard !prevMeals.isEmpty else { return 0 }

        var curList = mealsByDate[iso] ?? []
        var existingSignatures = Set(curList.map { "\($0.title.lowercased())|\($0.timeLabel)|\($0.kcal)" })
        var addedCount = 0
        for pm in prevMeals {
            let sig = "\(pm.title.lowercased())|\(pm.timeLabel)|\(pm.kcal)"
            guard !existingSignatures.contains(sig) else { continue }
            existingSignatures.insert(sig)
            let copy = NutritionMealItem(
                id: UUID().uuidString,
                title: pm.title,
                timeLabel: pm.timeLabel,
                kcal: pm.kcal,
                proteinG: pm.proteinG,
                carbsG: pm.carbsG,
                fatG: pm.fatG,
                qualityScore: pm.qualityScore,
                caffeineMg: pm.caffeineMg,
                alcoholDrinks: pm.alcoholDrinks,
                calciumMg: pm.calciumMg,
                fiberG: pm.fiberG,
                sugarG: pm.sugarG,
                sodiumMg: pm.sodiumMg,
                potassiumMg: pm.potassiumMg,
                magnesiumMg: pm.magnesiumMg,
                ironMg: pm.ironMg,
                vitaminDMcg: pm.vitaminDMcg,
                omega3G: pm.omega3G,
                aiNotes: pm.aiNotes,
                photoFilename: nil,
                emoji: pm.emoji,
                qualityFactors: pm.qualityFactors,
                isFavorite: pm.isFavorite,
                ingredients: pm.ingredients
            )
            curList.append(copy)
            addedCount += 1
        }
        guard addedCount > 0 else { return 0 }
        mealsByDate[iso] = curList
        syncAutoJournalHabits(for: iso)
        invalidateSectionCoachingCache(sections: [.hoy, .energia])
        dataRevision += 1
        persistState()
        return addedCount
    }

    private func recipeQualityScore(_ recipe: NutritionRecipeTemplate) -> Int {
        let items: [MealIngredientItem] = recipe.ingredients.map { ing in
            MealIngredientItem.fromAbsoluteTotals(
                name: ing.name,
                grams: Double(max(ing.grams, 1)),
                kcal: Double(ing.kcal),
                proteinG: Double(ing.proteinG),
                carbsG: Double(ing.carbsG),
                fatG: Double(ing.fatG),
                fiberG: ing.fiberG
            )
        }
        return SpanishNutritionDatabase.computeQualityScore(
            items: items,
            proteinG: Double(recipe.proteinPerServing),
            fiberG: recipe.fiberPerServing,
            sugarG: 0,
            sodiumMg: 0,
            alcoholDrinks: 0
        )
    }

    func saveNutritionRecipe(_ recipe: NutritionRecipeTemplate) {
        if let idx = nutritionRecipes.firstIndex(where: { $0.id == recipe.id }) {
            nutritionRecipes[idx] = recipe
        } else {
            nutritionRecipes.insert(recipe, at: 0)
        }
        // Mirror into savedFoodsLibrary so it appears in Favorites / Library tabs too
        let qScore = recipeQualityScore(recipe)
        let libItem = SavedFoodLibraryItem(
            id: "recipe_\(recipe.id)",
            kind: .recipe,
            emoji: recipe.emoji.isEmpty ? "🍲" : recipe.emoji,
            title: "\(recipe.title) (1/\(recipe.safeServings) ración)",
            kcal: recipe.kcalPerServing,
            proteinG: recipe.proteinPerServing,
            carbsG: recipe.carbsPerServing,
            fatG: recipe.fatPerServing,
            qualityScore: qScore
        )
        savedFoodsLibrary.removeAll { $0.id == libItem.id }
        savedFoodsLibrary.insert(libItem, at: 0)
        persistState()
    }

    func deleteNutritionRecipe(id: String) {
        nutritionRecipes.removeAll { $0.id == id }
        savedFoodsLibrary.removeAll { $0.id == "recipe_\(id)" }
        persistState()
    }

    func logRecipeServing(_ recipe: NutritionRecipeTemplate, servingsCount: Double = 1.0, for dateIso: String? = nil) {
        let mult = max(servingsCount, 0.25)
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        let meal = NutritionMealItem(
            id: UUID().uuidString,
            title: "\(recipe.title) (\(String(format: "%.1f", locale: Locale(identifier: "es_ES"), mult)) rac.)",
            timeLabel: f.string(from: Date()),
            kcal: Int((Double(recipe.kcalPerServing) * mult).rounded()),
            proteinG: Int((Double(recipe.proteinPerServing) * mult).rounded()),
            carbsG: Int((Double(recipe.carbsPerServing) * mult).rounded()),
            fatG: Int((Double(recipe.fatPerServing) * mult).rounded()),
            qualityScore: recipeQualityScore(recipe),
            fiberG: AppleHealthExportImporter.round1(recipe.fiberPerServing * mult),
            emoji: recipe.emoji
        )
        saveMeal(meal, for: dateIso)
    }

    var dailyMicronutrientsSnapshot: [MicronutrientDailySnapshot] {
        let meals = mealsToday.filter { !$0.isZeroCalorieCaffeineOnlyDrink }
        let fiber = meals.reduce(0.0) { $0 + $1.effectiveFiberG }
        let sugar = meals.reduce(0.0) { $0 + $1.effectiveSugarG }
        let sodium = meals.reduce(0.0) { $0 + $1.effectiveSodiumMg }
        let potassium = meals.reduce(0.0) { $0 + $1.effectivePotassiumMg }
        let magnesium = meals.reduce(0.0) { $0 + $1.effectiveMagnesiumMg }
        let iron = meals.reduce(0.0) { $0 + $1.effectiveIronMg }
        let vitD = meals.reduce(0.0) { $0 + $1.effectiveVitaminDMcg }
        let omega3 = meals.reduce(0.0) { $0 + $1.effectiveOmega3G }
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile)

        return [
            MicronutrientDailySnapshot(id: "micro_fiber", name: "Fibra dietética", unit: "g", currentValue: AppleHealthExportImporter.round1(fiber), targetValue: Double(norms.fiberGoalG), isUpperLimit: false, icon: "leaf.fill", accentHex: 0x34D399),
            MicronutrientDailySnapshot(id: "micro_sugar", name: "Azúcar", unit: "g", currentValue: AppleHealthExportImporter.round1(sugar), targetValue: 36.0, isUpperLimit: true, icon: "cube.fill", accentHex: 0xF97316),
            MicronutrientDailySnapshot(id: "micro_sodium", name: "Sodio", unit: "mg", currentValue: sodium.rounded(), targetValue: 2300.0, isUpperLimit: true, icon: "drop.triangle.fill", accentHex: 0xF59E0B),
            MicronutrientDailySnapshot(id: "micro_potassium", name: "Potasio", unit: "mg", currentValue: potassium.rounded(), targetValue: 3500.0, isUpperLimit: false, icon: "bolt.fill", accentHex: 0x38BDF8),
            MicronutrientDailySnapshot(id: "micro_magnesium", name: "Magnesio", unit: "mg", currentValue: magnesium.rounded(), targetValue: userProfile.sex == .female ? 320.0 : 400.0, isUpperLimit: false, icon: "sparkles", accentHex: 0x818CF8),
            MicronutrientDailySnapshot(id: "micro_iron", name: "Hierro", unit: "mg", currentValue: AppleHealthExportImporter.round1(iron), targetValue: userProfile.sex == .female ? 18.0 : 10.0, isUpperLimit: false, icon: "cross.vial.fill", accentHex: 0xFB7185),
            MicronutrientDailySnapshot(id: "micro_vitd", name: "Vitamina D", unit: "mcg", currentValue: AppleHealthExportImporter.round1(vitD), targetValue: 15.0, isUpperLimit: false, icon: "sun.max.fill", accentHex: 0xFBBF24),
            MicronutrientDailySnapshot(id: "micro_omega3", name: "Omega-3 (EPA/DHA)", unit: "g", currentValue: AppleHealthExportImporter.round1(omega3), targetValue: 1.6, isUpperLimit: false, icon: "fish.fill", accentHex: 0x2DD4BF)
        ]
    }

    var unifiedCausalInsights: [UnifiedCausalInsight] {
        WhoopPhysiologyEngine.computeUnifiedCausalInsights(
            history: activeHistory,
            mealsByDate: mealsByDate,
            strengthLogs: strengthLogs,
            labReports: labReports,
            profile: userProfile,
            weather: dayOffset == 0 ? weatherSnapshot : nil
        )
    }

    // MARK: - Pharmacokinetic Caffeine Window & Quick Beverage Logging

    var caffeineWindowSnapshot: CaffeineWindowTimelineSnapshot {
        let iso = selectedDateIso
        let meals = mealsByDate[iso] ?? []
        let plan = computedSleepPlan

        // Derive real wake time from last sleep session end time or smart alarm hour/minute
        let wakeMin: Int = {
            if let endLbl = currentDaySummary?.sleepSession?.endTimeLabel,
               let parsed = WhoopPhysiologyEngine.parseTimeLabelToMinutes(endLbl) {
                return parsed
            }
            return notificationSettings.smartAlarmHour * 60 + notificationSettings.smartAlarmMinute
        }()
        let bedMin = plan.bedtimeHour * 60 + plan.bedtimeMinute
        let cal = Calendar.current
        let nowComps = cal.dateComponents([.hour, .minute], from: Date())
        let nowMin = dayOffset == 0
            ? ((nowComps.hour ?? 12) * 60 + (nowComps.minute ?? 0))
            : bedMin
        let man = resolvedManualCaffeine(for: iso)
        let twinHalfLife = personalSensitivityTwinSnapshot.caffeineHalfLifeHours
        return WhoopPhysiologyEngine.computeCaffeineWindowTimeline(
            meals: meals,
            wakeMinuteOfDay: wakeMin,
            bedtimeMinuteOfDay: bedMin,
            nowMinuteOfDay: nowMin,
            manualCaffeineMg: man.mg,
            manualCaffeineTime: man.time,
            halfLifeHours: twinHalfLife
        )
    }

    func logQuickCaffeineDrink(title: String, mg: Double, emoji: String = "☕", timeLabel: String? = nil, for dateIso: String? = nil) {
        guard mg > 0 else { return }
        let iso = dateIso ?? selectedDateIso
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        let stamp = (timeLabel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? timeLabel! : f.string(from: Date())
        let meal = NutritionMealItem(
            id: UUID().uuidString,
            title: title,
            timeLabel: stamp,
            kcal: 0,
            proteinG: 0,
            carbsG: 0,
            fatG: 0,
            qualityScore: 80,
            caffeineMg: mg,
            emoji: emoji
        )
        saveMeal(meal, for: iso)
    }

    func deleteCaffeineIntake(id: String, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        if id == "manual_caffeine" {
            setJournalCheck(habitId: "caffeine", state: .unset, for: iso)
            manualNutrientsByDate[iso]?.removeValue(forKey: "cafeina")
            dataRevision += 1
            persistState()
            return
        }
        if var list = mealsByDate[iso], let idx = list.firstIndex(where: { $0.id == id }) {
            let meal = list[idx]
            if meal.isZeroCalorieCaffeineOnlyDrink {
                deleteMeal(id: id, for: iso, deletePhotoFromDisk: false)
            } else {
                // Real meal with calories/macros: ONLY clear its caffeine without deleting the whole meal!
                list[idx].caffeineMg = nil
                mealsByDate[iso] = list
                syncAutoJournalHabits(for: iso, clearMissingFromDeletedMeal: true, deletedHadCaffeine: true)
                invalidateSectionCoachingCache(sections: [.hoy, .energia, .diario])
                dataRevision += 1
                persistState()
            }
        }
    }

}
