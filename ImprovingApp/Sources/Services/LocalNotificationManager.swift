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
    private var isSyncingSchedules = false
    private var pendingScheduleArgs: (() async -> String)? = nil

    private var managedIdentifiers: [String] {
        var ids = [bedtimeTodayId, bedtimeId, smartAlarmId, "com.improving.notif.journal.daily"]
        for i in 0...7 {
            ids.append("\(journalDayPrefix)\(i)")
            ids.append("\(bedtimeDayPrefix)\(i)")
            ids.append("\(smartAlarmDayPrefix)\(i)")
        }
        return ids
    }

    /// Cancels today's iPhone backup wake notification cleanly when Apple Watch already woke the user
    /// earlier inside the light-sleep window (preserves tomorrow's rolling d1...d7 backups!).
    func cancelSmartAlarmBackupForToday() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["\(smartAlarmDayPrefix)0", smartAlarmId])
        center.removeDeliveredNotifications(withIdentifiers: ["\(smartAlarmDayPrefix)0", smartAlarmId])
    }

    func registerDelegate() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let confirmAction = UNNotificationAction(
            identifier: napConfirmActionId,
            title: "Confirmar siesta",
            options: []
        )
        let dismissAction = UNNotificationAction(
            identifier: napDismissActionId,
            title: "No era siesta",
            options: [.destructive]
        )
        let napCategory = UNNotificationCategory(
            identifier: napCategoryId,
            actions: [confirmAction, dismissAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([napCategory])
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
        if actionId == "com.improving.action.nap.confirm" || actionId == "com.improving.action.nap.dismiss",
           let napId = info["napId"] as? String,
           let dateIso = info["dateIso"] as? String {
            let decision = (actionId == "com.improving.action.nap.confirm") ? "confirm" : "dismiss"
            await MainActor.run {
                NotificationCenter.default.post(
                    name: .improvingNapActionRequested,
                    object: nil,
                    userInfo: [
                        "napId": napId,
                        "dateIso": dateIso,
                        "decision": decision
                    ]
                )
            }
            return
        }
        let route = (info["route"] as? String) ?? "hoy"
        await MainActor.run {
            NotificationCenter.default.post(
                name: .improvingDeepLinkRequested,
                object: nil,
                userInfo: ["route": route]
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
        daysAhead: Int = 7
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

        let todayStart = calendar.startOfDay(for: now)
        let horizon = max(daysAhead, 1)
        var entries: [ScheduledBedtimeEntry] = []
        entries.reserveCapacity(horizon + 1)

        for dayOffset in 0...horizon {
            guard let targetDay = calendar.date(byAdding: .day, value: dayOffset, to: todayStart) else { continue }
            var comps = calendar.dateComponents([.year, .month, .day], from: targetDay)
            comps.hour = plan.notifyHour
            comps.minute = plan.notifyMinute
            comps.second = 0
            guard let fireDate = calendar.date(from: comps), fireDate > now else { continue }

            let title = "🌙 Hora recomendada de dormir: \(plan.bedtimeLabel)"
            if dayOffset == 0 {
                entries.append(ScheduledBedtimeEntry(
                    identifier: "com.improving.notif.sleep.bedtime.today",
                    fireDate: fireDate,
                    isPersonalizedTonight: true,
                    title: title,
                    body: "\(leadName)tu cuerpo necesita \(plan.sleepNeedLabel) esta noche\(detailClause) para despertar recuperado a las \(plan.wakeLabel)."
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
        usesLiveHealthKit: Bool = false
    ) async -> String {
        // Serialize overlapping schedule updates so rapid Diario habit taps never cancel each other!
        if isSyncingSchedules {
            pendingScheduleArgs = { [weak self] in
                guard let self else { return "" }
                return await self.syncAllSchedules(
                    settings: settings,
                    smartAlarmEnabled: smartAlarmEnabled,
                    todayJournalAlreadyLogged: todayJournalAlreadyLogged,
                    sleepNeedMinutes: sleepNeedMinutes,
                    sleepDebtMinutes: sleepDebtMinutes,
                    strainPercent: strainPercent,
                    hasStrainData: hasStrainData,
                    userName: userName,
                    promptPermissionIfNeeded: false,
                    usesLiveHealthKit: usesLiveHealthKit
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
        center.removePendingNotificationRequests(withIdentifiers: managedIdentifiers)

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
                daysAhead: 7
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
                content.title = "⏰ Buenos días · Despertar Improving (\(plan.wakeLabel))"
                content.subtitle = winMin > 0
                    ? "Ventana \(winStartLabel)–\(plan.wakeLabel) · \(settings.smartAlarmMode.title)"
                    : "Objetivo de sueño \(plan.sleepNeedLabel)"
                content.body = Self.smartAlarmBody(userName: userName, usesLiveHealthKit: usesLiveHealthKit)
                content.sound = alarmSound
                content.interruptionLevel = .timeSensitive
                content.userInfo = ["route": "sleep"]

                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let req = UNNotificationRequest(
                    identifier: "\(smartAlarmDayPrefix)\(dayOffset)",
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
}
