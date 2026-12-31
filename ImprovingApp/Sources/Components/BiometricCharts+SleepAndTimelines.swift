import SwiftUI

// MARK: - High-Resolution 5-Minute Stress & Energy 24h Timelines (Zero Fabricated Points!)

struct Timeline24hChart: View {
    let samples: [TimedBiometricPoint]
    let isEnergy: Bool
    var sleepWindowMinutes: ClosedRange<Int>? = nil
    var workoutWindows: [TimelineWorkoutOverlay] = []
    var fillArea: Bool = false

    @State private var selectedIdx: Int? = nil

    var body: some View {
        if samples.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: isEnergy ? "bolt.slash.fill" : "waveform.path.ecg")
                    .font(.system(size: 24))
                    .foregroundColor(BevelColors.textMuted.opacity(0.6))
                Text(isEnergy ? "No hay datos de energía registrados este día" : "No hay mediciones de estrés registradas este día")
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(BevelColors.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 156)
            .background(RoundedRectangle(cornerRadius: 16).fill(BevelColors.chartTrackSubtle.opacity(0.45)))
        } else {
            let showTopBadges = sleepWindowMinutes != nil || !workoutWindows.isEmpty
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    GeometryReader { geo in
                        let w = geo.size.width
                        let h = geo.size.height
                        let xForMinute: (Int) -> CGFloat = { m in
                            CGFloat(min(max(m, 0), 1439)) / 1440.0 * w
                        }
                        let yFor: (Double) -> CGFloat = { v in
                            h * (1.0 - CGFloat(min(max(v / 100.0, 0), 1)))
                        }

                        ZStack(alignment: .topLeading) {
                            Canvas { ctx, size in
                                for lvl in [0.0, 25.0, 50.0, 75.0, 100.0] {
                                    let y = yFor(lvl)
                                    var gp = Path()
                                    gp.move(to: CGPoint(x: 0, y: y))
                                    gp.addLine(to: CGPoint(x: size.width, y: y))
                                    ctx.stroke(gp, with: .color(BevelColors.chartGridLine), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                                }

                                if let sw = sleepWindowMinutes {
                                    let sx1 = xForMinute(sw.lowerBound)
                                    let sx2 = xForMinute(sw.upperBound)
                                    if sx2 > sx1 {
                                        ctx.fill(Path(CGRect(x: sx1, y: 0, width: sx2 - sx1, height: size.height)), with: .color(Color(hex: 0x3D4C7A, alpha: 0.34)))
                                        var topBar = Path()
                                        topBar.move(to: CGPoint(x: sx1, y: 1.5))
                                        topBar.addLine(to: CGPoint(x: sx2, y: 1.5))
                                        ctx.stroke(topBar, with: .color(Color(hex: 0x7A90EE)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                                    }
                                }

                                // Highlight every workout window cleanly in translucent amber-orange (mirrors sleep recharge band!)
                                for wk in workoutWindows {
                                    let wx1 = xForMinute(wk.rangeMinutes.lowerBound)
                                    let wx2 = max(xForMinute(wk.rangeMinutes.upperBound), wx1 + 4)
                                    ctx.fill(
                                        Path(CGRect(x: wx1, y: 0, width: wx2 - wx1, height: size.height)),
                                        with: .color(Color(hex: 0xF97316, alpha: isEnergy ? 0.22 : 0.17))
                                    )
                                    var topWkBar = Path()
                                    topWkBar.move(to: CGPoint(x: wx1, y: 1.5))
                                    topWkBar.addLine(to: CGPoint(x: wx2, y: 1.5))
                                    ctx.stroke(topWkBar, with: .color(Color(hex: 0xF97316)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                                }

                                // Draw contiguous segments broken cleanly if gap > 45 minutes
                                if fillArea && samples.count >= 2 {
                                    var runStart = 0
                                    while runStart < samples.count {
                                        var runEnd = runStart
                                        while runEnd + 1 < samples.count && (samples[runEnd + 1].minuteOfDay - samples[runEnd].minuteOfDay) <= 45 {
                                            runEnd += 1
                                        }
                                        if runEnd > runStart {
                                            var area = Path()
                                            let firstPt = CGPoint(x: xForMinute(samples[runStart].minuteOfDay), y: yFor(samples[runStart].value))
                                            area.move(to: CGPoint(x: firstPt.x, y: size.height))
                                            area.addLine(to: firstPt)
                                            for k in (runStart + 1)...runEnd {
                                                area.addLine(to: CGPoint(x: xForMinute(samples[k].minuteOfDay), y: yFor(samples[k].value)))
                                            }
                                            let lastX = xForMinute(samples[runEnd].minuteOfDay)
                                            area.addLine(to: CGPoint(x: lastX, y: size.height))
                                            area.closeSubpath()
                                            ctx.fill(area, with: .linearGradient(Gradient(colors: [BevelColors.greenPrimary.opacity(0.30), BevelColors.amberStart.opacity(0.06)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                                        }
                                        runStart = runEnd + 1
                                    }
                                }

                                if samples.count >= 2 {
                                    // Batch up to ~288 segments into 5–6 grouped paths (~60× fewer GPU stroke calls, identical pixels!)
                                    var pathA = Path() // Energy: green / Stress: teal
                                    var pathB = Path() // Energy: amber / Stress: green
                                    var pathC = Path() // Energy: orange / Stress: amber
                                    var pathD = Path() // Stress: coral
                                    var pathWkNormal = Path() // Workout orange (2.4 pt)
                                    var pathWkHigh = Path() // Stress workout red (2.4 pt)

                                    for i in 0..<(samples.count - 1) {
                                        let a = samples[i]
                                        let b = samples[i + 1]
                                        // Leave genuine gaps when watch wasn't measuring
                                        if (b.minuteOfDay - a.minuteOfDay) > 45 { continue }
                                        let avg = (a.value + b.value) / 2.0
                                        let midMin = (a.minuteOfDay + b.minuteOfDay) / 2
                                        let inWkBand = (a.isWorkout == true || b.isWorkout == true) || workoutWindows.contains(where: { $0.rangeMinutes.contains(midMin) })
                                        let pA = CGPoint(x: xForMinute(a.minuteOfDay), y: yFor(a.value))
                                        let pB = CGPoint(x: xForMinute(b.minuteOfDay), y: yFor(b.value))

                                        if isEnergy {
                                            if inWkBand {
                                                pathWkNormal.move(to: pA)
                                                pathWkNormal.addLine(to: pB)
                                            } else if avg >= 55 {
                                                pathA.move(to: pA)
                                                pathA.addLine(to: pB)
                                            } else if avg >= 32 {
                                                pathB.move(to: pA)
                                                pathB.addLine(to: pB)
                                            } else {
                                                pathC.move(to: pA)
                                                pathC.addLine(to: pB)
                                            }
                                        } else {
                                            if inWkBand {
                                                if avg >= 70 {
                                                    pathWkHigh.move(to: pA)
                                                    pathWkHigh.addLine(to: pB)
                                                } else {
                                                    pathWkNormal.move(to: pA)
                                                    pathWkNormal.addLine(to: pB)
                                                }
                                            } else if avg < 25 {
                                                pathA.move(to: pA)
                                                pathA.addLine(to: pB)
                                            } else if avg < 45 {
                                                pathB.move(to: pA)
                                                pathB.addLine(to: pB)
                                            } else if avg < 68 {
                                                pathC.move(to: pA)
                                                pathC.addLine(to: pB)
                                            } else {
                                                pathD.move(to: pA)
                                                pathD.addLine(to: pB)
                                            }
                                        }
                                    }

                                    let baseStyle = StrokeStyle(lineWidth: 2.0, lineCap: .round)
                                    let wkStyle = StrokeStyle(lineWidth: 2.4, lineCap: .round)
                                    if isEnergy {
                                        if !pathA.isEmpty { ctx.stroke(pathA, with: .color(BevelColors.greenPrimary), style: baseStyle) }
                                        if !pathB.isEmpty { ctx.stroke(pathB, with: .color(BevelColors.amberStart), style: baseStyle) }
                                        if !pathC.isEmpty { ctx.stroke(pathC, with: .color(BevelColors.orangeEnd), style: baseStyle) }
                                        if !pathWkNormal.isEmpty { ctx.stroke(pathWkNormal, with: .color(Color(hex: 0xFB923C)), style: wkStyle) }
                                    } else {
                                        if !pathA.isEmpty { ctx.stroke(pathA, with: .color(BevelColors.tealLow), style: baseStyle) }
                                        if !pathB.isEmpty { ctx.stroke(pathB, with: .color(BevelColors.greenPrimary), style: baseStyle) }
                                        if !pathC.isEmpty { ctx.stroke(pathC, with: .color(BevelColors.amberStart), style: baseStyle) }
                                        if !pathD.isEmpty { ctx.stroke(pathD, with: .color(BevelColors.coralHigh), style: baseStyle) }
                                        if !pathWkNormal.isEmpty { ctx.stroke(pathWkNormal, with: .color(Color(hex: 0xFB923C)), style: wkStyle) }
                                        if !pathWkHigh.isEmpty { ctx.stroke(pathWkHigh, with: .color(Color(hex: 0xEF4444)), style: wkStyle) }
                                    }
                                } else if let only = samples.first {
                                    let pt = CGPoint(x: xForMinute(only.minuteOfDay), y: yFor(only.value))
                                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)), with: .color(isEnergy ? BevelColors.greenPrimary : BevelColors.tealLow))
                                }

                                if let sel = selectedIdx, sel < samples.count {
                                    let pt = samples[sel]
                                    let sx = xForMinute(pt.minuteOfDay)
                                    let sy = yFor(pt.value)
                                    var vp = Path()
                                    vp.move(to: CGPoint(x: sx, y: 0))
                                    vp.addLine(to: CGPoint(x: sx, y: size.height))
                                    ctx.stroke(vp, with: .color(BevelColors.textPrimary.opacity(0.32)), style: StrokeStyle(lineWidth: 1.3, dash: [5, 4]))
                                    ctx.fill(Path(ellipseIn: CGRect(x: sx - 5.5, y: sy - 5.5, width: 11, height: 11)), with: .color(BevelColors.card))
                                    ctx.stroke(Path(ellipseIn: CGRect(x: sx - 5.5, y: sy - 5.5, width: 11, height: 11)), with: .color(BevelColors.textPrimary), lineWidth: 2)
                                }
                            }

                            if let sw = sleepWindowMinutes {
                                let midX = (xForMinute(sw.lowerBound) + xForMinute(sw.upperBound)) / 2
                                Image(systemName: "moon.stars.fill")
                                    .font(.system(size: 13))
                                    .foregroundColor(Color(hex: 0x8EA0F8))
                                    .position(x: min(max(midX, 16), w - 16), y: -12)
                            }

                            ForEach(workoutWindows) { wk in
                                let midX = (xForMinute(wk.rangeMinutes.lowerBound) + xForMinute(wk.rangeMinutes.upperBound)) / 2
                                Image(systemName: wk.sfSymbol)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(Color(hex: 0xFB923C))
                                    .position(x: min(max(midX, 16), w - 16), y: -12)
                            }

                            if let sel = selectedIdx, sel < samples.count {
                                let pt = samples[sel]
                                let hh = (pt.minuteOfDay / 60) % 24
                                let mm = pt.minuteOfDay % 60
                                let activeWk = workoutWindows.first(where: { $0.rangeMinutes.contains(pt.minuteOfDay) })
                                let baseLabel = String(format: "%02d:%02d · %d%@", hh, mm, Int(pt.value.rounded()), isEnergy ? "%" : "")
                                let pillLabel = activeWk != nil ? "\(baseLabel) · \(activeWk!.title)" : baseLabel
                                let px = min(max(xForMinute(pt.minuteOfDay), 74), w - 74)
                                let py = max(yFor(pt.value) - 22, 16)
                                Text(pillLabel)
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.bold)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4.5)
                                    .background(Capsule().fill(activeWk != nil ? Color(hex: 0xC2410C) : BevelColors.floatingDarkButton))
                                    .position(x: px, y: py)
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 12)
                                .onChanged { val in
                                    guard abs(val.translation.width) >= abs(val.translation.height) * 0.65 else { return }
                                    let frac = min(max(val.location.x / max(w, 1), 0), 1)
                                    let targetMin = Double(frac) * 1440.0
                                    if let nearest = samples.enumerated().min(by: { abs(Double($0.element.minuteOfDay) - targetMin) < abs(Double($1.element.minuteOfDay) - targetMin) }) {
                                        if selectedIdx != nearest.offset {
                                            AppHaptics.selection()
                                            selectedIdx = nearest.offset
                                        }
                                    }
                                }
                        )
                        .onTapGesture {
                            if selectedIdx != nil { selectedIdx = nil }
                        }
                    }
                    .frame(height: 152)

                    VStack(alignment: .trailing) {
                        Text("100"); Spacer(); Text("75"); Spacer(); Text("50"); Spacer(); Text("25"); Spacer(); Text("0")
                    }
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(BevelColors.textMuted)
                    .frame(height: 148)
                }
                .padding(.top, showTopBadges ? 18 : 2)

                HStack {
                    Text("0:00"); Spacer(); Text("6:00"); Spacer(); Text("12:00"); Spacer(); Text("18:00"); Spacer(); Text("24:00")
                }
                .font(ImprovingFont.caption(10.5))
                .foregroundColor(BevelColors.textMuted)
                .padding(.trailing, 26)
            }
            .onChange(of: samples) { _, _ in selectedIdx = nil }
        }
    }
}

// MARK: - Interactive 4-Row Step Sleep Hypnogram Chart (Exact Bevel Match: Drag/Tap Inspect + Dimming + Tooltip)

struct SleepHypnogramStepChart: View {
    let stages: [SleepStageBlock]
    let startEpoch: Int64
    let endEpoch: Int64

    @State private var selectedIndex: Int? = nil

    private func stageColor(_ s: SleepStageKind) -> Color {
        let dark = AiRedesignPalette.isDark
        switch s {
        case .awake: return dark ? Color(hex: 0xD99254) : Color(hex: 0xC68A57)
        case .rem: return dark ? Color(hex: 0x5BC47D) : Color(hex: 0x629C76)
        case .core: return dark ? Color(hex: 0x6BA3F4) : Color(hex: 0x8CA6BC)
        case .deep: return dark ? Color(hex: 0x3F5A82) : Color(hex: 0x455E78)
        }
    }

    private func stageDisplayName(_ s: SleepStageKind) -> String {
        switch s {
        case .awake: return "Vigilia"
        case .rem: return "REM"
        case .core: return "Esencial"
        case .deep: return "Profundo"
        }
    }

    private func rowIndex(_ s: SleepStageKind) -> Int {
        switch s {
        case .awake: return 0
        case .rem: return 1
        case .core: return 2
        case .deep: return 3
        }
    }

    private func formatClock(_ epoch: Int64) -> String {
        let dt = Date(timeIntervalSince1970: TimeInterval(epoch))
        let c = Calendar.current.dateComponents([.hour, .minute], from: dt)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private func formatBlockDuration(_ seconds: Int64) -> String {
        let s = max(Int(seconds), 0)
        let h = s / 3600
        let m = (s % 3600) / 60
        if h > 0 { return "\(h)h \(String(format: "%02d", m))m" }
        if m > 0 { return "\(m) min" }
        return "\(s) s"
    }

    var body: some View {
        let ordered = stages.sorted { $0.startEpochSec < $1.startEpochSec }
        let span = max(Double(endEpoch - startEpoch), 60.0)
        let activeIdx: Int? = selectedIndex.flatMap { ordered.indices.contains($0) ? $0 : nil }

        VStack(spacing: 4) {
            GeometryReader { geo in
                let cw = max(geo.size.width, 1)
                let ch = max(geo.size.height, 1)
                let padTop: CGFloat = 10
                let padBot: CGFloat = 10
                let usableH = ch - padTop - padBot
                let rowH = usableH / 4.0
                let barH = rowH * 0.56

                let xForEpoch: (Int64) -> CGFloat = { ep in
                    min(max(CGFloat(Double(ep - startEpoch) / span) * cw, 0), cw)
                }

                ZStack(alignment: .topLeading) {
                    Canvas { ctx, size in
                        // Subtle horizontal row guides (clean open framing without heavy box border)
                        for r in 1..<4 {
                            let y = padTop + CGFloat(r) * rowH
                            var line = Path()
                            line.move(to: CGPoint(x: 0, y: y))
                            line.addLine(to: CGPoint(x: size.width, y: y))
                            ctx.stroke(line, with: .color(AiRedesignPalette.divider.opacity(0.65)), style: StrokeStyle(lineWidth: 0.7))
                        }

                        let hasSelection = activeIdx != nil
                        let transitionAlpha: Double = hasSelection ? 0.16 : 0.32

                        // Connecting vertical transitions
                        if ordered.count >= 2 {
                            for i in 0..<(ordered.count - 1) {
                                let a = ordered[i]
                                let b = ordered[i + 1]
                                if b.startEpochSec - a.endEpochSec <= 180 {
                                    let x = CGFloat(Double(a.endEpochSec - startEpoch) / span) * size.width
                                    let yA = padTop + (CGFloat(rowIndex(a.stage)) + 0.5) * rowH
                                    let yB = padTop + (CGFloat(rowIndex(b.stage)) + 0.5) * rowH
                                    var v = Path()
                                    v.move(to: CGPoint(x: x, y: yA))
                                    v.addLine(to: CGPoint(x: x, y: yB))
                                    ctx.stroke(v, with: .color(stageColor(a.stage).opacity(transitionAlpha)), style: StrokeStyle(lineWidth: 1.2))
                                }
                            }
                        }

                        // Horizontal stage bars (dim non-selected blocks smoothly when scrubbing, matching Bevel!)
                        for (idx, blk) in ordered.enumerated() {
                            let x1 = max(0, CGFloat(Double(blk.startEpochSec - startEpoch) / span) * size.width)
                            let x2 = min(size.width, CGFloat(Double(blk.endEpochSec - startEpoch) / span) * size.width)
                            let w = max(x2 - x1, 3.0)
                            let yCenter = padTop + (CGFloat(rowIndex(blk.stage)) + 0.5) * rowH
                            let isSelected = activeIdx == idx
                            let rect = CGRect(x: x1, y: yCenter - barH / 2, width: w, height: barH)
                            let baseColor = stageColor(blk.stage)
                            let fillAlpha: Double = !hasSelection ? 1.0 : (isSelected ? 1.0 : 0.30)
                            ctx.fill(Path(roundedRect: rect, cornerRadius: 4.0), with: .color(baseColor.opacity(fillAlpha)))

                            if isSelected {
                                let midX = (x1 + x2) / 2.0
                                var vDash = Path()
                                vDash.move(to: CGPoint(x: midX, y: 0))
                                vDash.addLine(to: CGPoint(x: midX, y: size.height))
                                ctx.stroke(
                                    vDash,
                                    with: .color(AiRedesignPalette.textPrimary.opacity(0.55)),
                                    style: StrokeStyle(lineWidth: 1.15, dash: [3, 3])
                                )
                                ctx.fill(Path(roundedRect: rect, cornerRadius: 4.0), with: .color(baseColor))
                                ctx.stroke(
                                    Path(roundedRect: rect.insetBy(dx: -0.5, dy: -0.5), cornerRadius: 4.5),
                                    with: .color(AiRedesignPalette.isDark ? Color.white.opacity(0.65) : AiRedesignPalette.textPrimary.opacity(0.5)),
                                    lineWidth: 1.1
                                )
                            }
                        }
                    }

                    // Floating adaptive tooltip card anchored cleanly above the selected stage block
                    if let selIdx = activeIdx {
                        let blk = ordered[selIdx]
                        let x1 = xForEpoch(blk.startEpochSec)
                        let x2 = xForEpoch(blk.endEpochSec)
                        let midX = (x1 + x2) / 2.0
                        let clampedX = min(max(midX, 74), max(cw - 74, 74))
                        let col = stageColor(blk.stage)
                        let rangeTxt = "\(formatClock(blk.startEpochSec)) - \(formatClock(blk.endEpochSec))"
                        let durTxt = formatBlockDuration(blk.endEpochSec - blk.startEpochSec)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(col)
                                    .frame(width: 7.5, height: 7.5)
                                Text(stageDisplayName(blk.stage))
                                    .font(ImprovingFont.cardTitle(12.5))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text("· \(durTxt)")
                                    .font(ImprovingFont.caption(11))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            Text(rangeTxt)
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(AiRedesignPalette.card)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9)
                        )
                        .shadow(color: AiRedesignPalette.cardShadow, radius: 8, y: 3)
                        .position(x: clampedX, y: -24)
                        .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard !ordered.isEmpty, cw > 1 else { return }
                            let frac = min(max(Double(value.location.x / cw), 0.0), 1.0)
                            let targetEp = Double(startEpoch) + frac * span
                            var bestIdx = 0
                            var bestDist = Double.greatestFiniteMagnitude
                            for (idx, blk) in ordered.enumerated() {
                                let s = Double(blk.startEpochSec)
                                let e = Double(blk.endEpochSec)
                                if targetEp >= s && targetEp <= e {
                                    bestIdx = idx
                                    bestDist = 0
                                    break
                                }
                                let d = min(abs(targetEp - s), abs(targetEp - e))
                                if d < bestDist {
                                    bestDist = d
                                    bestIdx = idx
                                }
                            }
                            if selectedIndex != bestIdx {
                                selectedIndex = bestIdx
                                AppHaptics.selection()
                            }
                        }
                        .onEnded { value in
                            let dragDist = hypot(value.translation.width, value.translation.height)
                            if dragDist >= 8 {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    selectedIndex = nil
                                }
                            }
                        }
                )
            }
            .frame(height: 186)
            .zIndex(activeIdx != nil ? 10 : 0)
        }
        .onChange(of: stages) { _, _ in selectedIndex = nil }
    }
}

/// Small Bevel-style range bracket glyph (`|===|`) shown next to "Rango típico".
struct SleepStageTypicalRangeLegendIcon: View {
    var body: some View {
        Canvas { ctx, sz in
            let midY = sz.height / 2
            let bandRect = CGRect(x: 2, y: midY - 2.5, width: sz.width - 4, height: 5)
            ctx.fill(Path(bandRect), with: .color(BevelColors.textSecondary.opacity(0.35)))
            var leftTick = Path()
            leftTick.move(to: CGPoint(x: 1.5, y: 1))
            leftTick.addLine(to: CGPoint(x: 1.5, y: sz.height - 1))
            var rightTick = Path()
            rightTick.move(to: CGPoint(x: sz.width - 1.5, y: 1))
            rightTick.addLine(to: CGPoint(x: sz.width - 1.5, y: sz.height - 1))
            ctx.stroke(leftTick, with: .color(BevelColors.textSecondary.opacity(0.85)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            ctx.stroke(rightTick, with: .color(BevelColors.textSecondary.opacity(0.85)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
        .frame(width: 15, height: 11)
    }
}

/// Bevel-style circular sleep-stage progress ring with the clinical "Rango típico" band & boundary ticks.
struct SleepStageTypicalRing: View {
    let fraction: Double // 0.0 ... 1.0 (measured stage %)
    let typicalRange: ClosedRange<Double> // e.g. 0.20...0.25 for REM
    let color: Color
    var size: CGFloat = 44
    var lineWidth: CGFloat = 4.6

    var body: some View {
        Canvas { ctx, sz in
            let center = CGPoint(x: sz.width / 2, y: sz.height / 2)
            let radius = min(sz.width, sz.height) / 2 - lineWidth * 0.72

            // 1. Base ring groove
            let fullRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            ctx.stroke(Path(ellipseIn: fullRect), with: .color(BevelColors.trackGroove), style: StrokeStyle(lineWidth: lineWidth))

            // 2. Typical/recommended range translucent band arc (clockwise from 12 o'clock = -90 deg)
            let rangeStartDeg = -90.0 + min(max(typicalRange.lowerBound, 0.0), 1.0) * 360.0
            let rangeEndDeg = -90.0 + min(max(typicalRange.upperBound, 0.0), 1.0) * 360.0
            if rangeEndDeg > rangeStartDeg {
                var band = Path()
                band.addArc(
                    center: center,
                    radius: radius,
                    startAngle: .degrees(rangeStartDeg),
                    endAngle: .degrees(rangeEndDeg),
                    clockwise: false
                )
                ctx.stroke(
                    band,
                    with: .color(BevelColors.textPrimary.opacity(BevelColors.isDarkMode ? 0.22 : 0.16)),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt)
                )
            }

            // 3. Actual stage progress arc
            let clamped = min(max(fraction, 0.0), 1.0)
            if clamped > 0.001 {
                let sweepFrac = max(clamped, 0.015)
                var prog = Path()
                prog.addArc(
                    center: center,
                    radius: radius,
                    startAngle: .degrees(-90.0),
                    endAngle: .degrees(-90.0 + sweepFrac * 360.0),
                    clockwise: false
                )
                ctx.stroke(prog, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            }

            // 4. Two crisp radial tick markers framing the exact "Rango típico" bounds (matching Bevel!)
            let tickColor = BevelColors.isDarkMode ? Color.white.opacity(0.92) : BevelColors.textPrimary.opacity(0.88)
            for deg in [rangeStartDeg, rangeEndDeg] {
                let rad = deg * .pi / 180.0
                let rIn = radius - lineWidth * 0.68
                let rOut = radius + lineWidth * 0.68
                var tick = Path()
                tick.move(to: CGPoint(x: center.x + cos(rad) * rIn, y: center.y + sin(rad) * rIn))
                tick.addLine(to: CGPoint(x: center.x + cos(rad) * rOut, y: center.y + sin(rad) * rOut))
                ctx.stroke(tick, with: .color(tickColor), style: StrokeStyle(lineWidth: 1.55, lineCap: .round))
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Interactive Overnight Vitals Chart (Literal Match to Screenshots 5, 6, 7, 8: FC / VFC / FR / SpO₂)

enum OvernightVitalTab: String, CaseIterable, Identifiable {
    case fc = "FC"
    case vfc = "VFC"
    case fr = "FR"
    case spo2 = "SpO₂"

    var id: String { rawValue }
}

struct OvernightVitalChart: View {
    let tab: OvernightVitalTab
    let samples: [TimedBiometricPoint]
    var comparisonSamples: [TimedBiometricPoint] = []
    var primaryLegendLabel: String? = nil
    var comparisonLegendLabel: String? = nil
    var referenceLineValue: Double? = nil
    var referenceLineLabel: String? = nil
    var highlightSpans: [ClosedRange<Int64>] = []
    var highlightLegendLabel: String? = nil
    var isDaytimeMode: Bool = false
    var emptyMessageOverride: String? = nil
    var accentOverride: Color? = nil

    @State private var selectedIdx: Int? = nil

    private var accent: Color {
        if let custom = accentOverride { return custom }
        switch tab {
        case .fc: return Color(hex: 0xF06498)
        case .vfc: return Color(hex: 0x5CE1E6)
        case .fr: return Color(hex: 0xA884FF)
        case .spo2: return Color(hex: 0x26B4F6)
        }
    }

    private var unit: String {
        switch tab {
        case .fc: return "ppm"
        case .vfc: return "ms"
        case .fr: return "rpm"
        case .spo2: return "%"
        }
    }

    private func timeLabel(_ pt: TimedBiometricPoint) -> String {
        String(format: "%d:%02d", (pt.minuteOfDay / 60) % 24, pt.minuteOfDay % 60)
    }

    var body: some View {
        if samples.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 22))
                    .foregroundColor(BevelColors.textMuted)
                Text(emptyMessageOverride ?? (isDaytimeMode ? "No hay mediciones de \(tab.rawValue) durante el día" : "No hay mediciones de \(tab.rawValue) durante este sueño"))
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(BevelColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 180)
            .background(RoundedRectangle(cornerRadius: 14).fill(BevelColors.chartTrackSubtle.opacity(0.45)))
        } else {
            let vals = samples.map(\.value)
            let compVals = comparisonSamples.map(\.value)
            let refVals = referenceLineValue.map { [$0] } ?? []
            let allVals = vals + compVals + refVals
            let rawMin = allVals.min() ?? 0
            let rawMax = allVals.max() ?? 100
            let span = max(rawMax - rawMin, tab == .spo2 ? 3.0 : (tab == .fr ? 3.0 : 12.0))
            let yMin = floor(rawMin - span * 0.12)
            let yMax = ceil(rawMax + span * 0.14)
            let ySpan = max(yMax - yMin, 1.0)

            let primaryFirstEp = samples.first?.epochSec ?? 0
            let primaryLastEp = samples.last?.epochSec ?? Int64(max(samples.count - 1, 1))
            let compFirstEp = comparisonSamples.first?.epochSec ?? primaryFirstEp
            let compLastEp = comparisonSamples.last?.epochSec ?? primaryLastEp
            let startEp = (primaryFirstEp > 0 && compFirstEp > 0) ? min(primaryFirstEp, compFirstEp) : primaryFirstEp
            let endEp = (primaryLastEp > 0 && compLastEp > 0) ? max(primaryLastEp, compLastEp) : primaryLastEp
            let hasEpochs = startEp > 0 && endEp > startEp
            let nodeInnerFill = BevelColors.isDarkMode ? Color(hex: 0x111526) : BevelColors.card
            let compAccent = Color(hex: 0x8BA8FF)

            VStack(spacing: 8) {
                if let sel = selectedIdx, sel < samples.count {
                    let pt = samples[sel]
                    let inHighlight = pt.epochSec.map { ep in highlightSpans.contains { $0.contains(ep) } } ?? false
                    let deltaPart: String = {
                        guard let refVal = referenceLineValue, refVal.isFinite else { return "" }
                        let diff = pt.value - refVal
                        return String(format: "%+.1f %@", locale: AppFormatters.esLocale, diff, unit)
                    }()
                    HStack(spacing: 7) {
                        Text(timeLabel(pt))
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                        Text("\(String(format: "%.1f", locale: AppFormatters.esLocale, pt.value)) \(unit)")
                            .font(ImprovingFont.cardTitle(12.5))
                            .monospacedDigit()
                            .foregroundColor(accent)
                        if !deltaPart.isEmpty {
                            Text(deltaPart)
                                .font(ImprovingFont.microLabel(9.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        if inHighlight {
                            Text("Profundo")
                                .font(ImprovingFont.microLabel(8.5))
                                .foregroundColor(Color(hex: 0xA8BCFF))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(hex: 0x4E5CC8, alpha: 0.25)))
                        }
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
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "hand.draw")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(accent)
                        Text("Toca o desliza sobre el gráfico para inspeccionar cada lectura")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                        Spacer()
                    }
                }

                HStack(spacing: 6) {
                    GeometryReader { geo in
                        let w = geo.size.width
                        let h = geo.size.height
                        let xForEpoch: (Int64?, Int, Int) -> CGFloat = { ep, idx, total in
                            if hasEpochs, let e = ep {
                                let frac = min(max(Double(e - startEp) / Double(endEp - startEp), 0.0), 1.0)
                                return CGFloat(frac) * w
                            }
                            return total <= 1 ? w / 2 : CGFloat(idx) / CGFloat(total - 1) * w
                        }
                        let xFor: (Int) -> CGFloat = { idx in
                            xForEpoch(samples[idx].epochSec, idx, samples.count)
                        }
                        let yFor: (Double) -> CGFloat = { v in
                            h * (1.0 - CGFloat(min(max((v - yMin) / ySpan, 0), 1)))
                        }

                        ZStack(alignment: .topLeading) {
                            Canvas { ctx, size in
                                for frac in [0.0, 0.33, 0.66, 1.0] {
                                    let y = size.height * frac
                                    var gp = Path()
                                    gp.move(to: CGPoint(x: 0, y: y))
                                    gp.addLine(to: CGPoint(x: size.width, y: y))
                                    ctx.stroke(gp, with: .color(BevelColors.chartGridLine), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                                }

                                // Optional SWS (Deep sleep) vertical highlight bands behind the overnight HRV curve
                                if hasEpochs && !highlightSpans.isEmpty {
                                    let bandFill = Color(hex: 0x4E5CC8, alpha: 0.22)
                                    let bandTop = Color(hex: 0x7A90EE, alpha: 0.75)
                                    for sp in highlightSpans {
                                        let lo = max(sp.lowerBound, startEp)
                                        let hi = min(sp.upperBound, endEp)
                                        guard hi > lo else { continue }
                                        let x1 = CGFloat(Double(lo - startEp) / Double(endEp - startEp)) * size.width
                                        let x2 = max(CGFloat(Double(hi - startEp) / Double(endEp - startEp)) * size.width, x1 + 3.0)
                                        ctx.fill(Path(CGRect(x: x1, y: 0, width: x2 - x1, height: size.height)), with: .color(bandFill))
                                        var topBar = Path()
                                        topBar.move(to: CGPoint(x: x1, y: 1.5))
                                        topBar.addLine(to: CGPoint(x: x2, y: 1.5))
                                        ctx.stroke(topBar, with: .color(bandTop), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                    }
                                }

                                // Optional horizontal dashed protocol reference line (e.g. final WHOOP weighted HRV)
                                if let refVal = referenceLineValue, refVal.isFinite {
                                    let ry = yFor(refVal)
                                    var refPath = Path()
                                    refPath.move(to: CGPoint(x: 0, y: ry))
                                    refPath.addLine(to: CGPoint(x: size.width, y: ry))
                                    ctx.stroke(
                                        refPath,
                                        with: .color(BevelColors.emeraldEnd.opacity(0.85)),
                                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [5, 4])
                                    )
                                }

                                // Optional secondary sensor comparison overlay (e.g. Apple Watch dashed reference behind WHOOP)
                                if !comparisonSamples.isEmpty {
                                    if comparisonSamples.count >= 2 {
                                        var compLine = Path()
                                        for (idx, pt) in comparisonSamples.enumerated() {
                                            let p = CGPoint(x: xForEpoch(pt.epochSec, idx, comparisonSamples.count), y: yFor(pt.value))
                                            if idx == 0 { compLine.move(to: p) } else { compLine.addLine(to: p) }
                                        }
                                        ctx.stroke(
                                            compLine,
                                            with: .color(compAccent.opacity(0.85)),
                                            style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round, dash: [5, 4])
                                        )
                                    }
                                    if comparisonSamples.count <= 45 {
                                        for (idx, pt) in comparisonSamples.enumerated() {
                                            let p = CGPoint(x: xForEpoch(pt.epochSec, idx, comparisonSamples.count), y: yFor(pt.value))
                                            let r = CGRect(x: p.x - 3.0, y: p.y - 3.0, width: 6.0, height: 6.0)
                                            ctx.fill(Path(ellipseIn: r), with: .color(nodeInnerFill))
                                            ctx.stroke(Path(ellipseIn: r), with: .color(compAccent), lineWidth: 1.5)
                                        }
                                    }
                                }

                                if tab == .fc {
                                    // Screenshot 5: batched pink scatter dots + O(N) prefix-sum smooth purple moving-average curve!
                                    var scatterDots = Path()
                                    for (idx, pt) in samples.enumerated() {
                                        let p = CGPoint(x: xFor(idx), y: yFor(pt.value))
                                        scatterDots.addEllipse(in: CGRect(x: p.x - 2.6, y: p.y - 2.6, width: 5.2, height: 5.2))
                                    }
                                    if !scatterDots.isEmpty {
                                        ctx.fill(scatterDots, with: .color(accent))
                                    }
                                    if samples.count >= 2 {
                                        let n = samples.count
                                        var prefix = [Double](repeating: 0.0, count: n + 1)
                                        for i in 0..<n {
                                            prefix[i + 1] = prefix[i] + samples[i].value
                                        }
                                        let window = max(3, n / 12)
                                        var smooth = Path()
                                        for i in 0..<n {
                                            let lo = max(0, i - window)
                                            let hi = min(n - 1, i + window)
                                            let ma = (prefix[hi + 1] - prefix[lo]) / Double(hi - lo + 1)
                                            let p = CGPoint(x: xFor(i), y: yFor(ma))
                                            if i == 0 { smooth.move(to: p) } else { smooth.addLine(to: p) }
                                        }
                                        ctx.stroke(smooth, with: .color(Color(hex: 0xB388FF)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                                    }
                                } else {
                                    // Screenshots 6, 7, 8: colored polyline + soft gradient fill + hollow dark-centered nodes!
                                    if samples.count >= 2 {
                                        var line = Path()
                                        var fill = Path()
                                        for (idx, pt) in samples.enumerated() {
                                            let p = CGPoint(x: xFor(idx), y: yFor(pt.value))
                                            if idx == 0 {
                                                line.move(to: p)
                                                fill.move(to: CGPoint(x: p.x, y: size.height))
                                                fill.addLine(to: p)
                                            } else {
                                                line.addLine(to: p)
                                                fill.addLine(to: p)
                                            }
                                        }
                                        fill.addLine(to: CGPoint(x: xFor(samples.count - 1), y: size.height))
                                        fill.closeSubpath()
                                        ctx.fill(fill, with: .linearGradient(Gradient(colors: [accent.opacity(0.24), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                                        ctx.stroke(line, with: .color(accent), style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
                                    }
                                    let drawNodes = samples.count <= 65
                                    if drawNodes {
                                        for (idx, pt) in samples.enumerated() {
                                            let p = CGPoint(x: xFor(idx), y: yFor(pt.value))
                                            let r = CGRect(x: p.x - 3.6, y: p.y - 3.6, width: 7.2, height: 7.2)
                                            ctx.fill(Path(ellipseIn: r), with: .color(nodeInnerFill))
                                            ctx.stroke(Path(ellipseIn: r), with: .color(accent), lineWidth: 1.9)
                                        }
                                    }
                                }

                                if let sel = selectedIdx, sel < samples.count {
                                    let sx = xFor(sel)
                                    let sy = yFor(samples[sel].value)
                                    var v = Path()
                                    v.move(to: CGPoint(x: sx, y: 0))
                                    v.addLine(to: CGPoint(x: sx, y: size.height))
                                    ctx.stroke(v, with: .color(BevelColors.chartAxisStroke), style: StrokeStyle(lineWidth: 1.3, dash: [4, 4]))
                                    ctx.fill(Path(ellipseIn: CGRect(x: sx - 5.5, y: sy - 5.5, width: 11, height: 11)), with: .color(BevelColors.card))
                                    ctx.stroke(Path(ellipseIn: CGRect(x: sx - 5.5, y: sy - 5.5, width: 11, height: 11)), with: .color(accent), lineWidth: 2)
                                }
                            }

                            if let sel = selectedIdx, sel < samples.count {
                                let pt = samples[sel]
                                let px = min(max(xFor(sel), 74), max(w - 74, 74))
                                let py = max(yFor(pt.value) - 24, 18)
                                let inHighlight = pt.epochSec.map { ep in highlightSpans.contains { $0.contains(ep) } } ?? false
                                let deltaPart: String = {
                                    guard let refVal = referenceLineValue, refVal.isFinite else { return "" }
                                    let diff = pt.value - refVal
                                    return String(format: " (%+.1f)", locale: AppFormatters.esLocale, diff)
                                }()
                                HStack(spacing: 5) {
                                    Text("\(timeLabel(pt)) · \(String(format: "%.1f", locale: AppFormatters.esLocale, pt.value)) \(unit)\(deltaPart)")
                                        .font(ImprovingFont.caption(11))
                                        .fontWeight(.bold)
                                        .monospacedDigit()
                                        .foregroundColor(.white)
                                    if inHighlight {
                                        Text("Profundo")
                                            .font(ImprovingFont.microLabel(8.5))
                                            .foregroundColor(Color(hex: 0xA8BCFF))
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .background(Capsule().fill(BevelColors.floatingDarkButton))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7))
                                .shadow(color: .black.opacity(0.28), radius: 5, y: 2)
                                .position(x: px, y: py)
                                .allowsHitTesting(false)
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    let dx = abs(val.translation.width)
                                    let dy = abs(val.translation.height)
                                    let isTapLike = dx < 8 && dy < 8
                                    let isHorizontalScrub = dx >= dy * 0.65
                                    guard isTapLike || isHorizontalScrub else { return }
                                    let tx = min(max(val.location.x, 0), w)
                                    if let nearest = samples.indices.min(by: { abs(xFor($0) - tx) < abs(xFor($1) - tx) }) {
                                        if selectedIdx != nearest {
                                            AppHaptics.selection()
                                            selectedIdx = nearest
                                        }
                                    }
                                }
                        )
                    }
                    .frame(height: 176)

                    VStack(alignment: .trailing) {
                        Text("\(Int(yMax.rounded()))")
                        Spacer()
                        Text("\(Int((yMin + ySpan * 0.66).rounded()))")
                        Spacer()
                        Text("\(Int((yMin + ySpan * 0.33).rounded()))")
                        Spacer()
                        Text("\(Int(yMin.rounded()))")
                    }
                    .font(ImprovingFont.caption(10.5))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textMuted)
                    .frame(height: 172)
                }

                if !comparisonSamples.isEmpty || referenceLineLabel != nil || (highlightLegendLabel != nil && !highlightSpans.isEmpty) {
                    HStack(spacing: 12) {
                        if !comparisonSamples.isEmpty {
                            HStack(spacing: 5) {
                                Capsule().fill(accent).frame(width: 12, height: 3)
                                Text(primaryLegendLabel ?? "WHOOP")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                            HStack(spacing: 5) {
                                Capsule().fill(compAccent).frame(width: 12, height: 2.5)
                                Text(comparisonLegendLabel ?? "Apple Watch")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }
                        if let refLbl = referenceLineLabel, referenceLineValue != nil {
                            HStack(spacing: 5) {
                                Rectangle()
                                    .fill(BevelColors.emeraldEnd.opacity(0.9))
                                    .frame(width: 12, height: 2)
                                Text(refLbl)
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.emeraldEnd)
                            }
                        }
                        if let hlLbl = highlightLegendLabel, !highlightSpans.isEmpty {
                            HStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color(hex: 0x4E5CC8, alpha: 0.55))
                                    .frame(width: 9, height: 9)
                                Text(hlLbl)
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(.trailing, 28)
                }

                HStack {
                    if let first = samples.first {
                        HStack(spacing: 4) {
                            Image(systemName: isDaytimeMode ? "sun.max.fill" : "moon.fill").font(.system(size: 10))
                            Text(timeLabel(first))
                        }
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(BevelColors.cardSubtle))
                    }
                    Spacer()
                    if let last = samples.last {
                        HStack(spacing: 4) {
                            Image(systemName: isDaytimeMode ? "clock.fill" : "sun.max.fill").font(.system(size: 10))
                            Text(timeLabel(last))
                        }
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(BevelColors.cardSubtle))
                    }
                }
                .padding(.trailing, 28)
            }
            .onChange(of: tab) { _, _ in selectedIdx = nil }
            .onChange(of: samples) { _, _ in selectedIdx = nil }
        }
    }
}

struct SleepStagesHypnogramBar: View {
    let deepMin: Int
    let remMin: Int
    let lightMin: Int
    let awakeMin: Int

    var body: some View {
        let total = max(deepMin + remMin + lightMin + awakeMin, 1)
        let segmentCount = (deepMin > 0 ? 1 : 0) + (remMin > 0 ? 1 : 0) + (lightMin > 0 ? 1 : 0) + (awakeMin > 0 ? 1 : 0)
        let spacing: CGFloat = 3
        GeometryReader { geo in
            let availW = max(geo.size.width - CGFloat(max(segmentCount - 1, 0)) * spacing, 1)
            HStack(spacing: spacing) {
                if deepMin > 0 {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(BevelColors.indigoEnd)
                        .frame(width: availW * CGFloat(deepMin) / CGFloat(total))
                }
                if remMin > 0 {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(BevelColors.periwinkleStart)
                        .frame(width: availW * CGFloat(remMin) / CGFloat(total))
                }
                if lightMin > 0 {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(BevelColors.skyBlue)
                        .frame(width: availW * CGFloat(lightMin) / CGFloat(total))
                }
                if awakeMin > 0 {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(BevelColors.coralHigh)
                        .frame(width: availW * CGFloat(awakeMin) / CGFloat(total))
                }
            }
        }
        .frame(height: 16)
    }
}

struct ConsistencyHeatmapGrid: View {
    let levels: [Int]

    var body: some View {
        VStack(spacing: 5) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(0..<7, id: \.self) { col in
                        let idx = row * 7 + col
                        let lvl = idx < levels.count ? levels[idx] : 0
                        let bg: Color = switch lvl {
                        case 0: BevelColors.trackGroove
                        case 1: Color(hex: 0x264D3B)
                        case 2: Color(hex: 0x2F855A)
                        default: BevelColors.greenPrimary
                        }
                        RoundedRectangle(cornerRadius: 6)
                            .fill(bg)
                            .frame(height: 22)
                    }
                }
            }
        }
    }
}
