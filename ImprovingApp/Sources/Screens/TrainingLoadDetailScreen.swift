import SwiftUI

// MARK: - 2. Training Load Detail Screen (v1.19.0 Light & OLED Dark Redesign — EWMA Ribbon + 7-State Breakdown + Resources + AI Pill)

struct TrainingLoadDetailScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let initialTab: TrainingLoadTab
    let onBack: () -> Void

    @State private var selectedTab: TrainingLoadTab = .cardio
    @State private var selectedRange: String = "30 d"
    @State private var windowPageOffset: Int = 0
    @State private var scrubbedPoint: TrainingLoadDayPoint? = nil
    @State private var showInfoSheet: Bool = false
    @State private var selectedResource: FitnessResourceItem? = nil
    @State private var scrollCollapseSignal: Int = 0

    private var spanDays: Int {
        FitnessRangeControlBar.spanDays(for: selectedRange, anchorDate: store.selectedDate)
    }

    private func harmonizedStateColor(_ state: TrainingLoadState) -> Color {
        switch state {
        case .calibrating: return AiRedesignPalette.textMuted
        case .detraining: return AiRedesignPalette.primaryAccent
        case .peaking: return DetailSemanticColors.sleepBlue
        case .maintaining: return AiRedesignPalette.activeGreen
        case .productive: return DetailSemanticColors.recoveryGreen
        case .fatigued: return DetailSemanticColors.strainWarm
        case .overtraining: return DetailSemanticColors.hrCoral
        }
    }

    private var resourcesForTab: [FitnessResourceItem] {
        if selectedTab == .cardio {
            return [
                FitnessResourceItem(
                    id: "res_cardio_basics",
                    badgeIcon: "figure.run",
                    heroTitle: "Carga cardíaca",
                    heroSubtitle: "Fundamentos",
                    cardTitle: "Carga cardíaca",
                    cardDescription: "Entrena con inteligencia optimizando tu carga cardiovascular.",
                    gradientHexA: 0x385468,
                    gradientHexB: 0x5B4B3F,
                    fullGuideBody: "La Carga Cardíaca compara tu esfuerzo cardiovascular agudo de los últimos 7 días frente a tu base crónica de los últimos 28 días. Mantenerte dentro de la banda verde óptima te permite mejorar tu capacidad aeróbica y tu VO₂ máx. sin acumular fatiga innecesaria."
                ),
                FitnessResourceItem(
                    id: "res_cardio_status",
                    badgeIcon: "bicycle",
                    heroTitle: "Estado cardiovascular",
                    heroSubtitle: "Zonas de entreno",
                    cardTitle: "Estado cardiovascular",
                    cardDescription: "Entiende el impacto entre entrenamiento y recuperación.",
                    gradientHexA: 0x263B32,
                    gradientHexB: 0x1D252C,
                    fullGuideBody: "Tus 7 estados (Calibrando, Desentrenamiento, Pico de forma, Manteniéndose, Productivo, Fatigado y Entrenamiento excesivo) reflejan la relación entre carga aguda y crónica. Durante las primeras 3 semanas el sistema muestra Calibrando mientras consolida tu historial real."
                )
            ]
        } else {
            return [
                FitnessResourceItem(
                    id: "res_musc_basics",
                    badgeIcon: "scope",
                    heroTitle: "Carga muscular",
                    heroSubtitle: "Fundamentos",
                    cardTitle: "Carga muscular",
                    cardDescription: "Entrena fuerza con propósito controlando tu volumen y fatiga.",
                    gradientHexA: 0x4A3D36,
                    gradientHexB: 0x23262E,
                    fullGuideBody: "La Carga Muscular integra tus sesiones de fuerza registradas en Apple Salud junto con las series y el volumen (kg) que anotes en Improving. Al respetar la franja óptima verde favoreces la hipertrofia y la fuerza reduciendo el riesgo de sobrecarga articular."
                ),
                FitnessResourceItem(
                    id: "res_musc_fresh",
                    badgeIcon: "battery.75percent",
                    heroTitle: "Frescura muscular",
                    heroSubtitle: "Recuperación",
                    cardTitle: "Frescura muscular",
                    cardDescription: "Descubre qué grupos musculares están recuperados y cuáles necesitan descanso.",
                    gradientHexA: 0x2C3F36,
                    gradientHexB: 0x1B2228,
                    fullGuideBody: "Cada grupo muscular sigue una curva fisiológica de recuperación de 48 a 72 horas según la intensidad, series y volumen del estímulo recibido. Alternar grupos recuperados en verde con descanso en los fatigados maximiza la progresión semanal."
                )
            ]
        }
    }

    var body: some View {
        let _ = colorScheme
        let isCardio = selectedTab == .cardio
        let analysis = store.trainingLoadAnalysis(tab: selectedTab, spanDays: spanDays, windowPageOffset: windowPageOffset)
        let activeLoadVal = scrubbedPoint.map { Int($0.load.rounded()) } ?? analysis.currentLoad
        let activeState = scrubbedPoint?.state ?? analysis.currentState
        let activeOptLow = scrubbedPoint.map { Int($0.optLow.rounded()) } ?? analysis.optimalLow
        let activeOptHigh = scrubbedPoint.map { Int($0.optHigh.rounded()) } ?? analysis.optimalHigh
        let dateSubtitle: String = {
            if let sp = scrubbedPoint { return sp.shortDateLabel }
            return AppFormatters.dMMMyyyy.string(from: store.selectedDate).replacingOccurrences(of: ".", with: "")
        }()

        let aiInsight: MetricFloatingAiInsight = {
            let kindWord = isCardio ? "Carga cardíaca" : "Carga muscular"
            let pill: String
            let shortMsg: String
            if !analysis.hasAnyData {
                pill = isCardio ? "Sin sesiones en el período" : "Sin fuerza registrada"
                shortMsg = "Todavía no hay entrenamientos suficientes en Apple Health o Improving para calcular tu \(kindWord.lowercased()). Sincroniza tus sensores o registra tu próxima sesión."
            } else if activeState == .calibrating {
                pill = isCardio ? "Carga cardíaca provisional" : "Carga muscular en calibración"
                shortMsg = "Tu \(kindWord) actual es \(activeLoadVal) (rango óptimo \(activeOptLow)–\(activeOptHigh)), pero sigue en calibración mientras reúne 21 días de base real."
            } else {
                pill = "\(kindWord): \(activeState.rawValue)"
                shortMsg = "Tu \(kindWord) está en \(activeLoadVal) frente a un rango óptimo de \(activeOptLow)–\(activeOptHigh) (\(activeState.rawValue))."
            }
            return MetricFloatingAiInsight(
                shortPillText: pill,
                expandedHeadline: pill,
                shortExpandedMessage: shortMsg,
                expandedMessage: shortMsg + " Mantener la curva dentro de la franja verde óptima favorece adaptaciones sostenibles semana tras semana.",
                structureIndex: 0,
                variationSeed: 1
            )
        }()

        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. Top Header Bar (X | Title | Info)
                    HStack {
                        AiCircleIconButton(
                            systemName: "xmark",
                            size: 38,
                            iconSize: 13.5,
                            foreground: AiRedesignPalette.textPrimary,
                            action: onBack
                        )
                        Spacer()
                        Text(isCardio ? "Carga cardíaca" : "Carga muscular")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        AiCircleIconButton(
                            systemName: "info.circle",
                            size: 38,
                            iconSize: 15,
                            foreground: AiRedesignPalette.textPrimary,
                            action: { showInfoSheet = true }
                        )
                    }
                    .padding(.top, 6)

                    // 2. Hero Value & Status Row
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(analysis.hasAnyData ? "\(activeLoadVal)" : "--")
                                .font(.system(size: 36, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(analysis.hasAnyData ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                            Text(dateSubtitle)
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(activeState.rawValue)
                                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                .foregroundColor(harmonizedStateColor(activeState))
                            HStack(spacing: 5) {
                                Image(systemName: "water.waves")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(DetailSemanticColors.recoveryGreen)
                                Text("Óptimo: \(activeOptLow)–\(activeOptHigh)")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                        }
                    }

                    // 3. Full-Width 2-Segment Pill Switcher
                    HStack(spacing: 4) {
                        segmentTab("Carga cardíaca", active: isCardio) {
                            AppHaptics.selection()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedTab = .cardio
                                windowPageOffset = 0
                                scrubbedPoint = nil
                            }
                        }
                        segmentTab("Carga muscular", active: !isCardio) {
                            AppHaptics.selection()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedTab = .muscular
                                windowPageOffset = 0
                                scrubbedPoint = nil
                            }
                        }
                    }
                    .padding(4)
                    .background(Capsule().fill(AiRedesignPalette.trackFill))
                    .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))

                    // 4. Unified Chart + Range Control Surface Card
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(spacing: 14) {
                            TrainingLoadOptimalBandChart(
                                points: analysis.points,
                                currentOptLow: activeOptLow,
                                currentOptHigh: activeOptHigh,
                                onPointSelected: { scrubbedPoint = $0 }
                            )

                            FitnessRangeControlBar(
                                selectedRange: $selectedRange,
                                canStepBackward: windowPageOffset < 24,
                                canStepForward: windowPageOffset > 0,
                                onStepBackward: { windowPageOffset = min(windowPageOffset + 1, 24); scrubbedPoint = nil },
                                onStepForward: { windowPageOffset = max(0, windowPageOffset - 1); scrubbedPoint = nil },
                                onRangeChanged: { windowPageOffset = 0; scrubbedPoint = nil }
                            )
                        }
                        .padding(16)
                    }

                    // 5. 7-State Breakdown Table Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text(isCardio ? "Desglose de la carga cardíaca" : "Desglose de la carga muscular")
                            .font(.system(size: 17.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.top, 4)

                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(spacing: 0) {
                                HStack {
                                    Text("Estado").frame(width: 118, alignment: .leading)
                                    Text("Duración").frame(width: 56, alignment: .leading)
                                    Spacer()
                                    Text("%").frame(width: 42, alignment: .trailing)
                                }
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textMuted)
                                .padding(.horizontal, 16)
                                .padding(.top, 14)
                                .padding(.bottom, 10)

                                ForEach(Array(analysis.breakdown.enumerated()), id: \.element.id) { idx, row in
                                    Divider().background(AiRedesignPalette.divider).padding(.horizontal, 16)
                                    let rowBarColor = harmonizedStateColor(row.state)
                                    HStack(spacing: 8) {
                                        Text(row.state.rawValue)
                                            .font(ImprovingFont.body(13.5))
                                            .foregroundColor(row.days > 0 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                            .frame(width: 118, alignment: .leading)
                                            .fixedSize(horizontal: false, vertical: true)

                                        Text("\(row.days)d")
                                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(row.days > 0 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                                            .frame(width: 44, alignment: .leading)

                                        GeometryReader { geo in
                                            let w = max(geo.size.width, 1)
                                            ZStack(alignment: .leading) {
                                                Capsule()
                                                    .fill(AiRedesignPalette.trackFill)
                                                    .frame(height: 6.5)
                                                if row.percent > 0 {
                                                    Capsule()
                                                        .fill(rowBarColor)
                                                        .frame(width: max(7, w * CGFloat(row.percent) / 100.0), height: 6.5)
                                                }
                                            }
                                            .frame(maxHeight: .infinity)
                                        }
                                        .frame(height: 16)

                                        Text("\(row.percent)%")
                                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(row.percent > 0 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                                            .frame(width: 42, alignment: .trailing)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                }
                            }
                            .padding(.bottom, 4)
                        }
                    }

                    // 6. 2-Column Resources Grid (Matches Mockup Light & Dark)
                    resourcesGridSection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 165)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .onVerticalScrollCollapse { scrollCollapseSignal += 1 }

            if store.shouldShowEmbeddedAiMessages {
                FloatingMetricAiCoachOverlay(
                    metricKey: "tl_\(selectedTab.rawValue)_\(selectedRange)_\(windowPageOffset)",
                    metricTitle: isCardio ? "Carga cardíaca" : "Carga muscular",
                    insight: aiInsight,
                    scrollCollapseSignal: scrollCollapseSignal,
                    leadingEmoji: isCardio ? "🚴" : "🏋️"
                )
            }
        }
        .onAppear { selectedTab = initialTab }
        .sheet(isPresented: $showInfoSheet) {
            NavigationStack {
                ScrollView {
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(isCardio ? "¿Cómo se calcula la Carga cardíaca?" : "¿Cómo se calcula la Carga muscular?")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text(isCardio
                                 ? "Improving calcula una media móvil exponencial aguda (7 días) y una base crónica (28 días) a partir de tus entrenamientos reales, zonas de FC y esfuerzo diario de Apple Health. La franja verde representa la ventana óptima (80%–132% de tu carga crónica)."
                                 : "Improving combina tus sesiones de entrenamiento de fuerza importadas desde Apple Health (duración, esfuerzo y calorías) con las series y kilogramos registrados en tu diario de fuerza para calcular tu carga aguda vs. crónica y tu frescura muscular.")
                                .font(ImprovingFont.body(14.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineSpacing(3.5)
                        }
                        .padding(18)
                    }
                    .padding(16)
                }
                .background(AiRedesignPalette.canvas.ignoresSafeArea())
                .navigationTitle("Información")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Cerrar") { showInfoSheet = false } }
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(item: $selectedResource) { item in
            NavigationStack {
                ScrollView {
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 12) {
                                Image(systemName: item.badgeIcon)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.bluePillFg)
                                    .frame(width: 42, height: 42)
                                    .background(Circle().fill(AiRedesignPalette.bluePillBg))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.cardTitle)
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text(item.heroSubtitle)
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(AiRedesignPalette.primaryAccent)
                                }
                            }
                            Text(item.fullGuideBody)
                                .font(ImprovingFont.body(14.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineSpacing(3.5)
                        }
                        .padding(18)
                    }
                    .padding(16)
                }
                .background(AiRedesignPalette.canvas.ignoresSafeArea())
                .navigationTitle(item.cardTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Cerrar") { selectedResource = nil } }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private var resourcesGridSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recursos")
                .font(.system(size: 17.5, weight: .bold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textPrimary)
                .padding(.top, 2)

            HStack(alignment: .top, spacing: 12) {
                ForEach(Array(resourcesForTab.enumerated()), id: \.element.id) { idx, item in
                    let isSecond = idx == 1
                    let iconBg = isSecond ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.bluePillBg
                    let iconFg = isSecond ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.bluePillFg

                    Button {
                        AppHaptics.selection()
                        selectedResource = item
                    } label: {
                        AiSurfaceCard(cornerRadius: 20) {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: item.badgeIcon)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(iconFg)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(iconBg))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.cardTitle)
                                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(item.heroSubtitle)
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(iconFg)
                                }

                                Text(item.cardDescription)
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, minHeight: 158, alignment: .topLeading)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func segmentTab(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: active ? .bold : .medium, design: .rounded))
                .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9.5)
                .background(
                    Capsule()
                        .fill(active ? AiRedesignPalette.card : Color.clear)
                        .shadow(color: active ? AiRedesignPalette.cardShadow : .clear, radius: 4, y: 1)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(active ? AiRedesignPalette.cardBorder : Color.clear, lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
    }
}
