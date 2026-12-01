import SwiftUI
import WidgetKit

struct ImprovingWatchEntry: TimelineEntry {
    let date: Date
    let snapshot: ImprovingWatchSnapshot?
}

struct ImprovingWatchTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> ImprovingWatchEntry {
        ImprovingWatchEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (ImprovingWatchEntry) -> Void) {
        let snap = WatchSnapshotStore.load() ?? (context.isPreview ? .placeholder : nil)
        completion(ImprovingWatchEntry(date: Date(), snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ImprovingWatchEntry>) -> Void) {
        let now = Date()
        let snap = WatchSnapshotStore.load()
        let entry = ImprovingWatchEntry(date: now, snapshot: snap)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

private enum ComplicationColors {
    static let green = Color(red: 0.18, green: 0.85, blue: 0.46)
    static let amber = Color(red: 0.96, green: 0.65, blue: 0.18)
    static let red = Color(red: 0.95, green: 0.30, blue: 0.35)
    static let sleep = Color(red: 0.47, green: 0.56, blue: 0.99)
    static let energy = Color(red: 0.18, green: 0.82, blue: 0.72)

    static func recovery(_ pct: Int?) -> Color {
        guard let v = pct else { return .secondary }
        if v >= 67 { return green }
        if v >= 34 { return amber }
        return red
    }
}

/// Static WidgetKit-safe circular progress ring (never uses `@State` animations that freeze at 0 in WidgetKit!).
private struct StaticComplicationRing: View {
    let value: Int?
    let label: String
    let tint: Color
    let diameter: CGFloat
    var lineWidth: CGFloat = 4.0

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var strokeColor: Color {
        renderingMode == .fullColor ? tint : .primary
    }

    private var progress: Double {
        guard let v = value else { return 0 }
        return min(max(Double(v) / 100.0, 0), 1)
    }

    var body: some View {
        VStack(spacing: 1) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.22), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(strokeColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value.map { "\($0)" } ?? "—")
                    .font(.system(size: diameter * 0.34, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: diameter, height: diameter)
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - 1. Improving Rings & Recovery Complication (Circular / Corner / Rectangular / Inline)

struct ImprovingWatchRingsWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    private var freshSnap: ImprovingWatchSnapshot? {
        guard let s = entry.snapshot, !s.isStale(now: entry.date) else { return nil }
        return s
    }

    var body: some View {
        let rec = freshSnap?.recoveryPct
        let str = freshSnap?.strainPct
        let slp = freshSnap?.sleepPct
        let recTint = ComplicationColors.recovery(rec)

        switch family {
        case .accessoryRectangular:
            HStack(spacing: 8) {
                StaticComplicationRing(value: str, label: "Esf", tint: ComplicationColors.amber, diameter: 34, lineWidth: 3.8)
                StaticComplicationRing(value: rec, label: "Rec", tint: recTint, diameter: 38, lineWidth: 4.2)
                StaticComplicationRing(value: slp, label: "Sue", tint: ComplicationColors.sleep, diameter: 34, lineWidth: 3.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .containerBackground(.black, for: .widget)

        case .accessoryCorner:
            Text(rec.map { "\($0)%" } ?? "—")
                .widgetCurvesContent()
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(recTint)
                .monospacedDigit()
                .widgetLabel {
                    Gauge(value: Double(rec ?? 0), in: 0...100) {
                        Text("Rec")
                    }
                    .tint(recTint)
                }
                .containerBackground(.black, for: .widget)

        case .accessoryInline:
            let recTxt = rec.map { "\($0)%" } ?? "—"
            let strTxt = str.map { "\($0)%" } ?? "—"
            let slpTxt = slp.map { "\($0)%" } ?? "—"
            Text("Rec \(recTxt) · Esf \(strTxt) · Sue \(slpTxt)")
                .containerBackground(.black, for: .widget)

        default:
            StaticComplicationRing(value: rec, label: "", tint: recTint, diameter: 42, lineWidth: 4.5)
                .containerBackground(.black, for: .widget)
        }
    }
}

struct ImprovingWatchRingsWidget: Widget {
    let kind: String = "ImprovingWatchRingsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingWatchRingsWidgetView(entry: entry)
        }
        .configurationDisplayName("Anillos Improving")
        .description("Recuperación, Esfuerzo y Sueño sobre 100.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - 2. Energy Bank & Stress Complication

struct ImprovingWatchEnergyWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    private var freshSnap: ImprovingWatchSnapshot? {
        guard let s = entry.snapshot, !s.isStale(now: entry.date) else { return nil }
        return s
    }

    var body: some View {
        let energy = freshSnap?.energyPct
        let stress = freshSnap?.stressScore

        switch family {
        case .accessoryCorner:
            Text(energy.map { "\($0)%" } ?? "—")
                .widgetCurvesContent()
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(ComplicationColors.energy)
                .monospacedDigit()
                .widgetLabel {
                    Gauge(value: Double(energy ?? 0), in: 0...100) {
                        Text("Energía")
                    }
                    .tint(ComplicationColors.energy)
                }
                .containerBackground(.black, for: .widget)

        case .accessoryInline:
            let enTxt = energy.map { "\($0)%" } ?? "—"
            let stTxt = stress.map { "\($0)" } ?? "—"
            Text("Energía \(enTxt) · Estrés \(stTxt)")
                .containerBackground(.black, for: .widget)

        default:
            StaticComplicationRing(value: energy, label: "", tint: ComplicationColors.energy, diameter: 42, lineWidth: 4.5)
                .containerBackground(.black, for: .widget)
        }
    }
}

struct ImprovingWatchEnergyWidget: Widget {
    let kind: String = "ImprovingWatchEnergyWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingWatchEnergyWidgetView(entry: entry)
        }
        .configurationDisplayName("Energía Improving")
        .description("Batería corporal 0–100% y Estrés.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

// MARK: - 3. Effort / Strain Complication

struct ImprovingWatchStrainWidgetView: View {
    let entry: ImprovingWatchEntry
    @Environment(\.widgetFamily) private var family

    private var freshSnap: ImprovingWatchSnapshot? {
        guard let s = entry.snapshot, !s.isStale(now: entry.date) else { return nil }
        return s
    }

    var body: some View {
        let strain = freshSnap?.strainPct

        switch family {
        case .accessoryCorner:
            Text(strain.map { "\($0)%" } ?? "—")
                .widgetCurvesContent()
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(ComplicationColors.amber)
                .monospacedDigit()
                .widgetLabel {
                    Gauge(value: Double(min(strain ?? 0, 100)), in: 0...100) {
                        Text("Esf")
                    }
                    .tint(ComplicationColors.amber)
                }
                .containerBackground(.black, for: .widget)

        case .accessoryInline:
            let strTxt = strain.map { "\($0)%" } ?? "—"
            if let lo = freshSnap?.optimalStrainLowPct, let hi = freshSnap?.optimalStrainHighPct {
                Text("Esfuerzo \(strTxt) · Obj \(lo)–\(hi)%")
                    .containerBackground(.black, for: .widget)
            } else {
                Text("Esfuerzo \(strTxt)")
                    .containerBackground(.black, for: .widget)
            }

        default:
            StaticComplicationRing(value: strain, label: "", tint: ComplicationColors.amber, diameter: 42, lineWidth: 4.5)
                .containerBackground(.black, for: .widget)
        }
    }
}

struct ImprovingWatchStrainWidget: Widget {
    let kind: String = "ImprovingWatchStrainWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ImprovingWatchTimelineProvider()) { entry in
            ImprovingWatchStrainWidgetView(entry: entry)
        }
        .configurationDisplayName("Esfuerzo Improving")
        .description("Esfuerzo diario sobre 100% y objetivo.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

@main
struct ImprovingWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        ImprovingWatchRingsWidget()
        ImprovingWatchEnergyWidget()
        ImprovingWatchStrainWidget()
    }
}
