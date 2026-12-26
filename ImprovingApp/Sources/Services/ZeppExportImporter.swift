import Foundation

/// Official Zepp / Amazfit account data export importer (GDPR / User Rights ZIP or extracted CSVs).
/// Supports:
/// - `SLEEP/SLEEP_*.csv` (`date`, `deepSleepTime`, `shallowSleepTime`, `wakeTime`, `REMTime`, `start`, `stop`)
/// - `HEARTRATE_AUTO/HEARTRATE_AUTO_*.csv` & `HEARTRATE/HEARTRATE_*.csv` (`date`, `time`, `heartRate`)
/// - `ACTIVITY/ACTIVITY_*.csv` (`date`, `steps`, `distance`, `calories`)
/// - `SPORT/SPORT_*.csv` (`type`, `startTime`, `sportTime`, `distance`, `calories`, `avgHeartRate`)
/// - `BODY/BODY_*.csv` (`time`/`timestamp`, `weight`, `bmi`, `fatRate`, `muscleRate`)
/// - Optional `HRV*.csv` & `SPO2*.csv` when present in newer Zepp exports
enum ZeppExportImporter {

    /// Quickly detects whether a URL (ZIP or CSV) belongs to an official Zepp / Amazfit data export.
    static func isZeppExportURL(_ url: URL) -> Bool {
        let lowerName = url.lastPathComponent.lowercased()
        if lowerName.hasSuffix(".zip") {
            if let entries = try? ZipArchiveReader.listEntries(in: url) {
                return entries.contains { e in
                    let p = e.name.lowercased()
                    return p.contains("heartrate_auto")
                        || p.contains("activity_minute")
                        || p.hasPrefix("sleep/sleep_")
                        || p.hasPrefix("sport/sport_")
                        || p.contains("/sleep/sleep_")
                        || p.contains("/heartrate_auto/")
                }
            }
            return false
        }
        guard lowerName.hasSuffix(".csv") || lowerName.hasSuffix(".txt") else { return false }
        if lowerName.contains("heartrate_auto") || lowerName.hasPrefix("sleep_") || lowerName.hasPrefix("sport_") || lowerName.hasPrefix("activity_") || lowerName.hasPrefix("body_") {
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

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let name = url.lastPathComponent
            if name.lowercased().hasSuffix(".zip") {
                if let entries = try? ZipArchiveReader.listEntries(in: url) {
                    var failedCsvReads = 0
                    for entry in entries where entry.name.lowercased().hasSuffix(".csv") {
                        if let data = try? ZipArchiveReader.readEntryData(entry, from: url) {
                            namedCsvs.append((entry.name, data))
                        } else {
                            failedCsvReads += 1
                        }
                    }
                    if namedCsvs.isEmpty && failedCsvReads > 0 {
                        sawEncryptedZip = true
                    }
                }
            } else if let data = try? Data(contentsOf: url) {
                namedCsvs.append((name, data))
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

        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: profile)
        let maxHr = Double(max(norms.maxHrBpm, 150))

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
                if parseSleepRows(headers: headers, rows: body, days: &days, calendar: calendar) > 0 {
                    filesParsed.append(rawName)
                }
            } else if headers.contains(where: { $0 == "heartrate" || $0 == "heart_rate" || $0 == "hr" }) && !headers.contains(where: { $0 == "sporttime" }) {
                if parseHeartRateRows(headers: headers, rows: body, hrByDay: &hrByDay, calendar: calendar) > 0 {
                    filesParsed.append(rawName)
                }
            } else if headers.contains(where: { $0 == "sporttime" || $0 == "sport_time" }) || (lowerName.contains("sport") && headers.contains("starttime")) {
                let n = parseSportRows(headers: headers, rows: body, days: &days, profile: profile, maxHr: maxHr, rhrFallback: norms.restingHrExpected, calendar: calendar)
                if n > 0 {
                    workoutsCount += n
                    filesParsed.append(rawName)
                }
            } else if headers.contains("steps") && (headers.contains("calories") || headers.contains("distance")) {
                if parseActivityRows(headers: headers, rows: body, days: &days) > 0 {
                    filesParsed.append(rawName)
                }
            } else if headers.contains("weight") && (headers.contains("bmi") || headers.contains("fatrate") || lowerName.contains("body")) {
                if parseBodyRows(headers: headers, rows: body, days: &days, calendar: calendar) > 0 {
                    filesParsed.append(rawName)
                }
            } else if headers.contains(where: { $0.contains("hrv") || $0.contains("rmssd") }) {
                if parseHrvRows(headers: headers, rows: body, days: &days, calendar: calendar) > 0 {
                    filesParsed.append(rawName)
                }
            } else if headers.contains(where: { $0.contains("spo2") || $0.contains("oxygen") }) {
                if parseSpo2Rows(headers: headers, rows: body, days: &days, calendar: calendar) > 0 {
                    filesParsed.append(rawName)
                }
            }
        }

        // Fold collected Zepp HR records into resting HR, sleeping mean HR, and HR Dip
        for (iso, samples) in hrByDay where !samples.isEmpty {
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            let sortedHrs = samples.map(\.bpm).sorted()
            if d.restingHrBpm == nil, sortedHrs.count >= 6 {
                let p10 = sortedHrs[max(0, Int(Double(sortedHrs.count) * 0.10))]
                d.restingHrBpm = AppleHealthExportImporter.round1(p10)
                d.dualSensorFusionLabel = d.dualSensorFusionLabel ?? "Amazfit Helio Strap (Zepp)"
            }
            if var sess = d.sleepSession, let sEp = sess.startEpochSec, let eEp = sess.endEpochSec, eEp > sEp {
                let sleepPts = samples
                    .filter { $0.epoch >= sEp - 300 && $0.epoch <= eEp + 300 }
                    .map { TimedBiometricPoint(minuteOfDay: $0.mod, value: $0.bpm, epochSec: $0.epoch) }
                if !sleepPts.isEmpty {
                    sess.sleepHrSamples = sleepPts
                    sess.sleepHrSourceLabel = "Amazfit Helio Strap (Zepp)"
                    let sleepMean = sleepPts.map(\.value).reduce(0.0, +) / Double(sleepPts.count)
                    let awakeVals = samples.filter { $0.epoch > eEp + 1800 || $0.epoch < sEp - 1800 }.map(\.bpm)
                    if awakeVals.count >= 10, let dayHr = WhoopPhysiologyEngine.robustMedian(awakeVals), dayHr > 35.0 {
                        sess.hrDipPct = AppleHealthExportImporter.round1(max(-10.0, min(40.0, (dayHr - sleepMean) / dayHr * 100.0)))
                    }
                    if let slope = WhoopPhysiologyEngine.computeNocturnalRecoverySlope(hrSamples: sleepPts, sleepStartEpoch: sEp, sleepEndEpoch: eEp, calendar: calendar) {
                        sess.recoverySlopeBpmPerHour = slope.slopeBpmPerHour
                        sess.nadirMinuteOfDay = slope.nadirMinuteOfDay
                    }
                    d.sleepSession = sess
                }
            }
            days[iso] = d
        }

        // Compute consistent Bevel Sleep Score on imported Zepp nights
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
                    targetMinutes: Double(norms.sleepTargetMinutes),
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
            let startEp = parseEpoch(cell(r, startCol), calendar: calendar)
            let stopEp = parseEpoch(cell(r, stopCol), calendar: calendar)
            guard let iso = extractDateIso(cell(r, dateCol), calendar: calendar)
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
                ep = parseEpoch("\(rawDate) \(rawTime)", calendar: calendar)
            } else {
                ep = parseEpoch(rawTime, calendar: calendar) ?? parseEpoch(rawDate, calendar: calendar)
            }
            guard let ts = ep else { continue }
            let dt = Date(timeIntervalSince1970: TimeInterval(ts))
            let iso = AppFormatters.isoDayString(from: dt, calendar: calendar)
            let c = calendar.dateComponents([.hour, .minute], from: dt)
            let mod = ((c.hour ?? 0) * 60 + (c.minute ?? 0)) % 1440
            hrByDay[iso, default: []].append((ts, mod, bpm))
            count += 1
        }
        return count
    }

    private static func parseActivityRows(
        headers: [String],
        rows: [[String]],
        days: inout [String: RealBiometricDaySummary]
    ) -> Int {
        let dateCol = col(headers, "date")
        let stepsCol = col(headers, "steps")
        let calCol = col(headers, "calories", "kcal")
        var count = 0
        for r in rows {
            guard let iso = extractDateIso(cell(r, dateCol)) else { continue }
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            if let st = parseNum(cell(r, stepsCol)), st > 0 {
                d.stepsCount = max(d.stepsCount ?? 0, Int(st.rounded()))
            }
            if let kc = parseNum(cell(r, calCol)), kc > 0 {
                d.activeKcal = max(d.activeKcal ?? 0, Int(kc.rounded()))
            }
            days[iso] = d
            count += 1
        }
        return count
    }

    private static func parseSportRows(
        headers: [String],
        rows: [[String]],
        days: inout [String: RealBiometricDaySummary],
        profile: UserPhysiologyProfile,
        maxHr: Double,
        rhrFallback: Double,
        calendar: Calendar
    ) -> Int {
        let typeCol = col(headers, "type", "sporttype")
        let startCol = col(headers, "starttime", "start_time", "start")
        let durCol = col(headers, "sporttime", "sport_time", "duration")
        let distCol = col(headers, "distance")
        let calCol = col(headers, "calories", "kcal")
        let hrCol = col(headers, "avgheartrate", "avg_heart_rate", "heartrate")
        var count = 0

        for r in rows {
            guard let startEp = parseEpoch(cell(r, startCol), calendar: calendar) else { continue }
            let rawDur = parseNum(cell(r, durCol)) ?? 0
            guard rawDur >= 60 else { continue }
            let durSec = Int(rawDur.rounded())
            let durMin = max(durSec / 60, 1)
            let endEp = startEp + Int64(durSec)
            let startDt = Date(timeIntervalSince1970: TimeInterval(startEp))
            let iso = AppFormatters.isoDayString(from: startDt, calendar: calendar)

            let rawDist = parseNum(cell(r, distCol))
            let distKm: Double? = rawDist.flatMap { $0 > 10 ? AppleHealthExportImporter.round1($0 / 1000.0) : ($0 > 0 ? AppleHealthExportImporter.round1($0) : nil) }
            let avgHr = Int((parseNum(cell(r, hrCol)) ?? 0).rounded())
            let kcal = max(Int((parseNum(cell(r, calCol)) ?? 0).rounded()), avgHr > 60 ? DualSensorFusionEngine.estimateKeytelKcal(avgHr: Double(avgHr), durationMin: Double(durMin), profile: profile) : durMin * 5)
            let sportTypeCode = Int((parseNum(cell(r, typeCol)) ?? 0).rounded())
            let (title, category) = mapZeppSportType(code: sportTypeCode, rawName: cell(r, typeCol))

            let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
                durationMin: durMin,
                kcal: kcal,
                avgHrBpm: avgHr,
                rhrBpm: rhrFallback,
                maxHrBpm: maxHr,
                banisterB: profile.sex.banisterB
            )
            let sLbl = AppFormatters.hhmmString(from: startDt, calendar: calendar)
            let eLbl = AppFormatters.hhmmString(from: Date(timeIntervalSince1970: TimeInterval(endEp)), calendar: calendar)
            let item = EffortEventItem(
                id: "zepp_exp_wk_\(iso)_\(startEp)",
                title: title,
                timeRange: "\(sLbl) – \(eLbl)",
                durationMin: durMin,
                avgHrBpm: avgHr,
                strainScore: ws.strain21,
                strainPct: ws.strainPct,
                categoryLabel: category,
                kcal: kcal,
                distanceKm: distKm,
                dateIso: iso,
                startEpochSec: startEp,
                activeDurationSec: durSec,
                totalDurationSec: durSec,
                sourceName: "Amazfit Helio Strap (Zepp)"
            )
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            if !d.workouts.contains(where: { $0.id == item.id }) {
                d.workouts.append(item)
            }
            days[iso] = d
            count += 1
        }
        return count
    }

    private static func parseBodyRows(
        headers: [String],
        rows: [[String]],
        days: inout [String: RealBiometricDaySummary],
        calendar: Calendar
    ) -> Int {
        let timeCol = col(headers, "time", "timestamp", "date")
        let weightCol = col(headers, "weight")
        let fatCol = col(headers, "fatrate", "bodyfat", "fat")
        var count = 0
        for r in rows {
            guard let ep = parseEpoch(cell(r, timeCol), calendar: calendar) else { continue }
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
        calendar: Calendar
    ) -> Int {
        let dateCol = col(headers, "date", "time", "timestamp")
        let hrvCol = col(headers, "rmssd", "hrv", "value")
        var count = 0
        for r in rows {
            guard let v = parseNum(cell(r, hrvCol)), (5.0...250.0).contains(v) else { continue }
            guard let iso = extractDateIso(cell(r, dateCol), calendar: calendar) else { continue }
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
        calendar: Calendar
    ) -> Int {
        let dateCol = col(headers, "date", "time", "timestamp")
        let valCol = col(headers, "spo2", "oxygen", "value")
        var count = 0
        for r in rows {
            guard let v = parseNum(cell(r, valCol)), (75.0...100.0).contains(v) else { continue }
            guard let iso = extractDateIso(cell(r, dateCol), calendar: calendar) else { continue }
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
        // Zepp SLEEP CSV stores minutes (rarely seconds > 1440)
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

    private static func extractDateIso(_ raw: String, calendar: Calendar = .current) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count >= 10 {
            let prefix = String(trimmed.prefix(10))
            let parts = prefix.split(separator: "-")
            if parts.count == 3 && parts[0].count == 4 && parts[1].count == 2 && parts[2].count == 2 {
                return prefix
            }
        }
        if let ep = parseEpoch(trimmed, calendar: calendar) {
            return AppFormatters.isoDayString(from: Date(timeIntervalSince1970: TimeInterval(ep)), calendar: calendar)
        }
        return nil
    }

    private static func parseEpoch(_ raw: String, calendar: Calendar) -> Int64? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if let num = Double(s), num >= 1_200_000_000 {
            // Handle both seconds and milliseconds Unix timestamps
            return num > 10_000_000_000 ? Int64(num / 1000.0) : Int64(num)
        }
        let fmts = [
            "yyyy-MM-dd HH:mm:ssZ",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss"
        ]
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = calendar.timeZone
        for f in fmts {
            df.dateFormat = f
            if let dt = df.date(from: s) {
                return Int64(dt.timeIntervalSince1970)
            }
        }
        return nil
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
