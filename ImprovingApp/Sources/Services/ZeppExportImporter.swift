import Foundation

/// Official Zepp / Amazfit account data export importer (GDPR / User Rights ZIP or extracted CSVs).
/// Supports real-world Zepp CSV quirks:
/// - Space-separated timezone offsets (`"2025-11-10 18:12:04 +0000"`), ISO-8601 (`+00:00`), `HH:mm` without seconds, and Unix s/ms
/// - `SLEEP/SLEEP_*.csv` (`date`, `deepSleepTime`, `shallowSleepTime`, `wakeTime`, `REMTime`, `start`, `stop`)
/// - `HEARTRATE_AUTO/HEARTRATE_AUTO_*.csv` & `HEARTRATE/HEARTRATE_*.csv` (with cross-midnight sleep slicing!)
/// - `ACTIVITY/ACTIVITY_*.csv`, `ACTIVITY_MINUTE/ACTIVITY_MINUTE_*.csv`, and `ACTIVITY_STAGE/ACTIVITY_STAGE_*.csv`
/// - `SPORT/SPORT_*.csv` (post-enriched with `HEARTRATE_AUTO` samples when `avgHeartRate` column is absent!)
/// - `BODY/BODY_*.csv` (`time`/`timestamp`, `weight`, `bmi`, `fatRate`, `muscleRate`)
/// - Optional `HRV*.csv` & `SPO2*.csv`
enum ZeppExportImporter {

    /// Reusable local POSIX date parsers allocated ONCE per import (zero 1.5M ICU reallocations on 1-year exports!).
    private struct DateParserPool {
        let formatters: [DateFormatter]
        let calendar: Calendar

        init(calendar: Calendar) {
            self.calendar = calendar
            let patterns = [
                "yyyy-MM-dd HH:mm:ss Z",
                "yyyy-MM-dd HH:mm:ssZ",
                "yyyy-MM-dd HH:mm Z",
                "yyyy-MM-dd HH:mmZ",
                "yyyy-MM-dd HH:mm:ss",
                "yyyy-MM-dd HH:mm",
                "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
                "yyyy-MM-dd'T'HH:mm:ssZ",
                "yyyy-MM-dd'T'HH:mm:ssXXXXX",
                "yyyy-MM-dd'T'HH:mm:ss"
            ]
            let posix = Locale(identifier: "en_US_POSIX")
            self.formatters = patterns.map { pat in
                let df = DateFormatter()
                df.locale = posix
                df.timeZone = calendar.timeZone
                df.dateFormat = pat
                return df
            }
        }

        func parseEpoch(_ raw: String) -> Int64? {
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { return nil }
            if let num = Double(s), num >= 1_200_000_000 {
                return num > 10_000_000_000 ? Int64(num / 1000.0) : Int64(num)
            }
            for df in formatters {
                if let dt = df.date(from: s) {
                    return Int64(dt.timeIntervalSince1970)
                }
            }
            return nil
        }

        func extractDateIso(_ raw: String) -> String? {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 10 {
                let prefix = String(trimmed.prefix(10))
                let parts = prefix.split(separator: "-")
                if parts.count == 3 && parts[0].count == 4 && parts[1].count == 2 && parts[2].count == 2 {
                    return prefix
                }
            }
            if let ep = parseEpoch(trimmed) {
                return AppFormatters.isoDayString(from: Date(timeIntervalSince1970: TimeInterval(ep)), calendar: calendar)
            }
            return nil
        }
    }

    private struct RawSportEntry {
        let startEp: Int64
        let durSec: Int
        let distanceMeters: Double?
        let rawKcal: Double?
        let rawAvgHr: Double?
        let typeCode: Int
        let rawTypeName: String
    }

    /// Detects whether a URL (ZIP or CSV, nested or flat) belongs to an official Zepp / Amazfit data export.
    static func isZeppExportURL(_ url: URL) -> Bool {
        let lowerName = url.lastPathComponent.lowercased()
        if lowerName.hasSuffix(".zip") {
            if let entries = try? ZipArchiveReader.listEntries(in: url) {
                return entries.contains { e in
                    let base = (e.name as NSString).lastPathComponent.lowercased()
                    let full = e.name.lowercased()
                    return full.contains("heartrate_auto")
                        || full.contains("activity_minute")
                        || full.contains("activity_stage")
                        || base.hasPrefix("sleep_")
                        || base.hasPrefix("sport_")
                        || base.hasPrefix("body_")
                        || base.hasPrefix("heartrate_")
                        || base.hasPrefix("activity_")
                }
            }
            return false
        }
        guard lowerName.hasSuffix(".csv") || lowerName.hasSuffix(".txt") else { return false }
        if lowerName.contains("heartrate_auto")
            || lowerName.contains("activity_minute")
            || lowerName.contains("activity_stage")
            || lowerName.hasPrefix("sleep_")
            || lowerName.hasPrefix("sport_")
            || lowerName.hasPrefix("activity_")
            || lowerName.hasPrefix("body_")
            || lowerName.hasPrefix("heartrate_") {
            return true
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let headData = handle.readData(ofLength: 512)
        guard let head = String(data: headData, encoding: .utf8)?.lowercased() else { return false }
        return head.contains("deepsleeptime")
            || head.contains("shallowsleeptime")
            || (head.contains("sporttime") && head.contains("starttime"))
            || (head.contains("heartrate") && head.contains("time") && head.contains("date"))
    }

    static func importURLs(
        _ urls: [URL],
        profile: UserPhysiologyProfile = UserPhysiologyProfile(),
        calendar: Calendar = .current
    ) -> ExportParseResult {
        var namedCsvs: [(String, Data)] = []
        var sawEncryptedZip = false

        var totalCsvBytes: UInt64 = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let name = url.lastPathComponent
            if name.lowercased().hasSuffix(".zip") {
                if let entries = try? ZipArchiveReader.listEntries(in: url) {
                    var failedCsvReads = 0
                    var seenOffsets = Set<UInt64>()
                    for entry in entries where entry.name.lowercased().hasSuffix(".csv") {
                        guard namedCsvs.count < ZipArchiveReader.maxCsvEntriesPerArchive else { break }
                        guard seenOffsets.insert(entry.localHeaderOffset).inserted else { continue }
                        let remainingBudget = totalCsvBytes < ZipArchiveReader.maxCumulativeCsvBytes
                            ? (ZipArchiveReader.maxCumulativeCsvBytes - totalCsvBytes)
                            : 0
                        guard remainingBudget > 0 else { break }
                        let perFileMax = min(ZipArchiveReader.maxInMemoryEntryBytes, remainingBudget)
                        if let data = try? ZipArchiveReader.readEntryData(entry, from: url, maxBytes: perFileMax) {
                            totalCsvBytes += UInt64(data.count)
                            namedCsvs.append((entry.name, data))
                        } else {
                            failedCsvReads += 1
                        }
                    }
                    if namedCsvs.isEmpty && failedCsvReads > 0 {
                        sawEncryptedZip = true
                    }
                }
            } else {
                guard namedCsvs.count < ZipArchiveReader.maxCsvEntriesPerArchive else { break }
                if let sz = AppSecurityGuard.fileSizeBytes(at: url),
                   sz > 0,
                   UInt64(sz) <= ZipArchiveReader.maxInMemoryEntryBytes,
                   totalCsvBytes + UInt64(sz) <= ZipArchiveReader.maxCumulativeCsvBytes,
                   let data = try? Data(contentsOf: url) {
                    totalCsvBytes += UInt64(data.count)
                    namedCsvs.append((name, data))
                }
            }
        }

        if sawEncryptedZip && namedCsvs.isEmpty {
            return .error("El ZIP oficial de Zepp viene protegido con contraseña. Descomprímelo primero en la app Archivos del iPhone con la clave del email de Zepp y selecciona los archivos CSV extraídos.")
        }

        return parseNamedCsvs(namedCsvs, profile: profile, calendar: calendar)
    }

    /// Pure unit-testable entry point parsing named Zepp CSV buffers into `RealBiometricDaySummary` records.
    static func parseNamedCsvs(
        _ namedCsvs: [(String, Data)],
        profile: UserPhysiologyProfile = UserPhysiologyProfile(),
        calendar: Calendar = .current
    ) -> ExportParseResult {
        var days: [String: RealBiometricDaySummary] = [:]
        var filesParsed: [String] = []
        var workoutsCount = 0
        var hrByDay: [String: [(epoch: Int64, mod: Int, bpm: Double)]] = [:]
        var allHrSamples: [(epoch: Int64, mod: Int, bpm: Double)] = []
        var pendingSports: [RawSportEntry] = []
        var activityMinuteStepsByDay: [String: Int] = [:]
        var activityStageTotalsByDay: [String: (steps: Int, kcal: Int)] = [:]
        var hasDailyActivitySummaryForDay = Set<String>()

        let parser = DateParserPool(calendar: calendar)
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: profile)
        let maxHr = Double(max(norms.maxHrBpm, 150))

        // Pass 1: Parse Sleep, HeartRate, Activity, ActivityMinute, ActivityStage, Body, HRV, SpO2, and collect raw Sport rows
        for (rawName, data) in namedCsvs {
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                continue
            }
            let rows = parseCsv(text)
            guard rows.count >= 2 else { continue }
            let headers = rows[0].map { cleanHeader($0) }
            let body = Array(rows.dropFirst())
            let lowerName = rawName.lowercased()

            if headers.contains(where: { $0 == "deepsleeptime" || $0 == "shallowsleeptime" }) || lowerName.contains("sleep") {
                if parseSleepRows(headers: headers, rows: body, days: &days, parser: parser, calendar: calendar) > 0 {
                    filesParsed.append(rawName)
                }
            } else if headers.contains(where: { $0 == "heartrate" || $0 == "heart_rate" || $0 == "hr" }) && !headers.contains(where: { $0 == "sporttime" || $0 == "sport_time" }) {
                if parseHeartRateRows(headers: headers, rows: body, hrByDay: &hrByDay, allHr: &allHrSamples, parser: parser, calendar: calendar) > 0 {
                    filesParsed.append(rawName)
                }
            } else if headers.contains(where: { $0 == "sporttime" || $0 == "sport_time" }) || (lowerName.contains("sport") && headers.contains(where: { $0 == "starttime" || $0 == "start_time" })) {
                let collected = collectSportRows(headers: headers, rows: body, parser: parser)
                if !collected.isEmpty {
                    pendingSports.append(contentsOf: collected)
                    filesParsed.append(rawName)
                }
            } else if lowerName.contains("activity_minute") || (headers.contains("steps") && headers.contains("time") && !headers.contains("calories") && !headers.contains("distance")) {
                if parseActivityMinuteRows(headers: headers, rows: body, stepsByDay: &activityMinuteStepsByDay, parser: parser) > 0 {
                    filesParsed.append(rawName)
                }
            } else if lowerName.contains("activity_stage") || (headers.contains("steps") && headers.contains("start") && headers.contains("stop")) {
                if parseActivityStageRows(headers: headers, rows: body, stageTotalsByDay: &activityStageTotalsByDay, parser: parser) > 0 {
                    filesParsed.append(rawName)
                }
            } else if headers.contains("steps") && (headers.contains("calories") || headers.contains("distance")) {
                if parseActivityRows(headers: headers, rows: body, days: &days, seenDailyDays: &hasDailyActivitySummaryForDay, parser: parser) > 0 {
                    filesParsed.append(rawName)
                }
            } else if headers.contains("weight") && (headers.contains("bmi") || headers.contains("fatrate") || lowerName.contains("body")) {
                if parseBodyRows(headers: headers, rows: body, days: &days, parser: parser, calendar: calendar) > 0 {
                    filesParsed.append(rawName)
                }
            } else if headers.contains(where: { $0.contains("hrv") || $0.contains("rmssd") }) {
                if parseHrvRows(headers: headers, rows: body, days: &days, parser: parser) > 0 {
                    filesParsed.append(rawName)
                }
            } else if headers.contains(where: { $0.contains("spo2") || $0.contains("oxygen") }) {
                if parseSpo2Rows(headers: headers, rows: body, days: &days, parser: parser) > 0 {
                    filesParsed.append(rawName)
                }
            }
        }

        // Apply ACTIVITY_MINUTE and ACTIVITY_STAGE totals cleanly for days without daily ACTIVITY summary
        for (iso, steps) in activityMinuteStepsByDay where steps > 0 {
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            if !hasDailyActivitySummaryForDay.contains(iso) {
                d.stepsCount = max(d.stepsCount ?? 0, steps)
            }
            days[iso] = d
        }
        for (iso, st) in activityStageTotalsByDay {
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            if !hasDailyActivitySummaryForDay.contains(iso) {
                if st.steps > 0 { d.stepsCount = max(d.stepsCount ?? 0, st.steps) }
                if st.kcal > 0 { d.activeKcal = max(d.activeKcal ?? 0, st.kcal) }
            }
            days[iso] = d
        }

        // Sort global HR chronologically once for fast cross-midnight sleep & workout HR joining
        allHrSamples.sort { $0.epoch < $1.epoch }
        let allSleepSpans: [ClosedRange<Int64>] = days.values.compactMap { d in
            guard let s = d.sleepSession?.startEpochSec, let e = d.sleepSession?.endEpochSec, e > s else { return nil }
            return s...e
        }

        // Pass 2: Fold cross-midnight sleep HR, sleeping-HR-first RHR, HR Dip (excluding ALL sleep spans!), and Recovery Slope
        let allHrDays = Set(hrByDay.keys).union(days.keys)
        for iso in allHrDays.sorted() {
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            let daySamples = hrByDay[iso] ?? []
            var sleepPts: [TimedBiometricPoint] = []

            if var sess = d.sleepSession, let sEp = sess.startEpochSec, let eEp = sess.endEpochSec, eEp > sEp {
                // Combine previous day + current day HR so pre-midnight sleep (e.g. 23:15 -> 07:00) is NEVER dropped!
                let prevIso: String? = AppFormatters.parseIsoDay(iso, calendar: calendar)
                    .flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }
                    .map { AppFormatters.isoDayString(from: $0, calendar: calendar) }
                let combinedPool = (prevIso.flatMap { hrByDay[$0] } ?? []) + daySamples
                sleepPts = combinedPool
                    .filter { $0.epoch >= sEp - 300 && $0.epoch <= eEp + 300 }
                    .sorted { $0.epoch < $1.epoch }
                    .map { TimedBiometricPoint(minuteOfDay: $0.mod, value: $0.bpm, epochSec: $0.epoch) }
                if !sleepPts.isEmpty {
                    sess.sleepHrSamples = sleepPts
                    sess.sleepHrSourceLabel = "Amazfit Helio Strap (Zepp)"
                    let sleepMean = sleepPts.map(\.value).reduce(0.0, +) / Double(sleepPts.count)
                    // Resting HR from sleeping HR (10th percentile) first!
                    if d.restingHrBpm == nil, sleepPts.count >= 6 {
                        let sortedSleep = sleepPts.map(\.value).sorted()
                        let p10 = sortedSleep[max(0, Int(Double(sortedSleep.count) * 0.10))]
                        d.restingHrBpm = AppleHealthExportImporter.round1(p10)
                        d.dualSensorFusionLabel = d.dualSensorFusionLabel ?? "Amazfit Helio Strap (Zepp)"
                    }
                    // Awake daytime HR excluding ALL sleep spans (±30 min) so next-night bedtime never drags down HR Dip!
                    let awakeVals = daySamples.compactMap { s -> Double? in
                        let inSleep = allSleepSpans.contains { s.epoch >= ($0.lowerBound - 1800) && s.epoch <= ($0.upperBound + 1800) }
                        return inSleep ? nil : s.bpm
                    }
                    if awakeVals.count >= 6, let dayHr = WhoopPhysiologyEngine.robustMedian(awakeVals), dayHr > 35.0 {
                        sess.hrDipPct = AppleHealthExportImporter.round1(max(-10.0, min(40.0, (dayHr - sleepMean) / dayHr * 100.0)))
                    }
                    if let slope = WhoopPhysiologyEngine.computeNocturnalRecoverySlope(hrSamples: sleepPts, sleepStartEpoch: sEp, sleepEndEpoch: eEp, calendar: calendar) {
                        sess.recoverySlopeBpmPerHour = slope.slopeBpmPerHour
                        sess.nadirMinuteOfDay = slope.nadirMinuteOfDay
                    }
                    d.sleepSession = sess
                }
            }

            // Fallback RHR from awake 24h p10 ONLY when no sleep HR existed
            if d.restingHrBpm == nil, daySamples.count >= 6 {
                let sortedHrs = daySamples.map(\.bpm).sorted()
                let p10 = sortedHrs[max(0, Int(Double(sortedHrs.count) * 0.10))]
                d.restingHrBpm = AppleHealthExportImporter.round1(p10)
                d.dualSensorFusionLabel = d.dualSensorFusionLabel ?? "Amazfit Helio Strap (Zepp)"
            }

            if d.sleepSession != nil || d.restingHrBpm != nil || d.stepsCount != nil || d.activeKcal != nil || d.hrvMs != nil || d.spo2Percent != nil || d.bodyWeightKg != nil {
                days[iso] = d
            }
        }

        // Pass 3: Materialize SPORT workouts AFTER HEARTRATE_AUTO so workouts join real minute-by-minute HR & Karvonen zones!
        for sp in pendingSports {
            let startDt = Date(timeIntervalSince1970: TimeInterval(sp.startEp))
            let endEp = sp.startEp + Int64(sp.durSec)
            let iso = AppFormatters.isoDayString(from: startDt, calendar: calendar)
            let durMin = max(sp.durSec / 60, 1)

            let rhrRef = min(max(days[iso]?.restingHrBpm ?? norms.restingHrExpected, 38.0), 90.0)
            let wkHrSamples: [TimedBiometricPoint] = allHrSamples.compactMap { s in
                guard s.epoch >= sp.startEp - 60 && s.epoch <= endEp + 60 else { return nil }
                return TimedBiometricPoint(minuteOfDay: s.mod, value: s.bpm, epochSec: s.epoch)
            }
            var zoneSec6: [Int]? = nil
            var zoneMin6: [Int]? = nil
            var minHr: Int? = nil
            var maxHrWk: Int? = nil
            let computedAvgHr: Int
            if !wkHrSamples.isEmpty {
                var z6 = [0, 0, 0, 0, 0, 0]
                for idx in 0..<wkHrSamples.count {
                    let pt = wkHrSamples[idx]
                    let dtSec: Int = {
                        if idx + 1 < wkHrSamples.count, let a = pt.epochSec, let b = wkHrSamples[idx + 1].epochSec {
                            return min(max(Int(b - a), 15), 180)
                        }
                        return 60
                    }()
                    let z = DualSensorFusionEngine.karvonenZoneIndex(bpm: pt.value, rhrRef: rhrRef, maxHr: maxHr)
                    z6[min(max(z, 0), 5)] += dtSec
                }
                zoneSec6 = z6
                zoneMin6 = z6.map { Int((Double($0) / 60.0).rounded()) }
                let meanHr = wkHrSamples.map(\.value).reduce(0.0, +) / Double(wkHrSamples.count)
                computedAvgHr = Int(meanHr.rounded())
                minHr = wkHrSamples.map(\.value).min().map { Int($0.rounded()) }
                maxHrWk = wkHrSamples.map(\.value).max().map { Int($0.rounded()) }
            } else {
                computedAvgHr = Int((sp.rawAvgHr ?? 0).rounded())
            }

            // Always treat Zepp SPORT distance as meters; reject < 20 m indoor GPS drift!
            let distKm: Double? = sp.distanceMeters.flatMap { m in
                m >= 20.0 ? AppleHealthExportImporter.round1(m / 1000.0) : nil
            }
            let kcal = max(
                Int((sp.rawKcal ?? 0).rounded()),
                computedAvgHr > 60 ? DualSensorFusionEngine.estimateKeytelKcal(avgHr: Double(computedAvgHr), durationMin: Double(durMin), profile: profile) : durMin * 5
            )
            let (title, category) = mapZeppSportType(code: sp.typeCode, rawName: sp.rawTypeName)
            let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
                durationMin: durMin,
                kcal: kcal,
                avgHrBpm: computedAvgHr,
                rhrBpm: rhrRef,
                maxHrBpm: maxHr,
                banisterB: profile.sex.banisterB,
                hrSamples: wkHrSamples,
                hrZoneSeconds6: zoneSec6
            )
            let peakHrr = wkHrSamples.count >= 4 ? WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
                workoutHrSamples: wkHrSamples,
                postWorkoutHrSamples: allHrSamples.compactMap { s in
                    guard s.epoch > endEp && s.epoch <= endEp + 360 else { return nil }
                    return TimedBiometricPoint(minuteOfDay: s.mod, value: s.bpm, epochSec: s.epoch)
                },
                workoutEndEpochSec: endEp,
                rhrBpm: rhrRef,
                maxHrBpm: maxHr
            ) : nil

            let sLbl = AppFormatters.hhmmString(from: startDt, calendar: calendar)
            let eLbl = AppFormatters.hhmmString(from: Date(timeIntervalSince1970: TimeInterval(endEp)), calendar: calendar)
            let item = EffortEventItem(
                id: "zepp_exp_wk_\(iso)_\(sp.startEp)",
                title: title,
                timeRange: "\(sLbl) – \(eLbl)",
                durationMin: durMin,
                avgHrBpm: computedAvgHr,
                strainScore: ws.strain21,
                strainPct: ws.strainPct,
                categoryLabel: category,
                kcal: kcal,
                distanceKm: distKm,
                dateIso: iso,
                startEpochSec: sp.startEp,
                hrZoneMinutes6: zoneMin6,
                hrRecovery1MinBpm: peakHrr?.hrr1MinBpm,
                activeDurationSec: sp.durSec,
                totalDurationSec: sp.durSec,
                minHrBpm: minHr,
                maxHrBpm: maxHrWk,
                sourceName: "Amazfit Helio Strap (Zepp)",
                hrZoneSeconds6: zoneSec6,
                hrSamples: wkHrSamples.isEmpty ? nil : wkHrSamples,
                hrRecovery2MinBpm: peakHrr?.hrr2MinBpm,
                hrRecoveryPeakHrBpm: peakHrr?.peakHrBpm,
                hrRecoveryAfter1MinBpm: peakHrr?.hrAt1MinBpm,
                hrRecoveryPeakEpochSec: peakHrr?.peakEpochSec
            )
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            if !d.workouts.contains(where: { $0.id == item.id }) {
                let beforeCount = d.workouts.count
                d.workouts.append(item)
                d.workouts = WatchRawDaySnapshot.deduplicateWorkouts(d.workouts)
                if d.workouts.count > beforeCount {
                    workoutsCount += 1
                }
            }
            if let z6 = zoneMin6, z6.count >= 6 {
                var merged5 = d.hrZoneMinutes.count >= 5 ? Array(d.hrZoneMinutes.prefix(5)) : [0, 0, 0, 0, 0]
                for i in 0..<5 { merged5[i] += z6[i + 1] }
                d.hrZoneMinutes = merged5
                if z6[0] > 0 { d.hrZone0Minutes = (d.hrZone0Minutes ?? 0) + z6[0] }
            }
            days[iso] = d
        }

        // Pass 4: Compute consistent Bevel Sleep Score on imported Zepp nights
        for iso in days.keys.sorted() {
            guard var d = days[iso] else { continue }
            if let asleep = d.asleepMinutes, asleep >= RealBiometricDaySummary.minimumPrimarySleepMinutes {
                d.sleepPct = WhoopPhysiologyEngine.computeBevelSleepScore(
                    asleepMinutes: asleep,
                    inBedMinutes: d.inBedMinutes,
                    deepMinutes: d.deepMinutes,
                    remMinutes: d.remMinutes,
                    awakeMinutes: d.awakeMinutes,
                    awakeCount: (d.awakeMinutes ?? 0) >= 4 ? 1 : 0,
                    hrDipPct: d.sleepSession?.hrDipPct,
                    targetMinutes: norms.sleepTargetHours * 60.0,
                    deepTargetPct: norms.deepTargetPct,
                    remTargetPct: norms.remTargetPct
                )
            }
            days[iso] = d
        }

        guard !days.isEmpty else {
            return .error("No se encontraron registros válidos de Zepp en los archivos seleccionados.")
        }

        let sortedKeys = days.keys.sorted()
        return ExportParseResult(
            days: days,
            journalByDate: [:],
            filesParsed: Array(Set(filesParsed)).sorted(),
            workoutsCount: workoutsCount,
            journalEntriesCount: 0,
            earliestDateIso: sortedKeys.first,
            latestDateIso: sortedKeys.last,
            errorMessage: nil
        )
    }

    // MARK: - Per-Table Parsers

    private static func parseSleepRows(
        headers: [String],
        rows: [[String]],
        days: inout [String: RealBiometricDaySummary],
        parser: DateParserPool,
        calendar: Calendar
    ) -> Int {
        let dateCol = col(headers, "date", "day")
        let deepCol = col(headers, "deepsleeptime", "deep_sleep_time", "deep")
        let lightCol = col(headers, "shallowsleeptime", "shallow_sleep_time", "lightsleeptime", "light")
        let wakeCol = col(headers, "waketime", "wake_time", "awake")
        let remCol = col(headers, "remtime", "rem_time", "rem")
        let startCol = col(headers, "start", "starttime", "start_time")
        let stopCol = col(headers, "stop", "stoptime", "stop_time", "end")
        var count = 0

        for r in rows {
            let startEp = parser.parseEpoch(cell(r, startCol))
            let stopEp = parser.parseEpoch(cell(r, stopCol))
            guard let iso = parser.extractDateIso(cell(r, dateCol))
                ?? stopEp.map({ AppFormatters.isoDayString(from: Date(timeIntervalSince1970: TimeInterval($0)), calendar: calendar) }) else {
                continue
            }
            let deepMin = normalizeSleepMinutes(parseNum(cell(r, deepCol)))
            let lightMin = normalizeSleepMinutes(parseNum(cell(r, lightCol)))
            let remMin = normalizeSleepMinutes(parseNum(cell(r, remCol)))
            let wakeMin = normalizeSleepMinutes(parseNum(cell(r, wakeCol)))
            let asleepMin = deepMin + lightMin + remMin
            guard asleepMin >= RealBiometricDaySummary.minimumPrimarySleepMinutes else { continue }

            let inBedMin: Int = {
                if let s = startEp, let e = stopEp, e > s {
                    return max(Int((e - s) / 60), asleepMin + wakeMin)
                }
                return asleepMin + wakeMin
            }()
            let effPct = inBedMin > 0 ? min(100, max(1, Int((Double(asleepMin) / Double(inBedMin) * 100.0).rounded()))) : nil

            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            d.asleepMinutes = asleepMin
            d.inBedMinutes = inBedMin
            d.deepMinutes = deepMin > 0 ? deepMin : nil
            d.remMinutes = remMin > 0 ? remMin : nil
            d.coreMinutes = lightMin > 0 ? lightMin : nil
            d.awakeMinutes = wakeMin
            d.sleepSourceLabel = "Amazfit Helio Strap (Zepp)"
            d.sleepSession = SleepSessionDetail(
                startEpochSec: startEp,
                endEpochSec: stopEp,
                startTimeLabel: startEp.map { AppFormatters.hhmmString(from: Date(timeIntervalSince1970: TimeInterval($0)), calendar: calendar) },
                endTimeLabel: stopEp.map { AppFormatters.hhmmString(from: Date(timeIntervalSince1970: TimeInterval($0)), calendar: calendar) },
                startDateTimeLabel: startEp.map { AppFormatters.spanishShortDateAtTime(from: Date(timeIntervalSince1970: TimeInterval($0)), calendar: calendar) },
                sourceName: "Amazfit Helio Strap (Zepp)",
                awakeSeconds: wakeMin * 60,
                remSeconds: remMin > 0 ? remMin * 60 : nil,
                coreSeconds: lightMin > 0 ? lightMin * 60 : nil,
                deepSeconds: deepMin > 0 ? deepMin * 60 : nil,
                efficiencyPct: effPct,
                continuityPct: wakeMin == 0 ? 100 : max(25, min(100, 100 - Int((Double(wakeMin) * 0.75).rounded())))
            )
            days[iso] = d
            count += 1
        }
        return count
    }

    private static func parseHeartRateRows(
        headers: [String],
        rows: [[String]],
        hrByDay: inout [String: [(epoch: Int64, mod: Int, bpm: Double)]],
        allHr: inout [(epoch: Int64, mod: Int, bpm: Double)],
        parser: DateParserPool,
        calendar: Calendar
    ) -> Int {
        let dateCol = col(headers, "date")
        let timeCol = col(headers, "time", "timestamp")
        let hrCol = col(headers, "heartrate", "heart_rate", "hr")
        var count = 0

        for r in rows {
            guard let bpm = parseNum(cell(r, hrCol)), (30.0...230.0).contains(bpm) else { continue }
            let rawDate = cell(r, dateCol)
            let rawTime = cell(r, timeCol)
            var ep: Int64? = nil
            if !rawDate.isEmpty && !rawTime.isEmpty && rawTime.contains(":") {
                // If `rawTime` is already a full date-time (`2025-11-10 07:15:00 +0000`), parse it directly first!
                ep = parser.parseEpoch(rawTime) ?? parser.parseEpoch("\(rawDate) \(rawTime)")
            } else {
                ep = parser.parseEpoch(rawTime) ?? parser.parseEpoch(rawDate)
            }
            guard let ts = ep else { continue }
            let dt = Date(timeIntervalSince1970: TimeInterval(ts))
            let iso = AppFormatters.isoDayString(from: dt, calendar: calendar)
            let c = calendar.dateComponents([.hour, .minute], from: dt)
            let mod = ((c.hour ?? 0) * 60 + (c.minute ?? 0)) % 1440
            let tuple = (ts, mod, bpm)
            hrByDay[iso, default: []].append(tuple)
            allHr.append(tuple)
            count += 1
        }
        return count
    }

    private static func parseActivityRows(
        headers: [String],
        rows: [[String]],
        days: inout [String: RealBiometricDaySummary],
        seenDailyDays: inout Set<String>,
        parser: DateParserPool
    ) -> Int {
        let dateCol = col(headers, "date")
        let stepsCol = col(headers, "steps")
        let calCol = col(headers, "calories", "kcal")
        var count = 0
        for r in rows {
            guard let iso = parser.extractDateIso(cell(r, dateCol)) else { continue }
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            if let st = parseNum(cell(r, stepsCol)), st > 0 {
                d.stepsCount = max(d.stepsCount ?? 0, Int(st.rounded()))
            }
            if let kc = parseNum(cell(r, calCol)), kc > 0 {
                d.activeKcal = max(d.activeKcal ?? 0, Int(kc.rounded()))
            }
            days[iso] = d
            seenDailyDays.insert(iso)
            count += 1
        }
        return count
    }

    private static func parseActivityMinuteRows(
        headers: [String],
        rows: [[String]],
        stepsByDay: inout [String: Int],
        parser: DateParserPool
    ) -> Int {
        let dateCol = col(headers, "date", "time", "timestamp")
        let stepsCol = col(headers, "steps")
        var count = 0
        for r in rows {
            guard let st = parseNum(cell(r, stepsCol)), st > 0,
                  let iso = parser.extractDateIso(cell(r, dateCol)) else { continue }
            stepsByDay[iso, default: 0] += Int(st.rounded())
            count += 1
        }
        return count
    }

    private static func parseActivityStageRows(
        headers: [String],
        rows: [[String]],
        stageTotalsByDay: inout [String: (steps: Int, kcal: Int)],
        parser: DateParserPool
    ) -> Int {
        let dateCol = col(headers, "date")
        let stepsCol = col(headers, "steps")
        let calCol = col(headers, "calories", "kcal")
        var count = 0
        for r in rows {
            guard let iso = parser.extractDateIso(cell(r, dateCol)) else { continue }
            let st = Int((parseNum(cell(r, stepsCol)) ?? 0).rounded())
            let kc = Int((parseNum(cell(r, calCol)) ?? 0).rounded())
            var cur = stageTotalsByDay[iso] ?? (0, 0)
            cur.steps += max(st, 0)
            cur.kcal += max(kc, 0)
            stageTotalsByDay[iso] = cur
            count += 1
        }
        return count
    }

    private static func collectSportRows(
        headers: [String],
        rows: [[String]],
        parser: DateParserPool
    ) -> [RawSportEntry] {
        let typeCol = col(headers, "type", "sporttype")
        let startCol = col(headers, "starttime", "start_time", "start")
        let durCol = col(headers, "sporttime", "sport_time", "duration")
        let distCol = col(headers, "distance")
        let calCol = col(headers, "calories", "kcal")
        let hrCol = col(headers, "avgheartrate", "avg_heart_rate", "heartrate")
        var out: [RawSportEntry] = []

        for r in rows {
            guard let startEp = parser.parseEpoch(cell(r, startCol)) else { continue }
            let rawDur = parseNum(cell(r, durCol)) ?? 0
            guard rawDur >= 60 else { continue }
            let rawType = cell(r, typeCol)
            out.append(RawSportEntry(
                startEp: startEp,
                durSec: Int(rawDur.rounded()),
                distanceMeters: parseNum(cell(r, distCol)),
                rawKcal: parseNum(cell(r, calCol)),
                rawAvgHr: parseNum(cell(r, hrCol)),
                typeCode: Int((parseNum(rawType) ?? 0).rounded()),
                rawTypeName: rawType
            ))
        }
        return out
    }

    private static func parseBodyRows(
        headers: [String],
        rows: [[String]],
        days: inout [String: RealBiometricDaySummary],
        parser: DateParserPool,
        calendar: Calendar
    ) -> Int {
        let timeCol = col(headers, "time", "timestamp", "date")
        let weightCol = col(headers, "weight")
        let fatCol = col(headers, "fatrate", "bodyfat", "fat")
        var count = 0
        for r in rows {
            guard let ep = parser.parseEpoch(cell(r, timeCol)) else { continue }
            let iso = AppFormatters.isoDayString(from: Date(timeIntervalSince1970: TimeInterval(ep)), calendar: calendar)
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            if let wt = parseNum(cell(r, weightCol)), (25.0...250.0).contains(wt) {
                d.bodyWeightKg = AppleHealthExportImporter.round1(wt)
            }
            if let fat = parseNum(cell(r, fatCol)), (3.0...65.0).contains(fat) {
                d.bodyFatPct = AppleHealthExportImporter.round1(fat)
                if let wt = d.bodyWeightKg {
                    d.leanMassKg = AppleHealthExportImporter.round1(wt * (1.0 - fat / 100.0))
                }
            }
            days[iso] = d
            count += 1
        }
        return count
    }

    private static func parseHrvRows(
        headers: [String],
        rows: [[String]],
        days: inout [String: RealBiometricDaySummary],
        parser: DateParserPool
    ) -> Int {
        let dateCol = col(headers, "date", "time", "timestamp")
        let hrvCol = col(headers, "rmssd", "hrv", "value")
        var count = 0
        for r in rows {
            guard let v = parseNum(cell(r, hrvCol)), (5.0...250.0).contains(v) else { continue }
            guard let iso = parser.extractDateIso(cell(r, dateCol)) else { continue }
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            d.hrvMs = AppleHealthExportImporter.round1(v)
            d.hrvMethodLabel = "RMSSD · Zepp Export"
            days[iso] = d
            count += 1
        }
        return count
    }

    private static func parseSpo2Rows(
        headers: [String],
        rows: [[String]],
        days: inout [String: RealBiometricDaySummary],
        parser: DateParserPool
    ) -> Int {
        let dateCol = col(headers, "date", "time", "timestamp")
        let valCol = col(headers, "spo2", "oxygen", "value")
        var count = 0
        for r in rows {
            guard let v = parseNum(cell(r, valCol)), (75.0...100.0).contains(v) else { continue }
            guard let iso = parser.extractDateIso(cell(r, dateCol)) else { continue }
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            d.spo2Percent = AppleHealthExportImporter.round1(v)
            days[iso] = d
            count += 1
        }
        return count
    }

    // MARK: - Helpers

    private static func mapZeppSportType(code: Int, rawName: String) -> (title: String, category: String) {
        switch code {
        case 1, 8: return ("Correr (Zepp)", "Cardio")
        case 6: return ("Caminata (Zepp)", "Cardio")
        case 9, 10: return ("Ciclismo (Zepp)", "Cardio")
        case 14, 15: return ("Natación (Zepp)", "Cardio")
        case 16, 60, 61: return ("Entreno Fuerza / Libre (Zepp)", "Fuerza")
        case 17: return ("HIIT (Zepp)", "Cardio")
        case 23: return ("Remo (Zepp)", "Cardio")
        default:
            let lower = rawName.lowercased()
            if lower.contains("run") || lower.contains("corr") { return ("Correr (Zepp)", "Cardio") }
            if lower.contains("strength") || lower.contains("fuerza") || lower.contains("weight") { return ("Fuerza (Zepp)", "Fuerza") }
            if lower.contains("cycl") || lower.contains("bici") { return ("Ciclismo (Zepp)", "Cardio") }
            if lower.contains("walk") || lower.contains("camin") { return ("Caminata (Zepp)", "Cardio") }
            return ("Entreno (Zepp)", "Cardio")
        }
    }

    private static func normalizeSleepMinutes(_ raw: Double?) -> Int {
        guard let v = raw, v > 0 else { return 0 }
        return v > 1440.0 ? Int((v / 60.0).rounded()) : Int(v.rounded())
    }

    private static func cleanHeader(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .lowercased()
    }

    private static func col(_ headers: [String], _ candidates: String...) -> Int {
        for cand in candidates {
            if let exact = headers.firstIndex(of: cand) { return exact }
        }
        for cand in candidates {
            if let partial = headers.firstIndex(where: { $0.contains(cand) }) { return partial }
        }
        return -1
    }

    private static func cell(_ r: [String], _ idx: Int) -> String {
        (idx >= 0 && idx < r.count) ? r[idx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    private static func parseNum(_ raw: String) -> Double? {
        let s = raw.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: ".")
        return Double(s)
    }

    private static func parseCsv(_ text: String) -> [[String]] {
        let lines = text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let first = lines.first else { return [] }
        let sep: Character = first.filter { $0 == ";" }.count > first.filter { $0 == "," }.count ? ";" : ","
        return lines.map { line in
            var cols: [String] = []
            var cur = ""
            var inQuotes = false
            for ch in line {
                if ch == "\"" { inQuotes.toggle() }
                else if ch == sep && !inQuotes { cols.append(cur); cur = "" }
                else { cur.append(ch) }
            }
            cols.append(cur)
            return cols
        }
    }
}
