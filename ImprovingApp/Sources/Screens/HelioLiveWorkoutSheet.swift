import SwiftUI
import UIKit
import CoreLocation
import Observation
import AppleWatchReader

/// Sport preset for live workouts recorded directly on iPhone powered by Amazfit Helio Strap / WHOOP BLE HR.
enum HelioLiveSportType: String, CaseIterable, Identifiable {
    case running = "Correr"
    case cycling = "Ciclismo"
    case strength = "Fuerza"
    case hiit = "HIIT"
    case walking = "Caminata"
    case functional = "Funcional"
    case rowing = "Remo"
    case other = "Cardio libre"

    var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .running: return "figure.run"
        case .cycling: return "figure.outdoor.cycle"
        case .strength: return "dumbbell.fill"
        case .hiit: return "flame.fill"
        case .walking: return "figure.walk"
        case .functional: return "figure.cross.training"
        case .rowing: return "figure.rower"
        case .other: return "heart.circle.fill"
        }
    }

    var categoryLabel: String {
        switch self {
        case .strength, .functional: return "Fuerza"
        default: return "Cardio"
        }
    }

    var supportsOutdoorGps: Bool {
        switch self {
        case .running, .cycling, .walking: return true
        default: return false
        }
    }

    var showsSpeedInsteadOfPace: Bool {
        self == .cycling
    }
}

/// Background-capable, pause-aware CoreLocation route & split collector for outdoor Helio live workouts.
@MainActor
@Observable
final class HelioLiveGpsTracker: NSObject, CLLocationManagerDelegate {
    @ObservationIgnored private let manager = CLLocationManager()

    var distanceMeters: Double = 0.0
    var elevationGainMeters: Double = 0.0
    var currentSpeedMps: Double = 0.0
    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    var isReducedAccuracy: Bool = false
    var routePoints: [WorkoutRoutePoint] = []
    var completedSplits: [WorkoutSplitItem] = []

    @ObservationIgnored private var lastLocation: CLLocation? = nil
    @ObservationIgnored private var lastElevationAnchorM: Double? = nil
    @ObservationIgnored private var isTracking: Bool = false
    @ObservationIgnored private var isPaused: Bool = false
    @ObservationIgnored private var nextSplitIndex: Int = 1
    @ObservationIgnored private var splitStartDistanceM: Double = 0.0
    @ObservationIgnored private var splitStartActiveSec: Double = 0.0
    @ObservationIgnored private var splitHrSum: Double = 0.0
    @ObservationIgnored private var splitHrCount: Int = 0
    @ObservationIgnored var activeElapsedProvider: (() -> Double)? = nil
    @ObservationIgnored var liveHrProvider: (() -> Int?)? = nil

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5.0
        authorizationStatus = manager.authorizationStatus
        isReducedAccuracy = (manager.accuracyAuthorization == .reducedAccuracy)
    }

    var isPermissionDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    func start() {
        distanceMeters = 0
        elevationGainMeters = 0
        currentSpeedMps = 0
        routePoints = []
        completedSplits = []
        lastLocation = nil
        lastElevationAnchorM = nil
        nextSplitIndex = 1
        splitStartDistanceM = 0
        splitStartActiveSec = 0
        splitHrSum = 0
        splitHrCount = 0
        isTracking = true
        isPaused = false
        authorizationStatus = manager.authorizationStatus
        isReducedAccuracy = (manager.accuracyAuthorization == .reducedAccuracy)

        if authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways {
            enableBackgroundUpdatesAndStart()
        }
    }

    func pause() {
        isPaused = true
        lastLocation = nil
        currentSpeedMps = 0
    }

    func resume() {
        isPaused = false
        lastLocation = nil
    }

    func stop() {
        isTracking = false
        isPaused = false
        lastLocation = nil
        currentSpeedMps = 0
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false
        manager.pausesLocationUpdatesAutomatically = true
    }

    func recordSplitHrSample(_ bpm: Int) {
        guard isTracking, !isPaused, (30...235).contains(bpm) else { return }
        splitHrSum += Double(bpm)
        splitHrCount += 1
    }

    /// Finalizes a partial trailing split (>= 150 m) when finishing a workout.
    func finalizeSplits(totalActiveSec: Double) -> [WorkoutSplitItem] {
        var out = completedSplits
        let remDist = distanceMeters - splitStartDistanceM
        let remSec = max(totalActiveSec - splitStartActiveSec, 1.0)
        if remDist >= 150.0 {
            let avgKmh = (remDist / 1000.0) / (remSec / 3600.0)
            let avgHr: Int? = splitHrCount > 0 ? Int((splitHrSum / Double(splitHrCount)).rounded()) : nil
            out.append(WorkoutSplitItem(
                index: nextSplitIndex,
                segmentKm: ((remDist / 1000.0) * 100.0).rounded() / 100.0,
                cumulativeKm: ((distanceMeters / 1000.0) * 100.0).rounded() / 100.0,
                durationSec: Int(remSec.rounded()),
                avgSpeedKmh: (avgKmh * 10.0).rounded() / 10.0,
                avgHrBpm: avgHr
            ))
        }
        return out
    }

    /// Downsamples route cleanly to `<= maxPoints` preserving start and end coordinates.
    func downsampledRoutePoints(maxPoints: Int = 240) -> [WorkoutRoutePoint] {
        guard routePoints.count > maxPoints, maxPoints >= 4 else { return routePoints }
        let strideVal = Double(routePoints.count - 1) / Double(maxPoints - 1)
        var out: [WorkoutRoutePoint] = []
        out.reserveCapacity(maxPoints)
        for i in 0..<maxPoints {
            let idx = min(Int((Double(i) * strideVal).rounded()), routePoints.count - 1)
            out.append(routePoints[idx])
        }
        return out
    }

    private func enableBackgroundUpdatesAndStart() {
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let st = manager.authorizationStatus
        let reduced = (manager.accuracyAuthorization == .reducedAccuracy)
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.authorizationStatus = st
            self.isReducedAccuracy = reduced
            guard self.isTracking else { return }
            if st == .authorizedWhenInUse || st == .authorizedAlways {
                self.enableBackgroundUpdatesAndStart()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            guard let self, self.isTracking, !self.isPaused else { return }
            let now = Date()
            for loc in locations {
                // Reject stale cached locations (> 15 s old) and poor horizontal fixes (> 30 m)
                guard abs(now.timeIntervalSince(loc.timestamp)) <= 15.0 else { continue }
                guard loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= 30.0 else { continue }

                if let prev = self.lastLocation {
                    let dt = max(loc.timestamp.timeIntervalSince(prev.timestamp), 0.5)
                    let step = loc.distance(from: prev)
                    let speed = step / dt
                    // Reject GPS teleports (> 35 m/s = 126 km/h) and stationary jitter (< 1.5 m)
                    if step >= 1.5 && speed <= 35.0 {
                        self.distanceMeters += step
                        self.currentSpeedMps = loc.speed >= 0 ? loc.speed : speed
                        self.checkForCompletedKmSplit()
                    }
                } else if loc.speed >= 0 {
                    self.currentSpeedMps = loc.speed
                }

                // Elevation hysteresis (>= 2.0 m gain with valid verticalAccuracy <= 30 m) prevents GPS noise inflation
                if loc.verticalAccuracy >= 0 && loc.verticalAccuracy <= 30.0 {
                    if let anchor = self.lastElevationAnchorM {
                        let diff = loc.altitude - anchor
                        if diff >= 2.0 && diff <= 40.0 {
                            self.elevationGainMeters += diff
                            self.lastElevationAnchorM = loc.altitude
                        } else if diff <= -2.0 && diff >= -40.0 {
                            self.lastElevationAnchorM = loc.altitude
                        }
                    } else {
                        self.lastElevationAnchorM = loc.altitude
                    }
                }

                self.lastLocation = loc
                let ep = Int64(loc.timestamp.timeIntervalSince1970)
                if self.routePoints.last.map({ ep - $0.epochSec >= 3 }) ?? true {
                    self.routePoints.append(WorkoutRoutePoint(
                        latitude: loc.coordinate.latitude,
                        longitude: loc.coordinate.longitude,
                        altitudeM: (loc.verticalAccuracy >= 0 && loc.verticalAccuracy <= 30.0) ? loc.altitude : nil,
                        speedMps: loc.speed >= 0 ? loc.speed : nil,
                        epochSec: ep
                    ))
                }
            }
        }
    }

    private func checkForCompletedKmSplit() {
        let targetDist = Double(nextSplitIndex) * 1000.0
        while distanceMeters >= targetDist {
            let nowActive = activeElapsedProvider?() ?? 0.0
            let segSec = max(nowActive - splitStartActiveSec, 1.0)
            let avgKmh = 3600.0 / segSec
            let avgHr: Int? = splitHrCount > 0 ? Int((splitHrSum / Double(splitHrCount)).rounded()) : liveHrProvider?()
            completedSplits.append(WorkoutSplitItem(
                index: nextSplitIndex,
                segmentKm: 1.0,
                cumulativeKm: Double(nextSplitIndex),
                durationSec: Int(segSec.rounded()),
                avgSpeedKmh: (avgKmh * 10.0).rounded() / 10.0,
                avgHrBpm: avgHr
            ))
            splitStartDistanceM = targetDist
            splitStartActiveSec = nowActive
            splitHrSum = 0
            splitHrCount = 0
            nextSplitIndex += 1
            AppHaptics.success()
            break
        }
    }
}

/// Store-owned live Helio / BLE Cardio workout controller:
/// - Wall-clock elapsed time (`Date()`) immune to iPhone screen lock / background suspension.
/// - Direct background BLE HR ingestion from `HelioStrapBLEReader` / `WhoopBLEReader` with O(1) running stats.
/// - Background GPS tracking, pause interval recording, per-km splits, haptic zone alerts & Lock Screen Live Activity.
@MainActor
@Observable
final class HelioLiveWorkoutController {
    var selectedSport: HelioLiveSportType = .running
    var enableGps: Bool = true
    var hapticZoneAlertsEnabled: Bool = true
    var keepScreenAwake: Bool = true

    var isActive: Bool = false
    var isPaused: Bool = false
    var sessionId: String = ""
    var startDate: Date? = nil
    var latestHrBpm: Int? = nil
    var liveZoneIndex: Int = 0
    var zoneSeconds6: [Int] = [0, 0, 0, 0, 0, 0]
    var recentHrTrace: [Double] = []
    var lastSavedSummary: String? = nil

    // O(1) running heart-rate accumulators (zero per-second array reductions in SwiftUI body!)
    private(set) var hrSum: Int = 0
    private(set) var hrCount: Int = 0
    private(set) var minHr: Int? = nil
    private(set) var maxHr: Int? = nil

    let gpsTracker = HelioLiveGpsTracker()

    @ObservationIgnored private var accumulatedActiveSec: TimeInterval = 0
    @ObservationIgnored private var lastResumeDate: Date? = nil
    @ObservationIgnored private var activePauseStartDate: Date? = nil
    @ObservationIgnored private(set) var pauseIntervals: [HelioHealthKitExportPauseInterval] = []
    @ObservationIgnored private var rawHrSamples: [(epoch: Int64, bpm: Int)] = []
    @ObservationIgnored private var lastHrIngestDate: Date? = nil
    @ObservationIgnored private var cachedRhr: Double = 55.0
    @ObservationIgnored private var cachedMaxHr: Double = 190.0
    @ObservationIgnored private var cachedProfile: UserPhysiologyProfile = UserPhysiologyProfile()
    @ObservationIgnored private var cachedSourceName: String = "Amazfit Helio Strap"

    var averageHrBpm: Int {
        hrCount > 0 ? Int((Double(hrSum) / Double(hrCount)).rounded()) : (latestHrBpm ?? 0)
    }

    func activeElapsedSeconds(at now: Date = Date()) -> Int {
        guard isActive else { return 0 }
        let liveSegment: TimeInterval = (!isPaused && lastResumeDate != nil)
            ? max(now.timeIntervalSince(lastResumeDate!), 0.0)
            : 0.0
        return Int((accumulatedActiveSec + liveSegment).rounded(.down))
    }

    func estimatedKcal(at now: Date = Date()) -> Int {
        let sec = activeElapsedSeconds(at: now)
        let avg = averageHrBpm
        guard sec >= 20, avg >= 50 else { return 0 }
        return DualSensorFusionEngine.estimateKeytelKcal(
            avgHr: Double(avg),
            durationMin: Double(sec) / 60.0,
            profile: cachedProfile
        )
    }

    func estimatedStrain(at now: Date = Date()) -> (strain21: Double, strainPct: Int) {
        let sec = activeElapsedSeconds(at: now)
        let avg = averageHrBpm
        guard sec >= 20, avg >= 50 else { return (0.0, 0) }
        return WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: max(sec / 60, 1),
            kcal: estimatedKcal(at: now),
            avgHrBpm: avg,
            rhrBpm: cachedRhr,
            maxHrBpm: cachedMaxHr,
            banisterB: cachedProfile.sex.banisterB,
            hrZoneSeconds6: zoneSeconds6
        )
    }

    func start(
        sport: HelioLiveSportType,
        enableGps: Bool,
        profile: UserPhysiologyProfile,
        rhr: Double,
        maxHr: Double,
        sourceName: String,
        initialHr: Int?
    ) {
        let now = Date()
        self.selectedSport = sport
        self.enableGps = enableGps
        self.cachedProfile = profile
        self.cachedRhr = rhr
        self.cachedMaxHr = maxHr
        self.cachedSourceName = sourceName

        self.sessionId = "helio_live_\(Int64(now.timeIntervalSince1970))"
        self.startDate = now
        self.lastResumeDate = now
        self.accumulatedActiveSec = 0
        self.activePauseStartDate = nil
        self.pauseIntervals = []
        self.rawHrSamples = []
        self.lastHrIngestDate = nil
        self.hrSum = 0
        self.hrCount = 0
        self.minHr = nil
        self.maxHr = nil
        self.latestHrBpm = initialHr
        self.liveZoneIndex = initialHr.map { DualSensorFusionEngine.karvonenZoneIndex(bpm: Double($0), rhrRef: rhr, maxHr: maxHr) } ?? 0
        self.zoneSeconds6 = [0, 0, 0, 0, 0, 0]
        self.recentHrTrace = initialHr.map { [Double($0)] } ?? []
        self.lastSavedSummary = nil
        self.isPaused = false
        self.isActive = true

        gpsTracker.activeElapsedProvider = { [weak self] in
            Double(self?.activeElapsedSeconds() ?? 0)
        }
        gpsTracker.liveHrProvider = { [weak self] in
            self?.latestHrBpm
        }
        if sport.supportsOutdoorGps && enableGps {
            gpsTracker.start()
        }
        #if os(iOS)
        if keepScreenAwake {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        #endif
        pushLiveActivity(now: now, force: true)
    }

    func togglePause(at now: Date = Date()) {
        guard isActive else { return }
        if isPaused {
            // Resuming
            if let ps = activePauseStartDate, now > ps {
                pauseIntervals.append(HelioHealthKitExportPauseInterval(pauseDate: ps, resumeDate: now))
            }
            activePauseStartDate = nil
            lastResumeDate = now
            lastHrIngestDate = now
            isPaused = false
            if selectedSport.supportsOutdoorGps && enableGps {
                gpsTracker.resume()
            }
        } else {
            // Pausing
            if let res = lastResumeDate {
                accumulatedActiveSec += max(now.timeIntervalSince(res), 0.0)
            }
            lastResumeDate = nil
            activePauseStartDate = now
            isPaused = true
            if selectedSport.supportsOutdoorGps && enableGps {
                gpsTracker.pause()
            }
        }
        pushLiveActivity(now: now, force: true)
    }

    /// Called directly by `ImprovingStore` BLE HR callbacks (works 100% even when iPhone screen is locked!).
    func ingestLiveHeartRate(bpm: Int, at now: Date = Date()) {
        guard isActive, (30...235).contains(bpm) else { return }
        latestHrBpm = bpm
        guard !isPaused else { return }

        let dtSec: Int = {
            if let prev = lastHrIngestDate {
                let raw = now.timeIntervalSince(prev)
                if raw < 0.75 { return 0 }
                return min(max(Int(raw.rounded()), 1), 15)
            }
            return 1
        }()
        guard dtSec > 0 else { return }
        lastHrIngestDate = now

        let ep = Int64(now.timeIntervalSince1970)
        rawHrSamples.append((ep, bpm))
        hrSum += bpm
        hrCount += 1
        minHr = min(minHr ?? bpm, bpm)
        maxHr = max(maxHr ?? bpm, bpm)
        recentHrTrace.append(Double(bpm))
        if recentHrTrace.count > 90 {
            recentHrTrace.removeFirst(recentHrTrace.count - 90)
        }
        gpsTracker.recordSplitHrSample(bpm)

        let z = min(max(DualSensorFusionEngine.karvonenZoneIndex(bpm: Double(bpm), rhrRef: cachedRhr, maxHr: cachedMaxHr), 0), 5)
        zoneSeconds6[z] += dtSec
        if z != liveZoneIndex && hrCount > 5 {
            if hapticZoneAlertsEnabled && (z >= 3 || liveZoneIndex >= 3) {
                AppHaptics.mediumImpact()
            }
        }
        liveZoneIndex = z
        pushLiveActivity(now: now, force: false)
    }

    func discard() {
        isActive = false
        isPaused = false
        gpsTracker.stop()
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
        WorkoutLiveActivityManager.shared.endAll()
    }

    func finishAndBuildWorkout(
        at endDate: Date = Date(),
        calendar: Calendar = .current
    ) -> (workout: EffortEventItem, pauseIntervals: [HelioHealthKitExportPauseInterval], summaryText: String) {
        if !isPaused, let res = lastResumeDate {
            accumulatedActiveSec += max(endDate.timeIntervalSince(res), 0.0)
        } else if let ps = activePauseStartDate, endDate > ps {
            pauseIntervals.append(HelioHealthKitExportPauseInterval(pauseDate: ps, resumeDate: endDate))
        }
        let startDt = startDate ?? endDate.addingTimeInterval(-max(accumulatedActiveSec, 60.0))
        let activeSec = max(Int(accumulatedActiveSec.rounded()), 60)
        let totalSec = max(Int(endDate.timeIntervalSince(startDt).rounded()), activeSec)
        let durMin = max(Int((Double(activeSec) / 60.0).rounded()), 1)
        let iso = AppFormatters.isoDayString(from: startDt, calendar: calendar)
        let startEp = Int64(startDt.timeIntervalSince1970)
        let endEp = Int64(endDate.timeIntervalSince1970)

        let splits = (selectedSport.supportsOutdoorGps && enableGps && gpsTracker.distanceMeters >= 150.0)
            ? gpsTracker.finalizeSplits(totalActiveSec: Double(activeSec))
            : []
        let routePts = (selectedSport.supportsOutdoorGps && enableGps)
            ? gpsTracker.downsampledRoutePoints(maxPoints: 240)
            : []
        let distKm: Double? = (selectedSport.supportsOutdoorGps && enableGps && gpsTracker.distanceMeters >= 50.0)
            ? ((gpsTracker.distanceMeters / 1000.0) * 100.0).rounded() / 100.0
            : nil
        let elevM: Double? = (gpsTracker.elevationGainMeters >= 2.0) ? gpsTracker.elevationGainMeters.rounded() : nil
        let pausesCopy = pauseIntervals

        // Extrema-preserving downsampling (keeps exact min & max per bucket so peak-anchored HRR NEVER clips true peak HR!)
        let timedHr = Self.downsamplePreservingExtrema(samples: rawHrSamples, maxPoints: 240, calendar: calendar)

        let avgHr = hrCount > 0 ? Int((Double(hrSum) / Double(hrCount)).rounded()) : 0
        let estKcal = avgHr >= 50
            ? DualSensorFusionEngine.estimateKeytelKcal(avgHr: Double(avgHr), durationMin: Double(activeSec) / 60.0, profile: cachedProfile)
            : durMin * 5
        let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: durMin,
            kcal: estKcal,
            avgHrBpm: avgHr,
            rhrBpm: cachedRhr,
            maxHrBpm: cachedMaxHr,
            banisterB: cachedProfile.sex.banisterB,
            hrSamples: timedHr,
            hrZoneSeconds6: zoneSeconds6
        )
        let peakHrr = WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
            workoutHrSamples: timedHr,
            postWorkoutHrSamples: [],
            workoutEndEpochSec: endEp,
            rhrBpm: cachedRhr,
            maxHrBpm: cachedMaxHr
        )

        let sLbl = AppFormatters.hhmmString(from: startDt, calendar: calendar)
        let eLbl = AppFormatters.hhmmString(from: endDate, calendar: calendar)
        let item = EffortEventItem(
            id: "helio_live_wk_\(iso)_\(startEp)",
            title: "\(selectedSport.rawValue) (Helio)",
            timeRange: "\(sLbl) – \(eLbl)",
            durationMin: durMin,
            avgHrBpm: avgHr,
            strainScore: ws.strain21,
            strainPct: ws.strainPct,
            categoryLabel: selectedSport.categoryLabel,
            kcal: estKcal,
            distanceKm: distKm,
            elevationM: elevM,
            dateIso: iso,
            startEpochSec: startEp,
            hrZoneMinutes6: zoneSeconds6.map { Int((Double($0) / 60.0).rounded()) },
            hrRecovery1MinBpm: peakHrr?.hrr1MinBpm,
            activeDurationSec: activeSec,
            totalDurationSec: totalSec,
            minHrBpm: minHr,
            maxHrBpm: maxHr,
            sourceName: cachedSourceName,
            hrZoneSeconds6: zoneSeconds6,
            hrSamples: timedHr,
            routePoints: routePts.isEmpty ? nil : routePts,
            splits: splits.isEmpty ? nil : splits,
            hrRecovery2MinBpm: peakHrr?.hrr2MinBpm,
            hrRecoveryPeakHrBpm: peakHrr?.peakHrBpm,
            hrRecoveryAfter1MinBpm: peakHrr?.hrAt1MinBpm,
            hrRecoveryPeakEpochSec: peakHrr?.peakEpochSec
        )

        var parts = ["\(durMin) min", "\(estKcal) kcal", String(format: "Esfuerzo %.1f", ws.strain21)]
        if avgHr > 0 { parts.append("\(avgHr) ppm media") }
        if let dk = distKm { parts.append(String(format: "%.2f km", dk)) }
        let summary = parts.joined(separator: " · ")

        isActive = false
        isPaused = false
        lastSavedSummary = summary
        gpsTracker.stop()
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
        WorkoutLiveActivityManager.shared.endAll()
        return (item, pausesCopy, summary)
    }

    /// Extrema-preserving HR downsampler so charts stay smooth AND peak-anchored HRR keeps exact true peak BPM!
    nonisolated static func downsamplePreservingExtrema(
        samples: [(epoch: Int64, bpm: Int)],
        maxPoints: Int,
        calendar: Calendar
    ) -> [TimedBiometricPoint] {
        guard !samples.isEmpty else { return [] }
        func toPoint(_ s: (epoch: Int64, bpm: Int)) -> TimedBiometricPoint {
            let c = calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(s.epoch)))
            let mod = ((c.hour ?? 0) * 60 + (c.minute ?? 0)) % 1440
            return TimedBiometricPoint(minuteOfDay: mod, value: Double(s.bpm), epochSec: s.epoch)
        }
        if samples.count <= maxPoints {
            return samples.map(toPoint)
        }
        let buckets = max(maxPoints / 2, 1)
        let step = Double(samples.count) / Double(buckets)
        var out: [TimedBiometricPoint] = []
        out.reserveCapacity(maxPoints)
        for b in 0..<buckets {
            let lo = Int(Double(b) * step)
            let hi = min(Int(Double(b + 1) * step), samples.count)
            guard lo < hi else { continue }
            var minItem = samples[lo]
            var maxItem = samples[lo]
            for i in lo..<hi {
                let s = samples[i]
                if s.bpm < minItem.bpm { minItem = s }
                if s.bpm > maxItem.bpm { maxItem = s }
            }
            if minItem.epoch <= maxItem.epoch {
                out.append(toPoint(minItem))
                if maxItem.epoch != minItem.epoch { out.append(toPoint(maxItem)) }
            } else {
                out.append(toPoint(maxItem))
                out.append(toPoint(minItem))
            }
        }
        return out
    }

    private func pushLiveActivity(now: Date, force: Bool) {
        guard isActive, let startDt = startDate else { return }
        let activeSec = activeElapsedSeconds(at: now)
        let activeTimerAnchor = isPaused ? nil : now.addingTimeInterval(-Double(activeSec))
        let subtitle: String = {
            if selectedSport.supportsOutdoorGps && enableGps && gpsTracker.distanceMeters >= 10 {
                return String(format: "%.2f km · Z%d", gpsTracker.distanceMeters / 1000.0, liveZoneIndex)
            }
            return "Zona \(liveZoneIndex) · \(cachedSourceName)"
        }()
        WorkoutLiveActivityManager.shared.startOrUpdate(
            sessionId: sessionId,
            startedAt: startDt,
            workoutTitle: selectedSport.rawValue,
            exerciseName: subtitle,
            weightKg: 0,
            liveHrBpm: latestHrBpm ?? 0,
            zoneIndex: liveZoneIndex,
            activeKcal: estimatedKcal(at: now),
            completedSetsCount: gpsTracker.completedSplits.count,
            currentRepCount: 0,
            currentPhaseLabel: isPaused ? "Pausado" : "En curso",
            lastConcentricVelMs: 0,
            estimatedRir: nil,
            avgDepthPct: nil,
            isResting: isPaused,
            restTargetHrBpm: nil,
            restIsReady: false,
            dualWristActive: false,
            asymmetryPct: nil,
            isPaused: isPaused,
            pausedElapsedSec: isPaused ? activeSec : nil,
            activeTimerStartDate: activeTimerAnchor,
            force: force
        )
    }
}

/// Live Workout Recorder powered by Amazfit Helio Strap (or WHOOP) live BLE heart rate + background outdoor GPS.
/// Backed by `store.helioLiveWorkout` so locking the screen or minimizing the sheet NEVER interrupts timing, HR, or GPS!
struct HelioLiveWorkoutSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var controller: HelioLiveWorkoutController
    var helioTelemetry: HelioLiveTelemetryState
    var whoopTelemetry: LiveBleTelemetryState

    @State private var showDiscardConfirm: Bool = false
    @State private var showShortFinishConfirm: Bool = false

    private var currentLiveHr: Int? {
        helioTelemetry.liveHrBpm ?? whoopTelemetry.liveHrBpm ?? controller.latestHrBpm
    }

    private var hasConnectedHrSensor: Bool {
        store.helioConnected || store.whoopConnected || currentLiveHr != nil
    }

    private var activeSourceLabel: String {
        if store.helioConnected || helioTelemetry.liveHrBpm != nil { return "Amazfit Helio Strap" }
        if store.whoopConnected || whoopTelemetry.liveHrBpm != nil { return "WHOOP BLE" }
        return "Sin sensor BLE conectado"
    }

    var body: some View {
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: store.userProfile, observedPeakHrBpm: store.observedPeakHrBpm90d)
        let rhr = store.restingHrBpm > 30 ? store.restingHrBpm : norms.restingHrExpected
        let maxHr = Double(max(norms.maxHrBpm, 150))

        NavigationStack {
            TimelineView(.periodic(from: .now, by: controller.isActive ? 1.0 : 60.0)) { context in
                let now = context.date
                let elapsedSec = controller.activeElapsedSeconds(at: now)
                let liveZone = controller.isActive
                    ? controller.liveZoneIndex
                    : (currentLiveHr.map { DualSensorFusionEngine.karvonenZoneIndex(bpm: Double($0), rhrRef: rhr, maxHr: maxHr) } ?? 0)
                let avgHr = controller.averageHrBpm
                let estKcal = controller.estimatedKcal(at: now)
                let liveStrain = controller.estimatedStrain(at: now)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if let done = controller.lastSavedSummary, !controller.isActive {
                            savedConfirmationCard(summary: done)
                        } else {
                            // Disconnected sensor warning
                            if !hasConnectedHrSensor {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundColor(BevelColors.amberStart)
                                        .padding(.top, 1)
                                    Text("No hay ninguna pulsera BLE emitiendo FC ahora mismo. Conecta tu Helio Strap para registrar zonas Karvonen, Esfuerzo y HRR reales.")
                                        .font(ImprovingFont.caption(11))
                                        .foregroundColor(BevelColors.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.amberSoftBg))
                            }

                            // GPS Permission Denied / Reduced Accuracy inline warning
                            if controller.selectedSport.supportsOutdoorGps && controller.enableGps && (controller.gpsTracker.isPermissionDenied || controller.gpsTracker.isReducedAccuracy) {
                                HStack(alignment: .center, spacing: 8) {
                                    Image(systemName: "location.slash.fill")
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundColor(BevelColors.coralHigh)
                                    Text(controller.gpsTracker.isPermissionDenied
                                         ? "Ubicación denegada: el GPS no podrá medir distancia ni ruta."
                                         : "Ubicación aproximada activa: activa «Ubicación precisa» para medir distancia y ritmo exactos.")
                                        .font(ImprovingFont.caption(11))
                                        .foregroundColor(BevelColors.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 4)
                                    Button("Ajustes") {
                                        if let url = URL(string: UIApplication.openSettingsURLString) {
                                            UIApplication.shared.open(url)
                                        }
                                    }
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.bold)
                                    .foregroundColor(BevelColors.skyBlue)
                                }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.coralSoftBg))
                            }

                            // Strap SportSession 0x0019 status 13 00 ("heart rate back to normal") prompt
                            if controller.isActive && helioTelemetry.sportSessionHrNormalAlert {
                                HStack(spacing: 8) {
                                    Image(systemName: "heart.circle.fill")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(BevelColors.emeraldEnd)
                                    Text("Tu Helio detectó FC en reposo. ¿Finalizar entreno?")
                                        .font(ImprovingFont.caption(11))
                                        .foregroundColor(BevelColors.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 4)
                                    Button("Seguir") {
                                        helioTelemetry.sportSessionHrNormalAlert = false
                                    }
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.textSecondary)
                                    Button("Finalizar") {
                                        if elapsedSec < 60 {
                                            showShortFinishConfirm = true
                                        } else {
                                            commitFinishWorkout()
                                        }
                                    }
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.bold)
                                    .foregroundColor(BevelColors.coralHigh)
                                }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.greenSoftBg))
                            }

                            // Live HR + Timer Hero Card
                            VStack(spacing: 10) {
                                HStack {
                                    Label(activeSourceLabel, systemImage: hasConnectedHrSensor ? "waveform.path.ecg" : "exclamationmark.triangle.fill")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(hasConnectedHrSensor ? BevelColors.skyBlue : BevelColors.amberStart)
                                    Spacer()
                                    Text(controller.isPaused ? "En pausa" : zoneName(liveZone))
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(controller.isPaused ? BevelColors.textMuted : zoneColor(liveZone)))
                                }

                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(currentLiveHr.map { "\($0)" } ?? "--")
                                        .font(.system(size: 56, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(controller.isActive ? zoneColor(liveZone) : BevelColors.textPrimary)
                                    Text("ppm")
                                        .font(ImprovingFont.caption(14))
                                        .foregroundColor(BevelColors.textSecondary)
                                }

                                Text(formatElapsed(elapsedSec))
                                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                                    .foregroundColor(BevelColors.textPrimary)

                                HStack(spacing: 8) {
                                    liveStatBox(title: "ESFUERZO", value: String(format: "%.1f", liveStrain.strain21), tint: BevelColors.amberStart)
                                    liveStatBox(title: "KCAL", value: "\(estKcal)", tint: BevelColors.coralHigh)
                                    liveStatBox(title: "MEDIA", value: avgHr > 0 ? "\(avgHr) ppm" : "--", tint: BevelColors.skyBlue)
                                }

                                if controller.selectedSport.supportsOutdoorGps && controller.enableGps && controller.isActive {
                                    let distKm = controller.gpsTracker.distanceMeters / 1000.0
                                    let paceOrSpeedText = formatPaceOrSpeed(
                                        distMeters: controller.gpsTracker.distanceMeters,
                                        elapsedSec: elapsedSec,
                                        isCycling: controller.selectedSport.showsSpeedInsteadOfPace
                                    )
                                    HStack(spacing: 8) {
                                        liveStatBox(title: "DISTANCIA", value: String(format: "%.2f km", distKm), tint: BevelColors.emeraldEnd)
                                        liveStatBox(title: controller.selectedSport.showsSpeedInsteadOfPace ? "VEL. MEDIA" : "RITMO MEDIO", value: paceOrSpeedText, tint: BevelColors.periwinkleStart)
                                        liveStatBox(title: "DESNIVEL", value: "+\(Int(controller.gpsTracker.elevationGainMeters.rounded())) m", tint: BevelColors.skyBlue)
                                    }
                                }

                                // Live HR Sparkline (when >= 4 points recorded)
                                if controller.isActive && controller.recentHrTrace.count >= 4 {
                                    liveHrSparkline(values: controller.recentHrTrace, tint: zoneColor(liveZone))
                                        .frame(height: 44)
                                        .padding(.top, 2)
                                }
                            }
                            .padding(16)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(BevelColors.card))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder((controller.isActive ? zoneColor(liveZone) : BevelColors.cardBorder).opacity(0.5), lineWidth: 1))

                            if !controller.isActive {
                                // Pre-workout configuration
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("ELIGE DISCIPLINA")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(BevelColors.textMuted)
                                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                        ForEach(HelioLiveSportType.allCases) { sport in
                                            let sel = controller.selectedSport == sport
                                            Button {
                                                AppHaptics.selection()
                                                controller.selectedSport = sport
                                            } label: {
                                                HStack(spacing: 7) {
                                                    Image(systemName: sport.sfSymbol)
                                                        .font(.system(size: 13, weight: .semibold))
                                                    Text(sport.rawValue)
                                                        .font(ImprovingFont.caption(12.5))
                                                        .fontWeight(.semibold)
                                                        .lineLimit(1)
                                                    Spacer()
                                                }
                                                .foregroundColor(sel ? .white : BevelColors.textPrimary)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 9)
                                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(sel ? BevelColors.emeraldEnd : BevelColors.cardSubtle))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    if controller.selectedSport.supportsOutdoorGps {
                                        Toggle(isOn: Binding(
                                            get: { controller.enableGps },
                                            set: { controller.enableGps = $0 }
                                        )) {
                                            Text("Registrar ruta, distancia y parciales km con GPS")
                                                .font(ImprovingFont.caption(12))
                                                .foregroundColor(BevelColors.textPrimary)
                                        }
                                        .tint(BevelColors.emeraldEnd)
                                        .padding(.top, 4)
                                    }
                                    Toggle(isOn: Binding(
                                        get: { controller.hapticZoneAlertsEnabled },
                                        set: { controller.hapticZoneAlertsEnabled = $0 }
                                    )) {
                                        Text("Avisos hápticos al cambiar de zona cardíaca")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.textPrimary)
                                    }
                                    .tint(BevelColors.emeraldEnd)

                                    Toggle(isOn: Binding(
                                        get: { controller.keepScreenAwake },
                                        set: { controller.keepScreenAwake = $0 }
                                    )) {
                                        Text("Mantener pantalla encendida durante la sesión")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.textPrimary)
                                    }
                                    .tint(BevelColors.emeraldEnd)
                                }
                                .padding(14)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(BevelColors.card))
                            } else {
                                // Live 5-Zone Breakdown (uses strictly Z1..Z5 denominator so bars reflect training distribution accurately!)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("TIEMPO POR ZONA KARVONEN")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(BevelColors.textMuted)
                                    let activeZoneSum = max(controller.zoneSeconds6[1...5].reduce(0, +), 1)
                                    ForEach(1..<6, id: \.self) { z in
                                        let sec = controller.zoneSeconds6[z]
                                        let frac = Double(sec) / Double(activeZoneSum)
                                        HStack(spacing: 8) {
                                            Text("Z\(z)")
                                                .font(ImprovingFont.caption(11))
                                                .fontWeight(.bold)
                                                .foregroundColor(zoneColor(z))
                                                .frame(width: 22, alignment: .leading)
                                            GeometryReader { geo in
                                                ZStack(alignment: .leading) {
                                                    Capsule().fill(BevelColors.cardSubtle)
                                                    Capsule().fill(zoneColor(z)).frame(width: max(geo.size.width * frac, sec > 0 ? 4 : 0))
                                                }
                                            }
                                            .frame(height: 8)
                                            Text(formatElapsed(sec))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundColor(BevelColors.textSecondary)
                                                .frame(width: 46, alignment: .trailing)
                                        }
                                    }
                                }
                                .padding(14)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(BevelColors.card))

                                // Live Km Splits (when outdoor GPS has completed >= 1 km)
                                if !controller.gpsTracker.completedSplits.isEmpty {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("PARCIALES POR KM")
                                            .font(ImprovingFont.microLabel(9.5))
                                            .foregroundColor(BevelColors.textMuted)
                                        ForEach(controller.gpsTracker.completedSplits.suffix(4)) { sp in
                                            HStack {
                                                Text("Km \(sp.index)")
                                                    .font(ImprovingFont.caption(11.5))
                                                    .fontWeight(.bold)
                                                    .foregroundColor(BevelColors.textPrimary)
                                                Spacer()
                                                Text(formatElapsed(sp.durationSec))
                                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                                    .foregroundColor(BevelColors.emeraldEnd)
                                                if let hr = sp.avgHrBpm {
                                                    Text("· \(hr) ppm")
                                                        .font(ImprovingFont.caption(11))
                                                        .foregroundColor(BevelColors.textSecondary)
                                                }
                                            }
                                        }
                                    }
                                    .padding(14)
                                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(BevelColors.card))
                                }
                            }

                            // Action Controls
                            if !controller.isActive {
                                Button {
                                    AppHaptics.mediumImpact()
                                    let nowEpoch = Int64(Date().timeIntervalSince1970)
                                    controller.start(
                                        sport: controller.selectedSport,
                                        enableGps: controller.enableGps,
                                        profile: store.userProfile,
                                        rhr: rhr,
                                        maxHr: maxHr,
                                        sourceName: hasConnectedHrSensor ? activeSourceLabel : "Amazfit Helio Strap",
                                        initialHr: currentLiveHr
                                    )
                                    if helioTelemetry.isChannelAuthenticated {
                                        store.startHelioNativeSportSession(
                                            sportRawName: controller.selectedSport.rawValue,
                                            startEpoch: nowEpoch
                                        )
                                    }
                                } label: {
                                    Label("Iniciar \(controller.selectedSport.rawValue)", systemImage: "play.fill")
                                        .font(ImprovingFont.caption(14))
                                        .fontWeight(.bold)
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 13)
                                        .background(Capsule().fill(BevelColors.emeraldEnd))
                                }
                                .buttonStyle(.plain)
                            } else {
                                HStack(spacing: 10) {
                                    Button {
                                        AppHaptics.lightImpact()
                                        let wasPaused = controller.isPaused
                                        controller.togglePause()
                                        if helioTelemetry.isChannelAuthenticated {
                                            let el = controller.activeElapsedSeconds()
                                            if wasPaused {
                                                store.resumeHelioNativeSportSession(elapsedSec: el)
                                            } else {
                                                store.pauseHelioNativeSportSession(elapsedSec: el)
                                            }
                                        }
                                    } label: {
                                        Label(controller.isPaused ? "Reanudar" : "Pausar", systemImage: controller.isPaused ? "play.fill" : "pause.fill")
                                            .font(ImprovingFont.caption(13.5))
                                            .fontWeight(.bold)
                                            .foregroundColor(BevelColors.textPrimary)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 12)
                                            .background(Capsule().fill(BevelColors.cardSubtle))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        if elapsedSec < 60 {
                                            showShortFinishConfirm = true
                                        } else {
                                            commitFinishWorkout()
                                        }
                                    } label: {
                                        Label("Finalizar y guardar", systemImage: "stop.fill")
                                            .font(ImprovingFont.caption(13.5))
                                            .fontWeight(.bold)
                                            .foregroundColor(.white)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 12)
                                            .background(Capsule().fill(BevelColors.coralHigh))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .background(BevelColors.canvas)
            .navigationTitle("Entreno en vivo · Helio")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(controller.isActive)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if controller.isActive {
                        Button("Minimizar") {
                            dismiss()
                        }
                    } else {
                        Button("Cerrar") {
                            controller.lastSavedSummary = nil
                            dismiss()
                        }
                    }
                }
                if controller.isActive {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Descartar", role: .destructive) {
                            showDiscardConfirm = true
                        }
                        .foregroundColor(BevelColors.coralHigh)
                    }
                }
            }
            .confirmationDialog(
                "¿Descartar este entrenamiento?",
                isPresented: $showDiscardConfirm,
                titleVisibility: .visible
            ) {
                Button("Descartar y borrar", role: .destructive) {
                    if helioTelemetry.isChannelAuthenticated {
                        store.stopHelioNativeSportSession(elapsedSec: controller.activeElapsedSeconds(), abandon: true)
                    }
                    controller.discard()
                    dismiss()
                }
                Button("Seguir entrenando", role: .cancel) {}
            } message: {
                Text("Se perderán la frecuencia cardíaca y el recorrido GPS grabados hasta ahora.")
            }
            .confirmationDialog(
                "Entrenamiento muy corto (< 1 min)",
                isPresented: $showShortFinishConfirm,
                titleVisibility: .visible
            ) {
                Button("Guardar igualmente") {
                    commitFinishWorkout()
                }
                Button("Descartar", role: .destructive) {
                    if helioTelemetry.isChannelAuthenticated {
                        store.stopHelioNativeSportSession(elapsedSec: controller.activeElapsedSeconds(), abandon: true)
                    }
                    controller.discard()
                    dismiss()
                }
                Button("Seguir entrenando", role: .cancel) {}
            }
        }
    }

    private func commitFinishWorkout() {
        AppHaptics.success()
        let el = controller.activeElapsedSeconds()
        if helioTelemetry.isChannelAuthenticated {
            store.stopHelioNativeSportSession(elapsedSec: el, abandon: false)
        }
        let res = controller.finishAndBuildWorkout()
        store.saveLiveHelioWorkout(res.workout, pauseIntervals: res.pauseIntervals)
    }

    private func savedConfirmationCard(summary: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 46))
                .foregroundColor(BevelColors.emeraldEnd)
            Text("Entrenamiento guardado")
                .font(ImprovingFont.sectionTitle(18))
                .foregroundColor(BevelColors.textPrimary)
            Text(summary)
                .font(ImprovingFont.caption(12.5))
                .foregroundColor(BevelColors.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                controller.lastSavedSummary = nil
                dismiss()
            } label: {
                Text("Listo")
                    .font(ImprovingFont.caption(13.5))
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(BevelColors.emeraldEnd))
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(BevelColors.card))
    }

    private func liveHrSparkline(values: [Double], tint: Color) -> some View {
        let minV = (values.min() ?? 60) - 5
        let maxV = max((values.max() ?? 140) + 5, minV + 15)
        return GeometryReader { geo in
            Path { path in
                for (idx, val) in values.enumerated() {
                    let x = geo.size.width * CGFloat(idx) / CGFloat(max(values.count - 1, 1))
                    let norm = (val - minV) / (maxV - minV)
                    let y = geo.size.height * (1.0 - CGFloat(min(max(norm, 0.0), 1.0)))
                    if idx == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(tint, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        }
    }

    private func liveStatBox(title: String, value: String, tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(ImprovingFont.microLabel(8.5))
                .foregroundColor(BevelColors.textMuted)
            Text(value)
                .font(ImprovingFont.caption(12.5))
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundColor(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
    }

    private func formatPaceOrSpeed(distMeters: Double, elapsedSec: Int, isCycling: Bool) -> String {
        guard distMeters >= 30, elapsedSec >= 10 else { return "--" }
        let distKm = distMeters / 1000.0
        if isCycling {
            let kmh = distKm / (Double(elapsedSec) / 3600.0)
            return String(format: "%.1f km/h", kmh)
        }
        let secPerKm = Int((Double(elapsedSec) / distKm).rounded())
        guard secPerKm > 0 && secPerKm < 3600 else { return "--" }
        return String(format: "%d:%02d /km", secPerKm / 60, secPerKm % 60)
    }

    private func formatElapsed(_ sec: Int) -> String {
        let h = sec / 3600
        let m = (sec % 3600) / 60
        let s = sec % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    private func zoneName(_ z: Int) -> String {
        switch z {
        case 1: return "Zona 1 · Suave"
        case 2: return "Zona 2 · Aeróbica"
        case 3: return "Zona 3 · Tempo"
        case 4: return "Zona 4 · Umbral"
        case 5: return "Zona 5 · Máxima"
        default: return "Zona 0 · Reposo"
        }
    }

    private func zoneColor(_ z: Int) -> Color {
        switch z {
        case 1: return BevelColors.skyBlue
        case 2: return BevelColors.emeraldEnd
        case 3: return BevelColors.amberStart
        case 4: return BevelColors.orangeEnd
        case 5: return BevelColors.coralHigh
        default: return BevelColors.textMuted
        }
    }
}
