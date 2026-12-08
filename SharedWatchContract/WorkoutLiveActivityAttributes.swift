import Foundation

#if os(iOS) && canImport(ActivityKit)
import ActivityKit

/// Shared ActivityKit attributes powering the live Lock Screen & Dynamic Island workout card
/// for `Improving` and `ImprovingWidgets` (`improving://liveworkout`).
struct WorkoutLiveActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        var workoutTitle: String
        var exerciseName: String
        var weightKg: Double
        var liveHrBpm: Int
        var zoneIndex: Int
        var activeKcal: Int
        var completedSetsCount: Int
        var currentRepCount: Int
        var currentPhaseLabel: String
        var lastConcentricVelMs: Double
        var estimatedRir: Int?
        var avgDepthPct: Int?
        var isResting: Bool
        var restTargetHrBpm: Int?
        var restIsReady: Bool
        var dualWristActive: Bool
        var asymmetryPct: Double?
        var isPaused: Bool
    }

    var sessionId: String
    var startedAt: Date
}
#endif
