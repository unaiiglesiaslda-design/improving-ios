import Foundation
import Observation

// MARK: - Derived Tab Cache Prewarming & Sleep-Anchored Intraday/Vital Series

extension ImprovingStore {

    /// Pre-warms lightweight pure-data caches for Hoy, Diario, Fitness, and Biología synchronously.
    func prewarmTabDataCachesIfNeeded() {
        _ = intradayHeartRateSummary(includeLiveTelemetry: false)
        _ = latestBiometricsIndex
        _ = muscleGroupSnapshots()
        _ = trainingLoadAnalysis(tab: .cardio, spanDays: 31)
        _ = trainingLoadAnalysis(tab: .muscular, spanDays: 31)
        _ = biologicalAgeSnapshot()
        _ = paceOfAgingSnapshot()
        _ = activeJournalCatalogItems
    }

    /// Cooperatively pre-warms heavy pure-data caches across Hoy, Diario, Fitness, and Biología
    /// in tiny yielded slices right after cold launch so the splash & 120 Hz scroll stay silky smooth
    /// AND the very first tap on any bottom tab hits warm O(1) caches with zero frame hitch.
    func prewarmTabDataCachesStaggered() async {
        let slicePauseNs: UInt64 = 16_000_000 // 16 ms gap keeps ProMotion 120 Hz scroll/animations fluid
        guard !Task.isCancelled else { return }
        _ = intradayHeartRateSummary(includeLiveTelemetry: false)
        try? await Task.sleep(nanoseconds: slicePauseNs)
        guard !Task.isCancelled else { return }
        _ = latestBiometricsIndex
        _ = trainingLoadAnalysis(tab: .cardio, spanDays: 14)
        try? await Task.sleep(nanoseconds: slicePauseNs)
        guard !Task.isCancelled else { return }
        _ = computeWeeklyReview()
        try? await Task.sleep(nanoseconds: slicePauseNs)
        guard !Task.isCancelled else { return }
        _ = muscleGroupSnapshots()
        try? await Task.sleep(nanoseconds: slicePauseNs)
        guard !Task.isCancelled else { return }
        _ = trainingLoadAnalysis(tab: .cardio, spanDays: 31)
        try? await Task.sleep(nanoseconds: slicePauseNs)
        guard !Task.isCancelled else { return }
        _ = trainingLoadAnalysis(tab: .muscular, spanDays: 31)
        try? await Task.sleep(nanoseconds: slicePauseNs)
        guard !Task.isCancelled else { return }
        _ = biologicalAgeSnapshot()
        try? await Task.sleep(nanoseconds: slicePauseNs)
        guard !Task.isCancelled else { return }
        _ = paceOfAgingSnapshot()
        try? await Task.sleep(nanoseconds: slicePauseNs)
        guard !Task.isCancelled else { return }
        _ = activeJournalCatalogItems
    }

    // MARK: - Health Monitor Night/Day Continuous Vital Series & 24h Daytime HR Summary

    /// Returns timestamped nocturnal or daytime readings for VFC, SpO₂, or FR on `dateIso` (defaults to `selectedDateIso`),
    /// anchored strictly to real sleep boundaries (NEVER midnight 00:00!):
    /// - **Noche**: strictly inside Day D's recorded sleep session `[S_D, E_D]` (empty if no sleep was recorded).
    /// - **Día**: strictly AFTER Day D's sleep ends (`> max(E_D, latestNightSample)`) through Day D+1's sleep start (`< S_{D+1}`),
    ///   seamlessly spanning past 00:00 when awake late at night and excluding pre-sleep 00:00..S_D readings (which belong to D-1).
    /// Memoized in `cachedHealthMonitorSeries` (cleared on biometrics/raw-sensor/fusion fingerprint changes).
    func healthMonitorVitalSeries(
        for kind: HealthMetricKind,
        period: VitalMonitoringPeriod,
        dateIso: String? = nil
    ) -> HealthMonitorVitalSeriesSnapshot {
        ensureDerivedCacheFresh(observing: .biometrics)
        let iso = dateIso ?? selectedDateIso
        let minuteBucket: Int = (period == .day) ? Int(Date().timeIntervalSince1970 / 120) : 0
        let cacheKey = "\(kind.rawValue)#\(period.rawValue)#\(iso)#\(minuteBucket)"
        if let cached = cachedHealthMonitorSeries[cacheKey] {
            return cached
        }

        let cal = Calendar.current
        let anchorDate = isoFormatter.date(from: iso)
        let prevAnchorDate = anchorDate.flatMap { cal.date(byAdding: .day, value: -1, to: $0) }
        let nextAnchorDate = anchorDate.flatMap { cal.date(byAdding: .day, value: 1, to: $0) }
        let prevIso = prevAnchorDate.map { isoFormatter.string(from: $0) }
        let nextIso = nextAnchorDate.map { isoFormatter.string(from: $0) }

        let summary = realHistory[iso]
        let raw = watchRawByDate[iso]
        let nextRaw = nextIso.flatMap { watchRawByDate[$0] }
        let whoopDay = whoopSensorCacheByDate[iso]
        let whoopNext = nextIso.flatMap { whoopSensorCacheByDate[$0] }
        let sess = summary?.sleepSession ?? raw?.sleepSession
        let prevSess = prevIso.flatMap { realHistory[$0]?.sleepSession ?? watchRawByDate[$0]?.sleepSession }
        let nextSess = nextIso.flatMap { realHistory[$0]?.sleepSession ?? watchRawByDate[$0]?.sleepSession }

        let whoopLabel = ((whoopDay?.deviceFamilyRaw ?? whoopNext?.deviceFamilyRaw) == "whoop5") ? "WHOOP 5.0" : "WHOOP 4.0"
        let watchOrHelioLabel = (raw?.primaryWearableSourceLabel ?? nextRaw?.primaryWearableSourceLabel ?? "Apple Watch")
            .replacingOccurrences(of: " BLE", with: "")

        let dayStartCalEp: Int64? = anchorDate.map { Int64(cal.startOfDay(for: $0).timeIntervalSince1970) }
        let nextDayStartCalEp: Int64? = nextAnchorDate.map { Int64(cal.startOfDay(for: $0).timeIntervalSince1970) }
        let nowEp = Int64(Date().timeIntervalSince1970)

        func dedupeAndSortChrono(_ pts: [TimedBiometricPoint]) -> [TimedBiometricPoint] {
            var seenEp = Set<Int64>()
            seenEp.reserveCapacity(pts.count)
            var unique: [TimedBiometricPoint] = []
            unique.reserveCapacity(pts.count)
            for p in pts {
                if let ep = p.epochSec, ep > 0 {
                    if seenEp.insert(ep).inserted { unique.append(p) }
                } else {
                    unique.append(p)
                }
            }
            return unique.sorted {
                let a = $0.epochSec ?? Int64($0.minuteOfDay * 60)
                let b = $1.epochSec ?? Int64($1.minuteOfDay * 60)
                if a != b { return a < b }
                return $0.minuteOfDay < $1.minuteOfDay
            }
        }

        func filterNightSamples(
            _ pts: [TimedBiometricPoint],
            for targetSession: SleepSessionDetail?,
            wakeMarginSec: Int64
        ) -> [TimedBiometricPoint] {
            guard let s = targetSession?.startEpochSec, let e = targetSession?.endEpochSec, e > s else {
                return []
            }
            let lo = s - 900
            let hi = e + wakeMarginSec
            return dedupeAndSortChrono(pts.filter { pt in
                guard let ep = pt.epochSec, ep > 0 else { return true }
                return ep >= lo && ep <= hi
            })
        }

        func resolveNightHrv(
            for targetSession: SleepSessionDetail?,
            directFallback: [TimedBiometricPoint]?
        ) -> [TimedBiometricPoint] {
            if let sPts = targetSession?.sleepHrvSamples, !sPts.isEmpty {
                let filtered = filterNightSamples(sPts, for: targetSession, wakeMarginSec: 900)
                if !filtered.isEmpty { return filtered }
            }
            if let hPts = directFallback, !hPts.isEmpty {
                return filterNightSamples(hPts, for: targetSession, wakeMarginSec: 900)
            }
            return []
        }

        /// Computes the exact waking-day epoch window anchored to sleep end -> next sleep start (with zero overlap into Day D+1's Noche).
        func wakingDayEpochBounds(
            latestNightSampleEp: Int64?,
            earliestNextNightSampleEp: Int64?
        ) -> (start: Int64, startInclusive: Bool, end: Int64)? {
            func cappedNextSleepCeiling(floor: Int64) -> Int64? {
                guard let ns = nextSess?.startEpochSec, ns > floor else { return nil }
                if let en = earliestNextNightSampleEp, en > floor {
                    return min(ns, en)
                }
                return ns
            }

            let daySeconds: Int64 = 86_400
            let sixHours: Int64 = 21_600
            let nowCeiling: Int64 = nowEp + 60

            if let s = sess?.startEpochSec, let e = sess?.endEpochSec, e > s {
                let wakeFloor: Int64 = max(e, latestNightSampleEp ?? e)
                let endBound: Int64
                if let ns = cappedNextSleepCeiling(floor: wakeFloor) {
                    endBound = ns
                } else {
                    let wakePlusDay: Int64 = wakeFloor + daySeconds
                    let baseCalEnd: Int64 = nextDayStartCalEp ?? wakePlusDay
                    let postMidnightCap: Int64 = min(baseCalEnd + sixHours, wakePlusDay)
                    endBound = min(postMidnightCap, nowCeiling)
                }
                guard endBound > wakeFloor else { return nil }
                return (wakeFloor, false, endBound)
            }
            // No recorded sleep for Day D yet: symmetric handoff with Day D-1's postMidnightCap so zero seconds drop or double-count.
            guard let calStart = dayStartCalEp, let calNext = nextDayStartCalEp else { return nil }
            let fallbackStart: Int64
            if let prevEnd = prevSess?.endEpochSec {
                let prevLimit: Int64 = min(calStart + sixHours, prevEnd + daySeconds)
                fallbackStart = max(calStart, prevLimit)
            } else {
                fallbackStart = calStart
            }
            let endBound: Int64 = cappedNextSleepCeiling(floor: fallbackStart) ?? min(calNext, nowCeiling)
            guard endBound > fallbackStart else { return nil }
            return (fallbackStart, true, endBound)
        }

        func isInsideWakingDay(_ ep: Int64?, bounds: (start: Int64, startInclusive: Bool, end: Int64)?) -> Bool {
            guard let b = bounds, let ep, ep > 0 else { return false }
            let afterStart = b.startInclusive ? (ep >= b.start) : (ep > b.start)
            return afterStart && ep < b.end
        }

        let pooledWhoopBins: [WhoopBleFiveMinBin] = (whoopDay?.sortedBins ?? []) + (whoopNext?.sortedBins ?? [])

        func makeSnap(
            samples: [TimedBiometricPoint],
            source: String,
            emptyHint: String,
            isFiveMinGrid: Bool = false
        ) -> HealthMonitorVitalSeriesSnapshot {
            let clean = source.replacingOccurrences(of: " BLE", with: "")
            let up = clean.uppercased()
            let isW = up.contains("WHOOP")
            let isH = up.contains("HELIO") || up.contains("AMAZFIT")
            let density: String = (isFiveMinGrid && samples.count >= 4)
                ? "\(samples.count) lecturas · cada 5 min"
                : "\(samples.count) \(samples.count == 1 ? "lectura" : "lecturas")"
            return HealthMonitorVitalSeriesSnapshot(
                period: period,
                samples: samples,
                sourceLabel: clean,
                isWhoop: isW,
                isHelio: isH,
                densityLabel: density,
                emptyHint: emptyHint
            )
        }

        let result: HealthMonitorVitalSeriesSnapshot
        switch kind {
        case .hrv:
            let nightPts = resolveNightHrv(for: sess, directFallback: raw?.helioDirectNightHrv5m)

            if period == .night {
                let src = sess?.sleepHrvSourceLabel ?? summary?.hrvSourceDeviceLabel ?? watchOrHelioLabel
                let isW = src.uppercased().contains("WHOOP")
                result = makeSnap(
                    samples: nightPts,
                    source: src,
                    emptyHint: "No hay mediciones nocturnas de VFC registradas en esta fecha.",
                    isFiveMinGrid: isW
                )
            } else {
                let nextNightPts = resolveNightHrv(for: nextSess, directFallback: nextRaw?.helioDirectNightHrv5m)
                let dayBounds = wakingDayEpochBounds(
                    latestNightSampleEp: nightPts.compactMap(\.epochSec).max(),
                    earliestNextNightSampleEp: nextNightPts.compactMap(\.epochSec).min()
                )
                let whoopPts: [TimedBiometricPoint] = dedupeAndSortChrono(
                    pooledWhoopBins.compactMap { bin -> TimedBiometricPoint? in
                        guard let rmssd = bin.rmssdMs,
                              (6.0...260.0).contains(rmssd),
                              (bin.offWristSec ?? 0) < 120,
                              isInsideWakingDay(bin.epochSec, bounds: dayBounds) else {
                            return nil
                        }
                        return TimedBiometricPoint(
                            minuteOfDay: bin.minuteOfDay,
                            value: (rmssd * 10.0).rounded() / 10.0,
                            epochSec: bin.epochSec
                        )
                    }
                )

                let pooledWatchHrv = (raw?.daytimeHrvSamples ?? []) + (nextRaw?.daytimeHrvSamples ?? [])
                let watchPts: [TimedBiometricPoint] = dedupeAndSortChrono(
                    pooledWatchHrv.filter {
                        (6.0...260.0).contains($0.value) && isInsideWakingDay($0.epochSec, bounds: dayBounds)
                    }
                )

                let pickWhoop: Bool = {
                    switch dualSensorFusionMode {
                    case .whoopPrimary:
                        return !whoopPts.isEmpty
                    case .appleWatchPrimary:
                        return watchPts.isEmpty && !whoopPts.isEmpty
                    case .autoBestOfBoth:
                        return whoopPts.count >= 4 || (watchPts.isEmpty && !whoopPts.isEmpty)
                    }
                }()

                let chosenPts = pickWhoop ? whoopPts : watchPts
                let chosenSrc = pickWhoop ? whoopLabel : watchOrHelioLabel
                result = makeSnap(
                    samples: chosenPts,
                    source: chosenSrc,
                    emptyHint: "No hay mediciones diurnas de VFC en esta fecha. WHOOP registra VFC continua tras despertar y Apple Watch/Helio añaden lecturas en reposo.",
                    isFiveMinGrid: pickWhoop
                )
            }

        case .oxygenSaturation:
            let nightPts = filterNightSamples(sess?.sleepSpo2Samples ?? [], for: sess, wakeMarginSec: 2100)
            if period == .night {
                let src = sess?.sleepSpo2SourceLabel ?? sess?.sourceName ?? watchOrHelioLabel
                result = makeSnap(
                    samples: nightPts,
                    source: src,
                    emptyHint: "No hay mediciones nocturnas de SpO₂ en esta fecha."
                )
            } else {
                let nextNightPts = filterNightSamples(nextSess?.sleepSpo2Samples ?? [], for: nextSess, wakeMarginSec: 2100)
                let dayBounds = wakingDayEpochBounds(
                    latestNightSampleEp: nightPts.compactMap(\.epochSec).max(),
                    earliestNextNightSampleEp: nextNightPts.compactMap(\.epochSec).min()
                )
                let pooledSpo2 = (raw?.daytimeSpo2Samples ?? []) + (nextRaw?.daytimeSpo2Samples ?? [])
                let pts = dedupeAndSortChrono(
                    pooledSpo2.filter {
                        (60.0...100.0).contains($0.value) && isInsideWakingDay($0.epochSec, bounds: dayBounds)
                    }
                )
                result = makeSnap(
                    samples: pts,
                    source: watchOrHelioLabel,
                    emptyHint: "No hay mediciones diurnas de SpO₂ en esta fecha. Apple Watch registra lecturas en segundo plano y Helio Strap las guarda al hacer una medición puntual."
                )
            }

        case .respiratoryRate:
            let nightPts = filterNightSamples(sess?.sleepRespSamples ?? [], for: sess, wakeMarginSec: 2100)
            if period == .night {
                let src = sess?.sleepRespSourceLabel ?? sess?.sourceName ?? watchOrHelioLabel
                result = makeSnap(
                    samples: nightPts,
                    source: src,
                    emptyHint: "No hay mediciones nocturnas de frecuencia respiratoria en esta fecha."
                )
            } else {
                let nextNightPts = filterNightSamples(nextSess?.sleepRespSamples ?? [], for: nextSess, wakeMarginSec: 2100)
                let dayBounds = wakingDayEpochBounds(
                    latestNightSampleEp: nightPts.compactMap(\.epochSec).max(),
                    earliestNextNightSampleEp: nextNightPts.compactMap(\.epochSec).min()
                )
                let pooledResp = (raw?.daytimeRespSamples ?? []) + (nextRaw?.daytimeRespSamples ?? [])
                let watchPts = dedupeAndSortChrono(
                    pooledResp.filter {
                        (5.0...45.0).contains($0.value) && isInsideWakingDay($0.epochSec, bounds: dayBounds)
                    }
                )
                let whoopPts: [TimedBiometricPoint] = dedupeAndSortChrono(
                    pooledWhoopBins.compactMap { bin -> TimedBiometricPoint? in
                        guard let rr = bin.rsaRespRpm,
                              (5.0...45.0).contains(rr),
                              (bin.offWristSec ?? 0) < 120,
                              isInsideWakingDay(bin.epochSec, bounds: dayBounds) else {
                            return nil
                        }
                        return TimedBiometricPoint(
                            minuteOfDay: bin.minuteOfDay,
                            value: (rr * 10.0).rounded() / 10.0,
                            epochSec: bin.epochSec
                        )
                    }
                )

                let pickWhoop: Bool = {
                    switch dualSensorFusionMode {
                    case .whoopPrimary:
                        return !whoopPts.isEmpty
                    case .appleWatchPrimary:
                        return watchPts.isEmpty && !whoopPts.isEmpty
                    case .autoBestOfBoth:
                        return watchPts.isEmpty && !whoopPts.isEmpty
                    }
                }()
                let chosenPts = pickWhoop ? whoopPts : watchPts
                let chosenSrc = pickWhoop ? whoopLabel : watchOrHelioLabel
                result = makeSnap(
                    samples: chosenPts,
                    source: chosenSrc,
                    emptyHint: "No hay mediciones diurnas de frecuencia respiratoria en esta fecha. La mayoría de sensores la registran principalmente durante el sueño.",
                    isFiveMinGrid: pickWhoop
                )
            }

        default:
            result = makeSnap(samples: [], source: watchOrHelioLabel, emptyHint: "Sin mediciones detalladas en esta fecha.")
        }

        if cachedHealthMonitorSeries.count > 48 {
            cachedHealthMonitorSeries.removeAll(keepingCapacity: true)
        }
        cachedHealthMonitorSeries[cacheKey] = result
        return result
    }

    /// Fuses 5-minute intraday HR across WHOOP BLE cache, Apple Watch/HealthKit, and Amazfit Helio Strap for the
    /// compact Zepp-style daytime HR Home card, preserving true workout/bin extremes and live BLE readings on Today.
    ///
    /// - Parameter includeLiveTelemetry: Pass `false` inside parent views (`HoyScreen`, `DaytimeHeartRateHomeCard`,
    ///   `EnergiaScreen`) so 1 Hz BLE heartbeats NEVER trigger full-screen SwiftUI redraws while still returning
    ///   O(1)-cached historical curves, bands, min/avg/max, and fallback BPM.
    func intradayHeartRateSummary(
        for dateIso: String? = nil,
        includeLiveTelemetry: Bool = true
    ) -> IntradayHeartRateDaySummary {
        ensureDerivedCacheFresh(observing: .biometrics)
        let iso = dateIso ?? selectedDateIso
        let baseSummary: IntradayHeartRateDaySummary
        if let cached = cachedIntradayHrSummaries[iso] {
            baseSummary = cached
        } else {
            baseSummary = computeCachedBaseIntradayHeartRateSummary(for: iso)
            if cachedIntradayHrSummaries.count > 32 {
                cachedIntradayHrSummaries.removeAll(keepingCapacity: true)
            }
            cachedIntradayHrSummaries[iso] = baseSummary
        }

        guard includeLiveTelemetry else {
            return baseSummary
        }

        let todayIso = isoFormatter.string(from: Date())
        guard iso == todayIso,
              let liveBandHr = activeLiveBandHrBpm.flatMap({ (28...235).contains($0) ? $0 : nil }) else {
            return baseSummary
        }

        let whoopLbl = (whoopSensorCacheByDate[iso]?.deviceFamilyRaw == "whoop5") ? "WHOOP 5.0" : "WHOOP 4.0"
        let resolvedSource = baseSummary.sourceLabel ?? (whoopConnected ? whoopLbl : (helioConnected ? "Helio Strap" : nil))
        let hasCurve = !baseSummary.samples.isEmpty
        return IntradayHeartRateDaySummary(
            samples: baseSummary.samples,
            latestBpm: liveBandHr,
            latestTimeLabel: "En directo",
            isLive: true,
            minBpm: hasCurve ? baseSummary.minBpm : liveBandHr,
            maxBpm: hasCurve ? baseSummary.maxBpm : liveBandHr,
            avgBpm: hasCurve ? baseSummary.avgBpm : liveBandHr,
            restingHrBpm: baseSummary.restingHrBpm,
            sourceLabel: resolvedSource,
            workoutBands: baseSummary.workoutBands
        )
    }

    private func computeCachedBaseIntradayHeartRateSummary(for iso: String) -> IntradayHeartRateDaySummary {
        let summary = realHistory[iso]
        let raw = watchRawByDate[iso]
        let whoopDay = whoopSensorCacheByDate[iso]

        let cal = Calendar.current
        let anchorDate = isoFormatter.date(from: iso)
        let dayStartEp: Int64? = anchorDate.map { Int64(cal.startOfDay(for: $0).timeIntervalSince1970) }
        let dayEndEp: Int64? = anchorDate
            .flatMap { cal.date(byAdding: .day, value: 1, to: $0) }
            .map { Int64(cal.startOfDay(for: $0).timeIntervalSince1970) }

        let allWorkouts = summary?.workouts ?? raw?.workouts ?? []
        let workoutSpans: [ClosedRange<Int64>] = allWorkouts.compactMap { wk in
            guard let s = wk.startEpochSec else { return nil }
            let dur = Int64(max(wk.totalDurationSec ?? (wk.durationMin * 60), 60))
            return s...(s + dur)
        }

        // Visual shading bands on the 24h HR chart for workouts + confirmed naps (clipped to 0...1440 of `iso`)
        var activityBands: [HeartRateActivityBand] = []
        if let dStart = dayStartEp, let dEnd = dayEndEp, dEnd > dStart {
            func clippedMinuteRange(startEp: Int64, endEp: Int64) -> ClosedRange<Int>? {
                let s = max(startEp, dStart)
                let e = min(endEp, dEnd)
                guard e > s else { return nil }
                let sMin = min(max(Int((s - dStart) / 60), 0), 1435)
                let eMin = min(max(Int(((e - dStart) + 59) / 60), sMin + 5), 1440)
                return sMin...eMin
            }
            for wk in allWorkouts {
                guard let s = wk.startEpochSec else { continue }
                let dur = Int64(max(wk.totalDurationSec ?? (wk.durationMin * 60), 60))
                if let r = clippedMinuteRange(startEp: s, endEp: s + dur) {
                    activityBands.append(HeartRateActivityBand(range: r, title: wk.title, isNap: false))
                }
            }
            for nap in (summary?.detectedNapSpans ?? []) {
                if let r = clippedMinuteRange(startEp: nap.startEpochSec, endEp: nap.endEpochSec) {
                    activityBands.append(HeartRateActivityBand(range: r, title: "Siesta", isNap: true))
                }
            }
            activityBands.sort { $0.range.lowerBound < $1.range.lowerBound }
        }

        var whoopByMod: [Int: TimedBiometricPoint] = [:]
        if let bins = whoopDay?.binsByMinute {
            whoopByMod.reserveCapacity(bins.count)
            for (mod, bin) in bins where bin.hrSampleCount > 0 && (28.0...235.0).contains(bin.avgHrBpm) && (bin.offWristSec ?? 0) < 150 {
                let bucket = min(max((mod / 5) * 5, 0), 1435)
                let inWk = workoutSpans.contains { $0.contains(bin.epochSec) }
                whoopByMod[bucket] = TimedBiometricPoint(
                    minuteOfDay: bucket,
                    value: (bin.avgHrBpm * 10.0).rounded() / 10.0,
                    epochSec: bin.epochSec,
                    isWorkout: inWk
                )
            }
        }

        var watchByMod: [Int: TimedBiometricPoint] = [:]
        let rawHrPts = raw?.intradayHr5m ?? []
        watchByMod.reserveCapacity(rawHrPts.count)
        for pt in rawHrPts where (28.0...235.0).contains(pt.value) {
            let bucket = min(max((pt.minuteOfDay / 5) * 5, 0), 1435)
            let inWk = (pt.isWorkout ?? false) || (pt.epochSec.map { ep in workoutSpans.contains { $0.contains(ep) } } ?? false)
            watchByMod[bucket] = TimedBiometricPoint(
                minuteOfDay: bucket,
                value: (pt.value * 10.0).rounded() / 10.0,
                epochSec: pt.epochSec,
                isWorkout: inWk
            )
        }

        var mergedByMod: [Int: TimedBiometricPoint] = [:]
        mergedByMod.reserveCapacity(max(whoopByMod.count, watchByMod.count))
        var usedWhoop = false
        var usedWatch = false

        let preferWhoop: Bool = {
            switch dualSensorFusionMode {
            case .whoopPrimary: return !whoopByMod.isEmpty
            case .appleWatchPrimary: return false
            case .autoBestOfBoth: return whoopByMod.count >= watchByMod.count && !whoopByMod.isEmpty
            }
        }()

        let allMods = Set(whoopByMod.keys).union(watchByMod.keys).sorted()
        for mod in allMods {
            if preferWhoop {
                if let wp = whoopByMod[mod] {
                    mergedByMod[mod] = wp
                    usedWhoop = true
                } else if let hp = watchByMod[mod] {
                    mergedByMod[mod] = hp
                    usedWatch = true
                }
            } else {
                if let hp = watchByMod[mod] {
                    mergedByMod[mod] = hp
                    usedWatch = true
                } else if let wp = whoopByMod[mod] {
                    mergedByMod[mod] = wp
                    usedWhoop = true
                }
            }
        }

        let samples = allMods.compactMap { mergedByMod[$0] }
        let latestBpm: Int? = samples.last.map { Int($0.value.rounded()) }
            ?? summary?.liveHrBpm.flatMap { (28...235).contains($0) ? $0 : nil }
            ?? raw?.liveHrBpm.flatMap { (28...235).contains($0) ? $0 : nil }
        let latestTimeLabel: String? = samples.last.map {
            String(format: "%02d:%02d", ($0.minuteOfDay / 60) % 24, $0.minuteOfDay % 60)
        }

        // Derive Mín / Media / Máx strictly from the exact curve `samples` plotted on the chart
        // so stats ALWAYS match the visual curve 1:1 across WHOOP, Apple Watch, Helio Strap, and Fusion modes!
        var sumVal = 0.0
        var minVal = Double.greatestFiniteMagnitude
        var maxVal = -Double.greatestFiniteMagnitude
        for pt in samples {
            let v = pt.value
            sumVal += v
            if v < minVal { minVal = v }
            if v > maxVal { maxVal = v }
        }
        let avgBpm: Int? = samples.isEmpty ? nil : Int((sumVal / Double(samples.count)).rounded())
        let minBpm: Int? = samples.isEmpty ? nil : Int(minVal.rounded())
        let maxBpm: Int? = samples.isEmpty ? nil : Int(maxVal.rounded())
        let restingHrBpm: Int? = (summary?.restingHrBpm ?? raw?.restingHrBpm)
            .flatMap { (28.0...130.0).contains($0) ? Int($0.rounded()) : nil }

        let whoopLbl = (whoopDay?.deviceFamilyRaw == "whoop5") ? "WHOOP 5.0" : "WHOOP 4.0"
        let watchLbl = (raw?.primaryWearableSourceLabel ?? "Apple Watch").replacingOccurrences(of: " BLE", with: "")
        let sourceLabel: String? = {
            if usedWhoop && usedWatch { return "\(whoopLbl) + \(watchLbl == "Amazfit Helio Strap" ? "Helio" : "Watch")" }
            if usedWhoop { return whoopLbl }
            if usedWatch { return watchLbl }
            return nil
        }()

        return IntradayHeartRateDaySummary(
            samples: samples,
            latestBpm: latestBpm,
            latestTimeLabel: latestTimeLabel,
            isLive: false,
            minBpm: minBpm,
            maxBpm: maxBpm,
            avgBpm: avgBpm,
            restingHrBpm: restingHrBpm,
            sourceLabel: sourceLabel,
            workoutBands: activityBands
        )
    }
}

struct HeartRateActivityBand: Equatable, Hashable {
    let range: ClosedRange<Int>
    let title: String
    let isNap: Bool
}

enum VitalMonitoringPeriod: String, CaseIterable, Identifiable, Hashable {
    case night = "Noche"
    case day = "Día"
    var id: String { rawValue }
}

struct HealthMonitorVitalSeriesSnapshot: Equatable {
    let period: VitalMonitoringPeriod
    let samples: [TimedBiometricPoint]
    let sourceLabel: String
    let isWhoop: Bool
    let isHelio: Bool
    let densityLabel: String
    let emptyHint: String
}

struct IntradayHeartRateDaySummary: Equatable {
    let samples: [TimedBiometricPoint]
    let latestBpm: Int?
    let latestTimeLabel: String?
    let isLive: Bool
    let minBpm: Int?
    let maxBpm: Int?
    let avgBpm: Int?
    let restingHrBpm: Int?
    let sourceLabel: String?
    var workoutBands: [HeartRateActivityBand] = []

    var hasData: Bool { !samples.isEmpty || latestBpm != nil }
}
