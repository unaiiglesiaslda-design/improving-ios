import SwiftUI
import AVFoundation

// MARK: - Open-Meteo Environmental & Thermal Physiology Card (Effort & Recovery)

struct WeatherPhysiologyCard: View {
    var store: ImprovingStore
    var compactForRecovery: Bool = false

    @State private var showCitySheet: Bool = false

    var body: some View {
        Group {
            if let w = store.weatherSnapshot {
                let accent: Color = w.heatStressLevel >= 2
                    ? BevelColors.coralHigh
                    : (w.heatStressLevel == 1 ? BevelColors.amberStart : BevelColors.skyBlue)

                BevelCard(cornerRadius: compactForRecovery ? 18 : 20) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 10) {
                            Image(systemName: w.sfSymbol)
                                .font(.system(size: compactForRecovery ? 15 : 17, weight: .semibold))
                                .foregroundColor(accent)
                                .frame(width: compactForRecovery ? 32 : 36, height: compactForRecovery ? 32 : 36)
                                .background(Circle().fill(accent.opacity(0.15)))

                            VStack(alignment: .leading, spacing: 1.5) {
                                HStack(spacing: 6) {
                                    Text("CLIMA · \(w.cityName.uppercased())")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(BevelColors.textMuted)
                                    if w.estimatedHrDriftBpm >= 4 {
                                        Text("+\(w.estimatedHrDriftBpm) ppm FC")
                                            .font(ImprovingFont.microLabel(9.5))
                                            .foregroundColor(accent)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(accent.opacity(0.14)))
                                    }
                                }
                                Text("\(Int(w.temperatureC.rounded())) °C · \(w.humidityPct)% hum. · UV \(Int(w.uvIndex.rounded())) · \(w.conditionLabel)")
                                    .font(ImprovingFont.cardTitle(compactForRecovery ? 13.5 : 14.5))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.84)
                            }

                            Spacer(minLength: 4)

                            Button {
                                showCitySheet = true
                            } label: {
                                Image(systemName: store.isRefreshingWeather ? "arrow.triangle.2.circlepath" : "location.circle")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundColor(BevelColors.skyBlue)
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(BevelColors.skySoftBg))
                            }
                            .buttonStyle(.plain)
                        }

                        Text(compactForRecovery ? w.recoveryImpactSummary : w.effortImpactSummary)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if !compactForRecovery && (w.extraHydrationMl > 0 || w.strainAdjustmentPct > 0) {
                            HStack(spacing: 8) {
                                if w.extraHydrationMl > 0 {
                                    Label("+\(w.extraHydrationMl) ml agua", systemImage: "drop.fill")
                                        .font(ImprovingFont.caption(11))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.skyBlue)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(BevelColors.skySoftBg))
                                }
                                if w.strainAdjustmentPct > 0 {
                                    Label("Esfuerzo −\(w.strainAdjustmentPct)%", systemImage: "flame.fill")
                                        .font(ImprovingFont.caption(11))
                                        .fontWeight(.semibold)
                                        .foregroundColor(accent)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(accent.opacity(0.14)))
                                }
                                Spacer()
                            }
                        }
                    }
                    .padding(compactForRecovery ? 13 : 15)
                }
            } else {
                Button {
                    showCitySheet = true
                } label: {
                    BevelCard(cornerRadius: 16) {
                        HStack(spacing: 10) {
                            Image(systemName: "sun.max.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(BevelColors.amberStart)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(BevelColors.amberSoftBg))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Activar contexto meteorológico (Open-Meteo)")
                                    .font(ImprovingFont.cardTitle(13))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Gratis y sin API Key · explica deriva de pulso por calor/humedad y ajusta agua")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 11)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $showCitySheet) {
            WeatherCitySetupSheet(store: store, onClose: { showCitySheet = false })
        }
        .task {
            if store.dayOffset == 0 {
                store.refreshWeatherContext(force: false, requestGPS: false)
            }
        }
    }
}

struct WeatherCitySetupSheet: View {
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var cityDraft: String = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                BevelCard(cornerRadius: 18) {
                    VStack(alignment: .leading, spacing: 11) {
                        Text("CLIMA LOCAL CON OPEN-METEO (GRATIS)")
                            .font(ImprovingFont.microLabel(10.5))
                            .foregroundColor(BevelColors.skyBlue)
                        Text("Introduce tu ciudad o usa tu ubicación puntual para obtener temperatura, humedad e índice UV reales sin API Key.")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(BevelColors.textSecondary)

                        TextField("Ej: Madrid, Bilbao, Valencia, Barcelona…", text: $cityDraft)
                            .font(ImprovingFont.body(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                            .onSubmit {
                                store.updateWeatherCity(cityDraft)
                                onClose()
                            }

                        HStack(spacing: 10) {
                            Button {
                                AppHaptics.selection()
                                store.updateWeatherCity(cityDraft)
                                onClose()
                            } label: {
                                Text("Guardar ciudad")
                                    .font(ImprovingFont.caption(13))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                            }

                            Button {
                                AppHaptics.selection()
                                store.weatherCityName = ""
                                store.refreshWeatherContext(force: true, requestGPS: true)
                                onClose()
                            } label: {
                                Label("Usar GPS", systemImage: "location.fill")
                                    .font(ImprovingFont.caption(13))
                                    .fontWeight(.bold)
                                    .foregroundColor(BevelColors.skyBlue)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(BevelColors.skySoftBg))
                            }
                        }

                        if store.weatherSnapshot != nil {
                            Button(role: .destructive) {
                                store.updateWeatherCity("")
                                onClose()
                            } label: {
                                Text("Desactivar clima local")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.coralHigh)
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 4)
                            }
                        }
                    }
                    .padding(15)
                }
                Spacer()
            }
            .padding(16)
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Contexto Meteorológico")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
            .onAppear {
                cityDraft = store.weatherCityName
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Dynamic Strain-Based Carb Cycling Card (Nutrition — v1.19.0 Light & OLED Dark Redesign)

struct DynamicCarbCyclingCard: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore

    var body: some View {
        let _ = colorScheme
        let dyn = store.dynamicStrainNutritionSnapshot
        let pillColors: (bg: Color, fg: Color) = {
            guard dyn.isEnabled else {
                return (AiRedesignPalette.neutralPillBg, AiRedesignPalette.textMuted)
            }
            if dyn.isHighLoad {
                return (AiRedesignPalette.amberPillBg, AiRedesignPalette.amberPillFg)
            }
            if dyn.isRestDay {
                return (AiRedesignPalette.emeraldPillBg, AiRedesignPalette.emeraldPillFg)
            }
            return (AiRedesignPalette.bluePillBg, AiRedesignPalette.bluePillFg)
        }()

        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .center, spacing: 11) {
                    Image(systemName: dyn.phaseIcon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(pillColors.fg)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(pillColors.bg))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("CARB CYCLING")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .tracking(0.5)
                                .foregroundColor(AiRedesignPalette.textMuted)
                            if dyn.isEnabled && (dyn.isHighLoad || dyn.isRestDay) {
                                Text(dyn.phaseTitle)
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(pillColors.fg)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2.5)
                                    .background(Capsule().fill(pillColors.bg))
                            }
                        }
                        Text(dyn.summaryText)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 4)

                    Toggle("", isOn: Binding(
                        get: { store.dynamicStrainNutritionEnabled },
                        set: { store.setDynamicStrainNutrition(enabled: $0) }
                    ))
                    .labelsHidden()
                    .tint(AiRedesignPalette.activeGreen)
                }

                if dyn.isEnabled && dyn.isManualOverrideBlocking {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(AiRedesignPalette.amberPillFg)
                        Text("Tienes metas manuales activas.")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(AiRedesignPalette.amberPillFg)
                        Spacer()
                        Button("Usar automático") {
                            AppHaptics.selection()
                            store.clearCustomNutritionGoals()
                        }
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                        .buttonStyle(.plain)
                    }
                } else if let elec = dyn.electrolyteNote, dyn.isEnabled {
                    Label(elec, systemImage: "drop.fill")
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                }
            }
            .padding(14)
        }
    }
}

// MARK: - Coach Personality Selector & Searchable Insights Archive Sheet (v1.18.0 Light & Dark Redesign)

struct CoachPersonalityAndArchiveSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onOpenSettings: (() -> Void)?
    let onClose: () -> Void

    @State private var selectedTab: Int
    @State private var searchQuery: String = ""
    @State private var sectionFilter: String = "Todos"

    init(
        store: ImprovingStore,
        initialTab: Int = 0,
        onOpenSettings: (() -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.store = store
        self.onOpenSettings = onOpenSettings
        self.onClose = onClose
        _selectedTab = State(initialValue: initialTab)
    }

    private let sectionFilterOptions = ["Todos", "Chat Coach", "Diario", "Resumen del día", "Recuperación", "Esfuerzo", "Sueño", "Fitness"]

    private var filteredArchive: [ArchivedAiInsight] {
        store.archivedAiInsights.filter { item in
            let secOk = sectionFilter == "Todos" || item.sectionTitle == sectionFilter
            let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return secOk }
            let hay = "\(item.headline) \(item.body) \(item.sectionTitle) \(item.dateIso)".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
            let needle = q.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
            return secOk && hay.contains(needle)
        }
    }

    private func toneVisuals(_ tone: CoachPersonalityTone) -> (icon: String, bg: Color, fg: Color) {
        switch tone {
        case .directo:
            return ("bolt", AiRedesignPalette.bluePillBg, AiRedesignPalette.bluePillFg)
        case .cientifico:
            return ("flask", AiRedesignPalette.bluePillBg, AiRedesignPalette.bluePillFg)
        case .empatico:
            return ("heart", AiRedesignPalette.emeraldPillBg, AiRedesignPalette.emeraldPillFg)
        case .entrenador:
            return ("flame", AiRedesignPalette.amberPillBg, AiRedesignPalette.amberPillFg)
        }
    }

    private func archiveSectionStyle(_ title: String) -> (icon: String, color: Color) {
        switch title {
        case "Resumen del día": return ("moon.stars", AiRedesignPalette.primaryAccent)
        case "Diario": return ("moon", AiRedesignPalette.activeGreen)
        case "Chat Coach": return ("sparkles", AiRedesignPalette.primaryAccent)
        case "Recuperación": return ("heart.fill", AiRedesignPalette.activeGreen)
        case "Esfuerzo": return ("flame", AiRedesignPalette.amberPillFg)
        case "Sueño": return ("bed.double", AiRedesignPalette.primaryAccent)
        default: return ("figure.run", AiRedesignPalette.primaryAccent)
        }
    }

    private func formattedInsightDate(_ iso: String) -> String {
        if let dt = AppFormatters.parseIsoDay(iso) {
            let comps = Calendar.current.dateComponents([.year], from: dt)
            return "\(AppFormatters.spanishShortDayMonth(from: dt)) \(comps.year ?? 2026)"
        }
        return iso
    }

    var body: some View {
        let _ = colorScheme

        ZStack {
            AiRedesignPalette.canvas.ignoresSafeArea()

            VStack(spacing: 14) {
                // Custom Header (`<` | Title | `Listo`)
                HStack {
                    AiCircleIconButton(
                        systemName: "chevron.left",
                        size: 40,
                        iconSize: 14,
                        foreground: AiRedesignPalette.textPrimary,
                        action: onClose
                    )
                    Spacer()
                    Text(selectedTab == 0 ? "Estilo del Coach IA" : "Archivo de Insights")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Button(action: onClose) {
                        Text("Listo")
                            .font(ImprovingFont.caption(13.5))
                            .fontWeight(.semibold)
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .background(Capsule().fill(AiRedesignPalette.card))
                            .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)

                // Custom 2-Segment Capsule Tab Switcher (`Personalidad` | `Archivo (N)`)
                HStack(spacing: 4) {
                    segmentTabButton(title: "Personalidad", tag: 0)
                    segmentTabButton(title: "Archivo (\(store.archivedAiInsights.count))", tag: 1)
                }
                .padding(4)
                .background(Capsule().fill(AiRedesignPalette.trackFill))
                .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.7))
                .padding(.horizontal, 16)

                if selectedTab == 0 {
                    personalityTabView
                } else {
                    archiveTabView
                }
            }
        }
        .presentationDetents([.large])
    }

    private func segmentTabButton(title: String, tag: Int) -> some View {
        let isSel = selectedTab == tag
        return Button {
            AppHaptics.selection()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                selectedTab = tag
            }
        } label: {
            Text(title)
                .font(ImprovingFont.caption(13.5))
                .fontWeight(isSel ? .semibold : .medium)
                .foregroundColor(isSel ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(isSel ? AiRedesignPalette.card : Color.clear)
                        .shadow(color: isSel ? AiRedesignPalette.cardShadow : Color.clear, radius: 5, x: 0, y: 1)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(isSel ? AiRedesignPalette.cardBorder : Color.clear, lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
    }

    private var personalityTabView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Personalidad del entrenador")
                    .font(.system(size: 16.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)

                VStack(spacing: 11) {
                    ForEach(CoachPersonalityTone.allCases) { tone in
                        let active = store.coachPersonalityTone == tone
                        let vis = toneVisuals(tone)
                        Button {
                            AppHaptics.selection()
                            store.setCoachPersonality(tone: tone, detail: store.coachDetailLevel)
                        } label: {
                            AiSurfaceCard(
                                cornerRadius: 20,
                                borderColor: active ? AiRedesignPalette.primaryAccent : nil,
                                borderWidth: active ? 1.25 : 0.9
                            ) {
                                HStack(spacing: 13) {
                                    Image(systemName: vis.icon)
                                        .font(.system(size: 16.5, weight: .semibold))
                                        .foregroundColor(active ? AiRedesignPalette.primaryAccentOnSolid : vis.fg)
                                        .frame(width: 42, height: 42)
                                        .background(Circle().fill(active ? AiRedesignPalette.primaryAccent : vis.bg))

                                    VStack(alignment: .leading, spacing: 2.5) {
                                        Text(tone.rawValue)
                                            .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        Text(tone.shortSubtitle)
                                            .font(ImprovingFont.caption(12.5))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                            .lineLimit(2)
                                    }

                                    Spacer(minLength: 6)

                                    if active {
                                        Image(systemName: "checkmark.circle")
                                            .font(.system(size: 19, weight: .medium))
                                            .foregroundColor(AiRedesignPalette.activeGreen)
                                    }
                                }
                                .padding(.horizontal, 15)
                                .padding(.vertical, 14)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("Nivel de detalle")
                    .font(.system(size: 16.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(.top, 4)

                HStack(spacing: 9) {
                    ForEach(CoachDetailLevel.allCases) { lvl in
                        let sel = store.coachDetailLevel == lvl
                        Button {
                            AppHaptics.selection()
                            store.setCoachPersonality(tone: store.coachPersonalityTone, detail: lvl)
                        } label: {
                            Text(lvl.rawValue)
                                .font(ImprovingFont.caption(13.5))
                                .fontWeight(.semibold)
                                .foregroundColor(sel ? AiRedesignPalette.activeGreenOnSolid : AiRedesignPalette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(sel ? AiRedesignPalette.activeGreen : AiRedesignPalette.card))
                                .overlay(Capsule().strokeBorder(sel ? Color.clear : AiRedesignPalette.cardBorder, lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("Aplica al chat con el Coach IA y a las tarjetas de valoración en Hoy, Diario, Esfuerzo, Recuperación y Sueño.")
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .lineSpacing(2)

                // Voice Readout & AI Engine Card
                AiSurfaceCard(cornerRadius: 20) {
                    VStack(spacing: 14) {
                        Toggle(isOn: Binding(
                            get: { store.voiceReadoutAutoEnabled },
                            set: {
                                store.voiceReadoutAutoEnabled = $0
                                if !$0 { CoachVoiceSynthesizer.shared.stop() }
                                store.persistState()
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2.5) {
                                Text("Respuestas por voz")
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text("Lee en español sin cortar tu música.")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                        }
                        .tint(AiRedesignPalette.activeGreen)

                        if let onOpenSettings {
                            Button {
                                AppHaptics.selection()
                                onOpenSettings()
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: "key")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(AiRedesignPalette.primaryAccent)
                                    Text("Motor de IA (Gemini / Apple Int.)")
                                        .font(ImprovingFont.caption(13.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(AiRedesignPalette.isDark ? AiRedesignPalette.primaryAccent : AiRedesignPalette.textPrimary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
    }

    private var archiveTabView: some View {
        VStack(spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                TextField(
                    "",
                    text: $searchQuery,
                    prompt: Text("Buscar en valoraciones pasadas...").foregroundColor(AiRedesignPalette.textSecondary)
                )
                .font(ImprovingFont.body(14))
                .foregroundColor(AiRedesignPalette.textPrimary)
                .tint(AiRedesignPalette.primaryAccent)
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(Capsule().fill(AiRedesignPalette.card))
            .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(sectionFilterOptions, id: \.self) { opt in
                        let sel = sectionFilter == opt
                        let displayOpt = (opt == "Resumen del día") ? "Resumen" : opt
                        Button {
                            AppHaptics.selection()
                            sectionFilter = opt
                        } label: {
                            Text(displayOpt)
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .foregroundColor(sel ? AiRedesignPalette.primaryAccentOnSolid : AiRedesignPalette.textSecondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(sel ? AiRedesignPalette.primaryAccent : AiRedesignPalette.card))
                                .overlay(Capsule().strokeBorder(sel ? Color.clear : AiRedesignPalette.cardBorder, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }

            if filteredArchive.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "archivebox")
                        .font(.system(size: 32))
                        .foregroundColor(AiRedesignPalette.textMuted)
                    Text(store.archivedAiInsights.isEmpty ? "Todavía no hay insights archivados" : "Sin resultados para «\(searchQuery)»")
                        .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text("Cada valoración del Diario, Hoy, Esfuerzo, Recuperación y respuestas del Coach se guardan automáticamente aquí.")
                        .font(ImprovingFont.caption(13))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Spacer()
                }
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredArchive) { item in
                            let secStyle = archiveSectionStyle(item.sectionTitle)
                            AiSurfaceCard(cornerRadius: 20) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 6) {
                                        Image(systemName: secStyle.icon)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(secStyle.color)
                                        Text(item.sectionTitle)
                                            .font(ImprovingFont.caption(12))
                                            .fontWeight(.semibold)
                                            .foregroundColor(secStyle.color)
                                        Spacer()
                                        Text(formattedInsightDate(item.dateIso))
                                            .font(ImprovingFont.caption(11.5))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                        Button {
                                            AppHaptics.selection()
                                            store.deleteArchivedInsight(id: item.id)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 12))
                                                .foregroundColor(AiRedesignPalette.textMuted)
                                                .frame(width: 24, height: 24)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Eliminar valoración")
                                    }
                                    Text(item.headline)
                                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text(item.body)
                                        .font(ImprovingFont.body(13.5))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .lineSpacing(2.5)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(16)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                }
            }
        }
    }
}


// MARK: - Natural Spanish Voice Synthesizer (100% Local AVSpeechSynthesizer + Clean AudioSession Deactivation)

final class CoachVoiceSynthesizer: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = CoachVoiceSynthesizer()

    @Published var speakingMessageId: String? = nil
    private let synthesizer = AVSpeechSynthesizer()
    private var activeUtterance: AVSpeechUtterance? = nil

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggleSpeak(text: String, messageId: String) {
        if speakingMessageId == messageId && synthesizer.isSpeaking {
            stop()
        } else {
            speak(text: text, messageId: messageId)
        }
    }

    func speak(text: String, messageId: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }

        let utterance = AVSpeechUtterance(string: clean)
        utterance.voice = AVSpeechSynthesisVoice(language: "es-ES")
        utterance.rate = 0.51
        utterance.pitchMultiplier = 1.0

        // Register the new active utterance BEFORE stopping the previous one so the old
        // `didCancel` callback never clears `speakingMessageId` for the newly started message!
        activeUtterance = utterance
        speakingMessageId = messageId

        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesizer.speak(utterance)
    }

    func stop() {
        activeUtterance = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        DispatchQueue.main.async {
            self.speakingMessageId = nil
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard self.activeUtterance === utterance else { return }
            self.activeUtterance = nil
            self.speakingMessageId = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard self.activeUtterance === utterance else { return }
            self.activeUtterance = nil
            self.speakingMessageId = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

// MARK: - Proactive 24-48h Immunity, Overreaching & Subjective Sensation Radar Card

struct ProactiveImmunityRadarCard: View {
    var store: ImprovingStore
    var onDismiss: (() -> Void)? = nil

    var body: some View {
        let radar = store.proactiveImmunityRadarSnapshot
        if radar.riskLevel >= 2 {
            let accent: Color = BevelColors.coralHigh

            BevelCard(cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 10) {
                        Image(systemName: "cross.vial.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(accent)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(accent.opacity(0.15)))

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("ALERTA DE POSIBLE ENFERMEDAD")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textMuted)
                                Text("Confianza \(radar.confidencePct)%")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(accent.opacity(0.14)))
                            }
                            Text(radar.headline)
                                .font(ImprovingFont.cardTitle(14))
                                .foregroundColor(BevelColors.textPrimary)
                        }
                        Spacer()
                        if let onDismiss {
                            Button {
                                AppHaptics.selection()
                                onDismiss()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(BevelColors.textMuted)
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Quitar aviso")
                        }
                    }

                    Text(radar.summary)
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !radar.signals.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(radar.signals, id: \.self) { sig in
                                    Text(sig)
                                        .font(ImprovingFont.caption(10.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(accent)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(accent.opacity(0.12)))
                                }
                            }
                        }
                    }

                    if !store.autoDeloadModeActive && radar.riskLevel >= 1 {
                        Button {
                            store.applyImmunityProtectiveProtocol()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "shield.checkered")
                                    .font(.system(size: 11.5, weight: .bold))
                                Text("Aplicar protocolo protector (Descarga + Sueño 100% + Agua)")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.bold)
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(accent))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(accent.opacity(0.35), lineWidth: 0.9)
            )
        }
    }
}

// MARK: - Proactive Evening Check-In Card (20:00+ Night Optimization)

struct EveningCheckInProactiveCard: View {
    var store: ImprovingStore
    let onAskDinnerCoach: () -> Void

    var body: some View {
        let ev = store.eveningCheckInSnapshot
        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 9) {
                    Image(systemName: "moon.haze.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(BevelColors.indigoSoftBg))
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("CIERRE NOCTURNO PROACTIVO")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                        Text(ev.headline)
                            .font(ImprovingFont.cardTitle(13.5))
                            .foregroundColor(BevelColors.textPrimary)
                    }
                    Spacer()
                }

                Text(ev.summaryText)
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(BevelColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if store.isAIEnabled && ev.remainingProteinG > 10 {
                    Button(action: onAskDinnerCoach) {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .bold))
                            Text("Proponer cena para clavar +\(ev.remainingProteinG) g proteína")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.bold)
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(BevelColors.indigoEnd))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(13)
        }
    }
}

// MARK: - Post-Workout AI Physiological Audit Card (WorkoutDetailScreen)

struct PostWorkoutPhysiologyAuditCard: View {
    let audit: PostWorkoutPhysiologyAudit

    var body: some View {
        let accent = Color(hex: audit.efficiencyColorHex)
        BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "bolt.heart.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(accent)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(accent.opacity(0.15)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AUDITORÍA POST-ENTRENO")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                        Text(audit.efficiencyLabel)
                            .font(ImprovingFont.cardTitle(14.5))
                            .foregroundColor(accent)
                    }
                    Spacer()
                }

                Text(audit.summaryText)
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(BevelColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    refillPill(label: "Carbos", value: "+\(audit.glycogenRefillCarbsG) g", color: BevelColors.amberStart)
                    refillPill(label: "Proteína", value: "+\(audit.proteinRefillG) g", color: BevelColors.greenPrimary)
                    refillPill(label: "Rehidratar", value: "+\(audit.rehydrationMl) ml", color: BevelColors.skyBlue)
                    refillPill(label: "Sodio", value: "~\(audit.sodiumMg) mg", color: BevelColors.periwinkleStart)
                }
            }
            .padding(15)
        }
    }

    private func refillPill(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(ImprovingFont.cardTitle(12.5))
                .monospacedDigit()
                .foregroundColor(color)
            Text(label)
                .font(ImprovingFont.caption(10))
                .foregroundColor(BevelColors.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
    }
}
