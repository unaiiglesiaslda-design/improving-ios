#if os(iOS)
import Foundation
import WatchConnectivity

/// iOS-side `WatchConnectivity` bridge connecting `ImprovingStore` <-> `ImprovingWatch`.
/// - Pushes compact `ImprovingWatchSnapshot` updates via `updateApplicationContext` (latest-state semantics,
///   deduplicated by `visibleStateEquals` so 1 Hz timers/BLE packets never burn Watch battery).
/// - Receives guaranteed-delivery `WatchInboundEvent` actions from the Watch (water glasses, Diario quick habits,
///   completed Watch Strength sessions) with strict `eventId` deduplication.
@MainActor
final class WatchConnectivityBridge: NSObject {
    static let shared = WatchConnectivityBridge()

    private weak var store: ImprovingStore?
    private var lastPushedSnapshot: ImprovingWatchSnapshot? = nil
    private var processedEventIds: Set<String> = []
    private var processedEventOrder: [String] = []
    private var isActivated = false

    func activate(store: ImprovingStore) {
        self.store = store
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        if !isActivated {
            isActivated = true
            session.activate()
        }
    }

    func pushSnapshot(_ snapshot: ImprovingWatchSnapshot, force: Bool = false) {
        guard force || lastPushedSnapshot == nil || !lastPushedSnapshot!.visibleStateEquals(snapshot) else {
            return
        }
        lastPushedSnapshot = snapshot
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
            return
        }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        let payload: [String: Any] = [WatchSnapshotStore.contextPayloadKey: data]
        do {
            try session.updateApplicationContext(payload)
        } catch {
            // Silent retry on next state change; never interrupt foreground UX
        }
        if force && session.isReachable {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    /// Applies an inbound event from Apple Watch into `ImprovingStore` idempotently.
    /// Returns `true` if applied, `false` if duplicate or invalid.
    @discardableResult
    func handleInboundEvent(_ event: WatchInboundEvent, into targetStore: ImprovingStore? = nil) -> Bool {
        guard !processedEventIds.contains(event.eventId) else { return false }
        guard let activeStore = targetStore ?? store ?? ImprovingStore.activeSharedStore else { return false }

        processedEventIds.insert(event.eventId)
        processedEventOrder.append(event.eventId)
        if processedEventOrder.count > 200 {
            let overflow = processedEventOrder.removeFirst()
            processedEventIds.remove(overflow)
        }

        let iso = event.dateIso.isEmpty ? activeStore.isoFormatter.string(from: Date()) : event.dateIso

        switch event.kind {
        case .addWaterGlass:
            let delta = max(event.waterDelta ?? 1, 1)
            let current = activeStore.hydrationGlassesByDate[iso] ?? 0
            activeStore.hydrationGlassesByDate[iso] = min(current + delta, 30)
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
                state: enabled ? .yes : .no,
                for: iso,
                eventTime: enabled ? timeStr : nil
            )
            activeStore.pushWatchSnapshotNow(force: true)
            return true

        case .completeStrengthSession:
            let title = (event.workoutTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? event.workoutTitle!
                : "Fuerza · Apple Watch"
            let dur = max(event.durationMin ?? 30, 5)
            let kcal = max(event.kcal ?? dur * 5, 20)
            let loggedSets: [StrengthLoggedSet] = (event.completedSets ?? []).map { s in
                let muscles = s.primaryMuscleRawValues.compactMap { MuscleGroupKind(rawValue: $0) }
                return StrengthLoggedSet(
                    id: UUID().uuidString,
                    dateIso: iso,
                    exercise: s.exercise,
                    reps: max(s.reps, 1),
                    weightKg: max(s.weightKg, 0.0),
                    primaryMuscles: muscles,
                    secondaryMuscles: [],
                    completed: true
                )
            }
            activeStore.logCompletedStrengthSession(
                title: title,
                durationMin: dur,
                kcal: kcal,
                sets: loggedSets,
                rpe: event.rpe
            )
            activeStore.pushWatchSnapshotNow(force: true)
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
            return true

        case .smartAlarmDismissed:
            if let rec = event.wakeRecord {
                activeStore.recordWatchSmartAlarmDismissed(record: rec)
            }
            activeStore.pushWatchSnapshotNow(force: true)
            return true

        case .updateSmartAlarmConfig:
            if let cfg = event.alarmConfig {
                activeStore.applyWatchSmartAlarmConfigUpdate(cfg)
            }
            return true

        case .lightsOutStarted:
            activeStore.beginLightsOutSleep(at: event.lightsOutDate ?? event.createdAt)
            return true

        case .lightsOutCancelled:
            activeStore.cancelLightsOutSleep(forWakeDateIso: event.dateIso.isEmpty ? nil : event.dateIso)
            return true

        case .updateWorkoutRpe:
            guard let wid = event.workoutId, !wid.isEmpty, let newRpe = event.rpe else { return false }
            let clamped = min(max(newRpe, 1), 10)
            if let existingDay = activeStore.realHistory[iso],
               var wk = existingDay.workouts.first(where: { $0.id == wid }) {
                wk.rpe = clamped
                activeStore.updateWorkout(wk, originalDateIso: iso)
                activeStore.pushWatchSnapshotNow(force: true)
                return true
            }
            return false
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
        Task { @MainActor in
            if let st = self.store ?? ImprovingStore.activeSharedStore {
                st.pushWatchSnapshotNow(force: true)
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

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        if let event = WatchInboundEvent.decode(from: message) {
            Task { @MainActor in
                _ = self.handleInboundEvent(event)
                let snap = (self.store ?? ImprovingStore.activeSharedStore)?.buildWatchSnapshot()
                if let snap, let data = try? JSONEncoder().encode(snap) {
                    replyHandler([WatchSnapshotStore.contextPayloadKey: data])
                } else {
                    replyHandler(["ok": true])
                }
            }
            return
        }
        if (message["request"] as? String) == "latest" {
            Task { @MainActor in
                let snap = (self.store ?? ImprovingStore.activeSharedStore)?.buildWatchSnapshot()
                if let snap, let data = try? JSONEncoder().encode(snap) {
                    replyHandler([WatchSnapshotStore.contextPayloadKey: data])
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
