import Foundation
import SwiftUI
import AppleWatchReader

// MARK: - M1: Multi-Sensor Automatic Nap Detection Models

enum NapDetectionSource: String, Codable, Equatable, Hashable, Sendable {
    case healthKit      // Native Apple Watch / Apple Health sleepAnalysis secondary block
    case helioStrap     // Native Amazfit Helio Strap shortSleeps / Zepp nap block
    case whoopBLE       // WHOOP 4.0 / 5.0 multi-signal 5-min bins
    case dualFusion     // Confirmed jointly by WHOOP BLE + Apple Watch stillness/steps
    case watchInferred  // Apple Watch inferred from resting HR dip + 0 steps + basal kcal
    case helioInferred  // Amazfit Helio Strap inferred from resting HR dip + 0 steps + basal kcal
    case manual         // Manually logged or adjusted by the user

    var displayBadge: String {
        switch self {
        case .healthKit: return "Apple Watch"
        case .helioStrap: return "Helio Strap"
        case .whoopBLE: return "WHOOP"
        case .dualFusion: return "Fusión Dual"
        case .watchInferred: return "Watch (inferida)"
        case .helioInferred: return "Helio (inferida)"
        case .manual: return "Manual"
        }
    }

    var icon: String {
        switch self {
        case .healthKit: return "applewatch"
        case .helioStrap: return "waveform.path.ecg"
        case .whoopBLE: return "waveform.path.ecg"
        case .dualFusion: return "arrow.triangle.merge"
        case .watchInferred: return "applewatch.radiowaves.left.and.right"
        case .helioInferred: return "waveform.path.ecg"
        case .manual: return "hand.tap.fill"
        }
    }
}

enum NapConfirmationStatus: String, Codable, Equatable, Hashable, Sendable {
    case confirmed            // Active in sleep credit, sleep debt, planner & Body Battery
    case pendingConfirmation  // Detected automatically — awaits 1-tap user confirmation
    case dismissed            // Rejected by user — blocks re-detection of this interval
}

struct NapSessionRecord: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: String
    var startEpochSec: Int64
    var endEpochSec: Int64
    var durationMinutes: Int
    var source: NapDetectionSource
    var confidencePct: Int
    var status: NapConfirmationStatus
    var avgHrBpm: Double? = nil
    var hrvMs: Double? = nil
    var energyRechargePct: Int? = nil
    var stages: [SleepStageBlock]? = nil
    var didNotify: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, startEpochSec, endEpochSec, durationMinutes, source, confidencePct
        case status, avgHrBpm, hrvMs, energyRechargePct, stages, didNotify
    }

    init(
        id: String,
        startEpochSec: Int64,
        endEpochSec: Int64,
        durationMinutes: Int,
        source: NapDetectionSource,
        confidencePct: Int,
        status: NapConfirmationStatus,
        avgHrBpm: Double? = nil,
        hrvMs: Double? = nil,
        energyRechargePct: Int? = nil,
        stages: [SleepStageBlock]? = nil,
        didNotify: Bool = false
    ) {
        self.id = id
        self.startEpochSec = startEpochSec
        self.endEpochSec = endEpochSec
        self.durationMinutes = durationMinutes
        self.source = source
        self.confidencePct = confidencePct
        self.status = status
        self.avgHrBpm = avgHrBpm
        self.hrvMs = hrvMs
        self.energyRechargePct = energyRechargePct
        self.stages = stages
        self.didNotify = didNotify
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        startEpochSec = try c.decode(Int64.self, forKey: .startEpochSec)
        endEpochSec = try c.decode(Int64.self, forKey: .endEpochSec)
        durationMinutes = try c.decode(Int.self, forKey: .durationMinutes)
        source = try c.decodeIfPresent(NapDetectionSource.self, forKey: .source) ?? .whoopBLE
        confidencePct = try c.decodeIfPresent(Int.self, forKey: .confidencePct) ?? 85
        status = try c.decodeIfPresent(NapConfirmationStatus.self, forKey: .status) ?? .pendingConfirmation
        avgHrBpm = try c.decodeIfPresent(Double.self, forKey: .avgHrBpm)
        hrvMs = try c.decodeIfPresent(Double.self, forKey: .hrvMs)
        energyRechargePct = try c.decodeIfPresent(Int.self, forKey: .energyRechargePct)
        stages = try c.decodeIfPresent([SleepStageBlock].self, forKey: .stages)
        didNotify = try c.decodeIfPresent(Bool.self, forKey: .didNotify) ?? false
    }

    var sleepCreditMinutes: Int {
        guard durationMinutes > 0 else { return 0 }
        return min(Int((Double(durationMinutes) * 0.85).rounded()), 90)
    }

    func timeRangeLabel(calendar: Calendar = .current) -> String {
        let s = Date(timeIntervalSince1970: TimeInterval(startEpochSec))
        let e = Date(timeIntervalSince1970: TimeInterval(endEpochSec))
        return "\(AppFormatters.hhmmString(from: s, calendar: calendar)) – \(AppFormatters.hhmmString(from: e, calendar: calendar))"
    }

    /// True if nap ended late (>= 17:30 local) or exceeded 75 min, which may soften nocturnal sleep pressure.
    func isLateOrLongCircadianWarning(calendar: Calendar = .current) -> Bool {
        if durationMinutes > 75 { return true }
        let e = Date(timeIntervalSince1970: TimeInterval(endEpochSec))
        let comps = calendar.dateComponents([.hour, .minute], from: e)
        let mod = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        return mod >= 17 * 60 + 30
    }

    /// Approximate expected Body Battery recharge shown on nap cards before full timeline recomputation.
    var estimatedEnergyRechargePct: Int {
        if let exact = energyRechargePct, exact > 0 { return exact }
        return min(max(Int((Double(durationMinutes) * 0.22).rounded()), 4), 16)
    }
}

// MARK: - M2: Immutable Apple Watch / HealthKit Raw Layer & Dual-Sensor Provenance

struct WatchRawNapSpan: Codable, Equatable, Hashable, Sendable {
    var startEpochSec: Int64
    var endEpochSec: Int64
    var asleepMinutes: Int
    var sourceName: String? = nil
}

/// Immutable per-day raw telemetry layer populated strictly by Apple Watch / HealthKit.
/// Stored separately in SQLite `watch_raw_days` so HealthKit syncs NEVER overwrite WHOOP BLE metrics,
/// and WHOOP BLE offloads / fusion mode switches NEVER destroy Apple Watch stages, GPS, steps, or vitals!
struct WatchRawDaySnapshot: Codable, Equatable, Sendable {
    let dateIso: String
    var capturedAtEpoch: Double
    var asleepMinutes: Int? = nil
    var inBedMinutes: Int? = nil
    var deepMinutes: Int? = nil
    var remMinutes: Int? = nil
    var coreMinutes: Int? = nil
    var awakeMinutes: Int? = nil
    var sleepSession: SleepSessionDetail? = nil
    var healthKitNaps: [WatchRawNapSpan] = []
    var hrvMs: Double? = nil
    var hrvMethodLabel: String? = nil
    var hrvSampleCount: Int? = nil
    var restingHrBpm: Double? = nil
    var sleepingMeanHrBpm: Double? = nil
    var liveHrBpm: Int? = nil
    var respRateRpm: Double? = nil
    var spo2Percent: Double? = nil
    var wristTempAbsoluteC: Double? = nil
    var wristTempDeltaC: Double? = nil
    /// Valid worn asleep minute count behind `wristTempAbsoluteC` (e.g. Helio BLE Type 46 full-night samples >= 30).
    /// Prevents sparse incremental 5–20 min edge syncs from overwriting a full-night temperature average!
    var wristTempSampleCount: Int? = nil
    var sleepNoiseOver50Db: Bool? = nil
    var stepsCount: Int? = nil
    var activeKcal: Int? = nil
    var basalKcal: Int? = nil
    var daylightMinutes: Int? = nil
    var vo2MaxMlKgMin: Double? = nil
    var hrRecoveryBpm: Double? = nil
    var bodyWeightKg: Double? = nil
    var bodyFatPct: Double? = nil
    var leanMassKg: Double? = nil
    var systolicBp: Int? = nil
    var diastolicBp: Int? = nil
    var workouts: [EffortEventItem] = []
    /// Compact 5-minute intraday HealthKit HR means (max 288 pts/day) for lossless offline Stress & Energy recomputation.
    var intradayHr5m: [TimedBiometricPoint] = []
    /// 5-minute step counts (`bin 0...287 -> steps`) used by both M1 (anti-false-positive naps) and M3 (NEAT drain & locomotion).
    var stepBuckets5m: [Int: Int] = [:]
    /// 5-minute active calories (`bin 0...287 -> kcal`) used by both M1 and M3.
    var activeKcalBuckets5m: [Int: Double] = [:]
    /// Intraday daytime HRV readings (`epochSec` + `value`) for Watch/Helio daytime autonomic coupling.
    var daytimeHrvSamples: [TimedBiometricPoint] = []
    /// Intraday daytime SpO₂ readings (`epochSec` + `value`) outside primary sleep (Apple Watch / Helio punctual SpO₂).
    var daytimeSpo2Samples: [TimedBiometricPoint] = []
    /// Intraday daytime Respiratory Rate readings (`epochSec` + `value`) outside primary sleep.
    var daytimeRespSamples: [TimedBiometricPoint] = []
    /// Dedicated overnight direct BLE R-R RMSSD 5-min curve (e.g. Helio Strap / BLE HR sensor with R-R support),
    /// stored independently of `sleepSession` so overnight captures survive until morning Zepp sleep sync!
    var helioDirectNightHrv5m: [TimedBiometricPoint] = []
    /// Compact 5-minute worn skin temperature curve downloaded from Helio Strap GDSP Type 46 (`epochSec` preserved),
    /// so cross-midnight sleep & multi-part incremental syncs union cleanly to the full-night average with 0.00 °C drift!
    var helioDirectNightTemp5m: [TimedBiometricPoint] = []
    /// Direct 24h native stress 5-min curve downloaded from Amazfit Helio Strap (`stressAllDay` GDSP type 19).
    var helioDirectStress5m: [TimedBiometricPoint] = []
    /// Preserved Apple Watch native 5-zone active minutes (`[Z1..Z5]`) and Z0 minutes.
    var hrZoneMinutes: [Int] = [0, 0, 0, 0, 0]
    var hrZone0Minutes: Int? = nil
    /// Most recent Apple Watch-verified HR or activeEnergyBurned epoch (`productType: Watch*`, NEVER iPhone pedometer or WHOOP HK writes).
    var latestWatchWearEpoch: Double? = nil
    /// Most recent Zepp / Amazfit Helio Strap HealthKit HR or sleep timestamp.
    var latestHelioHealthKitEpoch: Double? = nil
    /// Non-Watch HealthKit wearable attribution (e.g. `"Amazfit Helio Strap"`). `nil` defaults to `"Apple Watch"`.
    var primaryWearableSourceLabel: String? = nil
    /// Explicit attribution for `wristTempAbsoluteC` (`true` = Amazfit Helio peripheral skin temp ~33–35 °C,
    /// `false`/`nil` = Apple Watch sleeping wrist temp ~36 °C) so hybrid Watch+Helio days NEVER cross-mix pools!
    var wristTempSourceIsHelio: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case dateIso, capturedAtEpoch
        case asleepMinutes, inBedMinutes, deepMinutes, remMinutes, coreMinutes, awakeMinutes
        case sleepSession, healthKitNaps
        case hrvMs, hrvMethodLabel, hrvSampleCount
        case restingHrBpm, sleepingMeanHrBpm, liveHrBpm
        case respRateRpm, spo2Percent, wristTempAbsoluteC, wristTempDeltaC, wristTempSampleCount, sleepNoiseOver50Db
        case stepsCount, activeKcal, basalKcal, daylightMinutes
        case vo2MaxMlKgMin, hrRecoveryBpm
        case bodyWeightKg, bodyFatPct, leanMassKg, systolicBp, diastolicBp
        case workouts, intradayHr5m, stepBuckets5m, activeKcalBuckets5m, daytimeHrvSamples, daytimeSpo2Samples, daytimeRespSamples, helioDirectNightHrv5m, helioDirectNightTemp5m, helioDirectStress5m
        case hrZoneMinutes, hrZone0Minutes, latestWatchWearEpoch
        case latestHelioHealthKitEpoch, primaryWearableSourceLabel, wristTempSourceIsHelio
    }

    init(
        dateIso: String,
        capturedAtEpoch: Double = Date().timeIntervalSince1970,
        asleepMinutes: Int? = nil,
        inBedMinutes: Int? = nil,
        deepMinutes: Int? = nil,
        remMinutes: Int? = nil,
        coreMinutes: Int? = nil,
        awakeMinutes: Int? = nil,
        sleepSession: SleepSessionDetail? = nil,
        healthKitNaps: [WatchRawNapSpan] = [],
        hrvMs: Double? = nil,
        hrvMethodLabel: String? = nil,
        hrvSampleCount: Int? = nil,
        restingHrBpm: Double? = nil,
        sleepingMeanHrBpm: Double? = nil,
        liveHrBpm: Int? = nil,
        respRateRpm: Double? = nil,
        spo2Percent: Double? = nil,
        wristTempAbsoluteC: Double? = nil,
        wristTempDeltaC: Double? = nil,
        wristTempSampleCount: Int? = nil,
        sleepNoiseOver50Db: Bool? = nil,
        stepsCount: Int? = nil,
        activeKcal: Int? = nil,
        basalKcal: Int? = nil,
        daylightMinutes: Int? = nil,
        vo2MaxMlKgMin: Double? = nil,
        hrRecoveryBpm: Double? = nil,
        bodyWeightKg: Double? = nil,
        bodyFatPct: Double? = nil,
        leanMassKg: Double? = nil,
        systolicBp: Int? = nil,
        diastolicBp: Int? = nil,
        workouts: [EffortEventItem] = [],
        intradayHr5m: [TimedBiometricPoint] = [],
        stepBuckets5m: [Int: Int] = [:],
        activeKcalBuckets5m: [Int: Double] = [:],
        daytimeHrvSamples: [TimedBiometricPoint] = [],
        daytimeSpo2Samples: [TimedBiometricPoint] = [],
        daytimeRespSamples: [TimedBiometricPoint] = [],
        helioDirectNightHrv5m: [TimedBiometricPoint] = [],
        helioDirectNightTemp5m: [TimedBiometricPoint] = [],
        helioDirectStress5m: [TimedBiometricPoint] = [],
        hrZoneMinutes: [Int] = [0, 0, 0, 0, 0],
        hrZone0Minutes: Int? = nil,
        latestWatchWearEpoch: Double? = nil,
        latestHelioHealthKitEpoch: Double? = nil,
        primaryWearableSourceLabel: String? = nil,
        wristTempSourceIsHelio: Bool? = nil
    ) {
        self.dateIso = dateIso
        self.capturedAtEpoch = capturedAtEpoch
        self.asleepMinutes = asleepMinutes
        self.inBedMinutes = inBedMinutes
        self.deepMinutes = deepMinutes
        self.remMinutes = remMinutes
        self.coreMinutes = coreMinutes
        self.awakeMinutes = awakeMinutes
        self.sleepSession = sleepSession
        self.healthKitNaps = healthKitNaps
        self.hrvMs = hrvMs
        self.hrvMethodLabel = hrvMethodLabel
        self.hrvSampleCount = hrvSampleCount
        self.restingHrBpm = restingHrBpm
        self.sleepingMeanHrBpm = sleepingMeanHrBpm
        self.liveHrBpm = liveHrBpm
        self.respRateRpm = respRateRpm
        self.spo2Percent = spo2Percent
        self.wristTempAbsoluteC = wristTempAbsoluteC
        self.wristTempDeltaC = wristTempDeltaC
        self.wristTempSampleCount = wristTempSampleCount
        self.sleepNoiseOver50Db = sleepNoiseOver50Db
        self.stepsCount = stepsCount
        self.activeKcal = activeKcal
        self.basalKcal = basalKcal
        self.daylightMinutes = daylightMinutes
        self.vo2MaxMlKgMin = vo2MaxMlKgMin
        self.hrRecoveryBpm = hrRecoveryBpm
        self.bodyWeightKg = bodyWeightKg
        self.bodyFatPct = bodyFatPct
        self.leanMassKg = leanMassKg
        self.systolicBp = systolicBp
        self.diastolicBp = diastolicBp
        self.workouts = workouts
        self.intradayHr5m = intradayHr5m
        self.stepBuckets5m = stepBuckets5m
        self.activeKcalBuckets5m = activeKcalBuckets5m
        self.daytimeHrvSamples = daytimeHrvSamples
        self.daytimeSpo2Samples = daytimeSpo2Samples
        self.daytimeRespSamples = daytimeRespSamples
        self.helioDirectNightHrv5m = helioDirectNightHrv5m
        self.helioDirectNightTemp5m = helioDirectNightTemp5m
        self.helioDirectStress5m = helioDirectStress5m
        self.hrZoneMinutes = hrZoneMinutes
        self.hrZone0Minutes = hrZone0Minutes
        self.latestWatchWearEpoch = latestWatchWearEpoch
        self.latestHelioHealthKitEpoch = latestHelioHealthKitEpoch
        self.primaryWearableSourceLabel = primaryWearableSourceLabel
        self.wristTempSourceIsHelio = wristTempSourceIsHelio
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dateIso = try c.decode(String.self, forKey: .dateIso)
        capturedAtEpoch = try c.decodeIfPresent(Double.self, forKey: .capturedAtEpoch) ?? 0
        asleepMinutes = try c.decodeIfPresent(Int.self, forKey: .asleepMinutes)
        inBedMinutes = try c.decodeIfPresent(Int.self, forKey: .inBedMinutes)
        deepMinutes = try c.decodeIfPresent(Int.self, forKey: .deepMinutes)
        remMinutes = try c.decodeIfPresent(Int.self, forKey: .remMinutes)
        coreMinutes = try c.decodeIfPresent(Int.self, forKey: .coreMinutes)
        awakeMinutes = try c.decodeIfPresent(Int.self, forKey: .awakeMinutes)
        sleepSession = try c.decodeIfPresent(SleepSessionDetail.self, forKey: .sleepSession)
        healthKitNaps = try c.decodeIfPresent([WatchRawNapSpan].self, forKey: .healthKitNaps) ?? []
        hrvMs = try c.decodeIfPresent(Double.self, forKey: .hrvMs)
        hrvMethodLabel = try c.decodeIfPresent(String.self, forKey: .hrvMethodLabel)
        hrvSampleCount = try c.decodeIfPresent(Int.self, forKey: .hrvSampleCount)
        restingHrBpm = try c.decodeIfPresent(Double.self, forKey: .restingHrBpm)
        sleepingMeanHrBpm = try c.decodeIfPresent(Double.self, forKey: .sleepingMeanHrBpm)
        liveHrBpm = try c.decodeIfPresent(Int.self, forKey: .liveHrBpm)
        respRateRpm = try c.decodeIfPresent(Double.self, forKey: .respRateRpm)
        spo2Percent = try c.decodeIfPresent(Double.self, forKey: .spo2Percent)
        wristTempAbsoluteC = try c.decodeIfPresent(Double.self, forKey: .wristTempAbsoluteC)
        wristTempDeltaC = try c.decodeIfPresent(Double.self, forKey: .wristTempDeltaC)
        wristTempSampleCount = try c.decodeIfPresent(Int.self, forKey: .wristTempSampleCount)
        sleepNoiseOver50Db = try c.decodeIfPresent(Bool.self, forKey: .sleepNoiseOver50Db)
        stepsCount = try c.decodeIfPresent(Int.self, forKey: .stepsCount)
        activeKcal = try c.decodeIfPresent(Int.self, forKey: .activeKcal)
        basalKcal = try c.decodeIfPresent(Int.self, forKey: .basalKcal)
        daylightMinutes = try c.decodeIfPresent(Int.self, forKey: .daylightMinutes)
        vo2MaxMlKgMin = try c.decodeIfPresent(Double.self, forKey: .vo2MaxMlKgMin)
        hrRecoveryBpm = try c.decodeIfPresent(Double.self, forKey: .hrRecoveryBpm)
        bodyWeightKg = try c.decodeIfPresent(Double.self, forKey: .bodyWeightKg)
        bodyFatPct = try c.decodeIfPresent(Double.self, forKey: .bodyFatPct)
        leanMassKg = try c.decodeIfPresent(Double.self, forKey: .leanMassKg)
        systolicBp = try c.decodeIfPresent(Int.self, forKey: .systolicBp)
        diastolicBp = try c.decodeIfPresent(Int.self, forKey: .diastolicBp)
        workouts = try c.decodeIfPresent([EffortEventItem].self, forKey: .workouts) ?? []
        intradayHr5m = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .intradayHr5m) ?? []
        stepBuckets5m = try c.decodeIfPresent([Int: Int].self, forKey: .stepBuckets5m) ?? [:]
        activeKcalBuckets5m = try c.decodeIfPresent([Int: Double].self, forKey: .activeKcalBuckets5m) ?? [:]
        daytimeHrvSamples = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .daytimeHrvSamples) ?? []
        daytimeSpo2Samples = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .daytimeSpo2Samples) ?? []
        daytimeRespSamples = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .daytimeRespSamples) ?? []
        helioDirectNightHrv5m = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .helioDirectNightHrv5m) ?? []
        helioDirectNightTemp5m = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .helioDirectNightTemp5m) ?? []
        helioDirectStress5m = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .helioDirectStress5m) ?? []
        hrZoneMinutes = try c.decodeIfPresent([Int].self, forKey: .hrZoneMinutes) ?? [0, 0, 0, 0, 0]
        hrZone0Minutes = try c.decodeIfPresent(Int.self, forKey: .hrZone0Minutes)
        latestWatchWearEpoch = try c.decodeIfPresent(Double.self, forKey: .latestWatchWearEpoch)
        latestHelioHealthKitEpoch = try c.decodeIfPresent(Double.self, forKey: .latestHelioHealthKitEpoch)
        primaryWearableSourceLabel = try c.decodeIfPresent(String.self, forKey: .primaryWearableSourceLabel)
        wristTempSourceIsHelio = try c.decodeIfPresent(Bool.self, forKey: .wristTempSourceIsHelio)
    }

    var hasPrimaryWatchSleep: Bool {
        guard let asleep = asleepMinutes, asleep >= RealBiometricDaySummary.minimumPrimarySleepMinutes else {
            return false
        }
        if let src = sleepSession?.sourceName?.uppercased(), src.contains("WHOOP") {
            return false
        }
        return sleepSession != nil
    }

    var hasAnyTelemetry: Bool {
        hasPrimaryWatchSleep
            || hrvMs != nil
            || restingHrBpm != nil
            || respRateRpm != nil
            || spo2Percent != nil
            || wristTempAbsoluteC != nil
            || !helioDirectNightTemp5m.isEmpty
            || (stepsCount ?? 0) > 0
            || (activeKcal ?? 0) > 0
            || !workouts.isEmpty
            || !intradayHr5m.isEmpty
            || !daytimeHrvSamples.isEmpty
            || !daytimeSpo2Samples.isEmpty
            || !daytimeRespSamples.isEmpty
            || !healthKitNaps.isEmpty
            || !helioDirectStress5m.isEmpty
    }

    /// Non-regressive HealthKit update: a partial observer firing (e.g. locked screen or incomplete watchOS flush)
    /// NEVER erases previously captured valid sleep, HRV, RHR, vitals, or intraday buckets for the same day!
    static func mergeNonRegressively(
        existing: WatchRawDaySnapshot?,
        incoming: WatchRawDaySnapshot,
        allowExplicitClear: Bool = false
    ) -> WatchRawDaySnapshot {
        guard var out = existing else { return incoming }
        out.capturedAtEpoch = max(out.capturedAtEpoch, incoming.capturedAtEpoch)

        if incoming.hasPrimaryWatchSleep {
            // Commutative Watch vs Helio protection: never let Helio GDSP silently overwrite a valid Apple Watch sleep night
            // on hybrid Watch+Helio days, while still letting a fuller sleep upgrade a shorter/partial one from the same device!
            let prevSrc = (out.sleepSession?.sourceName ?? "").lowercased()
            let nextSrc = (incoming.sleepSession?.sourceName ?? "").lowercased()
            let prevIsAppleWatchSleep = out.hasPrimaryWatchSleep && !prevSrc.contains("helio") && !prevSrc.contains("zepp") && !prevSrc.contains("amazfit") && !prevSrc.isEmpty
            let nextIsHelioSleep = nextSrc.contains("helio") || nextSrc.contains("zepp") || nextSrc.contains("amazfit")

            let prevMin = out.asleepMinutes ?? 0
            let nextMin = incoming.asleepMinutes ?? 0
            let prevStages = out.sleepSession?.stages.count ?? 0
            let nextStages = incoming.sleepSession?.stages.count ?? 0
            let isImprovement = (!prevIsAppleWatchSleep || !nextIsHelioSleep || allowExplicitClear) && (
                !out.hasPrimaryWatchSleep
                || nextMin >= prevMin - 15
                || nextStages > prevStages
                || allowExplicitClear
            )
            if isImprovement {
                out.asleepMinutes = incoming.asleepMinutes
                out.inBedMinutes = incoming.inBedMinutes
                out.deepMinutes = incoming.deepMinutes
                out.remMinutes = incoming.remMinutes
                out.coreMinutes = incoming.coreMinutes
                out.awakeMinutes = incoming.awakeMinutes
                // Preserve denser direct Helio BLE overnight HRV / SpO2 / Resp / HR curves if incoming HealthKit returned fewer samples
                var mergedSess = incoming.sleepSession
                let prevIsDirectHelioBle = (out.hrvMethodLabel?.contains("Helio BLE") == true)
                if let prevHrv = out.sleepSession?.sleepHrvSamples,
                   let nextHrv = mergedSess?.sleepHrvSamples,
                   prevIsDirectHelioBle,
                   prevHrv.count > nextHrv.count {
                    mergedSess?.sleepHrvSamples = prevHrv
                    mergedSess?.sleepHrvSourceLabel = out.sleepSession?.sleepHrvSourceLabel ?? "Amazfit Helio Strap"
                }
                if let prevSpo2 = out.sleepSession?.sleepSpo2Samples,
                   let nextSpo2 = mergedSess?.sleepSpo2Samples,
                   prevSpo2.count > nextSpo2.count {
                    mergedSess?.sleepSpo2Samples = prevSpo2
                    mergedSess?.sleepSpo2SourceLabel = out.sleepSession?.sleepSpo2SourceLabel
                }
                if let prevResp = out.sleepSession?.sleepRespSamples,
                   let nextResp = mergedSess?.sleepRespSamples,
                   prevResp.count > nextResp.count {
                    mergedSess?.sleepRespSamples = prevResp
                    mergedSess?.sleepRespSourceLabel = out.sleepSession?.sleepRespSourceLabel
                }
                if let prevHr = out.sleepSession?.sleepHrSamples,
                   let nextHr = mergedSess?.sleepHrSamples,
                   prevHr.count > nextHr.count {
                    mergedSess?.sleepHrSamples = prevHr
                    mergedSess?.sleepHrSourceLabel = out.sleepSession?.sleepHrSourceLabel
                }
                out.sleepSession = mergedSess
            }
        } else if allowExplicitClear && incoming.capturedAtEpoch > out.capturedAtEpoch {
            // Never wipe valid primary sleep on a partial observer burst unless explicit full clear
        }

        if !incoming.healthKitNaps.isEmpty {
            out.healthKitNaps = incoming.healthKitNaps
        }
        if let h = incoming.hrvMs, h > 2.0 {
            let existingIsHelioBle = (out.hrvMethodLabel?.contains("Helio BLE") == true)
            let incomingIsHelioBle = (incoming.hrvMethodLabel?.contains("Helio BLE") == true)
            let prevCount = out.hrvSampleCount ?? 0
            let nextCount = incoming.hrvSampleCount ?? 0
            // Protect fuller direct Helio BLE overnight HRV both against sparse HealthKit/Zepp reads AND
            // against tiny incremental Helio BLE fragments (e.g. 2–5 post-wake readings overwriting 300+ sleeping readings!).
            let keepDenserHelioBle = existingIsHelioBle
                && !allowExplicitClear
                && (
                    (!incomingIsHelioBle && prevCount >= nextCount)
                    || (incomingIsHelioBle && prevCount >= 6 && nextCount < prevCount)
                )
            if !keepDenserHelioBle {
                out.hrvMs = h
                out.hrvMethodLabel = incoming.hrvMethodLabel
                out.hrvSampleCount = incoming.hrvSampleCount
            }
        }
        if let r = incoming.restingHrBpm, r > 25.0 { out.restingHrBpm = r }
        if let sHr = incoming.sleepingMeanHrBpm, sHr > 25.0 { out.sleepingMeanHrBpm = sHr }
        if let lHr = incoming.liveHrBpm, lHr > 28 { out.liveHrBpm = lHr }
        if let rr = incoming.respRateRpm, rr > 5.0 { out.respRateRpm = rr }
        if let sp = incoming.spo2Percent, sp >= 60.0 { out.spo2Percent = sp }
        if let tAbs = incoming.wristTempAbsoluteC {
            let incomingIsHelioTemp = incoming.wristTempSourceIsHelio
                ?? (incoming.primaryWearableSourceLabel?.lowercased().contains("helio") == true && incoming.latestWatchWearEpoch == nil)
            let sleepIsHelio = (incoming.sleepSession?.sourceName == "Amazfit Helio Strap")
                || (out.sleepSession?.sourceName == "Amazfit Helio Strap")
            let existingIsWatchTemp = out.wristTempAbsoluteC != nil && out.wristTempSourceIsHelio == false && !sleepIsHelio
            let incomingIsDirectHelioBle = incomingIsHelioTemp && incoming.primaryWearableSourceLabel == "Amazfit Helio Strap" && incoming.latestWatchWearEpoch == nil
            let existingIsDirectHelioBle = out.wristTempSourceIsHelio == true && out.primaryWearableSourceLabel == "Amazfit Helio Strap" && out.latestWatchWearEpoch == nil
            // Never overwrite Apple Watch sleeping wrist temp (~36.3 °C) with Helio peripheral skin temp (~33.4 °C)
            // on Watch-sleep days, never let a coarse HealthKit read overwrite direct 0.01 °C Helio BLE Type 46 temp,
            // and NEVER let a sparse incremental Helio BLE fragment overwrite a fuller verified night average!
            let preserveExistingWatch = existingIsWatchTemp && incomingIsHelioTemp && !allowExplicitClear
            let preserveDirectHelio = existingIsDirectHelioBle && incomingIsHelioTemp && !incomingIsDirectHelioBle && !allowExplicitClear
            let preserveFullerDirectHelio: Bool = {
                guard existingIsDirectHelioBle && incomingIsDirectHelioBle && !allowExplicitClear else { return false }
                guard let prevCnt = out.wristTempSampleCount, prevCnt >= 30 else { return false }
                let nextCnt = incoming.wristTempSampleCount ?? 0
                return nextCnt < max(prevCnt - 15, 30)
            }()
            if !preserveExistingWatch && !preserveDirectHelio && !preserveFullerDirectHelio {
                out.wristTempAbsoluteC = tAbs
                out.wristTempSourceIsHelio = incomingIsHelioTemp
                out.wristTempSampleCount = incoming.wristTempSampleCount
            }
        }
        if let tDelta = incoming.wristTempDeltaC { out.wristTempDeltaC = tDelta }
        if let noise = incoming.sleepNoiseOver50Db { out.sleepNoiseOver50Db = noise }
        if let st = incoming.stepsCount, st > 0 { out.stepsCount = max(out.stepsCount ?? 0, st) }
        if let ak = incoming.activeKcal, ak > 0 { out.activeKcal = max(out.activeKcal ?? 0, ak) }
        if let bk = incoming.basalKcal, bk > 0 { out.basalKcal = max(out.basalKcal ?? 0, bk) }
        if let dl = incoming.daylightMinutes, dl > 0 { out.daylightMinutes = max(out.daylightMinutes ?? 0, dl) }
        if let vo2 = incoming.vo2MaxMlKgMin { out.vo2MaxMlKgMin = vo2 }
        if let hrr = incoming.hrRecoveryBpm { out.hrRecoveryBpm = hrr }
        if let w = incoming.bodyWeightKg { out.bodyWeightKg = w }
        if let bf = incoming.bodyFatPct { out.bodyFatPct = bf }
        if let lm = incoming.leanMassKg { out.leanMassKg = lm }
        if let sys = incoming.systolicBp { out.systolicBp = sys }
        if let dia = incoming.diastolicBp { out.diastolicBp = dia }

        // Merge workouts preserving hydrated GPS routes/HR samples from previous fetches
        // and running unified cross-source deduplication across `helio_live_wk_`, `helio_gdsp_wk_`,
        // `helio_ble_wk_`, `zepp_exp_wk_`, `vbt_`, Watch/Zepp HKWorkouts, and Improving HK export echoes.
        if !incoming.workouts.isEmpty {
            let existingById = Dictionary(out.workouts.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
            var combined: [EffortEventItem] = []
            combined.reserveCapacity(incoming.workouts.count + out.workouts.count)
            for fresh in incoming.workouts {
                if let prev = existingById[fresh.id] {
                    combined.append(ImprovingStore.mergeWorkoutPreservingUserAnnotations(fresh: fresh, existing: prev))
                } else {
                    combined.append(fresh)
                }
            }
            if !allowExplicitClear {
                let incomingIds = Set(combined.map(\.id))
                for prev in out.workouts where !incomingIds.contains(prev.id) {
                    combined.append(prev)
                }
            }
            out.workouts = Self.deduplicateWorkouts(combined)
        } else if out.workouts.count >= 2 {
            out.workouts = Self.deduplicateWorkouts(out.workouts)
        }

        // Merge compact 5-min intraday HR, step, kcal & daytime HRV buckets additively
        if !incoming.intradayHr5m.isEmpty {
            var byMin = Dictionary(out.intradayHr5m.map { ($0.minuteOfDay, $0) }, uniquingKeysWith: { _, latest in latest })
            for pt in incoming.intradayHr5m { byMin[pt.minuteOfDay] = pt }
            out.intradayHr5m = byMin.keys.sorted().compactMap { byMin[$0] }
        }
        if !incoming.stepBuckets5m.isEmpty {
            for (bin, steps) in incoming.stepBuckets5m {
                out.stepBuckets5m[bin] = max(out.stepBuckets5m[bin] ?? 0, steps)
            }
            let bucketStepSum = out.stepBuckets5m.values.reduce(0, +)
            if bucketStepSum > (out.stepsCount ?? 0) {
                out.stepsCount = bucketStepSum
            }
        }
        if !incoming.activeKcalBuckets5m.isEmpty {
            for (bin, kc) in incoming.activeKcalBuckets5m {
                out.activeKcalBuckets5m[bin] = max(out.activeKcalBuckets5m[bin] ?? 0.0, kc)
            }
            let bucketKcalSum = Int(out.activeKcalBuckets5m.values.reduce(0.0, +).rounded())
            if bucketKcalSum > (out.activeKcal ?? 0) {
                out.activeKcal = bucketKcalSum
            }
        }
        if !incoming.daytimeHrvSamples.isEmpty {
            var byEp: [Int64: TimedBiometricPoint] = [:]
            for p in out.daytimeHrvSamples {
                if let ep = p.epochSec { byEp[ep] = p }
            }
            for p in incoming.daytimeHrvSamples {
                if let ep = p.epochSec { byEp[ep] = p }
            }
            out.daytimeHrvSamples = byEp.values.sorted { ($0.epochSec ?? 0) < ($1.epochSec ?? 0) }
        }
        if !incoming.daytimeSpo2Samples.isEmpty {
            var byEp: [Int64: TimedBiometricPoint] = [:]
            for p in out.daytimeSpo2Samples {
                let key = p.epochSec ?? Int64(p.minuteOfDay * 60)
                byEp[key] = p
            }
            for p in incoming.daytimeSpo2Samples {
                let key = p.epochSec ?? Int64(p.minuteOfDay * 60)
                byEp[key] = p
            }
            out.daytimeSpo2Samples = byEp.values.sorted { ($0.epochSec ?? Int64($0.minuteOfDay * 60)) < ($1.epochSec ?? Int64($1.minuteOfDay * 60)) }
        }
        if !incoming.daytimeRespSamples.isEmpty {
            var byEp: [Int64: TimedBiometricPoint] = [:]
            for p in out.daytimeRespSamples {
                let key = p.epochSec ?? Int64(p.minuteOfDay * 60)
                byEp[key] = p
            }
            for p in incoming.daytimeRespSamples {
                let key = p.epochSec ?? Int64(p.minuteOfDay * 60)
                byEp[key] = p
            }
            out.daytimeRespSamples = byEp.values.sorted { ($0.epochSec ?? Int64($0.minuteOfDay * 60)) < ($1.epochSec ?? Int64($1.minuteOfDay * 60)) }
        }
        if !incoming.helioDirectNightHrv5m.isEmpty {
            var byBin = Dictionary(
                out.helioDirectNightHrv5m.map { (Int(($0.epochSec ?? Int64($0.minuteOfDay * 60)) / 300), $0) },
                uniquingKeysWith: { _, latest in latest }
            )
            // Average multiple 1-minute incoming readings falling in the same 5-min bin instead of keeping only the last minute!
            var groupedIncoming: [Int: [TimedBiometricPoint]] = [:]
            for p in incoming.helioDirectNightHrv5m {
                let bin = Int((p.epochSec ?? Int64(p.minuteOfDay * 60)) / 300)
                groupedIncoming[bin, default: []].append(p)
            }
            for (bin, pts) in groupedIncoming {
                if pts.count == 1, let only = pts.first {
                    byBin[bin] = only
                } else if !pts.isEmpty {
                    let meanVal = pts.map(\.value).reduce(0.0, +) / Double(pts.count)
                    let midPt = pts[pts.count / 2]
                    byBin[bin] = TimedBiometricPoint(
                        minuteOfDay: midPt.minuteOfDay,
                        value: (meanVal * 10.0).rounded() / 10.0,
                        epochSec: midPt.epochSec
                    )
                }
            }
            out.helioDirectNightHrv5m = byBin.keys.sorted().compactMap { byBin[$0] }
        }
        if !incoming.helioDirectNightTemp5m.isEmpty {
            var byBin = Dictionary(
                out.helioDirectNightTemp5m.map { (Int(($0.epochSec ?? Int64($0.minuteOfDay * 60)) / 300), $0) },
                uniquingKeysWith: { _, latest in latest }
            )
            for p in incoming.helioDirectNightTemp5m {
                let bin = Int((p.epochSec ?? Int64(p.minuteOfDay * 60)) / 300)
                byBin[bin] = p
            }
            out.helioDirectNightTemp5m = byBin.keys.sorted().compactMap { byBin[$0] }
        }
        // Re-aggregate full-night Helio BLE skin temperature from unioned 5-min bins whenever sleep span exists
        // and multi-part / incremental syncs expand sleep temperature coverage beyond the previous sample count.
        if !out.helioDirectNightTemp5m.isEmpty,
           let sess = out.sleepSession,
           let sEp = sess.startEpochSec, let eEp = sess.endEpochSec, eEp > sEp,
           (sess.sourceName?.lowercased().contains("helio") == true || sess.sourceName?.lowercased().contains("amazfit") == true || out.wristTempSourceIsHelio == true) {
            let awakeSpans: [ClosedRange<Int64>] = sess.stages
                .filter { $0.stage == .awake && $0.endEpochSec > $0.startEpochSec }
                .map { $0.startEpochSec...$0.endEpochSec }
            let inSleepBins = out.helioDirectNightTemp5m.filter { pt in
                guard let ep = pt.epochSec, ep >= sEp, ep <= eEp, (29.5...40.5).contains(pt.value) else { return false }
                return true
            }
            let asleepBins = inSleepBins.filter { pt in
                guard let ep = pt.epochSec else { return true }
                return !awakeSpans.contains { $0.contains(ep) }
            }
            let chosenBins = asleepBins.count >= 6 ? asleepBins : inSleepBins
            let estMinutes = chosenBins.count * 5
            if chosenBins.count >= 6 && (out.wristTempSampleCount == nil || estMinutes > (out.wristTempSampleCount ?? 0) + 10) {
                let vals = chosenBins.map(\.value)
                let cleaned: [Double] = {
                    guard vals.count >= 6, let med = WhoopPhysiologyEngine.robustMedian(vals) else { return vals }
                    let mad = WhoopPhysiologyEngine.robustMedian(vals.map { abs($0 - med) }) ?? 0.2
                    let tol = max(2.5 * 1.4826 * mad, 0.75)
                    let keep = vals.filter { abs($0 - med) <= tol }
                    return keep.count >= max(6, vals.count / 2) ? keep : vals
                }()
                let meanT = cleaned.reduce(0, +) / Double(cleaned.count)
                out.wristTempAbsoluteC = (meanT * 100.0).rounded() / 100.0
                out.wristTempSampleCount = max(out.wristTempSampleCount ?? 0, cleaned.count * 5)
                out.wristTempSourceIsHelio = true
            }
        }
        if !incoming.helioDirectStress5m.isEmpty {
            var byBin = Dictionary(
                out.helioDirectStress5m.map { ($0.minuteOfDay / 5, $0) },
                uniquingKeysWith: { _, latest in latest }
            )
            for p in incoming.helioDirectStress5m {
                byBin[p.minuteOfDay / 5] = p
            }
            out.helioDirectStress5m = byBin.keys.sorted().compactMap { byBin[$0] }
        }
        // Automatically splice persisted overnight BLE R-R RMSSD readings into `sleepSession.sleepHrvSamples`
        // once morning sleep arrives, upgrading sparse 2–4 point Zepp exports whenever BLE R-R is denser!
        // Check sleep attribution (NOT whole-day `latestWatchWearEpoch`), so wearing Apple Watch during the day
        // after sleeping with Helio Strap NEVER blocks overnight Helio HRV splicing!
        let sleepSrcLower = (out.sleepSession?.sourceName ?? "").lowercased()
        let sleepIsAppleWatch = !sleepSrcLower.isEmpty && !sleepSrcLower.contains("helio") && !sleepSrcLower.contains("zepp") && !sleepSrcLower.contains("amazfit")
        if !out.helioDirectNightHrv5m.isEmpty,
           var sess = out.sleepSession,
           let sEp = sess.startEpochSec, let eEp = sess.endEpochSec, eEp > sEp,
           !sleepIsAppleWatch {
            let strictSliced = out.helioDirectNightHrv5m.filter { pt in
                guard let ep = pt.epochSec else { return false }
                return ep >= sEp && ep <= eEp
            }
            let sliced = strictSliced.count >= 4 ? strictSliced : out.helioDirectNightHrv5m.filter { pt in
                guard let ep = pt.epochSec else { return false }
                return ep >= sEp - 300 && ep <= eEp + 300
            }
            let awakeSpans: [ClosedRange<Int64>] = sess.stages
                .filter { $0.stage == .awake && $0.endEpochSec > $0.startEpochSec }
                .map { $0.startEpochSec...$0.endEpochSec }
            let asleepSliced = awakeSpans.isEmpty ? sliced : sliced.filter { pt in
                guard let ep = pt.epochSec else { return true }
                return !awakeSpans.contains { $0.contains(ep) }
            }
            let meanPool = asleepSliced.count >= 6 ? asleepSliced : sliced
            let shouldRepairClobbered = (out.hrvSampleCount ?? 0) < sliced.count
            if sliced.count >= 4,
               (sliced.count > sess.sleepHrvSamples.count || shouldRepairClobbered),
               let agg = WhoopPhysiologyEngine.aggregateEntireSleepHrv(meanPool.map(\.value)) {
                if sliced.count > sess.sleepHrvSamples.count {
                    sess.sleepHrvSamples = sliced
                    sess.sleepHrvSourceLabel = "Amazfit Helio Strap"
                    out.sleepSession = sess
                }
                if sliced.count >= sess.sleepHrvSamples.count || shouldRepairClobbered {
                    let cleanSessPts: [TimedBiometricPoint] = sess.sleepHrvSamples.filter { pt in
                        guard let ep = pt.epochSec else { return true }
                        return ep >= sEp && ep <= eEp
                    }
                    let finalPool = cleanSessPts.count >= sliced.count ? cleanSessPts : sliced
                    let finalAsleep = awakeSpans.isEmpty ? finalPool : finalPool.filter { pt in
                        guard let ep = pt.epochSec else { return true }
                        return !awakeSpans.contains { $0.contains(ep) }
                    }
                    let finalAgg = WhoopPhysiologyEngine.aggregateEntireSleepHrv((finalAsleep.count >= 6 ? finalAsleep : finalPool).map(\.value)) ?? agg
                    out.hrvMs = (finalAgg * 10.0).rounded() / 10.0
                    out.hrvMethodLabel = (out.hrvMethodLabel?.contains("Histórico directo") == true)
                        ? "RMSSD · Helio BLE (Histórico directo)"
                        : "RMSSD · Helio BLE (R-R directo)"
                    out.hrvSampleCount = finalPool.count
                }
            }
        }
        if incoming.hrZoneMinutes.reduce(0, +) > 0 {
            out.hrZoneMinutes = incoming.hrZoneMinutes
        }
        if let z0 = incoming.hrZone0Minutes, z0 > 0 {
            out.hrZone0Minutes = max(out.hrZone0Minutes ?? 0, z0)
        }
        if let wearEp = incoming.latestWatchWearEpoch, wearEp > 0 {
            out.latestWatchWearEpoch = max(out.latestWatchWearEpoch ?? 0, wearEp)
        }
        if let helioEp = incoming.latestHelioHealthKitEpoch, helioEp > 0 {
            out.latestHelioHealthKitEpoch = max(out.latestHelioHealthKitEpoch ?? 0, helioEp)
        }
        if out.latestWatchWearEpoch != nil {
            out.primaryWearableSourceLabel = nil
        } else if let srcLabel = incoming.primaryWearableSourceLabel, !srcLabel.isEmpty {
            out.primaryWearableSourceLabel = srcLabel
        }
        return out
    }

    /// Authoritative, deterministic cross-source workout deduplicator for a single day.
    /// Collapses duplicate representations of the same physical session across:
    /// - Helio Live (`helio_live_wk_*`), Helio Native GDSP (`helio_gdsp_wk_*`), Helio Auto-BLE (`helio_ble_wk_*`),
    /// - Zepp/Amazfit HealthKit UUIDs & Zepp exports (`zepp_exp_wk_*`),
    /// - Improving's own HealthKit export echoes (`sourceName == "Improving"`),
    /// - Apple Watch HKWorkouts, provisional VBT / Watch bridges (`vbt_*`, `watch_*`), and WHOOP auto bouts.
    /// Strictly preserves sequential back-to-back workouts (`overlap <= 0`) and distinct user-entered manual efforts.
    nonisolated static func deduplicateWorkouts(_ workouts: [EffortEventItem]) -> [EffortEventItem] {
        guard workouts.count >= 2 else { return workouts }

        func isPureManual(_ w: EffortEventItem) -> Bool {
            let srcEmpty = (w.sourceName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            guard srcEmpty else { return false }
            let prefixed = w.id.hasPrefix("helio_") || w.id.hasPrefix("zepp_")
                || w.id.hasPrefix("whoop_") || w.id.hasPrefix("wh_ble_wk_")
                || w.id.hasPrefix("vbt_") || w.id.hasPrefix("watch_")
                || w.id.hasPrefix("live_wk_")
            return !prefixed
        }

        func isAutoDetected(_ w: EffortEventItem) -> Bool {
            w.id.hasPrefix("helio_ble_wk_") || w.id.hasPrefix("whoop_ble_") || w.id.hasPrefix("wh_ble_wk_")
        }

        func isGenericAutoTitle(_ title: String) -> Bool {
            let low = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return low == "entreno cardio (helio)"
                || low == "fuerza / funcional (helio)"
                || low == "caminata rápida (helio)"
                || low == "carrera (helio)"
                || low == "otro"
                || low == "entrenamiento"
                || low == "actividad"
                || low.contains("(whoop)")
        }

        func spanOf(_ w: EffortEventItem) -> (start: Int64, end: Int64, dur: Int64)? {
            guard let s = w.startEpochSec else { return nil }
            let dur = Int64(max(w.totalDurationSec ?? (w.durationMin * 60), 60))
            return (s, s + dur, dur)
        }

        func priorityScore(_ w: EffortEventItem) -> Int {
            let srcLow = (w.sourceName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var sc = 0
            if w.id.hasPrefix("helio_live_wk_") || w.id.hasPrefix("live_wk_") {
                sc += 125
            } else if w.id.hasPrefix("helio_gdsp_wk_") {
                sc += 98
            } else if w.id.hasPrefix("zepp_exp_wk_") {
                sc += 82
            } else if w.id.hasPrefix("vbt_") || w.id.hasPrefix("watch_strength_") || w.id.hasPrefix("watch_cardio_") {
                sc += 55
            } else if isAutoDetected(w) {
                sc += 40
            } else if UUID(uuidString: w.id) != nil && !srcLow.isEmpty {
                if srcLow.contains("improving") {
                    sc += 30 // HealthKit export echo — always yields to native `helio_*`, Watch, or Zepp!
                } else if srcLow.contains("helio") || srcLow.contains("zepp") || srcLow.contains("amazfit") || srcLow.contains("huami") {
                    sc += 88
                } else {
                    sc += 110 // Native Apple Watch / Fitness / Strava / 3rd-party HKWorkout
                }
            } else {
                sc += 70
            }

            if let exs = w.loggedExercises, !exs.isEmpty { sc += 40 }
            if let rts = w.routePoints, !rts.isEmpty { sc += 35 }
            if let spl = w.splits, !spl.isEmpty { sc += 10 }
            sc += min((w.hrSamples?.count ?? 0) / 2, 30)
            if let z6 = w.hrZoneSeconds6, z6.reduce(0, +) > 0 { sc += 12 }
            if w.hrRecovery1MinBpm != nil { sc += 10 }
            if w.avgPowerW != nil { sc += 8 }
            if w.kcal > 0 { sc += 6 }
            if (w.distanceKm ?? 0) > 0 { sc += 6 }
            if w.avgHrBpm > 0 { sc += 6 }
            if w.rpe != nil || !(w.reflectionNote?.isEmpty ?? true) { sc += 5 }
            sc += min(max(w.durationMin, 0) / 5, 10)
            return sc
        }

        func areDuplicates(_ a: EffortEventItem, _ b: EffortEventItem) -> Bool {
            if a.id == b.id { return true }
            if isPureManual(a) && isPureManual(b) { return false }
            guard let sa = spanOf(a), let sb = spanOf(b) else { return false }
            let overlap = min(sa.end, sb.end) - max(sa.start, sb.start)
            guard overlap > 0 else { return false }
            let minDur = Double(max(min(sa.dur, sb.dur), 60))
            let overlapFrac = Double(overlap) / minDur
            let startDiff = abs(sa.start - sb.start)
            if overlapFrac >= 0.45 { return true }
            if (isAutoDetected(a) || isAutoDetected(b)) && (overlapFrac >= 0.30 || (overlap >= 180 && startDiff <= 600)) {
                return true
            }
            if startDiff <= 180 && overlap >= 120 && overlapFrac >= 0.30 {
                return true
            }
            return false
        }

        func mergePair(winner: EffortEventItem, loser: EffortEventItem) -> EffortEventItem {
            var merged = ImprovingStore.mergeWorkoutPreservingUserAnnotations(fresh: winner, existing: loser)
            if let wEx = winner.loggedExercises, !wEx.isEmpty,
               let lEx = loser.loggedExercises, !lEx.isEmpty {
                let combinedEx = LiveStrengthSessionController.mergeExercises(
                    existing: wEx,
                    incoming: lEx,
                    workoutStartEpochSec: merged.startEpochSec
                )
                merged.loggedExercises = combinedEx
                merged.totalSets = combinedEx.flatMap { $0.sets.filter(\.completed) }.count
                let vol = combinedEx.reduce(0.0) { $0 + $1.totalVolumeKg }
                merged.totalVolumeKg = vol > 0 ? ((vol * 10.0).rounded() / 10.0) : merged.totalVolumeKg
            }
            if isGenericAutoTitle(merged.title) && !isGenericAutoTitle(loser.title) {
                merged.title = loser.title
                merged.categoryLabel = loser.categoryLabel
            }
            if merged.kcal <= 0 && loser.kcal > 0 {
                merged.kcal = loser.kcal
            }
            if merged.avgHrBpm <= 0 && loser.avgHrBpm > 0 {
                merged.avgHrBpm = loser.avgHrBpm
            }
            if merged.minHrBpm == nil { merged.minHrBpm = loser.minHrBpm }
            if merged.maxHrBpm == nil { merged.maxHrBpm = loser.maxHrBpm }
            if (merged.hrSamples?.count ?? 0) < 5 && (loser.hrSamples?.count ?? 0) >= 5 {
                merged.hrSamples = loser.hrSamples
                if let lz = loser.hrZoneSeconds6, lz.reduce(0, +) > 0 {
                    merged.hrZoneSeconds6 = lz
                    merged.hrZoneMinutes6 = loser.hrZoneMinutes6
                }
            }
            if (merged.distanceKm ?? 0) <= 0, let ld = loser.distanceKm, ld > 0 {
                merged.distanceKm = ld
            }
            if merged.avgPowerW == nil { merged.avgPowerW = loser.avgPowerW }
            if merged.avgCadenceRpm == nil { merged.avgCadenceRpm = loser.avgCadenceRpm }
            if merged.strainScore <= 0 && loser.strainScore > 0 {
                merged.strainScore = loser.strainScore
                merged.strainPct = loser.strainPct
            }
            return merged
        }

        // First collapse exact ID duplicates deterministically
        var byIdOrder: [String] = []
        var byIdMap: [String: EffortEventItem] = [:]
        for w in workouts {
            if let prev = byIdMap[w.id] {
                let win = priorityScore(w) >= priorityScore(prev) ? w : prev
                let lose = priorityScore(w) >= priorityScore(prev) ? prev : w
                byIdMap[w.id] = mergePair(winner: win, loser: lose)
            } else {
                byIdOrder.append(w.id)
                byIdMap[w.id] = w
            }
        }
        let uniqueById = byIdOrder.compactMap { byIdMap[$0] }
            .sorted { ($0.startEpochSec ?? 0) < ($1.startEpochSec ?? 0) }

        // Then collapse overlapping simultaneous duplicates across sources
        var result: [EffortEventItem] = []
        result.reserveCapacity(uniqueById.count)
        for cand in uniqueById {
            if let dupIdx = result.firstIndex(where: { areDuplicates($0, cand) }) {
                let existing = result[dupIdx]
                if priorityScore(cand) > priorityScore(existing) {
                    result[dupIdx] = mergePair(winner: cand, loser: existing)
                } else {
                    result[dupIdx] = mergePair(winner: existing, loser: cand)
                }
            } else {
                result.append(cand)
            }
        }
        return result.sorted { ($0.startEpochSec ?? 0) < ($1.startEpochSec ?? 0) }
    }

    /// Seeds a backward-compatible `WatchRawDaySnapshot` from a pre-M2 `RealBiometricDaySummary`
    /// so offline fusion mode changes and retroactive M3 recalculations work immediately on upgrade!
    static func seedFromLegacyDay(_ day: RealBiometricDaySummary) -> WatchRawDaySnapshot? {
        let sleepIsWatch = day.hasRecordedSleep && !(day.sleepSession?.sourceName?.uppercased().contains("WHOOP") ?? false)
        let hrvIsWatch = day.watchBaselineHrvMs != nil
            || (day.hrvMs != nil && !(day.hrvSourceDeviceLabel?.uppercased().contains("WHOOP") ?? false) && !(day.hrvMethodLabel?.uppercased().contains("WHOOP 4.0") ?? false) && !(day.hrvMethodLabel?.uppercased().contains("WHOOP 5.0") ?? false))
        let watchWorkouts = Self.deduplicateWorkouts(day.workouts.filter {
            !($0.sourceName?.uppercased().contains("WHOOP") ?? false)
                && !$0.id.hasPrefix("whoop_ble_")
                && !$0.id.hasPrefix("vbt_")
        })

        let seeded = WatchRawDaySnapshot(
            dateIso: day.dateIso,
            capturedAtEpoch: 1,
            asleepMinutes: sleepIsWatch ? day.asleepMinutes : nil,
            inBedMinutes: sleepIsWatch ? day.inBedMinutes : nil,
            deepMinutes: sleepIsWatch ? day.deepMinutes : nil,
            remMinutes: sleepIsWatch ? day.remMinutes : nil,
            coreMinutes: sleepIsWatch ? day.coreMinutes : nil,
            awakeMinutes: sleepIsWatch ? day.awakeMinutes : nil,
            sleepSession: sleepIsWatch ? day.sleepSession : nil,
            healthKitNaps: (day.detectedNapSpans ?? []).compactMap { sp in
                guard sp.id.hasPrefix("hk_nap_") else { return nil }
                let mins = max(Int((sp.endEpochSec - sp.startEpochSec) / 60), 15)
                return WatchRawNapSpan(startEpochSec: sp.startEpochSec, endEpochSec: sp.endEpochSec, asleepMinutes: mins, sourceName: "Apple Watch")
            },
            hrvMs: day.watchBaselineHrvMs ?? (hrvIsWatch ? day.hrvMs : nil),
            hrvMethodLabel: day.watchBaselineHrvLabel ?? (hrvIsWatch ? day.hrvMethodLabel : nil),
            hrvSampleCount: day.watchBaselineHrvSampleCount ?? (hrvIsWatch ? day.hrvSampleCount : nil),
            restingHrBpm: day.watchBaselineRhrBpm ?? (hrvIsWatch ? day.restingHrBpm : nil),
            sleepingMeanHrBpm: day.watchBaselineRhrBpm,
            liveHrBpm: day.liveHrBpm,
            respRateRpm: day.respRateRpm,
            spo2Percent: day.spo2Percent,
            wristTempAbsoluteC: day.wristTempAbsoluteC,
            wristTempDeltaC: day.wristTempAbsoluteC != nil ? day.wristTempDeltaC : nil,
            sleepNoiseOver50Db: day.sleepNoiseOver50Db,
            stepsCount: day.stepsCount,
            activeKcal: day.activeKcal,
            basalKcal: day.basalKcal,
            daylightMinutes: day.daylightMinutes,
            vo2MaxMlKgMin: day.vo2MaxMlKgMin,
            hrRecoveryBpm: day.hrRecoveryBpm,
            bodyWeightKg: day.bodyWeightKg,
            bodyFatPct: day.bodyFatPct,
            leanMassKg: day.leanMassKg,
            systolicBp: day.systolicBp,
            diastolicBp: day.diastolicBp,
            workouts: watchWorkouts,
            hrZoneMinutes: day.hrZoneMinutes,
            hrZone0Minutes: day.hrZone0Minutes
        )
        return seeded.hasAnyTelemetry ? seeded : nil
    }
}

/// Immutable morning anchor sealing a day's overnight HRV, RHR, Sleep window, and WHOOP overnight curves
/// once consolidated so daytime WHOOP backfills, HealthKit pings, BLE disconnects, or daytime device removals
/// can NEVER retroactively drift the morning metrics (0.0 ms drift guarantee).
struct MorningBiometricLock: Codable, Equatable, Sendable {
    var hrvMs: Double
    var hrvMethodLabel: String? = nil
    var hrvSampleCount: Int? = nil
    var hrvSourceDeviceLabel: String? = nil
    var hrvCascadeLevel: Int? = nil
    var rhrBpm: Double? = nil
    var rhrSourceLabel: String? = nil
    var sleepStartEpoch: Int64? = nil
    var sleepEndEpoch: Int64? = nil
    var sleepSourceLabel: String? = nil
    var whoopNightCoveragePct: Int? = nil
    var whoopOvernightRrBins: Int = 0
    var hasAuthoritativeWhoopHistory: Bool = false
    var hasPrimaryWatchSleep: Bool = false
    var isFinal: Bool = false
    var lockedAtEpoch: Double
    var fusionModeAtLock: String
    var hrvMethodAtLock: String
    var lockedSleepHrSamples: [TimedBiometricPoint]? = nil
    var lockedSleepHrvSamples: [TimedBiometricPoint]? = nil
    var lockedSleepHrSourceLabel: String? = nil
    var lockedSleepHrvSourceLabel: String? = nil
    /// Sealed asleep duration + nocturnal HR dip & slope (prevents midday drift & enables legitimate extended-sleep reopen).
    var asleepMinutesAtLock: Int? = nil
    var lockedHrDipPct: Double? = nil
    var lockedRecoverySlopeBpmPerHour: Double? = nil
    var lockedNadirMinuteOfDay: Int? = nil
}

/// Compact audit trail entry recording why today's morning HRV was first established or legitimately upgraded
/// (e.g. provisional WHOOP offload -> final Watch sleep + complete WHOOP overnight R-R).
struct HrvAuditEvent: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String
    var timestampEpoch: Double
    var previousHrvMs: Double?
    var newHrvMs: Double
    var sourceLabel: String
    var reason: String
}

/// Transparent per-metric provenance report showing exactly which sensor fed Sleep, HRV, RHR, Recovery, Vitals, and Stress.
struct DayFusionProvenance: Codable, Equatable, Hashable, Sendable {
    var fusionModeRaw: String
    var sleepSource: String
    var hrvSource: String
    var hrvCascadeLevel: Int? = nil // 1=Último SWS, 2=Todos SWS, 3=Asleep WHOOP, 4=Noche WHOOP, 5=Respaldo Watch
    var rhrSource: String
    var recoverySource: String
    var vitalsSource: String
    var stressSource: String
    var whoopNightCoveragePct: Int? = nil
    var whoopOvernightRrBins: Int = 0
    var watchSleepMinutes: Int? = nil
    var whoopSleepMinutes: Int? = nil
    var watchHrvMs: Double? = nil
    var whoopHrvMs: Double? = nil
    var watchRhrBpm: Double? = nil
    var whoopRhrBpm: Double? = nil
    var hasDivergenceWarning: Bool = false
    var divergenceSummary: String? = nil
    var morningLockFinal: Bool? = nil
    var morningLockedAtEpoch: Double? = nil
    var morningLockSummary: String? = nil

    var hrvCascadeDescription: String? {
        switch hrvCascadeLevel {
        case 1: return "Nivel 1 · Ponderada WHOOP (Último SWS + noche)"
        case 2: return "Nivel 2 · Ponderada WHOOP (Bloques SWS + noche)"
        case 3: return "Nivel 3 · Sueño dormido completo WHOOP"
        case 4: return "Nivel 4 · Ventana nocturna WHOOP"
        case 5: return "Nivel 5 · Respaldo Apple Watch (sin WHOOP)"
        default: return nil
        }
    }
}

// MARK: - M4: Coach AI Conscious Memory Models (Semantic + Temporal + Episodic)

enum CoachMemoryCategory: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case healthInjury      // Lesiones, molestias, patologías, suplementos
    case goals             // Objetivos deportivos, retos, composición corporal
    case nutrition         // Alergias, intolerancias, gustos alimentarios
    case training          // Equipo, deportes, rutinas, días de entreno
    case lifestyle         // Trabajo, turnos, familia, rutina de sueño
    case temporaryContext  // Contexto pasajero con caducidad automática
    case coachPreferences  // Preferencias sobre el trato y estilo del Coach

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .healthInjury: return "Salud y Lesiones"
        case .goals: return "Objetivos"
        case .nutrition: return "Nutrición"
        case .training: return "Entrenamiento"
        case .lifestyle: return "Estilo de Vida"
        case .temporaryContext: return "Temporal"
        case .coachPreferences: return "Estilo Coach"
        }
    }

    var shortName: String {
        switch self {
        case .healthInjury: return "Salud"
        case .goals: return "Objetivos"
        case .nutrition: return "Nutrición"
        case .training: return "Entreno"
        case .lifestyle: return "Vida"
        case .temporaryContext: return "Temporal"
        case .coachPreferences: return "Coach"
        }
    }

    var icon: String {
        switch self {
        case .healthInjury: return "cross.case.fill"
        case .goals: return "target"
        case .nutrition: return "fork.knife"
        case .training: return "dumbbell.fill"
        case .lifestyle: return "calendar.badge.clock"
        case .temporaryContext: return "hourglass"
        case .coachPreferences: return "bubble.left.and.text.bubble.right.fill"
        }
    }

    var accentHex: UInt64 {
        switch self {
        case .healthInjury: return 0xF87171
        case .goals: return 0x34D399
        case .nutrition: return 0xFBBF24
        case .training: return 0x60A5FA
        case .lifestyle: return 0xA78BFA
        case .temporaryContext: return 0xFB923C
        case .coachPreferences: return 0x38BDF8
        }
    }
}

enum CoachMemoryImportance: String, Codable, Equatable, Hashable, Sendable {
    case critical
    case high
    case normal

    var rankWeight: Double {
        switch self {
        case .critical: return 3.0
        case .high: return 2.0
        case .normal: return 1.0
        }
    }
}

enum CoachMemoryOrigin: String, Codable, Equatable, Hashable, Sendable {
    case autoExtracted
    case userManual
    case coachTool

    var badgeText: String {
        switch self {
        case .autoExtracted: return "Auto"
        case .userManual: return "Manual"
        case .coachTool: return "Coach"
        }
    }
}

enum CoachAutoMemoryMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case automatic        // Saves automatically in background + inline Undo pill
    case askBeforeSaving  // Surfaces 1-tap Save / Ignore pill in chat
    case off              // Manual only

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .automatic: return "Automática"
        case .askBeforeSaving: return "Preguntar"
        case .off: return "Desactivada"
        }
    }

    var subtitle: String {
        switch self {
        case .automatic:
            return "Guarda automáticamente lo relevante en segundo plano y muestra una pill discreta con opción de Olvidar en 1 toque."
        case .askBeforeSaving:
            return "Detecta hechos importantes y te propone guardarlos en 1 toque antes de añadirlos a tu conciencia."
        case .off:
            return "Solo guarda lo que añadas manualmente o le pidas recordar de forma explícita."
        }
    }
}

struct CoachMemoryRecord: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: String
    var content: String
    var category: CoachMemoryCategory
    var importance: CoachMemoryImportance
    var origin: CoachMemoryOrigin
    var createdAtEpoch: Double
    var updatedAtEpoch: Double
    var lastReferencedEpoch: Double? = nil
    var expiresAtEpoch: Double? = nil
    var sourceThreadId: String? = nil
    var isPinned: Bool = false
    var isArchived: Bool = false
    var archivedReason: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, content, category, importance, origin
        case createdAtEpoch, updatedAtEpoch, lastReferencedEpoch, expiresAtEpoch
        case sourceThreadId, isPinned, isArchived, archivedReason
    }

    init(
        id: String = UUID().uuidString,
        content: String,
        category: CoachMemoryCategory = .lifestyle,
        importance: CoachMemoryImportance = .normal,
        origin: CoachMemoryOrigin = .autoExtracted,
        createdAtEpoch: Double = Date().timeIntervalSince1970,
        updatedAtEpoch: Double = Date().timeIntervalSince1970,
        lastReferencedEpoch: Double? = nil,
        expiresAtEpoch: Double? = nil,
        sourceThreadId: String? = nil,
        isPinned: Bool = false,
        isArchived: Bool = false,
        archivedReason: String? = nil
    ) {
        self.id = id
        self.content = content
        self.category = category
        self.importance = importance
        self.origin = origin
        self.createdAtEpoch = createdAtEpoch
        self.updatedAtEpoch = updatedAtEpoch
        self.lastReferencedEpoch = lastReferencedEpoch
        self.expiresAtEpoch = expiresAtEpoch
        self.sourceThreadId = sourceThreadId
        self.isPinned = isPinned
        self.isArchived = isArchived
        self.archivedReason = archivedReason
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        content = try c.decode(String.self, forKey: .content)
        category = try c.decodeIfPresent(CoachMemoryCategory.self, forKey: .category) ?? .lifestyle
        importance = try c.decodeIfPresent(CoachMemoryImportance.self, forKey: .importance) ?? .normal
        origin = try c.decodeIfPresent(CoachMemoryOrigin.self, forKey: .origin) ?? .userManual
        createdAtEpoch = try c.decodeIfPresent(Double.self, forKey: .createdAtEpoch) ?? Date().timeIntervalSince1970
        updatedAtEpoch = try c.decodeIfPresent(Double.self, forKey: .updatedAtEpoch) ?? createdAtEpoch
        lastReferencedEpoch = try c.decodeIfPresent(Double.self, forKey: .lastReferencedEpoch)
        expiresAtEpoch = try c.decodeIfPresent(Double.self, forKey: .expiresAtEpoch)
        sourceThreadId = try c.decodeIfPresent(String.self, forKey: .sourceThreadId)
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        archivedReason = try c.decodeIfPresent(String.self, forKey: .archivedReason)
    }

    func isExpired(at nowEpoch: Double = Date().timeIntervalSince1970) -> Bool {
        guard !isPinned, let exp = expiresAtEpoch else { return false }
        return exp <= nowEpoch
    }

    func daysRemaining(at nowEpoch: Double = Date().timeIntervalSince1970) -> Int? {
        guard !isPinned, let exp = expiresAtEpoch else { return nil }
        let diff = exp - nowEpoch
        guard diff > 0 else { return 0 }
        return max(Int(ceil(diff / 86_400.0)), 1)
    }
}

struct CoachEpisodeSummary: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: String // threadId
    var dateIso: String
    var summary: String
    var topics: [CoachMemoryCategory]
    var updatedAtEpoch: Double
}

/// Inline feedback badge displayed subtly beneath an AI message whenever Conscious Memory adds, updates, or resolves a memory.
struct CoachMemoryChatEvent: Identifiable, Codable, Equatable, Hashable, Sendable {
    enum Kind: String, Codable, Equatable, Hashable, Sendable {
        case added
        case updated
        case resolved
        case proposed
    }

    let id: String
    var memoryId: String
    var kind: Kind
    var category: CoachMemoryCategory
    var summaryText: String
    var ttlDays: Int? = nil
    var isUndone: Bool = false
    var isAccepted: Bool = true
    var proposedAction: CoachMemoryOpKind? = nil
    /// Preserved prior values for `.updated` events so tapping "Deshacer" rolls back cleanly instead of deleting the memory.
    var previousContent: String? = nil
    var previousCategory: CoachMemoryCategory? = nil
    var previousExpiresAtEpoch: Double? = nil
}

// MARK: - Automatic Device Wear-State Detection & Dual-Sensor Mode Switching

enum DeviceWearStatus: String, Codable, Equatable, Hashable, Sendable {
    case worn
    case offWrist
    case unknown

    var displayLabel: String {
        switch self {
        case .worn: return "Puesto"
        case .offWrist: return "Quitado"
        case .unknown: return "Sin señal"
        }
    }

    var feminineLabel: String {
        switch self {
        case .worn: return "Puesta"
        case .offWrist: return "Quitada"
        case .unknown: return "Sin señal"
        }
    }
}

struct SensorWearEvaluationInput: Equatable, Sendable {
    let nowEpoch: Double
    let hasWatchConfigured: Bool
    let watchLastHrEpoch: Double?
    let watchHasTodayPrimarySleep: Bool
    let whoopHasStrapOrData: Bool
    let whoopConnected: Bool
    let whoopSkinContactDetected: Bool?
    let whoopOffWristSinceEpoch: Double?
    let whoopLastWornEpoch: Double?
    let whoopHasTodayPrimarySleep: Bool
    let currentMode: DualSensorFusionMode
    /// Optional latest Apple Watch-verified activity epoch (strictly Watch activeEnergyBurned, NEVER iPhone pedometer steps).
    let watchLastActivityEpoch: Double?
    /// Live WatchConnectivity foreground reachability (`true` = Watch app active & awake; `false` is neutral because watch face isn't reachable).
    let watchIsReachable: Bool?
    /// Live charging state reported by `ImprovingWatch` (`true` = on charger / full on puck -> immediately off-wrist).
    let watchIsCharging: Bool?
    /// Latest battery percentage (0...100) reported by `ImprovingWatch` (`<= 1` -> dead/off-wrist).
    let watchBatteryPct: Int?
    /// `false` while initial HealthKit sync hasn't completed yet (prevents premature false `.offWrist` on cold launch / midnight rollover).
    let hasRecentHealthKitSync: Bool

    init(
        nowEpoch: Double,
        hasWatchConfigured: Bool,
        watchLastHrEpoch: Double?,
        watchHasTodayPrimarySleep: Bool,
        whoopHasStrapOrData: Bool,
        whoopConnected: Bool,
        whoopSkinContactDetected: Bool?,
        whoopOffWristSinceEpoch: Double?,
        whoopLastWornEpoch: Double?,
        whoopHasTodayPrimarySleep: Bool,
        currentMode: DualSensorFusionMode,
        watchLastActivityEpoch: Double? = nil,
        watchIsReachable: Bool? = nil,
        watchIsCharging: Bool? = nil,
        watchBatteryPct: Int? = nil,
        hasRecentHealthKitSync: Bool = true
    ) {
        self.nowEpoch = nowEpoch
        self.hasWatchConfigured = hasWatchConfigured
        self.watchLastHrEpoch = watchLastHrEpoch
        self.watchHasTodayPrimarySleep = watchHasTodayPrimarySleep
        self.whoopHasStrapOrData = whoopHasStrapOrData
        self.whoopConnected = whoopConnected
        self.whoopSkinContactDetected = whoopSkinContactDetected
        self.whoopOffWristSinceEpoch = whoopOffWristSinceEpoch
        self.whoopLastWornEpoch = whoopLastWornEpoch
        self.whoopHasTodayPrimarySleep = whoopHasTodayPrimarySleep
        self.currentMode = currentMode
        self.watchLastActivityEpoch = watchLastActivityEpoch
        self.watchIsReachable = watchIsReachable
        self.watchIsCharging = watchIsCharging
        self.watchBatteryPct = watchBatteryPct
        self.hasRecentHealthKitSync = hasRecentHealthKitSync
    }
}

struct SensorWearStateSnapshot: Equatable, Sendable {
    let watchStatus: DeviceWearStatus
    let whoopStatus: DeviceWearStatus
    let recommendedMode: DualSensorFusionMode?
    let combinationKey: String
    let reason: String

    static let initial = SensorWearStateSnapshot(
        watchStatus: .unknown,
        whoopStatus: .unknown,
        recommendedMode: nil,
        combinationKey: "unknown|unknown",
        reason: "Esperando señal de tus sensores para ajustar el modo automáticamente."
    )
}

/// Pure deterministic wear-detection engine with anti-flap hysteresis.
/// Automatically switches daytime live tracking between `.autoBestOfBoth` (both worn), `.whoopPrimary` (Watch off-wrist/charging/dead),
/// and `.appleWatchPrimary` (WHOOP off-wrist/disconnected) using strictly Apple Watch-verified HR/activeEnergy (never iPhone steps).
enum DeviceWearModeEngine {
    /// Minimum sustained off-wrist skin contact duration on WHOOP BLE before switching away (2 minutes).
    static let whoopOffWristHysteresisSec: Double = 120.0
    /// Maximum age of an Apple Watch-only HR/activeEnergy reading to treat Apple Watch as actively worn (45 minutes).
    static let watchWornFreshnessSec: Double = 45.0 * 60.0
    /// Minimum silence duration on Apple Watch-only HR/activeEnergy before treating Watch as off-wrist/dead (70 minutes).
    static let watchOffWristThresholdSec: Double = 70.0 * 60.0
    /// Maximum age of a WHOOP bin/HR reading to treat WHOOP as worn while BLE is momentarily disconnected (45 minutes).
    static let whoopDisconnectedWornGraceSec: Double = 45.0 * 60.0
    /// Disconnected WHOOP silence duration before treating WHOOP as off-wrist/inactive (90 minutes).
    static let whoopDisconnectedOffWristSec: Double = 90.0 * 60.0

    static func evaluate(_ input: SensorWearEvaluationInput) -> SensorWearStateSnapshot {
        // 1. Resolve WHOOP wear status
        let whoopStatus: DeviceWearStatus
        if !input.whoopHasStrapOrData {
            whoopStatus = .unknown
        } else if input.whoopConnected {
            if input.whoopSkinContactDetected == false {
                if let since = input.whoopOffWristSinceEpoch,
                   (input.nowEpoch - since) >= whoopOffWristHysteresisSec {
                    whoopStatus = .offWrist
                } else {
                    whoopStatus = .unknown
                }
            } else if input.whoopSkinContactDetected == true {
                whoopStatus = .worn
            } else if let lastWhoop = input.whoopLastWornEpoch,
                      (input.nowEpoch - lastWhoop) <= whoopDisconnectedWornGraceSec {
                whoopStatus = .worn
            } else {
                whoopStatus = .unknown
            }
        } else {
            if let lastWhoop = input.whoopLastWornEpoch {
                let age = input.nowEpoch - lastWhoop
                if age <= whoopDisconnectedWornGraceSec {
                    whoopStatus = .worn
                } else if age >= whoopDisconnectedOffWristSec {
                    whoopStatus = .offWrist
                } else {
                    whoopStatus = .unknown
                }
            } else {
                whoopStatus = .offWrist
            }
        }

        // 2. Resolve Apple Watch wear status (strictly Watch-verified HR + activeEnergy + Watch charging/battery state)
        let effectiveWatchEpoch: Double? = {
            switch (input.watchLastHrEpoch, input.watchLastActivityEpoch) {
            case let (h?, a?): return max(h, a)
            case let (h?, nil): return h
            case let (nil, a?): return a
            case (nil, nil): return nil
            }
        }()
        let watchStatus: DeviceWearStatus
        var watchOffReasonPrefix = "Apple Watch quitado"
        if !input.hasWatchConfigured {
            watchStatus = .unknown
        } else if input.watchIsCharging == true {
            watchStatus = .offWrist
            watchOffReasonPrefix = "Apple Watch cargando"
        } else if let batt = input.watchBatteryPct, batt <= 1 {
            watchStatus = .offWrist
            watchOffReasonPrefix = "Apple Watch sin batería"
        } else if let lastWatch = effectiveWatchEpoch {
            let age = input.nowEpoch - lastWatch
            if age <= watchWornFreshnessSec {
                watchStatus = .worn
            } else if age >= watchOffWristThresholdSec {
                // If HealthKit hasn't finished syncing on cold start yet, avoid false off-wrist until sync lands
                watchStatus = input.hasRecentHealthKitSync ? .offWrist : .unknown
                watchOffReasonPrefix = "Apple Watch quitado o sin batería"
            } else {
                watchStatus = .unknown
            }
        } else {
            // No Watch sample epoch yet: NEVER blindly mark .offWrist while HealthKit is syncing or Watch is reachable!
            if !input.hasRecentHealthKitSync || input.watchIsReachable == true {
                watchStatus = .unknown
            } else if input.whoopHasTodayPrimarySleep && !input.watchHasTodayPrimarySleep {
                watchStatus = .offWrist
                watchOffReasonPrefix = "Apple Watch sin registro hoy"
            } else {
                watchStatus = .unknown
            }
        }

        // 3. Map wear combination -> recommended DualSensorFusionMode (never flips on .unknown!)
        let comboKey = "\(watchStatus.rawValue)|\(whoopStatus.rawValue)"
        let recommended: DualSensorFusionMode?
        let reason: String

        switch (watchStatus, whoopStatus) {
        case (.worn, .worn):
            recommended = .autoBestOfBoth
            reason = "Apple Watch y WHOOP puestos · Fusión Dual activa."
        case (.offWrist, .worn):
            recommended = .whoopPrimary
            reason = "\(watchOffReasonPrefix) y WHOOP puesta · Modo Solo WHOOP automático."
        case (.worn, .offWrist):
            recommended = .appleWatchPrimary
            reason = "WHOOP quitada y Apple Watch puesto · Modo Solo Apple Watch automático."
        case (.offWrist, .offWrist):
            recommended = nil
            reason = "Ambos dispositivos quitados · Manteniendo \(input.currentMode.displayName)."
        case (.unknown, .worn):
            recommended = nil
            reason = "WHOOP puesta · Esperando señal de Apple Watch para ajustar el modo."
        case (.worn, .unknown):
            recommended = nil
            reason = "Apple Watch puesto · Verificando contacto de la pulsera WHOOP."
        default:
            recommended = nil
            reason = "Verificando sensores activos · Manteniendo \(input.currentMode.displayName)."
        }

        return SensorWearStateSnapshot(
            watchStatus: watchStatus,
            whoopStatus: whoopStatus,
            recommendedMode: recommended,
            combinationKey: comboKey,
            reason: reason
        )
    }
}
