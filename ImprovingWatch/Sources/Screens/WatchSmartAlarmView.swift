import SwiftUI
import WatchKit

/// Apple Watch Sleep & Smart Alarm hub:
/// - Dedicated 1-tap "Apagar luces y dormir" button that stamps exact bedtime (`lightsOutDate`) for
///   tomorrow's Time to Fall Asleep calculation AND arms the Smart Alarm `WKExtendedRuntimeSession` if enabled.
/// - Direct full alarm configuration right on the wrist (Digital Crown hour/minute wheel, window, mode, haptics, snooze),
///   synced instantaneously back to iPhone.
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

    private var activeLightsOutDate: Date? {
        if alarmManager.armedState.hasActiveLightsOut(), let d = alarmManager.armedState.lightsOutDate {
            return d
        }
        if let ep = store.snapshot?.activeLightsOutEpoch {
            let d = Date(timeIntervalSince1970: ep)
            let age = Date().timeIntervalSince(d)
            if age >= -60 && age <= 14 * 3600 { return d }
        }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Label("DORMIR Y ALARMA", systemImage: "moon.zzz.fill")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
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
                    lightsOutCard
                    mainAlarmCard
                }

                if let msg = alarmManager.statusMessage {
                    Text(msg)
                        .font(.system(size: 9.5, design: .rounded))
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

    // MARK: - 1. Dedicated "Apagar luces y dormir" Bedtime / Sleep Latency Card

    private var lightsOutCard: some View {
        VStack(spacing: 6) {
            if let loDate = activeLightsOutDate {
                VStack(spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "moon.stars.fill")
                            .foregroundColor(WatchPalette.sleepIndigo)
                        Text("Luces apagadas · \(Self.hhmm(loDate))")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                    }
                    Text("Midiendo cuánto tardas en dormirte")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .multilineTextAlignment(.center)

                    HStack(spacing: 6) {
                        Button("Ahora") {
                            _ = alarmManager.beginLightsOutSleep(armAlarmIfEnabled: true)
                        }
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .buttonStyle(.bordered)
                        .tint(WatchPalette.sleepIndigo)

                        Button("Quitar") {
                            alarmManager.cancelLightsOut()
                        }
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .buttonStyle(.bordered)
                        .tint(WatchPalette.recoveryRed)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.sleepIndigo.opacity(0.18)))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(WatchPalette.sleepIndigo.opacity(0.45), lineWidth: 1))
            } else {
                Button {
                    _ = alarmManager.beginLightsOutSleep(armAlarmIfEnabled: true)
                } label: {
                    VStack(spacing: 2) {
                        Label("Apagar luces y dormir", systemImage: "moon.zzz.fill")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                        Text(activeConfig.enabled
                             ? "Mide latencia + arma \(activeConfig.windowRangeText)"
                             : "Marca hora exacta al acostarte")
                            .font(.system(size: 9, design: .rounded))
                            .foregroundColor(.white.opacity(0.82))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.borderedProminent)
                .tint(WatchPalette.sleepIndigo)
            }
        }
    }

    // MARK: - 2. Tappable Alarm Hero + Arm/Disarm + Direct Watch Configuration

    private var mainAlarmCard: some View {
        let cfg = activeConfig
        let armed = isArmedForCurrentConfig
        return VStack(spacing: 7) {
            // Tapping the alarm card directly opens the full Digital Crown editor on Watch!
            Button {
                showQuickEditor = true
            } label: {
                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        Text(cfg.enabled ? cfg.targetTimeText : "Off")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(cfg.enabled ? .white : WatchPalette.textMuted)
                        Image(systemName: "pencil.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(WatchPalette.sleepIndigo.opacity(0.9))
                    }

                    HStack(spacing: 4) {
                        Image(systemName: cfg.mode.sfSymbol)
                            .font(.system(size: 9.5))
                        Text(cfg.enabled
                             ? (cfg.effectiveWindowMinutes > 0 ? "Ventana \(cfg.windowRangeText)" : "Hora exacta")
                             : "Toca para configurar alarma")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundColor(cfg.enabled ? WatchPalette.energyTeal : WatchPalette.textSecondary)

                    if cfg.enabled {
                        Text("\(cfg.mode.title) · \(cfg.hapticProfile.shortTitle)")
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundColor(WatchPalette.textMuted)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 14).fill(WatchPalette.cardSurface))
            }
            .buttonStyle(.plain)

            // Armed Status / Arm Only / Configure buttons
            if armed, let target = alarmManager.armedState.targetWakeDate {
                VStack(spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundColor(WatchPalette.recoveryGreen)
                        Text("Alarma armada")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundColor(WatchPalette.recoveryGreen)
                    }
                    Text(countdownText(to: alarmManager.armedState.windowStartDate ?? target))
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .monospacedDigit()

                    Button(role: .destructive) {
                        alarmManager.disarm()
                    } label: {
                        Text("Desarmar alarma")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(WatchPalette.recoveryRed)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.recoveryGreen.opacity(0.12)))
            } else if cfg.enabled {
                Button {
                    let rhr = store.snapshot?.restingHrForZones ?? store.snapshot?.restingHrBpm ?? 55.0
                    _ = alarmManager.arm(config: cfg, baselineRhr: rhr)
                } label: {
                    Label("Solo armar alarma", systemImage: "alarm.waves.left.and.right")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(WatchPalette.energyTeal)
            }

            Button {
                showQuickEditor = true
            } label: {
                Label("Configurar hora y ventana", systemImage: "slider.horizontal.3")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(WatchPalette.textSecondary)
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

/// Full native watchOS alarm configurator with Digital Crown Hour/Minute wheel pickers,
/// light-sleep window, mode, vibration profile, and snooze — synced instantaneously back to iPhone!
private struct WatchSmartAlarmEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var hour: Int
    @State private var minute: Int
    @State private var windowMinutes: Int
    @State private var mode: WatchSmartAlarmMode
    @State private var hapticProfile: WatchSmartAlarmHapticProfile
    @State private var snoozeMinutes: Int
    @State private var enabled: Bool
    private let baseConfig: WatchSmartAlarmConfig
    let onSave: (WatchSmartAlarmConfig) -> Void

    init(initialConfig: WatchSmartAlarmConfig, onSave: @escaping (WatchSmartAlarmConfig) -> Void) {
        self.baseConfig = initialConfig
        self._hour = State(initialValue: initialConfig.targetHour)
        self._minute = State(initialValue: initialConfig.targetMinute)
        self._windowMinutes = State(initialValue: max(initialConfig.windowMinutes, initialConfig.mode == .exactTime ? 0 : 10))
        self._mode = State(initialValue: initialConfig.mode)
        self._hapticProfile = State(initialValue: initialConfig.hapticProfile)
        self._snoozeMinutes = State(initialValue: initialConfig.snoozeMinutes)
        self._enabled = State(initialValue: true)
        self.onSave = onSave
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Toggle("Alarma activa", isOn: $enabled)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))

                // Digital Crown Hour & Minute Wheel Pickers
                HStack(spacing: 4) {
                    Picker("Hora", selection: $hour) {
                        ForEach(0..<24, id: \.self) { h in
                            Text(String(format: "%02d", h))
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .tag(h)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 68)

                    Text(":")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)

                    Picker("Min", selection: $minute) {
                        ForEach(0..<60, id: \.self) { m in
                            Text(String(format: "%02d", m))
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .tag(m)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 68)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.cardSurface))

                Picker("Modo", selection: $mode) {
                    ForEach(WatchSmartAlarmMode.allCases, id: \.self) { m in
                        Text(m.title).tag(m)
                    }
                }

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

                Picker("Posponer", selection: $snoozeMinutes) {
                    Text("No").tag(0)
                    Text("5 min").tag(5)
                    Text("9 min").tag(9)
                }

                Button(enabled ? "Guardar y armar" : "Guardar desactivada") {
                    var updated = baseConfig
                    updated.enabled = enabled
                    updated.targetHour = hour
                    updated.targetMinute = minute
                    updated.windowMinutes = mode == .exactTime ? 0 : (windowMinutes == 0 ? 20 : windowMinutes)
                    updated.mode = mode
                    updated.hapticProfile = hapticProfile
                    updated.snoozeMinutes = snoozeMinutes
                    onSave(updated)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(WatchPalette.sleepIndigo)
            }
            .padding(.horizontal, 4)
        }
    }
}
