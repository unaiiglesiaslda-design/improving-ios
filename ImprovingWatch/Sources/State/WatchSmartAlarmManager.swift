import Foundation
import WatchKit
import WatchConnectivity
import CoreMotion
import HealthKit
import Combine

/// Thread-safe accumulator for 10 Hz watchOS accelerometer samples batched into 15-second epochs.
private final class MotionSampleAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [(x: Double, y: Double, z: Double)] = []

    func append(x: Double, y: Double, z: Double) {
        lock.lock()
        samples.append((x, y, z))
        if samples.count > 600 {
            samples.removeFirst(samples.count - 600)
        }
        lock.unlock()
    }

    func drainAndSummarize(now: Date = Date()) -> SmartMotionEpoch {
        lock.lock()
        let copy = samples
        samples.removeAll(keepingCapacity: true)
        lock.unlock()
        return SmartMotionEpoch.summarizeAccelerometerSamples(copy, timestamp: now)
    }

    func reset() {
        lock.lock()
        samples.removeAll(keepingCapacity: false)
        lock.unlock()
    }
}

/// Thread-safe atomic guard ensuring `WKExtendedRuntimeSession.notifyUser` is called at least once
/// (including synchronously from `extendedRuntimeSessionWillExpire` if needed) without duplicate triggers.
private final class AlarmTriggerFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var triggered = false

    func reset() {
        lock.lock()
        triggered = false
        lock.unlock()
    }

    func markTriggeredIfNeeded() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if triggered { return false }
        triggered = true
        return true
    }

    var isTriggered: Bool {
        lock.lock()
        defer { lock.unlock() }
        return triggered
    }
}

/// Central watchOS Smart Alarm runtime engine powered by `WKExtendedRuntimeSession` (`WKBackgroundModes = alarm`),
/// `CMMotionManager` 10 Hz wrist actigraphy, and `HKAnchoredObjectQuery` heart rate monitoring.
@MainActor
final class WatchSmartAlarmManager: NSObject, ObservableObject {
    static let shared = WatchSmartAlarmManager()

    enum Phase: Equatable {
        case idle
        case armed(windowStart: Date, target: Date)
        case monitoring(windowStart: Date, target: Date)
        case ringing(reason: WatchSmartAlarmTriggerReason, triggeredAt: Date)
        case completedSummary(WatchSmartAlarmWakeRecord)
    }

    @Published var phase: Phase = .idle
    @Published var armedState: WatchSmartAlarmArmedState = .empty()
    @Published var liveLightSleepScore: Double = 0.0
    @Published var liveHrBpm: Int? = nil
    @Published var statusMessage: String? = nil

    weak var watchStore: WatchStore?

    var isRinging: Bool {
        if case .ringing = phase { return true }
        return false
    }

    var isMonitoring: Bool {
        if case .monitoring = phase { return true }
        return false
    }

    var isArmedOrMonitoring: Bool {
        switch phase {
        case .armed, .monitoring: return true
        default: return false
        }
    }

    private var activeSession: WKExtendedRuntimeSession? = nil
    private var activeConfig: WatchSmartAlarmConfig? = nil
    private var activeSchedule: SmartAlarmWindowSchedule? = nil
    private var detector: SmartSleepPhaseDetector? = nil
    private var lastEvaluation: SmartWakeEvaluation? = nil
    private var snoozeCount: Int = 0
    private var isSnoozeCycle: Bool = false

    private let healthStore = HKHealthStore()
    private var hrAnchoredQuery: HKAnchoredObjectQuery? = nil
    private var latestHrBpm: Double? = nil
    private var latestHrDate: Date? = nil
    private var latestAsleepMinutes: Int? = nil

    private let motionManager = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.improving.watch.smartalarm.motion"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .utility
        return q
    }()
    nonisolated private let motionAccumulator = MotionSampleAccumulator()
    nonisolated private let triggerFlag = AlarmTriggerFlag()

    private var evalTimer: Timer? = nil
    private var deadlineTimer: Timer? = nil

    private override init() {
        super.init()
        if var saved = WatchSmartAlarmArmedState.load() {
            // Never claim active `.monitoring` after a cold launch/reboot without a live WKExtendedRuntimeSession.
            if saved.isMonitoring || saved.isRinging {
                saved.isMonitoring = false
                saved.isRinging = false
                WatchSmartAlarmArmedState.save(saved, reloadWidgets: false)
            }
            self.armedState = saved
            if saved.isArmed, let ws = saved.windowStartDate, let target = saved.targetWakeDate, target > Date() {
                self.phase = .armed(windowStart: ws, target: target)
            }
        }
    }

    // MARK: - Arming / Disarming (Must be invoked while Watch app is foreground `.active`)

    @discardableResult
    func arm(config: WatchSmartAlarmConfig, baselineRhr: Double, lightsOutOverride: Date? = nil) -> String {
        let effectiveConfig = WatchSmartAlarmConfig(
            enabled: true,
            targetHour: config.targetHour,
            targetMinute: config.targetMinute,
            windowMinutes: config.windowMinutes,
            mode: config.mode,
            hapticProfile: config.hapticProfile,
            weekdays: config.weekdays,
            snoozeMinutes: config.snoozeMinutes,
            sleepNeedMinutes: config.sleepNeedMinutes,
            backupSoundEnabled: config.backupSoundEnabled
        )

        guard let schedule = SmartWakeEngine.computeNextSchedule(config: effectiveConfig) else {
            let msg = "No se encontró una hora válida de alarma."
            statusMessage = msg
            return msg
        }

        guard schedule.withinWatch36hHorizon else {
            let fmt = Self.dayAndTimeString(schedule.targetWakeDate)
            let msg = "Próxima alarma \(fmt) (>36h). Ármala la noche anterior."
            statusMessage = msg
            return msg
        }

        let preservedLightsOut = lightsOutOverride ?? (armedState.hasActiveLightsOut() ? armedState.lightsOutDate : nil)
        teardownRuntimeSessionAndSensors(invalidateSession: true)
        triggerFlag.reset()
        snoozeCount = 0
        isSnoozeCycle = false

        let session = WKExtendedRuntimeSession()
        session.delegate = self
        self.activeSession = session
        self.activeConfig = effectiveConfig
        self.activeSchedule = schedule
        self.detector = SmartSleepPhaseDetector(
            config: effectiveConfig,
            schedule: schedule,
            baselineSleepingHrBpm: baselineRhr
        )

        if schedule.sessionStartDate.timeIntervalSinceNow <= 5.0 {
            // Wake window is already open (e.g. testing alarm 10 min from now with 30 min window): start immediately!
            session.start()
        } else {
            session.start(at: schedule.sessionStartDate)
        }

        let newState = WatchSmartAlarmArmedState(
            isArmed: true,
            isMonitoring: false,
            isRinging: false,
            windowStartDate: schedule.windowStartDate,
            targetWakeDate: schedule.targetWakeDate,
            configSignature: effectiveConfig.configSignature,
            lastWakeRecord: armedState.lastWakeRecord,
            lightsOutDate: preservedLightsOut,
            updatedAt: Date()
        )
        persistArmedState(newState)
        phase = .armed(windowStart: schedule.windowStartDate, target: schedule.targetWakeDate)
        statusMessage = "Alarma armada · \(effectiveConfig.windowRangeText)"
        WKInterfaceDevice.current().play(.success)

        // Confirm armed session back to iPhone so iPhone UI displays real Watch status (even from cold Shortcuts launch)
        sendArmedNotificationToPhone(
            config: effectiveConfig,
            windowStart: schedule.windowStartDate,
            target: schedule.targetWakeDate,
            lightsOutDate: preservedLightsOut
        )
        return "Alarma armada para \(effectiveConfig.windowRangeText)"
    }

    @discardableResult
    func armFromSavedConfig(markLightsOut: Bool = true) -> String {
        let snap = watchStore?.snapshot ?? WatchSnapshotStore.load()
        var cfg = watchStore?.effectiveSmartAlarmConfig ?? snap?.smartAlarm ?? WatchSmartAlarmConfig(enabled: true)
        cfg.enabled = true
        let rhr = snap?.restingHrForZones ?? snap?.restingHrBpm ?? 55.0
        let lo: Date? = markLightsOut ? Date() : nil
        if let lo {
            watchStore?.reportLightsOutStarted(at: lo)
        }
        return arm(config: cfg, baselineRhr: rhr, lightsOutOverride: lo)
    }

    /// Dedicated "Apagar luces y dormir" action on Apple Watch:
    /// - Stamps the exact bedtime (`lightsOutDate`) for tomorrow's true Sleep Latency calculation.
    /// - Automatically arms the Smart Alarm `WKExtendedRuntimeSession` if enabled.
    /// - Works even without an alarm (e.g. weekends) to measure exact Time to Fall Asleep!
    @discardableResult
    func beginLightsOutSleep(armAlarmIfEnabled: Bool = true, explicitConfig: WatchSmartAlarmConfig? = nil) -> String {
        let now = Date()
        let snap = watchStore?.snapshot ?? WatchSnapshotStore.load()
        let cfg = explicitConfig ?? watchStore?.effectiveSmartAlarmConfig ?? snap?.smartAlarm
        let rhr = snap?.restingHrForZones ?? snap?.restingHrBpm ?? 55.0

        if let store = watchStore {
            store.reportLightsOutStarted(at: now)
        } else {
            sendLightsOutToPhoneFallback(at: now)
        }

        if armAlarmIfEnabled, let activeCfg = cfg, activeCfg.enabled {
            let res = arm(config: activeCfg, baselineRhr: rhr, lightsOutOverride: now)
            // Always persist lightsOutDate locally even if arm() declined (e.g. >36h horizon)
            if armedState.lightsOutDate != now {
                var updated = armedState
                updated.lightsOutDate = now
                updated.updatedAt = now
                persistArmedState(updated)
            }
            statusMessage = "Luces apagadas \(Self.hhmmString(now)) · \(res)"
            return statusMessage ?? res
        }

        var updated = armedState
        updated.lightsOutDate = now
        updated.updatedAt = now
        persistArmedState(updated)
        WKInterfaceDevice.current().play(.success)
        let msg = "Buenas noches · Luces apagadas \(Self.hhmmString(now))"
        statusMessage = msg
        return msg
    }

    func cancelLightsOut() {
        let wakeIso = SmartWakeEngine.wakeDateIso(forLightsOut: armedState.lightsOutDate ?? Date())
        var updated = armedState
        updated.lightsOutDate = nil
        updated.updatedAt = Date()
        persistArmedState(updated)
        watchStore?.reportLightsOutCancelled(wakeDateIso: wakeIso)
        statusMessage = "Hora de acostarte cancelada"
        WKInterfaceDevice.current().play(.click)
    }

    func disarm() {
        let preservedLightsOut = armedState.hasActiveLightsOut() ? armedState.lightsOutDate : nil
        teardownRuntimeSessionAndSensors(invalidateSession: true)
        triggerFlag.reset()
        snoozeCount = 0
        isSnoozeCycle = false
        let cleared = WatchSmartAlarmArmedState(
            isArmed: false,
            isMonitoring: false,
            isRinging: false,
            windowStartDate: nil,
            targetWakeDate: nil,
            configSignature: "",
            lastWakeRecord: armedState.lastWakeRecord,
            lightsOutDate: preservedLightsOut,
            updatedAt: Date()
        )
        persistArmedState(cleared)
        phase = .idle
        statusMessage = "Alarma desarmada"
        WKInterfaceDevice.current().play(.click)
        watchStore?.reportSmartAlarmDisarmed()
    }

    /// Called by `ImprovingWatchAppDelegate.handle(_ extendedRuntimeSession:)` when watchOS wakes
    /// the Watch app in background at the start of the Smart Alarm wake window.
    func handleSystemResumedSession(_ session: WKExtendedRuntimeSession) {
        self.activeSession = session
        session.delegate = self

        let snap = watchStore?.snapshot ?? WatchSnapshotStore.load()
        if activeConfig == nil {
            let localCfg: WatchSmartAlarmConfig? = {
                guard let data = UserDefaults.standard.data(forKey: "improving.watch.local_alarm_cfg.v1") else { return nil }
                return try? JSONDecoder().decode(WatchSmartAlarmConfig.self, from: data)
            }()
            activeConfig = watchStore?.effectiveSmartAlarmConfig ?? localCfg ?? snap?.smartAlarm ?? WatchSmartAlarmConfig(enabled: true)
        }
        if activeSchedule == nil {
            let saved = WatchSmartAlarmArmedState.load()
            if let ws = saved?.windowStartDate, let target = saved?.targetWakeDate {
                activeSchedule = SmartAlarmWindowSchedule(
                    sessionStartDate: ws,
                    windowStartDate: ws,
                    targetWakeDate: target,
                    effectiveWindowMinutes: activeConfig?.effectiveWindowMinutes ?? 20,
                    withinWatch36hHorizon: true
                )
            } else if let cfg = activeConfig {
                activeSchedule = SmartWakeEngine.computeNextSchedule(config: cfg)
            }
        }
        if detector == nil, let cfg = activeConfig, let sched = activeSchedule {
            let rhr = snap?.restingHrForZones ?? snap?.restingHrBpm ?? 55.0
            detector = SmartSleepPhaseDetector(config: cfg, schedule: sched, baselineSleepingHrBpm: rhr)
        }

        if session.state == .running {
            beginMonitoringWindow()
        }
    }

    // MARK: - Live Wake Window Monitoring

    private func beginMonitoringWindow() {
        guard !triggerFlag.isTriggered else { return }
        guard let cfg = activeConfig, let sched = activeSchedule else {
            triggerWakeAlarm(reason: .hardDeadline, evaluation: nil)
            return
        }

        // If already past deadline when resumed, fire immediately!
        let now = Date()
        if now >= sched.targetWakeDate {
            let reason: WatchSmartAlarmTriggerReason = isSnoozeCycle ? .snoozeComplete : (cfg.mode == .exactTime ? .exactTime : .hardDeadline)
            triggerWakeAlarm(reason: reason, evaluation: nil)
            return
        }

        phase = .monitoring(windowStart: sched.windowStartDate, target: sched.targetWakeDate)
        var updated = armedState
        updated.isArmed = true
        updated.isMonitoring = true
        updated.isRinging = false
        updated.windowStartDate = sched.windowStartDate
        updated.targetWakeDate = sched.targetWakeDate
        updated.updatedAt = now
        persistArmedState(updated)

        startWristSensors(mode: cfg.mode)
        scheduleMonitoringTimers(targetWakeDate: sched.targetWakeDate, isSnooze: isSnoozeCycle)
    }

    private func startWristSensors(mode: WatchSmartAlarmMode) {
        motionAccumulator.reset()

        // 1. 10 Hz accelerometer on utility queue (minimal battery impact over <= 30 min window)
        if motionManager.isAccelerometerAvailable {
            motionManager.accelerometerUpdateInterval = 0.1
            let accBuffer = motionAccumulator
            motionManager.startAccelerometerUpdates(to: motionQueue) { data, _ in
                guard let acc = data?.acceleration else { return }
                accBuffer.append(x: acc.x, y: acc.y, z: acc.z)
            }
        }

        // 2. Recent nocturnal HR seed (last 90 min) + live HKAnchoredObjectQuery for HR elevation
        guard HKHealthStore.isHealthDataAvailable(),
              let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return }

        let lookback90 = Date().addingTimeInterval(-90 * 60)
        let pred = HKQuery.predicateForSamples(withStart: lookback90, end: nil, options: .strictStartDate)
        let sortAsc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        let seedQuery = HKSampleQuery(sampleType: hrType, predicate: pred, limit: 48, sortDescriptors: [sortAsc]) { [weak self] _, samples, _ in
            guard let qSamples = samples as? [HKQuantitySample], !qSamples.isEmpty else { return }
            let unit = HKUnit.count().unitDivided(by: .minute())
            let bpms = qSamples.map { $0.quantity.doubleValue(for: unit) }
            let last = qSamples.last
            let lastBpm = last?.quantity.doubleValue(for: unit)
            let lastDate = last?.endDate
            Task { @MainActor [weak self] in
                self?.detector?.ingestPreWindowNocturnalHrSamples(bpms)
                if let b = lastBpm, let d = lastDate {
                    self?.latestHrBpm = b
                    self?.latestHrDate = d
                    self?.liveHrBpm = Int(b.rounded())
                }
            }
        }
        healthStore.execute(seedQuery)

        let livePred = HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-10 * 60), end: nil, options: .strictStartDate)
        let anchored = HKAnchoredObjectQuery(
            type: hrType,
            predicate: livePred,
            anchor: nil,
            limit: HKObjectQueryNoLimit
        ) { [weak self] _, samples, _, _, _ in
            self?.consumeLiveHr(samples)
        }
        anchored.updateHandler = { [weak self] _, samples, _, _, _ in
            self?.consumeLiveHr(samples)
        }
        hrAnchoredQuery = anchored
        healthStore.execute(anchored)

        // 3. Optional sleep duration lookup for WHOOP-style Sleep Goal mode (authorized + periodic refresh + WCSession fallback)
        if mode == .sleepGoal {
            refreshSleepGoalMinutesFromHealthKit(requestAuthIfNeeded: true)
        }
    }

    private func refreshSleepGoalMinutesFromHealthKit(requestAuthIfNeeded: Bool = false) {
        if let snap = watchStore?.snapshot, !snap.isStale(), let snapSleepMin = snap.sleepDetail?.asleepMinutes, snapSleepMin >= 60 {
            if latestAsleepMinutes == nil || snapSleepMin > (latestAsleepMinutes ?? 0) {
                latestAsleepMinutes = snapSleepMin
            }
        }
        guard HKHealthStore.isHealthDataAvailable(),
              let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return }

        let runQuery = { [weak self] in
            guard let self else { return }
            let startOfNight = Date().addingTimeInterval(-12 * 3600)
            let sPred = HKQuery.predicateForSamples(withStart: startOfNight, end: nil, options: [])
            let sQuery = HKSampleQuery(sampleType: sleepType, predicate: sPred, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { [weak self] _, samples, _ in
                guard let cats = samples as? [HKCategorySample], !cats.isEmpty else { return }
                let asleepValues: Set<Int> = [
                    HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
                    HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                    HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                    HKCategoryValueSleepAnalysis.asleepREM.rawValue
                ]
                let spans: [(start: Date, end: Date)] = cats.compactMap { c in
                    guard asleepValues.contains(c.value), c.endDate > c.startDate else { return nil }
                    return (c.startDate, c.endDate)
                }.sorted { $0.start < $1.start }
                var merged: [(start: Date, end: Date)] = []
                for span in spans {
                    if var last = merged.last, span.start <= last.end {
                        last.end = max(last.end, span.end)
                        merged[merged.count - 1] = last
                    } else {
                        merged.append(span)
                    }
                }
                let totalSec = merged.reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) }
                let mins = Int((totalSec / 60.0).rounded())
                if mins >= 60 {
                    Task { @MainActor [weak self] in
                        self?.latestAsleepMinutes = max(self?.latestAsleepMinutes ?? 0, mins)
                    }
                }
            }
            self.healthStore.execute(sQuery)
        }

        if requestAuthIfNeeded {
            healthStore.requestAuthorization(toShare: nil, read: [sleepType]) { _, _ in
                Task { @MainActor in
                    runQuery()
                }
            }
        } else {
            runQuery()
        }
    }

    nonisolated private func consumeLiveHr(_ samples: [HKSample]?) {
        guard let qSamples = samples as? [HKQuantitySample],
              let latest = qSamples.max(by: { $0.endDate < $1.endDate }) else { return }
        let unit = HKUnit.count().unitDivided(by: .minute())
        let bpm = latest.quantity.doubleValue(for: unit)
        let dt = latest.endDate
        guard (32.0...160.0).contains(bpm) else { return }
        Task { @MainActor [weak self] in
            self?.latestHrBpm = bpm
            self?.latestHrDate = dt
            self?.liveHrBpm = Int(bpm.rounded())
        }
    }

    private func scheduleMonitoringTimers(targetWakeDate: Date, isSnooze: Bool) {
        evalTimer?.invalidate()
        deadlineTimer?.invalidate()

        // 15-second biometric evaluation loop
        evalTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateEpochTick()
            }
        }

        // Exact hard-deadline fail-safe timer (fires on the dot at targetWakeDate!)
        let secsToDeadline = max(targetWakeDate.timeIntervalSinceNow, 1.0)
        deadlineTimer = Timer.scheduledTimer(withTimeInterval: secsToDeadline, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let reason: WatchSmartAlarmTriggerReason = isSnooze
                    ? .snoozeComplete
                    : (self.activeConfig?.mode == .exactTime ? .exactTime : .hardDeadline)
                self.triggerWakeAlarm(reason: reason, evaluation: self.lastEvaluation)
            }
        }
    }

    private func evaluateEpochTick() {
        guard !triggerFlag.isTriggered else { return }
        let now = Date()
        if activeConfig?.mode == .sleepGoal, Int(now.timeIntervalSinceReferenceDate) % 60 < 15 {
            refreshSleepGoalMinutesFromHealthKit(requestAuthIfNeeded: false)
        }
        let epoch = motionAccumulator.drainAndSummarize(now: now)
        let hrAge = latestHrDate.map { now.timeIntervalSince($0) }

        guard var det = detector else {
            if let target = activeSchedule?.targetWakeDate, now >= target {
                triggerWakeAlarm(reason: .hardDeadline, evaluation: nil)
            }
            return
        }

        let eval = det.evaluate(
            now: now,
            motionEpoch: epoch,
            recentHrBpm: latestHrBpm,
            hrSampleAgeSeconds: hrAge,
            estimatedAsleepMinutes: latestAsleepMinutes
        )
        self.detector = det
        self.lastEvaluation = eval
        self.liveLightSleepScore = eval.lightSleepScore

        if eval.shouldTrigger {
            let reason = isSnoozeCycle ? .snoozeComplete : (eval.reason ?? .hardDeadline)
            triggerWakeAlarm(reason: reason, evaluation: eval)
        }
    }

    // MARK: - Progressive Silent Haptic Trigger, Dismiss & Snooze

    private func triggerWakeAlarm(reason: WatchSmartAlarmTriggerReason, evaluation: SmartWakeEvaluation?) {
        guard triggerFlag.markTriggeredIfNeeded() else { return }
        stopSensorsAndTimersOnly()

        let triggeredAt = Date()
        let profile = activeConfig?.hapticProfile ?? .gentleRamp
        let initialStep = SmartWakeEngine.hapticRampStep(elapsedSeconds: 0, profile: profile)
        let initialHaptic = Self.wkHaptic(forTier: initialStep.tier)

        if let session = activeSession, session.state == .running {
            session.notifyUser(hapticType: initialHaptic) { hapticPtr in
                let elapsed = Date().timeIntervalSince(triggeredAt)
                let step = SmartWakeEngine.hapticRampStep(elapsedSeconds: elapsed, profile: profile)
                hapticPtr.pointee = Self.wkHaptic(forTier: step.tier)
                return step.intervalSeconds
            }
        } else {
            // Foreground fallback if session already closed
            WKInterfaceDevice.current().play(initialHaptic)
        }

        phase = .ringing(reason: reason, triggeredAt: triggeredAt)
        var updated = armedState
        updated.isRinging = true
        updated.isMonitoring = false
        updated.updatedAt = triggeredAt
        persistArmedState(updated)
    }

    func dismissRingingAlarm() {
        let now = Date()
        let reason: WatchSmartAlarmTriggerReason = {
            if case .ringing(let r, _) = phase { return r }
            return .hardDeadline
        }()
        let cfg = activeConfig ?? watchStore?.snapshot?.smartAlarm ?? WatchSmartAlarmConfig(enabled: true)
        let targetDate = activeSchedule?.targetWakeDate ?? now
        let minsBefore = max(Int((targetDate.timeIntervalSince(now) / 60.0).rounded()), 0)

        let record = WatchSmartAlarmWakeRecord(
            dateIso: watchStore?.currentIsoDay() ?? Self.isoDayString(now),
            targetWakeDate: targetDate,
            actualWakeDate: now,
            windowMinutes: cfg.effectiveWindowMinutes,
            minutesBeforeDeadline: minsBefore,
            lightSleepScore: lastEvaluation?.lightSleepScore ?? liveLightSleepScore,
            peakMotionG: detector?.maxObservedMotionG ?? 0.0,
            hrElevationBpm: lastEvaluation?.hrElevationBpm,
            reason: reason,
            mode: cfg.mode,
            snoozeCount: snoozeCount
        )

        teardownRuntimeSessionAndSensors(invalidateSession: true)
        triggerFlag.reset()
        snoozeCount = 0
        isSnoozeCycle = false

        let finishedState = WatchSmartAlarmArmedState(
            isArmed: false,
            isMonitoring: false,
            isRinging: false,
            windowStartDate: nil,
            targetWakeDate: nil,
            configSignature: "",
            lastWakeRecord: record,
            lightsOutDate: armedState.lightsOutDate,
            updatedAt: now
        )
        persistArmedState(finishedState)
        phase = .completedSummary(record)
        WKInterfaceDevice.current().play(.success)

        // Sync wake record to iPhone & cancel iPhone backup notification cleanly (works even after cold background wake!)
        if let store = watchStore {
            store.reportSmartAlarmDismissed(record: record)
        } else if WCSession.isSupported() {
            let ev = WatchInboundEvent(kind: .smartAlarmDismissed, dateIso: record.dateIso, wakeRecord: record)
            if let payload = ev.encodedUserInfo() {
                let s = WCSession.default
                if s.activationState == .activated {
                    s.transferUserInfo(payload)
                }
            }
        }
    }

    func snoozeRingingAlarm() {
        let cfg = activeConfig ?? watchStore?.snapshot?.smartAlarm ?? WatchSmartAlarmConfig(enabled: true)
        let snoozeMin = max(cfg.snoozeMinutes, 5)
        let now = Date()
        let nextTarget = now.addingTimeInterval(TimeInterval(snoozeMin * 60))
        let nextStart = now.addingTimeInterval(TimeInterval(max(snoozeMin * 60 - 20, 5)))

        teardownRuntimeSessionAndSensors(invalidateSession: true)
        triggerFlag.reset()
        snoozeCount += 1
        isSnoozeCycle = true

        let snoozeSched = SmartAlarmWindowSchedule(
            sessionStartDate: nextStart,
            windowStartDate: nextTarget,
            targetWakeDate: nextTarget,
            effectiveWindowMinutes: 0,
            withinWatch36hHorizon: true
        )
        let snap = watchStore?.snapshot ?? WatchSnapshotStore.load()
        let rhr = snap?.restingHrForZones ?? snap?.restingHrBpm ?? 55.0
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        self.activeSession = session
        self.activeConfig = cfg
        self.activeSchedule = snoozeSched
        self.detector = SmartSleepPhaseDetector(config: cfg, schedule: snoozeSched, baselineSleepingHrBpm: rhr)
        session.start(at: nextStart)

        let snoozeState = WatchSmartAlarmArmedState(
            isArmed: true,
            isMonitoring: false,
            isRinging: false,
            windowStartDate: nextTarget,
            targetWakeDate: nextTarget,
            configSignature: cfg.configSignature,
            lastWakeRecord: armedState.lastWakeRecord,
            lightsOutDate: armedState.lightsOutDate,
            updatedAt: now
        )
        persistArmedState(snoozeState)
        phase = .armed(windowStart: nextStart, target: nextTarget)
        statusMessage = "Pospuesta +\(snoozeMin) min"
        WKInterfaceDevice.current().play(.click)
        sendArmedNotificationToPhone(
            config: cfg,
            windowStart: nextTarget,
            target: nextTarget,
            lightsOutDate: armedState.lightsOutDate
        )
    }

    func acknowledgeWakeSummary() {
        phase = .idle
    }

    // MARK: - Cleanup & Persistence Helpers

    private func stopSensorsAndTimersOnly() {
        evalTimer?.invalidate()
        evalTimer = nil
        deadlineTimer?.invalidate()
        deadlineTimer = nil
        if motionManager.isAccelerometerActive {
            motionManager.stopAccelerometerUpdates()
        }
        if let q = hrAnchoredQuery {
            healthStore.stop(q)
            hrAnchoredQuery = nil
        }
    }

    private func teardownRuntimeSessionAndSensors(invalidateSession: Bool) {
        stopSensorsAndTimersOnly()
        if invalidateSession, let s = activeSession {
            if s.state == .scheduled || s.state == .running {
                s.invalidate()
            }
        }
        activeSession = nil
    }

    private func persistArmedState(_ state: WatchSmartAlarmArmedState) {
        armedState = state
        WatchSmartAlarmArmedState.save(state, reloadWidgets: true)
    }

    private func sendArmedNotificationToPhone(
        config: WatchSmartAlarmConfig,
        windowStart: Date,
        target: Date,
        lightsOutDate: Date?
    ) {
        if let store = watchStore {
            store.reportSmartAlarmArmed(
                config: config,
                windowStart: windowStart,
                target: target,
                lightsOutDate: lightsOutDate
            )
            return
        }
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated else { return }
        let ev = WatchInboundEvent(
            kind: .smartAlarmArmed,
            dateIso: Self.isoDayString(target),
            smartAlarmConfig: config,
            alarmWindowStartEpoch: windowStart.timeIntervalSince1970,
            alarmTargetWakeEpoch: target.timeIntervalSince1970,
            lightsOutEpoch: lightsOutDate?.timeIntervalSince1970
        )
        if let payload = ev.encodedUserInfo() {
            s.transferUserInfo(payload)
        }
    }

    private func sendLightsOutToPhoneFallback(at date: Date) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated else { return }
        let wakeIso = SmartWakeEngine.wakeDateIso(forLightsOut: date)
        let ev = WatchInboundEvent(
            kind: .lightsOutStarted,
            dateIso: wakeIso,
            lightsOutEpoch: date.timeIntervalSince1970
        )
        if let payload = ev.encodedUserInfo() {
            s.transferUserInfo(payload)
        }
    }

    nonisolated private static func wkHaptic(forTier tier: Int) -> WKHapticType {
        switch tier {
        case 0: return .directionUp
        case 1: return .notification
        default: return .retry
        }
    }

    private static func dayAndTimeString(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "es_ES")
        fmt.dateFormat = "EEE HH:mm"
        return fmt.string(from: date)
    }

    private static func isoDayString(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    private static func hhmmString(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

// MARK: - WKExtendedRuntimeSessionDelegate

extension WatchSmartAlarmManager: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in
            self.beginMonitoringWindow()
        }
    }

    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        // Synchronous fail-safe: guarantee user is woken AND Apple's mandatory `notifyUser` contract is fulfilled
        if triggerFlag.markTriggeredIfNeeded() {
            extendedRuntimeSession.notifyUser(hapticType: .notification)
            Task { @MainActor in
                self.stopSensorsAndTimersOnly()
                var ringing = self.armedState
                ringing.isArmed = true
                ringing.isMonitoring = false
                ringing.isRinging = true
                ringing.updatedAt = Date()
                self.persistArmedState(ringing)
                self.phase = .ringing(reason: .sessionExpiringFailSafe, triggeredAt: Date())
            }
        }
    }

    nonisolated func extendedRuntimeSession(
        _ extendedRuntimeSession: WKExtendedRuntimeSession,
        didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
        error: Error?
    ) {
        Task { @MainActor in
            guard self.activeSession === extendedRuntimeSession else { return }
            self.stopSensorsAndTimersOnly()
            self.activeSession = nil
            if reason != .none {
                var cleared = self.armedState
                cleared.isArmed = false
                cleared.isMonitoring = false
                cleared.isRinging = false
                cleared.updatedAt = Date()
                self.persistArmedState(cleared)
                if !self.isRinging && !self.triggerFlag.isTriggered {
                    self.phase = .idle
                    self.statusMessage = reason == .expired
                        ? "Ventana finalizada · Respaldo iPhone activo"
                        : "Sesión Watch interrumpida · Respaldo iPhone activo"
                }
            }
        }
    }
}
