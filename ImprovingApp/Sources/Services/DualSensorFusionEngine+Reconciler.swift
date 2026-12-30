import Foundation
import AppleWatchReader
import WhoopProtocol

// MARK: - M2 Single Pure, Commutative, Idempotent Dual-Sensor Reconciler (WatchRaw + WhoopRaw -> RealBiometricDaySummary)

extension DualSensorFusionEngine {

    struct ReconcileConfig {
        let profile: UserPhysiologyProfile
        let fusionMode: DualSensorFusionMode
        let hrvMethod: HRVCalculationMethod
        let cycleSettings: CycleTrackingSettings
        let strengthLogs: [StrengthLoggedSet]
        let manualNapMinutesByDate: [String: Int]
        let lightsOutByWakeDate: [String: Double]
        let autoNapDetectionEnabled: Bool
        let requireNapConfirmation: Bool
        let autoWhoopWorkoutDetectionEnabled: Bool
        let autoHelioWorkoutDetectionEnabled: Bool
        let todayHeatStressLevel: Int
        let clockDriftSeconds: Int
        let calendar: Calendar
        let autoSensorModeSwitchingEnabled: Bool
        let isManualFusionModeOverride: Bool
        let isWhoopOffloadInFlight: Bool
        let bypassMorningLock: Bool
        let nowEpoch: Double
        let whoopPlacement: WhoopEffectivePlacement
        let deletedWorkoutIds: Set<String>
        let deletedWorkoutExclusions: [DeletedWorkoutExclusion]

        init(
            profile: UserPhysiologyProfile,
            fusionMode: DualSensorFusionMode,
            hrvMethod: HRVCalculationMethod,
            cycleSettings: CycleTrackingSettings = CycleTrackingSettings(),
            strengthLogs: [StrengthLoggedSet] = [],
            manualNapMinutesByDate: [String: Int] = [:],
            lightsOutByWakeDate: [String: Double] = [:],
            autoNapDetectionEnabled: Bool = true,
            requireNapConfirmation: Bool = true,
            autoWhoopWorkoutDetectionEnabled: Bool = false,
            autoHelioWorkoutDetectionEnabled: Bool = true,
            todayHeatStressLevel: Int = 0,
            clockDriftSeconds: Int = 0,
            calendar: Calendar = .current,
            autoSensorModeSwitchingEnabled: Bool = false,
            isManualFusionModeOverride: Bool = true,
            isWhoopOffloadInFlight: Bool = false,
            bypassMorningLock: Bool = false,
            nowEpoch: Double = Date().timeIntervalSince1970,
            whoopPlacement: WhoopEffectivePlacement = .wrist,
            deletedWorkoutIds: Set<String> = [],
            deletedWorkoutExclusions: [DeletedWorkoutExclusion] = []
        ) {
            self.profile = profile
            self.fusionMode = fusionMode
            self.hrvMethod = hrvMethod
            self.cycleSettings = cycleSettings
            self.strengthLogs = strengthLogs
            self.manualNapMinutesByDate = manualNapMinutesByDate
            self.lightsOutByWakeDate = lightsOutByWakeDate
            self.autoNapDetectionEnabled = autoNapDetectionEnabled
            self.requireNapConfirmation = requireNapConfirmation
            self.autoWhoopWorkoutDetectionEnabled = autoWhoopWorkoutDetectionEnabled
            self.autoHelioWorkoutDetectionEnabled = autoHelioWorkoutDetectionEnabled
            self.todayHeatStressLevel = todayHeatStressLevel
            self.clockDriftSeconds = clockDriftSeconds
            self.calendar = calendar
            self.autoSensorModeSwitchingEnabled = autoSensorModeSwitchingEnabled
            self.isManualFusionModeOverride = isManualFusionModeOverride
            self.isWhoopOffloadInFlight = isWhoopOffloadInFlight
            self.bypassMorningLock = bypassMorningLock
            self.nowEpoch = nowEpoch
            self.whoopPlacement = whoopPlacement
            self.deletedWorkoutIds = deletedWorkoutIds
            self.deletedWorkoutExclusions = deletedWorkoutExclusions
        }
    }

    /// Robust 30-night trimmed nocturnal skin-temperature baseline (matching Zepp / OpenStrap / Apple Watch):
    /// filters out fever or loose-strap outlier nights (`|t - median| > 1.0 °C` once `>= 4` nights exist)
    /// and averages the clean core so seasonal drift (60d) and single cold/warm outliers never bias deltas!
    static func computeCleanTempBaseline(pool: [Double], windowSize: Int = 30) -> Double? {
        let recent = Array(pool.suffix(max(windowSize, 1))).filter { $0.isFinite && (29.5...41.0).contains($0) }
        guard !recent.isEmpty else { return nil }
        let cleaned: [Double] = {
            guard recent.count >= 4, let med = WhoopPhysiologyEngine.robustMedian(recent) else { return recent }
            let kept = recent.filter { abs($0 - med) <= 1.0 }
            return kept.count >= max(3, recent.count / 2) ? kept : recent
        }()
        return cleaned.reduce(0.0, +) / Double(cleaned.count)
    }

    /// **Single Authoritative Reconciler** over immutable `watchRawByDate` + `whoopCacheByDate` + preserved manual user records.
    ///
    /// Guarantees:
    /// 1. **Commutativity**: `reconcile(Watch then WHOOP) == reconcile(WHOOP then Watch)` byte-for-byte.
    /// 2. **Idempotence**: repeated Apple Health openings produce 0.00 drift across Sleep, HRV, RHR, Recovery, Stress, Energy, and Naps.
    /// 3. **Baseline Isolation**: 5 isolated HRV pools + 2 isolated RHR pools (WHOOP BLE vs Watch) + personal daytime RMSSD WHOOP baseline.
    /// 4. **Unified M1 + M3 Integration**: runs `NapDetectionEngine`, Stress v3, and Body Battery v3 (with real NEAT steps/kcal/motion) in one pass!
    static func reconcileHistory(
        watchRawByDate: [String: WatchRawDaySnapshot],
        whoopCacheByDate: [String: WhoopBleDailySensorCache],
        existingHistory: [String: RealBiometricDaySummary],
        config: ReconcileConfig
    ) -> [String: RealBiometricDaySummary] {
        let cal = config.calendar
        let activeMethod = config.hrvMethod

        // Union ALL known calendar dates (WatchRaw + WhoopCache + evening carry-over wake dates + existing legacy/manual days)
        var allDates = Set<String>()
        allDates.formUnion(watchRawByDate.keys)
        allDates.formUnion(whoopCacheByDate.keys)
        allDates.formUnion(existingHistory.keys)
        let todayStartDate = cal.startOfDay(for: Date(timeIntervalSince1970: config.nowEpoch))
        let todayIso = AppFormatters.isoDayString(from: todayStartDate, calendar: cal)
        for iso in whoopCacheByDate.keys {
            if let dt = AppFormatters.parseIsoDay(iso, calendar: cal),
               let nextDt = cal.date(byAdding: .day, value: 1, to: dt),
               nextDt <= todayStartDate,
               whoopCacheByDate[iso]?.binsByMinute.keys.contains(where: { $0 >= 19 * 60 }) == true {
                allDates.insert(AppFormatters.isoDayString(from: nextDt, calendar: cal))
            }
        }
        let sortedIsos = allDates.sorted()
        guard !sortedIsos.isEmpty else { return existingHistory }
        let recentWatchSleepCount = watchRawByDate.values.filter(\.hasPrimaryWatchSleep).count
        let hasRecentWatchSleepHistory = recentWatchSleepCount >= 2

        // Precompute personal physiological norms, peak HR, 1RM map & cross-device calibrations
        let observedPeak = WhoopPhysiologyEngine.computeObservedPeakHrBpm(
            history: Array(existingHistory.values),
            profile: config.profile
        )
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(
            profile: config.profile,
            observedPeakHrBpm: observedPeak
        )
        let maxHr = Double(norms.maxHrBpm)
        let popRhr = norms.restingHrExpected
        let popResp = (norms.respLowRpm + norms.respHighRpm) / 2.0
        let learnedBaseSleepMin = WhoopPhysiologyEngine.computeLearnedBaseSleepMinutes(
            history: Array(existingHistory.values),
            fallbackMinutes: Int((norms.sleepTargetHours * 60.0).rounded())
        )
        let whoop4Anchor = computePerDeviceWhoop4SkinTempAnchor(cache: whoopCacheByDate)
        let whoop4TempCal = WhoopPhysiologyEngine.calibrateWhoop4TempAgainstWatch(history: existingHistory, cache: whoopCacheByDate)
        let whoopRhrBiasCal = WhoopPhysiologyEngine.calibrateWhoopRhrBiasAgainstWatch(history: existingHistory, cache: whoopCacheByDate)

        var histBest1RM: [String: Double] = [:]
        for s in config.strengthLogs where s.completed && s.weightKg > 0 && s.reps > 0 {
            let k = s.exercise.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let e1rm = s.weightKg * (1.0 + Double(s.reps) / 30.0)
            if e1rm > (histBest1RM[k] ?? 0) { histBest1RM[k] = e1rm }
        }

        // Strictly isolated causal rolling baselines (6 HRV pools incl. Helio RMSSD + 3 RHR pools + 2 daytime HRV pools!)
        var priorLnHrvWhoopBle: [Double] = []
        var priorLnHrvHelio: [Double] = []
        var priorLnHrvWhoopWatch: [Double] = []
        var priorLnHrvWhoopHighDensity: [Double] = []
        var priorLnHrvBevel: [Double] = []
        var priorLnHrvBevelHighDensity: [Double] = []
        var priorLnHrvMindful: [Double] = []
        var priorLnHrvSdnn: [Double] = []

        var priorRhrWhoopBle: [Double] = []
        var priorRhrHelio: [Double] = []
        var priorRhrWatch: [Double] = []
        var priorResp: [Double] = []
        var priorTempWatch: [Double] = []
        var priorTempHelioBle: [Double] = []
        var priorTempHelioHk: [Double] = []
        var priorWhoop4TempRaw: [Double] = []
        var priorWhoop5TempRaw: [Double] = []
        var priorDaytimeHr: [Double] = []
        var priorDaytimeLnRmssdWhoop: [Double] = []
        var priorDaytimeLnRmssdHelio: [Double] = []
        var priorDaytimeLnHrvWatch: [Double] = []
        var priorSleepSchedules: [(startMinuteOfDay: Int, endMinuteOfDay: Int)] = []

        var runningSleepDebtMin: Double = 0.0
        var prevDayStrain21: Double = 0.0
        var prevDayStrainPct: Int = 0
        var prevDayNapMin: Int = 0
        var prevDayNapCredit: Int = 0
        var prevDayDate: Date? = nil
        var prevDayEndEnergy: Double? = nil
        var prevDayEndEpoch: Int64? = nil

        func sleepSched(_ sEp: Int64?, _ eEp: Int64?) -> (startMinuteOfDay: Int, endMinuteOfDay: Int)? {
            guard let s = sEp, let e = eEp, e > s else { return nil }
            let sc = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(s)))
            let ec = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(e)))
            return ((sc.hour ?? 0) * 60 + (sc.minute ?? 0), (ec.hour ?? 0) * 60 + (ec.minute ?? 0))
        }

        func isWhoopBleLabel(_ label: String?) -> Bool {
            guard let up = label?.uppercased(), !up.isEmpty else { return false }
            return up.contains("WHOOP 4.0") || up.contains("WHOOP 5.0") || up.contains("WHOOP BLE")
        }

        var reconciled: [String: RealBiometricDaySummary] = [:]
        reconciled.reserveCapacity(sortedIsos.count)

        for (dayIdx, iso) in sortedIsos.enumerated() {
            let curDate = AppFormatters.parseIsoDay(iso, calendar: cal)
            if let prevDt = prevDayDate, let cDt = curDate {
                let gap = cal.dateComponents([.day], from: prevDt, to: cDt).day ?? 1
                if gap > 1 {
                    runningSleepDebtMin = WhoopPhysiologyEngine.decaySleepDebtAcrossUnrecordedDays(
                        previousDebtMinutes: runningSleepDebtMin,
                        missedDays: gap - 1
                    )
                    prevDayNapMin = 0
                    prevDayNapCredit = 0
                }
            }
            prevDayDate = curDate

            let existing = existingHistory[iso]
            let watchRaw = watchRawByDate[iso]
            let prevIso: String? = curDate.flatMap { cal.date(byAdding: .day, value: -1, to: $0) }.map { AppFormatters.isoDayString(from: $0, calendar: cal) }
            let hasWhoopTodayOrOvernight = (whoopCacheByDate[iso] != nil) || (prevIso.flatMap { whoopCacheByDate[$0] } != nil)

            // If a legacy day has neither WatchRaw nor WhoopCache (e.g. imported CSV / Shortcuts), preserve it cleanly!
            guard watchRaw != nil || hasWhoopTodayOrOvernight else {
                if let legacy = existing {
                    reconciled[iso] = legacy
                    if let lastE = legacy.energySamples5m.last?.value ?? legacy.energyBankPercent.map(Double.init) {
                        prevDayEndEnergy = lastE
                        prevDayEndEpoch = legacy.energySamples5m.last?.epochSec
                    }
                    if let debt = legacy.sleepDebtMinutes { runningSleepDebtMin = Double(debt) }
                    if let s21 = legacy.strain21 { prevDayStrain21 = s21 }
                    if let sPct = legacy.strainPct { prevDayStrainPct = sPct }
                    let legacyIsHelio = (legacy.sleepSourceLabel?.uppercased().contains("HELIO") == true)
                        || (legacy.sleepSourceLabel?.uppercased().contains("ZEPP") == true)
                        || (legacy.hrvMethodLabel?.uppercased().contains("HELIO") == true)
                        || (legacy.hrvMethodLabel?.uppercased().contains("ZEPP") == true)
                    if let h = legacy.hrvMs, h > 2.0 {
                        if legacyIsHelio {
                            priorLnHrvHelio.append(log(h))
                        } else {
                            priorLnHrvBevel.append(log(h))
                        }
                    }
                    if let r = legacy.restingHrBpm {
                        if legacyIsHelio {
                            priorRhrHelio.append(r)
                        } else {
                            priorRhrWatch.append(r)
                        }
                    }
                    if let rr = legacy.respRateRpm { priorResp.append(rr) }
                    if let t = legacy.wristTempAbsoluteC {
                        if legacyIsHelio {
                            priorTempHelioHk.append(t)
                        } else {
                            priorTempWatch.append(t)
                        }
                    }
                    if let l = legacy.liveHrBpm, l > 35 { priorDaytimeHr.append(Double(l)) }
                    if legacy.hasRecordedSleep, let sc = sleepSched(legacy.sleepSession?.startEpochSec, legacy.sleepSession?.endEpochSec) {
                        priorSleepSchedules.append(sc)
                    }
                }
                continue
            }

            let dayStartEp: Int64? = curDate.map { Int64(cal.startOfDay(for: $0).timeIntervalSince1970) }
            let lightsOutDate = config.lightsOutByWakeDate[iso].map { Date(timeIntervalSince1970: $0) }
            let dayHrRef7d = WhoopPhysiologyEngine.robustMedian(Array(priorDaytimeHr.suffix(7)))

            // 1. Construct fresh base day strictly from immutable `WatchRawDaySnapshot` (NEVER mutating prior fused WHOOP output!)
            var d = RealBiometricDaySummary(dateIso: iso)
            // Preserve user nap decisions (manual / confirmed / dismissed / didNotify) and manual non-HK/non-WHOOP workouts
            d.napSessions = existing?.napSessions
            let manualWorkouts: [EffortEventItem] = (existing?.workouts ?? []).filter { w in
                guard !config.deletedWorkoutIds.contains(w.id) else { return false }
                // Provisional live VBT sessions (`vbt_*`) and WatchConnectivity bridge workouts
                // (`watch_strength_*`, `watch_cardio_*`) survive reconciliation until absorbed cleanly
                // into the matching real HealthKit UUID `HKWorkout` below (zero duplicate workouts!).
                if w.id.hasPrefix("vbt_") || w.id.hasPrefix("watch_strength_") || w.id.hasPrefix("watch_cardio_") {
                    return true
                }
                let isHK = (UUID(uuidString: w.id) != nil) && !(w.sourceName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                let isWhoop = w.id.hasPrefix("whoop_ble_") || w.id.hasPrefix("wh_ble_wk_") || (w.sourceName?.uppercased().contains("WHOOP") ?? false)
                // Direct Helio BLE/GDSP workouts are owned by `watchRawByDate`; never resurrect stale IDs from `existing`
                // once `watchRaw` exists for this day (prevents duplicate shifted-timestamp auto/GDSP workouts & honors toggle-off!).
                let isHelioDirectOwned = w.id.hasPrefix("helio_ble_wk_") || w.id.hasPrefix("helio_gdsp_wk_")
                if watchRaw != nil && isHelioDirectOwned {
                    return false
                }
                return !isHK && !isWhoop
            }
            let existingById = Dictionary(uniqueKeysWithValues: (existing?.workouts ?? []).map { ($0.id, $0) })

            let hkDeviceLabel: String = {
                if let prim = watchRaw?.primaryWearableSourceLabel, !prim.isEmpty { return prim }
                if let slSrc = watchRaw?.sleepSession?.sourceName, slSrc.uppercased().contains("HELIO") || slSrc.uppercased().contains("AMAZFIT") {
                    return "Amazfit Helio Strap"
                }
                if let hLbl = watchRaw?.hrvMethodLabel, hLbl.uppercased().contains("HELIO") {
                    return "Amazfit Helio Strap"
                }
                return "Apple Watch"
            }()
            let hkSleepDeviceLabel: String = {
                if let slSrc = watchRaw?.sleepSession?.sourceName, !slSrc.isEmpty, !slSrc.uppercased().contains("WHOOP") {
                    return slSrc
                }
                return hkDeviceLabel
            }()
            let hkTempIsHelio: Bool = {
                if let explicit = watchRaw?.wristTempSourceIsHelio { return explicit }
                // Legacy pre-attribution rows: Apple Watch sleeping wrist temp sits ~35.4–37.2 °C with Watch wear signal.
                if let t = watchRaw?.wristTempAbsoluteC, t >= 35.4, watchRaw?.latestWatchWearEpoch != nil {
                    return false
                }
                return (hkSleepDeviceLabel.uppercased().contains("HELIO") || hkSleepDeviceLabel.uppercased().contains("AMAZFIT"))
                    || (watchRaw?.primaryWearableSourceLabel?.uppercased().contains("HELIO") == true)
            }()
            var dayTempIsVerifiedHelioBle = false

            if let wr = watchRaw {
                d.liveHrBpm = wr.liveHrBpm
                if let h = wr.hrvMs, h > 2.0 {
                    d.hrvMs = h
                    d.hrvMethodLabel = wr.hrvMethodLabel
                    d.hrvSampleCount = wr.hrvSampleCount
                    d.hrvSourceDeviceLabel = (wr.hrvMethodLabel?.uppercased().contains("HELIO") == true) ? "Amazfit Helio Strap" : hkDeviceLabel
                    d.watchBaselineHrvMs = h
                    d.watchBaselineHrvLabel = wr.hrvMethodLabel
                    d.watchBaselineHrvSampleCount = wr.hrvSampleCount
                }
                if let r = wr.restingHrBpm, r > 25.0 {
                    d.restingHrBpm = r
                    d.watchBaselineRhrBpm = r
                } else if let sHr = wr.sleepingMeanHrBpm, sHr > 25.0 {
                    d.restingHrBpm = sHr
                    d.watchBaselineRhrBpm = sHr
                }
                d.respRateRpm = wr.respRateRpm
                d.spo2Percent = wr.spo2Percent

                // Cross-midnight union of persisted 5-min Helio BLE Type 46 skin temp (`prevIso` + `wr`) inside
                // `[sleepStart, sleepEnd]` so bedtime pre-midnight minutes (e.g. 23:00–23:59) & split night syncs
                // ALWAYS produce the complete 100% full-night average matching Zepp!
                var resolvedTempAbs: Double? = wr.wristTempAbsoluteC
                var resolvedTempSamples: Int? = wr.wristTempSampleCount
                if hkTempIsHelio,
                   let sess = wr.sleepSession,
                   let sEp = sess.startEpochSec, let eEp = sess.endEpochSec, eEp > sEp {
                    var combinedTempBins = wr.helioDirectNightTemp5m
                    if let pIso = prevIso, let prevBins = watchRawByDate[pIso]?.helioDirectNightTemp5m, !prevBins.isEmpty {
                        combinedTempBins.append(contentsOf: prevBins)
                    }
                    if !combinedTempBins.isEmpty {
                        var byBin: [Int: TimedBiometricPoint] = [:]
                        for pt in combinedTempBins {
                            guard let ep = pt.epochSec, ep >= sEp, ep <= eEp, (29.5...40.5).contains(pt.value) else { continue }
                            byBin[Int(ep / 300)] = pt
                        }
                        let awakeSpans: [ClosedRange<Int64>] = sess.stages
                            .filter { $0.stage == .awake && $0.endEpochSec > $0.startEpochSec }
                            .map { $0.startEpochSec...$0.endEpochSec }
                        let allSleepBins = byBin.keys.sorted().compactMap { byBin[$0] }
                        let asleepBins = awakeSpans.isEmpty
                            ? allSleepBins
                            : allSleepBins.filter { pt in
                                guard let ep = pt.epochSec else { return true }
                                return !awakeSpans.contains { $0.contains(ep) }
                            }
                        let chosenBins = asleepBins.count >= 6 ? asleepBins : allSleepBins
                        let estMinutes = chosenBins.count * 5
                        if chosenBins.count >= 6 {
                            dayTempIsVerifiedHelioBle = true
                            if resolvedTempAbs == nil || resolvedTempSamples == nil || estMinutes > (resolvedTempSamples ?? 0) + 10 {
                                let vals = chosenBins.map(\.value)
                                let cleaned: [Double] = {
                                    guard vals.count >= 6, let med = WhoopPhysiologyEngine.robustMedian(vals) else { return vals }
                                    let mad = WhoopPhysiologyEngine.robustMedian(vals.map { abs($0 - med) }) ?? 0.2
                                    let tol = max(2.5 * 1.4826 * mad, 0.75)
                                    let keep = vals.filter { abs($0 - med) <= tol }
                                    return keep.count >= max(6, vals.count / 2) ? keep : vals
                                }()
                                let meanT = cleaned.reduce(0.0, +) / Double(cleaned.count)
                                resolvedTempAbs = (meanT * 100.0).rounded() / 100.0
                                resolvedTempSamples = max(resolvedTempSamples ?? 0, cleaned.count * 5)
                            }
                        }
                    }
                }
                if hkTempIsHelio && (resolvedTempSamples ?? 0) >= 30 {
                    dayTempIsVerifiedHelioBle = true
                }

                if let tAbs = resolvedTempAbs {
                    d.wristTempAbsoluteC = tAbs
                    // Strictly isolate verified direct Helio BLE Type 46 (~33.5 °C), legacy/HealthKit Helio, and Apple Watch (~36.2 °C)
                    // over a 30-night trimmed rolling window (matching Zepp & OpenStrap without 60d seasonal drift or scale mixing!).
                    let chosenPool: [Double] = {
                        if !hkTempIsHelio { return priorTempWatch }
                        if dayTempIsVerifiedHelioBle {
                            if priorTempHelioBle.count >= 2 { return priorTempHelioBle }
                            // During initial 1–2 verified BLE nights, only borrow compatible legacy Helio nights within ±1.2 °C
                            // so a different HealthKit scale or corrupted awake night NEVER triggers a false +1.2 °C jump!
                            let compatibleLegacy = priorTempHelioHk.suffix(14).filter { abs($0 - tAbs) <= 1.2 }
                            return priorTempHelioBle + compatibleLegacy
                        }
                        return !priorTempHelioHk.isEmpty ? priorTempHelioHk : priorTempHelioBle
                    }()
                    let tBase = DualSensorFusionEngine.computeCleanTempBaseline(pool: chosenPool, windowSize: 30) ?? tAbs
                    d.wristTempDeltaC = AppleHealthExportImporter.round1(tAbs - tBase)
                } else if let tDelta = wr.wristTempDeltaC {
                    d.wristTempDeltaC = tDelta
                }
                d.sleepNoiseOver50Db = wr.sleepNoiseOver50Db
                d.stepsCount = wr.stepsCount
                d.activeKcal = wr.activeKcal
                d.basalKcal = wr.basalKcal
                d.daylightMinutes = wr.daylightMinutes
                d.vo2MaxMlKgMin = wr.vo2MaxMlKgMin
                d.hrRecoveryBpm = wr.hrRecoveryBpm
                d.bodyWeightKg = wr.bodyWeightKg
                d.bodyFatPct = wr.bodyFatPct
                d.leanMassKg = wr.leanMassKg
                d.systolicBp = wr.systolicBp
                d.diastolicBp = wr.diastolicBp
                d.hrZoneMinutes = wr.hrZoneMinutes
                d.hrZone0Minutes = wr.hrZone0Minutes

                if wr.hasPrimaryWatchSleep, var sess = wr.sleepSession {
                    // Refresh explicit Lights-Out latency deterministically
                    if let lo = lightsOutDate, let sEp = sess.startEpochSec {
                        let asleepStartDt = Date(timeIntervalSince1970: TimeInterval(sEp))
                        if let resolvedLat = SmartWakeEngine.resolveSleepLatency(
                            explicitLightsOutDate: lo,
                            asleepStartDate: asleepStartDt,
                            healthKitInBedStartDate: nil,
                            healthKitFallbackLatencyMinutes: sess.latencyMinutes
                        ) {
                            sess.latencyMinutes = resolvedLat.latencyMinutes
                            sess.lightsOutEpochSec = Int64(resolvedLat.lightsOutDate.timeIntervalSince1970)
                            sess.lightsOutTimeLabel = AppFormatters.hhmmString(from: resolvedLat.lightsOutDate, calendar: cal)
                            sess.latencySourceLabel = resolvedLat.sourceLabel
                        }
                    }
                    // Reconcile & self-heal Helio Strap overnight HRV strictly inside [sleepStart, sleepEnd]:
                    // 1. Unions cross-midnight persisted `helioDirectNightHrv5m` (`prevIso` + `wr`) even on hybrid Watch-day nights.
                    // 2. Strips any pre-bed (-15m), post-wake (+30m), or `.awake` stage contamination from saved Helio curves.
                    // 3. Re-aggregates with MAD-cleaned arithmetic mean matching Zepp 1:1 (fixing both post-wake incremental
                    //    overwrites and the -7% to -14% geometric-mean downward bias automatically on launch!).
                    let sessSrcLower = (sess.sourceName ?? "").lowercased()
                    let sleepIsAppleWatch = !sessSrcLower.isEmpty
                        && !sessSrcLower.contains("helio")
                        && !sessSrcLower.contains("zepp")
                        && !sessSrcLower.contains("amazfit")
                    let sleepIsHelio = sessSrcLower.contains("helio")
                        || sessSrcLower.contains("zepp")
                        || sessSrcLower.contains("amazfit")
                        || (wr.hrvMethodLabel?.uppercased().contains("HELIO") == true)
                    if !sleepIsAppleWatch,
                       let sEp = sess.startEpochSec, let eEp = sess.endEpochSec, eEp > sEp {
                        let awakeSpans: [ClosedRange<Int64>] = sess.stages
                            .filter { $0.stage == .awake && $0.endEpochSec > $0.startEpochSec }
                            .map { $0.startEpochSec...$0.endEpochSec }
                        var combinedDirect = wr.helioDirectNightHrv5m
                        if let pIso = prevIso, let prevDirect = watchRawByDate[pIso]?.helioDirectNightHrv5m, !prevDirect.isEmpty {
                            combinedDirect.append(contentsOf: prevDirect)
                        }
                        var directSliced: [TimedBiometricPoint] = []
                        if !combinedDirect.isEmpty {
                            var byBin: [Int: [TimedBiometricPoint]] = [:]
                            for pt in combinedDirect {
                                guard let ep = pt.epochSec, ep >= sEp && ep <= eEp else { continue }
                                byBin[Int(ep / 300), default: []].append(pt)
                            }
                            if byBin.count < 4 {
                                byBin.removeAll(keepingCapacity: true)
                                for pt in combinedDirect {
                                    guard let ep = pt.epochSec, ep >= sEp - 300 && ep <= eEp + 300 else { continue }
                                    byBin[Int(ep / 300), default: []].append(pt)
                                }
                            }
                            directSliced = byBin.keys.sorted().compactMap { bin in
                                guard let pts = byBin[bin], !pts.isEmpty else { return nil }
                                if pts.count == 1 { return pts[0] }
                                let meanV = pts.map(\.value).reduce(0.0, +) / Double(pts.count)
                                let mid = pts[pts.count / 2]
                                return TimedBiometricPoint(
                                    minuteOfDay: mid.minuteOfDay,
                                    value: (meanV * 10.0).rounded() / 10.0,
                                    epochSec: mid.epochSec
                                )
                            }
                        }

                        // Clean any contaminated pre-bed/post-wake points out of `sess.sleepHrvSamples` on Helio nights
                        let cleanExistingStrict: [TimedBiometricPoint] = sess.sleepHrvSamples.filter { pt in
                            guard let ep = pt.epochSec else { return true }
                            return ep >= sEp && ep <= eEp
                        }
                        let cleanExisting: [TimedBiometricPoint] = !cleanExistingStrict.isEmpty
                            ? cleanExistingStrict
                            : sess.sleepHrvSamples.filter { pt in
                                guard let ep = pt.epochSec else { return true }
                                return ep >= sEp - 300 && ep <= eEp + 300
                            }

                        let chosenHelioPts: [TimedBiometricPoint]
                        let usedDirectStream: Bool
                        if directSliced.count >= 4 && directSliced.count > cleanExisting.count {
                            chosenHelioPts = directSliced
                            usedDirectStream = true
                        } else if sleepIsHelio && cleanExisting.count >= 4 {
                            // If `cleanExisting` is missing pre-midnight readings present in `directSliced`, prepend them!
                            let earliestExistingEp = cleanExisting.compactMap(\.epochSec).min() ?? eEp
                            let missingPre = directSliced.filter { ($0.epochSec ?? eEp) < earliestExistingEp - 600 }
                            chosenHelioPts = missingPre.isEmpty ? cleanExisting : (missingPre + cleanExisting).sorted { ($0.epochSec ?? 0) < ($1.epochSec ?? 0) }
                            usedDirectStream = !missingPre.isEmpty || (wr.hrvMethodLabel?.contains("Helio BLE") == true)
                        } else {
                            chosenHelioPts = []
                            usedDirectStream = false
                        }

                        if chosenHelioPts.count >= 4 {
                            let asleepPool: [TimedBiometricPoint] = awakeSpans.isEmpty
                                ? chosenHelioPts
                                : chosenHelioPts.filter { pt in
                                    guard let ep = pt.epochSec else { return true }
                                    return !awakeSpans.contains { $0.contains(ep) }
                                }
                            let aggPool = asleepPool.count >= 10 ? asleepPool : chosenHelioPts
                            if let agg = WhoopPhysiologyEngine.aggregateEntireSleepHrv(aggPool.map(\.value)) {
                                sess.sleepHrvSamples = chosenHelioPts
                                sess.sleepHrvSourceLabel = "Amazfit Helio Strap"
                                let rounded = (agg * 10.0).rounded() / 10.0
                                let resolvedLabel: String = {
                                    if usedDirectStream {
                                        return (wr.hrvMethodLabel?.contains("Histórico directo") == true)
                                            ? "RMSSD · Helio BLE (Histórico directo)"
                                            : "RMSSD · Helio BLE (R-R directo)"
                                    }
                                    return wr.hrvMethodLabel ?? "RMSSD · Helio Strap (Zepp)"
                                }()
                                d.hrvMs = rounded
                                d.hrvMethodLabel = resolvedLabel
                                d.hrvSampleCount = chosenHelioPts.count
                                d.hrvSourceDeviceLabel = "Amazfit Helio Strap"
                                d.watchBaselineHrvMs = rounded
                                d.watchBaselineHrvLabel = resolvedLabel
                                d.watchBaselineHrvSampleCount = chosenHelioPts.count
                            }
                        }
                    }
                    d.asleepMinutes = wr.asleepMinutes
                    d.inBedMinutes = wr.inBedMinutes
                    d.deepMinutes = wr.deepMinutes
                    d.remMinutes = wr.remMinutes
                    d.coreMinutes = wr.coreMinutes
                    d.awakeMinutes = wr.awakeMinutes
                    d.sleepSession = sess
                    d.sleepSourceLabel = sess.sourceName ?? hkDeviceLabel
                }

                // Merge Watch workouts preserving user annotations (RPE, reflection notes, Strength exercises)
                // AND absorb any provisional `vbt_*` live-strength workout overlapping a real Watch HKWorkout (±15 min)
                // so finishing from iPhone before HealthKit syncs NEVER leaves duplicate workouts!
                var mergedWks: [EffortEventItem] = wr.workouts
                    .filter { w in
                        guard !config.deletedWorkoutIds.contains(w.id) else { return false }
                        if !config.autoHelioWorkoutDetectionEnabled && w.id.hasPrefix("helio_ble_wk_") {
                            return false
                        }
                        return true
                    }
                    .map { w in
                        if let prev = existingById[w.id] {
                            return ImprovingStore.mergeWorkoutPreservingUserAnnotations(fresh: w, existing: prev)
                        }
                        return w
                    }
                let watchIds = Set(mergedWks.map(\.id))
                for m in manualWorkouts where !watchIds.contains(m.id) {
                    let isProvisionalWatchBridge = m.id.hasPrefix("vbt_")
                        || m.id.hasPrefix("watch_strength_")
                        || m.id.hasPrefix("watch_cardio_")
                    if isProvisionalWatchBridge,
                       let mStart = m.startEpochSec {
                        let mEnd = mStart + Int64(max(m.totalDurationSec ?? (m.durationMin * 60), 60))
                        if let overlapTarget = LiveStrengthSessionController.findOverlappingWorkout(
                            in: mergedWks,
                            startEp: mStart,
                            endEp: mEnd
                        ),
                           let tIdx = mergedWks.firstIndex(where: { $0.id == overlapTarget.id }) {
                            var target = mergedWks[tIdx]
                            if let bridgedEx = m.loggedExercises, !bridgedEx.isEmpty {
                                let combined = LiveStrengthSessionController.mergeExercises(
                                    existing: target.loggedExercises ?? [],
                                    incoming: bridgedEx,
                                    workoutStartEpochSec: target.startEpochSec
                                )
                                target.loggedExercises = combined
                                target.totalSets = combined.flatMap { $0.sets.filter(\.completed) }.count
                                let vol = combined.reduce(0.0) { $0 + $1.totalVolumeKg }
                                target.totalVolumeKg = vol > 0 ? AppleHealthExportImporter.round1(vol) : target.totalVolumeKg
                            } else {
                                if target.totalSets == nil { target.totalSets = m.totalSets }
                                if target.totalVolumeKg == nil { target.totalVolumeKg = m.totalVolumeKg }
                            }
                            if target.targetMuscles == nil { target.targetMuscles = m.targetMuscles }
                            if target.rpe == nil { target.rpe = m.rpe }
                            if target.reflectionNote == nil { target.reflectionNote = m.reflectionNote }
                            mergedWks[tIdx] = target
                            continue
                        }
                    }
                    mergedWks.append(m)
                }
                d.workouts = WatchRawDaySnapshot.deduplicateWorkouts(mergedWks)
                d.dualSensorFusionLabel = hkDeviceLabel
            } else {
                d.workouts = WatchRawDaySnapshot.deduplicateWorkouts(manualWorkouts)
            }

            // Prepare Watch intraday tuples for Stress v3 / Fusion
            let watchHrTuples: [(Int64, Int, Double)] = (watchRaw?.intradayHr5m ?? []).compactMap { pt in
                guard let ep = pt.epochSec else { return nil }
                return (ep, pt.minuteOfDay, pt.value)
            }
            let watchDayHrvTuples: [(Int64, Double)] = (watchRaw?.daytimeHrvSamples ?? []).compactMap { pt in
                guard let ep = pt.epochSec else { return nil }
                return (ep, pt.value)
            }
            let stepBuckets = watchRaw?.stepBuckets5m ?? [:]
            let kcalBuckets = watchRaw?.activeKcalBuckets5m ?? [:]

            // Decouple daytime wear-detection mode switches from overnight Sleep/HRV/RHR:
            // When auto-switching is active (and the user hasn't forced a manual override), each night resolves
            // via `.autoBestOfBoth` (Watch sleep + WHOOP R-R whenever both exist, clean fallback if either was off)
            // while `config.fusionMode` governs daytime live tracking & stress!
            let effectiveNocturnalMode: DualSensorFusionMode = (config.autoSensorModeSwitchingEnabled && !config.isManualFusionModeOverride)
                ? .autoBestOfBoth
                : config.fusionMode

            // Compute causal pre-fusion baselines for Stress/Fusion input (honoring Helio RMSSD/RHR pools too!)
            let whoopDayBins = whoopCacheByDate[iso]?.sortedBins ?? []
            let dayIsHelioPrimary = hkDeviceLabel.uppercased().contains("HELIO") || hkSleepDeviceLabel.uppercased().contains("HELIO")
            let preRhrPool: [Double] = {
                if hasWhoopTodayOrOvernight && effectiveNocturnalMode != .appleWatchPrimary && !priorRhrWhoopBle.isEmpty {
                    return priorRhrWhoopBle
                }
                if dayIsHelioPrimary && !priorRhrHelio.isEmpty {
                    return priorRhrHelio
                }
                if !priorRhrWatch.isEmpty { return priorRhrWatch }
                if !priorRhrHelio.isEmpty { return priorRhrHelio }
                return priorRhrWhoopBle
            }()
            let preRhrBase = WhoopPhysiologyEngine.computeRollingBaseline(
                priorValues: preRhrPool,
                populationMean: popRhr,
                populationSigma: WhoopPhysiologyEngine.baselinePopulationRhrSigma,
                floorSigma: WhoopPhysiologyEngine.baselineFloorRhrSigma,
                windowDays: activeMethod.baselineWindowDays,
                useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
            )
            let preHrvPool: [Double] = {
                if hasWhoopTodayOrOvernight && effectiveNocturnalMode != .appleWatchPrimary && !priorLnHrvWhoopBle.isEmpty {
                    return priorLnHrvWhoopBle
                }
                if dayIsHelioPrimary && !priorLnHrvHelio.isEmpty {
                    return priorLnHrvHelio
                }
                if !priorLnHrvBevel.isEmpty { return priorLnHrvBevel }
                if !priorLnHrvHelio.isEmpty { return priorLnHrvHelio }
                return priorLnHrvWhoopWatch
            }()
            let preLnHrvBase = WhoopPhysiologyEngine.computeRollingBaseline(
                priorValues: preHrvPool,
                populationMean: log(max(norms.hrvExpectedMs, 15.0)),
                populationSigma: activeMethod.hrvPopulationSigma,
                floorSigma: activeMethod.hrvFloorSigma,
                windowDays: activeMethod.baselineWindowDays,
                useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
            )
            // Personal 14-day daytime HRV baseline (WHOOP RMSSD, Helio RMSSD, and Watch SDNN strictly isolated!)
            let useWhoopDayHrvPool = !whoopDayBins.compactMap(\.rmssdMs).isEmpty
            let useHelioDayHrvPool = !useWhoopDayHrvPool && dayIsHelioPrimary
            let dayHrvPrior: [Double] = {
                if useWhoopDayHrvPool { return priorDaytimeLnRmssdWhoop }
                if useHelioDayHrvPool { return priorDaytimeLnRmssdHelio }
                return priorDaytimeLnHrvWatch
            }()
            let dayHrvBase = WhoopPhysiologyEngine.computeRollingBaseline(
                priorValues: dayHrvPrior,
                populationMean: log(max(norms.hrvExpectedMs * ((useWhoopDayHrvPool || useHelioDayHrvPool) ? 0.65 : 0.72), 14.0)),
                populationSigma: 0.34,
                floorSigma: 0.28,
                windowDays: 14,
                useEwmaDecay: true,
                ewmaHalfLifeDays: 6.0
            )

            // 2. Run Dual-Sensor Fusion when WHOOP cache exists for today/overnight; otherwise run pure-Watch M1 + M3 Stress!
            let dayExclusions = config.deletedWorkoutExclusions.filter { $0.dateIso == iso }
            let activeExcludedSpans: [ClosedRange<Int64>] = dayExclusions.compactMap { ex -> ClosedRange<Int64>? in
                guard let span = ex.epochSpan else { return nil }
                // Only exclude span if no active surviving workout replaces that time window
                let replacedBySurviving = d.workouts.contains { w in
                    guard let ws = w.startEpochSec else { return false }
                    let we = ws + Int64(max(w.totalDurationSec ?? (w.durationMin * 60), 60))
                    let ov = min(span.upperBound, we) - max(span.lowerBound, ws)
                    let dur = max(span.upperBound - span.lowerBound, 60)
                    return ov > 0 && Double(ov) >= Double(dur) * 0.45
                }
                return replacedBySurviving ? nil : span
            }
            if hasWhoopTodayOrOvernight {
                let isWhoop5Day = (whoopCacheByDate[iso]?.deviceFamilyRaw == "whoop5") || (prevIso.flatMap { whoopCacheByDate[$0]?.deviceFamilyRaw } == "whoop5")
                let tempPool = isWhoop5Day ? priorWhoop5TempRaw : priorWhoop4TempRaw
                let priorWhoopTempMed = WhoopPhysiologyEngine.robustMedian(Array(tempPool.suffix(30)))
                d = fuseDayWithWhoopCache(
                    day: d,
                    cache: whoopCacheByDate,
                    fusionMode: config.fusionMode,
                    hrvMethod: activeMethod,
                    profile: config.profile,
                    observedPeakHrBpm: observedPeak,
                    priorWhoopSkinTempRawBaseline: priorWhoopTempMed,
                    whoop4AnchorRaw: whoop4TempCal?.anchorRaw ?? whoop4Anchor,
                    restingHrHint: d.restingHrBpm ?? preRhrBase.mean,
                    lnHrvBaselineMean: preLnHrvBase.mean,
                    daytimeLnHrvBaselineMean: dayHrvBase.mean,
                    stepBuckets5m: stepBuckets,
                    activeKcalBuckets5m: kcalBuckets,
                    healthKitIntradayHr: watchHrTuples,
                    healthKitDaytimeHrv: watchDayHrvTuples,
                    daytimeHrRef: dayHrRef7d,
                    explicitLightsOutDate: lightsOutDate,
                    calendar: cal,
                    whoop4TempSlopeCPerRaw: whoop4TempCal?.slopeCPerRaw,
                    whoopRhrBiasOffsetBpm: whoopRhrBiasCal?.offsetBpm ?? 0.0,
                    watchRaw: watchRaw,
                    autoNapDetectionEnabled: config.autoNapDetectionEnabled,
                    requireNapConfirmation: config.requireNapConfirmation,
                    daytimeLnHrvSigma: dayHrvBase.sigma,
                    clockDriftSeconds: config.clockDriftSeconds,
                    nocturnalFusionMode: effectiveNocturnalMode,
                    existingMorningLock: existing?.morningLock,
                    existingAuditEvents: existing?.hrvAuditEvents,
                    isWhoopOffloadInFlight: config.isWhoopOffloadInFlight && (iso == todayIso),
                    bypassMorningLock: config.bypassMorningLock,
                    nowEpoch: config.nowEpoch,
                    hasRecentWatchSleepHistory: hasRecentWatchSleepHistory,
                    whoopPlacement: config.whoopPlacement,
                    autoWhoopWorkoutDetectionEnabled: config.autoWhoopWorkoutDetectionEnabled,
                    excludedWorkoutSpans: activeExcludedSpans
                )
            } else {
                // HealthKit-only day (Apple Watch or Amazfit Helio Strap via Zepp): annotate per-vital labels, honor Morning Lock,
                // and run M1 NapDetectionEngine (Tier 1 + Tier 3) & M3 Stress v3.
                if var sess = d.sleepSession {
                    if !sess.sleepHrSamples.isEmpty { sess.sleepHrSourceLabel = hkDeviceLabel }
                    if !sess.sleepHrvSamples.isEmpty { sess.sleepHrvSourceLabel = hkDeviceLabel }
                    if !sess.sleepRespSamples.isEmpty { sess.sleepRespSourceLabel = hkDeviceLabel }
                    if !sess.sleepSpo2Samples.isEmpty { sess.sleepSpo2SourceLabel = hkDeviceLabel }
                    // Backfill missing `hrDipPct` & nocturnal recovery slope BEFORE sealing `MorningBiometricLock`
                    // so early morning Helio/Watch syncs seal complete dip & slope telemetry!
                    if let sEp = sess.startEpochSec, let eEp = sess.endEpochSec, eEp > sEp {
                        if sess.hrDipPct == nil {
                            let sleepHrMean: Double? = {
                                if let sm = watchRaw?.sleepingMeanHrBpm, sm > 25.0 { return sm }
                                if !sess.sleepHrSamples.isEmpty {
                                    return sess.sleepHrSamples.map(\.value).reduce(0.0, +) / Double(sess.sleepHrSamples.count)
                                }
                                return nil
                            }()
                            if let sleepHr = sleepHrMean {
                                let awakeHrs: [Double] = watchHrTuples.compactMap { ep, _, bpm in
                                    guard ep > eEp + 1800 || ep < sEp - 1800, (42.0...135.0).contains(bpm) else { return nil }
                                    return bpm
                                }
                                let refDayHr: Double? = (awakeHrs.count >= 6 ? WhoopPhysiologyEngine.robustMedian(awakeHrs) : nil) ?? dayHrRef7d
                                if let dayHr = refDayHr, dayHr > 35.0 {
                                    sess.hrDipPct = AppleHealthExportImporter.round1(max(-10.0, min(40.0, (dayHr - sleepHr) / dayHr * 100.0)))
                                }
                            }
                        }
                        if sess.recoverySlopeBpmPerHour == nil, !sess.sleepHrSamples.isEmpty {
                            if let slopeRes = WhoopPhysiologyEngine.computeNocturnalRecoverySlope(
                                hrSamples: sess.sleepHrSamples,
                                sleepStartEpoch: sEp,
                                sleepEndEpoch: eEp,
                                calendar: cal
                            ) {
                                sess.recoverySlopeBpmPerHour = slopeRes.slopeBpmPerHour
                                sess.nadirMinuteOfDay = slopeRes.nadirMinuteOfDay
                            }
                        }
                    }
                    d.sleepSession = sess
                }
                var watchAuditTrail = existing?.hrvAuditEvents ?? []
                var watchLock: MorningBiometricLock? = nil
                if d.hasRecordedSleep, let eEp = d.sleepSession?.endEpochSec, let hVal = d.hrvMs, hVal > 2.0 {
                    let wakeSettled = config.nowEpoch >= Double(eEp) + 15.0 * 60.0
                    let prevEnd = existing?.morningLock?.sleepEndEpoch ?? 0
                    let prevAsleep = existing?.morningLock?.asleepMinutesAtLock ?? 0
                    let curAsleep = d.asleepMinutes ?? 0
                    let watchExtendedSleep = prevEnd > 0 && eEp >= prevEnd + 25 * 60 && curAsleep >= prevAsleep + 20
                    let prevLockedHrvCount = max(
                        existing?.morningLock?.lockedSleepHrvSamples?.count ?? 0,
                        existing?.morningLock?.hrvSampleCount ?? 0
                    )
                    let curOvernightHrvCount = max(
                        d.sleepSession?.sleepHrvSamples.count ?? 0,
                        d.hrvSampleCount ?? 0
                    )
                    // If Zepp / HealthKit later finishes syncing additional overnight HRV readings for this same night,
                    // refresh the morning lock cleanly instead of staying frozen on an early partial sync!
                    let moreOvernightHrvSynced = curOvernightHrvCount > prevLockedHrvCount && curOvernightHrvCount >= 2
                    let lockMatches = !config.bypassMorningLock
                        && !watchExtendedSleep
                        && !moreOvernightHrvSynced
                        && existing?.morningLock?.hrvMethodAtLock == activeMethod.rawValue
                        && existing?.morningLock?.fusionModeAtLock == effectiveNocturnalMode.rawValue
                        && existing?.morningLock?.hrvCascadeLevel == 5
                    if lockMatches, var prevLock = existing?.morningLock {
                        d.hrvMs = prevLock.hrvMs
                        d.hrvMethodLabel = prevLock.hrvMethodLabel ?? d.hrvMethodLabel
                        d.hrvSampleCount = prevLock.hrvSampleCount ?? d.hrvSampleCount
                        if let lr = prevLock.rhrBpm { d.restingHrBpm = lr }
                        if var sess = d.sleepSession {
                            if let lDip = prevLock.lockedHrDipPct { sess.hrDipPct = lDip }
                            if let lSlope = prevLock.lockedRecoverySlopeBpmPerHour { sess.recoverySlopeBpmPerHour = lSlope }
                            if let lNadir = prevLock.lockedNadirMinuteOfDay { sess.nadirMinuteOfDay = lNadir }
                            d.sleepSession = sess
                        }
                        if wakeSettled && !prevLock.isFinal {
                            prevLock.isFinal = true
                            prevLock.lockedAtEpoch = config.nowEpoch
                        }
                        watchLock = prevLock
                    } else {
                        watchLock = MorningBiometricLock(
                            hrvMs: hVal,
                            hrvMethodLabel: d.hrvMethodLabel,
                            hrvSampleCount: d.hrvSampleCount,
                            hrvSourceDeviceLabel: hkDeviceLabel,
                            hrvCascadeLevel: 5,
                            rhrBpm: d.restingHrBpm,
                            rhrSourceLabel: d.restingHrBpm != nil ? hkDeviceLabel : nil,
                            sleepStartEpoch: d.sleepSession?.startEpochSec,
                            sleepEndEpoch: eEp,
                            sleepSourceLabel: d.sleepSourceLabel ?? hkDeviceLabel,
                            whoopNightCoveragePct: nil,
                            whoopOvernightRrBins: 0,
                            hasAuthoritativeWhoopHistory: false,
                            hasPrimaryWatchSleep: true,
                            isFinal: wakeSettled,
                            lockedAtEpoch: config.nowEpoch,
                            fusionModeAtLock: effectiveNocturnalMode.rawValue,
                            hrvMethodAtLock: activeMethod.rawValue,
                            lockedSleepHrSamples: d.sleepSession?.sleepHrSamples,
                            lockedSleepHrvSamples: d.sleepSession?.sleepHrvSamples,
                            lockedSleepHrSourceLabel: d.sleepSession?.sleepHrSourceLabel,
                            lockedSleepHrvSourceLabel: d.sleepSession?.sleepHrvSourceLabel,
                            asleepMinutesAtLock: d.asleepMinutes,
                            lockedHrDipPct: d.sleepSession?.hrDipPct,
                            lockedRecoverySlopeBpmPerHour: d.sleepSession?.recoverySlopeBpmPerHour,
                            lockedNadirMinuteOfDay: d.sleepSession?.nadirMinuteOfDay
                        )
                        if watchExtendedSleep, let prevH = existing?.morningLock?.hrvMs, abs(prevH - hVal) >= 0.05 {
                            let hhmm = AppFormatters.hhmmString(from: Date(timeIntervalSince1970: Double(eEp)), calendar: cal)
                            watchAuditTrail.append(HrvAuditEvent(
                                id: "\(iso)_\(Int(config.nowEpoch))_\(watchAuditTrail.count)",
                                timestampEpoch: config.nowEpoch,
                                previousHrvMs: prevH,
                                newHrvMs: hVal,
                                sourceLabel: hkDeviceLabel,
                                reason: "Sueño extendido hasta \(hhmm)"
                            ))
                        } else if watchAuditTrail.isEmpty {
                            watchAuditTrail.append(HrvAuditEvent(
                                id: "\(iso)_\(Int(config.nowEpoch))_0",
                                timestampEpoch: config.nowEpoch,
                                previousHrvMs: nil,
                                newHrvMs: hVal,
                                sourceLabel: hkDeviceLabel,
                                reason: wakeSettled ? "Lectura matinal \(hkDeviceLabel) (definitiva)" : "Lectura provisional \(hkDeviceLabel)"
                            ))
                        }
                    }
                    d.morningLock = watchLock
                    if !watchAuditTrail.isEmpty { d.hrvAuditEvents = watchAuditTrail }
                }
                let watchLockSummary: String? = watchLock.map { lock in
                    let timeStr = AppFormatters.hhmmString(from: Date(timeIntervalSince1970: lock.lockedAtEpoch), calendar: cal)
                    let shortDev = (hkDeviceLabel == "Apple Watch") ? "Watch" : hkDeviceLabel
                    return lock.isFinal ? "Sellada \(timeStr) · Definitiva (\(shortDev))" : "Provisional \(timeStr) · \(hkDeviceLabel)"
                }
                let rhrRef = d.restingHrBpm ?? preRhrBase.mean
                let reconciledNaps = NapDetectionEngine.detectAndReconcileNaps(
                    dateIso: iso,
                    watchRaw: watchRaw,
                    whoopDayBins: [],
                    primarySleepStartEpoch: d.sleepSession?.startEpochSec,
                    primarySleepEndEpoch: d.sleepSession?.endEpochSec,
                    workouts: d.workouts,
                    restingHrHint: rhrRef,
                    daytimeHrRef: dayHrRef7d,
                    existingNaps: d.napSessions ?? [],
                    autoDetectionEnabled: config.autoNapDetectionEnabled,
                    requireConfirmation: config.requireNapConfirmation,
                    calendar: cal
                )
                if !reconciledNaps.isEmpty {
                    d.napSessions = reconciledNaps
                    let confirmed = reconciledNaps.filter { $0.status == .confirmed }
                    d.detectedNapMinutes = confirmed.isEmpty ? nil : confirmed.reduce(0) { $0 + $1.durationMinutes }
                    d.detectedNapSpans = confirmed.isEmpty ? nil : confirmed.map {
                        SleepStageBlock(id: "nap_\($0.id)", stage: .core, startEpochSec: $0.startEpochSec, endEpochSec: $0.endEpochSec)
                    }
                }
                if !watchHrTuples.isEmpty {
                    let wkLoadSpans: [(span: ClosedRange<Int64>, strainPct: Int)] = d.workouts.compactMap { w in
                        guard let sEp = w.startEpochSec else { return nil }
                        let eEp = sEp + Int64(max(w.totalDurationSec ?? (w.durationMin * 60), 60))
                        return (sEp...eEp, max(w.strainPct, 1))
                    }
                    let hrvFactor = WhoopPhysiologyEngine.computeStressHrvFactor(
                        hrvMs: d.hrvMs,
                        lnHrvBaselineMean: preLnHrvBase.mean,
                        method: activeMethod
                    )
                    let stress5m = AppleHealthExportImporter.buildFiveMinuteStressSamples(
                        hrSamples: watchHrTuples,
                        rhrRef: rhrRef,
                        maxHr: maxHr,
                        hrvFactor: hrvFactor,
                        sleepStartEpoch: d.sleepSession?.startEpochSec,
                        sleepEndEpoch: d.sleepSession?.endEpochSec,
                        workoutSpans: [],
                        stepBuckets5m: stepBuckets,
                        daytimeHrvSamples: watchDayHrvTuples,
                        daytimeLnHrvBaselineMean: dayHrvBase.mean,
                        method: activeMethod,
                        workoutLoadSpans: wkLoadSpans,
                        activeKcalBuckets5m: kcalBuckets,
                        includeWorkoutStress: true,
                        daytimeLnHrvSigma: dayHrvBase.sigma
                    )
                    if !stress5m.isEmpty {
                        // On Helio-primary days, blend native on-chip PPG stress (Type 19) per 5-min bin wherever
                        // no direct daytime HRV reading exists in that bin (so 1 stray daytime HRV sample never wipes out 24h native stress!).
                        let finalStress5m: [TimedBiometricPoint]
                        if dayIsHelioPrimary,
                           let nativeHelioStress = watchRaw?.helioDirectStress5m,
                           !nativeHelioStress.isEmpty {
                            let nativeByBin = Dictionary(
                                nativeHelioStress.map { ($0.minuteOfDay / 5, $0.value) },
                                uniquingKeysWith: { _, latest in latest }
                            )
                            let dayHrvBins: Set<Int> = Set(watchDayHrvTuples.map { ep, _ in
                                let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(ep)))
                                return min(max(((c.hour ?? 0) * 60 + (c.minute ?? 0)) / 5, 0), 287)
                            })
                            finalStress5m = stress5m.map { pt in
                                let b = pt.minuteOfDay / 5
                                if !dayHrvBins.contains(b), let ns = nativeByBin[b], (1.0...100.0).contains(ns) {
                                    let blended = min(max((pt.value * 0.45 + ns * 0.55).rounded(), 1.0), 100.0)
                                    return TimedBiometricPoint(minuteOfDay: pt.minuteOfDay, value: blended, epochSec: pt.epochSec, isWorkout: pt.isWorkout)
                                }
                                return pt
                            }
                        } else {
                            finalStress5m = stress5m
                        }
                        d.stressSamples5m = finalStress5m
                        d.stressSourceLabel = hkDeviceLabel
                        d.stressScore = WhoopPhysiologyEngine.computeAwakeDailyStressScore(
                            stressSamples5m: finalStress5m,
                            sleepStartEpoch: d.sleepSession?.startEpochSec,
                            sleepEndEpoch: d.sleepSession?.endEpochSec
                        )
                    }

                    // Derive awake Z0..Z5 zones from 5-min intraday bins PLUS all workout zone seconds so Helio/Watch
                    // workout minutes ALWAYS appear in Fitness Zones, Cardio Focus, Longevity & BioAge!
                    let slpSpan: ClosedRange<Int64>? = {
                        guard let s = d.sleepSession?.startEpochSec, let e = d.sleepSession?.endEpochSec, e > s else { return nil }
                        return s...e
                    }()
                    let wkSpans: [ClosedRange<Int64>] = activeExcludedSpans + wkLoadSpans.map(\.span)
                    let awakeBins: [(binIdx: Int, bpm: Double)] = watchHrTuples.compactMap { ep, mod, bpm in
                        if let sp = slpSpan, sp.contains(ep) { return nil }
                        if wkSpans.contains(where: { $0.contains(ep) }) { return nil }
                        return (min(max(mod / 5, 0), 287), bpm)
                    }
                    var combinedSec6 = integrateFiveMinWatchResidualZoneSeconds6(
                        watchBins: awakeBins,
                        rhrRef: rhrRef,
                        maxHr: maxHr
                    )
                    for wk in d.workouts {
                        if let z6 = wk.hrZoneSeconds6, z6.count >= 6 {
                            for idx in 0..<6 { combinedSec6[idx] += z6[idx] }
                        } else if let m6 = wk.hrZoneMinutes6, m6.count >= 6 {
                            for idx in 0..<6 { combinedSec6[idx] += m6[idx] * 60 }
                        }
                    }
                    let min6 = combinedSec6.map { Int((Double($0) / 60.0).rounded()) }
                    if min6.reduce(0, +) > 0 {
                        if min6[0] > 0 {
                            d.hrZone0Minutes = max(d.hrZone0Minutes ?? 0, min6[0])
                        }
                        var merged5 = d.hrZoneMinutes.count >= 5 ? Array(d.hrZoneMinutes.prefix(5)) : [0, 0, 0, 0, 0]
                        for idx in 0..<5 {
                            merged5[idx] = max(merged5[idx], min6[idx + 1])
                        }
                        d.hrZoneMinutes = merged5
                    }
                } else if dayIsHelioPrimary,
                          let nativeHelioStress = watchRaw?.helioDirectStress5m,
                          !nativeHelioStress.isEmpty {
                    d.stressSamples5m = nativeHelioStress
                    d.stressSourceLabel = "Amazfit Helio Strap"
                    d.stressScore = WhoopPhysiologyEngine.computeAwakeDailyStressScore(
                        stressSamples5m: nativeHelioStress,
                        sleepStartEpoch: d.sleepSession?.startEpochSec,
                        sleepEndEpoch: d.sleepSession?.endEpochSec
                    )
                }
                let effectiveHrvSrc = d.hrvSourceDeviceLabel ?? hkDeviceLabel
                let effectiveRhrSrc = (hkSleepDeviceLabel.uppercased().contains("HELIO") || hkSleepDeviceLabel.uppercased().contains("AMAZFIT"))
                    ? "Amazfit Helio Strap"
                    : hkDeviceLabel
                d.fusionProvenance = DayFusionProvenance(
                    fusionModeRaw: effectiveNocturnalMode.rawValue,
                    sleepSource: d.hasRecordedSleep ? hkSleepDeviceLabel : "Sin sueño",
                    hrvSource: d.hrvMs != nil ? effectiveHrvSrc : "Sin datos",
                    hrvCascadeLevel: d.hrvMs != nil ? 5 : nil,
                    rhrSource: d.restingHrBpm != nil ? effectiveRhrSrc : "Sin datos",
                    recoverySource: d.hasRecordedSleep ? hkDeviceLabel : "Pendiente",
                    vitalsSource: (d.spo2Percent != nil || d.wristTempAbsoluteC != nil || d.respRateRpm != nil) ? hkDeviceLabel : "Sin vitales",
                    stressSource: d.stressSourceLabel ?? hkDeviceLabel,
                    whoopNightCoveragePct: nil,
                    whoopOvernightRrBins: 0,
                    watchSleepMinutes: d.asleepMinutes,
                    whoopSleepMinutes: nil,
                    watchHrvMs: d.hrvMs,
                    whoopHrvMs: nil,
                    watchRhrBpm: d.restingHrBpm,
                    whoopRhrBpm: nil,
                    hasDivergenceWarning: false,
                    divergenceSummary: nil,
                    morningLockFinal: watchLock?.isFinal,
                    morningLockedAtEpoch: watchLock?.lockedAtEpoch,
                    morningLockSummary: watchLockSummary
                )
                d.physiologyCalibrationVersion = ImprovingStore.currentPhysiologyCalibrationVersion
            }

            if !config.deletedWorkoutIds.isEmpty {
                d.workouts.removeAll { config.deletedWorkoutIds.contains($0.id) }
            }
            if !dayExclusions.isEmpty {
                // Prevent auto-detected or native WHOOP / Helio workouts from resurrecting a deleted workout's time window
                d.workouts.removeAll { wk in
                    guard wk.id.hasPrefix("wh_ble_wk_")
                            || wk.id.hasPrefix("whoop_ble_")
                            || wk.id.hasPrefix("helio_ble_wk_")
                            || wk.id.hasPrefix("helio_gdsp_wk_"),
                          let ws = wk.startEpochSec else { return false }
                    let we = ws + Int64(max(wk.totalDurationSec ?? (wk.durationMin * 60), 60))
                    return activeExcludedSpans.contains { span in
                        let ov = min(span.upperBound, we) - max(span.lowerBound, ws)
                        let dur = max(we - ws, 60)
                        return ov > 0 && Double(ov) >= Double(dur) * 0.40
                    }
                }
                // Subtract unreplaced deleted workout activeKcal (and Watch-only HR zones) so Strain stays clean across re-syncs!
                for ex in dayExclusions {
                    let isReplaced: Bool = {
                        guard let span = ex.epochSpan else { return false }
                        return d.workouts.contains { w in
                            guard let ws = w.startEpochSec else { return false }
                            let we = ws + Int64(max(w.totalDurationSec ?? (w.durationMin * 60), 60))
                            let ov = min(span.upperBound, we) - max(span.lowerBound, ws)
                            let dur = max(span.upperBound - span.lowerBound, 60)
                            return ov > 0 && Double(ov) >= Double(dur) * 0.45
                        }
                    }()
                    guard !isReplaced else { continue }
                    if ex.kcal > 0, let curAct = d.activeKcal {
                        d.activeKcal = max(curAct - ex.kcal, 0)
                    }
                    if !hasWhoopTodayOrOvernight {
                        let rmZ6 = ex.resolvedZoneMinutes6
                        if rmZ6.reduce(0, +) > 0 {
                            if let curZ0 = d.hrZone0Minutes {
                                let nextZ0 = max(curZ0 - rmZ6[0], 0)
                                d.hrZone0Minutes = nextZ0 > 0 ? nextZ0 : nil
                            }
                            if d.hrZoneMinutes.count >= 5 {
                                d.hrZoneMinutes = (0..<5).map { idx in
                                    max(d.hrZoneMinutes[idx] - rmZ6[idx + 1], 0)
                                }
                            }
                        }
                    }
                }
            }
            d.workouts = WatchRawDaySnapshot.deduplicateWorkouts(d.workouts.map { w in
                if let prev = existingById[w.id] {
                    return ImprovingStore.mergeWorkoutPreservingUserAnnotations(fresh: w, existing: prev)
                }
                return w
            })
            d.strengthMinutes = d.workouts
                .filter { $0.categoryLabel == "Fuerza" || !($0.loggedExercises?.isEmpty ?? true) }
                .reduce(0) { $0 + $1.durationMin }

            // 3. Causal Sleep Score, WHOOP Sleep Performance & Cumulative Rolling 7d Sleep Debt
            let confirmedAutoNapMin = (d.napSessions ?? []).filter { $0.status == .confirmed }.reduce(0) { $0 + $1.durationMinutes }
            let todayNapMin = max(config.manualNapMinutesByDate[iso] ?? 0, confirmedAutoNapMin)
            let todayNapCredit = todayNapMin > 0 ? min(Int((Double(todayNapMin) * 0.85).rounded()), 90) : 0

            if d.hasRecordedSleep, let asleep = d.asleepMinutes {
                let sleepNeedToday = WhoopPhysiologyEngine.computeDynamicSleepNeed(
                    baseTargetMinutes: learnedBaseSleepMin,
                    accumulatedDebtMinutes: Int(runningSleepDebtMin.rounded()),
                    strain21: prevDayStrain21,
                    strainPct: prevDayStrainPct,
                    napCreditMinutes: prevDayNapCredit,
                    method: activeMethod,
                    goalPct: 100
                )
                let awakeCnt = WhoopPhysiologyEngine.computeSleepContinuity(
                    stages: d.sleepSession?.stages ?? [],
                    awakeMinutes: d.awakeMinutes ?? 0
                ).significantAwakeCount
                let todaySched = sleepSched(d.sleepSession?.startEpochSec, d.sleepSession?.endEpochSec)
                let trailingSchedules = todaySched.map { priorSleepSchedules + [$0] } ?? priorSleepSchedules
                let consistencyToday = WhoopPhysiologyEngine.computeSleepConsistencyPercent(
                    sessions: trailingSchedules,
                    method: activeMethod
                )
                if let ts = todaySched { priorSleepSchedules.append(ts) }

                d.sleepPerformancePct = WhoopPhysiologyEngine.computeWhoopSleepPerformancePercent(
                    asleepMinutes: asleep,
                    sleepNeedMinutes: sleepNeedToday.totalMin
                )
                d.sleepNeedMinutes = sleepNeedToday.totalMin
                d.sleepPct = WhoopPhysiologyEngine.computeBevelSleepScore(
                    asleepMinutes: asleep,
                    inBedMinutes: d.inBedMinutes,
                    deepMinutes: d.deepMinutes,
                    remMinutes: d.remMinutes,
                    awakeMinutes: d.awakeMinutes,
                    awakeCount: awakeCnt,
                    hrDipPct: d.sleepSession?.hrDipPct,
                    targetMinutes: Double(sleepNeedToday.totalMin),
                    deepTargetPct: norms.deepTargetPct,
                    remTargetPct: norms.remTargetPct,
                    consistencyPct: consistencyToday
                )
                let updatedDebt = WhoopPhysiologyEngine.updateCumulativeSleepDebt(
                    previousDebtMinutes: runningSleepDebtMin,
                    asleepMinutes: asleep,
                    targetMinutes: Double(learnedBaseSleepMin),
                    napMinutes: prevDayNapMin
                )
                runningSleepDebtMin = Double(updatedDebt)
                d.sleepDebtMinutes = updatedDebt
            } else {
                d.asleepMinutes = nil
                d.inBedMinutes = nil
                d.deepMinutes = nil
                d.remMinutes = nil
                d.coreMinutes = nil
                d.awakeMinutes = nil
                d.sleepPct = nil
                d.sleepPerformancePct = nil
                d.sleepDebtMinutes = nil
                d.sleepNeedMinutes = nil
                d.sleepSession = nil
                d.recoveryPct = nil
                let decayedDebt = WhoopPhysiologyEngine.decaySleepDebtAcrossUnrecordedDays(
                    previousDebtMinutes: runningSleepDebtMin,
                    missedDays: 1
                )
                runningSleepDebtMin = max(0.0, decayedDebt - Double(prevDayNapCredit))
            }
            prevDayNapMin = todayNapMin
            prevDayNapCredit = todayNapCredit

            // 4. Isolated-Pool Causal Recovery % (6 HRV pools incl. Helio RMSSD + 3 RHR pools!)
            let finalIsMindful = (d.hrvMethodLabel?.uppercased().contains("MINDFULNESS") == true)
            let finalIsWhoopBle = isWhoopBleLabel(d.hrvMethodLabel) || (d.hrvSourceDeviceLabel?.uppercased().contains("WHOOP") == true)
            let finalIsHelio = !finalIsWhoopBle && (
                (d.hrvMethodLabel?.uppercased().contains("HELIO") == true)
                || (d.hrvSourceDeviceLabel?.uppercased().contains("HELIO") == true)
            )
            let finalIsAfibDense = (d.hrvSampleCount ?? 0) >= 12
            let finalPoolMethod = finalIsHelio ? .bevel : HRVCalculationMethod.inferFromLabel(d.hrvMethodLabel, fallback: activeMethod)

            let activePriorHrv: [Double] = {
                if finalIsMindful { return priorLnHrvMindful }
                if finalIsWhoopBle {
                    return priorLnHrvWhoopBle.count >= 5 ? priorLnHrvWhoopBle : (!priorLnHrvWhoopBle.isEmpty ? priorLnHrvWhoopBle : priorLnHrvWhoopWatch)
                }
                if finalIsHelio {
                    // Strictly isolate Amazfit Helio Strap RMSSD from Apple Watch SDNN (never mix 1.00 RMSSD with 1.18 SDNN!)
                    return priorLnHrvHelio.count >= 5 ? priorLnHrvHelio : (!priorLnHrvHelio.isEmpty ? priorLnHrvHelio : priorLnHrvBevel)
                }
                switch finalPoolMethod {
                case .appleHealth:
                    return priorLnHrvSdnn
                case .whoop:
                    return (finalIsAfibDense && priorLnHrvWhoopHighDensity.count >= 7) ? priorLnHrvWhoopHighDensity : priorLnHrvWhoopWatch
                case .bevel:
                    return (finalIsAfibDense && priorLnHrvBevelHighDensity.count >= 7) ? priorLnHrvBevelHighDensity : priorLnHrvBevel
                }
            }()
            let rhrIsWhoopBle = (d.fusionProvenance?.rhrSource.uppercased().contains("WHOOP") == true)
            let rhrIsHelio = !rhrIsWhoopBle && (d.fusionProvenance?.rhrSource.uppercased().contains("HELIO") == true)
            let activePriorRhr: [Double] = {
                if rhrIsWhoopBle {
                    return priorRhrWhoopBle.count >= 5 ? priorRhrWhoopBle : (!priorRhrWhoopBle.isEmpty ? priorRhrWhoopBle : priorRhrWatch)
                }
                if rhrIsHelio {
                    return priorRhrHelio.count >= 5 ? priorRhrHelio : (!priorRhrHelio.isEmpty ? priorRhrHelio : priorRhrWatch)
                }
                return !priorRhrWatch.isEmpty ? priorRhrWatch : priorRhrWhoopBle
            }()

            let hrvScale = finalIsMindful ? 1.15 : (finalIsHelio ? 1.00 : finalPoolMethod.hrvPopulationScale)
            let lnHrvBase = WhoopPhysiologyEngine.computeRollingBaseline(
                priorValues: activePriorHrv,
                populationMean: log(max(norms.hrvExpectedMs * hrvScale, 15.0)),
                populationSigma: finalPoolMethod.hrvPopulationSigma,
                floorSigma: finalPoolMethod.hrvFloorSigma,
                windowDays: activeMethod.baselineWindowDays,
                useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
            )
            let rhrBase = WhoopPhysiologyEngine.computeRollingBaseline(
                priorValues: activePriorRhr,
                populationMean: popRhr,
                populationSigma: WhoopPhysiologyEngine.baselinePopulationRhrSigma,
                floorSigma: WhoopPhysiologyEngine.baselineFloorRhrSigma,
                windowDays: activeMethod.baselineWindowDays,
                useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
            )
            let respBase = WhoopPhysiologyEngine.computeRollingBaseline(
                priorValues: priorResp,
                populationMean: popResp,
                populationSigma: WhoopPhysiologyEngine.baselinePopulationRespSigma,
                floorSigma: WhoopPhysiologyEngine.baselineFloorRespSigma,
                windowDays: activeMethod.baselineWindowDays,
                useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
            )

            let lutealActive = curDate.flatMap {
                WhoopPhysiologyEngine.computeCyclePhase(settings: config.cycleSettings, referenceDate: $0)
            }?.isLutealCalibrationActive == true
            let recoverySleepMetric = (activeMethod == .whoop) ? (d.sleepPerformancePct ?? d.sleepPct) : d.sleepPct
            d.recoveryPct = d.hasRecordedSleep ? WhoopPhysiologyEngine.computeBevelRecoveryPercent(
                hrvMs: d.hrvMs,
                rhrBpm: d.restingHrBpm,
                respRpm: d.respRateRpm,
                spo2Pct: d.spo2Percent,
                wristTempDeltaC: d.wristTempDeltaC,
                lnHrvBaseline: lnHrvBase,
                rhrBaseline: rhrBase,
                respBaseline: respBase,
                profile: config.profile,
                sleepPct: recoverySleepMetric,
                method: activeMethod,
                hrvScaleOverride: hrvScale,
                lutealPhaseActive: lutealActive
            ) : nil

            let confEval = WhoopPhysiologyEngine.evaluateDayConfidence(day: d, baselineNights: lnHrvBase.count)
            d.confidenceTierRaw = confEval.tier.rawValue
            if d.hasRecordedSleep, let hVal = d.hrvMs, hVal > 2.0, let rVal = d.restingHrBpm, rVal > 25.0 {
                let zH = (log(hVal) - lnHrvBase.mean) / max(lnHrvBase.sigma, activeMethod.hrvFloorSigma)
                let zR = (rhrBase.mean - rVal) / max(rhrBase.sigma, 1.8)
                d.parasympatheticSaturationFlag = (zH <= -0.80 && zR >= 0.80) ? true : nil
            }

            // 5. Recompute Workout & Daily Strain + Peak-Anchored HRR (Bevel-style, independent of workout end!)
            let finalRhrRef = d.restingHrBpm ?? rhrBase.mean
            if !d.workouts.isEmpty {
                let dayPostWhoop1m = whoopDayBins.isEmpty
                    ? []
                    : DualSensorFusionEngine.expandBinsToOneMinutePoints(whoopDayBins, preserveBinExtrema: true)
                let dayWatchIntraday = watchRaw?.intradayHr5m ?? []

                d.workouts = d.workouts.map { w in
                    var copy = w
                    if let samples = copy.hrSamples, samples.count >= 2, let sEp = copy.startEpochSec {
                        let eEp = sEp + Int64(max(copy.totalDurationSec ?? (copy.durationMin * 60), 60))
                        var postPts: [TimedBiometricPoint] = dayPostWhoop1m.filter { pt in
                            guard let ep = pt.epochSec else { return false }
                            return ep >= eEp && ep <= eEp + 240
                        }
                        if postPts.isEmpty {
                            postPts = dayWatchIntraday.filter { pt in
                                guard let ep = pt.epochSec else { return false }
                                return ep >= eEp && ep <= eEp + 240
                            }
                        }
                        if let peakHrr = WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
                            workoutHrSamples: samples,
                            postWorkoutHrSamples: postPts,
                            workoutEndEpochSec: eEp,
                            rhrBpm: finalRhrRef,
                            maxHrBpm: maxHr
                        ) {
                            let shouldUpgrade = (copy.hrRecoveryPeakHrBpm == nil)
                                || (peakHrr.peakHrBpm >= (copy.hrRecoveryPeakHrBpm ?? 0))
                            if shouldUpgrade {
                                copy.hrRecovery1MinBpm = peakHrr.hrr1MinBpm
                                if let h2 = peakHrr.hrr2MinBpm { copy.hrRecovery2MinBpm = h2 }
                                copy.hrRecoveryPeakHrBpm = peakHrr.peakHrBpm
                                copy.hrRecoveryAfter1MinBpm = peakHrr.hrAt1MinBpm
                                copy.hrRecoveryPeakEpochSec = peakHrr.peakEpochSec
                            }
                        }
                    }

                    let bioMuscular = WhoopPhysiologyEngine.computeBiomechanicalMuscularLoad(
                        for: copy,
                        userWeightKg: config.profile.weightKg,
                        historicalBest1RMByExercise: histBest1RM
                    )
                    let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
                        durationMin: copy.durationMin,
                        kcal: copy.kcal,
                        avgHrBpm: copy.avgHrBpm,
                        rhrBpm: finalRhrRef,
                        maxHrBpm: maxHr,
                        banisterB: config.profile.sex.banisterB,
                        totalSets: copy.totalSets ?? 0,
                        totalVolumeKg: copy.totalVolumeKg ?? 0,
                        rpe: copy.rpe,
                        hrSamples: copy.hrSamples,
                        hrZoneSeconds6: copy.hrZoneSeconds6,
                        muscularLoadOverride: bioMuscular > 0 ? bioMuscular : nil
                    )
                    copy.strainScore = ws.strain21
                    copy.strainPct = ws.strainPct
                    return copy
                }

                // Propagate the day's best peak-anchored workout HRR into `d.hrRecoveryBpm` so Fitness,
                // CardioMetricDetailScreen & Biología always match the peak-anchored workout recovery!
                if let bestPeakHrr = d.workouts
                    .compactMap({ wk -> (peak: Int, hrr: Double)? in
                        guard let hrr = wk.hrRecovery1MinBpm, hrr >= 4.0 else { return nil }
                        return (wk.hrRecoveryPeakHrBpm ?? wk.maxHrBpm ?? 0, hrr)
                    })
                    .max(by: { lhs, rhs in
                        if abs(lhs.peak - rhs.peak) >= 2 { return lhs.peak < rhs.peak }
                        return lhs.hrr < rhs.hrr
                    }) {
                    d.hrRecoveryBpm = AppleHealthExportImporter.round1(bestPeakHrr.hrr)
                }
            }
            if let strainPair = WhoopPhysiologyEngine.computeBevelStrain(
                profile: config.profile,
                rhrBpm: finalRhrRef,
                hrZoneMinutes: d.hrZoneMinutes,
                workouts: d.workouts,
                activeKcal: d.activeKcal.map(Double.init),
                historicalBest1RMByExercise: histBest1RM,
                observedPeakHrBpm: observedPeak,
                hrZone0Minutes: d.hrZone0Minutes,
                stepsCount: d.stepsCount
            ) {
                d.strain21 = strainPair.strain21
                d.strainPct = strainPair.strainPct
                prevDayStrain21 = strainPair.strain21
                prevDayStrainPct = strainPair.strainPct
            } else {
                d.strain21 = nil
                d.strainPct = nil
                prevDayStrain21 = 0.0
                prevDayStrainPct = 0
            }

            // 6. M3 Continuous Body Battery v3 (passing real Watch NEAT steps/kcal + WHOOP motion + confirmed naps!)
            let confirmedNapSpans: [ClosedRange<Int64>] = (d.napSessions ?? [])
                .filter { $0.status == .confirmed }
                .map { $0.startEpochSec...$0.endEpochSec }
            let wkLoadSpans: [(span: ClosedRange<Int64>, strainPct: Int)] = d.workouts.compactMap { w in
                guard let sEp = w.startEpochSec else { return nil }
                let eEp = sEp + Int64(max(w.totalDurationSec ?? (w.durationMin * 60), 60))
                return (sEp...eEp, max(w.strainPct, 1))
            }
            var motionBuckets: [Int: Double] = [:]
            for b in whoopDayBins {
                if let m = b.motionDeltaG {
                    motionBuckets[min(max(b.minuteOfDay / 5, 0), 287)] = m
                }
            }
            let nextSleepStartEp: Int64? = {
                guard dayIdx + 1 < sortedIsos.count else { return nil }
                let nextIso = sortedIsos[dayIdx + 1]
                return watchRawByDate[nextIso]?.sleepSession?.startEpochSec
                    ?? existingHistory[nextIso]?.sleepSession?.startEpochSec
            }()

            if !d.stressSamples5m.isEmpty || d.hasRecordedSleep || !confirmedNapSpans.isEmpty {
                let isContinuous: Bool = {
                    guard let prevE = prevDayEndEnergy, prevE.isFinite else { return false }
                    if let pEp = prevDayEndEpoch, let firstEp = d.stressSamples5m.first?.epochSec {
                        return (firstEp - pEp) <= 24 * 3600
                    }
                    return true
                }()
                let startEnergy: Double = {
                    if isContinuous, let carried = prevDayEndEnergy { return carried }
                    if d.hasRecordedSleep {
                        return Double(max(min((d.recoveryPct ?? d.sleepPct ?? 65) - 42, 38), 16))
                    }
                    return Double(d.recoveryPct ?? d.sleepPct ?? 55)
                }()
                let heatLevel = (curDate.map { cal.isDateInToday($0) } == true) ? config.todayHeatStressLevel : 0
                let energy5m = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
                    stressSamples: d.stressSamples5m,
                    startingEnergy: startEnergy,
                    recoveryPct: d.recoveryPct,
                    sleepPct: d.sleepPct,
                    sleepStartEpoch: d.sleepSession?.startEpochSec,
                    sleepEndEpoch: d.sleepSession?.endEpochSec,
                    workoutSpans: [],
                    asleepMinutes: d.asleepMinutes,
                    dayStartEpoch: dayStartEp,
                    nextSleepStartEpoch: nextSleepStartEp,
                    napSpans: confirmedNapSpans,
                    workoutLoadSpans: wkLoadSpans,
                    heatStressLevel: heatLevel,
                    stepBuckets5m: stepBuckets,
                    activeKcalBuckets5m: kcalBuckets,
                    motionBuckets5m: motionBuckets
                )
                if let lastPt = energy5m.last {
                    d.energySamples5m = energy5m
                    d.energyBankPercent = Int(lastPt.value.rounded())
                    prevDayEndEnergy = lastPt.value
                    prevDayEndEpoch = lastPt.epochSec
                    // Annotate exact Body Battery recharge gained during each confirmed nap!
                    if var naps = d.napSessions, !naps.isEmpty {
                        for nIdx in naps.indices where naps[nIdx].status == .confirmed {
                            let sEp = naps[nIdx].startEpochSec
                            let eEp = naps[nIdx].endEpochSec
                            let before = energy5m.last(where: { ($0.epochSec ?? 0) <= sEp })?.value
                            let after = energy5m.last(where: { ($0.epochSec ?? 0) <= eEp })?.value
                            if let b = before, let a = after, a > b {
                                naps[nIdx].energyRechargePct = max(Int((a - b).rounded()), 1)
                            }
                        }
                        d.napSessions = naps
                    }
                }
            }

            // 7. Advance isolated causal baselines AFTER computing today
            if d.hasRecordedSleep, let h = d.hrvMs, h > 2.0 {
                if finalIsMindful {
                    priorLnHrvMindful.append(log(h))
                } else if finalIsWhoopBle {
                    priorLnHrvWhoopBle.append(log(h))
                } else if finalIsHelio {
                    priorLnHrvHelio.append(log(h))
                } else {
                    switch finalPoolMethod {
                    case .appleHealth:
                        priorLnHrvSdnn.append(log(h))
                    case .whoop:
                        priorLnHrvWhoopWatch.append(log(h))
                        if finalIsAfibDense { priorLnHrvWhoopHighDensity.append(log(h)) }
                    case .bevel:
                        priorLnHrvBevel.append(log(h))
                        if finalIsAfibDense { priorLnHrvBevelHighDensity.append(log(h)) }
                    }
                }
            }
            if d.hasRecordedSleep, let r = d.restingHrBpm {
                if rhrIsWhoopBle {
                    priorRhrWhoopBle.append(r)
                } else if rhrIsHelio {
                    priorRhrHelio.append(r)
                } else {
                    priorRhrWatch.append(r)
                }
            }
            if let rr = d.respRateRpm { priorResp.append(rr) }
            if d.hasRecordedSleep, let t = d.wristTempAbsoluteC, (29.5...41.0).contains(t) {
                // Exclude extreme fever/loose-strap outlier nights (|t - baseline| > 1.2 °C once >= 5 nights exist)
                // so a bad night never biases future baselines (matching OpenStrap BodySignals & Zepp!).
                if hkTempIsHelio {
                    if dayTempIsVerifiedHelioBle {
                        let refBase = priorTempHelioBle.count >= 5
                            ? DualSensorFusionEngine.computeCleanTempBaseline(pool: priorTempHelioBle, windowSize: 30)
                            : nil
                        if refBase == nil || abs(t - refBase!) <= 1.2 {
                            priorTempHelioBle.append(t)
                        }
                    } else {
                        let refBase = priorTempHelioHk.count >= 5
                            ? DualSensorFusionEngine.computeCleanTempBaseline(pool: priorTempHelioHk, windowSize: 30)
                            : nil
                        if refBase == nil || abs(t - refBase!) <= 1.2 {
                            priorTempHelioHk.append(t)
                        }
                    }
                } else {
                    let refBase = priorTempWatch.count >= 5
                        ? DualSensorFusionEngine.computeCleanTempBaseline(pool: priorTempWatch, windowSize: 30)
                        : nil
                    if refBase == nil || abs(t - refBase!) <= 1.2 {
                        priorTempWatch.append(t)
                    }
                }
            }
            if let l = d.liveHrBpm, l > 35 { priorDaytimeHr.append(Double(l)) }
            let overnightBins = overnightBins(forWakeDateIso: iso, cache: whoopCacheByDate, calendar: cal)
            if !overnightBins.isEmpty {
                let sEp = d.sleepSession?.startEpochSec
                let eEp = d.sleepSession?.endEpochSec
                let sleepTempBins: [WhoopBleFiveMinBin] = {
                    if let sEp, let eEp, eEp > sEp {
                        return overnightBins.filter { $0.epochSec >= sEp && $0.epochSec <= eEp && ($0.offWristSec ?? 0) < 180 }
                    }
                    return overnightBins.filter { $0.minuteOfDay < 480 && ($0.offWristSec ?? 0) < 180 }
                }()
                let raws = sleepTempBins.compactMap(\.skinTempRawMedian)
                if raws.count >= 3 {
                    let s = raws.sorted()
                    let nightMed = Double(s[s.count / 2])
                    let devFam = whoopCacheByDate[iso]?.deviceFamilyRaw ?? prevIso.flatMap { whoopCacheByDate[$0]?.deviceFamilyRaw } ?? "whoop4"
                    if devFam == "whoop5" {
                        priorWhoop5TempRaw.append(nightMed)
                    } else {
                        priorWhoop4TempRaw.append(nightMed)
                    }
                }
            }
            if !whoopDayBins.isEmpty {
                let sEp = d.sleepSession?.startEpochSec
                let eEp = d.sleepSession?.endEpochSec
                let awakeWhoopRmssd = whoopDayBins.compactMap { b -> Double? in
                    guard let rm = b.rmssdMs, (8.0...220.0).contains(rm) else { return nil }
                    if let s = sEp, let e = eEp, b.epochSec >= s && b.epochSec <= e { return nil }
                    if let ns = nextSleepStartEp, b.epochSec >= ns { return nil }
                    return rm
                }
                if awakeWhoopRmssd.count >= 4, let medDayRmssd = WhoopPhysiologyEngine.robustMedian(awakeWhoopRmssd) {
                    priorDaytimeLnRmssdWhoop.append(log(medDayRmssd))
                }
            }
            if !watchDayHrvTuples.isEmpty {
                let sEp = d.sleepSession?.startEpochSec
                let eEp = d.sleepSession?.endEpochSec
                let awakeWatchDayHrv = watchDayHrvTuples.compactMap { ep, val -> Double? in
                    if let s = sEp, let e = eEp, ep >= s && ep <= e { return nil }
                    if let ns = nextSleepStartEp, ep >= ns { return nil }
                    return val
                }
                if !awakeWatchDayHrv.isEmpty {
                    let meanWatchDayHrv = awakeWatchDayHrv.reduce(0, +) / Double(awakeWatchDayHrv.count)
                    if meanWatchDayHrv > 2.0 {
                        if dayIsHelioPrimary {
                            priorDaytimeLnRmssdHelio.append(log(meanWatchDayHrv))
                        } else {
                            priorDaytimeLnHrvWatch.append(log(meanWatchDayHrv))
                        }
                    }
                }
            }

            reconciled[iso] = d
        }

        return reconciled
    }
}
