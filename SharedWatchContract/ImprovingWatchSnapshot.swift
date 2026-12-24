import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

// MARK: - Smart Alarm Shared Contract (iPhone <-> Apple Watch <-> Watch Complications)

enum WatchSmartAlarmMode: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case lightSleep = "light_sleep"
    case sleepGoal = "sleep_goal"
    case exactTime = "exact_time"

    var title: String {
        switch self {
        case .lightSleep: return "Sueño ligero"
        case .sleepGoal: return "Meta de sueño"
        case .exactTime: return "Hora exacta"
        }
    }

    var shortTitle: String {
        switch self {
        case .lightSleep: return "Ligero"
        case .sleepGoal: return "Meta"
        case .exactTime: return "Exacta"
        }
    }

    var subtitle: String {
        switch self {
        case .lightSleep:
            return "Detecta tu fase más ligera en la ventana con actigrafía + FC (estilo Bevel)."
        case .sleepGoal:
            return "Despierta al cumplir tu necesidad de sueño dentro de la ventana (estilo WHOOP)."
        case .exactTime:
            return "Vibración háptica silenciosa progresiva exactamente a tu hora objetivo."
        }
    }

    var watchTitle: String {
        switch self {
        case .lightSleep: return "Alarma intel."
        case .sleepGoal: return "Nec. de sueño"
        case .exactTime: return "Normal"
        }
    }

    var sfSymbol: String {
        switch self {
        case .lightSleep: return "waveform.path.ecg"
        case .sleepGoal: return "moon.stars.fill"
        case .exactTime: return "alarm.fill"
        }
    }
}

enum WatchSmartAlarmHapticProfile: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case gentleRamp = "gentle_ramp"
    case soft = "soft"
    case standard = "standard"
    case strong = "strong"

    var title: String {
        switch self {
        case .gentleRamp: return "Progresiva"
        case .soft: return "Suave"
        case .standard: return "Media"
        case .strong: return "Intensa"
        }
    }

    var shortTitle: String {
        switch self {
        case .gentleRamp: return "Progresiva"
        case .soft: return "Suave"
        case .standard: return "Media"
        case .strong: return "Intensa"
        }
    }

    var detailFooter: String {
        switch self {
        case .gentleRamp: return "Comienza suave y aumenta cada 30 segundos."
        case .soft: return "Vibración suave y constante en la muñeca."
        case .standard: return "Vibración equilibrada de intensidad media."
        case .strong: return "Vibración firme e intensa desde el inicio."
        }
    }
}

enum WatchSmartAlarmTriggerReason: String, Codable, Equatable, Hashable, Sendable {
    case lightSleepMotionAndHr = "light_sleep_motion_hr"
    case lightSleepMotion = "light_sleep_motion"
    case sleepGoalReached = "sleep_goal_reached"
    case hardDeadline = "hard_deadline"
    case exactTime = "exact_time"
    case sessionExpiringFailSafe = "session_expiring"
    case snoozeComplete = "snooze_complete"

    var label: String {
        switch self {
        case .lightSleepMotionAndHr: return "Fase ligera (mov. + FC)"
        case .lightSleepMotion: return "Fase ligera (actigrafía)"
        case .sleepGoalReached: return "Meta de sueño alcanzada"
        case .hardDeadline: return "Hora límite alcanzada"
        case .exactTime: return "Hora exacta"
        case .sessionExpiringFailSafe: return "Respaldo límite Watch"
        case .snoozeComplete: return "Tras posponer"
        }
    }
}

/// Smart Alarm configuration synced from iPhone <-> Apple Watch.
/// Enforces watchOS's 30-minute `WKExtendedRuntimeSession` Smart Alarm window cap cleanly.
struct WatchSmartAlarmConfig: Codable, Equatable, Hashable, Sendable {
    var enabled: Bool
    var targetHour: Int
    var targetMinute: Int
    var windowMinutes: Int
    var mode: WatchSmartAlarmMode
    var hapticProfile: WatchSmartAlarmHapticProfile
    /// Empty = todos los días. Otherwise Calendar weekday integers (1 = Dom, 2 = Lun ... 7 = Sáb).
    var weekdays: [Int]
    var snoozeMinutes: Int
    var sleepNeedMinutes: Int
    var backupSoundEnabled: Bool

    init(
        enabled: Bool = false,
        targetHour: Int = 7,
        targetMinute: Int = 30,
        windowMinutes: Int = 20,
        mode: WatchSmartAlarmMode = .lightSleep,
        hapticProfile: WatchSmartAlarmHapticProfile = .gentleRamp,
        weekdays: [Int] = [],
        snoozeMinutes: Int = 5,
        sleepNeedMinutes: Int = 480,
        backupSoundEnabled: Bool = true
    ) {
        self.enabled = enabled
        self.targetHour = min(max(targetHour, 0), 23)
        self.targetMinute = min(max(targetMinute, 0), 59)
        self.windowMinutes = min(max(windowMinutes, 0), 30)
        self.mode = mode
        self.hapticProfile = hapticProfile
        self.weekdays = Array(Set(weekdays.filter { (1...7).contains($0) })).sorted()
        self.snoozeMinutes = [0, 5, 9].contains(snoozeMinutes) ? snoozeMinutes : min(max(snoozeMinutes, 0), 15)
        self.sleepNeedMinutes = min(max(sleepNeedMinutes, 300), 720)
        self.backupSoundEnabled = backupSoundEnabled
    }

    var effectiveWindowMinutes: Int {
        mode == .exactTime ? 0 : min(max(windowMinutes, 0), 30)
    }

    var targetTimeText: String {
        String(format: "%02d:%02d", targetHour, targetMinute)
    }

    var windowStartTimeText: String {
        let win = effectiveWindowMinutes
        let total = (((targetHour * 60 + targetMinute - win) % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    var windowRangeText: String {
        effectiveWindowMinutes > 0 ? "\(windowStartTimeText)–\(targetTimeText)" : targetTimeText
    }

    var sleepNeedFormattedText: String {
        let h = sleepNeedMinutes / 60
        let m = sleepNeedMinutes % 60
        return String(format: "%dh %02dm", h, m)
    }

    /// Computes the recommended wake-up time when setting the "Necesidad de sueño" (`.sleepGoal`) alarm
    /// at `referenceDate`, accounting for sleep onset latency (`latencyMinutes`, default 12 min) + `sleepNeedMinutes`.
    func recommendedSleepNeedWakeTime(
        from referenceDate: Date = Date(),
        latencyMinutes: Int = 12,
        calendar: Calendar = .current
    ) -> (hour: Int, minute: Int, wakeDate: Date, timeText: String, windowRangeText: String, nowText: String) {
        let safeLatency = min(max(latencyMinutes, 0), 45)
        let totalOffsetSec = TimeInterval((sleepNeedMinutes + safeLatency) * 60)
        let wakeDate = referenceDate.addingTimeInterval(totalOffsetSec)
        let comps = calendar.dateComponents([.hour, .minute], from: wakeDate)
        let h = comps.hour ?? targetHour
        let m = comps.minute ?? targetMinute
        let timeText = String(format: "%02d:%02d", h, m)
        let win = effectiveWindowMinutes
        let rangeText: String
        if win > 0 {
            let startTot = (((h * 60 + m - win) % 1440) + 1440) % 1440
            let startStr = String(format: "%02d:%02d", startTot / 60, startTot % 60)
            rangeText = "\(startStr)–\(timeText)"
        } else {
            rangeText = timeText
        }
        let nowComps = calendar.dateComponents([.hour, .minute], from: referenceDate)
        let nowText = String(format: "%02d:%02d", nowComps.hour ?? 0, nowComps.minute ?? 0)
        return (h, m, wakeDate, timeText, rangeText, nowText)
    }

    /// Stable fingerprint so Watch and iPhone know whether the currently armed `WKExtendedRuntimeSession`
    /// matches the user's latest hour/window/mode configuration.
    var configSignature: String {
        let days = weekdays.map(String.init).joined(separator: ",")
        return "\(enabled ? 1 : 0)|\(targetHour):\(targetMinute)|w\(effectiveWindowMinutes)|\(mode.rawValue)|\(hapticProfile.rawValue)|d[\(days)]|s\(snoozeMinutes)"
    }
}

/// Completed Smart Alarm wake event recorded on Apple Watch and synced back to iPhone history.
struct WatchSmartAlarmWakeRecord: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var dateIso: String
    var targetWakeDate: Date
    var actualWakeDate: Date
    var windowMinutes: Int
    var minutesBeforeDeadline: Int
    var lightSleepScore: Double
    var peakMotionG: Double
    var hrElevationBpm: Double?
    var reason: WatchSmartAlarmTriggerReason
    var mode: WatchSmartAlarmMode
    var snoozeCount: Int

    init(
        id: String = UUID().uuidString,
        dateIso: String,
        targetWakeDate: Date,
        actualWakeDate: Date,
        windowMinutes: Int,
        minutesBeforeDeadline: Int,
        lightSleepScore: Double,
        peakMotionG: Double,
        hrElevationBpm: Double? = nil,
        reason: WatchSmartAlarmTriggerReason,
        mode: WatchSmartAlarmMode,
        snoozeCount: Int = 0
    ) {
        self.id = id
        self.dateIso = dateIso
        self.targetWakeDate = targetWakeDate
        self.actualWakeDate = actualWakeDate
        self.windowMinutes = windowMinutes
        self.minutesBeforeDeadline = max(minutesBeforeDeadline, 0)
        self.lightSleepScore = lightSleepScore
        self.peakMotionG = peakMotionG
        self.hrElevationBpm = hrElevationBpm
        self.reason = reason
        self.mode = mode
        self.snoozeCount = max(snoozeCount, 0)
    }
}

/// Watch-local App Group state tracking whether `WKExtendedRuntimeSession` is actively armed/monitoring,
/// plus the user's latest "Lights Out / Bedtime" timestamp for exact sleep latency calculation.
/// Read directly by both `ImprovingWatch` and `ImprovingWatchWidgets` complications!
struct WatchSmartAlarmArmedState: Codable, Equatable, Sendable {
    var isArmed: Bool
    var isMonitoring: Bool
    var isRinging: Bool
    var windowStartDate: Date?
    var targetWakeDate: Date?
    var configSignature: String
    var lastWakeRecord: WatchSmartAlarmWakeRecord?
    var lightsOutDate: Date?
    var updatedAt: Date

    static let storageKey = "improving.watch.smart_alarm_armed.v1"
    static let fileName = "improving_watch_smart_alarm_armed_v1.json"

    init(
        isArmed: Bool,
        isMonitoring: Bool,
        isRinging: Bool,
        windowStartDate: Date?,
        targetWakeDate: Date?,
        configSignature: String,
        lastWakeRecord: WatchSmartAlarmWakeRecord?,
        lightsOutDate: Date? = nil,
        updatedAt: Date
    ) {
        self.isArmed = isArmed
        self.isMonitoring = isMonitoring
        self.isRinging = isRinging
        self.windowStartDate = windowStartDate
        self.targetWakeDate = targetWakeDate
        self.configSignature = configSignature
        self.lastWakeRecord = lastWakeRecord
        self.lightsOutDate = lightsOutDate
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case isArmed, isMonitoring, isRinging, windowStartDate, targetWakeDate
        case configSignature, lastWakeRecord, lightsOutDate, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isArmed = try c.decodeIfPresent(Bool.self, forKey: .isArmed) ?? false
        isMonitoring = try c.decodeIfPresent(Bool.self, forKey: .isMonitoring) ?? false
        isRinging = try c.decodeIfPresent(Bool.self, forKey: .isRinging) ?? false
        windowStartDate = try c.decodeIfPresent(Date.self, forKey: .windowStartDate)
        targetWakeDate = try c.decodeIfPresent(Date.self, forKey: .targetWakeDate)
        configSignature = try c.decodeIfPresent(String.self, forKey: .configSignature) ?? ""
        lastWakeRecord = try c.decodeIfPresent(WatchSmartAlarmWakeRecord.self, forKey: .lastWakeRecord)
        lightsOutDate = try c.decodeIfPresent(Date.self, forKey: .lightsOutDate)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    static func empty() -> WatchSmartAlarmArmedState {
        WatchSmartAlarmArmedState(
            isArmed: false,
            isMonitoring: false,
            isRinging: false,
            windowStartDate: nil,
            targetWakeDate: nil,
            configSignature: "",
            lastWakeRecord: nil,
            lightsOutDate: nil,
            updatedAt: Date()
        )
    }

    func hasActiveLightsOut(now: Date = Date()) -> Bool {
        guard let lo = lightsOutDate else { return false }
        let age = now.timeIntervalSince(lo)
        return age >= -60 && age <= 14 * 3600
    }

    func isCurrentlyValid(for config: WatchSmartAlarmConfig?, now: Date = Date()) -> Bool {
        guard isArmed, let target = targetWakeDate else { return false }
        if target < now.addingTimeInterval(-15 * 60) { return false }
        if let cfg = config, !configSignature.isEmpty, cfg.configSignature != configSignature {
            return false
        }
        return true
    }

    private static func containerFileURL(groupId: String) -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: groupId)?
            .appendingPathComponent(fileName)
    }

    static func save(_ state: WatchSmartAlarmArmedState, reloadWidgets: Bool = true) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        let groupId = WatchSnapshotStore.resolveAppGroupId()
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

    static func load() -> WatchSmartAlarmArmedState? {
        let groupId = WatchSnapshotStore.resolveAppGroupId()
        let decoder = JSONDecoder()
        if let url = containerFileURL(groupId: groupId),
           let data = try? Data(contentsOf: url),
           let decoded = try? decoder.decode(WatchSmartAlarmArmedState.self, from: data) {
            return decoded
        }
        if let defaults = UserDefaults(suiteName: groupId),
           let data = defaults.data(forKey: storageKey),
           let decoded = try? decoder.decode(WatchSmartAlarmArmedState.self, from: data) {
            return decoded
        }
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? decoder.decode(WatchSmartAlarmArmedState.self, from: data) {
            return decoded
        }
        return nil
    }
}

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

/// Compact time-series point (minute-of-day 0...1439 -> numeric value) for Watch charts.
struct WatchSeriesPoint: Codable, Equatable, Hashable, Sendable {
    var minuteOfDay: Int
    var value: Double
}

/// Event badge plotted above 24-hour Stress & Energy charts (`sleep`, `nap`, `workout`, `mindfulness`).
struct WatchTimelineEventIcon: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var minuteOfDay: Int
    var endMinuteOfDay: Int?
    var kind: String
    var symbolName: String
}

/// Compact per-km split row for Watch activity detail page 3.
struct WatchWorkoutSplitSummary: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: Int { index }
    var index: Int
    var label: String
    var paceText: String
    var durationSec: Int
}

/// Compact GPS coordinate pair for Watch workout route preview.
struct WatchRouteCoord: Codable, Equatable, Hashable, Sendable {
    var lat: Double
    var lon: Double
}

/// Full synced workout / activity item mirrored from iPhone -> Apple Watch.
struct WatchActivitySummary: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var timeRange: String
    var dateTimeLabel: String
    var categoryLabel: String
    var durationMin: Int
    var activeDurationSec: Int?
    var totalDurationSec: Int?
    var strainPct: Int
    var kcal: Int
    var distanceKm: Double?
    var avgSpeedKmh: Double?
    var elevationM: Double?
    var avgHrBpm: Int
    var rpe: Int?
    var hrRecovery1MinBpm: Double?
    var sourceName: String?
    var locationName: String?
    var hrZoneSeconds6: [Int]?
    var hrCurvePoints: [WatchSeriesPoint]
    var routeCoords: [WatchRouteCoord]
    var splits: [WatchWorkoutSplitSummary]
}

/// Normalized [0...1] stage segment for the Watch 4-stage sleep hypnogram and energy recharge bar.
struct WatchSleepStageSlice: Codable, Equatable, Hashable, Sendable {
    var stage: String // "awake", "rem", "core", "deep", or "charge"
    var startFrac: Double
    var endFrac: Double
}

/// Sleep quality rating row (e.g. "Duración del sueño" -> "Excelente").
struct WatchSleepRatingRow: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var valueLabel: String
    var tone: String // "excellent", "good", "fair", "low"
}

/// Compact daytime nap card inside Watch Sleep detail.
struct WatchNapItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var timeRange: String
    var durationMin: Int
}

/// Full overnight sleep & hypnogram summary for Watch Sleep & Primary Sleep screens.
struct WatchSleepDetail: Codable, Equatable, Hashable, Sendable {
    var dateRangeLabel: String
    var timeRangeLabel: String
    var inBedMinutes: Int
    var asleepMinutes: Int
    var awakeMinutes: Int
    var remMinutes: Int
    var coreMinutes: Int
    var deepMinutes: Int
    var inBedAboveNormal: Bool
    var stages: [WatchSleepStageSlice]
    var ratings: [WatchSleepRatingRow]
    var naps: [WatchNapItem]
}

/// Trend delta row (3, 7, 14, 30, 90 days) for Watch Health Monitor detail screens.
struct WatchMetricTrendDelta: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: Int { periodDays }
    var periodDays: Int
    var deltaText: String
    var direction: String // "up", "down", "flat"
    var tone: String // "positive", "negative", "neutral"
}

/// Full Health Monitor vital card + detail chart + 3/7/14/30/90d trend rows.
struct WatchHealthMetricDetail: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String // "resp", "rhr", "hrv", "spo2", "temp", "sleep"
    var shortTitle: String // "FR", "FCR", "VFC", "SpO₂", "Temp.", "Sueño"
    var sfSymbol: String
    var valueText: String
    var unitText: String
    var statusLabel: String
    var severity: String // "normal", "warning", "alert", "nodata"
    var bandLabel: String
    var bandLow: Double
    var bandHigh: Double
    var points: [Double]
    var trends: [WatchMetricTrendDelta]
}

/// Cardio load state distribution row (7 Bevel training states).
struct WatchCardioLoadStateRow: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var colorKey: String
    var percent: Int
}

/// Cardio load hero + chart + 7-state breakdown synced from iPhone `computeTrainingLoadAnalysis`.
struct WatchCardioLoadDetail: Codable, Equatable, Hashable, Sendable {
    var currentLoad: Int
    var stateTitle: String
    var optimalLow: Int
    var optimalHigh: Int
    var points: [Double]
    var optLowSeries: [Double]
    var optHighSeries: [Double]
    var states: [WatchCardioLoadStateRow]
}

/// Energy Bank 24h event card (e.g. Siesta +1%, Bici -3%, Sueño principal +33%).
struct WatchEnergyEventRow: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var timeRange: String
    var deltaPct: Int // positive = charged, negative = drained, 0 = neutral (e.g. mindfulness)
    var showFooter: Bool
}

/// Logged food item for Watch Nutrition page 3.
struct WatchMealSummary: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var emoji: String
    var timeLabel: String
    var kcal: Int
    var qualityScore: Int
}

/// Food quality contributor factor row for Watch Nutrition page 4.
struct WatchFoodFactorRow: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var emoji: String
    var title: String
    var score: Int
    var progress: Double // 0...1
    var isNegative: Bool
}

/// Nutrient target progress card for Watch Nutrition page 5.
struct WatchNutrientGoalRow: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var consumed: Int
    var goal: Int
    var unit: String
}

/// Full 5-page Nutrition snapshot synced from iPhone.
struct WatchNutritionDetail: Codable, Equatable, Hashable, Sendable {
    var score: Int?
    var unlockKcalThreshold: Int
    var consumedKcal: Int
    var goalKcal: Int
    var burnedKcal: Int
    var weeklyKcal7d: [Int]
    var fatG: Int
    var fatGoalG: Int
    var carbsG: Int
    var carbsGoalG: Int
    var proteinG: Int
    var proteinGoalG: Int
    var meals: [WatchMealSummary]
    var factors: [WatchFoodFactorRow]
    var nutrientGoals: [WatchNutrientGoalRow]
}

/// Daily journal habit item synced bidirectionally between iPhone & Watch.
struct WatchHabitSummary: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var emoji: String
    var title: String
    var isChecked: Bool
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
    var smartAlarm: WatchSmartAlarmConfig?
    var activeLightsOutEpoch: Double?
    var updatedAt: Date

    // Full Bevel-grade Apple Watch extended telemetry (100% optional & backward-compatible)
    var fullDateLabel: String? = nil
    var shortDateLabel: String? = nil
    var lastDaytimeHrvMs: Double? = nil
    var lastDaytimeHrBpm: Int? = nil
    var totalActiveDurationMin: Int? = nil
    var totalBurnedKcal: Int? = nil
    var hrZoneMinutes6: [Int]? = nil
    var activities: [WatchActivitySummary]? = nil
    var sleepDetail: WatchSleepDetail? = nil
    var stressCurve24h: [WatchSeriesPoint]? = nil
    var stressEvents24h: [WatchTimelineEventIcon]? = nil
    var stressHighMin: Int? = nil
    var stressMediumMin: Int? = nil
    var stressLowMin: Int? = nil
    var energyCurve24h: [WatchSeriesPoint]? = nil
    var energyRechargeSpans: [WatchSleepStageSlice]? = nil
    var energyChargedPct: Int? = nil
    var energyDrainedPct: Int? = nil
    var energyEvents24h: [WatchEnergyEventRow]? = nil
    var healthMetrics: [WatchHealthMetricDetail]? = nil
    var cardioLoad: WatchCardioLoadDetail? = nil
    var nutrition: WatchNutritionDetail? = nil
    var journalHabits: [WatchHabitSummary]? = nil
    var rhrAboveNormal: Bool? = nil
    var hrvDeltaDirection: String? = nil
    var syncSourceLabel: String? = nil
    var hrvSourceShortLabel: String? = nil
    var isMorningLockFinal: Bool? = nil
    var schemaVersion: Int = ImprovingWatchSnapshot.currentSchemaVersion

    static let currentSchemaVersion: Int = 2

    init(
        dateIso: String,
        dateLabel: String,
        strainPct: Int?,
        recoveryPct: Int?,
        sleepPct: Int?,
        energyPct: Int?,
        stressScore: Int?,
        hrvMs: Double?,
        restingHrBpm: Double?,
        sleepDurationText: String,
        sleepNeedText: String,
        optimalStrainLowPct: Int?,
        optimalStrainHighPct: Int?,
        caffeineCutoffText: String?,
        caloriesToday: Int,
        caloriesGoal: Int,
        waterGlassesToday: Int,
        waterGoalGlasses: Int,
        stepsCount: Int?,
        checkedHabitIds: [String],
        routines: [WatchRoutineSummary],
        maxHrBpm: Int,
        restingHrForZones: Double,
        smartAlarm: WatchSmartAlarmConfig? = nil,
        activeLightsOutEpoch: Double? = nil,
        updatedAt: Date,
        fullDateLabel: String? = nil,
        shortDateLabel: String? = nil,
        lastDaytimeHrvMs: Double? = nil,
        lastDaytimeHrBpm: Int? = nil,
        totalActiveDurationMin: Int? = nil,
        totalBurnedKcal: Int? = nil,
        hrZoneMinutes6: [Int]? = nil,
        activities: [WatchActivitySummary]? = nil,
        sleepDetail: WatchSleepDetail? = nil,
        stressCurve24h: [WatchSeriesPoint]? = nil,
        stressEvents24h: [WatchTimelineEventIcon]? = nil,
        stressHighMin: Int? = nil,
        stressMediumMin: Int? = nil,
        stressLowMin: Int? = nil,
        energyCurve24h: [WatchSeriesPoint]? = nil,
        energyRechargeSpans: [WatchSleepStageSlice]? = nil,
        energyChargedPct: Int? = nil,
        energyDrainedPct: Int? = nil,
        energyEvents24h: [WatchEnergyEventRow]? = nil,
        healthMetrics: [WatchHealthMetricDetail]? = nil,
        cardioLoad: WatchCardioLoadDetail? = nil,
        nutrition: WatchNutritionDetail? = nil,
        journalHabits: [WatchHabitSummary]? = nil,
        rhrAboveNormal: Bool? = nil,
        hrvDeltaDirection: String? = nil,
        syncSourceLabel: String? = nil,
        hrvSourceShortLabel: String? = nil,
        isMorningLockFinal: Bool? = nil,
        schemaVersion: Int = ImprovingWatchSnapshot.currentSchemaVersion
    ) {
        self.dateIso = dateIso
        self.dateLabel = dateLabel
        self.strainPct = strainPct
        self.recoveryPct = recoveryPct
        self.sleepPct = sleepPct
        self.energyPct = energyPct
        self.stressScore = stressScore
        self.hrvMs = hrvMs
        self.restingHrBpm = restingHrBpm
        self.sleepDurationText = sleepDurationText
        self.sleepNeedText = sleepNeedText
        self.optimalStrainLowPct = optimalStrainLowPct
        self.optimalStrainHighPct = optimalStrainHighPct
        self.caffeineCutoffText = caffeineCutoffText
        self.caloriesToday = caloriesToday
        self.caloriesGoal = caloriesGoal
        self.waterGlassesToday = waterGlassesToday
        self.waterGoalGlasses = waterGoalGlasses
        self.stepsCount = stepsCount
        self.checkedHabitIds = checkedHabitIds
        self.routines = routines
        self.maxHrBpm = maxHrBpm
        self.restingHrForZones = restingHrForZones
        self.smartAlarm = smartAlarm
        self.activeLightsOutEpoch = activeLightsOutEpoch
        self.updatedAt = updatedAt
        self.fullDateLabel = fullDateLabel
        self.shortDateLabel = shortDateLabel
        self.lastDaytimeHrvMs = lastDaytimeHrvMs
        self.lastDaytimeHrBpm = lastDaytimeHrBpm
        self.totalActiveDurationMin = totalActiveDurationMin
        self.totalBurnedKcal = totalBurnedKcal
        self.hrZoneMinutes6 = hrZoneMinutes6
        self.activities = activities
        self.sleepDetail = sleepDetail
        self.stressCurve24h = stressCurve24h
        self.stressEvents24h = stressEvents24h
        self.stressHighMin = stressHighMin
        self.stressMediumMin = stressMediumMin
        self.stressLowMin = stressLowMin
        self.energyCurve24h = energyCurve24h
        self.energyRechargeSpans = energyRechargeSpans
        self.energyChargedPct = energyChargedPct
        self.energyDrainedPct = energyDrainedPct
        self.energyEvents24h = energyEvents24h
        self.healthMetrics = healthMetrics
        self.cardioLoad = cardioLoad
        self.nutrition = nutrition
        self.journalHabits = journalHabits
        self.rhrAboveNormal = rhrAboveNormal
        self.hrvDeltaDirection = hrvDeltaDirection
        self.syncSourceLabel = syncSourceLabel
        self.hrvSourceShortLabel = hrvSourceShortLabel
        self.isMorningLockFinal = isMorningLockFinal
        self.schemaVersion = schemaVersion
    }

    enum CodingKeys: String, CodingKey {
        case dateIso, dateLabel, strainPct, recoveryPct, sleepPct, energyPct, stressScore
        case hrvMs, restingHrBpm, sleepDurationText, sleepNeedText
        case optimalStrainLowPct, optimalStrainHighPct, caffeineCutoffText
        case caloriesToday, caloriesGoal, waterGlassesToday, waterGoalGlasses
        case stepsCount, checkedHabitIds, routines, maxHrBpm, restingHrForZones
        case smartAlarm, activeLightsOutEpoch, updatedAt
        case fullDateLabel, shortDateLabel, lastDaytimeHrvMs, lastDaytimeHrBpm
        case totalActiveDurationMin, totalBurnedKcal, hrZoneMinutes6, activities
        case sleepDetail, stressCurve24h, stressEvents24h, stressHighMin, stressMediumMin, stressLowMin
        case energyCurve24h, energyRechargeSpans, energyChargedPct, energyDrainedPct, energyEvents24h
        case healthMetrics, cardioLoad, nutrition, journalHabits
        case rhrAboveNormal, hrvDeltaDirection, syncSourceLabel, hrvSourceShortLabel, isMorningLockFinal, schemaVersion
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dateIso = try c.decode(String.self, forKey: .dateIso)
        dateLabel = try c.decode(String.self, forKey: .dateLabel)
        strainPct = try c.decodeIfPresent(Int.self, forKey: .strainPct)
        recoveryPct = try c.decodeIfPresent(Int.self, forKey: .recoveryPct)
        sleepPct = try c.decodeIfPresent(Int.self, forKey: .sleepPct)
        energyPct = try c.decodeIfPresent(Int.self, forKey: .energyPct)
        stressScore = try c.decodeIfPresent(Int.self, forKey: .stressScore)
        hrvMs = try c.decodeIfPresent(Double.self, forKey: .hrvMs)
        restingHrBpm = try c.decodeIfPresent(Double.self, forKey: .restingHrBpm)
        sleepDurationText = try c.decodeIfPresent(String.self, forKey: .sleepDurationText) ?? "--"
        sleepNeedText = try c.decodeIfPresent(String.self, forKey: .sleepNeedText) ?? "8h 00m"
        optimalStrainLowPct = try c.decodeIfPresent(Int.self, forKey: .optimalStrainLowPct)
        optimalStrainHighPct = try c.decodeIfPresent(Int.self, forKey: .optimalStrainHighPct)
        caffeineCutoffText = try c.decodeIfPresent(String.self, forKey: .caffeineCutoffText)
        caloriesToday = try c.decodeIfPresent(Int.self, forKey: .caloriesToday) ?? 0
        caloriesGoal = try c.decodeIfPresent(Int.self, forKey: .caloriesGoal) ?? 2200
        waterGlassesToday = try c.decodeIfPresent(Int.self, forKey: .waterGlassesToday) ?? 0
        waterGoalGlasses = try c.decodeIfPresent(Int.self, forKey: .waterGoalGlasses) ?? 8
        stepsCount = try c.decodeIfPresent(Int.self, forKey: .stepsCount)
        checkedHabitIds = try c.decodeIfPresent([String].self, forKey: .checkedHabitIds) ?? []
        routines = try c.decodeIfPresent([WatchRoutineSummary].self, forKey: .routines) ?? []
        maxHrBpm = try c.decodeIfPresent(Int.self, forKey: .maxHrBpm) ?? 190
        restingHrForZones = try c.decodeIfPresent(Double.self, forKey: .restingHrForZones) ?? 55.0
        smartAlarm = try c.decodeIfPresent(WatchSmartAlarmConfig.self, forKey: .smartAlarm)
        activeLightsOutEpoch = try c.decodeIfPresent(Double.self, forKey: .activeLightsOutEpoch)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        fullDateLabel = try c.decodeIfPresent(String.self, forKey: .fullDateLabel)
        shortDateLabel = try c.decodeIfPresent(String.self, forKey: .shortDateLabel)
        lastDaytimeHrvMs = try c.decodeIfPresent(Double.self, forKey: .lastDaytimeHrvMs)
        lastDaytimeHrBpm = try c.decodeIfPresent(Int.self, forKey: .lastDaytimeHrBpm)
        totalActiveDurationMin = try c.decodeIfPresent(Int.self, forKey: .totalActiveDurationMin)
        totalBurnedKcal = try c.decodeIfPresent(Int.self, forKey: .totalBurnedKcal)
        hrZoneMinutes6 = try c.decodeIfPresent([Int].self, forKey: .hrZoneMinutes6)
        activities = try c.decodeIfPresent([WatchActivitySummary].self, forKey: .activities)
        sleepDetail = try c.decodeIfPresent(WatchSleepDetail.self, forKey: .sleepDetail)
        stressCurve24h = try c.decodeIfPresent([WatchSeriesPoint].self, forKey: .stressCurve24h)
        stressEvents24h = try c.decodeIfPresent([WatchTimelineEventIcon].self, forKey: .stressEvents24h)
        stressHighMin = try c.decodeIfPresent(Int.self, forKey: .stressHighMin)
        stressMediumMin = try c.decodeIfPresent(Int.self, forKey: .stressMediumMin)
        stressLowMin = try c.decodeIfPresent(Int.self, forKey: .stressLowMin)
        energyCurve24h = try c.decodeIfPresent([WatchSeriesPoint].self, forKey: .energyCurve24h)
        energyRechargeSpans = try c.decodeIfPresent([WatchSleepStageSlice].self, forKey: .energyRechargeSpans)
        energyChargedPct = try c.decodeIfPresent(Int.self, forKey: .energyChargedPct)
        energyDrainedPct = try c.decodeIfPresent(Int.self, forKey: .energyDrainedPct)
        energyEvents24h = try c.decodeIfPresent([WatchEnergyEventRow].self, forKey: .energyEvents24h)
        healthMetrics = try c.decodeIfPresent([WatchHealthMetricDetail].self, forKey: .healthMetrics)
        cardioLoad = try c.decodeIfPresent(WatchCardioLoadDetail.self, forKey: .cardioLoad)
        nutrition = try c.decodeIfPresent(WatchNutritionDetail.self, forKey: .nutrition)
        journalHabits = try c.decodeIfPresent([WatchHabitSummary].self, forKey: .journalHabits)
        rhrAboveNormal = try c.decodeIfPresent(Bool.self, forKey: .rhrAboveNormal)
        hrvDeltaDirection = try c.decodeIfPresent(String.self, forKey: .hrvDeltaDirection)
        syncSourceLabel = try c.decodeIfPresent(String.self, forKey: .syncSourceLabel)
        hrvSourceShortLabel = try c.decodeIfPresent(String.self, forKey: .hrvSourceShortLabel)
        isMorningLockFinal = try c.decodeIfPresent(Bool.self, forKey: .isMorningLockFinal)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
    }

    /// Progressively compacts dense time-series arrays if JSON size approaches WatchConnectivity's 65 KB `sendMessage` ceiling,
    /// ensuring real-time sync NEVER fails silently with `WCError.payloadTooLarge`.
    func compacted(maxBytes: Int = 50_000) -> ImprovingWatchSnapshot {
        let encoder = JSONEncoder()
        if let raw = try? encoder.encode(self), raw.count <= maxBytes {
            return self
        }
        func decimate<T>(_ items: [T], maxCount: Int) -> [T] {
            guard items.count > maxCount, maxCount >= 2 else { return items }
            var out: [T] = []
            out.reserveCapacity(maxCount)
            let lastIdx = items.count - 1
            for i in 0..<maxCount {
                let pos = Int((Double(i) * Double(lastIdx) / Double(maxCount - 1)).rounded())
                out.append(items[min(max(pos, 0), lastIdx)])
            }
            return out
        }
        var copy = self
        if let sc = copy.stressCurve24h { copy.stressCurve24h = decimate(sc, maxCount: 36) }
        if let ec = copy.energyCurve24h { copy.energyCurve24h = decimate(ec, maxCount: 36) }
        if var sd = copy.sleepDetail {
            sd.stages = decimate(sd.stages, maxCount: 44)
            copy.sleepDetail = sd
        }
        if var acts = copy.activities {
            acts = Array(acts.prefix(5)).map { act in
                var a = act
                a.hrCurvePoints = decimate(a.hrCurvePoints, maxCount: 18)
                a.routeCoords = decimate(a.routeCoords, maxCount: 18)
                a.splits = Array(a.splits.prefix(12))
                return a
            }
            copy.activities = acts
        }
        if let raw = try? encoder.encode(copy), raw.count <= maxBytes {
            return copy
        }
        if var acts = copy.activities {
            acts = Array(acts.prefix(3)).enumerated().map { idx, act in
                var a = act
                if idx > 0 { a.routeCoords = [] }
                a.hrCurvePoints = decimate(a.hrCurvePoints, maxCount: 12)
                a.splits = Array(a.splits.prefix(8))
                return a
            }
            copy.activities = acts
        }
        if let sc = copy.stressCurve24h { copy.stressCurve24h = decimate(sc, maxCount: 24) }
        if let ec = copy.energyCurve24h { copy.energyCurve24h = decimate(ec, maxCount: 24) }
        return copy
    }

    var isEmpty: Bool {
        strainPct == nil && recoveryPct == nil && sleepPct == nil && energyPct == nil && hrvMs == nil
    }

    func isFromSameCalendarDay(as now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !dateIso.isEmpty else { return false }
        let comps = calendar.dateComponents([.year, .month, .day], from: now)
        let todayIso = String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
        return dateIso == todayIso
    }

    func isStale(now: Date = Date()) -> Bool {
        if !isFromSameCalendarDay(as: now) { return true }
        return now.timeIntervalSince(updatedAt) > Self.stalenessThresholdSec
    }

    /// Compares all visible Watch metrics ignoring `updatedAt` so `WatchConnectivity` never wastes
    /// daily transfer budget when nothing user-visible actually changed.
    func visibleStateEquals(_ other: ImprovingWatchSnapshot) -> Bool {
        var lhs = self
        var rhs = other
        let epoch = Date(timeIntervalSince1970: 0)
        lhs.updatedAt = epoch
        rhs.updatedAt = epoch
        return lhs == rhs
    }

    /// Compares ONLY complication-visible metrics (ignoring water glasses, habits, workout RPE, and updatedAt)
    /// so local Watch quick-log taps don't burn watchOS WidgetKit's daily complication reload budget!
    func complicationStateEquals(_ other: ImprovingWatchSnapshot) -> Bool {
        dateIso == other.dateIso
            && strainPct == other.strainPct
            && recoveryPct == other.recoveryPct
            && sleepPct == other.sleepPct
            && energyPct == other.energyPct
            && stressScore == other.stressScore
            && optimalStrainLowPct == other.optimalStrainLowPct
            && optimalStrainHighPct == other.optimalStrainHighPct
            && caloriesToday == other.caloriesToday
            && caloriesGoal == other.caloriesGoal
            && nutrition?.score == other.nutrition?.score
            && nutrition?.consumedKcal == other.nutrition?.consumedKcal
            && nutrition?.fatG == other.nutrition?.fatG
            && nutrition?.carbsG == other.nutrition?.carbsG
            && nutrition?.proteinG == other.nutrition?.proteinG
            && stressCurve24h?.count == other.stressCurve24h?.count
            && energyCurve24h?.count == other.energyCurve24h?.count
            && smartAlarm == other.smartAlarm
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
        smartAlarm: WatchSmartAlarmConfig(
            enabled: true,
            targetHour: 7,
            targetMinute: 30,
            windowMinutes: 20,
            mode: .lightSleep,
            hapticProfile: .gentleRamp
        ),
        updatedAt: Date(),
        fullDateLabel: "Hoy",
        shortDateLabel: "Hoy",
        stressCurve24h: [
            WatchSeriesPoint(minuteOfDay: 0, value: 24),
            WatchSeriesPoint(minuteOfDay: 120, value: 18),
            WatchSeriesPoint(minuteOfDay: 240, value: 22),
            WatchSeriesPoint(minuteOfDay: 360, value: 30),
            WatchSeriesPoint(minuteOfDay: 480, value: 52),
            WatchSeriesPoint(minuteOfDay: 600, value: 44),
            WatchSeriesPoint(minuteOfDay: 720, value: 36),
            WatchSeriesPoint(minuteOfDay: 840, value: 60),
            WatchSeriesPoint(minuteOfDay: 960, value: 46),
            WatchSeriesPoint(minuteOfDay: 1080, value: 55),
            WatchSeriesPoint(minuteOfDay: 1140, value: 42),
            WatchSeriesPoint(minuteOfDay: 1200, value: 49),
            WatchSeriesPoint(minuteOfDay: 1260, value: 38),
            WatchSeriesPoint(minuteOfDay: 1320, value: 49)
        ],
        stressEvents24h: [
            WatchTimelineEventIcon(id: "p_sleep", minuteOfDay: 210, endMinuteOfDay: 450, kind: "sleep", symbolName: "moon.stars.fill")
        ],
        energyCurve24h: [
            WatchSeriesPoint(minuteOfDay: 0, value: 36),
            WatchSeriesPoint(minuteOfDay: 180, value: 58),
            WatchSeriesPoint(minuteOfDay: 420, value: 84),
            WatchSeriesPoint(minuteOfDay: 660, value: 66),
            WatchSeriesPoint(minuteOfDay: 900, value: 54),
            WatchSeriesPoint(minuteOfDay: 1140, value: 38),
            WatchSeriesPoint(minuteOfDay: 1320, value: 28)
        ],
        energyRechargeSpans: [
            WatchSleepStageSlice(stage: "charge", startFrac: 0.0, endFrac: 0.30)
        ],
        nutrition: WatchNutritionDetail(
            score: 58,
            unlockKcalThreshold: 630,
            consumedKcal: 1650,
            goalKcal: 2100,
            burnedKcal: 1880,
            weeklyKcal7d: [1950, 1780, 1920, 1680, 1890, 2050, 1650],
            fatG: 48,
            fatGoalG: 70,
            carbsG: 145,
            carbsGoalG: 210,
            proteinG: 112,
            proteinGoalG: 150,
            meals: [],
            factors: [],
            nutrientGoals: []
        ),
        schemaVersion: ImprovingWatchSnapshot.currentSchemaVersion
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
        let previous = reloadWidgets ? load() : nil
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
        if let prev = previous, prev.complicationStateEquals(snapshot) {
            return
        }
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
