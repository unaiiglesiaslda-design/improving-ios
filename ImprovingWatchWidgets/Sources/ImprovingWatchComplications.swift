import SwiftUI
import WidgetKit

// MARK: - Shared Timeline Entry & Provider

struct ImprovingWatchEntry: TimelineEntry {
    let date: Date
    let snapshot: ImprovingWatchSnapshot?
    let isPreview: Bool

    var freshSnapshot: ImprovingWatchSnapshot? {
        guard let s = snapshot else { return nil }
        if isPreview { return s }
        return s.isStale(now: date) ? nil : s
    }
}

struct ImprovingWatchTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> ImprovingWatchEntry {
        ImprovingWatchEntry(date: Date(), snapshot: .placeholder, isPreview: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (ImprovingWatchEntry) -> Void) {
        let loaded = WatchSnapshotStore.load()
        if context.isPreview {
            completion(ImprovingWatchEntry(date: Date(), snapshot: loaded ?? .placeholder, isPreview: true))
        } else {
            completion(ImprovingWatchEntry(date: Date(), snapshot: loaded, isPreview: false))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ImprovingWatchEntry>) -> Void) {
        let now = Date()
        let cal = Calendar.current
        let nextMidnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now.addingTimeInterval(3600 * 12)
        let snap = WatchSnapshotStore.load()
        let entry = ImprovingWatchEntry(date: now, snapshot: snap, isPreview: false)
        let midnightEntry = ImprovingWatchEntry(date: nextMidnight, snapshot: snap, isPreview: false)
        let nextRefresh = cal.date(byAdding: .minute, value: 60, to: now) ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: [entry, midnightEntry], policy: .after(nextRefresh)))
    }
}

// MARK: - 1. Abrir Improving (Photo 1 top — Improving Brand Launcher)

struct ImprovingOpenAppWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryCorner:
                ImprovingBrandEmblemView()
                    .widgetLabel {
                        Text("Improving")
                    }
            case .accessoryInline:
                Text("Abrir Improving")
            default:
                ImprovingBrandEmblemView()
            }
        }
        .widgetURL(URL(string: "improvingwatch://home"))
        .watchComplicationBackground(rectangular: false)
    }
}

struct ImprovingOpenAppWidget: Widget {
    let kind: String = "ImprovingOpenAppWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingOpenAppWidgetView(entry: entry)
        }
        .configurationDisplayName("Abrir Improving")
        .description("Acceso instantáneo a Improving en tu Apple Watch.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 2. Sueño (Photo 1 bottom)

struct ImprovingSleepWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let sleep = entry.freshSnapshot?.sleepPct

        Group {
            switch family {
            case .accessoryCorner:
                Text(sleep.map { "\($0)" } ?? "—")
                    .widgetCurvesContent()
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(WatchWidgetPalette.sleepStart)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: Double(min(max(sleep ?? 0, 0), 100)), in: 0...100) {
                            Text("Sueño")
                        }
                        .tint(LinearGradient(colors: [WatchWidgetPalette.sleepStart, WatchWidgetPalette.sleepEnd], startPoint: .leading, endPoint: .trailing))
                    }
            case .accessoryInline:
                let dur = entry.freshSnapshot?.sleepDurationText ?? "--"
                Text(sleep.map { "Sueño \($0)% · \(dur)" } ?? "Sueño —")
            default:
                LuminousRingGauge(
                    value: sleep,
                    colors: [WatchWidgetPalette.sleepStart, WatchWidgetPalette.sleepMid, WatchWidgetPalette.sleepEnd],
                    trackColor: WatchWidgetPalette.sleepEnd
                )
            }
        }
        .widgetURL(URL(string: "improvingwatch://sleep"))
        .watchComplicationBackground(rectangular: false)
    }
}

struct ImprovingSleepWidget: Widget {
    let kind: String = "ImprovingSleepWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingSleepWidgetView(entry: entry)
        }
        .configurationDisplayName("Sueño")
        .description("Puntuación de sueño sobre 100.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 3. Esfuerzo (Photo 2 top — preserves kind "ImprovingWatchStrainWidget")

struct ImprovingWatchStrainWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snap = entry.freshSnapshot
        let strain = snap?.strainPct

        Group {
            switch family {
            case .accessoryCorner:
                Text(strain.map { "\($0)" } ?? "—")
                    .widgetCurvesContent()
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(WatchWidgetPalette.effortMid)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: Double(min(max(strain ?? 0, 0), 100)), in: 0...100) {
                            Text("Esf")
                        }
                        .tint(LinearGradient(colors: [WatchWidgetPalette.effortStart, WatchWidgetPalette.effortMid, WatchWidgetPalette.effortEnd], startPoint: .leading, endPoint: .trailing))
                    }
            case .accessoryInline:
                let strTxt = strain.map { "\($0)%" } ?? "—"
                if let lo = snap?.optimalStrainLowPct, let hi = snap?.optimalStrainHighPct {
                    Text("Esfuerzo \(strTxt) · Obj \(lo)–\(hi)%")
                } else {
                    Text("Esfuerzo \(strTxt)")
                }
            default:
                LuminousRingGauge(
                    value: strain,
                    colors: [WatchWidgetPalette.effortStart, WatchWidgetPalette.effortMid, WatchWidgetPalette.effortEnd],
                    trackColor: WatchWidgetPalette.effortMid,
                    targetLowPct: snap?.optimalStrainLowPct,
                    targetHighPct: snap?.optimalStrainHighPct
                )
            }
        }
        .widgetURL(URL(string: "improvingwatch://effort"))
        .watchComplicationBackground(rectangular: false)
    }
}

struct ImprovingWatchStrainWidget: Widget {
    let kind: String = "ImprovingWatchStrainWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingWatchStrainWidgetView(entry: entry)
        }
        .configurationDisplayName("Esfuerzo")
        .description("Esfuerzo diario con marcas de rango óptimo.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 4. Recuperación (Photo 2 bottom)

struct ImprovingRecoveryWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let rec = entry.freshSnapshot?.recoveryPct
        let tint = WatchWidgetPalette.recoveryPrimary(for: rec)

        Group {
            switch family {
            case .accessoryCorner:
                Text(rec.map { "\($0)" } ?? "—")
                    .widgetCurvesContent()
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(tint)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: Double(min(max(rec ?? 0, 0), 100)), in: 0...100) {
                            Text("Rec")
                        }
                        .tint(tint)
                    }
            case .accessoryInline:
                Text(rec.map { "Recuperación \($0)%" } ?? "Recuperación —")
            default:
                LuminousRingGauge(
                    value: rec,
                    colors: WatchWidgetPalette.recoveryColors(for: rec),
                    trackColor: tint
                )
            }
        }
        .widgetURL(URL(string: "improvingwatch://recovery"))
        .watchComplicationBackground(rectangular: false)
    }
}

struct ImprovingRecoveryWidget: Widget {
    let kind: String = "ImprovingRecoveryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingRecoveryWidgetView(entry: entry)
        }
        .configurationDisplayName("Recuperación")
        .description("Nivel diario de recuperación fisiológica.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 5. Estrés Circular Gauge (Photo 3 top)

struct ImprovingStressWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let stress = entry.freshSnapshot?.stressScore
        let tint = WatchWidgetPalette.stressColor(for: stress)

        Group {
            switch family {
            case .accessoryCorner:
                Text(stress.map { "\($0)" } ?? "—")
                    .widgetCurvesContent()
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(tint)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: Double(min(max(stress ?? 0, 0), 100)), in: 0...100) {
                            Text("Estrés")
                        }
                        .tint(LinearGradient(colors: [WatchWidgetPalette.stressTeal, WatchWidgetPalette.stressYellow, WatchWidgetPalette.stressCoral], startPoint: .leading, endPoint: .trailing))
                    }
            case .accessoryInline:
                Text(stress.map { "Estrés \($0)/100" } ?? "Estrés —")
            default:
                SegmentedRadialGauge(
                    value: stress,
                    isStressSpectrum: true
                )
            }
        }
        .widgetURL(URL(string: "improvingwatch://stress"))
        .watchComplicationBackground(rectangular: false)
    }
}

struct ImprovingStressWidget: Widget {
    let kind: String = "ImprovingStressWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingStressWidgetView(entry: entry)
        }
        .configurationDisplayName("Estrés")
        .description("Medidor segmentado de estrés fisiológico (0–100).")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 6. Reservas de energía Circular (Photo 3 bottom — preserves kind "ImprovingWatchEnergyWidget")

struct ImprovingWatchEnergyWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let energy = entry.freshSnapshot?.energyPct
        let stress = entry.freshSnapshot?.stressScore
        let tint = WatchWidgetPalette.energyColor(for: energy)
        let frac = Double(min(max(energy ?? 0, 0), 100)) / 100.0

        Group {
            switch family {
            case .accessoryCorner:
                Text(energy.map { "\($0)" } ?? "—")
                    .widgetCurvesContent()
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(tint)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: Double(min(max(energy ?? 0, 0), 100)), in: 0...100) {
                            Text("Energía")
                        }
                        .tint(tint)
                    }
            case .accessoryInline:
                let enTxt = energy.map { "\($0)%" } ?? "—"
                let stTxt = stress.map { "\($0)" } ?? "—"
                Text("Energía \(enTxt) · Estrés \(stTxt)")
            default:
                OpenBottomArcRing(
                    valueText: energy.map { "\($0)" } ?? "—",
                    progress: frac,
                    strokeColor: tint,
                    trackColors: [WatchWidgetPalette.energyLow, WatchWidgetPalette.energyMid, WatchWidgetPalette.energyHigh]
                ) {
                    MiniBatteryGlyph(levelFrac: frac, color: .white)
                }
            }
        }
        .widgetURL(URL(string: "improvingwatch://energy"))
        .watchComplicationBackground(rectangular: false)
    }
}

struct ImprovingWatchEnergyWidget: Widget {
    let kind: String = "ImprovingWatchEnergyWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingWatchEnergyWidgetView(entry: entry)
        }
        .configurationDisplayName("Reservas de energía")
        .description("Batería corporal 0–100% con indicador de carga.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 7. Resumen diario (Photo 7 — preserves kind "ImprovingWatchRingsWidget")

struct ImprovingWatchRingsWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snap = entry.freshSnapshot
        let rec = snap?.recoveryPct
        let str = snap?.strainPct
        let slp = snap?.sleepPct
        let recTint = WatchWidgetPalette.recoveryPrimary(for: rec)

        Group {
            switch family {
            case .accessoryRectangular:
                HStack(spacing: 4) {
                    summaryRingColumn(
                        value: str,
                        label: "Esfuerzo",
                        colors: [WatchWidgetPalette.effortStart, WatchWidgetPalette.effortMid, WatchWidgetPalette.effortEnd],
                        track: WatchWidgetPalette.effortMid,
                        targetLo: snap?.optimalStrainLowPct,
                        targetHi: snap?.optimalStrainHighPct
                    )

                    Rectangle()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 0.8, height: 34)

                    summaryRingColumn(
                        value: rec,
                        label: "Recup.",
                        colors: WatchWidgetPalette.recoveryColors(for: rec),
                        track: recTint
                    )

                    Rectangle()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 0.8, height: 34)

                    summaryRingColumn(
                        value: slp,
                        label: "Sueño",
                        colors: [WatchWidgetPalette.sleepStart, WatchWidgetPalette.sleepMid, WatchWidgetPalette.sleepEnd],
                        track: WatchWidgetPalette.sleepEnd
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 5)
                .padding(.vertical, 3)

            case .accessoryCorner:
                Text(rec.map { "\($0)%" } ?? "—")
                    .widgetCurvesContent()
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(recTint)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: Double(min(max(rec ?? 0, 0), 100)), in: 0...100) {
                            Text("Rec")
                        }
                        .tint(recTint)
                    }

            case .accessoryInline:
                let recTxt = rec.map { "\($0)%" } ?? "—"
                let strTxt = str.map { "\($0)%" } ?? "—"
                let slpTxt = slp.map { "\($0)%" } ?? "—"
                Text("Esf \(strTxt) · Rec \(recTxt) · Sue \(slpTxt)")

            default:
                LuminousRingGauge(
                    value: rec,
                    colors: WatchWidgetPalette.recoveryColors(for: rec),
                    trackColor: recTint
                )
            }
        }
        .widgetURL(URL(string: "improvingwatch://home"))
        .watchComplicationBackground(rectangular: family == .accessoryRectangular)
    }

    private func summaryRingColumn(
        value: Int?,
        label: String,
        colors: [Color],
        track: Color,
        targetLo: Int? = nil,
        targetHi: Int? = nil
    ) -> some View {
        VStack(spacing: 3) {
            LuminousRingGauge(
                value: value,
                colors: colors,
                trackColor: track,
                targetLowPct: targetLo,
                targetHighPct: targetHi,
                lineWidth: 4.4,
                fontSize: 13.5,
                showInnerGlow: true,
                useSystemPlateWhenAccented: false
            )
            .frame(width: 40, height: 40)

            Text(label)
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.92))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ImprovingWatchRingsWidget: Widget {
    let kind: String = "ImprovingWatchRingsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingWatchRingsWidgetView(entry: entry)
        }
        .configurationDisplayName("Resumen diario")
        .description("Esfuerzo, Recuperación y Sueño en una sola vista.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - 8. Smart Alarm Complication (Preserved & deep-linked to Alarma)

struct ImprovingWatchAlarmWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var alarmConfig: WatchSmartAlarmConfig? {
        entry.snapshot?.smartAlarm
    }

    private var armedState: WatchSmartAlarmArmedState? {
        WatchSmartAlarmArmedState.load()
    }

    private var isArmed: Bool {
        armedState?.isCurrentlyValid(for: alarmConfig, now: entry.date) == true
    }

    private static func hhmm(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    var body: some View {
        let cfg = alarmConfig
        let armed = armedState
        let effectiveEnabled = (cfg?.enabled == true) || isArmed
        let tint: Color = isArmed
            ? WatchWidgetPalette.recoveryGreen
            : (effectiveEnabled ? WatchWidgetPalette.sleepStart : .secondary)
        let targetText: String = {
            if let t = armed?.targetWakeDate, isArmed { return Self.hhmm(t) }
            return effectiveEnabled ? (cfg?.targetTimeText ?? "--:--") : "Off"
        }()
        let rangeText: String = {
            if isArmed, let t = armed?.targetWakeDate {
                if let ws = armed?.windowStartDate, t.timeIntervalSince(ws) >= 60 {
                    return "\(Self.hhmm(ws))–\(Self.hhmm(t))"
                }
                return Self.hhmm(t)
            }
            return effectiveEnabled ? (cfg?.windowRangeText ?? "--:--") : "Desactivada"
        }()

        Group {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: isArmed ? "alarm.waves.left.and.right" : "alarm")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(tint)
                            .widgetAccentable()
                        Text(isArmed ? "Alarma armada" : (effectiveEnabled ? "Armar en Watch" : "Alarma"))
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundColor(tint)
                            .lineLimit(1)
                            .widgetAccentable()
                    }
                    Text(rangeText)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(effectiveEnabled ? (cfg?.mode.title ?? "Sueño ligero") : "Toca para configurar")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundColor(.white.opacity(0.65))
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)

            case .accessoryCorner:
                Text(targetText)
                    .widgetCurvesContent()
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(tint)
                    .monospacedDigit()
                    .widgetAccentable()
                    .widgetLabel {
                        Text(isArmed ? "Armada" : "Alarma")
                    }

            case .accessoryInline:
                Text(isArmed ? "⏰ \(rangeText) ✓" : (effectiveEnabled ? "⏰ \(rangeText)" : "⏰ Alarma Off"))

            default:
                ZStack {
                    if renderingMode == .fullColor {
                        Circle().fill(WatchWidgetPalette.medallionDark)
                    } else {
                        AccessoryWidgetBackground()
                    }
                    VStack(spacing: 1) {
                        Image(systemName: isArmed ? "alarm.waves.left.and.right" : "alarm")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(renderingMode == .fullColor ? tint : (effectiveEnabled ? .white : .white.opacity(0.5)))
                            .widgetAccentable()
                        Text(targetText)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                    }
                }
            }
        }
        .widgetURL(URL(string: "improvingwatch://alarm"))
        .watchComplicationBackground(rectangular: family == .accessoryRectangular)
    }
}

struct ImprovingWatchAlarmWidget: Widget {
    let kind: String = "ImprovingWatchAlarmWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingWatchAlarmWidgetView(entry: entry)
        }
        .configurationDisplayName("Alarma Inteligente")
        .description("Hora objetivo, ventana de sueño ligero y estado armado.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - Root WidgetBundle (Nested sub-bundles for SwiftUI WidgetBundleBuilder safety)

struct ImprovingWatchSummaryAndAlarmBundle: WidgetBundle {
    var body: some Widget {
        ImprovingWatchRingsWidget()
        ImprovingWatchAlarmWidget()
    }
}

@main
struct ImprovingWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        ImprovingOpenAppWidget()
        ImprovingSleepWidget()
        ImprovingWatchStrainWidget()
        ImprovingRecoveryWidget()
        ImprovingStressWidget()
        ImprovingWatchEnergyWidget()
        ImprovingWatchSummaryAndAlarmBundle().body
        ImprovingWatchMacroWidgetsBundle().body
        ImprovingWatchRectWidgetsBundle().body
    }
}
