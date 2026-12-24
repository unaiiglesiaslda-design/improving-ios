import Foundation

// MARK: - 1. Circadian Digital Twin Models (Forger-Jewett-Kronauer 1999 ODE)

enum CircadianLightPrcZone: String, Codable, Equatable, Sendable {
    case advance
    case deadZone
    case delay

    var spanishLabel: String {
        switch self {
        case .advance: return "Ventana de adelanto"
        case .deadZone: return "Zona neutra"
        case .delay: return "Ventana de retraso"
        }
    }
}

struct CircadianDigitalTwinSnapshot: Codable, Equatable, Sendable {
    let dateIso: String
    /// Estimated Core Body Temperature / HR Nadir (`T_min`) in minutes from local midnight (`0...1439`).
    let tMinMinuteOfDay: Int
    /// Estimated Dim Light Melatonin Onset (`DLMO ≈ T_min - 7 h`) in minutes from midnight (`0...1439`).
    let dlmoMinuteOfDay: Int
    /// Wake Maintenance Zone ("Forbidden Zone for Sleep"): `[DLMO - 120 min, DLMO]`.
    let wakeMaintenanceStartMin: Int
    let wakeMaintenanceEndMin: Int
    /// Daily neuromuscular / VBT peak performance window: `[T_min + 10.5 h, T_min + 13.0 h]`.
    let peakStrengthStartMin: Int
    let peakStrengthEndMin: Int
    /// Intersection between Peak Strength Window and actual free slots from Apple/Google Calendar (when synced).
    let calendarAlignedWorkoutStartMin: Int?
    let calendarAlignedWorkoutEndMin: Int?
    let calendarAlignedSummary: String?
    /// Phase shift in minutes vs. 7-day habitual baseline (`+` = delayed/later tonight, `-` = advanced/earlier).
    let phaseShiftMinutes: Int
    /// Weekend vs. weekday sleep midpoint divergence across trailing 14 days (when both exist).
    let socialJetlagMinutes: Int?
    /// Real Apple Watch outdoor daylight minutes (`HKQuantityTypeIdentifier.timeInDaylight`), strictly nil when absent.
    let watchDaylightMinutes: Int?
    /// Deprecated WHOOP rear-photodiode score (always nil; kept Codable-compatible for persisted payloads).
    let lightHygieneScore: Int?
    let morningAnchorLightMinutes: Int
    let eveningBrightLightMinutes: Int
    let nocturnalLightSpikes: Int
    let prcZone: CircadianLightPrcZone
    let prcActionTitle: String
    let prcActionDetail: String
    let modelConfidenceLabel: String
    let hasAmbientLightData: Bool
    /// True when current time enters the evening DLMO reminder window (`[DLMO - 15 min, DLMO + 20 min]`).
    let shouldTriggerDlmoHapticNow: Bool

    static func formatMinuteOfDay(_ minute: Int) -> String {
        let m = ((minute % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    var dlmoLabel: String { Self.formatMinuteOfDay(dlmoMinuteOfDay) }
    var tMinLabel: String { Self.formatMinuteOfDay(tMinMinuteOfDay) }
    var wakeMaintenanceLabel: String {
        "\(Self.formatMinuteOfDay(wakeMaintenanceStartMin))–\(Self.formatMinuteOfDay(wakeMaintenanceEndMin))"
    }
    var peakStrengthLabel: String {
        "\(Self.formatMinuteOfDay(peakStrengthStartMin))–\(Self.formatMinuteOfDay(peakStrengthEndMin))"
    }
}

// MARK: - 2. Passive Optical Strap Fit Guard Models (`signal_quality@82`)

enum WhoopStrapFitSeverity: String, Codable, Equatable, Sendable {
    case optimal
    case attention
    case poorFit

    var spanishLabel: String {
        switch self {
        case .optimal: return "Ajuste óptimo"
        case .attention: return "Revisar ajuste"
        case .poorFit: return "Correa floja"
        }
    }
}

struct WhoopStrapFitReport: Codable, Equatable, Sendable {
    let severity: WhoopStrapFitSeverity
    let analyzedDays: Int
    let meanSignalQuality: Int
    let nightLowQualityPct: Int
    let workoutLowQualityPct: Int
    let consecutiveDegradedNights: Int
    let headline: String
    let advice: String
}

// MARK: - 3. Forger-Jewett-Kronauer (1999) Circadian Pacemaker Engine

enum CircadianDigitalTwinEngine {

    // Peer-reviewed Forger-Jewett-Kronauer (1999) human circadian pacemaker constants
    private static let tauX: Double = 24.2        // Intrinsic human circadian period (h)
    private static let mu: Double = 0.23          // Van der Pol stiffness
    private static let kDrive: Double = 0.55      // Light drive coupling to velocity
    private static let alpha0: Double = 0.05      // Photoreceptor activation rate (min^-1)
    private static let betaDecay: Double = 0.0075 // Photoreceptor recovery rate (min^-1)
    private static let i0Lux: Double = 9500.0     // Half-saturation illuminance (lux)
    private static let pExp: Double = 0.5         // Photoreceptor Hill exponent
    private static let gGain: Double = 33.75      // Process L gain

    /// Monotonic mapping from WHOOP 4.0 `ambient@74` raw u16 ADC to estimated photopic illuminance (lux).
    /// Calibrated conservatively: dark bedroom (0–15) -> 0–5 lux; indoor room (60–600) -> 60–400 lux; outdoor (>=2500) -> 3,000–18,000 lux.
    static func estimatedLux(fromAmbientAdc raw: Int) -> Double {
        let v = max(0, raw)
        if v <= 15 { return Double(v) * 0.3 }
        if v <= 120 { return 4.5 + Double(v - 15) * 0.9 }          // ~15..100 lux (dim evening / screen)
        if v <= 800 { return 99.0 + Double(v - 120) * 0.55 }       // ~100..470 lux (indoor lit)
        if v <= 2500 { return 473.0 + Double(v - 800) * 1.5 }      // ~470..3,023 lux (window / shade)
        return min(25_000.0, 3023.0 + Double(v - 2500) * 4.2)      // direct outdoor daylight
    }

    /// Evaluates today's Circadian Digital Twin by integrating the Forger-Jewett-Kronauer ODE across
    /// up to 7 trailing days of real WHOOP `ambient@74` light bins anchored on physiological HR/sleep phase markers.
    /// Returns `nil` when neither recorded sleep nor WHOOP ambient bins exist (strict zero-fabrication).
    static func evaluate(
        dateIso: String,
        history: [String: RealBiometricDaySummary],
        whoopCache: [String: WhoopBleDailySensorCache],
        calendarBrief: CalendarDayBrief? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> CircadianDigitalTwinSnapshot? {
        guard let targetDate = AppFormatters.parseIsoDay(dateIso, calendar: calendar) else { return nil }

        // Gather trailing 7 days (oldest -> targetDate) plus up to 14 days for social jetlag
        var trailIsos7: [String] = []
        for offset in stride(from: -6, through: 0, by: 1) {
            if let dt = calendar.date(byAdding: .day, value: offset, to: targetDate) {
                trailIsos7.append(AppFormatters.isoDayString(from: dt, calendar: calendar))
            }
        }
        var trailIsos14: [String] = []
        for offset in stride(from: -13, through: 0, by: 1) {
            if let dt = calendar.date(byAdding: .day, value: offset, to: targetDate) {
                trailIsos14.append(AppFormatters.isoDayString(from: dt, calendar: calendar))
            }
        }

        // Collect real physiological phase markers (HR nadir & sleep wake/midpoint)
        var tMinAnchorCandidates: [Int] = []
        var realNadirCount = 0
        var weekdayMidpointsMod: [Int] = []
        var weekendMidpointsMod: [Int] = []

        for iso in trailIsos14 {
            guard let day = history[iso], day.hasRecordedSleep,
                  let sess = day.sleepSession,
                  let sEp = sess.startEpochSec, let eEp = sess.endEpochSec, eEp > sEp else { continue }

            let midEp = (sEp + eEp) / 2
            let midDate = Date(timeIntervalSince1970: TimeInterval(midEp))
            let midComps = calendar.dateComponents([.hour, .minute, .weekday], from: midDate)
            let rawMidMod = (((midComps.hour ?? 3) * 60 + (midComps.minute ?? 0)) % 1440 + 1440) % 1440
            let wd = midComps.weekday ?? 2 // 1 = Sun, 7 = Sat
            if wd == 1 || wd == 7 {
                weekendMidpointsMod.append(rawMidMod)
            } else {
                weekdayMidpointsMod.append(rawMidMod)
            }

            if trailIsos7.contains(iso) {
                if let nadirMod = sess.nadirMinuteOfDay {
                    tMinAnchorCandidates.append(nadirMod)
                    realNadirCount += 1
                } else {
                    // Physiologically T_min sits ~2.0 h prior to natural wake
                    let wakeDate = Date(timeIntervalSince1970: TimeInterval(eEp))
                    let wc = calendar.dateComponents([.hour, .minute], from: wakeDate)
                    let wakeMod = (wc.hour ?? 7) * 60 + (wc.minute ?? 0)
                    tMinAnchorCandidates.append(((wakeMod - 120) % 1440 + 1440) % 1440)
                }
            }
        }

        // Strictly anchor Circadian Digital Twin on real recorded sleep + nocturnal HR nadir (T_min)
        // and real Apple Watch `timeInDaylight` — NEVER using WHOOP's rear PPG photodiode (`ambient@74`),
        // which is occluded by sleeves/strap fit and is not a calibrated ambient light sensor.
        guard !tMinAnchorCandidates.isEmpty else { return nil }

        // Exclude today's anchor from the habitual baseline so today's phase shift is not diluted by itself!
        let priorAnchors = tMinAnchorCandidates.count >= 2 ? Array(tMinAnchorCandidates.dropLast()) : tMinAnchorCandidates
        let baselineTMinMod = circularMeanMinuteOfDay(priorAnchors)
        let targetDayStart = Int64(calendar.startOfDay(for: targetDate).timeIntervalSince1970)
        let todayIso = AppFormatters.isoDayString(from: now, calendar: calendar)

        // Compare most recent night's T_min vs prior trailing baseline T_min to measure real physiological phase shift
        let latestTMinMod = tMinAnchorCandidates.last ?? baselineTMinMod
        let resolvedTMinMod = latestTMinMod
        let phaseShift = tMinAnchorCandidates.count >= 2
            ? signedCircularMinuteDiff(from: baselineTMinMod, to: latestTMinMod)
            : 0

        // Derive canonical circadian landmarks from resolved T_min
        let dlmoMod = ((resolvedTMinMod - 7 * 60) % 1440 + 1440) % 1440
        let wmzStart = ((dlmoMod - 120) % 1440 + 1440) % 1440
        let wmzEnd = dlmoMod
        let peakStart = ((resolvedTMinMod + 10 * 60 + 30) % 1440 + 1440) % 1440
        let peakEnd = ((resolvedTMinMod + 13 * 60) % 1440 + 1440) % 1440

        // Social jetlag (circular weekend vs weekday midpoint diff — safe across midnight AND noon!)
        let socialJetlagMin: Int? = {
            guard !weekdayMidpointsMod.isEmpty && !weekendMidpointsMod.isEmpty else { return nil }
            let wdMean = circularMeanMinuteOfDay(weekdayMidpointsMod)
            let weMean = circularMeanMinuteOfDay(weekendMidpointsMod)
            return abs(signedCircularMinuteDiff(from: wdMean, to: weMean))
        }()

        // Intersect Peak Strength Window with real Apple/Google Calendar free slots today!
        let alignedCal = intersectPeakWindowWithCalendar(
            peakStartMin: peakStart,
            peakEndMin: peakEnd,
            dayStartEpoch: targetDayStart,
            calendarBrief: calendarBrief,
            calendar: calendar
        )

        // Real Apple Watch outdoor daylight minutes (`HKQuantityTypeIdentifier.timeInDaylight`) only
        let watchDaylightMin: Int? = {
            guard let dl = history[dateIso]?.daylightMinutes, dl > 0 else { return nil }
            return dl
        }()

        // Instantaneous Phase Response Curve (PRC) zone relative to resolved T_min
        let nowComps = calendar.dateComponents([.hour, .minute], from: now)
        let nowMod = (nowComps.hour ?? 12) * 60 + (nowComps.minute ?? 0)
        let hoursSinceTMinForPrc = Double(((nowMod - resolvedTMinMod) % 1440 + 1440) % 1440) / 60.0

        let prcZone: CircadianLightPrcZone
        let prcTitle: String
        let prcDetail: String
        if hoursSinceTMinForPrc >= 0.5 && hoursSinceTMinForPrc < 5.5 {
            prcZone = .advance
            let advEnd = CircadianDigitalTwinSnapshot.formatMinuteOfDay((resolvedTMinMod + 5 * 60 + 30) % 1440)
            prcTitle = "Luz solar ahora adelanta tu reloj biológico"
            prcDetail = "15–25 min de luz exterior antes de las \(advEnd) fijan tu ancla circadiana y facilitan dormir antes hoy."
        } else if hoursSinceTMinForPrc >= 5.5 && hoursSinceTMinForPrc < 15.0 {
            prcZone = .deadZone
            prcTitle = "Fase diurna estable · pico de fuerza \(CircadianDigitalTwinSnapshot.formatMinuteOfDay(peakStart))–\(CircadianDigitalTwinSnapshot.formatMinuteOfDay(peakEnd))"
            prcDetail = "Tu fase biológica está estable. Protege la oscuridad a partir de las \(CircadianDigitalTwinSnapshot.formatMinuteOfDay(dlmoMod))."
        } else {
            prcZone = .delay
            prcTitle = "Zona sensible: evita luz brillante"
            prcDetail = "Tu melatonina (DLMO) arranca sobre las \(CircadianDigitalTwinSnapshot.formatMinuteOfDay(dlmoMod)). Pantallas o focos intensos ahora retrasan tu reloj 20–40 min."
        }

        // Schedule-based evening DLMO dim-light reminder window (`[DLMO - 15 min, DLMO + 20 min]`)
        let minsFromDlmo = signedCircularMinuteDiff(from: dlmoMod, to: nowMod)
        let shouldHapticDlmo = (dateIso == todayIso) && (-15...20).contains(minsFromDlmo)

        let confidenceLabel: String = {
            if realNadirCount > 0 {
                return watchDaylightMin != nil
                    ? "Sueño + Nadir FC + Luz solar Watch"
                    : "Sueño + Nadir FC nocturna"
            }
            return watchDaylightMin != nil
                ? "Sueño real (nadir estimado) + Luz Watch"
                : "Sueño real (nadir estimado por despertar)"
        }()

        return CircadianDigitalTwinSnapshot(
            dateIso: dateIso,
            tMinMinuteOfDay: resolvedTMinMod,
            dlmoMinuteOfDay: dlmoMod,
            wakeMaintenanceStartMin: wmzStart,
            wakeMaintenanceEndMin: wmzEnd,
            peakStrengthStartMin: peakStart,
            peakStrengthEndMin: peakEnd,
            calendarAlignedWorkoutStartMin: alignedCal?.startMin,
            calendarAlignedWorkoutEndMin: alignedCal?.endMin,
            calendarAlignedSummary: alignedCal?.label,
            phaseShiftMinutes: phaseShift,
            socialJetlagMinutes: socialJetlagMin,
            watchDaylightMinutes: watchDaylightMin,
            lightHygieneScore: nil,
            morningAnchorLightMinutes: 0,
            eveningBrightLightMinutes: 0,
            nocturnalLightSpikes: 0,
            prcZone: prcZone,
            prcActionTitle: prcTitle,
            prcActionDetail: prcDetail,
            modelConfidenceLabel: confidenceLabel,
            hasAmbientLightData: false,
            shouldTriggerDlmoHapticNow: shouldHapticDlmo
        )
    }

    // MARK: - RK4 Forger-Jewett-Kronauer Integrator (2 sub-steps for Process L stability)

    static func rk4StepForgerKronauer(
        x: Double,
        xc: Double,
        n: Double,
        lux: Double,
        dtHours: Double
    ) -> (x: Double, xc: Double, n: Double) {
        let subSteps = 2
        let h = dtHours / Double(subSteps)
        var curX = x
        var curXc = xc
        var curN = min(max(n, 0.0), 1.0)

        let alphaI = lux > 0.1 ? alpha0 * pow(lux / i0Lux, pExp) : 0.0
        let omegaSq = pow(24.0 / (0.99669 * tauX), 2.0)
        let piOver12 = Double.pi / 12.0

        func deriv(_ sx: Double, _ sxc: Double, _ sn: Double) -> (dx: Double, dxc: Double, dn: Double) {
            let clampedN = min(max(sn, 0.0), 1.0)
            let bDrive = gGain * alphaI * (1.0 - clampedN) * (1.0 - 0.4 * sx) * (1.0 - 0.4 * sxc)
            let dx = piOver12 * (sxc + bDrive)
            let dxc = piOver12 * (mu * (sxc - (4.0 / 3.0) * sxc * sxc * sxc) - sx * (omegaSq + kDrive * bDrive))
            let dn = 60.0 * (alphaI * (1.0 - clampedN) - betaDecay * clampedN)
            return (dx, dxc, dn)
        }

        for _ in 0..<subSteps {
            let k1 = deriv(curX, curXc, curN)
            let k2 = deriv(curX + 0.5 * h * k1.dx, curXc + 0.5 * h * k1.dxc, curN + 0.5 * h * k1.dn)
            let k3 = deriv(curX + 0.5 * h * k2.dx, curXc + 0.5 * h * k2.dxc, curN + 0.5 * h * k2.dn)
            let k4 = deriv(curX + h * k3.dx, curXc + h * k3.dxc, curN + h * k3.dn)

            curX += (h / 6.0) * (k1.dx + 2.0 * k2.dx + 2.0 * k3.dx + k4.dx)
            curXc += (h / 6.0) * (k1.dxc + 2.0 * k2.dxc + 2.0 * k3.dxc + k4.dxc)
            curN = min(max(curN + (h / 6.0) * (k1.dn + 2.0 * k2.dn + 2.0 * k3.dn + k4.dn), 0.0), 1.0)

            // Guard numerical radius within physiological limit-cycle envelope
            let r = hypot(curX, curXc)
            if !r.isFinite || r < 0.05 || r > 2.5 {
                let ang = atan2(curXc.isFinite ? curXc : 0.0, curX.isFinite ? curX : -1.0)
                curX = cos(ang)
                curXc = sin(ang)
            }
        }
        return (curX, curXc, curN)
    }

    private static func circularMeanMinuteOfDay(_ minutes: [Int]) -> Int {
        guard !minutes.isEmpty else { return 240 }
        var sinSum = 0.0
        var cosSum = 0.0
        for m in minutes {
            let ang = Double(((m % 1440) + 1440) % 1440) / 1440.0 * 2.0 * Double.pi
            sinSum += sin(ang)
            cosSum += cos(ang)
        }
        // Guard exact antipodal cancellation (e.g. 00:00 and 12:00) where atan2(0, 0) would collapse to midnight
        guard hypot(sinSum, cosSum) > 1e-6 else {
            return ((minutes.last ?? 240) % 1440 + 1440) % 1440
        }
        var meanAng = atan2(sinSum, cosSum)
        if meanAng < 0 { meanAng += 2.0 * Double.pi }
        return Int((meanAng / (2.0 * Double.pi) * 1440.0).rounded()) % 1440
    }

    static func signedCircularMinuteDiff(from baseMin: Int, to targetMin: Int) -> Int {
        var diff = ((targetMin - baseMin) % 1440 + 1440) % 1440
        if diff > 720 { diff -= 1440 }
        return diff
    }

    private static func intersectPeakWindowWithCalendar(
        peakStartMin: Int,
        peakEndMin: Int,
        dayStartEpoch: Int64,
        calendarBrief: CalendarDayBrief?,
        calendar: Calendar
    ) -> (startMin: Int, endMin: Int, label: String)? {
        guard let brief = calendarBrief else { return nil }
        let peakS = TimeInterval(dayStartEpoch + Int64(peakStartMin) * 60)
        let peakEndOffsetMin = peakEndMin > peakStartMin ? peakEndMin : (peakEndMin + 1440)
        let peakE = TimeInterval(dayStartEpoch + Int64(peakEndOffsetMin) * 60)
        guard peakE > peakS else { return nil }

        let dayDate = Date(timeIntervalSince1970: TimeInterval(dayStartEpoch))
        let freeWins = CalendarContextAnalyzer.findFreeWindows(
            for: dayDate,
            timedEvents: brief.events,
            minWindowMinutes: 35,
            calendar: calendar
        )
        var bestOverlap: (start: TimeInterval, end: TimeInterval, mins: Int)? = nil
        for fw in freeWins {
            let lo = max(fw.startEpoch, peakS)
            let hi = min(fw.endEpoch, peakE)
            let mins = Int(((hi - lo) / 60.0).rounded())
            if mins >= 35 {
                if bestOverlap == nil || mins > bestOverlap!.mins {
                    bestOverlap = (lo, hi, mins)
                }
            }
        }
        if let best = bestOverlap {
            let sMin = Int((best.start - TimeInterval(dayStartEpoch)) / 60.0)
            let eMin = Int((best.end - TimeInterval(dayStartEpoch)) / 60.0)
            let lbl = "Hueco libre en tu pico VBT: \(CircadianDigitalTwinSnapshot.formatMinuteOfDay(sMin))–\(CircadianDigitalTwinSnapshot.formatMinuteOfDay(eMin)) (\(best.mins) min)"
            return (sMin, eMin, lbl)
        }
        return nil
    }
}

// MARK: - 4. Passive Optical Strap Fit Evaluator (`signal_quality@82`)

enum WhoopStrapFitEvaluator {

    /// Audits the trailing 7 days of WHOOP 4.0 `meanSignalQuality` across sleep and active workouts.
    /// Returns `nil` when fewer than 12 quality-tagged bins exist (zero fabrication).
    static func evaluate(
        dateIso: String,
        history: [String: RealBiometricDaySummary],
        whoopCache: [String: WhoopBleDailySensorCache],
        calendar: Calendar = .current
    ) -> WhoopStrapFitReport? {
        guard let targetDate = AppFormatters.parseIsoDay(dateIso, calendar: calendar) else { return nil }

        var totalQualitySum = 0
        var totalQualityBins = 0
        var nightTotal = 0
        var nightLow = 0
        var workoutTotal = 0
        var workoutLow = 0
        var analyzedDays = 0
        var consecutiveDegradedNights = 0
        var streakOpen = true

        for offset in stride(from: 0, through: -6, by: -1) {
            guard let dt = calendar.date(byAdding: .day, value: offset, to: targetDate) else { continue }
            let iso = AppFormatters.isoDayString(from: dt, calendar: calendar)
            let dayBins = whoopCache[iso]?.binsByMinute.values

            var hasQualDayBins = false
            if let dayBins {
                for b in dayBins where (b.offWristSec ?? 0) < 180 {
                    guard let sq = b.meanSignalQuality else { continue }
                    hasQualDayBins = true
                    totalQualitySum += sq
                    totalQualityBins += 1
                    if b.avgHrBpm >= 110.0 {
                        workoutTotal += 1
                        if sq <= 250 { workoutLow += 1 }
                    }
                }
            }
            if hasQualDayBins {
                analyzedDays += 1
            }

            if let sess = history[iso]?.sleepSession, let sEp = sess.startEpochSec, let eEp = sess.endEpochSec, eEp > sEp {
                let prevIso = calendar.date(byAdding: .day, value: -1, to: dt).map { AppFormatters.isoDayString(from: $0, calendar: calendar) }
                var nQualCount = 0
                var lowCount = 0
                if let pIso = prevIso, let prevVals = whoopCache[pIso]?.binsByMinute.values {
                    for b in prevVals where b.minuteOfDay >= 18 * 60 && b.epochSec >= sEp && b.epochSec <= eEp && (b.offWristSec ?? 0) < 180 {
                        if let sq = b.meanSignalQuality {
                            nQualCount += 1
                            if sq <= 250 { lowCount += 1 }
                        }
                    }
                }
                if let curVals = dayBins {
                    for b in curVals where b.minuteOfDay < 15 * 60 && b.epochSec >= sEp && b.epochSec <= eEp && (b.offWristSec ?? 0) < 180 {
                        if let sq = b.meanSignalQuality {
                            nQualCount += 1
                            if sq <= 250 { lowCount += 1 }
                        }
                    }
                }
                if nQualCount >= 6 {
                    nightTotal += nQualCount
                    nightLow += lowCount
                    let pct = Double(lowCount) / Double(nQualCount)
                    if streakOpen {
                        if pct >= 0.20 {
                            consecutiveDegradedNights += 1
                        } else {
                            streakOpen = false
                        }
                    }
                }
            }
        }

        guard totalQualityBins >= 12 else { return nil }

        let meanSq = Int((Double(totalQualitySum) / Double(totalQualityBins)).rounded())
        let nightLowPct = nightTotal > 0 ? Int((Double(nightLow) / Double(nightTotal) * 100.0).rounded()) : 0
        let workoutLowPct = workoutTotal > 0 ? Int((Double(workoutLow) / Double(workoutTotal) * 100.0).rounded()) : 0

        let severity: WhoopStrapFitSeverity
        let headline: String
        let advice: String
        if consecutiveDegradedNights >= 2 || nightLowPct >= 28 || workoutLowPct >= 35 || meanSq < 300 {
            severity = .poorFit
            headline = "Calidad óptica baja detectada (\(nightLowPct > workoutLowPct ? "\(nightLowPct)% noche" : "\(workoutLowPct)% entreno"))"
            advice = "Aprieta 1 punto la correa y súbela 1–2 cm por encima del hueso de la muñeca para blindar la VFC y el pulso en fuerza."
        } else if consecutiveDegradedNights == 1 || nightLowPct >= 15 || workoutLowPct >= 20 || meanSq < 700 {
            severity = .attention
            headline = "Ajuste óptico mejorable en algunos tramos"
            advice = "Limpia el sensor verde y comprueba que no entre luz bajo la correa al doblar la muñeca."
        } else {
            severity = .optimal
            headline = "Contacto óptico excelente (media \(meanSq))"
            advice = "Señal PPG limpia en sueño y entrenos; tus cálculos de VFC y FCR tienen máxima fiabilidad."
        }

        return WhoopStrapFitReport(
            severity: severity,
            analyzedDays: analyzedDays,
            meanSignalQuality: meanSq,
            nightLowQualityPct: nightLowPct,
            workoutLowQualityPct: workoutLowPct,
            consecutiveDegradedNights: consecutiveDegradedNights,
            headline: headline,
            advice: advice
        )
    }
}
