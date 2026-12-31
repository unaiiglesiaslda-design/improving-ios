import SwiftUI

// MARK: - Nutrition Trends Detail Screen (v1.19.0 Light & OLED Dark Redesign)
// Supports all 3 tabs: Puntuación de nutrición | Equilibrio macro | Energía neta

struct NutritionTrendsDetailScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let initialTab: NutritionTrendTab
    let onBack: () -> Void

    @State private var activeTab: NutritionTrendTab = .score
    @State private var selectedRange: String = "30 d"
    @State private var windowPageOffset: Int = 0
    @State private var macroPercentMode: Bool = false
    @State private var showTotalInsteadOfAvg: Bool = false
    @State private var activeResourceGuide: NutritionResourceGuide? = nil
    @State private var collapseBus = FloatingCoachCollapseBus()

    private struct NutritionResourceGuide: Identifiable {
        let id: String
        let icon: String
        let shortTitle: String
        let heroTitle: String
        let heroSubtitle: String
        let cardTitle: String
        let cardDescription: String
        let usesGreenAccent: Bool
        let bodyText: String
    }

    private let resourceGuides: [NutritionResourceGuide] = [
        NutritionResourceGuide(
            id: "nut_basics",
            icon: "fork.knife",
            shortTitle: "Puntuación",
            heroTitle: "Puntuación\nnutricional",
            heroSubtitle: "Fundamentos",
            cardTitle: "Fundamentos: Puntuación nutricional",
            cardDescription: "Cómo impactan tus comidas en tu salud diaria.",
            usesGreenAccent: false,
            bodyText: "La Puntuación de nutrición evalúa del 1 al 100 la calidad global de tus comidas del día ponderada por su aporte calórico. Combina la densidad de alimentos enteros (verduras, fruta, cereales integrales, legumbres, grasas saludables y omega-3) y penaliza excesos de azúcar añadido, sodio, carnes procesadas y alcohol por encima del umbral seguro."
        ),
        NutritionResourceGuide(
            id: "nut_factors",
            icon: "leaf",
            shortTitle: "Calidad alimentaria",
            heroTitle: "Calidad\nalimentaria",
            heroSubtitle: "11 factores",
            cardTitle: "Factores de calidad alimentaria",
            cardDescription: "Pilares que construyen tu puntuación nutricional.",
            usesGreenAccent: true,
            bodyText: "Cada comida registrada aporta puntos positivos en 6 factores protectores (cereales integrales, verdura, grasas saludables, fruta, frutos secos/legumbres y omega-3) y evalúa 5 factores límite (azúcar añadido, sodio, carne roja, carne procesada y alcohol). Mantener los factores negativos por debajo del umbral seguro maximiza tu VFC y recuperación nocturna."
        )
    ]

    private var rangeOptions: [String] {
        switch activeTab {
        case .score: return ["7 d", "30 d", "3 M", "6 M", "1 A"]
        case .macroBalance: return ["30 d", "3 M", "6 M", "1 A"]
        case .netEnergy: return ["7 d", "30 d", "3 M", "6 M"]
        }
    }

    private var spanDays: Int {
        switch selectedRange {
        case "7 d", "7 D": return 7
        case "30 d": return 30
        case "3 M": return 90
        case "6 M": return 180
        case "1 A": return 365
        default: return 30
        }
    }

    private struct DayNutritionPoint: Identifiable {
        var id: String { iso }
        let iso: String
        let date: Date
        let shortLabel: String
        let weekdayInitial: String
        let score: Int?
        let fatG: Double
        let carbsG: Double
        let proteinG: Double
        let consumedKcal: Int
        let burnedKcal: Int
        var netKcal: Int { consumedKcal - burnedKcal }
        var totalMacroG: Double { fatG + carbsG + proteinG }
    }

    private func buildWindowPoints() -> [DayNutritionPoint] {
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: store.selectedDate)
        let end = cal.date(byAdding: .day, value: -(windowPageOffset * spanDays), to: anchor) ?? anchor
        let start = cal.date(byAdding: .day, value: -(spanDays - 1), to: end) ?? end

        let shortFmt = spanDays >= 180 ? AppFormatters.shortMonthYYEs : AppFormatters.dMMM
        let wdFmt = AppFormatters.weekdaySingleEs

        var list: [DayNutritionPoint] = []
        list.reserveCapacity(spanDays)
        for i in 0..<spanDays {
            guard let d = cal.date(byAdding: .day, value: i, to: start) else { continue }
            let iso = store.isoFormatter.string(from: d)
            let t = store.nutritionDayTotals(for: iso)
            let burned = store.burnedCalories(for: iso)
            list.append(DayNutritionPoint(
                iso: iso,
                date: d,
                shortLabel: shortFmt.string(from: d).replacingOccurrences(of: ".", with: ""),
                weekdayInitial: wdFmt.string(from: d).uppercased(),
                score: t.score,
                fatG: t.fatG,
                carbsG: t.carbsG,
                proteinG: t.proteinG,
                consumedKcal: t.kcal,
                burnedKcal: burned
            ))
        }
        return list
    }

    private var shortSelectedDateLabel: String {
        AppFormatters.dMMMyyyy.string(from: store.selectedDate).replacingOccurrences(of: ".", with: "")
    }

    private func scoreBadgePalette(score: Int?) -> (label: String, bg: Color, fg: Color) {
        let st = store.nutritionScoreStatus(for: score)
        guard let s = score else {
            return (st.label.capitalized, AiRedesignPalette.neutralPillBg, AiRedesignPalette.textSecondary)
        }
        if s >= 78 {
            return (st.label.capitalized, AiRedesignPalette.emeraldPillBg, AiRedesignPalette.emeraldPillFg)
        } else if s >= 55 {
            return (st.label.capitalized, AiRedesignPalette.amberPillBg, AiRedesignPalette.amberPillFg)
        } else {
            return (st.label.capitalized, AiRedesignPalette.coralPillBg, AiRedesignPalette.coralPillFg)
        }
    }

    var body: some View {
        let _ = colorScheme
        let points = buildWindowPoints()
        let todayTotals = store.nutritionDayTotals(for: store.selectedDateIso)
        let todayNet = store.netEnergyKcal(for: store.selectedDateIso)
        let totalMacroG = Int((todayTotals.fatG + todayTotals.carbsG + todayTotals.proteinG).rounded())

        ZStack(alignment: .bottom) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    // 1. Clean Top Modal Header
                    HStack(spacing: 12) {
                        AiCircleIconButton(
                            systemName: "xmark",
                            size: 38,
                            iconSize: 13.5,
                            foreground: AiRedesignPalette.textPrimary,
                            action: onBack
                        )
                        Spacer()
                        Text(activeTab.rawValue)
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        Color.clear.frame(width: 38, height: 38)
                    }
                    .padding(.top, 6)

                    // 2. Hero Metric Row
                    heroHeader(todayTotals: todayTotals, todayNet: todayNet, totalMacroG: totalMacroG)

                    // 3. 3-Tab Horizontal Switcher Pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(NutritionTrendTab.allCases) { tab in
                                let isSelected = activeTab == tab
                                Button {
                                    AppHaptics.selection()
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        activeTab = tab
                                        if !rangeOptions.contains(selectedRange) {
                                            selectedRange = tab == .netEnergy ? "7 d" : "30 d"
                                        }
                                        windowPageOffset = 0
                                    }
                                } label: {
                                    Text(tab.rawValue)
                                        .font(.system(size: 13, weight: isSelected ? .bold : .medium, design: .rounded))
                                        .foregroundColor(isSelected ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                        .padding(.horizontal, 15)
                                        .padding(.vertical, 9)
                                        .background(
                                            Capsule()
                                                .fill(isSelected ? AiRedesignPalette.card : AiRedesignPalette.nestedTile)
                                                .shadow(color: isSelected ? AiRedesignPalette.cardShadow : .clear, radius: 4, y: 1)
                                        )
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(isSelected ? AiRedesignPalette.cardBorder : AiRedesignPalette.nestedBorder, lineWidth: 0.9)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    // 4. Unified Chart + Range Control Surface Card
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 14) {
                            switch activeTab {
                            case .score:
                                scoreLineChart(points: points)
                            case .macroBalance:
                                macroStackedBarChart(points: points)
                            case .netEnergy:
                                netEnergyDualBarChart(points: points)
                            }

                            rangeControlBar
                        }
                        .padding(16)
                    }

                    // 5. Tab-Specific Analytics, Resources & Info Card
                    switch activeTab {
                    case .score:
                        scoreTrendAnalysisSection
                        resourcesGridSection
                        educationalCard(
                            title: "Puntuación de nutrición",
                            paragraphs: [
                                "Evalúa la calidad de tus elecciones de alimentos y su impacto metabólico en una escala de 1 a 100. Priorizar alimentos frescos, fibra y bajo sodio optimiza tu puntuación."
                            ]
                        )

                    case .macroBalance:
                        macroWeeklyHistorySection
                        educationalCard(
                            title: "Equilibrio macro",
                            paragraphs: [
                                "El equilibrio macro mide la proporción de proteínas, grasas y carbohidratos en tu alimentación diaria para sostener tu energía, masa muscular y recuperación."
                            ]
                        )

                    case .netEnergy:
                        netEnergyTrendAnalysisSection
                        educationalCard(
                            title: "Energía neta",
                            paragraphs: [
                                "La energía neta compara las calorías consumidas frente a tu gasto diario total (metabolismo basal + actividad), mostrando déficit, equilibrio o superávit calórico."
                            ]
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 185)
            }
            .onVerticalScrollCollapse { collapseBus.collapse() }

            if store.shouldShowEmbeddedAiMessages {
                FloatingMetricAiCoachOverlay(
                    metricKey: "nut_trend_\(activeTab.rawValue)_\(store.selectedDateIso)",
                    metricTitle: activeTab.rawValue,
                    insight: buildAiInsight(todayTotals: todayTotals, todayNet: todayNet),
                    collapseBus: collapseBus,
                    leadingEmoji: activeTab == .score ? "📉" : (activeTab == .macroBalance ? "🍪" : "🔥"),
                    mascotState: store.liveCoreMascotState()
                )
            }
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onAppear {
            activeTab = initialTab
            selectedRange = initialTab == .netEnergy ? "7 d" : "30 d"
        }
        .sheet(item: $activeResourceGuide) { guide in
            resourceGuideSheet(guide)
        }
    }

    @ViewBuilder
    private func resourceGuideSheet(_ guide: NutritionResourceGuide) -> some View {
        let iconBg = guide.usesGreenAccent ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.bluePillBg
        let iconFg = guide.usesGreenAccent ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.bluePillFg

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 12) {
                                Image(systemName: guide.icon)
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundColor(iconFg)
                                    .frame(width: 44, height: 44)
                                    .background(Circle().fill(iconBg))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(guide.shortTitle)
                                        .font(.system(size: 20, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text(guide.heroSubtitle)
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(iconFg)
                                }
                                Spacer()
                            }

                            Text(guide.bodyText)
                                .font(ImprovingFont.body(14.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(18)
                    }
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle(guide.cardTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { activeResourceGuide = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Hero Metric Header per Tab

    @ViewBuilder
    private func heroHeader(
        todayTotals: (kcal: Int, fatG: Double, carbsG: Double, proteinG: Double, score: Int?, mealCount: Int),
        todayNet: (net: Int, consumed: Int, burned: Int),
        totalMacroG: Int
    ) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                switch activeTab {
                case .score:
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(todayTotals.score.map { "\($0)" } ?? "--")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(todayTotals.score != nil ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                        Text("/ 100")
                            .font(.system(size: 16, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                case .macroBalance:
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if macroPercentMode {
                            let fK = todayTotals.fatG * 9.0
                            let cK = todayTotals.carbsG * 4.0
                            let pK = todayTotals.proteinG * 4.0
                            let totK = fK + cK + pK
                            if totK > 0 {
                                let pPct = Int((pK / totK * 100.0).rounded())
                                let cPct = Int((cK / totK * 100.0).rounded())
                                let fPct = max(0, 100 - pPct - cPct)
                                Text("\(pPct)P · \(cPct)C · \(fPct)G")
                                    .font(.system(size: 22, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                            } else {
                                Text("—")
                                    .font(.system(size: 34, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                        } else {
                            Text("\(totalMacroG)")
                                .font(.system(size: 36, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("g")
                                .font(.system(size: 19, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                case .netEnergy:
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(todayNet.net > 0 ? "+\(todayNet.net)" : "\(todayNet.net)")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("kcal")
                            .font(.system(size: 18, weight: .medium, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                }
                Text(shortSelectedDateLabel)
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
            }

            Spacer(minLength: 6)

            switch activeTab {
            case .score:
                let badge = scoreBadgePalette(score: todayTotals.score)
                Text(badge.label)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundColor(badge.fg)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(badge.bg))
            case .macroBalance:
                Button {
                    AppHaptics.selection()
                    macroPercentMode.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Text(macroPercentMode ? "Porcentaje" : "Gramos")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(AiRedesignPalette.card))
                    .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
                }
                .buttonStyle(.plain)
            case .netEnergy:
                let eq = netEnergyBalanceLabel(todayNet.net)
                Text(eq.label)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundColor(eq.pillFg)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(eq.pillBg))
            }
        }
    }

    // MARK: - Chart 1: Nutrition Score Line Chart

    private func scoreLineChart(points: [DayNutritionPoint]) -> some View {
        let scoreVals = points.map { $0.score.map { Double($0) } }
        let xTicks = xAxisLabels(from: points)
        let lineAccent = AiRedesignPalette.primaryAccent

        return VStack(spacing: 8) {
            ZStack {
                HStack(spacing: 8) {
                    Canvas { ctx, sz in
                        let w = sz.width
                        let h = sz.height
                        let gridYs: [CGFloat] = [0.08, 0.38, 0.68, 0.96]
                        for gy in gridYs {
                            var line = Path()
                            line.move(to: CGPoint(x: 0, y: h * gy))
                            line.addLine(to: CGPoint(x: w, y: h * gy))
                            ctx.stroke(line, with: .color(AiRedesignPalette.divider), lineWidth: 0.9)
                        }

                        var path = Path()
                        var started = false
                        var lastPt: CGPoint? = nil
                        let stepX = (w - 10) / CGFloat(max(scoreVals.count - 1, 1))
                        for (i, optV) in scoreVals.enumerated() {
                            guard let v = optV else { continue }
                            let x = 5 + CGFloat(i) * stepX
                            let norm = min(max(v / 100.0, 0.0), 1.0)
                            let y = h * 0.96 - CGFloat(norm) * (h * 0.88)
                            let pt = CGPoint(x: x, y: y)
                            if !started {
                                path.move(to: pt)
                                started = true
                            } else {
                                path.addLine(to: pt)
                            }
                            lastPt = pt
                        }
                        if started {
                            ctx.stroke(path, with: .color(lineAccent), style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
                        }
                        if let lp = lastPt {
                            ctx.fill(Path(ellipseIn: CGRect(x: lp.x - 8, y: lp.y - 8, width: 16, height: 16)), with: .color(lineAccent.opacity(0.22)))
                            ctx.fill(Path(ellipseIn: CGRect(x: lp.x - 4.5, y: lp.y - 4.5, width: 9, height: 9)), with: .color(lineAccent))
                        }
                    }

                    VStack(alignment: .trailing) {
                        Text("100")
                        Spacer()
                        Text("67")
                        Spacer()
                        Text("33")
                        Spacer()
                        Text("0").opacity(0.001)
                    }
                    .font(ImprovingFont.caption(10.5))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textMuted)
                    .frame(width: 26)
                }
                .frame(height: 174)

                if scoreVals.compactMap({ $0 }).isEmpty {
                    Text("Registra comidas para ver tu curva de puntuación")
                        .font(ImprovingFont.caption(12.5))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }
            }

            HStack {
                ForEach(Array(xTicks.enumerated()), id: \.offset) { idx, lbl in
                    Text(lbl)
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(idx == xTicks.count - 1 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                    if idx < xTicks.count - 1 { Spacer() }
                }
            }
            .padding(.trailing, 30)
        }
    }

    // MARK: - Chart 2: Stacked Vertical Capsule Macro Bars

    private func macroStackedBarChart(points: [DayNutritionPoint]) -> some View {
        let maxG = max(450.0, ceil((points.map(\.totalMacroG).max() ?? 0) / 150.0) * 150.0)
        let yTop = macroPercentMode ? 100.0 : maxG
        let yLabels: [String] = macroPercentMode
            ? ["100%", "67%", "33%", "0%"]
            : ["\(Int(yTop))", "\(Int(yTop * 2 / 3))", "\(Int(yTop / 3))", "0"]
        let xTicks = xAxisLabels(from: points)

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Canvas { ctx, sz in
                    let w = sz.width
                    let h = sz.height
                    for frac in [0.06, 0.37, 0.68, 0.98] as [CGFloat] {
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: h * frac))
                        line.addLine(to: CGPoint(x: w, y: h * frac))
                        ctx.stroke(line, with: .color(AiRedesignPalette.divider), lineWidth: 0.9)
                    }

                    let count = max(points.count, 1)
                    let slotW = w / CGFloat(count)
                    let barW = min(max(slotW * 0.56, 3.0), 10.0)
                    let chartH = h * 0.92

                    for (i, pt) in points.enumerated() {
                        let tot = pt.totalMacroG
                        guard tot > 0.5 else { continue }
                        let cx = (CGFloat(i) + 0.5) * slotW

                        let fH: CGFloat
                        let cH: CGFloat
                        let pH: CGFloat
                        if macroPercentMode {
                            let fK = pt.fatG * 9.0
                            let cK = pt.carbsG * 4.0
                            let pK = pt.proteinG * 4.0
                            let totK = max(fK + cK + pK, 0.001)
                            fH = chartH * CGFloat(fK / totK)
                            cH = chartH * CGFloat(cK / totK)
                            pH = chartH * CGFloat(pK / totK)
                        } else {
                            let scale = chartH / CGFloat(max(yTop, 1))
                            fH = CGFloat(pt.fatG) * scale
                            cH = CGFloat(pt.carbsG) * scale
                            pH = CGFloat(pt.proteinG) * scale
                        }

                        var curBottom = h * 0.98
                        let segments: [(CGFloat, Color)] = [
                            (fH, DetailSemanticColors.sleepBlue),
                            (cH, DetailSemanticColors.strainWarm),
                            (pH, DetailSemanticColors.hrCoral)
                        ]
                        for (segH, col) in segments where segH > 0.8 {
                            let rect = CGRect(x: cx - barW / 2, y: curBottom - segH, width: barW, height: max(segH - 1.0, 1.5))
                            ctx.fill(Path(roundedRect: rect, cornerRadius: barW / 2), with: .color(col))
                            curBottom -= segH
                        }
                    }
                }

                VStack(alignment: .trailing) {
                    ForEach(Array(yLabels.enumerated()), id: \.offset) { idx, lbl in
                        Text(lbl).font(ImprovingFont.caption(10.5)).monospacedDigit().foregroundColor(AiRedesignPalette.textMuted)
                        if idx < yLabels.count - 1 { Spacer() }
                    }
                }
                .frame(width: 34)
            }
            .frame(height: 178)

            HStack {
                ForEach(Array(xTicks.enumerated()), id: \.offset) { idx, lbl in
                    Text(lbl)
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(idx == xTicks.count - 1 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                    if idx < xTicks.count - 1 { Spacer() }
                }
            }
            .padding(.trailing, 38)
        }
    }

    // MARK: - Chart 3: Grouped Dual-Bar Net Energy Chart

    private func netEnergyDualBarChart(points: [DayNutritionPoint]) -> some View {
        let maxK = max(2540.0, ceil(Double(points.map { max($0.consumedKcal, $0.burnedKcal) }.max() ?? 2000) / 300.0) * 300.0)
        let formatK: (Double) -> String = { v in
            if v <= 0 { return "0" }
            if v >= 1000 {
                return String(format: "%.2fK", locale: AppFormatters.esLocale, v / 1000.0)
            }
            return "\(Int(v.rounded()))"
        }
        let yLabels = [formatK(maxK), formatK(maxK * 2 / 3), formatK(maxK / 3), "0"]

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Canvas { ctx, sz in
                    let w = sz.width
                    let h = sz.height
                    for frac in [0.06, 0.37, 0.68, 0.98] as [CGFloat] {
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: h * frac))
                        line.addLine(to: CGPoint(x: w, y: h * frac))
                        ctx.stroke(line, with: .color(AiRedesignPalette.divider), lineWidth: 0.9)
                    }

                    let count = max(points.count, 1)
                    let slotW = w / CGFloat(count)
                    let singleBarW = min(max(slotW * 0.24, 2.2), 9.0)
                    let gap: CGFloat = singleBarW >= 5 ? 2.5 : 1.0
                    let chartH = h * 0.92
                    let baseY = h * 0.98

                    for (i, pt) in points.enumerated() {
                        let cx = (CGFloat(i) + 0.5) * slotW
                        if pt.consumedKcal > 0 {
                            let ch = min(chartH, CGFloat(Double(pt.consumedKcal) / maxK) * chartH)
                            let r = CGRect(x: cx - singleBarW - gap / 2, y: baseY - ch, width: singleBarW, height: max(ch, 3))
                            ctx.fill(Path(roundedRect: r, cornerRadius: singleBarW / 2), with: .color(DetailSemanticColors.sleepBlue))
                        }
                        if pt.burnedKcal > 0 {
                            let bh = min(chartH, CGFloat(Double(pt.burnedKcal) / maxK) * chartH)
                            let r = CGRect(x: cx + gap / 2, y: baseY - bh, width: singleBarW, height: max(bh, 3))
                            ctx.fill(Path(roundedRect: r, cornerRadius: singleBarW / 2), with: .color(DetailSemanticColors.strainWarm))
                        }
                    }
                }

                VStack(alignment: .trailing) {
                    ForEach(Array(yLabels.enumerated()), id: \.offset) { idx, lbl in
                        Text(lbl).font(ImprovingFont.caption(10.5)).monospacedDigit().foregroundColor(AiRedesignPalette.textMuted)
                        if idx < yLabels.count - 1 { Spacer() }
                    }
                }
                .frame(width: 40)
            }
            .frame(height: 178)

            if spanDays == 7 {
                HStack {
                    ForEach(points) { pt in
                        Text(pt.weekdayInitial)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(AiRedesignPalette.textMuted)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.trailing, 44)
            } else {
                let xTicks = xAxisLabels(from: points)
                HStack {
                    ForEach(Array(xTicks.enumerated()), id: \.offset) { idx, lbl in
                        Text(lbl)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(idx == xTicks.count - 1 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                        if idx < xTicks.count - 1 { Spacer() }
                    }
                }
                .padding(.trailing, 44)
            }

            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Circle().fill(DetailSemanticColors.sleepBlue).frame(width: 7.5, height: 7.5)
                    Text("Consumidas").font(ImprovingFont.caption(12)).foregroundColor(AiRedesignPalette.textSecondary)
                }
                HStack(spacing: 6) {
                    Circle().fill(DetailSemanticColors.strainWarm).frame(width: 7.5, height: 7.5)
                    Text("Quemadas").font(ImprovingFont.caption(12)).foregroundColor(AiRedesignPalette.textSecondary)
                }
            }
        }
    }

    // MARK: - Embedded Range Control Bar (< [7d | 30d | 3M | 6M | 1A] 📅 >)

    private var rangeControlBar: some View {
        HStack(spacing: 6) {
            Button {
                guard windowPageOffset < 24 else { return }
                AppHaptics.selection()
                windowPageOffset += 1
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(windowPageOffset < 24 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted.opacity(0.35))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(AiRedesignPalette.nestedTile))
                    .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(windowPageOffset >= 24)

            HStack(spacing: 2) {
                ForEach(rangeOptions, id: \.self) { opt in
                    let active = selectedRange == opt
                    let compactLabel = opt.replacingOccurrences(of: " ", with: "")
                    Button {
                        AppHaptics.selection()
                        selectedRange = opt
                        windowPageOffset = 0
                    } label: {
                        Text(compactLabel)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium, design: .rounded))
                            .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(active ? AiRedesignPalette.card : Color.clear)
                                    .shadow(color: active ? AiRedesignPalette.cardShadow : .clear, radius: 3, y: 1)
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(active ? AiRedesignPalette.cardBorder : Color.clear, lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Capsule().fill(AiRedesignPalette.nestedTile))
            .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))

            CalendarAnchorButton(
                store: store,
                preferredTab: .nutrition,
                onDateSelected: { _ in
                    windowPageOffset = 0
                }
            ) {
                Image(systemName: "calendar")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(AiRedesignPalette.nestedTile))
                    .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
            }

            Button {
                if windowPageOffset > 0 {
                    AppHaptics.selection()
                    windowPageOffset -= 1
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(windowPageOffset > 0 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted.opacity(0.35))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(AiRedesignPalette.nestedTile))
                    .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(windowPageOffset == 0)
        }
    }

    // MARK: - Lower Section 1: Score Trend Analysis Table + 2-Column Resources

    private var scoreTrendAnalysisSection: some View {
        let periods = [3, 7, 14, 30, 90]
        return AiSurfaceCard(cornerRadius: 22) {
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Análisis de tendencias")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("Último dato el \(shortSelectedDateLabel)")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer(minLength: 4)
                    avgTotalTogglePill
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)

                HStack {
                    Text("Período").frame(width: 82, alignment: .leading)
                    Text("Variación")
                    Spacer()
                    Text("Tendencia").frame(width: 88, alignment: .trailing)
                }
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(AiRedesignPalette.textMuted)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

                Divider().background(AiRedesignPalette.divider).padding(.horizontal, 16)

                ForEach(Array(periods.enumerated()), id: \.offset) { idx, pDays in
                    let series = trailingScores(days: pDays)
                    let distinctLogged = distinctLoggedScoreDays(days: pDays)
                    let valid = series.compactMap { $0 }
                    let delta: Int? = {
                        guard distinctLogged >= 2, valid.count >= 2, let first = valid.first, let last = valid.last else { return nil }
                        return Int((last - first).rounded())
                    }()

                    HStack {
                        Text("\(pDays) días")
                            .font(ImprovingFont.body(14))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 82, alignment: .leading)

                        if let d = delta {
                            let col: Color = d == 0
                                ? AiRedesignPalette.textSecondary
                                : (d > 0 ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.hrCoral)
                            Text(d > 0 ? "+\(d)" : "\(d)")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(col)
                        } else {
                            Text("—")
                                .font(ImprovingFont.body(14))
                                .foregroundColor(AiRedesignPalette.textMuted)
                        }

                        Spacer()

                        if delta != nil {
                            let lineCol: Color = (delta ?? 0) >= 0 ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.hrCoral
                            TrendSparklineWithBand(
                                optionalPoints: series,
                                lineColor: lineCol,
                                fillUnder: false
                            )
                            .frame(width: 82, height: 22)
                        } else {
                            Capsule()
                                .fill(AiRedesignPalette.divider)
                                .frame(width: 72, height: 2)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    if idx < periods.count - 1 {
                        Divider().background(AiRedesignPalette.divider).padding(.horizontal, 16)
                    }
                }
            }
            .padding(.bottom, 6)
        }
    }

    private var resourcesGridSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recursos")
                .font(.system(size: 17.5, weight: .bold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textPrimary)
                .padding(.top, 2)

            HStack(alignment: .top, spacing: 12) {
                ForEach(resourceGuides) { g in
                    let iconBg = g.usesGreenAccent ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.bluePillBg
                    let iconFg = g.usesGreenAccent ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.bluePillFg

                    Button {
                        AppHaptics.selection()
                        activeResourceGuide = g
                    } label: {
                        AiSurfaceCard(cornerRadius: 20) {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: g.icon)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(iconFg)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(iconBg))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(g.shortTitle)
                                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                    Text(g.heroSubtitle)
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(iconFg)
                                }

                                Text(g.cardDescription)
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, minHeight: 148, alignment: .topLeading)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Lower Section 2: Weekly Macro History Grouped by Month

    private struct MacroWeekRow: Identifiable {
        let id: String
        let weekLabel: String
        let fat: Double
        let carbs: Double
        let protein: Double
    }

    private struct MacroMonthGroup: Identifiable {
        let id: String
        let monthTitle: String
        let weeks: [MacroWeekRow]
    }

    private var macroWeeklyHistorySection: some View {
        let groups = buildMonthlyWeeklyMacros(monthsBack: 3)
        let rangeSubtitle: String = {
            if let first = groups.last?.monthTitle, let last = groups.first?.monthTitle {
                return "\(first.split(separator: " ").first ?? "") – \(last)"
            }
            return shortSelectedDateLabel
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Historial de equilibrio macro")
                        .font(.system(size: 17.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text(rangeSubtitle)
                        .font(ImprovingFont.caption(12.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
                Spacer()
                avgTotalTogglePill
            }
            .padding(.top, 2)

            ForEach(groups) { group in
                AiSurfaceCard(cornerRadius: 20) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(group.monthTitle)
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 16)
                            .padding(.top, 14)
                            .padding(.bottom, 8)

                        HStack {
                            Text("Semana").font(ImprovingFont.caption(11.5)).foregroundColor(AiRedesignPalette.textMuted).frame(width: 78, alignment: .leading)
                            Text("Grasas").font(ImprovingFont.caption(11.5)).fontWeight(.semibold).foregroundColor(DetailSemanticColors.sleepBlue).frame(maxWidth: .infinity, alignment: .leading)
                            Text("Carbos").font(ImprovingFont.caption(11.5)).fontWeight(.semibold).foregroundColor(DetailSemanticColors.strainWarm).frame(maxWidth: .infinity, alignment: .leading)
                            Text("Proteína").font(ImprovingFont.caption(11.5)).fontWeight(.semibold).foregroundColor(DetailSemanticColors.hrCoral).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)

                        Divider().background(AiRedesignPalette.divider).padding(.horizontal, 16)

                        ForEach(Array(group.weeks.enumerated()), id: \.element.id) { idx, row in
                            HStack {
                                Text(row.weekLabel)
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .frame(width: 78, alignment: .leading)
                                Text(String(format: "%.1f", locale: AppFormatters.esLocale, row.fat))
                                    .font(ImprovingFont.cardTitle(14))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(String(format: "%.1f", locale: AppFormatters.esLocale, row.carbs))
                                    .font(ImprovingFont.cardTitle(14))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(String(format: "%.1f", locale: AppFormatters.esLocale, row.protein))
                                    .font(ImprovingFont.cardTitle(14))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)

                            if idx < group.weeks.count - 1 {
                                Divider().background(AiRedesignPalette.divider).padding(.horizontal, 16)
                            }
                        }
                    }
                    .padding(.bottom, 4)
                }
            }
        }
    }

    // MARK: - Lower Section 3: Net Energy Trend Analysis Table

    private var netEnergyTrendAnalysisSection: some View {
        let periods = [3, 7, 14, 30, 90]
        return AiSurfaceCard(cornerRadius: 22) {
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Análisis de tendencias")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("Último dato el \(shortSelectedDateLabel)")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer(minLength: 4)
                    avgTotalTogglePill
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)

                HStack {
                    Text("Período").frame(width: 82, alignment: .leading)
                    Text("Energía neta")
                    Spacer()
                    Text("Equilibrio")
                }
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(AiRedesignPalette.textMuted)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

                Divider().background(AiRedesignPalette.divider).padding(.horizontal, 16)

                ForEach(Array(periods.enumerated()), id: \.offset) { idx, pDays in
                    let optVal = aggregateNetEnergy(days: pDays, total: showTotalInsteadOfAvg)

                    HStack {
                        Text("\(pDays) días")
                            .font(ImprovingFont.body(14))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 82, alignment: .leading)

                        if let val = optVal {
                            let eq = netEnergyBalanceLabel(val)
                            Text(val > 0 ? "+\(val) kcal" : "\(val) kcal")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)

                            Spacer()

                            Text(eq.label)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundColor(eq.pillFg)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(eq.pillBg))
                        } else {
                            Text("—")
                                .font(ImprovingFont.cardTitle(14))
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Spacer()
                            Text("Sin registro")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textMuted)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    if idx < periods.count - 1 {
                        Divider().background(AiRedesignPalette.divider).padding(.horizontal, 16)
                    }
                }
            }
            .padding(.bottom, 6)
        }
    }

    // MARK: - Helpers

    private var avgTotalTogglePill: some View {
        HStack(spacing: 2) {
            Button {
                AppHaptics.selection()
                showTotalInsteadOfAvg = false
            } label: {
                Text("Prom.")
                    .font(.system(size: 11.5, weight: !showTotalInsteadOfAvg ? .bold : .medium, design: .rounded))
                    .foregroundColor(!showTotalInsteadOfAvg ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(
                        Group {
                            if !showTotalInsteadOfAvg {
                                AiLiquidGlassCapsule()
                            }
                        }
                    )
            }
            .buttonStyle(.plain)

            Button {
                AppHaptics.selection()
                showTotalInsteadOfAvg = true
            } label: {
                Text("Total")
                    .font(.system(size: 11.5, weight: showTotalInsteadOfAvg ? .bold : .medium, design: .rounded))
                    .foregroundColor(showTotalInsteadOfAvg ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(
                        Group {
                            if showTotalInsteadOfAvg {
                                AiLiquidGlassCapsule()
                            }
                        }
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(3)
        .background(Capsule().fill(AiRedesignPalette.nestedTile))
        .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
    }

    private func educationalCard(title: String, paragraphs: [String]) -> some View {
        AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                    Text(title)
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                }
                ForEach(paragraphs, id: \.self) { p in
                    Text(p)
                        .font(ImprovingFont.body(13))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .lineSpacing(2.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func xAxisLabels(from points: [DayNutritionPoint]) -> [String] {
        guard points.count >= 4 else { return points.map(\.shortLabel) }
        let idxs = [0, points.count / 3, (points.count * 2) / 3, points.count - 1]
        return idxs.map { points[$0].shortLabel }
    }

    private func trailingScores(days: Int) -> [Double?] {
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: store.selectedDate)
        return (0..<days).reversed().map { back -> Double? in
            guard let endDt = cal.date(byAdding: .day, value: -back, to: anchor) else { return nil }
            var maVals: [Double] = []
            maVals.reserveCapacity(7)
            for wBack in 0..<7 {
                guard let wDt = cal.date(byAdding: .day, value: -wBack, to: endDt) else { continue }
                let iso = store.isoFormatter.string(from: wDt)
                if let sc = store.nutritionScore(for: iso) {
                    maVals.append(Double(sc))
                }
            }
            guard !maVals.isEmpty else { return nil }
            return maVals.reduce(0, +) / Double(maVals.count)
        }
    }

    private func distinctLoggedScoreDays(days: Int) -> Int {
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: store.selectedDate)
        var count = 0
        for back in 0..<(days + 6) {
            guard let dt = cal.date(byAdding: .day, value: -back, to: anchor) else { continue }
            let iso = store.isoFormatter.string(from: dt)
            if store.nutritionScore(for: iso) != nil {
                count += 1
            }
        }
        return count
    }

    private func aggregateNetEnergy(days: Int, total: Bool) -> Int? {
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: store.selectedDate)
        var sum = 0
        var count = 0
        for back in 0..<days {
            guard let d = cal.date(byAdding: .day, value: -back, to: anchor) else { continue }
            let iso = store.isoFormatter.string(from: d)
            let dayNet = store.netEnergyKcal(for: iso)
            guard dayNet.consumed > 0 else { continue }
            sum += dayNet.net
            count += 1
        }
        guard count > 0 else { return nil }
        return total ? sum : Int((Double(sum) / Double(count)).rounded())
    }

    private func netEnergyBalanceLabel(_ net: Int) -> (label: String, icon: String, pillBg: Color, pillFg: Color) {
        if net < -150 {
            return ("Déficit", "arrow.down.circle.fill", AiRedesignPalette.coralPillBg, AiRedesignPalette.coralPillFg)
        }
        if net > 150 {
            return ("Superávit", "arrow.up.circle.fill", AiRedesignPalette.bluePillBg, AiRedesignPalette.bluePillFg)
        }
        return ("Equilibrio", "equal.circle.fill", AiRedesignPalette.emeraldPillBg, AiRedesignPalette.emeraldPillFg)
    }

    private func buildMonthlyWeeklyMacros(monthsBack: Int) -> [MacroMonthGroup] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let anchor = cal.startOfDay(for: store.selectedDate)

        let monthFmt = AppFormatters.shortMonthYearEs
        let weekFmt = AppFormatters.dMMM

        let weekday = cal.component(.weekday, from: anchor)
        let daysFromMonday = (weekday + 5) % 7
        let currentMonday = cal.date(byAdding: .day, value: -daysFromMonday, to: anchor) ?? anchor

        var grouped: [String: (title: String, orderDate: Date, rows: [MacroWeekRow])] = [:]
        for wBack in 0..<(monthsBack * 4) {
            guard let monday = cal.date(byAdding: .day, value: -(wBack * 7), to: currentMonday) else { continue }
            var fatSum = 0.0
            var carbsSum = 0.0
            var protSum = 0.0
            var loggedDays = 0
            for dOff in 0..<7 {
                guard let day = cal.date(byAdding: .day, value: dOff, to: monday), day <= anchor else { continue }
                let iso = store.isoFormatter.string(from: day)
                let t = store.nutritionDayTotals(for: iso)
                guard t.kcal > 0 || t.fatG > 0 || t.carbsG > 0 || t.proteinG > 0 else { continue }
                fatSum += t.fatG
                carbsSum += t.carbsG
                protSum += t.proteinG
                loggedDays += 1
            }
            let divisor = showTotalInsteadOfAvg ? 1.0 : Double(max(loggedDays, 1))
            let row = MacroWeekRow(
                id: store.isoFormatter.string(from: monday),
                weekLabel: weekFmt.string(from: monday).replacingOccurrences(of: ".", with: ""),
                fat: fatSum / divisor,
                carbs: carbsSum / divisor,
                protein: protSum / divisor
            )
            let mKey = monthFmt.string(from: monday).replacingOccurrences(of: ".", with: "")
            if var existing = grouped[mKey] {
                existing.rows.append(row)
                grouped[mKey] = existing
            } else {
                grouped[mKey] = (mKey, monday, [row])
            }
        }

        return grouped.values
            .sorted { $0.orderDate > $1.orderDate }
            .map { MacroMonthGroup(id: $0.title, monthTitle: $0.title, weeks: $0.rows) }
    }

    private func buildAiInsight(
        todayTotals: (kcal: Int, fatG: Double, carbsG: Double, proteinG: Double, score: Int?, mealCount: Int),
        todayNet: (net: Int, consumed: Int, burned: Int)
    ) -> MetricFloatingAiInsight {
        let goals = store.effectiveNutritionGoals
        switch activeTab {
        case .score:
            if let s = todayTotals.score {
                let pill = s >= 78 ? "Calidad nutricional sólida" : (s >= 55 ? "Puntuación aceptable" : "La puntuación bajó")
                let msg = "Tu puntuación de nutrición hoy es \(s)/100 con \(todayTotals.mealCount) evento(s). Prioriza proteína magra, verduras y cereales integrales para impulsarla hacia 80+."
                return MetricFloatingAiInsight(shortPillText: pill, expandedHeadline: "PUNTUACIÓN DE NUTRICIÓN", shortExpandedMessage: msg, expandedMessage: msg, structureIndex: 0, variationSeed: 1)
            }
            let msg = "Todavía no has registrado comidas en esta fecha. Registra tu primer plato para calcular tu puntuación real."
            return MetricFloatingAiInsight(shortPillText: "Sin comidas hoy", expandedHeadline: "PUNTUACIÓN DE NUTRICIÓN", shortExpandedMessage: msg, expandedMessage: msg, structureIndex: 0, variationSeed: 1)

        case .macroBalance:
            let pPct = Double(goals.proteinG) > 0 ? todayTotals.proteinG / Double(goals.proteinG) : 0
            let pill = todayTotals.mealCount == 0 ? "Sin macros registrados" : (pPct < 0.45 ? "Proteína muy baja" : (pPct >= 0.85 ? "Objetivo proteico en ruta" : "Equilibrio en progreso"))
            let msg = String(format: "Hoy llevas %.1f g de grasas, %.1f g de carbos y %.1f g de proteína frente a tu meta de %d g de proteína.", locale: AppFormatters.esLocale, todayTotals.fatG, todayTotals.carbsG, todayTotals.proteinG, goals.proteinG)
            return MetricFloatingAiInsight(shortPillText: pill, expandedHeadline: "EQUILIBRIO MACRO", shortExpandedMessage: msg, expandedMessage: msg, structureIndex: 1, variationSeed: 2)

        case .netEnergy:
            let eq = netEnergyBalanceLabel(todayNet.net)
            let pill = "\(eq.label): \(todayNet.net) kcal"
            let msg = "Has consumido \(todayNet.consumed) kcal frente a \(todayNet.burned) kcal quemadas estimadas (metabolismo basal + energía activa), dejando un balance neto de \(todayNet.net) kcal."
            return MetricFloatingAiInsight(shortPillText: pill, expandedHeadline: "ENERGÍA NETA", shortExpandedMessage: msg, expandedMessage: msg, structureIndex: 2, variationSeed: 3)
        }
    }
}
