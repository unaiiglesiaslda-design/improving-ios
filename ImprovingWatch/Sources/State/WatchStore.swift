import Foundation
import Combine
import WatchConnectivity
import WatchKit
import WidgetKit

enum WatchDeepLinkRoute: String, Hashable {
    case effort
    case recovery
    case sleep
    case stress
    case energy
    case nutrition
}

/// Central watchOS state container:
/// - Loads persisted `ImprovingWatchSnapshot` immediately from the shared App Group (zero blank launch!).
/// - Persists local Smart Alarm, Water & Diario overrides so EVERY Watch control works instantaneously
///   even before/without iPhone reachability, then converges seamlessly with iPhone snapshots.
/// - Auto-syncs on foreground resume, on `sessionReachabilityDidChange` -> `true`, and whenever a legacy v1 snapshot is detected.
/// - Sends guaranteed-delivery `WatchInboundEvent` actions back to iPhone (`sendMessage` when reachable + `transferUserInfo` fallback).
@MainActor
final class WatchStore: NSObject, ObservableObject {
    static let shared = WatchStore()

    @Published var snapshot: ImprovingWatchSnapshot? = nil
    @Published var isPhoneReachable: Bool = false
    @Published var isSyncing: Bool = false
    @Published var toastText: String? = nil
    @Published var lastSyncNote: String? = nil
    @Published var navigationPath: [WatchDeepLinkRoute] = []
    @Published var showAlarmModal: Bool = false
    @Published var showJournalModal: Bool = false

    // Offline-first local state so Alarm, Water, and Diario controls ALWAYS respond immediately even if snapshot == nil
    @Published var localSmartAlarmConfig: WatchSmartAlarmConfig
    @Published var localWaterGlasses: Int = 0
    @Published var localCheckedHabitIds: Set<String> = []
    @Published var localActiveLightsOutEpoch: Double? = nil

    private var toastClearTask: Task<Void, Never>? = nil
    private var lastAutoPullAttempt: Date = .distantPast
    private var lastLocalMutationAt: Date = .distantPast
    private var lastDeviceStatusPushAt: Date = .distantPast
    private var lastPushedChargingState: Bool? = nil
    private var pendingOutboundEvents: [WatchInboundEvent] = []

    private static let alarmDefaultsKey = "improving.watch.local_alarm_cfg.v1"
    private static let waterDayDefaultsKey = "improving.watch.local_water_day.v1"
    private static let waterCountDefaultsKey = "improving.watch.local_water_count.v1"
    private static let habitsDayDefaultsKey = "improving.watch.local_habits_day.v1"
    private static let habitsIdsDefaultsKey = "improving.watch.local_habits_ids.v1"

    override init() {
        let loadedSnap = WatchSnapshotStore.load()
        if let savedData = UserDefaults.standard.data(forKey: Self.alarmDefaultsKey),
           let savedAlarm = try? JSONDecoder().decode(WatchSmartAlarmConfig.self, from: savedData) {
            self.localSmartAlarmConfig = loadedSnap?.smartAlarm ?? savedAlarm
        } else {
            self.localSmartAlarmConfig = loadedSnap?.smartAlarm
                ?? WatchSmartAlarmConfig(enabled: true, targetHour: 7, targetMinute: 30, windowMinutes: 30, mode: .lightSleep, hapticProfile: .gentleRamp)
        }
        super.init()

        self.snapshot = loadedSnap
        self.localActiveLightsOutEpoch = loadedSnap?.activeLightsOutEpoch
        let today = currentIsoDay()
        if let snap = loadedSnap, snap.dateIso == today {
            self.localWaterGlasses = snap.waterGlassesToday
            self.localCheckedHabitIds = Set(snap.checkedHabitIds)
        } else {
            if UserDefaults.standard.string(forKey: Self.waterDayDefaultsKey) == today {
                self.localWaterGlasses = UserDefaults.standard.integer(forKey: Self.waterCountDefaultsKey)
            }
            if UserDefaults.standard.string(forKey: Self.habitsDayDefaultsKey) == today,
               let arr = UserDefaults.standard.stringArray(forKey: Self.habitsIdsDefaultsKey) {
                self.localCheckedHabitIds = Set(arr)
            }
        }
        activateConnectivity()
        // Wire shared workout & alarm managers immediately on init so cold background
        // `HKHealthStore.startWatchApp(with:)` launches NEVER miss initial `sendLiveWorkoutStarted`!
        WatchWorkoutManager.shared.watchStore = self
        WatchSmartAlarmManager.shared.watchStore = self
    }

    var effectiveSmartAlarmConfig: WatchSmartAlarmConfig {
        snapshot?.smartAlarm ?? localSmartAlarmConfig
    }

    var effectiveWaterGlasses: Int {
        if let snap = snapshot, snap.dateIso == currentIsoDay() {
            return snap.waterGlassesToday
        }
        return localWaterGlasses
    }

    var effectiveWaterGoal: Int {
        snapshot?.waterGoalGlasses ?? 8
    }

    private func activateConnectivity() {
        WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// Sends lightweight Apple Watch battery & charging state to iPhone so `DeviceWearModeEngine`
    /// detects charging puck / dead battery immediately without waiting for HealthKit silence.
    func reportWatchDeviceStatusIfNeeded(force: Bool = false) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        let dev = WKInterfaceDevice.current()
        dev.isBatteryMonitoringEnabled = true
        let rawLevel = dev.batteryLevel
        let pct: Int? = rawLevel >= 0 ? Int((rawLevel * 100.0).rounded()) : nil
        let isCharging: Bool? = {
            switch dev.batteryState {
            case .charging, .full: return true
            case .unplugged: return false
            case .unknown: return nil
            @unknown default: return nil
            }
        }()
        let now = Date()
        let chargingChanged = (isCharging != lastPushedChargingState)
        guard force || chargingChanged || now.timeIntervalSince(lastDeviceStatusPushAt) >= 60.0 else { return }
        lastDeviceStatusPushAt = now
        lastPushedChargingState = isCharging

        let event = WatchInboundEvent(
            kind: .watchDeviceStatus,
            dateIso: currentIsoDay(),
            createdAt: now,
            watchBatteryPct: pct,
            watchIsCharging: isCharging
        )
        if let payload = event.encodedUserInfo() {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    /// Called automatically when the Watch app opens or returns to `.active` foreground.
    func refreshOnForeground() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            session.activate()
            return
        }
        isPhoneReachable = session.isReachable
        reportWatchDeviceStatusIfNeeded(force: false)
        if !session.receivedApplicationContext.isEmpty {
            ingestContextPayload(session.receivedApplicationContext, onlyIfNewerOrRicher: true)
        }
        let needsUpgrade = (snapshot == nil)
            || ((snapshot?.schemaVersion ?? 1) < ImprovingWatchSnapshot.currentSchemaVersion)
            || (snapshot?.healthMetrics == nil)
            || (snapshot?.dateIso != currentIsoDay())
            || (Date().timeIntervalSince(snapshot?.updatedAt ?? .distantPast) > 15.0)
        if needsUpgrade && Date().timeIntervalSince(lastAutoPullAttempt) > 5.0 {
            lastAutoPullAttempt = Date()
            requestLatestFromPhone(userInitiated: false)
        }
    }

    func requestLatestFromPhone(userInitiated: Bool = true) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            session.activate()
            return
        }
        // Always inspect any queued applicationContext immediately
        if !session.receivedApplicationContext.isEmpty {
            ingestContextPayload(session.receivedApplicationContext, onlyIfNewerOrRicher: !userInitiated)
        }
        guard session.isReachable else {
            if userInitiated {
                lastSyncNote = "iPhone no accesible ahora"
                showToast("Abre Improving en iPhone")
            }
            return
        }
        isSyncing = true
        session.sendMessage(
            ["request": "latest"],
            replyHandler: { [weak self] reply in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isSyncing = false
                    if self.ingestContextPayload(reply, onlyIfNewerOrRicher: false) {
                        self.lastSyncNote = "Sincronizado"
                        if userInitiated {
                            WKInterfaceDevice.current().play(.click)
                            self.showToast("Sincronizado ✓")
                        }
                    } else if userInitiated {
                        self.lastSyncNote = "Sin datos nuevos"
                        self.showToast("Abre Improving en iPhone")
                    }
                }
            },
            errorHandler: { [weak self] err in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isSyncing = false
                    self.lastSyncNote = err.localizedDescription
                    if userInitiated {
                        self.showToast("Reintenta con iPhone abierto")
                    }
                }
            }
        )
    }

    func logWaterGlass() {
        adjustWaterGlasses(delta: 1)
    }

    func adjustWaterGlasses(delta: Int) {
        guard delta != 0 else { return }
        let today = currentIsoDay()
        let nextVal = min(max(effectiveWaterGlasses + delta, 0), 30)
        guard nextVal != effectiveWaterGlasses || delta > 0 else { return }

        WKInterfaceDevice.current().play(.click)
        lastLocalMutationAt = Date()
        localWaterGlasses = nextVal
        UserDefaults.standard.set(today, forKey: Self.waterDayDefaultsKey)
        UserDefaults.standard.set(nextVal, forKey: Self.waterCountDefaultsKey)

        if var snap = snapshot, snap.dateIso == today {
            snap.waterGlassesToday = nextVal
            if var nut = snap.nutrition {
                if let idx = nut.nutrientGoals.firstIndex(where: { $0.id == "water" }) {
                    nut.nutrientGoals[idx].consumed = max(nut.nutrientGoals[idx].consumed + delta * 250, 0)
                }
                snap.nutrition = nut
            }
            snap.updatedAt = Date()
            applySnapshot(snap)
        }
        let event = WatchInboundEvent(
            kind: .addWaterGlass,
            dateIso: today,
            waterDelta: delta
        )
        sendEventToPhone(event)
        showToast(delta > 0 ? "+1 vaso (\(nextVal))" : "-1 vaso (\(nextVal))")
    }

    func isHabitChecked(_ habitId: String) -> Bool {
        if let snap = snapshot, snap.dateIso == currentIsoDay() {
            if snap.checkedHabitIds.contains(habitId) { return true }
            if let h = snap.journalHabits?.first(where: { $0.id == habitId }) {
                return h.isChecked
            }
            return false
        }
        return localCheckedHabitIds.contains(habitId)
    }

    func toggleQuickHabit(id: String, label: String) {
        WKInterfaceDevice.current().play(.click)
        lastLocalMutationAt = Date()
        let today = currentIsoDay()
        let nextEnabled = !isHabitChecked(id)
        if nextEnabled {
            localCheckedHabitIds.insert(id)
        } else {
            localCheckedHabitIds.remove(id)
        }
        UserDefaults.standard.set(today, forKey: Self.habitsDayDefaultsKey)
        UserDefaults.standard.set(Array(localCheckedHabitIds).sorted(), forKey: Self.habitsIdsDefaultsKey)

        if var snap = snapshot, snap.dateIso == today {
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
            dateIso: today,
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
        avgHrBpm: Int = 0,
        sets: [WatchCompletedSetPayload],
        activityCatalogId: String? = nil,
        hkActivityTypeRaw: UInt? = nil,
        sessionId: String? = nil
    ) {
        let iso = currentIsoDay()
        let event = WatchInboundEvent(
            kind: .completeStrengthSession,
            dateIso: iso,
            workoutTitle: title,
            durationMin: durationMin,
            kcal: kcal,
            rpe: rpe,
            avgHrBpm: avgHrBpm > 0 ? avgHrBpm : nil,
            completedSets: sets,
            activityCatalogId: activityCatalogId,
            hkActivityTypeRaw: hkActivityTypeRaw,
            sessionId: sessionId
        )
        sendEventToPhone(event)
        WKInterfaceDevice.current().play(.success)
        showToast("Fuerza enviada al iPhone ✓")
    }

    func submitCompletedCardioSession(
        title: String,
        durationMin: Int,
        kcal: Int,
        rpe: Int,
        avgHrBpm: Int,
        distanceKm: Double?,
        activityCatalogId: String? = nil,
        hkActivityTypeRaw: UInt? = nil,
        sessionId: String? = nil
    ) {
        let iso = currentIsoDay()
        let event = WatchInboundEvent(
            kind: .logCardioWorkout,
            dateIso: iso,
            workoutTitle: title,
            durationMin: durationMin,
            kcal: kcal,
            rpe: rpe,
            distanceKm: distanceKm,
            avgHrBpm: avgHrBpm > 0 ? avgHrBpm : nil,
            activityCatalogId: activityCatalogId,
            hkActivityTypeRaw: hkActivityTypeRaw,
            sessionId: sessionId
        )
        sendEventToPhone(event)
        WKInterfaceDevice.current().play(.success)
        showToast("\(title) enviado al iPhone ✓")
    }

    func updateSmartAlarmConfig(_ config: WatchSmartAlarmConfig) {
        let iso = currentIsoDay()
        lastLocalMutationAt = Date()
        localSmartAlarmConfig = config
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.alarmDefaultsKey)
        }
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
        showToast(config.enabled ? "Alarma \(config.targetTimeText) ✓" : "Sin alarma ✓")
    }

    func reportSmartAlarmArmed(config: WatchSmartAlarmConfig, windowStart: Date, target: Date, lightsOutDate: Date? = nil) {
        localSmartAlarmConfig = config
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.alarmDefaultsKey)
        }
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
        lastLocalMutationAt = Date()
        localActiveLightsOutEpoch = date.timeIntervalSince1970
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
        lastLocalMutationAt = Date()
        localActiveLightsOutEpoch = nil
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
        showToast("Luces apagadas cancelado")
    }

    func reportSmartAlarmDismissed(record: WatchSmartAlarmWakeRecord) {
        let event = WatchInboundEvent(
            kind: .smartAlarmDismissed,
            dateIso: record.dateIso,
            wakeRecord: record
        )
        sendEventToPhone(event)
    }

    func reportSmartAlarmDisarmed() {
        let event = WatchInboundEvent(
            kind: .smartAlarmDisarmed,
            dateIso: currentIsoDay()
        )
        sendEventToPhone(event)
    }

    func sendLiveWorkoutStarted(_ payload: WatchLiveWorkoutPayload) {
        let event = WatchInboundEvent(
            kind: .liveWorkoutStarted,
            dateIso: currentIsoDay(),
            workoutTitle: payload.workoutTitle,
            liveWorkout: payload
        )
        sendEventToPhone(event)
    }

    /// High-frequency (~2 Hz) live telemetry + 20 Hz IMU batch sent ONLY via `sendMessage` when reachable
    /// so it never clogs background `transferUserInfo` queues.
    func sendLiveWorkoutTelemetry(_ payload: WatchLiveWorkoutPayload) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        let event = WatchInboundEvent(
            kind: .liveWorkoutTelemetry,
            dateIso: currentIsoDay(),
            workoutTitle: payload.workoutTitle,
            liveWorkout: payload
        )
        guard let dict = event.encodedUserInfo() else { return }
        session.sendMessage(dict, replyHandler: nil, errorHandler: nil)
    }

    func sendLiveWorkoutEnded(_ payload: WatchLiveWorkoutPayload) {
        let event = WatchInboundEvent(
            kind: .liveWorkoutEnded,
            dateIso: currentIsoDay(),
            workoutTitle: payload.workoutTitle,
            liveWorkout: payload
        )
        sendEventToPhone(event)
    }

    private func sendEventToPhone(_ event: WatchInboundEvent) {
        guard WCSession.isSupported(), let payload = event.encodedUserInfo() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            pendingOutboundEvents.append(event)
            session.activate()
            return
        }
        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: { [weak self] reply in
                    Task { @MainActor [weak self] in
                        _ = self?.ingestContextPayload(reply, onlyIfNewerOrRicher: false)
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

    private func flushPendingOutboundEvents() {
        guard !pendingOutboundEvents.isEmpty else { return }
        let queued = pendingOutboundEvents
        pendingOutboundEvents.removeAll()
        for ev in queued {
            sendEventToPhone(ev)
        }
    }

    @discardableResult
    private func ingestContextPayload(_ dict: [String: Any], onlyIfNewerOrRicher: Bool = false) -> Bool {
        guard let data = dict[WatchSnapshotStore.contextPayloadKey] as? Data,
              let decoded = try? JSONDecoder().decode(ImprovingWatchSnapshot.self, from: data) else {
            return false
        }
        if onlyIfNewerOrRicher, let cur = snapshot {
            if cur.schemaVersion > decoded.schemaVersion { return false }
            if cur.schemaVersion == decoded.schemaVersion && cur.updatedAt >= decoded.updatedAt {
                return false
            }
        }
        applySnapshot(decoded)
        return true
    }

    private func applySnapshot(_ snap: ImprovingWatchSnapshot) {
        var outSnap = snap
        let preserveLocalEdits = snap.updatedAt < lastLocalMutationAt
        if preserveLocalEdits {
            outSnap.smartAlarm = self.localSmartAlarmConfig
            if snap.dateIso == currentIsoDay() {
                outSnap.waterGlassesToday = self.localWaterGlasses
                outSnap.checkedHabitIds = Array(self.localCheckedHabitIds).sorted()
                // Also sync `journalHabits[i].isChecked` so unchecking a habit NEVER snaps back to true!
                if var habits = outSnap.journalHabits {
                    for i in habits.indices {
                        habits[i].isChecked = self.localCheckedHabitIds.contains(habits[i].id)
                    }
                    outSnap.journalHabits = habits
                }
            }
            outSnap.activeLightsOutEpoch = self.localActiveLightsOutEpoch
        } else {
            if let sa = snap.smartAlarm {
                self.localSmartAlarmConfig = sa
                if let data = try? JSONEncoder().encode(sa) {
                    UserDefaults.standard.set(data, forKey: Self.alarmDefaultsKey)
                }
            }
            if snap.dateIso == currentIsoDay() {
                self.localWaterGlasses = snap.waterGlassesToday
                self.localCheckedHabitIds = Set(snap.checkedHabitIds)
            }
            self.localActiveLightsOutEpoch = snap.activeLightsOutEpoch
        }
        self.snapshot = outSnap
        WatchSnapshotStore.save(outSnap, reloadWidgets: true)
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

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "improvingwatch" else { return }
        let host = (url.host ?? "").lowercased()
        switch host {
        case "effort":
            showAlarmModal = false
            showJournalModal = false
            navigationPath = [.effort]
        case "recovery":
            showAlarmModal = false
            showJournalModal = false
            navigationPath = [.recovery]
        case "sleep":
            showAlarmModal = false
            showJournalModal = false
            navigationPath = [.sleep]
        case "stress":
            showAlarmModal = false
            showJournalModal = false
            navigationPath = [.stress]
        case "energy":
            showAlarmModal = false
            showJournalModal = false
            navigationPath = [.energy]
        case "nutrition":
            showAlarmModal = false
            showJournalModal = false
            navigationPath = [.nutrition]
        case "alarm":
            navigationPath = []
            showJournalModal = false
            showAlarmModal = true
        case "journal":
            navigationPath = []
            showAlarmModal = false
            showJournalModal = true
        default:
            showAlarmModal = false
            showJournalModal = false
            navigationPath = []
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
                _ = self.ingestContextPayload(ctx, onlyIfNewerOrRicher: true)
            }
            self.flushPendingOutboundEvents()
            if reachable {
                self.reportWatchDeviceStatusIfNeeded(force: true)
                self.requestLatestFromPhone(userInitiated: false)
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isPhoneReachable = reachable
            if reachable {
                self.reportWatchDeviceStatusIfNeeded(force: true)
                self.requestLatestFromPhone(userInitiated: false)
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in
            if let cmd = WatchWorkoutRemoteCommand.decode(from: applicationContext) {
                WatchWorkoutManager.shared.handleRemoteCommand(cmd)
            }
            _ = self.ingestContextPayload(applicationContext, onlyIfNewerOrRicher: false)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in
            if let cmd = WatchWorkoutRemoteCommand.decode(from: userInfo) {
                WatchWorkoutManager.shared.handleRemoteCommand(cmd)
            }
            _ = self.ingestContextPayload(userInfo, onlyIfNewerOrRicher: false)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in
            if let cmd = WatchWorkoutRemoteCommand.decode(from: message) {
                WatchWorkoutManager.shared.handleRemoteCommand(cmd)
            }
            _ = self.ingestContextPayload(message, onlyIfNewerOrRicher: false)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        if let cmd = WatchWorkoutRemoteCommand.decode(from: message) {
            Task { @MainActor in
                WatchWorkoutManager.shared.handleRemoteCommand(cmd)
                replyHandler(["ok": true])
            }
            return
        }
        Task { @MainActor in
            _ = self.ingestContextPayload(message, onlyIfNewerOrRicher: false)
            replyHandler(["ok": true])
        }
    }
}
