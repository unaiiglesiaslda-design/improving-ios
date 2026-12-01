import SwiftUI
import WatchKit

struct WatchQuickLogView: View {
    @EnvironmentObject var store: WatchStore
    @State private var showBreatheSheet = false

    private let quickHabits: [(id: String, icon: String, label: String)] = [
        ("caffeine", "cup.and.saucer.fill", "Cafeína"),
        ("creatine", "pills.fill", "Creatina"),
        ("magnesium", "sparkles", "Magnesio"),
        ("morning_sun", "sun.max.fill", "Sol mañana"),
        ("alcohol", "wineglass.fill", "Alcohol")
    ]

    var body: some View {
        let water = store.snapshot?.waterGlassesToday ?? 0
        let goal = store.snapshot?.waterGoalGlasses ?? 8

        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("REGISTRO RÁPIDO")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.0)
                    .foregroundColor(WatchPalette.textSecondary)
                    .padding(.horizontal, 4)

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
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            Text("\(water) / \(goal) vasos hoy")
                                .font(.system(size: 10, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(WatchPalette.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(WatchPalette.hydrationBlue)
                    }
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 12).fill(WatchPalette.cardSurface))
                }
                .buttonStyle(.plain)

                // Quick Diario Habits
                ForEach(quickHabits, id: \.id) { item in
                    let active = store.isHabitChecked(item.id)
                    Button {
                        store.toggleQuickHabit(id: item.id, label: item.label)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.icon)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(active ? WatchPalette.recoveryGreen : WatchPalette.textSecondary)
                                .frame(width: 20)
                            Text(item.label)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                            Spacer()
                            Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14))
                                .foregroundColor(active ? WatchPalette.recoveryGreen : WatchPalette.textMuted)
                        }
                        .padding(.vertical, 7)
                        .padding(.horizontal, 9)
                        .background(RoundedRectangle(cornerRadius: 11).fill(WatchPalette.cardSurface))
                    }
                    .buttonStyle(.plain)
                }

                // 2-min calm haptic breathing
                Button {
                    showBreatheSheet = true
                } label: {
                    HStack {
                        Image(systemName: "wind")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(WatchPalette.energyTeal)
                        Text("Respirar · 2 min")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                        Spacer()
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 9)
                    .background(RoundedRectangle(cornerRadius: 11).fill(WatchPalette.energyTeal.opacity(0.16)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
        }
        .containerBackground(WatchPalette.hydrationBlue.opacity(0.12).gradient, for: .tabView)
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
