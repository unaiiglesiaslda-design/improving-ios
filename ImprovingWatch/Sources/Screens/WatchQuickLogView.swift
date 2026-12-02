import SwiftUI
import WatchKit

/// Quick Journal & Daily Actions modal opened from the top-right clipboard button on Watch Home (Photo 001).
/// Mirrors iPhone Diario habits bidirectionally + water glass logging + 2-min guided haptic breathing.
struct WatchQuickLogView: View {
    var isModal: Bool = false
    @Environment(\.dismiss) private var dismiss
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
        let water = store.snapshot?.waterGlassesToday ?? 0
        let goal = store.snapshot?.waterGoalGlasses ?? 8
        let habits: [WatchHabitSummary] = {
            if let synced = store.snapshot?.journalHabits, !synced.isEmpty {
                return synced
            }
            return fallbackHabits.map { item in
                WatchHabitSummary(id: item.id, emoji: item.emoji, title: item.title, isChecked: store.isHabitChecked(item.id))
            }
        }()

        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                // +1 Water Glass quick button
                Button {
                    store.logWaterGlass()
                } label: {
                    HStack {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 15))
                            .foregroundColor(WatchPalette.hydrationBlue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("+1 vaso de agua")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                            Text("\(water) / \(goal) vasos hoy")
                                .font(.system(size: 10.5, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(WatchPalette.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 17))
                            .foregroundColor(WatchPalette.hydrationBlue)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(WatchPalette.cardSurface))
                }
                .buttonStyle(.plain)

                // Synced Diario Habits from iPhone
                Text("Hábitos de hoy")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
                    .padding(.top, 2)

                ForEach(habits) { item in
                    let active = store.isHabitChecked(item.id) || item.isChecked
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
                            Spacer()
                            Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 15))
                                .foregroundColor(active ? WatchPalette.recoveryGreen : WatchPalette.textMuted)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(WatchPalette.cardSurface))
                    }
                    .buttonStyle(.plain)
                }

                // 2-min calm haptic breathing
                Button {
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
                    }
                    .padding(.vertical, 9)
                    .padding(.horizontal, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(WatchPalette.energyTeal.opacity(0.18)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 12)
        }
        .navigationTitle("Diario")
        .toolbar {
            if isModal {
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
        }
        .background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $showBreatheSheet) {
            WatchBreatheSheet()
        }
    }
}

private struct WatchBreatheSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var remainingSec: Int = 120
    @State private var phaseInhale: Bool = true
    @State private var runTask: Task<Void, Never>? = nil

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(WatchPalette.energyTeal.opacity(0.22))
                    .frame(width: phaseInhale ? 78 : 48, height: phaseInhale ? 78 : 48)
                    .animation(.easeInOut(duration: 4.0), value: phaseInhale)
                Image(systemName: "wind")
                    .font(.system(size: 22))
                    .foregroundColor(WatchPalette.energyTeal)
            }
            .frame(height: 82)

            Text(phaseInhale ? "Inhala suave" : "Exhala despacio")
                .font(.system(size: 13, weight: .bold, design: .rounded))

            Text(String(format: "%02d:%02d", remainingSec / 60, remainingSec % 60))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(WatchPalette.textSecondary)
        }
        .onAppear {
            startBreathing()
        }
        .onDisappear {
            runTask?.cancel()
            runTask = nil
        }
    }

    private func startBreathing() {
        runTask?.cancel()
        remainingSec = 120
        phaseInhale = true
        WKInterfaceDevice.current().play(.directionUp)
        runTask = Task { @MainActor in
            var tick = 0
            while !Task.isCancelled && remainingSec > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { break }
                remainingSec -= 1
                tick += 1
                if tick % 4 == 0 && remainingSec > 0 {
                    phaseInhale.toggle()
                    WKInterfaceDevice.current().play(phaseInhale ? .directionUp : .directionDown)
                }
            }
            if !Task.isCancelled {
                WKInterfaceDevice.current().play(.success)
                dismiss()
            }
        }
    }
}
