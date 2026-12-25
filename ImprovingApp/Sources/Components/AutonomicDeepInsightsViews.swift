import SwiftUI

// MARK: - 1. Nocturnal HR Curve Morphology & Truly Restorative Sleep Card (Placed inside Sueño)

struct NocturnalHrMorphologyCard: View {
    var store: ImprovingStore
    var backgroundColor: Color? = nil

    @State private var isExpanded: Bool = false

    private var mentalViolet: Color { Color(hex: 0x8B7BFF) }

    var body: some View {
        let report = store.nocturnalHrMorphology(for: store.selectedDateIso)

        BevelCard(cornerRadius: 20, backgroundColor: backgroundColor ?? BevelColors.card) {
            VStack(alignment: .leading, spacing: isExpanded ? 14 : 0) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(alignment: .center, spacing: 9) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(BevelColors.periwinkleStart)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(BevelColors.periwinkleStart.opacity(0.16)))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Curva nocturna de FC")
                                .font(ImprovingFont.cardTitle(15.5))
                                .foregroundColor(BevelColors.textPrimary)
                            if let r = report {
                                let dipPiece = r.dipPct.map { String(format: " · Dip %.1f%%", locale: Locale(identifier: "es_ES"), $0) } ?? ""
                                Text("Restaurador \(r.restorativePct)% · Mín \(Int(r.nadirHrBpm.rounded())) ppm\(dipPiece)")
                                    .font(ImprovingFont.caption(11.5))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textSecondary)
                                    .lineLimit(1)
                            } else {
                                Text("Análisis de descenso cardíaco nocturno")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .lineLimit(1)
                            }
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
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color(hex: r.pattern.accentHex).opacity(0.15)))
                        }

                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    Divider().background(BevelColors.divider)

                    if let r = report {
                        // Touch-interactive nocturnal HR curve with restorative zone band, nadir pin & silent arousal markers
                        NocturnalHrCurveCanvas(report: r)
                            .frame(height: 158)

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

    @State private var selectedIdx: Int? = nil

    var body: some View {
        let pts = report.points
        let minHrRaw = min(pts.map(\.hrBpm).min() ?? 45, report.restorativeThresholdBpm)
        let maxHrRaw = max(pts.map(\.hrBpm).max() ?? 75, report.restorativeThresholdBpm + 4)
        let minHr = max(30, floor(minHrRaw - 4))
        let maxHr = ceil(maxHrRaw + 4)
        let hrSpan = max(maxHr - minHr, 10)
        let maxElapsed = max(pts.last?.elapsedMinutes ?? 1, 1)
        let activeIdx: Int? = selectedIdx.flatMap { pts.indices.contains($0) ? $0 : nil }

        VStack(spacing: 6) {
            // Live scrub inspection readout (replaces static hint while touching the curve)
            if let sel = activeIdx {
                let p = pts[sel]
                let timeStr = AutonomicDeepInsightsEngine.formatMinute(p.minuteOfDay)
                let bpmInt = Int(p.hrBpm.rounded())
                let deltaVsThresh = Int((p.hrBpm - report.restorativeThresholdBpm).rounded())
                let statusText: String = p.isSilentArousal
                    ? "Micro-despertar"
                    : (p.isRestorative ? "Restauradora" : "Sobre umbral")
                let statusColor: Color = p.isSilentArousal
                    ? BevelColors.coralHigh
                    : (p.isRestorative ? BevelColors.greenPrimary : BevelColors.periwinkleStart)

                HStack(spacing: 8) {
                    Text(timeStr)
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                    Text("\(bpmInt) ppm")
                        .font(ImprovingFont.cardTitle(13))
                        .monospacedDigit()
                        .foregroundColor(statusColor)
                    Text(deltaVsThresh == 0 ? "en umbral" : String(format: "%+d ppm", deltaVsThresh))
                        .font(ImprovingFont.microLabel(9.5))
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textSecondary)
                    Spacer(minLength: 4)
                    Text(statusText)
                        .font(ImprovingFont.microLabel(9))
                        .foregroundColor(statusColor)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(statusColor.opacity(0.16)))
                    Button {
                        selectedIdx = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
            } else {
                HStack(spacing: 5) {
                    Image(systemName: "hand.draw")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Text("Toca o desliza sobre la curva para explorar cada lectura")
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                }
            }

            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                let h = max(geo.size.height, 1)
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

                ZStack(alignment: .topLeading) {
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

                        // Active scrub crosshair & illuminated indicator dot
                        if let sel = activeIdx {
                            let sp = pts[sel]
                            let sx = xFor(sp.elapsedMinutes)
                            let sy = yFor(sp.hrBpm)
                            let accentCol: Color = sp.isSilentArousal
                                ? BevelColors.coralHigh
                                : (sp.isRestorative ? BevelColors.greenPrimary : BevelColors.periwinkleStart)

                            var vLine = Path()
                            vLine.move(to: CGPoint(x: sx, y: padTop * 0.5))
                            vLine.addLine(to: CGPoint(x: sx, y: h - padBot))
                            ctx.stroke(
                                vLine,
                                with: .color(BevelColors.textPrimary.opacity(0.45)),
                                style: StrokeStyle(lineWidth: 1.2, dash: [3.5, 3.5])
                            )
                            let glowRect = CGRect(x: sx - 8.5, y: sy - 8.5, width: 17, height: 17)
                            ctx.fill(Path(ellipseIn: glowRect), with: .color(accentCol.opacity(0.28)))
                            let dotRect = CGRect(x: sx - 4.8, y: sy - 4.8, width: 9.6, height: 9.6)
                            ctx.fill(Path(ellipseIn: dotRect), with: .color(BevelColors.card))
                            ctx.stroke(Path(ellipseIn: dotRect), with: .color(accentCol), lineWidth: 2.3)
                        }
                    }

                    // Top-left & top-right scale annotations
                    VStack {
                        HStack {
                            Text("\(Int(maxHr)) ppm")
                                .font(ImprovingFont.microLabel(9))
                                .foregroundColor(BevelColors.textMuted)
                            Spacer()
                            if activeIdx == nil {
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
                    .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard !pts.isEmpty else { return }
                            let dx = abs(value.translation.width)
                            let dy = abs(value.translation.height)
                            let isTapLike = dx < 8 && dy < 8
                            let isHorizontalScrub = dx >= dy * 0.65
                            guard isTapLike || isHorizontalScrub else { return }
                            let tx = min(max(value.location.x, 0), w)
                            if let nearest = pts.indices.min(by: { abs(xFor(pts[$0].elapsedMinutes) - tx) < abs(xFor(pts[$1].elapsedMinutes) - tx) }) {
                                if selectedIdx != nearest {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    selectedIdx = nearest
                                }
                            }
                        }
                )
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
        .onChange(of: report.points) { _, _ in
            selectedIdx = nil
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

private enum MentalPhysicalChartFilter: String, CaseIterable, Identifiable {
    case both = "Ambas"
    case mental = "Mental"
    case physical = "Físico"

    var id: String { rawValue }
}

private struct MentalPhysicalCurveSample: Identifiable, Equatable {
    var id: Int { minuteOfDay }
    let minuteOfDay: Int
    let mentalValue: Double      // 0...100 smoothed independent curve
    let physicalValue: Double    // 0...100 smoothed independent curve
    let rawBin: MentalPhysicalStressBin
}

private enum MentalPhysicalDualCurveBuilder {
    /// Builds two clean, independent 0...100 continuous curves (Mental vs. Physical)
    /// strictly from real 5-min sensor bins — zero fabricated intervals across >45 min sensor gaps.
    static func build(from bins: [MentalPhysicalStressBin]) -> [MentalPhysicalCurveSample] {
        let sorted = bins.sorted { $0.minuteOfDay < $1.minuteOfDay }
        guard !sorted.isEmpty else { return [] }

        let rawMental: [Double] = sorted.map { b in
            switch b.channel {
            case .mental: return min(max(b.intensity, 0), 100)
            case .calm: return min(max(b.intensity * 0.32, 0), 8)
            case .physical, .sleep: return 0
            }
        }
        let rawPhysical: [Double] = sorted.map { b in
            switch b.channel {
            case .physical: return min(max(b.intensity, 0), 100)
            case .calm: return min(max(b.intensity * 0.22, 0), 6)
            case .mental, .sleep: return 0
            }
        }

        // Gentle 3-point local smoothing strictly within contiguous <=15 min bins so curves flow
        // organically without erasing real peaks or bleeding across sleep/gap boundaries.
        func smooth(_ values: [Double]) -> [Double] {
            guard values.count >= 3 else { return values }
            var out = values
            for i in 0..<values.count {
                if sorted[i].channel == .sleep {
                    out[i] = 0
                    continue
                }
                var sum = values[i] * 0.56
                var wSum = 0.56
                if i > 0, sorted[i - 1].channel != .sleep, (sorted[i].minuteOfDay - sorted[i - 1].minuteOfDay) <= 15 {
                    sum += values[i - 1] * 0.22
                    wSum += 0.22
                }
                if i + 1 < values.count, sorted[i + 1].channel != .sleep, (sorted[i + 1].minuteOfDay - sorted[i].minuteOfDay) <= 15 {
                    sum += values[i + 1] * 0.22
                    wSum += 0.22
                }
                // Preserve sharp true peaks so smoothed curve never undershoots an active spike heavily
                let blended = sum / wSum
                out[i] = min(max(max(blended, values[i] * 0.86), 0), 100)
            }
            return out
        }

        let mSmoothed = smooth(rawMental)
        let pSmoothed = smooth(rawPhysical)

        return sorted.indices.map { i in
            MentalPhysicalCurveSample(
                minuteOfDay: sorted[i].minuteOfDay,
                mentalValue: mSmoothed[i],
                physicalValue: pSmoothed[i],
                rawBin: sorted[i]
            )
        }
    }
}

struct EstresMentalFisicoScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    @State private var inspectedSample: MentalPhysicalCurveSample? = nil
    @State private var chartFilter: MentalPhysicalChartFilter = .both

    private static let mentalViolet = Color(hex: 0x8B7BFF)
    private static let physicalCoral = Color(hex: 0xF97316)

    var body: some View {
        let report = store.mentalPhysicalStress(for: store.selectedDateIso)
        let hasData = report.hasData
        let curveSamples = hasData ? MentalPhysicalDualCurveBuilder.build(from: report.bins) : []
        let workoutOverlays = store.workoutTimelineOverlaysToday

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AtmosphericHeroHeader(
                    title: "Estrés Mental y Físico",
                    subtitle: store.fullDateLabel,
                    style: .stress,
                    onBack: onBack,
                    onPrevDay: {
                        inspectedSample = nil
                        store.shiftDay(1)
                    },
                    onNextDay: {
                        if store.dayOffset > 0 {
                            inspectedSample = nil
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

                    // 24h Dual Independent Lines Mental vs. Physical Timeline (Option B)
                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Curvas Mental vs. Físico (24 h)")
                                        .font(ImprovingFont.cardTitle(15.5))
                                        .foregroundColor(BevelColors.textPrimary)

                                    if let sel = inspectedSample {
                                        let b = sel.rawBin
                                        HStack(spacing: 6) {
                                            Text(AutonomicDeepInsightsEngine.formatMinute(sel.minuteOfDay))
                                                .font(ImprovingFont.caption(11.5))
                                                .fontWeight(.bold)
                                                .monospacedDigit()
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text("·")
                                                .foregroundColor(BevelColors.textMuted)
                                            Text("M \(Int(sel.mentalValue.rounded()))")
                                                .font(ImprovingFont.caption(11.5))
                                                .fontWeight(.bold)
                                                .monospacedDigit()
                                                .foregroundColor(Self.mentalViolet)
                                            Text("F \(Int(sel.physicalValue.rounded()))")
                                                .font(ImprovingFont.caption(11.5))
                                                .fontWeight(.bold)
                                                .monospacedDigit()
                                                .foregroundColor(Self.physicalCoral)
                                            Text("· \(Int(b.hrBpm.rounded())) ppm · \(b.steps) p.")
                                                .font(ImprovingFont.caption(11))
                                                .monospacedDigit()
                                                .foregroundColor(BevelColors.textSecondary)
                                                .lineLimit(1)
                                        }
                                    } else {
                                        Text("Desliza el dedo sobre las curvas para inspeccionar cada franja")
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                Spacer(minLength: 4)
                                if inspectedSample != nil {
                                    Button {
                                        inspectedSample = nil
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 16))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if hasData {
                                // Interactive 1-tap channel focus strip
                                HStack(spacing: 6) {
                                    ForEach(MentalPhysicalChartFilter.allCases) { f in
                                        let selected = chartFilter == f
                                        let pillAccent: Color = {
                                            switch f {
                                            case .both: return BevelColors.textPrimary
                                            case .mental: return Self.mentalViolet
                                            case .physical: return Self.physicalCoral
                                            }
                                        }()
                                        Button {
                                            AppHaptics.selection()
                                            withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                                                chartFilter = f
                                            }
                                        } label: {
                                            HStack(spacing: 5) {
                                                if f == .mental {
                                                    Circle().fill(Self.mentalViolet).frame(width: 6, height: 6)
                                                } else if f == .physical {
                                                    Circle().fill(Self.physicalCoral).frame(width: 6, height: 6)
                                                }
                                                Text(f.rawValue)
                                                    .font(ImprovingFont.caption(11.5))
                                                    .fontWeight(selected ? .bold : .semibold)
                                            }
                                            .foregroundColor(selected ? (f == .both ? BevelColors.canvas : .white) : BevelColors.textSecondary)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 5.5)
                                            .background(
                                                Capsule().fill(selected ? pillAccent : BevelColors.cardSubtle)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    Spacer()
                                }

                                MentalPhysicalTimelineChart(
                                    samples: curveSamples,
                                    peaks: report.peaks,
                                    filter: chartFilter,
                                    sleepWindowMinutes: store.sleepWindowMinutes,
                                    workoutWindows: workoutOverlays,
                                    inspectedSample: $inspectedSample
                                )
                                .padding(.top, (store.sleepWindowMinutes != nil || !workoutOverlays.isEmpty) ? 14 : 2)

                                HStack(spacing: 14) {
                                    legendLine(color: Self.mentalViolet, label: "Estrés mental")
                                    legendLine(color: Self.physicalCoral, label: "Carga física")
                                    if store.sleepWindowMinutes != nil {
                                        legendDot(color: Color(hex: 0x7A90EE), label: "Sueño")
                                    }
                                    Spacer(minLength: 0)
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

    private func legendLine(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(color)
                .frame(width: 14, height: 3)
            Text(label)
                .font(ImprovingFont.caption(11))
                .foregroundColor(BevelColors.textSecondary)
        }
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
    let samples: [MentalPhysicalCurveSample]
    let peaks: [NonMetabolicStressPeak]
    let filter: MentalPhysicalChartFilter
    var sleepWindowMinutes: ClosedRange<Int>? = nil
    var workoutWindows: [TimelineWorkoutOverlay] = []
    @Binding var inspectedSample: MentalPhysicalCurveSample?

    private static let mentalViolet = Color(hex: 0x8B7BFF)
    private static let mentalVioletBright = Color(hex: 0xA89BFF)
    private static let physicalCoral = Color(hex: 0xF97316)
    private static let physicalAmber = Color(hex: 0xFB923C)

    var body: some View {
        let maxMental = Int((samples.map(\.mentalValue).max() ?? 0).rounded())
        let maxPhysical = Int((samples.map(\.physicalValue).max() ?? 0).rounded())
        let showDualLanes = (filter == .both)
        let totalHeight: CGFloat = showDualLanes ? 196 : 162
        let laneGap: CGFloat = showDualLanes ? 16 : 0

        VStack(spacing: 6) {
            GeometryReader { geo in
                let axisW: CGFloat = 24
                let plotW = max(geo.size.width - axisW - 4, 40)
                let h = geo.size.height
                let topPad: CGFloat = 6
                let botPad: CGFloat = 4
                let usableH = max(h - topPad - botPad, 40)

                // Non-overlapping vertical bands when showing BOTH curves simultaneously:
                // Upper lane = Mental (0...100), Lower lane = Physical (0...100) — ZERO crossings!
                let singleLaneH = usableH
                let halfLaneH = max((usableH - laneGap) / 2.0, 36)
                let mentalRect = CGRect(x: 0, y: topPad, width: plotW, height: showDualLanes ? halfLaneH : singleLaneH)
                let physicalRect = CGRect(
                    x: 0,
                    y: showDualLanes ? (topPad + halfLaneH + laneGap) : topPad,
                    width: plotW,
                    height: showDualLanes ? halfLaneH : singleLaneH
                )

                let xForMinute: (Int) -> CGFloat = { m in
                    CGFloat(min(max(m, 0), 1439)) / 1440.0 * plotW
                }
                let yInRect: (Double, CGRect) -> CGFloat = { val, rect in
                    let innerTop = rect.minY + 14 // leave clean headroom for lane micro-header
                    let innerH = max(rect.height - 16, 18)
                    let frac = min(max(val / 100.0, 0), 1)
                    return innerTop + innerH * (1.0 - CGFloat(frac))
                }

                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in
                        // 1. Continuous sleep band spanning across both lanes so timing stays 100% aligned
                        if let sw = sleepWindowMinutes {
                            let sx1 = xForMinute(sw.lowerBound)
                            let sx2 = xForMinute(sw.upperBound)
                            if sx2 > sx1 {
                                ctx.fill(
                                    Path(CGRect(x: sx1, y: topPad, width: sx2 - sx1, height: usableH)),
                                    with: .color(Color(hex: 0x3D4C7A, alpha: 0.22))
                                )
                                var topBar = Path()
                                topBar.move(to: CGPoint(x: sx1, y: topPad))
                                topBar.addLine(to: CGPoint(x: sx2, y: topPad))
                                ctx.stroke(topBar, with: .color(Color(hex: 0x7A90EE).opacity(0.85)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            }
                        }

                        // 2. Recorded workout bands (full height faint cue, stronger on physical lane)
                        for wk in workoutWindows {
                            let wx1 = xForMinute(wk.rangeMinutes.lowerBound)
                            let wx2 = max(xForMinute(wk.rangeMinutes.upperBound), wx1 + 4)
                            if filter != .mental {
                                ctx.fill(
                                    Path(CGRect(x: wx1, y: physicalRect.minY, width: wx2 - wx1, height: physicalRect.height)),
                                    with: .color(Self.physicalCoral.opacity(0.12))
                                )
                                var topWkBar = Path()
                                topWkBar.move(to: CGPoint(x: wx1, y: topPad))
                                topWkBar.addLine(to: CGPoint(x: wx2, y: topPad))
                                ctx.stroke(topWkBar, with: .color(Self.physicalCoral.opacity(0.85)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            }
                        }

                        // Helper: draw clean grid + smooth monotone curve inside a dedicated lane rect
                        func drawLane(
                            rect: CGRect,
                            valueOf: (MentalPhysicalCurveSample) -> Double,
                            strokeColor: Color,
                            fillTopColor: Color,
                            gridLevels: [Double],
                            markPeaks: Bool
                        ) {
                            let baseY = yInRect(0, rect)
                            for lvl in gridLevels {
                                let y = yInRect(lvl, rect)
                                var gp = Path()
                                gp.move(to: CGPoint(x: rect.minX, y: y))
                                gp.addLine(to: CGPoint(x: rect.maxX, y: y))
                                ctx.stroke(
                                    gp,
                                    with: .color(BevelColors.chartGridLine),
                                    style: StrokeStyle(lineWidth: lvl == 0 ? 1.0 : 0.8, dash: lvl == 0 ? [] : [3, 4])
                                )
                            }

                            guard samples.count >= 2 else {
                                if let only = samples.first {
                                    let pt = CGPoint(x: xForMinute(only.minuteOfDay), y: yInRect(valueOf(only), rect))
                                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)), with: .color(strokeColor))
                                }
                                return
                            }

                            var runStart = 0
                            while runStart < samples.count {
                                var runEnd = runStart
                                while runEnd + 1 < samples.count && (samples[runEnd + 1].minuteOfDay - samples[runEnd].minuteOfDay) <= 45 {
                                    runEnd += 1
                                }
                                if runEnd > runStart {
                                    let pts: [CGPoint] = (runStart...runEnd).map { idx in
                                        CGPoint(x: xForMinute(samples[idx].minuteOfDay), y: yInRect(valueOf(samples[idx]), rect))
                                    }
                                    var linePath = Path()
                                    var fillPath = Path()
                                    linePath.move(to: pts[0])
                                    fillPath.move(to: CGPoint(x: pts[0].x, y: baseY))
                                    fillPath.addLine(to: pts[0])

                                    for i in 1..<pts.count {
                                        let prev = pts[i - 1]
                                        let curr = pts[i]
                                        let midX = (prev.x + curr.x) * 0.5
                                        let c1 = CGPoint(x: midX, y: prev.y)
                                        let c2 = CGPoint(x: midX, y: curr.y)
                                        linePath.addCurve(to: curr, control1: c1, control2: c2)
                                        fillPath.addCurve(to: curr, control1: c1, control2: c2)
                                    }

                                    fillPath.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: baseY))
                                    fillPath.closeSubpath()

                                    ctx.fill(
                                        fillPath,
                                        with: .linearGradient(
                                            Gradient(colors: [fillTopColor.opacity(0.28), fillTopColor.opacity(0.02)]),
                                            startPoint: CGPoint(x: 0, y: rect.minY + 12),
                                            endPoint: CGPoint(x: 0, y: baseY)
                                        )
                                    )
                                    ctx.stroke(
                                        linePath,
                                        with: .color(strokeColor),
                                        style: StrokeStyle(lineWidth: showDualLanes ? 2.1 : 2.4, lineCap: .round, lineJoin: .round)
                                    )
                                }
                                runStart = runEnd + 1
                            }

                            if markPeaks {
                                for pk in peaks {
                                    let midM = (pk.startMinute + pk.endMinute) / 2
                                    if let match = samples.min(by: { abs($0.minuteOfDay - midM) < abs($1.minuteOfDay - midM) }),
                                       abs(match.minuteOfDay - midM) <= 20,
                                       match.mentalValue >= 25 {
                                        let px = xForMinute(match.minuteOfDay)
                                        let py = yInRect(match.mentalValue, rect)
                                        ctx.fill(Path(ellipseIn: CGRect(x: px - 5.5, y: py - 5.5, width: 11, height: 11)), with: .color(Self.mentalViolet.opacity(0.28)))
                                        ctx.fill(Path(ellipseIn: CGRect(x: px - 3, y: py - 3, width: 6, height: 6)), with: .color(Self.mentalVioletBright))
                                    }
                                }
                            }
                        }

                        let gridLvls: [Double] = showDualLanes ? [0, 50, 100] : [0, 25, 50, 75, 100]
                        if filter != .physical {
                            drawLane(
                                rect: mentalRect,
                                valueOf: { $0.mentalValue },
                                strokeColor: Self.mentalViolet,
                                fillTopColor: Self.mentalVioletBright,
                                gridLevels: gridLvls,
                                markPeaks: true
                            )
                        }
                        if filter != .mental {
                            drawLane(
                                rect: physicalRect,
                                valueOf: { $0.physicalValue },
                                strokeColor: Self.physicalCoral,
                                fillTopColor: Self.physicalAmber,
                                gridLevels: gridLvls,
                                markPeaks: false
                            )
                        }

                        // 3. Synchronized vertical scrubber rule crossing BOTH lanes at once with dual live dots
                        if let sel = inspectedSample {
                            let sx = xForMinute(sel.minuteOfDay)
                            var vp = Path()
                            vp.move(to: CGPoint(x: sx, y: topPad))
                            vp.addLine(to: CGPoint(x: sx, y: topPad + usableH))
                            ctx.stroke(
                                vp,
                                with: .color(BevelColors.textPrimary.opacity(0.38)),
                                style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])
                            )

                            if filter != .physical {
                                let my = yInRect(sel.mentalValue, mentalRect)
                                ctx.fill(Path(ellipseIn: CGRect(x: sx - 5, y: my - 5, width: 10, height: 10)), with: .color(BevelColors.card))
                                ctx.stroke(Path(ellipseIn: CGRect(x: sx - 5, y: my - 5, width: 10, height: 10)), with: .color(Self.mentalViolet), lineWidth: 2.2)
                            }
                            if filter != .mental {
                                let py = yInRect(sel.physicalValue, physicalRect)
                                ctx.fill(Path(ellipseIn: CGRect(x: sx - 5, y: py - 5, width: 10, height: 10)), with: .color(BevelColors.card))
                                ctx.stroke(Path(ellipseIn: CGRect(x: sx - 5, y: py - 5, width: 10, height: 10)), with: .color(Self.physicalCoral), lineWidth: 2.2)
                            }
                        }
                    }

                    // Inline micro lane headers (makes each curve unmistakable at a glance with zero clutter)
                    if filter != .physical {
                        HStack(spacing: 4) {
                            Circle().fill(Self.mentalViolet).frame(width: 6, height: 6)
                            Text("Mental")
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(Self.mentalVioletBright)
                            Text("máx \(maxMental)")
                                .font(ImprovingFont.microLabel(9))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textMuted)
                        }
                        .offset(x: 2, y: mentalRect.minY)
                    }

                    if filter != .mental {
                        HStack(spacing: 4) {
                            Circle().fill(Self.physicalCoral).frame(width: 6, height: 6)
                            Text("Físico")
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(Self.physicalAmber)
                            Text("máx \(maxPhysical)")
                                .font(ImprovingFont.microLabel(9))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textMuted)
                        }
                        .offset(x: 2, y: physicalRect.minY)
                    }

                    // Right-side Y-axis numeric labels aligned per lane
                    if filter != .physical {
                        laneYAxis(rect: mentalRect, compact: showDualLanes)
                            .offset(x: plotW + 4, y: 0)
                    }
                    if filter != .mental {
                        laneYAxis(rect: physicalRect, compact: showDualLanes)
                            .offset(x: plotW + 4, y: 0)
                    }

                    // Top context icons (Sleep & Workouts aligned with the bands)
                    if let sw = sleepWindowMinutes {
                        let midX = (xForMinute(sw.lowerBound) + xForMinute(sw.upperBound)) / 2
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: 0x8EA0F8))
                            .position(x: min(max(midX, 14), plotW - 14), y: -7)
                    }
                    if filter != .mental {
                        ForEach(workoutWindows) { wk in
                            let midX = (xForMinute(wk.rangeMinutes.lowerBound) + xForMinute(wk.rangeMinutes.upperBound)) / 2
                            Image(systemName: wk.sfSymbol)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(Self.physicalCoral)
                                .position(x: min(max(midX, 14), plotW - 14), y: -7)
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let frac = min(max(value.location.x / max(plotW, 1), 0), 1)
                            let targetMod = Int((frac * 1440.0).rounded())
                            if let nearest = samples.min(by: { abs($0.minuteOfDay - targetMod) < abs($1.minuteOfDay - targetMod) }),
                               abs(nearest.minuteOfDay - targetMod) <= 25 {
                                inspectedSample = nearest
                            }
                        }
                )
            }
            .frame(height: totalHeight)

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
            .padding(.trailing, 28)
            .font(ImprovingFont.microLabel(9.5))
            .monospacedDigit()
            .foregroundColor(BevelColors.textMuted)
        }
    }

    @ViewBuilder
    private func laneYAxis(rect: CGRect, compact: Bool) -> some View {
        let topY = rect.minY + 14
        let height = max(rect.height - 16, 18)
        VStack {
            Text("100")
            Spacer()
            Text("50")
            Spacer()
            Text("0")
        }
        .font(ImprovingFont.microLabel(compact ? 8.5 : 9))
        .monospacedDigit()
        .foregroundColor(BevelColors.textMuted)
        .frame(width: 22, height: height, alignment: .trailing)
        .offset(y: topY)
    }
}

// MARK: - 3. HRV Stability (CV% 7d), False-Green Parasympathetic Saturation & Peak Window Card (Placed inside VFC)

struct HrvStabilityAndPeakCard: View {
    var store: ImprovingStore

    @State private var isExpanded: Bool = false

    var body: some View {
        let report = store.hrvStabilityAndPeak(for: store.selectedDateIso)
        let stateColor = Color(hex: report.readinessState.accentHex)

        BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: isExpanded ? 14 : 0) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(alignment: .center, spacing: 9) {
                        Image(systemName: report.isPossibleParasympatheticSaturation
                              ? "exclamationmark.triangle.fill"
                              : (report.isPeakSupercompensationWindow ? "bolt.circle.fill" : "waveform.path.ecg"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(stateColor)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(stateColor.opacity(0.16)))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Estabilidad de la VFC")
                                .font(ImprovingFont.cardTitle(15.5))
                                .foregroundColor(BevelColors.textPrimary)
                            if report.hasEnoughDataForCv, let cv = report.lnHrvCvPct7d, let band = report.stabilityBand {
                                let m7 = report.rawMean7dMs.map { " · Media \(Int($0.rounded())) ms" } ?? ""
                                Text(String(format: "CV %.1f%% · %@%@", locale: Locale(identifier: "es_ES"), cv, band.title, m7))
                                    .font(ImprovingFont.caption(11.5))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textSecondary)
                                    .lineLimit(1)
                            } else {
                                Text("\(report.validDays7d)/4 noches reales · Adaptación y falso verde")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        Text(report.readinessState.title)
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(stateColor)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(stateColor.opacity(0.15)))

                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    Divider().background(BevelColors.divider)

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

                        // Touch-interactive 7-day Real HRV Consistency Chart
                        if report.points7d.count >= 4 {
                            HrvStabilitySevenDayChart(
                                points: report.points7d,
                                meanMs: report.rawMean7dMs ?? (report.points7d.map(\.hrvMs).reduce(0, +) / Double(report.points7d.count)),
                                bandAccent: Color(hex: band.accentHex)
                            )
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

/// Touch-interactive 7-day HRV consistency bar chart with dashed mean reference line & tap/drag inspection.
private struct HrvStabilitySevenDayChart: View {
    let points: [HrvDailyStabilityPoint]
    let meanMs: Double
    let bandAccent: Color

    @State private var selectedIdx: Int? = nil

    private func formattedShortDate(_ iso: String) -> String {
        guard let dt = AppFormatters.parseIsoDay(iso) else { return iso }
        return AppFormatters.spanishShortDayMonth(from: dt)
    }

    var body: some View {
        let maxV = max(points.map(\.hrvMs).max() ?? 100, meanMs * 1.15, 20)
        let activeIdx: Int? = selectedIdx.flatMap { points.indices.contains($0) ? $0 : nil }
        let barAreaHeight: CGFloat = 68

        VStack(alignment: .leading, spacing: 8) {
            if let sel = activeIdx {
                let pt = points[sel]
                let diff = pt.hrvMs - meanMs
                let pctDiff = meanMs > 0 ? (diff / meanMs) * 100.0 : 0.0
                let isOutlier = abs(pctDiff) > 22.0
                let accent = isOutlier ? BevelColors.amberStart : bandAccent

                HStack(spacing: 6) {
                    Text("\(pt.dayShortLabel) · \(formattedShortDate(pt.dateIso))")
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                    Text(String(format: "%.1f ms", locale: Locale(identifier: "es_ES"), pt.hrvMs))
                        .font(ImprovingFont.cardTitle(12.5))
                        .monospacedDigit()
                        .foregroundColor(accent)
                    Text(String(format: "(%+.0f%%)", locale: Locale(identifier: "es_ES"), pctDiff))
                        .font(ImprovingFont.microLabel(9.5))
                        .monospacedDigit()
                        .foregroundColor(isOutlier ? BevelColors.amberStart : BevelColors.textSecondary)
                    Spacer(minLength: 4)
                    Button {
                        selectedIdx = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                HStack {
                    Text("Consistencia diaria (últimos 7 días)")
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(BevelColors.textSecondary)
                    Spacer()
                    Text("Media \(Int(meanMs.rounded())) ms")
                        .font(ImprovingFont.microLabel(9.5))
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textMuted)
                }
            }

            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                let count = max(points.count, 1)
                let meanFrac = min(max(meanMs / maxV, 0.10), 0.95)
                let meanY = barAreaHeight * CGFloat(1.0 - meanFrac)

                ZStack(alignment: .topLeading) {
                    // Dashed 7-day mean reference line behind the bars
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: meanY))
                        p.addLine(to: CGPoint(x: w, y: meanY))
                    }
                    .stroke(
                        BevelColors.textMuted.opacity(0.45),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )

                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(Array(points.enumerated()), id: \.element.id) { idx, pt in
                            let frac = min(max(pt.hrvMs / maxV, 0.16), 1.0)
                            let isOutlier = abs(pt.hrvMs - meanMs) / max(meanMs, 1) > 0.22
                            let barColor = isOutlier ? BevelColors.amberStart : bandAccent
                            let isSelected = activeIdx == idx
                            let opacity: Double = (activeIdx == nil || isSelected) ? 0.92 : 0.34

                            VStack(spacing: 4) {
                                Spacer(minLength: 0)
                                Text("\(Int(pt.hrvMs.rounded()))")
                                    .font(ImprovingFont.microLabel(isSelected ? 9.5 : 8.5))
                                    .fontWeight(isSelected ? .bold : .medium)
                                    .monospacedDigit()
                                    .foregroundColor(isSelected ? barColor : BevelColors.textMuted)
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(barColor.opacity(opacity))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(isSelected ? Color.white.opacity(0.85) : .clear, lineWidth: 1.4)
                                    )
                                    .frame(height: max(12, CGFloat(frac) * (barAreaHeight - 16)))
                                Text(pt.dayShortLabel)
                                    .font(ImprovingFont.microLabel(9.5))
                                    .fontWeight(isSelected ? .bold : .regular)
                                    .foregroundColor(isSelected ? BevelColors.textPrimary : BevelColors.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: barAreaHeight + 18)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let dx = abs(value.translation.width)
                            let dy = abs(value.translation.height)
                            guard (dx < 8 && dy < 8) || dx >= dy * 0.65 else { return }
                            let frac = min(max(value.location.x / w, 0.0), 0.999)
                            let idx = min(max(Int(frac * Double(count)), 0), count - 1)
                            if selectedIdx != idx {
                                UISelectionFeedbackGenerator().selectionChanged()
                                selectedIdx = idx
                            }
                        }
                )
            }
            .frame(height: barAreaHeight + 20)

            if activeIdx == nil {
                HStack(spacing: 4) {
                    Image(systemName: "hand.tap")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(bandAccent)
                    Text("Toca o desliza sobre las barras para comparar cada día con tu media")
                        .font(ImprovingFont.microLabel(9))
                        .foregroundColor(BevelColors.textMuted)
                }
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(BevelColors.cardSubtle))
        .onChange(of: points) { _, _ in
            selectedIdx = nil
        }
    }
}
