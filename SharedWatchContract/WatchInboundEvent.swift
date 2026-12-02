import Foundation

/// Single completed strength set sent from Apple Watch -> iPhone.
struct WatchCompletedSetPayload: Codable, Equatable, Sendable {
    var exercise: String
    var reps: Int
    var weightKg: Double
    var primaryMuscleRawValues: [String]
}

/// Idempotent event transferred from Apple Watch -> iPhone via `WCSession.transferUserInfo`.
/// Every event carries a unique `eventId` so retries never create duplicate workouts, water glasses, or wake records.
struct WatchInboundEvent: Codable, Equatable, Sendable {
    static let userInfoKey = "improving_watch_event_json"

    enum Kind: String, Codable, Equatable, Sendable {
        case addWaterGlass
        case toggleHabit
        case completeStrengthSession
        case smartAlarmArmed
        case smartAlarmDismissed
        case updateSmartAlarmConfig
        case lightsOutStarted
        case lightsOutCancelled
        case updateWorkoutRpe
        case logCardioWorkout
    }

    var eventId: String
    var kind: Kind
    var dateIso: String
    var createdAt: Date
    var waterDelta: Int?
    var habitId: String?
    var habitEnabled: Bool?
    var workoutId: String?
    var workoutTitle: String?
    var durationMin: Int?
    var kcal: Int?
    var rpe: Int?
    var distanceKm: Double?
    var avgHrBpm: Int?
    var completedSets: [WatchCompletedSetPayload]?
    var alarmConfig: WatchSmartAlarmConfig?
    var alarmWindowStartDate: Date?
    var alarmTargetDate: Date?
    var wakeRecord: WatchSmartAlarmWakeRecord?
    var lightsOutDate: Date?

    init(
        eventId: String = UUID().uuidString,
        kind: Kind,
        dateIso: String,
        createdAt: Date = Date(),
        waterDelta: Int? = nil,
        habitId: String? = nil,
        habitEnabled: Bool? = nil,
        workoutId: String? = nil,
        workoutTitle: String? = nil,
        durationMin: Int? = nil,
        kcal: Int? = nil,
        rpe: Int? = nil,
        distanceKm: Double? = nil,
        avgHrBpm: Int? = nil,
        completedSets: [WatchCompletedSetPayload]? = nil,
        alarmConfig: WatchSmartAlarmConfig? = nil,
        alarmWindowStartDate: Date? = nil,
        alarmTargetDate: Date? = nil,
        wakeRecord: WatchSmartAlarmWakeRecord? = nil,
        lightsOutDate: Date? = nil
    ) {
        self.eventId = eventId
        self.kind = kind
        self.dateIso = dateIso
        self.createdAt = createdAt
        self.waterDelta = waterDelta
        self.habitId = habitId
        self.habitEnabled = habitEnabled
        self.workoutId = workoutId
        self.workoutTitle = workoutTitle
        self.durationMin = durationMin
        self.kcal = kcal
        self.rpe = rpe
        self.distanceKm = distanceKm
        self.avgHrBpm = avgHrBpm
        self.completedSets = completedSets
        self.alarmConfig = alarmConfig
        self.alarmWindowStartDate = alarmWindowStartDate
        self.alarmTargetDate = alarmTargetDate
        self.wakeRecord = wakeRecord
        self.lightsOutDate = lightsOutDate
    }

    func encodedUserInfo() -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return [Self.userInfoKey: data]
    }

    static func decode(from userInfo: [String: Any]) -> WatchInboundEvent? {
        guard let data = userInfo[Self.userInfoKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchInboundEvent.self, from: data)
    }
}
