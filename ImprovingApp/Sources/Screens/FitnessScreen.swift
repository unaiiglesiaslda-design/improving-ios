import SwiftUI

struct FitnessScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onNavigate: (OverlayRoute) -> Void
    let onOpenTrainingLoad: (TrainingLoadTab) -> Void
    let onOpenCardioMetric: (CardioMetricRoute) -> Void
    var onOpenWorkout: ((EffortEventItem) -> Void)? = nil

    @State private var showWorkoutLoggerSheet: Bool = false
    @State private var showRoutinesLibrarySheet: Bool = false
    @State private var showPinEditorSheet: Bool = false
    @State private var activeRoutineToRun: WorkoutRoutineTemplate? = nil
    @State private var showCardioZoneCoachSheet: Bool = false
    @State private var showVagalResonanceSheet: Bool = false
    @State private var showOrthostaticTestSheet: Bool = false
    @State private var calendarDayToken: Int = 0

    private func formatHMS(_ totalMinutes: Int) -> String {
        let h = totalMinutes / 60
        let m = totalMinutes % 60
        return String(format: "%d:%02d:00", h, m)
    }

    private func formatZoneDuration(_ mins: Int) -> String {
        if mins >= 60 {
            return "\(mins / 60) h \(mins % 60) min"
        }
        return "\(mins) min"
    }

    private func loadStateSemanticColor(_ state: TrainingLoadState, fallback: Color) -> Color {
        switch state {
        case .productive, .maintaining, .peaking: return fallback
        case .detraining: return DetailSemanticColors.sleepBlue
        case .overtraining, .fatigued: return DetailSemanticColors.hrCoral
        case .calibrating: return AiRedesignPalette.textSecondary
        }
    }

    private func combinedLoadBadge(cardio: TrainingLoadAnalysis, muscular: TrainingLoadAnalysis) -> (text: String, color: Color) {
        guard cardio.hasAnyData || muscular.hasAnyData else {
            return ("Calibrando", AiRedesignPalette.textMuted)
        }
        if cardio.currentState == .overtraining || muscular.currentState == .overtraining ||
            cardio.currentState == .fatigued || muscular.currentState == .fatigued {
            return ("Alta carga", DetailSemanticColors.hrCoral)
        }
        if cardio.currentState == .productive || muscular.currentState == .productive ||
            cardio.currentState == .peaking || muscular.currentState == .peaking {
            return ("Productiva", DetailSemanticColors.recoveryGreen)
        }
        if cardio.currentState == .maintaining || muscular.currentState == .maintaining {
            return ("Equilibrada", DetailSemanticColors.recoveryGreen)
        }
        return ("Recuperación", DetailSemanticColors.sleepBlue)
    }

    var body: some View {
        let _ = colorScheme
        let _ = calendarDayToken
        let earliestPastDays = store.earliestAvailablePastDays

        // 1. Real 30-day cumulative workout totals & series for crisp mini sparklines
        let last60 = store.trailingCalendarSummaries(days: 62)
        let cur31 = Array(last60.suffix(31))

        var cumDurSeries: [Double] = []
        var cumKcalSeries: [Double] = []
        var runningDur = 0
        var runningKcal = 0
        for item in cur31 {
            let wks = item.summary?.workouts ?? []
            runningDur += wks.reduce(0) { $0 + $1.durationMin }
            runningKcal += wks.reduce(0) { $0 + $1.kcal }
            cumDurSeries.append(Double(runningDur))
            cumKcalSeries.append(Double(runningKcal))
        }
        let totalDurMin30 = runningDur
        let totalKcal30 = runningKcal

        // 2. Real EWMA Cardio & Muscular Training Load
        let cardioLoad = store.trainingLoadAnalysis(tab: .cardio, spanDays: 31, windowPageOffset: 0)
        let muscularLoad = store.trainingLoadAnalysis(tab: .muscular, spanDays: 31, windowPageOffset: 0)
        let loadBadge = combinedLoadBadge(cardio: cardioLoad, muscular: muscularLoad)

        // 3. VO₂ máx. & HRR with age/sex standardized evaluations & real 30-day sparkline points
        let vo2Record = store.latestVo2MaxRecord
        let vo2Eval = vo2Record.map { WhoopPhysiologyEngine.standardizeVo2Max($0.value, profile: store.userProfile) }
        let vo2Points30: [Double] = cur31.compactMap { $0.summary?.vo2MaxMlKgMin }

        let hrrRecord = store.latestHrRecoveryRecord
        let hrrEval = hrrRecord.map { WhoopPhysiologyEngine.standardizeHrRecovery($0.value, profile: store.userProfile) }
        let hrrPoints30: [Double] = cur31.compactMap { item in
            (item.summary?.workouts ?? []).compactMap(\.hrRecovery1MinBpm).last
        }

        // 4. 30-day Cardio Focus & 6-Zone HR Totals (Z0..Z5)
        let z0Sum = cur31.reduce(0) { $0 + ($1.summary?.hrZone0Minutes ?? 0) }
        let z15Sums: [Int] = (0..<5).map { zIdx in
            cur31.reduce(0) { acc, item in
                let arr = item.summary?.hrZoneMinutes ?? []
                return acc + (zIdx < arr.count ? arr[zIdx] : 0)
            }
        }
        let zones6 = [z0Sum] + z15Sums
        let totalZoneMin30 = zones6.reduce(0, +)
        let topZoneIdx = zones6.enumerated().max(by: { $0.element < $1.element })?.offset ?? 0
        let lowAeroMin = zones6[0] + zones6[1] + zones6[2]
        let highAeroMin = zones6[3] + zones6[4]
        let lowAeroPct = totalZoneMin30 > 0 ? Int((Double(lowAeroMin) / Double(totalZoneMin30) * 100.0).rounded()) : 0
        let highAeroPct = totalZoneMin30 > 0 ? Int((Double(highAeroMin) / Double(totalZoneMin30) * 100.0).rounded()) : 0
        let anaeroPct = totalZoneMin30 > 0 ? max(0, 100 - lowAeroPct - highAeroPct) : 0
        let dominantFocusTitle: String = {
            if totalZoneMin30 == 0 { return "Sin datos" }
            if lowAeroPct >= highAeroPct && lowAeroPct >= anaeroPct { return "Aeróbico bajo" }
            if highAeroPct >= anaeroPct { return "Aeróbico alto" }
            return "Anaeróbico"
        }()
        let dominantFocusPct = max(lowAeroPct, max(highAeroPct, anaeroPct))

        // 5. Real 30-day Strength Totals & cumulative sparkline series
        let allSetsByDay = store.completedStrengthLogsByDate
        var cumSetsSeries: [Double] = []
        var cumVolSeries: [Double] = []
        var runningSets = 0
        var runningVol = 0.0
        for item in cur31 {
            let loggedSets = allSetsByDay[item.iso]?.count ?? 0
            let wkSets = (item.summary?.workouts ?? []).compactMap(\.totalSets).reduce(0, +)
            runningSets += max(loggedSets, wkSets)

            let loggedVol = (allSetsByDay[item.iso] ?? []).reduce(0.0) { $0 + Double($1.reps) * $1.weightKg }
            let wkVol = (item.summary?.workouts ?? []).compactMap(\.totalVolumeKg).reduce(0, +)
            runningVol += max(loggedVol, wkVol)

            cumSetsSeries.append(Double(runningSets))
            cumVolSeries.append(runningVol)
        }
        let totalSets30 = runningSets
        let totalVolKg30 = Int(runningVol.rounded())

        let muscleSnaps = store.muscleGroupSnapshots()
        let recoveredMusclesCount = muscleSnaps.filter { $0.state == .recovered }.count
        let fatiguedMuscles = muscleSnaps.filter { $0.state == .fatigued || $0.state == .exhausted }
        let fatiguedMusclesCount = fatiguedMuscles.count

        let pinnedRoutines = store.workoutRoutines.filter(\.isPinned)

        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 1. Centered Glossy Top Bar + 7-Day Activity Category Strip (Mockups 7 & 8)
                FitnessDayHeaderStrip(
                    store: store,
                    earliestPastDays: earliestPastDays,
                    onShowWorkoutLogger: { showWorkoutLoggerSheet = true },
                    onShowRoutinesLibrary: { showRoutinesLibrarySheet = true },
                    onOpenMuscleGroups: { onOpenCardioMetric(.muscleGroups) }
                )

                Group {
                    LiveWorkoutFloatingBanner(store: store) {
                        store.openLiveWorkout()
                    }

                    // 2. 4-Card Glossy Quick Action Row (Fuerza · Cardio · Rutinas · Manual)
                    quickActionsRow()

                    // 3. 3-Card Glossy BioLab Bar (Zonas FC · Vagal · SNC)
                    FitnessWhoopBioLabBar(
                        bio: store.liveBiofeedback,
                        onOpenCardioCoach: {
                            AppHaptics.lightImpact()
                            showCardioZoneCoachSheet = true
                        },
                        onOpenVagal: {
                            AppHaptics.lightImpact()
                            showVagalResonanceSheet = true
                        },
                        onOpenOrthostatic: {
                            AppHaptics.lightImpact()
                            showOrthostaticTestSheet = true
                        }
                    )

                    // 4. Inline Live AI Fitness Performance / Coaching Card
                    DetailInlineAiCoachingCard(
                        section: .fitness,
                        store: store,
                        accentTint: AiRedesignPalette.primaryAccent,
                        accentSoftBg: AiRedesignPalette.bluePillBg
                    )

                    // 5. Dedicated Activity Card (`Actividad · <fecha>` + kcal badge + `+`)
                    activitySessionsCard()

                    // 6. Dedicated Glossy `Rutinas` Card (`Editar anclas` + `Ver todo >`)
                    routinesCard(pinnedRoutines: pinnedRoutines)

                    // 7. Stacked Full-Width `Carga de entrenamiento` Glossy Sliders (Cardio + Muscular)
                    trainingLoadCard(cardioLoad: cardioLoad, muscularLoad: muscularLoad, badge: loadBadge)

                    // 8. Unified 2x3 `Rendimiento cardiovascular` Glossy Grid with Live Sparklines & Zone Bars
                    cardioOverviewGridCard(
                        totalDurMin30: totalDurMin30,
                        totalKcal30: totalKcal30,
                        cumDurSeries: cumDurSeries,
                        cumKcalSeries: cumKcalSeries,
                        vo2Record: vo2Record,
                        vo2Eval: vo2Eval,
                        vo2Points30: vo2Points30,
                        hrrRecord: hrrRecord,
                        hrrEval: hrrEval,
                        hrrPoints30: hrrPoints30,
                        zones6: zones6,
                        totalZoneMin30: totalZoneMin30,
                        lowAeroPct: lowAeroPct,
                        highAeroPct: highAeroPct,
                        anaeroPct: anaeroPct,
                        dominantFocusPct: dominantFocusPct,
                        dominantFocusTitle: dominantFocusTitle,
                        topZoneIdx: topZoneIdx,
                        topZoneMinutes: zones6[topZoneIdx]
                    )

                    // 9. Unified `Fuerza muscular` Glossy Card with Series/Volume Sparklines + Dual Muscle Map
                    strengthSummaryCard(
                        totalSets30: totalSets30,
                        totalVolKg30: totalVolKg30,
                        cumSetsSeries: cumSetsSeries,
                        cumVolSeries: cumVolSeries,
                        recoveredCount: recoveredMusclesCount,
                        fatiguedCount: fatiguedMusclesCount,
                        muscleSnaps: muscleSnaps
                    )
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 155)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            calendarDayToken += 1
        }
        .sheet(isPresented: $showWorkoutLoggerSheet) {
            StrengthSessionLoggerSheet(store: store, routine: nil) {
                showWorkoutLoggerSheet = false
            }
        }
        .sheet(item: $activeRoutineToRun) { r in
            StrengthSessionLoggerSheet(store: store, routine: r) {
                activeRoutineToRun = nil
            }
        }
        .sheet(isPresented: $showRoutinesLibrarySheet) {
            RoutinesLibrarySheet(store: store, onStartRoutine: { r in
                showRoutinesLibrarySheet = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    activeRoutineToRun = r
                }
            }, onClose: { showRoutinesLibrarySheet = false })
        }
        .sheet(isPresented: $showPinEditorSheet) {
            RoutinePinsEditorSheet(store: store) { showPinEditorSheet = false }
        }
        .sheet(isPresented: $showCardioZoneCoachSheet) {
            CardioZoneHapticCoachSheet(store: store, bio: store.liveBiofeedback, telemetry: store.liveBleTelemetry)
        }
        .sheet(isPresented: $showVagalResonanceSheet) {
            VagalResonanceBiofeedbackSheet(store: store, bio: store.liveBiofeedback, telemetry: store.liveBleTelemetry)
        }
        .sheet(isPresented: $showOrthostaticTestSheet) {
            OrthostaticTestSheet(store: store, bio: store.liveBiofeedback, telemetry: store.liveBleTelemetry)
        }
    }

    @ViewBuilder
    private func quickActionsRow() -> some View {
        HStack(spacing: 8) {
            quickActionTile(
                icon: "dumbbell.fill",
                title: "Fuerza",
                tint: DetailSemanticColors.recoveryGreen
            ) {
                AppHaptics.lightImpact()
                store.openLiveWorkout()
            }

            quickActionTile(
                icon: "figure.run",
                title: "Cardio",
                tint: DetailSemanticColors.sleepBlue
            ) {
                AppHaptics.lightImpact()
                store.openHelioLiveWorkout()
            }

            quickActionTile(
                icon: "list.bullet.rectangle",
                title: "Rutinas",
                tint: AiRedesignPalette.textPrimary
            ) {
                AppHaptics.selection()
                showRoutinesLibrarySheet = true
            }

            quickActionTile(
                icon: "plus.circle",
                title: "Manual",
                tint: DetailSemanticColors.strainWarm
            ) {
                AppHaptics.selection()
                showWorkoutLoggerSheet = true
            }
        }
    }

    private func quickActionTile(
        icon: String,
        title: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            AiSurfaceCard(cornerRadius: 16) {
                VStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(tint)
                    Text(title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 5. Dedicated `Actividad · <fecha>` Glossy Card

    @ViewBuilder
    private func activitySessionsCard() -> some View {
        let dayLabel: String = {
            if store.dayOffset == 0 {
                return AppFormatters.weekdayDayMonthEs.string(from: store.selectedDate).replacingOccurrences(of: ".", with: "").capitalized
            }
            return store.dateLabel
        }()

        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Actividad · \(dayLabel)")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer(minLength: 4)

                    if let kcal = store.currentDaySummary?.activeKcal, kcal > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(DetailSemanticColors.strainWarm)
                            Text("\(kcal) kcal")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.amberPillFg)
                        }
                        .padding(.horizontal, 9.5)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(AiRedesignPalette.amberPillBg))
                        .overlay(Capsule().strokeBorder(AiRedesignPalette.amberPillFg.opacity(0.22), lineWidth: 0.7))
                    }

                    AiCircleIconButton(
                        systemName: "plus",
                        size: 32,
                        iconSize: 13,
                        foreground: AiRedesignPalette.textPrimary,
                        action: {
                            AppHaptics.selection()
                            showWorkoutLoggerSheet = true
                        }
                    )
                }

                if !store.workoutsToday.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(store.workoutsToday) { w in
                            let st = WorkoutSportStyle.resolve(title: w.title, category: w.categoryLabel)
                            let metaParts: [String] = [
                                "Carga \(w.strainPct) %",
                                w.kcal > 0 ? "\(w.kcal) kcal" : nil
                            ].compactMap { $0 }
                            Button {
                                AppHaptics.selection()
                                if let onOpenWorkout {
                                    onOpenWorkout(w)
                                } else {
                                    onOpenCardioMetric(.activitiesDuration)
                                }
                            } label: {
                                AiGlassInsetTile(cornerRadius: 16) {
                                    HStack(spacing: 12) {
                                        AiGlassIconBadge(systemName: st.icon, tint: st.fg, size: 40, iconSize: 15.5)
                                        VStack(alignment: .leading, spacing: 2.5) {
                                            Text(w.timeRange)
                                                .font(ImprovingFont.caption(11.5))
                                                .monospacedDigit()
                                                .foregroundColor(AiRedesignPalette.textMuted)
                                            Text(w.title)
                                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                                .foregroundColor(AiRedesignPalette.textPrimary)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                            Text(metaParts.joined(separator: " · "))
                                                .font(ImprovingFont.caption(12))
                                                .monospacedDigit()
                                                .foregroundColor(AiRedesignPalette.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 4)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(AiRedesignPalette.textMuted)
                                    }
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 12)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    AiGlassInsetTile(cornerRadius: 16) {
                        HStack(spacing: 12) {
                            AiGlassIconBadge(systemName: "moon.zzz.fill", tint: AiRedesignPalette.textSecondary, size: 38, iconSize: 15)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Día de descanso")
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text("Sin sesiones registradas este día")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 12)
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: - 6. Dedicated `Rutinas` Glossy Card

    @ViewBuilder
    private func routinesCard(pinnedRoutines: [WorkoutRoutineTemplate]) -> some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("Rutinas")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    AiCircleIconButton(
                        systemName: "ellipsis",
                        size: 32,
                        iconSize: 13,
                        foreground: AiRedesignPalette.textPrimary,
                        action: {
                            AppHaptics.selection()
                            showPinEditorSheet = true
                        }
                    )
                    AiCircleIconButton(
                        systemName: "plus",
                        size: 32,
                        iconSize: 13,
                        foreground: AiRedesignPalette.textPrimary,
                        action: {
                            AppHaptics.selection()
                            showRoutinesLibrarySheet = true
                        }
                    )
                }

                if !pinnedRoutines.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(pinnedRoutines.prefix(4)) { r in
                                Button {
                                    AppHaptics.selection()
                                    activeRoutineToRun = r
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                                        Text(r.name)
                                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(AiLiquidGlassCapsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        AppHaptics.selection()
                        showPinEditorSheet = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "pencil")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Editar anclas")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(AiRedesignPalette.nestedTile.opacity(0.65))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(
                                    AiRedesignPalette.textMuted.opacity(0.38),
                                    style: StrokeStyle(lineWidth: 1.0, dash: [4, 3])
                                )
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        AppHaptics.selection()
                        showRoutinesLibrarySheet = true
                    } label: {
                        AiGlassInsetTile(cornerRadius: 15) {
                            HStack(spacing: 5) {
                                Text("Ver todo")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
    }

    // MARK: - 7. Full-Width Stacked Glossy `Carga de entrenamiento` Sliders

    @ViewBuilder
    private func trainingLoadCard(
        cardioLoad: TrainingLoadAnalysis,
        muscularLoad: TrainingLoadAnalysis,
        badge: (text: String, color: Color)
    ) -> some View {
        let badgeBg: Color = badge.color == DetailSemanticColors.hrCoral
            ? AiRedesignPalette.coralPillBg
            : (badge.color == DetailSemanticColors.sleepBlue ? AiRedesignPalette.bluePillBg : AiRedesignPalette.emeraldPillBg)

        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    Text("Carga de entrenamiento")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Text(badge.text)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundColor(badge.color)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(badgeBg))
                        .overlay(Capsule().strokeBorder(badge.color.opacity(0.24), lineWidth: 0.7))
                }

                VStack(spacing: 10) {
                    fullWidthTrainingLoadSliderTile(
                        title: "Cardio",
                        analysis: cardioLoad,
                        baseAccent: DetailSemanticColors.recoveryGreen
                    ) {
                        AppHaptics.selection()
                        onOpenTrainingLoad(.cardio)
                    }
                    fullWidthTrainingLoadSliderTile(
                        title: "Muscular",
                        analysis: muscularLoad,
                        baseAccent: DetailSemanticColors.recoveryGreen
                    ) {
                        AppHaptics.selection()
                        onOpenTrainingLoad(.muscular)
                    }
                }
            }
            .padding(16)
        }
    }

    private func fullWidthTrainingLoadSliderTile(
        title: String,
        analysis: TrainingLoadAnalysis,
        baseAccent: Color,
        action: @escaping () -> Void
    ) -> some View {
        let accent = loadStateSemanticColor(analysis.currentState, fallback: baseAccent)
        let gaugeMax = max(analysis.gaugeMax, 1)
        let curFrac = analysis.hasAnyData
            ? min(max(Double(analysis.currentLoad) / Double(gaugeMax), 0.03), 0.97)
            : 0.0
        let optLoFrac = min(max(Double(analysis.optimalLow) / Double(gaugeMax), 0.0), 0.92)
        let optHiFrac = min(max(Double(analysis.optimalHigh) / Double(gaugeMax), optLoFrac + 0.05), 1.0)
        let dark = AiRedesignPalette.isDark

        return Button(action: action) {
            AiGlassInsetTile(cornerRadius: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 8) {
                        Text(title)
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)

                        Text(analysis.hasAnyData ? analysis.currentState.rawValue : "Calibrando")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(accent)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(accent.opacity(dark ? 0.18 : 0.14)))
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        HStack(spacing: 3) {
                            Text(analysis.hasAnyData ? "\(analysis.currentLoad)" : "--")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("/ \(gaugeMax)")
                                .font(ImprovingFont.caption(12.5))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.textMuted)
                                .padding(.leading, 2)
                        }
                    }

                    // Glossy Liquid Slider with Optimal Band & 3D Refractive Thumb
                    GeometryReader { geo in
                        let w = max(geo.size.width, 1)
                        let fillW = max(w * CGFloat(curFrac), 8)
                        let optX = w * CGFloat(optLoFrac)
                        let optW = max(w * CGFloat(optHiFrac - optLoFrac), 10)
                        let thumbX = max(8, min(w - 8, w * CGFloat(curFrac)))

                        ZStack(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(AiRedesignPalette.trackFill)
                                .frame(height: 7.5)
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(Color.white.opacity(dark ? 0.06 : 0.45), lineWidth: 0.6)
                                )

                            // Optimal zone translucent band
                            Capsule(style: .continuous)
                                .fill(accent.opacity(dark ? 0.28 : 0.22))
                                .frame(width: optW, height: 7.5)
                                .offset(x: optX)

                            // Luminous active liquid fill
                            if analysis.hasAnyData && curFrac > 0 {
                                ZStack(alignment: .top) {
                                    Capsule(style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [accent.opacity(0.84), accent],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                    Capsule(style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [Color.white.opacity(dark ? 0.42 : 0.50), Color.clear],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .frame(height: 2.8)
                                        .padding(.horizontal, 1.5)
                                        .padding(.top, 0.5)
                                }
                                .frame(width: fillW, height: 7.5)
                                .shadow(color: accent.opacity(dark ? 0.50 : 0.24), radius: 5, y: 0)

                                AiLiquidThumb(tint: accent, size: 15.5)
                                    .position(x: thumbX, y: 8)
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(height: 16)

                    HStack {
                        Text("0")
                            .font(ImprovingFont.caption(11))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Spacer()
                        Text(analysis.hasAnyData ? "Óptimo: \(analysis.optimalLow)–\(analysis.optimalHigh)" : "Calibrando zona óptima")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(accent)
                        Spacer()
                        Text("\(gaugeMax)")
                            .font(ImprovingFont.caption(11))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 8. Unified 2x3 `Rendimiento cardiovascular` Glossy Grid with Real Sparklines & Mini Charts

    @ViewBuilder
    private func cardioOverviewGridCard(
        totalDurMin30: Int,
        totalKcal30: Int,
        cumDurSeries: [Double],
        cumKcalSeries: [Double],
        vo2Record: (value: Double, dateIso: String)?,
        vo2Eval: StandardizedBandEvaluation?,
        vo2Points30: [Double],
        hrrRecord: (value: Double, dateIso: String)?,
        hrrEval: StandardizedBandEvaluation?,
        hrrPoints30: [Double],
        zones6: [Int],
        totalZoneMin30: Int,
        lowAeroPct: Int,
        highAeroPct: Int,
        anaeroPct: Int,
        dominantFocusPct: Int,
        dominantFocusTitle: String,
        topZoneIdx: Int,
        topZoneMinutes: Int
    ) -> some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Rendimiento cardiovascular")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        onOpenCardioMetric(.activitiesDuration)
                    } label: {
                        Text("Ver todo")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                    }
                    .buttonStyle(.plain)
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10)
                    ],
                    spacing: 10
                ) {
                    // 1. Duración activa
                    fitnessMiniChartTile(
                        title: "Duración activa",
                        value: totalDurMin30 > 0 ? formatHMS(totalDurMin30) : "--",
                        subtitle: "Todas las actividades",
                        subtitleColor: AiRedesignPalette.textSecondary
                    ) {
                        FitnessCumulativeSparkline(values: cumDurSeries, lineColor: DetailSemanticColors.sleepBlue, hollowEndDot: false)
                            .frame(height: 26)
                    } action: { onOpenCardioMetric(.activitiesDuration) }

                    // 2. Energía activa
                    fitnessMiniChartTile(
                        title: "Energía activa",
                        value: totalKcal30 > 0 ? "\(totalKcal30) kcal" : "--",
                        subtitle: "Todas las actividades",
                        subtitleColor: AiRedesignPalette.textSecondary
                    ) {
                        FitnessCumulativeSparkline(values: cumKcalSeries, lineColor: DetailSemanticColors.sleepBlue, hollowEndDot: false)
                            .frame(height: 26)
                    } action: { onOpenCardioMetric(.activitiesEnergy) }

                    // 3. VO2 máx.
                    let vo2Color = vo2Eval?.activeColor ?? DetailSemanticColors.recoveryGreen
                    fitnessMiniChartTile(
                        title: "VO2 máx.",
                        value: vo2Record.map { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0.value) } ?? "--",
                        subtitle: vo2Eval?.categoryTitle ?? "Sin datos",
                        subtitleColor: vo2Eval != nil ? vo2Color : AiRedesignPalette.textMuted
                    ) {
                        FitnessCumulativeSparkline(
                            values: vo2Points30.isEmpty ? (vo2Record.map { [$0.value] } ?? []) : vo2Points30,
                            lineColor: vo2Color,
                            hollowEndDot: true
                        )
                        .frame(height: 26)
                    } action: { onOpenCardioMetric(.vo2Max) }

                    // 4. Recuperación FC
                    let hrrColor = hrrEval?.activeColor ?? DetailSemanticColors.strainWarm
                    fitnessMiniChartTile(
                        title: "Recuperación FC",
                        value: hrrRecord.map { "\(Int($0.value.rounded())) ppm" } ?? "--",
                        subtitle: hrrEval?.categoryTitle ?? "Sin datos",
                        subtitleColor: hrrEval != nil ? hrrColor : AiRedesignPalette.textMuted
                    ) {
                        FitnessCumulativeSparkline(
                            values: hrrPoints30.isEmpty ? (hrrRecord.map { [$0.value] } ?? []) : hrrPoints30,
                            lineColor: hrrColor,
                            hollowEndDot: true
                        )
                        .frame(height: 26)
                    } action: { onOpenCardioMetric(.hrRecovery) }

                    // 5. Foco cardiovascular (3 stacked mini liquid bars)
                    fitnessMiniChartTile(
                        title: "Foco cardiovascular",
                        value: totalZoneMin30 > 0 ? "\(dominantFocusPct) %" : "--",
                        subtitle: dominantFocusTitle,
                        subtitleColor: totalZoneMin30 > 0 ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textMuted
                    ) {
                        VStack(spacing: 4) {
                            AiLiquidProgressBar(fraction: Double(lowAeroPct) / 100.0, tint: DetailSemanticColors.recoveryGreen, height: 5)
                            AiLiquidProgressBar(fraction: Double(highAeroPct) / 100.0, tint: DetailSemanticColors.strainWarm, height: 5)
                            AiLiquidProgressBar(fraction: Double(anaeroPct) / 100.0, tint: DetailSemanticColors.hrCoral, height: 5)
                        }
                        .frame(height: 26, alignment: .bottom)
                    } action: { onOpenCardioMetric(.cardioFocus) }

                    // 6. Zonas de frecuencia (6 mini vertical rounded bars Z0..Z5)
                    fitnessMiniChartTile(
                        title: "Zonas de frecuencia",
                        value: totalZoneMin30 > 0 ? "Zona \(topZoneIdx)" : "--",
                        subtitle: totalZoneMin30 > 0 ? formatZoneDuration(topZoneMinutes) : "Sin datos",
                        subtitleColor: totalZoneMin30 > 0 ? DetailSemanticColors.sleepBlue : AiRedesignPalette.textMuted
                    ) {
                        FitnessMiniZoneBars(zones6: zones6)
                            .frame(height: 26)
                    } action: { onOpenCardioMetric(.hrZones) }
                }
            }
            .padding(16)
        }
    }

    private func fitnessMiniChartTile<Chart: View>(
        title: String,
        value: String,
        subtitle: String,
        subtitleColor: Color,
        @ViewBuilder chart: () -> Chart,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            AiGlassInsetTile(cornerRadius: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top, spacing: 4) {
                        Text(title)
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 2)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textMuted)
                            .padding(.top, 2)
                    }

                    Text(value)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(value == "--" ? AiRedesignPalette.textMuted : AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)

                    Text(subtitle)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundColor(subtitleColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)

                    Spacer(minLength: 4)

                    chart()
                }
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 9. Unified `Fuerza muscular` Glossy Card

    @ViewBuilder
    private func strengthSummaryCard(
        totalSets30: Int,
        totalVolKg30: Int,
        cumSetsSeries: [Double],
        cumVolSeries: [Double],
        recoveredCount: Int,
        fatiguedCount: Int,
        muscleSnaps: [MuscleGroupSnapshot]
    ) -> some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Fuerza muscular")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        showWorkoutLoggerSheet = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .bold))
                            Text("Registrar")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 10) {
                    fitnessMiniChartTile(
                        title: "Total series",
                        value: "\(totalSets30)",
                        subtitle: "Todos los músculos",
                        subtitleColor: AiRedesignPalette.textSecondary
                    ) {
                        FitnessCumulativeSparkline(values: cumSetsSeries, lineColor: DetailSemanticColors.hrCoral, hollowEndDot: false)
                            .frame(height: 24)
                    } action: { onOpenCardioMetric(.strengthSets) }

                    fitnessMiniChartTile(
                        title: "Volumen total",
                        value: "\(totalVolKg30) kg",
                        subtitle: "Todos los músculos",
                        subtitleColor: AiRedesignPalette.textSecondary
                    ) {
                        FitnessCumulativeSparkline(values: cumVolSeries, lineColor: DetailSemanticColors.hrCoral, hollowEndDot: false)
                            .frame(height: 24)
                    } action: { onOpenCardioMetric(.strengthVolume) }
                }

                // Grupos musculares anatomical freshness glossy tile
                Button {
                    AppHaptics.selection()
                    onOpenCardioMetric(.muscleGroups)
                } label: {
                    AiGlassInsetTile(cornerRadius: 16) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 5) {
                                    Text("Grupos musculares")
                                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                }

                                Text("Frescura y carga muscular")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)

                                HStack(spacing: 6) {
                                    Text("\(recoveredCount) listos")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))

                                    if fatiguedCount > 0 {
                                        Text("\(fatiguedCount) fatigados")
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.amberPillFg)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(Capsule().fill(AiRedesignPalette.amberPillBg))
                                    }
                                }
                            }

                            Spacer(minLength: 4)

                            AnatomicalMuscleMapCanvas(
                                snapshots: muscleSnaps,
                                filterState: nil,
                                compact: true
                            )
                            .frame(width: 82, height: 78)
                        }
                        .padding(13)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
    }
}

/// Crisp mini line sparkline for Fitness 2x3 Cardio & Strength tiles (Mockups 7 & 8).
private struct FitnessCumulativeSparkline: View {
    let values: [Double]
    let lineColor: Color
    var hollowEndDot: Bool = false

    var body: some View {
        Canvas { ctx, sz in
            guard !values.isEmpty else { return }
            let w = max(sz.width, 1)
            let h = max(sz.height, 1)
            let padX: CGFloat = 4
            let padY: CGFloat = 4
            let plotW = max(w - padX * 2, 1)
            let plotH = max(h - padY * 2, 1)

            if values.count == 1 {
                let p = CGPoint(x: w - padX - 4, y: h * 0.5)
                if hollowEndDot {
                    ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(lineColor), lineWidth: 1.8)
                } else {
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3.2, y: p.y - 3.2, width: 6.4, height: 6.4)), with: .color(lineColor))
                }
                return
            }

            let lo = values.min() ?? 0
            let hi = max(values.max() ?? 1, lo + 0.001)
            let span = hi - lo
            let stepX = plotW / CGFloat(max(values.count - 1, 1))
            let coords: [CGPoint] = values.enumerated().map { idx, v in
                let x = padX + CGFloat(idx) * stepX
                let norm = CGFloat((v - lo) / span)
                let y = (h - padY) - norm * plotH
                return CGPoint(x: x, y: y)
            }

            var path = Path()
            path.move(to: coords[0])
            for p in coords.dropFirst() { path.addLine(to: p) }
            ctx.stroke(
                path,
                with: .color(lineColor),
                style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)
            )

            if let last = coords.last {
                let r: CGFloat = 3.2
                if hollowEndDot {
                    ctx.fill(Path(ellipseIn: CGRect(x: last.x - r, y: last.y - r, width: r * 2, height: r * 2)), with: .color(AiRedesignPalette.nestedTile))
                    ctx.stroke(Path(ellipseIn: CGRect(x: last.x - r, y: last.y - r, width: r * 2, height: r * 2)), with: .color(lineColor), lineWidth: 1.8)
                } else {
                    ctx.fill(Path(ellipseIn: CGRect(x: last.x - r, y: last.y - r, width: r * 2, height: r * 2)), with: .color(lineColor))
                }
            }
        }
    }
}

/// 6-Zone vertical mini bar distribution for `Zonas de frecuencia` tile in FitnessScreen.
private struct FitnessMiniZoneBars: View {
    let zones6: [Int]

    var body: some View {
        let maxVal = max(zones6.max() ?? 0, 1)
        let palette: [Color] = [
            DetailSemanticColors.sleepBlue,
            DetailSemanticColors.sleepBlue.opacity(0.70),
            DetailSemanticColors.recoveryGreen,
            DetailSemanticColors.strainWarm,
            DetailSemanticColors.hrCoral.opacity(0.75),
            DetailSemanticColors.hrCoral
        ]
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(0..<6, id: \.self) { idx in
                let v = idx < zones6.count ? zones6[idx] : 0
                let frac = v > 0 ? max(Double(v) / Double(maxVal), 0.16) : 0.10
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(v > 0 ? palette[idx] : AiRedesignPalette.trackFill)
                    .frame(maxWidth: .infinity)
                    .frame(height: max(3.5, 24.0 * CGFloat(frac)))
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

// MARK: - Shared Activity History Row (Nordic Light & OLED Dark Redesign)

struct FitnessActivityHistoryRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let workout: EffortEventItem
    var dateLabelOverride: String? = nil

    private var sportStyle: (icon: String, fg: Color, bg: Color) {
        let s = WorkoutSportStyle.resolve(title: workout.title, category: workout.categoryLabel)
        return (s.icon, s.fg, s.bg)
    }

    private var formattedTimestamp: String {
        if let override = dateLabelOverride { return override }
        let startTime = workout.timeRange.split(separator: "-").first?.trimmingCharacters(in: .whitespaces) ?? workout.timeRange
        if let iso = workout.dateIso, let dt = AppFormatters.parseIsoDay(iso) {
            let dStr = AppFormatters.dMMM.string(from: dt).replacingOccurrences(of: ".", with: "")
            return "\(dStr), \(startTime)"
        }
        return startTime
    }

    var body: some View {
        let _ = colorScheme
        let st = sportStyle
        let summaryParts: [String] = [
            "\(workout.strainPct)% esfuerzo",
            workout.distanceKm.flatMap { $0 > 0 ? String(format: "%.2f km", locale: Locale(identifier: "es_ES"), $0) : nil },
            workout.kcal > 0 ? "\(workout.kcal) kcal" : nil
        ].compactMap { $0 }

        AiSurfaceCard(cornerRadius: 20) {
            HStack(spacing: 13) {
                ZStack {
                    Circle()
                        .fill(st.fg.opacity(AiRedesignPalette.isDark ? 0.16 : 0.12))
                        .frame(width: 44, height: 44)
                    Image(systemName: st.icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(st.fg)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(formattedTimestamp)
                        .font(ImprovingFont.caption(12))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    Text(workout.title)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                    Text(summaryParts.joined(separator: " · "))
                        .font(ImprovingFont.caption(12.5))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
        }
    }
}

// MARK: - Interactive Strength & Routine Logger Sheet (Constructor de Fuerza — Light & OLED Dark)

struct StrengthSessionLoggerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let routine: WorkoutRoutineTemplate?
    let onClose: () -> Void

    @State private var sessionTitle: String = "Entrenamiento de fuerza tradicional"
    @State private var durationMin: Int = 45
    @State private var kcalEstimate: Int = 0
    @State private var setsDraft: [StrengthLoggedSet] = []
    @State private var newExerciseName: String = "Press banca con barra"
    @State private var newReps: Int = 8
    @State private var newWeight: Double = 60
    @State private var newMuscle: MuscleGroupKind = .pectorales
    @State private var newSecondaryMuscles: [MuscleGroupKind] = [.triceps, .hombros]
    @State private var newSetKind: StrengthSetKind = .effective
    @State private var newSetRir: Int = 2
    @State private var rpeDraft: Int = 7
    @State private var showCatalogPicker: Bool = false

    var body: some View {
        let _ = colorScheme
        let perfSnap = store.exercisePerformanceSnapshot(for: newExerciseName)
        let dark = (colorScheme == .dark)
        let doneCount = setsDraft.filter(\.completed).count
        let volKg = Int(setsDraft.filter(\.completed).reduce(0.0) { $0 + Double($1.reps) * $1.weightKg })

        VStack(spacing: 0) {
            // Custom Floating Header matching mockups
            HStack {
                Button(action: onClose) {
                    Text("Cerrar")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(AiRedesignPalette.card))
                        .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.7))
                }
                .buttonStyle(.plain)

                Spacer()

                Text("Constructor de Fuerza")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)

                Spacer()

                // Balance right space cleanly
                Text("Cerrar")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .hidden()
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. Sesión actual card
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("SESIÓN ACTUAL")
                                    .font(ImprovingFont.microLabel(11))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Spacer()
                                LiveBleHrChipView(telemetry: store.liveBleTelemetry, helioTelemetry: store.helioTelemetry)
                            }

                            TextField("Nombre de la sesión", text: $sessionTitle)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                            HStack {
                                Text("Duración: \(durationMin) min")
                                    .font(.system(size: 14, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                compactCapsuleStepper(
                                    onMinus: { durationMin = max(5, durationMin - 5) },
                                    onPlus: { durationMin = min(240, durationMin + 5) }
                                )
                            }

                            HStack {
                                Text("Energía est.: \(kcalEstimate) kcal")
                                    .font(.system(size: 14, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                compactCapsuleStepper(
                                    onMinus: { kcalEstimate = max(0, kcalEstimate - 20) },
                                    onPlus: { kcalEstimate = min(2000, kcalEstimate + 20) }
                                )
                            }

                            Divider().background(AiRedesignPalette.divider)

                            rpeLiveStrainSection()
                        }
                        .padding(16)
                    }

                    // 2. Live VBT Strength Mode Card
                    Button {
                        AppHaptics.selection()
                        onClose()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            store.openLiveWorkout()
                        }
                    } label: {
                        AiSurfaceCard(cornerRadius: 22) {
                            HStack(spacing: 13) {
                                ZStack {
                                    Circle()
                                        .fill(dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249))
                                        .frame(width: 42, height: 42)
                                    Image(systemName: "heart.text.square")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundColor(dark ? Color(hex: 0x06130A) : .white)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Ejercicio en directo (VBT)")
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("Gráfico concéntrica/excéntrica, repeticiones, profundidad, RIR y descanso por FC.")
                                        .font(ImprovingFont.caption(12))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                            .padding(15)
                        }
                    }
                    .buttonStyle(.plain)

                    // 3. Rest timer card
                    RestTimerCardView(timer: store.restTimer) {
                        store.toggleRestTimer()
                    }

                    // 4. Add exercise set builder with Searchable Catalog, PR/1RM & Progressive Overload
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .center) {
                                Text("CONSTRUCTOR DE SERIES Y SOBRECARGA")
                                    .font(ImprovingFont.microLabel(11))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Spacer(minLength: 6)
                                Button {
                                    AppHaptics.selection()
                                    showCatalogPicker = true
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "magnifyingglass")
                                            .font(.system(size: 11, weight: .semibold))
                                        Text("Catálogo (\(StrengthCatalogExercise.all.count))")
                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    }
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                                }
                                .buttonStyle(.plain)
                            }

                            TextField("Ejercicio (ej. Press inclinado, Dominadas…)", text: $newExerciseName)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                            progressiveOverloadBanner(perfSnap)

                            HStack(spacing: 8) {
                                Picker("Músculo", selection: $newMuscle) {
                                    ForEach(MuscleGroupKind.allCases) { m in
                                        Text(m.rawValue).tag(m)
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(AiRedesignPalette.primaryAccent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                                Picker("Tipo", selection: $newSetKind) {
                                    ForEach(StrengthSetKind.allCases) { k in
                                        Text(k.rawValue).tag(k)
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(DetailSemanticColors.strainWarm)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                                Picker("RIR", selection: $newSetRir) {
                                    ForEach(0...4, id: \.self) { r in
                                        Text("RIR \(r)").tag(r)
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(AiRedesignPalette.primaryAccent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                            }

                            HStack(spacing: 10) {
                                compactCapsuleStepper(
                                    onMinus: { newReps = max(1, newReps - 1) },
                                    onPlus: { newReps = min(50, newReps + 1) }
                                )
                                Text("\(newReps) reps · \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), newWeight)) kg")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                Spacer(minLength: 4)
                                let live1RM = newReps <= 1 ? newWeight : newWeight * (1.0 + Double(min(newReps, 20)) / 30.0)
                                Text("1RM est. \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), live1RM)) kg")
                                    .font(ImprovingFont.caption(11.5))
                                    .monospacedDigit()
                                    .foregroundColor(live1RM > perfSnap.bestOneRepMaxKg && perfSnap.bestOneRepMaxKg > 0 ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textSecondary)
                                    .lineLimit(1)
                            }

                            HStack(spacing: 7) {
                                weightQuickChip("-2,5 kg") { newWeight = max(0, newWeight - 2.5) }
                                weightQuickChip("+2,5 kg") { newWeight = min(450, newWeight + 2.5) }
                                weightQuickChip("+5 kg") { newWeight = min(450, newWeight + 5) }
                                Spacer(minLength: 4)
                                Button {
                                    let trimmed = newExerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
                                    setsDraft.append(
                                        StrengthLoggedSet(
                                            id: UUID().uuidString,
                                            dateIso: store.selectedDateIso,
                                            exercise: trimmed.isEmpty ? "Ejercicio de fuerza" : trimmed,
                                            reps: newReps,
                                            weightKg: newWeight,
                                            primaryMuscles: [newMuscle],
                                            secondaryMuscles: newSecondaryMuscles,
                                            completed: true,
                                            setKind: newSetKind,
                                            rpe: max(1, 10 - newSetRir),
                                            rir: newSetRir
                                        )
                                    )
                                    AppHaptics.selection()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "plus")
                                            .font(.system(size: 12, weight: .bold))
                                        Text("Añadir serie")
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    }
                                    .foregroundColor(dark ? Color(hex: 0x06101B) : .white)
                                    .padding(.horizontal, 15)
                                    .padding(.vertical, 10)
                                    .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.primaryAccent))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                    }

                    ForEach($setsDraft) { $s in
                        loggedSetCard(set: $s)
                    }

                    // Bottom full-width Save Session CTA
                    Button {
                        store.logCompletedStrengthSession(
                            title: sessionTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Entrenamiento de fuerza tradicional" : sessionTitle,
                            durationMin: durationMin,
                            kcal: kcalEstimate,
                            sets: setsDraft,
                            rpe: rpeDraft
                        )
                        AppHaptics.success()
                        onClose()
                    } label: {
                        Text("Guardar sesión (\(doneCount) series · \(volKg) kg)")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(dark ? Color(hex: 0x06150C) : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                AiLiquidPrimaryPill(tint: dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249))
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showCatalogPicker) {
            StrengthCatalogPickerSheet(store: store) { chosen in
                newExerciseName = chosen.name
                if let firstM = chosen.primaryMuscles.first {
                    newMuscle = firstM
                }
                newSecondaryMuscles = chosen.secondaryMuscles
                let snap = store.exercisePerformanceSnapshot(for: chosen.name)
                newWeight = snap.suggestedWeightKg
                newReps = snap.suggestedReps
                showCatalogPicker = false
            }
        }
        .onAppear {
            if let r = routine {
                sessionTitle = r.name
                setsDraft = r.exercises.flatMap { ex in
                    let snap = store.exercisePerformanceSnapshot(for: ex.name)
                    let wToUse = snap.totalHistoricalSets > 0 ? snap.suggestedWeightKg : ex.defaultWeightKg
                    let rToUse = snap.totalHistoricalSets > 0 ? snap.suggestedReps : ex.targetReps
                    return (0..<max(ex.targetSets, 1)).map { _ in
                        StrengthLoggedSet(
                            id: UUID().uuidString,
                            dateIso: store.selectedDateIso,
                            exercise: ex.name,
                            reps: rToUse,
                            weightKg: wToUse,
                            primaryMuscles: ex.primaryMuscles,
                            secondaryMuscles: ex.secondaryMuscles,
                            completed: true
                        )
                    }
                }
            } else {
                let initialSnap = store.exercisePerformanceSnapshot(for: newExerciseName)
                if initialSnap.totalHistoricalSets > 0 {
                    newWeight = initialSnap.suggestedWeightKg
                    newReps = initialSnap.suggestedReps
                }
            }
        }
    }

    private func compactCapsuleStepper(onMinus: @escaping () -> Void, onPlus: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            Button {
                AppHaptics.selection()
                onMinus()
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .frame(width: 34, height: 30)
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(AiRedesignPalette.divider)
                .frame(width: 1, height: 14)

            Button {
                AppHaptics.selection()
                onPlus()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .frame(width: 34, height: 30)
            }
            .buttonStyle(.plain)
        }
        .background(Capsule().fill(AiRedesignPalette.nestedTile))
        .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
    }

    private func weightQuickChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            Text(label)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textPrimary)
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(Capsule().fill(AiRedesignPalette.nestedTile))
                .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
        }
        .buttonStyle(.plain)
    }

    private func progressiveOverloadBanner(_ snap: ExercisePerformanceSnapshot) -> some View {
        let dark = (colorScheme == .dark)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(DetailSemanticColors.recoveryGreen)
                    Text(snap.progressionBadge.uppercased())
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(DetailSemanticColors.recoveryGreen)
                }
                Spacer()
                if snap.bestOneRepMaxKg > 0 {
                    Text("PR 1RM: \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), snap.bestOneRepMaxKg)) kg")
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(DetailSemanticColors.strainWarm)
                }
            }

            if let lw = snap.lastWeightKg, let lr = snap.lastReps, let lIso = snap.lastDateIso {
                Text("Última sesión (\(lIso)): \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), lw)) kg × \(lr) reps")
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
            }

            HStack(alignment: .center, spacing: 8) {
                Text(snap.progressionAdvice)
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button {
                    newWeight = snap.suggestedWeightKg
                    newReps = snap.suggestedReps
                    AppHaptics.selection()
                } label: {
                    Text("Aplicar \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), snap.suggestedWeightKg)) kg × \(snap.suggestedReps)")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(dark ? Color(hex: 0x06150C) : .white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6.5)
                        .background(Capsule().fill(dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
    }

    private func loggedSetCard(set: Binding<StrengthLoggedSet>) -> some View {
        let s = set.wrappedValue
        let histSnap = store.exercisePerformanceSnapshot(for: s.exercise)
        let isNewPr = s.setKind != .warmup && histSnap.bestOneRepMaxKg > 0 && s.estimatedOneRepMaxKg > histSnap.bestOneRepMaxKg + 0.2
        return AiSurfaceCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    HStack(spacing: 6) {
                        Text(s.exercise)
                            .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                        Text(s.setKind.shortBadge)
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(s.setKind == .warmup ? AiRedesignPalette.textMuted : DetailSemanticColors.strainWarm)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(AiRedesignPalette.nestedTile))
                        if isNewPr {
                            Text("PR")
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                        }
                    }
                    Spacer(minLength: 4)
                    Button(s.completed ? "Hecho" : "Marcar") {
                        AppHaptics.selection()
                        set.wrappedValue.completed.toggle()
                    }
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundColor(s.completed ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(s.completed ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.nestedTile))
                }

                HStack(spacing: 8) {
                    Text("\(s.reps) reps · \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), s.weightKg)) kg · 1RM \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), s.estimatedOneRepMaxKg)) kg\(s.rir.map { " · RIR \($0)" } ?? "")")
                        .font(ImprovingFont.caption(12))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Spacer(minLength: 4)
                    Button {
                        AppHaptics.selection()
                        let copy = StrengthLoggedSet(
                            id: UUID().uuidString,
                            dateIso: s.dateIso,
                            exercise: s.exercise,
                            reps: s.reps,
                            weightKg: s.weightKg,
                            primaryMuscles: s.primaryMuscles,
                            secondaryMuscles: s.secondaryMuscles,
                            completed: s.completed,
                            setKind: s.setKind,
                            rpe: s.rpe,
                            rir: s.rir
                        )
                        if let idx = setsDraft.firstIndex(where: { $0.id == s.id }) {
                            setsDraft.insert(copy, at: idx + 1)
                        } else {
                            setsDraft.append(copy)
                        }
                    } label: {
                        Image(systemName: "plus.square.on.square")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                            .frame(width: 28, height: 28)
                            .background(RoundedRectangle(cornerRadius: 8).fill(AiRedesignPalette.bluePillBg))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Duplicar serie de \(s.exercise)")

                    Button {
                        AppHaptics.selection()
                        setsDraft.removeAll { $0.id == s.id }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(DetailSemanticColors.hrCoral)
                            .frame(width: 28, height: 28)
                            .background(RoundedRectangle(cornerRadius: 8).fill(DetailSemanticColors.hrCoral.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Eliminar serie de \(s.exercise)")
                }
            }
            .padding(14)
        }
    }

    private func rpeLiveStrainSection() -> some View {
        let completedSets = setsDraft.filter(\.completed)
        let liveVol = completedSets.reduce(0.0) { $0 + Double($1.reps) * $1.weightKg }
        return LiveRpeStrainSection(
            telemetry: store.liveBleTelemetry,
            helioTelemetry: store.helioTelemetry,
            rpeDraft: $rpeDraft,
            durationMin: durationMin,
            kcalEstimate: kcalEstimate,
            completedSetsCount: completedSets.count,
            completedVolumeKg: liveVol,
            restingHrBpm: store.restingHrBpm,
            userProfile: store.userProfile
        )
    }
}

private struct LiveBleHrChipView: View {
    var telemetry: LiveBleTelemetryState
    var helioTelemetry: HelioLiveTelemetryState

    var body: some View {
        if let liveHr = telemetry.liveHrBpm ?? helioTelemetry.liveHrBpm, liveHr > 35 {
            let label = telemetry.liveHrBpm != nil ? "WHOOP" : "Helio"
            HStack(spacing: 4) {
                Image(systemName: "heart")
                    .font(.system(size: 10.5, weight: .semibold))
                Text("\(liveHr) ppm \(label)")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundColor(DetailSemanticColors.hrCoral)
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(Capsule().fill(DetailSemanticColors.hrCoral.opacity(AiRedesignPalette.isDark ? 0.16 : 0.12)))
        }
    }
}

private struct RestTimerCardView: View {
    var timer: RestTimerState
    let onToggle: () -> Void

    var body: some View {
        AiSurfaceCard(cornerRadius: 22) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Temporizador de descanso")
                        .font(ImprovingFont.caption(12.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    Text(String(format: "%02d:%02d", timer.secondsRemaining / 60, timer.secondsRemaining % 60))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(timer.isRunning ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textPrimary)
                }
                Spacer()
                Button(timer.isRunning ? "Pausar" : "Iniciar 90 s", action: onToggle)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(timer.isRunning ? DetailSemanticColors.hrCoral : AiRedesignPalette.textPrimary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(
                        Capsule().fill(timer.isRunning ? DetailSemanticColors.hrCoral.opacity(0.15) : AiRedesignPalette.nestedTile)
                    )
                    .overlay(
                        Capsule().strokeBorder(timer.isRunning ? DetailSemanticColors.hrCoral.opacity(0.4) : AiRedesignPalette.nestedBorder, lineWidth: 0.7)
                    )
            }
            .padding(16)
        }
    }
}

private struct LiveRpeStrainSection: View {
    var telemetry: LiveBleTelemetryState
    var helioTelemetry: HelioLiveTelemetryState
    @Binding var rpeDraft: Int
    let durationMin: Int
    let kcalEstimate: Int
    let completedSetsCount: Int
    let completedVolumeKg: Double
    let restingHrBpm: Double
    let userProfile: UserPhysiologyProfile

    var body: some View {
        let liveEst = WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: max(durationMin, 5),
            kcal: kcalEstimate,
            avgHrBpm: telemetry.liveHrBpm ?? helioTelemetry.liveHrBpm ?? 0,
            rhrBpm: restingHrBpm > 30 ? restingHrBpm : 55.0,
            maxHrBpm: Double(WhoopPhysiologyEngine.computeMaxHeartRate(profile: userProfile)),
            banisterB: userProfile.sex.banisterB,
            totalSets: completedSetsCount,
            totalVolumeKg: completedVolumeKg,
            rpe: rpeDraft
        )
        let rpeAccent: Color = rpeDraft >= 8
            ? DetailSemanticColors.hrCoral
            : (rpeDraft >= 5 ? DetailSemanticColors.strainWarm : DetailSemanticColors.recoveryGreen)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Esfuerzo percibido (RPE)")
                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text("Carga muscular estimada: \(liveEst.strainPct)%")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(rpeAccent)
                }
                Spacer()
                Text("RPE \(rpeDraft)/10")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(rpeAccent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(rpeAccent.opacity(AiRedesignPalette.isDark ? 0.16 : 0.12)))
                    .overlay(Capsule().strokeBorder(rpeAccent.opacity(0.32), lineWidth: 0.7))
            }
            Slider(
                value: Binding(
                    get: { Double(rpeDraft) },
                    set: { rpeDraft = Int($0.rounded()) }
                ),
                in: 1...10,
                step: 1
            )
            .tint(rpeAccent)
            .accessibilityLabel("Esfuerzo percibido RPE del 1 al 10")
        }
    }
}

// MARK: - Searchable Strength Catalog Sheet

private struct StrengthCatalogPickerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onSelect: (StrengthCatalogExercise) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var searchText: String = ""
    @State private var selectedCategory: String = "Todos"

    private let categories = ["Todos", "Empuje", "Tirón", "Pierna", "Core y Accesorios"]

    private var filteredExercises: [StrengthCatalogExercise] {
        StrengthCatalogExercise.all.filter { ex in
            let catOk = selectedCategory == "Todos" || ex.category == selectedCategory
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return catOk }
            let hay = "\(ex.name) \(ex.equipment) \(ex.primaryMuscles.map(\.rawValue).joined(separator: " "))".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            let needle = q.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            return catOk && hay.contains(needle)
        }
    }

    var body: some View {
        let _ = colorScheme
        let dark = (colorScheme == .dark)
        NavigationStack {
            VStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories, id: \.self) { cat in
                            let sel = selectedCategory == cat
                            Button {
                                AppHaptics.selection()
                                selectedCategory = cat
                            } label: {
                                Text(cat)
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(sel ? (dark ? Color(hex: 0x06101B) : .white) : AiRedesignPalette.textSecondary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(sel ? AiRedesignPalette.primaryAccent : AiRedesignPalette.card))
                                    .overlay(Capsule().strokeBorder(sel ? Color.clear : AiRedesignPalette.cardBorder, lineWidth: 0.7))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }

                List(filteredExercises) { ex in
                    let snap = store.exercisePerformanceSnapshot(for: ex.name)
                    Button {
                        AppHaptics.selection()
                        onSelect(ex)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(ex.name)
                                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text("\(ex.category) · \(ex.equipment) · \(ex.primaryMuscles.map(\.rawValue).joined(separator: ", "))")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            Spacer(minLength: 6)
                            if snap.bestOneRepMaxKg > 0 {
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text("PR 1RM \(Int(snap.bestOneRepMaxKg.rounded())) kg")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(DetailSemanticColors.strainWarm)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(DetailSemanticColors.strainWarm.opacity(0.14)))
                                    Text("\(String(format: "%.1f", locale: Locale(identifier: "es_ES"), snap.suggestedWeightKg)) kg × \(snap.suggestedReps)")
                                        .font(ImprovingFont.caption(11.5))
                                        .monospacedDigit()
                                        .foregroundColor(DetailSemanticColors.recoveryGreen)
                                }
                            } else {
                                Text("\(Int(ex.defaultWeightKg)) kg × \(ex.defaultReps)")
                                    .font(ImprovingFont.caption(12))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                            }
                        }
                    }
                    .listRowBackground(AiRedesignPalette.card)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .searchable(text: $searchText, prompt: "Buscar ejercicio, músculo o material…")
            .navigationTitle("Catálogo de Ejercicios")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Routines Library, Multi-Exercise Routine Builder & Pin Manager Sheets (Light & OLED Dark)

private struct RoutinesLibrarySheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onStartRoutine: (WorkoutRoutineTemplate) -> Void
    let onClose: () -> Void

    @State private var routineBeingEdited: WorkoutRoutineTemplate? = nil
    @State private var showCreateBuilder: Bool = false

    private static let starterTemplates: [WorkoutRoutineTemplate] = [
        WorkoutRoutineTemplate(
            id: "tpl_push",
            name: "Empuje (Pecho, Hombro, Tríceps)",
            category: "Fuerza",
            iconName: "dumbbell.fill",
            isPinned: true,
            exercises: [
                WorkoutRoutineExercise(id: "e1", name: "Press banca inclinado", targetSets: 4, targetReps: 8, defaultWeightKg: 65, primaryMuscles: [.pectorales], secondaryMuscles: [.hombros, .triceps]),
                WorkoutRoutineExercise(id: "e2", name: "Press militar mancuernas", targetSets: 3, targetReps: 10, defaultWeightKg: 32, primaryMuscles: [.hombros], secondaryMuscles: [.triceps]),
                WorkoutRoutineExercise(id: "e3", name: "Fondos en paralelas", targetSets: 3, targetReps: 12, defaultWeightKg: 35, primaryMuscles: [.triceps], secondaryMuscles: [.pectorales])
            ]
        ),
        WorkoutRoutineTemplate(
            id: "tpl_pull",
            name: "Tirón (Espalda y Bíceps)",
            category: "Fuerza",
            iconName: "figure.strengthtraining.functional",
            isPinned: false,
            exercises: [
                WorkoutRoutineExercise(id: "e4", name: "Dominadas o jalón al pecho", targetSets: 4, targetReps: 10, defaultWeightKg: 60, primaryMuscles: [.dorsales], secondaryMuscles: [.biceps, .espaldaAlta]),
                WorkoutRoutineExercise(id: "e5", name: "Remo con barra", targetSets: 4, targetReps: 10, defaultWeightKg: 60, primaryMuscles: [.espaldaAlta, .dorsales], secondaryMuscles: [.lumbares, .biceps]),
                WorkoutRoutineExercise(id: "e6", name: "Curl de bíceps", targetSets: 3, targetReps: 12, defaultWeightKg: 30, primaryMuscles: [.biceps], secondaryMuscles: [.antebrazo])
            ]
        ),
        WorkoutRoutineTemplate(
            id: "tpl_legs",
            name: "Pierna completa",
            category: "Fuerza",
            iconName: "figure.run",
            isPinned: false,
            exercises: [
                WorkoutRoutineExercise(id: "e7", name: "Sentadilla libre", targetSets: 4, targetReps: 8, defaultWeightKg: 80, primaryMuscles: [.cuadriceps, .gluteos], secondaryMuscles: [.abdominales, .lumbares]),
                WorkoutRoutineExercise(id: "e8", name: "Peso muerto rumano", targetSets: 3, targetReps: 10, defaultWeightKg: 70, primaryMuscles: [.isquiotibiales, .gluteos], secondaryMuscles: [.lumbares]),
                WorkoutRoutineExercise(id: "e9", name: "Elevación de talones", targetSets: 3, targetReps: 15, defaultWeightKg: 50, primaryMuscles: [.pantorrillas], secondaryMuscles: [])
            ]
        )
    ]

    private func templateAccent(for r: WorkoutRoutineTemplate) -> Color {
        let low = r.name.lowercased()
        if low.contains("tirón") || low.contains("tiron") || low.contains("espalda") {
            return DetailSemanticColors.recoveryGreen
        }
        if low.contains("pierna") || low.contains("cardio") {
            return DetailSemanticColors.hrCoral
        }
        return AiRedesignPalette.primaryAccent
    }

    var body: some View {
        let _ = colorScheme
        let dark = (colorScheme == .dark)

        VStack(spacing: 0) {
            HStack {
                Text("Cerrar")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .hidden()

                Spacer()

                Text("Rutinas")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)

                Spacer()

                Button(action: onClose) {
                    Text("Cerrar")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(AiRedesignPalette.card))
                        .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.7))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Create new multi-exercise routine CTA card
                    Button {
                        AppHaptics.selection()
                        showCreateBuilder = true
                    } label: {
                        AiSurfaceCard(cornerRadius: 22) {
                            HStack(spacing: 13) {
                                ZStack {
                                    Circle()
                                        .fill(dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249))
                                        .frame(width: 44, height: 44)
                                    Image(systemName: "plus")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(dark ? Color(hex: 0x06150C) : .white)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Crear nueva rutina multi-ejercicio")
                                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("Añade ejercicios, series, repeticiones, peso y músculos")
                                        .font(ImprovingFont.caption(12.5))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                            .padding(16)
                        }
                    }
                    .buttonStyle(.plain)

                    if !store.workoutRoutines.isEmpty {
                        Text("Tus rutinas")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.top, 4)

                        ForEach(store.workoutRoutines) { r in
                            routineCard(r, isSaved: true)
                        }
                    }

                    Text("Plantillas sugeridas")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.top, 4)

                    ForEach(Self.starterTemplates) { tpl in
                        routineCard(tpl, isSaved: false)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showCreateBuilder) {
            RoutineEditorSheet(
                store: store,
                existingRoutine: nil,
                onClose: { showCreateBuilder = false }
            )
        }
        .sheet(item: $routineBeingEdited) { r in
            RoutineEditorSheet(
                store: store,
                existingRoutine: r,
                onClose: { routineBeingEdited = nil }
            )
        }
    }

    private func routineCard(_ r: WorkoutRoutineTemplate, isSaved: Bool) -> some View {
        let dark = (colorScheme == .dark)
        let accent = templateAccent(for: r)
        let previewExercises = r.exercises.prefix(3).map(\.name).joined(separator: " · ")

        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(accent.opacity(dark ? 0.16 : 0.12))
                            .frame(width: 42, height: 42)
                        Image(systemName: r.iconName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(accent)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(r.name)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("\(r.exercises.count) ejercicio\(r.exercises.count == 1 ? "" : "s") · \(r.category)")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer(minLength: 4)
                    if isSaved {
                        Button {
                            AppHaptics.selection()
                            routineBeingEdited = r
                        } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(AiRedesignPalette.nestedTile))
                                .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.selection()
                            store.toggleRoutinePin(r.id)
                        } label: {
                            Image(systemName: r.isPinned ? "pin.fill" : "pin")
                                .font(.system(size: 13))
                                .foregroundColor(r.isPinned ? DetailSemanticColors.strainWarm : AiRedesignPalette.textMuted)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            AppHaptics.success()
                            let copy = WorkoutRoutineTemplate(
                                id: UUID().uuidString,
                                name: r.name,
                                category: r.category,
                                iconName: r.iconName,
                                isPinned: true,
                                exercises: r.exercises
                            )
                            store.saveRoutine(copy)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(AiRedesignPalette.nestedTile))
                                .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Guardar plantilla \(r.name)")
                    }

                    Button {
                        AppHaptics.lightImpact()
                        onStartRoutine(r)
                    } label: {
                        Text("Iniciar")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(dark ? Color(hex: 0x06101B) : .white)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                    }
                    .buttonStyle(.plain)
                }

                if !previewExercises.isEmpty {
                    Text(previewExercises)
                        .font(ImprovingFont.caption(12.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .lineLimit(2)
                }
            }
            .padding(16)
        }
    }
}

private struct RoutineEditorSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let existingRoutine: WorkoutRoutineTemplate?
    let onClose: () -> Void

    @State private var nameDraft: String = ""
    @State private var categoryDraft: String = "Fuerza"
    @State private var isPinnedDraft: Bool = true
    @State private var exercisesDraft: [WorkoutRoutineExercise] = []

    @State private var exName: String = ""
    @State private var exSets: Int = 3
    @State private var exReps: Int = 10
    @State private var exWeight: Double = 40
    @State private var exMuscle: MuscleGroupKind = .pectorales
    @State private var showDeleteRoutineConfirm: Bool = false
    @State private var pendingDeleteExercise: WorkoutRoutineExercise? = nil

    private let categories = ["Fuerza", "Cardio", "Movilidad", "HIIT"]

    var body: some View {
        let _ = colorScheme
        let dark = (colorScheme == .dark)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 11) {
                            Text("DATOS DE LA RUTINA")
                                .font(ImprovingFont.microLabel(10.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)

                            TextField("Nombre (ej. Torso Fuerza A)", text: $nameDraft)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                            Picker("Categoría", selection: $categoryDraft) {
                                ForEach(categories, id: \.self) { c in Text(c).tag(c) }
                            }
                            .pickerStyle(.segmented)

                            Toggle("Fijar en acceso rápido de Fitness", isOn: $isPinnedDraft)
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .tint(DetailSemanticColors.recoveryGreen)
                        }
                        .padding(16)
                    }

                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("AÑADIR EJERCICIO A LA RUTINA")
                                .font(ImprovingFont.microLabel(10.5))
                                .foregroundColor(AiRedesignPalette.primaryAccent)

                            TextField("Ej: Press inclinado, Dominadas, Sentadilla…", text: $exName)
                                .font(ImprovingFont.body(14))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                            HStack {
                                Picker("Músculo", selection: $exMuscle) {
                                    ForEach(MuscleGroupKind.allCases) { m in Text(m.rawValue).tag(m) }
                                }
                                .pickerStyle(.menu)
                                .tint(AiRedesignPalette.primaryAccent)
                                Spacer()
                                Stepper("\(exSets) ser · \(exReps) rep", value: $exSets, in: 1...10)
                                    .labelsHidden()
                                Text("\(exSets) × \(exReps) · \(Int(exWeight)) kg")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                            }

                            HStack(spacing: 8) {
                                editorAdjustChip("-2 reps") { exReps = max(1, exReps - 2) }
                                editorAdjustChip("+2 reps") { exReps = min(50, exReps + 2) }
                                editorAdjustChip("-5 kg") { exWeight = max(0, exWeight - 5) }
                                editorAdjustChip("+5 kg") { exWeight = min(350, exWeight + 5) }
                                Spacer()
                            }

                            Button {
                                let clean = exName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !clean.isEmpty else { return }
                                exercisesDraft.append(
                                    WorkoutRoutineExercise(
                                        id: UUID().uuidString,
                                        name: clean,
                                        targetSets: exSets,
                                        targetReps: exReps,
                                        defaultWeightKg: exWeight,
                                        primaryMuscles: [exMuscle],
                                        secondaryMuscles: []
                                    )
                                )
                                exName = ""
                            } label: {
                                Label("Añadir ejercicio", systemImage: "plus")
                                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(dark ? Color(hex: 0x06101B) : .white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                            }
                            .buttonStyle(.plain)
                            .disabled(exName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .opacity(exName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1.0)
                        }
                        .padding(16)
                    }

                    Text("Ejercicios en esta rutina (\(exercisesDraft.count))")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)

                    if exercisesDraft.isEmpty {
                        AiSurfaceCard(cornerRadius: 18) {
                            Text("Añade al menos un ejercicio arriba para guardar la rutina.")
                                .font(ImprovingFont.body(13))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .padding(15)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        ForEach(Array(exercisesDraft.enumerated()), id: \.element.id) { idx, ex in
                            AiSurfaceCard(cornerRadius: 18) {
                                HStack(spacing: 10) {
                                    VStack(spacing: 4) {
                                        Button {
                                            if idx > 0 { exercisesDraft.swapAt(idx, idx - 1) }
                                        } label: {
                                            Image(systemName: "chevron.up")
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundColor(idx > 0 ? AiRedesignPalette.textSecondary : AiRedesignPalette.textMuted.opacity(0.3))
                                        }
                                        .disabled(idx == 0)
                                        Button {
                                            if idx < exercisesDraft.count - 1 { exercisesDraft.swapAt(idx, idx + 1) }
                                        } label: {
                                            Image(systemName: "chevron.down")
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundColor(idx < exercisesDraft.count - 1 ? AiRedesignPalette.textSecondary : AiRedesignPalette.textMuted.opacity(0.3))
                                        }
                                        .disabled(idx == exercisesDraft.count - 1)
                                    }

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(ex.name)
                                            .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        Text("\(ex.targetSets) × \(ex.targetReps) reps · \(Int(ex.defaultWeightKg)) kg · \(ex.primaryMuscles.map(\.rawValue).joined(separator: ", "))")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                    }
                                    Spacer()
                                    Button {
                                        pendingDeleteExercise = ex
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 13))
                                            .foregroundColor(DetailSemanticColors.hrCoral)
                                            .frame(width: 36, height: 36)
                                    }
                                    .accessibilityLabel("Quitar ejercicio")
                                }
                                .padding(13)
                            }
                        }
                    }

                    Button {
                        let cleanName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanName.isEmpty else { return }
                        let finalExercises: [WorkoutRoutineExercise] = exercisesDraft.isEmpty
                            ? [WorkoutRoutineExercise(id: UUID().uuidString, name: cleanName, targetSets: 3, targetReps: 10, defaultWeightKg: 40, primaryMuscles: [exMuscle], secondaryMuscles: [])]
                            : exercisesDraft
                        let icon = WorkoutSportStyle.resolve(title: cleanName, category: categoryDraft).icon
                        let model = WorkoutRoutineTemplate(
                            id: existingRoutine?.id ?? UUID().uuidString,
                            name: cleanName,
                            category: categoryDraft,
                            iconName: icon,
                            isPinned: isPinnedDraft,
                            exercises: finalExercises
                        )
                        store.saveRoutine(model)
                        onClose()
                    } label: {
                        Text(existingRoutine == nil ? "Guardar rutina" : "Guardar cambios")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(dark ? Color(hex: 0x06150C) : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249)))
                    }
                    .buttonStyle(.plain)
                    .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1.0)

                    if existingRoutine != nil {
                        Button {
                            showDeleteRoutineConfirm = true
                        } label: {
                            Label("Eliminar rutina", systemImage: "trash")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.hrCoral)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(DetailSemanticColors.hrCoral.opacity(0.13)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle(existingRoutine == nil ? "Nueva rutina" : "Editar rutina")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Cerrar", action: onClose) }
            }
            .confirmationDialog(
                "¿Eliminar esta rutina?",
                isPresented: $showDeleteRoutineConfirm,
                titleVisibility: .visible
            ) {
                Button("Eliminar rutina", role: .destructive) {
                    if let existing = existingRoutine {
                        store.deleteRoutine(existing.id)
                    }
                    onClose()
                }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog(
                "¿Quitar ejercicio de la rutina?",
                isPresented: Binding(
                    get: { pendingDeleteExercise != nil },
                    set: { if !$0 { pendingDeleteExercise = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Quitar ejercicio", role: .destructive) {
                    if let ex = pendingDeleteExercise {
                        exercisesDraft.removeAll { $0.id == ex.id }
                    }
                    pendingDeleteExercise = nil
                }
                Button("Cancelar", role: .cancel) { pendingDeleteExercise = nil }
            }
            .onAppear {
                if let r = existingRoutine {
                    nameDraft = r.name
                    categoryDraft = r.category
                    isPinnedDraft = r.isPinned
                    exercisesDraft = r.exercises
                }
            }
        }
    }

    private func editorAdjustChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            Text(label)
                .font(ImprovingFont.caption(11.5))
                .fontWeight(.medium)
                .foregroundColor(AiRedesignPalette.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(AiRedesignPalette.nestedTile))
                .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
        }
        .buttonStyle(.plain)
    }
}

private struct RoutinePinsEditorSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onClose: () -> Void

    var body: some View {
        let _ = colorScheme
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Selecciona qué rutinas quieres fijar en el acceso rápido de Fitness.")
                        .font(ImprovingFont.body(13.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)

                    if store.workoutRoutines.isEmpty {
                        AiSurfaceCard(cornerRadius: 20) {
                            Text("Aún no has creado ninguna rutina. Pulsa «Rutinas» para crear o añadir tu primera plantilla.")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        ForEach(store.workoutRoutines) { r in
                            AiSurfaceCard(cornerRadius: 18) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.name)
                                            .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        Text("\(r.exercises.count) ejercicios")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                    }
                                    Spacer()
                                    Button(r.isPinned ? "Anclada" : "Anclar") {
                                        AppHaptics.selection()
                                        store.toggleRoutinePin(r.id)
                                    }
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundColor(r.isPinned ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(r.isPinned ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.nestedTile))
                                }
                                .padding(14)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Editar anclas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Listo", action: onClose) }
            }
        }
    }
}

/// Isolated centered top bar & 7-day activity-category strip for `FitnessScreen` (Mockups 7 & 8 — Glossy Liquid Glass).
private struct FitnessDayHeaderStrip: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let earliestPastDays: Int
    let onShowWorkoutLogger: () -> Void
    let onShowRoutinesLibrary: () -> Void
    let onOpenMuscleGroups: () -> Void

    @State private var carouselVisibleOffset: Int? = nil
    @State private var scrollToTodayTrigger: Int = 0

    private func dayActivityBadge(for workouts: [EffortEventItem]) -> (icon: String, label: String, color: Color) {
        guard let first = workouts.first else {
            return ("moon", "Desc.", AiRedesignPalette.textMuted)
        }
        let lower = (first.title + " " + first.categoryLabel).lowercased()
        if lower.contains("fuerza") || lower.contains("pesa") || lower.contains("strength") || lower.contains("muscul") || lower.contains("gym") || (first.totalSets ?? 0) > 0 {
            return ("dumbbell.fill", "Fuerza", DetailSemanticColors.strainWarm)
        }
        if lower.contains("yoga") || lower.contains("pilates") || lower.contains("movil") || lower.contains("estir") || lower.contains("flex") || lower.contains("mind") {
            return ("figure.mind.and.body", "Movil.", DetailSemanticColors.recoveryGreen)
        }
        return ("figure.run", "Cardio", DetailSemanticColors.sleepBlue)
    }

    var body: some View {
        let _ = colorScheme
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let activeDate: Date = {
            if let visOff = carouselVisibleOffset, visOff < -5,
               let visDt = cal.date(byAdding: .day, value: visOff, to: todayStart) {
                return visDt
            }
            return store.selectedDate
        }()
        let monthBadgeText = AppFormatters.monthYearEs
            .string(from: activeDate)
            .replacingOccurrences(of: ".", with: "")
            .capitalized
        let subtitleTail = store.dayOffset == 0 ? "Hoy" : store.dateLabel
        let wdFmt = AppFormatters.weekdaySingleEs

        VStack(spacing: 12) {
            // Centered Header (`📅` | `Fitness / Diciembre 2026 · Hoy` | `⋯`)
            HStack(spacing: 8) {
                CalendarAnchorButton(store: store, preferredTab: .strain) {
                    Image(systemName: "calendar")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .frame(width: 40, height: 40)
                        .background(AiLiquidGlassCapsule())
                }

                Spacer(minLength: 4)

                Button {
                    AppHaptics.selection()
                    store.selectDayOffset(0)
                    carouselVisibleOffset = 0
                    scrollToTodayTrigger += 1
                } label: {
                    VStack(spacing: 1.5) {
                        Text("Fitness")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("\(monthBadgeText) · \(subtitleTail)")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                Menu {
                    Button("Ejercicio en directo (VBT)", systemImage: "waveform.path.ecg") { store.openLiveWorkout() }
                    Button("Registrar entrenamiento", systemImage: "plus.circle") { onShowWorkoutLogger() }
                    Button("Gestionar rutinas", systemImage: "list.bullet.rectangle") { onShowRoutinesLibrary() }
                    Button("Grupos musculares", systemImage: "figure.strengthtraining.traditional") { onOpenMuscleGroups() }
                    Button("Sincronizar Atajos / Salud", systemImage: "arrow.triangle.2.circlepath") {
                        store.scanAutoSyncInboxIfNeeded(force: true, showBanner: true)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .frame(width: 40, height: 40)
                        .background(AiLiquidGlassCapsule())
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            // Glossy 7-Day Activity Category Strip Card
            AiSurfaceCard(cornerRadius: 22) {
                ScrollableDayCarousel(
                    selectedDayOffset: store.dayOffset,
                    futureDaysCount: 1,
                    minPastDays: earliestPastDays,
                    scrollToTodayTrigger: scrollToTodayTrigger,
                    spacing: 4,
                    horizontalPadding: 8,
                    stripHeight: 84,
                    onVisibleDayChanged: { vis in
                        carouselVisibleOffset = vis
                    }
                ) { offset in
                    let dt = cal.date(byAdding: .day, value: offset, to: todayStart) ?? todayStart
                    let pastOffset = max(0, -offset)
                    let isFuture = offset > 0
                    let isToday = offset == 0
                    let isSelected = !isFuture && (pastOffset == store.dayOffset)
                    let dayNum = cal.component(.day, from: dt)
                    let monthTag = CarouselMonthBadge.monthLabelIfFirstDay(dt, calendar: cal)
                    let letter = monthTag ?? wdFmt.string(from: dt).uppercased()
                    let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
                    let dayWorkouts = store.activeHistory[iso]?.workouts ?? []
                    let badge = dayActivityBadge(for: dayWorkouts)

                    Button {
                        if !isFuture {
                            AppHaptics.selection()
                            store.selectDayOffset(pastOffset)
                        }
                    } label: {
                        VStack(spacing: 3.5) {
                            Text(letter)
                                .font(.system(size: monthTag != nil ? 9.5 : 10.5, weight: isSelected ? .bold : .medium, design: .rounded))
                                .foregroundColor(isSelected ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                                .lineLimit(1)
                            Text("\(dayNum)")
                                .font(.system(size: 14.5, weight: isSelected ? .bold : .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(
                                    isSelected
                                        ? AiRedesignPalette.textPrimary
                                        : (isToday ? AiRedesignPalette.primaryAccent : (isFuture ? AiRedesignPalette.textMuted : AiRedesignPalette.textPrimary))
                                )
                            Image(systemName: badge.icon)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(isFuture ? AiRedesignPalette.textMuted : badge.color)
                                .frame(height: 14)
                            Text(badge.label)
                                .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                                .foregroundColor(isFuture ? AiRedesignPalette.textMuted : (dayWorkouts.isEmpty ? AiRedesignPalette.textMuted : badge.color))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            Group {
                                if isSelected {
                                    AiGlassInsetTile(
                                        cornerRadius: 15,
                                        borderAccent: dayWorkouts.isEmpty ? AiRedesignPalette.primaryAccent : badge.color
                                    ) {
                                        Color.clear
                                    }
                                }
                            }
                        )
                        .opacity(isFuture ? 0.42 : 1.0)
                    }
                    .buttonStyle(.plain)
                    .disabled(isFuture)
                }
                .padding(.vertical, 6)
            }
            .padding(.horizontal, 16)
        }
    }
}
