import Foundation

// MARK: - Sectioned Journal Catalog (15 Sections, ~185 Curated Items + Auto-Tracking Metadata)

enum JournalSectionKind: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case howYouFeel = "Cómo te sientes"
    case popular = "Populares"
    case supplements = "Suplementos"
    case food = "Alimentación"
    case drinks = "Bebidas"
    case sleepHabits = "Hábitos de sueño"
    case recoveryPractices = "Prácticas de recuperación"
    case training = "Entrenamiento"
    case mind = "Mente"
    case stressAndLife = "Estrés y vida"
    case environment = "Entorno"
    case healthStatus = "Estado de salud"
    case medications = "Medicamentos"
    case substances = "Sustancias"
    case socialIntimacy = "Vida social e intimidad"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .howYouFeel: return "heart"
        case .popular: return "star"
        case .supplements: return "pills"
        case .food: return "fork.knife"
        case .drinks: return "cup.and.saucer"
        case .sleepHabits: return "bed.double"
        case .recoveryPractices: return "snowflake"
        case .training: return "figure.strengthtraining.traditional"
        case .mind: return "brain.head.profile"
        case .stressAndLife: return "briefcase"
        case .environment: return "moon.stars"
        case .healthStatus: return "heart.text.square"
        case .medications: return "cross.case"
        case .substances: return "cloud"
        case .socialIntimacy: return "person.2"
        }
    }

    /// Sections used to group active habits in the main Diario screen (excludes the curated `.popular` picker alias).
    static var displaySections: [JournalSectionKind] {
        allCases.filter { $0 != .popular }
    }
}

struct JournalCatalogItem: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let emoji: String
    let title: String
    let section: JournalSectionKind
    let isPopular: Bool
    let isDefaultSelected: Bool
    let supportsAutoTrack: Bool
    let autoTrackHint: String?
    let isMoodSpecial: Bool
    let isHydrationSpecial: Bool

    init(
        id: String,
        emoji: String,
        title: String,
        section: JournalSectionKind,
        isPopular: Bool = false,
        isDefaultSelected: Bool = false,
        supportsAutoTrack: Bool = false,
        autoTrackHint: String? = nil,
        isMoodSpecial: Bool = false,
        isHydrationSpecial: Bool = false
    ) {
        self.id = id
        self.emoji = emoji
        self.title = title
        self.section = section
        self.isPopular = isPopular
        self.isDefaultSelected = isDefaultSelected
        self.supportsAutoTrack = supportsAutoTrack
        self.autoTrackHint = autoTrackHint
        self.isMoodSpecial = isMoodSpecial
        self.isHydrationSpecial = isHydrationSpecial
    }
}

enum JournalCatalog {
    static let allItems: [JournalCatalogItem] = [
        // MARK: Cómo te sientes
        JournalCatalogItem(
            id: "mood", emoji: "😊", title: "Cuánto te sientes recuperado",
            section: .howYouFeel, isPopular: false, isDefaultSelected: true,
            isMoodSpecial: true
        ),

        // MARK: Suplementos (Populares + Catálogo completo)
        JournalCatalogItem(id: "magnesium", emoji: "💊", title: "Glicinato de magnesio", section: .supplements, isPopular: true, isDefaultSelected: true),
        JournalCatalogItem(id: "creatine", emoji: "💊", title: "Creatina", section: .supplements, isPopular: true, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Auto · si registras creatina en Nutrición"),
        JournalCatalogItem(id: "fish_oil", emoji: "🐟", title: "Aceite de pescado (omega-3)", section: .supplements, isPopular: true, isDefaultSelected: true),
        JournalCatalogItem(id: "vitamin_d3", emoji: "☀️", title: "Vitamina D3", section: .supplements, isPopular: true),
        JournalCatalogItem(id: "ashwagandha", emoji: "🌿", title: "Ashwagandha", section: .supplements, isPopular: true, isDefaultSelected: true),
        JournalCatalogItem(id: "l_theanine", emoji: "🍵", title: "L-teanina", section: .supplements, isPopular: true),
        JournalCatalogItem(id: "melatonin", emoji: "🌙", title: "Melatonina", section: .supplements, isPopular: true),
        JournalCatalogItem(id: "electrolytes", emoji: "⚡", title: "Electrolitos", section: .supplements, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · bebidas isotónicas / electrolitos en Nutrición"),
        JournalCatalogItem(id: "protein_powder", emoji: "🥤", title: "Proteína en polvo", section: .supplements, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · batido / whey en Nutrición"),
        JournalCatalogItem(id: "multivitamin", emoji: "💊", title: "Multivitamínico", section: .supplements, isPopular: true),
        JournalCatalogItem(id: "spirulina", emoji: "🟢", title: "Espirulina", section: .supplements, isPopular: true),
        JournalCatalogItem(id: "mag_l_threonate", emoji: "💊", title: "L-treonato de magnesio", section: .supplements),
        JournalCatalogItem(id: "mag_citrate", emoji: "💊", title: "Citrato de magnesio", section: .supplements),
        JournalCatalogItem(id: "mag_malate", emoji: "💊", title: "Malato de magnesio", section: .supplements),
        JournalCatalogItem(id: "algae_omega3", emoji: "🌿", title: "Omega-3 de algas", section: .supplements),
        JournalCatalogItem(id: "vitamin_k2", emoji: "💊", title: "Vitamina K2", section: .supplements),
        JournalCatalogItem(id: "vitamin_d3_k2", emoji: "💊", title: "Vitamina D3 + K2", section: .supplements),
        JournalCatalogItem(id: "zinc", emoji: "🛡️", title: "Zinc", section: .supplements),
        JournalCatalogItem(id: "glycine", emoji: "💤", title: "Glicina", section: .supplements),
        JournalCatalogItem(id: "apigenin", emoji: "🌼", title: "Apigenina", section: .supplements),
        JournalCatalogItem(id: "nmn", emoji: "🧬", title: "NMN", section: .supplements),
        JournalCatalogItem(id: "nr_riboside", emoji: "🧬", title: "Ribósido de nicotinamida (NR)", section: .supplements),
        JournalCatalogItem(id: "resveratrol", emoji: "🍇", title: "Resveratrol", section: .supplements),
        JournalCatalogItem(id: "coq10", emoji: "❤️", title: "CoQ10 / ubiquinol", section: .supplements),
        JournalCatalogItem(id: "collagen", emoji: "🦴", title: "Colágeno", section: .supplements, supportsAutoTrack: true, autoTrackHint: "Auto · si registras colágeno en Nutrición"),
        JournalCatalogItem(id: "probiotic", emoji: "🦠", title: "Probiótico", section: .supplements, isDefaultSelected: true),
        JournalCatalogItem(id: "psyllium_husk", emoji: "🌾", title: "Cáscara de psyllium", section: .supplements),
        JournalCatalogItem(id: "iron", emoji: "🩸", title: "Hierro", section: .supplements),
        JournalCatalogItem(id: "vitamin_b12", emoji: "💊", title: "Vitamina B12", section: .supplements),
        JournalCatalogItem(id: "b_complex", emoji: "💊", title: "Complejo B", section: .supplements),
        JournalCatalogItem(id: "vitamin_c", emoji: "🍊", title: "Vitamina C", section: .supplements),
        JournalCatalogItem(id: "taurine", emoji: "⚡", title: "Taurina", section: .supplements),
        JournalCatalogItem(id: "tart_cherry", emoji: "🍒", title: "Cereza ácida", section: .supplements),
        JournalCatalogItem(id: "rhodiola", emoji: "🌱", title: "Rhodiola", section: .supplements),
        JournalCatalogItem(id: "lions_mane", emoji: "🍄", title: "Melena de león", section: .supplements),
        JournalCatalogItem(id: "berberine", emoji: "🌿", title: "Berberina", section: .supplements),
        JournalCatalogItem(id: "turmeric", emoji: "🫚", title: "Curcumina", section: .supplements, isDefaultSelected: true),
        JournalCatalogItem(id: "spermidine", emoji: "🧬", title: "Espermidina", section: .supplements),
        JournalCatalogItem(id: "glucosamine", emoji: "🦴", title: "Glucosamina", section: .supplements),
        JournalCatalogItem(id: "beta_alanine", emoji: "⚡", title: "Beta-alanina", section: .supplements),
        JournalCatalogItem(id: "caffeine_pills", emoji: "💊", title: "Pastillas de cafeína", section: .supplements),
        JournalCatalogItem(id: "nootropic_stack", emoji: "🧠", title: "Combinación nootrópica", section: .supplements),
        JournalCatalogItem(id: "alpha_gpc", emoji: "🧠", title: "Alfa-GPC", section: .supplements),
        JournalCatalogItem(id: "citicoline", emoji: "🧠", title: "Citicolina", section: .supplements),
        JournalCatalogItem(id: "nac", emoji: "💊", title: "NAC", section: .supplements),
        JournalCatalogItem(id: "tmg_betaine", emoji: "💊", title: "TMG (betaína)", section: .supplements),
        JournalCatalogItem(id: "quercetin", emoji: "🍎", title: "Quercetina", section: .supplements),
        JournalCatalogItem(id: "urolithin_a", emoji: "🧬", title: "Urolitina A", section: .supplements),
        JournalCatalogItem(id: "ca_akg", emoji: "🧬", title: "AKG cálcico", section: .supplements),
        JournalCatalogItem(id: "reishi", emoji: "🍄", title: "Reishi", section: .supplements),
        JournalCatalogItem(id: "cordyceps", emoji: "🍄", title: "Cordyceps", section: .supplements),
        JournalCatalogItem(id: "valerian_root", emoji: "🌿", title: "Raíz de valeriana", section: .supplements),
        JournalCatalogItem(id: "cbd", emoji: "🌿", title: "CBD", section: .supplements),
        JournalCatalogItem(id: "gaba", emoji: "🫧", title: "GABA", section: .supplements),
        JournalCatalogItem(id: "five_htp", emoji: "💊", title: "5-HTP", section: .supplements),
        JournalCatalogItem(id: "inositol", emoji: "💊", title: "Inositol", section: .supplements),
        JournalCatalogItem(id: "saffron_extract", emoji: "🌺", title: "Extracto de azafrán", section: .supplements),
        JournalCatalogItem(id: "tongkat_ali", emoji: "🌿", title: "Tongkat ali", section: .supplements),
        JournalCatalogItem(id: "calcium", emoji: "🦴", title: "Calcio", section: .supplements),
        JournalCatalogItem(id: "selenium", emoji: "💊", title: "Selenio", section: .supplements),
        JournalCatalogItem(id: "folate", emoji: "🥬", title: "Folato (metilfolato)", section: .supplements),
        JournalCatalogItem(id: "eaa", emoji: "💪", title: "Aminoácidos esenciales (EAA)", section: .supplements),
        JournalCatalogItem(id: "digestive_enzymes", emoji: "💊", title: "Enzimas digestivas", section: .supplements),
        JournalCatalogItem(id: "l_citrulline", emoji: "🍉", title: "L-citrulina", section: .supplements),
        JournalCatalogItem(id: "pre_workout", emoji: "⚡", title: "Pre-entreno", section: .supplements, supportsAutoTrack: true, autoTrackHint: "Auto · si registras pre-entreno en Nutrición"),
        JournalCatalogItem(id: "greens_powder", emoji: "🥬", title: "Verdes en polvo", section: .supplements),
        JournalCatalogItem(id: "astaxanthin", emoji: "🦐", title: "Astaxantina", section: .supplements),
        JournalCatalogItem(id: "fisetin", emoji: "🍓", title: "Fisetina", section: .supplements),
        JournalCatalogItem(id: "lemon_balm", emoji: "🌿", title: "Melisa", section: .supplements),
        JournalCatalogItem(id: "chlorella", emoji: "🟢", title: "Chlorella", section: .supplements),
        JournalCatalogItem(id: "sulforaphane", emoji: "🥦", title: "Sulforafano", section: .supplements),
        JournalCatalogItem(id: "pqq", emoji: "⚡", title: "PQQ", section: .supplements),
        JournalCatalogItem(id: "alcar", emoji: "🧠", title: "Acetil-L-carnitina (ALCAR)", section: .supplements),
        JournalCatalogItem(id: "ala", emoji: "💊", title: "Ácido alfa lipoico", section: .supplements),
        JournalCatalogItem(id: "glutathione", emoji: "🛡️", title: "Glutatión", section: .supplements),
        JournalCatalogItem(id: "glynac", emoji: "🧬", title: "GlyNAC", section: .supplements),
        JournalCatalogItem(id: "pterostilbene", emoji: "🫐", title: "Pterostilbeno", section: .supplements),
        JournalCatalogItem(id: "ergothioneine", emoji: "🍄", title: "Ergotioneína", section: .supplements),
        JournalCatalogItem(id: "cocoa_flavanols", emoji: "🍫", title: "Flavanoles de cacao", section: .supplements),
        JournalCatalogItem(id: "aged_garlic", emoji: "🧄", title: "Extracto de ajo envejecido", section: .supplements),
        JournalCatalogItem(id: "lutein_zeaxanthin", emoji: "👁️", title: "Luteína y zeaxantina", section: .supplements),
        JournalCatalogItem(id: "colostrum", emoji: "🥛", title: "Calostro", section: .supplements),
        JournalCatalogItem(id: "prebiotic_fiber", emoji: "🌾", title: "Fibra prebiótica", section: .supplements),
        JournalCatalogItem(id: "vitamin_e", emoji: "💊", title: "Vitamina E", section: .supplements),

        // MARK: Alimentación
        JournalCatalogItem(id: "late_meal", emoji: "🍽️", title: "Cena tardía", section: .food, isPopular: true, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Auto · cena < 2,8 h antes de dormir"),
        JournalCatalogItem(id: "time_restricted_eating", emoji: "⏳", title: "Alimentación con horario restringido", section: .food, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · ayuno ≥ 14 h en Nutrición"),
        JournalCatalogItem(id: "protein_goal_met", emoji: "🥩", title: "Objetivo de proteína cumplido", section: .food, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · ≥ 90% de tu meta de proteína"),
        JournalCatalogItem(id: "heavy_dinner", emoji: "🍛", title: "Cena copiosa", section: .food, supportsAutoTrack: true, autoTrackHint: "Auto · cena ≥ 800 kcal"),
        JournalCatalogItem(id: "prolonged_fasting", emoji: "⏱️", title: "Ayuno prolongado", section: .food, supportsAutoTrack: true, autoTrackHint: "Auto · ayuno ≥ 18 h"),
        JournalCatalogItem(id: "added_sugar", emoji: "🍬", title: "Día con mucho azúcar", section: .food, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Auto · ≥ 40 g de azúcar en Nutrición"),
        JournalCatalogItem(id: "high_fiber", emoji: "🥗", title: "Fibra", section: .food, supportsAutoTrack: true, autoTrackHint: "Auto · ≥ 25 g de fibra hoy"),
        JournalCatalogItem(id: "veggie_servings", emoji: "🥦", title: "Raciones de verdura", section: .food, supportsAutoTrack: true, autoTrackHint: "Auto · verduras registradas en Nutrición"),
        JournalCatalogItem(id: "ultraprocessed", emoji: "🍟", title: "Ultraprocesados", section: .food, supportsAutoTrack: true, autoTrackHint: "Auto · ultraprocesados / carnes procesadas en Nutrición"),
        JournalCatalogItem(id: "spicy_night", emoji: "🌶️", title: "Picante por la noche", section: .food, supportsAutoTrack: true, autoTrackHint: "Auto · comida picante tras las 19:30"),
        JournalCatalogItem(id: "red_meat", emoji: "🥩", title: "Carne roja", section: .food, supportsAutoTrack: true, autoTrackHint: "Auto · carne roja registrada en Nutrición"),
        JournalCatalogItem(id: "fermented_foods", emoji: "🫙", title: "Alimentos fermentados", section: .food, supportsAutoTrack: true, autoTrackHint: "Auto · yogur, kéfir, kimchi o kombucha en Nutrición"),
        JournalCatalogItem(id: "fatty_fish", emoji: "🐟", title: "Pescado azul", section: .food, supportsAutoTrack: true, autoTrackHint: "Auto · salmón, sardinas, atún u omega-3 en Nutrición"),
        JournalCatalogItem(id: "dairy", emoji: "🥛", title: "Lácteos", section: .food, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Auto · leche, yogur o queso en Nutrición"),
        JournalCatalogItem(id: "low_carb", emoji: "🥖", title: "Día bajo en carbohidratos", section: .food, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Auto · ≤ 100 g de carbos"),
        JournalCatalogItem(id: "keto", emoji: "🥑", title: "Dieta keto", section: .food, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Auto · ≤ 50 g de carbos (≥ 1.000 kcal)"),
        JournalCatalogItem(id: "high_carb_dinner", emoji: "🍝", title: "Cena rica en carbohidratos", section: .food, supportsAutoTrack: true, autoTrackHint: "Auto · cena ≥ 75 g carbos"),
        JournalCatalogItem(id: "overeating", emoji: "🍽️", title: "Comí de más", section: .food, supportsAutoTrack: true, autoTrackHint: "Auto · calorías ≥ 125% de tu objetivo diario"),
        JournalCatalogItem(id: "apple_cider_vinegar", emoji: "🍎", title: "Vinagre de manzana", section: .food),
        JournalCatalogItem(id: "bed_hungry", emoji: "🌙", title: "Me acosté con hambre", section: .food),

        // MARK: Bebidas
        JournalCatalogItem(id: "caffeine", emoji: "☕", title: "Cafeína", section: .drinks, isPopular: true, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Auto · bebidas con ≥ 25 mg cafeína"),
        JournalCatalogItem(id: "alcohol", emoji: "🍷", title: "Alcohol", section: .drinks, isPopular: true, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Auto · alcohol registrado en Nutrición"),
        JournalCatalogItem(id: "hydration", emoji: "💧", title: "Agua", section: .drinks, isPopular: true, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Sincronizado con Hidratación", isHydrationSpecial: true),
        JournalCatalogItem(id: "green_tea_matcha", emoji: "🍵", title: "Té verde o matcha", section: .drinks, supportsAutoTrack: true, autoTrackHint: "Auto · matcha / té verde en Nutrición"),
        JournalCatalogItem(id: "bedtime_herbal_tea", emoji: "🫖", title: "Infusión antes de dormir", section: .drinks, supportsAutoTrack: true, autoTrackHint: "Auto · infusión / manzanilla tras las 19:00"),
        JournalCatalogItem(id: "energy_drink", emoji: "🥫", title: "Bebida energética", section: .drinks, supportsAutoTrack: true, autoTrackHint: "Auto · bebida energética en Nutrición"),
        JournalCatalogItem(id: "sugary_drinks", emoji: "🥤", title: "Bebidas azucaradas", section: .drinks, supportsAutoTrack: true, autoTrackHint: "Auto · refresco/zumo azucarado"),
        JournalCatalogItem(id: "lots_liquid_bed", emoji: "💦", title: "Mucho líquido antes de dormir", section: .drinks),
        JournalCatalogItem(id: "beetroot_juice", emoji: "🧃", title: "Zumo de remolacha", section: .drinks, supportsAutoTrack: true, autoTrackHint: "Auto · remolacha registrada en Nutrición"),

        // MARK: Hábitos de sueño
        JournalCatalogItem(id: "consistent_bedtime", emoji: "🕰️", title: "Hora de dormir constante", section: .sleepHabits, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · consistencia del sueño ≥ 80%"),
        JournalCatalogItem(id: "wind_down_routine", emoji: "🕯️", title: "Rutina para desconectar", section: .sleepHabits, isPopular: true),
        JournalCatalogItem(id: "morning_sun", emoji: "☀️", title: "Sol por la mañana", section: .sleepHabits, isPopular: true, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Auto · ≥ 15 min de luz natural (Watch)"),
        JournalCatalogItem(id: "screens_before_bed", emoji: "📱", title: "Pantallas antes de dormir", section: .sleepHabits, isPopular: true),
        JournalCatalogItem(id: "mouth_tape", emoji: "🩹", title: "Cinta en la boca", section: .sleepHabits, isPopular: true),
        JournalCatalogItem(id: "nap", emoji: "😴", title: "Siesta", section: .sleepHabits, supportsAutoTrack: true, autoTrackHint: "Auto · siesta ≥ 15 min detectada"),
        JournalCatalogItem(id: "reading_bed", emoji: "📖", title: "Leer antes de dormir", section: .sleepHabits, isDefaultSelected: true),
        JournalCatalogItem(id: "hot_shower_bed", emoji: "🚿", title: "Ducha o baño caliente antes de dormir", section: .sleepHabits),
        JournalCatalogItem(id: "alarm_wake", emoji: "⏰", title: "Me despertó una alarma", section: .sleepHabits, supportsAutoTrack: true, autoTrackHint: "Auto · despertar con Alarma Inteligente del Watch"),
        JournalCatalogItem(id: "slept_in", emoji: "🛌", title: "Dormí hasta tarde", section: .sleepHabits, supportsAutoTrack: true, autoTrackHint: "Auto · despertar ≥ 60 min sobre tu mediana 14 d"),
        JournalCatalogItem(id: "device_bed", emoji: "📲", title: "Móvil en el dormitorio", section: .sleepHabits, isDefaultSelected: true),
        JournalCatalogItem(id: "blue_light_glasses", emoji: "👓", title: "Gafas de luz azul", section: .sleepHabits),
        JournalCatalogItem(id: "dim_lights_night", emoji: "💡", title: "Luces tenues por la noche", section: .sleepHabits),
        JournalCatalogItem(id: "earplugs", emoji: "🎧", title: "Tapones para los oídos", section: .sleepHabits),
        JournalCatalogItem(id: "total_darkness_mask", emoji: "🕶️", title: "Oscuridad total o antifaz", section: .sleepHabits),
        JournalCatalogItem(id: "shared_bed", emoji: "🛏️", title: "Dormí con mi pareja", section: .sleepHabits, isDefaultSelected: true),
        JournalCatalogItem(id: "pet_in_bed", emoji: "🐾", title: "Mascota en la cama", section: .sleepHabits),
        JournalCatalogItem(id: "own_bed", emoji: "🏠", title: "Dormiste en tu cama", section: .sleepHabits),
        JournalCatalogItem(id: "separate_rooms", emoji: "🚪", title: "Habitaciones separadas", section: .sleepHabits),
        JournalCatalogItem(id: "child_in_bed", emoji: "👶", title: "Niño en tu cama", section: .sleepHabits),
        JournalCatalogItem(id: "own_blanket", emoji: "🧣", title: "Manta propia", section: .sleepHabits),
        JournalCatalogItem(id: "white_noise_fan", emoji: "🌬️", title: "Ruido blanco o ventilador", section: .sleepHabits),
        JournalCatalogItem(id: "weighted_blanket", emoji: "🛏️", title: "Manta pesada", section: .sleepHabits),
        JournalCatalogItem(id: "cooling_mattress", emoji: "❄️", title: "Colchón o funda refrigerante", section: .sleepHabits),
        JournalCatalogItem(id: "nasal_strip", emoji: "👃", title: "Tira nasal", section: .sleepHabits),
        JournalCatalogItem(id: "tv_asleep", emoji: "📺", title: "Dormirte con la tele puesta", section: .sleepHabits),
        JournalCatalogItem(id: "same_wake_time", emoji: "🌅", title: "Misma hora de levantarte", section: .sleepHabits, supportsAutoTrack: true, autoTrackHint: "Auto · despertar dentro de ±30 min de tu mediana 14 d"),
        JournalCatalogItem(id: "sleep_interrupt", emoji: "🥱", title: "Interrupción del sueño", section: .sleepHabits, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Auto · ≥ 25 min despierto o ≥ 4 picos"),

        // MARK: Prácticas de recuperación
        JournalCatalogItem(id: "sauna", emoji: "🧖", title: "Sauna", section: .recoveryPractices, isPopular: true),
        JournalCatalogItem(id: "cold_plunge", emoji: "🧊", title: "Inmersión en frío", section: .recoveryPractices, isPopular: true),
        JournalCatalogItem(id: "cold_shower", emoji: "🚿", title: "Ducha fría", section: .recoveryPractices, isPopular: true),
        JournalCatalogItem(id: "stretching_mobility", emoji: "🤸", title: "Estiramientos o movilidad", section: .recoveryPractices, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · sesión de movilidad, pilates o estiramientos"),
        JournalCatalogItem(id: "breathwork", emoji: "🌬️", title: "Ejercicios de respiración", section: .recoveryPractices, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · sesión de respiración / coherencia registrada"),
        JournalCatalogItem(id: "massage", emoji: "💆", title: "Masaje", section: .recoveryPractices),
        JournalCatalogItem(id: "foam_roller", emoji: "🧱", title: "Rodillo de espuma", section: .recoveryPractices),
        JournalCatalogItem(id: "red_light_therapy", emoji: "🔴", title: "Terapia de luz roja", section: .recoveryPractices),
        JournalCatalogItem(id: "compression_boots", emoji: "🥾", title: "Botas de compresión", section: .recoveryPractices),
        JournalCatalogItem(id: "contrast_therapy", emoji: "♨️", title: "Terapia de contraste", section: .recoveryPractices),
        JournalCatalogItem(id: "epsom_salt_bath", emoji: "🛁", title: "Baño con sales de Epsom", section: .recoveryPractices),
        JournalCatalogItem(id: "nsdr_yoga_nidra", emoji: "🧘", title: "NSDR / Yoga Nidra", section: .recoveryPractices, supportsAutoTrack: true, autoTrackHint: "Auto · sesión NSDR o Yoga Nidra registrada"),
        JournalCatalogItem(id: "active_recovery", emoji: "🚶", title: "Recuperación activa", section: .recoveryPractices, supportsAutoTrack: true, autoTrackHint: "Auto · paseo/movilidad suave"),
        JournalCatalogItem(id: "acupuncture", emoji: "🪡", title: "Acupuntura", section: .recoveryPractices),
        JournalCatalogItem(id: "physio", emoji: "🩺", title: "Fisioterapia", section: .recoveryPractices, isDefaultSelected: true),

        // MARK: Entrenamiento
        JournalCatalogItem(id: "rest_day", emoji: "🛋️", title: "Día de descanso", section: .training, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · sin entrenos y esfuerzo ≤ 25%"),
        JournalCatalogItem(id: "late_workout", emoji: "🌃", title: "Entreno tardío", section: .training, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · entreno terminado tras las 20:30"),
        JournalCatalogItem(id: "strength_training", emoji: "🏋️", title: "Entrenamiento de fuerza", section: .training, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · sesión de fuerza ≥ 15 min"),
        JournalCatalogItem(id: "zone2_cardio", emoji: "🟠", title: "Cardio en zona 2", section: .training, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · ≥ 20 min reales en Zona 2"),
        JournalCatalogItem(id: "yoga", emoji: "🧘", title: "Yoga", section: .training, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · sesión de Yoga registrada"),
        JournalCatalogItem(id: "fasted_training", emoji: "⏳", title: "Entreno en ayunas", section: .training, supportsAutoTrack: true, autoTrackHint: "Auto · entreno antes de primera comida"),
        JournalCatalogItem(id: "heavy_leg_day", emoji: "🦵", title: "Día de pierna duro", section: .training, supportsAutoTrack: true, autoTrackHint: "Auto · fuerza de pierna ≥ 30 min u 8+ series"),
        JournalCatalogItem(id: "morning_workout", emoji: "🌅", title: "Entreno por la mañana", section: .training, supportsAutoTrack: true, autoTrackHint: "Auto · entreno iniciado antes de 11:00"),
        JournalCatalogItem(id: "hiit_intervals", emoji: "⚡", title: "HIIT o intervalos", section: .training, supportsAutoTrack: true, autoTrackHint: "Auto · HIIT o ≥ 8 min en Z4–Z5"),
        JournalCatalogItem(id: "long_endurance", emoji: "🏃", title: "Sesión larga de resistencia", section: .training, supportsAutoTrack: true, autoTrackHint: "Auto · cardio continuo ≥ 60 min"),
        JournalCatalogItem(id: "race_competition", emoji: "🏅", title: "Carrera o competición", section: .training, supportsAutoTrack: true, autoTrackHint: "Auto · carrera/torneo en entrenos o Calendario"),
        JournalCatalogItem(id: "post_meal_walk", emoji: "🚶", title: "Paseo después de comer", section: .training, supportsAutoTrack: true, autoTrackHint: "Auto · paseo iniciado 0–90 min tras una comida"),
        JournalCatalogItem(id: "step_goal_met", emoji: "👟", title: "Objetivo de pasos cumplido", section: .training, supportsAutoTrack: true, autoTrackHint: "Auto · meta diaria de pasos alcanzada"),
        JournalCatalogItem(id: "unusual_workout", emoji: "🆕", title: "Entrenamiento nuevo o poco habitual", section: .training),
        JournalCatalogItem(id: "double_session", emoji: "✌️", title: "Doble sesión", section: .training, supportsAutoTrack: true, autoTrackHint: "Auto · ≥ 2 entrenamientos hoy"),
        JournalCatalogItem(id: "heat_training", emoji: "🌡️", title: "Entreno con calor", section: .training, supportsAutoTrack: true, autoTrackHint: "Auto · entreno con ≥ 27 °C"),

        // MARK: Mente
        JournalCatalogItem(id: "meditation", emoji: "🧘", title: "Meditación", section: .mind, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · sesión de meditación / mindfulness registrada"),
        JournalCatalogItem(id: "journaling", emoji: "✍️", title: "Escribir un diario", section: .mind, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · cuando guardas Nota del día"),
        JournalCatalogItem(id: "gratitude_practice", emoji: "🙏", title: "Práctica de gratitud", section: .mind),
        JournalCatalogItem(id: "therapy_session", emoji: "🛋️", title: "Sesión de terapia", section: .mind),
        JournalCatalogItem(id: "time_in_nature", emoji: "🌲", title: "Tiempo en la naturaleza", section: .mind, supportsAutoTrack: true, autoTrackHint: "Auto · senderismo/trail o ≥ 60 min luz natural + entreno"),
        JournalCatalogItem(id: "prayer_spiritual", emoji: "✨", title: "Oración o práctica espiritual", section: .mind),
        JournalCatalogItem(id: "bedtime_todo_list", emoji: "📝", title: "Lista de tareas antes de dormir", section: .mind),
        JournalCatalogItem(id: "phone_free_time", emoji: "📵", title: "Tiempo sin móvil", section: .mind),
        JournalCatalogItem(id: "creative_hobby", emoji: "🎨", title: "Afición creativa", section: .mind),

        // MARK: Estrés y vida
        JournalCatalogItem(id: "travel", emoji: "✈️", title: "Viaje", section: .stressAndLife, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · eventos de viaje en tu Calendario"),
        JournalCatalogItem(id: "social_life", emoji: "🎉", title: "Vida social", section: .stressAndLife, isPopular: true, supportsAutoTrack: true, autoTrackHint: "Auto · eventos sociales en tu Calendario"),
        JournalCatalogItem(id: "major_deadline", emoji: "⏳", title: "Fecha límite importante", section: .stressAndLife),
        JournalCatalogItem(id: "worked_late", emoji: "💻", title: "Trabajé hasta tarde", section: .stressAndLife, supportsAutoTrack: true, autoTrackHint: "Auto · trabajo en Calendario tras las 20:00"),
        JournalCatalogItem(id: "long_workday", emoji: "💼", title: "Jornada larga", section: .stressAndLife, supportsAutoTrack: true, autoTrackHint: "Auto · ≥ 6 h de trabajo/reuniones en Calendario"),
        JournalCatalogItem(id: "jet_lag", emoji: "🌍", title: "Jet lag", section: .stressAndLife),
        JournalCatalogItem(id: "conflict_argument", emoji: "⚡", title: "Discusión o conflicto", section: .stressAndLife),
        JournalCatalogItem(id: "late_night_out", emoji: "🌃", title: "Salida hasta tarde", section: .stressAndLife),
        JournalCatalogItem(id: "woken_by_child", emoji: "👶", title: "Despierto por un niño", section: .stressAndLife),
        JournalCatalogItem(id: "night_shift", emoji: "🌙", title: "Turno de noche", section: .stressAndLife),
        JournalCatalogItem(id: "important_event", emoji: "📅", title: "Evento importante", section: .stressAndLife, supportsAutoTrack: true, autoTrackHint: "Auto · hito importante en tu Calendario"),
        JournalCatalogItem(id: "bad_news_grief", emoji: "🌧️", title: "Malas noticias o duelo", section: .stressAndLife),
        JournalCatalogItem(id: "day_off", emoji: "🌴", title: "Día libre", section: .stressAndLife),
        JournalCatalogItem(id: "on_vacation", emoji: "🏖️", title: "De vacaciones", section: .stressAndLife),

        // MARK: Entorno
        JournalCatalogItem(id: "cool_room", emoji: "❄️", title: "Habitación fresca", section: .environment),
        JournalCatalogItem(id: "hot_room", emoji: "🔥", title: "Habitación calurosa", section: .environment),
        JournalCatalogItem(id: "nocturnal_noise", emoji: "🔊", title: "Ruido nocturno", section: .environment, supportsAutoTrack: true, autoTrackHint: "Auto · ruido nocturno ≥ 50 dB"),
        JournalCatalogItem(id: "high_altitude", emoji: "🏔️", title: "Altitud elevada", section: .environment, supportsAutoTrack: true, autoTrackHint: "Auto · actividad con ≥ 1.500 m de altitud/desnivel"),
        JournalCatalogItem(id: "pollen_pollution", emoji: "🌬️", title: "Polen o contaminación", section: .environment),
        JournalCatalogItem(id: "slept_away_home", emoji: "🏨", title: "Dormí fuera de casa", section: .environment),

        // MARK: Estado de salud
        JournalCatalogItem(id: "illness", emoji: "😷", title: "Enfermo", section: .healthStatus, isPopular: true, isDefaultSelected: true),
        JournalCatalogItem(id: "fever", emoji: "🤒", title: "Fiebre", section: .healthStatus, isDefaultSelected: true, supportsAutoTrack: true, autoTrackHint: "Auto · ΔT nocturna de muñeca ≥ +1,0 °C"),
        JournalCatalogItem(id: "injury", emoji: "🩹", title: "Lesión", section: .healthStatus, isDefaultSelected: true),
        JournalCatalogItem(id: "headache", emoji: "🤕", title: "Dolor de cabeza", section: .healthStatus),
        JournalCatalogItem(id: "muscle_soreness", emoji: "💪", title: "Agujetas / dolor muscular", section: .healthStatus),
        JournalCatalogItem(id: "allergies", emoji: "🤧", title: "Alergias", section: .healthStatus),
        JournalCatalogItem(id: "digestive_discomfort", emoji: "🫧", title: "Malestar digestivo", section: .healthStatus),
        JournalCatalogItem(id: "high_perceived_stress", emoji: "😰", title: "Estrés percibido alto", section: .healthStatus),

        // MARK: Medicamentos
        JournalCatalogItem(id: "hormone_therapy", emoji: "💉", title: "Terapia hormonal (THS/TRT)", section: .medications),
        JournalCatalogItem(id: "antidepressant", emoji: "💊", title: "Antidepresivo", section: .medications),
        JournalCatalogItem(id: "beta_blocker", emoji: "❤️", title: "Betabloqueante", section: .medications),
        JournalCatalogItem(id: "adhd_stimulant", emoji: "💊", title: "Estimulante para el TDAH", section: .medications),
        JournalCatalogItem(id: "glp1_med", emoji: "💉", title: "Medicación GLP-1", section: .medications),
        JournalCatalogItem(id: "antibiotics", emoji: "💊", title: "Antibióticos", section: .medications),
        JournalCatalogItem(id: "cold_flu_meds", emoji: "🤧", title: "Antigripales", section: .medications),
        JournalCatalogItem(id: "bp_meds", emoji: "🩺", title: "Medicación para la tensión", section: .medications),
        JournalCatalogItem(id: "metformin", emoji: "💊", title: "Metformina", section: .medications),
        JournalCatalogItem(id: "pain_meds", emoji: "℞", title: "Medicación para el dolor", section: .medications, isDefaultSelected: true),

        // MARK: Sustancias
        JournalCatalogItem(id: "cigarettes", emoji: "🚬", title: "Cigarrillos", section: .substances),
        JournalCatalogItem(id: "vaping", emoji: "💨", title: "Vapeo", section: .substances),
        JournalCatalogItem(id: "nicotine_pouches", emoji: "📦", title: "Bolsitas de nicotina", section: .substances),
        JournalCatalogItem(id: "cannabis", emoji: "🌿", title: "Cannabis", section: .substances),
        JournalCatalogItem(id: "psychedelics", emoji: "🍄", title: "Psicodélicos", section: .substances),
        JournalCatalogItem(id: "other_rec_drugs", emoji: "⚠️", title: "Otras drogas recreativas", section: .substances),

        // MARK: Vida social e intimidad
        JournalCatalogItem(id: "sexual_activity", emoji: "❣️", title: "Actividad sexual", section: .socialIntimacy, isDefaultSelected: true),
        JournalCatalogItem(id: "quality_time_loved", emoji: "🫂", title: "Tiempo de calidad con los tuyos", section: .socialIntimacy),
        JournalCatalogItem(id: "physical_affection", emoji: "🤍", title: "Afecto físico", section: .socialIntimacy),
        JournalCatalogItem(id: "date_night", emoji: "🥂", title: "Cita", section: .socialIntimacy),
        JournalCatalogItem(id: "called_friends_family", emoji: "📞", title: "Llamé a amigos o familia", section: .socialIntimacy),
        JournalCatalogItem(id: "felt_lonely", emoji: "🌫️", title: "Me sentí solo", section: .socialIntimacy),
        JournalCatalogItem(id: "helped_someone", emoji: "🤝", title: "Ayudé a alguien", section: .socialIntimacy),
    ]

    static let byId: [String: JournalCatalogItem] = Dictionary(allItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    static func items(in section: JournalSectionKind) -> [JournalCatalogItem] {
        if section == .popular {
            return allItems.filter(\.isPopular)
        }
        return allItems.filter { $0.section == section }
    }

    static var defaultSelectedIds: Set<String> {
        Set(allItems.filter(\.isDefaultSelected).map(\.id))
    }

    static var autoTrackableItems: [JournalCatalogItem] {
        allItems.filter(\.supportsAutoTrack)
    }

    static func fuzzyMatch(query: String) -> JournalCatalogItem? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
        guard !q.isEmpty else { return nil }
        if let exactId = byId[q] { return exactId }
        if let exactTitle = allItems.first(where: {
            $0.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")) == q
        }) {
            return exactTitle
        }
        return allItems.first(where: {
            let t = $0.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            return t.contains(q) || q.contains(t)
        })
    }
}
