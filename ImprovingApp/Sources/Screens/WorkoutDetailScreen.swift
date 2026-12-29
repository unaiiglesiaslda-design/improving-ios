import SwiftUI
import MapKit
import AppleWatchReader

struct WorkoutDetailScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let workout: EffortEventItem
    let onBack: () -> Void

    @State private var showShareSheet: Bool = false
    @State private var showEditSheet: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var showReflectionSheet: Bool = false
    @State private var showRPESheet: Bool = false
    @State private var showRPEInfoAlert: Bool = false
    @State private var showChartsSheet: Bool = false
    @State private var showFullMapSheet: Bool = false
    @State private var showExerciseLoggerSheet: Bool = false
    @State private var editingExercise: WorkoutExerciseEntry? = nil
    @State private var pendingDeleteExercise: WorkoutExerciseEntry? = nil
    @State private var inspectedFinishedSet: InspectedFinishedSetContext? = nil
    @State private var showStickyTitle: Bool = false

    private var liveWorkout: EffortEventItem {
        let iso = workout.dateIso ?? store.selectedDateIso
        if let match = store.activeHistory[iso]?.workouts.first(where: { $0.id == workout.id }) {
            return match
        }
        return store.selectedWorkoutItem?.id == workout.id ? (store.selectedWorkoutItem ?? workout) : workout
    }

    // MARK: - Formatting Helpers

    private func formatClockDuration(seconds: Int) -> String {
        let s = max(seconds, 0)
        let h = s / 3600
        let m = (s % 3600) / 60
        let rem = s % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, rem)
        }
        return String(format: "%d:%02d", m, rem)
    }

    private func formatZoneDuration(seconds: Int, forceHours: Bool) -> String {
        let s = max(seconds, 0)
        let h = s / 3600
        let m = (s % 3600) / 60
        let rem = s % 60
        if forceHours || h > 0 {
            return String(format: "%d:%02d:%02d", h, m, rem)
        }
        return String(format: "%d:%02d", m, rem)
    }

    private func formatSplitKm(_ km: Double) -> String {
        if abs(km - km.rounded()) < 0.05 {
            return "\(Int(km.rounded()))"
        }
        return String(format: "%.1f", locale: Locale(identifier: "es_ES"), km)
    }

    private func formatDateAndTimeRow(_ w: EffortEventItem) -> String {
        let iso = w.dateIso ?? store.selectedDateIso
        let datePart: String = {
            guard let dt = AppFormatters.parseIsoDay(iso) else { return iso }
            return AppFormatters.dMMMyyyy.string(from: dt).replacingOccurrences(of: ".", with: "")
        }()
        let rangeClean = w.timeRange.replacingOccurrences(of: " - ", with: "–").replacingOccurrences(of: "-", with: "–")
        if let src = w.sourceName, !src.isEmpty {
            return "\(datePart) · \(rangeClean) · \(src)"
        }
        return "\(datePart) · \(rangeClean)"
    }

    private func formatCompactDateSubtitle(_ w: EffortEventItem) -> String {
        let iso = w.dateIso ?? store.selectedDateIso
        let startPart = w.timeRange.components(separatedBy: "-").first?.trimmingCharacters(in: .whitespaces) ?? ""
        guard let dt = AppFormatters.parseIsoDay(iso) else { return "\(iso) \(startPart)" }
        let dStr = AppFormatters.dMMMMyyyy.string(from: dt)
        return startPart.isEmpty ? dStr : "\(dStr) · \(startPart)"
    }

    private func strainLevelInfo(_ pct: Int) -> (label: String, fg: Color, bg: Color) {
        let dark = (colorScheme == .dark)
        switch pct {
        case ..<25:
            return ("Carga ligera", DetailSemanticColors.sleepBlue, DetailSemanticColors.sleepBlue.opacity(dark ? 0.16 : 0.13))
        case 25..<55:
            return ("Carga moderada", AiRedesignPalette.emeraldPillFg, AiRedesignPalette.emeraldPillBg)
        case 55..<78:
            return ("Carga alta", DetailSemanticColors.strainWarm, DetailSemanticColors.strainWarm.opacity(dark ? 0.18 : 0.14))
        default:
            return ("Carga intensa", DetailSemanticColors.hrCoral, DetailSemanticColors.hrCoral.opacity(dark ? 0.18 : 0.14))
        }
    }

    var body: some View {
        let _ = colorScheme
        let w = liveWorkout
        let iso = w.dateIso ?? store.selectedDateIso
        let daySummary = store.activeHistory[iso]
        let phys = store.workoutPhysiologyDetail(for: w)
        let zoneBounds = store.userKarvonenZoneBoundaries(for: iso)
        let hasRoute = (w.routePoints?.count ?? 0) >= 2
        let stickyThreshold: CGFloat = hasRoute ? -190 : -70

        let activeSec = w.activeDurationSec ?? (w.durationMin * 60)
        let totalSec = max(w.totalDurationSec ?? activeSec, activeSec)

        let hrSamples = w.hrSamples ?? []
        let sampleMinHr = hrSamples.map(\.value).min().map { Int($0.rounded()) }
        let sampleMaxHr = hrSamples.map(\.value).max().map { Int($0.rounded()) }
        let minHrVal: Int? = sampleMinHr ?? w.minHrBpm
        let maxHrVal: Int? = sampleMaxHr ?? w.maxHrBpm

        let livePeakHrr: PeakAnchoredHrrTelemetry? = {
            guard hrSamples.count >= 2 else { return nil }
            let endEp = w.startEpochSec.map { $0 + Int64(max(totalSec, 60)) }
            return WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
                workoutHrSamples: hrSamples,
                postWorkoutHrSamples: [],
                workoutEndEpochSec: endEp,
                rhrBpm: Double(zoneBounds.rhr),
                maxHrBpm: Double(zoneBounds.maxHr)
            )
        }()
        let useLivePeak = livePeakHrr != nil && (w.hrRecoveryPeakHrBpm == nil || (livePeakHrr!.peakHrBpm > (w.hrRecoveryPeakHrBpm ?? 0)))
        let hrrVal: Double? = useLivePeak ? livePeakHrr?.hrr1MinBpm : (w.hrRecovery1MinBpm ?? livePeakHrr?.hrr1MinBpm)

        let zoneSeconds6: [Int]? = {
            if let zs = w.hrZoneSeconds6, zs.count == 6, zs.reduce(0, +) > 0 { return zs }
            if let zm = w.hrZoneMinutes6, zm.count == 6, zm.reduce(0, +) > 0 { return zm.map { $0 * 60 } }
            if let d = daySummary, d.workouts.count == 1 {
                let z15 = d.hrZoneMinutes
                if z15.count == 5 && z15.reduce(0, +) > 0 {
                    return [(d.hrZone0Minutes ?? 0) * 60] + z15.map { $0 * 60 }
                }
            }
            return nil
        }()

        ZStack(alignment: .top) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    GeometryReader { geo in
                        Color.clear
                            .preference(key: WorkoutScrollOffsetKey.self, value: geo.frame(in: .named("workoutDetailScroll")).minY)
                    }
                    .frame(height: 0)

                    // 1. Header (MapKit Outdoor Route OR Clean Nordic/OLED Title Header)
                    heroHeaderSection(w: w, hasRoute: hasRoute)

                    VStack(alignment: .leading, spacing: 14) {
                        // 2. Compact Reflexión Bar
                        reflectionBarCard(w: w)

                        // 3. Unified Activity Strain + Metrics + Muscular/Cardio Breakdown + RPE Card
                        unifiedActivitySummaryCard(
                            w: w,
                            phys: phys,
                            activeSec: activeSec,
                            totalSec: totalSec
                        )

                        if phys.isStrengthKind {
                            musclesCard(w: w, phys: phys)
                            exercisesCard(w: w)
                            heartCard(
                                w: w,
                                phys: phys,
                                hrSamples: hrSamples,
                                minHr: minHrVal,
                                maxHr: maxHrVal,
                                zoneSeconds6: zoneSeconds6,
                                zoneBounds: zoneBounds,
                                hrrVal: hrrVal
                            )
                        } else {
                            heartCard(
                                w: w,
                                phys: phys,
                                hrSamples: hrSamples,
                                minHr: minHrVal,
                                maxHr: maxHrVal,
                                zoneSeconds6: zoneSeconds6,
                                zoneBounds: zoneBounds,
                                hrrVal: hrrVal
                            )
                            musclesCard(w: w, phys: phys)
                            if let splits = w.splits, !splits.isEmpty {
                                splitsCard(w: w, splits: splits, zoneBounds: zoneBounds)
                            }
                            if let exs = w.loggedExercises, !exs.isEmpty {
                                exercisesCard(w: w)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 120)
            }
            .coordinateSpace(name: "workoutDetailScroll")
            .onPreferenceChange(WorkoutScrollOffsetKey.self) { val in
                let nextSticky = val < stickyThreshold
                if nextSticky != showStickyTitle {
                    showStickyTitle = nextSticky
                }
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())

            floatingNavBar(w: w, showStickyTitle: showStickyTitle, hasRoute: hasRoute)
        }
        .task(id: w.id) {
            await store.hydrateWorkoutTelemetryIfNeeded(for: w)
        }
        .confirmationDialog("¿Eliminar «\(w.title)» de tu historial?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Eliminar entrenamiento", role: .destructive) {
                store.deleteWorkout(id: w.id, dateIso: w.dateIso)
                onBack()
            }
            Button("Cancelar", role: .cancel) {}
        }
        .alert("Esfuerzo percibido (RPE)", isPresented: $showRPEInfoAlert) {
            Button("Entendido", role: .cancel) {}
        } message: {
            Text("Valora subjetivamente de 1 (muy suave) a 10 (esfuerzo máximo) cómo de exigente sentiste la sesión. Se guarda junto a tus datos objetivos del reloj.")
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .workout(w), onClose: { showShareSheet = false })
        }
        .sheet(isPresented: $showEditSheet) {
            WorkoutEditSheet(store: store, workout: w, onClose: { showEditSheet = false })
        }
        .sheet(isPresented: $showReflectionSheet) {
            WorkoutReflectionEditorSheet(store: store, workout: w, onClose: { showReflectionSheet = false })
        }
        .sheet(isPresented: $showRPESheet) {
            WorkoutRPEPickerSheet(store: store, workout: w, onClose: { showRPESheet = false })
        }
        .sheet(isPresented: $showChartsSheet) {
            WorkoutChartsModalSheet(workout: w, zoneBounds: zoneBounds, onClose: { showChartsSheet = false })
        }
        .sheet(isPresented: $showFullMapSheet) {
            WorkoutRouteMapModalSheet(workout: w, onClose: { showFullMapSheet = false })
        }
        .sheet(isPresented: $showExerciseLoggerSheet) {
            WorkoutAIExerciseLoggerSheet(
                store: store,
                workout: w,
                initialExerciseToEdit: nil,
                onClose: { showExerciseLoggerSheet = false }
            )
        }
        .sheet(item: $inspectedFinishedSet) { ctx in
            CompletedSetVbtDetailSheet(
                exerciseName: ctx.exerciseName,
                setNumber: ctx.setNumber,
                setEntry: ctx.setEntry,
                onUpdateSet: { newW, newR in
                    var updated = w.loggedExercises ?? []
                    if let exIdx = updated.firstIndex(where: { $0.name.lowercased() == ctx.exerciseName.lowercased() }),
                       let sIdx = updated[exIdx].sets.firstIndex(where: { $0.id == ctx.setEntry.id }) {
                        updated[exIdx].sets[sIdx].weightKg = max((newW * 2.0).rounded() / 2.0, 0.0)
                        updated[exIdx].sets[sIdx].reps = max(newR, 1)
                        store.saveWorkoutExercises(workoutId: w.id, dateIso: iso, exercises: updated)
                    }
                },
                onClose: { inspectedFinishedSet = nil }
            )
        }
        .sheet(item: $editingExercise) { ex in
            WorkoutAIExerciseLoggerSheet(
                store: store,
                workout: w,
                initialExerciseToEdit: ex,
                onClose: { editingExercise = nil }
            )
        }
    }

    // MARK: - 0. Floating Top Bar (`‹` | `Gráficas` + `⇧` + `⋯`)

    private func floatingNavBar(w: EffortEventItem, showStickyTitle: Bool, hasRoute: Bool) -> some View {
        let onMapOverlay = hasRoute && !showStickyTitle
        let btnFill: Color = onMapOverlay ? Color.black.opacity(0.55) : AiRedesignPalette.card
        let btnFg: Color = onMapOverlay ? .white : AiRedesignPalette.textPrimary
        let btnBorder: Color = onMapOverlay ? Color.white.opacity(0.18) : AiRedesignPalette.cardBorder

        return HStack(spacing: 8) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(btnFg)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(btnFill))
                    .overlay(Circle().strokeBorder(btnBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)

            if showStickyTitle {
                VStack(alignment: .leading, spacing: 1) {
                    Text(w.title)
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                    Text(formatCompactDateSubtitle(w))
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .lineLimit(1)
                }
                .transition(.opacity)
            }

            Spacer(minLength: 4)

            Button {
                AppHaptics.selection()
                showChartsSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(onMapOverlay ? .white : AiRedesignPalette.primaryAccent)
                    Text("Gráficas")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(btnFg)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(Capsule().fill(btnFill))
                .overlay(Capsule().strokeBorder(btnBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)

            Button {
                AppHaptics.selection()
                showShareSheet = true
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(btnFg)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(btnFill))
                    .overlay(Circle().strokeBorder(btnBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)

            Menu {
                Button(store.isAIEnabled ? "Añadir ejercicios con IA" : "Añadir ejercicios", systemImage: store.isAIEnabled ? "sparkles" : "plus") {
                    showExerciseLoggerSheet = true
                }
                Button("Editar reflexión", systemImage: "square.and.pencil") {
                    showReflectionSheet = true
                }
                Button("Editar datos de la sesión", systemImage: "pencil") {
                    showEditSheet = true
                }
                Divider()
                Button("Eliminar entrenamiento", systemImage: "trash", role: .destructive) {
                    showDeleteConfirm = true
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(btnFg)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(btnFill))
                    .overlay(Circle().strokeBorder(btnBorder, lineWidth: 0.7))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(showStickyTitle ? AiRedesignPalette.canvas.opacity(0.94) : Color.clear)
        .animation(.easeInOut(duration: 0.18), value: showStickyTitle)
    }

    // MARK: - 1. Hero Header (MapKit Route OR Clean Nordic/OLED Typographic Header)

    private func heroHeaderSection(w: EffortEventItem, hasRoute: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasRoute, let pts = w.routePoints {
                let coords = pts.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                ZStack(alignment: .bottomTrailing) {
                    WorkoutRouteMapCanvas(coordinates: coords, interactive: false)
                        .frame(height: 260)
                        .overlay(
                            LinearGradient(
                                colors: [
                                    Color.black.opacity(0.28),
                                    .clear,
                                    AiRedesignPalette.canvas.opacity(0.75),
                                    AiRedesignPalette.canvas
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    HStack(spacing: 8) {
                        if let loc = w.locationName, !loc.isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: "location.fill")
                                    .font(.system(size: 10.5))
                                Text(loc)
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.medium)
                                    .lineLimit(1)
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.62)))
                        }

                        Button {
                            AppHaptics.selection()
                            showFullMapSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "map")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("Ver mapa")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6.5)
                            .background(Capsule().fill(Color.black.opacity(0.65)))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
            } else {
                Spacer().frame(height: 58)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(w.title)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(formatDateAndTimeRow(w))
                    .font(ImprovingFont.caption(13))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
    }

    // MARK: - 2. Compact Reflexión Bar

    private func reflectionBarCard(w: EffortEventItem) -> some View {
        let hasNote = !(w.reflectionNote?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return Button {
            AppHaptics.selection()
            showReflectionSheet = true
        } label: {
            AiSurfaceCard(cornerRadius: 18) {
                HStack(spacing: 11) {
                    Image(systemName: "text.badge.plus")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(AiRedesignPalette.primaryAccent)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reflexión de la sesión")
                            .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        if hasNote, let note = w.reflectionNote {
                            Text(note)
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }

                    Spacer(minLength: 6)

                    Text(hasNote ? "Editar" : "Añadir")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 13)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Unified Activity Summary Card (Strain + 2x2 Metrics + Breakdown + RPE)

    private func unifiedActivitySummaryCard(
        w: EffortEventItem,
        phys: (
            isStrengthKind: Bool,
            isCyclingKind: Bool,
            muscularPct: Int,
            cardioPct: Int,
            muscularLoadDelta: Int,
            muscularBefore: Int,
            muscularAfter: Int,
            muscularStatusLabel: String,
            cardiacLoadDelta: Int,
            cardiacBefore: Int,
            cardiacAfter: Int,
            cardiacStatusLabel: String,
            muscleShares: [MuscleShareEntry],
            dominantRegionTitle: String,
            dominantRegionPct: Int,
            anaerobicPct: Int,
            anaerobicPts: Int,
            highAeroPct: Int,
            highAeroPts: Int,
            lowAeroPct: Int,
            lowAeroPts: Int
        ),
        activeSec: Int,
        totalSec: Int
    ) -> some View {
        let strainInfo = strainLevelInfo(w.strainPct)
        let dist = w.distanceKm
        let avgSpeedKmh: Double? = {
            guard let d = dist, d > 0.05, activeSec > 10 else { return nil }
            return d / (Double(activeSec) / 3600.0)
        }()

        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                // Header: Esfuerzo de la actividad + big score + status pill + circular icon
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Esfuerzo de la actividad")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)

                        HStack(alignment: .center, spacing: 10) {
                            Text("\(w.strainPct)")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)

                            Text(strainInfo.label)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundColor(strainInfo.fg)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .background(Capsule().fill(strainInfo.bg))
                        }
                    }

                    Spacer()

                    ZStack {
                        Circle()
                            .fill(strainInfo.bg)
                            .frame(width: 44, height: 44)
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(strainInfo.fg)
                    }
                }

                // 2-Column Nested Metrics Grid
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10)
                    ],
                    spacing: 10
                ) {
                    nestedMetricBox(label: "Duración", value: formatClockDuration(seconds: activeSec), unit: nil)
                    nestedMetricBox(label: "FC media", value: w.avgHrBpm > 0 ? "\(w.avgHrBpm)" : "—", unit: w.avgHrBpm > 0 ? "ppm" : nil)
                    nestedMetricBox(label: "Energía en actividad", value: w.kcal > 0 ? "\(w.kcal)" : "—", unit: w.kcal > 0 ? "kcal" : nil)
                    nestedMetricBox(
                        label: "Energía total",
                        value: (w.totalKcal ?? 0) > 0 ? "\(w.totalKcal!)" : (w.kcal > 0 ? "\(w.kcal)" : "—"),
                        unit: ((w.totalKcal ?? 0) > 0 || w.kcal > 0) ? "kcal" : nil
                    )

                    if let d = dist, d > 0.05 {
                        nestedMetricBox(
                            label: "Distancia",
                            value: String(format: "%.2f", locale: Locale(identifier: "es_ES"), d),
                            unit: "km"
                        )
                    }
                    if let spd = avgSpeedKmh {
                        nestedMetricBox(
                            label: "Velocidad media",
                            value: String(format: "%.1f", locale: Locale(identifier: "es_ES"), spd),
                            unit: "km/h"
                        )
                    }
                    if let elev = w.elevationM, elev >= 1 {
                        nestedMetricBox(label: "Desnivel positivo", value: "\(Int(elev.rounded()))", unit: "m")
                    }
                    if totalSec > activeSec + 30 {
                        nestedMetricBox(label: "Duración total", value: formatClockDuration(seconds: totalSec), unit: nil)
                    }
                }

                // Desglose del entrenamiento (Muscular / Cardio dual progress bar)
                if phys.isStrengthKind || !(w.loggedExercises?.isEmpty ?? true) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("Desglose del entrenamiento")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("\(phys.muscularPct)% Muscular · \(phys.cardioPct)% Cardio")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }

                        GeometryReader { geo in
                            let wBar = max(geo.size.width, 1)
                            let musFrac = CGFloat(min(max(phys.muscularPct, 0), 100)) / 100.0
                            HStack(spacing: 0) {
                                Rectangle()
                                    .fill(DetailSemanticColors.recoveryGreen)
                                    .frame(width: wBar * musFrac)
                                Rectangle()
                                    .fill(DetailSemanticColors.sleepBlue)
                            }
                            .clipShape(Capsule())
                        }
                        .frame(height: 6.5)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                }

                // Esfuerzo percibido (1–10) interactive row
                Button {
                    AppHaptics.selection()
                    showRPESheet = true
                } label: {
                    HStack(spacing: 8) {
                        Text("Esfuerzo percibido (1–10)")
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)

                        Button {
                            showRPEInfoAlert = true
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.system(size: 13))
                                .foregroundColor(AiRedesignPalette.textMuted)
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        if let rpe = w.rpe {
                            Text("\(rpe) / 10")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                        } else {
                            Text("Registrar")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
    }

    private func nestedMetricBox(label: String, value: String, unit: String?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(ImprovingFont.caption(12))
                .foregroundColor(AiRedesignPalette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 18.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let unit {
                    Text(unit)
                        .font(ImprovingFont.caption(13))
                        .fontWeight(.medium)
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
    }

    // MARK: - 4. Músculos Card

    private func musclesCard(
        w: EffortEventItem,
        phys: (
            isStrengthKind: Bool,
            isCyclingKind: Bool,
            muscularPct: Int,
            cardioPct: Int,
            muscularLoadDelta: Int,
            muscularBefore: Int,
            muscularAfter: Int,
            muscularStatusLabel: String,
            cardiacLoadDelta: Int,
            cardiacBefore: Int,
            cardiacAfter: Int,
            cardiacStatusLabel: String,
            muscleShares: [MuscleShareEntry],
            dominantRegionTitle: String,
            dominantRegionPct: Int,
            anaerobicPct: Int,
            anaerobicPts: Int,
            highAeroPct: Int,
            highAeroPts: Int,
            lowAeroPct: Int,
            lowAeroPts: Int
        )
    ) -> some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Músculos")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Text("Carga +\(phys.muscularLoadDelta) · \(phys.muscularStatusLabel)")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.emeraldPillFg)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                }

                VStack(alignment: .leading, spacing: 11) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(phys.muscleShares.isEmpty ? "Desglose muscular" : "Desglose muscular · \(phys.dominantRegionTitle)")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        Text(phys.muscleShares.isEmpty ? "—" : "\(phys.dominantRegionPct)%")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                    }

                    if phys.muscleShares.isEmpty {
                        Text("Añade tus ejercicios para calcular el reparto muscular real de esta sesión.")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    } else {
                        ForEach(Array(phys.muscleShares.enumerated()), id: \.element.id) { idx, share in
                            let barColor: Color = {
                                if idx == 0 { return DetailSemanticColors.recoveryGreen }
                                if idx == 1 { return DetailSemanticColors.sleepBlue }
                                if idx == 2 { return DetailSemanticColors.sleepBlue.opacity(0.65) }
                                return AiRedesignPalette.textMuted
                            }()
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(share.muscle.rawValue)
                                        .font(ImprovingFont.caption(13))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                    Spacer()
                                    Text("\(share.sharePct)%")
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(AiRedesignPalette.trackFill).frame(height: 5.5)
                                        Capsule()
                                            .fill(barColor)
                                            .frame(width: max(8, geo.size.width * CGFloat(share.sharePct) / 100.0), height: 5.5)
                                    }
                                }
                                .frame(height: 6)
                            }
                        }
                    }
                }
                .padding(13)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
            }
            .padding(16)
        }
    }

    // MARK: - 5. Ejercicios Card

    private func exercisesCard(w: EffortEventItem) -> some View {
        let dark = (colorScheme == .dark)
        let exercises = w.loggedExercises ?? []
        let totalSets = exercises.reduce(0) { $0 + $1.sets.filter(\.completed).count }
        let totalVol = Int(exercises.reduce(0.0) { $0 + $1.totalVolumeKg }.rounded())

        let timedSets: [(exerciseName: String, setNumber: Int, set: WorkoutExerciseSetEntry, offsetSec: Int)] = exercises.flatMap { ex in
            ex.sets.enumerated().compactMap { idx, s in
                guard let off = s.workoutOffsetStartSec else { return nil }
                return (ex.name, idx + 1, s, off)
            }
        }.sorted { $0.offsetSec < $1.offsetSec }

        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Ejercicios")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    if !exercises.isEmpty {
                        let summary = totalVol > 0
                            ? "\(exercises.count) ejercicios · \(totalSets) series · \(totalVol) kg"
                            : "\(exercises.count) ejercicios · \(totalSets) series"
                        Text(summary)
                            .font(ImprovingFont.caption(12))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }

                if !timedSets.isEmpty {
                    let totalDurSec = max(w.totalDurationSec ?? (w.durationMin * 60), (timedSets.last?.offsetSec ?? 60) + 60, 60)
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Image(systemName: "timeline.selection")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                            Text("LÍNEA TEMPORAL VBT")
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Spacer()
                            Text("Toca una serie")
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(AiRedesignPalette.textMuted)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(AiRedesignPalette.trackFill).frame(height: 8)
                                ForEach(timedSets, id: \.set.id) { item in
                                    let frac = min(max(Double(item.offsetSec) / Double(totalDurSec), 0.0), 0.96)
                                    let rir = item.set.vbtTelemetry?.estimatedRir ?? 2
                                    let dotColor: Color = rir <= 1 ? DetailSemanticColors.hrCoral : (rir == 2 ? DetailSemanticColors.strainWarm : DetailSemanticColors.recoveryGreen)
                                    Button {
                                        AppHaptics.selection()
                                        inspectedFinishedSet = InspectedFinishedSetContext(
                                            exerciseName: item.exerciseName,
                                            setNumber: item.setNumber,
                                            setEntry: item.set
                                        )
                                    } label: {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(dotColor)
                                            .frame(width: 8, height: 16)
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: CGFloat(frac) * max(geo.size.width - 10, 1))
                                }
                            }
                        }
                        .frame(height: 18)
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                }

                if exercises.isEmpty {
                    Text(
                        store.isAIEnabled
                            ? "Registra los ejercicios, series, peso y repeticiones para calcular los músculos trabajados y la carga muscular con IA."
                            : "Registra los ejercicios, series, peso y repeticiones para calcular tus músculos y carga muscular."
                    )
                    .font(ImprovingFont.caption(13))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
                } else {
                    VStack(spacing: 10) {
                        ForEach(exercises) { ex in
                            VStack(alignment: .leading, spacing: 9) {
                                HStack(alignment: .center, spacing: 6) {
                                    Text(ex.name)
                                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                        .lineLimit(2)
                                    Spacer(minLength: 4)
                                    Button {
                                        AppHaptics.selection()
                                        editingExercise = ex
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                            .frame(width: 28, height: 28)
                                            .background(Circle().fill(AiRedesignPalette.card))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        AppHaptics.selection()
                                        pendingDeleteExercise = ex
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundColor(DetailSemanticColors.hrCoral)
                                            .frame(width: 28, height: 28)
                                            .background(Circle().fill(DetailSemanticColors.hrCoral.opacity(0.12)))
                                    }
                                    .buttonStyle(.plain)
                                    .confirmationDialog(
                                        "¿Eliminar este ejercicio?",
                                        isPresented: Binding(
                                            get: { pendingDeleteExercise?.id == ex.id },
                                            set: { if !$0 { pendingDeleteExercise = nil } }
                                        ),
                                        titleVisibility: .visible
                                    ) {
                                        Button("Eliminar ejercicio", role: .destructive) {
                                            let next = exercises.filter { $0.id != ex.id }
                                            store.saveWorkoutExercises(workoutId: w.id, dateIso: w.dateIso, exercises: next)
                                            pendingDeleteExercise = nil
                                        }
                                        Button("Cancelar", role: .cancel) { pendingDeleteExercise = nil }
                                    }
                                }

                                // Set pills (horizontal scrollable row matching mockup pills `40 kg × 6`, `40 kg × 5`)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 7) {
                                        ForEach(Array(ex.sets.enumerated()), id: \.element.id) { idx, s in
                                            Button {
                                                AppHaptics.selection()
                                                inspectedFinishedSet = InspectedFinishedSetContext(
                                                    exerciseName: ex.name,
                                                    setNumber: idx + 1,
                                                    setEntry: s
                                                )
                                            } label: {
                                                HStack(spacing: 4) {
                                                    Text(formatCompactSetChip(set: s, mode: ex.trackingMode))
                                                        .font(.system(size: 12, weight: .medium, design: .rounded))
                                                        .monospacedDigit()
                                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                                    if s.hasVbtDetails {
                                                        Circle()
                                                            .fill(DetailSemanticColors.recoveryGreen)
                                                            .frame(width: 5, height: 5)
                                                    }
                                                }
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5.5)
                                                .background(Capsule().fill(AiRedesignPalette.card))
                                                .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .padding(13)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AiRedesignPalette.nestedTile))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                        }
                    }
                }

                // Bottom full-width primary CTA
                Button {
                    AppHaptics.selection()
                    showExerciseLoggerSheet = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: store.isAIEnabled ? "sparkles" : "plus")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(exercises.isEmpty
                             ? (store.isAIEnabled ? "Añadir ejercicios con IA" : "Añadir ejercicios")
                             : (store.isAIEnabled ? "Añadir más ejercicios con IA" : "Añadir más ejercicios"))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                    }
                    .foregroundColor(dark ? Color(hex: 0x06101B) : .white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
    }

    private func formatCompactSetChip(set: WorkoutExerciseSetEntry, mode: ExerciseTrackingMode) -> String {
        let wStr: String = {
            if set.weightKg <= 0 { return "Corporal" }
            if set.weightKg.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(set.weightKg)) kg"
            }
            return String(format: "%.1f kg", locale: Locale(identifier: "es_ES"), set.weightKg)
        }()
        if mode == .time {
            let sec = set.durationSeconds ?? 0
            let tStr = sec >= 60 ? "\(sec / 60):\(String(format: "%02d", sec % 60))" : "\(sec) s"
            return "\(wStr) · \(tStr)"
        }
        return "\(wStr) × \(set.reps ?? 0)"
    }

    // MARK: - 6. Corazón Card (HR Curve + Zones + Optional Cardio Focus & HRR)

    private func heartCard(
        w: EffortEventItem,
        phys: (
            isStrengthKind: Bool,
            isCyclingKind: Bool,
            muscularPct: Int,
            cardioPct: Int,
            muscularLoadDelta: Int,
            muscularBefore: Int,
            muscularAfter: Int,
            muscularStatusLabel: String,
            cardiacLoadDelta: Int,
            cardiacBefore: Int,
            cardiacAfter: Int,
            cardiacStatusLabel: String,
            muscleShares: [MuscleShareEntry],
            dominantRegionTitle: String,
            dominantRegionPct: Int,
            anaerobicPct: Int,
            anaerobicPts: Int,
            highAeroPct: Int,
            highAeroPts: Int,
            lowAeroPct: Int,
            lowAeroPts: Int
        ),
        hrSamples: [TimedBiometricPoint],
        minHr: Int?,
        maxHr: Int?,
        zoneSeconds6: [Int]?,
        zoneBounds: (rhr: Int, maxHr: Int, z1Low: Int, z2Low: Int, z3Low: Int, z4Low: Int, z5Low: Int),
        hrrVal: Double?
    ) -> some View {
        let forceHoursInZones = (w.activeDurationSec ?? (w.durationMin * 60)) >= 3600
        let resolvedAvgHr: Int? = {
            if !hrSamples.isEmpty {
                return Int((hrSamples.map(\.value).reduce(0.0, +) / Double(hrSamples.count)).rounded())
            }
            return w.avgHrBpm > 0 ? w.avgHrBpm : nil
        }()
        let peakSample = hrSamples.max(by: { $0.value < $1.value })
        let peakTimeLabel: String? = peakSample.map { pt in
            if let ep = pt.epochSec, ep > 0 {
                return AppFormatters.hhmmString(from: Date(timeIntervalSince1970: TimeInterval(ep)))
            }
            let mod = ((pt.minuteOfDay % 1440) + 1440) % 1440
            return String(format: "%02d:%02d", mod / 60, mod % 60)
        }

        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Corazón")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Text("Carga +\(phys.cardiacLoadDelta) · \(phys.cardiacStatusLabel)")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                }

                // Nested HR Chart tile
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Frecuencia cardíaca")
                            .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        if let mx = maxHr {
                            Text(peakTimeLabel.map { "Pico \(mx) · \($0)" } ?? "Pico \(mx) ppm")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(DetailSemanticColors.hrCoral)
                        }
                    }

                    let hrSummaryParts: [String] = [
                        resolvedAvgHr.map { "Prom. \($0)" },
                        minHr.map { "Mín. \($0)" },
                        maxHr.map { "Máx. \($0) ppm" }
                    ].compactMap { $0 }
                    if !hrSummaryParts.isEmpty {
                        Text(hrSummaryParts.joined(separator: " · "))
                            .font(ImprovingFont.caption(12))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }

                    if hrSamples.count >= 2 {
                        WorkoutZoneColoredHRChart(
                            samples: hrSamples,
                            zoneBounds: zoneBounds,
                            timeRange: w.timeRange,
                            hrrPeakEpochSec: w.hrRecoveryPeakEpochSec ?? hrrPeakEpochFallback(w: w, zoneBounds: zoneBounds),
                            hrr1MinBpm: hrrVal
                        )
                        .frame(height: 186)
                    } else {
                        Text("No hay muestras detalladas de frecuencia cardíaca registradas para esta sesión.")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .padding(.vertical, 6)
                    }
                }
                .padding(13)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                // Nested Zonas de frecuencia cardíaca tile
                if let z6 = zoneSeconds6 {
                    let totalSec = max(z6.reduce(0, +), 1)
                    let specs: [(label: String, sec: Int, color: Color)] = [
                        ("Z0", z6[0], DetailSemanticColors.sleepBlue.opacity(0.85)),
                        ("Z1", z6[1], DetailSemanticColors.sleepBlue),
                        ("Z2", z6[2], DetailSemanticColors.recoveryGreen),
                        ("Z3", z6[3], DetailSemanticColors.strainWarm),
                        ("Z4", z6[4], DetailSemanticColors.hrCoral.opacity(0.85)),
                        ("Z5", z6[5], DetailSemanticColors.hrCoral)
                    ]

                    VStack(alignment: .leading, spacing: 9) {
                        Text("Zonas de frecuencia cardíaca")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)

                        ForEach(Array(specs.enumerated()), id: \.offset) { _, spec in
                            let frac = Double(spec.sec) / Double(totalSec)
                            let pct = Int((frac * 100.0).rounded())
                            HStack(spacing: 10) {
                                Text(spec.label)
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .frame(width: 24, alignment: .leading)

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(AiRedesignPalette.trackFill).frame(height: 6)
                                        if spec.sec > 0 {
                                            Capsule()
                                                .fill(spec.color)
                                                .frame(width: max(5, geo.size.width * CGFloat(frac)), height: 6)
                                        }
                                    }
                                }
                                .frame(height: 6)

                                Text("\(pct)% · \(formatZoneDuration(seconds: spec.sec, forceHours: forceHoursInZones))")
                                    .font(ImprovingFont.caption(12))
                                    .monospacedDigit()
                                    .foregroundColor(spec.sec > 0 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                                    .frame(width: 82, alignment: .trailing)
                            }
                        }
                    }
                    .padding(13)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                }

                // Optional HRR tile when HRR recovery drop is present
                if let hrrVal {
                    let eval = WhoopPhysiologyEngine.standardizeHrRecovery(hrrVal, profile: store.userProfile)
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Recuperación de FC (1 min)")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text("\(Int(hrrVal.rounded())) ppm")
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text("· \(eval.categoryTitle)")
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(eval.activeColor)
                            }
                        }
                        Spacer()
                        if let pk = w.hrRecoveryPeakHrBpm {
                            Text("Pico \(pk) ppm")
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(AiRedesignPalette.card))
                        }
                    }
                    .padding(13)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                }
            }
            .padding(16)
        }
    }

    private func hrrPeakEpochFallback(
        w: EffortEventItem,
        zoneBounds: (rhr: Int, maxHr: Int, z1Low: Int, z2Low: Int, z3Low: Int, z4Low: Int, z5Low: Int)
    ) -> Int64? {
        guard let samples = w.hrSamples, samples.count >= 2 else { return nil }
        let totalSec = max(w.totalDurationSec ?? (w.durationMin * 60), 60)
        let endEp = w.startEpochSec.map { $0 + Int64(totalSec) }
        return WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
            workoutHrSamples: samples,
            postWorkoutHrSamples: [],
            workoutEndEpochSec: endEp,
            rhrBpm: Double(zoneBounds.rhr),
            maxHrBpm: Double(zoneBounds.maxHr)
        )?.peakEpochSec
    }

    // MARK: - 7. Splits Card (GPS Endurance Workouts)

    private func splitsCard(
        w: EffortEventItem,
        splits: [WorkoutSplitItem],
        zoneBounds: (rhr: Int, maxHr: Int, z1Low: Int, z2Low: Int, z3Low: Int, z4Low: Int, z5Low: Int)
    ) -> some View {
        let maxSpeed = max(splits.map(\.avgSpeedKmh).max() ?? 1.0, 1.0)
        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Splits")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)

                HStack {
                    Text("km").frame(width: 34, alignment: .leading)
                    Text("Duración").frame(width: 62, alignment: .leading)
                    Text("km/h").frame(maxWidth: .infinity, alignment: .leading)
                    Text("ppm").frame(width: 44, alignment: .trailing)
                }
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(AiRedesignPalette.textMuted)

                ForEach(splits) { sp in
                    let barFrac = CGFloat(min(max(sp.avgSpeedKmh / maxSpeed, 0.22), 1.0))
                    let hrColor: Color = {
                        guard let hr = sp.avgHrBpm else { return AiRedesignPalette.textMuted }
                        if hr >= zoneBounds.z4Low { return DetailSemanticColors.hrCoral }
                        if hr >= zoneBounds.z3Low { return DetailSemanticColors.strainWarm }
                        return DetailSemanticColors.recoveryGreen
                    }()

                    HStack(spacing: 8) {
                        Text(formatSplitKm(sp.cumulativeKm))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 34, alignment: .leading)

                        Text(formatClockDuration(seconds: sp.durationSec))
                            .font(ImprovingFont.body(14))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 62, alignment: .leading)

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(AiRedesignPalette.bluePillBg)
                                    .frame(width: max(54, geo.size.width * barFrac), height: 24)
                                Text(String(format: "%.1f", locale: Locale(identifier: "es_ES"), sp.avgSpeedKmh))
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                    .padding(.leading, 8)
                            }
                        }
                        .frame(height: 24)

                        Text(sp.avgHrBpm.map { "\($0)" } ?? "—")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(hrColor)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }
            .padding(16)
        }
    }
}

private struct WorkoutScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - Edit Workout Sheet (Nordic Light & OLED Dark)

private struct WorkoutEditSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let workout: EffortEventItem
    let onClose: () -> Void

    @State private var titleDraft: String = ""
    @State private var categoryDraft: String = "Cardio"
    @State private var timeRangeDraft: String = ""
    @State private var durationDraft: String = ""
    @State private var kcalDraft: String = ""
    @State private var avgHrDraft: String = ""
    @State private var distanceDraft: String = ""

    private var categories: [String] {
        let base = ["Cardio", "Fuerza", "Carrera", "Ciclismo", "Natación", "HIIT", "Movilidad", "Actividad"]
        let current = workout.categoryLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !current.isEmpty && !base.contains(current) {
            return [current] + base
        }
        return base
    }

    var body: some View {
        let _ = colorScheme
        let dark = (colorScheme == .dark)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Nombre de la sesión")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                TextField("Ej: Entrenamiento de fuerza tradicional", text: $titleDraft)
                                    .font(ImprovingFont.body(14.5))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .padding(11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                            }

                            HStack {
                                Text("Categoría")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Spacer()
                                Picker("Categoría", selection: $categoryDraft) {
                                    ForEach(categories, id: \.self) { c in Text(c).tag(c) }
                                }
                                .pickerStyle(.menu)
                                .tint(AiRedesignPalette.primaryAccent)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Horario (ej. 18:52 - 20:13)")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                TextField("18:52 - 20:13", text: $timeRangeDraft)
                                    .font(ImprovingFont.body(14))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .padding(11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                            }

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                fieldBox("Duración (min)", text: $durationDraft)
                                fieldBox("Energía activa (kcal)", text: $kcalDraft)
                                fieldBox("FC media (ppm)", text: $avgHrDraft)
                                fieldBox("Distancia (km)", text: $distanceDraft, decimal: true)
                            }
                        }
                        .padding(16)
                    }

                    Button {
                        saveEdits()
                    } label: {
                        Text("Guardar cambios y recalcular esfuerzo")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(dark ? Color(hex: 0x06150C) : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Editar entrenamiento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
            .onAppear {
                titleDraft = workout.title
                let trimmedCat = workout.categoryLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                categoryDraft = categories.contains(trimmedCat) ? trimmedCat : "Cardio"
                timeRangeDraft = workout.timeRange
                durationDraft = "\(workout.durationMin)"
                kcalDraft = "\(workout.kcal)"
                avgHrDraft = workout.avgHrBpm > 0 ? "\(workout.avgHrBpm)" : ""
                distanceDraft = workout.distanceKm.map { String(format: "%.2f", $0) } ?? ""
            }
        }
    }

    private func fieldBox(_ title: String, text: Binding<String>, decimal: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(AiRedesignPalette.textSecondary)
            TextField("0", text: text)
                .keyboardType(decimal ? .decimalPad : .numberPad)
                .keyboardDoneToolbar()
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textPrimary)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
        }
    }

    private func saveEdits() {
        let cleanTitle = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? workout.title : titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRange = timeRangeDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? workout.timeRange : timeRangeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let dur = max(1, Int(durationDraft) ?? workout.durationMin)
        let kcal = max(0, Int(kcalDraft) ?? workout.kcal)
        let hr = max(0, Int(avgHrDraft) ?? 0)
        let dist = Double(distanceDraft.replacingOccurrences(of: ",", with: "."))

        var updated = workout
        updated.title = cleanTitle
        updated.categoryLabel = categoryDraft
        updated.timeRange = cleanRange
        updated.durationMin = dur
        if dur != workout.durationMin {
            updated.activeDurationSec = dur * 60
            updated.totalDurationSec = max(updated.totalDurationSec ?? (dur * 60), dur * 60)
        }
        updated.kcal = kcal
        updated.avgHrBpm = hr
        updated.distanceKm = (dist ?? 0) > 0 ? dist : nil
        updated.dateIso = workout.dateIso ?? store.selectedDateIso

        store.updateWorkout(updated, originalDateIso: workout.dateIso)
        onClose()
    }
}
