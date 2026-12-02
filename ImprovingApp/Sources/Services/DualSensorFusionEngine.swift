import Foundation
import AppleWatchReader
import WhoopProtocol

/// Pure, deterministic Dual-Sensor Fusion Engine weaving **WHOOP 4.0 / 5.0 Direct BLE** telemetry
/// with **Apple Watch / HealthKit** summaries to take the physiological best from each device:
///
/// - **Sleep Stages & Latency**: Apple Watch primary (Deep/REM/Core/Awake); WHOOP 4.0 automatic fallback
///   on Watch-off nights (continuous HR nadir + gravity stillness, strictly `>= 120 min` madrugada-safe).
/// - **Overnight HRV (RMSSD) & RHR**: WHOOP 4.0 continuous beat-to-beat R-R scoped strictly inside
///   Apple Watch's exact asleep / Deep (SWS) intervals — beating either device alone!
/// - **24/7 Stress & Energy Bank**: Merges WHOOP 4.0 continuous 5-min HR + daytime RMSSD with
///   Apple Watch 5-min step/active-kcal locomotion filters so Watch charging never leaves gaps.
/// - **Workouts**: Preserves Apple Watch GPS routes, splits, sport types, calories, and Strength Builder
///   routines; enriches any Watch workout with optical HR dropouts using WHOOP HR; auto-detects
///   WHOOP-only sessions (e.g. contact sports / gym without Watch) with strict overlap deduplication.
/// - **VO₂ max, HRR 1-min, Absolute Temp °C, SpO₂ %, Basal TDEE, Daylight**: Apple Watch primary,
///   with WHOOP 4.0 per-device anchored relative `wristTempDeltaC` and beat-to-beat RSA respiratory rate
///   as automatic Watch-off fallback.
enum DualSensorFusionEngine {

    struct StandaloneWhoopSleepResult: Equatable {
        let startEpochSec: Int64
        let endEpochSec: Int64
        let asleepMinutes: Int
        let inBedMinutes: Int
        let awakeMinutes: Int
        let efficiencyPct: Int
        let stages: [SleepStageBlock]
        let sleepHrSamples: [TimedBiometricPoint]
        let sleepHrvSamples: [TimedBiometricPoint]
    }

    // MARK: - 1. Stream Ingestion into Compact 5-Minute Per-Day Cache

    /// Folds a decoded WHOOP BLE `Streams` payload (`hr`, `rr`, `skinTemp`, `gravity`, `steps`)
    /// into compact 5-minute persisted bins keyed by `yyyy-MM-dd`.
    /// Completely idempotent across multiple historical chunks and live packets.
    @discardableResult
    static func ingestStreamsIntoCache(
        _ streams: Streams,
        family: DeviceFamily,
        cache: inout [String: WhoopBleDailySensorCache],
        calendar: Calendar = .current,
        nowEpoch: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> Set<String> {
        let familyTag = (family == .whoop5) ? "whoop5" : "whoop4"
        var touchedDates = Set<String>()

        func dayAndBin(for unixSec: Int) -> (iso: String, minuteOfDay: Int, binEpoch: Int64) {
            let dt = Date(timeIntervalSince1970: TimeInterval(unixSec))
            let iso = AppFormatters.isoDayString(from: dt, calendar: calendar)
            let comps = calendar.dateComponents([.hour, .minute], from: dt)
            let rawMod = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
            let binMod = min(max((rawMod / 5) * 5, 0), 1435)
            let dayStart = Int64(calendar.startOfDay(for: dt).timeIntervalSince1970)
            return (iso, binMod, dayStart + Int64(binMod * 60))
        }

        // Accumulate HR samples per (iso, binMod)
        struct HrAccum {
            var sum: Double = 0
            var minV: Double = 999
            var maxV: Double = 0
            var count: Int = 0
            var binEpoch: Int64
        }
        var hrByKey: [String: [Int: HrAccum]] = [:]
        for s in streams.hr where (28...235).contains(s.bpm) {
            let info = dayAndBin(for: s.ts)
            let bpm = Double(s.bpm)
            var dayMap = hrByKey[info.iso] ?? [:]
            if var acc = dayMap[info.minuteOfDay] {
                acc.sum += bpm
                acc.minV = min(acc.minV, bpm)
                acc.maxV = max(acc.maxV, bpm)
                acc.count += 1
                dayMap[info.minuteOfDay] = acc
            } else {
                dayMap[info.minuteOfDay] = HrAccum(sum: bpm, minV: bpm, maxV: bpm, count: 1, binEpoch: info.binEpoch)
            }
            hrByKey[info.iso] = dayMap
        }

        // Accumulate stable-sorted beat-to-beat RR intervals per (iso, binMod),
        // preferring historical channel over live channel if both exist in the same 5-min bin.
        let sortedRR = streams.rr.sortedByTsStable()
        var rrByKey: [String: [Int: (hist: [Double], other: [Double], binEpoch: Int64)]] = [:]
        for r in sortedRR where (300...2000).contains(r.rrMs) {
            let info = dayAndBin(for: r.ts)
            var dayMap = rrByKey[info.iso] ?? [:]
            var entry = dayMap[info.minuteOfDay] ?? ([], [], info.binEpoch)
            let isHistorical = (r.srcChannel == .whoop4Historical || r.srcChannel == .whoop5Historical)
            if isHistorical {
                entry.hist.append(Double(r.rrMs))
            } else {
                entry.other.append(Double(r.rrMs))
            }
            dayMap[info.minuteOfDay] = entry
            rrByKey[info.iso] = dayMap
        }

        // Accumulate consecutive 1 Hz gravity L2 vector deltas (wrist stillness signal)
        let sortedGrav = streams.gravity.sorted { $0.ts < $1.ts }
        var gravByKey: [String: [Int: (sum: Double, count: Int, binEpoch: Int64)]] = [:]
        if sortedGrav.count >= 2 {
            for i in 1..<sortedGrav.count {
                let prev = sortedGrav[i - 1]
                let cur = sortedGrav[i]
                let dt = cur.ts - prev.ts
                guard dt >= 1 && dt <= 3 else { continue }
                let dx = cur.x - prev.x
                let dy = cur.y - prev.y
                let dz = cur.z - prev.z
                let deltaG = sqrt(dx * dx + dy * dy + dz * dz)
                guard deltaG.isFinite && deltaG <= 8.0 else { continue }
                let info = dayAndBin(for: cur.ts)
                var dayMap = gravByKey[info.iso] ?? [:]
                var entry = dayMap[info.minuteOfDay] ?? (0.0, 0, info.binEpoch)
                entry.sum += deltaG
                entry.count += 1
                dayMap[info.minuteOfDay] = entry
                gravByKey[info.iso] = dayMap
            }
        }

        // Accumulate in-band skin temperature raw ADC samples
        var tempByKey: [String: [Int: (raws: [Int], binEpoch: Int64)]] = [:]
        for st in streams.skinTemp {
            let validRaw: Bool
            switch family {
            case .whoop4:
                validRaw = (Whoop4SkinTemp.wornMinRaw...Whoop4SkinTemp.wornMaxRaw).contains(st.raw)
            case .whoop5:
                validRaw = (2800...4200).contains(st.raw)
            }
            guard validRaw else { continue }
            let info = dayAndBin(for: st.ts)
            var dayMap = tempByKey[info.iso] ?? [:]
            var entry = dayMap[info.minuteOfDay] ?? ([], info.binEpoch)
            entry.raws.append(st.raw)
            dayMap[info.minuteOfDay] = entry
            tempByKey[info.iso] = dayMap
        }

        // Accumulate step counter deltas (WHOOP 5 / future firmware)
        let sortedSteps = streams.steps.sorted { $0.ts < $1.ts }
        var stepsByKey: [String: [Int: (delta: Int, binEpoch: Int64)]] = [:]
        if sortedSteps.count >= 2 {
            for i in 1..<sortedSteps.count {
                let diff = sortedSteps[i].counter - sortedSteps[i - 1].counter
                guard diff > 0 && diff < 2_000 else { continue }
                let info = dayAndBin(for: sortedSteps[i].ts)
                var dayMap = stepsByKey[info.iso] ?? [:]
                var entry = dayMap[info.minuteOfDay] ?? (0, info.binEpoch)
                entry.delta += diff
                dayMap[info.minuteOfDay] = entry
                stepsByKey[info.iso] = dayMap
            }
        }

        // Union all affected dates and merge cleanly into persisted `cache`
        var allDates = Set<String>()
        allDates.formUnion(hrByKey.keys)
        allDates.formUnion(rrByKey.keys)
        allDates.formUnion(gravByKey.keys)
        allDates.formUnion(tempByKey.keys)
        allDates.formUnion(stepsByKey.keys)

        for iso in allDates {
            var dayCache = cache[iso] ?? WhoopBleDailySensorCache(
                dateIso: iso,
                deviceFamilyRaw: familyTag,
                binsByMinute: [:],
                lastUpdatedEpoch: nowEpoch
            )
            dayCache.deviceFamilyRaw = familyTag
            dayCache.lastUpdatedEpoch = nowEpoch

            var binMods = Set<Int>()
            if let m = hrByKey[iso] { binMods.formUnion(m.keys) }
            if let m = rrByKey[iso] { binMods.formUnion(m.keys) }
            if let m = gravByKey[iso] { binMods.formUnion(m.keys) }
            if let m = tempByKey[iso] { binMods.formUnion(m.keys) }
            if let m = stepsByKey[iso] { binMods.formUnion(m.keys) }

            for mod in binMods {
                let hrAcc = hrByKey[iso]?[mod]
                let rrEntry = rrByKey[iso]?[mod]
                let gravEntry = gravByKey[iso]?[mod]
                let tempEntry = tempByKey[iso]?[mod]
                let stepEntry = stepsByKey[iso]?[mod]

                let chosenRR: [Double] = {
                    guard let rr = rrEntry else { return [] }
                    return rr.hist.count >= 15 ? rr.hist : (!rr.hist.isEmpty ? rr.hist : rr.other)
                }()

                let computedRmssd: Double? = chosenRR.count >= 15
                    ? WhoopPhysiologyEngine.computeRmssdFromRRSegments([chosenRR])
                    : nil
                let computedRsa: Double? = chosenRR.count >= 120
                    ? estimateRsaRespiratoryRateRpm(rrMs: chosenRR)
                    : nil

                let inferredHrFromRR: Double? = {
                    guard !chosenRR.isEmpty else { return nil }
                    let meanRR = chosenRR.reduce(0.0, +) / Double(chosenRR.count)
                    guard meanRR >= 300.0 && meanRR <= 2000.0 else { return nil }
                    return 60_000.0 / meanRR
                }()

                let binEpoch = hrAcc?.binEpoch ?? rrEntry?.binEpoch ?? gravEntry?.binEpoch ?? tempEntry?.binEpoch ?? stepEntry?.binEpoch ?? nowEpoch

                var bin: WhoopBleFiveMinBin
                if var existing = dayCache.binsByMinute[mod] {
                    if let h = hrAcc, h.count > 0 {
                        let newAvg = h.sum / Double(h.count)
                        // Replace bin HR if this offload chunk carries denser/equal coverage, else blend cleanly
                        if h.count >= existing.hrSampleCount {
                            existing.avgHrBpm = AppleHealthExportImporter.round1(newAvg)
                            existing.minHrBpm = AppleHealthExportImporter.round1(min(existing.minHrBpm, h.minV))
                            existing.maxHrBpm = AppleHealthExportImporter.round1(max(existing.maxHrBpm, h.maxV))
                            existing.hrSampleCount = h.count
                        } else if existing.hrSampleCount == 0 {
                            existing.avgHrBpm = AppleHealthExportImporter.round1(newAvg)
                            existing.minHrBpm = AppleHealthExportImporter.round1(h.minV)
                            existing.maxHrBpm = AppleHealthExportImporter.round1(h.maxV)
                            existing.hrSampleCount = h.count
                        }
                    } else if existing.hrSampleCount == 0, let hrRR = inferredHrFromRR {
                        existing.avgHrBpm = AppleHealthExportImporter.round1(hrRR)
                        existing.minHrBpm = AppleHealthExportImporter.round1(hrRR)
                        existing.maxHrBpm = AppleHealthExportImporter.round1(hrRR)
                    }
                    if let rmssd = computedRmssd, chosenRR.count >= existing.rrBeatCount {
                        existing.rmssdMs = AppleHealthExportImporter.round1(rmssd)
                        existing.rrBeatCount = chosenRR.count
                    }
                    if let rsa = computedRsa, existing.rsaRespRpm == nil || chosenRR.count >= existing.rrBeatCount {
                        existing.rsaRespRpm = rsa
                    }
                    if let g = gravEntry, g.count > 0 {
                        existing.motionDeltaG = ((g.sum / Double(g.count)) * 1000.0).rounded() / 1000.0
                    }
                    if let t = tempEntry, !t.raws.isEmpty {
                        let sortedR = t.raws.sorted()
                        existing.skinTempRawMedian = sortedR[sortedR.count / 2]
                    }
                    if let st = stepEntry, st.delta > 0 {
                        existing.stepDelta = max(existing.stepDelta ?? 0, st.delta)
                    }
                    bin = existing
                } else {
                    let avgHr = hrAcc.map { $0.sum / Double($0.count) } ?? inferredHrFromRR ?? 0.0
                    let minHr = hrAcc?.minV ?? avgHr
                    let maxHr = hrAcc?.maxV ?? avgHr
                    let tempMed = tempEntry.flatMap { e -> Int? in
                        guard !e.raws.isEmpty else { return nil }
                        let s = e.raws.sorted()
                        return s[s.count / 2]
                    }
                    bin = WhoopBleFiveMinBin(
                        minuteOfDay: mod,
                        epochSec: binEpoch,
                        avgHrBpm: AppleHealthExportImporter.round1(avgHr),
                        minHrBpm: AppleHealthExportImporter.round1(minHr),
                        maxHrBpm: AppleHealthExportImporter.round1(maxHr),
                        hrSampleCount: hrAcc?.count ?? 0,
                        rmssdMs: computedRmssd.map(AppleHealthExportImporter.round1),
                        rrBeatCount: chosenRR.count,
                        rsaRespRpm: computedRsa,
                        motionDeltaG: gravEntry.flatMap { $0.count > 0 ? (($0.sum / Double($0.count)) * 1000.0).rounded() / 1000.0 : nil },
                        stepDelta: stepEntry?.delta,
                        skinTempRawMedian: tempMed
                    )
                }

                // Store bin only if it carries real HR, RR, gravity, or temperature data
                if bin.avgHrBpm >= 28.0 || bin.rmssdMs != nil || bin.motionDeltaG != nil || bin.skinTempRawMedian != nil {
                    dayCache.binsByMinute[mod] = bin
                }
            }

            if !dayCache.binsByMinute.isEmpty {
                cache[iso] = dayCache
                touchedDates.insert(iso)
            }
        }

        // Also touch the following calendar day whenever evening bins (>= 19:00) arrived so overnight sleep fusion updates!
        var wakeDatesToTouch = Set<String>()
        for iso in touchedDates {
            if let dt = AppFormatters.parseIsoDay(iso, calendar: calendar),
               let nextDt = calendar.date(byAdding: .day, value: 1, to: dt),
               let dayBins = cache[iso]?.binsByMinute,
               dayBins.keys.contains(where: { $0 >= 19 * 60 }) {
                let nextIso = AppFormatters.isoDayString(from: nextDt, calendar: calendar)
                if cache[nextIso] != nil {
                    wakeDatesToTouch.insert(nextIso)
                }
            }
        }
        touchedDates.formUnion(wakeDatesToTouch)
        return touchedDates
    }

    // MARK: - 2. RSA Respiratory Rate Derivation from Beat-to-Beat R-R Tachogram

    /// Derives respiratory rate (breaths/min) via Respiratory Sinus Arrhythmia (RSA) spectral peak
    /// in the physiological 0.13–0.42 Hz (7.8–25.2 rpm) band from continuous beat-to-beat R-R intervals.
    /// Returns `nil` when signal-to-noise ratio is below 3.0 or beat coverage is insufficient (zero fabrication).
    static func estimateRsaRespiratoryRateRpm(rrMs: [Double]) -> Double? {
        let valid = rrMs.filter { (350.0...1800.0).contains($0) }
        guard valid.count >= 120 else { return nil }

        // Build cumulative beat times (seconds) and reject severe ectopic jumps
        var times: [Double] = [0.0]
        var values: [Double] = [valid[0]]
        times.reserveCapacity(valid.count)
        values.reserveCapacity(valid.count)
        var tAcc = 0.0
        for i in 1..<valid.count {
            let rr = valid[i]
            tAcc += rr / 1000.0
            if abs(rr - valid[i - 1]) <= 260.0 {
                times.append(tAcc)
                values.append(rr)
            }
        }
        guard let totalSec = times.last, totalSec >= 90.0, values.count >= 80 else { return nil }

        // Linearly resample RR tachogram at 2.0 Hz (up to 300s -> 600 samples)
        let fs = 2.0
        let sampleCount = min(Int(totalSec * fs), 600)
        guard sampleCount >= 160 else { return nil }

        var resampled = [Double](repeating: 0.0, count: sampleCount)
        var srcIdx = 0
        for k in 0..<sampleCount {
            let tk = Double(k) / fs
            while srcIdx + 1 < times.count && times[srcIdx + 1] < tk {
                srcIdx += 1
            }
            if srcIdx + 1 < times.count {
                let t0 = times[srcIdx]
                let t1 = times[srcIdx + 1]
                let frac = (t1 > t0) ? (tk - t0) / (t1 - t0) : 0.0
                resampled[k] = values[srcIdx] + frac * (values[srcIdx + 1] - values[srcIdx])
            } else {
                resampled[k] = values[srcIdx]
            }
        }

        // Remove DC mean & apply Hann window to suppress spectral leakage
        let meanRR = resampled.reduce(0.0, +) / Double(sampleCount)
        let denomN = Double(sampleCount - 1)
        var windowed = [Double](repeating: 0.0, count: sampleCount)
        var energy = 0.0
        for k in 0..<sampleCount {
            let w = 0.5 * (1.0 - cos(2.0 * Double.pi * Double(k) / denomN))
            let v = (resampled[k] - meanRR) * w
            windowed[k] = v
            energy += v * v
        }
        guard energy > 1.0 else { return nil }

        // Evaluate DFT magnitude squared across respiratory band 0.13 ... 0.42 Hz (step 0.005 Hz = 0.3 rpm)
        let fMin = 0.13
        let fMax = 0.42
        let fStep = 0.005
        let steps = Int(((fMax - fMin) / fStep).rounded())
        var powers: [(freq: Double, power: Double)] = []
        powers.reserveCapacity(steps + 1)

        for idx in 0...steps {
            let f = fMin + Double(idx) * fStep
            let omega = 2.0 * Double.pi * f / fs
            var re = 0.0
            var im = 0.0
            for k in 0..<sampleCount {
                let angle = omega * Double(k)
                re += windowed[k] * cos(angle)
                im -= windowed[k] * sin(angle)
            }
            powers.append((f, re * re + im * im))
        }

        guard let peakEntry = powers.max(by: { $0.power < $1.power }),
              let medianPow = WhoopPhysiologyEngine.robustMedian(powers.map { $0.power }),
              medianPow > 0 else {
            return nil
        }

        // Require clear narrowband respiratory peak (SNR >= 3.0) and non-boundary frequency
        let snr = peakEntry.power / medianPow
        guard snr >= 3.0, peakEntry.freq > fMin + 0.006, peakEntry.freq < fMax - 0.006 else {
            return nil
        }
        let rpm = peakEntry.freq * 60.0
        guard (8.5...24.5).contains(rpm) else { return nil }
        return AppleHealthExportImporter.round1(rpm)
    }

    // MARK: - 3. Per-Device WHOOP 4.0 Skin Temperature Calibration

    /// Learns the individual WHOOP 4.0 strap's worn raw ADC offset across cached days so relative
    /// nightly deviations (`wristTempDeltaC`) stay accurate across straps with differing ADC offsets (#938).
    static func computePerDeviceWhoop4SkinTempAnchor(cache: [String: WhoopBleDailySensorCache]) -> Double {
        var raws: [Int] = []
        for day in cache.values where day.deviceFamilyRaw == "whoop4" {
            for bin in day.binsByMinute.values {
                if let r = bin.skinTempRawMedian,
                   (Whoop4SkinTemp.wornMinRaw...Whoop4SkinTemp.wornMaxRaw).contains(r) {
                    raws.append(r)
                }
            }
        }
        if let official = Whoop4SkinTemp.deviceAnchorRaw(raws) {
            return official
        }
        // When we hold 5-min bin medians (1 bin = 300 1 Hz samples), >= 24 worn bins (~2h) already
        // reliably anchor this device's raw offset!
        let sorted = raws.sorted()
        guard sorted.count >= 24 else { return Whoop4SkinTemp.anchorRaw }
        let n = sorted.count
        return n % 2 == 1 ? Double(sorted[n / 2]) : Double(sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
    }

    // MARK: - 4. Overnight Bin Gathering (Previous Evening + Wake Morning)

    static func overnightBins(
        forWakeDateIso dateIso: String,
        cache: [String: WhoopBleDailySensorCache],
        calendar: Calendar = .current
    ) -> [WhoopBleFiveMinBin] {
        var bins: [WhoopBleFiveMinBin] = []
        if let dt = AppFormatters.parseIsoDay(dateIso, calendar: calendar),
           let prevDt = calendar.date(byAdding: .day, value: -1, to: dt) {
            let prevIso = AppFormatters.isoDayString(from: prevDt, calendar: calendar)
            if let prevCache = cache[prevIso] {
                bins.append(contentsOf: prevCache.sortedBins.filter { $0.minuteOfDay >= 19 * 60 })
            }
        }
        if let todayCache = cache[dateIso] {
            bins.append(contentsOf: todayCache.sortedBins.filter { $0.minuteOfDay <= 13 * 60 })
        }
        return bins.sorted { $0.epochSec < $1.epochSec }
    }

    // MARK: - 5. Standalone WHOOP 4.0 Sleep Detection (Watch-Off Fallback, >= 120 min)

    /// Detects consolidated nocturnal sleep from WHOOP 4.0 continuous 5-min HR + gravity stillness
    /// strictly when Apple Watch has NO primary sleep recorded for that night.
    /// Enforces `asleepMinutes >= 120` so madrugada / couch dozes never unlock Sleep or Recovery.
    static func detectStandaloneWhoopSleep(
        wakeDateIso: String,
        cache: [String: WhoopBleDailySensorCache],
        restingHrHint: Double,
        calendar: Calendar = .current
    ) -> StandaloneWhoopSleepResult? {
        let nightBins = overnightBins(forWakeDateIso: wakeDateIso, cache: cache, calendar: calendar)
            .filter { $0.avgHrBpm >= 28.0 && $0.avgHrBpm <= 160.0 }
        guard nightBins.count >= 24 else { return nil } // need at least 2 hours of nocturnal bins

        let sortedHrs = nightBins.map(\.avgHrBpm).sorted()
        let q25Hr = sortedHrs[max(sortedHrs.count / 4, 0)]
        let hrFloor = min(max(restingHrHint, 38.0), 85.0)
        let sleepHrThreshold = min(max(hrFloor * 1.16, q25Hr + 7.5), hrFloor + 16.0)
        let hasMotionSignal = nightBins.contains { $0.motionDeltaG != nil }

        func isAsleepCandidate(_ bin: WhoopBleFiveMinBin) -> Bool {
            guard bin.avgHrBpm <= sleepHrThreshold else { return false }
            if hasMotionSignal, let m = bin.motionDeltaG {
                return m <= 0.025
            }
            return true
        }

        // Build contiguous candidate runs bridging brief awakenings (<= 20 min)
        var runs: [(startIdx: Int, endIdx: Int, asleepCount: Int)] = []
        var curStart: Int? = nil
        var curLastAsleep: Int = 0
        var curAsleepCount: Int = 0

        for i in 0..<nightBins.count {
            if isAsleepCandidate(nightBins[i]) {
                if let _ = curStart {
                    let gapSec = nightBins[i].epochSec - nightBins[curLastAsleep].epochSec
                    if gapSec <= 25 * 60 {
                        curLastAsleep = i
                        curAsleepCount += 1
                    } else {
                        runs.append((curStart!, curLastAsleep, curAsleepCount))
                        curStart = i
                        curLastAsleep = i
                        curAsleepCount = 1
                    }
                } else {
                    curStart = i
                    curLastAsleep = i
                    curAsleepCount = 1
                }
            }
        }
        if let s = curStart {
            runs.append((s, curLastAsleep, curAsleepCount))
        }

        // Pick longest consolidated nocturnal sleep block meeting clinical >= 120 min primary sleep threshold
        guard let best = runs.max(by: { $0.asleepCount < $1.asleepCount }) else { return nil }
        let startEp = nightBins[best.startIdx].epochSec
        let endEp = nightBins[best.endIdx].epochSec + 300
        let inBedMin = max(Int(((endEp - startEp) / 60)), 0)
        let asleepMin = best.asleepCount * 5
        guard asleepMin >= RealBiometricDaySummary.minimumPrimarySleepMinutes, inBedMin >= asleepMin else {
            return nil
        }
        let coverageRatio = Double(best.asleepCount * 5) / Double(max(inBedMin, 1))
        guard coverageRatio >= 0.60 else { return nil }

        let awakeMin = max(inBedMin - asleepMin, 0)
        let effPct = min(100, max(1, Int((Double(asleepMin) / Double(max(inBedMin, 1)) * 100.0).rounded())))

        // Build honest `.core` / `.awake` blocks (never fabricate Deep/REM percentages without staged hypnogram)
        var stages: [SleepStageBlock] = []
        var blockKind: SleepStageKind? = nil
        var blockStart: Int64 = startEp
        var blockEnd: Int64 = startEp
        for idx in best.startIdx...best.endIdx {
            let b = nightBins[idx]
            let kind: SleepStageKind = isAsleepCandidate(b) ? .core : .awake
            if blockKind == kind && b.epochSec <= blockEnd + 300 {
                blockEnd = b.epochSec + 300
            } else {
                if let k = blockKind, blockEnd > blockStart {
                    stages.append(SleepStageBlock(
                        id: "wh4_st_\(wakeDateIso)_\(stages.count)",
                        stage: k,
                        startEpochSec: blockStart,
                        endEpochSec: blockEnd
                    ))
                }
                blockKind = kind
                blockStart = b.epochSec
                blockEnd = b.epochSec + 300
            }
        }
        if let k = blockKind, blockEnd > blockStart {
            stages.append(SleepStageBlock(
                id: "wh4_st_\(wakeDateIso)_\(stages.count)",
                stage: k,
                startEpochSec: blockStart,
                endEpochSec: blockEnd
            ))
        }

        let sliceBins = Array(nightBins[best.startIdx...best.endIdx])
        let sleepHrPts = sliceBins.map {
            TimedBiometricPoint(minuteOfDay: $0.minuteOfDay, value: AppleHealthExportImporter.round1($0.avgHrBpm), epochSec: $0.epochSec)
        }
        let sleepHrvPts = sliceBins.compactMap { b -> TimedBiometricPoint? in
            guard let rm = b.rmssdMs else { return nil }
            return TimedBiometricPoint(minuteOfDay: b.minuteOfDay, value: AppleHealthExportImporter.round1(rm), epochSec: b.epochSec)
        }

        return StandaloneWhoopSleepResult(
            startEpochSec: startEp,
            endEpochSec: endEp,
            asleepMinutes: asleepMin,
            inBedMinutes: inBedMin,
            awakeMinutes: awakeMin,
            efficiencyPct: effPct,
            stages: stages,
            sleepHrSamples: sleepHrPts,
            sleepHrvSamples: sleepHrvPts
        )
    }

    // MARK: - 6. Workout Enrichment & Standalone WHOOP Workout Detection

    /// Enriches an existing Apple Watch / manual workout that suffered optical HR dropouts
    /// by injecting WHOOP 4.0 continuous HR samples & exact Karvonen Z0..Z5 seconds for that span,
    /// while preserving 100% of Apple Watch GPS route, splits, distance, elevation, calories & sets.
    static func enrichWorkoutWithWhoop(
        workout: EffortEventItem,
        bins: [WhoopBleFiveMinBin],
        rhrRef: Double,
        maxHr: Double,
        profile: UserPhysiologyProfile
    ) -> EffortEventItem {
        guard !bins.isEmpty, let startEp = workout.startEpochSec else { return workout }
        let needsHr = (workout.hrSamples?.count ?? 0) < 3 || workout.avgHrBpm <= 0 || workout.hrZoneSeconds6 == nil
        guard needsHr else { return workout }

        let endEp = startEp + Int64(max(workout.totalDurationSec ?? (workout.durationMin * 60), 60))
        let matched = bins.filter { $0.avgHrBpm >= 35.0 && $0.epochSec >= startEp - 180 && $0.epochSec <= endEp + 180 }
        guard matched.count >= 2 else { return workout }

        var copy = workout
        let hrSamples = matched.map {
            TimedBiometricPoint(minuteOfDay: $0.minuteOfDay, value: AppleHealthExportImporter.round1($0.avgHrBpm), epochSec: $0.epochSec)
        }
        let avgHr = Int((matched.map(\.avgHrBpm).reduce(0, +) / Double(matched.count)).rounded())
        let minHr = Int((matched.map(\.minHrBpm).min() ?? Double(avgHr)).rounded())
        let maxHrObserved = Int((matched.map(\.maxHrBpm).max() ?? Double(avgHr)).rounded())
        let zoneSec6 = karvonenZoneSeconds6(from: matched, rhrRef: rhrRef, maxHr: maxHr)

        if copy.hrSamples == nil || (copy.hrSamples?.count ?? 0) < 3 {
            copy.hrSamples = hrSamples
        }
        if copy.avgHrBpm <= 0 { copy.avgHrBpm = avgHr }
        if copy.minHrBpm == nil { copy.minHrBpm = minHr }
        if copy.maxHrBpm == nil { copy.maxHrBpm = maxHrObserved }
        if copy.hrZoneSeconds6 == nil {
            copy.hrZoneSeconds6 = zoneSec6
            copy.hrZoneMinutes6 = zoneSec6.map { Int((Double($0) / 60.0).rounded()) }
        }
        let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: copy.durationMin,
            kcal: copy.kcal,
            avgHrBpm: copy.avgHrBpm,
            rhrBpm: rhrRef,
            maxHrBpm: maxHr,
            banisterB: profile.sex.banisterB,
            totalSets: copy.totalSets ?? 0,
            totalVolumeKg: copy.totalVolumeKg ?? 0,
            rpe: copy.rpe,
            hrSamples: copy.hrSamples,
            hrZoneSeconds6: copy.hrZoneSeconds6
        )
        copy.strainScore = ws.strain21
        copy.strainPct = ws.strainPct
        return copy
    }

    /// Auto-detects sustained exercise sessions (>= 15 min at >= 48% HRR) recorded ONLY on the WHOOP strap
    /// (e.g. contact sports or gym without Apple Watch), guaranteeing zero overlap with existing workouts.
    static func detectStandaloneWhoopWorkouts(
        dateIso: String,
        bins: [WhoopBleFiveMinBin],
        existingWorkouts: [EffortEventItem],
        sleepSpan: ClosedRange<Int64>?,
        rhrRef: Double,
        maxHr: Double,
        profile: UserPhysiologyProfile,
        deviceLabel: String = "WHOOP 4.0",
        calendar: Calendar = .current
    ) -> [EffortEventItem] {
        let hrr = max(maxHr - rhrRef, 45.0)
        let activeThresholdHr = rhrRef + 0.48 * hrr
        let awakeBins = bins.filter { bin in
            guard bin.avgHrBpm >= 40.0 else { return false }
            if let sp = sleepSpan, sp.contains(bin.epochSec) { return false }
            return true
        }
        guard awakeBins.count >= 3 else { return [] }

        // Group contiguous elevated-HR 5-min bins (allowing a single 5-min rest dip inside a bout)
        var bouts: [[WhoopBleFiveMinBin]] = []
        var cur: [WhoopBleFiveMinBin] = []
        var lastElevatedEpoch: Int64? = nil

        for b in awakeBins {
            if b.avgHrBpm >= activeThresholdHr {
                if let lastEp = lastElevatedEpoch, b.epochSec - lastEp <= 600 {
                    cur.append(b)
                } else {
                    if !cur.isEmpty { bouts.append(cur) }
                    cur = [b]
                }
                lastElevatedEpoch = b.epochSec
            }
        }
        if !cur.isEmpty { bouts.append(cur) }

        var detected: [EffortEventItem] = []
        for bout in bouts {
            guard bout.count >= 3 else { continue } // >= 15 min sustained activity
            let startEp = bout.first!.epochSec
            let endEp = bout.last!.epochSec + 300
            let durMin = max(Int((endEp - startEp) / 60), bout.count * 5)
            let meanHr = bout.map(\.avgHrBpm).reduce(0.0, +) / Double(bout.count)
            let meanHrrPct = (meanHr - rhrRef) / hrr
            guard meanHrrPct >= 0.45 else { continue }

            let startDt = Date(timeIntervalSince1970: TimeInterval(startEp))
            let endDt = Date(timeIntervalSince1970: TimeInterval(endEp))
            let rangeStr = "\(AppFormatters.hhmmString(from: startDt, calendar: calendar)) - \(AppFormatters.hhmmString(from: endDt, calendar: calendar))"

            let zoneSec6 = karvonenZoneSeconds6(from: bout, rhrRef: rhrRef, maxHr: maxHr)
            let hrPts = bout.map {
                TimedBiometricPoint(minuteOfDay: $0.minuteOfDay, value: AppleHealthExportImporter.round1($0.avgHrBpm), epochSec: $0.epochSec)
            }
            let minHr = Int((bout.map(\.minHrBpm).min() ?? meanHr).rounded())
            let maxHrVal = Int((bout.map(\.maxHrBpm).max() ?? meanHr).rounded())
            let estKcal = estimateKeytelKcal(avgHr: meanHr, durationMin: Double(durMin), profile: profile)
            let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
                durationMin: durMin,
                kcal: estKcal,
                avgHrBpm: Int(meanHr.rounded()),
                rhrBpm: rhrRef,
                maxHrBpm: maxHr,
                banisterB: profile.sex.banisterB,
                hrSamples: hrPts,
                hrZoneSeconds6: zoneSec6
            )

            let title: String
            let category: String
            if meanHrrPct >= 0.72 {
                title = "Alta intensidad (\(deviceLabel))"
                category = "Cardio"
            } else if meanHrrPct >= 0.58 {
                title = "Entrenamiento cardio (\(deviceLabel))"
                category = "Cardio"
            } else {
                title = "Actividad moderada (\(deviceLabel))"
                category = "Actividad"
            }

            let candidate = EffortEventItem(
                id: "wh_ble_wk_\(dateIso)_\(bout.first!.minuteOfDay)",
                title: title,
                timeRange: rangeStr,
                durationMin: durMin,
                avgHrBpm: Int(meanHr.rounded()),
                strainScore: ws.strain21,
                strainPct: ws.strainPct,
                categoryLabel: category,
                kcal: estKcal,
                dateIso: dateIso,
                startEpochSec: startEp,
                hrZoneMinutes6: zoneSec6.map { Int((Double($0) / 60.0).rounded()) },
                activeDurationSec: durMin * 60,
                totalDurationSec: durMin * 60,
                minHrBpm: minHr,
                maxHrBpm: maxHrVal,
                sourceName: "\(deviceLabel) BLE",
                hrZoneSeconds6: zoneSec6,
                hrSamples: hrPts
            )

            let overlapsExisting = existingWorkouts.contains { WhoopExportImporter.workoutsOverlapOrMatch($0, candidate) }
            if !overlapsExisting {
                detected.append(candidate)
            }
        }
        return detected
    }

    // MARK: - 7. Order-Independent Best-of-Both Day Fusion

    /// Weaves cached WHOOP 4.0 / 5.0 BLE telemetry into an existing `RealBiometricDaySummary`
    /// according to `fusionMode`, guaranteeing identical results regardless of sync order
    /// (HealthKit-first OR WHOOP-first) and never discarding Apple Watch's exclusive strengths.
    static func fuseDayWithWhoopCache(
        day inputDay: RealBiometricDaySummary,
        cache: [String: WhoopBleDailySensorCache],
        fusionMode: DualSensorFusionMode,
        hrvMethod: HRVCalculationMethod,
        profile: UserPhysiologyProfile,
        observedPeakHrBpm: Int,
        priorWhoopSkinTempRawBaseline: Double?,
        whoop4AnchorRaw: Double,
        restingHrHint: Double,
        lnHrvBaselineMean: Double,
        daytimeLnHrvBaselineMean: Double?,
        stepBuckets5m: [Int: Int] = [:],
        activeKcalBuckets5m: [Int: Double] = [:],
        healthKitIntradayHr: [(Int64, Int, Double)] = [],
        healthKitDaytimeHrv: [(Int64, Double)] = [],
        calendar: Calendar = .current
    ) -> RealBiometricDaySummary {
        let iso = inputDay.dateIso
        let todayCache = cache[iso]
        let nightBins = overnightBins(forWakeDateIso: iso, cache: cache, calendar: calendar)
        let dayBins = todayCache?.sortedBins ?? []
        guard !dayBins.isEmpty || !nightBins.isEmpty else {
            return inputDay
        }

        let prevCache: WhoopBleDailySensorCache? = {
            guard let dt = AppFormatters.parseIsoDay(iso, calendar: calendar),
                  let prevDt = calendar.date(byAdding: .day, value: -1, to: dt) else { return nil }
            return cache[AppFormatters.isoDayString(from: prevDt, calendar: calendar)]
        }()
        let resolvedCache = todayCache ?? prevCache
        let deviceLabel = resolvedCache?.displayDeviceLabel ?? "WHOOP 4.0"
        let deviceFamily: DeviceFamily = (resolvedCache?.deviceFamilyRaw == "whoop5") ? .whoop5 : .whoop4
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: profile, observedPeakHrBpm: observedPeakHrBpm)
        let maxHr = Double(norms.maxHrBpm)
        var d = inputDay

        // Snapshot Apple Watch HRV/RHR before WHOOP overrides so switching fusionMode offline is 100% lossless!
        let existingIsWhoopBle = (d.hrvSourceDeviceLabel?.contains("WHOOP") == true)
            || (d.hrvMethodLabel?.contains("WHOOP 4.0") == true)
            || (d.hrvMethodLabel?.contains("WHOOP 5.0") == true)
            || (d.hrvMethodLabel?.contains("WHOOP BLE") == true)
        if !existingIsWhoopBle {
            if let h = d.hrvMs, h > 2.0 {
                d.watchBaselineHrvMs = h
                d.watchBaselineHrvLabel = d.hrvMethodLabel
                d.watchBaselineHrvSampleCount = d.hrvSampleCount
            }
            if let r = d.restingHrBpm, r > 25.0 {
                d.watchBaselineRhrBpm = r
            }
        }

        let hasWatchSleep = d.hasRecordedSleep && (d.sleepSession?.sourceName?.contains("WHOOP") != true)
        var usedWatchData = hasWatchSleep
            || d.watchBaselineHrvMs != nil
            || d.vo2MaxMlKgMin != nil
            || d.basalKcal != nil
            || d.wristTempAbsoluteC != nil
            || d.spo2Percent != nil
            || d.workouts.contains(where: { !($0.sourceName?.contains("WHOOP") ?? false) })
        var usedWhoopData = false

        // ── A. SLEEP: Apple Watch primary; WHOOP 4.0 standalone fallback on Watch-off nights (>= 120 min!)
        if hasWatchSleep {
            d.sleepSourceLabel = "Apple Watch"
        } else if let whoopSleep = detectStandaloneWhoopSleep(
            wakeDateIso: iso,
            cache: cache,
            restingHrHint: restingHrHint,
            calendar: calendar
        ) {
            let startDt = Date(timeIntervalSince1970: TimeInterval(whoopSleep.startEpochSec))
            let endDt = Date(timeIntervalSince1970: TimeInterval(whoopSleep.endEpochSec))
            let fullFmt = DateFormatter()
            fullFmt.locale = Locale(identifier: "es_ES")
            fullFmt.dateFormat = "dd/MM/yy 'a las' H:mm"

            d.asleepMinutes = whoopSleep.asleepMinutes
            d.inBedMinutes = whoopSleep.inBedMinutes
            d.awakeMinutes = whoopSleep.awakeMinutes
            d.sleepSourceLabel = "\(deviceLabel) (sin reloj)"
            d.sleepSession = SleepSessionDetail(
                startEpochSec: whoopSleep.startEpochSec,
                endEpochSec: whoopSleep.endEpochSec,
                startTimeLabel: AppFormatters.hhmmString(from: startDt, calendar: calendar),
                endTimeLabel: AppFormatters.hhmmString(from: endDt, calendar: calendar),
                startDateTimeLabel: fullFmt.string(from: startDt),
                sourceName: "\(deviceLabel) BLE",
                awakeSeconds: whoopSleep.awakeMinutes * 60,
                remSeconds: nil,
                coreSeconds: whoopSleep.asleepMinutes * 60,
                deepSeconds: nil,
                latencyMinutes: nil,
                efficiencyPct: whoopSleep.efficiencyPct,
                hrDipPct: nil,
                continuityPct: nil,
                stages: whoopSleep.stages,
                sleepHrSamples: whoopSleep.sleepHrSamples,
                sleepHrvSamples: whoopSleep.sleepHrvSamples,
                sleepRespSamples: [],
                sleepSpo2Samples: []
            )
            usedWhoopData = true
        }

        // ── B. OVERNIGHT HRV (RMSSD) & RHR SCOPED INSIDE REAL SLEEP / SWS INTERVALS
        let sleepStartEp = d.sleepSession?.startEpochSec
        let sleepEndEp = d.sleepSession?.endEpochSec
        if d.hasRecordedSleep, let sEp = sleepStartEp, let eEp = sleepEndEp, eEp > sEp {
            let inSleepWindowBins = nightBins.filter { $0.epochSec >= sEp && $0.epochSec <= eEp }

            // Build exact Apple Watch Deep (SWS) and non-awake asleep spans when staged hypnogram exists
            let stages = d.sleepSession?.stages ?? []
            let swsSpans: [ClosedRange<Int64>] = stages
                .filter { $0.stage == .deep && $0.endEpochSec > $0.startEpochSec }
                .map { $0.startEpochSec...$0.endEpochSec }
            let asleepSpans: [ClosedRange<Int64>] = stages
                .filter { $0.stage != .awake && $0.endEpochSec > $0.startEpochSec }
                .map { $0.startEpochSec...$0.endEpochSec }

            let asleepBins: [WhoopBleFiveMinBin] = asleepSpans.isEmpty
                ? inSleepWindowBins
                : inSleepWindowBins.filter { b in asleepSpans.contains(where: { $0.contains(b.epochSec) }) }

            let swsBins: [WhoopBleFiveMinBin] = swsSpans.isEmpty
                ? []
                : inSleepWindowBins.filter { b in swsSpans.contains(where: { $0.contains(b.epochSec) }) }

            let preferSws = (hrvMethod == .whoop) && swsBins.filter({ $0.rmssdMs != nil }).count >= 2
            let hrvTargetBins = preferSws ? swsBins : (!asleepBins.isEmpty ? asleepBins : inSleepWindowBins)
            let whoopRmssdVals = hrvTargetBins.compactMap(\.rmssdMs).filter { (5.0...250.0).contains($0) }
            let whoopSleepHrVals = hrvTargetBins.map(\.avgHrBpm).filter { (30.0...120.0).contains($0) }

            let preferWhoopOvernight: Bool = {
                switch fusionMode {
                case .autoBestOfBoth, .whoopPrimary:
                    return true
                case .appleWatchPrimary:
                    return d.watchBaselineHrvMs == nil
                }
            }()

            if preferWhoopOvernight, whoopRmssdVals.count >= 2,
               let fusedHrv = WhoopPhysiologyEngine.robustMedian(whoopRmssdVals) {
                d.hrvMs = AppleHealthExportImporter.round1(fusedHrv)
                d.hrvSampleCount = whoopRmssdVals.count
                d.hrvSourceDeviceLabel = "\(deviceLabel) BLE"
                if hasWatchSleep {
                    d.hrvMethodLabel = preferSws
                        ? "RMSSD · \(deviceLabel) + Watch (SWS)"
                        : "RMSSD · \(deviceLabel) + Watch (Sueño)"
                } else {
                    d.hrvMethodLabel = "RMSSD · \(deviceLabel) BLE"
                }
                usedWhoopData = true
            } else if fusionMode == .appleWatchPrimary, let wHrv = d.watchBaselineHrvMs {
                d.hrvMs = wHrv
                d.hrvMethodLabel = d.watchBaselineHrvLabel
                d.hrvSampleCount = d.watchBaselineHrvSampleCount
                d.hrvSourceDeviceLabel = "Apple Watch"
            }

            let preferWhoopRhr = (fusionMode != .appleWatchPrimary) || (d.watchBaselineRhrBpm == nil)
            if preferWhoopRhr, whoopSleepHrVals.count >= 3,
               let fusedRhr = WhoopPhysiologyEngine.robustMedian(whoopSleepHrVals) {
                d.restingHrBpm = AppleHealthExportImporter.round1(fusedRhr)
                usedWhoopData = true
            } else if fusionMode == .appleWatchPrimary, let wRhr = d.watchBaselineRhrBpm {
                d.restingHrBpm = wRhr
            }

            // Upgrade overnight sleep HR/HRV charts with WHOOP's ultra-dense 5-min curve when denser than Watch!
            if var sess = d.sleepSession, !inSleepWindowBins.isEmpty {
                let whoopHrvPts = inSleepWindowBins.compactMap { b -> TimedBiometricPoint? in
                    guard let rm = b.rmssdMs else { return nil }
                    return TimedBiometricPoint(minuteOfDay: b.minuteOfDay, value: AppleHealthExportImporter.round1(rm), epochSec: b.epochSec)
                }
                let whoopHrPts = inSleepWindowBins.filter { $0.avgHrBpm >= 28.0 }.map {
                    TimedBiometricPoint(minuteOfDay: $0.minuteOfDay, value: AppleHealthExportImporter.round1($0.avgHrBpm), epochSec: $0.epochSec)
                }
                if whoopHrvPts.count > sess.sleepHrvSamples.count {
                    sess.sleepHrvSamples = whoopHrvPts
                    usedWhoopData = true
                }
                if whoopHrPts.count > sess.sleepHrSamples.count {
                    sess.sleepHrSamples = whoopHrPts
                    usedWhoopData = true
                }
                d.sleepSession = sess
            }

            // ── C. OVERNIGHT VITALS FALLBACK (RSA Respiratory Rate & Per-Device Anchored Skin Temp Delta)
            if d.respRateRpm == nil {
                let rsaVals = inSleepWindowBins.compactMap(\.rsaRespRpm).filter { (8.5...24.5).contains($0) }
                if rsaVals.count >= 3, let medRsa = WhoopPhysiologyEngine.robustMedian(rsaVals) {
                    d.respRateRpm = AppleHealthExportImporter.round1(medRsa)
                    usedWhoopData = true
                }
            }

            if d.wristTempDeltaC == nil && d.wristTempAbsoluteC == nil {
                let tempRaws = inSleepWindowBins.compactMap(\.skinTempRawMedian)
                if tempRaws.count >= 3 {
                    let sortedR = tempRaws.sorted()
                    let nightRaw = Double(sortedR[sortedR.count / 2])
                    let baselineRaw = priorWhoopSkinTempRawBaseline ?? whoop4AnchorRaw
                    let nightC = skinTempCelsius(raw: Int(nightRaw.rounded()), family: deviceFamily, anchorRaw: whoop4AnchorRaw)
                    let baseC = skinTempCelsius(raw: Int(baselineRaw.rounded()), family: deviceFamily, anchorRaw: whoop4AnchorRaw)
                    let delta = nightC - baseC
                    if abs(delta) <= 4.0 {
                        d.wristTempDeltaC = AppleHealthExportImporter.round1(delta)
                        usedWhoopData = true
                    }
                }
            }
        }

        // Latest daytime HR from WHOOP if missing
        if d.liveHrBpm == nil, let lastBin = dayBins.last(where: { $0.avgHrBpm >= 35.0 }) {
            d.liveHrBpm = Int(lastBin.avgHrBpm.rounded())
            usedWhoopData = true
        }

        // ── D. WORKOUTS: Enrich Watch Workouts with HR Dropouts + Auto-Detect WHOOP-Only Workouts
        let rhrRef = d.restingHrBpm ?? restingHrHint
        let sleepSpanClosed: ClosedRange<Int64>? = (sleepStartEp != nil && sleepEndEp != nil && sleepEndEp! > sleepStartEp!)
            ? (sleepStartEp!...sleepEndEp!)
            : nil

        if !dayBins.isEmpty {
            // 1. Enrich any Apple Watch / manual workouts missing HR samples or zones
            var updatedWorkouts = d.workouts.map { w in
                enrichWorkoutWithWhoop(workout: w, bins: dayBins, rhrRef: rhrRef, maxHr: maxHr, profile: profile)
            }
            // 2. Append non-overlapping WHOOP-only workouts (zero duplication!)
            let whoopOnlyWorkouts = detectStandaloneWhoopWorkouts(
                dateIso: iso,
                bins: dayBins,
                existingWorkouts: updatedWorkouts,
                sleepSpan: sleepSpanClosed,
                rhrRef: rhrRef,
                maxHr: maxHr,
                profile: profile,
                deviceLabel: deviceLabel,
                calendar: calendar
            )
            if !whoopOnlyWorkouts.isEmpty {
                updatedWorkouts.append(contentsOf: whoopOnlyWorkouts)
                updatedWorkouts.sort { ($0.startEpochSec ?? 0) < ($1.startEpochSec ?? 0) }
                usedWhoopData = true
            }
            d.workouts = updatedWorkouts

            // 3. Reconcile daily HR zones Z0..Z5 without double counting when WHOOP added HR coverage
            let existingZoneTotal = d.hrZoneMinutes.reduce(0, +)
            if existingZoneTotal == 0 || !whoopOnlyWorkouts.isEmpty {
                var coveredSpans: [ClosedRange<Int64>] = []
                var exactSec6 = [0, 0, 0, 0, 0, 0]
                for wk in d.workouts {
                    if let z6 = wk.hrZoneSeconds6, z6.count == 6, z6.reduce(0, +) > 0 {
                        for i in 0..<6 { exactSec6[i] += max(z6[i], 0) }
                        if let sEp = wk.startEpochSec {
                            let spanSec = Int64(max(wk.totalDurationSec ?? (wk.durationMin * 60), 60))
                            coveredSpans.append(sEp...(sEp + spanSec))
                        }
                    }
                }
                let residualWhoopSamples: [(Int64, Double)] = dayBins.compactMap { b in
                    guard b.avgHrBpm >= 35.0 else { return nil }
                    if coveredSpans.contains(where: { $0.contains(b.epochSec) }) { return nil }
                    return (b.epochSec, b.avgHrBpm)
                }
                var dailyZones6 = exactSec6.map { Int((Double($0) / 60.0).rounded()) }
                if residualWhoopSamples.count >= 2 {
                    let resMin6 = AppleHealthExportImporter.computeHrZoneMinutes6(
                        samples: residualWhoopSamples,
                        workoutSpans: [],
                        maxHr: maxHr,
                        rhr: rhrRef
                    )
                    for i in 0..<6 { dailyZones6[i] += resMin6[i] }
                }
                if dailyZones6.reduce(0, +) > 0 {
                    d.hrZone0Minutes = dailyZones6[0] > 0 ? dailyZones6[0] : d.hrZone0Minutes
                    d.hrZoneMinutes = Array(dailyZones6.dropFirst())
                    usedWhoopData = true
                }
            }
        }

        // ── E. 24/7 CONTINUOUS STRESS TIMELINE FUSION (WHOOP HR + Daytime RMSSD + Watch Motion Filters)
        if !dayBins.isEmpty {
            let dayStartEp = AppFormatters.parseIsoDay(iso, calendar: calendar).map { Int64(calendar.startOfDay(for: $0).timeIntervalSince1970) }
            let workoutLoadSpans: [(span: ClosedRange<Int64>, strainPct: Int)] = d.workouts.compactMap { w in
                guard let sEp = w.startEpochSec else { return nil }
                let eEp = sEp + Int64(max(w.totalDurationSec ?? (w.durationMin * 60), 60))
                return (sEp...eEp, max(w.strainPct, 1))
            }

            let hrvFactor = WhoopPhysiologyEngine.computeStressHrvFactor(
                hrvMs: d.hrvMs,
                lnHrvBaselineMean: lnHrvBaselineMean,
                method: hrvMethod
            )

            // Merge HR tuples (HealthKit intraday + WHOOP 5-min bins) and daytime HRV tuples
            var combinedHrTuples = healthKitIntradayHr
            let hkBinsPresent = Set(healthKitIntradayHr.map { min(max($0.1 / 5, 0), 287) })
            for b in dayBins where b.avgHrBpm >= 35.0 {
                let binIdx = min(max(b.minuteOfDay / 5, 0), 287)
                // Always fill Watch-off gaps; in autoBestOfBoth / whoopPrimary also inject WHOOP HR!
                if fusionMode != .appleWatchPrimary || !hkBinsPresent.contains(binIdx) {
                    combinedHrTuples.append((b.epochSec, b.minuteOfDay, b.avgHrBpm))
                }
            }
            var combinedDayHrv = healthKitDaytimeHrv
            for b in dayBins {
                if let rm = b.rmssdMs, (8.0...220.0).contains(rm) {
                    combinedDayHrv.append((b.epochSec, rm))
                }
            }

            let whoopBuiltStress = AppleHealthExportImporter.buildFiveMinuteStressSamples(
                hrSamples: combinedHrTuples,
                rhrRef: rhrRef,
                maxHr: maxHr,
                hrvFactor: hrvFactor,
                sleepStartEpoch: sleepStartEp,
                sleepEndEpoch: sleepEndEp,
                workoutSpans: [],
                stepBuckets5m: stepBuckets5m,
                daytimeHrvSamples: combinedDayHrv,
                daytimeLnHrvBaselineMean: daytimeLnHrvBaselineMean,
                method: hrvMethod,
                workoutLoadSpans: workoutLoadSpans,
                activeKcalBuckets5m: activeKcalBuckets5m,
                includeWorkoutStress: true
            )

            if !whoopBuiltStress.isEmpty {
                if healthKitIntradayHr.isEmpty && !d.stressSamples5m.isEmpty {
                    // Re-fusing after a standalone WHOOP BLE chunk while preserving existing Watch-filtered stress bins!
                    var mergedByMin: [Int: TimedBiometricPoint] = [:]
                    if fusionMode == .whoopPrimary {
                        for p in d.stressSamples5m { mergedByMin[p.minuteOfDay] = p }
                        for p in whoopBuiltStress { mergedByMin[p.minuteOfDay] = p }
                    } else {
                        // Preserve Watch locomotion-filtered bins where present and fill all Watch-off/charging gaps with WHOOP!
                        for p in whoopBuiltStress { mergedByMin[p.minuteOfDay] = p }
                        for p in d.stressSamples5m { mergedByMin[p.minuteOfDay] = p }
                    }
                    let merged = mergedByMin.keys.sorted().compactMap { mergedByMin[$0] }
                    let filledGaps = merged.count > d.stressSamples5m.count
                    d.stressSamples5m = merged
                    d.stressSourceLabel = (filledGaps || fusionMode == .whoopPrimary) ? "\(deviceLabel) + Watch" : "Apple Watch"
                    if filledGaps || fusionMode == .whoopPrimary { usedWhoopData = true }
                    if !d.stressSamples5m.isEmpty { usedWatchData = true }
                } else {
                    d.stressSamples5m = whoopBuiltStress
                    d.stressSourceLabel = !healthKitIntradayHr.isEmpty ? "\(deviceLabel) + Watch" : "\(deviceLabel) (24/7)"
                    usedWhoopData = true
                }
                d.stressScore = WhoopPhysiologyEngine.computeAwakeDailyStressScore(
                    stressSamples5m: d.stressSamples5m,
                    sleepStartEpoch: sleepStartEp,
                    sleepEndEpoch: sleepEndEp
                )
            }
            _ = dayStartEp
        }

        // ── F. STEPS FALLBACK (WHOOP 5 only; WHOOP 4.0 leaves Watch steps untouched!)
        let whoopStepsTotal = dayBins.compactMap(\.stepDelta).reduce(0, +)
        if whoopStepsTotal > 0 {
            if let existingSteps = d.stepsCount {
                d.stepsCount = max(existingSteps, whoopStepsTotal)
            } else {
                d.stepsCount = whoopStepsTotal
                usedWhoopData = true
            }
        }

        // ── G. PROVENANCE TAGS
        if usedWhoopData && usedWatchData {
            d.dualSensorFusionLabel = "Fusión Dual · \(deviceLabel) + Watch"
        } else if usedWhoopData {
            d.dualSensorFusionLabel = "\(deviceLabel) BLE"
        } else if usedWatchData {
            d.dualSensorFusionLabel = "Apple Watch"
        }

        // Strict zero-fabrication sleep gate invariant
        if !d.hasRecordedSleep {
            d.sleepPct = nil
            d.sleepPerformancePct = nil
            d.recoveryPct = nil
        }

        return d
    }

    // MARK: - Helpers

    private static func karvonenZoneSeconds6(
        from bins: [WhoopBleFiveMinBin],
        rhrRef: Double,
        maxHr: Double
    ) -> [Int] {
        let hrr = max(maxHr - rhrRef, 45.0)
        var sec6 = [0, 0, 0, 0, 0, 0]
        for b in bins where b.avgHrBpm >= 35.0 {
            let pctHrr = (b.avgHrBpm - rhrRef) / hrr
            let z: Int
            if pctHrr < 0.50 { z = 0 }
            else if pctHrr < 0.60 { z = 1 }
            else if pctHrr < 0.70 { z = 2 }
            else if pctHrr < 0.80 { z = 3 }
            else if pctHrr < 0.90 { z = 4 }
            else { z = 5 }
            sec6[z] += 300
        }
        return sec6
    }

    private static func estimateKeytelKcal(avgHr: Double, durationMin: Double, profile: UserPhysiologyProfile) -> Int {
        let age = profile.effectiveAgeYears
        let wt = profile.weightKg
        let kcalPerMin: Double
        switch profile.sex {
        case .male:
            kcalPerMin = (-55.0969 + 0.6309 * avgHr + 0.1988 * wt + 0.2017 * age) / 4.184
        case .female:
            kcalPerMin = (-20.4022 + 0.4472 * avgHr - 0.1263 * wt + 0.074 * age) / 4.184
        case .nonBinary:
            let m = (-55.0969 + 0.6309 * avgHr + 0.1988 * wt + 0.2017 * age) / 4.184
            let f = (-20.4022 + 0.4472 * avgHr - 0.1263 * wt + 0.074 * age) / 4.184
            kcalPerMin = (m + f) / 2.0
        }
        return max(Int((max(kcalPerMin, 2.5) * durationMin).rounded()), 20)
    }
}
