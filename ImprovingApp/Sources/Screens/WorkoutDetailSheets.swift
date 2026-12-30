import SwiftUI
import MapKit

// MARK: - RPE Descriptor Helper (1...10 Spanish Scale)

enum WorkoutRPEDescriptor {
    static func info(for rpe: Int) -> (title: String, subtitle: String, color: Color) {
        switch rpe {
        case 1: return ("Muy suave", "Esfuerzo mínimo, respiración completamente tranquila.", Color(hex: 0x60A5FA))
        case 2: return ("Suave", "Ritmo muy cómodo, puedes hablar sin ningún esfuerzo.", Color(hex: 0x38BDF8))
        case 3: return ("Ligero", "Activación suave, conversación fluida y constante.", Color(hex: 0x22C55E))
        case 4: return ("Moderado", "Respiración ligeramente acelerada, ritmo sostenible.", Color(hex: 0x84CC16))
        case 5: return ("Agotador", "Esfuerzo intenso, respiración pesada, dificultad para hablar.", Color(hex: 0xEAB308))
        case 6: return ("Fuerte", "Ritmo exigente que requiere concentración y control.", Color(hex: 0xF59E0B))
        case 7: return ("Duro", "Fatiga clara, solo puedes decir frases cortas.", Color(hex: 0xF97316))
        case 8: return ("Muy duro", "Falta de aire incómoda, pero aún puedes decir una frase.", Color(hex: 0xEA580C))
        case 9: return ("Casi máximo", "Al límite, apenas puedes decir un par de palabras.", Color(hex: 0xEF4444))
        default: return ("Máximo", "Esfuerzo total absoluto, imposible sostener más tiempo.", Color(hex: 0xDC2626))
        }
    }
}

// MARK: - AI-Powered Strength Exercise Logger Sheet (Añadir ejercicios con IA — Light & OLED Dark)

struct WorkoutAIExerciseLoggerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let workout: EffortEventItem
    let initialExerciseToEdit: WorkoutExerciseEntry?
    let onClose: () -> Void

    enum EntryTab: String, CaseIterable {
        case guided = "Por ejercicio"
        case live = "En directo"
        case freeText = "Texto libre IA"
    }

    private var availableTabs: [EntryTab] {
        store.isAIEnabled ? [.guided, .live, .freeText] : [.guided, .live]
    }

    @State private var selectedTab: EntryTab = .guided

    // Guided AI mode state
    @State private var exerciseNameDraft: String = ""
    @State private var trackingMode: ExerciseTrackingMode = .reps
    @State private var setsDraft: [WorkoutExerciseSetEntry] = [
        WorkoutExerciseSetEntry(weightKg: 0, reps: 10, durationSeconds: nil)
    ]
    @State private var detectedMuscles: [MuscleShareEntry] = []
    @State private var aiNote: String? = nil
    @State private var detectedByLiveAI: Bool = false
    @State private var isAnalyzingExercise: Bool = false
    @State private var analysisBanner: String? = nil
    @State private var showManualMusclePicker: Bool = false

    // Free-text multi-exercise AI mode state
    @State private var freeTextDraft: String = ""
    @State private var freeTextParsed: [WorkoutExerciseEntry] = []
    @State private var isAnalyzingFreeText: Bool = false
    @State private var freeTextStatus: String? = nil

    private var isEditingExisting: Bool { initialExerciseToEdit != nil }

    var body: some View {
        let _ = colorScheme
        VStack(spacing: 0) {
            // Custom Top Bar matching mockups (`Cancelar` pill left, centered title)
            HStack {
                Button(action: onClose) {
                    Text("Cancelar")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(AiLiquidGlassCapsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Text(isEditingExisting ? "Editar ejercicio" : (store.isAIEnabled ? "Añadir ejercicios con IA" : "Añadir ejercicios"))
                    .font(.system(size: 17.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)

                Spacer()

                Text("Cancelar")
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
                    if !isEditingExisting {
                        // 3-Segment Floating Capsule Bar
                        HStack(spacing: 4) {
                            ForEach(availableTabs, id: \.self) { t in
                                let active = selectedTab == t
                                Button {
                                    AppHaptics.selection()
                                    selectedTab = t
                                } label: {
                                    Text(t.rawValue)
                                        .font(.system(size: 13, weight: active ? .semibold : .medium, design: .rounded))
                                        .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(
                                            Group {
                                                if active {
                                                    AiLiquidGlassCapsule()
                                                }
                                            }
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                        .background(Capsule().fill(AiRedesignPalette.nestedTile))
                        .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                    }

                    if isEditingExisting || selectedTab == .guided {
                        guidedExerciseForm
                    } else if selectedTab == .live {
                        liveExerciseLaunchCard
                    } else {
                        freeTextAIForm
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onAppear {
            if let ex = initialExerciseToEdit {
                exerciseNameDraft = ex.name
                trackingMode = ex.trackingMode
                setsDraft = ex.sets.isEmpty
                    ? [WorkoutExerciseSetEntry(weightKg: 0, reps: ex.trackingMode == .reps ? 10 : nil, durationSeconds: ex.trackingMode == .time ? 45 : nil)]
                    : ex.sets
                detectedMuscles = ex.muscleBreakdown
                aiNote = ex.aiExplanation
                detectedByLiveAI = ex.detectedByAI
            }
        }
    }

    // MARK: - Mode Live: Real-Time VBT Sensor Exercise

    private var liveExerciseLaunchCard: some View {
        let dark = (colorScheme == .dark)
        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(AiRedesignPalette.emeraldPillBg)
                            .frame(width: 38, height: 38)
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("EJERCICIO EN DIRECTO · VBT")
                            .font(ImprovingFont.microLabel(10))
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                        Text(AppDistributionChannel.supportsProprietaryWearableProtocols
                             ? "Sensor WHOOP 4.0 + Apple Watch"
                             : "Apple Watch + Sensor cardíaco")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                }

                Text("Introduce solo el nombre del ejercicio y el peso. La app dibuja en tiempo real las fases concéntrica y excéntrica, cuenta repeticiones, mide profundidad/ROM, estima RIR/intensidad y guarda cada serie con su minuto exacto.")
                    .font(ImprovingFont.caption(13))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    if AppDistributionChannel.supportsProprietaryWearableProtocols {
                        if !store.whoopConnected && store.helioConnected {
                            Label(store.helioLiveHrBpm.map { "Helio ♥ \($0) ppm" } ?? "Helio Strap activa", systemImage: "waveform.path.ecg")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                        } else {
                            Label(store.whoopConnected ? "WHOOP 100 Hz lista" : "WHOOP sin conectar", systemImage: "waveform.path.ecg")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .foregroundColor(store.whoopConnected ? AiRedesignPalette.emeraldPillFg : DetailSemanticColors.strainWarm)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(store.whoopConnected ? AiRedesignPalette.emeraldPillBg : DetailSemanticColors.strainWarm.opacity(0.14)))
                        }
                    } else if store.helioConnected {
                        Label(store.helioLiveHrBpm.map { "Sensor ♥ \($0) ppm" } ?? "Sensor BLE activo", systemImage: "waveform.path.ecg")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.semibold)
                            .foregroundColor(AiRedesignPalette.emeraldPillFg)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                    }

                    Label(store.liveStrengthSession.startedFromWatch ? "Watch en directo" : "Bi-muñeca lista", systemImage: "applewatch")
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.semibold)
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                }

                Button {
                    AppHaptics.success()
                    onClose()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        store.openLiveWorkout(attachTo: workout)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text("Abrir Ejercicio en directo")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(dark ? Color(hex: 0x06150C) : .white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(AiLiquidPrimaryPill(tint: dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249)))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
    }

    // MARK: - Mode 1: Guided Exercise with AI Muscle Detection + Reps or Time Sets

    private var guidedExerciseForm: some View {
        let dark = (colorScheme == .dark)
        return VStack(alignment: .leading, spacing: 14) {
            // 1. Exercise name + AI muscle detector button
            AiSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 7) {
                        Image(systemName: store.isAIEnabled ? "sparkles" : "dumbbell.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                        Text(store.isAIEnabled ? "EJERCICIO Y DETECCIÓN MUSCULAR IA" : "EJERCICIO Y MÚSCULOS")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }

                    TextField("Ej: Press inclinado mancuernas, Plancha…", text: $exerciseNameDraft)
                        .font(ImprovingFont.body(14.5))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                        .onSubmit {
                            Task { await runGuidedAIAnalysis() }
                        }

                    Button {
                        Task { await runGuidedAIAnalysis() }
                    } label: {
                        HStack(spacing: 8) {
                            if isAnalyzingExercise {
                                ProgressView().scaleEffect(0.8).tint(AiRedesignPalette.primaryAccent)
                            } else {
                                Image(systemName: store.isAIEnabled ? "wand.and.stars" : "figure.strengthtraining.traditional")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            Text(
                                store.isAIEnabled
                                    ? (isAnalyzingExercise ? "Analizando músculos con IA…" : "Detectar músculos con IA")
                                    : "Asignar músculos (local)"
                            )
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                    }
                    .buttonStyle(.plain)
                    .disabled(exerciseNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAnalyzingExercise)
                    .opacity(exerciseNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1.0)

                    if let banner = analysisBanner {
                        HStack(spacing: 6) {
                            Image(systemName: detectedByLiveAI ? "sparkles" : "cpu")
                                .font(.system(size: 11, weight: .bold))
                            Text(banner)
                                .font(ImprovingFont.caption(11.5))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundColor(detectedByLiveAI ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.primaryAccent)
                    }
                }
                .padding(16)
            }

            // 2. Detected Muscles Card
            AiSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        Text("MÚSCULOS INVOLUCRADOS")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Spacer()
                        Button {
                            AppHaptics.selection()
                            showManualMusclePicker.toggle()
                        } label: {
                            Text(showManualMusclePicker ? "Ocultar ajuste" : "Ajustar")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                        }
                        .buttonStyle(.plain)
                    }

                    if detectedMuscles.isEmpty {
                        Text(
                            store.isAIEnabled
                                ? "Escribe el nombre del ejercicio arriba y pulsa «Detectar músculos con IA» para identificar automáticamente músculos primarios y secundarios."
                                : "Escribe el nombre del ejercicio arriba y pulsa «Asignar músculos (local)», o toca «Ajustar» para elegirlos manualmente."
                        )
                        .font(ImprovingFont.caption(13))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(spacing: 9) {
                            ForEach(detectedMuscles) { item in
                                HStack(spacing: 10) {
                                    MuscleMiniThumbnailView(
                                        muscle: item.muscle,
                                        color: item.isPrimary ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.sleepBlue
                                    )
                                    .scaleEffect(0.76)
                                    .frame(width: 32, height: 32)

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(item.muscle.rawValue)
                                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                                .foregroundColor(AiRedesignPalette.textPrimary)
                                            Text(item.isPrimary ? "Primario" : "Secundario")
                                                .font(ImprovingFont.microLabel(9))
                                                .foregroundColor(item.isPrimary ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.textSecondary)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(item.isPrimary ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.nestedTile))
                                        }
                                        GeometryReader { geo in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(AiRedesignPalette.trackFill).frame(height: 5)
                                                Capsule()
                                                    .fill(item.isPrimary ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.sleepBlue)
                                                    .frame(width: max(8, geo.size.width * CGFloat(item.sharePct) / 100.0), height: 5)
                                            }
                                        }
                                        .frame(height: 5)
                                    }

                                    Text("\(item.sharePct)%")
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                        .frame(width: 38, alignment: .trailing)
                                }
                            }
                        }

                        if let note = aiNote, !note.isEmpty {
                            Text(note)
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .padding(.top, 2)
                        }
                    }

                    if showManualMusclePicker {
                        Divider().background(AiRedesignPalette.divider)
                        Text("Toca para añadir o quitar músculos:")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], spacing: 6) {
                            ForEach(MuscleGroupKind.allCases) { m in
                                let selected = detectedMuscles.contains(where: { $0.muscle == m })
                                Button {
                                    AppHaptics.selection()
                                    toggleManualMuscle(m)
                                } label: {
                                    Text(m.rawValue)
                                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                        .foregroundColor(selected ? (dark ? Color(hex: 0x06150C) : .white) : AiRedesignPalette.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 6.5)
                                        .background(Capsule().fill(selected ? (dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249)) : AiRedesignPalette.nestedTile))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }

            // 3. Sets Configuration: Reps OR Time + Weight
            AiSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("SERIES, PESO Y MODO")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Spacer()
                        Text("\(setsDraft.count) serie\(setsDraft.count == 1 ? "" : "s")")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                    }

                    // 2-Segment Mode Switcher
                    HStack(spacing: 4) {
                        modeSegmentButton(title: "Por repeticiones", active: trackingMode == .reps) {
                            switchTrackingMode(to: .reps)
                        }
                        modeSegmentButton(title: "Por tiempo (seg)", active: trackingMode == .time) {
                            switchTrackingMode(to: .time)
                        }
                    }
                    .padding(3.5)
                    .background(Capsule().fill(AiRedesignPalette.nestedTile))
                    .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                    ForEach(Array(setsDraft.enumerated()), id: \.element.id) { idx, _ in
                        setEditorRow(index: idx)
                    }

                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.selection()
                            let last = setsDraft.last
                            setsDraft.append(
                                WorkoutExerciseSetEntry(
                                    weightKg: last?.weightKg ?? 0,
                                    reps: trackingMode == .reps ? (last?.reps ?? 10) : nil,
                                    durationSeconds: trackingMode == .time ? (last?.durationSeconds ?? 45) : nil
                                )
                            )
                        } label: {
                            Label("Añadir serie", systemImage: "plus.circle")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                        }
                        .buttonStyle(.plain)

                        if trackingMode == .time {
                            Menu {
                                ForEach([30, 45, 60, 90, 120], id: \.self) { sec in
                                    let minPart = sec / 60
                                    let remPart = sec % 60
                                    let secLabel = sec >= 60
                                        ? (remPart > 0 ? "\(minPart) min \(remPart) s en todas" : "\(minPart) min en todas")
                                        : "\(sec) s en todas"
                                    Button(secLabel) {
                                        for i in setsDraft.indices {
                                            setsDraft[i].durationSeconds = sec
                                        }
                                    }
                                }
                            } label: {
                                Label("Rápido", systemImage: "timer")
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                    .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                            }
                        }
                    }

                    Text("Deja Peso en 0 kg si es un ejercicio con peso corporal (ej. dominadas, flexiones, plancha).")
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
                .padding(16)
            }

            // Bottom Save CTA
            Button {
                Task { await saveGuidedExercise() }
            } label: {
                Text(isEditingExisting ? "Guardar cambios del ejercicio" : "Guardar ejercicio en el entrenamiento")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(dark ? Color(hex: 0x06150C) : .white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249)))
            }
            .buttonStyle(.plain)
            .disabled(exerciseNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || setsDraft.isEmpty || isAnalyzingExercise)
            .opacity(exerciseNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1.0)
        }
    }

    private func modeSegmentButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: active ? .semibold : .medium, design: .rounded))
                .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Capsule().fill(active ? AiRedesignPalette.card : Color.clear))
                .overlay(Capsule().strokeBorder(active ? AiRedesignPalette.cardBorder : Color.clear, lineWidth: 0.7))
        }
        .buttonStyle(.plain)
    }

    private func switchTrackingMode(to newMode: ExerciseTrackingMode) {
        trackingMode = newMode
        setsDraft = setsDraft.map { s in
            var copy = s
            if newMode == .reps {
                copy.reps = copy.reps ?? 10
                copy.durationSeconds = nil
            } else {
                copy.durationSeconds = copy.durationSeconds ?? 45
                copy.reps = nil
            }
            return copy
        }
    }

    private func setEditorRow(index: Int) -> some View {
        let weightBinding = Binding<String>(
            get: {
                guard setsDraft.indices.contains(index) else { return "" }
                let w = setsDraft[index].weightKg
                if w == 0 { return "0" }
                return w.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(w))" : String(format: "%.1f", w)
            },
            set: { txt in
                guard setsDraft.indices.contains(index) else { return }
                let clean = txt.replacingOccurrences(of: ",", with: ".")
                setsDraft[index].weightKg = max(0, Double(clean) ?? 0)
            }
        )
        let amountBinding = Binding<String>(
            get: {
                guard setsDraft.indices.contains(index) else { return "" }
                if trackingMode == .reps {
                    return "\(setsDraft[index].reps ?? 0)"
                } else {
                    return "\(setsDraft[index].durationSeconds ?? 0)"
                }
            },
            set: { txt in
                guard setsDraft.indices.contains(index) else { return }
                let val = max(0, Int(txt.filter(\.isNumber)) ?? 0)
                if trackingMode == .reps {
                    setsDraft[index].reps = val
                } else {
                    setsDraft[index].durationSeconds = val
                }
            }
        )

        return HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textSecondary)
                .frame(width: 38, height: 50)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

            VStack(alignment: .leading, spacing: 2) {
                Text("Peso (kg)")
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                TextField("0", text: weightBinding)
                    .keyboardType(.decimalPad)
                    .keyboardDoneToolbar()
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

            VStack(alignment: .leading, spacing: 2) {
                Text(trackingMode == .reps ? "Repeticiones" : "Tiempo (seg)")
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                TextField(trackingMode == .reps ? "10" : "45", text: amountBinding)
                    .keyboardType(.numberPad)
                    .keyboardDoneToolbar()
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

            if setsDraft.count > 1 {
                Button {
                    AppHaptics.selection()
                    setsDraft.remove(at: index)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(DetailSemanticColors.hrCoral.opacity(0.85))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Mode 2: Free-Text Multi-Exercise AI Interpreter

    private var freeTextAIForm: some View {
        let dark = (colorScheme == .dark)
        return VStack(alignment: .leading, spacing: 14) {
            AiSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 7) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                        Text("DESCRIPCIÓN LIBRE CON IA (REPS O TIEMPO)")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }

                    Text("Escribe uno o varios ejercicios tal como entrenaste (con peso y repeticiones o tiempo) y la IA detectará los músculos y estructurará cada serie.")
                        .font(ImprovingFont.caption(12.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)

                    TextEditor(text: $freeTextDraft)
                        .font(ImprovingFont.body(14.5))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 112)
                        .padding(11)
                        .background(RoundedRectangle(cornerRadius: 14).fill(AiRedesignPalette.nestedTile))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                    Text("Ejemplo: «Press banca 4x8 75kg, dominadas 4x10 peso corporal, plancha abdominal 3x60s con 10kg»")
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(AiRedesignPalette.textMuted)

                    Button {
                        Task { await runFreeTextAIAnalysis() }
                    } label: {
                        HStack(spacing: 8) {
                            if isAnalyzingFreeText {
                                ProgressView().scaleEffect(0.8).tint(AiRedesignPalette.primaryAccent)
                            } else {
                                Image(systemName: "wand.and.stars")
                            }
                            Text(isAnalyzingFreeText ? "Interpretando entrenamiento…" : "Interpretar ejercicios con IA")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                    }
                    .buttonStyle(.plain)
                    .disabled(freeTextDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAnalyzingFreeText)
                    .opacity(freeTextDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1.0)

                    if let status = freeTextStatus {
                        Text(status)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                    }
                }
                .padding(16)
            }

            if !freeTextParsed.isEmpty {
                Text("Vista previa detectada (\(freeTextParsed.count))")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)

                ForEach(freeTextParsed) { ex in
                    AiSurfaceCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(ex.name)
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                Text(ex.trackingMode == .time ? "Tiempo" : "Reps")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(ex.muscleBreakdown) { m in
                                        Text("\(m.muscle.rawValue) \(m.sharePct)%")
                                            .font(ImprovingFont.caption(11))
                                            .fontWeight(.semibold)
                                            .foregroundColor(m.isPrimary ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.textSecondary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Capsule().fill(m.isPrimary ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.nestedTile))
                                    }
                                }
                            }

                            if ex.sets.isEmpty {
                                Text("Sin series especificadas (cero datos inventados) — toca el ejercicio para añadir tus series reales.")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(DetailSemanticColors.strainWarm)
                            } else {
                                Text(formatSetsSummary(ex))
                                    .font(ImprovingFont.caption(12.5))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                        }
                        .padding(14)
                    }
                }

                Button {
                    var current = workout.loggedExercises ?? []
                    current.append(contentsOf: freeTextParsed)
                    store.saveWorkoutExercises(workoutId: workout.id, dateIso: workout.dateIso, exercises: current)
                    AppHaptics.success()
                    onClose()
                } label: {
                    Text("Añadir \(freeTextParsed.count) ejercicio\(freeTextParsed.count == 1 ? "" : "s") al entrenamiento")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(dark ? Color(hex: 0x06150C) : .white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Actions

    @MainActor
    private func runGuidedAIAnalysis() async {
        let name = exerciseNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if !store.isAIEnabled {
            detectedMuscles = GeminiCoachService.normalizeMuscleShares(
                GeminiCoachService.inferBiomechanicalMuscles(for: name)
            )
            detectedByLiveAI = false
            aiNote = nil
            analysisBanner = "Músculos asignados con tabla biomecánica local."
            return
        }
        isAnalyzingExercise = true
        analysisBanner = nil

        let res: AIAnalyzedExercisesResponse
        if !store.effectiveCloudAIAllowed || store.coachAIEngine == .appleIntelligence {
            res = await AppleIntelligenceCoachService.shared.analyzeStrengthExercisesOnDevice(
                inputText: name,
                explicitTrackingMode: nil,
                explicitSets: nil
            )
        } else {
            res = await GeminiCoachService.shared.analyzeStrengthExercisesWithAI(
                inputText: name,
                explicitTrackingMode: nil,
                explicitSets: nil,
                apiKey: store.effectiveCloudAIAllowed ? store.geminiApiKey : "",
                selectedModel: store.selectedGeminiModel,
                allowCloudAI: store.effectiveCloudAIAllowed,
                allowKeylessFallback: store.coachAIEngine.allowsCloudGemini && store.allowKeylessAIFallback
            )
        }

        isAnalyzingExercise = false
        if let first = res.exercises.first {
            exerciseNameDraft = first.name
            detectedMuscles = first.muscleBreakdown
            aiNote = first.aiExplanation
            detectedByLiveAI = res.usedLiveAI
            if !first.sets.isEmpty {
                trackingMode = first.trackingMode
                setsDraft = first.sets
            } else {
                trackingMode = first.trackingMode
                if trackingMode == .time {
                    setsDraft = setsDraft.map { s in
                        WorkoutExerciseSetEntry(id: s.id, weightKg: s.weightKg, reps: nil, durationSeconds: s.durationSeconds ?? 45)
                    }
                }
            }
            analysisBanner = res.usedLiveAI
                ? "Músculos detectados con \(res.modelUsed)."
                : "Músculos detectados con motor biomecánico local."
        }
    }

    @MainActor
    private func runFreeTextAIAnalysis() async {
        guard store.isAIEnabled else { return }
        let raw = freeTextDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        isAnalyzingFreeText = true
        freeTextStatus = nil

        let res: AIAnalyzedExercisesResponse
        if !store.effectiveCloudAIAllowed || store.coachAIEngine == .appleIntelligence {
            res = await AppleIntelligenceCoachService.shared.analyzeStrengthExercisesOnDevice(
                inputText: raw
            )
        } else {
            res = await GeminiCoachService.shared.analyzeStrengthExercisesWithAI(
                inputText: raw,
                apiKey: store.effectiveCloudAIAllowed ? store.geminiApiKey : "",
                selectedModel: store.selectedGeminiModel,
                allowCloudAI: store.effectiveCloudAIAllowed,
                allowKeylessFallback: store.coachAIEngine.allowsCloudGemini && store.allowKeylessAIFallback
            )
        }

        isAnalyzingFreeText = false
        freeTextParsed = res.exercises
        freeTextStatus = res.usedLiveAI
            ? "✓ \(res.exercises.count) ejercicio(s) interpretados con \(res.modelUsed)."
            : "✓ \(res.exercises.count) ejercicio(s) interpretados en local."
    }

    private func toggleManualMuscle(_ muscle: MuscleGroupKind) {
        if let idx = detectedMuscles.firstIndex(where: { $0.muscle == muscle }) {
            if detectedMuscles.count > 1 {
                detectedMuscles.remove(at: idx)
                detectedMuscles = GeminiCoachService.normalizeMuscleShares(detectedMuscles)
            }
        } else {
            let isFirst = detectedMuscles.isEmpty
            detectedMuscles.append(MuscleShareEntry(muscle: muscle, sharePct: isFirst ? 60 : 20, isPrimary: isFirst))
            detectedMuscles = GeminiCoachService.normalizeMuscleShares(detectedMuscles)
        }
    }

    @MainActor
    private func saveGuidedExercise() async {
        let cleanName = exerciseNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }

        var muscles = detectedMuscles
        var usedAI = detectedByLiveAI
        var note = aiNote
        if muscles.isEmpty {
            if !store.isAIEnabled {
                muscles = GeminiCoachService.inferBiomechanicalMuscles(for: cleanName)
                usedAI = false
            } else {
                isAnalyzingExercise = true
                let res: AIAnalyzedExercisesResponse
                if !store.effectiveCloudAIAllowed || store.coachAIEngine == .appleIntelligence {
                    res = await AppleIntelligenceCoachService.shared.analyzeStrengthExercisesOnDevice(
                        inputText: cleanName,
                        explicitTrackingMode: trackingMode,
                        explicitSets: setsDraft
                    )
                } else {
                    res = await GeminiCoachService.shared.analyzeStrengthExercisesWithAI(
                        inputText: cleanName,
                        explicitTrackingMode: trackingMode,
                        explicitSets: setsDraft,
                        apiKey: store.effectiveCloudAIAllowed ? store.geminiApiKey : "",
                        selectedModel: store.selectedGeminiModel,
                        allowCloudAI: store.effectiveCloudAIAllowed,
                        allowKeylessFallback: store.coachAIEngine.allowsCloudGemini && store.allowKeylessAIFallback
                    )
                }
                isAnalyzingExercise = false
                if let first = res.exercises.first {
                    muscles = first.muscleBreakdown
                    usedAI = res.usedLiveAI
                    note = first.aiExplanation
                } else {
                    muscles = GeminiCoachService.inferBiomechanicalMuscles(for: cleanName)
                }
            }
        }

        let validSets = setsDraft.filter { s in
            if trackingMode == .reps { return (s.reps ?? 0) > 0 }
            return (s.durationSeconds ?? 0) > 0
        }
        guard !validSets.isEmpty else { return }

        let entry = WorkoutExerciseEntry(
            id: initialExerciseToEdit?.id ?? UUID().uuidString,
            name: cleanName,
            trackingMode: trackingMode,
            sets: validSets,
            muscleBreakdown: GeminiCoachService.normalizeMuscleShares(muscles),
            aiExplanation: note,
            detectedByAI: usedAI
        )

        var list = workout.loggedExercises ?? []
        if let idx = list.firstIndex(where: { $0.id == entry.id }) {
            list[idx] = entry
        } else {
            list.append(entry)
        }
        store.saveWorkoutExercises(workoutId: workout.id, dateIso: workout.dateIso, exercises: list)
        AppHaptics.success()
        onClose()
    }

    private func formatSetsSummary(_ ex: WorkoutExerciseEntry) -> String {
        ex.sets.enumerated().map { idx, s in
            let wStr: String = {
                guard s.weightKg > 0 else { return "Corporal" }
                if s.weightKg.truncatingRemainder(dividingBy: 1) == 0 {
                    return "\(Int(s.weightKg)) kg"
                }
                return String(format: "%.1f kg", s.weightKg)
            }()
            if ex.trackingMode == .time {
                let sec = s.durationSeconds ?? 0
                let tStr = sec >= 60 ? "\(sec / 60):\(String(format: "%02d", sec % 60))" : "\(sec) s"
                return "S\(idx + 1): \(wStr) · \(tStr)"
            } else {
                return "S\(idx + 1): \(wStr) × \(s.reps ?? 0)"
            }
        }.joined(separator: "  |  ")
    }
}

// MARK: - Reflection Editor Sheet

struct WorkoutReflectionEditorSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let workout: EffortEventItem
    let onClose: () -> Void

    @State private var noteDraft: String = ""

    var body: some View {
        let _ = colorScheme
        let dark = (colorScheme == .dark)
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("¿Cómo te has sentido en «\(workout.title)»?")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)

                TextEditor(text: $noteDraft)
                    .font(ImprovingFont.body(15))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .frame(minHeight: 140)
                    .background(RoundedRectangle(cornerRadius: 16).fill(AiRedesignPalette.card))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.7))

                Button {
                    store.updateWorkoutReflection(workoutId: workout.id, dateIso: workout.dateIso, note: noteDraft)
                    AppHaptics.success()
                    onClose()
                } label: {
                    Text("Guardar reflexión")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(dark ? Color(hex: 0x06150C) : .white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249)))
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(16)
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Reflexión")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
            .onAppear {
                noteDraft = workout.reflectionNote ?? ""
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - RPE (Esfuerzo percibido) 1–10 Selector Sheet

struct WorkoutRPEPickerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let workout: EffortEventItem
    let onClose: () -> Void

    @State private var selectedRPE: Int = 7

    var body: some View {
        let _ = colorScheme
        let desc = WorkoutRPEDescriptor.info(for: selectedRPE)
        NavigationStack {
            VStack(spacing: 18) {
                VStack(spacing: 6) {
                    Text("\(selectedRPE)")
                        .font(.system(size: 46, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(desc.color)
                    Text(desc.title)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text(desc.subtitle)
                        .font(ImprovingFont.body(13.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                .padding(.top, 8)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                    ForEach(1...10, id: \.self) { val in
                        let info = WorkoutRPEDescriptor.info(for: val)
                        let active = selectedRPE == val
                        Button {
                            AppHaptics.selection()
                            selectedRPE = val
                        } label: {
                            Text("\(val)")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(active ? .white : AiRedesignPalette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(RoundedRectangle(cornerRadius: 13).fill(active ? info.color : AiRedesignPalette.card))
                                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(active ? info.color : AiRedesignPalette.cardBorder, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)

                HStack(spacing: 10) {
                    if workout.rpe != nil {
                        Button {
                            store.updateWorkoutRPE(workoutId: workout.id, dateIso: workout.dateIso, rpe: nil)
                            onClose()
                        } label: {
                            Text("Borrar")
                                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.hrCoral)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Capsule().fill(DetailSemanticColors.hrCoral.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        store.updateWorkoutRPE(workoutId: workout.id, dateIso: workout.dateIso, rpe: selectedRPE)
                        AppHaptics.success()
                        onClose()
                    } label: {
                        Text("Guardar RPE \(selectedRPE)/10")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Capsule().fill(desc.color))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                Spacer()
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Esfuerzo percibido")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
            .onAppear {
                selectedRPE = workout.rpe ?? 6
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Interactive Charts Sheet ("Gráficas")

struct WorkoutChartsModalSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    let workout: EffortEventItem
    let zoneBounds: (rhr: Int, maxHr: Int, z1Low: Int, z2Low: Int, z3Low: Int, z4Low: Int, z5Low: Int)
    let onClose: () -> Void

    var body: some View {
        let _ = colorScheme
        let hrPoints = workout.hrSamples ?? []
        let routePoints = workout.routePoints ?? []
        let speedPoints: [Double] = routePoints.compactMap { pt in
            guard let spd = pt.speedMps, spd >= 0 else { return nil }
            return spd * 3.6
        }
        let altPoints: [Double] = routePoints.compactMap(\.altitudeM)

        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Frecuencia cardíaca", systemImage: "heart.fill")
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                if workout.avgHrBpm > 0 {
                                    Text("Prom. \(workout.avgHrBpm) ppm")
                                        .font(ImprovingFont.caption(12))
                                        .monospacedDigit()
                                        .foregroundColor(DetailSemanticColors.hrCoral)
                                }
                            }
                            if hrPoints.count >= 2 {
                                WorkoutZoneColoredHRChart(
                                    samples: hrPoints,
                                    zoneBounds: zoneBounds,
                                    timeRange: workout.timeRange,
                                    hrrPeakEpochSec: workout.hrRecoveryPeakEpochSec,
                                    hrr1MinBpm: workout.hrRecovery1MinBpm
                                )
                                .frame(height: 210)
                            } else {
                                Text("No hay serie de muestras de frecuencia cardíaca registrada para este entrenamiento.")
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                        }
                        .padding(16)
                    }

                    if speedPoints.count >= 2 {
                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Label("Velocidad (GPS)", systemImage: "speedometer")
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Spacer()
                                    if let mx = speedPoints.max() {
                                        Text(String(format: "Máx. %.1f km/h", locale: Locale(identifier: "es_ES"), mx))
                                            .font(ImprovingFont.caption(12))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.primaryAccent)
                                    }
                                }
                                SimpleRealMetricAreaChart(values: speedPoints, color: DetailSemanticColors.sleepBlue, unit: "km/h")
                                    .frame(height: 150)
                            }
                            .padding(16)
                        }
                    }

                    if altPoints.count >= 2 {
                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Label("Perfil de altitud", systemImage: "mountain.2.fill")
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Spacer()
                                    if let elev = workout.elevationM, elev > 0 {
                                        Text("+\(Int(elev.rounded())) m")
                                            .font(ImprovingFont.caption(12))
                                            .monospacedDigit()
                                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                                    }
                                }
                                SimpleRealMetricAreaChart(values: altPoints, color: DetailSemanticColors.recoveryGreen, unit: "m")
                                    .frame(height: 150)
                            }
                            .padding(16)
                        }
                    }
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Gráficas · \(workout.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Listo", action: onClose).fontWeight(.bold)
                }
            }
        }
    }
}

private struct SimpleRealMetricAreaChart: View {
    let values: [Double]
    let color: Color
    let unit: String

    var body: some View {
        let minV = values.min() ?? 0
        let maxV = max(values.max() ?? 1, minV + 1)
        HStack(spacing: 8) {
            Canvas { ctx, sz in
                let stepX = sz.width / CGFloat(max(values.count - 1, 1))
                var line = Path()
                var area = Path()
                for (i, v) in values.enumerated() {
                    let x = CGFloat(i) * stepX
                    let norm = (v - minV) / max(maxV - minV, 0.01)
                    let y = sz.height - 8 - CGFloat(norm) * (sz.height - 16)
                    if i == 0 {
                        line.move(to: CGPoint(x: x, y: y))
                        area.move(to: CGPoint(x: x, y: sz.height))
                        area.addLine(to: CGPoint(x: x, y: y))
                    } else {
                        line.addLine(to: CGPoint(x: x, y: y))
                        area.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                area.addLine(to: CGPoint(x: sz.width, y: sz.height))
                area.closeSubpath()
                ctx.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.24), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: sz.height)))
                ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }

            VStack(alignment: .trailing) {
                Text(String(format: "%.0f %@", maxV, unit))
                Spacer()
                Text(String(format: "%.0f %@", (minV + maxV) / 2, unit))
                Spacer()
                Text(String(format: "%.0f %@", minV, unit))
            }
            .font(ImprovingFont.caption(10))
            .monospacedDigit()
            .foregroundColor(AiRedesignPalette.textMuted)
        }
    }
}

// MARK: - Full Interactive Route Map Sheet ("Ver")

struct WorkoutRouteMapModalSheet: View {
    let workout: EffortEventItem
    let onClose: () -> Void

    var body: some View {
        let coords = (workout.routePoints ?? []).map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }
        NavigationStack {
            ZStack(alignment: .bottom) {
                WorkoutRouteMapCanvas(coordinates: coords, interactive: true)
                    .ignoresSafeArea(edges: .bottom)

                if let loc = workout.locationName {
                    HStack(spacing: 8) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 12))
                            .foregroundColor(DetailSemanticColors.sleepBlue)
                        Text(loc)
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                        if let dist = workout.distanceKm {
                            Text("· \(String(format: "%.2f km", locale: Locale(identifier: "es_ES"), dist))")
                                .font(ImprovingFont.caption(13))
                                .monospacedDigit()
                                .foregroundColor(.white.opacity(0.8))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Color.black.opacity(0.76)))
                    .padding(.bottom, 22)
                }
            }
            .navigationTitle(workout.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose).fontWeight(.bold)
                }
            }
        }
    }
}

// MARK: - Shared MapKit Route View & Zone-Colored HR Chart

struct WorkoutRouteMapCanvas: View {
    let coordinates: [CLLocationCoordinate2D]
    let interactive: Bool

    private var initialCamera: MapCameraPosition {
        guard !coordinates.isEmpty else { return .automatic }
        let lats = coordinates.map(\.latitude)
        let lons = coordinates.map(\.longitude)
        let minLat = lats.min() ?? 0
        let maxLat = lats.max() ?? 0
        let minLon = lons.min() ?? 0
        let maxLon = lons.max() ?? 0
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2.0, longitude: (minLon + maxLon) / 2.0)
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.45, 0.004),
            longitudeDelta: max((maxLon - minLon) * 1.45, 0.004)
        )
        return .region(MKCoordinateRegion(center: center, span: span))
    }

    var body: some View {
        let modes: MapInteractionModes = interactive ? .all : []
        Map(initialPosition: initialCamera, interactionModes: modes) {
            if coordinates.count >= 2 {
                MapPolyline(coordinates: coordinates)
                    .stroke(
                        Gradient(colors: [Color(hex: 0x38BDF8), Color(hex: 0x22C55E), Color(hex: 0x818CF8)]),
                        style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
                    )
            }
            if let start = coordinates.first {
                Annotation("", coordinate: start) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().strokeBorder(Color.black, lineWidth: 2.5))
                }
            }
            if let end = coordinates.last, coordinates.count >= 2 {
                Annotation("", coordinate: end) {
                    ZStack {
                        Circle().fill(Color.white).frame(width: 18, height: 18)
                        Image(systemName: "flag.checkered")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.black)
                    }
                    .shadow(color: .black.opacity(0.45), radius: 3)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
        .environment(\.colorScheme, .dark)
    }
}

struct WorkoutZoneColoredHRChart: View {
    @Environment(\.colorScheme) private var colorScheme
    let samples: [TimedBiometricPoint]
    let zoneBounds: (rhr: Int, maxHr: Int, z1Low: Int, z2Low: Int, z3Low: Int, z4Low: Int, z5Low: Int)
    let timeRange: String
    var hrrPeakEpochSec: Int64? = nil
    var hrr1MinBpm: Double? = nil

    @State private var selectedIdx: Int? = nil

    private func colorForBpm(_ bpm: Double) -> Color {
        if bpm >= Double(zoneBounds.z5Low) { return DetailSemanticColors.hrCoral }
        if bpm >= Double(zoneBounds.z4Low) { return DetailSemanticColors.hrCoral.opacity(0.85) }
        if bpm >= Double(zoneBounds.z3Low) { return DetailSemanticColors.strainWarm }
        if bpm >= Double(zoneBounds.z2Low) { return DetailSemanticColors.recoveryGreen }
        if bpm >= Double(zoneBounds.z1Low) { return DetailSemanticColors.sleepBlue }
        return DetailSemanticColors.sleepBlue.opacity(0.85)
    }

    private func zoneIndexForBpm(_ bpm: Double) -> Int {
        if bpm >= Double(zoneBounds.z5Low) { return 5 }
        if bpm >= Double(zoneBounds.z4Low) { return 4 }
        if bpm >= Double(zoneBounds.z3Low) { return 3 }
        if bpm >= Double(zoneBounds.z2Low) { return 2 }
        if bpm >= Double(zoneBounds.z1Low) { return 1 }
        return 0
    }

    private func formatSampleClock(_ pt: TimedBiometricPoint, includeSeconds: Bool = false) -> String {
        if let ep = pt.epochSec, ep > 0 {
            let dt = Date(timeIntervalSince1970: TimeInterval(ep))
            let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: dt)
            let h = comps.hour ?? 0
            let m = comps.minute ?? 0
            let s = comps.second ?? 0
            return includeSeconds ? String(format: "%02d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", h, m)
        }
        let mod = ((pt.minuteOfDay % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", mod / 60, mod % 60)
    }

    var body: some View {
        let _ = colorScheme
        let ordered: [TimedBiometricPoint] = samples.sorted {
            ($0.epochSec ?? Int64($0.minuteOfDay * 60)) < ($1.epochSec ?? Int64($1.minuteOfDay * 60))
        }
        let vals = ordered.map(\.value)
        let dataMin = vals.min() ?? Double(zoneBounds.z1Low)
        let dataMax = vals.max() ?? Double(zoneBounds.z5Low)
        let yMin = min(dataMin - 10.0, Double(zoneBounds.z1Low) - 18.0)
        let yMax = max(dataMax + 10.0, Double(zoneBounds.z5Low) + 8.0)

        let epochs = ordered.compactMap(\.epochSec)
        let minEpoch = epochs.min()
        let maxEpoch = epochs.max()
        let useEpochAxis: Bool = {
            guard epochs.count == ordered.count, let lo = minEpoch, let hi = maxEpoch else { return false }
            return (hi - lo) >= 10
        }()
        let epochSpan = max(Double((maxEpoch ?? 1) - (minEpoch ?? 0)), 1.0)

        let xFracForIndex: (Int) -> CGFloat = { idx in
            guard ordered.count >= 2 else { return 0.5 }
            if useEpochAxis, let ep = ordered[idx].epochSec, let lo = minEpoch {
                return CGFloat(min(max(Double(ep - lo) / epochSpan, 0.0), 1.0))
            }
            return CGFloat(idx) / CGFloat(ordered.count - 1)
        }

        let peakIdx: Int? = ordered.indices.max(by: { ordered[$0].value < ordered[$1].value })
        let activeIdx: Int? = selectedIdx.flatMap { ordered.indices.contains($0) ? $0 : nil }

        let thresholds: [(bpm: Int, color: Color)] = [
            (zoneBounds.z5Low, DetailSemanticColors.hrCoral),
            (zoneBounds.z4Low, DetailSemanticColors.hrCoral.opacity(0.8)),
            (zoneBounds.z3Low, DetailSemanticColors.strainWarm),
            (zoneBounds.z2Low, DetailSemanticColors.recoveryGreen),
            (zoneBounds.z1Low, DetailSemanticColors.sleepBlue.opacity(0.75))
        ]

        let timeLabels: (String, String, String) = {
            if let f = ordered.first, let l = ordered.last {
                if useEpochAxis, let lo = minEpoch, let hi = maxEpoch {
                    let midPt = TimedBiometricPoint(minuteOfDay: 0, value: 0, epochSec: (lo + hi) / 2)
                    return (formatSampleClock(f), formatSampleClock(midPt), formatSampleClock(l))
                }
                let endAdj = l.minuteOfDay < f.minuteOfDay ? (l.minuteOfDay + 1440) : l.minuteOfDay
                let midMod = ((f.minuteOfDay + endAdj) / 2) % 1440
                let fmt: (Int) -> String = { String(format: "%02d:%02d", ($0 / 60) % 24, $0 % 60) }
                return (fmt(f.minuteOfDay), fmt(midMod), fmt(l.minuteOfDay))
            }
            let parts = timeRange.components(separatedBy: "-").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 { return (parts[0], "", parts[1]) }
            return ("", "", "")
        }()

        VStack(spacing: 6) {
            HStack(spacing: 8) {
                if let idx = activeIdx {
                    let pt = ordered[idx]
                    let bpmInt = Int(pt.value.rounded())
                    let zNum = zoneIndexForBpm(pt.value)
                    let zColor = colorForBpm(pt.value)
                    HStack(spacing: 6) {
                        Circle().fill(zColor).frame(width: 7, height: 7)
                        Text("\(bpmInt) ppm")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(zColor)
                        Text("Z\(zNum)")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(zColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(zColor.opacity(0.16), in: Capsule())
                        Text("· \(formatSampleClock(pt, includeSeconds: useEpochAxis))")
                            .font(ImprovingFont.caption(12))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer()
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "hand.draw")
                            .font(.system(size: 10.5))
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text("Desliza para inspeccionar")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textMuted)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            }
            .frame(height: 20)

            HStack(spacing: 6) {
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let yFor: (Double) -> CGFloat = { v in
                        let norm = (v - yMin) / max(yMax - yMin, 1.0)
                        return h - 6 - CGFloat(min(max(norm, 0), 1)) * (h - 12)
                    }

                    ZStack {
                        Canvas { ctx, sz in
                            let cw = sz.width
                            let ch = sz.height
                            let yAt: (Double) -> CGFloat = { v in
                                let norm = (v - yMin) / max(yMax - yMin, 1.0)
                                return ch - 6 - CGFloat(min(max(norm, 0), 1)) * (ch - 12)
                            }

                            if useEpochAxis, let pkEp = hrrPeakEpochSec, let lo = minEpoch, let hi = maxEpoch,
                               pkEp >= lo && pkEp <= hi {
                                let xStart = CGFloat(min(max(Double(pkEp - lo) / epochSpan, 0.0), 1.0)) * cw
                                let xEnd = CGFloat(min(max(Double(min(pkEp + 60, hi) - lo) / epochSpan, 0.0), 1.0)) * cw
                                if xEnd > xStart + 2 {
                                    let bandRect = CGRect(x: xStart, y: 2, width: xEnd - xStart, height: ch - 4)
                                    ctx.fill(Path(roundedRect: bandRect, cornerRadius: 4), with: .color(DetailSemanticColors.recoveryGreen.opacity(0.11)))
                                }
                            }

                            for th in thresholds {
                                let y = yAt(Double(th.bpm))
                                var g = Path()
                                g.move(to: CGPoint(x: 0, y: y))
                                g.addLine(to: CGPoint(x: cw, y: y))
                                ctx.stroke(g, with: .color(AiRedesignPalette.divider.opacity(0.7)), style: StrokeStyle(lineWidth: 0.8, dash: [2.5, 3.5]))
                            }

                            if ordered.count >= 2 {
                                var fillPath = Path()
                                let firstX = xFracForIndex(0) * cw
                                fillPath.move(to: CGPoint(x: firstX, y: ch - 4))
                                for i in 0..<ordered.count {
                                    let px = xFracForIndex(i) * cw
                                    let py = yAt(ordered[i].value)
                                    fillPath.addLine(to: CGPoint(x: px, y: py))
                                }
                                let lastX = xFracForIndex(ordered.count - 1) * cw
                                fillPath.addLine(to: CGPoint(x: lastX, y: ch - 4))
                                fillPath.closeSubpath()
                                ctx.fill(
                                    fillPath,
                                    with: .linearGradient(
                                        Gradient(colors: [DetailSemanticColors.sleepBlue.opacity(0.22), DetailSemanticColors.sleepBlue.opacity(0.01)]),
                                        startPoint: CGPoint(x: cw * 0.5, y: 0),
                                        endPoint: CGPoint(x: cw * 0.5, y: ch)
                                    )
                                )

                                var zonePaths = Array(repeating: Path(), count: 6)
                                let zoneColors: [Color] = [
                                    DetailSemanticColors.sleepBlue.opacity(0.85),
                                    DetailSemanticColors.sleepBlue,
                                    DetailSemanticColors.recoveryGreen,
                                    DetailSemanticColors.strainWarm,
                                    DetailSemanticColors.hrCoral.opacity(0.88),
                                    DetailSemanticColors.hrCoral
                                ]
                                var prevPt = CGPoint(x: xFracForIndex(0) * cw, y: yAt(ordered[0].value))
                                for i in 1..<ordered.count {
                                    let curPt = CGPoint(x: xFracForIndex(i) * cw, y: yAt(ordered[i].value))
                                    let zIdx = zoneIndexForBpm((ordered[i - 1].value + ordered[i].value) * 0.5)
                                    zonePaths[zIdx].move(to: prevPt)
                                    zonePaths[zIdx].addLine(to: curPt)
                                    prevPt = curPt
                                }
                                let hrStrokeStyle = StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                                for zIdx in 0..<6 where !zonePaths[zIdx].isEmpty {
                                    ctx.stroke(zonePaths[zIdx], with: .color(zoneColors[zIdx]), style: hrStrokeStyle)
                                }
                            }

                            if activeIdx == nil, let pIdx = peakIdx {
                                let px = xFracForIndex(pIdx) * cw
                                let py = yAt(ordered[pIdx].value)
                                ctx.fill(Path(ellipseIn: CGRect(x: px - 5.5, y: py - 5.5, width: 11, height: 11)), with: .color(DetailSemanticColors.hrCoral.opacity(0.24)))
                                ctx.fill(Path(ellipseIn: CGRect(x: px - 3.0, y: py - 3.0, width: 6, height: 6)), with: .color(DetailSemanticColors.hrCoral))
                            }

                            if let idx = activeIdx {
                                let px = xFracForIndex(idx) * cw
                                let py = yAt(ordered[idx].value)
                                let c = colorForBpm(ordered[idx].value)
                                var vLine = Path()
                                vLine.move(to: CGPoint(x: px, y: 2))
                                vLine.addLine(to: CGPoint(x: px, y: ch - 2))
                                ctx.stroke(vLine, with: .color(c.opacity(0.70)), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                                ctx.fill(Path(ellipseIn: CGRect(x: px - 8, y: py - 8, width: 16, height: 16)), with: .color(c.opacity(0.26)))
                                ctx.fill(Path(ellipseIn: CGRect(x: px - 4.5, y: py - 4.5, width: 9, height: 9)), with: .color(c))
                                ctx.stroke(Path(ellipseIn: CGRect(x: px - 4.5, y: py - 4.5, width: 9, height: 9)), with: .color(Color.white.opacity(0.95)), lineWidth: 1.5)
                            }
                        }

                        if let idx = activeIdx {
                            let pt = ordered[idx]
                            let rawX = xFracForIndex(idx) * w
                            let ptY = yFor(pt.value)
                            let clampedX = min(max(rawX, 38), max(w - 38, 38))
                            let pillY = ptY > 32 ? (ptY - 22) : min(ptY + 22, h - 14)
                            let c = colorForBpm(pt.value)
                            Text("\(Int(pt.value.rounded()))")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(c.opacity(0.92), in: Capsule())
                                .position(x: clampedX, y: pillY)
                                .allowsHitTesting(false)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard !ordered.isEmpty, w > 1 else { return }
                                let targetFrac = min(max(value.location.x / w, 0.0), 1.0)
                                var bestIdx = 0
                                var bestDist = CGFloat.greatestFiniteMagnitude
                                for i in 0..<ordered.count {
                                    let d = abs(xFracForIndex(i) - targetFrac)
                                    if d < bestDist {
                                        bestDist = d
                                        bestIdx = i
                                    }
                                }
                                if selectedIdx != bestIdx {
                                    selectedIdx = bestIdx
                                    AppHaptics.selection()
                                }
                            }
                            .onEnded { value in
                                let dragDist = hypot(value.translation.width, value.translation.height)
                                if dragDist >= 8 {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        selectedIdx = nil
                                    }
                                }
                            }
                    )
                }

                GeometryReader { geo in
                    let h = geo.size.height
                    let yFor: (Double) -> CGFloat = { v in
                        let norm = (v - yMin) / max(yMax - yMin, 1.0)
                        return h - 6 - CGFloat(min(max(norm, 0), 1)) * (h - 12)
                    }
                    ZStack(alignment: .trailing) {
                        ForEach(Array(thresholds.enumerated()), id: \.offset) { _, th in
                            Text("\(th.bpm)")
                                .font(ImprovingFont.caption(10.5))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textMuted)
                                .position(x: 15, y: min(max(yFor(Double(th.bpm)), 8), h - 8))
                        }
                    }
                }
                .frame(width: 30)
            }

            HStack {
                Text(timeLabels.0)
                Spacer()
                Text(timeLabels.1)
                Spacer()
                Text(timeLabels.2)
            }
            .font(ImprovingFont.caption(11))
            .monospacedDigit()
            .foregroundColor(AiRedesignPalette.textMuted)
            .padding(.trailing, 34)
        }
    }
}
