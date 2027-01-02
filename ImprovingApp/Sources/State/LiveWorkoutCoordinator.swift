import Foundation
import UIKit
import HealthKit
import Observation
import AppleWatchReader

/// Mode selector for the separate live Exercise Logger sheet (`Normal` vs `Pro`).
enum LiveExerciseLoggerMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case normal = "Normal"
    case pro = "Pro"

    var id: String { rawValue }
}

/// Hardware HR telemetry channel feeding a live workout session.
enum LiveWorkoutHrChannel: String, Codable, Equatable, Hashable, Sendable {
    case appleWatch
    case whoopBle
    case helioBle
    case genericBle
    case unspecified

    var shortLabel: String {
        switch self {
        case .appleWatch:
            return "Apple Watch"
        case .whoopBle:
            return AppDistributionChannel.supportsProprietaryWearableProtocols ? "WHOOP BLE" : "Sensor BLE"
        case .helioBle:
            return AppDistributionChannel.supportsProprietaryWearableProtocols ? "Helio Strap" : "Sensor BLE"
        case .genericBle:
            return "Sensor BLE"
        case .unspecified:
            return "iPhone"
        }
    }

    static func infer(from sourceName: String?) -> LiveWorkoutHrChannel {
        guard let raw = sourceName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return .unspecified
        }
        let low = raw.lowercased()
        if low.contains("watch") { return .appleWatch }
        if low.contains("whoop") { return .whoopBle }
        if low.contains("helio") || low.contains("amazfit") { return .helioBle }
        if low.contains("ble") || low.contains("sensor") { return .genericBle }
        return .unspecified
    }
}

/// Explicit sensor routing mode for a live workout session — supports true **Dual-Sensor Fusion**
/// (Apple Watch controls/GPS/HealthKit + continuous BLE strap HR with automatic 8 s failover) as well as
/// strict single-sensor isolation (`Apple Watch`, `WHOOP BLE`, `Helio Strap`, generic BLE, or `iPhone`).
enum LiveWorkoutSensorMode: String, Codable, Equatable, Hashable, Identifiable, Sendable {
    case fusionWatchWhoop
    case fusionWatchHelio
    case fusionWatchBle
    case appleWatchOnly
    case whoopOnly
    case helioOnly
    case bleSensorOnly
    case iphoneOnly

    var id: String { rawValue }

    var isFusion: Bool {
        switch self {
        case .fusionWatchWhoop, .fusionWatchHelio, .fusionWatchBle: return true
        default: return false
        }
    }

    var launchesAppleWatch: Bool {
        switch self {
        case .fusionWatchWhoop, .fusionWatchHelio, .fusionWatchBle, .appleWatchOnly: return true
        case .whoopOnly, .helioOnly, .bleSensorOnly, .iphoneOnly: return false
        }
    }

    var strapChannel: LiveWorkoutHrChannel? {
        switch self {
        case .fusionWatchWhoop, .whoopOnly: return .whoopBle
        case .fusionWatchHelio, .helioOnly: return .helioBle
        case .fusionWatchBle, .bleSensorOnly: return .genericBle
        case .appleWatchOnly, .iphoneOnly: return nil
        }
    }

    var shortStrapName: String? {
        switch self {
        case .fusionWatchWhoop, .whoopOnly:
            return AppDistributionChannel.supportsProprietaryWearableProtocols ? "WHOOP" : "BLE"
        case .fusionWatchHelio, .helioOnly:
            return AppDistributionChannel.supportsProprietaryWearableProtocols ? "Helio" : "BLE"
        case .fusionWatchBle, .bleSensorOnly:
            return "Sensor BLE"
        case .appleWatchOnly, .iphoneOnly:
            return nil
        }
    }

    func chipTitle(multipleStraps: Bool) -> String {
        switch self {
        case .fusionWatchWhoop:
            if AppDistributionChannel.supportsProprietaryWearableProtocols {
                return multipleStraps ? "Fusión WHOOP" : "Fusión"
            }
            return "Fusión"
        case .fusionWatchHelio:
            if AppDistributionChannel.supportsProprietaryWearableProtocols {
                return multipleStraps ? "Fusión Helio" : "Fusión"
            }
            return "Fusión"
        case .fusionWatchBle:
            return "Fusión"
        case .appleWatchOnly:
            return "Apple Watch"
        case .whoopOnly:
            return AppDistributionChannel.supportsProprietaryWearableProtocols ? "WHOOP BLE" : "Sensor BLE"
        case .helioOnly:
            return AppDistributionChannel.supportsProprietaryWearableProtocols ? "Helio Strap" : "Sensor BLE"
        case .bleSensorOnly:
            return "Sensor BLE"
        case .iphoneOnly:
            return "iPhone"
        }
    }

    var chipIcon: String {
        switch self {
        case .fusionWatchWhoop, .fusionWatchHelio, .fusionWatchBle: return "arrow.triangle.merge"
        case .appleWatchOnly: return "applewatch"
        case .whoopOnly, .helioOnly, .bleSensorOnly: return "bolt.heart.fill"
        case .iphoneOnly: return "iphone"
        }
    }

    var displaySourceLabel: String {
        switch self {
        case .fusionWatchWhoop:
            return AppDistributionChannel.supportsProprietaryWearableProtocols ? "Fusión · Watch + WHOOP" : "Fusión · Watch + BLE"
        case .fusionWatchHelio:
            return AppDistributionChannel.supportsProprietaryWearableProtocols ? "Fusión · Watch + Helio" : "Fusión · Watch + BLE"
        case .fusionWatchBle:
            return "Fusión · Watch + BLE"
        case .appleWatchOnly:
            return "Apple Watch"
        case .whoopOnly:
            return AppDistributionChannel.supportsProprietaryWearableProtocols ? "WHOOP BLE" : "Sensor BLE"
        case .helioOnly:
            return AppDistributionChannel.supportsProprietaryWearableProtocols ? "Helio Strap" : "Sensor BLE"
        case .bleSensorOnly:
            return "Sensor BLE"
        case .iphoneOnly:
            return "iPhone"
        }
    }
}

/// Single manual lap / interval / round / period recorded during a live workout.
struct LiveWorkoutLapRecord: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let index: Int
    let label: String
    let splitSeconds: Int
    let totalSeconds: Int
    let hrBpm: Int?
    let distanceMeters: Double?
}

/// Unified `@Observable` live workout coordinator for EVERY Apple HealthKit activity:
/// - Cleanly separates the primary live workout experience (WHOOP-inspired essential telemetry + GPS + Watch sync)
///   from the optional Exercise Logger (`Normal` AI mode vs `Pro` VBT/sensor mode).
/// - Launches `ImprovingWatch` automatically via `HKHealthStore.startWatchApp(with:)` + `WatchWorkoutRemoteCommand`
///   whenever a workout starts on iPhone, AND mirrors any workout started on Apple Watch back to iPhone in real time.
/// - Handles HealthKit workout + GPS route persistence cleanly with strict `sessionId` deduplication.
@MainActor
@Observable
final class LiveWorkoutCoordinator {
    // Lifecycle
    var isActive: Bool = false
    var isPaused: Bool = false
    var isScreenLocked: Bool = false
    var isFinishing: Bool = false
    var sessionId: String = ""
    var activity: AppleWorkoutActivityDefinition = AppleWorkoutActivityCatalog.defaultStrength
    var customTitle: String = "Fuerza funcional"
    var startDate: Date? = nil

    // Sport options
    var gpsEnabled: Bool = false
    var poolLengthMeters: Double = 25.0
    var hapticZoneAlertsEnabled: Bool = true
    var keepScreenAwake: Bool = true

    // Device & Watch sync state
    var startedFromWatch: Bool = false
    var watchMirrorConnected: Bool = false
    var watchLaunchNote: String? = nil
    var activeSourceLabel: String = "iPhone"
    var selectedSensorMode: LiveWorkoutSensorMode = .iphoneOnly
    var activeHrChannelLabel: String? = nil

    // Live biometrics (O(1) running stats)
    var latestHrBpm: Int? = nil
    var liveZoneIndex: Int = 0
    var zoneSeconds6: [Int] = [0, 0, 0, 0, 0, 0]
    var recentHrTrace: [Double] = []
    private(set) var hrSum: Int = 0
    private(set) var hrCount: Int = 0
    private(set) var minHrBpm: Int? = nil
    private(set) var maxHrBpm: Int? = nil

    // Watch-reported distance/kcal/swim counters
    var watchReportedActiveKcal: Int = 0
    var watchReportedDistanceMeters: Double = 0.0
    var watchReportedSwimLaps: Int = 0
    var watchReportedSwimStrokes: Int = 0
    var manualPoolLaps: Int = 0
    var manualLaps: [LiveWorkoutLapRecord] = []

    // Daily WHOOP-style Strain Target bounds (0...21)
    var optimalStrainLow21: Double = 10.0
    var optimalStrainHigh21: Double = 14.5

    // Separate Exercise Logger state (shared seamlessly across Normal & Pro modes)
    var loggedExercises: [WorkoutExerciseEntry] = []
    var preferredExerciseMode: LiveExerciseLoggerMode = .normal
    var isProVbtModeActive: Bool = false

    // Recent activities persisted across launches
    var recentActivityIds: [String] = []

    // GPS tracker
    let gpsTracker = LiveWorkoutGpsTracker()

    // Non-tracked internals
    @ObservationIgnored private var accumulatedActiveSec: TimeInterval = 0
    @ObservationIgnored private var lastResumeDate: Date? = nil
    @ObservationIgnored private var activePauseStartDate: Date? = nil
    @ObservationIgnored private var pauseIntervals: [(pause: Date, resume: Date)] = []
    @ObservationIgnored private var rawHrSamples: [(epoch: Int64, bpm: Int)] = []
    @ObservationIgnored private var lastHrIngestDate: Date? = nil
    @ObservationIgnored private var fusionPrefersStrapHr: Bool = true
    @ObservationIgnored private var lastPrimaryHrChannelDate: Date? = nil
    @ObservationIgnored private var lastSecondaryHrChannelDate: Date? = nil
    static let fusionFailoverTimeoutSec: TimeInterval = 8.0
    @ObservationIgnored private var lastLapAnchorSec: Int = 0
    @ObservationIgnored private var cachedRhr: Double = 55.0
    @ObservationIgnored private var cachedMaxHr: Double = 190.0
    @ObservationIgnored private var cachedProfile: UserPhysiologyProfile = UserPhysiologyProfile()
    @ObservationIgnored private var terminatedSessionIds: Set<String> = []
    @ObservationIgnored private var locallySavedSessionIds: Set<String> = []
    @ObservationIgnored private var liveActivityTickTask: Task<Void, Never>? = nil

    private static let recentActivitiesKey = "improving.live_workout.recent_activity_ids.v1"
    private static let preferredExerciseModeKey = "improving.live_workout.exercise_mode.v1"
    private static let poolLengthKey = "improving.live_workout.pool_length_m.v1"
    private static let locallySavedSessionIdsKey = "improving.live_workout.saved_session_ids.v1"

    init() {
        let savedRecents = UserDefaults.standard.stringArray(forKey: Self.recentActivitiesKey) ?? []
        self.recentActivityIds = savedRecents.filter { AppleWorkoutActivityCatalog.byId[$0] != nil }
        if let rawMode = UserDefaults.standard.string(forKey: Self.preferredExerciseModeKey),
           let mode = LiveExerciseLoggerMode(rawValue: rawMode) {
            self.preferredExerciseMode = mode
        }
        let savedPool = UserDefaults.standard.double(forKey: Self.poolLengthKey)
        if savedPool >= 10 && savedPool <= 100 {
            self.poolLengthMeters = savedPool
        }
        let savedIds = UserDefaults.standard.stringArray(forKey: Self.locallySavedSessionIdsKey) ?? []
        self.locallySavedSessionIds = Set(savedIds.suffix(40))
    }

    // MARK: - Computed Live Metrics

    var displayTitle: String {
        let trimmed = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? activity.name : trimmed
    }

    var averageHrBpm: Int {
        hrCount > 0 ? Int((Double(hrSum) / Double(hrCount)).rounded()) : (latestHrBpm ?? 0)
    }

    var effectiveSwimLaps: Int {
        max(watchReportedSwimLaps, manualPoolLaps)
    }

    var effectiveDistanceMeters: Double {
        if activity.isPoolSwim {
            let fromLaps = Double(effectiveSwimLaps) * poolLengthMeters
            return max(watchReportedDistanceMeters, fromLaps)
        }
        if gpsEnabled && gpsTracker.distanceMeters >= 5.0 {
            return max(gpsTracker.distanceMeters, watchReportedDistanceMeters)
        }
        return watchReportedDistanceMeters
    }

    var effectiveDistanceKm: Double {
        effectiveDistanceMeters / 1000.0
    }

    var totalLoggedSetsCount: Int {
        loggedExercises.reduce(0) { $0 + $1.sets.filter(\.completed).count }
    }

    var totalLoggedVolumeKg: Double {
        loggedExercises.reduce(0.0) { $0 + $1.totalVolumeKg }
    }

    func activeElapsedSeconds(at now: Date = Date()) -> Int {
        guard isActive else { return 0 }
        let liveSeg: TimeInterval = (!isPaused && lastResumeDate != nil)
            ? max(now.timeIntervalSince(lastResumeDate!), 0.0)
            : 0.0
        return max(Int((accumulatedActiveSec + liveSeg).rounded(.down)), 0)
    }

    func estimatedKcal(at now: Date = Date()) -> Int {
        let sec = activeElapsedSeconds(at: now)
        let avg = averageHrBpm
        let hrEst: Int = {
            guard sec >= 15, avg >= 50 else { return 0 }
            return DualSensorFusionEngine.estimateKeytelKcal(
                avgHr: Double(avg),
                durationMin: Double(sec) / 60.0,
                profile: cachedProfile
            )
        }()
        if watchReportedActiveKcal > 0 {
            return max(watchReportedActiveKcal, hrEst)
        }
        if hrEst > 0 { return hrEst }
        guard sec >= 30 else { return 0 }
        let metPerMin: Double = {
            switch activity.layoutFamily {
            case .mindBody: return 3.2
            case .strength: return 5.5
            case .gpsSpeed, .gpsPace, .swimmingPool, .swimmingOpenWater: return 8.5
            case .cardioIntervals, .teamSport: return 7.8
            }
        }()
        return max(Int((Double(sec) / 60.0 * metPerMin).rounded()), 1)
    }

    func estimatedStrain(at now: Date = Date()) -> (strain21: Double, strainPct: Int) {
        let sec = activeElapsedSeconds(at: now)
        let avg = averageHrBpm
        guard sec >= 15, avg >= 50 else { return (0.0, 0) }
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

    func hrPercentOfMax(bpm: Int?) -> Int {
        guard let bpm, bpm > 30, cachedMaxHr > 100 else { return 0 }
        return min(max(Int((Double(bpm) / cachedMaxHr * 100.0).rounded()), 1), 100)
    }

    func calmZonePercent() -> Int {
        let total = zoneSeconds6.reduce(0, +)
        guard total > 0 else { return 100 }
        let calm = zoneSeconds6[0] + zoneSeconds6[1] + zoneSeconds6[2]
        return min(max(Int((Double(calm) / Double(total) * 100.0).rounded()), 0), 100)
    }

    func highIntensityMinutesAndSeconds() -> Int {
        zoneSeconds6[4] + zoneSeconds6[5]
    }

    func setPreferredExerciseMode(_ mode: LiveExerciseLoggerMode) {
        preferredExerciseMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: Self.preferredExerciseModeKey)
    }

    func setPoolLengthMeters(_ meters: Double) {
        let clamped = min(max(meters, 10.0), 100.0)
        poolLengthMeters = clamped
        UserDefaults.standard.set(clamped, forKey: Self.poolLengthKey)
    }

    func hasLocallySavedSession(sessionId: String?) -> Bool {
        guard let sid = sessionId, !sid.isEmpty else { return false }
        return locallySavedSessionIds.contains(sid)
    }

    // MARK: - Sensor Mode Discovery & Smart Default

    nonisolated static func availableSensorModes(
        watchReady: Bool,
        whoopConnected: Bool,
        helioConnected: Bool,
        supportsProprietary: Bool = AppDistributionChannel.supportsProprietaryWearableProtocols
    ) -> [LiveWorkoutSensorMode] {
        if supportsProprietary {
            var modes: [LiveWorkoutSensorMode] = []
            if watchReady && whoopConnected { modes.append(.fusionWatchWhoop) }
            if watchReady && helioConnected { modes.append(.fusionWatchHelio) }
            if watchReady { modes.append(.appleWatchOnly) }
            if whoopConnected { modes.append(.whoopOnly) }
            if helioConnected { modes.append(.helioOnly) }
            return modes.isEmpty ? [.iphoneOnly] : modes
        } else {
            var modes: [LiveWorkoutSensorMode] = []
            if watchReady && helioConnected { modes.append(.fusionWatchBle) }
            if watchReady { modes.append(.appleWatchOnly) }
            if helioConnected { modes.append(.bleSensorOnly) }
            return modes.isEmpty ? [.iphoneOnly] : modes
        }
    }

    nonisolated static func recommendedSensorMode(
        watchReady: Bool,
        whoopConnected: Bool,
        helioConnected: Bool,
        fusionMode: DualSensorFusionMode,
        whoopActivelyWorn: Bool,
        helioActivelyWorn: Bool,
        watchRecentlyWorn: Bool,
        supportsProprietary: Bool = AppDistributionChannel.supportsProprietaryWearableProtocols
    ) -> LiveWorkoutSensorMode {
        if !supportsProprietary {
            if watchReady && helioConnected {
                return (fusionMode == .appleWatchPrimary) ? .appleWatchOnly : .fusionWatchBle
            }
            if watchReady { return .appleWatchOnly }
            if helioConnected { return .bleSensorOnly }
            return .iphoneOnly
        }

        let preferWhoopOverHelio = whoopConnected && (whoopActivelyWorn || !helioConnected || !helioActivelyWorn)
        if watchReady {
            if whoopConnected || helioConnected {
                let fusionCandidate: LiveWorkoutSensorMode = preferWhoopOverHelio ? .fusionWatchWhoop : .fusionWatchHelio
                let strapOnlyCandidate: LiveWorkoutSensorMode = preferWhoopOverHelio ? .whoopOnly : .helioOnly
                switch fusionMode {
                case .autoBestOfBoth:
                    // In Modo Fusión, default directly to Dual Fusion so Watch + Strap work together seamlessly!
                    return fusionCandidate
                case .whoopPrimary:
                    // If Watch is actively worn, fuse Watch controls/GPS with WHOOP primary HR; if Watch is off-wrist, strap-only!
                    return watchRecentlyWorn ? fusionCandidate : strapOnlyCandidate
                case .appleWatchPrimary:
                    return .appleWatchOnly
                }
            }
            return .appleWatchOnly
        }

        if whoopConnected && helioConnected {
            return preferWhoopOverHelio ? .whoopOnly : .helioOnly
        }
        if whoopConnected { return .whoopOnly }
        if helioConnected { return .helioOnly }
        return .iphoneOnly
    }

    // MARK: - Start from iPhone (Auto-Launches Apple Watch in Watch / Fusion Modes!)

    func startFromPhone(
        activity: AppleWorkoutActivityDefinition,
        gpsEnabled: Bool,
        poolLengthMeters: Double? = nil,
        customTitle: String? = nil,
        sensorMode: LiveWorkoutSensorMode? = nil,
        useAppleWatch: Bool = true,
        store: ImprovingStore
    ) {
        let now = Date()
        let sid = "live_\(Int64(now.timeIntervalSince1970))_\(UUID().uuidString.prefix(6))"
        let resolvedPool = poolLengthMeters ?? self.poolLengthMeters
        if activity.isPoolSwim {
            setPoolLengthMeters(resolvedPool)
        }
        recordRecentActivity(activity.id)

        let watchReady = WatchConnectivityBridge.shared.canDeliverToWatch
        let resolvedSensorMode: LiveWorkoutSensorMode = {
            if let explicit = sensorMode { return explicit }
            let proprietary = AppDistributionChannel.supportsProprietaryWearableProtocols
            if useAppleWatch && watchReady {
                if store.dualSensorFusionMode != .appleWatchPrimary {
                    if proprietary && store.whoopConnected { return .fusionWatchWhoop }
                    if proprietary && store.helioConnected { return .fusionWatchHelio }
                    if !proprietary && store.helioConnected { return .fusionWatchBle }
                }
                return .appleWatchOnly
            }
            if proprietary && store.whoopConnected { return .whoopOnly }
            if proprietary && store.helioConnected { return .helioOnly }
            if !proprietary && store.helioConnected { return .bleSensorOnly }
            return .iphoneOnly
        }()

        beginLocalSession(
            sessionId: sid,
            activity: activity,
            customTitle: customTitle ?? activity.name,
            gpsEnabled: activity.supportsGpsToggle ? gpsEnabled : false,
            poolLengthMeters: resolvedPool,
            startedAt: now,
            fromWatch: false,
            sensorMode: resolvedSensorMode,
            store: store
        )

        // Bidirectional Launch: Wake up & start ImprovingWatch when enabled & paired (skipped cleanly when training
        // strictly with WHOOP BLE / Helio Strap only or without Apple Watch!).
        if resolvedSensorMode.launchesAppleWatch && watchReady {
            watchLaunchNote = resolvedSensorMode.isFusion
                ? "Abriendo Apple Watch (Modo Fusión)…"
                : "Abriendo Apple Watch…"
            let cmd = WatchWorkoutRemoteCommand(
                action: .start,
                sessionId: sid,
                activityCatalogId: activity.id,
                workoutTitle: displayTitle,
                hkActivityTypeRaw: activity.hkActivityTypeRaw,
                isIndoor: activity.isIndoor,
                isOpenWater: activity.isOpenWaterSwim,
                poolLengthMeters: activity.isPoolSwim ? resolvedPool : nil,
                startedAtEpoch: now.timeIntervalSince1970,
                proImuEnabled: false
            )
            WatchConnectivityBridge.shared.sendWorkoutRemoteCommand(cmd, durable: true)

            let hkConfig = activity.makeHKWorkoutConfiguration(poolLengthMeters: resolvedPool)
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await HealthKitReader.shared.startWatchWorkoutApp(with: hkConfig)
                    if self.isActive && self.sessionId == sid {
                        self.watchMirrorConnected = true
                        if self.selectedSensorMode.isFusion {
                            self.activeSourceLabel = self.selectedSensorMode.displaySourceLabel
                            self.watchLaunchNote = self.selectedSensorMode.displaySourceLabel
                        } else {
                            self.activeSourceLabel = "Apple Watch"
                            self.watchLaunchNote = "Sincronizado con Apple Watch"
                        }
                        self.pushLiveActivity(now: Date(), force: true)
                    }
                } catch {
                    if self.isActive && self.sessionId == sid && !self.watchMirrorConnected {
                        if self.selectedSensorMode.isFusion, let strap = self.selectedSensorMode.shortStrapName {
                            self.watchLaunchNote = "Watch no disponible · FC activa vía \(strap)"
                        } else {
                            self.watchLaunchNote = "Apple Watch no disponible ahora · Grabando en iPhone"
                        }
                    }
                }
            }
        } else {
            watchLaunchNote = nil
        }
    }

    private func beginLocalSession(
        sessionId: String,
        activity: AppleWorkoutActivityDefinition,
        customTitle: String,
        gpsEnabled: Bool,
        poolLengthMeters: Double,
        startedAt: Date,
        fromWatch: Bool,
        sensorMode: LiveWorkoutSensorMode,
        store: ImprovingStore
    ) {
        terminatedSessionIds.remove(sessionId)
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(
            profile: store.userProfile,
            observedPeakHrBpm: store.observedPeakHrBpm90d
        )
        cachedProfile = store.userProfile
        cachedRhr = store.restingHrBpm > 30 ? store.restingHrBpm : norms.restingHrExpected
        cachedMaxHr = Double(max(norms.maxHrBpm, 145))

        // WHOOP-style Optimal Strain Target based on today's real Recovery
        let recPct = store.validRecoveryPct(for: store.currentDaySummary) ?? 65
        let targetRange = Self.optimalStrainTarget(forRecoveryPct: recPct)
        optimalStrainLow21 = targetRange.low
        optimalStrainHigh21 = targetRange.high

        self.sessionId = sessionId
        self.activity = activity
        self.customTitle = customTitle
        self.gpsEnabled = gpsEnabled
        self.poolLengthMeters = poolLengthMeters
        self.startedFromWatch = fromWatch
        self.watchMirrorConnected = fromWatch
        self.selectedSensorMode = sensorMode
        self.fusionPrefersStrapHr = (store.dualSensorFusionMode != .appleWatchPrimary)
        self.lastPrimaryHrChannelDate = nil
        self.lastSecondaryHrChannelDate = nil
        self.activeHrChannelLabel = nil
        self.startDate = startedAt
        self.lastResumeDate = startedAt
        self.accumulatedActiveSec = 0
        self.activePauseStartDate = nil
        self.pauseIntervals = []
        self.rawHrSamples = []
        self.lastHrIngestDate = nil
        self.hrSum = 0
        self.hrCount = 0
        self.minHrBpm = nil
        self.maxHrBpm = nil
        self.watchReportedActiveKcal = 0
        self.watchReportedDistanceMeters = 0
        self.watchReportedSwimLaps = 0
        self.watchReportedSwimStrokes = 0
        self.manualPoolLaps = 0
        self.manualLaps = []
        self.lastLapAnchorSec = 0
        self.loggedExercises = []
        self.isProVbtModeActive = false
        self.isScreenLocked = false
        self.isPaused = false
        self.isFinishing = false
        self.zoneSeconds6 = [0, 0, 0, 0, 0, 0]

        let initialHr: Int? = {
            switch sensorMode {
            case .appleWatchOnly:
                return nil
            case .whoopOnly:
                return AppDistributionChannel.supportsProprietaryWearableProtocols ? store.whoopLiveHrBpm : nil
            case .helioOnly, .bleSensorOnly:
                return store.helioTelemetry.liveHrBpm
            case .fusionWatchWhoop:
                return AppDistributionChannel.supportsProprietaryWearableProtocols ? store.whoopLiveHrBpm : nil
            case .fusionWatchHelio, .fusionWatchBle:
                return store.helioTelemetry.liveHrBpm
            case .iphoneOnly:
                return store.currentDaySummary?.liveHrBpm
            }
        }()
        self.latestHrBpm = initialHr
        self.liveZoneIndex = initialHr.map {
            DualSensorFusionEngine.karvonenZoneIndex(bpm: Double($0), rhrRef: cachedRhr, maxHr: cachedMaxHr)
        } ?? 0
        self.recentHrTrace = initialHr.map { [Double($0)] } ?? []

        if sensorMode == .iphoneOnly && gpsEnabled {
            self.activeSourceLabel = "iPhone GPS"
        } else {
            self.activeSourceLabel = sensorMode.displaySourceLabel
        }
        if initialHr != nil, let strapCh = sensorMode.strapChannel {
            self.activeHrChannelLabel = strapCh.shortLabel
        }

        gpsTracker.activeElapsedProvider = { [weak self] in
            Double(self?.activeElapsedSeconds() ?? 0)
        }
        gpsTracker.liveHrProvider = { [weak self] in
            self?.latestHrBpm
        }
        if gpsEnabled {
            gpsTracker.start(for: activity)
        } else {
            gpsTracker.stop()
        }

        self.isActive = true
        #if os(iOS)
        if keepScreenAwake {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        #endif
        startLiveActivityTicker()
        pushLiveActivity(now: Date(), force: true)
    }

    // MARK: - Inbound Apple Watch Live Mirroring (All Sports!)

    func handleWatchLiveStarted(_ payload: WatchLiveWorkoutPayload, store: ImprovingStore) {
        terminatedSessionIds.remove(payload.sessionId)
        let resolvedActivity = resolveActivity(from: payload)
        if isActive && (sessionId == payload.sessionId || (!startedFromWatch && selectedSensorMode.launchesAppleWatch && abs((startDate?.timeIntervalSince1970 ?? 0) - payload.startedAtEpoch) < 25)) {
            // Confirm handshake for iPhone-initiated session (preserve Fusion label when active!)
            watchMirrorConnected = true
            if selectedSensorMode.isFusion {
                activeSourceLabel = selectedSensorMode.displaySourceLabel
                watchLaunchNote = selectedSensorMode.displaySourceLabel
            } else {
                activeSourceLabel = "Apple Watch"
                watchLaunchNote = "Sincronizado con Apple Watch"
            }
            if payload.liveHrBpm > 30 {
                ingestLiveHeartRate(bpm: payload.liveHrBpm, sourceName: "Apple Watch", channel: .appleWatch)
            }
            pushLiveActivity(now: Date(), force: true)
            return
        }
        if isActive { return }

        // If user started directly on Apple Watch while in Fusion mode with an actively connected & worn strap,
        // promote the mirrored session into Dual-Sensor Fusion automatically!
        let watchStartMode: LiveWorkoutSensorMode = {
            let proprietary = AppDistributionChannel.supportsProprietaryWearableProtocols
            if store.dualSensorFusionMode != .appleWatchPrimary {
                if proprietary && store.whoopConnected && store.whoopSkinContactDetected != false {
                    return .fusionWatchWhoop
                }
                if proprietary && store.helioConnected && !store.helioTelemetry.skinContactLost {
                    return .fusionWatchHelio
                }
                if !proprietary && store.helioConnected && !store.helioTelemetry.skinContactLost {
                    return .fusionWatchBle
                }
            }
            return .appleWatchOnly
        }()

        let started = Date(timeIntervalSince1970: payload.startedAtEpoch)
        beginLocalSession(
            sessionId: payload.sessionId,
            activity: resolvedActivity,
            customTitle: payload.workoutTitle,
            gpsEnabled: false, // Watch handles outdoor GPS natively when started on wrist
            poolLengthMeters: payload.poolLengthMeters ?? poolLengthMeters,
            startedAt: started,
            fromWatch: true,
            sensorMode: watchStartMode,
            store: store
        )
        watchLaunchNote = watchStartMode.isFusion
            ? watchStartMode.displaySourceLabel
            : "Iniciado desde Apple Watch"
        if payload.liveHrBpm > 30 {
            ingestLiveHeartRate(bpm: payload.liveHrBpm, sourceName: "Apple Watch", channel: .appleWatch)
        }
        watchReportedActiveKcal = max(watchReportedActiveKcal, payload.activeKcal)
        if let dm = payload.distanceMeters, dm > 0 {
            watchReportedDistanceMeters = dm
        }
        if let laps = payload.swimLapsCount, laps > 0 {
            watchReportedSwimLaps = laps
        }
        if let strokes = payload.swimStrokesCount, strokes > 0 {
            watchReportedSwimStrokes = strokes
        }

        if store.customPersistenceURL == nil {
            let uName = store.userProfile.displayFirstName
            Task {
                await LocalNotificationManager.shared.deliverWorkoutStartedNotification(
                    title: payload.workoutTitle,
                    isFunctionalStrength: payload.isFunctionalStrength,
                    userName: uName
                )
            }
        }
    }

    func handleWatchLiveTelemetry(_ payload: WatchLiveWorkoutPayload, store: ImprovingStore) {
        guard !terminatedSessionIds.contains(payload.sessionId) else { return }
        if !isActive {
            handleWatchLiveStarted(payload, store: store)
        }
        guard isActive else { return }
        // Never allow an unrelated Watch packet to hijack a strap-only (.whoopOnly/.helioOnly/.bleSensorOnly) workout!
        guard payload.sessionId == sessionId || startedFromWatch || selectedSensorMode.launchesAppleWatch else { return }

        watchMirrorConnected = true
        if selectedSensorMode.isFusion {
            activeSourceLabel = selectedSensorMode.displaySourceLabel
            watchLaunchNote = selectedSensorMode.displaySourceLabel
        } else {
            if activeSourceLabel == "iPhone" || activeSourceLabel == "iPhone GPS" {
                activeSourceLabel = "Apple Watch"
            }
            watchLaunchNote = "Sincronizado con Apple Watch"
        }

        let now = Date()
        if payload.isPaused != isPaused {
            applyPauseState(paused: payload.isPaused, at: now, notifyWatch: false)
        }
        if payload.activeKcal > watchReportedActiveKcal {
            watchReportedActiveKcal = payload.activeKcal
        }
        if let dm = payload.distanceMeters, dm > watchReportedDistanceMeters {
            watchReportedDistanceMeters = dm
        }
        if let laps = payload.swimLapsCount, laps > watchReportedSwimLaps {
            watchReportedSwimLaps = laps
        }
        if let strokes = payload.swimStrokesCount, strokes > watchReportedSwimStrokes {
            watchReportedSwimStrokes = strokes
        }
        if payload.liveHrBpm > 30 {
            ingestLiveHeartRate(bpm: payload.liveHrBpm, sourceName: "Apple Watch", channel: .appleWatch, at: now)
        }
    }

    func handleWatchLiveEnded(_ payload: WatchLiveWorkoutPayload, store: ImprovingStore) {
        terminatedSessionIds.insert(payload.sessionId)
        guard isActive else { return }
        guard payload.sessionId == sessionId || startedFromWatch || (watchMirrorConnected && selectedSensorMode.launchesAppleWatch) else { return }
        // If user ended directly on Watch (not triggered by our iPhone finish), close iPhone live view cleanly
        // and archive any exercises logged on iPhone so they auto-attach to the Watch HKWorkout!
        if !isFinishing {
            let allExercises = mergedExercisesWithProController(store: store)
            if !allExercises.isEmpty, let startDt = startDate {
                let iso = store.isoFormatter.string(from: startDt)
                let arch = PendingLiveVbtArchive(
                    sessionId: sessionId,
                    dateIso: iso,
                    workoutTitle: displayTitle,
                    startedAtEpochSec: Int64(startDt.timeIntervalSince1970),
                    endedAtEpochSec: Int64(Date().timeIntervalSince1970),
                    exercises: allExercises,
                    peakHrBpm: maxHrBpm ?? latestHrBpm,
                    activeKcal: estimatedKcal()
                )
                store.liveStrengthSession.storePendingArchive(arch)
                let linkedNow = store.liveStrengthSession.attachPendingLiveExercisesIfMatched(into: &store.realHistory)
                if linkedNow {
                    store.dataRevision += 1
                    store.persistState()
                }
            }
            teardownLocalState()
            if store.liveStrengthSession.isSessionActive {
                store.liveStrengthSession.discardLiveSession(store: store)
            }
            store.showUnifiedLiveWorkoutModal = false
        }
    }

    // MARK: - Controls (Synchronized iPhone -> Watch)

    func togglePause(at now: Date = Date()) {
        guard isActive, !isFinishing else { return }
        let nextPaused = !isPaused
        applyPauseState(paused: nextPaused, at: now, notifyWatch: true)
        AppHaptics.mediumImpact()
    }

    private func applyPauseState(paused: Bool, at now: Date, notifyWatch: Bool) {
        guard paused != isPaused else { return }
        if paused {
            if let res = lastResumeDate {
                accumulatedActiveSec += max(now.timeIntervalSince(res), 0.0)
            }
            lastResumeDate = nil
            activePauseStartDate = now
            isPaused = true
            if gpsEnabled { gpsTracker.pause() }
            if notifyWatch && watchMirrorConnected {
                WatchConnectivityBridge.shared.sendWorkoutRemoteCommand(
                    WatchWorkoutRemoteCommand(action: .pause, sessionId: sessionId),
                    durable: true
                )
            }
        } else {
            if let ps = activePauseStartDate, now > ps {
                pauseIntervals.append((pause: ps, resume: now))
            }
            activePauseStartDate = nil
            lastResumeDate = now
            lastHrIngestDate = now
            isPaused = false
            if gpsEnabled { gpsTracker.resume() }
            if notifyWatch && watchMirrorConnected {
                WatchConnectivityBridge.shared.sendWorkoutRemoteCommand(
                    WatchWorkoutRemoteCommand(action: .resume, sessionId: sessionId),
                    durable: true
                )
            }
        }
        pushLiveActivity(now: now, force: true)
    }

    func markLap(at now: Date = Date()) {
        guard isActive, !isFinishing else { return }
        let totalSec = activeElapsedSeconds(at: now)
        let splitSec = max(totalSec - lastLapAnchorSec, 1)
        lastLapAnchorSec = totalSec
        let nextIdx = manualLaps.count + 1
        if activity.isPoolSwim {
            manualPoolLaps += 1
        }
        let rec = LiveWorkoutLapRecord(
            id: UUID().uuidString,
            index: nextIdx,
            label: activity.isPoolSwim ? "Largo \(effectiveSwimLaps)" : "\(activity.lapActionLabel) \(nextIdx)",
            splitSeconds: splitSec,
            totalSeconds: totalSec,
            hrBpm: latestHrBpm,
            distanceMeters: effectiveDistanceMeters > 0 ? effectiveDistanceMeters : nil
        )
        manualLaps.append(rec)
        AppHaptics.selection()
        if watchMirrorConnected {
            WatchConnectivityBridge.shared.sendWorkoutRemoteCommand(
                WatchWorkoutRemoteCommand(action: .markLap, sessionId: sessionId),
                durable: false
            )
        }
        pushLiveActivity(now: now, force: true)
    }

    func setProVbtMode(enabled: Bool, store: ImprovingStore) {
        isProVbtModeActive = enabled
        setPreferredExerciseMode(enabled ? .pro : .normal)
        if watchMirrorConnected {
            WatchConnectivityBridge.shared.sendWorkoutRemoteCommand(
                WatchWorkoutRemoteCommand(
                    action: .setProImuStreaming,
                    sessionId: sessionId,
                    proImuEnabled: enabled
                ),
                durable: false
            )
        }
        if enabled {
            if !store.liveStrengthSession.isSessionActive {
                store.liveStrengthSession.startSession(
                    title: displayTitle,
                    fromWatch: startedFromWatch,
                    sessionId: sessionId,
                    startedAt: startDate ?? Date(),
                    store: store
                )
            }
        } else if store.liveStrengthSession.isSessionActive {
            // Flush any completed Pro VBT sets into `loggedExercises`, stop the secondary Pro controller
            // so its 1s ticker & WHOOP IMU never fight our Live Activity, then restore our Live Activity!
            _ = store.liveStrengthSession.closeCurrentSetIfNeeded(store: store)
            loggedExercises = mergedExercisesWithProController(store: store)
            store.liveStrengthSession.discardLiveSession(store: store)
            if isActive {
                pushLiveActivity(now: Date(), force: true)
            }
        }
    }

    func syncActiveExerciseNameToWatch(_ exerciseName: String) {
        guard isActive, watchMirrorConnected else { return }
        let clean = exerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        WatchConnectivityBridge.shared.sendWorkoutRemoteCommand(
            WatchWorkoutRemoteCommand(
                action: .syncExerciseName,
                sessionId: sessionId,
                exerciseName: clean
            ),
            durable: false
        )
    }

    // MARK: - Live HR Ingestion (Dual-Sensor Fusion Arbitration + Strict Single-Sensor Isolation)

    func ingestLiveHeartRate(
        bpm: Int,
        sourceName: String? = nil,
        channel: LiveWorkoutHrChannel = .unspecified,
        at now: Date = Date()
    ) {
        guard isActive, (30...235).contains(bpm) else { return }
        let resolvedChannel: LiveWorkoutHrChannel = (channel == .unspecified)
            ? LiveWorkoutHrChannel.infer(from: sourceName)
            : channel

        switch selectedSensorMode {
        case .appleWatchOnly:
            guard resolvedChannel == .appleWatch || resolvedChannel == .unspecified else { return }
            activeHrChannelLabel = "Apple Watch"
        case .whoopOnly:
            guard resolvedChannel == .whoopBle || resolvedChannel == .unspecified else { return }
            activeHrChannelLabel = LiveWorkoutHrChannel.whoopBle.shortLabel
        case .helioOnly:
            guard resolvedChannel == .helioBle || resolvedChannel == .unspecified else { return }
            activeHrChannelLabel = LiveWorkoutHrChannel.helioBle.shortLabel
        case .bleSensorOnly:
            guard resolvedChannel == .genericBle || resolvedChannel == .helioBle || resolvedChannel == .unspecified else { return }
            activeHrChannelLabel = LiveWorkoutHrChannel.genericBle.shortLabel
        case .iphoneOnly:
            if let src = sourceName, !src.isEmpty, activeSourceLabel == "iPhone" || activeSourceLabel == "iPhone GPS" {
                activeSourceLabel = src
            }
            if resolvedChannel != .unspecified {
                activeHrChannelLabel = resolvedChannel.shortLabel
            }
        case .fusionWatchWhoop, .fusionWatchHelio, .fusionWatchBle:
            guard let expectedStrap = selectedSensorMode.strapChannel else { return }
            let isAllowed = (resolvedChannel == .appleWatch || resolvedChannel == expectedStrap || resolvedChannel == .unspecified)
            guard isAllowed else { return }

            let primaryChannel: LiveWorkoutHrChannel = fusionPrefersStrapHr ? expectedStrap : .appleWatch
            if resolvedChannel == primaryChannel || resolvedChannel == .unspecified {
                lastPrimaryHrChannelDate = now
                activeHrChannelLabel = primaryChannel.shortLabel
            } else {
                // Secondary channel in Fusion: stay silent while primary is healthy (< 8 s); take over seamlessly on dropout!
                if let lastPrimary = lastPrimaryHrChannelDate,
                   now.timeIntervalSince(lastPrimary) < Self.fusionFailoverTimeoutSec {
                    return
                }
                lastSecondaryHrChannelDate = now
                activeHrChannelLabel = "\(resolvedChannel.shortLabel) (respaldo)"
            }
            activeSourceLabel = selectedSensorMode.displaySourceLabel
        }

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
        minHrBpm = min(minHrBpm ?? bpm, bpm)
        maxHrBpm = max(maxHrBpm ?? bpm, bpm)
        recentHrTrace.append(Double(bpm))
        if recentHrTrace.count > 90 {
            recentHrTrace.removeFirst(recentHrTrace.count - 90)
        }
        if gpsEnabled {
            gpsTracker.recordSplitHrSample(bpm)
        }

        let z = min(max(DualSensorFusionEngine.karvonenZoneIndex(bpm: Double(bpm), rhrRef: cachedRhr, maxHr: cachedMaxHr), 0), 5)
        zoneSeconds6[z] += dtSec
        if z != liveZoneIndex && hrCount > 5 {
            if hapticZoneAlertsEnabled && activity.layoutFamily != .mindBody && (z >= 3 || liveZoneIndex >= 3) {
                AppHaptics.mediumImpact()
            }
        }
        liveZoneIndex = z
        pushLiveActivity(now: now, force: false)
    }

    // MARK: - Normal-Mode Exercise Recording (Shared with Pro Mode!)

    func addNormalExerciseSet(
        exerciseName: String,
        trackingMode: ExerciseTrackingMode,
        weightKg: Double,
        reps: Int?,
        durationSeconds: Int?,
        isUnilateral: Bool,
        muscleBreakdown: [MuscleShareEntry],
        aiExplanation: String?,
        detectedByAI: Bool
    ) {
        let trimmed = exerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let now = Date()
        let nowEp = Int64(now.timeIntervalSince1970)
        let offsetSec = isActive ? activeElapsedSeconds(at: now) : nil
        let newSet = WorkoutExerciseSetEntry(
            weightKg: max((weightKg * 2.0).rounded() / 2.0, 0),
            reps: trackingMode == .reps ? max(reps ?? 1, 1) : nil,
            durationSeconds: trackingMode == .time ? max(durationSeconds ?? 15, 5) : nil,
            setKind: .effective,
            completed: true,
            startedAtEpochSec: nowEp,
            endedAtEpochSec: nowEp,
            workoutOffsetStartSec: offsetSec,
            workoutOffsetEndSec: offsetSec
        )

        if let idx = loggedExercises.firstIndex(where: {
            $0.name.compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) {
            loggedExercises[idx].sets.append(newSet)
            loggedExercises[idx].isUnilateral = isUnilateral
            if !muscleBreakdown.isEmpty {
                loggedExercises[idx].muscleBreakdown = muscleBreakdown
            }
            if let expl = aiExplanation, !expl.isEmpty {
                loggedExercises[idx].aiExplanation = expl
            }
        } else {
            let muscles = muscleBreakdown.isEmpty
                ? GeminiCoachService.inferBiomechanicalMuscles(for: trimmed)
                : muscleBreakdown
            loggedExercises.append(WorkoutExerciseEntry(
                name: trimmed,
                trackingMode: trackingMode,
                sets: [newSet],
                muscleBreakdown: muscles,
                aiExplanation: aiExplanation,
                detectedByAI: detectedByAI,
                rawInputNote: nil,
                isUnilateral: isUnilateral
            ))
        }
        syncActiveExerciseNameToWatch(trimmed)
        if isActive {
            pushLiveActivity(now: now, force: true)
        }
    }

    func removeExerciseSet(exerciseId: String, setId: String) {
        guard let exIdx = loggedExercises.firstIndex(where: { $0.id == exerciseId }) else { return }
        loggedExercises[exIdx].sets.removeAll { $0.id == setId }
        if loggedExercises[exIdx].sets.isEmpty {
            loggedExercises.remove(at: exIdx)
        }
    }

    func mergedExercisesWithProController(store: ImprovingStore) -> [WorkoutExerciseEntry] {
        var merged = loggedExercises
        let proExercises = store.liveStrengthSession.isSessionActive
            ? store.liveStrengthSession.recordedExercises
            : []
        for proEx in proExercises {
            if let idx = merged.firstIndex(where: {
                $0.name.compare(proEx.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }) {
                let existingIds = Set(merged[idx].sets.map(\.id))
                let newSets = proEx.sets.filter { !existingIds.contains($0.id) }
                merged[idx].sets.append(contentsOf: newSets)
            } else {
                merged.append(proEx)
            }
        }
        return merged
    }

    // MARK: - Finish / Discard & HealthKit Saving (Zero Duplicates!)

    func finishWorkout(
        rpe: Int,
        store: ImprovingStore,
        at endDate: Date = Date()
    ) async -> EffortEventItem {
        isFinishing = true
        if !isPaused, let res = lastResumeDate {
            accumulatedActiveSec += max(endDate.timeIntervalSince(res), 0.0)
        } else if let ps = activePauseStartDate, endDate > ps {
            pauseIntervals.append((pause: ps, resume: endDate))
        }

        let startDt = startDate ?? endDate.addingTimeInterval(-max(accumulatedActiveSec, 60.0))
        let activeSec = max(Int(accumulatedActiveSec.rounded()), 60)
        let totalSec = max(Int(endDate.timeIntervalSince(startDt).rounded()), activeSec)
        let durMin = max(Int((Double(activeSec) / 60.0).rounded()), 1)
        let cal = Calendar.current
        let iso = AppFormatters.isoDayString(from: startDt, calendar: cal)
        let startEp = Int64(startDt.timeIntervalSince1970)
        let endEp = Int64(endDate.timeIntervalSince1970)
        let clampedRpe = min(max(rpe, 1), 10)

        // Close Pro VBT set if user had reps in progress
        if store.liveStrengthSession.isSessionActive {
            _ = store.liveStrengthSession.closeCurrentSetIfNeeded(store: store)
        }
        let finalExercises = mergedExercisesWithProController(store: store)

        // Stop Watch session cleanly if connected
        let sid = sessionId
        let watchLed = watchMirrorConnected || startedFromWatch
        if watchMirrorConnected {
            WatchConnectivityBridge.shared.sendWorkoutRemoteCommand(
                WatchWorkoutRemoteCommand(action: .finish, sessionId: sid, rpe: clampedRpe),
                durable: true
            )
        }

        let splits = (gpsEnabled && gpsTracker.distanceMeters >= 150.0)
            ? gpsTracker.finalizeSplits(totalActiveSec: Double(activeSec))
            : []
        let routePts = gpsEnabled ? gpsTracker.downsampledRoutePoints(maxPoints: 260) : []
        let rawLocs = gpsEnabled ? gpsTracker.rawLocations : []
        let distM = effectiveDistanceMeters
        let distKm: Double? = distM >= 25.0 ? ((distM / 1000.0) * 100.0).rounded() / 100.0 : nil
        let elevM: Double? = (gpsTracker.elevationGainMeters >= 2.0) ? gpsTracker.elevationGainMeters.rounded() : nil
        let timedHr = HelioLiveWorkoutController.downsamplePreservingExtrema(samples: rawHrSamples, maxPoints: 240, calendar: cal)

        let avgHr = averageHrBpm
        let estKcal = estimatedKcal(at: endDate)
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

        let sLbl = AppFormatters.hhmmString(from: startDt, calendar: cal)
        let eLbl = AppFormatters.hhmmString(from: endDate, calendar: cal)
        let totalSets = finalExercises.reduce(0) { $0 + $1.sets.filter(\.completed).count }
        let totalVol = finalExercises.reduce(0.0) { $0 + $1.totalVolumeKg }
        let workoutId = "live_wk_\(sid)"
        let titleSnapshot = displayTitle
        let actSnapshot = activity
        let poolSnapshot = poolLengthMeters
        let pausesCopy = pauseIntervals
        let hrDateSamples: [(date: Date, bpm: Double)] = rawHrSamples.map {
            (Date(timeIntervalSince1970: TimeInterval($0.epoch)), Double($0.bpm))
        }

        let item = EffortEventItem(
            id: workoutId,
            title: titleSnapshot,
            timeRange: "\(sLbl) – \(eLbl)",
            durationMin: durMin,
            avgHrBpm: avgHr,
            strainScore: ws.strain21,
            strainPct: ws.strainPct,
            categoryLabel: actSnapshot.categoryLabel,
            kcal: estKcal,
            distanceKm: distKm,
            elevationM: elevM,
            dateIso: iso,
            startEpochSec: startEp,
            hrZoneMinutes6: zoneSeconds6.map { Int((Double($0) / 60.0).rounded()) },
            hrRecovery1MinBpm: peakHrr?.hrr1MinBpm,
            totalSets: totalSets > 0 ? totalSets : nil,
            totalVolumeKg: totalVol > 0 ? totalVol : nil,
            rpe: clampedRpe,
            activeDurationSec: activeSec,
            totalDurationSec: totalSec,
            minHrBpm: minHrBpm,
            maxHrBpm: maxHrBpm,
            sourceName: activeSourceLabel,
            hrZoneSeconds6: zoneSeconds6,
            hrSamples: timedHr,
            routePoints: routePts.isEmpty ? nil : routePts,
            splits: splits.isEmpty ? nil : splits,
            hrRecovery2MinBpm: peakHrr?.hrr2MinBpm,
            hrRecoveryPeakHrBpm: peakHrr?.peakHrBpm,
            hrRecoveryAfter1MinBpm: peakHrr?.hrAt1MinBpm,
            hrRecoveryPeakEpochSec: peakHrr?.peakEpochSec
        )

        recordLocallySavedSessionId(sid)
        terminatedSessionIds.insert(sid)

        // Persist immediately in ImprovingStore + attach exercises to muscular load / muscle map!
        store.updateWorkout(item, originalDateIso: iso)
        if !finalExercises.isEmpty {
            store.saveWorkoutExercises(workoutId: workoutId, dateIso: iso, exercises: finalExercises)
        }

        // If Apple Watch did NOT own the HealthKit session, write native HKWorkout + HKWorkoutRoute from iPhone!
        if !watchLed && store.healthKitAuthorized && store.customPersistenceURL == nil {
            Task {
                _ = try? await HealthKitReader.shared.saveLiveRecordedWorkout(
                    sessionId: sid,
                    activityType: actSnapshot.hkActivityType,
                    title: titleSnapshot,
                    isIndoor: actSnapshot.isIndoor,
                    isOpenWater: actSnapshot.isOpenWaterSwim,
                    poolLengthMeters: actSnapshot.isPoolSwim ? poolSnapshot : nil,
                    startDate: startDt,
                    endDate: endDate,
                    pauseIntervals: pausesCopy,
                    activeKcal: Double(estKcal),
                    distanceMeters: distM >= 25.0 ? distM : nil,
                    hrSamples: hrDateSamples,
                    routeLocations: rawLocs
                )
            }
        }

        if store.liveStrengthSession.isSessionActive {
            store.liveStrengthSession.discardLiveSession(store: store)
        }
        teardownLocalState()
        AppHaptics.success()
        return item
    }

    func discardWorkout(store: ImprovingStore) {
        let sid = sessionId
        terminatedSessionIds.insert(sid)
        if watchMirrorConnected {
            WatchConnectivityBridge.shared.sendWorkoutRemoteCommand(
                WatchWorkoutRemoteCommand(action: .discard, sessionId: sid),
                durable: true
            )
        }
        if store.liveStrengthSession.isSessionActive {
            store.liveStrengthSession.discardLiveSession(store: store)
        }
        teardownLocalState()
        AppHaptics.mediumImpact()
    }

    private func teardownLocalState() {
        liveActivityTickTask?.cancel()
        liveActivityTickTask = nil
        isActive = false
        isPaused = false
        isFinishing = false
        isScreenLocked = false
        watchMirrorConnected = false
        startedFromWatch = false
        isProVbtModeActive = false
        watchLaunchNote = nil
        activeHrChannelLabel = nil
        selectedSensorMode = .iphoneOnly
        lastPrimaryHrChannelDate = nil
        lastSecondaryHrChannelDate = nil
        gpsTracker.stop()
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
        WorkoutLiveActivityManager.shared.endAll()
    }

    // MARK: - Live Activity / Dynamic Island

    func ensureLiveActivityActiveIfRunning() {
        guard isActive else { return }
        pushLiveActivity(now: Date(), force: true)
    }

    private func startLiveActivityTicker() {
        liveActivityTickTask?.cancel()
        liveActivityTickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard let self, self.isActive else { break }
                if !self.isProVbtModeActive {
                    self.pushLiveActivity(now: Date(), force: false)
                }
            }
        }
    }

    private func pushLiveActivity(now: Date, force: Bool) {
        guard isActive, let startDt = startDate, !isProVbtModeActive else { return }
        let activeSec = activeElapsedSeconds(at: now)
        let timerAnchor = isPaused ? nil : now.addingTimeInterval(-Double(activeSec))
        let strain = estimatedStrain(at: now)
        let kcal = estimatedKcal(at: now)

        let primaryMetric: String = {
            switch activity.layoutFamily {
            case .gpsPace:
                let pace = gpsTracker.formattedAveragePacePerKm(activeSec: activeSec, overrideDistanceMeters: effectiveDistanceMeters)
                return pace == "--:--" ? String(format: "%.2f km", effectiveDistanceKm) : "\(pace) /km"
            case .gpsSpeed:
                let spd = gpsTracker.formattedAverageSpeedKmh(activeSec: activeSec, overrideDistanceMeters: effectiveDistanceMeters)
                return spd == "--" ? String(format: "%.2f km", effectiveDistanceKm) : "\(spd) km/h"
            case .swimmingPool:
                return "\(effectiveSwimLaps) largos"
            case .swimmingOpenWater:
                return "\(Int(effectiveDistanceMeters.rounded())) m"
            case .strength:
                return totalLoggedSetsCount > 0 ? "\(totalLoggedSetsCount) series" : String(format: "Esf. %.1f", strain.strain21)
            case .cardioIntervals, .teamSport, .mindBody:
                return strain.strain21 > 0.1 ? String(format: "Esf. %.1f", strain.strain21) : "Zona \(liveZoneIndex)"
            }
        }()

        let secondaryMetric: String = {
            switch activity.layoutFamily {
            case .gpsPace, .gpsSpeed:
                return effectiveDistanceKm >= 0.01 ? String(format: "%.2f km · Z%d", effectiveDistanceKm, liveZoneIndex) : "Z\(liveZoneIndex) · \(activeSourceLabel)"
            case .swimmingPool:
                return "\(Int(effectiveDistanceMeters.rounded())) m · Piscina \(Int(poolLengthMeters))m"
            case .swimmingOpenWater:
                let p100 = gpsTracker.formattedPacePer100m(activeSec: activeSec, overrideDistanceMeters: effectiveDistanceMeters)
                return "\(p100) /100m · Z\(liveZoneIndex)"
            case .strength:
                if let lastEx = loggedExercises.last {
                    return "\(lastEx.name) · \(totalLoggedSetsCount) series"
                }
                return "Z\(liveZoneIndex) · \(activeSourceLabel)"
            case .cardioIntervals, .teamSport:
                return manualLaps.isEmpty ? "Z\(liveZoneIndex) · \(activeSourceLabel)" : "\(manualLaps.count) \(activity.lapActionLabel.lowercased())s · Z\(liveZoneIndex)"
            case .mindBody:
                return "Calma \(calmZonePercent())% · \(activeSourceLabel)"
            }
        }()

        WorkoutLiveActivityManager.shared.startOrUpdate(
            sessionId: sessionId,
            startedAt: startDt,
            workoutTitle: displayTitle,
            exerciseName: secondaryMetric,
            weightKg: 0,
            liveHrBpm: latestHrBpm ?? 0,
            zoneIndex: liveZoneIndex,
            activeKcal: kcal,
            completedSetsCount: totalLoggedSetsCount,
            currentRepCount: 0,
            currentPhaseLabel: "Z\(liveZoneIndex)",
            lastConcentricVelMs: 0,
            estimatedRir: nil,
            avgDepthPct: nil,
            isResting: false,
            restTargetHrBpm: nil,
            restIsReady: false,
            dualWristActive: false,
            asymmetryPct: nil,
            isPaused: isPaused,
            pausedElapsedSec: isPaused ? activeSec : nil,
            activeTimerStartDate: timerAnchor,
            activitySymbol: activity.sfSymbol,
            layoutFamilyRaw: activity.layoutFamily.rawValue,
            primaryMetricLabel: primaryMetric,
            secondaryMetricLabel: secondaryMetric,
            liveStrain21: strain.strain21,
            force: force
        )
    }

    // MARK: - Helpers

    private func recordLocallySavedSessionId(_ sid: String) {
        guard !sid.isEmpty else { return }
        locallySavedSessionIds.insert(sid)
        var arr = UserDefaults.standard.stringArray(forKey: Self.locallySavedSessionIdsKey) ?? []
        arr.removeAll { $0 == sid }
        arr.append(sid)
        if arr.count > 40 { arr.removeFirst(arr.count - 40) }
        UserDefaults.standard.set(arr, forKey: Self.locallySavedSessionIdsKey)
    }

    private func recordRecentActivity(_ id: String) {
        var list = recentActivityIds.filter { $0 != id }
        list.insert(id, at: 0)
        recentActivityIds = Array(list.prefix(8))
        UserDefaults.standard.set(recentActivityIds, forKey: Self.recentActivitiesKey)
    }

    private func resolveActivity(from payload: WatchLiveWorkoutPayload) -> AppleWorkoutActivityDefinition {
        if let catId = payload.activityCatalogId, let def = AppleWorkoutActivityCatalog.definition(forId: catId) {
            return def
        }
        if let raw = payload.hkActivityTypeRaw, let hk = HKWorkoutActivityType(rawValue: raw) {
            return AppleWorkoutActivityCatalog.resolve(
                hkActivityType: hk,
                isIndoor: payload.isIndoor ?? false,
                isOpenWater: payload.isOpenWater ?? false,
                preferredTitle: payload.workoutTitle
            )
        }
        if payload.isFunctionalStrength {
            return AppleWorkoutActivityCatalog.definition(forId: "functional_strength") ?? AppleWorkoutActivityCatalog.defaultStrength
        }
        if payload.isStrength {
            return AppleWorkoutActivityCatalog.definition(forId: "traditional_strength") ?? AppleWorkoutActivityCatalog.defaultStrength
        }
        return AppleWorkoutActivityCatalog.defaultRunning
    }

    static func optimalStrainTarget(forRecoveryPct recovery: Int) -> (low: Double, high: Double) {
        switch recovery {
        case 80...100: return (14.0, 18.0)
        case 67...79: return (12.0, 16.0)
        case 50...66: return (10.0, 13.5)
        case 34...49: return (7.0, 10.5)
        default: return (4.0, 8.0)
        }
    }
}
