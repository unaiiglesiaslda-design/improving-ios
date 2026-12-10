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
    /// Overall 0...100 Light Hygiene Score (nil when no WHOOP `ambient@74` bins are present).
    let lightHygieneScore: Int?
    let morningAnchorLightMinutes: Int
    let eveningBrightLightMinutes: Int
    let nocturnalLightSpikes: Int
    let prcZone: CircadianLightPrcZone
    let prcActionTitle: String
    let prcActionDetail: String
    let modelConfidenceLabel: String
    let hasAmbientLightData: Bool
    /// True when within `[DLMO - 15 min, DLMO + 45 min]` and recent ambient light is still bright (`>= 45` ADC).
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
        var sleepSpans: [ClosedRange<Int64>] = []
        var weekdayMidpoints: [Double] = []
        var weekendMidpoints: [Double] = []

        for iso in trailIsos14 {
            guard let day = history[iso], day.hasRecordedSleep,
                  let sess = day.sleepSession,
                  let sEp = sess.startEpochSec, let eEp = sess.endEpochSec, eEp > sEp else { continue }
            sleepSpans.append(sEp...eEp)

            let midEp = (sEp + eEp) / 2
            let midDate = Date(timeIntervalSince1970: TimeInterval(midEp))
            let midComps = calendar.dateComponents([.hour, .minute, .weekday], from: midDate)
            let rawMidMod = Double((midComps.hour ?? 3) * 60 + (midComps.minute ?? 0))
            // Unwrap around midnight so 23:30 (-30) and 03:30 (+210) average cleanly
            let unwrappedMid = rawMidMod > 12 * 60 ? rawMidMod - 1440.0 : rawMidMod
            let wd = midComps.weekday ?? 2 // 1 = Sun, 7 = Sat
            if wd == 1 || wd == 7 {
                weekendMidpoints.append(unwrappedMid)
            } else {
                weekdayMidpoints.append(unwrappedMid)
            }

            if trailIsos7.contains(iso) {
                if let nadirMod = sess.nadirMinuteOfDay {
                    tMinAnchorCandidates.append(nadirMod)
                } else {
                    // Physiologically T_min sits ~2.0 h prior to natural wake
                    let wakeDate = Date(timeIntervalSince1970: TimeInterval(eEp))
                    let wc = calendar.dateComponents([.hour, .minute], from: wakeDate)
                    let wakeMod = (wc.hour ?? 7) * 60 + (wc.minute ?? 0)
                    tMinAnchorCandidates.append(((wakeMod - 120) % 1440 + 1440) % 1440)
                }
            }
        }

        // Gather real WHOOP ambient 5-min bins across trailing 7 days
        var ambientBins7: [WhoopBleFiveMinBin] = []
        for iso in trailIsos7 {
            if let bins = whoopCache[iso]?.sortedBins {
                ambientBins7.append(contentsOf: bins.filter { $0.ambientLightMedian != nil })
            }
        }
        ambientBins7.sort { $0.epochSec < $1.epochSec }

        let hasSleepHistory = !tMinAnchorCandidates.isEmpty
        let hasAmbientHistory = ambientBins7.count >= 6
        guard hasSleepHistory || hasAmbientHistory else { return nil }

        // Circular mean of physiological T_min anchors (default 04:30 if ambient-only day 1)
        let baselineTMinMod: Int = {
            guard !tMinAnchorCandidates.isEmpty else { return 4 * 60 + 30 }
            return circularMeanMinuteOfDay(tMinAnchorCandidates)
        }()

        // Build fast lookup by 5-min epoch grid
        let targetDayStart = Int64(calendar.startOfDay(for: targetDate).timeIntervalSince1970)
        let nowEpoch = Int64(now.timeIntervalSince1970)
        let todayIso = AppFormatters.isoDayString(from: now, calendar: calendar)
        let simEndEpoch: Int64 = (dateIso == todayIso)
            ? min(max(nowEpoch, targetDayStart), targetDayStart + 86_400)
            : (targetDayStart + 21 * 3600)
        let simStartEpoch = max(
            ambientBins7.first?.epochSec ?? (simEndEpoch - 24 * 3600),
            simEndEpoch - 7 * 86_400
        )

        var resolvedTMinMod = baselineTMinMod
        if hasAmbientHistory && simEndEpoch > simStartEpoch + 1800 {
            var ambByGrid: [Int64: Int] = [:]
            ambByGrid.reserveCapacity(ambientBins7.count)
            for b in ambientBins7 {
                let grid = (b.epochSec / 300) * 300
                if let med = b.ambientLightMedian {
                    ambByGrid[grid] = med
                }
            }

            // Initialize oscillator (x, xc, n) cleanly on the physiological baseline T_min limit cycle
            let startDate = Date(timeIntervalSince1970: TimeInterval(simStartEpoch))
            let sc = calendar.dateComponents([.hour, .minute], from: startDate)
            let startMod = (sc.hour ?? 0) * 60 + (sc.minute ?? 0)
            let hoursSinceTMinAtStart = Double(((startMod - baselineTMinMod) % 1440 + 1440) % 1440) / 60.0
            let initAngle = Double.pi - (2.0 * Double.pi * hoursSinceTMinAtStart / 24.0)
            var x = cos(initAngle)
            var xc = sin(initAngle)
            var nPhoto = 0.0

            let dtHours = 1.0 / 12.0 // 5 minutes
            var cursor = (simStartEpoch / 300) * 300
            while cursor < simEndEpoch {
                let isAsleep = sleepSpans.contains { $0.contains(cursor) }
                let lux: Double = {
                    if isAsleep { return 0.0 } // Eyelids closed during consolidated sleep
                    if let adc = ambByGrid[cursor] {
                        return estimatedLux(fromAmbientAdc: adc)
                    }
                    // Unobserved daytime gap: conservative indoor dim assumption so missing bins never distort phase
                    let dt = Date(timeIntervalSince1970: TimeInterval(cursor))
                    let hr = calendar.component(.hour, from: dt)
                    return (hr >= 8 && hr <= 20) ? 120.0 : 0.0
                }()

                let stepped = rk4StepForgerKronauer(x: x, xc: xc, n: nPhoto, lux: lux, dtHours: dtHours)
                x = stepped.x
                xc = stepped.xc
                nPhoto = stepped.n
                cursor += 300
            }

            // Extract current circadian phase from limit-cycle angle `phi = atan2(xc, x)`:
            // T_min occurs at (-1, 0) -> phi = pi; phase rotates clockwise (-2pi / 24h)
            let phi = atan2(xc, x)
            var deltaPhi = Double.pi - phi
            while deltaPhi < 0 { deltaPhi += 2.0 * Double.pi }
            while deltaPhi >= 2.0 * Double.pi { deltaPhi -= 2.0 * Double.pi }
            let hoursSinceTMinNow = (deltaPhi / (2.0 * Double.pi)) * 24.0

            let endDate = Date(timeIntervalSince1970: TimeInterval(simEndEpoch))
            let ec = calendar.dateComponents([.hour, .minute], from: endDate)
            let endMod = (ec.hour ?? 12) * 60 + (ec.minute ?? 0)
            let odeTMinMod = ((endMod - Int((hoursSinceTMinNow * 60.0).rounded())) % 1440 + 1440) % 1440

            // Clamp extreme single-day ODE drift to physiologically plausible ±180 min vs physiological anchor
            if hasSleepHistory {
                let rawDelta = signedCircularMinuteDiff(from: baselineTMinMod, to: odeTMinMod)
                let clampedDelta = min(max(rawDelta, -180), 180)
                resolvedTMinMod = ((baselineTMinMod + clampedDelta) % 1440 + 1440) % 1440
            } else {
                resolvedTMinMod = odeTMinMod
            }
        }

        // Derive canonical circadian landmarks from resolved T_min
        let dlmoMod = ((resolvedTMinMod - 7 * 60) % 1440 + 1440) % 1440
        let wmzStart = ((dlmoMod - 120) % 1440 + 1440) % 1440
        let wmzEnd = dlmoMod
        let peakStart = ((resolvedTMinMod + 10 * 60 + 30) % 1440 + 1440) % 1440
        let peakEnd = ((resolvedTMinMod + 13 * 60) % 1440 + 1440) % 1440
        let phaseShift = hasSleepHistory ? signedCircularMinuteDiff(from: baselineTMinMod, to: resolvedTMinMod) : 0

        // Social jetlag (weekend vs weekday midpoint diff)
        let socialJetlagMin: Int? = {
            guard !weekdayMidpoints.isEmpty && !weekendMidpoints.isEmpty else { return nil }
            let wdMean = weekdayMidpoints.reduce(0.0, +) / Double(weekdayMidpoints.count)
            let weMean = weekendMidpoints.reduce(0.0, +) / Double(weekendMidpoints.count)
            return Int(abs(weMean - wdMean).rounded())
        }()

        // Intersect Peak Strength Window with real Apple/Google Calendar free slots today!
        let alignedCal = intersectPeakWindowWithCalendar(
            peakStartMin: peakStart,
            peakEndMin: peakEnd,
            dayStartEpoch: targetDayStart,
            calendarBrief: calendarBrief,
            calendar: calendar
        )

        // Compute Light Hygiene Score (0...100) for target day + previous evening
        let targetDayBins = whoopCache[dateIso]?.sortedBins ?? []
        let nightBins = DualSensorFusionEngine.overnightBins(forWakeDateIso: dateIso, cache: whoopCache, calendar: calendar)
        let targetSummary = history[dateIso]
        let wakeEpoch: Int64? = targetSummary?.sleepSession?.endEpochSec
        let sleepStartEpoch: Int64? = targetSummary?.sleepSession?.startEpochSec

        let morningAnchorMins: Int = {
            let startWin: Int64 = wakeEpoch ?? (targetDayStart + 7 * 3600)
            let endWin = startWin + 90 * 60
            let bins = targetDayBins.filter { $0.epochSec >= startWin && $0.epochSec <= endWin }
            let bright = bins.filter { ($0.ambientLightMedian ?? 0) >= 600 }
            return bright.count * 5
        }()

        let eveningBrightMins: Int = {
            // Check 2 h before last night's sleep OR post-DLMO evening bins today
            let refEnd: Int64 = sleepStartEpoch ?? (targetDayStart + Int64(dlmoMod) * 60 + 2 * 3600)
            let refStart = refEnd - 2 * 3600
            let pool = (sleepStartEpoch != nil) ? nightBins : targetDayBins
            let bright = pool.filter {
                $0.epochSec >= refStart && $0.epochSec < refEnd && ($0.ambientLightMedian ?? 0) >= 120
            }
            return bright.count * 5
        }()

        let nocturnalSpikes = targetSummary?.sleepSession?.nocturnalLightSpikesCount ?? 0
        let todayAmbCount = targetDayBins.filter { $0.ambientLightMedian != nil }.count
            + nightBins.filter { $0.ambientLightMedian != nil }.count

        let lightHygieneScore: Int? = {
            guard todayAmbCount >= 6 else { return nil }
            // Morning light (up to +45 pts for >= 25 min), evening dimness (up to +35 pts), nocturnal darkness (+20 pts)
            let morningPts = min(45.0, (Double(morningAnchorMins) / 25.0) * 45.0)
            let eveningPenalty = min(35.0, Double(eveningBrightMins) * 0.65)
            let eveningPts = max(0.0, 35.0 - eveningPenalty)
            let nightPts = max(0.0, 20.0 - Double(nocturnalSpikes) * 10.0)
            return min(100, max(5, Int((morningPts + eveningPts + nightPts).rounded())))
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
            prcDetail = "La luz ahora mantiene tu alerta sin desplazar tu fase. Protege la oscuridad a partir de las \(CircadianDigitalTwinSnapshot.formatMinuteOfDay(dlmoMod))."
        } else {
            prcZone = .delay
            prcTitle = "Zona sensible: evita luz brillante"
            prcDetail = "Tu melatonina (DLMO) arranca sobre las \(CircadianDigitalTwinSnapshot.formatMinuteOfDay(dlmoMod)). Pantallas o focos intensos ahora retrasan tu reloj 20–40 min."
        }

        // Check if we are in the live DLMO dim-light haptic trigger window right now (`[DLMO - 15 min, DLMO + 45 min]`)
        let minsFromDlmo = signedCircularMinuteDiff(from: dlmoMod, to: nowMod)
        let recentAmbientMed: Int? = targetDayBins
            .filter { abs(nowEpoch - $0.epochSec) <= 20 * 60 }
            .compactMap(\.ambientLightMedian)
            .last
        let shouldHapticDlmo: Bool = {
            guard dateIso == todayIso, (-15...45).contains(minsFromDlmo) else { return false }
            if let amb = recentAmbientMed {
                return amb >= 45
            }
            return false
        }()

        let confidenceLabel = hasAmbientHistory
            ? (hasSleepHistory ? "Forger-Kronauer · Luz WHOOP 24/7 + Nadir" : "Forger-Kronauer · Luz WHOOP 24/7")
            : "Fase por sueño y nadir (sin luz 24/7 aún)"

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
            lightHygieneScore: lightHygieneScore,
            morningAnchorLightMinutes: morningAnchorMins,
            eveningBrightLightMinutes: eveningBrightMins,
            nocturnalLightSpikes: nocturnalSpikes,
            prcZone: prcZone,
            prcActionTitle: prcTitle,
            prcActionDetail: prcDetail,
            modelConfidenceLabel: confidenceLabel,
            hasAmbientLightData: hasAmbientHistory,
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
        var sinSum = 0.0
        var cosSum = 0.0
        for m in minutes {
            let ang = Double(((m % 1440) + 1440) % 1440) / 1440.0 * 2.0 * Double.pi
            sinSum += sin(ang)
            cosSum += cos(ang)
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
        let peakE = TimeInterval(dayStartEpoch + Int64(peakEndMin) * 60)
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
            let dayBins = whoopCache[iso]?.sortedBins ?? []
            let nightBins = DualSensorFusionEngine.overnightBins(forWakeDateIso: iso, cache: whoopCache, calendar: calendar)

            let qualDayBins = dayBins.filter { ($0.offWristSec ?? 0) < 180 && $0.meanSignalQuality != nil }
            if !qualDayBins.isEmpty {
                analyzedDays += 1
                for b in qualDayBins {
                    let sq = b.meanSignalQuality ?? 0
                    totalQualitySum += sq
                    totalQualityBins += 1
                    if b.avgHrBpm >= 110.0 {
                        workoutTotal += 1
                        if sq <= 250 { workoutLow += 1 }
                    }
                }
            }

            if let sess = history[iso]?.sleepSession, let sEp = sess.startEpochSec, let eEp = sess.endEpochSec, eEp > sEp {
                let nQual = nightBins.filter {
                    $0.epochSec >= sEp && $0.epochSec <= eEp && ($0.offWristSec ?? 0) < 180 && $0.meanSignalQuality != nil
                }
                if nQual.count >= 6 {
                    let lowCount = nQual.filter { ($0.meanSignalQuality ?? 0) <= 250 }.count
                    nightTotal += nQual.count
                    nightLow += lowCount
                    let pct = Double(lowCount) / Double(nQual.count)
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
