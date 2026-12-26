import Foundation
import Combine
import SwiftUI
import UIKit
import AppleWatchReader
import WhoopBLE
import WhoopProtocol

extension ImprovingStore {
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
        } else if bucket == "cafeina" {
            manualNutrientsByDate[iso]?.removeValue(forKey: "cafeina")
            if var dayMeals = mealsByDate[iso] {
                dayMeals.removeAll { $0.isZeroCalorieCaffeineOnlyDrink }
                if dayMeals.isEmpty {
                    mealsByDate.removeValue(forKey: iso)
                } else {
                    mealsByDate[iso] = dayMeals
                }
            }
            syncAutoJournalHabits(for: iso, clearMissingFromDeletedMeal: true, deletedHadCaffeine: true)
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
        saveMeal(
            NutritionMealItem(
                id: UUID().uuidString,
                title: title,
                timeLabel: AppFormatters.hhmmString(from: Date()),
                kcal: kcal,
                proteinG: protein,
                carbsG: carbs,
                fatG: fat,
                qualityScore: 85
            )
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
        let meal = NutritionMealItem(
            id: UUID().uuidString,
            title: "\(recipe.title) (\(String(format: "%.1f", locale: Locale(identifier: "es_ES"), mult)) rac.)",
            timeLabel: AppFormatters.hhmmString(from: Date()),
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
        ensureDerivedCacheFresh(observing: [.biometrics, .nutrition])
        if let hit = cachedDailyMicronutrients { return hit }
        let meals = mealsToday.filter { !$0.isZeroCalorieCaffeineOnlyDrink }
        let man = manualNutrientsByDate[selectedDateIso] ?? [:]
        let fiber = meals.reduce(0.0) { $0 + $1.effectiveFiberG } + (man["fibra"] ?? 0)
        let sugar = meals.reduce(0.0) { $0 + $1.effectiveSugarG } + (man["azucar"] ?? 0)
        let sodium = meals.reduce(0.0) { $0 + $1.effectiveSodiumMg } + (man["sodio"] ?? 0)
        let potassium = meals.reduce(0.0) { $0 + $1.effectivePotassiumMg } + (man["potasio"] ?? 0)
        let magnesium = meals.reduce(0.0) { $0 + $1.effectiveMagnesiumMg } + (man["magnesio"] ?? 0)
        let iron = meals.reduce(0.0) { $0 + $1.effectiveIronMg } + (man["hierro"] ?? 0)
        let vitD = meals.reduce(0.0) { $0 + $1.effectiveVitaminDMcg } + (man["vitamina_d"] ?? 0)
        let omega3 = meals.reduce(0.0) { $0 + $1.effectiveOmega3G } + (man["omega3"] ?? man["omega_3"] ?? 0)
        let norms = personalizedNorms

        let res = [
            MicronutrientDailySnapshot(id: "micro_fiber", name: "Fibra dietética", unit: "g", currentValue: AppleHealthExportImporter.round1(fiber), targetValue: Double(norms.fiberGoalG), isUpperLimit: false, icon: "leaf.fill", accentHex: 0x34D399),
            MicronutrientDailySnapshot(id: "micro_sugar", name: "Azúcar", unit: "g", currentValue: AppleHealthExportImporter.round1(sugar), targetValue: 36.0, isUpperLimit: true, icon: "cube.fill", accentHex: 0xF97316),
            MicronutrientDailySnapshot(id: "micro_sodium", name: "Sodio", unit: "mg", currentValue: sodium.rounded(), targetValue: 2300.0, isUpperLimit: true, icon: "drop.triangle.fill", accentHex: 0xF59E0B),
            MicronutrientDailySnapshot(id: "micro_potassium", name: "Potasio", unit: "mg", currentValue: potassium.rounded(), targetValue: 3500.0, isUpperLimit: false, icon: "bolt.fill", accentHex: 0x38BDF8),
            MicronutrientDailySnapshot(id: "micro_magnesium", name: "Magnesio", unit: "mg", currentValue: magnesium.rounded(), targetValue: userProfile.sex == .female ? 320.0 : 400.0, isUpperLimit: false, icon: "sparkles", accentHex: 0x818CF8),
            MicronutrientDailySnapshot(id: "micro_iron", name: "Hierro", unit: "mg", currentValue: AppleHealthExportImporter.round1(iron), targetValue: userProfile.sex == .female ? 18.0 : 10.0, isUpperLimit: false, icon: "cross.vial.fill", accentHex: 0xFB7185),
            MicronutrientDailySnapshot(id: "micro_vitd", name: "Vitamina D", unit: "mcg", currentValue: AppleHealthExportImporter.round1(vitD), targetValue: 15.0, isUpperLimit: false, icon: "sun.max.fill", accentHex: 0xFBBF24),
            MicronutrientDailySnapshot(id: "micro_omega3", name: "Omega-3 (EPA/DHA)", unit: "g", currentValue: AppleHealthExportImporter.round1(omega3), targetValue: 1.6, isUpperLimit: false, icon: "fish.fill", accentHex: 0x2DD4BF)
        ]
        cachedDailyMicronutrients = res
        return res
    }

    var unifiedCausalInsights: [UnifiedCausalInsight] {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness, .nutrition, .journal, .biology, .weather])
        if let hit = cachedUnifiedCausalInsights { return hit }
        let res = WhoopPhysiologyEngine.computeUnifiedCausalInsights(
            history: activeHistory,
            mealsByDate: mealsByDate,
            strengthLogs: strengthLogs,
            labReports: labReports,
            profile: userProfile,
            weather: dayOffset == 0 ? weatherSnapshot : nil
        )
        cachedUnifiedCausalInsights = res
        return res
    }

    // MARK: - Pharmacokinetic Caffeine Window & Quick Beverage Logging

    var caffeineWindowSnapshot: CaffeineWindowTimelineSnapshot {
        ensureDerivedCacheFresh(observing: [.biometrics, .nutrition, .journal])
        let now = Date()
        let bucket5m = dayOffset == 0 ? Int(now.timeIntervalSince1970 / 300.0) : -1
        if let hit = cachedCaffeineWindow, hit.bucket5m == bucket5m {
            return hit.snapshot
        }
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
        let nowComps = cal.dateComponents([.hour, .minute], from: now)
        let nowMin = dayOffset == 0
            ? ((nowComps.hour ?? 12) * 60 + (nowComps.minute ?? 0))
            : bedMin
        let man = resolvedManualCaffeine(for: iso)
        let twinHalfLife = personalSensitivityTwinSnapshot.caffeineHalfLifeHours
        let snap = WhoopPhysiologyEngine.computeCaffeineWindowTimeline(
            meals: meals,
            wakeMinuteOfDay: wakeMin,
            bedtimeMinuteOfDay: bedMin,
            nowMinuteOfDay: nowMin,
            manualCaffeineMg: man.mg,
            manualCaffeineTime: man.time,
            halfLifeHours: twinHalfLife
        )
        cachedCaffeineWindow = (bucket5m: bucket5m, snapshot: snap)
        return snap
    }

    func logQuickCaffeineDrink(title: String, mg: Double, emoji: String = "☕", timeLabel: String? = nil, for dateIso: String? = nil) {
        guard mg > 0 else { return }
        let iso = dateIso ?? selectedDateIso
        let stamp = (timeLabel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? timeLabel! : AppFormatters.hhmmString(from: Date())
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
