#if os(iOS)
import Foundation
import WatchConnectivity

/// iOS-side `WatchConnectivity` bridge connecting `ImprovingStore` <-> `ImprovingWatch`.
/// - Pushes compact, size-guarded `ImprovingWatchSnapshot` updates via `updateApplicationContext`
///   AND instant `sendMessage` whenever the Watch is reachable (sub-100ms live wrist updates).
/// - Never poisons `lastPushedSnapshot` before `WCSession` activation & transfer succeed.
/// - Auto-pushes fresh state immediately when `sessionReachabilityDidChange` flips to `true`.
/// - Receives guaranteed-delivery `WatchInboundEvent` actions from the Watch (water glasses, Diario quick habits,
///   RPE edits, Smart Alarm & Lights Out, Strength & Cardio workouts) with strict `eventId` deduplication.
@MainActor
final class WatchConnectivityBridge: NSObject {
    static let shared = WatchConnectivityBridge()

    private weak var store: ImprovingStore?
    private var lastPushedSnapshot: ImprovingWatchSnapshot? = nil
    private static let processedIdsKey = "improving_watch_processed_event_ids_v1"
    private var processedEventIds: Set<String> = []
    private var processedEventOrder: [String] = []
    private var isActivated = false
    private let encodeQueue = DispatchQueue(label: "com.improving.watch.encode", qos: .utility)

    /// Fast O(1) gate so `ImprovingStore.pushWatchSnapshotNow` skips the 470-line `buildWatchSnapshot()`
    /// completely when no paired Apple Watch with ImprovingWatch installed is active!
    var canDeliverToWatch: Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        return session.activationState == .activated && session.isPaired && session.isWatchAppInstalled
    }

    override init() {
        super.init()
        let saved = UserDefaults.standard.stringArray(forKey: Self.processedIdsKey) ?? []
        self.processedEventOrder = Array(saved.suffix(200))
        self.processedEventIds = Set(self.processedEventOrder)
    }

    func activate(store: ImprovingStore) {
        self.store = store
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        if !isActivated {
            isActivated = true
            session.activate()
        } else if canDeliverToWatch {
            let snap = store.buildWatchSnapshot()
            pushSnapshot(snap, force: true)
        }
    }

    func pushSnapshot(_ snapshot: ImprovingWatchSnapshot, force: Bool = false) {
        guard canDeliverToWatch else { return }
        guard force || lastPushedSnapshot == nil || !lastPushedSnapshot!.visibleStateEquals(snapshot) else {
            return
        }

        // Offload multi-pass `compacted(maxBytes:)` + JSON encoding off MainActor!
        encodeQueue.async { [weak self] in
            let compactSnap = snapshot.compacted(maxBytes: 50_000)
            guard let data = try? JSONEncoder().encode(compactSnap) else { return }
            Task { @MainActor [weak self] in
                guard let self, self.canDeliverToWatch else { return }
                let payload: [String: Any] = [WatchSnapshotStore.contextPayloadKey: data]
                let session = WCSession.default
                var delivered = false
                do {
                    try session.updateApplicationContext(payload)
                    delivered = true
                } catch {
                    session.transferUserInfo(payload)
                }

                if session.isReachable {
                    session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
                    delivered = true
                }

                if delivered {
                    self.lastPushedSnapshot = snapshot
                }
            }
        }
    }

    /// Sends a bidirectional workout command (`start`, `pause`, `resume`, `finish`, `discard`, `markLap`, `setProImuStreaming`, `syncExerciseName`)
    /// from iPhone to the paired Apple Watch (`ImprovingWatch`).
    func sendWorkoutRemoteCommand(_ command: WatchWorkoutRemoteCommand, durable: Bool = true) {
        guard canDeliverToWatch, let payload = command.encodedUserInfo() else { return }
        let session = WCSession.default
        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: nil,
                errorHandler: { _ in
                    if durable {
                        session.transferUserInfo(payload)
                    }
                }
            )
        } else if durable {
            session.transferUserInfo(payload)
        }
    }

    /// Applies an inbound event from Apple Watch into `ImprovingStore` idempotently.
    /// Returns `true` if applied, `false` if duplicate or invalid.
    @discardableResult
    func handleInboundEvent(_ event: WatchInboundEvent, into targetStore: ImprovingStore? = nil) -> Bool {
        guard let activeStore = targetStore ?? store ?? ImprovingStore.activeSharedStore else { return false }

        // Fast-path high-rate live telemetry & device status heartbeats so they NEVER evict durable action IDs!
        if event.kind == .liveWorkoutTelemetry {
            if let live = event.liveWorkout {
                activeStore.recordWatchWornSignal(at: event.createdAt)
                activeStore.liveWorkout.handleWatchLiveTelemetry(live, store: activeStore)
                if activeStore.liveWorkout.isProVbtModeActive || activeStore.liveStrengthSession.isSessionActive {
                    activeStore.liveStrengthSession.handleWatchLiveTelemetry(live, store: activeStore)
                }
            }
            return true
        }
        if event.kind == .watchDeviceStatus {
            activeStore.recordWatchDeviceStatus(
                batteryPct: event.watchBatteryPct,
                isCharging: event.watchIsCharging,
                at: event.createdAt
            )
            return true
        }

        guard !processedEventIds.contains(event.eventId) else { return false }

        processedEventIds.insert(event.eventId)
        processedEventOrder.append(event.eventId)
        if processedEventOrder.count > 200 {
            let overflow = processedEventOrder.removeFirst()
            processedEventIds.remove(overflow)
        }
        UserDefaults.standard.set(processedEventOrder, forKey: Self.processedIdsKey)

        let iso = AppSecurityGuard.isValidIsoDate(event.dateIso)
            ? event.dateIso
            : activeStore.isoFormatter.string(from: Date())

        switch event.kind {
        case .addWaterGlass:
            let delta = min(max(event.waterDelta ?? 1, -10), 10)
            let currentGlasses = activeStore.hydrationGlassesByDate[iso] ?? 0
            if delta >= 0 {
                activeStore.hydrationGlassesByDate[iso] = min(currentGlasses + delta, 30)
            } else {
                let toRemove = abs(delta)
                if currentGlasses >= toRemove {
                    activeStore.hydrationGlassesByDate[iso] = currentGlasses - toRemove
                } else {
                    // Spill remaining decrement into ml-based hydration so `-1 vaso` works even when hydration was logged in ml!
                    let leftoverGlasses = toRemove - currentGlasses
                    activeStore.hydrationGlassesByDate[iso] = 0
                    let extraMl = activeStore.manualNutrientsByDate[iso]?["hidratacion_extra_ml"] ?? 0.0
                    let nextExtra = max(extraMl - Double(leftoverGlasses) * 250.0, 0.0)
                    if nextExtra > 0 {
                        var dayMap = activeStore.manualNutrientsByDate[iso] ?? [:]
                        dayMap["hidratacion_extra_ml"] = nextExtra
                        activeStore.manualNutrientsByDate[iso] = dayMap
                    } else {
                        activeStore.manualNutrientsByDate[iso]?.removeValue(forKey: "hidratacion_extra_ml")
                    }
                }
            }
            activeStore.dataRevision += 1
            activeStore.persistState()
            activeStore.pushWatchSnapshotNow(force: true)
            return true

        case .toggleHabit:
            guard let habitId = event.habitId, !habitId.isEmpty else { return false }
            let enabled = event.habitEnabled ?? true
            let timeStr = AppFormatters.hhmm.string(from: event.createdAt)
            activeStore.setJournalCheck(
                habitId: habitId,
                state: enabled ? .yes : .unset,
                for: iso,
                eventTime: enabled ? timeStr : nil
            )
            activeStore.pushWatchSnapshotNow(force: true)
            return true

        case .completeStrengthSession:
            activeStore.recordWatchWornSignal(at: event.createdAt)
            // Deduplicate if iPhone's unified `LiveWorkoutCoordinator` already saved this exact `sessionId`!
            if activeStore.liveWorkout.hasLocallySavedSession(sessionId: event.sessionId) {
                if let sid = event.sessionId,
                   var day = activeStore.realHistory[iso],
                   let idx = day.workouts.firstIndex(where: { $0.id == "live_wk_\(sid)" }) {
                    if let avgHr = event.avgHrBpm, avgHr > 30, day.workouts[idx].avgHrBpm <= 0 {
                        day.workouts[idx].avgHrBpm = min(avgHr, 235)
                    }
                    if let k = event.kcal, k > day.workouts[idx].kcal {
                        day.workouts[idx].kcal = min(k, 8000)
                    }
                    activeStore.realHistory[iso] = day
                    activeStore.dataRevision += 1
                    activeStore.persistState()
                }
                return true
            }
            let rawTitle = (event.workoutTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? event.workoutTitle!
                : "Fuerza · Apple Watch"
            let title = AppSecurityGuard.sanitizeUntrustedTextForAI(rawTitle, maxLength: 120)
            let dur = min(max(event.durationMin ?? 30, 5), 600)
            let kcal = min(max(event.kcal ?? dur * 5, 20), 8000)
            let clampedRpe = event.rpe.map { min(max($0, 1), 10) }
            let loggedSets: [StrengthLoggedSet] = (event.completedSets ?? []).prefix(64).map { s in
                let muscles = s.primaryMuscleRawValues.compactMap { MuscleGroupKind(rawValue: $0) }
                return StrengthLoggedSet(
                    id: UUID().uuidString,
                    dateIso: iso,
                    exercise: AppSecurityGuard.sanitizeUntrustedTextForAI(s.exercise, maxLength: 80),
                    reps: min(max(s.reps, 1), 500),
                    weightKg: min(max(s.weightKg, 0.0), 1000.0),
                    primaryMuscles: muscles,
                    secondaryMuscles: [],
                    completed: true
                )
            }
            let watchAvgHr = event.avgHrBpm.map { min(max($0, 0), 235) } ?? 0
            activeStore.logCompletedStrengthSession(
                title: title.isEmpty ? "Fuerza · Apple Watch" : title,
                durationMin: dur,
                kcal: kcal,
                sets: loggedSets,
                rpe: clampedRpe,
                notifyIfFresh: true,
                dateIso: iso,
                endedAt: event.createdAt,
                customWorkoutId: "watch_strength_\(event.eventId)",
                sourceName: "Apple Watch",
                avgHrBpm: watchAvgHr
            )
            activeStore.pushWatchSnapshotNow(force: true)
            #if os(iOS)
            if activeStore.healthKitAuthorized {
                Task { @MainActor [weak activeStore] in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    await activeStore?.syncRecentAppleHealth(days: 1, showBanner: false)
                }
            }
            #endif
            return true

        case .logCardioWorkout:
            activeStore.recordWatchWornSignal(at: event.createdAt)
            // Deduplicate if iPhone's unified `LiveWorkoutCoordinator` already saved this exact `sessionId`!
            if activeStore.liveWorkout.hasLocallySavedSession(sessionId: event.sessionId) {
                if let sid = event.sessionId,
                   var day = activeStore.realHistory[iso],
                   let idx = day.workouts.firstIndex(where: { $0.id == "live_wk_\(sid)" }) {
                    if let avgHr = event.avgHrBpm, avgHr > 30, day.workouts[idx].avgHrBpm <= 0 {
                        day.workouts[idx].avgHrBpm = min(avgHr, 235)
                    }
                    if let k = event.kcal, k > day.workouts[idx].kcal {
                        day.workouts[idx].kcal = min(k, 8000)
                    }
                    if let dk = event.distanceKm, dk > (day.workouts[idx].distanceKm ?? 0) {
                        day.workouts[idx].distanceKm = min(dk, 500)
                    }
                    activeStore.realHistory[iso] = day
                    activeStore.dataRevision += 1
                    activeStore.persistState()
                }
                return true
            }
            let rawTitle = (event.workoutTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? event.workoutTitle!
                : "Entreno · Apple Watch"
            let title = AppSecurityGuard.sanitizeUntrustedTextForAI(rawTitle, maxLength: 120)
            let safeTitle = title.isEmpty ? "Entreno · Apple Watch" : title
            let dur = min(max(event.durationMin ?? 20, 1), 600)
            let kcal = min(max(event.kcal ?? dur * 7, 15), 8000)
            let endDate = event.createdAt
            let startDate = endDate.addingTimeInterval(-Double(dur * 60))
            let rangeStr = "\(AppFormatters.hhmmString(from: startDate)) - \(AppFormatters.hhmmString(from: endDate))"
            let wk = EffortEventItem(
                id: "watch_cardio_\(event.eventId)",
                title: safeTitle,
                timeRange: rangeStr,
                durationMin: dur,
                avgHrBpm: min(max(event.avgHrBpm ?? 0, 0), 240),
                strainScore: 0,
                strainPct: 0,
                categoryLabel: safeTitle,
                kcal: kcal,
                distanceKm: event.distanceKm.map { min(max($0, 0), 500) },
                dateIso: iso,
                startEpochSec: Int64(startDate.timeIntervalSince1970),
                rpe: event.rpe.map { min(max($0, 1), 10) },
                activeDurationSec: dur * 60,
                totalDurationSec: dur * 60,
                sourceName: "Apple Watch"
            )
            activeStore.updateWorkout(wk, originalDateIso: iso)
            if let saved = activeStore.realHistory[iso]?.workouts.first(where: { $0.id == wk.id }) {
                activeStore.notifySingleFinishedWorkoutIfEligible(saved, dateIso: iso)
            } else {
                activeStore.notifySingleFinishedWorkoutIfEligible(wk, dateIso: iso)
            }
            activeStore.pushWatchSnapshotNow(force: true)
            #if os(iOS)
            if activeStore.healthKitAuthorized {
                Task { @MainActor [weak activeStore] in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    await activeStore?.syncRecentAppleHealth(days: 1, showBanner: false)
                }
            }
            #endif
            return true

        case .smartAlarmArmed:
            if let cfg = event.alarmConfig, let target = event.alarmTargetDate {
                activeStore.recordWatchSmartAlarmArmed(
                    config: cfg,
                    windowStart: event.alarmWindowStartDate ?? target,
                    target: target,
                    lightsOutDate: event.lightsOutDate
                )
            }
            activeStore.pushWatchSnapshotNow(force: true)
            return true

        case .smartAlarmDismissed:
            if let rec = event.wakeRecord {
                activeStore.recordWatchSmartAlarmDismissed(record: rec)
            }
            activeStore.pushWatchSnapshotNow(force: true)
            return true

        case .smartAlarmDisarmed:
            activeStore.recordWatchSmartAlarmDisarmed()
            activeStore.pushWatchSnapshotNow(force: true)
            return true

        case .updateSmartAlarmConfig:
            if let cfg = event.alarmConfig {
                activeStore.applyWatchSmartAlarmConfigUpdate(cfg)
            }
            activeStore.pushWatchSnapshotNow(force: true)
            return true

        case .lightsOutStarted:
            activeStore.beginLightsOutSleep(at: event.lightsOutDate ?? event.createdAt)
            activeStore.pushWatchSnapshotNow(force: true)
            return true

        case .lightsOutCancelled:
            activeStore.cancelLightsOutSleep(forWakeDateIso: event.dateIso.isEmpty ? nil : event.dateIso)
            activeStore.pushWatchSnapshotNow(force: true)
            return true

        case .updateWorkoutRpe:
            guard let wid = event.workoutId, !wid.isEmpty, let newRpe = event.rpe else { return false }
            let clamped = min(max(newRpe, 1), 10)
            if let existingDay = activeStore.realHistory[iso],
               existingDay.workouts.contains(where: { $0.id == wid }) {
                activeStore.updateWorkoutRPE(workoutId: wid, dateIso: iso, rpe: clamped)
                activeStore.pushWatchSnapshotNow(force: true)
                return true
            }
            return false

        case .liveWorkoutStarted:
            activeStore.recordWatchWornSignal(at: event.createdAt)
            if let live = event.liveWorkout {
                activeStore.liveWorkout.handleWatchLiveStarted(live, store: activeStore)
                if activeStore.liveWorkout.isProVbtModeActive || activeStore.liveStrengthSession.isSessionActive {
                    activeStore.liveStrengthSession.handleWatchLiveStarted(live, store: activeStore)
                }
            }
            return true

        case .liveWorkoutTelemetry:
            if let live = event.liveWorkout {
                activeStore.liveWorkout.handleWatchLiveTelemetry(live, store: activeStore)
                if activeStore.liveWorkout.isProVbtModeActive || activeStore.liveStrengthSession.isSessionActive {
                    activeStore.liveStrengthSession.handleWatchLiveTelemetry(live, store: activeStore)
                }
            }
            return true

        case .liveWorkoutEnded:
            if let live = event.liveWorkout {
                activeStore.liveWorkout.handleWatchLiveEnded(live, store: activeStore)
                if activeStore.liveStrengthSession.isSessionActive {
                    activeStore.liveStrengthSession.handleWatchLiveEnded(live, store: activeStore)
                }
            }
            return true

        case .watchDeviceStatus:
            activeStore.recordWatchDeviceStatus(
                batteryPct: event.watchBatteryPct,
                isCharging: event.watchIsCharging,
                at: event.createdAt
            )
            return true
        }
    }

    func resetForTests() {
        lastPushedSnapshot = nil
        processedEventIds.removeAll()
        processedEventOrder.removeAll()
    }
}

extension WatchConnectivityBridge: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else { return }
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor in
            if let st = self.store ?? ImprovingStore.activeSharedStore {
                st.updateWatchConnectivityState(isPaired: paired, isAppInstalled: installed, isReachable: reachable)
                st.pushWatchSnapshotNow(force: true)
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor in
            if let st = self.store ?? ImprovingStore.activeSharedStore {
                st.updateWatchConnectivityState(isPaired: paired, isAppInstalled: installed, isReachable: reachable)
                if reachable {
                    st.pushWatchSnapshotNow(force: true)
                }
            }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let event = WatchInboundEvent.decode(from: userInfo) else { return }
        Task { @MainActor in
            _ = self.handleInboundEvent(event)
        }
    }

    /// Handles high-frequency fire-and-forget `sendMessage(..., replyHandler: nil)` packets from Apple Watch
    /// (live 100 Hz IMU telemetry + live HR/kcal during active Strength sessions).
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let event = WatchInboundEvent.decode(from: message) else { return }
        Task { @MainActor in
            _ = self.handleInboundEvent(event)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        if let event = WatchInboundEvent.decode(from: message) {
            Task { @MainActor in
                _ = self.handleInboundEvent(event)
                if let snap = (self.store ?? ImprovingStore.activeSharedStore)?.buildWatchSnapshot().compacted(maxBytes: 50_000),
                   let data = try? JSONEncoder().encode(snap) {
                    let payload: [String: Any] = [WatchSnapshotStore.contextPayloadKey: data]
                    try? session.updateApplicationContext(payload)
                    replyHandler(payload)
                } else {
                    replyHandler(["ok": true])
                }
            }
            return
        }
        if (message["request"] as? String) == "latest" {
            Task { @MainActor in
                if let snap = (self.store ?? ImprovingStore.activeSharedStore)?.buildWatchSnapshot().compacted(maxBytes: 50_000),
                   let data = try? JSONEncoder().encode(snap) {
                    let payload: [String: Any] = [WatchSnapshotStore.contextPayloadKey: data]
                    try? session.updateApplicationContext(payload)
                    replyHandler(payload)
                } else {
                    replyHandler([:])
                }
            }
            return
        }
        replyHandler([:])
    }
}
#endif
