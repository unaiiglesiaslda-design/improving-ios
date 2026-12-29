import SwiftUI
import AppleWatchReader

// MARK: - 4. Estrés Detail Screen (5-Minute High-Res + Real Computed Zone Durations)

struct EstresScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    var onOpenTrend: ((EffortTrendItem) -> Void)? = nil
    var onOpenWorkout: ((EffortEventItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var showInfoSheet: Bool = false

    private func formatHM(_ mins: Int) -> String {
        String(format: "%d:%02d:00", mins / 60, mins % 60)
    }

    var body: some View {
        let samples = store.stressSamplesToday
        let workoutOverlays = store.workoutTimelineOverlaysToday
        let avail = store.dataAvailability
        let has5mSamples = !(store.currentDaySummary?.stressSamples5m.isEmpty ?? true)
        let stepMin = samples.isEmpty ? 0 : (has5mSamples ? 5 : 60)
        // M3: 4 Bevel-calibrated stress bands in a single unified view (0–25 Descanso, 26–50 Bajo, 51–75 Moderado, 76–100 Alto)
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

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                AtmosphericHeroHeader(
                    title: "Estrés",
                    subtitle: store.fullDateLabel,
                    style: .stress,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    canGoNextDay: store.dayOffset > 0,
                    onRightPrimary: { showShareSheet = true },
                    onRightSecondary: { showInfoSheet = true }
                ) {
                    VStack(spacing: 10) {
                        StressRadialDial(
                            score: store.displayStressScore,
                            statusLabel: store.stressStatusLabel,
                            size: 176,
                            isHeroGauge: true,
                            hasData: avail.hasStressData,
                            useWhoopScale: store.usesWhoopStressScale
                        )
                        if avail.hasStressData {
                            let labelPrefix = store.dayOffset == 0
                                ? (store.lastStressSampleTimeLabel.map { "Actual \($0)" } ?? "Actual")
                                : "Media del día"
                            let avgTxt = store.formatStressScore(store.stressAvg ?? store.stressScore)
                            let rangeParts: [String] = [
                                "\(labelPrefix) · Media \(avgTxt)",
                                store.stressMax.map { "Máx \(store.formatStressScore($0))" },
                                store.stressMin.map { "Mín \(store.formatStressScore($0))" }
                            ].compactMap { $0 }
                            Text(rangeParts.joined(separator: " · "))
                                .font(ImprovingFont.caption(12))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(BevelColors.cardSubtle))
                        }
                    }
                }
                .padding(.bottom, 2)

                Group {
                    HStack(spacing: 12) {
                        HeaderedMetricCard(
                            icon: "waveform.path.ecg",
                            title: "VFC media",
                            value: avail.hasHrvData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.hrvMs) : "--",
                            unit: "ms"
                        )
                        let avgHrVal: Int? = {
                            if let rhr = store.currentDaySummary?.restingHrBpm, store.dayOffset > 0 {
                                return Int(rhr.rounded())
                            }
                            return store.activeLiveBandHrBpm ?? store.liveHrBpm
                        }()
                        HeaderedMetricCard(
                            icon: "heart.fill",
                            title: store.dayOffset == 0 ? "FC actual" : "FC en reposo",
                            value: avgHrVal.map { "\($0)" } ?? "--",
                            unit: "ppm"
                        )
                    }

                    LiveAiCoachingCard(section: .estres, store: store)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .center, spacing: 8) {
                            Text(store.fullDateLabel)
                                .font(ImprovingFont.cardTitle(16))
                                .foregroundColor(BevelColors.textPrimary)
                            Spacer()
                            if let src = store.currentDaySummary?.stressSourceLabel, !src.isEmpty {
                                let cleanSrc = src.replacingOccurrences(of: " BLE", with: "")
                                let isHelioSrc = cleanSrc.uppercased().contains("HELIO") || cleanSrc.uppercased().contains("AMAZFIT")
                                let isWhoopSrc = cleanSrc.uppercased().contains("WHOOP")
                                HStack(spacing: 4) {
                                    Image(systemName: (isWhoopSrc || isHelioSrc) ? "waveform.path.ecg" : "applewatch")
                                        .font(.system(size: 9.5, weight: .bold))
                                    Text(cleanSrc)
                                        .font(ImprovingFont.microLabel(9.5))
                                }
                                .foregroundColor(isWhoopSrc ? BevelColors.emeraldEnd : (isHelioSrc ? BevelColors.skyBlue : BevelColors.textSecondary))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(
                                    Capsule().fill(
                                        isWhoopSrc
                                            ? BevelColors.emeraldEnd.opacity(0.15)
                                            : (isHelioSrc ? BevelColors.skyBlue.opacity(0.15) : BevelColors.cardSubtle)
                                    )
                                )
                            }
                        }
                        Text("\(store.dayOffset == 0 ? "ESTRÉS DE HOY" : "ESTRÉS DEL DÍA") (\(has5mSamples ? "DETALLE CADA 5 MIN" : "RESUMEN HORARIO"))")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .padding(.top, 4)

                    Timeline24hChart(
                        samples: samples,
                        isEnergy: false,
                        sleepWindowMinutes: store.sleepWindowMinutes,
                        workoutWindows: workoutOverlays
                    )

                    if store.sleepWindowMinutes != nil || !workoutOverlays.isEmpty {
                        HStack(spacing: 14) {
                            if store.sleepWindowMinutes != nil {
                                HStack(spacing: 5) {
                                    Circle().fill(Color(hex: 0x7A90EE)).frame(width: 7, height: 7)
                                    Text("Sueño").font(ImprovingFont.caption(11.5)).foregroundColor(BevelColors.textSecondary)
                                }
                            }
                            if !workoutOverlays.isEmpty {
                                HStack(spacing: 5) {
                                    Circle().fill(Color(hex: 0xF97316)).frame(width: 7, height: 7)
                                    Text("Entreno (estrés físico)").font(ImprovingFont.caption(11.5)).foregroundColor(BevelColors.textSecondary)
                                }
                            }
                            Spacer()
                        }
                    }

                    if !samples.isEmpty {
                        HStack {
                            Text("\(samples.count) mediciones reales")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.textMuted)
                            Spacer()
                            Text("Cobertura: ")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(BevelColors.textMuted)
                            Text(formatHM(totalMin))
                                .font(ImprovingFont.cardTitle(13.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                        }

                        stressZonePill(label: "Alto", pct: highPct, duration: formatHM(highMin), color: BevelColors.redAlert)
                        stressZonePill(label: "Moderado", pct: modPct, duration: formatHM(modMin), color: BevelColors.amberStart)
                        stressZonePill(label: "Bajo", pct: lowPct, duration: formatHM(lowMin), color: BevelColors.tealLow)
                        stressZonePill(label: "Descanso", pct: restPct, duration: formatHM(restMin), color: BevelColors.skyBlue)
                    }

                    if !workoutOverlays.isEmpty {
                        Text("Estrés en entrenamientos")
                            .font(ImprovingFont.sectionTitle(18))
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.top, 4)

                        ForEach(workoutOverlays) { ov in
                            workoutStressRow(ov)
                        }
                    }

                    Text("Tendencias")
                        .font(ImprovingFont.sectionTitle(18))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.top, 6)

                    let stressIcons = ["speedometer", "moon.zzz.fill"]
                    ForEach(Array(store.stressTrends.enumerated()), id: \.element.id) { idx, item in
                        BevelTrendLightCard(
                            trend: item,
                            systemIcon: stressIcons[idx % stressIcons.count],
                            onClick: { onOpenTrend?(item) }
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 150)
        }
        .background(BevelColors.canvas)
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .stress, onClose: { showShareSheet = false })
        }
        .sheet(isPresented: $showInfoSheet) {
            MetricMethodologyInfoSheet(kind: .stress, onClose: { showInfoSheet = false })
        }
    }

    private func stressZonePill(label: String, pct: Int, duration: String, color: Color) -> some View {
        BevelCard(cornerRadius: 16) {
            HStack(spacing: 10) {
                Text(label)
                    .font(ImprovingFont.cardTitle(14))
                    .foregroundColor(BevelColors.textPrimary)
                    .frame(width: 76, alignment: .leading)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(color.opacity(0.18)).frame(height: 8)
                        if pct > 0 {
                            Capsule().fill(color).frame(width: max(6, geo.size.width * CGFloat(pct) / 100.0), height: 8)
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 16)

                Text("\(pct)%")
                    .font(ImprovingFont.cardTitle(14))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textPrimary)
                    .frame(width: 38, alignment: .trailing)

                Text(duration)
                    .font(ImprovingFont.caption(13.5))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textSecondary)
                    .frame(width: 62, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
        }
    }

    private func workoutStressRow(_ ov: TimelineWorkoutOverlay) -> some View {
        Button {
            onOpenWorkout?(ov.workout)
        } label: {
            BevelCard(cornerRadius: 18) {
                HStack(spacing: 12) {
                    Image(systemName: ov.sfSymbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color(hex: 0xFB923C))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color(hex: 0xF97316).opacity(0.16)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(ov.timeRange)
                            .font(ImprovingFont.caption(11.5))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textMuted)
                        Text(ov.title)
                            .font(ImprovingFont.cardTitle(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .lineLimit(1)
                        Text("\(ov.durationMin) min · Esfuerzo \(ov.strainPct)%")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .trailing, spacing: 2) {
                        if let avg = ov.avgWorkoutStress {
                            Text("Prom. \(avg)")
                                .font(ImprovingFont.cardTitle(14.5))
                                .monospacedDigit()
                                .foregroundColor(avg >= 68 ? BevelColors.coralHigh : Color(hex: 0xFB923C))
                        } else {
                            Text("Sin FC")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        if let pk = ov.peakWorkoutStress {
                            Text("Pico \(pk)")
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textSecondary)
                        }
                    }
                }
                .padding(14)
            }
        }
        .buttonStyle(.plain)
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
            if let hrSrc = store.intradayHeartRateSummary(for: store.selectedDateIso).sourceLabel, !hrSrc.isEmpty {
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
            // Left: Batería actual Card
            AiSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        Text("Batería actual")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.medium)
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Spacer()
                        Image(systemName: "bolt")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(batteryFillColor)
                    }

                    Spacer(minLength: 14)

                    Text(hasData ? "\(energyPercent)%" : "--")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(hasData ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Spacer(minLength: 18)

                    GeometryReader { geo in
                        let w = max(geo.size.width, 1)
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(AiRedesignPalette.trackFill)
                                .frame(height: 10)
                            if hasData {
                                Capsule()
                                    .fill(batteryFillColor)
                                    .frame(width: max(12, w * CGFloat(clampedFrac)), height: 10)
                            }
                        }
                    }
                    .frame(height: 10)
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
