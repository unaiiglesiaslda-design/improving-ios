import SwiftUI
import AppleWatchReader

// MARK: - Top Detail Modal Sheet Header

struct DetailSheetHeader: View {
    let title: String
    let onBack: () -> Void
    var rightSystemIcon: String? = nil
    var onRightAction: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onBack) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(BevelColors.textPrimary)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(BevelColors.glassChromeFill))
                    .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
            }
            Spacer()
            Text(title)
                .font(ImprovingFont.sectionTitle(16.5))
                .foregroundColor(BevelColors.textPrimary)
                .lineLimit(1)
            Spacer()
            if let icon = rightSystemIcon {
                Button {
                    onRightAction?()
                } label: {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(BevelColors.textPrimary)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(BevelColors.glassChromeFill))
                        .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                }
            } else {
                Spacer().frame(width: 38)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

// MARK: - Metric Methodology Guide Sheet (P1 — Real info.circle Explanation per Pillar)

enum PillarInfoKind: String, Identifiable {
    case strain
    case recovery
    case sleep
    case stress
    case energy
    case biologicalAge

    var id: String { rawValue }

    var navTitle: String {
        switch self {
        case .strain: return "Guía de Esfuerzo"
        case .recovery: return "Guía de Recuperación"
        case .sleep: return "Guía de Sueño"
        case .stress: return "Guía de Estrés"
        case .energy: return "Guía de Energía"
        case .biologicalAge: return "Edad Biológica"
        }
    }

    var headline: String {
        switch self {
        case .strain: return "Cómo se calcula tu Esfuerzo (0–100% y Strain 0–21)"
        case .recovery: return "Cómo se calcula tu Recuperación autonómica"
        case .sleep: return "Cómo se calcula tu Puntuación del Sueño"
        case .stress: return "Cómo medimos tu Estrés fisiológico"
        case .energy: return "Cómo funciona tu Batería Corporal"
        case .biologicalAge: return "Cómo estimamos tu Edad Biológica"
        }
    }

    var accent: Color {
        switch self {
        case .strain: return BevelColors.amberStart
        case .recovery: return BevelColors.greenPrimary
        case .sleep: return BevelColors.periwinkleStart
        case .stress: return BevelColors.tealLow
        case .energy: return BevelColors.limeStart
        case .biologicalAge: return BevelColors.bioTeal
        }
    }

    var summary: String {
        switch self {
        case .strain:
            return "Evalúa la carga cardiovascular y muscular acumulada en el día usando un modelo logarítmico tipo Banister TRIMP calibrado a tu FC máxima (fórmula de Tanaka), zonas cardíacas, calorías activas y sesiones registradas."
        case .recovery:
            return "Mide cuán preparado está tu sistema nervioso para asimilar carga comparando tu VFC nocturna (RMSSD/SDNN) y FC en reposo frente a tu propia línea base móvil de 60 días, ajustado por frecuencia respiratoria, SpO₂ y temperatura."
        case .sleep:
            return "Combina tu duración neta frente a tu meta fisiológica personalizada, la proporción de fases reparadoras (Sueño profundo y REM), la eficiencia en cama, la continuidad y el descenso nocturno de la frecuencia cardíaca."
        case .stress:
            return "Analiza tus muestras intradía de pulso, movimiento y VFC en bloques de 5 minutos para estimar la activación del sistema nervioso simpático en 4 bandas (0–25 descanso, 26–50 bajo, 51–75 moderado, 76–100 alto)."
        case .energy:
            return "Integra una curva continua de 24 horas entre días: se recarga durante el sueño reparador (incluso si el Apple Watch está en modo ahorro) y se descarga en función del estrés sostenido, el esfuerzo y los entrenamientos."
        case .biologicalAge:
            return "Integra tus promedios reales de 30 días (sueño, actividad, VO₂ máx., FC en reposo, VFC y composición corporal) junto con tus analíticas de sangre frente a referencias clínicas ajustadas a tu edad cronológica y sexo."
        }
    }

    var bullets: [(icon: String, title: String, detail: String)] {
        switch self {
        case .strain:
            return [
                ("target", "Zona óptima personalizada y continua", "Combina de forma continua tu Recuperación de hoy con tu media real de Esfuerzo de 28 días, tu Carga Cardíaca (EWMA) y tu deuda de sueño."),
                ("heart.fill", "Zonas Z1–Z5", "Los minutos en zonas altas (Z4–Z5) suman exponencialmente más carga que actividad ligera."),
                ("dumbbell.fill", "Fuerza + Cardio", "Combina sesiones de gimnasio, volumen en kg y carga cardiovascular.")
            ]
        case .recovery:
            return [
                ("waveform.path.ecg", "Línea base personal (60 d)", "No te compara con promedios genéricos sino contra tus propias noches recientes."),
                ("checkmark.seal.fill", "Escala semafórica", "Verde (67–100%) listo para exigirte · Ámbar (34–66%) entreno moderado · Rojo (<34%) prioriza descanso."),
                ("applewatch", "Resiliencia en modo ahorro", "Si faltan sensores puntuales, recalcula con las señales reales disponibles sin inventar datos.")
            ]
        case .sleep:
            return [
                ("bed.double.fill", "Sueño neto vs en cama", "Solo cuenta el tiempo realmente dormido; los despertares reducen la eficiencia."),
                ("moon.stars.fill", "Fases reparadoras", "Profundo repara tejido muscular y sistema inmune; REM consolida memoria y foco."),
                ("alarm.fill", "Deuda de sueño", "Suma las horas faltantes para recomendarte tu hora óptima de acostarte hoy.")
            ]
        case .stress:
            return [
                ("waveform.path", "Resolución cada 5 min", "Detecta picos de activación por reuniones, cafeína, digestiones pesadas o entrenos."),
                ("moon.zzz.fill", "Estrés nocturno", "Un estrés bajo durante el sueño (<18) acelera la recarga de tu Batería Corporal."),
                ("lungs.fill", "Nota fisiológica", "El estrés fisiológico también sube al entrenar o comer copiosamente; no siempre es estrés mental.")
            ]
        case .energy:
            return [
                ("battery.100percent.bolt", "Continuidad entre días", "Tu batería a las 00:00 parte exactamente del nivel con el que cerraste ayer."),
                ("arrow.up.circle.fill", "Recarga nocturna", "Un sueño eficiente con buena recuperación puede sumar entre +35% y +65% de carga."),
                ("flame.fill", "Descarga activa", "Entrenamientos intensos y picos prolongados de estrés consumen reservas más rápido.")
            ]
        case .biologicalAge:
            return [
                ("heart.circle.fill", "Ponderación dinámica 100 % real", "Sin analítica, tus sensores (sueño, VFC, FCR, VO₂ máx., actividad y cuerpo) llevan el 100 % del peso para mostrar tu edad real sin penalización. Al subir analítica, el modelo reequilibra los pilares (75 % sensores + analítica) para sumar con total transparencia."),
                ("cross.case.fill", "Analíticas de sangre (tipo PhenoAge)", "Evalúa la posición clínica real de cada biomarcador (HbA1c, glucosa, PCR, HDL/LDL/ApoB, función renal/hepática, vitamina D) ajustando de forma real hasta −3,5 / +4,5 años."),
                ("scalemass.fill", "Actualización viva", "Mejora progresivamente al sostener 30+ días de buen sueño, pasos, VFC, VO₂ máx. y biomarcadores en rango óptimo.")
            ]
        }
    }
}

struct MetricMethodologyInfoSheet: View {
    let kind: PillarInfoKind
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(kind.headline)
                                .font(ImprovingFont.sectionTitle(18))
                                .foregroundColor(BevelColors.textPrimary)
                            Text(kind.summary)
                                .font(ImprovingFont.body(14))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(16)
                    }

                    ForEach(Array(kind.bullets.enumerated()), id: \.offset) { _, b in
                        BevelCard(cornerRadius: 18) {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: b.icon)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(kind.accent)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(kind.accent.opacity(0.15)))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(b.title)
                                        .font(ImprovingFont.cardTitle(14.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text(b.detail)
                                        .font(ImprovingFont.body(13))
                                        .foregroundColor(BevelColors.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle(kind.navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 1. Esfuerzo Detail Screen

struct EsfuerzoScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    let onOpenTrend: (EffortTrendItem) -> Void
    var onOpenWorkout: ((EffortEventItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var showInfoSheet: Bool = false

    var body: some View {
        let avail = store.dataAvailability
        let totalActiveMin = store.workoutsToday.reduce(0) { $0 + $1.durationMin }
        let activeTimeText: String = {
            if totalActiveMin > 0 {
                return "\(totalActiveMin / 60) h \(String(format: "%02d", totalActiveMin % 60)) min"
            }
            return "--"
        }()

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                AtmosphericHeroHeader(
                    title: "Esfuerzo",
                    subtitle: store.dateLabel,
                    style: .strain,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    canGoNextDay: store.dayOffset > 0,
                    onRightPrimary: { showShareSheet = true },
                    onRightSecondary: { showInfoSheet = true }
                ) {
                    BevelRecessedRingGauge(
                        progress: store.displayEffortProgress,
                        centerText: store.displayEffortCenterText,
                        label: "",
                        kind: .strain,
                        size: 170,
                        strokeWidth: 16,
                        subLabel: "Objetivo: \(store.displayEffortTargetRangeText)",
                        centerSubtitle: store.strainStatusText,
                        targetRange: store.optimalEffortRange,
                        hasData: avail.hasStrainData,
                        showZeroBaselineArc: true
                    )
                }
                .padding(.bottom, 2)

                Group {
                    HStack(spacing: 12) {
                        HeaderedMetricCard(
                            icon: "flame.fill",
                            title: "Strain (0–21)",
                            value: String(format: "%.1f", locale: Locale(identifier: "es_ES"), avail.hasStrainData ? store.strain21 : 0.0)
                        )
                        HeaderedMetricCard(icon: "clock.fill", title: "Tiempo activo", value: totalActiveMin > 0 ? activeTimeText : "0 min")
                    }

                    HStack(spacing: 7) {
                        Image(systemName: "scope")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(BevelColors.amberStart)
                        Text(store.effortTargetCalibrationCaption)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(BevelColors.card))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))

                    if avail.hasStrainData, let bd = store.dailyStrainBreakdownToday {
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Desglose del esfuerzo (\(store.strainPercent)%)")
                                        .font(ImprovingFont.cardTitle(14))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Spacer()
                                    if let steps = store.stepsCount, steps > 0 {
                                        Text("\(steps) pasos")
                                            .font(ImprovingFont.caption(11.5))
                                            .monospacedDigit()
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                HStack(spacing: 8) {
                                    effortBreakdownPill(
                                        title: "Entrenos",
                                        value: "+\(bd.workoutsPctPoints)%",
                                        detail: store.workoutsToday.isEmpty ? "Ninguno" : "\(store.workoutsToday.count) ses.",
                                        accent: BevelColors.amberStart
                                    )
                                    effortBreakdownPill(
                                        title: "Zonas FC",
                                        value: "+\(bd.zonesPctPoints)%",
                                        detail: "\(bd.activeZoneMinutes)m Z1–5",
                                        accent: BevelColors.skyBlue
                                    )
                                    effortBreakdownPill(
                                        title: "Pasivo (NEAT)",
                                        value: "+\(bd.passivePctPoints)%",
                                        detail: "\(bd.nonWorkoutKcal) kcal",
                                        accent: BevelColors.greenPrimary
                                    )
                                }
                            }
                            .padding(14)
                        }
                    }

                    LiveAiCoachingCard(section: .esfuerzo, store: store)

                    // Contexto meteorológico real (Open-Meteo gratis): Tª, humedad, UV, deriva FC y agua extra
                    if store.dayOffset == 0 {
                        WeatherPhysiologyCard(store: store, compactForRecovery: false)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Cronología del esfuerzo")
                            .font(ImprovingFont.sectionTitle(18))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("\(store.workoutsToday.count) evento(s)")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(BevelColors.textMuted)
                    }

                    BevelCard(cornerRadius: 20) {
                        VStack(spacing: 14) {
                            if store.workoutsToday.isEmpty {
                                let emptyText = (avail.hasStrainData && store.strainPercent > 0)
                                    ? "Sin entrenamientos registrados hoy · El \(store.strainPercent)% actual proviene de tu actividad cotidiana y zonas de FC."
                                    : "Sin esfuerzo registrado todavía · Tu rango óptimo hoy es \(store.effortTargetRangeText)."
                                Text(emptyText)
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                ForEach(store.workoutsToday) { w in
                                    Button {
                                        onOpenWorkout?(w)
                                    } label: {
                                        let st = WorkoutSportStyle.resolve(title: w.title, category: w.categoryLabel)
                                        HStack(spacing: 12) {
                                            Image(systemName: st.icon)
                                                .font(.system(size: 16, weight: .bold))
                                                .foregroundColor(st.fg)
                                                .frame(width: 40, height: 40)
                                                .background(Circle().fill(st.bg))
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(w.timeRange).font(ImprovingFont.caption(11.5)).foregroundColor(BevelColors.textMuted)
                                                Text(w.title).font(ImprovingFont.cardTitle(15)).foregroundColor(BevelColors.textPrimary)
                                                let parts = [
                                                    "○ \(w.strainPct)%",
                                                    w.kcal > 0 ? "🔥 \(w.kcal) kcal" : nil,
                                                    w.avgHrBpm > 0 ? "♡ \(w.avgHrBpm) ppm" : nil
                                                ].compactMap { $0 }.joined(separator: "   ")
                                                Text(parts)
                                                    .font(ImprovingFont.caption(12))
                                                    .foregroundColor(BevelColors.textSecondary)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(BevelColors.textMuted)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(16)
                    }

                    Text("Tendencias")
                        .font(ImprovingFont.sectionTitle(18))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.top, 4)

                    let effortIcons = ["gauge.with.dots.needle.67percent", "timer", "heart.fill", "flame.fill", "shoeprints.fill", "target"]
                    ForEach(Array(store.effortTrends.enumerated()), id: \.element.id) { idx, item in
                        BevelTrendLightCard(
                            trend: item,
                            systemIcon: effortIcons[idx % effortIcons.count],
                            onClick: { onOpenTrend(item) }
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 150)
        }
        .background(BevelColors.canvas)
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .strain, onClose: { showShareSheet = false })
        }
        .sheet(isPresented: $showInfoSheet) {
            MetricMethodologyInfoSheet(kind: .strain, onClose: { showInfoSheet = false })
        }
    }

    private func effortBreakdownPill(title: String, value: String, detail: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(ImprovingFont.caption(10.5))
                .foregroundColor(BevelColors.textMuted)
                .lineLimit(1)
            Text(value)
                .font(ImprovingFont.cardTitle(15))
                .monospacedDigit()
                .foregroundColor(accent)
            Text(detail)
                .font(ImprovingFont.caption(10.5))
                .monospacedDigit()
                .foregroundColor(BevelColors.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
    }
}

// MARK: - 2. Recuperación Detail Screen

struct RecuperacionScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    let onSelectHealthMetric: (HealthMetricKind) -> Void
    let onOpenSleepSession: () -> Void
    var onOpenTrend: ((EffortTrendItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var showInfoSheet: Bool = false

    var body: some View {
        let avail = store.dataAvailability
        let sess = store.currentDaySummary?.sleepSession

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                AtmosphericHeroHeader(
                    title: "Recuperación",
                    subtitle: store.dateLabel,
                    style: .recovery,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    canGoNextDay: store.dayOffset > 0,
                    onRightPrimary: { showShareSheet = true },
                    onRightSecondary: { showInfoSheet = true }
                ) {
                    BevelRecessedRingGauge(
                        progress: avail.hasRecoveryData ? Double(store.recoveryPercent) / 100.0 : 0.0,
                        centerText: avail.hasRecoveryData ? "\(store.recoveryPercent)%" : "--",
                        label: "",
                        kind: .recovery,
                        size: 170,
                        strokeWidth: 16,
                        centerSubtitle: avail.hasRecoveryData ? store.recoveryStatusText : (avail.hasSleepData ? "Sin datos" : "Sin sueño"),
                        hasData: avail.hasRecoveryData
                    )
                }
                .padding(.bottom, 2)

                Group {
                    if store.proactiveImmunityRadarSnapshot.hasActiveWarning {
                        ProactiveImmunityRadarCard(store: store)
                    }
                    HStack(spacing: 12) {
                        HeaderedMetricCard(
                            icon: "waveform.path.ecg",
                            title: "VFC en reposo",
                            value: avail.hasHrvData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.hrvMs) : "--",
                            unit: "ms",
                            onClick: { onSelectHealthMetric(.hrv) }
                        )
                        HeaderedMetricCard(
                            icon: "heart.fill",
                            title: "FC en reposo",
                            value: avail.hasRestingHrData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.restingHrBpm) : "--",
                            unit: "ppm",
                            onClick: { onSelectHealthMetric(.restingHeartRate) }
                        )
                    }

                    let maturity = store.baselineMaturityStatus
                    let lutealOn = store.currentCyclePhaseSnapshot?.isLutealCalibrationActive == true
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(BevelColors.greenPrimary)
                            Text("Protocolo \(store.hrvCalculationMethod.displayName) · \(store.hrvCalculationMethod.rhrMethodLabel)")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 0)
                        }
                        HStack(spacing: 6) {
                            Circle()
                                .fill(maturity.isMature ? BevelColors.greenPrimary : BevelColors.amberStart)
                                .frame(width: 6, height: 6)
                            Text(maturity.label)
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(maturity.isMature ? BevelColors.greenPrimary : BevelColors.amberStart)
                            if lutealOn {
                                Text("· Calibración lútea")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.skyBlue)
                            }
                            Spacer(minLength: 0)
                        }
                        if let lockStatus = store.morningLockDisplayStatus {
                            HStack(spacing: 5) {
                                Image(systemName: lockStatus.isFinal ? "lock.fill" : "clock.arrow.circlepath")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(lockStatus.isFinal ? BevelColors.emeraldEnd : BevelColors.amberStart)
                                Text(lockStatus.summary)
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(lockStatus.isFinal ? BevelColors.emeraldEnd : BevelColors.amberStart)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))

                    LiveAiCoachingCard(section: .recuperacion, store: store)

                    if store.dayOffset == 0 && store.weatherSnapshot != nil {
                        WeatherPhysiologyCard(store: store, compactForRecovery: true)
                    }

                    // Cronología de la recuperación (only when sleep exists)
                    if avail.hasSleepData {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Cronología de la recuperación")
                                .font(ImprovingFont.sectionTitle(18))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("1 evento")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(BevelColors.textMuted)
                        }

                        Button(action: onOpenSleepSession) {
                            BevelCard(cornerRadius: 20) {
                                HStack(spacing: 12) {
                                    Image(systemName: "moon.stars.fill")
                                        .font(.system(size: 17))
                                        .foregroundColor(BevelColors.periwinkleStart)
                                        .frame(width: 42, height: 42)
                                        .background(Circle().fill(BevelColors.indigoSoftBg))
                                    VStack(alignment: .leading, spacing: 2) {
                                        if let t = sess?.endTimeLabel ?? sess?.startTimeLabel {
                                            Text(t).font(ImprovingFont.caption(12)).foregroundColor(BevelColors.textMuted)
                                        }
                                        Text("Sueño principal").font(ImprovingFont.cardTitle(15)).foregroundColor(BevelColors.textPrimary)
                                        Text("○ \(store.displaySleepPercent)%   🛏 \(store.sleepDurationText)")
                                            .font(ImprovingFont.caption(12.5))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.right").font(.system(size: 12)).foregroundColor(BevelColors.textMuted)
                                }
                                .padding(16)
                            }
                        }
                    }

                    Text("Tendencias")
                        .font(ImprovingFont.sectionTitle(18))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.top, 4)

                    let recIcons = ["leaf.fill", "waveform.path.ecg", "heart.fill", "lungs.fill", "drop.fill", "thermometer.medium"]
                    ForEach(Array(store.recoveryTrends.enumerated()), id: \.element.id) { idx, item in
                        BevelTrendLightCard(
                            trend: item,
                            systemIcon: recIcons[idx % recIcons.count],
                            onClick: {
                                switch item.id {
                                case "r_hrv": onSelectHealthMetric(.hrv)
                                case "r_rhr": onSelectHealthMetric(.restingHeartRate)
                                case "r_resp": onSelectHealthMetric(.respiratoryRate)
                                case "r_spo2": onSelectHealthMetric(.oxygenSaturation)
                                case "r_temp": onSelectHealthMetric(.wristTemperature)
                                default: onOpenTrend?(item)
                                }
                            }
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 150)
        }
        .background(BevelColors.canvas)
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .recovery, onClose: { showShareSheet = false })
        }
        .sheet(isPresented: $showInfoSheet) {
            MetricMethodologyInfoSheet(kind: .recovery, onClose: { showInfoSheet = false })
        }
    }
}
