import SwiftUI

enum WatchPalette {
    static let cardSurface = Color(red: 0.125, green: 0.125, blue: 0.145)
    static let cardSurfaceElevated = Color(red: 0.165, green: 0.165, blue: 0.19)
    static let cardBorder = Color.white.opacity(0.10)
    static let track = Color.white.opacity(0.14)
    static let textSecondary = Color.white.opacity(0.68)
    static let textMuted = Color.white.opacity(0.48)

    static let recoveryGreen = Color(red: 0.25, green: 0.85, blue: 0.45)
    static let recoveryLime = Color(red: 0.72, green: 0.90, blue: 0.24)
    static let recoveryAmber = Color(red: 0.98, green: 0.76, blue: 0.18)
    static let recoveryRed = Color(red: 0.95, green: 0.34, blue: 0.32)

    static let strainYellow = Color(red: 0.99, green: 0.82, blue: 0.38)
    static let strainAmber = Color(red: 0.98, green: 0.56, blue: 0.22)
    static let strainCoral = Color(red: 0.96, green: 0.34, blue: 0.14)

    static let sleepIndigo = Color(red: 0.46, green: 0.55, blue: 0.98)
    static let sleepPeriwinkle = Color(red: 0.68, green: 0.78, blue: 1.0)
    static let sleepDeepPurple = Color(red: 0.52, green: 0.44, blue: 0.96)
    static let sleepAwakeOrange = Color(red: 0.97, green: 0.58, blue: 0.34)

    static let energyTeal = Color(red: 0.34, green: 0.84, blue: 0.78)
    static let energyLime = Color(red: 0.42, green: 0.88, blue: 0.28)
    static let hydrationBlue = Color(red: 0.26, green: 0.64, blue: 0.98)

    static let cardioLavender = Color(red: 0.74, green: 0.72, blue: 0.98)
    static let cardioBand = Color(red: 0.34, green: 0.30, blue: 0.62)
    static let nutritionLavender = Color(red: 0.75, green: 0.73, blue: 0.98)
    static let proteinPink = Color(red: 0.95, green: 0.42, blue: 0.64)
    static let carbsGold = Color(red: 0.97, green: 0.69, blue: 0.18)
    static let fatBlue = Color(red: 0.42, green: 0.62, blue: 0.98)

    static let effortBgTop = Color(red: 0.20, green: 0.08, blue: 0.05)
    static let effortBgBottom = Color(red: 0.08, green: 0.04, blue: 0.03)
    static let recoveryBgTop = Color(red: 0.08, green: 0.16, blue: 0.09)
    static let sleepBgTop = Color(red: 0.10, green: 0.12, blue: 0.22)
    static let stressBgTop = Color(red: 0.04, green: 0.15, blue: 0.14)
    static let healthBgTop = Color(red: 0.06, green: 0.17, blue: 0.11)
    static let cardioBgTop = Color(red: 0.12, green: 0.10, blue: 0.22)
    static let nutritionBgTop = Color(red: 0.14, green: 0.14, blue: 0.22)

    static func recoveryColor(for pct: Int?) -> Color {
        guard let v = pct else { return textMuted }
        if v >= 67 { return recoveryGreen }
        if v >= 34 { return recoveryAmber }
        return recoveryRed
    }

    static func recoveryRingColors(for pct: Int?) -> [Color] {
        guard let v = pct else { return [textMuted, textMuted] }
        if v >= 67 { return [recoveryLime, recoveryGreen] }
        if v >= 34 { return [recoveryAmber, recoveryLime] }
        return [recoveryRed, strainCoral]
    }

    static func stressColor(for score: Int?) -> Color {
        guard let v = score else { return textMuted }
        if v <= 25 { return energyTeal }
        if v <= 55 { return recoveryAmber }
        return strainCoral
    }

    static func stressLabel(for score: Int?) -> String {
        guard let v = score else { return "Sin datos" }
        if v <= 25 { return "Bajo" }
        if v <= 55 { return "Medio" }
        return "Alto"
    }

    static func energyColor(for pct: Int?) -> Color {
        guard let v = pct else { return textMuted }
        if v >= 60 { return energyLime }
        if v >= 25 { return recoveryAmber }
        return strainCoral
    }

    static func vitalSeverityColor(_ severity: String) -> Color {
        switch severity {
        case "normal": return recoveryGreen
        case "warning": return strainAmber
        case "alert": return recoveryRed
        default: return textMuted
        }
    }

    static func hrZoneColor(_ zone: Int) -> Color {
        switch zone {
        case 0: return Color.gray.opacity(0.6)
        case 1: return Color(red: 0.14, green: 0.56, blue: 1.0)
        case 2: return Color(red: 0.98, green: 0.80, blue: 0.14)
        case 3: return Color(red: 0.98, green: 0.58, blue: 0.14)
        case 4: return Color(red: 0.96, green: 0.36, blue: 0.22)
        default: return Color(red: 0.95, green: 0.22, blue: 0.38)
        }
    }

    static func cardioStateColor(_ key: String) -> Color {
        switch key {
        case "gray": return Color.gray
        case "orange": return Color.orange
        case "sky": return Color(red: 0.12, green: 0.68, blue: 0.98)
        case "lavender": return cardioLavender
        case "green": return recoveryGreen
        case "pink": return Color(red: 0.98, green: 0.56, blue: 0.72)
        case "magenta": return Color(red: 0.95, green: 0.20, blue: 0.50)
        default: return textSecondary
        }
    }

    static func sleepToneColor(_ tone: String) -> Color {
        switch tone {
        case "excellent": return Color(red: 0.42, green: 0.62, blue: 1.0)
        case "good": return recoveryGreen
        case "fair": return recoveryAmber
        case "muted": return textMuted
        default: return strainAmber
        }
    }

    static func formatHoursMinutes(_ totalMinutes: Int) -> String {
        let m = max(totalMinutes, 0)
        let h = m / 60
        let rem = m % 60
        if h > 0 { return "\(h) h \(rem) min" }
        return "\(rem) min"
    }

    static func formatHMS(_ totalSeconds: Int) -> String {
        let s = max(totalSeconds, 0)
        let h = s / 3600
        let m = (s % 3600) / 60
        let rem = s % 60
        return String(format: "%d:%02d:%02d", h, m, rem)
    }

    static func rpeDescription(_ rpe: Int) -> String {
        switch rpe {
        case 1...2: return "Muy suave"
        case 3...4: return "Suave"
        case 5: return "Moderado"
        case 6: return "Algo difícil"
        case 7...8: return "Difícil"
        case 9: return "Muy difícil"
        default: return "Máximo"
        }
    }
}

// MARK: - 1. Hero Capsule Ring Card (Photo 001: Esfuerzo / Recuperación / Sueño)

struct WatchHeroCapsuleRingView: View {
    let value: Int?
    let sfSymbol: String
    let iconColor: Color
    let ringColors: [Color]
    let trackTint: Color
    let capsuleTint: Color
    var targetLowPct: Int? = nil
    var targetHighPct: Int? = nil
    var dimmed: Bool = false

    private var progress: Double {
        guard let v = value else { return 0 }
        return min(max(Double(v) / 100.0, 0.0), 1.0)
    }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle()
                    .stroke(trackTint.opacity(0.45), lineWidth: 5.5)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: ringColors + [ringColors.first ?? .clear]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360)
                        ),
                        style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .opacity(dimmed ? 0.55 : 1.0)

                // White target-zone ticks on Effort ring
                if let lo = targetLowPct, let hi = targetHighPct {
                    targetTick(pct: lo, radius: 22.5)
                    targetTick(pct: hi, radius: 22.5)
                }

                Text(value.map { "\($0)" } ?? "—")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white.opacity(value == nil ? 0.45 : (dimmed ? 0.7 : 1.0)))
            }
            .frame(width: 45, height: 45)
            .padding(.top, 3)

            Image(systemName: sfSymbol)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(iconColor)
                .padding(.bottom, 3)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [capsuleTint.opacity(0.28), capsuleTint.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        )
        .overlay(
            Capsule()
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.26), Color.white.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
        )
    }

    private func targetTick(pct: Int, radius: CGFloat) -> some View {
        let deg = Double(min(max(pct, 0), 100)) * 3.6 - 90.0
        return Rectangle()
            .fill(Color.white.opacity(0.92))
            .frame(width: 5.5, height: 1.6)
            .offset(x: radius)
            .rotationEffect(.degrees(deg))
    }
}

// MARK: - 1.5 Whole Fruit Apple Silhouette (HIG-safe replacement for restricted `apple.logo`)

struct WatchWholeAppleIcon: View {
    var color: Color = .white
    var size: CGFloat = 13

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            var leaf = Path()
            leaf.move(to: CGPoint(x: w * 0.50, y: h * 0.25))
            leaf.addQuadCurve(to: CGPoint(x: w * 0.68, y: h * 0.06), control: CGPoint(x: w * 0.52, y: h * 0.09))
            leaf.addQuadCurve(to: CGPoint(x: w * 0.50, y: h * 0.25), control: CGPoint(x: w * 0.66, y: h * 0.22))
            ctx.fill(leaf, with: .color(color))

            var apple = Path()
            apple.move(to: CGPoint(x: w * 0.50, y: h * 0.30))
            apple.addCurve(to: CGPoint(x: w * 0.88, y: h * 0.54), control1: CGPoint(x: w * 0.64, y: h * 0.22), control2: CGPoint(x: w * 0.88, y: h * 0.32))
            apple.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.90), control1: CGPoint(x: w * 0.88, y: h * 0.78), control2: CGPoint(x: w * 0.66, y: h * 0.96))
            apple.addCurve(to: CGPoint(x: w * 0.12, y: h * 0.54), control1: CGPoint(x: w * 0.34, y: h * 0.96), control2: CGPoint(x: w * 0.12, y: h * 0.78))
            apple.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.30), control1: CGPoint(x: w * 0.12, y: h * 0.32), control2: CGPoint(x: w * 0.36, y: h * 0.22))
            apple.closeSubpath()
            ctx.fill(apple, with: .color(color))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 2. Large Detail Ring (Photos 007, 021, 023)

struct WatchLargeDetailRingView: View {
    let value: Int?
    let ringColors: [Color]
    let innerTint: Color
    var targetLowPct: Int? = nil
    var targetHighPct: Int? = nil
    var diameter: CGFloat = 94
    var lineWidth: CGFloat = 9.5

    private var progress: Double {
        guard let v = value else { return 0 }
        return min(max(Double(v) / 100.0, 0.0), 1.0)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(innerTint.opacity(0.16))
                .frame(width: diameter - lineWidth, height: diameter - lineWidth)

            Circle()
                .stroke(Color.white.opacity(0.11), lineWidth: lineWidth)

            // Subtle target band arc behind/on track
            if let lo = targetLowPct, let hi = targetHighPct, hi > lo {
                Circle()
                    .trim(from: Double(lo) / 100.0, to: Double(min(hi, 100)) / 100.0)
                    .stroke(
                        Color.white.opacity(0.22),
                        style: StrokeStyle(lineWidth: lineWidth - 1.5, lineCap: .butt, dash: [2.2, 2.2])
                    )
                    .rotationEffect(.degrees(-90))
            }

            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: ringColors + [ringColors.first ?? .clear]),
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            if let lo = targetLowPct, let hi = targetHighPct, hi > lo {
                let rad = diameter / 2.0
                Rectangle()
                    .fill(Color.white)
                    .frame(width: lineWidth + 1, height: 2)
                    .offset(x: rad)
                    .rotationEffect(.degrees(Double(lo) * 3.6 - 90.0))
                Rectangle()
                    .fill(Color.white)
                    .frame(width: lineWidth + 1, height: 2)
                    .offset(x: rad)
                    .rotationEffect(.degrees(Double(min(hi, 100)) * 3.6 - 90.0))
            }

            Text(value.map { "\($0)%" } ?? "—")
                .font(.system(size: diameter * 0.29, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)
        }
        .frame(width: diameter, height: diameter)
    }
}

// MARK: - 3. Legacy Alias Ring (keeps WatchScoreRingView available everywhere)

struct WatchScoreRingView: View {
    let title: String
    let value: Int?
    let color: Color
    let diameter: CGFloat
    var lineWidth: CGFloat = 5.5
    var dimmed: Bool = false

    private var progress: Double {
        guard let v = value else { return 0 }
        return min(max(Double(v) / 100.0, 0.0), 1.0)
    }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle()
                    .stroke(WatchPalette.track, lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        color.opacity(dimmed ? 0.55 : 1.0),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                Text(value.map { "\($0)" } ?? "—")
                    .font(.system(size: diameter * 0.32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white.opacity(value == nil ? 0.45 : (dimmed ? 0.7 : 1.0)))
            }
            .frame(width: diameter, height: diameter)
            if !title.isEmpty {
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - 4. Mini Activity Ring (Photos 008, 009, 011, 022, 024)

struct WatchMiniActivityRing: View {
    let pct: Int
    let colors: [Color]
    var size: CGFloat = 17

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.16), lineWidth: 2.3)
            Circle()
                .trim(from: 0, to: min(max(Double(pct) / 100.0, 0.0), 1.0))
                .stroke(
                    LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom),
                    style: StrokeStyle(lineWidth: 2.3, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 5. Segmented Semicircular Arc Gauge (Stress 002 & Nutrition 006 / 042)

struct WatchSegmentedArcGauge: View {
    let valuePct: Int?
    let tickCount: Int
    let diameter: CGFloat
    var isStressSpectrum: Bool = true
    var isLocked: Bool = false
    var subtitle: String? = nil

    var body: some View {
        let filledTicks: Int = {
            guard !isLocked, let v = valuePct else { return 0 }
            return Int((Double(min(max(v, 0), 100)) / 100.0 * Double(tickCount)).rounded())
        }()

        ZStack {
            // Outer subtle bezel arc
            Circle()
                .trim(from: 0.0, to: 0.58)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), Color.white.opacity(0.04)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                )
                .rotationEffect(.degrees(166))
                .frame(width: diameter, height: diameter)

            // Radial ticks across 208° sweep (-194° to +14°)
            ForEach(0..<tickCount, id: \.self) { i in
                let frac = Double(i) / Double(max(tickCount - 1, 1))
                let angleDeg = -194.0 + frac * 208.0
                let isLit = i < filledTicks
                let tickColor: Color = {
                    guard isLit else { return Color.white.opacity(0.16) }
                    if isStressSpectrum {
                        if frac < 0.35 { return WatchPalette.energyTeal }
                        if frac < 0.65 { return WatchPalette.recoveryAmber }
                        return WatchPalette.strainCoral
                    } else {
                        return WatchPalette.nutritionLavender
                    }
                }()
                Capsule()
                    .fill(tickColor)
                    .frame(width: 2.1, height: diameter * 0.115)
                    .offset(y: -(diameter * 0.39))
                    .rotationEffect(.degrees(angleDeg + 90.0))
            }

            VStack(spacing: 1) {
                if isLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: diameter * 0.24, weight: .semibold))
                        .foregroundColor(.white)
                } else {
                    Text(valuePct.map { "\($0)" } ?? "—")
                        .font(.system(size: diameter * 0.30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    if let sub = subtitle {
                        Text(sub)
                            .font(.system(size: diameter * 0.155, weight: .bold, design: .rounded))
                            .foregroundColor(isStressSpectrum ? WatchPalette.stressColor(for: valuePct) : WatchPalette.nutritionLavender)
                    }
                }
            }
            .offset(y: diameter * 0.05)
        }
        .frame(width: diameter, height: diameter * 0.80)
    }
}

// MARK: - 6. Segmented Energy Bar (Photo 002)

struct WatchSegmentedEnergyBar: View {
    let pct: Int?
    var segmentCount: Int = 20

    var body: some View {
        let tint = WatchPalette.energyColor(for: pct)
        let lit = Int((Double(min(max(pct ?? 0, 0), 100)) / 100.0 * Double(segmentCount)).rounded())

        HStack(spacing: 7) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(tint)

            HStack(spacing: 2.2) {
                ForEach(0..<segmentCount, id: \.self) { idx in
                    Capsule()
                        .fill(idx < lit ? tint : Color.white.opacity(0.14))
                        .frame(maxWidth: .infinity)
                        .frame(height: 15)
                }
            }

            Text(pct.map { "\($0)" } ?? "—")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(tint)
                .frame(minWidth: 24, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchPalette.cardSurface))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(WatchPalette.cardBorder, lineWidth: 0.6))
    }
}

// MARK: - 7. HR Zone Horizontal Bars (Photos 010, 018)

struct WatchHRZoneBarsView: View {
    let zoneMinutes6: [Int]

    var body: some View {
        let padded = (0..<6).map { idx in idx < zoneMinutes6.count ? max(zoneMinutes6[idx], 0) : 0 }
        let maxMin = max(padded.max() ?? 1, 1)

        VStack(spacing: 7) {
            ForEach(0..<6, id: \.self) { z in
                let mins = padded[z]
                HStack(spacing: 8) {
                    Text("\(z)")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .frame(width: 14, alignment: .leading)

                    GeometryReader { geo in
                        if mins > 0 {
                            let frac = max(Double(mins) / Double(maxMin), 0.08)
                            Capsule()
                                .fill(WatchPalette.hrZoneColor(z))
                                .frame(width: max(geo.size.width * CGFloat(frac), 6), height: 6)
                                .frame(maxHeight: .infinity, alignment: .center)
                        } else {
                            Color.clear
                        }
                    }
                    .frame(height: 14)

                    Text("\(mins) min")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(mins > 0 ? .white.opacity(0.88) : WatchPalette.textMuted)
                        .frame(minWidth: 46, alignment: .trailing)
                }
            }
        }
    }
}

// MARK: - 8. Interval Pill (Photos 038, 040)

struct WatchIntervalPill: View {
    let rangeText: String
    var bandColor: Color = Color.white.opacity(0.35)

    var body: some View {
        HStack(spacing: 6) {
            Text("Intervalo")
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundColor(.white)
            Spacer()
            ZStack {
                Rectangle()
                    .fill(bandColor.opacity(0.35))
                    .frame(width: 12, height: 10)
                VStack(spacing: 8) {
                    Rectangle().fill(Color.white.opacity(0.65)).frame(width: 12, height: 1)
                    Rectangle().fill(Color.white.opacity(0.65)).frame(width: 12, height: 1)
                }
            }
            Text(rangeText)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color.black.opacity(0.45)))
        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.9))
    }
}

// MARK: - 9. Up/Down Status Triangle Badge (Photos 022, 023)

struct WatchStatusTriangleBadge: View {
    let isUp: Bool
    let color: Color

    var body: some View {
        Image(systemName: isUp ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(color)
            .frame(width: 20, height: 20)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color.opacity(0.24)))
    }
}

// MARK: - 10. Cardio Load Sparkline with Optimal Band (Photos 005, 040)

struct WatchCardioLoadChartView: View {
    let points: [Double]
    let optLow: [Double]
    let optHigh: [Double]
    var showNodes: Bool = false
    var height: CGFloat = 56

    var body: some View {
        Canvas { ctx, size in
            guard !points.isEmpty else { return }
            let plotPoints = points.count == 1 ? [points[0], points[0]] : points
            let plotLow = optLow.count == 1 ? [optLow[0], optLow[0]] : optLow
            let plotHigh = optHigh.count == 1 ? [optHigh[0], optHigh[0]] : optHigh
            let allVals = plotPoints + plotLow + plotHigh
            let minV = (allVals.min() ?? 0) * 0.85
            let maxV = max((allVals.max() ?? 10) * 1.12, minV + 5.0)
            let span = max(maxV - minV, 1.0)
            let padX: CGFloat = showNodes ? 8 : 4
            let padY: CGFloat = 8
            let w = max(size.width - padX * 2, 1)
            let h = max(size.height - padY * 2, 1)

            func ptX(_ i: Int) -> CGFloat {
                padX + w * CGFloat(i) / CGFloat(max(plotPoints.count - 1, 1))
            }
            func ptY(_ v: Double) -> CGFloat {
                padY + h * CGFloat(1.0 - (v - minV) / span)
            }

            // Shaded optimal band
            if plotLow.count == plotPoints.count && plotHigh.count == plotPoints.count {
                var band = Path()
                for i in 0..<plotPoints.count {
                    let p = CGPoint(x: ptX(i), y: ptY(plotHigh[i]))
                    if i == 0 { band.move(to: p) } else { band.addLine(to: p) }
                }
                for i in stride(from: plotPoints.count - 1, through: 0, by: -1) {
                    band.addLine(to: CGPoint(x: ptX(i), y: ptY(plotLow[i])))
                }
                band.closeSubpath()
                ctx.fill(band, with: .color(WatchPalette.cardioBand.opacity(0.55)))
            }

            // Load polyline
            var line = Path()
            for i in 0..<plotPoints.count {
                let p = CGPoint(x: ptX(i), y: ptY(plotPoints[i]))
                if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
            }
            ctx.stroke(line, with: .color(WatchPalette.cardioLavender), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))

            if showNodes {
                for i in 0..<plotPoints.count {
                    let c = CGPoint(x: ptX(i), y: ptY(plotPoints[i]))
                    let r: CGFloat = (i == plotPoints.count - 1) ? 4.2 : 3.4
                    let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.14, green: 0.14, blue: 0.18)))
                    ctx.stroke(Path(ellipseIn: rect), with: .color(i == plotPoints.count - 1 ? Color.white.opacity(0.85) : Color.white.opacity(0.55)), lineWidth: 1.6)
                }
            } else if let last = plotPoints.last {
                let c = CGPoint(x: ptX(plotPoints.count - 1), y: ptY(last))
                let halo = CGRect(x: c.x - 6, y: c.y - 6, width: 12, height: 12)
                ctx.fill(Path(ellipseIn: halo), with: .color(Color.white.opacity(0.18)))
                let dot = CGRect(x: c.x - 3.6, y: c.y - 3.6, width: 7.2, height: 7.2)
                ctx.fill(Path(ellipseIn: dot), with: .color(Color(red: 0.16, green: 0.16, blue: 0.20)))
                ctx.stroke(Path(ellipseIn: dot), with: .color(Color.white.opacity(0.75)), lineWidth: 1.8)
            }
        }
        .frame(height: height)
    }
}

// MARK: - 11. Health Monitor Trend Chart with Green Normal Band (Photo 038)

struct WatchHealthBandChartView: View {
    let points: [Double]
    let bandLow: Double
    let bandHigh: Double
    var accent: Color = Color(red: 0.36, green: 0.80, blue: 0.56)

    var body: some View {
        Canvas { ctx, size in
            guard !points.isEmpty else { return }
            let all = points + [bandLow, bandHigh]
            let rawMin = all.min() ?? 0
            let rawMax = all.max() ?? 1
            let padSpan = max((rawMax - rawMin) * 0.22, 0.35)
            let minV = rawMin - padSpan
            let maxV = rawMax + padSpan
            let span = max(maxV - minV, 0.5)

            let padX: CGFloat = 8
            let padY: CGFloat = 8
            let w = max(size.width - padX * 2, 1)
            let h = max(size.height - padY * 2, 1)

            func ptX(_ i: Int) -> CGFloat {
                guard points.count > 1 else { return size.width / 2 }
                return padX + w * CGFloat(i) / CGFloat(points.count - 1)
            }
            func ptY(_ v: Double) -> CGFloat {
                padY + h * CGFloat(1.0 - (v - minV) / span)
            }

            // Shaded normal range band
            let yTop = ptY(bandHigh)
            let yBot = ptY(bandLow)
            let bandRect = CGRect(x: padX, y: min(yTop, yBot), width: w, height: max(abs(yBot - yTop), 4))
            ctx.fill(Path(bandRect), with: .color(accent.opacity(0.24)))

            // Connected segments
            if points.count >= 2 {
                var path = Path()
                for i in 0..<points.count {
                    let p = CGPoint(x: ptX(i), y: ptY(points[i]))
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                ctx.stroke(path, with: .color(accent), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
            }

            for i in 0..<points.count {
                let c = CGPoint(x: ptX(i), y: ptY(points[i]))
                let isLast = (i == points.count - 1)
                if isLast {
                    let halo = CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)
                    ctx.fill(Path(ellipseIn: halo), with: .color(accent.opacity(0.26)))
                }
                let r: CGFloat = isLast ? 4.0 : 3.4
                let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(isLast ? accent : Color(red: 0.08, green: 0.14, blue: 0.10)))
                ctx.stroke(Path(ellipseIn: rect), with: .color(accent), lineWidth: 1.8)
            }
        }
        .frame(height: 70)
    }
}

// MARK: - 12. 4-Stage Sleep Hypnogram (Photo 026)

struct WatchSleepHypnogramView: View {
    let stages: [WatchSleepStageSlice]

    private func stageRow(_ stage: String) -> Int {
        switch stage {
        case "awake": return 0
        case "rem": return 1
        case "core": return 2
        default: return 3 // deep
        }
    }

    private func stageColor(_ stage: String) -> Color {
        switch stage {
        case "awake": return WatchPalette.sleepAwakeOrange
        case "rem": return WatchPalette.sleepPeriwinkle
        case "core": return WatchPalette.sleepIndigo
        default: return WatchPalette.sleepDeepPurple
        }
    }

    var body: some View {
        Canvas { ctx, size in
            guard !stages.isEmpty else { return }
            let rowYs: [CGFloat] = [size.height * 0.12, size.height * 0.36, size.height * 0.62, size.height * 0.86]
            let barH: CGFloat = 7.5
            let padX: CGFloat = 2
            let w = max(size.width - padX * 2, 1)

            var prevEndPt: CGPoint? = nil
            for seg in stages {
                let row = stageRow(seg.stage)
                let x0 = padX + w * CGFloat(seg.startFrac)
                let x1 = max(padX + w * CGFloat(seg.endFrac), x0 + 1.5)
                let y = rowYs[row]
                let col = stageColor(seg.stage)

                if let prev = prevEndPt {
                    var conn = Path()
                    conn.move(to: prev)
                    conn.addLine(to: CGPoint(x: x0, y: y))
                    ctx.stroke(conn, with: .color(col.opacity(0.65)), lineWidth: 1.0)
                }

                let rect = CGRect(x: x0, y: y - barH / 2.0, width: x1 - x0, height: barH)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 1.2), with: .color(col))
                prevEndPt = CGPoint(x: x1, y: y)
            }
        }
        .frame(height: 78)
    }
}

// MARK: - 13. 24h Stress & Energy Chart (Photos 030, 033)

struct WatchTimeline24hChartView: View {
    let points: [WatchSeriesPoint]
    let events: [WatchTimelineEventIcon]
    let currentValue: Int?
    let isEnergyMode: Bool
    var rechargeSpans: [WatchSleepStageSlice] = []

    var body: some View {
        let maxMinOfDay = min(max(points.map(\.minuteOfDay).max() ?? 1140, 360), 1440)
        let axisMaxMin = Double(maxMinOfDay)
        let midMinOfDay = maxMinOfDay / 2

        VStack(spacing: 4) {
            // Event icons row above the chart
            GeometryReader { geo in
                let plotW = max(geo.size.width - 28, 1)
                ZStack(alignment: .leading) {
                    ForEach(events.prefix(6)) { ev in
                        let frac = min(max(Double(ev.minuteOfDay) / axisMaxMin, 0.04), 0.96)
                        let tint: Color = {
                            switch ev.kind {
                            case "sleep", "nap": return WatchPalette.sleepPeriwinkle
                            case "mindfulness": return WatchPalette.recoveryGreen
                            default: return WatchPalette.strainAmber
                            }
                        }()
                        Image(systemName: ev.symbolName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(tint)
                            .position(x: plotW * CGFloat(frac), y: 8)
                    }
                }
            }
            .frame(height: 16)

            // Main chart + right axis (100 / current / 0)
            HStack(spacing: 3) {
                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height

                    // Subtle vertical grid lines
                    for frac in [0.0, 0.50, 0.99] {
                        let x = w * CGFloat(frac)
                        var grid = Path()
                        grid.move(to: CGPoint(x: x, y: 0))
                        grid.addLine(to: CGPoint(x: x, y: h))
                        ctx.stroke(grid, with: .color(Color.white.opacity(0.08)), lineWidth: 0.7)
                    }

                    // Sleep / nap blue shaded backdrop + top cap bar
                    for ev in events where ev.kind == "sleep" || ev.kind == "nap" {
                        let endM = ev.endMinuteOfDay ?? min(ev.minuteOfDay + 30, maxMinOfDay)
                        let startM = ev.kind == "sleep" ? max(0, ev.minuteOfDay * 2 - endM) : ev.minuteOfDay
                        let x0 = w * CGFloat(min(max(Double(startM) / axisMaxMin, 0), 1))
                        let x1 = max(w * CGFloat(min(max(Double(endM) / axisMaxMin, 0), 1)), x0 + 3)
                        ctx.fill(Path(CGRect(x: x0, y: 0, width: x1 - x0, height: h)), with: .color(WatchPalette.sleepIndigo.opacity(0.18)))
                        ctx.fill(Path(CGRect(x: x0, y: 0, width: x1 - x0, height: 2.2)), with: .color(WatchPalette.sleepIndigo))
                    }

                    // Workout subtle vertical markers
                    for ev in events where ev.kind == "workout" {
                        let x = w * CGFloat(min(max(Double(ev.minuteOfDay) / axisMaxMin, 0), 1))
                        var m = Path()
                        m.move(to: CGPoint(x: x, y: 0))
                        m.addLine(to: CGPoint(x: x, y: h))
                        ctx.stroke(m, with: .color(WatchPalette.strainAmber.opacity(0.35)), lineWidth: 1.0)
                    }

                    guard !points.isEmpty else { return }
                    let sorted = points.sorted { $0.minuteOfDay < $1.minuteOfDay }

                    func pt(_ p: WatchSeriesPoint) -> CGPoint {
                        let x = w * CGFloat(min(max(Double(p.minuteOfDay) / axisMaxMin, 0), 1))
                        let y = h * CGFloat(1.0 - min(max(p.value / 100.0, 0), 1))
                        return CGPoint(x: x, y: y)
                    }

                    // Split segments across gaps > 70 min (watch-off intervals)
                    var segments: [[WatchSeriesPoint]] = []
                    var cur: [WatchSeriesPoint] = []
                    for p in sorted {
                        if let last = cur.last, p.minuteOfDay - last.minuteOfDay > 70 {
                            segments.append(cur)
                            cur = [p]
                        } else {
                            cur.append(p)
                        }
                    }
                    if !cur.isEmpty { segments.append(cur) }

                    let gradientColors: [Color] = isEnergyMode
                        ? [WatchPalette.energyLime, WatchPalette.recoveryAmber, WatchPalette.strainCoral]
                        : [WatchPalette.strainCoral, WatchPalette.recoveryAmber, WatchPalette.energyTeal]
                    let strokeGrad = Gradient(colors: gradientColors)

                    for seg in segments where seg.count >= 2 {
                        var line = Path()
                        var area = Path()
                        let firstPt = pt(seg[0])
                        line.move(to: firstPt)
                        area.move(to: CGPoint(x: firstPt.x, y: h))
                        area.addLine(to: firstPt)
                        for i in 1..<seg.count {
                            let cp = pt(seg[i])
                            line.addLine(to: cp)
                            area.addLine(to: cp)
                        }
                        if let lastSeg = seg.last {
                            area.addLine(to: CGPoint(x: pt(lastSeg).x, y: h))
                            area.closeSubpath()
                        }
                        ctx.fill(
                            area,
                            with: .linearGradient(
                                Gradient(colors: gradientColors.map { $0.opacity(0.24) } + [Color.clear]),
                                startPoint: CGPoint(x: 0, y: 0),
                                endPoint: CGPoint(x: 0, y: h)
                            )
                        )
                        ctx.stroke(
                            line,
                            with: .linearGradient(strokeGrad, startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                        )
                    }

                    if let lastP = sorted.last {
                        let lp = pt(lastP)
                        let dotColor = isEnergyMode ? WatchPalette.energyColor(for: currentValue) : WatchPalette.stressColor(for: currentValue)
                        ctx.fill(Path(ellipseIn: CGRect(x: lp.x - 3.5, y: lp.y - 3.5, width: 7, height: 7)), with: .color(dotColor))
                    }
                }
                .frame(height: 86)

                VStack {
                    Text("100")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.textMuted)
                    Spacer()
                    if let cur = currentValue {
                        Text("\(cur)")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                    }
                    Spacer()
                    Text("0")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.textMuted)
                }
                .frame(width: 24, height: 86)
            }

            // Green recharge bar for Energy (Photo 033)
            if isEnergyMode {
                GeometryReader { geo in
                    let w = max(geo.size.width - 28, 1)
                    let scale = 1440.0 / axisMaxMin
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                            .frame(width: w, height: 4)
                        ForEach(Array(rechargeSpans.enumerated()), id: \.offset) { _, sp in
                            let f0 = min(max(sp.startFrac * scale, 0.0), 1.0)
                            let f1 = min(max(sp.endFrac * scale, f0), 1.0)
                            let x0 = w * CGFloat(f0)
                            let spanW = max(w * CGFloat(f1 - f0), 4)
                            Capsule()
                                .fill(WatchPalette.energyLime)
                                .frame(width: spanW, height: 4)
                                .offset(x: x0)
                        }
                        if let first = rechargeSpans.first {
                            let midFrac = min(max(((first.startFrac + first.endFrac) / 2.0) * scale, 0.04), 0.96)
                            let midX = w * CGFloat(midFrac)
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundColor(WatchPalette.energyLime)
                                .padding(.horizontal, 2)
                                .background(Color.black)
                                .offset(x: max(midX - 5, 2))
                        }
                    }
                }
                .frame(height: 11)
            }

            HStack {
                Text("0:00")
                Spacer()
                Text(String(format: "%d:%02d", (midMinOfDay / 60) % 24, midMinOfDay % 60))
                Spacer()
                Text(maxMinOfDay >= 1440 ? "24:00" : String(format: "%d:%02d", (maxMinOfDay / 60) % 24, maxMinOfDay % 60))
                Spacer().frame(width: 24)
            }
            .font(.system(size: 9.5, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundColor(WatchPalette.textMuted)
        }
    }
}
