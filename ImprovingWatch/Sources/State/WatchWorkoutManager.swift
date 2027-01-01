import Foundation
@preconcurrency import HealthKit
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
    case strengthFree = "Fuerza tradicional"
    case running = "Correr al aire libre"
    case cycling = "Bici al aire libre"
    case hiit = "HIIT"
    case walking = "Caminar al aire libre"

    var id: String { rawValue }

    var catalogDefinition: AppleWorkoutActivityDefinition {
        switch self {
        case .functionalStrength: return AppleWorkoutActivityCatalog.definition(forId: "functional_strength") ?? AppleWorkoutActivityCatalog.defaultStrength
        case .strengthFree: return AppleWorkoutActivityCatalog.definition(forId: "traditional_strength") ?? AppleWorkoutActivityCatalog.defaultStrength
        case .running: return AppleWorkoutActivityCatalog.definition(forId: "running_outdoor") ?? AppleWorkoutActivityCatalog.defaultRunning
        case .cycling: return AppleWorkoutActivityCatalog.definition(forId: "cycling_outdoor") ?? AppleWorkoutActivityCatalog.defaultRunning
        case .hiit: return AppleWorkoutActivityCatalog.definition(forId: "hiit") ?? AppleWorkoutActivityCatalog.defaultRunning
        case .walking: return AppleWorkoutActivityCatalog.definition(forId: "walking_outdoor") ?? AppleWorkoutActivityCatalog.defaultRunning
        }
    }

    var iconName: String { catalogDefinition.sfSymbol }
    var activityType: HKWorkoutActivityType { catalogDefinition.hkActivityType }
    var locationType: HKWorkoutSessionLocationType { catalogDefinition.hkLocationType }
    var isStrength: Bool { catalogDefinition.isStrengthCategory }
}

/// Live watchOS multi-sport workout engine (`HKWorkoutSession` + `HKLiveWorkoutBuilder`):
/// - Supports the complete Apple HealthKit activity catalog (~87 sports, indoor/outdoor, pool/open water).
/// - Launches automatically from iPhone via `HKHealthStore.startWatchApp(with:)` and `WatchWorkoutRemoteCommand`.
/// - Streams live HR, zones, calories, distance, and swim laps/strokes to iPhone for EVERY sport (~1 Hz lightweight),
///   while enabling 100 Hz CoreMotion IMU streaming ONLY when iPhone Pro VBT mode is armed (maximizing Watch battery).
@MainActor
final class WatchWorkoutManager: NSObject, ObservableObject {
    static let shared = WatchWorkoutManager()

    @Published var isActive: Bool = false
    @Published var isStarting: Bool = false
    @Published var isPaused: Bool = false
    @Published var isFinishing: Bool = false
    @Published var showRpeSheet: Bool = false
    @Published var workoutTitle: String = "Entreno"
    @Published var activeActivity: AppleWorkoutActivityDefinition = AppleWorkoutActivityCatalog.defaultStrength
    @Published var isStrengthMode: Bool = false
    @Published var startedFromPhone: Bool = false
    @Published var proImuStreamingEnabled: Bool = false
    @Published var poolLengthMeters: Double = 25.0
    @Published var manualLapCount: Int = 0
    @Published var errorText: String? = nil

    // Live telemetry
    @Published var liveHrBpm: Int = 0
    @Published var activeKcal: Int = 0
    @Published var distanceKm: Double = 0.0
    @Published var swimLapsCount: Int = 0
    @Published var swimStrokesCount: Int = 0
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

    // Live iPhone bidirectional handoff & on-demand 100 Hz CoreMotion streaming
    weak var watchStore: WatchStore? = nil
    private var activeSessionId: String = ""
    private var isFunctionalStrengthSession: Bool = false
    private var phoneLaunchTimestamp: Date = .distantPast
    private var processedCommandIds: Set<String> = []
    private var processedCommandOrder: [String] = []
    private var pendingPhoneStartMeta: WatchWorkoutRemoteCommand? = nil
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
        let def = AppleWorkoutActivityCatalog.definition(forId: "traditional_strength") ?? AppleWorkoutActivityCatalog.defaultStrength
        configurePhysiology(from: snapshot)
        activeActivity = def
        workoutTitle = routine.name
        isStrengthMode = true
        isFunctionalStrengthSession = false
        startedFromPhone = false
        proImuStreamingEnabled = false
        routineExercises = routine.exercises
        currentExerciseIndex = 0
        completedSets = []
        loadDraftForCurrentExercise()
        launchHealthKitSession(
            configuration: def.makeHKWorkoutConfiguration(),
            remoteSessionId: nil
        )
    }

    func startPreset(_ preset: WatchWorkoutPreset, snapshot: ImprovingWatchSnapshot?) {
        startActivity(preset.catalogDefinition, poolLengthMeters: nil, customTitle: nil, remoteSessionId: nil, fromPhone: false, snapshot: snapshot)
    }

    func startActivity(
        _ activity: AppleWorkoutActivityDefinition,
        poolLengthMeters: Double? = nil,
        customTitle: String? = nil,
        remoteSessionId: String? = nil,
        fromPhone: Bool = false,
        snapshot: ImprovingWatchSnapshot? = nil
    ) {
        guard !isStarting && !isActive else { return }
        configurePhysiology(from: snapshot ?? watchStore?.snapshot)
        activeActivity = activity
        let resolvedTitle = (customTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? customTitle!
            : activity.name
        workoutTitle = resolvedTitle
        isStrengthMode = activity.isStrengthCategory
        isFunctionalStrengthSession = (activity.id == "functional_strength")
        startedFromPhone = fromPhone
        if fromPhone {
            phoneLaunchTimestamp = Date()
        }
        // Preserve any remote sessionId immediately so concurrent WCSession `.start` commands during async HK auth
        // are never overwritten when `beginWorkoutSession` executes!
        self.activeSessionId = remoteSessionId ?? ""
        proImuStreamingEnabled = false
        self.poolLengthMeters = min(max(poolLengthMeters ?? 25.0, 10.0), 100.0)
        manualLapCount = 0
        swimLapsCount = 0
        swimStrokesCount = 0

        if activity.isStrengthCategory {
            routineExercises = [
                WatchRoutineExerciseSummary(
                    id: "free_ex",
                    name: resolvedTitle,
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

        let cfg = activity.makeHKWorkoutConfiguration(poolLengthMeters: self.poolLengthMeters)
        launchHealthKitSession(configuration: cfg, remoteSessionId: remoteSessionId)
    }

    // MARK: - iPhone -> Watch Remote Launch & Bidirectional Commands

    /// Invoked by `ImprovingWatchAppDelegate.handle(_ workoutConfiguration:)` when the iPhone calls
    /// `HKHealthStore.startWatchApp(with: configuration)`.
    func handleRemoteHKWorkoutConfiguration(_ configuration: HKWorkoutConfiguration) {
        let now = Date()
        // If `WatchWorkoutRemoteCommand(.start)` already arrived and started this exact session seconds ago, keep it!
        if (isActive || isStarting) && startedFromPhone && now.timeIntervalSince(phoneLaunchTimestamp) < 15.0 {
            return
        }
        if isActive || isStarting {
            // Avoid interrupting an unrelated active workout on the wrist
            return
        }

        let poolLen = configuration.lapLength?.doubleValue(for: .meter())
        let pendingCmd = pendingPhoneStartMeta
        let def: AppleWorkoutActivityDefinition = {
            if let catId = pendingCmd?.activityCatalogId, let found = AppleWorkoutActivityCatalog.definition(forId: catId) {
                return found
            }
            return AppleWorkoutActivityCatalog.resolve(from: configuration, preferredTitle: pendingCmd?.workoutTitle)
        }()
        let title = pendingCmd?.workoutTitle ?? def.name
        let sid = pendingCmd?.sessionId
        let resolvedPool = pendingCmd?.poolLengthMeters ?? poolLen
        pendingPhoneStartMeta = nil

        startActivity(
            def,
            poolLengthMeters: resolvedPool,
            customTitle: title,
            remoteSessionId: sid,
            fromPhone: true,
            snapshot: watchStore?.snapshot
        )
    }

    /// Dispatches remote commands sent by iPhone over `WatchConnectivity`.
    func handleRemoteCommand(_ cmd: WatchWorkoutRemoteCommand) {
        guard !processedCommandIds.contains(cmd.commandId) else { return }
        processedCommandIds.insert(cmd.commandId)
        processedCommandOrder.append(cmd.commandId)
        if processedCommandOrder.count > 120 {
            let overflow = processedCommandOrder.removeFirst()
            processedCommandIds.remove(overflow)
        }

        switch cmd.action {
        case .start:
            let now = Date()
            if (isActive || isStarting) && (activeSessionId == cmd.sessionId || (startedFromPhone && now.timeIntervalSince(phoneLaunchTimestamp) < 15.0)) {
                // Upgrade metadata (e.g. "Pádel" title & shared sessionId) when `startWatchApp` arrived a split-second before WCSession!
                if !cmd.sessionId.isEmpty {
                    activeSessionId = cmd.sessionId
                }
                if let catId = cmd.activityCatalogId, let found = AppleWorkoutActivityCatalog.definition(forId: catId) {
                    activeActivity = found
                    isStrengthMode = found.isStrengthCategory
                    isFunctionalStrengthSession = (found.id == "functional_strength")
                }
                if let t = cmd.workoutTitle, !t.isEmpty {
                    workoutTitle = t
                }
                if let p = cmd.poolLengthMeters, p >= 10 {
                    poolLengthMeters = min(p, 100)
                }
                if let imu = cmd.proImuEnabled {
                    setProImuStreaming(enabled: imu)
                }
                if isActive {
                    watchStore?.sendLiveWorkoutTelemetry(buildCurrentLivePayload())
                }
                return
            }
            if isActive || isStarting {
                return
            }
            // Buffer metadata so if `handle(_ workoutConfiguration:)` fires milliseconds later it adopts the exact title & sessionId
            pendingPhoneStartMeta = cmd
            let def: AppleWorkoutActivityDefinition = {
                if let catId = cmd.activityCatalogId, let found = AppleWorkoutActivityCatalog.definition(forId: catId) {
                    return found
                }
                if let raw = cmd.hkActivityTypeRaw, let hk = HKWorkoutActivityType(rawValue: raw) {
                    return AppleWorkoutActivityCatalog.resolve(
                        hkActivityType: hk,
                        isIndoor: cmd.isIndoor ?? false,
                        isOpenWater: cmd.isOpenWater ?? false,
                        preferredTitle: cmd.workoutTitle
                    )
                }
                return AppleWorkoutActivityCatalog.defaultStrength
            }()
            startActivity(
                def,
                poolLengthMeters: cmd.poolLengthMeters,
                customTitle: cmd.workoutTitle,
                remoteSessionId: cmd.sessionId,
                fromPhone: true,
                snapshot: watchStore?.snapshot
            )
            if let imu = cmd.proImuEnabled {
                setProImuStreaming(enabled: imu)
            }

        case .pause:
            guard isActive, !isPaused, !isFinishing else { return }
            if cmd.sessionId.isEmpty || activeSessionId.isEmpty || cmd.sessionId == activeSessionId {
                togglePause()
            }

        case .resume:
            guard isActive, isPaused, !isFinishing else { return }
            if cmd.sessionId.isEmpty || activeSessionId.isEmpty || cmd.sessionId == activeSessionId {
                togglePause()
            }

        case .finish:
            guard isActive, !isFinishing else { return }
            if cmd.sessionId.isEmpty || activeSessionId.isEmpty || cmd.sessionId == activeSessionId {
                finishWorkout(rpe: min(max(cmd.rpe ?? 7, 1), 10), store: watchStore)
            }

        case .discard:
            guard isActive || isStarting, !isFinishing else { return }
            if cmd.sessionId.isEmpty || activeSessionId.isEmpty || cmd.sessionId == activeSessionId {
                discardWorkout()
            }

        case .markLap:
            guard isActive, !isFinishing else { return }
            markManualLap()

        case .setProImuStreaming:
            guard isActive else { return }
            setProImuStreaming(enabled: cmd.proImuEnabled ?? false)

        case .syncExerciseName:
            guard isActive, let exName = cmd.exerciseName?.trimmingCharacters(in: .whitespacesAndNewlines), !exName.isEmpty else { return }
            if routineExercises.isEmpty {
                routineExercises = [
                    WatchRoutineExerciseSummary(
                        id: "remote_ex",
                        name: exName,
                        targetSets: 4,
                        targetReps: 10,
                        defaultWeightKg: draftWeightKg,
                        primaryMuscleRawValues: []
                    )
                ]
                currentExerciseIndex = 0
            } else if currentExerciseIndex < routineExercises.count {
                routineExercises[currentExerciseIndex].name = exName
            }
        }
    }

    func setProImuStreaming(enabled: Bool) {
        proImuStreamingEnabled = enabled
        if enabled && isActive && !isPaused {
            startImuMotionCaptureIfEnabled()
        } else {
            if motionManager.isDeviceMotionActive {
                motionManager.stopDeviceMotionUpdates()
            }
            motionBuffer.clear()
        }
    }

    func markManualLap() {
        guard isActive, !isFinishing else { return }
        manualLapCount += 1
        if activeActivity.isPoolSwim {
            swimLapsCount = max(swimLapsCount + 1, manualLapCount)
            distanceKm = (Double(swimLapsCount) * poolLengthMeters) / 1000.0
        }
        let now = Date()
        let event = HKWorkoutEvent(type: .lap, dateInterval: DateInterval(start: now, duration: 0), metadata: nil)
        builder?.addWorkoutEvents([event]) { _, _ in }
        WKInterfaceDevice.current().play(.click)
        if !activeSessionId.isEmpty {
            watchStore?.sendLiveWorkoutTelemetry(buildCurrentLivePayload())
        }
    }

    func enableWaterLockIfSupported() {
        WKInterfaceDevice.current().enableWaterLock()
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

    private func launchHealthKitSession(configuration: HKWorkoutConfiguration, remoteSessionId: String?) {
        guard !isStarting && !isActive else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            errorText = "HealthKit no disponible"
            return
        }
        errorText = nil
        isStarting = true

        var typesToShare: Set<HKSampleType> = [HKObjectType.workoutType()]
        var typesToRead: Set<HKObjectType> = [HKObjectType.workoutType()]
        let qtyIds: [HKQuantityTypeIdentifier] = [
            .heartRate,
            .activeEnergyBurned,
            .distanceWalkingRunning,
            .distanceCycling,
            .distanceSwimming,
            .swimmingStrokeCount
        ]
        for id in qtyIds {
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
                self.beginWorkoutSession(configuration: configuration, remoteSessionId: remoteSessionId)
            }
        }
    }

    private func beginWorkoutSession(configuration: HKWorkoutConfiguration, remoteSessionId: String?) {
        do {
            let newSession = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            let newBuilder = newSession.associatedWorkoutBuilder()
            newBuilder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
            newSession.delegate = self
            newBuilder.delegate = self

            let sid: String = {
                if let r = remoteSessionId, !r.isEmpty { return r }
                if !self.activeSessionId.isEmpty { return self.activeSessionId }
                return UUID().uuidString
            }()
            self.session = newSession
            self.builder = newBuilder
            self.activeSessionId = sid
            self.liveHrBpm = 0
            self.activeKcal = 0
            self.distanceKm = 0.0
            self.swimLapsCount = 0
            self.swimStrokesCount = 0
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
                        var meta: [String: Any] = [
                            HKMetadataKeyExternalUUID: sid,
                            HKMetadataKeyWorkoutBrandName: self.workoutTitle,
                            HKMetadataKeyIndoorWorkout: self.activeActivity.isIndoor
                        ]
                        if self.activeActivity.isPoolSwim {
                            meta[HKMetadataKeySwimmingLocationType] = HKWorkoutSwimmingLocationType.pool.rawValue
                            meta[HKMetadataKeyLapLength] = HKQuantity(unit: .meter(), doubleValue: self.poolLengthMeters)
                        } else if self.activeActivity.isOpenWaterSwim {
                            meta[HKMetadataKeySwimmingLocationType] = HKWorkoutSwimmingLocationType.openWater.rawValue
                        }
                        try? await newBuilder.addMetadata(meta)

                        if self.activeActivity.isPoolSwim || self.activeActivity.isOpenWaterSwim {
                            WKInterfaceDevice.current().enableWaterLock()
                        }
                        WKInterfaceDevice.current().play(.start)
                        self.startLivePhoneStreaming()
                    } else {
                        newSession.end()
                        self.session = nil
                        self.builder = nil
                        self.activeSessionId = ""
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
            startImuMotionCaptureIfEnabled()
            if !activeSessionId.isEmpty {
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
            if !activeSessionId.isEmpty {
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
        let sendStrength = isStrengthMode
        let avgHr = hrSampleCount > 0 ? Int((hrSampleSum / Double(hrSampleCount)).rounded()) : liveHrBpm
        let distCopy: Double? = distanceKm > 0.01 ? distanceKm : nil
        let catId = activeActivity.id
        let hkRaw = activeActivity.hkActivityTypeRaw
        let sid = activeSessionId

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
                            activityCatalogId: catId,
                            hkActivityTypeRaw: hkRaw,
                            sessionId: sid,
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
                activityCatalogId: catId,
                hkActivityTypeRaw: hkRaw,
                sessionId: sid,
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
        startedFromPhone = false
        proImuStreamingEnabled = false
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
        activityCatalogId: String,
        hkActivityTypeRaw: UInt,
        sessionId: String,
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
                    sets: sets,
                    activityCatalogId: activityCatalogId,
                    hkActivityTypeRaw: hkActivityTypeRaw,
                    sessionId: sessionId
                )
            } else {
                store.submitCompletedCardioSession(
                    title: title,
                    durationMin: durationMin,
                    kcal: kcal,
                    rpe: rpe,
                    avgHrBpm: avgHrBpm,
                    distanceKm: distanceKm,
                    activityCatalogId: activityCatalogId,
                    hkActivityTypeRaw: hkActivityTypeRaw,
                    sessionId: sessionId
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
        startedFromPhone = false
        proImuStreamingEnabled = false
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
            packedSampleRateHz: packedSampleRateHz,
            activityCatalogId: activeActivity.id,
            hkActivityTypeRaw: activeActivity.hkActivityTypeRaw,
            isIndoor: activeActivity.isIndoor,
            isOpenWater: activeActivity.isOpenWaterSwim,
            poolLengthMeters: activeActivity.isPoolSwim ? poolLengthMeters : nil,
            distanceMeters: distanceKm > 0.001 ? distanceKm * 1000.0 : nil,
            swimLapsCount: activeActivity.isPoolSwim ? swimLapsCount : nil,
            swimStrokesCount: (activeActivity.isPoolSwim || activeActivity.isOpenWaterSwim) && swimStrokesCount > 0 ? swimStrokesCount : nil
        )
    }

    private func startImuMotionCaptureIfEnabled() {
        guard proImuStreamingEnabled, !isPaused, motionManager.isDeviceMotionAvailable else { return }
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
        // 1. Immediate start notification to iPhone for EVERY Apple workout activity!
        watchStore?.sendLiveWorkoutStarted(buildCurrentLivePayload())

        // 2. Only arm 100 Hz CoreMotion IMU when iPhone explicitly activates Pro VBT mode
        startImuMotionCaptureIfEnabled()

        // 3. Adaptive streaming cadence:
        //    - Pro VBT mode: 0.45 s with compact 100 Hz binary IMU packets (~630 B)
        //    - All normal workouts: lightweight 1.0 s HR/kcal/zone/distance/laps stream
        telemetryBroadcastTask = Task { @MainActor [weak self] in
            var pausedTicks = 0
            while !Task.isCancelled {
                let sleepNs: UInt64 = (self?.proImuStreamingEnabled == true) ? 450_000_000 : 1_000_000_000
                try? await Task.sleep(nanoseconds: sleepNs)
                guard let self, self.isActive else { break }
                if self.isPaused {
                    pausedTicks += 1
                    let pauseThreshold = self.proImuStreamingEnabled ? 11 : 5
                    if pausedTicks >= pauseThreshold {
                        pausedTicks = 0
                        self.watchStore?.sendLiveWorkoutTelemetry(self.buildCurrentLivePayload())
                    }
                    continue
                }
                pausedTicks = 0
                if self.proImuStreamingEnabled {
                    let batch = self.motionBuffer.drain()
                    let encoded = batch.isEmpty ? nil : WatchPackedImuCodec.encode(batch)
                    let payload = self.buildCurrentLivePayload(
                        packedMotion100Hz: encoded?.data,
                        packedBaseEpoch: encoded?.baseEpoch,
                        packedSampleRateHz: encoded != nil ? 100 : nil
                    )
                    self.watchStore?.sendLiveWorkoutTelemetry(payload)
                } else {
                    self.watchStore?.sendLiveWorkoutTelemetry(self.buildCurrentLivePayload())
                }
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
        var latestStrokes: Int? = nil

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
                 HKQuantityTypeIdentifier.distanceCycling.rawValue,
                 HKQuantityTypeIdentifier.distanceSwimming.rawValue:
                if let meters = stats.sumQuantity()?.doubleValue(for: .meter()), meters > 0 {
                    latestDistKm = meters / 1000.0
                }
            case HKQuantityTypeIdentifier.swimmingStrokeCount.rawValue:
                if let count = stats.sumQuantity()?.doubleValue(for: .count()), count > 0 {
                    latestStrokes = Int(count.rounded())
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
            if let d = latestDistKm {
                self.distanceKm = d
                if self.activeActivity.isPoolSwim && self.poolLengthMeters >= 10 {
                    let estLaps = Int(((d * 1000.0) / self.poolLengthMeters).rounded())
                    if estLaps > self.swimLapsCount {
                        self.swimLapsCount = estLaps
                    }
                }
            }
            if let st = latestStrokes {
                self.swimStrokesCount = st
            }
        }
    }
}
