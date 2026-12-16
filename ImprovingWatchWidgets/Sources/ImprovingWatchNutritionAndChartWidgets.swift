import SwiftUI
import WidgetKit

// MARK: - Nutrition Snapshot Helpers

private struct ResolvedWidgetMacros {
    let consumedKcal: Int
    let goalKcal: Int
    let weeklyKcal7d: [Int]
    let fatG: Int
    let fatGoalG: Int
    let carbsG: Int
    let carbsGoalG: Int
    let proteinG: Int
    let proteinGoalG: Int
    let score: Int?
    let hasData: Bool

    static func from(_ snap: ImprovingWatchSnapshot?) -> ResolvedWidgetMacros {
        guard let snap, !snap.isStale() else {
            return ResolvedWidgetMacros(
                consumedKcal: 0, goalKcal: max(snap?.caloriesGoal ?? 0, 0), weeklyKcal7d: [0, 0, 0, 0, 0, 0, 0],
                fatG: 0, fatGoalG: 0, carbsG: 0, carbsGoalG: 0, proteinG: 0, proteinGoalG: 0,
                score: nil, hasData: false
            )
        }
        if let n = snap.nutrition {
            return ResolvedWidgetMacros(
                consumedKcal: n.consumedKcal,
                goalKcal: max(n.goalKcal, 500),
                weeklyKcal7d: n.weeklyKcal7d,
                fatG: n.fatG,
                fatGoalG: max(n.fatGoalG, 20),
                carbsG: n.carbsG,
                carbsGoalG: max(n.carbsGoalG, 40),
                proteinG: n.proteinG,
                proteinGoalG: max(n.proteinGoalG, 40),
                score: n.score,
                hasData: true
            )
        }
        guard snap.caloriesToday > 0 else {
            return ResolvedWidgetMacros(
                consumedKcal: 0,
                goalKcal: max(snap.caloriesGoal, 0),
                weeklyKcal7d: [0, 0, 0, 0, 0, 0, 0],
                fatG: 0, fatGoalG: 0, carbsG: 0, carbsGoalG: 0, proteinG: 0, proteinGoalG: 0,
                score: nil,
                hasData: false
            )
        }
        return ResolvedWidgetMacros(
            consumedKcal: snap.caloriesToday,
            goalKcal: max(snap.caloriesGoal, 500),
            weeklyKcal7d: [0, 0, 0, 0, 0, 0, snap.caloriesToday],
            fatG: 0, fatGoalG: 70, carbsG: 0, carbsGoalG: 210, proteinG: 0, proteinGoalG: 150,
            score: nil,
            hasData: true
        )
    }

    var kcalProgress: Double { Double(consumedKcal) / Double(max(goalKcal, 1)) }
    var fatProgress: Double { Double(fatG) / Double(max(fatGoalG, 1)) }
    var carbsProgress: Double { Double(carbsG) / Double(max(carbsGoalG, 1)) }
    var proteinProgress: Double { Double(proteinG) / Double(max(proteinGoalG, 1)) }

    var kcalPct: Int { min(max(Int((kcalProgress * 100.0).rounded()), 0), 999) }
}

// MARK: - 9. Calorías Circular (Photo 4 top)

struct ImprovingCaloriesWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let m = ResolvedWidgetMacros.from(entry.freshSnapshot)
        let pctText = m.hasData ? "\(min(m.kcalPct, 100))" : "—"

        Group {
            switch family {
            case .accessoryCorner:
                Text(m.hasData ? WatchWidgetPalette.compactNumber(m.consumedKcal) : "—")
                    .widgetCurvesContent()
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(WatchWidgetPalette.caloriesPurple)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: min(max(m.kcalProgress, 0), 1), in: 0...1) {
                            Text("kcal")
                        }
                        .tint(WatchWidgetPalette.caloriesPurple)
                    }
            case .accessoryInline:
                Text(m.hasData ? "Calorías \(m.consumedKcal)/\(m.goalKcal) kcal" : "Calorías —")
            default:
                OpenBottomArcRing(
                    valueText: pctText,
                    progress: m.kcalProgress,
                    strokeColor: WatchWidgetPalette.caloriesPurple
                ) {
                    MacroAppleIcon(color: WatchWidgetPalette.caloriesPurple, size: 11)
                }
            }
        }
        .widgetURL(URL(string: "improvingwatch://nutrition"))
        .watchComplicationBackground(rectangular: false)
    }
}

struct ImprovingCaloriesWidget: Widget {
    let kind: String = "ImprovingCaloriesWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingCaloriesWidgetView(entry: entry)
        }
        .configurationDisplayName("Calorías")
        .description("Progreso diario de calorías consumidas.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 10. Grasas Circular (Photo 4 bottom)

struct ImprovingFatWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let m = ResolvedWidgetMacros.from(entry.freshSnapshot)
        let txt = m.hasData ? "\(m.fatG)" : "—"

        Group {
            switch family {
            case .accessoryCorner:
                Text(m.hasData ? "\(m.fatG)g" : "—")
                    .widgetCurvesContent()
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(WatchWidgetPalette.fatBlue)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: min(max(m.fatProgress, 0), 1), in: 0...1) {
                            Text("Grasas")
                        }
                        .tint(WatchWidgetPalette.fatBlue)
                    }
            case .accessoryInline:
                Text(m.hasData ? "Grasas \(m.fatG)/\(m.fatGoalG)g" : "Grasas —")
            default:
                OpenBottomArcRing(
                    valueText: txt,
                    progress: m.fatProgress,
                    strokeColor: WatchWidgetPalette.fatBlue
                ) {
                    MacroOilBottleIcon(color: WatchWidgetPalette.fatBlue, size: 11)
                }
            }
        }
        .widgetURL(URL(string: "improvingwatch://nutrition"))
        .watchComplicationBackground(rectangular: false)
    }
}

struct ImprovingFatWidget: Widget {
    let kind: String = "ImprovingFatWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingFatWidgetView(entry: entry)
        }
        .configurationDisplayName("Grasas")
        .description("Progreso diario de grasas en gramos.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 11. Carbohidratos Circular (Photo 5 top)

struct ImprovingCarbsWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let m = ResolvedWidgetMacros.from(entry.freshSnapshot)
        let txt = m.hasData ? "\(m.carbsG)" : "—"

        Group {
            switch family {
            case .accessoryCorner:
                Text(m.hasData ? "\(m.carbsG)g" : "—")
                    .widgetCurvesContent()
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(WatchWidgetPalette.carbsOrange)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: min(max(m.carbsProgress, 0), 1), in: 0...1) {
                            Text("Carbos")
                        }
                        .tint(WatchWidgetPalette.carbsOrange)
                    }
            case .accessoryInline:
                Text(m.hasData ? "Carbos \(m.carbsG)/\(m.carbsGoalG)g" : "Carbos —")
            default:
                OpenBottomArcRing(
                    valueText: txt,
                    progress: m.carbsProgress,
                    strokeColor: WatchWidgetPalette.carbsOrange
                ) {
                    MacroWheatIcon(color: WatchWidgetPalette.carbsOrange, size: 11)
                }
            }
        }
        .widgetURL(URL(string: "improvingwatch://nutrition"))
        .watchComplicationBackground(rectangular: false)
    }
}

struct ImprovingCarbsWidget: Widget {
    let kind: String = "ImprovingCarbsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingCarbsWidgetView(entry: entry)
        }
        .configurationDisplayName("Carbohidratos")
        .description("Progreso diario de carbohidratos en gramos.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 12. Proteínas Circular (Photo 5 bottom / Photo 6 top)

struct ImprovingProteinWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let m = ResolvedWidgetMacros.from(entry.freshSnapshot)
        let txt = m.hasData ? "\(m.proteinG)" : "—"

        Group {
            switch family {
            case .accessoryCorner:
                Text(m.hasData ? "\(m.proteinG)g" : "—")
                    .widgetCurvesContent()
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(WatchWidgetPalette.proteinPink)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: min(max(m.proteinProgress, 0), 1), in: 0...1) {
                            Text("Prot")
                        }
                        .tint(WatchWidgetPalette.proteinPink)
                    }
            case .accessoryInline:
                Text(m.hasData ? "Proteínas \(m.proteinG)/\(m.proteinGoalG)g" : "Proteínas —")
            default:
                OpenBottomArcRing(
                    valueText: txt,
                    progress: m.proteinProgress,
                    strokeColor: WatchWidgetPalette.proteinPink
                ) {
                    MacroDrumstickIcon(color: WatchWidgetPalette.proteinPink, size: 11)
                }
            }
        }
        .widgetURL(URL(string: "improvingwatch://nutrition"))
        .watchComplicationBackground(rectangular: false)
    }
}

struct ImprovingProteinWidget: Widget {
    let kind: String = "ImprovingProteinWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingProteinWidgetView(entry: entry)
        }
        .configurationDisplayName("Proteínas")
        .description("Progreso diario de proteínas en gramos.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 13. Nutrición Circular Segmented Gauge (Photo 6 bottom)

struct ImprovingNutritionScoreWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let m = ResolvedWidgetMacros.from(entry.freshSnapshot)
        let locked = m.hasData && m.score == nil

        Group {
            switch family {
            case .accessoryCorner:
                Text(m.score.map { "\($0)" } ?? "—")
                    .widgetCurvesContent()
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(WatchWidgetPalette.nutritionPeriwinkle)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: Double(min(max(m.score ?? 0, 0), 100)), in: 0...100) {
                            Text("Nutr")
                        }
                        .tint(LinearGradient(colors: [WatchWidgetPalette.nutritionPink, WatchWidgetPalette.nutritionPeriwinkle], startPoint: .leading, endPoint: .trailing))
                    }
            case .accessoryInline:
                Text(m.score.map { "Nutrición \($0)/100" } ?? "Nutrición bloqueada")
            default:
                SegmentedRadialGauge(
                    value: m.score,
                    isStressSpectrum: false,
                    isLocked: locked
                )
            }
        }
        .widgetURL(URL(string: "improvingwatch://nutrition"))
        .watchComplicationBackground(rectangular: false)
    }
}

struct ImprovingNutritionScoreWidget: Widget {
    let kind: String = "ImprovingNutritionScoreWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingNutritionScoreWidgetView(entry: entry)
        }
        .configurationDisplayName("Nutrición")
        .description("Puntuación diaria de calidad nutricional (0–100).")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 14. Estrés / 6 horas (Photo 8)

struct ImprovingStress6hWidget: Widget {
    let kind: String = "ImprovingStress6hWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            let snap = entry.freshSnapshot
            RectangularTimelineChartView(
                points: snap?.stressCurve24h ?? [],
                currentValue: snap?.stressScore,
                isEnergyMode: false,
                windowHours: 6,
                referenceDate: entry.date
            )
            .widgetURL(URL(string: "improvingwatch://stress"))
            .watchComplicationBackground(rectangular: true)
        }
        .configurationDisplayName("Estrés / 6 horas")
        .description("Curva continua de estrés de las últimas 6 horas.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - 15. Estrés / todo el día (Photo 9)

struct ImprovingStressAllDayWidget: Widget {
    let kind: String = "ImprovingStressAllDayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            let snap = entry.freshSnapshot
            RectangularTimelineChartView(
                points: snap?.stressCurve24h ?? [],
                currentValue: snap?.stressScore,
                isEnergyMode: false,
                windowHours: 24,
                referenceDate: entry.date
            )
            .widgetURL(URL(string: "improvingwatch://stress"))
            .watchComplicationBackground(rectangular: true)
        }
        .configurationDisplayName("Estrés / todo el día")
        .description("Curva fisiológica de estrés de todo el día.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - 16. Reservas de energía / todo el día (Photo 10)

struct ImprovingEnergyAllDayWidget: Widget {
    let kind: String = "ImprovingEnergyAllDayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            let snap = entry.freshSnapshot
            let sleepEv = snap?.stressEvents24h?.first(where: { $0.kind == "sleep" })
            RectangularTimelineChartView(
                points: snap?.energyCurve24h ?? [],
                currentValue: snap?.energyPct,
                isEnergyMode: true,
                windowHours: 24,
                sleepEvent: sleepEv,
                rechargeSpans: snap?.energyRechargeSpans ?? [],
                referenceDate: entry.date
            )
            .widgetURL(URL(string: "improvingwatch://energy"))
            .watchComplicationBackground(rectangular: true)
        }
        .configurationDisplayName("Reservas de energía / todo el día")
        .description("Evolución de tu batería corporal durante todo el día.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - 17. Reservas de energía / 6 horas (Photo 11)

struct ImprovingEnergy6hWidget: Widget {
    let kind: String = "ImprovingEnergy6hWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            let snap = entry.freshSnapshot
            RectangularTimelineChartView(
                points: snap?.energyCurve24h ?? [],
                currentValue: snap?.energyPct,
                isEnergyMode: true,
                windowHours: 6,
                rechargeSpans: snap?.energyRechargeSpans ?? [],
                referenceDate: entry.date
            )
            .widgetURL(URL(string: "improvingwatch://energy"))
            .watchComplicationBackground(rectangular: true)
        }
        .configurationDisplayName("Reservas de energía / 6 horas")
        .description("Evolución de energía en las últimas 6 horas.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - 18. Resumen de calorías (Photo 12)

struct ImprovingCaloriesSummaryWidget: Widget {
    let kind: String = "ImprovingCaloriesSummaryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            let m = ResolvedWidgetMacros.from(entry.freshSnapshot)
            RectangularWeeklyCaloriesBarView(
                weeklyKcal7d: m.weeklyKcal7d,
                consumedToday: m.consumedKcal,
                goalKcal: m.goalKcal,
                hasData: m.hasData
            )
            .widgetURL(URL(string: "improvingwatch://nutrition"))
            .watchComplicationBackground(rectangular: true)
        }
        .configurationDisplayName("Resumen de calorías")
        .description("Ingesta semanal de calorías frente a tu objetivo diario.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - 19. Resumen de Macronutrientes — Lista (Photo 13)

struct ImprovingMacrosListWidget: Widget {
    let kind: String = "ImprovingMacrosListWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            let m = ResolvedWidgetMacros.from(entry.freshSnapshot)
            VStack(spacing: 4.5) {
                macroListRow(
                    progress: m.fatProgress,
                    color: WatchWidgetPalette.fatBlue,
                    title: "Grasas",
                    rightText: m.hasData ? WatchWidgetPalette.macroDeltaText(consumed: m.fatG, goal: m.fatGoalG) : "—"
                )
                macroListRow(
                    progress: m.carbsProgress,
                    color: WatchWidgetPalette.carbsOrange,
                    title: "Carbos",
                    rightText: m.hasData ? WatchWidgetPalette.macroDeltaText(consumed: m.carbsG, goal: m.carbsGoalG) : "—"
                )
                macroListRow(
                    progress: m.proteinProgress,
                    color: WatchWidgetPalette.proteinPink,
                    title: "Proteína",
                    rightText: m.hasData ? WatchWidgetPalette.macroDeltaText(consumed: m.proteinG, goal: m.proteinGoalG) : "—"
                )
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .widgetURL(URL(string: "improvingwatch://nutrition"))
            .watchComplicationBackground(rectangular: true)
        }
        .configurationDisplayName("Resumen de Macronutrientes")
        .description("Grasas, carbohidratos y proteínas restantes del día.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }

    private func macroListRow(progress: Double, color: Color, title: String, rightText: String) -> some View {
        HStack(spacing: 6) {
            MiniMacroRing(progress: progress, color: color)
            Text(title)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.68))
                .lineLimit(1)
            Spacer(minLength: 2)
            Text(rightText)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)
                .lineLimit(1)
        }
    }
}

// MARK: - 20. Resumen de Nutrición & Macronutrientes (Photo 14)

struct ImprovingNutritionMacrosWidget: Widget {
    let kind: String = "ImprovingNutritionMacrosWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            let m = ResolvedWidgetMacros.from(entry.freshSnapshot)
            let locked = m.hasData && m.score == nil
            HStack(spacing: 8) {
                SegmentedRadialGauge(
                    value: m.score,
                    isStressSpectrum: false,
                    isLocked: locked,
                    bottomStatusLabel: locked ? nil : WatchWidgetPalette.nutritionQualityWord(for: m.score),
                    tickCount: 24,
                    fontSize: 15,
                    useSystemPlateWhenAccented: false
                )
                .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        MacroOilBottleIcon(color: WatchWidgetPalette.fatBlue, size: 11)
                        Text(m.hasData ? WatchWidgetPalette.macroDeltaText(consumed: m.fatG, goal: m.fatGoalG) : "—")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                    HStack(spacing: 5) {
                        MacroWheatIcon(color: WatchWidgetPalette.carbsOrange, size: 11)
                        Text(m.hasData ? WatchWidgetPalette.macroDeltaText(consumed: m.carbsG, goal: m.carbsGoalG) : "—")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                    HStack(spacing: 5) {
                        MacroDrumstickIcon(color: WatchWidgetPalette.proteinPink, size: 11)
                        Text(m.hasData ? WatchWidgetPalette.macroDeltaText(consumed: m.proteinG, goal: m.proteinGoalG) : "—")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .widgetURL(URL(string: "improvingwatch://nutrition"))
            .watchComplicationBackground(rectangular: true)
        }
        .configurationDisplayName("Resumen de Nutrición & Macronutrientes")
        .description("Puntuación nutricional junto a tus macronutrientes diarios.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - 21. Resumen de Macronutrientes — 3 Anillos (Photo 15)

struct ImprovingMacrosRingsWidget: Widget {
    let kind: String = "ImprovingMacrosRingsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            let m = ResolvedWidgetMacros.from(entry.freshSnapshot)
            HStack(spacing: 6) {
                OpenBottomArcRing(
                    valueText: m.hasData ? "\(m.fatG)" : "—",
                    progress: m.fatProgress,
                    strokeColor: WatchWidgetPalette.fatBlue,
                    lineWidth: 4.3,
                    fontSize: 13.5,
                    useSystemPlateWhenAccented: false
                ) {
                    MacroOilBottleIcon(color: WatchWidgetPalette.fatBlue, size: 10.5)
                }

                OpenBottomArcRing(
                    valueText: m.hasData ? "\(m.carbsG)" : "—",
                    progress: m.carbsProgress,
                    strokeColor: WatchWidgetPalette.carbsOrange,
                    lineWidth: 4.3,
                    fontSize: 13.5,
                    useSystemPlateWhenAccented: false
                ) {
                    MacroWheatIcon(color: WatchWidgetPalette.carbsOrange, size: 10.5)
                }

                OpenBottomArcRing(
                    valueText: m.hasData ? "\(m.proteinG)" : "—",
                    progress: m.proteinProgress,
                    strokeColor: WatchWidgetPalette.proteinPink,
                    lineWidth: 4.3,
                    fontSize: 13.5,
                    useSystemPlateWhenAccented: false
                ) {
                    MacroDrumstickIcon(color: WatchWidgetPalette.proteinPink, size: 10.5)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .widgetURL(URL(string: "improvingwatch://nutrition"))
            .watchComplicationBackground(rectangular: true)
        }
        .configurationDisplayName("Anillos de Macronutrientes")
        .description("Grasas, carbohidratos y proteínas en tres anillos.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - Sub-Bundles

struct ImprovingWatchMacroWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ImprovingCaloriesWidget()
        ImprovingFatWidget()
        ImprovingCarbsWidget()
        ImprovingProteinWidget()
        ImprovingNutritionScoreWidget()
    }
}

struct ImprovingWatchRectWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ImprovingStress6hWidget()
        ImprovingStressAllDayWidget()
        ImprovingEnergyAllDayWidget()
        ImprovingEnergy6hWidget()
        ImprovingCaloriesSummaryWidget()
        ImprovingMacrosListWidget()
        ImprovingNutritionMacrosWidget()
        ImprovingMacrosRingsWidget()
    }
}
