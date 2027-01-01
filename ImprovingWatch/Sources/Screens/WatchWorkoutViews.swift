import SwiftUI
import WatchKit

struct WatchWorkoutLauncherView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var workoutManager: WatchWorkoutManager
    @State private var expandedCategory: WorkoutActivityCategory? = nil
    @State private var poolLengthMeters: Double = 25.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                Text("ENTRENAR")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.0)
                    .foregroundColor(WatchPalette.textSecondary)
                    .padding(.horizontal, 4)

                if workoutManager.isStarting {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Iniciando sesión...")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.strainAmber)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.cardSurface))
                }

                if let err = workoutManager.errorText {
                    Text(err)
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundColor(WatchPalette.recoveryRed)
                        .padding(.horizontal, 4)
                }

                // Synced Strength Routines from iPhone
                let routines = store.snapshot?.routines ?? []
                if !routines.isEmpty {
                    Text("Tus rutinas")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.strainAmber)
                        .padding(.horizontal, 4)

                    ForEach(routines) { routine in
                        Button {
                            workoutManager.startStrengthRoutine(routine, snapshot: store.snapshot)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: routine.iconName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(WatchPalette.strainAmber)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(routine.name)
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                    Text("\(routine.exercises.count) ejercicios · Fuerza")
                                        .font(.system(size: 10, design: .rounded))
                                        .foregroundColor(WatchPalette.textSecondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 9)
                            .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.cardSurface))
                            .contentShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .disabled(workoutManager.isStarting)
                    }
                }

                Text("Populares")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
                    .padding(.horizontal, 4)
                    .padding(.top, 2)

                ForEach(AppleWorkoutActivityCatalog.popular) { activity in
                    watchActivityRow(activity)
                }

                Text("Todos los deportes (\(AppleWorkoutActivityCatalog.all.count))")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
                    .padding(.horizontal, 4)
                    .padding(.top, 4)

                ForEach(WorkoutActivityCategory.allCases) { cat in
                    let isOpen = (expandedCategory == cat)
                    VStack(alignment: .leading, spacing: 5) {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            expandedCategory = isOpen ? nil : cat
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: cat.sfSymbol)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(WatchPalette.strainAmber)
                                    .frame(width: 20)
                                Text(cat.rawValue)
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(WatchPalette.textMuted)
                            }
                            .padding(.vertical, 7)
                            .padding(.horizontal, 9)
                            .background(RoundedRectangle(cornerRadius: 11).fill(WatchPalette.cardSurface))
                        }
                        .buttonStyle(.plain)

                        if isOpen {
                            if cat == .water {
                                HStack(spacing: 4) {
                                    Text("Piscina:")
                                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(WatchPalette.textSecondary)
                                    ForEach([25.0, 50.0], id: \.self) { len in
                                        Button("\(Int(len))m") {
                                            poolLengthMeters = len
                                            WKInterfaceDevice.current().play(.click)
                                        }
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(poolLengthMeters == len ? WatchPalette.hydrationBlue : WatchPalette.cardSurface))
                                        .foregroundColor(poolLengthMeters == len ? .black : .white)
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 4)
                            }
                            ForEach(AppleWorkoutActivityCatalog.activities(in: cat)) { act in
                                watchActivityRow(act)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("Entrenar")
        .containerBackground(WatchPalette.strainAmber.opacity(0.12).gradient, for: .navigation)
    }

    private func watchActivityRow(_ activity: AppleWorkoutActivityDefinition) -> some View {
        Button {
            workoutManager.startActivity(
                activity,
                poolLengthMeters: activity.isPoolSwim ? poolLengthMeters : nil,
                snapshot: store.snapshot
            )
        } label: {
            HStack(spacing: 8) {
                Image(systemName: activity.sfSymbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(activity.isStrengthCategory ? WatchPalette.strainAmber : (activity.isPoolSwim || activity.isOpenWaterSwim ? WatchPalette.hydrationBlue : WatchPalette.recoveryGreen))
                    .frame(width: 22)
                Text(activity.shortWatchName)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Spacer()
                Image(systemName: "play.fill")
                    .font(.system(size: 8.5))
                    .foregroundColor(WatchPalette.textMuted)
            }
            .padding(.vertical, 7.5)
            .padding(.horizontal, 9)
            .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.cardSurface))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(workoutManager.isStarting)
    }
}

struct WatchActiveWorkoutView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var wm: WatchWorkoutManager
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var selectedPage: Int = 0
    @State private var crownField: CrownEditField = .weight
    @FocusState private var isCrownFocused: Bool
    @State private var selectedRpe: Int = 7
    @State private var showDiscardConfirm: Bool = false

    enum CrownEditField {
        case weight
        case reps
    }

    var body: some View {
        TabView(selection: $selectedPage) {
            // Page 0: Controls (Pause / Finish / Discard)
            controlsPage.tag(0)

            // Page 1: Live Telemetry (+ Strength Set Logger when in Strength Mode)
            metricsPage.tag(1)
        }
        .tabViewStyle(.page)
        .onAppear { selectedPage = 1 }
        .overlay {
            if wm.isFinishing {
                ZStack {
                    Color.black.opacity(0.82).ignoresSafeArea()
                    VStack(spacing: 8) {
                        ProgressView()
                            .tint(WatchPalette.recoveryGreen)
                        Text("Guardando entreno…")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                    }
                }
            }
        }
        .sheet(isPresented: $wm.showRpeSheet) {
            rpeFinishSheet
        }
        .alert("¿Descartar entreno?", isPresented: $showDiscardConfirm) {
            Button("Descartar", role: .destructive) {
                wm.discardWorkout()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se perderán la sesión de Salud y las series registradas.")
        }
    }

    private var metricsPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                // Header: Elapsed Time + HR Zone Pill (throttled in AOD / pause to protect battery)
                TimelineView(.periodic(from: .now, by: (wm.isPaused || isLuminanceReduced) ? 15.0 : 1.0)) { _ in
                    let secs = Int(wm.elapsedSeconds)
                    HStack {
                        Text(formatHMS(secs))
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(wm.isPaused ? WatchPalette.recoveryAmber : .white)
                        Spacer()
                        Text("Z\(wm.liveZoneIndex)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundColor(.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(WatchPalette.hrZoneColor(wm.liveZoneIndex)))
                    }
                }

                // Live HR + Kcal (+ Distance for outdoor cardio)
                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 11))
                            .foregroundColor(WatchPalette.recoveryRed)
                        Text(wm.liveHrBpm > 0 ? "\(wm.liveHrBpm)" : "--")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    Spacer()
                    Text("\(wm.activeKcal) kcal")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(WatchPalette.strainAmber)
                    if !wm.isStrengthMode && wm.distanceKm > 0.01 {
                        Text(String(format: "%.2f km", wm.distanceKm))
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(WatchPalette.hydrationBlue)
                    }
                }

                // Live iPhone sync indicator (all sports!)
                if store.isPhoneReachable {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(WatchPalette.recoveryGreen)
                            .frame(width: 6, height: 6)
                        Text(wm.proImuStreamingEnabled ? "iPhone en directo · Pro 100 Hz" : "Sincronizado con iPhone")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.recoveryGreen)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(WatchPalette.recoveryGreen.opacity(0.14)))
                }

                // Sport-adaptive extra telemetry (Pool swim / Open water / Manual laps)
                if wm.activeActivity.isPoolSwim {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(wm.swimLapsCount) largos")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Text("\(Int((wm.distanceKm * 1000).rounded())) m · Piscina \(Int(wm.poolLengthMeters))m")
                                .font(.system(size: 10, design: .rounded))
                                .foregroundColor(WatchPalette.textSecondary)
                        }
                        Spacer()
                        Button {
                            wm.enableWaterLockIfSupported()
                        } label: {
                            Image(systemName: "drop.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(WatchPalette.hydrationBlue)
                                .padding(6)
                                .background(Circle().fill(WatchPalette.hydrationBlue.opacity(0.18)))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(7)
                    .background(RoundedRectangle(cornerRadius: 10).fill(WatchPalette.cardSurface))
                } else if !wm.isStrengthMode && wm.activeActivity.supportsManualLaps {
                    Button {
                        wm.markManualLap()
                    } label: {
                        HStack {
                            Image(systemName: "flag.fill")
                                .font(.system(size: 10.5))
                            Text(wm.manualLapCount > 0 ? "\(wm.activeActivity.lapActionLabel) (\(wm.manualLapCount))" : wm.activeActivity.lapActionLabel)
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                if wm.restRunning {
                    HStack {
                        Label(
                            String(format: "%02d:%02d", wm.restSecondsRemaining / 60, wm.restSecondsRemaining % 60),
                            systemImage: "timer"
                        )
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(WatchPalette.recoveryGreen)
                        Spacer()
                        Button("+15s") { wm.adjustRestTimer(deltaSeconds: 15) }
                            .font(.system(size: 10, weight: .bold))
                            .buttonStyle(.bordered)
                        Button {
                            wm.stopRestTimer()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(7)
                    .background(RoundedRectangle(cornerRadius: 10).fill(WatchPalette.recoveryGreen.opacity(0.16)))
                }

                // Strength Trainer Set Builder (Digital Crown adjustable!)
                if wm.isStrengthMode {
                    strengthBuilderCard
                } else {
                    Text(wm.workoutTitle)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private var strengthBuilderCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let ex = wm.currentExercise {
                HStack {
                    Text(ex.name)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .lineLimit(1)
                    Spacer()
                    Text("\(wm.setsDoneForCurrentExercise())/\(ex.targetSets)")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(WatchPalette.strainAmber)
                }
            }

            HStack(spacing: 6) {
                Button {
                    crownField = .weight
                    isCrownFocused = true
                    WKInterfaceDevice.current().play(.click)
                } label: {
                    VStack(spacing: 1) {
                        Text("KG")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(crownField == .weight ? WatchPalette.strainAmber : WatchPalette.textMuted)
                        Text(String(format: "%.1f", wm.draftWeightKg))
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 9).fill(WatchPalette.cardSurface))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .stroke(crownField == .weight ? WatchPalette.strainAmber : Color.clear, lineWidth: 1.2)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    crownField = .reps
                    isCrownFocused = true
                    WKInterfaceDevice.current().play(.click)
                } label: {
                    VStack(spacing: 1) {
                        Text("REPS")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(crownField == .reps ? WatchPalette.recoveryGreen : WatchPalette.textMuted)
                        Text("\(Int(wm.draftReps.rounded()))")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 9).fill(WatchPalette.cardSurface))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .stroke(crownField == .reps ? WatchPalette.recoveryGreen : Color.clear, lineWidth: 1.2)
                    )
                }
                .buttonStyle(.plain)
            }
            .focusable(true)
            .focused($isCrownFocused)
            .digitalCrownRotation(
                Binding<Double>(
                    get: { crownField == .weight ? wm.draftWeightKg : wm.draftReps },
                    set: { val in
                        if crownField == .weight {
                            wm.draftWeightKg = val
                        } else {
                            wm.draftReps = val
                        }
                    }
                ),
                from: crownField == .weight ? 0.0 : 1.0,
                through: crownField == .weight ? 350.0 : 60.0,
                by: crownField == .weight ? 2.5 : 1.0,
                sensitivity: .medium,
                isContinuous: false,
                isHapticFeedbackEnabled: true
            )

            // Quick tap steppers alongside Digital Crown
            HStack(spacing: 6) {
                Button(crownField == .weight ? "-2,5" : "-1") {
                    if crownField == .weight {
                        wm.draftWeightKg = max(0, wm.draftWeightKg - 2.5)
                    } else {
                        wm.draftReps = max(1, wm.draftReps - 1)
                    }
                }
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .buttonStyle(.bordered)

                Button(crownField == .weight ? "+2,5" : "+1") {
                    if crownField == .weight {
                        wm.draftWeightKg = min(350, wm.draftWeightKg + 2.5)
                    } else {
                        wm.draftReps = min(60, wm.draftReps + 1)
                    }
                }
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .buttonStyle(.bordered)
            }

            Button {
                wm.logCurrentStrengthSet()
            } label: {
                Label("Serie hecha ✓", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .frame(maxWidth: .infinity)
            }
            .tint(WatchPalette.recoveryGreen)
            .buttonStyle(.borderedProminent)

            if wm.routineExercises.count > 1 {
                HStack {
                    Button {
                        wm.selectExercise(at: max(0, wm.currentExerciseIndex - 1))
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.bordered)
                    .disabled(wm.currentExerciseIndex == 0)
                    Spacer()
                    Text("\(wm.currentExerciseIndex + 1)/\(wm.routineExercises.count)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(WatchPalette.textSecondary)
                    Spacer()
                    Button {
                        wm.selectExercise(at: min(wm.routineExercises.count - 1, wm.currentExerciseIndex + 1))
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.bordered)
                    .disabled(wm.currentExerciseIndex + 1 >= wm.routineExercises.count)
                }
            }
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
    }

    private var controlsPage: some View {
        VStack(spacing: 10) {
            Text(wm.workoutTitle)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .lineLimit(1)

            HStack(spacing: 10) {
                Button {
                    wm.togglePause()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: wm.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 18))
                        Text(wm.isPaused ? "Seguir" : "Pausar")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .tint(WatchPalette.recoveryAmber)
                .buttonStyle(.borderedProminent)

                Button {
                    wm.requestFinish()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 18, weight: .bold))
                        Text("Guardar")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .tint(WatchPalette.recoveryGreen)
                .buttonStyle(.borderedProminent)
            }
            .disabled(wm.isFinishing)

            Button("Descartar", role: .destructive) {
                WKInterfaceDevice.current().play(.click)
                showDiscardConfirm = true
            }
            .font(.system(size: 11, weight: .semibold))
            .disabled(wm.isFinishing)
        }
        .padding(.horizontal, 6)
    }

    private var rpeFinishSheet: some View {
        let rpeDesc: String = {
            switch selectedRpe {
            case 1...3: return "Suave"
            case 4...5: return "Moderado"
            case 6...7: return "Exigente"
            case 8...9: return "Muy duro"
            default: return "Máximo"
            }
        }()
        return ScrollView {
            VStack(spacing: 8) {
                Text("Esfuerzo (RPE)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Text("\(selectedRpe) / 10")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(selectedRpe >= 8 ? WatchPalette.recoveryRed : WatchPalette.strainAmber)
                Text(rpeDesc)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)

                HStack(spacing: 12) {
                    Button("-") {
                        WKInterfaceDevice.current().play(.click)
                        selectedRpe = max(1, selectedRpe - 1)
                    }
                    .buttonStyle(.bordered)
                    Button("+") {
                        WKInterfaceDevice.current().play(.click)
                        selectedRpe = min(10, selectedRpe + 1)
                    }
                    .buttonStyle(.bordered)
                }

                Button("Guardar entreno") {
                    WKInterfaceDevice.current().play(.success)
                    wm.finishWorkout(rpe: selectedRpe, store: store)
                }
                .tint(WatchPalette.recoveryGreen)
                .buttonStyle(.borderedProminent)
                .disabled(wm.isFinishing)
            }
            .padding()
        }
    }

    private func formatHMS(_ totalSec: Int) -> String {
        let h = totalSec / 3600
        let m = (totalSec % 3600) / 60
        let s = totalSec % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
