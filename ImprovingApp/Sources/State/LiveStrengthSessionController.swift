import Foundation
import Observation
import WhoopProtocol
import WhoopBLE

/// Crash-safe persisted snapshot of live VBT exercises waiting to be linked to the final
/// HealthKit / Apple Watch `EffortEventItem` (or saved directly as a standalone strength workout).
struct PendingLiveVbtArchive: Codable, Equatable, Sendable {
    var sessionId: String
    var dateIso: String
    var workoutTitle: String
    var startedAtEpochSec: Int64
    var endedAtEpochSec: Int64?
    var exercises: [WorkoutExerciseEntry]
    var peakHrBpm: Int?
    var activeKcal: Int?
}

/// Isolated `@Observable` live strength workout controller (Phase 1 + Phase 3).
/// Kept completely outside `ImprovingStore`'s biometrics revision so 20 Hz motion waveform redraws
/// stay locked at 60 fps without triggering full-app redraws across other tabs.
@Observable
@MainActor
final class LiveStrengthSessionController {
    // Active workout lifecycle
    var isSessionActive: Bool = false
    var sessionId: String = ""
    var workoutTitle: String = "Fuerza funcional"
    var startedFromWatch: Bool = false
    var startedAt: Date = Date()
    var isPaused: Bool = false
    var elapsedSeconds: Int = 0

    // Optional target workout when opened from WorkoutDetailScreen -> Añadir ejercicio -> En directo
    var targetWorkoutIdToAttach: String? = nil
    var targetWorkoutDateIso: String? = nil

    // Live physiological metrics (WHOOP 4.0 + Apple Watch)
    var liveHrBpm: Int = 0
    var liveActiveKcal: Int = 0
    var liveZoneIndex: Int = 0

    // Current exercise & weight (user only inputs exercise name + weight!)
    var selectedExerciseName: String = "Remo con mancuerna"
    var selectedWeightKg: Double = 20.0
    var selectedMuscle: MuscleGroupKind = .dorsales
    var selectedSecondaryMuscles: [MuscleGroupKind] = [.biceps, .espaldaAlta]

    // Active sensors (Phase 1 WHOOP 100 Hz + Phase 3 Watch 50 Hz Bi-Wrist)
    var isRepDetectionArmed: Bool = true
    var whoopImuStreaming: Bool = false
    var whoopPacketsReceived: Int = 0
    var watchMotionActive: Bool = false
    var dualWristFusionActive: Bool = false
    var activeSensorsBadge: String = "Esperando sensor"

    // Real-time Phase 1 VBT waveform & rep telemetry
    var currentPhase: StrengthRepPhase = .rest
    var liveWavePoints: [LiveVbtWavePoint] = []
    var currentSetReps: [VbtRepMetric] = []
    var liveConcentricVelMs: Double = 0.0
    var liveDepthPct: Int = 100
    var liveEstimatedRir: Int? = nil
    var livePeakPowerW: Double = 0.0
    var liveVelocityLossPct: Double = 0.0

    // Real-time Phase 3 Bi-Wrist Asymmetry & Smart HRR Rest
    var liveAsymmetryPct: Double? = nil
    var liveAsymmetrySide: String? = nil
    var smartRest: SmartHrrRestState? = nil

    // Recorded exercises & completed sets (with exact workout timestamps + full VbtSetTelemetry!)
    var recordedExercises: [WorkoutExerciseEntry] = []

    // Non-tracked internal engines & timers
    @ObservationIgnored private let coordinator = DualWristVbtCoordinator()
    @ObservationIgnored private var tickTask: Task<Void, Never>? = nil
    @ObservationIgnored private var lastSetEndedAt: Date? = nil
    @ObservationIgnored private var lastSetPeakHrBpm: Int = 0
    @ObservationIgnored private var lastSetVelocityLossPct: Double = 0.0
    @ObservationIgnored private var lastCompletedSetExerciseId: String? = nil
    @ObservationIgnored private var lastCompletedSetId: String? = nil
    @ObservationIgnored private var didNotifyRestReadyForCurrentRest: Bool = false
    @ObservationIgnored private var didNotifyVelocityLossHapticForCurrentSet: Bool = false
    @ObservationIgnored private weak var activeStoreRef: ImprovingStore? = nil
    @ObservationIgnored private var lastCapturedRestBeforeSec: Int? = nil
    @ObservationIgnored private var hrSumBpm: Double = 0
    @ObservationIgnored private var hrSampleCount: Int = 0
    @ObservationIgnored private var restingHrRef: Double = 54.0
    @ObservationIgnored private var maxHrRef: Double = 190.0

    @ObservationIgnored private(set) var pendingArchives: [PendingLiveVbtArchive] = []
    private static let pendingArchiveKey = "improving.live_vbt_pending_archives.v1"

    init() {
        loadPendingArchives()
    }

    var totalCompletedSetsCount: Int {
        recordedExercises.reduce(0) { $0 + $1.sets.filter(\.completed).count }
    }

    var totalVolumeKg: Double {
        recordedExercises.reduce(0.0) { $0 + $1.totalVolumeKg }
    }

    var avgHrBpm: Int {
        hrSampleCount > 0 ? Int((hrSumBpm / Double(hrSampleCount)).rounded()) : liveHrBpm
    }

    // MARK: - Session Start / Watch Handoff / Stop

    func startSession(
        title: String = "Fuerza funcional",
        fromWatch: Bool = false,
        sessionId: String? = nil,
        startedAt: Date = Date(),
        attachToWorkoutId: String? = nil,
        attachDateIso: String? = nil,
        store: ImprovingStore
    ) {
        if isSessionActive && sessionId != nil && self.sessionId == sessionId {
            // Already tracking this exact Watch session
            return
        }
        if isSessionActive {
            // Close any previous orphan draft cleanly before switching
            closeCurrentSetIfNeeded(store: store)
        }

        self.sessionId = sessionId ?? UUID().uuidString
        self.workoutTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Fuerza funcional" : title
        self.startedFromWatch = fromWatch
        self.startedAt = startedAt
        self.isPaused = false
        self.isRepDetectionArmed = true
        self.elapsedSeconds = max(Int(Date().timeIntervalSince(startedAt)), 0)
        self.targetWorkoutIdToAttach = attachToWorkoutId
        self.targetWorkoutDateIso = attachDateIso
        self.recordedExercises = []
        self.currentSetReps = []
        self.liveWavePoints = []
        self.currentPhase = .rest
        self.liveConcentricVelMs = 0.0
        self.liveDepthPct = 100
        self.liveEstimatedRir = nil
        self.livePeakPowerW = 0.0
        self.liveVelocityLossPct = 0.0
        self.liveAsymmetryPct = nil
        self.liveAsymmetrySide = nil
        self.smartRest = nil
        self.lastSetEndedAt = nil
        self.lastCapturedRestBeforeSec = nil
        self.lastCompletedSetExerciseId = nil
        self.lastCompletedSetId = nil
        self.didNotifyRestReadyForCurrentRest = false
        self.didNotifyVelocityLossHapticForCurrentSet = false
        self.activeStoreRef = store
        if store.liveBleTelemetry.isLiveOpticalStreaming {
            store.stopWhoopOpticalMonitor()
        }
        if store.liveBiofeedback.vagalActive { store.stopVagalResonanceSession() }
        if store.liveBiofeedback.orthoActive { store.cancelOrthostaticTest() }
        if store.liveBiofeedback.cardioActive { store.stopCardioZoneCoach() }
        self.whoopPacketsReceived = 0
        self.hrSumBpm = 0
        self.hrSampleCount = 0
        self.liveActiveKcal = 0
        self.liveHrBpm = store.whoopLiveHrBpm ?? store.currentDaySummary?.liveHrBpm ?? 0

        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: store.userProfile, observedPeakHrBpm: store.observedPeakHrBpm90d)
        self.restingHrRef = store.restingHrBpm > 30 ? store.restingHrBpm : norms.restingHrExpected
        self.maxHrRef = Double(max(norms.maxHrBpm, 145))

        coordinator.resetSet(keepWaveHistory: false)
        coordinator.setCountingArmed(true)
        coordinator.configure(
            exerciseName: selectedExerciseName,
            weightKg: selectedWeightKg,
            userBodyMassKg: store.userProfile.weightKg,
            whoopPlacement: store.effectiveWhoopPlacement
        )

        self.isSessionActive = true
        ensureWhoopImuStreamingIfConnected(store: store)
        startClockAndRestTicker(store: store)
        pushLiveActivityUpdate(force: true)
    }

    func handleWatchLiveStarted(_ payload: WatchLiveWorkoutPayload, store: ImprovingStore) {
        let startDate = Date(timeIntervalSince1970: payload.startedAtEpoch)
        startSession(
            title: payload.workoutTitle,
            fromWatch: true,
            sessionId: payload.sessionId,
            startedAt: startDate,
            store: store
        )
        if let exName = payload.currentExerciseName, !exName.isEmpty, exName != "Fuerza funcional", exName != "Serie libre" {
            configureExercise(name: exName, weightKg: selectedWeightKg, store: store)
        }
        if payload.liveHrBpm > 30 {
            updateLiveHeartRate(payload.liveHrBpm, zoneOverride: payload.liveZoneIndex)
        }
        liveActiveKcal = max(liveActiveKcal, payload.activeKcal)

        // Fire instant time-sensitive local notification so the user gets notified the second they start on Apple Watch!
        if store.customPersistenceURL == nil {
            let uName = store.userProfile.displayFirstName
            Task {
                await LocalNotificationManager.shared.deliverWorkoutStartedNotification(
                    title: payload.workoutTitle,
                    isFunctionalStrength: payload.isFunctionalStrength,
                    userName: uName
                )
            }
        }
    }

    func handleWatchLiveTelemetry(_ payload: WatchLiveWorkoutPayload, store: ImprovingStore) {
        if !isSessionActive {
            let startDate = Date(timeIntervalSince1970: payload.startedAtEpoch)
            startSession(
                title: payload.workoutTitle,
                fromWatch: true,
                sessionId: payload.sessionId,
                startedAt: startDate,
                store: store
            )
        }
        isPaused = payload.isPaused
        elapsedSeconds = max(payload.elapsedSec, elapsedSeconds)
        if payload.activeKcal > liveActiveKcal {
            liveActiveKcal = payload.activeKcal
        }
        if payload.liveHrBpm > 30 {
            updateLiveHeartRate(payload.liveHrBpm, zoneOverride: payload.liveZoneIndex)
        }

        if let batch = payload.motionBatch, !batch.isEmpty {
            let samples = batch.map {
                SingleWristVbtProcessor.InputSample(
                    timestampSec: $0.t,
                    ax: $0.ax, ay: $0.ay, az: $0.az,
                    gx: $0.gx, gy: $0.gy, gz: $0.gz
                )
            }
            let result = coordinator.ingestWatchSamples(samples)
            refreshTelemetryFromCoordinator(newReps: result.newRepCount, shouldAutoClose: result.shouldAutoClose, store: store)
        } else {
            refreshSensorStatusBadges()
            pushLiveActivityUpdate(force: false)
        }
    }

    func handleWatchLiveEnded(_ payload: WatchLiveWorkoutPayload, store: ImprovingStore) {
        guard isSessionActive else { return }
        closeCurrentSetIfNeeded(store: store)
        stopWhoopImuStream(store: store)
        stopTicker()

        // Archive any recorded VBT exercises so the incoming Watch/HealthKit finished workout links them automatically!
        let hasRecorded = !recordedExercises.isEmpty
        if hasRecorded {
            let iso = store.isoFormatter.string(from: startedAt)
            let arch = PendingLiveVbtArchive(
                sessionId: sessionId,
                dateIso: iso,
                workoutTitle: workoutTitle,
                startedAtEpochSec: Int64(startedAt.timeIntervalSince1970),
                endedAtEpochSec: Int64(Date().timeIntervalSince1970),
                exercises: recordedExercises,
                peakHrBpm: hrSampleCount > 0 ? avgHrBpm : (liveHrBpm > 30 ? liveHrBpm : nil),
                activeKcal: liveActiveKcal > 0 ? liveActiveKcal : nil
            )
            storePendingArchive(arch)
        }

        isSessionActive = false
        smartRest = nil
        WorkoutLiveActivityManager.shared.endAll()

        // Immediately link to any already-imported Watch workout, or pull the freshly finished HKWorkout right away!
        if hasRecorded {
            let linkedNow = attachPendingLiveExercisesIfMatched(into: &store.realHistory)
            if linkedNow {
                store.dataRevision += 1
                store.persistState()
            } else {
                #if os(iOS)
                if store.healthKitAuthorized && store.customPersistenceURL == nil {
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        await store.syncRecentAppleHealth(days: 1, showBanner: false)
                    }
                }
                #endif
            }
        }
    }

    /// Re-launches or refreshes the iOS Dynamic Island & Lock Screen Live Activity when returning to foreground
    /// (crucial when the session started from Apple Watch while the iPhone screen was locked!).
    func ensureLiveActivityActiveIfRunning() {
        guard isSessionActive else { return }
        pushLiveActivityUpdate(force: true)
    }

    /// Arms or pauses automatic rep counting while walking between machines or changing plates
    /// without stopping HR, clock, or 6-axis gravity tracking.
    func setRepDetectionArmed(_ armed: Bool, store: ImprovingStore) {
        guard isRepDetectionArmed != armed else { return }
        if !armed && !currentSetReps.isEmpty {
            closeCurrentSetIfNeeded(store: store)
        }
        isRepDetectionArmed = armed
        coordinator.setCountingArmed(armed)
        if !armed {
            currentPhase = .rest
        }
        pushLiveActivityUpdate(force: true)
    }

    /// Allows editing weight & reps on any already-finished set inside the live session while keeping all VBT telemetry intact.
    func updateRecordedSet(exerciseName: String, setId: String, newWeightKg: Double, newReps: Int, store: ImprovingStore) {
        let cleanWeight = max((newWeightKg * 2.0).rounded() / 2.0, 0.0)
        let cleanReps = max(newReps, 1)
        guard let exIdx = recordedExercises.firstIndex(where: { $0.name.lowercased() == exerciseName.lowercased() }),
              let sIdx = recordedExercises[exIdx].sets.firstIndex(where: { $0.id == setId }) else { return }
        recordedExercises[exIdx].sets[sIdx].weightKg = cleanWeight
        recordedExercises[exIdx].sets[sIdx].reps = cleanReps
        persistLiveDraftArchive(store: store)
        pushLiveActivityUpdate(force: true)
    }

    // MARK: - WHOOP 4.0 / 5.0 100 Hz Raw IMU Ingestion

    func ensureWhoopImuStreamingIfConnected(store: ImprovingStore) {
        guard isSessionActive else { return }
        if store.whoopConnected {
            store.whoopBleReader.startLiveImuStream()
            whoopImuStreaming = true
        } else {
            whoopImuStreaming = false
        }
        refreshSensorStatusBadges()
    }

    func stopWhoopImuStream(store: ImprovingStore) {
        if store.whoopBleReader.isLiveImuStreaming || whoopImuStreaming {
            store.whoopBleReader.stopLiveImuStream()
        }
        whoopImuStreaming = false
    }

    func ingestWhoopImuBatch(_ batch: WhoopImuBatch, store: ImprovingStore) {
        guard isSessionActive else { return }
        whoopImuStreaming = true
        whoopPacketsReceived += 1

        if let hr = batch.hrBpm, hr > 30 {
            updateLiveHeartRate(hr, zoneOverride: nil)
        }

        let dt = 1.0 / Double(max(batch.sampleRateHz, 1))
        let baseTs = Double(batch.baseTs > 1_500_000_000 ? batch.baseTs : Int(Date().timeIntervalSince1970))
        let inputs: [SingleWristVbtProcessor.InputSample] = batch.samples.enumerated().map { idx, s in
            SingleWristVbtProcessor.InputSample(
                timestampSec: baseTs + Double(idx) * dt,
                ax: s.ax, ay: s.ay, az: s.az,
                gx: s.gx, gy: s.gy, gz: s.gz
            )
        }
        let result = coordinator.ingestWhoopSamples(inputs)
        refreshTelemetryFromCoordinator(newReps: result.newRepCount, shouldAutoClose: result.shouldAutoClose, store: store)
    }

    func ingestExternalLiveHr(_ bpm: Int) {
        guard isSessionActive, bpm > 30 else { return }
        updateLiveHeartRate(bpm, zoneOverride: nil)
    }

    // MARK: - Exercise & Weight Configuration

    func configureExercise(
        name: String,
        weightKg: Double,
        muscle: MuscleGroupKind? = nil,
        secondaryMuscles: [MuscleGroupKind]? = nil,
        store: ImprovingStore
    ) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty ? selectedExerciseName : trimmed
        let changedExercise = resolvedName.lowercased() != selectedExerciseName.lowercased()
        if changedExercise && !currentSetReps.isEmpty {
            closeCurrentSetIfNeeded(store: store)
        }

        selectedExerciseName = resolvedName
        selectedWeightKg = max((weightKg * 2.0).rounded() / 2.0, 0.0)

        if let m = muscle {
            selectedMuscle = m
            selectedSecondaryMuscles = secondaryMuscles ?? []
        } else if let cat = StrengthCatalogExercise.all.first(where: { $0.name.lowercased() == resolvedName.lowercased() }) {
            selectedMuscle = cat.primaryMuscles.first ?? .dorsales
            selectedSecondaryMuscles = cat.secondaryMuscles
        } else {
            let inferred = inferMuscles(for: resolvedName)
            selectedMuscle = inferred.primary
            selectedSecondaryMuscles = inferred.secondary
        }

        coordinator.configure(
            exerciseName: selectedExerciseName,
            weightKg: selectedWeightKg,
            userBodyMassKg: store.userProfile.weightKg,
            whoopPlacement: store.effectiveWhoopPlacement
        )
        pushLiveActivityUpdate(force: true)
    }

    func selectCatalogExercise(_ ex: StrengthCatalogExercise, store: ImprovingStore) {
        configureExercise(
            name: ex.name,
            weightKg: ex.defaultWeightKg,
            muscle: ex.primaryMuscles.first ?? .dorsales,
            secondaryMuscles: ex.secondaryMuscles,
            store: store
        )
    }

    // MARK: - Set Completion & Manual Controls

    /// Finalizes the active in-progress VBT set (auto-called after 3.2 s stillness or via manual tap).
    @discardableResult
    func closeCurrentSetIfNeeded(store: ImprovingStore) -> WorkoutExerciseSetEntry? {
        guard let closed = coordinator.closeCurrentSet(restBeforeSec: lastCapturedRestBeforeSec) else {
            return nil
        }

        let workoutStartEp = Int64(startedAt.timeIntervalSince1970)
        let relStart = max(Int(closed.startedAtSec - workoutStartEp), 0)
        let relEnd = max(Int(closed.endedAtSec - workoutStartEp), relStart + 1)

        let entry = WorkoutExerciseSetEntry(
            id: UUID().uuidString,
            weightKg: selectedWeightKg,
            reps: closed.telemetry.reps.count,
            durationSeconds: Int(closed.telemetry.totalTutSec.rounded()),
            setKind: .effective,
            completed: true,
            startedAtEpochSec: closed.startedAtSec,
            endedAtEpochSec: closed.endedAtSec,
            workoutOffsetStartSec: relStart,
            workoutOffsetEndSec: relEnd,
            restBeforeSec: lastCapturedRestBeforeSec,
            vbtTelemetry: closed.telemetry
        )

        appendCompletedSetEntry(entry)
        lastCapturedRestBeforeSec = nil

        // Reset live rep accumulators and start Phase 3 Smart HRR Rest!
        currentSetReps = []
        currentPhase = .rest
        liveVelocityLossPct = closed.telemetry.velocityLossPct
        liveEstimatedRir = closed.telemetry.estimatedRir
        liveDepthPct = closed.telemetry.avgDepthPct
        liveConcentricVelMs = closed.telemetry.meanConcentricVelMs
        livePeakPowerW = closed.telemetry.peakPowerW

        let now = Date()
        lastSetEndedAt = now
        lastSetPeakHrBpm = max(closed.telemetry.peakHrBpm ?? 0, liveHrBpm)
        lastSetVelocityLossPct = closed.telemetry.velocityLossPct
        didNotifyRestReadyForCurrentRest = false
        didNotifyVelocityLossHapticForCurrentSet = false
        updateSmartRestState(now: now)

        persistLiveDraftArchive(store: store)
        AppHaptics.success()
        store.triggerWhoopWorkoutHapticIfEnabled(.doubleTap)
        pushLiveActivityUpdate(force: true)
        return entry
    }

    /// Manually finishes the live session and saves all recorded VBT exercises & timestamps
    /// directly into `ImprovingStore` (either attaching to an existing workout or creating today's session).
    @discardableResult
    func finishAndSaveWorkout(into store: ImprovingStore, rpe: Int? = nil) -> EffortEventItem? {
        closeCurrentSetIfNeeded(store: store)
        stopWhoopImuStream(store: store)
        stopTicker()

        let endDate = Date()
        let durMin = max(Int((endDate.timeIntervalSince(startedAt) / 60.0).rounded()), 1)
        let estKcal = liveActiveKcal > 15 ? liveActiveKcal : max(durMin * 6, totalCompletedSetsCount * 14)
        let exercisesToSave = recordedExercises
        let attachId = targetWorkoutIdToAttach
        let attachDate = targetWorkoutDateIso
        let finalTitle = workoutTitle
        let startDateCopy = startedAt
        let finalAvgHr = avgHrBpm
        let derivedRpe: Int = {
            if let r = rpe { return min(max(r, 1), 10) }
            let setRpes = exercisesToSave.flatMap(\.sets).compactMap { $0.vbtTelemetry?.estimatedRpe }
            if !setRpes.isEmpty {
                return Int((Double(setRpes.reduce(0, +)) / Double(setRpes.count)).rounded())
            }
            return 7
        }()

        // Clear live session state & dismiss Live Activity
        let savedSessionId = sessionId
        isSessionActive = false
        smartRest = nil
        targetWorkoutIdToAttach = nil
        targetWorkoutDateIso = nil
        WorkoutLiveActivityManager.shared.endAll()
        removePendingArchive(sessionId: savedSessionId)

        guard !exercisesToSave.isEmpty else { return nil }

        // Case A: Opened from an existing workout's "Añadir ejercicios -> En directo"
        if let wid = attachId {
            let targetIso = attachDate ?? store.selectedDateIso
            if let existing = store.realHistory[targetIso]?.workouts.first(where: { $0.id == wid }) {
                let merged = Self.mergeExercises(existing: existing.loggedExercises ?? [], incoming: exercisesToSave, workoutStartEpochSec: existing.startEpochSec)
                store.saveWorkoutExercises(workoutId: wid, dateIso: targetIso, exercises: merged)
                return store.realHistory[targetIso]?.workouts.first(where: { $0.id == wid })
            }
        }

        // Case B: Match an existing today's workout overlapping this live window (e.g. Watch just saved HKWorkout!)
        let iso = store.isoFormatter.string(from: startDateCopy)
        let startEp = Int64(startDateCopy.timeIntervalSince1970)
        let endEp = Int64(endDate.timeIntervalSince1970)
        if let day = store.realHistory[iso],
           let matching = Self.findOverlappingWorkout(in: day.workouts, startEp: startEp, endEp: endEp) {
            let merged = Self.mergeExercises(existing: matching.loggedExercises ?? [], incoming: exercisesToSave, workoutStartEpochSec: matching.startEpochSec)
            store.saveWorkoutExercises(workoutId: matching.id, dateIso: iso, exercises: merged)
            return store.realHistory[iso]?.workouts.first(where: { $0.id == matching.id })
        }

        // Case C: Create a brand-new Strength workout entry in today's realHistory with full VBT exercises!
        let rangeStr = "\(AppFormatters.hhmmString(from: startDateCopy)) - \(AppFormatters.hhmmString(from: endDate))"
        let newWk = EffortEventItem(
            id: "vbt_\(savedSessionId)",
            title: finalTitle,
            timeRange: rangeStr,
            durationMin: durMin,
            avgHrBpm: finalAvgHr,
            strainScore: 0,
            strainPct: 0,
            categoryLabel: "Fuerza",
            kcal: estKcal,
            dateIso: iso,
            startEpochSec: startEp,
            rpe: derivedRpe,
            activeDurationSec: max(Int(endDate.timeIntervalSince(startDateCopy)), 60),
            totalDurationSec: max(Int(endDate.timeIntervalSince(startDateCopy)), 60),
            sourceName: startedFromWatch ? "Apple Watch + WHOOP VBT" : "WHOOP VBT"
        )
        store.updateWorkout(newWk, originalDateIso: iso)
        store.saveWorkoutExercises(workoutId: newWk.id, dateIso: iso, exercises: exercisesToSave)
        if let saved = store.realHistory[iso]?.workouts.first(where: { $0.id == newWk.id }) {
            store.notifySingleFinishedWorkoutIfEligible(saved, dateIso: iso)
            return saved
        }
        return newWk
    }

    func discardLiveSession(store: ImprovingStore) {
        stopWhoopImuStream(store: store)
        stopTicker()
        removePendingArchive(sessionId: sessionId)
        isSessionActive = false
        smartRest = nil
        currentSetReps = []
        liveWavePoints = []
        recordedExercises = []
        targetWorkoutIdToAttach = nil
        targetWorkoutDateIso = nil
        WorkoutLiveActivityManager.shared.endAll()
    }

    // MARK: - Timeline Reconciler (Links Pending Live VBT Sets to Incoming Watch / HealthKit Workouts!)

    /// Attaches any pending archived live VBT exercises to matching workouts inside `history`
    /// by overlapping `[startEpochSec, endEpochSec]` within ±15 min, recalculating exact
    /// `workoutOffsetStartSec` / `workoutOffsetEndSec` relative to the authoritative `HKWorkout` start!
    @discardableResult
    func attachPendingLiveExercisesIfMatched(into history: inout [String: RealBiometricDaySummary]) -> Bool {
        guard !pendingArchives.isEmpty else { return false }
        var matchedAny = false
        var remaining: [PendingLiveVbtArchive] = []

        for arch in pendingArchives {
            let endEp = arch.endedAtEpochSec ?? (arch.startedAtEpochSec + 3600)
            var linked = false
            if var day = history[arch.dateIso],
               let target = Self.findOverlappingWorkout(in: day.workouts, startEp: arch.startedAtEpochSec, endEp: endEp),
               let idx = day.workouts.firstIndex(where: { $0.id == target.id }) {
                var wk = day.workouts[idx]
                let merged = Self.mergeExercises(
                    existing: wk.loggedExercises ?? [],
                    incoming: arch.exercises,
                    workoutStartEpochSec: wk.startEpochSec
                )
                wk.loggedExercises = merged
                wk.totalSets = merged.flatMap { $0.sets.filter(\.completed) }.count
                let vol = merged.reduce(0.0) { $0 + $1.totalVolumeKg }
                wk.totalVolumeKg = vol > 0 ? AppleHealthExportImporter.round1(vol) : wk.totalVolumeKg
                day.workouts[idx] = wk
                history[arch.dateIso] = day
                linked = true
                matchedAny = true
            }
            // Keep unlinked archives for up to 24 hours waiting for HealthKit sync
            let ageSec = Int64(Date().timeIntervalSince1970) - arch.startedAtEpochSec
            if !linked && ageSec < 24 * 3600 {
                remaining.append(arch)
            }
        }

        if remaining != pendingArchives {
            pendingArchives = remaining
            savePendingArchives()
        }
        return matchedAny
    }

    nonisolated static func findOverlappingWorkout(
        in workouts: [EffortEventItem],
        startEp: Int64,
        endEp: Int64
    ) -> EffortEventItem? {
        let tolerance: Int64 = 15 * 60
        return workouts.first { w in
            guard let wStart = w.startEpochSec else { return false }
            let wEnd = wStart + Int64(max(w.totalDurationSec ?? (w.durationMin * 60), 60))
            return (wStart - tolerance <= endEp) && (wEnd + tolerance >= startEp)
        }
    }

    nonisolated static func mergeExercises(
        existing: [WorkoutExerciseEntry],
        incoming: [WorkoutExerciseEntry],
        workoutStartEpochSec: Int64?
    ) -> [WorkoutExerciseEntry] {
        var result = existing
        for inc in incoming {
            let alignedSets: [WorkoutExerciseSetEntry] = inc.sets.map { s in
                var copy = s
                if let wStart = workoutStartEpochSec, let sStart = s.startedAtEpochSec {
                    copy.workoutOffsetStartSec = max(Int(sStart - wStart), 0)
                    if let sEnd = s.endedAtEpochSec {
                        copy.workoutOffsetEndSec = max(Int(sEnd - wStart), copy.workoutOffsetStartSec ?? 0)
                    }
                }
                return copy
            }
            if let idx = result.firstIndex(where: { $0.name.lowercased() == inc.name.lowercased() }) {
                let existingIds = Set(result[idx].sets.map(\.id))
                let uniqueNew = alignedSets.filter { !existingIds.contains($0.id) }
                result[idx].sets.append(contentsOf: uniqueNew)
            } else {
                var copy = inc
                copy.sets = alignedSets
                result.append(copy)
            }
        }
        return result
    }

    // MARK: - Internal Live Updates

    private func refreshTelemetryFromCoordinator(newReps: Int, shouldAutoClose: Bool, store: ImprovingStore) {
        let primary = coordinator.primaryProcessor
        let prevPhase = currentPhase
        currentPhase = primary.currentPhase
        liveWavePoints = primary.liveWaveBuffer
        currentSetReps = primary.currentSetReps

        // If user just started lifting again after resting, lock in restBeforeSec & record HRR drop on previous set!
        if lastSetEndedAt != nil && (newReps > 0 || (prevPhase == .rest && (currentPhase == .concentric || currentPhase == .eccentric))) {
            let elapsedRest = max(Int(Date().timeIntervalSince(lastSetEndedAt!)), 0)
            if elapsedRest >= 8 {
                lastCapturedRestBeforeSec = elapsedRest
                if let drop = smartRest?.hrDropBpm, drop > 0 {
                    attachHrrDropToLastCompletedSet(dropBpm: drop)
                }
                lastSetEndedAt = nil
                smartRest = nil
            }
        }

        if let lastRep = currentSetReps.last {
            liveConcentricVelMs = lastRep.concentricMeanVelMs
            liveDepthPct = lastRep.depthPct
            liveVelocityLossPct = lastRep.velocityLossPct
            livePeakPowerW = max(livePeakPowerW, lastRep.peakPowerW)
            if lastRep.velocityLossPct >= 20.0, currentSetReps.count >= 2, !didNotifyVelocityLossHapticForCurrentSet {
                didNotifyVelocityLossHapticForCurrentSet = true
                store.triggerWhoopWorkoutHapticIfEnabled(.velocityLossAlert)
            }
            let cls = VbtSetInterpreter.classifyStimulus(velocityLossPct: lastRep.velocityLossPct, repCount: currentSetReps.count)
            liveEstimatedRir = cls.rir
            if let asym = lastRep.asymmetryPct {
                liveAsymmetryPct = asym
                liveAsymmetrySide = abs(asym) <= 5.5 ? "Equilibrado" : (asym > 0 ? "Derecha" : "Izquierda")
            }
        }

        if newReps > 0 {
            AppHaptics.selection()
        }

        refreshSensorStatusBadges()

        if shouldAutoClose {
            _ = closeCurrentSetIfNeeded(store: store)
        } else {
            pushLiveActivityUpdate(force: newReps > 0)
        }
    }

    private func refreshSensorStatusBadges() {
        watchMotionActive = coordinator.isWatchActive
        dualWristFusionActive = coordinator.isDualWristActive
        activeSensorsBadge = coordinator.activeSensorsLabel
    }

    private func updateLiveHeartRate(_ bpm: Int, zoneOverride: Int?) {
        liveHrBpm = bpm
        hrSumBpm += Double(bpm)
        hrSampleCount += 1
        coordinator.updateLiveHr(bpm)
        if let z = zoneOverride {
            liveZoneIndex = min(max(z, 0), 5)
        } else {
            let hrr = max(maxHrRef - restingHrRef, 40.0)
            let frac = (Double(bpm) - restingHrRef) / hrr
            switch frac {
            case ..<0.50: liveZoneIndex = 0
            case 0.50..<0.60: liveZoneIndex = 1
            case 0.60..<0.70: liveZoneIndex = 2
            case 0.70..<0.80: liveZoneIndex = 3
            case 0.80..<0.90: liveZoneIndex = 4
            default: liveZoneIndex = 5
            }
        }
        if lastSetEndedAt != nil {
            updateSmartRestState(now: Date())
        }
    }

    private func startClockAndRestTicker(store: ImprovingStore) {
        stopTicker()
        tickTask = Task { @MainActor [weak self, weak store] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, self.isSessionActive else { break }
                if !self.isPaused {
                    self.elapsedSeconds = max(Int(Date().timeIntervalSince(self.startedAt)), self.elapsedSeconds + 1)
                }
                if let store, let liveHr = store.whoopLiveHrBpm, liveHr > 30, self.liveHrBpm != liveHr {
                    self.updateLiveHeartRate(liveHr, zoneOverride: nil)
                }
                if self.lastSetEndedAt != nil {
                    self.updateSmartRestState(now: Date())
                }
                self.refreshSensorStatusBadges()
                self.pushLiveActivityUpdate(force: false)
            }
        }
    }

    private func stopTicker() {
        tickTask?.cancel()
        tickTask = nil
    }

    private func updateSmartRestState(now: Date) {
        guard let restStart = lastSetEndedAt else { return }
        let state = SmartHrrRestCalculator.evaluate(
            restStartedAt: restStart,
            now: now,
            peakHrAtSetEnd: lastSetPeakHrBpm,
            currentHrBpm: liveHrBpm,
            restingHrBpm: restingHrRef,
            velocityLossPct: lastSetVelocityLossPct
        )
        smartRest = state
        if state.isReadyForNextSet && !didNotifyRestReadyForCurrentRest {
            didNotifyRestReadyForCurrentRest = true
            AppHaptics.success()
            activeStoreRef?.triggerWhoopWorkoutHapticIfEnabled(.restReady)
            pushLiveActivityUpdate(force: true)
        }
    }

    private func appendCompletedSetEntry(_ entry: WorkoutExerciseSetEntry) {
        let exName = selectedExerciseName
        if let idx = recordedExercises.firstIndex(where: { $0.name.lowercased() == exName.lowercased() }) {
            recordedExercises[idx].sets.append(entry)
            lastCompletedSetExerciseId = recordedExercises[idx].id
            lastCompletedSetId = entry.id
        } else {
            let breakdown = buildMuscleBreakdown(primary: selectedMuscle, secondary: selectedSecondaryMuscles)
            let newEx = WorkoutExerciseEntry(
                id: UUID().uuidString,
                name: exName,
                trackingMode: .reps,
                sets: [entry],
                muscleBreakdown: breakdown,
                aiExplanation: nil,
                detectedByAI: false
            )
            recordedExercises.append(newEx)
            lastCompletedSetExerciseId = newEx.id
            lastCompletedSetId = entry.id
        }
    }

    private func attachHrrDropToLastCompletedSet(dropBpm: Int) {
        guard let exId = lastCompletedSetExerciseId,
              let setId = lastCompletedSetId,
              let exIdx = recordedExercises.firstIndex(where: { $0.id == exId }),
              let sIdx = recordedExercises[exIdx].sets.firstIndex(where: { $0.id == setId }) else { return }
        recordedExercises[exIdx].sets[sIdx].vbtTelemetry?.hrrDropBpm = dropBpm
    }

    private func buildMuscleBreakdown(primary: MuscleGroupKind, secondary: [MuscleGroupKind]) -> [MuscleShareEntry] {
        if secondary.isEmpty {
            return [MuscleShareEntry(muscle: primary, sharePct: 100, isPrimary: true)]
        }
        let secShare = max(30 / secondary.count, 10)
        let primShare = max(100 - secShare * secondary.count, 50)
        var out = [MuscleShareEntry(muscle: primary, sharePct: primShare, isPrimary: true)]
        for s in secondary where s != primary {
            out.append(MuscleShareEntry(muscle: s, sharePct: secShare, isPrimary: false))
        }
        return out
    }

    private func inferMuscles(for exerciseName: String) -> (primary: MuscleGroupKind, secondary: [MuscleGroupKind]) {
        let low = exerciseName.folding(options: .diacriticInsensitive, locale: .current).lowercased()
        if low.contains("remo") || low.contains("row") || low.contains("jalon") || low.contains("dominada") || low.contains("pull") {
            return (.dorsales, [.biceps, .espaldaAlta])
        }
        if low.contains("banca") || low.contains("pecho") || low.contains("flexion") || low.contains("fondo") || low.contains("apertura") {
            return (.pectorales, [.triceps, .hombros])
        }
        if low.contains("militar") || low.contains("hombro") || low.contains("lateral") || low.contains("deltoid") {
            return (.hombros, [.triceps])
        }
        if low.contains("curl") || low.contains("bicep") {
            return (.biceps, [.antebrazo])
        }
        if low.contains("tricep") || low.contains("frances") || low.contains("extens") {
            return (.triceps, [])
        }
        if low.contains("sentadilla") || low.contains("squat") || low.contains("zancada") || low.contains("prensa") || low.contains("cuadricep") {
            return (.cuadriceps, [.gluteos, .isquiotibiales])
        }
        if low.contains("peso muerto") || low.contains("deadlift") || low.contains("hip thrust") || low.contains("gluteo") || low.contains("femoral") {
            return (.gluteos, [.isquiotibiales, .lumbares])
        }
        return (.dorsales, [.biceps])
    }

    private func pushLiveActivityUpdate(force: Bool) {
        guard isSessionActive else { return }
        WorkoutLiveActivityManager.shared.startOrUpdate(
            sessionId: sessionId,
            startedAt: startedAt,
            workoutTitle: workoutTitle,
            exerciseName: selectedExerciseName,
            weightKg: selectedWeightKg,
            liveHrBpm: liveHrBpm,
            zoneIndex: liveZoneIndex,
            activeKcal: liveActiveKcal,
            completedSetsCount: totalCompletedSetsCount,
            currentRepCount: currentSetReps.count,
            currentPhaseLabel: currentPhase.displayLabel,
            lastConcentricVelMs: liveConcentricVelMs,
            estimatedRir: liveEstimatedRir,
            avgDepthPct: currentSetReps.isEmpty ? nil : liveDepthPct,
            isResting: smartRest != nil,
            restTargetHrBpm: smartRest?.targetReadyHrBpm,
            restIsReady: smartRest?.isReadyForNextSet ?? false,
            dualWristActive: dualWristFusionActive,
            asymmetryPct: liveAsymmetryPct,
            isPaused: isPaused,
            force: force
        )
    }

    // MARK: - Crash-Safe Pending Archive Persistence

    private func persistLiveDraftArchive(store: ImprovingStore) {
        guard !recordedExercises.isEmpty else { return }
        let iso = store.isoFormatter.string(from: startedAt)
        let arch = PendingLiveVbtArchive(
            sessionId: sessionId,
            dateIso: iso,
            workoutTitle: workoutTitle,
            startedAtEpochSec: Int64(startedAt.timeIntervalSince1970),
            endedAtEpochSec: Int64(Date().timeIntervalSince1970),
            exercises: recordedExercises,
            peakHrBpm: liveHrBpm > 30 ? liveHrBpm : nil,
            activeKcal: liveActiveKcal > 0 ? liveActiveKcal : nil
        )
        storePendingArchive(arch)
    }

    func storePendingArchive(_ arch: PendingLiveVbtArchive) {
        pendingArchives.removeAll { $0.sessionId == arch.sessionId }
        pendingArchives.append(arch)
        if pendingArchives.count > 6 {
            pendingArchives.removeFirst(pendingArchives.count - 6)
        }
        savePendingArchives()
    }

    private func removePendingArchive(sessionId: String) {
        pendingArchives.removeAll { $0.sessionId == sessionId }
        savePendingArchives()
    }

    private func savePendingArchives() {
        if let data = try? JSONEncoder().encode(pendingArchives) {
            UserDefaults.standard.set(data, forKey: Self.pendingArchiveKey)
        }
    }

    private func loadPendingArchives() {
        guard let data = UserDefaults.standard.data(forKey: Self.pendingArchiveKey),
              let decoded = try? JSONDecoder().decode([PendingLiveVbtArchive].self, from: data) else {
            return
        }
        let cutoff = Int64(Date().timeIntervalSince1970) - 24 * 3600
        pendingArchives = decoded.filter { $0.startedAtEpochSec >= cutoff }
    }
}
