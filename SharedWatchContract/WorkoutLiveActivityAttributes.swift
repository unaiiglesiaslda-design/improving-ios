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
        var pausedElapsedSec: Int? = nil
        var activeTimerStartDate: Date? = nil
        /// Multi-sport Live Activity fields (primitive types only so ImprovingWidgets compiles standalone).
        var activitySymbol: String? = nil
        var layoutFamilyRaw: String? = nil
        var primaryMetricLabel: String? = nil
        var secondaryMetricLabel: String? = nil
        var liveStrain21: Double? = nil

        enum CodingKeys: String, CodingKey {
            case workoutTitle, exerciseName, weightKg, liveHrBpm, zoneIndex, activeKcal
            case completedSetsCount, currentRepCount, currentPhaseLabel, lastConcentricVelMs
            case estimatedRir, avgDepthPct, isResting, restTargetHrBpm, restIsReady
            case dualWristActive, asymmetryPct, isPaused, pausedElapsedSec, activeTimerStartDate
            case activitySymbol, layoutFamilyRaw, primaryMetricLabel, secondaryMetricLabel, liveStrain21
        }

        init(
            workoutTitle: String,
            exerciseName: String,
            weightKg: Double,
            liveHrBpm: Int,
            zoneIndex: Int,
            activeKcal: Int,
            completedSetsCount: Int,
            currentRepCount: Int,
            currentPhaseLabel: String,
            lastConcentricVelMs: Double,
            estimatedRir: Int?,
            avgDepthPct: Int?,
            isResting: Bool,
            restTargetHrBpm: Int?,
            restIsReady: Bool,
            dualWristActive: Bool,
            asymmetryPct: Double?,
            isPaused: Bool,
            pausedElapsedSec: Int? = nil,
            activeTimerStartDate: Date? = nil,
            activitySymbol: String? = nil,
            layoutFamilyRaw: String? = nil,
            primaryMetricLabel: String? = nil,
            secondaryMetricLabel: String? = nil,
            liveStrain21: Double? = nil
        ) {
            self.workoutTitle = workoutTitle
            self.exerciseName = exerciseName
            self.weightKg = weightKg
            self.liveHrBpm = liveHrBpm
            self.zoneIndex = zoneIndex
            self.activeKcal = activeKcal
            self.completedSetsCount = completedSetsCount
            self.currentRepCount = currentRepCount
            self.currentPhaseLabel = currentPhaseLabel
            self.lastConcentricVelMs = lastConcentricVelMs
            self.estimatedRir = estimatedRir
            self.avgDepthPct = avgDepthPct
            self.isResting = isResting
            self.restTargetHrBpm = restTargetHrBpm
            self.restIsReady = restIsReady
            self.dualWristActive = dualWristActive
            self.asymmetryPct = asymmetryPct
            self.isPaused = isPaused
            self.pausedElapsedSec = pausedElapsedSec
            self.activeTimerStartDate = activeTimerStartDate
            self.activitySymbol = activitySymbol
            self.layoutFamilyRaw = layoutFamilyRaw
            self.primaryMetricLabel = primaryMetricLabel
            self.secondaryMetricLabel = secondaryMetricLabel
            self.liveStrain21 = liveStrain21
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            workoutTitle = try c.decode(String.self, forKey: .workoutTitle)
            exerciseName = try c.decode(String.self, forKey: .exerciseName)
            weightKg = try c.decode(Double.self, forKey: .weightKg)
            liveHrBpm = try c.decode(Int.self, forKey: .liveHrBpm)
            zoneIndex = try c.decode(Int.self, forKey: .zoneIndex)
            activeKcal = try c.decode(Int.self, forKey: .activeKcal)
            completedSetsCount = try c.decode(Int.self, forKey: .completedSetsCount)
            currentRepCount = try c.decode(Int.self, forKey: .currentRepCount)
            currentPhaseLabel = try c.decode(String.self, forKey: .currentPhaseLabel)
            lastConcentricVelMs = try c.decode(Double.self, forKey: .lastConcentricVelMs)
            estimatedRir = try c.decodeIfPresent(Int.self, forKey: .estimatedRir)
            avgDepthPct = try c.decodeIfPresent(Int.self, forKey: .avgDepthPct)
            isResting = try c.decode(Bool.self, forKey: .isResting)
            restTargetHrBpm = try c.decodeIfPresent(Int.self, forKey: .restTargetHrBpm)
            restIsReady = try c.decode(Bool.self, forKey: .restIsReady)
            dualWristActive = try c.decode(Bool.self, forKey: .dualWristActive)
            asymmetryPct = try c.decodeIfPresent(Double.self, forKey: .asymmetryPct)
            isPaused = try c.decode(Bool.self, forKey: .isPaused)
            pausedElapsedSec = try c.decodeIfPresent(Int.self, forKey: .pausedElapsedSec)
            activeTimerStartDate = try c.decodeIfPresent(Date.self, forKey: .activeTimerStartDate)
            activitySymbol = try c.decodeIfPresent(String.self, forKey: .activitySymbol)
            layoutFamilyRaw = try c.decodeIfPresent(String.self, forKey: .layoutFamilyRaw)
            primaryMetricLabel = try c.decodeIfPresent(String.self, forKey: .primaryMetricLabel)
            secondaryMetricLabel = try c.decodeIfPresent(String.self, forKey: .secondaryMetricLabel)
            liveStrain21 = try c.decodeIfPresent(Double.self, forKey: .liveStrain21)
        }
    }

    var sessionId: String
    var startedAt: Date
}
#endif
