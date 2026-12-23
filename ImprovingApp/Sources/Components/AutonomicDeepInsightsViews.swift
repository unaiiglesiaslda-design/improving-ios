import SwiftUI

// MARK: - 1. Nocturnal HR Curve Morphology & Truly Restorative Sleep Card (Placed inside Sueño)

struct NocturnalHrMorphologyCard: View {
    var store: ImprovingStore
    var backgroundColor: Color? = nil

    private var mentalViolet: Color { Color(hex: 0x8B7BFF) }

    var body: some View {
        let report = store.nocturnalHrMorphology(for: store.selectedDateIso)

        BevelCard(cornerRadius: 20, backgroundColor: backgroundColor ?? BevelColors.card) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(BevelColors.periwinkleStart)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(BevelColors.periwinkleStart.opacity(0.16)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Curva nocturna de FC")
                            .font(ImprovingFont.cardTitle(15.5))
                            .foregroundColor(BevelColors.textPrimary)
                        Text(report != nil ? "Morfología y sueño verdaderamente restaurador" : "Análisis de descenso cardíaco nocturno")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }

                    Spacer(minLength: 4)

                    if let r = report {
                        HStack(spacing: 4) {
                            Image(systemName: r.pattern.icon)
                                .font(.system(size: 10, weight: .bold))
                            Text(r.pattern.title)
                                .font(ImprovingFont.microLabel(9.5))
                        }
                        .foregroundColor(Color(hex: r.pattern.accentHex))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(Color(hex: r.pattern.accentHex).opacity(0.15)))
                    }
                }

                if let r = report {
                    // Nocturnal HR curve with restorative zone band, nadir pin & silent arousal markers
                    NocturnalHrCurveCanvas(report: r)
                        .frame(height: 126)

                    // 2x2 KPI grid (100% real measured metrics)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        nocturnalKpiCell(
                            label: "Sueño restaurador",
                            value: r.restorativeFormatted,
                            detail: "\(r.restorativePct)% del tiempo dormido",
                            accent: r.restorativePct >= 65 ? BevelColors.greenPrimary : (r.restorativePct >= 45 ? BevelColors.amberStart : BevelColors.coralHigh)
                        )

                        nocturnalKpiCell(
                            label: "Dip nocturno",
                            value: r.dipPct.map { String(format: "%.1f%%", locale: Locale(identifier: "es_ES"), $0) } ?? "--",
                            detail: r.dipClass?.shortBadge ?? "Requiere FC diurna",
                            accent: r.dipClass.map { Color(hex: $0.accentHex) } ?? BevelColors.textMuted
                        )

                        nocturnalKpiCell(
                            label: "Tiempo al mínimo",
                            value: r.minutesToNadirFormatted,
                            detail: "\(Int(r.nadirHrBpm.rounded())) ppm a las \(r.nadirTimeLabel) (\(Int((r.nadirFractionOfNight * 100).rounded()))%)",
                            accent: BevelColors.skyBlue
                        )

                        nocturnalKpiCell(
                            label: "Micro-despertares",
                            value: "\(r.silentArousalsCount)",
                            detail: r.silentArousalsCount == 0
                                ? "Sin picos autonómicos ocultos"
                                : (r.hasHighDensitySampling ? "Picos ocultos (5 min)" : "Picos detectados"),
                            accent: r.silentArousalsCount <= 1 ? BevelColors.greenPrimary : (r.silentArousalsCount <= 3 ? BevelColors.amberStart : BevelColors.coralHigh)
                        )
                    }

                    // Concise honest takeaway grounded in real curve morphology
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.pattern.shortHint)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textPrimary.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)

                        if r.delayedRecoveryMinutes >= 75 {
                            let dh = r.delayedRecoveryMinutes / 60
                            let dm = r.delayedRecoveryMinutes % 60
                            let dTxt = dh > 0 ? "\(dh)h \(String(format: "%02d", dm))m" : "\(dm) min"
                            Text("Tu pulso tardó \(dTxt) en bajar a tu zona restauradora (≤ \(Int(r.restorativeThresholdBpm.rounded())) ppm). Fuente: \(r.sourceLabel).")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            let riseTxt = r.preWakeRiseBpm >= 1.5
                                ? String(format: " · Subida pre-despertar +%.0f ppm", locale: Locale(identifier: "es_ES"), r.preWakeRiseBpm)
                                : ""
                            Text("Zona restauradora ≤ \(Int(r.restorativeThresholdBpm.rounded())) ppm\(riseTxt) · Fuente: \(r.sourceLabel).")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
                } else {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "moon.zzz")
                            .font(.system(size: 14))
                            .foregroundColor(BevelColors.textMuted)
                            .padding(.top, 1)
                        Text("Se necesitan al menos 6 lecturas reales de FC durante el sueño (mín. 90 min) para calcular el Dip %, la morfología de la curva y las horas restauradoras.")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
                }
            }
            .padding(16)
        }
    }

    private func nocturnalKpiCell(label: String, value: String, detail: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(ImprovingFont.microLabel(9.5))
                .foregroundColor(BevelColors.textMuted)
                .lineLimit(1)
            Text(value)
                .font(ImprovingFont.cardTitle(16))
                .monospacedDigit()
                .foregroundColor(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(detail)
                .font(ImprovingFont.caption(10.5))
                .foregroundColor(BevelColors.textSecondary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10.5)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(BevelColors.cardSubtle))
    }
}

private struct NocturnalHrCurveCanvas: View {
    let report: NocturnalHrMorphologyReport

    var body: some View {
        let pts = report.points
        let minHrRaw = min(pts.map(\.hrBpm).min() ?? 45, report.restorativeThresholdBpm)
        let maxHrRaw = max(pts.map(\.hrBpm).max() ?? 75, report.restorativeThresholdBpm + 4)
        let minHr = max(30, floor(minHrRaw - 4))
        let maxHr = ceil(maxHrRaw + 4)
        let hrSpan = max(maxHr - minHr, 10)
        let maxElapsed = max(pts.last?.elapsedMinutes ?? 1, 1)

        VStack(spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let padTop: CGFloat = 14
                let padBot: CGFloat = 8
                let plotH = max(h - padTop - padBot, 20)

                let xFor: (Double) -> CGFloat = { elapsed in
                    CGFloat(elapsed / maxElapsed) * w
                }
                let yFor: (Double) -> CGFloat = { bpm in
                    let frac = (bpm - minHr) / hrSpan
                    return padTop + plotH * CGFloat(1.0 - min(max(frac, 0), 1))
                }
                let threshY = yFor(report.restorativeThresholdBpm)

                ZStack {
                    Canvas { ctx, _ in
                        // Restorative zone shaded band below threshold
                        let restRect = CGRect(x: 0, y: threshY, width: w, height: max(0, h - padBot - threshY))
                        ctx.fill(Path(restRect), with: .color(BevelColors.greenPrimary.opacity(0.11)))

                        // Dashed restorative threshold line
                        var dashPath = Path()
                        dashPath.move(to: CGPoint(x: 0, y: threshY))
                        dashPath.addLine(to: CGPoint(x: w, y: threshY))
                        ctx.stroke(
                            dashPath,
                            with: .color(BevelColors.greenPrimary.opacity(0.55)),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                        )

                        // Smooth nocturnal HR curve
                        guard pts.count >= 2 else { return }
                        var linePath = Path()
                        var fillPath = Path()
                        let firstPt = CGPoint(x: xFor(pts[0].elapsedMinutes), y: yFor(pts[0].hrBpm))
                        linePath.move(to: firstPt)
                        fillPath.move(to: CGPoint(x: firstPt.x, y: h - padBot))
                        fillPath.addLine(to: firstPt)

                        for i in 1..<pts.count {
                            let prev = CGPoint(x: xFor(pts[i - 1].elapsedMinutes), y: yFor(pts[i - 1].hrBpm))
                            let curr = CGPoint(x: xFor(pts[i].elapsedMinutes), y: yFor(pts[i].hrBpm))
                            let midX = (prev.x + curr.x) * 0.5
                            let c1 = CGPoint(x: midX, y: prev.y)
                            let c2 = CGPoint(x: midX, y: curr.y)
                            linePath.addCurve(to: curr, control1: c1, control2: c2)
                            fillPath.addCurve(to: curr, control1: c1, control2: c2)
                        }
                        if let last = pts.last {
                            fillPath.addLine(to: CGPoint(x: xFor(last.elapsedMinutes), y: h - padBot))
                            fillPath.closeSubpath()
                        }

                        ctx.fill(
                            fillPath,
                            with: .linearGradient(
                                Gradient(colors: [BevelColors.periwinkleStart.opacity(0.28), BevelColors.periwinkleStart.opacity(0.02)]),
                                startPoint: CGPoint(x: 0, y: padTop),
                                endPoint: CGPoint(x: 0, y: h - padBot)
                            )
                        )
                        ctx.stroke(
                            linePath,
                            with: .color(BevelColors.periwinkleStart),
                            style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                        )

                        // Silent autonomic arousal markers
                        for p in pts where p.isSilentArousal {
                            let pt = CGPoint(x: xFor(p.elapsedMinutes), y: yFor(p.hrBpm))
                            let dotRect = CGRect(x: pt.x - 3, y: pt.y - 3, width: 6, height: 6)
                            ctx.fill(Path(ellipseIn: dotRect), with: .color(BevelColors.coralHigh))
                        }

                        // Nadir glowing marker
                        let nadirX = xFor(Double(report.minutesToNadir))
                        let nadirY = yFor(report.nadirHrBpm)
                        let halo = CGRect(x: nadirX - 7, y: nadirY - 7, width: 14, height: 14)
                        ctx.fill(Path(ellipseIn: halo), with: .color(BevelColors.greenPrimary.opacity(0.28)))
                        let core = CGRect(x: nadirX - 3.8, y: nadirY - 3.8, width: 7.6, height: 7.6)
                        ctx.fill(Path(ellipseIn: core), with: .color(BevelColors.greenPrimary))
                    }

                    // Top-left & top-right scale annotations
                    VStack {
                        HStack {
                            Text("\(Int(maxHr)) ppm")
                                .font(ImprovingFont.microLabel(9))
                                .foregroundColor(BevelColors.textMuted)
                            Spacer()
                            HStack(spacing: 4) {
                                Circle().fill(BevelColors.greenPrimary).frame(width: 6, height: 6)
                                Text("Mín \(Int(report.nadirHrBpm.rounded())) ppm · \(report.nadirTimeLabel)")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.greenPrimary)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(BevelColors.greenSoftBg))
                        }
                        Spacer()
                        HStack {
                            Text("\(Int(minHr)) ppm")
                                .font(ImprovingFont.microLabel(9))
                                .foregroundColor(BevelColors.textMuted)
                            Spacer()
                            Text("Zona restauradora")
                                .font(ImprovingFont.microLabel(8.5))
                                .foregroundColor(BevelColors.greenPrimary.opacity(0.85))
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                }
            }

            HStack {
                Text(pts.first.map { AutonomicDeepInsightsEngine.formatMinute($0.minuteOfDay) } ?? "")
                Spacer()
                Text(report.nadirTimeLabel)
                    .foregroundColor(BevelColors.greenPrimary)
                Spacer()
                Text(pts.last.map { AutonomicDeepInsightsEngine.formatMinute($0.minuteOfDay) } ?? "")
            }
            .font(ImprovingFont.microLabel(9.5))
            .monospacedDigit()
            .foregroundColor(BevelColors.textMuted)
        }
    }
}

// MARK: - 2. Mental vs. Physical Stress Sibling Dial, Home Card & Detail Screen

struct MentalPhysicalStressDial: View {
    let report: MentalPhysicalStressReport
    var size: CGFloat = 96
    var isHeroGauge: Bool = false

    private static let mentalViolet = Color(hex: 0x8B7BFF)
    private static let mentalVioletSoft = Color(hex: 0xA89BFF)
    private static let physicalCoral = Color(hex: 0xF97316)
    private static let physicalAmber = Color(hex: 0xF5A623)

    var body: some View {
        let hasData = report.hasData
        let combinedLoadFrac: Double = {
            guard hasData else { return 0 }
            let peakVal = max(report.mentalStressScore, report.physicalLoadScore)
            let weighted = Double(report.mentalStressScore) * 0.55 + Double(report.physicalLoadScore) * 0.45
            return min(max(max(weighted, Double(peakVal) * 0.72) / 100.0, 0.08), 1.0)
        }()
        let mentalPortion = hasData && report.activeStressMinutes > 0
            ? Double(report.mentalSharePct) / 100.0
            : 0.5

        let statusColor: Color = {
            guard hasData else { return BevelColors.textMuted }
            switch report.dominantLabel {
            case "Mental": return Self.mentalViolet
            case "Físico": return Self.physicalCoral
            case "Equilibrio": return BevelColors.skyBlue
            default: return BevelColors.tealLow
            }
        }()

        ZStack {
            Circle()
                .fill(BevelColors.isDarkMode ? Color(hex: 0x2B2E3D, alpha: 0.78) : Color(hex: 0xF1F4FA))
                .overlay(
                    Circle().strokeBorder(
                        LinearGradient(
                            colors: [Self.mentalViolet.opacity(0.32), Self.physicalCoral.opacity(0.28)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.1
                    )
                )

            Canvas { ctx, canvasSize in
                let totalTicks = isHeroGauge ? 56 : 36
                let startDeg = 132.0
                let sweepTotal = 276.0
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                let outerR = min(canvasSize.width, canvasSize.height) / 2 - 6
                let innerR = outerR - (isHeroGauge ? 13 : 8)
                let litTicks = hasData
                    ? max(Int((combinedLoadFrac * Double(totalTicks)).rounded()), report.activeStressMinutes > 0 ? 2 : 1)
                    : -1
                let mentalTicks = litTicks > 0
                    ? Int((Double(litTicks) * mentalPortion).rounded())
                    : 0

                if isHeroGauge {
                    let innerCircleR = innerR - 6
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: center.x - innerCircleR, y: center.y - innerCircleR, width: innerCircleR * 2, height: innerCircleR * 2)),
                        with: .color(Self.mentalViolet.opacity(0.20)),
                        lineWidth: 1
                    )
                }

                for i in 0..<totalTicks {
                    let t = Double(i) / Double(max(totalTicks - 1, 1))
                    let deg = startDeg + t * sweepTotal
                    let rad = deg * .pi / 180.0
                    let p1 = CGPoint(x: center.x + CGFloat(cos(rad)) * innerR, y: center.y + CGFloat(sin(rad)) * innerR)
                    let p2 = CGPoint(x: center.x + CGFloat(cos(rad)) * outerR, y: center.y + CGFloat(sin(rad)) * outerR)

                    var tickPath = Path()
                    tickPath.move(to: p1)
                    tickPath.addLine(to: p2)

                    let color: Color
                    if !hasData || i >= litTicks {
                        color = BevelColors.isDarkMode ? Color.white.opacity(0.11) : Color.black.opacity(0.08)
                    } else if report.activeStressMinutes < 10 {
                        color = BevelColors.tealLow
                    } else if i < mentalTicks {
                        color = i == mentalTicks - 1 ? Self.mentalVioletSoft : Self.mentalViolet
                    } else {
                        color = i == litTicks - 1 ? Self.physicalCoral : Self.physicalAmber
                    }

                    ctx.stroke(
                        tickPath,
                        with: .color(color),
                        style: StrokeStyle(lineWidth: isHeroGauge ? 2.8 : 2.1, lineCap: .round)
                    )
                }
            }

            VStack(spacing: isHeroGauge ? 3 : 1) {
                if hasData {
                    Text("\(report.mentalStressScore)")
                        .font(ImprovingFont.metricHero(isHeroGauge ? 40 : 21))
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                    Text(report.dominantLabel)
                        .font(ImprovingFont.caption(isHeroGauge ? 13 : 9.5))
                        .fontWeight(.semibold)
                        .foregroundColor(statusColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else {
                    Text("--")
                        .font(ImprovingFont.metricHero(isHeroGauge ? 34 : 20))
                        .foregroundColor(BevelColors.textMuted)
                    Text("Sin datos")
                        .font(ImprovingFont.caption(isHeroGauge ? 12 : 9))
                        .foregroundColor(BevelColors.textMuted)
                }
            }
            .padding(.horizontal, 6)
        }
        .frame(width: size, height: size)
    }
}

struct MentalPhysicalStressHomeCard: View {
    var store: ImprovingStore
    let showSectionHeader: Bool
    let onTap: () -> Void

    private static let mentalViolet = Color(hex: 0x8B7BFF)
    private static let physicalCoral = Color(hex: 0xF97316)

    var body: some View {
        let report = store.mentalPhysicalStress(for: store.selectedDateIso)
        let hasData = report.hasData
        let latestPeak = report.peaks.last

        VStack(alignment: .leading, spacing: showSectionHeader ? 12 : 0) {
            if showSectionHeader {
                Text("Estrés Mental y Físico")
                    .font(ImprovingFont.sectionTitle(18.5))
                    .foregroundColor(BevelColors.textPrimary)
            }

            Button(action: onTap) {
                BevelCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 11) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        // Subtle twin-dot emblem differentiating it from the single green dot on "Estrés de hoy"
                                        HStack(spacing: 2.5) {
                                            Circle()
                                                .fill(hasData ? Self.mentalViolet : BevelColors.textMuted)
                                                .frame(width: 6.5, height: 6.5)
                                            Circle()
                                                .fill(hasData ? Self.physicalCoral : BevelColors.textMuted.opacity(0.6))
                                                .frame(width: 6.5, height: 6.5)
                                        }
                                        Text("Estrés mental y físico")
                                            .font(ImprovingFont.cardTitle(15.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.88)
                                    }
                                    Text(
                                        hasData
                                            ? (store.dayOffset == 0
                                                ? (report.lastSampleTimeLabel.map { "Separado por movimiento · \($0)" } ?? "Separado por movimiento")
                                                : "\(report.mentalSharePct)% mental · \(report.physicalSharePct)% físico")
                                            : "Sin mediciones suficientes este día"
                                    )
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textMuted)
                                }

                                HStack(spacing: 14) {
                                    statCol(
                                        val: hasData ? MentalPhysicalStressReport.formatCompactDuration(report.mentalStressMinutes) : "--",
                                        label: "Mental",
                                        color: hasData ? Self.mentalViolet : BevelColors.textMuted
                                    )
                                    Rectangle().fill(BevelColors.divider).frame(width: 1, height: 34)
                                    statCol(
                                        val: hasData ? MentalPhysicalStressReport.formatCompactDuration(report.physicalLoadMinutes) : "--",
                                        label: "Físico",
                                        color: hasData ? Self.physicalCoral : BevelColors.textMuted
                                    )
                                    Rectangle().fill(BevelColors.divider).frame(width: 1, height: 34)
                                    statCol(
                                        val: hasData ? "\(report.peaks.count)" : "--",
                                        label: "Picos",
                                        color: hasData
                                            ? (report.peaks.isEmpty ? BevelColors.tealLow : BevelColors.coralHigh)
                                            : BevelColors.textMuted
                                    )
                                }
                            }
                            Spacer()
                            ZStack(alignment: .topTrailing) {
                                MentalPhysicalStressDial(
                                    report: report,
                                    size: 96,
                                    isHeroGauge: false
                                )
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(BevelColors.textMuted)
                                    .offset(x: 4, y: -6)
                            }
                        }

                        // Compact dual-channel balance ribbon (subtle differentiation from classic Stress card)
                        if hasData && report.activeStressMinutes > 0 {
                            GeometryReader { geo in
                                let totalW = max(geo.size.width, 1)
                                let mW = max(6, totalW * CGFloat(report.mentalSharePct) / 100.0)
                                HStack(spacing: 2) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Self.mentalViolet)
                                        .frame(width: min(mW, totalW - 6))
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Self.physicalCoral)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .frame(height: 5)
                        }

                        if let pk = latestPeak {
                            HStack(spacing: 6) {
                                Image(systemName: "brain.head.profile")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(Self.mentalViolet)
                                Text("Pico en reposo \(pk.timeRangeLabel) · +\(Int(pk.excessHrBpm.rounded())) ppm sentado\(pk.contextHint.map { " · \($0)" } ?? "")")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Self.mentalViolet.opacity(0.11)))
                        }
                    }
                    .padding(16)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func statCol(val: String, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(val)
                .font(ImprovingFont.cardTitle(16))
                .monospacedDigit()
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label)
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(BevelColors.textMuted)
        }
    }
}

struct EstresMentalFisicoScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    @State private var inspectedBin: MentalPhysicalStressBin? = nil

    private static let mentalViolet = Color(hex: 0x8B7BFF)
    private static let physicalCoral = Color(hex: 0xF97316)

    var body: some View {
        let report = store.mentalPhysicalStress(for: store.selectedDateIso)
        let hasData = report.hasData

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AtmosphericHeroHeader(
                    title: "Estrés Mental y Físico",
                    subtitle: store.fullDateLabel,
                    style: .stress,
                    onBack: onBack,
                    onPrevDay: {
                        inspectedBin = nil
                        store.shiftDay(1)
                    },
                    onNextDay: {
                        if store.dayOffset > 0 {
                            inspectedBin = nil
                            store.shiftDay(-1)
                        }
                    },
                    canGoNextDay: store.dayOffset > 0
                ) {
                    VStack(spacing: 10) {
                        MentalPhysicalStressDial(report: report, size: 176, isHeroGauge: true)

                        if hasData {
                            Text("Mental \(report.mentalSharePct)% · Físico \(report.physicalSharePct)% · Basal sentado \(Int(report.quietBaselineHrBpm.rounded())) ppm")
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
                            icon: "brain.head.profile",
                            title: "Estrés mental (reposo)",
                            value: hasData ? MentalPhysicalStressReport.formatCompactDuration(report.mentalStressMinutes) : "--",
                            unit: hasData ? "\(report.mentalStressScore)/100" : ""
                        )
                        HeaderedMetricCard(
                            icon: "figure.walk",
                            title: "Carga física (mov.)",
                            value: hasData ? MentalPhysicalStressReport.formatCompactDuration(report.physicalLoadMinutes) : "--",
                            unit: hasData ? "\(report.physicalLoadScore)/100" : ""
                        )
                    }

                    LiveAiCoachingCard(section: .estres, store: store)

                    // 24h Dual-channel Mental vs. Physical Timeline
                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Línea temporal 24 h")
                                        .font(ImprovingFont.cardTitle(15.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text(inspectedBin.map { b in
                                        "\(AutonomicDeepInsightsEngine.formatMinute(b.minuteOfDay)) · \(b.channel.label) · \(Int(b.hrBpm.rounded())) ppm (\(b.steps) pasos)"
                                    } ?? "Toca o desliza sobre las barras para inspeccionar cada bloque de 5 min")
                                        .font(ImprovingFont.caption(11.5))
                                        .monospacedDigit()
                                        .foregroundColor(inspectedBin != nil ? BevelColors.textPrimary : BevelColors.textMuted)
                                }
                                Spacer()
                            }

                            if hasData {
                                MentalPhysicalTimelineChart(bins: report.bins, inspectedBin: $inspectedBin)
                                    .frame(height: 138)

                                HStack(spacing: 14) {
                                    legendDot(color: Self.mentalViolet, label: "Mental (quieto)")
                                    legendDot(color: Self.physicalCoral, label: "Físico (mov.)")
                                    legendDot(color: BevelColors.tealLow, label: "Calma")
                                    legendDot(color: BevelColors.periwinkleStart.opacity(0.7), label: "Sueño")
                                }
                            } else {
                                Text("Aún no hay suficientes mediciones intradía en esta fecha para separar estrés mental de carga física.")
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .padding(.vertical, 12)
                            }
                        }
                        .padding(16)
                    }

                    // Detected Non-Metabolic (Quiet) Stress Peaks
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Picos de estrés mental en reposo")
                                .font(ImprovingFont.sectionTitle(17.5))
                                .foregroundColor(BevelColors.textPrimary)
                            Spacer()
                            if hasData {
                                Text("\(report.peaks.count) detectado(s)")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textMuted)
                            }
                        }

                        if !hasData {
                            BevelCard(cornerRadius: 18) {
                                Text("Sin datos intradía suficientes para detectar picos en reposo.")
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(15)
                            }
                        } else if report.peaks.isEmpty {
                            BevelCard(cornerRadius: 18) {
                                HStack(spacing: 10) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.system(size: 16))
                                        .foregroundColor(BevelColors.greenPrimary)
                                    Text("Sin picos sostenidos de estrés no-metabólico hoy: tu pulso en reposo se ha mantenido tranquilo cuando no te movías.")
                                        .font(ImprovingFont.body(13))
                                        .foregroundColor(BevelColors.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(15)
                            }
                        } else {
                            ForEach(report.peaks) { peak in
                                BevelCard(cornerRadius: 18) {
                                    VStack(alignment: .leading, spacing: 7) {
                                        HStack {
                                            HStack(spacing: 7) {
                                                Circle().fill(Self.mentalViolet).frame(width: 8, height: 8)
                                                Text(peak.timeRangeLabel)
                                                    .font(ImprovingFont.cardTitle(15))
                                                    .monospacedDigit()
                                                    .foregroundColor(BevelColors.textPrimary)
                                                Text("· \(peak.durationMinutes) min")
                                                    .font(ImprovingFont.caption(12.5))
                                                    .foregroundColor(BevelColors.textSecondary)
                                            }
                                            Spacer()
                                            Text("+\(Int(peak.excessHrBpm.rounded())) ppm")
                                                .font(ImprovingFont.caption(12))
                                                .fontWeight(.bold)
                                                .monospacedDigit()
                                                .foregroundColor(Self.mentalViolet)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 4)
                                                .background(Capsule().fill(Self.mentalViolet.opacity(0.16)))
                                        }

                                        Text("FC media \(Int(peak.avgHrBpm.rounded())) ppm con solo \(peak.stepsInWindow) pasos (sin actividad física).")
                                            .font(ImprovingFont.caption(12.5))
                                            .foregroundColor(BevelColors.textSecondary)

                                        if let hint = peak.contextHint {
                                            HStack(spacing: 5) {
                                                Image(systemName: "link")
                                                    .font(.system(size: 10.5, weight: .semibold))
                                                    .foregroundColor(BevelColors.skyBlue)
                                                Text(hint)
                                                    .font(ImprovingFont.caption(11.5))
                                                    .fontWeight(.semibold)
                                                    .foregroundColor(BevelColors.skyBlue)
                                            }
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4.5)
                                            .background(Capsule().fill(BevelColors.skySoftBg))
                                        }
                                    }
                                    .padding(14)
                                }
                            }
                        }
                    }

                    // Transparent Scientific Methodology Note
                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 13))
                                    .foregroundColor(BevelColors.textSecondary)
                                Text("Cómo se separa (100% señal real)")
                                    .font(ImprovingFont.cardTitle(14))
                                    .foregroundColor(BevelColors.textPrimary)
                            }
                            Text("Cada bloque de 5 minutos cruza tu FC y RMSSD/Baevsky con tu acelerómetro, pasos, calorías activas y entrenamientos (\(report.sourceLabel)). Si tu pulso sube ≥ +9 ppm sobre tu basal en reposo (\(Int(report.quietBaselineHrBpm.rounded())) ppm) sin moverte, se clasifica como estrés mental/no-metabólico; si hay pasos, movimiento o entreno, como carga física.")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(15)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 140)
        }
        .background(BevelColors.canvas)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4.5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(ImprovingFont.caption(11))
                .foregroundColor(BevelColors.textSecondary)
        }
    }
}

private struct MentalPhysicalTimelineChart: View {
    let bins: [MentalPhysicalStressBin]
    @Binding var inspectedBin: MentalPhysicalStressBin?

    private static let mentalViolet = Color(hex: 0x8B7BFF)
    private static let physicalCoral = Color(hex: 0xF97316)

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                Canvas { ctx, size in
                    let barW = max(size.width / 288.0, 1.5)
                    for b in bins {
                        let x = (CGFloat(b.minuteOfDay) / 1440.0) * size.width
                        let barH = max(4, CGFloat(min(max(b.intensity, 6), 100) / 100.0) * (size.height - 6))
                        let rect = CGRect(x: x, y: size.height - barH, width: max(barW, 2.2), height: barH)
                        let color: Color = switch b.channel {
                        case .mental: Self.mentalViolet
                        case .physical: Self.physicalCoral
                        case .calm: BevelColors.tealLow.opacity(0.62)
                        case .sleep: BevelColors.periwinkleStart.opacity(0.35)
                        }
                        let isSelected = inspectedBin?.minuteOfDay == b.minuteOfDay
                        ctx.fill(
                            Path(roundedRect: rect, cornerRadius: 1.5),
                            with: .color(isSelected ? Color.white : color)
                        )
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let frac = min(max(value.location.x / max(w, 1), 0), 1)
                            let targetMod = Int((frac * 1440.0).rounded())
                            if let nearest = bins.min(by: { abs($0.minuteOfDay - targetMod) < abs($1.minuteOfDay - targetMod) }),
                               abs(nearest.minuteOfDay - targetMod) <= 25 {
                                inspectedBin = nearest
                            }
                        }
                )
                .frame(width: w, height: h)
            }

            HStack {
                Text("00:00")
                Spacer()
                Text("06:00")
                Spacer()
                Text("12:00")
                Spacer()
                Text("18:00")
                Spacer()
                Text("24:00")
            }
            .font(ImprovingFont.microLabel(9.5))
            .monospacedDigit()
            .foregroundColor(BevelColors.textMuted)
        }
    }
}

// MARK: - 3. HRV Stability (CV% 7d), False-Green Parasympathetic Saturation & Peak Window Card (Placed inside VFC)

struct HrvStabilityAndPeakCard: View {
    var store: ImprovingStore

    var body: some View {
        let report = store.hrvStabilityAndPeak(for: store.selectedDateIso)
        let stateColor = Color(hex: report.readinessState.accentHex)

        BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: report.isPossibleParasympatheticSaturation
                          ? "exclamationmark.triangle.fill"
                          : (report.isPeakSupercompensationWindow ? "bolt.circle.fill" : "waveform.path.ecg"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(stateColor)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(stateColor.opacity(0.16)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Estabilidad de VFC (CV% 7 d)")
                            .font(ImprovingFont.cardTitle(15.5))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("Adaptación autonómica, falso verde y ventana de pico")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textSecondary)
                    }

                    Spacer(minLength: 4)

                    Text(report.readinessState.title)
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(stateColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(stateColor.opacity(0.15)))
                }

                if report.hasEnoughDataForCv, let cv = report.lnHrvCvPct7d, let band = report.stabilityBand {
                    // Prominent False-Green or Peak Window Callout
                    if report.isPossibleParasympatheticSaturation || report.isPeakSupercompensationWindow {
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: report.isPossibleParasympatheticSaturation ? "exclamationmark.shield.fill" : "sparkles")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(stateColor)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(report.headline)
                                    .font(ImprovingFont.cardTitle(13.5))
                                    .foregroundColor(stateColor)
                                Text(report.detailMessage)
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textPrimary.opacity(0.92))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(stateColor.opacity(0.13)))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(stateColor.opacity(0.35), lineWidth: 0.9))
                    }

                    // 3 Key Real Metrics Row
                    HStack(spacing: 10) {
                        metricChip(
                            label: "CV% 7d (ln)",
                            value: String(format: "%.1f%%", locale: Locale(identifier: "es_ES"), cv),
                            sub: band.title,
                            color: Color(hex: band.accentHex)
                        )
                        metricChip(
                            label: "Z-Score 30d",
                            value: report.todayLnZScore.map { String(format: "%+.1f σ", locale: Locale(identifier: "es_ES"), $0) } ?? "--",
                            sub: report.todayHrvMs.map { "Hoy \(Int($0.rounded())) ms" } ?? "Sin hoy",
                            color: BevelColors.textPrimary
                        )
                        metricChip(
                            label: "Media 7d / 30d",
                            value: {
                                let m7 = report.rawMean7dMs.map { "\(Int($0.rounded()))" } ?? "--"
                                let m30 = report.rawMean30dMs.map { "\(Int($0.rounded()))" } ?? "--"
                                return "\(m7) / \(m30)"
                            }(),
                            sub: "\(report.validDays7d) noches reales",
                            color: BevelColors.skyBlue
                        )
                    }

                    // CV% Stability Spectrum Bar (0% ... 15%)
                    VStack(alignment: .leading, spacing: 5) {
                        GeometryReader { geo in
                            let w = max(geo.size.width, 1)
                            let clamped = min(max(cv / 15.0, 0.02), 0.98)
                            ZStack(alignment: .leading) {
                                HStack(spacing: 2) {
                                    RoundedRectangle(cornerRadius: 3).fill(BevelColors.greenPrimary).frame(width: w * (5.0 / 15.0))
                                    RoundedRectangle(cornerRadius: 3).fill(BevelColors.skyBlue).frame(width: w * (3.0 / 15.0))
                                    RoundedRectangle(cornerRadius: 3).fill(BevelColors.amberStart).frame(width: w * (3.5 / 15.0))
                                    RoundedRectangle(cornerRadius: 3).fill(BevelColors.coralHigh).frame(maxWidth: .infinity)
                                }
                                .frame(height: 6)

                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 12, height: 12)
                                    .overlay(Circle().strokeBorder(Color(hex: band.accentHex), lineWidth: 2.5))
                                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                                    .offset(x: max(0, min(w - 12, w * CGFloat(clamped) - 6)))
                            }
                        }
                        .frame(height: 14)

                        HStack {
                            Text("0% Muy estable")
                            Spacer()
                            Text("5–8% Normal")
                            Spacer()
                            Text(">11% Inestable")
                        }
                        .font(ImprovingFont.microLabel(9))
                        .foregroundColor(BevelColors.textMuted)
                    }

                    // 7-day Real HRV Consistency Bars
                    if report.points7d.count >= 4 {
                        let maxV = max(report.points7d.map(\.hrvMs).max() ?? 100, 20)
                        let meanV = report.rawMean7dMs ?? (maxV * 0.6)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Consistencia diaria (últimos 7 días)")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.textSecondary)
                                Spacer()
                                Text("Media \(Int(meanV.rounded())) ms")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textMuted)
                            }
                            HStack(alignment: .bottom, spacing: 6) {
                                ForEach(report.points7d) { pt in
                                    let frac = min(max(pt.hrvMs / maxV, 0.18), 1.0)
                                    let barColor = abs(pt.hrvMs - meanV) / max(meanV, 1) > 0.22
                                        ? BevelColors.amberStart
                                        : Color(hex: band.accentHex)
                                    VStack(spacing: 4) {
                                        Text("\(Int(pt.hrvMs.rounded()))")
                                            .font(ImprovingFont.microLabel(8.5))
                                            .monospacedDigit()
                                            .foregroundColor(BevelColors.textMuted)
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(barColor.opacity(0.85))
                                            .frame(height: max(12, CGFloat(frac) * 44))
                                        Text(pt.dayShortLabel)
                                            .font(ImprovingFont.microLabel(9.5))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                        }
                        .padding(11)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(BevelColors.cardSubtle))
                    }

                    if !report.isPossibleParasympatheticSaturation && !report.isPeakSupercompensationWindow {
                        Text(report.detailMessage)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !report.triggers.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(report.triggers, id: \.self) { trig in
                                    Text(trig)
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(stateColor)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(stateColor.opacity(0.14)))
                                }
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(report.detailMessage)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        ProgressView(value: Double(report.validDays7d), total: 4.0)
                            .tint(BevelColors.skyBlue)
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
                }
            }
            .padding(16)
        }
    }

    private func metricChip(label: String, value: String, sub: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(label)
                .font(ImprovingFont.microLabel(8.5))
                .foregroundColor(BevelColors.textMuted)
                .lineLimit(1)
            Text(value)
                .font(ImprovingFont.cardTitle(15))
                .monospacedDigit()
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(sub)
                .font(ImprovingFont.caption(10))
                .foregroundColor(BevelColors.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9.5)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
    }
}
