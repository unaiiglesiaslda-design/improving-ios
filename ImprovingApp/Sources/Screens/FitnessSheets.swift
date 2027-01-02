import SwiftUI
import UIKit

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
    @State private var newWeightText: String = "60"
    @State private var newRepsText: String = "8"
    @State private var newMuscle: MuscleGroupKind = .pectorales
    @State private var newSecondaryMuscles: [MuscleGroupKind] = [.triceps, .hombros]
    @State private var newMuscleBreakdown: [MuscleShareEntry] = []
    @State private var newAiCue: String? = nil
    @State private var isScanningBuilderExercise: Bool = false
    @State private var builderScanTask: Task<Void, Never>? = nil
    @State private var newSetKind: StrengthSetKind = .effective
    @State private var newSetRir: Int = 2
    @State private var rpeDraft: Int = 7
    @State private var showCatalogPicker: Bool = false

    private enum BuilderFieldFocus: Hashable {
        case weight
        case reps
    }
    @FocusState private var builderFocus: BuilderFieldFocus?

    private var parsedWeightKg: Double {
        let norm = newWeightText
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let v = Double(norm), v >= 0 else { return 0.0 }
        return min((v * 2.0).rounded() / 2.0, 500.0)
    }

    private var parsedRepsCount: Int {
        let digits = newRepsText.filter(\.isNumber)
        return min(max(Int(digits) ?? 0, 1), 200)
    }

    private static func formatWeightText(_ kg: Double) -> String {
        if kg <= 0 { return "0" }
        if kg.truncatingRemainder(dividingBy: 1.0) == 0 {
            return "\(Int(kg))"
        }
        return String(format: "%.1f", locale: AppFormatters.esLocale, kg)
    }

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

                    // 2. Separate Live Workout / Exercise Logger Launcher Card
                    Button {
                        AppHaptics.selection()
                        onClose()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            store.openStandaloneExerciseLogger()
                        }
                    } label: {
                        AiSurfaceCard(cornerRadius: 22) {
                            HStack(spacing: 13) {
                                ZStack {
                                    Circle()
                                        .fill(dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249))
                                        .frame(width: 42, height: 42)
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundColor(dark ? Color(hex: 0x06130A) : .white)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Registrador inteligente (Normal / Pro)")
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("Modo Normal con IA (unilateral/bilateral) o Modo Pro con tracking de movimiento.")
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

                    // 3. Editable Rest timer card
                    RestTimerCardView(
                        timer: store.restTimer,
                        onToggle: { store.toggleRestTimer() },
                        onSetDuration: { store.setRestTimerDuration($0) },
                        onAdjustRemaining: { store.adjustActiveRestTimer(deltaSeconds: $0) },
                        onReset: { store.resetRestTimer() },
                        showAutoStartToggle: true,
                        onToggleAutoStart: { store.setRestTimerAutoStart($0) }
                    )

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

                            HStack(spacing: 8) {
                                TextField("Ejercicio (ej. Press inclinado, Dominadas…)", text: $newExerciseName)
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .submitLabel(.done)
                                    .onSubmit { triggerBuilderExerciseScan() }
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                                Button {
                                    builderFocus = nil
                                    triggerBuilderExerciseScan()
                                } label: {
                                    Group {
                                        if isScanningBuilderExercise {
                                            ProgressView().scaleEffect(0.75).tint(dark ? Color(hex: 0x06101B) : .white)
                                        } else {
                                            Image(systemName: "sparkles")
                                                .font(.system(size: 15, weight: .bold))
                                                .foregroundColor(dark ? Color(hex: 0x06101B) : .white)
                                        }
                                    }
                                    .frame(width: 44, height: 44)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.primaryAccent))
                                }
                                .buttonStyle(.plain)
                                .disabled(newExerciseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isScanningBuilderExercise)
                                .accessibilityLabel("Escanear ejercicio con IA")
                            }

                            if !newMuscleBreakdown.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(newMuscleBreakdown) { m in
                                            Text("\(m.muscle.rawValue) \(m.sharePct)%")
                                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                                .foregroundColor(m.isPrimary ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textSecondary)
                                                .padding(.horizontal, 8.5)
                                                .padding(.vertical, 4)
                                                .background(Capsule().fill(m.isPrimary ? DetailSemanticColors.recoveryGreen.opacity(0.14) : AiRedesignPalette.nestedTile))
                                        }
                                    }
                                }
                            }

                            if let cue = newAiCue, !cue.isEmpty {
                                Text(cue)
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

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

                            // Direct Native Keyboard Inputs for Weight & Reps
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("PESO (KG)")
                                        .font(ImprovingFont.microLabel(10))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                    HStack(spacing: 6) {
                                        TextField("0", text: $newWeightText)
                                            .keyboardType(.decimalPad)
                                            .focused($builderFocus, equals: .weight)
                                            .font(.system(size: 20, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text("kg")
                                            .font(.system(size: 13, weight: .bold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .strokeBorder(builderFocus == .weight ? AiRedesignPalette.primaryAccent : AiRedesignPalette.nestedBorder, lineWidth: builderFocus == .weight ? 1.2 : 0.7)
                                    )
                                }
                                .frame(maxWidth: .infinity)

                                VStack(alignment: .leading, spacing: 5) {
                                    Text("REPETICIONES")
                                        .font(ImprovingFont.microLabel(10))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                    HStack(spacing: 6) {
                                        TextField("8", text: $newRepsText)
                                            .keyboardType(.numberPad)
                                            .focused($builderFocus, equals: .reps)
                                            .font(.system(size: 20, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text("reps")
                                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .strokeBorder(builderFocus == .reps ? AiRedesignPalette.primaryAccent : AiRedesignPalette.nestedBorder, lineWidth: builderFocus == .reps ? 1.2 : 0.7)
                                    )
                                }
                                .frame(maxWidth: .infinity)
                            }

                            HStack(spacing: 8) {
                                let effectiveReps = parsedRepsCount
                                let effectiveWeight = parsedWeightKg
                                let live1RM = effectiveReps <= 1 ? effectiveWeight : effectiveWeight * (1.0 + Double(min(effectiveReps, 20)) / 30.0)
                                Text("1RM est. \(String(format: "%.1f", locale: AppFormatters.esLocale, live1RM)) kg")
                                    .font(ImprovingFont.caption(12))
                                    .monospacedDigit()
                                    .foregroundColor(live1RM > perfSnap.bestOneRepMaxKg && perfSnap.bestOneRepMaxKg > 0 ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textSecondary)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Button {
                                    builderFocus = nil
                                    let trimmed = newExerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
                                    let resolvedName = trimmed.isEmpty ? "Ejercicio de fuerza" : trimmed
                                    let activeShares: [MuscleShareEntry] = {
                                        if !newMuscleBreakdown.isEmpty {
                                            return GeminiCoachService.normalizeMuscleShares(newMuscleBreakdown)
                                        }
                                        return GeminiCoachService.normalizeMuscleShares(
                                            GeminiCoachService.inferBiomechanicalMuscles(for: resolvedName)
                                        )
                                    }()
                                    let prim = activeShares.filter(\.isPrimary).map(\.muscle)
                                    let sec = activeShares.filter { !$0.isPrimary }.map(\.muscle)
                                    setsDraft.append(
                                        StrengthLoggedSet(
                                            id: UUID().uuidString,
                                            dateIso: store.selectedDateIso,
                                            exercise: resolvedName,
                                            reps: parsedRepsCount,
                                            weightKg: parsedWeightKg,
                                            primaryMuscles: prim.isEmpty ? [newMuscle] : prim,
                                            secondaryMuscles: prim.isEmpty ? newSecondaryMuscles : sec,
                                            completed: true,
                                            setKind: newSetKind,
                                            rpe: max(1, 10 - newSetRir),
                                            rir: newSetRir,
                                            muscleShares: activeShares
                                        )
                                    )
                                    if store.restTimer.autoStartAfterSet {
                                        store.startRestTimer()
                                    }
                                    AppHaptics.selection()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "plus")
                                            .font(.system(size: 12, weight: .bold))
                                        Text("Añadir serie")
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    }
                                    .foregroundColor(dark ? Color(hex: 0x06101B) : .white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10.5)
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
            .scrollDismissesKeyboard(.interactively)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if builderFocus == .weight {
                    Button("Ir a reps →") {
                        builderFocus = .reps
                    }
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                } else if builderFocus == .reps {
                    Button("← Peso") {
                        builderFocus = .weight
                    }
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
                Spacer()
                Button("Listo") {
                    builderFocus = nil
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
                .font(.system(size: 14, weight: .bold, design: .rounded))
            }
        }
        .sheet(isPresented: $showCatalogPicker) {
            StrengthCatalogPickerSheet(store: store) { chosen in
                newExerciseName = chosen.name
                if let firstM = chosen.primaryMuscles.first {
                    newMuscle = firstM
                }
                newSecondaryMuscles = chosen.secondaryMuscles
                newMuscleBreakdown = GeminiCoachService.normalizeMuscleShares(
                    GeminiCoachService.inferBiomechanicalMuscles(for: chosen.name)
                )
                newAiCue = nil
                let snap = store.exercisePerformanceSnapshot(for: chosen.name)
                newWeightText = Self.formatWeightText(snap.suggestedWeightKg)
                newRepsText = "\(snap.suggestedReps)"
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
                    let exactShares = ex.effectiveMuscleBreakdown
                    let prim = exactShares.filter(\.isPrimary).map(\.muscle)
                    let sec = exactShares.filter { !$0.isPrimary }.map(\.muscle)
                    let durSec: Int? = (ex.effectiveTrackingMode == .time) ? (ex.targetDurationSeconds ?? ex.targetReps) : nil
                    return (0..<max(ex.targetSets, 1)).map { _ in
                        StrengthLoggedSet(
                            id: UUID().uuidString,
                            dateIso: store.selectedDateIso,
                            exercise: ex.name,
                            reps: rToUse,
                            weightKg: wToUse,
                            primaryMuscles: prim.isEmpty ? ex.primaryMuscles : prim,
                            secondaryMuscles: sec.isEmpty ? ex.secondaryMuscles : sec,
                            completed: true,
                            durationSeconds: durSec,
                            muscleShares: exactShares
                        )
                    }
                }
            } else {
                let initialSnap = store.exercisePerformanceSnapshot(for: newExerciseName)
                if initialSnap.totalHistoricalSets > 0 {
                    newWeightText = Self.formatWeightText(initialSnap.suggestedWeightKg)
                    newRepsText = "\(initialSnap.suggestedReps)"
                }
            }
        }
        .onDisappear {
            builderScanTask?.cancel()
            builderScanTask = nil
        }
    }

    private func triggerBuilderExerciseScan() {
        let raw = newExerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        builderScanTask?.cancel()
        isScanningBuilderExercise = true
        builderScanTask = Task { @MainActor in
            let res = await store.scanRoutineExercisesWithAI(
                inputText: raw,
                fallbackSets: 3,
                fallbackReps: parsedRepsCount,
                fallbackWeightKg: parsedWeightKg,
                preferExplicitFallbackPrescription: true
            )
            guard !Task.isCancelled else { return }
            isScanningBuilderExercise = false
            if let first = res.exercises.first {
                newExerciseName = first.name
                let shares = first.effectiveMuscleBreakdown
                newMuscleBreakdown = shares
                if let top = first.primaryMuscles.first {
                    newMuscle = top
                }
                newSecondaryMuscles = first.secondaryMuscles
                newAiCue = first.aiExplanation
                newWeightText = Self.formatWeightText(first.defaultWeightKg)
                if first.targetReps > 0 && first.targetReps != parsedRepsCount {
                    newRepsText = "\(first.targetReps)"
                }
                AppHaptics.selection()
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
                    Text("PR 1RM: \(String(format: "%.1f", locale: AppFormatters.esLocale, snap.bestOneRepMaxKg)) kg")
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(DetailSemanticColors.strainWarm)
                }
            }

            if let lw = snap.lastWeightKg, let lr = snap.lastReps, let lIso = snap.lastDateIso {
                Text("Última sesión (\(lIso)): \(String(format: "%.1f", locale: AppFormatters.esLocale, lw)) kg × \(lr) reps")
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
                    newWeightText = Self.formatWeightText(snap.suggestedWeightKg)
                    newRepsText = "\(snap.suggestedReps)"
                    AppHaptics.selection()
                } label: {
                    Text("Aplicar \(String(format: "%.1f", locale: AppFormatters.esLocale, snap.suggestedWeightKg)) kg × \(snap.suggestedReps)")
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
                    if let dur = s.durationSeconds, dur > 0 {
                        Text("\(dur) s · \(String(format: "%.1f", locale: AppFormatters.esLocale, s.weightKg)) kg\(s.rir.map { " · RIR \($0)" } ?? "")")
                            .font(ImprovingFont.caption(12))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    } else {
                        Text("\(s.reps) reps · \(String(format: "%.1f", locale: AppFormatters.esLocale, s.weightKg)) kg · 1RM \(String(format: "%.1f", locale: AppFormatters.esLocale, s.estimatedOneRepMaxKg)) kg\(s.rir.map { " · RIR \($0)" } ?? "")")
                            .font(ImprovingFont.caption(12))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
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
                            rir: s.rir,
                            durationSeconds: s.durationSeconds,
                            workoutId: s.workoutId,
                            muscleShares: s.muscleShares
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
            let label = AppDistributionChannel.supportsProprietaryWearableProtocols
                ? (telemetry.liveHrBpm != nil ? "WHOOP" : "Helio")
                : "BLE"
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

struct RestTimerCardView: View {
    var timer: RestTimerState
    let onToggle: () -> Void
    var onSetDuration: ((Int) -> Void)? = nil
    var onAdjustRemaining: ((Int) -> Void)? = nil
    var onReset: (() -> Void)? = nil
    var showAutoStartToggle: Bool = false
    var onToggleAutoStart: ((Bool) -> Void)? = nil

    @State private var isEditingCustom: Bool = false
    @State private var customSecondsText: String = ""
    @FocusState private var isCustomFieldFocused: Bool

    private static let presets: [(label: String, sec: Int)] = [
        ("45 s", 45),
        ("1:00", 60),
        ("1:30", 90),
        ("2:00", 120),
        ("3:00", 180)
    ]

    var body: some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("Descanso entre series")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            if onSetDuration != nil {
                                Button {
                                    AppHaptics.selection()
                                    if !isEditingCustom {
                                        customSecondsText = "\(timer.defaultDurationSeconds)"
                                        isEditingCustom = true
                                        isCustomFieldFocused = true
                                    } else {
                                        isEditingCustom = false
                                        isCustomFieldFocused = false
                                    }
                                } label: {
                                    HStack(spacing: 3) {
                                        Image(systemName: "pencil")
                                            .font(.system(size: 9.5, weight: .bold))
                                        Text(isEditingCustom ? "Cerrar" : "Editar")
                                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    }
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                    .padding(.horizontal, 7.5)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Text(String(format: "%02d:%02d", timer.secondsRemaining / 60, timer.secondsRemaining % 60))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(timer.isRunning ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textPrimary)
                    }
                    Spacer()

                    HStack(spacing: 7) {
                        if !timer.isRunning && timer.secondsRemaining != timer.defaultDurationSeconds, let onReset {
                            Button {
                                AppHaptics.selection()
                                onReset()
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(AiRedesignPalette.nestedTile))
                            }
                            .buttonStyle(.plain)
                        }

                        let isPausedMidCountdown = !timer.isRunning && timer.secondsRemaining > 0 && timer.secondsRemaining != timer.defaultDurationSeconds
                        Button(timer.isRunning ? "Pausar" : (isPausedMidCountdown ? "Reanudar" : "Iniciar \(timer.formattedDefaultLabel)"), action: onToggle)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(timer.isRunning ? DetailSemanticColors.hrCoral : AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(
                                Capsule().fill(timer.isRunning ? DetailSemanticColors.hrCoral.opacity(0.15) : AiRedesignPalette.nestedTile)
                            )
                            .overlay(
                                Capsule().strokeBorder(timer.isRunning ? DetailSemanticColors.hrCoral.opacity(0.4) : AiRedesignPalette.nestedBorder, lineWidth: 0.7)
                            )
                    }
                }

                // Inline custom rest duration editor (direct numeric keyboard in seconds!)
                if isEditingCustom, let onSetDuration {
                    HStack(spacing: 8) {
                        TextField("Segundos (ej. 75, 120)", text: $customSecondsText)
                            .keyboardType(.numberPad)
                            .focused($isCustomFieldFocused)
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8.5)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AiRedesignPalette.nestedTile))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(AiRedesignPalette.primaryAccent.opacity(0.5), lineWidth: 0.9))

                        Text("seg")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textSecondary)

                        Button("Guardar") {
                            let parsed = Int(customSecondsText.filter(\.isNumber)) ?? timer.defaultDurationSeconds
                            onSetDuration(min(max(parsed, 10), 600))
                            AppHaptics.success()
                            isCustomFieldFocused = false
                            isEditingCustom = false
                        }
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8.5)
                        .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                        .buttonStyle(.plain)
                    }
                }

                // Quick presets when idle, OR live -15s/+15s/Reset controls when running
                if timer.isRunning, let onAdjustRemaining {
                    HStack(spacing: 8) {
                        restActionChip("-15 s") { onAdjustRemaining(-15) }
                        restActionChip("+15 s") { onAdjustRemaining(15) }
                        if let onReset {
                            restActionChip("Reiniciar") { onReset() }
                        }
                    }
                } else if let onSetDuration {
                    HStack(spacing: 6) {
                        ForEach(Self.presets, id: \.sec) { preset in
                            let selected = (timer.defaultDurationSeconds == preset.sec)
                            Button(preset.label) {
                                AppHaptics.selection()
                                onSetDuration(preset.sec)
                            }
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(selected ? .white : AiRedesignPalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6.5)
                            .background(
                                Capsule().fill(selected ? AiRedesignPalette.primaryAccent : AiRedesignPalette.nestedTile)
                            )
                            .buttonStyle(.plain)
                        }
                    }
                }

                if showAutoStartToggle, let onToggleAutoStart {
                    HStack {
                        Text("Iniciar descanso automático al añadir serie")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { timer.autoStartAfterSet },
                            set: { onToggleAutoStart($0) }
                        ))
                        .labelsHidden()
                        .tint(DetailSemanticColors.recoveryGreen)
                        .scaleEffect(0.84)
                    }
                }
            }
            .padding(16)
        }
    }

    private func restActionChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(Capsule().fill(AiRedesignPalette.nestedTile))
                .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
        }
        .buttonStyle(.plain)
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
            let hay = "\(ex.name) \(ex.equipment) \(ex.primaryMuscles.map(\.rawValue).joined(separator: " "))".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
            let needle = q.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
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
                                    Text("\(String(format: "%.1f", locale: AppFormatters.esLocale, snap.suggestedWeightKg)) kg × \(snap.suggestedReps)")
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

struct RoutinesLibrarySheet: View {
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

    private enum ScanInputMode: String, CaseIterable {
        case single = "Un ejercicio"
        case fullList = "Escanear lista IA"
    }

    @State private var nameDraft: String = ""
    @State private var categoryDraft: String = "Fuerza"
    @State private var isPinnedDraft: Bool = true
    @State private var exercisesDraft: [WorkoutRoutineExercise] = []

    // Single-exercise AI scanner state
    @State private var scanInputMode: ScanInputMode = .single
    @State private var exName: String = ""
    @State private var exSetsText: String = "3"
    @State private var exRepsText: String = "10"
    @State private var exDurationText: String = "45"
    @State private var exWeightText: String = ""
    @State private var exTrackingMode: ExerciseTrackingMode = .reps
    @State private var exIsUnilateral: Bool = false
    @State private var exBreakdown: [MuscleShareEntry] = []
    @State private var exAiNote: String? = nil
    @State private var exScannedByAI: Bool = false
    @State private var exScannedSourceQuery: String = ""
    @State private var isScanningSingle: Bool = false
    @State private var showManualMuscleAdjust: Bool = false

    // Batch multi-exercise routine AI scanner state
    @State private var batchListText: String = ""
    @State private var batchPreviewExercises: [WorkoutRoutineExercise] = []
    @State private var isScanningBatch: Bool = false
    @State private var batchStatusNote: String? = nil

    // Re-scan existing exercises state
    @State private var isRescanningAll: Bool = false
    @State private var rescanningExerciseId: String? = nil
    @State private var rescanBanner: String? = nil

    @State private var showDeleteRoutineConfirm: Bool = false
    @State private var pendingDeleteExercise: WorkoutRoutineExercise? = nil

    private var parsedExSets: Int {
        min(max(Int(exSetsText.filter(\.isNumber)) ?? 3, 1), 20)
    }

    private var parsedExReps: Int {
        min(max(Int(exRepsText.filter(\.isNumber)) ?? 10, 1), 200)
    }

    private var parsedExDurationSec: Int {
        min(max(Int(exDurationText.filter(\.isNumber)) ?? 45, 5), 600)
    }

    private var parsedExWeight: Double {
        let norm = exWeightText
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let v = Double(norm), v >= 0 else { return 0.0 }
        return min((v * 2.0).rounded() / 2.0, 500.0)
    }

    private static func formatKg(_ kg: Double) -> String {
        if kg <= 0 { return "0" }
        return kg.truncatingRemainder(dividingBy: 1.0) == 0
            ? "\(Int(kg))"
            : String(format: "%.1f", locale: AppFormatters.esLocale, kg)
    }

    private let categories = ["Fuerza", "Cardio", "Movilidad", "HIIT"]

    /// Set-weighted aggregate muscle distribution across the whole routine (sums to 100%).
    private var routineMuscleSummary: [MuscleShareEntry] {
        guard !exercisesDraft.isEmpty else { return [] }
        var totals: [MuscleGroupKind: Double] = [:]
        var primaryFlags: [MuscleGroupKind: Bool] = [:]
        for ex in exercisesDraft {
            let weightSets = Double(max(ex.targetSets, 1))
            for m in ex.effectiveMuscleBreakdown {
                totals[m.muscle, default: 0] += weightSets * Double(max(m.sharePct, 1))
                if m.isPrimary { primaryFlags[m.muscle] = true }
            }
        }
        let grand = max(totals.values.reduce(0, +), 1.0)
        let raw = totals.map { kind, val in
            MuscleShareEntry(
                muscle: kind,
                sharePct: max(1, Int((val / grand * 100.0).rounded())),
                isPrimary: primaryFlags[kind] ?? false
            )
        }
        return GeminiCoachService.normalizeMuscleShares(raw)
    }

    var body: some View {
        let _ = colorScheme
        let dark = (colorScheme == .dark)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    routineMetadataCard

                    aiExerciseInputCard(dark: dark)

                    if !exercisesDraft.isEmpty {
                        routineMuscleDistributionCard
                    }

                    routineExercisesListSection(dark: dark)

                    saveAndDeleteSection(dark: dark)
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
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

    // MARK: - Section 1: Metadata

    private var routineMetadataCard: some View {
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
    }

    // MARK: - Section 2: AI Exercise Scanner (Single + Full Routine List)

    private func aiExerciseInputCard(dark: Bool) -> some View {
        AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                    Text("ESCÁNER BIOMECÁNICO IA DE EJERCICIOS")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                    Spacer()
                }

                // 2-mode pill switcher: Single exercise vs Paste full routine list
                HStack(spacing: 4) {
                    ForEach(ScanInputMode.allCases, id: \.self) { mode in
                        let active = (scanInputMode == mode)
                        Button {
                            AppHaptics.selection()
                            scanInputMode = mode
                        } label: {
                            Text(mode.rawValue)
                                .font(.system(size: 12, weight: active ? .bold : .semibold, design: .rounded))
                                .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7.5)
                                .background(Capsule().fill(active ? AiRedesignPalette.card : Color.clear))
                                .overlay(Capsule().strokeBorder(active ? AiRedesignPalette.cardBorder : Color.clear, lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3.5)
                .background(Capsule().fill(AiRedesignPalette.nestedTile))
                .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                if scanInputMode == .single {
                    singleExerciseScannerBody(dark: dark)
                } else {
                    batchRoutineScannerBody(dark: dark)
                }
            }
            .padding(16)
        }
    }

    private func singleExerciseScannerBody(dark: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Ej: Press inclinado 4x8 60kg, Remo unilateral…", text: $exName)
                    .font(ImprovingFont.body(14))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .submitLabel(.done)
                    .onSubmit {
                        Task { await scanSingleExercise() }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                Button {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    Task { await scanSingleExercise() }
                } label: {
                    Group {
                        if isScanningSingle {
                            ProgressView().scaleEffect(0.75).tint(dark ? Color(hex: 0x06101B) : .white)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(dark ? Color(hex: 0x06101B) : .white)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.primaryAccent))
                }
                .buttonStyle(.plain)
                .disabled(exName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isScanningSingle)
                .accessibilityLabel("Escanear ejercicio con IA")
            }

            // Live scanned biomechanical breakdown preview
            if !exBreakdown.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Label(exScannedByAI ? "Desglose IA" : "Desglose biomecánico", systemImage: exScannedByAI ? "sparkles" : "cpu")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                        if exIsUnilateral {
                            Text("Unilateral")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.strainWarm)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(DetailSemanticColors.strainWarm.opacity(0.14)))
                        }
                        Spacer()
                        Button(showManualMuscleAdjust ? "Listo" : "Ajustar") {
                            AppHaptics.selection()
                            showManualMuscleAdjust.toggle()
                        }
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                        .buttonStyle(.plain)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(exBreakdown) { item in
                                Text("\(item.muscle.rawValue) \(item.sharePct)%")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundColor(item.isPrimary ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.textSecondary)
                                    .padding(.horizontal, 8.5)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(item.isPrimary ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.card))
                            }
                        }
                    }

                    if let note = exAiNote, !note.isEmpty {
                        Text(note)
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if showManualMuscleAdjust {
                        Divider().background(AiRedesignPalette.divider)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 6)], spacing: 6) {
                            ForEach(MuscleGroupKind.allCases) { m in
                                let sel = exBreakdown.contains(where: { $0.muscle == m })
                                Button {
                                    AppHaptics.selection()
                                    toggleSingleManualMuscle(m)
                                } label: {
                                    Text(m.rawValue)
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                        .foregroundColor(sel ? (dark ? Color(hex: 0x06150C) : .white) : AiRedesignPalette.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 5.5)
                                        .background(Capsule().fill(sel ? (dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249)) : AiRedesignPalette.card))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(DetailSemanticColors.recoveryGreen.opacity(0.28), lineWidth: 0.7))
            } else {
                Text("Al pulsar «Escanear» o «Añadir», la IA desglosa automáticamente músculos primarios, secundarios, porcentajes exactos y lateralidad.")
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Tracking mode toggle (Reps vs Tiempo) + Unilateral pill
            HStack(spacing: 8) {
                Button {
                    AppHaptics.selection()
                    exTrackingMode = (exTrackingMode == .reps) ? .time : .reps
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: exTrackingMode == .reps ? "repeat" : "timer")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(exTrackingMode == .reps ? "Por repeticiones" : "Por tiempo (seg)")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundColor(AiRedesignPalette.primaryAccent)
                    .padding(.horizontal, 9.5)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                }
                .buttonStyle(.plain)

                Button {
                    AppHaptics.selection()
                    exIsUnilateral.toggle()
                } label: {
                    Text(exIsUnilateral ? "Unilateral (1 lado)" : "Bilateral")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundColor(exIsUnilateral ? DetailSemanticColors.strainWarm : AiRedesignPalette.textSecondary)
                        .padding(.horizontal, 9.5)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(exIsUnilateral ? DetailSemanticColors.strainWarm.opacity(0.15) : AiRedesignPalette.nestedTile))
                }
                .buttonStyle(.plain)

                Spacer()
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("SERIES")
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    TextField("3", text: $exSetsText)
                        .keyboardType(.numberPad)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8.5)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AiRedesignPalette.nestedTile))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 4) {
                    Text(exTrackingMode == .reps ? "REPS" : "SEG")
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    TextField(exTrackingMode == .reps ? "10" : "45", text: exTrackingMode == .reps ? $exRepsText : $exDurationText)
                        .keyboardType(.numberPad)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8.5)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AiRedesignPalette.nestedTile))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 4) {
                    Text("PESO (KG)")
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    TextField("0", text: $exWeightText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8.5)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AiRedesignPalette.nestedTile))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                }
                .frame(maxWidth: .infinity)
            }

            Button {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                Task { await addSingleExerciseWithAutoScan() }
            } label: {
                HStack(spacing: 6) {
                    if isScanningSingle {
                        ProgressView().scaleEffect(0.75).tint(dark ? Color(hex: 0x06101B) : .white)
                        Text("Escaneando y añadiendo…")
                    } else {
                        Image(systemName: exBreakdown.isEmpty ? "sparkles" : "plus")
                            .font(.system(size: 12.5, weight: .bold))
                        Text(exBreakdown.isEmpty ? "Escanear con IA y añadir" : "Añadir ejercicio desglosado")
                    }
                }
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundColor(dark ? Color(hex: 0x06101B) : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11.5)
                .background(Capsule().fill(AiRedesignPalette.primaryAccent))
            }
            .buttonStyle(.plain)
            .disabled(exName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isScanningSingle)
            .opacity(exName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1.0)
        }
    }

    private func batchRoutineScannerBody(dark: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pega o escribe varios ejercicios (con o sin series, reps y peso) y la IA desglosará cada ejercicio con sus porcentajes musculares exactos.")
                .font(ImprovingFont.caption(12))
                .foregroundColor(AiRedesignPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            TextEditor(text: $batchListText)
                .font(ImprovingFont.body(14))
                .foregroundColor(AiRedesignPalette.textPrimary)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 96)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

            Text("Ej: «Press banca inclinado 4x8 65kg, Remo mancuerna a una mano 3x10 28kg, Elevaciones laterales 4x15 10kg, Plancha 3x60s»")
                .font(ImprovingFont.caption(11))
                .foregroundColor(AiRedesignPalette.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                Task { await scanBatchList() }
            } label: {
                HStack(spacing: 7) {
                    if isScanningBatch {
                        ProgressView().scaleEffect(0.75).tint(dark ? Color(hex: 0x06101B) : .white)
                    } else {
                        Image(systemName: "wand.and.stars")
                    }
                    Text(isScanningBatch ? "Escaneando rutina con IA…" : "Escanear lista con IA")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                }
                .foregroundColor(dark ? Color(hex: 0x06101B) : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11.5)
                .background(Capsule().fill(AiRedesignPalette.primaryAccent))
            }
            .buttonStyle(.plain)
            .disabled(batchListText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isScanningBatch)
            .opacity(batchListText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1.0)

            if let note = batchStatusNote, !note.isEmpty {
                Text(note)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(DetailSemanticColors.recoveryGreen)
            }

            if !batchPreviewExercises.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(batchPreviewExercises) { ex in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(ex.name)
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                if ex.isUnilateral == true {
                                    Text("Unilateral")
                                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                        .foregroundColor(DetailSemanticColors.strainWarm)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(DetailSemanticColors.strainWarm.opacity(0.14)))
                                }
                                Spacer()
                                Button {
                                    AppHaptics.selection()
                                    batchPreviewExercises.removeAll { $0.id == ex.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 15))
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                }
                                .buttonStyle(.plain)
                            }
                            Text(exercisePrescriptionLabel(ex))
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 5) {
                                    ForEach(ex.effectiveMuscleBreakdown) { m in
                                        Text("\(m.muscle.rawValue) \(m.sharePct)%")
                                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                            .foregroundColor(m.isPrimary ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.textSecondary)
                                            .padding(.horizontal, 7.5)
                                            .padding(.vertical, 3)
                                            .background(Capsule().fill(m.isPrimary ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.card))
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    }

                    Button {
                        AppHaptics.success()
                        exercisesDraft.append(contentsOf: batchPreviewExercises)
                        batchPreviewExercises = []
                        batchListText = ""
                        batchStatusNote = nil
                    } label: {
                        Text("Añadir \(batchPreviewExercises.count) ejercicio\(batchPreviewExercises.count == 1 ? "" : "s") a la rutina")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundColor(dark ? Color(hex: 0x06150C) : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11.5)
                            .background(Capsule().fill(dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x3D6249)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Section 3: Aggregate Routine Muscle Balance

    private var routineMuscleDistributionCard: some View {
        let summary = routineMuscleSummary
        return AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("DESGLOSE MUSCULAR DE LA RUTINA")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    Spacer()
                    let totalSets = exercisesDraft.reduce(0) { $0 + max($1.targetSets, 1) }
                    Text("\(totalSets) series totales")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(DetailSemanticColors.recoveryGreen)
                }

                VStack(spacing: 7) {
                    ForEach(summary.prefix(5)) { item in
                        HStack(spacing: 8) {
                            Text(item.muscle.rawValue)
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .frame(width: 118, alignment: .leading)
                                .lineLimit(1)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(AiRedesignPalette.trackFill).frame(height: 6)
                                    Capsule()
                                        .fill(item.isPrimary ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.sleepBlue)
                                        .frame(width: max(8, geo.size.width * CGFloat(item.sharePct) / 100.0), height: 6)
                                }
                            }
                            .frame(height: 6)
                            Text("\(item.sharePct)%")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .frame(width: 34, alignment: .trailing)
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - Section 4: Exercises List with Individual & Batch AI Rescan

    private func routineExercisesListSection(dark: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Ejercicios (\(exercisesDraft.count))")
                    .font(.system(size: 16.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                Spacer()
                if !exercisesDraft.isEmpty {
                    Button {
                        Task { await rescanAllExercises() }
                    } label: {
                        HStack(spacing: 5) {
                            if isRescanningAll {
                                ProgressView().scaleEffect(0.7).tint(AiRedesignPalette.primaryAccent)
                            } else {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            Text(isRescanningAll ? "Escaneando…" : "Escanear todos con IA")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                    }
                    .buttonStyle(.plain)
                    .disabled(isRescanningAll)
                }
            }

            if let banner = rescanBanner, !banner.isEmpty {
                Text(banner)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(DetailSemanticColors.recoveryGreen)
            }

            if exercisesDraft.isEmpty {
                AiSurfaceCard(cornerRadius: 18) {
                    Text("Añade al menos un ejercicio arriba: la IA desglosará automáticamente cada músculo implicado y sus porcentajes.")
                        .font(ImprovingFont.body(13))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .padding(15)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ForEach(Array(exercisesDraft.enumerated()), id: \.element.id) { idx, ex in
                    routineExerciseRow(idx: idx, ex: ex)
                }
            }
        }
    }

    private func routineExerciseRow(idx: Int, ex: WorkoutRoutineExercise) -> some View {
        let shares = ex.effectiveMuscleBreakdown
        let isRescanningThis = (rescanningExerciseId == ex.id)
        return AiSurfaceCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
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

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(ex.name)
                                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(2)
                            if ex.scannedByAI == true {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(DetailSemanticColors.recoveryGreen)
                            }
                            if ex.isUnilateral == true {
                                Text("Unilateral")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundColor(DetailSemanticColors.strainWarm)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(DetailSemanticColors.strainWarm.opacity(0.14)))
                            }
                        }
                        Text(exercisePrescriptionLabel(ex))
                            .font(ImprovingFont.caption(12))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }

                    Spacer(minLength: 4)

                    Button {
                        Task { await rescanSingleExistingExercise(id: ex.id) }
                    } label: {
                        Group {
                            if isRescanningThis {
                                ProgressView().scaleEffect(0.7).tint(AiRedesignPalette.primaryAccent)
                            } else {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                            }
                        }
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(AiRedesignPalette.bluePillBg))
                    }
                    .buttonStyle(.plain)
                    .disabled(rescanningExerciseId != nil || isRescanningAll)
                    .accessibilityLabel("Re-escanear \(ex.name) con IA")

                    Button {
                        pendingDeleteExercise = ex
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13))
                            .foregroundColor(DetailSemanticColors.hrCoral)
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("Quitar ejercicio")
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5.5) {
                        ForEach(shares) { m in
                            Text("\(m.muscle.rawValue) \(m.sharePct)%")
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundColor(m.isPrimary ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.textSecondary)
                                .padding(.horizontal, 7.5)
                                .padding(.vertical, 3.5)
                                .background(Capsule().fill(m.isPrimary ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.nestedTile))
                        }
                    }
                }

                if let note = ex.aiExplanation, !note.isEmpty {
                    Text(note)
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(AiRedesignPalette.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(13)
        }
    }

    // MARK: - Section 5: Save & Delete

    private func saveAndDeleteSection(dark: Bool) -> some View {
        VStack(spacing: 12) {
            Button {
                let cleanName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanName.isEmpty else { return }
                let finalExercises: [WorkoutRoutineExercise] = {
                    if !exercisesDraft.isEmpty { return exercisesDraft }
                    let shares = GeminiCoachService.normalizeMuscleShares(
                        GeminiCoachService.inferBiomechanicalMuscles(for: cleanName)
                    )
                    let prim = shares.filter(\.isPrimary).map(\.muscle)
                    let sec = shares.filter { !$0.isPrimary }.map(\.muscle)
                    return [
                        WorkoutRoutineExercise(
                            id: UUID().uuidString,
                            name: cleanName,
                            targetSets: 3,
                            targetReps: 10,
                            defaultWeightKg: 40,
                            primaryMuscles: prim.isEmpty ? [.pectorales] : prim,
                            secondaryMuscles: sec,
                            muscleBreakdown: shares,
                            trackingMode: .reps,
                            isUnilateral: GeminiCoachService.isLikelyUnilateralExercise(cleanName),
                            scannedByAI: false
                        )
                    ]
                }()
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
                AppHaptics.success()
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
            .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isScanningSingle || isScanningBatch || isRescanningAll)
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
    }

    // MARK: - AI Scanning Actions & Helpers

    private func exercisePrescriptionLabel(_ ex: WorkoutRoutineExercise) -> String {
        let wTxt = Self.formatKg(ex.defaultWeightKg)
        if ex.effectiveTrackingMode == .time {
            let secs = ex.targetDurationSeconds ?? ex.targetReps
            return "\(ex.targetSets) × \(secs) s · \(wTxt) kg"
        }
        return "\(ex.targetSets) × \(ex.targetReps) reps · \(wTxt) kg"
    }

    private func toggleSingleManualMuscle(_ muscle: MuscleGroupKind) {
        if let idx = exBreakdown.firstIndex(where: { $0.muscle == muscle }) {
            if exBreakdown.count > 1 {
                exBreakdown.remove(at: idx)
                exBreakdown = GeminiCoachService.normalizeMuscleShares(exBreakdown)
            }
        } else {
            let isFirst = exBreakdown.isEmpty
            exBreakdown.append(MuscleShareEntry(muscle: muscle, sharePct: isFirst ? 60 : 20, isPrimary: isFirst))
            exBreakdown = GeminiCoachService.normalizeMuscleShares(exBreakdown)
        }
    }

    @MainActor
    private func scanSingleExercise() async {
        let raw = exName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        isScanningSingle = true
        let hasUserWeight = !exWeightText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let res = await store.scanRoutineExercisesWithAI(
            inputText: raw,
            fallbackSets: parsedExSets,
            fallbackReps: parsedExReps,
            fallbackWeightKg: parsedExWeight,
            preferExplicitFallbackPrescription: hasUserWeight
        )
        isScanningSingle = false
        if let first = res.exercises.first {
            exName = first.name
            exBreakdown = first.effectiveMuscleBreakdown
            exTrackingMode = first.effectiveTrackingMode
            exIsUnilateral = first.isUnilateral ?? false
            exAiNote = first.aiExplanation
            exScannedByAI = res.usedLiveAI
            exScannedSourceQuery = first.name
            exSetsText = "\(first.targetSets)"
            if first.effectiveTrackingMode == .time {
                exDurationText = "\(first.targetDurationSeconds ?? parsedExDurationSec)"
            } else {
                exRepsText = "\(first.targetReps)"
            }
            exWeightText = Self.formatKg(first.defaultWeightKg)
            AppHaptics.selection()
        }
    }

    @MainActor
    private func addSingleExerciseWithAutoScan() async {
        let clean = exName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }

        // Auto-scan if the user typed an exercise without tapping the sparkle button first!
        if exBreakdown.isEmpty || exScannedSourceQuery.compare(clean, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame {
            await scanSingleExercise()
        }

        let finalName = exName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalName.isEmpty else { return }
        let shares = exBreakdown.isEmpty
            ? GeminiCoachService.normalizeMuscleShares(GeminiCoachService.inferBiomechanicalMuscles(for: finalName))
            : GeminiCoachService.normalizeMuscleShares(exBreakdown)
        let prim = shares.filter(\.isPrimary).map(\.muscle)
        let sec = shares.filter { !$0.isPrimary }.map(\.muscle)
        let durSec: Int? = (exTrackingMode == .time) ? parsedExDurationSec : nil

        exercisesDraft.append(
            WorkoutRoutineExercise(
                id: UUID().uuidString,
                name: finalName,
                targetSets: parsedExSets,
                targetReps: exTrackingMode == .time ? parsedExDurationSec : parsedExReps,
                defaultWeightKg: parsedExWeight,
                primaryMuscles: prim.isEmpty ? [.pectorales] : prim,
                secondaryMuscles: sec,
                muscleBreakdown: shares,
                trackingMode: exTrackingMode,
                targetDurationSeconds: durSec,
                isUnilateral: exIsUnilateral,
                aiExplanation: exAiNote,
                scannedByAI: exScannedByAI
            )
        )
        exName = ""
        exSetsText = "3"
        exRepsText = "10"
        exDurationText = "45"
        exWeightText = ""
        exBreakdown = []
        exAiNote = nil
        exScannedByAI = false
        exScannedSourceQuery = ""
        exIsUnilateral = false
        exTrackingMode = .reps
        showManualMuscleAdjust = false
        AppHaptics.success()
    }

    @MainActor
    private func scanBatchList() async {
        let raw = batchListText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        isScanningBatch = true
        batchStatusNote = nil
        let res = await store.scanRoutineExercisesWithAI(
            inputText: raw,
            fallbackSets: 3,
            fallbackReps: 10,
            fallbackWeightKg: 0,
            preferExplicitFallbackPrescription: false
        )
        isScanningBatch = false
        batchPreviewExercises = res.exercises
        if res.exercises.isEmpty {
            batchStatusNote = "No se detectaron ejercicios. Prueba escribiendo uno por línea."
        } else {
            batchStatusNote = res.usedLiveAI
                ? "✓ \(res.exercises.count) ejercicio\(res.exercises.count == 1 ? "" : "s") desglosado\(res.exercises.count == 1 ? "" : "s") con IA."
                : "✓ \(res.exercises.count) ejercicio\(res.exercises.count == 1 ? "" : "s") desglosado\(res.exercises.count == 1 ? "" : "s") con motor biomecánico local."
            AppHaptics.selection()
        }
    }

    @MainActor
    private func rescanAllExercises() async {
        guard !exercisesDraft.isEmpty else { return }
        isRescanningAll = true
        rescanBanner = nil
        let res = await store.rescanRoutineExercisesWithAI(exercisesDraft)
        isRescanningAll = false
        if !res.exercises.isEmpty {
            exercisesDraft = res.exercises
            rescanBanner = res.usedLiveAI
                ? "✓ Todos los ejercicios actualizados con desglose IA preciso."
                : "✓ Desglose biomecánico actualizado en todos los ejercicios."
            AppHaptics.success()
        }
    }

    @MainActor
    private func rescanSingleExistingExercise(id: String) async {
        guard let idx = exercisesDraft.firstIndex(where: { $0.id == id }) else { return }
        rescanningExerciseId = id
        let target = exercisesDraft[idx]
        let res = await store.rescanRoutineExercisesWithAI([target])
        rescanningExerciseId = nil
        if let updated = res.exercises.first,
           let liveIdx = exercisesDraft.firstIndex(where: { $0.id == id }) {
            exercisesDraft[liveIdx] = updated
            AppHaptics.selection()
        }
    }
}

struct RoutinePinsEditorSheet: View {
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
