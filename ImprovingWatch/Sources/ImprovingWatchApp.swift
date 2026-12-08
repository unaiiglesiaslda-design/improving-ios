import SwiftUI
import WatchKit

/// watchOS App Delegate bridging system-launched `WKExtendedRuntimeSession` Smart Alarm wake windows
/// directly into `WatchSmartAlarmManager.shared` even when the Watch app was suspended overnight.
final class ImprovingWatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in
            WatchSmartAlarmManager.shared.handleSystemResumedSession(extendedRuntimeSession)
        }
    }
}

@main
struct ImprovingWatchApp: App {
    @WKApplicationDelegateAdaptor(ImprovingWatchAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = WatchStore()
    @StateObject private var workoutManager = WatchWorkoutManager()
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
