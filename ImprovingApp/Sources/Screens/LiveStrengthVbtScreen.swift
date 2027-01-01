import SwiftUI

// MARK: - Presentation Wrapper for Any Clicked Finished Set

struct InspectedFinishedSetContext: Identifiable, Equatable {
    let id: String
    let exerciseName: String
    let setNumber: Int
    let setEntry: WorkoutExerciseSetEntry

    init(exerciseName: String, setNumber: Int, setEntry: WorkoutExerciseSetEntry) {
        self.id = "\(exerciseName)_\(setEntry.id)"
        self.exerciseName = exerciseName
        self.setNumber = setNumber
        self.setEntry = setEntry
    }
}

// MARK: - In-App Live Workout Activity Banner (HoyScreen & FitnessScreen)

struct LiveWorkoutFloatingBanner: View {
    @Environment(\.isTabActive) private var isTabActive
    var store: ImprovingStore
    let onOpenLive: () -> Void

    @State private var pulse = false

    var body: some View {
        let unified = store.liveWorkout
        let live = store.liveStrengthSession
        let helioLive = store.helioLiveWorkout
        if unified.isActive {
            TimelineView(.periodic(from: .now, by: 1.0)) { ctx in
                let sec = isTabActive ? unified.activeElapsedSeconds(at: ctx.date) : unified.activeElapsedSeconds(at: Date())
                Button {
                    AppHaptics.selection()
                    store.openActiveLiveWorkout()
                } label: {
                    BevelCard(cornerRadius: 18) {
                        HStack(spacing: 10) {
                            ZStack {
                                Circle()
                                    .fill(BevelColors.emeraldEnd.opacity(0.26))
                                    .frame(width: 14, height: 14)
                                    .scaleEffect((pulse && isTabActive) ? 1.35 : 0.9)
                                Circle()
                                    .fill(BevelColors.emeraldEnd)
                                    .frame(width: 7, height: 7)
                            }
                            Image(systemName: unified.activity.sfSymbol)
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundColor(BevelColors.emeraldEnd)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("EN DIRECTO · \(unified.displayTitle.uppercased())")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.emeraldEnd)
                                    .lineLimit(1)
                                HStack(spacing: 7) {
                                    if let bpm = unified.latestHrBpm {
                                        Text("\(bpm) ppm · Z\(unified.liveZoneIndex)")
                                            .font(ImprovingFont.caption(11.5))
                                            .fontWeight(.bold)
                                            .foregroundColor(BevelColors.coralHigh)
                                    }
                                    if unified.effectiveDistanceMeters >= 20 {
                                        Text(String(format: "%.2f km", locale: AppFormatters.esLocale, unified.effectiveDistanceKm))
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(BevelColors.textSecondary)
                                    } else if unified.totalLoggedSetsCount > 0 {
                                        Text("\(unified.totalLoggedSetsCount) series")
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(BevelColors.amberStart)
                                    }
                                    if unified.isPaused {
                                        Text("Pausa")
                                            .font(ImprovingFont.caption(11))
                                            .foregroundColor(BevelColors.amberStart)
                                    }
                                }
                            }
                            Spacer()
                            Text(formatClockMMSS(sec))
                                .font(ImprovingFont.cardTitle(13.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        .padding(14)
                    }
                }
                .buttonStyle(.plain)
            }
            .onAppear {
                if isTabActive {
                    withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                }
            }
            .onChange(of: isTabActive) { _, active in
                if active {
                    withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                } else {
                    withAnimation(.linear(duration: 0.01)) { pulse = false }
                }
            }
        } else if helioLive.isActive && !live.isSessionActive {
            TimelineView(.periodic(from: .now, by: 1.0)) { ctx in
                let sec = isTabActive ? helioLive.activeElapsedSeconds(at: ctx.date) : helioLive.activeElapsedSeconds(at: Date())
                Button {
                    AppHaptics.selection()
                    store.openHelioLiveWorkout()
                } label: {
                    BevelCard(cornerRadius: 18) {
                        HStack(spacing: 10) {
                            ZStack {
                                Circle()
                                    .fill(BevelColors.emeraldEnd.opacity(0.26))
                                    .frame(width: 14, height: 14)
                                    .scaleEffect((pulse && isTabActive) ? 1.35 : 0.9)
                                Circle()
                                    .fill(BevelColors.emeraldEnd)
                                    .frame(width: 7, height: 7)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("EN DIRECTO · \(helioLive.selectedSport.rawValue.uppercased())")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.emeraldEnd)
                                    .lineLimit(1)
                                HStack(spacing: 8) {
                                    if let bpm = helioLive.latestHrBpm {
                                        Text("\(bpm) ppm")
                                            .font(ImprovingFont.caption(11.5))
                                            .fontWeight(.bold)
                                            .foregroundColor(BevelColors.coralHigh)
                                    }
                                    if helioLive.gpsTracker.distanceMeters >= 20 {
                                        Text(String(format: "%.2f km", helioLive.gpsTracker.distanceMeters / 1000.0))
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                    if helioLive.isPaused {
                                        Text("En pausa")
                                            .font(ImprovingFont.caption(11))
                                            .foregroundColor(BevelColors.amberStart)
                                    }
                                }
                            }
                            Spacer()
                            Text(formatClockMMSS(sec))
                                .font(ImprovingFont.cardTitle(13.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        .padding(14)
                    }
                }
                .buttonStyle(.plain)
            }
            .onAppear {
                if isTabActive {
                    withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                }
            }
            .onChange(of: isTabActive) { _, active in
                if active {
                    withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                } else {
                    withAnimation(.linear(duration: 0.01)) { pulse = false }
                }
            }
        } else if live.isSessionActive {
            Button(action: {
                AppHaptics.selection()
                onOpenLive()
            }) {
                BevelCard(cornerRadius: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(BevelColors.coralHigh.opacity(0.28))
                                    .frame(width: 14, height: 14)
                                    .scaleEffect((pulse && isTabActive) ? 1.35 : 0.9)
                                Circle()
                                    .fill(BevelColors.coralHigh)
                                    .frame(width: 7, height: 7)
                            }
                            Text("EN DIRECTO · \(live.workoutTitle.uppercased())")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.coralHigh)
                                .lineLimit(1)
                            Spacer()
                            if live.dualWristFusionActive {
                                Text("\(100 + max(live.watchSampleRateHz, 20)) Hz · 12 EJES")
                                    .font(ImprovingFont.microLabel(9))
                                    .foregroundColor(BevelColors.emeraldEnd)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(BevelColors.greenSoftBg))
                            }
                            Text(formatClockMMSS(live.elapsedSeconds))
                                .font(ImprovingFont.cardTitle(13.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(BevelColors.textMuted)
                        }

                        HStack(spacing: 10) {
                            HStack(spacing: 4) {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(BevelColors.coralHigh)
                                Text(live.liveHrBpm > 0 ? "\(live.liveHrBpm) lpm" : "-- lpm")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.bold)
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Z\(live.liveZoneIndex)")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.amberStart)
                            }

                            if live.liveActiveKcal > 0 {
                                Text("· \(live.liveActiveKcal) kcal")
                                    .font(ImprovingFont.caption(12))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textSecondary)
                            }

                            Spacer(minLength: 4)

                            if let rest = live.smartRest {
                                Text(rest.isReadyForNextSet ? "✓ Corazón listo" : "Descanso \(rest.currentHrBpm)→\(rest.targetReadyHrBpm)")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.bold)
                                    .monospacedDigit()
                                    .foregroundColor(rest.isReadyForNextSet ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(rest.isReadyForNextSet ? BevelColors.greenSoftBg : BevelColors.skySoftBg))
                            } else {
                                Text("\(live.selectedExerciseName) · \(live.currentSetReps.count) reps")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(13)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(BevelColors.coralHigh.opacity(0.45), lineWidth: 1.0)
                )
            }
            .buttonStyle(.plain)
            .onAppear {
                if isTabActive {
                    withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                }
            }
            .onChange(of: isTabActive) { _, active in
                if active {
                    withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                } else {
                    withAnimation(.linear(duration: 0.01)) { pulse = false }
                }
            }
        }
    }

    private func formatClockMMSS(_ sec: Int) -> String {
        let s = max(sec, 0)
        if s >= 3600 {
            return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

// MARK: - Full-Screen Live Strength VBT Screen (Phase 1 + Phase 3)

struct LiveStrengthVbtScreen: View {
    var store: ImprovingStore
    var embeddedInSheet: Bool = false
    var hideFinishActions: Bool = false
    let onClose: () -> Void

    @State private var exerciseInput: String = ""
    @State private var weightInput: Double = 60.0
    @State private var weightText: String = "60"
    @State private var inspectedSet: InspectedFinishedSetContext? = nil
    @State private var showDiscardConfirm: Bool = false
    @FocusState private var isExerciseFieldFocused: Bool
    @FocusState private var isWeightFieldFocused: Bool

    private static func formatWeightForInput(_ kg: Double) -> String {
        if kg <= 0 { return "0" }
        if kg.truncatingRemainder(dividingBy: 1.0) == 0 {
            return "\(Int(kg))"
        }
        return String(format: "%.1f", locale: AppFormatters.esLocale, kg)
    }

    private func commitWeightFromText() {
        let norm = weightText
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = min(max(Double(norm) ?? 0.0, 0.0), 500.0)
        let rounded = (parsed * 2.0).rounded() / 2.0
        weightInput = rounded
        weightText = Self.formatWeightForInput(rounded)
        live.configureExercise(name: exerciseInput, weightKg: rounded, store: store)
    }

    private var live: LiveStrengthSessionController { store.liveStrengthSession }

    var body: some View {
        if embeddedInSheet {
            vbtScrollContent
        } else {
            NavigationStack {
                vbtScrollContent
                    .navigationTitle(AppDistributionChannel.supportsProprietaryWearableProtocols
                                     ? "Modo Pro · VBT 200 Hz"
                                     : "Modo Pro · Movimiento")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Minimizar") {
                                onClose()
                            }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(role: .destructive) {
                                showDiscardConfirm = true
                            } label: {
                                Text("Descartar")
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(BevelColors.coralHigh)
                            }
                        }
                    }
            }
        }
    }

    private var vbtScrollContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                liveHeaderCard
                exerciseAndWeightCard
                livePhaseWaveformCard
                daily1RmLvpCard
                if let rest = live.smartRest {
                    smartHrrRestCard(rest)
                }
                biWristAsymmetryCard
                if !live.currentSetReps.isEmpty {
                    inProgressRepStripCard
                }
                completedSetsHistoryCard
                if !hideFinishActions {
                    actionFooterButtons
                }
            }
            .padding(16)
            .padding(.bottom, 28)
        }
        .background(BevelColors.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneToolbar()
        .onAppear {
            if !live.isSessionActive {
                live.startSession(title: "Fuerza funcional", fromWatch: false, store: store)
            } else {
                live.ensureWhoopImuStreamingIfConnected(store: store)
                live.recomputeDaily1RmEstimate(store: store)
            }
            exerciseInput = live.selectedExerciseName
            weightInput = live.selectedWeightKg
            weightText = Self.formatWeightForInput(live.selectedWeightKg)
        }
        .onChange(of: live.selectedWeightKg) { _, newW in
            if abs(weightInput - newW) >= 0.1 {
                weightInput = newW
                if !isWeightFieldFocused {
                    weightText = Self.formatWeightForInput(newW)
                }
            }
        }
        .onChange(of: live.isInterpretingExerciseWithAI) { wasRunning, isRunning in
            if wasRunning && !isRunning {
                exerciseInput = live.selectedExerciseName
                weightInput = live.selectedWeightKg
                weightText = Self.formatWeightForInput(live.selectedWeightKg)
            }
        }
        .onChange(of: live.selectedExerciseName) { _, newName in
                let trimmedInput = exerciseInput.trimmingCharacters(in: .whitespacesAndNewlines)
                if !newName.isEmpty && trimmedInput.isEmpty {
                    exerciseInput = newName
                }
            }
            .sheet(item: $inspectedSet) { ctx in
                CompletedSetVbtDetailSheet(
                    exerciseName: ctx.exerciseName,
                    setNumber: ctx.setNumber,
                    setEntry: ctx.setEntry,
                    onUpdateSet: { newW, newR in
                        live.updateRecordedSet(
                            exerciseName: ctx.exerciseName,
                            setId: ctx.setEntry.id,
                            newWeightKg: newW,
                            newReps: newR,
                            store: store
                        )
                        if let updatedEx = live.recordedExercises.first(where: { $0.name.lowercased() == ctx.exerciseName.lowercased() }),
                           let updatedSet = updatedEx.sets.first(where: { $0.id == ctx.setEntry.id }) {
                            inspectedSet = InspectedFinishedSetContext(
                                exerciseName: updatedEx.name,
                                setNumber: ctx.setNumber,
                                setEntry: updatedSet
                            )
                        }
                    },
                    onClose: { inspectedSet = nil }
                )
            }
            .confirmationDialog(
                "¿Descartar esta sesión en directo?",
                isPresented: $showDiscardConfirm,
                titleVisibility: .visible
            ) {
                Button("Descartar sesión", role: .destructive) {
                    live.discardLiveSession(store: store)
                    onClose()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text(AppDistributionChannel.supportsProprietaryWearableProtocols
                     ? "Se detendrá el sensor IMU 100 Hz de la WHOOP y se descartarán las series no guardadas."
                     : "Se detendrá la sesión en directo y se descartarán las series no guardadas.")
            }
    }

    // MARK: - 1. Live Telemetry & Dual Sensor Header

    private var liveHeaderCard: some View {
        BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(BevelColors.coralHigh)
                            .frame(width: 8, height: 8)
                        Text("EN DIRECTO")
                            .font(ImprovingFont.microLabel(10))
                            .foregroundColor(BevelColors.coralHigh)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(BevelColors.coralSoftBg))

                    Text(live.workoutTitle)
                        .font(ImprovingFont.cardTitle(14.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .lineLimit(1)

                    Spacer()

                    Text(formatClockMMSS(live.elapsedSeconds))
                        .font(ImprovingFont.sectionTitle(18))
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                }

                HStack(spacing: 10) {
                    liveMiniStat(
                        icon: "heart.fill",
                        color: BevelColors.coralHigh,
                        value: live.liveHrBpm > 0 ? "\(live.liveHrBpm) lpm" : "--",
                        sub: "Zona Z\(live.liveZoneIndex)"
                    )
                    liveMiniStat(
                        icon: "flame.fill",
                        color: BevelColors.amberStart,
                        value: live.liveActiveKcal > 0 ? "\(live.liveActiveKcal) kcal" : "--",
                        sub: "Activas"
                    )
                    liveMiniStat(
                        icon: "dumbbell.fill",
                        color: BevelColors.emeraldEnd,
                        value: "\(live.totalCompletedSetsCount)",
                        sub: "Series"
                    )
                }

                // Active Sensor Pills (Lab: WHOOP 4.0 100 Hz / Apple Watch / Helio Strap; App Store: Apple Watch + Standard BLE HR)
                HStack(spacing: 6) {
                    if AppDistributionChannel.supportsProprietaryWearableProtocols {
                        if store.helioConnected && !store.whoopConnected {
                            sensorStatusPill(
                                icon: "waveform.path.ecg",
                                label: store.helioLiveHrBpm.map { "Helio ♥ \($0) ppm" } ?? "Helio BLE activa",
                                active: true
                            )
                        } else {
                            sensorStatusPill(
                                icon: "waveform.path.ecg",
                                label: live.whoopImuStreaming ? "WHOOP 100 Hz (\(live.whoopPacketsReceived))" : (store.whoopConnected ? "WHOOP lista" : "WHOOP sin enlace"),
                                active: live.whoopImuStreaming
                            )
                        }
                    } else if store.helioConnected {
                        sensorStatusPill(
                            icon: "waveform.path.ecg",
                            label: store.helioLiveHrBpm.map { "BLE ♥ \($0) ppm" } ?? "Sensor BLE activo",
                            active: true
                        )
                    }
                    sensorStatusPill(
                        icon: "applewatch",
                        label: live.watchMotionActive ? "Watch \(max(live.watchSampleRateHz, 50)) Hz (\(live.watchPacketsReceived))" : (live.startedFromWatch ? "Watch en vivo" : "Watch en espera"),
                        active: live.watchMotionActive || live.startedFromWatch
                    )
                    if live.dualWristFusionActive {
                        Text("\(100 + max(live.watchSampleRateHz, 20)) Hz · 12E")
                            .font(ImprovingFont.microLabel(9))
                            .foregroundColor(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(BevelColors.emeraldEnd))
                    }
                }

                if AppDistributionChannel.supportsProprietaryWearableProtocols {
                    if !store.whoopConnected && (!store.helioConnected || store.whoopHasSavedStrap) {
                        Button {
                            AppHaptics.selection()
                            store.toggleWhoopScan()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                                    .font(.system(size: 11.5, weight: .bold))
                                Text("Conectar WHOOP 4.0 para activar 100 Hz")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.skyBlue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.skySoftBg))
                        }
                        .buttonStyle(.plain)
                    } else if store.whoopConnected && !live.whoopImuStreaming {
                        Button {
                            AppHaptics.selection()
                            live.ensureWhoopImuStreamingIfConnected(store: store)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 11.5, weight: .bold))
                                Text("Activar stream IMU 100 Hz en WHOOP")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.emeraldEnd)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.greenSoftBg))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - 2. AI Free-Text Exercise Interpreter + Load ("Sin catálogo cerrado: escribe cualquier ejercicio")

    private var exerciseAndWeightCard: some View {
        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: store.isAIEnabled ? "sparkles" : "figure.strengthtraining.traditional")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(store.isAIEnabled ? BevelColors.periwinkleStart : BevelColors.emeraldEnd)
                    Text(store.isAIEnabled ? "EJERCICIO LIBRE CON IA Y CARGA" : "EJERCICIO Y CARGA")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    if let prof = live.activeAiProfile {
                        Text(prof.usedLiveAI ? "IA ACTIVA" : "BIOMECÁNICA")
                            .font(ImprovingFont.microLabel(8.5))
                            .foregroundColor(prof.usedLiveAI ? BevelColors.periwinkleStart : BevelColors.emeraldEnd)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(prof.usedLiveAI ? BevelColors.periwinkleStart.opacity(0.16) : BevelColors.greenSoftBg))
                    }
                }

                HStack(spacing: 8) {
                    TextField("Ej: Press inclinado máquina 60kg fuerza…", text: $exerciseInput)
                        .font(ImprovingFont.cardTitle(14.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .focused($isExerciseFieldFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            live.interpretExerciseWithAI(query: exerciseInput, store: store, forceRefresh: true)
                            exerciseInput = live.selectedExerciseName
                            weightInput = live.selectedWeightKg
                            weightText = Self.formatWeightForInput(live.selectedWeightKg)
                        }
                        .onChange(of: isExerciseFieldFocused) { _, focused in
                            if !focused {
                                let trimmed = exerciseInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmed.isEmpty,
                                   trimmed.lowercased() != live.selectedExerciseName.lowercased() {
                                    live.configureExercise(name: trimmed, weightKg: weightInput, store: store)
                                    exerciseInput = live.selectedExerciseName
                                }
                            }
                        }
                        .padding(11)
                        .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))

                    if store.isAIEnabled {
                        Button {
                            AppHaptics.selection()
                            live.interpretExerciseWithAI(query: exerciseInput, store: store, forceRefresh: true)
                            exerciseInput = live.selectedExerciseName
                            weightInput = live.selectedWeightKg
                            weightText = Self.formatWeightForInput(live.selectedWeightKg)
                        } label: {
                            HStack(spacing: 4) {
                                if live.isInterpretingExerciseWithAI {
                                    ProgressView()
                                        .scaleEffect(0.75)
                                        .tint(.white)
                                } else {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 12, weight: .bold))
                                }
                                Text(live.isInterpretingExerciseWithAI ? "…" : "IA")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.bold)
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.periwinkleStart))
                        }
                        .buttonStyle(.plain)
                        .disabled(exerciseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || live.isInterpretingExerciseWithAI)
                    }
                }

                // AI Biomechanical Profile Readout (Detected muscles, bilateral mode, MVT, cue)
                if let profile = live.activeAiProfile {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(profile.isBilateral ? "Bilateral 200 Hz" : "Unilateral")
                                .font(ImprovingFont.microLabel(9))
                                .foregroundColor(profile.isBilateral ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(profile.isBilateral ? BevelColors.greenSoftBg : BevelColors.skySoftBg))

                            Text(profile.pattern == .pullFromBottom ? "Tracción" : "Empuje")
                                .font(ImprovingFont.microLabel(9))
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(BevelColors.cardSubtle))

                            Text(String(format: "MVT %.2f m/s", profile.mvtMs))
                                .font(ImprovingFont.microLabel(9))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.amberStart)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(BevelColors.amberSoftBg))

                            Spacer()
                        }

                        if !profile.muscleBreakdown.isEmpty {
                            let muscleSummary = profile.muscleBreakdown.prefix(3)
                                .map { "\($0.muscle.rawValue) \($0.sharePct)%" }
                                .joined(separator: " · ")
                            Text(muscleSummary)
                                .font(ImprovingFont.caption(11))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                        }

                        Text(profile.biomechanicalCue)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle.opacity(0.85)))
                }

                // User's own recent custom exercises (zero hardcoded presets!)
                if !live.recentCustomExercises.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Text("Tus recientes:")
                                .font(ImprovingFont.microLabel(9))
                                .foregroundColor(BevelColors.textMuted)
                            ForEach(live.recentCustomExercises.prefix(8), id: \.self) { recentName in
                                let isSelected = VbtLoadVelocityEngine.normalizeExerciseKey(recentName)
                                    == VbtLoadVelocityEngine.normalizeExerciseKey(live.selectedExerciseName)
                                Button {
                                    AppHaptics.selection()
                                    exerciseInput = recentName
                                    live.interpretExerciseWithAI(query: recentName, store: store, forceRefresh: false)
                                } label: {
                                    Text(recentName)
                                        .font(ImprovingFont.caption(11))
                                        .fontWeight(isSelected ? .bold : .medium)
                                        .foregroundColor(isSelected ? BevelColors.emeraldEnd : BevelColors.textSecondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(isSelected ? BevelColors.greenSoftBg : BevelColors.cardSubtle))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Divider().background(BevelColors.divider)

                // Direct Native Keyboard Weight Input
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("PESO ACTUAL")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                        Text(weightInput <= 0 ? "0 = Peso corporal" : "Toca para escribir kg")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        TextField("0", text: $weightText)
                            .keyboardType(.decimalPad)
                            .focused($isWeightFieldFocused)
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(width: 82)
                            .onChange(of: weightText) { _, txt in
                                let norm = txt
                                    .replacingOccurrences(of: ",", with: ".")
                                    .trimmingCharacters(in: .whitespacesAndNewlines)
                                if let val = Double(norm), val >= 0 {
                                    weightInput = min(val, 500.0)
                                } else if norm.isEmpty {
                                    weightInput = 0
                                }
                            }
                            .onChange(of: isWeightFieldFocused) { _, focused in
                                if !focused {
                                    commitWeightFromText()
                                }
                            }
                        Text("kg")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isWeightFieldFocused ? BevelColors.emeraldEnd : BevelColors.divider, lineWidth: isWeightFieldFocused ? 1.2 : 0.7)
                    )
                }
            }
            .padding(14)
        }
    }

    // MARK: - 3. Real-Time Concentric / Eccentric / Pause Phase Waveform (60 fps Canvas)

    private var livePhaseWaveformCard: some View {
        BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GRÁFICO DE FASES EN VIVO")
                            .font(ImprovingFont.microLabel(10))
                            .foregroundColor(BevelColors.textMuted)
                        Text(live.countdownRemainingSec > 0
                             ? "Colócate en la máquina y agarra el maneral…"
                             : (live.isRepDetectionArmed
                                ? "Midiendo serie · Se cierra sola al parar 3 s"
                                : "En espera: colócate y pulsa «Iniciar serie»"))
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(live.countdownRemainingSec > 0 ? BevelColors.amberStart : (live.isRepDetectionArmed ? BevelColors.emeraldEnd : BevelColors.textSecondary))
                    }
                    Spacer()
                    phasePill(live.currentPhase)
                }

                // Gym-ready Start Set with 3-2-1 setup countdown (zero phantom reps while sitting in the machine!)
                if live.countdownRemainingSec > 0 {
                    HStack(spacing: 12) {
                        Text("\(live.countdownRemainingSec)")
                            .font(.system(size: 32, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.amberStart)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(BevelColors.amberSoftBg))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("COLÓCATE EN LA MÁQUINA")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.amberStart)
                            Text("Suelta el móvil y agarra las asas · Calibrando postura…")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textPrimary)
                        }
                        Spacer()
                        Button("Cancelar") {
                            live.cancelCountdown()
                        }
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.bold)
                        .foregroundColor(BevelColors.coralHigh)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.amberSoftBg.opacity(0.6)))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(BevelColors.amberStart.opacity(0.6), lineWidth: 1.0))
                } else if !live.isRepDetectionArmed {
                    VStack(spacing: 8) {
                        Button {
                            if isWeightFieldFocused {
                                isWeightFieldFocused = false
                            }
                            commitWeightFromText()
                            live.startSetWithCountdown(store: store)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 13, weight: .bold))
                                Text(live.preferredCountdownSec > 0
                                     ? "Iniciar serie (\(live.preferredCountdownSec) s para colocarte)"
                                     : "Iniciar serie ahora")
                                    .font(ImprovingFont.cardTitle(14))
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(BevelColors.emeraldEnd))
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 6) {
                            Text("Cuenta atrás:")
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(BevelColors.textMuted)
                            ForEach([0, 3, 5], id: \.self) { sec in
                                let sel = live.preferredCountdownSec == sec
                                Button {
                                    live.setPreferredCountdownSec(sec)
                                } label: {
                                    Text(sec == 0 ? "Ya" : "\(sec) s")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(sel ? .white : BevelColors.textSecondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(sel ? BevelColors.skyBlue : BevelColors.cardSubtle))
                                }
                                .buttonStyle(.plain)
                            }
                            Spacer()
                            let hasLiveSignal = live.whoopPacketsReceived > 0 || live.watchPacketsReceived > 0
                            Text(hasLiveSignal ? String(format: "● IMU %.2f g", live.liveMotionSignalG) : "○ Sin señal")
                                .font(ImprovingFont.microLabel(9))
                                .monospacedDigit()
                                .foregroundColor(hasLiveSignal ? BevelColors.emeraldEnd : BevelColors.amberStart)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.selection()
                            live.setRepDetectionArmed(false, store: store)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "pause.circle.fill")
                                    .font(.system(size: 12, weight: .bold))
                                Text("Pausar conteo")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.bold)
                            }
                            .foregroundColor(BevelColors.amberStart)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(BevelColors.amberSoftBg))
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        let hasLiveSignal = live.whoopPacketsReceived > 0 || live.watchPacketsReceived > 0
                        Text(hasLiveSignal ? String(format: "● Midiendo · %.2f g", live.liveMotionSignalG) : "● Esperando señal IMU")
                            .font(ImprovingFont.microLabel(9.5))
                            .monospacedDigit()
                            .foregroundColor(hasLiveSignal ? BevelColors.emeraldEnd : BevelColors.amberStart)
                    }
                }

                // Auto-pause after each set toggle (prevents phantom reps while resting / getting off machine)
                HStack(spacing: 6) {
                    Text("Pausar automáticamente al terminar serie")
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { live.autoDisarmAfterSet },
                        set: { live.setAutoDisarmAfterSet($0, store: store) }
                    ))
                    .labelsHidden()
                    .scaleEffect(0.75)
                }

                // Configurable Mid-Set WHOOP Haptic RIR / Velocity-Loss Target
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "waveform.and.magnifyingglass")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(BevelColors.amberStart)
                        Text(AppDistributionChannel.supportsProprietaryWearableProtocols
                             ? "AVISO HÁPTICO WHOOP EN MITAD DE SERIE"
                             : "AVISO HÁPTICO EN MITAD DE SERIE")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                        Spacer()
                        Text("Vibra al \(live.trainingGoal.badgeText) · \(live.trainingGoal.rirHint)")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.amberStart)
                    }

                    HStack(spacing: 6) {
                        ForEach(VbtTrainingGoal.allCases) { goal in
                            let selected = live.trainingGoal == goal
                            Button {
                                live.setTrainingGoal(goal, store: store)
                            } label: {
                                VStack(spacing: 1) {
                                    Text(goal.badgeText)
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.bold)
                                        .monospacedDigit()
                                    Text(goal.shortTitle)
                                        .font(ImprovingFont.microLabel(8.5))
                                        .lineLimit(1)
                                }
                                .foregroundColor(selected ? .white : BevelColors.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(selected ? BevelColors.amberStart : BevelColors.cardSubtle)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Live Haptic Fired Pulse Banner!
                if let vlBanner = live.targetVlReachedBannerText {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.ring.closed")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(BevelColors.amberStart)
                        Text(vlBanner)
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                            .foregroundColor(BevelColors.textPrimary)
                        Spacer()
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.amberSoftBg))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11)
                            .strokeBorder(BevelColors.amberStart.opacity(0.65), lineWidth: 1.0)
                    )
                }

                // Real-time color-coded Canvas waveform
                LiveVbtPhaseCanvas(points: live.liveWavePoints)
                    .frame(height: 156)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(BevelColors.cardSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))

                // Phase legend
                HStack(spacing: 12) {
                    legendDot(color: BevelColors.skyBlue, label: "Excéntrica")
                    legendDot(color: BevelColors.emeraldEnd, label: "Concéntrica rápida")
                    legendDot(color: BevelColors.amberStart, label: "Media")
                    legendDot(color: BevelColors.coralHigh, label: "Lenta / Fallo")
                }

                // 4 Primary Real-Time KPIs
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    kpiBox(
                        label: "REPETICIONES",
                        value: "\(live.currentSetReps.count)",
                        detail: live.currentSetReps.isEmpty ? "Serie lista" : "Cierre auto tras 3 s quieto",
                        accent: BevelColors.emeraldEnd
                    )
                    kpiBox(
                        label: "VELOCIDAD CONC.",
                        value: live.liveConcentricVelMs > 0 ? String(format: "%.2f m/s", live.liveConcentricVelMs) : "--",
                        detail: live.liveVelocityLossPct > 0 ? String(format: "Pérdida −%.0f %%", live.liveVelocityLossPct) : "Referencia 1ª rep",
                        accent: velocityColor(velLoss: live.liveVelocityLossPct)
                    )
                    kpiBox(
                        label: "PROFUNDIDAD / ROM",
                        value: live.currentSetReps.isEmpty ? "--" : "\(live.liveDepthPct)%",
                        detail: live.currentSetReps.last.map { String(format: "%.0f cm · %.0f°", $0.romCm, $0.romArcDeg) } ?? "Recorrido por rep",
                        accent: live.liveDepthPct < 82 ? BevelColors.amberStart : BevelColors.periwinkleStart
                    )
                    kpiBox(
                        label: "INTENSIDAD / POTENCIA",
                        value: live.liveEstimatedRir.map { "RIR \($0)" } ?? "--",
                        detail: live.livePeakPowerW > 0 ? "\(Int(live.livePeakPowerW)) W pico" : "Estimación automática",
                        accent: BevelColors.amberStart
                    )
                }

                if !live.currentSetReps.isEmpty {
                    Button {
                        if isWeightFieldFocused {
                            isWeightFieldFocused = false
                        }
                        commitWeightFromText()
                        _ = live.closeCurrentSetIfNeeded(store: store)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13))
                            Text("Finalizar esta serie ahora (\(live.currentSetReps.count) reps)")
                                .font(ImprovingFont.cardTitle(13.5))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Capsule().fill(BevelColors.emeraldEnd))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
    }

    // MARK: - 3B. Load-Velocity Profile (LVP) & Automatic Daily 1RM Card (Zero Max Testing!)

    private var daily1RmLvpCard: some View {
        BevelCard(cornerRadius: 18) {
            if let est = live.daily1RmEstimate {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 6) {
                        Image(systemName: "chart.xyaxis.line")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(BevelColors.emeraldEnd)
                        Text("1RM DIARIO AUTOMÁTICO (LVP)")
                            .font(ImprovingFont.microLabel(10))
                            .foregroundColor(BevelColors.textMuted)
                        Spacer()
                        Text(est.cnsReadinessLabel)
                            .font(ImprovingFont.microLabel(9))
                            .foregroundColor(est.cnsAdjustmentPct < 0 ? BevelColors.coralHigh : BevelColors.emeraldEnd)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(est.cnsAdjustmentPct < 0 ? BevelColors.coralSoftBg : BevelColors.greenSoftBg))
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(formatKgEs(est.daily1RmKg) + " kg")
                            .font(ImprovingFont.sectionTitle(26))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)

                        if let dPct = est.deltaVsBaselinePct {
                            let up = dPct >= 0
                            Text(String(format: "%@%.1f %% vs media", up ? "+" : "", dPct))
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.bold)
                                .monospacedDigit()
                                .foregroundColor(up ? BevelColors.emeraldEnd : BevelColors.coralHigh)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(up ? BevelColors.greenSoftBg : BevelColors.coralSoftBg))
                        }

                        Spacer()

                        Text(est.isMultiLoadProfile ? "Calibrado (\(est.distinctLoadsCount) cargas)" : "1 carga · haz otra")
                            .font(ImprovingFont.microLabel(9))
                            .foregroundColor(est.isMultiLoadProfile ? BevelColors.skyBlue : BevelColors.textMuted)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(est.isMultiLoadProfile ? BevelColors.skySoftBg : BevelColors.cardSubtle))
                    }

                    // Load-Velocity Regression Curve Canvas
                    LoadVelocityProfileCanvas(estimate: est)
                        .frame(height: 112)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))

                    // Actionable Load Suggestion + 1-Tap Apply
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(est.recommendationHeadline)
                                .font(ImprovingFont.cardTitle(13.5))
                                .foregroundColor(est.suggestedDeltaKg > 0 ? BevelColors.emeraldEnd : (est.suggestedDeltaKg < 0 ? BevelColors.amberStart : BevelColors.skyBlue))
                            Text(est.recommendationDetail)
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        if abs(est.suggestedDeltaKg) >= 1.0 {
                            Button {
                                live.applySuggestedLoad(store: store)
                                weightInput = live.selectedWeightKg
                                weightText = Self.formatWeightForInput(live.selectedWeightKg)
                            } label: {
                                Text("Aplicar\n\(formatKgEs(est.suggestedLoadKg)) kg")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.bold)
                                    .multilineTextAlignment(.center)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.emeraldEnd))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(14)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(BevelColors.skyBlue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("PERFIL CARGA-VELOCIDAD Y 1RM DE HOY")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                        Text("Haz 2 series de calentamiento con pesos distintos para calcular tu 1RM real de hoy (ajustado al SNC) sin tirar máximos.")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(13)
            }
        }
    }

    // MARK: - 4. Phase 3 · Smart HRR Rest Card

    private func smartHrrRestCard(_ rest: SmartHrrRestState) -> some View {
        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Image(systemName: rest.isReadyForNextSet ? "checkmark.seal.fill" : "heart.text.square.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(rest.isReadyForNextSet ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                    Text(rest.isReadyForNextSet ? "DESCANSO INTELIGENTE · LISTO" : "DESCANSO INTELIGENTE POR FC")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(rest.isReadyForNextSet ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                    Spacer()
                    Text(formatClockMMSS(rest.elapsedSec))
                        .font(ImprovingFont.cardTitle(14))
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                }

                Text(rest.statusText)
                    .font(ImprovingFont.body(13))
                    .foregroundColor(BevelColors.textPrimary)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(BevelColors.cardSubtle)
                        Capsule()
                            .fill(rest.isReadyForNextSet ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                            .frame(width: max(8, geo.size.width * CGFloat(rest.readinessFraction)))
                    }
                }
                .frame(height: 8)

                HStack {
                    Text("Pico serie: \(rest.peakHrAtSetEnd) lpm")
                    Spacer()
                    Text("Bajado: −\(rest.hrDropBpm) lpm")
                    Spacer()
                    Text("Objetivo: ≤ \(rest.targetReadyHrBpm) lpm")
                }
                .font(ImprovingFont.caption(11))
                .monospacedDigit()
                .foregroundColor(BevelColors.textSecondary)
            }
            .padding(14)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(rest.isReadyForNextSet ? BevelColors.emeraldEnd.opacity(0.6) : BevelColors.skyBlue.opacity(0.35), lineWidth: 1.0)
        )
    }

    // MARK: - 5. 200 Hz Bilateral Asymmetry & Collapse Radar Card (WHOOP 100 Hz + Watch 100 Hz)

    private var biWristAsymmetryCard: some View {
        let asym = live.liveAsymmetryPct ?? 0.0
        let absAsym = abs(asym)
        let tone: Color = (live.liveCollapseRepNumber != nil || absAsym >= 10.0)
            ? BevelColors.coralHigh
            : (absAsym >= 6.0 ? BevelColors.amberStart : BevelColors.emeraldEnd)
        let normalizedOffset = min(max(asym / 25.0, -1.0), 1.0)
        let supportsProprietary = AppDistributionChannel.supportsProprietaryWearableProtocols
        let watchHz = max(live.watchSampleRateHz, 50)
        let leftSensorTag = supportsProprietary
            ? (live.whoopWristSide == .left ? "IZQ · WHOOP 100 Hz" : "IZQ · WATCH \(watchHz) Hz")
            : "IZQ · \(watchHz) Hz"
        let rightSensorTag = supportsProprietary
            ? (live.whoopWristSide == .left ? "DER · WATCH \(watchHz) Hz" : "DER · WHOOP 100 Hz")
            : "DER · \(watchHz) Hz"

        return BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.left.and.right.circle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(live.dualWristFusionActive ? tone : BevelColors.textMuted)
                    Text(supportsProprietary ? "LABORATORIO BILATERAL 200 Hz" : "SENSOR DE MOVIMIENTO · APPLE WATCH")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    if supportsProprietary {
                        Button {
                            live.toggleWhoopWristSide(store: store)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.left.arrow.right")
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(live.whoopWristSide.shortConfigLabel)
                                    .font(ImprovingFont.microLabel(9))
                            }
                            .foregroundColor(BevelColors.skyBlue)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(BevelColors.skySoftBg))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if live.dualWristFusionActive || live.liveAsymmetryPct != nil {
                    // Live Left vs Right Velocity Meters + Phase Lag
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(leftSensorTag)
                                .font(ImprovingFont.microLabel(8.5))
                                .foregroundColor(BevelColors.textMuted)
                            Text(live.liveLeftVelMs > 0 ? String(format: "%.2f m/s", live.liveLeftVelMs) : "--")
                                .font(ImprovingFont.cardTitle(16))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.skyBlue)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(9)
                        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))

                        VStack(spacing: 2) {
                            Text(String(format: "%.0f %%", absAsym))
                                .font(ImprovingFont.cardTitle(15))
                                .monospacedDigit()
                                .foregroundColor(tone)
                            if let lag = live.livePhaseLagMs, abs(lag) >= 15 {
                                Text("\(lag > 0 ? "+" : "")\(lag) ms")
                                    .font(ImprovingFont.microLabel(8.5))
                                    .monospacedDigit()
                                    .foregroundColor(abs(lag) >= 75 ? BevelColors.coralHigh : BevelColors.textSecondary)
                            } else {
                                Text(live.liveAsymmetrySide ?? "Simétrico")
                                    .font(ImprovingFont.microLabel(8.5))
                                    .foregroundColor(tone)
                            }
                        }
                        .frame(minWidth: 74)

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(rightSensorTag)
                                .font(ImprovingFont.microLabel(8.5))
                                .foregroundColor(BevelColors.textMuted)
                            Text(live.liveRightVelMs > 0 ? String(format: "%.2f m/s", live.liveRightVelMs) : "--")
                                .font(ImprovingFont.cardTitle(16))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.emeraldEnd)
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(9)
                        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                    }

                    // Balance Needle Gauge
                    GeometryReader { geo in
                        let mid = geo.size.width * 0.5
                        let indicatorX = mid + CGFloat(normalizedOffset) * (geo.size.width * 0.44)
                        ZStack {
                            Capsule().fill(BevelColors.cardSubtle).frame(height: 8)
                            Rectangle().fill(BevelColors.textMuted.opacity(0.5)).frame(width: 1.5, height: 14).position(x: mid, y: 10)
                            Circle()
                                .fill(tone)
                                .frame(width: 14, height: 14)
                                .position(x: indicatorX, y: 10)
                        }
                    }
                    .frame(height: 20)

                    // Unilateral Arm Collapse Injury-Prevention Alert!
                    if let alertMsg = live.liveAsymmetryCollapseAlert {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(BevelColors.coralHigh)
                            Text(alertMsg)
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.coralSoftBg))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(BevelColors.coralHigh.opacity(0.45), lineWidth: 0.9)
                        )
                    }
                } else {
                    Text(AppDistributionChannel.supportsProprietaryWearableProtocols
                         ? "Inicia la sesión de Fuerza en tu Apple Watch (en la muñeca contraria a la WHOOP) para leer ambos acelerómetros a 100 Hz sincronizados al ms y detectar qué brazo colapsa primero."
                         : "Inicia la sesión de Fuerza en tu Apple Watch para leer el acelerómetro en tiempo real y detectar velocidad, ROM y fatiga por repetición.")
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Toggle for Mid-Set Asymmetry Collapse Haptic Warning
                HStack {
                    Image(systemName: live.asymmetryHapticAlertEnabled ? "bell.badge.fill" : "bell.slash")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(live.asymmetryHapticAlertEnabled ? BevelColors.coralHigh : BevelColors.textMuted)
                    Text(AppDistributionChannel.supportsProprietaryWearableProtocols
                         ? "Vibrar WHOOP si un brazo colapsa ≥12 %"
                         : "Aviso háptico si un brazo colapsa ≥12 %")
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(BevelColors.textSecondary)
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { live.asymmetryHapticAlertEnabled },
                        set: { live.setAsymmetryHapticAlertEnabled($0) }
                    ))
                    .labelsHidden()
                    .scaleEffect(0.8)
                }
            }
            .padding(14)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(live.liveAsymmetryCollapseAlert != nil ? BevelColors.coralHigh.opacity(0.6) : Color.clear, lineWidth: 1.0)
        )
    }

    // MARK: - 6. Live In-Progress Rep Strip

    private var inProgressRepStripCard: some View {
        BevelCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("REPETICIONES DE ESTA SERIE")
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(BevelColors.textMuted)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(live.currentSetReps) { rep in
                            VStack(spacing: 3) {
                                HStack(spacing: 2) {
                                    Text("R\(rep.repNumber)")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(rep.isAsymmetryCollapseRep ? BevelColors.coralHigh : BevelColors.textMuted)
                                    if rep.isAsymmetryCollapseRep {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.system(size: 8.5))
                                            .foregroundColor(BevelColors.coralHigh)
                                    }
                                }
                                Text(String(format: "%.2f", rep.concentricMeanVelMs))
                                    .font(ImprovingFont.cardTitle(13.5))
                                    .monospacedDigit()
                                    .foregroundColor(velocityColor(velLoss: rep.velocityLossPct))
                                if let asym = rep.asymmetryPct {
                                    Text(String(format: "Δ%.0f%%", abs(asym)))
                                        .font(ImprovingFont.microLabel(8.5))
                                        .monospacedDigit()
                                        .foregroundColor(rep.isAsymmetryCollapseRep ? BevelColors.coralHigh : BevelColors.skyBlue)
                                } else {
                                    Text("\(rep.depthPct)%")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .monospacedDigit()
                                        .foregroundColor(rep.isPartialRep ? BevelColors.amberStart : BevelColors.textSecondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 10).fill(rep.isAsymmetryCollapseRep ? BevelColors.coralSoftBg : BevelColors.cardSubtle))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(rep.isAsymmetryCollapseRep ? BevelColors.coralHigh.opacity(0.6) : Color.clear, lineWidth: 1.0)
                            )
                        }
                    }
                }
            }
            .padding(12)
        }
    }

    // MARK: - 7. Completed Sets History (Tappable -> CompletedSetVbtDetailSheet!)

    private var completedSetsHistoryCard: some View {
        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("SERIES FINALIZADAS EN ESTA SESIÓN")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    Text("\(live.totalCompletedSetsCount) series · \(Int(live.totalVolumeKg.rounded())) kg")
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textSecondary)
                }

                if live.recordedExercises.isEmpty {
                    Text("Completa tu primera serie (se cerrará sola al soltar el peso) para guardarla con su marca temporal y ver su análisis al tocarla.")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.textSecondary)
                } else {
                    ForEach(live.recordedExercises) { ex in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(ex.name)
                                .font(ImprovingFont.cardTitle(14))
                                .foregroundColor(BevelColors.textPrimary)

                            ForEach(Array(ex.sets.enumerated()), id: \.element.id) { idx, s in
                                Button {
                                    AppHaptics.selection()
                                    inspectedSet = InspectedFinishedSetContext(
                                        exerciseName: ex.name,
                                        setNumber: idx + 1,
                                        setEntry: s
                                    )
                                } label: {
                                    HStack(spacing: 8) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text("Serie \(idx + 1)")
                                                    .font(ImprovingFont.caption(12))
                                                    .fontWeight(.bold)
                                                    .foregroundColor(BevelColors.textPrimary)
                                                if let off = s.workoutOffsetRangeLabel {
                                                    Text("Min \(off)")
                                                        .font(ImprovingFont.microLabel(9.5))
                                                        .monospacedDigit()
                                                        .foregroundColor(BevelColors.skyBlue)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(Capsule().fill(BevelColors.skySoftBg))
                                                }
                                                if let cRep = s.vbtTelemetry?.collapseRepNumber {
                                                    Text("Colapso R\(cRep)")
                                                        .font(ImprovingFont.microLabel(8.5))
                                                        .foregroundColor(BevelColors.coralHigh)
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 2)
                                                        .background(Capsule().fill(BevelColors.coralSoftBg))
                                                }
                                                if let est1Rm = s.vbtTelemetry?.dailyEstimated1RmKg, est1Rm > 0 {
                                                    Text("1RM \(formatKgEs(est1Rm))")
                                                        .font(ImprovingFont.microLabel(8.5))
                                                        .monospacedDigit()
                                                        .foregroundColor(BevelColors.emeraldEnd)
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 2)
                                                        .background(Capsule().fill(BevelColors.greenSoftBg))
                                                }
                                            }
                                            if let vbt = s.vbtTelemetry {
                                                Text(String(format: "%.2f m/s · ROM %d%% · RIR %d · Calidad %d%%", vbt.meanConcentricVelMs, vbt.avgDepthPct, vbt.estimatedRir, vbt.formQualityScore))
                                                    .font(ImprovingFont.caption(11))
                                                    .foregroundColor(BevelColors.textSecondary)
                                            }
                                        }
                                        Spacer()
                                        Text("\(s.weightKg > 0 ? String(format: "%.1f kg × ", s.weightKg) : "")\(s.reps ?? 0) reps")
                                            .font(ImprovingFont.cardTitle(13))
                                            .monospacedDigit()
                                            .foregroundColor(BevelColors.textPrimary)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - 8. Footer Save Button

    private var actionFooterButtons: some View {
        Button {
            if isWeightFieldFocused {
                isWeightFieldFocused = false
            }
            commitWeightFromText()
            AppHaptics.success()
            _ = live.finishAndSaveWorkout(into: store)
            onClose()
        } label: {
            let totalSetsToSave = live.totalCompletedSetsCount + (live.currentSetReps.isEmpty ? 0 : 1)
            let label = live.targetWorkoutIdToAttach != nil
                ? "Guardar series en este entrenamiento (\(totalSetsToSave))"
                : "Finalizar y guardar entreno (\(totalSetsToSave) \(totalSetsToSave == 1 ? "serie" : "series"))"
            Text(label)
                .font(ImprovingFont.cardTitle(15))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(BevelColors.emeraldEnd))
        }
        .buttonStyle(.plain)
        .disabled(live.totalCompletedSetsCount == 0 && live.currentSetReps.isEmpty)
        .opacity((live.totalCompletedSetsCount == 0 && live.currentSetReps.isEmpty) ? 0.45 : 1.0)
    }

    private func formatKgEs(_ value: Double) -> String {
        let r = (value * 10.0).rounded() / 10.0
        if abs(r - r.rounded()) < 0.05 { return "\(Int(r.rounded()))" }
        return String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",")
    }

    // MARK: - Small UI Helpers

    private func liveMiniStat(icon: String, color: Color, value: String, sub: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(ImprovingFont.cardTitle(13.5))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textPrimary)
                Text(sub)
                    .font(ImprovingFont.microLabel(9))
                    .foregroundColor(BevelColors.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))
    }

    private func sensorStatusPill(icon: String, label: String, active: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
            Text(label)
                .font(ImprovingFont.microLabel(9.5))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundColor(active ? BevelColors.emeraldEnd : BevelColors.textMuted)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(active ? BevelColors.greenSoftBg : BevelColors.cardSubtle))
    }

    private func phasePill(_ phase: StrengthRepPhase) -> some View {
        let color: Color = {
            switch phase {
            case .eccentric: return BevelColors.skyBlue
            case .concentric: return velocityColor(velLoss: live.liveVelocityLossPct)
            case .pause: return BevelColors.textSecondary
            case .rest: return BevelColors.textMuted
            }
        }()
        return Text(phase.displayLabel.uppercased())
            .font(ImprovingFont.microLabel(9.5))
            .foregroundColor(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.16)))
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(ImprovingFont.microLabel(9))
                .foregroundColor(BevelColors.textMuted)
                .lineLimit(1)
        }
    }

    private func kpiBox(label: String, value: String, detail: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(ImprovingFont.microLabel(9))
                .foregroundColor(BevelColors.textMuted)
            Text(value)
                .font(ImprovingFont.sectionTitle(19))
                .monospacedDigit()
                .foregroundColor(accent)
            Text(detail)
                .font(ImprovingFont.caption(10.5))
                .foregroundColor(BevelColors.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 13).fill(BevelColors.cardSubtle))
    }

    private func velocityColor(velLoss: Double) -> Color {
        if velLoss >= 32.0 { return BevelColors.coralHigh }
        if velLoss >= 18.0 { return BevelColors.amberStart }
        return BevelColors.emeraldEnd
    }

    private func formatClockMMSS(_ sec: Int) -> String {
        let s = max(sec, 0)
        if s >= 3600 {
            return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

// MARK: - 60 fps Real-Time Concentric / Eccentric Phase Canvas

private struct LiveVbtPhaseCanvas: View {
    let points: [LiveVbtWavePoint]

    var body: some View {
        Canvas { ctx, size in
            let padX: CGFloat = 10
            let padY: CGFloat = 14
            let w = max(size.width - padX * 2, 1)
            let h = max(size.height - padY * 2, 1)

            // Subtle reference grid lines
            for frac in [0.25, 0.5, 0.75] {
                let y = padY + h * CGFloat(frac)
                var grid = Path()
                grid.move(to: CGPoint(x: padX, y: y))
                grid.addLine(to: CGPoint(x: padX + w, y: y))
                ctx.stroke(grid, with: .color(BevelColors.divider), style: StrokeStyle(lineWidth: 0.7, dash: [4, 4]))
            }

            guard points.count >= 2 else { return }
            let disps = points.map(\.displacementCm)
            // Stable symmetric baseline around 0 cm (minimum 36 cm window) so stillness renders as a calm flat line
            // instead of wildly zooming in on ±2 cm tremor!
            let maxAbsD = max(abs(disps.min() ?? 0.0), abs(disps.max() ?? 0.0), 18.0)
            let minD = min(disps.min() ?? -18.0, -maxAbsD * 0.85)
            let maxD = max(disps.max() ?? 18.0, maxAbsD * 0.85)
            let span = max(maxD - minD, 36.0)

            func pointXY(index: Int) -> CGPoint {
                let x = padX + w * CGFloat(index) / CGFloat(max(points.count - 1, 1))
                let norm = (points[index].displacementCm - minD) / span
                let y = padY + h * CGFloat(1.0 - norm)
                return CGPoint(x: x, y: y)
            }

            for i in 1..<points.count {
                let p0 = pointXY(index: i - 1)
                let p1 = pointXY(index: i)
                var seg = Path()
                seg.move(to: p0)
                seg.addLine(to: p1)
                let isResting = (points[i].phase == .rest)
                let col: Color = {
                    if isResting { return BevelColors.textMuted.opacity(0.45) }
                    switch points[i].phase {
                    case .eccentric: return BevelColors.skyBlue
                    case .concentric:
                        let v = abs(points[i].velocityMs)
                        if v >= 0.55 { return BevelColors.emeraldEnd }
                        if v >= 0.30 { return BevelColors.amberStart }
                        return BevelColors.coralHigh
                    case .pause: return BevelColors.textSecondary
                    case .rest: return BevelColors.textMuted.opacity(0.45)
                    }
                }()
                ctx.stroke(seg, with: .color(col), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
            }

            if let lastPt = points.indices.last {
                let c = pointXY(index: lastPt)
                let dot = Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8))
                ctx.fill(dot, with: .color(BevelColors.textPrimary))
            }
        }
    }
}

// MARK: - Load-Velocity Profile (LVP) Regression Canvas

private struct LoadVelocityProfileCanvas: View {
    let estimate: VbtDaily1RmEstimate

    var body: some View {
        Canvas { ctx, size in
            let padL: CGFloat = 14
            let padR: CGFloat = 16
            let padT: CGFloat = 14
            let padB: CGFloat = 18
            let w = max(size.width - padL - padR, 1)
            let h = max(size.height - padT - padB, 1)

            let minPtLoad = estimate.points.map(\.loadKg).min() ?? 0.0
            let maxLoad = max(estimate.daily1RmKg * 1.06, estimate.suggestedLoadKg * 1.1, minPtLoad + 20.0)
            let minLoad = max(0.0, min(minPtLoad * 0.78, estimate.daily1RmKg * 0.30))
            let loadSpan = max(maxLoad - minLoad, 10.0)

            let maxPtVel = estimate.points.map(\.bestVelMs).max() ?? 0.9
            let maxVel = max(maxPtVel * 1.18, estimate.targetZoneVelMs * 1.2, 0.85)
            let minVel = max(0.05, estimate.mvtMs * 0.65)
            let velSpan = max(maxVel - minVel, 0.35)

            func xy(load: Double, vel: Double) -> CGPoint {
                let nx = min(max((load - minLoad) / loadSpan, 0.0), 1.0)
                let ny = min(max((vel - minVel) / velSpan, 0.0), 1.0)
                return CGPoint(x: padL + w * CGFloat(nx), y: padT + h * CGFloat(1.0 - ny))
            }

            // MVT horizontal threshold dashed line (1RM velocity ceiling)
            let mvtY = xy(load: minLoad, vel: estimate.mvtMs).y
            var mvtLine = Path()
            mvtLine.move(to: CGPoint(x: padL, y: mvtY))
            mvtLine.addLine(to: CGPoint(x: padL + w, y: mvtY))
            ctx.stroke(mvtLine, with: .color(BevelColors.coralHigh.opacity(0.45)), style: StrokeStyle(lineWidth: 1.0, dash: [4, 4]))

            // Linear regression line connecting leftmost load down to Daily 1RM at MVT
            let startVel = max(estimate.mvtMs, min(maxVel, estimate.mvtMs + abs(estimate.regressionSlope) * max(estimate.daily1RmKg - minLoad, 0.0)))
            let pStart = xy(load: minLoad, vel: startVel)
            let pEnd = xy(load: estimate.daily1RmKg, vel: estimate.mvtMs)
            var regPath = Path()
            regPath.move(to: pStart)
            regPath.addLine(to: pEnd)
            ctx.stroke(
                regPath,
                with: .color(BevelColors.skyBlue.opacity(0.85)),
                style: StrokeStyle(lineWidth: 2.0, lineCap: .round, dash: estimate.isMultiLoadProfile ? [] : [5, 4])
            )

            // Suggested next-set target load dot (emerald halo)
            let pTarget = xy(load: estimate.suggestedLoadKg, vel: estimate.targetZoneVelMs)
            ctx.fill(Path(ellipseIn: CGRect(x: pTarget.x - 7, y: pTarget.y - 7, width: 14, height: 14)), with: .color(BevelColors.emeraldEnd.opacity(0.24)))
            ctx.fill(Path(ellipseIn: CGRect(x: pTarget.x - 3.8, y: pTarget.y - 3.8, width: 7.6, height: 7.6)), with: .color(BevelColors.emeraldEnd))

            // Daily 1RM intersection marker (coral diamond/dot on MVT line)
            ctx.fill(Path(ellipseIn: CGRect(x: pEnd.x - 4.5, y: pEnd.y - 4.5, width: 9, height: 9)), with: .color(BevelColors.coralHigh))

            // Today's observed set points (bright white + sky stroke)
            for pt in estimate.points {
                let c = xy(load: pt.loadKg, vel: pt.bestVelMs)
                let dot = Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8))
                ctx.fill(dot, with: .color(BevelColors.textPrimary))
                ctx.stroke(dot, with: .color(BevelColors.skyBlue), lineWidth: 1.8)
            }
        }
    }
}

// MARK: - Complete Detail Sheet When Clicking Any Finished Set

struct CompletedSetVbtDetailSheet: View {
    let exerciseName: String
    let setNumber: Int
    let setEntry: WorkoutExerciseSetEntry
    var onUpdateSet: ((Double, Int) -> Void)?
    let onClose: () -> Void

    @State private var scrubbedIndex: Int? = nil
    @State private var isEditingValues: Bool = false
    @State private var draftWeightText: String
    @State private var draftRepsText: String

    private var parsedDraftWeightKg: Double {
        let norm = draftWeightText
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let v = Double(norm), v >= 0 else { return 0.0 }
        return min((v * 2.0).rounded() / 2.0, 500.0)
    }

    private var parsedDraftReps: Int {
        let digits = draftRepsText.filter(\.isNumber)
        return min(max(Int(digits) ?? 1, 1), 500)
    }

    private static func formatDraftWeight(_ kg: Double) -> String {
        if kg <= 0 { return "0" }
        if kg.truncatingRemainder(dividingBy: 1.0) == 0 { return "\(Int(kg))" }
        return String(format: "%.1f", locale: AppFormatters.esLocale, kg)
    }

    init(
        exerciseName: String,
        setNumber: Int,
        setEntry: WorkoutExerciseSetEntry,
        onUpdateSet: ((Double, Int) -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.exerciseName = exerciseName
        self.setNumber = setNumber
        self.setEntry = setEntry
        self.onUpdateSet = onUpdateSet
        self.onClose = onClose
        _draftWeightText = State(initialValue: Self.formatDraftWeight(setEntry.weightKg))
        _draftRepsText = State(initialValue: "\(max(setEntry.reps ?? 1, 1))")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    headerCard
                    if let vbt = setEntry.vbtTelemetry {
                        interpretationCard(vbt)
                        if vbt.waveSamples.count >= 2 {
                            savedPhaseChartCard(vbt)
                        }
                        metricsGridCard(vbt)
                        if vbt.dailyEstimated1RmKg != nil {
                            daily1RmSnapshotCard(vbt)
                        }
                        if vbt.dualWristFusionUsed {
                            biWristDetailCard(vbt)
                        }
                        if !vbt.reps.isEmpty {
                            perRepBreakdownCard(vbt)
                        }
                    } else {
                        manualOnlySummaryCard
                    }
                }
                .padding(16)
                .padding(.bottom, 28)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .navigationTitle("Detalle · Serie \(setNumber)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
            .onChange(of: setEntry.id) { _, _ in
                draftWeightText = Self.formatDraftWeight(setEntry.weightKg)
                draftRepsText = "\(max(setEntry.reps ?? 1, 1))"
                isEditingValues = false
            }
        }
    }

    private var headerCard: some View {
        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(exerciseName)
                            .font(ImprovingFont.sectionTitle(18))
                            .foregroundColor(BevelColors.textPrimary)
                        let wVal = parsedDraftWeightKg
                        let wText = wVal > 0 ? String(format: "%.1f kg × ", locale: AppFormatters.esLocale, wVal) : "Peso corporal × "
                        Text("Serie \(setNumber) · \(wText)\(parsedDraftReps) reps")
                            .font(ImprovingFont.body(14))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 5) {
                        if let sensors = setEntry.vbtTelemetry?.sensorsUsedLabel {
                            Text(sensors)
                                .font(ImprovingFont.microLabel(9))
                                .foregroundColor(BevelColors.emeraldEnd)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(BevelColors.greenSoftBg))
                        }
                        if let onUpdateSet {
                            Button {
                                if isEditingValues {
                                    AppHaptics.success()
                                    onUpdateSet(parsedDraftWeightKg, parsedDraftReps)
                                } else {
                                    AppHaptics.selection()
                                }
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    isEditingValues.toggle()
                                }
                            } label: {
                                Label(isEditingValues ? "Listo" : "Editar peso/reps", systemImage: isEditingValues ? "checkmark" : "pencil")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.skyBlue)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(BevelColors.skySoftBg))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if isEditingValues, let onUpdateSet {
                    Divider().background(BevelColors.divider)
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("PESO (KG)")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                HStack(spacing: 5) {
                                    TextField("0", text: $draftWeightText)
                                        .keyboardType(.decimalPad)
                                        .font(.system(size: 17, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text("kg")
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight(.bold)
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
                            }
                            .frame(maxWidth: .infinity)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("REPETICIONES")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                HStack(spacing: 5) {
                                    TextField("10", text: $draftRepsText)
                                        .keyboardType(.numberPad)
                                        .font(.system(size: 17, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text("reps")
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight(.bold)
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
                            }
                            .frame(maxWidth: .infinity)
                        }

                        Button {
                            AppHaptics.success()
                            onUpdateSet(parsedDraftWeightKg, parsedDraftReps)
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isEditingValues = false
                            }
                        } label: {
                            Text("Guardar ajuste (mantiene telemetría VBT)")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.emeraldEnd))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Exact moment during the workout when this set was recorded!
                if setEntry.workoutOffsetRangeLabel != nil || setEntry.clockTimeLabel != nil || setEntry.restBeforeSec != nil {
                    Divider().background(BevelColors.divider)
                    HStack(spacing: 10) {
                        if let range = setEntry.workoutOffsetRangeLabel {
                            Label("Min \(range) del entreno", systemImage: "clock.fill")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.skyBlue)
                        }
                        if let clk = setEntry.clockTimeLabel {
                            Text("(\(clk))")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        Spacer()
                        if let rest = setEntry.restBeforeSec, rest > 0 {
                            Text("Descanso previo \(rest / 60):\(String(format: "%02d", rest % 60))")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    private func interpretationCard(_ vbt: VbtSetTelemetry) -> some View {
        let qColor: Color = vbt.formQualityScore >= 85 ? BevelColors.emeraldEnd : (vbt.formQualityScore >= 65 ? BevelColors.amberStart : BevelColors.coralHigh)
        return BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(vbt.stimulusLabel.uppercased())
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.amberStart)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(BevelColors.amberSoftBg))
                    Spacer()
                    Text("Calidad técnica \(vbt.formQualityScore)/100")
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.bold)
                        .foregroundColor(qColor)
                }

                Text(vbt.interpretationSummary)
                    .font(ImprovingFont.body(13.5))
                    .foregroundColor(BevelColors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
        }
    }

    private func savedPhaseChartCard(_ vbt: VbtSetTelemetry) -> some View {
        let samples = vbt.waveSamples
        let livePts = samples.map {
            LiveVbtWavePoint(id: $0.idx, timeSec: $0.timeSec, displacementCm: $0.displacementCm, velocityMs: $0.velocityMs, phase: $0.phase)
        }
        return BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("CURVA DE FASES DE LA SERIE")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    if let idx = scrubbedIndex, samples.indices.contains(idx) {
                        let p = samples[idx]
                        Text(String(format: "%.1fs · %.0f cm · %.2f m/s (%@)", p.timeSec, p.displacementCm, abs(p.velocityMs), p.phase.displayLabel))
                            .font(ImprovingFont.caption(11))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.skyBlue)
                    } else {
                        Text("Arrastra para inspeccionar")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(BevelColors.textMuted)
                    }
                }

                GeometryReader { geo in
                    ZStack {
                        LiveVbtPhaseCanvas(points: livePts)
                        if let idx = scrubbedIndex, samples.count > 1, samples.indices.contains(idx) {
                            let x = 10 + max(geo.size.width - 20, 1) * CGFloat(idx) / CGFloat(samples.count - 1)
                            Rectangle()
                                .fill(BevelColors.textPrimary.opacity(0.65))
                                .frame(width: 1.2)
                                .position(x: x, y: geo.size.height / 2)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged { val in
                                guard abs(val.translation.width) >= abs(val.translation.height) * 0.65 else { return }
                                let frac = min(max((val.location.x - 10) / max(geo.size.width - 20, 1), 0), 1)
                                scrubbedIndex = min(max(Int((frac * Double(samples.count - 1)).rounded()), 0), samples.count - 1)
                            }
                            .onEnded { _ in scrubbedIndex = nil }
                    )
                }
                .frame(height: 155)
                .background(RoundedRectangle(cornerRadius: 13).fill(BevelColors.cardSubtle))

                HStack(spacing: 12) {
                    miniLegend(color: BevelColors.skyBlue, label: "Excéntrica")
                    miniLegend(color: BevelColors.emeraldEnd, label: "Concéntrica rápida")
                    miniLegend(color: BevelColors.amberStart, label: "Media")
                    miniLegend(color: BevelColors.coralHigh, label: "Lenta / Fallo")
                }
            }
            .padding(14)
        }
    }

    private func metricsGridCard(_ vbt: VbtSetTelemetry) -> some View {
        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("MÉTRICAS BIOMECÁNICAS Y CARDÍACAS")
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(BevelColors.textMuted)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    metricTile("Vel. concéntrica", String(format: "%.2f m/s", vbt.meanConcentricVelMs), String(format: "Pico %.2f · 1ª %.2f → últ. %.2f", vbt.peakConcentricVelMs, vbt.firstRepVelMs, vbt.lastRepVelMs), BevelColors.emeraldEnd)
                    metricTile("Pérdida de vel. / RIR", String(format: "−%.0f %% · RIR %d", vbt.velocityLossPct, vbt.estimatedRir), "RPE estimado \(vbt.estimatedRpe)/10", BevelColors.amberStart)
                    metricTile("Profundidad / ROM", "\(vbt.avgDepthPct)% (\(Int(vbt.avgRomCm.rounded())) cm)", vbt.partialRepsCount > 0 ? "\(vbt.partialRepsCount) rep(s) parcial(es) · \(Int(vbt.avgRomArcDeg))°" : "Recorrido completo · \(Int(vbt.avgRomArcDeg))°", BevelColors.periwinkleStart)
                    metricTile("TUT (Tiempo tensión)", String(format: "%.1f s", vbt.totalTutSec), String(format: "Exc %.1fs · Con %.1fs", vbt.eccentricTutSec, vbt.concentricTutSec), BevelColors.skyBlue)
                    metricTile("Potencia y Trabajo", "\(Int(vbt.peakPowerW)) W pico", "Media \(Int(vbt.meanPowerW)) W · \(Int(vbt.totalWorkJ)) J", BevelColors.emeraldEnd)
                    let hrMain = vbt.peakHrBpm.map { "\($0) lpm pico" } ?? "--"
                    let hrSub: String = {
                        var p: [String] = []
                        if let s = vbt.startHrBpm { p.append("Inicio \(s)") }
                        if let d = vbt.hrrDropBpm { p.append("HRR −\(d) lpm") }
                        return p.isEmpty ? "Pulso durante la serie" : p.joined(separator: " · ")
                    }()
                    metricTile("Respuesta cardíaca", hrMain, hrSub, BevelColors.coralHigh)
                }
            }
            .padding(14)
        }
    }

    private func daily1RmSnapshotCard(_ vbt: VbtSetTelemetry) -> some View {
        let rm = vbt.dailyEstimated1RmKg ?? 0
        let rmText = abs(rm - rm.rounded()) < 0.05 ? "\(Int(rm.rounded())) kg" : String(format: "%.1f kg", rm).replacingOccurrences(of: ".", with: ",")
        return BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(BevelColors.emeraldEnd)
                    Text("1RM DIARIO ESTIMADO AL CERRAR SERIE")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    if let dPct = vbt.readinessDeltaPct {
                        Text(String(format: "%@%.1f %% vs media", dPct >= 0 ? "+" : "", dPct))
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.bold)
                            .foregroundColor(dPct >= 0 ? BevelColors.emeraldEnd : BevelColors.coralHigh)
                    }
                }
                HStack(spacing: 10) {
                    metricTile("1RM del día", rmText, vbt.baseline1RmKg.map { String(format: "Media %.1f kg", $0) } ?? "Sin tirada máxima", BevelColors.emeraldEnd)
                    if let nextW = vbt.suggestedNextWeightKg {
                        metricTile("Carga sugerida", String(format: "%.1f kg", nextW).replacingOccurrences(of: ".", with: ","), vbt.targetVelocityLossPct.map { "Meta −\(Int($0)) % VL" } ?? "Ajuste LVP", BevelColors.skyBlue)
                    }
                }
                if let summary = vbt.loadSuggestionSummary, !summary.isEmpty {
                    Text(summary)
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
        }
    }

    private func biWristDetailCard(_ vbt: VbtSetTelemetry) -> some View {
        let asym = vbt.avgAsymmetryPct ?? 0
        let absA = abs(asym)
        let color: Color = (vbt.collapseRepNumber != nil || absA >= 10)
            ? BevelColors.coralHigh
            : (absA >= 6 ? BevelColors.amberStart : BevelColors.emeraldEnd)
        let sideCfg = vbt.whoopWristSide ?? .left
        let leftTitle = AppDistributionChannel.supportsProprietaryWearableProtocols
            ? (sideCfg == .left ? "Izquierda (WHOOP)" : "Izquierda (Watch)")
            : "Izquierda"
        let rightTitle = AppDistributionChannel.supportsProprietaryWearableProtocols
            ? (sideCfg == .left ? "Derecha (Watch)" : "Derecha (WHOOP)")
            : "Derecha"

        return BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("LABORATORIO BILATERAL 200 Hz")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    Text(String(format: "%.0f %% · %@", absA, vbt.dominantSideLabel ?? "Equilibrado"))
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.bold)
                        .foregroundColor(color)
                }
                HStack(spacing: 10) {
                    metricTile(
                        leftTitle,
                        vbt.leftMeanVelMs.map { String(format: "%.2f m/s", $0) } ?? "--",
                        vbt.leftAvgRomCm.map { String(format: "ROM %.0f cm", $0) } ?? "",
                        BevelColors.skyBlue
                    )
                    metricTile(
                        rightTitle,
                        vbt.rightMeanVelMs.map { String(format: "%.2f m/s", $0) } ?? "--",
                        vbt.rightAvgRomCm.map { String(format: "ROM %.0f cm", $0) } ?? "",
                        BevelColors.emeraldEnd
                    )
                }

                if vbt.maxAsymmetryPct != nil || vbt.avgPhaseLagMs != nil {
                    HStack(spacing: 10) {
                        if let maxA = vbt.maxAsymmetryPct {
                            metricTile("Pico de asimetría", String(format: "%.0f %%", maxA), vbt.collapseRepNumber.map { "Colapso en Rep \($0)" } ?? "Sin colapso", maxA >= 10 ? BevelColors.coralHigh : BevelColors.emeraldEnd)
                        }
                        if let lag = vbt.avgPhaseLagMs {
                            let lagSign = lag > 0 ? "+" : ""
                            let lagSide = abs(lag) < 15 ? "Sincronizado" : (lag > 0 ? "Derecha retrasada" : "Izquierda retrasada")
                            metricTile("Desfase inter-brazo", "\(lagSign)\(lag) ms", lagSide, abs(lag) >= 75 ? BevelColors.coralHigh : BevelColors.skyBlue)
                        }
                    }
                }

                if let alert = vbt.asymmetryAlertMessage, !alert.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(BevelColors.coralHigh)
                        Text(alert)
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.coralSoftBg))
                }
            }
            .padding(14)
        }
    }

    private func perRepBreakdownCard(_ vbt: VbtSetTelemetry) -> some View {
        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("DESGLOSE REPETICIÓN POR REPETICIÓN")
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(BevelColors.textMuted)

                ForEach(vbt.reps) { rep in
                    HStack(spacing: 8) {
                        Text("R\(rep.repNumber)")
                            .font(ImprovingFont.cardTitle(13))
                            .monospacedDigit()
                            .foregroundColor(rep.isAsymmetryCollapseRep ? BevelColors.coralHigh : BevelColors.textPrimary)
                            .frame(width: 28, alignment: .leading)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(String(format: "%.2f m/s", rep.concentricMeanVelMs))
                                    .font(ImprovingFont.cardTitle(13))
                                    .monospacedDigit()
                                    .foregroundColor(rep.velocityLossPct >= 30 ? BevelColors.coralHigh : (rep.velocityLossPct >= 18 ? BevelColors.amberStart : BevelColors.emeraldEnd))
                                if rep.velocityLossPct >= 1 {
                                    Text(String(format: "(−%.0f%%)", rep.velocityLossPct))
                                        .font(ImprovingFont.caption(10.5))
                                        .monospacedDigit()
                                        .foregroundColor(BevelColors.textMuted)
                                }
                                if rep.isAsymmetryCollapseRep {
                                    Text("COLAPSO")
                                        .font(ImprovingFont.microLabel(8.5))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(Capsule().fill(BevelColors.coralHigh))
                                }
                                if rep.isPartialRep {
                                    Text("PARCIAL")
                                        .font(ImprovingFont.microLabel(8.5))
                                        .foregroundColor(BevelColors.amberStart)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(Capsule().fill(BevelColors.amberSoftBg))
                                }
                                if rep.hadBounceOrImpulse {
                                    Text("REBOTE")
                                        .font(ImprovingFont.microLabel(8.5))
                                        .foregroundColor(BevelColors.coralHigh)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(Capsule().fill(BevelColors.coralSoftBg))
                                }
                            }
                            Text(String(format: "Tempo %.1fs exc / %.1fs con · %d W", rep.eccentricDurationSec, rep.concentricDurationSec, Int(rep.peakPowerW)))
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.textSecondary)
                            if let lV = rep.leftVelMs, let rV = rep.rightVelMs, let asym = rep.asymmetryPct {
                                let lagPart = rep.phaseLagMs.map { abs($0) >= 15 ? " · \($0 > 0 ? "+" : "")\($0) ms" : "" } ?? ""
                                Text(String(format: "Izq %.2f · Der %.2f m/s · Δ%.0f%%%@", lV, rV, abs(asym), lagPart))
                                    .font(ImprovingFont.caption(10))
                                    .monospacedDigit()
                                    .foregroundColor(rep.isAsymmetryCollapseRep ? BevelColors.coralHigh : BevelColors.skyBlue)
                            }
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(rep.depthPct)% ROM")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .monospacedDigit()
                                .foregroundColor(rep.isPartialRep ? BevelColors.amberStart : BevelColors.textPrimary)
                            Text(String(format: "%.0f cm", rep.romCm))
                                .font(ImprovingFont.caption(10.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textMuted)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(rep.isAsymmetryCollapseRep ? BevelColors.coralSoftBg.opacity(0.65) : BevelColors.cardSubtle))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(rep.isAsymmetryCollapseRep ? BevelColors.coralHigh.opacity(0.45) : Color.clear, lineWidth: 0.9)
                    )
                }
            }
            .padding(14)
        }
    }

    private var manualOnlySummaryCard: some View {
        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("SERIE REGISTRADA MANUALMENTE")
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(BevelColors.textMuted)
                Text(AppDistributionChannel.supportsProprietaryWearableProtocols
                     ? "Esta serie no se grabó con el sensor de movimiento en directo. Usa «Añadir ejercicio → En directo» con tu WHOOP 4.0 o Apple Watch para registrar la curva concéntrica/excéntrica, velocidad, profundidad y RIR automático."
                     : "Esta serie no se grabó con el sensor de movimiento en directo. Usa «Añadir ejercicio → En directo» con tu Apple Watch para registrar la curva concéntrica/excéntrica, velocidad, profundidad y RIR automático.")
                    .font(ImprovingFont.body(13))
                    .foregroundColor(BevelColors.textSecondary)
            }
            .padding(14)
        }
    }

    private func metricTile(_ title: String, _ value: String, _ sub: String, _ accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(ImprovingFont.microLabel(8.5))
                .foregroundColor(BevelColors.textMuted)
            Text(value)
                .font(ImprovingFont.cardTitle(14.5))
                .monospacedDigit()
                .foregroundColor(accent)
            if !sub.isEmpty {
                Text(sub)
                    .font(ImprovingFont.caption(10))
                    .foregroundColor(BevelColors.textSecondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))
    }

    private func miniLegend(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(ImprovingFont.microLabel(9))
                .foregroundColor(BevelColors.textMuted)
        }
    }
}
