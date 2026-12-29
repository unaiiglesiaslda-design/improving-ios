import SwiftUI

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
