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
    @StateObject private var store = WatchStore()
    @StateObject private var workoutManager = WatchWorkoutManager()
    @StateObject private var alarmManager = WatchSmartAlarmManager.shared

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(store)
                .environmentObject(workoutManager)
                .environmentObject(alarmManager)
                .onAppear {
                    alarmManager.watchStore = store
                }
        }
    }
}
