import Foundation
import SwiftUI
import AppleWatchReader

enum JournalCheckState: String, Codable {
    case unset, yes, no
}

enum JournalImpactTarget: String, CaseIterable, Identifiable {
    case recovery = "Recuperación"
    case sleep = "Sueño"
    case hrv = "VFC"
    case stress = "Estrés"

    var id: String { rawValue }

    var unitSuffix: String {
        switch self {
        case .recovery, .sleep: return "%"
        case .hrv: return " ms"
        case .stress: return " pts"
        }
    }

    var higherIsBetter: Bool {
        self != .stress
    }
}

enum JournalTrendWindow: Int, CaseIterable, Identifiable {
    case days30 = 30
    case days90 = 90
    case months6 = 180
    case all = 3650

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .days30: return "30 días"
        case .days90: return "90 días"
        case .months6: return "6 meses"
        case .all: return "Todo"
        }
    }
}

enum JournalReliabilityTier: String, Codable {
    case high, low, locked
}

struct JournalHabitImpactItem: Identifiable, Equatable {
    let id: String
    let emoji: String
    let title: String
    let impactPct: Int
    let yesCount: Int
    let noCount: Int
    let loggedDaysCount: Int
    let daysSpanCount: Int
    let reliability: JournalReliabilityTier
    let isAutomatic: Bool
    var unitSuffix: String = "%"
    var higherIsBetter: Bool = true
    var pValue: Double? = nil
    var isStatisticallySignificant: Bool = false
    var statisticalBadge: String? = nil
    var fdrQValue: Double? = nil
    var isConfounderAdjusted: Bool = false
    var marginOfError: Int? = nil
    var rawImpactDelta: Double? = nil
    var shrinkageWeight: Double? = nil
    var anchorDateIso: String? = nil
    var causalAlignmentLabel: String? = nil

    var daysRemainingFor30d: Int {
        max(30 - max(loggedDaysCount, daysSpanCount), 0)
    }

    var isBeneficialImpact: Bool {
        higherIsBetter ? impactPct >= 0 : impactPct <= 0
    }

    var formattedImpactText: String {
        let sign = impactPct > 0 ? "+" : ""
        return "\(sign)\(impactPct)\(unitSuffix)"
    }
}

enum NutritionTrendTab: String, CaseIterable, Identifiable {
    case score = "Puntuación de nutrición"
    case macroBalance = "Equilibrio macro"
    case netEnergy = "Energía neta"

    var id: String { rawValue }
}

enum FoodQualityFactorKind: String, CaseIterable, Codable, Identifiable {
    case wholeGrains
    case excessSugar
    case excessSodium
    case vegetables
    case healthyFats
    case fruit
    case nutsLegumes
    case omega3
    case redMeat
    case processedMeat
    case alcohol

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .wholeGrains: return "🌾"
        case .excessSugar: return "🍰"
        case .excessSodium: return "🧂"
        case .vegetables: return "🥬"
        case .healthyFats: return "🥑"
        case .fruit: return "🍓"
        case .nutsLegumes: return "🥜"
        case .omega3: return "🐟"
        case .redMeat: return "🥩"
        case .processedMeat: return "🌭"
        case .alcohol: return "🍷"
        }
    }

    var title: String {
        switch self {
        case .wholeGrains: return "Cereales integrales"
        case .excessSugar: return "Exceso de azúcar"
        case .excessSodium: return "Exceso de sodio"
        case .vegetables: return "Verdura"
        case .healthyFats: return "Grasas saludables"
        case .fruit: return "Fruta"
        case .nutsLegumes: return "Frutos secos/legumbres"
        case .omega3: return "Omega-3"
        case .redMeat: return "Carne roja"
        case .processedMeat: return "Carne procesada"
        case .alcohol: return "Alcohol"
        }
    }

    var isPositive: Bool {
        switch self {
        case .wholeGrains, .vegetables, .healthyFats, .fruit, .nutsLegumes, .omega3:
            return true
        case .excessSugar, .excessSodium, .redMeat, .processedMeat, .alcohol:
            return false
        }
    }

    /// Relative safe-threshold marker position along track (0...1) for negative factors matching Bevel UI.
    var safeThresholdFraction: Double? {
        switch self {
        case .excessSugar: return 0.50
        case .excessSodium: return 0.58
        case .redMeat, .processedMeat, .alcohol: return 0.35
        default: return nil
        }
    }

    var maxTrackMagnitude: Double {
        isPositive ? 12.0 : 14.0
    }

    var explanation: String {
        switch self {
        case .wholeGrains: return "Avena, pan 100% integral, quinoa o arroz integral aportan fibra prebiótica y estabilizan la glucosa."
        case .excessSugar: return "Los azúcares añadidos por encima del umbral seguro disparan picos glucémicos y reducen la puntuación nutricional."
        case .excessSodium: return "Un exceso de sodio por encima del umbral seguro eleva la retención hídrica y la carga cardiovascular."
        case .vegetables: return "Verduras y hortalizas aportan micronutrientes, potasio, antioxidantes y saciedad."
        case .healthyFats: return "Aguacate, aceite de oliva virgen extra, nueces y semillas protegen el perfil lipídico y hormonal."
        case .fruit: return "Fruta entera fresca aporta polifenoles, vitamina C y fibra soluble."
        case .nutsLegumes: return "Legumbres y frutos secos suman proteína vegetal, magnesio y fibra fermentable."
        case .omega3: return "Pescado azul (salmón, sardinas, atún), chía o nueces reducen la inflamación y favorecen la VFC."
        case .redMeat: return "Un consumo elevado de carne roja en el día penaliza ligeramente la calidad nutricional global."
        case .processedMeat: return "Embutidos y carnes ultraprocesadas suman sodio, nitritos y grasas saturadas."
        case .alcohol: return "El alcohol deteriora directamente la arquitectura de sueño REM, la VFC nocturna y la recuperación."
        }
    }
}

struct NutritionQualityFactors: Codable, Equatable, Hashable {
    var wholeGrains: Double = 0
    var excessSugar: Double = 0
    var excessSodium: Double = 0
    var vegetables: Double = 0
    var healthyFats: Double = 0
    var fruit: Double = 0
    var nutsLegumes: Double = 0
    var omega3: Double = 0
    var redMeat: Double = 0
    var processedMeat: Double = 0
    var alcohol: Double = 0

    enum CodingKeys: String, CodingKey {
        case wholeGrains, excessSugar, excessSodium, vegetables, healthyFats
        case fruit, nutsLegumes, omega3, redMeat, processedMeat, alcohol
    }

    init(
        wholeGrains: Double = 0,
        excessSugar: Double = 0,
        excessSodium: Double = 0,
        vegetables: Double = 0,
        healthyFats: Double = 0,
        fruit: Double = 0,
        nutsLegumes: Double = 0,
        omega3: Double = 0,
        redMeat: Double = 0,
        processedMeat: Double = 0,
        alcohol: Double = 0
    ) {
        self.wholeGrains = wholeGrains
        self.excessSugar = excessSugar
        self.excessSodium = excessSodium
        self.vegetables = vegetables
        self.healthyFats = healthyFats
        self.fruit = fruit
        self.nutsLegumes = nutsLegumes
        self.omega3 = omega3
        self.redMeat = redMeat
        self.processedMeat = processedMeat
        self.alcohol = alcohol
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wholeGrains = try c.decodeIfPresent(Double.self, forKey: .wholeGrains) ?? 0
        excessSugar = try c.decodeIfPresent(Double.self, forKey: .excessSugar) ?? 0
        excessSodium = try c.decodeIfPresent(Double.self, forKey: .excessSodium) ?? 0
        vegetables = try c.decodeIfPresent(Double.self, forKey: .vegetables) ?? 0
        healthyFats = try c.decodeIfPresent(Double.self, forKey: .healthyFats) ?? 0
        fruit = try c.decodeIfPresent(Double.self, forKey: .fruit) ?? 0
        nutsLegumes = try c.decodeIfPresent(Double.self, forKey: .nutsLegumes) ?? 0
        omega3 = try c.decodeIfPresent(Double.self, forKey: .omega3) ?? 0
        redMeat = try c.decodeIfPresent(Double.self, forKey: .redMeat) ?? 0
        processedMeat = try c.decodeIfPresent(Double.self, forKey: .processedMeat) ?? 0
        alcohol = try c.decodeIfPresent(Double.self, forKey: .alcohol) ?? 0
    }

    func value(for kind: FoodQualityFactorKind) -> Double {
        switch kind {
        case .wholeGrains: return wholeGrains
        case .excessSugar: return excessSugar
        case .excessSodium: return excessSodium
        case .vegetables: return vegetables
        case .healthyFats: return healthyFats
        case .fruit: return fruit
        case .nutsLegumes: return nutsLegumes
        case .omega3: return omega3
        case .redMeat: return redMeat
        case .processedMeat: return processedMeat
        case .alcohol: return alcohol
        }
    }

    var hasAnyNonZero: Bool {
        FoodQualityFactorKind.allCases.contains { abs(value(for: $0)) > 0.05 }
    }

    static func + (lhs: NutritionQualityFactors, rhs: NutritionQualityFactors) -> NutritionQualityFactors {
        NutritionQualityFactors(
            wholeGrains: lhs.wholeGrains + rhs.wholeGrains,
            excessSugar: lhs.excessSugar + rhs.excessSugar,
            excessSodium: lhs.excessSodium + rhs.excessSodium,
            vegetables: lhs.vegetables + rhs.vegetables,
            healthyFats: lhs.healthyFats + rhs.healthyFats,
            fruit: lhs.fruit + rhs.fruit,
            nutsLegumes: lhs.nutsLegumes + rhs.nutsLegumes,
            omega3: lhs.omega3 + rhs.omega3,
            redMeat: lhs.redMeat + rhs.redMeat,
            processedMeat: lhs.processedMeat + rhs.processedMeat,
            alcohol: lhs.alcohol + rhs.alcohol
        )
    }
}

struct NutritionMealItem: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var timeLabel: String
    var kcal: Int
    var proteinG: Int
    var carbsG: Int
    var fatG: Int
    var qualityScore: Int
    var caffeineMg: Double? = nil
    var alcoholDrinks: Double? = nil
    var calciumMg: Double? = nil
    var fiberG: Double? = nil
    var sugarG: Double? = nil
    var sodiumMg: Double? = nil
    var potassiumMg: Double? = nil
    var magnesiumMg: Double? = nil
    var ironMg: Double? = nil
    var vitaminDMcg: Double? = nil
    var omega3G: Double? = nil
    var aiNotes: String? = nil
    var photoFilename: String? = nil
    var emoji: String? = nil
    var qualityFactors: NutritionQualityFactors? = nil
    var isFavorite: Bool = false
    var ingredients: [MealIngredientItem]? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, timeLabel, kcal, proteinG, carbsG, fatG, qualityScore
        case caffeineMg, alcoholDrinks, calciumMg
        case fiberG, sugarG, sodiumMg, potassiumMg, magnesiumMg, ironMg, vitaminDMcg, omega3G
        case aiNotes, photoFilename, emoji, qualityFactors, isFavorite, ingredients
    }

    init(
        id: String,
        title: String,
        timeLabel: String,
        kcal: Int,
        proteinG: Int,
        carbsG: Int,
        fatG: Int,
        qualityScore: Int,
        caffeineMg: Double? = nil,
        alcoholDrinks: Double? = nil,
        calciumMg: Double? = nil,
        fiberG: Double? = nil,
        sugarG: Double? = nil,
        sodiumMg: Double? = nil,
        potassiumMg: Double? = nil,
        magnesiumMg: Double? = nil,
        ironMg: Double? = nil,
        vitaminDMcg: Double? = nil,
        omega3G: Double? = nil,
        aiNotes: String? = nil,
        photoFilename: String? = nil,
        emoji: String? = nil,
        qualityFactors: NutritionQualityFactors? = nil,
        isFavorite: Bool = false,
        ingredients: [MealIngredientItem]? = nil
    ) {
        self.id = id
        self.title = title
        self.timeLabel = timeLabel
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.qualityScore = qualityScore
        self.caffeineMg = caffeineMg
        self.alcoholDrinks = alcoholDrinks
        self.calciumMg = calciumMg
        self.fiberG = fiberG
        self.sugarG = sugarG
        self.sodiumMg = sodiumMg
        self.potassiumMg = potassiumMg
        self.magnesiumMg = magnesiumMg
        self.ironMg = ironMg
        self.vitaminDMcg = vitaminDMcg
        self.omega3G = omega3G
        self.aiNotes = aiNotes
        self.photoFilename = photoFilename
        self.emoji = emoji
        self.qualityFactors = qualityFactors
        self.isFavorite = isFavorite
        self.ingredients = ingredients
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        timeLabel = try c.decode(String.self, forKey: .timeLabel)
        kcal = try c.decodeIfPresent(Int.self, forKey: .kcal) ?? 0
        proteinG = try c.decodeIfPresent(Int.self, forKey: .proteinG) ?? 0
        carbsG = try c.decodeIfPresent(Int.self, forKey: .carbsG) ?? 0
        fatG = try c.decodeIfPresent(Int.self, forKey: .fatG) ?? 0
        qualityScore = try c.decodeIfPresent(Int.self, forKey: .qualityScore) ?? 80
        caffeineMg = try c.decodeIfPresent(Double.self, forKey: .caffeineMg)
        alcoholDrinks = try c.decodeIfPresent(Double.self, forKey: .alcoholDrinks)
        calciumMg = try c.decodeIfPresent(Double.self, forKey: .calciumMg)
        fiberG = try c.decodeIfPresent(Double.self, forKey: .fiberG)
        sugarG = try c.decodeIfPresent(Double.self, forKey: .sugarG)
        sodiumMg = try c.decodeIfPresent(Double.self, forKey: .sodiumMg)
        potassiumMg = try c.decodeIfPresent(Double.self, forKey: .potassiumMg)
        magnesiumMg = try c.decodeIfPresent(Double.self, forKey: .magnesiumMg)
        ironMg = try c.decodeIfPresent(Double.self, forKey: .ironMg)
        vitaminDMcg = try c.decodeIfPresent(Double.self, forKey: .vitaminDMcg)
        omega3G = try c.decodeIfPresent(Double.self, forKey: .omega3G)
        aiNotes = try c.decodeIfPresent(String.self, forKey: .aiNotes)
        photoFilename = try c.decodeIfPresent(String.self, forKey: .photoFilename)
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji)
        qualityFactors = try c.decodeIfPresent(NutritionQualityFactors.self, forKey: .qualityFactors)
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        ingredients = try c.decodeIfPresent([MealIngredientItem].self, forKey: .ingredients)
    }

    var isZeroCalorieCaffeineOnlyDrink: Bool {
        kcal <= 5 && proteinG == 0 && carbsG == 0 && fatG == 0 && (caffeineMg ?? 0) > 0
    }

    var effectiveFiberG: Double {
        guard !isZeroCalorieCaffeineOnlyDrink else { return 0 }
        return fiberG ?? 0
    }

    var effectiveSugarG: Double {
        guard !isZeroCalorieCaffeineOnlyDrink else { return 0 }
        return sugarG ?? 0
    }

    var effectiveSodiumMg: Double {
        guard !isZeroCalorieCaffeineOnlyDrink else { return 0 }
        return sodiumMg ?? 0
    }

    var effectivePotassiumMg: Double {
        guard !isZeroCalorieCaffeineOnlyDrink else { return 0 }
        return potassiumMg ?? 0
    }

    var effectiveMagnesiumMg: Double {
        guard !isZeroCalorieCaffeineOnlyDrink else { return 0 }
        return magnesiumMg ?? 0
    }

    var effectiveIronMg: Double {
        guard !isZeroCalorieCaffeineOnlyDrink else { return 0 }
        return ironMg ?? 0
    }

    var effectiveVitaminDMcg: Double {
        guard !isZeroCalorieCaffeineOnlyDrink else { return 0 }
        return vitaminDMcg ?? 0
    }

    var effectiveOmega3G: Double {
        guard !isZeroCalorieCaffeineOnlyDrink else { return 0 }
        return omega3G ?? 0
    }
}

struct SavedFoodLibraryItem: Identifiable, Codable, Equatable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case favorite = "Favoritos"
        case recipe = "Recetas"
        case meal = "Comidas"
        var id: String { rawValue }
    }

    let id: String
    var kind: Kind
    var emoji: String
    var title: String
    var kcal: Int
    var proteinG: Int
    var carbsG: Int
    var fatG: Int
    var qualityScore: Int
    var caffeineMg: Double? = nil
    var alcoholDrinks: Double? = nil
    var calciumMg: Double? = nil
    var qualityFactors: NutritionQualityFactors? = nil
}

struct CustomNutritionGoals: Codable, Equatable, Hashable {
    var caloriesKcal: Int? = nil
    var fatG: Int? = nil
    var carbsG: Int? = nil
    var proteinG: Int? = nil
}

enum MealConfidenceLevel: String, Codable, Equatable, Hashable {
    case high
    case medium
    case low

    var label: String {
        switch self {
        case .high: return "Alta"
        case .medium: return "Media"
        case .low: return "Baja"
        }
    }

    var marginText: String {
        switch self {
        case .high: return "±8%"
        case .medium: return "±15%"
        case .low: return "±25%"
        }
    }
}

struct MealIngredientItem: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var name: String
    var grams: Double
    var preparation: String = ""
    var isHiddenCalorie: Bool = false
    var dbSource: String? = nil

    // Per-100g base nutrients so gram tweaks recalculate macros & micronutrients deterministically in 0ms
    var kcalPer100g: Double
    var proteinPer100g: Double
    var carbsPer100g: Double
    var fatPer100g: Double
    var fiberPer100g: Double = 0
    var sugarPer100g: Double = 0
    var sodiumMgPer100g: Double = 0
    var potassiumMgPer100g: Double = 0
    var magnesiumMgPer100g: Double = 0
    var ironMgPer100g: Double = 0
    var vitaminDMcgPer100g: Double = 0
    var omega3GPer100g: Double = 0
    var calciumMgPer100g: Double = 0
    var caffeineMgPer100g: Double = 0
    var alcoholDrinksPer100g: Double = 0

    var factor: Double { max(grams, 0) / 100.0 }
    var kcal: Int { Int((kcalPer100g * factor).rounded()) }
    var proteinG: Double { proteinPer100g * factor }
    var carbsG: Double { carbsPer100g * factor }
    var fatG: Double { fatPer100g * factor }
    var fiberG: Double { fiberPer100g * factor }
    var sugarG: Double { sugarPer100g * factor }
    var sodiumMg: Double { sodiumMgPer100g * factor }
    var potassiumMg: Double { potassiumMgPer100g * factor }
    var magnesiumMg: Double { magnesiumMgPer100g * factor }
    var ironMg: Double { ironMgPer100g * factor }
    var vitaminDMcg: Double { vitaminDMcgPer100g * factor }
    var omega3G: Double { omega3GPer100g * factor }
    var calciumMg: Double { calciumMgPer100g * factor }
    var caffeineMg: Double { caffeineMgPer100g * factor }
    var alcoholDrinks: Double { alcoholDrinksPer100g * factor }

    static func fromAbsoluteTotals(
        id: String = UUID().uuidString,
        name: String,
        grams: Double,
        preparation: String = "",
        isHiddenCalorie: Bool = false,
        dbSource: String? = nil,
        kcal: Double,
        proteinG: Double,
        carbsG: Double,
        fatG: Double,
        fiberG: Double = 0,
        sugarG: Double = 0,
        sodiumMg: Double = 0,
        potassiumMg: Double = 0,
        magnesiumMg: Double = 0,
        ironMg: Double = 0,
        vitaminDMcg: Double = 0,
        omega3G: Double = 0,
        calciumMg: Double = 0,
        caffeineMg: Double = 0,
        alcoholDrinks: Double = 0
    ) -> MealIngredientItem {
        let safeG = max(grams, 1.0)
        let inv = 100.0 / safeG
        return MealIngredientItem(
            id: id,
            name: name,
            grams: safeG,
            preparation: preparation,
            isHiddenCalorie: isHiddenCalorie,
            dbSource: dbSource,
            kcalPer100g: max(0, kcal) * inv,
            proteinPer100g: max(0, proteinG) * inv,
            carbsPer100g: max(0, carbsG) * inv,
            fatPer100g: max(0, fatG) * inv,
            fiberPer100g: max(0, fiberG) * inv,
            sugarPer100g: max(0, sugarG) * inv,
            sodiumMgPer100g: max(0, sodiumMg) * inv,
            potassiumMgPer100g: max(0, potassiumMg) * inv,
            magnesiumMgPer100g: max(0, magnesiumMg) * inv,
            ironMgPer100g: max(0, ironMg) * inv,
            vitaminDMcgPer100g: max(0, vitaminDMcg) * inv,
            omega3GPer100g: max(0, omega3G) * inv,
            calciumMgPer100g: max(0, calciumMg) * inv,
            caffeineMgPer100g: max(0, caffeineMg) * inv,
            alcoholDrinksPer100g: max(0, alcoholDrinks) * inv
        )
    }
}

struct MealClarificationOption: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var label: String
    var instruction: String
    var addIngredient: MealIngredientItem? = nil
    var portionMultiplier: Double? = nil
}

struct MealClarificationPrompt: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var question: String
    var options: [MealClarificationOption]
}

struct AnalyzedMealEstimate: Equatable {
    var title: String
    var emoji: String = "🍽️"
    var kcal: Int
    var proteinG: Int
    var carbsG: Int
    var fatG: Int
    var caffeineMg: Double
    var alcoholDrinks: Double
    var calciumMg: Double
    var fiberG: Double = 0
    var sugarG: Double = 0
    var sodiumMg: Double = 0
    var potassiumMg: Double = 0
    var magnesiumMg: Double = 0
    var ironMg: Double = 0
    var vitaminDMcg: Double = 0
    var omega3G: Double = 0
    var qualityScore: Int
    var qualityFactors: NutritionQualityFactors = NutritionQualityFactors()
    var aiSummary: String
    var usedLiveAI: Bool
    var modelUsed: String
    var ingredients: [MealIngredientItem] = []
    var confidence: MealConfidenceLevel = .medium
    var scaleReference: String? = nil
    var clarifications: [MealClarificationPrompt] = []
    var detectedMode: String = "plate"
    var atwaterAdjusted: Bool = false
    var groundedCount: Int = 0
    var depthSummary: String? = nil
    var consensusAgreementPct: Int? = nil
    var dishwareMatchedLabel: String? = nil
}

// MARK: - Quantified Journal & Caffeine / Meal Timing Models (Apartado 1.2)

struct JournalHabitDosageSpec: Equatable {
    let habitId: String
    let unit: String
    let step: Double
    let minVal: Double
    let maxVal: Double
    let defaultYesValue: Double
    let highThreshold: Double
    let presets: [Double]

    static func spec(for habitId: String) -> JournalHabitDosageSpec? {
        switch habitId {
        case "caffeine":
            return JournalHabitDosageSpec(habitId: "caffeine", unit: "mg", step: 40, minVal: 40, maxVal: 600, defaultYesValue: 120, highThreshold: 200, presets: [80, 160, 240, 320])
        case "alcohol":
            return JournalHabitDosageSpec(habitId: "alcohol", unit: "copas", step: 1, minVal: 1, maxVal: 10, defaultYesValue: 1, highThreshold: 2, presets: [1, 2, 3, 4])
        case "hydration":
            return JournalHabitDosageSpec(habitId: "hydration", unit: "L", step: 0.5, minVal: 0.5, maxVal: 6.0, defaultYesValue: 2.5, highThreshold: 2.5, presets: [1.5, 2.0, 2.5, 3.0])
        case "late_meal":
            return JournalHabitDosageSpec(habitId: "late_meal", unit: "h antes", step: 0.5, minVal: 0.5, maxVal: 5.0, defaultYesValue: 1.5, highThreshold: 2.5, presets: [1.0, 1.5, 2.0, 3.0])
        case "screens":
            return JournalHabitDosageSpec(habitId: "screens", unit: "min", step: 15, minVal: 15, maxVal: 180, defaultYesValue: 45, highThreshold: 60, presets: [15, 30, 60, 90])
        case "sauna", "cold_shower", "meditation", "stretching", "reading":
            return JournalHabitDosageSpec(habitId: habitId, unit: "min", step: 5, minVal: 5, maxVal: 90, defaultYesValue: 15, highThreshold: 20, presets: [10, 15, 20, 30])
        default:
            return nil
        }
    }

    func formatValue(_ v: Double) -> String {
        if step < 1.0 {
            return String(format: "%.1f %@", locale: AppFormatters.esLocale, v, unit)
        }
        return "\(Int(v.rounded())) \(unit)"
    }
}

struct CaffeineAndMealTimingSnapshot: Equatable {
    let totalCaffeineTodayMg: Double
    let lastCaffeineTimeLabel: String?
    let estimatedCaffeineAtBedtimeMg: Double
    let caffeineClearForSleep: Bool
    let firstMealTimeLabel: String?
    let lastMealTimeLabel: String?
    let eatingWindowHours: Double?
    let fastingHours: Double?
    let hoursFromLastMealToBedtime: Double?
    let statusSummary: String
}

// MARK: - Multi-Ingredient Recipes & Quantified Micronutrients (Apartado 1.5)

struct NutritionRecipeIngredient: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var name: String
    var grams: Int
    var kcal: Int
    var proteinG: Int
    var carbsG: Int
    var fatG: Int
    var fiberG: Double = 0
}

struct NutritionRecipeTemplate: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var title: String
    var emoji: String
    var servings: Int
    var ingredients: [NutritionRecipeIngredient]

    var safeServings: Int { max(servings, 1) }
    var kcalPerServing: Int { ingredients.reduce(0) { $0 + $1.kcal } / safeServings }
    var proteinPerServing: Int { ingredients.reduce(0) { $0 + $1.proteinG } / safeServings }
    var carbsPerServing: Int { ingredients.reduce(0) { $0 + $1.carbsG } / safeServings }
    var fatPerServing: Int { ingredients.reduce(0) { $0 + $1.fatG } / safeServings }
    var fiberPerServing: Double { ingredients.reduce(0.0) { $0 + $1.fiberG } / Double(safeServings) }
}

struct MicronutrientDailySnapshot: Identifiable, Equatable {
    let id: String
    let name: String
    let unit: String
    let currentValue: Double
    let targetValue: Double
    let isUpperLimit: Bool
    let icon: String
    let accentHex: UInt64

    var progressFraction: Double {
        guard targetValue > 0 else { return 0 }
        return min(max(currentValue / targetValue, 0.0), 1.35)
    }

    var statusText: String {
        if isUpperLimit {
            return currentValue <= targetValue ? "Dentro del límite" : "Exceso"
        }
        let pct = Int(((currentValue / max(targetValue, 1)) * 100).rounded())
        return "\(pct)% de la meta"
    }
}

// MARK: - Caffeine Pharmacokinetic Window & Beverage Sources (5.5h Half-Life, 20 mg Sleep Threshold)

enum CaffeineWindowPhase: String, Equatable {
    case postWakeDelay = "Espera inicial"
    case optimal = "Ventana óptima"
    case caution = "Precaución"
    case tooLate = "Demasiado tarde"
}

struct CaffeineBeverageSource: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let servingLabel: String
    let mg: Double
    let emoji: String

    var displayTitle: String { "\(name) (\(servingLabel))" }

    static let commonSources: [CaffeineBeverageSource] = [
        CaffeineBeverageSource(id: "green_tea", name: "Té verde", servingLabel: "240 ml", mg: 28, emoji: "🍵"),
        CaffeineBeverageSource(id: "cola", name: "Cola", servingLabel: "330 ml", mg: 34, emoji: "🥤"),
        CaffeineBeverageSource(id: "diet_cola", name: "Coca-Cola light", servingLabel: "355 ml", mg: 46, emoji: "🥤"),
        CaffeineBeverageSource(id: "black_tea", name: "Té negro", servingLabel: "240 ml", mg: 47, emoji: "🫖"),
        CaffeineBeverageSource(id: "mountain_dew", name: "Mountain Dew", servingLabel: "355 ml", mg: 55, emoji: "🥫"),
        CaffeineBeverageSource(id: "instant_coffee", name: "Café soluble", servingLabel: "240 ml", mg: 60, emoji: "☕"),
        CaffeineBeverageSource(id: "espresso", name: "Espresso", servingLabel: "30 ml", mg: 65, emoji: "☕"),
        CaffeineBeverageSource(id: "red_bull", name: "Red Bull", servingLabel: "250 ml", mg: 80, emoji: "⚡"),
        CaffeineBeverageSource(id: "filter_coffee", name: "Café de filtro", servingLabel: "240 ml", mg: 95, emoji: "☕"),
        CaffeineBeverageSource(id: "double_espresso", name: "Espresso doble", servingLabel: "60 ml", mg: 130, emoji: "☕"),
        CaffeineBeverageSource(id: "monster", name: "Monster Energy", servingLabel: "473 ml", mg: 160, emoji: "⚡"),
        CaffeineBeverageSource(id: "cold_brew", name: "Cold Brew", servingLabel: "350 ml", mg: 200, emoji: "🧊")
    ]
}

struct CaffeineLoggedIntake: Identifiable, Equatable {
    let id: String
    let title: String
    let mg: Double
    let timeLabel: String
    let minuteOfDay: Int
}

struct CaffeineDecayCurvePoint: Equatable {
    let minuteOffsetFromWake: Double
    let mg: Double
}

struct CaffeineWindowTimelineSnapshot: Equatable {
    let wakeMinute: Int
    let optimalStartMinute: Int
    let cutoffMinute: Int
    let cautionEndMinute: Int
    let bedtimeMinute: Int
    let nowMinute: Int
    let currentBodyMg: Double
    let totalTodayMg: Double
    let residualAtBedtimeMg: Double
    let phase: CaffeineWindowPhase
    let minutesRemainingInOptimal: Int
    let minutesUntilOptimalStarts: Int
    let sleepThresholdMg: Double
    let curvePoints: [CaffeineDecayCurvePoint]
    let intakes: [CaffeineLoggedIntake]

    var totalSpanMinutes: Double {
        Double(max(bedtimeMinute - wakeMinute, 360))
    }

    var nowProgressFraction: Double {
        let clamped = min(max(Double(nowMinute - wakeMinute) / totalSpanMinutes, 0.0), 1.0)
        return clamped
    }

    var delayFraction: Double {
        min(max(Double(optimalStartMinute - wakeMinute) / totalSpanMinutes, 0.04), 0.20)
    }

    var optimalEndFraction: Double {
        min(max(Double(cutoffMinute - wakeMinute) / totalSpanMinutes, delayFraction + 0.15), 0.65)
    }

    var cautionEndFraction: Double {
        min(max(Double(cautionEndMinute - wakeMinute) / totalSpanMinutes, optimalEndFraction + 0.08), 0.80)
    }

    static func formatMinuteOfDay(_ minute: Int) -> String {
        let norm = ((minute % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", norm / 60, norm % 60)
    }

    var wakeLabel: String { Self.formatMinuteOfDay(wakeMinute) }
    var optimalStartLabel: String { Self.formatMinuteOfDay(optimalStartMinute) }
    var cutoffLabel: String { Self.formatMinuteOfDay(cutoffMinute) }
    var bedtimeLabel: String { Self.formatMinuteOfDay(bedtimeMinute) }

    var axisTickLabels: [String] {
        let step = Int((totalSpanMinutes / 4.0).rounded())
        return (0...4).map { idx in
            Self.formatMinuteOfDay(wakeMinute + idx * step)
        }
    }
}
