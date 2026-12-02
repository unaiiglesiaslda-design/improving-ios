import SwiftUI
import WatchKit

/// Bevel-style Apple Watch Smart Alarm modal (Photos 049..054) backed by real `WatchSmartAlarmManager`
/// (`WKExtendedRuntimeSession` + 10 Hz actigraphy + live HR + Lights Out sleep latency + bidirectional iPhone sync).
struct WatchSmartAlarmView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var alarmManager: WatchSmartAlarmManager

    @State private var showTimePicker = false
    @State private var showSettings = false

    private var activeConfig: WatchSmartAlarmConfig {
        store.snapshot?.smartAlarm ?? WatchSmartAlarmConfig(enabled: true, targetHour: 7, targetMinute: 30, windowMinutes: 30, mode: .lightSleep, hapticProfile: .gentleRamp)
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
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    switch alarmManager.phase {
                    case .completedSummary(let record):
                        wakeSummaryCard(record)

                    case .monitoring(_, let target):
                        monitoringCard(target: target)

                    default:
                        mainAlarmSetupView
                    }

                    if let msg = alarmManager.statusMessage {
                        Text(msg)
                            .font(.system(size: 10, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 10)
            }
            .navigationTitle("Alarma")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
            }
            .containerBackground(
                LinearGradient(
                    colors: [Color(red: 0.11, green: 0.12, blue: 0.18), Color(red: 0.05, green: 0.06, blue: 0.10)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                for: .navigation
            )
            .sheet(isPresented: $showTimePicker) {
                WatchAlarmTimePickerSheet(
                    initialHour: activeConfig.targetHour,
                    initialMinute: activeConfig.targetMinute
                ) { h, m in
                    var updated = activeConfig
                    updated.targetHour = h
                    updated.targetMinute = m
                    updated.enabled = true
                    applyConfigUpdate(updated, rearmIfArmed: true)
                }
            }
            .sheet(isPresented: $showSettings) {
                WatchAlarmSettingsSheet(initialConfig: activeConfig) { updated in
                    applyConfigUpdate(updated, rearmIfArmed: true)
                }
            }
        }
    }

    // MARK: - Main Setup Screen (Photo 049)

    private var mainAlarmSetupView: some View {
        let cfg = activeConfig
        let armed = isArmedForCurrentConfig
        let rangeDisplay: String = {
            if !cfg.enabled { return "Sin alarma" }
            if cfg.effectiveWindowMinutes > 0 {
                return "\(cfg.windowStartTimeText) - \(cfg.targetTimeText)"
            }
            return cfg.targetTimeText
        }()

        return VStack(spacing: 9) {
            Image(systemName: "sunrise")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white)
                .padding(.top, 2)

            Text("Establecer hora de despertarse")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                showTimePicker = true
            } label: {
                Text(rangeDisplay)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(cfg.enabled ? .white : WatchPalette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.28), lineWidth: 1))
            }
            .buttonStyle(.plain)

            if armed, let target = alarmManager.armedState.targetWakeDate {
                VStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundColor(WatchPalette.recoveryGreen)
                        Text("Alarma armada")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundColor(WatchPalette.recoveryGreen)
                    }
                    Text(countdownText(to: alarmManager.armedState.windowStartDate ?? target))
                        .font(.system(size: 10.5, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(WatchPalette.textSecondary)

                    Button(role: .destructive) {
                        alarmManager.disarm()
                        alarmManager.cancelLightsOut()
                    } label: {
                        Text("Detener")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WatchPalette.recoveryRed.opacity(0.85))
                }
                .padding(.top, 2)
            } else {
                Button {
                    if cfg.enabled {
                        if store.snapshot?.smartAlarm != nil {
                            _ = alarmManager.beginLightsOutSleep(armAlarmIfEnabled: true)
                        } else {
                            let now = Date()
                            let rhr = store.snapshot?.restingHrForZones ?? store.snapshot?.restingHrBpm ?? 55.0
                            store.updateSmartAlarmConfig(cfg)
                            store.reportLightsOutStarted(at: now)
                            _ = alarmManager.arm(config: cfg, baselineRhr: rhr, lightsOutOverride: now)
                        }
                    } else {
                        _ = alarmManager.beginLightsOutSleep(armAlarmIfEnabled: false)
                    }
                } label: {
                    Text(activeLightsOutDate != nil && !cfg.enabled ? "Luces apagadas ✓" : "Inicio")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Capsule().fill(Color.white.opacity(0.18)))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
    }

    private func applyConfigUpdate(_ updated: WatchSmartAlarmConfig, rearmIfArmed: Bool) {
        store.updateSmartAlarmConfig(updated)
        if !updated.enabled {
            alarmManager.disarm()
        } else if rearmIfArmed && alarmManager.isArmedOrMonitoring {
            let rhr = store.snapshot?.restingHrForZones ?? store.snapshot?.restingHrBpm ?? 55.0
            _ = alarmManager.arm(config: updated, baselineRhr: rhr)
        }
    }

    private func monitoringCard(target: Date) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                Circle().fill(WatchPalette.energyTeal).frame(width: 7, height: 7)
                Text("Buscando fase ligera")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundColor(WatchPalette.energyTeal)
            }
            Text("Límite \(Self.hhmm(target))")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
            ProgressView(value: min(max(alarmManager.liveLightSleepScore, 0.04), 1.0))
                .tint(WatchPalette.energyTeal)
            HStack {
                Text("Índice ligero \(Int((alarmManager.liveLightSleepScore * 100).rounded()))%")
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
                Spacer()
                if let bpm = alarmManager.liveHrBpm {
                    Label("\(bpm)", systemImage: "heart.fill")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.recoveryRed)
                }
            }
            Button(role: .destructive) {
                alarmManager.disarm()
            } label: {
                Text("Cancelar")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchPalette.cardSurface))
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
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchPalette.cardSurface))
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

// MARK: - Alarm Ringing Takeover View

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

// MARK: - Digital Crown Wake Time Picker Sheet

private struct WatchAlarmTimePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var hour: Int
    @State private var minute: Int
    let onSave: (Int, Int) -> Void

    init(initialHour: Int, initialMinute: Int, onSave: @escaping (Int, Int) -> Void) {
        self._hour = State(initialValue: initialHour)
        self._minute = State(initialValue: initialMinute)
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 10) {
            Text("Hora límite")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundColor(WatchPalette.textSecondary)

            HStack(spacing: 4) {
                Picker("Hora", selection: $hour) {
                    ForEach(0..<24, id: \.self) { h in
                        Text(String(format: "%02d", h))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .tag(h)
                    }
                }
                .pickerStyle(.wheel)
                .frame(height: 76)

                Text(":")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)

                Picker("Min", selection: $minute) {
                    ForEach(0..<60, id: \.self) { m in
                        Text(String(format: "%02d", m))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .tag(m)
                    }
                }
                .pickerStyle(.wheel)
                .frame(height: 76)
            }
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(WatchPalette.cardSurface))

            Button("Guardar") {
                onSave(hour, minute)
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(WatchPalette.sleepIndigo)
        }
        .padding(.horizontal, 6)
    }
}

// MARK: - Alarm Settings Sheet (... Button -> Photos 050..054)

private struct WatchAlarmSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var config: WatchSmartAlarmConfig
    let onChange: (WatchSmartAlarmConfig) -> Void

    init(initialConfig: WatchSmartAlarmConfig, onChange: @escaping (WatchSmartAlarmConfig) -> Void) {
        self._config = State(initialValue: initialConfig)
        self.onChange = onChange
    }

    private var modeFooterText: String {
        if !config.enabled {
            return "Sin alarma sonora ni háptica; solo registra cuándo apagas las luces."
        }
        switch config.mode {
        case .lightSleep:
            return "La alarma te despertará durante la fase más ligera de tu sueño entre \(config.windowStartTimeText) y \(config.targetTimeText)."
        case .exactTime:
            return "La alarma sonará exactamente a las \(config.targetTimeText)."
        case .sleepGoal:
            return "Te despertará al cumplir tu necesidad de sueño dentro de \(config.windowStartTimeText) - \(config.targetTimeText)."
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Section 1: Tipo de alarma (Photos 050..051)
                    sectionTitle("Tipo de alarma")
                    VStack(spacing: 0) {
                        optionRow("Alarma intel.", selected: config.enabled && config.mode == .lightSleep) {
                            config.enabled = true
                            config.mode = .lightSleep
                            if config.windowMinutes == 0 { config.windowMinutes = 30 }
                            emit()
                        }
                        rowDivider
                        optionRow("Normal", selected: config.enabled && config.mode == .exactTime) {
                            config.enabled = true
                            config.mode = .exactTime
                            emit()
                        }
                        rowDivider
                        optionRow("Nec. de sueño", selected: config.enabled && config.mode == .sleepGoal) {
                            config.enabled = true
                            config.mode = .sleepGoal
                            if config.windowMinutes == 0 { config.windowMinutes = 30 }
                            emit()
                        }
                        rowDivider
                        optionRow("Sin alarma", selected: !config.enabled) {
                            config.enabled = false
                            emit()
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(WatchPalette.cardSurface))

                    Text(modeFooterText)
                        .font(.system(size: 12, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    // Section 2: Intervalo para despertarse (Photos 052..053)
                    if config.enabled && config.mode != .exactTime {
                        sectionTitle("Intervalo para despertarse")
                        VStack(spacing: 0) {
                            let windows = [10, 15, 20, 30]
                            ForEach(Array(windows.enumerated()), id: \.offset) { idx, minVal in
                                optionRow("\(minVal) min", selected: config.windowMinutes == minVal) {
                                    config.windowMinutes = minVal
                                    emit()
                                }
                                if idx < windows.count - 1 { rowDivider }
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(WatchPalette.cardSurface))
                    }

                    // Section 3: Alarma háptica (Photos 053..054)
                    if config.enabled {
                        sectionTitle("Alarma háptica")
                        VStack(spacing: 0) {
                            let profiles: [WatchSmartAlarmHapticProfile] = [.gentleRamp, .soft, .standard, .strong]
                            ForEach(Array(profiles.enumerated()), id: \.offset) { idx, prof in
                                optionRow(prof.title, selected: config.hapticProfile == prof) {
                                    config.hapticProfile = prof
                                    emit()
                                }
                                if idx < profiles.count - 1 { rowDivider }
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(WatchPalette.cardSurface))

                        Text(config.hapticProfile.detailFooter)
                            .font(.system(size: 12, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 14)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
            }
            .background(Color.black.ignoresSafeArea())
        }
    }

    private func emit() {
        WKInterfaceDevice.current().play(.click)
        onChange(config)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundColor(WatchPalette.textSecondary)
            .padding(.top, 2)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(height: 0.7)
            .padding(.leading, 12)
    }

    private func optionRow(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(label)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(.white)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
