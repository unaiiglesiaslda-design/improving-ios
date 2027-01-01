import Foundation
import CoreLocation
import Observation

/// GPS signal strength quality badge for live outdoor workouts.
enum LiveGpsSignalQuality: String, Equatable, Sendable {
    case off = "Desactivado"
    case denied = "Sin permiso"
    case searching = "Buscando GPS"
    case weak = "GPS débil"
    case good = "GPS activo"
    case strong = "GPS preciso"
}

/// Unified, pause-aware, background-capable CoreLocation route, elevation, pace/speed, and split tracker
/// for any outdoor Apple workout activity (running, cycling, hiking, open-water swim, skiing, soccer, etc.).
@MainActor
@Observable
final class LiveWorkoutGpsTracker: NSObject, CLLocationManagerDelegate {
    @ObservationIgnored private let manager = CLLocationManager()

    var distanceMeters: Double = 0.0
    var elevationGainMeters: Double = 0.0
    var currentSpeedMps: Double = 0.0
    var horizontalAccuracyM: Double = -1.0
    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    var isReducedAccuracy: Bool = false
    var isTracking: Bool = false
    var isPaused: Bool = false
    var routePoints: [WorkoutRoutePoint] = []
    var completedSplits: [WorkoutSplitItem] = []

    @ObservationIgnored private(set) var rawLocations: [CLLocation] = []
    @ObservationIgnored private var lastLocation: CLLocation? = nil
    @ObservationIgnored private var lastElevationAnchorM: Double? = nil
    @ObservationIgnored private var splitIntervalMeters: Double = 1000.0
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
        manager.distanceFilter = 4.0
        authorizationStatus = manager.authorizationStatus
        isReducedAccuracy = (manager.accuracyAuthorization == .reducedAccuracy)
    }

    var isPermissionDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    var signalQuality: LiveGpsSignalQuality {
        guard isTracking else { return .off }
        if isPermissionDenied { return .denied }
        if horizontalAccuracyM < 0 { return .searching }
        if horizontalAccuracyM <= 12.0 { return .strong }
        if horizontalAccuracyM <= 25.0 { return .good }
        return .weak
    }

    var liveCoordinates: [CLLocationCoordinate2D] {
        routePoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    func start(for activity: AppleWorkoutActivityDefinition) {
        distanceMeters = 0
        elevationGainMeters = 0
        currentSpeedMps = 0
        horizontalAccuracyM = -1
        routePoints = []
        rawLocations = []
        completedSplits = []
        lastLocation = nil
        lastElevationAnchorM = nil
        nextSplitIndex = 1
        splitStartDistanceM = 0
        splitStartActiveSec = 0
        splitHrSum = 0
        splitHrCount = 0

        switch activity.speedMode {
        case .pacePer100m:
            splitIntervalMeters = 100.0
            manager.activityType = .fitness
            manager.distanceFilter = 3.0
        case .pacePer500m:
            splitIntervalMeters = 500.0
            manager.activityType = .otherNavigation
            manager.distanceFilter = 4.0
        case .speedKmh:
            splitIntervalMeters = 1000.0
            manager.activityType = .otherNavigation
            manager.distanceFilter = 5.0
        case .pacePerKm, .none:
            splitIntervalMeters = 1000.0
            manager.activityType = .fitness
            manager.distanceFilter = 4.0
        }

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

    // MARK: - Sport-Adaptive Speed / Pace Formatters

    func formattedCurrentSpeedKmh() -> String {
        guard currentSpeedMps >= 0.4 else { return "--" }
        return String(format: "%.1f", locale: AppFormatters.esLocale, currentSpeedMps * 3.6)
    }

    func formattedAverageSpeedKmh(activeSec: Int, overrideDistanceMeters: Double? = nil) -> String {
        let dist = overrideDistanceMeters ?? distanceMeters
        guard activeSec >= 10, dist >= 25.0 else { return "--" }
        let kmh = (dist / 1000.0) / (Double(activeSec) / 3600.0)
        guard kmh > 0.2 && kmh < 120.0 else { return "--" }
        return String(format: "%.1f", locale: AppFormatters.esLocale, kmh)
    }

    func formattedCurrentPacePerKm() -> String {
        guard currentSpeedMps >= 0.5 else { return "--:--" }
        let secPerKm = 1000.0 / currentSpeedMps
        guard secPerKm >= 120.0 && secPerKm <= 1800.0 else { return "--:--" }
        let total = Int(secPerKm.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func formattedAveragePacePerKm(activeSec: Int, overrideDistanceMeters: Double? = nil) -> String {
        let dist = overrideDistanceMeters ?? distanceMeters
        guard activeSec >= 10, dist >= 30.0 else { return "--:--" }
        let secPerKm = Double(activeSec) / (dist / 1000.0)
        guard secPerKm >= 120.0 && secPerKm <= 2400.0 else { return "--:--" }
        let total = Int(secPerKm.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func formattedPacePer100m(activeSec: Int, overrideDistanceMeters: Double? = nil) -> String {
        let dist = overrideDistanceMeters ?? distanceMeters
        guard activeSec >= 10, dist >= 20.0 else { return "--:--" }
        let secPer100 = Double(activeSec) / (dist / 100.0)
        guard secPer100 >= 40.0 && secPer100 <= 900.0 else { return "--:--" }
        let total = Int(secPer100.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func formattedPacePer500m(activeSec: Int, overrideDistanceMeters: Double? = nil) -> String {
        let dist = overrideDistanceMeters ?? distanceMeters
        guard activeSec >= 10, dist >= 50.0 else { return "--:--" }
        let secPer500 = Double(activeSec) / (dist / 500.0)
        guard secPer500 >= 60.0 && secPer500 <= 900.0 else { return "--:--" }
        let total = Int(secPer500.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Finalizes a trailing partial split when finishing a workout.
    func finalizeSplits(totalActiveSec: Double) -> [WorkoutSplitItem] {
        var out = completedSplits
        let remDist = distanceMeters - splitStartDistanceM
        let remSec = max(totalActiveSec - splitStartActiveSec, 1.0)
        let minTrailing = min(150.0, splitIntervalMeters * 0.25)
        if remDist >= minTrailing {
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

    func downsampledRoutePoints(maxPoints: Int = 260) -> [WorkoutRoutePoint] {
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
                guard abs(now.timeIntervalSince(loc.timestamp)) <= 15.0 else { continue }
                self.horizontalAccuracyM = loc.horizontalAccuracy
                guard loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= 35.0 else { continue }

                if let prev = self.lastLocation {
                    let dt = max(loc.timestamp.timeIntervalSince(prev.timestamp), 0.5)
                    let step = loc.distance(from: prev)
                    let speed = step / dt
                    if step >= 1.5 && speed <= 40.0 {
                        self.distanceMeters += step
                        self.currentSpeedMps = loc.speed >= 0 ? loc.speed : speed
                        self.checkForCompletedSplit()
                    }
                } else if loc.speed >= 0 {
                    self.currentSpeedMps = loc.speed
                }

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
                self.rawLocations.append(loc)
                if self.rawLocations.count > 7200 {
                    self.rawLocations.removeFirst(self.rawLocations.count - 7200)
                }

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

    private func checkForCompletedSplit() {
        var safetyIterations = 0
        while distanceMeters >= Double(nextSplitIndex) * splitIntervalMeters && safetyIterations < 10 {
            safetyIterations += 1
            let targetDist = Double(nextSplitIndex) * splitIntervalMeters
            let nowActive = activeElapsedProvider?() ?? 0.0
            let segSec = max(nowActive - splitStartActiveSec, 1.0)
            let segKm = splitIntervalMeters / 1000.0
            let avgKmh = segKm / (segSec / 3600.0)
            let avgHr: Int? = splitHrCount > 0 ? Int((splitHrSum / Double(splitHrCount)).rounded()) : liveHrProvider?()
            completedSplits.append(WorkoutSplitItem(
                index: nextSplitIndex,
                segmentKm: (segKm * 100.0).rounded() / 100.0,
                cumulativeKm: ((targetDist / 1000.0) * 100.0).rounded() / 100.0,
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
        }
    }
}
