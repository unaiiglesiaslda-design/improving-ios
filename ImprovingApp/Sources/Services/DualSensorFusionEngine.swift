import Foundation
import AppleWatchReader
import WhoopProtocol

/// Pure, deterministic Dual-Sensor Fusion Engine (v2) weaving **WHOOP 4.0 / 5.0 Direct BLE** telemetry
/// with **Apple Watch / HealthKit** summaries to take the physiological best from each device:
///
/// - **1 Hz Fidelity in Compact Storage**: Preserves exact 5-bpm HR duration histograms (`hrBpm5HistogramSec`)
///   and active 1-min HR points (`minuteHrValues`) inside 5-min bins so HIIT sprints, Karvonen Z4/Z5 seconds,
///   and Watch optical dropout healing stay accurate without storing 86,400 raw rows/day.
/// - **Exact Chunk-Boundary Merging**: Additively combines HR sums, histograms, and beat-count-weighted
///   RMSSD when a 5-min bin spans two BLE historical chunks, while keeping historical offload authoritative over live frames.
/// - **Sleep Stages, Last-SWS, Lights-Out Latency & Watch-Off Naps**: Apple Watch primary for Deep/REM/Core/Awake;
///   WHOOP 4.0 continuous beat-to-beat RMSSD scoped inside Watch's **last consolidated SWS** (WHOOP mode) or
///   asleep intervals (Bevel mode). On Watch-off nights, detects sleep (`>= 120 min`), computes `hrDipPct`,
///   `continuityPct`, explicit «Apagar luces» latency, RSA respiratory rate, per-device anchored skin temp delta,
///   and quiet daytime naps (20–120 min).
/// - **Partial Optical Dropout Gap-Healing (`> 90s`)**: Splices WHOOP 1-min HR into Watch workout optical dropouts
///   while preserving 100% of Apple Watch GPS routes, splits, calories, VO₂ max, and Strength Builder sets.
/// - **Concordance & Coverage Diagnostics + 90-Day Cache Pruning**: Tracks WHOOP nocturnal coverage %,
///   Watch-vs-WHOOP RHR agreement, and prunes raw 5-min bins older than 90 days (never touching fused `realHistory`).
enum DualSensorFusionEngine {

    struct StandaloneWhoopSleepResult: Equatable {
        let startEpochSec: Int64
        let endEpochSec: Int64
        let asleepMinutes: Int
        let inBedMinutes: Int
        let awakeMinutes: Int
        let efficiencyPct: Int
        let continuityPct: Int
        let hrDipPct: Double?
        let stages: [SleepStageBlock]
        let sleepHrSamples: [TimedBiometricPoint]
        let sleepHrvSamples: [TimedBiometricPoint]
        var deepMinutes: Int? = nil
        var remMinutes: Int? = nil
        var coreMinutes: Int? = nil
        var recoverySlopeBpmPerHour: Double? = nil
        var nadirMinuteOfDay: Int? = nil
    }

    // MARK: - 1. Stream Ingestion into Compact 5-Minute Cache (1 Hz Histogram + Exact Chunk-Boundary Merge)

    /// Minimum plausible Unix timestamp (2020-01-01 00:00:00 UTC) to quarantine dead-battery WHOOP RTC resets (1970/2000).
    static let minPlausibleEpochSec: Int = 1_577_836_800

    /// Folds a decoded WHOOP BLE `Streams` payload (`hr`, `rr`, `skinTemp`, `gravity`, `steps`)
    /// into compact 5-minute persisted bins keyed by `yyyy-MM-dd`.
    /// - `isHistoricalOffload`: true for banked flash chunks (authoritative over sparse live BLE ticks).
    /// - `enforceStrictWallClockCeiling`: true on live hardware offloads to quarantine future-drifted clocks (`> now + 24h`).
    @discardableResult
    static func ingestStreamsIntoCache(
        _ streams: Streams,
        family: DeviceFamily,
        cache: inout [String: WhoopBleDailySensorCache],
        isHistoricalOffload: Bool = true,
        calendar: Calendar = .current,
        nowEpoch: Int64 = Int64(Date().timeIntervalSince1970),
        enforceStrictWallClockCeiling: Bool = false
    ) -> Set<String> {
        let familyTag = (family == .whoop5) ? "whoop5" : "whoop4"
        var touchedDates = Set<String>()
        let maxPlausibleTs: Int = enforceStrictWallClockCeiling
            ? Int(nowEpoch) + 86_400
            : max(Int(nowEpoch) + 86_400, 1_893_456_000)

        func isPlausibleTs(_ ts: Int) -> Bool {
            ts >= minPlausibleEpochSec && ts <= maxPlausibleTs
        }

        var minuteBucketCache: [Int: (iso: String, binMod: Int, offset: Int)] = [:]
        minuteBucketCache.reserveCapacity(1440)

        func dayAndBin(for unixSec: Int) -> (iso: String, minuteOfDay: Int, minuteOffset: Int, binEpoch: Int64) {
            let minuteKey = unixSec >= 0 ? (unixSec / 60) : ((unixSec - 59) / 60)
            let binEpoch = Int64(unixSec - ((unixSec % 300 + 300) % 300))
            if let hit = minuteBucketCache[minuteKey] {
                return (hit.iso, hit.binMod, hit.offset, binEpoch)
            }
            let dt = Date(timeIntervalSince1970: TimeInterval(unixSec))
            let iso = AppFormatters.isoDayString(from: dt, calendar: calendar)
            let comps = calendar.dateComponents([.hour, .minute], from: dt)
            let rawMod = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
            let binMod = min(max((rawMod / 5) * 5, 0), 1435)
            let offset = min(max(rawMod - binMod, 0), 4)
            minuteBucketCache[minuteKey] = (iso, binMod, offset)
            return (iso, binMod, offset, binEpoch)
        }

        // Build historical off-wrist mask from WHOOP 4.0 `skin_contact@55` (`0 = off-wrist`),
        // WHOOP 5/MG `v18Aux` (`opticalBaselineA == 0 && opticalBaselineB == 0` — hardware-verified over 18,602 real records),
        // AND `WRIST_OFF(10)` -> `WRIST_ON(9)` event intervals so off-wrist seconds NEVER inject bogus HR/HRV/temp or sleep!
        var explicitOnWristSec = Set<Int>()
        var explicitOffWristSec = Set<Int>()
        var offWristByKey: [String: [Int: (count: Int, binEpoch: Int64)]] = [:]
        var bandAsleepByKey: [String: [Int: (sec: Int, binEpoch: Int64)]] = [:]
        for sc in streams.skinContact where isPlausibleTs(sc.ts) {
            if sc.onWrist {
                explicitOnWristSec.insert(sc.ts)
            } else {
                explicitOffWristSec.insert(sc.ts)
                let info = dayAndBin(for: sc.ts)
                var dayMap = offWristByKey[info.iso] ?? [:]
                var entry = dayMap[info.minuteOfDay] ?? (0, info.binEpoch)
                entry.count += 1
                dayMap[info.minuteOfDay] = entry
                offWristByKey[info.iso] = dayMap
            }
        }
        for aux in streams.v18Aux where isPlausibleTs(aux.ts) {
            if let a = aux.opticalBaselineA, let b = aux.opticalBaselineB {
                if a == 0 && b == 0 {
                    explicitOffWristSec.insert(aux.ts)
                    let info = dayAndBin(for: aux.ts)
                    var dayMap = offWristByKey[info.iso] ?? [:]
                    var entry = dayMap[info.minuteOfDay] ?? (0, info.binEpoch)
                    entry.count += 1
                    dayMap[info.minuteOfDay] = entry
                    offWristByKey[info.iso] = dayMap
                } else if a > 0 && b > 0 {
                    explicitOnWristSec.insert(aux.ts)
                }
            }
        }
        for ss in streams.sleepState where isPlausibleTs(ss.ts) {
            if ss.state == 2 && !explicitOffWristSec.contains(ss.ts) {
                let info = dayAndBin(for: ss.ts)
                var dayMap = bandAsleepByKey[info.iso] ?? [:]
                var entry = dayMap[info.minuteOfDay] ?? (0, info.binEpoch)
                entry.sec += 1
                dayMap[info.minuteOfDay] = entry
                bandAsleepByKey[info.iso] = dayMap
            }
        }

        let wristEvents = streams.events
            .filter { ($0.kind.hasPrefix("WRIST_OFF") || $0.kind.hasPrefix("WRIST_ON")) && isPlausibleTs($0.ts) }
            .sorted { $0.ts < $1.ts }
        var offWristSpans: [(start: Int, end: Int)] = []
        var openOffStart: Int? = nil
        let maxChunkTs: Int = {
            let candidates: [Int?] = [
                streams.hr.map(\.ts).max(),
                streams.rr.map(\.ts).max(),
                streams.skinTemp.map(\.ts).max(),
                streams.skinContact.map(\.ts).max(),
                wristEvents.map(\.ts).max()
            ]
            return candidates.compactMap { $0 }.max() ?? Int(nowEpoch)
        }()
        for ev in wristEvents {
            if ev.kind.hasPrefix("WRIST_OFF") {
                if openOffStart == nil { openOffStart = ev.ts }
            } else if ev.kind.hasPrefix("WRIST_ON") {
                if let s = openOffStart, ev.ts >= s {
                    offWristSpans.append((start: s, end: ev.ts))
                }
                openOffStart = nil
            }
        }
        if let s = openOffStart {
            let cappedEnd = min(max(s, maxChunkTs), s + 4 * 3600)
            offWristSpans.append((start: s, end: cappedEnd))
        }

        func isOffWristTimestamp(_ ts: Int) -> Bool {
            if explicitOffWristSec.contains(ts) { return true }
            if explicitOnWristSec.contains(ts) { return false }
            for sp in offWristSpans where ts >= sp.start && ts <= sp.end {
                return true
            }
            return false
        }

        func recordEventOffWristSecond(_ ts: Int) {
            guard !explicitOffWristSec.contains(ts) else { return }
            let info = dayAndBin(for: ts)
            var dayMap = offWristByKey[info.iso] ?? [:]
            var entry = dayMap[info.minuteOfDay] ?? (0, info.binEpoch)
            entry.count += 1
            dayMap[info.minuteOfDay] = entry
            offWristByKey[info.iso] = dayMap
        }

        // Accumulate HR samples with 1 Hz duration histogram (5-bpm buckets) and 1-minute sub-buckets
        struct HrAccum {
            var sum: Double = 0
            var minV: Double = 999
            var maxV: Double = 0
            var count: Int = 0
            var binEpoch: Int64
            var hist5BpmSec: [Int: Int] = [:]
            var minuteSums: [Int: (sum: Double, count: Int)] = [:]
        }
        var hrByTs: [Int: HRSample] = [:]
        hrByTs.reserveCapacity(streams.hr.count)
        for sample in streams.hr where (28...235).contains(sample.bpm) && isPlausibleTs(sample.ts) {
            if isOffWristTimestamp(sample.ts) {
                recordEventOffWristSecond(sample.ts)
                continue
            }
            // Deduplicate exact same-second re-offload collisions inside a single batch
            hrByTs[sample.ts] = sample
        }
        // WHOOP 5/MG v26 PPG-derived HR fallback strictly for timestamps without measured v18 HR
        for ppg in streams.ppgHr where isPlausibleTs(ppg.ts) && hrByTs[ppg.ts] == nil {
            guard (28...235).contains(ppg.bpm) else { continue }
            if isOffWristTimestamp(ppg.ts) {
                recordEventOffWristSecond(ppg.ts)
                continue
            }
            hrByTs[ppg.ts] = HRSample(ts: ppg.ts, bpm: ppg.bpm)
        }
        let sortedHr = hrByTs.values.sorted { $0.ts < $1.ts }

        var hrByKey: [String: [Int: HrAccum]] = [:]
        for idx in 0..<sortedHr.count {
            let s = sortedHr[idx]
            let info = dayAndBin(for: s.ts)
            let bpm = Double(s.bpm)
            // Compute actual duration represented by this sample (1..10s, defaulting to 1s for 1 Hz tail)
            let dtSec: Int = {
                if idx + 1 < sortedHr.count {
                    let delta = sortedHr[idx + 1].ts - s.ts
                    if delta >= 1 && delta <= 10 { return delta }
                }
                return 1
            }()
            let bpmBucket = (s.bpm / 5) * 5

            var dayMap = hrByKey[info.iso] ?? [:]
            if var acc = dayMap[info.minuteOfDay] {
                acc.sum += bpm
                acc.minV = min(acc.minV, bpm)
                acc.maxV = max(acc.maxV, bpm)
                acc.count += 1
                acc.hist5BpmSec[bpmBucket, default: 0] += dtSec
                var mSlot = acc.minuteSums[info.minuteOffset] ?? (0.0, 0)
                mSlot.sum += bpm
                mSlot.count += 1
                acc.minuteSums[info.minuteOffset] = mSlot
                dayMap[info.minuteOfDay] = acc
            } else {
                var acc = HrAccum(sum: bpm, minV: bpm, maxV: bpm, count: 1, binEpoch: info.binEpoch)
                acc.hist5BpmSec[bpmBucket] = dtSec
                acc.minuteSums[info.minuteOffset] = (bpm, 1)
                dayMap[info.minuteOfDay] = acc
            }
            hrByKey[info.iso] = dayMap
        }

        // Accumulate stable-sorted beat-to-beat RR intervals per (iso, binMod) preserving exact timestamps
        // for hardware over-count coverage gating (`rrCoverage <= 1.10`), Lomb-Scargle HF/LF, and Baevsky SI!
        let sortedRR = streams.rr.sortedByTsStable()
        var rrByKey: [String: [Int: (hist: [(ts: Int, rrMs: Int)], other: [(ts: Int, rrMs: Int)], binEpoch: Int64)]] = [:]
        for r in sortedRR where (300...2000).contains(r.rrMs) && isPlausibleTs(r.ts) && !isOffWristTimestamp(r.ts) {
            let info = dayAndBin(for: r.ts)
            var dayMap = rrByKey[info.iso] ?? [:]
            var entry = dayMap[info.minuteOfDay] ?? (hist: [], other: [], binEpoch: info.binEpoch)
            let isHistorical = (r.srcChannel == .whoop4Historical || r.srcChannel == .whoop5Historical)
            if isHistorical {
                entry.hist.append((ts: r.ts, rrMs: r.rrMs))
            } else {
                entry.other.append((ts: r.ts, rrMs: r.rrMs))
            }
            dayMap[info.minuteOfDay] = entry
            rrByKey[info.iso] = dayMap
        }

        // Accumulate consecutive 1 Hz gravity L2 vector deltas + gravity-removed dynamic acceleration (`dynAccel`)
        let sortedGrav = streams.gravity.filter { isPlausibleTs($0.ts) }.sorted { $0.ts < $1.ts }
        var gravByKey: [String: [Int: (sum: Double, count: Int, dynSum: Double, dynCount: Int, binEpoch: Int64)]] = [:]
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
                var entry = dayMap[info.minuteOfDay] ?? (sum: 0.0, count: 0, dynSum: 0.0, dynCount: 0, binEpoch: info.binEpoch)
                entry.sum += deltaG
                entry.count += 1
                if let da = cur.dynAccel, da.isFinite && da >= 0.0 && da <= 8.0 {
                    entry.dynSum += da
                    entry.dynCount += 1
                }
                dayMap[info.minuteOfDay] = entry
                gravByKey[info.iso] = dayMap
            }
        }

        // Accumulate in-band skin temperature raw ADC samples (strictly on-wrist)
        var tempByKey: [String: [Int: (raws: [Int], binEpoch: Int64)]] = [:]
        for st in streams.skinTemp where isPlausibleTs(st.ts) && !isOffWristTimestamp(st.ts) {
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

        // Accumulate step counter deltas + WHOOP 5/MG activity_class@63 (0=still, 1=walk, 2=run)
        let sortedSteps = streams.steps.filter { isPlausibleTs($0.ts) }.sorted { $0.ts < $1.ts }
        var stepsByKey: [String: [Int: (delta: Int, binEpoch: Int64)]] = [:]
        var actClassByKey: [String: [Int: (still: Int, walk: Int, run: Int, binEpoch: Int64)]] = [:]
        for st in sortedSteps {
            if let cls = st.activityClass, (0...2).contains(cls) {
                let info = dayAndBin(for: st.ts)
                var dayMap = actClassByKey[info.iso] ?? [:]
                var entry = dayMap[info.minuteOfDay] ?? (0, 0, 0, info.binEpoch)
                if cls == 0 { entry.still += 1 }
                else if cls == 1 { entry.walk += 1 }
                else if cls == 2 { entry.run += 1 }
                dayMap[info.minuteOfDay] = entry
                actClassByKey[info.iso] = dayMap
            }
        }
        if sortedSteps.count >= 2 {
            for i in 1..<sortedSteps.count {
                let prevC = sortedSteps[i - 1].counter
                let curC = sortedSteps[i].counter
                let diff = curC >= prevC ? (curC - prevC) : ((65_536 - prevC) + curC)
                guard diff > 0 && diff < 2_000 else { continue }
                let info = dayAndBin(for: sortedSteps[i].ts)
                var dayMap = stepsByKey[info.iso] ?? [:]
                var entry = dayMap[info.minuteOfDay] ?? (0, info.binEpoch)
                entry.delta += diff
                dayMap[info.minuteOfDay] = entry
                stepsByKey[info.iso] = dayMap
            }
        }

        // Accumulate WHOOP 4.0 v24 optical signal quality (`signal_quality@82`)
        var sigQualByKey: [String: [Int: (sum: Int, count: Int, binEpoch: Int64)]] = [:]
        for sq in streams.signalQuality where isPlausibleTs(sq.ts) && !isOffWristTimestamp(sq.ts) {
            let info = dayAndBin(for: sq.ts)
            var dayMap = sigQualByKey[info.iso] ?? [:]
            var entry = dayMap[info.minuteOfDay] ?? (0, 0, info.binEpoch)
            entry.sum += max(0, sq.raw)
            entry.count += 1
            dayMap[info.minuteOfDay] = entry
            sigQualByKey[info.iso] = dayMap
        }

        // Accumulate WHOOP 5/MG v18 optical quality dropouts (`hrQualityFlags@36 bit7 == 0` OR saturated amp 128/128)
        var v18QualByKey: [String: [Int: (bad: Int, total: Int, binEpoch: Int64)]] = [:]
        for aux in streams.v18Aux where isPlausibleTs(aux.ts) && !isOffWristTimestamp(aux.ts) {
            let hasFlags = (aux.hrQualityFlags != nil)
            let hasAmps = (aux.opticalAmpA != nil && aux.opticalAmpB != nil)
            guard hasFlags || hasAmps else { continue }
            let flagBad = aux.hrQualityFlags.map { ($0 & 0x80) == 0 } ?? false
            let ampSaturated = (aux.opticalAmpA == 128 && aux.opticalAmpB == 128)
            let info = dayAndBin(for: aux.ts)
            var dayMap = v18QualByKey[info.iso] ?? [:]
            var entry = dayMap[info.minuteOfDay] ?? (0, 0, info.binEpoch)
            if flagBad || ampSaturated { entry.bad += 1 }
            entry.total += 1
            dayMap[info.minuteOfDay] = entry
            v18QualByKey[info.iso] = dayMap
        }

        // Accumulate WHOOP 4.0 v24 ambient light (`ambient@74`) for bedroom darkness & daylight exposure analytics
        var ambLightByKey: [String: [Int: (vals: [Int], maxV: Int, binEpoch: Int64)]] = [:]
        for amb in streams.ambientLight where isPlausibleTs(amb.ts) && amb.raw >= 0 {
            let info = dayAndBin(for: amb.ts)
            var dayMap = ambLightByKey[info.iso] ?? [:]
            var entry = dayMap[info.minuteOfDay] ?? ([], 0, info.binEpoch)
            entry.vals.append(amb.raw)
            if amb.raw > entry.maxV { entry.maxV = amb.raw }
            dayMap[info.minuteOfDay] = entry
            ambLightByKey[info.iso] = dayMap
        }

        // Capture compact 30-second nocturnal epochs strictly on historical offloads for PSG-calibrated
        // standalone WHOOP sleep staging (`WhoopSleepStagerV2`: 11-min HR flatness, night-relative jerk floor, RSA DFT).
        let nocturnalEpochsByIso: [String: [WhoopBleSleepEpoch30s]] = isHistoricalOffload
            ? WhoopSleepStagerV2.extractNocturnalEpochs30s(
                sortedHr: sortedHr,
                sortedRR: sortedRR,
                sortedGrav: sortedGrav,
                isOffWrist: isOffWristTimestamp,
                isPlausibleTs: isPlausibleTs,
                calendar: calendar
            )
            : [:]

        // Union all affected dates and merge cleanly into persisted `cache`
        var allDates = Set<String>()
        allDates.formUnion(hrByKey.keys)
        allDates.formUnion(rrByKey.keys)
        allDates.formUnion(gravByKey.keys)
        allDates.formUnion(tempByKey.keys)
        allDates.formUnion(stepsByKey.keys)
        allDates.formUnion(offWristByKey.keys)
        allDates.formUnion(sigQualByKey.keys)
        allDates.formUnion(v18QualByKey.keys)
        allDates.formUnion(ambLightByKey.keys)
        allDates.formUnion(bandAsleepByKey.keys)
        allDates.formUnion(actClassByKey.keys)
        allDates.formUnion(nocturnalEpochsByIso.keys)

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
            if let m = offWristByKey[iso] { binMods.formUnion(m.keys) }
            if let m = sigQualByKey[iso] { binMods.formUnion(m.keys) }
            if let m = v18QualByKey[iso] { binMods.formUnion(m.keys) }
            if let m = ambLightByKey[iso] { binMods.formUnion(m.keys) }
            if let m = bandAsleepByKey[iso] { binMods.formUnion(m.keys) }
            if let m = actClassByKey[iso] { binMods.formUnion(m.keys) }

            for mod in binMods {
                let hrAcc = hrByKey[iso]?[mod]
                let rrEntry = rrByKey[iso]?[mod]
                let gravEntry = gravByKey[iso]?[mod]
                let tempEntry = tempByKey[iso]?[mod]
                let stepEntry = stepsByKey[iso]?[mod]
                let offWristEntry = offWristByKey[iso]?[mod]
                let sigQualEntry = sigQualByKey[iso]?[mod]
                let v18QualEntry = v18QualByKey[iso]?[mod]
                let ambLightEntry = ambLightByKey[iso]?[mod]
                let bandAsleepEntry = bandAsleepByKey[iso]?[mod]
                let actClassEntry = actClassByKey[iso]?[mod]

                let incomingOffWristSec: Int? = offWristEntry.map { min($0.count, 300) }
                let incomingMeanSigQual: Int? = sigQualEntry.flatMap { e in
                    e.count > 0 ? Int((Double(e.sum) / Double(e.count)).rounded()) : nil
                }
                let incomingAmbMedian: Int? = ambLightEntry.flatMap { e in
                    guard !e.vals.isEmpty else { return nil }
                    let s = e.vals.sorted()
                    return s[s.count / 2]
                }
                let incomingAmbMax: Int? = ambLightEntry.flatMap { $0.vals.isEmpty ? nil : $0.maxV }
                let incomingBandAsleepSec: Int? = bandAsleepEntry.map { min($0.sec, 300) }
                let incomingDominantActClass: Int? = actClassEntry.flatMap { e in
                    let total = e.still + e.walk + e.run
                    guard total > 0 else { return nil }
                    if e.run >= e.walk && e.run >= e.still { return 2 }
                    if e.walk >= e.still { return 1 }
                    return 0
                }
                let opticalQualityDropout: Bool = {
                    if let ow = incomingOffWristSec, ow >= 180 { return true }
                    if let sq = incomingMeanSigQual, sq <= 50 { return true }
                    if let v18 = v18QualEntry, v18.total >= 15, Double(v18.bad) / Double(v18.total) >= 0.55 {
                        return true
                    }
                    return false
                }()

                let chosenRRSamples: [(ts: Int, rrMs: Int)] = {
                    guard let rr = rrEntry else { return [] }
                    if rr.hist.count >= 10 { return rr.hist }
                    if rr.other.count >= 10 { return rr.other }
                    return !rr.hist.isEmpty ? rr.hist : rr.other
                }()
                let rrAudit = chosenRRSamples.count >= 10
                    ? WhoopPhysiologyEngine.cleanAndAuditRRTachogram(samples: chosenRRSamples)
                    : nil
                let isOverCountRejected = (rrAudit?.verdict == .overCountRejected)
                let chosenRR: [Double] = rrAudit?.verdict.isTrustworthy == true
                    ? (rrAudit?.rrMs ?? [])
                    : (isOverCountRejected ? [] : chosenRRSamples.map { Double($0.rrMs) })

                let computedRmssd: Double? = (isOverCountRejected || opticalQualityDropout)
                    ? nil
                    : (rrAudit?.rmssdMs ?? (chosenRR.count >= 10 ? WhoopPhysiologyEngine.computeRmssdFromRRSegments([chosenRR]) : nil))
                let incomingRrSpanStart: Int? = computedRmssd != nil ? chosenRRSamples.first?.ts : nil
                let incomingRrSpanEnd: Int? = computedRmssd != nil ? chosenRRSamples.last?.ts : nil
                let computedRsa: Double? = (!isOverCountRejected && !opticalQualityDropout && chosenRR.count >= 120)
                    ? estimateRsaRespiratoryRateRpm(rrMs: chosenRR)
                    : nil
                let computedFreq: FrequencyDomainHrvResult? = (!opticalQualityDropout && rrAudit?.verdict.isTrustworthy == true && (rrAudit?.rrMs.count ?? 0) >= 20)
                    ? WhoopPhysiologyEngine.computeLombScargleHrv(timesSec: rrAudit!.timesSec, rrMs: rrAudit!.rrMs)
                    : nil
                let computedBaevskySi: Double? = (!opticalQualityDropout && rrAudit?.verdict.isTrustworthy == true && (rrAudit?.rrMs.count ?? 0) >= 20)
                    ? WhoopPhysiologyEngine.computeBaevskyStressIndex(cleanRrMs: rrAudit!.rrMs)
                    : nil
                let computedDynAccelG: Double? = gravEntry.flatMap { g in
                    g.dynCount > 0 ? ((g.dynSum / Double(g.dynCount)) * 1000.0).rounded() / 1000.0 : nil
                }

                let inferredHrFromRR: Double? = {
                    guard !chosenRR.isEmpty else { return nil }
                    let meanRR = chosenRR.reduce(0.0, +) / Double(chosenRR.count)
                    guard meanRR >= 300.0 && meanRR <= 2000.0 else { return nil }
                    return 60_000.0 / meanRR
                }()

                let incomingHist: [Int: Int]? = {
                    guard let h = hrAcc, h.count >= 2 else { return nil }
                    // Keep compact 5-bpm histogram for active bins (>= 90 bpm) or full historical chunks
                    guard h.maxV >= 90.0 || (isHistoricalOffload && h.count >= 5) else { return nil }
                    return capHistogramSeconds(h.hist5BpmSec, maxTotalSeconds: 300)
                }()
                let incomingMinutes: [Int: Double]? = {
                    guard let h = hrAcc, h.maxV >= 95.0, !h.minuteSums.isEmpty else { return nil }
                    var map: [Int: Double] = [:]
                    for (off, slot) in h.minuteSums where slot.count > 0 {
                        map[off] = AppleHealthExportImporter.round1(slot.sum / Double(slot.count))
                    }
                    return map.isEmpty ? nil : map
                }()

                let binEpoch: Int64 = [
                    hrAcc?.binEpoch, rrEntry?.binEpoch, gravEntry?.binEpoch, tempEntry?.binEpoch,
                    stepEntry?.binEpoch, offWristEntry?.binEpoch, sigQualEntry?.binEpoch,
                    v18QualEntry?.binEpoch, ambLightEntry?.binEpoch, bandAsleepEntry?.binEpoch,
                    actClassEntry?.binEpoch
                ].compactMap { $0 }.first ?? nowEpoch

                var bin: WhoopBleFiveMinBin
                if var existing = dayCache.binsByMinute[mod] {
                    let existingAuth = existing.isHistoricalAuthoritative ?? false

                    // Never let sparse live BLE ticks overwrite or dilute authoritative historical offload bins!
                    if !isHistoricalOffload && existingAuth {
                        bin = existing
                    } else if isHistoricalOffload && !existingAuth {
                        // Historical offload cleanly supersedes prior live-only ticks for this 5-min bin!
                        // Never stamp `isHistoricalAuthoritative = true` on an inherited live RMSSD if this
                        // chunk-boundary sliver carried < 10 historical beats (`computedRmssd == nil`).
                        let hasIncomingHr = (hrAcc != nil && (hrAcc?.count ?? 0) > 0)
                        let avgHr = hrAcc.map { $0.sum / Double($0.count) } ?? inferredHrFromRR ?? existing.avgHrBpm
                        let minHr = hasIncomingHr ? (hrAcc?.minV ?? avgHr) : existing.minHrBpm
                        let maxHr = hasIncomingHr ? (hrAcc?.maxV ?? avgHr) : existing.maxHrBpm
                        let tempMed = tempEntry.flatMap { e -> Int? in
                            guard !e.raws.isEmpty else { return nil }
                            let s = e.raws.sorted()
                            return s[s.count / 2]
                        }
                        let historicalResolvedRmssd = (computedRmssd != nil) || isOverCountRejected
                        // Only lock out future live HR ticks when this historical bin actually carries HR or resolved RR
                        let markAuthoritative = hasIncomingHr || historicalResolvedRmssd
                        bin = WhoopBleFiveMinBin(
                            minuteOfDay: mod,
                            epochSec: binEpoch,
                            avgHrBpm: AppleHealthExportImporter.round1(avgHr),
                            minHrBpm: AppleHealthExportImporter.round1(minHr),
                            maxHrBpm: AppleHealthExportImporter.round1(maxHr),
                            hrSampleCount: hasIncomingHr ? (hrAcc?.count ?? 0) : existing.hrSampleCount,
                            rmssdMs: isOverCountRejected ? nil : (computedRmssd.map(AppleHealthExportImporter.round1) ?? existing.rmssdMs),
                            rrBeatCount: isOverCountRejected ? 0 : (computedRmssd != nil ? chosenRR.count : existing.rrBeatCount),
                            rsaRespRpm: computedRsa ?? existing.rsaRespRpm,
                            motionDeltaG: gravEntry.flatMap { $0.count > 0 ? (($0.sum / Double($0.count)) * 1000.0).rounded() / 1000.0 : nil } ?? existing.motionDeltaG,
                            stepDelta: stepEntry?.delta ?? existing.stepDelta,
                            skinTempRawMedian: tempMed ?? existing.skinTempRawMedian,
                            hrSumBpm: hasIncomingHr ? hrAcc?.sum : existing.hrSumBpm,
                            isHistoricalAuthoritative: markAuthoritative,
                            hrBpm5HistogramSec: incomingHist ?? existing.hrBpm5HistogramSec,
                            minuteHrValues: incomingMinutes ?? existing.minuteHrValues,
                            hfPowerMs2: computedFreq?.hfMs2 ?? existing.hfPowerMs2,
                            lfHfRatio: computedFreq?.lfHfRatio ?? existing.lfHfRatio,
                            baevskySi: computedBaevskySi ?? existing.baevskySi,
                            dynAccelG: computedDynAccelG ?? existing.dynAccelG,
                            rrOverCountRejected: isOverCountRejected ? true : (computedRmssd != nil ? nil : existing.rrOverCountRejected),
                            rrSpanStartSec: isOverCountRejected ? nil : (incomingRrSpanStart ?? existing.rrSpanStartSec),
                            rrSpanEndSec: isOverCountRejected ? nil : (incomingRrSpanEnd ?? existing.rrSpanEndSec),
                            offWristSec: incomingOffWristSec ?? existing.offWristSec,
                            meanSignalQuality: incomingMeanSigQual ?? existing.meanSignalQuality,
                            ambientLightMedian: incomingAmbMedian ?? existing.ambientLightMedian,
                            ambientLightMax: incomingAmbMax ?? existing.ambientLightMax,
                            bandAsleepSec: incomingBandAsleepSec ?? existing.bandAsleepSec,
                            dominantActivityClass: incomingDominantActClass ?? existing.dominantActivityClass
                        )
                    } else {
                        // Same-authority merge (e.g. chunk-boundary split across two historical chunks OR two live packets!)
                        if let h = hrAcc, h.count > 0 {
                            let incomingAvg = h.sum / Double(h.count)
                            let isExactReplayOverlap: Bool = {
                                guard isHistoricalOffload && existingAuth else { return false }
                                // Same sample count & nearly identical stats -> idempotent re-offload of same chunk
                                if existing.hrSampleCount == h.count
                                    && abs(existing.avgHrBpm - incomingAvg) <= 0.3
                                    && abs(existing.minHrBpm - h.minV) <= 1.0
                                    && abs(existing.maxHrBpm - h.maxV) <= 1.0 {
                                    return true
                                }
                                // If RR span overlaps > 50% of the incoming window, this is a re-offload overlap, not a disjoint split
                                if let oldS = existing.rrSpanStartSec, let oldE = existing.rrSpanEndSec,
                                   let newS = incomingRrSpanStart, let newE = incomingRrSpanEnd {
                                    let overlap = max(0, min(oldE, newE) - max(oldS, newS))
                                    let newDur = max(1, newE - newS)
                                    if overlap * 2 >= newDur { return true }
                                }
                                return false
                            }()
                            let combinedCount = existing.hrSampleCount + h.count
                            if !isExactReplayOverlap && combinedCount <= 320 {
                                // True chunk-boundary split: additively combine exact weighted sums, histograms & 1-min slots!
                                let prevSum = existing.hrSumBpm ?? (existing.avgHrBpm * Double(existing.hrSampleCount))
                                let newSum = prevSum + h.sum
                                existing.hrSumBpm = newSum
                                existing.hrSampleCount = combinedCount
                                existing.avgHrBpm = AppleHealthExportImporter.round1(newSum / Double(combinedCount))
                                existing.minHrBpm = AppleHealthExportImporter.round1(existing.minHrBpm > 0 ? min(existing.minHrBpm, h.minV) : h.minV)
                                existing.maxHrBpm = AppleHealthExportImporter.round1(max(existing.maxHrBpm, h.maxV))
                                if let incH = incomingHist {
                                    var mergedH = existing.hrBpm5HistogramSec ?? [:]
                                    for (k, v) in incH { mergedH[k, default: 0] += v }
                                    existing.hrBpm5HistogramSec = capHistogramSeconds(mergedH, maxTotalSeconds: 300)
                                }
                                if let incM = incomingMinutes {
                                    var mergedM = existing.minuteHrValues ?? [:]
                                    for (off, val) in incM {
                                        if let oldV = mergedM[off] {
                                            mergedM[off] = AppleHealthExportImporter.round1((oldV + val) / 2.0)
                                        } else {
                                            mergedM[off] = val
                                        }
                                    }
                                    existing.minuteHrValues = mergedM
                                }
                            } else if h.count > existing.hrSampleCount {
                                // Idempotent re-offload overlap: keep strictly denser complete bin without doubling counts!
                                existing.hrSumBpm = h.sum
                                existing.hrSampleCount = h.count
                                existing.avgHrBpm = AppleHealthExportImporter.round1(incomingAvg)
                                existing.minHrBpm = AppleHealthExportImporter.round1(min(existing.minHrBpm, h.minV))
                                existing.maxHrBpm = AppleHealthExportImporter.round1(max(existing.maxHrBpm, h.maxV))
                                if let incH = incomingHist { existing.hrBpm5HistogramSec = incH }
                                if let incM = incomingMinutes { existing.minuteHrValues = incM }
                            }
                        } else if existing.hrSampleCount == 0, let hrRR = inferredHrFromRR {
                            existing.avgHrBpm = AppleHealthExportImporter.round1(hrRR)
                            existing.minHrBpm = AppleHealthExportImporter.round1(hrRR)
                            existing.maxHrBpm = AppleHealthExportImporter.round1(hrRR)
                        }

                        // Idempotent span-aware RMS combine for chunk-split RR intervals:
                        // - Disjoint spans: combine full beat counts.
                        // - Small partial boundary overlap (<= 25s overlap with >= 20s new coverage): merge only the novel fraction!
                        // - Large overlap / identical replay: 100% idempotent (replace only when strictly denser).
                        if let rmssd = computedRmssd {
                            enum RrSpanMergeMode {
                                case disjoint
                                case partialOverlap(novelBeats: Int)
                                case fullOverlap
                            }
                            let mergeMode: RrSpanMergeMode = {
                                guard let oldS = existing.rrSpanStartSec, let oldE = existing.rrSpanEndSec,
                                      let newS = incomingRrSpanStart, let newE = incomingRrSpanEnd else {
                                    // Legacy bin without span bounds: only combine complementary short halves
                                    return (existing.rrBeatCount > 0 && (existing.rrBeatCount + chosenRR.count) <= 360)
                                        ? .disjoint
                                        : .fullOverlap
                                }
                                if newS > oldE || newE < oldS {
                                    return .disjoint
                                }
                                let overlapStart = max(oldS, newS)
                                let overlapEnd = min(oldE, newE)
                                let overlapSec = max(0, overlapEnd - overlapStart + 1)
                                let newSpanSec = max(1, newE - newS + 1)
                                let novelSec = max(0, newSpanSec - overlapSec)
                                if overlapSec <= 25 && novelSec >= 20 {
                                    let novelFrac = Double(novelSec) / Double(newSpanSec)
                                    let novelBeats = max(1, Int((Double(chosenRR.count) * novelFrac).rounded()))
                                    return .partialOverlap(novelBeats: novelBeats)
                                }
                                return .fullOverlap
                            }()

                            switch mergeMode {
                            case .disjoint where existing.rmssdMs != nil && existing.rrBeatCount > 0 && existing.rrBeatCount + chosenRR.count <= 480:
                                let oldRmssd = existing.rmssdMs!
                                let w1 = Double(existing.rrBeatCount)
                                let w2 = Double(chosenRR.count)
                                let combinedRms = sqrt((w1 * oldRmssd * oldRmssd + w2 * rmssd * rmssd) / (w1 + w2))
                                existing.rmssdMs = AppleHealthExportImporter.round1(combinedRms)
                                existing.rrBeatCount += chosenRR.count
                                if let newS = incomingRrSpanStart, let newE = incomingRrSpanEnd {
                                    existing.rrSpanStartSec = existing.rrSpanStartSec.map { min($0, newS) } ?? newS
                                    existing.rrSpanEndSec = existing.rrSpanEndSec.map { max($0, newE) } ?? newE
                                }
                            case .partialOverlap(let novelBeats) where existing.rmssdMs != nil && existing.rrBeatCount > 0 && existing.rrBeatCount + novelBeats <= 480:
                                let oldRmssd = existing.rmssdMs!
                                let w1 = Double(existing.rrBeatCount)
                                let w2 = Double(novelBeats)
                                let combinedRms = sqrt((w1 * oldRmssd * oldRmssd + w2 * rmssd * rmssd) / (w1 + w2))
                                existing.rmssdMs = AppleHealthExportImporter.round1(combinedRms)
                                existing.rrBeatCount += novelBeats
                                if let newS = incomingRrSpanStart, let newE = incomingRrSpanEnd {
                                    existing.rrSpanStartSec = existing.rrSpanStartSec.map { min($0, newS) } ?? newS
                                    existing.rrSpanEndSec = existing.rrSpanEndSec.map { max($0, newE) } ?? newE
                                }
                            default:
                                if chosenRR.count > existing.rrBeatCount || existing.rmssdMs == nil {
                                    // Overlapping re-offload: only replace when strictly denser clean beats arrive (100% idempotent on equal replays!)
                                    existing.rmssdMs = AppleHealthExportImporter.round1(rmssd)
                                    existing.rrBeatCount = chosenRR.count
                                    existing.rrSpanStartSec = incomingRrSpanStart ?? existing.rrSpanStartSec
                                    existing.rrSpanEndSec = incomingRrSpanEnd ?? existing.rrSpanEndSec
                                }
                            }
                        }

                        if let rsa = computedRsa, existing.rsaRespRpm == nil || chosenRR.count >= existing.rrBeatCount {
                            existing.rsaRespRpm = rsa
                        }
                        if let freq = computedFreq {
                            existing.hfPowerMs2 = freq.hfMs2
                            if let r = freq.lfHfRatio { existing.lfHfRatio = r }
                        }
                        if let si = computedBaevskySi { existing.baevskySi = si }
                        if let da = computedDynAccelG { existing.dynAccelG = da }
                        if isOverCountRejected {
                            existing.rrOverCountRejected = true
                        }
                        if let g = gravEntry, g.count > 0 {
                            let newM = ((g.sum / Double(g.count)) * 1000.0).rounded() / 1000.0
                            if let oldM = existing.motionDeltaG {
                                existing.motionDeltaG = (((oldM + newM) / 2.0) * 1000.0).rounded() / 1000.0
                            } else {
                                existing.motionDeltaG = newM
                            }
                        }
                        if let t = tempEntry, !t.raws.isEmpty {
                            let sortedR = t.raws.sorted()
                            existing.skinTempRawMedian = sortedR[sortedR.count / 2]
                        }
                        if let st = stepEntry, st.delta > 0 {
                            existing.stepDelta = max(existing.stepDelta ?? 0, st.delta)
                        }
                        if let ow = incomingOffWristSec {
                            existing.offWristSec = min(300, max(existing.offWristSec ?? 0, ow))
                        }
                        if let sq = incomingMeanSigQual, let sqEntry = sigQualEntry, sqEntry.count > 0 {
                            if let oldSq = existing.meanSignalQuality {
                                let oldW = max(existing.hrSampleCount, 1)
                                let newW = max(sqEntry.count, 1)
                                existing.meanSignalQuality = Int(((Double(oldSq * oldW) + Double(sq * newW)) / Double(oldW + newW)).rounded())
                            } else {
                                existing.meanSignalQuality = sq
                            }
                        }
                        if let am = incomingAmbMedian {
                            existing.ambientLightMedian = existing.ambientLightMedian.map { ($0 + am) / 2 } ?? am
                        }
                        if let ax = incomingAmbMax {
                            existing.ambientLightMax = max(existing.ambientLightMax ?? 0, ax)
                        }
                        if let ba = incomingBandAsleepSec {
                            existing.bandAsleepSec = min(300, max(existing.bandAsleepSec ?? 0, ba))
                        }
                        if let ac = incomingDominantActClass {
                            existing.dominantActivityClass = ac
                        }
                        if opticalQualityDropout {
                            let existingWasTrustedClean = existing.rmssdMs != nil
                                && existing.rrBeatCount >= 10
                                && (existing.meanSignalQuality ?? 100) > 50
                            if !existingWasTrustedClean {
                                existing.rmssdMs = nil
                                existing.rrBeatCount = 0
                            }
                        }
                        if isHistoricalOffload { existing.isHistoricalAuthoritative = true }
                        bin = existing
                    }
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
                        rrBeatCount: computedRmssd != nil ? chosenRR.count : 0,
                        rsaRespRpm: computedRsa,
                        motionDeltaG: gravEntry.flatMap { $0.count > 0 ? (($0.sum / Double($0.count)) * 1000.0).rounded() / 1000.0 : nil },
                        stepDelta: stepEntry?.delta,
                        skinTempRawMedian: tempMed,
                        hrSumBpm: hrAcc?.sum,
                        isHistoricalAuthoritative: isHistoricalOffload,
                        hrBpm5HistogramSec: incomingHist,
                        minuteHrValues: incomingMinutes,
                        hfPowerMs2: computedFreq?.hfMs2,
                        lfHfRatio: computedFreq?.lfHfRatio,
                        baevskySi: computedBaevskySi,
                        dynAccelG: computedDynAccelG,
                        rrOverCountRejected: isOverCountRejected ? true : nil,
                        rrSpanStartSec: incomingRrSpanStart,
                        rrSpanEndSec: incomingRrSpanEnd,
                        offWristSec: incomingOffWristSec,
                        meanSignalQuality: incomingMeanSigQual,
                        ambientLightMedian: incomingAmbMedian,
                        ambientLightMax: incomingAmbMax,
                        bandAsleepSec: incomingBandAsleepSec,
                        dominantActivityClass: incomingDominantActClass
                    )
                }

                // Store bin if it carries real HR, RR, gravity, temperature, or off-wrist wear state
                if bin.avgHrBpm >= 28.0 || bin.rmssdMs != nil || bin.motionDeltaG != nil || bin.skinTempRawMedian != nil || bin.offWristSec != nil {
                    dayCache.binsByMinute[mod] = bin
                }
            }

            if let incEpochs = nocturnalEpochsByIso[iso], !incEpochs.isEmpty {
                dayCache.sleepEpochs30s = WhoopSleepStagerV2.mergeEpochs30s(
                    existing: dayCache.sleepEpochs30s,
                    incoming: incEpochs
                )
            }

            if !dayCache.binsByMinute.isEmpty || !(dayCache.sleepEpochs30s?.isEmpty ?? true) {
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

    /// Rolling retention cap for raw 5-min WHOOP BLE cache (`keepDays = 90` default).
    /// Removes raw bins older than `keepDays` while leaving fused daily summaries in `realHistory` intact forever.
    @discardableResult
    static func pruneOldCache(
        _ cache: inout [String: WhoopBleDailySensorCache],
        keepDays: Int = 90,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        guard keepDays >= 7,
              let cutoffDate = calendar.date(byAdding: .day, value: -keepDays, to: calendar.startOfDay(for: referenceDate)) else {
            return 0
        }
        let cutoffIso = AppFormatters.isoDayString(from: cutoffDate, calendar: calendar)
        let staleKeys = cache.keys.filter { $0 < cutoffIso }
        for k in staleKeys {
            cache.removeValue(forKey: k)
        }
        // Compact storage: drop 30-second high-res nocturnal epochs older than 21 days while preserving 90d of 5-min bins
        if let hrCutoffDate = calendar.date(byAdding: .day, value: -min(keepDays, 21), to: calendar.startOfDay(for: referenceDate)) {
            let hrCutoffIso = AppFormatters.isoDayString(from: hrCutoffDate, calendar: calendar)
            for k in cache.keys where k < hrCutoffIso {
                if cache[k]?.sleepEpochs30s != nil {
                    cache[k]?.sleepEpochs30s = nil
                }
            }
        }
        return staleKeys.count
    }

    // MARK: - 2. RSA Respiratory Rate Derivation from Beat-to-Beat R-R Tachogram

    /// Derives respiratory rate (breaths/min) via Respiratory Sinus Arrhythmia (RSA) spectral peak
    /// in the physiological 0.13–0.42 Hz (7.8–25.2 rpm) band from continuous beat-to-beat R-R intervals.
    /// Returns `nil` when signal-to-noise ratio is below 3.0 or beat coverage is insufficient (zero fabrication).
    static func estimateRsaRespiratoryRateRpm(rrMs: [Double]) -> Double? {
        let valid = rrMs.filter { (350.0...1800.0).contains($0) }
        guard valid.count >= 120 else { return nil }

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

        let snr = peakEntry.power / medianPow
        guard snr >= 3.0, peakEntry.freq > fMin + 0.006, peakEntry.freq < fMax - 0.006 else {
            return nil
        }
        let rpm = peakEntry.freq * 60.0
        guard (8.5...24.5).contains(rpm) else { return nil }
        return AppleHealthExportImporter.round1(rpm)
    }

    // MARK: - 3. Per-Device WHOOP 4.0 Skin Temperature Calibration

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

    /// Gathers padded 30-second nocturnal epochs (`[startEp - 330, endEp + 390]`) across previous evening and wake morning
    /// so `WhoopSleepStagerV2`'s 11-minute HR-flatness window has full edge coverage.
    static func overnightSleepEpochs30s(
        forWakeDateIso dateIso: String,
        cache: [String: WhoopBleDailySensorCache],
        startEp: Int64,
        endEp: Int64,
        calendar: Calendar = .current
    ) -> [WhoopBleSleepEpoch30s] {
        let lo = startEp - 330
        let hi = endEp + 390
        var epochs: [WhoopBleSleepEpoch30s] = []
        if let dt = AppFormatters.parseIsoDay(dateIso, calendar: calendar),
           let prevDt = calendar.date(byAdding: .day, value: -1, to: dt) {
            let prevIso = AppFormatters.isoDayString(from: prevDt, calendar: calendar)
            if let prevEps = cache[prevIso]?.sleepEpochs30s {
                epochs.append(contentsOf: prevEps.filter { $0.epochSec >= lo && $0.epochSec <= hi })
            }
        }
        if let todayEps = cache[dateIso]?.sleepEpochs30s {
            epochs.append(contentsOf: todayEps.filter { $0.epochSec >= lo && $0.epochSec <= hi })
        }
        return epochs.sorted { $0.epochSec < $1.epochSec }
    }

    // MARK: - 5. Standalone WHOOP 4.0 Sleep & Daytime Nap Detection (Watch-Off Fallback)

    /// Detects consolidated nocturnal sleep from WHOOP 4.0 continuous 5-min HR + gravity stillness
    /// strictly when Apple Watch has NO primary sleep recorded for that night (`>= 120 min`).
    /// Computes honest `continuityPct` and `hrDipPct` (using daytime HR reference when available).
    /// Enforces strict midnight-crossing, physiological HR, Watch-activity contradiction, and today wake-completion
    /// gates so evening couch/desk sitting (e.g. 20:00–00:04) NEVER creates phantom Sleep or Recovery!
    static func detectStandaloneWhoopSleep(
        wakeDateIso: String,
        cache: [String: WhoopBleDailySensorCache],
        restingHrHint: Double,
        daytimeHrRef: Double? = nil,
        calendar: Calendar = .current,
        nowEpoch: Double? = nil,
        watchStepBuckets5m: [Int: Int] = [:],
        watchActiveKcalBuckets5m: [Int: Double] = [:],
        whoopPlacement: WhoopEffectivePlacement = .wrist
    ) -> StandaloneWhoopSleepResult? {
        let nightBins = overnightBins(forWakeDateIso: wakeDateIso, cache: cache, calendar: calendar)
            .filter { $0.avgHrBpm >= 28.0 && $0.avgHrBpm <= 160.0 }
        guard nightBins.count >= 24 else { return nil }
        guard let wakeDate = AppFormatters.parseIsoDay(wakeDateIso, calendar: calendar) else { return nil }
        let dayStartEp = Int64(calendar.startOfDay(for: wakeDate).timeIntervalSince1970)
        let isEvaluatingToday: Bool = {
            guard let nowEp = nowEpoch else { return false }
            return AppFormatters.isoDayString(from: Date(timeIntervalSince1970: nowEp), calendar: calendar) == wakeDateIso
        }()

        // Anchor nocturnal HR floor (`q25Hr`) strictly on the nocturnal core (22:00–07:30) so daytime awake bins
        // arriving between 08:00 and 13:00 NEVER drift `sleepHrThreshold`, sleep end time, or Viterbi stages!
        let coreNightBins = nightBins.filter { $0.minuteOfDay >= 22 * 60 || $0.minuteOfDay <= 7 * 60 + 30 }
        let thresholdPool = coreNightBins.count >= 18 ? coreNightBins : nightBins
        let sortedHrs = thresholdPool.map(\.avgHrBpm).sorted()
        let q25Hr = sortedHrs[max(sortedHrs.count / 4, 0)]
        let hrFloor = min(max(restingHrHint, 38.0), 85.0)
        // Tightened ceiling (max +11.5 bpm over resting HR, down from +16 bpm) so calm awake couch/desk HR never passes!
        let sleepHrThreshold = min(max(hrFloor * 1.12, q25Hr + 6.0), hrFloor + 11.5)
        let hasMotionSignal = nightBins.contains { $0.motionDeltaG != nil }

        func isWatchActiveAwakeOnWakeDay(_ bin: WhoopBleFiveMinBin) -> Bool {
            guard bin.epochSec >= dayStartEp else { return false }
            let bIdx = min(max(bin.minuteOfDay / 5, 0), 287)
            if (watchStepBuckets5m[bIdx] ?? 0) > 0 { return true }
            if (watchActiveKcalBuckets5m[bIdx] ?? 0) >= 1.5 { return true }
            return false
        }

        func isAsleepCandidate(_ bin: WhoopBleFiveMinBin) -> Bool {
            guard (bin.offWristSec ?? 0) < 120 else { return false }
            guard !isWatchActiveAwakeOnWakeDay(bin) else { return false }
            guard bin.avgHrBpm <= sleepHrThreshold else { return false }
            if hasMotionSignal, let m = bin.motionDeltaG {
                return m <= whoopPlacement.sleepStillnessMotionThresholdG
            }
            return true
        }

        func isClearMorningAwake(_ bin: WhoopBleFiveMinBin) -> Bool {
            if bin.avgHrBpm > sleepHrThreshold + 7.5 { return true }
            if hasMotionSignal, let m = bin.motionDeltaG, m > 0.035 { return true }
            return false
        }

        var runs: [(startIdx: Int, endIdx: Int, asleepCount: Int)] = []
        var curStart: Int? = nil
        var curLastAsleep: Int = 0
        var curAsleepCount: Int = 0
        var consecutiveMorningAwakeBins = 0

        for i in 0..<nightBins.count {
            let b = nightBins[i]
            let isMorningHours = (b.minuteOfDay >= 6 * 60 && b.minuteOfDay <= 13 * 60)
            if isAsleepCandidate(b) {
                consecutiveMorningAwakeBins = 0
                if curStart != nil {
                    let gapSec = b.epochSec - nightBins[curLastAsleep].epochSec
                    // Tighter wake-gap bridge (20 min vs 55 min) after 06:00 once primary sleep (>= 120 min) is established
                    // so calm morning desk-sitting never stitches onto the ended overnight sleep!
                    let maxBridgeSec: Int64 = (isMorningHours && curAsleepCount >= 24) ? 20 * 60 : 55 * 60
                    if gapSec <= maxBridgeSec {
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
            } else if curStart != nil && curAsleepCount >= 24 && isMorningHours {
                if isClearMorningAwake(b) {
                    consecutiveMorningAwakeBins += 1
                    // >= 30 consecutive minutes of unmistakable post-06:00 wakefulness terminates the overnight scan cleanly
                    if consecutiveMorningAwakeBins >= 6 {
                        runs.append((curStart!, curLastAsleep, curAsleepCount))
                        curStart = nil
                        curAsleepCount = 0
                        break
                    }
                } else {
                    consecutiveMorningAwakeBins = 0
                }
            }
        }
        if let s = curStart {
            runs.append((s, curLastAsleep, curAsleepCount))
        }

        guard let best = runs.max(by: { $0.asleepCount < $1.asleepCount }) else { return nil }
        let startEp = nightBins[best.startIdx].epochSec
        let endEp = nightBins[best.endIdx].epochSec + 300
        let inBedMin = max(Int(((endEp - startEp) / 60)), 0)
        let asleepMin = best.asleepCount * 5
        guard asleepMin >= RealBiometricDaySummary.minimumPrimarySleepMinutes, inBedMin >= asleepMin else {
            return nil
        }
        // Must genuinely extend into the wake date's night (>= 01:30 AM) — NEVER attribute an evening-only block
        // ending before midnight (e.g. sitting quietly 19:30–23:50 on the previous evening) as today's sleep!
        guard endEp >= dayStartEp + 90 * 60 else { return nil }

        let coverageRatio = Double(best.asleepCount * 5) / Double(max(inBedMin, 1))
        guard coverageRatio >= 0.60 else { return nil }

        let sliceBins = Array(nightBins[best.startIdx...best.endIdx])
        let asleepSlice = sliceBins.filter { isAsleepCandidate($0) }
        let asleepMeanHrCheck: Double = {
            let src = asleepSlice.isEmpty ? sliceBins : asleepSlice
            return src.map(\.avgHrBpm).reduce(0.0, +) / Double(max(src.count, 1))
        }()
        // Genuine sleeping HR must actually approach resting HR (not awake sofa HR 10–15 bpm above RHR!)
        let maxPlausibleAsleepMeanHr = hasMotionSignal ? (hrFloor + 8.5) : (hrFloor + 7.0)
        guard asleepMeanHrCheck <= maxPlausibleAsleepMeanHr else { return nil }
        if !hasMotionSignal, let dayHr = daytimeHrRef, dayHr > 45.0 {
            let rawDipPct = (dayHr - asleepMeanHrCheck) / dayHr * 100.0
            guard rawDipPct >= 6.0 else { return nil }
        }

        // Strict TODAY wake-completion gate: never emit premature Sleep/Recovery while awake past midnight (00:00–03:30)
        // or while a candidate "sleep" has not genuinely ended with sustained wakefulness!
        if isEvaluatingToday, let nowEp = nowEpoch {
            // Require >= 20 min elapsed after candidate endEp so live midnight sitting is never marked as finished sleep
            guard nowEp >= Double(endEp) + 20.0 * 60.0 else { return nil }
            // Before 03:30 AM, require a full >= 4h session AND >= 30 min post-wake elapsed
            if endEp < dayStartEp + 3 * 3600 + 30 * 60 {
                guard asleepMin >= 240, nowEp >= Double(endEp) + 30.0 * 60.0 else { return nil }
            }
            // Before 05:00 AM, also confirm real post-sleep wakefulness (elevated HR / motion or >= 45 min elapsed)
            if endEp < dayStartEp + 5 * 3600 {
                let postAwakeBins = nightBins.filter { b in
                    b.epochSec >= endEp && (b.avgHrBpm > sleepHrThreshold + 5.0 || (hasMotionSignal && (b.motionDeltaG ?? 0) > 0.032))
                }
                guard postAwakeBins.count >= 2 || nowEp >= Double(endEp) + 45.0 * 60.0 else { return nil }
            }
        }

        // PSG-calibrated 4-stage classification (`WhoopSleepStagerV2`):
        // - Path A: exact 30-second epochs (11-min HR-flatness gate, night-relative jerk floor, 4 Hz RSA DFT,
        //   forbidden `awake -> deep/rem` transitions, 2-pass 60-min onset-anchored REM guard) when >= 60% covered.
        // - Path B: PSG-calibrated 5-minute fallback for legacy caches without 30s epochs.
        let padded30s = overnightSleepEpochs30s(
            forWakeDateIso: wakeDateIso,
            cache: cache,
            startEp: startEp,
            endEp: endEp,
            calendar: calendar
        )
        let inWindow30sCount = padded30s.filter { $0.epochSec >= startEp && $0.epochSec < endEp }.count
        let expected30sCount = max(Int((endEp - startEp) / 30), 1)
        let staged: WhoopSleepStagerV2.StagedSleepOutput
        if inWindow30sCount >= 144,
           Double(inWindow30sCount) / Double(expected30sCount) >= 0.60,
           let highRes = WhoopSleepStagerV2.stageHighRes30s(
               paddedEpochs: padded30s,
               startEp: startEp,
               endEp: endEp,
               wakeDateIso: wakeDateIso
           ) {
            staged = highRes
        } else {
            staged = WhoopSleepStagerV2.stageFiveMinFallback(
                sliceBins: sliceBins,
                isAsleep: { isAsleepCandidate($0) },
                startEp: startEp,
                endEp: endEp,
                wakeDateIso: wakeDateIso
            )
        }

        let stages = staged.stages
        let deepMin = staged.deepMinutes
        let remMin = staged.remMinutes
        let coreMin = staged.coreMinutes
        let stagedAsleepSum = deepMin + remMin + coreMin
        let finalAsleepMin = stagedAsleepSum >= RealBiometricDaySummary.minimumPrimarySleepMinutes ? stagedAsleepSum : asleepMin
        let finalAwakeMin = max(inBedMin - finalAsleepMin, 0)
        let effPct = min(100, max(1, Int((Double(finalAsleepMin) / Double(max(inBedMin, 1)) * 100.0).rounded())))

        let continuity = WhoopPhysiologyEngine.computeSleepContinuity(
            stages: stages,
            awakeMinutes: finalAwakeMin
        )
        let continuityPct = continuity.continuityPct

        let asleepMeanHr: Double = {
            let src = asleepSlice.isEmpty ? sliceBins : asleepSlice
            return src.map(\.avgHrBpm).reduce(0.0, +) / Double(max(src.count, 1))
        }()

        // Resolve daytime HR reference for honest HR Dip % (prefer passed 7d daytime median, else same-day awake WHOOP bins)
        let resolvedDayHr: Double? = {
            if let ref = daytimeHrRef, ref > 35.0 { return ref }
            guard let dayBins = cache[wakeDateIso]?.sortedBins else { return nil }
            let awakeHrs = dayBins
                .filter { $0.epochSec > endEp + 1800 && $0.avgHrBpm >= 42.0 && $0.avgHrBpm <= 125.0 }
                .map(\.avgHrBpm)
            guard awakeHrs.count >= 6 else { return nil }
            return WhoopPhysiologyEngine.robustMedian(awakeHrs)
        }()
        let hrDipPct: Double? = {
            guard let dayHr = resolvedDayHr, dayHr > 35.0, asleepMeanHr > 25.0 else { return nil }
            return AppleHealthExportImporter.round1(max(-10.0, min(40.0, (dayHr - asleepMeanHr) / dayHr * 100.0)))
        }()

        let sleepHrPts = sliceBins.map {
            TimedBiometricPoint(minuteOfDay: $0.minuteOfDay, value: AppleHealthExportImporter.round1($0.avgHrBpm), epochSec: $0.epochSec)
        }
        let sleepHrvPts = sliceBins.compactMap { b -> TimedBiometricPoint? in
            guard let rm = b.rmssdMs else { return nil }
            return TimedBiometricPoint(minuteOfDay: b.minuteOfDay, value: AppleHealthExportImporter.round1(rm), epochSec: b.epochSec)
        }
        let slopeRes = WhoopPhysiologyEngine.computeNocturnalRecoverySlope(
            hrSamples: sleepHrPts,
            sleepStartEpoch: startEp,
            sleepEndEpoch: endEp,
            calendar: calendar
        )
        let hasEstimatedStages = (deepMin > 0 || remMin > 0)

        return StandaloneWhoopSleepResult(
            startEpochSec: startEp,
            endEpochSec: endEp,
            asleepMinutes: finalAsleepMin,
            inBedMinutes: inBedMin,
            awakeMinutes: finalAwakeMin,
            efficiencyPct: effPct,
            continuityPct: continuityPct,
            hrDipPct: hrDipPct,
            stages: stages,
            sleepHrSamples: sleepHrPts,
            sleepHrvSamples: sleepHrvPts,
            deepMinutes: hasEstimatedStages ? deepMin : nil,
            remMinutes: hasEstimatedStages ? remMin : nil,
            coreMinutes: coreMin > 0 ? coreMin : finalAsleepMin,
            recoverySlopeBpmPerHour: slopeRes?.slopeBpmPerHour,
            nadirMinuteOfDay: slopeRes?.nadirMinuteOfDay
        )
    }

    /// Detects consolidated daytime naps (20–120 min between 11:00 and 20:00) from WHOOP 4.0
    /// strictly requiring BOTH low resting HR AND verified wrist stillness (`motionDeltaG <= 0.022`)
    /// so sitting calmly at a desk without accelerometer stillness never creates false naps.
    static func detectStandaloneWhoopNaps(
        dateIso: String,
        bins: [WhoopBleFiveMinBin],
        primarySleepSpan: ClosedRange<Int64>?,
        workoutSpans: [ClosedRange<Int64>],
        restingHrHint: Double
    ) -> (totalMinutes: Int, spans: [SleepStageBlock])? {
        let napWindowStartMin = 11 * 60
        let napWindowEndMin = 20 * 60
        let hrCap = min(max(restingHrHint * 1.14, restingHrHint + 5.0), 82.0)

        let candidates = bins.filter { b in
            guard b.minuteOfDay >= napWindowStartMin && b.minuteOfDay <= napWindowEndMin else { return false }
            guard b.avgHrBpm >= 30.0 && b.avgHrBpm <= hrCap else { return false }
            guard let motion = b.motionDeltaG, motion <= 0.022 else { return false }
            if let sl = primarySleepSpan, (sl.lowerBound - 1800...sl.upperBound + 1800).contains(b.epochSec) {
                return false
            }
            if workoutSpans.contains(where: { $0.contains(b.epochSec) }) { return false }
            return true
        }
        guard candidates.count >= 4 else { return nil } // >= 20 min

        var runs: [[WhoopBleFiveMinBin]] = []
        var cur: [WhoopBleFiveMinBin] = []
        for b in candidates {
            if let last = cur.last, b.epochSec - last.epochSec <= 600 {
                cur.append(b)
            } else {
                if !cur.isEmpty { runs.append(cur) }
                cur = [b]
            }
        }
        if !cur.isEmpty { runs.append(cur) }

        var blocks: [SleepStageBlock] = []
        var totalMin = 0
        for run in runs {
            let durMin = run.count * 5
            guard (20...120).contains(durMin) else { continue }
            let sEp = run.first!.epochSec
            let eEp = run.last!.epochSec + 300
            blocks.append(SleepStageBlock(
                id: "wh4_nap_\(dateIso)_\(blocks.count)",
                stage: .core,
                startEpochSec: sEp,
                endEpochSec: eEp
            ))
            totalMin += durMin
        }
        guard totalMin >= 20, !blocks.isEmpty else { return nil }
        return (min(totalMin, 150), blocks)
    }

    // MARK: - 6. Workout Gap-Healing (Partial Watch Dropouts > 90s) & Standalone WHOOP Workouts

    /// Enriches an existing Apple Watch / manual workout using WHOOP 4.0 continuous telemetry:
    /// 1. Full rescue when Watch lacks HR samples (`< 3`), `avgHrBpm == 0`, or `hrZoneSeconds6 == nil`.
    /// 2. **Partial optical dropout gap-healing**: even when Watch has `>= 3` samples, detects interior
    ///    gaps `> 90 seconds` (wrist flexion / cold hands / barbell grip) and splices 1-min WHOOP HR
    ///    strictly inside those dropout gaps, recalculating exact Karvonen zones & strain while preserving
    ///    100% of Apple Watch GPS route, splits, distance, elevation, calories & logged sets!
    /// Ensures `minHrBpm`, `maxHrBpm`, and (when requested or out-of-bounds) `avgHrBpm` match `hrSamples` 1:1
    /// so the plotted workout HR curve and the summary header tiles NEVER contradict each other under dual fusion!
    static func reconcileWorkoutHrConsistency(
        _ w: inout EffortEventItem,
        recomputeAvgFromSamples: Bool
    ) {
        guard let rawSamples = w.hrSamples else { return }
        let valid = rawSamples
            .filter { (30.0...235.0).contains($0.value) }
            .sorted { ($0.epochSec ?? Int64($0.minuteOfDay * 60)) < ($1.epochSec ?? Int64($1.minuteOfDay * 60)) }
        guard valid.count >= 2,
              let minVal = valid.map(\.value).min(),
              let maxVal = valid.map(\.value).max() else {
            return
        }
        let sampleMin = Int(minVal.rounded())
        let sampleMax = Int(maxVal.rounded())
        w.minHrBpm = sampleMin
        w.maxHrBpm = sampleMax

        let outOfRange = w.avgHrBpm <= 0 || w.avgHrBpm < sampleMin || w.avgHrBpm > sampleMax
        if recomputeAvgFromSamples || outOfRange {
            var wSum = 0.0
            var dtSum = 0.0
            for idx in 0..<valid.count {
                let cur = valid[idx]
                let dt: Double = {
                    if idx + 1 < valid.count, let a = cur.epochSec, let b = valid[idx + 1].epochSec {
                        return min(max(Double(b - a), 1.0), 120.0)
                    }
                    return 30.0
                }()
                wSum += cur.value * dt
                dtSum += dt
            }
            let computedAvg = dtSum > 0
                ? Int((wSum / dtSum).rounded())
                : Int((valid.map(\.value).reduce(0.0, +) / Double(valid.count)).rounded())
            w.avgHrBpm = min(max(computedAvg, sampleMin), sampleMax)
        }
    }

    static func enrichWorkoutWithWhoop(
        workout: EffortEventItem,
        bins: [WhoopBleFiveMinBin],
        rhrRef: Double,
        maxHr: Double,
        profile: UserPhysiologyProfile
    ) -> EffortEventItem {
        guard !bins.isEmpty, let startEp = workout.startEpochSec else { return workout }
        let endEp = startEp + Int64(max(workout.totalDurationSec ?? (workout.durationMin * 60), 60))
        let matchedBins = bins.filter { $0.avgHrBpm >= 35.0 && $0.epochSec >= startEp - 180 && $0.epochSec <= endEp + 180 }
        guard !matchedBins.isEmpty else { return workout }

        // Preserve true 1 Hz bin peaks/troughs when WHOOP provides workout HR so maxHrBpm == max(hrSamples)!
        let whoop1mPoints = expandBinsToOneMinutePoints(matchedBins, preserveBinExtrema: true)
            .filter { pt in
                guard let ep = pt.epochSec else { return false }
                return ep >= startEp && ep <= endEp
            }

        var copy = workout
        // Helper: attach Bevel-style peak-anchored HRR (60s & 120s, independent of when workout ended!)
        // + Power TSS / Aerobic Decoupling!
        func attachPostWorkoutPrecisionMetrics(_ w: inout EffortEventItem) {
            let postBins = bins.filter { $0.avgHrBpm >= 35.0 && $0.epochSec >= endEp - 60 && $0.epochSec <= endEp + 300 }
            let post1m = expandBinsToOneMinutePoints(postBins, preserveBinExtrema: true)
                .filter { pt in
                    guard let ep = pt.epochSec else { return false }
                    return ep >= endEp && ep <= endEp + 240
                }
            let workoutPts = (w.hrSamples?.count ?? 0) >= 2 ? (w.hrSamples ?? []) : whoop1mPoints
            if let peakHrr = WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
                workoutHrSamples: workoutPts,
                postWorkoutHrSamples: post1m,
                workoutEndEpochSec: endEp,
                rhrBpm: rhrRef,
                maxHrBpm: maxHr
            ) {
                let shouldUpgrade = (w.hrRecoveryPeakHrBpm == nil)
                    || (peakHrr.peakHrBpm >= (w.hrRecoveryPeakHrBpm ?? 0))
                if shouldUpgrade {
                    w.hrRecovery1MinBpm = peakHrr.hrr1MinBpm
                    if let h2 = peakHrr.hrr2MinBpm { w.hrRecovery2MinBpm = h2 }
                    w.hrRecoveryPeakHrBpm = peakHrr.peakHrBpm
                    w.hrRecoveryAfter1MinBpm = peakHrr.hrAt1MinBpm
                    w.hrRecoveryPeakEpochSec = peakHrr.peakEpochSec
                }
            }
            if let pRes = WhoopPhysiologyEngine.computePowerTssAndDecoupling(workout: w, ftpW: nil, rhrBpm: rhrRef, maxHrBpm: maxHr) {
                if w.powerTss == nil && pRes.tss > 0 { w.powerTss = pRes.tss }
                if w.aerobicDecouplingPct == nil, let dec = pRes.aerobicDecouplingPct { w.aerobicDecouplingPct = dec }
            }
        }

        let hasUsableWatchSamples = (workout.hrSamples?.count ?? 0) >= 3

        // Branch 1: Watch had < 3 HR samples -> full WHOOP rescue (curve, avg, min, max, zones all from WHOOP!)
        if !hasUsableWatchSamples {
            guard matchedBins.count >= 2 || whoop1mPoints.count >= 3 else {
                attachPostWorkoutPrecisionMetrics(&copy)
                return copy
            }
            let hrSamples = whoop1mPoints.count >= 3 ? whoop1mPoints : matchedBins.map {
                TimedBiometricPoint(minuteOfDay: $0.minuteOfDay, value: AppleHealthExportImporter.round1($0.avgHrBpm), epochSec: $0.epochSec)
            }
            let unboostedMeans = expandBinsToOneMinutePoints(matchedBins, preserveBinExtrema: false)
                .filter { pt in
                    guard let ep = pt.epochSec else { return false }
                    return ep >= startEp && ep <= endEp
                }
            let meanSource = unboostedMeans.isEmpty ? hrSamples : unboostedMeans
            let avgHr = Int((meanSource.map(\.value).reduce(0, +) / Double(meanSource.count)).rounded())
            let zoneSec6 = karvonenZoneSeconds6(from: matchedBins, rhrRef: rhrRef, maxHr: maxHr)

            copy.hrSamples = hrSamples
            if copy.avgHrBpm <= 0 { copy.avgHrBpm = avgHr }
            reconcileWorkoutHrConsistency(&copy, recomputeAvgFromSamples: false)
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
            attachPostWorkoutPrecisionMetrics(&copy)
            return copy
        }

        // Branch 2: Watch ALREADY owns `hrSamples` (>= 3 samples).
        // NEVER mix Watch `hrSamples` with WHOOP `maxHrBpm`/`minHrBpm`! Fill any missing zones/stats strictly from Watch samples first.
        if copy.hrZoneSeconds6 == nil || copy.avgHrBpm <= 0 || copy.minHrBpm == nil || copy.maxHrBpm == nil {
            if let existing = copy.hrSamples {
                if copy.hrZoneSeconds6 == nil {
                    let watchZ6 = integrateKarvonenZoneSecondsFromPoints(existing, rhrRef: rhrRef, maxHr: maxHr)
                    if watchZ6.reduce(0, +) > 0 {
                        copy.hrZoneSeconds6 = watchZ6
                        copy.hrZoneMinutes6 = watchZ6.map { Int((Double($0) / 60.0).rounded()) }
                    }
                }
                reconcileWorkoutHrConsistency(&copy, recomputeAvgFromSamples: copy.avgHrBpm <= 0)
            }
        }

        // Pause-aware severe optical dropout gap-healing:
        // Only heal genuine prolonged Watch sensor dropouts (>= 180 s gap AND >= 25% of active workout duration missing!)
        // so normal Apple Watch strength/cardio workouts preserve 1:1 Apple Fitness avg/max HR & zones untouched.
        guard let existingSamples = copy.hrSamples, existingSamples.count >= 3, !whoop1mPoints.isEmpty else {
            reconcileWorkoutHrConsistency(&copy, recomputeAvgFromSamples: false)
            attachPostWorkoutPrecisionMetrics(&copy)
            return copy
        }
        let sortedWatch = existingSamples
            .filter { $0.epochSec != nil && (35.0...235.0).contains($0.value) }
            .sorted { ($0.epochSec ?? 0) < ($1.epochSec ?? 0) }
        guard sortedWatch.count >= 3 else {
            reconcileWorkoutHrConsistency(&copy, recomputeAvgFromSamples: false)
            attachPostWorkoutPrecisionMetrics(&copy)
            return copy
        }

        var gapSpans: [ClosedRange<Int64>] = []
        var totalGapSeconds: Int64 = 0
        if let firstEp = sortedWatch.first?.epochSec, firstEp - startEp >= 180 {
            gapSpans.append(startEp...(firstEp - 30))
            totalGapSeconds += (firstEp - startEp)
        }
        for i in 1..<sortedWatch.count {
            let prevEp = sortedWatch[i - 1].epochSec!
            let nextEp = sortedWatch[i].epochSec!
            if nextEp - prevEp >= 180 {
                gapSpans.append((prevEp + 30)...(nextEp - 30))
                totalGapSeconds += (nextEp - prevEp)
            }
        }
        if let lastEp = sortedWatch.last?.epochSec, endEp - lastEp >= 180 {
            gapSpans.append((lastEp + 30)...endEp)
            totalGapSeconds += (endEp - lastEp)
        }
        let activeDur = max(workout.activeDurationSec ?? (workout.durationMin * 60), 60)
        guard !gapSpans.isEmpty, Double(totalGapSeconds) >= Double(activeDur) * 0.25 else {
            reconcileWorkoutHrConsistency(&copy, recomputeAvgFromSamples: false)
            attachPostWorkoutPrecisionMetrics(&copy)
            return copy
        }

        let pausedSeconds = max((workout.totalDurationSec ?? activeDur) - activeDur, 0)
        let hasRecordedPauses = pausedSeconds >= 45
        let hrr = max(maxHr - rhrRef, 45.0)
        let pauseActiveMedianFloor = max(rhrRef + 0.40 * hrr, Double(copy.avgHrBpm) * 0.78)
        let pauseActiveMinFloor = rhrRef + 0.28 * hrr

        var splicePoints: [TimedBiometricPoint] = []
        for span in gapSpans {
            let gapPts = whoop1mPoints.filter { pt in
                guard let ep = pt.epochSec else { return false }
                return span.contains(ep)
            }
            guard !gapPts.isEmpty else { continue }
            if hasRecordedPauses {
                // Only heal a gap inside a paused workout when WHOOP confirms sustained active exertion
                let gapHrs = gapPts.map(\.value)
                let gapMed = WhoopPhysiologyEngine.robustMedian(gapHrs) ?? 0.0
                let gapMin = gapHrs.min() ?? 0.0
                guard gapMed >= pauseActiveMedianFloor && gapMin >= pauseActiveMinFloor else { continue }
                splicePoints.append(contentsOf: gapPts)
            } else {
                // Even without recorded pauses, ignore resting/off-wrist cooldown points near RHR
                splicePoints.append(contentsOf: gapPts.filter { $0.value >= rhrRef + 15.0 })
            }
        }
        guard splicePoints.count >= 2 else {
            reconcileWorkoutHrConsistency(&copy, recomputeAvgFromSamples: false)
            attachPostWorkoutPrecisionMetrics(&copy)
            return copy
        }

        let healedSamples = (sortedWatch + splicePoints).sorted { ($0.epochSec ?? 0) < ($1.epochSec ?? 0) }
        let healedZones6 = integrateKarvonenZoneSecondsFromPoints(healedSamples, rhrRef: rhrRef, maxHr: maxHr)

        copy.hrSamples = healedSamples
        reconcileWorkoutHrConsistency(&copy, recomputeAvgFromSamples: true)
        if healedZones6.reduce(0, +) > 0 {
            copy.hrZoneSeconds6 = healedZones6
            copy.hrZoneMinutes6 = healedZones6.map { Int((Double($0) / 60.0).rounded()) }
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
        attachPostWorkoutPrecisionMetrics(&copy)
        return copy
    }

    /// Auto-detects sustained exercise & HIIT sessions (`>= 15 consecutive min`) recorded ONLY on the WHOOP strap,
    /// using 1 Hz histogram Karvonen zones, on-wrist/signal-quality gating, accelerometer motion verification,
    /// and simultaneous Apple Watch HR cross-validation while guaranteeing zero overlap with Watch workouts.
    static func detectStandaloneWhoopWorkouts(
        dateIso: String,
        bins: [WhoopBleFiveMinBin],
        existingWorkouts: [EffortEventItem],
        sleepSpan: ClosedRange<Int64>?,
        rhrRef: Double,
        maxHr: Double,
        profile: UserPhysiologyProfile,
        deviceLabel: String = "WHOOP 4.0",
        healthKitIntradayHr: [(Int64, Int, Double)] = [],
        stepBuckets5m: [Int: Int] = [:],
        calendar: Calendar = .current
    ) -> [EffortEventItem] {
        let hrr = max(maxHr - rhrRef, 45.0)
        // Strict exercise thresholds (eliminates brisk walking, stairs, caffeine/stress & hot showers):
        // Steady aerobic >= 58% HRR; HIIT requires >= 45% HRR bin average + >= 60s at >= 65% HRR in 1 Hz histogram!
        let steadyThresholdHr = rhrRef + 0.58 * hrr
        let hiitHighZoneHr = rhrRef + 0.65 * hrr
        let hiitFloorAvgHr = rhrRef + 0.45 * hrr
        let hiitFallbackPeakHr = rhrRef + 0.72 * hrr
        let hiitFallbackFloorAvgHr = rhrRef + 0.50 * hrr

        let awakeBins = bins
            .sorted { $0.epochSec < $1.epochSec }
            .filter { bin in
                guard bin.avgHrBpm >= 40.0 else { return false }
                // Reject off-wrist, poor optical contact, or sparse live BLE tick bins (< 12 samples or < 60 s coverage)
                guard (bin.offWristSec ?? 0) < 60 else { return false }
                guard (bin.meanSignalQuality ?? 100) > 50 else { return false }
                guard bin.hrSampleCount >= 12 else { return false }
                if let hist = bin.hrBpm5HistogramSec, !hist.isEmpty {
                    guard hist.values.reduce(0, +) >= 60 else { return false }
                }
                if let sp = sleepSpan, sp.contains(bin.epochSec) { return false }
                return true
            }
        guard awakeBins.count >= 3 else { return [] }

        func highIntensitySecInBin(_ b: WhoopBleFiveMinBin) -> Int? {
            guard let hist = b.hrBpm5HistogramSec, !hist.isEmpty else { return nil }
            var sec = 0
            for (bucketBpm, durSec) in hist where Double(bucketBpm) + 2.5 >= hiitHighZoneHr {
                sec += max(durSec, 0)
            }
            return sec
        }

        func isActiveExerciseBin(_ b: WhoopBleFiveMinBin) -> Bool {
            if b.avgHrBpm >= steadyThresholdHr { return true }
            if let highSec = highIntensitySecInBin(b) {
                return highSec >= 60 && b.avgHrBpm >= hiitFloorAvgHr
            }
            // Fallback only when 1 Hz histogram is unavailable: require high sustained average, never a lone spike
            return b.maxHrBpm >= hiitFallbackPeakHr && b.avgHrBpm >= hiitFallbackFloorAvgHr
        }

        // Group strictly consecutive 5-minute bins (<= 360 s step; NEVER stitch across resting 5-min gaps!)
        var bouts: [[WhoopBleFiveMinBin]] = []
        var cur: [WhoopBleFiveMinBin] = []
        var lastElevatedEpoch: Int64? = nil

        for b in awakeBins {
            if isActiveExerciseBin(b) {
                if let lastEp = lastElevatedEpoch, b.epochSec - lastEp <= 360 {
                    cur.append(b)
                } else {
                    if !cur.isEmpty { bouts.append(cur) }
                    cur = [b]
                }
                lastElevatedEpoch = b.epochSec
            } else if !cur.isEmpty {
                bouts.append(cur)
                cur = []
                lastElevatedEpoch = nil
            }
        }
        if !cur.isEmpty { bouts.append(cur) }

        var detected: [EffortEventItem] = []
        for bout in bouts {
            guard bout.count >= 3 else { continue }
            let startEp = bout.first!.epochSec
            let endEp = bout.last!.epochSec + 300
            let durMin = max(Int((endEp - startEp) / 60), bout.count * 5)
            let meanHr = bout.map(\.avgHrBpm).reduce(0.0, +) / Double(bout.count)
            let peakHr = bout.map(\.maxHrBpm).max() ?? meanHr
            let meanHrrPct = (meanHr - rhrRef) / hrr

            let zoneSec6 = karvonenZoneSeconds6(from: bout, rhrRef: rhrRef, maxHr: maxHr)
            let activeZ1To5Sec = zoneSec6[1] + zoneSec6[2] + zoneSec6[3] + zoneSec6[4] + zoneSec6[5]
            let z2To5Sec = zoneSec6[2] + zoneSec6[3] + zoneSec6[4] + zoneSec6[5]
            let z45Sec = zoneSec6[4] + zoneSec6[5]
            guard activeZ1To5Sec >= 600 else { continue }
            guard (z2To5Sec >= 300 && meanHrrPct >= 0.55) || (z45Sec >= 180 && meanHrrPct >= 0.48) else { continue }

            // Sedentary / motionless guard: if WHOOP accelerometer telemetry is present on the bout
            // and the wrist stayed near-still with minimal steps, reject seated stress/caffeine/optical lock
            // unless HR is unmistakably intense (e.g. stationary indoor cycling at >= 72% HRR & >= 4 min Z4–Z5).
            let motionValues = bout.compactMap(\.motionDeltaG)
            let dynValues = bout.compactMap(\.dynAccelG)
            if !motionValues.isEmpty || !dynValues.isEmpty {
                let meanMotionG = motionValues.isEmpty ? 0.0 : (motionValues.reduce(0.0, +) / Double(motionValues.count))
                let meanDynG = dynValues.isEmpty ? 0.0 : (dynValues.reduce(0.0, +) / Double(dynValues.count))
                let boutSteps = bout.reduce(0) { acc, b in
                    let binIdx = min(max(b.minuteOfDay / 5, 0), 287)
                    return acc + max(b.stepDelta ?? 0, stepBuckets5m[binIdx] ?? 0)
                }
                let isSedentaryMotion = (meanMotionG < 0.08 && meanDynG < 0.08 && boutSteps < 150)
                let isUnmistakableStationaryCardio = (meanHrrPct >= 0.72 && z45Sec >= 240)
                if isSedentaryMotion && !isUnmistakableStationaryCardio {
                    continue
                }
            }

            // Cross-validate against simultaneous Apple Watch intraday HR when available:
            // if Apple Watch clearly shows resting/light HR while WHOOP spikes >= 20 bpm higher, reject optical lock!
            if !healthKitIntradayHr.isEmpty {
                let overlappingWatchHrs = healthKitIntradayHr
                    .filter { $0.0 >= startEp && $0.0 <= endEp && $0.2 >= 30.0 }
                    .map(\.2)
                    .sorted()
                if overlappingWatchHrs.count >= 2 {
                    let watchMedHr = overlappingWatchHrs[overlappingWatchHrs.count / 2]
                    let watchHrrPct = (watchMedHr - rhrRef) / hrr
                    if watchHrrPct < 0.42 && (meanHr - watchMedHr) >= 20.0 {
                        continue
                    }
                }
            }

            let startDt = Date(timeIntervalSince1970: TimeInterval(startEp))
            let endDt = Date(timeIntervalSince1970: TimeInterval(endEp))
            let rangeStr = "\(AppFormatters.hhmmString(from: startDt, calendar: calendar)) - \(AppFormatters.hhmmString(from: endDt, calendar: calendar))"

            let expanded1m = expandBinsToOneMinutePoints(bout, preserveBinExtrema: true)
            let hrPts = expanded1m.count >= bout.count ? expanded1m : bout.map {
                TimedBiometricPoint(minuteOfDay: $0.minuteOfDay, value: AppleHealthExportImporter.round1($0.avgHrBpm), epochSec: $0.epochSec)
            }
            let minHr = Int((hrPts.map(\.value).min() ?? meanHr).rounded())
            let maxHrVal = Int((hrPts.map(\.value).max() ?? peakHr).rounded())
            let postBoutBins = bins.filter { $0.avgHrBpm >= 35.0 && $0.epochSec >= endEp - 60 && $0.epochSec <= endEp + 300 }
            let postBout1m = expandBinsToOneMinutePoints(postBoutBins, preserveBinExtrema: true).filter { pt in
                guard let ep = pt.epochSec else { return false }
                return ep >= endEp && ep <= endEp + 240
            }
            let peakHrr = WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
                workoutHrSamples: hrPts,
                postWorkoutHrSamples: postBout1m,
                workoutEndEpochSec: endEp,
                rhrBpm: rhrRef,
                maxHrBpm: maxHr
            )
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
            if meanHrrPct >= 0.72 || z45Sec >= 300 {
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
                hrRecovery1MinBpm: peakHrr?.hrr1MinBpm,
                activeDurationSec: durMin * 60,
                totalDurationSec: durMin * 60,
                minHrBpm: minHr,
                maxHrBpm: maxHrVal,
                sourceName: "\(deviceLabel) BLE",
                hrZoneSeconds6: zoneSec6,
                hrSamples: hrPts,
                hrRecovery2MinBpm: peakHrr?.hrr2MinBpm,
                hrRecoveryPeakHrBpm: peakHrr?.peakHrBpm,
                hrRecoveryAfter1MinBpm: peakHrr?.hrAt1MinBpm,
                hrRecoveryPeakEpochSec: peakHrr?.peakEpochSec
            )

            let overlapsExisting = existingWorkouts.contains { WhoopExportImporter.workoutsOverlapOrMatch($0, candidate) }
            if !overlapsExisting {
                detected.append(candidate)
            }
        }
        return detected
    }

    // MARK: - 7. Order-Independent Best-of-Both Day Fusion (v2)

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
        daytimeHrRef: Double? = nil,
        explicitLightsOutDate: Date? = nil,
        calendar: Calendar = .current,
        whoop4TempSlopeCPerRaw: Double? = nil,
        whoopRhrBiasOffsetBpm: Double = 0.0,
        watchRaw: WatchRawDaySnapshot? = nil,
        autoNapDetectionEnabled: Bool = true,
        requireNapConfirmation: Bool = false,
        daytimeLnHrvSigma: Double = 0.28,
        clockDriftSeconds: Int = 0,
        nocturnalFusionMode: DualSensorFusionMode? = nil,
        existingMorningLock: MorningBiometricLock? = nil,
        existingAuditEvents: [HrvAuditEvent]? = nil,
        isWhoopOffloadInFlight: Bool = false,
        bypassMorningLock: Bool = false,
        nowEpoch: Double = Date().timeIntervalSince1970,
        hasRecentWatchSleepHistory: Bool = false,
        whoopPlacement: WhoopEffectivePlacement = .wrist,
        autoWhoopWorkoutDetectionEnabled: Bool = false,
        excludedWorkoutSpans: [ClosedRange<Int64>] = []
    ) -> RealBiometricDaySummary {
        let activeNightMode = nocturnalFusionMode ?? fusionMode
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
        var whoopContributedVital = (d.sleepSession?.sleepRespSourceLabel?.contains("WHOOP") == true)

        // Always evaluate WHOOP standalone sleep when nocturnal bins exist so we can:
        // 1) Respect `.whoopPrimary` (100% WHOOP stability even after opening Apple Health!)
        // 2) Guard `.autoBestOfBoth` against partial/truncated Watch sleep flushes
        // 3) Report side-by-side Watch vs WHOOP sleep minutes in `DayFusionProvenance`
        let detectedWhoopSleep = detectStandaloneWhoopSleep(
            wakeDateIso: iso,
            cache: cache,
            restingHrHint: restingHrHint,
            daytimeHrRef: daytimeHrRef,
            calendar: calendar,
            nowEpoch: nowEpoch,
            watchStepBuckets5m: stepBuckets5m,
            watchActiveKcalBuckets5m: activeKcalBuckets5m,
            whoopPlacement: whoopPlacement
        )
        let watchSleepMinutesForAudit: Int? = hasWatchSleep ? d.asleepMinutes : nil
        let whoopSleepMinutesForAudit: Int? = detectedWhoopSleep?.asleepMinutes

        let whoopStandaloneCoveragePct: Int = {
            guard let ws = detectedWhoopSleep, ws.endEpochSec > ws.startEpochSec else { return 0 }
            let inSpan = nightBins.filter { $0.epochSec >= ws.startEpochSec && $0.epochSec <= ws.endEpochSec }
            let expected = max(Int((ws.endEpochSec - ws.startEpochSec) / 300), 1)
            return min(100, Int((Double(inSpan.count) / Double(expected) * 100.0).rounded()))
        }()

        let isEvaluatingToday = (AppFormatters.isoDayString(from: Date(timeIntervalSince1970: nowEpoch), calendar: calendar) == iso)
        let wakeDayStartEp: Int64? = AppFormatters.parseIsoDay(iso, calendar: calendar)
            .map { Int64(calendar.startOfDay(for: $0).timeIntervalSince1970) }

        // Check whether Apple Watch telemetry actively contradicts a standalone WHOOP sleep candidate
        // (e.g., user is wearing Watch awake with steps/active kcal/elevated HR during the candidate window).
        let watchActivelyContradictsWhoopSleep: Bool = {
            guard let ws = detectedWhoopSleep, !hasWatchSleep else { return false }
            let hrFloor = min(max(restingHrHint, 38.0), 85.0)
            let watchHrInSpan = healthKitIntradayHr
                .filter { $0.0 >= ws.startEpochSec && $0.0 <= ws.endEpochSec }
                .map(\.2)
            if watchHrInSpan.count >= 4, let medHr = WhoopPhysiologyEngine.robustMedian(watchHrInSpan), medHr > hrFloor + 12.0 {
                return true
            }
            if let ds = wakeDayStartEp {
                let overlapStart = max(ws.startEpochSec, ds)
                if ws.endEpochSec > overlapStart {
                    let bStart = max(0, Int((overlapStart - ds) / 300))
                    let bEnd = min(287, Int((ws.endEpochSec - ds) / 300))
                    if bEnd >= bStart {
                        var stepsSum = 0
                        var kcalSum = 0.0
                        for b in bStart...bEnd {
                            stepsSum += stepBuckets5m[b] ?? 0
                            kcalSum += activeKcalBuckets5m[b] ?? 0.0
                        }
                        if stepsSum >= 40 || kcalSum >= 25.0 {
                            return true
                        }
                    }
                }
            }
            return false
        }()

        // ── A. SLEEP ARBITRATION BY FUSION MODE (M2)
        // - `.whoopPrimary`: WHOOP owns Sleep whenever WHOOP has valid night coverage (>= 60% & >= 120 min) -> 0 shift on opening Apple Health!
        // - `.autoBestOfBoth`: Apple Watch owns phases & duration when complete (>= 120 min & >= 65% of WHOOP night), else WHOOP rescues!
        // - `.appleWatchPrimary`: Apple Watch primary, WHOOP fallback on Watch-off nights.
        let useWhoopSleep: Bool = {
            guard let ws = detectedWhoopSleep, ws.asleepMinutes >= RealBiometricDaySummary.minimumPrimarySleepMinutes else {
                return false
            }
            guard !watchActivelyContradictsWhoopSleep else { return false }
            // For regular Apple Watch sleepers in Watch-sleep modes, NEVER jump ahead of Apple Watch before 05:00 AM on Today!
            if isEvaluatingToday && !hasWatchSleep && hasRecentWatchSleepHistory && activeNightMode != .whoopPrimary,
               let ds = wakeDayStartEp, Int64(nowEpoch) < ds + 5 * 3600 {
                return false
            }
            switch activeNightMode {
            case .whoopPrimary:
                return !hasWatchSleep || whoopStandaloneCoveragePct >= 60
            case .autoBestOfBoth:
                guard hasWatchSleep else { return true }
                // Guard against a partial/truncated Watch flush overwriting a full WHOOP night
                let watchMin = d.asleepMinutes ?? 0
                if watchMin < Int(Double(ws.asleepMinutes) * 0.65) && whoopStandaloneCoveragePct >= 75 {
                    return true
                }
                return false
            case .appleWatchPrimary:
                return !hasWatchSleep
            }
        }()

        let secondaryDeviceLabel: String = {
            if let p = watchRaw?.primaryWearableSourceLabel, !p.isEmpty { return p }
            if let ss = d.sleepSession?.sourceName, !ss.isEmpty, !ss.uppercased().contains("WHOOP") { return ss }
            return "Apple Watch"
        }()
        let secondaryShortLabel = secondaryDeviceLabel.uppercased().contains("HELIO") ? "Helio" : "Watch"

        let chosenWatchSleep = hasWatchSleep && !useWhoopSleep
        if chosenWatchSleep {
            d.sleepSourceLabel = secondaryDeviceLabel
            // Resolve sleep latency strictly from explicit manual «Apagar luces» or Apple HealthKit inBed
            // (never from WHOOP's rear PPG photodiode ambient leakage!).
            if var sess = d.sleepSession, let sEp = sess.startEpochSec {
                let asleepStartDt = Date(timeIntervalSince1970: TimeInterval(sEp))
                if let resolvedLat = SmartWakeEngine.resolveSleepLatency(
                    explicitLightsOutDate: explicitLightsOutDate,
                    asleepStartDate: asleepStartDt,
                    healthKitInBedStartDate: nil,
                    healthKitFallbackLatencyMinutes: sess.latencyMinutes,
                    ambientLightsOutDate: nil
                ) {
                    if resolvedLat.isExplicitLightsOut || sess.latencyMinutes == nil {
                        sess.latencyMinutes = resolvedLat.latencyMinutes
                        sess.lightsOutEpochSec = Int64(resolvedLat.lightsOutDate.timeIntervalSince1970)
                        sess.lightsOutTimeLabel = AppFormatters.hhmmString(from: resolvedLat.lightsOutDate, calendar: calendar)
                        sess.latencySourceLabel = resolvedLat.sourceLabel
                    }
                }
                sess.nocturnalLightSpikesCount = nil
                d.sleepSession = sess
            }
        } else if useWhoopSleep, let whoopSleep = detectedWhoopSleep {
            let startDt = Date(timeIntervalSince1970: TimeInterval(whoopSleep.startEpochSec))
            let endDt = Date(timeIntervalSince1970: TimeInterval(whoopSleep.endEpochSec))

            // Honor explicit «Apagar luces / Dormir» timestamp on WHOOP-owned nights (no photodiode light guessing).
            let resolvedLatency = SmartWakeEngine.resolveSleepLatency(
                explicitLightsOutDate: explicitLightsOutDate,
                asleepStartDate: startDt,
                healthKitInBedStartDate: nil,
                healthKitFallbackLatencyMinutes: nil,
                ambientLightsOutDate: nil
            )
            let nocturnalSpikes: Int? = nil
            let effectiveInBedMin: Int = {
                if let lat = resolvedLatency, lat.isExplicitLightsOut {
                    return max(whoopSleep.inBedMinutes, whoopSleep.asleepMinutes + whoopSleep.awakeMinutes + lat.latencyMinutes)
                }
                return whoopSleep.inBedMinutes
            }()
            let effectiveEffPct = effectiveInBedMin > 0
                ? min(100, max(1, Int((Double(whoopSleep.asleepMinutes) / Double(effectiveInBedMin) * 100.0).rounded())))
                : whoopSleep.efficiencyPct

            d.asleepMinutes = whoopSleep.asleepMinutes
            d.inBedMinutes = effectiveInBedMin
            d.deepMinutes = whoopSleep.deepMinutes
            d.remMinutes = whoopSleep.remMinutes
            d.coreMinutes = whoopSleep.coreMinutes ?? whoopSleep.asleepMinutes
            d.awakeMinutes = whoopSleep.awakeMinutes
            d.sleepSourceLabel = hasWatchSleep ? "\(deviceLabel) BLE" : "\(deviceLabel) (sin reloj)"
            let rescuedWatchResp = watchRaw?.sleepSession?.sleepRespSamples ?? []
            let rescuedWatchSpo2 = watchRaw?.sleepSession?.sleepSpo2Samples ?? []
            d.sleepSession = SleepSessionDetail(
                startEpochSec: whoopSleep.startEpochSec,
                endEpochSec: whoopSleep.endEpochSec,
                startTimeLabel: AppFormatters.hhmmString(from: startDt, calendar: calendar),
                endTimeLabel: AppFormatters.hhmmString(from: endDt, calendar: calendar),
                startDateTimeLabel: AppFormatters.spanishShortDateAtTime(from: startDt, calendar: calendar),
                sourceName: "\(deviceLabel) BLE",
                awakeSeconds: whoopSleep.awakeMinutes * 60,
                remSeconds: whoopSleep.remMinutes.map { $0 * 60 },
                coreSeconds: (whoopSleep.coreMinutes ?? whoopSleep.asleepMinutes) * 60,
                deepSeconds: whoopSleep.deepMinutes.map { $0 * 60 },
                latencyMinutes: resolvedLatency?.latencyMinutes,
                lightsOutEpochSec: resolvedLatency.map { Int64($0.lightsOutDate.timeIntervalSince1970) },
                lightsOutTimeLabel: resolvedLatency.map { AppFormatters.hhmmString(from: $0.lightsOutDate, calendar: calendar) },
                asleepStartTimeLabel: AppFormatters.hhmmString(from: startDt, calendar: calendar),
                latencySourceLabel: resolvedLatency?.sourceLabel,
                efficiencyPct: effectiveEffPct,
                hrDipPct: whoopSleep.hrDipPct,
                continuityPct: whoopSleep.continuityPct,
                stages: whoopSleep.stages,
                sleepHrSamples: whoopSleep.sleepHrSamples,
                sleepHrvSamples: whoopSleep.sleepHrvSamples,
                sleepRespSamples: rescuedWatchResp,
                sleepSpo2Samples: rescuedWatchSpo2,
                recoverySlopeBpmPerHour: whoopSleep.recoverySlopeBpmPerHour,
                nadirMinuteOfDay: whoopSleep.nadirMinuteOfDay,
                isWhoopEstimatedStaging: (whoopSleep.deepMinutes != nil || whoopSleep.remMinutes != nil) ? true : nil,
                sleepHrSourceLabel: !whoopSleep.sleepHrSamples.isEmpty ? "\(deviceLabel) BLE" : nil,
                sleepHrvSourceLabel: !whoopSleep.sleepHrvSamples.isEmpty ? "\(deviceLabel) BLE" : nil,
                sleepRespSourceLabel: !rescuedWatchResp.isEmpty ? secondaryDeviceLabel : nil,
                sleepSpo2SourceLabel: !rescuedWatchSpo2.isEmpty ? secondaryDeviceLabel : nil,
                nocturnalLightSpikesCount: nocturnalSpikes
            )
            usedWhoopData = true
        }

        // ── B. OVERNIGHT HRV (ANTI-FALLBACK CASCADE), DECOUPLED RHR, SLEEP VITALS & MORNING LOCK (M2)
        let sleepStartEp = d.sleepSession?.startEpochSec
        let sleepEndEp = d.sleepSession?.endEpochSec
        var whoopMeasuredOvernightRhr: Double? = nil
        var whoopMeasuredOvernightHrv: Double? = nil
        var whoopOvernightRrBinsCount = 0
        var hrvCascadeLevel: Int? = nil
        var resolvedMorningLock: MorningBiometricLock? = nil
        var auditTrail: [HrvAuditEvent] = existingAuditEvents ?? []

        if d.hasRecordedSleep, let sEp = sleepStartEp, let eEp = sleepEndEp, eEp > sEp {
            // Fixed deterministic ±3 min boundary tolerance (eliminates BLE connect/disconnect clockDriftSeconds jitter!)
            let boundaryTolSec: Int64 = 180
            let inSleepWindowBins = nightBins.filter {
                $0.epochSec >= (sEp - boundaryTolSec)
                    && $0.epochSec <= (eEp + boundaryTolSec)
                    && ($0.offWristSec ?? 0) < 180
            }
            let expectedBins = max(Int(((eEp - sEp) / 300)), 1)
            let covPct = min(100, Int((Double(inSleepWindowBins.count) / Double(expectedBins) * 100.0).rounded()))
            if !inSleepWindowBins.isEmpty {
                d.whoopNightCoveragePct = covPct
            }

            let stages = d.sleepSession?.stages ?? []
            let swsBlocksChrono = stages
                .filter { $0.stage == .deep && $0.endEpochSec > $0.startEpochSec }
                .sorted { $0.startEpochSec < $1.startEpochSec }
            let asleepSpans: [(start: Int64, end: Int64)] = stages
                .filter { $0.stage != .awake && $0.endEpochSec > $0.startEpochSec }
                .map { ($0.startEpochSec, $0.endEpochSec) }
            let awakeSpans: [(start: Int64, end: Int64)] = stages
                .filter { $0.stage == .awake && $0.endEpochSec > $0.startEpochSec }
                .map { ($0.startEpochSec, $0.endEpochSec) }

            // Exact overlap (seconds) between a 5-min bin `[epochSec, epochSec + 300]` and any stage span `[start, end]`.
            // Eliminates the old ±180s post-SWS arousal/wake bleed caused by testing only `bin.epochSec`!
            func binOverlapSeconds(_ bin: WhoopBleFiveMinBin, start: Int64, end: Int64) -> Int64 {
                let lo = max(bin.epochSec, start)
                let hi = min(bin.epochSec + 300, end)
                return max(0, hi - lo)
            }
            func isPredominantlyAwake(_ bin: WhoopBleFiveMinBin) -> Bool {
                guard !awakeSpans.isEmpty else { return false }
                let awakeOv = awakeSpans.reduce(Int64(0)) { $0 + binOverlapSeconds(bin, start: $1.start, end: $1.end) }
                return awakeOv >= 150
            }

            let asleepBins: [WhoopBleFiveMinBin] = {
                guard !stages.isEmpty else { return inSleepWindowBins }
                let nonAwake = inSleepWindowBins.filter { !isPredominantlyAwake($0) }
                if asleepSpans.isEmpty { return nonAwake }
                let strictAsleep = nonAwake.filter { b in
                    let asleepOv = asleepSpans.reduce(Int64(0)) { $0 + binOverlapSeconds(b, start: $1.start, end: $1.end) }
                    return asleepOv >= 150
                }
                return strictAsleep.count >= 2 ? strictAsleep : nonAwake
            }()

            func validRmssd(_ bins: [WhoopBleFiveMinBin]) -> [Double] {
                bins.compactMap { b -> Double? in
                    if let sq = b.meanSignalQuality, sq <= 50 { return nil }
                    guard let r = b.rmssdMs, (5.0...250.0).contains(r) else { return nil }
                    return r
                }
            }

            // 5-Level Anti-Fallback WHOOP RMSSD Engine (strictly scoped inside [sleepStart, sleepEnd] — ZERO daytime leakage!):
            // - Protocolo WHOOP: dynamic log-normal weighted average over the consolidated sleeping night,
            //   weighted toward the last consolidated SWS block (4.0x) and earlier SWS blocks (2.5x), plus
            //   final-third sleep (1.5x) and earlier asleep bins (1.0x), with HR micro-arousal down-weighting & MAD outlier guard!
            //   Matches real WHOOP physiology without crashing 25-40 ms on 2 noisy/post-SWS bins from a short Watch Deep block.
            // - Protocolo Bevel / Apple Salud: robust median across all WHOOP asleep bins (L3) -> full sleep window (L4).
            // - L5: Apple Watch fallback ONLY if WHOOP wasn't worn (< 2 clean nocturnal RR bins).
            var chosenHrvSampleCount = 0
            var usedLastSwsBlock = false
            var usedAllSwsBlocks = false

            if hrvMethod == .whoop {
                let asleepWithRmssd = asleepBins.filter { b in
                    if let sq = b.meanSignalQuality, sq <= 50 { return false }
                    return b.rmssdMs.map { (5.0...250.0).contains($0) } ?? false
                }
                // Exclude unstable first 15 min sleep-onset transition when a full night (>= 12 bins) is available
                let onsetCutoff = sEp + 15 * 60
                let onsetTrimmed = asleepWithRmssd.filter { $0.epochSec >= onsetCutoff }
                let poolBins = onsetTrimmed.count >= 12 ? onsetTrimmed : asleepWithRmssd

                if poolBins.count >= 2 {
                    // Identify HR micro-arousal spikes inside nominal asleep/Deep bins so brief Watch mis-staging never gets 4x weight
                    let asleepHrs = asleepBins.map(\.avgHrBpm).filter { (30.0...120.0).contains($0) }.sorted()
                    let arousalHrCutoff: Double = {
                        guard asleepHrs.count >= 6 else { return 0.0 }
                        let med = asleepHrs[asleepHrs.count / 2]
                        let p75 = asleepHrs[min(Int(Double(asleepHrs.count - 1) * 0.75), asleepHrs.count - 1)]
                        return max(p75 + 4.0, med + 8.0)
                    }()

                    // Last consolidated SWS block (>= 10 min duration & >= 2 clean overlapping bins with >= 50% bin overlap)
                    let lastConsolidatedSws: SleepStageBlock? = swsBlocksChrono.reversed().first { blk in
                        guard (blk.endEpochSec - blk.startEpochSec) >= 600 else { return false }
                        let cnt = poolBins.filter { binOverlapSeconds($0, start: blk.startEpochSec, end: blk.endEpochSec) >= 150 }.count
                        return cnt >= 2
                    }
                    let earlierSwsBlocks: [SleepStageBlock] = swsBlocksChrono.filter { $0.id != lastConsolidatedSws?.id }
                    let finalThirdStart = sEp + Int64(Double(eEp - sEp) * 0.65)

                    var matchedAnyEarlierSws = false
                    var weightedEntries: [(ln: Double, weight: Double)] = []
                    weightedEntries.reserveCapacity(poolBins.count)

                    for b in poolBins {
                        guard let rm = b.rmssdMs, (5.0...250.0).contains(rm) else { continue }
                        let inLastSws = lastConsolidatedSws.map {
                            binOverlapSeconds(b, start: $0.startEpochSec, end: $0.endEpochSec) >= 150
                        } ?? false
                        let inEarlierSws = !inLastSws && earlierSwsBlocks.contains {
                            binOverlapSeconds(b, start: $0.startEpochSec, end: $0.endEpochSec) >= 150
                        }
                        if inEarlierSws { matchedAnyEarlierSws = true }

                        var stageWeight: Double
                        if inLastSws {
                            stageWeight = 4.0
                        } else if inEarlierSws {
                            stageWeight = 2.5
                        } else if b.epochSec >= finalThirdStart {
                            stageWeight = 1.5
                        } else {
                            stageWeight = 1.0
                        }
                        if arousalHrCutoff > 0 && b.avgHrBpm > arousalHrCutoff {
                            stageWeight *= 0.5
                        }
                        let beatQuality: Double = b.rrBeatCount > 0
                            ? (min(max(Double(b.rrBeatCount), 30.0), 300.0) / 150.0)
                            : 1.0
                        weightedEntries.append((ln: log(rm), weight: stageWeight * beatQuality))
                    }

                    // MAD outlier guard in log-space (protects against isolated motion/optical artifact bins)
                    let activeEntries: [(ln: Double, weight: Double)] = {
                        guard weightedEntries.count >= 6 else { return weightedEntries }
                        let sortedLn = weightedEntries.map(\.ln).sorted()
                        let medLn = sortedLn.count % 2 == 1
                            ? sortedLn[sortedLn.count / 2]
                            : (sortedLn[sortedLn.count / 2 - 1] + sortedLn[sortedLn.count / 2]) / 2.0
                        let devs = sortedLn.map { abs($0 - medLn) }.sorted()
                        let madLn = devs.count % 2 == 1
                            ? devs[devs.count / 2]
                            : (devs[devs.count / 2 - 1] + devs[devs.count / 2]) / 2.0
                        let sigma = max(1.4826 * madLn, 0.18)
                        let cleaned = weightedEntries.filter { abs($0.ln - medLn) <= 2.8 * sigma }
                        return cleaned.count >= max(3, (weightedEntries.count * 3) / 5) ? cleaned : weightedEntries
                    }()

                    let wSum = activeEntries.reduce(0.0) { $0 + $1.weight }
                    if wSum > 0 {
                        let lnMean = activeEntries.reduce(0.0) { $0 + $1.ln * $1.weight } / wSum
                        let hrvVal = exp(lnMean)
                        if (5.0...250.0).contains(hrvVal) {
                            whoopMeasuredOvernightHrv = AppleHealthExportImporter.round1(hrvVal)
                            chosenHrvSampleCount = activeEntries.count
                            if lastConsolidatedSws != nil {
                                usedLastSwsBlock = true
                                hrvCascadeLevel = 1
                            } else if matchedAnyEarlierSws {
                                usedAllSwsBlocks = true
                                hrvCascadeLevel = 2
                            } else {
                                hrvCascadeLevel = 3
                            }
                        }
                    }
                }
                // Level 4 fallback: full nocturnal sleep window (NEVER awake daytime bins!)
                if whoopMeasuredOvernightHrv == nil {
                    let winVals = validRmssd(inSleepWindowBins)
                    if winVals.count >= 2, let medHrv = WhoopPhysiologyEngine.robustMedian(winVals) {
                        whoopMeasuredOvernightHrv = AppleHealthExportImporter.round1(medHrv)
                        chosenHrvSampleCount = winVals.count
                        hrvCascadeLevel = 4
                    }
                }
            } else {
                // Bevel / Apple Salud: robust median over all WHOOP asleep bins (L3) -> full sleep window (L4)
                let asleepVals = validRmssd(asleepBins)
                if asleepVals.count >= 3, let medHrv = WhoopPhysiologyEngine.robustMedian(asleepVals) {
                    whoopMeasuredOvernightHrv = AppleHealthExportImporter.round1(medHrv)
                    chosenHrvSampleCount = asleepVals.count
                    hrvCascadeLevel = 3
                } else {
                    let winVals = validRmssd(inSleepWindowBins)
                    if winVals.count >= 2, let medHrv = WhoopPhysiologyEngine.robustMedian(winVals) {
                        whoopMeasuredOvernightHrv = AppleHealthExportImporter.round1(medHrv)
                        chosenHrvSampleCount = winVals.count
                        hrvCascadeLevel = 4
                    }
                }
            }

            whoopOvernightRrBinsCount = validRmssd(inSleepWindowBins).count
            let authoritativeRrBinsCount = inSleepWindowBins.filter { ($0.isHistoricalAuthoritative == true) && ($0.rmssdMs != nil) }.count
            let hasAuthWhoopOvernight = authoritativeRrBinsCount >= max(min(whoopOvernightRrBinsCount / 2, 12), 2)
                || (!inSleepWindowBins.isEmpty && inSleepWindowBins.allSatisfy { $0.isHistoricalAuthoritative != false } && whoopOvernightRrBinsCount >= 12)

            // Decoupled WHOOP Nocturnal RHR (uses exact >= 50% bin overlap with SWS blocks — zero post-SWS bleed!):
            // Only scopes RHR to SWS when SWS contains >= 4 valid HR bins (>= 20 min); otherwise takes
            // the stable lower-half (P20–P50) of WHOOP `asleepBins` / `inSleepWindowBins` (>= 3 bins)!
            let swsHrVals: [Double] = {
                guard hrvMethod == .whoop, !swsBlocksChrono.isEmpty else { return [] }
                return asleepBins
                    .filter { b in
                        swsBlocksChrono.contains(where: { binOverlapSeconds(b, start: $0.startEpochSec, end: $0.endEpochSec) >= 150 })
                    }
                    .map(\.avgHrBpm)
                    .filter { (30.0...120.0).contains($0) }
            }()
            let asleepHrVals = asleepBins.map(\.avgHrBpm).filter { (30.0...120.0).contains($0) }.sorted()
            let windowHrVals = inSleepWindowBins.map(\.avgHrBpm).filter { (30.0...120.0).contains($0) }.sorted()
            if swsHrVals.count >= 4 {
                whoopMeasuredOvernightRhr = WhoopPhysiologyEngine.robustMedian(swsHrVals)
            } else if asleepHrVals.count >= 3 {
                // Lower stable autonomic band (P20..P50) correlates r > 0.97 with WHOOP SWS RHR
                let lo = Int(Double(asleepHrVals.count - 1) * 0.20)
                let hi = max(lo, Int(Double(asleepHrVals.count - 1) * 0.50))
                whoopMeasuredOvernightRhr = WhoopPhysiologyEngine.robustMedian(Array(asleepHrVals[lo...hi]))
            } else if windowHrVals.count >= 3 {
                let lo = Int(Double(windowHrVals.count - 1) * 0.15)
                let hi = max(lo, Int(Double(windowHrVals.count - 1) * 0.45))
                whoopMeasuredOvernightRhr = WhoopPhysiologyEngine.robustMedian(Array(windowHrVals[lo...hi]))
            }

            let preferWhoopOvernight: Bool = {
                switch activeNightMode {
                case .autoBestOfBoth, .whoopPrimary:
                    return true
                case .appleWatchPrimary:
                    return d.watchBaselineHrvMs == nil
                }
            }()

            if preferWhoopOvernight, let fusedHrv = whoopMeasuredOvernightHrv {
                d.hrvMs = fusedHrv
                d.hrvSampleCount = chosenHrvSampleCount
                d.hrvSourceDeviceLabel = "\(deviceLabel) BLE"
                if chosenWatchSleep {
                    if usedLastSwsBlock {
                        d.hrvMethodLabel = "RMSSD · \(deviceLabel) + \(secondaryShortLabel) (WHOOP SWS)"
                    } else if usedAllSwsBlocks {
                        d.hrvMethodLabel = "RMSSD · \(deviceLabel) + \(secondaryShortLabel) (SWS ponderado)"
                    } else {
                        d.hrvMethodLabel = "RMSSD · \(deviceLabel) + \(secondaryShortLabel) (Sueño)"
                    }
                } else {
                    d.hrvMethodLabel = usedLastSwsBlock ? "RMSSD · \(deviceLabel) (WHOOP SWS)" : "RMSSD · \(deviceLabel) BLE"
                }
                usedWhoopData = true
            } else if let wHrv = d.watchBaselineHrvMs {
                hrvCascadeLevel = 5
                d.hrvMs = wHrv
                d.hrvMethodLabel = d.watchBaselineHrvLabel
                d.hrvSampleCount = d.watchBaselineHrvSampleCount
                d.hrvSourceDeviceLabel = secondaryDeviceLabel
            }

            let preferWhoopRhr = (activeNightMode != .appleWatchPrimary) || (d.watchBaselineRhrBpm == nil)
            if preferWhoopRhr, let fusedRhr = whoopMeasuredOvernightRhr {
                // Apply learned Watch-minus-WHOOP anatomical bias strictly on Watch-off nights when in Watch-primary mode
                let biasAdj = (activeNightMode == .appleWatchPrimary && !chosenWatchSleep && d.watchBaselineRhrBpm == nil) ? whoopRhrBiasOffsetBpm : 0.0
                d.restingHrBpm = AppleHealthExportImporter.round1(min(max(fusedRhr + biasAdj, 28.0), 120.0))
                usedWhoopData = true
            } else if activeNightMode == .appleWatchPrimary, let wRhr = d.watchBaselineRhrBpm {
                d.restingHrBpm = wRhr
            }

            // Capture overnight frequency-domain LF/HF ratio & nocturnal HR Recovery Slope
            let overnightLfHfs = inSleepWindowBins.compactMap(\.lfHfRatio).filter { (0.05...20.0).contains($0) }
            if overnightLfHfs.count >= 3, let medLfHf = WhoopPhysiologyEngine.robustMedian(overnightLfHfs) {
                d.overnightLfHfRatio = ((medLfHf * 100.0).rounded() / 100.0)
            }

            // Sleep Screen Per-Vital Source Assignment (Bloque 5):
            // - FC & VFC overnight curves come from WHOOP whenever WHOOP owns overnight HRV/RHR (never losing to Watch just because Watch has >96 raw points!).
            // - Stages, duration, Respiratory Rate (FR) & Blood Oxygen (SpO2) stay 100% Apple Watch (WHOOP RSA fallback only when Watch lacks FR).
            if var sess = d.sleepSession {
                let whoopHrvPts = inSleepWindowBins.compactMap { b -> TimedBiometricPoint? in
                    guard let rm = b.rmssdMs else { return nil }
                    return TimedBiometricPoint(minuteOfDay: b.minuteOfDay, value: AppleHealthExportImporter.round1(rm), epochSec: b.epochSec)
                }
                let whoopHrPts = inSleepWindowBins.filter { $0.avgHrBpm >= 28.0 }.map {
                    TimedBiometricPoint(minuteOfDay: $0.minuteOfDay, value: AppleHealthExportImporter.round1($0.avgHrBpm), epochSec: $0.epochSec)
                }

                // Preserve Apple Watch HR & HRV overnight curves for optional visual overlay comparison in SleepSessionDetailScreen
                if let watchHrvRef = watchRaw?.sleepSession?.sleepHrvSamples, !watchHrvRef.isEmpty {
                    sess.watchComparisonHrvSamples = watchHrvRef
                } else if sess.sleepHrvSourceLabel?.uppercased().contains("WHOOP") != true, !sess.sleepHrvSamples.isEmpty {
                    sess.watchComparisonHrvSamples = sess.sleepHrvSamples
                }
                if let watchHrRef = watchRaw?.sleepSession?.sleepHrSamples, !watchHrRef.isEmpty {
                    sess.watchComparisonHrSamples = watchHrRef
                } else if sess.sleepHrSourceLabel?.uppercased().contains("WHOOP") != true, !sess.sleepHrSamples.isEmpty {
                    sess.watchComparisonHrSamples = sess.sleepHrSamples
                }

                let hkNonWhoopLabel: String = {
                    if let prim = watchRaw?.primaryWearableSourceLabel, !prim.isEmpty { return prim }
                    if let ss = sess.sourceName, !ss.isEmpty, !ss.uppercased().contains("WHOOP") { return ss }
                    return "Apple Watch"
                }()

                if whoopHrvPts.count >= 2 && (preferWhoopOvernight || sess.sleepHrvSamples.isEmpty) {
                    sess.sleepHrvSamples = whoopHrvPts
                    sess.sleepHrvSourceLabel = "\(deviceLabel) BLE"
                    usedWhoopData = true
                } else if !sess.sleepHrvSamples.isEmpty {
                    sess.sleepHrvSourceLabel = hkNonWhoopLabel
                }

                if whoopHrPts.count >= 4 && (preferWhoopRhr || sess.sleepHrSamples.isEmpty) {
                    sess.sleepHrSamples = whoopHrPts
                    sess.sleepHrSourceLabel = "\(deviceLabel) BLE"
                    usedWhoopData = true
                    // Keep HR Dip % and nocturnal recovery slope aligned with WHOOP's HR curve
                    if let refDay = daytimeHrRef, refDay > 35.0 {
                        let meanSleepHr = whoopHrPts.map(\.value).reduce(0.0, +) / Double(whoopHrPts.count)
                        if meanSleepHr > 25.0 {
                            sess.hrDipPct = AppleHealthExportImporter.round1(max(-10.0, min(40.0, (refDay - meanSleepHr) / refDay * 100.0)))
                        }
                    }
                    if let slopeRes = WhoopPhysiologyEngine.computeNocturnalRecoverySlope(
                        hrSamples: whoopHrPts,
                        sleepStartEpoch: sEp,
                        sleepEndEpoch: eEp,
                        calendar: calendar
                    ) {
                        sess.recoverySlopeBpmPerHour = slopeRes.slopeBpmPerHour
                        sess.nadirMinuteOfDay = slopeRes.nadirMinuteOfDay
                    }
                } else if !sess.sleepHrSamples.isEmpty {
                    sess.sleepHrSourceLabel = hkNonWhoopLabel
                    if sess.recoverySlopeBpmPerHour == nil,
                       let slopeRes = WhoopPhysiologyEngine.computeNocturnalRecoverySlope(
                        hrSamples: sess.sleepHrSamples,
                        sleepStartEpoch: sEp,
                        sleepEndEpoch: eEp,
                        calendar: calendar
                       ) {
                        sess.recoverySlopeBpmPerHour = slopeRes.slopeBpmPerHour
                        sess.nadirMinuteOfDay = slopeRes.nadirMinuteOfDay
                    }
                }

                // Preserve HealthKit (Apple Watch or Amazfit Helio Strap) FR & SpO2 overnight curves unconditionally (even when WHOOP owns sleep)
                if sess.sleepRespSamples.isEmpty, let watchResp = watchRaw?.sleepSession?.sleepRespSamples, !watchResp.isEmpty {
                    sess.sleepRespSamples = watchResp
                }
                if !sess.sleepRespSamples.isEmpty {
                    if let curSrc = sess.sleepRespSourceLabel, curSrc.contains("WHOOP") {
                        // Keep WHOOP RSA label when samples already came from WHOOP
                    } else {
                        sess.sleepRespSourceLabel = hkNonWhoopLabel
                    }
                } else {
                    let whoopRsaPts = inSleepWindowBins.compactMap { b -> TimedBiometricPoint? in
                        guard let rsa = b.rsaRespRpm, (8.5...24.5).contains(rsa) else { return nil }
                        return TimedBiometricPoint(minuteOfDay: b.minuteOfDay, value: AppleHealthExportImporter.round1(rsa), epochSec: b.epochSec)
                    }
                    if whoopRsaPts.count >= 3 {
                        sess.sleepRespSamples = whoopRsaPts
                        sess.sleepRespSourceLabel = "\(deviceLabel) RSA"
                    }
                }

                if sess.sleepSpo2Samples.isEmpty, let watchSpo2 = watchRaw?.sleepSession?.sleepSpo2Samples, !watchSpo2.isEmpty {
                    sess.sleepSpo2Samples = watchSpo2
                }
                if !sess.sleepSpo2Samples.isEmpty {
                    sess.sleepSpo2SourceLabel = hkNonWhoopLabel
                }

                d.sleepSession = sess
            }

            // ── B2. DETERMINISTIC MORNING BIOMETRIC LOCK (0.0 ms DAYTIME DRIFT GUARANTEE)
            func appendAudit(prev: Double?, next: Double, source: String, reason: String) {
                let entry = HrvAuditEvent(
                    id: "\(iso)_\(Int(nowEpoch))_\(auditTrail.count)",
                    timestampEpoch: nowEpoch,
                    previousHrvMs: prev,
                    newHrvMs: next,
                    sourceLabel: source,
                    reason: reason
                )
                if let last = auditTrail.last,
                   abs(last.newHrvMs - next) < 0.05 && last.reason == reason {
                    return
                }
                auditTrail.append(entry)
                if auditTrail.count > 6 {
                    auditTrail = Array(auditTrail.suffix(6))
                }
            }

            func makeCandidateLock(isFinal: Bool) -> MorningBiometricLock? {
                guard let hVal = d.hrvMs, hVal > 2.0 else { return nil }
                let rhrSrcStr = (preferWhoopRhr && whoopMeasuredOvernightRhr != nil)
                    ? "\(deviceLabel) BLE"
                    : (d.watchBaselineRhrBpm != nil ? "Apple Watch" : nil)
                return MorningBiometricLock(
                    hrvMs: hVal,
                    hrvMethodLabel: d.hrvMethodLabel,
                    hrvSampleCount: d.hrvSampleCount,
                    hrvSourceDeviceLabel: d.hrvSourceDeviceLabel,
                    hrvCascadeLevel: hrvCascadeLevel,
                    rhrBpm: d.restingHrBpm,
                    rhrSourceLabel: rhrSrcStr,
                    sleepStartEpoch: sEp,
                    sleepEndEpoch: eEp,
                    sleepSourceLabel: d.sleepSourceLabel,
                    whoopNightCoveragePct: d.whoopNightCoveragePct,
                    whoopOvernightRrBins: whoopOvernightRrBinsCount,
                    hasAuthoritativeWhoopHistory: hasAuthWhoopOvernight,
                    hasPrimaryWatchSleep: chosenWatchSleep,
                    isFinal: isFinal,
                    lockedAtEpoch: nowEpoch,
                    fusionModeAtLock: activeNightMode.rawValue,
                    hrvMethodAtLock: hrvMethod.rawValue,
                    lockedSleepHrSamples: d.sleepSession?.sleepHrSamples,
                    lockedSleepHrvSamples: d.sleepSession?.sleepHrvSamples,
                    lockedSleepHrSourceLabel: d.sleepSession?.sleepHrSourceLabel,
                    lockedSleepHrvSourceLabel: d.sleepSession?.sleepHrvSourceLabel,
                    asleepMinutesAtLock: d.asleepMinutes,
                    lockedHrDipPct: d.sleepSession?.hrDipPct,
                    lockedRecoverySlopeBpmPerHour: d.sleepSession?.recoverySlopeBpmPerHour,
                    lockedNadirMinuteOfDay: d.sleepSession?.nadirMinuteOfDay
                )
            }

            func restoreFromLock(_ lock: MorningBiometricLock) {
                d.hrvMs = lock.hrvMs
                d.hrvMethodLabel = lock.hrvMethodLabel
                d.hrvSampleCount = lock.hrvSampleCount
                d.hrvSourceDeviceLabel = lock.hrvSourceDeviceLabel
                hrvCascadeLevel = lock.hrvCascadeLevel
                if let lockedRhr = lock.rhrBpm {
                    d.restingHrBpm = lockedRhr
                }
                if let cov = lock.whoopNightCoveragePct {
                    d.whoopNightCoveragePct = cov
                }
                whoopOvernightRrBinsCount = max(whoopOvernightRrBinsCount, lock.whoopOvernightRrBins)
                if lock.hrvSourceDeviceLabel?.uppercased().contains("WHOOP") == true {
                    usedWhoopData = true
                    whoopMeasuredOvernightHrv = lock.hrvMs
                }
                if lock.rhrSourceLabel?.uppercased().contains("WHOOP") == true, let lr = lock.rhrBpm {
                    whoopMeasuredOvernightRhr = lr
                }
                if var sess = d.sleepSession {
                    if let lHr = lock.lockedSleepHrSamples, !lHr.isEmpty {
                        sess.sleepHrSamples = lHr
                        sess.sleepHrSourceLabel = lock.lockedSleepHrSourceLabel ?? sess.sleepHrSourceLabel
                    }
                    if let lHrv = lock.lockedSleepHrvSamples, !lHrv.isEmpty {
                        sess.sleepHrvSamples = lHrv
                        sess.sleepHrvSourceLabel = lock.lockedSleepHrvSourceLabel ?? sess.sleepHrvSourceLabel
                    }
                    if let lDip = lock.lockedHrDipPct {
                        sess.hrDipPct = lDip
                    }
                    if let lSlope = lock.lockedRecoverySlopeBpmPerHour {
                        sess.recoverySlopeBpmPerHour = lSlope
                    }
                    if let lNadir = lock.lockedNadirMinuteOfDay {
                        sess.nadirMinuteOfDay = lNadir
                    }
                    d.sleepSession = sess
                }
                resolvedMorningLock = lock
            }

            let offloadBlockingThisNight = isWhoopOffloadInFlight && isEvaluatingToday
            let wakeSettled = nowEpoch >= Double(eEp) + 15.0 * 60.0
            let liveWhoopSettled = nowEpoch >= Double(eEp) + 90.0 * 60.0
            let watchOffSettled = nowEpoch >= Double(eEp) + 120.0 * 60.0
            let morningDeadlineSettled = !isEvaluatingToday || nowEpoch >= Double(eEp) + 180.0 * 60.0

            let minRequiredRrBins = max(12, min(20, expectedBins / 3))
            let whoopAuthComplete = hasAuthWhoopOvernight && covPct >= 65 && whoopOvernightRrBinsCount >= minRequiredRrBins && !offloadBlockingThisNight
            let whoopLiveComplete = !hasAuthWhoopOvernight && covPct >= 75 && whoopOvernightRrBinsCount >= minRequiredRrBins && liveWhoopSettled && !offloadBlockingThisNight
            let whoopNightComplete = whoopAuthComplete || whoopLiveComplete
            let usedWhoopForHrv = (whoopMeasuredOvernightHrv != nil) && preferWhoopOvernight

            let candidateCanFinalize: Bool = {
                guard d.hrvMs != nil else { return false }
                guard !offloadBlockingThisNight else { return false }
                if usedWhoopForHrv {
                    if activeNightMode == .whoopPrimary {
                        return (whoopNightComplete && wakeSettled) || morningDeadlineSettled
                    }
                    // `.autoBestOfBoth`: finalize once Watch sleep + complete WHOOP overnight are both present,
                    // after 2h on a Watch-off night with complete WHOOP, or at the 3h morning settle deadline / past days.
                    if chosenWatchSleep {
                        return (whoopNightComplete && wakeSettled) || morningDeadlineSettled
                    }
                    return (whoopNightComplete && watchOffSettled) || morningDeadlineSettled
                } else if preferWhoopOvernight && chosenWatchSleep {
                    // Watch-only night on a day where WHOOP was worn only during daytime (L5 fallback):
                    // finalize after 2h post-wake or on past days so Watch-only nights NEVER stay stuck in Provisional!
                    // (`upgradeWhoopFirstArrival` still allows a clean single upgrade if WHOOP overnight arrives later.)
                    return watchOffSettled || !isEvaluatingToday
                } else {
                    return (chosenWatchSleep && wakeSettled) || morningDeadlineSettled
                }
            }()

            let lockCompatible = !bypassMorningLock
                && existingMorningLock != nil
                && existingMorningLock!.hrvMethodAtLock == hrvMethod.rawValue
                && existingMorningLock!.fusionModeAtLock == activeNightMode.rawValue

            if lockCompatible, var prevLock = existingMorningLock {
                // Only genuine first-time sensor arrivals can upgrade an existing lock (preserves WHOOP<->Watch commutativity!).
                let upgradeWhoopFirstArrival = (prevLock.hrvCascadeLevel == 5 || prevLock.whoopOvernightRrBins == 0)
                    && preferWhoopOvernight
                    && whoopMeasuredOvernightHrv != nil
                    && whoopOvernightRrBinsCount >= 2
                // Single-shot authoritative upgrade if a night sealed via live BLE / deadline later receives full flash history!
                let upgradeAuthoritativeWhoopFirstArrival = !prevLock.hasAuthoritativeWhoopHistory
                    && hasAuthWhoopOvernight
                    && preferWhoopOvernight
                    && whoopMeasuredOvernightHrv != nil
                    && whoopOvernightRrBinsCount >= minRequiredRrBins
                    && covPct >= max(prevLock.whoopNightCoveragePct ?? 0, 65)
                    && !offloadBlockingThisNight
                let upgradeWatchSleepFirstArrival = !prevLock.hasPrimaryWatchSleep
                    && chosenWatchSleep
                    && activeNightMode == .autoBestOfBoth
                // Legitimate segmented / extended morning sleep (e.g. woke briefly at 06:30 then slept again 07:00–08:30):
                // allow reopen ONLY when primary sleep end extended >= 25 min AND total asleep duration rose >= 20 min.
                let prevSleepEnd = prevLock.sleepEndEpoch ?? 0
                let prevAsleepMin = prevLock.asleepMinutesAtLock ?? 0
                let curAsleepMin = d.asleepMinutes ?? 0
                let upgradeExtendedSleep = prevSleepEnd > 0
                    && eEp >= prevSleepEnd + 25 * 60
                    && curAsleepMin >= prevAsleepMin + 20
                    && (chosenWatchSleep || !prevLock.hasPrimaryWatchSleep)

                if prevLock.isFinal {
                    if upgradeWhoopFirstArrival || upgradeAuthoritativeWhoopFirstArrival || upgradeWatchSleepFirstArrival || upgradeExtendedSleep {
                        let reason: String = {
                            if upgradeExtendedSleep {
                                let hhmm = AppFormatters.hhmmString(from: Date(timeIntervalSince1970: Double(eEp)), calendar: calendar)
                                return "Sueño extendido hasta \(hhmm)"
                            }
                            if upgradeWhoopFirstArrival {
                                return "Llegaron datos R-R nocturnos \(deviceLabel)"
                            }
                            if upgradeAuthoritativeWhoopFirstArrival {
                                return "Llegó historial definitivo \(deviceLabel) (\(covPct)%)"
                            }
                            return "Llegó sueño completo de Apple Watch"
                        }()
                        if let nextHrv = d.hrvMs, abs(nextHrv - prevLock.hrvMs) >= 0.05 {
                            appendAudit(prev: prevLock.hrvMs, next: nextHrv, source: d.hrvSourceDeviceLabel ?? deviceLabel, reason: reason)
                        }
                        resolvedMorningLock = makeCandidateLock(isFinal: candidateCanFinalize) ?? prevLock
                    } else {
                        // FINAL LOCK: 100% immutable against all daytime syncs, HealthKit pings, BLE drops & naps!
                        restoreFromLock(prevLock)
                    }
                } else {
                    // PROVISIONAL LOCK: hold steady while WHOOP offload is still streaming for today; otherwise allow ONLY strict quality upgrades!
                    let upgradeWhoopOffload = !offloadBlockingThisNight && (
                        whoopOvernightRrBinsCount >= max(prevLock.whoopOvernightRrBins + 6, minRequiredRrBins)
                        || (covPct >= (prevLock.whoopNightCoveragePct ?? 0) + 15 && whoopOvernightRrBinsCount > prevLock.whoopOvernightRrBins)
                        || (!prevLock.hasAuthoritativeWhoopHistory && hasAuthWhoopOvernight && whoopOvernightRrBinsCount >= minRequiredRrBins)
                    )
                    if !offloadBlockingThisNight && (upgradeWhoopFirstArrival || upgradeWatchSleepFirstArrival || upgradeExtendedSleep || upgradeWhoopOffload) {
                        let reason: String = {
                            if upgradeExtendedSleep {
                                let hhmm = AppFormatters.hhmmString(from: Date(timeIntervalSince1970: Double(eEp)), calendar: calendar)
                                return "Sueño extendido hasta \(hhmm)"
                            }
                            if upgradeWatchSleepFirstArrival { return "Llegó sueño completo de Apple Watch" }
                            if upgradeWhoopFirstArrival { return "Llegaron datos R-R nocturnos \(deviceLabel)" }
                            return "Descarga nocturna \(deviceLabel) completada (\(covPct)%)"
                        }()
                        if let nextHrv = d.hrvMs, abs(nextHrv - prevLock.hrvMs) >= 0.05 {
                            appendAudit(prev: prevLock.hrvMs, next: nextHrv, source: d.hrvSourceDeviceLabel ?? deviceLabel, reason: reason)
                        }
                        resolvedMorningLock = makeCandidateLock(isFinal: candidateCanFinalize) ?? prevLock
                    } else {
                        // No strict upgrade -> preserve provisional value verbatim (0.0 ms drift) & promote to Final once settled!
                        if candidateCanFinalize && !prevLock.isFinal {
                            prevLock.isFinal = true
                            prevLock.lockedAtEpoch = nowEpoch
                        }
                        restoreFromLock(prevLock)
                    }
                }
            } else if let freshLock = makeCandidateLock(isFinal: candidateCanFinalize) {
                resolvedMorningLock = freshLock
                let initialReason = freshLock.isFinal
                    ? "Lectura matinal definitiva (\(covPct)% noche)"
                    : "Lectura provisional (\(covPct)% noche)"
                if let prevH = existingMorningLock?.hrvMs, abs(prevH - freshLock.hrvMs) >= 0.05 {
                    appendAudit(prev: prevH, next: freshLock.hrvMs, source: freshLock.hrvSourceDeviceLabel ?? deviceLabel, reason: "Recálculo por cambio de configuración")
                } else if auditTrail.isEmpty {
                    appendAudit(prev: nil, next: freshLock.hrvMs, source: freshLock.hrvSourceDeviceLabel ?? deviceLabel, reason: initialReason)
                }
            }

            d.morningLock = resolvedMorningLock
            if !auditTrail.isEmpty {
                d.hrvAuditEvents = auditTrail
            }

            // ── C. OVERNIGHT VITALS FALLBACK (RSA Respiratory Rate & Per-Device / Watch-Calibrated Skin Temp Delta)
            if d.sleepSession?.sleepRespSourceLabel?.contains("WHOOP") == true {
                whoopContributedVital = true
            }
            if d.respRateRpm == nil {
                let rsaVals = inSleepWindowBins.compactMap(\.rsaRespRpm).filter { (8.5...24.5).contains($0) }
                if rsaVals.count >= 3, let medRsa = WhoopPhysiologyEngine.robustMedian(rsaVals) {
                    d.respRateRpm = AppleHealthExportImporter.round1(medRsa)
                    usedWhoopData = true
                    whoopContributedVital = true
                }
            }

            if d.wristTempDeltaC == nil && d.wristTempAbsoluteC == nil {
                let tempRaws = inSleepWindowBins.compactMap(\.skinTempRawMedian)
                let fallbackBaseRaw: Double? = (deviceFamily == .whoop5)
                    ? priorWhoopSkinTempRawBaseline
                    : (priorWhoopSkinTempRawBaseline ?? whoop4AnchorRaw)
                if tempRaws.count >= 3, let baselineRaw = fallbackBaseRaw {
                    let sortedR = tempRaws.sorted()
                    let nightRaw = Double(sortedR[sortedR.count / 2])
                    let delta: Double
                    if deviceFamily == .whoop4, let calSlope = whoop4TempSlopeCPerRaw, calSlope > 0 {
                        delta = (nightRaw - baselineRaw) * calSlope
                    } else {
                        let nightC = skinTempCelsius(raw: Int(nightRaw.rounded()), family: deviceFamily, anchorRaw: whoop4AnchorRaw)
                        let baseC = skinTempCelsius(raw: Int(baselineRaw.rounded()), family: deviceFamily, anchorRaw: whoop4AnchorRaw)
                        delta = nightC - baseC
                    }
                    if abs(delta) <= 4.0 {
                        d.wristTempDeltaC = AppleHealthExportImporter.round1(delta)
                        usedWhoopData = true
                        whoopContributedVital = true
                    }
                }
            }
        }

        let sleepSpanClosed: ClosedRange<Int64>? = (sleepStartEp != nil && sleepEndEp != nil && sleepEndEp! > sleepStartEp!)
            ? (sleepStartEp!...sleepEndEp!)
            : nil

        // Daytime awake mean HR fallback from WHOOP if Watch daytime mean is missing
        if d.liveHrBpm == nil {
            let awakeHrs = dayBins.compactMap { b -> Double? in
                guard b.avgHrBpm >= 35.0, (b.offWristSec ?? 0) < 180 else { return nil }
                if let sp = sleepSpanClosed, sp.contains(b.epochSec) { return nil }
                return b.avgHrBpm
            }
            if awakeHrs.count >= 3 {
                d.liveHrBpm = Int((awakeHrs.reduce(0, +) / Double(awakeHrs.count)).rounded())
                usedWhoopData = true
            }
        }

        // ── D. WORKOUTS: Heal Watch Partial Dropouts + Auto-Detect WHOOP-Only Workouts (1 Hz Histogram Zones!)
        let rhrRef = d.restingHrBpm ?? restingHrHint

        if !dayBins.isEmpty {
            var updatedWorkouts = d.workouts.map { w in
                enrichWorkoutWithWhoop(workout: w, bins: dayBins, rhrRef: rhrRef, maxHr: maxHr, profile: profile)
            }
            let whoopOnlyWorkouts: [EffortEventItem] = (autoWhoopWorkoutDetectionEnabled && !isWhoopOffloadInFlight)
                ? detectStandaloneWhoopWorkouts(
                    dateIso: iso,
                    bins: dayBins,
                    existingWorkouts: updatedWorkouts,
                    sleepSpan: sleepSpanClosed,
                    rhrRef: rhrRef,
                    maxHr: maxHr,
                    profile: profile,
                    deviceLabel: deviceLabel,
                    healthKitIntradayHr: healthKitIntradayHr,
                    stepBuckets5m: stepBuckets5m,
                    calendar: calendar
                )
                : []
            if !whoopOnlyWorkouts.isEmpty {
                updatedWorkouts.append(contentsOf: whoopOnlyWorkouts)
                updatedWorkouts.sort { ($0.startEpochSec ?? 0) < ($1.startEpochSec ?? 0) }
                usedWhoopData = true
            }
            d.workouts = updatedWorkouts
            // Propagate Bevel-style peak-anchored workout HRR into day.hrRecoveryBpm
            if let bestPeakWorkoutHrr = updatedWorkouts
                .compactMap({ wk -> (peak: Int, hrr: Double)? in
                    guard let hrr = wk.hrRecovery1MinBpm, hrr >= 4.0 else { return nil }
                    return (wk.hrRecoveryPeakHrBpm ?? wk.maxHrBpm ?? 0, hrr)
                })
                .max(by: { lhs, rhs in
                    if abs(lhs.peak - rhs.peak) >= 2 { return lhs.peak < rhs.peak }
                    return lhs.hrr < rhs.hrr
                }) {
                d.hrRecoveryBpm = AppleHealthExportImporter.round1(bestPeakWorkoutHrr.hrr)
            }

            // M1 Multi-Sensor Daytime Nap Detection (preserves user confirmed/dismissed/manual decisions!)
            let reconciledNaps = NapDetectionEngine.detectAndReconcileNaps(
                dateIso: iso,
                watchRaw: watchRaw,
                whoopDayBins: dayBins,
                primarySleepStartEpoch: sleepStartEp,
                primarySleepEndEpoch: sleepEndEp,
                workouts: d.workouts,
                restingHrHint: rhrRef,
                daytimeHrRef: daytimeHrRef,
                existingNaps: d.napSessions ?? [],
                autoDetectionEnabled: autoNapDetectionEnabled,
                requireConfirmation: requireNapConfirmation,
                calendar: calendar
            )
            if !reconciledNaps.isEmpty {
                d.napSessions = reconciledNaps
                let confirmedNaps = reconciledNaps.filter { $0.status == .confirmed }
                if !confirmedNaps.isEmpty {
                    d.detectedNapMinutes = confirmedNaps.reduce(0) { $0 + $1.durationMinutes }
                    d.detectedNapSpans = confirmedNaps.map {
                        SleepStageBlock(id: "nap_\($0.id)", stage: .core, startEpochSec: $0.startEpochSec, endEpochSec: $0.endEpochSec)
                    }
                    if confirmedNaps.contains(where: { $0.source == .whoopBLE || $0.source == .dualFusion }) {
                        usedWhoopData = true
                    }
                } else {
                    d.detectedNapMinutes = nil
                    d.detectedNapSpans = nil
                }
            }

            // Reconcile daily HR zones Z0..Z5 idempotently across simultaneous & mixed days:
            // exact workout seconds (Watch + WHOOP) + validated awake residual WHOOP 1 Hz histogram + Watch residual bins!
            // Cross-checks WHOOP against concurrent Apple Watch HR so loose-strap optical spikes (e.g. 155 vs 90 bpm)
            // and nocturnal optical glitches can NEVER inflate daily Effort on rest days.
            var coveredSpans: [ClosedRange<Int64>] = excludedWorkoutSpans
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

            // Build 5-min Apple Watch HR map for concurrent optical-spike cross-validation & `.appleWatchPrimary` precedence
            var watchBinHrAccum: [Int: (sum: Double, count: Int)] = [:]
            for (_, mod, bpm) in healthKitIntradayHr where (30.0...235.0).contains(bpm) {
                let bIdx = min(max(mod / 5, 0), 287)
                var cur = watchBinHrAccum[bIdx] ?? (0.0, 0)
                cur.sum += bpm
                cur.count += 1
                watchBinHrAccum[bIdx] = cur
            }
            var watchBinAvgHr: [Int: Double] = [:]
            for (k, v) in watchBinHrAccum where v.count > 0 {
                watchBinAvgHr[k] = v.sum / Double(v.count)
            }

            let hrrDenom = max(maxHr - rhrRef, 40.0)
            let residualWhoopBins = dayBins.filter { b in
                guard b.avgHrBpm >= 35.0,
                      (b.offWristSec ?? 0) < 60,
                      (b.meanSignalQuality ?? 300) > 250 else { return false }
                if let sp = sleepSpanClosed, sp.contains(b.epochSec) { return false }
                guard !coveredSpans.contains(where: { $0.contains(b.epochSec) }) else { return false }
                let bIdx = min(max(b.minuteOfDay / 5, 0), 287)
                if let watchHr = watchBinAvgHr[bIdx] {
                    if fusionMode == .appleWatchPrimary { return false }
                    // Reject loose-strap WHOOP optical spikes contradicting concurrent Apple Watch HR (>= +22 bpm)
                    if b.avgHrBpm - watchHr >= 22.0 { return false }
                }
                return ((b.avgHrBpm - rhrRef) / hrrDenom) >= 0.34
            }
            // Accumulate WHOOP residual zone seconds while suppressing isolated single-bin optical blips
            // (allow adjacent sustained walking/stairs bins >= 25s while rejecting lone <45s single-bin spikes!)
            let residualBinIdxSet = Set(residualWhoopBins.map { min(max($0.minuteOfDay / 5, 0), 287) })
            var residualWhoopSec6 = [0, 0, 0, 0, 0, 0]
            var acceptedWhoopZoneBins = Set<Int>()
            for b in residualWhoopBins {
                let binSec6 = karvonenZoneSeconds6(from: [b], rhrRef: rhrRef, maxHr: maxHr)
                let activeSec = binSec6[1] + binSec6[2] + binSec6[3] + binSec6[4] + binSec6[5]
                let bIdx = min(max(b.minuteOfDay / 5, 0), 287)
                let hasAdjacentActivity = residualBinIdxSet.contains(bIdx - 1) || residualBinIdxSet.contains(bIdx + 1)
                let minActiveThreshold = hasAdjacentActivity ? 25 : 45
                residualWhoopSec6[0] += binSec6[0]
                if activeSec >= minActiveThreshold {
                    for i in 1..<6 { residualWhoopSec6[i] += binSec6[i] }
                    acceptedWhoopZoneBins.insert(bIdx)
                } else if binSec6[0] > 0 {
                    acceptedWhoopZoneBins.insert(bIdx)
                }
            }
            let existingActive5 = (0..<5).map { $0 < d.hrZoneMinutes.count ? max(d.hrZoneMinutes[$0], 0) : 0 }
            let existingZoneTotal = existingActive5.reduce(0, +)

            if !healthKitIntradayHr.isEmpty {
                // Full-fidelity mixed-day union: workouts + validated WHOOP residual + Watch residual where Watch owns the bin.
                // Note: `healthKitIntradayHr` comes from 5-min averaged bins (`intradayHr5m`), so integrate per 5-min bin
                // cleanly (instead of capping each 300s bin down to 45s!) and never let a Z0-only sum wipe real Watch Z1..Z5!
                let watchOnlyResidualBins: [(binIdx: Int, bpm: Double)] = {
                    var byBin: [Int: (sum: Double, count: Int)] = [:]
                    for (ep, mod, bpm) in healthKitIntradayHr where (30.0...235.0).contains(bpm) {
                        if let sp = sleepSpanClosed, sp.contains(ep) { continue }
                        let binIdx = min(max(mod / 5, 0), 287)
                        if fusionMode != .appleWatchPrimary && acceptedWhoopZoneBins.contains(binIdx) {
                            continue
                        }
                        if coveredSpans.contains(where: { $0.contains(ep) }) { continue }
                        var acc = byBin[binIdx] ?? (0.0, 0)
                        acc.sum += bpm
                        acc.count += 1
                        byBin[binIdx] = acc
                    }
                    return byBin.keys.sorted().compactMap { idx -> (Int, Double)? in
                        guard let v = byBin[idx], v.count > 0 else { return nil }
                        return (idx, v.sum / Double(v.count))
                    }
                }()
                let watchOnlySec6 = integrateFiveMinWatchResidualZoneSeconds6(
                    watchBins: watchOnlyResidualBins,
                    rhrRef: rhrRef,
                    maxHr: maxHr
                )
                var dailyZones6 = [0, 0, 0, 0, 0, 0]
                for i in 0..<6 {
                    dailyZones6[i] = Int((Double(exactSec6[i] + residualWhoopSec6[i] + watchOnlySec6[i]) / 60.0).rounded())
                }
                let mergedZ0 = max(dailyZones6[0], d.hrZone0Minutes ?? 0)
                let mergedActive5: [Int] = (0..<5).map { idx in
                    if fusionMode == .appleWatchPrimary {
                        return max(existingActive5[idx], dailyZones6[idx + 1])
                    }
                    // When Watch already computed dense raw Z1..Z5 outside WHOOP bins, preserve whichever is higher per zone
                    // unless every active bin was owned by WHOOP (so Watch-only raw Z1..Z5 is never erased by 5-min compression!)
                    return max(dailyZones6[idx + 1], existingActive5[idx])
                }
                if mergedZ0 > (d.hrZone0Minutes ?? 0) || mergedActive5 != existingActive5 || dailyZones6.reduce(0, +) > 0 {
                    d.hrZone0Minutes = mergedZ0 > 0 ? mergedZ0 : d.hrZone0Minutes
                    d.hrZoneMinutes = mergedActive5
                    usedWhoopData = true
                }
            } else {
                // Offline WHOOP-after-HealthKit pass: preserve Watch-only morning zones while merging Watch-off WHOOP activity & new WHOOP workouts idempotently!
                var whoopCombined6 = [0, 0, 0, 0, 0, 0]
                for i in 0..<6 {
                    whoopCombined6[i] = Int((Double(exactSec6[i] + residualWhoopSec6[i]) / 60.0).rounded())
                }
                let alreadyFusedZones = (d.stressSourceLabel?.contains("WHOOP") == true)
                if existingZoneTotal == 0 {
                    if whoopCombined6.reduce(0, +) > 0 {
                        d.hrZone0Minutes = whoopCombined6[0] > 0 ? whoopCombined6[0] : d.hrZone0Minutes
                        d.hrZoneMinutes = Array(whoopCombined6.dropFirst())
                        usedWhoopData = true
                    }
                } else {
                    let existingActive = (0..<5).map { $0 < d.hrZoneMinutes.count ? d.hrZoneMinutes[$0] : 0 }
                    var additiveExtra6 = [0, 0, 0, 0, 0, 0]
                    if !alreadyFusedZones && !d.stressSamples5m.isEmpty {
                        // First fusion onto a pure-Watch day: count strictly Watch-off WHOOP residual bins + newly added WHOOP-only workouts!
                        let watchStressBins = Set(d.stressSamples5m.map { min(max($0.minuteOfDay / 5, 0), 287) })
                        let watchOffResidualBins = residualWhoopBins.filter { !watchStressBins.contains(min(max($0.minuteOfDay / 5, 0), 287)) }
                        let watchOffResidualSec6 = karvonenZoneSeconds6(from: watchOffResidualBins, rhrRef: rhrRef, maxHr: maxHr)
                        var newWhoopWkSec6 = [0, 0, 0, 0, 0, 0]
                        for wk in whoopOnlyWorkouts {
                            if let z6 = wk.hrZoneSeconds6, z6.count == 6 {
                                for i in 0..<6 { newWhoopWkSec6[i] += max(z6[i], 0) }
                            }
                        }
                        for i in 0..<6 {
                            additiveExtra6[i] = Int((Double(watchOffResidualSec6[i] + newWhoopWkSec6[i]) / 60.0).rounded())
                        }
                    }
                    let mergedActive: [Int]
                    let mergedZ0: Int
                    if fusionMode == .appleWatchPrimary {
                        mergedActive = (0..<5).map { idx in existingActive[idx] + additiveExtra6[idx + 1] }
                        mergedZ0 = (d.hrZone0Minutes ?? 0) + additiveExtra6[0]
                    } else {
                        mergedActive = (0..<5).map { idx in
                            max(existingActive[idx] + additiveExtra6[idx + 1], whoopCombined6[idx + 1])
                        }
                        mergedZ0 = max((d.hrZone0Minutes ?? 0) + additiveExtra6[0], whoopCombined6[0])
                    }
                    if mergedActive != existingActive || mergedZ0 > (d.hrZone0Minutes ?? 0) {
                        d.hrZone0Minutes = mergedZ0 > 0 ? mergedZ0 : d.hrZone0Minutes
                        d.hrZoneMinutes = mergedActive
                        usedWhoopData = true
                    }
                }
            }
        }

        // ── E. 24/7 CONTINUOUS STRESS TIMELINE FUSION (WHOOP HR + Daytime RMSSD + Watch Steps / WHOOP Accelerometer Motion Filter)
        if !dayBins.isEmpty {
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

            // Build locomotion filter for Watch-off 5-min bins using WHOOP 5.0 steps or WHOOP 4.0 3-axis wrist gravity delta (`motionDeltaG`).
            // Seated desk/typing (<= 0.12 g) stays untouched so authentic mental stress is preserved; walking (>= 0.16 g) dampens locomotion HR lift.
            var fusedStepBuckets5m = stepBuckets5m
            for b in dayBins {
                let binIdx = min(max(b.minuteOfDay / 5, 0), 287)
                guard fusedStepBuckets5m[binIdx] == nil && activeKcalBuckets5m[binIdx] == nil else { continue }
                if let whoopSteps = b.stepDelta, whoopSteps > 0 {
                    fusedStepBuckets5m[binIdx] = whoopSteps
                } else if let motion = b.motionDeltaG, motion >= 0.16 {
                    let syntheticSteps = min(max(Int(((motion - 0.14) * 750.0).rounded()) + 80, 80), 360)
                    fusedStepBuckets5m[binIdx] = syntheticSteps
                }
            }

            let hkBinsPresent = Set(healthKitIntradayHr.map { min(max($0.1 / 5, 0), 287) })
            let whoopBinsPresent = Set(dayBins.filter { $0.avgHrBpm >= 35.0 }.map { min(max($0.minuteOfDay / 5, 0), 287) })

            var combinedHrTuples: [(Int64, Int, Double)]
            if fusionMode == .whoopPrimary {
                // Keep Watch HR strictly for WHOOP-off gaps so `.whoopPrimary` behaves symmetrically regardless of sync order
                combinedHrTuples = healthKitIntradayHr.filter { !whoopBinsPresent.contains(min(max($0.1 / 5, 0), 287)) }
            } else {
                combinedHrTuples = healthKitIntradayHr
            }
            for b in dayBins where b.avgHrBpm >= 35.0 && (b.offWristSec ?? 0) < 180 {
                let binIdx = min(max(b.minuteOfDay / 5, 0), 287)
                if fusionMode != .appleWatchPrimary || !hkBinsPresent.contains(binIdx) {
                    combinedHrTuples.append((b.epochSec, b.minuteOfDay, b.avgHrBpm))
                }
            }
            var combinedDayHrv = healthKitDaytimeHrv
            var baevskyBuckets5m: [Int: Double] = [:]
            var awakeSiValues: [Double] = []
            for b in dayBins {
                let binIdx = min(max(b.minuteOfDay / 5, 0), 287)
                if let rm = b.rmssdMs, (8.0...220.0).contains(rm) {
                    combinedDayHrv.append((b.epochSec, rm))
                }
                if let si = b.baevskySi, si > 5.0 {
                    baevskyBuckets5m[binIdx] = si
                    let inSleep = (sleepStartEp != nil && sleepEndEp != nil && b.epochSec >= sleepStartEp! && b.epochSec <= sleepEndEp!)
                    if !inSleep { awakeSiValues.append(si) }
                }
            }
            if !awakeSiValues.isEmpty, let medSi = WhoopPhysiologyEngine.robustMedian(awakeSiValues) {
                d.baevskySiMean = AppleHealthExportImporter.round1(medSi)
            }
            let daytimeP10 = WhoopPhysiologyEngine.computeDaytimeRestingHrP10(
                bins: dayBins,
                sleepStartEpoch: sleepStartEp,
                sleepEndEpoch: sleepEndEp
            )
            if let p10 = daytimeP10 {
                d.daytimeHrP10Bpm = p10
            }

            let whoopBuiltStress = AppleHealthExportImporter.buildFiveMinuteStressSamples(
                hrSamples: combinedHrTuples,
                rhrRef: rhrRef,
                maxHr: maxHr,
                hrvFactor: hrvFactor,
                sleepStartEpoch: sleepStartEp,
                sleepEndEpoch: sleepEndEp,
                workoutSpans: [],
                stepBuckets5m: fusedStepBuckets5m,
                daytimeHrvSamples: combinedDayHrv,
                daytimeLnHrvBaselineMean: daytimeLnHrvBaselineMean,
                method: hrvMethod,
                workoutLoadSpans: workoutLoadSpans,
                activeKcalBuckets5m: activeKcalBuckets5m,
                includeWorkoutStress: true,
                daytimeHrP10: daytimeP10,
                baevskySiBuckets5m: baevskyBuckets5m,
                daytimeLnHrvSigma: daytimeLnHrvSigma
            )

            if !whoopBuiltStress.isEmpty {
                if healthKitIntradayHr.isEmpty && !d.stressSamples5m.isEmpty {
                    let alreadyFusedWithWhoop = (d.stressSourceLabel?.contains("WHOOP") == true)
                    var mergedByMin: [Int: TimedBiometricPoint] = [:]
                    switch fusionMode {
                    case .whoopPrimary:
                        for p in d.stressSamples5m { mergedByMin[p.minuteOfDay] = p }
                        for p in whoopBuiltStress { mergedByMin[p.minuteOfDay] = p }
                    case .appleWatchPrimary:
                        for p in whoopBuiltStress { mergedByMin[p.minuteOfDay] = p }
                        for p in d.stressSamples5m { mergedByMin[p.minuteOfDay] = p }
                    case .autoBestOfBoth:
                        for p in d.stressSamples5m { mergedByMin[p.minuteOfDay] = p }
                        for p in whoopBuiltStress {
                            if let watchPt = mergedByMin[p.minuteOfDay] {
                                // Blend 50/50 ONCE when folding WHOOP onto a fresh pure-Watch timeline (matches HK-after-WHOOP order),
                                // while staying 100% idempotent on repeated offline fusion passes!
                                if !alreadyFusedWithWhoop {
                                    let blended = AppleHealthExportImporter.round1((watchPt.value + p.value) * 0.5)
                                    mergedByMin[p.minuteOfDay] = TimedBiometricPoint(
                                        minuteOfDay: p.minuteOfDay,
                                        value: blended,
                                        epochSec: watchPt.epochSec ?? p.epochSec,
                                        isWorkout: (watchPt.isWorkout == true || p.isWorkout == true) ? true : nil
                                    )
                                }
                            } else {
                                mergedByMin[p.minuteOfDay] = p
                            }
                        }
                    }
                    let merged = mergedByMin.keys.sorted().compactMap { mergedByMin[$0] }
                    let filledGaps = merged.count > d.stressSamples5m.count
                    let blendedDual = (fusionMode == .autoBestOfBoth && !alreadyFusedWithWhoop && !whoopBuiltStress.isEmpty)
                    d.stressSamples5m = merged
                    d.stressSourceLabel = (filledGaps || blendedDual || fusionMode == .whoopPrimary || alreadyFusedWithWhoop)
                        ? "\(deviceLabel) + \(secondaryShortLabel)"
                        : secondaryDeviceLabel
                    if filledGaps || blendedDual || fusionMode == .whoopPrimary { usedWhoopData = true }
                    if !d.stressSamples5m.isEmpty { usedWatchData = true }
                } else {
                    d.stressSamples5m = whoopBuiltStress
                    d.stressSourceLabel = !healthKitIntradayHr.isEmpty ? "\(deviceLabel) + \(secondaryShortLabel)" : "\(deviceLabel) (24/7)"
                    usedWhoopData = true
                }
                d.stressScore = WhoopPhysiologyEngine.computeAwakeDailyStressScore(
                    stressSamples5m: d.stressSamples5m,
                    sleepStartEpoch: sleepStartEp,
                    sleepEndEpoch: sleepEndEp
                )
            }
        }

        // ── F. STEPS & WATCH-OFF PASSIVE ACTIVE KCAL FALLBACK (Zero double-counting with Apple Watch!)
        let whoopStepsTotal = dayBins.compactMap(\.stepDelta).reduce(0, +)
        if whoopStepsTotal > 0 && (d.stepsCount ?? 0) == 0 {
            d.stepsCount = whoopStepsTotal
            usedWhoopData = true
        }

        // Compute honest awake non-workout active calories strictly for Watch-off WHOOP bins
        // (whenever Watch wasn't worn or HealthKit activeEnergyBurned is missing/partial in Dual Mode)
        // so continuous daily Effort updates throughout the day instead of sitting at 0% until a workout is logged!
        if !dayBins.isEmpty {
            let workoutSpansForKcal: [ClosedRange<Int64>] = excludedWorkoutSpans + d.workouts.compactMap { wk -> ClosedRange<Int64>? in
                guard let sEp = wk.startEpochSec else { return nil }
                let spanSec = Int64(max(wk.totalDurationSec ?? (wk.durationMin * 60), 60))
                return sEp...(sEp + spanSec)
            }
            let watchHadActiveKcal = (d.activeKcal ?? 0) > 0
            let watchCoveredHrBins: Set<Int> = watchHadActiveKcal
                ? Set(healthKitIntradayHr.map { min(max($0.1 / 5, 0), 287) })
                : []
            let whoopWatchOffNeatKcal = estimateWhoopWatchOffActiveKcal(
                dayBins: dayBins,
                sleepSpan: sleepSpanClosed,
                workoutSpans: workoutSpansForKcal,
                watchActiveKcalBuckets5m: activeKcalBuckets5m,
                watchCoveredHrBins: watchCoveredHrBins,
                rhrRef: rhrRef,
                maxHr: maxHr,
                profile: profile
            )
            if whoopWatchOffNeatKcal > 0 {
                if !watchHadActiveKcal {
                    let workoutKcalSum = d.workouts.reduce(0) { $0 + max($1.kcal, 0) }
                    d.activeKcal = workoutKcalSum + whoopWatchOffNeatKcal
                    usedWhoopData = true
                } else if fusionMode != .appleWatchPrimary {
                    // Watch was worn part of the day and off-wrist for other hours: add ONLY Watch-off WHOOP NEAT!
                    d.activeKcal = (d.activeKcal ?? 0) + whoopWatchOffNeatKcal
                    usedWhoopData = true
                }
            }
        }

        // ── G. PROVENANCE & CROSS-DEVICE CONCORDANCE DIAGNOSTICS
        if usedWhoopData && usedWatchData {
            d.dualSensorFusionLabel = "Fusión Dual · \(deviceLabel) + \(secondaryShortLabel)"
        } else if usedWhoopData {
            d.dualSensorFusionLabel = "\(deviceLabel) BLE"
        } else if usedWatchData {
            d.dualSensorFusionLabel = secondaryDeviceLabel
        }

        d.dualSensorConcordanceLabel = buildConcordanceDiagnostic(
            deviceLabel: deviceLabel,
            nightCoveragePct: d.whoopNightCoveragePct,
            rrBinsCount: whoopOvernightRrBinsCount,
            watchRhr: d.watchBaselineRhrBpm,
            whoopRhr: whoopMeasuredOvernightRhr
        )

        // Populate transparent M2 per-metric provenance & side-by-side divergence audit
        var divergenceParts: [String] = []
        if let wm = watchSleepMinutesForAudit, let whm = whoopSleepMinutesForAudit, abs(wm - whm) > 45 {
            divergenceParts.append("Sueño Δ\(abs(wm - whm)) min (Watch \(wm)m vs \(deviceLabel) \(whm)m)")
        }
        if let wr = d.watchBaselineRhrBpm, let whr = whoopMeasuredOvernightRhr, abs(wr - whr) > 5.0 {
            let diffStr = String(format: "%.1f", locale: AppFormatters.esLocale, abs(wr - whr))
            divergenceParts.append("FCR Δ\(diffStr) ppm (Watch vs \(deviceLabel))")
        }
        let hkFallbackLabel: String = {
            if let p = watchRaw?.primaryWearableSourceLabel, !p.isEmpty { return p }
            if let ss = d.sleepSession?.sourceName, !ss.isEmpty, !ss.uppercased().contains("WHOOP") { return ss }
            return "Apple Watch"
        }()
        let hrvSrc = d.hrvSourceDeviceLabel
            ?? (whoopMeasuredOvernightHrv != nil ? "\(deviceLabel) BLE" : (d.hrvMs != nil ? hkFallbackLabel : "Sin datos"))
        let rhrSrc = resolvedMorningLock?.rhrSourceLabel
            ?? ((whoopMeasuredOvernightRhr != nil && (activeNightMode != .appleWatchPrimary || d.watchBaselineRhrBpm == nil))
                ? "\(deviceLabel) BLE"
                : (d.watchBaselineRhrBpm != nil ? hkFallbackLabel : "Sin datos"))
        let sleepSrc = d.sleepSourceLabel ?? (d.hasRecordedSleep ? hkFallbackLabel : "Sin sueño")
        let watchHadVitals = (watchRaw?.spo2Percent != nil) || (watchRaw?.wristTempAbsoluteC != nil) || (watchRaw?.respRateRpm != nil)
        let vitalsSrc: String = {
            if watchHadVitals && whoopContributedVital { return "\(hkFallbackLabel) + \(deviceLabel)" }
            if whoopContributedVital { return "\(deviceLabel) BLE" }
            if watchHadVitals { return hkFallbackLabel }
            return "Sin vitales"
        }()
        let recSrc: String = {
            guard d.hasRecordedSleep else { return "Pendiente" }
            if usedWhoopData && usedWatchData && d.hrvMs != nil { return "Fusión Dual (\(hrvSrc))" }
            return hrvSrc
        }()
        let lockSummaryStr: String? = resolvedMorningLock.map { lock in
            let timeStr = AppFormatters.hhmmString(from: Date(timeIntervalSince1970: lock.lockedAtEpoch), calendar: calendar)
            if lock.isFinal {
                let covPart = lock.whoopNightCoveragePct.map { " · \($0)% noche" } ?? ""
                return "Sellada \(timeStr) · Definitiva\(covPart)"
            }
            if let cov = lock.whoopNightCoveragePct, cov > 0 {
                return "Provisional \(timeStr) · Consolidando noche (\(cov)%)"
            }
            return "Provisional \(timeStr) · Consolidando mañana"
        }
        d.fusionProvenance = DayFusionProvenance(
            fusionModeRaw: activeNightMode.rawValue,
            sleepSource: sleepSrc,
            hrvSource: hrvSrc,
            hrvCascadeLevel: hrvCascadeLevel,
            rhrSource: rhrSrc,
            recoverySource: recSrc,
            vitalsSource: vitalsSrc,
            stressSource: d.stressSourceLabel ?? (usedWhoopData ? "\(deviceLabel) BLE" : secondaryDeviceLabel),
            whoopNightCoveragePct: d.whoopNightCoveragePct,
            whoopOvernightRrBins: whoopOvernightRrBinsCount,
            watchSleepMinutes: watchSleepMinutesForAudit,
            whoopSleepMinutes: whoopSleepMinutesForAudit,
            watchHrvMs: d.watchBaselineHrvMs,
            whoopHrvMs: whoopMeasuredOvernightHrv,
            watchRhrBpm: d.watchBaselineRhrBpm,
            whoopRhrBpm: whoopMeasuredOvernightRhr.map { AppleHealthExportImporter.round1($0) },
            hasDivergenceWarning: !divergenceParts.isEmpty,
            divergenceSummary: divergenceParts.isEmpty ? nil : divergenceParts.joined(separator: " · "),
            morningLockFinal: resolvedMorningLock?.isFinal,
            morningLockedAtEpoch: resolvedMorningLock?.lockedAtEpoch,
            morningLockSummary: lockSummaryStr
        )
        d.physiologyCalibrationVersion = ImprovingStore.currentPhysiologyCalibrationVersion

        // Strict zero-fabrication sleep gate invariant
        if !d.hasRecordedSleep {
            d.sleepPct = nil
            d.sleepPerformancePct = nil
            d.recoveryPct = nil
        }

        return d
    }

    // MARK: - Ambient Light Intelligence (WHOOP 4.0 `ambient@74`)

    /// Detects the bedroom «lights-out» transition before `sleepStartEpoch` from WHOOP 4.0's ambient light ADC.
    /// Looks for a clear drop from lit room (`>= max(darkFloor * 3, darkFloor + 40, 60)`) down to sustained darkness
    /// inside `[sleepStartEpoch - 60 min, sleepStartEpoch - 2 min]`. Returns `nil` when ambient data is missing
    /// or the room was already uniformly dark/bright (zero fabrication).
    static func detectAmbientLightsOutEpoch(
        sleepStartEpoch: Int64,
        nightBins: [WhoopBleFiveMinBin]
    ) -> Int64? {
        let withAmb = nightBins.filter { $0.ambientLightMedian != nil }.sorted { $0.epochSec < $1.epochSec }
        guard withAmb.count >= 4 else { return nil }

        let asleepAmb = withAmb
            .filter { $0.epochSec >= sleepStartEpoch && $0.epochSec <= sleepStartEpoch + 120 * 60 }
            .compactMap(\.ambientLightMedian)
            .sorted()
        let preWindow = withAmb.filter {
            $0.epochSec >= sleepStartEpoch - 90 * 60 && $0.epochSec <= sleepStartEpoch + 5 * 60
        }
        guard preWindow.count >= 3 else { return nil }

        let darkFloor: Int = {
            if !asleepAmb.isEmpty {
                return asleepAmb[asleepAmb.count / 2]
            }
            return preWindow.compactMap(\.ambientLightMedian).min() ?? 0
        }()

        let litThreshold = max(darkFloor * 3, darkFloor + 40, 60)
        let darkCeiling = max(darkFloor * 2, darkFloor + 20, 35)

        // Ensure it actually IS dark right at sleep onset
        let nearOnset = preWindow.filter { $0.epochSec >= sleepStartEpoch - 10 * 60 && $0.epochSec <= sleepStartEpoch + 5 * 60 }
        let onsetValues = nearOnset.compactMap(\.ambientLightMedian)
        guard !onsetValues.isEmpty, onsetValues.allSatisfy({ $0 <= darkCeiling }) else { return nil }

        // Scan backwards from sleepStart to find the LAST lit bin before sustained darkness
        let candidates = preWindow.filter { $0.epochSec >= sleepStartEpoch - 60 * 60 && $0.epochSec < sleepStartEpoch }
        var lastLitIdx: Int? = nil
        for i in stride(from: candidates.count - 1, through: 0, by: -1) {
            if let v = candidates[i].ambientLightMedian, v >= litThreshold {
                lastLitIdx = i
                break
            }
        }
        guard let litIdx = lastLitIdx else { return nil }

        // Lights-out occurs at the end of the last lit 5-min bin (start of the first dark bin)
        let transitionEpoch: Int64 = {
            if litIdx + 1 < candidates.count {
                return candidates[litIdx + 1].epochSec
            }
            return candidates[litIdx].epochSec + 300
        }()

        let delta = sleepStartEpoch - transitionEpoch
        guard delta >= 120 && delta <= 60 * 60 else { return nil }
        return transitionEpoch
    }

    /// Counts distinct nocturnal bright-light interruptions during the core sleep span (excluding first/last 15 min)
    /// using per-bin peak `ambientLightMax`. Returns `nil` when fewer than 6 nocturnal ambient bins exist.
    static func countNocturnalLightSpikes(
        sleepStartEpoch: Int64,
        sleepEndEpoch: Int64,
        nightBins: [WhoopBleFiveMinBin]
    ) -> Int? {
        guard sleepEndEpoch - sleepStartEpoch >= 60 * 60 else { return nil }
        let coreStart = sleepStartEpoch + 15 * 60
        let coreEnd = sleepEndEpoch - 15 * 60
        let coreBins = nightBins.filter {
            $0.epochSec >= coreStart && $0.epochSec <= coreEnd && $0.ambientLightMedian != nil
        }.sorted { $0.epochSec < $1.epochSec }
        guard coreBins.count >= 6 else { return nil }

        let medians = coreBins.compactMap(\.ambientLightMedian).sorted()
        let darkFloor = medians[medians.count / 2]
        let spikeThreshold = max(darkFloor * 5, darkFloor + 120, 150)

        var spikes = 0
        var lastSpikeEpoch: Int64 = -1
        for b in coreBins {
            let peak = b.ambientLightMax ?? b.ambientLightMedian ?? 0
            if peak >= spikeThreshold {
                // Merge consecutive adjacent 5-min bins into one nocturnal light-interruption episode
                if lastSpikeEpoch < 0 || (b.epochSec - lastSpikeEpoch) >= 10 * 60 {
                    spikes += 1
                }
                lastSpikeEpoch = b.epochSec
            }
        }
        return spikes
    }

    /// Estimates outdoor daylight minutes from WHOOP 4.0 daytime `ambient@74` ADC strictly as a fallback
    /// when Apple Watch `daylightMinutes` is absent (`>= 2500` ADC distinguishes direct outdoor daylight from indoor light).
    static func estimateWhoopDaylightMinutes(
        dayBins: [WhoopBleFiveMinBin],
        sleepStartEpoch: Int64?,
        sleepEndEpoch: Int64?
    ) -> Int? {
        let daylightBins = dayBins.filter { b in
            guard b.minuteOfDay >= 7 * 60 && b.minuteOfDay <= 20 * 60 + 30 else { return false }
            guard (b.offWristSec ?? 0) < 120 else { return false }
            if let s = sleepStartEpoch, let e = sleepEndEpoch, b.epochSec >= s && b.epochSec <= e {
                return false
            }
            guard let amb = b.ambientLightMedian else { return false }
            return amb >= 2500
        }
        let mins = daylightBins.count * 5
        return mins >= 10 ? mins : nil
    }

    // MARK: - Private Signal & Zone Helpers

    private static func capHistogramSeconds(_ hist: [Int: Int], maxTotalSeconds: Int) -> [Int: Int] {
        let total = hist.values.reduce(0, +)
        guard total > maxTotalSeconds, total > 0 else { return hist }
        let scale = Double(maxTotalSeconds) / Double(total)
        var scaled: [Int: Int] = [:]
        for (k, v) in hist {
            let nv = max(Int((Double(v) * scale).rounded()), 1)
            scaled[k] = nv
        }
        return scaled
    }

    static func karvonenZoneIndex(bpm: Double, rhrRef: Double, maxHr: Double) -> Int {
        let hrr = max(maxHr - rhrRef, 45.0)
        let pctHrr = (bpm - rhrRef) / hrr
        if pctHrr < 0.50 { return 0 }
        if pctHrr < 0.60 { return 1 }
        if pctHrr < 0.70 { return 2 }
        if pctHrr < 0.80 { return 3 }
        if pctHrr < 0.90 { return 4 }
        return 5
    }

    /// Integrates exact Karvonen Z0..Z5 seconds using 1 Hz 5-bpm histograms (`hrBpm5HistogramSec`) when present,
    /// falling back to bin `avgHrBpm` only for legacy cached bins without histograms.
    static func karvonenZoneSeconds6(
        from bins: [WhoopBleFiveMinBin],
        rhrRef: Double,
        maxHr: Double
    ) -> [Int] {
        var sec6 = [0, 0, 0, 0, 0, 0]
        for b in bins {
            if let hist = b.hrBpm5HistogramSec, !hist.isEmpty {
                for (bucketBpm, secs) in hist where secs > 0 {
                    let midBpm = Double(bucketBpm) + 2.5
                    let z = karvonenZoneIndex(bpm: midBpm, rhrRef: rhrRef, maxHr: maxHr)
                    sec6[z] += secs
                }
            } else if b.avgHrBpm >= 35.0 {
                let z = karvonenZoneIndex(bpm: b.avgHrBpm, rhrRef: rhrRef, maxHr: maxHr)
                sec6[z] += 300
            }
        }
        return sec6
    }

    static func expandBinsToOneMinutePoints(
        _ bins: [WhoopBleFiveMinBin],
        preserveBinExtrema: Bool = false
    ) -> [TimedBiometricPoint] {
        var out: [TimedBiometricPoint] = []
        let validBins = bins.filter { $0.avgHrBpm >= 35.0 }
        let globalMinBinEpoch = validBins.filter { (35.0...235.0).contains($0.minHrBpm) }.min(by: { $0.minHrBpm < $1.minHrBpm })?.epochSec

        for b in bins {
            var binPts: [TimedBiometricPoint] = []
            if let mins = b.minuteHrValues, !mins.isEmpty {
                for off in mins.keys.sorted() {
                    guard let val = mins[off], (35.0...235.0).contains(val) else { continue }
                    let mod = min(max(b.minuteOfDay + off, 0), 1439)
                    let ep = b.epochSec + Int64(off * 60)
                    binPts.append(TimedBiometricPoint(minuteOfDay: mod, value: AppleHealthExportImporter.round1(val), epochSec: ep))
                }
            } else if b.avgHrBpm >= 35.0 {
                binPts.append(TimedBiometricPoint(minuteOfDay: b.minuteOfDay, value: AppleHealthExportImporter.round1(b.avgHrBpm), epochSec: b.epochSec))
            }

            if preserveBinExtrema, !binPts.isEmpty {
                // Inject real 1 Hz bin max when higher than the 1-min mean so true peaks (e.g. 174 ppm) appear on the curve!
                if (35.0...235.0).contains(b.maxHrBpm),
                   let hotPt = binPts.max(by: { $0.value < $1.value }),
                   b.maxHrBpm >= hotPt.value + 1.0,
                   let hotEp = hotPt.epochSec {
                    let peakEp = min(hotEp + 25, b.epochSec + 295)
                    binPts.append(TimedBiometricPoint(
                        minuteOfDay: hotPt.minuteOfDay,
                        value: AppleHealthExportImporter.round1(b.maxHrBpm),
                        epochSec: peakEp
                    ))
                }
                // Preserve real 1 Hz bin min on the global-minimum bin so Mín. matches the curve 1:1
                if b.epochSec == globalMinBinEpoch,
                   (35.0...235.0).contains(b.minHrBpm),
                   let coolPt = binPts.min(by: { $0.value < $1.value }),
                   b.minHrBpm <= coolPt.value - 1.0,
                   let coolEp = coolPt.epochSec {
                    let troughEp = min(coolEp + 15, b.epochSec + 290)
                    binPts.append(TimedBiometricPoint(
                        minuteOfDay: coolPt.minuteOfDay,
                        value: AppleHealthExportImporter.round1(b.minHrBpm),
                        epochSec: troughEp
                    ))
                }
            }
            out.append(contentsOf: binPts)
        }
        return out.sorted { ($0.epochSec ?? 0) < ($1.epochSec ?? 0) }
    }

    private static func integrateKarvonenZoneSecondsFromPoints(
        _ points: [TimedBiometricPoint],
        rhrRef: Double,
        maxHr: Double
    ) -> [Int] {
        guard points.count >= 2 else { return [0, 0, 0, 0, 0, 0] }
        var sec6 = [0, 0, 0, 0, 0, 0]
        for i in 0..<points.count {
            let cur = points[i]
            guard let curEp = cur.epochSec, (35.0...235.0).contains(cur.value) else { continue }
            let dt: Int
            if i + 1 < points.count, let nextEp = points[i + 1].epochSec {
                dt = min(max(Int(nextEp - curEp), 1), 90)
            } else if i > 0, let prevEp = points[i - 1].epochSec {
                dt = min(max(Int(curEp - prevEp), 1), 60)
            } else {
                dt = 15
            }
            let z = karvonenZoneIndex(bpm: cur.value, rhrRef: rhrRef, maxHr: maxHr)
            sec6[z] += dt
        }
        return sec6
    }

    private static func buildConcordanceDiagnostic(
        deviceLabel: String,
        nightCoveragePct: Int?,
        rrBinsCount: Int,
        watchRhr: Double?,
        whoopRhr: Double?
    ) -> String? {
        var parts: [String] = []
        if let cov = nightCoveragePct, cov > 0 {
            parts.append("\(deviceLabel) \(cov)% noche")
        }
        if rrBinsCount > 0 {
            parts.append("\(rrBinsCount) ventanas R-R")
        }
        if let wr = watchRhr, let wh = whoopRhr, wr > 25, wh > 25 {
            let diff = abs(wr - wh)
            let diffStr = String(format: "%.1f", locale: AppFormatters.esLocale, diff)
            let quality = diff <= 2.0 ? "óptima" : (diff <= 4.5 ? "buena" : "revisar ajuste")
            parts.append("ΔFCR Watch/WHOOP \(diffStr) ppm (\(quality))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Integrates 5-minute averaged Watch residual HR bins into Karvonen Z0..Z5 seconds without the 45s raw-sample cap
    /// (rejecting isolated single-bin Z2+ optical spikes flanked by resting HR `< 45% HRR`).
    static func integrateFiveMinWatchResidualZoneSeconds6(
        watchBins: [(binIdx: Int, bpm: Double)],
        rhrRef: Double,
        maxHr: Double
    ) -> [Int] {
        guard !watchBins.isEmpty else { return [0, 0, 0, 0, 0, 0] }
        let hrr = max(maxHr - rhrRef, 40.0)
        var sec6 = [0, 0, 0, 0, 0, 0]
        for i in 0..<watchBins.count {
            let (binIdx, bpm) = watchBins[i]
            let pctHrr = (bpm - rhrRef) / hrr
            guard pctHrr >= 0.34 else { continue }
            // Reject isolated single-bin Z2+ optical spikes flanked by calm resting HR
            if pctHrr >= 0.60 {
                let prevCalm: Bool = (i > 0 && watchBins[i - 1].binIdx >= binIdx - 2)
                    ? ((watchBins[i - 1].bpm - rhrRef) / hrr) < 0.45
                    : true
                let nextCalm: Bool = (i + 1 < watchBins.count && watchBins[i + 1].binIdx <= binIdx + 2)
                    ? ((watchBins[i + 1].bpm - rhrRef) / hrr) < 0.45
                    : true
                if prevCalm && nextCalm { continue }
            }
            let adjacentActive = (i > 0 && watchBins[i - 1].binIdx == binIdx - 1)
                || (i + 1 < watchBins.count && watchBins[i + 1].binIdx == binIdx + 1)
            let binSec = adjacentActive ? 300 : 180
            let z = karvonenZoneIndex(bpm: bpm, rhrRef: rhrRef, maxHr: maxHr)
            sec6[z] += binSec
        }
        return sec6
    }

    /// Estimates real awake non-workout active calories (NEAT) strictly for Watch-off WHOOP 5-min bins
    /// using Keytel net energy above BMR + WHOOP 5.0 step energy, damped when accelerometer shows seated stillness
    /// so rest days stay honest while daily movement smoothly builds Effort in Dual Mode.
    static func estimateWhoopWatchOffActiveKcal(
        dayBins: [WhoopBleFiveMinBin],
        sleepSpan: ClosedRange<Int64>?,
        workoutSpans: [ClosedRange<Int64>],
        watchActiveKcalBuckets5m: [Int: Double],
        watchCoveredHrBins: Set<Int>,
        rhrRef: Double,
        maxHr: Double,
        profile: UserPhysiologyProfile
    ) -> Int {
        guard !dayBins.isEmpty else { return 0 }
        let hrr = max(maxHr - rhrRef, 40.0)
        let bmrPerMin = Double(WhoopPhysiologyEngine.computeBmrKcalPerDay(profile: profile)) / 1440.0
        let age = profile.effectiveAgeYears
        let wt = max(profile.weightKg, 40.0)
        var totalKcal = 0.0

        for b in dayBins {
            guard b.avgHrBpm >= 42.0,
                  (b.offWristSec ?? 0) < 120,
                  (b.meanSignalQuality ?? 300) > 250 else { continue }
            if let sp = sleepSpan, sp.contains(b.epochSec) { continue }
            if workoutSpans.contains(where: { $0.contains(b.epochSec) }) { continue }
            let bIdx = min(max(b.minuteOfDay / 5, 0), 287)
            // Skip any bin already accounted for by Apple Watch active energy or concurrent Watch HR
            if let wkCal = watchActiveKcalBuckets5m[bIdx], wkCal > 0.2 { continue }
            if watchCoveredHrBins.contains(bIdx) { continue }

            let steps = max(b.stepDelta ?? 0, 0)
            let motionOpt = b.motionDeltaG
            let hrFrac = max((b.avgHrBpm - rhrRef) / hrr, 0.0)

            // Require genuine awake activity above supine rest
            let hasMovement = (steps >= 5) || ((motionOpt ?? 0.0) >= 0.06)
            guard hasMovement || hrFrac >= 0.12 else { continue }

            let activeMin = Double(max(300 - (b.offWristSec ?? 0), 60)) / 60.0
            let keytelGrossPerMin: Double = {
                switch profile.sex {
                case .male:
                    return (-55.0969 + 0.6309 * b.avgHrBpm + 0.1988 * wt + 0.2017 * age) / 4.184
                case .female:
                    return (-20.4022 + 0.4472 * b.avgHrBpm - 0.1263 * wt + 0.074 * age) / 4.184
                case .nonBinary:
                    let m = (-55.0969 + 0.6309 * b.avgHrBpm + 0.1988 * wt + 0.2017 * age) / 4.184
                    let f = (-20.4022 + 0.4472 * b.avgHrBpm - 0.1263 * wt + 0.074 * age) / 4.184
                    return (m + f) * 0.5
                }
            }()
            // Net active kcal/min above resting metabolic rate (clamped for non-workout safety)
            let hrReserveFloorPerMin = hrFrac >= 0.12 ? (hrFrac * 3.8 * (wt / 70.0)) : 0.0
            let keytelNetPerMin = min(max(max(keytelGrossPerMin - bmrPerMin, hrReserveFloorPerMin), 0.0), 11.0)

            // Dampen seated desk stress (elevated HR with zero steps and still wrist) while crediting real locomotion!
            let motionScale: Double
            if steps >= 15 || (motionOpt ?? 0.0) >= 0.12 {
                motionScale = 0.90
            } else if hasMovement {
                motionScale = 0.68
            } else if let m = motionOpt, m < 0.06 {
                // Known still wrist (e.g. seated stress/caffeine) -> conservative damping so rest days don't inflate
                motionScale = 0.22
            } else {
                // Live BLE HR-only bin without accelerometer yet -> conservative everyday NEAT scale
                motionScale = hrFrac >= 0.14 ? 0.58 : 0.0
            }

            let stepKcal = steps > 0 ? (Double(steps) * 0.040 * (wt / 70.0)) : 0.0
            let hrKcal = keytelNetPerMin * activeMin * motionScale
            let binKcal = min(max(stepKcal, hrKcal), 55.0)
            if binKcal > 0.1 {
                totalKcal += binKcal
            }
        }
        return Int(totalKcal.rounded())
    }

    static func estimateKeytelKcal(avgHr: Double, durationMin: Double, profile: UserPhysiologyProfile) -> Int {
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
