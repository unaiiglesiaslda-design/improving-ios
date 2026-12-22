import SwiftUI
import WidgetKit

// MARK: - Palette & Shared Helpers

enum WatchWidgetPalette {
    static let medallionDark = Color(red: 0.11, green: 0.11, blue: 0.13)
    static let ringCoreDark = Color(red: 0.04, green: 0.04, blue: 0.06)
    static let cardDark = Color(red: 0.08, green: 0.08, blue: 0.10)
    static let subtleWhite = Color.white.opacity(0.68)
    static let mutedWhite = Color.white.opacity(0.46)

    static let improvingEmerald = Color(red: 0.11, green: 0.85, blue: 0.37)

    // Rings
    static let sleepStart = Color(red: 0.66, green: 0.80, blue: 1.0)
    static let sleepMid = Color(red: 0.54, green: 0.62, blue: 1.0)
    static let sleepEnd = Color(red: 0.45, green: 0.46, blue: 0.98)

    static let effortStart = Color(red: 1.0, green: 0.90, blue: 0.42)
    static let effortMid = Color(red: 1.0, green: 0.55, blue: 0.16)
    static let effortEnd = Color(red: 0.99, green: 0.28, blue: 0.10)

    static let recoveryLime = Color(red: 0.84, green: 0.96, blue: 0.22)
    static let recoveryGreen = Color(red: 0.20, green: 0.88, blue: 0.44)
    static let recoveryTeal = Color(red: 0.06, green: 0.78, blue: 0.52)
    static let recoveryAmber = Color(red: 1.0, green: 0.76, blue: 0.16)
    static let recoveryRed = Color(red: 0.98, green: 0.30, blue: 0.26)

    // Stress & Energy
    static let stressTeal = Color(red: 0.28, green: 0.84, blue: 0.80)
    static let stressLime = Color(red: 0.64, green: 0.90, blue: 0.30)
    static let stressYellow = Color(red: 1.0, green: 0.83, blue: 0.15)
    static let stressAmber = Color(red: 1.0, green: 0.55, blue: 0.16)
    static let stressCoral = Color(red: 0.96, green: 0.32, blue: 0.22)

    static let energyLow = Color(red: 1.0, green: 0.35, blue: 0.12)
    static let energyMid = Color(red: 1.0, green: 0.72, blue: 0.16)
    static let energyHigh = Color(red: 0.34, green: 0.88, blue: 0.24)

    // Nutrition & Macros
    static let caloriesPurple = Color(red: 0.68, green: 0.58, blue: 1.0)
    static let caloriesBrightTop = Color(red: 0.84, green: 0.78, blue: 1.0)
    static let fatBlue = Color(red: 0.52, green: 0.68, blue: 1.0)
    static let carbsOrange = Color(red: 1.0, green: 0.66, blue: 0.12)
    static let proteinPink = Color(red: 0.99, green: 0.38, blue: 0.58)
    static let nutritionPink = Color(red: 0.88, green: 0.54, blue: 0.94)
    static let nutritionPeriwinkle = Color(red: 0.52, green: 0.62, blue: 1.0)

    static func recoveryColors(for pct: Int?) -> [Color] {
        guard let v = pct else { return [.gray, .gray] }
        if v >= 67 { return [recoveryLime, recoveryGreen, recoveryTeal] }
        if v >= 34 { return [recoveryAmber, effortMid, recoveryAmber] }
        return [effortMid, recoveryRed, recoveryRed]
    }

    static func recoveryPrimary(for pct: Int?) -> Color {
        guard let v = pct else { return .secondary }
        if v >= 67 { return recoveryGreen }
        if v >= 34 { return recoveryAmber }
        return recoveryRed
    }

    static func energyColor(for pct: Int?) -> Color {
        guard let v = pct else { return .secondary }
        if v >= 60 { return energyHigh }
        if v >= 30 { return energyMid }
        return energyLow
    }

    static func stressColor(for score: Int?) -> Color {
        guard let v = score else { return .secondary }
        if v <= 25 { return stressTeal }
        if v <= 55 { return stressYellow }
        return stressCoral
    }

    static func nutritionQualityWord(for score: Int?) -> String {
        guard let s = score else { return "bloqueado" }
        if s >= 80 { return "óptimo" }
        if s >= 65 { return "bueno" }
        if s >= 40 { return "justo" }
        return "bajo"
    }

    static func compactNumber(_ value: Int) -> String {
        let absV = abs(value)
        if absV >= 1000 {
            return String(format: "%.1fk", locale: Locale(identifier: "es_ES"), Double(value) / 1000.0)
        }
        return "\(value)"
    }

    static func compactGoalK(_ goalKcal: Int) -> String {
        String(format: "%.1fk", locale: Locale(identifier: "es_ES"), Double(max(goalKcal, 100)) / 1000.0)
    }

    static func macroDeltaText(consumed: Int, goal: Int) -> String {
        let diff = goal - consumed
        if diff > 0 { return "Faltan \(diff)g" }
        if diff == 0 { return "Cumplido" }
        return "+\(abs(diff))g"
    }

    /// Seamless angular stops so the 12 o'clock rounded start cap never picks up `colors.last`
    /// from wrapping past 360°.
    static func seamlessRingGradient(colors: [Color]) -> Gradient {
        guard let first = colors.first, let last = colors.last, colors.count >= 2 else {
            return Gradient(colors: colors.isEmpty ? [.white] : colors)
        }
        if colors.count == 2 {
            return Gradient(stops: [
                .init(color: first, location: 0.00),
                .init(color: first, location: 0.04),
                .init(color: last, location: 0.84),
                .init(color: last, location: 0.94),
                .init(color: first, location: 0.975),
                .init(color: first, location: 1.00)
            ])
        }
        let mid = colors[colors.count / 2]
        return Gradient(stops: [
            .init(color: first, location: 0.00),
            .init(color: first, location: 0.04),
            .init(color: mid, location: 0.44),
            .init(color: last, location: 0.84),
            .init(color: last, location: 0.94),
            .init(color: first, location: 0.975),
            .init(color: first, location: 1.00)
        ])
    }

    /// Seamless open-bottom track stops across 0...360° (visible sweep 0...0.76, hidden gap 0.76...1.0).
    static func seamlessOpenArcTrackGradient(colors: [Color], opacity: Double = 0.32) -> Gradient {
        let dimmed = colors.map { $0.opacity(opacity) }
        guard let first = dimmed.first, let last = dimmed.last, dimmed.count >= 2 else {
            return Gradient(colors: dimmed.isEmpty ? [Color.white.opacity(opacity)] : dimmed)
        }
        let mid = dimmed[dimmed.count / 2]
        return Gradient(stops: [
            .init(color: first, location: 0.00),
            .init(color: mid, location: 0.38),
            .init(color: last, location: 0.76),
            .init(color: last, location: 0.84),
            .init(color: first, location: 0.92),
            .init(color: first, location: 1.00)
        ])
    }
}

// MARK: - Rendering-Mode-Safe Container Background
// Critical watchOS 10/11 rule:
// - NEVER emit an opaque Color.black / dark fill in `.accented` or `.vibrant` modes!
//   WatchOS renders opaque pixels in `.accented`/`.vibrant` complications using alpha masking,
//   which turns opaque black into a SOLID WHITE blob.
// - In `.fullColor` (Multicolor faces & Smart Stack), rectangular cards use deep obsidian dark,
//   while circular complications use `.clear` containerBackground with rich obsidian dark medallions inside.
// - In `.accented` / `.vibrant` (tinted/monochrome faces), `.containerBackground` is strictly `.clear`
//   and circular widgets use `AccessoryWidgetBackground()` so backgrounds stay dark/native and NEVER turn white!

struct WatchComplicationBackgroundModifier: ViewModifier {
    let isRectangular: Bool
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        content
            .containerBackground(for: .widget) {
                if isRectangular && renderingMode == .fullColor {
                    WatchWidgetPalette.cardDark
                } else {
                    Color.clear
                }
            }
    }
}

extension View {
    func watchComplicationBackground(rectangular: Bool = false) -> some View {
        modifier(WatchComplicationBackgroundModifier(isRectangular: rectangular))
    }
}

// MARK: - 1. Improving Brand Medallion ("Abrir Improving")

struct ImprovingBrandEmblemView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let strokeW = max(side * 0.105, 2.2)
            let dotSize = max(side * 0.16, 3.2)
            let inset = max(side * 0.185, 3.5)

            ZStack {
                if renderingMode == .fullColor {
                    Circle()
                        .fill(WatchWidgetPalette.medallionDark)
                } else {
                    AccessoryWidgetBackground()
                }

                // Exact Improving AppIcon geometric mark: subtle track + 68% emerald arc + center dot
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.22), lineWidth: strokeW)
                    Circle()
                        .trim(from: 0.0, to: 0.68)
                        .stroke(
                            renderingMode == .fullColor ? WatchWidgetPalette.improvingEmerald : Color.white,
                            style: StrokeStyle(lineWidth: strokeW, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                    Circle()
                        .fill(Color.white)
                        .frame(width: dotSize, height: dotSize)
                }
                .padding(inset)
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - 2. Custom Pure-SwiftUI Macro & Battery Icons (Alpha-safe in all watchOS modes!)

struct MacroAppleIcon: View {
    let color: Color
    var size: CGFloat = 11
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let tint = renderingMode == .fullColor ? color : Color.white
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height

            // Stem / small angled leaf
            var leaf = Path()
            leaf.move(to: CGPoint(x: w * 0.50, y: h * 0.25))
            leaf.addQuadCurve(to: CGPoint(x: w * 0.68, y: h * 0.06), control: CGPoint(x: w * 0.52, y: h * 0.09))
            leaf.addQuadCurve(to: CGPoint(x: w * 0.50, y: h * 0.25), control: CGPoint(x: w * 0.66, y: h * 0.22))
            ctx.fill(leaf, with: .color(tint))

            // Rounded whole fruit apple silhouette (two symmetrical lobes)
            var apple = Path()
            apple.move(to: CGPoint(x: w * 0.50, y: h * 0.30))
            apple.addCurve(
                to: CGPoint(x: w * 0.88, y: h * 0.54),
                control1: CGPoint(x: w * 0.64, y: h * 0.22),
                control2: CGPoint(x: w * 0.88, y: h * 0.32)
            )
            apple.addCurve(
                to: CGPoint(x: w * 0.50, y: h * 0.90),
                control1: CGPoint(x: w * 0.88, y: h * 0.78),
                control2: CGPoint(x: w * 0.66, y: h * 0.96)
            )
            apple.addCurve(
                to: CGPoint(x: w * 0.12, y: h * 0.54),
                control1: CGPoint(x: w * 0.34, y: h * 0.96),
                control2: CGPoint(x: w * 0.12, y: h * 0.78)
            )
            apple.addCurve(
                to: CGPoint(x: w * 0.50, y: h * 0.30),
                control1: CGPoint(x: w * 0.12, y: h * 0.32),
                control2: CGPoint(x: w * 0.36, y: h * 0.22)
            )
            apple.closeSubpath()
            ctx.fill(apple, with: .color(tint))
        }
        .frame(width: size, height: size)
        .widgetAccentable()
    }
}

struct MacroOilBottleIcon: View {
    let color: Color
    var size: CGFloat = 11
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let tint = renderingMode == .fullColor ? color : Color.white
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            ctx.translateBy(x: w / 2, y: h / 2)
            ctx.rotate(by: .degrees(38))
            ctx.translateBy(x: -w / 2, y: -h / 2)

            let neck = CGRect(x: w * 0.38, y: h * 0.06, width: w * 0.24, height: h * 0.24)
            ctx.fill(Path(roundedRect: neck, cornerRadius: 1.0), with: .color(tint))

            // Pure vector even-odd cutout (zero blend modes, 100% alpha-safe across all watchOS modes)
            let bodyRect = CGRect(x: w * 0.24, y: h * 0.28, width: w * 0.52, height: h * 0.64)
            let dot = CGRect(x: w * 0.40, y: h * 0.50, width: w * 0.20, height: h * 0.20)
            var bodyPath = Path()
            bodyPath.addRoundedRect(in: bodyRect, cornerSize: CGSize(width: 2.2, height: 2.2))
            bodyPath.addEllipse(in: dot)
            ctx.fill(bodyPath, with: .color(tint), style: FillStyle(eoFill: true))
        }
        .frame(width: size, height: size)
        .widgetAccentable()
    }
}

struct MacroWheatIcon: View {
    let color: Color
    var size: CGFloat = 11
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let tint = renderingMode == .fullColor ? color : Color.white
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            ctx.translateBy(x: w / 2, y: h / 2)
            ctx.rotate(by: .degrees(38))
            ctx.translateBy(x: -w / 2, y: -h / 2)

            var stem = Path()
            stem.move(to: CGPoint(x: w * 0.5, y: h * 0.14))
            stem.addLine(to: CGPoint(x: w * 0.5, y: h * 0.94))
            ctx.stroke(stem, with: .color(tint), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))

            for row in 0..<3 {
                let y = h * (0.24 + CGFloat(row) * 0.20)
                let leftG = CGRect(x: w * 0.22, y: y, width: w * 0.24, height: h * 0.15)
                let rightG = CGRect(x: w * 0.54, y: y, width: w * 0.24, height: h * 0.15)
                ctx.fill(Path(ellipseIn: leftG), with: .color(tint))
                ctx.fill(Path(ellipseIn: rightG), with: .color(tint))
            }
        }
        .frame(width: size, height: size)
        .widgetAccentable()
    }
}

struct MacroDrumstickIcon: View {
    let color: Color
    var size: CGFloat = 11
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let tint = renderingMode == .fullColor ? color : Color.white
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let head = CGRect(x: w * 0.34, y: h * 0.08, width: w * 0.56, height: h * 0.56)
            ctx.fill(Path(ellipseIn: head), with: .color(tint))

            var leg = Path()
            leg.move(to: CGPoint(x: w * 0.45, y: h * 0.45))
            leg.addLine(to: CGPoint(x: w * 0.24, y: h * 0.76))
            ctx.stroke(leg, with: .color(tint), style: StrokeStyle(lineWidth: 2.3, lineCap: .round))

            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.08, y: h * 0.66, width: w * 0.20, height: h * 0.20)), with: .color(tint))
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.18, y: h * 0.76, width: w * 0.20, height: h * 0.20)), with: .color(tint))
        }
        .frame(width: size, height: size)
        .widgetAccentable()
    }
}

struct MiniBatteryGlyph: View {
    let levelFrac: Double
    let color: Color

    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .stroke(color, lineWidth: 1.0)
                    .frame(width: 11, height: 6)
                RoundedRectangle(cornerRadius: 0.7, style: .continuous)
                    .fill(color)
                    .frame(width: max(7.5 * CGFloat(min(max(levelFrac, 0.08), 1.0)), 1.5), height: 3.4)
                    .padding(.leading, 1.5)
            }
            RoundedRectangle(cornerRadius: 0.6)
                .fill(color)
                .frame(width: 1.4, height: 2.8)
        }
    }
}

// MARK: - 3. Luminous Full Circular Ring (Photos 1, 2, 7: Sueño, Esfuerzo, Recuperación)

struct LuminousRingGauge: View {
    let value: Int?
    let colors: [Color]
    let trackColor: Color
    var targetLowPct: Int? = nil
    var targetHighPct: Int? = nil
    var lineWidth: CGFloat = 5.4
    var fontSize: CGFloat = 15.5
    var showInnerGlow: Bool = true
    var useSystemPlateWhenAccented: Bool = true

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    private var progress: Double {
        guard let v = value else { return 0 }
        return min(max(Double(v) / 100.0, 0.0), 1.0)
    }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let radius = (side - lineWidth) / 2.0
            let glowColor = colors.last ?? .white

            ZStack {
                if renderingMode == .fullColor {
                    Circle()
                        .fill(WatchWidgetPalette.ringCoreDark)

                    if showInnerGlow && !isLuminanceReduced && value != nil {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [Color.clear, glowColor.opacity(0.34)],
                                    center: .center,
                                    startRadius: side * 0.14,
                                    endRadius: side * 0.48
                                )
                            )
                            .padding(lineWidth * 0.35)
                    }
                } else if useSystemPlateWhenAccented {
                    AccessoryWidgetBackground()
                }

                // Track ring
                Circle()
                    .stroke(
                        renderingMode == .fullColor ? trackColor.opacity(0.32) : Color.white.opacity(0.24),
                        lineWidth: lineWidth
                    )
                    .padding(lineWidth / 2.0)

                // Vivid progress arc (seamless angular stops at 12 o'clock)
                if progress > 0 {
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            renderingMode == .fullColor
                                ? AnyShapeStyle(
                                    AngularGradient(
                                        gradient: WatchWidgetPalette.seamlessRingGradient(colors: colors),
                                        center: .center,
                                        startAngle: .degrees(0),
                                        endAngle: .degrees(360)
                                    )
                                )
                                : AnyShapeStyle(Color.white),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .padding(lineWidth / 2.0)
                        .widgetAccentable()
                }

                // Target-range white ticks for Esfuerzo (Photos 2 & 7)
                if let lo = targetLowPct, let hi = targetHighPct, hi > lo {
                    tickMarker(pct: lo, radius: radius, length: lineWidth + 0.6)
                    tickMarker(pct: min(hi, 100), radius: radius, length: lineWidth + 0.6)
                }

                Text(value.map { "\($0)" } ?? "—")
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func tickMarker(pct: Int, radius: CGFloat, length: CGFloat) -> some View {
        let deg = Double(min(max(pct, 0), 100)) * 3.6 - 90.0
        return Rectangle()
            .fill(Color.white.opacity(0.95))
            .frame(width: length, height: 1.5)
            .offset(x: radius)
            .rotationEffect(.degrees(deg))
    }
}

// MARK: - 4. Segmented Radial Tick Gauge (Photo 3 Estrés, Photo 6 & 14 Nutrición)

struct SegmentedRadialGauge: View {
    let value: Int?
    let isStressSpectrum: Bool
    var isLocked: Bool = false
    var bottomStatusLabel: String? = nil // Renders status word instead of 0/100 (Photo 14)
    var tickCount: Int = 24
    var fontSize: CGFloat = 16
    var useSystemPlateWhenAccented: Bool = true

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let litTicks: Int = {
                guard !isLocked, let v = value else { return 0 }
                return Int((Double(min(max(v, 0), 100)) / 100.0 * Double(tickCount)).rounded())
            }()

            ZStack {
                if renderingMode == .fullColor {
                    Circle()
                        .fill(WatchWidgetPalette.medallionDark)
                } else if useSystemPlateWhenAccented {
                    AccessoryWidgetBackground()
                }

                // 24 radial ticks sweeping 256° from bottom-left (+142°) clockwise to bottom-right (+398°)
                ZStack {
                    ForEach(0..<tickCount, id: \.self) { idx in
                        let frac = Double(idx) / Double(max(tickCount - 1, 1))
                        let angleDeg = 142.0 + frac * 256.0
                        let isLit = idx < litTicks
                        let col = tickColor(frac: frac, isLit: isLit)
                        Capsule()
                            .fill(col)
                            .frame(width: max(side * 0.044, 1.6), height: side * 0.145)
                            .offset(y: -(side * 0.395))
                            .rotationEffect(.degrees(angleDeg + 90.0))
                    }
                }
                .widgetAccentable()

                if isLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: fontSize * 0.85, weight: .semibold))
                        .foregroundColor(.white)
                } else {
                    Text(value.map { "\($0)" } ?? "—")
                        .font(.system(size: fontSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                        .offset(y: bottomStatusLabel == nil ? -1.0 : -3.5)
                }

                if let statusWord = bottomStatusLabel {
                    Text(statusWord)
                        .font(.system(size: max(side * 0.175, 8.0), weight: .semibold, design: .rounded))
                        .foregroundColor(renderingMode == .fullColor ? WatchWidgetPalette.nutritionPeriwinkle : .white.opacity(0.75))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .offset(y: side * 0.30)
                        .widgetAccentable()
                } else {
                    HStack {
                        Text("0")
                            .foregroundColor(renderingMode == .fullColor ? (isStressSpectrum ? WatchWidgetPalette.stressTeal : .white.opacity(0.85)) : .white.opacity(0.7))
                        Spacer()
                        Text("100")
                            .foregroundColor(renderingMode == .fullColor ? (isStressSpectrum ? WatchWidgetPalette.stressCoral : .white.opacity(0.85)) : .white.opacity(0.7))
                    }
                    .font(.system(size: max(side * 0.14, 6.5), weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .frame(width: side * 0.56)
                    .offset(y: side * 0.36)
                }
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func tickColor(frac: Double, isLit: Bool) -> Color {
        if renderingMode != .fullColor {
            return isLit ? Color.white : Color.white.opacity(0.22)
        }
        let base: Color
        if isStressSpectrum {
            if frac < 0.22 { base = WatchWidgetPalette.stressTeal }
            else if frac < 0.44 { base = WatchWidgetPalette.stressLime }
            else if frac < 0.65 { base = WatchWidgetPalette.stressYellow }
            else if frac < 0.84 { base = WatchWidgetPalette.stressAmber }
            else { base = WatchWidgetPalette.stressCoral }
        } else {
            base = frac < 0.45 ? WatchWidgetPalette.nutritionPink : WatchWidgetPalette.nutritionPeriwinkle
        }
        return isLit ? base : base.opacity(0.24)
    }
}

// MARK: - 5. Open-Bottom Arc Ring (Photo 3 Energy, Photos 4-6 Macros/Calories, Photo 15 3-Rings)

struct OpenBottomArcRing<BottomIcon: View>: View {
    let valueText: String
    let progress: Double // 0...1
    let strokeColor: Color
    var trackColors: [Color]? = nil
    var lineWidth: CGFloat = 4.8
    var fontSize: CGFloat = 15.0
    var useSystemPlateWhenAccented: Bool = true
    @ViewBuilder let bottomIcon: () -> BottomIcon

    @Environment(\.widgetRenderingMode) private var renderingMode

    private let sweepFraction: Double = 0.76 // ~274° open-bottom arc
    private let startDegrees: Double = 133.0 // bottom-left start

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let clamped = min(max(progress, 0.0), 1.0)

            ZStack {
                if renderingMode == .fullColor {
                    Circle()
                        .fill(WatchWidgetPalette.medallionDark)
                } else if useSystemPlateWhenAccented {
                    AccessoryWidgetBackground()
                }

                // Open-bottom track
                Circle()
                    .trim(from: 0, to: sweepFraction)
                    .stroke(
                        renderingMode == .fullColor
                            ? (trackColors != nil
                                ? AnyShapeStyle(
                                    AngularGradient(
                                        gradient: WatchWidgetPalette.seamlessOpenArcTrackGradient(colors: trackColors!, opacity: 0.32),
                                        center: .center,
                                        startAngle: .degrees(0),
                                        endAngle: .degrees(360)
                                    )
                                )
                                : AnyShapeStyle(strokeColor.opacity(0.24)))
                            : AnyShapeStyle(Color.white.opacity(0.22)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(startDegrees))
                    .padding(lineWidth / 2.0)

                // Active fill arc
                if clamped > 0.01 {
                    Circle()
                        .trim(from: 0, to: sweepFraction * clamped)
                        .stroke(
                            renderingMode == .fullColor ? strokeColor : Color.white,
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(startDegrees))
                        .padding(lineWidth / 2.0)
                        .widgetAccentable()
                }

                Text(valueText)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                    .padding(.horizontal, lineWidth + 3)
                    .offset(y: -1.5)

                bottomIcon()
                    .offset(y: side * 0.36)
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - 6. Rectangular Stress / Energy Timeline Chart (Photos 8, 9, 10, 11)

struct RectangularTimelineChartView: View {
    let points: [WatchSeriesPoint]
    let currentValue: Int?
    let isEnergyMode: Bool
    let windowHours: Int // 6 or 24
    var sleepEvent: WatchTimelineEventIcon? = nil
    var rechargeSpans: [WatchSleepStageSlice] = []
    var referenceDate: Date = Date()

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let nowComps = Calendar.current.dateComponents([.hour, .minute], from: referenceDate)
        let nowMin = (nowComps.hour ?? 12) * 60 + (nowComps.minute ?? 0)
        let sortedAll = points.sorted { $0.minuteOfDay < $1.minuteOfDay }

        let windowEndMin: Int = {
            if windowHours >= 24 {
                return 1440
            }
            let baseEnd = min(max(nowMin, sortedAll.last?.minuteOfDay ?? nowMin), 1440)
            return max(baseEnd, 360)
        }()
        let windowStartMin: Int = {
            if windowHours >= 24 {
                return 0
            }
            return max(windowEndMin - 360, 0)
        }()
        let filtered: [WatchSeriesPoint] = {
            if windowHours == 6 {
                return sortedAll.filter { $0.minuteOfDay >= windowStartMin && $0.minuteOfDay <= windowEndMin }
            }
            return sortedAll
        }()
        let spanMin = Double(max(windowEndMin - windowStartMin, 60))
        let midMin = (windowStartMin + windowEndMin) / 2
        let liveVal = filtered.last.map { Int($0.value.rounded()) } ?? currentValue

        VStack(spacing: 2) {
            HStack(spacing: 3) {
                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height

                    // Vertical grid lines (4 intervals matching Photos 8..11)
                    for frac in [0.0, 0.25, 0.50, 0.75, 0.995] {
                        let x = w * CGFloat(frac)
                        var g = Path()
                        g.move(to: CGPoint(x: x, y: 2))
                        g.addLine(to: CGPoint(x: x, y: h))
                        ctx.stroke(g, with: .color(Color.white.opacity(frac > 0.95 ? 0.30 : 0.14)), lineWidth: frac > 0.95 ? 1.0 : 0.7)
                    }

                    // Sleep blue top bar in Energy All-Day chart (Photo 10)
                    if isEnergyMode && windowHours >= 24, let slp = sleepEvent {
                        let endM = slp.endMinuteOfDay ?? min(slp.minuteOfDay + 360, 1440)
                        let startM = max(0, slp.minuteOfDay * 2 - endM)
                        let x0 = w * CGFloat(min(max(Double(startM - windowStartMin) / spanMin, 0), 1))
                        let x1 = max(w * CGFloat(min(max(Double(endM - windowStartMin) / spanMin, 0), 1)), x0 + 10)
                        let barRect = CGRect(x: x0, y: 1, width: x1 - x0, height: 1.8)
                        ctx.fill(Path(barRect), with: .color(renderingMode == .fullColor ? WatchWidgetPalette.sleepEnd : Color.white.opacity(0.65)))
                    }

                    guard !filtered.isEmpty else { return }

                    func pt(_ p: WatchSeriesPoint) -> CGPoint {
                        let x = w * CGFloat(min(max(Double(p.minuteOfDay - windowStartMin) / spanMin, 0), 1))
                        let y = 3 + (h - 6) * CGFloat(1.0 - min(max(p.value / 100.0, 0), 1))
                        return CGPoint(x: x, y: y)
                    }

                    // Split across >70 min watch-off gaps (Photo 9)
                    var segments: [[WatchSeriesPoint]] = []
                    var cur: [WatchSeriesPoint] = []
                    for p in filtered {
                        if let last = cur.last, p.minuteOfDay - last.minuteOfDay > 70 {
                            segments.append(cur)
                            cur = [p]
                        } else {
                            cur.append(p)
                        }
                    }
                    if !cur.isEmpty { segments.append(cur) }

                    let gradColors: [Color] = {
                        guard renderingMode == .fullColor else { return [Color.white, Color.white.opacity(0.55)] }
                        if isEnergyMode {
                            return [WatchWidgetPalette.energyHigh, WatchWidgetPalette.energyMid, WatchWidgetPalette.energyLow]
                        }
                        return [WatchWidgetPalette.stressCoral, WatchWidgetPalette.stressAmber, WatchWidgetPalette.stressYellow, WatchWidgetPalette.stressLime, WatchWidgetPalette.stressTeal]
                    }()

                    for seg in segments where seg.count >= 2 {
                        var line = Path()
                        var area = Path()
                        let p0 = pt(seg[0])
                        line.move(to: p0)
                        area.move(to: CGPoint(x: p0.x, y: h))
                        area.addLine(to: p0)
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
                                Gradient(colors: gradColors.map { $0.opacity(isEnergyMode ? 0.34 : 0.26) } + [Color.clear]),
                                startPoint: CGPoint(x: 0, y: 0),
                                endPoint: CGPoint(x: 0, y: h)
                            )
                        )
                        ctx.stroke(
                            line,
                            with: .linearGradient(Gradient(colors: gradColors), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                        )
                    }

                    // Live endpoint dot
                    if let lastP = filtered.last {
                        let lp = pt(lastP)
                        let dotColor: Color = renderingMode == .fullColor
                            ? (isEnergyMode ? WatchWidgetPalette.energyColor(for: liveVal) : WatchWidgetPalette.stressColor(for: liveVal))
                            : .white
                        ctx.fill(Path(ellipseIn: CGRect(x: lp.x - 2.6, y: lp.y - 2.6, width: 5.2, height: 5.2)), with: .color(dotColor))
                    }
                }
                .widgetAccentable()

                // Right Y-axis (100 / current / 0)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("100")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchWidgetPalette.subtleWhite)
                    Spacer(minLength: 0)
                    if let lv = liveVal {
                        Text("\(lv)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                    }
                    Spacer(minLength: 0)
                    Text("0")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchWidgetPalette.subtleWhite)
                }
                .frame(width: 19)
            }
            .overlay {
                if filtered.isEmpty {
                    Text("Sin datos")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchWidgetPalette.mutedWhite)
                        .padding(.trailing, 20)
                }
            }

            // Bottom subtle green recharge track projected into the visible window [windowStartMin, windowEndMin]
            if isEnergyMode && !filtered.isEmpty {
                GeometryReader { geo in
                    let w = max(geo.size.width - 22, 1)
                    let projectedSpans: [(x0: CGFloat, width: CGFloat)] = rechargeSpans.prefix(4).compactMap { sp in
                        let spanStartMin = sp.startFrac * 1440.0
                        let spanEndMin = sp.endFrac * 1440.0
                        let clippedStart = max(spanStartMin, Double(windowStartMin))
                        let clippedEnd = min(spanEndMin, Double(windowEndMin))
                        guard clippedEnd > clippedStart else { return nil }
                        let f0 = min(max((clippedStart - Double(windowStartMin)) / spanMin, 0.0), 1.0)
                        let f1 = min(max((clippedEnd - Double(windowStartMin)) / spanMin, f0), 1.0)
                        let x0 = w * CGFloat(f0)
                        let sw = min(max(w * CGFloat(f1 - f0), 4), max(w - x0, 0))
                        return sw > 0.5 ? (x0, sw) : nil
                    }
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12)).frame(width: w, height: 2.5)
                        ForEach(Array(projectedSpans.enumerated()), id: \.offset) { _, seg in
                            Capsule()
                                .fill(renderingMode == .fullColor ? WatchWidgetPalette.energyHigh.opacity(0.55) : Color.white.opacity(0.45))
                                .frame(width: seg.width, height: 2.5)
                                .offset(x: seg.x0)
                                .widgetAccentable()
                        }
                    }
                }
                .frame(height: 3)
            }

            if !filtered.isEmpty {
                HStack {
                    Text(formatMod(windowStartMin))
                    Spacer()
                    Text(formatMod(midMin))
                    Spacer()
                    Text(formatMod(windowEndMin))
                    Spacer().frame(width: 20)
                }
                .font(.system(size: 8.0, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundColor(WatchWidgetPalette.subtleWhite)
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
    }

    private func formatMod(_ mod: Int) -> String {
        let clamped = ((mod % 1440) + 1440) % 1440
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}

// MARK: - 7. Rectangular Weekly Calories Bar Chart (Photo 12: Resumen de calorías)

struct RectangularWeeklyCaloriesBarView: View {
    let weeklyKcal7d: [Int]
    let consumedToday: Int
    let goalKcal: Int
    var hasData: Bool = true

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let vals: [Int] = weeklyKcal7d.count == 7
            ? weeklyKcal7d
            : (Array(repeating: 0, count: max(7 - weeklyKcal7d.count, 0)) + Array(weeklyKcal7d.suffix(7)))
        let safeGoal = max(goalKcal, 500)
        let maxV = max(max(vals.max() ?? safeGoal, safeGoal), 500)
        let diff = consumedToday - safeGoal
        let goalFrac = min(max(Double(safeGoal) / Double(maxV), 0.15), 0.92)

        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let barAreaH = max(h * 0.86, 1)
            let goalY = max(min((h - 1.0) - barAreaH * CGFloat(goalFrac), h - 8.0), 8.0)

            ZStack(alignment: .bottomLeading) {
                // 7 vertical bars (past 6 muted, today bright lavender)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(0..<7, id: \.self) { idx in
                        let v = max(vals[idx], 0)
                        let frac = min(max(Double(v) / Double(maxV), 0.08), 1.0)
                        let isToday = (idx == 6)
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(
                                renderingMode == .fullColor
                                    ? (isToday
                                        ? LinearGradient(colors: [WatchWidgetPalette.caloriesBrightTop, WatchWidgetPalette.caloriesPurple], startPoint: .top, endPoint: .bottom)
                                        : LinearGradient(colors: [Color(red: 0.30, green: 0.28, blue: 0.42), Color(red: 0.16, green: 0.15, blue: 0.22)], startPoint: .top, endPoint: .bottom))
                                    : LinearGradient(colors: [isToday ? Color.white : Color.white.opacity(0.24), isToday ? Color.white.opacity(0.85) : Color.white.opacity(0.18)], startPoint: .top, endPoint: .bottom)
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: max(h * CGFloat(frac) * 0.86, 4))
                            .widgetAccentable(isToday)
                    }
                }
                .padding(.trailing, 24)
                .padding(.bottom, 1)

                // Horizontal dotted goal line + right compact goal label (e.g. "2,1k")
                Path { p in
                    p.move(to: CGPoint(x: 0, y: goalY))
                    p.addLine(to: CGPoint(x: w, y: goalY))
                }
                .stroke(
                    renderingMode == .fullColor ? WatchWidgetPalette.caloriesBrightTop.opacity(0.70) : Color.white.opacity(0.55),
                    style: StrokeStyle(lineWidth: 1.2, dash: [1.8, 2.6])
                )
                .widgetAccentable()

                Text(WatchWidgetPalette.compactGoalK(safeGoal))
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(renderingMode == .fullColor ? WatchWidgetPalette.caloriesBrightTop : .white)
                    .position(x: w - 12, y: max(goalY, 8))
                    .widgetAccentable()

                // Bottom-left bold overlay ("225 kcal de más" or "450 faltan kcal")
                VStack(alignment: .leading, spacing: -1) {
                    if hasData {
                        Text("\(abs(diff))")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        Text(diff > 0 ? "kcal de más" : "faltan kcal")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundColor(Color.white.opacity(0.78))
                    } else {
                        Text("—")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(.white.opacity(0.7))
                        Text("Sin registro")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundColor(Color.white.opacity(0.68))
                    }
                }
                .padding(.leading, 2)
                .padding(.bottom, 2)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
    }
}

// MARK: - 8. Mini Macro Progress Ring (Photo 13: Resumen de Macronutrientes Lista)

struct MiniMacroRing: View {
    let progress: Double
    let color: Color
    var size: CGFloat = 13.5

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        ZStack {
            Circle()
                .stroke(renderingMode == .fullColor ? color.opacity(0.26) : Color.white.opacity(0.22), lineWidth: 2.3)
            Circle()
                .trim(from: 0, to: min(max(progress, 0.0), 1.0))
                .stroke(
                    renderingMode == .fullColor ? color : Color.white,
                    style: StrokeStyle(lineWidth: 2.3, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
        .frame(width: size, height: size)
    }
}
