import Foundation
import HealthKit
import WatchKit
import CoreMotion

private final class WatchMotionRingBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [WatchLiveMotionSample] = []
    /// Anchors hardware quartz `CMDeviceMotion.timestamp` to wall-clock Unix epoch for ms-accurate 100 Hz timing.
    private var wallClockOffset: Double? = nil

    func appendFrom100Hz(_ dm: CMDeviceMotion) {
        lock.lock()
        let nowWall = Date().timeIntervalSince1970
        let sampleTime: Double
        if let offset = wallClockOffset {
            let candidate = dm.timestamp + offset
            // Re-anchor smoothly if drift > 0.35 s (e.g. NTP adjustment or watch sleep)
            if abs(candidate - nowWall) > 0.35 {
                let freshOffset = nowWall - dm.timestamp
                wallClockOffset = freshOffset
                sampleTime = nowWall
            } else {
                sampleTime = candidate
            }
        } else {
            wallClockOffset = nowWall - dm.timestamp
            sampleTime = nowWall
        }

        let radToDeg = 180.0 / Double.pi
        // Standard MEMS specific force convention (`f = a_user - g_down`), matching WHOOP 4.0/5.0 accelerometers:
        // at rest face-up, `dm.gravity = (0, 0, -1)` so `-dm.gravity = (0, 0, +1 g)`; accelerating upward adds `+userAcceleration`.
        let sample = WatchLiveMotionSample(
            t: sampleTime,
            ax: -dm.gravity.x + dm.userAcceleration.x,
            ay: -dm.gravity.y + dm.userAcceleration.y,
            az: -dm.gravity.z + dm.userAcceleration.z,
            gx: dm.rotationRate.x * radToDeg,
            gy: dm.rotationRate.y * radToDeg,
            gz: dm.rotationRate.z * radToDeg
        )
        samples.append(sample)
        // Cap at 120 samples (1.2 s @ 100 Hz) so WCSession payloads stay ~0.6–1.7 KB
        if samples.count > 120 {
            samples.removeFirst(samples.count - 120)
        }
        lock.unlock()
    }

    func drain() -> [WatchLiveMotionSample] {
        lock.lock()
        let out = samples
        samples.removeAll(keepingCapacity: true)
        lock.unlock()
        return out
    }

    func clear() {
        lock.lock()
        samples.removeAll()
        wallClockOffset = nil
        lock.unlock()
    }
}

enum WatchWorkoutPreset: String, CaseIterable, Identifiable {
    case functionalStrength = "Fuerza funcional"
    case strengthFree = "Fuerza libre"
    case running = "Carrera"
    case cycling = "Ciclismo"
    case hiit = "HIIT"
    case walking = "Caminata"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .functionalStrength: return "figure.strengthtraining.functional"
        case .strengthFree: return "dumbbell.fill"
        case .running: return "figure.run"
        case .cycling: return "figure.outdoor.cycle"
        case .hiit: return "flame.fill"
        case .walking: return "figure.walk"
        }
    }

    var activityType: HKWorkoutActivityType {
        switch self {
        case .functionalStrength: return .functionalStrengthTraining
        case .strengthFree: return .traditionalStrengthTraining
        case .running: return .running
        case .cycling: return .cycling
        case .hiit: return .highIntensityIntervalTraining
        case .walking: return .walking
        }
    }

    var locationType: HKWorkoutSessionLocationType {
        switch self {
        case .functionalStrength, .strengthFree, .hiit: return .indoor
        case .running, .cycling, .walking: return .outdoor
        }
    }

    var isStrength: Bool {
        self == .functionalStrength || self == .strengthFree
    }
}

/// Live watchOS workout engine (`HKWorkoutSession` + `HKLiveWorkoutBuilder`):
/// - Records real continuous HR, HR zones (Z0–Z5), active calories & distance into Apple Health.
/// - Powers the wrist Strength Trainer (synced iPhone routines, Digital Crown weight/reps editing,
///   automatic haptic rest countdown timer, and RPE handoff back to iPhone for muscular load).
@MainActor
final class WatchWorkoutManager: NSObject, ObservableObject {
    @Published var isActive: Bool = false
    @Published var isStarting: Bool = false
    @Published var isPaused: Bool = false
    @Published var isFinishing: Bool = false
    @Published var showRpeSheet: Bool = false
    @Published var workoutTitle: String = "Entreno"
    @Published var isStrengthMode: Bool = false
    @Published var errorText: String? = nil

    // Live telemetry
    @Published var liveHrBpm: Int = 0
    @Published var activeKcal: Int = 0
    @Published var distanceKm: Double = 0.0
    @Published var liveZoneIndex: Int = 0 // 0...5
    private var hrSampleSum: Double = 0
    private var hrSampleCount: Int = 0

    // Strength session state (Digital Crown editable!)
    @Published var routineExercises: [WatchRoutineExerciseSummary] = []
    @Published var currentExerciseIndex: Int = 0
    @Published var draftWeightKg: Double = 40.0
    @Published var draftReps: Double = 10.0
    @Published var completedSets: [WatchCompletedSetPayload] = []

    // Haptic Rest Timer
    @Published var restRunning: Bool = false
    @Published var restSecondsRemaining: Int = 90
    private var restEndDate: Date? = nil
    private var restTimerTask: Task<Void, Never>? = nil

    // Physiological zone bounds synced from iPhone
    private var maxHrBpm: Double = 192.0
    private var restingHrBpm: Double = 52.0

    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession? = nil
    private var builder: HKLiveWorkoutBuilder? = nil
    private var startedAt: Date? = nil

    // Live iPhone handoff & Phase 3 50 Hz CoreMotion streaming
    weak var watchStore: WatchStore? = nil
    private var activeSessionId: String = ""
    private var isFunctionalStrengthSession: Bool = false
    private let motionManager = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.improving.watch.vbt.motion"
        q.maxConcurrentOperationCount = 1
        return q
    }()
    private let motionBuffer = WatchMotionRingBuffer()
    private var telemetryBroadcastTask: Task<Void, Never>? = nil

    var currentExercise: WatchRoutineExerciseSummary? {
        guard currentExerciseIndex >= 0 && currentExerciseIndex < routineExercises.count else { return nil }
        return routineExercises[currentExerciseIndex]
    }

    var elapsedSeconds: TimeInterval {
        if let b = builder {
            return b.elapsedTime
        }
        if let s = startedAt {
            return Date().timeIntervalSince(s)
        }
        return 0
    }

    func setsDoneForCurrentExercise() -> Int {
        guard let ex = currentExercise else { return completedSets.count }
        return completedSets.filter { $0.exercise == ex.name }.count
    }

    func startStrengthRoutine(_ routine: WatchRoutineSummary, snapshot: ImprovingWatchSnapshot?) {
        guard !isStarting && !isActive else { return }
        configurePhysiology(from: snapshot)
        workoutTitle = routine.name
        isStrengthMode = true
        isFunctionalStrengthSession = false
        routineExercises = routine.exercises
        currentExerciseIndex = 0
        completedSets = []
        loadDraftForCurrentExercise()
        launchHealthKitSession(activityType: .traditionalStrengthTraining, locationType: .indoor)
    }

    func startPreset(_ preset: WatchWorkoutPreset, snapshot: ImprovingWatchSnapshot?) {
        guard !isStarting && !isActive else { return }
        configurePhysiology(from: snapshot)
        workoutTitle = preset.rawValue
        isStrengthMode = preset.isStrength
        isFunctionalStrengthSession = (preset == .functionalStrength)
        if preset.isStrength {
            routineExercises = [
                WatchRoutineExerciseSummary(
                    id: "free_ex",
                    name: preset == .functionalStrength ? "Fuerza funcional" : "Serie libre",
                    targetSets: 4,
                    targetReps: 10,
                    defaultWeightKg: 20.0,
                    primaryMuscleRawValues: ["Dorsales"]
                )
            ]
            currentExerciseIndex = 0
            completedSets = []
            loadDraftForCurrentExercise()
        } else {
            routineExercises = []
            completedSets = []
        }
        launchHealthKitSession(activityType: preset.activityType, locationType: preset.locationType)
    }

    private func configurePhysiology(from snapshot: ImprovingWatchSnapshot?) {
        if let snap = snapshot {
            maxHrBpm = Double(max(snap.maxHrBpm, 140))
            restingHrBpm = max(snap.restingHrForZones, 38.0)
        }
    }

    private func loadDraftForCurrentExercise() {
        if let ex = currentExercise {
            draftWeightKg = max(ex.defaultWeightKg, 0.0)
            draftReps = Double(max(ex.targetReps, 1))
        }
    }

    private func launchHealthKitSession(activityType: HKWorkoutActivityType, locationType: HKWorkoutSessionLocationType) {
        guard !isStarting && !isActive else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            errorText = "HealthKit no disponible"
            return
        }
        errorText = nil
        isStarting = true

        var typesToShare: Set<HKSampleType> = [HKObjectType.workoutType()]
        var typesToRead: Set<HKObjectType> = [HKObjectType.workoutType()]
        for id in [HKQuantityTypeIdentifier.heartRate, .activeEnergyBurned, .distanceWalkingRunning, .distanceCycling] {
            if let q = HKQuantityType.quantityType(forIdentifier: id) {
                typesToShare.insert(q)
                typesToRead.insert(q)
            }
        }

        healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead) { [weak self] ok, err in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard ok else {
                    self.isStarting = false
                    self.errorText = err?.localizedDescription ?? "Permiso de Salud denegado"
                    return
                }
                self.beginWorkoutSession(activityType: activityType, locationType: locationType)
            }
        }
    }

    private func beginWorkoutSession(activityType: HKWorkoutActivityType, locationType: HKWorkoutSessionLocationType) {
        let config = HKWorkoutConfiguration()
        config.activityType = activityType
        config.locationType = locationType

        do {
            let newSession = try HKWorkoutSession(healthStore: healthStore, configuration: config)
            let newBuilder = newSession.associatedWorkoutBuilder()
            newBuilder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: config)
            newSession.delegate = self
            newBuilder.delegate = self

            self.session = newSession
            self.builder = newBuilder
            self.liveHrBpm = 0
            self.activeKcal = 0
            self.distanceKm = 0.0
            self.liveZoneIndex = 0
            self.hrSampleSum = 0
            self.hrSampleCount = 0
            self.isPaused = false
            self.isFinishing = false
            self.showRpeSheet = false
            self.startedAt = Date()

            let startDate = Date()
            newSession.startActivity(with: startDate)
            newBuilder.beginCollection(withStart: startDate) { [weak self] ok, err in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isStarting = false
                    if ok {
                        self.isActive = true
                        self.activeSessionId = UUID().uuidString
                        WKInterfaceDevice.current().play(.start)
                        self.startLivePhoneStreaming()
                    } else {
                        newSession.end()
                        self.session = nil
                        self.builder = nil
                        self.errorText = err?.localizedDescription ?? "No se pudo iniciar la recopilación"
                        WKInterfaceDevice.current().play(.failure)
                    }
                }
            }
        } catch {
            self.isStarting = false
            self.errorText = "No se pudo iniciar la sesión: \(error.localizedDescription)"
            WKInterfaceDevice.current().play(.failure)
        }
    }

    func togglePause() {
        guard let session, !isFinishing else { return }
        if isPaused {
            session.resume()
            isPaused = false
            startImuMotionCaptureIfStrength()
            if isStrengthMode && !activeSessionId.isEmpty {
                watchStore?.sendLiveWorkoutTelemetry(buildCurrentLivePayload())
            }
            WKInterfaceDevice.current().play(.start)
        } else {
            session.pause()
            isPaused = true
            if motionManager.isDeviceMotionActive {
                motionManager.stopDeviceMotionUpdates()
            }
            motionBuffer.clear()
            if isStrengthMode && !activeSessionId.isEmpty {
                watchStore?.sendLiveWorkoutTelemetry(buildCurrentLivePayload())
            }
            WKInterfaceDevice.current().play(.stop)
        }
    }

    func logCurrentStrengthSet() {
        let exName = currentExercise?.name ?? "Fuerza"
        let muscles = currentExercise?.primaryMuscleRawValues ?? []
        let repsInt = max(Int(draftReps.rounded()), 1)
        let roundedKg = (draftWeightKg * 2.0).rounded() / 2.0
        completedSets.append(WatchCompletedSetPayload(
            exercise: exName,
            reps: repsInt,
            weightKg: max(roundedKg, 0.0),
            primaryMuscleRawValues: muscles
        ))
        WKInterfaceDevice.current().play(.success)

        // Auto-advance exercise once targetSets are completed (if another exercise remains)
        if let ex = currentExercise,
           setsDoneForCurrentExercise() >= ex.targetSets,
           currentExerciseIndex + 1 < routineExercises.count {
            currentExerciseIndex += 1
            loadDraftForCurrentExercise()
        }
        startRestTimer(seconds: 90)
    }

    func selectExercise(at index: Int) {
        guard index >= 0 && index < routineExercises.count else { return }
        currentExerciseIndex = index
        loadDraftForCurrentExercise()
        WKInterfaceDevice.current().play(.click)
    }

    func startRestTimer(seconds: Int = 90) {
        stopRestTimer()
        let clamped = min(max(seconds, 15), 300)
        restSecondsRemaining = clamped
        restEndDate = Date().addingTimeInterval(TimeInterval(clamped))
        restRunning = true
        restTimerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, self.restRunning, let end = self.restEndDate else { break }
                let rem = max(Int(ceil(end.timeIntervalSinceNow)), 0)
                self.restSecondsRemaining = rem
                if rem <= 0 {
                    self.restRunning = false
                    self.restEndDate = nil
                    WKInterfaceDevice.current().play(.notification)
                    break
                }
            }
        }
    }

    func adjustRestTimer(deltaSeconds: Int) {
        guard restRunning, let end = restEndDate else { return }
        let updated = max(end.timeIntervalSinceNow + TimeInterval(deltaSeconds), 5.0)
        restEndDate = Date().addingTimeInterval(updated)
        restSecondsRemaining = Int(ceil(updated))
        WKInterfaceDevice.current().play(.click)
    }

    func stopRestTimer() {
        restTimerTask?.cancel()
        restTimerTask = nil
        restRunning = false
        restEndDate = nil
    }

    func requestFinish() {
        stopRestTimer()
        showRpeSheet = true
    }

    func finishWorkout(rpe: Int, store: WatchStore?) {
        guard !isFinishing else { return }
        isFinishing = true
        stopRestTimer()
        showRpeSheet = false

        let durationMin = max(Int((elapsedSeconds / 60.0).rounded()), 1)
        let finalKcal = max(activeKcal, durationMin * 5)
        let title = workoutTitle
        let setsCopy = completedSets
        // Keep strength sessions routed through the strength logger even if user didn't tap sets on wrist!
        let sendStrength = isStrengthMode
        let avgHr = hrSampleCount > 0 ? Int((hrSampleSum / Double(hrSampleCount)).rounded()) : liveHrBpm
        let distCopy: Double? = distanceKm > 0.02 ? distanceKm : nil

        let endDate = Date()
        motionManager.stopDeviceMotionUpdates()
        session?.end()
        if let b = builder {
            b.endCollection(withEnd: endDate) { [weak self] _, _ in
                b.finishWorkout { workout, err in
                    Task { @MainActor [weak self] in
                        if workout == nil && err != nil {
                            self?.errorText = "Error al guardar en Salud"
                            WKInterfaceDevice.current().play(.failure)
                        }
                        self?.teardownSession(
                            sendStrength: sendStrength,
                            title: title,
                            durationMin: durationMin,
                            kcal: finalKcal,
                            rpe: rpe,
                            avgHrBpm: avgHr,
                            distanceKm: distCopy,
                            sets: setsCopy,
                            store: store
                        )
                    }
                }
            }
        } else {
            teardownSession(
                sendStrength: sendStrength,
                title: title,
                durationMin: durationMin,
                kcal: finalKcal,
                rpe: rpe,
                avgHrBpm: avgHr,
                distanceKm: distCopy,
                sets: setsCopy,
                store: store
            )
        }
    }

    func discardWorkout() {
        guard !isFinishing else { return }
        stopRestTimer()
        stopLivePhoneStreaming(notifyEnded: true)
        showRpeSheet = false
        session?.end()
        builder?.discardWorkout()
        session = nil
        builder = nil
        isActive = false
        isStarting = false
        isPaused = false
        isFinishing = false
        WKInterfaceDevice.current().play(.failure)
    }

    private func teardownSession(
        sendStrength: Bool,
        title: String,
        durationMin: Int,
        kcal: Int,
        rpe: Int,
        avgHrBpm: Int,
        distanceKm: Double?,
        sets: [WatchCompletedSetPayload],
        store: WatchStore?
    ) {
        stopLivePhoneStreaming(notifyEnded: true)
        if let store {
            if sendStrength {
                store.submitCompletedStrengthSession(
                    title: title,
                    durationMin: durationMin,
                    kcal: kcal,
                    rpe: rpe,
                    avgHrBpm: avgHrBpm,
                    sets: sets
                )
            } else {
                store.submitCompletedCardioSession(
                    title: title,
                    durationMin: durationMin,
                    kcal: kcal,
                    rpe: rpe,
                    avgHrBpm: avgHrBpm,
                    distanceKm: distanceKm
                )
            }
        } else {
            WKInterfaceDevice.current().play(.success)
        }
        session = nil
        builder = nil
        isActive = false
        isStarting = false
        isPaused = false
        isFinishing = false
    }

    private func buildCurrentLivePayload(
        packedMotion100Hz: Data? = nil,
        packedBaseEpoch: Double? = nil,
        packedSampleRateHz: Int? = nil
    ) -> WatchLiveWorkoutPayload {
        WatchLiveWorkoutPayload(
            sessionId: activeSessionId.isEmpty ? UUID().uuidString : activeSessionId,
            workoutTitle: workoutTitle,
            isFunctionalStrength: isFunctionalStrengthSession,
            isStrength: isStrengthMode,
            startedAtEpoch: (startedAt ?? Date()).timeIntervalSince1970,
            elapsedSec: max(Int(elapsedSeconds.rounded()), 0),
            liveHrBpm: liveHrBpm,
            activeKcal: activeKcal,
            liveZoneIndex: liveZoneIndex,
            isPaused: isPaused,
            currentExerciseName: currentExercise?.name,
            completedSetsCount: completedSets.count,
            motionBatch: nil,
            packedMotion100Hz: packedMotion100Hz,
            packedBaseEpoch: packedBaseEpoch,
            packedSampleRateHz: packedSampleRateHz
        )
    }

    private func startImuMotionCaptureIfStrength() {
        guard isStrengthMode, !isPaused, motionManager.isDeviceMotionAvailable else { return }
        if motionManager.isDeviceMotionActive { return }
        motionBuffer.clear()
        motionManager.deviceMotionUpdateInterval = 1.0 / 100.0
        let ring = motionBuffer
        motionManager.startDeviceMotionUpdates(to: motionQueue) { dm, _ in
            guard let dm else { return }
            ring.appendFrom100Hz(dm)
        }
    }

    private func startLivePhoneStreaming() {
        stopLivePhoneStreaming(notifyEnded: false)
        guard isStrengthMode else {
            activeSessionId = ""
            return
        }
        // 1. Immediate start notification to iPhone (triggers Live Activity + time-sensitive notification!)
        watchStore?.sendLiveWorkoutStarted(buildCurrentLivePayload())

        // 2. Start true 100 Hz CoreMotion IMU capture for 200 Hz Bilateral Fusion (WHOOP 100 Hz + Watch 100 Hz)
        startImuMotionCaptureIfStrength()

        // 3. Stream live HR/Kcal/Zone + compact binary-packed 100 Hz IMU batches every 0.45 s (~630 B/packet)
        telemetryBroadcastTask = Task { @MainActor [weak self] in
            var pausedTicks = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard let self, self.isActive else { break }
                if self.isPaused {
                    // While paused: do NOT stream 100 Hz IMU or hammer iPhone ActivityKit; send a light keepalive every ~5s
                    pausedTicks += 1
                    if pausedTicks >= 11 {
                        pausedTicks = 0
                        self.watchStore?.sendLiveWorkoutTelemetry(self.buildCurrentLivePayload())
                    }
                    continue
                }
                pausedTicks = 0
                let batch = self.motionBuffer.drain()
                let encoded = batch.isEmpty ? nil : WatchPackedImuCodec.encode(batch)
                let payload = self.buildCurrentLivePayload(
                    packedMotion100Hz: encoded?.data,
                    packedBaseEpoch: encoded?.baseEpoch,
                    packedSampleRateHz: encoded != nil ? 100 : nil
                )
                self.watchStore?.sendLiveWorkoutTelemetry(payload)
            }
        }
    }

    private func stopLivePhoneStreaming(notifyEnded: Bool) {
        telemetryBroadcastTask?.cancel()
        telemetryBroadcastTask = nil
        if motionManager.isDeviceMotionActive {
            motionManager.stopDeviceMotionUpdates()
        }
        motionBuffer.clear()
        if notifyEnded && !activeSessionId.isEmpty {
            watchStore?.sendLiveWorkoutEnded(buildCurrentLivePayload())
            activeSessionId = ""
        }
    }

    private func computeZoneIndex(bpm: Int) -> Int {
        guard bpm > 35 else { return 0 }
        // Exact Karvonen %HRR matching HealthKitReader, AppleHealthExportImporter, and iPhone UI
        let effMax = max(maxHrBpm, 140.0)
        let effRhr = min(max(restingHrBpm, 38.0), 95.0)
        let hrr = max(effMax - effRhr, 40.0)
        let hrrFrac = (Double(bpm) - effRhr) / hrr
        switch hrrFrac {
        case ..<0.50: return 0
        case 0.50..<0.60: return 1
        case 0.60..<0.70: return 2
        case 0.70..<0.80: return 3
        case 0.80..<0.90: return 4
        default: return 5
        }
    }
}

extension WatchWorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isPaused = (toState == .paused)
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let msg = error.localizedDescription
        Task { @MainActor [weak self] in
            self?.errorText = msg
        }
    }
}

extension WatchWorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())
        var latestHr: Int? = nil
        var latestKcal: Int? = nil
        var latestDistKm: Double? = nil

        for type in collectedTypes {
            guard let qType = type as? HKQuantityType,
                  let stats = workoutBuilder.statistics(for: qType) else { continue }
            switch qType.identifier {
            case HKQuantityTypeIdentifier.heartRate.rawValue:
                if let val = stats.mostRecentQuantity()?.doubleValue(for: bpmUnit), val > 30 {
                    latestHr = Int(val.rounded())
                }
            case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:
                if let val = stats.sumQuantity()?.doubleValue(for: .kilocalorie()), val >= 0 {
                    latestKcal = Int(val.rounded())
                }
            case HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue,
                 HKQuantityTypeIdentifier.distanceCycling.rawValue:
                if let meters = stats.sumQuantity()?.doubleValue(for: .meter()), meters > 0 {
                    latestDistKm = meters / 1000.0
                }
            default:
                break
            }
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            if let hr = latestHr {
                self.liveHrBpm = hr
                self.liveZoneIndex = self.computeZoneIndex(bpm: hr)
                self.hrSampleSum += Double(hr)
                self.hrSampleCount += 1
            }
            if let k = latestKcal { self.activeKcal = k }
            if let d = latestDistKm { self.distanceKm = d }
        }
    }
}
