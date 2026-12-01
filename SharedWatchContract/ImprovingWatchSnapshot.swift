import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Lightweight strength routine exercise synced from iPhone -> Apple Watch.
struct WatchRoutineExerciseSummary: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var targetSets: Int
    var targetReps: Int
    var defaultWeightKg: Double
    var primaryMuscleRawValues: [String]
}

/// Lightweight workout routine template synced from iPhone -> Apple Watch so the user can launch
/// strength sessions directly on the wrist with Digital Crown weight/rep editing and haptic rest timers.
struct WatchRoutineSummary: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var category: String
    var iconName: String
    var exercises: [WatchRoutineExerciseSummary]
}

/// Compact physiological snapshot mirrored from iPhone (`ImprovingStore`) -> Apple Watch (`ImprovingWatch`)
/// and watchOS complications (`ImprovingWatchWidgets`).
/// Strictly enforces the midnight/madrugada honesty rule: when no real primary sleep (>= 120 min) exists yet,
/// `recoveryPct` and `sleepPct` are `nil` (Watch renders "—", never stale yesterday scores!).
struct ImprovingWatchSnapshot: Codable, Equatable, Sendable {
    static let stalenessThresholdSec: TimeInterval = 36 * 3600

    var dateIso: String
    var dateLabel: String
    var strainPct: Int?
    var recoveryPct: Int?
    var sleepPct: Int?
    var energyPct: Int?
    var stressScore: Int?
    var hrvMs: Double?
    var restingHrBpm: Double?
    var sleepDurationText: String
    var sleepNeedText: String
    var optimalStrainLowPct: Int?
    var optimalStrainHighPct: Int?
    var caffeineCutoffText: String?
    var caloriesToday: Int
    var caloriesGoal: Int
    var waterGlassesToday: Int
    var waterGoalGlasses: Int
    var stepsCount: Int?
    var checkedHabitIds: [String]
    var routines: [WatchRoutineSummary]
    var maxHrBpm: Int
    var restingHrForZones: Double
    var updatedAt: Date

    var isEmpty: Bool {
        strainPct == nil && recoveryPct == nil && sleepPct == nil && energyPct == nil && hrvMs == nil
    }

    func isStale(now: Date = Date()) -> Bool {
        now.timeIntervalSince(updatedAt) > Self.stalenessThresholdSec
    }

    /// Compares all visible Watch metrics ignoring `updatedAt` so `WatchConnectivity` never wastes
    /// daily transfer budget when nothing user-visible actually changed.
    func visibleStateEquals(_ other: ImprovingWatchSnapshot) -> Bool {
        dateIso == other.dateIso &&
            dateLabel == other.dateLabel &&
            strainPct == other.strainPct &&
            recoveryPct == other.recoveryPct &&
            sleepPct == other.sleepPct &&
            energyPct == other.energyPct &&
            stressScore == other.stressScore &&
            hrvMs == other.hrvMs &&
            restingHrBpm == other.restingHrBpm &&
            sleepDurationText == other.sleepDurationText &&
            sleepNeedText == other.sleepNeedText &&
            optimalStrainLowPct == other.optimalStrainLowPct &&
            optimalStrainHighPct == other.optimalStrainHighPct &&
            caffeineCutoffText == other.caffeineCutoffText &&
            caloriesToday == other.caloriesToday &&
            caloriesGoal == other.caloriesGoal &&
            waterGlassesToday == other.waterGlassesToday &&
            waterGoalGlasses == other.waterGoalGlasses &&
            stepsCount == other.stepsCount &&
            checkedHabitIds == other.checkedHabitIds &&
            routines == other.routines &&
            maxHrBpm == other.maxHrBpm &&
            restingHrForZones == other.restingHrForZones
    }

    static let placeholder = ImprovingWatchSnapshot(
        dateIso: "2026-12-01",
        dateLabel: "Hoy",
        strainPct: 54,
        recoveryPct: 84,
        sleepPct: 88,
        energyPct: 76,
        stressScore: 26,
        hrvMs: 78.0,
        restingHrBpm: 50.0,
        sleepDurationText: "7h 45m",
        sleepNeedText: "7h 50m",
        optimalStrainLowPct: 48,
        optimalStrainHighPct: 74,
        caffeineCutoffText: "14:30",
        caloriesToday: 1650,
        caloriesGoal: 2300,
        waterGlassesToday: 5,
        waterGoalGlasses: 8,
        stepsCount: 7850,
        checkedHabitIds: ["creatine", "morning_sun"],
        routines: [
            WatchRoutineSummary(
                id: "default_push",
                name: "Empuje Fuerza",
                category: "Fuerza",
                iconName: "dumbbell.fill",
                exercises: [
                    WatchRoutineExerciseSummary(
                        id: "ex_bench",
                        name: "Press banca",
                        targetSets: 4,
                        targetReps: 8,
                        defaultWeightKg: 70.0,
                        primaryMuscleRawValues: ["Pectorales"]
                    ),
                    WatchRoutineExerciseSummary(
                        id: "ex_ohp",
                        name: "Press militar",
                        targetSets: 3,
                        targetReps: 10,
                        defaultWeightKg: 40.0,
                        primaryMuscleRawValues: ["Hombros"]
                    )
                ]
            )
        ],
        maxHrBpm: 192,
        restingHrForZones: 52.0,
        updatedAt: Date()
    )
}

/// Shared App Group JSON persistence for `ImprovingWatch` and `ImprovingWatchWidgets`.
/// Zero `cfprefsd` cache staleness via atomic container file + `UserDefaults(suiteName:)` backup.
enum WatchSnapshotStore {
    static let storageKey = "improving.watch.snapshot.v1"
    static let fileName = "improving_watch_snapshot_v1.json"
    static let defaultAppGroup = "group.com.improving.health.ios"
    static let contextPayloadKey = "improving_watch_snapshot_v1"

    static func resolveAppGroupId(infoDictionary: [String: Any]? = Bundle.main.infoDictionary) -> String {
        if let configured = (infoDictionary?["AppGroupIdentifier"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           configured.hasPrefix("group."),
           !configured.isEmpty {
            return configured
        }
        return defaultAppGroup
    }

    private static func containerFileURL(groupId: String) -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: groupId)?
            .appendingPathComponent(fileName)
    }

    static func save(_ snapshot: ImprovingWatchSnapshot, reloadWidgets: Bool = true) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        let groupId = resolveAppGroupId()

        if let url = containerFileURL(groupId: groupId) {
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        if let defaults = UserDefaults(suiteName: groupId) {
            defaults.set(data, forKey: storageKey)
        }
        UserDefaults.standard.set(data, forKey: storageKey)

        guard reloadWidgets else { return }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    static func load() -> ImprovingWatchSnapshot? {
        let groupId = resolveAppGroupId()
        let decoder = JSONDecoder()

        if let url = containerFileURL(groupId: groupId),
           let data = try? Data(contentsOf: url),
           let decoded = try? decoder.decode(ImprovingWatchSnapshot.self, from: data) {
            return decoded
        }
        if let defaults = UserDefaults(suiteName: groupId),
           let data = defaults.data(forKey: storageKey),
           let decoded = try? decoder.decode(ImprovingWatchSnapshot.self, from: data) {
            return decoded
        }
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? decoder.decode(ImprovingWatchSnapshot.self, from: data) {
            return decoded
        }
        return nil
    }
}
