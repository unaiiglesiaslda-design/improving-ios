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
    var store: ImprovingStore
    let onOpenLive: () -> Void

    @State private var pulse = false

    var body: some View {
        let live = store.liveStrengthSession
        if live.isSessionActive {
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
                                    .scaleEffect(pulse ? 1.35 : 0.9)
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
                                Text("12 EJES")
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
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    pulse = true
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
    let onClose: () -> Void

    @State private var exerciseInput: String = ""
    @State private var weightInput: Double = 20.0
    @State private var showCatalogPicker: Bool = false
    @State private var catalogQuery: String = ""
    @State private var inspectedSet: InspectedFinishedSetContext? = nil
    @State private var showDiscardConfirm: Bool = false

    private var live: LiveStrengthSessionController { store.liveStrengthSession }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    liveHeaderCard
                    exerciseAndWeightCard
                    livePhaseWaveformCard
                    if let rest = live.smartRest {
                        smartHrrRestCard(rest)
                    }
                    if live.dualWristFusionActive || live.liveAsymmetryPct != nil {
                        biWristAsymmetryCard
                    }
                    if !live.currentSetReps.isEmpty {
                        inProgressRepStripCard
                    }
                    completedSetsHistoryCard
                    actionFooterButtons
                }
                .padding(16)
                .padding(.bottom, 28)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Ejercicio en directo")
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
            .onAppear {
                if !live.isSessionActive {
                    live.startSession(title: "Fuerza funcional", fromWatch: false, store: store)
                } else {
                    live.ensureWhoopImuStreamingIfConnected(store: store)
                }
                exerciseInput = live.selectedExerciseName
                weightInput = live.selectedWeightKg
            }
            .sheet(isPresented: $showCatalogPicker) {
                liveCatalogPickerSheet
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
                Text("Se detendrá el sensor IMU 100 Hz de la WHOOP y se descartarán las series no guardadas.")
            }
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

                // Active Sensor Pills (Phase 1 WHOOP 4.0 100 Hz + Phase 3 Watch 50 Hz Bi-Wrist)
                HStack(spacing: 6) {
                    sensorStatusPill(
                        icon: "waveform.path.ecg",
                        label: live.whoopImuStreaming ? "WHOOP 100 Hz (\(live.whoopPacketsReceived))" : (store.whoopConnected ? "WHOOP lista" : "WHOOP sin enlace"),
                        active: live.whoopImuStreaming
                    )
                    sensorStatusPill(
                        icon: "applewatch",
                        label: live.watchMotionActive ? "Watch 50 Hz" : (live.startedFromWatch ? "Watch en vivo" : "Watch en espera"),
                        active: live.watchMotionActive || live.startedFromWatch
                    )
                    if live.dualWristFusionActive {
                        Text("12 EJES")
                            .font(ImprovingFont.microLabel(9))
                            .foregroundColor(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(BevelColors.emeraldEnd))
                    }
                }

                if !store.whoopConnected {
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
                } else if !live.whoopImuStreaming {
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
            .padding(14)
        }
    }

    // MARK: - 2. Simple Exercise + Weight Setup ("Solo metes ejercicio y peso")

    private var exerciseAndWeightCard: some View {
        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("EJERCICIO Y PESO")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        showCatalogPicker = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11, weight: .bold))
                            Text("Catálogo")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.bold)
                        }
                        .foregroundColor(BevelColors.skyBlue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(BevelColors.skySoftBg))
                    }
                    .buttonStyle(.plain)
                }

                TextField("Ej: Remo con mancuerna, Press banca…", text: $exerciseInput)
                    .font(ImprovingFont.cardTitle(15))
                    .foregroundColor(BevelColors.textPrimary)
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))
                    .onChange(of: exerciseInput) { _, val in
                        live.configureExercise(name: val, weightKg: weightInput, store: store)
                    }

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("PESO ACTUAL")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                        Text(weightInput <= 0 ? "Peso corporal" : String(format: "%.1f kg", locale: Locale(identifier: "es_ES"), weightInput))
                            .font(ImprovingFont.sectionTitle(18))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                    }
                    Spacer()
                    weightStepPill("-2,5") {
                        weightInput = max(0, weightInput - 2.5)
                        live.configureExercise(name: exerciseInput, weightKg: weightInput, store: store)
                    }
                    weightStepPill("+2,5") {
                        weightInput = min(400, weightInput + 2.5)
                        live.configureExercise(name: exerciseInput, weightKg: weightInput, store: store)
                    }
                    weightStepPill("+5") {
                        weightInput = min(400, weightInput + 5.0)
                        live.configureExercise(name: exerciseInput, weightKg: weightInput, store: store)
                    }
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
                        Text(live.isRepDetectionArmed
                             ? "Empieza a moverte: cuenta reps, velocidad y profundidad solo"
                             : "Conteo pausado (caminando / cambiando discos)")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(live.isRepDetectionArmed ? BevelColors.textSecondary : BevelColors.amberStart)
                    }
                    Spacer()
                    phasePill(live.currentPhase)
                }

                // 1-tap Arm / Pause rep-detection bar (prevents phantom reps while walking or loading plates!)
                HStack(spacing: 8) {
                    Button {
                        AppHaptics.selection()
                        live.setRepDetectionArmed(!live.isRepDetectionArmed, store: store)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: live.isRepDetectionArmed ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text(live.isRepDetectionArmed ? "Pausar conteo" : "Armar conteo")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.bold)
                        }
                        .foregroundColor(live.isRepDetectionArmed ? BevelColors.amberStart : BevelColors.emeraldEnd)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(live.isRepDetectionArmed ? BevelColors.amberSoftBg : BevelColors.greenSoftBg))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Text(live.isRepDetectionArmed ? "● Sensor armado" : "○ En pausa")
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(live.isRepDetectionArmed ? BevelColors.emeraldEnd : BevelColors.textMuted)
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

    // MARK: - 5. Phase 3 · Bi-Wrist Asymmetry Radar Card (WHOOP Left + Apple Watch Right)

    private var biWristAsymmetryCard: some View {
        let asym = live.liveAsymmetryPct ?? 0.0
        let absAsym = abs(asym)
        let tone: Color = absAsym >= 10.0 ? BevelColors.coralHigh : (absAsym >= 6.0 ? BevelColors.amberStart : BevelColors.emeraldEnd)
        let normalizedOffset = min(max(asym / 25.0, -1.0), 1.0)

        return BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Image(systemName: "arrow.left.and.right.circle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(tone)
                    Text("FUSIÓN BI-MUÑECA · ASIMETRÍA IZQ / DER")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    Text(String(format: "%.0f %% · %@", absAsym, live.liveAsymmetrySide ?? "Equilibrado"))
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.bold)
                        .foregroundColor(tone)
                }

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

                HStack {
                    Text("IZQ · WHOOP 4.0")
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    Text("0 %")
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    Text("DER · APPLE WATCH")
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(BevelColors.textMuted)
                }
            }
            .padding(14)
        }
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
                                Text("R\(rep.repNumber)")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textMuted)
                                Text(String(format: "%.2f", rep.concentricMeanVelMs))
                                    .font(ImprovingFont.cardTitle(13.5))
                                    .monospacedDigit()
                                    .foregroundColor(velocityColor(velLoss: rep.velocityLossPct))
                                Text("\(rep.depthPct)%")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .monospacedDigit()
                                    .foregroundColor(rep.isPartialRep ? BevelColors.amberStart : BevelColors.textSecondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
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
            AppHaptics.success()
            _ = live.finishAndSaveWorkout(into: store)
            onClose()
        } label: {
            let label = live.targetWorkoutIdToAttach != nil
                ? "Guardar series en este entrenamiento (\(live.totalCompletedSetsCount))"
                : "Finalizar y guardar entreno (\(live.totalCompletedSetsCount) series)"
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

    // MARK: - Catalog Picker Sheet

    private var liveCatalogPickerSheet: some View {
        let q = catalogQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = q.isEmpty
            ? StrengthCatalogExercise.all
            : StrengthCatalogExercise.all.filter {
                $0.name.lowercased().contains(q) || $0.category.lowercased().contains(q)
            }
        return NavigationStack {
            List(filtered) { item in
                Button {
                    exerciseInput = item.name
                    weightInput = item.defaultWeightKg
                    live.selectCatalogExercise(item, store: store)
                    showCatalogPicker = false
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(ImprovingFont.cardTitle(14.5))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("\(item.category) · \(item.equipment)")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        Spacer()
                        Text(item.defaultWeightKg > 0 ? "\(Int(item.defaultWeightKg)) kg" : "Corporal")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.skyBlue)
                    }
                }
            }
            .searchable(text: $catalogQuery, prompt: "Buscar ejercicio (ej. Remo, Press…)")
            .navigationTitle("Elegir ejercicio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { showCatalogPicker = false }
                }
            }
        }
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

    private func weightStepPill(_ text: String, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            Text(text)
                .font(ImprovingFont.caption(12))
                .fontWeight(.bold)
                .foregroundColor(BevelColors.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Capsule().fill(BevelColors.cardSubtle))
        }
        .buttonStyle(.plain)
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
                ctx.stroke(grid, with: .color(.white.opacity(0.07)), style: StrokeStyle(lineWidth: 0.7, dash: [4, 4]))
            }

            guard points.count >= 2 else { return }
            let disps = points.map(\.displacementCm)
            let minD = min(disps.min() ?? -10.0, -5.0)
            let maxD = max(disps.max() ?? 35.0, 20.0)
            let span = max(maxD - minD, 15.0)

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
                let col: Color = {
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
                ctx.fill(dot, with: .color(.white))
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
    @State private var draftWeightKg: Double
    @State private var draftReps: Int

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
        _draftWeightKg = State(initialValue: setEntry.weightKg)
        _draftReps = State(initialValue: max(setEntry.reps ?? 1, 1))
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
            .navigationTitle("Detalle · Serie \(setNumber)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
            .onChange(of: setEntry.id) { _, _ in
                draftWeightKg = setEntry.weightKg
                draftReps = max(setEntry.reps ?? 1, 1)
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
                        let wText = draftWeightKg > 0 ? String(format: "%.1f kg × ", locale: Locale(identifier: "es_ES"), draftWeightKg) : "Peso corporal × "
                        Text("Serie \(setNumber) · \(wText)\(draftReps) reps")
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
                        if onUpdateSet != nil {
                            Button {
                                AppHaptics.selection()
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
                        HStack {
                            Text("Peso")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            Button {
                                AppHaptics.selection()
                                draftWeightKg = max(0, draftWeightKg - 2.5)
                            } label: {
                                Text("-2,5")
                                    .font(ImprovingFont.caption(11.5)).fontWeight(.bold)
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.horizontal, 9).padding(.vertical, 5)
                                    .background(Capsule().fill(BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                            Text(draftWeightKg <= 0 ? "Corporal" : String(format: "%.1f kg", locale: Locale(identifier: "es_ES"), draftWeightKg))
                                .font(ImprovingFont.cardTitle(14))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(minWidth: 64)
                            Button {
                                AppHaptics.selection()
                                draftWeightKg = min(400, draftWeightKg + 2.5)
                            } label: {
                                Text("+2,5")
                                    .font(ImprovingFont.caption(11.5)).fontWeight(.bold)
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.horizontal, 9).padding(.vertical, 5)
                                    .background(Capsule().fill(BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                        }

                        HStack {
                            Text("Repeticiones")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            Button {
                                AppHaptics.selection()
                                draftReps = max(1, draftReps - 1)
                            } label: {
                                Text("-1")
                                    .font(ImprovingFont.caption(11.5)).fontWeight(.bold)
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.horizontal, 11).padding(.vertical, 5)
                                    .background(Capsule().fill(BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                            Text("\(draftReps) reps")
                                .font(ImprovingFont.cardTitle(14))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(minWidth: 64)
                            Button {
                                AppHaptics.selection()
                                draftReps = min(100, draftReps + 1)
                            } label: {
                                Text("+1")
                                    .font(ImprovingFont.caption(11.5)).fontWeight(.bold)
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.horizontal, 11).padding(.vertical, 5)
                                    .background(Capsule().fill(BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            AppHaptics.success()
                            onUpdateSet(draftWeightKg, draftReps)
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
                                .fill(Color.white.opacity(0.65))
                                .frame(width: 1.2)
                                .position(x: x, y: geo.size.height / 2)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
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

    private func biWristDetailCard(_ vbt: VbtSetTelemetry) -> some View {
        let asym = vbt.avgAsymmetryPct ?? 0
        let absA = abs(asym)
        let color: Color = absA >= 10 ? BevelColors.coralHigh : (absA >= 6 ? BevelColors.amberStart : BevelColors.emeraldEnd)
        return BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("FUSIÓN BI-MUÑECA (WHOOP IZQ + WATCH DER)")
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
                        "Izquierda (WHOOP)",
                        vbt.leftMeanVelMs.map { String(format: "%.2f m/s", $0) } ?? "--",
                        vbt.leftAvgRomCm.map { String(format: "ROM %.0f cm", $0) } ?? "",
                        BevelColors.skyBlue
                    )
                    metricTile(
                        "Derecha (Watch)",
                        vbt.rightMeanVelMs.map { String(format: "%.2f m/s", $0) } ?? "--",
                        vbt.rightAvgRomCm.map { String(format: "ROM %.0f cm", $0) } ?? "",
                        BevelColors.emeraldEnd
                    )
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
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(width: 28, alignment: .leading)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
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
                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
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
                Text("Esta serie no se grabó con el sensor de movimiento en directo. Usa «Añadir ejercicio → En directo» con tu WHOOP 4.0 o Apple Watch para registrar la curva concéntrica/excéntrica, velocidad, profundidad y RIR automático.")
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
