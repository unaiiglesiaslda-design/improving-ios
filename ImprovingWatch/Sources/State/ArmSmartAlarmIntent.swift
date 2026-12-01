import AppIntents
import Foundation

/// Native watchOS AppIntent so users can automate arming Improving's Smart Alarm every night via
/// Apple Shortcuts (e.g., "Cuando empiece Descanso -> Armar Alarma Inteligente") — zero friction, Bevel style.
@available(watchOS 10.0, *)
struct ArmSmartAlarmIntent: AppIntent {
    static var title: LocalizedStringResource = "Armar Alarma Inteligente"
    static var description = IntentDescription("Arma la alarma inteligente de sueño ligero en tu Apple Watch para tu próxima hora objetivo.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = WatchSmartAlarmManager.shared.armFromSavedConfig()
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
    }
}
