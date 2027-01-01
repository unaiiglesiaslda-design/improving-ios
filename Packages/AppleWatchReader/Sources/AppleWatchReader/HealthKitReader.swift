#if os(iOS)
import Foundation
import HealthKit
import CoreLocation
import Combine

// MARK: - HealthKit Processing Models & Data Types

public struct WorkoutRouteCoordinate: Codable, Equatable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public let altitudeM: Double?
    public let speedMps: Double?
    public let epochSec: Int64

    public init(latitude: Double, longitude: Double, altitudeM: Double? = nil, speedMps: Double? = nil, epochSec: Int64) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitudeM = altitudeM
        self.speedMps = speedMps
        self.epochSec = epochSec
    }
}

public struct WorkoutKmSplit: Codable, Equatable, Hashable, Sendable {
    public let index: Int
    public let segmentKm: Double
    public let cumulativeKm: Double
    public let durationSec: Int
    public let avgSpeedKmh: Double
    public let avgHrBpm: Int?

    public init(index: Int, segmentKm: Double, cumulativeKm: Double, durationSec: Int, avgSpeedKmh: Double, avgHrBpm: Int? = nil) {
        self.index = index
        self.segmentKm = segmentKm
        self.cumulativeKm = cumulativeKm
        self.durationSec = durationSec
        self.avgSpeedKmh = avgSpeedKmh
        self.avgHrBpm = avgHrBpm
    }
}

public struct WindowHeartRateTelemetry: Sendable {
    public let avgHeartRate: Int
    public let minHeartRate: Int
    public let maxHeartRate: Int
    public let zoneSeconds6: [Int] // [Z0, Z1, Z2, Z3, Z4, Z5]
    public let hrSamples: [TimedHealthSample]
    public let activeCalories: Int?
    public let sourceLabel: String

    public init(
        avgHeartRate: Int,
        minHeartRate: Int,
        maxHeartRate: Int,
        zoneSeconds6: [Int],
        hrSamples: [TimedHealthSample],
        activeCalories: Int?,
        sourceLabel: String
    ) {
        self.avgHeartRate = avgHeartRate
        self.minHeartRate = minHeartRate
        self.maxHeartRate = maxHeartRate
        self.zoneSeconds6 = zoneSeconds6
        self.hrSamples = hrSamples
        self.activeCalories = activeCalories
        self.sourceLabel = sourceLabel
    }
}

public struct PeakAnchoredHrrTelemetry: Sendable, Equatable {
    public let hrr1MinBpm: Double
    public let hrr2MinBpm: Double?
    public let peakHrBpm: Int
    public let hrAt1MinBpm: Int
    public let peakEpochSec: Int64

    public init(
        hrr1MinBpm: Double,
        hrr2MinBpm: Double? = nil,
        peakHrBpm: Int,
        hrAt1MinBpm: Int,
        peakEpochSec: Int64
    ) {
        self.hrr1MinBpm = hrr1MinBpm
        self.hrr2MinBpm = hrr2MinBpm
        self.peakHrBpm = peakHrBpm
        self.hrAt1MinBpm = hrAt1MinBpm
        self.peakEpochSec = peakEpochSec
    }
}

public struct DetailedWorkoutTelemetry: Sendable {
    public let workoutId: UUID
    public let activeDurationSeconds: Int
    public let totalDurationSeconds: Int
    public let activeCalories: Int
    public let totalCalories: Int?
    public let distanceKm: Double?
    public let elevationAscendedM: Double?
    public let avgHeartRate: Int
    public let minHeartRate: Int?
    public let maxHeartRate: Int
    public let zoneSeconds6: [Int] // [Z0, Z1, Z2, Z3, Z4, Z5]
    public let hrSamples: [TimedHealthSample]
    public let hrRecovery1MinBpm: Double?
    public let hrRecovery2MinBpm: Double?
    public let hrRecoveryPeakHrBpm: Int?
    public let hrRecoveryAfter1MinBpm: Int?
    public let hrRecoveryPeakEpochSec: Int64?
    public let routePoints: [WorkoutRouteCoordinate]
    public let splits: [WorkoutKmSplit]
    public let sourceName: String?
    public let isIndoor: Bool?
    public let avgPowerW: Double?
    public let avgGroundContactTimeMs: Double?
    public let avgVerticalOscillationCm: Double?
    public let avgStrideLengthM: Double?
}

public struct WorkoutSummary: Sendable {
    public let id: UUID
    public let activityType: HKWorkoutActivityType
    public let name: String
    public let categoryLabel: String
    public let sfSymbol: String
    public let startDate: Date
    public let endDate: Date
    public let durationMinutes: Int
    public let activeDurationSeconds: Int
    public let totalDurationSeconds: Int
    public let activeCalories: Int
    public let totalCalories: Int?
    public let avgHeartRate: Int
    public let minHeartRate: Int?
    public let maxHeartRate: Int
    public let isStrength: Bool
    public let distanceKm: Double?
    public let elevationAscendedM: Double?
    public let sourceName: String?
    public let zoneSeconds6: [Int]
    public let hrSamples: [TimedHealthSample]
    public let hrRecovery1MinBpm: Double?
    public let hrRecovery2MinBpm: Double?
    public let hrRecoveryPeakHrBpm: Int?
    public let hrRecoveryAfter1MinBpm: Int?
    public let hrRecoveryPeakEpochSec: Int64?
    public let routePoints: [WorkoutRouteCoordinate]
    public let splits: [WorkoutKmSplit]
    public let avgPowerW: Double?
    public let avgGroundContactTimeMs: Double?
    public let avgVerticalOscillationCm: Double?
    public let avgStrideLengthM: Double?

    public init(
        id: UUID,
        activityType: HKWorkoutActivityType,
        name: String,
        categoryLabel: String? = nil,
        sfSymbol: String,
        startDate: Date,
        endDate: Date? = nil,
        durationMinutes: Int,
        activeDurationSeconds: Int? = nil,
        totalDurationSeconds: Int? = nil,
        activeCalories: Int,
        totalCalories: Int? = nil,
        avgHeartRate: Int,
        minHeartRate: Int? = nil,
        maxHeartRate: Int,
        isStrength: Bool = false,
        distanceKm: Double? = nil,
        elevationAscendedM: Double? = nil,
        sourceName: String? = nil,
        zoneSeconds6: [Int] = [],
        hrSamples: [TimedHealthSample] = [],
        hrRecovery1MinBpm: Double? = nil,
        hrRecovery2MinBpm: Double? = nil,
        hrRecoveryPeakHrBpm: Int? = nil,
        hrRecoveryAfter1MinBpm: Int? = nil,
        hrRecoveryPeakEpochSec: Int64? = nil,
        routePoints: [WorkoutRouteCoordinate] = [],
        splits: [WorkoutKmSplit] = [],
        avgPowerW: Double? = nil,
        avgGroundContactTimeMs: Double? = nil,
        avgVerticalOscillationCm: Double? = nil,
        avgStrideLengthM: Double? = nil
    ) {
        self.id = id
        self.activityType = activityType
        self.name = name
        self.categoryLabel = categoryLabel ?? (isStrength ? "Fuerza" : "Cardio")
        self.sfSymbol = sfSymbol
        self.startDate = startDate
        let resolvedEnd = endDate ?? startDate.addingTimeInterval(Double(durationMinutes) * 60.0)
        self.endDate = resolvedEnd
        self.durationMinutes = durationMinutes
        self.activeDurationSeconds = activeDurationSeconds ?? max(durationMinutes * 60, 1)
        self.totalDurationSeconds = totalDurationSeconds ?? max(Int(resolvedEnd.timeIntervalSince(startDate).rounded()), activeDurationSeconds ?? max(durationMinutes * 60, 1))
        self.activeCalories = activeCalories
        self.totalCalories = totalCalories
        self.avgHeartRate = avgHeartRate
        self.minHeartRate = minHeartRate
        self.maxHeartRate = maxHeartRate
        self.isStrength = isStrength
        self.distanceKm = distanceKm
        self.elevationAscendedM = elevationAscendedM
        self.sourceName = sourceName
        self.zoneSeconds6 = zoneSeconds6
        self.hrSamples = hrSamples
        self.hrRecovery1MinBpm = hrRecovery1MinBpm
        self.hrRecovery2MinBpm = hrRecovery2MinBpm
        self.hrRecoveryPeakHrBpm = hrRecoveryPeakHrBpm
        self.hrRecoveryAfter1MinBpm = hrRecoveryAfter1MinBpm
        self.hrRecoveryPeakEpochSec = hrRecoveryPeakEpochSec
        self.routePoints = routePoints
        self.splits = splits
        self.avgPowerW = avgPowerW
        self.avgGroundContactTimeMs = avgGroundContactTimeMs
        self.avgVerticalOscillationCm = avgVerticalOscillationCm
        self.avgStrideLengthM = avgStrideLengthM
    }
}

public struct TimedHealthSample: Sendable {
    public let date: Date
    public let value: Double
    public let cleanPairCount: Int?

    public init(date: Date, value: Double, cleanPairCount: Int? = nil) {
        self.date = date
        self.value = value
        self.cleanPairCount = cleanPairCount
    }
}

public struct SleepStageSample: Sendable {
    public let startDate: Date
    public let endDate: Date
    public let stageCode: Int // 0=awake, 1=rem, 2=core, 3=deep

    public init(startDate: Date, endDate: Date, stageCode: Int) {
        self.startDate = startDate
        self.endDate = endDate
        self.stageCode = stageCode
    }
}

public struct DailyHealthSnapshot: Sendable {
    public let day: Date
    public let sleep: NightlySleepSession?
    public let naps: [DetectedNapSession]
    public let hrv: ProcessedNightlyHRV
    public let heartRate: ProcessedNightlyHeartRate
    public let vitals: ProcessedNocturnalVitals
    public let steps: Int?
    public let activeCalories: Double?
    public let basalCalories: Double?
    public let workouts: [WorkoutSummary]
    public let liveHeartRate: Double?
    public let intradayHrSamples: [TimedHealthSample]
    public let intradayStepBuckets5m: [Int: Int]
    public let intradayActiveKcalBuckets5m: [Int: Double]
    public let intradayHrvSamples: [TimedHealthSample]
    public let morningMindfulHrvSamples: [TimedHealthSample]
    public let sleepHrSamples: [TimedHealthSample]
    public let sleepHrvSamples: [TimedHealthSample]
    public let sleepRespSamples: [TimedHealthSample]
    public let sleepSpo2Samples: [TimedHealthSample]
    public let daytimeRespSamples: [TimedHealthSample]
    public let daytimeSpo2Samples: [TimedHealthSample]
    public let vo2Max: Double?
    public let hrRecoveryBpm: Double?
    public let bodyWeightKg: Double?
    public let bodyFatPct: Double?
    public let leanMassKg: Double?
    public let systolicBp: Int?
    public let diastolicBp: Int?
    public let daylightMinutes: Int?
    public let sleepNoiseOver50Db: Bool?
    /// Most recent Apple Watch-verified physiological/activity timestamp (`productType: Watch*` HR or active energy, NEVER iPhone pedometer or WHOOP HealthKit writes).
    public let latestWatchWearEpoch: Double?
    /// Most recent Zepp / Amazfit Helio Strap HealthKit HR or sleep timestamp when synced via Zepp → Apple Health.
    public let latestHelioHealthKitEpoch: Double?
    /// Human-readable HealthKit wearable attribution when data originates from a non-Watch band (e.g. `"Amazfit Helio Strap"`).
    /// `nil` means default Apple Watch attribution.
    public let primaryWearableSourceLabel: String?

    public init(
        day: Date,
        sleep: NightlySleepSession?,
        naps: [DetectedNapSession] = [],
        hrv: ProcessedNightlyHRV,
        heartRate: ProcessedNightlyHeartRate,
        vitals: ProcessedNocturnalVitals,
        steps: Int?,
        activeCalories: Double?,
        basalCalories: Double?,
        workouts: [WorkoutSummary],
        liveHeartRate: Double?,
        intradayHrSamples: [TimedHealthSample],
        intradayStepBuckets5m: [Int: Int] = [:],
        intradayActiveKcalBuckets5m: [Int: Double] = [:],
        intradayHrvSamples: [TimedHealthSample] = [],
        morningMindfulHrvSamples: [TimedHealthSample] = [],
        sleepHrSamples: [TimedHealthSample],
        sleepHrvSamples: [TimedHealthSample],
        sleepRespSamples: [TimedHealthSample],
        sleepSpo2Samples: [TimedHealthSample],
        daytimeRespSamples: [TimedHealthSample] = [],
        daytimeSpo2Samples: [TimedHealthSample] = [],
        vo2Max: Double?,
        hrRecoveryBpm: Double?,
        bodyWeightKg: Double?,
        bodyFatPct: Double?,
        leanMassKg: Double?,
        systolicBp: Int?,
        diastolicBp: Int?,
        daylightMinutes: Int?,
        sleepNoiseOver50Db: Bool?,
        latestWatchWearEpoch: Double? = nil,
        latestHelioHealthKitEpoch: Double? = nil,
        primaryWearableSourceLabel: String? = nil
    ) {
        self.day = day
        self.sleep = sleep
        self.naps = naps
        self.hrv = hrv
        self.heartRate = heartRate
        self.vitals = vitals
        self.steps = steps
        self.activeCalories = activeCalories
        self.basalCalories = basalCalories
        self.workouts = workouts
        self.liveHeartRate = liveHeartRate
        self.intradayHrSamples = intradayHrSamples
        self.intradayStepBuckets5m = intradayStepBuckets5m
        self.intradayActiveKcalBuckets5m = intradayActiveKcalBuckets5m
        self.intradayHrvSamples = intradayHrvSamples
        self.morningMindfulHrvSamples = morningMindfulHrvSamples
        self.sleepHrSamples = sleepHrSamples
        self.sleepHrvSamples = sleepHrvSamples
        self.sleepRespSamples = sleepRespSamples
        self.sleepSpo2Samples = sleepSpo2Samples
        self.daytimeRespSamples = daytimeRespSamples
        self.daytimeSpo2Samples = daytimeSpo2Samples
        self.vo2Max = vo2Max
        self.hrRecoveryBpm = hrRecoveryBpm
        self.bodyWeightKg = bodyWeightKg
        self.bodyFatPct = bodyFatPct
        self.leanMassKg = leanMassKg
        self.systolicBp = systolicBp
        self.diastolicBp = diastolicBp
        self.daylightMinutes = daylightMinutes
        self.sleepNoiseOver50Db = sleepNoiseOver50Db
        self.latestWatchWearEpoch = latestWatchWearEpoch
        self.latestHelioHealthKitEpoch = latestHelioHealthKitEpoch
        self.primaryWearableSourceLabel = primaryWearableSourceLabel
    }
}

public enum DataConfidence: String, Codable, Sendable {
    case high = "high"
    case medium = "medium"
    case low = "low"
}

public struct NightlySleepSession: Sendable {
    public let startDate: Date
    public let endDate: Date
    public let inBedMinutes: Double
    public let totalAsleepMinutes: Double
    public let deepMinutes: Double
    public let remMinutes: Double
    public let coreMinutes: Double
    public let awakeMinutes: Double
    public let latencyMinutes: Int?
    public let efficiencyPct: Double
    public let restorativePct: Double
    public let isPrimary: Bool
    public let sourceName: String?
    public let stages: [SleepStageSample]
    public let asleepIntervals: [(Date, Date)]
    public let awakeIntervals: [(Date, Date)]
    public let deepIntervals: [(Date, Date)]

    public init(
        startDate: Date,
        endDate: Date,
        inBedMinutes: Double,
        totalAsleepMinutes: Double,
        deepMinutes: Double,
        remMinutes: Double,
        coreMinutes: Double,
        awakeMinutes: Double,
        latencyMinutes: Int?,
        efficiencyPct: Double,
        restorativePct: Double,
        isPrimary: Bool,
        sourceName: String?,
        stages: [SleepStageSample],
        asleepIntervals: [(Date, Date)] = [],
        awakeIntervals: [(Date, Date)] = [],
        deepIntervals: [(Date, Date)] = []
    ) {
        self.startDate = startDate
        self.endDate = endDate
        self.inBedMinutes = inBedMinutes
        self.totalAsleepMinutes = totalAsleepMinutes
        self.deepMinutes = deepMinutes
        self.remMinutes = remMinutes
        self.coreMinutes = coreMinutes
        self.awakeMinutes = awakeMinutes
        self.latencyMinutes = latencyMinutes
        self.efficiencyPct = efficiencyPct
        self.restorativePct = restorativePct
        self.isPrimary = isPrimary
        self.sourceName = sourceName
        self.stages = stages
        self.asleepIntervals = asleepIntervals
        self.awakeIntervals = awakeIntervals
        self.deepIntervals = deepIntervals
    }

    /// Bevel "Entire Sleep" predicate: returns true ONLY when timestamp falls inside an actual ASLEEP interval
    /// (Core / Deep / REM / Asleep), explicitly excluding `InBed` before falling asleep and `Awake` interruptions!
    public func isDuringAsleep(_ date: Date, toleranceSec: TimeInterval) -> Bool {
        for (awS, awE) in awakeIntervals where awE.timeIntervalSince(awS) >= 120 {
            if date > awS.addingTimeInterval(30) && date < awE.addingTimeInterval(-30) {
                return false
            }
        }
        if !asleepIntervals.isEmpty {
            return asleepIntervals.contains { (s, e) in
                date >= s.addingTimeInterval(-toleranceSec) && date <= e.addingTimeInterval(toleranceSec)
            }
        }
        return date >= startDate.addingTimeInterval(-toleranceSec) && date <= endDate.addingTimeInterval(toleranceSec)
    }

    /// WHOOP Deep Sleep (SWS) predicate: checks whether timestamp falls inside any Deep Sleep interval.
    public func isDuringDeepSleep(_ date: Date, toleranceSec: TimeInterval = 120) -> Bool {
        guard !deepIntervals.isEmpty else { return false }
        return deepIntervals.contains { (s, e) in
            date >= s.addingTimeInterval(-toleranceSec) && date <= e.addingTimeInterval(toleranceSec)
        }
    }

    /// Final Deep Sleep (SWS) stage of the night (WHOOP's primary HRV anchor window).
    public var lastDeepSleepInterval: (Date, Date)? {
        deepIntervals.max { $0.1 < $1.1 }
    }
}

public struct ProcessedNightlyHRV: Sendable {
    public let medianHRV: Double
    public let weightedHRV: Double
    public let sampleCount: Int
    public let confidence: DataConfidence
    public let method: String

    public init(
        medianHRV: Double,
        weightedHRV: Double,
        sampleCount: Int,
        confidence: DataConfidence,
        method: String = "RMSSD · Equilibrado (Toda la noche)"
    ) {
        self.medianHRV = medianHRV
        self.weightedHRV = weightedHRV
        self.sampleCount = sampleCount
        self.confidence = confidence
        self.method = method
    }
}

public struct ProcessedNightlyHeartRate: Sendable {
    public let restingHR: Double
    public let sleepingMeanHR: Double
    public let sleepingMinHR: Double
    public let sleepingMinHRTimestamp: Date?
    public let nadirElapsedFraction: Double

    public init(
        restingHR: Double,
        sleepingMeanHR: Double,
        sleepingMinHR: Double,
        sleepingMinHRTimestamp: Date? = nil,
        nadirElapsedFraction: Double = 0.5
    ) {
        self.restingHR = restingHR
        self.sleepingMeanHR = sleepingMeanHR
        self.sleepingMinHR = sleepingMinHR
        self.sleepingMinHRTimestamp = sleepingMinHRTimestamp
        self.nadirElapsedFraction = nadirElapsedFraction
    }
}

public struct ProcessedNocturnalVitals: Sendable {
    public let tempAbsoluteCelsius: Double?
    public let tempDeltaCelsius: Double?
    public let tempSourceIsHelio: Bool?
    public let meanRespiratoryRate: Double?
    public let meanSpO2: Double?
    public let minSpO2: Double?

    public init(
        tempAbsoluteCelsius: Double? = nil,
        tempDeltaCelsius: Double? = nil,
        tempSourceIsHelio: Bool? = nil,
        meanRespiratoryRate: Double? = nil,
        meanSpO2: Double? = nil,
        minSpO2: Double? = nil
    ) {
        self.tempAbsoluteCelsius = tempAbsoluteCelsius
        self.tempDeltaCelsius = tempDeltaCelsius
        self.tempSourceIsHelio = tempSourceIsHelio
        self.meanRespiratoryRate = meanRespiratoryRate
        self.meanSpO2 = meanSpO2
        self.minSpO2 = minSpO2
    }
}

public struct WorkoutZoneDistribution: Sendable {
    public let workoutId: UUID
    public let activityType: HKWorkoutActivityType
    public let durationMinutes: Double
    public let activeCalories: Double
    public let z0Seconds: Int
    public let z1Seconds: Int
    public let z2Seconds: Int
    public let z3Seconds: Int
    public let z4Seconds: Int
    public let z5Seconds: Int
    public let avgHeartRate: Double
    public let minHeartRate: Double
    public let maxHeartRate: Double
    public let samples: [TimedHealthSample]
    public let reachedZone4: Bool

    public var z1Minutes: Double { Double(z1Seconds) / 60.0 }
    public var z2Minutes: Double { Double(z2Seconds) / 60.0 }
    public var z3Minutes: Double { Double(z3Seconds) / 60.0 }
    public var z4Minutes: Double { Double(z4Seconds) / 60.0 }
    public var z5Minutes: Double { Double(z5Seconds) / 60.0 }
    public var zoneSeconds6: [Int] { [z0Seconds, z1Seconds, z2Seconds, z3Seconds, z4Seconds, z5Seconds] }
}

// MARK: - HealthKitReader (Strict Zero-Fabrication Live Apple Health Reader)

@MainActor
public final class HealthKitReader: ObservableObject {
    public static let shared = HealthKitReader()

    public let healthStore = HKHealthStore()

    @Published public private(set) var isAuthorized: Bool = false
    @Published public private(set) var lastSyncTimestamp: Date? = nil
    @Published public private(set) var isSyncing: Bool = false
    @Published public private(set) var currentLiveHR: Double? = nil
    @Published public private(set) var latestSnapshot: DailyHealthSnapshot? = nil
    /// Coalesced multi-day observer batch (e.g. `[yesterday, today]`) emitted after watchOS finishes flushing overnight samples.
    @Published public private(set) var latestObserverBatch: [DailyHealthSnapshot] = []

    /// Real user physiological parameters configured from `ImprovingStore.userProfile`
    /// so HR-zone computation uses the user's true age, resting HR & max HR override.
    public var configuredAgeYears: Int = 24
    public var configuredRestingHrBpm: Double = 55.0
    public var configuredMaxHrOverride: Int? = nil
    public var hrvCalculationMethod: HRVCalculationMethod = .bevel
    public var useMindfulMorningHrv: Bool = false

    private var activeObserverQueries: [HKObserverQuery] = []
    private var lastObserverSyncAt: Date = .distantPast
    private var observerDebounceTask: Task<Void, Never>? = nil
    private var pendingObserverIncludesSleep: Bool = false
    private var pendingObserverIncludesWorkout: Bool = false
    private var pendingObserverResyncNeeded: Bool = false
    private var pendingObserverCompletions: [HKObserverQueryCompletionHandler] = []

    public init() {}

    // MARK: - 1. Authorization

    public func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw NSError(domain: "HealthKitManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "HealthKit no está disponible en este dispositivo."])
        }

        var readTypes: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKSeriesType.heartbeat(),
            HKSeriesType.workoutRoute()
        ]
        let qIds: [HKQuantityTypeIdentifier] = [
            .heartRateVariabilitySDNN,
            .restingHeartRate,
            .heartRate,
            .appleSleepingWristTemperature,
            .bodyTemperature,
            .respiratoryRate,
            .oxygenSaturation,
            .activeEnergyBurned,
            .basalEnergyBurned,
            .stepCount,
            .vo2Max,
            .heartRateRecoveryOneMinute,
            .bodyMass,
            .leanBodyMass,
            .bodyFatPercentage,
            .bloodPressureSystolic,
            .bloodPressureDiastolic,
            .environmentalAudioExposure,
            .timeInDaylight,
            .distanceWalkingRunning,
            .distanceCycling,
            .distanceSwimming,
            .appleExerciseTime,
            .cyclingSpeed,
            .cyclingPower,
            .cyclingCadence,
            .runningSpeed,
            .runningPower,
            .runningGroundContactTime,
            .runningVerticalOscillation,
            .runningStrideLength,
            .walkingAsymmetryPercentage
        ]
        for id in qIds {
            if let t = HKQuantityType.quantityType(forIdentifier: id) {
                readTypes.insert(t)
            }
        }
        if let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) {
            readTypes.insert(sleepType)
        }
        if let mindfulType = HKCategoryType.categoryType(forIdentifier: .mindfulSession) {
            readTypes.insert(mindfulType)
        }

        try await healthStore.requestAuthorization(toShare: [], read: readTypes)
        self.isAuthorized = true
        await setupBackgroundDeliveryAndObservers()
    }

    /// Re-registers HealthKit observer queries & background delivery on cold launch when the user
    /// previously granted HealthKit access (never prompts a UI sheet).
    public func restoreBackgroundObserversIfAuthorized() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        self.isAuthorized = true
        await setupBackgroundDeliveryAndObservers()
    }

    // MARK: - 2. Background Delivery & Observers

    public func setupBackgroundDeliveryAndObservers() async {
        guard isAuthorized else { return }

        if let s = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) {
            enableBackgroundDelivery(for: s, frequency: .immediate)
        }
        enableBackgroundDelivery(for: HKObjectType.workoutType(), frequency: .immediate)
        enableBackgroundDelivery(for: HKSeriesType.heartbeat(), frequency: .hourly)
        for id: HKQuantityTypeIdentifier in [
            .heartRateVariabilitySDNN,
            .restingHeartRate,
            .heartRate,
            .appleSleepingWristTemperature,
            .bodyTemperature,
            .respiratoryRate,
            .oxygenSaturation,
            .activeEnergyBurned,
            .stepCount
        ] {
            if let t = HKQuantityType.quantityType(forIdentifier: id) {
                enableBackgroundDelivery(for: t, frequency: .hourly)
            }
        }
        registerObservers()
    }

    private func enableBackgroundDelivery(for type: HKObjectType, frequency: HKUpdateFrequency) {
        healthStore.enableBackgroundDelivery(for: type, frequency: frequency) { _, _ in }
    }

    private func drainObserverCompletions() {
        let handlers = pendingObserverCompletions
        pendingObserverCompletions.removeAll(keepingCapacity: false)
        for handler in handlers {
            handler()
        }
    }

    private func registerObservers() {
        guard activeObserverQueries.isEmpty else { return }
        var observedTypes: [HKSampleType] = [
            HKObjectType.workoutType(),
            HKSeriesType.heartbeat()
        ]
        if let s = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) { observedTypes.append(s) }
        for id: HKQuantityTypeIdentifier in [
            .heartRateVariabilitySDNN,
            .restingHeartRate,
            .heartRate,
            .appleSleepingWristTemperature,
            .bodyTemperature,
            .respiratoryRate,
            .oxygenSaturation,
            .activeEnergyBurned,
            .stepCount
        ] {
            if let t = HKQuantityType.quantityType(forIdentifier: id) { observedTypes.append(t) }
        }

        for sampleType in observedTypes {
            let isSleepTrigger = (sampleType.identifier == HKCategoryTypeIdentifier.sleepAnalysis.rawValue)
            let isWorkoutTrigger = (sampleType == HKObjectType.workoutType())
            let query = HKObserverQuery(sampleType: sampleType, predicate: nil) { [weak self] _, completionHandler, error in
                guard error == nil else {
                    completionHandler()
                    return
                }
                Task { @MainActor [weak self] in
                    guard let self else {
                        completionHandler()
                        return
                    }
                    // M2: Retain completionHandler until the debounced sync actually finishes so background
                    // watchOS wakes keep HealthKit background execution budget until data is persisted!
                    if isSleepTrigger {
                        self.pendingObserverIncludesSleep = true
                    }
                    if isWorkoutTrigger {
                        self.pendingObserverIncludesWorkout = true
                    }
                    self.pendingObserverCompletions.append(completionHandler)
                    self.scheduleTrailingObserverSync()
                }
            }
            healthStore.execute(query)
            activeObserverQueries.append(query)
        }
    }

    private func scheduleTrailingObserverSync() {
        if isSyncing {
            pendingObserverResyncNeeded = true
            return
        }
        let fastWorkout = pendingObserverIncludesWorkout
        observerDebounceTask?.cancel()
        observerDebounceTask = Task { @MainActor [weak self] in
            let delayNs: UInt64 = fastWorkout ? 450_000_000 : 2_500_000_000
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, let self else { return }
            if self.isSyncing {
                self.pendingObserverResyncNeeded = true
                return
            }
            let needsTwoDays = self.pendingObserverIncludesSleep
            self.pendingObserverIncludesSleep = false
            self.pendingObserverIncludesWorkout = false
            self.pendingObserverResyncNeeded = false
            self.lastObserverSyncAt = Date()
            if needsTwoDays {
                let batch = await self.syncRecentDays(days: 2)
                if !batch.isEmpty {
                    self.latestObserverBatch = batch
                    self.latestSnapshot = batch.last
                }
            } else {
                if let snap = await self.syncLatestMetrics() {
                    self.latestObserverBatch = [snap]
                }
            }
            self.drainObserverCompletions()
        }
    }

    private func flushPendingObserverResyncIfNeeded() {
        if pendingObserverResyncNeeded {
            pendingObserverResyncNeeded = false
            scheduleTrailingObserverSync()
        } else {
            drainObserverCompletions()
        }
    }

    // MARK: - 3. Single-Day, Incremental & Multi-Day History Sync (Zero Fabricated Defaults!)

    @discardableResult
    public func syncLatestMetrics() async -> DailyHealthSnapshot? {
        guard isAuthorized else { return nil }
        self.isSyncing = true
        defer {
            self.isSyncing = false
            self.flushPendingObserverResyncIfNeeded()
        }

        let startOfToday = Calendar.current.startOfDay(for: Date())
        let snapshot = await fetchDailySnapshot(for: startOfToday)
        self.latestSnapshot = snapshot
        self.lastSyncTimestamp = Date()
        return snapshot
    }

    /// Fast incremental multi-day sync (e.g., last 3 days on foreground resume / pull-to-refresh).
    public func syncRecentDays(days: Int = 3) async -> [DailyHealthSnapshot] {
        await syncHistoryDays(days: max(1, min(days, 14)))
    }

    public func syncHistoryDays(days: Int = 60) async -> [DailyHealthSnapshot] {
        guard isAuthorized else { return [] }
        self.isSyncing = true
        defer {
            self.isSyncing = false
            self.flushPendingObserverResyncIfNeeded()
        }

        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        var targets: [(index: Int, date: Date, includeRoutes: Bool)] = []
        targets.reserveCapacity(days)

        for (idx, back) in (0..<days).reversed().enumerated() {
            if let targetDay = cal.date(byAdding: .day, value: -back, to: todayStart) {
                // Only eager-load heavy GPS workout routes for the last 3 days; older workouts hydrate lazily on open!
                targets.append((idx, targetDay, back < 3))
            }
        }
        guard !targets.isEmpty else { return [] }

        // Bounded concurrency (4 days in flight) cuts 60-day sync time dramatically without overwhelming healthd
        let maxConcurrent = 4
        var collected: [(Int, DailyHealthSnapshot)] = []
        collected.reserveCapacity(targets.count)

        await withTaskGroup(of: (Int, DailyHealthSnapshot).self) { group in
            var nextIdx = 0
            let initialCount = min(maxConcurrent, targets.count)
            while nextIdx < initialCount {
                let item = targets[nextIdx]
                nextIdx += 1
                group.addTask {
                    let snap = await self.fetchDailySnapshot(for: item.date, includeWorkoutRoutes: item.includeRoutes)
                    return (item.index, snap)
                }
            }
            while let finished = await group.next() {
                collected.append(finished)
                if nextIdx < targets.count {
                    let item = targets[nextIdx]
                    nextIdx += 1
                    group.addTask {
                        let snap = await self.fetchDailySnapshot(for: item.date, includeWorkoutRoutes: item.includeRoutes)
                        return (item.index, snap)
                    }
                }
            }
        }

        self.lastSyncTimestamp = Date()
        return collected.sorted { $0.0 < $1.0 }.map(\.1)
    }

    private struct DailyScalarMetrics: Sendable {
        let basalCals: Double?
        let vo2: Double?
        let hrr: Double?
        let weight: Double?
        let fat: Double?
        let lean: Double?
        let sysBp: Int?
        let diaBp: Int?
        let daylight: Int?
    }

    private func extractDailyScalarMetrics(dayStart: Date, dayEnd: Date) async -> DailyScalarMetrics {
        async let basalTask = querySumQuantity(.basalEnergyBurned, unit: .kilocalorie(), start: dayStart, end: dayEnd)
        async let vo2Task = queryMeanQuantity(.vo2Max, unit: HKUnit(from: "mL/kg*min"), start: dayStart, end: dayEnd)
        async let hrrTask = queryMeanQuantity(.heartRateRecoveryOneMinute, unit: HKUnit.count().unitDivided(by: .minute()), start: dayStart, end: dayEnd)
        async let weightTask = queryMeanQuantity(.bodyMass, unit: .gramUnit(with: .kilo), start: dayStart, end: dayEnd)
        async let fatTask = queryMeanQuantity(.bodyFatPercentage, unit: .percent(), start: dayStart, end: dayEnd)
        async let leanTask = queryMeanQuantity(.leanBodyMass, unit: .gramUnit(with: .kilo), start: dayStart, end: dayEnd)
        async let sysTask = queryMeanQuantity(.bloodPressureSystolic, unit: .millimeterOfMercury(), start: dayStart, end: dayEnd)
        async let diaTask = queryMeanQuantity(.bloodPressureDiastolic, unit: .millimeterOfMercury(), start: dayStart, end: dayEnd)
        async let daylightTask = querySumQuantity(.timeInDaylight, unit: .minute(), start: dayStart, end: dayEnd)

        let (basalCals, vo2, hrr, weight, rawFat, lean, rawSys, rawDia, rawDaylight) = await (
            basalTask, vo2Task, hrrTask, weightTask, fatTask, leanTask, sysTask, diaTask, daylightTask
        )
        return DailyScalarMetrics(
            basalCals: basalCals,
            vo2: vo2,
            hrr: hrr,
            weight: weight,
            fat: rawFat.map { $0 <= 1.0 ? $0 * 100.0 : $0 },
            lean: lean,
            sysBp: rawSys.map { Int($0.rounded()) },
            diaBp: rawDia.map { Int($0.rounded()) },
            daylight: rawDaylight.map { Int($0.rounded()) }
        )
    }

    public func fetchDailySnapshot(for targetDay: Date, includeWorkoutRoutes: Bool = true) async -> DailyHealthSnapshot {
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: targetDay)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!

        // 1. Primary sleep session + automatic naps (needed to scope nocturnal HRV, HR & vitals accurately)
        let (sleepSession, naps) = await extractSleepAndNaps(around: dayStart)

        // 2. Fetch HR first so every historical workout uses THAT SPECIFIC DAY's resting HR for Karvonen zones!
        let hrBundle = await extractHeartRates(sleepSession: sleepSession, targetDay: dayStart)
        let (hrData, sleepHrSamples, intradayHrSamples, daytimeMeanHr, latestWatchHrEpoch, latestHelioHrEpoch) = hrBundle
        let dayRestingHr: Double = {
            if hrData.restingHR > 25.0 { return hrData.restingHR }
            if hrData.sleepingMeanHR > 25.0 { return hrData.sleepingMeanHR }
            return configuredRestingHrBpm
        }()

        // 3. Run remaining independent physiological domain queries concurrently in parallel!
        async let hrvBundleTask = extractCombinedDayAndNightHRV(sleepSession: sleepSession, targetDay: dayStart)
        async let vitalsBundleTask = extractNocturnalVitals(sleepSession: sleepSession, targetDay: dayStart)
        async let activityBundleTask = extractDailyActivity(targetDay: dayStart, includeRoute: includeWorkoutRoutes, dayRestingHr: dayRestingHr)
        async let stepBucketsTask = extractFiveMinuteStepBuckets(for: dayStart)
        async let activeKcalBucketsTask = extractFiveMinuteActiveKcalBuckets(for: dayStart)
        async let watchActiveWearTask = extractLatestAppleWatchActiveEnergyEpoch(for: dayStart)
        async let scalarsTask = extractDailyScalarMetrics(dayStart: dayStart, dayEnd: dayEnd)

        let (hrvBundle, vitalsBundle, activityBundle, stepBuckets5m, activeKcalBuckets5m, latestWatchActiveEpoch, scalars) = await (
            hrvBundleTask, vitalsBundleTask, activityBundleTask, stepBucketsTask, activeKcalBucketsTask, watchActiveWearTask, scalarsTask
        )

        let (hrvData, sleepHrvSamples, daytimeHrvSamples, morningMindfulHrv) = hrvBundle
        let (vitalsData, sleepRespSamples, sleepSpo2Samples, daytimeRespSamples, daytimeSpo2Samples, sleepNoiseOver50) = vitalsBundle
        let (steps, cals, workouts) = activityBundle
        let latestWatchWearEpoch = [latestWatchHrEpoch, latestWatchActiveEpoch].compactMap { $0 }.max()
        let sleepFromHelio = (sleepSession?.sourceName == "Amazfit Helio Strap")
        let helioWorkouts = workouts.filter { w in
            let s = (w.sourceName ?? "").lowercased()
            return s.contains("zepp") || s.contains("helio") || s.contains("amazfit") || s.contains("huami")
        }
        let workoutFromHelio = !helioWorkouts.isEmpty
        let helioSleepEndEpoch: Double? = sleepFromHelio ? sleepSession?.endDate.timeIntervalSince1970 : nil
        let helioWorkoutEndEpoch: Double? = helioWorkouts.map { $0.endDate.timeIntervalSince1970 }.max()
        let latestHelioHealthKitEpoch = [latestHelioHrEpoch, helioSleepEndEpoch, helioWorkoutEndEpoch].compactMap { $0 }.max()
        let primaryWearableSourceLabel: String? = {
            if latestWatchWearEpoch != nil { return nil }
            if latestHelioHealthKitEpoch != nil || sleepFromHelio || workoutFromHelio {
                return "Amazfit Helio Strap"
            }
            return nil
        }()

        return DailyHealthSnapshot(
            day: dayStart,
            sleep: sleepSession,
            naps: naps,
            hrv: hrvData,
            heartRate: hrData,
            vitals: vitalsData,
            steps: steps,
            activeCalories: cals,
            basalCalories: scalars.basalCals,
            workouts: workouts,
            liveHeartRate: daytimeMeanHr,
            intradayHrSamples: intradayHrSamples,
            intradayStepBuckets5m: stepBuckets5m,
            intradayActiveKcalBuckets5m: activeKcalBuckets5m,
            intradayHrvSamples: daytimeHrvSamples,
            morningMindfulHrvSamples: morningMindfulHrv,
            sleepHrSamples: sleepHrSamples,
            sleepHrvSamples: sleepHrvSamples,
            sleepRespSamples: sleepRespSamples,
            sleepSpo2Samples: sleepSpo2Samples,
            daytimeRespSamples: daytimeRespSamples,
            daytimeSpo2Samples: daytimeSpo2Samples,
            vo2Max: scalars.vo2,
            hrRecoveryBpm: scalars.hrr,
            bodyWeightKg: scalars.weight,
            bodyFatPct: scalars.fat,
            leanMassKg: scalars.lean,
            systolicBp: scalars.sysBp,
            diastolicBp: scalars.diaBp,
            daylightMinutes: scalars.daylight,
            sleepNoiseOver50Db: sleepNoiseOver50,
            latestWatchWearEpoch: latestWatchWearEpoch,
            latestHelioHealthKitEpoch: latestHelioHealthKitEpoch,
            primaryWearableSourceLabel: primaryWearableSourceLabel
        )
    }

    // MARK: - 4. Sleep Session & Automatic Daytime Nap Detection with Interval Deduplication

    public func extractPrimarySleepSession(around targetDate: Date) async -> NightlySleepSession? {
        await extractSleepAndNaps(around: targetDate).primary
    }

    public func extractSleepAndNaps(around targetDate: Date) async -> (primary: NightlySleepSession?, naps: [DetectedNapSession]) {
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return (nil, []) }

        let cal = Calendar.current
        guard let windowStart = cal.date(byAdding: .hour, value: -10, to: targetDate),
              let windowEnd = cal.date(byAdding: .hour, value: 23, to: targetDate) else { return (nil, []) }

        let predicate = HKQuery.predicateForSamples(withStart: windowStart, end: windowEnd, options: [])
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        let samples: [HKCategorySample] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: sleepType, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sortDescriptor]) { _, results, _ in
                continuation.resume(returning: (results as? [HKCategorySample]) ?? [])
            }
            healthStore.execute(query)
        }
        guard !samples.isEmpty else { return (nil, []) }

        // Keep sleep belonging to this night + daytime naps on targetDate:
        // - Include pre-midnight evening blocks (>= 18:00 prev day)
        // - Exclude next-night bedtime blocks starting >= 21:30 on targetDate so next night's sleep never leaks in
        guard let prevEveningCutoff = cal.date(byAdding: .hour, value: -6, to: targetDate),
              let nextNightCutoff = cal.date(byAdding: .minute, value: 21 * 60 + 30, to: targetDate),
              let napMinStart = cal.date(byAdding: .hour, value: 9, to: targetDate),
              let primaryNextNightCutoff = cal.date(byAdding: .minute, value: 19 * 60 + 30, to: targetDate) else { return (nil, []) }
        // M2 defensive hygiene: exclude samples written into Apple Health by the official WHOOP app (`com.whoop.*`)
        // AND samples exported by Improving itself (`com.improving.helio.*` / own bundle ID) to prevent self-import echo loops!
        let daySamples = samples.filter {
            guard $0.endDate >= prevEveningCutoff && $0.startDate < nextNightCutoff else { return false }
            return !Self.isWhoopHealthKitSource($0)
        }
        guard !daySamples.isEmpty else { return (nil, []) }

        let isRealAsleepValue: (Int) -> Bool = { v in
            v == HKCategoryValueSleepAnalysis.asleepDeep.rawValue ||
            v == HKCategoryValueSleepAnalysis.asleepREM.rawValue ||
            v == HKCategoryValueSleepAnalysis.asleepCore.rawValue ||
            v == HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
        }

        // Prefer Apple Watch / Apple Health sources ONLY when they contain a genuine OVERNIGHT primary sleep duration (>= 120 min asleep,
        // ending >= midnight and starting before 19:30), so a long afternoon Apple Watch nap NEVER erases an overnight Amazfit Helio Strap sleep!
        let appleOvernightAsleep = daySamples.filter { s in
            let bundle = s.sourceRevision.source.bundleIdentifier.lowercased()
            let isApple = bundle.contains("apple") || s.device?.name?.localizedCaseInsensitiveContains("watch") == true
            guard isApple && isRealAsleepValue(s.value) else { return false }
            return s.startDate < napMinStart && s.endDate >= targetDate
        }
        let appleAsleepTotalMin = mergeMinutes(appleOvernightAsleep.map { ($0.startDate, $0.endDate) })
        let sourceFiltered: [HKCategorySample]
        if appleAsleepTotalMin >= 120.0 {
            sourceFiltered = daySamples.filter { s in
                let bundle = s.sourceRevision.source.bundleIdentifier.lowercased()
                return bundle.contains("apple") || s.device?.name?.localizedCaseInsensitiveContains("watch") == true
            }
        } else {
            // Must have at least one genuine asleep sample from any source (strictly ignore inBed-only / awake-only days!)
            guard daySamples.contains(where: { isRealAsleepValue($0.value) }) else { return (nil, []) }
            sourceFiltered = daySamples
        }

        // Cluster contiguous sleep blocks (gap <= 90 min)
        let sortedByStart = sourceFiltered.sorted { $0.startDate < $1.startDate }
        var clusters: [[HKCategorySample]] = []
        var currentCluster: [HKCategorySample] = []
        var currentEnd: Date = .distantPast
        for s in sortedByStart where s.endDate > s.startDate {
            if currentCluster.isEmpty {
                currentCluster = [s]
                currentEnd = s.endDate
            } else if s.startDate.timeIntervalSince(currentEnd) <= 90 * 60 {
                currentCluster.append(s)
                if s.endDate > currentEnd { currentEnd = s.endDate }
            } else {
                clusters.append(currentCluster)
                currentCluster = [s]
                currentEnd = s.endDate
            }
        }
        if !currentCluster.isEmpty { clusters.append(currentCluster) }

        // Helper to extract real asleep intervals + duration of a cluster
        func clusterAsleepInfo(_ cluster: [HKCategorySample]) -> (minutes: Double, start: Date, end: Date, source: String?)? {
            let asleep = cluster.filter { isRealAsleepValue($0.value) }
            guard !asleep.isEmpty else { return nil }
            let staged = asleep.filter { $0.value != HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue }
            let pool = staged.isEmpty ? asleep : staged
            let mins = mergeMinutes(pool.map { ($0.startDate, $0.endDate) })
            guard let s = pool.map(\.startDate).min(), let e = pool.map(\.endDate).max() else { return nil }
            let srcLabel: String? = pool.first.map { Self.isZeppOrHelioSource($0) ? "Amazfit Helio Strap" : $0.sourceRevision.source.name }
            return (mins, s, e, srcLabel)
        }

        // Keep ONLY genuine primary overnight clusters (>= 120 min asleep) whose asleep ends >= 00:00 of targetDate
        // and starts before 19:30 of targetDate. Short micro-sleeps / couch dozes (< 2h, e.g. 00:05–00:50 at 1 AM)
        // must NEVER unlock a daily Sleep % or Recovery % before a real primary sleep session is recorded!
        let overnightCandidates = clusters.enumerated().compactMap { idx, cluster -> (Int, [HKCategorySample], Double)? in
            guard let info = clusterAsleepInfo(cluster),
                  info.end >= targetDate,
                  info.start < primaryNextNightCutoff else { return nil }
            guard info.minutes >= 120.0 else { return nil }
            return (idx, cluster, info.minutes)
        }

        let bestPrimaryEntry = overnightCandidates.max { $0.2 < $1.2 }
        let primaryIdx = bestPrimaryEntry?.0

        // Extract genuine daytime naps from all non-primary clusters (15...210 min asleep, starting 09:00...21:00 on targetDate)
        var detectedNaps: [DetectedNapSession] = []
        for (idx, cluster) in clusters.enumerated() where idx != primaryIdx {
            guard let info = clusterAsleepInfo(cluster) else { continue }
            guard info.start >= napMinStart && info.start < nextNightCutoff else { continue }
            guard (15.0...210.0).contains(info.minutes) else { continue }
            detectedNaps.append(DetectedNapSession(
                startDate: info.start,
                endDate: info.end,
                asleepMinutes: Int(info.minutes.rounded()),
                sourceName: info.source
            ))
        }

        guard let cleanSamples = bestPrimaryEntry?.1 else {
            return (nil, detectedNaps)
        }

        var deepRanges: [(Date, Date)] = []
        var remRanges: [(Date, Date)] = []
        var coreRanges: [(Date, Date)] = []
        var unspecRanges: [(Date, Date)] = []
        var awakeRanges: [(Date, Date)] = []
        var inBedRanges: [(Date, Date)] = []
        var stageBlocks: [SleepStageSample] = []
        // Determine primary sleep device attribution from real ASLEEP stage samples first (NOT an earlier iPhone Sleep Schedule `inBed` block!)
        var sourceName: String? = cleanSamples.first(where: { $0.endDate > $0.startDate && isRealAsleepValue($0.value) }).map {
            Self.isZeppOrHelioSource($0) ? "Amazfit Helio Strap" : $0.sourceRevision.source.name
        }

        for s in cleanSamples where s.endDate > s.startDate {
            if sourceName == nil {
                sourceName = Self.isZeppOrHelioSource(s) ? "Amazfit Helio Strap" : s.sourceRevision.source.name
            }
            switch s.value {
            case HKCategoryValueSleepAnalysis.inBed.rawValue:
                inBedRanges.append((s.startDate, s.endDate))
            case HKCategoryValueSleepAnalysis.awake.rawValue:
                awakeRanges.append((s.startDate, s.endDate))
                stageBlocks.append(SleepStageSample(startDate: s.startDate, endDate: s.endDate, stageCode: 0))
            case HKCategoryValueSleepAnalysis.asleepREM.rawValue:
                remRanges.append((s.startDate, s.endDate))
                stageBlocks.append(SleepStageSample(startDate: s.startDate, endDate: s.endDate, stageCode: 1))
            case HKCategoryValueSleepAnalysis.asleepCore.rawValue:
                coreRanges.append((s.startDate, s.endDate))
                stageBlocks.append(SleepStageSample(startDate: s.startDate, endDate: s.endDate, stageCode: 2))
            case HKCategoryValueSleepAnalysis.asleepDeep.rawValue:
                deepRanges.append((s.startDate, s.endDate))
                stageBlocks.append(SleepStageSample(startDate: s.startDate, endDate: s.endDate, stageCode: 3))
            case HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue:
                unspecRanges.append((s.startDate, s.endDate))
            default:
                break
            }
        }

        let deepMin = mergeMinutes(deepRanges)
        let remMin = mergeMinutes(remRanges)
        let coreMin = mergeMinutes(coreRanges)
        let unspecMin = mergeMinutes(unspecRanges)
        let awakeMin = mergeMinutes(awakeRanges)

        let stagedAsleep = deepMin + remMin + coreMin
        let totalAsleep = stagedAsleep > 0 ? stagedAsleep : unspecMin
        guard totalAsleep >= 120.0 else { return (nil, detectedNaps) }

        // If a wearable (e.g. older Zepp export) wrote only `asleepUnspecified` without stage splits,
        // emit Core blocks for those asleep ranges so the sleep hypnogram still renders cleanly instead of blank.
        if stagedAsleep == 0 && !unspecRanges.isEmpty {
            for (uS, uE) in unspecRanges where uE > uS {
                stageBlocks.append(SleepStageSample(startDate: uS, endDate: uE, stageCode: 2))
            }
        }

        let allAsleep = stagedAsleep > 0 ? (deepRanges + remRanges + coreRanges) : unspecRanges
        guard let asleepStart = allAsleep.map(\.0).min(),
              let asleepEnd = allAsleep.map(\.1).max() else { return (nil, detectedNaps) }

        // Only keep InBed spans within 60m before falling asleep / 30m after waking (drops awake bedtime schedules)
        let nearInBed = inBedRanges.filter { $0.1 >= asleepStart.addingTimeInterval(-3600) && $0.0 <= asleepEnd.addingTimeInterval(1800) }
        let nearInBedMin = mergeMinutes(nearInBed)
        let inBedMin = max(nearInBedMin, totalAsleep + awakeMin)
        let overallStart = min(asleepStart, nearInBed.map(\.0).min() ?? asleepStart)
        let overallEnd = max(asleepEnd, awakeRanges.map(\.1).max() ?? asleepEnd)

        let latencyMin: Int? = {
            guard let ib = nearInBed.map(\.0).min(), asleepStart >= ib else { return nil }
            return min(Int((asleepStart.timeIntervalSince(ib) / 60.0).rounded()), 120)
        }()

        let efficiency = inBedMin > 0 ? min(100.0, (totalAsleep / inBedMin) * 100.0) : 0.0
        let restorative = totalAsleep > 0 ? min(100.0, ((deepMin + remMin) / totalAsleep) * 100.0) : 0.0

        let primary = NightlySleepSession(
            startDate: overallStart,
            endDate: overallEnd,
            inBedMinutes: inBedMin,
            totalAsleepMinutes: totalAsleep,
            deepMinutes: deepMin,
            remMinutes: remMin,
            coreMinutes: coreMin,
            awakeMinutes: awakeMin,
            latencyMinutes: latencyMin,
            efficiencyPct: efficiency,
            restorativePct: restorative,
            isPrimary: totalAsleep >= 120,
            sourceName: sourceName,
            stages: stageBlocks.sorted { $0.startDate < $1.startDate },
            asleepIntervals: allAsleep,
            awakeIntervals: awakeRanges,
            deepIntervals: deepRanges
        )
        return (primary, detectedNaps)
    }

    private func mergeMinutes(_ ranges: [(Date, Date)]) -> Double {
        guard !ranges.isEmpty else { return 0 }
        let sorted = ranges.sorted { $0.0 < $1.0 }
        var total: TimeInterval = 0
        var curS = sorted[0].0
        var curE = sorted[0].1
        for (s, e) in sorted.dropFirst() {
            if s <= curE {
                curE = max(curE, e)
            } else {
                total += max(curE.timeIntervalSince(curS), 0)
                curS = s
                curE = e
            }
        }
        total += max(curE.timeIntervalSince(curS), 0)
        return total / 60.0
    }

    // MARK: - 5. Configurable HRV Extraction (Bevel RMSSD vs WHOOP SWS RMSSD vs Apple Salud SDNN)

    private func extractHeartbeatSeriesRmssd(from s: Date, to e: Date) async -> [TimedHealthSample] {
        let hbType = HKSeriesType.heartbeat()
        let pred = HKQuery.predicateForSamples(withStart: s, end: e, options: [])
        let sortAsc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        let rawSeriesSamples: [HKHeartbeatSeriesSample] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: hbType, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sortAsc]) { _, res, _ in
                continuation.resume(returning: (res as? [HKHeartbeatSeriesSample]) ?? [])
            }
            healthStore.execute(q)
        }
        let seriesSamples = rawSeriesSamples.filter { !Self.isWhoopHealthKitSource($0) }
        guard !seriesSamples.isEmpty else { return [] }

        var results: [TimedHealthSample] = []
        results.reserveCapacity(seriesSamples.count)

        for sample in seriesSamples {
            let beats: [(TimeInterval, Bool)] = await withCheckedContinuation { continuation in
                var collected: [(TimeInterval, Bool)] = []
                var resumed = false
                let q = HKHeartbeatSeriesQuery(heartbeatSeries: sample) { _, timeSinceStart, precededByGap, done, error in
                    if error == nil && timeSinceStart >= 0 && !(done && collected.isEmpty && timeSinceStart == 0) {
                        if let lastT = collected.last?.0, abs(timeSinceStart - lastT) < 0.001 {
                            // Ignore duplicate terminal timestamp
                        } else {
                            collected.append((timeSinceStart, precededByGap))
                        }
                    }
                    if (done || error != nil) && !resumed {
                        resumed = true
                        continuation.resume(returning: collected)
                    }
                }
                healthStore.execute(q)
            }
            if let detail = Self.computeBeatSeriesRmssdDetailed(beats: beats) {
                results.append(TimedHealthSample(date: sample.endDate, value: detail.rmssd, cleanPairCount: detail.cleanPairCount))
            }
        }
        return results
    }

    /// Computes true beat-to-beat RMSSD (ms) from raw `HKHeartbeatSeriesQuery` beats,
    /// splitting across sensor gaps (`precededByGap`) and applying Lipponen & Tarvainen (2019) / Kubios
    /// adaptive quartile-deviation artifact filtering (`5.2 * QD`) so ectopic/missed beats are rejected
    /// WITHOUT clipping genuine high-HRV respiratory sinus arrhythmia (> 90 ms) in fit athletes!
    nonisolated public static func computeBeatSeriesRmssd(beats: [(TimeInterval, Bool)]) -> Double? {
        computeBeatSeriesRmssdDetailed(beats: beats)?.rmssd
    }

    nonisolated public static func computeBeatSeriesRmssdDetailed(beats: [(TimeInterval, Bool)]) -> (rmssd: Double, cleanPairCount: Int)? {
        guard beats.count >= 6 else { return nil }
        var segments: [[Double]] = []
        var cur: [Double] = []
        var prevTime: TimeInterval? = nil

        for (t, gap) in beats {
            if gap {
                if !cur.isEmpty { segments.append(cur); cur = [] }
                prevTime = t
                continue
            }
            if let p = prevTime {
                let rrMs = (t - p) * 1000.0
                if (300.0...2000.0).contains(rrMs) {
                    cur.append(rrMs)
                } else if !cur.isEmpty {
                    segments.append(cur)
                    cur = []
                }
            }
            prevTime = t
        }
        if !cur.isEmpty { segments.append(cur) }

        let allValid = segments.flatMap { $0 }
        guard allValid.count >= 5 else { return nil }
        let sortedAll = allValid.sorted()
        let globalMedRR = sortedAll.count % 2 == 1
            ? sortedAll[sortedAll.count / 2]
            : (sortedAll[sortedAll.count / 2 - 1] + sortedAll[sortedAll.count / 2]) / 2.0

        func sortedQuantile(_ s: [Double], _ q: Double) -> Double {
            guard !s.isEmpty else { return 0 }
            let pos = q * Double(s.count - 1)
            let lo = Int(floor(pos))
            let hi = min(lo + 1, s.count - 1)
            let frac = pos - Double(lo)
            return s[lo] * (1.0 - frac) + s[hi] * frac
        }

        // Lipponen & Tarvainen (2019) Eq. 1 & 2: 11-beat rolling median (~2 breath cycles) + 5.2 * QD thresholds
        var signedDiffs: [Double] = []
        var localDevs: [Double] = []
        var localMedsPerSeg: [[Double]] = []
        localMedsPerSeg.reserveCapacity(segments.count)

        for seg in segments {
            var lmeds: [Double] = []
            lmeds.reserveCapacity(seg.count)
            for idx in 0..<seg.count {
                let rr = seg[idx]
                let lo = max(0, idx - 5)
                let hi = min(seg.count - 1, idx + 5)
                let localSlice = seg[lo...hi].sorted()
                let lm = localSlice.count >= 5 ? localSlice[localSlice.count / 2] : globalMedRR
                lmeds.append(lm)
                localDevs.append(rr - lm)
                if idx > 0 {
                    signedDiffs.append(rr - seg[idx - 1])
                }
            }
            localMedsPerSeg.append(lmeds)
        }
        guard signedDiffs.count >= 4 else { return nil }

        let sDrr = signedDiffs.sorted()
        let qdDrr = 0.5 * (sortedQuantile(sDrr, 0.75) - sortedQuantile(sDrr, 0.25))
        let th1 = min(max(5.2 * qdDrr, 150.0), globalMedRR * 0.40, 480.0)

        let sMrr = localDevs.sorted()
        let qdMrr = 0.5 * (sortedQuantile(sMrr, 0.75) - sortedQuantile(sMrr, 0.25))
        let th2 = min(max(5.2 * qdMrr, globalMedRR * 0.22), globalMedRR * 0.35)
        let maxGlobalDev = min(max(th2 * 1.25, globalMedRR * 0.30), globalMedRR * 0.45)

        var sqSum = 0.0
        var count = 0
        for (segIdx, seg) in segments.enumerated() {
            let lmeds = localMedsPerSeg[segIdx]
            var prevClean: Double? = nil
            for idx in 0..<seg.count {
                let rr = seg[idx]
                let lm = lmeds[idx]
                guard abs(rr - lm) <= th2 && abs(rr - globalMedRR) <= maxGlobalDev else {
                    prevClean = nil
                    continue
                }
                if let p = prevClean {
                    let d = abs(rr - p)
                    if d <= th1 {
                        sqSum += d * d
                        count += 1
                    }
                }
                prevClean = rr
            }
        }
        guard count >= 4 else { return nil }
        let rmssd = sqrt(sqSum / Double(count))
        return (3.0...350.0).contains(rmssd) ? (rmssd, count) : nil
    }

    /// Beat-quality-weighted log-normal geometric mean with MAD outlier rejection in log-space:
    /// Full 50-beat Watch strips receive higher weight than fragmented 12-beat strips after optical dropouts.
    nonisolated public static func aggregateWeightedHrv(_ samples: [TimedHealthSample]) -> Double {
        let valid = samples.filter { (3.0...350.0).contains($0.value) && $0.value.isFinite }
        guard !valid.isEmpty else { return 0 }
        let entries: [(ln: Double, weight: Double)] = valid.map { s in
            let w = Double(min(max(s.cleanPairCount ?? 30, 8), 75))
            return (log(s.value), w)
        }
        if entries.count < 4 {
            let wSum = entries.reduce(0.0) { $0 + $1.weight }
            let lnMean = entries.reduce(0.0) { $0 + $1.ln * $1.weight } / max(wSum, 1.0)
            return exp(lnMean)
        }
        let sortedLn = entries.map(\.ln).sorted()
        let med = sortedLn.count % 2 == 1 ? sortedLn[sortedLn.count / 2] : (sortedLn[sortedLn.count / 2 - 1] + sortedLn[sortedLn.count / 2]) / 2.0
        let absDevs = sortedLn.map { abs($0 - med) }.sorted()
        let mad = absDevs.count % 2 == 1 ? absDevs[absDevs.count / 2] : (absDevs[absDevs.count / 2 - 1] + absDevs[absDevs.count / 2]) / 2.0
        let sigma = max(1.4826 * mad, 0.16)
        let cleaned = entries.filter { abs($0.ln - med) <= 2.8 * sigma }
        let pool = cleaned.isEmpty ? entries : cleaned
        let wSum = pool.reduce(0.0) { $0 + $1.weight }
        let lnMean = pool.reduce(0.0) { $0 + $1.ln * $1.weight } / max(wSum, 1.0)
        return exp(lnMean)
    }

    /// Robust sleeping HR aggregator that strips transient micro-arousal HR spikes before averaging.
    private func robustTrimmedMeanHr(_ values: [Double]) -> Double {
        let valid = values.filter { (28.0...160.0).contains($0) && $0.isFinite }
        guard !valid.isEmpty else { return 0 }
        if valid.count < 4 {
            return valid.reduce(0, +) / Double(valid.count)
        }
        let sorted = valid.sorted()
        let med = sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2.0
        let absDevs = sorted.map { abs($0 - med) }.sorted()
        let mad = absDevs.count % 2 == 1 ? absDevs[absDevs.count / 2] : (absDevs[absDevs.count / 2 - 1] + absDevs[absDevs.count / 2]) / 2.0
        let upperBound = med + max(2.2 * 1.4826 * mad, 7.0)
        let lowerBound = med - max(2.5 * 1.4826 * mad, 8.0)
        let cleaned = valid.filter { $0 >= lowerBound && $0 <= upperBound }
        let pool = cleaned.isEmpty ? valid : cleaned
        return pool.reduce(0, +) / Double(pool.count)
    }

    private func queryMindfulIntervals(from s: Date, to e: Date) async -> [(Date, Date)] {
        guard let mindfulType = HKCategoryType.categoryType(forIdentifier: .mindfulSession) else { return [] }
        let pred = HKQuery.predicateForSamples(withStart: s, end: e, options: [])
        let sortAsc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let samples: [HKCategorySample] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: mindfulType, predicate: pred, limit: 20, sortDescriptors: [sortAsc]) { _, res, _ in
                continuation.resume(returning: (res as? [HKCategorySample]) ?? [])
            }
            healthStore.execute(q)
        }
        return samples.map { ($0.startDate.addingTimeInterval(-60), $0.endDate.addingTimeInterval(120)) }
    }

    /// Tagged HealthKit SDNN/HRV sample carrying source classification so Amazfit Helio Strap / Zepp
    /// (and third-party Helio bridges like ZeppSync / LeibFit / Shortcuts) never mix with native Apple Watch SDNN.
    public struct TaggedSdnnSample: Sendable {
        public let sample: TimedHealthSample
        public let isHelio: Bool
        public let isAppleWatch: Bool
        public let sourceKey: String

        public init(sample: TimedHealthSample, isHelio: Bool, isAppleWatch: Bool, sourceKey: String) {
            self.sample = sample
            self.isHelio = isHelio
            self.isAppleWatch = isAppleWatch
            self.sourceKey = sourceKey
        }
    }

    /// Selects the single densest non-Watch overnight HRV source (Zepp native, ZeppSync, LeibFit, Shortcuts bridge, etc.)
    /// while deduplicating samples stamped within 45 seconds of each other so sparse 3-point Zepp summaries never corrupt
    /// a dense 60–100+ point bridge curve (and 100% of native Zepp samples are preserved when no bridge is installed).
    public nonisolated static func selectDensestHelioOrBridgeHrvPool(
        from tagged: [TaggedSdnnSample],
        allowNonWatchBridge: Bool
    ) -> [TimedHealthSample] {
        let eligible = tagged.filter { item in
            if item.isHelio { return true }
            return allowNonWatchBridge && !item.isAppleWatch
        }
        guard !eligible.isEmpty else { return [] }

        var bySource: [String: (isHelio: Bool, samples: [TimedHealthSample])] = [:]
        for item in eligible {
            let key = item.sourceKey.isEmpty ? (item.isHelio ? "zepp" : "bridge") : item.sourceKey
            var entry = bySource[key] ?? (isHelio: item.isHelio, samples: [])
            entry.isHelio = entry.isHelio || item.isHelio
            entry.samples.append(item.sample)
            bySource[key] = entry
        }

        func dedupeByMinute(_ list: [TimedHealthSample]) -> [TimedHealthSample] {
            let sorted = list.sorted { $0.date < $1.date }
            var out: [TimedHealthSample] = []
            out.reserveCapacity(sorted.count)
            for s in sorted {
                if let last = out.last, abs(s.date.timeIntervalSince(last.date)) < 45.0 {
                    continue
                }
                out.append(s)
            }
            return out
        }

        var bestSamples: [TimedHealthSample] = []
        var bestIsHelio = false
        for entry in bySource.values {
            let cleaned = dedupeByMinute(entry.samples)
            if cleaned.count > bestSamples.count || (cleaned.count == bestSamples.count && entry.isHelio && !bestIsHelio) {
                bestSamples = cleaned
                bestIsHelio = entry.isHelio
            }
        }
        return bestSamples
    }

    private func querySdnnSamplesTagged(from s: Date, to e: Date) async -> [TaggedSdnnSample] {
        guard let hrvType = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN) else { return [] }
        let msUnit = HKUnit.secondUnit(with: .milli)
        let sortAsc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let pred = HKQuery.predicateForSamples(withStart: s, end: e, options: [])
        let samples: [HKQuantitySample] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: hrvType, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sortAsc]) { _, res, _ in
                continuation.resume(returning: (res as? [HKQuantitySample]) ?? [])
            }
            healthStore.execute(q)
        }
        return samples.compactMap { sample in
            guard !Self.isWhoopHealthKitSource(sample) else { return nil }
            let v = sample.quantity.doubleValue(for: msUnit)
            guard (3.0...350.0).contains(v) else { return nil }
            let srcKey = sample.sourceRevision.source.bundleIdentifier.lowercased()
            return TaggedSdnnSample(
                sample: TimedHealthSample(date: sample.startDate, value: v),
                isHelio: Self.isZeppOrHelioSource(sample),
                isAppleWatch: Self.isAppleWatchSample(sample),
                sourceKey: srcKey
            )
        }
    }

    /// Single-pass combined daytime + nocturnal HRV & Mindfulness extractor:
    /// Queries `HKHeartbeatSeriesQuery` and `mindfulSession` ONCE per day across the unified night+day span
    /// instead of repeating overlapping beat-by-beat queries in separate daytime & nocturnal passes!
    private func extractCombinedDayAndNightHRV(
        sleepSession: NightlySleepSession?,
        targetDay: Date
    ) async -> (ProcessedNightlyHRV, [TimedHealthSample], [TimedHealthSample], [TimedHealthSample]) {
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: targetDay)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!
        let nowDate = Date()
        let isTodayPreSleepMadrugada = sleepSession == nil
            && cal.isDate(targetDay, inSameDayAs: nowDate)
            && cal.component(.hour, from: nowDate) < 6
        let fallbackNoctStart = cal.date(byAdding: .hour, value: -2, to: dayStart) ?? dayStart
        let combinedStart: Date = {
            if let sl = sleepSession {
                return min(dayStart, sl.startDate.addingTimeInterval(-30 * 60))
            }
            return isTodayPreSleepMadrugada ? dayStart : min(dayStart, fallbackNoctStart)
        }()
        let combinedEnd: Date = {
            if let sl = sleepSession {
                return max(dayEnd, sl.endDate.addingTimeInterval(60 * 60))
            }
            return dayEnd
        }()

        let selectedMethod = hrvCalculationMethod
        let sleepIsFromHelio = (sleepSession?.sourceName == "Amazfit Helio Strap")

        // Fetch mindful spans and primary HRV stream ONCE concurrently!
        async let mindfulAllTask = queryMindfulIntervals(from: combinedStart.addingTimeInterval(-300), to: combinedEnd)
        let unifiedRmssd: [TimedHealthSample]?
        let unifiedSdnnTagged: [TaggedSdnnSample]?
        if selectedMethod == .appleHealth {
            unifiedRmssd = nil
            unifiedSdnnTagged = await querySdnnSamplesTagged(from: combinedStart, to: combinedEnd)
        } else if sleepIsFromHelio {
            // Helio Strap nights: always prefetch tagged Zepp RMSSD alongside any Watch heartbeat series so zero Helio readings are missed!
            async let rmssdTask = extractHeartbeatSeriesRmssd(from: combinedStart, to: combinedEnd)
            async let sdnnTask = querySdnnSamplesTagged(from: combinedStart, to: combinedEnd)
            let (rmssd, sdnn) = await (rmssdTask, sdnnTask)
            unifiedRmssd = rmssd
            unifiedSdnnTagged = sdnn
        } else {
            let rmssd = await extractHeartbeatSeriesRmssd(from: combinedStart, to: combinedEnd)
            unifiedRmssd = rmssd
            // Only eager-fetch SDNN fallback when beat-to-beat RMSSD is completely empty; otherwise keep nil so nocturnal fallback can query lazily if needed
            unifiedSdnnTagged = rmssd.isEmpty ? await querySdnnSamplesTagged(from: combinedStart, to: combinedEnd) : nil
        }
        let allMindfulSpans = await mindfulAllTask

        // 1. Daytime HRV (strictly inside [dayStart, dayEnd) and strictly OUTSIDE the full sleep interval [start-60s, end+60s]).
        //    CRITICAL FIX: never use `!isDuringAsleep` here — a single intra-sleep awake micro-arousal RMSSD or pre-sleep 01:00 RMSSD
        //    used to mark `awakeRmssd` non-empty and skip ALL post-wake daytime SDNN/Zepp readings!
        //    Evaluate pre-sleep and post-wake windows independently, falling back to / gap-filling with SDNN when beat series are absent.
        let rmssdList = unifiedRmssd ?? []
        let excludeFullSleep: ([TimedHealthSample]) -> [TimedHealthSample] = { list in
            let inDay = list.filter { $0.date >= dayStart && $0.date < dayEnd }
            if let sl = sleepSession {
                let sPad = sl.startDate.addingTimeInterval(-60)
                let ePad = sl.endDate.addingTimeInterval(60)
                return inDay.filter { $0.date < sPad || $0.date > ePad }
            }
            return inDay
        }
        let awakeRmssd = excludeFullSleep(rmssdList)
        let postWakeRmssd: [TimedHealthSample] = {
            if let sl = sleepSession {
                let ePad = sl.endDate.addingTimeInterval(60)
                return awakeRmssd.filter { $0.date > ePad }
            }
            return awakeRmssd
        }()
        let sdnnAwakePool: [TimedHealthSample] = {
            if let preSdnn = unifiedSdnnTagged {
                return excludeFullSleep(preSdnn.map(\.sample))
            }
            // Fetch daytime SDNN lazily whenever post-wake RMSSD is empty or sparse (< 2 readings)
            // so Watch/Helio days where HealthKit logged SDNN without HKHeartbeatSeriesSample NEVER lose daytime HRV!
            return []
        }()
        let resolvedSdnnAwake: [TimedHealthSample]
        if unifiedSdnnTagged == nil && selectedMethod != .appleHealth && postWakeRmssd.count < 2 {
            let lazyDaySdnn = (await querySdnnSamplesTagged(from: dayStart, to: dayEnd)).map(\.sample)
            resolvedSdnnAwake = excludeFullSleep(lazyDaySdnn)
        } else {
            resolvedSdnnAwake = sdnnAwakePool
        }

        let daytimeOnly: [TimedHealthSample] = {
            if awakeRmssd.isEmpty {
                return resolvedSdnnAwake
            }
            if resolvedSdnnAwake.isEmpty {
                return awakeRmssd
            }
            // Preserve RMSSD wherever present, and fill uncovered waking slots (> 10 min from any RMSSD sample) from SDNN!
            var merged = awakeRmssd
            for s in resolvedSdnnAwake {
                let nearExisting = awakeRmssd.contains { abs($0.date.timeIntervalSince(s.date)) <= 600 }
                if !nearExisting {
                    merged.append(s)
                }
            }
            return merged.sorted { $0.date < $1.date }
        }()
        let primaryDayPool = (!rmssdList.isEmpty ? rmssdList : (unifiedSdnnTagged ?? []).map(\.sample)).filter { $0.date >= dayStart && $0.date < dayEnd }

        // 2. Post-wake Mindfulness ("Respirar") samples sliced from single mindful query
        let mWinStart: Date
        let mWinEnd: Date
        if let sl = sleepSession {
            mWinStart = sl.endDate.addingTimeInterval(-300)
            mWinEnd = sl.endDate.addingTimeInterval(75 * 60)
        } else {
            mWinStart = cal.date(byAdding: .hour, value: 5, to: dayStart) ?? dayStart
            mWinEnd = cal.date(byAdding: .hour, value: 11, to: dayStart) ?? dayStart
        }
        let morningSpans = allMindfulSpans.filter { $0.1 >= mWinStart && $0.0 <= mWinEnd }
        var morningMindfulHrv: [TimedHealthSample] = []
        if !morningSpans.isEmpty {
            morningMindfulHrv = primaryDayPool.filter { sample in
                morningSpans.contains { sample.date >= $0.0 && sample.date <= $0.1 }
            }
        }

        // 3. Nocturnal HRV using the already-fetched RMSSD/SDNN & mindful spans (zero duplicate queries!)
        let (hrvData, sleepHrvSamples) = await extractNocturnalHRV(
            sleepSession: sleepSession,
            targetDay: dayStart,
            morningMindfulHrv: morningMindfulHrv,
            prefetchedRmssd: unifiedRmssd,
            prefetchedSdnnTagged: unifiedSdnnTagged,
            prefetchedMindfulSpans: allMindfulSpans
        )
        return (hrvData, sleepHrvSamples, daytimeOnly, morningMindfulHrv)
    }

    /// Aggregates 5-minute step buckets via a single fast `HKStatisticsCollectionQuery` for Stress motion filtering!
    private func extractFiveMinuteStepBuckets(for targetDay: Date) async -> [Int: Int] {
        guard let stepType = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return [:] }
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: targetDay)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!
        let timePred = HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd, options: .strictStartDate)
        let pred = excludingOwnSourcePredicate(from: timePred)
        var interval = DateComponents()
        interval.minute = 5

        return await withCheckedContinuation { continuation in
            let q = HKStatisticsCollectionQuery(
                quantityType: stepType,
                quantitySamplePredicate: pred,
                options: .cumulativeSum,
                anchorDate: dayStart,
                intervalComponents: interval
            )
            q.initialResultsHandler = { _, results, _ in
                guard let results else {
                    continuation.resume(returning: [:])
                    return
                }
                var out: [Int: Int] = [:]
                results.enumerateStatistics(from: dayStart, to: dayEnd) { stats, _ in
                    guard stats.startDate < dayEnd else { return }
                    if let sum = stats.sumQuantity()?.doubleValue(for: .count()), sum > 0 {
                        let c = cal.dateComponents([.hour, .minute], from: stats.startDate)
                        let mod = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                        let bin = min(max(mod / 5, 0), 287)
                        out[bin] = Int(sum.rounded())
                    }
                }
                continuation.resume(returning: out)
            }
            healthStore.execute(q)
        }
    }

    /// Aggregates 5-minute active energy buckets (kcal) via a single fast `HKStatisticsCollectionQuery`
    /// so non-step physical exertion (stairs, carrying weight, chores, unlogged cycling) isn't misread as autonomic stress!
    private func extractFiveMinuteActiveKcalBuckets(for targetDay: Date) async -> [Int: Double] {
        guard let activeType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) else { return [:] }
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: targetDay)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!
        let timePred = HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd, options: .strictStartDate)
        let pred = excludingOwnSourcePredicate(from: timePred)
        var interval = DateComponents()
        interval.minute = 5

        return await withCheckedContinuation { continuation in
            let q = HKStatisticsCollectionQuery(
                quantityType: activeType,
                quantitySamplePredicate: pred,
                options: .cumulativeSum,
                anchorDate: dayStart,
                intervalComponents: interval
            )
            q.initialResultsHandler = { _, results, _ in
                guard let results else {
                    continuation.resume(returning: [:])
                    return
                }
                var out: [Int: Double] = [:]
                results.enumerateStatistics(from: dayStart, to: dayEnd) { stats, _ in
                    guard stats.startDate < dayEnd else { return }
                    if let sum = stats.sumQuantity()?.doubleValue(for: .kilocalorie()), sum > 0.5 {
                        let c = cal.dateComponents([.hour, .minute], from: stats.startDate)
                        let mod = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                        let bin = min(max(mod / 5, 0), 287)
                        out[bin] = sum
                    }
                }
                continuation.resume(returning: out)
            }
            healthStore.execute(q)
        }
    }

    private func extractNocturnalHRV(
        sleepSession: NightlySleepSession?,
        targetDay: Date,
        morningMindfulHrv: [TimedHealthSample] = [],
        prefetchedRmssd: [TimedHealthSample]? = nil,
        prefetchedSdnnTagged: [TaggedSdnnSample]? = nil,
        prefetchedMindfulSpans: [(Date, Date)]? = nil
    ) async -> (ProcessedNightlyHRV, [TimedHealthSample]) {
        let cal = Calendar.current
        let selectedMethod = hrvCalculationMethod

        func getRmssd(from s: Date, to e: Date) async -> [TimedHealthSample] {
            if let pre = prefetchedRmssd {
                return pre.filter { $0.date >= s && $0.date <= e }
            }
            return await extractHeartbeatSeriesRmssd(from: s, to: e)
        }

        // Tagged SDNN query distinguishing Amazfit Helio Strap / Zepp / bridge samples (RMSSD written
        // into Apple Health's SDNN slot) from native Apple Watch SDNN so the two metrics NEVER mix!
        func querySdnnTagged(from s: Date, to e: Date) async -> [TaggedSdnnSample] {
            if let pre = prefetchedSdnnTagged {
                return pre.filter { $0.sample.date >= s && $0.sample.date <= e }
            }
            return await querySdnnSamplesTagged(from: s, to: e)
        }

        // Zepp / Amazfit Helio Strap computes RMSSD overnight and writes discrete or wake-stamped samples into
        // Apple Health's SDNN slot. Prefer samples strictly inside `[startDate, endDate]` (excluding awake intervals
        // when dense) so post-wake +60m awake readings NEVER drag down overnight HRV; fall back to `[-30m, +60m]`
        // ONLY when the strict in-sleep window is empty (single wake-stamped Zepp nightly summary)!
        func queryZeppSleepSummaryRmssd(for sl: NightlySleepSession, allowNonWatchBridge: Bool) async -> [TimedHealthSample] {
            let winStart = sl.startDate.addingTimeInterval(-30 * 60)
            let winEnd = sl.endDate.addingTimeInterval(60 * 60)
            let tagged = (await querySdnnTagged(from: winStart, to: winEnd)).filter { item in
                !isDuringBedMindfulness(item.sample.date)
            }
            let allPool = Self.selectDensestHelioOrBridgeHrvPool(from: tagged, allowNonWatchBridge: allowNonWatchBridge)
            guard allPool.count >= 2 else { return allPool }
            let inSleepStrict = allPool.filter { $0.date >= sl.startDate && $0.date <= sl.endDate }
            guard !inSleepStrict.isEmpty else { return allPool }
            let asleepOnly = inSleepStrict.filter { sl.isDuringAsleep($0.date, toleranceSec: 60) }
            return asleepOnly.count >= 4 ? asleepOnly : inSleepStrict
        }

        /// Separates Helio/Zepp/bridge RMSSD samples from Apple Watch SDNN samples so they are NEVER averaged together.
        /// Returns `(samples, isHelioRmssd)`.
        func resolveSourceCleanSdnnPool(
            _ tagged: [TaggedSdnnSample],
            preferHelio: Bool
        ) -> (samples: [TimedHealthSample], isHelioRmssd: Bool) {
            let helioOnly = Self.selectDensestHelioOrBridgeHrvPool(from: tagged, allowNonWatchBridge: preferHelio)
            let watchOrOther = tagged.filter { !$0.isHelio && ($0.isAppleWatch || !preferHelio) }.map(\.sample)
            if preferHelio && !helioOnly.isEmpty {
                return (helioOnly, true)
            }
            if !watchOrOther.isEmpty {
                return (watchOrOther, false)
            }
            if !helioOnly.isEmpty {
                return (helioOnly, true)
            }
            return ([], false)
        }

        // All samples across sleep (for overnight HRV chart) and active anchor pool (for the nightly headline value)
        var sleepChartSamples: [TimedHealthSample] = []
        var anchorSamples: [TimedHealthSample] = []
        var weightedOverrideMs: Double? = nil
        var methodLabel = selectedMethod.shortLabel

        // Exclude guided-breathing Mindfulness sessions during bed/night from spontaneous sleeping HRV
        let nocturnalMindfulSpans: [(Date, Date)]
        if let sl = sleepSession {
            let mS = sl.startDate.addingTimeInterval(-300)
            let mE = sl.endDate.addingTimeInterval(180)
            if let preM = prefetchedMindfulSpans {
                nocturnalMindfulSpans = preM.filter { $0.1 >= mS && $0.0 <= mE }
            } else {
                nocturnalMindfulSpans = await queryMindfulIntervals(from: mS, to: mE)
            }
        } else {
            nocturnalMindfulSpans = []
        }
        let isDuringBedMindfulness: (Date) -> Bool = { dt in
            nocturnalMindfulSpans.contains { dt >= $0.0 && dt <= $0.1 }
        }

        // Skip the 22:00–11:00 no-sleep fallback during early-morning hours (00:00–05:59) of TODAY when no
        // primary sleep session exists yet — avoids pulling yesterday's awake 22:00–01:00 HRV into today at 01:00 AM!
        let nowDate = Date()
        let isTodayPreSleepMadrugada = sleepSession == nil
            && cal.isDate(targetDay, inSameDayAs: nowDate)
            && cal.component(.hour, from: nowDate) < 6

        let sleepIsFromHelio = (sleepSession?.sourceName == "Amazfit Helio Strap")

        switch selectedMethod {
        case .appleHealth:
            // Apple Salud native SDNN (or Zepp/Helio RMSSD stored in HealthKit's SDNN slot — kept strictly separate!)
            if let sl = sleepSession {
                if sleepIsFromHelio {
                    // Capture ALL Helio/Zepp overnight readings across [start-15m, end+35m] (never drop brief awake/gap/post-wake stamps!)
                    let helioFull = await queryZeppSleepSummaryRmssd(for: sl, allowNonWatchBridge: sleepIsFromHelio)
                    if !helioFull.isEmpty {
                        sleepChartSamples = helioFull
                        anchorSamples = helioFull
                        weightedOverrideMs = Self.aggregateZeppSleepRmssdMean(helioFull.map(\.value))
                        methodLabel = "RMSSD · Helio Strap (Zepp)"
                    }
                }
                if anchorSamples.isEmpty {
                    let winStart = sl.startDate.addingTimeInterval(-120)
                    let winEnd = sl.endDate.addingTimeInterval(120)
                    let taggedSleep = (await querySdnnTagged(from: winStart, to: winEnd))
                        .filter { sl.isDuringAsleep($0.sample.date, toleranceSec: 90) && !isDuringBedMindfulness($0.sample.date) }
                    let resolved = resolveSourceCleanSdnnPool(taggedSleep, preferHelio: sleepIsFromHelio)
                    if !resolved.samples.isEmpty {
                        if resolved.isHelioRmssd {
                            let helioFull = await queryZeppSleepSummaryRmssd(for: sl, allowNonWatchBridge: sleepIsFromHelio)
                            let useHelio = helioFull.count >= resolved.samples.count ? helioFull : resolved.samples
                            sleepChartSamples = useHelio
                            anchorSamples = useHelio
                            weightedOverrideMs = Self.aggregateZeppSleepRmssdMean(useHelio.map(\.value))
                            methodLabel = "RMSSD · Helio Strap (Zepp)"
                        } else {
                            sleepChartSamples = resolved.samples
                            anchorSamples = resolved.samples
                            methodLabel = "SDNN · Estándar (Salud)"
                        }
                    } else {
                        let zeppSummary = await queryZeppSleepSummaryRmssd(for: sl, allowNonWatchBridge: sleepIsFromHelio)
                        if !zeppSummary.isEmpty {
                            sleepChartSamples = zeppSummary
                            anchorSamples = zeppSummary
                            weightedOverrideMs = Self.aggregateZeppSleepRmssdMean(zeppSummary.map(\.value))
                            methodLabel = "RMSSD · Helio Strap (Zepp)"
                        }
                    }
                }
            }
            if anchorSamples.isEmpty && sleepSession == nil && !isTodayPreSleepMadrugada {
                let dayStart = cal.startOfDay(for: targetDay)
                let noctStart = cal.date(byAdding: .hour, value: -2, to: dayStart) ?? dayStart
                let noctEnd = cal.date(byAdding: .minute, value: 390, to: dayStart) ?? dayStart
                let fallbackMindful: [(Date, Date)]
                if let prefetchedMindfulSpans {
                    fallbackMindful = prefetchedMindfulSpans.filter { $0.1 >= noctStart && $0.0 <= noctEnd }
                } else {
                    fallbackMindful = await queryMindfulIntervals(from: noctStart, to: noctEnd)
                }
                let taggedNoct = (await querySdnnTagged(from: noctStart, to: noctEnd)).filter { item in
                    !fallbackMindful.contains { item.sample.date >= $0.0 && item.sample.date <= $0.1 }
                }
                let resolved = resolveSourceCleanSdnnPool(taggedNoct, preferHelio: sleepIsFromHelio)
                if !resolved.samples.isEmpty {
                    anchorSamples = resolved.samples
                    sleepChartSamples = resolved.samples
                    if resolved.isHelioRmssd {
                        weightedOverrideMs = Self.aggregateLogNormalGeometricMean(resolved.samples.map(\.value))
                        methodLabel = "RMSSD · Helio Strap (Zepp)"
                    } else {
                        methodLabel = "SDNN · Estándar (Nocturna)"
                    }
                }
            }

        case .whoop:
            // WHOOP protocol: dynamic log-normal weighted average over the consolidated sleeping night,
            // weighted toward the last Slow-Wave (Deep) Sleep block (4.0x) and earlier SWS blocks (2.5x),
            // plus final-third sleep (1.5x) and earlier asleep samples (1.0x) with MAD outlier protection.
            if let sl = sleepSession {
                if sleepIsFromHelio {
                    // When Helio Strap recorded the night's sleep, capture ALL its Zepp overnight RMSSD readings first
                    // (so 1–3 pre-bed Apple Watch readings or tight awake-gap filters never discard Helio samples!).
                    let helioFull = await queryZeppSleepSummaryRmssd(for: sl, allowNonWatchBridge: sleepIsFromHelio)
                    if !helioFull.isEmpty {
                        sleepChartSamples = helioFull
                        let deepPool = helioFull.filter { sl.isDuringDeepSleep($0.date, toleranceSec: 60) }
                        anchorSamples = deepPool.count >= 2 ? deepPool : helioFull
                        weightedOverrideMs = Self.aggregateZeppSleepRmssdMean(anchorSamples.map(\.value))
                        methodLabel = deepPool.count >= 2 ? "RMSSD · Helio Strap (SWS)" : "RMSSD · Helio Strap (Zepp)"
                    }
                }
                let winStart = sl.startDate.addingTimeInterval(-120)
                let winEnd = sl.endDate.addingTimeInterval(120)
                let allRmssd = anchorSamples.isEmpty
                    ? (await getRmssd(from: winStart, to: winEnd))
                        .filter { sl.isDuringAsleep($0.date, toleranceSec: 90) && !isDuringBedMindfulness($0.date) }
                    : []
                if anchorSamples.isEmpty && !allRmssd.isEmpty {
                    sleepChartSamples = allRmssd
                    let onsetCutoff = sl.startDate.addingTimeInterval(15 * 60)
                    let onsetTrimmed = allRmssd.filter { $0.date >= onsetCutoff }
                    let pool = onsetTrimmed.count >= 6 ? onsetTrimmed : allRmssd

                    if pool.count >= 3 {
                        let span = sl.endDate.timeIntervalSince(sl.startDate)
                        let finalThirdStart = sl.startDate.addingTimeInterval(span * 0.65)
                        let lastDeep = sl.lastDeepSleepInterval
                        var hasLastSws = false
                        var hasAnySws = false
                        var entries: [(ln: Double, weight: Double)] = []
                        entries.reserveCapacity(pool.count)

                        for s in pool where (3.0...350.0).contains(s.value) && s.value.isFinite {
                            let inLastDeep: Bool = lastDeep.map {
                                s.date >= $0.0.addingTimeInterval(-30) && s.date <= $0.1.addingTimeInterval(30)
                            } ?? false
                            let inAnyDeep = !inLastDeep && !sl.deepIntervals.isEmpty && sl.isDuringDeepSleep(s.date, toleranceSec: 30)
                            if inLastDeep { hasLastSws = true }
                            if inLastDeep || inAnyDeep { hasAnySws = true }

                            let stageW: Double = inLastDeep ? 4.0 : (inAnyDeep ? 2.5 : (s.date >= finalThirdStart ? 1.5 : 1.0))
                            let beatW = Double(min(max(s.cleanPairCount ?? 30, 8), 75))
                            entries.append((ln: log(s.value), weight: stageW * beatW))
                        }

                        if !entries.isEmpty {
                            let activeEntries: [(ln: Double, weight: Double)] = {
                                guard entries.count >= 5 else { return entries }
                                let sortedLn = entries.map(\.ln).sorted()
                                let med = sortedLn.count % 2 == 1 ? sortedLn[sortedLn.count / 2] : (sortedLn[sortedLn.count / 2 - 1] + sortedLn[sortedLn.count / 2]) / 2.0
                                let devs = sortedLn.map { abs($0 - med) }.sorted()
                                let mad = devs.count % 2 == 1 ? devs[devs.count / 2] : (devs[devs.count / 2 - 1] + devs[devs.count / 2]) / 2.0
                                let sigma = max(1.4826 * mad, 0.18)
                                let cleaned = entries.filter { abs($0.ln - med) <= 2.8 * sigma }
                                return cleaned.count >= max(3, (entries.count * 3) / 5) ? cleaned : entries
                            }()
                            let wSum = activeEntries.reduce(0.0) { $0 + $1.weight }
                            if wSum > 0 {
                                let lnMean = activeEntries.reduce(0.0) { $0 + $1.ln * $1.weight } / wSum
                                weightedOverrideMs = exp(lnMean)
                            }
                            anchorSamples = pool
                            if hasLastSws {
                                methodLabel = "RMSSD · Rendimiento (SWS ponderado)"
                            } else if hasAnySws {
                                methodLabel = "RMSSD · Rendimiento (Sueño profundo)"
                            } else {
                                methodLabel = "RMSSD · Rendimiento (Último tercio)"
                            }
                        }
                    } else {
                        anchorSamples = pool
                        methodLabel = "RMSSD · Rendimiento (Sueño)"
                    }
                } else if anchorSamples.isEmpty {
                    // Fallback strictly to real SDNN / Zepp RMSSD in Deep Sleep -> Asleep only if Watch didn't store heartbeat series
                    let taggedSleep = (await querySdnnTagged(from: winStart, to: winEnd))
                        .filter { sl.isDuringAsleep($0.sample.date, toleranceSec: 90) && !isDuringBedMindfulness($0.sample.date) }
                    let resolved = resolveSourceCleanSdnnPool(taggedSleep, preferHelio: sleepIsFromHelio)
                    if !resolved.samples.isEmpty {
                        if resolved.isHelioRmssd {
                            let helioFull = await queryZeppSleepSummaryRmssd(for: sl, allowNonWatchBridge: sleepIsFromHelio)
                            let useHelio = helioFull.count >= resolved.samples.count ? helioFull : resolved.samples
                            sleepChartSamples = useHelio
                            let deepPool = useHelio.filter { sl.isDuringDeepSleep($0.date, toleranceSec: 60) }
                            anchorSamples = deepPool.count >= 2 ? deepPool : useHelio
                            weightedOverrideMs = Self.aggregateZeppSleepRmssdMean(anchorSamples.map(\.value))
                            methodLabel = deepPool.count >= 2 ? "RMSSD · Helio Strap (SWS)" : "RMSSD · Helio Strap (Zepp)"
                        } else {
                            sleepChartSamples = resolved.samples
                            let deepPool = resolved.samples.filter { sl.isDuringDeepSleep($0.date, toleranceSec: 30) }
                            anchorSamples = deepPool.count >= 2 ? deepPool : resolved.samples
                            methodLabel = deepPool.count >= 2 ? "SDNN · Rendimiento (Sueño profundo)" : "SDNN · Rendimiento (Sueño)"
                        }
                    } else {
                        let zeppSummary = await queryZeppSleepSummaryRmssd(for: sl, allowNonWatchBridge: sleepIsFromHelio)
                        if !zeppSummary.isEmpty {
                            sleepChartSamples = zeppSummary
                            anchorSamples = zeppSummary
                            weightedOverrideMs = Self.aggregateZeppSleepRmssdMean(zeppSummary.map(\.value))
                            methodLabel = "RMSSD · Helio Strap (Zepp)"
                        }
                    }
                }
            }
            if anchorSamples.isEmpty && sleepSession == nil && !isTodayPreSleepMadrugada {
                let dayStart = cal.startOfDay(for: targetDay)
                let noctStart = cal.date(byAdding: .hour, value: -2, to: dayStart) ?? dayStart
                let noctEnd = cal.date(byAdding: .minute, value: 390, to: dayStart) ?? dayStart
                let fallbackMindful: [(Date, Date)]
                if let prefetchedMindfulSpans {
                    fallbackMindful = prefetchedMindfulSpans.filter { $0.1 >= noctStart && $0.0 <= noctEnd }
                } else {
                    fallbackMindful = await queryMindfulIntervals(from: noctStart, to: noctEnd)
                }
                let noctRmssd = (await getRmssd(from: noctStart, to: noctEnd)).filter { s in
                    !fallbackMindful.contains { s.date >= $0.0 && s.date <= $0.1 }
                }
                if !noctRmssd.isEmpty {
                    anchorSamples = Array(noctRmssd.suffix(max(1, noctRmssd.count / 2)))
                    sleepChartSamples = noctRmssd
                    methodLabel = "RMSSD · Rendimiento (Nocturna)"
                } else {
                    let taggedNoct = (await querySdnnTagged(from: noctStart, to: noctEnd)).filter { item in
                        !fallbackMindful.contains { item.sample.date >= $0.0 && item.sample.date <= $0.1 }
                    }
                    let resolved = resolveSourceCleanSdnnPool(taggedNoct, preferHelio: sleepIsFromHelio)
                    if !resolved.samples.isEmpty {
                        anchorSamples = resolved.samples
                        sleepChartSamples = resolved.samples
                        if resolved.isHelioRmssd {
                            weightedOverrideMs = Self.aggregateZeppSleepRmssdMean(resolved.samples.map(\.value))
                            methodLabel = "RMSSD · Helio Strap (Zepp)"
                        } else {
                            methodLabel = "SDNN · Rendimiento (Nocturna)"
                        }
                    }
                }
            }

        case .bevel:
            // Optional Wake-up Mindfulness ("Respirar") anchor when user explicitly enabled it and performed a post-wake session
            if useMindfulMorningHrv && !morningMindfulHrv.isEmpty {
                anchorSamples = morningMindfulHrv
                methodLabel = "RMSSD · Equilibrado (Mindfulness matinal)"
                if let sl = sleepSession {
                    let winStart = sl.startDate.addingTimeInterval(-120)
                    let winEnd = sl.endDate.addingTimeInterval(120)
                    let rmssdSleep = (await getRmssd(from: winStart, to: winEnd))
                        .filter { sl.isDuringAsleep($0.date, toleranceSec: 90) && !isDuringBedMindfulness($0.date) }
                    sleepChartSamples = rmssdSleep.isEmpty ? morningMindfulHrv : rmssdSleep
                } else {
                    sleepChartSamples = morningMindfulHrv
                }
            }
            // Bevel "Entire Sleep": beat-to-beat RMSSD across ALL asleep stages (Core + Deep + REM), SDNN fallback
            if anchorSamples.isEmpty, let sl = sleepSession {
                if sleepIsFromHelio {
                    // When Helio Strap recorded the night's sleep, keep ALL Zepp overnight RMSSD readings without dropping awake/gap/post-wake stamps!
                    let helioFull = await queryZeppSleepSummaryRmssd(for: sl, allowNonWatchBridge: sleepIsFromHelio)
                    if !helioFull.isEmpty {
                        sleepChartSamples = helioFull
                        anchorSamples = helioFull
                        weightedOverrideMs = Self.aggregateZeppSleepRmssdMean(helioFull.map(\.value))
                        methodLabel = "RMSSD · Helio Strap (Zepp)"
                    }
                }
                let winStart = sl.startDate.addingTimeInterval(-120)
                let winEnd = sl.endDate.addingTimeInterval(120)
                let rmssdSleep = anchorSamples.isEmpty
                    ? (await getRmssd(from: winStart, to: winEnd))
                        .filter { sl.isDuringAsleep($0.date, toleranceSec: 90) && !isDuringBedMindfulness($0.date) }
                    : []
                if anchorSamples.isEmpty && !rmssdSleep.isEmpty {
                    sleepChartSamples = rmssdSleep
                    // On high-density AFib nights (>= 10 readings), exclude the unstable first 12 min sleep-onset transition
                    if rmssdSleep.count >= 10 {
                        let onsetCutoff = sl.startDate.addingTimeInterval(12 * 60)
                        let consolidated = rmssdSleep.filter { $0.date >= onsetCutoff }
                        anchorSamples = consolidated.count >= 8 ? consolidated : rmssdSleep
                    } else {
                        anchorSamples = rmssdSleep
                    }
                    methodLabel = "RMSSD · Equilibrado (Toda la noche)"
                } else if anchorSamples.isEmpty {
                    let taggedSleep = (await querySdnnTagged(from: winStart, to: winEnd))
                        .filter { sl.isDuringAsleep($0.sample.date, toleranceSec: 90) && !isDuringBedMindfulness($0.sample.date) }
                    let resolved = resolveSourceCleanSdnnPool(taggedSleep, preferHelio: sleepIsFromHelio)
                    if !resolved.samples.isEmpty {
                        if resolved.isHelioRmssd {
                            let helioFull = await queryZeppSleepSummaryRmssd(for: sl, allowNonWatchBridge: sleepIsFromHelio)
                            let useHelio = helioFull.count >= resolved.samples.count ? helioFull : resolved.samples
                            sleepChartSamples = useHelio
                            anchorSamples = useHelio
                            weightedOverrideMs = Self.aggregateZeppSleepRmssdMean(useHelio.map(\.value))
                            methodLabel = "RMSSD · Helio Strap (Zepp)"
                        } else {
                            sleepChartSamples = resolved.samples
                            anchorSamples = resolved.samples
                            methodLabel = "SDNN · Equilibrado (Toda la noche)"
                        }
                    } else {
                        let zeppSummary = await queryZeppSleepSummaryRmssd(for: sl, allowNonWatchBridge: sleepIsFromHelio)
                        if !zeppSummary.isEmpty {
                            sleepChartSamples = zeppSummary
                            anchorSamples = zeppSummary
                            weightedOverrideMs = Self.aggregateZeppSleepRmssdMean(zeppSummary.map(\.value))
                            methodLabel = "RMSSD · Helio Strap (Zepp)"
                        }
                    }
                }
            }
            if anchorSamples.isEmpty && sleepSession == nil && !isTodayPreSleepMadrugada {
                // Strictly nocturnal fallback (22:00–06:30) excluding Mindfulness — never pollute nocturnal baseline with daytime readings!
                let dayStart = cal.startOfDay(for: targetDay)
                let noctStart = cal.date(byAdding: .hour, value: -2, to: dayStart) ?? dayStart
                let noctEnd = cal.date(byAdding: .minute, value: 390, to: dayStart) ?? dayStart
                let fallbackMindful: [(Date, Date)]
                if let prefetchedMindfulSpans {
                    fallbackMindful = prefetchedMindfulSpans.filter { $0.1 >= noctStart && $0.0 <= noctEnd }
                } else {
                    fallbackMindful = await queryMindfulIntervals(from: noctStart, to: noctEnd)
                }
                let noctRmssd = (await getRmssd(from: noctStart, to: noctEnd)).filter { s in
                    !fallbackMindful.contains { s.date >= $0.0 && s.date <= $0.1 }
                }
                if !noctRmssd.isEmpty {
                    anchorSamples = noctRmssd
                    sleepChartSamples = noctRmssd
                    methodLabel = "RMSSD · Equilibrado (Nocturna)"
                } else {
                    let taggedNoct = (await querySdnnTagged(from: noctStart, to: noctEnd)).filter { item in
                        !fallbackMindful.contains { item.sample.date >= $0.0 && item.sample.date <= $0.1 }
                    }
                    let resolved = resolveSourceCleanSdnnPool(taggedNoct, preferHelio: sleepIsFromHelio)
                    if !resolved.samples.isEmpty {
                        anchorSamples = resolved.samples
                        sleepChartSamples = resolved.samples
                        if resolved.isHelioRmssd {
                            weightedOverrideMs = Self.aggregateZeppSleepRmssdMean(resolved.samples.map(\.value))
                            methodLabel = "RMSSD · Helio Strap (Zepp)"
                        } else {
                            methodLabel = "SDNN · Equilibrado (Nocturna)"
                        }
                    }
                }
            }
        }

        guard !anchorSamples.isEmpty else {
            return (ProcessedNightlyHRV(medianHRV: 0, weightedHRV: 0, sampleCount: 0, confidence: .low, method: methodLabel), [])
        }

        let vals = anchorSamples.map(\.value).sorted()
        let median = vals.count % 2 == 0 ? (vals[vals.count / 2 - 1] + vals[vals.count / 2]) / 2.0 : vals[vals.count / 2]
        let aggregated: Double = {
            if let overrideMs = weightedOverrideMs {
                return overrideMs
            }
            if selectedMethod == .appleHealth {
                return vals.reduce(0, +) / Double(vals.count)
            }
            return Self.aggregateWeightedHrv(anchorSamples)
        }()
        let totalNightSamples = max(sleepChartSamples.count, anchorSamples.count)
        let conf: DataConfidence = totalNightSamples >= 3 ? .high : (!sleepChartSamples.isEmpty ? .medium : .low)

        return (
            ProcessedNightlyHRV(medianHRV: median, weightedHRV: aggregated, sampleCount: totalNightSamples, confidence: conf, method: methodLabel),
            sleepChartSamples
        )
    }

    /// MAD-outlier-protected arithmetic mean for Amazfit Helio Strap / Zepp overnight RMSSD streams,
    /// matching Zepp's official sleep HRV calculation (`FINDINGS.md` F3) 1:1 without Jensen geometric-mean downward bias.
    public nonisolated static func aggregateZeppSleepRmssdMean(_ values: [Double]) -> Double? {
        let valid = values.filter { (3.0...350.0).contains($0) && $0.isFinite }
        guard !valid.isEmpty else { return nil }
        if valid.count < 4 {
            return valid.reduce(0.0, +) / Double(valid.count)
        }
        let sorted = valid.sorted()
        let med = sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) * 0.5
        let devs = sorted.map { abs($0 - med) }.sorted()
        let mad = devs.count % 2 == 1 ? devs[devs.count / 2] : (devs[devs.count / 2 - 1] + devs[devs.count / 2]) * 0.5
        let sigma = max(1.4826 * mad, med * 0.18, 12.0)
        let cleaned = valid.filter { abs($0 - med) <= 3.0 * sigma }
        let pool = cleaned.count >= max(3, (valid.count * 3) / 5) ? cleaned : valid
        return pool.reduce(0.0, +) / Double(pool.count)
    }

    /// Robust log-normal geometric mean (`exp(mean(ln(v)))`) with MAD outlier protection (`>= 5` readings).
    /// Gold-standard aggregation for right-skewed nocturnal RMSSD streams (e.g. Amazfit Helio Strap / Zepp).
    public nonisolated static func aggregateLogNormalGeometricMean(_ values: [Double]) -> Double? {
        let valid = values.filter { (3.0...350.0).contains($0) && $0.isFinite }
        guard !valid.isEmpty else { return nil }
        let logs = valid.map { log($0) }
        let activeLogs: [Double] = {
            guard logs.count >= 5 else { return logs }
            let sorted = logs.sorted()
            let med = sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) * 0.5
            let devs = sorted.map { abs($0 - med) }.sorted()
            let mad = devs.count % 2 == 1 ? devs[devs.count / 2] : (devs[devs.count / 2 - 1] + devs[devs.count / 2]) * 0.5
            let sigma = max(1.4826 * mad, 0.18)
            let cleaned = logs.filter { abs($0 - med) <= 2.8 * sigma }
            return cleaned.count >= max(3, (logs.count * 3) / 5) ? cleaned : logs
        }()
        let meanLn = activeLogs.reduce(0.0, +) / Double(activeLogs.count)
        return exp(meanLn)
    }

    /// Pure, unit-testable check identifying samples written into Apple Health by Improving itself
    /// (e.g. via `HealthKitHelioExporter`), so `HealthKitReader` NEVER re-imports its own exports
    /// into an echo loop (which would double-count workouts or contaminate HRV/RHR/Watch-wear pools).
    public nonisolated static func isOwnImprovingHealthKitSource(
        bundleIdentifier: String,
        syncIdentifier: String?,
        ownBundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> Bool {
        let lowerBundle = bundleIdentifier.lowercased()
        let ownLower = (ownBundleIdentifier ?? "com.improving.health.ios").lowercased()
        if lowerBundle == ownLower || lowerBundle.hasPrefix("com.improving.health.") {
            return true
        }
        if let sync = syncIdentifier?.lowercased(), sync.hasPrefix("com.improving.helio.") {
            return true
        }
        return false
    }

    public nonisolated static func isOwnImprovingHealthKitSource(_ sample: HKSample) -> Bool {
        let syncId = sample.metadata?[HKMetadataKeySyncIdentifier] as? String
        return isOwnImprovingHealthKitSource(
            bundleIdentifier: sample.sourceRevision.source.bundleIdentifier,
            syncIdentifier: syncId
        )
    }

    private func excludingOwnSourcePredicate(from timePredicate: NSPredicate) -> NSPredicate {
        let notOwn = NSCompoundPredicate(
            notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: HKSource.default())
        )
        return NSCompoundPredicate(andPredicateWithSubpredicates: [timePredicate, notOwn])
    }

    /// Excludes indirect WHOOP-via-HealthKit records AND Improving's own exported Helio records from HealthKit reads.
    private static func isWhoopHealthKitSource(_ sample: HKSample) -> Bool {
        if isOwnImprovingHealthKitSource(sample) { return true }
        let bundle = sample.sourceRevision.source.bundleIdentifier.lowercased()
        let srcName = sample.sourceRevision.source.name.lowercased()
        return bundle.contains("whoop") || srcName.contains("whoop")
    }

    public static func isZeppOrHelioSource(_ sample: HKSample) -> Bool {
        guard !isOwnImprovingHealthKitSource(sample) else { return false }
        let bundle = sample.sourceRevision.source.bundleIdentifier.lowercased()
        let srcName = sample.sourceRevision.source.name.lowercased()
        let devName = (sample.device?.name ?? "").lowercased()
        let devModel = (sample.device?.model ?? "").lowercased()
        return bundle.contains("huami")
            || bundle.contains("zepp")
            || bundle.contains("amazfit")
            || bundle.contains("leibfit")
            || srcName.contains("zepp")
            || srcName.contains("helio")
            || srcName.contains("amazfit")
            || srcName.contains("huami")
            || srcName.contains("leibfit")
            || devName.contains("helio")
            || devName.contains("amazfit")
            || devModel.contains("a2445")
    }

    private static func isAppleWatchSample(_ sample: HKSample) -> Bool {
        guard !isWhoopHealthKitSource(sample) else { return false }
        if sample.sourceRevision.productType?.hasPrefix("Watch") == true { return true }
        if sample.device?.model?.localizedCaseInsensitiveContains("Watch") == true { return true }
        if sample.device?.name?.localizedCaseInsensitiveContains("Watch") == true { return true }
        return false
    }

    /// Queries the single most recent Apple Watch-verified `activeEnergyBurned` sample for `targetDay`.
    /// Strictly ignores iPhone pedometer, WHOOP HealthKit writes, and third-party apps so a dead/off-wrist Watch
    /// is NEVER fooled by carrying the iPhone in a pocket.
    private func extractLatestAppleWatchActiveEnergyEpoch(for targetDay: Date) async -> Double? {
        guard let activeType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) else { return nil }
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: targetDay)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!
        let pred = HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd, options: .strictStartDate)
        let sortDesc = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

        let samples: [HKQuantitySample] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: activeType, predicate: pred, limit: 30, sortDescriptors: [sortDesc]) { _, res, _ in
                continuation.resume(returning: (res as? [HKQuantitySample]) ?? [])
            }
            healthStore.execute(q)
        }
        let kcalUnit = HKUnit.kilocalorie()
        for s in samples {
            guard Self.isAppleWatchSample(s) else { continue }
            let val = s.quantity.doubleValue(for: kcalUnit)
            if val > 0.05 {
                return s.endDate.timeIntervalSince1970
            }
        }
        return nil
    }

    // MARK: - 6. Bevel-Aligned Sleeping HR, RHR & Full-Day Intraday HR (Zero Fake 50.0!)

    private func extractHeartRates(
        sleepSession: NightlySleepSession?,
        targetDay: Date
    ) async -> (ProcessedNightlyHeartRate, [TimedHealthSample], [TimedHealthSample], Double?, Double?, Double?) {
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: targetDay)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())
        let sortAsc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        // 1. Apple Health Resting HR for this exact day (excluding indirect WHOOP-via-HealthKit writes)
        var appleRhr: Double = 0
        if let rhrType = HKQuantityType.quantityType(forIdentifier: .restingHeartRate) {
            let pred = HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd, options: .strictStartDate)
            let samples: [HKQuantitySample] = await withCheckedContinuation { continuation in
                let q = HKSampleQuery(sampleType: rhrType, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sortAsc]) { _, res, _ in
                    continuation.resume(returning: (res as? [HKQuantitySample]) ?? [])
                }
                healthStore.execute(q)
            }
            let cleanSamples = samples.filter { !Self.isWhoopHealthKitSource($0) }
            let vals = cleanSamples.map { $0.quantity.doubleValue(for: bpmUnit) }.filter { (28...130).contains($0) }
            if !vals.isEmpty {
                appleRhr = vals.reduce(0, +) / Double(vals.count)
            }
        }

        // 2. All HR samples for intraday stress/energy (excluding indirect WHOOP-via-HealthKit writes!)
        var intraday: [TimedHealthSample] = []
        var sleepHr: [TimedHealthSample] = []
        var latestWatchHrEpoch: Double? = nil
        var latestHelioHrEpoch: Double? = nil
        if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) {
            let queryStart = min(dayStart, sleepSession?.startDate.addingTimeInterval(-300) ?? dayStart)
            let pred = HKQuery.predicateForSamples(withStart: queryStart, end: dayEnd, options: [])
            let rawHr: [HKQuantitySample] = await withCheckedContinuation { continuation in
                let q = HKSampleQuery(sampleType: hrType, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sortAsc]) { _, res, _ in
                    continuation.resume(returning: (res as? [HKQuantitySample]) ?? [])
                }
                healthStore.execute(q)
            }
            for s in rawHr {
                guard !Self.isWhoopHealthKitSource(s) else { continue }
                let bpm = s.quantity.doubleValue(for: bpmUnit)
                guard (28...235).contains(bpm) else { continue }
                if Self.isAppleWatchSample(s) {
                    // Only count Watch HR samples ending on/after `dayStart` as today's Watch wear so yesterday 22:55 pre-bed Watch HR
                    // doesn't poison today's `latestWatchWearEpoch` when the user slept & spent today in Amazfit Helio Strap!
                    if s.endDate >= dayStart {
                        let ep = s.endDate.timeIntervalSince1970
                        if let prev = latestWatchHrEpoch {
                            if ep > prev { latestWatchHrEpoch = ep }
                        } else {
                            latestWatchHrEpoch = ep
                        }
                    }
                } else if Self.isZeppOrHelioSource(s) {
                    let ep = s.endDate.timeIntervalSince1970
                    if let prev = latestHelioHrEpoch {
                        if ep > prev { latestHelioHrEpoch = ep }
                    } else {
                        latestHelioHrEpoch = ep
                    }
                }
                let sample = TimedHealthSample(date: s.startDate, value: bpm)
                if s.startDate >= dayStart && s.startDate < dayEnd {
                    intraday.append(sample)
                }
                if let sl = sleepSession, sl.isDuringAsleep(s.startDate, toleranceSec: 30) {
                    sleepHr.append(sample)
                }
            }
        }

        // Method-calibrated RHR with micro-arousal outlier stripping:
        // Bevel (ASLEEP trimmed mean), WHOOP (tight ±30s SWS trimmed mean), Apple Salud (native HK restingHeartRate)
        let sleepMean: Double = robustTrimmedMeanHr(sleepHr.map(\.value))
        let selectedMethod = hrvCalculationMethod
        let effectiveRhr: Double = {
            switch selectedMethod {
            case .bevel:
                // Bevel RHR = robust sleeping average heart rate strictly during ASLEEP stages (excludes InBed, Awake & spikes!)
                return sleepHr.count >= 3 ? sleepMean : (appleRhr > 0 ? appleRhr : sleepMean)
            case .whoop:
                // WHOOP RHR = HR strictly inside last Deep Sleep (SWS, ±30s tolerance) -> all Deep Sleep -> lowest 30% sleeping HR
                if let sl = sleepSession, !sleepHr.isEmpty {
                    if let lastDeep = sl.lastDeepSleepInterval {
                        let lastDeepHr = sleepHr.filter {
                            $0.date >= lastDeep.0.addingTimeInterval(-30) && $0.date <= lastDeep.1.addingTimeInterval(30)
                        }
                        if lastDeepHr.count >= 2 {
                            return robustTrimmedMeanHr(lastDeepHr.map(\.value))
                        }
                    }
                    if !sl.deepIntervals.isEmpty {
                        let allDeepHr = sleepHr.filter { sl.isDuringDeepSleep($0.date, toleranceSec: 30) }
                        if allDeepHr.count >= 2 {
                            return robustTrimmedMeanHr(allDeepHr.map(\.value))
                        }
                    }
                    if sleepHr.count >= 4 {
                        let sortedHr = sleepHr.map(\.value).sorted()
                        let k = max(2, Int((Double(sortedHr.count) * 0.30).rounded()))
                        let lowSlice = Array(sortedHr.prefix(k))
                        return lowSlice.reduce(0, +) / Double(lowSlice.count)
                    }
                }
                return sleepMean > 0 ? sleepMean : appleRhr
            case .appleHealth:
                // Apple Salud RHR = Apple's native HKQuantity restingHeartRate first, fallback to sleeping average
                return appleRhr > 0 ? appleRhr : sleepMean
            }
        }()

        var minHr: Double = 0
        var minHrDate: Date? = nil
        if let best = sleepHr.min(by: { $0.value < $1.value }) {
            minHr = best.value
            minHrDate = best.date
        }

        let daytimeSamples: [Double] = {
            guard let sl = sleepSession else { return intraday.map(\.value) }
            return intraday.filter { $0.date > sl.endDate || $0.date < sl.startDate }.map(\.value)
        }()
        let daytimeMean: Double? = daytimeSamples.isEmpty ? nil : (daytimeSamples.reduce(0, +) / Double(daytimeSamples.count))

        let processed = ProcessedNightlyHeartRate(
            restingHR: effectiveRhr,
            sleepingMeanHR: sleepMean,
            sleepingMinHR: minHr,
            sleepingMinHRTimestamp: minHrDate,
            nadirElapsedFraction: 0.5
        )
        return (processed, sleepHr, intraday, daytimeMean, latestWatchHrEpoch, latestHelioHrEpoch)
    }

    // MARK: - 7. Nocturnal Vitals (STRICT ZERO FAKE DEFAULTS: nil if not measured!)

    private func queryTimedSamples(
        _ id: HKQuantityTypeIdentifier,
        unit: HKUnit,
        from s: Date,
        to e: Date,
        scale: Double = 1.0
    ) async -> [TimedHealthSample] {
        guard let t = HKQuantityType.quantityType(forIdentifier: id) else { return [] }
        let sortAsc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let pred = HKQuery.predicateForSamples(withStart: s, end: e, options: [])
        let raw: [HKQuantitySample] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: t, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sortAsc]) { _, res, _ in
                continuation.resume(returning: (res as? [HKQuantitySample]) ?? [])
            }
            healthStore.execute(q)
        }
        return raw
            .filter { !Self.isWhoopHealthKitSource($0) }
            .map { TimedHealthSample(date: $0.startDate, value: $0.quantity.doubleValue(for: unit) * scale) }
    }

    private func queryTimedSamplesIf(
        _ condition: Bool,
        _ id: HKQuantityTypeIdentifier,
        unit: HKUnit,
        from s: Date,
        to e: Date,
        scale: Double = 1.0
    ) async -> [TimedHealthSample] {
        guard condition else { return [] }
        return await queryTimedSamples(id, unit: unit, from: s, to: e, scale: scale)
    }

    private func querySleepingWristTempSamples(from s: Date, to e: Date, dayStart: Date, dayEnd: Date) async -> [(sample: TimedHealthSample, isHelio: Bool)] {
        guard let t = HKQuantityType.quantityType(forIdentifier: .appleSleepingWristTemperature) else { return [] }
        let sortAsc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let pred = HKQuery.predicateForSamples(withStart: s, end: e, options: [])
        let raw: [HKQuantitySample] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: t, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sortAsc]) { _, res, _ in
                continuation.resume(returning: (res as? [HKQuantitySample]) ?? [])
            }
            healthStore.execute(q)
        }
        return raw.compactMap { sample in
            guard !Self.isWhoopHealthKitSource(sample) else { return nil }
            // Assign sleeping wrist temp exclusively to its wake-up calendar day (`endDate` inside `[dayStart, dayEnd)`)
            guard sample.endDate >= dayStart && sample.endDate < dayEnd else { return nil }
            let val = sample.quantity.doubleValue(for: .degreeCelsius())
            guard (28.0...42.0).contains(val) else { return nil }
            return (TimedHealthSample(date: sample.endDate, value: val), Self.isZeppOrHelioSource(sample))
        }
    }

    private func extractNocturnalVitals(
        sleepSession: NightlySleepSession?,
        targetDay: Date
    ) async -> (ProcessedNocturnalVitals, [TimedHealthSample], [TimedHealthSample], [TimedHealthSample], [TimedHealthSample], Bool?) {
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: targetDay)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!
        // Widen nocturnal window (-15m before bedtime .. +35m after wake-up) so Zepp / Amazfit Helio Strap
        // wake-stamped SpO₂ and Respiratory Rate readings are captured inside the sleep timeline!
        let winStart = sleepSession?.startDate.addingTimeInterval(-15 * 60) ?? dayStart
        let winEnd = sleepSession?.endDate.addingTimeInterval(35 * 60) ?? dayEnd
        let unionStart = min(winStart, dayStart)
        let unionEnd = max(winEnd, dayEnd)
        let audioStart = sleepSession?.startDate.addingTimeInterval(-300) ?? dayStart
        let audioEnd = sleepSession?.endDate.addingTimeInterval(300) ?? dayEnd

        // Sleeping wrist temperature often starts before midnight at bedtime and ends on wake-up morning
        let tempWinStart = cal.date(byAdding: .hour, value: -10, to: dayStart) ?? dayStart
        let respUnit = HKUnit.count().unitDivided(by: .minute())
        let dbUnit = HKUnit.decibelAWeightedSoundPressureLevel()

        async let tempTask = querySleepingWristTempSamples(from: tempWinStart, to: dayEnd, dayStart: dayStart, dayEnd: dayEnd)
        async let respUnionTask = queryTimedSamples(.respiratoryRate, unit: respUnit, from: unionStart, to: unionEnd)
        async let spo2UnionTask = queryTimedSamples(.oxygenSaturation, unit: .percent(), from: unionStart, to: unionEnd, scale: 100.0)
        async let audioTask = queryTimedSamplesIf(sleepSession != nil, .environmentalAudioExposure, unit: dbUnit, from: audioStart, to: audioEnd)

        let (rawTemp, rawRespUnion, rawSpo2Union, audio) = await (tempTask, respUnionTask, spo2UnionTask, audioTask)

        let medianVal: ([Double]) -> Double? = { arr in
            guard !arr.isEmpty else { return nil }
            let s = arr.sorted()
            return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2.0
        }
        let sleepIsHelio = (sleepSession?.sourceName == "Amazfit Helio Strap")
        let watchWristTemps = rawTemp.filter { !$0.isHelio }.map(\.sample.value)
        let helioWristTemps = rawTemp.filter { $0.isHelio }.map(\.sample.value)
        var tempAbs: Double? = nil
        var tempSourceIsHelio: Bool? = nil
        // Keep Apple Watch wrist temp (~36.2 °C) and Helio skin temp (~33.5 °C) strictly isolated — never average both!
        if sleepIsHelio && !helioWristTemps.isEmpty {
            tempAbs = medianVal(helioWristTemps)
            tempSourceIsHelio = true
        } else if !watchWristTemps.isEmpty {
            tempAbs = medianVal(watchWristTemps)
            tempSourceIsHelio = false
        } else if !helioWristTemps.isEmpty {
            tempAbs = medianVal(helioWristTemps)
            tempSourceIsHelio = true
        }
        if tempAbs == nil, let sl = sleepSession, let bodyTempType = HKQuantityType.quantityType(forIdentifier: .bodyTemperature) {
            let pred = HKQuery.predicateForSamples(withStart: tempWinStart, end: dayEnd, options: [])
            let sortAsc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let bodySamples: [HKQuantitySample] = await withCheckedContinuation { continuation in
                let q = HKSampleQuery(sampleType: bodyTempType, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sortAsc]) { _, res, _ in
                    continuation.resume(returning: (res as? [HKQuantitySample]) ?? [])
                }
                healthStore.execute(q)
            }
            // Scope Helio/Zepp `bodyTemperature` strictly to the sleep session (never daytime/exercise readings!)
            // and use MAD-cleaned arithmetic mean to match Zepp's nightly skin temperature 1:1.
            let zeppTempStart = sl.startDate
            let zeppTempEnd = sl.endDate.addingTimeInterval(20 * 60)
            let zeppVals: [Double] = bodySamples.compactMap { sample in
                guard Self.isZeppOrHelioSource(sample) else { return nil }
                guard sample.endDate >= zeppTempStart && sample.endDate <= zeppTempEnd else { return nil }
                let val = sample.quantity.doubleValue(for: .degreeCelsius())
                return (28.0...41.0).contains(val) ? val : nil
            }
            if !zeppVals.isEmpty {
                let cleaned: [Double] = {
                    guard zeppVals.count >= 5, let med = medianVal(zeppVals) else { return zeppVals }
                    let mad = medianVal(zeppVals.map { abs($0 - med) }) ?? 0.2
                    let tol = max(3.0 * 1.4826 * mad, 0.9)
                    let keep = zeppVals.filter { abs($0 - med) <= tol }
                    return keep.count >= max(3, zeppVals.count / 2) ? keep : zeppVals
                }()
                tempAbs = cleaned.reduce(0, +) / Double(cleaned.count)
                tempSourceIsHelio = true
            }
        }

        let validRespUnion = rawRespUnion.filter { (5.0...45.0).contains($0.value) }
        let validSpo2Union = rawSpo2Union.filter { (60.0...100.0).contains($0.value) }

        let respSleep = validRespUnion.filter { $0.date >= winStart && $0.date <= winEnd }
        let spo2Sleep = validSpo2Union.filter { $0.date >= winStart && $0.date <= winEnd }

        let rawRespDay = validRespUnion.filter { $0.date >= dayStart && $0.date < dayEnd }
        let rawSpo2Day = validSpo2Union.filter { $0.date >= dayStart && $0.date < dayEnd }

        // Awake non-sleep samples on this calendar day (retaining post-midnight pre-sleep readings so D-1 can slice them
        // cleanly into its physiological waking day up to next sleep start; Store slices strictly by [sleepEnd, nextSleepStart))
        let isAwakeNonSleepDate: (Date) -> Bool = { dt in
            guard dt >= dayStart && dt < dayEnd else { return false }
            if let sl = sleepSession {
                let sPad = sl.startDate.addingTimeInterval(-15 * 60)
                let ePad = sl.endDate.addingTimeInterval(35 * 60)
                return dt < sPad || dt > ePad
            }
            return true
        }
        let daytimeResp = rawRespDay.filter { isAwakeNonSleepDate($0.date) }
        let daytimeSpo2 = rawSpo2Day.filter { isAwakeNonSleepDate($0.date) }

        let respAll = respSleep.isEmpty ? rawRespDay : respSleep
        let meanResp: Double? = respAll.isEmpty ? nil : (respAll.map(\.value).reduce(0, +) / Double(respAll.count))

        let spo2All = spo2Sleep.isEmpty ? rawSpo2Day : spo2Sleep
        let meanSpo2: Double? = spo2All.isEmpty ? nil : (spo2All.map(\.value).reduce(0, +) / Double(spo2All.count))
        let minSpo2: Double? = spo2All.map(\.value).min()

        let sleepNoiseOver50: Bool? = (sleepSession != nil && !audio.isEmpty)
            ? audio.contains { $0.value >= 50.0 }
            : nil

        let vitals = ProcessedNocturnalVitals(
            tempAbsoluteCelsius: tempAbs,
            tempDeltaCelsius: nil,
            tempSourceIsHelio: tempSourceIsHelio,
            meanRespiratoryRate: meanResp,
            meanSpO2: meanSpo2,
            minSpO2: minSpo2
        )
        // Keep strictly nocturnal curves in `sleepRespSamples` / `sleepSpo2Samples` ONLY when a sleep session exists
        // so days without recorded sleep never fabricate a fake 00:00–24:00 "Noche" series!
        let nightRespOut = (sleepSession != nil) ? respSleep : []
        let nightSpo2Out = (sleepSession != nil) ? spo2Sleep : []
        return (vitals, nightRespOut, nightSpo2Out, daytimeResp, daytimeSpo2, sleepNoiseOver50)
    }

    // MARK: - 8. Daily Activity & Full Rich Workouts (Routes, Splits, HR Curves, Elevation, Basal Energy, HRR)

    private func queryWorkouts(start: Date, end: Date) async -> [HKWorkout] {
        let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let sortDesc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        let rawWorkouts: [HKWorkout] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: pred, limit: 25, sortDescriptors: [sortDesc]) { _, res, _ in
                continuation.resume(returning: (res as? [HKWorkout]) ?? [])
            }
            healthStore.execute(q)
        }
        return rawWorkouts.filter { !Self.isWhoopHealthKitSource($0) }
    }

    public func extractDailyActivity(targetDay: Date, includeRoute: Bool = true, dayRestingHr: Double? = nil) async -> (steps: Int?, cals: Double?, workouts: [WorkoutSummary]) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: targetDay)
        let end = cal.date(byAdding: .day, value: 1, to: start)!

        async let stepsTask = querySumQuantity(.stepCount, unit: .count(), start: start, end: end)
        async let calsTask = querySumQuantity(.activeEnergyBurned, unit: .kilocalorie(), start: start, end: end)
        async let workoutsTask: [HKWorkout] = queryWorkouts(start: start, end: end)

        let (rawSteps, activeCals, rawWorkouts) = await (stepsTask, calsTask, workoutsTask)
        let steps = rawSteps.map { Int($0.rounded()) }

        var items: [WorkoutSummary] = []
        items.reserveCapacity(rawWorkouts.count)
        for w in rawWorkouts {
            let telemetry = await buildDetailedTelemetry(for: w, includeRoute: includeRoute, dayRestingHr: dayRestingHr)
            let isIndoor = (w.metadata?[HKMetadataKeyIndoorWorkout] as? Bool) ?? false
            let swimLocRaw = w.metadata?[HKMetadataKeySwimmingLocationType] as? Int
            let isOpenWater = (swimLocRaw == HKWorkoutSwimmingLocationType.openWater.rawValue)
            let customBrand = (w.metadata?[HKMetadataKeyWorkoutBrandName] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let (icon, baseName, category, isStrength) = workoutMetadata(
                for: w.workoutActivityType,
                isIndoor: isIndoor,
                isOpenWater: isOpenWater
            )
            let name: String = {
                if let cb = customBrand, !cb.isEmpty, cb.count <= 48 {
                    let low = cb.lowercased()
                    if low.contains("pádel") || low.contains("padel") || low.contains("trail") || w.workoutActivityType == .other {
                        return cb
                    }
                }
                return baseName
            }()
            let durMin = max(Int((Double(telemetry.activeDurationSeconds) / 60.0).rounded()), 1)

            items.append(WorkoutSummary(
                id: w.uuid,
                activityType: w.workoutActivityType,
                name: name,
                categoryLabel: category,
                sfSymbol: icon,
                startDate: w.startDate,
                endDate: w.endDate,
                durationMinutes: durMin,
                activeDurationSeconds: telemetry.activeDurationSeconds,
                totalDurationSeconds: telemetry.totalDurationSeconds,
                activeCalories: telemetry.activeCalories,
                totalCalories: telemetry.totalCalories,
                avgHeartRate: telemetry.avgHeartRate,
                minHeartRate: telemetry.minHeartRate,
                maxHeartRate: telemetry.maxHeartRate,
                isStrength: isStrength,
                distanceKm: telemetry.distanceKm,
                elevationAscendedM: telemetry.elevationAscendedM,
                sourceName: telemetry.sourceName,
                zoneSeconds6: telemetry.zoneSeconds6,
                hrSamples: telemetry.hrSamples,
                hrRecovery1MinBpm: telemetry.hrRecovery1MinBpm,
                hrRecovery2MinBpm: telemetry.hrRecovery2MinBpm,
                hrRecoveryPeakHrBpm: telemetry.hrRecoveryPeakHrBpm,
                hrRecoveryAfter1MinBpm: telemetry.hrRecoveryAfter1MinBpm,
                hrRecoveryPeakEpochSec: telemetry.hrRecoveryPeakEpochSec,
                routePoints: telemetry.routePoints,
                splits: telemetry.splits,
                avgPowerW: telemetry.avgPowerW,
                avgGroundContactTimeMs: telemetry.avgGroundContactTimeMs,
                avgVerticalOscillationCm: telemetry.avgVerticalOscillationCm,
                avgStrideLengthM: telemetry.avgStrideLengthM
            ))
        }

        let deduplicatedItems = Self.deduplicateSimultaneousWorkouts(items)
        return (steps, activeCals, deduplicatedItems)
    }

    /// Deduplicates simultaneous overlapping workouts in Apple Health (e.g. Apple Watch + Amazfit Helio Strap / Zepp,
    /// Zepp duplicate entries, or Improving's own HealthKit export echo alongside Zepp/Watch) so double-recording NEVER
    /// duplicates workouts or inflates daily Strain. Preserves sequential back-to-back sessions (`overlap <= 0`).
    public nonisolated static func deduplicateSimultaneousWorkouts(_ workouts: [WorkoutSummary]) -> [WorkoutSummary] {
        guard workouts.count >= 2 else { return workouts }
        func isHelioLabel(_ s: String?) -> Bool {
            let low = (s ?? "").lowercased()
            return low.contains("helio") || low.contains("zepp") || low.contains("amazfit") || low.contains("huami")
        }
        func isImprovingEcho(_ s: String?) -> Bool {
            (s ?? "").lowercased().contains("improving")
        }
        func richnessScore(_ w: WorkoutSummary) -> Int {
            var sc = 0
            if isImprovingEcho(w.sourceName) {
                sc -= 35 // Yield to native Watch or Zepp HKWorkout whenever both exist in Apple Health
            } else if !isHelioLabel(w.sourceName) {
                sc += 15 // Apple Watch native sensor telemetry preferred on exact ties
            }
            if !w.routePoints.isEmpty { sc += 20 }
            if w.avgPowerW != nil { sc += 10 }
            sc += min(w.hrSamples.count, 80)
            if w.activeCalories > 0 { sc += 12 }
            if w.avgHeartRate > 0 { sc += 12 }
            if (w.distanceKm ?? 0) > 0 { sc += 6 }
            return sc
        }
        func mergePrimary(_ primary: WorkoutSummary, healingFrom secondary: WorkoutSummary) -> WorkoutSummary {
            let useSecHr = primary.hrSamples.count < 3 && secondary.hrSamples.count >= 3
            return WorkoutSummary(
                id: primary.id,
                activityType: primary.activityType,
                name: primary.name,
                categoryLabel: primary.categoryLabel,
                sfSymbol: primary.sfSymbol,
                startDate: primary.startDate,
                endDate: primary.endDate,
                durationMinutes: primary.durationMinutes,
                activeDurationSeconds: primary.activeDurationSeconds,
                totalDurationSeconds: primary.totalDurationSeconds,
                activeCalories: primary.activeCalories > 0 ? primary.activeCalories : secondary.activeCalories,
                totalCalories: primary.totalCalories ?? secondary.totalCalories,
                avgHeartRate: primary.avgHeartRate > 0 ? primary.avgHeartRate : secondary.avgHeartRate,
                minHeartRate: primary.minHeartRate ?? secondary.minHeartRate,
                maxHeartRate: primary.maxHeartRate > 0 ? primary.maxHeartRate : secondary.maxHeartRate,
                isStrength: primary.isStrength || secondary.isStrength,
                distanceKm: primary.distanceKm ?? secondary.distanceKm,
                elevationAscendedM: primary.elevationAscendedM ?? secondary.elevationAscendedM,
                sourceName: primary.sourceName ?? secondary.sourceName,
                zoneSeconds6: primary.zoneSeconds6.reduce(0, +) > 0 ? primary.zoneSeconds6 : secondary.zoneSeconds6,
                hrSamples: useSecHr ? secondary.hrSamples : primary.hrSamples,
                hrRecovery1MinBpm: primary.hrRecovery1MinBpm ?? secondary.hrRecovery1MinBpm,
                hrRecovery2MinBpm: primary.hrRecovery2MinBpm ?? secondary.hrRecovery2MinBpm,
                hrRecoveryPeakHrBpm: primary.hrRecoveryPeakHrBpm ?? secondary.hrRecoveryPeakHrBpm,
                hrRecoveryAfter1MinBpm: primary.hrRecoveryAfter1MinBpm ?? secondary.hrRecoveryAfter1MinBpm,
                hrRecoveryPeakEpochSec: primary.hrRecoveryPeakEpochSec ?? secondary.hrRecoveryPeakEpochSec,
                routePoints: !primary.routePoints.isEmpty ? primary.routePoints : secondary.routePoints,
                splits: !primary.splits.isEmpty ? primary.splits : secondary.splits,
                avgPowerW: primary.avgPowerW ?? secondary.avgPowerW,
                avgGroundContactTimeMs: primary.avgGroundContactTimeMs ?? secondary.avgGroundContactTimeMs,
                avgVerticalOscillationCm: primary.avgVerticalOscillationCm ?? secondary.avgVerticalOscillationCm,
                avgStrideLengthM: primary.avgStrideLengthM ?? secondary.avgStrideLengthM
            )
        }

        let sorted = workouts.sorted { $0.startDate < $1.startDate }
        var result: [WorkoutSummary] = []
        result.reserveCapacity(sorted.count)

        for cand in sorted {
            var mergedIntoExisting = false
            for idx in result.indices {
                let existing = result[idx]
                let overlapStart = max(existing.startDate, cand.startDate)
                let overlapEnd = min(existing.endDate, cand.endDate)
                let overlapSec = overlapEnd.timeIntervalSince(overlapStart)
                guard overlapSec > 0 else { continue }
                let minDurSec = max(min(existing.endDate.timeIntervalSince(existing.startDate), cand.endDate.timeIntervalSince(cand.startDate)), 60.0)
                let startDiff = abs(existing.startDate.timeIntervalSince(cand.startDate))
                let isDuplicate = (overlapSec / minDurSec >= 0.45)
                    || (startDiff <= 180.0 && overlapSec >= 120.0 && (overlapSec / minDurSec) >= 0.30)
                if isDuplicate {
                    if richnessScore(cand) > richnessScore(existing) {
                        result[idx] = mergePrimary(cand, healingFrom: existing)
                    } else {
                        result[idx] = mergePrimary(existing, healingFrom: cand)
                    }
                    mergedIntoExisting = true
                    break
                }
            }
            if !mergedIntoExisting {
                result.append(cand)
            }
        }
        return result
    }

    /// On-demand full telemetry fetch for a specific workout (matches by UUID or exact start time window).
    public func fetchDetailedWorkoutTelemetry(workoutId: UUID?, startDate: Date, endDate: Date) async -> DetailedWorkoutTelemetry? {
        guard isAuthorized else { return nil }
        let pred: NSPredicate
        if let wid = workoutId {
            pred = HKQuery.predicateForObject(with: wid)
        } else {
            pred = HKQuery.predicateForSamples(
                withStart: startDate.addingTimeInterval(-120),
                end: endDate.addingTimeInterval(120),
                options: []
            )
        }
        let workouts: [HKWorkout] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: pred, limit: 5, sortDescriptors: nil) { _, res, _ in
                continuation.resume(returning: (res as? [HKWorkout]) ?? [])
            }
            healthStore.execute(q)
        }
        guard let target = workouts.first(where: { $0.uuid == workoutId }) ?? workouts.first else {
            return nil
        }
        return await buildDetailedTelemetry(for: target, includeRoute: true)
    }

    /// Queries raw Apple Health heart-rate samples (Apple Watch, Amazfit Helio Strap / Zepp, chest strap, etc.)
    /// strictly inside `[startDate, endDate]` even when no `HKWorkout` was started, computing exact Karvonen Z0..Z5
    /// seconds, min/avg/max HR, and real active energy burned during that interval. Returns `nil` if no HR samples exist.
    public func fetchHeartRateTelemetryForWindow(
        startDate: Date,
        endDate: Date,
        restingHr: Double? = nil
    ) async -> WindowHeartRateTelemetry? {
        guard isAuthorized, endDate > startDate,
              let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return nil }
        let pred = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: [])
        let sortAsc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())

        let rawSamples: [HKQuantitySample] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: hrType, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sortAsc]) { _, res, _ in
                continuation.resume(returning: (res as? [HKQuantitySample]) ?? [])
            }
            healthStore.execute(q)
        }
        guard !rawSamples.isEmpty else { return nil }

        let nonWhoop = rawSamples.filter { !Self.isWhoopHealthKitSource($0) }
        let chosenRaw = nonWhoop.isEmpty ? rawSamples : nonWhoop
        let timedSamples: [TimedHealthSample] = chosenRaw.compactMap { s in
            let bpm = s.quantity.doubleValue(for: bpmUnit)
            return (28.0...235.0).contains(bpm) ? TimedHealthSample(date: s.startDate, value: bpm) : nil
        }
        guard !timedSamples.isEmpty else { return nil }

        let effAge = Double(min(max(configuredAgeYears, 13), 95))
        let maxHR: Double = {
            if let ov = configuredMaxHrOverride, ov >= 120 && ov <= 230 { return Double(ov) }
            return max(125.0, 208.0 - 0.7 * effAge)
        }()
        let rhr = min(max(restingHr ?? configuredRestingHrBpm, 38.0), 95.0)
        let integrated = Self.integrateKarvonenZoneSeconds(
            samples: timedSamples,
            activeIntervals: [(startDate, endDate)],
            maxHr: maxHR,
            restingHr: rhr
        )
        let activeKcal = await querySumQuantity(.activeEnergyBurned, unit: .kilocalorie(), start: startDate, end: endDate)
            .flatMap { $0 > 5 ? Int($0.rounded()) : nil }

        let watchCount = chosenRaw.filter {
            ($0.sourceRevision.productType?.hasPrefix("Watch") == true)
                || ($0.device?.model?.localizedCaseInsensitiveContains("Watch") == true)
        }.count
        let helioCount = chosenRaw.filter { Self.isZeppOrHelioSource($0) }.count
        let sourceLabel: String = {
            if watchCount >= helioCount && watchCount > 0 { return "Apple Watch" }
            if helioCount > 0 { return "Amazfit Helio Strap" }
            return chosenRaw.first?.sourceRevision.source.name ?? "Apple Salud"
        }()

        let avgInt = max(Int(integrated.avgHr.rounded()), Int((timedSamples.map(\.value).reduce(0, +) / Double(timedSamples.count)).rounded()))
        let minInt = Int((integrated.minHr > 0 ? integrated.minHr : (timedSamples.map(\.value).min() ?? Double(avgInt))).rounded())
        let maxInt = Int((integrated.maxHr > 0 ? integrated.maxHr : (timedSamples.map(\.value).max() ?? Double(avgInt))).rounded())

        return WindowHeartRateTelemetry(
            avgHeartRate: avgInt,
            minHeartRate: minInt,
            maxHeartRate: maxInt,
            zoneSeconds6: [integrated.z0, integrated.z1, integrated.z2, integrated.z3, integrated.z4, integrated.z5],
            hrSamples: timedSamples,
            activeCalories: activeKcal,
            sourceLabel: sourceLabel
        )
    }

    private func buildDetailedTelemetry(for w: HKWorkout, includeRoute: Bool, dayRestingHr: Double? = nil) async -> DetailedWorkoutTelemetry {
        let activeSec = max(Int(w.duration.rounded()), 1)
        let totalSec = max(Int(w.endDate.timeIntervalSince(w.startDate).rounded()), activeSec)

        // Active & Basal Energy via iOS 16+ HKWorkout.statistics(for:) -> sample-window sum -> legacy totalEnergyBurned (used by Zepp/Amazfit!)
        var activeKcalDouble: Double = 0
        if let actType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
           let actSum = w.statistics(for: actType)?.sumQuantity()?.doubleValue(for: .kilocalorie()),
           actSum > 0 {
            activeKcalDouble = actSum
        } else if let winAct = await querySumQuantity(.activeEnergyBurned, unit: .kilocalorie(), start: w.startDate, end: w.endDate),
                  winAct > 0 {
            activeKcalDouble = winAct
        } else if let legacyEnergy = w.totalEnergyBurned?.doubleValue(for: .kilocalorie()),
                  legacyEnergy > 0 {
            activeKcalDouble = legacyEnergy
        }
        var basalKcalDouble: Double? = nil
        if let basType = HKQuantityType.quantityType(forIdentifier: .basalEnergyBurned),
           let basSum = w.statistics(for: basType)?.sumQuantity()?.doubleValue(for: .kilocalorie()),
           basSum > 0 {
            basalKcalDouble = basSum
        } else {
            // Query basal energy burned during the exact workout span if Apple Watch logged it separately,
            // scaling to active duration so paused stretches don't inflate total workout calories vs Apple Fitness.
            if let basSum = await querySumQuantity(.basalEnergyBurned, unit: .kilocalorie(), start: w.startDate, end: w.endDate),
               basSum > 0 {
                let activeRatio = min(max(Double(activeSec) / Double(max(totalSec, activeSec)), 0.1), 1.0)
                basalKcalDouble = basSum * activeRatio
            }
        }
        let activeKcal = Int(activeKcalDouble.rounded())
        let totalKcal: Int? = basalKcalDouble.map { Int((activeKcalDouble + $0).rounded()) }

        // Distance (strictly real from HealthKit statistics or totalDistance)
        var distMeters: Double? = nil
        let distIds: [HKQuantityTypeIdentifier] = [.distanceCycling, .distanceWalkingRunning, .distanceSwimming]
        for id in distIds {
            if let dt = HKQuantityType.quantityType(forIdentifier: id),
               let meters = w.statistics(for: dt)?.sumQuantity()?.doubleValue(for: .meter()),
               meters > 5 {
                distMeters = meters
                break
            }
        }
        if distMeters == nil, let legacyDist = w.totalDistance?.doubleValue(for: .meter()), legacyDist > 5 {
            distMeters = legacyDist
        }

        // Heart Rate samples, zones (Z0..Z5 in exact seconds, excluding workout pauses & using THAT day's RHR), min/avg/max
        let effectiveRhr = min(max(dayRestingHr ?? configuredRestingHrBpm, 38.0), 95.0)
        let effAge = Double(min(max(configuredAgeYears, 13), 95))
        let effectiveMaxHr: Double = {
            if let ov = configuredMaxHrOverride, ov >= 120 && ov <= 230 { return Double(ov) }
            return max(125.0, 208.0 - 0.7 * effAge)
        }()
        let zone4FloorBpm = effectiveRhr + 0.80 * max(effectiveMaxHr - effectiveRhr, 40.0)
        let hrDist = await computeWorkoutHRZones(workout: w, age: configuredAgeYears, restingHr: effectiveRhr)

        // Bevel-style Peak-Anchored Heart Rate Recovery (independent of when user taps End Workout; Zone 4 required)
        let hrrResult = await extractWorkoutHeartRateRecovery(
            workout: w,
            workoutHrSamples: hrDist.samples,
            reachedZone4: hrDist.reachedZone4,
            zone4FloorBpm: zone4FloorBpm
        )

        // Elevation gained from HealthKit metadata first
        var elevM: Double? = nil
        if let q = w.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity {
            let v = q.doubleValue(for: .meter())
            if v > 0.5 { elevM = v }
        }

        // GPS Route & real per-km Splits (only for outdoor / potentially routed sports)
        let isIndoor = (w.metadata?[HKMetadataKeyIndoorWorkout] as? NSNumber)?.boolValue ?? (w.metadata?[HKMetadataKeyIndoorWorkout] as? Bool)
        let supportsRoute: Bool = {
            if isIndoor == true { return false }
            switch w.workoutActivityType {
            case .cycling, .running, .walking, .hiking, .swimming, .rowing, .paddleSports, .crossCountrySkiing, .downhillSkiing:
                return true
            default:
                return false
            }
        }()

        var routeCoords: [WorkoutRouteCoordinate] = []
        var splits: [WorkoutKmSplit] = []
        if includeRoute && supportsRoute {
            let rawLocs = await extractWorkoutRouteLocations(for: w)
            if rawLocs.count >= 2 {
                // Compute real GPS altitude gain if metadata lacked elevation
                if elevM == nil {
                    let gpsGain = computePositiveElevationGain(from: rawLocs)
                    if gpsGain >= 1.0 { elevM = gpsGain }
                }
                // Compute real distance from GPS if metadata lacked distance
                if distMeters == nil {
                    let gpsDist = computeTotalRouteDistanceMeters(from: rawLocs)
                    if gpsDist > 20 { distMeters = gpsDist }
                }
                splits = computeRealKmSplits(locations: rawLocs, hrSamples: hrDist.samples)
                routeCoords = downsampleRouteLocations(rawLocs, maxPoints: 180)
            }
        }

        // Extrema-preserving downsampling: NEVER drops the true workout peak (e.g. 174 bpm) or min sample!
        let storedHrSamples = Self.downsampleTimedSamples(hrDist.samples, maxPoints: 140)
        let srcName: String? = {
            if let syncId = w.metadata?[HKMetadataKeySyncIdentifier] as? String,
               syncId.hasPrefix("com.improving.helio.workout.") {
                return "Improving"
            }
            if Self.isZeppOrHelioSource(w) { return "Amazfit Helio Strap" }
            let s = w.sourceRevision.source.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { return s }
            return w.device?.name
        }()

        // Extract real Apple Watch power (watts) and running biomechanics (GCT, vertical oscillation, stride length)
        var avgPowerW: Double? = nil
        var avgGctMs: Double? = nil
        var avgOscCm: Double? = nil
        var avgStrideM: Double? = nil
        if w.workoutActivityType == .running {
            if let p = await queryMeanQuantity(.runningPower, unit: .watt(), start: w.startDate, end: w.endDate), p > 30 {
                avgPowerW = (p * 10.0).rounded() / 10.0
            }
            if let gct = await queryMeanQuantity(.runningGroundContactTime, unit: .secondUnit(with: .milli), start: w.startDate, end: w.endDate), (120.0...450.0).contains(gct) {
                avgGctMs = (gct * 10.0).rounded() / 10.0
            }
            if let osc = await queryMeanQuantity(.runningVerticalOscillation, unit: .meterUnit(with: .centi), start: w.startDate, end: w.endDate), (2.0...22.0).contains(osc) {
                avgOscCm = (osc * 10.0).rounded() / 10.0
            }
            if let str = await queryMeanQuantity(.runningStrideLength, unit: .meter(), start: w.startDate, end: w.endDate), (0.4...2.6).contains(str) {
                avgStrideM = (str * 100.0).rounded() / 100.0
            }
        } else if w.workoutActivityType == .cycling {
            if let p = await queryMeanQuantity(.cyclingPower, unit: .watt(), start: w.startDate, end: w.endDate), p > 25 {
                avgPowerW = (p * 10.0).rounded() / 10.0
            }
        }

        return DetailedWorkoutTelemetry(
            workoutId: w.uuid,
            activeDurationSeconds: activeSec,
            totalDurationSeconds: totalSec,
            activeCalories: activeKcal,
            totalCalories: totalKcal,
            distanceKm: distMeters.map { ($0 / 1000.0 * 100.0).rounded() / 100.0 },
            elevationAscendedM: elevM.map { ($0 * 10.0).rounded() / 10.0 },
            avgHeartRate: Int(hrDist.avgHeartRate.rounded()),
            minHeartRate: hrDist.minHeartRate > 0 ? Int(hrDist.minHeartRate.rounded()) : nil,
            maxHeartRate: Int(hrDist.maxHeartRate.rounded()),
            zoneSeconds6: hrDist.zoneSeconds6,
            hrSamples: storedHrSamples,
            hrRecovery1MinBpm: hrrResult?.hrr1MinBpm,
            hrRecovery2MinBpm: hrrResult?.hrr2MinBpm,
            hrRecoveryPeakHrBpm: hrrResult?.peakHrBpm,
            hrRecoveryAfter1MinBpm: hrrResult?.hrAt1MinBpm,
            hrRecoveryPeakEpochSec: hrrResult?.peakEpochSec,
            routePoints: routeCoords,
            splits: splits,
            sourceName: srcName,
            isIndoor: isIndoor,
            avgPowerW: avgPowerW,
            avgGroundContactTimeMs: avgGctMs,
            avgVerticalOscillationCm: avgOscCm,
            avgStrideLengthM: avgStrideM
        )
    }

    /// Pure Bevel-style Peak-Anchored Heart Rate Recovery calculator:
    /// Anchors to the true peak HR reached during the workout (handling peak plateaus within 2 bpm)
    /// and measures the real 1-minute & 2-minute HR drop across workout + post-workout HR telemetry,
    /// making HRR completely independent of how late the user ends the workout!
    public nonisolated static func computePeakAnchoredHeartRateRecovery(
        workoutSamples: [TimedHealthSample],
        postWorkoutSamples: [TimedHealthSample] = [],
        workoutEndDate: Date? = nil,
        zone4FloorBpm: Double
    ) -> PeakAnchoredHrrTelemetry? {
        let validWorkout = workoutSamples
            .filter { (30.0...235.0).contains($0.value) }
            .sorted { $0.date < $1.date }
        guard !validWorkout.isEmpty else { return nil }

        let validPost = postWorkoutSamples
            .filter { (30.0...235.0).contains($0.value) }
            .sorted { $0.date < $1.date }

        let combined = (validWorkout + validPost).sorted { $0.date < $1.date }
        guard combined.count >= 2,
              let firstDt = combined.first?.date,
              let lastDt = combined.last?.date,
              lastDt.timeIntervalSince(firstDt) >= 45.0 else {
            return nil
        }

        let endCutoff = workoutEndDate?.addingTimeInterval(15.0)
        let workoutIndices: [Int] = combined.indices.filter { idx in
            guard let cut = endCutoff else { return true }
            return combined[idx].date <= cut
        }
        guard !workoutIndices.isEmpty else { return nil }

        let globalPeakBpm = workoutIndices.map { combined[$0].value }.max() ?? 0.0
        guard globalPeakBpm >= zone4FloorBpm, globalPeakBpm >= 90.0 else { return nil }

        func measureBandHr(anchorDate: Date, tightLo: Double, tightHi: Double, wideLo: Double, wideHi: Double, targetSec: Double) -> Double? {
            let tight = combined.filter {
                let dt = $0.date.timeIntervalSince(anchorDate)
                return dt >= tightLo && dt <= tightHi
            }
            if !tight.isEmpty {
                return tight.map(\.value).reduce(0.0, +) / Double(tight.count)
            }
            let wide = combined.filter {
                let dt = $0.date.timeIntervalSince(anchorDate)
                return dt >= wideLo && dt <= wideHi
            }
            return wide.min(by: {
                abs($0.date.timeIntervalSince(anchorDate) - targetSec) < abs($1.date.timeIntervalSince(anchorDate) - targetSec)
            })?.value
        }

        func evaluatePeak(at startIdx: Int) -> PeakAnchoredHrrTelemetry? {
            let seed = combined[startIdx]
            var peakBpm = seed.value
            var anchorIdx = startIdx

            // Walk to the end of the sustained peak plateau (within 2 bpm of peak & <= 45 s burst)
            // so the 60-second recovery clock starts when peak effort releases, not mid-sprint!
            var j = startIdx + 1
            while j < combined.count {
                let cand = combined[j]
                if let cut = endCutoff, cand.date > cut { break }
                let dtFromSeed = cand.date.timeIntervalSince(seed.date)
                if dtFromSeed > 45.0 { break }
                if cand.value > peakBpm {
                    peakBpm = cand.value
                    anchorIdx = j
                } else if cand.value >= peakBpm - 2.0 {
                    anchorIdx = j
                } else {
                    break
                }
                j += 1
            }

            let anchorDate = combined[anchorIdx].date
            // Ensure HR did not immediately shoot higher right after anchorDate
            let shotHigher = combined.contains { s in
                let dt = s.date.timeIntervalSince(anchorDate)
                return dt > 0.0 && dt <= 35.0 && s.value > peakBpm + 2.0
            }
            if shotHigher { return nil }

            guard let hrAt1Min = measureBandHr(
                anchorDate: anchorDate,
                tightLo: 52.0, tightHi: 68.0,
                wideLo: 45.0, wideHi: 78.0,
                targetSec: 60.0
            ) else { return nil }

            let drop1 = peakBpm - hrAt1Min
            guard drop1 >= 4.0 && drop1 <= 110.0 else { return nil }

            var drop2Rounded: Double? = nil
            if let hrAt2Min = measureBandHr(
                anchorDate: anchorDate,
                tightLo: 110.0, tightHi: 130.0,
                wideLo: 102.0, wideHi: 140.0,
                targetSec: 120.0
            ) {
                let d2 = peakBpm - hrAt2Min
                if d2 >= 6.0 && d2 <= 125.0 {
                    drop2Rounded = (d2 * 10.0).rounded() / 10.0
                }
            }

            return PeakAnchoredHrrTelemetry(
                hrr1MinBpm: (drop1 * 10.0).rounded() / 10.0,
                hrr2MinBpm: drop2Rounded,
                peakHrBpm: Int(peakBpm.rounded()),
                hrAt1MinBpm: Int(hrAt1Min.rounded()),
                peakEpochSec: Int64(anchorDate.timeIntervalSince1970)
            )
        }

        // Step A: Anchor to the true global workout peak (within 1 bpm) with the cleanest 60s recovery drop
        var globalPeakResults: [PeakAnchoredHrrTelemetry] = []
        var lastEvaluatedEpoch: TimeInterval = -.infinity
        for idx in workoutIndices where combined[idx].value >= globalPeakBpm - 1.0 {
            let t = combined[idx].date.timeIntervalSince1970
            if t - lastEvaluatedEpoch < 15.0 { continue }
            if let res = evaluatePeak(at: idx) {
                globalPeakResults.append(res)
                lastEvaluatedEpoch = TimeInterval(res.peakEpochSec)
            }
        }
        if let bestGlobal = globalPeakResults.max(by: { lhs, rhs in
            if abs(lhs.peakHrBpm - rhs.peakHrBpm) >= 2 { return lhs.peakHrBpm < rhs.peakHrBpm }
            return lhs.hrr1MinBpm < rhs.hrr1MinBpm
        }) {
            return bestGlobal
        }

        // Step B: Fallback if the single global max occurred mid-sprint with no recovery right after:
        // scan all Zone 4+ local peaks (>= max(zone4Floor, globalPeak - 10)) followed by a real 1-min drop!
        let fallbackFloor = max(zone4FloorBpm, globalPeakBpm - 10.0)
        var localResults: [PeakAnchoredHrrTelemetry] = []
        var lastLocalEpoch: TimeInterval = -.infinity
        for idx in workoutIndices where combined[idx].value >= fallbackFloor {
            let s = combined[idx]
            let t = s.date.timeIntervalSince1970
            if t - lastLocalEpoch < 20.0 { continue }
            // Check local maximum in ±25s window
            let isLocalPeak = !combined.contains { other in
                let dt = abs(other.date.timeIntervalSince(s.date))
                return dt > 0 && dt <= 25.0 && other.value > s.value + 1.0
            }
            guard isLocalPeak else { continue }
            if let res = evaluatePeak(at: idx) {
                localResults.append(res)
                lastLocalEpoch = TimeInterval(res.peakEpochSec)
            }
        }
        return localResults.max(by: { lhs, rhs in
            if abs(lhs.peakHrBpm - rhs.peakHrBpm) >= 3 { return lhs.peakHrBpm < rhs.peakHrBpm }
            return lhs.hrr1MinBpm < rhs.hrr1MinBpm
        })
    }

    private func extractWorkoutHeartRateRecovery(
        workout: HKWorkout,
        workoutHrSamples: [TimedHealthSample],
        reachedZone4: Bool,
        zone4FloorBpm: Double
    ) async -> PeakAnchoredHrrTelemetry? {
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())

        // 1. Primary: Bevel-style Peak-Anchored HRR across full workout HR + real post-workout HR (+240 s)
        if !workoutHrSamples.isEmpty {
            var postSamples: [TimedHealthSample] = []
            if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) {
                let pred = HKQuery.predicateForSamples(
                    withStart: workout.endDate,
                    end: workout.endDate.addingTimeInterval(240),
                    options: []
                )
                let sortAsc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
                let rawPost: [HKQuantitySample] = await withCheckedContinuation { continuation in
                    let q = HKSampleQuery(sampleType: hrType, predicate: pred, limit: 120, sortDescriptors: [sortAsc]) { _, res, _ in
                        continuation.resume(returning: (res as? [HKQuantitySample]) ?? [])
                    }
                    healthStore.execute(q)
                }
                postSamples = rawPost
                    .filter { !Self.isWhoopHealthKitSource($0) }
                    .compactMap { s in
                        let v = s.quantity.doubleValue(for: bpmUnit)
                        return (30.0...235.0).contains(v) ? TimedHealthSample(date: s.startDate, value: v) : nil
                    }
            }
            if let peakHrr = Self.computePeakAnchoredHeartRateRecovery(
                workoutSamples: workoutHrSamples,
                postWorkoutSamples: postSamples,
                workoutEndDate: workout.endDate,
                zone4FloorBpm: zone4FloorBpm
            ) {
                return peakHrr
            }
        }

        // 2. Fallback ONLY when dense HR samples did not yield a peak-anchored drop:
        // official Apple Watch Heart Rate Recovery 1-Minute quantity (only when Zone 4 reached!)
        guard reachedZone4 else { return nil }
        if let official = await queryMeanQuantity(
            .heartRateRecoveryOneMinute,
            unit: bpmUnit,
            start: workout.endDate.addingTimeInterval(-60),
            end: workout.endDate.addingTimeInterval(240)
        ), official >= 4.0 && official <= 110.0 {
            let peakApprox = Int((workoutHrSamples.map(\.value).max() ?? zone4FloorBpm).rounded())
            let afterApprox = max(peakApprox - Int(official.rounded()), 35)
            return PeakAnchoredHrrTelemetry(
                hrr1MinBpm: (official * 10.0).rounded() / 10.0,
                hrr2MinBpm: nil,
                peakHrBpm: peakApprox,
                hrAt1MinBpm: afterApprox,
                peakEpochSec: Int64(workout.endDate.timeIntervalSince1970)
            )
        }
        return nil
    }

    private func extractWorkoutRouteLocations(for workout: HKWorkout) async -> [CLLocation] {
        let routeType = HKSeriesType.workoutRoute()
        let pred = HKQuery.predicateForObjects(from: workout)
        let routes: [HKWorkoutRoute] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: routeType, predicate: pred, limit: 10, sortDescriptors: nil) { _, res, _ in
                continuation.resume(returning: (res as? [HKWorkoutRoute]) ?? [])
            }
            healthStore.execute(q)
        }
        guard !routes.isEmpty else { return [] }

        var allLocations: [CLLocation] = []
        for route in routes {
            let locs: [CLLocation] = await withCheckedContinuation { continuation in
                var buffer: [CLLocation] = []
                var resumed = false
                let q = HKWorkoutRouteQuery(route: route) { _, newLocs, done, error in
                    if let newLocs, error == nil {
                        buffer.append(contentsOf: newLocs)
                    }
                    if (done || error != nil) && !resumed {
                        resumed = true
                        continuation.resume(returning: buffer)
                    }
                }
                healthStore.execute(q)
            }
            allLocations.append(contentsOf: locs)
        }
        return allLocations
            .filter { CLLocationCoordinate2DIsValid($0.coordinate) && $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 65 }
            .sorted { $0.timestamp < $1.timestamp }
    }

    private func computePositiveElevationGain(from locations: [CLLocation]) -> Double {
        let validAlt = locations.filter { $0.verticalAccuracy >= 0 && $0.verticalAccuracy <= 30 }
        guard validAlt.count >= 2 else { return 0 }
        var gain = 0.0
        var anchorAlt = validAlt[0].altitude
        for loc in validAlt.dropFirst() {
            let diff = loc.altitude - anchorAlt
            if diff >= 2.0 {
                gain += diff
                anchorAlt = loc.altitude
            } else if diff <= -2.0 {
                anchorAlt = loc.altitude
            }
        }
        return gain
    }

    private func computeTotalRouteDistanceMeters(from locations: [CLLocation]) -> Double {
        guard locations.count >= 2 else { return 0 }
        var dist = 0.0
        for idx in 1..<locations.count {
            let d = locations[idx].distance(from: locations[idx - 1])
            if d > 0.2 && d < 250.0 {
                dist += d
            }
        }
        return dist
    }

    private func computeRealKmSplits(locations: [CLLocation], hrSamples: [TimedHealthSample]) -> [WorkoutKmSplit] {
        guard locations.count >= 2 else { return [] }
        var splits: [WorkoutKmSplit] = []
        var splitIdx = 1
        var accumMeters = 0.0
        var totalMeters = 0.0
        var splitStartTime = locations[0].timestamp

        func avgHrBetween(_ s: Date, _ e: Date) -> Int? {
            let vals = hrSamples.filter { $0.date >= s && $0.date <= e }.map(\.value)
            guard !vals.isEmpty else { return nil }
            return Int((vals.reduce(0, +) / Double(vals.count)).rounded())
        }

        for i in 1..<locations.count {
            let prev = locations[i - 1]
            let cur = locations[i]
            let seg = cur.distance(from: prev)
            let segDtRaw = cur.timestamp.timeIntervalSince(prev.timestamp)
            guard seg > 0.1 && seg < 250.0 && segDtRaw >= 0 else { continue }
            if segDtRaw > 0 && (seg / segDtRaw) > 40.0 { continue } // reject GPS teleport spikes (>144 km/h)
            accumMeters += seg
            totalMeters += seg

            while accumMeters >= 1000.0 {
                let overshoot = accumMeters - 1000.0
                let segDt = cur.timestamp.timeIntervalSince(prev.timestamp)
                let overshootFrac = seg > 0 ? min(max(overshoot / seg, 0), 1) : 0
                let exactSplitEnd = cur.timestamp.addingTimeInterval(-segDt * overshootFrac)
                let durSec = max(Int(exactSplitEnd.timeIntervalSince(splitStartTime).rounded()), 1)
                let speedKmh = (1.0 / (Double(durSec) / 3600.0))
                splits.append(WorkoutKmSplit(
                    index: splitIdx,
                    segmentKm: 1.0,
                    cumulativeKm: Double(splitIdx),
                    durationSec: durSec,
                    avgSpeedKmh: (speedKmh * 10.0).rounded() / 10.0,
                    avgHrBpm: avgHrBetween(splitStartTime, exactSplitEnd)
                ))
                splitIdx += 1
                accumMeters = overshoot
                splitStartTime = exactSplitEnd
            }
        }

        // Final partial km split if >= 100m
        if accumMeters >= 100.0, let lastLoc = locations.last {
            let durSec = max(Int(lastLoc.timestamp.timeIntervalSince(splitStartTime).rounded()), 1)
            let segKm = accumMeters / 1000.0
            let cumKm = totalMeters / 1000.0
            let speedKmh = segKm / (Double(durSec) / 3600.0)
            splits.append(WorkoutKmSplit(
                index: splitIdx,
                segmentKm: (segKm * 100.0).rounded() / 100.0,
                cumulativeKm: (cumKm * 10.0).rounded() / 10.0,
                durationSec: durSec,
                avgSpeedKmh: (speedKmh * 10.0).rounded() / 10.0,
                avgHrBpm: avgHrBetween(splitStartTime, lastLoc.timestamp)
            ))
        }
        return splits
    }

    private func downsampleRouteLocations(_ locs: [CLLocation], maxPoints: Int) -> [WorkoutRouteCoordinate] {
        guard !locs.isEmpty else { return [] }
        let strideStep = max(1, Int(ceil(Double(locs.count) / Double(maxPoints))))
        var out: [WorkoutRouteCoordinate] = []
        out.reserveCapacity(min(locs.count, maxPoints + 1))
        for i in stride(from: 0, to: locs.count, by: strideStep) {
            let l = locs[i]
            out.append(WorkoutRouteCoordinate(
                latitude: l.coordinate.latitude,
                longitude: l.coordinate.longitude,
                altitudeM: l.verticalAccuracy >= 0 ? (l.altitude * 10.0).rounded() / 10.0 : nil,
                speedMps: l.speed >= 0 ? (l.speed * 10.0).rounded() / 10.0 : nil,
                epochSec: Int64(l.timestamp.timeIntervalSince1970)
            ))
        }
        if let last = locs.last, out.last?.epochSec != Int64(last.timestamp.timeIntervalSince1970) {
            out.append(WorkoutRouteCoordinate(
                latitude: last.coordinate.latitude,
                longitude: last.coordinate.longitude,
                altitudeM: last.verticalAccuracy >= 0 ? (last.altitude * 10.0).rounded() / 10.0 : nil,
                speedMps: last.speed >= 0 ? (last.speed * 10.0).rounded() / 10.0 : nil,
                epochSec: Int64(last.timestamp.timeIntervalSince1970)
            ))
        }
        return out
    }

    /// Extrema-preserving min/max bucket downsampler: preserves first, last, exact global max/min,
    /// and per-bucket local peaks/valleys in strict chronological order so true peak HR (e.g. 174 bpm) is NEVER lost!
    public nonisolated static func downsampleTimedSamples(_ samples: [TimedHealthSample], maxPoints: Int) -> [TimedHealthSample] {
        guard samples.count > maxPoints, maxPoints >= 4 else { return samples }
        let sorted = samples.sorted { $0.date < $1.date }
        let n = sorted.count
        var selected = Set<Int>([0, n - 1])

        if let maxIdx = sorted.indices.max(by: { sorted[$0].value < sorted[$1].value }) {
            selected.insert(maxIdx)
        }
        if let minIdx = sorted.indices.min(by: { sorted[$0].value < sorted[$1].value }) {
            selected.insert(minIdx)
        }

        let bucketCount = max(1, (maxPoints - 2) / 2)
        let interiorCount = n - 2
        for b in 0..<bucketCount {
            let lo = 1 + Int(floor(Double(b) * Double(interiorCount) / Double(bucketCount)))
            let hi = min(1 + Int(floor(Double(b + 1) * Double(interiorCount) / Double(bucketCount))), n - 1)
            guard lo < hi else { continue }
            var bMinIdx = lo
            var bMaxIdx = lo
            for idx in lo..<hi {
                if sorted[idx].value < sorted[bMinIdx].value { bMinIdx = idx }
                if sorted[idx].value > sorted[bMaxIdx].value { bMaxIdx = idx }
            }
            selected.insert(bMinIdx)
            selected.insert(bMaxIdx)
        }

        return selected.sorted().map { sorted[$0] }
    }

    /// Resolves contiguous active (non-paused) intervals inside a workout from `.pause`/`.resume` events.
    public static func activeWorkoutIntervals(
        startDate: Date,
        endDate: Date,
        pauseEvents: [(isPause: Bool, date: Date)]
    ) -> [(Date, Date)] {
        guard endDate > startDate else { return [] }
        let relevant = pauseEvents
            .filter { $0.date > startDate && $0.date < endDate }
            .sorted { $0.date < $1.date }
        guard !relevant.isEmpty else { return [(startDate, endDate)] }

        var intervals: [(Date, Date)] = []
        var activeStart: Date? = startDate
        for ev in relevant {
            if ev.isPause {
                if let s = activeStart, ev.date > s {
                    intervals.append((s, ev.date))
                }
                activeStart = nil
            } else {
                if activeStart == nil {
                    activeStart = ev.date
                }
            }
        }
        if let s = activeStart, endDate > s {
            intervals.append((s, endDate))
        }
        return intervals.isEmpty ? [(startDate, endDate)] : intervals
    }

    /// Integrates dt-weighted Karvonen (%HRR) zone seconds (Z0..Z5) strictly over active (non-paused) intervals.
    public static func integrateKarvonenZoneSeconds(
        samples: [TimedHealthSample],
        activeIntervals: [(Date, Date)],
        maxHr: Double,
        restingHr: Double
    ) -> (
        z0: Int, z1: Int, z2: Int, z3: Int, z4: Int, z5: Int,
        avgHr: Double, minHr: Double, maxHr: Double, reachedZone4: Bool
    ) {
        guard !samples.isEmpty, !activeIntervals.isEmpty else {
            return (0, 0, 0, 0, 0, 0, 0, 0, 0, false)
        }
        let sorted = samples.sorted { $0.date < $1.date }
        let rhr = min(max(restingHr, 38.0), 95.0)
        let hrr = max(maxHr - rhr, 40.0)

        var z0Sec = 0.0, z1Sec = 0.0, z2Sec = 0.0, z3Sec = 0.0, z4Sec = 0.0, z5Sec = 0.0
        var weightedBpmSum = 0.0, totalDtSec = 0.0
        var peakBpm = 0.0, minBpm = 999.0
        var hitZone4 = false

        for idx in 0..<sorted.count {
            let s = sorted[idx]
            guard let activeSpan = activeIntervals.first(where: { s.date >= $0.0 && s.date < $0.1 }) else {
                continue
            }
            let bpm = s.value
            if bpm > peakBpm { peakBpm = bpm }
            if bpm < minBpm { minBpm = bpm }

            let nextSampleDate = (idx + 1 < sorted.count) ? sorted[idx + 1].date : activeSpan.1
            // Clip strictly at pause/end boundary so the last sample before a pause never bleeds into paused time!
            let clippedEnd = min(nextSampleDate, activeSpan.1)
            let dtSec = min(max(clippedEnd.timeIntervalSince(s.date), 1.0), 150.0)
            weightedBpmSum += bpm * dtSec
            totalDtSec += dtSec

            let hrrFrac = (bpm - rhr) / hrr
            if hrrFrac >= 0.90 {
                z5Sec += dtSec
                hitZone4 = true
            } else if hrrFrac >= 0.80 {
                z4Sec += dtSec
                hitZone4 = true
            } else if hrrFrac >= 0.70 {
                z3Sec += dtSec
            } else if hrrFrac >= 0.60 {
                z2Sec += dtSec
            } else if hrrFrac >= 0.50 {
                z1Sec += dtSec
            } else {
                z0Sec += dtSec
            }
        }

        let avgBpm = totalDtSec > 0
            ? (weightedBpmSum / totalDtSec)
            : (sorted.map(\.value).reduce(0, +) / Double(sorted.count))

        return (
            Int(z0Sec.rounded()),
            Int(z1Sec.rounded()),
            Int(z2Sec.rounded()),
            Int(z3Sec.rounded()),
            Int(z4Sec.rounded()),
            Int(z5Sec.rounded()),
            avgBpm,
            minBpm < 900 ? minBpm : 0,
            peakBpm,
            hitZone4
        )
    }

    public func computeWorkoutHRZones(workout: HKWorkout, age: Int? = nil, restingHr: Double? = nil) async -> WorkoutZoneDistribution {
        guard let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) else {
            return WorkoutZoneDistribution(
                workoutId: workout.uuid, activityType: workout.workoutActivityType, durationMinutes: workout.duration / 60.0,
                activeCalories: 0, z0Seconds: 0, z1Seconds: 0, z2Seconds: 0, z3Seconds: 0, z4Seconds: 0, z5Seconds: 0,
                avgHeartRate: 0, minHeartRate: 0, maxHeartRate: 0, samples: [], reachedZone4: false
            )
        }
        let pred = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate, options: [])
        let sortAsc = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())

        // Authoritative Apple Fitness / HKWorkout summary statistics (exact match to Apple Fitness app!).
        let officialHrStats = workout.statistics(for: hrType)
        let officialAvgHr: Double? = {
            guard let v = officialHrStats?.averageQuantity()?.doubleValue(for: bpmUnit), (28.0...235.0).contains(v) else { return nil }
            return v
        }()
        let officialMinHr: Double? = {
            guard let v = officialHrStats?.minimumQuantity()?.doubleValue(for: bpmUnit), (28.0...235.0).contains(v) else { return nil }
            return v
        }()
        let officialMaxHr: Double? = {
            guard let v = officialHrStats?.maximumQuantity()?.doubleValue(for: bpmUnit), (28.0...235.0).contains(v) else { return nil }
            return v
        }()

        let rawSamples: [HKQuantitySample] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: hrType, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sortAsc]) { _, res, _ in
                continuation.resume(returning: (res as? [HKQuantitySample]) ?? [])
            }
            healthStore.execute(q)
        }

        // Exclude WHOOP HealthKit rows so external WHOOP syncs never contaminate Watch workouts;
        // still allow genuine chest-strap / 3rd-party HR sensors cleanly!
        let nonWhoopSamples = rawSamples.filter { !Self.isWhoopHealthKitSource($0) }
        let workoutIsWatch = (workout.sourceRevision.productType?.hasPrefix("Watch") == true)
            || (workout.device?.model?.localizedCaseInsensitiveContains("Watch") == true)
        let filteredRawSamples: [HKQuantitySample] = {
            guard workoutIsWatch, !nonWhoopSamples.isEmpty else { return nonWhoopSamples }
            if let dev = workout.device {
                let sameDevice = nonWhoopSamples.filter { $0.device == dev }
                if sameDevice.count >= 3 { return sameDevice }
            }
            let watchOnly = nonWhoopSamples.filter {
                ($0.sourceRevision.productType?.hasPrefix("Watch") == true)
                    || ($0.device?.model?.localizedCaseInsensitiveContains("Watch") == true)
            }
            return watchOnly.count >= 3 ? watchOnly : nonWhoopSamples
        }()

        let timedSamples: [TimedHealthSample] = filteredRawSamples.compactMap { s in
            let bpm = s.quantity.doubleValue(for: bpmUnit)
            return (28...235).contains(bpm) ? TimedHealthSample(date: s.startDate, value: bpm) : nil
        }
        guard !timedSamples.isEmpty else {
            let fallbackAct: Double = {
                if let actType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
                   let v = workout.statistics(for: actType)?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                   v > 0 {
                    return v
                }
                if let legacy = workout.totalEnergyBurned?.doubleValue(for: .kilocalorie()), legacy > 0 {
                    return legacy
                }
                return 0
            }()
            return WorkoutZoneDistribution(
                workoutId: workout.uuid, activityType: workout.workoutActivityType, durationMinutes: workout.duration / 60.0,
                activeCalories: fallbackAct,
                z0Seconds: 0, z1Seconds: 0, z2Seconds: 0, z3Seconds: 0, z4Seconds: 0, z5Seconds: 0,
                avgHeartRate: officialAvgHr ?? 0,
                minHeartRate: officialMinHr ?? 0,
                maxHeartRate: officialMaxHr ?? 0,
                samples: [],
                reachedZone4: false
            )
        }

        let effAge = Double(min(max(age ?? configuredAgeYears, 13), 95))
        let maxHR: Double = {
            if let ov = configuredMaxHrOverride, ov >= 120 && ov <= 230 { return Double(ov) }
            return max(125.0, 208.0 - 0.7 * effAge)
        }()
        let rhr = min(max(restingHr ?? configuredRestingHrBpm, 38.0), 95.0)

        let pauseEvents: [(isPause: Bool, date: Date)] = (workout.workoutEvents ?? []).compactMap { ev in
            if ev.type == .pause { return (true, ev.dateInterval.start) }
            if ev.type == .resume { return (false, ev.dateInterval.start) }
            return nil
        }
        let activeSpans = Self.activeWorkoutIntervals(
            startDate: workout.startDate,
            endDate: workout.endDate,
            pauseEvents: pauseEvents
        )
        let activeSamples = timedSamples.filter { s in
            activeSpans.contains { s.date >= $0.0 && s.date < $0.1 }
        }
        let integrated = Self.integrateKarvonenZoneSeconds(
            samples: timedSamples,
            activeIntervals: activeSpans,
            maxHr: maxHR,
            restingHr: rhr
        )
        let durMin = workout.duration / 60.0

        let workoutActKcal: Double = {
            if let actType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
               let v = workout.statistics(for: actType)?.sumQuantity()?.doubleValue(for: .kilocalorie()),
               v > 0 {
                return v
            }
            if let legacy = workout.totalEnergyBurned?.doubleValue(for: .kilocalorie()), legacy > 0 {
                return legacy
            }
            return 0
        }()

        return WorkoutZoneDistribution(
            workoutId: workout.uuid,
            activityType: workout.workoutActivityType,
            durationMinutes: durMin,
            activeCalories: workoutActKcal,
            z0Seconds: integrated.z0,
            z1Seconds: integrated.z1,
            z2Seconds: integrated.z2,
            z3Seconds: integrated.z3,
            z4Seconds: integrated.z4,
            z5Seconds: integrated.z5,
            avgHeartRate: officialAvgHr ?? integrated.avgHr,
            minHeartRate: officialMinHr ?? integrated.minHr,
            maxHeartRate: officialMaxHr ?? integrated.maxHr,
            samples: activeSamples.isEmpty ? timedSamples : activeSamples,
            reachedZone4: integrated.reachedZone4
        )
    }

    private func querySumQuantity(_ id: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date) async -> Double? {
        guard let t = HKQuantityType.quantityType(forIdentifier: id) else { return nil }
        let timePred = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let pred = excludingOwnSourcePredicate(from: timePred)
        return await withCheckedContinuation { continuation in
            let q = HKStatisticsQuery(quantityType: t, quantitySamplePredicate: pred, options: .cumulativeSum) { _, stats, _ in
                if let qty = stats?.sumQuantity() {
                    let v = qty.doubleValue(for: unit)
                    continuation.resume(returning: v > 0 ? v : nil)
                } else {
                    continuation.resume(returning: nil)
                }
            }
            healthStore.execute(q)
        }
    }

    private func queryMeanQuantity(_ id: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date) async -> Double? {
        guard let t = HKQuantityType.quantityType(forIdentifier: id) else { return nil }
        let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let samples: [HKQuantitySample] = await withCheckedContinuation { continuation in
            let q = HKSampleQuery(sampleType: t, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, res, _ in
                continuation.resume(returning: (res as? [HKQuantitySample]) ?? [])
            }
            healthStore.execute(q)
        }
        let cleanSamples = samples.filter { !Self.isWhoopHealthKitSource($0) }
        guard !cleanSamples.isEmpty else { return nil }
        let vals = cleanSamples.map { $0.quantity.doubleValue(for: unit) }
        return vals.reduce(0, +) / Double(vals.count)
    }

    /// Launches the paired Apple Watch companion app (`ImprovingWatch`) in the foreground/background
    /// and delivers `HKWorkoutConfiguration` to `WKApplicationDelegate.handle(_ workoutConfiguration:)`.
    public func startWatchWorkoutApp(with configuration: HKWorkoutConfiguration) async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw NSError(domain: "ImprovingHealthKit", code: 1, userInfo: [NSLocalizedDescriptionKey: "HealthKit no disponible"])
        }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.healthStore.startWatchApp(with: configuration) { success, error in
                if let error {
                    cont.resume(throwing: error)
                } else if success {
                    cont.resume(returning: ())
                } else {
                    cont.resume(throwing: NSError(
                        domain: "ImprovingHealthKit",
                        code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "No se pudo abrir la app en el Apple Watch."]
                    ))
                }
            }
        }
    }

    /// Writes a completed iPhone-recorded live workout (including optional GPS `HKWorkoutRoute` and HR samples)
    /// directly into Apple Health using `HKWorkoutBuilder` + `HKWorkoutRouteBuilder`.
    public func saveLiveRecordedWorkout(
        sessionId: String,
        activityType: HKWorkoutActivityType,
        title: String,
        isIndoor: Bool,
        isOpenWater: Bool = false,
        poolLengthMeters: Double? = nil,
        startDate: Date,
        endDate: Date,
        pauseIntervals: [(pause: Date, resume: Date)] = [],
        activeKcal: Double,
        distanceMeters: Double? = nil,
        hrSamples: [(date: Date, bpm: Double)] = [],
        routeLocations: [CLLocation] = []
    ) async throws -> UUID {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw NSError(domain: "ImprovingHealthKit", code: 1, userInfo: [NSLocalizedDescriptionKey: "HealthKit no disponible"])
        }
        let safeEnd = max(endDate, startDate.addingTimeInterval(5))
        var shareTypes: Set<HKSampleType> = [HKObjectType.workoutType()]
        if let qHr = HKQuantityType.quantityType(forIdentifier: .heartRate) { shareTypes.insert(qHr) }
        if let qKcal = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) { shareTypes.insert(qKcal) }
        if let qWalk = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning) { shareTypes.insert(qWalk) }
        if let qCycle = HKQuantityType.quantityType(forIdentifier: .distanceCycling) { shareTypes.insert(qCycle) }
        if let qSwim = HKQuantityType.quantityType(forIdentifier: .distanceSwimming) { shareTypes.insert(qSwim) }
        if !routeLocations.isEmpty {
            shareTypes.insert(HKSeriesType.workoutRoute())
        }
        try await healthStore.requestAuthorization(toShare: shareTypes, read: [])

        let config = HKWorkoutConfiguration()
        config.activityType = activityType
        config.locationType = isIndoor ? .indoor : .outdoor
        if activityType == .swimming {
            config.swimmingLocationType = isOpenWater ? .openWater : .pool
            if !isOpenWater, let poolM = poolLengthMeters, poolM >= 10 {
                config.lapLength = HKQuantity(unit: .meter(), doubleValue: min(poolM, 100))
            }
        }

        let builder = HKWorkoutBuilder(healthStore: healthStore, configuration: config, device: .local())
        try await builder.beginCollection(at: startDate)

        var metadata: [String: Any] = [
            HKMetadataKeyIndoorWorkout: isIndoor,
            HKMetadataKeyExternalUUID: sessionId,
            HKMetadataKeyWorkoutBrandName: title
        ]
        if activityType == .swimming {
            metadata[HKMetadataKeySwimmingLocationType] = (isOpenWater ? HKWorkoutSwimmingLocationType.openWater : .pool).rawValue
            if !isOpenWater, let poolM = poolLengthMeters, poolM >= 10 {
                metadata[HKMetadataKeyLapLength] = HKQuantity(unit: .meter(), doubleValue: min(poolM, 100))
            }
        }
        try await builder.addMetadata(metadata)

        var events: [HKWorkoutEvent] = []
        for interval in pauseIntervals where interval.resume > interval.pause {
            let pStart = max(startDate, min(interval.pause, safeEnd))
            let pEnd = max(pStart, min(interval.resume, safeEnd))
            if pEnd > pStart {
                events.append(HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: pStart, duration: 0), metadata: nil))
                events.append(HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: pEnd, duration: 0), metadata: nil))
            }
        }
        if !events.isEmpty {
            try await builder.addWorkoutEvents(events)
        }

        var samplesToAdd: [HKSample] = []
        if activeKcal > 0, let kcalType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) {
            samplesToAdd.append(HKQuantitySample(
                type: kcalType,
                quantity: HKQuantity(unit: .kilocalorie(), doubleValue: activeKcal),
                start: startDate,
                end: safeEnd
            ))
        }
        if let distM = distanceMeters, distM >= 5.0 {
            let distId: HKQuantityTypeIdentifier = {
                switch activityType {
                case .cycling, .handCycling: return .distanceCycling
                case .swimming: return .distanceSwimming
                default: return .distanceWalkingRunning
                }
            }()
            if let distType = HKQuantityType.quantityType(forIdentifier: distId) {
                samplesToAdd.append(HKQuantitySample(
                    type: distType,
                    quantity: HKQuantity(unit: .meter(), doubleValue: distM),
                    start: startDate,
                    end: safeEnd
                ))
            }
        }
        if !hrSamples.isEmpty, let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) {
            let bpmUnit = HKUnit.count().unitDivided(by: .minute())
            for s in hrSamples where s.bpm >= 30 && s.bpm <= 235 && s.date >= startDate && s.date <= safeEnd {
                samplesToAdd.append(HKQuantitySample(
                    type: hrType,
                    quantity: HKQuantity(unit: bpmUnit, doubleValue: s.bpm),
                    start: s.date,
                    end: s.date
                ))
            }
        }
        if !samplesToAdd.isEmpty {
            try await builder.addSamples(samplesToAdd)
        }

        try await builder.endCollection(at: safeEnd)
        guard let finished = try await builder.finishWorkout() else {
            throw NSError(domain: "ImprovingHealthKit", code: 3, userInfo: [NSLocalizedDescriptionKey: "No se pudo finalizar el entreno en Apple Salud."])
        }

        if routeLocations.count >= 2 {
            let routeBuilder = HKWorkoutRouteBuilder(healthStore: healthStore, device: .local())
            let chunks = stride(from: 0, to: routeLocations.count, by: 100).map {
                Array(routeLocations[$0..<min($0 + 100, routeLocations.count)])
            }
            for chunk in chunks {
                try await routeBuilder.insertRouteData(chunk)
            }
            _ = try await routeBuilder.finishRoute(with: finished, metadata: nil)
        }
        return finished.uuid
    }

    private func workoutMetadata(
        for type: HKWorkoutActivityType,
        isIndoor: Bool,
        isOpenWater: Bool = false
    ) -> (icon: String, name: String, category: String, isStrength: Bool) {
        switch type {
        case .running:
            return ("figure.run", isIndoor ? "Correr en cinta" : "Correr al aire libre", "Carrera", false)
        case .walking:
            return ("figure.walk", isIndoor ? "Caminar en cinta" : "Caminar al aire libre", "Caminata", false)
        case .hiking:
            return ("figure.hiking", "Senderismo", "Aire libre", false)
        case .trackAndField:
            return ("figure.track.and.field", "Atletismo (pista)", "Carrera", false)
        case .wheelchairWalkPace:
            return ("figure.roll", "Silla de ruedas (paseo)", "Caminata", false)
        case .wheelchairRunPace:
            return ("figure.roll.runningpace", "Silla de ruedas (carrera)", "Carrera", false)
        case .cycling:
            return (isIndoor ? "figure.indoor.cycle" : "figure.outdoor.cycle", isIndoor ? "Bici estática" : "Bici al aire libre", "Ciclismo", false)
        case .handCycling:
            return ("figure.hand.cycling", "Handbike", "Ciclismo", false)
        case .swimBikeRun:
            return ("figure.run", "Triatlón", "Multideporte", false)
        case .swimming:
            if isOpenWater {
                return ("figure.open.water.swim", "Nadar en aguas abiertas", "Natación", false)
            }
            return ("figure.pool.swim", "Nadar en piscina", "Natación", false)
        case .traditionalStrengthTraining:
            return ("figure.strengthtraining.traditional", "Fuerza tradicional", "Fuerza", true)
        case .functionalStrengthTraining:
            return ("figure.strengthtraining.functional", "Fuerza funcional", "Fuerza", true)
        case .crossTraining:
            return ("figure.cross.training", "Cross-training", "Fuerza", true)
        case .coreTraining:
            return ("figure.core.training", "Entrenamiento de core", "Fuerza", true)
        case .preparationAndRecovery:
            return ("figure.cooldown", "Preparación y recuperación", "Movilidad", false)
        case .highIntensityIntervalTraining:
            return ("figure.highintensity.intervaltraining", "HIIT", "Cardio", false)
        case .mixedCardio:
            return ("figure.mixed.cardio", "Cardio mixto", "Cardio", false)
        case .elliptical:
            return ("figure.elliptical", "Elíptica", "Cardio", false)
        case .rowing:
            return ("figure.rower", isIndoor ? "Remo indoor" : "Remo al aire libre", "Cardio", false)
        case .stairClimbing:
            return ("figure.stair.stepper", "Escaladora", "Cardio", false)
        case .stairs:
            return ("figure.stairs", "Subir escaleras", "Cardio", false)
        case .stepTraining:
            return ("figure.step.training", "Step", "Cardio", false)
        case .jumpRope:
            return ("figure.jumprope", "Saltar a la comba", "Cardio", false)
        case .cardioDance:
            return ("figure.dance", "Baile cardio", "Cardio", false)
        case .socialDance:
            return ("figure.socialdance", "Baile social", "Cardio", false)
        case .fitnessGaming:
            return ("gamecontroller.fill", "Fitness gaming", "Cardio", false)
        case .soccer:
            return ("figure.soccer", "Fútbol", "Deporte", false)
        case .basketball:
            return ("figure.basketball", "Baloncesto", "Deporte", false)
        case .volleyball:
            return ("figure.volleyball", "Voleibol", "Deporte", false)
        case .handball:
            return ("figure.handball", "Balonmano", "Deporte", false)
        case .rugby:
            return ("figure.rugby", "Rugby", "Deporte", false)
        case .americanFootball:
            return ("figure.american.football", "Fútbol americano", "Deporte", false)
        case .australianFootball:
            return ("figure.australian.football", "Fútbol australiano", "Deporte", false)
        case .baseball:
            return ("figure.baseball", "Béisbol", "Deporte", false)
        case .softball:
            return ("figure.softball", "Sóftbol", "Deporte", false)
        case .cricket:
            return ("figure.cricket", "Críquet", "Deporte", false)
        case .hockey:
            return ("figure.hockey", "Hockey", "Deporte", false)
        case .lacrosse:
            return ("figure.lacrosse", "Lacrosse", "Deporte", false)
        case .tennis:
            return ("figure.tennis", "Tenis", "Deporte", false)
        case .pickleball:
            return ("figure.tennis", "Pickleball", "Deporte", false)
        case .badminton:
            return ("figure.badminton", "Bádminton", "Deporte", false)
        case .squash:
            return ("figure.squash", "Squash", "Deporte", false)
        case .tableTennis:
            return ("figure.table.tennis", "Tenis de mesa", "Deporte", false)
        case .racquetball:
            return ("figure.racquetball", "Raquetbol / Frontón", "Deporte", false)
        case .golf:
            return ("figure.golf", "Golf", "Deporte", false)
        case .bowling:
            return ("figure.bowling", "Bolos", "Deporte", false)
        case .curling:
            return ("figure.curling", "Curling", "Deporte", false)
        case .archery:
            return ("figure.archery", "Tiro con arco", "Deporte", false)
        case .discSports:
            return ("figure.disc.sports", "Deportes de disco", "Deporte", false)
        case .boxing:
            return ("figure.boxing", "Boxeo", "Combate", false)
        case .kickboxing:
            return ("figure.kickboxing", "Kickboxing", "Combate", false)
        case .martialArts:
            return ("figure.martial.arts", "Artes marciales", "Combate", false)
        case .wrestling:
            return ("figure.wrestling", "Lucha", "Combate", false)
        case .fencing:
            return ("figure.fencing", "Esgrima", "Combate", false)
        case .climbing:
            return ("figure.climbing", "Escalada", "Deporte", true)
        case .gymnastics:
            return ("figure.gymnastics", "Gimnasia", "Fuerza", true)
        case .downhillSkiing:
            return ("figure.skiing.downhill", "Esquí alpino", "Nieve", false)
        case .crossCountrySkiing:
            return ("figure.skiing.crosscountry", "Esquí de fondo", "Nieve", false)
        case .snowboarding:
            return ("figure.snowboarding", "Snowboard", "Nieve", false)
        case .snowSports:
            return ("snowflake", "Deportes de nieve", "Nieve", false)
        case .skatingSports:
            return ("figure.skating", "Patinaje", "Aire libre", false)
        case .surfingSports:
            return ("figure.surfing", "Surf", "Agua", false)
        case .paddleSports:
            return ("figure.water.fitness", "Kayak / Paddle surf", "Agua", false)
        case .sailing:
            return ("figure.sailing", "Vela", "Agua", false)
        case .waterFitness:
            return ("figure.water.fitness", "Aquagym", "Agua", false)
        case .waterPolo:
            return ("figure.waterpolo", "Waterpolo", "Agua", false)
        case .waterSports:
            return ("water.waves", "Deportes acuáticos", "Agua", false)
        case .underwaterDiving:
            return ("water.waves", "Buceo", "Agua", false)
        case .equestrianSports:
            return ("figure.equestrian.sports", "Equitación", "Aire libre", false)
        case .fishing:
            return ("figure.fishing", "Pesca", "Aire libre", false)
        case .hunting:
            return ("figure.hunting", "Caza", "Aire libre", false)
        case .play:
            return ("figure.play", "Juego activo", "Actividad", false)
        case .yoga:
            return ("figure.yoga", "Yoga", "Movilidad", false)
        case .pilates:
            return ("figure.pilates", "Pilates", "Movilidad", false)
        case .barre:
            return ("figure.barre", "Barre", "Movilidad", false)
        case .flexibility:
            return ("figure.flexibility", "Flexibilidad", "Movilidad", false)
        case .taiChi:
            return ("figure.taichi", "Tai Chi", "Movilidad", false)
        case .mindAndBody:
            return ("figure.mind.and.body", "Mente y cuerpo", "Movilidad", false)
        case .cooldown:
            return ("figure.cooldown", "Enfriamiento", "Movilidad", false)
        default:
            return ("figure.cross.training", "Entrenamiento", "Actividad", false)
        }
    }
}
#endif

// MARK: - Pure Shared Physiology Types (macOS + iOS)

public enum HRVCalculationMethod: String, Codable, CaseIterable, Identifiable, Sendable {
    case bevel = "bevel"
    case whoop = "whoop"
    case appleHealth = "appleHealth"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bevel: return "Equilibrado"
        case .whoop: return "Rendimiento"
        case .appleHealth: return "Estándar"
        }
    }

    public var pickerSubtitle: String {
        switch self {
        case .bevel: return "Toda la noche"
        case .whoop: return "Sueño profundo"
        case .appleHealth: return "Nativo SDNN"
        }
    }

    public var shortLabel: String {
        switch self {
        case .bevel: return "Equilibrado · RMSSD"
        case .whoop: return "Rendimiento · SWS"
        case .appleHealth: return "Estándar · SDNN"
        }
    }

    public var technicalSubtitle: String {
        switch self {
        case .bevel:
            return "Calcula tu VFC latido a latido (RMSSD) y pulso medio durante toda la noche con una base estable de 60 días. Ideal para un seguimiento diario equilibrado y sin altibajos."
        case .whoop:
            return "Prioriza tu VFC (RMSSD) y pulso del sueño profundo (SWS) con una base reactiva de 30 días e integra la calidad del sueño. Detecta antes la fatiga y los picos de carga."
        case .appleHealth:
            return "Usa directamente las lecturas nativas SDNN y la FCR registrada en Salud con una base de 60 días. Mantiene tus cifras alineadas con los registros estándar del reloj."
        }
    }

    public var rhrMethodLabel: String {
        switch self {
        case .bevel: return "FCR media nocturna"
        case .whoop: return "FCR sueño profundo"
        case .appleHealth: return "FCR nativa Salud"
        }
    }

    public var baselineWindowDays: Int {
        switch self {
        case .bevel: return 60
        case .whoop: return 30
        case .appleHealth: return 60
        }
    }

    public var hrvPopulationScale: Double {
        switch self {
        case .bevel: return 1.00
        case .whoop: return 1.08
        case .appleHealth: return 1.18
        }
    }

    public var hrvPopulationSigma: Double {
        switch self {
        case .bevel: return 0.24
        case .whoop: return 0.26
        case .appleHealth: return 0.28
        }
    }

    public var hrvFloorSigma: Double {
        switch self {
        case .bevel: return 0.14
        case .whoop: return 0.16
        case .appleHealth: return 0.17
        }
    }

    public var recoveryWeights: (hrv: Double, rhr: Double, sleep: Double, resp: Double) {
        switch self {
        case .bevel: return (0.62, 0.33, 0.00, 0.05)
        case .whoop: return (0.55, 0.25, 0.15, 0.05)
        case .appleHealth: return (0.52, 0.33, 0.10, 0.05)
        }
    }

    public var recoveryLogisticParams: (slope: Double, offset: Double) {
        switch self {
        case .bevel: return (1.18, 0.42)
        case .whoop: return (1.24, 0.45)
        case .appleHealth: return (1.18, 0.42)
        }
    }

    public var stressHrvSensitivity: Double {
        switch self {
        case .bevel: return 0.45
        case .whoop: return 0.55
        case .appleHealth: return 0.25
        }
    }

    public var stressHrvGainBounds: (min: Double, max: Double) {
        switch self {
        case .bevel: return (0.86, 1.18)
        case .whoop: return (0.84, 1.22)
        case .appleHealth: return (0.92, 1.10)
        }
    }

    public var calibrationSummaryBadges: [String] {
        switch self {
        case .bevel:
            return ["VFC: Toda la noche (RMSSD)", "FCR: Media nocturna", "Base estable: 60 días", "Pesos: 62/33/0/5 %"]
        case .whoop:
            return ["VFC: Sueño profundo (RMSSD)", "FCR: Sueño profundo", "Base reactiva: 30 días", "Pesos: 55/25/15/5 %"]
        case .appleHealth:
            return ["VFC: SDNN nativo", "FCR: Nativa Salud", "Base estándar: 60 días", "Pesos: 52/33/10/5 %"]
        }
    }

    public var usesEwmaBaselineDecay: Bool {
        self == .whoop
    }

    public var ewmaHalfLifeDays: Double {
        switch self {
        case .whoop: return 11.0
        case .bevel, .appleHealth: return 30.0
        }
    }

    public var usesWhoopStressScale: Bool {
        self == .whoop
    }

    public var sleepConsistencyWindowDays: Int {
        switch self {
        case .whoop: return 4
        case .bevel, .appleHealth: return 14
        }
    }

    /// Fraction of accumulated 7d sleep debt added to tonight's Sleep Need (WHOOP = 100%, Bevel amortizes ~38%/night).
    public var sleepDebtAmortizationFactor: Double {
        switch self {
        case .whoop: return 1.00
        case .bevel: return 0.38
        case .appleHealth: return 0.50
        }
    }

    public static func stress0to3Value(_ score0to100: Int) -> Double {
        let clamped = min(max(Double(score0to100), 0.0), 100.0)
        return ((clamped / 100.0) * 3.0 * 10.0).rounded() / 10.0
    }

    public static func formatStressValue(_ score0to100: Int, method: HRVCalculationMethod) -> String {
        if method.usesWhoopStressScale {
            return String(format: "%.1f", locale: Locale(identifier: "es_ES"), stress0to3Value(score0to100))
        }
        return "\(score0to100)"
    }

    public static func inferFromLabel(_ label: String?, fallback: HRVCalculationMethod = .bevel) -> HRVCalculationMethod {
        guard let raw = label?.uppercased(), !raw.isEmpty else { return fallback }
        if raw.contains("SDNN") || raw.contains("ESTÁNDAR") || raw.contains("ESTANDAR") { return .appleHealth }
        if raw.contains("WHOOP") || raw.contains("RENDIMIENTO") || raw.contains("SWS") || raw.contains("SUEÑO PROFUNDO") || raw.contains("SUENO PROFUNDO") { return .whoop }
        if raw.contains("BEVEL") || raw.contains("EQUILIBRADO") || raw.contains("RMSSD") { return .bevel }
        return fallback
    }

    /// Formats a stored `hrvMethodLabel` for UI display, transparently upgrading legacy persisted
    /// protocol labels ("Bevel", "WHOOP (...)", "Apple Salud") to the new intuitive trademark-free names
    /// while preserving real hardware source tags ("WHOOP 4.0", "Helio Strap", etc.).
    public static func displayMethodLabel(_ raw: String?) -> String? {
        guard let s = raw, !s.isEmpty else { return nil }
        return s
            .replacingOccurrences(of: "Bevel (Todo el sueño)", with: "Equilibrado (Toda la noche)")
            .replacingOccurrences(of: "Bevel (", with: "Equilibrado (")
            .replacingOccurrences(of: "RMSSD · Bevel", with: "RMSSD · Equilibrado")
            .replacingOccurrences(of: "SDNN · Bevel", with: "SDNN · Equilibrado")
            .replacingOccurrences(of: "WHOOP (", with: "Rendimiento (")
            .replacingOccurrences(of: "(WHOOP SWS)", with: "(SWS)")
            .replacingOccurrences(of: "SDNN · Apple Salud (Nocturna)", with: "SDNN · Estándar (Nocturna)")
            .replacingOccurrences(of: "SDNN · Apple Salud", with: "SDNN · Estándar (Salud)")
    }
}

public struct DetectedNapSession: Codable, Equatable, Hashable, Sendable {
    public let startDate: Date
    public let endDate: Date
    public let asleepMinutes: Int
    public let sourceName: String?

    public init(startDate: Date, endDate: Date, asleepMinutes: Int, sourceName: String? = nil) {
        self.startDate = startDate
        self.endDate = endDate
        self.asleepMinutes = asleepMinutes
        self.sourceName = sourceName
    }
}

public enum BiologicalSexProfile: String, Codable, Sendable {
    case male = "male"
    case female = "female"
    case nonBinary = "nonBinary"

    public var banisterB: Double {
        switch self {
        case .male: return 1.92
        case .female: return 1.67
        case .nonBinary: return 1.795
        }
    }
}

public struct UserPhysiologyProfileConfig: Codable, Sendable {
    public var ageYears: Double
    public var sex: BiologicalSexProfile
    public var weightKg: Double
    public var heightCm: Double
    public var bodyFatPct: Double?
    public var maxHrOverride: Int?

    public init(
        ageYears: Double = 24.0,
        sex: BiologicalSexProfile = .male,
        weightKg: Double = 70.0,
        heightCm: Double = 176.0,
        bodyFatPct: Double? = nil,
        maxHrOverride: Int? = nil
    ) {
        self.ageYears = ageYears
        self.sex = sex
        self.weightKg = weightKg
        self.heightCm = heightCm
        self.bodyFatPct = bodyFatPct
        self.maxHrOverride = maxHrOverride
    }
}
