import Foundation
import Combine
import SwiftUI
import UIKit
import AppleWatchReader
import WhoopBLE
import WhoopProtocol

extension ImprovingStore {
    // MARK: - Smart Local Notifications, Nap Credit & WHOOP Sleep Coach Planner

    var napMinutesToday: Int {
        napMinutes(for: selectedDateIso)
    }

    func napSessions(for dateIso: String) -> [NapSessionRecord] {
        (activeHistory[dateIso]?.napSessions ?? []).sorted { $0.startEpochSec < $1.startEpochSec }
    }

    func confirmedNapSessions(for dateIso: String) -> [NapSessionRecord] {
        napSessions(for: dateIso).filter { $0.status == .confirmed }
    }

    func pendingNapSessions(for dateIso: String) -> [NapSessionRecord] {
        napSessions(for: dateIso).filter { $0.status == .pendingConfirmation }
    }

    var pendingNapSessionsToday: [NapSessionRecord] {
        pendingNapSessions(for: selectedDateIso)
    }

    var confirmedNapSessionsToday: [NapSessionRecord] {
        confirmedNapSessions(for: selectedDateIso)
    }

    func napMinutes(for dateIso: String) -> Int {
        let sessions = activeHistory[dateIso]?.napSessions
        if let sessions, !sessions.isEmpty {
            let confirmedSum = sessions.filter { $0.status == .confirmed }.reduce(0) { $0 + $1.durationMinutes }
            let hasManualSession = sessions.contains { $0.source == .manual }
            if hasManualSession {
                return confirmedSum
            }
            let legacyManual = napMinutesByDate[dateIso] ?? 0
            return confirmedSum > 0 ? max(confirmedSum, legacyManual) : legacyManual
        }
        let manual = napMinutesByDate[dateIso] ?? 0
        let auto = activeHistory[dateIso]?.detectedNapMinutes ?? 0
        return max(manual, auto)
    }

    func napCreditMinutes(for dateIso: String) -> Int {
        let mins = napMinutes(for: dateIso)
        guard mins > 0 else { return 0 }
        // WHOOP-style nap credit: ~85% restorative credit, capped at 90 min so main circadian sleep stays protected
        return min(Int((Double(mins) * 0.85).rounded()), 90)
    }

    private func syncConfirmedNapAggregates(in day: inout RealBiometricDaySummary) {
        let confirmed = (day.napSessions ?? []).filter { $0.status == .confirmed }
        if confirmed.isEmpty {
            day.detectedNapMinutes = nil
            day.detectedNapSpans = nil
        } else {
            day.detectedNapMinutes = confirmed.reduce(0) { $0 + $1.durationMinutes }
            day.detectedNapSpans = confirmed.map {
                SleepStageBlock(id: "nap_\($0.id)", stage: .core, startEpochSec: $0.startEpochSec, endEpochSec: $0.endEpochSec)
            }
        }
    }

    func confirmNapSession(id: String, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        guard var day = realHistory[iso], var sessions = day.napSessions,
              let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[idx].status = .confirmed
        sessions[idx].didNotify = true
        day.napSessions = sessions
        syncConfirmedNapAggregates(in: &day)
        realHistory[iso] = day
        LocalNotificationManager.shared.removeDeliveredNapNotification(napId: id)
        if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        } else {
            recomputeContinuousEnergy(in: &realHistory)
            dataRevision += 1
            persistState()
            refreshSmartNotificationSchedules(promptPermission: false)
            publishWidgetSnapshot(triggerReload: true, forceReload: false)
        }
        invalidateSectionCoachingCache(sections: [.hoy, .sueno, .energia])
    }

    func dismissNapSession(id: String, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        guard var day = realHistory[iso], var sessions = day.napSessions,
              let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        if sessions[idx].source == .manual {
            sessions.remove(at: idx)
        } else {
            sessions[idx].status = .dismissed
            sessions[idx].didNotify = true
        }
        day.napSessions = sessions
        syncConfirmedNapAggregates(in: &day)
        realHistory[iso] = day
        LocalNotificationManager.shared.removeDeliveredNapNotification(napId: id)
        if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        } else {
            recomputeContinuousEnergy(in: &realHistory)
            dataRevision += 1
            persistState()
            refreshSmartNotificationSchedules(promptPermission: false)
            publishWidgetSnapshot(triggerReload: true, forceReload: false)
        }
        invalidateSectionCoachingCache(sections: [.hoy, .sueno, .energia])
    }

    func updateNapSession(id: String, startEpochSec: Int64, endEpochSec: Int64, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        guard endEpochSec > startEpochSec,
              var day = realHistory[iso], var sessions = day.napSessions,
              let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        let durMin = min(max(Int((endEpochSec - startEpochSec) / 60), 10), 180)
        sessions[idx].startEpochSec = startEpochSec
        sessions[idx].endEpochSec = endEpochSec
        sessions[idx].durationMinutes = durMin
        sessions[idx].status = .confirmed
        day.napSessions = sessions.sorted { $0.startEpochSec < $1.startEpochSec }
        syncConfirmedNapAggregates(in: &day)
        realHistory[iso] = day
        if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        } else {
            recomputeContinuousEnergy(in: &realHistory)
            dataRevision += 1
            persistState()
            refreshSmartNotificationSchedules(promptPermission: false)
        }
        invalidateSectionCoachingCache(sections: [.hoy, .sueno, .energia])
    }

    func addManualNapSession(startEpochSec: Int64, endEpochSec: Int64, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        guard endEpochSec > startEpochSec else { return }
        let durMin = min(max(Int((endEpochSec - startEpochSec) / 60), 10), 180)
        var day = realHistory[iso] ?? RealBiometricDaySummary(dateIso: iso)
        var sessions = day.napSessions ?? []
        let record = NapSessionRecord(
            id: "nap_manual_\(UUID().uuidString.prefix(8))",
            startEpochSec: startEpochSec,
            endEpochSec: endEpochSec,
            durationMinutes: durMin,
            source: .manual,
            confidencePct: 100,
            status: .confirmed,
            didNotify: true
        )
        sessions.append(record)
        day.napSessions = sessions.sorted { $0.startEpochSec < $1.startEpochSec }
        syncConfirmedNapAggregates(in: &day)
        realHistory[iso] = day
        napMinutesByDate.removeValue(forKey: iso)
        if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        } else {
            recomputeContinuousEnergy(in: &realHistory)
            dataRevision += 1
            persistState()
            refreshSmartNotificationSchedules(promptPermission: false)
        }
        invalidateSectionCoachingCache(sections: [.hoy, .sueno, .energia])
    }

    /// Fires a discreet interactive iOS local notification once for any newly detected nap that finished >= 10 min ago (09:00–22:00).
    func notifyPendingNapsIfNeeded(now: Date = Date(), calendar: Calendar = .current) {
        guard customPersistenceURL == nil else { return }
        guard notificationSettings.autoNapDetectionEnabled && notificationSettings.napDetectionNotificationEnabled else { return }
        let hour = calendar.component(.hour, from: now)
        guard (9..<22).contains(hour) else { return }
        let todayIso = isoFormatter.string(from: now)
        guard var day = realHistory[todayIso], var sessions = day.napSessions else { return }
        let nowEp = Int64(now.timeIntervalSince1970)
        var mutated = false
        var toNotify: [NapSessionRecord] = []
        for idx in sessions.indices {
            if sessions[idx].status == .pendingConfirmation && !sessions[idx].didNotify {
                // Only notify once the user has been awake for >= 10 minutes after nap end (never interrupt sleep!)
                if nowEp - sessions[idx].endEpochSec >= 10 * 60 {
                    sessions[idx].didNotify = true
                    toNotify.append(sessions[idx])
                    mutated = true
                }
            }
        }
        if mutated {
            day.napSessions = sessions
            realHistory[todayIso] = day
            let uName = userProfile.displayFirstName
            for nap in toNotify {
                Task {
                    await LocalNotificationManager.shared.deliverDetectedNapNotification(
                        nap: nap,
                        dateIso: todayIso,
                        userName: uName
                    )
                }
            }
        }
    }

    /// Pure deterministic eligibility & cross-source deduplication filter for post-workout notifications.
    /// Ensures only fresh workouts (ended <= 3h ago, duration >= 8 min) fire, and never double-notifies
    /// when Apple Watch + Apple HealthKit + WHOOP report the same session within ±15 min.
    nonisolated static func selectNewlyFinishedWorkoutsToNotify(
        candidates: [(dateIso: String, workout: EffortEventItem)],
        previousWorkoutIds: Set<String>,
        alreadyNotifiedIds: Set<String>,
        alreadyNotifiedSignatures: [String],
        now: Date
    ) -> [(dateIso: String, workout: EffortEventItem, timeSignature: String)] {
        let nowEp = Int64(now.timeIntervalSince1970)
        let maxAgeSec: Int64 = 3 * 3600
        let maxFutureLeadSec: Int64 = 15 * 60

        func parseSignature(_ sig: String) -> (dateIso: String, startEp: Int64)? {
            let parts = sig.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, let ep = Int64(parts[1]) else { return nil }
            return (String(parts[0]), ep)
        }

        var knownSignatures = alreadyNotifiedSignatures.compactMap(parseSignature)
        var seenIds = alreadyNotifiedIds
        var selected: [(dateIso: String, workout: EffortEventItem, timeSignature: String)] = []

        for item in candidates {
            let w = item.workout
            guard w.durationMin >= 8 else { continue }
            guard !previousWorkoutIds.contains(w.id), !seenIds.contains(w.id) else { continue }
            guard let startEp = w.startEpochSec else { continue }
            let durSec = Int64(max(w.totalDurationSec ?? (w.durationMin * 60), 60))
            let endEp = startEp + durSec
            guard endEp >= nowEp - maxAgeSec && endEp <= nowEp + maxFutureLeadSec else { continue }

            let overlapsExisting = knownSignatures.contains { existing in
                existing.dateIso == item.dateIso && abs(existing.startEp - startEp) <= 15 * 60
            }
            guard !overlapsExisting else { continue }

            let sig = "\(item.dateIso)|\(startEp)"
            seenIds.insert(w.id)
            knownSignatures.append((item.dateIso, startEp))
            selected.append((dateIso: item.dateIso, workout: w, timeSignature: sig))
        }
        return selected
    }

    /// Fires a personalized local notification whenever a fresh workout arrives in `realHistory`
    /// from Apple HealthKit live observer, Apple Watch handoff, or WHOOP BLE auto-detection.
    func notifyNewlyFinishedWorkoutsIfNeeded(
        previousWorkoutIds: Set<String>,
        allowDelivery: Bool = true,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        guard customPersistenceURL == nil else { return }
        guard !isRestoringPersistedState else { return }
        let todayIso = isoFormatter.string(from: now)
        let yesterdayIso = calendar.date(byAdding: .day, value: -1, to: now).map { isoFormatter.string(from: $0) }
        let inspectDates = [todayIso, yesterdayIso].compactMap { $0 }

        var candidates: [(dateIso: String, workout: EffortEventItem)] = []
        for iso in inspectDates {
            if let day = realHistory[iso] {
                for w in day.workouts {
                    candidates.append((dateIso: iso, workout: w))
                }
            }
        }
        guard !candidates.isEmpty else { return }

        if !allowDelivery {
            // Seed IDs silently on initial historical import so past workouts never spam notifications!
            var idSet = Set(notificationSettings.notifiedWorkoutIds)
            for c in candidates {
                if !idSet.contains(c.workout.id) {
                    idSet.insert(c.workout.id)
                    notificationSettings.notifiedWorkoutIds.append(c.workout.id)
                }
                if let startEp = c.workout.startEpochSec {
                    let sig = "\(c.dateIso)|\(startEp)"
                    if !notificationSettings.notifiedWorkoutTimeSignatures.contains(sig) {
                        notificationSettings.notifiedWorkoutTimeSignatures.append(sig)
                    }
                }
            }
            trimNotifiedWorkoutCaches()
            return
        }

        guard notificationSettings.workoutFinishedNotificationEnabled else { return }

        let eligible = Self.selectNewlyFinishedWorkoutsToNotify(
            candidates: candidates,
            previousWorkoutIds: previousWorkoutIds,
            alreadyNotifiedIds: Set(notificationSettings.notifiedWorkoutIds),
            alreadyNotifiedSignatures: notificationSettings.notifiedWorkoutTimeSignatures,
            now: now
        )
        guard !eligible.isEmpty else { return }

        let uName = userProfile.displayFirstName
        for item in eligible {
            notificationSettings.notifiedWorkoutIds.append(item.workout.id)
            notificationSettings.notifiedWorkoutTimeSignatures.append(item.timeSignature)
            let day = realHistory[item.dateIso]
            let recPct = day?.recoveryPct
            let energyPct = day?.energyBankPercent
            let dailyStrain = day?.strainPct
            Task {
                await LocalNotificationManager.shared.deliverWorkoutFinishedNotification(
                    workout: item.workout,
                    dateIso: item.dateIso,
                    userName: uName,
                    recoveryPct: recPct,
                    energyRemainingPct: energyPct,
                    dailyStrainPct: dailyStrain,
                    now: now,
                    calendar: calendar
                )
            }
        }
        trimNotifiedWorkoutCaches()
    }

    func notifySingleFinishedWorkoutIfEligible(
        _ workout: EffortEventItem,
        dateIso: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        guard customPersistenceURL == nil else { return }
        guard !isRestoringPersistedState else { return }
        guard notificationSettings.workoutFinishedNotificationEnabled else { return }
        let eligible = Self.selectNewlyFinishedWorkoutsToNotify(
            candidates: [(dateIso: dateIso, workout: workout)],
            previousWorkoutIds: [],
            alreadyNotifiedIds: Set(notificationSettings.notifiedWorkoutIds),
            alreadyNotifiedSignatures: notificationSettings.notifiedWorkoutTimeSignatures,
            now: now
        )
        guard let item = eligible.first else { return }
        notificationSettings.notifiedWorkoutIds.append(item.workout.id)
        notificationSettings.notifiedWorkoutTimeSignatures.append(item.timeSignature)
        trimNotifiedWorkoutCaches()
        persistState()

        let day = realHistory[item.dateIso]
        let uName = userProfile.displayFirstName
        let recPct = day?.recoveryPct
        let energyPct = day?.energyBankPercent
        let dailyStrain = day?.strainPct
        Task {
            await LocalNotificationManager.shared.deliverWorkoutFinishedNotification(
                workout: item.workout,
                dateIso: item.dateIso,
                userName: uName,
                recoveryPct: recPct,
                energyRemainingPct: energyPct,
                dailyStrainPct: dailyStrain,
                now: now,
                calendar: calendar
            )
        }
    }

    private func trimNotifiedWorkoutCaches() {
        if notificationSettings.notifiedWorkoutIds.count > 80 {
            notificationSettings.notifiedWorkoutIds = Array(notificationSettings.notifiedWorkoutIds.suffix(80))
        }
        if notificationSettings.notifiedWorkoutTimeSignatures.count > 80 {
            notificationSettings.notifiedWorkoutTimeSignatures = Array(notificationSettings.notifiedWorkoutTimeSignatures.suffix(80))
        }
    }

    func logNap(minutes: Int, for dateIso: String? = nil) {
        let iso = dateIso ?? selectedDateIso
        let clamped = min(max(minutes, 0), 180)
        if clamped == 0 {
            napMinutesByDate.removeValue(forKey: iso)
            // Also dismiss any active automatic naps / remove manual naps so «Sin siesta» truly sets 0 min!
            if var day = realHistory[iso], var sessions = day.napSessions {
                sessions = sessions.compactMap { s in
                    if s.source == .manual { return nil }
                    var copy = s
                    copy.status = .dismissed
                    copy.didNotify = true
                    return copy
                }
                day.napSessions = sessions
                syncConfirmedNapAggregates(in: &day)
                realHistory[iso] = day
            }
        } else {
            napMinutesByDate[iso] = clamped
            // Also align any existing manual/confirmed nap sessions for this day so quick preset buttons (20/30/45/60/90 min)
            // ALWAYS take immediate effect instead of being shadowed by an earlier exact-time or auto nap!
            if var day = realHistory[iso], var sessions = day.napSessions, !sessions.isEmpty {
                let cal = Calendar.current
                let dayDate = AppFormatters.parseIsoDay(iso, calendar: cal) ?? selectedDate
                let defStart = cal.date(bySettingHour: 14, minute: 30, second: 0, of: dayDate) ?? dayDate
                let anchorStart = sessions.first(where: { $0.source == .manual })?.startEpochSec
                    ?? sessions.first(where: { $0.status == .confirmed })?.startEpochSec
                    ?? Int64(defStart.timeIntervalSince1970)
                sessions = sessions.compactMap { s in
                    if s.source == .manual { return nil }
                    var copy = s
                    copy.status = .dismissed
                    copy.didNotify = true
                    return copy
                }
                let presetRec = NapSessionRecord(
                    id: "nap_manual_preset_\(iso)",
                    startEpochSec: anchorStart,
                    endEpochSec: anchorStart + Int64(clamped * 60),
                    durationMinutes: clamped,
                    source: .manual,
                    confidencePct: 100,
                    status: .confirmed,
                    didNotify: true
                )
                sessions.append(presetRec)
                day.napSessions = sessions
                syncConfirmedNapAggregates(in: &day)
                realHistory[iso] = day
            }
        }
        if !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        } else {
            recomputeContinuousEnergy(in: &realHistory)
            dataRevision += 1
            persistState()
            refreshSmartNotificationSchedules(promptPermission: false)
        }
        invalidateSectionCoachingCache(sections: [.hoy, .sueno, .energia])
    }

    func clearNap(for dateIso: String? = nil) {
        logNap(minutes: 0, for: dateIso)
    }

    func setSleepGoalPct(_ pct: Int) {
        let allowed = [70, 85, 100]
        sleepGoalPct = allowed.contains(pct) ? pct : min(max(pct, 70), 100)
        dataRevision += 1
        persistState()
        refreshSmartNotificationSchedules(promptPermission: false)
    }

    var tonightSleepNeedBreakdown: (baseMin: Int, debtMin: Int, strainExtraMin: Int, napCreditMin: Int, goalPct: Int, totalMin: Int) {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness])
        if let hit = cachedTonightSleepNeed { return hit }
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile)
        let fallbackBase = Int((norms.sleepTargetHours * 60.0).rounded())
        let baseMin = WhoopPhysiologyEngine.computeLearnedBaseSleepMinutes(
            history: Array(activeHistory.values),
            fallbackMinutes: fallbackBase
        )
        let todayDate = Date()
        let todayIso = isoFormatter.string(from: todayDate)
        let refDay = activeHistory[todayIso] ?? currentDaySummary
        let debt: Int = {
            if let direct = refDay?.sleepDebtMinutes { return direct }
            let cal = Calendar.current
            for back in 1...7 {
                if let prevDt = cal.date(byAdding: .day, value: -back, to: todayDate) {
                    let prevIso = isoFormatter.string(from: prevDt)
                    if let prevDebt = activeHistory[prevIso]?.sleepDebtMinutes {
                        return Int(WhoopPhysiologyEngine.decaySleepDebtAcrossUnrecordedDays(
                            previousDebtMinutes: Double(prevDebt),
                            missedDays: back
                        ).rounded())
                    }
                }
            }
            return 0
        }()
        let st21 = refDay?.strain21 ?? 0.0
        let stPct = refDay?.strainPct ?? 0
        let napCredit = napCreditMinutes(for: todayIso)
        let res = WhoopPhysiologyEngine.computeDynamicSleepNeed(
            baseTargetMinutes: baseMin,
            accumulatedDebtMinutes: debt,
            strain21: st21,
            strainPct: stPct,
            napCreditMinutes: napCredit,
            method: hrvCalculationMethod,
            goalPct: sleepGoalPct
        )
        cachedTonightSleepNeed = res
        return res
    }

    var computedSleepPlan: ComputedSleepNotificationPlan {
        LocalNotificationManager.computeSleepNotificationPlan(
            wakeHour: notificationSettings.smartAlarmHour,
            wakeMinute: notificationSettings.smartAlarmMinute,
            sleepNeedMinutes: tonightSleepNeedBreakdown.totalMin,
            leadMinutes: notificationSettings.bedtimeLeadMinutes
        )
    }

    var currentWatchAlarmConfig: WatchSmartAlarmConfig {
        notificationSettings.toWatchConfig(
            enabled: smartAlarmEnabled,
            sleepNeedMinutes: tonightSleepNeedBreakdown.totalMin
        )
    }

    func isSmartAlarmArmedOnWatch(now: Date = Date()) -> Bool {
        guard smartAlarmEnabled,
              let targetEp = notificationSettings.smartAlarmWatchArmedTargetEpoch,
              let armedSig = notificationSettings.smartAlarmWatchArmedConfigSignature else {
            return false
        }
        let targetDate = Date(timeIntervalSince1970: targetEp)
        guard targetDate > now.addingTimeInterval(-15 * 60) else { return false }
        return armedSig == currentWatchAlarmConfig.configSignature
    }

    func setSmartAlarmEnabled(_ enabled: Bool, promptPermission: Bool = true) {
        if !enabled && smartAlarmEnabled && whoopFirmwareAlarmSyncEnabled { whoopAlarmDisarmPending = true }
        smartAlarmEnabled = enabled
        if !enabled {
            notificationSettings.smartAlarmWatchArmedTargetEpoch = nil
            notificationSettings.smartAlarmWatchArmedWindowStartEpoch = nil
            notificationSettings.smartAlarmWatchArmedConfigSignature = nil
        }
        persistState()
        refreshSmartNotificationSchedules(promptPermission: promptPermission && enabled)
        pushWatchSnapshotNow(force: true)
    }

    func updateNotificationSettings(_ updated: SmartNotificationSettings, promptPermission: Bool = true) {
        var clean = updated
        clean.smartAlarmWindowMinutes = min(max(clean.smartAlarmWindowMinutes, 0), 30)
        // If user modified alarm timing/mode on iPhone, clear stale Watch armed confirmation until re-armed
        let newSig = clean.toWatchConfig(enabled: smartAlarmEnabled, sleepNeedMinutes: tonightSleepNeedBreakdown.totalMin).configSignature
        if let prevSig = clean.smartAlarmWatchArmedConfigSignature, prevSig != newSig {
            clean.smartAlarmWatchArmedTargetEpoch = nil
            clean.smartAlarmWatchArmedWindowStartEpoch = nil
            clean.smartAlarmWatchArmedConfigSignature = nil
        }
        notificationSettings = clean
        persistState()
        refreshSmartNotificationSchedules(promptPermission: promptPermission)
        pushWatchSnapshotNow(force: true)
    }

    /// Detects whether the user has already woken up and completed the sleep cycle associated with `wakeIso`,
    /// so an explicit "Apagar luces" timestamp never keeps the app or CORE mascot stuck in night mode into the afternoon.
    /// Note: The raw timestamp in `bedtimeLightsOutEpochByWakeDate[wakeIso]` is preserved intact for sleep-latency calculations!
    func hasFinishedSleepCycle(forWakeIso wakeIso: String, since lightsOut: Date, now: Date = Date()) -> Bool {
        let lightsOutEp = lightsOut.timeIntervalSince1970
        let nowEp = now.timeIntervalSince1970

        // 1. Smart Alarm already fired/dismissed after lights-out
        if helioSmartAlarmLastFiredDateIso == wakeIso {
            return true
        }
        if notificationSettings.smartAlarmWakeHistory.contains(where: {
            $0.dateIso == wakeIso && $0.actualWakeDate > lightsOut
        }) {
            return true
        }

        // 2. Real sleep or recovery is already recorded for `wakeIso`
        if let day = realHistory[wakeIso] ?? activeHistory[wakeIso] {
            if validRecoveryPct(for: day) != nil {
                return true
            }
            if day.hasRecordedSleep || (day.asleepMinutes ?? 0) >= RealBiometricDaySummary.minimumPrimarySleepMinutes {
                if let endSec = day.sleepSession?.endEpochSec {
                    let endEp = Double(endSec)
                    if endEp > lightsOutEp && endEp <= nowEp + 600 {
                        return true
                    }
                } else {
                    return true
                }
            }
            // 3. Daytime workout started >= 2h after lights-out
            if day.workouts.contains(where: { wk in
                if let st = wk.startEpochSec {
                    return Double(st) > lightsOutEp + 2 * 3600
                }
                return false
            }) {
                return true
            }
            // 4. Meaningful daytime ambulation (>= 120 steps once >= 4h past lights-out)
            if let steps = day.stepsCount, steps >= 120, (nowEp - lightsOutEp) >= 4 * 3600 {
                return true
            }
        }

        return false
    }

    func activeLightsOutDate(now: Date = Date()) -> Date? {
        let wakeIso = SmartWakeEngine.wakeDateIso(forLightsOut: now)
        if let ep = notificationSettings.bedtimeLightsOutEpochByWakeDate[wakeIso] {
            let d = Date(timeIntervalSince1970: ep)
            let age = now.timeIntervalSince(d)
            if age >= -60 && age <= 14 * 3600 {
                if hasFinishedSleepCycle(forWakeIso: wakeIso, since: d, now: now) {
                    return nil
                }
                return d
            }
        }
        return nil
    }

    /// True ONLY when viewing Today and the user has an active, unfinished Lights-Out bedtime session.
    func isBedtimeRestModeActive(now: Date = Date()) -> Bool {
        guard dayOffset == 0 else { return false }
        return activeLightsOutDate(now: now) != nil
    }

    /// Single source of truth for CORE mascot visual state across Launch, Home, Tab Bar, Diario, Fitness, and Coach Chat.
    /// Connects all 14 real-data physiological & AI states (excluding immuneAlert per user preference) and reacts immediately
    /// to live workouts, vagal breathing, morning calibration, stress, body battery, overreaching, HRV peak window, and recovery.
    func liveCoreMascotState(
        isThinking: Bool = false,
        isVoiceCall: Bool = false,
        justCompletedGoal: Bool = false,
        now: Date = Date()
    ) -> CoreMascotState {
        let avail = dataAvailability
        let isToday = (dayOffset == 0)

        let liveWorkoutOn = liveWorkout.isActive
            || liveStrengthSession.isSessionActive
            || helioLiveWorkout.isActive
            || liveBiofeedback.cardioActive
        let vagalBreathingOn = liveBiofeedback.vagalActive

        let morningSyncing: Bool = isToday && (
            whoopOffloadingHistory
            || ((helioConnected || helioHasSavedStrap) && helioTelemetry.isSyncingDirectHistory)
            || (!avail.hasRecoveryData && morningLockDisplayStatus?.isProvisional == true)
        )

        let highStressOn: Bool = isToday && avail.hasStressData && currentStressScore >= 72
        let lowBatteryOn: Bool = isToday && avail.hasEnergyData && energyPercent < 20

        let overreachingOn: Bool = isToday && (
            autoDeloadModeActive
            || {
                guard avail.hasStrainData && strainPercent > 0 else { return false }
                let optimalUpperPct = Int((optimalEffortRange.upperBound * 100.0).rounded())
                return optimalUpperPct > 0 && strainPercent > optimalUpperPct + 8
            }()
        )

        let peakWindowOn: Bool = avail.hasRecoveryData
            && recoveryPercent >= 80
            && hrvStabilityAndPeak(for: selectedDateIso).isPeakSupercompensationWindow

        let deepRestCalmOn: Bool = isToday
            && avail.hasStressData
            && currentStressScore > 0
            && currentStressScore <= 18

        return CoreMascotState.resolve(
            recoveryPct: avail.hasRecoveryData ? recoveryPercent : nil,
            hasRecoveryData: avail.hasRecoveryData,
            isThinking: isThinking,
            isVoiceCall: isVoiceCall,
            justCompletedGoal: justCompletedGoal,
            isSleepBedtimeActive: isBedtimeRestModeActive(now: now),
            isLiveWorkoutActive: liveWorkoutOn,
            isVagalBreathingActive: vagalBreathingOn,
            isMorningCalibrating: morningSyncing,
            isHighStressActive: highStressOn,
            isLowBatteryCritical: lowBatteryOn,
            isOverreachingActive: overreachingOn,
            isPeakWindowActive: peakWindowOn,
            isDeepRestCalm: deepRestCalmOn,
            respectNightClock: false,
            hourOfDay: Calendar.current.component(.hour, from: now)
        )
    }

    /// Real physiological liquid tank fraction (`0.16...0.82`) derived from Body Battery + Recovery %
    /// so CORE's liquid height always reflects actual user reserves rather than a fixed high level.
    var liveCoreLiquidFillFraction: Double? {
        let av = dataAvailability
        let hasRec = av.hasRecoveryData
        let hasEng = av.hasEnergyData
        guard hasRec || hasEng else { return nil }
        let reservePct: Double
        if hasRec && hasEng {
            let blended = 0.55 * Double(energyPercent) + 0.45 * Double(recoveryPercent)
            let lowCap = min(Double(energyPercent), Double(recoveryPercent)) + 16.0
            reservePct = min(blended, lowCap)
        } else if hasEng {
            reservePct = Double(energyPercent)
        } else {
            reservePct = Double(recoveryPercent)
        }
        let norm = min(max(reservePct, 0.0), 100.0) / 100.0
        return 0.16 + norm * 0.66
    }

    /// Real live heart rate (or resting HR fallback) to synchronize CORE's systolic pulse cadence.
    var liveCoreHeartRateBpm: Double? {
        if let live = liveHrBpm, live >= 38, live <= 220 {
            return Double(live)
        }
        if dataAvailability.hasRestingHrData && restingHrBpm >= 38 && restingHrBpm <= 140 {
            return restingHrBpm
        }
        return nil
    }

    /// Compact 1-line real biometric summary displayed when long-pressing CORE.
    var liveCoreStatusBriefText: String {
        let av = dataAvailability
        let st = liveCoreMascotState()
        var parts: [String] = []
        if st == .highStress, av.hasStressData {
            parts.append("Estrés \(currentStressScore)/100")
            parts.append("Calma 4–6 activa")
        } else if st == .lowBattery, av.hasEnergyData {
            parts.append("Batería baja \(energyPercent)%")
            if av.hasRecoveryData { parts.append("Rec \(recoveryPercent)%") }
        } else if st == .overreaching, av.hasStrainData {
            parts.append("Sobreesfuerzo \(strainPercent)%")
            if av.hasRecoveryData { parts.append("Rec \(recoveryPercent)%") }
        } else {
            if av.hasRecoveryData { parts.append("Rec \(recoveryPercent)%") }
            if av.hasHrvData { parts.append(String(format: "VFC %.0f ms", locale: AppFormatters.esLocale, hrvMs)) }
            if av.hasEnergyData { parts.append("Batería \(energyPercent)%") }
            else if av.hasSleepData { parts.append("Sueño \(sleepDurationText)") }
        }
        if parts.isEmpty {
            return st.accessibilityDescription
        }
        return parts.prefix(3).joined(separator: " · ")
    }

    func beginLightsOutSleep(at date: Date = Date()) {
        let wakeIso = SmartWakeEngine.wakeDateIso(forLightsOut: date)
        var cfg = notificationSettings
        cfg.bedtimeLightsOutEpochByWakeDate[wakeIso] = date.timeIntervalSince1970
        if cfg.bedtimeLightsOutEpochByWakeDate.count > 60 {
            let sortedKeys = cfg.bedtimeLightsOutEpochByWakeDate.keys.sorted()
            for oldKey in sortedKeys.prefix(cfg.bedtimeLightsOutEpochByWakeDate.count - 60) {
                cfg.bedtimeLightsOutEpochByWakeDate.removeValue(forKey: oldKey)
            }
        }
        notificationSettings = cfg
        dataRevision += 1
        persistState()
        pushWatchSnapshotNow(force: true)
    }

    func cancelLightsOutSleep(forWakeDateIso wakeIso: String? = nil) {
        let targetIso = wakeIso ?? SmartWakeEngine.wakeDateIso(forLightsOut: Date())
        var cfg = notificationSettings
        cfg.bedtimeLightsOutEpochByWakeDate.removeValue(forKey: targetIso)
        notificationSettings = cfg
        dataRevision += 1
        persistState()
        pushWatchSnapshotNow(force: true)
    }

    func recordWatchSmartAlarmArmed(config: WatchSmartAlarmConfig, windowStart: Date, target: Date, lightsOutDate: Date? = nil) {
        var cfg = notificationSettings
        cfg.smartAlarmHour = config.targetHour
        cfg.smartAlarmMinute = config.targetMinute
        cfg.smartAlarmWindowMinutes = config.effectiveWindowMinutes
        cfg.smartAlarmMode = config.mode
        cfg.smartAlarmHapticProfile = config.hapticProfile
        cfg.smartAlarmWeekdays = config.weekdays
        cfg.smartAlarmSnoozeMinutes = config.snoozeMinutes
        cfg.smartAlarmWatchArmedWindowStartEpoch = windowStart.timeIntervalSince1970
        cfg.smartAlarmWatchArmedTargetEpoch = target.timeIntervalSince1970
        cfg.smartAlarmWatchArmedConfigSignature = config.configSignature
        if let lo = lightsOutDate {
            let wakeIso = SmartWakeEngine.wakeDateIso(forLightsOut: lo)
            cfg.bedtimeLightsOutEpochByWakeDate[wakeIso] = lo.timeIntervalSince1970
        }
        smartAlarmEnabled = true
        notificationSettings = cfg
        dataRevision += 1
        persistState()
        refreshSmartNotificationSchedules(promptPermission: false)
    }

    func recordWatchSmartAlarmDismissed(record: WatchSmartAlarmWakeRecord) {
        var cfg = notificationSettings
        cfg.smartAlarmWatchArmedWindowStartEpoch = nil
        cfg.smartAlarmWatchArmedTargetEpoch = nil
        cfg.smartAlarmWatchArmedConfigSignature = nil
        if !cfg.smartAlarmWakeHistory.contains(where: { $0.id == record.id }) {
            cfg.smartAlarmWakeHistory.insert(record, at: 0)
            if cfg.smartAlarmWakeHistory.count > 30 {
                cfg.smartAlarmWakeHistory = Array(cfg.smartAlarmWakeHistory.prefix(30))
            }
        }
        notificationSettings = cfg
        dataRevision += 1
        persistState()
        // Cancel today's iPhone backup alarm so it doesn't ring again after Watch woke you early in light sleep!
        LocalNotificationManager.shared.cancelSmartAlarmBackupForToday(dateIso: record.dateIso)
        if whoopFirmwareAlarmSyncEnabled && whoopConnected {
            whoopBleReader.disableStrapAlarm()
            if smartAlarmEnabled {
                // Re-arm strap alarm strictly for tomorrow's occurrence if recurring smart alarm stays active
                whoopAlarmDisarmPending = false
                if let nextSched = SmartWakeEngine.computeNextSchedule(
                    config: currentWatchAlarmConfig,
                    now: record.targetWakeDate.addingTimeInterval(60)
                ) {
                    whoopBleReader.armStrapAlarm(wakeDate: nextSched.targetWakeDate)
                }
            }
        }
    }

    func recordWatchSmartAlarmDisarmed() {
        let prevTargetEpoch = notificationSettings.smartAlarmWatchArmedTargetEpoch
        var cfg = notificationSettings
        cfg.smartAlarmWatchArmedWindowStartEpoch = nil
        cfg.smartAlarmWatchArmedTargetEpoch = nil
        cfg.smartAlarmWatchArmedConfigSignature = nil
        notificationSettings = cfg
        LocalNotificationManager.shared.cancelSmartAlarmBackupForToday()
        if let prevEp = prevTargetEpoch {
            let prevIso = isoFormatter.string(from: Date(timeIntervalSince1970: prevEp))
            LocalNotificationManager.shared.cancelSmartAlarmBackupForToday(dateIso: prevIso)
        }
        if whoopFirmwareAlarmSyncEnabled {
            whoopAlarmDisarmPending = true
            syncWhoopFirmwareAlarmIfConnected()
        }
        syncHelioNativeWakeAlarmIfConnected()
        dataRevision += 1
        persistState()
    }

    func applyWatchSmartAlarmConfigUpdate(_ config: WatchSmartAlarmConfig) {
        if !config.enabled && smartAlarmEnabled && whoopFirmwareAlarmSyncEnabled {
            whoopAlarmDisarmPending = true
        }
        var cfg = notificationSettings
        cfg.smartAlarmHour = config.targetHour
        cfg.smartAlarmMinute = config.targetMinute
        cfg.smartAlarmWindowMinutes = config.effectiveWindowMinutes
        cfg.smartAlarmMode = config.mode
        cfg.smartAlarmHapticProfile = config.hapticProfile
        cfg.smartAlarmWeekdays = config.weekdays
        cfg.smartAlarmSnoozeMinutes = config.snoozeMinutes
        cfg.smartAlarmBackupSoundEnabled = config.backupSoundEnabled
        smartAlarmEnabled = config.enabled
        if !config.enabled {
            cfg.smartAlarmWatchArmedWindowStartEpoch = nil
            cfg.smartAlarmWatchArmedTargetEpoch = nil
            cfg.smartAlarmWatchArmedConfigSignature = nil
        }
        notificationSettings = cfg
        dataRevision += 1
        persistState()
        refreshSmartNotificationSchedules(promptPermission: false)
        pushWatchSnapshotNow(force: true)
    }

    func refreshSmartNotificationSchedules(promptPermission: Bool = false) {
        let todayIso = isoFormatter.string(from: Date())
        let alreadyLogged = hasAnyJournalActivity(for: todayIso)
        let need = tonightSleepNeedBreakdown
        let todaySummary = activeHistory[todayIso] ?? currentDaySummary
        let stPct = todaySummary?.strainPct ?? 0
        let hasSt = todaySummary?.strainPct != nil
        let cfg = notificationSettings
        let alarmOn = smartAlarmEnabled
        let uName = userProfile.displayFirstName
        let liveHk = healthKitAuthorized || healthKitPreviouslyAuthorized
        let calNote = upcomingEarlyWakeWarning()?.label

        let helioFailSafeOn = alarmOn && cfg.helioSmartAlarmEnabled && (helioHasSavedStrap || helioConnected)

        Task { @MainActor [weak self] in
            let status = await LocalNotificationManager.shared.syncAllSchedules(
                settings: cfg,
                smartAlarmEnabled: alarmOn,
                todayJournalAlreadyLogged: alreadyLogged,
                sleepNeedMinutes: need.totalMin,
                sleepDebtMinutes: need.debtMin,
                strainPercent: stPct,
                hasStrainData: hasSt,
                userName: uName,
                promptPermissionIfNeeded: promptPermission,
                usesLiveHealthKit: liveHk,
                earlyTomorrowCalendarNote: calNote,
                helioSmartAlarmActive: helioFailSafeOn
            )
            self?.notificationStatusText = status
        }
        syncWhoopFirmwareAlarmIfConnected()
        syncHelioNativeWakeAlarmIfConnected()
    }

    func triggerTestLocalNotification() {
        let uName = userProfile.displayFirstName
        Task { @MainActor [weak self] in
            let status = await LocalNotificationManager.shared.sendTestNotification(userName: uName)
            self?.notificationStatusText = status
        }
        syncWhoopFirmwareAlarmIfConnected()
    }

    // MARK: - Individual Workout Selection, Editing & Deletion

    func selectWorkout(_ workout: EffortEventItem) {
        var enriched = workout
        if enriched.dateIso == nil {
            enriched.dateIso = selectedDateIso
        }
        selectedWorkoutItem = enriched
    }

    /// Authoritative instant recomputation of workout strain (HR TRIMP + biomechanical muscular load),
    /// daily Strain (`strain21` / `strainPct`), strength minutes, Body Battery energy, derived training-load
    /// caches, Widgets & Watch snapshots whenever any workout, exercise set, RPE, or telemetry changes.
    func recomputeWorkoutAndDayStrain(
        dateIso: String,
        mutatedWorkoutId: String? = nil,
        persist: Bool = true
    ) {
        guard var d = activeHistory[dateIso] else { return }
        let obsPeak = observedPeakHrBpm90d
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile, observedPeakHrBpm: obsPeak)
        let rhrRef = d.restingHrBpm ?? norms.restingHrExpected
        let maxHr = Double(norms.maxHrBpm)

        var histBest1RM: [String: Double] = [:]
        for s in strengthLogs where s.completed && s.weightKg > 0 && s.reps > 0 {
            let k = s.exercise.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let e1rm = s.weightKg * (1.0 + Double(s.reps) / 30.0)
            if e1rm > (histBest1RM[k] ?? 0) { histBest1RM[k] = e1rm }
        }

        if !d.workouts.isEmpty {
            d.workouts = d.workouts.map { w in
                if let onlyId = mutatedWorkoutId, w.id != onlyId, w.strainPct > 0 {
                    return w
                }
                let bioMuscular = WhoopPhysiologyEngine.computeBiomechanicalMuscularLoad(
                    for: w,
                    userWeightKg: userProfile.weightKg,
                    historicalBest1RMByExercise: histBest1RM
                )
                let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
                    durationMin: max(w.durationMin, 1),
                    kcal: max(w.kcal, 0),
                    avgHrBpm: max(w.avgHrBpm, 0),
                    rhrBpm: rhrRef,
                    maxHrBpm: maxHr,
                    banisterB: userProfile.sex.banisterB,
                    totalSets: w.totalSets ?? 0,
                    totalVolumeKg: w.totalVolumeKg ?? 0,
                    rpe: w.rpe,
                    hrSamples: w.hrSamples,
                    hrZoneSeconds6: w.hrZoneSeconds6,
                    muscularLoadOverride: bioMuscular > 0 ? bioMuscular : nil
                )
                var copy = w
                copy.strainScore = ws.strain21
                copy.strainPct = ws.strainPct
                return copy
            }
        }

        d.strengthMinutes = d.workouts
            .filter { $0.categoryLabel == "Fuerza" || !($0.loggedExercises?.isEmpty ?? true) }
            .reduce(0) { $0 + $1.durationMin }

        if let st = WhoopPhysiologyEngine.computeBevelStrain(
            profile: userProfile,
            rhrBpm: rhrRef,
            hrZoneMinutes: d.hrZoneMinutes,
            workouts: d.workouts,
            activeKcal: d.activeKcal.map(Double.init),
            historicalBest1RMByExercise: histBest1RM,
            observedPeakHrBpm: obsPeak,
            hrZone0Minutes: d.hrZone0Minutes,
            stepsCount: d.stepsCount
        ) {
            d.strain21 = st.strain21
            d.strainPct = st.strainPct
        } else {
            d.strain21 = nil
            d.strainPct = nil
        }

        realHistory[dateIso] = d
        recomputeContinuousEnergy(in: &realHistory)
        let refreshedDay = realHistory[dateIso] ?? d
        if let targetId = mutatedWorkoutId ?? selectedWorkoutItem?.id {
            if let freshW = refreshedDay.workouts.first(where: { $0.id == targetId }) {
                if selectedWorkoutItem?.id == targetId {
                    selectedWorkoutItem = freshW
                }
            } else if selectedWorkoutItem?.id == targetId {
                selectedWorkoutItem = nil
            }
        }
        invalidateSectionCoachingCache(sections: [.hoy, .esfuerzo, .fitness, .energia])
        dataRevision += 1
        if persist {
            persistState()
        }
        publishWidgetSnapshot(triggerReload: true, forceReload: false)
        pushWatchSnapshotNow(force: true)
    }

    func updateWorkout(_ updated: EffortEventItem, originalDateIso: String? = nil) {
        let targetIso = updated.dateIso ?? originalDateIso ?? selectedDateIso
        var d = activeHistory[targetIso] ?? RealBiometricDaySummary(dateIso: targetIso)
        var recalc = updated
        recalc.dateIso = targetIso

        if let idx = d.workouts.firstIndex(where: { $0.id == recalc.id }) {
            d.workouts[idx] = recalc
        } else {
            d.workouts.insert(recalc, at: 0)
        }
        realHistory[targetIso] = d
        _ = liveStrengthSession.attachPendingLiveExercisesIfMatched(into: &realHistory)
        recomputeWorkoutAndDayStrain(dateIso: targetIso, mutatedWorkoutId: recalc.id)
    }

    func updateWorkoutReflection(workoutId: String, dateIso: String?, note: String) {
        let targetIso = dateIso ?? selectedDateIso
        guard var d = activeHistory[targetIso],
              let idx = d.workouts.firstIndex(where: { $0.id == workoutId }) else { return }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        d.workouts[idx].reflectionNote = trimmed.isEmpty ? nil : trimmed
        let updated = d.workouts[idx]
        realHistory[targetIso] = d
        if selectedWorkoutItem?.id == workoutId {
            selectedWorkoutItem = updated
        }
        dataRevision += 1
        persistState()
    }

    func updateWorkoutRPE(workoutId: String, dateIso: String?, rpe: Int?) {
        let targetIso = dateIso ?? selectedDateIso
        guard var d = activeHistory[targetIso],
              let idx = d.workouts.firstIndex(where: { $0.id == workoutId }) else { return }
        d.workouts[idx].rpe = rpe.map { min(max($0, 1), 10) }
        realHistory[targetIso] = d
        recomputeWorkoutAndDayStrain(dateIso: targetIso, mutatedWorkoutId: workoutId)
    }

    func saveWorkoutExercises(workoutId: String, dateIso: String?, exercises: [WorkoutExerciseEntry]) {
        let targetIso = dateIso ?? selectedDateIso
        guard var d = activeHistory[targetIso],
              let idx = d.workouts.firstIndex(where: { $0.id == workoutId }) else { return }

        var w = d.workouts[idx]
        if exercises.isEmpty {
            w.loggedExercises = nil
            w.totalSets = nil
            w.totalVolumeKg = nil
            w.targetMuscles = nil
        } else {
            w.loggedExercises = exercises
            let allCompleted = exercises.flatMap { $0.sets.filter(\.completed) }
            w.totalSets = allCompleted.count
            let vol = exercises.reduce(0.0) { $0 + $1.totalVolumeKg }
            w.totalVolumeKg = vol > 0 ? AppleHealthExportImporter.round1(vol) : nil

            // Aggregate real AI-detected target muscles weighted by mechanical work
            var muscleWeight: [MuscleGroupKind: Double] = [:]
            for ex in exercises {
                let work = max(ex.mechanicalLoadScore(userWeightKg: userProfile.weightKg), 1.0)
                for m in ex.muscleBreakdown {
                    muscleWeight[m.muscle, default: 0] += work * (Double(max(m.sharePct, 1)) / 100.0)
                }
            }
            let orderedMuscles = muscleWeight.sorted { $0.value > $1.value }.map { $0.key.rawValue }
            w.targetMuscles = orderedMuscles.isEmpty ? nil : orderedMuscles
        }

        // Synchronize linked StrengthLoggedSet entries cleanly (replace only sets owned by this workoutId)
        strengthLogs.removeAll { $0.workoutId == workoutId }
        for ex in exercises {
            let primaries = ex.muscleBreakdown.filter(\.isPrimary).map(\.muscle)
            let secondaries = ex.muscleBreakdown.filter { !$0.isPrimary }.map(\.muscle)
            let resolvedPrimary = primaries.isEmpty ? (ex.muscleBreakdown.first.map { [$0.muscle] } ?? []) : primaries
            for set in ex.sets where set.completed {
                let equivReps: Int = {
                    if ex.trackingMode == .time {
                        return max(Int((Double(set.durationSeconds ?? 30) / 4.0).rounded()), 1)
                    }
                    return max(set.reps ?? 1, 1)
                }()
                strengthLogs.append(
                    StrengthLoggedSet(
                        id: "\(workoutId)_\(set.id)",
                        dateIso: targetIso,
                        exercise: ex.name,
                        reps: equivReps,
                        weightKg: max(set.weightKg, 0),
                        primaryMuscles: resolvedPrimary,
                        secondaryMuscles: secondaries,
                        completed: true,
                        setKind: set.setKind,
                        rpe: set.vbtTelemetry?.estimatedRpe ?? w.rpe,
                        rir: set.vbtTelemetry?.estimatedRir,
                        durationSeconds: ex.trackingMode == .time ? set.durationSeconds : nil,
                        workoutId: workoutId,
                        muscleShares: ex.muscleBreakdown.isEmpty ? nil : GeminiCoachService.normalizeMuscleShares(ex.muscleBreakdown)
                    )
                )
            }
        }

        d.workouts[idx] = w
        realHistory[targetIso] = d
        recomputeWorkoutAndDayStrain(dateIso: targetIso, mutatedWorkoutId: workoutId)
    }

    // MARK: - AI Routine Exercise Scanner (App-Store-Safe: Apple Intelligence On-Device / Gemini in TestFlight / Local Fallback)

    /// Scans one or more free-text routine exercises using the active AI engine, producing high-precision
    /// `WorkoutRoutineExercise` entries with 100%-normalized EMG muscle breakdowns, unilateral/bilateral detection,
    /// reps-vs-time mode, and extracted prescription (sets, reps/seconds, weight).
    func scanRoutineExercisesWithAI(
        inputText: String,
        fallbackSets: Int = 3,
        fallbackReps: Int = 10,
        fallbackWeightKg: Double = 0,
        preferExplicitFallbackPrescription: Bool = false
    ) async -> (exercises: [WorkoutRoutineExercise], usedLiveAI: Bool, modelUsed: String, summaryNote: String) {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ([], false, "local", "Escribe al menos un ejercicio para escanear.")
        }

        let aiRes: AIAnalyzedExercisesResponse
        if !isAIEnabled {
            aiRes = GeminiCoachService.analyzeStrengthLocally(inputText: trimmed)
        } else if !AppDistributionChannel.supportsCloudGemini || !effectiveCloudAIAllowed || coachAIEngine == .appleIntelligence {
            aiRes = await AppleIntelligenceCoachService.shared.analyzeStrengthExercisesOnDevice(
                inputText: trimmed,
                explicitTrackingMode: nil,
                explicitSets: nil
            )
        } else {
            aiRes = await GeminiCoachService.shared.analyzeStrengthExercisesWithAI(
                inputText: trimmed,
                explicitTrackingMode: nil,
                explicitSets: nil,
                apiKey: geminiApiKey,
                selectedModel: selectedGeminiModel,
                allowCloudAI: effectiveCloudAIAllowed,
                allowKeylessFallback: coachAIEngine.allowsCloudGemini && allowKeylessAIFallback
            )
        }

        let mapped: [WorkoutRoutineExercise] = aiRes.exercises.map { ex in
            let normShares = GeminiCoachService.normalizeMuscleShares(
                ex.muscleBreakdown.isEmpty ? GeminiCoachService.inferBiomechanicalMuscles(for: ex.name) : ex.muscleBreakdown
            )
            let prim = normShares.filter(\.isPrimary).map(\.muscle)
            let sec = normShares.filter { !$0.isPrimary }.map(\.muscle)
            let resolvedPrimary = prim.isEmpty ? (normShares.first.map { [$0.muscle] } ?? [.pectorales]) : prim
            let isUni = ex.isUnilateral ?? GeminiCoachService.isLikelyUnilateralExercise(ex.name)

            let parsedSetsCount = ex.sets.count
            let finalSets = parsedSetsCount > 0 ? min(max(parsedSetsCount, 1), 20) : min(max(fallbackSets, 1), 20)
            let parsedReps = ex.sets.compactMap(\.reps).first
            let parsedDur = ex.sets.compactMap(\.durationSeconds).first
            let parsedWeight = ex.sets.map(\.weightKg).first(where: { $0 > 0 })

            let finalReps: Int = {
                if let r = parsedReps, r > 0 { return min(max(r, 1), 200) }
                if ex.trackingMode == .time { return max(parsedDur ?? 45, 5) }
                return min(max(fallbackReps, 1), 200)
            }()

            let finalDurationSec: Int? = {
                if ex.trackingMode == .time {
                    return max(parsedDur ?? 45, 5)
                }
                return nil
            }()

            let foldedInput = (ex.rawInputNote ?? ex.name).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
            let foldedName = ex.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
            let explicitlyZeroWeight = foldedInput.contains("peso corporal") || foldedInput.contains("sin peso") || foldedInput.contains("bodyweight")
            let naturallyBodyweight = (ex.trackingMode == .time) || GeminiCoachService.isNaturallyBodyweightExercise(foldedName)

            let finalWeightKg: Double = {
                if let w = parsedWeight, w > 0 { return (w * 2.0).rounded() / 2.0 }
                if explicitlyZeroWeight || naturallyBodyweight { return 0 }
                if preferExplicitFallbackPrescription {
                    return max((fallbackWeightKg * 2.0).rounded() / 2.0, 0)
                }
                let snap = exercisePerformanceSnapshot(for: ex.name)
                if snap.totalHistoricalSets > 0 {
                    return (snap.suggestedWeightKg * 2.0).rounded() / 2.0
                }
                return max((fallbackWeightKg * 2.0).rounded() / 2.0, 0)
            }()

            let cleanNote = ex.aiExplanation.map { GeminiCoachService.sanitizeDirectHumanText($0) }
            return WorkoutRoutineExercise(
                id: UUID().uuidString,
                name: ex.name,
                targetSets: finalSets,
                targetReps: finalReps,
                defaultWeightKg: finalWeightKg,
                primaryMuscles: resolvedPrimary,
                secondaryMuscles: sec,
                muscleBreakdown: normShares,
                trackingMode: ex.trackingMode,
                targetDurationSeconds: finalDurationSec,
                isUnilateral: isUni,
                aiExplanation: (cleanNote?.isEmpty == false) ? cleanNote : nil,
                scannedByAI: aiRes.usedLiveAI
            )
        }

        return (mapped, aiRes.usedLiveAI, aiRes.modelUsed, aiRes.summaryNote)
    }

    /// Re-scans all exercises in an existing routine in a single batch AI call, upgrading their exact muscle
    /// activation percentages, unilateral flags, and biomechanical notes while preserving user sets/reps/weights.
    func rescanRoutineExercisesWithAI(
        _ existing: [WorkoutRoutineExercise]
    ) async -> (exercises: [WorkoutRoutineExercise], usedLiveAI: Bool, modelUsed: String) {
        guard !existing.isEmpty else { return ([], false, "local") }
        let numberedInput = existing.enumerated().map { idx, ex in
            "\(idx + 1). \(ex.name)"
        }.joined(separator: "\n")

        let batch = await scanRoutineExercisesWithAI(
            inputText: numberedInput,
            preferExplicitFallbackPrescription: true
        )

        var upgraded: [WorkoutRoutineExercise] = []
        upgraded.reserveCapacity(existing.count)
        for (idx, orig) in existing.enumerated() {
            let foldOrig = orig.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
            let matched: WorkoutRoutineExercise? = {
                if batch.exercises.count == existing.count {
                    return batch.exercises[idx]
                }
                return batch.exercises.first { cand in
                    let fc = cand.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
                    return fc == foldOrig || fc.contains(foldOrig) || foldOrig.contains(fc)
                }
            }()

            if let m = matched {
                var copy = orig
                copy.primaryMuscles = m.primaryMuscles
                copy.secondaryMuscles = m.secondaryMuscles
                copy.muscleBreakdown = m.muscleBreakdown
                copy.trackingMode = m.trackingMode
                if m.trackingMode == .time && copy.targetDurationSeconds == nil {
                    copy.targetDurationSeconds = max(orig.targetReps, 30)
                }
                copy.isUnilateral = m.isUnilateral
                copy.aiExplanation = m.aiExplanation
                copy.scannedByAI = batch.usedLiveAI
                upgraded.append(copy)
            } else {
                let localShares = GeminiCoachService.normalizeMuscleShares(
                    GeminiCoachService.inferBiomechanicalMuscles(for: orig.name)
                )
                var copy = orig
                let prim = localShares.filter(\.isPrimary).map(\.muscle)
                copy.primaryMuscles = prim.isEmpty ? orig.primaryMuscles : prim
                copy.secondaryMuscles = localShares.filter { !$0.isPrimary }.map(\.muscle)
                copy.muscleBreakdown = localShares
                copy.isUnilateral = GeminiCoachService.isLikelyUnilateralExercise(orig.name)
                copy.scannedByAI = false
                upgraded.append(copy)
            }
        }
        return (upgraded, batch.usedLiveAI, batch.modelUsed)
    }

    /// Computes strictly zero-fabrication HR zone thresholds (Karvonen HRR + observed 90-day FCmax) for this user profile.
    func userKarvonenZoneBoundaries(for dateIso: String? = nil) -> (rhr: Int, maxHr: Int, z1Low: Int, z2Low: Int, z3Low: Int, z4Low: Int, z5Low: Int) {
        let obsPeak = observedPeakHrBpm90d
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile, observedPeakHrBpm: obsPeak)
        let iso = dateIso ?? selectedDateIso
        let rhrVal = activeHistory[iso]?.restingHrBpm ?? (restingHrBpm > 30 ? restingHrBpm : norms.restingHrExpected)
        let rhr = Int(min(max(rhrVal, 38.0), 95.0).rounded())
        let maxHr = norms.maxHrBpm
        let hrr = max(Double(maxHr - rhr), 40.0)
        return (
            rhr: rhr,
            maxHr: maxHr,
            z1Low: Int((Double(rhr) + 0.50 * hrr).rounded()),
            z2Low: Int((Double(rhr) + 0.60 * hrr).rounded()),
            z3Low: Int((Double(rhr) + 0.70 * hrr).rounded()),
            z4Low: Int((Double(rhr) + 0.80 * hrr).rounded()),
            z5Low: Int((Double(rhr) + 0.90 * hrr).rounded())
        )
    }

    /// Strict zero-fabrication workout physiological summary (Muscular vs Cardio %, Muscle breakdown,
    /// Muscular load delta + sparkline, Cardiac load delta + sparkline, Cardio focus).
    func workoutPhysiologyDetail(for w: EffortEventItem) -> (
        isStrengthKind: Bool,
        isCyclingKind: Bool,
        muscularPct: Int,
        cardioPct: Int,
        muscularLoadDelta: Int,
        muscularBefore: Int,
        muscularAfter: Int,
        muscularStatusLabel: String,
        cardiacLoadDelta: Int,
        cardiacBefore: Int,
        cardiacAfter: Int,
        cardiacStatusLabel: String,
        muscleShares: [MuscleShareEntry],
        dominantRegionTitle: String,
        dominantRegionPct: Int,
        anaerobicPct: Int,
        anaerobicPts: Int,
        highAeroPct: Int,
        highAeroPts: Int,
        lowAeroPct: Int,
        lowAeroPts: Int
    ) {
        let low = "\(w.title) \(w.categoryLabel)".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
        let isStrength = w.categoryLabel == "Fuerza" || low.contains("fuerza") || low.contains("strength") || low.contains("pesa") || low.contains("gym") || low.contains("core") || !(w.loggedExercises?.isEmpty ?? true)
        let isCycling = w.categoryLabel == "Ciclismo" || low.contains("bici") || low.contains("ciclismo") || low.contains("cycling")
        let isRunning = w.categoryLabel == "Carrera" || low.contains("carrera") || low.contains("run") || low.contains("trail")
        let isSwimming = low.contains("nataci") || low.contains("swim")
        let isRowing = low.contains("remo") || low.contains("row")
        let isWalking = low.contains("caminat") || low.contains("sender") || low.contains("walk") || low.contains("hik")

        let iso = w.dateIso ?? selectedDateIso
        let daySummary = activeHistory[iso]

        // 1. Exact HR zone seconds (real only!)
        let zSec: [Int] = {
            if let zs = w.hrZoneSeconds6, zs.count == 6, zs.reduce(0, +) > 0 { return zs }
            if let zm = w.hrZoneMinutes6, zm.count == 6, zm.reduce(0, +) > 0 { return zm.map { $0 * 60 } }
            if let d = daySummary, d.workouts.count == 1 {
                let z15 = d.hrZoneMinutes
                if z15.count == 5 && z15.reduce(0, +) > 0 {
                    return [(d.hrZone0Minutes ?? 0) * 60] + z15.map { $0 * 60 }
                }
            }
            return [0, 0, 0, 0, 0, 0]
        }()
        let totalZSec = zSec.reduce(0, +)

        // Cardio Focus (Anaeróbico = Z5 + 35% Z4, Aeró. alto = 65% Z4 + Z3, Aeró. bajo = Z0 + Z1 + Z2)
        let lowSec = Double(zSec[0] + zSec[1] + zSec[2])
        let highSec = Double(zSec[3]) + Double(zSec[4]) * 0.65
        let lowPct = totalZSec > 0 ? Int((lowSec / Double(totalZSec) * 100.0).rounded()) : 0
        let highPct = totalZSec > 0 ? Int((highSec / Double(totalZSec) * 100.0).rounded()) : 0
        let anaeroPct = totalZSec > 0 ? max(0, 100 - lowPct - highPct) : 0

        let lowPts = Int(((Double(zSec[0]) * 0.15 + Double(zSec[1]) * 0.45 + Double(zSec[2]) * 0.85) / 60.0).rounded())
        let highPts = Int(((Double(zSec[3]) * 1.45 + Double(zSec[4]) * 0.65 * 2.1) / 60.0).rounded())
        let anaeroPts = Int(((Double(zSec[5]) * 3.0 + Double(zSec[4]) * 0.35 * 2.3) / 60.0).rounded())

        // 2. Real Cardiac Load Delta & Trailing EWMA context anchored on the workout's own date
        let workoutAnchorDate = AppFormatters.parseIsoDay(iso) ?? selectedDate
        let isSelectedDate = (iso == selectedDateIso)
        let rawCardioPts = lowPts + highPts + anaeroPts
        let cardiacDelta: Int = {
            if rawCardioPts > 0 { return max(1, Int((Double(rawCardioPts) * 0.50).rounded())) }
            if w.strainPct > 0 { return max(1, Int((Double(w.strainPct) * 0.25).rounded())) }
            return 0
        }()
        let cardioAnalysis: TrainingLoadAnalysis = isSelectedDate
            ? trainingLoadAnalysis(tab: .cardio, spanDays: 14, windowPageOffset: 0)
            : WhoopPhysiologyEngine.computeTrainingLoadAnalysis(
                tab: .cardio,
                history: activeHistory,
                strengthLogs: strengthLogs,
                anchorDate: workoutAnchorDate,
                spanDays: 14,
                windowPageOffset: 0,
                profile: userProfile
            )
        let cardioAfter = max(cardioAnalysis.currentLoad, cardiacDelta)
        let cardioBefore = max(cardioAfter - cardiacDelta, 0)
        let cardioStatus = cardioAnalysis.hasAnyData ? cardioAnalysis.currentState.rawValue : "Calibrando"

        // 3. Real Muscle Shares & Muscular Load Delta (STRICT ZERO-FABRICATION!)
        var shares: [MuscleShareEntry] = []
        var muscularDelta = 0
        var muscularPct = 0
        var cardioPct = 100

        if let exercises = w.loggedExercises, !exercises.isEmpty {
            var rawMap: [MuscleGroupKind: Double] = [:]
            var primarySet = Set<MuscleGroupKind>()
            var totalMechWork = 0.0
            for ex in exercises {
                let work = max(ex.mechanicalLoadScore(userWeightKg: userProfile.weightKg), 1.0)
                totalMechWork += work
                for m in ex.muscleBreakdown {
                    rawMap[m.muscle, default: 0] += work * (Double(max(m.sharePct, 1)) / 100.0)
                    if m.isPrimary { primarySet.insert(m.muscle) }
                }
            }
            let sumW = max(rawMap.values.reduce(0, +), 0.001)
            let sorted = rawMap.sorted { $0.value > $1.value }
            var remaining = 100
            for (idx, item) in sorted.enumerated() {
                let pct: Int
                if idx == sorted.count - 1 {
                    pct = max(remaining, 1)
                } else {
                    pct = max(1, Int((item.value / sumW * 100.0).rounded()))
                    remaining -= pct
                }
                shares.append(MuscleShareEntry(muscle: item.key, sharePct: pct, isPrimary: primarySet.contains(item.key)))
            }
            // Normalize exact sum to 100
            let sumPct = shares.reduce(0) { $0 + $1.sharePct }
            if sumPct != 100, !shares.isEmpty {
                shares[0].sharePct = max(1, shares[0].sharePct + (100 - sumPct))
            }
            muscularDelta = max(1, min(95, Int((totalMechWork * 0.28).rounded())))
            let denom = Double(muscularDelta) + Double(max(cardiacDelta, 1))
            muscularPct = min(max(Int((Double(muscularDelta) / denom * 100.0).rounded()), 15), 92)
            cardioPct = 100 - muscularPct
        } else if isStrength {
            // Keep per-muscle breakdown empty (zero fabrication until exercises are logged), while
            // reflecting real session muscular load consistent with `computeTrainingLoadAnalysis(.muscular)`!
            shares = []
            if w.durationMin >= 5 && (w.avgHrBpm > 0 || w.kcal > 0 || w.strainPct > 0) {
                let rawMuscStim = max(Double(w.strainPct) * 1.45, Double(w.durationMin) * 0.88)
                muscularDelta = max(1, min(65, Int((rawMuscStim * 0.28).rounded())))
                let denom = Double(muscularDelta) + Double(max(cardiacDelta, 4))
                muscularPct = min(max(Int((Double(muscularDelta) / denom * 100.0).rounded()), 28), 68)
                cardioPct = 100 - muscularPct
            } else {
                muscularDelta = 0
                muscularPct = 0
                cardioPct = 100
            }
        } else if w.durationMin > 0 && (w.avgHrBpm > 0 || (w.distanceKm ?? 0) > 0 || w.kcal > 0) {
            // Biomechanical muscle distribution ONLY for recorded endurance sports with real telemetry
            if isCycling {
                shares = [
                    MuscleShareEntry(muscle: .cuadriceps, sharePct: 40, isPrimary: true),
                    MuscleShareEntry(muscle: .gluteos, sharePct: 25, isPrimary: true),
                    MuscleShareEntry(muscle: .pantorrillas, sharePct: 15, isPrimary: false),
                    MuscleShareEntry(muscle: .isquiotibiales, sharePct: 10, isPrimary: false),
                    MuscleShareEntry(muscle: .flexoresCadera, sharePct: 10, isPrimary: false)
                ]
                let elevBoost = (w.elevationM ?? 0) * 0.12
                let distBoost = (w.distanceKm ?? 0) * 1.4
                let durBoost = Double(w.durationMin) * 0.35
                muscularDelta = max(1, Int((durBoost + distBoost + elevBoost).rounded()))
            } else if isRunning || isWalking {
                shares = [
                    MuscleShareEntry(muscle: .cuadriceps, sharePct: 35, isPrimary: true),
                    MuscleShareEntry(muscle: .pantorrillas, sharePct: 25, isPrimary: true),
                    MuscleShareEntry(muscle: .gluteos, sharePct: 20, isPrimary: false),
                    MuscleShareEntry(muscle: .isquiotibiales, sharePct: 12, isPrimary: false),
                    MuscleShareEntry(muscle: .flexoresCadera, sharePct: 8, isPrimary: false)
                ]
                muscularDelta = max(1, Int((Double(w.durationMin) * 0.45 + (w.distanceKm ?? 0) * 1.8).rounded()))
            } else if isSwimming || isRowing {
                shares = [
                    MuscleShareEntry(muscle: .dorsales, sharePct: 35, isPrimary: true),
                    MuscleShareEntry(muscle: .hombros, sharePct: 25, isPrimary: true),
                    MuscleShareEntry(muscle: .espaldaAlta, sharePct: 15, isPrimary: false),
                    MuscleShareEntry(muscle: .abdominales, sharePct: 15, isPrimary: false),
                    MuscleShareEntry(muscle: .triceps, sharePct: 10, isPrimary: false)
                ]
                muscularDelta = max(1, Int((Double(w.durationMin) * 0.40).rounded()))
            }
            if muscularDelta > 0 {
                let denom = Double(muscularDelta) + Double(max(cardiacDelta * 2, 4))
                muscularPct = min(max(Int((Double(muscularDelta) / denom * 100.0).rounded()), 10), 45)
                cardioPct = 100 - muscularPct
            }
        }

        let muscAnalysis: TrainingLoadAnalysis = isSelectedDate
            ? trainingLoadAnalysis(tab: .muscular, spanDays: 14, windowPageOffset: 0)
            : WhoopPhysiologyEngine.computeTrainingLoadAnalysis(
                tab: .muscular,
                history: activeHistory,
                strengthLogs: strengthLogs,
                anchorDate: workoutAnchorDate,
                spanDays: 14,
                windowPageOffset: 0,
                profile: userProfile
            )
        let muscAfter = max(muscAnalysis.currentLoad, muscularDelta)
        let muscBefore = max(muscAfter - muscularDelta, 0)
        let muscStatus = muscAnalysis.hasAnyData ? muscAnalysis.currentState.rawValue : "Calibrando"

        // Group region headline (e.g. "Piernas", "Torso", "Empuje", "Tirón", "Brazos", "Core")
        let regionInfo: (title: String, pct: Int) = {
            guard !shares.isEmpty else { return ("No hay datos", 0) }
            let legSet: Set<MuscleGroupKind> = [.cuadriceps, .gluteos, .pantorrillas, .isquiotibiales, .flexoresCadera, .abductores, .aductores]
            let pushSet: Set<MuscleGroupKind> = [.pectorales, .hombros, .triceps]
            let pullSet: Set<MuscleGroupKind> = [.dorsales, .espaldaAlta, .trapecio, .biceps, .antebrazo, .manguitoRotador, .lumbares, .cuello]
            let coreSet: Set<MuscleGroupKind> = [.abdominales, .oblicuos]
            var buckets: [(String, Int)] = [
                ("Piernas", shares.filter { legSet.contains($0.muscle) }.reduce(0) { $0 + $1.sharePct }),
                ("Empuje", shares.filter { pushSet.contains($0.muscle) }.reduce(0) { $0 + $1.sharePct }),
                ("Tirón", shares.filter { pullSet.contains($0.muscle) }.reduce(0) { $0 + $1.sharePct }),
                ("Core", shares.filter { coreSet.contains($0.muscle) }.reduce(0) { $0 + $1.sharePct })
            ]
            let upperTotal = buckets[1].1 + buckets[2].1
            if upperTotal >= 80 && buckets[1].1 > 20 && buckets[2].1 > 20 {
                return ("Torso", upperTotal)
            }
            buckets.sort { $0.1 > $1.1 }
            return (buckets[0].0, buckets[0].1)
        }()

        return (
            isStrengthKind: isStrength,
            isCyclingKind: isCycling,
            muscularPct: muscularPct,
            cardioPct: cardioPct,
            muscularLoadDelta: muscularDelta,
            muscularBefore: muscBefore,
            muscularAfter: muscAfter,
            muscularStatusLabel: muscStatus,
            cardiacLoadDelta: cardiacDelta,
            cardiacBefore: cardioBefore,
            cardiacAfter: cardioAfter,
            cardiacStatusLabel: cardioStatus,
            muscleShares: shares,
            dominantRegionTitle: regionInfo.title,
            dominantRegionPct: regionInfo.pct,
            anaerobicPct: anaeroPct,
            anaerobicPts: anaeroPts,
            highAeroPct: highPct,
            highAeroPts: highPts,
            lowAeroPct: lowPct,
            lowAeroPts: lowPts
        )
    }

    func deleteWorkout(id: String, dateIso: String? = nil) {
        let targetIso = dateIso ?? selectedWorkoutItem?.dateIso ?? selectedDateIso
        guard var d = activeHistory[targetIso] else { return }
        let removedWorkouts = d.workouts.filter { $0.id == id }
        deletedWorkoutIds.insert(id)
        for rem in removedWorkouts {
            let endEp: Int64? = rem.startEpochSec.map { sEp in
                sEp + Int64(max(rem.totalDurationSec ?? (rem.durationMin * 60), 60))
            }
            let exclusion = DeletedWorkoutExclusion(
                id: rem.id,
                dateIso: targetIso,
                startEpochSec: rem.startEpochSec,
                endEpochSec: endEp,
                kcal: max(rem.kcal, 0),
                hrZoneSeconds6: rem.hrZoneSeconds6,
                hrZoneMinutes6: rem.hrZoneMinutes6
            )
            deletedWorkoutExclusions[rem.id] = exclusion

            // Immediately subtract the deleted workout's HR zone minutes (Z0..Z5) and active kcal
            // so daily Strain, cardio load, and Body Battery drop cleanly to reflect its removal!
            let rmZ6 = exclusion.resolvedZoneMinutes6
            if rmZ6.reduce(0, +) > 0 {
                if let curZ0 = d.hrZone0Minutes {
                    let nextZ0 = max(curZ0 - rmZ6[0], 0)
                    d.hrZone0Minutes = nextZ0 > 0 ? nextZ0 : nil
                }
                if d.hrZoneMinutes.count >= 5 {
                    d.hrZoneMinutes = (0..<5).map { idx in
                        max(d.hrZoneMinutes[idx] - rmZ6[idx + 1], 0)
                    }
                }
            }
            if rem.kcal > 0, let curAct = d.activeKcal {
                d.activeKcal = max(curAct - rem.kcal, 0)
            }
        }
        d.workouts.removeAll { $0.id == id }
        realHistory[targetIso] = d
        if var watchRaw = watchRawByDate[targetIso] {
            watchRaw.workouts.removeAll { $0.id == id }
            watchRawByDate[targetIso] = watchRaw
        }
        let remainingStrengthExercises = Set(
            d.workouts.flatMap { ($0.loggedExercises ?? []).map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } }
        )
        let deletedExerciseNames = Set(
            removedWorkouts.flatMap { ($0.loggedExercises ?? []).map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } }
        )
        strengthLogs.removeAll { log in
            if log.workoutId == id { return true }
            if log.dateIso == targetIso && log.workoutId == nil {
                let norm = log.exercise.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return deletedExerciseNames.contains(norm) && !remainingStrengthExercises.contains(norm)
            }
            return false
        }
        _ = liveStrengthSession.attachPendingLiveExercisesIfMatched(into: &realHistory)
        if selectedWorkoutItem?.id == id {
            selectedWorkoutItem = nil
        }
        recomputeWorkoutAndDayStrain(dateIso: targetIso, mutatedWorkoutId: nil)
    }

    func restoreDeletedWorkout(
        _ workout: EffortEventItem,
        dateIso: String,
        exclusion: DeletedWorkoutExclusion?,
        previousStrengthLogs: [StrengthLoggedSet]
    ) {
        deletedWorkoutIds.remove(workout.id)
        let prevEx = exclusion ?? deletedWorkoutExclusions[workout.id]
        deletedWorkoutExclusions.removeValue(forKey: workout.id)

        var d = activeHistory[dateIso] ?? RealBiometricDaySummary(dateIso: dateIso)
        if let ex = prevEx {
            let addZ6 = ex.resolvedZoneMinutes6
            if addZ6.reduce(0, +) > 0 {
                if addZ6[0] > 0 {
                    d.hrZone0Minutes = (d.hrZone0Minutes ?? 0) + addZ6[0]
                }
                let baseZones = d.hrZoneMinutes.count >= 5 ? d.hrZoneMinutes : [0, 0, 0, 0, 0]
                d.hrZoneMinutes = (0..<5).map { idx in
                    max(baseZones[idx] + addZ6[idx + 1], 0)
                }
            }
            if ex.kcal > 0, let curAct = d.activeKcal {
                d.activeKcal = curAct + ex.kcal
            }
        }
        var restored = workout
        restored.dateIso = dateIso
        if let idx = d.workouts.firstIndex(where: { $0.id == restored.id }) {
            d.workouts[idx] = restored
        } else {
            d.workouts.insert(restored, at: 0)
        }
        realHistory[dateIso] = d

        // Restore any WatchRaw mirror if this workout originated from HealthKit / Watch
        if UUID(uuidString: restored.id) != nil, var raw = watchRawByDate[dateIso] {
            if !raw.workouts.contains(where: { $0.id == restored.id }) {
                raw.workouts.append(restored)
                watchRawByDate[dateIso] = raw
            }
        }

        // Restore previous linked strength logs cleanly without duplicates
        if !previousStrengthLogs.isEmpty {
            let existingLogIds = Set(strengthLogs.map(\.id))
            for log in previousStrengthLogs where !existingLogIds.contains(log.id) {
                strengthLogs.append(log)
            }
        } else if let exs = restored.loggedExercises, !exs.isEmpty {
            saveWorkoutExercises(workoutId: restored.id, dateIso: dateIso, exercises: exs)
            return
        }

        recomputeWorkoutAndDayStrain(dateIso: dateIso, mutatedWorkoutId: restored.id)
    }

    func workoutIntradaySamples(for workout: EffortEventItem) -> [TimedBiometricPoint] {
        let cleanDirect = (workout.hrSamples ?? []).filter { $0.value >= 35.0 }
        if cleanDirect.count >= 6 {
            return cleanDirect
        }
        let iso = workout.dateIso ?? selectedDateIso
        guard let sEp = workout.startEpochSec else { return [] }
        let eEp = sEp + Int64(max(workout.totalDurationSec ?? (workout.durationMin * 60), 60))
        if let bins = whoopSensorCacheByDate[iso]?.sortedBins, !bins.isEmpty {
            let binHrPts: [TimedBiometricPoint] = bins.compactMap { b in
                guard b.avgHrBpm >= 40.0, b.epochSec >= (sEp - 120), b.epochSec <= (eEp + 120) else { return nil }
                return TimedBiometricPoint(minuteOfDay: b.minuteOfDay, value: b.avgHrBpm, epochSec: b.epochSec)
            }
            if binHrPts.count >= 4 {
                return binHrPts
            }
        }
        return []
    }

    func addEffortEvent(title: String, durationMin: Int, kcal: Int) {
        var d = realHistory[selectedDateIso] ?? currentDaySummary ?? RealBiometricDaySummary(dateIso: selectedDateIso)
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile)
        let rhrRef = d.restingHrBpm ?? norms.restingHrExpected
        let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: max(durationMin, 1),
            kcal: max(kcal, 0),
            avgHrBpm: 0,
            rhrBpm: rhrRef,
            maxHrBpm: Double(norms.maxHrBpm),
            banisterB: userProfile.sex.banisterB
        )
        let startEp = Int64(selectedDate.timeIntervalSince1970) - Int64(max(durationMin, 1) * 60)
        let ev = EffortEventItem(
            id: UUID().uuidString,
            title: title,
            timeRange: "Hoy",
            durationMin: max(durationMin, 1),
            avgHrBpm: 0,
            strainScore: ws.strain21,
            strainPct: ws.strainPct,
            categoryLabel: "Actividad",
            kcal: max(kcal, 0),
            dateIso: selectedDateIso,
            startEpochSec: startEp
        )
        d.workouts.insert(ev, at: 0)
        if let st = WhoopPhysiologyEngine.computeBevelStrain(
            profile: userProfile,
            rhrBpm: rhrRef,
            hrZoneMinutes: d.hrZoneMinutes,
            workouts: d.workouts,
            activeKcal: d.activeKcal.map { Double($0) },
            hrZone0Minutes: d.hrZone0Minutes,
            stepsCount: d.stepsCount
        ) {
            d.strain21 = st.strain21
            d.strainPct = st.strainPct
        }
        realHistory[selectedDateIso] = d
        invalidateSectionCoachingCache(sections: [.hoy, .esfuerzo, .fitness])
        dataRevision += 1
        persistState()
    }

    func toggleSetCompleted(_ id: String) {
        if let idx = strengthSets.firstIndex(where: { $0.id == id }) {
            strengthSets[idx].completed.toggle()
        }
    }

    func addStrengthSet(exercise: String = "Press militar", reps: Int = 10, weightKg: Double = 45) {
        strengthSets.append((UUID().uuidString, exercise, reps, weightKg, false))
    }

    func setRestTimerDuration(_ seconds: Int) {
        let clamped = min(max(seconds, 10), 600)
        restTimer.defaultDurationSeconds = clamped
        restTimer.persistDefaults()
        if !restTimerRunning {
            restTimerSeconds = clamped
        } else {
            startRestTimer(seconds: clamped)
        }
    }

    func setRestTimerAutoStart(_ enabled: Bool) {
        restTimer.autoStartAfterSet = enabled
        restTimer.persistDefaults()
    }

    func adjustActiveRestTimer(deltaSeconds: Int) {
        if restTimerRunning, let end = restTimerEndDate {
            let nextRem = min(max(Int(ceil(end.timeIntervalSinceNow)) + deltaSeconds, 5), 600)
            restTimerEndDate = Date().addingTimeInterval(TimeInterval(nextRem))
            restTimerSeconds = nextRem
        } else {
            setRestTimerDuration(restTimer.defaultDurationSeconds + deltaSeconds)
        }
    }

    func resetRestTimer() {
        timerTask?.cancel()
        restTimerRunning = false
        restTimerEndDate = nil
        restTimerSeconds = restTimer.defaultDurationSeconds
    }

    func startRestTimer(seconds: Int? = nil) {
        timerTask?.cancel()
        let startSec = seconds.map { min(max($0, 1), 600) } ?? min(max(restTimer.defaultDurationSeconds, 10), 600)
        restTimerRunning = true
        restTimerSeconds = startSec
        let endDate = Date().addingTimeInterval(TimeInterval(startSec))
        restTimerEndDate = endDate
        timerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.restTimerRunning, let end = self.restTimerEndDate else { break }
                let rem = max(Int(ceil(end.timeIntervalSinceNow)), 0)
                if self.restTimerSeconds != rem {
                    self.restTimerSeconds = rem
                }
                if rem == 0 {
                    self.restTimerRunning = false
                    self.restTimerEndDate = nil
                    self.restTimerSeconds = self.restTimer.defaultDurationSeconds
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    self.triggerWhoopWorkoutHapticIfEnabled(.restReady)
                    if !self.whoopConnected && self.helioConnected && self.whoopWorkoutHapticsEnabled {
                        self.helioBleReader.triggerImmediateAlertHaptic(high: false)
                    }
                    break
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    func toggleRestTimer() {
        if restTimerRunning {
            timerTask?.cancel()
            restTimerRunning = false
            restTimerEndDate = nil
        } else {
            let startSec = restTimerSeconds > 0 ? restTimerSeconds : restTimer.defaultDurationSeconds
            startRestTimer(seconds: startSec)
        }
    }

    func refreshBackgroundRestTimer() {
        guard restTimerRunning, let end = restTimerEndDate else { return }
        let rem = max(Int(ceil(end.timeIntervalSinceNow)), 0)
        restTimerSeconds = rem
        if rem == 0 {
            restTimerRunning = false
            restTimerEndDate = nil
            restTimerSeconds = restTimer.defaultDurationSeconds
            timerTask?.cancel()
        }
    }
}
