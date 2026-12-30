import SwiftUI
import PhotosUI
import PDFKit
import UniformTypeIdentifiers
import UIKit

// MARK: - P2. Dedicated Body Composition & Blood Pressure History Detail Screen (Glossy Liquid Glass)

struct BodyCompositionDetailScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let kind: BodyCompositionMetricKind
    let onBack: () -> Void

    @State private var selectedRange: String = "30 d"
    @State private var windowOffset: Int = 0
    @State private var showManualScaleSheet: Bool = false

    private let ranges = ["30 d", "3 M", "6 M", "1 A"]

    private func spanDays(for range: String) -> Int {
        switch range {
        case "30 d": return 30
        case "3 M": return 90
        case "6 M": return 180
        default: return 365
        }
    }

    private var harmonizedAccent: Color {
        switch kind {
        case .weight: return DetailSemanticColors.sleepBlue
        case .bodyFat: return DetailSemanticColors.strainWarm
        case .leanMass: return DetailSemanticColors.recoveryGreen
        case .bloodPressure: return DetailSemanticColors.hrCoral
        }
    }

    var body: some View {
        let _ = colorScheme
        let span = spanDays(for: selectedRange)
        let series = store.bodyMetricSeries(for: kind, spanDays: span, windowPageOffset: windowOffset)
        let entries = store.bodyMetricHistoryEntries(for: kind, limit: 30)
        let realVals = series.realPoints
        let avgVal: Double? = realVals.isEmpty ? nil : (realVals.reduce(0, +) / Double(realVals.count))
        let minVal: Double? = realVals.min()
        let maxVal: Double? = realVals.max()
        let deltaVal: Double? = {
            guard realVals.count >= 2, let first = realVals.first, let last = realVals.last else { return nil }
            return last - first
        }()
        let accent = harmonizedAccent

        let latestText: String = {
            switch kind {
            case .weight:
                return store.latestBodyWeightKg.map { String(format: "%.1f kg", locale: Locale(identifier: "es_ES"), $0) } ?? "--"
            case .bodyFat:
                return store.latestBodyFatPct.map { String(format: "%.1f %%", locale: Locale(identifier: "es_ES"), $0) } ?? "--"
            case .leanMass:
                return store.latestLeanMassKg.map { String(format: "%.1f kg", locale: Locale(identifier: "es_ES"), $0) } ?? "--"
            case .bloodPressure:
                return store.latestBloodPressure.map { "\($0.sys)/\($0.dia) mmHg" } ?? "--"
            }
        }()

        VStack(spacing: 0) {
            // Custom Glossy Top Bar (`✕` | Title | `+`)
            HStack {
                AiCircleIconButton(
                    systemName: "xmark",
                    size: 40,
                    iconSize: 14,
                    foreground: AiRedesignPalette.textPrimary,
                    action: onBack
                )
                Spacer()
                Text(kind.rawValue)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                Spacer()
                AiCircleIconButton(
                    systemName: "plus",
                    size: 40,
                    iconSize: 15,
                    foreground: AiRedesignPalette.textPrimary,
                    action: {
                        AppHaptics.selection()
                        showManualScaleSheet = true
                    }
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    // 4-Segment Glossy Capsule Range Selector (`30 d | 3 M | 6 M | 1 A`)
                    HStack(spacing: 3) {
                        ForEach(ranges, id: \.self) { r in
                            let active = selectedRange == r
                            Button {
                                AppHaptics.selection()
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                    selectedRange = r
                                    windowOffset = 0
                                }
                            } label: {
                                Text(r)
                                    .font(.system(size: 12.5, weight: active ? .bold : .medium, design: .rounded))
                                    .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8.5)
                                    .background(
                                        Group {
                                            if active {
                                                AiLiquidGlassCapsule()
                                            }
                                        }
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(Capsule(style: .continuous).fill(AiRedesignPalette.trackFill))
                    .overlay(Capsule(style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))

                    // Hero Value, Paginated Glossy Line Chart & 3-Column Stat Pocket Card
                    AiSurfaceCard(cornerRadius: 24, ambientTint: accent) {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("ÚLTIMA LECTURA")
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .tracking(0.6)
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                    Text(latestText)
                                        .font(.system(size: 32, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(latestText == "--" ? AiRedesignPalette.textMuted : AiRedesignPalette.textPrimary)
                                }
                                Spacer(minLength: 6)
                                if let delta = deltaVal {
                                    let fmt = String(format: "%+.1f %@", locale: Locale(identifier: "es_ES"), delta, kind.unit)
                                    Text(fmt)
                                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.bluePillFg)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 5.5)
                                        .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                                        .overlay(Capsule().strokeBorder(AiRedesignPalette.bluePillFg.opacity(0.24), lineWidth: 0.7))
                                }
                            }

                            HStack {
                                Button {
                                    if series.canStepBackward {
                                        AppHaptics.selection()
                                        windowOffset += 1
                                    }
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(series.canStepBackward ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted.opacity(0.32))
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                                .disabled(!series.canStepBackward)

                                Spacer()

                                Text(series.windowRangeLabel)
                                    .font(ImprovingFont.caption(12.5))
                                    .foregroundColor(AiRedesignPalette.textSecondary)

                                Spacer()

                                Button {
                                    if series.canStepForward {
                                        AppHaptics.selection()
                                        windowOffset = max(0, windowOffset - 1)
                                    }
                                } label: {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(series.canStepForward ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted.opacity(0.32))
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                                .disabled(!series.canStepForward)
                            }

                            if realVals.count >= 2 {
                                BodyMetricGlossyLineChart(
                                    optionalPoints: series.values,
                                    lineColor: accent
                                )
                                .frame(height: 144)
                            } else {
                                AiGlassInsetTile(cornerRadius: 14) {
                                    Text("Registra al menos 2 mediciones en esta ventana para dibujar la curva de tendencia.")
                                        .font(ImprovingFont.body(13))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity, minHeight: 84)
                                        .padding(.horizontal, 14)
                                }
                            }

                            HStack(spacing: 10) {
                                statChip("Media", val: avgVal.map { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) } ?? "--")
                                statChip("Mínimo", val: minVal.map { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) } ?? "--")
                                statChip("Máximo", val: maxVal.map { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) } ?? "--")
                            }
                        }
                        .padding(16)
                    }

                    // Description Info Banner Card
                    AiSurfaceCard(cornerRadius: 20) {
                        HStack(alignment: .center, spacing: 12) {
                            AiGlassIconBadge(systemName: kind.systemIcon, tint: accent, size: 38, iconSize: 16)
                            Text(kind.explanation)
                                .font(ImprovingFont.body(13))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineSpacing(2.5)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                    }

                    // Full-Width Glossy Emerald CTA
                    Button {
                        AppHaptics.selection()
                        showManualScaleSheet = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 15, weight: .bold))
                            Text("Añadir medición manual")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.activeGreen))
                    }
                    .buttonStyle(.plain)

                    // Recorded History Card with Recessed Glass Rows
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Mediciones registradas")
                                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(.bottom, 2)

                            if entries.isEmpty {
                                AiGlassInsetTile(cornerRadius: 14) {
                                    Text("Todavía no hay registros para \(kind.rawValue.lowercased()). Pulsa «Añadir medición manual» o sincroniza tu báscula en Apple Salud.")
                                        .font(ImprovingFont.body(13))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .padding(14)
                                }
                            } else {
                                VStack(spacing: 8) {
                                    ForEach(Array(entries.enumerated()), id: \.offset) { _, item in
                                        AiGlassInsetTile(cornerRadius: 14) {
                                            HStack {
                                                Text(item.dateIso)
                                                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                                    .monospacedDigit()
                                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                                Spacer()
                                                VStack(alignment: .trailing, spacing: 1) {
                                                    Text(item.primary)
                                                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                                        .monospacedDigit()
                                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                                    if let sec = item.secondary {
                                                        Text(sec)
                                                            .font(ImprovingFont.caption(11))
                                                            .foregroundColor(AiRedesignPalette.textMuted)
                                                    }
                                                }
                                            }
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 12)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(16)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 140)
            }
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showManualScaleSheet) {
            ManualScaleLoggerSheet(store: store, onClose: { showManualScaleSheet = false })
        }
    }

    private func statChip(_ label: String, val: String) -> some View {
        AiGlassInsetTile(cornerRadius: 14) {
            VStack(spacing: 3) {
                Text(label)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                Text(val)
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
        }
    }
}

/// Crisp minimalist line chart with dashed grid, right Y-axis labels, and luminous data nodes (Mockups 9 & 10).
private struct BodyMetricGlossyLineChart: View {
    let optionalPoints: [Double?]
    let lineColor: Color

    var body: some View {
        let indexed: [(idx: Int, val: Double)] = optionalPoints.enumerated().compactMap { idx, v in
            guard let v else { return nil }
            return (idx, v)
        }
        let realVals = indexed.map(\.val)
        let rawMin = realVals.min() ?? 0
        let rawMax = realVals.max() ?? 1
        let pad = max((rawMax - rawMin) * 0.25, 0.2)
        let lo = rawMin - pad
        let hi = rawMax + pad
        let mid = (lo + hi) * 0.5
        let span = max(hi - lo, 0.2)
        let dark = AiRedesignPalette.isDark

        HStack(spacing: 8) {
            Canvas { ctx, sz in
                let w = max(sz.width, 1)
                let h = max(sz.height, 1)
                let topY: CGFloat = 12
                let botY: CGFloat = h - 12
                let plotH = max(botY - topY, 1)

                // Dashed horizontal guides (top, mid, bottom)
                for frac in [0.0, 0.5, 1.0] {
                    let y = topY + plotH * CGFloat(frac)
                    var guide = Path()
                    guide.move(to: CGPoint(x: 0, y: y))
                    guide.addLine(to: CGPoint(x: w, y: y))
                    ctx.stroke(
                        guide,
                        with: .color(AiRedesignPalette.divider),
                        style: StrokeStyle(lineWidth: 0.9, dash: [3, 4])
                    )
                }

                guard indexed.count >= 2 else { return }
                let firstIdx = indexed.first!.idx
                let lastIdx = indexed.last!.idx
                let idxSpan = max(lastIdx - firstIdx, 1)
                let leftPad: CGFloat = 8
                let rightPad: CGFloat = 8
                let plotW = max(w - leftPad - rightPad, 1)

                let coords: [CGPoint] = indexed.map { pt in
                    let x = leftPad + CGFloat(pt.idx - firstIdx) / CGFloat(idxSpan) * plotW
                    let norm = CGFloat((pt.val - lo) / span)
                    let y = botY - norm * plotH
                    return CGPoint(x: x, y: y)
                }

                // Soft gradient area under line
                var area = Path()
                area.move(to: CGPoint(x: coords.first!.x, y: botY))
                for p in coords { area.addLine(to: p) }
                area.addLine(to: CGPoint(x: coords.last!.x, y: botY))
                area.closeSubpath()
                ctx.fill(
                    area,
                    with: .linearGradient(
                        Gradient(colors: [lineColor.opacity(dark ? 0.22 : 0.14), Color.clear]),
                        startPoint: CGPoint(x: 0, y: topY),
                        endPoint: CGPoint(x: 0, y: botY)
                    )
                )

                // Smooth line path
                var line = Path()
                line.move(to: coords[0])
                for p in coords.dropFirst() { line.addLine(to: p) }
                ctx.stroke(
                    line,
                    with: .color(lineColor),
                    style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
                )

                // Crisp circular nodes on recorded measurements (sparse or recent)
                let nodePts = coords.count <= 14 ? coords : [coords.first!, coords.last!]
                for (i, p) in nodePts.enumerated() {
                    let isLast = (i == nodePts.count - 1)
                    let r: CGFloat = isLast ? 4.8 : 3.6
                    if isLast {
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)),
                            with: .color(lineColor.opacity(dark ? 0.28 : 0.18))
                        )
                    }
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                        with: .color(lineColor)
                    )
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                        with: .color(AiRedesignPalette.card),
                        lineWidth: 1.4
                    )
                }
            }

            VStack(alignment: .trailing) {
                Text(String(format: "%.1f", locale: Locale(identifier: "es_ES"), hi))
                Spacer()
                Text(String(format: "%.1f", locale: Locale(identifier: "es_ES"), mid))
                Spacer()
                Text(String(format: "%.1f", locale: Locale(identifier: "es_ES"), lo))
            }
            .font(ImprovingFont.caption(10.5))
            .monospacedDigit()
            .foregroundColor(AiRedesignPalette.textMuted)
            .padding(.vertical, 6)
        }
    }
}

// MARK: - N6A. Manual Scale & Blood Pressure Logger Sheet (Glossy Liquid Glass)

struct ManualScaleLoggerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var date: Date = Date()
    @State private var weightText: String = ""
    @State private var fatText: String = ""
    @State private var leanText: String = ""
    @State private var sysText: String = ""
    @State private var diaText: String = ""

    private func parseDbl(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
    }

    var body: some View {
        let _ = colorScheme
        VStack(spacing: 0) {
            ZStack {
                Text("Registrar báscula")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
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
                    AiSurfaceCard(cornerRadius: 22, ambientTint: DetailSemanticColors.sleepBlue) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("BÁSCULA Y COMPOSICIÓN CORPORAL")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(DetailSemanticColors.sleepBlue)

                            AiGlassInsetTile(cornerRadius: 13) {
                                DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: [.date])
                                    .font(ImprovingFont.body(14))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .tint(DetailSemanticColors.recoveryGreen)
                                    .environment(\.locale, Locale(identifier: "es_ES"))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                            }

                            rowField("Peso corporal (kg)", placeholder: "Ej: 71,4", text: $weightText, decimal: true)
                            rowField("Grasa corporal (%)", placeholder: "Opcional · Ej: 14,5", text: $fatText, decimal: true)
                            rowField("Masa magra (kg)", placeholder: "Auto si pones peso + grasa", text: $leanText, decimal: true)
                        }
                        .padding(16)
                    }

                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("TENSIÓN ARTERIAL (OPCIONAL)")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(DetailSemanticColors.hrCoral)

                            HStack(spacing: 10) {
                                rowField("Sistólica", placeholder: "118", text: $sysText, decimal: false)
                                rowField("Diastólica", placeholder: "76", text: $diaText, decimal: false)
                            }
                        }
                        .padding(16)
                    }

                    Button {
                        let w = parseDbl(weightText)
                        let f = parseDbl(fatText)
                        let l = parseDbl(leanText)
                        let s = Int(sysText.trimmingCharacters(in: .whitespaces))
                        let d = Int(diaText.trimmingCharacters(in: .whitespaces))
                        guard w != nil || f != nil || l != nil || (s != nil && d != nil) else { return }
                        store.logManualScaleReading(
                            date: date,
                            weightKg: w,
                            bodyFatPct: f,
                            leanMassKg: l,
                            systolicBp: s,
                            diastolicBp: d
                        )
                        AppHaptics.success()
                        onClose()
                    } label: {
                        Text("Guardar medición")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.activeGreen))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onAppear {
            if let w = store.latestBodyWeightKg {
                weightText = String(format: "%.1f", w)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func rowField(_ label: String, placeholder: String, text: Binding<String>, decimal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(ImprovingFont.caption(12))
                .foregroundColor(AiRedesignPalette.textSecondary)
            AiGlassInsetTile(cornerRadius: 13) {
                TextField(placeholder, text: text)
                    .keyboardType(decimal ? .decimalPad : .numberPad)
                    .keyboardDoneToolbar()
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
            }
        }
    }
}

// MARK: - N6B. Blood Test / Lab Report AI Scanner Sheet (Mockups 1 & 2 — Glossy Liquid Glass)

struct LabReportScannerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var showPdfImporter: Bool = false
    @State private var pageImages: [UIImage] = []
    @State private var pageJpegs: [Data] = []
    @State private var extractedPdfText: String = ""
    @State private var selectedSourceName: String = ""

    @State private var isAnalyzing: Bool = false
    @State private var errorMsg: String? = nil
    @State private var draftReport: LabReportRecord? = nil

    // Quick manual biomarker fields
    @State private var manualName: String = ""
    @State private var manualValue: String = ""
    @State private var manualUnit: String = "ng/mL"
    @State private var manualStatus: LabBiomarkerStatus = .normal

    var body: some View {
        let _ = colorScheme
        VStack(spacing: 0) {
            // Custom Glossy Top Bar (`Analítica de sangre IA` + right `Cerrar` capsule)
            ZStack {
                Text(store.isAIEnabled ? "Analítica de sangre IA" : "Analítica de sangre")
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
                    // 1. Upload Photo or PDF Glossy Card
                    AiSurfaceCard(cornerRadius: 24, ambientTint: DetailSemanticColors.recoveryGreen) {
                        VStack(alignment: .leading, spacing: 13) {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.text.viewfinder")
                                    .font(.system(size: 15.5, weight: .bold))
                                    .foregroundColor(DetailSemanticColors.recoveryGreen)
                                Text(store.isAIEnabled ? "LECTOR DE ANALÍTICAS IA" : "IMPORTAR PDF DE ANALÍTICA (LOCAL)")
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .tracking(0.6)
                                    .foregroundColor(DetailSemanticColors.recoveryGreen)
                            }

                            Text(
                                store.isAIEnabled
                                    ? "Sube una foto o el PDF de tu analítica de sangre para extraer Vitamina D, Ferritina, Glucosa, HbA1c, Colesterol, TSH, Testosterona y rangos óptimos."
                                    : "Importa un PDF con texto seleccionable de tu analítica para extraer valores en local, o añádelos manualmente abajo."
                            )
                            .font(ImprovingFont.body(13))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineSpacing(2.5)
                            .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 10) {
                                if store.isAIEnabled {
                                    PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                                        AiGlassInsetTile(cornerRadius: 15) {
                                            HStack(spacing: 7) {
                                                Image(systemName: "photo.on.rectangle")
                                                    .font(.system(size: 13.5, weight: .semibold))
                                                Text("Foto analítica")
                                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                            }
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 12.5)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    AppHaptics.selection()
                                    showPdfImporter = true
                                } label: {
                                    AiGlassInsetTile(cornerRadius: 15) {
                                        HStack(spacing: 7) {
                                            Image(systemName: "doc.richtext")
                                                .font(.system(size: 13.5, weight: .semibold))
                                            Text("Importar PDF")
                                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        }
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12.5)
                                    }
                                }
                                .buttonStyle(.plain)
                            }

                            if !selectedSourceName.isEmpty {
                                AiGlassInsetTile(cornerRadius: 13, borderAccent: DetailSemanticColors.recoveryGreen) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                                        Text(selectedSourceName)
                                            .font(ImprovingFont.caption(12.5))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                }
                            }

                            if let firstImg = pageImages.first {
                                Image(uiImage: firstImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 140)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(AiRedesignPalette.glassRimGradient(), lineWidth: 0.8)
                                    )
                            }

                            let canRunExtraction = store.isAIEnabled
                                ? (!pageJpegs.isEmpty || !extractedPdfText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                : !extractedPdfText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

                            Button {
                                AppHaptics.lightImpact()
                                runLabExtraction()
                            } label: {
                                HStack(spacing: 8) {
                                    if isAnalyzing {
                                        ProgressView().tint(AiRedesignPalette.primaryAccentOnSolid)
                                        Text(store.isAIEnabled ? "Extrayendo biomarcadores…" : "Leyendo PDF en local…")
                                    } else {
                                        Image(systemName: store.isAIEnabled ? "sparkles" : "doc.text.magnifyingglass")
                                            .font(.system(size: 14, weight: .bold))
                                        Text(store.isAIEnabled ? "Analizar analítica con IA" : "Extraer biomarcadores del PDF")
                                    }
                                }
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.primaryAccent))
                            }
                            .buttonStyle(.plain)
                            .disabled(isAnalyzing || !canRunExtraction)
                            .opacity((isAnalyzing || !canRunExtraction) ? 0.56 : 1.0)

                            if let err = errorMsg {
                                Text(err)
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(DetailSemanticColors.strainWarm)
                            }

                            Text(AppDistributionChannel.medicalDisclaimerShort)
                                .font(.system(size: 10.5, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 2)
                        }
                        .padding(16)
                    }

                    // 2. Extracted Draft Review & Save
                    if let rep = draftReport {
                        AiSurfaceCard(cornerRadius: 22, ambientTint: DetailSemanticColors.recoveryGreen) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(rep.title)
                                            .font(.system(size: 16, weight: .bold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        Text("\(rep.dateIso) · \(rep.biomarkers.count) biomarcadores · \(rep.sourceLabel)")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                    }
                                    Spacer()
                                }

                                if !rep.summary.isEmpty {
                                    Text(rep.summary)
                                        .font(ImprovingFont.body(13))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }

                                ForEach(rep.biomarkers) { item in
                                    LabBiomarkerBarRow(item: item)
                                }

                                Button {
                                    store.saveLabReport(rep)
                                    AppHaptics.success()
                                    onClose()
                                } label: {
                                    Text("Guardar analítica en Biología (\(rep.biomarkers.count) marcadores)")
                                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                        .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.activeGreen))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(16)
                        }
                    }

                    // 3. Quick Manual Biomarker Entry Glossy Card
                    AiSurfaceCard(cornerRadius: 24) {
                        VStack(alignment: .leading, spacing: 11) {
                            Text("AÑADIR BIOMARCADOR MANUAL")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textSecondary)

                            AiGlassInsetTile(cornerRadius: 14) {
                                TextField("Ej: Vitamina D, Ferritina, Glucosa, TSH…", text: $manualName)
                                    .font(ImprovingFont.body(14))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 12)
                            }

                            HStack(spacing: 8) {
                                AiGlassInsetTile(cornerRadius: 14) {
                                    TextField("Valor", text: $manualValue)
                                        .keyboardType(.decimalPad)
                                        .keyboardDoneToolbar()
                                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 11.5)
                                }

                                AiGlassInsetTile(cornerRadius: 14) {
                                    TextField("Unidad", text: $manualUnit)
                                        .font(ImprovingFont.body(14))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 11.5)
                                }
                                .frame(width: 96)

                                AiGlassInsetTile(cornerRadius: 14) {
                                    Picker("Estado", selection: $manualStatus) {
                                        ForEach(LabBiomarkerStatus.allCases, id: \.self) { st in
                                            Text(st.rawValue).tag(st)
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(AiRedesignPalette.primaryAccent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                }
                            }

                            Button {
                                let cleanName = manualName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !cleanName.isEmpty,
                                      let val = Double(manualValue.replacingOccurrences(of: ",", with: ".")) else { return }
                                let item = LabBiomarkerItem(
                                    id: UUID().uuidString,
                                    name: cleanName,
                                    value: val,
                                    unit: manualUnit.trimmingCharacters(in: .whitespacesAndNewlines),
                                    refMin: nil,
                                    refMax: nil,
                                    optimalMin: nil,
                                    optimalMax: nil,
                                    status: manualStatus,
                                    category: "Manual"
                                )
                                store.addManualBiomarker(item)
                                manualName = ""
                                manualValue = ""
                                AppHaptics.success()
                                onClose()
                            } label: {
                                Text("Guardar biomarcador manual")
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.activeGreen))
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 2)
                        }
                        .padding(16)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task {
                guard let raw = try? await item.loadTransferable(type: Data.self) else { return }
                let prepared: (UIImage, Data)? = await Task.detached(priority: .userInitiated) {
                    guard let img = UIImage(data: raw),
                          let jpg = MealPhotoStorage.prepareJpegData(from: img, maxDimension: 1500, quality: 0.82) else {
                        return nil
                    }
                    let preview = UIImage(data: jpg)?.preparingForDisplay() ?? img
                    return (preview, jpg)
                }.value
                if let (preview, jpg) = prepared {
                    pageImages = [preview]
                    pageJpegs = [jpg]
                    extractedPdfText = ""
                    selectedSourceName = "Foto cargada (1 página)"
                    errorMsg = nil
                }
            }
        }
        .fileImporter(isPresented: $showPdfImporter, allowedContentTypes: [.pdf], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                loadPdfDocument(url: url)
            case .failure(let err):
                errorMsg = err.localizedDescription
            }
        }
    }

    private func loadPdfDocument(url: URL) {
        selectedSourceName = "Cargando PDF…"
        errorMsg = nil
        Task.detached(priority: .userInitiated) {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let doc = PDFDocument(url: url) else {
                await MainActor.run {
                    selectedSourceName = ""
                    errorMsg = "No se pudo abrir el PDF seleccionado."
                }
                return
            }
            var imgs: [UIImage] = []
            var jpegs: [Data] = []
            var fullText = ""
            let pageCount = doc.pageCount
            let maxTextPages = min(pageCount, 30)
            let maxImagePages = min(pageCount, 6)
            for idx in 0..<maxTextPages {
                guard let page = doc.page(at: idx) else { continue }
                if let t = page.string, !t.isEmpty {
                    fullText += t + "\n"
                }
                if idx < maxImagePages {
                    let thumb = page.thumbnail(of: CGSize(width: 1100, height: 1500), for: .mediaBox)
                    imgs.append(thumb)
                    if let jpg = MealPhotoStorage.prepareJpegData(from: thumb, maxDimension: 1400, quality: 0.80) {
                        jpegs.append(jpg)
                    }
                }
            }
            let fileName = url.lastPathComponent
            let finalImgs = imgs
            let finalJpegs = jpegs
            let finalText = fullText
            await MainActor.run {
                pageImages = finalImgs
                pageJpegs = finalJpegs
                extractedPdfText = finalText
                selectedSourceName = "\(fileName) (\(pageCount) pág.)"
                errorMsg = nil
            }
        }
    }

    private func runLabExtraction() {
        isAnalyzing = true
        errorMsg = nil
        let jpegs = pageJpegs
        let pdfTxt = extractedPdfText
        let key = store.effectiveCloudAIAllowed ? store.geminiApiKey : ""
        let model = store.selectedGeminiModel
        let allowCloud = store.effectiveCloudAIAllowed
        let allowKeyless = store.coachAIEngine.allowsCloudGemini && store.allowKeylessAIFallback

        let useLocalAppleLabs = !allowCloud || !AppDistributionChannel.supportsCloudGemini || store.coachAIEngine == .appleIntelligence
        Task {
            let res: (report: LabReportRecord?, errorMessage: String?)
            if useLocalAppleLabs {
                res = await AppleIntelligenceCoachService.shared.analyzeLabReportOnDevice(
                    pageImagesData: jpegs,
                    extractedPdfText: pdfTxt
                )
            } else {
                res = await GeminiCoachService.shared.analyzeLabReportWithAI(
                    pageImagesData: jpegs,
                    extractedPdfText: pdfTxt,
                    apiKey: key,
                    selectedModel: model,
                    allowCloudAI: allowCloud,
                    allowKeylessFallback: allowKeyless
                )
            }
            await MainActor.run {
                isAnalyzing = false
                if let rep = res.report {
                    draftReport = rep
                } else {
                    errorMsg = res.errorMessage ?? "No se detectaron biomarcadores."
                }
            }
        }
    }
}

// MARK: - Biomarker Visual Range Bar Row (Shared between BiologiaScreen & Scanner)

struct LabBiomarkerBarRow: View {
    let item: LabBiomarkerItem
    var ageDeltaYears: Double? = nil
    var onTap: (() -> Void)? = nil

    private var pointerFraction: Double {
        if let lo = item.refMin, let hi = item.refMax, hi > lo {
            let span = hi - lo
            let margin = max(span * 0.35, 1e-6)
            if item.value < lo {
                let frac = max(0.0, 1.0 - (lo - item.value) / margin)
                return max(0.03, frac * 0.19)
            } else if item.value > hi {
                let frac = min(1.0, (item.value - hi) / margin)
                return min(0.97, 0.77 + frac * 0.20)
            } else {
                let norm = (item.value - lo) / span
                return 0.21 + norm * 0.54
            }
        }
        switch item.status {
        case .low: return 0.12
        case .normal: return 0.48
        case .optimal: return 0.58
        case .high: return 0.88
        }
    }

    private var statusAccent: Color {
        switch item.status {
        case .optimal, .normal: return DetailSemanticColors.recoveryGreen
        case .low: return DetailSemanticColors.strainWarm
        case .high: return DetailSemanticColors.hrCoral
        }
    }

    private func formattedDelta(_ d: Double) -> String {
        if abs(d) < 0.05 { return "0,0 años" }
        return String(format: "%+.1f años", locale: Locale(identifier: "es_ES"), d)
    }

    private func deltaTint(_ d: Double) -> Color {
        if d <= -0.05 { return DetailSemanticColors.recoveryGreen }
        if d >= 0.05 { return DetailSemanticColors.hrCoral }
        return AiRedesignPalette.textMuted
    }

    var body: some View {
        let accent = statusAccent
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    if let lo = item.refMin, let hi = item.refMax {
                        Text(String(format: "Ref: %.1f – %.1f %@", locale: Locale(identifier: "es_ES"), lo, hi, item.unit))
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    } else {
                        Text(item.category)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2.5) {
                    HStack(spacing: 6) {
                        Text(String(format: "%.1f %@", locale: Locale(identifier: "es_ES"), item.value, item.unit))
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        if onTap != nil {
                            AiGlassIconBadge(systemName: "arrow.right", tint: accent, size: 22, iconSize: 10)
                        }
                    }
                    HStack(spacing: 6) {
                        Text(item.status.rawValue)
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.bold)
                            .foregroundColor(accent)
                        if let delta = ageDeltaYears {
                            Text(formattedDelta(delta))
                                .font(ImprovingFont.caption(10.5))
                                .fontWeight(.bold)
                                .monospacedDigit()
                                .foregroundColor(deltaTint(delta))
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(deltaTint(delta).opacity(0.14)))
                        }
                    }
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    HStack(spacing: 2.5) {
                        Capsule().fill(DetailSemanticColors.strainWarm.opacity(0.32)).frame(width: geo.size.width * 0.20, height: 6)
                        Capsule().fill(DetailSemanticColors.recoveryGreen.opacity(0.38)).frame(width: geo.size.width * 0.56, height: 6)
                        Capsule().fill(DetailSemanticColors.hrCoral.opacity(0.32)).frame(maxWidth: .infinity, maxHeight: 6)
                    }
                    AiLiquidThumb(tint: accent, size: 13)
                        .offset(x: max(0, min(geo.size.width - 13, geo.size.width * CGFloat(pointerFraction) - 6.5)))
                }
            }
            .frame(height: 14)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            if let action = onTap {
                AppHaptics.selection()
                action()
            }
        }
    }
}

// MARK: - 4. Dedicated Longevity Biomarker Detail Screen (Steps & Circadian Sleep Consistency — Glossy Liquid Glass)

enum BioLongevityMetricKind: String, CaseIterable, Identifiable, Hashable {
    case dailySteps = "Número de pasos"
    case sleepConsistency = "Consistencia circadiana del sueño"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .dailySteps: return "Pasos diarios"
        case .sleepConsistency: return "Consistencia del sueño"
        }
    }

    var accentColor: Color {
        switch self {
        case .dailySteps: return DetailSemanticColors.recoveryGreen
        case .sleepConsistency: return DetailSemanticColors.sleepBlue
        }
    }

    var systemIcon: String {
        switch self {
        case .dailySteps: return "figure.walk"
        case .sleepConsistency: return "calendar.badge.clock"
        }
    }

    var educationalParagraphs: [String] {
        switch self {
        case .dailySteps:
            return [
                "El volumen diario de pasos refleja tu actividad física no estructurada (NEAT), clave para la sensibilidad a la insulina, la salud endotelial y la longevidad.",
                "Los grandes estudios poblacionales muestran la mayor reducción de mortalidad por todas las causas entre 8.000 y 12.000 pasos diarios sostenidos."
            ]
        case .sleepConsistency:
            return [
                "La consistencia circadiana mide cuán regulares son tus horas reales de acostarte y despertarte noche tras noche.",
                "Mantener una regularidad igual o superior al 80% alinea tu reloj biológico, potencia el sueño profundo y REM, y reduce el riesgo cardiometabólico incluso más que la duración aislada."
            ]
        }
    }
}

struct BioLongevityMetricDetailScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let kind: BioLongevityMetricKind
    let onBack: () -> Void
    var onOpenSleepDetail: (() -> Void)? = nil

    @State private var selectedRange: String = "30 d"
    @State private var windowPageOffset: Int = 0
    @State private var inspectedFloat: Double? = nil
    @State private var inspectedDate: String? = nil

    private var spanDays: Int {
        FitnessRangeControlBar.spanDays(for: selectedRange, anchorDate: store.selectedDate)
    }

    private func formatValue(_ val: Double) -> String {
        switch kind {
        case .dailySteps:
            let n = Int(val.rounded())
            return "\(AppFormatters.decimalEs.string(from: NSNumber(value: n)) ?? "\(n)") pasos"
        case .sleepConsistency:
            return "\(Int(val.rounded()))%"
        }
    }

    /// Single-pass O(N) sliding-window computation of circadian sleep consistency across all recorded dates.
    private func buildSleepConsistencyByIso() -> [String: Double] {
        let method = store.hrvCalculationMethod
        let cal = Calendar.current
        let windowDays = max(method.sleepConsistencyWindowDays + 2, 6)
        let parseMin: (String) -> Int? = { txt in
            let parts = txt.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
            return h * 60 + m
        }

        var entries: [(dayIdx: Int, iso: String, pair: (Int, Int))] = []
        entries.reserveCapacity(store.activeHistory.count)
        let epochRef = Date(timeIntervalSince1970: 0)
        for (iso, summary) in store.activeHistory {
            guard let sess = summary.sleepSession,
                  let s = sess.startTimeLabel.flatMap(parseMin),
                  let e = sess.endTimeLabel.flatMap(parseMin),
                  let dt = AppFormatters.parseIsoDay(iso, calendar: cal) else { continue }
            let dayIdx = cal.dateComponents([.day], from: epochRef, to: dt).day ?? 0
            entries.append((dayIdx, iso, (s, e)))
        }
        guard !entries.isEmpty else { return [:] }
        entries.sort { $0.dayIdx < $1.dayIdx }

        var result: [String: Double] = [:]
        result.reserveCapacity(entries.count)
        var left = 0
        for right in 0..<entries.count {
            let minDayIdx = entries[right].dayIdx - (windowDays - 1)
            while left < right && entries[left].dayIdx < minDayIdx {
                left += 1
            }
            let slicePairs = entries[left...right].map(\.pair)
            if let pct = WhoopPhysiologyEngine.computeSleepConsistencyPercent(sessions: slicePairs, method: method) {
                result[entries[right].iso] = Double(pct)
            }
        }
        return result
    }

    var body: some View {
        let _ = colorScheme
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: store.userProfile)
        let bioSnap = store.biologicalAgeSnapshot()
        let bioEval = bioSnap.eval
        let consistencyByIso: [String: Double] = (kind == .sleepConsistency) ? buildSleepConsistencyByIso() : [:]

        let extractor: (RealBiometricDaySummary) -> Double? = { summary in
            switch kind {
            case .dailySteps:
                guard let st = summary.stepsCount, st > 0 else { return nil }
                return Double(st)
            case .sleepConsistency:
                return consistencyByIso[summary.dateIso]
            }
        }

        let window = store.customWindowSeries(spanDays: spanDays, windowPageOffset: windowPageOffset, extractor: extractor)
        let realPoints = window.realPoints
        let avgVal: Double? = realPoints.isEmpty ? nil : (realPoints.reduce(0, +) / Double(realPoints.count))
        let maxVal: Double? = realPoints.max()
        let minVal: Double? = realPoints.min()
        let currentNumeric: Double? = {
            switch kind {
            case .dailySteps:
                return store.currentDaySummary?.stepsCount.flatMap { $0 > 0 ? Double($0) : nil }
            case .sleepConsistency:
                return store.sleepConsistencyPct.map { Double($0) }
            }
        }()
        let displayVal: Double? = inspectedFloat ?? (windowPageOffset == 0 ? currentNumeric : nil) ?? realPoints.last
        let bandLow: Double = kind == .dailySteps ? Double(norms.dailyStepsGoal) : 78.0
        let bandHigh: Double = kind == .dailySteps ? Double(max(norms.dailyStepsGoal + 4000, 12000)) : 98.0
        let accent = kind.accentColor
        let multiTrends = WhoopPhysiologyEngine.computeMultiPeriodTrendRows(
            history: store.activeHistory,
            anchorDate: store.selectedDate,
            extractor: extractor
        )
        let ageDelta = kind == .dailySteps ? bioEval.activityDelta : bioEval.sleepConsistencyDelta
        let ageDeltaColor: Color = ageDelta <= -0.05 ? DetailSemanticColors.recoveryGreen : (ageDelta >= 0.05 ? DetailSemanticColors.hrCoral : AiRedesignPalette.textSecondary)

        VStack(spacing: 0) {
            HStack {
                AiCircleIconButton(systemName: "xmark", size: 40, iconSize: 14, foreground: AiRedesignPalette.textPrimary, action: onBack)
                Spacer()
                Text(kind.shortTitle)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                Spacer()
                Spacer().frame(width: 40)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    // Hero Value & Target Row
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            if let val = displayVal {
                                Text(formatValue(val))
                                    .font(.system(size: 31, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                            } else {
                                Text("Sin datos")
                                    .font(.system(size: 28, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                            Text(inspectedDate ?? window.windowRangeLabel)
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("Objetivo longevidad")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(accent)
                            Text("\(formatValue(bandLow)) – \(formatValue(bandHigh))")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                    }

                    let bioRollingBand = RollingTrendBandEngine.compute(
                        priorValues: window.priorValues,
                        windowValues: window.values,
                        anchorLow: bandLow,
                        anchorHigh: bandHigh,
                        upperBound: kind == .sleepConsistency ? 100.0 : nil
                    )

                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(spacing: 14) {
                            HealthMetricBaselineChart(
                                optionalPoints: window.values,
                                dates: window.dates,
                                bandLow: bandLow,
                                bandHigh: bandHigh,
                                priorPoints: window.priorValues,
                                rollingBandLow: bioRollingBand.lows,
                                rollingBandHigh: bioRollingBand.highs,
                                averageText: avgVal.map { "Prom. \(formatValue($0))" } ?? "",
                                accentColor: accent,
                                valueFormatter: { formatValue($0) },
                                onPointSelected: { _, v, d in
                                    withAnimation(.easeOut(duration: 0.18)) {
                                        inspectedFloat = v
                                        inspectedDate = d
                                    }
                                }
                            )

                            FitnessRangeControlBar(
                                selectedRange: $selectedRange,
                                canStepBackward: window.canStepBackward,
                                canStepForward: window.canStepForward,
                                onStepBackward: {
                                    inspectedFloat = nil
                                    inspectedDate = nil
                                    windowPageOffset += 1
                                },
                                onStepForward: {
                                    inspectedFloat = nil
                                    inspectedDate = nil
                                    windowPageOffset = max(0, windowPageOffset - 1)
                                },
                                onRangeChanged: {
                                    inspectedFloat = nil
                                    inspectedDate = nil
                                    windowPageOffset = 0
                                }
                            )
                        }
                        .padding(16)
                    }

                    // Biological Age Impact Callout
                    AiSurfaceCard(cornerRadius: 20, ambientTint: ageDeltaColor) {
                        HStack(spacing: 12) {
                            AiGlassIconBadge(systemName: kind.systemIcon, tint: accent, size: 38, iconSize: 16)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Impacto en tu Edad Biológica")
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text(ageDelta <= -0.05 ? "Este biomarcador te rejuvenece actualmente" : (ageDelta >= 0.05 ? "Hay margen de mejora para restar años biológicos" : "Impacto neutro respecto a tu edad cronológica"))
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            Spacer(minLength: 4)
                            Text(abs(ageDelta) < 0.05 ? "0,0 años" : String(format: "%+.1f años", locale: Locale(identifier: "es_ES"), ageDelta))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(ageDeltaColor)
                                .padding(.horizontal, 9.5)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(ageDeltaColor.opacity(0.14)))
                        }
                        .padding(14)
                    }

                    HStack(spacing: 10) {
                        longevityStatPill(label: "Promedio", value: avgVal.map(formatValue) ?? "--", color: accent)
                        longevityStatPill(label: "Máximo", value: maxVal.map(formatValue) ?? "--", color: AiRedesignPalette.textPrimary)
                        longevityStatPill(label: "Mínimo", value: minVal.map(formatValue) ?? "--", color: AiRedesignPalette.textSecondary)
                    }

                    if kind == .sleepConsistency, let openSleep = onOpenSleepDetail {
                        Button {
                            AppHaptics.selection()
                            openSleep()
                        } label: {
                            AiSurfaceCard(cornerRadius: 18) {
                                HStack(spacing: 10) {
                                    AiGlassIconBadge(systemName: "moon.stars.fill", tint: DetailSemanticColors.sleepBlue, size: 34, iconSize: 14)
                                    Text("Abrir análisis completo de Sueño y horario")
                                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                }
                                .padding(14)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Tendencias por período")
                                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(.bottom, 2)

                            ForEach(multiTrends) { row in
                                let latestVal = row.sparklinePoints.last
                                AiGlassInsetTile(cornerRadius: 13) {
                                    HStack {
                                        Text(row.label)
                                            .font(ImprovingFont.body(13))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                        Spacer()
                                        Text(latestVal.map(formatValue) ?? "--")
                                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        if let delta = row.delta {
                                            let dTxt = kind == .dailySteps
                                                ? String(format: "%+d", Int(delta.rounded()))
                                                : String(format: "%+.0f%%", delta)
                                            let col: Color = abs(delta) < 0.5 ? AiRedesignPalette.textMuted : (delta > 0 ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.hrCoral)
                                            Text(dTxt)
                                                .font(ImprovingFont.caption(12))
                                                .fontWeight(.semibold)
                                                .monospacedDigit()
                                                .foregroundColor(col)
                                                .frame(width: 64, alignment: .trailing)
                                        } else {
                                            Text("--")
                                                .font(ImprovingFont.caption(12))
                                                .foregroundColor(AiRedesignPalette.textMuted)
                                                .frame(width: 64, alignment: .trailing)
                                        }
                                    }
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 11)
                                }
                            }
                        }
                        .padding(16)
                    }

                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 7) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                Text(kind.rawValue)
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                            }
                            ForEach(kind.educationalParagraphs, id: \.self) { para in
                                Text(para)
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .lineSpacing(2.5)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 140)
            }
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }

    private func longevityStatPill(label: String, value: String, color: Color) -> some View {
        AiSurfaceCard(cornerRadius: 16) {
            VStack(spacing: 4) {
                Text(label)
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(AiRedesignPalette.textMuted)
                Text(value)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 6)
        }
    }
}

// MARK: - 5. Blood Lab Biomarker Detail Sheet (Tapping any Lab Biomarker Row — Glossy Liquid Glass)

struct LabBiomarkerDetailSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let biomarker: LabBiomarkerItem
    let ageDeltaYears: Double?
    let onAddNew: () -> Void
    let onClose: () -> Void

    private var statusAccent: Color {
        switch biomarker.status {
        case .optimal, .normal: return DetailSemanticColors.recoveryGreen
        case .low: return DetailSemanticColors.strainWarm
        case .high: return DetailSemanticColors.hrCoral
        }
    }

    var body: some View {
        let _ = colorScheme
        let accent = statusAccent
        let historyRows: [(dateIso: String, reportTitle: String, item: LabBiomarkerItem)] = store.labReports.compactMap { rep in
            guard let found = rep.biomarkers.first(where: { $0.name.localizedCaseInsensitiveCompare(biomarker.name) == .orderedSame }) else { return nil }
            return (rep.dateIso, rep.title, found)
        }.sorted { $0.dateIso > $1.dateIso }

        VStack(spacing: 0) {
            ZStack {
                Text(biomarker.name)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                HStack {
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        onClose()
                    } label: {
                        Text("Listo")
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
                LazyVStack(alignment: .leading, spacing: 14) {
                    AiSurfaceCard(cornerRadius: 22, ambientTint: accent) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(String(format: "%.1f", locale: Locale(identifier: "es_ES"), biomarker.value))
                                    .font(.system(size: 34, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text(biomarker.unit)
                                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Spacer()
                                Text(biomarker.status.rawValue)
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundColor(accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(accent.opacity(0.15)))
                            }

                            LabBiomarkerBarRow(item: biomarker, ageDeltaYears: ageDeltaYears)

                            if let lo = biomarker.refMin, let hi = biomarker.refMax {
                                Text(String(format: "Rango clínico de referencia: %.1f – %.1f %@ · Categoría: %@", locale: Locale(identifier: "es_ES"), lo, hi, biomarker.unit, biomarker.category))
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                        }
                        .padding(16)
                    }

                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Historial en tus analíticas (\(historyRows.count))")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)

                            ForEach(Array(historyRows.enumerated()), id: \.offset) { _, row in
                                AiGlassInsetTile(cornerRadius: 13) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(row.reportTitle)
                                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                                .foregroundColor(AiRedesignPalette.textPrimary)
                                            Text(row.dateIso)
                                                .font(ImprovingFont.caption(11.5))
                                                .monospacedDigit()
                                                .foregroundColor(AiRedesignPalette.textMuted)
                                        }
                                        Spacer()
                                        Text(String(format: "%.1f %@", locale: Locale(identifier: "es_ES"), row.item.value, row.item.unit))
                                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(row.item.status.color)
                                    }
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 11)
                                }
                            }
                        }
                        .padding(16)
                    }

                    Button {
                        AppHaptics.selection()
                        onClose()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            onAddNew()
                        }
                    } label: {
                        Label("Añadir nueva analítica o medición", systemImage: "plus.circle")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.activeGreen))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 30)
            }
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }
}
