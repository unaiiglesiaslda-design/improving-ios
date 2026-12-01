import SwiftUI

struct WatchRootView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var workoutManager: WatchWorkoutManager
    @State private var selectedTab: Int = 0

    var body: some View {
        ZStack(alignment: .top) {
            if workoutManager.isActive {
                WatchActiveWorkoutView()
            } else {
                NavigationStack {
                    TabView(selection: $selectedTab) {
                        WatchTodayRingsView()
                            .tag(0)
                        WatchVitalsEnergyView()
                            .tag(1)
                        WatchWorkoutLauncherView()
                            .tag(2)
                        WatchQuickLogView()
                            .tag(3)
                    }
                    .tabViewStyle(.verticalPage)
                }
            }

            if let toast = store.toastText {
                Text(toast)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.black.opacity(0.85)))
                    .overlay(Capsule().stroke(WatchPalette.recoveryGreen.opacity(0.6), lineWidth: 1))
                    .padding(.top, 2)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.toastText)
    }
}
