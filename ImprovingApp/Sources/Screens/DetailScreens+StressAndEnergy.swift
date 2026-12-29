import SwiftUI
import AppleWatchReader

// MARK: - 4. Estrés Detail Screen (v1.19.1 Light & OLED Dark Redesign — 5-Min High-Res + 4-Zone Radial Dial)

struct EstresScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onBack: () -> Void
    var onOpenTrend: ((EffortTrendItem) -> Void)? = nil
    var onOpenWorkout: ((EffortEventItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var showInfoSheet: Bool = false

    private func formatHM(_ mins: Int) -> String {
        String(format: "%d:%02d:00", mins / 60, mins % 60)
    }

    private func stressSemanticColor(score: Int, hasData: Bool) -> Color {
        guard hasData else { return AiRedesignPalette.textMuted }
        if score <= 25 { return DetailSemanticColors.sleepBlue }
        if score <= 50 { return DetailSemanticColors.recoveryGreen }
        if score <= 75 { return DetailSemanticColors.strainWarm }
        return DetailSemanticColors.hrCoral
    }

    var body: some View {
        let _ = colorScheme
        let samples = store.stressSamplesToday
        let workoutOverlays = store.workoutTimelineOverlaysToday
        let avail = store.dataAvailability
        let has5mSamples = !(store.currentDaySummary?.stressSamples5m.isEmpty ?? true)
        let stepMin = samples.isEmpty ? 0 : (has5mSamples ? 5 : 60)
        // 4 Bevel-calibrated physiological stress bands (0–25 Descanso, 26–50 Bajo, 51–75 Moderado, 76–100 Alto)
        let highBins = samples.filter { $0.value > 75 }.count
        let modBins = samples.filter { $0.value > 50 && $0.value <= 75 }.count
        let lowBins = samples.filter { $0.value > 25 && $0.value <= 50 }.count
        let restBins = samples.filter { $0.value <= 25 }.count
        let totalBins = max(samples.count, 1)
        let highMin = highBins * stepMin
        let modMin = modBins * stepMin
        let lowMin = lowBins * stepMin
        let restMin = restBins * stepMin
        let totalMin = samples.count * stepMin
        let highPct = samples.isEmpty ? 0 : Int((Double(highBins) / Double(totalBins) * 100.0).rounded())
        let modPct = samples.isEmpty ? 0 : Int((Double(modBins) / Double(totalBins) * 100.0).rounded())
        let lowPct = samples.isEmpty ? 0 : Int((Double(lowBins) / Double(totalBins) * 100.0).rounded())
        let restPct = samples.isEmpty ? 0 : max(0, 100 - highPct - modPct - lowPct)

        let fallbackHrVal: Int? = {
            if let rhr = store.currentDaySummary?.restingHrBpm, store.dayOffset > 0 {
                return Int(rhr.rounded())
            }
            return store.currentDaySummary?.liveHrBpm
        }()

        let headerRangeSummary: String? = {
            guard avail.hasStressData else { return nil }
            let parts: [String] = [
                store.stressMin.map { "Mín \(store.formatStressScore($0))" },
                "Med \(store.formatStressScore(store.stressAvg ?? store.stressScore))",
                store.stressMax.map { "Máx \(store.formatStressScore($0))" }
            ].compactMap { $0 }
            return parts.joined(separator: " · ")
        }()

        let cleanSensorSource: String? = {
            guard let src = store.currentDaySummary?.stressSourceLabel, !src.isEmpty else { return nil }
            return src.replacingOccurrences(of: " BLE", with: "")
        }()

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 1. Floating Pillar Top Bar
                DetailPillarTopBar(
                    dateLabel: store.fullDateLabel,
                    canGoNextDay: store.dayOffset > 0,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    rightPrimaryIcon: "square.and.arrow.up",
                    onRightPrimary: { showShareSheet = true },
                    rightSecondaryIcon: "info.circle",
                    onRightSecondary: { showInfoSheet = true }
                )
                .padding(.top, 6)

                // 2. Title + Mín / Med / Máx Summary Row
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Estrés")
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let summary = headerRangeSummary {
                        Text(summary)
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.medium)
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    } else {
                        Text("Sin mediciones")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                }
                .padding(.top, 2)

                // 3. Asymmetric Hero: Left 4-Zone Radial Dial + Right Stacked VFC / FC Cards
                stressHeroSplit(
                    hasStressData: avail.hasStressData,
                    hasHrvData: avail.hasHrvData,
                    hrvMs: store.hrvMs,
                    fallbackHrVal: fallbackHrVal
                )

                // 4. Inline AI Coaching Card
                DetailInlineAiCoachingCard(
                    section: .estres,
                    store: store,
                    accentTint: AiRedesignPalette.primaryAccent,
                    accentSoftBg: AiRedesignPalette.bluePillBg,
                    iconName: "brain.head.profile"
                )

                // 5. Unified "Evolución del día" Card (24h Chart + Nested 2x2 Zones + Coverage Footer)
                stressEvolutionCard(
                    samples: samples,
                    has5mSamples: has5mSamples,
                    workoutOverlays: workoutOverlays,
                    sensorSource: cleanSensorSource,
                    restPct: restPct, restMin: restMin,
                    lowPct: lowPct, lowMin: lowMin,
                    modPct: modPct, modMin: modMin,
                    highPct: highPct, highMin: highMin,
                    totalMin: totalMin
                )

                // 6. Optional Workout Stress Breakdown
                if !workoutOverlays.isEmpty {
                    Text("Estrés en entrenamientos")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.top, 4)

                    ForEach(workoutOverlays) { ov in
                        workoutStressRow(ov)
                    }
                }

                // 7. Tendencias 2-Column Grid (Estrés global + Estrés sueño)
                if !store.stressTrends.isEmpty {
                    Text("Tendencias")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.top, 4)

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12)
                        ],
                        spacing: 12
                    ) {
                        ForEach(store.stressTrends) { item in
                            stressTrendCard(item)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .stress, onClose: { showShareSheet = false })
        }
        .sheet(isPresented: $showInfoSheet) {
            MetricMethodologyInfoSheet(kind: .stress, onClose: { showInfoSheet = false })
        }
    }

    @ViewBuilder
    private func stressHeroSplit(
        hasStressData: Bool,
        hasHrvData: Bool,
        hrvMs: Double,
        fallbackHrVal: Int?
    ) -> some View {
        let score = store.displayStressScore
        let statusTint = stressSemanticColor(score: score, hasData: hasStressData)

        HStack(alignment: .center, spacing: 14) {
            EstresSegmentedDial(
                score: score,
                statusLabel: store.stressStatusLabel,
                statusColor: statusTint,
                hasData: hasStressData,
                useWhoopScale: store.usesWhoopStressScale
            )
            .frame(width: 152, height: 156)

            VStack(spacing: 10) {
                AiSurfaceCard(cornerRadius: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Text("VFC media")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.medium)
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(hasHrvData ? String(format: "%.1f", locale: AppFormatters.esLocale, hrvMs) : "--")
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Text("ms")
                                .font(ImprovingFont.caption(13))
                                .fontWeight(.medium)
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 13)
                }

                EstresLiveHrStatCard(
                    whoopTelemetry: store.liveBleTelemetry,
                    helioTelemetry: store.helioTelemetry,
                    whoopConnected: store.whoopConnected,
                    helioConnected: store.helioConnected,
                    isToday: store.dayOffset == 0,
                    fallbackHrVal: fallbackHrVal
                )
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func stressEvolutionCard(
        samples: [TimedBiometricPoint],
        has5mSamples: Bool,
        workoutOverlays: [TimelineWorkoutOverlay],
        sensorSource: String?,
        restPct: Int, restMin: Int,
        lowPct: Int, lowMin: Int,
        modPct: Int, modMin: Int,
        highPct: Int, highMin: Int,
        totalMin: Int
    ) -> some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Evolución del día")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text(samples.isEmpty
                             ? "Detalle cada 5 min · Sin mediciones"
                             : "\(has5mSamples ? "Detalle cada 5 min" : "Resumen horario") · \(samples.count) mediciones")
                            .font(ImprovingFont.caption(11.5))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer(minLength: 4)
                    if let src = sensorSource {
                        let up = src.uppercased()
                        let isHelio = up.contains("HELIO") || up.contains("AMAZFIT")
                        let isWhoop = up.contains("WHOOP")
                        let badgeFg: Color = isWhoop
                            ? AiRedesignPalette.emeraldPillFg
                            : (isHelio ? AiRedesignPalette.primaryAccent : AiRedesignPalette.textSecondary)
                        let badgeBg: Color = isWhoop
                            ? AiRedesignPalette.emeraldPillBg
                            : (isHelio ? AiRedesignPalette.bluePillBg : AiRedesignPalette.nestedTile)
                        HStack(spacing: 5) {
                            Image(systemName: (isWhoop || isHelio) ? "waveform.path.ecg" : "applewatch")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(src)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                        }
                        .foregroundColor(badgeFg)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(badgeBg))
                    }
                }

                Timeline24hChart(
                    samples: samples,
                    isEnergy: false,
                    sleepWindowMinutes: store.sleepWindowMinutes,
                    workoutWindows: workoutOverlays,
                    fillArea: false
                )

                if !samples.isEmpty {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            stressZoneGridTile(
                                label: "Descanso",
                                pct: restPct,
                                mins: restMin,
                                color: DetailSemanticColors.sleepBlue
                            )
                            stressZoneGridTile(
                                label: "Bajo",
                                pct: lowPct,
                                mins: lowMin,
                                color: DetailSemanticColors.recoveryGreen
                            )
                        }
                        HStack(spacing: 10) {
                            stressZoneGridTile(
                                label: "Moderado",
                                pct: modPct,
                                mins: modMin,
                                color: DetailSemanticColors.strainWarm
                            )
                            stressZoneGridTile(
                                label: "Alto",
                                pct: highPct,
                                mins: highMin,
                                color: DetailSemanticColors.hrCoral
                            )
                        }
                    }
                    .padding(.top, 2)
                }

                // Footer row: Sleep / Workouts legend + Coverage duration
                HStack(spacing: 10) {
                    if store.sleepWindowMinutes != nil {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(DetailSemanticColors.sleepBlue)
                                .frame(width: 7.5, height: 7.5)
                            Text("Sueño")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    if !workoutOverlays.isEmpty {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(DetailSemanticColors.strainWarm)
                                .frame(width: 7.5, height: 7.5)
                            Text("Entreno")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    Spacer(minLength: 4)
                    if !samples.isEmpty {
                        HStack(spacing: 3) {
                            Text("Cobertura:")
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Text(formatHM(totalMin))
                                .fontWeight(.semibold)
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                        .font(ImprovingFont.caption(11.5))
                        .monospacedDigit()
                    }
                }
                .padding(.top, 2)
            }
            .padding(16)
        }
    }

    private func stressZoneGridTile(label: String, pct: Int, mins: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(pct)%")
                    .font(ImprovingFont.caption(12))
                    .fontWeight(.medium)
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textSecondary)
            }

            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                let fillW: CGFloat = {
                    if pct > 0 { return max(8, w * CGFloat(min(pct, 100)) / 100.0) }
                    if mins > 0 { return 5 }
                    return 0
                }()
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AiRedesignPalette.trackFill)
                        .frame(height: 6)
                    if fillW > 0 {
                        Capsule()
                            .fill(color)
                            .frame(width: fillW, height: 6)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 8)

            Text(formatHM(mins))
                .font(ImprovingFont.caption(11.5))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textSecondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(AiRedesignPalette.nestedTile)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7)
        )
    }

    private func stressTrendCard(_ item: EffortTrendItem) -> some View {
        let lineColor = DetailSemanticColors.harmonizedTrendLineColor(hex: item.lineColorHex)
        let statusColor = DetailSemanticColors.trendStatusColor(item.statusTone, lineHex: item.lineColorHex)
        let realCount = item.points.compactMap { $0 }.count

        return Button {
            AppHaptics.selection()
            onOpenTrend?(item)
        } label: {
            AiSurfaceCard(cornerRadius: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 4) {
                        Text(item.title)
                            .font(ImprovingFont.caption(13))
                            .fontWeight(.medium)
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }

                    if realCount >= 2 {
                        TrendSparklineWithBand(
                            optionalPoints: item.points,
                            bandLow: item.bandLow,
                            bandHigh: item.bandHigh,
                            lineColor: lineColor,
                            fillUnder: false,
                            showBand: true,
                            showGlowDot: true
                        )
                        .frame(height: 36)
                    } else {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(AiRedesignPalette.nestedTile)
                            .frame(height: 36)
                            .overlay(
                                Text("Sin histórico")
                                    .font(ImprovingFont.caption(10.5))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            )
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(item.hasData ? item.valueText : "--")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if item.hasData && !item.unitText.isEmpty {
                            Text(item.unitText)
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                        Spacer(minLength: 4)
                        Text(item.statusText)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundColor(statusColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
                .padding(14)
            }
        }
        .buttonStyle(.plain)
    }

    private func workoutStressRow(_ ov: TimelineWorkoutOverlay) -> some View {
        Button {
            AppHaptics.selection()
            onOpenWorkout?(ov.workout)
        } label: {
            AiSurfaceCard(cornerRadius: 20) {
                HStack(spacing: 12) {
                    Image(systemName: ov.sfSymbol)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundColor(DetailSemanticColors.strainWarm)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(DetailSemanticColors.strainWarm.opacity(0.16)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(ov.timeRange)
                            .font(ImprovingFont.caption(11.5))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text(ov.title)
                            .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                        Text("\(ov.durationMin) min · Esfuerzo \(ov.strainPct)%")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .trailing, spacing: 2) {
                        if let avg = ov.avgWorkoutStress {
                            Text("Prom. \(avg)")
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(avg >= 68 ? DetailSemanticColors.hrCoral : DetailSemanticColors.strainWarm)
                        } else {
                            Text("Sin FC")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textMuted)
                        }
                        if let pk = ov.peakWorkoutStress {
                            Text("Pico \(pk)")
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                }
                .padding(14)
            }
        }
        .buttonStyle(.plain)
    }
}


/// 4-zone segmented radial tick gauge tailored for `EstresScreen` Light & OLED Dark redesign.
private struct EstresSegmentedDial: View {
    @Environment(\.colorScheme) private var colorScheme
    let score: Int
    let statusLabel: String
    let statusColor: Color
    let hasData: Bool
    let useWhoopScale: Bool

    private func tickZoneColor(fraction f: Double) -> Color {
        if f < 0.25 { return DetailSemanticColors.sleepBlue }
        if f < 0.50 { return DetailSemanticColors.recoveryGreen }
        if f < 0.75 { return DetailSemanticColors.strainWarm }
        return DetailSemanticColors.hrCoral
    }

    var body: some View {
        let dark = (colorScheme == .dark)
        let clampedScore = min(max(score, 0), 100)
        let progress = hasData ? Double(clampedScore) / 100.0 : 0.0
        let tickCount = 36
        let startDeg = 135.0
        let sweepDeg = 270.0
        let displayText: String = {
            guard hasData else { return "--" }
            if useWhoopScale {
                let w = Double(clampedScore) * 3.0 / 100.0
                return String(format: "%.1f", locale: Locale(identifier: "es_ES"), w)
            }
            return "\(clampedScore)"
        }()

        ZStack {
            // Subtle bioluminescent ambient glow behind the active stress dial
            if hasData {
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: statusColor.opacity(dark ? 0.22 : 0.12), location: 0.0),
                                .init(color: statusColor.opacity(dark ? 0.06 : 0.03), location: 0.58),
                                .init(color: Color.clear, location: 1.0)
                            ],
                            center: .center,
                            startRadius: 8,
                            endRadius: 72
                        )
                    )
                    .frame(width: 146, height: 146)
                    .allowsHitTesting(false)
            }

            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
                let outerR = min(size.width, size.height) * 0.48
                let innerR = outerR - 11.5
                let litLimit = Int((progress * Double(tickCount)).rounded())

                for i in 0..<tickCount {
                    let frac = Double(i) / Double(max(tickCount - 1, 1))
                    let deg = startDeg + frac * sweepDeg
                    let rad = deg * .pi / 180.0
                    let c = CGFloat(cos(rad))
                    let s = CGFloat(sin(rad))
                    let p0 = CGPoint(x: center.x + c * innerR, y: center.y + s * innerR)
                    let p1 = CGPoint(x: center.x + c * outerR, y: center.y + s * outerR)

                    var seg = Path()
                    seg.move(to: p0)
                    seg.addLine(to: p1)

                    let isLit = hasData && i < litLimit
                    let zColor = tickZoneColor(fraction: frac)
                    if isLit && dark {
                        ctx.stroke(
                            seg,
                            with: .color(zColor.opacity(0.32)),
                            style: StrokeStyle(lineWidth: 6.0, lineCap: .round)
                        )
                    }
                    let strokeColor = isLit
                        ? zColor
                        : zColor.opacity(dark ? 0.16 : 0.18)
                    ctx.stroke(
                        seg,
                        with: .color(strokeColor),
                        style: StrokeStyle(lineWidth: 2.8, lineCap: .round)
                    )
                }
            }
            .frame(width: 146, height: 146)

            // Center readout + dynamic status + subtle pointer triangle
            VStack(spacing: 2) {
                Text(displayText)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                HStack(spacing: 3) {
                    Text(hasData ? statusLabel : "Sin datos")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundColor(statusColor)
                        .lineLimit(1)
                    if hasData {
                        Image(systemName: "arrowtriangle.up.fill")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundColor(statusColor)
                            .rotationEffect(.degrees(progress >= 0.5 ? 0 : 135))
                            .offset(y: 1)
                    }
                }
            }
            .offset(y: 2)

            // Bottom arc range markers ("0" and "100" / "3,0")
            HStack {
                Text("0")
                Spacer()
                Text(useWhoopScale ? "3,0" : "100")
            }
            .font(ImprovingFont.caption(10.5))
            .fontWeight(.medium)
            .monospacedDigit()
            .foregroundColor(AiRedesignPalette.textMuted)
            .frame(width: 82)
            .offset(y: 63)
        }
    }
}

// MARK: - 5. Reservas de Energía Detail Screen (v1.19.0 Light & OLED Dark Redesign — 5-Min High-Res + Real Charge/Drain)

struct EnergiaScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onBack: () -> Void
    let onOpenSleepSession: () -> Void
    var onOpenWorkout: ((EffortEventItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var showInfoSheet: Bool = false

    private func batterySemanticColor(pct: Int, hasData: Bool) -> Color {
        guard hasData else { return AiRedesignPalette.textMuted }
        if pct >= 60 { return DetailSemanticColors.recoveryGreen }
        if pct >= 25 { return DetailSemanticColors.strainWarm }
        return DetailSemanticColors.hrCoral
    }

    private func coverageDurationLabel(sampleCount: Int) -> String {
        let totalMinutes = min(sampleCount * 5, 24 * 60)
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        return String(format: "%02d:%02d:00", hours, mins)
    }

    var body: some View {
        let _ = colorScheme
        let avail = store.dataAvailability
        let energySamples = store.energySamplesToday
        let stressSamples = store.stressSamplesToday
        let workoutOverlays = store.workoutTimelineOverlaysToday
        let batteryFillColor = batterySemanticColor(pct: store.energyPercent, hasData: avail.hasEnergyData)

        let peakSample: TimedBiometricPoint? = energySamples.reduce(nil) { best, pt in
            guard let b = best else { return pt }
            return pt.value >= b.value ? pt : b
        }
        let chargedPct: Int? = {
            guard energySamples.count >= 2 else { return nil }
            let gain = zip(energySamples, energySamples.dropFirst()).reduce(0.0) { acc, pair in
                acc + max(pair.1.value - pair.0.value, 0.0)
            }
            return max(Int(gain.rounded()), 0)
        }()
        let drainedPct: Int? = {
            guard energySamples.count >= 2 else { return nil }
            let loss = zip(energySamples, energySamples.dropFirst()).reduce(0.0) { acc, pair in
                acc + max(pair.0.value - pair.1.value, 0.0)
            }
            return max(Int(loss.rounded()), 0)
        }()
        let peakTimeLabel: String? = peakSample.map {
            String(format: "%02d:%02d", ($0.minuteOfDay / 60) % 24, $0.minuteOfDay % 60)
        }
        let startPctLabel: String? = energySamples.first.map { "\(Int($0.value.rounded()))%" }
        let confirmedNaps = store.confirmedNapSessionsToday
        let liveDrainForecast: (ratePerHour: Double, projectedBedtimePct: Int)? = {
            guard store.dayOffset == 0,
                  let pk = peakSample,
                  let latest = energySamples.last,
                  latest.minuteOfDay > pk.minuteOfDay + 90 else { return nil }
            let elapsedH = Double(latest.minuteOfDay - pk.minuteOfDay) / 60.0
            let netDrop = pk.value - latest.value
            guard elapsedH >= 1.5, netDrop >= 1.5 else { return nil }
            let rate = min(max(netDrop / elapsedH, 1.5), 8.5)
            let bedtimeMin = 23 * 60 + 30
            let remH = max(Double(bedtimeMin - latest.minuteOfDay) / 60.0, 0.0)
            let projected = max(min(Int((latest.value - rate * remH).rounded()), 100), 5)
            return (rate, projected)
        }()
        let activeSensorLabel: String? = {
            if let hrSrc = store.intradayHeartRateSummary(for: store.selectedDateIso, includeLiveTelemetry: false).sourceLabel, !hrSrc.isEmpty {
                return hrSrc
            }
            if store.whoopConnected { return store.whoopDeviceName }
            if store.helioConnected { return "Helio Strap" }
            return nil
        }()

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 1. Clean Floating Top Bar
                DetailPillarTopBar(
                    dateLabel: store.fullDateLabel,
                    canGoNextDay: store.dayOffset > 0,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    rightPrimaryIcon: "square.and.arrow.up",
                    onRightPrimary: { showShareSheet = true },
                    rightSecondaryIcon: "info.circle",
                    onRightSecondary: { showInfoSheet = true }
                )
                .padding(.top, 6)

                // 2. Title + Daily Peak Caption Row
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Reservas de energía")
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    if let pk = peakSample, let tStr = peakTimeLabel {
                        Text("Pico \(Int(pk.value.rounded()))% · \(tStr)")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.medium)
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    } else {
                        Text("Sin mediciones")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                }
                .padding(.top, 2)

                // 3. Hero Asymmetric Grid: Left Battery Card + Right Stacked Cargado / Gastado
                energyHeroGrid(
                    hasData: avail.hasEnergyData,
                    energyPercent: store.energyPercent,
                    batteryFillColor: batteryFillColor,
                    chargedPct: chargedPct,
                    drainedPct: drainedPct
                )

                // 4. Optional Live Drain Forecast Strip (Today only)
                if let fc = liveDrainForecast {
                    AiSurfaceCard(cornerRadius: 16) {
                        HStack(spacing: 8) {
                            Image(systemName: "chart.line.downtrend.xyaxis")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                            Text(String(format: "Ritmo actual −%.1f %%/h · Estimación 23:30: ~%d%%", locale: Locale(identifier: "es_ES"), fc.ratePerHour, fc.projectedBedtimePct))
                                .font(ImprovingFont.caption(12))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }

                // 5. Redesigned Inline AI Coaching Card
                DetailInlineAiCoachingCard(
                    section: .energia,
                    store: store,
                    accentTint: AiRedesignPalette.primaryAccent,
                    accentSoftBg: AiRedesignPalette.bluePillBg
                )

                // 6. Main 24h Energy Curve Card
                energyTimelineCard(
                    samples: energySamples,
                    workoutOverlays: workoutOverlays,
                    sensorLabel: activeSensorLabel,
                    startPctLabel: startPctLabel
                )

                // 7. Synchronized Stress Card (when stress curve exists)
                if !stressSamples.isEmpty {
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Estrés sincronizado")
                                        .font(.system(size: 16, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("Detalle cada 5 min · \(stressSamples.count) mediciones")
                                        .font(ImprovingFont.caption(11.5))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }
                                Spacer()
                            }

                            Timeline24hChart(
                                samples: stressSamples,
                                isEnergy: false,
                                sleepWindowMinutes: store.sleepWindowMinutes,
                                workoutWindows: workoutOverlays
                            )
                        }
                        .padding(16)
                    }
                }

                // 8. Uso de energía: Sueño (+recarga) + Siestas (+recarga) + Entrenamientos (−gasto real)
                if avail.hasSleepData || !confirmedNaps.isEmpty || !workoutOverlays.isEmpty {
                    energyUsageSection(
                        hasSleepData: avail.hasSleepData,
                        energySamples: energySamples,
                        chargedPct: chargedPct,
                        drainedPct: drainedPct,
                        confirmedNaps: confirmedNaps,
                        workoutOverlays: workoutOverlays
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .energy, onClose: { showShareSheet = false })
        }
        .sheet(isPresented: $showInfoSheet) {
            MetricMethodologyInfoSheet(kind: .energy, onClose: { showInfoSheet = false })
        }
    }

    @ViewBuilder
    private func energyHeroGrid(
        hasData: Bool,
        energyPercent: Int,
        batteryFillColor: Color,
        chargedPct: Int?,
        drainedPct: Int?
    ) -> some View {
        let clampedFrac = hasData ? min(max(Double(energyPercent) / 100.0, 0.04), 1.0) : 0.0

        HStack(alignment: .top, spacing: 12) {
            // Left: Batería actual Card (Smoked Liquid Glass + Luminous Fluid Fill)
            AiSurfaceCard(cornerRadius: 22, ambientTint: hasData ? batteryFillColor : nil) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        Text("Batería actual")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.medium)
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Spacer()
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(batteryFillColor)
                            .shadow(color: batteryFillColor.opacity(AiRedesignPalette.isDark ? 0.55 : 0.18), radius: 5)
                    }

                    Spacer(minLength: 14)

                    Text(hasData ? "\(energyPercent)%" : "--")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(hasData ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Spacer(minLength: 18)

                    AiLiquidProgressBar(
                        fraction: hasData ? clampedFrac : 0.0,
                        tint: batteryFillColor,
                        height: 10.5
                    )
                }
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 144, alignment: .leading)
            }

            // Right: Cargado + Gastado Stacked Cards
            VStack(spacing: 12) {
                AiSurfaceCard(cornerRadius: 20) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Cargado")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Text(chargedPct.map { "+\($0)%" } ?? "--")
                                .font(.system(size: 21, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(chargedPct != nil ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.emeraldPillFg)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(AiRedesignPalette.emeraldPillBg))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .frame(maxWidth: .infinity, minHeight: 66)
                }

                AiSurfaceCard(cornerRadius: 20) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Gastado")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Text(drainedPct.map { "-\($0)%" } ?? "--")
                                .font(.system(size: 21, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(drainedPct != nil ? DetailSemanticColors.hrCoral : AiRedesignPalette.textMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.coralPillFg)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(AiRedesignPalette.coralPillBg))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .frame(maxWidth: .infinity, minHeight: 66)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func energyTimelineCard(
        samples: [TimedBiometricPoint],
        workoutOverlays: [TimelineWorkoutOverlay],
        sensorLabel: String?,
        startPctLabel: String?
    ) -> some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nivel de energía")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text(samples.isEmpty
                             ? "Detalle cada 5 min · Sin muestras"
                             : "Detalle cada 5 min · \(samples.count) mediciones")
                            .font(ImprovingFont.caption(11.5))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer(minLength: 4)
                    if let src = sensorLabel {
                        HStack(spacing: 5) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(src)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                        }
                        .foregroundColor(AiRedesignPalette.emeraldPillFg)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                    }
                }

                Timeline24hChart(
                    samples: samples,
                    isEnergy: true,
                    sleepWindowMinutes: store.sleepWindowMinutes,
                    workoutWindows: workoutOverlays,
                    fillArea: false
                )

                // Footer row: Sleep / Start + Workouts + Coverage
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(DetailSemanticColors.sleepBlue)
                            .frame(width: 7.5, height: 7.5)
                        if let startStr = startPctLabel {
                            Text("Sueño · Inicio \(startStr)")
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        } else {
                            Text("Sueño (+recarga)")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }

                    if !workoutOverlays.isEmpty {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(DetailSemanticColors.strainWarm)
                                .frame(width: 7, height: 7)
                            Text("Entrenos")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }

                    Spacer(minLength: 4)

                    if !samples.isEmpty {
                        HStack(spacing: 3) {
                            Text("Cobertura:")
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Text(coverageDurationLabel(sampleCount: samples.count))
                                .fontWeight(.semibold)
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                        .font(ImprovingFont.caption(11.5))
                        .monospacedDigit()
                    }
                }
                .padding(.top, 2)
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func energyUsageSection(
        hasSleepData: Bool,
        energySamples: [TimedBiometricPoint],
        chargedPct: Int?,
        drainedPct: Int?,
        confirmedNaps: [NapSessionRecord],
        workoutOverlays: [TimelineWorkoutOverlay]
    ) -> some View {
        let totalWorkoutDrain = workoutOverlays.reduce(0) { acc, ov in
            acc + abs(min(ov.energyDeltaPct ?? 0, 0))
        }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Uso de energía")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                Spacer()
                if totalWorkoutDrain > 0, let totDrain = drainedPct, totDrain >= totalWorkoutDrain {
                    let baseDrain = max(totDrain - totalWorkoutDrain, 0)
                    Text("Entrenos −\(totalWorkoutDrain)% · Día −\(baseDrain)%")
                        .font(ImprovingFont.caption(11.5))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
            }
            .padding(.top, 4)

            if hasSleepData {
                let sleepChargePct: Int? = {
                    guard let sw = store.sleepWindowMinutes, energySamples.count >= 2 else { return chargedPct }
                    let inSleep = energySamples.filter { $0.minuteOfDay >= max(sw.lowerBound - 15, 0) && $0.minuteOfDay <= min(sw.upperBound + 15, 1439) }
                    guard inSleep.count >= 2 else { return chargedPct }
                    let gain = zip(inSleep, inSleep.dropFirst()).reduce(0.0) { acc, pair in
                        acc + max(pair.1.value - pair.0.value, 0.0)
                    }
                    let rounded = Int(gain.rounded())
                    return rounded > 0 ? rounded : chargedPct
                }()
                Button(action: onOpenSleepSession) {
                    AiSurfaceCard(cornerRadius: 20) {
                        HStack(spacing: 12) {
                            Image(systemName: "moon.stars.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.bluePillFg)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(AiRedesignPalette.bluePillBg))
                            VStack(alignment: .leading, spacing: 2) {
                                if let s = store.currentDaySummary?.sleepSession?.startTimeLabel,
                                   let e = store.currentDaySummary?.sleepSession?.endTimeLabel {
                                    Text("\(s) – \(e)")
                                        .font(ImprovingFont.caption(11.5))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                }
                                Text("Sueño principal")
                                    .font(ImprovingFont.cardTitle(15))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text("\(store.displaySleepPercent)% · \(store.sleepDurationText)")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            Spacer()
                            if let c = sleepChargePct {
                                Text("+\(c)%")
                                    .font(.system(size: 16, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(DetailSemanticColors.recoveryGreen)
                            }
                        }
                        .padding(14)
                    }
                }
                .buttonStyle(.plain)
            }

            ForEach(confirmedNaps) { nap in
                AiSurfaceCard(cornerRadius: 20) {
                    HStack(spacing: 12) {
                        Image(systemName: "powersleep")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.emeraldPillFg)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(AiRedesignPalette.emeraldPillBg))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(nap.timeRangeLabel())
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Text("Siesta · \(nap.durationMinutes) min")
                                .font(ImprovingFont.cardTitle(15))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("\(nap.source.displayBadge) · −\(nap.sleepCreditMinutes) min deuda")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                        Spacer()
                        Text("+\(nap.estimatedEnergyRechargePct)%")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                    }
                    .padding(14)
                }
            }

            ForEach(workoutOverlays) { ov in
                workoutEnergyCard(ov)
            }
        }
    }

    private func workoutEnergyCard(_ ov: TimelineWorkoutOverlay) -> some View {
        Button {
            onOpenWorkout?(ov.workout)
        } label: {
            AiSurfaceCard(cornerRadius: 20) {
                HStack(spacing: 12) {
                    Image(systemName: ov.sfSymbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.amberPillFg)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(AiRedesignPalette.amberPillBg))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(ov.timeRange)
                            .font(ImprovingFont.caption(11.5))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text(ov.title)
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                        let hrPart = ov.workout.avgHrBpm > 0 ? " · \(ov.workout.avgHrBpm) ppm" : ""
                        let kcalPart = ov.workout.kcal > 0 ? " · \(ov.workout.kcal) kcal" : ""
                        Text("\(ov.durationMin) min · Esfuerzo \(ov.strainPct)%\(hrPart)\(kcalPart)")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    if let delta = ov.energyDeltaPct {
                        let absD = abs(min(delta, 0))
                        Text(absD > 0 ? "−\(absD)%" : "0%")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(absD > 0 ? DetailSemanticColors.hrCoral : AiRedesignPalette.textMuted)
                    }
                }
                .padding(14)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Isolated 1 Hz BLE heart-rate stat card for `EstresScreen` so live beats NEVER redraw the 24h Canvas chart or dial!
private struct EstresLiveHrStatCard: View {
    var whoopTelemetry: LiveBleTelemetryState
    var helioTelemetry: HelioLiveTelemetryState
    let whoopConnected: Bool
    let helioConnected: Bool
    let isToday: Bool
    let fallbackHrVal: Int?

    var body: some View {
        let liveBpm: Int? = isToday
            ? ((whoopConnected ? whoopTelemetry.liveHrBpm : nil) ?? (helioConnected ? helioTelemetry.liveHrBpm : nil))
            : nil
        let hrVal = liveBpm ?? fallbackHrVal

        AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "heart")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(DetailSemanticColors.hrCoral)
                    Text(isToday ? "FC actual" : "FC en reposo")
                        .font(ImprovingFont.caption(12.5))
                        .fontWeight(.medium)
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(hrVal.map { "\($0)" } ?? "--")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("ppm")
                        .font(ImprovingFont.caption(13))
                        .fontWeight(.medium)
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
        }
    }
}
