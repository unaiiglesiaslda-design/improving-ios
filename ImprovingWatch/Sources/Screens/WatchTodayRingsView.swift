import SwiftUI

struct WatchTodayRingsView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var alarmManager: WatchSmartAlarmManager
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        let snap = store.snapshot
        let isStale = snap?.isStale() ?? true
        let rec: Int? = isStale ? nil : snap?.recoveryPct
        let str: Int? = isStale ? nil : snap?.strainPct
        let slp: Int? = isStale ? nil : snap?.sleepPct

        VStack(spacing: 8) {
            HStack {
                Text("IMPROVING")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.1)
                    .foregroundColor(WatchPalette.textSecondary)
                Spacer()
                Button {
                    store.requestLatestFromPhone()
                } label: {
                    Image(systemName: store.isSyncing ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(store.isPhoneReachable ? WatchPalette.recoveryGreen : WatchPalette.textMuted)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            if snap == nil {
                VStack(spacing: 6) {
                    Image(systemName: "iphone.and.arrow.forward")
                        .font(.system(size: 22))
                        .foregroundColor(WatchPalette.sleepIndigo)
                    Text("Abre Improving en tu iPhone")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center)
                    Text("Tus anillos sobre 100 se sincronizarán al instante.")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundColor(WatchPalette.textMuted)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 8)
            } else {
                // Hero 3 Bevel-style 0–100 rings
                HStack(spacing: 6) {
                    WatchScoreRingView(
                        title: "Esfuerzo",
                        value: str,
                        color: WatchPalette.strainAmber,
                        diameter: 48,
                        lineWidth: 5,
                        dimmed: isLuminanceReduced
                    )
                    WatchScoreRingView(
                        title: "Recup.",
                        value: rec,
                        color: WatchPalette.recoveryColor(for: rec),
                        diameter: 54,
                        lineWidth: 5.5,
                        dimmed: isLuminanceReduced
                    )
                    WatchScoreRingView(
                        title: "Sueño",
                        value: slp,
                        color: WatchPalette.sleepIndigo,
                        diameter: 48,
                        lineWidth: 5,
                        dimmed: isLuminanceReduced
                    )
                }

                // Target Strain & Sleep Duration bar
                VStack(spacing: 4) {
                    if let lo = snap?.optimalStrainLowPct, let hi = snap?.optimalStrainHighPct, !isStale {
                        HStack {
                            Label("Objetivo", systemImage: "flame.fill")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundColor(WatchPalette.strainAmber)
                            Spacer()
                            Text("\(lo)–\(hi)%")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                    }
                    HStack {
                        Label("Dormido", systemImage: "moon.fill")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundColor(WatchPalette.sleepIndigo)
                        Spacer()
                        Text(isStale ? "--" : (snap?.sleepDurationText ?? "--"))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    if let alarmCfg = snap?.smartAlarm, alarmCfg.enabled {
                        let armed = alarmManager.armedState.isCurrentlyValid(for: alarmCfg)
                        HStack {
                            Label(armed ? "Alarma ✓" : "Alarma", systemImage: "alarm.waves.left.and.right")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundColor(armed ? WatchPalette.recoveryGreen : WatchPalette.strainAmber)
                            Spacer()
                            Text(alarmCfg.windowRangeText)
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(armed ? .white : WatchPalette.textSecondary)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.cardSurface))
            }
        }
        .padding(.horizontal, 4)
        .containerBackground(WatchPalette.recoveryColor(for: rec).opacity(0.14).gradient, for: .tabView)
        .onAppear {
            if store.snapshot == nil || (store.snapshot?.isStale() == true) {
                store.requestLatestFromPhone()
            }
        }
    }
}
