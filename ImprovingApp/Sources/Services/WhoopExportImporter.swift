import Foundation

enum WhoopExportImporter {

    static func importURLs(
        _ urls: [URL],
        profile: UserPhysiologyProfile = UserPhysiologyProfile(),
        priorHistory: [String: RealBiometricDaySummary] = [:]
    ) -> ExportParseResult {
        guard !urls.isEmpty else { return .error("No se seleccionó ningún archivo.") }

        var appleUrls: [URL] = []
        var shortcutsUrls: [URL] = []
        var zeppUrls: [URL] = []
        var whoopUrls: [URL] = []
        for u in urls {
            let scoped = u.startAccessingSecurityScopedResource()
            defer { if scoped { u.stopAccessingSecurityScopedResource() } }
            if ZeppExportImporter.isZeppExportURL(u) {
                zeppUrls.append(u)
            } else if ShortcutsHealthSyncImporter.isShortcutsOrJsonHealthFile(url: u) {
                shortcutsUrls.append(u)
            } else if AppleHealthExportImporter.isAppleHealthFile(url: u) {
                appleUrls.append(u)
            } else {
                whoopUrls.append(u)
            }
        }

        let appleRes = appleUrls.isEmpty ? nil : AppleHealthExportImporter.importURLs(appleUrls, profile: profile)
        let zeppRes = zeppUrls.isEmpty ? nil : ZeppExportImporter.importURLs(zeppUrls, profile: profile)
        var namedCsvs: [(String, Data)] = []

        var totalCsvBytes: UInt64 = 0
        for url in whoopUrls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let name = url.lastPathComponent
            if name.lowercased().hasSuffix(".zip") {
                if let entries = try? ZipArchiveReader.listEntries(in: url) {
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
                        }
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

        let whoopRes = namedCsvs.isEmpty ? nil : parseNamedCsvs(namedCsvs)
        // If a non-ZIP file (e.g. generic .csv or extensionless Shortcuts/Health Auto Export file) had no WHOOP CSV columns,
        // fall back to ShortcutsHealthSyncImporter so valid inbox sync files are never rejected!
        if (whoopRes?.days.isEmpty ?? true) && !whoopUrls.isEmpty {
            for u in whoopUrls where !u.lastPathComponent.lowercased().hasSuffix(".zip") {
                shortcutsUrls.append(u)
            }
        }
        var merged: [String: RealBiometricDaySummary] = [:]
        var parsedFiles: [String] = []
        var totalWorkouts = 0
        var lastError: String? = nil

        if let a = appleRes {
            if !a.days.isEmpty {
                merged = mergeDays(existing: merged, imported: a.days)
                parsedFiles.append(contentsOf: a.filesParsed)
                totalWorkouts += a.workoutsCount
            } else if let e = a.errorMessage { lastError = e }
        }
        if let z = zeppRes {
            if !z.days.isEmpty {
                merged = mergeDays(existing: merged, imported: z.days)
                parsedFiles.append(contentsOf: z.filesParsed)
                totalWorkouts += z.workoutsCount
            } else if let e = z.errorMessage { lastError = e }
        }
        if let w = whoopRes {
            if !w.days.isEmpty {
                merged = mergeDays(existing: merged, imported: w.days)
                parsedFiles.append(contentsOf: w.filesParsed)
                totalWorkouts += w.workoutsCount
            } else if let e = w.errorMessage { lastError = e }
        }
        let seedPrior = mergeDays(existing: priorHistory, imported: merged)
        for sUrl in shortcutsUrls {
            let sRes = ShortcutsHealthSyncImporter.parseFileURL(sUrl, profile: profile, priorHistory: seedPrior)
            if !sRes.days.isEmpty {
                merged = mergeDays(existing: merged, imported: sRes.days)
                parsedFiles.append(contentsOf: sRes.filesParsed)
                totalWorkouts += sRes.workoutsCount
            } else if let e = sRes.errorMessage {
                lastError = e
            }
        }

        guard !merged.isEmpty else {
            return .error(lastError ?? "No se encontraron datos válidos de Apple Health, Atajos, Zepp o WHOOP.")
        }

        let sortedKeys = merged.keys.sorted()
        return ExportParseResult(
            days: merged,
            journalByDate: whoopRes?.journalByDate ?? [:],
            filesParsed: Array(Set(parsedFiles)),
            workoutsCount: totalWorkouts,
            journalEntriesCount: whoopRes?.journalEntriesCount ?? 0,
            earliestDateIso: sortedKeys.first,
            latestDateIso: sortedKeys.last,
            errorMessage: nil
        )
    }

    static func parseNamedCsvs(_ csvs: [(String, Data)]) -> ExportParseResult {
        var mutableDays: [String: RealBiometricDaySummary] = [:]
        var journalByDate: [String: [String: JournalCheckState]] = [:]
        var parsedFiles: [String] = []
        var workoutsCount = 0
        var journalCount = 0

        for (rawName, data) in csvs {
            guard var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { continue }
            if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
            let rows = parseCsv(text)
            guard rows.count >= 2 else { continue }
            let headers = rows[0].map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            let lowerName = rawName.lowercased()
            let joined = headers.joined(separator: "|")

            if lowerName.contains("physiological_cycles") || joined.contains("recovery score") || joined.contains("day strain") {
                ingestCycles(headers: headers, rows: Array(rows.dropFirst()), into: &mutableDays)
                parsedFiles.append((rawName as NSString).lastPathComponent)
            } else if lowerName.contains("sleep") || joined.contains("asleep duration") {
                ingestSleeps(headers: headers, rows: Array(rows.dropFirst()), into: &mutableDays)
                parsedFiles.append((rawName as NSString).lastPathComponent)
            } else if lowerName.contains("workout") || joined.contains("activity name") {
                workoutsCount += ingestWorkouts(headers: headers, rows: Array(rows.dropFirst()), into: &mutableDays)
                parsedFiles.append((rawName as NSString).lastPathComponent)
            } else if lowerName.contains("journal") || joined.contains("question text") {
                journalCount += ingestJournal(headers: headers, rows: Array(rows.dropFirst()), into: &journalByDate)
                parsedFiles.append((rawName as NSString).lastPathComponent)
            }
        }

        guard !mutableDays.isEmpty else {
            return .error("No se reconocieron columnas CSV de WHOOP.")
        }
        let keys = mutableDays.keys.sorted()
        return ExportParseResult(
            days: mutableDays,
            journalByDate: journalByDate,
            filesParsed: Array(Set(parsedFiles)),
            workoutsCount: workoutsCount,
            journalEntriesCount: journalCount,
            earliestDateIso: keys.first,
            latestDateIso: keys.last,
            errorMessage: nil
        )
    }

    private static func parseTimeRangeMinutes(_ range: String) -> (start: Int, end: Int)? {
        let parts = range.components(separatedBy: "-")
        guard parts.count == 2 else { return nil }
        func toMin(_ s: String) -> Int? {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
            guard t.count == 2, let h = Int(t[0]), let m = Int(t[1]), (0...23).contains(h), (0...59).contains(m) else { return nil }
            return h * 60 + m
        }
        guard let s = toMin(parts[0]), let e = toMin(parts[1]) else { return nil }
        return (s, e >= s ? e : e + 1440)
    }

    static func workoutsOverlapOrMatch(_ a: EffortEventItem, _ b: EffortEventItem) -> Bool {
        if a.id == b.id { return true }
        if a.title == b.title && a.timeRange == b.timeRange && a.timeRange != "Sesión" && a.timeRange != "Hoy" {
            return true
        }
        if let sa = a.startEpochSec, let sb = b.startEpochSec {
            let ea = sa + Int64(max(a.durationMin, 1) * 60)
            let eb = sb + Int64(max(b.durationMin, 1) * 60)
            let overlap = min(ea, eb) - max(sa, sb)
            let shorter = min(ea - sa, eb - sb)
            if overlap >= max(300, shorter / 2) || abs(sa - sb) <= 600 {
                return true
            }
        }
        if let ra = parseTimeRangeMinutes(a.timeRange), let rb = parseTimeRangeMinutes(b.timeRange) {
            let overlap = min(ra.end, rb.end) - max(ra.start, rb.start)
            let shorter = max(min(ra.end - ra.start, rb.end - rb.start), 1)
            if overlap >= max(5, shorter / 2) || abs(ra.start - rb.start) <= 10 {
                return true
            }
        }
        return false
    }

    static func mergeDays(existing: [String: RealBiometricDaySummary], imported: [String: RealBiometricDaySummary]) -> [String: RealBiometricDaySummary] {
        var merged = imported
        for (iso, cur) in existing {
            if let imp = merged[iso] {
                let impHasFreshActivity = imp.activeKcal != nil || !imp.workouts.isEmpty || imp.hrZoneMinutes.reduce(0, +) > 0
                let zones = imp.hrZoneMinutes.reduce(0, +) > 0
                    ? imp.hrZoneMinutes
                    : cur.hrZoneMinutes
                // Time-overlap workout deduplication: prefer richer workout (strength sets/tonnage or real HK workout over auto-detected HR bout)
                var combinedWorkouts = imp.workouts
                for w in cur.workouts {
                    if let dupIdx = combinedWorkouts.firstIndex(where: { workoutsOverlapOrMatch($0, w) }) {
                        let existingImp = combinedWorkouts[dupIdx]
                        let curIsRicher = (w.totalSets != nil && existingImp.totalSets == nil)
                            || (existingImp.title.contains("(FC)") && !w.title.contains("(FC)"))
                            || (w.avgHrBpm > 0 && existingImp.avgHrBpm == 0)
                        if curIsRicher {
                            combinedWorkouts[dupIdx] = w
                        }
                    } else {
                        combinedWorkouts.append(w)
                    }
                }
                // Never downgrade true beat-to-beat RMSSD (from exportar.zip / HealthKit live / WHOOP) to Apple Shortcuts SDNN!
                let preserveExistingRmssd: Bool = {
                    guard let curHrv = cur.hrvMs, curHrv > 2.0,
                          let curLbl = cur.hrvMethodLabel, curLbl.hasPrefix("RMSSD") else { return false }
                    guard let impLbl = imp.hrvMethodLabel else { return true }
                    return !impLbl.hasPrefix("RMSSD")
                }()
                // Merge 5-minute stress/energy timelines by minuteOfDay so fresh syncs ALWAYS append/update
                // latest readings without losing earlier bins from the same day!
                let mergedStress5m: [TimedBiometricPoint] = {
                    if imp.stressSamples5m.isEmpty { return cur.stressSamples5m }
                    if cur.stressSamples5m.isEmpty { return imp.stressSamples5m }
                    var byMin: [Int: TimedBiometricPoint] = [:]
                    for p in cur.stressSamples5m { byMin[p.minuteOfDay] = p }
                    for p in imp.stressSamples5m { byMin[p.minuteOfDay] = p }
                    return byMin.keys.sorted().compactMap { byMin[$0] }
                }()
                // Energy is a cumulative curve: prefer the freshly recomputed timeline rather than
                // interleaving stale pre-upgrade energy points that would create sawtooth jumps!
                let mergedEnergy5m: [TimedBiometricPoint] = {
                    if imp.energySamples5m.isEmpty { return cur.energySamples5m }
                    if cur.energySamples5m.isEmpty { return imp.energySamples5m }
                    let impLast = imp.energySamples5m.last?.minuteOfDay ?? -1
                    let curLast = cur.energySamples5m.last?.minuteOfDay ?? -1
                    if impLast >= curLast || imp.energySamples5m.count >= cur.energySamples5m.count {
                        return imp.energySamples5m
                    }
                    return cur.energySamples5m
                }()
                let mergedStressAvg: Int? = mergedStress5m.isEmpty
                    ? (imp.stressScore ?? cur.stressScore)
                    : Int((mergedStress5m.map(\.value).reduce(0, +) / Double(mergedStress5m.count)).rounded())
                let mergedEnergyPct: Int? = mergedEnergy5m.last.map { Int($0.value.rounded()) }
                    ?? (imp.energyBankPercent ?? cur.energyBankPercent)

                // Preserve richer staged sleep session rather than letting a sparse sync downgrade it
                let keepCurSleepSession = (cur.sleepSession?.stages.count ?? 0) > (imp.sleepSession?.stages.count ?? 0)

                var combined = RealBiometricDaySummary(
                    dateIso: iso,
                    liveHrBpm: imp.liveHrBpm ?? cur.liveHrBpm,
                    restingHrBpm: imp.restingHrBpm ?? cur.restingHrBpm,
                    hrvMs: preserveExistingRmssd ? cur.hrvMs : (imp.hrvMs ?? cur.hrvMs),
                    hrvMethodLabel: preserveExistingRmssd ? cur.hrvMethodLabel : (imp.hrvMethodLabel ?? cur.hrvMethodLabel),
                    syncDiagnosticLine: imp.syncDiagnosticLine ?? cur.syncDiagnosticLine,
                    respRateRpm: imp.respRateRpm ?? cur.respRateRpm,
                    wristTempDeltaC: imp.wristTempDeltaC ?? cur.wristTempDeltaC,
                    wristTempAbsoluteC: imp.wristTempAbsoluteC ?? cur.wristTempAbsoluteC,
                    spo2Percent: imp.spo2Percent ?? cur.spo2Percent,
                    asleepMinutes: imp.asleepMinutes ?? cur.asleepMinutes,
                    inBedMinutes: imp.inBedMinutes ?? cur.inBedMinutes,
                    deepMinutes: imp.deepMinutes ?? cur.deepMinutes,
                    remMinutes: imp.remMinutes ?? cur.remMinutes,
                    coreMinutes: imp.coreMinutes ?? cur.coreMinutes,
                    awakeMinutes: imp.awakeMinutes ?? cur.awakeMinutes,
                    sleepPct: imp.sleepPct ?? cur.sleepPct,
                    sleepDebtMinutes: imp.sleepDebtMinutes ?? cur.sleepDebtMinutes,
                    sleepSession: keepCurSleepSession ? cur.sleepSession : (imp.sleepSession ?? cur.sleepSession),
                    strain21: impHasFreshActivity ? (imp.strain21 ?? cur.strain21) : (cur.strain21 ?? imp.strain21),
                    strainPct: impHasFreshActivity ? (imp.strainPct ?? cur.strainPct) : (cur.strainPct ?? imp.strainPct),
                    // Keep RMSSD-derived recovery aligned with RMSSD HRV when preserving RMSSD!
                    recoveryPct: (preserveExistingRmssd && cur.recoveryPct != nil) ? cur.recoveryPct : (imp.recoveryPct ?? cur.recoveryPct),
                    stressScore: mergedStressAvg,
                    energyBankPercent: mergedEnergyPct,
                    stepsCount: imp.stepsCount ?? cur.stepsCount,
                    vo2MaxMlKgMin: imp.vo2MaxMlKgMin ?? cur.vo2MaxMlKgMin,
                    hrRecoveryBpm: imp.hrRecoveryBpm ?? cur.hrRecoveryBpm,
                    glucoseMgDl: imp.glucoseMgDl ?? cur.glucoseMgDl,
                    // Never wipe existing activeKcal to nil when partial sync lacks calorie samples!
                    activeKcal: imp.activeKcal ?? cur.activeKcal,
                    daylightMinutes: imp.daylightMinutes ?? cur.daylightMinutes,
                    sleepNoiseOver50Db: imp.sleepNoiseOver50Db ?? cur.sleepNoiseOver50Db,
                    bodyWeightKg: imp.bodyWeightKg ?? cur.bodyWeightKg,
                    bodyFatPct: imp.bodyFatPct ?? cur.bodyFatPct,
                    leanMassKg: imp.leanMassKg ?? cur.leanMassKg,
                    systolicBp: imp.systolicBp ?? cur.systolicBp,
                    diastolicBp: imp.diastolicBp ?? cur.diastolicBp,
                    hrZoneMinutes: zones,
                    hrZone0Minutes: impHasFreshActivity ? (imp.hrZone0Minutes ?? cur.hrZone0Minutes) : (cur.hrZone0Minutes ?? imp.hrZone0Minutes),
                    distanceKm: imp.distanceKm ?? cur.distanceKm,
                    elevationM: imp.elevationM ?? cur.elevationM,
                    avgPowerW: imp.avgPowerW ?? cur.avgPowerW,
                    avgCadenceRpm: imp.avgCadenceRpm ?? cur.avgCadenceRpm,
                    stressSeries24h: !imp.stressSeries24h.isEmpty ? imp.stressSeries24h : cur.stressSeries24h,
                    energySeries24h: !imp.energySeries24h.isEmpty ? imp.energySeries24h : cur.energySeries24h,
                    stressSamples5m: mergedStress5m,
                    energySamples5m: mergedEnergy5m,
                    strengthMinutes: max(cur.strengthMinutes, imp.strengthMinutes),
                    workouts: combinedWorkouts,
                    hrvSampleCount: preserveExistingRmssd ? (cur.hrvSampleCount ?? imp.hrvSampleCount) : (imp.hrvSampleCount ?? cur.hrvSampleCount),
                    detectedNapMinutes: imp.detectedNapMinutes ?? cur.detectedNapMinutes,
                    detectedNapSpans: imp.detectedNapSpans ?? cur.detectedNapSpans,
                    sleepPerformancePct: imp.sleepPerformancePct ?? cur.sleepPerformancePct,
                    dualSensorFusionLabel: imp.dualSensorFusionLabel ?? cur.dualSensorFusionLabel,
                    sleepSourceLabel: imp.sleepSourceLabel ?? cur.sleepSourceLabel,
                    stressSourceLabel: imp.stressSourceLabel ?? cur.stressSourceLabel,
                    hrvSourceDeviceLabel: preserveExistingRmssd ? (cur.hrvSourceDeviceLabel ?? imp.hrvSourceDeviceLabel) : (imp.hrvSourceDeviceLabel ?? cur.hrvSourceDeviceLabel),
                    watchBaselineHrvMs: imp.watchBaselineHrvMs ?? cur.watchBaselineHrvMs,
                    watchBaselineHrvLabel: imp.watchBaselineHrvLabel ?? cur.watchBaselineHrvLabel,
                    watchBaselineHrvSampleCount: imp.watchBaselineHrvSampleCount ?? cur.watchBaselineHrvSampleCount,
                    watchBaselineRhrBpm: imp.watchBaselineRhrBpm ?? cur.watchBaselineRhrBpm,
                    dualSensorConcordanceLabel: imp.dualSensorConcordanceLabel ?? cur.dualSensorConcordanceLabel,
                    whoopNightCoveragePct: imp.whoopNightCoveragePct ?? cur.whoopNightCoveragePct
                )
                // Strict real-sleep gating: never let stale or micro-sleep scores survive a merge!
                if !combined.hasRecordedSleep {
                    combined.sleepPct = nil
                    combined.sleepPerformancePct = nil
                    combined.recoveryPct = nil
                }
                merged[iso] = combined
            } else {
                merged[iso] = cur
            }
        }
        return merged
    }

    // MARK: - CSV Helpers (Strictly Zero Fabricated Values)

    private static func ingestCycles(headers: [String], rows: [[String]], into days: inout [String: RealBiometricDaySummary]) {
        let dateCol = col(headers, "cycle start time", "fecha", "date")
        let recCol = col(headers, "recovery score", "recuperacion")
        let rhrCol = col(headers, "resting heart rate", "frecuencia cardiaca en reposo")
        let hrvCol = col(headers, "heart rate variability", "vfc", "hrv")
        let strainCol = col(headers, "day strain", "esfuerzo")
        let spo2Col = col(headers, "blood oxygen", "spo2")
        let respCol = col(headers, "respiratory rate", "frecuencia respiratoria")
        let sleepCol = col(headers, "sleep performance", "asleep duration")

        for r in rows {
            guard let iso = extractDateIso(cell(r, dateCol)) else { continue }
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            d.recoveryPct = parseNum(cell(r, recCol)).map { Int($0.rounded()) } ?? d.recoveryPct
            d.restingHrBpm = parseNum(cell(r, rhrCol)) ?? d.restingHrBpm
            if let hrv = parseNum(cell(r, hrvCol)) {
                d.hrvMs = hrv
                d.hrvMethodLabel = "RMSSD · WHOOP"
            }
            if let s = parseNum(cell(r, strainCol)) {
                d.strain21 = s
                d.strainPct = min(max(Int(((s / 21.0) * 100.0).rounded()), 1), 100)
            }
            d.spo2Percent = parseNum(cell(r, spo2Col)) ?? d.spo2Percent
            d.respRateRpm = parseNum(cell(r, respCol)) ?? d.respRateRpm
            if let sl = parseNum(cell(r, sleepCol)) {
                if sl > 100 { d.asleepMinutes = Int(sl.rounded()) } else { d.sleepPct = Int(sl.rounded()) }
            }
            days[iso] = d
        }
    }

    private static func ingestSleeps(headers: [String], rows: [[String]], into days: inout [String: RealBiometricDaySummary]) {
        let dateCol = col(headers, "wake onset", "cycle start time", "fecha")
        let asleepCol = col(headers, "asleep duration")
        let inBedCol = col(headers, "in bed duration")
        let deepCol = col(headers, "deep (sws) duration", "deep")
        let remCol = col(headers, "rem duration", "rem")
        let perfCol = col(headers, "sleep performance")

        for r in rows {
            guard let iso = extractDateIso(cell(r, dateCol)) else { continue }
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            d.asleepMinutes = parseNum(cell(r, asleepCol)).map { Int($0.rounded()) } ?? d.asleepMinutes
            d.inBedMinutes = parseNum(cell(r, inBedCol)).map { Int($0.rounded()) } ?? d.inBedMinutes
            d.deepMinutes = parseNum(cell(r, deepCol)).map { Int($0.rounded()) } ?? d.deepMinutes
            d.remMinutes = parseNum(cell(r, remCol)).map { Int($0.rounded()) } ?? d.remMinutes
            d.sleepPct = parseNum(cell(r, perfCol)).map { Int($0.rounded()) } ?? d.sleepPct
            days[iso] = d
        }
    }

    private static func ingestWorkouts(headers: [String], rows: [[String]], into days: inout [String: RealBiometricDaySummary]) -> Int {
        let dateCol = col(headers, "workout start time", "cycle start time", "fecha")
        let nameCol = col(headers, "activity name", "actividad")
        let durCol = col(headers, "duration", "duracion")
        let hrCol = col(headers, "average hr", "hr")
        let strainCol = col(headers, "activity strain", "strain")
        let kcalCol = col(headers, "energy burned", "calories", "kcal")
        var count = 0

        for r in rows {
            guard let iso = extractDateIso(cell(r, dateCol)) else { continue }
            var d = days[iso] ?? RealBiometricDaySummary(dateIso: iso)
            let title = cell(r, nameCol).isEmpty ? "Entrenamiento" : cell(r, nameCol)
            let dur = Int((parseNum(cell(r, durCol)) ?? 0).rounded())
            let avgHr = Int((parseNum(cell(r, hrCol)) ?? 0).rounded())
            let kcal = Int((parseNum(cell(r, kcalCol)) ?? 0).rounded())
            let s21 = parseNum(cell(r, strainCol)) ?? WhoopPhysiologyEngine.computeWorkoutStrain(durationMin: max(dur, 1), kcal: kcal, avgHrBpm: avgHr).strain21
            d.workouts.append(
                EffortEventItem(
                    id: "wh_wk_\(iso)_\(d.workouts.count)",
                    title: title,
                    timeRange: "Sesión",
                    durationMin: max(dur, 1),
                    avgHrBpm: avgHr,
                    strainScore: s21,
                    strainPct: min(max(Int(((s21 / 21.0) * 100.0).rounded()), 2), 99),
                    categoryLabel: "WHOOP",
                    kcal: kcal,
                    dateIso: iso
                )
            )
            days[iso] = d
            count += 1
        }
        return count
    }

    private static func ingestJournal(headers: [String], rows: [[String]], into journal: inout [String: [String: JournalCheckState]]) -> Int {
        let dateCol = col(headers, "cycle start time", "date", "fecha")
        let qCol = col(headers, "question text", "question")
        let ansCol = col(headers, "answered yes", "answer")
        var count = 0
        for r in rows {
            guard let iso = extractDateIso(cell(r, dateCol)) else { continue }
            let q = cell(r, qCol)
            guard !q.isEmpty else { continue }
            let a = cell(r, ansCol).lowercased()
            let state: JournalCheckState = (a == "true" || a == "yes" || a == "si" || a == "sí" || a == "1") ? .yes : .no
            var map = journal[iso] ?? [:]
            map[q] = state
            journal[iso] = map
            count += 1
        }
        return count
    }

    private static func col(_ headers: [String], _ patterns: String...) -> Int {
        for p in patterns {
            if let i = headers.firstIndex(where: { $0.contains(p) }) { return i }
        }
        return -1
    }

    private static func cell(_ r: [String], _ idx: Int) -> String {
        (idx >= 0 && idx < r.count) ? r[idx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    private static func parseNum(_ raw: String) -> Double? {
        Double(raw.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: "."))
    }

    private static func extractDateIso(_ raw: String) -> String? {
        let prefix = String(raw.prefix(10))
        let parts = prefix.split(separator: "-")
        return (parts.count == 3 && parts[0].count == 4) ? prefix : nil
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
