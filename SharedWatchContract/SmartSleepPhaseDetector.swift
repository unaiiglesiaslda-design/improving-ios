import Foundation

// MARK: - Smart Alarm Schedule & Biometric Light-Sleep Phase Detector (Pure Foundation, Shared by Watch & Tests)

/// Resolved concrete wake window & watchOS `WKExtendedRuntimeSession` launch date.
struct SmartAlarmWindowSchedule: Equatable, Sendable {
    /// Exact time watchOS should wake the app via `WKExtendedRuntimeSession.start(at:)`.
    /// For smart windows (10..30 min) this equals `windowStartDate`.
    /// For exact alarms (`windowMinutes == 0`) this is 60s before `targetWakeDate` so haptics fire right on time.
    let sessionStartDate: Date
    let windowStartDate: Date
    let targetWakeDate: Date
    let effectiveWindowMinutes: Int
    let withinWatch36hHorizon: Bool
}

/// Compact 15-second wrist actigraphy summary derived from 3-axis accelerometer samples (`CMMotionManager`).
struct SmartMotionEpoch: Equatable, Sendable {
    let timestamp: Date
    /// Mean Euclidean Norm Minus One (g): `mean(max(sqrt(x^2 + y^2 + z^2) - 1, 0))`.
    let enmoG: Double
    /// Peak dynamic acceleration deviation from 1g across the epoch.
    let peakDeltaG: Double
    /// Fraction [0...1] of samples with `|norm - 1| >= 0.020 g`.
    let activeSampleFraction: Double

    /// Normalized actigraphy wakefulness score [0...1]:
    /// - Deep sleep (SWS): ENMO < 0.008g, peak < 0.03g -> ~0.0...0.15
    /// - Light sleep / postural shift: ENMO 0.022..0.065g, sustained micro-motion -> 0.45...0.85
    /// - Micro-awakening / active wrist move: ENMO > 0.075g or peak > 0.18g -> 0.85...1.0
    var motionScore: Double {
        let enmoComponent = min(max((enmoG - 0.007) / 0.065, 0.0), 1.0)
        let peakComponent = min(max((peakDeltaG - 0.028) / 0.160, 0.0), 1.0)
        let fracComponent = min(max((activeSampleFraction - 0.04) / 0.42, 0.0), 1.0)
        return min(max(0.50 * enmoComponent + 0.30 * peakComponent + 0.20 * fracComponent, 0.0), 1.0)
    }

    static func summarizeAccelerometerSamples(
        _ samples: [(x: Double, y: Double, z: Double)],
        timestamp: Date = Date()
    ) -> SmartMotionEpoch {
        guard !samples.isEmpty else {
            return SmartMotionEpoch(timestamp: timestamp, enmoG: 0, peakDeltaG: 0, activeSampleFraction: 0)
        }
        var enmoSum = 0.0
        var peakDelta = 0.0
        var activeCount = 0
        for s in samples {
            let norm = sqrt(s.x * s.x + s.y * s.y + s.z * s.z)
            let absDelta = abs(norm - 1.0)
            enmoSum += max(norm - 1.0, 0.0)
            if absDelta > peakDelta { peakDelta = absDelta }
            if absDelta >= 0.020 { activeCount += 1 }
        }
        let n = Double(samples.count)
        return SmartMotionEpoch(
            timestamp: timestamp,
            enmoG: enmoSum / n,
            peakDeltaG: peakDelta,
            activeSampleFraction: Double(activeCount) / n
        )
    }
}

/// Output of each 15-second Smart Alarm evaluation step.
struct SmartWakeEvaluation: Equatable, Sendable {
    let shouldTrigger: Bool
    let reason: WatchSmartAlarmTriggerReason?
    let lightSleepScore: Double
    let adaptiveThreshold: Double
    let windowProgress: Double
    let motionScore: Double
    let hrElevationBpm: Double?
}

/// Pure, deterministic Smart Alarm scheduling + sensor fusion light-sleep detector + progressive haptic ramp.
/// Compiled identically in `ImprovingWatch` (runtime) and `ImprovingTests` (CI verification).
enum SmartWakeEngine {
    /// watchOS caps schedulable `WKExtendedRuntimeSession` (`alarm`) at 36 hours ahead and ~30 min runtime.
    static let maxWatchHorizonSeconds: TimeInterval = 36 * 3600
    static let maxWatchWindowMinutes: Int = 30
    /// Reserve >= 5 min inside watchOS's 30-min runtime ceiling so repeating wake haptics always run at targetWakeDate.
    static let maxWatchMonitoringLeadMinutes: Int = 25
    static let exactAlarmLeadSeconds: TimeInterval = 60

    /// Computes the next upcoming Smart Alarm schedule respecting weekday filters, midnight crossing,
    /// and watchOS's 30-min runtime / 36-hour scheduling limits.
    static func computeNextSchedule(
        config: WatchSmartAlarmConfig,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> SmartAlarmWindowSchedule? {
        let winMin = config.effectiveWindowMinutes
        let allowedDays = Set(config.weekdays.filter { (1...7).contains($0) })
        let todayStart = calendar.startOfDay(for: now)

        for offset in 0...7 {
            guard let candidateDay = calendar.date(byAdding: .day, value: offset, to: todayStart) else { continue }
            if !allowedDays.isEmpty {
                let wd = calendar.component(.weekday, from: candidateDay)
                if !allowedDays.contains(wd) { continue }
            }
            var comps = calendar.dateComponents([.year, .month, .day], from: candidateDay)
            comps.hour = min(max(config.targetHour, 0), 23)
            comps.minute = min(max(config.targetMinute, 0), 59)
            comps.second = 0
            guard let targetDate = calendar.date(from: comps) else { continue }
            // Must be strictly in the future (at least 30s ahead so session can arm cleanly)
            guard targetDate > now.addingTimeInterval(30) else { continue }

            let rawWindowStart = targetDate.addingTimeInterval(-TimeInterval(winMin * 60))
            let rawSessionStart: Date
            if winMin > 0 {
                let leadMin = min(winMin, maxWatchMonitoringLeadMinutes)
                rawSessionStart = targetDate.addingTimeInterval(-TimeInterval(leadMin * 60))
            } else {
                rawSessionStart = targetDate.addingTimeInterval(-exactAlarmLeadSeconds)
            }
            // If we are already inside the wake window when user taps "Arm", clamp start to now + 2s
            let clampedSessionStart = max(rawSessionStart, now.addingTimeInterval(2))
            let withinHorizon = clampedSessionStart.timeIntervalSince(now) <= maxWatchHorizonSeconds
            return SmartAlarmWindowSchedule(
                sessionStartDate: clampedSessionStart,
                windowStartDate: rawWindowStart,
                targetWakeDate: targetDate,
                effectiveWindowMinutes: winMin,
                withinWatch36hHorizon: withinHorizon
            )
        }
        return nil
    }

    /// Adaptive light-sleep detection threshold across normalized window progress `p` in `[0, 1]`:
    /// - Early window (`0.0..0.5`): strict (`0.76 -> 0.54`) so a single twitch never steals 25 min of deep sleep.
    /// - Mid window (`0.5..0.85`): prime transition zone (`0.54 -> 0.38`).
    /// - Late window (`0.85..1.0`): gentle exit (`0.38 -> 0.28`) before the guaranteed hard deadline.
    static func adaptiveLightSleepThreshold(progress: Double) -> Double {
        let p = min(max(progress, 0.0), 1.0)
        if p < 0.50 {
            return 0.76 - 0.22 * (p / 0.50)
        } else if p < 0.85 {
            return 0.54 - 0.16 * ((p - 0.50) / 0.35)
        } else {
            return 0.38 - 0.10 * ((p - 0.85) / 0.15)
        }
    }

    /// Progressive silent haptic escalation step for `WKExtendedRuntimeSession.notifyUser(repeatHandler:)`:
    /// - tier 0: soft gentle wake pulse (`.directionUp`)
    /// - tier 1: medium wake tap (`.notification`)
    /// - tier 2: firm unmistakable wake tap (`.retry`)
    static func hapticRampStep(
        elapsedSeconds: Double,
        profile: WatchSmartAlarmHapticProfile
    ) -> (tier: Int, intervalSeconds: TimeInterval) {
        let t = max(elapsedSeconds, 0.0)
        switch profile {
        case .gentleRamp:
            if t < 12.0 { return (0, 3.0) }
            if t < 28.0 { return (1, 2.0) }
            return (2, 1.2)
        case .soft:
            return (0, 2.8)
        case .standard:
            if t < 10.0 { return (1, 2.2) }
            return (2, 1.3)
        case .strong:
            return (2, 1.0)
        }
    }

    // MARK: - Exact Lights-Out & Sleep Latency Engine (Bevel-Grade Time to Fall Asleep)

    /// Maps any "Lights Out / Going to Sleep" timestamp to the ISO date of the morning the user wakes up:
    /// - >= 17:00 (e.g. 23:15 on Dec 1) -> tomorrow (`2026-12-02`)
    /// - < 12:00 (e.g. 01:40 AM on Dec 2) -> today (`2026-12-02`)
    static func wakeDateIso(forLightsOut date: Date, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: date)
        let baseDay = calendar.startOfDay(for: date)
        let wakeDay: Date
        if hour >= 17 {
            wakeDay = calendar.date(byAdding: .day, value: 1, to: baseDay) ?? baseDay
        } else {
            wakeDay = baseDay
        }
        let c = calendar.dateComponents([.year, .month, .day], from: wakeDay)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    /// Resolved sleep latency combining explicit "Lights Out" timestamp (Watch / iPhone / Sleep Focus shortcut)
    /// against Apple Watch's first real asleep epoch, with physiological sanity guards (0...150 min) and
    /// fallback to HealthKit `inBed` when no explicit lights-out was tapped.
    struct ResolvedSleepLatency: Equatable, Sendable {
        let lightsOutDate: Date
        let asleepStartDate: Date
        let latencyMinutes: Int
        let isExplicitLightsOut: Bool
        let sourceLabel: String
    }

    static func resolveSleepLatency(
        explicitLightsOutDate: Date?,
        asleepStartDate: Date,
        healthKitInBedStartDate: Date? = nil,
        healthKitFallbackLatencyMinutes: Int? = nil,
        ambientLightsOutDate: Date? = nil
    ) -> ResolvedSleepLatency? {
        // 1. Prefer explicit "Lights Out / Bedtime" marker when physiologically coherent (0...150 min before asleepStart)
        if let lo = explicitLightsOutDate {
            let deltaSec = asleepStartDate.timeIntervalSince(lo)
            // Allow up to 2 min clock/stage quantization tolerance when user falls asleep almost instantaneously
            if deltaSec >= -120.0 && deltaSec <= 150.0 * 60.0 {
                let latMin = min(max(Int((max(deltaSec, 0.0) / 60.0).rounded()), 0), 150)
                let effectiveLo = min(lo, asleepStartDate)
                return ResolvedSleepLatency(
                    lightsOutDate: effectiveLo,
                    asleepStartDate: asleepStartDate,
                    latencyMinutes: latMin,
                    isExplicitLightsOut: true,
                    sourceLabel: "Luces apagadas"
                )
            }
        }

        // 2. WHOOP 4.0 ambient light sensor auto-detected lights-out transition (2...90 min before asleepStart)
        if let ambLo = ambientLightsOutDate {
            let deltaSec = asleepStartDate.timeIntervalSince(ambLo)
            if deltaSec >= 120.0 && deltaSec <= 90.0 * 60.0 {
                let latMin = min(max(Int((deltaSec / 60.0).rounded()), 2), 90)
                return ResolvedSleepLatency(
                    lightsOutDate: ambLo,
                    asleepStartDate: asleepStartDate,
                    latencyMinutes: latMin,
                    isExplicitLightsOut: false,
                    sourceLabel: "Luz ambiental WHOOP"
                )
            }
        }

        // 3. Fallback to Apple Health native `inBed` start if available and coherent
        if let ib = healthKitInBedStartDate {
            let deltaSec = asleepStartDate.timeIntervalSince(ib)
            if deltaSec >= 0.0 && deltaSec <= 120.0 * 60.0 {
                let latMin = min(max(Int((deltaSec / 60.0).rounded()), 0), 120)
                return ResolvedSleepLatency(
                    lightsOutDate: ib,
                    asleepStartDate: asleepStartDate,
                    latencyMinutes: latMin,
                    isExplicitLightsOut: false,
                    sourceLabel: "Apple Salud"
                )
            }
        }

        if let hkLat = healthKitFallbackLatencyMinutes, (0...120).contains(hkLat) {
            return ResolvedSleepLatency(
                lightsOutDate: asleepStartDate.addingTimeInterval(-Double(hkLat * 60)),
                asleepStartDate: asleepStartDate,
                latencyMinutes: hkLat,
                isExplicitLightsOut: false,
                sourceLabel: "Apple Salud"
            )
        }

        return nil
    }
}

/// Stateful light-sleep detector executed inside `WatchSmartAlarmManager` every 15 seconds during the wake window.
struct SmartSleepPhaseDetector: Sendable {
    let config: WatchSmartAlarmConfig
    let schedule: SmartAlarmWindowSchedule
    private(set) var baselineSleepingHrBpm: Double
    private var recentMotionScores: [Double] = []
    private var recentNocturnalHr: [Double] = []
    private var consecutiveLightEpochs: Int = 0
    private(set) var maxObservedMotionG: Double = 0.0

    init(
        config: WatchSmartAlarmConfig,
        schedule: SmartAlarmWindowSchedule,
        baselineSleepingHrBpm: Double
    ) {
        self.config = config
        self.schedule = schedule
        self.baselineSleepingHrBpm = (35.0...95.0).contains(baselineSleepingHrBpm) ? baselineSleepingHrBpm : 55.0
    }

    /// Seeds nocturnal baseline HR from recent HealthKit samples collected over the last 60–90 minutes before the window.
    mutating func ingestPreWindowNocturnalHrSamples(_ bpmSamples: [Double]) {
        let valid = bpmSamples.filter { (34.0...105.0).contains($0) && $0.isFinite }
        guard !valid.isEmpty else { return }
        recentNocturnalHr = Array(valid.suffix(24))
        let sorted = recentNocturnalHr.sorted()
        // 30th percentile approximates true deep-sleep HR floor better than mean (which includes REM peaks)
        let idx = min(max(Int(Double(sorted.count - 1) * 0.30), 0), sorted.count - 1)
        baselineSleepingHrBpm = sorted[idx]
    }

    mutating func evaluate(
        now: Date,
        motionEpoch: SmartMotionEpoch,
        recentHrBpm: Double? = nil,
        hrSampleAgeSeconds: Double? = nil,
        estimatedAsleepMinutes: Int? = nil
    ) -> SmartWakeEvaluation {
        if motionEpoch.peakDeltaG > maxObservedMotionG {
            maxObservedMotionG = motionEpoch.peakDeltaG
        }

        let totalWindowSec = max(schedule.targetWakeDate.timeIntervalSince(schedule.windowStartDate), 1.0)
        let progress = min(max(now.timeIntervalSince(schedule.windowStartDate) / totalWindowSec, 0.0), 1.0)
        let threshold = SmartWakeEngine.adaptiveLightSleepThreshold(progress: progress)

        // Compute smoothed motion score across last 2 epochs to reject single-beat wrist bumps
        let rawMotion = motionEpoch.motionScore
        recentMotionScores.append(rawMotion)
        if recentMotionScores.count > 4 { recentMotionScores.removeFirst() }
        let smoothedMotion: Double = {
            if recentMotionScores.count >= 2 {
                let prev = recentMotionScores[recentMotionScores.count - 2]
                return 0.65 * rawMotion + 0.35 * prev
            }
            return rawMotion
        }()

        // Compute HR elevation relative to nocturnal deep-sleep HR floor (only if HR sample is fresh <= 8 min)
        var hrElevation: Double? = nil
        var hrScore: Double? = nil
        if let hr = recentHrBpm, (34.0...140.0).contains(hr), (hrSampleAgeSeconds ?? 0) <= 480.0 {
            let delta = hr - baselineSleepingHrBpm
            hrElevation = delta
            hrScore = min(max((delta - 1.5) / 7.5, 0.0), 1.0)
            // Keep adapting floor downward slowly if user drops even deeper during early window
            if delta < -1.0 && rawMotion < 0.12 {
                baselineSleepingHrBpm = 0.85 * baselineSleepingHrBpm + 0.15 * hr
            }
        }

        let fusedScore: Double
        if let hs = hrScore {
            fusedScore = min(max(0.62 * smoothedMotion + 0.38 * hs, 0.0), 1.0)
        } else {
            fusedScore = smoothedMotion
        }

        // 1. Absolute guaranteed hard deadline (NEVER oversleep past targetWakeDate!)
        if now >= schedule.targetWakeDate {
            let reason: WatchSmartAlarmTriggerReason = config.mode == .exactTime ? .exactTime : .hardDeadline
            return SmartWakeEvaluation(
                shouldTrigger: true,
                reason: reason,
                lightSleepScore: fusedScore,
                adaptiveThreshold: threshold,
                windowProgress: 1.0,
                motionScore: smoothedMotion,
                hrElevationBpm: hrElevation
            )
        }

        // 2. Never trigger before wake window opens (e.g. during exact-alarm 60s warm-up)
        if now < schedule.windowStartDate || config.mode == .exactTime || config.effectiveWindowMinutes == 0 {
            return SmartWakeEvaluation(
                shouldTrigger: false,
                reason: nil,
                lightSleepScore: fusedScore,
                adaptiveThreshold: threshold,
                windowProgress: progress,
                motionScore: smoothedMotion,
                hrElevationBpm: hrElevation
            )
        }

        // 3. WHOOP-inspired Sleep Goal mode: wake once sleepNeedMinutes is reached & user isn't in deep SWS
        if config.mode == .sleepGoal, let asleep = estimatedAsleepMinutes, asleep >= config.sleepNeedMinutes {
            if fusedScore >= 0.34 || progress >= 0.50 {
                return SmartWakeEvaluation(
                    shouldTrigger: true,
                    reason: .sleepGoalReached,
                    lightSleepScore: fusedScore,
                    adaptiveThreshold: threshold,
                    windowProgress: progress,
                    motionScore: smoothedMotion,
                    hrElevationBpm: hrElevation
                )
            }
        }

        // 4. Bevel-inspired Light Sleep detection with consecutive-epoch hysteresis in early window
        if fusedScore >= threshold {
            consecutiveLightEpochs += 1
        } else {
            consecutiveLightEpochs = 0
        }

        let requiredConsecutive = (progress < 0.50 && rawMotion < 0.85) ? 2 : 1
        if consecutiveLightEpochs >= requiredConsecutive {
            let hrHelped = (hrScore ?? 0.0) >= 0.25
            let reason: WatchSmartAlarmTriggerReason = hrHelped ? .lightSleepMotionAndHr : .lightSleepMotion
            return SmartWakeEvaluation(
                shouldTrigger: true,
                reason: reason,
                lightSleepScore: fusedScore,
                adaptiveThreshold: threshold,
                windowProgress: progress,
                motionScore: smoothedMotion,
                hrElevationBpm: hrElevation
            )
        }

        return SmartWakeEvaluation(
            shouldTrigger: false,
            reason: nil,
            lightSleepScore: fusedScore,
            adaptiveThreshold: threshold,
            windowProgress: progress,
            motionScore: smoothedMotion,
            hrElevationBpm: hrElevation
        )
    }

    /// Heart-rate-only light-sleep detector for BLE HR-push wearables without raw accelerometer streams
    /// (e.g. Amazfit Helio Strap over BLE `0x180D`). Uses autonomic HR elevation above the nocturnal deep-sleep
    /// floor (`30th percentile`) with 2-epoch consecutive hysteresis in the early wake window and a guaranteed deadline.
    mutating func evaluateHeartRateOnly(
        now: Date,
        recentHrBpm: Double?,
        hrSampleAgeSeconds: Double? = nil,
        estimatedAsleepMinutes: Int? = nil
    ) -> SmartWakeEvaluation {
        let totalWindowSec = max(schedule.targetWakeDate.timeIntervalSince(schedule.windowStartDate), 1.0)
        let progress = min(max(now.timeIntervalSince(schedule.windowStartDate) / totalWindowSec, 0.0), 1.0)
        let threshold = SmartWakeEngine.adaptiveLightSleepThreshold(progress: progress)

        var hrElevation: Double? = nil
        var hrScore: Double = 0.0
        if let hr = recentHrBpm, (34.0...140.0).contains(hr), (hrSampleAgeSeconds ?? 0) <= 300.0 {
            let delta = hr - baselineSleepingHrBpm
            hrElevation = delta
            // Smooth autonomic arousal score: +2.0 bpm starts rising, +10.0 bpm reaches 1.0
            hrScore = min(max((delta - 2.0) / 8.0, 0.0), 1.0)
            // Adapt deep-sleep floor downward slowly if user drops even deeper during early window
            if delta < -1.0 && progress < 0.35 {
                baselineSleepingHrBpm = 0.88 * baselineSleepingHrBpm + 0.12 * hr
            }
        }

        // 1. Absolute guaranteed hard deadline (NEVER oversleep past targetWakeDate!)
        if now >= schedule.targetWakeDate {
            let reason: WatchSmartAlarmTriggerReason = config.mode == .exactTime ? .exactTime : .hardDeadline
            return SmartWakeEvaluation(
                shouldTrigger: true,
                reason: reason,
                lightSleepScore: hrScore,
                adaptiveThreshold: threshold,
                windowProgress: 1.0,
                motionScore: 0.0,
                hrElevationBpm: hrElevation
            )
        }

        // 2. Never trigger before wake window opens
        if now < schedule.windowStartDate || config.mode == .exactTime || config.effectiveWindowMinutes == 0 {
            return SmartWakeEvaluation(
                shouldTrigger: false,
                reason: nil,
                lightSleepScore: hrScore,
                adaptiveThreshold: threshold,
                windowProgress: progress,
                motionScore: 0.0,
                hrElevationBpm: hrElevation
            )
        }

        // 3. Sleep Goal mode: wake once sleepNeedMinutes is satisfied and HR is out of deep-sleep floor
        if config.mode == .sleepGoal, let asleep = estimatedAsleepMinutes, asleep >= config.sleepNeedMinutes {
            if hrScore >= 0.30 || progress >= 0.50 {
                return SmartWakeEvaluation(
                    shouldTrigger: true,
                    reason: .sleepGoalReached,
                    lightSleepScore: hrScore,
                    adaptiveThreshold: threshold,
                    windowProgress: progress,
                    motionScore: 0.0,
                    hrElevationBpm: hrElevation
                )
            }
        }

        // 4. Autonomic Light-Sleep detection via sustained HR lift above deep-sleep nadir
        if hrScore >= threshold {
            consecutiveLightEpochs += 1
        } else {
            consecutiveLightEpochs = 0
        }

        let requiredConsecutive = progress < 0.60 ? 2 : 1
        if consecutiveLightEpochs >= requiredConsecutive {
            return SmartWakeEvaluation(
                shouldTrigger: true,
                reason: .lightSleepMotionAndHr,
                lightSleepScore: hrScore,
                adaptiveThreshold: threshold,
                windowProgress: progress,
                motionScore: 0.0,
                hrElevationBpm: hrElevation
            )
        }

        return SmartWakeEvaluation(
            shouldTrigger: false,
            reason: nil,
            lightSleepScore: hrScore,
            adaptiveThreshold: threshold,
            windowProgress: progress,
            motionScore: 0.0,
            hrElevationBpm: hrElevation
        )
    }
}
