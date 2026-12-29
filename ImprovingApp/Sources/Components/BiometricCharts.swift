import SwiftUI

// MARK: - Rolling Personal Trend Ribbon Engine (Curved Zone Matching Training Load Ribbon)

enum RollingTrendBandEngine {
    /// Computes a smooth, causal per-day personal trend corridor `(lows, highs)` seeded by `priorValues`
    /// and anchored around `(anchorLow, anchorHigh)`. Uses winsorized EWMA mean + EWMA dispersion so genuine
    /// multi-day physiological drift bends the zone organically while single-day anomalies visibly break out.
    static func compute(
        priorValues: [Double?],
        windowValues: [Double?],
        anchorLow: Double,
        anchorHigh: Double,
        lowerBound: Double? = nil,
        upperBound: Double? = nil
    ) -> (lows: [Double], highs: [Double]) {
        let count = windowValues.count
        guard count > 0 else { return ([], []) }

        let priorReal = priorValues.compactMap { $0 }.filter(\.isFinite)
        let windowReal = windowValues.compactMap { $0 }.filter(\.isFinite)
        let fb = windowReal.first ?? priorReal.first ?? 0.0
        let aLo = anchorLow.isFinite ? anchorLow : (anchorHigh.isFinite ? anchorHigh - 1.0 : fb - 0.5)
        let aHi = anchorHigh.isFinite ? anchorHigh : (anchorLow.isFinite ? anchorLow + 1.0 : fb + 0.5)
        let safeLo = min(aLo, aHi)
        let safeHi = max(aLo, aHi)
        let anchorMid = (safeLo + safeHi) * 0.5
        let anchorHalf = max((safeHi - safeLo) * 0.5, 0.05)

        // Seed starting center from earliest available history (blended gently with anchor when sparse)
        let seedPool: [Double] = !priorReal.isEmpty
            ? Array(priorReal.prefix(10))
            : Array(windowReal.prefix(4))
        var ewmaMean: Double = {
            guard !seedPool.isEmpty else { return anchorMid }
            let sorted = seedPool.sorted()
            let med = sorted[sorted.count / 2]
            if seedPool.count >= 4 { return med }
            return med * 0.72 + anchorMid * 0.28
        }()
        // Exact identity at zero-data: 0.55 * anchorHalf + 0.45 * ((anchorHalf / 1.45) * 1.45) == anchorHalf
        var ewmaDev: Double = anchorHalf / 1.45

        let alphaMean: Double = count <= 14 ? 0.24 : (count <= 45 ? 0.16 : 0.09)
        let alphaDev: Double = alphaMean * 0.65
        let minHalf = anchorHalf * 0.65
        let maxHalf = anchorHalf * 1.38

        func step(with raw: Double?) -> Double {
            if let v = raw, v.isFinite {
                let currentHalf = min(max(0.55 * anchorHalf + 0.45 * (ewmaDev * 1.45), minHalf), maxHalf)
                let spikeCap = currentHalf * 2.4
                let clamped = min(max(v, ewmaMean - spikeCap), ewmaMean + spikeCap)
                ewmaMean = ewmaMean * (1.0 - alphaMean) + clamped * alphaMean
                let absDev = abs(clamped - ewmaMean)
                ewmaDev = ewmaDev * (1.0 - alphaDev) + absDev * alphaDev
            }
            return min(max(0.55 * anchorHalf + 0.45 * (ewmaDev * 1.45), minHalf), maxHalf)
        }

        for pv in priorValues {
            _ = step(with: pv)
        }

        var lows: [Double] = []
        var highs: [Double] = []
        lows.reserveCapacity(count)
        highs.reserveCapacity(count)
        for wv in windowValues {
            let halfW = step(with: wv)
            lows.append(ewmaMean - halfW)
            highs.append(ewmaMean + halfW)
        }

        // Two light zero-phase smoothing passes so the upper/lower ribbon contours flow organically
        func smoothOnce(_ arr: [Double]) -> [Double] {
            guard arr.count >= 3 else { return arr }
            var out = arr
            for i in 1..<(arr.count - 1) {
                out[i] = arr[i - 1] * 0.25 + arr[i] * 0.50 + arr[i + 1] * 0.25
            }
            return out
        }
        lows = smoothOnce(smoothOnce(lows))
        highs = smoothOnce(smoothOnce(highs))

        // Auto-infer non-negative lower bound for strictly non-negative metrics (keeps signed metrics like Δ°C unconstrained)
        let effLower: Double? = {
            if let lb = lowerBound, lb.isFinite { return lb }
            let allNonNeg = safeLo >= 0 && (priorReal.min() ?? 0) >= 0 && (windowReal.min() ?? 0) >= 0
            return allNonNeg ? 0.0 : nil
        }()
        let effUpper: Double? = upperBound.flatMap { $0.isFinite ? $0 : nil }

        let minGap = max(anchorHalf * 0.4, 0.05)
        for i in 0..<count {
            var lo = lows[i]
            var hi = highs[i]
            if hi < lo + minGap {
                let mid = (lo + hi) * 0.5
                lo = mid - minGap * 0.5
                hi = mid + minGap * 0.5
            }
            if let ub = effUpper, hi > ub {
                hi = ub
                if lo > hi - minGap { lo = hi - minGap }
            }
            if let lb = effLower, lo < lb {
                lo = lb
                if hi < lo + minGap { hi = lo + minGap }
                if let ub = effUpper, hi > ub { hi = ub }
            }
            lows[i] = lo
            highs[i] = max(hi, lo)
        }
        return (lows, highs)
    }

    /// Draws an organic curved trend zone polygon with soft vertical shading + top/bottom contour edges,
    /// matching `TrainingLoadOptimalBandChart`'s signature ribbon visual language.
    static func drawCurvedTrendRibbon(
        in ctx: inout GraphicsContext,
        lows: [Double],
        highs: [Double],
        xFor: (Int) -> CGFloat,
        yFor: (Double) -> CGFloat,
        color: Color,
        fillTopOpacity: Double = 0.24,
        fillBottomOpacity: Double = 0.13,
        topStrokeOpacity: Double = 0.55,
        bottomStrokeOpacity: Double = 0.44,
        strokeWidth: CGFloat = 1.2
    ) {
        let n = min(lows.count, highs.count)
        guard n >= 2, lows.prefix(n).allSatisfy(\.isFinite), highs.prefix(n).allSatisfy(\.isFinite) else { return }

        var ribbon = Path()
        var topEdge = Path()
        var botEdge = Path()

        var prevTop = CGPoint(x: xFor(0), y: yFor(highs[0]))
        ribbon.move(to: prevTop)
        topEdge.move(to: prevTop)

        for i in 1..<n {
            let pt = CGPoint(x: xFor(i), y: yFor(highs[i]))
            let midX = (prevTop.x + pt.x) * 0.5
            let c1 = CGPoint(x: midX, y: prevTop.y)
            let c2 = CGPoint(x: midX, y: pt.y)
            ribbon.addCurve(to: pt, control1: c1, control2: c2)
            topEdge.addCurve(to: pt, control1: c1, control2: c2)
            prevTop = pt
        }

        var prevBot = CGPoint(x: xFor(n - 1), y: yFor(lows[n - 1]))
        ribbon.addLine(to: prevBot)
        for i in stride(from: n - 2, through: 0, by: -1) {
            let pt = CGPoint(x: xFor(i), y: yFor(lows[i]))
            let midX = (prevBot.x + pt.x) * 0.5
            ribbon.addCurve(to: pt, control1: CGPoint(x: midX, y: prevBot.y), control2: CGPoint(x: midX, y: pt.y))
            prevBot = pt
        }
        ribbon.closeSubpath()

        var prevBotFwd = CGPoint(x: xFor(0), y: yFor(lows[0]))
        botEdge.move(to: prevBotFwd)
        for i in 1..<n {
            let pt = CGPoint(x: xFor(i), y: yFor(lows[i]))
            let midX = (prevBotFwd.x + pt.x) * 0.5
            botEdge.addCurve(to: pt, control1: CGPoint(x: midX, y: prevBotFwd.y), control2: CGPoint(x: midX, y: pt.y))
            prevBotFwd = pt
        }

        let topMinY = (0..<n).map { yFor(highs[$0]) }.min() ?? 0
        let botMaxY = (0..<n).map { yFor(lows[$0]) }.max() ?? 100
        ctx.fill(
            ribbon,
            with: .linearGradient(
                Gradient(colors: [color.opacity(fillTopOpacity), color.opacity(fillBottomOpacity)]),
                startPoint: CGPoint(x: 0, y: topMinY),
                endPoint: CGPoint(x: 0, y: max(botMaxY, topMinY + 1))
            )
        )
        ctx.stroke(topEdge, with: .color(color.opacity(topStrokeOpacity)), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
        ctx.stroke(botEdge, with: .color(color.opacity(bottomStrokeOpacity)), style: StrokeStyle(lineWidth: max(strokeWidth - 0.1, 0.8), lineCap: .round, lineJoin: .round))
    }
}

// MARK: - Interactive Sparse Baseline Chart (Zero Fabricated Points, Curved Rolling Trend Zone)

struct HealthMetricBaselineChart: View {
    let optionalPoints: [Double?]
    let dates: [String]
    let bandLow: Double
    let bandHigh: Double
    var priorPoints: [Double?] = []
    var rollingBandLow: [Double]? = nil
    var rollingBandHigh: [Double]? = nil
    let averageText: String
    let accentColor: Color
    let valueFormatter: (Double) -> String
    var onPointSelected: (Int?, Double?, String?) -> Void = { _, _, _ in }

    init(
        optionalPoints: [Double?],
        dates: [String],
        bandLow: Double,
        bandHigh: Double,
        priorPoints: [Double?] = [],
        rollingBandLow: [Double]? = nil,
        rollingBandHigh: [Double]? = nil,
        averageText: String,
        accentColor: Color,
        valueFormatter: @escaping (Double) -> String,
        onPointSelected: @escaping (Int?, Double?, String?) -> Void = { _, _, _ in }
    ) {
        self.optionalPoints = optionalPoints
        self.dates = dates
        self.bandLow = bandLow
        self.bandHigh = bandHigh
        self.priorPoints = priorPoints
        self.rollingBandLow = rollingBandLow
        self.rollingBandHigh = rollingBandHigh
        self.averageText = averageText
        self.accentColor = accentColor
        self.valueFormatter = valueFormatter
        self.onPointSelected = onPointSelected
    }

    init(
        points: [Double],
        dates: [String],
        bandLow: Double,
        bandHigh: Double,
        priorPoints: [Double?] = [],
        rollingBandLow: [Double]? = nil,
        rollingBandHigh: [Double]? = nil,
        averageText: String,
        accentColor: Color,
        valueFormatter: @escaping (Double) -> String,
        onPointSelected: @escaping (Int?, Double?, String?) -> Void = { _, _, _ in }
    ) {
        self.optionalPoints = points.map { Optional($0) }
        self.dates = dates
        self.bandLow = bandLow
        self.bandHigh = bandHigh
        self.priorPoints = priorPoints
        self.rollingBandLow = rollingBandLow
        self.rollingBandHigh = rollingBandHigh
        self.averageText = averageText
        self.accentColor = accentColor
        self.valueFormatter = valueFormatter
        self.onPointSelected = onPointSelected
    }

    @State private var selectedIdx: Int? = nil
    @State private var animatedDisplayVal: Double = 0

    var body: some View {
        let validPairs: [(idx: Int, val: Double)] = optionalPoints.enumerated().compactMap { idx, opt in
            guard let v = opt, v.isFinite else { return nil }
            return (idx, v)
        }
        let realVals = validPairs.map(\.val)

        if realVals.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 26))
                    .foregroundColor(BevelColors.textMuted.opacity(0.6))
                Text("No hay mediciones en este período")
                    .font(ImprovingFont.caption(13))
                    .foregroundColor(BevelColors.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 186)
            .background(RoundedRectangle(cornerRadius: 16).fill(BevelColors.chartTrackSubtle.opacity(0.45)))
        } else {
            let resolvedBand: (lows: [Double], highs: [Double]) = {
                if let lo = rollingBandLow, let hi = rollingBandHigh,
                   lo.count == optionalPoints.count, hi.count == optionalPoints.count, lo.count >= 1,
                   lo.allSatisfy(\.isFinite), hi.allSatisfy(\.isFinite) {
                    return (lo, hi)
                }
                return RollingTrendBandEngine.compute(
                    priorValues: priorPoints,
                    windowValues: optionalPoints,
                    anchorLow: bandLow,
                    anchorHigh: bandHigh
                )
            }()
            let bandMinVal = resolvedBand.lows.min() ?? bandLow
            let bandMaxVal = resolvedBand.highs.max() ?? bandHigh
            let minVal = min(realVals.min() ?? bandMinVal, bandMinVal)
            let maxVal = max(realVals.max() ?? bandMaxVal, bandMaxVal)
            let span = max(maxVal - minVal, 0.5)
            let pad = max(span * 0.22, 0.3)
            let chartMin = minVal - pad
            let chartMax = maxVal + pad
            let chartSpan = max(chartMax - chartMin, 0.5)
            let avgVal = realVals.reduce(0, +) / Double(realVals.count)
            let totalSlots = max(optionalPoints.count, 1)
            let showIndividualNodes = validPairs.count <= 45

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    GeometryReader { geo in
                        let w = geo.size.width
                        let h = geo.size.height
                        let xFor: (Int) -> CGFloat = { idx in
                            totalSlots <= 1 ? w / 2 : CGFloat(idx) / CGFloat(totalSlots - 1) * w
                        }
                        let yFor: (Double) -> CGFloat = { v in
                            h * (1.0 - CGFloat(min(max((v - chartMin) / chartSpan, 0), 1)))
                        }

                        ZStack(alignment: .topLeading) {
                            Canvas { ctx, size in
                                for frac in [0.1, 0.37, 0.64, 0.9] {
                                    let y = size.height * frac
                                    var gPath = Path()
                                    gPath.move(to: CGPoint(x: 0, y: y))
                                    gPath.addLine(to: CGPoint(x: size.width, y: y))
                                    ctx.stroke(gPath, with: .color(BevelColors.chartGridLine), lineWidth: 1)
                                }

                                // Organic curved rolling personal trend zone ribbon (matching Training Load ribbon)
                                if resolvedBand.lows.count == 1 && resolvedBand.highs.count == 1 {
                                    RollingTrendBandEngine.drawCurvedTrendRibbon(
                                        in: &ctx,
                                        lows: [resolvedBand.lows[0], resolvedBand.lows[0]],
                                        highs: [resolvedBand.highs[0], resolvedBand.highs[0]],
                                        xFor: { $0 == 0 ? 0 : size.width },
                                        yFor: yFor,
                                        color: accentColor
                                    )
                                } else {
                                    RollingTrendBandEngine.drawCurvedTrendRibbon(
                                        in: &ctx,
                                        lows: resolvedBand.lows,
                                        highs: resolvedBand.highs,
                                        xFor: xFor,
                                        yFor: yFor,
                                        color: accentColor
                                    )
                                }

                                // Dotted average line
                                let avgY = yFor(avgVal)
                                var avgPath = Path()
                                avgPath.move(to: CGPoint(x: 0, y: avgY))
                                avgPath.addLine(to: CGPoint(x: size.width, y: avgY))
                                ctx.stroke(avgPath, with: .color(accentColor.opacity(selectedIdx == nil ? 0.65 : 0.22)), style: StrokeStyle(lineWidth: 1.4, dash: [3, 4]))

                                if let sel = selectedIdx, sel < optionalPoints.count, optionalPoints[sel] != nil {
                                    let sx = xFor(sel)
                                    var vPath = Path()
                                    vPath.move(to: CGPoint(x: sx, y: 0))
                                    vPath.addLine(to: CGPoint(x: sx, y: size.height))
                                    ctx.stroke(vPath, with: .color(BevelColors.textPrimary.opacity(0.28)), style: StrokeStyle(lineWidth: 1.4, dash: [5, 4]))
                                }

                                // Connect real points, breaking gap if > maxGap days missing
                                let maxGap = totalSlots > 120 ? 18 : (totalSlots > 40 ? 7 : 3)
                                if validPairs.count >= 2 {
                                    var seg = Path()
                                    var prevIdx: Int? = nil
                                    for pair in validPairs {
                                        let pt = CGPoint(x: xFor(pair.idx), y: yFor(pair.val))
                                        if let pIdx = prevIdx, (pair.idx - pIdx) <= maxGap {
                                            seg.addLine(to: pt)
                                        } else {
                                            seg.move(to: pt)
                                        }
                                        prevIdx = pair.idx
                                    }
                                    ctx.stroke(seg, with: .color(accentColor), style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
                                }

                                let lastValidIdx = validPairs.last?.idx
                                for pair in validPairs {
                                    let pt = CGPoint(x: xFor(pair.idx), y: yFor(pair.val))
                                    if pair.idx == selectedIdx {
                                        ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 12, y: pt.y - 12, width: 24, height: 24)), with: .color(accentColor.opacity(0.28)))
                                        ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 5.5, y: pt.y - 5.5, width: 11, height: 11)), with: .color(BevelColors.sheetHeaderBg))
                                        ctx.stroke(Path(ellipseIn: CGRect(x: pt.x - 5.5, y: pt.y - 5.5, width: 11, height: 11)), with: .color(accentColor), lineWidth: 2.5)
                                    } else if selectedIdx == nil && pair.idx == lastValidIdx {
                                        ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 11, y: pt.y - 11, width: 22, height: 22)), with: .color(accentColor.opacity(0.26)))
                                        ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10)), with: .color(BevelColors.sheetHeaderBg))
                                        ctx.stroke(Path(ellipseIn: CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10)), with: .color(accentColor), lineWidth: 2.4)
                                    } else if showIndividualNodes {
                                        let rect = CGRect(x: pt.x - 3.2, y: pt.y - 3.2, width: 6.4, height: 6.4)
                                        ctx.fill(Path(ellipseIn: rect), with: .color(BevelColors.sheetHeaderBg))
                                        ctx.stroke(Path(ellipseIn: rect), with: .color(accentColor), lineWidth: 1.6)
                                    }
                                }
                            }

                            if selectedIdx == nil && !averageText.isEmpty {
                                Text(averageText)
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(accentColor))
                                    .position(x: w * 0.48, y: min(max(yFor(avgVal), 16), h - 16))
                            } else if let sel = selectedIdx, sel < optionalPoints.count, let v = optionalPoints[sel] {
                                let dateStr = (sel < dates.count) ? "\(dates[sel]) · " : ""
                                let pillX = min(max(xFor(sel), 68), w - 68)
                                let ptY = yFor(v)
                                let pillY = ptY > 40 ? ptY - 24 : ptY + 24
                                HStack(spacing: 0) {
                                    Text(dateStr)
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.bold)
                                        .foregroundColor(.white)
                                    Text(valueFormatter(animatedDisplayVal))
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.bold)
                                        .foregroundColor(.white)
                                        .monospacedDigit()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(BevelColors.floatingDarkButton))
                                .position(x: pillX, y: pillY)
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 12)
                                .onChanged { val in
                                    guard abs(val.translation.width) >= abs(val.translation.height) * 0.65 else { return }
                                    let touchX = min(max(val.location.x, 0), w)
                                    // Snap cleanly to the nearest REAL data point
                                    if let nearest = validPairs.min(by: { abs(xFor($0.idx) - touchX) < abs(xFor($1.idx) - touchX) }) {
                                        if selectedIdx != nearest.idx {
                                            UISelectionFeedbackGenerator().selectionChanged()
                                            selectedIdx = nearest.idx
                                            withAnimation(.easeOut(duration: 0.18)) {
                                                animatedDisplayVal = nearest.val
                                            }
                                            let d = nearest.idx < dates.count ? dates[nearest.idx] : nil
                                            onPointSelected(nearest.idx, nearest.val, d)
                                        }
                                    }
                                }
                        )
                        .onTapGesture {
                            if selectedIdx != nil {
                                selectedIdx = nil
                                onPointSelected(nil, nil, nil)
                            }
                        }
                    }
                    .frame(height: 178)

                    let formatYAxis: (Double) -> String = { val in
                        if abs(chartMax) >= 300 {
                            return "\(Int(val.rounded()))"
                        }
                        return String(format: "%.1f", locale: Locale(identifier: "es_ES"), val)
                    }
                    VStack(alignment: .trailing) {
                        Text(formatYAxis(chartMax - chartSpan * 0.1))
                        Spacer()
                        Text(formatYAxis(chartMax - chartSpan * 0.37))
                        Spacer()
                        Text(formatYAxis(chartMax - chartSpan * 0.64))
                        Spacer()
                        Text(formatYAxis(chartMax - chartSpan * 0.9))
                    }
                    .font(ImprovingFont.caption(10.5))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textMuted)
                    .frame(height: 168)
                }

                if !dates.isEmpty {
                    HStack {
                        Text(dates.first ?? "")
                        Spacer()
                        if dates.count > 3 {
                            Text(dates[dates.count / 3])
                            Spacer()
                            Text(dates[(dates.count * 2) / 3])
                            Spacer()
                        }
                        Text(dates.last ?? "")
                    }
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(BevelColors.textMuted)
                    .padding(.trailing, 34)
                }
            }
            .onAppear {
                selectedIdx = nil
                animatedDisplayVal = realVals.last ?? 0
            }
            .onChange(of: dates) { _, _ in
                selectedIdx = nil
                animatedDisplayVal = realVals.last ?? 0
                onPointSelected(nil, nil, nil)
            }
            .onChange(of: optionalPoints) { _, newPts in
                // Also reset scrubber & animated value when switching metrics (e.g. HRV -> RHR) on identical dates!
                selectedIdx = nil
                animatedDisplayVal = newPts.compactMap { $0 }.last ?? 0
                onPointSelected(nil, nil, nil)
            }
        }
    }
}

// MARK: - Trend Sparkline with Sparse Optional Support

struct TrendSparklineWithBand: View {
    let optionalPoints: [Double?]
    var bandLow: Double = 40
    var bandHigh: Double = 80
    var rollingBandLow: [Double]? = nil
    var rollingBandHigh: [Double]? = nil
    let lineColor: Color
    var fillUnder: Bool = true
    var showBand: Bool = false
    var showGlowDot: Bool = false

    init(
        optionalPoints: [Double?],
        bandLow: Double = 40,
        bandHigh: Double = 80,
        rollingBandLow: [Double]? = nil,
        rollingBandHigh: [Double]? = nil,
        lineColor: Color,
        fillUnder: Bool = true,
        showBand: Bool = false,
        showGlowDot: Bool = false
    ) {
        self.optionalPoints = optionalPoints
        self.bandLow = bandLow
        self.bandHigh = bandHigh
        self.rollingBandLow = rollingBandLow
        self.rollingBandHigh = rollingBandHigh
        self.lineColor = lineColor
        self.fillUnder = fillUnder
        self.showBand = showBand
        self.showGlowDot = showGlowDot
    }

    init(
        points: [Double],
        bandLow: Double = 40,
        bandHigh: Double = 80,
        rollingBandLow: [Double]? = nil,
        rollingBandHigh: [Double]? = nil,
        lineColor: Color,
        fillUnder: Bool = true,
        showBand: Bool = false,
        showGlowDot: Bool = false
    ) {
        self.optionalPoints = points.map { Optional($0) }
        self.bandLow = bandLow
        self.bandHigh = bandHigh
        self.rollingBandLow = rollingBandLow
        self.rollingBandHigh = rollingBandHigh
        self.lineColor = lineColor
        self.fillUnder = fillUnder
        self.showBand = showBand
        self.showGlowDot = showGlowDot
    }

    var body: some View {
        let validPairs: [(idx: Int, val: Double)] = optionalPoints.enumerated().compactMap { idx, opt in
            guard let v = opt, v.isFinite else { return nil }
            return (idx, v)
        }
        let realVals = validPairs.map(\.val)

        if realVals.count >= 2 {
            let resolvedBand: (lows: [Double], highs: [Double]) = {
                guard showBand else { return ([], []) }
                if let lo = rollingBandLow, let hi = rollingBandHigh,
                   lo.count == optionalPoints.count, hi.count == optionalPoints.count, lo.count >= 2,
                   lo.allSatisfy(\.isFinite), hi.allSatisfy(\.isFinite) {
                    return (lo, hi)
                }
                return RollingTrendBandEngine.compute(
                    priorValues: [],
                    windowValues: optionalPoints,
                    anchorLow: bandLow,
                    anchorHigh: bandHigh
                )
            }()
            let rawMin = realVals.min() ?? 0
            let rawMax = realVals.max() ?? 1
            let minV = showBand ? min(rawMin, resolvedBand.lows.min() ?? bandLow) : rawMin
            let maxV = showBand ? max(rawMax, resolvedBand.highs.max() ?? bandHigh) : rawMax
            let span = max(maxV - minV, 1)
            let count = max(optionalPoints.count, 2)

            Canvas { ctx, size in
                let rightPad: CGFloat = showGlowDot ? 8 : 2
                let drawW = max(size.width - rightPad, 10)
                let xFor: (Int) -> CGFloat = { idx in CGFloat(idx) / CGFloat(count - 1) * drawW }
                let yFor: (Double) -> CGFloat = { v in
                    size.height - 6 - CGFloat((v - minV) / span) * (size.height - 12)
                }

                if showBand {
                    RollingTrendBandEngine.drawCurvedTrendRibbon(
                        in: &ctx,
                        lows: resolvedBand.lows,
                        highs: resolvedBand.highs,
                        xFor: xFor,
                        yFor: yFor,
                        color: lineColor,
                        fillTopOpacity: 0.24,
                        fillBottomOpacity: 0.14,
                        topStrokeOpacity: 0.50,
                        bottomStrokeOpacity: 0.38,
                        strokeWidth: 0.95
                    )
                }

                let maxGap = count > 90 ? 12 : (count > 25 ? 5 : 3)
                var line = Path()
                var fill = Path()
                var prevPair: (idx: Int, val: Double)? = nil
                for pair in validPairs {
                    let pt = CGPoint(x: xFor(pair.idx), y: yFor(pair.val))
                    if let prev = prevPair, (pair.idx - prev.idx) <= maxGap {
                        line.addLine(to: pt)
                        fill.addLine(to: pt)
                    } else {
                        if let prev = prevPair {
                            fill.addLine(to: CGPoint(x: xFor(prev.idx), y: size.height))
                            fill.closeSubpath()
                        }
                        line.move(to: pt)
                        fill.move(to: CGPoint(x: pt.x, y: size.height))
                        fill.addLine(to: pt)
                    }
                    prevPair = pair
                }
                if let last = prevPair {
                    fill.addLine(to: CGPoint(x: xFor(last.idx), y: size.height))
                    fill.closeSubpath()
                }

                if fillUnder && !showBand {
                    ctx.fill(fill, with: .linearGradient(Gradient(colors: [lineColor.opacity(0.22), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                }
                ctx.stroke(line, with: .color(lineColor), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))

                if showGlowDot, let last = validPairs.last {
                    let pt = CGPoint(x: xFor(last.idx), y: yFor(last.val))
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 8, y: pt.y - 8, width: 16, height: 16)), with: .color(lineColor.opacity(0.28)))
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)), with: .color(BevelColors.card))
                    ctx.stroke(Path(ellipseIn: CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)), with: .color(lineColor), lineWidth: 2.0)
                }
            }
        } else {
            Color.clear
        }
    }
}

// MARK: - Stepped Cumulative Comparison Chart

struct SteppedCumulativeComparisonChart: View {
    let currentPoints: [Double]
    let previousPoints: [Double]
    let accentColor: Color
    var rightLabels: [String] = []
    var bottomDates: [String] = []
    var height: CGFloat = 158

    var body: some View {
        let safeCur = currentPoints.count >= 2 ? currentPoints : [0, 0]
        let safePrev = previousPoints.count >= 2 ? previousPoints : safeCur
        let maxV = max(max(safeCur.max() ?? 1, safePrev.max() ?? 1), 1)

        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Canvas { ctx, sz in
                    let drawW = sz.width - 10
                    let yFor: (Double) -> CGFloat = { v in sz.height - 6 - CGFloat(v / maxV) * (sz.height - 16) }

                    for f in [0.15, 0.45, 0.75, 0.96] {
                        var gp = Path()
                        gp.move(to: CGPoint(x: 0, y: sz.height * f))
                        gp.addLine(to: CGPoint(x: drawW, y: sz.height * f))
                        ctx.stroke(gp, with: .color(BevelColors.chartGridLine), lineWidth: 1)
                    }

                    let prevStep = drawW / CGFloat(max(safePrev.count - 1, 1))
                    var prevPath = Path()
                    for (i, v) in safePrev.enumerated() {
                        let p = CGPoint(x: CGFloat(i) * prevStep, y: yFor(v))
                        if i == 0 { prevPath.move(to: p) } else { prevPath.addLine(to: p) }
                    }
                    ctx.stroke(prevPath, with: .color(BevelColors.chartGhostCurve), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))

                    let curStep = drawW / CGFloat(max(safeCur.count - 1, 1))
                    var curLine = Path()
                    var curFill = Path()
                    for (i, v) in safeCur.enumerated() {
                        let p = CGPoint(x: CGFloat(i) * curStep, y: yFor(v))
                        if i == 0 {
                            curLine.move(to: p)
                            curFill.move(to: CGPoint(x: 0, y: sz.height))
                            curFill.addLine(to: p)
                        } else {
                            curLine.addLine(to: p)
                            curFill.addLine(to: p)
                        }
                    }
                    curFill.addLine(to: CGPoint(x: drawW, y: sz.height))
                    curFill.closeSubpath()

                    ctx.fill(curFill, with: .linearGradient(Gradient(colors: [accentColor.opacity(0.24), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: sz.height)))
                    ctx.stroke(curLine, with: .color(accentColor), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

                    if let last = safeCur.last, last > 0 {
                        let pt = CGPoint(x: drawW, y: yFor(last))
                        ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 10, y: pt.y - 10, width: 20, height: 20)), with: .color(accentColor.opacity(0.28)))
                        ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 4.5, y: pt.y - 4.5, width: 9, height: 9)), with: .color(accentColor))
                    }
                }
                .frame(height: height)

                if !rightLabels.isEmpty {
                    VStack(alignment: .trailing) {
                        ForEach(Array(rightLabels.enumerated()), id: \.offset) { idx, lbl in
                            Text(lbl)
                            if idx < rightLabels.count - 1 { Spacer() }
                        }
                    }
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(BevelColors.textMuted)
                    .frame(height: height - 8)
                }
            }

            if !bottomDates.isEmpty {
                HStack {
                    ForEach(Array(bottomDates.enumerated()), id: \.offset) { idx, d in
                        Text(d)
                        if idx < bottomDates.count - 1 { Spacer() }
                    }
                }
                .font(ImprovingFont.caption(10.5))
                .foregroundColor(BevelColors.textMuted)
            }
        }
    }
}

// MARK: - 5-Segment Horizontal Range Bar

struct FiveSegmentRangeBar: View {
    let labels: [String]
    let activeSegmentIndex: Int
    let activeColor: Color
    let pointerFraction: Double
    let rangeTitle: String
    let subtitle: String
    let footerDate: String

    var body: some View {
        let dark = AiRedesignPalette.isDark
        AiSurfaceCard(cornerRadius: 22, ambientTint: activeColor) {
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geo in
                    let segGap: CGFloat = 6
                    let segW = max(12, (geo.size.width - segGap * 4) / 5.0)
                    ZStack(alignment: .topLeading) {
                        HStack(spacing: segGap) {
                            ForEach(0..<5, id: \.self) { i in
                                let isActive = (i == activeSegmentIndex)
                                let segColor: Color = {
                                    if isActive { return activeColor }
                                    if i == 0 && activeSegmentIndex > 0 {
                                        return DetailSemanticColors.hrCoral.opacity(dark ? 0.28 : 0.34)
                                    }
                                    return activeColor.opacity(dark ? 0.22 : 0.24)
                                }()
                                Capsule()
                                    .fill(segColor)
                                    .overlay(
                                        Capsule()
                                            .fill(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(isActive ? (dark ? 0.42 : 0.55) : 0.08), .clear],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                )
                                            )
                                    )
                                    .frame(width: segW, height: 8.5)
                                    .shadow(color: isActive ? activeColor.opacity(dark ? 0.55 : 0.28) : .clear, radius: isActive ? 6 : 0)
                            }
                        }
                        .padding(.top, 9)

                        Image(systemName: "arrowtriangle.down.fill")
                            .font(.system(size: 8.5))
                            .foregroundColor(activeColor)
                            .shadow(color: activeColor.opacity(dark ? 0.55 : 0.22), radius: 3)
                            .offset(x: max(4, min(geo.size.width - 12, geo.size.width * CGFloat(pointerFraction) - 4)), y: 0)
                    }
                }
                .frame(height: 20)

                HStack {
                    ForEach(Array(labels.enumerated()), id: \.offset) { idx, lbl in
                        Text(lbl)
                            .font(.system(size: 11.5, weight: idx == activeSegmentIndex ? .semibold : .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(idx == activeSegmentIndex ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                        if idx < labels.count - 1 { Spacer() }
                    }
                }

                HStack(spacing: 4) {
                    Text("Tu rango es")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text(rangeTitle)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(activeColor)
                }
                .padding(.top, 2)

                Text("\(subtitle) · \(footerDate)")
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
        }
    }
}

// MARK: - 24-Hour Circular Sleep Schedule Dial

struct SleepSchedule24hDial: View {
    let windDownText: String
    let bedtimeText: String
    let wakeTimeText: String
    let sleepNeedText: String
    let onOpenSleepNeed: () -> Void

    private static func minuteOfDay(from hhmm: String, fallback: Int) -> Int {
        let parts = hhmm.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count >= 2 else { return fallback }
        return ((parts[0] * 60 + parts[1]) % 1440 + 1440) % 1440
    }

    var body: some View {
        let bedMod = Self.minuteOfDay(from: bedtimeText, fallback: 0)
        let wakeMod = Self.minuteOfDay(from: wakeTimeText, fallback: 450)
        let startDeg = Double(bedMod) / 1440.0 * 360.0 - 90.0
        let rawEndDeg = Double(wakeMod) / 1440.0 * 360.0 - 90.0
        let endDeg = rawEndDeg <= startDeg ? rawEndDeg + 360.0 : rawEndDeg
        let startRad = startDeg * .pi / 180.0
        let endRad = endDeg * .pi / 180.0
        let badgeRadius: CGFloat = 96.0

        BevelCard(cornerRadius: 22, backgroundColor: BevelColors.isDarkMode ? Color(hex: 0x202741) : BevelColors.card) {
            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Relajación")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(BevelColors.textSecondary)
                        Text(windDownText)
                            .font(ImprovingFont.metricHero(22))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                    }
                    .frame(maxWidth: .infinity)

                    Rectangle().fill(BevelColors.divider).frame(width: 1, height: 38)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Hora de dormir\nobjetivo")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                        Text(bedtimeText)
                            .font(ImprovingFont.metricHero(22))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.top, 4)

                ZStack {
                    Canvas { ctx, sz in
                        let center = CGPoint(x: sz.width / 2, y: sz.height / 2)
                        let outerR = min(sz.width, sz.height) / 2 - 14
                        let ringW: CGFloat = 24

                        ctx.stroke(
                            Path(ellipseIn: CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)),
                            with: .color(Color(hex: 0x3A436B, alpha: 0.65)),
                            lineWidth: ringW
                        )

                        var sleepArc = Path()
                        sleepArc.addArc(center: center, radius: outerR, startAngle: .degrees(startDeg), endAngle: .degrees(endDeg), clockwise: false)
                        ctx.stroke(sleepArc, with: .color(Color(hex: 0x8294EA)), style: StrokeStyle(lineWidth: ringW, lineCap: .round))

                        let tickOuter = outerR - ringW / 2 - 6
                        for i in 0..<48 {
                            let deg = Double(i) * 7.5 - 90
                            let rad = deg * .pi / 180.0
                            let isMajor = i % 4 == 0
                            let rIn = tickOuter - (isMajor ? 7 : 3.5)
                            var t = Path()
                            t.move(to: CGPoint(x: center.x + rIn * cos(rad), y: center.y + rIn * sin(rad)))
                            t.addLine(to: CGPoint(x: center.x + tickOuter * cos(rad), y: center.y + tickOuter * sin(rad)))
                            ctx.stroke(t, with: .color(isMajor ? BevelColors.chartAxisStroke : BevelColors.chartTickInactive), lineWidth: 1.2)
                        }
                    }

                    Image(systemName: "bed.double.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color(hex: 0x8294EA)))
                        .offset(x: badgeRadius * cos(startRad), y: badgeRadius * sin(startRad))

                    Image(systemName: "alarm.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color(hex: 0x9AA9F4)))
                        .offset(x: badgeRadius * cos(endRad), y: badgeRadius * sin(endRad))

                    VStack {
                        VStack(spacing: 3) {
                            Text("00:00").font(ImprovingFont.caption(12)).fontWeight(.bold).foregroundColor(BevelColors.textPrimary)
                            Image(systemName: "moon.fill").font(.system(size: 11)).foregroundColor(BevelColors.periwinkleStart)
                        }
                        Spacer()
                        VStack(spacing: 3) {
                            Image(systemName: "sun.max.fill").font(.system(size: 12)).foregroundColor(BevelColors.amberStart)
                            Text("12:00").font(ImprovingFont.caption(12)).fontWeight(.bold).foregroundColor(BevelColors.textPrimary)
                        }
                    }
                    .frame(height: 126)

                    HStack {
                        Text("18:00").font(ImprovingFont.caption(12)).fontWeight(.bold).foregroundColor(BevelColors.textPrimary)
                        Spacer()
                        Text("06:00").font(ImprovingFont.caption(12)).fontWeight(.bold).foregroundColor(BevelColors.textPrimary)
                    }
                    .frame(width: 136)
                }
                .frame(width: 222, height: 222)

                Button(action: onOpenSleepNeed) {
                    HStack(spacing: 6) {
                        Text("Despertar a las")
                            .font(ImprovingFont.body(14))
                            .foregroundColor(BevelColors.textSecondary)
                        Text(wakeTimeText)
                            .font(ImprovingFont.cardTitle(15))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider().background(BevelColors.divider)

                Button(action: onOpenSleepNeed) {
                    HStack {
                        Text("Necesidad de sueño esta noche")
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(BevelColors.textPrimary)
                        Spacer()
                        Text(sleepNeedText)
                            .font(ImprovingFont.cardTitle(14))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(BevelColors.textMuted)
                    }
                }

                Text("Horario habitual (media real de los últimos 30 días)")
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(BevelColors.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
        }
    }
}

// MARK: - Biological Age Sweeping Curved Arc Dial

struct BioAgeCurvedDial: View {
    let bioAgeYears: Double
    let chronoAgeYears: Double
    let diffYears: Double
    let sampledDays: Int
    var hasData: Bool = true

    var body: some View {
        let lowerBound = chronoAgeYears - 6.0
        let upperBound = chronoAgeYears + 6.0
        let span = max(upperBound - lowerBound, 1.0)
        let isYounger = bioAgeYears <= chronoAgeYears
        let accent = !hasData ? BevelColors.textMuted : (isYounger ? BevelColors.bioTeal : BevelColors.amberStart)

        VStack(spacing: 4) {
            ZStack {
                Canvas { ctx, size in
                    let center = CGPoint(x: size.width / 2, y: size.height * 0.24)
                    let radius = min(size.width * 0.48, size.height * 0.72)
                    let startAngle = 22.0
                    let sweep = 136.0
                    let tickCount = 60

                    for i in 0...tickCount {
                        let t = Double(i) / Double(tickCount)
                        let deg = startAngle + t * sweep
                        let rad = deg * .pi / 180.0
                        let rIn = radius * 0.90
                        let rOut = radius * 0.96
                        var line = Path()
                        line.move(to: CGPoint(x: center.x + cos(rad) * rIn, y: center.y + sin(rad) * rIn))
                        line.addLine(to: CGPoint(x: center.x + cos(rad) * rOut, y: center.y + sin(rad) * rOut))
                        ctx.stroke(line, with: .color(BevelColors.chartAxisStroke), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    }

                    guard hasData else { return }
                    let chronoFrac = min(max((chronoAgeYears - lowerBound) / span, 0.12), 0.88)
                    let bioFrac = min(max((bioAgeYears - lowerBound) / span, 0.12), 0.88)
                    let chronoDeg = (startAngle + sweep) - chronoFrac * sweep
                    let bioDeg = (startAngle + sweep) - bioFrac * sweep

                    var bridge = Path()
                    bridge.addArc(center: center, radius: radius * 0.93, startAngle: .degrees(min(chronoDeg, bioDeg)), endAngle: .degrees(max(chronoDeg, bioDeg)), clockwise: false)
                    ctx.stroke(bridge, with: .color(accent.opacity(0.52)), style: StrokeStyle(lineWidth: 12, lineCap: .round))

                    let cRad = chronoDeg * .pi / 180.0
                    let cPt = CGPoint(x: center.x + cos(cRad) * radius * 0.93, y: center.y + sin(cRad) * radius * 0.93)
                    ctx.fill(Path(ellipseIn: CGRect(x: cPt.x - 3.5, y: cPt.y - 3.5, width: 7, height: 7)), with: .color(BevelColors.textPrimary.opacity(0.85)))

                    let bRad = bioDeg * .pi / 180.0
                    let bPt = CGPoint(x: center.x + cos(bRad) * radius * 0.93, y: center.y + sin(bRad) * radius * 0.93)
                    let bRect = CGRect(x: bPt.x - 7, y: bPt.y - 7, width: 14, height: 14)
                    ctx.fill(Path(ellipseIn: bRect), with: .color(accent))
                    ctx.stroke(Path(ellipseIn: bRect), with: .color(BevelColors.card), lineWidth: 3)
                }
                .frame(height: 215)

                VStack(spacing: 4) {
                    Text(hasData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), bioAgeYears) : "--")
                        .font(ImprovingFont.displayLarge(48))
                        .monospacedDigit()
                        .foregroundColor(hasData ? BevelColors.textPrimary : BevelColors.textMuted)
                    if hasData {
                        Text(String(format: "%.1f años %@", locale: Locale(identifier: "es_ES"), abs(diffYears), diffYears <= 0 ? "menos" : "más"))
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(accent)
                    } else {
                        Text("Faltan datos biométricos")
                            .font(ImprovingFont.caption(13))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }
                .offset(y: -26)
            }

            Text(String(format: "%.1f", locale: Locale(identifier: "es_ES"), chronoAgeYears))
                .font(ImprovingFont.caption(12.5))
                .fontWeight(.semibold)
                .foregroundColor(BevelColors.textPrimary)
                .offset(y: -8)

            Text("\(sampledDays) días con lecturas analizados")
                .font(ImprovingFont.caption(12.5))
                .foregroundColor(BevelColors.textSecondary)
        }
    }
}

// MARK: - Segmented Biomarker Dot Slider

enum BioRangeZoneMode: Equatable {
    /// Left = Malo (Red), Middle = Normal (Green), Right = Óptimo (Blue)
    case higherIsBetter
    /// Left = Óptimo (Blue), Middle = Normal (Green), Right = Malo (Red) (e.g. Resting Heart Rate)
    case lowerIsBetter
    /// Extremes = Malo (Red), Mid-transitions = Normal (Green), Sweet spot [fillStartFrac...fillEndFrac] = Óptimo (Blue) (e.g. Sleep, Body Fat, BMI)
    case sweetSpotMiddle
}

struct BioDotRangeSlider: View {
    let title: String
    let valueLabel: String
    let minLabel: String
    let maxLabel: String
    let deltaText: String
    let deltaUnit: String
    let positionFrac: Double
    let fillStartFrac: Double
    let fillEndFrac: Double
    let accentColor: Color
    var showMinMax: Bool = true
    var statusBadgeText: String? = nil
    var deltaColor: Color? = nil
    var zoneMode: BioRangeZoneMode = .higherIsBetter
    var onTap: (() -> Void)? = nil

    private var zoneSegments: [(start: Double, end: Double, color: Color)] {
        let badRed = Color(hex: 0xEF4444)
        let normalGreen = BevelColors.greenPrimary
        let optimalBlue = BevelColors.skyBlue
        let lo = min(max(fillStartFrac, 0.08), 0.85)
        let hi = min(max(fillEndFrac, lo + 0.06), 0.96)

        switch zoneMode {
        case .higherIsBetter:
            let normalStart = min(max(lo * 0.55, 0.14), max(lo - 0.08, 0.14))
            return [
                (0.0, normalStart, badRed),
                (normalStart, lo, normalGreen),
                (lo, 1.0, optimalBlue)
            ]
        case .lowerIsBetter:
            let optimalEnd = min(max(lo, 0.28), 0.48)
            let normalEnd = min(max(hi, optimalEnd + 0.24), 0.82)
            return [
                (0.0, optimalEnd, optimalBlue),
                (optimalEnd, normalEnd, normalGreen),
                (normalEnd, 1.0, badRed)
            ]
        case .sweetSpotMiddle:
            let lowBadEnd = max(lo * 0.45, 0.08)
            let highNormalEnd = min(hi + (1.0 - hi) * 0.50, 0.92)
            return [
                (0.0, lowBadEnd, badRed),
                (lowBadEnd, lo, normalGreen),
                (lo, hi, optimalBlue),
                (hi, highNormalEnd, normalGreen),
                (highNormalEnd, 1.0, badRed)
            ]
        }
    }

    var body: some View {
        let clampedFrac = min(max(positionFrac, 0.03), 0.97)
        let content = VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(title)
                    .font(ImprovingFont.cardTitle(14.5))
                    .foregroundColor(BevelColors.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                if onTap != nil {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(accentColor)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(accentColor.opacity(0.13)))
                }
            }

            if let badge = statusBadgeText {
                HStack(spacing: 5) {
                    Text(badge)
                        .font(ImprovingFont.caption(13))
                        .fontWeight(.semibold)
                        .foregroundColor(accentColor)
                    Text("·")
                        .foregroundColor(BevelColors.textMuted)
                    Text(valueLabel)
                        .font(ImprovingFont.caption(13))
                        .fontWeight(.bold)
                        .foregroundColor(BevelColors.textPrimary)
                }
            }

            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    // Prominent floating numeric value callout aligned dynamically with the chart cursor below!
                    GeometryReader { geo in
                        let w = max(geo.size.width, 1)
                        let estHalfW = min(max(CGFloat(valueLabel.count) * 4.4 + 16, 30), w * 0.42)
                        let rawX = w * CGFloat(clampedFrac)
                        let pillX = min(max(rawX, estHalfW), max(estHalfW, w - estHalfW))
                        let pointerX = min(max(rawX, 10), max(10, w - 10))

                        ZStack(alignment: .topLeading) {
                            Text(valueLabel)
                                .font(ImprovingFont.cardTitle(13.5))
                                .fontWeight(.bold)
                                .monospacedDigit()
                                .foregroundColor(BevelColors.isDarkMode ? .white : BevelColors.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(accentColor.opacity(BevelColors.isDarkMode ? 0.28 : 0.16))
                                )
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(accentColor.opacity(0.75), lineWidth: 1.1)
                                )
                                .shadow(color: accentColor.opacity(0.24), radius: 6, y: 2)
                                .position(x: pillX, y: 12)

                            Path { p in
                                p.move(to: CGPoint(x: pointerX - 4.5, y: 24))
                                p.addLine(to: CGPoint(x: pointerX + 4.5, y: 24))
                                p.addLine(to: CGPoint(x: pointerX, y: 29))
                                p.closeSubpath()
                            }
                            .fill(accentColor)
                        }
                    }
                    .frame(height: 30)

                    Canvas { ctx, sz in
                        let w = max(sz.width, 1)
                        let count = 34
                        let gap: CGFloat = 2.6
                        let barW = max((w - gap * CGFloat(count - 1)) / CGFloat(count), 2)
                        let cursorIdx = min(max(Int((clampedFrac * Double(count - 1)).rounded()), 0), count - 1)
                        let startIdx = Int((fillStartFrac * Double(count - 1)).rounded())
                        let endIdx = Int((fillEndFrac * Double(count - 1)).rounded())

                        var trackPath = Path()
                        var bandPath = Path()
                        var cursorPath = Path()
                        let midY: CGFloat = 10.0

                        for i in 0..<count {
                            let isCursor = (i == cursorIdx)
                            let bw = isCursor ? (barW + 1.5) : barW
                            let bh: CGFloat = isCursor ? 18.0 : 9.0
                            let x = CGFloat(i) * (barW + gap) - (isCursor ? 0.75 : 0)
                            let rect = CGRect(x: x, y: midY - bh * 0.5, width: bw, height: bh)
                            let r = bw * 0.5
                            if isCursor {
                                cursorPath.addRoundedRect(in: rect, cornerSize: CGSize(width: r, height: r))
                            } else if i >= startIdx && i <= endIdx {
                                bandPath.addRoundedRect(in: rect, cornerSize: CGSize(width: r, height: r))
                            } else {
                                trackPath.addRoundedRect(in: rect, cornerSize: CGSize(width: r, height: r))
                            }
                        }

                        if !trackPath.isEmpty {
                            ctx.fill(trackPath, with: .color(BevelColors.chartTrackSubtle))
                        }
                        if !bandPath.isEmpty {
                            ctx.fill(bandPath, with: .color(accentColor.opacity(0.62)))
                        }
                        if !cursorPath.isEmpty {
                            ctx.drawLayer { layer in
                                layer.addFilter(.shadow(color: accentColor.opacity(0.75), radius: 4))
                                layer.fill(cursorPath, with: .color(accentColor))
                            }
                        }

                        if showMinMax {
                            let segs = zoneSegments
                            let stripY: CGFloat = 26.0
                            let stripH: CGFloat = 3.5
                            for (idx, seg) in segs.enumerated() {
                                let x1 = CGFloat(seg.start) * w
                                let segW = max(CGFloat(seg.end - seg.start) * w - (idx < segs.count - 1 ? 1.8 : 0), 2)
                                let segRect = CGRect(x: x1, y: stripY, width: segW, height: stripH)
                                ctx.fill(
                                    Path(roundedRect: segRect, cornerRadius: stripH * 0.5),
                                    with: .color(seg.color.opacity(0.88))
                                )
                            }
                        }
                    }
                    .frame(height: showMinMax ? 30 : 20)

                    if showMinMax {
                        HStack(spacing: 4) {
                            Text(minLabel)
                                .font(ImprovingFont.caption(10.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textMuted)

                            Spacer(minLength: 4)

                            HStack(spacing: 6) {
                                if zoneMode == .lowerIsBetter {
                                    Text("Óptimo")
                                        .foregroundColor(BevelColors.skyBlue)
                                    Text("·").foregroundColor(BevelColors.textMuted.opacity(0.6))
                                    Text("Normal")
                                        .foregroundColor(BevelColors.greenPrimary)
                                    Text("·").foregroundColor(BevelColors.textMuted.opacity(0.6))
                                    Text("Malo")
                                        .foregroundColor(Color(hex: 0xEF4444))
                                } else {
                                    Text("Malo")
                                        .foregroundColor(Color(hex: 0xEF4444))
                                    Text("·").foregroundColor(BevelColors.textMuted.opacity(0.6))
                                    Text("Normal")
                                        .foregroundColor(BevelColors.greenPrimary)
                                    Text("·").foregroundColor(BevelColors.textMuted.opacity(0.6))
                                    Text("Óptimo")
                                        .foregroundColor(BevelColors.skyBlue)
                                }
                            }
                            .font(.system(size: 9.8, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)

                            Spacer(minLength: 4)

                            Text(maxLabel)
                                .font(ImprovingFont.caption(10.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textMuted)
                        }
                    }
                }

                if !deltaText.isEmpty {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(deltaText)
                            .font(ImprovingFont.cardTitle(16))
                            .monospacedDigit()
                            .foregroundColor(deltaColor ?? accentColor)
                        if !deltaUnit.isEmpty {
                            Text(deltaUnit)
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                    }
                    .frame(minWidth: 48, alignment: .trailing)
                    .padding(.bottom, showMinMax ? 14 : 2)
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())

        if let action = onTap {
            Button {
                AppHaptics.selection()
                action()
            } label: {
                content
            }
            .buttonStyle(.plain)
        } else {
            content
        }
    }
}
