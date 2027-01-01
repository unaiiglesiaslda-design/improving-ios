import SwiftUI

/// Dedicated, separate Exercise Logger screen with two clean modes:
/// - **Modo Normal** (default): free-text exercise name interpreted automatically by AI (on-device Apple Intelligence
///   or local biomechanical engine in App Store; Gemini / Apple Intelligence in TestFlight), clear **Unilateral vs Bilateral**
///   explanation with adapted total-weight / total-reps inputs, and fast set logging — zero VBT or sensor clutter.
/// - **Modo Pro**: full sensor-driven VBT movement tracking (automatic rep counting, concentric velocity, VL%, RIR & 1RM)
///   embedded cleanly on demand, enabling Apple Watch 100 Hz IMU streaming only while active.
struct LiveExerciseLoggerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let attachedToLiveWorkout: Bool
    let onClose: () -> Void

    @State private var activeMode: LiveExerciseLoggerMode = .normal
    @State private var exerciseInput: String = ""
    @State private var canonicalName: String = ""
    @State private var isUnilateral: Bool = false
    @State private var trackingMode: ExerciseTrackingMode = .reps
    @State private var detectedMuscles: [MuscleShareEntry] = []
    @State private var aiCue: String? = nil
    @State private var detectedByAI: Bool = false
    @State private var isInterpreting: Bool = false
    @State private var interpretTask: Task<Void, Never>? = nil

    @State private var weightKg: Double = 20.0
    @State private var repsCount: Int = 10
    @State private var durationSeconds: Int = 45

    // Standalone session state (when opened from Fitness without an active live workout)
    @State private var standaloneTitle: String = "Sesión de fuerza"
    @State private var standaloneDurationMin: Int = 45
    @State private var standaloneRpe: Int = 7
    @State private var standaloneExercises: [WorkoutExerciseEntry] = []

    @FocusState private var isNameFocused: Bool

    private var live: LiveWorkoutCoordinator { store.liveWorkout }

    private var currentExercises: [WorkoutExerciseEntry] {
        attachedToLiveWorkout ? live.loggedExercises : standaloneExercises
    }

    var body: some View {
        let _ = colorScheme
        let dark = (colorScheme == .dark)

        VStack(spacing: 0) {
            topHeaderBar(dark: dark)

            if activeMode == .normal {
                normalModeBody(dark: dark)
            } else {
                proModeBody
            }
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onAppear {
            activeMode = live.preferredExerciseMode
            if attachedToLiveWorkout {
                live.setProVbtMode(enabled: activeMode == .pro, store: store)
            }
            if let last = currentExercises.last {
                exerciseInput = last.name
                canonicalName = last.name
                isUnilateral = last.isUnilateral ?? GeminiCoachService.isLikelyUnilateralExercise(last.name)
                trackingMode = last.trackingMode
                detectedMuscles = last.muscleBreakdown
                if let lastSet = last.sets.last {
                    weightKg = lastSet.weightKg
                    repsCount = lastSet.reps ?? 10
                    durationSeconds = lastSet.durationSeconds ?? 45
                }
            }
        }
        .onChange(of: activeMode) { _, newMode in
            live.setPreferredExerciseMode(newMode)
            if attachedToLiveWorkout {
                live.setProVbtMode(enabled: newMode == .pro, store: store)
            } else if newMode == .pro && !store.liveStrengthSession.isSessionActive {
                store.liveStrengthSession.startSession(title: standaloneTitle, fromWatch: false, store: store)
            }
        }
        .onDisappear {
            interpretTask?.cancel()
            interpretTask = nil
            // Save Watch battery immediately when closing the sheet if user was in Normal mode
            if attachedToLiveWorkout && activeMode == .normal {
                live.setProVbtMode(enabled: false, store: store)
            }
        }
    }

    // MARK: - Top Header + Normal / Pro Mode Switcher

    private func topHeaderBar(dark: Bool) -> some View {
        VStack(spacing: 10) {
            HStack {
                Button(action: onClose) {
                    Text(attachedToLiveWorkout ? "Volver" : "Cerrar")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(AiRedesignPalette.card))
                        .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.7))
                }
                .buttonStyle(.plain)

                Spacer()

                Text("Ejercicios")
                    .font(.system(size: 17.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)

                Spacer()

                // Visual balance
                Text("Volver")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .hidden()
            }

            // Crisp 2-mode pill selector: Normal vs Pro
            HStack(spacing: 6) {
                modePill(
                    mode: .normal,
                    title: "Modo Normal",
                    subtitle: "IA · Peso y reps",
                    icon: "sparkles",
                    activeTint: AiRedesignPalette.primaryAccent,
                    dark: dark
                )
                modePill(
                    mode: .pro,
                    title: "Modo Pro",
                    subtitle: "Sensores · VBT",
                    icon: "waveform.path.ecg",
                    activeTint: DetailSemanticColors.recoveryGreen,
                    dark: dark
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private func modePill(
        mode: LiveExerciseLoggerMode,
        title: String,
        subtitle: String,
        icon: String,
        activeTint: Color,
        dark: Bool
    ) -> some View {
        let isSelected = (activeMode == mode)
        return Button {
            AppHaptics.selection()
            withAnimation(.easeInOut(duration: 0.2)) {
                activeMode = mode
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(isSelected ? (dark ? .black : .white) : activeTint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(isSelected ? (dark ? .black : .white) : AiRedesignPalette.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundColor(isSelected ? (dark ? .black.opacity(0.7) : .white.opacity(0.85)) : AiRedesignPalette.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(isSelected ? activeTint : AiRedesignPalette.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(isSelected ? activeTint : AiRedesignPalette.cardBorder, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Modo Normal (AI Interpreter + Unilateral/Bilateral Guidance + Clean Set Builder)

    private func normalModeBody(dark: Bool) -> some View {
        let resolvedName = canonicalName.isEmpty ? exerciseInput.trimmingCharacters(in: .whitespacesAndNewlines) : canonicalName
        let perfSnap = resolvedName.isEmpty ? nil : store.exercisePerformanceSnapshot(for: resolvedName)
        let recentSuggestions = recentExerciseSuggestions()
        let seriesVolumeKg = trackingMode == .reps ? Int((weightKg * Double(repsCount)).rounded()) : 0

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if !attachedToLiveWorkout {
                    standaloneSessionHeaderCard
                }

                exerciseNameCard(dark: dark, perfSnap: perfSnap, recentSuggestions: recentSuggestions)

                lateralityAndSetBuilderCard(dark: dark, seriesVolumeKg: seriesVolumeKg)

                RestTimerCardView(timer: store.restTimer) {
                    store.toggleRestTimer()
                }

                if !currentExercises.isEmpty {
                    loggedExercisesSection
                }

                if !attachedToLiveWorkout && !standaloneExercises.isEmpty {
                    standaloneSaveButton(dark: dark)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 30)
        }
    }

    private func exerciseNameCard(
        dark: Bool,
        perfSnap: ExercisePerformanceSnapshot?,
        recentSuggestions: [String]
    ) -> some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("EJERCICIO")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    Spacer()
                    if isInterpreting {
                        HStack(spacing: 5) {
                            ProgressView().scaleEffect(0.7)
                            Text("Interpretando…")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                        }
                    } else if !detectedMuscles.isEmpty {
                        Text(detectedByAI ? "Interpretado por IA" : "Detectado automáticamente")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                    }
                }

                HStack(spacing: 8) {
                    TextField("Ej. Press banca, Remo unilateral, Búlgaras…", text: $exerciseInput)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .focused($isNameFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            triggerExerciseInterpretation()
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                    Button {
                        isNameFocused = false
                        triggerExerciseInterpretation()
                    } label: {
                        Image(systemName: "sparkles")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(dark ? .black : .white)
                            .frame(width: 44, height: 44)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.primaryAccent))
                    }
                    .buttonStyle(.plain)
                    .disabled(exerciseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isInterpreting)
                }

                if !recentSuggestions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(recentSuggestions, id: \.self) { sug in
                                Button(sug) {
                                    AppHaptics.selection()
                                    exerciseInput = sug
                                    isNameFocused = false
                                    triggerExerciseInterpretation()
                                }
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.6))
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if !detectedMuscles.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(detectedMuscles.prefix(4)) { m in
                                Text("\(m.muscle.rawValue) \(m.sharePct)%")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundColor(m.isPrimary ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4.5)
                                    .background(Capsule().fill(m.isPrimary ? DetailSemanticColors.recoveryGreen.opacity(0.14) : AiRedesignPalette.nestedTile))
                            }
                        }
                    }
                }

                if let cue = aiCue, !cue.isEmpty {
                    Text(cue)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let snap = perfSnap, snap.totalHistoricalSets > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                        Text("Último registro: \(String(format: "%.1f", locale: AppFormatters.esLocale, snap.suggestedWeightKg)) kg · \(snap.suggestedReps) reps")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                    }
                }
            }
            .padding(16)
        }
    }

    private func lateralityAndSetBuilderCard(dark: Bool, seriesVolumeKg: Int) -> some View {
        let latTint = isUnilateral ? DetailSemanticColors.strainWarm : DetailSemanticColors.recoveryGreen
        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("TIPO DE EJECUCIÓN")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        trackingMode = (trackingMode == .reps) ? .time : .reps
                    } label: {
                        Text(trackingMode == .reps ? "Por repeticiones" : "Por tiempo (seg)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 8) {
                    lateralityButton(
                        title: "Bilateral (2 lados)",
                        isSelected: !isUnilateral,
                        accent: AiRedesignPalette.primaryAccent
                    ) {
                        AppHaptics.selection()
                        isUnilateral = false
                    }
                    lateralityButton(
                        title: "Unilateral (1 lado)",
                        isSelected: isUnilateral,
                        accent: DetailSemanticColors.strainWarm
                    ) {
                        AppHaptics.selection()
                        isUnilateral = true
                    }
                }

                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: isUnilateral ? "info.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(latTint)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isUnilateral ? "Cómo anotar un ejercicio unilateral" : "Registro bilateral estándar")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text(isUnilateral
                             ? "Registra el peso total usado y las repeticiones totales sumando ambos lados (ej. si haces 10 izq + 10 der, pon 20 reps)."
                             : "Registra el peso total levantado con ambos lados y las repeticiones normales de la serie.")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(latTint.opacity(0.11)))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(latTint.opacity(0.28), lineWidth: 0.7))

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(isUnilateral ? "Peso total (kg)" : "Peso (kg)")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        Text(weightKg == 0 ? "Peso corporal" : "\(String(format: "%.1f", locale: AppFormatters.esLocale, weightKg)) kg")
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }

                    HStack(spacing: 7) {
                        quickDeltaChip("-5") { weightKg = max(0, weightKg - 5) }
                        quickDeltaChip("-2,5") { weightKg = max(0, weightKg - 2.5) }
                        quickDeltaChip("+2,5") { weightKg = min(500, weightKg + 2.5) }
                        quickDeltaChip("+5") { weightKg = min(500, weightKg + 5) }
                        quickDeltaChip("+10") { weightKg = min(500, weightKg + 10) }
                    }
                }

                Divider().background(AiRedesignPalette.divider)

                if trackingMode == .reps {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(isUnilateral ? "Reps totales (ambos lados)" : "Repeticiones")
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Spacer()
                            Text("\(repsCount)")
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }

                        HStack(spacing: 7) {
                            quickDeltaChip("-2") { repsCount = max(1, repsCount - 2) }
                            quickDeltaChip("-1") { repsCount = max(1, repsCount - 1) }
                            quickDeltaChip("+1") { repsCount = min(200, repsCount + 1) }
                            quickDeltaChip("+2") { repsCount = min(200, repsCount + 2) }
                            if isUnilateral {
                                Button("×2 lados") {
                                    AppHaptics.selection()
                                    repsCount = min(200, repsCount * 2)
                                }
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.strainWarm)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(DetailSemanticColors.strainWarm.opacity(0.16)))
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    HStack {
                        Text("Tiempo de la serie")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        quickDeltaChip("-15s") { durationSeconds = max(5, durationSeconds - 15) }
                        Text("\(durationSeconds) s")
                            .font(.system(size: 17, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(minWidth: 52)
                        quickDeltaChip("+15s") { durationSeconds = min(600, durationSeconds + 15) }
                    }
                }

                HStack {
                    if trackingMode == .reps && seriesVolumeKg > 0 {
                        Text("Volumen serie: \(seriesVolumeKg) kg")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer()
                    Button {
                        addCurrentSet()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .bold))
                            Text("Añadir serie")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(dark ? Color(hex: 0x05140A) : .white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11.5)
                        .background(
                            AiLiquidPrimaryPill(tint: dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x2F6B43))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(exerciseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(16)
        }
    }

    private var standaloneSessionHeaderCard: some View {
        AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Text("SESIÓN DE EJERCICIOS")
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                TextField("Nombre de la sesión", text: $standaloneTitle)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
                HStack {
                    Text("Duración: \(standaloneDurationMin) min")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    quickDeltaChip("-5m") { standaloneDurationMin = max(5, standaloneDurationMin - 5) }
                    quickDeltaChip("+5m") { standaloneDurationMin = min(240, standaloneDurationMin + 5) }
                }
            }
            .padding(14)
        }
    }

    private var loggedExercisesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SERIES REGISTRADAS")
                .font(ImprovingFont.microLabel(10.5))
                .foregroundColor(AiRedesignPalette.textSecondary)
                .padding(.horizontal, 2)

            ForEach(currentExercises) { ex in
                AiSurfaceCard(cornerRadius: 19) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 8) {
                            Text(ex.name)
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                            if ex.isUnilateral == true {
                                Text("Unilateral")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundColor(DetailSemanticColors.strainWarm)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(Capsule().fill(DetailSemanticColors.strainWarm.opacity(0.14)))
                            }
                            Spacer()
                            Text("\(ex.sets.count) series")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }

                        ForEach(Array(ex.sets.enumerated()), id: \.element.id) { idx, s in
                            HStack {
                                Text("Serie \(idx + 1)")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                                    .frame(width: 56, alignment: .leading)
                                if ex.trackingMode == .reps {
                                    Text("\(String(format: "%.1f", locale: AppFormatters.esLocale, s.weightKg)) kg × \(s.reps ?? 0) \(ex.isUnilateral == true ? "reps tot." : "reps")")
                                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                } else {
                                    Text("\(String(format: "%.1f", locale: AppFormatters.esLocale, s.weightKg)) kg · \(s.durationSeconds ?? 0) s")
                                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                }
                                Spacer()
                                Button {
                                    removeSet(exerciseId: ex.id, setId: s.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 12))
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(14)
                }
            }
        }
    }

    private func standaloneSaveButton(dark: Bool) -> some View {
        let totalSets = standaloneExercises.reduce(0) { $0 + $1.sets.count }
        let totalVol = Int(standaloneExercises.reduce(0.0) { $0 + $1.totalVolumeKg }.rounded())
        return Button {
            saveStandaloneSession()
        } label: {
            Text("Guardar sesión (\(totalSets) series · \(totalVol) kg)")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(dark ? Color(hex: 0x05140A) : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    AiLiquidPrimaryPill(tint: dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x2F6B43))
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Modo Pro (Embedded VBT / Movement Tracking)

    private var proModeBody: some View {
        LiveStrengthVbtScreen(
            store: store,
            embeddedInSheet: true,
            hideFinishActions: attachedToLiveWorkout,
            onClose: onClose
        )
    }

    // MARK: - Helpers & Actions

    private func lateralityButton(title: String, isSelected: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundColor(isSelected ? .white : AiRedesignPalette.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isSelected ? accent : AiRedesignPalette.nestedTile)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isSelected ? accent : AiRedesignPalette.nestedBorder, lineWidth: 0.7)
                )
        }
        .buttonStyle(.plain)
    }

    private func quickDeltaChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            Text(label)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.6))
        }
        .buttonStyle(.plain)
    }

    private func triggerExerciseInterpretation() {
        let raw = exerciseInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }

        // Instant local preview first so UI never lags
        let localProfile = GeminiCoachService.interpretLiveVbtExerciseLocally(raw)
        canonicalName = localProfile.canonicalName
        detectedMuscles = localProfile.muscleBreakdown
        isUnilateral = !localProfile.isBilateral
        let low = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
        if low.contains("plancha") || low.contains("plank") || low.contains("cuelgue") || low.contains("isometr") || low.contains("granjero") {
            trackingMode = .time
        } else {
            trackingMode = .reps
        }
        aiCue = localProfile.biomechanicalCue
        detectedByAI = false

        let snap = store.exercisePerformanceSnapshot(for: localProfile.canonicalName)
        if snap.totalHistoricalSets > 0 {
            weightKg = snap.suggestedWeightKg
            repsCount = snap.suggestedReps
        } else if let extractedW = localProfile.extractedWeightKg, extractedW > 0 {
            weightKg = extractedW
        }

        // Async AI refinement (strictly App Store compliant: on-device Apple Intelligence in -DAPP_STORE,
        // active engine in TestFlight)
        interpretTask?.cancel()
        isInterpreting = true
        interpretTask = Task { @MainActor in
            if !AppDistributionChannel.supportsCloudGemini || store.coachAIEngine == .appleIntelligence {
                if let ai = await AppleIntelligenceCoachService.shared.interpretStrengthExercise(name: raw) {
                    guard !Task.isCancelled else { return }
                    canonicalName = ai.canonicalName
                    exerciseInput = ai.canonicalName
                    detectedMuscles = ai.muscles
                    isUnilateral = ai.isUnilateral
                    trackingMode = ai.trackingMode
                    aiCue = ai.shortCue
                    detectedByAI = true
                }
            } else if store.isAIEnabled && store.effectiveCloudAIAllowed {
                let res = await GeminiCoachService.shared.interpretLiveVbtExerciseWithAI(
                    exerciseQuery: raw,
                    apiKey: store.geminiApiKey,
                    selectedModel: store.selectedGeminiModel,
                    allowCloudAI: store.effectiveCloudAIAllowed,
                    allowKeylessFallback: store.allowKeylessAIFallback
                )
                guard !Task.isCancelled else { return }
                canonicalName = res.canonicalName
                exerciseInput = res.canonicalName
                detectedMuscles = res.muscleBreakdown
                isUnilateral = !res.isBilateral
                aiCue = res.biomechanicalCue
                detectedByAI = res.usedLiveAI
            }
            isInterpreting = false
        }
    }

    private func addCurrentSet() {
        let nameToUse = (canonicalName.isEmpty ? exerciseInput : canonicalName)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nameToUse.isEmpty else { return }
        let muscles = detectedMuscles.isEmpty
            ? GeminiCoachService.inferBiomechanicalMuscles(for: nameToUse)
            : detectedMuscles

        if attachedToLiveWorkout {
            live.addNormalExerciseSet(
                exerciseName: nameToUse,
                trackingMode: trackingMode,
                weightKg: weightKg,
                reps: trackingMode == .reps ? repsCount : nil,
                durationSeconds: trackingMode == .time ? durationSeconds : nil,
                isUnilateral: isUnilateral,
                muscleBreakdown: muscles,
                aiExplanation: aiCue,
                detectedByAI: detectedByAI
            )
        } else {
            let newSet = WorkoutExerciseSetEntry(
                weightKg: max((weightKg * 2.0).rounded() / 2.0, 0),
                reps: trackingMode == .reps ? max(repsCount, 1) : nil,
                durationSeconds: trackingMode == .time ? max(durationSeconds, 5) : nil,
                setKind: .effective,
                completed: true
            )
            if let idx = standaloneExercises.firstIndex(where: {
                $0.name.compare(nameToUse, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }) {
                standaloneExercises[idx].sets.append(newSet)
                standaloneExercises[idx].isUnilateral = isUnilateral
            } else {
                standaloneExercises.append(WorkoutExerciseEntry(
                    name: nameToUse,
                    trackingMode: trackingMode,
                    sets: [newSet],
                    muscleBreakdown: muscles,
                    aiExplanation: aiCue,
                    detectedByAI: detectedByAI,
                    isUnilateral: isUnilateral
                ))
            }
        }
        AppHaptics.success()
    }

    private func removeSet(exerciseId: String, setId: String) {
        AppHaptics.selection()
        if attachedToLiveWorkout {
            live.removeExerciseSet(exerciseId: exerciseId, setId: setId)
        } else if let idx = standaloneExercises.firstIndex(where: { $0.id == exerciseId }) {
            standaloneExercises[idx].sets.removeAll { $0.id == setId }
            if standaloneExercises[idx].sets.isEmpty {
                standaloneExercises.remove(at: idx)
            }
        }
    }

    private func saveStandaloneSession() {
        let title = standaloneTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Fuerza tradicional"
            : standaloneTitle
        let flatSets: [StrengthLoggedSet] = standaloneExercises.flatMap { ex in
            let prim = ex.muscleBreakdown.filter(\.isPrimary).map(\.muscle)
            let sec = ex.muscleBreakdown.filter { !$0.isPrimary }.map(\.muscle)
            return ex.sets.map { s in
                StrengthLoggedSet(
                    id: UUID().uuidString,
                    dateIso: store.selectedDateIso,
                    exercise: ex.name,
                    reps: s.reps ?? max((s.durationSeconds ?? 30) / 3, 1),
                    weightKg: s.weightKg,
                    primaryMuscles: prim.isEmpty ? [.pectorales] : prim,
                    secondaryMuscles: sec,
                    completed: true
                )
            }
        }
        let wid = "manual_ex_\(Int64(Date().timeIntervalSince1970))"
        store.logCompletedStrengthSession(
            title: title,
            durationMin: standaloneDurationMin,
            kcal: standaloneDurationMin * 5,
            sets: flatSets,
            rpe: standaloneRpe,
            customWorkoutId: wid
        )
        store.saveWorkoutExercises(workoutId: wid, dateIso: store.selectedDateIso, exercises: standaloneExercises)
        AppHaptics.success()
        onClose()
    }

    private func recentExerciseSuggestions() -> [String] {
        var seen: Set<String> = []
        var out: [String] = []
        let recentNames = store.completedStrengthLogsByDate
            .sorted { $0.key > $1.key }
            .prefix(14)
            .flatMap(\.value)
            .map(\.exercise)
        for name in recentNames {
            let key = name.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                out.append(name)
            }
            if out.count >= 6 { break }
        }
        let defaults = ["Press banca", "Remo unilateral con mancuerna", "Sentadilla búlgara", "Jalón al pecho", "Curl alterno"]
        for d in defaults where out.count < 6 {
            if !seen.contains(d.lowercased()) {
                seen.insert(d.lowercased())
                out.append(d)
            }
        }
        return out
    }
}
