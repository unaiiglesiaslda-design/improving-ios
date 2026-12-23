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
            VStack(alignment: .leading, spacing: 16) {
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

                VStack(alignment: .leading, spacing: 14) {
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
            VStack(alignment: .leading, spacing: 16) {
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

                VStack(alignment: .leading, spacing: 14) {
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

// MARK: - 3. Sueño Detail Screen

struct SuenoDetailScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    let onOpenSleepNeed: () -> Void
    let onOpenSleepSession: () -> Void
    var onOpenTrend: ((EffortTrendItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var editingNap: NapSessionRecord? = nil

    var body: some View {
        let avail = store.dataAvailability
        let sess = store.currentDaySummary?.sleepSession
        let needBreakdown = store.tonightSleepNeedBreakdown
        let needMin = needBreakdown.totalMin
        let needText = "\(needMin / 60) h \(String(format: "%02d", needMin % 60)) min"
        let consistencyOpt = store.sleepConsistencyPct
        let napMinToday = store.napMinutesToday
        let pendingNaps = store.pendingNapSessionsToday
        let confirmedNaps = store.confirmedNapSessionsToday
        let sleepEventCount = (avail.hasSleepData ? 1 : 0) + confirmedNaps.count

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AtmosphericHeroHeader(
                    title: "Sueño",
                    subtitle: store.dateLabel,
                    style: .sleep,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    canGoNextDay: store.dayOffset > 0,
                    rightPrimaryIcon: "square.and.arrow.up",
                    onRightPrimary: { showShareSheet = true },
                    rightSecondaryIcon: "alarm.fill",
                    onRightSecondary: onOpenSleepNeed
                ) {
                    BevelRecessedRingGauge(
                        progress: avail.hasSleepData ? Double(store.displaySleepPercent) / 100.0 : 0.0,
                        centerText: avail.hasSleepData ? "\(store.displaySleepPercent)%" : "--",
                        label: "",
                        kind: .sleep,
                        size: 170,
                        strokeWidth: 16,
                        centerSubtitle: avail.hasSleepData ? store.sleepStatusText : "Sin sueño",
                        hasData: avail.hasSleepData
                    )
                }

                VStack(alignment: .leading, spacing: 14) {
                    if !pendingNaps.isEmpty {
                        ForEach(pendingNaps) { nap in
                            PendingNapConfirmationCard(
                                nap: nap,
                                onConfirm: {
                                    AppHaptics.success()
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                        store.confirmNapSession(id: nap.id)
                                    }
                                },
                                onDismiss: {
                                    AppHaptics.selection()
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                        store.dismissNapSession(id: nap.id)
                                    }
                                }
                            )
                        }
                    }

                    HStack(spacing: 12) {
                        HeaderedMetricCard(icon: "bed.double.fill", title: "Tiempo en la cama", value: store.sleepInBedText)
                        HeaderedMetricCard(icon: "clock.fill", title: "Duración del sueño", value: store.sleepDurationText)
                    }

                    // WHOOP-style Sleep Consistency % + Nap Credit Quick Bar
                    HStack(spacing: 12) {
                        HeaderedMetricCard(
                            icon: "calendar.badge.clock",
                            title: "Consistencia horaria",
                            value: consistencyOpt.map { "\($0)" } ?? "--",
                            unit: consistencyOpt != nil ? "%" : ""
                        )
                        HeaderedMetricCard(
                            icon: "powersleep",
                            title: napMinToday > 0 ? "Siesta registrada" : "Registrar siesta",
                            value: napMinToday > 0 ? "\(napMinToday)" : "+",
                            unit: napMinToday > 0 ? "min" : "Añadir",
                            onClick: onOpenSleepNeed
                        )
                    }

                    // Latencia de Sueño y Alineación Circadiana (Apartado 1.7) — solo si hay sueño real hoy
                    if avail.hasSleepData {
                        CircadianAndSleepLatencyCard(store: store)
                        NocturnalHrMorphologyCard(
                            store: store,
                            backgroundColor: BevelColors.isDarkMode ? Color(hex: 0x202741) : BevelColors.card
                        )
                    }

                    // 4-Hour Time-Aware Sleep-Focused AI Coaching Card
                    LiveAiCoachingCard(
                        section: .sueno,
                        store: store,
                        backgroundColor: BevelColors.isDarkMode ? Color(hex: 0x202741) : BevelColors.card
                    )

                    // Cronología del sueño -> Sueño principal + Siestas confirmadas
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cronología del sueño").font(ImprovingFont.sectionTitle(18)).foregroundColor(BevelColors.textPrimary)
                        Text(sleepEventCount > 0 ? "\(sleepEventCount) evento(s) · Toca para ver o editar" : "0 eventos")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(BevelColors.textMuted)
                    }

                    if avail.hasSleepData {
                        Button(action: onOpenSleepSession) {
                            BevelCard(cornerRadius: 20, backgroundColor: BevelColors.isDarkMode ? Color(hex: 0x202741) : BevelColors.card) {
                                VStack(spacing: 14) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "moon.stars.fill")
                                            .font(.system(size: 17))
                                            .foregroundColor(BevelColors.periwinkleStart)
                                            .frame(width: 42, height: 42)
                                            .background(Circle().fill(Color(hex: 0x2F3962)))
                                        VStack(alignment: .leading, spacing: 2) {
                                            if let s = sess?.startTimeLabel, let e = sess?.endTimeLabel {
                                                Text("\(s) - \(e)").font(ImprovingFont.caption(12)).foregroundColor(BevelColors.textMuted)
                                            }
                                            Text("Sueño principal").font(ImprovingFont.cardTitle(15)).foregroundColor(BevelColors.textPrimary)
                                            Text("○ \(store.sleepPercent)%   🛏 \(store.sleepDurationText)")
                                                .font(ImprovingFont.caption(12.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "arrow.right").font(.system(size: 12)).foregroundColor(BevelColors.textMuted)
                                    }

                                    Text("Abrir fases y constantes nocturnas")
                                        .font(ImprovingFont.cardTitle(13.5))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(Capsule().fill(Color(hex: 0x2E375C)))
                                }
                                .padding(16)
                            }
                        }
                    } else if confirmedNaps.isEmpty {
                        BevelCard(cornerRadius: 20) {
                            Text("No se registró ningún bloque de sueño en esta fecha.")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                        }
                    }

                    ForEach(confirmedNaps) { nap in
                        Button {
                            AppHaptics.selection()
                            editingNap = nap
                        } label: {
                            BevelCard(cornerRadius: 20) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "powersleep")
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundColor(BevelColors.greenPrimary)
                                            .frame(width: 42, height: 42)
                                            .background(Circle().fill(BevelColors.greenSoftBg))

                                        VStack(alignment: .leading, spacing: 2.5) {
                                            HStack(spacing: 6) {
                                                Text(nap.timeRangeLabel())
                                                    .font(ImprovingFont.caption(12))
                                                    .monospacedDigit()
                                                    .foregroundColor(BevelColors.textMuted)
                                                Text(nap.source.displayBadge)
                                                    .font(ImprovingFont.microLabel(9))
                                                    .foregroundColor(BevelColors.skyBlue)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Capsule().fill(BevelColors.skySoftBg))
                                            }
                                            Text("Siesta · \(nap.durationMinutes) min")
                                                .font(ImprovingFont.cardTitle(15))
                                                .foregroundColor(BevelColors.textPrimary)
                                            let hrPart = nap.avgHrBpm.map { "♡ \(Int($0.rounded())) ppm · " } ?? ""
                                            Text("\(hrPart)+\(nap.estimatedEnergyRechargePct)% Energía · −\(nap.sleepCreditMinutes) min esta noche")
                                                .font(ImprovingFont.caption(12))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "slider.horizontal.3")
                                            .font(.system(size: 12))
                                            .foregroundColor(BevelColors.textMuted)
                                    }

                                    if nap.isLateOrLongCircadianWarning() {
                                        HStack(spacing: 5) {
                                            Image(systemName: "clock.badge.exclamationmark")
                                                .font(.system(size: 11))
                                                .foregroundColor(BevelColors.amberStart)
                                            Text("Siesta tardía o larga: puede suavizar ligeramente la presión de sueño nocturna.")
                                                .font(ImprovingFont.caption(11))
                                                .foregroundColor(BevelColors.amberStart)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                                .padding(15)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    // 24h Sleep Schedule (ONLY shown from user's real recorded sleep schedule — zero hardcoded times!)
                    if let realSched = store.realSleepScheduleLabels {
                        SleepSchedule24hDial(
                            windDownText: realSched.windDown,
                            bedtimeText: realSched.bedtime,
                            wakeTimeText: realSched.wakeTime,
                            sleepNeedText: needText,
                            onOpenSleepNeed: onOpenSleepNeed
                        )
                    }

                    Text("Tendencias")
                        .font(ImprovingFont.sectionTitle(18))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.top, 4)

                    let sleepIcons = ["zzz", "clock.fill", "moon.fill", "moon.stars.fill", "heart.fill", "checkmark.seal.fill", "hourglass", "calendar.badge.clock"]
                    ForEach(Array(store.sleepTrends.enumerated()), id: \.element.id) { idx, item in
                        BevelTrendLightCard(
                            trend: item,
                            systemIcon: sleepIcons[idx % sleepIcons.count],
                            onClick: { onOpenTrend?(item) }
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 150)
        }
        .background(BevelColors.canvas)
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .sleep, onClose: { showShareSheet = false })
        }
        .sheet(item: $editingNap) { nap in
            NapEditModalSheet(
                nap: nap,
                onSave: { newStart, newEnd in
                    store.updateNapSession(id: nap.id, startEpochSec: newStart, endEpochSec: newEnd)
                    editingNap = nil
                },
                onDelete: {
                    store.dismissNapSession(id: nap.id)
                    editingNap = nil
                },
                onClose: { editingNap = nil }
            )
        }
    }
}

// MARK: - 3B. Sueño Principal Detail Screen (Literal Match to Screenshots 3–8, ZERO Fabricated Variables!)

struct SleepSessionDetailScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    let onOpenSleepNeed: () -> Void

    @State private var selectedVital: OvernightVitalTab = .fc
    @State private var showWatchComparisonOverlay: Bool = false
    @State private var scrollCollapseSignal: Int = 0
    @State private var aiInsight: MetricFloatingAiInsight = MetricFloatingAiInsight(
        shortPillText: "Analizando sueño…",
        expandedHeadline: "LECTURA DE TU SUEÑO",
        shortExpandedMessage: "",
        expandedMessage: "",
        structureIndex: 0,
        variationSeed: 1
    )

    private struct SubRatingItem: Identifiable {
        let id: String
        let icon: String
        let ratingText: String
        let label: String
        let fillFrac: Double
        let color: Color
    }

    private func formatHMS(_ sec: Int) -> String {
        let h = sec / 3600
        let m = (sec % 3600) / 60
        let s = sec % 60
        return String(format: "%d:%02d:%02d", h, m, s)
    }

    private func ratingFor(score: Double, good: Double, ok: Double) -> (String, Color, Double) {
        if score >= good { return ("Excelente", Color(hex: 0x7A9BF8), 0.90) }
        if score >= ok { return ("Aceptable", BevelColors.amberStart, 0.56) }
        return ("Deficiente", BevelColors.coralHigh, 0.24)
    }

    var body: some View {
        let d = store.currentDaySummary
        let sess = d?.hasRecordedSleep == true ? d?.sleepSession : nil
        let asleepMin = d?.hasRecordedSleep == true ? (d?.asleepMinutes ?? 0) : 0
        let inBedMin = d?.hasRecordedSleep == true ? (d?.inBedMinutes ?? 0) : 0
        let sleepPct = store.validSleepPct(for: d)

        // Build quality sub-ratings ONLY for variables that actually exist!
        let subRatings: [SubRatingItem] = {
            var list: [SubRatingItem] = []
            if asleepMin > 0 {
                let r = ratingFor(score: Double(asleepMin), good: 420, ok: 360)
                list.append(SubRatingItem(id: "dur", icon: "clock.fill", ratingText: r.0, label: "Duración del sueño", fillFrac: r.2, color: r.1))
            }
            if let dip = sess?.hrDipPct {
                let r = ratingFor(score: dip, good: 12, ok: 6)
                list.append(SubRatingItem(id: "dip", icon: "heart.circle.fill", ratingText: r.0, label: "Disminución de la FC", fillFrac: r.2, color: r.1))
            }
            let remSec = sess?.remSeconds ?? (d?.remMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
            if let rs = remSec, rs > 0, asleepMin > 0 {
                let pct = Double(rs) / Double(asleepMin * 60) * 100.0
                let r = ratingFor(score: pct, good: 18, ok: 12)
                list.append(SubRatingItem(id: "rem", icon: "sparkles", ratingText: r.0, label: "Sueño REM", fillFrac: r.2, color: r.1))
            }
            let deepSec = sess?.deepSeconds ?? (d?.deepMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
            if let ds = deepSec, ds > 0, asleepMin > 0 {
                let pct = Double(ds) / Double(asleepMin * 60) * 100.0
                let r = ratingFor(score: pct, good: 14, ok: 8)
                list.append(SubRatingItem(id: "deep", icon: "zzz", ratingText: r.0, label: "Sueño profundo", fillFrac: r.2, color: r.1))
            }
            if let eff = sess?.efficiencyPct {
                let r = ratingFor(score: Double(eff), good: 90, ok: 80)
                list.append(SubRatingItem(id: "eff", icon: "gearshape.2.fill", ratingText: r.0, label: "Eficiencia", fillFrac: r.2, color: r.1))
            }
            if let cont = sess?.continuityPct {
                let r = ratingFor(score: Double(cont), good: 88, ok: 72)
                list.append(SubRatingItem(id: "cont", icon: "moon.zzz.fill", ratingText: r.0, label: "Continuidad", fillFrac: r.2, color: r.1))
            }
            return list
        }()

        // Stage seconds (ONLY real measured stages — zero force unwraps!)
        let awakeSec = sess?.awakeSeconds ?? (d?.awakeMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
        let remSec = sess?.remSeconds ?? (d?.remMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
        let coreSec = sess?.coreSeconds ?? (d?.coreMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
        let deepSec = sess?.deepSeconds ?? (d?.deepMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
        let totalStageSec = (awakeSec ?? 0) + (remSec ?? 0) + (coreSec ?? 0) + (deepSec ?? 0)

        let stageCards: [(String, Int, Color)] = [
            awakeSec.flatMap { $0 > 0 ? ("Vigilia", $0, Color(hex: 0xF2845C)) : nil },
            remSec.flatMap { $0 > 0 ? ("REM", $0, Color(hex: 0xA8BCFF)) : nil },
            coreSec.flatMap { $0 > 0 ? ("Esencial", $0, Color(hex: 0x6285FA)) : nil },
            deepSec.flatMap { $0 > 0 ? ("Profundo", $0, Color(hex: 0x4E5CC8)) : nil },
        ].compactMap { $0 }

        // Overnight vitals arrays (strictly real samples)
        let hrSamples = sess?.sleepHrSamples ?? []
        let hrvSamples = sess?.sleepHrvSamples ?? []
        let respSamples = sess?.sleepRespSamples ?? []
        let spo2Samples = sess?.sleepSpo2Samples ?? []
        let hasAnyOvernightVital = !hrSamples.isEmpty || !hrvSamples.isEmpty || !respSamples.isEmpty || !spo2Samples.isEmpty

        let hrSourceRaw = sess?.sleepHrSourceLabel
            ?? ((d?.fusionProvenance?.rhrSource.uppercased().contains("WHOOP") == true) ? "WHOOP 4.0 BLE" : "Apple Watch")
        let hrvSourceRaw = sess?.sleepHrvSourceLabel
            ?? ((d?.hrvSourceDeviceLabel?.uppercased().contains("WHOOP") == true) ? (d?.hrvSourceDeviceLabel ?? "WHOOP 4.0 BLE") : "Apple Watch")
        let respSourceRaw = sess?.sleepRespSourceLabel ?? "Apple Watch"
        let spo2SourceRaw = sess?.sleepSpo2SourceLabel ?? "Apple Watch"
        let cleanSourceName: (String) -> String = { raw in
            raw.replacingOccurrences(of: " BLE", with: "")
        }

        let activeSamples: [TimedBiometricPoint] = switch selectedVital {
        case .fc: hrSamples
        case .vfc: hrvSamples
        case .fr: respSamples
        case .spo2: spo2Samples
        }
        let activeSourceLabel: String = switch selectedVital {
        case .fc: cleanSourceName(hrSourceRaw)
        case .vfc: cleanSourceName(hrvSourceRaw)
        case .fr: cleanSourceName(respSourceRaw)
        case .spo2: cleanSourceName(spo2SourceRaw)
        }
        let activeSourceIsWhoop = activeSourceLabel.uppercased().contains("WHOOP")
        let activeCurveAvg: Double? = activeSamples.isEmpty ? nil : (activeSamples.map(\.value).reduce(0, +) / Double(activeSamples.count))
        let activeCurveMedian: Double? = WhoopPhysiologyEngine.robustMedian(activeSamples.map(\.value))
        let activePrimaryValue: Double? = switch selectedVital {
        case .fc: (activeSourceIsWhoop ? d?.restingHrBpm : nil) ?? activeCurveAvg ?? d?.restingHrBpm
        case .vfc: (activeSourceIsWhoop ? d?.hrvMs : nil) ?? activeCurveMedian ?? d?.hrvMs
        case .fr: activeCurveAvg ?? d?.respRateRpm
        case .spo2: activeCurveAvg ?? d?.spo2Percent
        }
        let activeSecondaryDetail: String? = {
            guard let primary = activePrimaryValue else { return nil }
            switch selectedVital {
            case .fc:
                guard let avg = activeCurveAvg, abs(avg - primary) >= 0.4 else { return nil }
                let fmt = String(format: "%.1f", locale: Locale(identifier: "es_ES"), avg)
                return "Media durmiendo: \(fmt) ppm"
            case .vfc:
                guard let med = activeCurveMedian, abs(med - primary) >= 0.4 else { return nil }
                let fmt = String(format: "%.1f", locale: Locale(identifier: "es_ES"), med)
                return "Mediana curva: \(fmt) ms"
            case .fr, .spo2:
                return nil
            }
        }()

        let bgNavy = BevelColors.isDarkMode ? Color(hex: 0x101426) : BevelColors.canvas
        let cardNavy = BevelColors.isDarkMode ? Color(hex: 0x1D233D) : BevelColors.card

        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Header: [ ✕ ] + Sueño principal + real timestamp
                    VStack(alignment: .leading, spacing: 12) {
                        Button(action: onBack) {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(BevelColors.glassChromeFill))
                                .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                        }
                        .accessibilityLabel("Cerrar")
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Sueño principal")
                                .font(ImprovingFont.displayLarge(26))
                                .foregroundColor(BevelColors.textPrimary)
                            Text(sess?.startDateTimeLabel ?? store.fullDateLabel)
                                .font(ImprovingFont.body(14))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                    }
                    .padding(.top, 8)

                    // 1. Puntuación del Sueño Pill (Screenshot 3)
                    if let pct = sleepPct {
                        HStack {
                            Text("Puntuación del Sueño")
                                .font(ImprovingFont.cardTitle(15.5))
                                .foregroundColor(BevelColors.textPrimary)
                            Spacer()
                            Text("\(pct)%")
                                .font(ImprovingFont.cardTitle(16))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                            ZStack {
                                Circle().stroke(BevelColors.trackGroove, lineWidth: 3.6).frame(width: 28, height: 28)
                                Circle()
                                    .trim(from: 0, to: CGFloat(min(max(Double(pct) / 100.0, 0.02), 1)))
                                    .stroke(
                                        LinearGradient(colors: [Color(hex: 0xC4D6FF), Color(hex: 0x7A90EE)], startPoint: .top, endPoint: .bottom),
                                        style: StrokeStyle(lineWidth: 3.6, lineCap: .round)
                                    )
                                    .rotationEffect(.degrees(-90))
                                    .frame(width: 28, height: 28)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(cardNavy))
                        .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.9))
                    }

                    // 2. Período de sueño + Tiempo en la cama | Duración del sueño + Quality 2xN Grid (Screenshot 3)
                    if sess?.startTimeLabel != nil || inBedMin > 0 || asleepMin > 0 || !subRatings.isEmpty {
                        let groupBg = BevelColors.isDarkMode ? Color(hex: 0x151A30) : BevelColors.cardSubtle
                        VStack(spacing: 10) {
                            if let sLbl = sess?.startTimeLabel, let eLbl = sess?.endTimeLabel {
                                HStack {
                                    Image(systemName: "bed.double.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(BevelColors.textSecondary)
                                    Text("Período de sueño")
                                        .font(ImprovingFont.cardTitle(14.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Spacer()
                                    Text("\(sLbl) - \(eLbl)")
                                        .font(ImprovingFont.cardTitle(14.5))
                                        .monospacedDigit()
                                        .foregroundColor(BevelColors.textPrimary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 16).fill(cardNavy))
                            }

                            if inBedMin > 0 || asleepMin > 0 {
                                HStack(spacing: 0) {
                                    if inBedMin > 0 {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("Tiempo en la cama").font(ImprovingFont.caption(12.5)).foregroundColor(BevelColors.textSecondary)
                                            Text("\(inBedMin / 60) h \(String(format: "%02d", inBedMin % 60)) min")
                                                .font(ImprovingFont.metricHero(22))
                                                .monospacedDigit()
                                                .foregroundColor(BevelColors.textPrimary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    if inBedMin > 0 && asleepMin > 0 {
                                        Rectangle().fill(BevelColors.cardBorder).frame(width: 1, height: 42).padding(.horizontal, 12)
                                    }
                                    if asleepMin > 0 {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("Duración del sueño").font(ImprovingFont.caption(12.5)).foregroundColor(BevelColors.textSecondary)
                                            Text("\(asleepMin / 60) h \(String(format: "%02d", asleepMin % 60)) min")
                                                .font(ImprovingFont.metricHero(22))
                                                .monospacedDigit()
                                                .foregroundColor(BevelColors.textPrimary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                .padding(16)
                                .background(RoundedRectangle(cornerRadius: 16).fill(cardNavy))
                            }

                            if !subRatings.isEmpty {
                                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 12) {
                                    ForEach(subRatings) { item in
                                        VStack(spacing: 6) {
                                            Image(systemName: item.icon)
                                                .font(.system(size: 14))
                                                .foregroundColor(BevelColors.textSecondary)
                                            Text(item.ratingText)
                                                .font(ImprovingFont.cardTitle(16))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text(item.label)
                                                .font(ImprovingFont.caption(12))
                                                .foregroundColor(BevelColors.textSecondary)
                                                .lineLimit(1)
                                            GeometryReader { geo in
                                                ZStack(alignment: .leading) {
                                                    Capsule().fill(BevelColors.trackGroove).frame(height: 5)
                                                    Capsule().fill(item.color).frame(width: geo.size.width * CGFloat(item.fillFrac), height: 5)
                                                }
                                            }
                                            .frame(height: 6)
                                            .padding(.horizontal, 14)
                                            .padding(.top, 2)
                                        }
                                        .padding(.vertical, 14)
                                        .frame(maxWidth: .infinity)
                                        .background(RoundedRectangle(cornerRadius: 16).fill(cardNavy))
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 22).fill(groupBg))
                        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                    }

                    // 3. Registrado con [Real Device / Dual Sensor Breakdown] (ONLY if sourceName exists!)
                    if let source = sess?.sourceName, !source.isEmpty {
                        let sleepIsWatch = !source.uppercased().contains("WHOOP")
                        let whoopCardioActive = hrSourceRaw.uppercased().contains("WHOOP") || hrvSourceRaw.uppercased().contains("WHOOP")
                        let whoopTag = cleanSourceName(hrvSourceRaw.uppercased().contains("WHOOP") ? hrvSourceRaw : hrSourceRaw)
                        let deviceBannerText = (sleepIsWatch && whoopCardioActive)
                            ? "Fases y vitales: Apple Watch · FC y VFC: \(whoopTag)"
                            : "Registrado con \(source)"
                        let deviceBannerIcon = (sleepIsWatch && whoopCardioActive) ? "arrow.triangle.merge" : "applewatch"
                        HStack(spacing: 8) {
                            Spacer()
                            Image(systemName: deviceBannerIcon)
                                .font(.system(size: 13.5))
                                .foregroundColor(whoopCardioActive ? BevelColors.emeraldEnd : BevelColors.textSecondary)
                            Text(deviceBannerText)
                                .font(ImprovingFont.body(13))
                                .foregroundColor(BevelColors.textSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 16).fill(cardNavy.opacity(0.75)))
                    }

                    // 4. Fases de sueño (Hypnogram + 2x2 Stage Cards — ONLY if real stages/durations exist!)
                    if !(sess?.stages.isEmpty ?? true) || !stageCards.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Fases de sueño")
                                .font(ImprovingFont.sectionTitle(18.5))
                                .foregroundColor(BevelColors.textPrimary)

                            if let stages = sess?.stages, !stages.isEmpty,
                               let stEp = sess?.startEpochSec, let enEp = sess?.endEpochSec, enEp > stEp {
                                SleepHypnogramStepChart(stages: stages, startEpoch: stEp, endEpoch: enEp)

                                HStack {
                                    if let sLbl = sess?.startTimeLabel {
                                        HStack(spacing: 4) {
                                            Image(systemName: "moon.fill").font(.system(size: 10))
                                            Text(sLbl)
                                        }
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Capsule().fill(BevelColors.cardSubtle))
                                    }
                                    Spacer()
                                    if let eLbl = sess?.endTimeLabel {
                                        HStack(spacing: 4) {
                                            Image(systemName: "sun.max.fill").font(.system(size: 10))
                                            Text(eLbl)
                                        }
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Capsule().fill(BevelColors.cardSubtle))
                                    }
                                }
                            }

                            if totalStageSec > 0 {
                                HStack {
                                    Text("Fases registradas")
                                        .font(ImprovingFont.caption(12.5))
                                        .foregroundColor(BevelColors.textSecondary)
                                    Spacer()
                                    Text("Duración: \(formatHMS(totalStageSec))")
                                        .font(ImprovingFont.caption(13))
                                        .monospacedDigit()
                                        .foregroundColor(BevelColors.textPrimary)
                                }
                            }

                            if !stageCards.isEmpty {
                                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                    ForEach(stageCards, id: \.0) { title, sec, color in
                                        let pct = totalStageSec > 0 ? Int((Double(sec) / Double(totalStageSec) * 100.0).rounded()) : 0
                                        HStack {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(title).font(ImprovingFont.caption(12.5)).foregroundColor(BevelColors.textSecondary)
                                                Text(formatHMS(sec))
                                                    .font(ImprovingFont.metricTile(19))
                                                    .monospacedDigit()
                                                    .foregroundColor(BevelColors.textPrimary)
                                                Text("\(pct)%")
                                                    .font(ImprovingFont.caption(12.5))
                                                    .fontWeight(.semibold)
                                                    .foregroundColor(color)
                                            }
                                            Spacer()
                                            ZStack {
                                                Circle().stroke(BevelColors.trackGroove, lineWidth: 4.5).frame(width: 44, height: 44)
                                                Circle()
                                                    .trim(from: 0, to: CGFloat(min(max(Double(pct) / 100.0, 0.02), 1.0)))
                                                    .stroke(color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                                                    .rotationEffect(.degrees(-90))
                                                    .frame(width: 44, height: 44)
                                            }
                                        }
                                        .padding(14)
                                        .background(RoundedRectangle(cornerRadius: 16).fill(cardNavy))
                                    }
                                }
                            }
                        }
                        .padding(.top, 6)
                    }

                    // 5. Necesidad sueño (noche ant.) — ONLY if sleep data exists
                    if asleepMin > 0 {
                        let needM = d?.sleepNeedMinutes ?? store.tonightSleepNeedBreakdown.totalMin
                        Button(action: onOpenSleepNeed) {
                            HStack {
                                Text("Necesidad sueño (noche ant.)")
                                    .font(ImprovingFont.cardTitle(14.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                Spacer()
                                Text("\(needM / 60)h \(String(format: "%02d", needM % 60))m")
                                    .font(ImprovingFont.cardTitle(14.5))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textPrimary)
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 12))
                                    .foregroundColor(BevelColors.textMuted)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .background(RoundedRectangle(cornerRadius: 16).fill(cardNavy))
                        }
                    }

                    // 6. Tiempo que tardaste en dormirte (exact Lights-Out or HealthKit InBed latency!)
                    if let lat = sess?.latencyMinutes {
                        let clampedFrac = min(max(Double(lat) / 45.0, 0.04), 0.96)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Tiempo que tardaste en dormirte")
                                    .font(ImprovingFont.sectionTitle(17.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                Spacer()
                                if let src = sess?.latencySourceLabel {
                                    Text(src)
                                        .font(ImprovingFont.microLabel(10))
                                        .foregroundColor(BevelColors.periwinkleStart)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(BevelColors.periwinkleStart.opacity(0.16)))
                                }
                            }

                            VStack(spacing: 12) {
                                Text("\(lat) minutos")
                                    .font(ImprovingFont.metricTile(19))
                                    .foregroundColor(BevelColors.textPrimary)

                                if let loLbl = sess?.lightsOutTimeLabel, let asLbl = sess?.asleepStartTimeLabel {
                                    HStack(spacing: 10) {
                                        Label("En cama \(loLbl)", systemImage: "bed.double.fill")
                                            .font(ImprovingFont.caption(11.5))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.periwinkleStart)
                                            .monospacedDigit()
                                        Image(systemName: "arrow.right")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(BevelColors.textMuted)
                                        Label("Dormido \(asLbl)", systemImage: "moon.zzz.fill")
                                            .font(ImprovingFont.caption(11.5))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.greenPrimary)
                                            .monospacedDigit()
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(BevelColors.cardSubtle))
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(
                                                LinearGradient(
                                                    colors: [Color(hex: 0x3D497A), Color(hex: 0x7A90EE), Color(hex: 0x3D497A)],
                                                    startPoint: .leading,
                                                    endPoint: .trailing
                                                )
                                            )
                                            .frame(height: 8)
                                        Circle()
                                            .fill(BevelColors.periwinkleStart.opacity(0.32))
                                            .frame(width: 24, height: 24)
                                            .offset(x: geo.size.width * CGFloat(clampedFrac) - 12)
                                        Circle()
                                            .fill(BevelColors.isDarkMode ? Color.white : BevelColors.periwinkleStart)
                                            .frame(width: 11, height: 11)
                                            .offset(x: geo.size.width * CGFloat(clampedFrac) - 5.5)
                                    }
                                    .frame(maxHeight: .infinity)
                                }
                                .frame(height: 24)

                                HStack {
                                    Text("Rápido")
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(lat <= 15 ? .bold : .regular)
                                        .foregroundColor(lat <= 15 ? BevelColors.textPrimary : BevelColors.textSecondary)
                                    Spacer()
                                    Text("Normal")
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight((16...30).contains(lat) ? .bold : .regular)
                                        .foregroundColor((16...30).contains(lat) ? BevelColors.textPrimary : BevelColors.textSecondary)
                                    Spacer()
                                    Text("Tarde")
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(lat > 30 ? .bold : .regular)
                                        .foregroundColor(lat > 30 ? BevelColors.textPrimary : BevelColors.textSecondary)
                                }
                            }
                            .padding(16)
                            .background(RoundedRectangle(cornerRadius: 18).fill(cardNavy))
                        }
                        .padding(.top, 4)
                    }

                    // 6b. Quick "Apagar luces y dormir" bedtime latency tracker card
                    lightsOutQuickCard(cardNavy: cardNavy)

                    // 7. Overnight Vitals Section (FC / VFC / FR / SpO₂ — ONLY if at least one sensor has real overnight samples!)
                    if hasAnyOvernightVital {
                        VStack(alignment: .leading, spacing: 10) {
                            let titleStr: String = switch selectedVital {
                            case .fc: "Frecuencia cardíaca durmiendo"
                            case .vfc: "VFC durmiendo"
                            case .fr: "Frecuencia respiratoria durmiendo"
                            case .spo2: "SpO₂ durmiendo"
                            }
                            let subLabelStr: String = switch selectedVital {
                            case .fc: activeSourceIsWhoop ? "FCR NOCTURNA · \(activeSourceLabel.uppercased())" : "PROMEDIO DE FC · \(activeSourceLabel.uppercased())"
                            case .vfc: activeSourceIsWhoop ? "VFC NOCTURNA · \(activeSourceLabel.uppercased())" : "PROMEDIO DE VFC · \(activeSourceLabel.uppercased())"
                            case .fr: "PROMEDIO DE FR · \(activeSourceLabel.uppercased())"
                            case .spo2: "PROMEDIO DE SPO₂ · \(activeSourceLabel.uppercased())"
                            }
                            let unitStr: String = switch selectedVital {
                            case .fc: "ppm"
                            case .vfc: "ms"
                            case .fr: "rpm"
                            case .spo2: "%"
                            }

                            let activeComparisonSamples: [TimedBiometricPoint] = switch selectedVital {
                            case .fc: activeSourceIsWhoop ? (sess?.watchComparisonHrSamples ?? []) : []
                            case .vfc: activeSourceIsWhoop ? (sess?.watchComparisonHrvSamples ?? []) : []
                            case .fr, .spo2: []
                            }
                            let canCompareWatch = activeSourceIsWhoop && !activeComparisonSamples.isEmpty
                            let sampleCountText: String? = {
                                guard !activeSamples.isEmpty else { return nil }
                                if activeSourceIsWhoop {
                                    return "\(activeSamples.count) lecturas · cada 5 min"
                                }
                                return "\(activeSamples.count) \(activeSamples.count == 1 ? "lectura" : "lecturas")"
                            }()

                            HStack(alignment: .center, spacing: 8) {
                                Text(titleStr)
                                    .font(ImprovingFont.sectionTitle(17.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                Spacer()
                                HStack(spacing: 4) {
                                    Image(systemName: activeSourceIsWhoop ? "waveform.path.ecg" : "applewatch")
                                        .font(.system(size: 10, weight: .bold))
                                    Text(activeSourceLabel)
                                        .font(ImprovingFont.microLabel(10))
                                }
                                .foregroundColor(activeSourceIsWhoop ? BevelColors.emeraldEnd : (BevelColors.isDarkMode ? Color(hex: 0x9BB5FF) : BevelColors.indigoEnd))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(
                                        activeSourceIsWhoop
                                            ? BevelColors.emeraldEnd.opacity(0.16)
                                            : Color(hex: 0x7A9BF8).opacity(0.16)
                                    )
                                )
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .firstTextBaseline, spacing: 5) {
                                    Text(activePrimaryValue.map { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) } ?? "--")
                                        .font(ImprovingFont.displayLarge(31))
                                        .monospacedDigit()
                                        .foregroundColor(activePrimaryValue != nil ? BevelColors.textPrimary : BevelColors.textMuted)
                                    if activePrimaryValue != nil {
                                        Text(unitStr)
                                            .font(ImprovingFont.sectionTitle(18))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                    if let secDetail = activeSecondaryDetail {
                                        Spacer()
                                        Text(secDetail)
                                            .font(ImprovingFont.caption(11.5))
                                            .monospacedDigit()
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                }
                                HStack(spacing: 8) {
                                    Text(subLabelStr)
                                        .font(ImprovingFont.microLabel(11))
                                        .foregroundColor(BevelColors.textSecondary)
                                    if let cntStr = sampleCountText {
                                        Text("· \(cntStr)")
                                            .font(ImprovingFont.caption(10.5))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                    Spacer(minLength: 0)
                                }
                                if canCompareWatch {
                                    Button {
                                        AppHaptics.selection()
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            showWatchComparisonOverlay.toggle()
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: showWatchComparisonOverlay ? "checkmark.circle.fill" : "applewatch")
                                                .font(.system(size: 10.5, weight: .bold))
                                            Text(showWatchComparisonOverlay ? "Comparando con Apple Watch (\(activeComparisonSamples.count))" : "Superponer Apple Watch (\(activeComparisonSamples.count))")
                                                .font(ImprovingFont.caption(11))
                                                .fontWeight(.semibold)
                                        }
                                        .foregroundColor(showWatchComparisonOverlay ? Color(hex: 0x8BA8FF) : BevelColors.textSecondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule().fill(
                                                showWatchComparisonOverlay
                                                    ? Color(hex: 0x7A9BF8).opacity(0.18)
                                                    : BevelColors.cardSubtle
                                            )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.top, 3)
                                }
                            }

                            let vitalSwsSpans: [ClosedRange<Int64>] = (selectedVital == .vfc && store.hrvCalculationMethod == .whoop)
                                ? (sess?.stages ?? []).filter { $0.stage == .deep && $0.endEpochSec > $0.startEpochSec }.map { $0.startEpochSec...$0.endEpochSec }
                                : []
                            OvernightVitalChart(
                                tab: selectedVital,
                                samples: activeSamples,
                                comparisonSamples: (canCompareWatch && showWatchComparisonOverlay) ? activeComparisonSamples : [],
                                primaryLegendLabel: activeSourceLabel,
                                comparisonLegendLabel: "Apple Watch",
                                referenceLineValue: selectedVital == .vfc ? activePrimaryValue : nil,
                                referenceLineLabel: (selectedVital == .vfc && activePrimaryValue != nil)
                                    ? "VFC \(store.hrvCalculationMethod.displayName)"
                                    : nil,
                                highlightSpans: vitalSwsSpans,
                                highlightLegendLabel: vitalSwsSpans.isEmpty ? nil : "SWS (Profundo)"
                            )

                            // 4 Selector Buttons: [ FC | VFC | FR | SpO₂ ] with per-vital sensor micro-badges!
                            let shortTag: (String) -> String = { raw in
                                raw.uppercased().contains("WHOOP") ? "WHOOP" : "Watch"
                            }
                            HStack(spacing: 8) {
                                vitalTabCard(.fc, icon: "heart.fill", color: Color(hex: 0xF06498), hasData: !hrSamples.isEmpty, sensorTag: shortTag(hrSourceRaw), isWhoop: hrSourceRaw.uppercased().contains("WHOOP"))
                                vitalTabCard(.vfc, icon: "waveform.path.ecg", color: Color(hex: 0x5CE1E6), hasData: !hrvSamples.isEmpty, sensorTag: shortTag(hrvSourceRaw), isWhoop: hrvSourceRaw.uppercased().contains("WHOOP"))
                                vitalTabCard(.fr, icon: "lungs.fill", color: Color(hex: 0xA884FF), hasData: !respSamples.isEmpty, sensorTag: shortTag(respSourceRaw), isWhoop: respSourceRaw.uppercased().contains("WHOOP"))
                                vitalTabCard(.spo2, icon: "drop.fill", color: Color(hex: 0x26B4F6), hasData: !spo2Samples.isEmpty, sensorTag: shortTag(spo2SourceRaw), isWhoop: spo2SourceRaw.uppercased().contains("WHOOP"))
                            }
                            .padding(.top, 4)
                        }
                        .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 185)
            }
            .onVerticalScrollCollapse { scrollCollapseSignal += 1 }

            if store.shouldShowEmbeddedAiMessages {
                FloatingMetricAiCoachOverlay(
                    metricKey: "sleep_session_\(store.selectedDateIso)",
                    metricTitle: "Sueño principal",
                    insight: aiInsight,
                    scrollCollapseSignal: scrollCollapseSignal,
                    leadingEmoji: "🌙"
                )
            }
        }
        .background(bgNavy.ignoresSafeArea())
        .onAppear {
            // Auto-select first vital tab that actually has real data
            if !hrSamples.isEmpty { selectedVital = .fc }
            else if !hrvSamples.isEmpty { selectedVital = .vfc }
            else if !respSamples.isEmpty { selectedVital = .fr }
            else if !spo2Samples.isEmpty { selectedVital = .spo2 }
        }
        .task(id: "\(store.selectedDateIso)_\(store.coachAIEngine.rawValue)_\(store.hideAiMessages)") {
            guard store.shouldShowEmbeddedAiMessages else { return }
            let slNorms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: store.userProfile)
            let rangeTxt = String(format: "%.1f h – %.1f h", locale: Locale(identifier: "es_ES"), slNorms.sleepLowHours, slNorms.sleepHighHours)
            if let res = await store.fetchMetricFloatingInsight(
                metricId: "sleep_session",
                metricTitle: "Sueño principal",
                currentValueText: store.sleepDurationText,
                normalRangeText: rangeTxt,
                recoveryPct: store.dataAvailability.hasRecoveryData ? store.recoveryPercent : nil,
                strainPct: store.dataAvailability.hasStrainData ? store.strainPercent : nil,
                hrvMs: store.dataAvailability.hasHrvData ? store.hrvMs : nil,
                restingHrBpm: store.dataAvailability.hasRestingHrData ? store.restingHrBpm : nil,
                sleepDurationText: store.dataAvailability.hasSleepData ? store.sleepDurationText : nil,
                energyPct: store.dataAvailability.hasEnergyData ? store.energyPercent : nil,
                stressScore: store.dataAvailability.hasStressData ? store.stressScore : nil,
                hasData: store.dataAvailability.hasSleepData
            ) {
                aiInsight = res
            }
        }
    }

    private func lightsOutQuickCard(cardNavy: Color) -> some View {
        let activeLo = store.activeLightsOutDate()
        return VStack(alignment: .leading, spacing: 10) {
            if let lo = activeLo {
                HStack(spacing: 12) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Luces apagadas · \(AppFormatters.hhmm.string(from: lo))")
                            .font(ImprovingFont.cardTitle(14))
                            .foregroundColor(BevelColors.textPrimary)
                            .monospacedDigit()
                        Text("Mañana calcularemos exactamente cuánto tardaste en dormirte.")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer(minLength: 4)
                    Button("Quitar") {
                        AppHaptics.selection()
                        store.cancelLightsOutSleep()
                    }
                    .font(ImprovingFont.caption(11.5))
                    .fontWeight(.bold)
                    .foregroundColor(BevelColors.coralHigh)
                }
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("¿Te metes a dormir ahora?")
                            .font(ImprovingFont.cardTitle(14))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("Marca el momento exacto para medir tu tiempo en dormirte.")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer(minLength: 4)
                    Button {
                        AppHaptics.success()
                        store.beginLightsOutSleep()
                    } label: {
                        Text("Apagar luces")
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(BevelColors.indigoEnd))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(cardNavy))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(BevelColors.periwinkleStart.opacity(activeLo != nil ? 0.45 : 0.18), lineWidth: 1))
    }

    private func vitalTabCard(
        _ tab: OvernightVitalTab,
        icon: String,
        color: Color,
        hasData: Bool,
        sensorTag: String,
        isWhoop: Bool
    ) -> some View {
        let active = selectedVital == tab
        let inactiveBg = BevelColors.isDarkMode ? Color(hex: 0x171C32) : BevelColors.card
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            selectedVital = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(active ? color : color.opacity(hasData ? 0.55 : 0.25))
                Text(tab.rawValue)
                    .font(ImprovingFont.caption(12))
                    .fontWeight(.semibold)
                    .foregroundColor(active ? BevelColors.textPrimary : (hasData ? BevelColors.textSecondary : BevelColors.textMuted.opacity(0.5)))
                Text(hasData ? sensorTag : "—")
                    .font(ImprovingFont.microLabel(8.5))
                    .foregroundColor(
                        !hasData
                            ? BevelColors.textMuted.opacity(0.45)
                            : (isWhoop ? BevelColors.emeraldEnd : (BevelColors.isDarkMode ? Color(hex: 0x9BB5FF) : BevelColors.indigoEnd))
                    )
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 14).fill(active ? color.opacity(0.14) : inactiveBg))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(active ? color : color.opacity(0.28), lineWidth: active ? 1.6 : 0.9))
        }
    }
}

struct SleepNeedDetailScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    @State private var showExactNapSheet: Bool = false

    private var wakeTimeBinding: Binding<Date> {
        Binding(
            get: {
                var comps = DateComponents()
                comps.hour = store.notificationSettings.smartAlarmHour
                comps.minute = store.notificationSettings.smartAlarmMinute
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: { newDate in
                let c = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                var cfg = store.notificationSettings
                cfg.smartAlarmHour = c.hour ?? 7
                cfg.smartAlarmMinute = c.minute ?? 30
                store.updateNotificationSettings(cfg, promptPermission: store.smartAlarmEnabled || cfg.bedtimeReminderEnabled)
            }
        )
    }

    var body: some View {
        let need = store.tonightSleepNeedBreakdown
        let plan = store.computedSleepPlan
        let activeMode = SleepCoachMode(rawValue: need.goalPct) ?? .peak
        let consistencyOpt = store.sleepConsistencyPct
        let todayIso = store.isoFormatter.string(from: Date())
        let currentNapMin = store.napMinutes(for: todayIso)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                DetailSheetHeader(title: "Planificador de Sueño y Alarma", onBack: onBack)

                sleepCoachSummaryCard(need: need, plan: plan, activeMode: activeMode, consistencyOpt: consistencyOpt)
                lightsOutBedtimeActionCard()
                napCreditSelectorCard(todayIso: todayIso, currentNapMin: currentNapMin, napCreditMin: need.napCreditMin)

                // Smart Wake Alarm Studio Card (Bevel Light-Sleep + WHOOP Sleep Goal + Apple Watch WKExtendedRuntimeSession)
                smartAlarmStudioCard(need: need, plan: plan)

                if !store.notificationSettings.smartAlarmWakeHistory.isEmpty {
                    smartAlarmHistoryCard(records: store.notificationSettings.smartAlarmWakeHistory)
                }

                // Bedtime Wind-Down Notification Card
                BevelCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(isOn: Binding(
                            get: { store.notificationSettings.bedtimeReminderEnabled },
                            set: { val in
                                var cfg = store.notificationSettings
                                cfg.bedtimeReminderEnabled = val
                                store.updateNotificationSettings(cfg, promptPermission: val)
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Aviso de hora recomendada para dormir")
                                    .font(ImprovingFont.cardTitle(15))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Te avisa a las \(plan.notifyLabel) según tu deuda y esfuerzo de hoy")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        if store.notificationSettings.bedtimeReminderEnabled {
                            Divider().background(BevelColors.divider)
                            HStack {
                                Text("Avisarme antes de acostarme")
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                Spacer()
                                Picker("Antelación", selection: Binding(
                                    get: { store.notificationSettings.bedtimeLeadMinutes },
                                    set: { val in
                                        var cfg = store.notificationSettings
                                        cfg.bedtimeLeadMinutes = val
                                        store.updateNotificationSettings(cfg, promptPermission: true)
                                    }
                                )) {
                                    Text("15 min antes").tag(15)
                                    Text("30 min antes").tag(30)
                                    Text("45 min antes").tag(45)
                                }
                                .pickerStyle(.menu)
                                .tint(BevelColors.skyBlue)
                            }
                        }

                        Text(store.notificationStatusText)
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.greenPrimary)
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 140)
        }
        .background(BevelColors.canvas)
        .sheet(isPresented: $showExactNapSheet) {
            AddManualNapTimeSheet(
                dateIso: todayIso,
                onSave: { startEp, endEp in
                    store.addManualNapSession(startEpochSec: startEp, endEpochSec: endEp, for: todayIso)
                    showExactNapSheet = false
                },
                onClose: { showExactNapSheet = false }
            )
        }
    }

    private func planRow(_ label: String, _ val: String, _ color: Color) -> some View {
        HStack {
            Text(label).font(ImprovingFont.body(13)).foregroundColor(BevelColors.textSecondary)
            Spacer()
            Text(val).font(ImprovingFont.cardTitle(13.5)).monospacedDigit().foregroundColor(color)
        }
    }

    private func sleepCoachSummaryCard(
        need: (baseMin: Int, debtMin: Int, strainExtraMin: Int, napCreditMin: Int, goalPct: Int, totalMin: Int),
        plan: ComputedSleepNotificationPlan,
        activeMode: SleepCoachMode,
        consistencyOpt: Int?
    ) -> some View {
        BevelCard {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text("PLANIFICADOR DE SUEÑO · \(activeMode.title.uppercased()) (\(activeMode.badgeText))")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Spacer()
                    if let cons = consistencyOpt {
                        Text("Consistencia \(cons)%")
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.bold)
                            .foregroundColor(cons >= 75 ? BevelColors.greenPrimary : BevelColors.amberStart)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill((cons >= 75 ? BevelColors.greenPrimary : BevelColors.amberStart).opacity(0.14)))
                    }
                }

                Text("\(need.totalMin / 60) h \(String(format: "%02d", need.totalMin % 60)) min")
                    .font(ImprovingFont.displayLarge(32))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textPrimary)

                Text("Para despertar a las \(plan.wakeLabel) en modo \(activeMode.title) (\(activeMode.badgeText)), acuéstate hoy a las \(plan.bedtimeLabel).")
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(BevelColors.greenPrimary)

                // WHOOP 3-Mode Target Selector (Rendir 100% / Mantener 85% / Mínimo 70%)
                HStack(spacing: 8) {
                    ForEach(SleepCoachMode.allCases) { mode in
                        let selected = activeMode == mode
                        Button {
                            AppHaptics.selection()
                            store.setSleepGoalPct(mode.rawValue)
                        } label: {
                            VStack(spacing: 2) {
                                Text(mode.title)
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.bold)
                                Text(mode.badgeText)
                                    .font(ImprovingFont.microLabel(10))
                                    .monospacedDigit()
                            }
                            .foregroundColor(selected ? .white : BevelColors.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? BevelColors.indigoEnd : BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text(activeMode.subtitle)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(BevelColors.textMuted)

                Divider().background(BevelColors.divider)

                planRow("Necesidad basal fisiológica", "\(need.baseMin / 60) h \(String(format: "%02d", need.baseMin % 60)) m", BevelColors.textPrimary)
                if store.dataAvailability.hasStrainData && need.strainExtraMin > 0 {
                    planRow("+ Esfuerzo físico (\(store.strainPercent)%)", "+ 0 h \(String(format: "%02d", need.strainExtraMin)) m", BevelColors.orangeEnd)
                }
                if need.debtMin > 0 {
                    planRow("+ Deuda de sueño acumulada", "+ \(need.debtMin / 60) h \(String(format: "%02d", need.debtMin % 60)) m", BevelColors.periwinkleStart)
                }
                if need.napCreditMin > 0 {
                    planRow("− Crédito por siesta hoy", "− \(need.napCreditMin) min", BevelColors.greenPrimary)
                }
                planRow("Hora recomendada de dormir", plan.bedtimeLabel, BevelColors.skyBlue)
            }
            .padding(18)
        }
        .padding(.horizontal, 16)
    }

    private func lightsOutBedtimeActionCard() -> some View {
        let activeLo = store.activeLightsOutDate()
        return BevelCard {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Image(systemName: activeLo != nil ? "moon.stars.fill" : "moon.zzz.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Text("APAGAR LUCES Y COMENZAR A DORMIR")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Spacer()
                    if let lo = activeLo {
                        Text(AppFormatters.hhmm.string(from: lo))
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .foregroundColor(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(BevelColors.indigoEnd))
                    }
                }

                if let lo = activeLo {
                    Text("Hora exacta registrada (\(AppFormatters.hhmm.string(from: lo))). Mañana cruzaremos este instante con el inicio real de sueño de tu Apple Watch para calcular exactamente cuánto tardaste en dormirte.")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.textSecondary)

                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.success()
                            store.beginLightsOutSleep()
                        } label: {
                            Label("Marcar ahora", systemImage: "clock.arrow.circlepath")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.indigoEnd))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.selection()
                            store.cancelLightsOutSleep()
                        } label: {
                            Text("Cancelar")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(BevelColors.coralHigh)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.coralHigh.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Text("Pulsa al meterte en la cama (aquí o en tu Apple Watch) para registrar tu hora exacta de acostarte y medir tu latencia real de sueño.")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.textSecondary)

                    Button {
                        AppHaptics.success()
                        store.beginLightsOutSleep()
                    } label: {
                        Label("Apagar luces y comenzar a dormir", systemImage: "moon.zzz.fill")
                            .font(ImprovingFont.cardTitle(14))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(LinearGradient(colors: [BevelColors.periwinkleStart, BevelColors.indigoEnd], startPoint: .leading, endPoint: .trailing))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }

    private func napCreditSelectorCard(todayIso: String, currentNapMin: Int, napCreditMin: Int) -> some View {
        let presets = [0, 20, 30, 45, 60, 90]
        return BevelCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "powersleep")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(BevelColors.greenPrimary)
                    Text("CRÉDITO DE SIESTA HOY")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.greenPrimary)
                    Spacer()
                    if currentNapMin > 0 {
                        Text("−\(napCreditMin) min esta noche")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.bold)
                            .foregroundColor(BevelColors.greenPrimary)
                    }
                }
                Text("Registrar una siesta reduce tu necesidad de sueño nocturno y ajusta automáticamente la hora recomendada para acostarte.")
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(BevelColors.textSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets, id: \.self) { mins in
                            let active = currentNapMin == mins
                            Button {
                                AppHaptics.selection()
                                store.logNap(minutes: mins, for: todayIso)
                            } label: {
                                Text(mins == 0 ? "Sin siesta" : "\(mins) min")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                                    .foregroundColor(active ? .white : BevelColors.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(active ? BevelColors.emeraldEnd : BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            AppHaptics.selection()
                            showExactNapSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "clock.badge.plus").font(.system(size: 11, weight: .bold))
                                Text("Horario exacto").font(ImprovingFont.caption(12)).fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.skyBlue)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(BevelColors.skySoftBg))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }

    private func smartAlarmStudioCard(
        need: (baseMin: Int, debtMin: Int, strainExtraMin: Int, napCreditMin: Int, goalPct: Int, totalMin: Int),
        plan: ComputedSleepNotificationPlan
    ) -> some View {
        let cfg = store.notificationSettings
        let watchCfg = store.currentWatchAlarmConfig
        let armedOnWatch = store.isSmartAlarmArmedOnWatch()

        return BevelCard {
            VStack(alignment: .leading, spacing: 14) {
                // Header + Master Toggle
                Toggle(isOn: Binding(
                    get: { store.smartAlarmEnabled },
                    set: { store.setSmartAlarmEnabled($0, promptPermission: true) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Image(systemName: "alarm.waves.left.and.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(BevelColors.periwinkleStart)
                            Text("Alarma Inteligente")
                                .font(ImprovingFont.cardTitle(15.5))
                                .foregroundColor(BevelColors.textPrimary)
                        }
                        Text(store.smartAlarmEnabled
                             ? "Ventana óptima \(watchCfg.windowRangeText) · \(cfg.smartAlarmMode.title)"
                             : "Despierta en sueño ligero con Apple Watch + respaldo iPhone")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }

                // Honest Apple Watch Armed Status Banner
                if store.smartAlarmEnabled {
                    smartAlarmWatchStatusBanner(armedOnWatch: armedOnWatch, watchCfg: watchCfg)
                }

                Divider().background(BevelColors.divider)

                // Target wake-up time picker
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hora límite de despertar")
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(BevelColors.textPrimary)
                        Text(watchCfg.effectiveWindowMinutes > 0
                             ? "Te despertará entre \(watchCfg.windowStartTimeText) y \(watchCfg.targetTimeText)"
                             : "Disparo exacto a las \(watchCfg.targetTimeText)")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.skyBlue)
                    }
                    Spacer()
                    DatePicker("", selection: wakeTimeBinding, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }

                // 3-Mode Selector (Bevel Light Sleep / WHOOP Sleep Goal / Exact Time)
                smartAlarmModePicker(currentMode: cfg.smartAlarmMode)

                // Optimal Window Chips (watchOS 30-min WKExtendedRuntimeSession sweet spot)
                if cfg.smartAlarmMode != .exactTime {
                    smartAlarmWindowChips(currentWindow: cfg.smartAlarmWindowMinutes)
                }

                // Weekday schedule chips (empty = every day)
                smartAlarmWeekdayChips(selectedWeekdays: cfg.smartAlarmWeekdays)

                Divider().background(BevelColors.divider)

                // Progressive Haptic Profile + Snooze
                HStack {
                    Text("Vibración en Apple Watch")
                        .font(ImprovingFont.body(13))
                        .foregroundColor(BevelColors.textSecondary)
                    Spacer()
                    Picker("Vibración", selection: Binding(
                        get: { store.notificationSettings.smartAlarmHapticProfile },
                        set: { val in
                            var next = store.notificationSettings
                            next.smartAlarmHapticProfile = val
                            store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                        }
                    )) {
                        ForEach(WatchSmartAlarmHapticProfile.allCases, id: \.self) { p in
                            Text(p.title).tag(p)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(BevelColors.periwinkleStart)
                }

                HStack {
                    Text("Posponer en Watch")
                        .font(ImprovingFont.body(13))
                        .foregroundColor(BevelColors.textSecondary)
                    Spacer()
                    Picker("Posponer", selection: Binding(
                        get: { store.notificationSettings.smartAlarmSnoozeMinutes },
                        set: { val in
                            var next = store.notificationSettings
                            next.smartAlarmSnoozeMinutes = val
                            store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                        }
                    )) {
                        Text("Desactivado").tag(0)
                        Text("5 min").tag(5)
                        Text("9 min").tag(9)
                    }
                    .pickerStyle(.menu)
                    .tint(BevelColors.skyBlue)
                }

                Toggle(isOn: Binding(
                    get: { store.notificationSettings.smartAlarmBackupSoundEnabled },
                    set: { val in
                        var next = store.notificationSettings
                        next.smartAlarmBackupSoundEnabled = val
                        store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sonido de respaldo en iPhone (24s crescendo)")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("Solo suena a las \(plan.wakeLabel) si el Watch no te ha despertado antes")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                    }
                }

                // Shortcuts Automation Tip (same frictionless pattern as Bevel)
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "applewatch.radiowaves.left.and.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                        .padding(.top, 2)
                    Text("Consejo: abre Improving en el Apple Watch y pulsa «Armar para dormir», o crea en Apple Atajos la automatización «Al empezar Descanso → Armar Alarma Inteligente».")
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textSecondary)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }

    private func smartAlarmWatchStatusBanner(armedOnWatch: Bool, watchCfg: WatchSmartAlarmConfig) -> some View {
        let tint: Color = armedOnWatch ? BevelColors.greenPrimary : BevelColors.amberStart
        return HStack(spacing: 10) {
            Image(systemName: armedOnWatch ? "checkmark.shield.fill" : "exclamationmark.applewatch")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(armedOnWatch ? "Armada en Apple Watch ✓" : "Pendiente de armar en Apple Watch")
                    .font(ImprovingFont.caption(12.5))
                    .fontWeight(.bold)
                    .foregroundColor(tint)
                Text(armedOnWatch
                     ? "Sesión de fase ligera lista (\(watchCfg.windowRangeText)). Respaldo iPhone activo a las \(watchCfg.targetTimeText)."
                     : "Configuración enviada al Watch (\(watchCfg.windowRangeText)). Pulsa «Apagar luces y dormir» en el reloj al acostarte.")
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(BevelColors.textSecondary)
            }
            Spacer(minLength: 4)
            Button {
                AppHaptics.selection()
                store.pushWatchSnapshotNow(force: true)
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(tint)
                    .padding(7)
                    .background(Circle().fill(tint.opacity(0.15)))
            }
            .buttonStyle(.plain)
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.11)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(tint.opacity(0.28), lineWidth: 1))
    }

    private func smartAlarmModePicker(currentMode: WatchSmartAlarmMode) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MODO DE DESPERTAR")
                .font(ImprovingFont.microLabel(10))
                .foregroundColor(BevelColors.textMuted)
            HStack(spacing: 8) {
                ForEach(WatchSmartAlarmMode.allCases, id: \.self) { mode in
                    let selected = currentMode == mode
                    Button {
                        AppHaptics.selection()
                        var next = store.notificationSettings
                        next.smartAlarmMode = mode
                        if mode != .exactTime && next.smartAlarmWindowMinutes == 0 {
                            next.smartAlarmWindowMinutes = 20
                        }
                        store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: mode.sfSymbol)
                                .font(.system(size: 12, weight: .semibold))
                            Text(mode.shortTitle)
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.bold)
                        }
                        .foregroundColor(selected ? .white : BevelColors.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? BevelColors.indigoEnd : BevelColors.cardSubtle))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(currentMode.subtitle)
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(BevelColors.textMuted)
        }
    }

    private func smartAlarmWindowChips(currentWindow: Int) -> some View {
        let options = [10, 15, 20, 30]
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("VENTANA ÓPTIMA DE SUEÑO LIGERO")
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(BevelColors.textMuted)
                Spacer()
                Text("Máx. 30 min (watchOS)")
                    .font(ImprovingFont.microLabel(9.5))
                    .foregroundColor(BevelColors.textMuted)
            }
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { mins in
                    let active = currentWindow == mins
                    Button {
                        AppHaptics.selection()
                        var next = store.notificationSettings
                        next.smartAlarmWindowMinutes = mins
                        store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                    } label: {
                        Text("\(mins) min")
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                            .foregroundColor(active ? .white : BevelColors.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(active ? BevelColors.skyBlue : BevelColors.cardSubtle))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func smartAlarmWeekdayChips(selectedWeekdays: [Int]) -> some View {
        // Spanish week order Mon(2)..Sun(1)
        let days: [(id: Int, label: String)] = [
            (2, "L"), (3, "M"), (4, "X"), (5, "J"), (6, "V"), (7, "S"), (1, "D")
        ]
        let activeSet = Set(selectedWeekdays)
        let summaryLabel: String = {
            if activeSet.isEmpty || activeSet.count == 7 { return "Todos los días" }
            if activeSet == Set([2, 3, 4, 5, 6]) { return "Lunes a viernes" }
            if activeSet == Set([7, 1]) { return "Fines de semana" }
            return days.filter { activeSet.contains($0.id) }.map(\.label).joined(separator: " · ")
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("REPETICIÓN")
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(BevelColors.textMuted)
                Spacer()
                Text(summaryLabel)
                    .font(ImprovingFont.caption(11.5))
                    .fontWeight(.semibold)
                    .foregroundColor(BevelColors.textSecondary)
            }
            HStack(spacing: 6) {
                ForEach(days, id: \.id) { d in
                    let isOn = activeSet.isEmpty || activeSet.contains(d.id)
                    Button {
                        AppHaptics.selection()
                        var nextSet = activeSet.isEmpty ? Set(days.map(\.id)) : activeSet
                        if nextSet.contains(d.id) {
                            nextSet.remove(d.id)
                        } else {
                            nextSet.insert(d.id)
                        }
                        var next = store.notificationSettings
                        next.smartAlarmWeekdays = (nextSet.isEmpty || nextSet.count == 7) ? [] : Array(nextSet).sorted()
                        store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                    } label: {
                        Text(d.label)
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                            .foregroundColor(isOn ? .white : BevelColors.textMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Circle().fill(isOn ? BevelColors.periwinkleStart : BevelColors.cardSubtle))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func smartAlarmHistoryCard(records: [WatchSmartAlarmWakeRecord]) -> some View {
        let recent = Array(records.prefix(5))
        let avgEarly: Int = {
            let early = records.prefix(14).map(\.minutesBeforeDeadline)
            guard !early.isEmpty else { return 0 }
            return Int((Double(early.reduce(0, +)) / Double(early.count)).rounded())
        }()

        return BevelCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("HISTORIAL DE DESPERTARES INTELIGENTES")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Spacer()
                    if avgEarly > 0 {
                        Text("Media −\(avgEarly) min")
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.bold)
                            .foregroundColor(BevelColors.greenPrimary)
                    }
                }
                ForEach(recent) { rec in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(rec.dateIso) · \(AppFormatters.hhmm.string(from: rec.actualWakeDate))")
                                .font(ImprovingFont.body(13))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                                .monospacedDigit()
                            Text(rec.reason.label)
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        Spacer()
                        Text(rec.minutesBeforeDeadline > 0 ? "−\(rec.minutesBeforeDeadline)m" : "Límite")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.bold)
                            .foregroundColor(rec.minutesBeforeDeadline > 0 ? BevelColors.greenPrimary : BevelColors.textMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill((rec.minutesBeforeDeadline > 0 ? BevelColors.greenPrimary : BevelColors.textMuted).opacity(0.14)))
                    }
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - 4. Estrés Detail Screen (5-Minute High-Res + Real Computed Zone Durations)

struct EstresScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    var onOpenTrend: ((EffortTrendItem) -> Void)? = nil
    var onOpenWorkout: ((EffortEventItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var showInfoSheet: Bool = false

    private func formatHM(_ mins: Int) -> String {
        String(format: "%d:%02d:00", mins / 60, mins % 60)
    }

    var body: some View {
        let samples = store.stressSamplesToday
        let workoutOverlays = store.workoutTimelineOverlaysToday
        let avail = store.dataAvailability
        let has5mSamples = !(store.currentDaySummary?.stressSamples5m.isEmpty ?? true)
        let stepMin = samples.isEmpty ? 0 : (has5mSamples ? 5 : 60)
        // M3: 4 Bevel-calibrated stress bands in a single unified view (0–25 Descanso, 26–50 Bajo, 51–75 Moderado, 76–100 Alto)
        let highBins = samples.filter { $0.value > 75 }.count
        let modBins = samples.filter { $0.value > 50 && $0.value <= 75 }.count
        let lowBins = samples.filter { $0.value > 25 && $0.value <= 50 }.count
        let restBins = samples.filter { $0.value <= 25 }.count
        let totalBins = max(samples.count, 1)
        let highMin = highBins * stepMin
        let modMin = modBins * stepMin
        let lowMin = lowBins * stepMin
        let restMin = restBins * stepMin
        let totalMin = samples.count * stepMin
        let highPct = samples.isEmpty ? 0 : Int((Double(highBins) / Double(totalBins) * 100.0).rounded())
        let modPct = samples.isEmpty ? 0 : Int((Double(modBins) / Double(totalBins) * 100.0).rounded())
        let lowPct = samples.isEmpty ? 0 : Int((Double(lowBins) / Double(totalBins) * 100.0).rounded())
        let restPct = samples.isEmpty ? 0 : max(0, 100 - highPct - modPct - lowPct)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AtmosphericHeroHeader(
                    title: "Estrés",
                    subtitle: store.fullDateLabel,
                    style: .stress,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    canGoNextDay: store.dayOffset > 0,
                    onRightPrimary: { showShareSheet = true },
                    onRightSecondary: { showInfoSheet = true }
                ) {
                    VStack(spacing: 10) {
                        StressRadialDial(
                            score: store.displayStressScore,
                            statusLabel: store.stressStatusLabel,
                            size: 176,
                            isHeroGauge: true,
                            hasData: avail.hasStressData,
                            useWhoopScale: store.usesWhoopStressScale
                        )
                        if avail.hasStressData {
                            let labelPrefix = store.dayOffset == 0
                                ? (store.lastStressSampleTimeLabel.map { "Actual \($0)" } ?? "Actual")
                                : "Media del día"
                            let avgTxt = store.formatStressScore(store.stressAvg ?? store.stressScore)
                            let rangeParts: [String] = [
                                "\(labelPrefix) · Media \(avgTxt)",
                                store.stressMax.map { "Máx \(store.formatStressScore($0))" },
                                store.stressMin.map { "Mín \(store.formatStressScore($0))" }
                            ].compactMap { $0 }
                            Text(rangeParts.joined(separator: " · "))
                                .font(ImprovingFont.caption(12))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(BevelColors.cardSubtle))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        HeaderedMetricCard(
                            icon: "waveform.path.ecg",
                            title: "VFC media",
                            value: avail.hasHrvData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.hrvMs) : "--",
                            unit: "ms"
                        )
                        let avgHrVal: Int? = {
                            if let rhr = store.currentDaySummary?.restingHrBpm, store.dayOffset > 0 {
                                return Int(rhr.rounded())
                            }
                            return store.liveHrBpm
                        }()
                        HeaderedMetricCard(
                            icon: "heart.fill",
                            title: store.dayOffset == 0 ? "FC actual" : "FC en reposo",
                            value: avgHrVal.map { "\($0)" } ?? "--",
                            unit: "ppm"
                        )
                    }

                    LiveAiCoachingCard(section: .estres, store: store)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.fullDateLabel)
                            .font(ImprovingFont.cardTitle(16))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("\(store.dayOffset == 0 ? "ESTRÉS DE HOY" : "ESTRÉS DEL DÍA") (\(has5mSamples ? "DETALLE CADA 5 MIN" : "RESUMEN HORARIO"))")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .padding(.top, 4)

                    Timeline24hChart(
                        samples: samples,
                        isEnergy: false,
                        sleepWindowMinutes: store.sleepWindowMinutes,
                        workoutWindows: workoutOverlays
                    )

                    if store.sleepWindowMinutes != nil || !workoutOverlays.isEmpty {
                        HStack(spacing: 14) {
                            if store.sleepWindowMinutes != nil {
                                HStack(spacing: 5) {
                                    Circle().fill(Color(hex: 0x7A90EE)).frame(width: 7, height: 7)
                                    Text("Sueño").font(ImprovingFont.caption(11.5)).foregroundColor(BevelColors.textSecondary)
                                }
                            }
                            if !workoutOverlays.isEmpty {
                                HStack(spacing: 5) {
                                    Circle().fill(Color(hex: 0xF97316)).frame(width: 7, height: 7)
                                    Text("Entreno (estrés físico)").font(ImprovingFont.caption(11.5)).foregroundColor(BevelColors.textSecondary)
                                }
                            }
                            Spacer()
                        }
                    }

                    if !samples.isEmpty {
                        HStack {
                            Text("\(samples.count) mediciones reales")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.textMuted)
                            Spacer()
                            Text("Cobertura: ")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(BevelColors.textMuted)
                            Text(formatHM(totalMin))
                                .font(ImprovingFont.cardTitle(13.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                        }

                        stressZonePill(label: "Alto", pct: highPct, duration: formatHM(highMin), color: BevelColors.redAlert)
                        stressZonePill(label: "Moderado", pct: modPct, duration: formatHM(modMin), color: BevelColors.amberStart)
                        stressZonePill(label: "Bajo", pct: lowPct, duration: formatHM(lowMin), color: BevelColors.tealLow)
                        stressZonePill(label: "Descanso", pct: restPct, duration: formatHM(restMin), color: BevelColors.skyBlue)
                    }

                    if !workoutOverlays.isEmpty {
                        Text("Estrés en entrenamientos")
                            .font(ImprovingFont.sectionTitle(18))
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.top, 4)

                        ForEach(workoutOverlays) { ov in
                            workoutStressRow(ov)
                        }
                    }

                    Text("Tendencias")
                        .font(ImprovingFont.sectionTitle(18))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.top, 6)

                    let stressIcons = ["speedometer", "moon.zzz.fill"]
                    ForEach(Array(store.stressTrends.enumerated()), id: \.element.id) { idx, item in
                        BevelTrendLightCard(
                            trend: item,
                            systemIcon: stressIcons[idx % stressIcons.count],
                            onClick: { onOpenTrend?(item) }
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 150)
        }
        .background(BevelColors.canvas)
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .stress, onClose: { showShareSheet = false })
        }
        .sheet(isPresented: $showInfoSheet) {
            MetricMethodologyInfoSheet(kind: .stress, onClose: { showInfoSheet = false })
        }
    }

    private func stressZonePill(label: String, pct: Int, duration: String, color: Color) -> some View {
        BevelCard(cornerRadius: 16) {
            HStack(spacing: 10) {
                Text(label)
                    .font(ImprovingFont.cardTitle(14))
                    .foregroundColor(BevelColors.textPrimary)
                    .frame(width: 76, alignment: .leading)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(color.opacity(0.18)).frame(height: 8)
                        if pct > 0 {
                            Capsule().fill(color).frame(width: max(6, geo.size.width * CGFloat(pct) / 100.0), height: 8)
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 16)

                Text("\(pct)%")
                    .font(ImprovingFont.cardTitle(14))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textPrimary)
                    .frame(width: 38, alignment: .trailing)

                Text(duration)
                    .font(ImprovingFont.caption(13.5))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textSecondary)
                    .frame(width: 62, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
        }
    }

    private func workoutStressRow(_ ov: TimelineWorkoutOverlay) -> some View {
        Button {
            onOpenWorkout?(ov.workout)
        } label: {
            BevelCard(cornerRadius: 18) {
                HStack(spacing: 12) {
                    Image(systemName: ov.sfSymbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color(hex: 0xFB923C))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color(hex: 0xF97316).opacity(0.16)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(ov.timeRange)
                            .font(ImprovingFont.caption(11.5))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textMuted)
                        Text(ov.title)
                            .font(ImprovingFont.cardTitle(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .lineLimit(1)
                        Text("\(ov.durationMin) min · Esfuerzo \(ov.strainPct)%")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .trailing, spacing: 2) {
                        if let avg = ov.avgWorkoutStress {
                            Text("Prom. \(avg)")
                                .font(ImprovingFont.cardTitle(14.5))
                                .monospacedDigit()
                                .foregroundColor(avg >= 68 ? BevelColors.coralHigh : Color(hex: 0xFB923C))
                        } else {
                            Text("Sin FC")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        if let pk = ov.peakWorkoutStress {
                            Text("Pico \(pk)")
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textSecondary)
                        }
                    }
                }
                .padding(14)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 5. Reservas de Energía Detail Screen (5-Minute High-Res + Real Charge/Drain)

struct EnergiaScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    let onOpenSleepSession: () -> Void
    var onOpenWorkout: ((EffortEventItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var showInfoSheet: Bool = false

    var body: some View {
        let avail = store.dataAvailability
        let energySamples = store.energySamplesToday
        let stressSamples = store.stressSamplesToday
        let workoutOverlays = store.workoutTimelineOverlaysToday
        let batteryFillColor: Color = !avail.hasEnergyData ? BevelColors.textMuted : (store.energyPercent >= 55 ? BevelColors.greenPrimary : BevelColors.amberStart)

        // Latest point achieving the daily peak (accurately marks wake-up peak when plateaued at ceiling)
        let peakSample: TimedBiometricPoint? = energySamples.reduce(nil) { best, pt in
            guard let b = best else { return pt }
            return pt.value >= b.value ? pt : b
        }
        // Conservation-of-energy totals across the 24h timeline:
        // captures full overnight sleep recharge (+ naps) even if energy dipped slightly before bedtime!
        let chargedPct: Int? = {
            guard energySamples.count >= 2 else { return nil }
            let gain = zip(energySamples, energySamples.dropFirst()).reduce(0.0) { acc, pair in
                acc + max(pair.1.value - pair.0.value, 0.0)
            }
            return max(Int(gain.rounded()), 0)
        }()
        let drainedPct: Int? = {
            guard energySamples.count >= 2 else { return nil }
            let loss = zip(energySamples, energySamples.dropFirst()).reduce(0.0) { acc, pair in
                acc + max(pair.0.value - pair.1.value, 0.0)
            }
            return max(Int(loss.rounded()), 0)
        }()
        let peakTimeLabel: String? = peakSample.map {
            String(format: "%02d:%02d", ($0.minuteOfDay / 60) % 24, $0.minuteOfDay % 60)
        }
        let confirmedNaps = store.confirmedNapSessionsToday
        let liveDrainForecast: (ratePerHour: Double, projectedBedtimePct: Int)? = {
            guard store.dayOffset == 0,
                  let pk = peakSample,
                  let latest = energySamples.last,
                  latest.minuteOfDay > pk.minuteOfDay + 90 else { return nil }
            let elapsedH = Double(latest.minuteOfDay - pk.minuteOfDay) / 60.0
            let netDrop = pk.value - latest.value
            guard elapsedH >= 1.5, netDrop >= 1.5 else { return nil }
            let rate = min(max(netDrop / elapsedH, 1.5), 8.5)
            let bedtimeMin = 23 * 60 + 30
            let remH = max(Double(bedtimeMin - latest.minuteOfDay) / 60.0, 0.0)
            let projected = max(min(Int((latest.value - rate * remH).rounded()), 100), 5)
            return (rate, projected)
        }()

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AtmosphericHeroHeader(
                    title: "Reservas de energía",
                    subtitle: store.fullDateLabel,
                    style: .energy,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    canGoNextDay: store.dayOffset > 0,
                    rightPrimaryIcon: "square.and.arrow.up",
                    onRightPrimary: { showShareSheet = true },
                    rightSecondaryIcon: "info.circle",
                    onRightSecondary: { showInfoSheet = true }
                ) {
                    VStack(spacing: 14) {
                        HStack(spacing: 4) {
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(batteryFillColor.opacity(0.22))
                                    .frame(width: 196, height: 88)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .strokeBorder(batteryFillColor.opacity(0.45), lineWidth: 1.8)
                                    )
                                    .shadow(color: batteryFillColor.opacity(0.28), radius: 18)

                                if avail.hasEnergyData {
                                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [batteryFillColor, batteryFillColor.opacity(0.85)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: max(22, 188 * CGFloat(store.energyPercent) / 100.0), height: 80)
                                        .padding(.leading, 4)
                                }

                                VStack(spacing: 2) {
                                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                                        Text(avail.hasEnergyData ? "\(store.energyPercent)" : "--")
                                            .font(ImprovingFont.displayLarge(34))
                                            .monospacedDigit()
                                            .foregroundColor(avail.hasEnergyData ? .white : BevelColors.textPrimary)
                                        if avail.hasEnergyData {
                                            Text("%")
                                                .font(ImprovingFont.sectionTitle(18))
                                                .foregroundColor(.white.opacity(0.9))
                                        }
                                    }
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(avail.hasEnergyData ? .white.opacity(0.9) : BevelColors.textSecondary)
                                }
                                .frame(width: 196)
                            }

                            RoundedRectangle(cornerRadius: 4)
                                .fill(batteryFillColor.opacity(0.45))
                                .frame(width: 7, height: 30)
                        }

                        if let pk = peakSample, let tStr = peakTimeLabel {
                            HStack(spacing: 4) {
                                Text("Pico de carga hasta")
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(BevelColors.textSecondary)
                                Text("\(Int(pk.value.rounded())) % a las \(tStr)")
                                    .font(ImprovingFont.caption(13))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                            }
                        } else {
                            Text("Sin mediciones de energía registradas hoy")
                                .font(ImprovingFont.caption(13))
                                .foregroundColor(BevelColors.textMuted)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        BevelCard(cornerRadius: 18) {
                            VStack(spacing: 4) {
                                Text(chargedPct.map { "+\($0)%" } ?? "--")
                                    .font(ImprovingFont.metricHero(22))
                                    .foregroundColor(chargedPct != nil ? BevelColors.greenPrimary : BevelColors.textMuted)
                                Text("Total cargado")
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(BevelColors.textPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                        }

                        BevelCard(cornerRadius: 18) {
                            VStack(spacing: 4) {
                                Text(drainedPct.map { "-\($0)%" } ?? "--")
                                    .font(ImprovingFont.metricHero(22))
                                    .foregroundColor(drainedPct != nil ? BevelColors.coralHigh : BevelColors.textMuted)
                                Text("Total gastado")
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(BevelColors.textPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                        }
                    }

                    if let fc = liveDrainForecast {
                        HStack(spacing: 8) {
                            Image(systemName: "chart.line.downtrend.xyaxis")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(BevelColors.skyBlue)
                            Text(String(format: "Ritmo actual −%.1f %%/h · Estimación 23:30: ~%d %%", locale: Locale(identifier: "es_ES"), fc.ratePerHour, fc.projectedBedtimePct))
                                .font(ImprovingFont.caption(12))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textSecondary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(BevelColors.card))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
                    }

                    LiveAiCoachingCard(section: .energia, store: store)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.fullDateLabel)
                            .font(ImprovingFont.cardTitle(16))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("NIVEL DE ENERGÍA (DETALLE CADA 5 MIN)")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.textMuted)
                    }

                    Timeline24hChart(
                        samples: energySamples,
                        isEnergy: true,
                        sleepWindowMinutes: store.sleepWindowMinutes,
                        workoutWindows: workoutOverlays,
                        fillArea: true
                    )

                    if store.sleepWindowMinutes != nil || !workoutOverlays.isEmpty {
                        HStack(spacing: 14) {
                            if store.sleepWindowMinutes != nil {
                                HStack(spacing: 5) {
                                    Circle().fill(Color(hex: 0x7A90EE)).frame(width: 7, height: 7)
                                    Text("Sueño (+recarga)").font(ImprovingFont.caption(11.5)).foregroundColor(BevelColors.textSecondary)
                                }
                            }
                            if !workoutOverlays.isEmpty {
                                HStack(spacing: 5) {
                                    Circle().fill(Color(hex: 0xF97316)).frame(width: 7, height: 7)
                                    Text("Entrenos (−gasto)").font(ImprovingFont.caption(11.5)).foregroundColor(BevelColors.textSecondary)
                                }
                            }
                            Spacer()
                        }
                    }

                    if !stressSamples.isEmpty {
                        Text("ESTRÉS SINCRONIZADO")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.textMuted)
                            .padding(.top, 4)

                        Timeline24hChart(
                            samples: stressSamples,
                            isEnergy: false,
                            sleepWindowMinutes: store.sleepWindowMinutes,
                            workoutWindows: workoutOverlays
                        )
                    }

                    // Uso de energía: Sueño (+recarga) + Siestas (+recarga) + Entrenamientos (−gasto real)
                    if avail.hasSleepData || !confirmedNaps.isEmpty || !workoutOverlays.isEmpty {
                        let totalWorkoutDrain = workoutOverlays.reduce(0) { acc, ov in
                            acc + abs(min(ov.energyDeltaPct ?? 0, 0))
                        }
                        HStack {
                            Text("Uso de energía")
                                .font(ImprovingFont.sectionTitle(18))
                                .foregroundColor(BevelColors.textPrimary)
                            Spacer()
                            if totalWorkoutDrain > 0, let totDrain = drainedPct, totDrain >= totalWorkoutDrain {
                                let baseDrain = max(totDrain - totalWorkoutDrain, 0)
                                Text("Entrenos −\(totalWorkoutDrain)% · Día −\(baseDrain)%")
                                    .font(ImprovingFont.caption(11.5))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }
                        .padding(.top, 4)

                        if avail.hasSleepData {
                            let sleepChargePct: Int? = {
                                guard let sw = store.sleepWindowMinutes, energySamples.count >= 2 else { return chargedPct }
                                let inSleep = energySamples.filter { $0.minuteOfDay >= max(sw.lowerBound - 15, 0) && $0.minuteOfDay <= min(sw.upperBound + 15, 1439) }
                                guard inSleep.count >= 2 else { return chargedPct }
                                let gain = zip(inSleep, inSleep.dropFirst()).reduce(0.0) { acc, pair in
                                    acc + max(pair.1.value - pair.0.value, 0.0)
                                }
                                let rounded = Int(gain.rounded())
                                return rounded > 0 ? rounded : chargedPct
                            }()
                            Button(action: onOpenSleepSession) {
                                BevelCard(cornerRadius: 20) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "moon.stars.fill")
                                            .font(.system(size: 17))
                                            .foregroundColor(BevelColors.periwinkleStart)
                                            .frame(width: 42, height: 42)
                                            .background(Circle().fill(BevelColors.indigoSoftBg))
                                        VStack(alignment: .leading, spacing: 2) {
                                            if let s = store.currentDaySummary?.sleepSession?.startTimeLabel,
                                               let e = store.currentDaySummary?.sleepSession?.endTimeLabel {
                                                Text("\(s) - \(e)").font(ImprovingFont.caption(12)).foregroundColor(BevelColors.textMuted)
                                            }
                                            Text("Sueño principal").font(ImprovingFont.cardTitle(15)).foregroundColor(BevelColors.textPrimary)
                                            Text("○ \(store.displaySleepPercent)%   🛏 \(store.sleepDurationText)")
                                                .font(ImprovingFont.caption(12.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                        Spacer()
                                        if let c = sleepChargePct {
                                            Text("+\(c)%")
                                                .font(ImprovingFont.cardTitle(16))
                                                .monospacedDigit()
                                                .foregroundColor(BevelColors.greenPrimary)
                                        }
                                    }
                                    .padding(16)
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach(confirmedNaps) { nap in
                            BevelCard(cornerRadius: 20) {
                                HStack(spacing: 12) {
                                    Image(systemName: "powersleep")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundColor(BevelColors.greenPrimary)
                                        .frame(width: 42, height: 42)
                                        .background(Circle().fill(BevelColors.greenSoftBg))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(nap.timeRangeLabel())
                                            .font(ImprovingFont.caption(12))
                                            .monospacedDigit()
                                            .foregroundColor(BevelColors.textMuted)
                                        Text("Siesta · \(nap.durationMinutes) min")
                                            .font(ImprovingFont.cardTitle(15))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("\(nap.source.displayBadge) · −\(nap.sleepCreditMinutes) min deuda")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                    Spacer()
                                    Text("+\(nap.estimatedEnergyRechargePct)%")
                                        .font(ImprovingFont.cardTitle(16))
                                        .monospacedDigit()
                                        .foregroundColor(BevelColors.greenPrimary)
                                }
                                .padding(16)
                            }
                        }

                        ForEach(workoutOverlays) { ov in
                            workoutEnergyCard(ov)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 150)
        }
        .background(BevelColors.canvas)
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .energy, onClose: { showShareSheet = false })
        }
        .sheet(isPresented: $showInfoSheet) {
            MetricMethodologyInfoSheet(kind: .energy, onClose: { showInfoSheet = false })
        }
    }

    private func workoutEnergyCard(_ ov: TimelineWorkoutOverlay) -> some View {
        Button {
            onOpenWorkout?(ov.workout)
        } label: {
            BevelCard(cornerRadius: 20) {
                HStack(spacing: 12) {
                    Image(systemName: ov.sfSymbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Color(hex: 0xFB923C))
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(Color(hex: 0xF97316).opacity(0.16)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(ov.timeRange)
                            .font(ImprovingFont.caption(12))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textMuted)
                        Text(ov.title)
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(BevelColors.textPrimary)
                            .lineLimit(1)
                        let hrPart = ov.workout.avgHrBpm > 0 ? " · \(ov.workout.avgHrBpm) ppm" : ""
                        let kcalPart = ov.workout.kcal > 0 ? " · \(ov.workout.kcal) kcal" : ""
                        Text("\(ov.durationMin) min · Esfuerzo \(ov.strainPct)%\(hrPart)\(kcalPart)")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    if let delta = ov.energyDeltaPct {
                        let absD = abs(min(delta, 0))
                        Text(absD > 0 ? "−\(absD)%" : "0%")
                            .font(ImprovingFont.cardTitle(16))
                            .monospacedDigit()
                            .foregroundColor(absD > 0 ? BevelColors.coralHigh : BevelColors.textMuted)
                    }
                }
                .padding(16)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Sleep Onset Latency & Circadian Midpoint Alignment Card (Apartado 1.7)

struct CircadianAndSleepLatencyCard: View {
    var store: ImprovingStore

    var body: some View {
        let snap = store.circadianAndLatencySnapshot

        BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "compass.drawing")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Text("LATENCIA Y ALINEACIÓN CIRCADIANA")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    if let align = snap.alignmentPct {
                        Text("\(align)% alineado")
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .foregroundColor(align >= 78 ? BevelColors.greenPrimary : BevelColors.amberStart)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill((align >= 78 ? BevelColors.greenPrimary : BevelColors.amberStart).opacity(0.14)))
                    }
                }

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Latencia de sueño")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                        Text(snap.estimatedLatencyMinutes.map { "\($0) min" } ?? "--")
                            .font(ImprovingFont.cardTitle(16))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                        Text(snap.latencyStatus)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Punto medio nocturno")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                        Text(snap.lastNightMidpointLabel ?? "--:--")
                            .font(ImprovingFont.cardTitle(16))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                        Text(snap.typicalMidpointLabel.map { "Habitual: \($0)" } ?? "Calibrando base")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }

                Text(snap.summaryText)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(BevelColors.textMuted)
            }
            .padding(16)
        }
    }
}

// MARK: - M1: Pending Nap Confirmation Banner & Nap Edit / Manual Time Sheets

struct PendingNapConfirmationCard: View {
    let nap: NapSessionRecord
    let onConfirm: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: "powersleep")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(BevelColors.indigoSoftBg))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("SIESTA DETECTADA")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.periwinkleStart)
                            Text(nap.source.displayBadge)
                                .font(ImprovingFont.microLabel(9))
                                .foregroundColor(BevelColors.skyBlue)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(BevelColors.skySoftBg))
                        }
                        Text("¿Echaste una siesta de \(nap.timeRangeLabel()) (\(nap.durationMinutes) min)?")
                            .font(ImprovingFont.cardTitle(14))
                            .foregroundColor(BevelColors.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        let hrTxt = nap.avgHrBpm.map { "FC media \(Int($0.rounded())) ppm · " } ?? ""
                        Text("\(hrTxt)+\(nap.estimatedEnergyRechargePct)% Batería · −\(nap.sleepCreditMinutes) min sueño esta noche")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 10) {
                    Button(action: onConfirm) {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 13))
                            Text("Confirmar siesta")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.bold)
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(BevelColors.emeraldEnd))
                    }
                    .buttonStyle(.plain)

                    Button(action: onDismiss) {
                        Text("No era siesta")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(BevelColors.cardSubtle))
                            .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(BevelColors.periwinkleStart.opacity(0.32), lineWidth: 0.9)
        )
    }
}

struct NapEditModalSheet: View {
    let nap: NapSessionRecord
    let onSave: (Int64, Int64) -> Void
    let onDelete: () -> Void
    let onClose: () -> Void

    @State private var startDate: Date
    @State private var endDate: Date

    init(nap: NapSessionRecord, onSave: @escaping (Int64, Int64) -> Void, onDelete: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.nap = nap
        self.onSave = onSave
        self.onDelete = onDelete
        self.onClose = onClose
        _startDate = State(initialValue: Date(timeIntervalSince1970: TimeInterval(nap.startEpochSec)))
        _endDate = State(initialValue: Date(timeIntervalSince1970: TimeInterval(nap.endEpochSec)))
    }

    private var durationMinutes: Int {
        max(Int((endDate.timeIntervalSince(startDate) / 60.0).rounded()), 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Horario de la siesta") {
                    DatePicker("Inicio", selection: $startDate, displayedComponents: .hourAndMinute)
                    DatePicker("Fin", selection: $endDate, displayedComponents: .hourAndMinute)
                    HStack {
                        Text("Duración")
                        Spacer()
                        Text("\(durationMinutes) min")
                            .monospacedDigit()
                            .foregroundColor(durationMinutes >= 10 && durationMinutes <= 180 ? BevelColors.greenPrimary : BevelColors.coralHigh)
                    }
                }
                Section {
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        HStack {
                            Spacer()
                            Label("No era siesta (eliminar)", systemImage: "trash")
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle("Editar siesta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancelar", action: onClose)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Guardar") {
                        onSave(Int64(startDate.timeIntervalSince1970), Int64(endDate.timeIntervalSince1970))
                    }
                    .fontWeight(.bold)
                    .disabled(durationMinutes < 10 || durationMinutes > 180)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct AddManualNapTimeSheet: View {
    let dateIso: String
    let onSave: (Int64, Int64) -> Void
    let onClose: () -> Void

    @State private var startDate: Date
    @State private var endDate: Date

    init(dateIso: String, onSave: @escaping (Int64, Int64) -> Void, onClose: @escaping () -> Void) {
        self.dateIso = dateIso
        self.onSave = onSave
        self.onClose = onClose
        let cal = Calendar.current
        let base = AppFormatters.parseIsoDay(dateIso, calendar: cal) ?? Date()
        let start = cal.date(bySettingHour: 15, minute: 0, second: 0, of: base) ?? base
        let end = cal.date(byAdding: .minute, value: 30, to: start) ?? start.addingTimeInterval(1800)
        _startDate = State(initialValue: start)
        _endDate = State(initialValue: end)
    }

    private var durationMinutes: Int {
        max(Int((endDate.timeIntervalSince(startDate) / 60.0).rounded()), 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Registrar siesta con horario exacto") {
                    DatePicker("Hora de inicio", selection: $startDate, displayedComponents: .hourAndMinute)
                    DatePicker("Hora de fin", selection: $endDate, displayedComponents: .hourAndMinute)
                    HStack {
                        Text("Duración")
                        Spacer()
                        Text("\(durationMinutes) min")
                            .monospacedDigit()
                            .foregroundColor(durationMinutes >= 10 && durationMinutes <= 180 ? BevelColors.greenPrimary : BevelColors.coralHigh)
                    }
                }
            }
            .navigationTitle("Añadir siesta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancelar", action: onClose)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Añadir") {
                        onSave(Int64(startDate.timeIntervalSince1970), Int64(endDate.timeIntervalSince1970))
                    }
                    .fontWeight(.bold)
                    .disabled(durationMinutes < 10 || durationMinutes > 180)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
