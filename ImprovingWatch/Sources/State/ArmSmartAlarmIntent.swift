import AppIntents
import Foundation

/// Native watchOS AppIntent so users can automate arming Improving's Smart Alarm AND marking
/// exact Lights Out bedtime every night via Apple Shortcuts ("Cuando empiece Descanso -> Armar Alarma Inteligente").
@available(watchOS 10.0, *)
struct ArmSmartAlarmIntent: AppIntent {
    static var title: LocalizedStringResource = "Armar Alarma Inteligente"
    static var description = IntentDescription("Registra la hora de acostarte y arma la alarma inteligente de sueño ligero en tu Apple Watch.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = WatchSmartAlarmManager.shared.armFromSavedConfig(markLightsOut: true)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

/// Native watchOS AppIntent dedicated to marking "Lights Out / Getting into Bed" (with or without alarm)
/// so Improving calculates exact Time to Fall Asleep tomorrow morning.
@available(watchOS 10.0, *)
struct StartLightsOutSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Apagar luces y dormir"
    static var description = IntentDescription("Registra exactamente cuándo te acuestas para medir cuánto tardas en dormirte y arma tu alarma si está activa.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = WatchSmartAlarmManager.shared.beginLightsOutSleep(armAlarmIfEnabled: true)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@available(watchOS 10.0, *)
struct ImprovingWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ArmSmartAlarmIntent(),
            phrases: [
                "Armar alarma en \(.applicationName)",
                "Activar alarma inteligente en \(.applicationName)"
            ],
            shortTitle: "Armar Alarma",
            systemImageName: "alarm.waves.left.and.right"
        )
        AppShortcut(
            intent: StartLightsOutSleepIntent(),
            phrases: [
                "Apagar luces en \(.applicationName)",
                "Comenzar a dormir en \(.applicationName)"
            ],
            shortTitle: "Apagar Luces",
            systemImageName: "moon.zzz.fill"
        )
    }
}
