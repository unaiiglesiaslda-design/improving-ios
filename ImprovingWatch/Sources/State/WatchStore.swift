import Foundation
import Combine
import WatchConnectivity
import WatchKit
import WidgetKit

/// Central watchOS state container:
/// - Loads persisted `ImprovingWatchSnapshot` immediately from the shared App Group (zero blank launch!).
/// - Mirrors live snapshots pushed from iPhone (`WCSession.updateApplicationContext` / `sendMessage`) and reloads complications.
/// - Sends guaranteed-delivery `WatchInboundEvent` actions back to iPhone (`transferUserInfo`) with optimistic local UI feedback.
@MainActor
final class WatchStore: NSObject, ObservableObject {
    @Published var snapshot: ImprovingWatchSnapshot? = nil
    @Published var isPhoneReachable: Bool = false
    @Published var isSyncing: Bool = false
    @Published var toastText: String? = nil

    private var toastClearTask: Task<Void, Never>? = nil

    override init() {
        super.init()
        self.snapshot = WatchSnapshotStore.load()
        activateConnectivity()
    }

    private func activateConnectivity() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func requestLatestFromPhone() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            session.activate()
            return
        }
        // Apply any pending applicationContext immediately
        if !session.receivedApplicationContext.isEmpty {
            ingestContextPayload(session.receivedApplicationContext)
        }
        guard session.isReachable else {
            showToast("Abre Improving en iPhone")
            return
        }
        isSyncing = true
        session.sendMessage(
            ["request": "latest"],
            replyHandler: { [weak self] reply in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isSyncing = false
                    self.ingestContextPayload(reply)
                    WKInterfaceDevice.current().play(.click)
                    self.showToast("Sincronizado")
                }
            },
            errorHandler: { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isSyncing = false
                }
            }
        )
    }

    func logWaterGlass() {
        WKInterfaceDevice.current().play(.click)
        let iso = currentIsoDay()
        if var snap = snapshot {
            snap.waterGlassesToday = min(snap.waterGlassesToday + 1, 30)
            snap.updatedAt = Date()
            applySnapshot(snap)
        }
        let event = WatchInboundEvent(
            kind: .addWaterGlass,
            dateIso: iso,
            waterDelta: 1
        )
        sendEventToPhone(event)
        showToast("+1 vaso registrado")
    }

    func isHabitChecked(_ habitId: String) -> Bool {
        snapshot?.checkedHabitIds.contains(habitId) == true
    }

    func toggleQuickHabit(id: String, label: String) {
        WKInterfaceDevice.current().play(.click)
        let iso = currentIsoDay()
        let nextEnabled = !isHabitChecked(id)
        if var snap = snapshot {
            var set = Set(snap.checkedHabitIds)
            if nextEnabled {
                set.insert(id)
            } else {
                set.remove(id)
            }
            snap.checkedHabitIds = Array(set).sorted()
            if var habits = snap.journalHabits, let idx = habits.firstIndex(where: { $0.id == id }) {
                habits[idx].isChecked = nextEnabled
                snap.journalHabits = habits
            }
            snap.updatedAt = Date()
            applySnapshot(snap)
        }
        let event = WatchInboundEvent(
            kind: .toggleHabit,
            dateIso: iso,
            habitId: id,
            habitEnabled: nextEnabled
        )
        sendEventToPhone(event)
        showToast(nextEnabled ? "\(label) ✓" : "\(label) quitado")
    }

    func updateWorkoutRpe(workoutId: String, newRpe: Int) {
        let clamped = min(max(newRpe, 1), 10)
        WKInterfaceDevice.current().play(.click)
        let iso = snapshot?.dateIso ?? currentIsoDay()
        if var snap = snapshot, var acts = snap.activities, let idx = acts.firstIndex(where: { $0.id == workoutId }) {
            acts[idx].rpe = clamped
            snap.activities = acts
            snap.updatedAt = Date()
            applySnapshot(snap)
        }
        let event = WatchInboundEvent(
            kind: .updateWorkoutRpe,
            dateIso: iso,
            workoutId: workoutId,
            rpe: clamped
        )
        sendEventToPhone(event)
        showToast("RPE \(clamped)/10 guardado")
    }

    func submitCompletedStrengthSession(
        title: String,
        durationMin: Int,
        kcal: Int,
        rpe: Int,
        sets: [WatchCompletedSetPayload]
    ) {
        let iso = currentIsoDay()
        let event = WatchInboundEvent(
            kind: .completeStrengthSession,
            dateIso: iso,
            workoutTitle: title,
            durationMin: durationMin,
            kcal: kcal,
            rpe: rpe,
            completedSets: sets
        )
        sendEventToPhone(event)
        WKInterfaceDevice.current().play(.success)
        showToast("Sesión enviada al iPhone")
    }

    func updateSmartAlarmConfig(_ config: WatchSmartAlarmConfig) {
        let iso = currentIsoDay()
        if var snap = snapshot {
            snap.smartAlarm = config
            snap.updatedAt = Date()
            applySnapshot(snap)
        }
        let event = WatchInboundEvent(
            kind: .updateSmartAlarmConfig,
            dateIso: iso,
            alarmConfig: config
        )
        sendEventToPhone(event)
        showToast("Alarma \(config.targetTimeText) sincronizada")
    }

    func reportSmartAlarmArmed(config: WatchSmartAlarmConfig, windowStart: Date, target: Date, lightsOutDate: Date? = nil) {
        let iso = currentIsoDay()
        let event = WatchInboundEvent(
            kind: .smartAlarmArmed,
            dateIso: iso,
            alarmConfig: config,
            alarmWindowStartDate: windowStart,
            alarmTargetDate: target,
            lightsOutDate: lightsOutDate
        )
        sendEventToPhone(event)
    }

    func reportLightsOutStarted(at date: Date) {
        let wakeIso = SmartWakeEngine.wakeDateIso(forLightsOut: date)
        if var snap = snapshot {
            snap.activeLightsOutEpoch = date.timeIntervalSince1970
            snap.updatedAt = Date()
            applySnapshot(snap)
        }
        let event = WatchInboundEvent(
            kind: .lightsOutStarted,
            dateIso: wakeIso,
            lightsOutDate: date
        )
        sendEventToPhone(event)
        showToast("Luces apagadas ✓")
    }

    func reportLightsOutCancelled(wakeDateIso: String) {
        if var snap = snapshot {
            snap.activeLightsOutEpoch = nil
            snap.updatedAt = Date()
            applySnapshot(snap)
        }
        let event = WatchInboundEvent(
            kind: .lightsOutCancelled,
            dateIso: wakeDateIso
        )
        sendEventToPhone(event)
    }

    func reportSmartAlarmDismissed(record: WatchSmartAlarmWakeRecord) {
        let event = WatchInboundEvent(
            kind: .smartAlarmDismissed,
            dateIso: record.dateIso,
            wakeRecord: record
        )
        sendEventToPhone(event)
    }

    private func sendEventToPhone(_ event: WatchInboundEvent) {
        guard WCSession.isSupported(), let payload = event.encodedUserInfo() else { return }
        let session = WCSession.default
        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: { [weak self] reply in
                    Task { @MainActor [weak self] in
                        self?.ingestContextPayload(reply)
                    }
                },
                errorHandler: { _ in
                    session.transferUserInfo(payload)
                }
            )
        } else {
            // Guaranteed background delivery even when training without iPhone nearby
            session.transferUserInfo(payload)
        }
    }

    private func ingestContextPayload(_ dict: [String: Any]) {
        guard let data = dict[WatchSnapshotStore.contextPayloadKey] as? Data,
              let decoded = try? JSONDecoder().decode(ImprovingWatchSnapshot.self, from: data) else {
            return
        }
        applySnapshot(decoded)
    }

    private func applySnapshot(_ snap: ImprovingWatchSnapshot) {
        self.snapshot = snap
        WatchSnapshotStore.save(snap, reloadWidgets: true)
    }

    private func showToast(_ text: String) {
        toastText = text
        toastClearTask?.cancel()
        toastClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            self?.toastText = nil
        }
    }

    func currentIsoDay() -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let reachable = session.isReachable
        let ctx = session.receivedApplicationContext
        Task { @MainActor in
            self.isPhoneReachable = reachable
            if !ctx.isEmpty {
                self.ingestContextPayload(ctx)
            }
            if reachable {
                self.requestLatestFromPhone()
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isPhoneReachable = reachable
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in
            self.ingestContextPayload(applicationContext)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in
            self.ingestContextPayload(message)
        }
    }
}
