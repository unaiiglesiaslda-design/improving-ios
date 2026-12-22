import SwiftUI
import WatchKit

/// Quick Journal & Daily Actions modal opened from the top-right clipboard button on Watch Home (Photo 001).
/// Mirrors iPhone Diario habits bidirectionally + +/- water glass logging + 2-min guided haptic breathing.
/// Works instantaneously even offline via `WatchStore`'s local optimistic state + guaranteed `transferUserInfo` sync.
struct WatchQuickLogView: View {
    @EnvironmentObject var store: WatchStore
    @State private var showBreatheSheet = false

    private let fallbackHabits: [WatchHabitSummary] = [
        WatchHabitSummary(id: "caffeine", emoji: "☕", title: "Cafeína", isChecked: false),
        WatchHabitSummary(id: "creatine", emoji: "💊", title: "Creatina", isChecked: false),
        WatchHabitSummary(id: "magnesium", emoji: "✨", title: "Magnesio", isChecked: false),
        WatchHabitSummary(id: "morning_sun", emoji: "☀️", title: "Sol mañana", isChecked: false),
        WatchHabitSummary(id: "alcohol", emoji: "🍷", title: "Alcohol", isChecked: false)
    ]

    var body: some View {
        let water = store.effectiveWaterGlasses
        let goal = store.effectiveWaterGoal
        let habits: [WatchHabitSummary] = {
            if let synced = store.snapshot?.journalHabits, !synced.isEmpty {
                return synced
            }
            return fallbackHabits
        }()

        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                // Water Glass +/- card (instant local + iPhone sync)
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 14))
                            .foregroundColor(WatchPalette.hydrationBlue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Hidratación")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                            Text("\(water)/\(goal) vasos · \(water * 250) ml")
                                .font(.system(size: 10.5, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(WatchPalette.textSecondary)
                        }
                        Spacer()
                    }

                    HStack(spacing: 8) {
                        Button {
                            store.adjustWaterGlasses(delta: -1)
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 13, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.bordered)
                        .disabled(water <= 0)

                        Button {
                            store.adjustWaterGlasses(delta: 1)
                        } label: {
                            Label("+1 vaso", systemImage: "plus")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(WatchPalette.hydrationBlue)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(WatchPalette.cardSurface))

                // Synced Diario Habits from iPhone
                Text("Hábitos de hoy")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
                    .padding(.top, 2)

                ForEach(habits) { item in
                    let active = store.isHabitChecked(item.id)
                    Button {
                        store.toggleQuickHabit(id: item.id, label: item.title)
                    } label: {
                        HStack(spacing: 8) {
                            Text(item.emoji)
                                .font(.system(size: 14))
                                .frame(width: 20)
                            Text(item.title)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundColor(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 16))
                                .foregroundColor(active ? WatchPalette.recoveryGreen : WatchPalette.textMuted)
                        }
                        .padding(.vertical, 9)
                        .padding(.horizontal, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(active ? WatchPalette.recoveryGreen.opacity(0.14) : WatchPalette.cardSurface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(active ? WatchPalette.recoveryGreen.opacity(0.40) : Color.clear, lineWidth: 0.8)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                // 2-min calm haptic breathing
                Button {
                    WKInterfaceDevice.current().play(.click)
                    showBreatheSheet = true
                } label: {
                    HStack {
                        Image(systemName: "wind")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(WatchPalette.energyTeal)
                        Text("Respirar · 2 min")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(WatchPalette.energyTeal)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(WatchPalette.energyTeal.opacity(0.18)))
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 12)
        }
        .navigationTitle("Diario")
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $showBreatheSheet) {
            WatchBreatheSheet()
        }
    }
}

private struct WatchBreatheSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var startedAt: Date = Date()
    @State private var remainingSec: Int = 120
    @State private var phaseInhale: Bool = true
    @State private var runTask: Task<Void, Never>? = nil
    private let totalDurationSec: Int = 120

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(WatchPalette.energyTeal.opacity(0.22))
                    .frame(width: phaseInhale ? 78 : 48, height: phaseInhale ? 78 : 48)
                    .animation(.easeInOut(duration: 4.0), value: phaseInhale)
                Image(systemName: "wind")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(WatchPalette.energyTeal)
            }
            .frame(height: 82)

            Text(phaseInhale ? "Inhala suave" : "Exhala lento")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundColor(.white)

            Text(String(format: "%02d:%02d", remainingSec / 60, remainingSec % 60))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(WatchPalette.textSecondary)

            Button("Terminar") {
                runTask?.cancel()
                dismiss()
            }
            .buttonStyle(.bordered)
            .font(.system(size: 11.5, weight: .semibold))
        }
        .onAppear {
            startBreathingLoop()
        }
        .onDisappear {
            runTask?.cancel()
        }
    }

    private func startBreathingLoop() {
        runTask?.cancel()
        let start = Date()
        startedAt = start
        remainingSec = totalDurationSec
        phaseInhale = true
        runTask = Task { @MainActor in
            var lastPhaseIdx = 0
            WKInterfaceDevice.current().play(.start)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { break }
                let elapsed = max(Int(Date().timeIntervalSince(start)), 0)
                let rem = max(totalDurationSec - elapsed, 0)
                remainingSec = rem
                if rem <= 0 {
                    WKInterfaceDevice.current().play(.success)
                    dismiss()
                    break
                }
                let phaseIdx = elapsed / 4
                if phaseIdx != lastPhaseIdx {
                    lastPhaseIdx = phaseIdx
                    let inhaleNow = (phaseIdx % 2 == 0)
                    phaseInhale = inhaleNow
                    WKInterfaceDevice.current().play(inhaleNow ? .directionUp : .directionDown)
                }
            }
        }
    }
}
