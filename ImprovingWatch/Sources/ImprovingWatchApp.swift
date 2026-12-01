import SwiftUI

@main
struct ImprovingWatchApp: App {
    @StateObject private var store = WatchStore()
    @StateObject private var workoutManager = WatchWorkoutManager()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(store)
                .environmentObject(workoutManager)
        }
    }
}
