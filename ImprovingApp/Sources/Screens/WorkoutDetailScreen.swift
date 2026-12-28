import SwiftUI
import MapKit
import AppleWatchReader

struct WorkoutDetailScreen: View {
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
        let rangeClean = w.timeRange.replacingOccurrences(of: " - ", with: " – ")
        return "\(datePart) · \(rangeClean)"
    }

    private func formatCompactDateSubtitle(_ w: EffortEventItem) -> String {
        let iso = w.dateIso ?? store.selectedDateIso
        let startPart = w.timeRange.components(separatedBy: "-").first?.trimmingCharacters(in: .whitespaces) ?? ""
        guard let dt = AppFormatters.parseIsoDay(iso) else { return "\(iso) \(startPart)" }
        let dStr = AppFormatters.dMMMMyyyy.string(from: dt)
        return startPart.isEmpty ? dStr : "\(dStr) a las \(startPart)"
    }

    private func strainDescription(_ pct: Int) -> String {
        switch pct {
        case ..<25: return "Esta actividad genera una carga baja"
        case 25..<55: return "Esta actividad genera una carga moderada"
        case 55..<78: return "Esta actividad genera una carga alta"
        default: return "Esta actividad genera una carga muy intensa"
        }
    }

    private func sportVisualTheme(for w: EffortEventItem) -> (icon: String, accent: Color, glowA: Color, glowB: Color, subtitle: String) {
        let low = "\(w.title) \(w.categoryLabel)".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
        if w.categoryLabel == "Fuerza" || low.contains("fuerza") || low.contains("strength") || low.contains("pesa") || low.contains("core") {
            return ("figure.strengthtraining.traditional", Color(hex: 0xF59E0B), Color(hex: 0xD97706), Color(hex: 0xFBBF24), w.title)
        }
        if w.categoryLabel == "Ciclismo" || low.contains("bici") || low.contains("ciclismo") || low.contains("cycling") {
            return ("figure.outdoor.cycle", Color(hex: 0x8B5CF6), Color(hex: 0x7C3AED), Color(hex: 0xA78BFA), w.title)
        }
        if w.categoryLabel == "Carrera" || low.contains("carrera") || low.contains("run") {
            return ("figure.run", Color(hex: 0x22C55E), Color(hex: 0x16A34A), Color(hex: 0x4ADE80), w.title)
        }
        if low.contains("nataci") || low.contains("swim") {
            return ("figure.pool.swim", Color(hex: 0x38BDF8), Color(hex: 0x0284C7), Color(hex: 0x7DD3FC), w.title)
        }
        if low.contains("hiit") {
            return ("flame.fill", Color(hex: 0xF97316), Color(hex: 0xEA580C), Color(hex: 0xFB923C), w.title)
        }
        let st = WorkoutSportStyle.resolve(title: w.title, category: w.categoryLabel)
        return (st.icon, st.fg, st.fg, st.fg.opacity(0.7), w.categoryLabel)
    }

    var body: some View {
        let w = liveWorkout
        let iso = w.dateIso ?? store.selectedDateIso
        let daySummary = store.activeHistory[iso]
        let phys = store.workoutPhysiologyDetail(for: w)
        let zoneBounds = store.userKarvonenZoneBoundaries(for: iso)
        let theme = sportVisualTheme(for: w)
        let hasRoute = (w.routePoints?.count ?? 0) >= 2
        let stickyThreshold: CGFloat = hasRoute ? -190 : -110

        let activeSec = w.activeDurationSec ?? (w.durationMin * 60)
        let totalSec = max(w.totalDurationSec ?? activeSec, activeSec)

        // Strictly real HR samples — reconciled 1:1 with Mín. / Máx. so chart and header tiles NEVER contradict each other!
        let hrSamples = w.hrSamples ?? []
        let sampleMinHr = hrSamples.map(\.value).min().map { Int($0.rounded()) }
        let sampleMaxHr = hrSamples.map(\.value).max().map { Int($0.rounded()) }
        let minHrVal: Int? = sampleMinHr ?? w.minHrBpm
        let maxHrVal: Int? = sampleMaxHr ?? w.maxHrBpm

        // Bevel-style peak-anchored HRR (live on-the-fly upgrade if cached workout predates peak-anchored sync!)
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

        // Strictly real zone seconds Z0..Z5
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
                VStack(alignment: .leading, spacing: 20) {
                    // Scroll offset reader for sticky top bar
                    GeometryReader { geo in
                        Color.clear
                            .preference(key: WorkoutScrollOffsetKey.self, value: geo.frame(in: .named("workoutDetailScroll")).minY)
                    }
                    .frame(height: 0)

                    // 1. HERO HEADER (MapKit Route for Outdoor OR Radiant Sport Glow for Indoor/Strength)
                    heroHeaderSection(w: w, theme: theme, hasRoute: hasRoute)

                    // MAIN BODY SECTIONS
                    VStack(alignment: .leading, spacing: 22) {
                        // 2. REFLEXIÓN
                        reflectionSection(w: w)

                        // 3. DETALLES DEL ENTRENAMIENTO + GRÁFICAS
                        workoutDetailsSection(
                            w: w,
                            phys: phys,
                            activeSec: activeSec,
                            totalSec: totalSec
                        )

                        // 4. ESFUERZO PERCIBIDO (RPE 1–10)
                        perceivedExertionSection(w: w)

                        if phys.isStrengthKind {
                            // Strength order (exact match to screenshots 3–7): Músculos -> Ejercicios -> Corazón
                            musclesSection(w: w, phys: phys)
                            exercisesSection(w: w)
                            heartSection(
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
                            // Cycling / Endurance order (exact match to screenshots 9–13): Corazón -> Músculos -> Splits
                            heartSection(
                                w: w,
                                phys: phys,
                                hrSamples: hrSamples,
                                minHr: minHrVal,
                                maxHr: maxHrVal,
                                zoneSeconds6: zoneSeconds6,
                                zoneBounds: zoneBounds,
                                hrrVal: hrrVal
                            )
                            musclesSection(w: w, phys: phys)
                            if let splits = w.splits, !splits.isEmpty {
                                splitsSection(w: w, splits: splits, zoneBounds: zoneBounds)
                            }
                            if let exs = w.loggedExercises, !exs.isEmpty {
                                exercisesSection(w: w)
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
            .background(BevelColors.canvas.ignoresSafeArea())

            // Floating Glass Navigation Header (Matches Screenshots 1–13)
            floatingNavBar(w: w, showStickyTitle: showStickyTitle)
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

    // MARK: - 0. Floating Top Bar

    private func floatingNavBar(w: EffortEventItem, showStickyTitle: Bool) -> some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.black.opacity(0.45)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
            }
            .buttonStyle(.plain)

            if showStickyTitle {
                VStack(alignment: .leading, spacing: 1) {
                    Text(w.title)
                        .font(ImprovingFont.cardTitle(15))
                        .foregroundColor(BevelColors.textPrimary)
                        .lineLimit(1)
                    Text(formatCompactDateSubtitle(w))
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textSecondary)
                        .lineLimit(1)
                }
                .transition(.opacity)
            }

            Spacer(minLength: 4)

            HStack(spacing: 0) {
                Button {
                    AppHaptics.selection()
                    showShareSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white)
                        .frame(width: 42, height: 38)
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
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 42, height: 38)
                }
            }
            .background(Capsule().fill(Color.black.opacity(0.45)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(
            showStickyTitle
                ? BevelColors.canvas.opacity(0.92)
                : Color.clear
        )
        .animation(.easeInOut(duration: 0.18), value: showStickyTitle)
    }

    // MARK: - 1. Hero Header (MapKit Outdoor OR Warm Glowing Badge Indoor/Strength)

    private func heroHeaderSection(
        w: EffortEventItem,
        theme: (icon: String, accent: Color, glowA: Color, glowB: Color, subtitle: String),
        hasRoute: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasRoute, let pts = w.routePoints {
                let coords = pts.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                ZStack(alignment: .bottom) {
                    WorkoutRouteMapCanvas(coordinates: coords, interactive: false)
                        .frame(height: 290)
                        .overlay(
                            LinearGradient(
                                colors: [
                                    Color.black.opacity(0.35),
                                    .clear,
                                    BevelColors.canvas.opacity(0.75),
                                    BevelColors.canvas
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    HStack(alignment: .bottom) {
                        sportGlowingBadge(icon: theme.icon, glowA: theme.glowA, glowB: theme.glowB)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 8) {
                            if let loc = w.locationName, !loc.isEmpty {
                                HStack(spacing: 5) {
                                    Image(systemName: "location.fill")
                                        .font(.system(size: 10.5))
                                    Text(loc)
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight(.medium)
                                        .lineLimit(1)
                                }
                                .foregroundColor(.white.opacity(0.92))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Color.black.opacity(0.58)))
                            }

                            Button {
                                AppHaptics.selection()
                                showFullMapSheet = true
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "map")
                                        .font(.system(size: 12, weight: .semibold))
                                    Text("Ver")
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.semibold)
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Color.black.opacity(0.62)))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                }
            } else {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: [theme.glowA.opacity(0.24), theme.glowB.opacity(0.06), BevelColors.canvas],
                        startPoint: .topLeading,
                        endPoint: .bottom
                    )
                    .frame(height: 142)

                    sportGlowingBadge(icon: theme.icon, glowA: theme.glowA, glowB: theme.glowB)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 6)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(theme.subtitle)
                    .font(ImprovingFont.caption(13.5))
                    .fontWeight(.semibold)
                    .foregroundColor(theme.accent)

                Text(w.title)
                    .font(ImprovingFont.displayLarge(28))
                    .foregroundColor(BevelColors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Image(systemName: "calendar")
                            .font(.system(size: 12.5))
                            .foregroundColor(BevelColors.textMuted)
                            .frame(width: 16)
                        Text(formatDateAndTimeRow(w))
                            .font(ImprovingFont.body(13.5))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textSecondary)
                    }

                    if let src = w.sourceName, !src.isEmpty {
                        let uSrc = src.uppercased()
                        let srcIcon: String = {
                            if uSrc.contains("WATCH") { return "applewatch" }
                            if uSrc.contains("HELIO") || uSrc.contains("AMAZFIT") || uSrc.contains("WHOOP") || uSrc.contains("ZEPP") {
                                return "waveform.path.ecg"
                            }
                            return "iphone"
                        }()
                        HStack(spacing: 7) {
                            Image(systemName: srcIcon)
                                .font(.system(size: 12.5))
                                .foregroundColor(BevelColors.textMuted)
                                .frame(width: 16)
                            Text(src)
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                    }
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
        }
    }

    private func sportGlowingBadge(icon: String, glowA: Color, glowB: Color) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [glowB, glowA],
                        center: .center,
                        startRadius: 4,
                        endRadius: 30
                    )
                )
                .frame(width: 56, height: 56)
                .shadow(color: glowA.opacity(0.65), radius: 14, y: 2)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1.2))
            Image(systemName: icon)
                .font(.system(size: 23, weight: .bold))
                .foregroundColor(.white)
        }
    }

    // MARK: - 2. Reflexión

    private func reflectionSection(w: EffortEventItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Reflexión")
                    .font(ImprovingFont.sectionTitle(18))
                    .foregroundColor(BevelColors.textPrimary)
                Spacer()
                Button {
                    AppHaptics.selection()
                    showReflectionSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 12, weight: .semibold))
                        Text((w.reflectionNote?.isEmpty == false) ? "Editar" : "Añadir")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.semibold)
                    }
                    .foregroundColor(BevelColors.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(BevelColors.card))
                    .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
            }

            Button {
                showReflectionSheet = true
            } label: {
                if let note = w.reflectionNote, !note.isEmpty {
                    Text(note)
                        .font(ImprovingFont.body(14.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("Escribe cómo te has sentido...")
                        .font(ImprovingFont.body(14.5))
                        .foregroundColor(BevelColors.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 3. Detalles del entrenamiento + Gráficas + Esfuerzo + Grid + Desglose

    private func workoutDetailsSection(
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
        let dist = w.distanceKm
        let avgSpeedKmh: Double? = {
            guard let d = dist, d > 0.05, activeSec > 10 else { return nil }
            return d / (Double(activeSec) / 3600.0)
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Detalles del entrenamiento")
                    .font(ImprovingFont.sectionTitle(18))
                    .foregroundColor(BevelColors.textPrimary)
                Spacer()
                Button {
                    AppHaptics.selection()
                    showChartsSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chart.xyaxis.line")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Gráficas")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.semibold)
                    }
                    .foregroundColor(BevelColors.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(BevelColors.card))
                    .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
            }

            // Card A: Esfuerzo de la actividad (Circular sweep gauge matching screenshots 1 & 8)
            BevelCard(cornerRadius: 20) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.10), lineWidth: 5.5)
                        Circle()
                            .trim(from: 0, to: CGFloat(min(max(Double(w.strainPct) / 100.0, 0.04), 1.0)))
                            .stroke(
                                AngularGradient(
                                    colors: [Color(hex: 0xFBBF24), Color(hex: 0xF97316), Color(hex: 0xEA580C)],
                                    center: .center,
                                    startAngle: .degrees(-90),
                                    endAngle: .degrees(270)
                                ),
                                style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                        Text("\(w.strainPct)")
                            .font(ImprovingFont.cardTitle(17))
                            .monospacedDigit()
                            .foregroundColor(Color(hex: 0xF97316))
                    }
                    .frame(width: 52, height: 52)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Esfuerzo de la actividad")
                            .font(ImprovingFont.cardTitle(15.5))
                            .foregroundColor(BevelColors.textPrimary)
                        Text(strainDescription(w.strainPct))
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
            }

            // Card B: 2-Column Core Metrics Grid (exact Bevel layout from screenshots 2 & 9)
            BevelCard(cornerRadius: 20) {
                LazyVGrid(
                    columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                    alignment: .leading,
                    spacing: 16
                ) {
                    metricCell(label: "Duración de\nla actividad", value: formatClockDuration(seconds: activeSec), unit: nil)
                    metricCell(label: "Duración total", value: formatClockDuration(seconds: totalSec), unit: nil)

                    if let d = dist, d > 0.05 {
                        metricCell(
                            label: "Distancia",
                            value: String(format: "%.2f", locale: Locale(identifier: "es_ES"), d),
                            unit: "km"
                        )
                    }
                    if let spd = avgSpeedKmh {
                        metricCell(
                            label: "Velocidad media",
                            value: String(format: "%.1f", locale: Locale(identifier: "es_ES"), spd),
                            unit: "km/h"
                        )
                    }

                    metricCell(
                        label: "FC media",
                        value: w.avgHrBpm > 0 ? "\(w.avgHrBpm)" : "—",
                        unit: w.avgHrBpm > 0 ? "ppm" : nil
                    )

                    if let elev = w.elevationM, elev >= 1 {
                        metricCell(label: "Desnivel positivo", value: "\(Int(elev.rounded()))", unit: "m")
                    }

                    metricCell(
                        label: "Energía en actividad",
                        value: w.kcal > 0 ? "\(w.kcal)" : "—",
                        unit: w.kcal > 0 ? "kcal" : nil
                    )

                    if let totK = w.totalKcal, totK > 0 {
                        metricCell(label: "Energía total", value: "\(totK)", unit: "kcal")
                    }
                }
                .padding(18)
            }

            // Card C: Desglose del entrenamiento (Muscular vs Cardio ring — shown for Strength / Hybrid workouts!)
            if phys.isStrengthKind || !(w.loggedExercises?.isEmpty ?? true) {
                BevelCard(cornerRadius: 20) {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                Image(systemName: "chart.pie.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(BevelColors.textMuted)
                                Text("Desglose del entrenamiento")
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                            HStack(spacing: 26) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Muscular")
                                        .font(ImprovingFont.cardTitle(14.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text("\(phys.muscularPct) %")
                                        .font(ImprovingFont.sectionTitle(18))
                                        .monospacedDigit()
                                        .foregroundColor(Color(hex: 0xF97316))
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Cardio")
                                        .font(ImprovingFont.cardTitle(14.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text("\(phys.cardioPct) %")
                                        .font(ImprovingFont.sectionTitle(18))
                                        .monospacedDigit()
                                        .foregroundColor(Color(hex: 0xC4B5FD))
                                }
                            }
                        }
                        Spacer()
                        // Dual-color breakdown ring
                        ZStack {
                            Circle()
                                .stroke(Color(hex: 0xC4B5FD), lineWidth: 7.5)
                            if phys.muscularPct > 0 {
                                Circle()
                                    .trim(from: 0, to: CGFloat(phys.muscularPct) / 100.0)
                                    .stroke(Color(hex: 0xF97316), style: StrokeStyle(lineWidth: 7.5, lineCap: .butt))
                                    .rotationEffect(.degrees(-90))
                            }
                        }
                        .frame(width: 60, height: 60)
                    }
                    .padding(16)
                }
            }
        }
    }

    private func metricCell(label: String, value: String, unit: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(ImprovingFont.body(13))
                .foregroundColor(BevelColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(ImprovingFont.displayLarge(23))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textPrimary)
                if let unit {
                    Text(unit)
                        .font(ImprovingFont.body(13.5))
                        .foregroundColor(BevelColors.textSecondary)
                }
            }
        }
    }

    // MARK: - 4. Esfuerzo percibido (RPE Gauge 1–10)

    private func perceivedExertionSection(w: EffortEventItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Esfuerzo percibido")
                    .font(ImprovingFont.sectionTitle(18))
                    .foregroundColor(BevelColors.textPrimary)
                Spacer()
                Button {
                    showRPEInfoAlert = true
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 16))
                        .foregroundColor(BevelColors.textSecondary)
                }
                .buttonStyle(.plain)
            }

            Button {
                AppHaptics.selection()
                showRPESheet = true
            } label: {
                BevelCard(cornerRadius: 20) {
                    HStack(spacing: 14) {
                        rpeDialGauge(rpe: w.rpe)
                            .frame(width: 66, height: 66)

                        VStack(alignment: .leading, spacing: 3) {
                            if let rpe = w.rpe {
                                let info = WorkoutRPEDescriptor.info(for: rpe)
                                Text(info.title)
                                    .font(ImprovingFont.cardTitle(16))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text(info.subtitle)
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text("Registrar esfuerzo percibido")
                                    .font(ImprovingFont.cardTitle(15.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Toca para valorar de 1 a 10 cómo sentiste esta sesión.")
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .multilineTextAlignment(.leading)
                            }
                        }

                        Spacer(minLength: 4)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .padding(16)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func rpeDialGauge(rpe: Int?) -> some View {
        let fraction = rpe.map { CGFloat($0) / 10.0 } ?? 0
        let accent = rpe.map { WorkoutRPEDescriptor.info(for: $0).color } ?? BevelColors.textMuted
        return ZStack {
            Circle()
                .trim(from: 0.14, to: 0.86)
                .stroke(Color.white.opacity(0.10), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(90))
            if fraction > 0 {
                Circle()
                    .trim(from: 0.14, to: 0.14 + 0.72 * fraction)
                    .stroke(
                        AngularGradient(
                            colors: [Color(hex: 0x60A5FA), Color(hex: 0xFBBF24), Color(hex: 0xF97316), Color(hex: 0xEF4444)],
                            center: .center,
                            startAngle: .degrees(135),
                            endAngle: .degrees(405)
                        ),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round)
                    )
                    .rotationEffect(.degrees(90))
            }
            Text(rpe.map { "\($0)" } ?? "—")
                .font(ImprovingFont.displayLarge(22))
                .monospacedDigit()
                .foregroundColor(accent)

            HStack {
                Text("1")
                Spacer()
                Text("10")
            }
            .font(.system(size: 9, weight: .semibold))
            .foregroundColor(BevelColors.textMuted)
            .padding(.horizontal, 12)
            .offset(y: 26)
        }
    }

    // MARK: - 5. Músculos (Carga muscular + Desglose muscular)

    private func musclesSection(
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
        let muscleColor = phys.isStrengthKind ? Color(hex: 0xF59E0B) : Color(hex: 0x22C55E)

        return VStack(alignment: .leading, spacing: 12) {
            Text("Músculos")
                .font(ImprovingFont.sectionTitle(18))
                .foregroundColor(BevelColors.textPrimary)

            // Card A: Carga muscular + sparkline delta
            loadDeltaSparklineCard(
                icon: "dumbbell.fill",
                title: "Carga muscular",
                delta: phys.muscularLoadDelta,
                status: phys.muscularStatusLabel,
                beforeVal: phys.muscularBefore,
                afterVal: phys.muscularAfter
            )

            // Card B: Desglose muscular (exact match to screenshots 3 & 12)
            BevelCard(cornerRadius: 20) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "chart.pie.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(BevelColors.textMuted)
                                Text("Desglose muscular")
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                            Text(phys.muscleShares.isEmpty ? "No hay datos" : phys.dominantRegionTitle)
                                .font(ImprovingFont.displayLarge(22))
                                .foregroundColor(phys.muscleShares.isEmpty ? BevelColors.textMuted : BevelColors.textPrimary)
                            Text(phys.muscleShares.isEmpty ? "Carga total" : "\(phys.dominantRegionPct)% de la carga total")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        Spacer()
                        ZStack {
                            Circle()
                                .stroke(Color.white.opacity(0.09), lineWidth: 7.5)
                            if !phys.muscleShares.isEmpty {
                                Circle()
                                    .trim(from: 0, to: CGFloat(min(max(Double(phys.dominantRegionPct) / 100.0, 0.08), 1.0)))
                                    .stroke(muscleColor, style: StrokeStyle(lineWidth: 7.5, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                            }
                        }
                        .frame(width: 62, height: 62)
                    }

                    if phys.muscleShares.isEmpty {
                        HStack(spacing: 12) {
                            Circle().fill(Color.white.opacity(0.08)).frame(width: 24, height: 24)
                            Text("—").foregroundColor(BevelColors.textMuted)
                            Capsule().fill(Color.white.opacity(0.08)).frame(height: 8)
                            Text("—%").font(ImprovingFont.caption(13)).foregroundColor(BevelColors.textMuted)
                        }
                    } else {
                        VStack(spacing: 11) {
                            ForEach(phys.muscleShares) { share in
                                HStack(spacing: 10) {
                                    MuscleMiniThumbnailView(muscle: share.muscle, color: muscleColor)
                                        .scaleEffect(0.74)
                                        .frame(width: 30, height: 30)

                                    Text(share.muscle.rawValue)
                                        .font(ImprovingFont.cardTitle(14))
                                        .foregroundColor(BevelColors.textPrimary)
                                        .lineLimit(1)
                                        .frame(width: 112, alignment: .leading)

                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.white.opacity(0.08)).frame(height: 8)
                                            Capsule()
                                                .fill(muscleColor)
                                                .frame(width: max(10, geo.size.width * CGFloat(share.sharePct) / 100.0), height: 8)
                                        }
                                    }
                                    .frame(height: 8)

                                    Text("\(share.sharePct) %")
                                        .font(ImprovingFont.body(13.5))
                                        .monospacedDigit()
                                        .foregroundColor(BevelColors.textSecondary)
                                        .frame(width: 40, alignment: .trailing)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    // MARK: - 6. Ejercicios (Strength Empty State Matching Screenshot 4 + Populated AI List)

    private func exercisesSection(w: EffortEventItem) -> some View {
        let exercises = w.loggedExercises ?? []

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Ejercicios")
                    .font(ImprovingFont.sectionTitle(18))
                    .foregroundColor(BevelColors.textPrimary)
                Spacer()
                if !exercises.isEmpty {
                    Button {
                        AppHaptics.selection()
                        showExerciseLoggerSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                            Text("Añadir")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(BevelColors.indigoEnd))
                    }
                    .buttonStyle(.plain)
                }
            }

            if exercises.isEmpty {
                // Exact Bevel empty-state card with subtle skeleton preview + "+ Añadir ejercicios" CTA
                ZStack {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 16).fill(BevelColors.card.opacity(0.55)).frame(height: 68)
                            RoundedRectangle(cornerRadius: 16).fill(BevelColors.card.opacity(0.55)).frame(height: 68)
                        }
                        RoundedRectangle(cornerRadius: 18).fill(BevelColors.card.opacity(0.45)).frame(height: 112)
                    }
                    .opacity(0.55)

                    VStack(spacing: 10) {
                        Text("Añadir detalles del ejercicio")
                            .font(ImprovingFont.sectionTitle(17))
                            .foregroundColor(BevelColors.textPrimary)

                        Text(
                            store.isAIEnabled
                                ? "Registra los ejercicios, series, repeticiones o tiempo y peso de este entrenamiento para que la IA detecte los músculos y tu carga muscular."
                                : "Registra los ejercicios, series, repeticiones o tiempo y peso de este entrenamiento para calcular tus músculos y carga muscular."
                        )
                            .font(ImprovingFont.body(13))
                            .foregroundColor(BevelColors.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 14)

                        Button {
                            AppHaptics.selection()
                            showExerciseLoggerSheet = true
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "plus")
                                    .font(.system(size: 13.5, weight: .bold))
                                Text("Añadir ejercicios")
                                    .font(ImprovingFont.cardTitle(14.5))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color.white.opacity(0.22)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 18)
                }
            } else {
                VStack(spacing: 10) {
                    // Summary strip
                    let totalSets = exercises.reduce(0) { $0 + $1.sets.filter(\.completed).count }
                    let totalVol = exercises.reduce(0.0) { $0 + $1.totalVolumeKg }
                    let totalTut = exercises.reduce(0) { $0 + $1.totalDurationSeconds }
                    HStack(spacing: 10) {
                        exerciseStatPill(title: "Ejercicios", value: "\(exercises.count)")
                        exerciseStatPill(title: "Series", value: "\(totalSets)")
                        if totalVol > 0 {
                            exerciseStatPill(title: "Volumen", value: "\(Int(totalVol.rounded())) kg")
                        }
                        if totalTut > 0 {
                            exerciseStatPill(title: "Tiempo", value: formatClockDuration(seconds: totalTut))
                        }
                    }

                    // Workout Timeline Strip showing exact moments when live VBT sets were recorded!
                    let timedSets: [(exerciseName: String, setNumber: Int, set: WorkoutExerciseSetEntry, offsetSec: Int)] = exercises.flatMap { ex in
                        ex.sets.enumerated().compactMap { idx, s in
                            guard let off = s.workoutOffsetStartSec else { return nil }
                            return (ex.name, idx + 1, s, off)
                        }
                    }.sorted { $0.offsetSec < $1.offsetSec }

                    if !timedSets.isEmpty {
                        let totalDurSec = max(w.totalDurationSec ?? (w.durationMin * 60), (timedSets.last?.offsetSec ?? 60) + 60, 60)
                        BevelCard(cornerRadius: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Image(systemName: "timeline.selection")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(BevelColors.skyBlue)
                                    Text("LÍNEA TEMPORAL DE SERIES EN EL ENTRENO")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(BevelColors.textMuted)
                                    Spacer()
                                    Text("Toca una serie")
                                        .font(ImprovingFont.caption(10.5))
                                        .foregroundColor(BevelColors.textMuted)
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(BevelColors.cardSubtle)
                                            .frame(height: 10)
                                        ForEach(timedSets, id: \.set.id) { item in
                                            let frac = min(max(Double(item.offsetSec) / Double(totalDurSec), 0.0), 0.96)
                                            let rir = item.set.vbtTelemetry?.estimatedRir ?? 2
                                            let dotColor: Color = rir <= 1 ? BevelColors.coralHigh : (rir == 2 ? BevelColors.amberStart : BevelColors.emeraldEnd)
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
                                                    .frame(width: 8, height: 18)
                                            }
                                            .buttonStyle(.plain)
                                            .offset(x: CGFloat(frac) * max(geo.size.width - 10, 1))
                                        }
                                    }
                                }
                                .frame(height: 20)

                                HStack {
                                    Text("00:00")
                                    Spacer()
                                    Text(formatClockDuration(seconds: totalDurSec / 2))
                                    Spacer()
                                    Text(formatClockDuration(seconds: totalDurSec))
                                }
                                .font(ImprovingFont.microLabel(9))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textMuted)
                            }
                            .padding(12)
                        }
                    }

                    ForEach(exercises) { ex in
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(ex.name)
                                                .font(ImprovingFont.cardTitle(15.5))
                                                .foregroundColor(BevelColors.textPrimary)
                                            if ex.detectedByAI && store.isAIEnabled {
                                                Image(systemName: "sparkles")
                                                    .font(.system(size: 11, weight: .bold))
                                                    .foregroundColor(BevelColors.amberStart)
                                            }
                                        }
                                        Text(ex.trackingMode == .time ? "Series por tiempo" : "Series por repeticiones")
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                    Spacer()
                                    HStack(spacing: 6) {
                                        Button {
                                            editingExercise = ex
                                        } label: {
                                            Image(systemName: "pencil")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(BevelColors.textSecondary)
                                                .frame(width: 30, height: 30)
                                                .background(Circle().fill(BevelColors.cardSubtle))
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            pendingDeleteExercise = ex
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(BevelColors.coralHigh)
                                                .frame(width: 30, height: 30)
                                                .background(Circle().fill(BevelColors.coralHigh.opacity(0.12)))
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
                                            Button("Cancelar", role: .cancel) {
                                                pendingDeleteExercise = nil
                                            }
                                        } message: {
                                            Text("Se eliminará «\(ex.name)» junto con sus series y telemetría VBT de esta sesión.")
                                        }
                                    }
                                }

                                // Muscle tags detected by AI
                                if !ex.muscleBreakdown.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 6) {
                                            ForEach(ex.muscleBreakdown) { m in
                                                Text("\(m.muscle.rawValue) \(m.sharePct)%")
                                                    .font(ImprovingFont.caption(11))
                                                    .fontWeight(.semibold)
                                                    .foregroundColor(m.isPrimary ? BevelColors.amberStart : BevelColors.textSecondary)
                                                    .padding(.horizontal, 9)
                                                    .padding(.vertical, 4)
                                                    .background(Capsule().fill(m.isPrimary ? BevelColors.amberSoftBg : BevelColors.cardSubtle))
                                            }
                                        }
                                    }
                                }

                                // Individual sets list (weight + reps OR time — clickable for full VBT set telemetry!)
                                VStack(spacing: 5) {
                                    ForEach(Array(ex.sets.enumerated()), id: \.element.id) { idx, s in
                                        Button {
                                            AppHaptics.selection()
                                            inspectedFinishedSet = InspectedFinishedSetContext(
                                                exerciseName: ex.name,
                                                setNumber: idx + 1,
                                                setEntry: s
                                            )
                                        } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack(spacing: 6) {
                                                    Text("Serie \(idx + 1)")
                                                        .font(ImprovingFont.caption(12))
                                                        .fontWeight(.semibold)
                                                        .foregroundColor(BevelColors.textPrimary)
                                                    if let off = s.workoutOffsetRangeLabel {
                                                        Text("Min \(off)")
                                                            .font(ImprovingFont.microLabel(9))
                                                            .monospacedDigit()
                                                            .foregroundColor(BevelColors.skyBlue)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 1.5)
                                                            .background(Capsule().fill(BevelColors.skySoftBg))
                                                    } else if let clk = s.clockTimeLabel {
                                                        Text(clk)
                                                            .font(ImprovingFont.microLabel(9))
                                                            .monospacedDigit()
                                                            .foregroundColor(BevelColors.textMuted)
                                                    }
                                                    Spacer()
                                                    Text(formatSetDisplay(set: s, mode: ex.trackingMode))
                                                        .font(ImprovingFont.cardTitle(13.5))
                                                        .monospacedDigit()
                                                        .foregroundColor(BevelColors.textPrimary)
                                                    if s.completed {
                                                        Image(systemName: "chevron.right")
                                                            .font(.system(size: 10, weight: .bold))
                                                            .foregroundColor(s.hasVbtDetails ? BevelColors.emeraldEnd : BevelColors.textMuted)
                                                    }
                                                }
                                                if let vbt = s.vbtTelemetry {
                                                    HStack(spacing: 8) {
                                                        Text(String(format: "%.2f m/s", vbt.meanConcentricVelMs))
                                                            .foregroundColor(BevelColors.emeraldEnd)
                                                        Text("ROM \(vbt.avgDepthPct)%")
                                                            .foregroundColor(vbt.partialRepsCount > 0 ? BevelColors.amberStart : BevelColors.periwinkleStart)
                                                        Text("RIR \(vbt.estimatedRir)")
                                                            .foregroundColor(BevelColors.amberStart)
                                                        if vbt.dualWristFusionUsed, let asym = vbt.avgAsymmetryPct {
                                                            Text(String(format: "Asim %.0f%%", abs(asym)))
                                                                .foregroundColor(abs(asym) >= 10 ? BevelColors.coralHigh : BevelColors.skyBlue)
                                                        }
                                                        Spacer()
                                                        Text(vbt.stimulusLabel)
                                                            .foregroundColor(BevelColors.textMuted)
                                                            .lineLimit(1)
                                                    }
                                                    .font(ImprovingFont.caption(10.5))
                                                    .monospacedDigit()
                                                }
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 7)
                                            .background(RoundedRectangle(cornerRadius: 9).fill(BevelColors.cardSubtle))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(14)
                        }
                    }

                    Button {
                        AppHaptics.selection()
                        showExerciseLoggerSheet = true
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: store.isAIEnabled ? "sparkles" : "plus")
                            Text(store.isAIEnabled ? "Añadir más ejercicios con IA" : "Añadir más ejercicios")
                        }
                        .font(ImprovingFont.cardTitle(14))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(BevelColors.indigoEnd))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func exerciseStatPill(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(ImprovingFont.cardTitle(14))
                .monospacedDigit()
                .foregroundColor(BevelColors.textPrimary)
            Text(title)
                .font(ImprovingFont.caption(10.5))
                .foregroundColor(BevelColors.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
    }

    private func formatSetDisplay(set: WorkoutExerciseSetEntry, mode: ExerciseTrackingMode) -> String {
        let weightStr: String = {
            if set.weightKg <= 0 { return "Peso corporal" }
            if set.weightKg.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(set.weightKg)) kg"
            }
            return String(format: "%.1f kg", locale: Locale(identifier: "es_ES"), set.weightKg)
        }()
        if mode == .time {
            let sec = set.durationSeconds ?? 0
            let timeStr = sec >= 60 ? "\(sec / 60):\(String(format: "%02d", sec % 60)) min" : "\(sec) s"
            return "\(weightStr) · \(timeStr)"
        } else {
            return "\(weightStr) × \(set.reps ?? 0) reps"
        }
    }

    // MARK: - 7. Corazón (Carga cardíaca, Curva FC, Zonas 5..0, Foco CV, RFC)

    private func heartSection(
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

        return VStack(alignment: .leading, spacing: 12) {
            Text("Corazón")
                .font(ImprovingFont.sectionTitle(18))
                .foregroundColor(BevelColors.textPrimary)

            // Card A: Carga cardíaca + delta sparkline
            loadDeltaSparklineCard(
                icon: "heart.circle",
                title: "Carga cardíaca",
                delta: phys.cardiacLoadDelta,
                status: phys.cardiacStatusLabel,
                beforeVal: phys.cardiacBefore,
                afterVal: phys.cardiacAfter
            )

            // Card B: Frecuencia cardíaca (Prom. / Mín. / Máx. + multi-zone colored line chart)
            BevelCard(cornerRadius: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 12.5))
                            .foregroundColor(BevelColors.textMuted)
                        Text("Frecuencia cardíaca")
                            .font(ImprovingFont.body(14))
                            .foregroundColor(BevelColors.textSecondary)
                    }

                    let resolvedAvgHr: Int? = {
                        if !hrSamples.isEmpty {
                            return Int((hrSamples.map(\.value).reduce(0.0, +) / Double(hrSamples.count)).rounded())
                        }
                        return w.avgHrBpm > 0 ? w.avgHrBpm : nil
                    }()
                    HStack(spacing: 0) {
                        hrSummaryStat(label: "Prom.", value: resolvedAvgHr.map { "\($0)" } ?? "—")
                        hrSummaryStat(label: "Mín.", value: minHr.map { "\($0)" } ?? "—")
                        hrSummaryStat(label: "Máx.", value: maxHr.map { "\($0)" } ?? "—")
                    }

                    if hrSamples.count >= 2 {
                        WorkoutZoneColoredHRChart(
                            samples: hrSamples,
                            zoneBounds: zoneBounds,
                            timeRange: w.timeRange,
                            hrrPeakEpochSec: w.hrRecoveryPeakEpochSec ?? hrrPeakEpochFallback(w: w, zoneBounds: zoneBounds),
                            hrr1MinBpm: hrrVal
                        )
                        .frame(height: 194)
                    } else {
                        Text("No hay muestras detalladas de frecuencia cardíaca registradas para esta sesión.")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .padding(.vertical, 8)
                    }
                }
                .padding(16)
            }

            // Card C: Zonas de frecuencia cardíaca (5 -> 0 exact table matching screenshots 5, 6, 11)
            BevelCard(cornerRadius: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        Image(systemName: "list.clipboard")
                            .font(.system(size: 13))
                            .foregroundColor(BevelColors.textMuted)
                        Text("Zonas de frecuencia cardíaca")
                            .font(ImprovingFont.body(14))
                            .foregroundColor(BevelColors.textSecondary)
                    }

                    if let z6 = zoneSeconds6 {
                        let totalSec = max(z6.reduce(0, +), 1)
                        let specs: [(idx: Int, label: String, color: Color, rangeText: String)] = [
                            (5, "5", Color(hex: 0xEF4444), "≥ \(zoneBounds.z5Low)"),
                            (4, "4", Color(hex: 0xF97316), "\(zoneBounds.z4Low)–\(max(zoneBounds.z5Low - 1, zoneBounds.z4Low))"),
                            (3, "3", Color(hex: 0xF59E0B), "\(zoneBounds.z3Low)–\(max(zoneBounds.z4Low - 1, zoneBounds.z3Low))"),
                            (2, "2", Color(hex: 0x34D399), "\(zoneBounds.z2Low)–\(max(zoneBounds.z3Low - 1, zoneBounds.z2Low))"),
                            (1, "1", Color(hex: 0x5882FA), "\(zoneBounds.z1Low)–\(max(zoneBounds.z2Low - 1, zoneBounds.z1Low))"),
                            (0, "0", Color(hex: 0x93C5FD), "< \(zoneBounds.z1Low)")
                        ]

                        HStack {
                            Text("Zona").frame(width: 34, alignment: .leading)
                            Spacer()
                            Text("%").frame(width: 44, alignment: .leading)
                            Text("Duración").frame(width: 66, alignment: .leading)
                            Text("ppm").frame(width: 64, alignment: .trailing)
                        }
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textMuted)

                        ForEach(specs, id: \.idx) { spec in
                            let sec = z6[spec.idx]
                            let frac = Double(sec) / Double(totalSec)
                            let pct = Int((frac * 100.0).rounded())
                            let active = sec > 0

                            HStack(spacing: 8) {
                                Text(spec.label)
                                    .font(ImprovingFont.cardTitle(14))
                                    .foregroundColor(active ? BevelColors.textPrimary : BevelColors.textMuted)
                                    .frame(width: 16, alignment: .leading)

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.white.opacity(0.08)).frame(height: 8)
                                        if active {
                                            Capsule()
                                                .fill(spec.color)
                                                .frame(width: max(8, geo.size.width * CGFloat(frac)), height: 8)
                                        }
                                    }
                                }
                                .frame(height: 8)

                                Text("\(pct) %")
                                    .font(ImprovingFont.cardTitle(13.5))
                                    .monospacedDigit()
                                    .foregroundColor(active ? BevelColors.textPrimary : BevelColors.textMuted)
                                    .frame(width: 44, alignment: .leading)

                                Text(formatZoneDuration(seconds: sec, forceHours: forceHoursInZones))
                                    .font(ImprovingFont.body(13.5))
                                    .monospacedDigit()
                                    .foregroundColor(active ? BevelColors.textPrimary : BevelColors.textMuted)
                                    .frame(width: 66, alignment: .leading)

                                Text(spec.rangeText)
                                    .font(ImprovingFont.caption(12.5))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textSecondary)
                                    .frame(width: 64, alignment: .trailing)
                            }
                            .padding(.vertical, 2)
                        }
                    } else {
                        Text("No hay desglose por zonas Z0–Z5 registrado para esta sesión.")
                            .font(ImprovingFont.caption(13))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }
                .padding(16)
            }

            // Card D: Foco cardiovascular (exact match to screenshots 6, 7, 11)
            BevelCard(cornerRadius: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.heart")
                            .font(.system(size: 13))
                            .foregroundColor(BevelColors.textMuted)
                        Text("Foco cardiovascular")
                            .font(ImprovingFont.body(14))
                            .foregroundColor(BevelColors.textSecondary)
                    }

                    if zoneSeconds6 != nil {
                        HStack {
                            Text("Zona")
                            Spacer()
                            Text("%").frame(width: 48, alignment: .trailing)
                            Text("Pts").frame(width: 42, alignment: .trailing)
                        }
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textMuted)

                        cardioFocusRow(title: "Anaeróbico", pct: phys.anaerobicPct, pts: phys.anaerobicPts, color: Color(hex: 0xA855F7))
                        cardioFocusRow(title: "Aeró. alto", pct: phys.highAeroPct, pts: phys.highAeroPts, color: Color(hex: 0x60A5FA))
                        cardioFocusRow(title: "Aeró. bajo", pct: phys.lowAeroPct, pts: phys.lowAeroPts, color: Color(hex: 0x67E8F9))
                    } else {
                        Text("No hay muestras de FC suficientes para calcular el foco cardiovascular.")
                            .font(ImprovingFont.caption(13))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }
                .padding(16)
            }

            // Card E: Recuperación de frecuencia cardíaca (RFC — Bevel-style peak-anchored!)
            heartRateRecoveryCard(w: w, hrrVal: hrrVal, zoneBounds: zoneBounds)
        }
    }

    private func hrSummaryStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(ImprovingFont.caption(12.5))
                .foregroundColor(BevelColors.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(ImprovingFont.sectionTitle(21))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textPrimary)
                Text("ppm")
                    .font(ImprovingFont.body(13))
                    .foregroundColor(BevelColors.textPrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cardioFocusRow(title: String, pct: Int, pts: Int, color: Color) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(ImprovingFont.cardTitle(13.5))
                .foregroundColor(BevelColors.textPrimary)
                .frame(width: 82, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(BevelColors.chartTrackSubtle).frame(height: 8)
                    if pct > 0 {
                        Capsule()
                            .fill(color)
                            .frame(width: max(8, geo.size.width * CGFloat(pct) / 100.0), height: 8)
                    }
                }
            }
            .frame(height: 8)

            Text("\(pct) %")
                .font(ImprovingFont.cardTitle(13.5))
                .monospacedDigit()
                .foregroundColor(pct > 0 ? BevelColors.textPrimary : BevelColors.textMuted)
                .frame(width: 48, alignment: .trailing)

            Text("+\(pts)")
                .font(ImprovingFont.body(13.5))
                .monospacedDigit()
                .foregroundColor(BevelColors.textSecondary)
                .frame(width: 42, alignment: .trailing)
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

    private func heartRateRecoveryCard(
        w: EffortEventItem,
        hrrVal: Double?,
        zoneBounds: (rhr: Int, maxHr: Int, z1Low: Int, z2Low: Int, z3Low: Int, z4Low: Int, z5Low: Int)
    ) -> some View {
        let livePeak: PeakAnchoredHrrTelemetry? = {
            guard let samples = w.hrSamples, samples.count >= 2 else { return nil }
            let totalSec = max(w.totalDurationSec ?? (w.durationMin * 60), 60)
            let endEp = w.startEpochSec.map { $0 + Int64(totalSec) }
            return WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
                workoutHrSamples: samples,
                postWorkoutHrSamples: [],
                workoutEndEpochSec: endEp,
                rhrBpm: Double(zoneBounds.rhr),
                maxHrBpm: Double(zoneBounds.maxHr)
            )
        }()
        let resolvedPeakHr = w.hrRecoveryPeakHrBpm ?? livePeak?.peakHrBpm
        let resolvedAfter1m = w.hrRecoveryAfter1MinBpm ?? livePeak?.hrAt1MinBpm
        let resolvedHrr2 = w.hrRecovery2MinBpm ?? livePeak?.hrr2MinBpm

        let eval = hrrVal.map { WhoopPhysiologyEngine.standardizeHrRecovery($0, profile: store.userProfile) }
        let refEval = eval ?? WhoopPhysiologyEngine.standardizeHrRecovery(25.0, profile: store.userProfile)
        let labels = ["Deficiente", "Aceptable", "Bien", "Excelente", "Superior"]
        let ticks = refEval.labels
        let segColors: [Color] = [
            Color(hex: 0xEF4444),
            Color(hex: 0xF59E0B),
            Color(hex: 0x22C55E),
            Color(hex: 0x38BDF8),
            Color(hex: 0x8B5CF6)
        ]

        return BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.heart")
                        .font(.system(size: 13))
                        .foregroundColor(BevelColors.textMuted)
                    Text("Recuperación de frecuencia cardíaca")
                        .font(ImprovingFont.body(14))
                        .foregroundColor(BevelColors.textSecondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Diferencia de FC (1 min desde el pico)")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.textMuted)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(hrrVal.map { "\(Int($0.rounded()))" } ?? "—")
                            .font(ImprovingFont.displayLarge(24))
                            .monospacedDigit()
                            .foregroundColor(hrrVal != nil ? (eval?.activeColor ?? BevelColors.textPrimary) : BevelColors.textSecondary)
                        Text("ppm")
                            .font(ImprovingFont.body(14))
                            .foregroundColor(BevelColors.textSecondary)
                        if let e = eval {
                            Text("· \(e.categoryTitle)")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .foregroundColor(e.activeColor)
                        }
                        Spacer()
                        if let h2 = resolvedHrr2 {
                            Text("2 min: \(Int(h2.rounded())) ppm")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(BevelColors.chartTrackSubtle, in: Capsule())
                        }
                    }

                    if hrrVal != nil, let pk = resolvedPeakHr {
                        let dropText = resolvedAfter1m.map { "Pico real \(pk) ppm → \($0) ppm (+1 min)" } ?? "Anclada al pico real de \(pk) ppm"
                        HStack(spacing: 5) {
                            Image(systemName: "scope")
                                .font(.system(size: 10.5))
                                .foregroundColor(eval?.activeColor ?? BevelColors.greenPrimary)
                            Text("\(dropText) · independiente del fin del entreno")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .lineLimit(2)
                        }
                        .padding(.top, 2)
                    }
                }

                if hrrVal == nil {
                    Text("Los datos de RFC requieren llegar a la Zona 4")
                        .font(ImprovingFont.body(14))
                        .foregroundColor(BevelColors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 16)
                }

                // Age-standardized 5-segment scale (matching screenshot 7)
                VStack(spacing: 6) {
                    HStack(spacing: 4) {
                        ForEach(0..<5, id: \.self) { i in
                            let isActive = eval?.activeSegmentIndex == i
                            VStack(alignment: .leading, spacing: 5) {
                                Text(labels[i])
                                    .font(.system(size: 10, weight: isActive ? .bold : .medium))
                                    .foregroundColor(isActive ? segColors[i] : BevelColors.textMuted.opacity(hrrVal == nil ? 0.55 : 0.85))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)

                                RoundedRectangle(cornerRadius: 4)
                                    .fill(isActive ? segColors[i] : BevelColors.chartTrackSubtle.opacity(hrrVal == nil ? 0.65 : 1.0))
                                    .frame(height: 8)

                                Text(ticks[i])
                                    .font(ImprovingFont.caption(10.5))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textMuted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    Text("Los rangos están estandarizados según tu edad.")
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textMuted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 4)
                }
            }
            .padding(16)
        }
    }

    // MARK: - 8. Splits Table (Exact Match to Screenshot 13 — Real GPS Splits Only!)

    private func splitsSection(
        w: EffortEventItem,
        splits: [WorkoutSplitItem],
        zoneBounds: (rhr: Int, maxHr: Int, z1Low: Int, z2Low: Int, z3Low: Int, z4Low: Int, z5Low: Int)
    ) -> some View {
        let maxSpeed = max(splits.map(\.avgSpeedKmh).max() ?? 1.0, 1.0)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text("Splits")
                    .font(ImprovingFont.sectionTitle(18))
                    .foregroundColor(BevelColors.textPrimary)
                Spacer()
            }

            BevelCard(cornerRadius: 20) {
                VStack(spacing: 10) {
                    HStack {
                        Text("km").frame(width: 34, alignment: .leading)
                        Text("Duración").frame(width: 62, alignment: .leading)
                        Text("km/h").frame(maxWidth: .infinity, alignment: .leading)
                        Text("ppm").frame(width: 44, alignment: .trailing)
                    }
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(BevelColors.textMuted)

                    ForEach(splits) { sp in
                        let barFrac = CGFloat(min(max(sp.avgSpeedKmh / maxSpeed, 0.22), 1.0))
                        let hrColor: Color = {
                            guard let hr = sp.avgHrBpm else { return BevelColors.textMuted }
                            if hr >= zoneBounds.z4Low { return Color(hex: 0xF97316) }
                            if hr >= zoneBounds.z3Low { return Color(hex: 0xF59E0B) }
                            return Color(hex: 0x34D399)
                        }()

                        HStack(spacing: 8) {
                            Text(formatSplitKm(sp.cumulativeKm))
                                .font(ImprovingFont.cardTitle(14.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(width: 34, alignment: .leading)

                            Text(formatClockDuration(seconds: sp.durationSec))
                                .font(ImprovingFont.body(14.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(width: 62, alignment: .leading)

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color(hex: 0x3B82F6).opacity(0.24))
                                        .frame(width: max(54, geo.size.width * barFrac), height: 26)
                                    Text(String(format: "%.1f", locale: Locale(identifier: "es_ES"), sp.avgSpeedKmh))
                                        .font(ImprovingFont.cardTitle(14))
                                        .monospacedDigit()
                                        .foregroundColor(Color(hex: 0x60A5FA))
                                        .padding(.leading, 8)
                                }
                            }
                            .frame(height: 26)

                            Text(sp.avgHrBpm.map { "\($0)" } ?? "—")
                                .font(ImprovingFont.cardTitle(14.5))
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

    // MARK: - Shared Load Delta Sparkline Card (Carga muscular & Carga cardíaca — Screenshots 3, 4, 9, 12)

    private func loadDeltaSparklineCard(
        icon: String,
        title: String,
        delta: Int,
        status: String,
        beforeVal: Int,
        afterVal: Int
    ) -> some View {
        BevelCard(cornerRadius: 20) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: icon)
                            .font(.system(size: 12.5))
                            .foregroundColor(BevelColors.textMuted)
                        Text(title)
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Text("+\(delta)")
                        .font(ImprovingFont.displayLarge(26))
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                    Text(status)
                        .font(ImprovingFont.body(13))
                        .foregroundColor(BevelColors.textSecondary)
                }

                Spacer()

                // Smooth S-curve delta sparkline (beforeVal -> afterVal)
                VStack(spacing: 2) {
                    HStack {
                        Text("\(beforeVal)")
                            .font(ImprovingFont.caption(11))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textMuted)
                        Spacer()
                        Text("\(afterVal)")
                            .font(ImprovingFont.caption(11))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textMuted)
                    }

                    Canvas { ctx, sz in
                        let startPt = CGPoint(x: 6, y: afterVal > beforeVal ? sz.height - 6 : sz.height * 0.5)
                        let endPt = CGPoint(x: sz.width - 6, y: afterVal > beforeVal ? 6 : sz.height * 0.5)
                        let midX = sz.width * 0.5
                        var p = Path()
                        p.move(to: startPt)
                        p.addCurve(
                            to: endPt,
                            control1: CGPoint(x: midX, y: startPt.y),
                            control2: CGPoint(x: midX, y: endPt.y)
                        )
                        ctx.stroke(p, with: .color(BevelColors.textSecondary.opacity(0.55)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        ctx.fill(Path(ellipseIn: CGRect(x: startPt.x - 3, y: startPt.y - 3, width: 6, height: 6)), with: .color(BevelColors.textSecondary.opacity(0.65)))
                        ctx.fill(Path(ellipseIn: CGRect(x: endPt.x - 3.5, y: endPt.y - 3.5, width: 7, height: 7)), with: .color(BevelColors.textPrimary.opacity(0.85)))
                    }
                    .frame(width: 88, height: 34)
                }
                .frame(width: 92)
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

// MARK: - Edit Workout Sheet (Preserves ALL Telemetry, Exercises, Reflection & RPE!)

private struct WorkoutEditSheet: View {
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
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Nombre de la sesión").font(ImprovingFont.caption(12)).foregroundColor(BevelColors.textSecondary)
                                TextField("Ej: Entrenamiento de fuerza tradicional", text: $titleDraft)
                                    .font(ImprovingFont.body(14.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(11)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                            }

                            HStack {
                                Text("Categoría").font(ImprovingFont.caption(12)).foregroundColor(BevelColors.textSecondary)
                                Spacer()
                                Picker("Categoría", selection: $categoryDraft) {
                                    ForEach(categories, id: \.self) { c in Text(c).tag(c) }
                                }
                                .pickerStyle(.menu)
                                .tint(BevelColors.skyBlue)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Horario (ej. 18:52 - 20:13)").font(ImprovingFont.caption(12)).foregroundColor(BevelColors.textSecondary)
                                TextField("18:52 - 20:13", text: $timeRangeDraft)
                                    .font(ImprovingFont.body(14))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(11)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                            }

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                fieldBox("Duración (min)", text: $durationDraft)
                                fieldBox("Energía activa (kcal)", text: $kcalDraft)
                                fieldBox("FC media (ppm)", text: $avgHrDraft)
                                fieldBox("Distancia (km)", text: $distanceDraft, decimal: true)
                            }
                        }
                        .padding(15)
                    }

                    Button {
                        saveEdits()
                    } label: {
                        Text("Guardar cambios y recalcular esfuerzo")
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(BevelColors.emeraldEnd))
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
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
            Text(title).font(ImprovingFont.caption(11.5)).foregroundColor(BevelColors.textSecondary)
            TextField("0", text: text)
                .keyboardType(decimal ? .decimalPad : .numberPad)
                .keyboardDoneToolbar()
                .font(ImprovingFont.cardTitle(15))
                .monospacedDigit()
                .foregroundColor(BevelColors.textPrimary)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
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
