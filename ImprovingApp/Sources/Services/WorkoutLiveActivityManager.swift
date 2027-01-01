import Foundation
#if os(iOS) && canImport(ActivityKit)
import ActivityKit
#endif

/// Manages the iOS Lock Screen & Dynamic Island Live Activity during active live strength sessions.
/// Throttles updates safely so ActivityKit stays responsive and never hits OS budget limits.
@MainActor
final class WorkoutLiveActivityManager {
    static let shared = WorkoutLiveActivityManager()

    #if os(iOS) && canImport(ActivityKit)
    private var currentActivity: Activity<WorkoutLiveActivityAttributes>? = nil
    #endif
    private var lastUpdateAt: Date = .distantPast

    func startOrUpdate(
        sessionId: String,
        startedAt: Date,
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
        liveStrain21: Double? = nil,
        force: Bool = false
    ) {
        #if os(iOS) && canImport(ActivityKit)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let now = Date()
        let contentState = WorkoutLiveActivityAttributes.ContentState(
            workoutTitle: workoutTitle,
            exerciseName: exerciseName,
            weightKg: weightKg,
            liveHrBpm: liveHrBpm,
            zoneIndex: zoneIndex,
            activeKcal: activeKcal,
            completedSetsCount: completedSetsCount,
            currentRepCount: currentRepCount,
            currentPhaseLabel: currentPhaseLabel,
            lastConcentricVelMs: lastConcentricVelMs,
            estimatedRir: estimatedRir,
            avgDepthPct: avgDepthPct,
            isResting: isResting,
            restTargetHrBpm: restTargetHrBpm,
            restIsReady: restIsReady,
            dualWristActive: dualWristActive,
            asymmetryPct: asymmetryPct,
            isPaused: isPaused,
            pausedElapsedSec: pausedElapsedSec,
            activeTimerStartDate: activeTimerStartDate,
            activitySymbol: activitySymbol,
            layoutFamilyRaw: layoutFamilyRaw,
            primaryMetricLabel: primaryMetricLabel,
            secondaryMetricLabel: secondaryMetricLabel,
            liveStrain21: liveStrain21
        )

        if let existing = currentActivity,
           existing.activityState == .active,
           existing.attributes.sessionId == sessionId {
            guard force || now.timeIntervalSince(lastUpdateAt) >= 1.5 else { return }
            lastUpdateAt = now
            let content = ActivityContent(state: contentState, staleDate: now.addingTimeInterval(180))
            Task {
                await existing.update(content)
            }
            return
        }

        // Adopt ONLY an already-running activity matching THIS exact `sessionId`; dismiss any stale orphans!
        var matchedActivity: Activity<WorkoutLiveActivityAttributes>? = nil
        for act in Activity<WorkoutLiveActivityAttributes>.activities where act.activityState == .active {
            if act.attributes.sessionId == sessionId && matchedActivity == nil {
                matchedActivity = act
            } else {
                Task {
                    await act.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
        if let active = matchedActivity {
            currentActivity = active
            lastUpdateAt = now
            let content = ActivityContent(state: contentState, staleDate: now.addingTimeInterval(180))
            Task {
                await active.update(content)
            }
            return
        }

        let attrs = WorkoutLiveActivityAttributes(sessionId: sessionId, startedAt: startedAt)
        let content = ActivityContent(state: contentState, staleDate: now.addingTimeInterval(180))
        if let created = try? Activity<WorkoutLiveActivityAttributes>.request(
            attributes: attrs,
            content: content,
            pushType: nil
        ) {
            currentActivity = created
            lastUpdateAt = now
        }
        #endif
    }

    func endAll() {
        #if os(iOS) && canImport(ActivityKit)
        let all = Activity<WorkoutLiveActivityAttributes>.activities
        currentActivity = nil
        lastUpdateAt = .distantPast
        for act in all {
            Task {
                await act.end(nil, dismissalPolicy: .immediate)
            }
        }
        #endif
    }
}
