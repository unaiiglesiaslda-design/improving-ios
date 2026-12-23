import Foundation
import SwiftUI
import AppleWatchReader

enum MainTab: String, CaseIterable, Codable, Identifiable {
    case hoy = "HOY"
    case diario = "DIARIO"
    case fitness = "FITNESS"
    case biologia = "BIOLOGIA"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hoy: return "Inicio"
        case .diario: return "Diario"
        case .fitness: return "Fitness"
        case .biologia: return "Biología"
        }
    }

    var systemIcon: String {
        switch self {
        case .hoy: return "house.fill"
        case .diario: return "book.fill"
        case .fitness: return "figure.run"
        case .biologia: return "heart.fill"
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
    case heroRings = "Anillos principales"
    case stressEnergy = "Estrés y Energía"
    case mentalPhysicalStress = "Estrés Mental y Físico"
    case healthMonitor = "Monitor de salud"
    case cardioLoad = "Carga cardíaca"
    case nutrition = "Nutrición"
    case weeklyReview = "Resumen semanal"
    case recentActivity = "Actividad reciente"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .heroRings: return "circle.circle.fill"
        case .stressEnergy: return "bolt.heart.fill"
        case .mentalPhysicalStress: return "brain.head.profile"
        case .healthMonitor: return "waveform.path.ecg"
        case .cardioLoad: return "figure.run"
        case .nutrition: return "fork.knife"
        case .weeklyReview: return "calendar.badge.checkmark"
        case .recentActivity: return "flame.fill"
        }
    }

    var subtitle: String {
        switch self {
        case .heroRings: return "Esfuerzo, Recuperación, Sueño y Coaching IA"
        case .stressEnergy: return "Dial de estrés intradía y Batería Corporal"
        case .mentalPhysicalStress: return "Separa estrés mental en reposo de carga física por movimiento"
        case .healthMonitor: return "FR, FCR, VFC, SpO₂, Temperatura y Sueño"
        case .cardioLoad: return "Carga cardiovascular EWMA de los últimos días"
        case .nutrition: return "Alimentos de hoy, puntuación y macros"
        case .weeklyReview: return "Comparativa 7 días + conclusiones de Gemini IA"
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
            if kind == .mentalPhysicalStress, let idx = result.firstIndex(of: .stressEnergy) {
                result.insert(kind, at: idx + 1)
            } else {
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

    enum CodingKeys: String, CodingKey {
        case id, name, trackingMode, sets, muscleBreakdown, aiExplanation, detectedByAI, rawInputNote
    }

    init(
        id: String = UUID().uuidString,
        name: String,
        trackingMode: ExerciseTrackingMode = .reps,
        sets: [WorkoutExerciseSetEntry],
        muscleBreakdown: [MuscleShareEntry],
        aiExplanation: String? = nil,
        detectedByAI: Bool = false,
        rawInputNote: String? = nil
    ) {
        self.id = id
        self.name = name
        self.trackingMode = trackingMode
        self.sets = sets
        self.muscleBreakdown = muscleBreakdown
        self.aiExplanation = aiExplanation
        self.detectedByAI = detectedByAI
        self.rawInputNote = rawInputNote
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
        avgStrideLengthM: Double? = nil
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
    case months6 = 180
    case all = 3650

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .days30: return "30 días"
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

// MARK: - Coach AI Engine Selection (Gemini Cloud / Hybrid / Apple Intelligence On-Device / Sin IA)

enum CoachAIEngine: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case gemini = "gemini"
    case hybrid = "hybrid"
    case appleIntelligence = "apple_intelligence"
    case disabled = "disabled"

    var id: String { rawValue }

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
            return "100 % en tu iPhone (iOS 26+), gratis, offline y privacidad total: ningún dato de salud sale del dispositivo. Solo texto."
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
        self == .appleIntelligence || self == .hybrid
    }

    var allowsCloudGemini: Bool {
        self == .gemini || self == .hybrid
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
    /// Personalized local notification right after a workout finishes (Apple Watch, HealthKit or WHOOP).
    var workoutFinishedNotificationEnabled: Bool = true
    var notifiedWorkoutIds: [String] = []
    var notifiedWorkoutTimeSignatures: [String] = []

    enum CodingKeys: String, CodingKey {
        case journalReminderEnabled, journalReminderHour, journalReminderMinute
        case bedtimeReminderEnabled, bedtimeLeadMinutes
        case smartAlarmHour, smartAlarmMinute, smartAlarmWindowMinutes
        case smartAlarmMode, smartAlarmHapticProfile, smartAlarmWeekdays
        case smartAlarmSnoozeMinutes, smartAlarmBackupSoundEnabled
        case smartAlarmWatchArmedTargetEpoch, smartAlarmWatchArmedWindowStartEpoch
        case smartAlarmWatchArmedConfigSignature, smartAlarmWakeHistory
        case bedtimeLightsOutEpochByWakeDate
        case autoNapDetectionEnabled, napDetectionNotificationEnabled, requireNapConfirmation
        case autoWhoopWorkoutDetectionEnabled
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
        smartAlarmWatchArmedTargetEpoch: Double? = nil,
        smartAlarmWatchArmedWindowStartEpoch: Double? = nil,
        smartAlarmWatchArmedConfigSignature: String? = nil,
        smartAlarmWakeHistory: [WatchSmartAlarmWakeRecord] = [],
        bedtimeLightsOutEpochByWakeDate: [String: Double] = [:],
        autoNapDetectionEnabled: Bool = true,
        napDetectionNotificationEnabled: Bool = true,
        requireNapConfirmation: Bool = true,
        autoWhoopWorkoutDetectionEnabled: Bool = false,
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
        self.smartAlarmWatchArmedTargetEpoch = smartAlarmWatchArmedTargetEpoch
        self.smartAlarmWatchArmedWindowStartEpoch = smartAlarmWatchArmedWindowStartEpoch
        self.smartAlarmWatchArmedConfigSignature = smartAlarmWatchArmedConfigSignature
        self.smartAlarmWakeHistory = smartAlarmWakeHistory
        self.bedtimeLightsOutEpochByWakeDate = bedtimeLightsOutEpochByWakeDate
        self.autoNapDetectionEnabled = autoNapDetectionEnabled
        self.napDetectionNotificationEnabled = napDetectionNotificationEnabled
        self.requireNapConfirmation = requireNapConfirmation
        self.autoWhoopWorkoutDetectionEnabled = autoWhoopWorkoutDetectionEnabled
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
        smartAlarmWatchArmedTargetEpoch = try c.decodeIfPresent(Double.self, forKey: .smartAlarmWatchArmedTargetEpoch)
        smartAlarmWatchArmedWindowStartEpoch = try c.decodeIfPresent(Double.self, forKey: .smartAlarmWatchArmedWindowStartEpoch)
        smartAlarmWatchArmedConfigSignature = try c.decodeIfPresent(String.self, forKey: .smartAlarmWatchArmedConfigSignature)
        smartAlarmWakeHistory = try c.decodeIfPresent([WatchSmartAlarmWakeRecord].self, forKey: .smartAlarmWakeHistory) ?? []
        bedtimeLightsOutEpochByWakeDate = try c.decodeIfPresent([String: Double].self, forKey: .bedtimeLightsOutEpochByWakeDate) ?? [:]
        autoNapDetectionEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoNapDetectionEnabled) ?? true
        napDetectionNotificationEnabled = try c.decodeIfPresent(Bool.self, forKey: .napDetectionNotificationEnabled) ?? true
        requireNapConfirmation = try c.decodeIfPresent(Bool.self, forKey: .requireNapConfirmation) ?? true
        autoWhoopWorkoutDetectionEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoWhoopWorkoutDetectionEnabled) ?? false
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

enum BiologicalSexOption: String, CaseIterable, Codable {
    case male = "Hombre"
    case female = "Mujer"
    case nonBinary = "No binario"

    var banisterB: Double {
        switch self {
        case .male: return 1.92
        case .female: return 1.67
        case .nonBinary: return 1.795
        }
    }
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
        f.locale = Locale(identifier: "es_ES")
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

struct RealBiometricDaySummary: Codable, Equatable, Identifiable {
    var id: String { dateIso }
    let dateIso: String // yyyy-MM-dd
    var liveHrBpm: Int?
    var restingHrBpm: Double?
    var hrvMs: Double?
    var hrvMethodLabel: String?
    var syncDiagnosticLine: String?
    var respRateRpm: Double?
    var wristTempDeltaC: Double?
    var wristTempAbsoluteC: Double?
    var spo2Percent: Double?
    var asleepMinutes: Int?
    var inBedMinutes: Int?
    var deepMinutes: Int?
    var remMinutes: Int?
    var coreMinutes: Int?
    var awakeMinutes: Int?
    var sleepPct: Int?
    var sleepDebtMinutes: Int?
    var sleepNeedMinutes: Int? = nil
    var sleepSession: SleepSessionDetail?
    var strain21: Double?
    var strainPct: Int?
    var recoveryPct: Int?
    var stressScore: Int?
    var energyBankPercent: Int?
    var stepsCount: Int?
    var vo2MaxMlKgMin: Double?
    var hrRecoveryBpm: Double?
    var glucoseMgDl: Int?
    var activeKcal: Int?
    var basalKcal: Int? = nil
    var daylightMinutes: Int?
    var sleepNoiseOver50Db: Bool?
    var bodyWeightKg: Double?
    var bodyFatPct: Double?
    var leanMassKg: Double?
    var systolicBp: Int?
    var diastolicBp: Int?
    var hrZoneMinutes: [Int]
    var hrZone0Minutes: Int? = nil
    var distanceKm: Double? = nil
    var elevationM: Double? = nil
    var avgPowerW: Double? = nil
    var avgCadenceRpm: Double? = nil
    var stressSeries24h: [Double]
    var energySeries24h: [Double]
    var stressSamples5m: [TimedBiometricPoint]
    var energySamples5m: [TimedBiometricPoint]
    var strengthMinutes: Int
    var workouts: [EffortEventItem]
    var hrvSampleCount: Int? = nil
    var detectedNapMinutes: Int? = nil
    var detectedNapSpans: [SleepStageBlock]? = nil
    var sleepPerformancePct: Int? = nil
    /// Dual-sensor fusion provenance (optional, backward-compatible with older persisted snapshots).
    var dualSensorFusionLabel: String? = nil
    var sleepSourceLabel: String? = nil
    var stressSourceLabel: String? = nil
    var hrvSourceDeviceLabel: String? = nil
    /// Preserved Apple Watch / HealthKit HRV & RHR snapshot so switching Dual-Sensor Fusion modes
    /// between `Automática`, `WHOOP`, and `Watch` recomputes instantaneously offline without losing data!
    var watchBaselineHrvMs: Double? = nil
    var watchBaselineHrvLabel: String? = nil
    var watchBaselineHrvSampleCount: Int? = nil
    var watchBaselineRhrBpm: Double? = nil
    /// Cross-device concordance & WHOOP nocturnal coverage diagnostics (optional, backward-compatible).
    var dualSensorConcordanceLabel: String? = nil
    var whoopNightCoveragePct: Int? = nil
    /// Precision Masterplan telemetry (optional, 100% backward-compatible).
    var confidenceTierRaw: String? = nil
    var baevskySiMean: Double? = nil
    var overnightLfHfRatio: Double? = nil
    var parasympatheticSaturationFlag: Bool? = nil
    var daytimeHrP10Bpm: Double? = nil
    /// M1–M3 backward-compatible masterplan fields (all optional via `decodeIfPresent`).
    var napSessions: [NapSessionRecord]? = nil
    var fusionProvenance: DayFusionProvenance? = nil
    var physiologyCalibrationVersion: Int? = nil
    /// Deterministic morning lock sealing overnight HRV/RHR/Sleep once settled so daytime syncs produce 0.0 ms drift.
    var morningLock: MorningBiometricLock? = nil
    /// Compact per-day audit log of legitimate morning HRV lock transitions (max 6 entries).
    var hrvAuditEvents: [HrvAuditEvent]? = nil

    /// Minimum real asleep duration (2 hours) required for a session to qualify as a genuine primary sleep
    /// rather than a short couch doze, sensor glitch, or partial early-night fragment at ~01:00 AM.
    /// Aligns 1:1 with `NightlySleepSession.isPrimary` (`>= 120 min`) and prevents phantom Sleep/Recovery scores.
    static let minimumPrimarySleepMinutes: Int = 120

    /// True strictly when a genuine primary sleep record (>= 120 min asleep or staged Deep/REM/Core) exists for this date.
    /// Never satisfied by `inBed` alone, empty `sleepSession`, short micro-sleeps, or stale `sleepPct` without real sleep!
    var hasRecordedSleep: Bool {
        if let m = asleepMinutes, m >= Self.minimumPrimarySleepMinutes { return true }
        if (deepMinutes ?? 0) + (remMinutes ?? 0) + (coreMinutes ?? 0) >= Self.minimumPrimarySleepMinutes { return true }
        if let s = sleepSession {
            let stagedSec = (s.deepSeconds ?? 0) + (s.remSeconds ?? 0) + (s.coreSeconds ?? 0)
            if stagedSec >= Self.minimumPrimarySleepMinutes * 60 { return true }
        }
        return false
    }

    enum CodingKeys: String, CodingKey {
        case dateIso, liveHrBpm, restingHrBpm, hrvMs, hrvMethodLabel, syncDiagnosticLine
        case respRateRpm, wristTempDeltaC, wristTempAbsoluteC, spo2Percent
        case asleepMinutes, inBedMinutes, deepMinutes, remMinutes, coreMinutes, awakeMinutes
        case sleepPct, sleepDebtMinutes, sleepNeedMinutes, sleepSession
        case strain21, strainPct, recoveryPct, stressScore, energyBankPercent
        case stepsCount, vo2MaxMlKgMin, hrRecoveryBpm, glucoseMgDl, activeKcal, basalKcal
        case daylightMinutes, sleepNoiseOver50Db, bodyWeightKg, bodyFatPct, leanMassKg
        case systolicBp, diastolicBp, hrZoneMinutes, hrZone0Minutes
        case distanceKm, elevationM, avgPowerW, avgCadenceRpm
        case stressSeries24h, energySeries24h, stressSamples5m, energySamples5m
        case strengthMinutes, workouts
        case hrvSampleCount, detectedNapMinutes, detectedNapSpans, sleepPerformancePct
        case dualSensorFusionLabel, sleepSourceLabel, stressSourceLabel, hrvSourceDeviceLabel
        case watchBaselineHrvMs, watchBaselineHrvLabel, watchBaselineHrvSampleCount, watchBaselineRhrBpm
        case dualSensorConcordanceLabel, whoopNightCoveragePct
        case confidenceTierRaw, baevskySiMean, overnightLfHfRatio, parasympatheticSaturationFlag, daytimeHrP10Bpm
        case napSessions, fusionProvenance, physiologyCalibrationVersion
        case morningLock, hrvAuditEvents
    }

    init(
        dateIso: String,
        liveHrBpm: Int? = nil,
        restingHrBpm: Double? = nil,
        hrvMs: Double? = nil,
        hrvMethodLabel: String? = nil,
        syncDiagnosticLine: String? = nil,
        respRateRpm: Double? = nil,
        wristTempDeltaC: Double? = nil,
        wristTempAbsoluteC: Double? = nil,
        spo2Percent: Double? = nil,
        asleepMinutes: Int? = nil,
        inBedMinutes: Int? = nil,
        deepMinutes: Int? = nil,
        remMinutes: Int? = nil,
        coreMinutes: Int? = nil,
        awakeMinutes: Int? = nil,
        sleepPct: Int? = nil,
        sleepDebtMinutes: Int? = nil,
        sleepNeedMinutes: Int? = nil,
        sleepSession: SleepSessionDetail? = nil,
        strain21: Double? = nil,
        strainPct: Int? = nil,
        recoveryPct: Int? = nil,
        stressScore: Int? = nil,
        energyBankPercent: Int? = nil,
        stepsCount: Int? = nil,
        vo2MaxMlKgMin: Double? = nil,
        hrRecoveryBpm: Double? = nil,
        glucoseMgDl: Int? = nil,
        activeKcal: Int? = nil,
        daylightMinutes: Int? = nil,
        sleepNoiseOver50Db: Bool? = nil,
        bodyWeightKg: Double? = nil,
        bodyFatPct: Double? = nil,
        leanMassKg: Double? = nil,
        systolicBp: Int? = nil,
        diastolicBp: Int? = nil,
        hrZoneMinutes: [Int] = [0, 0, 0, 0, 0],
        hrZone0Minutes: Int? = nil,
        distanceKm: Double? = nil,
        elevationM: Double? = nil,
        avgPowerW: Double? = nil,
        avgCadenceRpm: Double? = nil,
        stressSeries24h: [Double] = [],
        energySeries24h: [Double] = [],
        stressSamples5m: [TimedBiometricPoint] = [],
        energySamples5m: [TimedBiometricPoint] = [],
        strengthMinutes: Int = 0,
        workouts: [EffortEventItem] = [],
        hrvSampleCount: Int? = nil,
        detectedNapMinutes: Int? = nil,
        detectedNapSpans: [SleepStageBlock]? = nil,
        sleepPerformancePct: Int? = nil,
        dualSensorFusionLabel: String? = nil,
        sleepSourceLabel: String? = nil,
        stressSourceLabel: String? = nil,
        hrvSourceDeviceLabel: String? = nil,
        watchBaselineHrvMs: Double? = nil,
        watchBaselineHrvLabel: String? = nil,
        watchBaselineHrvSampleCount: Int? = nil,
        watchBaselineRhrBpm: Double? = nil,
        dualSensorConcordanceLabel: String? = nil,
        whoopNightCoveragePct: Int? = nil,
        confidenceTierRaw: String? = nil,
        baevskySiMean: Double? = nil,
        overnightLfHfRatio: Double? = nil,
        parasympatheticSaturationFlag: Bool? = nil,
        daytimeHrP10Bpm: Double? = nil,
        napSessions: [NapSessionRecord]? = nil,
        fusionProvenance: DayFusionProvenance? = nil,
        physiologyCalibrationVersion: Int? = nil,
        morningLock: MorningBiometricLock? = nil,
        hrvAuditEvents: [HrvAuditEvent]? = nil
    ) {
        self.dateIso = dateIso
        self.liveHrBpm = liveHrBpm
        self.restingHrBpm = restingHrBpm
        self.hrvMs = hrvMs
        self.hrvMethodLabel = hrvMethodLabel
        self.syncDiagnosticLine = syncDiagnosticLine
        self.respRateRpm = respRateRpm
        self.wristTempDeltaC = wristTempDeltaC
        self.wristTempAbsoluteC = wristTempAbsoluteC
        self.spo2Percent = spo2Percent
        self.asleepMinutes = asleepMinutes
        self.inBedMinutes = inBedMinutes
        self.deepMinutes = deepMinutes
        self.remMinutes = remMinutes
        self.coreMinutes = coreMinutes
        self.awakeMinutes = awakeMinutes
        self.sleepPct = sleepPct
        self.sleepDebtMinutes = sleepDebtMinutes
        self.sleepNeedMinutes = sleepNeedMinutes
        self.sleepSession = sleepSession
        self.strain21 = strain21
        self.strainPct = strainPct
        self.recoveryPct = recoveryPct
        self.stressScore = stressScore
        self.energyBankPercent = energyBankPercent
        self.stepsCount = stepsCount
        self.vo2MaxMlKgMin = vo2MaxMlKgMin
        self.hrRecoveryBpm = hrRecoveryBpm
        self.glucoseMgDl = glucoseMgDl
        self.activeKcal = activeKcal
        self.daylightMinutes = daylightMinutes
        self.sleepNoiseOver50Db = sleepNoiseOver50Db
        self.bodyWeightKg = bodyWeightKg
        self.bodyFatPct = bodyFatPct
        self.leanMassKg = leanMassKg
        self.systolicBp = systolicBp
        self.diastolicBp = diastolicBp
        self.hrZoneMinutes = hrZoneMinutes
        self.hrZone0Minutes = hrZone0Minutes
        self.distanceKm = distanceKm
        self.elevationM = elevationM
        self.avgPowerW = avgPowerW
        self.avgCadenceRpm = avgCadenceRpm
        self.stressSeries24h = stressSeries24h
        self.energySeries24h = energySeries24h
        self.stressSamples5m = stressSamples5m
        self.energySamples5m = energySamples5m
        self.strengthMinutes = strengthMinutes
        self.workouts = workouts
        self.hrvSampleCount = hrvSampleCount
        self.detectedNapMinutes = detectedNapMinutes
        self.detectedNapSpans = detectedNapSpans
        self.sleepPerformancePct = sleepPerformancePct
        self.dualSensorFusionLabel = dualSensorFusionLabel
        self.sleepSourceLabel = sleepSourceLabel
        self.stressSourceLabel = stressSourceLabel
        self.hrvSourceDeviceLabel = hrvSourceDeviceLabel
        self.watchBaselineHrvMs = watchBaselineHrvMs
        self.watchBaselineHrvLabel = watchBaselineHrvLabel
        self.watchBaselineHrvSampleCount = watchBaselineHrvSampleCount
        self.watchBaselineRhrBpm = watchBaselineRhrBpm
        self.dualSensorConcordanceLabel = dualSensorConcordanceLabel
        self.whoopNightCoveragePct = whoopNightCoveragePct
        self.confidenceTierRaw = confidenceTierRaw
        self.baevskySiMean = baevskySiMean
        self.overnightLfHfRatio = overnightLfHfRatio
        self.parasympatheticSaturationFlag = parasympatheticSaturationFlag
        self.daytimeHrP10Bpm = daytimeHrP10Bpm
        self.napSessions = napSessions
        self.fusionProvenance = fusionProvenance
        self.physiologyCalibrationVersion = physiologyCalibrationVersion
        self.morningLock = morningLock
        self.hrvAuditEvents = hrvAuditEvents
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dateIso = try c.decode(String.self, forKey: .dateIso)
        liveHrBpm = try c.decodeIfPresent(Int.self, forKey: .liveHrBpm)
        restingHrBpm = try c.decodeIfPresent(Double.self, forKey: .restingHrBpm)
        hrvMs = try c.decodeIfPresent(Double.self, forKey: .hrvMs)
        hrvMethodLabel = try c.decodeIfPresent(String.self, forKey: .hrvMethodLabel)
        syncDiagnosticLine = try c.decodeIfPresent(String.self, forKey: .syncDiagnosticLine)
        respRateRpm = try c.decodeIfPresent(Double.self, forKey: .respRateRpm)
        wristTempDeltaC = try c.decodeIfPresent(Double.self, forKey: .wristTempDeltaC)
        wristTempAbsoluteC = try c.decodeIfPresent(Double.self, forKey: .wristTempAbsoluteC)
        spo2Percent = try c.decodeIfPresent(Double.self, forKey: .spo2Percent)
        asleepMinutes = try c.decodeIfPresent(Int.self, forKey: .asleepMinutes)
        inBedMinutes = try c.decodeIfPresent(Int.self, forKey: .inBedMinutes)
        deepMinutes = try c.decodeIfPresent(Int.self, forKey: .deepMinutes)
        remMinutes = try c.decodeIfPresent(Int.self, forKey: .remMinutes)
        coreMinutes = try c.decodeIfPresent(Int.self, forKey: .coreMinutes)
        awakeMinutes = try c.decodeIfPresent(Int.self, forKey: .awakeMinutes)
        sleepPct = try c.decodeIfPresent(Int.self, forKey: .sleepPct)
        sleepDebtMinutes = try c.decodeIfPresent(Int.self, forKey: .sleepDebtMinutes)
        sleepNeedMinutes = try c.decodeIfPresent(Int.self, forKey: .sleepNeedMinutes)
        sleepSession = try c.decodeIfPresent(SleepSessionDetail.self, forKey: .sleepSession)
        strain21 = try c.decodeIfPresent(Double.self, forKey: .strain21)
        strainPct = try c.decodeIfPresent(Int.self, forKey: .strainPct)
        recoveryPct = try c.decodeIfPresent(Int.self, forKey: .recoveryPct)
        stressScore = try c.decodeIfPresent(Int.self, forKey: .stressScore)
        energyBankPercent = try c.decodeIfPresent(Int.self, forKey: .energyBankPercent)
        stepsCount = try c.decodeIfPresent(Int.self, forKey: .stepsCount)
        vo2MaxMlKgMin = try c.decodeIfPresent(Double.self, forKey: .vo2MaxMlKgMin)
        hrRecoveryBpm = try c.decodeIfPresent(Double.self, forKey: .hrRecoveryBpm)
        glucoseMgDl = try c.decodeIfPresent(Int.self, forKey: .glucoseMgDl)
        activeKcal = try c.decodeIfPresent(Int.self, forKey: .activeKcal)
        basalKcal = try c.decodeIfPresent(Int.self, forKey: .basalKcal)
        daylightMinutes = try c.decodeIfPresent(Int.self, forKey: .daylightMinutes)
        sleepNoiseOver50Db = try c.decodeIfPresent(Bool.self, forKey: .sleepNoiseOver50Db)
        bodyWeightKg = try c.decodeIfPresent(Double.self, forKey: .bodyWeightKg)
        bodyFatPct = try c.decodeIfPresent(Double.self, forKey: .bodyFatPct)
        leanMassKg = try c.decodeIfPresent(Double.self, forKey: .leanMassKg)
        systolicBp = try c.decodeIfPresent(Int.self, forKey: .systolicBp)
        diastolicBp = try c.decodeIfPresent(Int.self, forKey: .diastolicBp)
        hrZoneMinutes = try c.decodeIfPresent([Int].self, forKey: .hrZoneMinutes) ?? [0, 0, 0, 0, 0]
        hrZone0Minutes = try c.decodeIfPresent(Int.self, forKey: .hrZone0Minutes)
        distanceKm = try c.decodeIfPresent(Double.self, forKey: .distanceKm)
        elevationM = try c.decodeIfPresent(Double.self, forKey: .elevationM)
        avgPowerW = try c.decodeIfPresent(Double.self, forKey: .avgPowerW)
        avgCadenceRpm = try c.decodeIfPresent(Double.self, forKey: .avgCadenceRpm)
        stressSeries24h = try c.decodeIfPresent([Double].self, forKey: .stressSeries24h) ?? []
        energySeries24h = try c.decodeIfPresent([Double].self, forKey: .energySeries24h) ?? []
        stressSamples5m = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .stressSamples5m) ?? []
        energySamples5m = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .energySamples5m) ?? []
        strengthMinutes = try c.decodeIfPresent(Int.self, forKey: .strengthMinutes) ?? 0
        workouts = try c.decodeIfPresent([EffortEventItem].self, forKey: .workouts) ?? []
        hrvSampleCount = try c.decodeIfPresent(Int.self, forKey: .hrvSampleCount)
        detectedNapMinutes = try c.decodeIfPresent(Int.self, forKey: .detectedNapMinutes)
        detectedNapSpans = try c.decodeIfPresent([SleepStageBlock].self, forKey: .detectedNapSpans)
        sleepPerformancePct = try c.decodeIfPresent(Int.self, forKey: .sleepPerformancePct)
        dualSensorFusionLabel = try c.decodeIfPresent(String.self, forKey: .dualSensorFusionLabel)
        sleepSourceLabel = try c.decodeIfPresent(String.self, forKey: .sleepSourceLabel)
        stressSourceLabel = try c.decodeIfPresent(String.self, forKey: .stressSourceLabel)
        hrvSourceDeviceLabel = try c.decodeIfPresent(String.self, forKey: .hrvSourceDeviceLabel)
        watchBaselineHrvMs = try c.decodeIfPresent(Double.self, forKey: .watchBaselineHrvMs)
        watchBaselineHrvLabel = try c.decodeIfPresent(String.self, forKey: .watchBaselineHrvLabel)
        watchBaselineHrvSampleCount = try c.decodeIfPresent(Int.self, forKey: .watchBaselineHrvSampleCount)
        watchBaselineRhrBpm = try c.decodeIfPresent(Double.self, forKey: .watchBaselineRhrBpm)
        dualSensorConcordanceLabel = try c.decodeIfPresent(String.self, forKey: .dualSensorConcordanceLabel)
        whoopNightCoveragePct = try c.decodeIfPresent(Int.self, forKey: .whoopNightCoveragePct)
        confidenceTierRaw = try c.decodeIfPresent(String.self, forKey: .confidenceTierRaw)
        baevskySiMean = try c.decodeIfPresent(Double.self, forKey: .baevskySiMean)
        overnightLfHfRatio = try c.decodeIfPresent(Double.self, forKey: .overnightLfHfRatio)
        parasympatheticSaturationFlag = try c.decodeIfPresent(Bool.self, forKey: .parasympatheticSaturationFlag)
        daytimeHrP10Bpm = try c.decodeIfPresent(Double.self, forKey: .daytimeHrP10Bpm)
        napSessions = try c.decodeIfPresent([NapSessionRecord].self, forKey: .napSessions)
        fusionProvenance = try c.decodeIfPresent(DayFusionProvenance.self, forKey: .fusionProvenance)
        physiologyCalibrationVersion = try c.decodeIfPresent(Int.self, forKey: .physiologyCalibrationVersion)
        morningLock = try c.decodeIfPresent(MorningBiometricLock.self, forKey: .morningLock)
        hrvAuditEvents = try c.decodeIfPresent([HrvAuditEvent].self, forKey: .hrvAuditEvents)
    }
}

// MARK: - Dual-Sensor Fusion (WHOOP 4.0 / 5.0 Direct BLE + Apple Watch HealthKit)

enum DualSensorFusionMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case autoBestOfBoth = "autoBestOfBoth"
    case whoopPrimary = "whoopPrimary"
    case appleWatchPrimary = "appleWatchPrimary"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .autoBestOfBoth: return "Automática"
        case .whoopPrimary: return "WHOOP"
        case .appleWatchPrimary: return "Watch"
        }
    }

    var shortBadge: String {
        switch self {
        case .autoBestOfBoth: return "Lo mejor de ambos"
        case .whoopPrimary: return "Prioridad pulsera"
        case .appleWatchPrimary: return "Prioridad reloj"
        }
    }

    var explanation: String {
        switch self {
        case .autoBestOfBoth:
            return "Fusión dual blindada: Apple Watch aporta fases y duración del sueño, GPS, VO₂ máx., temperatura absoluta, SpO₂ y pasos; WHOOP bloquea VFC RMSSD latido a latido, FCR nocturna continua, cobertura 24/7 y entrenos o noches sin reloj (nunca cae al Watch si dormiste con WHOOP)."
        case .whoopPrimary:
            return "Estabilidad total WHOOP: Sueño, VFC, FCR nocturna, Recuperación y Estrés 24/7 pertenecen 100% a WHOOP siempre que la lleves puesta (0 cambios al abrir Apple Salud); Apple Watch suma SpO₂, temperatura absoluta, rutas GPS, VO₂ máx. y pasos."
        case .appleWatchPrimary:
            return "Apple Watch lidera todas las métricas principales; WHOOP 4.0 actúa como respaldo automático en noches o entrenos sin reloj y rellena los huecos de FC mientras cargas el Watch."
        }
    }
}

/// Compact 5-minute aggregated WHOOP BLE telemetry bin persisted per day so cross-device fusion with
/// Apple Watch / HealthKit is completely order-independent and non-destructive across re-syncs.
/// Carries a compact 5-bpm 1 Hz duration histogram (`hrBpm5HistogramSec`) and active 1-min HR points
/// (`minuteHrValues`) so HIIT intervals, Karvonen Z4/Z5 seconds, and Watch dropout healing keep full fidelity!
struct WhoopBleFiveMinBin: Codable, Equatable, Hashable {
    var minuteOfDay: Int       // 0, 5, 10, ..., 1435
    var epochSec: Int64        // Unix timestamp of bin start
    var avgHrBpm: Double       // Weighted mean HR in this 5-min bin
    var minHrBpm: Double
    var maxHrBpm: Double
    var hrSampleCount: Int
    var rmssdMs: Double? = nil // Kubios-filtered beat-to-beat RMSSD (ms) from R-R intervals
    var rrBeatCount: Int = 0
    var rsaRespRpm: Double? = nil // Beat-to-beat RSA respiratory rate (rpm) when clean nocturnal signal
    var motionDeltaG: Double? = nil // Mean consecutive 1 Hz gravity L2 delta (g) for wrist stillness
    var stepDelta: Int? = nil
    var skinTempRawMedian: Int? = nil // WHOOP 4.0 raw ADC (550...2040) or WHOOP 5 centidegree raw
    /// Exact weighted HR sum for additive chunk-boundary merges (backward-compatible).
    var hrSumBpm: Double? = nil
    /// True once banked historical offload populated this bin (authoritative over sparse live BLE samples).
    var isHistoricalAuthoritative: Bool? = nil
    /// Profile-independent 5-bpm bucket histogram (`(bpm/5)*5 -> seconds`) for exact 1 Hz Karvonen Z0..Z5 zones!
    var hrBpm5HistogramSec: [Int: Int]? = nil
    /// Active 1-minute mean HR (`offset 0...4 -> bpm`) for Watch partial dropout gap-healing & HIIT curves.
    var minuteHrValues: [Int: Double]? = nil
    /// Precision Phase 1–2 frequency-domain & autonomic stress fields (optional, backward-compatible).
    var hfPowerMs2: Double? = nil
    var lfHfRatio: Double? = nil
    var baevskySi: Double? = nil
    var dynAccelG: Double? = nil
    var rrOverCountRejected: Bool? = nil
    /// Exact Unix second span covered by `rmssdMs`/`rrBeatCount` inside this 5-min bin for idempotent chunk merging.
    var rrSpanStartSec: Int? = nil
    var rrSpanEndSec: Int? = nil
    /// WHOOP 4.0 v24 optical wear & environmental fields (optional, backward-compatible):
    /// `offWristSec` = seconds flagged off-wrist (`skin_contact == 0` or `WRIST_OFF -> WRIST_ON`),
    /// `meanSignalQuality` = mean optical PPG `signal_quality@82` ADC score,
    /// `ambientLightMedian`/`ambientLightMax` = median & peak bedroom/daytime `ambient@74` ADC reading.
    var offWristSec: Int? = nil
    var meanSignalQuality: Int? = nil
    var ambientLightMedian: Int? = nil
    var ambientLightMax: Int? = nil

    enum CodingKeys: String, CodingKey {
        case minuteOfDay, epochSec, avgHrBpm, minHrBpm, maxHrBpm, hrSampleCount
        case rmssdMs, rrBeatCount, rsaRespRpm, motionDeltaG, stepDelta, skinTempRawMedian
        case hrSumBpm, isHistoricalAuthoritative, hrBpm5HistogramSec, minuteHrValues
        case hfPowerMs2, lfHfRatio, baevskySi, dynAccelG, rrOverCountRejected
        case rrSpanStartSec, rrSpanEndSec
        case offWristSec, meanSignalQuality, ambientLightMedian, ambientLightMax
    }

    init(
        minuteOfDay: Int,
        epochSec: Int64,
        avgHrBpm: Double,
        minHrBpm: Double,
        maxHrBpm: Double,
        hrSampleCount: Int,
        rmssdMs: Double? = nil,
        rrBeatCount: Int = 0,
        rsaRespRpm: Double? = nil,
        motionDeltaG: Double? = nil,
        stepDelta: Int? = nil,
        skinTempRawMedian: Int? = nil,
        hrSumBpm: Double? = nil,
        isHistoricalAuthoritative: Bool? = nil,
        hrBpm5HistogramSec: [Int: Int]? = nil,
        minuteHrValues: [Int: Double]? = nil,
        hfPowerMs2: Double? = nil,
        lfHfRatio: Double? = nil,
        baevskySi: Double? = nil,
        dynAccelG: Double? = nil,
        rrOverCountRejected: Bool? = nil,
        rrSpanStartSec: Int? = nil,
        rrSpanEndSec: Int? = nil,
        offWristSec: Int? = nil,
        meanSignalQuality: Int? = nil,
        ambientLightMedian: Int? = nil,
        ambientLightMax: Int? = nil
    ) {
        self.minuteOfDay = minuteOfDay
        self.epochSec = epochSec
        self.avgHrBpm = avgHrBpm
        self.minHrBpm = minHrBpm
        self.maxHrBpm = maxHrBpm
        self.hrSampleCount = hrSampleCount
        self.rmssdMs = rmssdMs
        self.rrBeatCount = rrBeatCount
        self.rsaRespRpm = rsaRespRpm
        self.motionDeltaG = motionDeltaG
        self.stepDelta = stepDelta
        self.skinTempRawMedian = skinTempRawMedian
        self.hrSumBpm = hrSumBpm
        self.isHistoricalAuthoritative = isHistoricalAuthoritative
        self.hrBpm5HistogramSec = hrBpm5HistogramSec
        self.minuteHrValues = minuteHrValues
        self.hfPowerMs2 = hfPowerMs2
        self.lfHfRatio = lfHfRatio
        self.baevskySi = baevskySi
        self.dynAccelG = dynAccelG
        self.rrOverCountRejected = rrOverCountRejected
        self.rrSpanStartSec = rrSpanStartSec
        self.rrSpanEndSec = rrSpanEndSec
        self.offWristSec = offWristSec
        self.meanSignalQuality = meanSignalQuality
        self.ambientLightMedian = ambientLightMedian
        self.ambientLightMax = ambientLightMax
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        minuteOfDay = try c.decode(Int.self, forKey: .minuteOfDay)
        epochSec = try c.decode(Int64.self, forKey: .epochSec)
        avgHrBpm = try c.decode(Double.self, forKey: .avgHrBpm)
        minHrBpm = try c.decode(Double.self, forKey: .minHrBpm)
        maxHrBpm = try c.decode(Double.self, forKey: .maxHrBpm)
        hrSampleCount = try c.decode(Int.self, forKey: .hrSampleCount)
        rmssdMs = try c.decodeIfPresent(Double.self, forKey: .rmssdMs)
        rrBeatCount = try c.decodeIfPresent(Int.self, forKey: .rrBeatCount) ?? 0
        rsaRespRpm = try c.decodeIfPresent(Double.self, forKey: .rsaRespRpm)
        motionDeltaG = try c.decodeIfPresent(Double.self, forKey: .motionDeltaG)
        stepDelta = try c.decodeIfPresent(Int.self, forKey: .stepDelta)
        skinTempRawMedian = try c.decodeIfPresent(Int.self, forKey: .skinTempRawMedian)
        hrSumBpm = try c.decodeIfPresent(Double.self, forKey: .hrSumBpm)
        isHistoricalAuthoritative = try c.decodeIfPresent(Bool.self, forKey: .isHistoricalAuthoritative)
        hrBpm5HistogramSec = try c.decodeIfPresent([Int: Int].self, forKey: .hrBpm5HistogramSec)
        minuteHrValues = try c.decodeIfPresent([Int: Double].self, forKey: .minuteHrValues)
        hfPowerMs2 = try c.decodeIfPresent(Double.self, forKey: .hfPowerMs2)
        lfHfRatio = try c.decodeIfPresent(Double.self, forKey: .lfHfRatio)
        baevskySi = try c.decodeIfPresent(Double.self, forKey: .baevskySi)
        dynAccelG = try c.decodeIfPresent(Double.self, forKey: .dynAccelG)
        rrOverCountRejected = try c.decodeIfPresent(Bool.self, forKey: .rrOverCountRejected)
        rrSpanStartSec = try c.decodeIfPresent(Int.self, forKey: .rrSpanStartSec)
        rrSpanEndSec = try c.decodeIfPresent(Int.self, forKey: .rrSpanEndSec)
        offWristSec = try c.decodeIfPresent(Int.self, forKey: .offWristSec)
        meanSignalQuality = try c.decodeIfPresent(Int.self, forKey: .meanSignalQuality)
        ambientLightMedian = try c.decodeIfPresent(Int.self, forKey: .ambientLightMedian)
        ambientLightMax = try c.decodeIfPresent(Int.self, forKey: .ambientLightMax)
    }
}

/// User placement preference for WHOOP 4.0 (automatically updated when `cmd 84` reports WRIST or BICEP in `.auto` mode).
enum WhoopWearPlacementMode: String, CaseIterable, Identifiable, Codable, Equatable, Sendable {
    case auto = "auto"
    case wrist = "wrist"
    case bicep = "bicep"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto (cmd 84)"
        case .wrist: return "Muñeca"
        case .bicep: return "Bíceps"
        }
    }
}

/// Effective physical wear placement driving sleep-stillness thresholds & VBT lever-arm scaling.
enum WhoopEffectivePlacement: String, Codable, Equatable, Sendable {
    case wrist = "wrist"
    case bicep = "bicep"

    var spanishLabel: String {
        self == .bicep ? "Bíceps" : "Muñeca"
    }

    /// Upper-arm bicep sleeve produces smaller stillness deltas than wrist during hand gestures.
    var sleepStillnessMotionThresholdG: Double {
        self == .bicep ? 0.020 : 0.025
    }

    /// Keep 1.0x unscaled velocity until geometry-calibrated upper-arm scaling per exercise exists.
    var vbtVelocityScale: Double {
        1.0
    }
}

/// Durable per-day WHOOP BLE sensor cache stored alongside `realHistory` in its own partitioned JSON file.
struct WhoopBleDailySensorCache: Codable, Equatable {
    var dateIso: String
    var deviceFamilyRaw: String // "whoop4" or "whoop5"
    var binsByMinute: [Int: WhoopBleFiveMinBin]
    var lastUpdatedEpoch: Int64

    var sortedBins: [WhoopBleFiveMinBin] {
        binsByMinute.keys.sorted().compactMap { binsByMinute[$0] }
    }

    var totalHrSamples: Int {
        binsByMinute.values.reduce(0) { $0 + $1.hrSampleCount }
    }

    var totalRrBeats: Int {
        binsByMinute.values.reduce(0) { $0 + $1.rrBeatCount }
    }

    var hrCoverageMinutes: Int {
        binsByMinute.count * 5
    }

    var displayDeviceLabel: String {
        deviceFamilyRaw == "whoop5" ? "WHOOP 5.0" : "WHOOP 4.0"
    }
}

struct ExportImportStatus: Equatable {
    var isImporting: Bool = false
    var importedDaysCount: Int = 0
    var importedWorkoutsCount: Int = 0
    var dateRangeLabel: String = ""
    var summaryMessage: String? = nil
    var errorMessage: String? = nil
}

struct DataAvailabilitySnapshot: Equatable {
    var hasRecoveryData: Bool = false
    var hasStrainData: Bool = false
    var hasSleepData: Bool = false
    var hasHrvData: Bool = false
    var hasRestingHrData: Bool = false
    var hasRespData: Bool = false
    var hasSpo2Data: Bool = false
    var hasTempData: Bool = false
    var hasStressData: Bool = false
    var hasEnergyData: Bool = false
    var hasWorkoutData: Bool = false

    var hasAnyRecordedData: Bool {
        hasRecoveryData || hasStrainData || hasSleepData || hasHrvData ||
            hasRestingHrData || hasRespData || hasSpo2Data || hasTempData ||
            hasStressData || hasEnergyData || hasWorkoutData
    }

    var missingCategoryNames: [String] {
        var list: [String] = []
        if !hasRecoveryData { list.append("Recuperación") }
        if !hasStrainData { list.append("Esfuerzo") }
        if !hasSleepData { list.append("Sueño") }
        if !hasHrvData { list.append("VFC") }
        if !hasRestingHrData { list.append("FC en reposo") }
        if !hasRespData { list.append("Frecuencia respiratoria") }
        if !hasSpo2Data { list.append("SpO₂") }
        if !hasTempData { list.append("Temperatura muñeca") }
        if !hasStressData { list.append("Estrés") }
        if !hasEnergyData { list.append("Reservas de energía") }
        return list
    }
}

enum CardioMetricRoute: String, CaseIterable, Identifiable {
    case activitiesDuration = "Duración de actividades"
    case activitiesEnergy = "Energía en actividades"
    case vo2Max = "VO₂ máx."
    case hrRecovery = "Recuperación de frecuencia cardíaca"
    case cardioFocus = "Foco cardiovascular"
    case hrZones = "Zonas de frecuencia cardíaca"
    case strengthSets = "Total series"
    case strengthVolume = "Volumen total"
    case muscleGroups = "Grupos musculares"

    var id: String { rawValue }
}

enum TrainingLoadTab: String, CaseIterable, Identifiable {
    case cardio = "Cardiovascular"
    case muscular = "Muscular"

    var id: String { rawValue }
}

// MARK: - Fitness Training Load, Anatomical Muscle Freshness & Routines Models

enum TrainingLoadState: String, CaseIterable, Codable, Identifiable {
    case calibrating = "Calibrando"
    case detraining = "Desentrenamiento"
    case peaking = "Pico de forma"
    case maintaining = "Manteniéndose"
    case productive = "Productivo"
    case fatigued = "Fatigado"
    case overtraining = "Entrenamiento excesivo"

    var id: String { rawValue }

    static var cardioOrder: [TrainingLoadState] {
        [.calibrating, .detraining, .peaking, .maintaining, .productive, .fatigued, .overtraining]
    }

    static var muscularOrder: [TrainingLoadState] {
        [.calibrating, .detraining, .peaking, .maintaining, .productive, .overtraining]
    }

    var accentColor: Color {
        switch self {
        case .calibrating: return BevelColors.textSecondary
        case .detraining: return BevelColors.skyBlue
        case .peaking: return BevelColors.bioTeal
        case .maintaining: return BevelColors.greenPrimary
        case .productive: return BevelColors.emeraldEnd
        case .fatigued: return BevelColors.amberStart
        case .overtraining: return BevelColors.coralHigh
        }
    }
}

struct TrainingLoadDayPoint: Identifiable, Equatable {
    var id: String { dateIso }
    let dateIso: String
    let shortDateLabel: String
    let load: Double
    let optLow: Double
    let optHigh: Double
    let state: TrainingLoadState
}

struct TrainingLoadBreakdownRow: Identifiable, Equatable {
    var id: String { state.rawValue }
    let state: TrainingLoadState
    let days: Int
    let percent: Int
}

struct TrainingLoadAnalysis: Equatable {
    let tab: TrainingLoadTab
    let currentLoad: Int
    let currentState: TrainingLoadState
    let optimalLow: Int
    let optimalHigh: Int
    let gaugeMax: Int
    let points: [TrainingLoadDayPoint]
    let breakdown: [TrainingLoadBreakdownRow]
    let hasAnyData: Bool
    var chronicLoad: Double? = nil
}

struct StandardizedBandEvaluation: Equatable {
    let labels: [String]
    let activeSegmentIndex: Int
    let categoryTitle: String
    let pointerFraction: Double
    let cohortSubtitle: String
    let activeColor: Color
}

struct MetricTrendPeriodRow: Identifiable, Equatable {
    let id: Int // periodDays: 3, 7, 14, 30, 90
    let periodDays: Int
    let delta: Double?
    let sparklinePoints: [Double]

    var label: String { "\(periodDays) día(s)" }
}

enum MuscleGroupKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case abdominales = "Abdominales"
    case pantorrillas = "Pantorrillas"
    case flexoresCadera = "Flexores de cadera"
    case gluteos = "Glúteos"
    case cuadriceps = "Cuádriceps"
    case isquiotibiales = "Isquiotibiales"
    case hombros = "Hombros"
    case triceps = "Tríceps"
    case pectorales = "Pectorales"
    case dorsales = "Dorsales"
    case abductores = "Abductores"
    case aductores = "Aductores"
    case antebrazo = "Antebrazo"
    case biceps = "Bíceps"
    case cuello = "Cuello"
    case lumbares = "Lumbares"
    case manguitoRotador = "Manguito rotador"
    case oblicuos = "Oblicuos"
    case espaldaAlta = "Parte superior de la espalda"
    case trapecio = "Trapecio"

    var id: String { rawValue }

    var isFrontDominant: Bool {
        switch self {
        case .pectorales, .hombros, .biceps, .antebrazo, .abdominales, .oblicuos,
             .flexoresCadera, .cuadriceps, .aductores, .abductores, .cuello:
            return true
        case .trapecio, .espaldaAlta, .manguitoRotador, .dorsales, .triceps,
             .lumbares, .gluteos, .isquiotibiales, .pantorrillas:
            return false
        }
    }
}

enum MuscleFreshnessState: String, CaseIterable, Codable, Identifiable {
    case recovered = "Recuperado"
    case fatigued = "Fatigado"
    case exhausted = "Agotado"
    case calibrating = "Calibrando"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .recovered: return BevelColors.greenPrimary
        case .fatigued: return BevelColors.amberStart
        case .exhausted: return BevelColors.coralHigh
        case .calibrating: return BevelColors.textMuted
        }
    }
}

struct MuscleGroupSnapshot: Identifiable, Equatable {
    var id: String { muscle.rawValue }
    let muscle: MuscleGroupKind
    let freshnessPct: Int
    let state: MuscleFreshnessState
    let recentSets: Int
    let recentVolumeKg: Double
    let loadScore: Int

    var filledBars: Int {
        if state == .calibrating { return 5 }
        return min(max(Int((Double(freshnessPct) / 20.0).rounded()), 1), 5)
    }
}

struct WorkoutRoutineExercise: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var name: String
    var targetSets: Int
    var targetReps: Int
    var defaultWeightKg: Double
    var primaryMuscles: [MuscleGroupKind]
    var secondaryMuscles: [MuscleGroupKind]
}

struct WorkoutRoutineTemplate: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var name: String
    var category: String // "Fuerza", "Cardio", "Movilidad"
    var iconName: String
    var isPinned: Bool
    var exercises: [WorkoutRoutineExercise]
}

struct DeepLinkRequest: Equatable {
    enum Destination: String, Equatable {
        case hoy
        case diario
        case fitness
        case biologia
        case nutricion
        case sueno
        case esfuerzo
        case workoutDetail
        case liveWorkout
        case dispositivos
        case askBevel
    }
    let id: UUID
    let destination: Destination
    let workoutId: String?
    let dateIso: String?

    init(
        id: UUID = UUID(),
        destination: Destination,
        workoutId: String? = nil,
        dateIso: String? = nil
    ) {
        self.id = id
        self.destination = destination
        self.workoutId = workoutId
        self.dateIso = dateIso
    }
}

enum StrengthSetKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case effective = "Efectiva"
    case warmup = "Calentamiento"
    case dropSet = "Drop set"
    case superset = "Superserie"

    var id: String { rawValue }

    var shortBadge: String {
        switch self {
        case .effective: return "EF"
        case .warmup: return "CAL"
        case .dropSet: return "DROP"
        case .superset: return "SS"
        }
    }
}

struct StrengthLoggedSet: Identifiable, Codable, Equatable, Hashable {
    let id: String
    let dateIso: String
    var exercise: String
    var reps: Int
    var weightKg: Double
    var primaryMuscles: [MuscleGroupKind]
    var secondaryMuscles: [MuscleGroupKind]
    var completed: Bool
    var setKind: StrengthSetKind = .effective
    var rpe: Int? = nil
    var rir: Int? = nil
    var durationSeconds: Int? = nil
    var workoutId: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, dateIso, exercise, reps, weightKg, primaryMuscles, secondaryMuscles, completed
        case setKind, rpe, rir, durationSeconds, workoutId
    }

    init(
        id: String,
        dateIso: String,
        exercise: String,
        reps: Int,
        weightKg: Double,
        primaryMuscles: [MuscleGroupKind],
        secondaryMuscles: [MuscleGroupKind],
        completed: Bool,
        setKind: StrengthSetKind = .effective,
        rpe: Int? = nil,
        rir: Int? = nil,
        durationSeconds: Int? = nil,
        workoutId: String? = nil
    ) {
        self.id = id
        self.dateIso = dateIso
        self.exercise = exercise
        self.reps = reps
        self.weightKg = weightKg
        self.primaryMuscles = primaryMuscles
        self.secondaryMuscles = secondaryMuscles
        self.completed = completed
        self.setKind = setKind
        self.rpe = rpe
        self.rir = rir
        self.durationSeconds = durationSeconds
        self.workoutId = workoutId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        dateIso = try c.decode(String.self, forKey: .dateIso)
        exercise = try c.decode(String.self, forKey: .exercise)
        reps = try c.decodeIfPresent(Int.self, forKey: .reps) ?? 10
        weightKg = try c.decodeIfPresent(Double.self, forKey: .weightKg) ?? 0
        primaryMuscles = try c.decodeIfPresent([MuscleGroupKind].self, forKey: .primaryMuscles) ?? [.pectorales]
        secondaryMuscles = try c.decodeIfPresent([MuscleGroupKind].self, forKey: .secondaryMuscles) ?? []
        completed = try c.decodeIfPresent(Bool.self, forKey: .completed) ?? true
        setKind = try c.decodeIfPresent(StrengthSetKind.self, forKey: .setKind) ?? .effective
        rpe = try c.decodeIfPresent(Int.self, forKey: .rpe)
        rir = try c.decodeIfPresent(Int.self, forKey: .rir)
        durationSeconds = try c.decodeIfPresent(Int.self, forKey: .durationSeconds)
        workoutId = try c.decodeIfPresent(String.self, forKey: .workoutId)
    }

    /// Epley 1-Rep Max estimation (`weight * (1 + reps / 30)`).
    var estimatedOneRepMaxKg: Double {
        guard weightKg > 0, reps > 0 else { return 0 }
        if reps == 1 { return weightKg }
        return weightKg * (1.0 + Double(min(reps, 20)) / 30.0)
    }
}

struct StrengthCatalogExercise: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let category: String // "Empuje", "Tirón", "Pierna", "Core y Accesorios"
    let equipment: String // "Barra", "Mancuernas", "Máquina / Polea", "Peso corporal"
    let primaryMuscles: [MuscleGroupKind]
    let secondaryMuscles: [MuscleGroupKind]
    let defaultWeightKg: Double
    let defaultReps: Int

    static let all: [StrengthCatalogExercise] = [
        // Empuje (Pecho, Hombros, Tríceps)
        StrengthCatalogExercise(id: "press_banca_barra", name: "Press banca con barra", category: "Empuje", equipment: "Barra", primaryMuscles: [.pectorales], secondaryMuscles: [.triceps, .hombros], defaultWeightKg: 60, defaultReps: 8),
        StrengthCatalogExercise(id: "press_inclinado_manc", name: "Press inclinado con mancuernas", category: "Empuje", equipment: "Mancuernas", primaryMuscles: [.pectorales, .hombros], secondaryMuscles: [.triceps], defaultWeightKg: 24, defaultReps: 10),
        StrengthCatalogExercise(id: "fondos_paralelas", name: "Fondos en paralelas", category: "Empuje", equipment: "Peso corporal", primaryMuscles: [.pectorales, .triceps], secondaryMuscles: [.hombros], defaultWeightKg: 10, defaultReps: 10),
        StrengthCatalogExercise(id: "aperturas_polea", name: "Cruces en polea", category: "Empuje", equipment: "Máquina / Polea", primaryMuscles: [.pectorales], secondaryMuscles: [.hombros], defaultWeightKg: 20, defaultReps: 12),
        StrengthCatalogExercise(id: "press_militar_barra", name: "Press militar de pie", category: "Empuje", equipment: "Barra", primaryMuscles: [.hombros], secondaryMuscles: [.triceps, .trapecio, .abdominales], defaultWeightKg: 40, defaultReps: 8),
        StrengthCatalogExercise(id: "press_hombro_manc", name: "Press de hombros con mancuernas", category: "Empuje", equipment: "Mancuernas", primaryMuscles: [.hombros], secondaryMuscles: [.triceps], defaultWeightKg: 18, defaultReps: 10),
        StrengthCatalogExercise(id: "elevaciones_laterales", name: "Elevaciones laterales", category: "Empuje", equipment: "Mancuernas", primaryMuscles: [.hombros], secondaryMuscles: [.trapecio], defaultWeightKg: 10, defaultReps: 15),
        StrengthCatalogExercise(id: "extension_triceps_polea", name: "Extensión de tríceps en polea", category: "Empuje", equipment: "Máquina / Polea", primaryMuscles: [.triceps], secondaryMuscles: [.antebrazo], defaultWeightKg: 25, defaultReps: 12),
        StrengthCatalogExercise(id: "press_frances", name: "Press francés (rompecráneos)", category: "Empuje", equipment: "Barra", primaryMuscles: [.triceps], secondaryMuscles: [.antebrazo], defaultWeightKg: 28, defaultReps: 10),
        StrengthCatalogExercise(id: "flexiones", name: "Flexiones de pecho", category: "Empuje", equipment: "Peso corporal", primaryMuscles: [.pectorales], secondaryMuscles: [.triceps, .hombros, .abdominales], defaultWeightKg: 0, defaultReps: 15),

        // Tirón (Espalda, Bíceps, Trapecio, Manguito)
        StrengthCatalogExercise(id: "dominadas", name: "Dominadas", category: "Tirón", equipment: "Peso corporal", primaryMuscles: [.dorsales, .espaldaAlta], secondaryMuscles: [.biceps, .antebrazo], defaultWeightKg: 0, defaultReps: 8),
        StrengthCatalogExercise(id: "jalon_pecho", name: "Jalón al pecho en polea", category: "Tirón", equipment: "Máquina / Polea", primaryMuscles: [.dorsales], secondaryMuscles: [.biceps, .espaldaAlta], defaultWeightKg: 55, defaultReps: 10),
        StrengthCatalogExercise(id: "remo_barra", name: "Remo con barra Pendlay", category: "Tirón", equipment: "Barra", primaryMuscles: [.espaldaAlta, .dorsales], secondaryMuscles: [.lumbares, .biceps, .trapecio], defaultWeightKg: 60, defaultReps: 8),
        StrengthCatalogExercise(id: "remo_mancuerna", name: "Remo con mancuerna a una mano", category: "Tirón", equipment: "Mancuernas", primaryMuscles: [.dorsales, .espaldaAlta], secondaryMuscles: [.biceps, .antebrazo], defaultWeightKg: 28, defaultReps: 10),
        StrengthCatalogExercise(id: "remo_gironda", name: "Remo sentado en polea baja", category: "Tirón", equipment: "Máquina / Polea", primaryMuscles: [.espaldaAlta, .dorsales], secondaryMuscles: [.biceps, .trapecio], defaultWeightKg: 50, defaultReps: 12),
        StrengthCatalogExercise(id: "face_pull", name: "Face Pull en polea alta", category: "Tirón", equipment: "Máquina / Polea", primaryMuscles: [.manguitoRotador, .espaldaAlta], secondaryMuscles: [.trapecio, .hombros], defaultWeightKg: 22, defaultReps: 15),
        StrengthCatalogExercise(id: "encogimientos_trapecio", name: "Encogimientos de trapecio", category: "Tirón", equipment: "Mancuernas", primaryMuscles: [.trapecio], secondaryMuscles: [.antebrazo], defaultWeightKg: 30, defaultReps: 12),
        StrengthCatalogExercise(id: "curl_biceps_barra", name: "Curl de bíceps con barra Z", category: "Tirón", equipment: "Barra", primaryMuscles: [.biceps], secondaryMuscles: [.antebrazo], defaultWeightKg: 30, defaultReps: 10),
        StrengthCatalogExercise(id: "curl_martillo", name: "Curl martillo con mancuernas", category: "Tirón", equipment: "Mancuernas", primaryMuscles: [.biceps, .antebrazo], secondaryMuscles: [], defaultWeightKg: 14, defaultReps: 12),

        // Pierna (Cuádriceps, Isquiotibiales, Glúteos, Pantorrillas, Lumbares)
        StrengthCatalogExercise(id: "sentadilla_barra", name: "Sentadilla trasera con barra", category: "Pierna", equipment: "Barra", primaryMuscles: [.cuadriceps, .gluteos], secondaryMuscles: [.lumbares, .isquiotibiales, .abdominales], defaultWeightKg: 85, defaultReps: 8),
        StrengthCatalogExercise(id: "prensa_piernas", name: "Prensa de piernas 45°", category: "Pierna", equipment: "Máquina / Polea", primaryMuscles: [.cuadriceps, .gluteos], secondaryMuscles: [.isquiotibiales], defaultWeightKg: 140, defaultReps: 10),
        StrengthCatalogExercise(id: "sentadilla_bulgara", name: "Sentadilla búlgara con mancuernas", category: "Pierna", equipment: "Mancuernas", primaryMuscles: [.cuadriceps, .gluteos], secondaryMuscles: [.isquiotibiales, .flexoresCadera], defaultWeightKg: 18, defaultReps: 10),
        StrengthCatalogExercise(id: "peso_muerto_rumano", name: "Peso muerto rumano (RDL)", category: "Pierna", equipment: "Barra", primaryMuscles: [.isquiotibiales, .gluteos], secondaryMuscles: [.lumbares, .antebrazo, .trapecio], defaultWeightKg: 80, defaultReps: 8),
        StrengthCatalogExercise(id: "peso_muerto_conv", name: "Peso muerto convencional", category: "Pierna", equipment: "Barra", primaryMuscles: [.gluteos, .isquiotibiales, .lumbares], secondaryMuscles: [.trapecio, .espaldaAlta, .antebrazo], defaultWeightKg: 100, defaultReps: 5),
        StrengthCatalogExercise(id: "hip_thrust", name: "Hip Thrust con barra", category: "Pierna", equipment: "Barra", primaryMuscles: [.gluteos], secondaryMuscles: [.isquiotibiales, .lumbares], defaultWeightKg: 90, defaultReps: 10),
        StrengthCatalogExercise(id: "extension_cuadriceps", name: "Extensión de cuádriceps en máquina", category: "Pierna", equipment: "Máquina / Polea", primaryMuscles: [.cuadriceps], secondaryMuscles: [], defaultWeightKg: 50, defaultReps: 12),
        StrengthCatalogExercise(id: "curl_femoral", name: "Curl femoral tumbado/sentado", category: "Pierna", equipment: "Máquina / Polea", primaryMuscles: [.isquiotibiales], secondaryMuscles: [.pantorrillas], defaultWeightKg: 45, defaultReps: 12),
        StrengthCatalogExercise(id: "elevacion_talones", name: "Elevación de gemelos de pie", category: "Pierna", equipment: "Máquina / Polea", primaryMuscles: [.pantorrillas], secondaryMuscles: [], defaultWeightKg: 60, defaultReps: 15),

        // Core y Accesorios
        StrengthCatalogExercise(id: "plancha_abdominal", name: "Plancha abdominal isométrica", category: "Core y Accesorios", equipment: "Peso corporal", primaryMuscles: [.abdominales, .oblicuos], secondaryMuscles: [.lumbares, .hombros], defaultWeightKg: 0, defaultReps: 45),
        StrengthCatalogExercise(id: "elevacion_piernas", name: "Elevación de piernas colgado", category: "Core y Accesorios", equipment: "Peso corporal", primaryMuscles: [.abdominales, .flexoresCadera], secondaryMuscles: [.antebrazo, .oblicuos], defaultWeightKg: 0, defaultReps: 12),
        StrengthCatalogExercise(id: "crunch_polea", name: "Crunch abdominal en polea alta", category: "Core y Accesorios", equipment: "Máquina / Polea", primaryMuscles: [.abdominales], secondaryMuscles: [.oblicuos], defaultWeightKg: 35, defaultReps: 15),
        StrengthCatalogExercise(id: "paseo_granjero", name: "Paseo del granjero (Farmer's Walk)", category: "Core y Accesorios", equipment: "Mancuernas", primaryMuscles: [.antebrazo, .trapecio], secondaryMuscles: [.abdominales, .oblicuos, .pantorrillas], defaultWeightKg: 28, defaultReps: 30)
    ]
}

struct ExercisePerformanceSnapshot: Equatable {
    let exerciseName: String
    let lastDateIso: String?
    let lastWeightKg: Double?
    let lastReps: Int?
    let bestWeightKg: Double
    let bestOneRepMaxKg: Double
    let totalHistoricalSets: Int
    let suggestedWeightKg: Double
    let suggestedReps: Int
    let progressionBadge: String
    let progressionAdvice: String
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
            return String(format: "%.1f %@", locale: Locale(identifier: "es_ES"), v, unit)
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

// MARK: - Global Goal Modes, Coach Memory & Morning Briefing (Apartado 1.4 & 2.3)

enum GlobalGoalMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case rendimiento = "Rendimiento"
    case longevidad = "Longevidad"
    case definicion = "Definición"
    case volumen = "Volumen"
    case recuperacion = "Recuperación"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .rendimiento: return "bolt.heart.fill"
        case .longevidad: return "hourglass.badge.plus"
        case .definicion: return "flame.fill"
        case .volumen: return "figure.strengthtraining.traditional"
        case .recuperacion: return "leaf.fill"
        }
    }

    var emoji: String {
        switch self {
        case .rendimiento: return "⚡"
        case .longevidad: return "⏳"
        case .definicion: return "🔥"
        case .volumen: return "💪"
        case .recuperacion: return "🌿"
        }
    }

    var shortSubtitle: String {
        switch self {
        case .rendimiento: return "Máxima potencia aeróbica y fuerza; carbohidratos peri-entreno"
        case .longevidad: return "Optimiza VO₂ máx., Zona 2, fibra, sueño y ritmo de envejecimiento"
        case .definicion: return "Déficit calórico controlado (−15%) con alta proteína (2,2 g/kg)"
        case .volumen: return "Superávit limpio (+12%) y sobrecarga progresiva hipertrofia"
        case .recuperacion: return "Prioriza reparación autónoma, sueño al 100% y baja inflamación"
        }
    }

    var kcalMultiplier: Double {
        switch self {
        case .rendimiento: return 1.04
        case .longevidad: return 0.98
        case .definicion: return 0.85
        case .volumen: return 1.12
        case .recuperacion: return 1.00
        }
    }

    var proteinGramsPerKg: Double {
        switch self {
        case .rendimiento: return 1.9
        case .longevidad: return 1.8
        case .definicion: return 2.2
        case .volumen: return 2.0
        case .recuperacion: return 1.8
        }
    }

    var strainAdjustmentDelta: Double {
        switch self {
        case .rendimiento: return 0.05
        case .longevidad: return 0.0
        case .definicion: return -0.02
        case .volumen: return 0.03
        case .recuperacion: return -0.12
        }
    }

    var recommendedSleepMode: SleepCoachMode {
        switch self {
        case .rendimiento, .recuperacion: return .peak
        case .longevidad, .volumen, .definicion: return .perform
        }
    }

    var coachSystemDirective: String {
        switch self {
        case .rendimiento:
            return "MODO ACTIVO: RENDIMIENTO. Prioriza periodización de intensidad, recarga de glucógeno y máxima potencia en días verdes."
        case .longevidad:
            return "MODO ACTIVO: LONGEVIDAD. Prioriza ≥150 min/sem en Zona 2, VO2 máx., consistencia del sueño, fibra ≥30g y reducir el Ritmo de Envejecimiento."
        case .definicion:
            return "MODO ACTIVO: DEFINICIÓN. Prioriza saciedad, déficit del 15%, proteína a 2.2 g/kg y preservar fuerza muscular sin sobreentrenar."
        case .volumen:
            return "MODO ACTIVO: VOLUMEN MUSCULAR. Prioriza superávit limpio (+12%), progresión de cargas en Strength Builder y sueño profundo reparador."
        case .recuperacion:
            return "MODO ACTIVO: RECUPERACIÓN. Prioriza bajar estrés simpático, sueño al 100%, hidratación, movilidad y evitar picos de esfuerzo."
        }
    }
}

struct MorningBriefingSnapshot: Equatable {
    let greetingTitle: String
    let recoveryBadge: String
    let sleepSummary: String
    let effortPlanText: String
    let nutritionPlanText: String
    let vitalAlertText: String?
    let deloadAlertText: String?
    let goalMode: GlobalGoalMode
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

// MARK: - Monthly Performance Assessment (MPA 7d/30d/90d) & Longevity Zones (Apartado 1.6)

enum PerformanceAssessmentPeriod: Int, CaseIterable, Identifiable {
    case weekly7d = 7
    case monthly30d = 30
    case quarterly90d = 90

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .weekly7d: return "7 días"
        case .monthly30d: return "30 días (MPA)"
        case .quarterly90d: return "90 días"
        }
    }

    var badgeTitle: String {
        switch self {
        case .weekly7d: return "EVALUACIÓN SEMANAL"
        case .monthly30d: return "EVALUACIÓN MENSUAL (MPA)"
        case .quarterly90d: return "EVALUACIÓN TRIMESTRAL"
        }
    }
}

struct LongevityZoneProgressSnapshot: Equatable {
    let weeklyZone1To3Minutes: Int
    let targetZone1To3Minutes: Int
    let weeklyZone4To5Minutes: Int
    let targetZone4To5Minutes: Int
    let weeklyStrengthSessions: Int
    let targetStrengthSessions: Int
    let weeklyStrengthMinutes: Int
    let overallCompliancePct: Int
}

// MARK: - Sleep Latency, Circadian Alignment & Menstrual Cycle (Apartado 1.7 & 1.8)

struct CircadianAndLatencySnapshot: Equatable {
    let estimatedLatencyMinutes: Int?
    let latencyStatus: String
    let alignmentPct: Int?
    let midpointDeviationMinutes: Int?
    let typicalMidpointLabel: String?
    let lastNightMidpointLabel: String?
    let summaryText: String
}

enum MenstrualCyclePhase: String, Codable, CaseIterable, Identifiable, Hashable {
    case menstrual = "Menstrual"
    case follicular = "Folicular"
    case ovulatory = "Ovulatoria"
    case luteal = "Lútea"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .menstrual: return "drop.circle.fill"
        case .follicular: return "sparkles"
        case .ovulatory: return "sun.max.fill"
        case .luteal: return "moon.circle.fill"
        }
    }
}

struct CycleTrackingSettings: Codable, Equatable, Hashable {
    var isEnabled: Bool = false
    var lastPeriodStartIso: String = ""
    var cycleLengthDays: Int = 28
    var periodDurationDays: Int = 5
}

struct CyclePhaseSnapshot: Equatable {
    let phase: MenstrualCyclePhase
    let dayOfCycle: Int
    let cycleLengthDays: Int
    let daysUntilNextPeriod: Int
    let expectedTempShiftC: Double
    let trainingAdvice: String
    let nutritionAdvice: String
    let isLutealCalibrationActive: Bool
}

// MARK: - Unified Cross-Domain Causal Engine & Auto-Deload Detector (Apartado 2.1 & 2.2)

struct UnifiedCausalInsight: Identifiable, Equatable {
    let id: String
    let categoryBadge: String
    let icon: String
    let title: String
    let impactBadge: String
    let isPositive: Bool
    let detail: String
    let sampleDays: Int
}

struct OvertrainingDeloadAssessment: Equatable {
    let riskLevel: Int // 0 = Óptimo, 1 = Vigilancia, 2 = Descarga Recomendada
    let statusTitle: String
    let acwr: Double
    let hrv3DaySlopeMs: Double
    let recentAvgRpe: Double?
    let triggers: [String]
    let recommendation: String
    let deloadWeightFactor: Double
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

// MARK: - Hyper-Personalization, Proactive Immunity Radar, What-If Simulator, Post-Workout Audit & Adaptive Periodization

struct ProactiveImmunityRadarSnapshot: Equatable {
    let riskLevel: Int // 0 = Óptimo, 1 = Vigilancia Autonómica, 2 = Alerta Temprana Inmunitaria / Sobrecarga
    let headline: String
    let summary: String
    let confidencePct: Int
    let signals: [String]
    let strainReductionPct: Int
    let extraHydrationMl: Int
    let earlierBedtimeMin: Int
    let subjectiveMismatchText: String?

    var hasActiveWarning: Bool {
        riskLevel >= 2
    }
}

struct PersonalSensitivityTwinSnapshot: Equatable {
    let isCalibrated: Bool
    let pairedDaysCount: Int
    let caffeineHalfLifeHours: Double
    let caffeineSensitivityLabel: String
    let recommendedCaffeineCutoffLabel: String
    let optimalDinnerLeadHours: Double
    let personalOptimalSleepHours: Double
    let personalStrainSweetSpot: Double
    let summaryText: String
}

struct WhatIfScenarioInput: Codable, Equatable, Hashable {
    var sleepHours: Double = 7.8
    var alcoholDrinks: Double = 0.0
    var caffeineMg: Double = 95.0
    var caffeineHour: Int = 15
    var dinnerLeadHours: Double = 3.0
    var highStrainSession: Bool = false
    var magnesiumOrSauna: Bool = false
}

struct WhatIfSimulationResult: Codable, Equatable, Hashable {
    let predictedRecoveryPct: Int
    let recoveryDeltaPct: Int
    let hrvDeltaMs: Double
    let deepSleepDeltaMin: Int
    let rhrDeltaBpm: Double
    let residualCaffeineAtBedMg: Double
    let verdictTitle: String
    let explanation: String
    let mitigationSteps: [String]
}

struct PostWorkoutPhysiologyAudit: Equatable {
    let efficiencyLabel: String
    let efficiencyColorHex: UInt64
    let cardiacDriftBpm: Int
    let thermalContributionBpm: Int
    let intensityMatchLabel: String
    let glycogenRefillCarbsG: Int
    let proteinRefillG: Int
    let rehydrationMl: Int
    let sodiumMg: Int
    let summaryText: String
}

struct GoalEventPlan: Codable, Equatable, Hashable, Identifiable {
    let id: String
    var title: String
    var sportFocus: String // Carrera / Resistencia, Fuerza / Hipertrofia, Híbrido / Cross, Definición / Salud
    var targetDateIso: String // yyyy-MM-dd
    var createdAtIso: String
    var notes: String
}

struct AdaptiveMicrocycleDayPlan: Identifiable, Equatable {
    let id: String // dateIso
    let dayShortLabel: String
    let isToday: Bool
    let sessionTitle: String
    let intensityTag: String
    let targetStrainRange: String
    let accentHex: UInt64
}

struct AdaptiveMicrocycleSnapshot: Equatable {
    let plan: GoalEventPlan
    let daysRemaining: Int
    let phaseName: String
    let phaseBadgeColorHex: UInt64
    let todayPrescription: String
    let days: [AdaptiveMicrocycleDayPlan]
}

struct EveningCheckInSnapshot: Equatable {
    let isEveningWindow: Bool
    let headline: String
    let remainingProteinG: Int
    let remainingKcal: Int
    let residualCaffeineMg: Int
    let dinnerCutoffLabel: String
    let recommendedBedtimeLabel: String
    let summaryText: String
}
