import SwiftUI
import UIKit

// MARK: - Metric Calendar Tabs (Exact 6-Metric Order)

enum MetricCalendarTab: String, CaseIterable, Identifiable, Equatable {
    case strain = "Esfuerzo"
    case recovery = "Recuperación"
    case sleep = "Sueño"
    case stress = "Estrés"
    case energy = "Energía"
    case nutrition = "Nutrición"

    var id: String { rawValue }

    var legendHeadline: String {
        switch self {
        case .strain: return "Esfuerzo diario y rango objetivo"
        case .recovery: return "Recuperación autonómica diaria"
        case .sleep: return "Calidad y puntuación de sueño"
        case .stress: return "Estrés fisiológico diario (0–100)"
        case .energy: return "Batería de energía (pico vs. cierre)"
        case .nutrition: return "Puntuación de calidad nutricional"
        }
    }

    var legendBullets: [(color: Color, title: String, detail: String)] {
        switch self {
        case .strain:
            return [
                (Color(hex: 0x9E6E3F), "Banda ámbar y marcas blancas", "Rango de esfuerzo óptimo calculado para tu recuperación de ese día."),
                (Color(hex: 0xF5B942), "Amarillo / Naranja", "Esfuerzo acumulado dentro o por debajo de tu rango objetivo."),
                (Color(hex: 0xF2542D), "Rojo intenso", "Sobreesfuerzo por encima del límite superior recomendado.")
            ]
        case .recovery:
            return [
                (Color(hex: 0x27C955), "Verde (67–100%)", "Recuperación alta: listo para rendir o empujar carga."),
                (Color(hex: 0xF6CC23), "Amarillo (34–66%)", "Recuperación moderada: entrena controlado."),
                (Color(hex: 0xF2542D), "Rojo (0–33%)", "Recuperación baja: prioriza descanso y sueño.")
            ]
        case .sleep:
            return [
                (Color(hex: 0xA688FA), "Lavanda (75–100%)", "Sueño sólido con buena duración, eficiencia y fases."),
                (Color(hex: 0x8BA8F8), "Azul suave (<75%)", "Sueño por debajo de tu necesidad diaria o fragmentado."),
                (Color(hex: 0x4B505E), "Aro apagado", "Sin sesión principal de sueño registrada ese día.")
            ]
        case .stress:
            return [
                (Color(hex: 0x63D8CA), "Turquesa (0–38)", "Día calmado con predominio parasimpático."),
                (Color(hex: 0xF7C948), "Amarillo (39–60)", "Carga de estrés moderada durante la jornada."),
                (Color(hex: 0xEE5A47), "Naranja / Rojo (>60)", "Activación simpática elevada o estrés sostenido.")
            ]
        case .energy:
            return [
                (Color(hex: 0x5BD840), "Verde (60–100%)", "Batería alta al cierre o en el momento actual."),
                (Color(hex: 0xF5A623), "Ámbar (30–59%)", "Reserva media tras la actividad diaria."),
                (Color(hex: 0xE56847), "Coral (<30%) · Línea discontinua", "La línea discontinua marca tu pico máximo del día y el relleno tu nivel final.")
            ]
        case .nutrition:
            return [
                (BevelColors.greenPrimary, "Verde (80–100)", "Día con alta densidad nutricional y buen equilibrio."),
                (Color(hex: 0x60A5FA), "Azul (60–79)", "Alimentación buena con margen de ajuste."),
                (BevelColors.amberStart, "Ámbar (<60)", "Días con menor calidad nutricional; aro vacío si no registraste comidas.")
            ]
        }
    }
}

// MARK: - Root Presentation Descriptor

struct MetricCalendarPresentation: Identifiable {
    let id: UUID
    let anchorRect: CGRect
    let preferredTab: MetricCalendarTab?
    let onDateSelected: ((Date) -> Void)?

    init(
        id: UUID = UUID(),
        anchorRect: CGRect,
        preferredTab: MetricCalendarTab? = nil,
        onDateSelected: ((Date) -> Void)? = nil
    ) {
        self.id = id
        self.anchorRect = anchorRect
        self.preferredTab = preferredTab
        self.onDateSelected = onDateSelected
    }
}

// MARK: - Zero-Overhead Live Window Frame Capture Button

final class CalendarAnchorBox {
    weak var view: UIView?

    @MainActor
    func currentWindowRect() -> CGRect {
        guard let v = view, let window = v.window else { return .zero }
        return v.convert(v.bounds, to: window)
    }
}

private struct CalendarAnchorCaptureView: UIViewRepresentable {
    let box: CalendarAnchorBox

    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        box.view = v
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        box.view = uiView
    }
}

/// Drop-in calendar trigger button that captures its exact live window frame at tap time
/// (zero scroll-time SwiftUI state mutations) and unfolds the floating Metric Calendar right from itself.
struct CalendarAnchorButton<Label: View>: View {
    var store: ImprovingStore
    var preferredTab: MetricCalendarTab? = nil
    var onDateSelected: ((Date) -> Void)? = nil
    @ViewBuilder let label: () -> Label

    @State private var anchorBox = CalendarAnchorBox()

    var body: some View {
        Button {
            AppHaptics.selection()
            let rect = anchorBox.currentWindowRect()
            store.openMetricCalendar(
                from: rect,
                preferredTab: preferredTab,
                onDateSelected: onDateSelected
            )
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .background(CalendarAnchorCaptureView(box: anchorBox))
    }
}

// MARK: - Pure Month Grid & Real Per-Day Biometric Snapshot Builder

struct MetricCalendarDaySnapshot: Equatable {
    let date: Date
    let dateIso: String
    let dayNumber: Int
    let isToday: Bool
    let isSelected: Bool
    let isFuture: Bool
    let strainPct: Int?
    let strainTargetRange: ClosedRange<Double>
    let recoveryPct: Int?
    let sleepPct: Int?
    let stressScore: Int?
    let energyCurrentPct: Int?
    let energyPeakPct: Int?
    let nutritionScore: Int?
}

enum MetricCalendarGridCell: Identifiable, Equatable {
    case placeholder(id: String)
    case day(MetricCalendarDaySnapshot)

    var id: String {
        switch self {
        case .placeholder(let key): return key
        case .day(let snap): return snap.dateIso
        }
    }
}

enum MetricCalendarGridBuilder {
    static func mondayFirstCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday
        cal.timeZone = TimeZone.current
        cal.locale = Locale(identifier: "es_ES")
        return cal
    }

    static func monthStart(for date: Date, calendar: Calendar = mondayFirstCalendar()) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps) ?? calendar.startOfDay(for: date)
    }

    @MainActor
    static func buildMonthCells(
        monthStart: Date,
        selectedDateIso: String,
        store: ImprovingStore,
        now: Date = Date()
    ) -> [MetricCalendarGridCell] {
        let cal = mondayFirstCalendar()
        let firstOfMonth = Self.monthStart(for: monthStart, calendar: cal)
        let todayStart = cal.startOfDay(for: now)
        let todayIso = AppFormatters.isoDayString(from: todayStart, calendar: cal)

        guard let dayRange = cal.range(of: .day, in: .month, for: firstOfMonth) else { return [] }
        let totalDays = dayRange.count

        // Monday-first leading offset: Mon=0, Tue=1, ..., Sun=6
        let weekday = cal.component(.weekday, from: firstOfMonth) // 1=Sun, 2=Mon...7=Sat
        let leadingEmpty = (weekday + 5) % 7

        let monthKey = AppFormatters.isoDayString(from: firstOfMonth, calendar: cal)
        var cells: [MetricCalendarGridCell] = []
        cells.reserveCapacity(42)

        for idx in 0..<leadingEmpty {
            cells.append(.placeholder(id: "\(monthKey)_lead_\(idx)"))
        }

        for dayNum in 1...totalDays {
            guard let date = cal.date(byAdding: .day, value: dayNum - 1, to: firstOfMonth) else { continue }
            let iso = AppFormatters.isoDayString(from: date, calendar: cal)
            let isFuture = date > todayStart
            let isToday = iso == todayIso
            let isSelected = iso == selectedDateIso

            if isFuture {
                cells.append(.day(MetricCalendarDaySnapshot(
                    date: date,
                    dateIso: iso,
                    dayNumber: dayNum,
                    isToday: false,
                    isSelected: false,
                    isFuture: true,
                    strainPct: nil,
                    strainTargetRange: 0.35...0.62,
                    recoveryPct: nil,
                    sleepPct: nil,
                    stressScore: nil,
                    energyCurrentPct: nil,
                    energyPeakPct: nil,
                    nutritionScore: nil
                )))
                continue
            }

            let summary = store.activeHistory[iso]
            let recPct = store.validRecoveryPct(for: summary)
            let slpPct = store.validSleepPct(for: summary)
            let stPct = summary?.strainPct
            let targetRng: ClosedRange<Double> = {
                if stPct != nil || recPct != nil {
                    return store.personalizedEffortTarget(for: iso, includeCardioLoad: false).range
                }
                return 0.35...0.62
            }()

            let stressVal: Int? = {
                guard let d = summary else { return nil }
                if !d.stressSamples5m.isEmpty {
                    if isToday, let last = d.stressSamples5m.last {
                        return min(max(Int(last.value.rounded()), 1), 100)
                    }
                    return WhoopPhysiologyEngine.computeAwakeDailyStressScore(
                        stressSamples5m: d.stressSamples5m,
                        sleepStartEpoch: d.sleepSession?.startEpochSec,
                        sleepEndEpoch: d.sleepSession?.endEpochSec
                    )
                }
                if let s = d.stressScore {
                    return min(max(s, 0), 100)
                }
                if !d.stressSeries24h.isEmpty {
                    let avg = d.stressSeries24h.reduce(0, +) / Double(d.stressSeries24h.count)
                    return min(max(Int(avg.rounded()), 1), 100)
                }
                return nil
            }()

            let energyPair: (current: Int?, peak: Int?) = {
                guard let d = summary else { return (nil, nil) }
                let rawVals: [Double] = !d.energySamples5m.isEmpty
                    ? d.energySamples5m.map(\.value)
                    : d.energySeries24h
                let cur: Int? = d.energyBankPercent ?? rawVals.last.map { Int($0.rounded()) }
                guard let curVal = cur else { return (nil, nil) }
                let clampedCur = min(max(curVal, 0), 100)
                let sampleMax = rawVals.max().map { min(max(Int($0.rounded()), 0), 100) }
                let peakCandidate = max(sampleMax ?? clampedCur, clampedCur)
                let finalPeak = (sampleMax == nil && recPct != nil) ? max(peakCandidate, recPct!) : peakCandidate
                return (clampedCur, min(max(finalPeak, clampedCur), 100))
            }()

            let nutScore = store.nutritionScore(for: iso)

            cells.append(.day(MetricCalendarDaySnapshot(
                date: date,
                dateIso: iso,
                dayNumber: dayNum,
                isToday: isToday,
                isSelected: isSelected,
                isFuture: false,
                strainPct: stPct,
                strainTargetRange: targetRng,
                recoveryPct: recPct,
                sleepPct: slpPct,
                stressScore: stressVal,
                energyCurrentPct: energyPair.current,
                energyPeakPct: energyPair.peak,
                nutritionScore: nutScore
            )))
        }

        let remainder = cells.count % 7
        if remainder != 0 {
            let trailing = 7 - remainder
            for idx in 0..<trailing {
                cells.append(.placeholder(id: "\(monthKey)_trail_\(idx)"))
            }
        }

        return cells
    }
}

// MARK: - 6-Style High-FPS Canvas Day Glyphs (Matched to Reference Screenshots)

struct MetricCalendarDayGlyph: View {
    let tab: MetricCalendarTab
    let day: MetricCalendarDaySnapshot
    var size: CGFloat = 30

    var body: some View {
        let isDark = BevelColors.isDarkMode
        Canvas { ctx, sz in
            let rect = CGRect(origin: .zero, size: sz)
            let center = CGPoint(x: sz.width / 2, y: sz.height / 2)
            let strokeW: CGFloat = 4.2
            let radius = min(sz.width, sz.height) / 2 - strokeW / 2 - 0.5
            let emptyRingColor = isDark ? Color(hex: 0x353944) : Color(hex: 0xDDE2EA)
            let emptyTickColor = isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.13)

            switch tab {
            case .recovery:
                drawRecoveryRing(
                    ctx: &ctx, center: center, radius: radius, strokeW: strokeW,
                    pct: day.recoveryPct, emptyRing: emptyRingColor, isDark: isDark
                )

            case .strain:
                drawStrainRing(
                    ctx: &ctx, center: center, radius: radius, strokeW: strokeW,
                    pct: day.strainPct, target: day.strainTargetRange,
                    emptyRing: emptyRingColor, isDark: isDark
                )

            case .sleep:
                drawSleepRing(
                    ctx: &ctx, center: center, radius: radius, strokeW: strokeW,
                    pct: day.sleepPct, emptyRing: emptyRingColor, isDark: isDark
                )

            case .stress:
                drawSegmentedSpokes(
                    ctx: &ctx, center: center, outerR: min(sz.width, sz.height) / 2 - 0.8,
                    pct: day.stressScore, emptyTick: emptyTickColor,
                    colorForScore: Self.stressColor(for:)
                )

            case .energy:
                drawEnergySphere(
                    ctx: &ctx, rect: rect, center: center, radius: radius, strokeW: strokeW,
                    currentPct: day.energyCurrentPct, peakPct: day.energyPeakPct,
                    emptyRing: emptyRingColor, isDark: isDark
                )

            case .nutrition:
                drawSegmentedSpokes(
                    ctx: &ctx, center: center, outerR: min(sz.width, sz.height) / 2 - 0.8,
                    pct: day.nutritionScore, emptyTick: emptyTickColor,
                    colorForScore: Self.nutritionColor(for:)
                )
            }
        }
        .frame(width: size, height: size)
    }

    private func drawRecoveryRing(
        ctx: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        strokeW: CGFloat,
        pct: Int?,
        emptyRing: Color,
        isDark: Bool
    ) {
        let ringRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        guard let pct else {
            ctx.stroke(Path(ellipseIn: ringRect), with: .color(emptyRing), lineWidth: strokeW)
            return
        }
        let clamped = min(max(Double(pct) / 100.0, 0.03), 1.0)
        let (fg, track): (Color, Color) = {
            if pct >= 67 {
                return (Color(hex: 0x22C55E), isDark ? Color(hex: 0x203A2A) : Color(hex: 0xDCFCE7))
            } else if pct >= 34 {
                return (Color(hex: 0xFACC15), isDark ? Color(hex: 0x423B22) : Color(hex: 0xFEF3C7))
            } else {
                return (Color(hex: 0xF95A2C), isDark ? Color(hex: 0x452822) : Color(hex: 0xFEE2E2))
            }
        }()
        ctx.stroke(Path(ellipseIn: ringRect), with: .color(track), lineWidth: strokeW)
        var arc = Path()
        arc.addArc(center: center, radius: radius, startAngle: .degrees(-90), endAngle: .degrees(-90 + clamped * 360.0), clockwise: false)
        ctx.stroke(arc, with: .color(fg), style: StrokeStyle(lineWidth: strokeW, lineCap: clamped >= 0.99 ? .butt : .round))
    }

    private func drawStrainRing(
        ctx: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        strokeW: CGFloat,
        pct: Int?,
        target: ClosedRange<Double>,
        emptyRing: Color,
        isDark: Bool
    ) {
        let ringRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        guard let pct else {
            ctx.stroke(Path(ellipseIn: ringRect), with: .color(emptyRing), lineWidth: strokeW)
            return
        }
        let baseTrack = isDark ? Color(hex: 0x46422C) : Color(hex: 0xE7E2D4)
        ctx.stroke(Path(ellipseIn: ringRect), with: .color(baseTrack), lineWidth: strokeW)

        // Optimal target zone segment on track (amber-bronze band)
        let lowDeg = -90.0 + min(max(target.lowerBound, 0.05), 0.90) * 360.0
        let highDeg = -90.0 + min(max(target.upperBound, target.lowerBound + 0.08), 0.96) * 360.0
        var targetBand = Path()
        targetBand.addArc(center: center, radius: radius, startAngle: .degrees(lowDeg), endAngle: .degrees(highDeg), clockwise: false)
        ctx.stroke(
            targetBand,
            with: .color(isDark ? Color(hex: 0x9C6B3F) : Color(hex: 0xD9A773)),
            style: StrokeStyle(lineWidth: strokeW, lineCap: .butt)
        )

        // Achieved strain arc
        let frac = min(max(Double(pct) / 100.0, 0.0), 1.0)
        if frac > 0.005 {
            let drawFrac = max(frac, 0.04)
            let isOver = frac > target.upperBound + 0.02
            let arcColor: Color = isOver
                ? Color(hex: 0xF95A2C)
                : (frac >= target.lowerBound ? Color(hex: 0xF59E0B) : Color(hex: 0xFACC15))
            var arc = Path()
            arc.addArc(center: center, radius: radius, startAngle: .degrees(-90), endAngle: .degrees(-90 + drawFrac * 360.0), clockwise: false)
            ctx.stroke(arc, with: .color(arcColor), style: StrokeStyle(lineWidth: strokeW, lineCap: .butt))
        }

        // Crisp white target zone delimiter ticks (signature Screenshot 2 detail!)
        for deg in [lowDeg, highDeg] {
            let rad = deg * .pi / 180.0
            let cosR = CGFloat(cos(rad))
            let sinR = CGFloat(sin(rad))
            let rIn = radius - strokeW * 0.56
            let rOut = radius + strokeW * 0.56
            var tick = Path()
            tick.move(to: CGPoint(x: center.x + rIn * cosR, y: center.y + rIn * sinR))
            tick.addLine(to: CGPoint(x: center.x + rOut * cosR, y: center.y + rOut * sinR))
            ctx.stroke(
                tick,
                with: .color(isDark ? Color.white.opacity(0.90) : Color(hex: 0x1E293B).opacity(0.82)),
                style: StrokeStyle(lineWidth: 1.35, lineCap: .round)
            )
        }
    }

    private func drawSleepRing(
        ctx: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        strokeW: CGFloat,
        pct: Int?,
        emptyRing: Color,
        isDark: Bool
    ) {
        let ringRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        guard let pct else {
            ctx.stroke(Path(ellipseIn: ringRect), with: .color(emptyRing), lineWidth: strokeW)
            return
        }
        let clamped = min(max(Double(pct) / 100.0, 0.03), 1.0)
        let track = isDark ? Color(hex: 0x35394A) : Color(hex: 0xE2E8F8)
        let fg: Color = pct >= 75 ? Color(hex: 0xA688FA) : Color(hex: 0x8BA8F8)
        ctx.stroke(Path(ellipseIn: ringRect), with: .color(track), lineWidth: strokeW)
        var arc = Path()
        arc.addArc(center: center, radius: radius, startAngle: .degrees(-90), endAngle: .degrees(-90 + clamped * 360.0), clockwise: false)
        ctx.stroke(arc, with: .color(fg), style: StrokeStyle(lineWidth: strokeW, lineCap: clamped >= 0.99 ? .butt : .round))
    }

    private func drawSegmentedSpokes(
        ctx: inout GraphicsContext,
        center: CGPoint,
        outerR: CGFloat,
        pct: Int?,
        emptyTick: Color,
        colorForScore: (Int) -> Color
    ) {
        let totalSpokes = 18
        let innerR = outerR * 0.56
        let litCount: Int = {
            guard let pct else { return 0 }
            if pct <= 0 { return 0 }
            return min(max(Int((Double(pct) / 100.0 * Double(totalSpokes)).rounded()), 1), totalSpokes)
        }()
        let activeColor = pct.map(colorForScore) ?? emptyTick

        for i in 0..<totalSpokes {
            let deg = -90.0 + (Double(i) / Double(totalSpokes)) * 360.0
            let rad = deg * .pi / 180.0
            let cosR = CGFloat(cos(rad))
            let sinR = CGFloat(sin(rad))
            var spoke = Path()
            spoke.move(to: CGPoint(x: center.x + innerR * cosR, y: center.y + innerR * sinR))
            spoke.addLine(to: CGPoint(x: center.x + outerR * cosR, y: center.y + outerR * sinR))
            let isLit = i < litCount
            ctx.stroke(
                spoke,
                with: .color(isLit ? activeColor : emptyTick),
                style: StrokeStyle(lineWidth: 1.75, lineCap: .round)
            )
        }
    }

    private func drawEnergySphere(
        ctx: inout GraphicsContext,
        rect: CGRect,
        center: CGPoint,
        radius: CGFloat,
        strokeW: CGFloat,
        currentPct: Int?,
        peakPct: Int?,
        emptyRing: Color,
        isDark: Bool
    ) {
        guard let cur = currentPct else {
            let ringRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            ctx.stroke(Path(ellipseIn: ringRect), with: .color(emptyRing), lineWidth: strokeW)
            return
        }

        let sphereInset: CGFloat = 1.0
        let sphereRect = rect.insetBy(dx: sphereInset, dy: sphereInset)
        let circleClip = Path(ellipseIn: sphereRect)
        let zoneColor = Self.energyColor(for: cur)
        let curFrac = min(max(Double(cur) / 100.0, 0.04), 1.0)
        let peakFrac = min(max(Double(peakPct ?? cur) / 100.0, curFrac), 0.96)

        ctx.drawLayer { layer in
            layer.clip(to: circleClip)

            // Base sphere interior
            layer.fill(
                circleClip,
                with: .color(isDark ? Color(hex: 0x2B2E38) : Color(hex: 0xEAEFF5))
            )

            // Peak-to-current smoky depletion body
            let peakY = sphereRect.maxY - sphereRect.height * CGFloat(peakFrac)
            let curY = sphereRect.maxY - sphereRect.height * CGFloat(curFrac)
            if peakFrac > curFrac + 0.02 {
                let depletionRect = CGRect(
                    x: sphereRect.minX,
                    y: peakY,
                    width: sphereRect.width,
                    height: max(sphereRect.maxY - peakY, 0)
                )
                layer.fill(Path(depletionRect), with: .color(zoneColor.opacity(isDark ? 0.24 : 0.20)))
            }

            // Solid liquid bottom fill with subtle meniscus wave
            var liquid = Path()
            liquid.move(to: CGPoint(x: sphereRect.minX, y: sphereRect.maxY))
            liquid.addLine(to: CGPoint(x: sphereRect.minX, y: curY))
            let midX = sphereRect.midX
            let waveAmp: CGFloat = curFrac > 0.92 ? 0.6 : 1.1
            liquid.addQuadCurve(
                to: CGPoint(x: midX, y: curY),
                control: CGPoint(x: sphereRect.minX + sphereRect.width * 0.25, y: curY - waveAmp)
            )
            liquid.addQuadCurve(
                to: CGPoint(x: sphereRect.maxX, y: curY),
                control: CGPoint(x: sphereRect.minX + sphereRect.width * 0.75, y: curY + waveAmp)
            )
            liquid.addLine(to: CGPoint(x: sphereRect.maxX, y: sphereRect.maxY))
            liquid.closeSubpath()
            layer.fill(liquid, with: .color(zoneColor))

            // Horizontal dashed peak marker line (signature Screenshot 5 detail!)
            if peakFrac > 0.08 && peakFrac < 0.98 {
                var dashedLine = Path()
                dashedLine.move(to: CGPoint(x: sphereRect.minX + 1.5, y: peakY))
                dashedLine.addLine(to: CGPoint(x: sphereRect.maxX - 1.5, y: peakY))
                layer.stroke(
                    dashedLine,
                    with: .color(zoneColor.opacity(0.92)),
                    style: StrokeStyle(lineWidth: 1.55, lineCap: .round, dash: [2.4, 2.2])
                )
            }
        }

        // Subtle outer rim
        ctx.stroke(
            circleClip,
            with: .color(isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.10)),
            lineWidth: 0.9
        )
    }

    private static func stressColor(for score: Int) -> Color {
        if score <= 38 { return Color(hex: 0x63D8CA) }
        if score <= 60 { return Color(hex: 0xF7C948) }
        if score <= 78 { return Color(hex: 0xF58B3B) }
        return Color(hex: 0xEE5A47)
    }

    private static func energyColor(for pct: Int) -> Color {
        if pct >= 60 { return Color(hex: 0x5BD840) }
        if pct >= 30 { return Color(hex: 0xF5A623) }
        return Color(hex: 0xE56847)
    }

    private static func nutritionColor(for score: Int) -> Color {
        if score >= 80 { return BevelColors.greenPrimary }
        if score >= 60 { return Color(hex: 0x60A5FA) }
        if score >= 40 { return Color(hex: 0x8BA0FF) }
        return BevelColors.amberStart
    }
}

// MARK: - Anchored Expanding Non-Fullscreen Metric Calendar Overlay

struct AnchoredMetricCalendarOverlay: View {
    var store: ImprovingStore
    let presentation: MetricCalendarPresentation
    let onDismissFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isExpanded: Bool = false
    @State private var isDismissing: Bool = false
    @State private var selectedTab: MetricCalendarTab = .recovery
    @State private var displayedMonthStart: Date = Date()
    @State private var showMonthYearPicker: Bool = false
    @State private var pickerYear: Int = 2026
    @State private var showLegendOverlay: Bool = false
    @State private var measuredCardHeight: CGFloat = 535
    @State private var dragOffsetY: CGFloat = 0
    @State private var cachedCells: [MetricCalendarGridCell] = []
    @State private var cachedCellsKey: String = ""

    private var monthCellsCacheKey: String {
        "\(Int(displayedMonthStart.timeIntervalSinceReferenceDate))#\(store.selectedDateIso)#\(store.biometricsDomainRevision)#\(store.nutritionDomainRevision)"
    }

    private func rebuildMonthCellsIfNeeded(for monthStart: Date? = nil) {
        let targetMonth = monthStart ?? displayedMonthStart
        let key = "\(Int(targetMonth.timeIntervalSinceReferenceDate))#\(store.selectedDateIso)#\(store.biometricsDomainRevision)#\(store.nutritionDomainRevision)"
        guard key != cachedCellsKey || cachedCells.isEmpty else { return }
        cachedCellsKey = key
        cachedCells = MetricCalendarGridBuilder.buildMonthCells(
            monthStart: targetMonth,
            selectedDateIso: store.selectedDateIso,
            store: store,
            now: Date()
        )
    }

    private let weekdayLabels = ["LU", "MA", "MI", "JU", "VI", "SA", "DO"]
    private let shortMonthsEs = ["Ene", "Feb", "Mar", "Abr", "May", "Jun", "Jul", "Ago", "Sep", "Oct", "Nov", "Dic"]

    var body: some View {
        GeometryReader { geo in
            let rootGlobal = geo.frame(in: .global)
            let rootSize = geo.size
            let isDark = BevelColors.isDarkMode

            let cardWidth = min(rootSize.width - 20, 404)
            let cardX = (rootSize.width - cardWidth) / 2.0
            let maxCardHeight = max(rootSize.height - 24, 420)
            let effectiveCardHeight = min(measuredCardHeight, maxCardHeight)

            // Convert button's global window rect into this safe-area overlay's local space
            let rawAnchor = presentation.anchorRect
            let hasValidAnchor = rawAnchor.width > 1 && rawAnchor.height > 1
            let btnMidX = hasValidAnchor ? (rawAnchor.midX - rootGlobal.minX) : (rootSize.width * 0.14)
            let btnMidY = hasValidAnchor ? (rawAnchor.midY - rootGlobal.minY) : 26
            let btnMaxY = hasValidAnchor ? (rawAnchor.maxY - rootGlobal.minY) : 46

            // Place the compact floating card directly below the trigger button when near top,
            // or safely clamped within the safe-area viewport when triggered lower down (NEVER full screen!)
            let minTopY: CGFloat = 8
            let maxTopY = max(minTopY, rootSize.height - effectiveCardHeight - 12)
            let preferredY = (btnMidY < rootSize.height * 0.44) ? (btnMaxY + 8) : (btnMidY - effectiveCardHeight * 0.45)
            let cardY = min(max(preferredY, minTopY), maxTopY)

            // Exact normalized scale anchor pointing straight back to the trigger button
            let normX = min(max((btnMidX - cardX) / max(cardWidth, 1), 0.04), 0.96)
            let normY = min(max((btnMidY - cardY) / max(effectiveCardHeight, 1), 0.0), 1.0)
            let scaleAnchor = UnitPoint(x: normX, y: normY)

            // Small vertical lead-in offset so the card visually emerges out of the button center
            let collapsedOffsetX: CGFloat = {
                let anchorPxX = cardX + normX * cardWidth
                return (btnMidX - anchorPxX) * 0.65
            }()
            let collapsedOffsetY: CGFloat = {
                let anchorPxY = cardY + normY * effectiveCardHeight
                return (btnMidY - anchorPxY) * 0.72
            }()

            ZStack(alignment: .topLeading) {
                // Translucent backdrop scrim
                Color.black
                    .opacity(isExpanded ? (isDark ? 0.58 : 0.34) : 0.0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissSmoothly()
                    }

                // Floating Non-Fullscreen Metric Calendar Card
                calendarCardBody(isDark: isDark, maxCardHeight: maxCardHeight)
                    .frame(width: cardWidth)
                    .background(
                        GeometryReader { cardGeo in
                            Color.clear
                                .onAppear {
                                    if cardGeo.size.height > 100 {
                                        measuredCardHeight = cardGeo.size.height
                                    }
                                }
                                .onChange(of: cardGeo.size.height) { _, newH in
                                    if newH > 100 {
                                        measuredCardHeight = newH
                                    }
                                }
                        }
                    )
                    .scaleEffect(
                        x: isExpanded ? 1.0 : (reduceMotion ? 1.0 : 0.14),
                        y: isExpanded ? 1.0 : (reduceMotion ? 1.0 : 0.10),
                        anchor: scaleAnchor
                    )
                    .offset(
                        x: cardX + (isExpanded ? 0 : (reduceMotion ? 0 : collapsedOffsetX)),
                        y: cardY + (isExpanded ? dragOffsetY : (reduceMotion ? 0 : collapsedOffsetY))
                    )
                    .opacity(isExpanded ? 1.0 : 0.0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            let cal = MetricCalendarGridBuilder.mondayFirstCalendar()
            let initialMonth = MetricCalendarGridBuilder.monthStart(for: store.selectedDate, calendar: cal)
            displayedMonthStart = initialMonth
            pickerYear = cal.component(.year, from: initialMonth)
            selectedTab = presentation.preferredTab ?? store.lastSelectedCalendarTab
            rebuildMonthCellsIfNeeded(for: initialMonth)

            DispatchQueue.main.async {
                withAnimation(
                    reduceMotion
                        ? .easeOut(duration: 0.18)
                        : .spring(response: 0.34, dampingFraction: 0.84, blendDuration: 0.05)
                ) {
                    isExpanded = true
                }
            }
        }
        .onChange(of: monthCellsCacheKey) { _, _ in
            rebuildMonthCellsIfNeeded()
        }
    }

    // MARK: - Calendar Card Content

    private func calendarCardBody(isDark: Bool, maxCardHeight: CGFloat) -> some View {
        let cal = MetricCalendarGridBuilder.mondayFirstCalendar()
        let now = Date()
        let currentMonthStart = MetricCalendarGridBuilder.monthStart(for: now, calendar: cal)
        let earliestMonthStart = MetricCalendarGridBuilder.monthStart(for: store.earliestAvailableDate, calendar: cal)
        let canGoNext = displayedMonthStart < currentMonthStart
        let canGoPrev = displayedMonthStart > earliestMonthStart
        let cells: [MetricCalendarGridCell] = cachedCells.isEmpty
            ? MetricCalendarGridBuilder.buildMonthCells(
                monthStart: displayedMonthStart,
                selectedDateIso: store.selectedDateIso,
                store: store,
                now: now
            )
            : cachedCells
        let rowCount = max(cells.count / 7, 5)
        let cellHeight: CGFloat = rowCount >= 6 ? 56 : 64
        let monthTitle = AppFormatters.monthDeYearEs.string(from: displayedMonthStart)

        return VStack(spacing: 12) {
                // 1. Month Header + < > Steppers
                HStack(spacing: 10) {
                    Button {
                        AppHaptics.selection()
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                            pickerYear = cal.component(.year, from: displayedMonthStart)
                            showLegendOverlay = false
                            showMonthYearPicker.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(monthTitle)
                                .font(ImprovingFont.sectionTitle(19.5))
                                .foregroundColor(BevelColors.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(BevelColors.textPrimary.opacity(0.85))
                                .rotationEffect(.degrees(showMonthYearPicker ? 180 : 0))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    HStack(spacing: 8) {
                        Button {
                            guard canGoPrev,
                                  let prev = cal.date(byAdding: .month, value: -1, to: displayedMonthStart) else { return }
                            AppHaptics.selection()
                            withAnimation(.easeInOut(duration: 0.18)) {
                                displayedMonthStart = MetricCalendarGridBuilder.monthStart(for: prev, calendar: cal)
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(canGoPrev ? BevelColors.textPrimary : BevelColors.textMuted.opacity(0.35))
                                .frame(width: 34, height: 34)
                                .background(
                                    Circle().fill(
                                        isDark
                                            ? Color.white.opacity(canGoPrev ? 0.09 : 0.04)
                                            : Color.black.opacity(canGoPrev ? 0.06 : 0.03)
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canGoPrev || showMonthYearPicker)

                        Button {
                            guard canGoNext,
                                  let next = cal.date(byAdding: .month, value: 1, to: displayedMonthStart) else { return }
                            AppHaptics.selection()
                            withAnimation(.easeInOut(duration: 0.18)) {
                                displayedMonthStart = MetricCalendarGridBuilder.monthStart(for: next, calendar: cal)
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(canGoNext ? BevelColors.textPrimary : BevelColors.textMuted.opacity(0.35))
                                .frame(width: 34, height: 34)
                                .background(
                                    Circle().fill(
                                        isDark
                                            ? Color.white.opacity(canGoNext ? 0.09 : 0.04)
                                            : Color.black.opacity(canGoNext ? 0.06 : 0.03)
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canGoNext || showMonthYearPicker)
                    }
                    .opacity(showMonthYearPicker ? 0.0 : 1.0)
                    .allowsHitTesting(!showMonthYearPicker)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .contentShape(Rectangle())
                .gesture(verticalDismissDragGesture)

                // 2. Metric Selector Pill Carousel (Esfuerzo | Recuperación | Sueño | Estrés | Energía | Nutrición)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(MetricCalendarTab.allCases) { tab in
                                let active = selectedTab == tab
                                Button {
                                    AppHaptics.selection()
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                        selectedTab = tab
                                        store.lastSelectedCalendarTab = tab
                                        showMonthYearPicker = false
                                    }
                                    withAnimation(.easeInOut(duration: 0.22)) {
                                        proxy.scrollTo(tab.id, anchor: .center)
                                    }
                                } label: {
                                    Text(tab.rawValue)
                                        .font(ImprovingFont.caption(13.5))
                                        .fontWeight(active ? .semibold : .medium)
                                        .foregroundColor(
                                            active
                                                ? .white
                                                : (isDark ? Color(hex: 0xB4B8C4) : BevelColors.textSecondary)
                                        )
                                        .padding(.horizontal, 15)
                                        .padding(.vertical, 8)
                                        .background(
                                            Capsule().fill(
                                                active
                                                    ? (isDark ? Color(hex: 0x5E6370) : BevelColors.textPrimary)
                                                    : (isDark ? Color(hex: 0x2E323C) : BevelColors.cardSubtle)
                                            )
                                        )
                                        .overlay(
                                            Capsule().strokeBorder(
                                                active
                                                    ? Color.white.opacity(isDark ? 0.16 : 0.0)
                                                    : (isDark ? Color.white.opacity(0.06) : BevelColors.cardBorder),
                                                lineWidth: 0.7
                                            )
                                        )
                                }
                                .buttonStyle(.plain)
                                .id(tab.id)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .onAppear {
                        DispatchQueue.main.async {
                            proxy.scrollTo(selectedTab.id, anchor: .center)
                        }
                    }
                }

                if showMonthYearPicker {
                    monthYearPickerBody(
                        cal: cal,
                        currentMonthStart: currentMonthStart,
                        earliestMonthStart: earliestMonthStart,
                        isDark: isDark
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    // 3. Weekday Header Row (LU MA MI JU VI SA DO)
                    VStack(spacing: 8) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 0) {
                            ForEach(weekdayLabels, id: \.self) { label in
                                Text(label)
                                    .font(ImprovingFont.microLabel(11.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(.horizontal, 12)

                        Divider()
                            .background(isDark ? Color.white.opacity(0.08) : BevelColors.divider)
                    }

                    // 4. Capsule Day Grid (5 or 6 rows)
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 7),
                        spacing: rowCount >= 6 ? 7 : 9
                    ) {
                        ForEach(cells) { cell in
                            switch cell {
                            case .placeholder:
                                Capsule()
                                    .fill(isDark ? Color.white.opacity(0.055) : Color.black.opacity(0.04))
                                    .frame(maxWidth: 44)
                                    .frame(height: cellHeight)
                                    .frame(maxWidth: .infinity)

                            case .day(let snap):
                                dayCellButton(snap: snap, cellHeight: cellHeight, isDark: isDark, monthTitle: monthTitle)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .transition(.opacity)
                }

                // 5. Bottom Bar: [ Hoy ]  ...  ( i )
                HStack {
                    Button {
                        AppHaptics.selection()
                        let today = Date()
                        store.selectDayOffset(0)
                        presentation.onDateSelected?(today)
                        dismissSmoothly()
                    } label: {
                        Text("Hoy")
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(Color(hex: 0x6EA4FF))
                            .padding(.horizontal, 18)
                            .frame(height: 40)
                            .background(
                                Capsule().fill(
                                    isDark ? Color.white.opacity(0.08) : BevelColors.skySoftBg
                                )
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    isDark ? Color.white.opacity(0.16) : Color(hex: 0x6EA4FF).opacity(0.28),
                                    lineWidth: 0.85
                                )
                            )
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        AppHaptics.selection()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            showMonthYearPicker = false
                            showLegendOverlay.toggle()
                        }
                    } label: {
                        Image(systemName: showLegendOverlay ? "xmark" : "info.circle")
                            .font(.system(size: showLegendOverlay ? 14 : 17, weight: .medium))
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(width: 40, height: 40)
                            .background(
                                Circle().fill(
                                    isDark ? Color.white.opacity(0.08) : BevelColors.cardSubtle
                                )
                            )
                            .overlay(
                                Circle().strokeBorder(
                                    isDark ? Color.white.opacity(0.16) : BevelColors.cardBorder,
                                    lineWidth: 0.85
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Leyenda de \(selectedTab.rawValue)")
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 14)
                .contentShape(Rectangle())
                .gesture(verticalDismissDragGesture)
        }
        .blur(radius: showLegendOverlay ? 2.5 : 0)
        .overlay {
            if showLegendOverlay {
                ZStack {
                    Color.black.opacity(isDark ? 0.36 : 0.18)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            AppHaptics.selection()
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                                showLegendOverlay = false
                            }
                        }
                    legendInlineCard(isDark: isDark)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .frame(maxHeight: maxCardHeight)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isDark
                            ? [Color(hex: 0x252831), Color(hex: 0x1E2128)]
                            : [Color(hex: 0xEFECE6), Color(hex: 0xE4E1DA)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                            isDark ? Color.white.opacity(0.04) : Color.black.opacity(0.03)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.0
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(
            color: Color.black.opacity(isDark ? 0.50 : 0.18),
            radius: 26,
            x: 0,
            y: 14
        )
    }

    private func dayCellButton(
        snap: MetricCalendarDaySnapshot,
        cellHeight: CGFloat,
        isDark: Bool,
        monthTitle: String
    ) -> some View {
        let glyphSize: CGFloat = cellHeight >= 60 ? 30 : 27
        let capsuleFill: Color = {
            if snap.isSelected {
                return isDark ? Color(hex: 0x3D414D) : BevelColors.skySoftBg
            }
            return isDark ? Color.white.opacity(0.015) : Color.black.opacity(0.01)
        }()
        let capsuleBorder: Color = {
            if snap.isSelected {
                return isDark ? Color.white.opacity(0.18) : Color(hex: 0x6EA4FF).opacity(0.55)
            }
            if snap.isToday {
                return Color(hex: 0x6EA4FF).opacity(0.55)
            }
            if snap.isFuture {
                return isDark ? Color.white.opacity(0.045) : Color.black.opacity(0.04)
            }
            return isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.075)
        }()
        let numberColor: Color = {
            if snap.isSelected || snap.isToday {
                return Color(hex: 0x7BA4FF)
            }
            if snap.isFuture {
                return BevelColors.textMuted.opacity(0.62)
            }
            return BevelColors.textPrimary
        }()

        return Button {
            guard !snap.isFuture else { return }
            AppHaptics.selection()
            store.selectDate(snap.date)
            presentation.onDateSelected?(snap.date)
            dismissSmoothly()
        } label: {
            VStack(spacing: cellHeight >= 60 ? 5 : 3.5) {
                MetricCalendarDayGlyph(tab: selectedTab, day: snap, size: glyphSize)
                Text("\(snap.dayNumber)")
                    .font(ImprovingFont.custom(snap.isSelected || snap.isToday ? .bold : .medium, size: 12.5))
                    .monospacedDigit()
                    .foregroundColor(numberColor)
            }
            .frame(maxWidth: 44)
            .frame(height: cellHeight)
            .background(Capsule().fill(capsuleFill))
            .overlay(
                Capsule().strokeBorder(capsuleBorder, lineWidth: snap.isSelected || snap.isToday ? 1.05 : 0.75)
            )
            .shadow(
                color: snap.isSelected ? Color.black.opacity(isDark ? 0.30 : 0.08) : .clear,
                radius: 6,
                y: 3
            )
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .disabled(snap.isFuture)
        .accessibilityLabel("\(snap.dayNumber) de \(monthTitle)")
    }

    // MARK: - Inline Month / Year Quick Picker

    private func monthYearPickerBody(
        cal: Calendar,
        currentMonthStart: Date,
        earliestMonthStart: Date,
        isDark: Bool
    ) -> some View {
        let maxYear = cal.component(.year, from: currentMonthStart)
        let minYear = min(cal.component(.year, from: earliestMonthStart), maxYear - 4)
        let selectedYear = cal.component(.year, from: displayedMonthStart)
        let selectedMonth = cal.component(.month, from: displayedMonthStart)

        return VStack(spacing: 14) {
            HStack {
                Button {
                    if pickerYear > minYear {
                        AppHaptics.selection()
                        pickerYear -= 1
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(pickerYear > minYear ? BevelColors.textPrimary : BevelColors.textMuted.opacity(0.35))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(isDark ? Color.white.opacity(0.08) : BevelColors.cardSubtle))
                }
                .buttonStyle(.plain)
                .disabled(pickerYear <= minYear)

                Spacer()

                Text(String(pickerYear))
                    .font(ImprovingFont.sectionTitle(18))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textPrimary)

                Spacer()

                Button {
                    if pickerYear < maxYear {
                        AppHaptics.selection()
                        pickerYear += 1
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(pickerYear < maxYear ? BevelColors.textPrimary : BevelColors.textMuted.opacity(0.35))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(isDark ? Color.white.opacity(0.08) : BevelColors.cardSubtle))
                }
                .buttonStyle(.plain)
                .disabled(pickerYear >= maxYear)
            }
            .padding(.horizontal, 16)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(1...12, id: \.self) { m in
                    let candidate = cal.date(from: DateComponents(year: pickerYear, month: m, day: 1)) ?? displayedMonthStart
                    let isFutureMonth = candidate > currentMonthStart
                    let isCurrentSelection = (pickerYear == selectedYear && m == selectedMonth)

                    Button {
                        guard !isFutureMonth else { return }
                        AppHaptics.selection()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            displayedMonthStart = candidate
                            showMonthYearPicker = false
                        }
                    } label: {
                        Text(shortMonthsEs[m - 1])
                            .font(ImprovingFont.cardTitle(14.5))
                            .foregroundColor(
                                isFutureMonth
                                    ? BevelColors.textMuted.opacity(0.35)
                                    : (isCurrentSelection ? .white : BevelColors.textPrimary)
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(
                                    isCurrentSelection
                                        ? Color(hex: 0x5E6370)
                                        : (isDark ? Color.white.opacity(0.06) : BevelColors.cardSubtle)
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(
                                    isCurrentSelection
                                        ? Color.white.opacity(0.22)
                                        : (isDark ? Color.white.opacity(0.06) : BevelColors.cardBorder),
                                    lineWidth: 0.8
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(isFutureMonth)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .padding(.vertical, 8)
    }

    // MARK: - Inline Legend Card

    private func legendInlineCard(isDark: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(selectedTab.legendHeadline)
                    .font(ImprovingFont.cardTitle(15.5))
                    .foregroundColor(BevelColors.textPrimary)
                Spacer()
                Button {
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                        showLegendOverlay = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(BevelColors.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(isDark ? Color.white.opacity(0.10) : BevelColors.cardSubtle))
                }
                .buttonStyle(.plain)
            }

            ForEach(Array(selectedTab.legendBullets.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 10) {
                    Circle()
                        .fill(row.color)
                        .frame(width: 10, height: 10)
                        .padding(.top, 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                            .font(ImprovingFont.caption(13))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textPrimary)
                        Text(row.detail)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(isDark ? Color(hex: 0x2B2F3B) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(isDark ? Color.white.opacity(0.16) : BevelColors.cardBorder, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.35), radius: 18, y: 8)
        .padding(.horizontal, 18)
    }

    // MARK: - Vertical-Only Dismiss Gesture (Never Competes with Horizontal Metric Pill ScrollView)

    private var verticalDismissDragGesture: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { value in
                guard abs(value.translation.height) > abs(value.translation.width) * 1.25 else { return }
                if value.translation.height < 0 {
                    dragOffsetY = value.translation.height * 0.45
                } else {
                    dragOffsetY = min(value.translation.height * 0.25, 36)
                }
            }
            .onEnded { value in
                let isMostlyVertical = abs(value.translation.height) > abs(value.translation.width) * 1.15
                if isMostlyVertical && (value.translation.height < -56 || value.predictedEndTranslation.height < -105) {
                    dismissSmoothly()
                } else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        dragOffsetY = 0
                    }
                }
            }
    }

    // MARK: - Symmetric Collapse Back Into Trigger Button

    private func dismissSmoothly() {
        guard !isDismissing else { return }
        isDismissing = true
        withAnimation(
            reduceMotion
                ? .easeOut(duration: 0.14)
                : .spring(response: 0.25, dampingFraction: 0.90)
        ) {
            isExpanded = false
            dragOffsetY = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.15 : 0.24)) {
            onDismissFinished()
        }
    }
}
