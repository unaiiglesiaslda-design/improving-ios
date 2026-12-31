import Foundation
import UserNotifications

struct ComputedSleepNotificationPlan: Equatable {
    let bedtimeHour: Int
    let bedtimeMinute: Int
    let bedtimeLabel: String
    let notifyHour: Int
    let notifyMinute: Int
    let notifyLabel: String
    let wakeLabel: String
    let sleepNeedLabel: String
}

struct ScheduledBedtimeEntry: Equatable {
    let identifier: String
    let fireDate: Date
    let isPersonalizedTonight: Bool
    let title: String
    let body: String
}

extension Notification.Name {
    static let improvingDeepLinkRequested = Notification.Name("com.improving.deepLinkRequested")
    static let improvingNapActionRequested = Notification.Name("com.improving.napActionRequested")
}

@MainActor
final class LocalNotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LocalNotificationManager()

    private let bedtimeTodayId = "com.improving.notif.sleep.bedtime.today"
    private let bedtimeId = "com.improving.notif.sleep.bedtime"
    private let bedtimeDayPrefix = "com.improving.notif.sleep.bedtime.d"
    private let smartAlarmId = "com.improving.notif.sleep.smartalarm"
    private let smartAlarmDayPrefix = "com.improving.notif.sleep.smartalarm.d"
    private let testId = "com.improving.notif.test"
    private let journalDayPrefix = "com.improving.notif.journal.d"
    private let napCategoryId = "com.improving.category.napDetected"
    private let napConfirmActionId = "com.improving.action.nap.confirm"
    private let napDismissActionId = "com.improving.action.nap.dismiss"
    private let workoutCategoryId = "com.improving.category.workoutFinished"
    private var isSyncingSchedules = false
    private var pendingScheduleArgs: (() async -> String)? = nil

    /// Cold-launch buffer: guarantees tapping a notification when the app was terminated NEVER drops the target route
    /// even if iOS delivers `didReceive` before SwiftUI mounts `ImprovingRootView`.
    private(set) var pendingLaunchRoute: (route: String, dateIso: String?)? = nil

    func consumePendingLaunchRoute() -> (route: String, dateIso: String?)? {
        let out = pendingLaunchRoute
        pendingLaunchRoute = nil
        return out
    }

    func clearPendingLaunchRoute() {
        pendingLaunchRoute = nil
    }

    private var managedIdentifiers: [String] {
        var ids = [
            bedtimeTodayId,
            bedtimeId,
            smartAlarmId,
            "com.improving.notif.journal.daily",
            "com.improving.notif.helio.failsafe"
        ]
        for i in 0...7 {
            ids.append("\(journalDayPrefix)\(i)")
            ids.append("\(bedtimeDayPrefix)\(i)")
            ids.append("\(smartAlarmDayPrefix)\(i)")
        }
        return ids
    }

    /// Cancels any pending follow-up Helio wake pulses (15 s / 30 s) as soon as the user opens the app.
    func cancelPendingHelioFollowUpPulses() {
        let center = UNUserNotificationCenter.current()
        let ids = (0..<4).map { "com.improving.notif.helio.smartalarm.\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Cancels today's iPhone backup wake notification cleanly when Apple Watch or Helio Strap already woke the user
    /// earlier inside the light-sleep window or disarmed the alarm (preserves tomorrow's rolling backups!).
    func cancelSmartAlarmBackupForToday(dateIso: String? = nil) {
        let center = UNUserNotificationCenter.current()
        let cal = Calendar.current
        let now = Date()
        let targetIso: String = {
            if let explicit = dateIso, !explicit.isEmpty { return explicit }
            let comps = cal.dateComponents([.year, .month, .day], from: now)
            return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
        }()
        let immediateIds = [
            "\(smartAlarmDayPrefix)\(targetIso)",
            "\(smartAlarmDayPrefix)0",
            smartAlarmId,
            "com.improving.notif.helio.failsafe"
        ]
        center.removePendingNotificationRequests(withIdentifiers: immediateIds)
        center.removeDeliveredNotifications(withIdentifiers: immediateIds)
        let prefix = smartAlarmDayPrefix
        Task {
            let pending = await center.pendingNotificationRequests()
            let matchingIds = pending.compactMap { req -> String? in
                guard req.identifier.hasPrefix(prefix) else { return nil }
                if req.identifier == "\(prefix)\(targetIso)" { return req.identifier }
                if let calTrigger = req.trigger as? UNCalendarNotificationTrigger,
                   let nextDate = calTrigger.nextTriggerDate(),
                   cal.isDate(nextDate, inSameDayAs: now) {
                    return req.identifier
                }
                return nil
            }
            if !matchingIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: matchingIds)
            }
        }
    }

    func registerDelegate() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let confirmAction = UNNotificationAction(
            identifier: napConfirmActionId,
            title: "Confirmar siesta",
            options: [.foreground, .authenticationRequired]
        )
        let dismissAction = UNNotificationAction(
            identifier: napDismissActionId,
            title: "No era siesta",
            options: [.destructive, .authenticationRequired]
        )
        let napCategory = UNNotificationCategory(
            identifier: napCategoryId,
            actions: [confirmAction, dismissAction],
            intentIdentifiers: [],
            options: []
        )
        let workoutCategory = UNNotificationCategory(
            identifier: workoutCategoryId,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([napCategory, workoutCategory])
    }

    /// Fires a discreet interactive local notification once a detected nap has ended (M1).
    /// Includes native iOS Lock Screen buttons: «Confirmar siesta» and «No era siesta».
    func deliverDetectedNapNotification(
        nap: NapSessionRecord,
        dateIso: String,
        userName: String
    ) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let allowed = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
            || settings.authorizationStatus == .ephemeral
        guard allowed else { return }

        let content = UNMutableNotificationContent()
        content.categoryIdentifier = napCategoryId
        content.sound = .default
        content.title = "😴 Posible siesta detectada (\(nap.durationMinutes) min)"
        let range = nap.timeRangeLabel()
        let credit = nap.sleepCreditMinutes
        let recharge = nap.estimatedEnergyRechargePct
        let cleanName = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let lead = cleanName.isEmpty ? "" : "\(cleanName), "
        content.body = "\(lead)detectamos descanso de \(range) (\(nap.source.displayBadge)). Si la confirmas sumará +\(recharge)% Energía y −\(credit) min de sueño esta noche."
        content.userInfo = [
            "route": "sueno",
            "napId": nap.id,
            "dateIso": dateIso
        ]

        let reqId = "com.improving.notif.nap.\(nap.id)"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1.0, repeats: false)
        let req = UNNotificationRequest(identifier: reqId, content: content, trigger: trigger)
        try? await center.add(req)
    }

    func removeDeliveredNapNotification(napId: String) {
        let reqId = "com.improving.notif.nap.\(napId)"
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [reqId])
        center.removeDeliveredNotifications(withIdentifiers: [reqId])
    }

    /// Pure deterministic personalized copy generator for post-workout local notifications.
    nonisolated static func buildWorkoutFinishedNotificationContent(
        workout: EffortEventItem,
        userName: String,
        recoveryPct: Int?,
        energyRemainingPct: Int?,
        dailyStrainPct: Int?,
        hourOfDay: Int
    ) -> (title: String, subtitle: String, body: String) {
        let lowTitle = (workout.title + " " + workout.categoryLabel).lowercased()
        let emoji: String
        let isStrength: Bool
        if lowTitle.contains("fuerza") || lowTitle.contains("pesa") || lowTitle.contains("gimnas") || lowTitle.contains("strength") || (workout.totalSets ?? 0) > 0 {
            emoji = "🏋️"
            isStrength = true
        } else if lowTitle.contains("corr") || lowTitle.contains("run") || lowTitle.contains("trail") {
            emoji = "🏃"
            isStrength = false
        } else if lowTitle.contains("bici") || lowTitle.contains("cicl") || lowTitle.contains("spin") || lowTitle.contains("cycl") {
            emoji = "🚴"
            isStrength = false
        } else if lowTitle.contains("nad") || lowTitle.contains("natac") || lowTitle.contains("swim") {
            emoji = "🏊"
            isStrength = false
        } else if lowTitle.contains("camin") || lowTitle.contains("sender") || lowTitle.contains("walk") || lowTitle.contains("hik") {
            emoji = "🥾"
            isStrength = false
        } else if lowTitle.contains("yoga") || lowTitle.contains("pilat") || lowTitle.contains("movil") || lowTitle.contains("estir") {
            emoji = "🧘"
            isStrength = false
        } else if lowTitle.contains("fútbol") || lowTitle.contains("futbol") || lowTitle.contains("tenis") || lowTitle.contains("pádel") || lowTitle.contains("padel") || lowTitle.contains("balonc") {
            emoji = "⚽"
            isStrength = false
        } else if lowTitle.contains("hiit") || lowTitle.contains("cross") || lowTitle.contains("interval") {
            emoji = "🔥"
            isStrength = false
        } else {
            emoji = "⚡"
            isStrength = false
        }

        let cleanTitle = workout.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = cleanTitle.isEmpty
            ? "\(emoji) Entreno completado"
            : "\(emoji) Entreno completado · \(cleanTitle)"

        var subParts: [String] = ["\(max(workout.durationMin, 1)) min"]
        if workout.strainPct > 0 {
            subParts.append("Esfuerzo +\(workout.strainPct)%")
        }
        if workout.kcal > 0 {
            subParts.append("\(workout.kcal) kcal")
        }
        if workout.avgHrBpm > 40 {
            subParts.append("\(workout.avgHrBpm) lpm")
        } else if let sets = workout.totalSets, sets > 0 {
            subParts.append("\(sets) series")
        }
        let subtitle = subParts.joined(separator: " · ")

        let cleanName = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let lead = cleanName.isEmpty ? "Buen trabajo: " : "\(cleanName), buen trabajo: "

        var statusPieces: [String] = []
        if let dStrain = dailyStrainPct, dStrain > 0 {
            statusPieces.append("esfuerzo diario \(dStrain)%")
        }
        if let energy = energyRemainingPct, energy > 0 {
            statusPieces.append("batería restante \(energy)%")
        } else if let rec = recoveryPct, rec > 0 {
            statusPieces.append("recuperación de hoy \(rec)%")
        }
        let contextClause = statusPieces.isEmpty ? "" : "\(statusPieces.joined(separator: " y ")). "

        let advice: String
        if hourOfDay >= 20 {
            advice = "Como terminas tarde, cena ligero e hidrátate para proteger tu VFC y sueño profundo esta noche."
        } else if let energy = energyRemainingPct, energy > 0, energy <= 25 {
            advice = "Tu batería quedó baja (\(energy)%): prioriza recuperación suave, agua y buen descanso el resto del día."
        } else if isStrength {
            if workout.strainPct >= 35 {
                advice = "Gran carga muscular: repón 30–40 g de proteína, hidratos y agua para maximizar la recuperación."
            } else {
                advice = "Prioriza 30–40 g de proteína e hidratación ahora para consolidar las ganancias musculares."
            }
        } else if workout.strainPct >= 40 || workout.avgHrBpm >= 152 {
            advice = "Sesión exigente: recarga electrolitos e hidratos en la próxima hora. Toca para ver zonas y carga."
        } else {
            advice = "Buen estímulo cardiovascular. Toca para revisar tus zonas de FC, carga e impacto en tu energía."
        }

        return (title: title, subtitle: subtitle, body: "\(lead)\(contextClause)\(advice)")
    }

    /// Fires an instant time-sensitive notification when a workout (e.g. Fuerza funcional) starts on Apple Watch,
    /// routing directly to the Live Exercise VBT screen when tapped.
    func deliverWorkoutStartedNotification(
        title: String,
        isFunctionalStrength: Bool,
        userName: String
    ) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let allowed = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
            || settings.authorizationStatus == .ephemeral
        guard allowed else { return }

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = cleanTitle.isEmpty ? (isFunctionalStrength ? "Fuerza funcional" : "Entrenamiento") : cleanTitle
        let cleanName = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let lead = cleanName.isEmpty ? "" : "\(cleanName), "

        let content = UNMutableNotificationContent()
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.title = "🏋️ Entreno iniciado · \(label)"
        content.subtitle = "Actividad en directo lista (Sensores en vivo)"
        content.body = "\(lead)tu sesión de \(label) ha comenzado. Toca para abrir métricas en vivo, gráfico de fases, reps y descanso inteligente."
        content.userInfo = [
            "route": "liveworkout"
        ]

        let req = UNNotificationRequest(
            identifier: "com.improving.notif.workout.started.live",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 0.4, repeats: false)
        )
        try? await center.add(req)
    }

    /// Fires a personalized local notification right after a finished workout syncs from Apple Watch, HealthKit, or WHOOP.
    func deliverWorkoutFinishedNotification(
        workout: EffortEventItem,
        dateIso: String,
        userName: String,
        recoveryPct: Int?,
        energyRemainingPct: Int?,
        dailyStrainPct: Int?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let allowed = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
            || settings.authorizationStatus == .ephemeral
        guard allowed else { return }

        let hour = calendar.component(.hour, from: now)
        let built = Self.buildWorkoutFinishedNotificationContent(
            workout: workout,
            userName: userName,
            recoveryPct: recoveryPct,
            energyRemainingPct: energyRemainingPct,
            dailyStrainPct: dailyStrainPct,
            hourOfDay: hour
        )

        let content = UNMutableNotificationContent()
        content.categoryIdentifier = workoutCategoryId
        content.sound = .default
        content.title = built.title
        content.subtitle = built.subtitle
        content.body = built.body
        content.userInfo = [
            "route": "workout:\(workout.id)",
            "workoutId": workout.id,
            "dateIso": dateIso
        ]

        let safeId = workout.id.replacingOccurrences(of: " ", with: "_")
        let reqId = "com.improving.notif.workout.\(safeId)"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1.0, repeats: false)
        let req = UNNotificationRequest(identifier: reqId, content: content, trigger: trigger)
        try? await center.add(req)
    }

    /// Processes a notification tap or interactive action directly on `@MainActor`, buffering the route
    /// for cold launches AND routing immediately when the store is already live.
    func handleNotificationResponsePayload(
        actionId: String,
        route: String?,
        workoutId: String?,
        napId: String?,
        dateIso: String?,
        targetStore: ImprovingStore? = nil
    ) {
        let store = targetStore ?? ImprovingStore.activeSharedStore ?? ImprovingStore.shared
        let isBiometricLocked = (targetStore == nil) && AppBiometricLockManager.shared.isLocked

        if actionId == napConfirmActionId || actionId == napDismissActionId,
           let napId, let dateIso {
            // Never mutate persisted biometric/nap records while the biometric lock wall is active
            guard !isBiometricLocked else {
                pendingLaunchRoute = (route: "sueno", dateIso: dateIso)
                return
            }
            if actionId == napConfirmActionId {
                store.confirmNapSession(id: napId, for: dateIso)
                store.persistState(immediate: true)
                pendingLaunchRoute = (route: "sueno", dateIso: dateIso)
                store.handleDeepLinkRoute("sueno", dateIso: dateIso)
            } else {
                store.dismissNapSession(id: napId, for: dateIso)
                store.persistState(immediate: true)
            }
            return
        }

        // Ignore explicit swipe-dismiss action
        if actionId == UNNotificationDismissActionIdentifier {
            return
        }

        let resolvedRoute: String
        if let r = route, !r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            resolvedRoute = r
        } else if let wid = workoutId, !wid.isEmpty {
            resolvedRoute = "workout:\(wid)"
        } else {
            resolvedRoute = "hoy"
        }

        pendingLaunchRoute = (route: resolvedRoute, dateIso: dateIso)
        if !isBiometricLocked {
            store.handleDeepLinkRoute(resolvedRoute, dateIso: dateIso)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        let actionId = response.actionIdentifier
        let route = info["route"] as? String
        let workoutId = info["workoutId"] as? String
        let napId = info["napId"] as? String
        let dateIso = info["dateIso"] as? String
        await MainActor.run {
            LocalNotificationManager.shared.handleNotificationResponsePayload(
                actionId: actionId,
                route: route,
                workoutId: workoutId,
                napId: napId,
                dateIso: dateIso
            )
        }
    }

    nonisolated static func computeSleepNotificationPlan(
        wakeHour: Int,
        wakeMinute: Int,
        sleepNeedMinutes: Int,
        leadMinutes: Int
    ) -> ComputedSleepNotificationPlan {
        let clampedNeed = min(max(sleepNeedMinutes, 300), 720)
        let clampedLead = min(max(leadMinutes, 0), 120)
        let wakeTotal = (((wakeHour * 60 + wakeMinute) % 1440) + 1440) % 1440
        let bedTotal = (((wakeTotal - clampedNeed) % 1440) + 1440) % 1440
        let notifyTotal = (((bedTotal - clampedLead) % 1440) + 1440) % 1440

        let bedH = bedTotal / 60
        let bedM = bedTotal % 60
        let notH = notifyTotal / 60
        let notM = notifyTotal % 60
        let wakeH = wakeTotal / 60
        let wakeM = wakeTotal % 60

        let needH = clampedNeed / 60
        let needM = clampedNeed % 60

        return ComputedSleepNotificationPlan(
            bedtimeHour: bedH,
            bedtimeMinute: bedM,
            bedtimeLabel: String(format: "%02d:%02d", bedH, bedM),
            notifyHour: notH,
            notifyMinute: notM,
            notifyLabel: String(format: "%02d:%02d", notH, notM),
            wakeLabel: String(format: "%02d:%02d", wakeH, wakeM),
            sleepNeedLabel: "\(needH) h \(String(format: "%02d", needM)) min"
        )
    }

    nonisolated static func buildRollingBedtimeSchedule(
        now: Date,
        calendar: Calendar = .current,
        plan: ComputedSleepNotificationPlan,
        sleepDebtMinutes: Int,
        strainPercent: Int,
        hasStrainData: Bool,
        userName: String,
        daysAhead: Int = 7,
        earlyTomorrowCalendarNote: String? = nil
    ) -> [ScheduledBedtimeEntry] {
        let cleanName = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let leadName = cleanName.isEmpty ? "" : "\(cleanName), "

        var detailPieces: [String] = []
        if sleepDebtMinutes > 0 {
            detailPieces.append("deuda +\(sleepDebtMinutes) min")
        }
        if hasStrainData && strainPercent > 0 {
            detailPieces.append("esfuerzo \(strainPercent)%")
        }
        let detailClause = detailPieces.isEmpty ? "" : " (\(detailPieces.joined(separator: ", ")))"
        let calendarSuffix = earlyTomorrowCalendarNote.flatMap {
            let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : " Mañana tienes \(trimmed) en tu calendario."
        } ?? ""

        let todayStart = calendar.startOfDay(for: now)
        let horizon = max(daysAhead, 1)
        var entries: [ScheduledBedtimeEntry] = []
        entries.reserveCapacity(horizon + 1)
        var didScheduleTonight = false

        for dayOffset in 0...horizon {
            guard let targetDay = calendar.date(byAdding: .day, value: dayOffset, to: todayStart) else { continue }
            var comps = calendar.dateComponents([.year, .month, .day], from: targetDay)
            comps.hour = plan.notifyHour
            comps.minute = plan.notifyMinute
            comps.second = 0
            guard let fireDate = calendar.date(from: comps), fireDate > now else { continue }

            let title = "🌙 Hora recomendada de dormir: \(plan.bedtimeLabel)"
            let isTonight = !didScheduleTonight && (dayOffset == 0 || (dayOffset == 1 && plan.notifyHour < 5))
            if isTonight {
                didScheduleTonight = true
                entries.append(ScheduledBedtimeEntry(
                    identifier: "com.improving.notif.sleep.bedtime.today",
                    fireDate: fireDate,
                    isPersonalizedTonight: true,
                    title: title,
                    body: "\(leadName)tu cuerpo necesita \(plan.sleepNeedLabel) esta noche\(detailClause) para despertar recuperado a las \(plan.wakeLabel).\(calendarSuffix)"
                ))
            } else {
                entries.append(ScheduledBedtimeEntry(
                    identifier: "com.improving.notif.sleep.bedtime.d\(dayOffset)",
                    fireDate: fireDate,
                    isPersonalizedTonight: false,
                    title: title,
                    body: "\(leadName)empieza a bajar estímulos para cumplir tu objetivo de sueño y despertar a las \(plan.wakeLabel)."
                ))
            }
        }
        return entries
    }

    nonisolated static func smartAlarmBody(userName: String, usesLiveHealthKit: Bool) -> String {
        let cleanName = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let leadName = cleanName.isEmpty ? "" : "\(cleanName), "
        if usesLiveHealthKit {
            return "\(leadName)es tu hora objetivo de despertar. Abre Improving para ver tu Recuperación y análisis de la noche."
        }
        return "\(leadName)es tu hora objetivo de despertar. Sincroniza tu noche con «Sync Improving» para ver tu Recuperación."
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let current = await center.notificationSettings()
        switch current.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    func syncAllSchedules(
        settings: SmartNotificationSettings,
        smartAlarmEnabled: Bool,
        todayJournalAlreadyLogged: Bool,
        sleepNeedMinutes: Int,
        sleepDebtMinutes: Int,
        strainPercent: Int,
        hasStrainData: Bool,
        userName: String,
        promptPermissionIfNeeded: Bool,
        usesLiveHealthKit: Bool = false,
        earlyTomorrowCalendarNote: String? = nil,
        helioSmartAlarmActive: Bool = false
    ) async -> String {
        // Serialize overlapping schedule updates so rapid Diario habit taps never cancel each other,
        // while preserving any pending iOS notification permission prompt!
        if isSyncingSchedules {
            let shouldPromptNext = promptPermissionIfNeeded
            let prevPending = pendingScheduleArgs
            pendingScheduleArgs = { [weak self] in
                guard let self else { return "" }
                _ = prevPending
                return await self.syncAllSchedules(
                    settings: settings,
                    smartAlarmEnabled: smartAlarmEnabled,
                    todayJournalAlreadyLogged: todayJournalAlreadyLogged,
                    sleepNeedMinutes: sleepNeedMinutes,
                    sleepDebtMinutes: sleepDebtMinutes,
                    strainPercent: strainPercent,
                    hasStrainData: hasStrainData,
                    userName: userName,
                    promptPermissionIfNeeded: shouldPromptNext,
                    usesLiveHealthKit: usesLiveHealthKit,
                    earlyTomorrowCalendarNote: earlyTomorrowCalendarNote,
                    helioSmartAlarmActive: helioSmartAlarmActive
                )
            }
            return "Actualizando avisos…"
        }
        isSyncingSchedules = true
        defer {
            isSyncingSchedules = false
            if let next = pendingScheduleArgs {
                pendingScheduleArgs = nil
                Task { @MainActor in _ = await next() }
            }
        }

        let center = UNUserNotificationCenter.current()
        var staleIds = managedIdentifiers
        let pendingReqs = await center.pendingNotificationRequests()
        for req in pendingReqs where req.identifier.hasPrefix(smartAlarmDayPrefix) {
            staleIds.append(req.identifier)
        }
        center.removePendingNotificationRequests(withIdentifiers: Array(Set(staleIds)))

        let anyEnabled = settings.journalReminderEnabled || settings.bedtimeReminderEnabled || smartAlarmEnabled
        guard anyEnabled else {
            return "Avisos automáticos desactivados"
        }

        let allowed: Bool
        if promptPermissionIfNeeded {
            allowed = await requestAuthorizationIfNeeded()
        } else {
            let st = await authorizationStatus()
            allowed = (st == .authorized || st == .provisional || st == .ephemeral)
        }

        guard allowed else {
            let st = await authorizationStatus()
            if st == .denied {
                return "Permiso denegado · Actívalo en Ajustes de iOS → Notificaciones → Improving"
            }
            return "Pulsa un aviso o «Probar notificación» para autorizar notificaciones en iOS"
        }

        let cleanName = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let leadName = cleanName.isEmpty ? "" : "\(cleanName), "
        var activeParts: [String] = []
        var scheduleErrors = 0
        let cal = Calendar.current
        let now = Date()

        // 1. Nightly Diario Reminder (skips tonight automatically if today's Diario already has entries!)
        if settings.journalReminderEnabled {
            let startOffset = todayJournalAlreadyLogged ? 1 : 0
            for dayOffset in startOffset...7 {
                guard let targetDay = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: now)) else { continue }
                var comps = cal.dateComponents([.year, .month, .day], from: targetDay)
                comps.hour = min(max(settings.journalReminderHour, 0), 23)
                comps.minute = min(max(settings.journalReminderMinute, 0), 59)
                comps.second = 0

                if let scheduledDate = cal.date(from: comps), scheduledDate <= now {
                    continue
                }

                let content = UNMutableNotificationContent()
                content.title = "📓 Completa tu Diario de hoy"
                content.body = "\(leadName)marca tus hábitos y añade una nota rápida antes de dormir para que tu Coach IA analice tu VFC y descanso de mañana."
                content.sound = .default
                content.userInfo = ["route": "diario"]

                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let req = UNNotificationRequest(
                    identifier: "\(journalDayPrefix)\(dayOffset)",
                    content: content,
                    trigger: trigger
                )
                do { try await center.add(req) } catch { scheduleErrors += 1 }
            }
            let hhmm = String(format: "%02d:%02d", settings.journalReminderHour, settings.journalReminderMinute)
            activeParts.append(todayJournalAlreadyLogged ? "Diario \(hhmm) (hoy ✓)" : "Diario \(hhmm)")
        }

        // 2. Smart Bedtime Notifications:
        //    - Personalized one-shot for TONIGHT with exact real Sleep Debt + today's Strain
        //    - PLUS rolling 7-day generic future-night reminders so bedtime alerts NEVER stop firing after tonight!
        let plan = Self.computeSleepNotificationPlan(
            wakeHour: settings.smartAlarmHour,
            wakeMinute: settings.smartAlarmMinute,
            sleepNeedMinutes: sleepNeedMinutes,
            leadMinutes: settings.bedtimeLeadMinutes
        )

        if settings.bedtimeReminderEnabled {
            let entries = Self.buildRollingBedtimeSchedule(
                now: now,
                calendar: cal,
                plan: plan,
                sleepDebtMinutes: sleepDebtMinutes,
                strainPercent: strainPercent,
                hasStrainData: hasStrainData,
                userName: userName,
                daysAhead: 7,
                earlyTomorrowCalendarNote: earlyTomorrowCalendarNote
            )
            for entry in entries {
                let content = UNMutableNotificationContent()
                content.title = entry.title
                content.body = entry.body
                content.sound = .default
                content.userInfo = ["route": "sleep"]
                let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: entry.fireDate)
                let req = UNNotificationRequest(
                    identifier: entry.identifier,
                    content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                )
                do { try await center.add(req) } catch { scheduleErrors += 1 }
            }
            activeParts.append("Dormir \(plan.notifyLabel) → \(plan.bedtimeLabel)")
        }

        // 3. Rolling 7-day Weekday-Aware Time-Sensitive Wake-Up Backup (24s custom chime crescendo on iPhone!)
        //    Cancelled automatically for today if Apple Watch already woke the user earlier in light sleep.
        if smartAlarmEnabled {
            let winMin = settings.smartAlarmMode == .exactTime ? 0 : min(max(settings.smartAlarmWindowMinutes, 0), 30)
            let winStartTotal = (((settings.smartAlarmHour * 60 + settings.smartAlarmMinute - winMin) % 1440) + 1440) % 1440
            let winStartLabel = String(format: "%02d:%02d", winStartTotal / 60, winStartTotal % 60)
            let allowedWeekdays = Set(settings.smartAlarmWeekdays.filter { (1...7).contains($0) })
            let todayStart = cal.startOfDay(for: now)

            let alarmSound: UNNotificationSound = settings.smartAlarmBackupSoundEnabled
                ? UNNotificationSound(named: UNNotificationSoundName("smart_wake_chime.wav"))
                : .default

            for dayOffset in 0...7 {
                guard let targetDay = cal.date(byAdding: .day, value: dayOffset, to: todayStart) else { continue }
                if !allowedWeekdays.isEmpty {
                    let wd = cal.component(.weekday, from: targetDay)
                    if !allowedWeekdays.contains(wd) { continue }
                }
                var comps = cal.dateComponents([.year, .month, .day], from: targetDay)
                comps.hour = min(max(settings.smartAlarmHour, 0), 23)
                comps.minute = min(max(settings.smartAlarmMinute, 0), 59)
                comps.second = 0

                guard let fireDate = cal.date(from: comps), fireDate > now else { continue }

                let content = UNMutableNotificationContent()
                content.title = helioSmartAlarmActive
                    ? "⏰ Hora límite de despertar · Helio Strap (\(plan.wakeLabel))"
                    : "⏰ Buenos días · Despertar Improving (\(plan.wakeLabel))"
                content.subtitle = winMin > 0
                    ? "Ventana \(winStartLabel)–\(plan.wakeLabel) · \(settings.smartAlarmMode.title)"
                    : "Objetivo de sueño \(plan.sleepNeedLabel)"
                content.body = helioSmartAlarmActive
                    ? "Respaldo de alarma inteligente (\(plan.wakeLabel)). Toca para abrir Improving y ver tu recuperación."
                    : Self.smartAlarmBody(userName: userName, usesLiveHealthKit: usesLiveHealthKit)
                content.sound = alarmSound
                content.interruptionLevel = .timeSensitive
                content.userInfo = ["route": "sleep"]

                let isoStr = String(
                    format: "%04d-%02d-%02d",
                    comps.year ?? 2026,
                    comps.month ?? 1,
                    comps.day ?? 1
                )
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let req = UNNotificationRequest(
                    identifier: "\(smartAlarmDayPrefix)\(isoStr)",
                    content: content,
                    trigger: trigger
                )
                do { try await center.add(req) } catch { scheduleErrors += 1 }
            }
            activeParts.append(winMin > 0 ? "Alarma \(winStartLabel)–\(plan.wakeLabel)" : "Alarma \(plan.wakeLabel)")
        }

        if scheduleErrors > 0 {
            return "⚠ Activos con \(scheduleErrors) aviso(s) pendientes · " + activeParts.joined(separator: " · ")
        }
        return "✓ Activos: " + activeParts.joined(separator: " · ")
    }

    func sendTestNotification(userName: String) async -> String {
        let allowed = await requestAuthorizationIfNeeded()
        guard allowed else {
            return "Activa el permiso en Ajustes de iOS → Notificaciones → Improving"
        }
        let cleanName = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let content = UNMutableNotificationContent()
        content.title = "✓ Notificaciones de Improving activas"
        content.body = cleanName.isEmpty
            ? "Tus recordatorios de Diario, hora óptima de dormir y despertar funcionan correctamente."
            : "\(cleanName), tus avisos inteligentes de Diario, sueño y despertar están listos."
        content.sound = .default
        content.userInfo = ["route": "hoy"]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        let req = UNNotificationRequest(identifier: testId, content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(req)
            return "✓ Enviada · Llegará en 3 s (también con la app abierta)"
        } catch {
            return "Error al programar notificación: \(error.localizedDescription)"
        }
    }

    /// Fires an immediate Time-Sensitive Smart Alarm alert triggered by live Amazfit Helio Strap BLE HR.
    /// iOS forwards this notification over ANCS straight to the Helio Strap motor when Improving is enabled in Zepp → Alertas de apps!
    func deliverHelioSmartAlarmNow(
        reason: WatchSmartAlarmTriggerReason,
        wakeHrBpm: Int?,
        targetTimeText: String,
        pulseCount: Int = 2,
        useCustomChime: Bool = true,
        targetDateIso: String? = nil
    ) async {
        let center = UNUserNotificationCenter.current()
        // Cancel ONLY today's rolling iPhone fail-safe backup (preserving tomorrow's rolling weekday alarms!)
        cancelSmartAlarmBackupForToday(dateIso: targetDateIso)
        let settings = await center.notificationSettings()
        let allowed = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
            || settings.authorizationStatus == .ephemeral
        guard allowed else { return }

        let reasonText: String = {
            switch reason {
            case .lightSleepMotionAndHr, .lightSleepMotion:
                return "Fase de sueño ligero detectada por Helio Strap"
            case .sleepGoalReached:
                return "Objetivo de sueño completado (Helio Strap)"
            case .hardDeadline, .exactTime, .sessionExpiringFailSafe:
                return "Hora límite de despertar (\(targetTimeText))"
            case .snoozeComplete:
                return "Fin de posponer (\(targetTimeText))"
            }
        }()
        let hrPart = wakeHrBpm.map { " · FC \($0) ppm" } ?? ""
        let clampedPulses = min(max(pulseCount, 1), 3)
        let alertSound: UNNotificationSound = useCustomChime
            ? UNNotificationSound(named: UNNotificationSoundName("smart_wake_chime.wav"))
            : .default

        for pulseIdx in 0..<clampedPulses {
            let content = UNMutableNotificationContent()
            content.title = pulseIdx == 0 ? "⏰ Despertar óptimo · Helio Strap" : "⏰ Buenos días · Improving"
            content.body = pulseIdx == 0
                ? "\(reasonText)\(hrPart). Toca para ver tu recuperación."
                : "Pulso \(pulseIdx + 1) de despertar (\(targetTimeText))\(hrPart)."
            content.sound = alertSound
            content.interruptionLevel = .timeSensitive
            content.userInfo = ["route": "sleep"]

            let delay: TimeInterval = pulseIdx == 0 ? 1.0 : TimeInterval(pulseIdx * 15)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            let req = UNNotificationRequest(
                identifier: "com.improving.notif.helio.smartalarm.\(pulseIdx)",
                content: content,
                trigger: trigger
            )
            try? await center.add(req)
        }
    }

    /// Delivers a gentle evening circadian DLMO reminder over iOS ANCS to Amazfit Helio Strap.
    func deliverHelioDlmoReminderNow(dlmoLabel: String) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let allowed = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
            || settings.authorizationStatus == .ephemeral
        guard allowed else { return }
        let content = UNMutableNotificationContent()
        content.title = "🌙 Ventana de melatonina (\(dlmoLabel))"
        content.body = "Empieza a bajar luces y pantallas para proteger tu sueño profundo de esta noche."
        content.sound = .default
        content.userInfo = ["route": "sleep"]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1.0, repeats: false)
        let req = UNNotificationRequest(
            identifier: "com.improving.notif.helio.dlmo",
            content: content,
            trigger: trigger
        )
        try? await center.add(req)
    }

    /// Sends a 2-second test alert so the user can verify wrist vibration on Amazfit Helio Strap via Zepp ANCS.
    func deliverHelioVibrationTestNotification() async -> String {
        let allowed = await requestAuthorizationIfNeeded()
        guard allowed else {
            return "Activa notificaciones en Ajustes de iOS → Improving para que vibre en la Helio."
        }
        let content = UNMutableNotificationContent()
        content.title = "📳 Prueba de alarma · Helio Strap"
        content.body = "Si tu Helio vibró en la muñeca, la alarma inteligente por sueño ligero está lista."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.userInfo = ["route": "sleep"]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2.0, repeats: false)
        let req = UNNotificationRequest(identifier: "com.improving.notif.helio.alarm.test", content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(req)
            return "✓ Prueba enviada · llegará en 2 s (comprueba si vibra tu Helio)"
        } catch {
            return "Error al enviar prueba: \(error.localizedDescription)"
        }
    }

    /// Legacy single-ID cleanup helper. Rolling 7-day weekday-aware Helio fail-safe wake alarms are now
    /// unified inside `syncAllSchedules(..., helioSmartAlarmActive:)` so they respect configured weekdays,
    /// avoid duplicate alarms with the iPhone backup, and survive today's single-day cancellation cleanly.
    func scheduleHelioFailSafeDeadlineAlarm(
        hour: Int,
        minute: Int,
        enabled: Bool,
        useCustomChime: Bool = true
    ) async {
        _ = (hour, minute, enabled, useCustomChime)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["com.improving.notif.helio.failsafe"])
    }
}
