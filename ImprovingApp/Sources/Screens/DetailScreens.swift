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
    @Environment(\.colorScheme) private var colorScheme
    let kind: PillarInfoKind
    let onClose: () -> Void

    private var harmonizedAccent: Color {
        switch kind {
        case .strain: return DetailSemanticColors.strainWarm
        case .recovery, .biologicalAge: return DetailSemanticColors.recoveryGreen
        case .sleep: return DetailSemanticColors.sleepBlue
        case .stress: return AiRedesignPalette.primaryAccent
        case .energy: return DetailSemanticColors.recoveryGreen
        }
    }

    private func bulletTint(for index: Int) -> Color {
        switch index % 3 {
        case 0: return harmonizedAccent
        case 1: return AiRedesignPalette.primaryAccent
        default: return DetailSemanticColors.recoveryGreen
        }
    }

    var body: some View {
        let _ = colorScheme
        VStack(spacing: 0) {
            // Custom Glossy Liquid Glass Modal Top Bar (Mockups 5 & 6)
            ZStack {
                Text(kind.navTitle)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                HStack {
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        onClose()
                    } label: {
                        Text("Cerrar")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 7.5)
                            .background(AiLiquidGlassCapsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    AiSurfaceCard(cornerRadius: 22, ambientTint: harmonizedAccent) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(kind.headline)
                                .font(.system(size: 17.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text(kind.summary)
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                    }

                    ForEach(Array(kind.bullets.enumerated()), id: \.offset) { idx, b in
                        let tint = bulletTint(for: idx)
                        AiSurfaceCard(cornerRadius: 22) {
                            HStack(alignment: .top, spacing: 13) {
                                AiGlassIconBadge(systemName: b.icon, tint: tint, size: 38, iconSize: 16)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(b.title)
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text(b.detail)
                                        .font(ImprovingFont.body(13))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .lineSpacing(2.5)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(16)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 30)
            }
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Shared Pillar Detail Redesign Components (Light & OLED Dark — Exact Home/AI Aesthetic + Dynamic Semantic Colors)

enum DetailSemanticColors {
    static var isDark: Bool { AiRedesignPalette.isDark }
    static var ringTrack: Color { isDark ? Color(hex: 0x1E2228) : Color(hex: 0xCECAC1) }
    static var strainWarm: Color { isDark ? Color(hex: 0xD99254) : Color(hex: 0xB86B2B) }
    static var recoveryGreen: Color { isDark ? Color(hex: 0x5BC47D) : Color(hex: 0x2F7D4E) }
    static var sleepBlue: Color { isDark ? Color(hex: 0x6BA3F4) : Color(hex: 0x3F6C99) }
    static var hrCoral: Color { isDark ? Color(hex: 0xDC6B6B) : Color(hex: 0xB24646) }

    /// Dynamic 3-zone semantic color for Recovery (Red <34%, Amber 34-66%, Green >=67%).
    static func recoveryColor(pct: Int, hasData: Bool) -> Color {
        guard hasData else { return AiRedesignPalette.textMuted }
        if pct >= 67 { return recoveryGreen }
        if pct >= 34 { return strainWarm }
        return hrCoral
    }

    /// Dynamic semantic color for Strain (Warm ochre normally, shifting to coral on overreach above target).
    static func strainColor(progress: Double, targetRange: ClosedRange<Double>?, hasData: Bool) -> Color {
        guard hasData else { return AiRedesignPalette.textMuted }
        if let range = targetRange, progress > range.upperBound + 0.05 {
            return hrCoral
        }
        return strainWarm
    }

    /// Dynamic 3-zone semantic color for Sleep score (Blue >=75%, Amber 55-74%, Coral <55%).
    static func sleepColor(pct: Int, hasData: Bool) -> Color {
        guard hasData else { return AiRedesignPalette.textMuted }
        if pct >= 75 { return sleepBlue }
        if pct >= 55 { return strainWarm }
        return hrCoral
    }

    /// Maps trend status tone to harmonized semantic color in Light & Dark modes.
    static func trendStatusColor(_ tone: TrendStatusTone, lineHex: UInt64) -> Color {
        switch tone {
        case .normal:
            return isDark ? Color(hex: 0x5BC47D) : Color(hex: 0x3A7A50)
        case .optimalHigh, .optimalLow:
            return AiRedesignPalette.primaryAccent
        case .above, .warningHigh:
            return strainWarm
        case .below, .warningLow:
            // Preserve cool slate/blue cue for blue-series performance metrics; ochre for warm metrics
            if lineHex == 0x5BB3FF || lineHex == 0x7A9BF8 || lineHex == 0x6F8EAE || lineHex == 0x60A5FA {
                return AiRedesignPalette.primaryAccent
            }
            return strainWarm
        case .noData:
            return AiRedesignPalette.textMuted
        }
    }

    /// Refines raw trend hex into our cohesive Light/Dark palette while preserving its exact semantic hue.
    static func harmonizedTrendLineColor(hex: UInt64) -> Color {
        switch hex {
        case 0xF59E0B, 0xFB923C, 0xF97316, 0xFBBF24, 0xE5A058, 0xC68A57:
            return strainWarm
        case 0x34D399, 0x22C55E, 0x10B981, 0x3BD671, 0x5BC47D:
            return recoveryGreen
        case 0xF43F5E, 0xEF4444, 0xF06498, 0xF87171, 0xDA7674:
            return hrCoral
        case 0x5BB3FF, 0x60A5FA, 0x38BDF8, 0x7A9BF8, 0x818CF8, 0xA8BCFF, 0x6285FA:
            return sleepBlue
        default:
            return Color(hex: hex)
        }
    }
}

struct DetailPillarTopBar: View {
    let dateLabel: String
    let canGoNextDay: Bool
    let onBack: () -> Void
    let onPrevDay: () -> Void
    let onNextDay: () -> Void
    var rightPrimaryIcon: String = "square.and.arrow.up"
    let onRightPrimary: () -> Void
    var rightSecondaryIcon: String = "info.circle"
    let onRightSecondary: () -> Void

    var body: some View {
        ZStack {
            // Centered floating date pill (`< Ayer, 28 dic >`)
            HStack(spacing: 12) {
                Button {
                    AppHaptics.selection()
                    onPrevDay()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .frame(width: 24, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Día anterior")

                Text(dateLabel)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Button {
                    AppHaptics.selection()
                    onNextDay()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(canGoNextDay ? AiRedesignPalette.textSecondary : AiRedesignPalette.textMuted.opacity(0.35))
                        .frame(width: 24, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canGoNextDay)
                .accessibilityLabel("Día siguiente")
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(AiLiquidGlassCapsule(useLiveBlur: true))
            .padding(.horizontal, 82)

            // Leading back circle & trailing dual-action capsule
            HStack {
                AiCircleIconButton(
                    systemName: "chevron.left",
                    size: 38,
                    iconSize: 14,
                    foreground: AiRedesignPalette.textPrimary,
                    action: onBack
                )
                .accessibilityLabel("Volver")

                Spacer()

                HStack(spacing: 14) {
                    Button {
                        AppHaptics.selection()
                        onRightPrimary()
                    } label: {
                        Image(systemName: rightPrimaryIcon)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        AppHaptics.selection()
                        onRightSecondary()
                    } label: {
                        Image(systemName: rightSecondaryIcon)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(AiLiquidGlassCapsule(useLiveBlur: true))
            }
        }
    }
}

struct DetailPillarRing: View {
    let progress: Double
    let centerText: String
    let subtitle: String
    let accentColor: Color
    var subtitleColor: Color? = nil
    var targetRange: ClosedRange<Double>? = nil
    var hasData: Bool = true
    var showZeroBaselineArc: Bool = false
    var size: CGFloat = 148
    var lineWidth: CGFloat = 12.5

    var body: some View {
        let clamped = hasData ? min(max(progress, 0.0), 1.0) : 0.0
        let isDark = AiRedesignPalette.isDark

        ZStack {
            // Soft bioluminescent liquid ambient aura radiating from the active arc
            if clamped > 0.004 {
                Circle()
                    .trim(from: 0, to: CGFloat(max(clamped, 0.02)))
                    .stroke(
                        accentColor.opacity(isDark ? 0.42 : 0.20),
                        style: StrokeStyle(lineWidth: lineWidth + 5.5, lineCap: .round)
                    )
                    .blur(radius: isDark ? 9.5 : 5.0)
                    .rotationEffect(.degrees(-90))
                    .frame(width: size - lineWidth * 1.44, height: size - lineWidth * 1.44)
                    .allowsHitTesting(false)
            }

            Canvas { ctx, sz in
                let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let radius = min(sz.width, sz.height) * 0.5 - lineWidth * 0.72
                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

                // 1. Sculpted smoked-crystal glass ring channel + outer/inner rim catches
                ctx.stroke(
                    Path(ellipseIn: rect),
                    with: .color(DetailSemanticColors.ringTrack),
                    style: StrokeStyle(lineWidth: lineWidth)
                )
                let outerRimR = radius + lineWidth * 0.5
                let outerRimRect = CGRect(x: center.x - outerRimR, y: center.y - outerRimR, width: outerRimR * 2, height: outerRimR * 2)
                ctx.stroke(
                    Path(ellipseIn: outerRimRect),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.white.opacity(isDark ? 0.20 : 0.85),
                            Color.white.opacity(isDark ? 0.04 : 0.18),
                            Color.clear
                        ]),
                        startPoint: CGPoint(x: center.x, y: outerRimRect.minY),
                        endPoint: CGPoint(x: center.x, y: outerRimRect.maxY)
                    ),
                    style: StrokeStyle(lineWidth: 0.95)
                )
                let innerRimR = radius - lineWidth * 0.5
                let innerRimRect = CGRect(x: center.x - innerRimR, y: center.y - innerRimR, width: innerRimR * 2, height: innerRimR * 2)
                ctx.stroke(
                    Path(ellipseIn: innerRimRect),
                    with: .color(Color.white.opacity(isDark ? 0.06 : 0.35)),
                    style: StrokeStyle(lineWidth: 0.75)
                )

                // 2. Optional hatched optimal target-zone band (Strain ring)
                if let range = targetRange {
                    let lo = min(max(range.lowerBound, 0.0), 1.0)
                    let hi = min(max(range.upperBound, lo), 1.0)
                    if hi > lo + 0.01 {
                        let startDeg = -90.0 + lo * 360.0
                        let endDeg = -90.0 + hi * 360.0
                        var zoneArc = Path()
                        zoneArc.addArc(center: center, radius: radius, startAngle: .degrees(startDeg), endAngle: .degrees(endDeg), clockwise: false)
                        ctx.stroke(
                            zoneArc,
                            with: .color(accentColor.opacity(isDark ? 0.20 : 0.15)),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt)
                        )
                        let tickStepDeg = 6.5
                        var deg = startDeg + tickStepDeg * 0.7
                        while deg < endDeg - 2.0 {
                            let rad = deg * .pi / 180.0
                            let rIn = radius - lineWidth * 0.42
                            let rOut = radius + lineWidth * 0.42
                            var hatch = Path()
                            hatch.move(to: CGPoint(x: center.x + CGFloat(cos(rad)) * rIn, y: center.y + CGFloat(sin(rad)) * rIn))
                            hatch.addLine(to: CGPoint(x: center.x + CGFloat(cos(rad)) * rOut, y: center.y + CGFloat(sin(rad)) * rOut))
                            ctx.stroke(hatch, with: .color(accentColor.opacity(isDark ? 0.52 : 0.44)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                            deg += tickStepDeg
                        }
                        let boundColor = isDark ? Color.white.opacity(0.90) : Color(hex: 0x151B1E).opacity(0.88)
                        for bDeg in [startDeg, endDeg] {
                            let rad = bDeg * .pi / 180.0
                            let rIn = radius - lineWidth * 0.56
                            let rOut = radius + lineWidth * 0.56
                            var tick = Path()
                            tick.move(to: CGPoint(x: center.x + CGFloat(cos(rad)) * rIn, y: center.y + CGFloat(sin(rad)) * rIn))
                            tick.addLine(to: CGPoint(x: center.x + CGFloat(cos(rad)) * rOut, y: center.y + CGFloat(sin(rad)) * rOut))
                            ctx.stroke(tick, with: .color(boundColor), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                        }
                    }
                }

                // 3. Active luminous bioluminescent liquid arc
                if clamped > 0.004 {
                    let sweep = max(clamped, 0.02)
                    var prog = Path()
                    prog.addArc(
                        center: center,
                        radius: radius,
                        startAngle: .degrees(-90.0),
                        endAngle: .degrees(-90.0 + sweep * 360.0),
                        clockwise: false
                    )
                    ctx.stroke(
                        prog,
                        with: .linearGradient(
                            Gradient(colors: [accentColor.opacity(0.88), accentColor, accentColor.opacity(0.96)]),
                            startPoint: CGPoint(x: rect.minX, y: rect.minY),
                            endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                } else if showZeroBaselineArc {
                    let topPt = CGPoint(x: center.x, y: center.y - radius)
                    let dotR = lineWidth * 0.45
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: topPt.x - dotR, y: topPt.y - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(accentColor.opacity(0.82))
                    )
                }
            }

            VStack(spacing: 2) {
                Text(centerText)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(hasData ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundColor(subtitleColor ?? AiRedesignPalette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(width: size, height: size)
    }
}

struct DetailHeroStatCard: View {
    let title: String
    let value: String
    var suffix: String = ""
    let icon: String
    let iconColor: Color
    var onTap: (() -> Void)? = nil

    var body: some View {
        let inner = AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    Text(title)
                        .font(ImprovingFont.caption(12.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(iconColor)
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(value)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if !suffix.isEmpty {
                        Text(suffix)
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        if let tap = onTap {
            Button {
                AppHaptics.selection()
                tap()
            } label: {
                inner
            }
            .buttonStyle(.plain)
        } else {
            inner
        }
    }
}

// MARK: - Scoped Redesigned Inline AI Coaching Card (Used by Esfuerzo, Recuperación & Sueño)

struct DetailInlineAiCoachingCard: View {
    let section: CoachingSection
    var store: ImprovingStore
    var accentTint: Color = AiRedesignPalette.primaryAccent
    var accentSoftBg: Color = AiRedesignPalette.bluePillBg
    var iconName: String = "sparkles"

    @State private var clockTick: Int = 0
    @State private var lastShownCard: SectionCoachingCard? = nil

    var body: some View {
        if store.shouldShowEmbeddedAiMessages && !store.isCoachingMessageDismissed(for: section) {
            let freshCard = store.coachingCard(for: section)
            let card = freshCard ?? lastShownCard
            let loading = store.isLoadingCoaching(for: section)
            let taskKey = "\(store.coachingSlotKey(for: section))_\(clockTick)"

            AiSurfaceCard(cornerRadius: 22, ambientTint: accentTint) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: iconName)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(accentTint)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(accentSoftBg))
                            .overlay(
                                Circle()
                                    .strokeBorder(accentTint.opacity(AiRedesignPalette.isDark ? 0.36 : 0.22), lineWidth: 0.8)
                            )

                        if let c = card {
                            Text(c.headline)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(2)
                        } else {
                            Text("Analizando \(section.displayName.lowercased())…")
                                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }

                        Spacer(minLength: 4)

                        if loading {
                            ProgressView()
                                .scaleEffect(0.72)
                                .tint(accentTint)
                        } else {
                            Button {
                                AppHaptics.selection()
                                store.refreshCoachingIfNeeded(for: section, force: true)
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .frame(width: 26, height: 26)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Actualizar análisis")

                            Button {
                                AppHaptics.selection()
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    store.dismissCoachingMessage(for: section)
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .frame(width: 26, height: 26)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Ocultar análisis")
                        }
                    }

                    if let c = card {
                        Text(c.body)
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineSpacing(2.5)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            Image(systemName: c.isLiveAI ? "bolt.fill" : "clock")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(c.isLiveAI ? accentTint : AiRedesignPalette.textMuted)
                            Text("Act. \(c.generatedAtLabel) · Próx. \(c.nextUpdateLabel) (cada 4h)")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Spacer(minLength: 0)
                        }
                        .padding(.top, 2)
                    } else {
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.78).tint(accentTint)
                            Text("Preparando tu lectura personalizada para esta hora…")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
                .padding(16)
            }
            .onAppear {
                if let f = freshCard { lastShownCard = f }
            }
            .onChange(of: freshCard) { _, newVal in
                if let f = newVal { lastShownCard = f }
            }
            .task(id: taskKey) {
                store.refreshCoachingIfNeeded(for: section, force: false)
            }
        }
    }
}

// MARK: - 2-Column Redesigned Trend Grid Card (Matches Light & Dark Mockups 1:1)

struct DetailTrendGridCard: View {
    let trend: EffortTrendItem
    let onTap: () -> Void

    var body: some View {
        let lineColor = DetailSemanticColors.harmonizedTrendLineColor(hex: trend.lineColorHex)
        let statusColor = DetailSemanticColors.trendStatusColor(trend.statusTone, lineHex: trend.lineColorHex)
        let statusIcon: String = switch trend.statusTone {
        case .normal: "checkmark.circle"
        case .optimalHigh, .warningHigh, .above: "arrow.up.circle"
        case .optimalLow, .warningLow, .below: "arrow.down.circle"
        case .noData: "info.circle"
        }
        let realCount = trend.points.compactMap { $0 }.count

        Button {
            AppHaptics.selection()
            onTap()
        } label: {
            AiSurfaceCard(cornerRadius: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    // Header: metric title + subtle right arrow
                    HStack(spacing: 4) {
                        Text(trend.title)
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }

                    // Value + unit (or honest Sin datos)
                    HStack(alignment: .firstTextBaseline, spacing: 3.5) {
                        Text(trend.hasData ? trend.valueText : "Sin datos")
                            .font(.system(size: trend.hasData ? 23 : 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(trend.hasData ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        if trend.hasData && !trend.unitText.isEmpty {
                            Text(trend.unitText)
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineLimit(1)
                        }
                    }

                    // Crisp sparkline with hollow endpoint circle (or clean flat divider when no data)
                    if trend.hasData && realCount >= 2 {
                        DetailTrendMiniSparkline(
                            optionalPoints: trend.points,
                            lineColor: lineColor
                        )
                        .frame(height: 30)
                    } else {
                        Rectangle()
                            .fill(AiRedesignPalette.divider)
                            .frame(height: 1)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                    }

                    // Bottom status label
                    HStack(spacing: 5) {
                        Image(systemName: statusIcon)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(statusColor)
                        Text(trend.hasData ? trend.statusText : "Sin tendencias")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.medium)
                            .foregroundColor(statusColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct DetailTrendMiniSparkline: View {
    let optionalPoints: [Double?]
    let lineColor: Color

    var body: some View {
        let nonNil = optionalPoints.enumerated().compactMap { idx, val -> (Int, Double)? in
            guard let v = val, v.isFinite else { return nil }
            return (idx, v)
        }
        let values = nonNil.map(\.1)
        let minVal = values.min() ?? 0
        let maxVal = values.max() ?? 1
        let span = max(maxVal - minVal, 1e-4)
        let totalSlots = max(optionalPoints.count - 1, 1)

        Canvas { ctx, size in
            guard nonNil.count >= 2 else { return }
            let padX: CGFloat = 4
            let padY: CGFloat = 5
            let usableW = max(size.width - padX * 2, 1)
            let usableH = max(size.height - padY * 2, 1)

            var coords: [CGPoint] = []
            for (slot, v) in nonNil {
                let x = padX + usableW * CGFloat(slot) / CGFloat(totalSlots)
                let norm = (v - minVal) / span
                let y = padY + usableH * CGFloat(1.0 - norm)
                coords.append(CGPoint(x: x, y: y))
            }

            var path = Path()
            for (i, pt) in coords.enumerated() {
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            ctx.stroke(
                path,
                with: .color(lineColor),
                style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
            )

            if let last = coords.last {
                let r: CGFloat = 3.5
                let dotRect = CGRect(x: last.x - r, y: last.y - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(AiRedesignPalette.card))
                ctx.stroke(Path(ellipseIn: dotRect), with: .color(lineColor), lineWidth: 2.0)
            }
        }
    }
}

// MARK: - 1. Redesigned Esfuerzo Detail Screen (Light & OLED Dark)

struct EsfuerzoScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onBack: () -> Void
    let onOpenTrend: (EffortTrendItem) -> Void
    var onOpenWorkout: ((EffortEventItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var showInfoSheet: Bool = false

    private func strainIntensityWord(_ s21: Double, hasData: Bool) -> String {
        guard hasData else { return "" }
        if s21 < 4.0 { return "suave" }
        if s21 < 10.0 { return "ligero" }
        if s21 < 14.0 { return "moderado" }
        if s21 < 18.0 { return "intenso" }
        return "máximo"
    }

    var body: some View {
        let _ = colorScheme
        let avail = store.dataAvailability
        let totalActiveMin = store.workoutsToday.reduce(0) { $0 + $1.durationMin }
        let activeTimeText: String = {
            if totalActiveMin >= 60 {
                return "\(totalActiveMin / 60) h \(String(format: "%02d", totalActiveMin % 60)) m"
            }
            if totalActiveMin > 0 {
                return "\(totalActiveMin) min"
            }
            return "0 min"
        }()
        let activeTimeSuffix: String = {
            let count = store.workoutsToday.count
            if count == 0 { return "sin entreno" }
            return count == 1 ? "1 entreno" : "\(count) entrenos"
        }()
        let strainRingColor = DetailSemanticColors.strainColor(
            progress: store.displayEffortProgress,
            targetRange: store.optimalEffortRange,
            hasData: avail.hasStrainData
        )
        let isOverreaching = avail.hasStrainData && store.displayEffortProgress > store.optimalEffortRange.upperBound + 0.05

        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 14) {
                DetailPillarTopBar(
                    dateLabel: store.dateLabel,
                    canGoNextDay: store.dayOffset > 0,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    rightPrimaryIcon: "square.and.arrow.up",
                    onRightPrimary: { showShareSheet = true },
                    rightSecondaryIcon: "info.circle",
                    onRightSecondary: { showInfoSheet = true }
                )
                .padding(.top, 6)

                // Title + Target Range Row
                HStack(alignment: .firstTextBaseline) {
                    Text("Esfuerzo")
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Text("Objetivo: \(store.displayEffortTargetRangeText)")
                        .font(ImprovingFont.caption(12.5))
                        .fontWeight(.medium)
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }

                // Hero Split: Strain Ring Left + Stacked Strain & Active Time Cards Right
                HStack(spacing: 14) {
                    DetailPillarRing(
                        progress: store.displayEffortProgress,
                        centerText: store.displayEffortCenterText,
                        subtitle: store.strainStatusText,
                        accentColor: strainRingColor,
                        subtitleColor: isOverreaching ? DetailSemanticColors.hrCoral : AiRedesignPalette.textSecondary,
                        targetRange: store.optimalEffortRange,
                        hasData: avail.hasStrainData,
                        showZeroBaselineArc: true,
                        size: 148,
                        lineWidth: 12.5
                    )
                    .padding(.leading, 4)

                    VStack(spacing: 10) {
                        DetailHeroStatCard(
                            title: "Strain (0–21)",
                            value: String(format: "%.1f", locale: AppFormatters.esLocale, avail.hasStrainData ? store.strain21 : 0.0),
                            suffix: strainIntensityWord(store.strain21, hasData: avail.hasStrainData),
                            icon: "flame",
                            iconColor: strainRingColor
                        )
                        DetailHeroStatCard(
                            title: "Tiempo activo",
                            value: activeTimeText,
                            suffix: activeTimeSuffix,
                            icon: "clock",
                            iconColor: AiRedesignPalette.primaryAccent
                        )
                    }
                }

                // Target Calibration Pill Banner
                AiSurfaceCard(cornerRadius: 16) {
                    HStack(spacing: 10) {
                        Image(systemName: "scope")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(DetailSemanticColors.strainWarm)
                        Text(store.effortTargetCalibrationCaption)
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineSpacing(1.5)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }

                // Redesigned AI Coaching Card
                DetailInlineAiCoachingCard(
                    section: .esfuerzo,
                    store: store,
                    accentTint: AiRedesignPalette.primaryAccent,
                    accentSoftBg: AiRedesignPalette.bluePillBg
                )

                // Weather Physiology Context (when viewing Today)
                if store.dayOffset == 0 {
                    WeatherPhysiologyCard(store: store, compactForRecovery: false)
                }

                // Strain Breakdown Card (Entrenos / Zonas FC / Pasivo)
                if avail.hasStrainData, let bd = store.dailyStrainBreakdownToday {
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Desglose del esfuerzo (\(store.strainPercent)%)")
                                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                if let steps = store.stepsCount, steps > 0 {
                                    Text("\(steps) pasos")
                                        .font(ImprovingFont.caption(12))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }
                            }
                            HStack(spacing: 9) {
                                effortBreakdownTile(
                                    title: "Entrenos",
                                    value: "+\(bd.workoutsPctPoints)%",
                                    detail: store.workoutsToday.isEmpty ? "Ninguno" : "\(store.workoutsToday.count) ses.",
                                    accent: DetailSemanticColors.strainWarm
                                )
                                effortBreakdownTile(
                                    title: "Zonas FC",
                                    value: "+\(bd.zonesPctPoints)%",
                                    detail: "\(bd.activeZoneMinutes)m Z1–5",
                                    accent: AiRedesignPalette.primaryAccent
                                )
                                effortBreakdownTile(
                                    title: "Pasivo",
                                    value: "+\(bd.passivePctPoints)%",
                                    detail: "\(bd.nonWorkoutKcal) kcal",
                                    accent: DetailSemanticColors.recoveryGreen
                                )
                            }
                        }
                        .padding(16)
                    }
                }

                // Cronología del esfuerzo Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Cronología del esfuerzo")
                                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Spacer()
                            Text("\(store.workoutsToday.count) evento(s)")
                                .font(ImprovingFont.caption(12))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }

                        if store.workoutsToday.isEmpty {
                            let emptyText = (avail.hasStrainData && store.strainPercent > 0)
                                ? "Sin entrenamientos registrados hoy · El \(store.strainPercent)% actual proviene de tu actividad cotidiana y zonas de FC."
                                : "Sin esfuerzo registrado todavía · Tu rango óptimo hoy es \(store.effortTargetRangeText)."
                            Text(emptyText)
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineSpacing(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            VStack(spacing: 9) {
                                ForEach(store.workoutsToday) { w in
                                    Button {
                                        AppHaptics.selection()
                                        onOpenWorkout?(w)
                                    } label: {
                                        let st = WorkoutSportStyle.resolve(title: w.title, category: w.categoryLabel)
                                        HStack(spacing: 12) {
                                            Image(systemName: st.icon)
                                                .font(.system(size: 15.5, weight: .semibold))
                                                .foregroundColor(st.fg)
                                                .frame(width: 38, height: 38)
                                                .background(Circle().fill(st.bg))

                                            VStack(alignment: .leading, spacing: 2.5) {
                                                Text(w.title)
                                                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                                    .lineLimit(1)
                                                let parts = [
                                                    w.timeRange,
                                                    "\(w.strainPct)%",
                                                    w.kcal > 0 ? "\(w.kcal) kcal" : nil,
                                                    w.avgHrBpm > 0 ? "\(w.avgHrBpm) ppm" : nil
                                                ].compactMap { $0 }.joined(separator: " · ")
                                                Text(parts)
                                                    .font(ImprovingFont.caption(11.5))
                                                    .monospacedDigit()
                                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer(minLength: 4)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(AiRedesignPalette.textMuted)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 11)
                                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(16)
                }

                // 2-Column Tendencias Grid
                Text("Tendencias")
                    .font(.system(size: 17.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(.top, 4)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                    ForEach(store.effortTrends) { item in
                        DetailTrendGridCard(trend: item) {
                            onOpenTrend(item)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .strain, onClose: { showShareSheet = false })
        }
        .sheet(isPresented: $showInfoSheet) {
            MetricMethodologyInfoSheet(kind: .strain, onClose: { showInfoSheet = false })
        }
    }

    private func effortBreakdownTile(title: String, value: String, detail: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(ImprovingFont.caption(11))
                .foregroundColor(AiRedesignPalette.textSecondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(accent)
            Text(detail)
                .font(ImprovingFont.caption(11))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
    }
}

// MARK: - 2. Redesigned Recuperación Detail Screen (Light & OLED Dark + Dynamic 3-Zone Colors)

struct RecuperacionScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onBack: () -> Void
    let onSelectHealthMetric: (HealthMetricKind) -> Void
    let onOpenSleepSession: () -> Void
    var onOpenTrend: ((EffortTrendItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var showInfoSheet: Bool = false

    var body: some View {
        let _ = colorScheme
        let avail = store.dataAvailability
        let sess = store.currentDaySummary?.sleepSession
        let maturity = store.baselineMaturityStatus
        let lutealOn = store.currentCyclePhaseSnapshot?.isLutealCalibrationActive == true
        let recColor = DetailSemanticColors.recoveryColor(pct: store.recoveryPercent, hasData: avail.hasRecoveryData)

        let protocolSummaryLine: String = {
            var parts = ["Protocolo \(store.hrvCalculationMethod.displayName)", store.hrvCalculationMethod.rhrMethodLabel]
            if let lock = store.morningLockDisplayStatus {
                parts.append(lock.summary)
            }
            if lutealOn {
                parts.append("Calibración lútea")
            }
            return parts.joined(separator: " · ")
        }()

        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 14) {
                DetailPillarTopBar(
                    dateLabel: store.dateLabel,
                    canGoNextDay: store.dayOffset > 0,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    rightPrimaryIcon: "square.and.arrow.up",
                    onRightPrimary: { showShareSheet = true },
                    rightSecondaryIcon: "info.circle",
                    onRightSecondary: { showInfoSheet = true }
                )
                .padding(.top, 6)

                // Title + Baseline Maturity Row
                HStack(alignment: .firstTextBaseline) {
                    Text("Recuperación")
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Text(maturity.label)
                        .font(ImprovingFont.caption(12.5))
                        .fontWeight(.semibold)
                        .foregroundColor(maturity.isMature ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.strainWarm)
                }

                // Hero Split: Dynamic Recovery Ring Left + Tappable VFC / FCR Cards Right
                HStack(spacing: 14) {
                    DetailPillarRing(
                        progress: avail.hasRecoveryData ? Double(store.recoveryPercent) / 100.0 : 0.0,
                        centerText: avail.hasRecoveryData ? "\(store.recoveryPercent)%" : "--",
                        subtitle: avail.hasRecoveryData ? store.recoveryStatusText : (avail.hasSleepData ? "Sin datos" : "Sin sueño"),
                        accentColor: recColor,
                        subtitleColor: avail.hasRecoveryData ? recColor : AiRedesignPalette.textSecondary,
                        hasData: avail.hasRecoveryData,
                        size: 148,
                        lineWidth: 12.5
                    )
                    .padding(.leading, 4)

                    VStack(spacing: 10) {
                        DetailHeroStatCard(
                            title: "VFC en reposo",
                            value: avail.hasHrvData ? String(format: "%.1f", locale: AppFormatters.esLocale, store.hrvMs) : "--",
                            suffix: avail.hasHrvData ? "ms" : "",
                            icon: "waveform.path.ecg.rectangle",
                            iconColor: DetailSemanticColors.recoveryGreen,
                            onTap: { onSelectHealthMetric(.hrv) }
                        )
                        DetailHeroStatCard(
                            title: "FC en reposo",
                            value: avail.hasRestingHrData ? String(format: "%.1f", locale: AppFormatters.esLocale, store.restingHrBpm) : "--",
                            suffix: avail.hasRestingHrData ? "ppm" : "",
                            icon: "heart",
                            iconColor: DetailSemanticColors.hrCoral,
                            onTap: { onSelectHealthMetric(.restingHeartRate) }
                        )
                    }
                }

                if store.proactiveImmunityRadarSnapshot.hasActiveWarning {
                    ProactiveImmunityRadarCard(store: store)
                }

                // Protocol & Lock Banner Pill
                AiSurfaceCard(cornerRadius: 16) {
                    HStack(spacing: 10) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                        Text(protocolSummaryLine)
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineSpacing(1.5)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }

                // Redesigned AI Coaching Card
                DetailInlineAiCoachingCard(
                    section: .recuperacion,
                    store: store,
                    accentTint: DetailSemanticColors.recoveryGreen,
                    accentSoftBg: AiRedesignPalette.emeraldPillBg
                )

                if store.dayOffset == 0 && store.weatherSnapshot != nil {
                    WeatherPhysiologyCard(store: store, compactForRecovery: true)
                }

                // Cronología de la recuperación Card (when sleep exists)
                if avail.hasSleepData {
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Cronología de la recuperación")
                                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                Text("1 evento")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }

                            Button {
                                AppHaptics.selection()
                                onOpenSleepSession()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "moon")
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundColor(AiRedesignPalette.primaryAccent)
                                        .frame(width: 38, height: 38)
                                        .background(Circle().fill(AiRedesignPalette.bluePillBg))

                                    VStack(alignment: .leading, spacing: 2.5) {
                                        Text("Sueño principal")
                                            .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        let timePart = sess?.endTimeLabel ?? sess?.startTimeLabel
                                        let meta = [timePart, "\(store.displaySleepPercent)%", store.sleepDurationText]
                                            .compactMap { $0 }
                                            .joined(separator: " · ")
                                        Text(meta)
                                            .font(ImprovingFont.caption(12))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                }
                                .padding(.horizontal, 13)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(16)
                    }
                }

                // 2-Column Tendencias Grid
                Text("Tendencias")
                    .font(.system(size: 17.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(.top, 4)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                    ForEach(store.recoveryTrends) { item in
                        DetailTrendGridCard(trend: item) {
                            switch item.id {
                            case "r_hrv": onSelectHealthMetric(.hrv)
                            case "r_rhr": onSelectHealthMetric(.restingHeartRate)
                            case "r_resp": onSelectHealthMetric(.respiratoryRate)
                            case "r_spo2": onSelectHealthMetric(.oxygenSaturation)
                            case "r_temp": onSelectHealthMetric(.wristTemperature)
                            default: onOpenTrend?(item)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .recovery, onClose: { showShareSheet = false })
        }
        .sheet(isPresented: $showInfoSheet) {
            MetricMethodologyInfoSheet(kind: .recovery, onClose: { showInfoSheet = false })
        }
    }
}
