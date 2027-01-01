import SwiftUI
import WatchKit
import HealthKit

/// watchOS App Delegate bridging:
/// 1. System-launched `WKExtendedRuntimeSession` Smart Alarm wake windows.
/// 2. iPhone-triggered `HKHealthStore.startWatchApp(with: HKWorkoutConfiguration)` remote workout launches.
final class ImprovingWatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in
            WatchSmartAlarmManager.shared.handleSystemResumedSession(extendedRuntimeSession)
        }
    }

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in
            let store = WatchStore.shared
            WatchWorkoutManager.shared.watchStore = store
            WatchWorkoutManager.shared.handleRemoteHKWorkoutConfiguration(workoutConfiguration)
        }
    }
}

@main
struct ImprovingWatchApp: App {
    @WKApplicationDelegateAdaptor(ImprovingWatchAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = WatchStore.shared
    @StateObject private var workoutManager = WatchWorkoutManager.shared
    @StateObject private var alarmManager = WatchSmartAlarmManager.shared
    @StateObject private var liveHr = WatchLiveHRMonitor()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(store)
                .environmentObject(workoutManager)
                .environmentObject(alarmManager)
                .environmentObject(liveHr)
                .onOpenURL { url in
                    store.handleDeepLink(url)
                }
                .onAppear {
                    alarmManager.watchStore = store
                    workoutManager.watchStore = store
                    store.refreshOnForeground()
                    liveHr.start()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        alarmManager.watchStore = store
                        workoutManager.watchStore = store
                        store.refreshOnForeground()
                        liveHr.start()
                    case .background, .inactive:
                        liveHr.stop()
                    @unknown default:
                        break
                    }
                }
        }
    }
}
