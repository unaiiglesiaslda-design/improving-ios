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

// MARK: - 5. Reservas de Energía Detail Screen (5-Minute High-Res + Real Charge/Drain)

struct EnergiaScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    let onOpenSleepSession: () -> Void
    var onOpenWorkout: ((EffortEventItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var showInfoSheet: Bool = false

    var body: some View {
        let avail = store.dataAvailability
        let energySamples = store.energySamplesToday
        let stressSamples = store.stressSamplesToday
        let workoutOverlays = store.workoutTimelineOverlaysToday
        let batteryFillColor: Color = !avail.hasEnergyData ? BevelColors.textMuted : (store.energyPercent >= 55 ? BevelColors.greenPrimary : BevelColors.amberStart)

        // Latest point achieving the daily peak (accurately marks wake-up peak when plateaued at ceiling)
        let peakSample: TimedBiometricPoint? = energySamples.reduce(nil) { best, pt in
            guard let b = best else { return pt }
            return pt.value >= b.value ? pt : b
        }
        // Conservation-of-energy totals across the 24h timeline:
        // captures full overnight sleep recharge (+ naps) even if energy dipped slightly before bedtime!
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

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                AtmosphericHeroHeader(
                    title: "Reservas de energía",
                    subtitle: store.fullDateLabel,
                    style: .energy,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    canGoNextDay: store.dayOffset > 0,
                    rightPrimaryIcon: "square.and.arrow.up",
                    onRightPrimary: { showShareSheet = true },
                    rightSecondaryIcon: "info.circle",
                    onRightSecondary: { showInfoSheet = true }
                ) {
                    VStack(spacing: 14) {
                        HStack(spacing: 4) {
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(batteryFillColor.opacity(0.22))
                                    .frame(width: 196, height: 88)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .strokeBorder(batteryFillColor.opacity(0.45), lineWidth: 1.8)
                                    )
                                    .shadow(color: batteryFillColor.opacity(0.28), radius: 18)

                                if avail.hasEnergyData {
                                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [batteryFillColor, batteryFillColor.opacity(0.85)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: max(22, 188 * CGFloat(store.energyPercent) / 100.0), height: 80)
                                        .padding(.leading, 4)
                                }

                                VStack(spacing: 2) {
                                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                                        Text(avail.hasEnergyData ? "\(store.energyPercent)" : "--")
                                            .font(ImprovingFont.displayLarge(34))
                                            .monospacedDigit()
                                            .foregroundColor(avail.hasEnergyData ? .white : BevelColors.textPrimary)
                                        if avail.hasEnergyData {
                                            Text("%")
                                                .font(ImprovingFont.sectionTitle(18))
                                                .foregroundColor(.white.opacity(0.9))
                                        }
                                    }
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(avail.hasEnergyData ? .white.opacity(0.9) : BevelColors.textSecondary)
                                }
                                .frame(width: 196)
                            }

                            RoundedRectangle(cornerRadius: 4)
                                .fill(batteryFillColor.opacity(0.45))
                                .frame(width: 7, height: 30)
                        }

                        if let pk = peakSample, let tStr = peakTimeLabel {
                            HStack(spacing: 4) {
                                Text("Pico de carga hasta")
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(BevelColors.textSecondary)
                                Text("\(Int(pk.value.rounded())) % a las \(tStr)")
                                    .font(ImprovingFont.caption(13))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                            }
                        } else {
                            Text("Sin mediciones de energía registradas hoy")
                                .font(ImprovingFont.caption(13))
                                .foregroundColor(BevelColors.textMuted)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        BevelCard(cornerRadius: 18) {
                            VStack(spacing: 4) {
                                Text(chargedPct.map { "+\($0)%" } ?? "--")
                                    .font(ImprovingFont.metricHero(22))
                                    .foregroundColor(chargedPct != nil ? BevelColors.greenPrimary : BevelColors.textMuted)
                                Text("Total cargado")
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(BevelColors.textPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                        }

                        BevelCard(cornerRadius: 18) {
                            VStack(spacing: 4) {
                                Text(drainedPct.map { "-\($0)%" } ?? "--")
                                    .font(ImprovingFont.metricHero(22))
                                    .foregroundColor(drainedPct != nil ? BevelColors.coralHigh : BevelColors.textMuted)
                                Text("Total gastado")
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(BevelColors.textPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                        }
                    }

                    if let fc = liveDrainForecast {
                        HStack(spacing: 8) {
                            Image(systemName: "chart.line.downtrend.xyaxis")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(BevelColors.skyBlue)
                            Text(String(format: "Ritmo actual −%.1f %%/h · Estimación 23:30: ~%d %%", locale: Locale(identifier: "es_ES"), fc.ratePerHour, fc.projectedBedtimePct))
                                .font(ImprovingFont.caption(12))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textSecondary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(BevelColors.card))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
                    }

                    LiveAiCoachingCard(section: .energia, store: store)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.fullDateLabel)
                            .font(ImprovingFont.cardTitle(16))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("NIVEL DE ENERGÍA (DETALLE CADA 5 MIN)")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.textMuted)
                    }

                    Timeline24hChart(
                        samples: energySamples,
                        isEnergy: true,
                        sleepWindowMinutes: store.sleepWindowMinutes,
                        workoutWindows: workoutOverlays,
                        fillArea: true
                    )

                    if store.sleepWindowMinutes != nil || !workoutOverlays.isEmpty {
                        HStack(spacing: 14) {
                            if store.sleepWindowMinutes != nil {
                                HStack(spacing: 5) {
                                    Circle().fill(Color(hex: 0x7A90EE)).frame(width: 7, height: 7)
                                    Text("Sueño (+recarga)").font(ImprovingFont.caption(11.5)).foregroundColor(BevelColors.textSecondary)
                                }
                            }
                            if !workoutOverlays.isEmpty {
                                HStack(spacing: 5) {
                                    Circle().fill(Color(hex: 0xF97316)).frame(width: 7, height: 7)
                                    Text("Entrenos (−gasto)").font(ImprovingFont.caption(11.5)).foregroundColor(BevelColors.textSecondary)
                                }
                            }
                            Spacer()
                        }
                    }

                    if !stressSamples.isEmpty {
                        Text("ESTRÉS SINCRONIZADO")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.textMuted)
                            .padding(.top, 4)

                        Timeline24hChart(
                            samples: stressSamples,
                            isEnergy: false,
                            sleepWindowMinutes: store.sleepWindowMinutes,
                            workoutWindows: workoutOverlays
                        )
                    }

                    // Uso de energía: Sueño (+recarga) + Siestas (+recarga) + Entrenamientos (−gasto real)
                    if avail.hasSleepData || !confirmedNaps.isEmpty || !workoutOverlays.isEmpty {
                        let totalWorkoutDrain = workoutOverlays.reduce(0) { acc, ov in
                            acc + abs(min(ov.energyDeltaPct ?? 0, 0))
                        }
                        HStack {
                            Text("Uso de energía")
                                .font(ImprovingFont.sectionTitle(18))
                                .foregroundColor(BevelColors.textPrimary)
                            Spacer()
                            if totalWorkoutDrain > 0, let totDrain = drainedPct, totDrain >= totalWorkoutDrain {
                                let baseDrain = max(totDrain - totalWorkoutDrain, 0)
                                Text("Entrenos −\(totalWorkoutDrain)% · Día −\(baseDrain)%")
                                    .font(ImprovingFont.caption(11.5))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }
                        .padding(.top, 4)

                        if avail.hasSleepData {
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
                                BevelCard(cornerRadius: 20) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "moon.stars.fill")
                                            .font(.system(size: 17))
                                            .foregroundColor(BevelColors.periwinkleStart)
                                            .frame(width: 42, height: 42)
                                            .background(Circle().fill(BevelColors.indigoSoftBg))
                                        VStack(alignment: .leading, spacing: 2) {
                                            if let s = store.currentDaySummary?.sleepSession?.startTimeLabel,
                                               let e = store.currentDaySummary?.sleepSession?.endTimeLabel {
                                                Text("\(s) - \(e)").font(ImprovingFont.caption(12)).foregroundColor(BevelColors.textMuted)
                                            }
                                            Text("Sueño principal").font(ImprovingFont.cardTitle(15)).foregroundColor(BevelColors.textPrimary)
                                            Text("○ \(store.displaySleepPercent)%   🛏 \(store.sleepDurationText)")
                                                .font(ImprovingFont.caption(12.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                        Spacer()
                                        if let c = sleepChargePct {
                                            Text("+\(c)%")
                                                .font(ImprovingFont.cardTitle(16))
                                                .monospacedDigit()
                                                .foregroundColor(BevelColors.greenPrimary)
                                        }
                                    }
                                    .padding(16)
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach(confirmedNaps) { nap in
                            BevelCard(cornerRadius: 20) {
                                HStack(spacing: 12) {
                                    Image(systemName: "powersleep")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundColor(BevelColors.greenPrimary)
                                        .frame(width: 42, height: 42)
                                        .background(Circle().fill(BevelColors.greenSoftBg))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(nap.timeRangeLabel())
                                            .font(ImprovingFont.caption(12))
                                            .monospacedDigit()
                                            .foregroundColor(BevelColors.textMuted)
                                        Text("Siesta · \(nap.durationMinutes) min")
                                            .font(ImprovingFont.cardTitle(15))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("\(nap.source.displayBadge) · −\(nap.sleepCreditMinutes) min deuda")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                    Spacer()
                                    Text("+\(nap.estimatedEnergyRechargePct)%")
                                        .font(ImprovingFont.cardTitle(16))
                                        .monospacedDigit()
                                        .foregroundColor(BevelColors.greenPrimary)
                                }
                                .padding(16)
                            }
                        }

                        ForEach(workoutOverlays) { ov in
                            workoutEnergyCard(ov)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 150)
        }
        .background(BevelColors.canvas)
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .energy, onClose: { showShareSheet = false })
        }
        .sheet(isPresented: $showInfoSheet) {
            MetricMethodologyInfoSheet(kind: .energy, onClose: { showInfoSheet = false })
        }
    }

    private func workoutEnergyCard(_ ov: TimelineWorkoutOverlay) -> some View {
        Button {
            onOpenWorkout?(ov.workout)
        } label: {
            BevelCard(cornerRadius: 20) {
                HStack(spacing: 12) {
                    Image(systemName: ov.sfSymbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Color(hex: 0xFB923C))
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(Color(hex: 0xF97316).opacity(0.16)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(ov.timeRange)
                            .font(ImprovingFont.caption(12))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textMuted)
                        Text(ov.title)
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(BevelColors.textPrimary)
                            .lineLimit(1)
                        let hrPart = ov.workout.avgHrBpm > 0 ? " · \(ov.workout.avgHrBpm) ppm" : ""
                        let kcalPart = ov.workout.kcal > 0 ? " · \(ov.workout.kcal) kcal" : ""
                        Text("\(ov.durationMin) min · Esfuerzo \(ov.strainPct)%\(hrPart)\(kcalPart)")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    if let delta = ov.energyDeltaPct {
                        let absD = abs(min(delta, 0))
                        Text(absD > 0 ? "−\(absD)%" : "0%")
                            .font(ImprovingFont.cardTitle(16))
                            .monospacedDigit()
                            .foregroundColor(absD > 0 ? BevelColors.coralHigh : BevelColors.textMuted)
                    }
                }
                .padding(16)
            }
        }
        .buttonStyle(.plain)
    }
}
