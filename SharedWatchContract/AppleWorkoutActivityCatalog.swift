import Foundation
#if canImport(HealthKit)
import HealthKit
#endif

// MARK: - Apple HealthKit Complete Activity Catalog & Adaptive Profiles (iOS + watchOS Shared)

enum WorkoutActivityCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case strength = "Fuerza y Funcional"
    case running = "Carrera y Caminata"
    case cycling = "Ciclismo y Multideporte"
    case water = "Agua y Natación"
    case cardio = "Cardio e Intervalos"
    case team = "Deportes de Equipo"
    case racketPrecision = "Raqueta y Precisión"
    case combatOutdoor = "Combate, Invierno y Exterior"
    case mindBody = "Mente, Cuerpo y Recuperación"

    var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .strength: return "dumbbell.fill"
        case .running: return "figure.run"
        case .cycling: return "figure.outdoor.cycle"
        case .water: return "figure.pool.swim"
        case .cardio: return "flame.fill"
        case .team: return "figure.soccer"
        case .racketPrecision: return "figure.tennis"
        case .combatOutdoor: return "figure.boxing"
        case .mindBody: return "figure.mind.and.body"
        }
    }
}

enum WorkoutGpsMode: String, Codable, Equatable, Hashable, Sendable {
    /// Outdoor route/pace/speed tracking enabled by default (running, cycling, hiking, open water swim, etc.).
    case requiredOutdoor
    /// Outdoor GPS available as an optional toggle (soccer, golf, rugby, outdoor tennis, etc.).
    case optionalOutdoor
    /// Indoor / stationary / pool workout with no GPS route.
    case none
}

enum WorkoutSpeedDisplayMode: String, Codable, Equatable, Hashable, Sendable {
    case pacePerKm     // min/km (running, trail, walking, hiking, track)
    case speedKmh      // km/h (cycling, skiing, snowboarding, skating, surfing, sailing)
    case pacePer100m   // min/100m (pool & open-water swimming)
    case pacePer500m   // min/500m (indoor & outdoor rowing)
    case none
}

enum WorkoutLayoutFamily: String, Codable, Equatable, Hashable, Sendable {
    case gpsPace
    case gpsSpeed
    case swimmingPool
    case swimmingOpenWater
    case strength
    case cardioIntervals
    case teamSport
    case mindBody
}

enum WorkoutLocationKind: String, Codable, Equatable, Hashable, Sendable {
    case outdoor
    case indoor
    case unknown
}

enum WorkoutSwimLocationKind: String, Codable, Equatable, Hashable, Sendable {
    case pool
    case openWater
}

/// Complete sport descriptor shared across iPhone (`Improving`) and Apple Watch (`ImprovingWatch`).
/// Every entry maps cleanly to an official Apple `HKWorkoutActivityType`, location, swimming config,
/// GPS behavior, speed/pace format, and adaptive live telemetry layout.
struct AppleWorkoutActivityDefinition: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: String
    let name: String
    let shortWatchName: String
    let searchKeywords: String
    let sfSymbol: String
    let category: WorkoutActivityCategory
    let hkActivityTypeRaw: UInt
    let locationKind: WorkoutLocationKind
    let swimLocationKind: WorkoutSwimLocationKind?
    let gpsMode: WorkoutGpsMode
    let speedMode: WorkoutSpeedDisplayMode
    let layoutFamily: WorkoutLayoutFamily
    let supportsExerciseLogger: Bool
    let supportsManualLaps: Bool
    let lapActionLabel: String
    let isPopular: Bool
    let categoryLabel: String

    var isIndoor: Bool { locationKind == .indoor }
    var isOutdoor: Bool { locationKind == .outdoor }
    var isPoolSwim: Bool { swimLocationKind == .pool }
    var isOpenWaterSwim: Bool { swimLocationKind == .openWater }
    var defaultGpsEnabled: Bool { gpsMode == .requiredOutdoor }
    var supportsGpsToggle: Bool { gpsMode != .none }
    var isStrengthCategory: Bool { layoutFamily == .strength }

    #if canImport(HealthKit)
    var hkActivityType: HKWorkoutActivityType {
        HKWorkoutActivityType(rawValue: hkActivityTypeRaw) ?? .other
    }

    var hkLocationType: HKWorkoutSessionLocationType {
        switch locationKind {
        case .outdoor: return .outdoor
        case .indoor: return .indoor
        case .unknown: return .unknown
        }
    }

    func makeHKWorkoutConfiguration(poolLengthMeters: Double? = nil) -> HKWorkoutConfiguration {
        let cfg = HKWorkoutConfiguration()
        cfg.activityType = hkActivityType
        cfg.locationType = hkLocationType
        if let swim = swimLocationKind {
            switch swim {
            case .pool:
                cfg.swimmingLocationType = .pool
                let clampedLen = min(max(poolLengthMeters ?? 25.0, 10.0), 100.0)
                cfg.lapLength = HKQuantity(unit: .meter(), doubleValue: clampedLen)
            case .openWater:
                cfg.swimmingLocationType = .openWater
            }
        }
        return cfg
    }
    #endif
}

enum AppleWorkoutActivityCatalog {
    /// Full Apple HealthKit activity catalog (87 activities covering every active iOS 17+ / watchOS 10+
    /// `HKWorkoutActivityType` plus indoor/outdoor, pool/open-water, trail, and Padel entries).
    static let all: [AppleWorkoutActivityDefinition] = {
        #if canImport(HealthKit)
        func item(
            _ id: String,
            _ name: String,
            short: String? = nil,
            kw: String = "",
            icon: String,
            cat: WorkoutActivityCategory,
            hk: HKWorkoutActivityType,
            loc: WorkoutLocationKind = .unknown,
            swim: WorkoutSwimLocationKind? = nil,
            gps: WorkoutGpsMode = .none,
            speed: WorkoutSpeedDisplayMode = .none,
            layout: WorkoutLayoutFamily,
            exercises: Bool = false,
            laps: Bool = false,
            lapLabel: String = "Vuelta",
            popular: Bool = false,
            catLabel: String
        ) -> AppleWorkoutActivityDefinition {
            AppleWorkoutActivityDefinition(
                id: id,
                name: name,
                shortWatchName: short ?? name,
                searchKeywords: kw,
                sfSymbol: icon,
                category: cat,
                hkActivityTypeRaw: hk.rawValue,
                locationKind: loc,
                swimLocationKind: swim,
                gpsMode: gps,
                speedMode: speed,
                layoutFamily: layout,
                supportsExerciseLogger: exercises,
                supportsManualLaps: laps,
                lapActionLabel: lapLabel,
                isPopular: popular,
                categoryLabel: catLabel
            )
        }

        return [
            // MARK: 1. Fuerza y Funcional
            item("traditional_strength", "Fuerza tradicional", short: "Fuerza trad.",
                 kw: "gym gimnasio pesas musculacion hipertrofia barra mancuernas weightlifting strength",
                 icon: "figure.strengthtraining.traditional", cat: .strength,
                 hk: .traditionalStrengthTraining, loc: .indoor,
                 layout: .strength, exercises: true, laps: false, popular: true, catLabel: "Fuerza"),
            item("functional_strength", "Fuerza funcional", short: "Fuerza func.",
                 kw: "funcional kettlebell calistenia circuito gym strength functional",
                 icon: "figure.strengthtraining.functional", cat: .strength,
                 hk: .functionalStrengthTraining, loc: .indoor,
                 layout: .strength, exercises: true, laps: false, popular: true, catLabel: "Fuerza"),
            item("cross_training", "Cross-training", short: "Cross-train.",
                 kw: "crossfit wod hibrido hyrox circuito funcional cross training",
                 icon: "figure.cross.training", cat: .strength,
                 hk: .crossTraining, loc: .indoor,
                 layout: .strength, exercises: true, laps: true, lapLabel: "Ronda", popular: false, catLabel: "Fuerza"),
            item("core_training", "Entrenamiento de core", short: "Core",
                 kw: "abdominales abs plancha lumbares tronco core",
                 icon: "figure.core.training", cat: .strength,
                 hk: .coreTraining, loc: .indoor,
                 layout: .strength, exercises: true, laps: false, popular: false, catLabel: "Fuerza"),
            item("prep_recovery", "Preparación y recuperación", short: "Preparación",
                 kw: "calentamiento activacion foam roller descarga movilidad recovery",
                 icon: "figure.cooldown", cat: .strength,
                 hk: .preparationAndRecovery, loc: .indoor,
                 layout: .mindBody, exercises: true, laps: false, popular: false, catLabel: "Movilidad"),

            // MARK: 2. Carrera y Caminata
            item("running_outdoor", "Correr al aire libre", short: "Correr ext.",
                 kw: "running carrera footing trotar calle parque maraton 10k 5k",
                 icon: "figure.run", cat: .running,
                 hk: .running, loc: .outdoor, gps: .requiredOutdoor, speed: .pacePerKm,
                 layout: .gpsPace, laps: true, lapLabel: "Vuelta", popular: true, catLabel: "Carrera"),
            item("trail_running", "Trail running", short: "Trail",
                 kw: "montana sendero correr monte desnivel trail running",
                 icon: "figure.run", cat: .running,
                 hk: .running, loc: .outdoor, gps: .requiredOutdoor, speed: .pacePerKm,
                 layout: .gpsPace, laps: true, lapLabel: "Vuelta", popular: false, catLabel: "Carrera"),
            item("running_indoor", "Correr en cinta", short: "Cinta correr",
                 kw: "treadmill cinta gimnasio interior indoor running",
                 icon: "figure.run", cat: .running,
                 hk: .running, loc: .indoor, gps: .none, speed: .pacePerKm,
                 layout: .cardioIntervals, laps: true, lapLabel: "Serie", popular: true, catLabel: "Carrera"),
            item("walking_outdoor", "Caminar al aire libre", short: "Caminar ext.",
                 kw: "paseo andar caminata pasos walking outdoor",
                 icon: "figure.walk", cat: .running,
                 hk: .walking, loc: .outdoor, gps: .requiredOutdoor, speed: .pacePerKm,
                 layout: .gpsPace, laps: true, lapLabel: "Parcial", popular: true, catLabel: "Caminata"),
            item("walking_indoor", "Caminar en cinta", short: "Caminar cinta",
                 kw: "andar cinta interior indoor walking incline",
                 icon: "figure.walk", cat: .running,
                 hk: .walking, loc: .indoor, gps: .none, speed: .pacePerKm,
                 layout: .cardioIntervals, laps: false, popular: false, catLabel: "Caminata"),
            item("hiking", "Senderismo", short: "Senderismo",
                 kw: "trekking montana ruta caminata sierra hiking",
                 icon: "figure.hiking", cat: .running,
                 hk: .hiking, loc: .outdoor, gps: .requiredOutdoor, speed: .pacePerKm,
                 layout: .gpsPace, laps: true, lapLabel: "Tramo", popular: false, catLabel: "Aire libre"),
            item("track_and_field", "Atletismo (pista)", short: "Atletismo",
                 kw: "pista series velocidad sprint vallas track field",
                 icon: "figure.track.and.field", cat: .running,
                 hk: .trackAndField, loc: .outdoor, gps: .requiredOutdoor, speed: .pacePerKm,
                 layout: .gpsPace, laps: true, lapLabel: "Vuelta", popular: false, catLabel: "Carrera"),
            item("wheelchair_walk", "Silla de ruedas (ritmo paseo)", short: "Silla paseo",
                 kw: "wheelchair silla ruedas paseo",
                 icon: "figure.roll", cat: .running,
                 hk: .wheelchairWalkPace, loc: .outdoor, gps: .requiredOutdoor, speed: .pacePerKm,
                 layout: .gpsPace, laps: true, popular: false, catLabel: "Caminata"),
            item("wheelchair_run", "Silla de ruedas (ritmo carrera)", short: "Silla carrera",
                 kw: "wheelchair silla ruedas carrera",
                 icon: "figure.roll.runningpace", cat: .running,
                 hk: .wheelchairRunPace, loc: .outdoor, gps: .requiredOutdoor, speed: .pacePerKm,
                 layout: .gpsPace, laps: true, popular: false, catLabel: "Carrera"),

            // MARK: 3. Ciclismo y Multideporte
            item("cycling_outdoor", "Bici al aire libre", short: "Bici ext.",
                 kw: "ciclismo bicicleta carretera mtb gravel bike cycling outdoor",
                 icon: "figure.outdoor.cycle", cat: .cycling,
                 hk: .cycling, loc: .outdoor, gps: .requiredOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: true, lapLabel: "Parcial", popular: true, catLabel: "Ciclismo"),
            item("cycling_indoor", "Bici estática / Spinning", short: "Bici indoor",
                 kw: "rodillo spinning ciclo indoor estatica zwift cycling",
                 icon: "figure.indoor.cycle", cat: .cycling,
                 hk: .cycling, loc: .indoor, gps: .none, speed: .speedKmh,
                 layout: .cardioIntervals, laps: true, lapLabel: "Intervalo", popular: true, catLabel: "Ciclismo"),
            item("hand_cycling", "Handbike", short: "Handbike",
                 kw: "hand cycling bicicleta manos",
                 icon: "figure.hand.cycling", cat: .cycling,
                 hk: .handCycling, loc: .outdoor, gps: .requiredOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: true, popular: false, catLabel: "Ciclismo"),
            item("swim_bike_run", "Triatlón (Multideporte)", short: "Triatlón",
                 kw: "triathlon swim bike run duatlon ironman multideporte",
                 icon: "figure.run", cat: .cycling,
                 hk: .swimBikeRun, loc: .outdoor, gps: .requiredOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: true, lapLabel: "Transición", popular: false, catLabel: "Multideporte"),

            // MARK: 4. Agua y Natación
            item("swimming_pool", "Nadar en piscina", short: "Piscina",
                 kw: "natacion piscina largos crol braza espalda swimming pool",
                 icon: "figure.pool.swim", cat: .water,
                 hk: .swimming, loc: .indoor, swim: .pool, gps: .none, speed: .pacePer100m,
                 layout: .swimmingPool, laps: true, lapLabel: "+1 largo", popular: true, catLabel: "Natación"),
            item("swimming_open_water", "Nadar en aguas abiertas", short: "Aguas ab.",
                 kw: "natacion mar lago playa open water swimming exterior aire libre",
                 icon: "figure.open.water.swim", cat: .water,
                 hk: .swimming, loc: .outdoor, swim: .openWater, gps: .requiredOutdoor, speed: .pacePer100m,
                 layout: .swimmingOpenWater, laps: true, lapLabel: "Parcial", popular: true, catLabel: "Natación"),
            item("rowing_indoor", "Remo indoor", short: "Remo indoor",
                 kw: "ergometro concept2 maquina remo rowing indoor",
                 icon: "figure.rower", cat: .water,
                 hk: .rowing, loc: .indoor, gps: .none, speed: .pacePer500m,
                 layout: .cardioIntervals, laps: true, lapLabel: "Parcial", popular: false, catLabel: "Cardio"),
            item("rowing_outdoor", "Remo al aire libre", short: "Remo ext.",
                 kw: "remo agua piragua skiff outdoor rowing",
                 icon: "figure.rower", cat: .water,
                 hk: .rowing, loc: .outdoor, gps: .requiredOutdoor, speed: .pacePer500m,
                 layout: .gpsSpeed, laps: true, lapLabel: "Parcial", popular: false, catLabel: "Agua"),
            item("surfing", "Surf", short: "Surf",
                 kw: "olas tabla bodyboard surfing mar",
                 icon: "figure.surfing", cat: .water,
                 hk: .surfingSports, loc: .outdoor, gps: .requiredOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: true, lapLabel: "Ola", popular: false, catLabel: "Agua"),
            item("paddle_sports", "Kayak / Paddle surf", short: "Paddle / Kayak",
                 kw: "sup piraguismo canoa kayak paddle board",
                 icon: "figure.water.fitness", cat: .water,
                 hk: .paddleSports, loc: .outdoor, gps: .requiredOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: true, popular: false, catLabel: "Agua"),
            item("sailing", "Vela", short: "Vela",
                 kw: "navegar barco velero windsurf kitesurf sailing",
                 icon: "figure.sailing", cat: .water,
                 hk: .sailing, loc: .outdoor, gps: .requiredOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: true, popular: false, catLabel: "Agua"),
            item("water_polo", "Waterpolo", short: "Waterpolo",
                 kw: "waterpolo piscina equipo",
                 icon: "figure.waterpolo", cat: .water,
                 hk: .waterPolo, loc: .indoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Cuarto", popular: false, catLabel: "Agua"),
            item("water_fitness", "Aquagym / Fitness acuático", short: "Aquagym",
                 kw: "aquagym agua piscina water fitness",
                 icon: "figure.water.fitness", cat: .water,
                 hk: .waterFitness, loc: .indoor, gps: .none,
                 layout: .cardioIntervals, laps: false, popular: false, catLabel: "Agua"),
            item("water_sports", "Deportes acuáticos", short: "Acuáticos",
                 kw: "esqui acuatico wakeboard agua water sports",
                 icon: "water.waves", cat: .water,
                 hk: .waterSports, loc: .outdoor, gps: .optionalOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: false, popular: false, catLabel: "Agua"),
            item("underwater_diving", "Buceo / Apnea", short: "Buceo",
                 kw: "submarinismo snorkel apnea diving",
                 icon: "water.waves", cat: .water,
                 hk: .underwaterDiving, loc: .outdoor, gps: .none,
                 layout: .mindBody, laps: true, lapLabel: "Inmersión", popular: false, catLabel: "Agua"),

            // MARK: 5. Cardio e Intervalos
            item("hiit", "HIIT (Alta intensidad)", short: "HIIT",
                 kw: "intervalos tabata circuito alta intensidad cardio quemagrasa",
                 icon: "figure.highintensity.intervaltraining", cat: .cardio,
                 hk: .highIntensityIntervalTraining, loc: .indoor,
                 layout: .cardioIntervals, exercises: true, laps: true, lapLabel: "Intervalo", popular: true, catLabel: "Cardio"),
            item("mixed_cardio", "Cardio mixto", short: "Cardio mixto",
                 kw: "aerobico circuito cardio libre",
                 icon: "figure.mixed.cardio", cat: .cardio,
                 hk: .mixedCardio, loc: .indoor,
                 layout: .cardioIntervals, laps: true, lapLabel: "Intervalo", popular: false, catLabel: "Cardio"),
            item("elliptical", "Elíptica", short: "Elíptica",
                 kw: "maquina eliptica gimnasio cardio",
                 icon: "figure.elliptical", cat: .cardio,
                 hk: .elliptical, loc: .indoor,
                 layout: .cardioIntervals, laps: true, popular: false, catLabel: "Cardio"),
            item("stair_climbing", "Escaladora / StairMaster", short: "Escaladora",
                 kw: "stairmaster escaladora maquina escaleras gym",
                 icon: "figure.stair.stepper", cat: .cardio,
                 hk: .stairClimbing, loc: .indoor,
                 layout: .cardioIntervals, laps: true, popular: false, catLabel: "Cardio"),
            item("stairs", "Subir escaleras", short: "Escaleras",
                 kw: "escaleras gradas peldanos stairs",
                 icon: "figure.stairs", cat: .cardio,
                 hk: .stairs, loc: .unknown,
                 layout: .cardioIntervals, laps: true, lapLabel: "Subida", popular: false, catLabel: "Cardio"),
            item("step_training", "Step", short: "Step",
                 kw: "step aerobico clase",
                 icon: "figure.step.training", cat: .cardio,
                 hk: .stepTraining, loc: .indoor,
                 layout: .cardioIntervals, laps: false, popular: false, catLabel: "Cardio"),
            item("jump_rope", "Saltar a la comba", short: "Comba",
                 kw: "cuerda saltar comba jump rope skipping",
                 icon: "figure.jumprope", cat: .cardio,
                 hk: .jumpRope, loc: .indoor,
                 layout: .cardioIntervals, laps: true, lapLabel: "Round", popular: false, catLabel: "Cardio"),
            item("cardio_dance", "Baile cardio / Zumba", short: "Baile cardio",
                 kw: "zumba baile danza cardio dance fitness",
                 icon: "figure.dance", cat: .cardio,
                 hk: .cardioDance, loc: .indoor,
                 layout: .cardioIntervals, laps: false, popular: false, catLabel: "Cardio"),
            item("social_dance", "Baile social", short: "Baile social",
                 kw: "salsa bachata tango swing baile",
                 icon: "figure.socialdance", cat: .cardio,
                 hk: .socialDance, loc: .indoor,
                 layout: .cardioIntervals, laps: false, popular: false, catLabel: "Cardio"),
            item("fitness_gaming", "Fitness gaming / VR", short: "Fitness VR",
                 kw: "videojuegos vr ring fit beat saber gaming",
                 icon: "gamecontroller.fill", cat: .cardio,
                 hk: .fitnessGaming, loc: .indoor,
                 layout: .cardioIntervals, laps: false, popular: false, catLabel: "Cardio"),

            // MARK: 6. Deportes de Equipo
            item("soccer", "Fútbol", short: "Fútbol",
                 kw: "futbol sala 7 11 soccer partido campo balon",
                 icon: "figure.soccer", cat: .team,
                 hk: .soccer, loc: .outdoor, gps: .optionalOutdoor, speed: .pacePerKm,
                 layout: .teamSport, laps: true, lapLabel: "Parte", popular: true, catLabel: "Deporte"),
            item("basketball", "Baloncesto", short: "Baloncesto",
                 kw: "basket basquet cancha partido basketball",
                 icon: "figure.basketball", cat: .team,
                 hk: .basketball, loc: .indoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Cuarto", popular: false, catLabel: "Deporte"),
            item("volleyball", "Voleibol", short: "Voleibol",
                 kw: "voley voley playa volleyball",
                 icon: "figure.volleyball", cat: .team,
                 hk: .volleyball, loc: .indoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Set", popular: false, catLabel: "Deporte"),
            item("handball", "Balonmano", short: "Balonmano",
                 kw: "balonmano pista handball",
                 icon: "figure.handball", cat: .team,
                 hk: .handball, loc: .indoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Parte", popular: false, catLabel: "Deporte"),
            item("rugby", "Rugby", short: "Rugby",
                 kw: "rugby campo partido",
                 icon: "figure.rugby", cat: .team,
                 hk: .rugby, loc: .outdoor, gps: .optionalOutdoor, speed: .pacePerKm,
                 layout: .teamSport, laps: true, lapLabel: "Parte", popular: false, catLabel: "Deporte"),
            item("american_football", "Fútbol americano", short: "Fútbol amer.",
                 kw: "nfl american football flag",
                 icon: "figure.american.football", cat: .team,
                 hk: .americanFootball, loc: .outdoor, gps: .optionalOutdoor,
                 layout: .teamSport, laps: true, lapLabel: "Cuarto", popular: false, catLabel: "Deporte"),
            item("australian_football", "Fútbol australiano", short: "Fútbol aust.",
                 kw: "afl australian football",
                 icon: "figure.australian.football", cat: .team,
                 hk: .australianFootball, loc: .outdoor, gps: .optionalOutdoor,
                 layout: .teamSport, laps: true, lapLabel: "Cuarto", popular: false, catLabel: "Deporte"),
            item("baseball", "Béisbol", short: "Béisbol",
                 kw: "beisbol baseball partido",
                 icon: "figure.baseball", cat: .team,
                 hk: .baseball, loc: .outdoor, gps: .optionalOutdoor,
                 layout: .teamSport, laps: true, lapLabel: "Entrada", popular: false, catLabel: "Deporte"),
            item("softball", "Sóftbol", short: "Sóftbol",
                 kw: "softbol softball",
                 icon: "figure.softball", cat: .team,
                 hk: .softball, loc: .outdoor, gps: .optionalOutdoor,
                 layout: .teamSport, laps: true, lapLabel: "Entrada", popular: false, catLabel: "Deporte"),
            item("cricket", "Críquet", short: "Críquet",
                 kw: "criquet cricket",
                 icon: "figure.cricket", cat: .team,
                 hk: .cricket, loc: .outdoor, gps: .optionalOutdoor,
                 layout: .teamSport, laps: true, lapLabel: "Over", popular: false, catLabel: "Deporte"),
            item("hockey", "Hockey", short: "Hockey",
                 kw: "hockey hierba hielo patines",
                 icon: "figure.hockey", cat: .team,
                 hk: .hockey, loc: .unknown, gps: .optionalOutdoor,
                 layout: .teamSport, laps: true, lapLabel: "Periodo", popular: false, catLabel: "Deporte"),
            item("lacrosse", "Lacrosse", short: "Lacrosse",
                 kw: "lacrosse campo",
                 icon: "figure.lacrosse", cat: .team,
                 hk: .lacrosse, loc: .outdoor, gps: .optionalOutdoor,
                 layout: .teamSport, laps: true, lapLabel: "Cuarto", popular: false, catLabel: "Deporte"),

            // MARK: 7. Raqueta y Precisión
            item("padel", "Pádel", short: "Pádel",
                 kw: "padel pala pista pareja partido raqueta",
                 icon: "figure.tennis", cat: .racketPrecision,
                 hk: .tennis, loc: .outdoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Set", popular: true, catLabel: "Deporte"),
            item("tennis", "Tenis", short: "Tenis",
                 kw: "tenis raqueta pista partido tennis",
                 icon: "figure.tennis", cat: .racketPrecision,
                 hk: .tennis, loc: .outdoor, gps: .optionalOutdoor,
                 layout: .teamSport, laps: true, lapLabel: "Set", popular: false, catLabel: "Deporte"),
            item("pickleball", "Pickleball", short: "Pickleball",
                 kw: "pickleball pala pista",
                 icon: "figure.tennis", cat: .racketPrecision,
                 hk: .pickleball, loc: .outdoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Set", popular: false, catLabel: "Deporte"),
            item("badminton", "Bádminton", short: "Bádminton",
                 kw: "badminton volante raqueta",
                 icon: "figure.badminton", cat: .racketPrecision,
                 hk: .badminton, loc: .indoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Set", popular: false, catLabel: "Deporte"),
            item("squash", "Squash", short: "Squash",
                 kw: "squash pared raqueta",
                 icon: "figure.squash", cat: .racketPrecision,
                 hk: .squash, loc: .indoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Juego", popular: false, catLabel: "Deporte"),
            item("table_tennis", "Tenis de mesa / Ping-pong", short: "Ping-pong",
                 kw: "ping pong tenis mesa paleta table tennis",
                 icon: "figure.table.tennis", cat: .racketPrecision,
                 hk: .tableTennis, loc: .indoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Set", popular: false, catLabel: "Deporte"),
            item("racquetball", "Raquetbol / Frontón", short: "Frontón",
                 kw: "fronton pelota raquetbol racquetball frontenis",
                 icon: "figure.racquetball", cat: .racketPrecision,
                 hk: .racquetball, loc: .indoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Juego", popular: false, catLabel: "Deporte"),
            item("golf", "Golf", short: "Golf",
                 kw: "golf campo hoyos recorrido",
                 icon: "figure.golf", cat: .racketPrecision,
                 hk: .golf, loc: .outdoor, gps: .optionalOutdoor, speed: .pacePerKm,
                 layout: .teamSport, laps: true, lapLabel: "Hoyo", popular: false, catLabel: "Deporte"),
            item("bowling", "Bolos", short: "Bolos",
                 kw: "bolera bolos bowling",
                 icon: "figure.bowling", cat: .racketPrecision,
                 hk: .bowling, loc: .indoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Partida", popular: false, catLabel: "Deporte"),
            item("curling", "Curling", short: "Curling",
                 kw: "curling hielo",
                 icon: "figure.curling", cat: .racketPrecision,
                 hk: .curling, loc: .indoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "End", popular: false, catLabel: "Deporte"),
            item("archery", "Tiro con arco", short: "Arco",
                 kw: "arco flecha tiro archery",
                 icon: "figure.archery", cat: .racketPrecision,
                 hk: .archery, loc: .outdoor, gps: .none,
                 layout: .teamSport, laps: true, lapLabel: "Tanda", popular: false, catLabel: "Deporte"),
            item("disc_sports", "Deportes de disco / Frisbee", short: "Frisbee",
                 kw: "frisbee ultimate disc golf disco",
                 icon: "figure.disc.sports", cat: .racketPrecision,
                 hk: .discSports, loc: .outdoor, gps: .optionalOutdoor,
                 layout: .teamSport, laps: true, popular: false, catLabel: "Deporte"),

            // MARK: 8. Combate, Invierno y Exterior
            item("boxing", "Boxeo", short: "Boxeo",
                 kw: "saco guantes sparring asaltos boxing",
                 icon: "figure.boxing", cat: .combatOutdoor,
                 hk: .boxing, loc: .indoor,
                 layout: .cardioIntervals, laps: true, lapLabel: "Asalto", popular: false, catLabel: "Combate"),
            item("kickboxing", "Kickboxing / Muay Thai", short: "Kickboxing",
                 kw: "kickboxing muay thai mma patadas saco",
                 icon: "figure.kickboxing", cat: .combatOutdoor,
                 hk: .kickboxing, loc: .indoor,
                 layout: .cardioIntervals, laps: true, lapLabel: "Asalto", popular: false, catLabel: "Combate"),
            item("martial_arts", "Artes marciales", short: "Artes marc.",
                 kw: "karate judo taekwondo bjj jiu jitsu mma krav maga",
                 icon: "figure.martial.arts", cat: .combatOutdoor,
                 hk: .martialArts, loc: .indoor,
                 layout: .cardioIntervals, laps: true, lapLabel: "Round", popular: false, catLabel: "Combate"),
            item("wrestling", "Lucha / Grappling", short: "Lucha",
                 kw: "lucha libre grappling bjj wrestling",
                 icon: "figure.wrestling", cat: .combatOutdoor,
                 hk: .wrestling, loc: .indoor,
                 layout: .cardioIntervals, laps: true, lapLabel: "Asalto", popular: false, catLabel: "Combate"),
            item("fencing", "Esgrima", short: "Esgrima",
                 kw: "esgrima espada florete sable fencing",
                 icon: "figure.fencing", cat: .combatOutdoor,
                 hk: .fencing, loc: .indoor,
                 layout: .cardioIntervals, laps: true, lapLabel: "Asalto", popular: false, catLabel: "Combate"),
            item("climbing", "Escalada / Boulder", short: "Escalada",
                 kw: "rocodromo boulder bloque via montana climbing",
                 icon: "figure.climbing", cat: .combatOutdoor,
                 hk: .climbing, loc: .unknown, gps: .optionalOutdoor,
                 layout: .strength, exercises: true, laps: true, lapLabel: "Vía", popular: false, catLabel: "Deporte"),
            item("gymnastics", "Gimnasia", short: "Gimnasia",
                 kw: "anillas barra gimnasia artistica calistenia",
                 icon: "figure.gymnastics", cat: .combatOutdoor,
                 hk: .gymnastics, loc: .indoor,
                 layout: .strength, exercises: true, laps: false, popular: false, catLabel: "Fuerza"),
            item("downhill_skiing", "Esquí alpino", short: "Esquí alpino",
                 kw: "esqui nieve pistas bajada downhill ski",
                 icon: "figure.skiing.downhill", cat: .combatOutdoor,
                 hk: .downhillSkiing, loc: .outdoor, gps: .requiredOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: true, lapLabel: "Bajada", popular: false, catLabel: "Nieve"),
            item("cross_country_skiing", "Esquí de fondo", short: "Esquí fondo",
                 kw: "esqui fondo travesia nordico cross country ski",
                 icon: "figure.skiing.crosscountry", cat: .combatOutdoor,
                 hk: .crossCountrySkiing, loc: .outdoor, gps: .requiredOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: true, popular: false, catLabel: "Nieve"),
            item("snowboarding", "Snowboard", short: "Snowboard",
                 kw: "snow tabla nieve pistas snowboard",
                 icon: "figure.snowboarding", cat: .combatOutdoor,
                 hk: .snowboarding, loc: .outdoor, gps: .requiredOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: true, lapLabel: "Bajada", popular: false, catLabel: "Nieve"),
            item("snow_sports", "Deportes de nieve", short: "Nieve",
                 kw: "raquetas trineo nieve snow sports",
                 icon: "snowflake", cat: .combatOutdoor,
                 hk: .snowSports, loc: .outdoor, gps: .optionalOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: false, popular: false, catLabel: "Nieve"),
            item("skating", "Patinaje / Skate", short: "Patinaje",
                 kw: "patines hielo linea skate longboard roller skating",
                 icon: "figure.skating", cat: .combatOutdoor,
                 hk: .skatingSports, loc: .outdoor, gps: .optionalOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: true, popular: false, catLabel: "Aire libre"),
            item("equestrian", "Equitación / Hípica", short: "Equitación",
                 kw: "caballo hipica montar equitacion equestrian",
                 icon: "figure.equestrian.sports", cat: .combatOutdoor,
                 hk: .equestrianSports, loc: .outdoor, gps: .optionalOutdoor, speed: .speedKmh,
                 layout: .gpsSpeed, laps: false, popular: false, catLabel: "Aire libre"),
            item("fishing", "Pesca", short: "Pesca",
                 kw: "pescar rio mar fishing",
                 icon: "figure.fishing", cat: .combatOutdoor,
                 hk: .fishing, loc: .outdoor, gps: .optionalOutdoor,
                 layout: .mindBody, laps: false, popular: false, catLabel: "Aire libre"),
            item("hunting", "Caza", short: "Caza",
                 kw: "caza campo hunting",
                 icon: "figure.hunting", cat: .combatOutdoor,
                 hk: .hunting, loc: .outdoor, gps: .optionalOutdoor,
                 layout: .mindBody, laps: false, popular: false, catLabel: "Aire libre"),
            item("play", "Juego activo", short: "Juego activo",
                 kw: "jugar parque recreo play",
                 icon: "figure.play", cat: .combatOutdoor,
                 hk: .play, loc: .unknown, gps: .optionalOutdoor,
                 layout: .teamSport, laps: false, popular: false, catLabel: "Actividad"),

            // MARK: 9. Mente, Cuerpo y Recuperación
            item("yoga", "Yoga", short: "Yoga",
                 kw: "vinyasa hatha ashtanga yoga estiramiento respiracion",
                 icon: "figure.yoga", cat: .mindBody,
                 hk: .yoga, loc: .indoor,
                 layout: .mindBody, laps: false, popular: true, catLabel: "Movilidad"),
            item("pilates", "Pilates", short: "Pilates",
                 kw: "pilates reformer suelo core postura",
                 icon: "figure.pilates", cat: .mindBody,
                 hk: .pilates, loc: .indoor,
                 layout: .mindBody, exercises: true, laps: false, popular: false, catLabel: "Movilidad"),
            item("barre", "Barre", short: "Barre",
                 kw: "barre barra ballet tonificacion",
                 icon: "figure.barre", cat: .mindBody,
                 hk: .barre, loc: .indoor,
                 layout: .mindBody, laps: false, popular: false, catLabel: "Movilidad"),
            item("flexibility", "Flexibilidad / Estiramientos", short: "Estiramientos",
                 kw: "estirar movilidad stretching flexibilidad",
                 icon: "figure.flexibility", cat: .mindBody,
                 hk: .flexibility, loc: .indoor,
                 layout: .mindBody, laps: false, popular: false, catLabel: "Movilidad"),
            item("tai_chi", "Tai Chi", short: "Tai Chi",
                 kw: "taichi tai chi meditacion movimiento",
                 icon: "figure.taichi", cat: .mindBody,
                 hk: .taiChi, loc: .unknown,
                 layout: .mindBody, laps: false, popular: false, catLabel: "Movilidad"),
            item("mind_and_body", "Mente y cuerpo", short: "Mente y cuerpo",
                 kw: "respiracion meditacion calma mind body",
                 icon: "figure.mind.and.body", cat: .mindBody,
                 hk: .mindAndBody, loc: .indoor,
                 layout: .mindBody, laps: false, popular: false, catLabel: "Movilidad"),
            item("cooldown", "Enfriamiento", short: "Enfriamiento",
                 kw: "vuelta calma cooldown estirar post entreno",
                 icon: "figure.cooldown", cat: .mindBody,
                 hk: .cooldown, loc: .unknown,
                 layout: .mindBody, laps: false, popular: false, catLabel: "Movilidad"),
            item("other_workout", "Otro entrenamiento", short: "Otro",
                 kw: "otro generico libre actividad other",
                 icon: "figure.cross.training", cat: .mindBody,
                 hk: .other, loc: .unknown, gps: .optionalOutdoor,
                 layout: .cardioIntervals, exercises: true, laps: true, popular: false, catLabel: "Actividad")
        ]
        #else
        return []
        #endif
    }()

    static let byId: [String: AppleWorkoutActivityDefinition] = {
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    }()

    static var popular: [AppleWorkoutActivityDefinition] {
        all.filter(\.isPopular)
    }

    static var defaultStrength: AppleWorkoutActivityDefinition {
        byId["functional_strength"] ?? all[0]
    }

    static var defaultRunning: AppleWorkoutActivityDefinition {
        byId["running_outdoor"] ?? all[0]
    }

    static func definition(forId id: String?) -> AppleWorkoutActivityDefinition? {
        guard let id, !id.isEmpty else { return nil }
        return byId[id]
    }

    static func activities(in category: WorkoutActivityCategory) -> [AppleWorkoutActivityDefinition] {
        all.filter { $0.category == category }
    }

    static func search(_ query: String) -> [AppleWorkoutActivityDefinition] {
        let trimmed = query
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return all }
        let tokens = trimmed.split(separator: " ").map(String.init)
        return all.filter { item in
            let hay = "\(item.name) \(item.shortWatchName) \(item.category.rawValue) \(item.searchKeywords)"
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            return tokens.allSatisfy { hay.contains($0) }
        }
    }

    #if canImport(HealthKit)
    static func resolve(
        hkActivityType: HKWorkoutActivityType,
        isIndoor: Bool,
        isOpenWater: Bool = false,
        preferredTitle: String? = nil
    ) -> AppleWorkoutActivityDefinition {
        // Explicit custom title match (e.g. "Pádel" or "Trail running")
        if let t = preferredTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            let normT = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            if normT.contains("padel"), let padel = byId["padel"] { return padel }
            if normT.contains("trail"), let trail = byId["trail_running"] { return trail }
        }
        switch hkActivityType {
        case .swimming:
            return (isOpenWater || !isIndoor) ? (byId["swimming_open_water"] ?? all[0]) : (byId["swimming_pool"] ?? all[0])
        case .running:
            return isIndoor ? (byId["running_indoor"] ?? all[0]) : (byId["running_outdoor"] ?? all[0])
        case .walking:
            return isIndoor ? (byId["walking_indoor"] ?? all[0]) : (byId["walking_outdoor"] ?? all[0])
        case .cycling:
            return isIndoor ? (byId["cycling_indoor"] ?? all[0]) : (byId["cycling_outdoor"] ?? all[0])
        case .rowing:
            return isIndoor ? (byId["rowing_indoor"] ?? all[0]) : (byId["rowing_outdoor"] ?? all[0])
        default:
            if let exact = all.first(where: { $0.hkActivityTypeRaw == hkActivityType.rawValue }) {
                return exact
            }
            return byId["other_workout"] ?? all[0]
        }
    }

    static func resolve(from configuration: HKWorkoutConfiguration, preferredTitle: String? = nil) -> AppleWorkoutActivityDefinition {
        let isIndoor = (configuration.locationType == .indoor)
        let isOpenWater = (configuration.swimmingLocationType == .openWater)
        return resolve(
            hkActivityType: configuration.activityType,
            isIndoor: isIndoor,
            isOpenWater: isOpenWater,
            preferredTitle: preferredTitle
        )
    }
    #endif
}

// MARK: - Bidirectional Remote Workout Command (iPhone -> Apple Watch)

/// Commands sent from iPhone (`WatchConnectivityBridge`) to Apple Watch (`WatchStore` / `WatchWorkoutManager`)
/// to coordinate launching, pausing, resuming, finishing, discarding, lapping, and toggling Pro 100 Hz IMU streaming.
struct WatchWorkoutRemoteCommand: Codable, Equatable, Sendable {
    static let userInfoKey = "improving_watch_workout_cmd_json"

    enum Action: String, Codable, Equatable, Sendable {
        case start
        case pause
        case resume
        case finish
        case discard
        case markLap
        case setProImuStreaming
        case syncExerciseName
    }

    var commandId: String
    var action: Action
    var sessionId: String
    var activityCatalogId: String?
    var workoutTitle: String?
    var hkActivityTypeRaw: UInt?
    var isIndoor: Bool?
    var isOpenWater: Bool?
    var poolLengthMeters: Double?
    var startedAtEpoch: Double?
    var proImuEnabled: Bool?
    var exerciseName: String?
    var rpe: Int?
    var createdAt: Date

    init(
        commandId: String = UUID().uuidString,
        action: Action,
        sessionId: String,
        activityCatalogId: String? = nil,
        workoutTitle: String? = nil,
        hkActivityTypeRaw: UInt? = nil,
        isIndoor: Bool? = nil,
        isOpenWater: Bool? = nil,
        poolLengthMeters: Double? = nil,
        startedAtEpoch: Double? = nil,
        proImuEnabled: Bool? = nil,
        exerciseName: String? = nil,
        rpe: Int? = nil,
        createdAt: Date = Date()
    ) {
        self.commandId = commandId
        self.action = action
        self.sessionId = sessionId
        self.activityCatalogId = activityCatalogId
        self.workoutTitle = workoutTitle
        self.hkActivityTypeRaw = hkActivityTypeRaw
        self.isIndoor = isIndoor
        self.isOpenWater = isOpenWater
        self.poolLengthMeters = poolLengthMeters
        self.startedAtEpoch = startedAtEpoch
        self.proImuEnabled = proImuEnabled
        self.exerciseName = exerciseName
        self.rpe = rpe
        self.createdAt = createdAt
    }

    func encodedUserInfo() -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return [Self.userInfoKey: data]
    }

    static func decode(from userInfo: [String: Any]) -> WatchWorkoutRemoteCommand? {
        guard let data = userInfo[Self.userInfoKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchWorkoutRemoteCommand.self, from: data)
    }
}
