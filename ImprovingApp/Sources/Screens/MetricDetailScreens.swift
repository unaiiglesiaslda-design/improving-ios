import SwiftUI

// MARK: - 0. Specific Trend Metric Detail Screen (v1.19.0 Light & OLED Dark Redesign)

struct TrendMetricDetailScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let trend: EffortTrendItem
    let onBack: () -> Void

    @State private var selectedRange: String = "30 d"
    @State private var windowPageOffset: Int = 0
    @State private var inspectedIndex: Int? = nil
    @State private var inspectedFloat: Double? = nil
    @State private var inspectedDate: String? = nil

    private var spanDays: Int {
        switch selectedRange {
        case "7 d": return 7
        case "30 d": return 30
        case "3 M": return 90
        case "6 M": return 180
        case "1 A": return 365
        default: return 30
        }
    }

    private var isDurationMinutesTrend: Bool {
        trend.id == "s_dur" || trend.id == "s_rem" || trend.id == "s_deep"
    }

    private static let integerTrendIds: Set<String> = [
        "t_steps", "t_kcal", "t_strain", "r_rec", "s_score", "s_eff",
        "t_dur", "t_day_hr", "st_score", "st_sleep", "s_lat", "s_dip"
    ]

    private static let lowerIsBetterTrendIds: Set<String> = [
        "r_rhr", "r_resp", "r_temp", "st_score", "st_sleep", "s_lat", "t_day_hr"
    ]

    private static let neutralTrendIds: Set<String> = [
        "t_strain", "t_kcal", "t_perf"
    ]

    private func formatValue(_ val: Double) -> String {
        if isDurationMinutesTrend {
            let m = max(0, Int(val.rounded()))
            return "\(m / 60) h \(String(format: "%02d", m % 60)) min"
        }
        if trend.id == "r_temp" {
            return ImprovingStore.formatTempDelta(val, includeUnit: true)
        }
        if trend.id == "t_perf" {
            return String(format: "%+.0f %@", val, trend.unitText).trimmingCharacters(in: .whitespaces)
        }
        if Self.integerTrendIds.contains(trend.id) {
            let core = "\(Int(val.rounded()))"
            return trend.unitText.isEmpty ? core : "\(core) \(trend.unitText)"
        }
        let core = String(format: "%.1f", locale: AppFormatters.esLocale, val)
        return trend.unitText.isEmpty ? core : "\(core) \(trend.unitText)"
    }

    var body: some View {
        let _ = colorScheme
        let extractor = store.trendExtractor(for: trend.id)
        let window = store.customWindowSeries(spanDays: spanDays, windowPageOffset: windowPageOffset, extractor: extractor)
        let realPoints = window.realPoints
        let avgVal: Double? = realPoints.isEmpty ? nil : (realPoints.reduce(0, +) / Double(realPoints.count))
        let maxVal: Double? = realPoints.max()
        let minVal: Double? = realPoints.min()
        let currentNumeric: Double? = store.currentDaySummary.flatMap(extractor)
        let displayVal: Double? = inspectedFloat ?? (windowPageOffset == 0 ? currentNumeric : nil) ?? realPoints.last
        let accent = DetailSemanticColors.harmonizedTrendLineColor(hex: trend.lineColorHex)
        let multiTrends = WhoopPhysiologyEngine.computeMultiPeriodTrendRows(
            history: store.activeHistory,
            anchorDate: store.selectedDate,
            extractor: extractor
        )

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerChartSection(window: window, displayVal: displayVal, avgVal: avgVal, accent: accent)
                detailsSection(avgVal: avgVal, maxVal: maxVal, minVal: minVal, accent: accent, multiTrends: multiTrends)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }

    @ViewBuilder
    private func headerChartSection(
        window: MetricWindowSeries,
        displayVal: Double?,
        avgVal: Double?,
        accent: Color
    ) -> some View {
        let trendUpperBound: Double? = (trend.unitText == "%" && trend.id != "t_perf" && trend.bandHigh <= 100.0) ? 100.0 : nil
        let rollingBand = RollingTrendBandEngine.compute(
            priorValues: window.priorValues,
            windowValues: window.values,
            anchorLow: trend.bandLow,
            anchorHigh: trend.bandHigh,
            upperBound: trendUpperBound
        )
        let hasRealPoints = !window.realPoints.isEmpty
        let activeBandLow: Double = inspectedIndex.flatMap { rollingBand.lows.indices.contains($0) ? rollingBand.lows[$0] : nil }
            ?? (hasRealPoints ? rollingBand.lows.last : nil) ?? trend.bandLow
        let activeBandHigh: Double = inspectedIndex.flatMap { rollingBand.highs.indices.contains($0) ? rollingBand.highs[$0] : nil }
            ?? (hasRealPoints ? rollingBand.highs.last : nil) ?? trend.bandHigh

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                AiCircleIconButton(systemName: "xmark", size: 38, iconSize: 13.5, action: onBack)
                Spacer()
                Text(trend.title)
                    .font(.system(size: 16.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                Spacer()
                Color.clear.frame(width: 38, height: 38)
            }
            .padding(.top, 6)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    if let val = displayVal {
                        Text(formatValue(val))
                            .font(.system(size: 32, weight: .bold, design: .rounded))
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
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 5) {
                        Image(systemName: "water.waves")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(accent)
                        Text("Zona tendencia")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundColor(accent)
                    }
                    Text("\(formatValue(activeBandLow)) – \(formatValue(activeBandHigh))")
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                }
            }

            AiSurfaceCard(cornerRadius: 22) {
                VStack(spacing: 14) {
                    HealthMetricBaselineChart(
                        optionalPoints: window.values,
                        dates: window.dates,
                        bandLow: trend.bandLow,
                        bandHigh: trend.bandHigh,
                        priorPoints: window.priorValues,
                        rollingBandLow: rollingBand.lows,
                        rollingBandHigh: rollingBand.highs,
                        averageText: avgVal.map { "Prom. \(formatValue($0))" } ?? "",
                        accentColor: accent,
                        valueFormatter: { formatValue($0) },
                        onPointSelected: { idx, v, d in
                            withAnimation(.easeOut(duration: 0.18)) {
                                inspectedIndex = idx
                                inspectedFloat = v
                                inspectedDate = d
                            }
                        }
                    )

                    rangeSelectorBar(window: window)
                }
                .padding(16)
            }
        }
    }

    @ViewBuilder
    private func rangeSelectorBar(window: MetricWindowSeries) -> some View {
        HStack(spacing: 6) {
            Button {
                if window.canStepBackward {
                    AppHaptics.selection()
                    inspectedIndex = nil
                    inspectedFloat = nil
                    inspectedDate = nil
                    windowPageOffset += 1
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(window.canStepBackward ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted.opacity(0.35))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(AiRedesignPalette.nestedTile))
                    .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(!window.canStepBackward)

            HStack(spacing: 2) {
                ForEach(["7 d", "30 d", "3 M", "6 M", "1 A"], id: \.self) { r in
                    let active = selectedRange == r
                    Button {
                        AppHaptics.selection()
                        inspectedIndex = nil
                        inspectedFloat = nil
                        inspectedDate = nil
                        windowPageOffset = 0
                        selectedRange = r
                    } label: {
                        Text(r.replacingOccurrences(of: " ", with: ""))
                            .font(.system(size: 11.5, weight: active ? .bold : .medium, design: .rounded))
                            .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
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
            .padding(3)
            .background(Capsule().fill(AiRedesignPalette.nestedTile))
            .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))

            Button {
                if window.canStepForward {
                    AppHaptics.selection()
                    inspectedIndex = nil
                    inspectedFloat = nil
                    inspectedDate = nil
                    windowPageOffset = max(0, windowPageOffset - 1)
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(window.canStepForward ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted.opacity(0.35))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(AiRedesignPalette.nestedTile))
                    .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(!window.canStepForward)
        }
    }

    @ViewBuilder
    private func detailsSection(
        avgVal: Double?,
        maxVal: Double?,
        minVal: Double?,
        accent: Color,
        multiTrends: [MetricTrendPeriodRow]
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                summaryPill(label: "Promedio", value: avgVal.map(formatValue) ?? "--", color: accent)
                summaryPill(label: "Máximo", value: maxVal.map(formatValue) ?? "--", color: AiRedesignPalette.textPrimary)
                summaryPill(label: "Mínimo", value: minVal.map(formatValue) ?? "--", color: AiRedesignPalette.textSecondary)
            }

            AiSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Tendencias por período")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 16)
                        .padding(.top, 15)
                        .padding(.bottom, 10)

                    ForEach(Array(multiTrends.enumerated()), id: \.element.id) { idx, row in
                        Divider().background(AiRedesignPalette.divider).padding(.horizontal, 16)
                        multiPeriodRowView(row: row, accent: accent)
                    }
                }
                .padding(.bottom, 4)
            }

            if !trend.detailNote.isEmpty {
                AiSurfaceCard(cornerRadius: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 7) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                            Text("Sobre esta tendencia")
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                        Text(trend.detailNote)
                            .font(ImprovingFont.body(13))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
            }
        }
    }

    @ViewBuilder
    private func multiPeriodRowView(row: MetricTrendPeriodRow, accent: Color) -> some View {
        let latestVal = row.sparklinePoints.last
        HStack {
            Text(row.label)
                .font(ImprovingFont.body(13.5))
                .foregroundColor(AiRedesignPalette.textSecondary)
            Spacer()
            Text(latestVal.map(formatValue) ?? "--")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textPrimary)
            if let delta = row.delta {
                let isIntTrend = (trend.id == "t_steps" || trend.id == "t_kcal")
                let dTxt: String = {
                    if isDurationMinutesTrend {
                        let roundedMin = Int(delta.rounded())
                        return roundedMin == 0 ? "0m" : "\(roundedMin > 0 ? "+" : "")\(roundedMin)m"
                    }
                    if isIntTrend {
                        let roundedInt = Int(delta.rounded())
                        return roundedInt == 0 ? "0" : "\(roundedInt > 0 ? "+" : "")\(roundedInt)"
                    }
                    if abs(delta) < 0.05 { return "0,0" }
                    return String(format: "%+.1f", locale: AppFormatters.esLocale, delta)
                }()
                let deltaColor: Color = {
                    guard abs(delta) >= 0.05 else { return AiRedesignPalette.textMuted }
                    if Self.neutralTrendIds.contains(trend.id) {
                        return accent
                    }
                    let isLowerBetter = Self.lowerIsBetterTrendIds.contains(trend.id)
                    let isImprovement = isLowerBetter ? (delta < 0) : (delta > 0)
                    return isImprovement ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.hrCoral
                }()
                Text(dTxt)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundColor(deltaColor)
                    .frame(width: 64, alignment: .trailing)
            } else {
                Text("--")
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textMuted)
                    .frame(width: 64, alignment: .trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func summaryPill(label: String, value: String, color: Color) -> some View {
        AiSurfaceCard(cornerRadius: 16) {
            VStack(spacing: 4) {
                Text(label)
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(AiRedesignPalette.textMuted)
                Text(value)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 6)
        }
    }
}

// MARK: - 1. Health Monitor Metric Detail Screen (v1.19.0 Light & OLED Dark Redesign — All 5 Vitals + Sleep)

struct HealthMetricDetailScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onBack: () -> Void

    @State private var inspectedIndex: Int? = nil
    @State private var inspectedFloat: Double? = nil
    @State private var inspectedDate: String? = nil
    @State private var windowPageOffset: Int = 0
    @State private var collapseBus = FloatingCoachCollapseBus()
    @State private var aiInsight: MetricFloatingAiInsight = MetricFloatingAiInsight(
        shortPillText: "Analizando métrica…",
        expandedHeadline: "LECTURA EN VIVO DE TU IA",
        shortExpandedMessage: "",
        expandedMessage: "",
        structureIndex: 0,
        variationSeed: 1
    )

    private var spanDays: Int {
        switch store.selectedHealthRange {
        case "7 d": return 7
        case "30 d": return 30
        case "3 M": return 90
        case "6 M": return 180
        case "1 A": return 365
        default: return 30
        }
    }

    private func leadingEmoji(for kind: HealthMetricKind) -> String {
        switch kind {
        case .respiratoryRate: return "🌬️"
        case .restingHeartRate: return "📉"
        case .hrv: return "📈"
        case .oxygenSaturation: return "🫁"
        case .wristTemperature: return "🌡️"
        case .sleepDuration: return "🌙"
        }
    }

    private func educationalText(for kind: HealthMetricKind) -> [String] {
        switch kind {
        case .respiratoryRate:
            return [
                "La frecuencia respiratoria registra tus respiraciones por minuto durante el sueño.",
                "Suele mantenerse muy estable cada noche; subidas sostenidas pueden señalar fatiga, infección, alergias o cambios de altitud."
            ]
        case .restingHeartRate:
            return [
                "La frecuencia cardíaca en reposo mide tus pulsaciones medias por minuto durante el descanso profundo.",
                "Una FCR más baja refleja mayor eficiencia cardiovascular, mientras que subidas temporales pueden avisar de estrés o fatiga."
            ]
        case .hrv:
            return [
                "La variabilidad de la frecuencia cardíaca (RMSSD) mide la variación en milisegundos entre latidos consecutivos y refleja la actividad del sistema nervioso parasimpático.",
                "Valores más altos respecto a tu línea base indican buena recuperación y disponibilidad fisiológica."
            ]
        case .oxygenSaturation:
            return [
                "La SpO₂ mide el porcentaje de sangre saturada con oxígeno durante el sueño y en segundo plano.",
                "Se ve influida por la altitud, la calidad respiratoria nocturna y la hidratación."
            ]
        case .wristTemperature:
            return [
                AppDistributionChannel.supportsProprietaryWearableProtocols
                    ? "La temperatura de la muñeca se muestra siempre como desviación (Δ °C) respecto a tu línea base nocturna, unificando Apple Watch, WHOOP y Helio Strap en la misma escala."
                    : "La temperatura de la muñeca se muestra siempre como desviación (Δ °C) respecto a tu línea base nocturna registrada en Apple Salud.",
                "Valores cercanos o por debajo de 0,0 °C reflejan buena termorregulación; subidas sostenidas (+0,5 °C o más) suelen avisar de estrés fisiológico, enfermedad o fase lútea."
            ]
        case .sleepDuration:
            return [
                "La duración del sueño registra el tiempo total que has pasado dormido excluyendo períodos de vigilia.",
                "La mayoría de adultos rinden mejor entre 7 y 9 horas diarias con horarios regulares."
            ]
        }
    }

    private func computeWeekdaySleepAvgs(for kind: HealthMetricKind) -> [(String, Double)] {
        guard kind == .sleepDuration else { return [] }
        let cal = Calendar.current
        var buckets: [Int: [Double]] = [:]
        for (iso, summary) in store.activeHistory {
            guard let mins = summary.asleepMinutes, mins > 0, let dt = store.isoFormatter.date(from: iso) else { continue }
            let wd = cal.component(.weekday, from: dt)
            buckets[wd, default: []].append(Double(mins) / 60.0)
        }
        guard !buckets.isEmpty else { return [] }
        let order: [(Int, String)] = [(2, "lun"), (3, "mar"), (4, "mié"), (5, "jue"), (6, "vie"), (7, "sáb"), (1, "dom")]
        return order.map { wd, name in
            let arr = buckets[wd] ?? []
            let mean = arr.isEmpty ? 0.0 : arr.reduce(0, +) / Double(arr.count)
            return (name, mean)
        }
    }

    var body: some View {
        let _ = colorScheme
        let kind = store.selectedHealthMetric
        let personalBand = store.personalVitalNormalBand(for: kind)
        let window = store.metricWindowSeries(for: kind, spanDays: spanDays, windowPageOffset: windowPageOffset)
        let realPoints = window.realPoints
        let bandLow = personalBand.low
        let bandHigh = personalBand.high
        let vitalUpperBound: Double? = (kind == .oxygenSaturation) ? 100.0 : nil
        let rollingBand = RollingTrendBandEngine.compute(
            priorValues: window.priorValues,
            windowValues: window.values,
            anchorLow: bandLow,
            anchorHigh: bandHigh,
            upperBound: vitalUpperBound
        )
        let activeBandLow: Double = inspectedIndex.flatMap { rollingBand.lows.indices.contains($0) ? rollingBand.lows[$0] : nil }
            ?? (realPoints.isEmpty ? nil : rollingBand.lows.last) ?? bandLow
        let activeBandHigh: Double = inspectedIndex.flatMap { rollingBand.highs.indices.contains($0) ? rollingBand.highs[$0] : nil }
            ?? (realPoints.isEmpty ? nil : rollingBand.highs.last) ?? bandHigh
        let currentNumeric: Double? = switch kind {
        case .respiratoryRate: store.dataAvailability.hasRespData ? store.respRateRpm : nil
        case .restingHeartRate: store.dataAvailability.hasRestingHrData ? store.restingHrBpm : nil
        case .hrv: store.dataAvailability.hasHrvData ? store.hrvMs : nil
        case .oxygenSaturation: store.spo2Value
        case .wristTemperature: store.resolvedWristTempDeltaCToday
        case .sleepDuration: store.currentDaySummary?.asleepMinutes.map { Double($0) / 60.0 }
        }
        let avgVal: Double? = realPoints.isEmpty ? nil : (realPoints.reduce(0, +) / Double(realPoints.count))
        let displayVal: Double? = inspectedFloat ?? (windowPageOffset == 0 ? currentNumeric : nil) ?? realPoints.last

        let weekdaySleepAvgs = computeWeekdaySleepAvgs(for: kind)

        ZStack(alignment: .bottom) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    // 1. Clean Top Header Bar (X | Title | Lectura real pill)
                    HStack(spacing: 8) {
                        AiCircleIconButton(
                            systemName: "xmark",
                            size: 38,
                            iconSize: 13.5,
                            foreground: AiRedesignPalette.textPrimary,
                            action: onBack
                        )
                        Spacer()
                        Text(kind.title)
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        HStack(spacing: 5) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 11, weight: .semibold))
                            Text(displayVal != nil ? "Lectura real" : "Sin lecturas")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                        }
                        .foregroundColor(displayVal != nil ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.textMuted)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(AiLiquidGlassCapsule(tint: displayVal != nil ? AiRedesignPalette.emeraldPillFg : nil))
                    }
                    .padding(.top, 6)

                    // 2. Hero Value & Trend Zone Row
                    heroMetricRow(
                        kind: kind,
                        displayVal: displayVal,
                        dateLabel: inspectedDate ?? window.windowRangeLabel,
                        activeBandLow: activeBandLow,
                        activeBandHigh: activeBandHigh
                    )

                    // 3. Scrollable Vital Switcher Pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(HealthMetricKind.allCases) { item in
                                let active = item == kind
                                Button {
                                    AppHaptics.selection()
                                    inspectedIndex = nil
                                    inspectedFloat = nil
                                    inspectedDate = nil
                                    windowPageOffset = 0
                                    store.selectedHealthMetric = item
                                } label: {
                                    Text(item.title)
                                        .font(.system(size: 12.5, weight: active ? .bold : .medium, design: .rounded))
                                        .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8.5)
                                        .background(
                                            Group {
                                                if active {
                                                    AiLiquidGlassCapsule(tint: DetailSemanticColors.recoveryGreen)
                                                } else {
                                                    Capsule()
                                                        .fill(AiRedesignPalette.nestedTile)
                                                        .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                                                }
                                            }
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    // 4. Unified Rolling Ribbon Chart + Range Pagination Surface Card
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(spacing: 14) {
                            HealthMetricBaselineChart(
                                optionalPoints: window.values,
                                dates: window.dates,
                                bandLow: bandLow,
                                bandHigh: bandHigh,
                                priorPoints: window.priorValues,
                                rollingBandLow: rollingBand.lows,
                                rollingBandHigh: rollingBand.highs,
                                averageText: avgVal.map { a in
                                    if kind == .sleepDuration {
                                        let totMin = max(0, Int((a * 60.0).rounded()))
                                        return String(format: "Prom. %d h %02d min", totMin / 60, totMin % 60)
                                    } else if kind == .wristTemperature {
                                        return "Prom. \(ImprovingStore.formatTempDelta(a, includeUnit: true))"
                                    } else {
                                        return String(format: "Prom. %.1f %@", locale: AppFormatters.esLocale, a, kind.unit)
                                    }
                                } ?? "",
                                accentColor: DetailSemanticColors.recoveryGreen,
                                valueFormatter: { v in
                                    if kind == .sleepDuration {
                                        let totMin = max(0, Int((v * 60.0).rounded()))
                                        return String(format: "%d h %02d min", totMin / 60, totMin % 60)
                                    } else if kind == .wristTemperature {
                                        return ImprovingStore.formatTempDelta(v, includeUnit: true)
                                    } else {
                                        return String(format: "%.1f %@", locale: AppFormatters.esLocale, v, kind.unit)
                                    }
                                },
                                onPointSelected: { idx, v, d in
                                    withAnimation(.easeOut(duration: 0.18)) {
                                        inspectedIndex = idx
                                        inspectedFloat = v
                                        inspectedDate = d
                                    }
                                }
                            )

                            healthRangeControlBar(kind: kind, window: window)
                        }
                        .padding(16)
                    }

                    // 5. Collapsible Continuous Readings Card with Smart Night/Day Switcher (VFC, SpO₂, FR)
                    if kind == .hrv || kind == .oxygenSaturation || kind == .respiratoryRate {
                        let nightSeries = store.healthMonitorVitalSeries(for: kind, period: .night)
                        let daySeries = store.healthMonitorVitalSeries(for: kind, period: .day)
                        if !nightSeries.samples.isEmpty || !daySeries.samples.isEmpty {
                            HealthMonitorContinuousReadingsCard(
                                store: store,
                                kind: kind,
                                nightSeries: nightSeries,
                                daySeries: daySeries,
                                session: store.currentDaySummary?.sleepSession ?? store.watchRawByDate[store.selectedDateIso]?.sleepSession
                            )
                        }
                    }

                    // 6. Estabilidad de la VFC Card (HRV only)
                    if kind == .hrv {
                        HrvStabilityAndPeakCard(store: store)
                    }

                    // 7. Weekly Sleep Distribution (Sleep Duration only)
                    if kind == .sleepDuration && !weekdaySleepAvgs.isEmpty {
                        weeklySleepDistributionCard(weekdaySleepAvgs: weekdaySleepAvgs)
                    }

                    // 8. Análisis de tendencias Unified Card
                    trendAnalysisCard(kind: kind)

                    // 9. Bottom Educational Info Card
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(spacing: 7) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                Text(kind.title)
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                            }
                            ForEach(educationalText(for: kind), id: \.self) { para in
                                Text(para)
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
                .padding(.horizontal, 16)
                .padding(.bottom, 185)
            }
            .onVerticalScrollCollapse { collapseBus.collapse() }

            if store.shouldShowEmbeddedAiMessages && kind != .restingHeartRate {
                FloatingMetricAiCoachOverlay(
                    metricKey: "\(kind.rawValue)_\(store.selectedHealthRange)_\(windowPageOffset)",
                    metricTitle: kind.title,
                    insight: aiInsight,
                    collapseBus: collapseBus,
                    leadingEmoji: leadingEmoji(for: kind),
                    mascotState: store.liveCoreMascotState()
                )
            }
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .task(id: "\(kind.rawValue)_\(store.selectedHealthRange)_\(store.selectedDateIso)_\(windowPageOffset)_\(store.coachAIEngine.rawValue)_\(store.hideAiMessages)") {
            guard store.shouldShowEmbeddedAiMessages && kind != .restingHeartRate else { return }
            let valStr = displayVal.map { v in
                if kind == .sleepDuration {
                    let totMin = max(0, Int((v * 60.0).rounded()))
                    return String(format: "%d h %02d min", totMin / 60, totMin % 60)
                }
                return String(format: "%.1f %@", locale: AppFormatters.esLocale, v, kind.unit)
            } ?? "--"
            let rangeStr = kind == .sleepDuration
                ? String(format: "%.1f h – %.1f h", locale: AppFormatters.esLocale, bandLow, bandHigh)
                : String(format: "%.1f–%.1f %@", locale: AppFormatters.esLocale, bandLow, bandHigh, kind.unit)
            if let res = await store.fetchMetricFloatingInsight(
                metricId: kind.rawValue,
                metricTitle: kind.title,
                currentValueText: valStr,
                normalRangeText: rangeStr,
                recoveryPct: store.dataAvailability.hasRecoveryData ? store.recoveryPercent : nil,
                strainPct: store.dataAvailability.hasStrainData ? store.strainPercent : nil,
                hrvMs: store.dataAvailability.hasHrvData ? store.hrvMs : nil,
                restingHrBpm: store.dataAvailability.hasRestingHrData ? store.restingHrBpm : nil,
                sleepDurationText: store.dataAvailability.hasSleepData ? store.sleepDurationText : nil,
                energyPct: store.dataAvailability.hasEnergyData ? store.energyPercent : nil,
                stressScore: store.dataAvailability.hasStressData ? store.stressScore : nil,
                hasData: displayVal != nil
            ) {
                aiInsight = res
            }
        }
    }

    // MARK: - Modular Subviews for HealthMetricDetailScreen

    @ViewBuilder
    private func heroMetricRow(
        kind: HealthMetricKind,
        displayVal: Double?,
        dateLabel: String,
        activeBandLow: Double,
        activeBandHigh: Double
    ) -> some View {
        let rangeString: String = {
            if kind == .sleepDuration {
                let lowMin = max(0, Int((activeBandLow * 60.0).rounded()))
                let highMin = max(0, Int((activeBandHigh * 60.0).rounded()))
                return "\(lowMin / 60) h \(String(format: "%02d", lowMin % 60)) min – \(highMin / 60) h \(String(format: "%02d", highMin % 60)) min"
            } else if kind == .wristTemperature {
                return "\(ImprovingStore.formatTempDelta(activeBandLow, includeUnit: false)) a \(ImprovingStore.formatTempDelta(activeBandHigh, includeUnit: true))"
            } else {
                return String(format: "%.1f – %.1f %@", locale: AppFormatters.esLocale, activeBandLow, activeBandHigh, kind.unit)
            }
        }()

        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if let val = displayVal {
                    if kind == .sleepDuration {
                        let totalM = Int((val * 60.0).rounded())
                        Text("\(totalM / 60) h \(String(format: "%02d", totalM % 60)) min")
                            .font(.system(size: 31, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    } else if kind == .wristTemperature {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(ImprovingStore.formatTempDelta(val, includeUnit: false))
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("°C")
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(String(format: "%.1f", locale: AppFormatters.esLocale, val))
                                .font(.system(size: 35, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            if !kind.unit.isEmpty {
                                Text(kind.unit)
                                    .font(.system(size: 17, weight: .medium, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                        }
                    }
                } else {
                    Text("Sin datos")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }
                Text(dateLabel)
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: "water.waves")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(DetailSemanticColors.recoveryGreen)
                    Text("Zona tendencia")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundColor(DetailSemanticColors.recoveryGreen)
                }
                Text(rangeString)
                    .font(ImprovingFont.caption(12))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
            }
        }
    }

    private func healthRangeControlBar(kind: HealthMetricKind, window: MetricWindowSeries) -> some View {
        HStack(spacing: 6) {
            Button {
                if window.canStepBackward {
                    AppHaptics.selection()
                    inspectedIndex = nil
                    inspectedFloat = nil
                    inspectedDate = nil
                    windowPageOffset += 1
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(window.canStepBackward ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted.opacity(0.35))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(AiRedesignPalette.nestedTile))
                    .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(!window.canStepBackward)

            HStack(spacing: 2) {
                ForEach(["7 d", "30 d", "3 M", "6 M", "1 A"], id: \.self) { r in
                    let active = store.selectedHealthRange == r
                    Button {
                        AppHaptics.selection()
                        inspectedIndex = nil
                        inspectedFloat = nil
                        inspectedDate = nil
                        windowPageOffset = 0
                        store.selectedHealthRange = r
                    } label: {
                        Text(r.replacingOccurrences(of: " ", with: ""))
                            .font(.system(size: 11.5, weight: active ? .bold : .medium, design: .rounded))
                            .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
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
            .padding(3)
            .background(Capsule().fill(AiRedesignPalette.nestedTile))
            .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))

            CalendarAnchorButton(
                store: store,
                preferredTab: kind == .sleepDuration ? .sleep : .recovery,
                onDateSelected: { _ in
                    windowPageOffset = 0
                    inspectedIndex = nil
                    inspectedFloat = nil
                    inspectedDate = nil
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
                if window.canStepForward {
                    AppHaptics.selection()
                    inspectedIndex = nil
                    inspectedFloat = nil
                    inspectedDate = nil
                    windowPageOffset = max(0, windowPageOffset - 1)
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(window.canStepForward ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted.opacity(0.35))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(AiRedesignPalette.nestedTile))
                    .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(!window.canStepForward)
        }
    }

    private func weeklySleepDistributionCard(weekdaySleepAvgs: [(String, Double)]) -> some View {
        let maxHrs = max(weekdaySleepAvgs.map(\.1).max() ?? 9.0, 1.0)
        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Distribución semanal del sueño")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)

                HStack(spacing: 6) {
                    ForEach(weekdaySleepAvgs, id: \.0) { name, hrs in
                        let intensity = hrs > 0 ? min(max(hrs / maxHrs, 0.25), 1.0) : 0.12
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(hrs > 0 ? DetailSemanticColors.sleepBlue.opacity(intensity) : AiRedesignPalette.trackFill)
                                .frame(height: 18)
                            Text(name)
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(16)
        }
    }

    private func trendAnalysisCard(kind: HealthMetricKind) -> some View {
        let periods = [7, 14, 30, 90, 365]
        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Análisis de tendencias")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text("Comparando el período actual frente a tus medias históricas reales")
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)

                HStack {
                    Text("Período").frame(width: 82, alignment: .leading)
                    Text("Variación")
                    Spacer()
                    Text("Tendencia").frame(width: 90, alignment: .trailing)
                }
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(AiRedesignPalette.textMuted)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

                Divider().background(AiRedesignPalette.divider).padding(.horizontal, 16)

                ForEach(Array(periods.enumerated()), id: \.offset) { idx, p in
                    let pSeries = store.metricWindowSeries(for: kind, spanDays: p, windowPageOffset: 0)
                    let pReal = pSeries.realPoints

                    HStack {
                        Text(p == 365 ? "1 año" : "\(p) días")
                            .font(ImprovingFont.body(14))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 82, alignment: .leading)

                        if pReal.count >= 2, let latest = pReal.last {
                            let pAvg = pReal.reduce(0, +) / Double(pReal.count)
                            let delta = latest - pAvg
                            let sigThreshold: Double = switch kind {
                            case .hrv: 3.5
                            case .sleepDuration: 0.35
                            case .wristTemperature: 0.25
                            case .restingHeartRate: 1.5
                            case .respiratoryRate: 0.6
                            case .oxygenSaturation: 0.8
                            }
                            let isSignificant = abs(delta) >= sigThreshold
                            let lowerIsBetter = (kind == .restingHeartRate || kind == .respiratoryRate || kind == .wristTemperature)
                            let isGoodChange = lowerIsBetter ? (delta < 0) : (delta > 0)
                            let color: Color = !isSignificant
                                ? AiRedesignPalette.textSecondary
                                : (isGoodChange ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.hrCoral)
                            let deltaLabel: String = {
                                if kind == .sleepDuration {
                                    return String(format: "%+d min", Int((delta * 60).rounded()))
                                } else if kind == .wristTemperature {
                                    return ImprovingStore.formatTempDelta(delta, includeUnit: true)
                                } else {
                                    return String(format: "%+.1f %@", locale: AppFormatters.esLocale, delta, kind.unit)
                                }
                            }()

                            Text(deltaLabel)
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(color)

                            Spacer()

                            TrendSparklineWithBand(
                                optionalPoints: pSeries.values,
                                lineColor: color,
                                fillUnder: false
                            )
                            .frame(width: 86, height: 22)
                        } else {
                            Text("Sin datos suficientes")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Spacer()
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)

                    if idx < periods.count - 1 {
                        Divider().background(AiRedesignPalette.divider).padding(.horizontal, 16)
                    }
                }
            }
            .padding(.bottom, 4)
        }
    }
}

/// Unified collapsible, touch-interactive Night / Day measurements card inside `HealthMetricDetailScreen`
/// for VFC (HRV), Oxígeno en sangre (SpO₂), and Frecuencia respiratoria (FR).
private struct HealthMonitorContinuousReadingsCard: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let kind: HealthMetricKind
    let nightSeries: HealthMonitorVitalSeriesSnapshot
    let daySeries: HealthMonitorVitalSeriesSnapshot
    let session: SleepSessionDetail?

    @State private var isExpanded: Bool = false
    @State private var userPickedPeriod: VitalMonitoringPeriod? = nil

    private var availablePeriods: [VitalMonitoringPeriod] {
        var list: [VitalMonitoringPeriod] = []
        if !daySeries.samples.isEmpty { list.append(.day) }
        if !nightSeries.samples.isEmpty { list.append(.night) }
        return list
    }

    private var defaultPeriod: VitalMonitoringPeriod {
        !daySeries.samples.isEmpty ? .day : .night
    }

    private var selectedPeriod: VitalMonitoringPeriod {
        if let picked = userPickedPeriod, availablePeriods.contains(picked) {
            return picked
        }
        return defaultPeriod
    }

    private var accentColor: Color {
        switch kind {
        case .hrv: return DetailSemanticColors.recoveryGreen
        case .oxygenSaturation: return DetailSemanticColors.sleepBlue
        case .respiratoryRate: return AiRedesignPalette.primaryAccent
        default: return AiRedesignPalette.primaryAccent
        }
    }

    private var pillColors: (bg: Color, fg: Color) {
        switch kind {
        case .hrv: return (AiRedesignPalette.emeraldPillBg, AiRedesignPalette.emeraldPillFg)
        case .oxygenSaturation, .respiratoryRate: return (AiRedesignPalette.bluePillBg, AiRedesignPalette.bluePillFg)
        default: return (AiRedesignPalette.bluePillBg, AiRedesignPalette.bluePillFg)
        }
    }

    private var iconName: String {
        switch kind {
        case .hrv: return "heart.text.square"
        case .oxygenSaturation: return "drop"
        case .respiratoryRate: return "lungs"
        default: return "waveform.path.ecg"
        }
    }

    private var chartTab: OvernightVitalTab {
        switch kind {
        case .hrv: return .vfc
        case .oxygenSaturation: return .spo2
        case .respiratoryRate: return .fr
        default: return .vfc
        }
    }

    private var cardTitle: String {
        switch kind {
        case .hrv: return "Mediciones de VFC"
        case .oxygenSaturation: return "Mediciones de SpO₂"
        case .respiratoryRate: return "Mediciones de FR"
        default: return "Mediciones continuas"
        }
    }

    private var unitSuffix: String {
        switch kind {
        case .hrv: return "ms"
        case .oxygenSaturation: return "%"
        case .respiratoryRate: return "rpm"
        default: return kind.unit
        }
    }

    private var activeSeries: HealthMonitorVitalSeriesSnapshot {
        selectedPeriod == .night ? nightSeries : daySeries
    }

    private func formatSummaryValue(_ v: Double, compact: Bool = false) -> String {
        switch kind {
        case .oxygenSaturation:
            return compact
                ? String(format: "%.0f%%", locale: AppFormatters.esLocale, v)
                : String(format: "%.1f%%", locale: AppFormatters.esLocale, v)
        case .hrv:
            return compact
                ? String(format: "%.0f ms", locale: AppFormatters.esLocale, v)
                : String(format: "%.1f ms", locale: AppFormatters.esLocale, v)
        case .respiratoryRate:
            return String(format: "%.1f rpm", locale: AppFormatters.esLocale, v)
        default:
            return String(format: "%.1f %@", locale: AppFormatters.esLocale, v, unitSuffix)
        }
    }

    private func headerSubtitle(for active: HealthMonitorVitalSeriesSnapshot) -> String {
        let pts = active.samples
        guard !pts.isEmpty else { return "Noche y día" }
        let sorted = pts.map(\.value).sorted()
        let centerV = kind == .hrv
            ? sorted[sorted.count / 2]
            : (sorted.reduce(0, +) / Double(sorted.count))
        let centerLbl = kind == .hrv ? "Mediana" : "Media"
        let periodTag = active.period == .night ? "Noche" : "Día"
        let src = active.isHelio ? "Helio Strap" : active.sourceLabel
        return "\(periodTag) · \(centerLbl) \(formatSummaryValue(centerV)) · \(src)"
    }

    var body: some View {
        let _ = colorScheme
        let active = activeSeries
        let pts = active.samples
        let sortedVals = pts.map(\.value).sorted()
        let minV = sortedVals.first ?? 0
        let maxV = sortedVals.last ?? 0
        let avgV = sortedVals.isEmpty ? 0 : (sortedVals.reduce(0, +) / Double(sortedVals.count))
        let medV = sortedVals.isEmpty ? 0 : sortedVals[sortedVals.count / 2]
        let centerVal = (kind == .hrv) ? medV : avgV
        let pill = pillColors

        let swsSpans: [ClosedRange<Int64>] = {
            guard kind == .hrv, selectedPeriod == .night, store.hrvCalculationMethod == .whoop, let sess = session else {
                return []
            }
            return sess.stages
                .filter { $0.stage == .deep && $0.endEpochSec > $0.startEpochSec }
                .map { $0.startEpochSec...$0.endEpochSec }
        }()

        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: isExpanded ? 12 : 0) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                        if !isExpanded {
                            userPickedPeriod = nil
                        }
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: iconName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(pill.fg)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(pill.bg))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(cardTitle)
                                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text(headerSubtitle(for: active))
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineLimit(2)
                        }

                        Spacer(minLength: 4)

                        if !active.samples.isEmpty {
                            Text(active.isHelio ? "Helio Strap" : active.sourceLabel)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.bluePillFg)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                                .lineLimit(1)
                        }

                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    // Period Switcher Pills + SWS Indicator
                    HStack(spacing: 8) {
                        if availablePeriods.count > 1 {
                            ForEach(availablePeriods) { period in
                                let isSelected = (selectedPeriod == period)
                                let count = (period == .night ? nightSeries.samples.count : daySeries.samples.count)
                                Button {
                                    guard selectedPeriod != period else { return }
                                    AppHaptics.selection()
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                        userPickedPeriod = period
                                    }
                                } label: {
                                    Text("\(period.rawValue) (\(count))")
                                        .font(.system(size: 12, weight: isSelected ? .bold : .medium, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(isSelected ? pill.fg : AiRedesignPalette.textSecondary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            Group {
                                                if isSelected {
                                                    AiLiquidGlassCapsule(tint: pill.fg)
                                                } else {
                                                    Capsule()
                                                        .fill(AiRedesignPalette.nestedTile)
                                                        .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                                                }
                                            }
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        } else if let onlyPeriod = availablePeriods.first {
                            let count = (onlyPeriod == .night ? nightSeries.samples.count : daySeries.samples.count)
                            Text("\(onlyPeriod.rawValue) (\(count))")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(pill.fg)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(pill.bg))
                        }

                        Spacer()

                        if !swsSpans.isEmpty {
                            Text("Bandas SWS")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                        }
                    }

                    if kind == .hrv, selectedPeriod == .night, let lockStatus = store.morningLockDisplayStatus {
                        HStack(spacing: 5) {
                            Image(systemName: lockStatus.isFinal ? "lock.fill" : "clock.arrow.circlepath")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(lockStatus.isFinal ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.strainWarm)
                            Text(lockStatus.summary)
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(lockStatus.isFinal ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.strainWarm)
                        }
                    }

                    let refLineVal: Double? = {
                        guard !pts.isEmpty else { return nil }
                        if kind == .hrv && selectedPeriod == .night && store.dataAvailability.hasHrvData {
                            return store.hrvMs
                        }
                        return centerVal
                    }()

                    let refLineLbl: String? = {
                        guard let rv = refLineVal else { return nil }
                        let prefix = (kind == .hrv)
                            ? (selectedPeriod == .night ? "Mediana noche" : "Mediana día")
                            : (selectedPeriod == .night ? "Media noche" : "Media día")
                        return "\(prefix) \(formatSummaryValue(rv))"
                    }()

                    OvernightVitalChart(
                        tab: chartTab,
                        samples: pts,
                        primaryLegendLabel: active.isHelio ? "Amazfit Helio Strap" : active.sourceLabel,
                        referenceLineValue: refLineVal,
                        referenceLineLabel: refLineLbl,
                        highlightSpans: swsSpans,
                        highlightLegendLabel: swsSpans.isEmpty ? nil : "SWS (Profundo)",
                        isDaytimeMode: selectedPeriod == .day,
                        emptyMessageOverride: active.emptyHint,
                        accentOverride: accentColor
                    )

                    if !pts.isEmpty {
                        Divider().background(AiRedesignPalette.divider)

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mínima")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Text(formatSummaryValue(minV, compact: true))
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor((kind == .oxygenSaturation && minV < 92) ? DetailSemanticColors.hrCoral : AiRedesignPalette.textPrimary)
                            }
                            Spacer()
                            VStack(alignment: .center, spacing: 2) {
                                Text(kind == .hrv ? "Mediana" : "Media")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Text(formatSummaryValue(centerVal))
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(accentColor)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("Máxima")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Text(formatSummaryValue(maxV, compact: true))
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                            }
                        }
                    }

                    if AppDistributionChannel.supportsProprietaryWearableProtocols && kind == .hrv && selectedPeriod == .night && active.isHelio && pts.count <= 4 && !pts.isEmpty {
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                                .padding(.top, 1)
                            Text("La app oficial de Zepp solo exporta 2–4 muestras de VFC/noche a Apple Salud. Activa el «Modo directo completo (Auth Key)» en Ajustes → Amazfit Helio Strap para descargar toda la curva nocturna de VFC directamente desde la pulsera por BLE.")
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    }
                }
            }
            .padding(15)
        }
        .onChange(of: store.selectedDateIso) { _, _ in
            userPickedPeriod = nil
        }
    }
}
