import SwiftUI

struct WatchRootView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var workoutManager: WatchWorkoutManager
    @EnvironmentObject var alarmManager: WatchSmartAlarmManager

    var body: some View {
        ZStack(alignment: .top) {
            if alarmManager.isRinging {
                WatchSmartAlarmRingingView()
            } else if workoutManager.isActive {
                WatchActiveWorkoutView()
            } else {
                NavigationStack(path: $store.navigationPath) {
                    WatchHomeDashboardView()
                        .navigationDestination(for: WatchDeepLinkRoute.self) { route in
                            switch route {
                            case .effort:
                                WatchEffortDetailView()
                            case .recovery:
                                WatchRecoveryDetailView()
                            case .sleep:
                                WatchSleepDetailView()
                            case .stress:
                                WatchStressDetailView()
                            case .energy:
                                WatchEnergyDetailView()
                            case .nutrition:
                                WatchNutritionDetailView()
                            }
                        }
                }
            }

            if let toast = store.toastText {
                Text(toast)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.black.opacity(0.88)))
                    .overlay(Capsule().stroke(WatchPalette.recoveryGreen.opacity(0.65), lineWidth: 1))
                    .padding(.top, 2)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.toastText)
    }
}
