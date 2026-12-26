import Foundation

/// Pure, deterministic Multi-Sensor Automatic Nap Detection Engine (M1).
/// Combines:
/// - Tier 1: Native Apple Health / Watch `sleepAnalysis` secondary blocks
/// - Tier 2: WHOOP 4.0 / 5.0 BLE 5-min bins (HR bradycardia + gravity/dynAccel stillness + RMSSD + Baevsky SI + skin temp + Watch step veto)
/// - Tier 3: Apple Watch inferred daytime naps (resting HR drop + 0 steps + basal kcal without `sleepAnalysis`)
/// Deduplicates overlapping intervals across devices, preserves user decisions (`confirmed` / `dismissed` / `manual`),
/// and guarantees HealthKit re-syncs NEVER wipe WHOOP-detected naps!
enum NapDetectionEngine {

    struct CandidateNap: Equatable {
        let startEpochSec: Int64
        let endEpochSec: Int64
        let durationMinutes: Int
        let source: NapDetectionSource
        let confidencePct: Int
        let avgHrBpm: Double?
        let hrvMs: Double?
        let stages: [SleepStageBlock]?
    }

    /// Runs full 3-tier multi-sensor nap detection and non-destructively reconciles with existing user nap decisions.
    static func detectAndReconcileNaps(
        dateIso: String,
        watchRaw: WatchRawDaySnapshot?,
        whoopDayBins: [WhoopBleFiveMinBin],
        primarySleepStartEpoch: Int64?,
        primarySleepEndEpoch: Int64?,
        workouts: [EffortEventItem],
        restingHrHint: Double,
        daytimeHrRef: Double?,
        existingNaps: [NapSessionRecord],
        autoDetectionEnabled: Bool,
        requireConfirmation: Bool,
        calendar: Calendar = .current
    ) -> [NapSessionRecord] {
        // Always preserve manual naps and explicit user decisions (`confirmed` or `dismissed`)
        let preservedManual = existingNaps.filter { $0.source == .manual }
        let existingAuto = existingNaps.filter { $0.source != .manual }

        guard autoDetectionEnabled else {
            return existingNaps
                .filter { $0.source == .manual || $0.status == .confirmed || $0.status == .dismissed }
                .sorted { $0.startEpochSec < $1.startEpochSec }
        }

        guard let dayDate = AppFormatters.parseIsoDay(dateIso, calendar: calendar) else {
            return existingNaps.sorted { $0.startEpochSec < $1.startEpochSec }
        }
        let dayStartEp = Int64(calendar.startOfDay(for: dayDate).timeIntervalSince1970)
        let napWindowStartEp = dayStartEp + Int64(9 * 3600 + 30 * 60)   // 09:30 local
        let napWindowEndEp = dayStartEp + Int64(21 * 3600)              // 21:00 local

        // Protected exclusion spans: primary sleep ± 60 min margin + all workouts ± 15 min
        var excludedSpans: [ClosedRange<Int64>] = []
        if let s = primarySleepStartEpoch, let e = primarySleepEndEpoch, e > s {
            excludedSpans.append((s - 3600)...(e + 3600))
        }
        for w in workouts {
            if let ws = w.startEpochSec {
                let we = ws + Int64(max(w.totalDurationSec ?? (w.durationMin * 60), 60))
                excludedSpans.append((ws - 900)...(we + 900))
            }
        }

        func overlapsExcluded(_ s: Int64, _ e: Int64) -> Bool {
            for ex in excludedSpans {
                if s < ex.upperBound && e > ex.lowerBound { return true }
            }
            return false
        }

        let stepBuckets = watchRaw?.stepBuckets5m ?? [:]
        let kcalBuckets = watchRaw?.activeKcalBuckets5m ?? [:]
        let hasWatchStepStream = !stepBuckets.isEmpty || !kcalBuckets.isEmpty

        var rawCandidates: [CandidateNap] = []

        // ── TIER 1: Native Apple Health / Watch / Helio `sleepAnalysis` daytime nap blocks (Confidence ~95%)
        let dayIsHelioPrimary: Bool = {
            let p = (watchRaw?.primaryWearableSourceLabel ?? "").lowercased()
            let s = (watchRaw?.sleepSession?.sourceName ?? "").lowercased()
            return p.contains("helio") || p.contains("amazfit") || s.contains("helio") || s.contains("amazfit")
        }()
        if let hkNaps = watchRaw?.healthKitNaps, !hkNaps.isEmpty {
            for n in hkNaps {
                let s = n.startEpochSec
                let e = max(n.endEpochSec, s + Int64(max(n.asleepMinutes, 15) * 60))
                let mins = max(n.asleepMinutes, Int((e - s) / 60))
                guard (15...180).contains(mins),
                      s >= napWindowStartEp, s < napWindowEndEp,
                      !overlapsExcluded(s, e) else { continue }
                let napSrcLower = (n.sourceName ?? "").lowercased()
                let isHelioNap = napSrcLower.contains("helio") || napSrcLower.contains("amazfit") || napSrcLower.contains("zepp") || (napSrcLower.isEmpty && dayIsHelioPrimary)
                rawCandidates.append(CandidateNap(
                    startEpochSec: s,
                    endEpochSec: e,
                    durationMinutes: mins,
                    source: isHelioNap ? .helioStrap : .healthKit,
                    confidencePct: 95,
                    avgHrBpm: nil,
                    hrvMs: nil,
                    stages: [SleepStageBlock(id: "hk_nap_\(dateIso)_\(s)", stage: .core, startEpochSec: s, endEpochSec: e)]
                ))
            }
        }

        // ── TIER 2: WHOOP 4.0 / 5.0 Multi-Signal Daytime Nap Detection (HR + Gravity + DynAccel + RMSSD + Baevsky + SkinTemp + Watch Cross-Check)
        if !whoopDayBins.isEmpty {
            let awakeBins = whoopDayBins.filter { b in
                b.epochSec >= napWindowStartEp && b.epochSec <= napWindowEndEp && !overlapsExcluded(b.epochSec, b.epochSec + 300)
            }.sorted { $0.minuteOfDay < $1.minuteOfDay }

            if awakeBins.count >= 3 {
                let effectiveDayRef: Double = {
                    if let ref = daytimeHrRef, ref > restingHrHint + 5.0 { return ref }
                    let awakeHrs = awakeBins.map(\.avgHrBpm).filter { (40.0...150.0).contains($0) }.sorted()
                    if awakeHrs.count >= 8 {
                        return awakeHrs[Int(Double(awakeHrs.count - 1) * 0.60)]
                    }
                    return restingHrHint + 14.0
                }()
                let hrCap = min(max(restingHrHint * 1.12, restingHrHint + 5.5), max(effectiveDayRef - 6.0, restingHrHint + 3.0))
                let awakeRmssdMed: Double? = {
                    let vals = awakeBins.compactMap(\.rmssdMs).filter { (8.0...220.0).contains($0) }
                    return vals.count >= 4 ? WhoopPhysiologyEngine.robustMedian(vals) : nil
                }()
                let awakeTempMed: Double? = {
                    let vals = awakeBins.compactMap(\.skinTempRawMedian).map(Double.init)
                    return vals.count >= 4 ? WhoopPhysiologyEngine.robustMedian(vals) : nil
                }()

                func isStrongSleepBin(_ b: WhoopBleFiveMinBin) -> Bool {
                    guard b.avgHrBpm >= 32.0, b.avgHrBpm <= hrCap else { return false }
                    guard (b.maxHrBpm - b.minHrBpm) <= 10.5 else { return false }
                    if let m = b.motionDeltaG, m > 0.024 { return false }
                    if let da = b.dynAccelG, da > 0.020 { return false }
                    if let st = b.stepDelta, st > 0 { return false }
                    let binIdx = min(max(b.minuteOfDay / 5, 0), 287)
                    if (stepBuckets[binIdx] ?? 0) > 4 { return false }
                    if (kcalBuckets[binIdx] ?? 0.0) > 6.0 { return false }
                    return true
                }

                func isMicroTurnBin(_ b: WhoopBleFiveMinBin) -> Bool {
                    guard b.avgHrBpm >= 32.0, b.avgHrBpm <= hrCap + 5.0 else { return false }
                    if let m = b.motionDeltaG, m > 0.060 { return false }
                    if let st = b.stepDelta, st > 4 { return false }
                    let binIdx = min(max(b.minuteOfDay / 5, 0), 287)
                    if (stepBuckets[binIdx] ?? 0) > 10 { return false }
                    return true
                }

                // Group contiguous calm bins, tolerating 1 interior micro-turn bin (5 min) inside runs >= 30 min
                var runs: [[WhoopBleFiveMinBin]] = []
                var currentRun: [WhoopBleFiveMinBin] = []
                var i = 0
                while i < awakeBins.count {
                    let b = awakeBins[i]
                    if isStrongSleepBin(b) {
                        if let last = currentRun.last, b.minuteOfDay - last.minuteOfDay > 10 {
                            if currentRun.count >= 3 { runs.append(currentRun) }
                            currentRun = [b]
                        } else {
                            currentRun.append(b)
                        }
                    } else if currentRun.count >= 2,
                              i + 1 < awakeBins.count,
                              isMicroTurnBin(b),
                              isStrongSleepBin(awakeBins[i + 1]),
                              (awakeBins[i + 1].minuteOfDay - (currentRun.last?.minuteOfDay ?? 0)) <= 10 {
                        // Single 5-min body-turn bridge inside a consolidated nap
                        currentRun.append(b)
                    } else {
                        if currentRun.count >= 3 { runs.append(currentRun) }
                        currentRun = []
                    }
                    i += 1
                }
                if currentRun.count >= 3 { runs.append(currentRun) }

                for run in runs {
                    let mins = run.count * 5
                    guard (15...180).contains(mins),
                          let first = run.first, let last = run.last else { continue }
                    let sEp = first.epochSec
                    let eEp = last.epochSec + 300
                    guard !overlapsExcluded(sEp, eEp) else { continue }

                    // Cross-check Watch steps & active kcal across the entire span (veto false positives!)
                    var totalWatchSteps = 0
                    var totalWatchKcal = 0.0
                    for b in run {
                        let binIdx = min(max(b.minuteOfDay / 5, 0), 287)
                        totalWatchSteps += stepBuckets[binIdx] ?? 0
                        totalWatchKcal += kcalBuckets[binIdx] ?? 0.0
                    }
                    if totalWatchSteps > 15 || totalWatchKcal > Double(run.count) * 4.5 {
                        continue
                    }

                    let meanHr = run.map(\.avgHrBpm).reduce(0.0, +) / Double(run.count)
                    let rmssdVals = run.compactMap(\.rmssdMs).filter { (8.0...220.0).contains($0) }
                    let meanHrv = rmssdVals.isEmpty ? nil : WhoopPhysiologyEngine.robustMedian(rmssdVals)
                    let siVals = run.compactMap(\.baevskySi).filter { $0 > 5.0 }
                    let medSi = siVals.isEmpty ? nil : WhoopPhysiologyEngine.robustMedian(siVals)
                    let tempVals = run.compactMap(\.skinTempRawMedian).map(Double.init)
                    let medTemp = tempVals.isEmpty ? nil : WhoopPhysiologyEngine.robustMedian(tempVals)

                    // Composite physiological confidence score (prevents couch/movie false positives!)
                    var conf = 78
                    if meanHr <= restingHrHint + 2.5 { conf += 6 }
                    if (effectiveDayRef - meanHr) >= 8.0 { conf += 4 }
                    if let hrv = meanHrv, let baseHrv = awakeRmssdMed, hrv >= baseHrv * 1.12 { conf += 5 }
                    if let si = medSi, si <= 135.0 { conf += 4 }
                    if let t = medTemp, let baseT = awakeTempMed, t >= baseT + 4.0 { conf += 3 }
                    if run.count >= 5 { conf += 2 }

                    let src: NapDetectionSource
                    if hasWatchStepStream && totalWatchSteps == 0 {
                        src = .dualFusion
                        conf = min(conf + 5, 96)
                    } else {
                        src = .whoopBLE
                        conf = min(conf, 91)
                    }

                    // Require strong composite signal (>= 80) to filter passive couch/TV stillness
                    guard conf >= 80 else { continue }
                    rawCandidates.append(CandidateNap(
                        startEpochSec: sEp,
                        endEpochSec: eEp,
                        durationMinutes: mins,
                        source: src,
                        confidencePct: conf,
                        avgHrBpm: AppleHealthExportImporter.round1(meanHr),
                        hrvMs: meanHrv.map { AppleHealthExportImporter.round1($0) },
                        stages: nil
                    ))
                }
            }
        }

        // ── TIER 3: Apple Watch Inferred Nap (when Watch has no `sleepAnalysis`, using HR dip + 0 steps + basal kcal)
        if let watchRaw, !watchRaw.intradayHr5m.isEmpty, hasWatchStepStream {
            let awakeWatchPts = watchRaw.intradayHr5m.filter { pt in
                guard let ep = pt.epochSec else { return false }
                let mod = pt.minuteOfDay
                return mod >= 10 * 60 && mod <= 20 * 60 + 30 && !overlapsExcluded(ep, ep + 300)
            }.sorted { $0.minuteOfDay < $1.minuteOfDay }

            if awakeWatchPts.count >= 4 {
                let effectiveDayRef: Double = {
                    if let ref = daytimeHrRef, ref > restingHrHint + 5.0 { return ref }
                    let hrs = awakeWatchPts.map(\.value).filter { (40.0...150.0).contains($0) }.sorted()
                    if hrs.count >= 6 { return hrs[Int(Double(hrs.count - 1) * 0.60)] }
                    return restingHrHint + 14.0
                }()
                let watchHrCap = min(restingHrHint + 6.0, max(effectiveDayRef - 6.0, restingHrHint + 3.0))

                var curPts: [TimedBiometricPoint] = []
                func flushWatchRun() {
                    guard curPts.count >= 3,
                          let first = curPts.first, let last = curPts.last,
                          let sEp = first.epochSec, let eEpRaw = last.epochSec else {
                        curPts = []
                        return
                    }
                    let eEp = eEpRaw + 300
                    let mins = Int((eEp - sEp) / 60)
                    guard (20...150).contains(mins), !overlapsExcluded(sEp, eEp) else {
                        curPts = []
                        return
                    }
                    // Verify ZERO steps & basal-only active kcal across EVERY 5-min bin spanning sEp...eEp
                    let startBin = min(max(first.minuteOfDay / 5, 0), 287)
                    let endBin = min(max(last.minuteOfDay / 5, startBin), 287)
                    var anySteps = false
                    var highKcal = false
                    for bIdx in startBin...endBin {
                        if (stepBuckets[bIdx] ?? 0) > 0 { anySteps = true; break }
                        if (kcalBuckets[bIdx] ?? 0.0) > 4.5 { highKcal = true; break }
                    }
                    if !anySteps && !highKcal {
                        let meanHr = curPts.map(\.value).reduce(0.0, +) / Double(curPts.count)
                        let alreadyCovered = rawCandidates.contains { c in
                            let overlap = min(c.endEpochSec, eEp) - max(c.startEpochSec, sEp)
                            return overlap > 0
                        }
                        if !alreadyCovered && meanHr <= watchHrCap {
                            let conf = min(74 + (curPts.count >= 5 ? 4 : 0) + (meanHr <= restingHrHint + 3.0 ? 4 : 0), 82)
                            rawCandidates.append(CandidateNap(
                                startEpochSec: sEp,
                                endEpochSec: eEp,
                                durationMinutes: mins,
                                source: dayIsHelioPrimary ? .helioInferred : .watchInferred,
                                confidencePct: conf,
                                avgHrBpm: AppleHealthExportImporter.round1(meanHr),
                                hrvMs: nil,
                                stages: nil
                            ))
                        }
                    }
                    curPts = []
                }

                for pt in awakeWatchPts {
                    let binIdx = min(max(pt.minuteOfDay / 5, 0), 287)
                    let isCalm = pt.value >= 32.0 && pt.value <= watchHrCap
                        && (stepBuckets[binIdx] ?? 0) == 0
                        && (kcalBuckets[binIdx] ?? 0.0) <= 4.5
                    if isCalm {
                        if let prev = curPts.last, (pt.minuteOfDay - prev.minuteOfDay) > 20 {
                            flushWatchRun()
                        }
                        curPts.append(pt)
                    } else {
                        flushWatchRun()
                    }
                }
                flushWatchRun()
            }
        }

        // ── DEDUPLICATION & CROSS-SENSOR INTERVAL FUSION
        let sortedCandidates = rawCandidates.sorted { $0.startEpochSec < $1.startEpochSec }
        var fusedCandidates: [CandidateNap] = []
        for cand in sortedCandidates {
            if let last = fusedCandidates.last {
                let overlapSec = min(last.endEpochSec, cand.endEpochSec) - max(last.startEpochSec, cand.startEpochSec)
                let minDurSec = max(min(last.endEpochSec - last.startEpochSec, cand.endEpochSec - cand.startEpochSec), 60)
                let gapSec = cand.startEpochSec - last.endEpochSec
                let shouldMerge = (Double(overlapSec) / Double(minDurSec) >= 0.40) || (gapSec >= 0 && gapSec <= 15 * 60)
                if shouldMerge {
                    let newStart = min(last.startEpochSec, cand.startEpochSec)
                    let newEnd = max(last.endEpochSec, cand.endEpochSec)
                    let newDur = min(max(Int((newEnd - newStart) / 60), max(last.durationMinutes, cand.durationMinutes)), 180)
                    let combinedSrc: NapDetectionSource = (last.source != cand.source) ? .dualFusion : last.source
                    let combinedConf = min(max(last.confidencePct, cand.confidencePct) + (last.source != cand.source ? 3 : 0), 98)
                    fusedCandidates[fusedCandidates.count - 1] = CandidateNap(
                        startEpochSec: newStart,
                        endEpochSec: newEnd,
                        durationMinutes: newDur,
                        source: combinedSrc,
                        confidencePct: combinedConf,
                        avgHrBpm: last.avgHrBpm ?? cand.avgHrBpm,
                        hrvMs: last.hrvMs ?? cand.hrvMs,
                        stages: last.stages ?? cand.stages
                    )
                    continue
                }
            }
            fusedCandidates.append(cand)
        }

        // ── NON-DESTRUCTIVE RECONCILIATION WITH EXISTING USER DECISIONS (`confirmed` / `dismissed` / `manual`)
        var result: [NapSessionRecord] = preservedManual
        var matchedExistingIds = Set<String>()

        func intervalsMatch(_ aStart: Int64, _ aEnd: Int64, _ bStart: Int64, _ bEnd: Int64) -> Bool {
            let overlap = min(aEnd, bEnd) - max(aStart, bStart)
            let minSpan = max(min(aEnd - aStart, bEnd - bStart), 60)
            if Double(overlap) / Double(minSpan) >= 0.35 { return true }
            return abs(aStart - bStart) <= 20 * 60 && abs(aEnd - bEnd) <= 20 * 60
        }

        for cand in fusedCandidates {
            // Skip if overlaps a manually logged nap
            if preservedManual.contains(where: { intervalsMatch($0.startEpochSec, $0.endEpochSec, cand.startEpochSec, cand.endEpochSec) }) {
                continue
            }
            if let existing = existingAuto.first(where: { intervalsMatch($0.startEpochSec, $0.endEpochSec, cand.startEpochSec, cand.endEpochSec) }) {
                matchedExistingIds.insert(existing.id)
                // Preserve user's explicit status (`dismissed` or `confirmed`) and `didNotify` flag!
                var updated = existing
                if existing.status == .pendingConfirmation {
                    // Upgrade telemetry/timestamps while still pending
                    updated.startEpochSec = cand.startEpochSec
                    updated.endEpochSec = cand.endEpochSec
                    updated.durationMinutes = cand.durationMinutes
                    updated.source = cand.source
                    updated.confidencePct = max(existing.confidencePct, cand.confidencePct)
                    updated.avgHrBpm = cand.avgHrBpm ?? existing.avgHrBpm
                    updated.hrvMs = cand.hrvMs ?? existing.hrvMs
                    updated.stages = cand.stages ?? existing.stages
                }
                result.append(updated)
            } else {
                let stableId = "nap_\(dateIso)_\(cand.startEpochSec / 300)"
                let initialStatus: NapConfirmationStatus = requireConfirmation
                    ? .pendingConfirmation
                    : (cand.confidencePct >= 88 ? .confirmed : .pendingConfirmation)
                result.append(NapSessionRecord(
                    id: stableId,
                    startEpochSec: cand.startEpochSec,
                    endEpochSec: cand.endEpochSec,
                    durationMinutes: cand.durationMinutes,
                    source: cand.source,
                    confidencePct: cand.confidencePct,
                    status: initialStatus,
                    avgHrBpm: cand.avgHrBpm,
                    hrvMs: cand.hrvMs,
                    energyRechargePct: nil,
                    stages: cand.stages,
                    didNotify: false
                ))
            }
        }

        // Preserve any prior user-confirmed or dismissed automatic naps even if one sensor's raw stream was temporarily pruned
        for old in existingAuto where !matchedExistingIds.contains(old.id) {
            if old.status == .confirmed || old.status == .dismissed {
                result.append(old)
            }
        }

        return result.sorted { $0.startEpochSec < $1.startEpochSec }
    }
}
