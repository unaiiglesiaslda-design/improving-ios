import SwiftUI
import MapKit
import CoreLocation

/// Clean, WHOOP-inspired Dark Liquid Glass live workout screen adapted dynamically to all ~87 Apple sports.
/// Focuses strictly on essential live metrics (timer, HR + zone glow, Strain target arc, 5-zone bar, and
/// sport-specific GPS / Swimming / Intervals / Strength summary). All detailed exercise logging (Normal & Pro)
/// lives cleanly in the separate `LiveExerciseLoggerSheet`.
struct LiveWorkoutSessionScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onMinimize: () -> Void

    @State private var showFullMapSheet: Bool = false
    @State private var showExerciseLoggerSheet: Bool = false
    @State private var showFinishSummarySheet: Bool = false
    @State private var unlockProgress: CGFloat = 0.0
    @State private var unlockHoldTask: Task<Void, Never>? = nil

    private var live: LiveWorkoutCoordinator { store.liveWorkout }

    var body: some View {
        let _ = colorScheme
        TimelineView(.periodic(from: .now, by: live.isPaused ? 2.0 : 1.0)) { ctx in
            let now = ctx.date
            let activeSec = live.activeElapsedSeconds(at: now)
            let kcal = live.estimatedKcal(at: now)
            let strain = live.estimatedStrain(at: now)
            let zColor = zoneColor(live.liveZoneIndex)

            ZStack {
                // Subtle ambient top aura tinted by live HR Zone (WHOOP Dark Liquid Glass)
                AiRedesignPalette.canvas.ignoresSafeArea()
                RadialGradient(
                    colors: [zColor.opacity(colorScheme == .dark ? 0.16 : 0.09), Color.clear],
                    center: .top,
                    startRadius: 20,
                    endRadius: 380
                )
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.6), value: live.liveZoneIndex)

                VStack(spacing: 0) {
                    liveTopHeader(zoneColor: zColor)

                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 14) {
                            whoopHeroGaugeCard(
                                activeSec: activeSec,
                                strain21: strain.strain21,
                                zoneColor: zColor
                            )

                            whoopZonesBarCard

                            adaptiveSportMetricsSection(
                                activeSec: activeSec,
                                kcal: kcal,
                                strain21: strain.strain21
                            )

                            if live.gpsEnabled && live.activity.supportsGpsToggle {
                                liveGpsMapCard(activeSec: activeSec)
                            }

                            if live.activity.supportsExerciseLogger || !live.loggedExercises.isEmpty {
                                separateExerciseLoggerBridgeCard
                            }

                            if !live.manualLaps.isEmpty && !live.activity.isPoolSwim {
                                recentLapsCard
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 22)
                    }
                    .scrollDismissesKeyboard(.interactively)

                    bottomControlDock
                }
                .allowsHitTesting(!live.isScreenLocked)

                if live.isScreenLocked {
                    screenLockOverlay
                        .transition(.opacity)
                }
            }
        }
        .keyboardDoneToolbar()
        .sheet(isPresented: $showExerciseLoggerSheet) {
            LiveExerciseLoggerSheet(
                store: store,
                attachedToLiveWorkout: true,
                onClose: { showExerciseLoggerSheet = false }
            )
        }
        .sheet(isPresented: $showFullMapSheet) {
            LiveGpsFullScreenMapSheet(live: live, onClose: { showFullMapSheet = false })
        }
        .sheet(isPresented: $showFinishSummarySheet) {
            LiveWorkoutFinishSummarySheet(
                store: store,
                onSaved: {
                    showFinishSummarySheet = false
                    onMinimize()
                },
                onDiscard: {
                    live.discardWorkout(store: store)
                    showFinishSummarySheet = false
                    onMinimize()
                },
                onContinue: {
                    showFinishSummarySheet = false
                }
            )
        }
        .onDisappear {
            unlockHoldTask?.cancel()
            unlockHoldTask = nil
        }
    }

    // MARK: - Top Header

    private func liveTopHeader(zoneColor: Color) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(zoneColor.opacity(0.18))
                        .frame(width: 34, height: 34)
                    Image(systemName: live.activity.sfSymbol)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(zoneColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(live.displayTitle)
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                        Text(live.isPaused ? "PAUSA" : "EN DIRECTO")
                            .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                            .foregroundColor(live.isPaused ? DetailSemanticColors.strainWarm : DetailSemanticColors.recoveryGreen)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill((live.isPaused ? DetailSemanticColors.strainWarm : DetailSemanticColors.recoveryGreen).opacity(0.16))
                            )
                    }

                    HStack(spacing: 6) {
                        Text(live.watchLaunchNote ?? live.activeSourceLabel)
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                        if live.selectedSensorMode.isFusion, let hrCh = live.activeHrChannelLabel, !hrCh.isEmpty {
                            Text("FC: \(hrCh)")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.recoveryGreen)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(DetailSemanticColors.recoveryGreen.opacity(0.14)))
                                .lineLimit(1)
                        }
                        if live.gpsEnabled {
                            gpsSignalPill
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            Button {
                AppHaptics.mediumImpact()
                withAnimation(.easeInOut(duration: 0.2)) {
                    live.isScreenLocked = true
                }
            } label: {
                Image(systemName: live.activity.isPoolSwim || live.activity.isOpenWaterSwim ? "drop.fill" : "lock.open.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(AiLiquidGlassCapsule())
            }
            .buttonStyle(.plain)

            Button(action: onMinimize) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(AiLiquidGlassCapsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var gpsSignalPill: some View {
        let q = live.gpsTracker.signalQuality
        let col: Color = {
            switch q {
            case .strong, .good: return DetailSemanticColors.recoveryGreen
            case .searching, .weak: return DetailSemanticColors.strainWarm
            case .denied, .off: return DetailSemanticColors.hrCoral
            }
        }()
        return HStack(spacing: 3) {
            Circle().fill(col).frame(width: 5.5, height: 5.5)
            Text(q.rawValue)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundColor(col)
        }
    }

    // MARK: - WHOOP-Style Central Hero (Timer + Strain Target Arc + Live BPM & Zone)

    private func whoopHeroGaugeCard(activeSec: Int, strain21: Double, zoneColor: Color) -> some View {
        let strainFrac = min(max(strain21 / 21.0, 0.0), 1.0)
        let targetLowFrac = min(max(live.optimalStrainLow21 / 21.0, 0.0), 1.0)
        let targetHighFrac = min(max(live.optimalStrainHigh21 / 21.0, targetLowFrac), 1.0)
        let pctMax = live.hrPercentOfMax(bpm: live.latestHrBpm)

        return AiSurfaceCard(cornerRadius: 26) {
            VStack(spacing: 10) {
                // Big monospaced elapsed clock
                Text(formatClockHMS(activeSec))
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(live.isPaused ? DetailSemanticColors.strainWarm : AiRedesignPalette.textPrimary)

                // Central Strain + Live Heart Rate Gauge
                ZStack {
                    // Track ring (open bottom horseshoe 260°)
                    Circle()
                        .trim(from: 0.0, to: 0.72)
                        .stroke(AiRedesignPalette.trackFill, style: StrokeStyle(lineWidth: 13, lineCap: .round))
                        .rotationEffect(.degrees(140))

                    // Optimal daily Strain Coach band
                    Circle()
                        .trim(from: CGFloat(targetLowFrac * 0.72), to: CGFloat(targetHighFrac * 0.72))
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.24 : 0.35), style: StrokeStyle(lineWidth: 13, lineCap: .butt))
                        .rotationEffect(.degrees(140))

                    // Active Strain progress arc
                    Circle()
                        .trim(from: 0.0, to: CGFloat(max(strainFrac, 0.015) * 0.72))
                        .stroke(
                            AngularGradient(
                                colors: [DetailSemanticColors.sleepBlue, DetailSemanticColors.recoveryGreen, zoneColor],
                                center: .center,
                                startAngle: .degrees(140),
                                endAngle: .degrees(400)
                            ),
                            style: StrokeStyle(lineWidth: 13, lineCap: .round)
                        )
                        .rotationEffect(.degrees(140))
                        .animation(.easeOut(duration: 0.45), value: strain21)

                    VStack(spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(zoneColor)
                            Text(live.latestHrBpm.map { "\($0)" } ?? "--")
                                .font(.system(size: 46, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }

                        Text(live.latestHrBpm != nil
                             ? "Z\(live.liveZoneIndex) · \(zoneName(live.liveZoneIndex)) · \(pctMax)%"
                             : "Esperando pulso")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundColor(zoneColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(zoneColor.opacity(0.15)))

                        HStack(spacing: 6) {
                            Text(String(format: "ESFUERZO %.1f", locale: AppFormatters.esLocale, strain21))
                                .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text(String(format: "· Obj. %.0f–%.0f", live.optimalStrainLow21, live.optimalStrainHigh21))
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textMuted)
                        }
                        .padding(.top, 2)
                    }
                    .offset(y: 4)
                }
                .frame(width: 218, height: 196)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .padding(.horizontal, 14)
        }
    }

    // MARK: - WHOOP 5-Zone Live Distribution Bar

    private var whoopZonesBarCard: some View {
        let z15 = Array(live.zoneSeconds6.dropFirst())
        let total = max(z15.reduce(0, +), 1)
        let hasData = z15.reduce(0, +) > 0

        return AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("ZONAS CARDÍACAS EN DIRECTO")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    Spacer()
                    if live.averageHrBpm > 0 {
                        Text("Media \(live.averageHrBpm) · Máx \(live.maxHrBpm ?? live.averageHrBpm) ppm")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                }

                // Segmented bar Z1..Z5
                GeometryReader { geo in
                    HStack(spacing: 3) {
                        ForEach(1...5, id: \.self) { z in
                            let sec = z15[z - 1]
                            let frac = hasData ? max(CGFloat(sec) / CGFloat(total), sec > 0 ? 0.06 : 0.02) : 0.2
                            let isCurrent = (live.liveZoneIndex == z && live.latestHrBpm != nil)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(zoneColor(z).opacity(isCurrent ? 1.0 : (sec > 0 ? 0.65 : 0.18)))
                                .frame(width: max((geo.size.width - 12) * frac, 6))
                        }
                    }
                }
                .frame(height: 9)

                HStack(spacing: 6) {
                    ForEach(1...5, id: \.self) { z in
                        let sec = z15[z - 1]
                        let isCurrent = (live.liveZoneIndex == z && live.latestHrBpm != nil)
                        VStack(spacing: 2) {
                            Text("Z\(z)")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundColor(isCurrent ? zoneColor(z) : AiRedesignPalette.textMuted)
                            Text(formatCompactMinSec(sec))
                                .font(.system(size: 11, weight: isCurrent ? .bold : .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(isCurrent ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isCurrent ? zoneColor(z).opacity(0.14) : Color.clear)
                        )
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - Sport-Adaptive Live Metrics Grid

    @ViewBuilder
    private func adaptiveSportMetricsSection(activeSec: Int, kcal: Int, strain21: Double) -> some View {
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

        switch live.activity.layoutFamily {
        case .gpsPace:
            LazyVGrid(columns: cols, spacing: 10) {
                metricTile(
                    title: "DISTANCIA",
                    value: String(format: "%.2f", locale: AppFormatters.esLocale, live.effectiveDistanceKm),
                    unit: "km",
                    accent: DetailSemanticColors.recoveryGreen
                )
                metricTile(
                    title: "RITMO ACTUAL",
                    value: live.gpsTracker.formattedCurrentPacePerKm(),
                    unit: "/km",
                    accent: AiRedesignPalette.primaryAccent
                )
                metricTile(
                    title: "RITMO MEDIO",
                    value: live.gpsTracker.formattedAveragePacePerKm(activeSec: activeSec, overrideDistanceMeters: live.effectiveDistanceMeters),
                    unit: "/km",
                    accent: DetailSemanticColors.sleepBlue
                )
                metricTile(
                    title: "DESNIVEL · KCAL",
                    value: "+\(Int(live.gpsTracker.elevationGainMeters.rounded()))m",
                    unit: "\(kcal) kcal",
                    accent: DetailSemanticColors.strainWarm
                )
            }

        case .gpsSpeed:
            LazyVGrid(columns: cols, spacing: 10) {
                metricTile(
                    title: "VELOCIDAD",
                    value: live.gpsTracker.formattedCurrentSpeedKmh(),
                    unit: "km/h",
                    accent: DetailSemanticColors.recoveryGreen
                )
                metricTile(
                    title: "VEL. MEDIA",
                    value: live.gpsTracker.formattedAverageSpeedKmh(activeSec: activeSec, overrideDistanceMeters: live.effectiveDistanceMeters),
                    unit: "km/h",
                    accent: AiRedesignPalette.primaryAccent
                )
                metricTile(
                    title: "DISTANCIA",
                    value: String(format: "%.2f", locale: AppFormatters.esLocale, live.effectiveDistanceKm),
                    unit: "km",
                    accent: DetailSemanticColors.sleepBlue
                )
                metricTile(
                    title: "DESNIVEL · KCAL",
                    value: "+\(Int(live.gpsTracker.elevationGainMeters.rounded()))m",
                    unit: "\(kcal) kcal",
                    accent: DetailSemanticColors.strainWarm
                )
            }

        case .swimmingPool:
            VStack(spacing: 10) {
                LazyVGrid(columns: cols, spacing: 10) {
                    metricTile(
                        title: "LARGOS (\(Int(live.poolLengthMeters))M)",
                        value: "\(live.effectiveSwimLaps)",
                        unit: "largos",
                        accent: DetailSemanticColors.sleepBlue
                    )
                    metricTile(
                        title: "DISTANCIA",
                        value: "\(Int(live.effectiveDistanceMeters.rounded()))",
                        unit: "m",
                        accent: DetailSemanticColors.recoveryGreen
                    )
                    metricTile(
                        title: "RITMO /100M",
                        value: live.gpsTracker.formattedPacePer100m(activeSec: activeSec, overrideDistanceMeters: live.effectiveDistanceMeters),
                        unit: "/100m",
                        accent: AiRedesignPalette.primaryAccent
                    )
                    metricTile(
                        title: live.watchReportedSwimStrokes > 0 ? "BRAZADAS" : "CALORÍAS",
                        value: live.watchReportedSwimStrokes > 0 ? "\(live.watchReportedSwimStrokes)" : "\(kcal)",
                        unit: live.watchReportedSwimStrokes > 0 ? "brazadas" : "kcal",
                        accent: DetailSemanticColors.strainWarm
                    )
                }
                Button {
                    live.markLap()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "plus.circle.fill")
                        Text("+1 largo manual (\(Int(live.poolLengthMeters)) m)")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(DetailSemanticColors.sleepBlue)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DetailSemanticColors.sleepBlue.opacity(0.14)))
                }
                .buttonStyle(.plain)
            }

        case .swimmingOpenWater:
            LazyVGrid(columns: cols, spacing: 10) {
                metricTile(
                    title: "DISTANCIA GPS",
                    value: "\(Int(live.effectiveDistanceMeters.rounded()))",
                    unit: "m",
                    accent: DetailSemanticColors.sleepBlue
                )
                metricTile(
                    title: "RITMO /100M",
                    value: live.gpsTracker.formattedPacePer100m(activeSec: activeSec, overrideDistanceMeters: live.effectiveDistanceMeters),
                    unit: "/100m",
                    accent: DetailSemanticColors.recoveryGreen
                )
                metricTile(
                    title: "CALORÍAS",
                    value: "\(kcal)",
                    unit: "kcal",
                    accent: DetailSemanticColors.strainWarm
                )
                metricTile(
                    title: "BRAZADAS",
                    value: live.watchReportedSwimStrokes > 0 ? "\(live.watchReportedSwimStrokes)" : "--",
                    unit: "Watch",
                    accent: AiRedesignPalette.primaryAccent
                )
            }

        case .strength:
            VStack(spacing: 10) {
                LazyVGrid(columns: cols, spacing: 10) {
                    metricTile(
                        title: "CALORÍAS ACTIVAS",
                        value: "\(kcal)",
                        unit: "kcal",
                        accent: DetailSemanticColors.strainWarm
                    )
                    metricTile(
                        title: "FC MEDIA / MÁX",
                        value: live.averageHrBpm > 0 ? "\(live.averageHrBpm)" : "--",
                        unit: live.maxHrBpm.map { "máx \($0)" } ?? "ppm",
                        accent: DetailSemanticColors.hrCoral
                    )
                }
                RestTimerCardView(
                    timer: store.restTimer,
                    onToggle: { store.toggleRestTimer() },
                    onSetDuration: { store.setRestTimerDuration($0) },
                    onAdjustRemaining: { store.adjustActiveRestTimer(deltaSeconds: $0) },
                    onReset: { store.resetRestTimer() },
                    showAutoStartToggle: true,
                    onToggleAutoStart: { store.setRestTimerAutoStart($0) }
                )
            }

        case .cardioIntervals:
            LazyVGrid(columns: cols, spacing: 10) {
                metricTile(
                    title: "ZONA ALTA (Z4–Z5)",
                    value: formatCompactMinSec(live.highIntensityMinutesAndSeconds()),
                    unit: "min",
                    accent: DetailSemanticColors.hrCoral
                )
                metricTile(
                    title: "CALORÍAS",
                    value: "\(kcal)",
                    unit: "kcal",
                    accent: DetailSemanticColors.strainWarm
                )
                if live.activity.speedMode == .pacePer500m {
                    metricTile(
                        title: "RITMO /500M",
                        value: live.gpsTracker.formattedPacePer500m(activeSec: activeSec, overrideDistanceMeters: live.effectiveDistanceMeters),
                        unit: "/500m",
                        accent: DetailSemanticColors.sleepBlue
                    )
                } else {
                    metricTile(
                        title: "INTERVALOS",
                        value: "\(live.manualLaps.count)",
                        unit: live.activity.lapActionLabel.lowercased() + "s",
                        accent: AiRedesignPalette.primaryAccent
                    )
                }
                metricTile(
                    title: "ESFUERZO",
                    value: String(format: "%.1f", locale: AppFormatters.esLocale, strain21),
                    unit: "/ 21",
                    accent: DetailSemanticColors.recoveryGreen
                )
            }

        case .teamSport:
            LazyVGrid(columns: cols, spacing: 10) {
                metricTile(
                    title: "CALORÍAS",
                    value: "\(kcal)",
                    unit: "kcal",
                    accent: DetailSemanticColors.strainWarm
                )
                metricTile(
                    title: "ZONA ALTA (Z4–Z5)",
                    value: formatCompactMinSec(live.highIntensityMinutesAndSeconds()),
                    unit: "min",
                    accent: DetailSemanticColors.hrCoral
                )
                if live.gpsEnabled || live.effectiveDistanceMeters >= 20 {
                    metricTile(
                        title: "DISTANCIA",
                        value: String(format: "%.2f", locale: AppFormatters.esLocale, live.effectiveDistanceKm),
                        unit: "km",
                        accent: DetailSemanticColors.recoveryGreen
                    )
                } else {
                    metricTile(
                        title: "FC MEDIA / MÁX",
                        value: live.averageHrBpm > 0 ? "\(live.averageHrBpm)" : "--",
                        unit: live.maxHrBpm.map { "máx \($0)" } ?? "ppm",
                        accent: AiRedesignPalette.primaryAccent
                    )
                }
                metricTile(
                    title: live.activity.lapActionLabel.uppercased() + "S",
                    value: "\(live.manualLaps.count)",
                    unit: "marcados",
                    accent: DetailSemanticColors.sleepBlue
                )
            }

        case .mindBody:
            LazyVGrid(columns: cols, spacing: 10) {
                metricTile(
                    title: "CALMA (Z1–Z2)",
                    value: "\(live.calmZonePercent())%",
                    unit: "del tiempo",
                    accent: BevelColors.bioTeal
                )
                metricTile(
                    title: "CALORÍAS",
                    value: "\(kcal)",
                    unit: "kcal",
                    accent: DetailSemanticColors.strainWarm
                )
                metricTile(
                    title: "FC MEDIA",
                    value: live.averageHrBpm > 0 ? "\(live.averageHrBpm)" : "--",
                    unit: "ppm",
                    accent: DetailSemanticColors.sleepBlue
                )
                metricTile(
                    title: "FC MÍNIMA",
                    value: live.minHrBpm.map { "\($0)" } ?? "--",
                    unit: "ppm",
                    accent: DetailSemanticColors.recoveryGreen
                )
            }
        }
    }

    private func metricTile(title: String, value: String, unit: String, accent: Color) -> some View {
        AiSurfaceCard(cornerRadius: 19) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(unit)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundColor(accent)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
    }

    // MARK: - Live GPS Map Card

    private func liveGpsMapCard(activeSec: Int) -> some View {
        let coords = live.gpsTracker.liveCoordinates
        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Mapa GPS en directo", systemImage: "map.fill")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        showFullMapSheet = true
                    } label: {
                        Text("Ampliar")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                    }
                    .buttonStyle(.plain)
                }

                if live.gpsTracker.isPermissionDenied {
                    Text("Activa el permiso de Ubicación en Ajustes para ver tu ruta y velocidad GPS.")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(DetailSemanticColors.hrCoral)
                } else {
                    ZStack(alignment: .bottomLeading) {
                        LiveTrackingMapCanvas(coordinates: coords, interactive: false)
                            .frame(height: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                        if coords.count < 2 {
                            Text("Esperando señal GPS para dibujar la ruta…")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.black.opacity(0.65)))
                                .padding(10)
                        }
                    }
                }

                if !live.gpsTracker.completedSplits.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(live.gpsTracker.completedSplits.suffix(6)) { sp in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Parcial \(sp.index)")
                                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                    Text(formatCompactMinSec(sp.durationSec))
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(AiRedesignPalette.nestedTile))
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - Separate Exercise Logger Bridge Card (Zero VBT clutter here!)

    private var separateExerciseLoggerBridgeCard: some View {
        let exCount = live.mergedExercisesWithProController(store: store).count
        let setsCount = live.mergedExercisesWithProController(store: store).reduce(0) { $0 + $1.sets.filter(\.completed).count }
        let volKg = Int(live.mergedExercisesWithProController(store: store).reduce(0.0) { $0 + $1.totalVolumeKg }.rounded())

        return Button {
            AppHaptics.selection()
            showExerciseLoggerSheet = true
        } label: {
            AiSurfaceCard(cornerRadius: 21) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(DetailSemanticColors.strainWarm.opacity(0.18))
                            .frame(width: 42, height: 42)
                        Image(systemName: "dumbbell.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(DetailSemanticColors.strainWarm)
                    }

                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 6) {
                            Text("Registrar ejercicios")
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text(live.preferredExerciseMode.rawValue)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundColor(live.preferredExerciseMode == .pro ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.primaryAccent)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(AiRedesignPalette.nestedTile))
                        }

                        Text(setsCount > 0
                             ? "\(exCount) ejercicios · \(setsCount) series · \(volKg) kg"
                             : "Apartado separado: Modo Normal (IA) o Modo Pro")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }
                .padding(14)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Recent Laps Card

    private var recentLapsCard: some View {
        AiSurfaceCard(cornerRadius: 19) {
            VStack(alignment: .leading, spacing: 8) {
                Text("PARCIALES REGISTRADOS")
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(AiRedesignPalette.textSecondary)

                ForEach(live.manualLaps.suffix(4).reversed()) { lap in
                    HStack {
                        Text(lap.label)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        if let hr = lap.hrBpm {
                            Text("\(hr) ppm")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.hrCoral)
                        }
                        Text(formatCompactMinSec(lap.splitSeconds))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 54, alignment: .trailing)
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - Bottom Control Dock

    private var bottomControlDock: some View {
        HStack(spacing: 10) {
            // Pause / Resume
            Button {
                live.togglePause()
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: live.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 17, weight: .bold))
                    Text(live.isPaused ? "Seguir" : "Pausar")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                }
                .foregroundColor(live.isPaused ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.strainWarm)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill((live.isPaused ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.strainWarm).opacity(0.16))
                )
            }
            .buttonStyle(.plain)

            // Contextual middle action
            contextualCenterDockButton

            // Finish
            Button {
                AppHaptics.mediumImpact()
                showFinishSummarySheet = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 17, weight: .bold))
                    Text("Finalizar")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                }
                .foregroundColor(DetailSemanticColors.hrCoral)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill(DetailSemanticColors.hrCoral.opacity(0.16))
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .background(
            Rectangle()
                .fill(AiRedesignPalette.card)
                .overlay(alignment: .top) { Divider().background(AiRedesignPalette.cardBorder) }
                .ignoresSafeArea(edges: .bottom)
        )
    }

    @ViewBuilder
    private var contextualCenterDockButton: some View {
        if live.activity.supportsExerciseLogger {
            Button {
                AppHaptics.selection()
                showExerciseLoggerSheet = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "dumbbell.fill")
                        .font(.system(size: 16.5, weight: .bold))
                    Text("Ejercicios")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                }
                .foregroundColor(AiRedesignPalette.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)
        } else if live.gpsEnabled {
            Button {
                AppHaptics.selection()
                showFullMapSheet = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "map.fill")
                        .font(.system(size: 16.5, weight: .bold))
                    Text("Mapa")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                }
                .foregroundColor(AiRedesignPalette.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)
        } else if live.activity.supportsManualLaps {
            Button {
                live.markLap()
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 16.5, weight: .bold))
                    Text(live.activity.lapActionLabel)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .lineLimit(1)
                }
                .foregroundColor(AiRedesignPalette.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)
        } else {
            Button {
                AppHaptics.selection()
                showExerciseLoggerSheet = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "plus.rectangle.on.rectangle")
                        .font(.system(size: 16.5, weight: .bold))
                    Text("Ejercicios")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                }
                .foregroundColor(AiRedesignPalette.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Touch / Water Screen Lock Overlay

    private var screenLockOverlay: some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.22), lineWidth: 5)
                        .frame(width: 82, height: 82)
                    Circle()
                        .trim(from: 0, to: unlockProgress)
                        .stroke(DetailSemanticColors.sleepBlue, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 82, height: 82)
                    Image(systemName: "lock.fill")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(.white)
                }
                Text("Pantalla bloqueada")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text("Mantén pulsado para desbloquear")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.75))
            }
            .padding(28)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 1.0, pressing: { pressing in
                if pressing {
                    unlockHoldTask?.cancel()
                    withAnimation(.linear(duration: 1.0)) {
                        unlockProgress = 1.0
                    }
                    unlockHoldTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                        guard !Task.isCancelled else { return }
                        AppHaptics.success()
                        withAnimation(.easeInOut(duration: 0.2)) {
                            live.isScreenLocked = false
                            unlockProgress = 0.0
                        }
                    }
                } else {
                    unlockHoldTask?.cancel()
                    unlockHoldTask = nil
                    withAnimation(.easeOut(duration: 0.2)) {
                        unlockProgress = 0.0
                    }
                }
            }, perform: {})
        }
    }

    // MARK: - Formatting & Zone Colors

    private func zoneColor(_ z: Int) -> Color {
        switch z {
        case 0: return AiRedesignPalette.textSecondary
        case 1: return DetailSemanticColors.sleepBlue.opacity(0.85)
        case 2: return DetailSemanticColors.sleepBlue
        case 3: return DetailSemanticColors.recoveryGreen
        case 4: return DetailSemanticColors.strainWarm
        default: return DetailSemanticColors.hrCoral
        }
    }

    private func zoneName(_ z: Int) -> String {
        switch z {
        case 0: return "Reposo"
        case 1: return "Recuperación"
        case 2: return "Base aeróbica"
        case 3: return "Aeróbico"
        case 4: return "Umbral"
        default: return "Máximo"
        }
    }

    private func formatClockHMS(_ totalSec: Int) -> String {
        let s = max(totalSec, 0)
        let h = s / 3600
        let m = (s % 3600) / 60
        let rem = s % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, rem)
        }
        return String(format: "%02d:%02d", m, rem)
    }

    private func formatCompactMinSec(_ sec: Int) -> String {
        let s = max(sec, 0)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Live Tracking Map Canvas & Full-Screen Map Sheet

private struct LiveTrackingMapCanvas: View {
    let coordinates: [CLLocationCoordinate2D]
    let interactive: Bool
    var recenterTrigger: Int = 0

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var hasSetInitialCamera: Bool = false

    private func computedCameraPosition() -> MapCameraPosition {
        guard let last = coordinates.last else { return .userLocation(fallback: .automatic) }
        if coordinates.count <= 2 {
            return .region(MKCoordinateRegion(
                center: last,
                span: MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004)
            ))
        }
        let lats = coordinates.map(\.latitude)
        let lons = coordinates.map(\.longitude)
        let minLat = lats.min() ?? last.latitude
        let maxLat = lats.max() ?? last.latitude
        let minLon = lons.min() ?? last.longitude
        let maxLon = lons.max() ?? last.longitude
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2.0, longitude: (minLon + maxLon) / 2.0)
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.4, 0.0035),
            longitudeDelta: max((maxLon - minLon) * 1.4, 0.0035)
        )
        return .region(MKCoordinateRegion(center: center, span: span))
    }

    var body: some View {
        let modes: MapInteractionModes = interactive ? .all : []
        Map(position: $position, interactionModes: modes) {
            if coordinates.count >= 2 {
                MapPolyline(coordinates: coordinates)
                    .stroke(
                        Gradient(colors: [Color(hex: 0x38BDF8), Color(hex: 0x22C55E), Color(hex: 0xF5B942)]),
                        style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
                    )
            }
            if let start = coordinates.first {
                Annotation("", coordinate: start) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().strokeBorder(Color.black, lineWidth: 2))
                }
            }
            if let current = coordinates.last {
                Annotation("", coordinate: current) {
                    ZStack {
                        Circle()
                            .fill(DetailSemanticColors.recoveryGreen.opacity(0.32))
                            .frame(width: 22, height: 22)
                        Circle()
                            .fill(DetailSemanticColors.recoveryGreen)
                            .frame(width: 11, height: 11)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                    }
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
        .environment(\.colorScheme, .dark)
        .onAppear {
            position = computedCameraPosition()
            hasSetInitialCamera = !coordinates.isEmpty
        }
        .onChange(of: coordinates.count) { _, newCount in
            guard newCount > 0 else { return }
            if !interactive || !hasSetInitialCamera {
                position = computedCameraPosition()
                hasSetInitialCamera = true
            }
        }
        .onChange(of: recenterTrigger) { _, _ in
            withAnimation(.easeInOut(duration: 0.35)) {
                position = computedCameraPosition()
            }
        }
    }
}

private struct LiveGpsFullScreenMapSheet: View {
    var live: LiveWorkoutCoordinator
    let onClose: () -> Void
    @State private var recenterTrigger: Int = 0

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                LiveTrackingMapCanvas(
                    coordinates: live.gpsTracker.liveCoordinates,
                    interactive: true,
                    recenterTrigger: recenterTrigger
                )
                .ignoresSafeArea(edges: .bottom)

                TimelineView(.periodic(from: .now, by: 1.0)) { ctx in
                    let sec = live.activeElapsedSeconds(at: ctx.date)
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("DISTANCIA")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundColor(.white.opacity(0.65))
                            Text(String(format: "%.2f km", locale: AppFormatters.esLocale, live.effectiveDistanceKm))
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.white)
                        }
                        Spacer()
                        VStack(spacing: 2) {
                            Text(live.activity.speedMode == .speedKmh ? "VELOCIDAD" : "RITMO")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundColor(.white.opacity(0.65))
                            Text(live.activity.speedMode == .speedKmh
                                 ? "\(live.gpsTracker.formattedCurrentSpeedKmh()) km/h"
                                 : "\(live.gpsTracker.formattedAveragePacePerKm(activeSec: sec, overrideDistanceMeters: live.effectiveDistanceMeters)) /km")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(DetailSemanticColors.recoveryGreen)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("PULSO")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundColor(.white.opacity(0.65))
                            Text(live.latestHrBpm.map { "\($0) ppm" } ?? "--")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(DetailSemanticColors.hrCoral)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.black.opacity(0.84)))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
                    .padding(16)
                }
            }
            .navigationTitle(live.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        AppHaptics.selection()
                        recenterTrigger += 1
                    } label: {
                        Image(systemName: "location.fill")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose).fontWeight(.bold)
                }
            }
        }
    }
}

// MARK: - Post-Workout Finish & RPE Summary Sheet

private struct LiveWorkoutFinishSummarySheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onSaved: () -> Void
    let onDiscard: () -> Void
    let onContinue: () -> Void

    @State private var selectedRpe: Int = 7
    @State private var isSaving: Bool = false
    @State private var confirmDiscard: Bool = false

    private var live: LiveWorkoutCoordinator { store.liveWorkout }

    var body: some View {
        let _ = colorScheme
        let dark = (colorScheme == .dark)
        let activeSec = live.activeElapsedSeconds()
        let durMin = max(Int((Double(activeSec) / 60.0).rounded()), 1)
        let kcal = live.estimatedKcal()
        let strain = live.estimatedStrain()
        let exercises = live.mergedExercisesWithProController(store: store)
        let totalSets = exercises.reduce(0) { $0 + $1.sets.filter(\.completed).count }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 10) {
                                Image(systemName: live.activity.sfSymbol)
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(DetailSemanticColors.recoveryGreen)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(live.displayTitle)
                                        .font(.system(size: 17, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("\(durMin) min · \(live.activeSourceLabel)")
                                        .font(ImprovingFont.caption(12.5))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }
                                Spacer()
                            }

                            HStack(spacing: 10) {
                                summaryStatPill(title: "ESFUERZO", value: String(format: "%.1f", locale: AppFormatters.esLocale, strain.strain21), accent: DetailSemanticColors.strainWarm)
                                summaryStatPill(title: "CALORÍAS", value: "\(kcal) kcal", accent: DetailSemanticColors.hrCoral)
                                if live.averageHrBpm > 0 {
                                    summaryStatPill(title: "FC MEDIA", value: "\(live.averageHrBpm) ppm", accent: DetailSemanticColors.recoveryGreen)
                                }
                            }

                            if live.effectiveDistanceMeters >= 25 {
                                HStack(spacing: 8) {
                                    Label(String(format: "%.2f km", locale: AppFormatters.esLocale, live.effectiveDistanceKm), systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                                    if live.gpsTracker.elevationGainMeters >= 2 {
                                        Text("· +\(Int(live.gpsTracker.elevationGainMeters.rounded())) m")
                                    }
                                    if live.activity.isPoolSwim && live.effectiveSwimLaps > 0 {
                                        Text("· \(live.effectiveSwimLaps) largos")
                                    }
                                }
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            }

                            if totalSets > 0 {
                                Label("\(exercises.count) ejercicios · \(totalSets) series registradas", systemImage: "dumbbell.fill")
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(DetailSemanticColors.strainWarm)
                            }
                        }
                        .padding(16)
                    }

                    // RPE Selector (1-10)
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("ESFUERZO PERCIBIDO (RPE)")
                                    .font(ImprovingFont.microLabel(10.5))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Spacer()
                                Text("\(selectedRpe) / 10 · \(rpeDescription(selectedRpe))")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundColor(selectedRpe >= 8 ? DetailSemanticColors.hrCoral : DetailSemanticColors.strainWarm)
                            }

                            HStack(spacing: 5) {
                                ForEach(1...10, id: \.self) { val in
                                    let sel = (val == selectedRpe)
                                    Button("\(val)") {
                                        AppHaptics.selection()
                                        selectedRpe = val
                                    }
                                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(sel ? .black : AiRedesignPalette.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(sel ? DetailSemanticColors.strainWarm : AiRedesignPalette.nestedTile)
                                    )
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(16)
                    }

                    Button {
                        guard !isSaving else { return }
                        isSaving = true
                        Task { @MainActor in
                            _ = await live.finishWorkout(rpe: selectedRpe, store: store)
                            isSaving = false
                            onSaved()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving { ProgressView().tint(dark ? .black : .white) }
                            Text(isSaving ? "Guardando entrenamiento…" : "Guardar entrenamiento")
                                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(dark ? Color(hex: 0x05140A) : .white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(
                            AiLiquidPrimaryPill(tint: dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x2F6B43))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving)

                    Button(role: .destructive) {
                        confirmDiscard = true
                    } label: {
                        Text("Descartar sesión")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(DetailSemanticColors.hrCoral)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving)
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Finalizar entrenamiento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Volver", action: onContinue)
                }
            }
            .alert("¿Descartar este entrenamiento?", isPresented: $confirmDiscard) {
                Button("Descartar", role: .destructive, action: onDiscard)
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("No se guardará en tu historial ni en Apple Salud.")
            }
        }
    }

    private func summaryStatPill(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textMuted)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
    }

    private func rpeDescription(_ val: Int) -> String {
        switch val {
        case 1...3: return "Suave"
        case 4...5: return "Moderado"
        case 6...7: return "Exigente"
        case 8...9: return "Muy duro"
        default: return "Máximo"
        }
    }
}
