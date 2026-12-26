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

    // Current exercise & weight (free-text AI-interpreted — zero forced catalog!)
    var selectedExerciseName: String = "Press banca"
    var selectedWeightKg: Double = 60.0
    var selectedMuscle: MuscleGroupKind = .pectorales
    var selectedSecondaryMuscles: [MuscleGroupKind] = [.triceps, .hombros]
    var activeAiProfile: VbtAiExerciseProfile? = nil
    var isInterpretingExerciseWithAI: Bool = false
    var aiInterpretationStatusText: String? = nil
    var recentCustomExercises: [String] = []

    // Configurable 200 Hz Bilateral Wrist Side & Mid-Set Haptic Target (RIR / Velocity-Loss)
    var whoopWristSide: WhoopWristSide = .left
    var trainingGoal: VbtTrainingGoal = .strength
    var asymmetryHapticAlertEnabled: Bool = true
    var targetVlReachedBannerText: String? = nil

    // Active sensors (200 Hz Bilateral: WHOOP 100 Hz + Apple Watch 100 Hz)
    var isRepDetectionArmed: Bool = false
    var countdownRemainingSec: Int = 0
    var preferredCountdownSec: Int = 3
    var autoDisarmAfterSet: Bool = true
    var whoopImuStreaming: Bool = false
    var whoopPacketsReceived: Int = 0
    var watchMotionActive: Bool = false
    var watchPacketsReceived: Int = 0
    var watchSampleRateHz: Int = 100
    var dualWristFusionActive: Bool = false
    var activeSensorsBadge: String = "Esperando sensor"
    var liveMotionSignalG: Double = 0.0

    // Real-time VBT waveform & rep telemetry
    var currentPhase: StrengthRepPhase = .rest
    var liveWavePoints: [LiveVbtWavePoint] = []
    var currentSetReps: [VbtRepMetric] = []
    var liveConcentricVelMs: Double = 0.0
    var liveDepthPct: Int = 100
    var liveEstimatedRir: Int? = nil
    var livePeakPowerW: Double = 0.0
    var liveVelocityLossPct: Double = 0.0

    // Real-time 200 Hz Bilateral Asymmetry, Phase Lag, Collapse Detector & Smart HRR Rest
    var liveAsymmetryPct: Double? = nil
    var liveAsymmetrySide: String? = nil
    var liveLeftVelMs: Double = 0.0
    var liveRightVelMs: Double = 0.0
    var livePhaseLagMs: Int? = nil
    var liveCollapseRepNumber: Int? = nil
    var liveWeakerSideLabel: String? = nil
    var liveAsymmetryCollapseAlert: String? = nil
    var smartRest: SmartHrrRestState? = nil

    // Load-Velocity Profile & Automatic Daily 1RM (Zero Max Testing!)
    var daily1RmEstimate: VbtDaily1RmEstimate? = nil

    // Recorded exercises & completed sets (with exact workout timestamps + full VbtSetTelemetry!)
    var recordedExercises: [WorkoutExerciseEntry] = []
    var watchReportedCompletedSets: Int = 0

    // Non-tracked internal engines & timers
    @ObservationIgnored private let coordinator = DualWristVbtCoordinator()
    @ObservationIgnored private var tickTask: Task<Void, Never>? = nil
    @ObservationIgnored private var countdownTask: Task<Void, Never>? = nil
    @ObservationIgnored private var aiInterpretTask: Task<Void, Never>? = nil
    @ObservationIgnored private var aiInterpretToken: Int = 0
    @ObservationIgnored private var aiProfileCache: [String: VbtAiExerciseProfile] = [:]
    @ObservationIgnored private var lastSetEndedAt: Date? = nil
    @ObservationIgnored private var lastSetPeakHrBpm: Int = 0
    @ObservationIgnored private var sessionPeakHrBpm: Int = 0
    @ObservationIgnored private var totalPausedSec: TimeInterval = 0
    @ObservationIgnored private var pauseStartedAt: Date? = nil
    @ObservationIgnored private var lastSetVelocityLossPct: Double = 0.0
    @ObservationIgnored private var lastCompletedSetExerciseId: String? = nil
    @ObservationIgnored private var lastCompletedSetId: String? = nil
    @ObservationIgnored private var didNotifyRestReadyForCurrentRest: Bool = false
    @ObservationIgnored private var didNotifyVelocityLossHapticForCurrentSet: Bool = false
    @ObservationIgnored private var didNotifyAsymmetryCollapseForCurrentSet: Bool = false
    @ObservationIgnored private weak var activeStoreRef: ImprovingStore? = nil
    @ObservationIgnored private var terminatedWatchSessionIds: Set<String> = []
    @ObservationIgnored private var lastCapturedRestBeforeSec: Int? = nil
    @ObservationIgnored private var hrSumBpm: Double = 0
    @ObservationIgnored private var hrSampleCount: Int = 0
    @ObservationIgnored private var sessionHrSamples: [TimedBiometricPoint] = []
    @ObservationIgnored private var lastRecordedHrSampleEpoch: TimeInterval = 0
    @ObservationIgnored private var sessionZoneSec6: [Int] = [0, 0, 0, 0, 0, 0]
    @ObservationIgnored private var lastZoneAccumEpoch: TimeInterval = 0
    @ObservationIgnored private var restingHrRef: Double = 54.0
    @ObservationIgnored private var maxHrRef: Double = 190.0

    @ObservationIgnored private(set) var pendingArchives: [PendingLiveVbtArchive] = []
    private static let pendingArchiveKey = "improving.live_vbt_pending_archives.v1"
    private static let aiProfileCacheKey = "improving.live_vbt_ai_profiles.v1"
    private static let whoopWristSideKey = "improving.live_vbt_whoop_wrist_side.v1"
    private static let trainingGoalKey = "improving.live_vbt_training_goal.v1"
    private static let asymmetryHapticKey = "improving.live_vbt_asym_haptic.v1"
    private static let preferredCountdownKey = "improving.live_vbt_countdown_sec.v1"
    private static let autoDisarmKey = "improving.live_vbt_auto_disarm.v1"

    init() {
        loadPendingArchives()
        loadUserPreferencesAndAiCache()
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

        let newSid = sessionId ?? UUID().uuidString
        self.terminatedWatchSessionIds.remove(newSid)
        self.sessionId = newSid
        self.workoutTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Fuerza funcional" : title
        self.startedFromWatch = fromWatch
        self.startedAt = startedAt
        self.isPaused = false
        self.totalPausedSec = 0
        self.pauseStartedAt = nil
        self.sessionPeakHrBpm = 0
        self.countdownTask?.cancel()
        self.countdownTask = nil
        self.countdownRemainingSec = 0
        // Start disarmed by default when `autoDisarmAfterSet` is on so holding the iPhone and sitting down
        // in the machine NEVER triggers phantom reps or locks a bogus horizontal axis!
        self.isRepDetectionArmed = !self.autoDisarmAfterSet
        self.elapsedSeconds = max(Int(Date().timeIntervalSince(startedAt)), 0)
        self.targetWorkoutIdToAttach = attachToWorkoutId
        self.targetWorkoutDateIso = attachDateIso
        self.recordedExercises = []
        self.watchReportedCompletedSets = 0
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
        self.liveLeftVelMs = 0.0
        self.liveRightVelMs = 0.0
        self.livePhaseLagMs = nil
        self.liveCollapseRepNumber = nil
        self.liveWeakerSideLabel = nil
        self.liveAsymmetryCollapseAlert = nil
        self.targetVlReachedBannerText = nil
        self.smartRest = nil
        self.lastSetEndedAt = nil
        self.lastCapturedRestBeforeSec = nil
        self.lastCompletedSetExerciseId = nil
        self.lastCompletedSetId = nil
        self.didNotifyRestReadyForCurrentRest = false
        self.didNotifyVelocityLossHapticForCurrentSet = false
        self.didNotifyAsymmetryCollapseForCurrentSet = false
        self.activeStoreRef = store
        if store.liveBleTelemetry.isLiveOpticalStreaming {
            store.stopWhoopOpticalMonitor()
        }
        if store.liveBiofeedback.vagalActive { store.stopVagalResonanceSession() }
        if store.liveBiofeedback.orthoActive { store.cancelOrthostaticTest() }
        if store.liveBiofeedback.cardioActive { store.stopCardioZoneCoach() }
        self.whoopPacketsReceived = 0
        self.watchPacketsReceived = 0
        self.liveMotionSignalG = 0.0
        self.hrSumBpm = 0
        self.hrSampleCount = 0
        self.liveActiveKcal = 0
        self.liveHrBpm = store.activeLiveBandHrBpm ?? store.currentDaySummary?.liveHrBpm ?? 0

        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: store.userProfile, observedPeakHrBpm: store.observedPeakHrBpm90d)
        self.restingHrRef = store.restingHrBpm > 30 ? store.restingHrBpm : norms.restingHrExpected
        self.maxHrRef = Double(max(norms.maxHrBpm, 145))

        refreshRecentCustomExercises(from: store)
        let profile = resolveCachedOrLocalProfile(for: selectedExerciseName)
        applyAiProfileLocally(profile, updateWeightIfExtracted: false, updateGoalIfSuggested: false, store: store)

        coordinator.resetSession()
        coordinator.setCountingArmed(self.isRepDetectionArmed)
        coordinator.configure(
            exerciseName: selectedExerciseName,
            weightKg: selectedWeightKg,
            userBodyMassKg: store.userProfile.weightKg,
            whoopPlacement: store.effectiveWhoopPlacement,
            whoopWristSide: whoopWristSide,
            aiProfile: activeAiProfile
        )
        recomputeDaily1RmEstimate(store: store)

        self.isSessionActive = true
        ensureWhoopImuStreamingIfConnected(store: store)
        startClockAndRestTicker(store: store)
        pushLiveActivityUpdate(force: true)
    }

    func handleWatchLiveStarted(_ payload: WatchLiveWorkoutPayload, store: ImprovingStore) {
        guard payload.isStrength else { return }
        terminatedWatchSessionIds.remove(payload.sessionId)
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
        guard payload.isStrength else { return }
        guard !terminatedWatchSessionIds.contains(payload.sessionId) else { return }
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
        let now = Date()
        let pauseStateChanged = (payload.isPaused != isPaused)
        if pauseStateChanged {
            if payload.isPaused {
                pauseStartedAt = now
            } else if let pStart = pauseStartedAt {
                totalPausedSec += max(now.timeIntervalSince(pStart), 0)
                pauseStartedAt = nil
            }
            isPaused = payload.isPaused
        }
        if !payload.isPaused {
            elapsedSeconds = max(payload.elapsedSec, elapsedSeconds)
        }
        if payload.activeKcal > liveActiveKcal {
            liveActiveKcal = payload.activeKcal
        }
        if payload.liveHrBpm > 30 {
            updateLiveHeartRate(payload.liveHrBpm, zoneOverride: payload.liveZoneIndex)
        }
        // Mirror Watch exercise switch & completed set count into iPhone VBT UI and Live Activity
        var watchMetaChanged = false
        if let watchEx = payload.currentExerciseName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !watchEx.isEmpty,
           watchEx.lowercased() != selectedExerciseName.lowercased() {
            selectedExerciseName = watchEx
            watchMetaChanged = true
        }
        if payload.completedSetsCount > watchReportedCompletedSets {
            watchReportedCompletedSets = payload.completedSetsCount
            watchMetaChanged = true
        }

        let decodedBatch = payload.decodedMotionSamples()
        if !decodedBatch.isEmpty && !isPaused {
            watchPacketsReceived += 1
            let sr = payload.effectiveMotionSampleRateHz
            if sr > 0 { watchSampleRateHz = sr }
            let samples = decodedBatch.map {
                SingleWristVbtProcessor.InputSample(
                    timestampSec: $0.t,
                    ax: $0.ax, ay: $0.ay, az: $0.az,
                    gx: $0.gx, gy: $0.gy, gz: $0.gz
                )
            }
            let result = coordinator.ingestWatchSamples(samples, sampleRateHz: watchSampleRateHz)
            refreshTelemetryFromCoordinator(newReps: result.newRepCount, shouldAutoClose: result.shouldAutoClose, store: store)
        } else {
            refreshSensorStatusBadges()
            // Never flood ActivityKit with `force: true` on every paused telemetry packet!
            pushLiveActivityUpdate(force: pauseStateChanged || watchMetaChanged)
        }
    }

    func handleWatchLiveEnded(_ payload: WatchLiveWorkoutPayload, store: ImprovingStore) {
        terminatedWatchSessionIds.insert(payload.sessionId)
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
                peakHrBpm: sessionPeakHrBpm > 30 ? sessionPeakHrBpm : (liveHrBpm > 30 ? liveHrBpm : nil),
                activeKcal: liveActiveKcal > 0 ? liveActiveKcal : nil
            )
            storePendingArchive(arch)
        }

        isSessionActive = false
        watchReportedCompletedSets = 0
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
        guard isSessionActive else {
            WorkoutLiveActivityManager.shared.endAll()
            return
        }
        pushLiveActivityUpdate(force: true)
    }

    private func resetLiveSetIndicators() {
        liveConcentricVelMs = 0.0
        liveDepthPct = 100
        liveEstimatedRir = nil
        livePeakPowerW = 0.0
        liveVelocityLossPct = 0.0
        liveLeftVelMs = 0.0
        liveRightVelMs = 0.0
        liveAsymmetryPct = nil
        liveAsymmetrySide = nil
        livePhaseLagMs = nil
        liveCollapseRepNumber = nil
        liveWeakerSideLabel = nil
        liveAsymmetryCollapseAlert = nil
        targetVlReachedBannerText = nil
        didNotifyVelocityLossHapticForCurrentSet = false
        didNotifyAsymmetryCollapseForCurrentSet = false
    }

    /// Starts a clean new set with a setup countdown (default 3 s) so the user can put the phone down,
    /// sit into the machine, and grip the handles while the 6-axis filter locks posture gravity cleanly.
    func startSetWithCountdown(store: ImprovingStore) {
        countdownTask?.cancel()
        countdownTask = nil
        if !currentSetReps.isEmpty {
            closeCurrentSetIfNeeded(store: store)
        }
        // Keep disarmed during countdown so posture/gravity calibrates cleanly without counting setup motion
        isRepDetectionArmed = false
        coordinator.resetSet(keepWaveHistory: false)
        coordinator.setCountingArmed(false)
        liveWavePoints = []
        currentSetReps = []
        currentPhase = .rest
        resetLiveSetIndicators()

        let secs = preferredCountdownSec
        if secs <= 0 {
            armForLiveSetNow(store: store)
            return
        }

        countdownRemainingSec = secs
        AppHaptics.selection()
        store.triggerWhoopWorkoutHapticIfEnabled(.pulseSoft)

        countdownTask = Task { @MainActor [weak self, weak store] in
            var remaining = secs
            while remaining > 0 && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled else { return }
                remaining -= 1
                self.countdownRemainingSec = remaining
                if remaining > 0 {
                    AppHaptics.selection()
                }
            }
            guard let self, let store, !Task.isCancelled, self.isSessionActive else { return }
            self.countdownTask = nil
            self.armForLiveSetNow(store: store)
        }
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdownRemainingSec = 0
        isRepDetectionArmed = false
        coordinator.setCountingArmed(false)
        AppHaptics.selection()
    }

    private func armForLiveSetNow(store: ImprovingStore) {
        countdownRemainingSec = 0
        coordinator.resetSet(keepWaveHistory: false)
        coordinator.setCountingArmed(true)
        isRepDetectionArmed = true
        liveWavePoints = []
        currentPhase = .rest
        resetLiveSetIndicators()
        AppHaptics.success()
        store.triggerWhoopWorkoutHapticIfEnabled(.doubleTap)
        pushLiveActivityUpdate(force: true)
    }

    func setPreferredCountdownSec(_ sec: Int) {
        let clamped = [0, 3, 5].contains(sec) ? sec : 3
        preferredCountdownSec = clamped
        UserDefaults.standard.set(clamped, forKey: Self.preferredCountdownKey)
        AppHaptics.selection()
    }

    func setAutoDisarmAfterSet(_ enabled: Bool, store: ImprovingStore) {
        autoDisarmAfterSet = enabled
        UserDefaults.standard.set(enabled, forKey: Self.autoDisarmKey)
        if !enabled && !isRepDetectionArmed && countdownRemainingSec == 0 {
            setRepDetectionArmed(true, store: store)
        }
        AppHaptics.selection()
    }

    /// Arms or pauses automatic rep counting while walking between machines or changing plates
    /// without stopping HR, clock, or 6-axis gravity tracking.
    func setRepDetectionArmed(_ armed: Bool, store: ImprovingStore) {
        countdownTask?.cancel()
        countdownTask = nil
        countdownRemainingSec = 0
        guard isRepDetectionArmed != armed else { return }
        if !armed && !currentSetReps.isEmpty {
            closeCurrentSetIfNeeded(store: store)
        }
        if armed {
            coordinator.resetSet(keepWaveHistory: false)
            liveWavePoints = []
            resetLiveSetIndicators()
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
        let prevWeightKg = recordedExercises[exIdx].sets[sIdx].weightKg
        recordedExercises[exIdx].sets[sIdx].weightKg = cleanWeight
        recordedExercises[exIdx].sets[sIdx].reps = cleanReps
        if var telem = recordedExercises[exIdx].sets[sIdx].vbtTelemetry,
           prevWeightKg >= 2.0, cleanWeight >= 2.0, abs(prevWeightKg - cleanWeight) > 0.01 {
            let ratio = cleanWeight / prevWeightKg
            telem.meanPowerW = (telem.meanPowerW * ratio).rounded()
            telem.peakPowerW = (telem.peakPowerW * ratio).rounded()
            telem.totalWorkJ = (telem.totalWorkJ * ratio).rounded()
            telem.reps = telem.reps.map { rep in
                var r = rep
                r.peakPowerW = (r.peakPowerW * ratio).rounded()
                r.meanPowerW = (r.meanPowerW * ratio).rounded()
                return r
            }
            recordedExercises[exIdx].sets[sIdx].vbtTelemetry = telem
        }
        recomputeDaily1RmEstimate(store: store)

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
        guard !isPaused else { return }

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

    // MARK: - AI Free-Text Exercise Interpreter, Wrist Side & Velocity-Loss Goal

    func toggleWhoopWristSide(store: ImprovingStore) {
        whoopWristSide = whoopWristSide.toggled
        UserDefaults.standard.set(whoopWristSide.rawValue, forKey: Self.whoopWristSideKey)
        coordinator.configure(
            exerciseName: selectedExerciseName,
            weightKg: selectedWeightKg,
            userBodyMassKg: store.userProfile.weightKg,
            whoopPlacement: store.effectiveWhoopPlacement,
            whoopWristSide: whoopWristSide,
            aiProfile: activeAiProfile
        )
        AppHaptics.selection()
    }

    func setTrainingGoal(_ goal: VbtTrainingGoal, store: ImprovingStore) {
        trainingGoal = goal
        UserDefaults.standard.set(goal.rawValue, forKey: Self.trainingGoalKey)
        // Re-arm velocity-loss haptic if the user raises the target mid-set (e.g. from -20% to -30%)
        if liveVelocityLossPct < goal.targetVelocityLossPct {
            didNotifyVelocityLossHapticForCurrentSet = false
            targetVlReachedBannerText = nil
        }
        recomputeDaily1RmEstimate(store: store)
        AppHaptics.selection()
    }

    func setAsymmetryHapticAlertEnabled(_ enabled: Bool) {
        asymmetryHapticAlertEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.asymmetryHapticKey)
        AppHaptics.selection()
    }

    func applySuggestedLoad(store: ImprovingStore) {
        guard let est = daily1RmEstimate else { return }
        configureExercise(name: selectedExerciseName, weightKg: est.suggestedLoadKg, store: store)
        AppHaptics.success()
    }

    /// Interprets ANY free-text exercise name or natural sentence (e.g. "Press inclinado en máquina convergente 70kg hipertrofia")
    /// using live Gemini AI (with instant local biomechanical preview + persistent cache).
    func interpretExerciseWithAI(query: String, store: ImprovingStore, forceRefresh: Bool = false) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // 1. Instant local / cached profile so the 200 Hz sensor DSP is ready immediately (< 1 ms)
        let localPreview = GeminiCoachService.interpretLiveVbtExerciseLocally(trimmed)
        let cacheKey = VbtLoadVelocityEngine.normalizeExerciseKey(localPreview.canonicalName)
        let changedExercise = VbtLoadVelocityEngine.normalizeExerciseKey(localPreview.canonicalName)
            != VbtLoadVelocityEngine.normalizeExerciseKey(selectedExerciseName)
        if changedExercise {
            if !currentSetReps.isEmpty {
                closeCurrentSetIfNeeded(store: store)
            }
            resetLiveSetIndicators()
        }

        if !forceRefresh, let cached = aiProfileCache[cacheKey], cached.usedLiveAI {
            var hydrated = cached
            if let extractedW = localPreview.extractedWeightKg {
                hydrated.extractedWeightKg = extractedW
            }
            applyAiProfileLocally(
                hydrated,
                updateWeightIfExtracted: localPreview.extractedWeightKg != nil,
                updateGoalIfSuggested: trimmed.lowercased().contains("fuerza")
                    || trimmed.lowercased().contains("hipertrofia")
                    || trimmed.lowercased().contains("potencia")
                    || trimmed.lowercased().contains("fallo"),
                store: store
            )
            aiInterpretationStatusText = "Perfil IA en caché · MVT \(String(format: "%.2f", hydrated.mvtMs)) m/s"
            return
        }

        let explicitGoalMentioned = trimmed.lowercased().contains("fuerza")
            || trimmed.lowercased().contains("hipertrofia")
            || trimmed.lowercased().contains("potencia")
            || trimmed.lowercased().contains("fallo")
            || trimmed.lowercased().contains("explosiv")

        applyAiProfileLocally(
            localPreview,
            updateWeightIfExtracted: localPreview.extractedWeightKg != nil,
            updateGoalIfSuggested: explicitGoalMentioned,
            store: store
        )

        // 2. Async Live Gemini AI refinement (if cloud AI is enabled & key/keyless available)
        aiInterpretTask?.cancel()
        aiInterpretToken += 1
        let token = aiInterpretToken
        let apiKey = store.geminiApiKey
        let model = store.selectedGeminiModel
        let allowCloud = store.effectiveCloudAIAllowed
        let allowKeyless = store.coachAIEngine.allowsCloudGemini && store.allowKeylessAIFallback

        guard allowCloud && (!apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || allowKeyless) else {
            aiInterpretationStatusText = "Perfil biomecánico local · MVT \(String(format: "%.2f", localPreview.mvtMs)) m/s"
            return
        }

        isInterpretingExerciseWithAI = true
        aiInterpretationStatusText = "Interpretando biomecánica con IA…"

        aiInterpretTask = Task { @MainActor [weak self, weak store] in
            let profile = await GeminiCoachService.shared.interpretLiveVbtExerciseWithAI(
                exerciseQuery: trimmed,
                apiKey: apiKey,
                selectedModel: model,
                allowCloudAI: allowCloud,
                allowKeylessFallback: allowKeyless
            )
            guard let self, let store, self.aiInterpretToken == token, !Task.isCancelled else { return }
            self.isInterpretingExerciseWithAI = false
            self.cacheAiProfile(profile)
            self.applyAiProfileLocally(
                profile,
                updateWeightIfExtracted: profile.extractedWeightKg != nil,
                updateGoalIfSuggested: explicitGoalMentioned,
                store: store
            )
            self.aiInterpretationStatusText = profile.usedLiveAI
                ? "Interpretado por IA · MVT \(String(format: "%.2f", profile.mvtMs)) m/s"
                : "Perfil biomecánico local · MVT \(String(format: "%.2f", profile.mvtMs)) m/s"
            AppHaptics.selection()
        }
    }

    private func applyAiProfileLocally(
        _ profile: VbtAiExerciseProfile,
        updateWeightIfExtracted: Bool,
        updateGoalIfSuggested: Bool,
        store: ImprovingStore
    ) {
        activeAiProfile = profile
        selectedExerciseName = profile.canonicalName
        if updateWeightIfExtracted, let w = profile.extractedWeightKg, w >= 0 {
            selectedWeightKg = max((w * 2.0).rounded() / 2.0, 0.0)
        }
        if updateGoalIfSuggested {
            trainingGoal = profile.suggestedGoal
            UserDefaults.standard.set(trainingGoal.rawValue, forKey: Self.trainingGoalKey)
        }
        if let prim = profile.muscleBreakdown.first(where: \.isPrimary)?.muscle ?? profile.muscleBreakdown.first?.muscle {
            selectedMuscle = prim
            selectedSecondaryMuscles = profile.muscleBreakdown.filter { $0.muscle != prim }.map(\.muscle)
        }
        coordinator.configure(
            exerciseName: selectedExerciseName,
            weightKg: selectedWeightKg,
            userBodyMassKg: store.userProfile.weightKg,
            whoopPlacement: store.effectiveWhoopPlacement,
            whoopWristSide: whoopWristSide,
            aiProfile: profile
        )
        recomputeDaily1RmEstimate(store: store)
        pushLiveActivityUpdate(force: true)
    }

    func configureExercise(
        name: String,
        weightKg: Double,
        muscle: MuscleGroupKind? = nil,
        secondaryMuscles: [MuscleGroupKind]? = nil,
        store: ImprovingStore
    ) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty ? selectedExerciseName : trimmed
        let changedExercise = VbtLoadVelocityEngine.normalizeExerciseKey(resolvedName)
            != VbtLoadVelocityEngine.normalizeExerciseKey(selectedExerciseName)
        if changedExercise {
            if !currentSetReps.isEmpty {
                closeCurrentSetIfNeeded(store: store)
            }
            resetLiveSetIndicators()
        }

        selectedExerciseName = resolvedName
        selectedWeightKg = max((weightKg * 2.0).rounded() / 2.0, 0.0)

        let resolvedProfile = resolveCachedOrLocalProfile(for: resolvedName)
        activeAiProfile = resolvedProfile

        if let m = muscle {
            selectedMuscle = m
            selectedSecondaryMuscles = secondaryMuscles ?? []
        } else if let prim = resolvedProfile.muscleBreakdown.first(where: \.isPrimary)?.muscle ?? resolvedProfile.muscleBreakdown.first?.muscle {
            selectedMuscle = prim
            selectedSecondaryMuscles = resolvedProfile.muscleBreakdown.filter { $0.muscle != prim }.map(\.muscle)
        } else {
            let inferred = inferMuscles(for: resolvedName)
            selectedMuscle = inferred.primary
            selectedSecondaryMuscles = inferred.secondary
        }

        coordinator.configure(
            exerciseName: selectedExerciseName,
            weightKg: selectedWeightKg,
            userBodyMassKg: store.userProfile.weightKg,
            whoopPlacement: store.effectiveWhoopPlacement,
            whoopWristSide: whoopWristSide,
            aiProfile: activeAiProfile
        )
        recomputeDaily1RmEstimate(store: store)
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

    // MARK: - Load-Velocity Profile & Automatic Daily 1RM Recomputation

    func recomputeDaily1RmEstimate(store: ImprovingStore) {
        let profile = activeAiProfile ?? resolveCachedOrLocalProfile(for: selectedExerciseName)
        let targetKey = VbtLoadVelocityEngine.normalizeExerciseKey(selectedExerciseName)
        let todayIso = store.isoFormatter.string(from: startedAt)

        // 1. Collect today's completed sets for this exercise (live session + any earlier today workouts)
        var todayPoints: [VbtLoadVelocityEngine.ObservedSetPoint] = []
        var setCounter = 0
        for ex in recordedExercises where VbtLoadVelocityEngine.normalizeExerciseKey(ex.name) == targetKey {
            for s in ex.sets where s.completed {
                if let t = s.vbtTelemetry {
                    setCounter += 1
                    let bestV = max(t.firstRepVelMs, t.reps.map(\.concentricMeanVelMs).max() ?? t.meanConcentricVelMs)
                    todayPoints.append(VbtLoadVelocityEngine.ObservedSetPoint(
                        loadKg: s.weightKg,
                        bestVelMs: bestV,
                        setNumber: setCounter,
                        isFromToday: true
                    ))
                }
            }
        }
        if let todaySummary = store.realHistory[todayIso] {
            for wk in todaySummary.workouts {
                for ex in (wk.loggedExercises ?? []) where VbtLoadVelocityEngine.normalizeExerciseKey(ex.name) == targetKey {
                    for s in ex.sets where s.completed {
                        if let t = s.vbtTelemetry {
                            // Avoid double-counting if already present in recordedExercises
                            let alreadyInLive = recordedExercises.contains { rEx in
                                rEx.sets.contains { $0.id == s.id }
                            }
                            if !alreadyInLive {
                                setCounter += 1
                                let bestV = max(t.firstRepVelMs, t.reps.map(\.concentricMeanVelMs).max() ?? t.meanConcentricVelMs)
                                todayPoints.append(VbtLoadVelocityEngine.ObservedSetPoint(
                                    loadKg: s.weightKg,
                                    bestVelMs: bestV,
                                    setNumber: setCounter,
                                    isFromToday: true
                                ))
                            }
                        }
                    }
                }
            }
        }

        // 2. Collect historical VBT sets (prior 90 days) for baseline 1RM comparison
        var historicalPoints: [VbtLoadVelocityEngine.ObservedSetPoint] = []
        for (iso, day) in store.realHistory where iso != todayIso {
            for wk in day.workouts {
                for ex in (wk.loggedExercises ?? []) where VbtLoadVelocityEngine.normalizeExerciseKey(ex.name) == targetKey {
                    for s in ex.sets where s.completed {
                        if let t = s.vbtTelemetry {
                            let bestV = max(t.firstRepVelMs, t.reps.map(\.concentricMeanVelMs).max() ?? t.meanConcentricVelMs)
                            historicalPoints.append(VbtLoadVelocityEngine.ObservedSetPoint(
                                loadKg: s.weightKg,
                                bestVelMs: bestV,
                                setNumber: historicalPoints.count + 1,
                                isFromToday: false
                            ))
                        }
                    }
                }
            }
        }

        // 3. Today's CNS Readiness from WHOOP / Dual Fusion recovery + 14-day HRV delta
        let recScore = store.validRecoveryPct(for: store.currentDaySummary)
        let hrvDeltaPct: Double? = {
            guard let todayHrv = store.currentDaySummary?.hrvMs, todayHrv > 5 else { return nil }
            let recentHrvs: [Double] = store.realHistory.values
                .sorted { $0.dateIso > $1.dateIso }
                .prefix(15)
                .compactMap { day in
                    guard day.dateIso != todayIso, let h = day.hrvMs, h > 5 else { return nil }
                    return h
                }
            guard !recentHrvs.isEmpty else { return nil }
            let avgHrv = recentHrvs.reduce(0, +) / Double(recentHrvs.count)
            guard avgHrv > 5 else { return nil }
            return ((todayHrv - avgHrv) / avgHrv) * 100.0
        }()

        daily1RmEstimate = VbtLoadVelocityEngine.computeDaily1RmEstimate(
            exerciseName: selectedExerciseName,
            profile: profile,
            todaySets: todayPoints,
            historicalSets: historicalPoints,
            currentLoadKg: selectedWeightKg,
            userBodyMassKg: store.userProfile.weightKg,
            recoveryScore: recScore,
            hrvDeltaPct: hrvDeltaPct,
            goal: trainingGoal
        )
    }

    private func refreshRecentCustomExercises(from store: ImprovingStore) {
        var seen: Set<String> = []
        var names: [String] = []
        let sortedDays = store.realHistory.values.sorted { $0.dateIso > $1.dateIso }.prefix(45)
        for day in sortedDays {
            for wk in day.workouts {
                for ex in (wk.loggedExercises ?? []) {
                    let clean = ex.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { continue }
                    let key = VbtLoadVelocityEngine.normalizeExerciseKey(clean)
                    if seen.insert(key).inserted {
                        names.append(clean)
                        if names.count >= 12 { break }
                    }
                }
                if names.count >= 12 { break }
            }
            if names.count >= 12 { break }
        }
        for cached in aiProfileCache.values where names.count < 12 {
            let key = VbtLoadVelocityEngine.normalizeExerciseKey(cached.canonicalName)
            if seen.insert(key).inserted {
                names.append(cached.canonicalName)
            }
        }
        recentCustomExercises = names
    }

    private func resolveCachedOrLocalProfile(for name: String) -> VbtAiExerciseProfile {
        let key = VbtLoadVelocityEngine.normalizeExerciseKey(name)
        if let cached = aiProfileCache[key] {
            return cached
        }
        return GeminiCoachService.interpretLiveVbtExerciseLocally(name)
    }

    private func cacheAiProfile(_ profile: VbtAiExerciseProfile) {
        let key = VbtLoadVelocityEngine.normalizeExerciseKey(profile.canonicalName)
        aiProfileCache[key] = profile
        if aiProfileCache.count > 80 {
            let keysToDrop = Array(aiProfileCache.keys.prefix(aiProfileCache.count - 80))
            for k in keysToDrop { aiProfileCache.removeValue(forKey: k) }
        }
        if let data = try? JSONEncoder().encode(aiProfileCache) {
            UserDefaults.standard.set(data, forKey: Self.aiProfileCacheKey)
        }
    }

    private func loadUserPreferencesAndAiCache() {
        if let rawSide = UserDefaults.standard.string(forKey: Self.whoopWristSideKey),
           let parsed = WhoopWristSide(rawValue: rawSide) {
            whoopWristSide = parsed
        }
        if let rawGoal = UserDefaults.standard.string(forKey: Self.trainingGoalKey),
           let parsed = VbtTrainingGoal(rawValue: rawGoal) {
            trainingGoal = parsed
        }
        if UserDefaults.standard.object(forKey: Self.asymmetryHapticKey) != nil {
            asymmetryHapticAlertEnabled = UserDefaults.standard.bool(forKey: Self.asymmetryHapticKey)
        }
        if UserDefaults.standard.object(forKey: Self.preferredCountdownKey) != nil {
            let saved = UserDefaults.standard.integer(forKey: Self.preferredCountdownKey)
            if [0, 3, 5].contains(saved) { preferredCountdownSec = saved }
        }
        if UserDefaults.standard.object(forKey: Self.autoDisarmKey) != nil {
            autoDisarmAfterSet = UserDefaults.standard.bool(forKey: Self.autoDisarmKey)
        }
        if let data = UserDefaults.standard.data(forKey: Self.aiProfileCacheKey),
           let decoded = try? JSONDecoder().decode([String: VbtAiExerciseProfile].self, from: data) {
            aiProfileCache = decoded
        }
    }

    // MARK: - Set Completion & Manual Controls

    /// Finalizes the active in-progress VBT set (auto-called after 3.2 s stillness or via manual tap).
    @discardableResult
    func closeCurrentSetIfNeeded(store: ImprovingStore) -> WorkoutExerciseSetEntry? {
        guard let closed = coordinator.closeCurrentSet(
            restBeforeSec: lastCapturedRestBeforeSec,
            targetVelocityLossPct: trainingGoal.targetVelocityLossPct,
            aiProfileNote: activeAiProfile?.biomechanicalCue
        ) else {
            return nil
        }

        let workoutStartEp = Int64(startedAt.timeIntervalSince1970)
        let relStart = max(Int(closed.startedAtSec - workoutStartEp), 0)
        let relEnd = max(Int(closed.endedAtSec - workoutStartEp), relStart + 1)

        var entry = WorkoutExerciseSetEntry(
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
        // Immediately recompute Daily 1RM & Load-Velocity Profile with this newly closed set and persist it on the set!
        recomputeDaily1RmEstimate(store: store)
        if let est = daily1RmEstimate {
            attachDaily1RmSnapshotToLastCompletedSet(est)
            entry.vbtTelemetry?.dailyEstimated1RmKg = est.daily1RmKg
            entry.vbtTelemetry?.baseline1RmKg = est.baseline1RmKg
            entry.vbtTelemetry?.readinessDeltaPct = est.deltaVsBaselinePct
            entry.vbtTelemetry?.suggestedNextWeightKg = est.suggestedLoadKg
            entry.vbtTelemetry?.loadSuggestionSummary = "\(est.recommendationHeadline) · \(est.recommendationDetail)"
        }
        lastCapturedRestBeforeSec = nil

        // Reset live rep accumulators and start Phase 3 Smart HRR Rest!
        currentSetReps = []
        currentPhase = .rest
        liveVelocityLossPct = closed.telemetry.velocityLossPct
        liveEstimatedRir = closed.telemetry.estimatedRir
        liveDepthPct = closed.telemetry.avgDepthPct
        liveConcentricVelMs = closed.telemetry.meanConcentricVelMs
        livePeakPowerW = closed.telemetry.peakPowerW
        liveLeftVelMs = closed.telemetry.leftMeanVelMs ?? 0.0
        liveRightVelMs = closed.telemetry.rightMeanVelMs ?? 0.0
        livePhaseLagMs = closed.telemetry.avgPhaseLagMs
        liveCollapseRepNumber = closed.telemetry.collapseRepNumber
        liveWeakerSideLabel = closed.telemetry.weakerSideLabel
        liveAsymmetryCollapseAlert = closed.telemetry.asymmetryAlertMessage
        targetVlReachedBannerText = nil

        let now = Date()
        lastSetEndedAt = now
        lastSetPeakHrBpm = max(closed.telemetry.peakHrBpm ?? 0, liveHrBpm)
        lastSetVelocityLossPct = closed.telemetry.velocityLossPct
        didNotifyRestReadyForCurrentRest = false
        didNotifyVelocityLossHapticForCurrentSet = false
        didNotifyAsymmetryCollapseForCurrentSet = false
        updateSmartRestState(now: now)

        // Auto-disarm right after saving the set so standing up, putting down the handles, or picking up
        // the iPhone to inspect metrics NEVER counts phantom reps!
        if autoDisarmAfterSet {
            isRepDetectionArmed = false
            coordinator.setCountingArmed(false)
        }

        persistLiveDraftArchive(store: store)
        refreshRecentCustomExercises(from: store)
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
        let openPause = pauseStartedAt.map { max(endDate.timeIntervalSince($0), 0) } ?? 0
        let finalPaused = totalPausedSec + openPause
        let wallSec = max(Int(endDate.timeIntervalSince(startedAt).rounded()), 60)
        let activeSec = max(Int((endDate.timeIntervalSince(startedAt) - finalPaused).rounded()), elapsedSeconds, 60)
        let durMin = max(Int((Double(activeSec) / 60.0).rounded()), 1)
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
        terminatedWatchSessionIds.insert(savedSessionId)
        isSessionActive = false
        watchReportedCompletedSets = 0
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

        // Case C: Create a brand-new Strength workout entry in today's realHistory with full VBT exercises + real HR telemetry!
        let rangeStr = "\(AppFormatters.hhmmString(from: startDateCopy)) - \(AppFormatters.hhmmString(from: endDate))"
        let resolvedSourceName: String = {
            if store.whoopConnected || whoopPacketsReceived > 0 {
                return startedFromWatch ? "Apple Watch + WHOOP VBT" : "WHOOP VBT"
            }
            if store.helioConnected {
                return startedFromWatch ? "Apple Watch + Amazfit Helio Strap" : "Amazfit Helio Strap"
            }
            return startedFromWatch ? "Apple Watch" : "Improving Fuerza"
        }()
        let capturedHrSamples: [TimedBiometricPoint]? = sessionHrSamples.count >= 2 ? sessionHrSamples : nil
        let capturedZones: [Int]? = sessionZoneSec6.reduce(0, +) > 0 ? sessionZoneSec6 : nil
        let capturedPeakHr: Int? = sessionPeakHrBpm > 30 ? sessionPeakHrBpm : nil
        let capturedMinHr: Int? = sessionHrSamples.map(\.value).min().map { Int($0.rounded()) }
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
            activeDurationSec: activeSec,
            totalDurationSec: wallSec,
            minHrBpm: capturedMinHr,
            maxHrBpm: capturedPeakHr,
            sourceName: resolvedSourceName,
            hrZoneSeconds6: capturedZones,
            hrSamples: capturedHrSamples
        )
        sessionHrSamples.removeAll(keepingCapacity: false)
        lastRecordedHrSampleEpoch = 0
        sessionZoneSec6 = [0, 0, 0, 0, 0, 0]
        lastZoneAccumEpoch = 0
        store.updateWorkout(newWk, originalDateIso: iso)
        store.saveWorkoutExercises(workoutId: newWk.id, dateIso: iso, exercises: exercisesToSave)
        if let saved = store.realHistory[iso]?.workouts.first(where: { $0.id == newWk.id }) {
            store.notifySingleFinishedWorkoutIfEligible(saved, dateIso: iso)
            return saved
        }
        return newWk
    }

    func discardLiveSession(store: ImprovingStore) {
        terminatedWatchSessionIds.insert(sessionId)
        stopWhoopImuStream(store: store)
        stopTicker()
        countdownTask?.cancel()
        countdownTask = nil
        countdownRemainingSec = 0
        removePendingArchive(sessionId: sessionId)
        isSessionActive = false
        watchReportedCompletedSets = 0
        smartRest = nil
        currentSetReps = []
        liveWavePoints = []
        aiInterpretTask?.cancel()
        aiInterpretTask = nil
        isInterpretingExerciseWithAI = false
        daily1RmEstimate = nil
        liveAsymmetryCollapseAlert = nil
        targetVlReachedBannerText = nil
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
        let nextPhase = primary.currentPhase
        if currentPhase != nextPhase { currentPhase = nextPhase }
        liveWavePoints = primary.liveWaveBuffer
        if currentSetReps.count != primary.currentSetReps.count || newReps > 0 {
            currentSetReps = primary.currentSetReps
        }
        let nextLeft = coordinator.liveLeftVelMs
        if liveLeftVelMs != nextLeft { liveLeftVelMs = nextLeft }
        let nextRight = coordinator.liveRightVelMs
        if liveRightVelMs != nextRight { liveRightVelMs = nextRight }
        let nextMotion = (primary.liveLinearAccelG * 100.0).rounded() / 100.0
        if liveMotionSignalG != nextMotion { liveMotionSignalG = nextMotion }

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
                liveAsymmetryCollapseAlert = nil
                targetVlReachedBannerText = nil
            }
        }

        if let lastRep = currentSetReps.last {
            liveConcentricVelMs = lastRep.concentricMeanVelMs
            liveDepthPct = lastRep.depthPct
            liveVelocityLossPct = lastRep.velocityLossPct
            livePeakPowerW = max(livePeakPowerW, lastRep.peakPowerW)

            // Configurable Mid-Set Haptic RIR / Velocity-Loss Target (WHOOP cmd 79)
            let targetVl = trainingGoal.targetVelocityLossPct
            if lastRep.velocityLossPct >= targetVl, currentSetReps.count >= 2, !didNotifyVelocityLossHapticForCurrentSet {
                didNotifyVelocityLossHapticForCurrentSet = true
                targetVlReachedBannerText = "\(trainingGoal.hapticAlertTitle) — Cierra serie"
                AppHaptics.warning()
                store.triggerWhoopWorkoutHapticIfEnabled(.velocityLossAlert)
            }

            let cls = VbtSetInterpreter.classifyStimulus(velocityLossPct: lastRep.velocityLossPct, repCount: currentSetReps.count)
            liveEstimatedRir = cls.rir

            if let asym = lastRep.asymmetryPct {
                liveAsymmetryPct = asym
                liveAsymmetrySide = abs(asym) <= 5.5 ? "Equilibrado" : (asym > 0 ? "Derecha" : "Izquierda")
            }
            livePhaseLagMs = coordinator.currentSetLatestPhaseLagMs
            liveCollapseRepNumber = coordinator.currentSetCollapseRep
            liveWeakerSideLabel = coordinator.currentSetWeakerSide

            // Real-time unilateral arm collapse prevention alert + optional WHOOP haptic!
            if let cRep = liveCollapseRepNumber,
               let weak = liveWeakerSideLabel,
               (activeAiProfile?.isBilateral ?? true) {
                let pctTxt = liveAsymmetryPct.map { String(format: "%.0f %%", abs($0)) } ?? ""
                let lagTxt = livePhaseLagMs.map { abs($0) >= 20 ? " · \(abs($0)) ms" : "" } ?? ""
                liveAsymmetryCollapseAlert = "Brazo \(weak.lowercased()) cede desde Rep \(cRep) (−\(pctTxt)\(lagTxt))"
                if asymmetryHapticAlertEnabled && !didNotifyAsymmetryCollapseForCurrentSet {
                    didNotifyAsymmetryCollapseForCurrentSet = true
                    AppHaptics.warning()
                    store.triggerWhoopWorkoutHapticIfEnabled(.zoneAlert)
                }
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
        let nextWatch = coordinator.isWatchActive
        if watchMotionActive != nextWatch { watchMotionActive = nextWatch }
        let nextDual = coordinator.isDualWristActive
        if dualWristFusionActive != nextDual { dualWristFusionActive = nextDual }
        let nextBadge = coordinator.activeSensorsLabel
        if activeSensorsBadge != nextBadge { activeSensorsBadge = nextBadge }
    }

    func updateLiveHeartRate(_ bpm: Int, zoneOverride: Int?) {
        liveHrBpm = bpm
        if bpm > sessionPeakHrBpm {
            sessionPeakHrBpm = bpm
        }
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
        let now = Date()
        let nowEp = now.timeIntervalSince1970
        if lastZoneAccumEpoch > 0 && !isPaused {
            let dt = min(max(Int((nowEp - lastZoneAccumEpoch).rounded()), 0), 15)
            if dt > 0 && (0..<6).contains(liveZoneIndex) {
                sessionZoneSec6[liveZoneIndex] += dt
            }
        }
        lastZoneAccumEpoch = nowEp
        if nowEp - lastRecordedHrSampleEpoch >= 10.0 && sessionHrSamples.count < 720 {
            lastRecordedHrSampleEpoch = nowEp
            let c = Calendar.current.dateComponents([.hour, .minute], from: now)
            let mod = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            sessionHrSamples.append(TimedBiometricPoint(minuteOfDay: mod, value: Double(bpm), epochSec: Int64(nowEp)))
        }
        if lastSetEndedAt != nil {
            updateSmartRestState(now: now)
        }
    }

    private func startClockAndRestTicker(store: ImprovingStore) {
        stopTicker()
        tickTask = Task { @MainActor [weak self, weak store] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, self.isSessionActive else { break }
                if !self.isPaused {
                    let activeEl = Int((Date().timeIntervalSince(self.startedAt) - self.totalPausedSec).rounded())
                    self.elapsedSeconds = max(activeEl, self.elapsedSeconds + 1)
                }
                if let store {
                    if store.whoopConnected && !store.whoopBleReader.isLiveImuStreaming {
                        self.ensureWhoopImuStreamingIfConnected(store: store)
                    }
                    if let liveHr = store.activeLiveBandHrBpm, liveHr > 30, self.liveHrBpm != liveHr {
                        self.updateLiveHeartRate(liveHr, zoneOverride: nil)
                    }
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
            if let st = activeStoreRef, !st.whoopConnected && st.helioConnected {
                _ = st.helioBleReader.triggerImmediateAlertHaptic(high: false)
            }
            pushLiveActivityUpdate(force: true)
        }
    }

    private func appendCompletedSetEntry(_ entry: WorkoutExerciseSetEntry) {
        let exName = selectedExerciseName
        let normKey = VbtLoadVelocityEngine.normalizeExerciseKey(exName)
        if let idx = recordedExercises.firstIndex(where: { VbtLoadVelocityEngine.normalizeExerciseKey($0.name) == normKey }) {
            recordedExercises[idx].sets.append(entry)
            if let profile = activeAiProfile, !profile.muscleBreakdown.isEmpty {
                recordedExercises[idx].muscleBreakdown = profile.muscleBreakdown
                recordedExercises[idx].aiExplanation = profile.biomechanicalCue
                recordedExercises[idx].detectedByAI = recordedExercises[idx].detectedByAI || profile.usedLiveAI
            }
            lastCompletedSetExerciseId = recordedExercises[idx].id
            lastCompletedSetId = entry.id
        } else {
            let breakdown: [MuscleShareEntry]
            if let profile = activeAiProfile, !profile.muscleBreakdown.isEmpty {
                breakdown = profile.muscleBreakdown
            } else {
                breakdown = buildMuscleBreakdown(primary: selectedMuscle, secondary: selectedSecondaryMuscles)
            }
            let newEx = WorkoutExerciseEntry(
                id: UUID().uuidString,
                name: exName,
                trackingMode: .reps,
                sets: [entry],
                muscleBreakdown: breakdown,
                aiExplanation: activeAiProfile?.biomechanicalCue,
                detectedByAI: activeAiProfile?.usedLiveAI ?? false
            )
            recordedExercises.append(newEx)
            lastCompletedSetExerciseId = newEx.id
            lastCompletedSetId = entry.id
        }
    }

    private func attachDaily1RmSnapshotToLastCompletedSet(_ est: VbtDaily1RmEstimate) {
        guard let exId = lastCompletedSetExerciseId,
              let setId = lastCompletedSetId,
              let exIdx = recordedExercises.firstIndex(where: { $0.id == exId }),
              let sIdx = recordedExercises[exIdx].sets.firstIndex(where: { $0.id == setId }) else { return }
        recordedExercises[exIdx].sets[sIdx].vbtTelemetry?.dailyEstimated1RmKg = est.daily1RmKg
        recordedExercises[exIdx].sets[sIdx].vbtTelemetry?.baseline1RmKg = est.baseline1RmKg
        recordedExercises[exIdx].sets[sIdx].vbtTelemetry?.readinessDeltaPct = est.deltaVsBaselinePct
        recordedExercises[exIdx].sets[sIdx].vbtTelemetry?.suggestedNextWeightKg = est.suggestedLoadKg
        recordedExercises[exIdx].sets[sIdx].vbtTelemetry?.loadSuggestionSummary = "\(est.recommendationHeadline) · \(est.recommendationDetail)"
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
        let effectiveSets = max(totalCompletedSetsCount, watchReportedCompletedSets)
        let activeTimerStart: Date? = isPaused
            ? nil
            : Date().addingTimeInterval(-Double(max(elapsedSeconds, 0)))
        WorkoutLiveActivityManager.shared.startOrUpdate(
            sessionId: sessionId,
            startedAt: startedAt,
            workoutTitle: workoutTitle,
            exerciseName: selectedExerciseName,
            weightKg: selectedWeightKg,
            liveHrBpm: liveHrBpm,
            zoneIndex: liveZoneIndex,
            activeKcal: liveActiveKcal,
            completedSetsCount: effectiveSets,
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
            pausedElapsedSec: isPaused ? elapsedSeconds : nil,
            activeTimerStartDate: activeTimerStart,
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
            peakHrBpm: sessionPeakHrBpm > 30 ? sessionPeakHrBpm : (liveHrBpm > 30 ? liveHrBpm : nil),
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
