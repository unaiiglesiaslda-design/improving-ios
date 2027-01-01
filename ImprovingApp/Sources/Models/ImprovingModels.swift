import Foundation
import SwiftUI
import AppleWatchReader

enum MainTab: String, CaseIterable, Codable, Identifiable {
    case hoy = "HOY"
    case diario = "DIARIO"
    case fitness = "FITNESS"
    case biologia = "BIOLOGIA"
    case amigos = "AMIGOS"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hoy: return "Inicio"
        case .diario: return "Diario"
        case .fitness: return "Fitness"
        case .biologia: return "Biología"
        case .amigos: return "Amigos"
        }
    }

    var systemIcon: String {
        switch self {
        case .hoy: return "house.fill"
        case .diario: return "book.fill"
        case .fitness: return "figure.run"
        case .biologia: return "heart.fill"
        case .amigos: return "person.2.fill"
        }
    }
}

enum BottomBarNavigationStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case morphingIsland = "morphing_island"
    case directTabs = "direct_tabs"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .morphingIsland: return "Isla expansible"
        case .directTabs: return "Barra directa"
        }
    }

    var subtitle: String {
        switch self {
        case .morphingIsland: return "Compacta en reposo; se ensancha en 1 solo nivel al cambiar de pestaña."
        case .directTabs: return "Todas las pestañas siempre a la vista en 1 sola fila con burbuja deslizante."
        }
    }

    var icon: String {
        switch self {
        case .morphingIsland: return "capsule.fill"
        case .directTabs: return "rectangle.split.3x1.fill"
        }
    }
}

enum OverlayRoute: String, Equatable, Hashable, Identifiable {
    case none
    case esfuerzo
    case recuperacion
    case suenoDetail
    case sleepSessionDetail
    case sleepNeedDetail
    case estres
    case estresMentalFisico
    case energia
    case nutricion
    case nutrientDetail
    case nutritionTrends
    case journalInsights
    case healthMetricDetail
    case trendMetricDetail
    case trainingLoad
    case cardioMetricDetail
    case workoutDetail
    case bodyCompositionDetail
    case bioLongevityMetricDetail
    case weeklyReview
    case allCategories
    case askBevel
    case dispositivos
    case settingsProfile
    case settingsPhysiology
    case settingsSensors
    case settingsWhoop
    case settingsHelio
    case settingsAppleHealth
    case settingsShortcuts
    case settingsAI
    case settingsNotifications
    case settingsIntegrations
    case settingsAppearance
    case settingsDataStorage

    var id: String { rawValue }
}

enum HomeSectionKind: String, CaseIterable, Codable, Identifiable, Hashable {
    case calendarAgenda = "Agenda del día"
    case circadianClock = "Reloj biológico"
    case heroRings = "Anillos principales"
    case stressEnergy = "Estrés y Energía"
    case mentalPhysicalStress = "Estrés Mental y Físico"
    case heartRate = "Frecuencia cardíaca"
    case healthMonitor = "Monitor de salud"
    case cardioLoad = "Carga cardíaca"
    case nutrition = "Nutrición"
    case weeklyReview = "Resumen semanal"
    case recentActivity = "Actividad reciente"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .calendarAgenda: return "calendar.badge.clock"
        case .circadianClock: return "clock.badge.checkmark.fill"
        case .heroRings: return "circle.circle.fill"
        case .stressEnergy: return "bolt.heart.fill"
        case .mentalPhysicalStress: return "brain.head.profile"
        case .heartRate: return "heart.fill"
        case .healthMonitor: return "waveform.path.ecg"
        case .cardioLoad: return "figure.run"
        case .nutrition: return "fork.knife"
        case .weeklyReview: return "calendar.badge.checkmark"
        case .recentActivity: return "flame.fill"
        }
    }

    var subtitle: String {
        switch self {
        case .calendarAgenda: return "Eventos de hoy, carga cognitiva y hueco libre para entrenar"
        case .circadianClock: return "DLMO de melatonina, pico de fuerza VBT y fase circadiana"
        case .heroRings: return "Esfuerzo, Recuperación, Sueño y Coaching IA"
        case .stressEnergy: return "Dial de estrés intradía y Batería Corporal"
        case .mentalPhysicalStress: return "Separa estrés mental en reposo de carga física por movimiento"
        case .heartRate: return "Gráfico diurno compacto de pulso, actual, mínimo y máximo"
        case .healthMonitor: return "FR, FCR, VFC, SpO₂, Temperatura y Sueño"
        case .cardioLoad: return "Carga cardiovascular EWMA de los últimos días"
        case .nutrition: return "Alimentos de hoy, puntuación y macros"
        case .weeklyReview: return AppDistributionChannel.isAppStoreBuild ? "Comparativa 7 días + conclusiones de Apple Intelligence" : "Comparativa 7 días + conclusiones de Gemini IA"
        case .recentActivity: return "Último entrenamiento registrado del día"
        }
    }
}

struct HomeLayoutPreferences: Codable, Equatable, Hashable {
    var sectionOrder: [HomeSectionKind] = HomeSectionKind.allCases
    var hiddenSections: [HomeSectionKind] = [.mentalPhysicalStress]
    var hiddenHealthMetrics: [HealthMetricKind] = []
    var isCompactMode: Bool = false

    enum CodingKeys: String, CodingKey {
        case sectionOrder, hiddenSections, hiddenHealthMetrics, isCompactMode
    }

    init(
        sectionOrder: [HomeSectionKind] = HomeSectionKind.allCases,
        hiddenSections: [HomeSectionKind] = [.mentalPhysicalStress],
        hiddenHealthMetrics: [HealthMetricKind] = [],
        isCompactMode: Bool = false
    ) {
        self.sectionOrder = sectionOrder
        self.hiddenSections = hiddenSections
        self.hiddenHealthMetrics = hiddenHealthMetrics
        self.isCompactMode = isCompactMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedOrder = try c.decodeIfPresent([HomeSectionKind].self, forKey: .sectionOrder) ?? HomeSectionKind.allCases
        var decodedHidden = try c.decodeIfPresent([HomeSectionKind].self, forKey: .hiddenSections) ?? []
        // Legacy snapshots saved before `.mentalPhysicalStress` existed keep the user's current Home layout
        // untouched until they explicitly enable the second stress card in "Editar Inicio".
        if !decodedOrder.contains(.mentalPhysicalStress) && !decodedHidden.contains(.mentalPhysicalStress) {
            decodedHidden.append(.mentalPhysicalStress)
        }
        sectionOrder = decodedOrder
        hiddenSections = decodedHidden
        hiddenHealthMetrics = try c.decodeIfPresent([HealthMetricKind].self, forKey: .hiddenHealthMetrics) ?? []
        isCompactMode = try c.decodeIfPresent(Bool.self, forKey: .isCompactMode) ?? false
    }

    var normalizedOrder: [HomeSectionKind] {
        var result = sectionOrder.filter { HomeSectionKind.allCases.contains($0) }
        for kind in HomeSectionKind.allCases where !result.contains(kind) {
            switch kind {
            case .calendarAgenda:
                if let idx = result.firstIndex(of: .circadianClock) ?? result.firstIndex(of: .heroRings) {
                    result.insert(kind, at: idx)
                } else {
                    result.insert(kind, at: 0)
                }
            case .circadianClock:
                if let idx = result.firstIndex(of: .heroRings) {
                    result.insert(kind, at: idx)
                } else {
                    result.insert(kind, at: 0)
                }
            case .mentalPhysicalStress:
                if let idx = result.firstIndex(of: .stressEnergy) {
                    result.insert(kind, at: idx + 1)
                } else {
                    result.append(kind)
                }
            case .heartRate:
                if let idx = result.firstIndex(of: .mentalPhysicalStress) ?? result.firstIndex(of: .stressEnergy) {
                    result.insert(kind, at: idx + 1)
                } else if let idx = result.firstIndex(of: .healthMonitor) {
                    result.insert(kind, at: idx)
                } else {
                    result.append(kind)
                }
            default:
                result.append(kind)
            }
        }
        return result
    }

    func isSectionVisible(_ kind: HomeSectionKind) -> Bool {
        !hiddenSections.contains(kind)
    }

    func isHealthMetricVisible(_ kind: HealthMetricKind) -> Bool {
        !hiddenHealthMetrics.contains(kind)
    }
}

enum BodyCompositionMetricKind: String, CaseIterable, Codable, Identifiable {
    case weight = "Peso"
    case bodyFat = "Grasa corporal"
    case leanMass = "Masa magra"
    case bloodPressure = "Presión arterial"

    var id: String { rawValue }

    var unit: String {
        switch self {
        case .weight, .leanMass: return "kg"
        case .bodyFat: return "%"
        case .bloodPressure: return "mmHg"
        }
    }

    var systemIcon: String {
        switch self {
        case .weight: return "scalemass.fill"
        case .bodyFat: return "drop.triangle.fill"
        case .leanMass: return "figure.strengthtraining.traditional"
        case .bloodPressure: return "heart.text.square.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .weight: return BevelColors.skyBlue
        case .bodyFat: return BevelColors.amberStart
        case .leanMass: return BevelColors.bioTeal
        case .bloodPressure: return BevelColors.coralHigh
        }
    }

    var explanation: String {
        switch self {
        case .weight: return "Evolución de tu peso corporal registrado desde Apple Salud o tu báscula manual."
        case .bodyFat: return "Porcentaje estimado de grasa corporal respecto a tu peso total."
        case .leanMass: return "Peso de músculo, hueso y agua corporal (masa libre de grasa)."
        case .bloodPressure: return "Lecturas de tensión sistólica y diastólica en milímetros de mercurio (mmHg)."
        }
    }
}

enum LabBiomarkerStatus: String, Codable, CaseIterable {
    case optimal = "Óptimo"
    case normal = "Normal"
    case low = "Bajo"
    case high = "Alto"

    var color: Color {
        switch self {
        case .optimal: return BevelColors.greenPrimary
        case .normal: return BevelColors.skyBlue
        case .low: return BevelColors.amberStart
        case .high: return BevelColors.coralHigh
        }
    }
}

struct LabBiomarkerItem: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var name: String
    var value: Double
    var unit: String
    var refMin: Double?
    var refMax: Double?
    var optimalMin: Double?
    var optimalMax: Double?
    var status: LabBiomarkerStatus
    var category: String
}

struct LabReportRecord: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var dateIso: String
    var title: String
    var sourceLabel: String
    var summary: String
    var biomarkers: [LabBiomarkerItem]
}

struct WeeklyAiReviewInsight: Codable, Equatable {
    var weekKey: String
    var headline: String
    var takeaways: [String]
    var generatedAtLabel: String
    var modelUsed: String
    var isLiveAI: Bool
}

struct WeeklyReviewReport: Equatable {
    let weekKey: String
    let dateRangeLabel: String
    let daysWithData: Int
    let avgRecovery: Int?
    let recoveryDelta: Int?
    let avgHrv: Double?
    let hrvDelta: Double?
    let avgRhr: Double?
    let rhrDelta: Double?
    let avgSleepMinutes: Int?
    let sleepMinutesDelta: Int?
    let avgSleepPct: Int?
    let sleepDebtMinutes: Int
    let avgStrainPct: Int?
    let strainDelta: Int?
    let workoutsCount: Int
    let totalWorkoutMinutes: Int
    let workoutsDelta: Int
    let cardioLoadCurrent: Int
    let cardioLoadState: TrainingLoadState
    let avgNutritionScore: Int?
    let nutritionScoreDelta: Int?
    let avgNetEnergyKcal: Int?
    let avgSteps: Int?
    let topHabits: [(emoji: String, title: String, count: Int)]

    static func == (lhs: WeeklyReviewReport, rhs: WeeklyReviewReport) -> Bool {
        lhs.weekKey == rhs.weekKey &&
            lhs.daysWithData == rhs.daysWithData &&
            lhs.avgRecovery == rhs.avgRecovery &&
            lhs.avgSleepPct == rhs.avgSleepPct &&
            lhs.avgStrainPct == rhs.avgStrainPct &&
            lhs.workoutsCount == rhs.workoutsCount &&
            lhs.avgNutritionScore == rhs.avgNutritionScore
    }
}

enum NutritionComposerInitialMode: String, Equatable {
    case standard
    case camera
    case photoLibrary
    case barcode
}

enum CoachingSection: String, CaseIterable, Codable, Identifiable {
    case hoy
    case esfuerzo
    case recuperacion
    case sueno
    case estres
    case energia
    case fitness
    case diario

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .hoy: return "Resumen del día"
        case .esfuerzo: return "Esfuerzo"
        case .recuperacion: return "Recuperación"
        case .sueno: return "Sueño"
        case .estres: return "Estrés"
        case .energia: return "Energía"
        case .fitness: return "Fitness"
        case .diario: return "Diario"
        }
    }
}

enum CoachPersonalityTone: String, Codable, CaseIterable, Identifiable {
    case directo = "Directo"
    case cientifico = "Científico"
    case empatico = "Empático"
    case entrenador = "Exigente"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .directo: return "bolt.fill"
        case .cientifico: return "atom"
        case .empatico: return "heart.circle.fill"
        case .entrenador: return "flame.fill"
        }
    }

    var shortSubtitle: String {
        switch self {
        case .directo: return "Claro, al grano y accionable"
        case .cientifico: return "Fisiología, mecanismos y evidencia"
        case .empatico: return "Cercano, motivador y sin presión"
        case .entrenador: return "Estilo alto rendimiento, exigente y disciplinado"
        }
    }

    var systemDirective: String {
        switch self {
        case .directo:
            return "Tono directo, claro y práctico: ve al grano desde la primera línea con acciones concretas sin rodeos."
        case .cientifico:
            return "Tono científico y analítico: explica el porqué fisiológico (sistema nervioso autónomo, glucógeno, ritmo circadiano, biomarcadores) con precisión y rigor accesible."
        case .empatico:
            return "Tono cercano, empático y comprensivo: valida el esfuerzo del usuario, reduce fricción mental y propone pasos realistas y sostenibles."
        case .entrenador:
            return "Tono de entrenador de alto rendimiento exigente: reta al usuario con disciplina constructiva, foco en excelencia y cero excusas vacías, respetando siempre su seguridad fisiológica."
        }
    }
}

enum CoachDetailLevel: String, Codable, CaseIterable, Identifiable {
    case breve = "Breve"
    case equilibrado = "Equilibrado"
    case detallado = "Detallado"

    var id: String { rawValue }

    var systemDirective: String {
        switch self {
        case .breve:
            return "Extensión BREVE: máximo 2 a 3 frases directas o 3 viñetas muy cortas. Cero paja."
        case .equilibrado:
            return "Extensión EQUILIBRADA: 1 a 2 párrafos claros y escaneables con cifras clave y recomendación práctica."
        case .detallado:
            return "Extensión DETALLADA: profundiza en el porqué de cada métrica, conecta causas (nutrición, hábitos, sueño, analíticas, clima) y da un plan paso a paso completo."
        }
    }
}

struct ArchivedAiInsight: Identifiable, Codable, Equatable, Hashable {
    let id: String
    let dateIso: String
    let sectionRaw: String
    let sectionTitle: String
    let emoji: String
    let headline: String
    let body: String
    let createdAtEpoch: Double
}

struct DynamicStrainNutritionSnapshot: Equatable {
    let isEnabled: Bool
    let isManualOverrideBlocking: Bool
    let phaseTitle: String
    let phaseIcon: String
    let strain21: Double
    let kcalDelta: Int
    let carbsDeltaG: Int
    let proteinDeltaG: Int
    let extraHydrationMl: Int
    let electrolyteNote: String?
    let summaryText: String
    let isHighLoad: Bool
    let isRestDay: Bool
}

struct SectionCoachingCard: Codable, Equatable {
    let section: CoachingSection
    let emoji: String
    let headline: String
    let body: String
    let slotKey: String
    let generatedAtLabel: String
    let nextUpdateLabel: String
    let isLiveAI: Bool
}

enum HealthMetricKind: String, CaseIterable, Codable, Identifiable {
    case respiratoryRate = "RESP_RATE"
    case restingHeartRate = "RHR"
    case hrv = "HRV"
    case oxygenSaturation = "SPO2"
    case wristTemperature = "WRIST_TEMP"
    case sleepDuration = "SLEEP_DURATION"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .respiratoryRate: return "Frecuencia respiratoria"
        case .restingHeartRate: return "FC en reposo"
        case .hrv: return "VFC en reposo"
        case .oxygenSaturation: return "Saturación de oxígeno"
        case .wristTemperature: return "Temperatura de la muñeca"
        case .sleepDuration: return "Duración del sueño"
        }
    }

    var shortLabel: String {
        switch self {
        case .respiratoryRate: return "FR"
        case .restingHeartRate: return "FCR"
        case .hrv: return "VFC"
        case .oxygenSaturation: return "SpO₂"
        case .wristTemperature: return "Temp."
        case .sleepDuration: return "Sueño"
        }
    }

    var unit: String {
        switch self {
        case .respiratoryRate: return "rpm"
        case .restingHeartRate: return "ppm"
        case .hrv: return "ms"
        case .oxygenSaturation: return "%"
        case .wristTemperature: return "°C"
        case .sleepDuration: return ""
        }
    }
}

enum TrendStatusTone: String, Codable {
    case normal, below, above, noData
    case optimalHigh, optimalLow, warningHigh, warningLow
}

enum TrendPolarity: String, Codable {
    case higherIsBetter
    case lowerIsBetter
    case inBandOptimal
}

struct EffortTrendItem: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let valueText: String
    let unitText: String
    let statusText: String
    let statusTone: TrendStatusTone
    let points: [Double?]
    let bandLow: Double
    let bandHigh: Double
    let lineColorHex: UInt64
    let detailNote: String
    var hasData: Bool = true
}

struct WorkoutRoutePoint: Codable, Equatable, Hashable {
    let latitude: Double
    let longitude: Double
    var altitudeM: Double? = nil
    var speedMps: Double? = nil
    let epochSec: Int64
}

struct WorkoutSplitItem: Identifiable, Codable, Equatable, Hashable {
    var id: Int { index }
    let index: Int
    let segmentKm: Double
    let cumulativeKm: Double
    let durationSec: Int
    let avgSpeedKmh: Double
    var avgHrBpm: Int? = nil
}

enum ExerciseTrackingMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case reps = "reps"
    case time = "time"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .reps: return "Repeticiones"
        case .time: return "Tiempo"
        }
    }
}

enum StrengthRepPhase: String, Codable, Equatable, Hashable, Sendable {
    case rest
    case eccentric
    case pause
    case concentric

    var displayLabel: String {
        switch self {
        case .rest: return "Reposo"
        case .eccentric: return "Excéntrica"
        case .pause: return "Pausa"
        case .concentric: return "Concéntrica"
        }
    }
}

/// Motion start pattern for inertial VBT segmentation (interpreted by AI or offline heuristics).
enum VbtExercisePattern: String, Codable, Equatable, Hashable, Sendable {
    /// Starts with controlled lowering (eccentric) then pushes up (concentric): bench press, OHP, squat, dips.
    case pushFromTop
    /// Starts with pulling/lifting (concentric) then returns (eccentric): rows, pull-ups, deadlift, curls, lateral raises.
    case pullFromBottom

    static func infer(from exerciseName: String) -> VbtExercisePattern {
        let low = exerciseName.folding(options: .diacriticInsensitive, locale: .current).lowercased()
        if low.contains("remo") || low.contains("row") || low.contains("jalon") || low.contains("pulldown")
            || low.contains("dominada") || low.contains("pull up") || low.contains("pull-up") || low.contains("chin up")
            || low.contains("curl") || low.contains("bicep") || low.contains("peso muerto") || low.contains("deadlift")
            || low.contains("elevacion") || low.contains("lateral") || low.contains("face pull") || low.contains("pajaro")
            || low.contains("hip thrust") || low.contains("encogimiento") || low.contains("shrug")
            || low.contains("clean") || low.contains("snatch") || low.contains("kettlebell") || low.contains("swing") {
            return .pullFromBottom
        }
        return .pushFromTop
    }
}

/// Dominant movement axis for 6-axis gravity/horizontal projection.
enum VbtDominantAxis: String, Codable, Equatable, Hashable, Sendable {
    case auto
    case vertical
    case horizontal
}

/// Physical wrist where the WHOOP 4.0 strap is worn during 200 Hz bilateral fusion (Apple Watch on opposite wrist).
enum WhoopWristSide: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case left
    case right

    var id: String { rawValue }

    var whoopSideLabel: String { self == .left ? "Izquierda" : "Derecha" }
    var watchSideLabel: String { self == .left ? "Derecha" : "Izquierda" }
    var shortConfigLabel: String {
        self == .left ? "WHOOP Izq · Watch Der" : "WHOOP Der · Watch Izq"
    }
    var toggled: WhoopWristSide { self == .left ? .right : .left }
}

/// Configurable mid-set velocity-loss goal that triggers WHOOP native haptics (`cmd 79`) on the exact target rep.
enum VbtTrainingGoal: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case power
    case strength
    case hypertrophy
    case technicalFailure

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .power: return "Potencia"
        case .strength: return "Fuerza"
        case .hypertrophy: return "Hipertrofia"
        case .technicalFailure: return "Fallo"
        }
    }

    var targetVelocityLossPct: Double {
        switch self {
        case .power: return 10.0
        case .strength: return 20.0
        case .hypertrophy: return 30.0
        case .technicalFailure: return 40.0
        }
    }

    var badgeText: String { "−\(Int(targetVelocityLossPct))%" }

    var rirHint: String {
        switch self {
        case .power: return "RIR 4"
        case .strength: return "RIR 2–3"
        case .hypertrophy: return "RIR 1–2"
        case .technicalFailure: return "RIR 0"
        }
    }

    /// Target % of today's Daily 1RM used for automatic load suggestions.
    var targetLoadFractionOf1Rm: Double {
        switch self {
        case .power: return 0.68
        case .strength: return 0.82
        case .hypertrophy: return 0.74
        case .technicalFailure: return 0.78
        }
    }

    var hapticAlertTitle: String {
        "Objetivo \(shortTitle.lowercased()) (\(badgeText) · \(rirHint)) alcanzado"
    }
}

/// AI-interpreted biomechanical VBT profile for ANY free-text exercise name entered by the user.
struct VbtAiExerciseProfile: Codable, Equatable, Hashable, Sendable {
    var canonicalName: String
    var muscleBreakdown: [MuscleShareEntry]
    var pattern: VbtExercisePattern
    var dominantAxis: VbtDominantAxis
    var isBilateral: Bool
    /// Minimal Velocity Threshold (mean concentric velocity at 1RM in m/s, e.g. 0.17 bench, 0.30 squat, 0.40 row).
    var mvtMs: Double
    /// Fallback load-velocity slope (m/s drop per +1% 1RM, typically -0.011 to -0.015) for 1-set preliminary estimates.
    var typicalSlopePerPct1Rm: Double
    /// Fraction of user body mass moved when external weight is 0 kg (e.g. 0.85 pull-up, 0.70 push-up, 0.0 barbell).
    var bodyweightFactor: Double
    var suggestedGoal: VbtTrainingGoal
    var extractedWeightKg: Double? = nil
    var biomechanicalCue: String
    var usedLiveAI: Bool
    var modelUsed: String
}

/// Single observed (load, best concentric velocity) point in today's Load-Velocity Profile.
struct VbtLoadVelocityPoint: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String
    var loadKg: Double
    var bestVelMs: Double
    var setNumber: Int
    var isFromToday: Bool
}

/// Daily 1RM & automatic load adjustment computed from Load-Velocity Profile (no 1RM max testing required).
struct VbtDaily1RmEstimate: Codable, Equatable, Hashable, Sendable {
    var exerciseName: String
    var daily1RmKg: Double
    var baseline1RmKg: Double? = nil
    var deltaVsBaselinePct: Double? = nil
    var mvtMs: Double
    /// Linear regression `v(load) = regressionIntercept + regressionSlope * load` (`regressionSlope < 0`).
    var regressionSlope: Double
    var regressionIntercept: Double
    var rSquared: Double? = nil
    var sampleCount: Int
    var distinctLoadsCount: Int
    var isMultiLoadProfile: Bool
    var cnsReadinessLabel: String
    var cnsAdjustmentPct: Double
    var currentLoadKg: Double
    var suggestedLoadKg: Double
    var suggestedDeltaKg: Double
    var targetZoneVelMs: Double
    var targetGoal: VbtTrainingGoal
    var recommendationHeadline: String
    var recommendationDetail: String
    var points: [VbtLoadVelocityPoint]
}

/// Compact ~12 Hz waveform point saved inside a completed set so clicking any finished set
/// replays its exact concentric/eccentric/pause motion curve in full color.
struct VbtSavedWavePoint: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: Int { idx }
    var idx: Int
    var timeSec: Double
    var displacementCm: Double
    var velocityMs: Double
    var phase: StrengthRepPhase
}

/// Complete biomechanical & 200 Hz dual-wrist telemetry for one individual repetition inside a set.
struct VbtRepMetric: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: Int { repNumber }
    var repNumber: Int
    var offsetSecInSet: Double
    var concentricMeanVelMs: Double
    var concentricPeakVelMs: Double
    var eccentricDurationSec: Double
    var pauseDurationSec: Double
    var concentricDurationSec: Double
    var romCm: Double
    var romArcDeg: Double
    var depthPct: Int
    var peakPowerW: Double
    var meanPowerW: Double
    var velocityLossPct: Double
    var isPartialRep: Bool
    var hadBounceOrImpulse: Bool
    // Legacy & 200 Hz Bi-wrist fusion (WHOOP 100 Hz + Apple Watch 100 Hz)
    var watchPairedVelMs: Double? = nil
    var watchPairedRomCm: Double? = nil
    var asymmetryPct: Double? = nil // + = derecha más rápida, - = izquierda más rápida
    // Anatomical Left vs Right kinematics + inter-limb phase lag & collapse detection
    var leftVelMs: Double? = nil
    var rightVelMs: Double? = nil
    var leftRomCm: Double? = nil
    var rightRomCm: Double? = nil
    /// Millisecond lead/lag between arms (`+` = derecha llega más tarde, `-` = izquierda llega más tarde).
    var phaseLagMs: Int? = nil
    var isAsymmetryCollapseRep: Bool = false

    enum CodingKeys: String, CodingKey {
        case repNumber, offsetSecInSet, concentricMeanVelMs, concentricPeakVelMs
        case eccentricDurationSec, pauseDurationSec, concentricDurationSec
        case romCm, romArcDeg, depthPct, peakPowerW, meanPowerW, velocityLossPct
        case isPartialRep, hadBounceOrImpulse
        case watchPairedVelMs, watchPairedRomCm, asymmetryPct
        case leftVelMs, rightVelMs, leftRomCm, rightRomCm, phaseLagMs, isAsymmetryCollapseRep
    }

    init(
        repNumber: Int,
        offsetSecInSet: Double,
        concentricMeanVelMs: Double,
        concentricPeakVelMs: Double,
        eccentricDurationSec: Double,
        pauseDurationSec: Double,
        concentricDurationSec: Double,
        romCm: Double,
        romArcDeg: Double,
        depthPct: Int,
        peakPowerW: Double,
        meanPowerW: Double,
        velocityLossPct: Double,
        isPartialRep: Bool,
        hadBounceOrImpulse: Bool,
        watchPairedVelMs: Double? = nil,
        watchPairedRomCm: Double? = nil,
        asymmetryPct: Double? = nil,
        leftVelMs: Double? = nil,
        rightVelMs: Double? = nil,
        leftRomCm: Double? = nil,
        rightRomCm: Double? = nil,
        phaseLagMs: Int? = nil,
        isAsymmetryCollapseRep: Bool = false
    ) {
        self.repNumber = repNumber
        self.offsetSecInSet = offsetSecInSet
        self.concentricMeanVelMs = concentricMeanVelMs
        self.concentricPeakVelMs = concentricPeakVelMs
        self.eccentricDurationSec = eccentricDurationSec
        self.pauseDurationSec = pauseDurationSec
        self.concentricDurationSec = concentricDurationSec
        self.romCm = romCm
        self.romArcDeg = romArcDeg
        self.depthPct = depthPct
        self.peakPowerW = peakPowerW
        self.meanPowerW = meanPowerW
        self.velocityLossPct = velocityLossPct
        self.isPartialRep = isPartialRep
        self.hadBounceOrImpulse = hadBounceOrImpulse
        self.watchPairedVelMs = watchPairedVelMs
        self.watchPairedRomCm = watchPairedRomCm
        self.asymmetryPct = asymmetryPct
        self.leftVelMs = leftVelMs
        self.rightVelMs = rightVelMs
        self.leftRomCm = leftRomCm
        self.rightRomCm = rightRomCm
        self.phaseLagMs = phaseLagMs
        self.isAsymmetryCollapseRep = isAsymmetryCollapseRep
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        repNumber = try c.decode(Int.self, forKey: .repNumber)
        offsetSecInSet = try c.decode(Double.self, forKey: .offsetSecInSet)
        concentricMeanVelMs = try c.decode(Double.self, forKey: .concentricMeanVelMs)
        concentricPeakVelMs = try c.decode(Double.self, forKey: .concentricPeakVelMs)
        eccentricDurationSec = try c.decode(Double.self, forKey: .eccentricDurationSec)
        pauseDurationSec = try c.decode(Double.self, forKey: .pauseDurationSec)
        concentricDurationSec = try c.decode(Double.self, forKey: .concentricDurationSec)
        romCm = try c.decode(Double.self, forKey: .romCm)
        romArcDeg = try c.decode(Double.self, forKey: .romArcDeg)
        depthPct = try c.decode(Int.self, forKey: .depthPct)
        peakPowerW = try c.decode(Double.self, forKey: .peakPowerW)
        meanPowerW = try c.decode(Double.self, forKey: .meanPowerW)
        velocityLossPct = try c.decode(Double.self, forKey: .velocityLossPct)
        isPartialRep = try c.decode(Bool.self, forKey: .isPartialRep)
        hadBounceOrImpulse = try c.decode(Bool.self, forKey: .hadBounceOrImpulse)
        watchPairedVelMs = try c.decodeIfPresent(Double.self, forKey: .watchPairedVelMs)
        watchPairedRomCm = try c.decodeIfPresent(Double.self, forKey: .watchPairedRomCm)
        asymmetryPct = try c.decodeIfPresent(Double.self, forKey: .asymmetryPct)
        leftVelMs = try c.decodeIfPresent(Double.self, forKey: .leftVelMs)
        rightVelMs = try c.decodeIfPresent(Double.self, forKey: .rightVelMs)
        leftRomCm = try c.decodeIfPresent(Double.self, forKey: .leftRomCm)
        rightRomCm = try c.decodeIfPresent(Double.self, forKey: .rightRomCm)
        phaseLagMs = try c.decodeIfPresent(Int.self, forKey: .phaseLagMs)
        isAsymmetryCollapseRep = try c.decodeIfPresent(Bool.self, forKey: .isAsymmetryCollapseRep) ?? false
    }
}

/// Full persisted VBT + 200 Hz bilateral + Daily 1RM LVP + cardiac HRR telemetry attached to a completed set.
struct VbtSetTelemetry: Codable, Equatable, Hashable, Sendable {
    var sensorsUsedLabel: String
    var meanConcentricVelMs: Double
    var peakConcentricVelMs: Double
    var firstRepVelMs: Double
    var lastRepVelMs: Double
    var velocityLossPct: Double
    var estimatedRir: Int
    var estimatedRpe: Int
    var avgRomCm: Double
    var avgRomArcDeg: Double
    var avgDepthPct: Int
    var partialRepsCount: Int
    var totalTutSec: Double
    var eccentricTutSec: Double
    var concentricTutSec: Double
    var peakPowerW: Double
    var meanPowerW: Double
    var totalWorkJ: Double
    var formQualityScore: Int
    var stimulusLabel: String
    var interpretationSummary: String
    // Cardiac telemetry during & right after the set (Phase 3 HRR)
    var startHrBpm: Int? = nil
    var peakHrBpm: Int? = nil
    var hrrDropBpm: Int? = nil
    var restBeforeSec: Int? = nil
    // 200 Hz Bi-wrist asymmetry & collapse analysis
    var dualWristFusionUsed: Bool = false
    var avgAsymmetryPct: Double? = nil
    var dominantSideLabel: String? = nil
    var leftMeanVelMs: Double? = nil
    var rightMeanVelMs: Double? = nil
    var leftAvgRomCm: Double? = nil
    var rightAvgRomCm: Double? = nil
    var whoopWristSide: WhoopWristSide? = nil
    var targetVelocityLossPct: Double? = nil
    var targetVelocityLossReached: Bool = false
    var collapseRepNumber: Int? = nil
    var weakerSideLabel: String? = nil
    var maxAsymmetryPct: Double? = nil
    var avgPhaseLagMs: Int? = nil
    var asymmetryAlertMessage: String? = nil
    // Load-Velocity Profile & Daily 1RM snapshot at set completion
    var dailyEstimated1RmKg: Double? = nil
    var baseline1RmKg: Double? = nil
    var readinessDeltaPct: Double? = nil
    var suggestedNextWeightKg: Double? = nil
    var loadSuggestionSummary: String? = nil
    var aiVbtProfileNote: String? = nil
    // Per-rep breakdown & saved phase wave for replay on set click
    var reps: [VbtRepMetric] = []
    var waveSamples: [VbtSavedWavePoint] = []

    enum CodingKeys: String, CodingKey {
        case sensorsUsedLabel, meanConcentricVelMs, peakConcentricVelMs, firstRepVelMs, lastRepVelMs
        case velocityLossPct, estimatedRir, estimatedRpe, avgRomCm, avgRomArcDeg, avgDepthPct
        case partialRepsCount, totalTutSec, eccentricTutSec, concentricTutSec
        case peakPowerW, meanPowerW, totalWorkJ, formQualityScore, stimulusLabel, interpretationSummary
        case startHrBpm, peakHrBpm, hrrDropBpm, restBeforeSec
        case dualWristFusionUsed, avgAsymmetryPct, dominantSideLabel
        case leftMeanVelMs, rightMeanVelMs, leftAvgRomCm, rightAvgRomCm
        case whoopWristSide, targetVelocityLossPct, targetVelocityLossReached
        case collapseRepNumber, weakerSideLabel, maxAsymmetryPct, avgPhaseLagMs, asymmetryAlertMessage
        case dailyEstimated1RmKg, baseline1RmKg, readinessDeltaPct, suggestedNextWeightKg
        case loadSuggestionSummary, aiVbtProfileNote
        case reps, waveSamples
    }

    init(
        sensorsUsedLabel: String,
        meanConcentricVelMs: Double,
        peakConcentricVelMs: Double,
        firstRepVelMs: Double,
        lastRepVelMs: Double,
        velocityLossPct: Double,
        estimatedRir: Int,
        estimatedRpe: Int,
        avgRomCm: Double,
        avgRomArcDeg: Double,
        avgDepthPct: Int,
        partialRepsCount: Int,
        totalTutSec: Double,
        eccentricTutSec: Double,
        concentricTutSec: Double,
        peakPowerW: Double,
        meanPowerW: Double,
        totalWorkJ: Double,
        formQualityScore: Int,
        stimulusLabel: String,
        interpretationSummary: String,
        startHrBpm: Int? = nil,
        peakHrBpm: Int? = nil,
        hrrDropBpm: Int? = nil,
        restBeforeSec: Int? = nil,
        dualWristFusionUsed: Bool = false,
        avgAsymmetryPct: Double? = nil,
        dominantSideLabel: String? = nil,
        leftMeanVelMs: Double? = nil,
        rightMeanVelMs: Double? = nil,
        leftAvgRomCm: Double? = nil,
        rightAvgRomCm: Double? = nil,
        whoopWristSide: WhoopWristSide? = nil,
        targetVelocityLossPct: Double? = nil,
        targetVelocityLossReached: Bool = false,
        collapseRepNumber: Int? = nil,
        weakerSideLabel: String? = nil,
        maxAsymmetryPct: Double? = nil,
        avgPhaseLagMs: Int? = nil,
        asymmetryAlertMessage: String? = nil,
        dailyEstimated1RmKg: Double? = nil,
        baseline1RmKg: Double? = nil,
        readinessDeltaPct: Double? = nil,
        suggestedNextWeightKg: Double? = nil,
        loadSuggestionSummary: String? = nil,
        aiVbtProfileNote: String? = nil,
        reps: [VbtRepMetric] = [],
        waveSamples: [VbtSavedWavePoint] = []
    ) {
        self.sensorsUsedLabel = sensorsUsedLabel
        self.meanConcentricVelMs = meanConcentricVelMs
        self.peakConcentricVelMs = peakConcentricVelMs
        self.firstRepVelMs = firstRepVelMs
        self.lastRepVelMs = lastRepVelMs
        self.velocityLossPct = velocityLossPct
        self.estimatedRir = estimatedRir
        self.estimatedRpe = estimatedRpe
        self.avgRomCm = avgRomCm
        self.avgRomArcDeg = avgRomArcDeg
        self.avgDepthPct = avgDepthPct
        self.partialRepsCount = partialRepsCount
        self.totalTutSec = totalTutSec
        self.eccentricTutSec = eccentricTutSec
        self.concentricTutSec = concentricTutSec
        self.peakPowerW = peakPowerW
        self.meanPowerW = meanPowerW
        self.totalWorkJ = totalWorkJ
        self.formQualityScore = formQualityScore
        self.stimulusLabel = stimulusLabel
        self.interpretationSummary = interpretationSummary
        self.startHrBpm = startHrBpm
        self.peakHrBpm = peakHrBpm
        self.hrrDropBpm = hrrDropBpm
        self.restBeforeSec = restBeforeSec
        self.dualWristFusionUsed = dualWristFusionUsed
        self.avgAsymmetryPct = avgAsymmetryPct
        self.dominantSideLabel = dominantSideLabel
        self.leftMeanVelMs = leftMeanVelMs
        self.rightMeanVelMs = rightMeanVelMs
        self.leftAvgRomCm = leftAvgRomCm
        self.rightAvgRomCm = rightAvgRomCm
        self.whoopWristSide = whoopWristSide
        self.targetVelocityLossPct = targetVelocityLossPct
        self.targetVelocityLossReached = targetVelocityLossReached
        self.collapseRepNumber = collapseRepNumber
        self.weakerSideLabel = weakerSideLabel
        self.maxAsymmetryPct = maxAsymmetryPct
        self.avgPhaseLagMs = avgPhaseLagMs
        self.asymmetryAlertMessage = asymmetryAlertMessage
        self.dailyEstimated1RmKg = dailyEstimated1RmKg
        self.baseline1RmKg = baseline1RmKg
        self.readinessDeltaPct = readinessDeltaPct
        self.suggestedNextWeightKg = suggestedNextWeightKg
        self.loadSuggestionSummary = loadSuggestionSummary
        self.aiVbtProfileNote = aiVbtProfileNote
        self.reps = reps
        self.waveSamples = waveSamples
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sensorsUsedLabel = try c.decode(String.self, forKey: .sensorsUsedLabel)
        meanConcentricVelMs = try c.decode(Double.self, forKey: .meanConcentricVelMs)
        peakConcentricVelMs = try c.decode(Double.self, forKey: .peakConcentricVelMs)
        firstRepVelMs = try c.decode(Double.self, forKey: .firstRepVelMs)
        lastRepVelMs = try c.decode(Double.self, forKey: .lastRepVelMs)
        velocityLossPct = try c.decode(Double.self, forKey: .velocityLossPct)
        estimatedRir = try c.decode(Int.self, forKey: .estimatedRir)
        estimatedRpe = try c.decode(Int.self, forKey: .estimatedRpe)
        avgRomCm = try c.decode(Double.self, forKey: .avgRomCm)
        avgRomArcDeg = try c.decode(Double.self, forKey: .avgRomArcDeg)
        avgDepthPct = try c.decode(Int.self, forKey: .avgDepthPct)
        partialRepsCount = try c.decode(Int.self, forKey: .partialRepsCount)
        totalTutSec = try c.decode(Double.self, forKey: .totalTutSec)
        eccentricTutSec = try c.decode(Double.self, forKey: .eccentricTutSec)
        concentricTutSec = try c.decode(Double.self, forKey: .concentricTutSec)
        peakPowerW = try c.decode(Double.self, forKey: .peakPowerW)
        meanPowerW = try c.decode(Double.self, forKey: .meanPowerW)
        totalWorkJ = try c.decode(Double.self, forKey: .totalWorkJ)
        formQualityScore = try c.decode(Int.self, forKey: .formQualityScore)
        stimulusLabel = try c.decode(String.self, forKey: .stimulusLabel)
        interpretationSummary = try c.decode(String.self, forKey: .interpretationSummary)
        startHrBpm = try c.decodeIfPresent(Int.self, forKey: .startHrBpm)
        peakHrBpm = try c.decodeIfPresent(Int.self, forKey: .peakHrBpm)
        hrrDropBpm = try c.decodeIfPresent(Int.self, forKey: .hrrDropBpm)
        restBeforeSec = try c.decodeIfPresent(Int.self, forKey: .restBeforeSec)
        dualWristFusionUsed = try c.decodeIfPresent(Bool.self, forKey: .dualWristFusionUsed) ?? false
        avgAsymmetryPct = try c.decodeIfPresent(Double.self, forKey: .avgAsymmetryPct)
        dominantSideLabel = try c.decodeIfPresent(String.self, forKey: .dominantSideLabel)
        leftMeanVelMs = try c.decodeIfPresent(Double.self, forKey: .leftMeanVelMs)
        rightMeanVelMs = try c.decodeIfPresent(Double.self, forKey: .rightMeanVelMs)
        leftAvgRomCm = try c.decodeIfPresent(Double.self, forKey: .leftAvgRomCm)
        rightAvgRomCm = try c.decodeIfPresent(Double.self, forKey: .rightAvgRomCm)
        whoopWristSide = try c.decodeIfPresent(WhoopWristSide.self, forKey: .whoopWristSide)
        targetVelocityLossPct = try c.decodeIfPresent(Double.self, forKey: .targetVelocityLossPct)
        targetVelocityLossReached = try c.decodeIfPresent(Bool.self, forKey: .targetVelocityLossReached) ?? false
        collapseRepNumber = try c.decodeIfPresent(Int.self, forKey: .collapseRepNumber)
        weakerSideLabel = try c.decodeIfPresent(String.self, forKey: .weakerSideLabel)
        maxAsymmetryPct = try c.decodeIfPresent(Double.self, forKey: .maxAsymmetryPct)
        avgPhaseLagMs = try c.decodeIfPresent(Int.self, forKey: .avgPhaseLagMs)
        asymmetryAlertMessage = try c.decodeIfPresent(String.self, forKey: .asymmetryAlertMessage)
        dailyEstimated1RmKg = try c.decodeIfPresent(Double.self, forKey: .dailyEstimated1RmKg)
        baseline1RmKg = try c.decodeIfPresent(Double.self, forKey: .baseline1RmKg)
        readinessDeltaPct = try c.decodeIfPresent(Double.self, forKey: .readinessDeltaPct)
        suggestedNextWeightKg = try c.decodeIfPresent(Double.self, forKey: .suggestedNextWeightKg)
        loadSuggestionSummary = try c.decodeIfPresent(String.self, forKey: .loadSuggestionSummary)
        aiVbtProfileNote = try c.decodeIfPresent(String.self, forKey: .aiVbtProfileNote)
        reps = try c.decodeIfPresent([VbtRepMetric].self, forKey: .reps) ?? []
        waveSamples = try c.decodeIfPresent([VbtSavedWavePoint].self, forKey: .waveSamples) ?? []
    }
}

struct WorkoutExerciseSetEntry: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var weightKg: Double
    var reps: Int?
    var durationSeconds: Int?
    var setKind: StrengthSetKind = .effective
    var completed: Bool = true
    /// Exact wall-clock timestamps & relative workout timeline offsets so every finished set knows
    /// exactly when during the workout it was performed and overlays on the HR timeline.
    var startedAtEpochSec: Int64? = nil
    var endedAtEpochSec: Int64? = nil
    var workoutOffsetStartSec: Int? = nil
    var workoutOffsetEndSec: Int? = nil
    var restBeforeSec: Int? = nil
    /// Full persisted VBT motion + bi-wrist + HRR telemetry (clickable in live & workout history!).
    var vbtTelemetry: VbtSetTelemetry? = nil

    enum CodingKeys: String, CodingKey {
        case id, weightKg, reps, durationSeconds, setKind, completed
        case startedAtEpochSec, endedAtEpochSec, workoutOffsetStartSec, workoutOffsetEndSec, restBeforeSec
        case vbtTelemetry
    }

    init(
        id: String = UUID().uuidString,
        weightKg: Double = 0,
        reps: Int? = nil,
        durationSeconds: Int? = nil,
        setKind: StrengthSetKind = .effective,
        completed: Bool = true,
        startedAtEpochSec: Int64? = nil,
        endedAtEpochSec: Int64? = nil,
        workoutOffsetStartSec: Int? = nil,
        workoutOffsetEndSec: Int? = nil,
        restBeforeSec: Int? = nil,
        vbtTelemetry: VbtSetTelemetry? = nil
    ) {
        self.id = id
        self.weightKg = weightKg
        self.reps = reps
        self.durationSeconds = durationSeconds
        self.setKind = setKind
        self.completed = completed
        self.startedAtEpochSec = startedAtEpochSec
        self.endedAtEpochSec = endedAtEpochSec
        self.workoutOffsetStartSec = workoutOffsetStartSec
        self.workoutOffsetEndSec = workoutOffsetEndSec
        self.restBeforeSec = restBeforeSec
        self.vbtTelemetry = vbtTelemetry
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        weightKg = try c.decodeIfPresent(Double.self, forKey: .weightKg) ?? 0
        reps = try c.decodeIfPresent(Int.self, forKey: .reps)
        durationSeconds = try c.decodeIfPresent(Int.self, forKey: .durationSeconds)
        setKind = try c.decodeIfPresent(StrengthSetKind.self, forKey: .setKind) ?? .effective
        completed = try c.decodeIfPresent(Bool.self, forKey: .completed) ?? true
        startedAtEpochSec = try c.decodeIfPresent(Int64.self, forKey: .startedAtEpochSec)
        endedAtEpochSec = try c.decodeIfPresent(Int64.self, forKey: .endedAtEpochSec)
        workoutOffsetStartSec = try c.decodeIfPresent(Int.self, forKey: .workoutOffsetStartSec)
        workoutOffsetEndSec = try c.decodeIfPresent(Int.self, forKey: .workoutOffsetEndSec)
        restBeforeSec = try c.decodeIfPresent(Int.self, forKey: .restBeforeSec)
        vbtTelemetry = try c.decodeIfPresent(VbtSetTelemetry.self, forKey: .vbtTelemetry)
    }

    var hasVbtDetails: Bool {
        vbtTelemetry != nil
    }

    var workoutOffsetRangeLabel: String? {
        guard let s = workoutOffsetStartSec, s >= 0 else { return nil }
        let sTxt = String(format: "%02d:%02d", s / 60, s % 60)
        if let e = workoutOffsetEndSec, e >= s {
            let eTxt = String(format: "%02d:%02d", e / 60, e % 60)
            return "\(sTxt)–\(eTxt)"
        }
        return sTxt
    }

    var clockTimeLabel: String? {
        guard let ep = startedAtEpochSec else { return nil }
        return AppFormatters.hhmmString(from: Date(timeIntervalSince1970: Double(ep)))
    }
}

struct MuscleShareEntry: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String { muscle.rawValue }
    let muscle: MuscleGroupKind
    var sharePct: Int
    var isPrimary: Bool
}

struct WorkoutExerciseEntry: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var name: String
    var trackingMode: ExerciseTrackingMode
    var sets: [WorkoutExerciseSetEntry]
    var muscleBreakdown: [MuscleShareEntry]
    var aiExplanation: String? = nil
    var detectedByAI: Bool = false
    var rawInputNote: String? = nil
    /// Whether this exercise is performed unilaterally (one side at a time — total load & combined reps).
    var isUnilateral: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, trackingMode, sets, muscleBreakdown, aiExplanation, detectedByAI, rawInputNote, isUnilateral
    }

    init(
        id: String = UUID().uuidString,
        name: String,
        trackingMode: ExerciseTrackingMode = .reps,
        sets: [WorkoutExerciseSetEntry],
        muscleBreakdown: [MuscleShareEntry],
        aiExplanation: String? = nil,
        detectedByAI: Bool = false,
        rawInputNote: String? = nil,
        isUnilateral: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.trackingMode = trackingMode
        self.sets = sets
        self.muscleBreakdown = muscleBreakdown
        self.aiExplanation = aiExplanation
        self.detectedByAI = detectedByAI
        self.rawInputNote = rawInputNote
        self.isUnilateral = isUnilateral
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decode(String.self, forKey: .name)
        trackingMode = try c.decodeIfPresent(ExerciseTrackingMode.self, forKey: .trackingMode) ?? .reps
        sets = try c.decodeIfPresent([WorkoutExerciseSetEntry].self, forKey: .sets) ?? []
        muscleBreakdown = try c.decodeIfPresent([MuscleShareEntry].self, forKey: .muscleBreakdown) ?? []
        aiExplanation = try c.decodeIfPresent(String.self, forKey: .aiExplanation)
        detectedByAI = try c.decodeIfPresent(Bool.self, forKey: .detectedByAI) ?? false
        rawInputNote = try c.decodeIfPresent(String.self, forKey: .rawInputNote)
        isUnilateral = try c.decodeIfPresent(Bool.self, forKey: .isUnilateral)
    }

    var totalVolumeKg: Double {
        sets.filter(\.completed).reduce(0.0) { acc, s in
            if trackingMode == .reps {
                return acc + max(s.weightKg, 0) * Double(max(s.reps ?? 0, 0))
            } else {
                let sec = Double(max(s.durationSeconds ?? 0, 0))
                return acc + max(s.weightKg, 0) * (sec / 10.0)
            }
        }
    }

    var totalDurationSeconds: Int {
        sets.filter(\.completed).reduce(0) { $0 + max($1.durationSeconds ?? 0, 0) }
    }

    /// Mechanical tension work units for weighting muscle breakdown across reps-based & time-based exercises.
    func mechanicalLoadScore(userWeightKg: Double) -> Double {
        let bw = max(userWeightKg, 45.0)
        return sets.filter { $0.completed && $0.setKind != .warmup }.reduce(0.0) { acc, s in
            let effLoad = s.weightKg > 0 ? s.weightKg : (bw * 0.55)
            if trackingMode == .time {
                let sec = Double(max(s.durationSeconds ?? 0, 0))
                let equivReps = max(sec / 4.0, 1.0)
                return acc + (equivReps * (0.45 + effLoad / bw))
            } else {
                let reps = Double(max(s.reps ?? 0, 0))
                return acc + (reps * (0.45 + effLoad / bw))
            }
        }
    }
}

struct AIAnalyzedExercisesResponse: Equatable {
    let exercises: [WorkoutExerciseEntry]
    let usedLiveAI: Bool
    let modelUsed: String
    let summaryNote: String
}

struct EffortEventItem: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var timeRange: String
    var durationMin: Int
    var avgHrBpm: Int // 0 means no HR recorded
    var strainScore: Double
    var strainPct: Int
    var categoryLabel: String
    var kcal: Int
    var distanceKm: Double? = nil
    var elevationM: Double? = nil
    var dateIso: String? = nil
    var startEpochSec: Int64? = nil
    var avgPowerW: Double? = nil
    var avgCadenceRpm: Double? = nil
    var hrZoneMinutes6: [Int]? = nil // [Z0, Z1, Z2, Z3, Z4, Z5]
    var hrRecovery1MinBpm: Double? = nil
    var totalSets: Int? = nil
    var totalVolumeKg: Double? = nil
    var targetMuscles: [String]? = nil
    var rpe: Int? = nil // 1...10 Perceived Exertion
    var activeDurationSec: Int? = nil
    var totalDurationSec: Int? = nil
    var totalKcal: Int? = nil // active + basal (strictly real when basal recorded)
    var minHrBpm: Int? = nil
    var maxHrBpm: Int? = nil
    var sourceName: String? = nil
    var reflectionNote: String? = nil
    var hrZoneSeconds6: [Int]? = nil // [Z0, Z1, Z2, Z3, Z4, Z5] in exact seconds
    var hrSamples: [TimedBiometricPoint]? = nil
    var routePoints: [WorkoutRoutePoint]? = nil
    var locationName: String? = nil
    var splits: [WorkoutSplitItem]? = nil
    var loggedExercises: [WorkoutExerciseEntry]? = nil
    var hrRecovery2MinBpm: Double? = nil
    var aerobicDecouplingPct: Double? = nil
    var powerTss: Double? = nil
    var avgGroundContactTimeMs: Double? = nil
    var avgVerticalOscillationCm: Double? = nil
    var avgStrideLengthM: Double? = nil
    var hrRecoveryPeakHrBpm: Int? = nil
    var hrRecoveryAfter1MinBpm: Int? = nil
    var hrRecoveryPeakEpochSec: Int64? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, timeRange, durationMin, avgHrBpm, strainScore, strainPct
        case categoryLabel, kcal, distanceKm, elevationM, dateIso
        case startEpochSec, avgPowerW, avgCadenceRpm, hrZoneMinutes6
        case hrRecovery1MinBpm, totalSets, totalVolumeKg, targetMuscles, rpe
        case activeDurationSec, totalDurationSec, totalKcal, minHrBpm, maxHrBpm
        case sourceName, reflectionNote, hrZoneSeconds6, hrSamples
        case routePoints, locationName, splits, loggedExercises
        case hrRecovery2MinBpm, aerobicDecouplingPct, powerTss
        case avgGroundContactTimeMs, avgVerticalOscillationCm, avgStrideLengthM
        case hrRecoveryPeakHrBpm, hrRecoveryAfter1MinBpm, hrRecoveryPeakEpochSec
    }

    init(
        id: String,
        title: String,
        timeRange: String,
        durationMin: Int,
        avgHrBpm: Int,
        strainScore: Double,
        strainPct: Int,
        categoryLabel: String,
        kcal: Int,
        distanceKm: Double? = nil,
        elevationM: Double? = nil,
        dateIso: String? = nil,
        startEpochSec: Int64? = nil,
        avgPowerW: Double? = nil,
        avgCadenceRpm: Double? = nil,
        hrZoneMinutes6: [Int]? = nil,
        hrRecovery1MinBpm: Double? = nil,
        totalSets: Int? = nil,
        totalVolumeKg: Double? = nil,
        targetMuscles: [String]? = nil,
        rpe: Int? = nil,
        activeDurationSec: Int? = nil,
        totalDurationSec: Int? = nil,
        totalKcal: Int? = nil,
        minHrBpm: Int? = nil,
        maxHrBpm: Int? = nil,
        sourceName: String? = nil,
        reflectionNote: String? = nil,
        hrZoneSeconds6: [Int]? = nil,
        hrSamples: [TimedBiometricPoint]? = nil,
        routePoints: [WorkoutRoutePoint]? = nil,
        locationName: String? = nil,
        splits: [WorkoutSplitItem]? = nil,
        loggedExercises: [WorkoutExerciseEntry]? = nil,
        hrRecovery2MinBpm: Double? = nil,
        aerobicDecouplingPct: Double? = nil,
        powerTss: Double? = nil,
        avgGroundContactTimeMs: Double? = nil,
        avgVerticalOscillationCm: Double? = nil,
        avgStrideLengthM: Double? = nil,
        hrRecoveryPeakHrBpm: Int? = nil,
        hrRecoveryAfter1MinBpm: Int? = nil,
        hrRecoveryPeakEpochSec: Int64? = nil
    ) {
        self.id = id
        self.title = title
        self.timeRange = timeRange
        self.durationMin = durationMin
        self.avgHrBpm = avgHrBpm
        self.strainScore = strainScore
        self.strainPct = strainPct
        self.categoryLabel = categoryLabel
        self.kcal = kcal
        self.distanceKm = distanceKm
        self.elevationM = elevationM
        self.dateIso = dateIso
        self.startEpochSec = startEpochSec
        self.avgPowerW = avgPowerW
        self.avgCadenceRpm = avgCadenceRpm
        self.hrZoneMinutes6 = hrZoneMinutes6
        self.hrRecovery1MinBpm = hrRecovery1MinBpm
        self.totalSets = totalSets
        self.totalVolumeKg = totalVolumeKg
        self.targetMuscles = targetMuscles
        self.rpe = rpe
        self.activeDurationSec = activeDurationSec
        self.totalDurationSec = totalDurationSec
        self.totalKcal = totalKcal
        self.minHrBpm = minHrBpm
        self.maxHrBpm = maxHrBpm
        self.sourceName = sourceName
        self.reflectionNote = reflectionNote
        self.hrZoneSeconds6 = hrZoneSeconds6
        self.hrSamples = hrSamples
        self.routePoints = routePoints
        self.locationName = locationName
        self.splits = splits
        self.loggedExercises = loggedExercises
        self.hrRecovery2MinBpm = hrRecovery2MinBpm
        self.aerobicDecouplingPct = aerobicDecouplingPct
        self.powerTss = powerTss
        self.avgGroundContactTimeMs = avgGroundContactTimeMs
        self.avgVerticalOscillationCm = avgVerticalOscillationCm
        self.avgStrideLengthM = avgStrideLengthM
        self.hrRecoveryPeakHrBpm = hrRecoveryPeakHrBpm
        self.hrRecoveryAfter1MinBpm = hrRecoveryAfter1MinBpm
        self.hrRecoveryPeakEpochSec = hrRecoveryPeakEpochSec
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        timeRange = try c.decode(String.self, forKey: .timeRange)
        durationMin = try c.decode(Int.self, forKey: .durationMin)
        avgHrBpm = try c.decodeIfPresent(Int.self, forKey: .avgHrBpm) ?? 0
        strainScore = try c.decodeIfPresent(Double.self, forKey: .strainScore) ?? 0
        strainPct = try c.decodeIfPresent(Int.self, forKey: .strainPct) ?? 0
        categoryLabel = try c.decodeIfPresent(String.self, forKey: .categoryLabel) ?? "Actividad"
        kcal = try c.decodeIfPresent(Int.self, forKey: .kcal) ?? 0
        distanceKm = try c.decodeIfPresent(Double.self, forKey: .distanceKm)
        elevationM = try c.decodeIfPresent(Double.self, forKey: .elevationM)
        dateIso = try c.decodeIfPresent(String.self, forKey: .dateIso)
        startEpochSec = try c.decodeIfPresent(Int64.self, forKey: .startEpochSec)
        avgPowerW = try c.decodeIfPresent(Double.self, forKey: .avgPowerW)
        avgCadenceRpm = try c.decodeIfPresent(Double.self, forKey: .avgCadenceRpm)
        hrZoneMinutes6 = try c.decodeIfPresent([Int].self, forKey: .hrZoneMinutes6)
        hrRecovery1MinBpm = try c.decodeIfPresent(Double.self, forKey: .hrRecovery1MinBpm)
        totalSets = try c.decodeIfPresent(Int.self, forKey: .totalSets)
        totalVolumeKg = try c.decodeIfPresent(Double.self, forKey: .totalVolumeKg)
        targetMuscles = try c.decodeIfPresent([String].self, forKey: .targetMuscles)
        rpe = try c.decodeIfPresent(Int.self, forKey: .rpe)
        activeDurationSec = try c.decodeIfPresent(Int.self, forKey: .activeDurationSec)
        totalDurationSec = try c.decodeIfPresent(Int.self, forKey: .totalDurationSec)
        totalKcal = try c.decodeIfPresent(Int.self, forKey: .totalKcal)
        minHrBpm = try c.decodeIfPresent(Int.self, forKey: .minHrBpm)
        maxHrBpm = try c.decodeIfPresent(Int.self, forKey: .maxHrBpm)
        sourceName = try c.decodeIfPresent(String.self, forKey: .sourceName)
        reflectionNote = try c.decodeIfPresent(String.self, forKey: .reflectionNote)
        hrZoneSeconds6 = try c.decodeIfPresent([Int].self, forKey: .hrZoneSeconds6)
        hrSamples = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .hrSamples)
        routePoints = try c.decodeIfPresent([WorkoutRoutePoint].self, forKey: .routePoints)
        locationName = try c.decodeIfPresent(String.self, forKey: .locationName)
        splits = try c.decodeIfPresent([WorkoutSplitItem].self, forKey: .splits)
        loggedExercises = try c.decodeIfPresent([WorkoutExerciseEntry].self, forKey: .loggedExercises)
        hrRecovery2MinBpm = try c.decodeIfPresent(Double.self, forKey: .hrRecovery2MinBpm)
        aerobicDecouplingPct = try c.decodeIfPresent(Double.self, forKey: .aerobicDecouplingPct)
        powerTss = try c.decodeIfPresent(Double.self, forKey: .powerTss)
        avgGroundContactTimeMs = try c.decodeIfPresent(Double.self, forKey: .avgGroundContactTimeMs)
        avgVerticalOscillationCm = try c.decodeIfPresent(Double.self, forKey: .avgVerticalOscillationCm)
        avgStrideLengthM = try c.decodeIfPresent(Double.self, forKey: .avgStrideLengthM)
        hrRecoveryPeakHrBpm = try c.decodeIfPresent(Int.self, forKey: .hrRecoveryPeakHrBpm)
        hrRecoveryAfter1MinBpm = try c.decodeIfPresent(Int.self, forKey: .hrRecoveryAfter1MinBpm)
        hrRecoveryPeakEpochSec = try c.decodeIfPresent(Int64.self, forKey: .hrRecoveryPeakEpochSec)
    }
}

/// Proactive WHOOP-style Health Monitor physiological alert when 2+ overnight vitals deviate negatively simultaneously.
struct HealthMonitorPhysiologicalAlert: Equatable {
    let flaggedVitals: [String]
    let count: Int
    let isCritical: Bool
    let strainReductionPct: Int
    let headline: String
    let advice: String
}

/// WHOOP Healthspan-style Pace of Aging multiplier (0.3x ... 2.5x; <1.0x = aging slower than chronological pace).
struct PaceOfAgingSnapshot: Equatable {
    let multiplier: Double
    let statusLabel: String
    let deltaVsPrior30d: Double?
    let explanation: String
}

/// WHOOP Sleep Coach 3-mode target selector for tonight's sleep plan.
enum SleepCoachMode: Int, CaseIterable, Identifiable {
    case peak = 100
    case perform = 85
    case getBy = 70

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .peak: return "Rendir"
        case .perform: return "Mantener"
        case .getBy: return "Mínimo"
        }
    }

    var badgeText: String { "\(rawValue)%" }

    var subtitle: String {
        switch self {
        case .peak: return "Máxima recuperación y rendimiento mañana"
        case .perform: return "Equilibrio sostenible para tu rutina activa"
        case .getBy: return "Mínimo funcional para días muy ajustados"
        }
    }
}

struct TimedBiometricPoint: Codable, Equatable, Hashable, Sendable {
    let minuteOfDay: Int // 0...1439
    let value: Double
    var epochSec: Int64? = nil
    var isWorkout: Bool? = nil
}

/// Visual & physiological summary of a single workout session overlaid onto 24h Stress & Energy Bank timelines.
struct TimelineWorkoutOverlay: Identifiable, Equatable {
    let id: String
    let workout: EffortEventItem
    let title: String
    let timeRange: String
    let sfSymbol: String
    let rangeMinutes: ClosedRange<Int> // 0...1439
    let durationMin: Int
    let strainPct: Int
    let energyDeltaPct: Int?     // negative e.g. -16 when energy dropped during the workout
    let avgWorkoutStress: Int?   // 1...99 mean physiological stress during workout
    let peakWorkoutStress: Int?  // 1...99 peak physiological stress during workout
}

enum SleepStageKind: String, Codable, Hashable {
    case awake, rem, core, deep
}

struct SleepStageBlock: Identifiable, Codable, Equatable, Hashable {
    let id: String
    let stage: SleepStageKind
    let startEpochSec: Int64
    let endEpochSec: Int64

    var durationSec: Int64 { max(endEpochSec - startEpochSec, 0) }
}

struct SleepSessionDetail: Codable, Equatable {
    var startEpochSec: Int64? = nil
    var endEpochSec: Int64? = nil
    var startTimeLabel: String? = nil
    var endTimeLabel: String? = nil
    var startDateTimeLabel: String? = nil
    var sourceName: String? = nil
    var awakeSeconds: Int? = nil
    var remSeconds: Int? = nil
    var coreSeconds: Int? = nil
    var deepSeconds: Int? = nil
    var latencyMinutes: Int? = nil
    var lightsOutEpochSec: Int64? = nil
    var lightsOutTimeLabel: String? = nil
    var asleepStartTimeLabel: String? = nil
    var latencySourceLabel: String? = nil
    var efficiencyPct: Int? = nil
    var hrDipPct: Double? = nil
    var continuityPct: Int? = nil
    var stages: [SleepStageBlock] = []
    var sleepHrSamples: [TimedBiometricPoint] = []
    var sleepHrvSamples: [TimedBiometricPoint] = []
    var sleepRespSamples: [TimedBiometricPoint] = []
    var sleepSpo2Samples: [TimedBiometricPoint] = []
    var recoverySlopeBpmPerHour: Double? = nil
    var nadirMinuteOfDay: Int? = nil
    var isWhoopEstimatedStaging: Bool? = nil
    /// Explicit per-vital sensor provenance shown in `SleepSessionDetailScreen` (optional, backward-compatible).
    var sleepHrSourceLabel: String? = nil
    var sleepHrvSourceLabel: String? = nil
    var sleepRespSourceLabel: String? = nil
    var sleepSpo2SourceLabel: String? = nil
    /// Preserved Apple Watch HR & HRV overnight curves when WHOOP owns the primary sleep HR/HRV charts
    /// so the user can optionally toggle an overlay comparison in `SleepSessionDetailScreen`.
    var watchComparisonHrSamples: [TimedBiometricPoint]? = nil
    var watchComparisonHrvSamples: [TimedBiometricPoint]? = nil
    /// Number of distinct nocturnal bright-light interruptions detected by WHOOP 4.0 ambient sensor during sleep.
    var nocturnalLightSpikesCount: Int? = nil
}

// MARK: - Coach AI Engine Selection (Gemini Cloud / Hybrid / Apple Intelligence On-Device / Sin IA)

enum CoachAIEngine: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case gemini = "gemini"
    case hybrid = "hybrid"
    case appleIntelligence = "apple_intelligence"
    case disabled = "disabled"

    var id: String { rawValue }

    /// Engines exposed in the current distribution channel (App Store: strictly Apple Intelligence & Disabled — zero Gemini!).
    nonisolated static var availableCases: [CoachAIEngine] {
        AppDistributionChannel.supportsCloudGemini
            ? allCases
            : [.appleIntelligence, .disabled]
    }

    nonisolated static var defaultForCurrentBuild: CoachAIEngine {
        AppDistributionChannel.supportsCloudGemini ? .gemini : .appleIntelligence
    }

    nonisolated var resolvedForCurrentBuild: CoachAIEngine {
        if !AppDistributionChannel.supportsCloudGemini && (self == .gemini || self == .hybrid) {
            return .appleIntelligence
        }
        return self
    }

    var shortTitle: String {
        switch self {
        case .gemini: return "Gemini"
        case .hybrid: return "Híbrido"
        case .appleIntelligence: return "Apple Int."
        case .disabled: return "Sin IA"
        }
    }

    var fullTitle: String {
        switch self {
        case .gemini: return "Gemini (Nube)"
        case .hybrid: return "Híbrido (Apple Int. + Gemini)"
        case .appleIntelligence: return "Apple Intelligence (En tu iPhone)"
        case .disabled: return "Sin IA (Modo puro de métricas)"
        }
    }

    var subtitle: String {
        switch self {
        case .gemini:
            return "Máxima capacidad de razonamiento, fotos en el chat, escáner visual de comidas, analíticas y contexto completo."
        case .hybrid:
            return "Apple Intelligence local y privado para chat diario, cápsulas y resumen semanal; Gemini automático cuando subes fotos o pides análisis profundos."
        case .appleIntelligence:
            return "100 % en tu iPhone (iOS 26+), gratis, offline y privacidad total: chat, coaching, analíticas OCR, etiquetas de comida, fuerza y voz sin enviar datos a la nube."
        case .disabled:
            return "Oculta por completo el Coach IA, las tarjetas de consejos y cualquier rastro o botón de IA en toda la app. Cero llamadas de IA."
        }
    }

    var icon: String {
        switch self {
        case .gemini: return "sparkles"
        case .hybrid: return "brain.head.profile"
        case .appleIntelligence: return "cpu.fill"
        case .disabled: return "eye.slash.fill"
        }
    }

    var usesAppleIntelligence: Bool {
        self == .appleIntelligence || self == .hybrid || (!AppDistributionChannel.supportsCloudGemini && self != .disabled)
    }

    var allowsCloudGemini: Bool {
        AppDistributionChannel.supportsCloudGemini && (self == .gemini || self == .hybrid)
    }
}

enum AppleIntelligenceAvailabilityStatus: Equatable, Sendable {
    case available
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady
    case requiresIOS26OrSDK
    case unavailableOther(String)

    var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    var badgeText: String {
        switch self {
        case .available: return "Disponible en este iPhone"
        case .deviceNotEligible: return "iPhone no compatible (requiere 15 Pro o posterior)"
        case .appleIntelligenceNotEnabled: return "Desactivado en Ajustes de iOS"
        case .modelNotReady: return "Descargando modelo en iOS…"
        case .requiresIOS26OrSDK: return "Requiere iOS 26 con Apple Intelligence"
        case .unavailableOther(let msg): return msg
        }
    }
}

struct CustomJournalHabit: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var emoji: String
    var title: String
    var isNightHabit: Bool
}

struct SmartNotificationSettings: Codable, Equatable, Hashable {
    var journalReminderEnabled: Bool = false
    var journalReminderHour: Int = 22
    var journalReminderMinute: Int = 0
    var bedtimeReminderEnabled: Bool = false
    var bedtimeLeadMinutes: Int = 30
    var smartAlarmHour: Int = 7
    var smartAlarmMinute: Int = 30
    var smartAlarmWindowMinutes: Int = 20
    var smartAlarmMode: WatchSmartAlarmMode = .lightSleep
    var smartAlarmHapticProfile: WatchSmartAlarmHapticProfile = .gentleRamp
    var smartAlarmWeekdays: [Int] = []
    var smartAlarmSnoozeMinutes: Int = 5
    var smartAlarmBackupSoundEnabled: Bool = true
    var helioSmartAlarmEnabled: Bool = true
    var smartAlarmWatchArmedTargetEpoch: Double? = nil
    var smartAlarmWatchArmedWindowStartEpoch: Double? = nil
    var smartAlarmWatchArmedConfigSignature: String? = nil
    var smartAlarmWakeHistory: [WatchSmartAlarmWakeRecord] = []
    /// Explicit "Lights Out / Getting into bed" timestamps keyed by wake-up date (`yyyy-MM-dd`)
    /// so we calculate exact Time to Fall Asleep (`asleepStart - lightsOut`) even when iOS 18 omits `inBed`!
    var bedtimeLightsOutEpochByWakeDate: [String: Double] = [:]
    /// M1: Multi-sensor automatic nap detection + interactive push notifications (backward-compatible defaults).
    var autoNapDetectionEnabled: Bool = true
    var napDetectionNotificationEnabled: Bool = true
    var requireNapConfirmation: Bool = true
    /// Opt-in WHOOP-only automatic workout detection (`wh_ble_wk_*`). Disabled by default so users who
    /// record workouts on Apple Watch or Improving VBT never get phantom workouts from WHOOP background HR.
    var autoWhoopWorkoutDetectionEnabled: Bool = false
    /// Automatic Helio Strap direct BLE workout detection (`helio_ble_wk_*`). Enabled by default for Helio Direct Mode users.
    var autoHelioWorkoutDetectionEnabled: Bool = true
    /// Personalized local notification right after a workout finishes (Apple Watch, HealthKit or WHOOP).
    var workoutFinishedNotificationEnabled: Bool = true
    var notifiedWorkoutIds: [String] = []
    var notifiedWorkoutTimeSignatures: [String] = []

    enum CodingKeys: String, CodingKey {
        case journalReminderEnabled, journalReminderHour, journalReminderMinute
        case bedtimeReminderEnabled, bedtimeLeadMinutes
        case smartAlarmHour, smartAlarmMinute, smartAlarmWindowMinutes
        case smartAlarmMode, smartAlarmHapticProfile, smartAlarmWeekdays
        case smartAlarmSnoozeMinutes, smartAlarmBackupSoundEnabled, helioSmartAlarmEnabled
        case smartAlarmWatchArmedTargetEpoch, smartAlarmWatchArmedWindowStartEpoch
        case smartAlarmWatchArmedConfigSignature, smartAlarmWakeHistory
        case bedtimeLightsOutEpochByWakeDate
        case autoNapDetectionEnabled, napDetectionNotificationEnabled, requireNapConfirmation
        case autoWhoopWorkoutDetectionEnabled, autoHelioWorkoutDetectionEnabled
        case workoutFinishedNotificationEnabled, notifiedWorkoutIds, notifiedWorkoutTimeSignatures
    }

    init(
        journalReminderEnabled: Bool = false,
        journalReminderHour: Int = 22,
        journalReminderMinute: Int = 0,
        bedtimeReminderEnabled: Bool = false,
        bedtimeLeadMinutes: Int = 30,
        smartAlarmHour: Int = 7,
        smartAlarmMinute: Int = 30,
        smartAlarmWindowMinutes: Int = 20,
        smartAlarmMode: WatchSmartAlarmMode = .lightSleep,
        smartAlarmHapticProfile: WatchSmartAlarmHapticProfile = .gentleRamp,
        smartAlarmWeekdays: [Int] = [],
        smartAlarmSnoozeMinutes: Int = 5,
        smartAlarmBackupSoundEnabled: Bool = true,
        helioSmartAlarmEnabled: Bool = true,
        smartAlarmWatchArmedTargetEpoch: Double? = nil,
        smartAlarmWatchArmedWindowStartEpoch: Double? = nil,
        smartAlarmWatchArmedConfigSignature: String? = nil,
        smartAlarmWakeHistory: [WatchSmartAlarmWakeRecord] = [],
        bedtimeLightsOutEpochByWakeDate: [String: Double] = [:],
        autoNapDetectionEnabled: Bool = true,
        napDetectionNotificationEnabled: Bool = true,
        requireNapConfirmation: Bool = true,
        autoWhoopWorkoutDetectionEnabled: Bool = false,
        autoHelioWorkoutDetectionEnabled: Bool = true,
        workoutFinishedNotificationEnabled: Bool = true,
        notifiedWorkoutIds: [String] = [],
        notifiedWorkoutTimeSignatures: [String] = []
    ) {
        self.journalReminderEnabled = journalReminderEnabled
        self.journalReminderHour = journalReminderHour
        self.journalReminderMinute = journalReminderMinute
        self.bedtimeReminderEnabled = bedtimeReminderEnabled
        self.bedtimeLeadMinutes = bedtimeLeadMinutes
        self.smartAlarmHour = smartAlarmHour
        self.smartAlarmMinute = smartAlarmMinute
        self.smartAlarmWindowMinutes = smartAlarmWindowMinutes
        self.smartAlarmMode = smartAlarmMode
        self.smartAlarmHapticProfile = smartAlarmHapticProfile
        self.smartAlarmWeekdays = smartAlarmWeekdays
        self.smartAlarmSnoozeMinutes = smartAlarmSnoozeMinutes
        self.smartAlarmBackupSoundEnabled = smartAlarmBackupSoundEnabled
        self.helioSmartAlarmEnabled = helioSmartAlarmEnabled
        self.smartAlarmWatchArmedTargetEpoch = smartAlarmWatchArmedTargetEpoch
        self.smartAlarmWatchArmedWindowStartEpoch = smartAlarmWatchArmedWindowStartEpoch
        self.smartAlarmWatchArmedConfigSignature = smartAlarmWatchArmedConfigSignature
        self.smartAlarmWakeHistory = smartAlarmWakeHistory
        self.bedtimeLightsOutEpochByWakeDate = bedtimeLightsOutEpochByWakeDate
        self.autoNapDetectionEnabled = autoNapDetectionEnabled
        self.napDetectionNotificationEnabled = napDetectionNotificationEnabled
        self.requireNapConfirmation = requireNapConfirmation
        self.autoWhoopWorkoutDetectionEnabled = autoWhoopWorkoutDetectionEnabled
        self.autoHelioWorkoutDetectionEnabled = autoHelioWorkoutDetectionEnabled
        self.workoutFinishedNotificationEnabled = workoutFinishedNotificationEnabled
        self.notifiedWorkoutIds = notifiedWorkoutIds
        self.notifiedWorkoutTimeSignatures = notifiedWorkoutTimeSignatures
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        journalReminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .journalReminderEnabled) ?? false
        journalReminderHour = try c.decodeIfPresent(Int.self, forKey: .journalReminderHour) ?? 22
        journalReminderMinute = try c.decodeIfPresent(Int.self, forKey: .journalReminderMinute) ?? 0
        bedtimeReminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .bedtimeReminderEnabled) ?? false
        bedtimeLeadMinutes = try c.decodeIfPresent(Int.self, forKey: .bedtimeLeadMinutes) ?? 30
        smartAlarmHour = try c.decodeIfPresent(Int.self, forKey: .smartAlarmHour) ?? 7
        smartAlarmMinute = try c.decodeIfPresent(Int.self, forKey: .smartAlarmMinute) ?? 30
        smartAlarmWindowMinutes = try c.decodeIfPresent(Int.self, forKey: .smartAlarmWindowMinutes) ?? 20
        smartAlarmMode = try c.decodeIfPresent(WatchSmartAlarmMode.self, forKey: .smartAlarmMode) ?? .lightSleep
        smartAlarmHapticProfile = try c.decodeIfPresent(WatchSmartAlarmHapticProfile.self, forKey: .smartAlarmHapticProfile) ?? .gentleRamp
        smartAlarmWeekdays = try c.decodeIfPresent([Int].self, forKey: .smartAlarmWeekdays) ?? []
        smartAlarmSnoozeMinutes = try c.decodeIfPresent(Int.self, forKey: .smartAlarmSnoozeMinutes) ?? 5
        smartAlarmBackupSoundEnabled = try c.decodeIfPresent(Bool.self, forKey: .smartAlarmBackupSoundEnabled) ?? true
        helioSmartAlarmEnabled = try c.decodeIfPresent(Bool.self, forKey: .helioSmartAlarmEnabled) ?? true
        smartAlarmWatchArmedTargetEpoch = try c.decodeIfPresent(Double.self, forKey: .smartAlarmWatchArmedTargetEpoch)
        smartAlarmWatchArmedWindowStartEpoch = try c.decodeIfPresent(Double.self, forKey: .smartAlarmWatchArmedWindowStartEpoch)
        smartAlarmWatchArmedConfigSignature = try c.decodeIfPresent(String.self, forKey: .smartAlarmWatchArmedConfigSignature)
        smartAlarmWakeHistory = try c.decodeIfPresent([WatchSmartAlarmWakeRecord].self, forKey: .smartAlarmWakeHistory) ?? []
        bedtimeLightsOutEpochByWakeDate = try c.decodeIfPresent([String: Double].self, forKey: .bedtimeLightsOutEpochByWakeDate) ?? [:]
        autoNapDetectionEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoNapDetectionEnabled) ?? true
        napDetectionNotificationEnabled = try c.decodeIfPresent(Bool.self, forKey: .napDetectionNotificationEnabled) ?? true
        requireNapConfirmation = try c.decodeIfPresent(Bool.self, forKey: .requireNapConfirmation) ?? true
        autoWhoopWorkoutDetectionEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoWhoopWorkoutDetectionEnabled) ?? false
        autoHelioWorkoutDetectionEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoHelioWorkoutDetectionEnabled) ?? true
        workoutFinishedNotificationEnabled = try c.decodeIfPresent(Bool.self, forKey: .workoutFinishedNotificationEnabled) ?? true
        notifiedWorkoutIds = try c.decodeIfPresent([String].self, forKey: .notifiedWorkoutIds) ?? []
        notifiedWorkoutTimeSignatures = try c.decodeIfPresent([String].self, forKey: .notifiedWorkoutTimeSignatures) ?? []
    }

    func toWatchConfig(enabled: Bool, sleepNeedMinutes: Int) -> WatchSmartAlarmConfig {
        WatchSmartAlarmConfig(
            enabled: enabled,
            targetHour: smartAlarmHour,
            targetMinute: smartAlarmMinute,
            windowMinutes: min(max(smartAlarmWindowMinutes, 0), 30),
            mode: smartAlarmMode,
            hapticProfile: smartAlarmHapticProfile,
            weekdays: smartAlarmWeekdays,
            snoozeMinutes: smartAlarmSnoozeMinutes,
            sleepNeedMinutes: sleepNeedMinutes,
            backupSoundEnabled: smartAlarmBackupSoundEnabled
        )
    }
}

struct DeletedWorkoutExclusion: Codable, Equatable, Hashable, Sendable {
    let id: String
    let dateIso: String
    var startEpochSec: Int64? = nil
    var endEpochSec: Int64? = nil
    var kcal: Int = 0
    var hrZoneSeconds6: [Int]? = nil // [Z0, Z1, Z2, Z3, Z4, Z5]
    var hrZoneMinutes6: [Int]? = nil // [Z0, Z1, Z2, Z3, Z4, Z5]

    var resolvedZoneMinutes6: [Int] {
        if let sec = hrZoneSeconds6, sec.count == 6, sec.reduce(0, +) > 0 {
            return sec.map { Int((Double(max($0, 0)) / 60.0).rounded()) }
        }
        if let min6 = hrZoneMinutes6, min6.count == 6 {
            return min6.map { max($0, 0) }
        }
        return [0, 0, 0, 0, 0, 0]
    }

    var epochSpan: ClosedRange<Int64>? {
        guard let s = startEpochSec, let e = endEpochSec, e > s else { return nil }
        return s...e
    }
}

struct CoachAppSettingsSnapshot: Codable, Equatable, Hashable {
    var isDarkMode: Bool
    var visibleTabs: [MainTab]
    var homeLayout: HomeLayoutPreferences
    var userProfile: UserPhysiologyProfile
    var globalGoalMode: GlobalGoalMode
    var sleepGoalPct: Int
    var autoDeloadModeActive: Bool
    var dynamicStrainNutritionEnabled: Bool
    var customNutritionGoals: CustomNutritionGoals
    var coachPersonalityTone: CoachPersonalityTone
    var coachDetailLevel: CoachDetailLevel
    var coachAIEngine: CoachAIEngine
    var coachAutoMemoryMode: CoachAutoMemoryMode
    var voiceReadoutAutoEnabled: Bool
    var redactPIIFromAI: Bool
    var hideAiMessages: Bool? = nil
    var dualSensorFusionMode: DualSensorFusionMode
    var autoSensorModeSwitchingEnabled: Bool
    var hrvCalculationMethod: HRVCalculationMethod
    var useMindfulMorningHrv: Bool
    var whoopWearPlacementMode: WhoopWearPlacementMode
    var whoopBroadcastHrEnabled: Bool
    var whoopFirmwareAlarmSyncEnabled: Bool
    var whoopWorkoutHapticsEnabled: Bool
    var whoopCircadianDlmoHapticEnabled: Bool
    var smartAlarmEnabled: Bool
    var notificationSettings: SmartNotificationSettings
    var hiddenJournalHabitIds: [String]
    var enabledExtraJournalHabitIds: [String]? = nil
    var weatherCityName: String
    var calendarSyncEnabled: Bool
    var calendarPrivacyMode: CalendarPrivacyMode
    var calendarAllowCoachWrites: Bool
    var cycleTrackingSettings: CycleTrackingSettings
}

enum CoachUndoPayload: Codable, Equatable, Hashable {
    case deleteMeal(mealId: String, dateIso: String)
    case restoreMeal(meal: NutritionMealItem, dateIso: String, removeFromDateIso: String?)
    case restoreNutrientDay(dateIso: String, previousGlasses: Int?, previousManualMap: [String: Double]?)
    case restoreNutritionGoals(goals: CustomNutritionGoals)
    case restoreJournalHabit(dateIso: String, habitId: String, previousState: JournalCheckState?, previousTime: String?)
    case restoreJournalNoteAndMood(dateIso: String, previousNote: String?, previousMood: Int?)
    case deleteCustomHabit(habitId: String)
    case deleteWorkout(workoutId: String, dateIso: String)
    case restoreWorkout(workout: EffortEventItem, dateIso: String)
    case restoreDeletedWorkout(workout: EffortEventItem, dateIso: String, exclusion: DeletedWorkoutExclusion?, previousStrengthLogs: [StrengthLoggedSet])
    case restoreEditedWorkout(previousWorkout: EffortEventItem, previousDateIso: String, movedToDateIso: String?, previousStrengthLogs: [StrengthLoggedSet])
    case restoreBodyMeasurement(dateIso: String, prevWeight: Double?, prevFat: Double?, prevLean: Double?, prevSys: Int?, prevDia: Int?)
    case deleteRoutine(routineId: String)
    case restoreRoutine(routine: WorkoutRoutineTemplate)
    case deleteCoachMemory(note: String)
    case restoreCoachMemories(notes: [String])
    case restoreCoachMemoryRecords(records: [CoachMemoryRecord], legacyNotes: [String])
    case restoreGoalAndSleepMode(goalMode: GlobalGoalMode, sleepGoalPct: Int, autoDeload: Bool? = nil)
    case restoreGoalEventPlan(previous: GoalEventPlan?)
    case deleteCalendarEvent(eventId: String, title: String)
    case restoreAppSettings(snapshot: CoachAppSettingsSnapshot)
}

struct CoachSuggestedMealOption: Identifiable, Codable, Equatable, Hashable {
    let id: String
    let title: String
    let emoji: String
    let description: String
    let kcal: Int
    let proteinG: Int
    let carbsG: Int
    let fatG: Int
    let fiberG: Double
    let qualityScore: Int
    var isLogged: Bool = false
    var loggedMealId: String? = nil
    var loggedDateIso: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, emoji, description, kcal, proteinG, carbsG, fatG, fiberG, qualityScore, isLogged, loggedMealId, loggedDateIso
    }

    init(
        id: String,
        title: String,
        emoji: String,
        description: String,
        kcal: Int,
        proteinG: Int,
        carbsG: Int,
        fatG: Int,
        fiberG: Double,
        qualityScore: Int,
        isLogged: Bool = false,
        loggedMealId: String? = nil,
        loggedDateIso: String? = nil
    ) {
        self.id = id
        self.title = title
        self.emoji = emoji
        self.description = description
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
        self.qualityScore = qualityScore
        self.isLogged = isLogged
        self.loggedMealId = loggedMealId
        self.loggedDateIso = loggedDateIso
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? "🍽️"
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        kcal = try c.decodeIfPresent(Int.self, forKey: .kcal) ?? 0
        proteinG = try c.decodeIfPresent(Int.self, forKey: .proteinG) ?? 0
        carbsG = try c.decodeIfPresent(Int.self, forKey: .carbsG) ?? 0
        fatG = try c.decodeIfPresent(Int.self, forKey: .fatG) ?? 0
        fiberG = try c.decodeIfPresent(Double.self, forKey: .fiberG) ?? 0
        qualityScore = try c.decodeIfPresent(Int.self, forKey: .qualityScore) ?? 85
        isLogged = try c.decodeIfPresent(Bool.self, forKey: .isLogged) ?? false
        loggedMealId = try c.decodeIfPresent(String.self, forKey: .loggedMealId)
        loggedDateIso = try c.decodeIfPresent(String.self, forKey: .loggedDateIso)
    }
}

struct CoachAppliedAction: Identifiable, Codable, Equatable, Hashable {
    let id: String
    let icon: String
    let badgeColorHex: UInt64
    let title: String
    let detail: String
    var isUndone: Bool = false
    var undoPayload: CoachUndoPayload? = nil
    var launchedRoutineId: String? = nil
    var openedWorkoutId: String? = nil
    var openedWorkoutDateIso: String? = nil
    var suggestedMeals: [CoachSuggestedMealOption] = []
    var simulationResult: WhatIfSimulationResult? = nil

    enum CodingKeys: String, CodingKey {
        case id, icon, badgeColorHex, title, detail, isUndone, undoPayload, launchedRoutineId, openedWorkoutId, openedWorkoutDateIso, suggestedMeals, simulationResult
    }

    init(
        id: String,
        icon: String,
        badgeColorHex: UInt64,
        title: String,
        detail: String,
        isUndone: Bool = false,
        undoPayload: CoachUndoPayload? = nil,
        launchedRoutineId: String? = nil,
        openedWorkoutId: String? = nil,
        openedWorkoutDateIso: String? = nil,
        suggestedMeals: [CoachSuggestedMealOption] = [],
        simulationResult: WhatIfSimulationResult? = nil
    ) {
        self.id = id
        self.icon = icon
        self.badgeColorHex = badgeColorHex
        self.title = title
        self.detail = detail
        self.isUndone = isUndone
        self.undoPayload = undoPayload
        self.launchedRoutineId = launchedRoutineId
        self.openedWorkoutId = openedWorkoutId
        self.openedWorkoutDateIso = openedWorkoutDateIso
        self.suggestedMeals = suggestedMeals
        self.simulationResult = simulationResult
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        icon = try c.decode(String.self, forKey: .icon)
        badgeColorHex = try c.decode(UInt64.self, forKey: .badgeColorHex)
        title = try c.decode(String.self, forKey: .title)
        detail = try c.decode(String.self, forKey: .detail)
        isUndone = try c.decodeIfPresent(Bool.self, forKey: .isUndone) ?? false
        undoPayload = try c.decodeIfPresent(CoachUndoPayload.self, forKey: .undoPayload)
        launchedRoutineId = try c.decodeIfPresent(String.self, forKey: .launchedRoutineId)
        openedWorkoutId = try c.decodeIfPresent(String.self, forKey: .openedWorkoutId)
        openedWorkoutDateIso = try c.decodeIfPresent(String.self, forKey: .openedWorkoutDateIso)
        suggestedMeals = try c.decodeIfPresent([CoachSuggestedMealOption].self, forKey: .suggestedMeals) ?? []
        simulationResult = try c.decodeIfPresent(WhatIfSimulationResult.self, forKey: .simulationResult)
    }
}

struct CoachChatMessage: Identifiable, Codable, Hashable {
    let id: String
    let isUser: Bool
    var verdictTitle: String? = nil
    var text: String
    var bullets: [String] = []
    let timestampLabel: String
    let isSuggestionChip: Bool
    var modelUsed: String? = nil
    var attachedPhotoFilename: String? = nil
    var appliedActions: [CoachAppliedAction] = []
    var followUpChips: [String] = []
    var memoryEvents: [CoachMemoryChatEvent] = []
    var isStreaming: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, isUser, verdictTitle, text, bullets, timestampLabel, isSuggestionChip, modelUsed, attachedPhotoFilename, appliedActions, followUpChips, memoryEvents
    }

    init(
        id: String,
        isUser: Bool,
        verdictTitle: String? = nil,
        text: String,
        bullets: [String] = [],
        timestampLabel: String,
        isSuggestionChip: Bool,
        modelUsed: String? = nil,
        attachedPhotoFilename: String? = nil,
        appliedActions: [CoachAppliedAction] = [],
        followUpChips: [String] = [],
        memoryEvents: [CoachMemoryChatEvent] = [],
        isStreaming: Bool = false
    ) {
        self.id = id
        self.isUser = isUser
        self.verdictTitle = verdictTitle
        self.text = text
        self.bullets = bullets
        self.timestampLabel = timestampLabel
        self.isSuggestionChip = isSuggestionChip
        self.modelUsed = modelUsed
        self.attachedPhotoFilename = attachedPhotoFilename
        self.appliedActions = appliedActions
        self.followUpChips = followUpChips
        self.memoryEvents = memoryEvents
        self.isStreaming = isStreaming
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        isUser = try c.decode(Bool.self, forKey: .isUser)
        verdictTitle = try c.decodeIfPresent(String.self, forKey: .verdictTitle)
        text = try c.decode(String.self, forKey: .text)
        bullets = try c.decodeIfPresent([String].self, forKey: .bullets) ?? []
        timestampLabel = try c.decode(String.self, forKey: .timestampLabel)
        isSuggestionChip = try c.decodeIfPresent(Bool.self, forKey: .isSuggestionChip) ?? false
        modelUsed = try c.decodeIfPresent(String.self, forKey: .modelUsed)
        attachedPhotoFilename = try c.decodeIfPresent(String.self, forKey: .attachedPhotoFilename)
        appliedActions = try c.decodeIfPresent([CoachAppliedAction].self, forKey: .appliedActions) ?? []
        followUpChips = try c.decodeIfPresent([String].self, forKey: .followUpChips) ?? []
        memoryEvents = try c.decodeIfPresent([CoachMemoryChatEvent].self, forKey: .memoryEvents) ?? []
        isStreaming = false
    }
}

struct CoachChatThread: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var title: String
    var dateIso: String
    var updatedAtLabel: String
    var messages: [CoachChatMessage]
}

struct CoachDynamicSuggestion: Identifiable, Equatable {
    let id: String
    let icon: String
    let title: String
    let subtitle: String
    let prompt: String
}

struct MetricFloatingAiInsight: Equatable {
    let shortPillText: String
    let expandedHeadline: String
    let shortExpandedMessage: String
    let expandedMessage: String
    let structureIndex: Int
    let variationSeed: Int
}

/// Published Morton, Fitz-Clarke & Banister (1990) TRIMP coefficients paired together so the sex-specific
/// exponential weight `b` and leading multiplier `scale` can never be mixed across sexes:
/// - Men: `0.64 · e^(1.92 · x)`
/// - Women: `0.86 · e^(1.67 · x)`
/// - Non-binary / unspecified: midpoint `0.75 · e^(1.795 · x)`
struct BanisterCoefficients: Equatable, Hashable, Sendable {
    let scale: Double
    let b: Double

    static let male = BanisterCoefficients(scale: 0.64, b: 1.92)
    static let female = BanisterCoefficients(scale: 0.86, b: 1.67)
    static let neutral = BanisterCoefficients(scale: 0.75, b: 1.795)

    /// Deterministic pairing from an exponent `b` so call sites passing `banisterB` automatically
    /// obtain the matching published leading scale (0.64 for men 1.92, 0.86 for women 1.67).
    static func forExponent(_ b: Double) -> BanisterCoefficients {
        if b <= 1.72 { return .female }
        if b >= 1.88 { return .male }
        let t = min(max((b - 1.67) / (1.92 - 1.67), 0.0), 1.0)
        return BanisterCoefficients(scale: 0.86 - t * (0.86 - 0.64), b: b)
    }
}

enum BiologicalSexOption: String, CaseIterable, Codable {
    case male = "Hombre"
    case female = "Mujer"
    case nonBinary = "No binario"

    var banisterCoefficients: BanisterCoefficients {
        switch self {
        case .male: return .male
        case .female: return .female
        case .nonBinary: return .neutral
        }
    }

    var banisterScale: Double { banisterCoefficients.scale }
    var banisterB: Double { banisterCoefficients.b }
}

struct UserPhysiologyProfile: Codable, Equatable, Hashable {
    var userName: String = ""
    var lastName: String = ""
    var birthDateIso: String? = nil // yyyy-MM-dd
    var ageYears: Double = 24.0
    var sex: BiologicalSexOption = .male
    var weightKg: Double = 70.0
    var heightCm: Double = 176.0
    var bodyFatPct: Double? = nil
    var restingHrCalibrationBpm: Double? = nil
    var hrvCalibrationMs: Double? = nil
    var profilePhotoPath: String? = nil
    var profileSetupVersion: Int = 0
    var onboardingCompleted: Bool = false

    private static let isoBirthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let displayBirthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = AppFormatters.esLocale
        f.dateFormat = "d MMM yyyy"
        return f
    }()

    init(
        userName: String = "",
        lastName: String = "",
        birthDateIso: String? = nil,
        ageYears: Double = 24.0,
        sex: BiologicalSexOption = .male,
        weightKg: Double = 70.0,
        heightCm: Double = 176.0,
        bodyFatPct: Double? = nil,
        restingHrCalibrationBpm: Double? = nil,
        hrvCalibrationMs: Double? = nil,
        profilePhotoPath: String? = nil,
        profileSetupVersion: Int = 0,
        onboardingCompleted: Bool = false
    ) {
        self.userName = userName
        self.lastName = lastName
        self.birthDateIso = birthDateIso
        self.ageYears = ageYears
        self.sex = sex
        self.weightKg = weightKg
        self.heightCm = heightCm
        self.bodyFatPct = bodyFatPct
        self.restingHrCalibrationBpm = restingHrCalibrationBpm
        self.hrvCalibrationMs = hrvCalibrationMs
        self.profilePhotoPath = profilePhotoPath
        self.profileSetupVersion = profileSetupVersion
        self.onboardingCompleted = onboardingCompleted
    }

    enum CodingKeys: String, CodingKey {
        case userName, lastName, birthDateIso, ageYears, sex, weightKg, heightCm, bodyFatPct
        case restingHrCalibrationBpm, hrvCalibrationMs, profilePhotoPath, profileSetupVersion, onboardingCompleted
    }

    /// Backward-compatible decoder so existing saved snapshots migrate cleanly without losing history.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userName = try c.decodeIfPresent(String.self, forKey: .userName) ?? ""
        lastName = try c.decodeIfPresent(String.self, forKey: .lastName) ?? ""
        birthDateIso = try c.decodeIfPresent(String.self, forKey: .birthDateIso)
        ageYears = try c.decodeIfPresent(Double.self, forKey: .ageYears) ?? 24.0
        sex = try c.decodeIfPresent(BiologicalSexOption.self, forKey: .sex) ?? .male
        weightKg = try c.decodeIfPresent(Double.self, forKey: .weightKg) ?? 70.0
        heightCm = try c.decodeIfPresent(Double.self, forKey: .heightCm) ?? 176.0
        bodyFatPct = try c.decodeIfPresent(Double.self, forKey: .bodyFatPct)
        restingHrCalibrationBpm = try c.decodeIfPresent(Double.self, forKey: .restingHrCalibrationBpm)
        hrvCalibrationMs = try c.decodeIfPresent(Double.self, forKey: .hrvCalibrationMs)
        profilePhotoPath = try c.decodeIfPresent(String.self, forKey: .profilePhotoPath)
        profileSetupVersion = try c.decodeIfPresent(Int.self, forKey: .profileSetupVersion) ?? 0
        onboardingCompleted = try c.decodeIfPresent(Bool.self, forKey: .onboardingCompleted) ?? false
    }

    /// Dynamically computed chronological age in fractional years from `birthDateIso` (or fallback `ageYears`).
    /// Uses pure thread-safe calendar parsing (zero shared `DateFormatter` data races across `Task.detached`!).
    var effectiveAgeYears: Double {
        guard let iso = birthDateIso, let dt = AppFormatters.parseIsoDay(iso) else {
            return min(max(ageYears, 13.0), 99.0)
        }
        let secs = Date().timeIntervalSince(dt)
        let yrs = secs / (365.2425 * 86_400.0)
        return min(max((yrs * 10.0).rounded() / 10.0, 13.0), 99.0)
    }

    var birthDate: Date {
        if let iso = birthDateIso, let dt = AppFormatters.parseIsoDay(iso) {
            return dt
        }
        let wholeYears = Int(ageYears.rounded())
        return Calendar.current.date(byAdding: .year, value: -max(min(wholeYears, 95), 13), to: Date()) ?? Date()
    }

    mutating func setBirthDate(_ date: Date) {
        let cal = Calendar.current
        let clamped = min(date, cal.date(byAdding: .year, value: -13, to: Date()) ?? date)
        birthDateIso = AppFormatters.isoDayString(from: clamped)
        ageYears = effectiveAgeYears
    }

    var formattedBirthDate: String {
        Self.displayBirthFormatter.string(from: birthDate).replacingOccurrences(of: ".", with: "")
    }

    var fullName: String {
        [userName, lastName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    var displayFirstName: String {
        let first = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        return first.isEmpty ? fullName : first
    }

    var initials: String {
        let first = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let last = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let f = first.first, let l = last.first {
            return "\(String(f).uppercased())\(String(l).uppercased())"
        }
        let parts = fullName.split(whereSeparator: \.isWhitespace)
        if parts.count >= 2, let a = parts[0].first, let b = parts[1].first {
            return "\(String(a).uppercased())\(String(b).uppercased())"
        }
        if !first.isEmpty {
            return String(first.prefix(2)).uppercased()
        }
        return "IM"
    }
}
