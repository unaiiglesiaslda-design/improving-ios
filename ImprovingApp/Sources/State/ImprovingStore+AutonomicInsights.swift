import Foundation

// MARK: - Store Accessors for Tier-1 Real Autonomic Insights (Nocturnal HR Curve, Mental vs Physical Stress, HRV CV% & Peak Window)

extension ImprovingStore {

    /// 1. Nocturnal HR Curve Morphology + Truly Restorative Sleep Hours (100% real sensor data).
    func nocturnalHrMorphology(for dateIso: String? = nil) -> NocturnalHrMorphologyReport? {
        ensureDerivedCacheFresh(observing: [.biometrics])
        let iso = dateIso ?? selectedDateIso
        if let hit = cachedNocturnalHrMorphology[iso] { return hit }
        guard let day = activeHistory[iso], day.hasRecordedSleep else {
            cachedNocturnalHrMorphology.updateValue(nil, forKey: iso)
            return nil
        }

        let anchorDate = isoFormatter.date(from: iso) ?? selectedDate
        let prevDate = Calendar.current.date(byAdding: .day, value: -1, to: anchorDate)
        let prevIso = prevDate.map { isoFormatter.string(from: $0) }

        // Gather real WHOOP 5-min bins spanning the sleep window (evening of previous day + morning of `iso`)
        var nightWhoopBins: [WhoopBleFiveMinBin] = []
        let startEp = day.sleepSession?.startEpochSec
        let endEp = day.sleepSession?.endEpochSec

        func appendMatchingBins(from cache: WhoopBleDailySensorCache?, isPrevDay: Bool) {
            guard let cache else { return }
            for b in cache.binsByMinute.values {
                if let s = startEp, let e = endEp, e > s {
                    if b.epochSec >= s - 600 && b.epochSec <= e + 600 {
                        nightWhoopBins.append(b)
                    }
                } else {
                    if isPrevDay && b.minuteOfDay >= 20 * 60 {
                        nightWhoopBins.append(b)
                    } else if !isPrevDay && b.minuteOfDay <= 11 * 60 {
                        nightWhoopBins.append(b)
                    }
                }
            }
        }
        if let pIso = prevIso {
            appendMatchingBins(from: whoopSensorCacheByDate[pIso], isPrevDay: true)
        }
        appendMatchingBins(from: whoopSensorCacheByDate[iso], isPrevDay: false)

        // Derive real waking daytime reference HR (today or previous day) for clinical Dip % calculation
        let sleepRange: ClosedRange<Int>? = (iso == selectedDateIso) ? sleepWindowMinutes : sleepWindowMinutesForDate(iso)
        let wakingHrs: [Double] = {
            var vals: [Double] = []
            if let wc = whoopSensorCacheByDate[iso] {
                for b in wc.binsByMinute.values where b.hrSampleCount > 0 && (40.0...175.0).contains(b.avgHrBpm) {
                    if let sr = sleepRange, sr.contains(b.minuteOfDay) { continue }
                    if b.minuteOfDay >= 8 * 60 && b.minuteOfDay <= 22 * 60 {
                        vals.append(b.avgHrBpm)
                    }
                }
            }
            if vals.count < 8, let wr = watchRawByDate[iso] {
                for pt in wr.intradayHr5m where (40.0...175.0).contains(pt.value) && pt.isWorkout != true {
                    if let sr = sleepRange, sr.contains(pt.minuteOfDay) { continue }
                    if pt.minuteOfDay >= 8 * 60 && pt.minuteOfDay <= 22 * 60 {
                        vals.append(pt.value)
                    }
                }
            }
            if vals.count < 8, let pIso = prevIso, let pwc = whoopSensorCacheByDate[pIso] {
                for b in pwc.binsByMinute.values where b.hrSampleCount > 0 && (40.0...175.0).contains(b.avgHrBpm) {
                    if b.minuteOfDay >= 9 * 60 && b.minuteOfDay <= 21 * 60 {
                        vals.append(b.avgHrBpm)
                    }
                }
            }
            if vals.count < 8, let pIso = prevIso, let pwr = watchRawByDate[pIso] {
                for pt in pwr.intradayHr5m where (40.0...175.0).contains(pt.value) && pt.isWorkout != true {
                    if pt.minuteOfDay >= 9 * 60 && pt.minuteOfDay <= 21 * 60 {
                        vals.append(pt.value)
                    }
                }
            }
            return vals
        }()
        let daytimeRefHr: Double? = wakingHrs.count >= 6
            ? (wakingHrs.reduce(0, +) / Double(wakingHrs.count))
            : nil

        // 14–30d personal RHR & HRV baselines strictly from real history
        let rhrBase = trailingBaselineMean(before: anchorDate, days: 30) { $0.restingHrBpm }
        let hrvBase = trailingBaselineMean(before: anchorDate, days: 30) { $0.hrvMs }

        let report = AutonomicDeepInsightsEngine.computeNocturnalHrMorphology(
            daySummary: day,
            whoopNightBins: nightWhoopBins,
            daytimeReferenceHrBpm: daytimeRefHr,
            personalRhrBaselineBpm: rhrBase,
            personalHrvBaselineMs: hrvBase
        )
        cachedNocturnalHrMorphology.updateValue(report, forKey: iso)
        return report
    }

    /// 2. Mental (Non-Metabolic) vs. Physical Stress Separation (100% real HR + Motion/Steps/Kcal/Workouts).
    func mentalPhysicalStress(for dateIso: String? = nil) -> MentalPhysicalStressReport {
        ensureDerivedCacheFresh(observing: [.biometrics, .nutrition])
        let iso = dateIso ?? selectedDateIso
        if let hit = cachedMentalPhysicalStress[iso] { return hit }
        let anchorDate = isoFormatter.date(from: iso) ?? selectedDate
        let day = activeHistory[iso]
        let watchRaw = watchRawByDate[iso]
        let whoopCache = whoopSensorCacheByDate[iso]

        let rhrBase = trailingBaselineMean(before: anchorDate, days: 30) { $0.restingHrBpm }
            ?? day?.restingHrBpm
            ?? (dataAvailability.hasRestingHrData ? restingHrBpm : 58.0)
        let hrvBase = trailingBaselineMean(before: anchorDate, days: 30) { $0.hrvMs }
            ?? day?.hrvMs

        let sleepRange: ClosedRange<Int>? = (iso == selectedDateIso) ? sleepWindowMinutes : sleepWindowMinutesForDate(iso)
        let workoutRanges: [ClosedRange<Int>] = workoutMinuteRanges(for: day, dateIso: iso)

        // Calendar events for that date (strictly respecting user's privacy setting)
        let calPrivacy = effectiveCalendarPrivacyMode
        let calEvents: [CalendarEventDigest] = {
            guard calendarSyncEnabled, calPrivacy != .disabled, let snap = calendarContextSnapshot else { return [] }
            if snap.todayBrief.dateIso == iso { return snap.todayBrief.events }
            if snap.tomorrowBrief.dateIso == iso { return snap.tomorrowBrief.events }
            return snap.upcomingDays.first(where: { $0.dateIso == iso })?.events ?? []
        }()

        let dayStartEp = Calendar.current.startOfDay(for: anchorDate).timeIntervalSince1970
        let dayMeals = mealsByDate[iso] ?? []

        let report = AutonomicDeepInsightsEngine.computeMentalPhysicalStress(
            daySummary: day,
            watchRaw: watchRaw,
            whoopCache: whoopCache,
            personalRhrBpm: rhrBase,
            personalHrvMs: hrvBase,
            sleepWindowMinutes: sleepRange,
            workoutRanges: workoutRanges,
            calendarEvents: calEvents,
            calendarPrivacyMode: calPrivacy,
            meals: dayMeals,
            dayStartEpoch: dayStartEp
        )
        cachedMentalPhysicalStress[iso] = report
        return report
    }

    /// 3. HRV Stability (`lnRMSSD CV%`), False-Green Parasympathetic Saturation & Peak Supercompensation Window.
    func hrvStabilityAndPeak(for dateIso: String? = nil) -> HrvStabilityAndPeakReport {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness])
        let iso = dateIso ?? selectedDateIso
        if let hit = cachedHrvStability[iso] { return hit }
        let anchorDate = isoFormatter.date(from: iso) ?? selectedDate
        let cardio = trainingLoadAnalysis(tab: .cardio, spanDays: 14, windowPageOffset: 0)
        let overtrain: OvertrainingDeloadAssessment? = (iso == selectedDateIso) ? overtrainingAssessment : nil

        let report = AutonomicDeepInsightsEngine.computeHrvStabilityAndPeak(
            history: activeHistory,
            anchorDate: anchorDate,
            cardioLoad: cardio,
            overtraining: overtrain
        )
        cachedHrvStability[iso] = report
        return report
    }

    // MARK: - Private Helpers

    private func trailingBaselineMean(before anchor: Date, days: Int, extractor: (RealBiometricDaySummary) -> Double?) -> Double? {
        let cal = Calendar.current
        var vals: [Double] = []
        for offset in 0..<days {
            guard let dt = cal.date(byAdding: .day, value: -offset, to: anchor) else { continue }
            let k = isoFormatter.string(from: dt)
            if let s = activeHistory[k], let v = extractor(s), v > 0 {
                vals.append(v)
            }
        }
        guard vals.count >= 3 else { return nil }
        return vals.reduce(0, +) / Double(vals.count)
    }

    private func sleepWindowMinutesForDate(_ iso: String) -> ClosedRange<Int>? {
        guard let sess = activeHistory[iso]?.sleepSession else { return nil }
        let cal = Calendar.current
        let parseMin: (String) -> Int? = { txt in
            let parts = txt.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
            return h * 60 + m
        }
        let sMin: Int? = {
            if let ep = sess.startEpochSec {
                let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(ep)))
                return (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
            return sess.startTimeLabel.flatMap(parseMin)
        }()
        let eMin: Int? = {
            if let ep = sess.endEpochSec {
                let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(ep)))
                return (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
            return sess.endTimeLabel.flatMap(parseMin)
        }()
        guard let endM = eMin else { return nil }
        let clampedEnd = min(max(endM, 0), 1439)
        let startM = sMin ?? 0
        if startM <= endM {
            let clampedStart = min(max(startM, 0), clampedEnd)
            return clampedStart...clampedEnd
        } else {
            // Crossed midnight: on wake date `iso`, sleep spans 00:00 ... wake time
            return 0...clampedEnd
        }
    }

    private func workoutMinuteRanges(for day: RealBiometricDaySummary?, dateIso: String) -> [ClosedRange<Int>] {
        guard let day, !day.workouts.isEmpty else { return [] }
        let cal = Calendar.current
        var ranges: [ClosedRange<Int>] = []
        for w in day.workouts {
            if let startEp = w.startEpochSec {
                let startDt = Date(timeIntervalSince1970: TimeInterval(startEp))
                let c = cal.dateComponents([.hour, .minute], from: startDt)
                let sMin = max(0, (c.hour ?? 0) * 60 + (c.minute ?? 0))
                let eMin = min(1439, sMin + max(w.durationMin, 5))
                if sMin <= eMin { ranges.append(sMin...eMin) }
            } else {
                // Parse timeRange like "18:00 - 19:00"
                let parts = w.timeRange.components(separatedBy: CharacterSet(charactersIn: "-–"))
                if parts.count >= 2,
                   let s = WhoopPhysiologyEngine.parseTimeLabelToMinutes(parts[0].trimmingCharacters(in: .whitespaces)),
                   let e = WhoopPhysiologyEngine.parseTimeLabelToMinutes(parts[1].trimmingCharacters(in: .whitespaces)),
                   s <= e {
                    ranges.append(max(0, s)...min(1439, e))
                }
            }
        }
        return ranges
    }
}
