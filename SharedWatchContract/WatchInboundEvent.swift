import Foundation

/// Single completed strength set sent from Apple Watch -> iPhone.
struct WatchCompletedSetPayload: Codable, Equatable, Sendable {
    var exercise: String
    var reps: Int
    var weightKg: Double
    var primaryMuscleRawValues: [String]
}

/// Compact 6-axis motion sample streamed from Apple Watch (`CMDeviceMotion`) to iPhone
/// during live Strength sessions for Phase 3 Bi-Wrist Fusion (WHOOP left + Watch right).
struct WatchLiveMotionSample: Codable, Equatable, Sendable {
    var t: Double  // unix timestamp seconds
    var ax: Double // total/user accel X in g
    var ay: Double // Y in g
    var az: Double // Z in g
    var gx: Double // rotation rate X in deg/s
    var gy: Double // Y in deg/s
    var gz: Double // Z in deg/s
}

/// Compact binary codec for true 100 Hz 6-axis Apple Watch IMU streaming over `WCSession`.
/// Format: 14 bytes per sample (little-endian):
/// - `dtMs`: UInt16 (milliseconds since `baseEpoch`, up to 65.5 s)
/// - `ax, ay, az`: Int16 quantized at 1/2048 g (±16 g dynamic range, 0.0005 g resolution)
/// - `gx, gy, gz`: Int16 quantized at 1/16 deg/s (±2048 deg/s dynamic range, 0.0625 deg/s resolution)
/// 50 samples (0.5 s at 100 Hz) = 700 bytes (~1.4 KB/s) — ~14x smaller than JSON structs.
enum WatchPackedImuCodec {
    static let bytesPerSample = 14
    private static let accelScale = 2048.0
    private static let gyroScale = 16.0

    static func encode(_ samples: [WatchLiveMotionSample]) -> (baseEpoch: Double, data: Data)? {
        guard let first = samples.first else { return nil }
        let baseEpoch = first.t
        var out = Data(capacity: samples.count * bytesPerSample)

        @inline(__always)
        func appendUInt16LE(_ v: UInt16) {
            out.append(UInt8(truncatingIfNeeded: v & 0xFF))
            out.append(UInt8(truncatingIfNeeded: (v >> 8) & 0xFF))
        }

        @inline(__always)
        func appendInt16LE(_ v: Int16) {
            appendUInt16LE(UInt16(bitPattern: v))
        }

        @inline(__always)
        func clampInt16(_ value: Double) -> Int16 {
            let r = value.rounded()
            if r >= Double(Int16.max) { return Int16.max }
            if r <= Double(Int16.min) { return Int16.min }
            return Int16(r)
        }

        for s in samples {
            let deltaMsDouble = max(0.0, min((s.t - baseEpoch) * 1000.0, Double(UInt16.max)))
            appendUInt16LE(UInt16(deltaMsDouble.rounded()))
            appendInt16LE(clampInt16(s.ax * accelScale))
            appendInt16LE(clampInt16(s.ay * accelScale))
            appendInt16LE(clampInt16(s.az * accelScale))
            appendInt16LE(clampInt16(s.gx * gyroScale))
            appendInt16LE(clampInt16(s.gy * gyroScale))
            appendInt16LE(clampInt16(s.gz * gyroScale))
        }
        return (baseEpoch, out)
    }

    static func decode(data: Data, baseEpoch: Double) -> [WatchLiveMotionSample] {
        let count = data.count / bytesPerSample
        guard count > 0 else { return [] }
        var result: [WatchLiveMotionSample] = []
        result.reserveCapacity(count)

        data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return }

            @inline(__always)
            func readUInt16LE(_ offset: Int) -> UInt16 {
                UInt16(ptr[offset]) | (UInt16(ptr[offset + 1]) << 8)
            }

            @inline(__always)
            func readInt16LE(_ offset: Int) -> Int16 {
                Int16(bitPattern: readUInt16LE(offset))
            }

            for i in 0..<count {
                let o = i * bytesPerSample
                let dtMs = Double(readUInt16LE(o))
                let ax = Double(readInt16LE(o + 2)) / accelScale
                let ay = Double(readInt16LE(o + 4)) / accelScale
                let az = Double(readInt16LE(o + 6)) / accelScale
                let gx = Double(readInt16LE(o + 8)) / gyroScale
                let gy = Double(readInt16LE(o + 10)) / gyroScale
                let gz = Double(readInt16LE(o + 12)) / gyroScale
                result.append(WatchLiveMotionSample(
                    t: baseEpoch + (dtMs / 1000.0),
                    ax: ax, ay: ay, az: az,
                    gx: gx, gy: gy, gz: gz
                ))
            }
        }
        return result
    }
}

/// Real-time live workout state + optional 100 Hz binary-packed IMU batch streamed from Apple Watch -> iPhone
/// across ALL Apple HealthKit workout types (cardio, GPS, swimming, team sports, mind/body, and strength).
struct WatchLiveWorkoutPayload: Codable, Equatable, Sendable {
    var sessionId: String
    var workoutTitle: String
    var isFunctionalStrength: Bool
    var isStrength: Bool
    var startedAtEpoch: Double
    var elapsedSec: Int
    var liveHrBpm: Int
    var activeKcal: Int
    var liveZoneIndex: Int
    var isPaused: Bool
    var currentExerciseName: String?
    var completedSetsCount: Int
    var motionBatch: [WatchLiveMotionSample]?
    /// Packed 100 Hz binary IMU payload (14 B/sample) enabled ONLY during Pro VBT mode.
    var packedMotion100Hz: Data?
    var packedBaseEpoch: Double?
    var packedSampleRateHz: Int?
    /// Extended multi-sport telemetry (backward-compatible optionals).
    var activityCatalogId: String? = nil
    var hkActivityTypeRaw: UInt? = nil
    var isIndoor: Bool? = nil
    var isOpenWater: Bool? = nil
    var poolLengthMeters: Double? = nil
    var distanceMeters: Double? = nil
    var swimLapsCount: Int? = nil
    var swimStrokesCount: Int? = nil

    init(
        sessionId: String,
        workoutTitle: String,
        isFunctionalStrength: Bool,
        isStrength: Bool,
        startedAtEpoch: Double,
        elapsedSec: Int,
        liveHrBpm: Int,
        activeKcal: Int,
        liveZoneIndex: Int,
        isPaused: Bool,
        currentExerciseName: String?,
        completedSetsCount: Int,
        motionBatch: [WatchLiveMotionSample]? = nil,
        packedMotion100Hz: Data? = nil,
        packedBaseEpoch: Double? = nil,
        packedSampleRateHz: Int? = nil,
        activityCatalogId: String? = nil,
        hkActivityTypeRaw: UInt? = nil,
        isIndoor: Bool? = nil,
        isOpenWater: Bool? = nil,
        poolLengthMeters: Double? = nil,
        distanceMeters: Double? = nil,
        swimLapsCount: Int? = nil,
        swimStrokesCount: Int? = nil
    ) {
        self.sessionId = sessionId
        self.workoutTitle = workoutTitle
        self.isFunctionalStrength = isFunctionalStrength
        self.isStrength = isStrength
        self.startedAtEpoch = startedAtEpoch
        self.elapsedSec = elapsedSec
        self.liveHrBpm = liveHrBpm
        self.activeKcal = activeKcal
        self.liveZoneIndex = liveZoneIndex
        self.isPaused = isPaused
        self.currentExerciseName = currentExerciseName
        self.completedSetsCount = completedSetsCount
        self.motionBatch = motionBatch
        self.packedMotion100Hz = packedMotion100Hz
        self.packedBaseEpoch = packedBaseEpoch
        self.packedSampleRateHz = packedSampleRateHz
        self.activityCatalogId = activityCatalogId
        self.hkActivityTypeRaw = hkActivityTypeRaw
        self.isIndoor = isIndoor
        self.isOpenWater = isOpenWater
        self.poolLengthMeters = poolLengthMeters
        self.distanceMeters = distanceMeters
        self.swimLapsCount = swimLapsCount
        self.swimStrokesCount = swimStrokesCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try c.decode(String.self, forKey: .sessionId)
        workoutTitle = try c.decode(String.self, forKey: .workoutTitle)
        isFunctionalStrength = try c.decode(Bool.self, forKey: .isFunctionalStrength)
        isStrength = try c.decode(Bool.self, forKey: .isStrength)
        startedAtEpoch = try c.decode(Double.self, forKey: .startedAtEpoch)
        elapsedSec = try c.decode(Int.self, forKey: .elapsedSec)
        liveHrBpm = try c.decode(Int.self, forKey: .liveHrBpm)
        activeKcal = try c.decode(Int.self, forKey: .activeKcal)
        liveZoneIndex = try c.decode(Int.self, forKey: .liveZoneIndex)
        isPaused = try c.decode(Bool.self, forKey: .isPaused)
        currentExerciseName = try c.decodeIfPresent(String.self, forKey: .currentExerciseName)
        completedSetsCount = try c.decode(Int.self, forKey: .completedSetsCount)
        motionBatch = try c.decodeIfPresent([WatchLiveMotionSample].self, forKey: .motionBatch)
        packedMotion100Hz = try c.decodeIfPresent(Data.self, forKey: .packedMotion100Hz)
        packedBaseEpoch = try c.decodeIfPresent(Double.self, forKey: .packedBaseEpoch)
        packedSampleRateHz = try c.decodeIfPresent(Int.self, forKey: .packedSampleRateHz)
        activityCatalogId = try c.decodeIfPresent(String.self, forKey: .activityCatalogId)
        hkActivityTypeRaw = try c.decodeIfPresent(UInt.self, forKey: .hkActivityTypeRaw)
        isIndoor = try c.decodeIfPresent(Bool.self, forKey: .isIndoor)
        isOpenWater = try c.decodeIfPresent(Bool.self, forKey: .isOpenWater)
        poolLengthMeters = try c.decodeIfPresent(Double.self, forKey: .poolLengthMeters)
        distanceMeters = try c.decodeIfPresent(Double.self, forKey: .distanceMeters)
        swimLapsCount = try c.decodeIfPresent(Int.self, forKey: .swimLapsCount)
        swimStrokesCount = try c.decodeIfPresent(Int.self, forKey: .swimStrokesCount)
    }

    /// Decodes the highest-resolution motion batch available (100 Hz binary packed first, then legacy 20 Hz array).
    func decodedMotionSamples() -> [WatchLiveMotionSample] {
        if let packed = packedMotion100Hz, let base = packedBaseEpoch, !packed.isEmpty {
            return WatchPackedImuCodec.decode(data: packed, baseEpoch: base)
        }
        return motionBatch ?? []
    }

    var effectiveMotionSampleRateHz: Int {
        if let sr = packedSampleRateHz, sr > 0 { return sr }
        if let packed = packedMotion100Hz, !packed.isEmpty { return 100 }
        if let batch = motionBatch, !batch.isEmpty { return 20 }
        return 0
    }
}

/// Idempotent event transferred from Apple Watch -> iPhone via `WCSession.sendMessage` / `transferUserInfo`.
/// Every event carries a unique `eventId` so retries never create duplicate workouts, water glasses, or wake records.
struct WatchInboundEvent: Codable, Equatable, Sendable {
    static let userInfoKey = "improving_watch_event_json"

    enum Kind: String, Codable, Equatable, Sendable {
        case addWaterGlass
        case toggleHabit
        case completeStrengthSession
        case smartAlarmArmed
        case smartAlarmDismissed
        case smartAlarmDisarmed
        case updateSmartAlarmConfig
        case lightsOutStarted
        case lightsOutCancelled
        case updateWorkoutRpe
        case logCardioWorkout
        case liveWorkoutStarted
        case liveWorkoutTelemetry
        case liveWorkoutEnded
        case watchDeviceStatus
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
    var liveWorkout: WatchLiveWorkoutPayload?
    var watchBatteryPct: Int?
    var watchIsCharging: Bool?
    var activityCatalogId: String? = nil
    var hkActivityTypeRaw: UInt? = nil
    var sessionId: String? = nil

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
        lightsOutDate: Date? = nil,
        liveWorkout: WatchLiveWorkoutPayload? = nil,
        watchBatteryPct: Int? = nil,
        watchIsCharging: Bool? = nil,
        activityCatalogId: String? = nil,
        hkActivityTypeRaw: UInt? = nil,
        sessionId: String? = nil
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
        self.liveWorkout = liveWorkout
        self.watchBatteryPct = watchBatteryPct
        self.watchIsCharging = watchIsCharging
        self.activityCatalogId = activityCatalogId
        self.hkActivityTypeRaw = hkActivityTypeRaw
        self.sessionId = sessionId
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
