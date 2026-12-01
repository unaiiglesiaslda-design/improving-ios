import SwiftUI
import WatchKit

/// Apple Watch Smart Alarm hub:
/// - Displays live armed / monitoring / ringing / post-wake states clearly on OLED.
/// - Lets user arm `WKExtendedRuntimeSession` with 1 tap before sleep, or adjust hour/window/mode right on the wrist.
struct WatchSmartAlarmView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var alarmManager: WatchSmartAlarmManager
    @State private var showQuickEditor = false

    private var activeConfig: WatchSmartAlarmConfig {
        store.snapshot?.smartAlarm ?? WatchSmartAlarmConfig(enabled: false)
    }

    private var isArmedForCurrentConfig: Bool {
        alarmManager.armedState.isCurrentlyValid(for: activeConfig)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Label("ALARMA", systemImage: "alarm.waves.left.and.right")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundColor(WatchPalette.sleepIndigo)
                    Spacer()
                    Button {
                        showQuickEditor = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(WatchPalette.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 4)

                switch alarmManager.phase {
                case .completedSummary(let record):
                    wakeSummaryCard(record)

                case .monitoring(_, let target):
                    monitoringCard(target: target)

                default:
                    mainAlarmCard
                }

                if let msg = alarmManager.statusMessage {
                    Text(msg)
                        .font(.system(size: 10, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 4)
                }

                if let last = alarmManager.armedState.lastWakeRecord,
                   case .idle = alarmManager.phase {
                    lastWakeMiniCard(last)
                }
            }
            .padding(.horizontal, 4)
        }
        .containerBackground(WatchPalette.sleepIndigo.opacity(0.16).gradient, for: .tabView)
        .sheet(isPresented: $showQuickEditor) {
            WatchSmartAlarmEditorSheet(initialConfig: activeConfig) { updated in
                store.updateSmartAlarmConfig(updated)
                if updated.enabled {
                    let rhr = store.snapshot?.restingHrForZones ?? store.snapshot?.restingHrBpm ?? 55.0
                    _ = alarmManager.arm(config: updated, baselineRhr: rhr)
                } else {
                    alarmManager.disarm()
                }
            }
        }
    }

    private var mainAlarmCard: some View {
        let cfg = activeConfig
        let armed = isArmedForCurrentConfig
        return VStack(spacing: 8) {
            // Hero time + window badge
            VStack(spacing: 3) {
                Text(cfg.targetTimeText)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)

                HStack(spacing: 4) {
                    Image(systemName: cfg.mode.sfSymbol)
                        .font(.system(size: 10))
                    Text(cfg.effectiveWindowMinutes > 0 ? "Ventana \(cfg.windowRangeText)" : "Hora exacta")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundColor(WatchPalette.sleepIndigo)

                Text("\(cfg.mode.title) · \(cfg.hapticProfile.shortTitle)")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundColor(WatchPalette.textMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14).fill(WatchPalette.cardSurface))

            // Primary Arm / Disarm control
            if armed, let target = alarmManager.armedState.targetWakeDate {
                VStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundColor(WatchPalette.recoveryGreen)
                        Text("Armada en Watch")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundColor(WatchPalette.recoveryGreen)
                    }
                    Text(countdownText(to: alarmManager.armedState.windowStartDate ?? target))
                        .font(.system(size: 10, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .monospacedDigit()

                    Button(role: .destructive) {
                        alarmManager.disarm()
                    } label: {
                        Text("Desarmar")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(WatchPalette.recoveryRed)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.recoveryGreen.opacity(0.12)))
            } else {
                Button {
                    var toArm = cfg
                    toArm.enabled = true
                    if !cfg.enabled {
                        store.updateSmartAlarmConfig(toArm)
                    }
                    let rhr = store.snapshot?.restingHrForZones ?? store.snapshot?.restingHrBpm ?? 55.0
                    _ = alarmManager.arm(config: toArm, baselineRhr: rhr)
                } label: {
                    Label(cfg.enabled ? "Armar para dormir" : "Activar y armar", systemImage: "moon.zzz.fill")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(WatchPalette.sleepIndigo)

                Text("1 toque antes de dormir o automatízalo con Atajos → Descanso.")
                    .font(.system(size: 9.5, design: .rounded))
                    .foregroundColor(WatchPalette.textMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func monitoringCard(target: Date) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(WatchPalette.energyTeal)
                    .frame(width: 7, height: 7)
                Text("Buscando fase ligera")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundColor(WatchPalette.energyTeal)
            }

            Text("Límite \(Self.hhmm(target))")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()

            ProgressView(value: min(max(alarmManager.liveLightSleepScore, 0.04), 1.0))
                .tint(WatchPalette.energyTeal)

            HStack {
                Text("Índice ligero \(Int((alarmManager.liveLightSleepScore * 100).rounded()))%")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
                Spacer()
                if let bpm = alarmManager.liveHrBpm {
                    Label("\(bpm)", systemImage: "heart.fill")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.recoveryRed)
                }
            }

            Button(role: .destructive) {
                alarmManager.disarm()
            } label: {
                Text("Cancelar ventana")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(WatchPalette.cardSurface))
    }

    private func wakeSummaryCard(_ record: WatchSmartAlarmWakeRecord) -> some View {
        VStack(spacing: 7) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 24))
                .foregroundColor(WatchPalette.strainAmber)

            Text("¡Buenos días!")
                .font(.system(size: 14, weight: .bold, design: .rounded))

            Text(Self.hhmm(record.actualWakeDate))
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .monospacedDigit()

            Text(record.reason.label)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundColor(WatchPalette.recoveryGreen)
                .multilineTextAlignment(.center)

            if record.minutesBeforeDeadline > 0 {
                Text("\(record.minutesBeforeDeadline) min antes de tu límite")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
            }

            Button("Listo") {
                alarmManager.acknowledgeWakeSummary()
            }
            .buttonStyle(.borderedProminent)
            .tint(WatchPalette.recoveryGreen)
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(WatchPalette.cardSurface))
    }

    private func lastWakeMiniCard(_ record: WatchSmartAlarmWakeRecord) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Último despertar")
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundColor(WatchPalette.textMuted)
                Text("\(Self.hhmm(record.actualWakeDate)) · \(record.reason.label)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(WatchPalette.cardSurface))
    }

    private func countdownText(to date: Date) -> String {
        let sec = max(Int(date.timeIntervalSinceNow), 0)
        let h = sec / 3600
        let m = (sec % 3600) / 60
        if h > 0 { return "Ventana abre en \(h)h \(String(format: "%02d", m))m" }
        return "Ventana abre en \(max(m, 1)) min"
    }

    private static func hhmm(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

/// Full-screen high-contrast wake takeover presented whenever `WatchSmartAlarmManager.isRinging` is true.
struct WatchSmartAlarmRingingView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var alarmManager: WatchSmartAlarmManager

    private var reasonText: String {
        if case .ringing(let reason, _) = alarmManager.phase {
            return reason.label
        }
        return "Momento óptimo detectado"
    }

    private var snoozeMinutes: Int {
        store.snapshot?.smartAlarm?.snoozeMinutes ?? 5
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "sun.horizon.fill")
                .font(.system(size: 28))
                .foregroundColor(WatchPalette.strainAmber)

            Text(Date(), style: .time)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)

            Text(reasonText)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundColor(WatchPalette.energyTeal)
                .multilineTextAlignment(.center)

            Button {
                alarmManager.dismissRingingAlarm()
            } label: {
                Label("Despertar", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(WatchPalette.recoveryGreen)

            if snoozeMinutes > 0 {
                Button {
                    alarmManager.snoozeRingingAlarm()
                } label: {
                    Text("Posponer +\(snoozeMinutes) min")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(WatchPalette.strainAmber)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WatchPalette.strainAmber.opacity(0.22).gradient, ignoresSafeAreaEdges: .all)
    }
}

/// Compact watchOS quick editor for wake time, light-sleep window, and mode (syncs straight back to iPhone).
private struct WatchSmartAlarmEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var hour: Int
    @State private var minute: Int
    @State private var windowMinutes: Int
    @State private var mode: WatchSmartAlarmMode
    @State private var hapticProfile: WatchSmartAlarmHapticProfile
    @State private var enabled: Bool
    private let baseConfig: WatchSmartAlarmConfig
    let onSave: (WatchSmartAlarmConfig) -> Void

    init(initialConfig: WatchSmartAlarmConfig, onSave: @escaping (WatchSmartAlarmConfig) -> Void) {
        self.baseConfig = initialConfig
        self._hour = State(initialValue: initialConfig.targetHour)
        self._minute = State(initialValue: initialConfig.targetMinute)
        self._windowMinutes = State(initialValue: initialConfig.windowMinutes)
        self._mode = State(initialValue: initialConfig.mode)
        self._hapticProfile = State(initialValue: initialConfig.hapticProfile)
        self._enabled = State(initialValue: initialConfig.enabled)
        self.onSave = onSave
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Toggle("Alarma activa", isOn: $enabled)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))

                // Hour & 5-minute quick steppers
                VStack(spacing: 4) {
                    Text(String(format: "%02d:%02d", hour, minute))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()

                    HStack(spacing: 6) {
                        Button("-15m") { shiftMinutes(-15) }
                        Button("-5m") { shiftMinutes(-5) }
                        Button("+5m") { shiftMinutes(5) }
                        Button("+15m") { shiftMinutes(15) }
                    }
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .buttonStyle(.bordered)
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.cardSurface))

                // Mode picker
                Picker("Modo", selection: $mode) {
                    ForEach(WatchSmartAlarmMode.allCases, id: \.self) { m in
                        Text(m.title).tag(m)
                    }
                }

                // Window picker (watchOS <= 30 min)
                if mode != .exactTime {
                    Picker("Ventana", selection: $windowMinutes) {
                        Text("10 min").tag(10)
                        Text("15 min").tag(15)
                        Text("20 min").tag(20)
                        Text("30 min").tag(30)
                    }
                }

                Picker("Vibración", selection: $hapticProfile) {
                    ForEach(WatchSmartAlarmHapticProfile.allCases, id: \.self) { p in
                        Text(p.title).tag(p)
                    }
                }

                Button("Guardar y armar") {
                    var updated = baseConfig
                    updated.enabled = enabled
                    updated.targetHour = hour
                    updated.targetMinute = minute
                    updated.windowMinutes = mode == .exactTime ? 0 : windowMinutes
                    updated.mode = mode
                    updated.hapticProfile = hapticProfile
                    onSave(updated)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(WatchPalette.sleepIndigo)
            }
            .padding(.horizontal, 4)
        }
    }

    private func shiftMinutes(_ delta: Int) {
        let cur = hour * 60 + minute
        let next = (((cur + delta) % 1440) + 1440) % 1440
        hour = next / 60
        minute = next % 60
        WKInterfaceDevice.current().play(.click)
    }
}
