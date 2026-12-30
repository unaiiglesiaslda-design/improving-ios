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

        let (cumDurSeries, cumKcalSeries, totalDurMin30, totalKcal30): ([Double], [Double], Int, Int) = {
            var dSeries: [Double] = []
            var kSeries: [Double] = []
            dSeries.reserveCapacity(cur31.count)
            kSeries.reserveCapacity(cur31.count)
            var runningDur = 0
            var runningKcal = 0
            for item in cur31 {
                let wks = item.summary?.workouts ?? []
                runningDur += wks.reduce(0) { $0 + $1.durationMin }
                runningKcal += wks.reduce(0) { $0 + $1.kcal }
                dSeries.append(Double(runningDur))
                kSeries.append(Double(runningKcal))
            }
            return (dSeries, kSeries, runningDur, runningKcal)
        }()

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
        let (cumSetsSeries, cumVolSeries, totalSets30, totalVolKg30): ([Double], [Double], Int, Int) = {
            var sSeries: [Double] = []
            var vSeries: [Double] = []
            sSeries.reserveCapacity(cur31.count)
            vSeries.reserveCapacity(cur31.count)
            var runningSets = 0
            var runningVol = 0.0
            for item in cur31 {
                let loggedSets = allSetsByDay[item.iso]?.count ?? 0
                let wkSets = (item.summary?.workouts ?? []).compactMap(\.totalSets).reduce(0, +)
                runningSets += max(loggedSets, wkSets)

                let loggedVol = (allSetsByDay[item.iso] ?? []).reduce(0.0) { $0 + Double($1.reps) * $1.weightKg }
                let wkVol = (item.summary?.workouts ?? []).compactMap(\.totalVolumeKg).reduce(0, +)
                runningVol += max(loggedVol, wkVol)

                sSeries.append(Double(runningSets))
                vSeries.append(runningVol)
            }
            return (sSeries, vSeries, runningSets, Int(runningVol.rounded()))
        }()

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
        let chartView = chart()
        return Button {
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

                    chartView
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
