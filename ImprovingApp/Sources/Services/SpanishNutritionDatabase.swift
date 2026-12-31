import Foundation

// MARK: - Embedded Spanish (BEDCA) + USDA Nutrition Reference Database & Online Grounding Engine

struct SpanishFoodReference: Sendable {
    let canonicalName: String
    let aliases: [String]
    let defaultGrams: Double
    let kcal: Double
    let protein: Double
    let carbs: Double
    let fat: Double
    let fiber: Double
    let sugar: Double
    let sodiumMg: Double
    let potassiumMg: Double
    let magnesiumMg: Double
    let ironMg: Double
    let vitaminDMcg: Double
    let omega3G: Double
    let calciumMg: Double
    let caffeineMg: Double
    let alcoholDrinksPer100g: Double
    let qualityDelta: Int
    let tags: Set<String>

    init(
        _ canonicalName: String,
        aliases: [String],
        defaultGrams: Double,
        kcal: Double,
        p: Double,
        c: Double,
        f: Double,
        fiber: Double = 0,
        sugar: Double = 0,
        sodium: Double = 40,
        potassium: Double = 180,
        magnesium: Double = 18,
        iron: Double = 0.6,
        vitD: Double = 0,
        omega3: Double = 0,
        calcium: Double = 20,
        caffeine: Double = 0,
        alcoholDrinks: Double = 0,
        qDelta: Int = 2,
        tags: Set<String> = []
    ) {
        self.canonicalName = canonicalName
        self.aliases = aliases
        self.defaultGrams = defaultGrams
        self.kcal = kcal
        self.protein = p
        self.carbs = c
        self.fat = f
        self.fiber = fiber
        self.sugar = sugar
        self.sodiumMg = sodium
        self.potassiumMg = potassium
        self.magnesiumMg = magnesium
        self.ironMg = iron
        self.vitaminDMcg = vitD
        self.omega3G = omega3
        self.calciumMg = calcium
        self.caffeineMg = caffeine
        self.alcoholDrinksPer100g = alcoholDrinks
        self.qualityDelta = qDelta
        self.tags = tags
    }

    func toIngredient(grams: Double, preparation: String = "", isHiddenCalorie: Bool = false, source: String = "BD ES") -> MealIngredientItem {
        MealIngredientItem(
            id: UUID().uuidString,
            name: canonicalName,
            grams: max(grams, 1.0),
            preparation: preparation,
            isHiddenCalorie: isHiddenCalorie,
            dbSource: source,
            kcalPer100g: kcal,
            proteinPer100g: protein,
            carbsPer100g: carbs,
            fatPer100g: fat,
            fiberPer100g: fiber,
            sugarPer100g: sugar,
            sodiumMgPer100g: sodiumMg,
            potassiumMgPer100g: potassiumMg,
            magnesiumMgPer100g: magnesiumMg,
            ironMgPer100g: ironMg,
            vitaminDMcgPer100g: vitaminDMcg,
            omega3GPer100g: omega3G,
            calciumMgPer100g: calciumMg,
            caffeineMgPer100g: caffeineMg,
            alcoholDrinksPer100g: alcoholDrinksPer100g
        )
    }
}

enum SpanishNutritionDatabase {
    private static let cacheLock = NSLock()
    private static var usdaCache: [String: SpanishFoodReference] = [:]

    // MARK: - 1. Atwater Mathematical Reconciliation

    /// Verifies and reconciles caloric consistency against modified Atwater factors
    /// (Protein 4 kcal/g, net carbs 4 kcal/g, fiber ~2 kcal/g, fat 9 kcal/g, alcohol ~98 kcal/standard drink).
    static func reconcileAtwater(
        kcal: Int,
        proteinG: Double,
        carbsG: Double,
        fatG: Double,
        fiberG: Double = 0,
        alcoholDrinks: Double = 0,
        tolerance: Double = 0.14
    ) -> (kcal: Int, adjusted: Bool) {
        let p = max(0, proteinG)
        let c = max(0, carbsG)
        let f = max(0, fatG)
        let fib = min(max(0, fiberG), c)
        let alcKcal = max(0, alcoholDrinks) * 98.0

        let plainAtwater = p * 4.0 + c * 4.0 + f * 9.0 + alcKcal
        let modifiedAtwater = p * 4.0 + max(c - fib, 0) * 4.0 + fib * 2.0 + f * 9.0 + alcKcal

        guard plainAtwater > 0 else { return (max(0, kcal), false) }
        if kcal <= 0 {
            return (Int(modifiedAtwater.rounded()), true)
        }

        let lo = min(modifiedAtwater, plainAtwater) * (1.0 - tolerance)
        let hi = max(modifiedAtwater, plainAtwater) * (1.0 + tolerance)
        let dKcal = Double(kcal)
        if dKcal < lo || dKcal > hi {
            return (Int(modifiedAtwater.rounded()), true)
        }
        return (kcal, false)
    }

    // MARK: - 2. Deterministic Ingredient Totals & Quality Factor Aggregation

    static func aggregateIngredients(
        _ ingredients: [MealIngredientItem],
        baseTitle: String,
        baseEmoji: String? = nil,
        aiQualityScore: Int? = nil,
        aiFactors: NutritionQualityFactors? = nil,
        summary: String,
        usedLiveAI: Bool,
        modelUsed: String,
        confidence: MealConfidenceLevel,
        scaleReference: String? = nil,
        clarifications: [MealClarificationPrompt] = [],
        detectedMode: String = "plate",
        groundedCount: Int = 0
    ) -> AnalyzedMealEstimate {
        var totalKcal = 0.0
        var totalP = 0.0
        var totalC = 0.0
        var totalF = 0.0
        var totalFib = 0.0
        var totalSug = 0.0
        var totalSod = 0.0
        var totalPot = 0.0
        var totalMag = 0.0
        var totalIrn = 0.0
        var totalVitD = 0.0
        var totalOm3 = 0.0
        var totalCalc = 0.0
        var totalCaff = 0.0
        var totalAlc = 0.0
        var anyAtwaterAdjusted = false

        var reconciledItems: [MealIngredientItem] = []
        for var item in ingredients where item.grams > 0 {
            let check = reconcileAtwater(
                kcal: item.kcal,
                proteinG: item.proteinG,
                carbsG: item.carbsG,
                fatG: item.fatG,
                fiberG: item.fiberG,
                alcoholDrinks: item.alcoholDrinks,
                tolerance: 0.16
            )
            if check.adjusted && item.grams > 0 {
                item.kcalPer100g = Double(check.kcal) * 100.0 / item.grams
                anyAtwaterAdjusted = true
            }
            reconciledItems.append(item)
            totalKcal += Double(item.kcal)
            totalP += item.proteinG
            totalC += item.carbsG
            totalF += item.fatG
            totalFib += item.fiberG
            totalSug += item.sugarG
            totalSod += item.sodiumMg
            totalPot += item.potassiumMg
            totalMag += item.magnesiumMg
            totalIrn += item.ironMg
            totalVitD += item.vitaminDMcg
            totalOm3 += item.omega3G
            totalCalc += item.calciumMg
            totalCaff += item.caffeineMg
            totalAlc += item.alcoholDrinks
        }

        let finalAtwater = reconcileAtwater(
            kcal: Int(totalKcal.rounded()),
            proteinG: totalP,
            carbsG: totalC,
            fatG: totalF,
            fiberG: totalFib,
            alcoholDrinks: totalAlc,
            tolerance: 0.14
        )
        if finalAtwater.adjusted { anyAtwaterAdjusted = true }

        let combinedNames = ([baseTitle] + reconciledItems.map(\.name)).joined(separator: " ")
        let inferredQ = aiQualityScore ?? computeQualityScore(
            items: reconciledItems,
            proteinG: totalP,
            fiberG: totalFib,
            sugarG: totalSug,
            sodiumMg: totalSod,
            alcoholDrinks: totalAlc
        )
        let factors: NutritionQualityFactors = {
            if let f = aiFactors, f.hasAnyNonZero { return f }
            return computeQualityFactors(
                title: combinedNames,
                items: reconciledItems,
                fiberG: totalFib,
                sugarG: totalSug,
                sodiumMg: totalSod,
                omega3G: totalOm3,
                alcoholDrinks: totalAlc,
                qualityScore: inferredQ
            )
        }()

        let title = baseTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (reconciledItems.prefix(2).map(\.name).joined(separator: " con ").isEmpty ? "Comida analizada" : reconciledItems.prefix(2).map(\.name).joined(separator: " con "))
            : String(baseTitle.prefix(64))
        let emoji = (baseEmoji?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? String(baseEmoji!.prefix(2))
            : GeminiCoachService.inferEmoji(forTitle: title)

        return AnalyzedMealEstimate(
            title: title,
            emoji: emoji,
            kcal: finalAtwater.kcal,
            proteinG: Int(totalP.rounded()),
            carbsG: Int(totalC.rounded()),
            fatG: Int(totalF.rounded()),
            caffeineMg: (totalCaff * 10).rounded() / 10,
            alcoholDrinks: (totalAlc * 10).rounded() / 10,
            calciumMg: totalCalc.rounded(),
            fiberG: (totalFib * 10).rounded() / 10,
            sugarG: (totalSug * 10).rounded() / 10,
            sodiumMg: totalSod.rounded(),
            potassiumMg: totalPot.rounded(),
            magnesiumMg: totalMag.rounded(),
            ironMg: (totalIrn * 10).rounded() / 10,
            vitaminDMcg: (totalVitD * 10).rounded() / 10,
            omega3G: (totalOm3 * 10).rounded() / 10,
            qualityScore: min(max(inferredQ, 10), 100),
            qualityFactors: factors,
            aiSummary: summary,
            usedLiveAI: usedLiveAI,
            modelUsed: modelUsed,
            ingredients: reconciledItems,
            confidence: confidence,
            scaleReference: scaleReference,
            clarifications: clarifications,
            detectedMode: detectedMode,
            atwaterAdjusted: anyAtwaterAdjusted,
            groundedCount: groundedCount
        )
    }

    static func computeQualityScore(
        items: [MealIngredientItem],
        proteinG: Double,
        fiberG: Double,
        sugarG: Double,
        sodiumMg: Double,
        alcoholDrinks: Double
    ) -> Int {
        var score = 74
        for it in items {
            if let ref = matchLocalFood(name: it.name, preparation: it.preparation) {
                score += ref.qualityDelta
            }
        }
        if proteinG >= 25 { score += 5 }
        if fiberG >= 6 { score += 6 }
        if sugarG > 22 { score -= 12 } else if sugarG > 12 { score -= 5 }
        if sodiumMg > 1200 { score -= 8 } else if sodiumMg > 800 { score -= 4 }
        if alcoholDrinks >= 0.5 { score -= Int((alcoholDrinks * 16.0).rounded()) }
        return min(max(score, 12), 97)
    }

    static func computeQualityFactors(
        title: String,
        items: [MealIngredientItem],
        fiberG: Double,
        sugarG: Double,
        sodiumMg: Double,
        omega3G: Double,
        alcoholDrinks: Double,
        qualityScore: Int
    ) -> NutritionQualityFactors {
        var f = GeminiCoachService.inferQualityFactors(title: title, qualityScore: qualityScore, alcoholDrinks: alcoholDrinks)
        for it in items {
            guard let ref = matchLocalFood(name: it.name, preparation: it.preparation) else { continue }
            let scale = min(max(it.grams / max(ref.defaultGrams, 30), 0.35), 2.2)
            if ref.tags.contains("whole_grain") { f.wholeGrains = min(10, f.wholeGrains + 2.5 * scale) }
            if ref.tags.contains("veg") { f.vegetables = min(10, f.vegetables + 3.0 * scale) }
            if ref.tags.contains("healthy_fat") { f.healthyFats = min(10, f.healthyFats + 3.0 * scale) }
            if ref.tags.contains("fruit") { f.fruit = min(10, f.fruit + 3.0 * scale) }
            if ref.tags.contains("nut_legume") { f.nutsLegumes = min(10, f.nutsLegumes + 3.0 * scale) }
            if ref.tags.contains("omega3") { f.omega3 = min(10, f.omega3 + 3.5 * scale) }
            if ref.tags.contains("red_meat") { f.redMeat = max(-10, f.redMeat - 2.5 * scale) }
            if ref.tags.contains("processed_meat") { f.processedMeat = max(-12, f.processedMeat - 3.5 * scale) }
        }
        if sugarG > 14 {
            f.excessSugar = min(f.excessSugar, -min(12.0, (sugarG - 10.0) * 0.32))
        }
        if sodiumMg > 900 {
            f.excessSodium = min(f.excessSodium, -min(12.0, (sodiumMg - 800.0) / 140.0))
        }
        if omega3G >= 0.8 && f.omega3 < 2.0 {
            f.omega3 = min(10.0, omega3G * 2.5)
        }
        if fiberG >= 5.0 && f.wholeGrains == 0 && f.vegetables == 0 && f.fruit == 0 {
            f.wholeGrains = min(6.0, fiberG * 0.5)
        }
        return f
    }

    // MARK: - 3. Fuzzy Spanish Food Matcher

    static func normalize(_ raw: String) -> String {
        raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            .replacingOccurrences(of: "[^a-z0-9%\\.,/\\s]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let stopWords: Set<String> = [
        "de", "del", "la", "el", "los", "las", "un", "una", "unos", "unas", "con", "sin",
        "en", "al", "a", "por", "para", "y", "e", "o", "mi", "tu", "su", "plato", "racion",
        "porcion", "taza", "vaso", "cucharada", "cucharadas", "cucharadita", "cucharaditas",
        "cda", "cdas", "cdta", "cdtas", "scoop", "cazo", "punado", "lata", "rebanada", "rebanadas",
        "loncha", "lonchas", "trozo", "filete", "pieza", "piezas", "gramos", "gr", "g", "ml", "kg",
        "medio", "media", "dos", "tres", "cuatro", "cinco", "par"
    ]

    static func matchLocalFood(name: String, preparation: String = "") -> SpanishFoodReference? {
        let queryRaw = normalize(preparation.isEmpty ? name : "\(name) \(preparation)")
        let nameOnly = normalize(name)
        guard !nameOnly.isEmpty else { return nil }

        let isQtyToken: (String) -> Bool = { tok in
            guard let first = tok.first, first.isNumber else { return false }
            return !tok.contains("%") // keep "0%", "70%", "85%"
        }
        let queryTokens = Set(queryRaw.split(separator: " ").map(String.init).filter { $0.count >= 2 && !stopWords.contains($0) && !isQtyToken($0) })
        let nameTokens = Set(nameOnly.split(separator: " ").map(String.init).filter { $0.count >= 2 && !stopWords.contains($0) && !isQtyToken($0) })
        guard !nameTokens.isEmpty else { return nil }

        let wantsRaw = queryRaw.contains("crudo") || queryRaw.contains("cruda") || queryRaw.contains("en seco")
        let wantsFried = queryRaw.contains("frito") || queryRaw.contains("frita") || queryRaw.contains("rebozado") || queryRaw.contains("empanado")
        let wantsWhole = queryRaw.contains("integral") || queryRaw.contains("centeno")
        let wantsSkim = queryRaw.contains("desnatad") || queryRaw.contains("0%") || queryRaw.contains("light") || queryRaw.contains("zero") || queryRaw.contains("sin azucar")

        var best: SpanishFoodReference? = nil
        var bestScore: Double = 0

        for ref in catalog {
            var refBest: Double = 0
            for alias in ref.aliases {
                let normAlias = normalize(alias)
                if normAlias == nameOnly || normAlias == queryRaw {
                    refBest = max(refBest, 100.0)
                    continue
                }
                let aliasTokens = Set(normAlias.split(separator: " ").map(String.init).filter { $0.count >= 2 && !stopWords.contains($0) })
                guard !aliasTokens.isEmpty else { continue }

                var overlap = 0.0
                for at in aliasTokens {
                    if queryTokens.contains(at) {
                        overlap += 1.0
                    } else if at.count >= 4, queryTokens.contains(where: { $0.hasPrefix(at) || at.hasPrefix($0) }) {
                        overlap += 0.82
                    }
                }
                guard overlap > 0 else { continue }

                let recall = overlap / Double(aliasTokens.count)
                let precision = overlap / Double(max(nameTokens.count, 1))
                // Require strong coverage of alias tokens so "arroz con leche" never matches plain "arroz blanco" lightly
                guard recall >= 0.75 || (aliasTokens.count == 1 && overlap >= 0.82 && precision >= 0.5) else { continue }

                var score = (recall * 0.62 + precision * 0.38) * 85.0
                if queryRaw.contains(normAlias) {
                    score += min(Double(normAlias.count) * 0.55, 14.0)
                }

                // State bonuses / penalties (raw vs cooked, fried vs grilled, integral vs white, skim vs whole)
                let normCanon = normalize(ref.canonicalName)
                if wantsRaw && normCanon.contains("crudo") { score += 12 }
                if !wantsRaw && normCanon.contains("crudo") { score -= 18 }
                if wantsFried && (normCanon.contains("frit") || normCanon.contains("rebozad")) { score += 12 }
                if !wantsFried && (normCanon.contains("frit") || normCanon.contains("rebozad")) { score -= 14 }
                if wantsWhole && normCanon.contains("integral") { score += 10 }
                if !wantsWhole && normCanon.contains("integral") { score -= 8 }
                if wantsSkim && (normCanon.contains("desnat") || normCanon.contains("0%") || normCanon.contains("zero")) { score += 12 }
                if !wantsSkim && (normCanon.contains("desnat") || normCanon.contains("0%") || normCanon.contains("zero")) { score -= 10 }

                if score > refBest { refBest = score }
            }
            if refBest > bestScore {
                bestScore = refBest
                best = ref
            }
        }

        return bestScore >= 52.0 ? best : nil
    }

    // MARK: - 4. Hybrid Grounding (Mis Alimentos -> Embedded Spanish/BEDCA -> USDA FoodData Central / OFF)

    static func groundIngredients(
        _ rawItems: [MealIngredientItem],
        savedFoods: [SavedFoodLibraryItem] = [],
        allowNetwork: Bool = true,
        session: URLSession = AppSecurityGuard.secureEphemeralSession
    ) async -> (items: [MealIngredientItem], groundedCount: Int) {
        var result = rawItems
        var groundedCount = 0
        var pendingNetworkIndices: [Int] = []

        for idx in result.indices {
            let item = result[idx]
            let normName = normalize(item.name)

            // Tier A: User's personal "Mis alimentos" exact / strong match
            if let fav = savedFoods.first(where: {
                let fn = normalize($0.title)
                return !fn.isEmpty && (fn == normName || (fn.count >= 5 && (normName.contains(fn) || fn.contains(normName))))
            }) {
                // Convert saved-food absolute serving macros to per-100g accurately for ANY portion size (including < 100g scoops!)
                let safeG = max(item.grams, 1.0)
                let inv = 100.0 / safeG
                result[idx].kcalPer100g = Double(fav.kcal) * inv
                result[idx].proteinPer100g = Double(fav.proteinG) * inv
                result[idx].carbsPer100g = Double(fav.carbsG) * inv
                result[idx].fatPer100g = Double(fav.fatG) * inv
                result[idx].caffeineMgPer100g = (fav.caffeineMg ?? 0) * inv
                result[idx].alcoholDrinksPer100g = (fav.alcoholDrinks ?? 0) * inv
                result[idx].calciumMgPer100g = (fav.calciumMg ?? 0) * inv
                result[idx].dbSource = "Mis alimentos"
                groundedCount += 1
                continue
            }

            // Tier B: Embedded BEDCA / Spanish reference table (0 ms latency, full 12 nutrients!)
            if let ref = matchLocalFood(name: item.name, preparation: item.preparation) {
                result[idx].kcalPer100g = ref.kcal
                result[idx].proteinPer100g = ref.protein
                result[idx].carbsPer100g = ref.carbs
                result[idx].fatPer100g = ref.fat
                result[idx].fiberPer100g = ref.fiber
                result[idx].sugarPer100g = ref.sugar
                result[idx].sodiumMgPer100g = ref.sodiumMg
                result[idx].potassiumMgPer100g = ref.potassiumMg
                result[idx].magnesiumMgPer100g = ref.magnesiumMg
                result[idx].ironMgPer100g = ref.ironMg
                result[idx].vitaminDMcgPer100g = ref.vitaminDMcg
                result[idx].omega3GPer100g = ref.omega3G
                result[idx].calciumMgPer100g = ref.calciumMg
                result[idx].caffeineMgPer100g = ref.caffeineMg
                result[idx].alcoholDrinksPer100g = ref.alcoholDrinksPer100g
                result[idx].dbSource = "BD ES"
                groundedCount += 1
                continue
            }

            if allowNetwork && pendingNetworkIndices.count < 3 {
                pendingNetworkIndices.append(idx)
            }
        }

        // Tier C: Lightweight concurrent online lookup (OpenFoodFacts ES -> USDA FDC Foundation/SR Legacy)
        if allowNetwork && !pendingNetworkIndices.isEmpty {
            let itemsSnapshot = result
            let lookups = await withTaskGroup(of: (Int, SpanishFoodReference?, String).self) { group in
                for idx in pendingNetworkIndices {
                    let query = itemsSnapshot[idx].name
                    group.addTask {
                        if let usda = await fetchUsdaFoodReference(query: query, session: session) {
                            return (idx, usda, "USDA")
                        }
                        return (idx, nil, "IA")
                    }
                }
                var out: [(Int, SpanishFoodReference?, String)] = []
                for await pair in group { out.append(pair) }
                return out
            }

            for (idx, refOpt, src) in lookups {
                if let ref = refOpt {
                    result[idx].kcalPer100g = ref.kcal
                    result[idx].proteinPer100g = ref.protein
                    result[idx].carbsPer100g = ref.carbs
                    result[idx].fatPer100g = ref.fat
                    result[idx].fiberPer100g = ref.fiber
                    result[idx].sugarPer100g = ref.sugar
                    result[idx].sodiumMgPer100g = ref.sodiumMg
                    result[idx].potassiumMgPer100g = ref.potassiumMg
                    result[idx].magnesiumMgPer100g = ref.magnesiumMg
                    result[idx].ironMgPer100g = ref.ironMg
                    result[idx].vitaminDMcgPer100g = ref.vitaminDMcg
                    result[idx].omega3GPer100g = ref.omega3G
                    result[idx].calciumMgPer100g = ref.calciumMg
                    result[idx].dbSource = src
                    groundedCount += 1
                } else if result[idx].dbSource == nil {
                    result[idx].dbSource = "IA"
                }
            }
        }

        for idx in result.indices where result[idx].dbSource == nil {
            result[idx].dbSource = "IA"
        }

        return (result, groundedCount)
    }

    /// Queries USDA FoodData Central public Foundation/SR Legacy endpoint (tight 2.6s timeout, cached).
    static func fetchUsdaFoodReference(query: String, session: URLSession = AppSecurityGuard.secureEphemeralSession) async -> SpanishFoodReference? {
        let key = normalize(query)
        guard key.count >= 3 else { return nil }
        if let hit = cacheLock.withLock({ usdaCache[key] }) { return hit }

        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "api.nal.usda.gov"
        comps.path = "/fdc/v1/foods/search"
        comps.queryItems = [
            URLQueryItem(name: "api_key", value: "DEMO_KEY"),
            URLQueryItem(name: "query", value: String(query.prefix(100))),
            URLQueryItem(name: "pageSize", value: "3"),
            URLQueryItem(name: "dataType", value: "Foundation,SR Legacy")
        ]
        guard let url = comps.url else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 2.6
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, http) = try await AppSecurityGuard.fetchBoundedData(
                request: req,
                session: session,
                maxBytes: 512 * 1024
            )
            guard (200...299).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let foods = json["foods"] as? [[String: Any]],
                  let first = foods.first,
                  let nutrients = first["foodNutrients"] as? [[String: Any]] else {
                return nil
            }

            func nutVal(_ ids: Set<Int>) -> Double {
                for n in nutrients {
                    let nid = (n["nutrientId"] as? Int) ?? (n["nutrientNumber"] as? String).flatMap(Int.init) ?? -1
                    if ids.contains(nid) {
                        if let v = n["value"] as? NSNumber { return max(0, v.doubleValue) }
                    }
                }
                return 0
            }

            let kcal = nutVal([1008, 2047, 2048])
            let p = nutVal([1003])
            let c = nutVal([1005])
            let f = nutVal([1004])
            guard kcal > 0 || (p + c + f) > 0 else { return nil }

            let ref = SpanishFoodReference(
                query,
                aliases: [key],
                defaultGrams: 100,
                kcal: kcal > 0 ? kcal : (p * 4 + c * 4 + f * 9),
                p: p,
                c: c,
                f: f,
                fiber: nutVal([1079]),
                sugar: nutVal([2000, 1063]),
                sodium: nutVal([1093]),
                potassium: nutVal([1092]),
                magnesium: nutVal([1090]),
                iron: nutVal([1089]),
                vitD: nutVal([1114]),
                omega3: nutVal([1278, 1271, 1404]),
                calcium: nutVal([1087]),
                caffeine: nutVal([1057])
            )
            cacheLock.withLock { usdaCache[key] = ref }
            return ref
        } catch {
            return nil
        }
    }

    // MARK: - 5. Spanish Natural-Language Quantity & Gram Parser (Offline Resilience Engine)

    static func estimateMealFromText(
        _ rawText: String,
        hasPhoto: Bool,
        savedFoods: [SavedFoodLibraryItem] = []
    ) -> AnalyzedMealEstimate {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let normAll = normalize(trimmed)

        // Split Spanish natural meal description into ingredient clauses
        let separated = normAll
            .replacingOccurrences(of: " + ", with: "|")
            .replacingOccurrences(of: "+", with: "|")
            .replacingOccurrences(of: ",", with: "|")
            .replacingOccurrences(of: ";", with: "|")
            .replacingOccurrences(of: "\n", with: "|")
            .replacingOccurrences(of: " y ", with: "|")
            .replacingOccurrences(of: " e ", with: "|")
            .replacingOccurrences(of: " con ", with: "|")
            .replacingOccurrences(of: " mas ", with: "|")
        let clauses = separated.split(separator: "|").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        var parsedIngredients: [MealIngredientItem] = []
        var matchedKeys = Set<String>()

        for clause in clauses {
            // 1. Check user's personal saved foods first
            if let fav = savedFoods.first(where: {
                let fn = normalize($0.title)
                return fn.count >= 4 && (clause.contains(fn) || fn.contains(clause))
            }) {
                let mult = parseCountMultiplier(in: clause) ?? 1.0
                let item = MealIngredientItem.fromAbsoluteTotals(
                    name: fav.title,
                    grams: 100.0 * mult,
                    dbSource: "Mis alimentos",
                    kcal: Double(fav.kcal) * mult,
                    proteinG: Double(fav.proteinG) * mult,
                    carbsG: Double(fav.carbsG) * mult,
                    fatG: Double(fav.fatG) * mult,
                    calciumMg: (fav.calciumMg ?? 0) * mult,
                    caffeineMg: (fav.caffeineMg ?? 0) * mult,
                    alcoholDrinks: (fav.alcoholDrinks ?? 0) * mult
                )
                parsedIngredients.append(item)
                continue
            }

            // 2. Match against ~180-food embedded Spanish/BEDCA table
            if let ref = matchLocalFood(name: clause) {
                let grams = parseGrams(in: clause, defaultGrams: ref.defaultGrams, canonicalName: ref.canonicalName)
                let key = normalize(ref.canonicalName)
                if matchedKeys.insert(key).inserted || grams != ref.defaultGrams {
                    parsedIngredients.append(ref.toIngredient(grams: grams, source: "BD ES"))
                }
                continue
            }

            // 3. Fallback: scan individual keywords inside longer multi-food clause
            for ref in catalog {
                let key = normalize(ref.canonicalName)
                guard !matchedKeys.contains(key) else { continue }
                if let hitAlias = ref.aliases.first(where: { alias in
                    let na = normalize(alias)
                    return na.count >= 4 && containsWord(na, in: clause)
                }) {
                    let grams = parseGramsAround(keyword: hitAlias, in: clause, defaultGrams: ref.defaultGrams, canonicalName: ref.canonicalName)
                    matchedKeys.insert(key)
                    parsedIngredients.append(ref.toIngredient(grams: grams, source: "BD ES"))
                }
            }
        }

        let cleanTitle: String = {
            if !trimmed.isEmpty {
                return String((trimmed.prefix(1).uppercased() + trimmed.dropFirst()).prefix(60))
            }
            return hasPhoto ? "Plato fotografiado" : "Comida registrada"
        }()

        if parsedIngredients.isEmpty {
            let fallbackItem = MealIngredientItem.fromAbsoluteTotals(
                name: cleanTitle,
                grams: 250,
                dbSource: "Estimación",
                kcal: 460,
                proteinG: 28,
                carbsG: 44,
                fatG: 18,
                calciumMg: 90
            )
            return aggregateIngredients(
                [fallbackItem],
                baseTitle: cleanTitle,
                aiQualityScore: 76,
                summary: hasPhoto
                    ? "Configura tu API Key de Gemini o escanea el código/etiqueta nutricional para análisis visual exacto. Puedes editar los gramos o macros abajo."
                    : "No se detectaron ingredientes conocidos en modo offline. Añade cantidades concretas (ej. «180g pollo, 120g arroz») o configura Gemini.",
                usedLiveAI: false,
                modelUsed: "local-nutrition",
                confidence: .low,
                detectedMode: "offline",
                groundedCount: 0
            )
        }

        let hasExplicitGrams = normAll.range(of: "\\b\\d+([\\.,]\\d+)?\\s*(g|gr|gramos|ml|kg|l|cda|cdas|cdta|scoop|cazo)\\b", options: .regularExpression) != nil
        return aggregateIngredients(
            parsedIngredients,
            baseTitle: cleanTitle,
            summary: "Calculado localmente en base de datos nutricional española (\(parsedIngredients.count) ingrediente\(parsedIngredients.count == 1 ? "" : "s")). Puedes ajustar los gramos de cada uno abajo.",
            usedLiveAI: false,
            modelUsed: "BD ES local",
            confidence: hasExplicitGrams ? .high : .medium,
            detectedMode: "offline",
            groundedCount: parsedIngredients.count
        )
    }

    private static func containsWord(_ word: String, in text: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: word)
        return text.range(of: "\\b\(escaped)\\b", options: .regularExpression) != nil
    }

    private static func parseGrams(in clause: String, defaultGrams: Double, canonicalName: String) -> Double {
        let low = normalize(clause)
        // Explicit weight/volume: "200g", "180 gr", "250 ml", "0.5 kg", "0,25 l"
        if let rx = try? NSRegularExpression(pattern: "(\\d+(?:[\\.,]\\d+)?)\\s*(kg|g|gr|gramos|ml|cl|dl|l|litros?)\\b"),
           let match = rx.firstMatch(in: low, range: NSRange(low.startIndex..., in: low)),
           let r1 = Range(match.range(at: 1), in: low),
           let r2 = Range(match.range(at: 2), in: low),
           let val = Double(low[r1].replacingOccurrences(of: ",", with: ".")) {
            let unit = String(low[r2])
            switch unit {
            case "kg": return min(max(val * 1000.0, 1), 3000)
            case "l", "litro", "litros": return min(max(val * 1000.0, 1), 3000)
            case "dl": return min(max(val * 100.0, 1), 3000)
            case "cl": return min(max(val * 10.0, 1), 3000)
            default: return min(max(val, 1), 3000)
            }
        }

        // Household measures: cucharadas, cucharaditas, vasos, tazas, scoops, rebanadas, lonchas, puñados, latas
        let count = parseCountMultiplier(in: low) ?? 1.0
        let canonLow = normalize(canonicalName)
        if low.contains("cucharadita") || low.contains("cdta") {
            return count * (canonLow.contains("aceite") ? 4.5 : 5.0)
        }
        if low.contains("cucharada") || low.contains("cda") || low.contains("chorro") || low.contains("chorrito") {
            return count * (canonLow.contains("aceite") ? 10.0 : 14.0)
        }
        if low.contains("scoop") || low.contains("cazo") {
            return count * 30.0
        }
        if low.contains("punado") {
            return count * 30.0
        }
        if low.contains("vaso") || low.contains("taza") || low.contains("copa") {
            return count * (canonLow.contains("vino") ? 150.0 : (canonLow.contains("cafe") ? 150.0 : 220.0))
        }
        if low.contains("rebanada") || low.contains("tostada") {
            return count * 32.0
        }
        if low.contains("loncha") {
            return count * 22.0
        }
        if low.contains("lata") {
            return count * (canonLow.contains("refresco") || canonLow.contains("cerveza") || canonLow.contains("cola") ? 330.0 : 60.0)
        }
        if low.contains("filete") || low.contains("pechuga") {
            return count * 150.0
        }
        return min(max(defaultGrams * count, 5.0), 2500.0)
    }

    private static func parseGramsAround(keyword: String, in clause: String, defaultGrams: Double, canonicalName: String) -> Double {
        let low = normalize(clause)
        let nk = normalize(keyword)
        guard let r = low.range(of: nk) else { return defaultGrams }
        let before = String(low[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        let tailWords = before.split(separator: " ").suffix(3).joined(separator: " ")
        return parseGrams(in: "\(tailWords) \(nk)", defaultGrams: defaultGrams, canonicalName: canonicalName)
    }

    private static func parseCountMultiplier(in text: String) -> Double? {
        let tokens = text.split(separator: " ").map(String.init)
        for (i, tok) in tokens.enumerated() {
            switch tok {
            case "1/2", "medio", "media": return 0.5
            case "1/4", "cuarto": return 0.25
            case "3/4": return 0.75
            case "par": return 2.0
            case "un", "una", "uno": return 1.0
            case "dos": return 2.0
            case "tres": return 3.0
            case "cuatro": return 4.0
            case "cinco": return 5.0
            case "seis": return 6.0
            default:
                if let n = Double(tok.replacingOccurrences(of: ",", with: ".")), (0.2...12.0).contains(n) {
                    // Don't treat "70%" or "85%" chocolate percentage as a multiplier
                    if i + 1 < tokens.count && (tokens[i + 1] == "%" || tokens[i + 1].hasPrefix("g") || tokens[i + 1].hasPrefix("ml")) {
                        continue
                    }
                    return n
                }
            }
        }
        return nil
    }

    // MARK: - 6. Curated Spanish (BEDCA) + USDA Reference Catalog (~165 Core Real Foods per 100g)

    static let catalog: [SpanishFoodReference] = [
        // --- HUEVOS Y PROTEÍNAS ---
        SpanishFoodReference("Huevo entero", aliases: ["huevo", "huevos", "huevo cocido", "huevo duro", "huevo a la plancha", "huevo revuelto", "huevos revueltos", "huevo poche"], defaultGrams: 60, kcal: 147, p: 12.6, c: 0.8, f: 10.3, fiber: 0, sugar: 0.4, sodium: 140, potassium: 132, magnesium: 12, iron: 1.8, vitD: 2.0, omega3: 0.12, calcium: 53, qDelta: 6, tags: ["healthy_fat"]),
        SpanishFoodReference("Huevo frito", aliases: ["huevo frito", "huevos fritos"], defaultGrams: 65, kcal: 196, p: 13.6, c: 0.8, f: 15.0, sodium: 205, potassium: 145, magnesium: 12, iron: 1.9, vitD: 2.0, omega3: 0.12, calcium: 58, qDelta: 2),
        SpanishFoodReference("Clara de huevo", aliases: ["clara de huevo", "claras de huevo", "claras"], defaultGrams: 100, kcal: 52, p: 10.9, c: 0.7, f: 0.2, sodium: 166, potassium: 163, magnesium: 11, iron: 0.1, calcium: 7, qDelta: 6),
        SpanishFoodReference("Tortilla francesa", aliases: ["tortilla francesa", "tortilla de huevos"], defaultGrams: 120, kcal: 154, p: 11.0, c: 0.7, f: 11.7, sodium: 190, potassium: 125, magnesium: 11, iron: 1.6, vitD: 1.8, calcium: 48, qDelta: 5),
        SpanishFoodReference("Tortilla de patatas", aliases: ["tortilla de patatas", "tortilla espanola", "tortilla de patata", "pincho de tortilla"], defaultGrams: 160, kcal: 158, p: 5.8, c: 12.5, f: 9.4, fiber: 1.2, sugar: 0.9, sodium: 280, potassium: 310, magnesium: 18, iron: 0.9, vitD: 0.8, calcium: 30, qDelta: 1),
        SpanishFoodReference("Pechuga de pollo a la plancha", aliases: ["pechuga de pollo", "pollo a la plancha", "pollo plancha", "pollo asado", "pollo cocido", "pollo", "filete de pollo"], defaultGrams: 150, kcal: 165, p: 31.0, c: 0.0, f: 3.6, sodium: 74, potassium: 256, magnesium: 29, iron: 1.0, vitD: 0.1, omega3: 0.06, calcium: 15, qDelta: 7),
        SpanishFoodReference("Pechuga de pollo cruda", aliases: ["pechuga de pollo cruda", "pollo crudo"], defaultGrams: 150, kcal: 120, p: 22.5, c: 0.0, f: 2.6, sodium: 65, potassium: 245, magnesium: 26, iron: 0.8, calcium: 11, qDelta: 7),
        SpanishFoodReference("Contramuslo / muslo de pollo", aliases: ["contramuslo de pollo", "muslo de pollo", "alitas de pollo", "pollo con piel"], defaultGrams: 150, kcal: 209, p: 26.0, c: 0.0, f: 11.0, sodium: 84, potassium: 240, magnesium: 23, iron: 1.3, vitD: 0.2, calcium: 12, qDelta: 4),
        SpanishFoodReference("Pollo empanado / rebozado", aliases: ["pollo empanado", "pollo frito", "pollo rebozado", "nuggets", "fingers de pollo"], defaultGrams: 140, kcal: 268, p: 17.5, c: 15.5, f: 15.0, sodium: 490, potassium: 210, magnesium: 20, iron: 1.1, calcium: 18, qDelta: -6),
        SpanishFoodReference("Pechuga de pavo a la plancha", aliases: ["pechuga de pavo", "pavo plancha", "pavo a la plancha", "solomillo de pavo", "pavo"], defaultGrams: 150, kcal: 135, p: 29.0, c: 0.0, f: 1.7, sodium: 68, potassium: 260, magnesium: 28, iron: 1.1, calcium: 14, qDelta: 7),
        SpanishFoodReference("Fiambre de pavo", aliases: ["fiambre de pavo", "jamon de pavo", "pavo lonchas", "pechuga de pavo lonchas"], defaultGrams: 50, kcal: 96, p: 17.5, c: 1.8, f: 2.0, sodium: 780, potassium: 220, magnesium: 18, iron: 0.9, calcium: 12, qDelta: 0, tags: ["processed_meat"]),
        SpanishFoodReference("Ternera magra a la plancha", aliases: ["ternera", "filete de ternera", "solomillo de ternera", "entrecot", "chuleton", "carne de ternera", "vaca"], defaultGrams: 160, kcal: 198, p: 28.0, c: 0.0, f: 9.2, sodium: 65, potassium: 330, magnesium: 24, iron: 2.9, vitD: 0.1, omega3: 0.08, calcium: 12, qDelta: 3, tags: ["red_meat"]),
        SpanishFoodReference("Carne picada de ternera", aliases: ["carne picada", "carne picada ternera", "ternera picada", "albondigas"], defaultGrams: 140, kcal: 235, p: 25.5, c: 0.0, f: 14.5, sodium: 78, potassium: 310, magnesium: 21, iron: 2.6, calcium: 18, qDelta: 1, tags: ["red_meat"]),
        SpanishFoodReference("Lomo de cerdo a la plancha", aliases: ["lomo de cerdo", "solomillo de cerdo", "cerdo plancha", "cerdo", "secreto iberico", "chuleta de cerdo"], defaultGrams: 150, kcal: 185, p: 27.0, c: 0.0, f: 8.2, sodium: 62, potassium: 360, magnesium: 26, iron: 1.0, vitD: 0.5, calcium: 10, qDelta: 2, tags: ["red_meat"]),
        SpanishFoodReference("Jamón serrano / ibérico", aliases: ["jamon serrano", "jamon iberico", "jamon curado", "jamon"], defaultGrams: 40, kcal: 245, p: 31.0, c: 0.0, f: 13.5, sodium: 1850, potassium: 260, magnesium: 22, iron: 2.3, calcium: 18, qDelta: 0, tags: ["processed_meat"]),
        SpanishFoodReference("Jamón cocido / york", aliases: ["jamon york", "jamon cocido", "jamon dulce"], defaultGrams: 45, kcal: 108, p: 18.5, c: 1.2, f: 3.2, sodium: 820, potassium: 240, magnesium: 18, iron: 1.1, calcium: 10, qDelta: 0, tags: ["processed_meat"]),
        SpanishFoodReference("Lomo embuchado", aliases: ["lomo embuchado", "cana de lomo"], defaultGrams: 40, kcal: 200, p: 33.0, c: 0.5, f: 7.2, sodium: 1600, potassium: 320, magnesium: 24, iron: 1.8, calcium: 14, qDelta: 1, tags: ["processed_meat"]),
        SpanishFoodReference("Bacon / panceta", aliases: ["bacon", "beicon", "panceta", "tocino"], defaultGrams: 35, kcal: 468, p: 33.0, c: 1.3, f: 36.0, sodium: 1680, potassium: 380, magnesium: 22, iron: 1.2, calcium: 12, qDelta: -10, tags: ["processed_meat"]),
        SpanishFoodReference("Chorizo / fuet / salchichón", aliases: ["chorizo", "fuet", "salchichon", "salami", "longaniza", "sobrasada", "embutido"], defaultGrams: 40, kcal: 395, p: 24.0, c: 2.0, f: 32.5, sodium: 1450, potassium: 340, magnesium: 18, iron: 2.4, calcium: 20, qDelta: -9, tags: ["processed_meat"]),
        SpanishFoodReference("Salchichas", aliases: ["salchicha", "salchichas", "frankfurt", "perrito caliente", "hot dog"], defaultGrams: 75, kcal: 265, p: 12.5, c: 3.0, f: 22.5, sodium: 980, potassium: 190, magnesium: 13, iron: 1.2, calcium: 22, qDelta: -9, tags: ["processed_meat"]),

        // --- PESCADOS Y MARISCOS ---
        SpanishFoodReference("Salmón a la plancha", aliases: ["salmon", "salmon plancha", "salmon al horno", "lomo de salmon"], defaultGrams: 160, kcal: 206, p: 22.1, c: 0.0, f: 12.4, sodium: 59, potassium: 384, magnesium: 30, iron: 0.4, vitD: 11.0, omega3: 2.26, calcium: 13, qDelta: 9, tags: ["healthy_fat", "omega3"]),
        SpanishFoodReference("Salmón ahumado", aliases: ["salmon ahumado"], defaultGrams: 60, kcal: 175, p: 22.0, c: 0.0, f: 9.5, sodium: 1350, potassium: 310, magnesium: 25, iron: 0.6, vitD: 9.5, omega3: 1.8, calcium: 15, qDelta: 6, tags: ["healthy_fat", "omega3"]),
        SpanishFoodReference("Atún al natural", aliases: ["atun al natural", "atun natural", "lata de atun", "atun", "bonito"], defaultGrams: 60, kcal: 116, p: 25.5, c: 0.0, f: 0.8, sodium: 320, potassium: 237, magnesium: 27, iron: 1.5, vitD: 1.7, omega3: 0.30, calcium: 11, qDelta: 7, tags: ["omega3"]),
        SpanishFoodReference("Atún en aceite de oliva", aliases: ["atun en aceite", "atun en aceite de oliva", "atun aceite"], defaultGrams: 60, kcal: 198, p: 26.0, c: 0.0, f: 10.2, sodium: 360, potassium: 230, magnesium: 28, iron: 1.4, vitD: 2.0, omega3: 0.35, calcium: 12, qDelta: 6, tags: ["healthy_fat", "omega3"]),
        SpanishFoodReference("Atún a la plancha", aliases: ["atun plancha", "atun a la plancha", "tataki de atun"], defaultGrams: 160, kcal: 144, p: 29.0, c: 0.0, f: 2.5, sodium: 47, potassium: 440, magnesium: 44, iron: 1.3, vitD: 4.5, omega3: 0.65, calcium: 10, qDelta: 8, tags: ["omega3"]),
        SpanishFoodReference("Merluza / bacalao / pescado blanco", aliases: ["merluza", "bacalao", "lubina", "dorada", "rape", "lenguado", "pescado blanco", "pescado"], defaultGrams: 160, kcal: 96, p: 20.5, c: 0.0, f: 1.4, sodium: 85, potassium: 350, magnesium: 30, iron: 0.6, vitD: 1.5, omega3: 0.35, calcium: 24, qDelta: 8, tags: ["omega3"]),
        SpanishFoodReference("Sardinas / caballa / boquerones", aliases: ["sardinas", "sardina", "caballa", "boquerones", "anchoas", "pescado azul"], defaultGrams: 100, kcal: 208, p: 24.6, c: 0.0, f: 11.5, sodium: 307, potassium: 397, magnesium: 39, iron: 2.9, vitD: 4.8, omega3: 1.65, calcium: 382, qDelta: 9, tags: ["healthy_fat", "omega3"]),
        SpanishFoodReference("Gambas / langostinos", aliases: ["gambas", "langostinos", "camarones", "gambones"], defaultGrams: 120, kcal: 99, p: 21.0, c: 0.2, f: 1.1, sodium: 240, potassium: 259, magnesium: 37, iron: 0.5, vitD: 0.1, omega3: 0.35, calcium: 70, qDelta: 6),
        SpanishFoodReference("Mejillones / pulpo / calamares", aliases: ["mejillones", "pulpo", "calamares", "sepia", "chipirones", "marisco"], defaultGrams: 130, kcal: 95, p: 17.5, c: 2.8, f: 1.5, sodium: 290, potassium: 310, magnesium: 35, iron: 4.2, vitD: 0.1, omega3: 0.45, calcium: 36, qDelta: 7),

        // --- LÁCTEOS, BEBIDAS VEGETALES Y SUPLEMENTOS ---
        SpanishFoodReference("Leche entera", aliases: ["leche entera", "leche"], defaultGrams: 220, kcal: 64, p: 3.2, c: 4.8, f: 3.6, sugar: 4.8, sodium: 44, potassium: 150, magnesium: 11, iron: 0.05, vitD: 0.1, calcium: 120, qDelta: 3),
        SpanishFoodReference("Leche semidesnatada", aliases: ["leche semidesnatada", "leche semi"], defaultGrams: 220, kcal: 47, p: 3.3, c: 4.8, f: 1.6, sugar: 4.8, sodium: 45, potassium: 155, magnesium: 12, iron: 0.05, vitD: 0.1, calcium: 122, qDelta: 4),
        SpanishFoodReference("Leche desnatada", aliases: ["leche desnatada", "leche 0%"], defaultGrams: 220, kcal: 35, p: 3.4, c: 4.9, f: 0.2, sugar: 4.9, sodium: 45, potassium: 160, magnesium: 12, iron: 0.05, vitD: 0.1, calcium: 125, qDelta: 4),
        SpanishFoodReference("Bebida de avena", aliases: ["bebida de avena", "leche de avena"], defaultGrams: 220, kcal: 46, p: 1.0, c: 7.2, f: 1.4, fiber: 0.8, sugar: 4.0, sodium: 40, potassium: 120, magnesium: 10, iron: 0.3, calcium: 120, qDelta: 3),
        SpanishFoodReference("Bebida de soja", aliases: ["bebida de soja", "leche de soja"], defaultGrams: 220, kcal: 38, p: 3.3, c: 1.8, f: 1.8, fiber: 0.5, sugar: 1.2, sodium: 35, potassium: 140, magnesium: 18, iron: 0.5, calcium: 120, qDelta: 5),
        SpanishFoodReference("Bebida de almendra", aliases: ["bebida de almendra", "leche de almendra", "leche de almendras"], defaultGrams: 220, kcal: 22, p: 0.6, c: 1.5, f: 1.4, fiber: 0.3, sugar: 1.0, sodium: 55, potassium: 70, magnesium: 12, iron: 0.2, calcium: 120, qDelta: 4),
        SpanishFoodReference("Yogur griego natural", aliases: ["yogur griego", "yogur griego natural"], defaultGrams: 125, kcal: 118, p: 5.5, c: 4.2, f: 9.0, sugar: 4.2, sodium: 45, potassium: 141, magnesium: 12, iron: 0.1, calcium: 115, qDelta: 4),
        SpanishFoodReference("Yogur natural", aliases: ["yogur natural", "yogur", "yogurt"], defaultGrams: 125, kcal: 61, p: 3.8, c: 4.7, f: 3.0, sugar: 4.7, sodium: 50, potassium: 155, magnesium: 13, iron: 0.1, calcium: 135, qDelta: 5),
        SpanishFoodReference("Yogur proteico / Skyr", aliases: ["yogur proteico", "yogur proteinas", "skyr", "yogur griego 0%", "yogur desnatado"], defaultGrams: 150, kcal: 62, p: 10.0, c: 4.2, f: 0.3, sugar: 4.0, sodium: 48, potassium: 150, magnesium: 12, iron: 0.1, calcium: 130, qDelta: 7),
        SpanishFoodReference("Kéfir natural", aliases: ["kefir", "kefir natural"], defaultGrams: 150, kcal: 56, p: 3.5, c: 4.2, f: 2.8, sugar: 4.0, sodium: 45, potassium: 150, magnesium: 12, calcium: 120, qDelta: 7),
        SpanishFoodReference("Queso fresco batido 0%", aliases: ["queso fresco batido", "queso batido", "queso fresco batido 0%"], defaultGrams: 150, kcal: 46, p: 8.0, c: 3.5, f: 0.1, sugar: 3.5, sodium: 40, potassium: 120, magnesium: 10, calcium: 120, qDelta: 7),
        SpanishFoodReference("Queso cottage / requesón", aliases: ["queso cottage", "cottage", "requeson", "queso fresco", "queso de burgos"], defaultGrams: 100, kcal: 98, p: 11.8, c: 3.4, f: 4.2, sugar: 2.7, sodium: 340, potassium: 104, magnesium: 8, calcium: 95, qDelta: 6),
        SpanishFoodReference("Queso mozzarella", aliases: ["mozzarella", "queso mozzarella", "burrata"], defaultGrams: 60, kcal: 270, p: 21.0, c: 2.2, f: 19.5, sodium: 480, potassium: 80, magnesium: 20, calcium: 505, qDelta: 3),
        SpanishFoodReference("Queso curado / manchego", aliases: ["queso curado", "queso manchego", "queso semicurado", "queso", "queso cheddar", "parmesano", "queso rallado"], defaultGrams: 40, kcal: 392, p: 25.5, c: 0.8, f: 32.0, sodium: 720, potassium: 95, magnesium: 28, iron: 0.5, vitD: 0.4, calcium: 760, qDelta: 1),
        SpanishFoodReference("Queso crema / Philadelphia", aliases: ["queso crema", "philadelphia", "queso de untar"], defaultGrams: 30, kcal: 255, p: 5.5, c: 4.0, f: 24.0, sodium: 320, potassium: 110, magnesium: 8, calcium: 98, qDelta: -1),
        SpanishFoodReference("Proteína whey (polvo)", aliases: ["proteina whey", "whey", "batido de proteina", "batido proteina", "proteina en polvo", "proteina aislada", "proteina"], defaultGrams: 30, kcal: 390, p: 78.0, c: 7.5, f: 5.0, sugar: 4.5, sodium: 220, potassium: 420, magnesium: 65, iron: 1.2, calcium: 380, qDelta: 5),

        // --- CEREALES, PAN, ARROZ, PASTA Y TUBÉRCULOS ---
        SpanishFoodReference("Arroz blanco cocido", aliases: ["arroz blanco", "arroz cocido", "arroz basmati", "arroz", "arroz hervido", "vasito de arroz"], defaultGrams: 160, kcal: 130, p: 2.7, c: 28.2, f: 0.3, fiber: 0.4, sugar: 0.1, sodium: 5, potassium: 35, magnesium: 12, iron: 0.2, calcium: 10, qDelta: 3),
        SpanishFoodReference("Arroz blanco crudo", aliases: ["arroz crudo", "arroz en seco", "arroz blanco crudo"], defaultGrams: 75, kcal: 360, p: 7.0, c: 79.0, f: 0.7, fiber: 1.3, sodium: 5, potassium: 115, magnesium: 25, iron: 0.8, calcium: 28, qDelta: 3),
        SpanishFoodReference("Arroz integral cocido", aliases: ["arroz integral", "arroz integral cocido"], defaultGrams: 160, kcal: 123, p: 2.7, c: 25.6, f: 1.0, fiber: 1.8, sodium: 4, potassium: 86, magnesium: 43, iron: 0.5, calcium: 10, qDelta: 6, tags: ["whole_grain"]),
        SpanishFoodReference("Pasta cocida", aliases: ["pasta", "pasta cocida", "espaguetis", "macarrones", "tallarines", "penne", "fideos"], defaultGrams: 180, kcal: 158, p: 5.8, c: 30.9, f: 0.9, fiber: 1.8, sugar: 0.6, sodium: 6, potassium: 44, magnesium: 18, iron: 1.3, calcium: 7, qDelta: 2),
        SpanishFoodReference("Pasta cruda (en seco)", aliases: ["pasta cruda", "pasta en seco", "espaguetis crudos", "macarrones crudos"], defaultGrams: 80, kcal: 365, p: 13.0, c: 73.0, f: 1.5, fiber: 3.2, sodium: 6, potassium: 223, magnesium: 53, iron: 1.3, calcium: 21, qDelta: 2),
        SpanishFoodReference("Pasta integral cocida", aliases: ["pasta integral", "espaguetis integrales", "macarrones integrales"], defaultGrams: 180, kcal: 148, p: 5.5, c: 29.0, f: 1.0, fiber: 4.5, sodium: 5, potassium: 120, magnesium: 42, iron: 1.5, calcium: 15, qDelta: 6, tags: ["whole_grain"]),
        SpanishFoodReference("Quinoa cocida", aliases: ["quinoa", "quinua", "quinoa cocida"], defaultGrams: 150, kcal: 120, p: 4.4, c: 21.3, f: 1.9, fiber: 2.8, sodium: 7, potassium: 172, magnesium: 64, iron: 1.5, calcium: 17, qDelta: 7, tags: ["whole_grain"]),
        SpanishFoodReference("Cuscús cocido", aliases: ["cuscus", "couscous"], defaultGrams: 150, kcal: 112, p: 3.8, c: 23.2, f: 0.2, fiber: 1.4, sodium: 5, potassium: 58, magnesium: 8, iron: 0.4, calcium: 8, qDelta: 3),
        SpanishFoodReference("Avena en copos", aliases: ["avena", "copos de avena", "porridge", "gachas de avena", "harina de avena"], defaultGrams: 60, kcal: 379, p: 13.2, c: 67.7, f: 6.5, fiber: 10.1, sugar: 1.0, sodium: 6, potassium: 362, magnesium: 138, iron: 4.3, calcium: 52, qDelta: 8, tags: ["whole_grain"]),
        SpanishFoodReference("Pan integral / centeno", aliases: ["pan integral", "tostada integral", "pan de centeno", "pan de molde integral", "pan masa madre"], defaultGrams: 50, kcal: 252, p: 9.5, c: 44.0, f: 3.2, fiber: 7.0, sugar: 3.5, sodium: 460, potassium: 248, magnesium: 75, iron: 2.5, calcium: 90, qDelta: 6, tags: ["whole_grain"]),
        SpanishFoodReference("Pan blanco / tostada", aliases: ["pan blanco", "pan", "tostada", "pan de barra", "barra de pan", "pan de molde", "pan tostado", "picos de pan"], defaultGrams: 50, kcal: 268, p: 8.8, c: 51.0, f: 2.5, fiber: 2.7, sugar: 4.2, sodium: 490, potassium: 115, magnesium: 25, iron: 1.5, calcium: 60, qDelta: 1),
        SpanishFoodReference("Tortita de arroz / maíz", aliases: ["tortita de arroz", "tortitas de arroz", "tortitas de maiz"], defaultGrams: 20, kcal: 387, p: 8.0, c: 81.5, f: 2.8, fiber: 4.0, sodium: 280, potassium: 250, magnesium: 110, iron: 1.4, calcium: 15, qDelta: 3),
        SpanishFoodReference("Tortilla de trigo / fajita", aliases: ["fajita", "tortilla de trigo", "wrap", "piadina", "pita"], defaultGrams: 60, kcal: 305, p: 8.2, c: 51.0, f: 7.2, fiber: 2.8, sugar: 3.0, sodium: 560, potassium: 130, magnesium: 22, iron: 1.4, calcium: 95, qDelta: 1),
        SpanishFoodReference("Patata cocida / asada", aliases: ["patata", "patatas", "patata cocida", "patata asada", "patatas al horno", "patatas cocidas", "pure de patata"], defaultGrams: 180, kcal: 87, p: 1.9, c: 20.1, f: 0.1, fiber: 1.8, sugar: 0.9, sodium: 6, potassium: 379, magnesium: 22, iron: 0.5, calcium: 8, qDelta: 5),
        SpanishFoodReference("Patatas fritas", aliases: ["patatas fritas", "patatas bravas", "patatas de bolsa", "chips"], defaultGrams: 130, kcal: 312, p: 3.4, c: 41.4, f: 14.7, fiber: 3.8, sugar: 0.3, sodium: 260, potassium: 579, magnesium: 35, iron: 0.8, calcium: 18, qDelta: -8),
        SpanishFoodReference("Boniato / batata asada", aliases: ["boniato", "batata", "camote", "boniato asado"], defaultGrams: 180, kcal: 90, p: 2.0, c: 20.7, f: 0.1, fiber: 3.3, sugar: 6.5, sodium: 36, potassium: 475, magnesium: 27, iron: 0.7, calcium: 38, qDelta: 7),

        // --- LEGUMBRES Y PROTEÍNA VEGETAL ---
        SpanishFoodReference("Lentejas cocidas", aliases: ["lentejas", "lenteja", "lentejas estofadas", "lentejas cocidas"], defaultGrams: 220, kcal: 116, p: 9.0, c: 20.1, f: 0.4, fiber: 7.9, sugar: 1.8, sodium: 180, potassium: 369, magnesium: 36, iron: 3.3, calcium: 19, qDelta: 8, tags: ["nut_legume"]),
        SpanishFoodReference("Garbanzos cocidos", aliases: ["garbanzos", "garbanzo", "garbanzos cocidos"], defaultGrams: 200, kcal: 164, p: 8.9, c: 27.4, f: 2.6, fiber: 7.6, sugar: 4.8, sodium: 190, potassium: 291, magnesium: 48, iron: 2.9, calcium: 49, qDelta: 8, tags: ["nut_legume"]),
        SpanishFoodReference("Alubias / judías cocidas", aliases: ["alubias", "alubia", "judias blancas", "judias negras", "frijoles", "habichuelas"], defaultGrams: 200, kcal: 132, p: 8.9, c: 23.7, f: 0.5, fiber: 6.4, sugar: 0.3, sodium: 180, potassium: 355, magnesium: 60, iron: 2.1, calcium: 35, qDelta: 8, tags: ["nut_legume"]),
        SpanishFoodReference("Hummus", aliases: ["hummus", "humus"], defaultGrams: 60, kcal: 235, p: 7.9, c: 14.3, f: 16.5, fiber: 6.0, sugar: 0.6, sodium: 379, potassium: 228, magnesium: 71, iron: 2.4, calcium: 38, qDelta: 7, tags: ["nut_legume", "healthy_fat"]),
        SpanishFoodReference("Edamame", aliases: ["edamame"], defaultGrams: 100, kcal: 121, p: 11.9, c: 8.9, f: 5.2, fiber: 5.2, sugar: 2.2, sodium: 6, potassium: 436, magnesium: 64, iron: 2.3, omega3: 0.36, calcium: 63, qDelta: 8, tags: ["nut_legume"]),
        SpanishFoodReference("Tofu firme", aliases: ["tofu", "tempeh"], defaultGrams: 140, kcal: 120, p: 13.0, c: 1.9, f: 6.5, fiber: 1.5, sodium: 12, potassium: 175, magnesium: 52, iron: 2.2, omega3: 0.35, calcium: 280, qDelta: 7, tags: ["nut_legume"]),

        // --- VERDURAS Y HORTALIZAS ---
        SpanishFoodReference("Ensalada mixta", aliases: ["ensalada", "ensalada mixta", "ensalada verde", "lechuga", "canonigos", "rucula", "brotes"], defaultGrams: 150, kcal: 22, p: 1.4, c: 3.3, f: 0.3, fiber: 1.8, sugar: 1.6, sodium: 24, potassium: 220, magnesium: 15, iron: 0.9, calcium: 42, qDelta: 8, tags: ["veg"]),
        SpanishFoodReference("Espinacas", aliases: ["espinacas", "espinaca", "acelgas"], defaultGrams: 100, kcal: 23, p: 2.9, c: 3.6, f: 0.4, fiber: 2.2, sugar: 0.4, sodium: 79, potassium: 558, magnesium: 79, iron: 2.7, calcium: 99, qDelta: 9, tags: ["veg"]),
        SpanishFoodReference("Brócoli / coliflor", aliases: ["brocoli", "coliflor", "coles de bruselas"], defaultGrams: 140, kcal: 34, p: 2.8, c: 6.6, f: 0.4, fiber: 2.6, sugar: 1.7, sodium: 33, potassium: 316, magnesium: 21, iron: 0.7, calcium: 47, qDelta: 9, tags: ["veg"]),
        SpanishFoodReference("Calabacín / berenjena", aliases: ["calabacin", "berenjena", "verduras salteadas", "verduras a la plancha", "verdura", "verduras"], defaultGrams: 150, kcal: 24, p: 1.2, c: 4.5, f: 0.3, fiber: 1.8, sugar: 2.5, sodium: 10, potassium: 260, magnesium: 18, iron: 0.4, calcium: 18, qDelta: 8, tags: ["veg"]),
        SpanishFoodReference("Tomate natural", aliases: ["tomate", "tomates", "tomate cherry", "tomate rallado", "tomate triturado"], defaultGrams: 120, kcal: 18, p: 0.9, c: 3.9, f: 0.2, fiber: 1.2, sugar: 2.6, sodium: 5, potassium: 237, magnesium: 11, iron: 0.3, calcium: 10, qDelta: 7, tags: ["veg"]),
        SpanishFoodReference("Pimiento / cebolla / zanahoria", aliases: ["pimiento", "pimientos", "cebolla", "zanahoria", "zanahorias", "pepino", "champinones", "setas", "esparragos", "judias verdes"], defaultGrams: 100, kcal: 32, p: 1.3, c: 6.5, f: 0.3, fiber: 2.3, sugar: 3.8, sodium: 20, potassium: 240, magnesium: 14, iron: 0.5, calcium: 25, qDelta: 8, tags: ["veg"]),
        SpanishFoodReference("Guisantes", aliases: ["guisantes"], defaultGrams: 100, kcal: 81, p: 5.4, c: 14.5, f: 0.4, fiber: 5.7, sugar: 5.7, sodium: 5, potassium: 244, magnesium: 33, iron: 1.5, calcium: 25, qDelta: 7, tags: ["veg", "nut_legume"]),
        SpanishFoodReference("Gazpacho andaluz", aliases: ["gazpacho"], defaultGrams: 250, kcal: 48, p: 0.9, c: 4.5, f: 2.9, fiber: 1.2, sugar: 2.8, sodium: 320, potassium: 210, magnesium: 12, iron: 0.4, calcium: 15, qDelta: 8, tags: ["veg", "healthy_fat"]),
        SpanishFoodReference("Salmorejo cordobés", aliases: ["salmorejo"], defaultGrams: 220, kcal: 128, p: 2.2, c: 9.8, f: 8.8, fiber: 1.4, sugar: 2.8, sodium: 340, potassium: 220, magnesium: 14, iron: 0.5, calcium: 18, qDelta: 6, tags: ["veg", "healthy_fat"]),
        SpanishFoodReference("Crema de verduras / calabaza", aliases: ["crema de verduras", "crema de calabaza", "crema de calabacin", "pure de verduras", "pisto"], defaultGrams: 250, kcal: 54, p: 1.5, c: 6.8, f: 2.2, fiber: 2.0, sugar: 3.1, sodium: 280, potassium: 270, magnesium: 16, iron: 0.5, calcium: 26, qDelta: 7, tags: ["veg"]),

        // --- FRUTAS ---
        SpanishFoodReference("Aguacate", aliases: ["aguacate", "aguacates"], defaultGrams: 90, kcal: 160, p: 2.0, c: 8.5, f: 14.7, fiber: 6.7, sugar: 0.7, sodium: 7, potassium: 485, magnesium: 29, iron: 0.6, omega3: 0.11, calcium: 12, qDelta: 8, tags: ["healthy_fat", "fruit"]),
        SpanishFoodReference("Plátano", aliases: ["platano", "platanos", "banana"], defaultGrams: 115, kcal: 89, p: 1.1, c: 22.8, f: 0.3, fiber: 2.6, sugar: 12.2, sodium: 1, potassium: 358, magnesium: 27, iron: 0.3, calcium: 5, qDelta: 6, tags: ["fruit"]),
        SpanishFoodReference("Manzana", aliases: ["manzana", "manzanas"], defaultGrams: 165, kcal: 52, p: 0.3, c: 13.8, f: 0.2, fiber: 2.4, sugar: 10.4, sodium: 1, potassium: 107, magnesium: 5, iron: 0.1, calcium: 6, qDelta: 7, tags: ["fruit"]),
        SpanishFoodReference("Naranja / mandarina", aliases: ["naranja", "naranjas", "mandarina", "mandarinas", "clementina"], defaultGrams: 160, kcal: 47, p: 0.9, c: 11.8, f: 0.1, fiber: 2.4, sugar: 9.4, sodium: 0, potassium: 181, magnesium: 10, iron: 0.1, calcium: 40, qDelta: 7, tags: ["fruit"]),
        SpanishFoodReference("Fresas / arándanos / frutos rojos", aliases: ["fresas", "fresa", "arandanos", "frambuesas", "moras", "frutos rojos"], defaultGrams: 120, kcal: 42, p: 0.8, c: 10.2, f: 0.3, fiber: 2.5, sugar: 6.8, sodium: 1, potassium: 130, magnesium: 11, iron: 0.4, calcium: 14, qDelta: 8, tags: ["fruit"]),
        SpanishFoodReference("Kiwi", aliases: ["kiwi", "kiwis"], defaultGrams: 95, kcal: 61, p: 1.1, c: 14.7, f: 0.5, fiber: 3.0, sugar: 9.0, sodium: 3, potassium: 312, magnesium: 17, iron: 0.3, calcium: 34, qDelta: 8, tags: ["fruit"]),
        SpanishFoodReference("Pera / melocotón / mango / piña", aliases: ["pera", "melocoton", "nectarina", "mango", "pina", "sandia", "melon", "uvas", "cerezas", "fruta"], defaultGrams: 160, kcal: 54, p: 0.6, c: 13.5, f: 0.2, fiber: 2.0, sugar: 10.2, sodium: 2, potassium: 160, magnesium: 10, iron: 0.2, calcium: 12, qDelta: 7, tags: ["fruit"]),
        SpanishFoodReference("Dátiles / pasas", aliases: ["datiles", "datil", "pasas", "ciruelas pasas"], defaultGrams: 35, kcal: 282, p: 2.5, c: 75.0, f: 0.4, fiber: 8.0, sugar: 63.0, sodium: 2, potassium: 656, magnesium: 43, iron: 1.0, calcium: 39, qDelta: 3, tags: ["fruit"]),

        // --- GRASAS, FRUTOS SECOS, SEMILLAS Y SALSAS (CALORÍAS OCULTAS) ---
        SpanishFoodReference("Aceite de oliva virgen extra", aliases: ["aceite de oliva", "aove", "aceite", "aceite de girasol", "aceite de coco"], defaultGrams: 10, kcal: 884, p: 0.0, c: 0.0, f: 100.0, sodium: 2, potassium: 1, magnesium: 0, iron: 0.6, omega3: 0.76, calcium: 1, qDelta: 4, tags: ["healthy_fat"]),
        SpanishFoodReference("Mantequilla", aliases: ["mantequilla", "margarina"], defaultGrams: 12, kcal: 717, p: 0.9, c: 0.1, f: 81.1, sodium: 11, potassium: 24, magnesium: 2, vitD: 0.5, calcium: 24, qDelta: -2),
        SpanishFoodReference("Nueces", aliases: ["nueces", "nuez"], defaultGrams: 30, kcal: 654, p: 15.2, c: 13.7, f: 65.2, fiber: 6.7, sugar: 2.6, sodium: 2, potassium: 441, magnesium: 158, iron: 2.9, omega3: 9.08, calcium: 98, qDelta: 8, tags: ["healthy_fat", "nut_legume", "omega3"]),
        SpanishFoodReference("Almendras / anacardos / pistachos", aliases: ["almendras", "almendra", "pistachos", "anacardos", "avellanas", "frutos secos"], defaultGrams: 30, kcal: 585, p: 20.5, c: 20.0, f: 49.5, fiber: 10.5, sugar: 4.5, sodium: 4, potassium: 710, magnesium: 255, iron: 3.7, calcium: 230, qDelta: 8, tags: ["healthy_fat", "nut_legume"]),
        SpanishFoodReference("Cacahuetes / crema de cacahuete", aliases: ["crema de cacahuete", "mantequilla de cacahuete", "cacahuetes", "crema de almendra"], defaultGrams: 20, kcal: 598, p: 25.0, c: 16.0, f: 50.0, fiber: 8.0, sugar: 5.0, sodium: 18, potassium: 660, magnesium: 170, iron: 2.1, calcium: 55, qDelta: 6, tags: ["healthy_fat", "nut_legume"]),
        SpanishFoodReference("Semillas de chía / lino", aliases: ["chia", "semillas de chia", "lino", "semillas de lino"], defaultGrams: 15, kcal: 486, p: 16.5, c: 42.1, f: 30.7, fiber: 34.4, sodium: 16, potassium: 407, magnesium: 335, iron: 7.7, omega3: 17.8, calcium: 631, qDelta: 9, tags: ["healthy_fat", "omega3"]),
        SpanishFoodReference("Aceitunas", aliases: ["aceitunas", "olivas"], defaultGrams: 35, kcal: 145, p: 1.0, c: 3.8, f: 15.3, fiber: 3.3, sodium: 1556, potassium: 42, magnesium: 11, iron: 0.5, calcium: 52, qDelta: 3, tags: ["healthy_fat"]),
        SpanishFoodReference("Mayonesa / alioli", aliases: ["mayonesa", "mahonesa", "alioli", "salsa cesar"], defaultGrams: 20, kcal: 680, p: 1.0, c: 1.5, f: 75.0, sugar: 1.2, sodium: 580, potassium: 20, magnesium: 2, calcium: 12, qDelta: -6),
        SpanishFoodReference("Salsa de tomate frito", aliases: ["tomate frito", "salsa de tomate", "salsa napolitana"], defaultGrams: 60, kcal: 78, p: 1.5, c: 9.2, f: 3.8, fiber: 1.5, sugar: 6.8, sodium: 380, potassium: 310, magnesium: 15, iron: 0.6, calcium: 20, qDelta: 1),
        SpanishFoodReference("Salsa pesto", aliases: ["pesto", "salsa pesto"], defaultGrams: 30, kcal: 440, p: 5.5, c: 6.5, f: 44.0, fiber: 1.8, sodium: 850, potassium: 180, magnesium: 35, calcium: 180, qDelta: 1, tags: ["healthy_fat"]),
        SpanishFoodReference("Salsa boloñesa", aliases: ["bolonesa", "salsa bolonesa"], defaultGrams: 120, kcal: 138, p: 9.5, c: 6.2, f: 8.2, fiber: 1.4, sugar: 3.8, sodium: 420, potassium: 290, magnesium: 18, iron: 1.4, calcium: 28, qDelta: 2, tags: ["red_meat"]),
        SpanishFoodReference("Salsa carbonara", aliases: ["carbonara", "salsa carbonara"], defaultGrams: 100, kcal: 245, p: 7.5, c: 4.5, f: 22.0, sodium: 560, potassium: 120, magnesium: 12, calcium: 130, qDelta: -5, tags: ["processed_meat"]),
        SpanishFoodReference("Guacamole", aliases: ["guacamole"], defaultGrams: 50, kcal: 150, p: 1.9, c: 8.2, f: 13.5, fiber: 5.6, sugar: 1.2, sodium: 280, potassium: 420, magnesium: 25, calcium: 15, qDelta: 7, tags: ["healthy_fat"]),
        SpanishFoodReference("Kétchup / salsa barbacoa", aliases: ["ketchup", "catsup", "salsa barbacoa", "bbq"], defaultGrams: 20, kcal: 118, p: 1.2, c: 27.5, f: 0.2, fiber: 0.5, sugar: 23.0, sodium: 920, potassium: 280, calcium: 16, qDelta: -5),
        SpanishFoodReference("Salsa de soja", aliases: ["salsa de soja", "soja salsa"], defaultGrams: 15, kcal: 53, p: 8.1, c: 4.9, f: 0.1, sugar: 0.4, sodium: 5490, potassium: 212, magnesium: 40, iron: 1.5, calcium: 20, qDelta: -2),
        SpanishFoodReference("Miel / mermelada", aliases: ["miel", "mermelada", "sirope"], defaultGrams: 15, kcal: 304, p: 0.3, c: 82.0, f: 0.0, sugar: 80.0, sodium: 4, potassium: 52, magnesium: 2, iron: 0.4, calcium: 6, qDelta: -5),

        // --- PLATOS ESPAÑOLES Y COMIDA RÁPIDA ---
        SpanishFoodReference("Paella (valenciana / marisco / mixta)", aliases: ["paella", "paella valenciana", "paella de marisco", "arroz a banda", "arroz negro", "fideua"], defaultGrams: 320, kcal: 162, p: 9.2, c: 20.5, f: 4.6, fiber: 1.3, sodium: 430, potassium: 195, magnesium: 24, iron: 1.3, omega3: 0.2, calcium: 32, qDelta: 3),
        SpanishFoodReference("Croquetas caseras", aliases: ["croquetas", "croqueta"], defaultGrams: 120, kcal: 235, p: 8.5, c: 22.0, f: 12.5, fiber: 1.0, sodium: 490, potassium: 140, magnesium: 14, calcium: 95, qDelta: -5),
        SpanishFoodReference("Ensaladilla rusa", aliases: ["ensaladilla rusa", "ensaladilla"], defaultGrams: 180, kcal: 195, p: 4.8, c: 12.5, f: 14.0, fiber: 1.8, sodium: 390, potassium: 260, magnesium: 18, calcium: 24, qDelta: -3),
        SpanishFoodReference("Fabada / cocido madrileño", aliases: ["fabada", "cocido", "cocido madrileno", "lentejas con chorizo", "potaje"], defaultGrams: 340, kcal: 158, p: 9.8, c: 15.0, f: 6.4, fiber: 4.8, sodium: 520, potassium: 310, magnesium: 38, iron: 2.4, calcium: 42, qDelta: 1, tags: ["nut_legume", "processed_meat"]),
        SpanishFoodReference("Sándwich mixto", aliases: ["sandwich mixto", "bikini", "mixto"], defaultGrams: 130, kcal: 265, p: 13.5, c: 26.0, f: 11.8, fiber: 1.8, sugar: 3.2, sodium: 680, potassium: 150, magnesium: 18, calcium: 195, qDelta: -2, tags: ["processed_meat"]),
        SpanishFoodReference("Pizza", aliases: ["pizza", "porcion de pizza", "pizza margarita", "pizza pepperoni", "pizza cuatro quesos"], defaultGrams: 260, kcal: 266, p: 11.4, c: 31.0, f: 10.6, fiber: 2.2, sugar: 3.5, sodium: 590, potassium: 172, magnesium: 24, iron: 1.8, calcium: 188, qDelta: -10),
        SpanishFoodReference("Hamburguesa completa", aliases: ["hamburguesa", "burger", "cheeseburger"], defaultGrams: 220, kcal: 262, p: 15.0, c: 22.0, f: 12.8, fiber: 1.6, sugar: 4.2, sodium: 510, potassium: 225, magnesium: 22, iron: 2.3, calcium: 95, qDelta: -9, tags: ["red_meat"]),
        SpanishFoodReference("Sushi / maki / nigiri", aliases: ["sushi", "maki", "nigiri", "uramaki", "rollitos de sushi"], defaultGrams: 220, kcal: 145, p: 6.5, c: 24.5, f: 2.2, fiber: 1.0, sugar: 3.8, sodium: 420, potassium: 130, magnesium: 20, omega3: 0.45, calcium: 18, qDelta: 4, tags: ["omega3"]),
        SpanishFoodReference("Poke bowl", aliases: ["poke", "poke bowl"], defaultGrams: 380, kcal: 142, p: 9.8, c: 16.5, f: 4.2, fiber: 2.2, sugar: 2.5, sodium: 380, potassium: 240, magnesium: 28, omega3: 0.55, calcium: 32, qDelta: 7, tags: ["omega3", "veg", "healthy_fat"]),
        SpanishFoodReference("Kebab / dürüm", aliases: ["kebab", "durum", "doner"], defaultGrams: 340, kcal: 215, p: 11.5, c: 21.0, f: 9.5, fiber: 2.0, sodium: 560, potassium: 210, magnesium: 20, calcium: 55, qDelta: -7),

        // --- DESAYUNOS, DULCES Y BEBIDAS ---
        SpanishFoodReference("Galletas (María / avena / chocolate)", aliases: ["galletas", "galleta", "galletas maria", "galletas digestive", "galletas de avena", "cookies", "oreo"], defaultGrams: 40, kcal: 465, p: 6.5, c: 67.0, f: 18.5, fiber: 3.5, sugar: 24.0, sodium: 340, potassium: 140, magnesium: 28, iron: 1.8, calcium: 45, qDelta: -10),
        SpanishFoodReference("Croissant / bollería", aliases: ["croissant", "cruasan", "magdalena", "napolitana", "donut", "bolleria", "palmera", "bizcocho", "churros", "tarta"], defaultGrams: 65, kcal: 412, p: 7.5, c: 48.0, f: 21.0, fiber: 2.0, sugar: 19.0, sodium: 380, potassium: 120, magnesium: 18, iron: 1.5, calcium: 45, qDelta: -14),
        SpanishFoodReference("Chocolate negro 70-85%", aliases: ["chocolate negro", "chocolate 85%", "chocolate 70%", "onza de chocolate"], defaultGrams: 20, kcal: 590, p: 8.5, c: 32.0, f: 45.0, fiber: 11.0, sugar: 20.0, sodium: 20, potassium: 715, magnesium: 228, iron: 11.9, calcium: 73, caffeine: 80, qDelta: 2),
        SpanishFoodReference("Chocolate con leche / ColaCao", aliases: ["chocolate con leche", "chocolate", "colacao", "nesquik", "nocilla", "nutella", "cacao soluble"], defaultGrams: 20, kcal: 455, p: 6.5, c: 66.0, f: 18.0, fiber: 4.0, sugar: 55.0, sodium: 65, potassium: 360, magnesium: 65, iron: 2.5, calcium: 110, caffeine: 25, qDelta: -10),
        SpanishFoodReference("Granola / muesli / cereales", aliases: ["granola", "muesli", "cereales", "corn flakes"], defaultGrams: 50, kcal: 410, p: 9.5, c: 66.0, f: 11.5, fiber: 7.0, sugar: 16.0, sodium: 180, potassium: 290, magnesium: 85, iron: 3.5, calcium: 55, qDelta: 1, tags: ["whole_grain"]),
        SpanishFoodReference("Barrita proteica", aliases: ["barrita proteica", "barrita de proteina", "protein bar"], defaultGrams: 55, kcal: 365, p: 33.0, c: 34.0, f: 11.5, fiber: 8.0, sugar: 4.5, sodium: 280, potassium: 250, magnesium: 45, calcium: 180, qDelta: 3),
        SpanishFoodReference("Helado", aliases: ["helado", "polo"], defaultGrams: 100, kcal: 215, p: 3.5, c: 25.0, f: 11.5, sugar: 21.0, sodium: 70, potassium: 170, calcium: 120, qDelta: -10),
        SpanishFoodReference("Café solo / espresso", aliases: ["cafe", "cafe solo", "espresso", "cafe americano", "cafecito"], defaultGrams: 60, kcal: 3, p: 0.2, c: 0.4, f: 0.0, sodium: 2, potassium: 90, magnesium: 8, calcium: 4, caffeine: 135, qDelta: 1),
        SpanishFoodReference("Café con leche / cortado", aliases: ["cafe con leche", "cortado", "capuchino", "latte", "flat white"], defaultGrams: 180, kcal: 36, p: 2.0, c: 3.1, f: 1.7, sugar: 3.0, sodium: 28, potassium: 120, magnesium: 10, calcium: 78, caffeine: 45, qDelta: 2),
        SpanishFoodReference("Té verde / infusión", aliases: ["te verde", "te negro", "te rojo", "infusion"], defaultGrams: 220, kcal: 1, p: 0.0, c: 0.2, f: 0.0, sodium: 1, potassium: 15, magnesium: 1, calcium: 1, caffeine: 16, qDelta: 3),
        SpanishFoodReference("Té matcha", aliases: ["matcha", "te matcha", "matcha latte"], defaultGrams: 200, kcal: 15, p: 0.8, c: 2.2, f: 0.2, sodium: 10, potassium: 40, magnesium: 8, calcium: 20, caffeine: 35, qDelta: 4),
        SpanishFoodReference("Zumo de naranja natural", aliases: ["zumo de naranja", "zumo", "jugo de naranja"], defaultGrams: 220, kcal: 45, p: 0.7, c: 10.4, f: 0.2, fiber: 0.2, sugar: 8.4, sodium: 1, potassium: 200, magnesium: 11, calcium: 11, qDelta: 0, tags: ["fruit"]),
        SpanishFoodReference("Refresco azucarado / cola", aliases: ["coca cola", "refresco", "fanta", "aquarius", "nestea", "bebida energetica", "red bull", "monster"], defaultGrams: 330, kcal: 42, p: 0.0, c: 10.6, f: 0.0, sugar: 10.6, sodium: 10, potassium: 2, calcium: 2, caffeine: 10, qDelta: -15),
        SpanishFoodReference("Refresco Zero / sin azúcar", aliases: ["coca cola zero", "cola zero", "coca cola light", "refresco zero", "monster zero"], defaultGrams: 330, kcal: 1, p: 0.0, c: 0.1, f: 0.0, sugar: 0.0, sodium: 12, potassium: 2, calcium: 2, caffeine: 10, qDelta: -2),
        SpanishFoodReference("Cerveza", aliases: ["cerveza", "cana", "tercio", "birra", "clara"], defaultGrams: 330, kcal: 43, p: 0.5, c: 3.6, f: 0.0, sugar: 0.2, sodium: 4, potassium: 27, magnesium: 6, calcium: 4, alcoholDrinks: 0.30, qDelta: -16),
        SpanishFoodReference("Cerveza 0,0 sin alcohol", aliases: ["cerveza 0", "cerveza 0.0", "cerveza sin alcohol"], defaultGrams: 330, kcal: 21, p: 0.3, c: 4.5, f: 0.0, sugar: 1.5, sodium: 4, potassium: 25, magnesium: 5, calcium: 4, qDelta: -2),
        SpanishFoodReference("Vino tinto / blanco", aliases: ["vino", "vino tinto", "vino blanco", "copa de vino"], defaultGrams: 150, kcal: 83, p: 0.1, c: 2.6, f: 0.0, sugar: 0.7, sodium: 4, potassium: 127, magnesium: 12, iron: 0.5, calcium: 8, alcoholDrinks: 0.67, qDelta: -15),
        SpanishFoodReference("Copa / combinado", aliases: ["copa", "gin tonic", "cubata", "ron cola", "whisky", "vermut"], defaultGrams: 200, kcal: 105, p: 0.0, c: 6.5, f: 0.0, sugar: 6.0, sodium: 5, potassium: 5, calcium: 2, alcoholDrinks: 0.75, qDelta: -20)
    ]
}
