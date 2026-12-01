import SwiftUI

struct WatchVitalsEnergyView: View {
    @EnvironmentObject var store: WatchStore
    @StateObject private var liveHr = WatchLiveHRMonitor()
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        let snap = store.snapshot
        let stale = snap?.isStale() ?? true
        let energy = stale ? nil : snap?.energyPct
        let stress = stale ? nil : snap?.stressScore
        let hrv = stale ? nil : snap?.hrvMs
        let rhr = stale ? nil : snap?.restingHrBpm

        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                // Energy Bank card
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Label("Energía", systemImage: "bolt.fill")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.energyTeal)
                        Spacer()
                        Text(energy.map { "\($0)%" } ?? "—")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(WatchPalette.track)
                            Capsule()
                                .fill(WatchPalette.energyTeal.opacity(isLuminanceReduced ? 0.55 : 1.0))
                                .frame(width: geo.size.width * CGFloat(min(max(Double(energy ?? 0) / 100.0, 0), 1)))
                        }
                    }
                    .frame(height: 6)
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.cardSurface))

                // Stress & Live HR 2-column grid
                HStack(spacing: 6) {
                    metricTile(
                        icon: "waveform.path.ecg",
                        label: "Estrés",
                        value: stress.map { "\($0)/100" } ?? "—",
                        tint: WatchPalette.stressColor(for: stress)
                    )
                    metricTile(
                        icon: "heart.fill",
                        label: "FC vivo",
                        value: liveHr.currentBpm.map { "\($0)" } ?? (rhr.map { "\(Int($0.rounded()))" } ?? "—"),
                        tint: WatchPalette.recoveryRed
                    )
                }

                // HRV & RHR 2-column grid
                HStack(spacing: 6) {
                    metricTile(
                        icon: "sparkles",
                        label: "VFC",
                        value: hrv.map { "\(Int($0.rounded())) ms" } ?? "—",
                        tint: WatchPalette.recoveryGreen
                    )
                    metricTile(
                        icon: "bed.double.fill",
                        label: "FCR",
                        value: rhr.map { "\(Int($0.rounded())) ppm" } ?? "—",
                        tint: WatchPalette.sleepIndigo
                    )
                }

                // Caffeine cutoff & Sleep need strip
                if let snap, !stale {
                    HStack {
                        if let cut = snap.caffeineCutoffText {
                            Label(cut, systemImage: "cup.and.saucer.fill")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundColor(WatchPalette.strainAmber)
                        }
                        Spacer()
                        Label(snap.sleepNeedText, systemImage: "moon.stars.fill")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.sleepIndigo)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10).fill(WatchPalette.cardSurface))
                }
            }
            .padding(.horizontal, 4)
        }
        .containerBackground(WatchPalette.energyTeal.opacity(0.12).gradient, for: .tabView)
        .onAppear { liveHr.start() }
        .onDisappear { liveHr.stop() }
    }

    private func metricTile(icon: String, label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(tint)
                Text(label)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
            }
            Text(value)
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.cardSurface))
    }
}
