import Foundation
import SwiftUI
import AppleWatchReader

struct RealBiometricDaySummary: Codable, Equatable, Identifiable {
    var id: String { dateIso }
    let dateIso: String // yyyy-MM-dd
    var liveHrBpm: Int?
    var restingHrBpm: Double?
    var hrvMs: Double?
    var hrvMethodLabel: String?
    var syncDiagnosticLine: String?
    var respRateRpm: Double?
    var wristTempDeltaC: Double?
    var wristTempAbsoluteC: Double?
    var spo2Percent: Double?
    var asleepMinutes: Int?
    var inBedMinutes: Int?
    var deepMinutes: Int?
    var remMinutes: Int?
    var coreMinutes: Int?
    var awakeMinutes: Int?
    var sleepPct: Int?
    var sleepDebtMinutes: Int?
    var sleepNeedMinutes: Int? = nil
    var sleepSession: SleepSessionDetail?
    var strain21: Double?
    var strainPct: Int?
    var recoveryPct: Int?
    var stressScore: Int?
    var energyBankPercent: Int?
    var stepsCount: Int?
    var vo2MaxMlKgMin: Double?
    var hrRecoveryBpm: Double?
    var glucoseMgDl: Int?
    var activeKcal: Int?
    var basalKcal: Int? = nil
    var daylightMinutes: Int?
    var sleepNoiseOver50Db: Bool?
    var bodyWeightKg: Double?
    var bodyFatPct: Double?
    var leanMassKg: Double?
    var systolicBp: Int?
    var diastolicBp: Int?
    var hrZoneMinutes: [Int]
    var hrZone0Minutes: Int? = nil
    var distanceKm: Double? = nil
    var elevationM: Double? = nil
    var avgPowerW: Double? = nil
    var avgCadenceRpm: Double? = nil
    var stressSeries24h: [Double]
    var energySeries24h: [Double]
    var stressSamples5m: [TimedBiometricPoint]
    var energySamples5m: [TimedBiometricPoint]
    var strengthMinutes: Int
    var workouts: [EffortEventItem]
    var hrvSampleCount: Int? = nil
    var detectedNapMinutes: Int? = nil
    var detectedNapSpans: [SleepStageBlock]? = nil
    var sleepPerformancePct: Int? = nil
    /// Dual-sensor fusion provenance (optional, backward-compatible with older persisted snapshots).
    var dualSensorFusionLabel: String? = nil
    var sleepSourceLabel: String? = nil
    var stressSourceLabel: String? = nil
    var hrvSourceDeviceLabel: String? = nil
    /// Preserved Apple Watch / HealthKit HRV & RHR snapshot so switching Dual-Sensor Fusion modes
    /// between `Automática`, `WHOOP`, and `Watch` recomputes instantaneously offline without losing data!
    var watchBaselineHrvMs: Double? = nil
    var watchBaselineHrvLabel: String? = nil
    var watchBaselineHrvSampleCount: Int? = nil
    var watchBaselineRhrBpm: Double? = nil
    /// Cross-device concordance & WHOOP nocturnal coverage diagnostics (optional, backward-compatible).
    var dualSensorConcordanceLabel: String? = nil
    var whoopNightCoveragePct: Int? = nil
    /// Precision Masterplan telemetry (optional, 100% backward-compatible).
    var confidenceTierRaw: String? = nil
    var baevskySiMean: Double? = nil
    var overnightLfHfRatio: Double? = nil
    var parasympatheticSaturationFlag: Bool? = nil
    var daytimeHrP10Bpm: Double? = nil
    /// M1–M3 backward-compatible masterplan fields (all optional via `decodeIfPresent`).
    var napSessions: [NapSessionRecord]? = nil
    var fusionProvenance: DayFusionProvenance? = nil
    var physiologyCalibrationVersion: Int? = nil
    /// Deterministic morning lock sealing overnight HRV/RHR/Sleep once settled so daytime syncs produce 0.0 ms drift.
    var morningLock: MorningBiometricLock? = nil
    /// Compact per-day audit log of legitimate morning HRV lock transitions (max 6 entries).
    var hrvAuditEvents: [HrvAuditEvent]? = nil

    /// Minimum real asleep duration (2 hours) required for a session to qualify as a genuine primary sleep
    /// rather than a short couch doze, sensor glitch, or partial early-night fragment at ~01:00 AM.
    /// Aligns 1:1 with `NightlySleepSession.isPrimary` (`>= 120 min`) and prevents phantom Sleep/Recovery scores.
    static let minimumPrimarySleepMinutes: Int = 120

    /// True strictly when a genuine primary sleep record (>= 120 min asleep or staged Deep/REM/Core) exists for this date.
    /// Never satisfied by `inBed` alone, empty `sleepSession`, short micro-sleeps, or stale `sleepPct` without real sleep!
    var hasRecordedSleep: Bool {
        if let m = asleepMinutes, m >= Self.minimumPrimarySleepMinutes { return true }
        if (deepMinutes ?? 0) + (remMinutes ?? 0) + (coreMinutes ?? 0) >= Self.minimumPrimarySleepMinutes { return true }
        if let s = sleepSession {
            let stagedSec = (s.deepSeconds ?? 0) + (s.remSeconds ?? 0) + (s.coreSeconds ?? 0)
            if stagedSec >= Self.minimumPrimarySleepMinutes * 60 { return true }
        }
        return false
    }

    enum CodingKeys: String, CodingKey {
        case dateIso, liveHrBpm, restingHrBpm, hrvMs, hrvMethodLabel, syncDiagnosticLine
        case respRateRpm, wristTempDeltaC, wristTempAbsoluteC, spo2Percent
        case asleepMinutes, inBedMinutes, deepMinutes, remMinutes, coreMinutes, awakeMinutes
        case sleepPct, sleepDebtMinutes, sleepNeedMinutes, sleepSession
        case strain21, strainPct, recoveryPct, stressScore, energyBankPercent
        case stepsCount, vo2MaxMlKgMin, hrRecoveryBpm, glucoseMgDl, activeKcal, basalKcal
        case daylightMinutes, sleepNoiseOver50Db, bodyWeightKg, bodyFatPct, leanMassKg
        case systolicBp, diastolicBp, hrZoneMinutes, hrZone0Minutes
        case distanceKm, elevationM, avgPowerW, avgCadenceRpm
        case stressSeries24h, energySeries24h, stressSamples5m, energySamples5m
        case strengthMinutes, workouts
        case hrvSampleCount, detectedNapMinutes, detectedNapSpans, sleepPerformancePct
        case dualSensorFusionLabel, sleepSourceLabel, stressSourceLabel, hrvSourceDeviceLabel
        case watchBaselineHrvMs, watchBaselineHrvLabel, watchBaselineHrvSampleCount, watchBaselineRhrBpm
        case dualSensorConcordanceLabel, whoopNightCoveragePct
        case confidenceTierRaw, baevskySiMean, overnightLfHfRatio, parasympatheticSaturationFlag, daytimeHrP10Bpm
        case napSessions, fusionProvenance, physiologyCalibrationVersion
        case morningLock, hrvAuditEvents
    }

    init(
        dateIso: String,
        liveHrBpm: Int? = nil,
        restingHrBpm: Double? = nil,
        hrvMs: Double? = nil,
        hrvMethodLabel: String? = nil,
        syncDiagnosticLine: String? = nil,
        respRateRpm: Double? = nil,
        wristTempDeltaC: Double? = nil,
        wristTempAbsoluteC: Double? = nil,
        spo2Percent: Double? = nil,
        asleepMinutes: Int? = nil,
        inBedMinutes: Int? = nil,
        deepMinutes: Int? = nil,
        remMinutes: Int? = nil,
        coreMinutes: Int? = nil,
        awakeMinutes: Int? = nil,
        sleepPct: Int? = nil,
        sleepDebtMinutes: Int? = nil,
        sleepNeedMinutes: Int? = nil,
        sleepSession: SleepSessionDetail? = nil,
        strain21: Double? = nil,
        strainPct: Int? = nil,
        recoveryPct: Int? = nil,
        stressScore: Int? = nil,
        energyBankPercent: Int? = nil,
        stepsCount: Int? = nil,
        vo2MaxMlKgMin: Double? = nil,
        hrRecoveryBpm: Double? = nil,
        glucoseMgDl: Int? = nil,
        activeKcal: Int? = nil,
        daylightMinutes: Int? = nil,
        sleepNoiseOver50Db: Bool? = nil,
        bodyWeightKg: Double? = nil,
        bodyFatPct: Double? = nil,
        leanMassKg: Double? = nil,
        systolicBp: Int? = nil,
        diastolicBp: Int? = nil,
        hrZoneMinutes: [Int] = [0, 0, 0, 0, 0],
        hrZone0Minutes: Int? = nil,
        distanceKm: Double? = nil,
        elevationM: Double? = nil,
        avgPowerW: Double? = nil,
        avgCadenceRpm: Double? = nil,
        stressSeries24h: [Double] = [],
        energySeries24h: [Double] = [],
        stressSamples5m: [TimedBiometricPoint] = [],
        energySamples5m: [TimedBiometricPoint] = [],
        strengthMinutes: Int = 0,
        workouts: [EffortEventItem] = [],
        hrvSampleCount: Int? = nil,
        detectedNapMinutes: Int? = nil,
        detectedNapSpans: [SleepStageBlock]? = nil,
        sleepPerformancePct: Int? = nil,
        dualSensorFusionLabel: String? = nil,
        sleepSourceLabel: String? = nil,
        stressSourceLabel: String? = nil,
        hrvSourceDeviceLabel: String? = nil,
        watchBaselineHrvMs: Double? = nil,
        watchBaselineHrvLabel: String? = nil,
        watchBaselineHrvSampleCount: Int? = nil,
        watchBaselineRhrBpm: Double? = nil,
        dualSensorConcordanceLabel: String? = nil,
        whoopNightCoveragePct: Int? = nil,
        confidenceTierRaw: String? = nil,
        baevskySiMean: Double? = nil,
        overnightLfHfRatio: Double? = nil,
        parasympatheticSaturationFlag: Bool? = nil,
        daytimeHrP10Bpm: Double? = nil,
        napSessions: [NapSessionRecord]? = nil,
        fusionProvenance: DayFusionProvenance? = nil,
        physiologyCalibrationVersion: Int? = nil,
        morningLock: MorningBiometricLock? = nil,
        hrvAuditEvents: [HrvAuditEvent]? = nil
    ) {
        self.dateIso = dateIso
        self.liveHrBpm = liveHrBpm
        self.restingHrBpm = restingHrBpm
        self.hrvMs = hrvMs
        self.hrvMethodLabel = hrvMethodLabel
        self.syncDiagnosticLine = syncDiagnosticLine
        self.respRateRpm = respRateRpm
        self.wristTempDeltaC = wristTempDeltaC
        self.wristTempAbsoluteC = wristTempAbsoluteC
        self.spo2Percent = spo2Percent
        self.asleepMinutes = asleepMinutes
        self.inBedMinutes = inBedMinutes
        self.deepMinutes = deepMinutes
        self.remMinutes = remMinutes
        self.coreMinutes = coreMinutes
        self.awakeMinutes = awakeMinutes
        self.sleepPct = sleepPct
        self.sleepDebtMinutes = sleepDebtMinutes
        self.sleepNeedMinutes = sleepNeedMinutes
        self.sleepSession = sleepSession
        self.strain21 = strain21
        self.strainPct = strainPct
        self.recoveryPct = recoveryPct
        self.stressScore = stressScore
        self.energyBankPercent = energyBankPercent
        self.stepsCount = stepsCount
        self.vo2MaxMlKgMin = vo2MaxMlKgMin
        self.hrRecoveryBpm = hrRecoveryBpm
        self.glucoseMgDl = glucoseMgDl
        self.activeKcal = activeKcal
        self.daylightMinutes = daylightMinutes
        self.sleepNoiseOver50Db = sleepNoiseOver50Db
        self.bodyWeightKg = bodyWeightKg
        self.bodyFatPct = bodyFatPct
        self.leanMassKg = leanMassKg
        self.systolicBp = systolicBp
        self.diastolicBp = diastolicBp
        self.hrZoneMinutes = hrZoneMinutes
        self.hrZone0Minutes = hrZone0Minutes
        self.distanceKm = distanceKm
        self.elevationM = elevationM
        self.avgPowerW = avgPowerW
        self.avgCadenceRpm = avgCadenceRpm
        self.stressSeries24h = stressSeries24h
        self.energySeries24h = energySeries24h
        self.stressSamples5m = stressSamples5m
        self.energySamples5m = energySamples5m
        self.strengthMinutes = strengthMinutes
        self.workouts = workouts
        self.hrvSampleCount = hrvSampleCount
        self.detectedNapMinutes = detectedNapMinutes
        self.detectedNapSpans = detectedNapSpans
        self.sleepPerformancePct = sleepPerformancePct
        self.dualSensorFusionLabel = dualSensorFusionLabel
        self.sleepSourceLabel = sleepSourceLabel
        self.stressSourceLabel = stressSourceLabel
        self.hrvSourceDeviceLabel = hrvSourceDeviceLabel
        self.watchBaselineHrvMs = watchBaselineHrvMs
        self.watchBaselineHrvLabel = watchBaselineHrvLabel
        self.watchBaselineHrvSampleCount = watchBaselineHrvSampleCount
        self.watchBaselineRhrBpm = watchBaselineRhrBpm
        self.dualSensorConcordanceLabel = dualSensorConcordanceLabel
        self.whoopNightCoveragePct = whoopNightCoveragePct
        self.confidenceTierRaw = confidenceTierRaw
        self.baevskySiMean = baevskySiMean
        self.overnightLfHfRatio = overnightLfHfRatio
        self.parasympatheticSaturationFlag = parasympatheticSaturationFlag
        self.daytimeHrP10Bpm = daytimeHrP10Bpm
        self.napSessions = napSessions
        self.fusionProvenance = fusionProvenance
        self.physiologyCalibrationVersion = physiologyCalibrationVersion
        self.morningLock = morningLock
        self.hrvAuditEvents = hrvAuditEvents
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dateIso = try c.decode(String.self, forKey: .dateIso)
        liveHrBpm = try c.decodeIfPresent(Int.self, forKey: .liveHrBpm)
        restingHrBpm = try c.decodeIfPresent(Double.self, forKey: .restingHrBpm)
        hrvMs = try c.decodeIfPresent(Double.self, forKey: .hrvMs)
        hrvMethodLabel = try c.decodeIfPresent(String.self, forKey: .hrvMethodLabel)
        syncDiagnosticLine = try c.decodeIfPresent(String.self, forKey: .syncDiagnosticLine)
        respRateRpm = try c.decodeIfPresent(Double.self, forKey: .respRateRpm)
        wristTempDeltaC = try c.decodeIfPresent(Double.self, forKey: .wristTempDeltaC)
        wristTempAbsoluteC = try c.decodeIfPresent(Double.self, forKey: .wristTempAbsoluteC)
        spo2Percent = try c.decodeIfPresent(Double.self, forKey: .spo2Percent)
        asleepMinutes = try c.decodeIfPresent(Int.self, forKey: .asleepMinutes)
        inBedMinutes = try c.decodeIfPresent(Int.self, forKey: .inBedMinutes)
        deepMinutes = try c.decodeIfPresent(Int.self, forKey: .deepMinutes)
        remMinutes = try c.decodeIfPresent(Int.self, forKey: .remMinutes)
        coreMinutes = try c.decodeIfPresent(Int.self, forKey: .coreMinutes)
        awakeMinutes = try c.decodeIfPresent(Int.self, forKey: .awakeMinutes)
        sleepPct = try c.decodeIfPresent(Int.self, forKey: .sleepPct)
        sleepDebtMinutes = try c.decodeIfPresent(Int.self, forKey: .sleepDebtMinutes)
        sleepNeedMinutes = try c.decodeIfPresent(Int.self, forKey: .sleepNeedMinutes)
        sleepSession = try c.decodeIfPresent(SleepSessionDetail.self, forKey: .sleepSession)
        strain21 = try c.decodeIfPresent(Double.self, forKey: .strain21)
        strainPct = try c.decodeIfPresent(Int.self, forKey: .strainPct)
        recoveryPct = try c.decodeIfPresent(Int.self, forKey: .recoveryPct)
        stressScore = try c.decodeIfPresent(Int.self, forKey: .stressScore)
        energyBankPercent = try c.decodeIfPresent(Int.self, forKey: .energyBankPercent)
        stepsCount = try c.decodeIfPresent(Int.self, forKey: .stepsCount)
        vo2MaxMlKgMin = try c.decodeIfPresent(Double.self, forKey: .vo2MaxMlKgMin)
        hrRecoveryBpm = try c.decodeIfPresent(Double.self, forKey: .hrRecoveryBpm)
        glucoseMgDl = try c.decodeIfPresent(Int.self, forKey: .glucoseMgDl)
        activeKcal = try c.decodeIfPresent(Int.self, forKey: .activeKcal)
        basalKcal = try c.decodeIfPresent(Int.self, forKey: .basalKcal)
        daylightMinutes = try c.decodeIfPresent(Int.self, forKey: .daylightMinutes)
        sleepNoiseOver50Db = try c.decodeIfPresent(Bool.self, forKey: .sleepNoiseOver50Db)
        bodyWeightKg = try c.decodeIfPresent(Double.self, forKey: .bodyWeightKg)
        bodyFatPct = try c.decodeIfPresent(Double.self, forKey: .bodyFatPct)
        leanMassKg = try c.decodeIfPresent(Double.self, forKey: .leanMassKg)
        systolicBp = try c.decodeIfPresent(Int.self, forKey: .systolicBp)
        diastolicBp = try c.decodeIfPresent(Int.self, forKey: .diastolicBp)
        hrZoneMinutes = try c.decodeIfPresent([Int].self, forKey: .hrZoneMinutes) ?? [0, 0, 0, 0, 0]
        hrZone0Minutes = try c.decodeIfPresent(Int.self, forKey: .hrZone0Minutes)
        distanceKm = try c.decodeIfPresent(Double.self, forKey: .distanceKm)
        elevationM = try c.decodeIfPresent(Double.self, forKey: .elevationM)
        avgPowerW = try c.decodeIfPresent(Double.self, forKey: .avgPowerW)
        avgCadenceRpm = try c.decodeIfPresent(Double.self, forKey: .avgCadenceRpm)
        stressSeries24h = try c.decodeIfPresent([Double].self, forKey: .stressSeries24h) ?? []
        energySeries24h = try c.decodeIfPresent([Double].self, forKey: .energySeries24h) ?? []
        stressSamples5m = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .stressSamples5m) ?? []
        energySamples5m = try c.decodeIfPresent([TimedBiometricPoint].self, forKey: .energySamples5m) ?? []
        strengthMinutes = try c.decodeIfPresent(Int.self, forKey: .strengthMinutes) ?? 0
        workouts = try c.decodeIfPresent([EffortEventItem].self, forKey: .workouts) ?? []
        hrvSampleCount = try c.decodeIfPresent(Int.self, forKey: .hrvSampleCount)
        detectedNapMinutes = try c.decodeIfPresent(Int.self, forKey: .detectedNapMinutes)
        detectedNapSpans = try c.decodeIfPresent([SleepStageBlock].self, forKey: .detectedNapSpans)
        sleepPerformancePct = try c.decodeIfPresent(Int.self, forKey: .sleepPerformancePct)
        dualSensorFusionLabel = try c.decodeIfPresent(String.self, forKey: .dualSensorFusionLabel)
        sleepSourceLabel = try c.decodeIfPresent(String.self, forKey: .sleepSourceLabel)
        stressSourceLabel = try c.decodeIfPresent(String.self, forKey: .stressSourceLabel)
        hrvSourceDeviceLabel = try c.decodeIfPresent(String.self, forKey: .hrvSourceDeviceLabel)
        watchBaselineHrvMs = try c.decodeIfPresent(Double.self, forKey: .watchBaselineHrvMs)
        watchBaselineHrvLabel = try c.decodeIfPresent(String.self, forKey: .watchBaselineHrvLabel)
        watchBaselineHrvSampleCount = try c.decodeIfPresent(Int.self, forKey: .watchBaselineHrvSampleCount)
        watchBaselineRhrBpm = try c.decodeIfPresent(Double.self, forKey: .watchBaselineRhrBpm)
        dualSensorConcordanceLabel = try c.decodeIfPresent(String.self, forKey: .dualSensorConcordanceLabel)
        whoopNightCoveragePct = try c.decodeIfPresent(Int.self, forKey: .whoopNightCoveragePct)
        confidenceTierRaw = try c.decodeIfPresent(String.self, forKey: .confidenceTierRaw)
        baevskySiMean = try c.decodeIfPresent(Double.self, forKey: .baevskySiMean)
        overnightLfHfRatio = try c.decodeIfPresent(Double.self, forKey: .overnightLfHfRatio)
        parasympatheticSaturationFlag = try c.decodeIfPresent(Bool.self, forKey: .parasympatheticSaturationFlag)
        daytimeHrP10Bpm = try c.decodeIfPresent(Double.self, forKey: .daytimeHrP10Bpm)
        napSessions = try c.decodeIfPresent([NapSessionRecord].self, forKey: .napSessions)
        fusionProvenance = try c.decodeIfPresent(DayFusionProvenance.self, forKey: .fusionProvenance)
        physiologyCalibrationVersion = try c.decodeIfPresent(Int.self, forKey: .physiologyCalibrationVersion)
        morningLock = try c.decodeIfPresent(MorningBiometricLock.self, forKey: .morningLock)
        hrvAuditEvents = try c.decodeIfPresent([HrvAuditEvent].self, forKey: .hrvAuditEvents)
    }
}

// MARK: - Dual-Sensor Fusion (WHOOP 4.0 / 5.0 Direct BLE + Apple Watch HealthKit)

enum DualSensorFusionMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case autoBestOfBoth = "autoBestOfBoth"
    case whoopPrimary = "whoopPrimary"
    case appleWatchPrimary = "appleWatchPrimary"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .autoBestOfBoth: return "Automática"
        case .whoopPrimary: return "WHOOP"
        case .appleWatchPrimary: return "Watch"
        }
    }

    var shortBadge: String {
        switch self {
        case .autoBestOfBoth: return "Lo mejor de ambos"
        case .whoopPrimary: return "Prioridad pulsera"
        case .appleWatchPrimary: return "Prioridad reloj"
        }
    }

    var explanation: String {
        switch self {
        case .autoBestOfBoth:
            return "Fusión dual blindada: Apple Watch aporta fases y duración del sueño, GPS, VO₂ máx., temperatura absoluta, SpO₂ y pasos; WHOOP bloquea VFC RMSSD latido a latido, FCR nocturna continua, cobertura 24/7 y entrenos o noches sin reloj (nunca cae al Watch si dormiste con WHOOP)."
        case .whoopPrimary:
            return "Estabilidad total WHOOP: Sueño, VFC, FCR nocturna, Recuperación y Estrés 24/7 pertenecen 100% a WHOOP siempre que la lleves puesta (0 cambios al abrir Apple Salud); Apple Watch suma SpO₂, temperatura absoluta, rutas GPS, VO₂ máx. y pasos."
        case .appleWatchPrimary:
            return "Apple Watch lidera todas las métricas principales; WHOOP 4.0 actúa como respaldo automático en noches o entrenos sin reloj y rellena los huecos de FC mientras cargas el Watch."
        }
    }
}

/// Compact 5-minute aggregated WHOOP BLE telemetry bin persisted per day so cross-device fusion with
/// Apple Watch / HealthKit is completely order-independent and non-destructive across re-syncs.
/// Carries a compact 5-bpm 1 Hz duration histogram (`hrBpm5HistogramSec`) and active 1-min HR points
/// (`minuteHrValues`) so HIIT intervals, Karvonen Z4/Z5 seconds, and Watch dropout healing keep full fidelity!
struct WhoopBleFiveMinBin: Codable, Equatable, Hashable {
    var minuteOfDay: Int       // 0, 5, 10, ..., 1435
    var epochSec: Int64        // Unix timestamp of bin start
    var avgHrBpm: Double       // Weighted mean HR in this 5-min bin
    var minHrBpm: Double
    var maxHrBpm: Double
    var hrSampleCount: Int
    var rmssdMs: Double? = nil // Kubios-filtered beat-to-beat RMSSD (ms) from R-R intervals
    var rrBeatCount: Int = 0
    var rsaRespRpm: Double? = nil // Beat-to-beat RSA respiratory rate (rpm) when clean nocturnal signal
    var motionDeltaG: Double? = nil // Mean consecutive 1 Hz gravity L2 delta (g) for wrist stillness
    var stepDelta: Int? = nil
    var skinTempRawMedian: Int? = nil // WHOOP 4.0 raw ADC (550...2040) or WHOOP 5 centidegree raw
    /// Exact weighted HR sum for additive chunk-boundary merges (backward-compatible).
    var hrSumBpm: Double? = nil
    /// True once banked historical offload populated this bin (authoritative over sparse live BLE samples).
    var isHistoricalAuthoritative: Bool? = nil
    /// Profile-independent 5-bpm bucket histogram (`(bpm/5)*5 -> seconds`) for exact 1 Hz Karvonen Z0..Z5 zones!
    var hrBpm5HistogramSec: [Int: Int]? = nil
    /// Active 1-minute mean HR (`offset 0...4 -> bpm`) for Watch partial dropout gap-healing & HIIT curves.
    var minuteHrValues: [Int: Double]? = nil
    /// Precision Phase 1–2 frequency-domain & autonomic stress fields (optional, backward-compatible).
    var hfPowerMs2: Double? = nil
    var lfHfRatio: Double? = nil
    var baevskySi: Double? = nil
    var dynAccelG: Double? = nil
    var rrOverCountRejected: Bool? = nil
    /// Exact Unix second span covered by `rmssdMs`/`rrBeatCount` inside this 5-min bin for idempotent chunk merging.
    var rrSpanStartSec: Int? = nil
    var rrSpanEndSec: Int? = nil
    /// WHOOP 4.0 v24 optical wear & environmental fields (optional, backward-compatible):
    /// `offWristSec` = seconds flagged off-wrist (`skin_contact == 0` or `WRIST_OFF -> WRIST_ON`),
    /// `meanSignalQuality` = mean optical PPG `signal_quality@82` ADC score,
    /// `ambientLightMedian`/`ambientLightMax` = median & peak bedroom/daytime `ambient@74` ADC reading.
    var offWristSec: Int? = nil
    var meanSignalQuality: Int? = nil
    var ambientLightMedian: Int? = nil
    var ambientLightMax: Int? = nil
    /// WHOOP 5/MG v18 `sleep_state@81` seconds classified as asleep (`state == 2`) + `activity_class@63` (0=still, 1=walk, 2=run).
    var bandAsleepSec: Int? = nil
    var dominantActivityClass: Int? = nil

    enum CodingKeys: String, CodingKey {
        case minuteOfDay, epochSec, avgHrBpm, minHrBpm, maxHrBpm, hrSampleCount
        case rmssdMs, rrBeatCount, rsaRespRpm, motionDeltaG, stepDelta, skinTempRawMedian
        case hrSumBpm, isHistoricalAuthoritative, hrBpm5HistogramSec, minuteHrValues
        case hfPowerMs2, lfHfRatio, baevskySi, dynAccelG, rrOverCountRejected
        case rrSpanStartSec, rrSpanEndSec
        case offWristSec, meanSignalQuality, ambientLightMedian, ambientLightMax
        case bandAsleepSec, dominantActivityClass
    }

    init(
        minuteOfDay: Int,
        epochSec: Int64,
        avgHrBpm: Double,
        minHrBpm: Double,
        maxHrBpm: Double,
        hrSampleCount: Int,
        rmssdMs: Double? = nil,
        rrBeatCount: Int = 0,
        rsaRespRpm: Double? = nil,
        motionDeltaG: Double? = nil,
        stepDelta: Int? = nil,
        skinTempRawMedian: Int? = nil,
        hrSumBpm: Double? = nil,
        isHistoricalAuthoritative: Bool? = nil,
        hrBpm5HistogramSec: [Int: Int]? = nil,
        minuteHrValues: [Int: Double]? = nil,
        hfPowerMs2: Double? = nil,
        lfHfRatio: Double? = nil,
        baevskySi: Double? = nil,
        dynAccelG: Double? = nil,
        rrOverCountRejected: Bool? = nil,
        rrSpanStartSec: Int? = nil,
        rrSpanEndSec: Int? = nil,
        offWristSec: Int? = nil,
        meanSignalQuality: Int? = nil,
        ambientLightMedian: Int? = nil,
        ambientLightMax: Int? = nil,
        bandAsleepSec: Int? = nil,
        dominantActivityClass: Int? = nil
    ) {
        self.minuteOfDay = minuteOfDay
        self.epochSec = epochSec
        self.avgHrBpm = avgHrBpm
        self.minHrBpm = minHrBpm
        self.maxHrBpm = maxHrBpm
        self.hrSampleCount = hrSampleCount
        self.rmssdMs = rmssdMs
        self.rrBeatCount = rrBeatCount
        self.rsaRespRpm = rsaRespRpm
        self.motionDeltaG = motionDeltaG
        self.stepDelta = stepDelta
        self.skinTempRawMedian = skinTempRawMedian
        self.hrSumBpm = hrSumBpm
        self.isHistoricalAuthoritative = isHistoricalAuthoritative
        self.hrBpm5HistogramSec = hrBpm5HistogramSec
        self.minuteHrValues = minuteHrValues
        self.hfPowerMs2 = hfPowerMs2
        self.lfHfRatio = lfHfRatio
        self.baevskySi = baevskySi
        self.dynAccelG = dynAccelG
        self.rrOverCountRejected = rrOverCountRejected
        self.rrSpanStartSec = rrSpanStartSec
        self.rrSpanEndSec = rrSpanEndSec
        self.offWristSec = offWristSec
        self.meanSignalQuality = meanSignalQuality
        self.ambientLightMedian = ambientLightMedian
        self.ambientLightMax = ambientLightMax
        self.bandAsleepSec = bandAsleepSec
        self.dominantActivityClass = dominantActivityClass
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        minuteOfDay = try c.decode(Int.self, forKey: .minuteOfDay)
        epochSec = try c.decode(Int64.self, forKey: .epochSec)
        avgHrBpm = try c.decode(Double.self, forKey: .avgHrBpm)
        minHrBpm = try c.decode(Double.self, forKey: .minHrBpm)
        maxHrBpm = try c.decode(Double.self, forKey: .maxHrBpm)
        hrSampleCount = try c.decode(Int.self, forKey: .hrSampleCount)
        rmssdMs = try c.decodeIfPresent(Double.self, forKey: .rmssdMs)
        rrBeatCount = try c.decodeIfPresent(Int.self, forKey: .rrBeatCount) ?? 0
        rsaRespRpm = try c.decodeIfPresent(Double.self, forKey: .rsaRespRpm)
        motionDeltaG = try c.decodeIfPresent(Double.self, forKey: .motionDeltaG)
        stepDelta = try c.decodeIfPresent(Int.self, forKey: .stepDelta)
        skinTempRawMedian = try c.decodeIfPresent(Int.self, forKey: .skinTempRawMedian)
        hrSumBpm = try c.decodeIfPresent(Double.self, forKey: .hrSumBpm)
        isHistoricalAuthoritative = try c.decodeIfPresent(Bool.self, forKey: .isHistoricalAuthoritative)
        hrBpm5HistogramSec = try c.decodeIfPresent([Int: Int].self, forKey: .hrBpm5HistogramSec)
        minuteHrValues = try c.decodeIfPresent([Int: Double].self, forKey: .minuteHrValues)
        hfPowerMs2 = try c.decodeIfPresent(Double.self, forKey: .hfPowerMs2)
        lfHfRatio = try c.decodeIfPresent(Double.self, forKey: .lfHfRatio)
        baevskySi = try c.decodeIfPresent(Double.self, forKey: .baevskySi)
        dynAccelG = try c.decodeIfPresent(Double.self, forKey: .dynAccelG)
        rrOverCountRejected = try c.decodeIfPresent(Bool.self, forKey: .rrOverCountRejected)
        rrSpanStartSec = try c.decodeIfPresent(Int.self, forKey: .rrSpanStartSec)
        rrSpanEndSec = try c.decodeIfPresent(Int.self, forKey: .rrSpanEndSec)
        offWristSec = try c.decodeIfPresent(Int.self, forKey: .offWristSec)
        meanSignalQuality = try c.decodeIfPresent(Int.self, forKey: .meanSignalQuality)
        ambientLightMedian = try c.decodeIfPresent(Int.self, forKey: .ambientLightMedian)
        ambientLightMax = try c.decodeIfPresent(Int.self, forKey: .ambientLightMax)
        bandAsleepSec = try c.decodeIfPresent(Int.self, forKey: .bandAsleepSec)
        dominantActivityClass = try c.decodeIfPresent(Int.self, forKey: .dominantActivityClass)
    }
}

/// User placement preference for WHOOP 4.0 (automatically updated when `cmd 84` reports WRIST or BICEP in `.auto` mode).
enum WhoopWearPlacementMode: String, CaseIterable, Identifiable, Codable, Equatable, Sendable {
    case auto = "auto"
    case wrist = "wrist"
    case bicep = "bicep"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto (cmd 84)"
        case .wrist: return "Muñeca"
        case .bicep: return "Bíceps"
        }
    }
}

/// Effective physical wear placement driving sleep-stillness thresholds & VBT lever-arm scaling.
enum WhoopEffectivePlacement: String, Codable, Equatable, Sendable {
    case wrist = "wrist"
    case bicep = "bicep"

    var spanishLabel: String {
        self == .bicep ? "Bíceps" : "Muñeca"
    }

    /// Upper-arm bicep sleeve produces smaller stillness deltas than wrist during hand gestures.
    var sleepStillnessMotionThresholdG: Double {
        self == .bicep ? 0.020 : 0.025
    }

    /// Keep 1.0x unscaled velocity until geometry-calibrated upper-arm scaling per exercise exists.
    var vbtVelocityScale: Double {
        1.0
    }
}

/// Compact 30-second nocturnal WHOOP epoch captured during historical offloads (local hours 20:00–13:00)
/// for PSG-calibrated 4-stage sleep classification (`WhoopSleepStagerV2`):
/// - `(hrSum, hrSqSum, hrCount)` provides exact O(1) prefix-sum population HR std across 5-min & 11-min windows.
/// - `(jerkMedianG, jerkMaxG, jerkCount, jerkAboveBins)` provides night-relative quiescent jerk floor & `moveFrac`.
/// - `rsaRespReg` stores RSA spectral peakedness (`0.15–0.40 Hz`) from beat-to-beat R-R intervals.
struct WhoopBleSleepEpoch30s: Codable, Equatable, Hashable, Sendable {
    var epochSec: Int64
    var hrSum: Double
    var hrSqSum: Double
    var hrCount: Int
    var jerkMedianG: Double
    var jerkMaxG: Double
    var jerkCount: Int
    /// Counts of per-second jerks exceeding `[0.010, 0.020, 0.035, 0.060, 0.100, 0.180]` g.
    /// Omitted (`nil`) on motionless epochs (~85% of sleep) to keep persisted cache compact.
    var jerkAboveBins: [Int]? = nil
    /// RSA spectral peakedness (`peak / sum` in `0.15–0.40 Hz`) over `[e-90, e+120)` R-R beats.
    var rsaRespReg: Double? = nil

    var meanHrBpm: Double? {
        guard hrCount > 0 else { return nil }
        return hrSum / Double(hrCount)
    }
}

/// Durable per-day WHOOP BLE sensor cache stored alongside `realHistory` in its own partitioned JSON file.
struct WhoopBleDailySensorCache: Codable, Equatable {
    var dateIso: String
    var deviceFamilyRaw: String // "whoop4" or "whoop5"
    var binsByMinute: [Int: WhoopBleFiveMinBin]
    var lastUpdatedEpoch: Int64
    /// Optional 30-second nocturnal epochs for PSG-calibrated standalone WHOOP sleep staging (`WhoopSleepStagerV2`).
    /// Pruned automatically beyond 21 days to keep storage tiny; `nil` on legacy caches (falls back cleanly to 5-min PSG stager).
    var sleepEpochs30s: [WhoopBleSleepEpoch30s]? = nil

    var sortedBins: [WhoopBleFiveMinBin] {
        binsByMinute.keys.sorted().compactMap { binsByMinute[$0] }
    }

    var totalHrSamples: Int {
        binsByMinute.values.reduce(0) { $0 + $1.hrSampleCount }
    }

    var totalRrBeats: Int {
        binsByMinute.values.reduce(0) { $0 + $1.rrBeatCount }
    }

    var hrCoverageMinutes: Int {
        binsByMinute.count * 5
    }

    var displayDeviceLabel: String {
        deviceFamilyRaw == "whoop5" ? "WHOOP 5.0" : "WHOOP 4.0"
    }
}

struct ExportImportStatus: Equatable {
    var isImporting: Bool = false
    var importedDaysCount: Int = 0
    var importedWorkoutsCount: Int = 0
    var dateRangeLabel: String = ""
    var summaryMessage: String? = nil
    var errorMessage: String? = nil
}

struct DataAvailabilitySnapshot: Equatable {
    var hasRecoveryData: Bool = false
    var hasStrainData: Bool = false
    var hasSleepData: Bool = false
    var hasHrvData: Bool = false
    var hasRestingHrData: Bool = false
    var hasRespData: Bool = false
    var hasSpo2Data: Bool = false
    var hasTempData: Bool = false
    var hasStressData: Bool = false
    var hasEnergyData: Bool = false
    var hasWorkoutData: Bool = false

    var hasAnyRecordedData: Bool {
        hasRecoveryData || hasStrainData || hasSleepData || hasHrvData ||
            hasRestingHrData || hasRespData || hasSpo2Data || hasTempData ||
            hasStressData || hasEnergyData || hasWorkoutData
    }

    var missingCategoryNames: [String] {
        var list: [String] = []
        if !hasRecoveryData { list.append("Recuperación") }
        if !hasStrainData { list.append("Esfuerzo") }
        if !hasSleepData { list.append("Sueño") }
        if !hasHrvData { list.append("VFC") }
        if !hasRestingHrData { list.append("FC en reposo") }
        if !hasRespData { list.append("Frecuencia respiratoria") }
        if !hasSpo2Data { list.append("SpO₂") }
        if !hasTempData { list.append("Temperatura muñeca") }
        if !hasStressData { list.append("Estrés") }
        if !hasEnergyData { list.append("Reservas de energía") }
        return list
    }
}

enum CardioMetricRoute: String, CaseIterable, Identifiable {
    case activitiesDuration = "Duración de actividades"
    case activitiesEnergy = "Energía en actividades"
    case vo2Max = "VO₂ máx."
    case hrRecovery = "Recuperación de frecuencia cardíaca"
    case cardioFocus = "Foco cardiovascular"
    case hrZones = "Zonas de frecuencia cardíaca"
    case strengthSets = "Total series"
    case strengthVolume = "Volumen total"
    case muscleGroups = "Grupos musculares"

    var id: String { rawValue }
}

enum TrainingLoadTab: String, CaseIterable, Identifiable {
    case cardio = "Cardiovascular"
    case muscular = "Muscular"

    var id: String { rawValue }
}

// MARK: - Fitness Training Load, Anatomical Muscle Freshness & Routines Models

enum TrainingLoadState: String, CaseIterable, Codable, Identifiable {
    case calibrating = "Calibrando"
    case detraining = "Desentrenamiento"
    case peaking = "Pico de forma"
    case maintaining = "Manteniéndose"
    case productive = "Productivo"
    case fatigued = "Fatigado"
    case overtraining = "Entrenamiento excesivo"

    var id: String { rawValue }

    static var cardioOrder: [TrainingLoadState] {
        [.calibrating, .detraining, .peaking, .maintaining, .productive, .fatigued, .overtraining]
    }

    static var muscularOrder: [TrainingLoadState] {
        [.calibrating, .detraining, .peaking, .maintaining, .productive, .overtraining]
    }

    var accentColor: Color {
        switch self {
        case .calibrating: return BevelColors.textSecondary
        case .detraining: return BevelColors.skyBlue
        case .peaking: return BevelColors.bioTeal
        case .maintaining: return BevelColors.greenPrimary
        case .productive: return BevelColors.emeraldEnd
        case .fatigued: return BevelColors.amberStart
        case .overtraining: return BevelColors.coralHigh
        }
    }
}

struct TrainingLoadDayPoint: Identifiable, Equatable {
    var id: String { dateIso }
    let dateIso: String
    let shortDateLabel: String
    let load: Double
    let optLow: Double
    let optHigh: Double
    let state: TrainingLoadState
}

struct TrainingLoadBreakdownRow: Identifiable, Equatable {
    var id: String { state.rawValue }
    let state: TrainingLoadState
    let days: Int
    let percent: Int
}

struct TrainingLoadAnalysis: Equatable {
    let tab: TrainingLoadTab
    let currentLoad: Int
    let currentState: TrainingLoadState
    let optimalLow: Int
    let optimalHigh: Int
    let gaugeMax: Int
    let points: [TrainingLoadDayPoint]
    let breakdown: [TrainingLoadBreakdownRow]
    let hasAnyData: Bool
    var chronicLoad: Double? = nil
}

struct StandardizedBandEvaluation: Equatable {
    let labels: [String]
    let activeSegmentIndex: Int
    let categoryTitle: String
    let pointerFraction: Double
    let cohortSubtitle: String
    let activeColor: Color
}

struct MetricTrendPeriodRow: Identifiable, Equatable {
    let id: Int // periodDays: 3, 7, 14, 30, 90
    let periodDays: Int
    let delta: Double?
    let sparklinePoints: [Double]

    var label: String { "\(periodDays) día(s)" }
}

enum MuscleGroupKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case abdominales = "Abdominales"
    case pantorrillas = "Pantorrillas"
    case flexoresCadera = "Flexores de cadera"
    case gluteos = "Glúteos"
    case cuadriceps = "Cuádriceps"
    case isquiotibiales = "Isquiotibiales"
    case hombros = "Hombros"
    case triceps = "Tríceps"
    case pectorales = "Pectorales"
    case dorsales = "Dorsales"
    case abductores = "Abductores"
    case aductores = "Aductores"
    case antebrazo = "Antebrazo"
    case biceps = "Bíceps"
    case cuello = "Cuello"
    case lumbares = "Lumbares"
    case manguitoRotador = "Manguito rotador"
    case oblicuos = "Oblicuos"
    case espaldaAlta = "Parte superior de la espalda"
    case trapecio = "Trapecio"

    var id: String { rawValue }

    var isFrontDominant: Bool {
        switch self {
        case .pectorales, .hombros, .biceps, .antebrazo, .abdominales, .oblicuos,
             .flexoresCadera, .cuadriceps, .aductores, .abductores, .cuello:
            return true
        case .trapecio, .espaldaAlta, .manguitoRotador, .dorsales, .triceps,
             .lumbares, .gluteos, .isquiotibiales, .pantorrillas:
            return false
        }
    }
}

enum MuscleFreshnessState: String, CaseIterable, Codable, Identifiable {
    case recovered = "Recuperado"
    case fatigued = "Fatigado"
    case exhausted = "Agotado"
    case calibrating = "Calibrando"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .recovered: return BevelColors.greenPrimary
        case .fatigued: return BevelColors.amberStart
        case .exhausted: return BevelColors.coralHigh
        case .calibrating: return BevelColors.textMuted
        }
    }
}

struct MuscleGroupSnapshot: Identifiable, Equatable {
    var id: String { muscle.rawValue }
    let muscle: MuscleGroupKind
    let freshnessPct: Int
    let state: MuscleFreshnessState
    let recentSets: Int
    let recentVolumeKg: Double
    let loadScore: Int

    var filledBars: Int {
        if state == .calibrating { return 5 }
        return min(max(Int((Double(freshnessPct) / 20.0).rounded()), 1), 5)
    }
}

struct WorkoutRoutineExercise: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var name: String
    var targetSets: Int
    var targetReps: Int
    var defaultWeightKg: Double
    var primaryMuscles: [MuscleGroupKind]
    var secondaryMuscles: [MuscleGroupKind]
    /// Exact AI-scanned biomechanical muscle activation breakdown summing to 100% (optional for legacy routines).
    var muscleBreakdown: [MuscleShareEntry]? = nil
    /// `.reps` (default) or `.time` for isometrics / carries (plancha, cuelgue, granjero).
    var trackingMode: ExerciseTrackingMode? = nil
    /// Target duration in seconds when `trackingMode == .time`.
    var targetDurationSeconds: Int? = nil
    /// True when the movement is performed unilaterally (1 arm / 1 leg at a time).
    var isUnilateral: Bool? = nil
    /// Short biomechanical rationale returned by the AI scanner.
    var aiExplanation: String? = nil
    /// True when broken down by live AI (on-device Apple Intelligence or Gemini in TestFlight).
    var scannedByAI: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, targetSets, targetReps, defaultWeightKg, primaryMuscles, secondaryMuscles
        case muscleBreakdown, trackingMode, targetDurationSeconds, isUnilateral, aiExplanation, scannedByAI
    }

    init(
        id: String,
        name: String,
        targetSets: Int,
        targetReps: Int,
        defaultWeightKg: Double,
        primaryMuscles: [MuscleGroupKind],
        secondaryMuscles: [MuscleGroupKind],
        muscleBreakdown: [MuscleShareEntry]? = nil,
        trackingMode: ExerciseTrackingMode? = nil,
        targetDurationSeconds: Int? = nil,
        isUnilateral: Bool? = nil,
        aiExplanation: String? = nil,
        scannedByAI: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.targetSets = targetSets
        self.targetReps = targetReps
        self.defaultWeightKg = defaultWeightKg
        self.primaryMuscles = primaryMuscles
        self.secondaryMuscles = secondaryMuscles
        self.muscleBreakdown = muscleBreakdown
        self.trackingMode = trackingMode
        self.targetDurationSeconds = targetDurationSeconds
        self.isUnilateral = isUnilateral
        self.aiExplanation = aiExplanation
        self.scannedByAI = scannedByAI
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        targetSets = try c.decodeIfPresent(Int.self, forKey: .targetSets) ?? 3
        targetReps = try c.decodeIfPresent(Int.self, forKey: .targetReps) ?? 10
        defaultWeightKg = try c.decodeIfPresent(Double.self, forKey: .defaultWeightKg) ?? 0
        primaryMuscles = try c.decodeIfPresent([MuscleGroupKind].self, forKey: .primaryMuscles) ?? []
        secondaryMuscles = try c.decodeIfPresent([MuscleGroupKind].self, forKey: .secondaryMuscles) ?? []
        muscleBreakdown = try c.decodeIfPresent([MuscleShareEntry].self, forKey: .muscleBreakdown)
        trackingMode = try c.decodeIfPresent(ExerciseTrackingMode.self, forKey: .trackingMode)
        targetDurationSeconds = try c.decodeIfPresent(Int.self, forKey: .targetDurationSeconds)
        isUnilateral = try c.decodeIfPresent(Bool.self, forKey: .isUnilateral)
        aiExplanation = try c.decodeIfPresent(String.self, forKey: .aiExplanation)
        scannedByAI = try c.decodeIfPresent(Bool.self, forKey: .scannedByAI)
    }

    var effectiveTrackingMode: ExerciseTrackingMode {
        trackingMode ?? .reps
    }

    /// Returns the exact 100%-normalized muscle breakdown (preferring AI-scanned shares, falling back cleanly
    /// to `primaryMuscles` + `secondaryMuscles` or deterministic biomechanics).
    var effectiveMuscleBreakdown: [MuscleShareEntry] {
        if let explicit = muscleBreakdown, !explicit.isEmpty {
            return GeminiCoachService.normalizeMuscleShares(explicit)
        }
        var built: [MuscleShareEntry] = []
        let primSet = Set(primaryMuscles)
        let cleanSec = secondaryMuscles.filter { !primSet.contains($0) }
        if !primaryMuscles.isEmpty {
            let pool = cleanSec.isEmpty ? 100 : 70
            let per = max(1, pool / primaryMuscles.count)
            built.append(contentsOf: primaryMuscles.map { MuscleShareEntry(muscle: $0, sharePct: per, isPrimary: true) })
        }
        if !cleanSec.isEmpty {
            let pool = primaryMuscles.isEmpty ? 100 : 30
            let per = max(1, pool / cleanSec.count)
            built.append(contentsOf: cleanSec.map { MuscleShareEntry(muscle: $0, sharePct: per, isPrimary: false) })
        }
        if built.isEmpty {
            return GeminiCoachService.normalizeMuscleShares(GeminiCoachService.inferBiomechanicalMuscles(for: name))
        }
        return GeminiCoachService.normalizeMuscleShares(built)
    }
}

struct WorkoutRoutineTemplate: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var name: String
    var category: String // "Fuerza", "Cardio", "Movilidad"
    var iconName: String
    var isPinned: Bool
    var exercises: [WorkoutRoutineExercise]
}

struct DeepLinkRequest: Equatable {
    enum Destination: String, Equatable {
        case hoy
        case diario
        case fitness
        case biologia
        case amigos
        case nutricion
        case sueno
        case esfuerzo
        case workoutDetail
        case liveWorkout
        case dispositivos
        case askBevel
    }
    let id: UUID
    let destination: Destination
    let workoutId: String?
    let dateIso: String?

    init(
        id: UUID = UUID(),
        destination: Destination,
        workoutId: String? = nil,
        dateIso: String? = nil
    ) {
        self.id = id
        self.destination = destination
        self.workoutId = workoutId
        self.dateIso = dateIso
    }
}

enum StrengthSetKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case effective = "Efectiva"
    case warmup = "Calentamiento"
    case dropSet = "Drop set"
    case superset = "Superserie"

    var id: String { rawValue }

    var shortBadge: String {
        switch self {
        case .effective: return "EF"
        case .warmup: return "CAL"
        case .dropSet: return "DROP"
        case .superset: return "SS"
        }
    }
}

struct StrengthLoggedSet: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var dateIso: String
    var exercise: String
    var reps: Int
    var weightKg: Double
    var primaryMuscles: [MuscleGroupKind]
    var secondaryMuscles: [MuscleGroupKind]
    var completed: Bool
    var setKind: StrengthSetKind = .effective
    var rpe: Int? = nil
    var rir: Int? = nil
    var durationSeconds: Int? = nil
    var workoutId: String? = nil
    /// Exact AI-scanned muscle activation breakdown summing to 100% (used to weight anatomical muscle fatigue precisely).
    var muscleShares: [MuscleShareEntry]? = nil

    enum CodingKeys: String, CodingKey {
        case id, dateIso, exercise, reps, weightKg, primaryMuscles, secondaryMuscles, completed
        case setKind, rpe, rir, durationSeconds, workoutId, muscleShares
    }

    init(
        id: String,
        dateIso: String,
        exercise: String,
        reps: Int,
        weightKg: Double,
        primaryMuscles: [MuscleGroupKind],
        secondaryMuscles: [MuscleGroupKind],
        completed: Bool,
        setKind: StrengthSetKind = .effective,
        rpe: Int? = nil,
        rir: Int? = nil,
        durationSeconds: Int? = nil,
        workoutId: String? = nil,
        muscleShares: [MuscleShareEntry]? = nil
    ) {
        self.id = id
        self.dateIso = dateIso
        self.exercise = exercise
        self.reps = reps
        self.weightKg = weightKg
        self.primaryMuscles = primaryMuscles
        self.secondaryMuscles = secondaryMuscles
        self.completed = completed
        self.setKind = setKind
        self.rpe = rpe
        self.rir = rir
        self.durationSeconds = durationSeconds
        self.workoutId = workoutId
        self.muscleShares = muscleShares
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        dateIso = try c.decode(String.self, forKey: .dateIso)
        exercise = try c.decode(String.self, forKey: .exercise)
        reps = try c.decodeIfPresent(Int.self, forKey: .reps) ?? 10
        weightKg = try c.decodeIfPresent(Double.self, forKey: .weightKg) ?? 0
        primaryMuscles = try c.decodeIfPresent([MuscleGroupKind].self, forKey: .primaryMuscles) ?? [.pectorales]
        secondaryMuscles = try c.decodeIfPresent([MuscleGroupKind].self, forKey: .secondaryMuscles) ?? []
        completed = try c.decodeIfPresent(Bool.self, forKey: .completed) ?? true
        setKind = try c.decodeIfPresent(StrengthSetKind.self, forKey: .setKind) ?? .effective
        rpe = try c.decodeIfPresent(Int.self, forKey: .rpe)
        rir = try c.decodeIfPresent(Int.self, forKey: .rir)
        durationSeconds = try c.decodeIfPresent(Int.self, forKey: .durationSeconds)
        workoutId = try c.decodeIfPresent(String.self, forKey: .workoutId)
        muscleShares = try c.decodeIfPresent([MuscleShareEntry].self, forKey: .muscleShares)
    }

    /// Epley 1-Rep Max estimation (`weight * (1 + reps / 30)`).
    var estimatedOneRepMaxKg: Double {
        guard weightKg > 0, reps > 0 else { return 0 }
        if reps == 1 { return weightKg }
        return weightKg * (1.0 + Double(min(reps, 20)) / 30.0)
    }
}

struct StrengthCatalogExercise: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let category: String // "Empuje", "Tirón", "Pierna", "Core y Accesorios"
    let equipment: String // "Barra", "Mancuernas", "Máquina / Polea", "Peso corporal"
    let primaryMuscles: [MuscleGroupKind]
    let secondaryMuscles: [MuscleGroupKind]
    let defaultWeightKg: Double
    let defaultReps: Int

    static let all: [StrengthCatalogExercise] = [
        // Empuje (Pecho, Hombros, Tríceps)
        StrengthCatalogExercise(id: "press_banca_barra", name: "Press banca con barra", category: "Empuje", equipment: "Barra", primaryMuscles: [.pectorales], secondaryMuscles: [.triceps, .hombros], defaultWeightKg: 60, defaultReps: 8),
        StrengthCatalogExercise(id: "press_inclinado_manc", name: "Press inclinado con mancuernas", category: "Empuje", equipment: "Mancuernas", primaryMuscles: [.pectorales, .hombros], secondaryMuscles: [.triceps], defaultWeightKg: 24, defaultReps: 10),
        StrengthCatalogExercise(id: "fondos_paralelas", name: "Fondos en paralelas", category: "Empuje", equipment: "Peso corporal", primaryMuscles: [.pectorales, .triceps], secondaryMuscles: [.hombros], defaultWeightKg: 10, defaultReps: 10),
        StrengthCatalogExercise(id: "aperturas_polea", name: "Cruces en polea", category: "Empuje", equipment: "Máquina / Polea", primaryMuscles: [.pectorales], secondaryMuscles: [.hombros], defaultWeightKg: 20, defaultReps: 12),
        StrengthCatalogExercise(id: "press_militar_barra", name: "Press militar de pie", category: "Empuje", equipment: "Barra", primaryMuscles: [.hombros], secondaryMuscles: [.triceps, .trapecio, .abdominales], defaultWeightKg: 40, defaultReps: 8),
        StrengthCatalogExercise(id: "press_hombro_manc", name: "Press de hombros con mancuernas", category: "Empuje", equipment: "Mancuernas", primaryMuscles: [.hombros], secondaryMuscles: [.triceps], defaultWeightKg: 18, defaultReps: 10),
        StrengthCatalogExercise(id: "elevaciones_laterales", name: "Elevaciones laterales", category: "Empuje", equipment: "Mancuernas", primaryMuscles: [.hombros], secondaryMuscles: [.trapecio], defaultWeightKg: 10, defaultReps: 15),
        StrengthCatalogExercise(id: "extension_triceps_polea", name: "Extensión de tríceps en polea", category: "Empuje", equipment: "Máquina / Polea", primaryMuscles: [.triceps], secondaryMuscles: [.antebrazo], defaultWeightKg: 25, defaultReps: 12),
        StrengthCatalogExercise(id: "press_frances", name: "Press francés (rompecráneos)", category: "Empuje", equipment: "Barra", primaryMuscles: [.triceps], secondaryMuscles: [.antebrazo], defaultWeightKg: 28, defaultReps: 10),
        StrengthCatalogExercise(id: "flexiones", name: "Flexiones de pecho", category: "Empuje", equipment: "Peso corporal", primaryMuscles: [.pectorales], secondaryMuscles: [.triceps, .hombros, .abdominales], defaultWeightKg: 0, defaultReps: 15),

        // Tirón (Espalda, Bíceps, Trapecio, Manguito)
        StrengthCatalogExercise(id: "dominadas", name: "Dominadas", category: "Tirón", equipment: "Peso corporal", primaryMuscles: [.dorsales, .espaldaAlta], secondaryMuscles: [.biceps, .antebrazo], defaultWeightKg: 0, defaultReps: 8),
        StrengthCatalogExercise(id: "jalon_pecho", name: "Jalón al pecho en polea", category: "Tirón", equipment: "Máquina / Polea", primaryMuscles: [.dorsales], secondaryMuscles: [.biceps, .espaldaAlta], defaultWeightKg: 55, defaultReps: 10),
        StrengthCatalogExercise(id: "remo_barra", name: "Remo con barra Pendlay", category: "Tirón", equipment: "Barra", primaryMuscles: [.espaldaAlta, .dorsales], secondaryMuscles: [.lumbares, .biceps, .trapecio], defaultWeightKg: 60, defaultReps: 8),
        StrengthCatalogExercise(id: "remo_mancuerna", name: "Remo con mancuerna a una mano", category: "Tirón", equipment: "Mancuernas", primaryMuscles: [.dorsales, .espaldaAlta], secondaryMuscles: [.biceps, .antebrazo], defaultWeightKg: 28, defaultReps: 10),
        StrengthCatalogExercise(id: "remo_gironda", name: "Remo sentado en polea baja", category: "Tirón", equipment: "Máquina / Polea", primaryMuscles: [.espaldaAlta, .dorsales], secondaryMuscles: [.biceps, .trapecio], defaultWeightKg: 50, defaultReps: 12),
        StrengthCatalogExercise(id: "face_pull", name: "Face Pull en polea alta", category: "Tirón", equipment: "Máquina / Polea", primaryMuscles: [.manguitoRotador, .espaldaAlta], secondaryMuscles: [.trapecio, .hombros], defaultWeightKg: 22, defaultReps: 15),
        StrengthCatalogExercise(id: "encogimientos_trapecio", name: "Encogimientos de trapecio", category: "Tirón", equipment: "Mancuernas", primaryMuscles: [.trapecio], secondaryMuscles: [.antebrazo], defaultWeightKg: 30, defaultReps: 12),
        StrengthCatalogExercise(id: "curl_biceps_barra", name: "Curl de bíceps con barra Z", category: "Tirón", equipment: "Barra", primaryMuscles: [.biceps], secondaryMuscles: [.antebrazo], defaultWeightKg: 30, defaultReps: 10),
        StrengthCatalogExercise(id: "curl_martillo", name: "Curl martillo con mancuernas", category: "Tirón", equipment: "Mancuernas", primaryMuscles: [.biceps, .antebrazo], secondaryMuscles: [], defaultWeightKg: 14, defaultReps: 12),

        // Pierna (Cuádriceps, Isquiotibiales, Glúteos, Pantorrillas, Lumbares)
        StrengthCatalogExercise(id: "sentadilla_barra", name: "Sentadilla trasera con barra", category: "Pierna", equipment: "Barra", primaryMuscles: [.cuadriceps, .gluteos], secondaryMuscles: [.lumbares, .isquiotibiales, .abdominales], defaultWeightKg: 85, defaultReps: 8),
        StrengthCatalogExercise(id: "prensa_piernas", name: "Prensa de piernas 45°", category: "Pierna", equipment: "Máquina / Polea", primaryMuscles: [.cuadriceps, .gluteos], secondaryMuscles: [.isquiotibiales], defaultWeightKg: 140, defaultReps: 10),
        StrengthCatalogExercise(id: "sentadilla_bulgara", name: "Sentadilla búlgara con mancuernas", category: "Pierna", equipment: "Mancuernas", primaryMuscles: [.cuadriceps, .gluteos], secondaryMuscles: [.isquiotibiales, .flexoresCadera], defaultWeightKg: 18, defaultReps: 10),
        StrengthCatalogExercise(id: "peso_muerto_rumano", name: "Peso muerto rumano (RDL)", category: "Pierna", equipment: "Barra", primaryMuscles: [.isquiotibiales, .gluteos], secondaryMuscles: [.lumbares, .antebrazo, .trapecio], defaultWeightKg: 80, defaultReps: 8),
        StrengthCatalogExercise(id: "peso_muerto_conv", name: "Peso muerto convencional", category: "Pierna", equipment: "Barra", primaryMuscles: [.gluteos, .isquiotibiales, .lumbares], secondaryMuscles: [.trapecio, .espaldaAlta, .antebrazo], defaultWeightKg: 100, defaultReps: 5),
        StrengthCatalogExercise(id: "hip_thrust", name: "Hip Thrust con barra", category: "Pierna", equipment: "Barra", primaryMuscles: [.gluteos], secondaryMuscles: [.isquiotibiales, .lumbares], defaultWeightKg: 90, defaultReps: 10),
        StrengthCatalogExercise(id: "extension_cuadriceps", name: "Extensión de cuádriceps en máquina", category: "Pierna", equipment: "Máquina / Polea", primaryMuscles: [.cuadriceps], secondaryMuscles: [], defaultWeightKg: 50, defaultReps: 12),
        StrengthCatalogExercise(id: "curl_femoral", name: "Curl femoral tumbado/sentado", category: "Pierna", equipment: "Máquina / Polea", primaryMuscles: [.isquiotibiales], secondaryMuscles: [.pantorrillas], defaultWeightKg: 45, defaultReps: 12),
        StrengthCatalogExercise(id: "elevacion_talones", name: "Elevación de gemelos de pie", category: "Pierna", equipment: "Máquina / Polea", primaryMuscles: [.pantorrillas], secondaryMuscles: [], defaultWeightKg: 60, defaultReps: 15),

        // Core y Accesorios
        StrengthCatalogExercise(id: "plancha_abdominal", name: "Plancha abdominal isométrica", category: "Core y Accesorios", equipment: "Peso corporal", primaryMuscles: [.abdominales, .oblicuos], secondaryMuscles: [.lumbares, .hombros], defaultWeightKg: 0, defaultReps: 45),
        StrengthCatalogExercise(id: "elevacion_piernas", name: "Elevación de piernas colgado", category: "Core y Accesorios", equipment: "Peso corporal", primaryMuscles: [.abdominales, .flexoresCadera], secondaryMuscles: [.antebrazo, .oblicuos], defaultWeightKg: 0, defaultReps: 12),
        StrengthCatalogExercise(id: "crunch_polea", name: "Crunch abdominal en polea alta", category: "Core y Accesorios", equipment: "Máquina / Polea", primaryMuscles: [.abdominales], secondaryMuscles: [.oblicuos], defaultWeightKg: 35, defaultReps: 15),
        StrengthCatalogExercise(id: "paseo_granjero", name: "Paseo del granjero (Farmer's Walk)", category: "Core y Accesorios", equipment: "Mancuernas", primaryMuscles: [.antebrazo, .trapecio], secondaryMuscles: [.abdominales, .oblicuos, .pantorrillas], defaultWeightKg: 28, defaultReps: 30)
    ]
}

struct ExercisePerformanceSnapshot: Equatable {
    let exerciseName: String
    let lastDateIso: String?
    let lastWeightKg: Double?
    let lastReps: Int?
    let bestWeightKg: Double
    let bestOneRepMaxKg: Double
    let totalHistoricalSets: Int
    let suggestedWeightKg: Double
    let suggestedReps: Int
    let progressionBadge: String
    let progressionAdvice: String
}

// MARK: - Global Goal Modes, Coach Memory & Morning Briefing (Apartado 1.4 & 2.3)

enum GlobalGoalMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case rendimiento = "Rendimiento"
    case longevidad = "Longevidad"
    case definicion = "Definición"
    case volumen = "Volumen"
    case recuperacion = "Recuperación"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .rendimiento: return "bolt.heart.fill"
        case .longevidad: return "hourglass.badge.plus"
        case .definicion: return "flame.fill"
        case .volumen: return "figure.strengthtraining.traditional"
        case .recuperacion: return "leaf.fill"
        }
    }

    var emoji: String {
        switch self {
        case .rendimiento: return "⚡"
        case .longevidad: return "⏳"
        case .definicion: return "🔥"
        case .volumen: return "💪"
        case .recuperacion: return "🌿"
        }
    }

    var shortSubtitle: String {
        switch self {
        case .rendimiento: return "Máxima potencia aeróbica y fuerza; carbohidratos peri-entreno"
        case .longevidad: return "Optimiza VO₂ máx., Zona 2, fibra, sueño y ritmo de envejecimiento"
        case .definicion: return "Déficit calórico controlado (−15%) con alta proteína (2,2 g/kg)"
        case .volumen: return "Superávit limpio (+12%) y sobrecarga progresiva hipertrofia"
        case .recuperacion: return "Prioriza reparación autónoma, sueño al 100% y baja inflamación"
        }
    }

    var kcalMultiplier: Double {
        switch self {
        case .rendimiento: return 1.04
        case .longevidad: return 0.98
        case .definicion: return 0.85
        case .volumen: return 1.12
        case .recuperacion: return 1.00
        }
    }

    var proteinGramsPerKg: Double {
        switch self {
        case .rendimiento: return 1.9
        case .longevidad: return 1.8
        case .definicion: return 2.2
        case .volumen: return 2.0
        case .recuperacion: return 1.8
        }
    }

    var strainAdjustmentDelta: Double {
        switch self {
        case .rendimiento: return 0.05
        case .longevidad: return 0.0
        case .definicion: return -0.02
        case .volumen: return 0.03
        case .recuperacion: return -0.12
        }
    }

    var recommendedSleepMode: SleepCoachMode {
        switch self {
        case .rendimiento, .recuperacion: return .peak
        case .longevidad, .volumen, .definicion: return .perform
        }
    }

    var coachSystemDirective: String {
        switch self {
        case .rendimiento:
            return "MODO ACTIVO: RENDIMIENTO. Prioriza periodización de intensidad, recarga de glucógeno y máxima potencia en días verdes."
        case .longevidad:
            return "MODO ACTIVO: LONGEVIDAD. Prioriza ≥150 min/sem en Zona 2, VO2 máx., consistencia del sueño, fibra ≥30g y reducir el Ritmo de Envejecimiento."
        case .definicion:
            return "MODO ACTIVO: DEFINICIÓN. Prioriza saciedad, déficit del 15%, proteína a 2.2 g/kg y preservar fuerza muscular sin sobreentrenar."
        case .volumen:
            return "MODO ACTIVO: VOLUMEN MUSCULAR. Prioriza superávit limpio (+12%), progresión de cargas en Strength Builder y sueño profundo reparador."
        case .recuperacion:
            return "MODO ACTIVO: RECUPERACIÓN. Prioriza bajar estrés simpático, sueño al 100%, hidratación, movilidad y evitar picos de esfuerzo."
        }
    }
}

struct MorningBriefingSnapshot: Equatable {
    let greetingTitle: String
    let recoveryBadge: String
    let sleepSummary: String
    let effortPlanText: String
    let nutritionPlanText: String
    let vitalAlertText: String?
    let deloadAlertText: String?
    let goalMode: GlobalGoalMode
}

// MARK: - Monthly Performance Assessment (MPA 7d/30d/90d) & Longevity Zones (Apartado 1.6)

enum PerformanceAssessmentPeriod: Int, CaseIterable, Identifiable {
    case weekly7d = 7
    case monthly30d = 30
    case quarterly90d = 90

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .weekly7d: return "7 días"
        case .monthly30d: return "30 días (MPA)"
        case .quarterly90d: return "90 días"
        }
    }

    var badgeTitle: String {
        switch self {
        case .weekly7d: return "EVALUACIÓN SEMANAL"
        case .monthly30d: return "EVALUACIÓN MENSUAL (MPA)"
        case .quarterly90d: return "EVALUACIÓN TRIMESTRAL"
        }
    }
}

struct LongevityZoneProgressSnapshot: Equatable {
    let weeklyZone1To3Minutes: Int
    let targetZone1To3Minutes: Int
    let weeklyZone4To5Minutes: Int
    let targetZone4To5Minutes: Int
    let weeklyStrengthSessions: Int
    let targetStrengthSessions: Int
    let weeklyStrengthMinutes: Int
    let overallCompliancePct: Int
}

// MARK: - Sleep Latency, Circadian Alignment & Menstrual Cycle (Apartado 1.7 & 1.8)

struct CircadianAndLatencySnapshot: Equatable {
    let estimatedLatencyMinutes: Int?
    let latencyStatus: String
    let alignmentPct: Int?
    let midpointDeviationMinutes: Int?
    let typicalMidpointLabel: String?
    let lastNightMidpointLabel: String?
    let summaryText: String
}

enum MenstrualCyclePhase: String, Codable, CaseIterable, Identifiable, Hashable {
    case menstrual = "Menstrual"
    case follicular = "Folicular"
    case ovulatory = "Ovulatoria"
    case luteal = "Lútea"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .menstrual: return "drop.circle.fill"
        case .follicular: return "sparkles"
        case .ovulatory: return "sun.max.fill"
        case .luteal: return "moon.circle.fill"
        }
    }
}

struct CycleTrackingSettings: Codable, Equatable, Hashable {
    var isEnabled: Bool = false
    var lastPeriodStartIso: String = ""
    var cycleLengthDays: Int = 28
    var periodDurationDays: Int = 5
}

struct CyclePhaseSnapshot: Equatable {
    let phase: MenstrualCyclePhase
    let dayOfCycle: Int
    let cycleLengthDays: Int
    let daysUntilNextPeriod: Int
    let expectedTempShiftC: Double
    let trainingAdvice: String
    let nutritionAdvice: String
    let isLutealCalibrationActive: Bool
}

// MARK: - Unified Cross-Domain Causal Engine & Auto-Deload Detector (Apartado 2.1 & 2.2)

struct UnifiedCausalInsight: Identifiable, Equatable {
    let id: String
    let categoryBadge: String
    let icon: String
    let title: String
    let impactBadge: String
    let isPositive: Bool
    let detail: String
    let sampleDays: Int
}

struct OvertrainingDeloadAssessment: Equatable {
    let riskLevel: Int // 0 = Óptimo, 1 = Vigilancia, 2 = Descarga Recomendada
    let statusTitle: String
    let acwr: Double
    let hrv3DaySlopeMs: Double
    let recentAvgRpe: Double?
    let triggers: [String]
    let recommendation: String
    let deloadWeightFactor: Double
}

// MARK: - Hyper-Personalization, Proactive Immunity Radar, What-If Simulator, Post-Workout Audit & Adaptive Periodization

struct ProactiveImmunityRadarSnapshot: Equatable {
    let riskLevel: Int // 0 = Óptimo, 1 = Vigilancia Autonómica, 2 = Alerta Temprana Inmunitaria / Sobrecarga
    let headline: String
    let summary: String
    let confidencePct: Int
    let signals: [String]
    let strainReductionPct: Int
    let extraHydrationMl: Int
    let earlierBedtimeMin: Int
    let subjectiveMismatchText: String?

    var hasActiveWarning: Bool {
        riskLevel >= 2
    }
}

struct PersonalSensitivityTwinSnapshot: Equatable {
    let isCalibrated: Bool
    let pairedDaysCount: Int
    let caffeineHalfLifeHours: Double
    let caffeineSensitivityLabel: String
    let recommendedCaffeineCutoffLabel: String
    let optimalDinnerLeadHours: Double
    let personalOptimalSleepHours: Double
    let personalStrainSweetSpot: Double
    let summaryText: String
}

struct WhatIfScenarioInput: Codable, Equatable, Hashable {
    var sleepHours: Double = 7.8
    var alcoholDrinks: Double = 0.0
    var caffeineMg: Double = 95.0
    var caffeineHour: Int = 15
    var dinnerLeadHours: Double = 3.0
    var highStrainSession: Bool = false
    var magnesiumOrSauna: Bool = false
}

struct WhatIfSimulationResult: Codable, Equatable, Hashable {
    let predictedRecoveryPct: Int
    let recoveryDeltaPct: Int
    let hrvDeltaMs: Double
    let deepSleepDeltaMin: Int
    let rhrDeltaBpm: Double
    let residualCaffeineAtBedMg: Double
    let verdictTitle: String
    let explanation: String
    let mitigationSteps: [String]
}

struct PostWorkoutPhysiologyAudit: Equatable {
    let efficiencyLabel: String
    let efficiencyColorHex: UInt64
    let cardiacDriftBpm: Int
    let thermalContributionBpm: Int
    let intensityMatchLabel: String
    let glycogenRefillCarbsG: Int
    let proteinRefillG: Int
    let rehydrationMl: Int
    let sodiumMg: Int
    let summaryText: String
}

struct GoalEventPlan: Codable, Equatable, Hashable, Identifiable {
    let id: String
    var title: String
    var sportFocus: String // Carrera / Resistencia, Fuerza / Hipertrofia, Híbrido / Cross, Definición / Salud
    var targetDateIso: String // yyyy-MM-dd
    var createdAtIso: String
    var notes: String
}

struct AdaptiveMicrocycleDayPlan: Identifiable, Equatable {
    let id: String // dateIso
    let dayShortLabel: String
    let isToday: Bool
    let sessionTitle: String
    let intensityTag: String
    let targetStrainRange: String
    let accentHex: UInt64
}

struct AdaptiveMicrocycleSnapshot: Equatable {
    let plan: GoalEventPlan
    let daysRemaining: Int
    let phaseName: String
    let phaseBadgeColorHex: UInt64
    let todayPrescription: String
    let days: [AdaptiveMicrocycleDayPlan]
}

struct EveningCheckInSnapshot: Equatable {
    let isEveningWindow: Bool
    let headline: String
    let remainingProteinG: Int
    let remainingKcal: Int
    let residualCaffeineMg: Int
    let dinnerCutoffLabel: String
    let recommendedBedtimeLabel: String
    let summaryText: String
}
