import Foundation
import Observation
import Combine
import SwiftUI
import UIKit
import AppleWatchReader
import WhoopBLE
import WhoopProtocol

struct MetricWindowSeries {
    let dates: [String]
    let values: [Double?]
    let realPoints: [Double]
    let windowRangeLabel: String
    let canStepForward: Bool
    let canStepBackward: Bool
    var priorValues: [Double?] = []
}

enum SyncBannerState: Equatable {
    case hidden
    case syncing(String)
    case synced(String)
    case notice(String)
}

/// Bitmask of physiological/UI domains observed by a memoized derived metric so SwiftUI views
/// register Observation ONLY on their own domain (zero cross-tab redraws!).
struct DerivedObservationDomains: OptionSet {
    let rawValue: UInt8
    static let biometrics = DerivedObservationDomains(rawValue: 1 << 0)
    static let fitness    = DerivedObservationDomains(rawValue: 1 << 1)
    static let nutrition  = DerivedObservationDomains(rawValue: 1 << 2)
    static let journal    = DerivedObservationDomains(rawValue: 1 << 3)
    static let biology    = DerivedObservationDomains(rawValue: 1 << 4)
    static let weather    = DerivedObservationDomains(rawValue: 1 << 5)
}

/// High-frequency (1 Hz) rest timer observable isolated from `ImprovingStore` so ticks never redraw the whole app.
@MainActor
@Observable
final class RestTimerState {
    var isRunning: Bool = false
    var secondsRemaining: Int = 90
}

/// High-frequency live BLE heart-rate, packet counter, connection detail & logs isolated from `ImprovingStore`
/// so 1 Hz–150 Hz WHOOP notifications NEVER trigger full-app SwiftUI redraws across Hoy, Diario, Fitness & Biología!
@MainActor
@Observable
final class LiveBleTelemetryState {
    var liveHrBpm: Int? = nil
    var batteryPercent: Int? = nil
    var isCharging: Bool = false
    var batteryPackPercent: Int? = nil
    var packetsReceived: Int = 0
    var cachedDaysCount: Int = 0
    var connectionState: WhoopBLEReader.ConnectionState = .idle
    var backlogPagesBehind: Int? = nil
    var clockDriftSeconds: Int? = nil
    var offloadChunksAcked: Int = 0
    var isOffloadingHistory: Bool = false
    var offloadProgress: Double? = nil
    var offloadCurrentChunkUnix: Int? = nil
    var offloadBatchIndex: Int = 1
    var offloadSessionStartBacklogPages: Int? = nil
    var offloadFramesThisSession: Int = 0
    var offloadPagesPerSecond: Double? = nil
    var offloadEstimatedSecondsRemaining: Int? = nil
    var lastSyncedChunkUnix: Int? = nil
    var lastDisconnectReason: String? = nil
    var pairingGuideHint: String? = nil
    var rapidReconnectPaused: Bool = false
    /// Live ~437 Hz WHOOP 4.0 optical PPG oscilloscope telemetry (isolated here -> zero cross-tab redraws!).
    var isLiveOpticalStreaming: Bool = false
    var liveOpticalWaveform: [Float] = []
    var liveOpticalEstimatedBpm: Int? = nil
    var liveOpticalRespRpm: Double? = nil
    var liveOpticalQualityPct: Int = 0
    var liveOpticalPerfusionPct: Int = 0
    var liveOpticalPulseDetected: Bool = false
    var liveOpticalPacketsCount: Int = 0
    /// Latest decoded response to `GET_BODY_LOCATION_AND_STATUS` (cmd 84).
    var latestBodyLocation: WhoopBodyLocationReading? = nil
    /// Block 1 & 2 BLE reliability, alarm readback, extended battery & iPhone BLE HR broadcaster telemetry.
    var encryptedBondVerified: Bool = false
    var helloSuppressedForStrap: Bool = false
    var stuckStrapDetected: Bool = false
    var lastSyncAttributionText: String? = nil
    var pendingSyncDiagnosticText: String? = nil
    var verifiedAlarmEpochSec: Int? = nil
    var alarmReadbackStatusText: String? = nil
    var extendedBatteryVoltageV: Double? = nil
    var extendedBatteryReport: String? = nil
    var phoneHrBroadcasterAdvertising: Bool = false
    var phoneHrBroadcasterSubscribers: Int = 0
    var phoneHrBroadcasterStatusNote: String? = nil
    var bleLogs: [String] = [
        "Conecta tu WHOOP por Bluetooth para fusionarla automáticamente con Apple Watch (sin suscripción)."
    ]
}

/// High-frequency live biofeedback, silent cardio zone pacer & orthostatic test state isolated from `ImprovingStore`
/// so 8 Hz breathing ticks and live 437 Hz PPG beats NEVER redraw unrelated app tabs!
@MainActor
@Observable
final class LiveBiofeedbackState {
    enum OrthostaticPhase: String, Equatable, Sendable {
        case idle
        case supine
        case transition
        case standing
        case completed
    }

    // Closed-Loop Vagal Resonance (437 Hz PPG + Haptics)
    var vagalActive: Bool = false
    var vagalIsSweepMode: Bool = false
    var vagalTargetRpm: Double = 5.5
    var vagalElapsedSec: Int = 0
    var vagalStageIndex: Int = 0
    var vagalMetrics: VagalCoherenceLiveMetrics = .empty
    var vagalSweepResults: [VagalSweepStageResult] = []
    var vagalHapticPacingEnabled: Bool = true
    var vagalBeatHrTrace: [Double] = []

    // Silent Haptic Cardio HR-Zone Coach
    var cardioActive: Bool = false
    var cardioPreset: CardioZoneTargetPreset = .zone2
    var cardioMinBpm: Int = 125
    var cardioMaxBpm: Int = 142
    var cardioStatus: CardioZoneCurrentStatus = .inZone
    var cardioInZonePct: Int = 0
    var cardioElapsedSec: Int = 0
    var cardioCuesSent: Int = 0
    var cardioLastCueText: String? = nil

    // Morning Orthostatic Test + 437 Hz Arterial Morphology
    var orthoPhase: OrthostaticPhase = .idle
    var orthoPhaseRemainingSec: Int = 0
    var orthoSupineBeatsCount: Int = 0
    var orthoStandingBeatsCount: Int = 0
    var orthoLatestResult: OrthostaticTestRecord? = nil
    var orthoErrorText: String? = nil

    var orthoActive: Bool {
        orthoPhase == .supine || orthoPhase == .transition || orthoPhase == .standing
    }
}

@MainActor
@Observable
final class ImprovingStore {

    nonisolated static let currentSchemaVersion = 4
    static let geminiKeychainAccount = "gemini_api_key_v1"

    struct PersistedSnapshot: Codable {
        var schemaVersion: Int?
        var userProfile: UserPhysiologyProfile
        var isDarkMode: Bool
        var hasImportedOrPairedRealData: Bool
        var realHistory: [String: RealBiometricDaySummary]
        var journalCheckins: [String: [String: JournalCheckState]]
        var journalMoodByDate: [String: Int]
        var geminiApiKey: String
        var selectedGeminiModel: String
        var mealsByDate: [String: [NutritionMealItem]]
        var hydrationGlassesByDate: [String: Int]
        var smartAlarmEnabled: Bool
        var wakeOffsetMinutes: Int
        var sleepGoalPct: Int
        var visibleTabs: [MainTab]
        var sectionCoachingCache: [String: SectionCoachingCard]?
        var processedAutoSyncSignatures: [String]?
        var lastAutoSyncStatus: String?
        var shortcutSyncName: String?
        var autoRunShortcutOnOpen: Bool?
        var workoutRoutines: [WorkoutRoutineTemplate]?
        var strengthLogs: [StrengthLoggedSet]?
        var manualNutrientsByDate: [String: [String: Double]]?
        var hiddenJournalHabitIds: [String]?
        var enabledExtraJournalHabitIds: [String]? = nil
        var customJournalHabits: [CustomJournalHabit]?
        var journalNotesByDate: [String: String]?
        var journalEventTimesByDate: [String: [String: String]]?
        var notificationSettings: SmartNotificationSettings?
        var savedFoodsLibrary: [SavedFoodLibraryItem]?
        var customNutritionGoals: CustomNutritionGoals?
        var homeLayout: HomeLayoutPreferences?
        var coachThreads: [CoachChatThread]?
        var activeCoachThreadId: String?
        var labReports: [LabReportRecord]?
        var weeklyAiInsightsCache: [String: WeeklyAiReviewInsight]?
        var cloudAIEnabled: Bool?
        var allowKeylessAIFallback: Bool?
        var redactPIIFromAI: Bool?
        var hideAiMessages: Bool? = nil
        var healthKitPreviouslyAuthorized: Bool?
        var napMinutesByDate: [String: Int]?
        var journalQuantitiesByDate: [String: [String: Double]]?
        var coachMemoryNotes: [String]?
        var globalGoalMode: GlobalGoalMode?
        var nutritionRecipes: [NutritionRecipeTemplate]?
        var cycleTrackingSettings: CycleTrackingSettings?
        var autoDeloadModeActive: Bool?
        var weatherCityName: String?
        var weatherSnapshot: WeatherPhysiologySnapshot?
        var coachPersonalityTone: CoachPersonalityTone?
        var coachDetailLevel: CoachDetailLevel?
        var archivedAiInsights: [ArchivedAiInsight]?
        var dynamicStrainNutritionEnabled: Bool?
        var activeGoalEventPlan: GoalEventPlan?
        var voiceReadoutAutoEnabled: Bool?
        var hrvCalculationMethod: HRVCalculationMethod?
        var useMindfulMorningHrv: Bool?
        var dualSensorFusionMode: DualSensorFusionMode?
        var preferredWhoopModelRaw: String?
        var whoopBroadcastHrEnabled: Bool?
        var whoopFirmwareAlarmSyncEnabled: Bool?
        var whoopWorkoutHapticsEnabled: Bool? = nil
        var whoopCircadianDlmoHapticEnabled: Bool? = nil
        var whoopWearPlacementMode: WhoopWearPlacementMode? = nil
        var whoopAutoDetectedPlacement: WhoopEffectivePlacement? = nil
        var personalVagalResonanceRpm: Double? = nil
        var orthostaticTestHistory: [OrthostaticTestRecord]? = nil
        var whoopSensorCacheByDate: [String: WhoopBleDailySensorCache]?
        var coachAIEngine: CoachAIEngine?
        var watchRawByDate: [String: WatchRawDaySnapshot]? = nil
        var coachMemories: [CoachMemoryRecord]? = nil
        var coachEpisodes: [CoachEpisodeSummary]? = nil
        var coachAutoMemoryMode: CoachAutoMemoryMode? = nil
        var physiologyCalibrationVersion: Int? = nil
        var autoSensorModeSwitchingEnabled: Bool? = nil
        var dismissedCoachingSlotKeys: [String]? = nil
        var calendarSyncEnabled: Bool? = nil
        var calendarPrivacyMode: CalendarPrivacyMode? = nil
        var selectedCalendarIds: [String]? = nil
        var googleCalendarIcsUrl: String? = nil
        var calendarAllowCoachWrites: Bool? = nil
        var calendarContextSnapshot: CalendarContextSnapshot? = nil
        var deletedWorkoutIds: [String]? = nil
        var deletedWorkoutExclusions: [DeletedWorkoutExclusion]? = nil
        var calendarSelectionExplicitlyEmpty: Bool? = nil
        var biometricAppLockEnabled: Bool? = nil
        var privacyBlurOnBackgroundEnabled: Bool? = nil
    }

    /// Shared app-wide store instance booted synchronously from `ImprovingAppDelegate` for background BLE state restoration.
    static let shared = ImprovingStore()
    static weak var activeSharedStore: ImprovingStore?
    var pendingDeepLinkRoute: DeepLinkRequest? = nil
    var isDarkModeActive: Bool = BevelColors.isDarkMode

    // Native SQLite WAL & AES-256-GCM Encrypted iCloud status (tracked ONLY by DispositivosScreen!)
    var sqliteStats: SQLiteDatabaseStats = .empty
    var storageBreakdown: SQLiteStorageBreakdown = .empty
    var isRunningStorageMaintenance: Bool = false
    var lastStorageMaintenanceReport: StorageMaintenanceReport? = nil
    var isHydratingHistoricalArchive: Bool = false
    var cloudSyncStatus: CloudSyncStatusSnapshot = CloudSyncStatusSnapshot()

    // Domain-scoped tracked revision tokens so memoized derived calls subscribe ONLY to their own domain!
    var biometricsDomainRevision: UInt64 = 0
    var fitnessDomainRevision: UInt64 = 0
    var nutritionDomainRevision: UInt64 = 0
    var journalDomainRevision: UInt64 = 0
    var biologyDomainRevision: UInt64 = 0
    var weatherDomainRevision: UInt64 = 0

    // Non-observed mirror generations used inside `ensureDerivedCacheFresh` (ZERO cross-domain Observation leaks!)
    @ObservationIgnored var _biometricsGen: UInt64 = 0
    @ObservationIgnored var _fitnessGen: UInt64 = 0
    @ObservationIgnored var _nutritionGen: UInt64 = 0
    @ObservationIgnored var _journalGen: UInt64 = 0
    @ObservationIgnored var _biologyGen: UInt64 = 0
    @ObservationIgnored var _weatherGen: UInt64 = 0
    @ObservationIgnored var _dayOffsetMirror: Int = 0
    @ObservationIgnored var _dataRevMirror: Int = 0

    // Isolated high-frequency observables (1 Hz timer / BLE stream / 20 Hz VBT motion / 8 Hz biofeedback)
    let restTimer = RestTimerState()
    let liveBleTelemetry = LiveBleTelemetryState()
    let helioTelemetry = HelioLiveTelemetryState()
    let liveStrengthSession = LiveStrengthSessionController()
    let helioLiveWorkout = HelioLiveWorkoutController()
    let liveBiofeedback = LiveBiofeedbackState()
    @ObservationIgnored let friendsService = ImprovingFriendsService()
    var showLiveWorkoutModal: Bool = false
    var showHelioLiveWorkoutModal: Bool = false
    var helioConnected: Bool = false
    var metricCalendarPresentation: MetricCalendarPresentation? = nil
    var lastSelectedCalendarTab: MetricCalendarTab = .recovery

    func openMetricCalendar(
        from anchorRect: CGRect,
        preferredTab: MetricCalendarTab? = nil,
        onDateSelected: ((Date) -> Void)? = nil
    ) {
        if metricCalendarPresentation != nil {
            metricCalendarPresentation = nil
            return
        }
        metricCalendarPresentation = MetricCalendarPresentation(
            anchorRect: anchorRect,
            preferredTab: preferredTab,
            onDateSelected: onDateSelected
        )
    }

    func dismissMetricCalendar() {
        guard metricCalendarPresentation != nil else { return }
        metricCalendarPresentation = nil
    }

    func clearMetricCalendarPresentationIfMatching(_ id: UUID) {
        if metricCalendarPresentation?.id == id {
            metricCalendarPresentation = nil
        }
    }

    func openLiveWorkout(attachTo workout: EffortEventItem? = nil) {
        if let w = workout {
            liveStrengthSession.startSession(
                title: w.title,
                fromWatch: false,
                attachToWorkoutId: w.id,
                attachDateIso: w.dateIso ?? selectedDateIso,
                store: self
            )
        } else if !liveStrengthSession.isSessionActive {
            liveStrengthSession.startSession(
                title: "Fuerza funcional",
                fromWatch: false,
                store: self
            )
        } else {
            liveStrengthSession.ensureWhoopImuStreamingIfConnected(store: self)
            liveStrengthSession.ensureLiveActivityActiveIfRunning()
        }
        showLiveWorkoutModal = true
    }

    func openHelioLiveWorkout() {
        showHelioLiveWorkoutModal = true
    }

    var whoopLiveHrBpm: Int? {
        get { liveBleTelemetry.liveHrBpm }
        set {
            if liveBleTelemetry.liveHrBpm != newValue {
                liveBleTelemetry.liveHrBpm = newValue
            }
        }
    }
    var helioLiveHrBpm: Int? { helioTelemetry.liveHrBpm }
    var helioBatteryPct: Int? { helioTelemetry.batteryPercent }
    var helioHasSavedStrap: Bool { helioBleReader.hasSavedStrap }
    /// Real-time heart rate from whichever wrist strap is connected (WHOOP takes precedence if both connected).
    var activeLiveBandHrBpm: Int? { whoopLiveHrBpm ?? helioLiveHrBpm }
    var hasAnyLiveBandConnected: Bool { whoopConnected || helioConnected }
    var latestHelioHealthKitSyncDate: Date? {
        let latestEp = watchRawByDate.values.compactMap(\.latestHelioHealthKitEpoch).max()
        return latestEp.map { Date(timeIntervalSince1970: $0) }
    }
    var whoopIsCharging: Bool {
        get { liveBleTelemetry.isCharging }
        set {
            if liveBleTelemetry.isCharging != newValue {
                liveBleTelemetry.isCharging = newValue
            }
        }
    }
    var whoopBatteryPackPct: Int? {
        get { liveBleTelemetry.batteryPackPercent }
        set {
            if liveBleTelemetry.batteryPackPercent != newValue {
                liveBleTelemetry.batteryPackPercent = newValue
            }
        }
    }
    var whoopPacketsReceived: Int {
        get { liveBleTelemetry.packetsReceived }
        set {
            if liveBleTelemetry.packetsReceived != newValue {
                liveBleTelemetry.packetsReceived = newValue
            }
        }
    }
    var whoopBacklogPagesBehind: Int? {
        get { liveBleTelemetry.backlogPagesBehind }
        set {
            if liveBleTelemetry.backlogPagesBehind != newValue {
                liveBleTelemetry.backlogPagesBehind = newValue
            }
        }
    }
    var whoopClockDriftSeconds: Int? {
        get { liveBleTelemetry.clockDriftSeconds }
        set {
            if liveBleTelemetry.clockDriftSeconds != newValue {
                liveBleTelemetry.clockDriftSeconds = newValue
            }
        }
    }
    var bleLogs: [String] {
        get { liveBleTelemetry.bleLogs }
        set { liveBleTelemetry.bleLogs = newValue }
    }
    var restTimerRunning: Bool {
        get { restTimer.isRunning }
        set { restTimer.isRunning = newValue }
    }
    var restTimerSeconds: Int {
        get { restTimer.secondsRemaining }
        set { restTimer.secondsRemaining = newValue }
    }

    private static func makeDefaultUserProfile() -> UserPhysiologyProfile {
        var p = UserPhysiologyProfile()
        p.onboardingCompleted = false
        return p
    }

    var userProfile: UserPhysiologyProfile = ImprovingStore.makeDefaultUserProfile() {
        didSet {
            _biometricsGen &+= 1
            _fitnessGen &+= 1
            _biologyGen &+= 1
            _nutritionGen &+= 1
            if !isRestoringPersistedState {
                biometricsDomainRevision &+= 1
                fitnessDomainRevision &+= 1
                biologyDomainRevision &+= 1
                nutritionDomainRevision &+= 1
            }
        }
    }
    var dayOffset: Int = 0 {
        didSet { _dayOffsetMirror = dayOffset }
    }
    var hasImportedOrPairedRealData: Bool = false {
        didSet {
            _biometricsGen &+= 1
            if !isRestoringPersistedState { biometricsDomainRevision &+= 1 }
        }
    }
    var realHistory: [String: RealBiometricDaySummary] = [:] {
        didSet {
            _biometricsGen &+= 1
            if !isRestoringPersistedState {
                biometricsRevision &+= 1
                biometricsDomainRevision &+= 1
            }
        }
    }
    @ObservationIgnored var simulatedHistory: [String: RealBiometricDaySummary] = [:]
    var journalCheckinsByDate: [String: [String: JournalCheckState]] = [:] {
        didSet {
            _journalGen &+= 1
            if !isRestoringPersistedState {
                journalRevision &+= 1
                journalDomainRevision &+= 1
            }
        }
    }
    var journalMoodByDate: [String: Int] = [:] {
        didSet {
            _journalGen &+= 1
            if !isRestoringPersistedState {
                journalRevision &+= 1
                journalDomainRevision &+= 1
            }
        }
    }
    var mealsByDate: [String: [NutritionMealItem]] = [:] {
        didSet {
            _nutritionGen &+= 1
            if !isRestoringPersistedState {
                mealsRevision &+= 1
                nutritionDomainRevision &+= 1
            }
        }
    }
    var hydrationGlassesByDate: [String: Int] = [:] {
        didSet {
            _nutritionGen &+= 1
            if !isRestoringPersistedState {
                journalRevision &+= 1
                nutritionDomainRevision &+= 1
            }
        }
    }
    var manualNutrientsByDate: [String: [String: Double]] = [:] {
        didSet {
            _nutritionGen &+= 1
            if !isRestoringPersistedState {
                journalRevision &+= 1
                nutritionDomainRevision &+= 1
            }
        }
    }
    var hiddenJournalHabitIds: Set<String> = [] {
        didSet {
            _journalGen &+= 1
            if !isRestoringPersistedState {
                journalRevision &+= 1
                journalDomainRevision &+= 1
            }
        }
    }
    var customJournalHabits: [CustomJournalHabit] = [] {
        didSet {
            _journalGen &+= 1
            if !isRestoringPersistedState {
                journalRevision &+= 1
                journalDomainRevision &+= 1
            }
        }
    }
    var journalNotesByDate: [String: String] = [:] {
        didSet {
            _journalGen &+= 1
            if !isRestoringPersistedState {
                journalRevision &+= 1
                journalDomainRevision &+= 1
            }
        }
    }
    var journalEventTimesByDate: [String: [String: String]] = [:] {
        didSet {
            _journalGen &+= 1
            if !isRestoringPersistedState {
                journalRevision &+= 1
                journalDomainRevision &+= 1
            }
        }
    }
    /// Extra catalog habits from `JournalCatalog` explicitly enabled by the user or Coach IA (unselected by default).
    var enabledExtraJournalHabitIds: Set<String> = [] {
        didSet {
            _journalGen &+= 1
            if !isRestoringPersistedState {
                journalRevision &+= 1
                journalDomainRevision &+= 1
            }
        }
    }
    var notificationSettings: SmartNotificationSettings = SmartNotificationSettings()
    var notificationStatusText: String = "Avisos listos para configurar"
    var savedFoodsLibrary: [SavedFoodLibraryItem] = [] {
        didSet {
            if !isRestoringPersistedState { savedFoodsRevision &+= 1 }
        }
    }
    var customNutritionGoals: CustomNutritionGoals = CustomNutritionGoals() {
        didSet {
            _nutritionGen &+= 1
            if !isRestoringPersistedState { nutritionDomainRevision &+= 1 }
        }
    }
    var selectedNutritionTrendTab: NutritionTrendTab = .score
    var selectedHealthMetric: HealthMetricKind = .hrv
    var selectedHealthRange: String = "30 d"
    var selectedNutrientKey: String = "Proteína"
    var selectedTrendItem: EffortTrendItem? = nil
    var selectedWorkoutItem: EffortEventItem? = nil
    var selectedBodyMetric: BodyCompositionMetricKind = .weight
    var selectedBioLongevityMetric: BioLongevityMetricKind = .dailySteps
    var homeLayout: HomeLayoutPreferences = HomeLayoutPreferences()
    var pendingNutritionLaunchMode: NutritionComposerInitialMode? = nil
    var labReports: [LabReportRecord] = [] {
        didSet {
            _biologyGen &+= 1
            if !isRestoringPersistedState {
                biologyDomainRevision &+= 1
                labReportsRevision &+= 1
            }
        }
    }
    var weeklyAiInsightsCache: [String: WeeklyAiReviewInsight] = [:] {
        didSet {
            if !isRestoringPersistedState { aiCachesRevision &+= 1 }
        }
    }
    var isGeneratingWeeklyReviewAI: Bool = false

    var smartAlarmEnabled: Bool = true
    var wakeOffsetMinutes: Int = 0
    var sleepGoalPct: Int = 100 {
        didSet {
            _biometricsGen &+= 1
            if !isRestoringPersistedState { biometricsDomainRevision &+= 1 }
        }
    }
    var napMinutesByDate: [String: Int] = [:] {
        didSet {
            _biometricsGen &+= 1
            _journalGen &+= 1
            if !isRestoringPersistedState {
                journalRevision &+= 1
                biometricsDomainRevision &+= 1
                journalDomainRevision &+= 1
            }
        }
    }
    var journalQuantitiesByDate: [String: [String: Double]] = [:] {
        didSet {
            _journalGen &+= 1
            if !isRestoringPersistedState {
                journalRevision &+= 1
                journalDomainRevision &+= 1
            }
        }
    }
    var coachMemoryNotes: [String] = []
    var coachMemories: [CoachMemoryRecord] = [] {
        didSet {
            if !isRestoringPersistedState { aiCachesRevision &+= 1 }
        }
    }
    var coachEpisodes: [CoachEpisodeSummary] = [] {
        didSet {
            if !isRestoringPersistedState { aiCachesRevision &+= 1 }
        }
    }
    var coachAutoMemoryMode: CoachAutoMemoryMode = .automatic
    var dismissedCoachingSlotKeys: Set<String> = []
    var physiologyCalibrationVersion: Int = 0
    nonisolated static let currentPhysiologyCalibrationVersion: Int = 9
    var globalGoalMode: GlobalGoalMode = .longevidad {
        didSet {
            _fitnessGen &+= 1
            _nutritionGen &+= 1
            if !isRestoringPersistedState {
                fitnessDomainRevision &+= 1
                nutritionDomainRevision &+= 1
            }
        }
    }
    var nutritionRecipes: [NutritionRecipeTemplate] = []
    var cycleTrackingSettings: CycleTrackingSettings = CycleTrackingSettings() {
        didSet {
            _biometricsGen &+= 1
            _journalGen &+= 1
            if !isRestoringPersistedState {
                biometricsDomainRevision &+= 1
                journalDomainRevision &+= 1
            }
        }
    }
    var autoDeloadModeActive: Bool = false {
        didSet {
            _fitnessGen &+= 1
            if !isRestoringPersistedState { fitnessDomainRevision &+= 1 }
        }
    }
    var weatherCityName: String = ""
    var weatherSnapshot: WeatherPhysiologySnapshot? = nil {
        didSet {
            _weatherGen &+= 1
            if !isRestoringPersistedState { weatherDomainRevision &+= 1 }
        }
    }
    var isRefreshingWeather: Bool = false
    var coachPersonalityTone: CoachPersonalityTone = .directo
    var coachDetailLevel: CoachDetailLevel = .equilibrado
    var archivedAiInsights: [ArchivedAiInsight] = [] {
        didSet {
            if !isRestoringPersistedState { aiCachesRevision &+= 1 }
        }
    }
    var dynamicStrainNutritionEnabled: Bool = true {
        didSet {
            _nutritionGen &+= 1
            if !isRestoringPersistedState { nutritionDomainRevision &+= 1 }
        }
    }
    var activeGoalEventPlan: GoalEventPlan? = nil
    var voiceReadoutAutoEnabled: Bool = false
    var pendingLaunchRoutine: WorkoutRoutineTemplate? = nil
    var visibleTabs: Set<MainTab> = Set(MainTab.allCases)

    var whoopConnected: Bool = false
    var whoopScanning: Bool = false
    var whoopOffloadingHistory: Bool = false
    var whoopDeviceName: String = "WHOOP 4.0"
    var whoopFirmwareVersion: String? = nil
    var whoopHasSavedStrap: Bool = false
    var whoopBatteryPct: Int? = nil
    var preferredWhoopModel: WhoopModel = .whoop4
    var dualSensorFusionMode: DualSensorFusionMode = .autoBestOfBoth {
        didSet {
            _biometricsGen &+= 1
            if !isRestoringPersistedState { biometricsDomainRevision &+= 1 }
        }
    }
    var autoSensorModeSwitchingEnabled: Bool = true
    var currentSensorWearSnapshot: SensorWearStateSnapshot = .initial
    @ObservationIgnored var whoopSkinContactDetected: Bool? = nil
    @ObservationIgnored var whoopOffWristSinceEpoch: Double? = nil
    @ObservationIgnored var whoopLastWornSignalEpoch: Double? = nil
    @ObservationIgnored var lastWatchWornSignalEpoch: Double? = nil
    @ObservationIgnored var watchConnectivityIsReachable: Bool? = nil
    @ObservationIgnored var watchReportedIsCharging: Bool? = nil
    @ObservationIgnored var watchReportedBatteryPct: Int? = nil
    @ObservationIgnored var watchReportedStatusAtEpoch: Double = 0
    @ObservationIgnored var manualFusionOverrideCombinationKey: String? = nil
    @ObservationIgnored var lastWearEvaluationAtEpoch: Double = 0
    var whoopBroadcastHrEnabled: Bool = false
    var phoneBleHrBroadcasterEnabled: Bool = UserDefaults.standard.bool(forKey: WhoopHrBroadcaster.defaultsKey)
    var whoopFirmwareAlarmSyncEnabled: Bool = true
    var whoopWorkoutHapticsEnabled: Bool = true
    @ObservationIgnored let phoneHrBroadcaster = WhoopHrBroadcaster.shared
    var whoopCircadianDlmoHapticEnabled: Bool = true
    var whoopWearPlacementMode: WhoopWearPlacementMode = .auto
    var whoopAutoDetectedPlacement: WhoopEffectivePlacement = .wrist
    var personalVagalResonanceRpm: Double? = nil
    var orthostaticTestHistory: [OrthostaticTestRecord] = []
    var dismissedStrapFitBannerDateIso: String? = nil

    var effectiveWhoopPlacement: WhoopEffectivePlacement {
        switch whoopWearPlacementMode {
        case .auto: return whoopAutoDetectedPlacement
        case .wrist: return .wrist
        case .bicep: return .bicep
        }
    }

    @ObservationIgnored var whoopOpticalAnalyzer = WhoopOpticalWaveAnalyzer()
    @ObservationIgnored var lastDlmoHapticFiredDateIso: String? = nil
    @ObservationIgnored var lastDlmoCheckEpoch: Double = 0
    @ObservationIgnored var biofeedbackPpgExtractor = Ppg437SystolicPeakExtractor()
    @ObservationIgnored var vagalBeatsBuffer: [PpgDetectedBeat] = []
    @ObservationIgnored var vagalLastHapticPhaseKey: String? = nil
    @ObservationIgnored var vagalLastHapticEpoch: Double = 0
    @ObservationIgnored var vagalSessionStartedAt: Date? = nil
    @ObservationIgnored var vagalStageStartedAt: Date? = nil
    @ObservationIgnored var vagalTickTask: Task<Void, Never>? = nil
    @ObservationIgnored var cardioStateMachine: CardioZoneHapticStateMachine? = nil
    @ObservationIgnored var cardioStartedAt: Date? = nil
    @ObservationIgnored var cardioTickTask: Task<Void, Never>? = nil
    @ObservationIgnored var orthoSupineIbIs: [Double] = []
    @ObservationIgnored var orthoStandingIbIs: [Double] = []
    @ObservationIgnored var orthoSupineCycles: [[Double]] = []
    @ObservationIgnored var orthoSupineCycleDurs: [Double] = []
    @ObservationIgnored var orthoUsed437HzOptical: Bool = false
    @ObservationIgnored var orthoTickTask: Task<Void, Never>? = nil
    @ObservationIgnored var whoopPostOffloadSetupPending: Bool = false
    @ObservationIgnored var whoopDeferredSetupTask: Task<Void, Never>? = nil
    @ObservationIgnored var lastWhoopRealtimeRrEpoch: Double = 0
    @ObservationIgnored var inboxRetryCountBySignature: [String: Int] = [:]
    var deletedWorkoutIds: Set<String> = []
    var deletedWorkoutExclusions: [String: DeletedWorkoutExclusion] = [:]
    var calendarSelectionExplicitlyEmpty: Bool = false
    @ObservationIgnored var whoopAlarmDisarmPending: Bool = UserDefaults.standard.bool(forKey: "improving_whoop_alarm_disarm_pending_v1") {
        didSet {
            if customPersistenceURL == nil {
                UserDefaults.standard.set(whoopAlarmDisarmPending, forKey: "improving_whoop_alarm_disarm_pending_v1")
            }
        }
    }
    // @ObservationIgnored: mutating WHOOP sensor buckets on 1 Hz live packets or historical bursts NEVER triggers SwiftUI redraws!
    @ObservationIgnored var whoopSensorCacheByDate: [String: WhoopBleDailySensorCache] = [:] {
        didSet {
            if !isRestoringPersistedState {
                whoopCacheRevision &+= 1
            }
            if liveBleTelemetry.cachedDaysCount != whoopSensorCacheByDate.count {
                liveBleTelemetry.cachedDaysCount = whoopSensorCacheByDate.count
            }
        }
    }
    /// Immutable Apple Watch / HealthKit per-day raw layer (`watch_raw_days` SQLite table).
    /// HealthKit sync ONLY writes here so it can NEVER overwrite WHOOP BLE metrics or naps!
    @ObservationIgnored var watchRawByDate: [String: WatchRawDaySnapshot] = [:] {
        didSet {
            if !isRestoringPersistedState {
                watchRawRevision &+= 1
            }
        }
    }

    var healthKitAuthorized: Bool = false
    var healthKitSyncing: Bool = false
    var healthKitLastSyncText: String = "Listo"
    var hrvCalculationMethod: HRVCalculationMethod = .bevel {
        didSet {
            _biometricsGen &+= 1
            if !isRestoringPersistedState { biometricsDomainRevision &+= 1 }
        }
    }
    var useMindfulMorningHrv: Bool = false {
        didSet {
            _biometricsGen &+= 1
            if !isRestoringPersistedState { biometricsDomainRevision &+= 1 }
        }
    }
    @ObservationIgnored var healthKitPreviouslyAuthorized: Bool = false
    @ObservationIgnored var lastForegroundHealthKitSyncAt: Date = .distantPast
    @ObservationIgnored var lastHealthKitPersistedSyncEpoch: TimeInterval = UserDefaults.standard.double(forKey: "improving_hk_last_sync_epoch_v1")
    @ObservationIgnored var lastWhoopHistoryCommitAt: Date? = nil
    @ObservationIgnored var lastWhoopLiveHrRealHistoryCommitAt: Date? = nil
    @ObservationIgnored var lastCommittedLiveHrBpm: Int? = nil
    @ObservationIgnored var whoopPendingRrBuffer: [Double] = []
    @ObservationIgnored var whoopLiveRrBinId: Int? = nil
    @ObservationIgnored var whoopLiveRrBinSamples: [(ts: Int, rrMs: Int)] = []
    @ObservationIgnored var whoopLiveRrLastFlushCount: Int = 0
    @ObservationIgnored var whoopLiveRrActiveSource: RRSourceChannel? = nil
    @ObservationIgnored var whoopLastRealtimeRrEpoch: Double = 0
    @ObservationIgnored var pendingWhoopFusionDates: Set<String> = []
    @ObservationIgnored var pendingWhoopFusionTask: Task<Void, Never>? = nil
    @ObservationIgnored var pendingWhoopCompactionDates: Set<String> = []
    @ObservationIgnored var pendingWhoopCompactionMaxChunkId: Int64 = 0
    @ObservationIgnored var pendingWhoopChunksSinceCompaction: Int = 0
    @ObservationIgnored var pendingOffloadBufferedChunks: [(streams: Streams, family: DeviceFamily, rowId: Int64)] = []
    #if os(iOS)
    @ObservationIgnored var whoopOffloadBackgroundTaskId: UIBackgroundTaskIdentifier = .invalid
    #endif
    @ObservationIgnored var activeOffMainFusionTask: Task<Void, Never>? = nil
    @ObservationIgnored var bleStallRetryTask: Task<Void, Never>? = nil
    @ObservationIgnored var bleStallRetryCount: Int = 0
    @ObservationIgnored var reconcileGeneration: UInt64 = 0
    @ObservationIgnored var rawBlePacketCount: Int = 0
    @ObservationIgnored var lastBlePacketUiSyncAt: TimeInterval = 0
    @ObservationIgnored var inboxDebounceTask: Task<Void, Never>? = nil

    struct LatestBiometricsIndex {
        var vo2MaxRecord: (value: Double, dateIso: String)? = nil
        var hrRecoveryRecord: (value: Double, dateIso: String)? = nil
        var bodyWeightKg: Double? = nil
        var bodyFatPct: Double? = nil
        var leanMassKg: Double? = nil
        var bloodPressure: (sys: Int, dia: Int)? = nil
        var earliestDateIso: String? = nil
        var earliestPastDays: Int = 120
    }

    // Domain-partitioned derived metrics memoization caches (@ObservationIgnored: ZERO SwiftUI invalidation loops
    // and ZERO cross-domain cache wipeouts from 10 s WHOOP BLE ticks or unrelated Diario/water taps!)
    @ObservationIgnored var cachedBiometricsFp: String = ""
    @ObservationIgnored var cachedFitnessFp: String = ""
    @ObservationIgnored var cachedBiologyFp: String = ""
    @ObservationIgnored var cachedNutritionFp: String = ""
    @ObservationIgnored var cachedJournalFp: String = ""
    @ObservationIgnored var cachedWhoopRawFp: String = ""
    @ObservationIgnored var cachedGlobalFp: String = ""

    @ObservationIgnored private var _selectedDateCache: (dayOffset: Int, tzSec: Int, todayEndRefSec: TimeInterval, date: Date, iso: String)? = nil

    @ObservationIgnored var cachedTrainingLoad: [String: TrainingLoadAnalysis] = [:]
    @ObservationIgnored var cachedEffortTargets: [String: (
        range: ClosedRange<Double>,
        baselineStrainPct: Double?,
        sampleCount: Int,
        cardioState: TrainingLoadState?,
        sleepDebtMin: Int?,
        recBasis: Int
    )] = [:]
    @ObservationIgnored var cachedBioAge: (
        eval: BiologicalAgeEvaluation,
        hasData: Bool,
        meanRhr: Double?,
        meanHrv: Double?,
        meanSleep: Double?,
        meanSteps: Int?,
        vo2Val: Double?
    )? = nil
    @ObservationIgnored var cachedWeeklyReviews: [String: WeeklyReviewReport] = [:]
    @ObservationIgnored var cachedJournalImpacts: [String: [JournalHabitImpactItem]] = [:]
    @ObservationIgnored var cachedVitalBands: [HealthMetricKind: (low: Double, high: Double, isPersonal: Bool)] = [:]
    @ObservationIgnored var cachedHealthMonitorAlerts: [String: HealthMonitorPhysiologicalAlert] = [:]
    @ObservationIgnored var cachedOvertrainingAssessment: OvertrainingDeloadAssessment? = nil
    @ObservationIgnored var cachedMorningBriefing: MorningBriefingSnapshot? = nil
    @ObservationIgnored var cachedPersonalSensitivityTwin: PersonalSensitivityTwinSnapshot? = nil
    @ObservationIgnored var cachedProactiveImmunityRadar: ProactiveImmunityRadarSnapshot? = nil
    @ObservationIgnored var cachedTodayConfidence: DayConfidenceEvaluation? = nil
    @ObservationIgnored var cachedRecoveryDrivers: RecoveryDriversBreakdown? = nil
    @ObservationIgnored var cachedDynamicLthr: LactateThresholdEstimate? = nil
    @ObservationIgnored var cachedRunningBiomechanics: NeuromuscularFatigueSnapshot?? = nil
    @ObservationIgnored var cachedTonightSleepNeed: (baseMin: Int, debtMin: Int, strainExtraMin: Int, napCreditMin: Int, goalPct: Int, totalMin: Int)? = nil
    @ObservationIgnored var cachedNocturnalHrMorphology: [String: NocturnalHrMorphologyReport?] = [:]
    @ObservationIgnored var cachedMentalPhysicalStress: [String: MentalPhysicalStressReport] = [:]
    @ObservationIgnored var cachedHrvStability: [String: HrvStabilityAndPeakReport] = [:]
    @ObservationIgnored var cachedCircadianTwin: [String: (bucket5m: Int, calStamp: Double, snapshot: CircadianDigitalTwinSnapshot?)] = [:]
    @ObservationIgnored var cachedStrapFitReports: [String: WhoopStrapFitReport?] = [:]
    @ObservationIgnored var cachedManualCompletedCounts: [String: Int] = [:]
    @ObservationIgnored var cachedAutoJournalStates: [String: JournalCheckState] = [:]
    @ObservationIgnored var cachedPaceOfAging: PaceOfAgingSnapshot?? = nil
    @ObservationIgnored var cachedTrailingSummaries: [String: [(iso: String, summary: RealBiometricDaySummary?)]] = [:]
    @ObservationIgnored var cachedPersonalizedNorms: PersonalizedPhysiologyNorms? = nil
    @ObservationIgnored var cachedPersonalizedNormsProfile: UserPhysiologyProfile? = nil

    // High-frequency tab/detail screen caches (eliminates O(N log N) full-history sorts & redundant recomputes inside `body`!)
    @ObservationIgnored var cachedLatestBiometrics: LatestBiometricsIndex? = nil
    @ObservationIgnored var cachedSleepConsistency: Int?? = nil
    @ObservationIgnored var cachedRealSleepScheduleLabels: (windDown: String, bedtime: String, wakeTime: String)?? = nil
    @ObservationIgnored var cachedWorkoutTimelineOverlays: [TimelineWorkoutOverlay]? = nil
    @ObservationIgnored var cachedCircadianAndLatency: CircadianAndLatencySnapshot? = nil
    @ObservationIgnored var cachedLongevityZoneProgress: LongevityZoneProgressSnapshot? = nil
    @ObservationIgnored var cachedLatestBiomarkers: [LabBiomarkerItem]? = nil
    @ObservationIgnored var cachedMuscleGroupSnapshots: [MuscleGroupSnapshot]? = nil
    @ObservationIgnored var cachedStrengthLogsByDate: [String: [StrengthLoggedSet]]? = nil
    @ObservationIgnored var cachedExercisePerfSnapshots: [String: ExercisePerformanceSnapshot] = [:]
    @ObservationIgnored var cachedDailyStrainBreakdownToday: DailyStrainBreakdown?? = nil
    @ObservationIgnored var cachedEmpiricalAdaptiveTdee: EmpiricalTdeeResult?? = nil
    @ObservationIgnored var cachedCalibratedMetabolic: (bmrKcal: Int, maintenanceKcal: Int, usedRealBasal: Bool)? = nil
    @ObservationIgnored var cachedEffectiveNutritionGoals: (kcal: Int, fatG: Int, carbsG: Int, proteinG: Int)? = nil
    @ObservationIgnored var cachedDailyMicronutrients: [MicronutrientDailySnapshot]? = nil
    @ObservationIgnored var cachedCaffeineWindow: (bucket5m: Int, snapshot: CaffeineWindowTimelineSnapshot)? = nil
    @ObservationIgnored var cachedUnifiedCausalInsights: [UnifiedCausalInsight]? = nil
    @ObservationIgnored var cachedEffortTrends: [EffortTrendItem]? = nil
    @ObservationIgnored var cachedRecoveryTrends: [EffortTrendItem]? = nil
    @ObservationIgnored var cachedSleepTrends: [EffortTrendItem]? = nil
    @ObservationIgnored var cachedStressTrends: [EffortTrendItem]? = nil
    @ObservationIgnored var cachedActiveJournalCatalogItems: [JournalCatalogItem]? = nil
    @ObservationIgnored var cachedAllTrackableManualHabitIds: [String]? = nil
    @ObservationIgnored var cachedAiContextJson: (key: String, builtAt: TimeInterval, result: (json: String, highlights: [String]))? = nil

    var personalizedNorms: PersonalizedPhysiologyNorms {
        let prof = userProfile
        if let cached = cachedPersonalizedNorms, cachedPersonalizedNormsProfile == prof {
            return cached
        }
        let computed = WhoopPhysiologyEngine.computePersonalizedNorms(profile: prof)
        cachedPersonalizedNorms = computed
        cachedPersonalizedNormsProfile = prof
        return computed
    }

    func ensureDerivedCacheFresh(observing domains: DerivedObservationDomains = .biometrics) {
        // Register Observation dependencies ONLY for the specific domains this metric actually depends on!
        _ = dayOffset
        if domains.contains(.biometrics) { _ = biometricsDomainRevision }
        if domains.contains(.fitness) { _ = fitnessDomainRevision }
        if domains.contains(.nutrition) { _ = nutritionDomainRevision }
        if domains.contains(.journal) { _ = journalDomainRevision }
        if domains.contains(.biology) { _ = biologyDomainRevision }
        if domains.contains(.weather) { _ = weatherDomainRevision }

        // Domain-partitioned fingerprints strictly from @ObservationIgnored mirrors (ZERO cross-domain cache wipeouts!)
        let bioFp = "\(_dayOffsetMirror)#\(_biometricsGen)#\(lastActiveCalendarDayIso)"
        if cachedBiometricsFp != bioFp {
            cachedBiometricsFp = bioFp
            cachedTrailingSummaries.removeAll(keepingCapacity: true)
            cachedVitalBands.removeAll(keepingCapacity: true)
            cachedHealthMonitorAlerts.removeAll(keepingCapacity: true)
            cachedTodayConfidence = nil
            cachedRecoveryDrivers = nil
            cachedDynamicLthr = nil
            cachedRunningBiomechanics = nil
            cachedTonightSleepNeed = nil
            cachedLatestBiometrics = nil
            cachedSleepConsistency = nil
            cachedRealSleepScheduleLabels = nil
            cachedWorkoutTimelineOverlays = nil
            cachedCircadianAndLatency = nil
            cachedRecoveryTrends = nil
            cachedSleepTrends = nil
            cachedStressTrends = nil
        }

        let fitFp = "\(bioFp)#\(_fitnessGen)"
        if cachedFitnessFp != fitFp {
            cachedFitnessFp = fitFp
            cachedTrainingLoad.removeAll(keepingCapacity: true)
            cachedOvertrainingAssessment = nil
            cachedHrvStability.removeAll(keepingCapacity: true)
            cachedMuscleGroupSnapshots = nil
            cachedStrengthLogsByDate = nil
            cachedExercisePerfSnapshots.removeAll(keepingCapacity: true)
            cachedDailyStrainBreakdownToday = nil
            cachedEffortTrends = nil
        }

        let biologyFp = "\(bioFp)#\(_biologyGen)#\(_fitnessGen)"
        if cachedBiologyFp != biologyFp {
            cachedBiologyFp = biologyFp
            cachedBioAge = nil
            cachedPaceOfAging = nil
            cachedLongevityZoneProgress = nil
            cachedLatestBiomarkers = nil
        }

        let nutFp = "\(bioFp)#\(_nutritionGen)#\(_journalGen)#\(notificationSettings.smartAlarmHour):\(notificationSettings.smartAlarmMinute)"
        if cachedNutritionFp != nutFp {
            cachedNutritionFp = nutFp
            cachedEmpiricalAdaptiveTdee = nil
            cachedCalibratedMetabolic = nil
            cachedEffectiveNutritionGoals = nil
            cachedDailyMicronutrients = nil
            cachedCaffeineWindow = nil
            cachedMuscleGroupSnapshots = nil
        }

        let jourFp = "\(bioFp)#\(_journalGen)#\(_nutritionGen)#\(_fitnessGen)"
        if cachedJournalFp != jourFp {
            cachedJournalFp = jourFp
            cachedManualCompletedCounts.removeAll(keepingCapacity: true)
            cachedAutoJournalStates.removeAll(keepingCapacity: true)
            cachedJournalImpacts.removeAll(keepingCapacity: true)
            cachedActiveJournalCatalogItems = nil
            cachedAllTrackableManualHabitIds = nil
        }

        let calFp = "\(calendarSyncEnabled ? 1 : 0)#\(calendarPrivacyMode.rawValue)#\(Int(calendarContextSnapshot?.updatedAtEpoch ?? 0))"
        let whoopFp = "\(bioFp)#\(whoopCacheRevision)#\(watchRawRevision)#\(_nutritionGen)#\(calFp)"
        if cachedWhoopRawFp != whoopFp {
            cachedWhoopRawFp = whoopFp
            cachedNocturnalHrMorphology.removeAll(keepingCapacity: true)
            cachedMentalPhysicalStress.removeAll(keepingCapacity: true)
            cachedCircadianTwin.removeAll(keepingCapacity: true)
            cachedStrapFitReports.removeAll(keepingCapacity: true)
        }

        let globFp = "\(bioFp)#\(_fitnessGen)#\(_nutritionGen)#\(_journalGen)#\(_biologyGen)#\(_weatherGen)#\(_dataRevMirror)"
        if cachedGlobalFp != globFp {
            cachedGlobalFp = globFp
            cachedEffortTargets.removeAll(keepingCapacity: true)
            cachedWeeklyReviews.removeAll(keepingCapacity: true)
            cachedMorningBriefing = nil
            cachedPersonalSensitivityTwin = nil
            cachedProactiveImmunityRadar = nil
            cachedUnifiedCausalInsights = nil
            cachedAiContextJson = nil
        }
    }

    /// Pre-warms lightweight pure-data caches for Diario, Fitness, and Biología right after cold boot
    /// so the very first bottom-tab tap renders instantaneously at 120 FPS with zero stutter.
    func prewarmTabDataCachesIfNeeded() {
        _ = latestBiometricsIndex
        _ = muscleGroupSnapshots()
        _ = biologicalAgeSnapshot()
        _ = activeJournalCatalogItems
    }

    // Automatic Apple Shortcuts / Files Folder Bridge (Zero Paid Entitlements!)
    var isAutoSyncing: Bool = false
    var autoSyncStatusText: String = "Listo · Esperando Atajos o carpeta Improving"
    var syncBannerState: SyncBannerState = .hidden
    var shortcutSyncName: String = "Sync Improving"
    var autoRunShortcutOnOpen: Bool = false
    @ObservationIgnored var processedAutoSyncSignatures: Set<String> = []
    @ObservationIgnored var processedAutoSyncSignaturesOrder: [String] = []
    @ObservationIgnored var lastShortcutTriggerAt: Date? = nil
    @ObservationIgnored var awaitingShortcutCallback: Bool = false
    @ObservationIgnored var lastIngestedPayloadHash: Int? = nil
    @ObservationIgnored var lastIngestedPayloadAt: Date? = nil
    @ObservationIgnored var syncBannerDismissTask: Task<Void, Never>? = nil
    @ObservationIgnored var shortcutTimeoutTask: Task<Void, Never>? = nil
    @ObservationIgnored var backgroundRecheckTask: Task<Void, Never>? = nil
    @ObservationIgnored var inboxDirectorySource: DispatchSourceFileSystemObject? = nil
    @ObservationIgnored var autoSyncSubdirSource: DispatchSourceFileSystemObject? = nil
    @ObservationIgnored var healthSyncFileSource: DispatchSourceFileSystemObject? = nil
    @ObservationIgnored var shortcutsLatestFileSource: DispatchSourceFileSystemObject? = nil
    @ObservationIgnored var pendingInboxRescan: (force: Bool, showBanner: Bool)? = nil
    @ObservationIgnored var lastActiveCalendarDayIso: String = ""

    var importStatus: ExportImportStatus = ExportImportStatus()
    var geminiApiKey: String = ""
    var selectedGeminiModel: String = "auto"
    var coachAIEngine: CoachAIEngine = .gemini
    var calendarSyncEnabled: Bool = false
    var calendarPrivacyMode: CalendarPrivacyMode = .categoriesOnly
    var selectedCalendarIds: Set<String> = []
    var googleCalendarIcsUrl: String = ""
    var calendarAllowCoachWrites: Bool = false
    var calendarContextSnapshot: CalendarContextSnapshot? = nil
    var availableDeviceCalendars: [CalendarSourceInfo] = []
    var calendarStatusMessage: String = ""
    @ObservationIgnored var calendarLastRefreshEpoch: TimeInterval = 0
    @ObservationIgnored var calendarRefreshing: Bool = false
    var cloudAIEnabled: Bool = true
    var allowKeylessAIFallback: Bool = false
    var redactPIIFromAI: Bool = false
    var hideAiMessages: Bool = false
    var biometricAppLockEnabled: Bool = false
    var privacyBlurOnBackgroundEnabled: Bool = true
    var availableAppUpdate: AppUpdateManifest? = nil
    var appUpdateCheckInProgress: Bool = false
    var lastAppUpdateStatusLabel: String? = nil
    @ObservationIgnored var lastAppUpdateCheckEpoch: TimeInterval = 0
    var dismissedAppUpdateKey: String = UserDefaults.standard.string(forKey: "improving_dismissed_app_update_key_v1") ?? ""

    var visibleAppUpdateBanner: AppUpdateManifest? {
        guard let upd = availableAppUpdate, upd.releaseKey != dismissedAppUpdateKey else { return nil }
        return upd
    }

    var isAIEnabled: Bool {
        coachAIEngine != .disabled
    }

    /// True when AI is active AND automatic embedded commentary cards / floating AI pills should be shown.
    var shouldShowEmbeddedAiMessages: Bool {
        isAIEnabled && !hideAiMessages
    }

    var effectiveCloudAIAllowed: Bool {
        cloudAIEnabled && coachAIEngine.allowsCloudGemini
    }
    var persistenceRecoveryNotice: String? = nil
    var coachMessages: [CoachChatMessage] = []
    var coachThreads: [CoachChatThread] = [] {
        didSet {
            if !isRestoringPersistedState {
                coachRevision &+= 1
            }
        }
    }
    var activeCoachThreadId: String? = nil
    var isCoachThinking: Bool = false
    var lastCoachErrorMessage: String? = nil
    @ObservationIgnored var activeCoachInteractionId: String? = nil
    @ObservationIgnored var coachReplyTask: Task<Void, Never>? = nil
    @ObservationIgnored var sectionCoachingTimestamps: [String: TimeInterval] = [:]

    // Background debounced SQLite WAL persistence queue + monotonic dirty-domain revisions (zero main-thread serialization jank!)
    let persistenceQueue = DispatchQueue(label: "com.improving.persist.queue", qos: .utility)
    let sqliteStore: ImprovingSQLiteStore
    @ObservationIgnored var pendingPersistWorkItem: DispatchWorkItem? = nil
    @ObservationIgnored var pendingWidgetPublishWorkItem: DispatchWorkItem? = nil
    @ObservationIgnored var lastPublishedWidgetFingerprint: String? = nil
    @ObservationIgnored var isRestoringPersistedState: Bool = false
    @ObservationIgnored var biometricsRevision: UInt64 = 0
    @ObservationIgnored var persistedBiometricsRevision: UInt64 = 0
    @ObservationIgnored var coachRevision: UInt64 = 0
    @ObservationIgnored var persistedCoachRevision: UInt64 = 0
    @ObservationIgnored var whoopCacheRevision: UInt64 = 0
    @ObservationIgnored var persistedWhoopCacheRevision: UInt64 = 0
    @ObservationIgnored var watchRawRevision: UInt64 = 0
    @ObservationIgnored var persistedWatchRawRevision: UInt64 = 0
    @ObservationIgnored var mealsRevision: UInt64 = 0
    @ObservationIgnored var persistedMealsRevision: UInt64 = 0
    @ObservationIgnored var journalRevision: UInt64 = 0
    @ObservationIgnored var persistedJournalRevision: UInt64 = 0
    @ObservationIgnored var strengthLogsRevision: UInt64 = 0
    @ObservationIgnored var persistedStrengthLogsRevision: UInt64 = 0
    @ObservationIgnored var labReportsRevision: UInt64 = 0
    @ObservationIgnored var persistedLabReportsRevision: UInt64 = 0
    @ObservationIgnored var savedFoodsRevision: UInt64 = 0
    @ObservationIgnored var persistedSavedFoodsRevision: UInt64 = 0
    @ObservationIgnored var aiCachesRevision: UInt64 = 0
    @ObservationIgnored var lastLiveWhoopReconcileAt: Date = .distantPast
    @ObservationIgnored var lastLiveHelioIntradayFoldAt: Date = .distantPast
    @ObservationIgnored var lastLiveHelioStepsReconcileAt: Date = .distantPast
    @ObservationIgnored var helioLiveWorkoutPauseIntervalsById: [String: [HelioHealthKitExportPauseInterval]] = [:]
    @ObservationIgnored var helioLiveRrBinId: Int? = nil
    @ObservationIgnored var helioLiveRrBinSamples: [(ts: Int, rrMs: Int)] = []
    @ObservationIgnored var helioLiveRrLastFlushCount: Int = 0
    @ObservationIgnored var helioBleRrUnavailableLogged: Bool = false
    @ObservationIgnored var helioSmartAlarmDetector: SmartSleepPhaseDetector? = nil
    @ObservationIgnored var helioSmartAlarmScheduleKey: String? = nil
    @ObservationIgnored var helioSmartAlarmPreWindowHrs: [Double] = []
    @ObservationIgnored var helioSmartAlarmLastEvalEpoch: TimeInterval = 0
    @ObservationIgnored var helioSmartAlarmLastFiredDateIso: String? = nil
    @ObservationIgnored var persistedAiCachesRevision: UInt64 = 0
    @ObservationIgnored var previousRealHistoryKeys: Set<String> = []
    @ObservationIgnored var previousWhoopCacheKeys: Set<String> = []
    @ObservationIgnored var previousWatchRawKeys: Set<String> = []
    @ObservationIgnored var previousMealKeys: Set<String> = []
    @ObservationIgnored var previousJournalKeys: Set<String> = []
    // CoW last-dispatched dictionary snapshots for O(1) dirty-date SQLite diffing (zero extra heap copies!)
    @ObservationIgnored var lastPersistedRealHistory: [String: RealBiometricDaySummary] = [:]
    @ObservationIgnored var lastPersistedWhoopCache: [String: WhoopBleDailySensorCache] = [:]
    @ObservationIgnored var lastPersistedWatchRaw: [String: WatchRawDaySnapshot] = [:]
    @ObservationIgnored var lastPersistedMealsByDate: [String: [NutritionMealItem]] = [:]
    @ObservationIgnored var lastPersistedJournalRecords: [String: SQLiteJournalDayRecord] = [:]
    @ObservationIgnored var pendingHistoricalHydrationCutoffIso: String? = nil
    @ObservationIgnored var historicalHydrationTask: Task<Void, Never>? = nil
    @ObservationIgnored var lastCloudSyncUploadAt: TimeInterval = 0
    @ObservationIgnored var cloudSyncTask: Task<Void, Never>? = nil

    // 4-Hour Time-Aware Section Coaching Cache
    var sectionCoachingCache: [String: SectionCoachingCard] = [:] {
        didSet {
            if !isRestoringPersistedState { aiCachesRevision &+= 1 }
        }
    }
    var loadingCoachingSections: Set<CoachingSection> = []
    var dataRevision: Int = 0 {
        didSet { _dataRevMirror = dataRevision }
    }
    @ObservationIgnored var coachingTasks: [CoachingSection: Task<Void, Never>] = [:]
    @ObservationIgnored var lastHeadlineBySection: [CoachingSection: String] = [:]

    @ObservationIgnored var strengthSets: [(id: String, exercise: String, reps: Int, weightKg: Double, completed: Bool)] = []
    var workoutRoutines: [WorkoutRoutineTemplate] = [] {
        didSet {
            _fitnessGen &+= 1
            if !isRestoringPersistedState { fitnessDomainRevision &+= 1 }
        }
    }
    var strengthLogs: [StrengthLoggedSet] = [] {
        didSet {
            _fitnessGen &+= 1
            if !isRestoringPersistedState {
                fitnessDomainRevision &+= 1
                strengthLogsRevision &+= 1
            }
        }
    }
    @ObservationIgnored var restTimerEndDate: Date? = nil

    let whoopBleReader: WhoopBLEReader
    let helioBleReader: HelioStrapBLEReader
    @ObservationIgnored var cancellables: Set<AnyCancellable> = []
    @ObservationIgnored var bleStreamTask: Task<Void, Never>?
    @ObservationIgnored var timerTask: Task<Void, Never>?

    let isoFormatter: DateFormatter = AppFormatters.isoDay

    let customPersistenceURL: URL?

    static func resolvePersistenceURL(custom: URL?) -> URL {
        if let custom {
            try? FileManager.default.createDirectory(at: custom.deletingLastPathComponent(), withIntermediateDirectories: true)
            return custom
        }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("improving_store_v3.json")
    }

    var persistenceURL: URL {
        Self.resolvePersistenceURL(custom: customPersistenceURL)
    }

    init(persistenceURL: URL? = nil, headlessBackground: Bool = false) {
        let resolvedURL = Self.resolvePersistenceURL(custom: persistenceURL)
        self.customPersistenceURL = persistenceURL
        self.sqliteStore = ImprovingSQLiteStore(dbURL: ImprovingSQLiteStore.sqliteURL(for: resolvedURL))
        self.whoopBleReader = (persistenceURL == nil && !headlessBackground)
            ? WhoopBLEReader.shared
            : WhoopBLEReader(startCentralManager: false)
        self.helioBleReader = (persistenceURL == nil && !headlessBackground)
            ? HelioStrapBLEReader.shared
            : HelioStrapBLEReader(startCentralManager: false)
        loadPersistedState()
        if headlessBackground {
            return
        }
        if persistenceURL == nil {
            Self.activeSharedStore = self
            #if os(iOS)
            WatchConnectivityBridge.shared.activate(store: self)
            #endif
        }
        // Strict zero-fabrication policy: NEVER generate fake simulatedHistory or fake meals/strength sets!
        lastActiveCalendarDayIso = isoFormatter.string(from: Date())
        bindWhoopBle()
        bindHelioBle()
        bindHealthKit()
        if persistenceURL == nil {
            NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    self?.handleCalendarDayRolloverIfNeeded()
                }
                .store(in: &cancellables)
            NotificationCenter.default.publisher(for: .improvingNapActionRequested)
                .receive(on: RunLoop.main)
                .sink { [weak self] note in
                    guard let self,
                          let napId = note.userInfo?["napId"] as? String,
                          let dateIso = note.userInfo?["dateIso"] as? String,
                          let decision = note.userInfo?["decision"] as? String else { return }
                    if decision == "confirm" {
                        self.confirmNapSession(id: napId, for: dateIso)
                    } else if decision == "dismiss" {
                        self.dismissNapSession(id: napId, for: dateIso)
                    }
                }
                .store(in: &cancellables)
        }
        // Ensure `En mi iPhone / Improving` folder is visible in Files app & watch live filesystem writes!
        if persistenceURL == nil {
            // Defer non-critical post-boot housekeeping asynchronously right after init() returns so
            // didFinishLaunchingWithOptions & first SwiftUI frame paint immediately with zero main-thread I/O stall!
            #if os(iOS)
            syncHealthKitConfiguration()
            if healthKitPreviouslyAuthorized {
                healthKitAuthorized = true
            }
            #endif
            Task { @MainActor [weak self] in
                guard let self else { return }
                _ = ShortcutsHealthSyncImporter.autoSyncInboxURL
                self.startInboxDirectoryWatcher()
                self.scanAutoSyncInboxIfNeeded(force: false, showBanner: false)
                self.refreshSmartNotificationSchedules(promptPermission: false)
                self.publishWidgetSnapshot(triggerReload: true, forceReload: false)
                #if os(iOS)
                if self.healthKitPreviouslyAuthorized {
                    await HealthKitReader.shared.restoreBackgroundObserversIfAuthorized()
                    await self.syncRecentAppleHealth(days: 3, showBanner: false)
                }
                #endif
            }
        } else {
            _ = ShortcutsHealthSyncImporter.autoSyncInboxURL
            scanAutoSyncInboxIfNeeded(force: false, showBanner: false)
            #if os(iOS)
            syncHealthKitConfiguration()
            #endif
            refreshSmartNotificationSchedules(promptPermission: false)
            publishWidgetSnapshot(triggerReload: true, forceReload: false)
        }
    }

    deinit {
        pendingPersistWorkItem?.cancel()
        pendingWidgetPublishWorkItem?.cancel()
        historicalHydrationTask?.cancel()
        pendingWhoopFusionTask?.cancel()
        activeOffMainFusionTask?.cancel()
        bleStallRetryTask?.cancel()
        cloudSyncTask?.cancel()
        bleStreamTask?.cancel()
        timerTask?.cancel()
        syncBannerDismissTask?.cancel()
        shortcutTimeoutTask?.cancel()
        backgroundRecheckTask?.cancel()
        inboxDebounceTask?.cancel()
        inboxDirectorySource?.cancel()
        autoSyncSubdirSource?.cancel()
        healthSyncFileSource?.cancel()
        shortcutsLatestFileSource?.cancel()
        for task in coachingTasks.values { task.cancel() }
    }

    func seedPreviewOnlyItemsIfNeeded() {
        guard !hasImportedOrPairedRealData else {
            // Zero fabricated strength sets when user has real data
            strengthSets = []
            return
        }
        let todayIso = isoFormatter.string(from: Date())
        if mealsByDate[todayIso] == nil {
            mealsByDate[todayIso] = [
                NutritionMealItem(id: "m1", title: "Bowl de avena, huevos y frutos rojos", timeLabel: "08:30", kcal: 540, proteinG: 36, carbsG: 58, fatG: 16, qualityScore: 88),
                NutritionMealItem(id: "m2", title: "Salmón a la plancha con arroz jazmín y aguacate", timeLabel: "14:15", kcal: 680, proteinG: 52, carbsG: 62, fatG: 22, qualityScore: 86),
                NutritionMealItem(id: "m3", title: "Pechuga de pavo, boniato asado y verduras", timeLabel: "20:45", kcal: 450, proteinG: 38, carbsG: 42, fatG: 12, qualityScore: 84),
            ]
        }
        if strengthSets.isEmpty {
            strengthSets = [
                ("s1", "Press banca inclinado", 8, 70, true),
                ("s2", "Press banca inclinado", 8, 72.5, true),
                ("s3", "Remo con barra", 10, 65, false),
                ("s4", "Sentadilla búlgara", 10, 40, false),
            ]
        }
    }

    func clearPreviewSeededArtifactsOnRealData() {
        strengthSets = []
        // Strip only seeded preview meal IDs ("m1", "m2", "m3") while keeping any meals the user manually logged!
        for (iso, list) in mealsByDate {
            let filtered = list.filter { !["m1", "m2", "m3"].contains($0.id) }
            if filtered.isEmpty {
                mealsByDate.removeValue(forKey: iso)
            } else {
                mealsByDate[iso] = filtered
            }
        }
    }

    // MARK: - Strict Zero-Fabrication Active History (Real Recorded Data ONLY)

    var activeHistory: [String: RealBiometricDaySummary] {
        realHistory
    }

    private func resolveSelectedDatePair() -> (date: Date, iso: String) {
        let off = dayOffset
        let now = Date()
        let nowRef = now.timeIntervalSinceReferenceDate
        let tzSec = TimeZone.current.secondsFromGMT(for: now)
        if let hit = _selectedDateCache, hit.dayOffset == off, hit.tzSec == tzSec, nowRef < hit.todayEndRefSec {
            return (hit.date, hit.iso)
        }
        let cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        let nextMidnight = cal.date(byAdding: .day, value: 1, to: startToday) ?? startToday.addingTimeInterval(86400)
        let dt = cal.date(byAdding: .day, value: -off, to: startToday) ?? startToday
        let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
        _selectedDateCache = (off, tzSec, nextMidnight.timeIntervalSinceReferenceDate, dt, iso)
        return (dt, iso)
    }

    var selectedDate: Date {
        resolveSelectedDatePair().date
    }

    var selectedDateIso: String {
        resolveSelectedDatePair().iso
    }

    var currentDaySummary: RealBiometricDaySummary? {
        realHistory[selectedDateIso]
    }

    /// Unified Morning Lock status for the selected day (consumed by Hoy, Recuperación, VFC detail, Watch & Widgets).
    var morningLockDisplayStatus: (isProvisional: Bool, isFinal: Bool, summary: String, sourceShort: String)? {
        guard let day = currentDaySummary, let lock = day.morningLock else { return nil }
        let rawSrc = lock.hrvSourceDeviceLabel
            ?? day.hrvSourceDeviceLabel
            ?? day.fusionProvenance?.hrvSource
            ?? watchRawByDate[selectedDateIso]?.primaryWearableSourceLabel
            ?? "Apple Watch"
        let cleanSrc = rawSrc.replacingOccurrences(of: " BLE", with: "")
        // Once a morning lock is sealed (isFinal == true), daytime WHOOP/Helio offloads NEVER revert it to Provisional!
        let offloadingProvisionalToday = (dayOffset == 0 && (whoopOffloadingHistory || helioTelemetry.isSyncingDirectHistory) && !lock.isFinal)
        let isProvisional = !lock.isFinal
        let hhmm = AppFormatters.hhmmString(from: Date(timeIntervalSince1970: lock.lockedAtEpoch))
        let summary: String
        if lock.isFinal {
            summary = "Sellada \(hhmm) · \(cleanSrc)"
        } else if offloadingProvisionalToday {
            summary = "Sincronizando noche \(cleanSrc)…"
        } else if let cov = lock.whoopNightCoveragePct, cov > 0 {
            summary = "Provisional · Consolidando \(cleanSrc) (\(cov)%)"
        } else {
            summary = "Provisional · Consolidando mañana (\(cleanSrc))"
        }
        return (isProvisional: isProvisional, isFinal: lock.isFinal, summary: summary, sourceShort: cleanSrc)
    }

    var latestAvailableDay: RealBiometricDaySummary? {
        activeHistory.keys.max().flatMap { activeHistory[$0] }
    }

    var earliestAvailableDate: Date {
        if let firstIso = activeHistory.keys.min(), let d = isoFormatter.date(from: firstIso) {
            return min(d, Calendar.current.date(byAdding: .year, value: -3, to: Date()) ?? d)
        }
        return Calendar.current.date(byAdding: .year, value: -3, to: Date()) ?? Date()
    }

    var dateLabel: String {
        if dayOffset == 0 {
            return "Hoy, " + AppFormatters.dMMM.string(from: Date()).replacingOccurrences(of: ".", with: "")
        }
        if dayOffset == 1 {
            return "Ayer, " + AppFormatters.dMMM.string(from: selectedDate).replacingOccurrences(of: ".", with: "")
        }
        let wd = AppFormatters.weekdayShortEs.string(from: selectedDate).capitalized.replacingOccurrences(of: ".", with: "")
        let dm = AppFormatters.dMMM.string(from: selectedDate).replacingOccurrences(of: ".", with: "")
        return "\(wd), \(dm)"
    }

    var fullDateLabel: String {
        AppFormatters.dMMMMyyyy.string(from: selectedDate)
    }

    var monthYearLabel: String {
        AppFormatters.shortMonthYearEs.string(from: selectedDate).replacingOccurrences(of: ".", with: "")
    }

    /// Strictly sleep-gated Sleep %: NEVER exists unless real recorded sleep exists for that date!
    func validSleepPct(for day: RealBiometricDaySummary?) -> Int? {
        guard let d = day, d.hasRecordedSleep, let sp = d.sleepPct else { return nil }
        return sp
    }

    /// Strictly sleep-gated Recovery %: NEVER exists unless real recorded sleep exists for that date!
    func validRecoveryPct(for day: RealBiometricDaySummary?) -> Int? {
        guard let d = day, d.hasRecordedSleep, let rec = d.recoveryPct else { return nil }
        return rec
    }

    var dataAvailability: DataAvailabilitySnapshot {
        let d = currentDaySummary
        return DataAvailabilitySnapshot(
            hasRecoveryData: validRecoveryPct(for: d) != nil,
            hasStrainData: d?.strainPct != nil,
            hasSleepData: d?.hasRecordedSleep == true && (validSleepPct(for: d) != nil || (d?.asleepMinutes ?? 0) >= RealBiometricDaySummary.minimumPrimarySleepMinutes),
            hasHrvData: d?.hrvMs != nil,
            hasRestingHrData: d?.restingHrBpm != nil,
            hasRespData: d?.respRateRpm != nil,
            hasSpo2Data: d?.spo2Percent != nil,
            hasTempData: d?.wristTempAbsoluteC != nil || d?.wristTempDeltaC != nil,
            hasStressData: d?.stressScore != nil || !(d?.stressSamples5m.isEmpty ?? true) || !(d?.stressSeries24h.isEmpty ?? true),
            hasEnergyData: d?.energyBankPercent != nil || !(d?.energySamples5m.isEmpty ?? true) || !(d?.energySeries24h.isEmpty ?? true),
            hasWorkoutData: !(d?.workouts.isEmpty ?? true)
        )
    }

    // MARK: - Strict Real Metrics (Zero Fabricated Defaults)

    var strainPercent: Int { currentDaySummary?.strainPct ?? 0 }
    var strain21: Double { currentDaySummary?.strain21 ?? 0 }
    var recoveryPercent: Int { validRecoveryPct(for: currentDaySummary) ?? 0 }
    var sleepPercent: Int { validSleepPct(for: currentDaySummary) ?? 0 }
    var hrvMs: Double { currentDaySummary?.hrvMs ?? 0 }
    var restingHrBpm: Double { currentDaySummary?.restingHrBpm ?? 0 }
    var liveHrBpm: Int? { currentDaySummary?.liveHrBpm }
    var respRateRpm: Double { currentDaySummary?.respRateRpm ?? 0 }
    var spo2Value: Double? { currentDaySummary?.spo2Percent }
    var spo2DisplayDouble: Double { currentDaySummary?.spo2Percent ?? 0 }
    var wristTempDeltaC: Double { resolvedWristTempDeltaCToday ?? 0 }
    var wristTempAbsoluteC: Double? { currentDaySummary?.wristTempAbsoluteC }

    /// Always resolves wrist temperature as a baseline-relative delta (°C) so Apple Watch & WHOOP share one unified scale.
    func resolvedWristTempDeltaC(for summary: RealBiometricDaySummary?) -> Double? {
        guard let d = summary else { return nil }
        if let delta = d.wristTempDeltaC, delta.isFinite {
            return AppleHealthExportImporter.round1(delta)
        }
        if let tAbs = d.wristTempAbsoluteC, tAbs.isFinite {
            let anchor = isoFormatter.date(from: d.dateIso) ?? selectedDate
            let rawDay = watchRawByDate[d.dateIso]
            let isHelioDay = (rawDay?.wristTempSourceIsHelio == true)
                || (d.sleepSourceLabel?.uppercased().contains("HELIO") == true)
                || (d.sleepSourceLabel?.uppercased().contains("AMAZFIT") == true)
            let isVerifiedBle = isHelioDay && ((rawDay?.wristTempSampleCount ?? 0) >= 30 || (rawDay?.helioDirectNightTemp5m.count ?? 0) >= 6)
            let trailingAbs = trailingCalendarSummaries(days: 30, endingAt: anchor)
                .dropLast()
                .compactMap { item -> Double? in
                    guard let sum = item.summary, let t = sum.wristTempAbsoluteC, (29.5...41.0).contains(t) else { return nil }
                    let rItem = watchRawByDate[item.iso]
                    let itemIsHelio = (rItem?.wristTempSourceIsHelio == true)
                        || (sum.sleepSourceLabel?.uppercased().contains("HELIO") == true)
                        || (sum.sleepSourceLabel?.uppercased().contains("AMAZFIT") == true)
                    guard itemIsHelio == isHelioDay else { return nil }
                    if isVerifiedBle {
                        let itemVerified = (rItem?.wristTempSampleCount ?? 0) >= 30 || (rItem?.helioDirectNightTemp5m.count ?? 0) >= 6
                        if !itemVerified && abs(t - tAbs) > 1.2 { return nil }
                    }
                    return t
                }
            let base = DualSensorFusionEngine.computeCleanTempBaseline(pool: trailingAbs, windowSize: 30) ?? tAbs
            return AppleHealthExportImporter.round1(tAbs - base)
        }
        return nil
    }

    var resolvedWristTempDeltaCToday: Double? {
        resolvedWristTempDeltaC(for: currentDaySummary)
    }

    static func formatTempDelta(_ delta: Double, includeUnit: Bool = true) -> String {
        let rounded = AppleHealthExportImporter.round1(delta)
        let clean = abs(rounded) < 0.05 ? 0.0 : rounded
        let core: String
        if clean == 0.0 {
            core = String(format: "%.1f", locale: Locale(identifier: "es_ES"), 0.0)
        } else {
            core = String(format: "%+.1f", locale: Locale(identifier: "es_ES"), clean)
        }
        return includeUnit ? "\(core) °C" : core
    }

    var dailyStrainBreakdownToday: DailyStrainBreakdown? {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness])
        if let hit = cachedDailyStrainBreakdownToday { return hit }
        guard let d = currentDaySummary else {
            cachedDailyStrainBreakdownToday = .some(nil)
            return nil
        }
        var histBest1RM: [String: Double] = [:]
        for s in strengthLogs where s.completed && s.weightKg > 0 && s.reps > 0 {
            let k = s.exercise.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let e1rm = s.weightKg * (1.0 + Double(s.reps) / 30.0)
            if e1rm > (histBest1RM[k] ?? 0) { histBest1RM[k] = e1rm }
        }
        let norms = personalizedNorms
        let rhrRef = d.restingHrBpm ?? norms.restingHrExpected
        let res = WhoopPhysiologyEngine.computeBevelStrainBreakdown(
            profile: userProfile,
            rhrBpm: rhrRef,
            hrZoneMinutes: d.hrZoneMinutes,
            workouts: d.workouts,
            activeKcal: d.activeKcal.map(Double.init),
            historicalBest1RMByExercise: histBest1RM,
            observedPeakHrBpm: observedMaxHeartRateBpm,
            hrZone0Minutes: d.hrZone0Minutes,
            stepsCount: d.stepsCount
        )
        cachedDailyStrainBreakdownToday = .some(res)
        return res
    }

    var wristTempRelativeHistoryOnly: Bool {
        true
    }

    var stressSamplesToday: [TimedBiometricPoint] {
        guard let d = currentDaySummary else { return [] }
        if !d.stressSamples5m.isEmpty { return d.stressSamples5m }
        if !d.stressSeries24h.isEmpty {
            return d.stressSeries24h.enumerated().map { TimedBiometricPoint(minuteOfDay: $0.offset * 60, value: $0.element) }
        }
        return []
    }

    var energySamplesToday: [TimedBiometricPoint] {
        guard let d = currentDaySummary else { return [] }
        if !d.energySamples5m.isEmpty { return d.energySamples5m }
        if !d.energySeries24h.isEmpty {
            return d.energySeries24h.enumerated().map { TimedBiometricPoint(minuteOfDay: $0.offset * 60, value: $0.element) }
        }
        return []
    }

    /// Daily mean physiological stress (stored in `stressScore` for trends & daily averages).
    var stressScore: Int { currentDaySummary?.stressScore ?? 0 }

    /// Live/Latest real physiological stress reading (exact last 5-min bucket from today's HR timeline!).
    /// Fixes the "always stuck at 23" issue where the 24h mean barely moves due to 7+ hours of low sleeping stress.
    var currentStressScore: Int {
        if let last = stressSamplesToday.last {
            return min(max(Int(last.value.rounded()), 1), 100)
        }
        return stressScore
    }

    /// Displayed dial value: live/latest reading on Today (`dayOffset == 0`), daily average on past days (`dayOffset > 0`).
    var displayStressScore: Int {
        if dayOffset == 0 && !stressSamplesToday.isEmpty {
            return currentStressScore
        }
        return stressAvg ?? stressScore
    }

    var stressMax: Int? {
        let vals = stressSamplesToday.map(\.value)
        return vals.max().map { Int($0.rounded()) }
    }
    var stressMin: Int? {
        let vals = stressSamplesToday.map(\.value)
        return vals.min().map { Int($0.rounded()) }
    }
    var stressAvg: Int? {
        if !stressSamplesToday.isEmpty {
            return WhoopPhysiologyEngine.computeAwakeDailyStressScore(
                stressSamples5m: stressSamplesToday,
                sleepStartEpoch: currentDaySummary?.sleepSession?.startEpochSec,
                sleepEndEpoch: currentDaySummary?.sleepSession?.endEpochSec
            )
        }
        return currentDaySummary?.stressScore
    }
    var lastStressSampleTimeLabel: String? {
        guard let last = stressSamplesToday.last else { return nil }
        return String(format: "%02d:%02d", (last.minuteOfDay / 60) % 24, last.minuteOfDay % 60)
    }

    var stressStatusLabel: String {
        guard dataAvailability.hasStressData else { return "Sin datos" }
        let s = displayStressScore
        if s <= 25 { return "Descanso" }
        if s <= 50 { return "Bajo" }
        if s <= 75 { return "Moderado" }
        return "Alto"
    }

    /// Always displays stress in Bevel's unified 0–100 scale across all calculation modes (Bevel / WHOOP / Apple Salud).
    var displayStressFormatted: String {
        "\(displayStressScore)"
    }

    func formatStressScore(_ raw0to100: Int) -> String {
        "\(raw0to100)"
    }

    var stressScaleSuffix: String {
        "/100"
    }

    var usesWhoopStressScale: Bool {
        false
    }

    var isWhoopMode: Bool {
        hrvCalculationMethod == .whoop
    }

    /// Ring progress (0...1) always displayed on Bevel's unified 0–100% scale.
    var displayEffortProgress: Double {
        guard dataAvailability.hasStrainData else { return 0.0 }
        return Double(strainPercent) / 100.0
    }

    /// Center readout on Strain ring: always Bevel percentage (`"58%"`) across all physiology modes.
    var displayEffortCenterText: String {
        "\(dataAvailability.hasStrainData ? strainPercent : 0)%"
    }

    /// Optimal target range always formatted on Bevel's `%` scale (`"45%–68%"`).
    var displayEffortTargetRangeText: String {
        effortTargetRangeText
    }

    /// Sleep ring %: always displays Bevel Sleep Score (0–100%) across all physiology modes.
    var displaySleepPercent: Int {
        guard dataAvailability.hasSleepData else { return 0 }
        return sleepPercent
    }

    /// Transparent baseline maturity indicator (e.g. "Base madura · 30/30 d" vs "Calibrando · 8/30 d").
    var baselineMaturityStatus: (daysLogged: Int, targetDays: Int, isMature: Bool, label: String) {
        let target = hrvCalculationMethod.baselineWindowDays
        let window = trailingCalendarSummaries(days: target)
        let logged = window.filter { ($0.summary?.hrvMs ?? 0) > 2.0 }.count
        let minMature = hrvCalculationMethod == .whoop ? 14 : 21
        let mature = logged >= minMature
        let text = mature
            ? "Base madura · \(logged)/\(target) d"
            : "Calibrando base · \(logged)/\(target) d"
        return (logged, target, mature, text)
    }

    /// Evaluates overnight HRV sampling density across the last 7 nights so Apple Watch users get honest signal quality feedback.
    var hrvSamplingDensityDiagnostic: (avgSamplesPerNight: Double, isLowDensity: Bool, tipText: String?) {
        let recent = trailingCalendarSummaries(days: 7).compactMap(\.summary)
        let counts: [Int] = recent.compactMap { d in
            guard d.hasRecordedSleep else { return nil }
            if let c = d.hrvSampleCount, c > 0 { return c }
            let chartCnt = d.sleepSession?.sleepHrvSamples.count ?? 0
            return chartCnt > 0 ? chartCnt : nil
        }
        guard !counts.isEmpty else { return (0, false, nil) }
        let avg = Double(counts.reduce(0, +)) / Double(counts.count)
        let isHelioRecent = recent.contains {
            ($0.hrvSourceDeviceLabel?.uppercased().contains("HELIO") == true)
            || ($0.hrvMethodLabel?.uppercased().contains("HELIO") == true)
            || ($0.sleepSourceLabel?.uppercased().contains("HELIO") == true)
        }
        let low = isHelioRecent ? (avg <= 3.5) : (avg <= 2.2 && hrvCalculationMethod != .appleHealth)
        let tip: String? = low
            ? (isHelioRecent
                ? "Zepp solo exportó \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), avg)) lecturas VFC/noche a Apple Salud (límite de la app Zepp). Activa el Modo Directo en Ajustes → Amazfit Helio Strap («Conectar cuenta Zepp en 1 paso») para descargar toda la curva nocturna de VFC RMSSD directamente desde la pulsera."
                : "Tu Apple Watch registró una media de \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), avg)) lecturas VFC/noche. Usa Modo Sueño cada noche o activa el ancla de Mindfulness matinal («Respirar» al despertar) para una serie latido a latido más estable.")
            : nil
        return (avg, low, tip)
    }

    /// Single-pass O(N) cached index of latest biometric values up to `selectedDateIso` + earliest available history date.
    /// Eliminates 9–22+ redundant O(N log N) full-history sorts per screen render across Fitness, Biología, Hoy, Nutrición & AskBevel!
    var latestBiometricsIndex: LatestBiometricsIndex {
        ensureDerivedCacheFresh(observing: .biometrics)
        if let hit = cachedLatestBiometrics { return hit }

        let selIso = selectedDateIso
        var idx = LatestBiometricsIndex()
        var bestVo2Iso = ""
        var bestHrrIso = ""
        var bestWeightIso = ""
        var bestFatIso = ""
        var bestLeanIso = ""
        var bestBpIso = ""
        var minIso: String? = nil

        for (iso, d) in activeHistory {
            if minIso == nil || iso < minIso! { minIso = iso }
            guard iso <= selIso else { continue }
            if let v = d.vo2MaxMlKgMin, iso >= bestVo2Iso {
                bestVo2Iso = iso
                idx.vo2MaxRecord = (v, iso)
            }
            if let v = d.hrRecoveryBpm, iso >= bestHrrIso {
                bestHrrIso = iso
                idx.hrRecoveryRecord = (v, iso)
            }
            if let v = d.bodyWeightKg, iso >= bestWeightIso {
                bestWeightIso = iso
                idx.bodyWeightKg = v
            }
            if let v = d.bodyFatPct, iso >= bestFatIso {
                bestFatIso = iso
                idx.bodyFatPct = v
            }
            if let v = d.leanMassKg, iso >= bestLeanIso {
                bestLeanIso = iso
                idx.leanMassKg = v
            }
            if let s = d.systolicBp, let dia = d.diastolicBp, iso >= bestBpIso {
                bestBpIso = iso
                idx.bloodPressure = (s, dia)
            }
        }

        idx.earliestDateIso = minIso
        if let firstIso = minIso, let firstDt = AppFormatters.parseIsoDay(firstIso) {
            let cal = Calendar.current
            let diff = cal.dateComponents([.day], from: firstDt, to: cal.startOfDay(for: Date())).day ?? 0
            idx.earliestPastDays = max(120, diff + 30)
        } else {
            idx.earliestPastDays = 120
        }

        cachedLatestBiometrics = idx
        return idx
    }

    var earliestAvailablePastDays: Int {
        latestBiometricsIndex.earliestPastDays
    }

    var latestVo2MaxRecord: (value: Double, dateIso: String)? {
        if let today = currentDaySummary?.vo2MaxMlKgMin { return (today, selectedDateIso) }
        return latestBiometricsIndex.vo2MaxRecord
    }

    var latestHrRecoveryRecord: (value: Double, dateIso: String)? {
        if let today = currentDaySummary?.hrRecoveryBpm { return (today, selectedDateIso) }
        return latestBiometricsIndex.hrRecoveryRecord
    }

    /// Cached grouping of completed strength logs by dateIso (avoids repeated O(M) dictionary builds on FitnessScreen & MuscleRecovery).
    var completedStrengthLogsByDate: [String: [StrengthLoggedSet]] {
        ensureDerivedCacheFresh(observing: [.fitness])
        if let hit = cachedStrengthLogsByDate { return hit }
        let grouped = Dictionary(grouping: strengthLogs.filter(\.completed), by: \.dateIso)
        cachedStrengthLogsByDate = grouped
        return grouped
    }

    func trainingLoadAnalysis(tab: TrainingLoadTab, spanDays: Int = 30, windowPageOffset: Int = 0) -> TrainingLoadAnalysis {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness])
        let key = "\(tab.rawValue)#\(spanDays)#\(windowPageOffset)"
        if let hit = cachedTrainingLoad[key] {
            return hit
        }
        let computed = WhoopPhysiologyEngine.computeTrainingLoadAnalysis(
            tab: tab,
            history: activeHistory,
            strengthLogs: strengthLogs,
            anchorDate: selectedDate,
            spanDays: spanDays,
            windowPageOffset: windowPageOffset,
            profile: userProfile
        )
        cachedTrainingLoad[key] = computed
        return computed
    }

    func muscleGroupSnapshots(for date: Date? = nil) -> [MuscleGroupSnapshot] {
        let useSelectedCache = (date == nil)
        if useSelectedCache {
            ensureDerivedCacheFresh(observing: [.biometrics, .fitness, .nutrition])
            if let hit = cachedMuscleGroupSnapshots { return hit }
        }
        let refDate = date ?? selectedDate
        let cal = Calendar.current
        let wKg = max(latestBodyWeightKg ?? userProfile.weightKg, 40.0)
        var recentProtGPerKg: [Double] = []
        for back in 0..<3 {
            if let dt = cal.date(byAdding: .day, value: -back, to: refDate) {
                let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
                let pG = (mealsByDate[iso] ?? []).reduce(0) { $0 + $1.proteinG }
                if pG >= 25 { recentProtGPerKg.append(Double(pG) / wKg) }
            }
        }
        let avgProtGKg = recentProtGPerKg.isEmpty ? nil : (recentProtGPerKg.reduce(0, +) / Double(recentProtGPerKg.count))
        let computed = WhoopPhysiologyEngine.computeMuscleGroupSnapshots(
            history: activeHistory,
            strengthLogs: strengthLogs,
            anchorDate: refDate,
            recentProteinGPerKg: avgProtGKg
        )
        if useSelectedCache {
            cachedMuscleGroupSnapshots = computed
        }
        return computed
    }

    func toggleRoutinePin(_ id: String) {
        if let idx = workoutRoutines.firstIndex(where: { $0.id == id }) {
            workoutRoutines[idx].isPinned.toggle()
            persistState()
        }
    }

    func saveRoutine(_ routine: WorkoutRoutineTemplate) {
        if let idx = workoutRoutines.firstIndex(where: { $0.id == routine.id }) {
            workoutRoutines[idx] = routine
        } else {
            workoutRoutines.insert(routine, at: 0)
        }
        persistState()
    }

    func deleteRoutine(_ id: String) {
        workoutRoutines.removeAll { $0.id == id }
        persistState()
    }

    @discardableResult
    func logCompletedStrengthSession(
        title: String,
        durationMin: Int,
        kcal: Int,
        sets: [StrengthLoggedSet],
        rpe: Int? = nil,
        notifyIfFresh: Bool = false,
        dateIso: String? = nil,
        endedAt: Date? = nil,
        customWorkoutId: String? = nil,
        sourceName: String? = nil,
        avgHrBpm: Int = 0
    ) -> EffortEventItem {
        let targetIso = (dateIso?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? dateIso!
            : selectedDateIso
        let evId = (customWorkoutId?.isEmpty == false) ? customWorkoutId! : UUID().uuidString
        var d = realHistory[targetIso] ?? activeHistory[targetIso] ?? RealBiometricDaySummary(dateIso: targetIso)
        // Check duplicate workout ID BEFORE appending `strengthLogs` so re-delivered WatchConnectivity events never duplicate sets!
        if let existing = d.workouts.first(where: { $0.id == evId }) {
            return existing
        }
        let completedOnly = sets.filter(\.completed)
        let totalSets = completedOnly.count
        for s in completedOnly {
            var enriched = s
            enriched.workoutId = evId
            enriched.dateIso = targetIso
            strengthLogs.append(enriched)
        }
        let totalVol = completedOnly.reduce(0.0) { $0 + Double($1.reps) * $1.weightKg }
        let muscleNames = Array(Set(completedOnly.flatMap { $0.primaryMuscles.map(\.rawValue) }))
        let estKcal = kcal > 0 ? kcal : max(durationMin * 5, totalSets * 12)
        let clampedRpe = rpe.map { min(max($0, 1), 10) }

        let nowFmt = AppFormatters.hhmm
        let cal = Calendar.current
        let now = Date()
        let selectedEndDate: Date = {
            if let explicitEnd = endedAt { return explicitEnd }
            let baseDate = AppFormatters.parseIsoDay(targetIso, calendar: cal) ?? selectedDate
            let timeComp = cal.dateComponents([.hour, .minute], from: now)
            return cal.date(
                bySettingHour: timeComp.hour ?? 12,
                minute: timeComp.minute ?? 0,
                second: 0,
                of: baseDate
            ) ?? baseDate
        }()
        let clampedDuration = max(durationMin, 5)
        let selectedStartDate = selectedEndDate.addingTimeInterval(-Double(clampedDuration * 60))
        let endStr = nowFmt.string(from: selectedEndDate)
        let startStr = nowFmt.string(from: selectedStartDate)

        // Group completed sets into structured `WorkoutExerciseEntry` so Watch/manual strength sessions
        // preserve full per-exercise sets/muscles when absorbed into an overlapping Apple Watch HKWorkout.
        let structuredExercises: [WorkoutExerciseEntry]? = {
            guard !completedOnly.isEmpty else { return nil }
            var order: [String] = []
            var byName: [String: [StrengthLoggedSet]] = [:]
            for s in completedOnly {
                let name = s.exercise.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = name.isEmpty ? "Ejercicio de fuerza" : name
                if byName[key] == nil { order.append(key) }
                byName[key, default: []].append(s)
            }
            return order.map { name in
                let group = byName[name] ?? []
                let primaryMuscles = Array(Set(group.flatMap(\.primaryMuscles)))
                let primarySet = Set(primaryMuscles)
                let secondaryMuscles = Array(Set(group.flatMap(\.secondaryMuscles))).filter { !primarySet.contains($0) }
                var shares: [MuscleShareEntry] = []
                if !primaryMuscles.isEmpty {
                    let primaryPool = secondaryMuscles.isEmpty ? 100 : 72
                    let pct = max(1, primaryPool / primaryMuscles.count)
                    shares.append(contentsOf: primaryMuscles.map { MuscleShareEntry(muscle: $0, sharePct: pct, isPrimary: true) })
                }
                if !secondaryMuscles.isEmpty {
                    let secPool = primaryMuscles.isEmpty ? 100 : 28
                    let pct = max(1, secPool / secondaryMuscles.count)
                    shares.append(contentsOf: secondaryMuscles.map { MuscleShareEntry(muscle: $0, sharePct: pct, isPrimary: false) })
                }
                let setEntries = group.map { s in
                    WorkoutExerciseSetEntry(weightKg: s.weightKg, reps: s.reps, setKind: s.setKind, completed: true)
                }
                return WorkoutExerciseEntry(name: name, sets: setEntries, muscleBreakdown: shares)
            }
        }()

        let ev = EffortEventItem(
            id: evId,
            title: title,
            timeRange: "\(startStr) - \(endStr)",
            durationMin: clampedDuration,
            avgHrBpm: max(avgHrBpm, 0),
            strainScore: 0,
            strainPct: 0,
            categoryLabel: "Fuerza",
            kcal: estKcal,
            distanceKm: nil,
            elevationM: nil,
            dateIso: targetIso,
            startEpochSec: Int64(selectedStartDate.timeIntervalSince1970),
            totalSets: totalSets > 0 ? totalSets : nil,
            totalVolumeKg: totalVol > 0 ? AppleHealthExportImporter.round1(totalVol) : nil,
            targetMuscles: muscleNames.isEmpty ? nil : muscleNames,
            rpe: clampedRpe,
            activeDurationSec: clampedDuration * 60,
            totalDurationSec: clampedDuration * 60,
            sourceName: sourceName,
            loggedExercises: structuredExercises
        )
        d.workouts.insert(ev, at: 0)
        d.workouts = WatchRawDaySnapshot.deduplicateWorkouts(d.workouts)
        let survivingId: String = {
            if d.workouts.contains(where: { $0.id == ev.id }) { return ev.id }
            if let sEp = ev.startEpochSec {
                let eEp = sEp + Int64(clampedDuration * 60)
                if let match = LiveStrengthSessionController.findOverlappingWorkout(in: d.workouts, startEp: sEp, endEp: eEp) {
                    return match.id
                }
            }
            return ev.id
        }()
        if survivingId != ev.id {
            for idx in strengthLogs.indices where strengthLogs[idx].workoutId == ev.id {
                strengthLogs[idx].workoutId = survivingId
            }
        }
        // Persist in realHistory first, then run the single authoritative strain/1RM/muscular/energy recomputer!
        realHistory[targetIso] = d
        recomputeWorkoutAndDayStrain(dateIso: targetIso, mutatedWorkoutId: survivingId, persist: true)
        let finalEv = realHistory[targetIso]?.workouts.first(where: { $0.id == survivingId }) ?? ev
        if notifyIfFresh {
            notifySingleFinishedWorkoutIfEligible(finalEv, dateIso: targetIso)
        }
        return finalEv
    }

    var energyPercent: Int { currentDaySummary?.energyBankPercent ?? 0 }
    var stepsCount: Int? { currentDaySummary?.stepsCount }
    var vo2Max: Double? { currentDaySummary?.vo2MaxMlKgMin }
    var latestVo2Max: Double? {
        if let today = currentDaySummary?.vo2MaxMlKgMin { return today }
        return latestBiometricsIndex.vo2MaxRecord?.value
    }
    var latestHrRecoveryBpm: Double? {
        if let today = currentDaySummary?.hrRecoveryBpm { return today }
        return latestBiometricsIndex.hrRecoveryRecord?.value
    }
    var latestBodyWeightKg: Double? {
        if let w = currentDaySummary?.bodyWeightKg { return w }
        return latestBiometricsIndex.bodyWeightKg
    }
    var latestBodyFatPct: Double? {
        if let v = currentDaySummary?.bodyFatPct { return v }
        return latestBiometricsIndex.bodyFatPct
    }
    var latestLeanMassKg: Double? {
        if let v = currentDaySummary?.leanMassKg { return v }
        return latestBiometricsIndex.leanMassKg
    }
    var latestBloodPressure: (sys: Int, dia: Int)? {
        if let s = currentDaySummary?.systolicBp, let d = currentDaySummary?.diastolicBp { return (s, d) }
        return latestBiometricsIndex.bloodPressure
    }
    var cgmMgDl: Int? { currentDaySummary?.glucoseMgDl }
    var workoutsToday: [EffortEventItem] { currentDaySummary?.workouts ?? [] }
    var mealsToday: [NutritionMealItem] { mealsByDate[selectedDateIso] ?? [] }
    var totalProteinToday: Int {
        mealsToday.reduce(0) { $0 + $1.proteinG } + Int(manualNutrientAmount(for: "Proteína").rounded())
    }
    var totalCarbsToday: Int {
        mealsToday.reduce(0) { $0 + $1.carbsG } + Int(manualNutrientAmount(for: "Carbohidratos").rounded())
    }
    var totalFatToday: Int {
        mealsToday.reduce(0) { $0 + $1.fatG } + Int(manualNutrientAmount(for: "Grasas").rounded())
    }
    var totalCaloriesToday: Int {
        let mealKcal = mealsToday.reduce(0) { $0 + $1.kcal }
        let extraMacroKcal = manualNutrientAmount(for: "Proteína") * 4.0
            + manualNutrientAmount(for: "Carbohidratos") * 4.0
            + manualNutrientAmount(for: "Grasas") * 9.0
        return mealKcal + Int(extraMacroKcal.rounded())
    }
    var totalHydrationTodayMl: Double {
        manualNutrientAmount(for: "Hidratación")
    }
    var totalCaffeineTodayMg: Double {
        let iso = selectedDateIso
        let mealsCaff = mealsToday.compactMap(\.caffeineMg).reduce(0, +)
        let manualNut = manualNutrientAmount(for: "Cafeína")
        let journalMg = journalQuantitiesByDate[iso]?["caffeine"] ?? (journalCheckinsByDate[iso]?["caffeine"] == .yes ? 95.0 : 0.0)
        let journalExtra = mealsCaff > 0 ? max(journalMg - mealsCaff, 0.0) : journalMg
        return mealsCaff + manualNut + journalExtra
    }
    var totalAlcoholTodayDrinks: Double {
        mealsToday.compactMap(\.alcoholDrinks).reduce(0, +) + manualNutrientAmount(for: "Alcohol")
    }
    var totalCalciumTodayMg: Double {
        mealsToday.compactMap(\.calciumMg).reduce(0, +) + manualNutrientAmount(for: "Calcio")
    }
    var foodQualityScore: Int? {
        nutritionScore(for: selectedDateIso)
    }

    /// Dynamic Strain-Based Carb Cycling snapshot (High Strain >= 14 -> +Carbs & Electrolytes; Rest < 7 -> mild carb trim while protecting protein).
    var dynamicStrainNutritionSnapshot: DynamicStrainNutritionSnapshot {
        let s21 = dataAvailability.hasStrainData ? strain21 : 0.0
        let manualBlocking = hasCustomNutritionGoalOverrides
        guard dynamicStrainNutritionEnabled else {
            return DynamicStrainNutritionSnapshot(
                isEnabled: false,
                isManualOverrideBlocking: manualBlocking,
                phaseTitle: "Desactivado",
                phaseIcon: "slider.horizontal.3",
                strain21: s21,
                kcalDelta: 0,
                carbsDeltaG: 0,
                proteinDeltaG: 0,
                extraHydrationMl: 0,
                electrolyteNote: nil,
                summaryText: "Metas estáticas según tu modo \(globalGoalMode.rawValue).",
                isHighLoad: false,
                isRestDay: false
            )
        }
        guard dataAvailability.hasStrainData else {
            return DynamicStrainNutritionSnapshot(
                isEnabled: true,
                isManualOverrideBlocking: manualBlocking,
                phaseTitle: "Esperando Strain",
                phaseIcon: "flame",
                strain21: 0,
                kcalDelta: 0,
                carbsDeltaG: 0,
                proteinDeltaG: 0,
                extraHydrationMl: 0,
                electrolyteNote: nil,
                summaryText: "Cuando registres actividad hoy, tus carbohidratos e hidratación se ajustarán automáticamente.",
                isHighLoad: false,
                isRestDay: false
            )
        }

        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile)
        let baseKcal = Double(norms.maintenanceCaloriesKcal) * globalGoalMode.kcalMultiplier
        let w = latestBodyWeightKg ?? userProfile.weightKg
        let baseProt = w * globalGoalMode.proteinGramsPerKg

        if s21 >= 14.0 {
            // High Strain day: +12% to +18% kcal focused on glycogen carbs + electrolytes
            let intensityFrac = min(max((s21 - 14.0) / 7.0, 0.0), 1.0)
            let kcalAdd = Int((baseKcal * (0.12 + 0.06 * intensityFrac)).rounded())
            let protAdd = min(Int((baseProt * 0.05).rounded()), 12)
            let carbsAdd = max((kcalAdd - protAdd * 4) / 4, 45)
            let extraWater = s21 >= 17.0 ? 750 : 500
            return DynamicStrainNutritionSnapshot(
                isEnabled: true,
                isManualOverrideBlocking: manualBlocking,
                phaseTitle: "Día de Carga Alta",
                phaseIcon: "flame.fill",
                strain21: s21,
                kcalDelta: kcalAdd,
                carbsDeltaG: carbsAdd,
                proteinDeltaG: protAdd,
                extraHydrationMl: extraWater,
                electrolyteNote: "Añade +\(extraWater) ml con sodio y potasio para reponer glucógeno y sales.",
                summaryText: String(format: "Strain %.1f/21: +%d kcal (+%d g carbos) y +%d ml con electrolitos.", locale: Locale(identifier: "es_ES"), s21, kcalAdd, carbsAdd, extraWater),
                isHighLoad: true,
                isRestDay: false
            )
        } else if s21 < 7.0 {
            // Rest / Low Strain day: -7% mild carb trim while protecting/slightly boosting protein
            let kcalCut = -Int((baseKcal * 0.07).rounded())
            let protBoost = min(Int((baseProt * 0.05).rounded()), 10)
            let carbsCut = min((kcalCut - protBoost * 4) / 4, -20)
            return DynamicStrainNutritionSnapshot(
                isEnabled: true,
                isManualOverrideBlocking: manualBlocking,
                phaseTitle: "Día de Descanso",
                phaseIcon: "leaf.fill",
                strain21: s21,
                kcalDelta: kcalCut,
                carbsDeltaG: carbsCut,
                proteinDeltaG: protBoost,
                extraHydrationMl: 0,
                electrolyteNote: nil,
                summaryText: String(format: "Strain %.1f/21: %d kcal (%d g carbos) con proteína protegida (+%d g) y foco en fibra.", locale: Locale(identifier: "es_ES"), s21, kcalCut, carbsCut, protBoost),
                isHighLoad: false,
                isRestDay: true
            )
        } else {
            return DynamicStrainNutritionSnapshot(
                isEnabled: true,
                isManualOverrideBlocking: manualBlocking,
                phaseTitle: "Carga Moderada",
                phaseIcon: "equal.circle.fill",
                strain21: s21,
                kcalDelta: 0,
                carbsDeltaG: 0,
                proteinDeltaG: 0,
                extraHydrationMl: s21 >= 11.0 ? 250 : 0,
                electrolyteNote: s21 >= 11.0 ? "Añade +250 ml extra de agua por tu actividad moderada." : nil,
                summaryText: String(format: "Strain %.1f/21: equilibrio base del modo %@.", locale: Locale(identifier: "es_ES"), s21, globalGoalMode.rawValue),
                isHighLoad: false,
                isRestDay: false
            )
        }
    }

    var empiricalAdaptiveTdee: EmpiricalTdeeResult? {
        ensureDerivedCacheFresh(observing: [.biometrics, .nutrition])
        if let hit = cachedEmpiricalAdaptiveTdee { return hit }
        let todayIso = AppFormatters.isoDayString(from: Date())
        let completedRecent14 = activeHistory.keys
            .filter { $0 < todayIso }
            .sorted()
            .suffix(14)
            .compactMap { activeHistory[$0] }
        let hkMaint = WhoopPhysiologyEngine.computeCalibratedMaintenanceKcal(
            profile: userProfile,
            recentHistory: completedRecent14
        ).maintenanceKcal
        var intakeByDate: [String: Int] = [:]
        intakeByDate.reserveCapacity(mealsByDate.count)
        for (iso, meals) in mealsByDate where !meals.isEmpty {
            intakeByDate[iso] = meals.reduce(0) { $0 + $1.kcal }
        }
        let res = WhoopPhysiologyEngine.computeEmpiricalAdaptiveTdee(
            profile: userProfile,
            history: activeHistory,
            intakeKcalByDate: intakeByDate,
            anchorDate: selectedDate,
            healthKitMaintenanceKcal: hkMaint
        )
        cachedEmpiricalAdaptiveTdee = .some(res)
        return res
    }

    var calibratedMetabolicSnapshot: (bmrKcal: Int, maintenanceKcal: Int, usedRealBasal: Bool) {
        ensureDerivedCacheFresh(observing: [.biometrics, .nutrition])
        if let hit = cachedCalibratedMetabolic { return hit }
        let todayIso = AppFormatters.isoDayString(from: Date())
        let completedRecent14 = activeHistory.keys
            .filter { $0 < todayIso }
            .sorted()
            .suffix(14)
            .compactMap { activeHistory[$0] }
        let base = WhoopPhysiologyEngine.computeCalibratedMaintenanceKcal(
            profile: userProfile,
            recentHistory: completedRecent14
        )
        let res: (bmrKcal: Int, maintenanceKcal: Int, usedRealBasal: Bool)
        if let emp = empiricalAdaptiveTdee {
            res = (bmrKcal: base.bmrKcal, maintenanceKcal: emp.blendedMaintenanceKcal, usedRealBasal: base.usedRealBasal)
        } else {
            res = base
        }
        cachedCalibratedMetabolic = res
        return res
    }

    var effectiveNutritionGoals: (kcal: Int, fatG: Int, carbsG: Int, proteinG: Int) {
        ensureDerivedCacheFresh(observing: [.biometrics, .nutrition])
        if let hit = cachedEffectiveNutritionGoals { return hit }
        let met = calibratedMetabolicSnapshot
        let w = latestBodyWeightKg ?? userProfile.weightKg
        let dyn = dynamicStrainNutritionSnapshot
        let applyDyn = dyn.isEnabled && !hasCustomNutritionGoalOverrides
        let baseMaint = Double(met.maintenanceKcal)
        let modeKcal = max(Int((baseMaint * globalGoalMode.kcalMultiplier).rounded()) + (applyDyn ? dyn.kcalDelta : 0), 1200)
        let modeProt = max(Int((w * globalGoalMode.proteinGramsPerKg).rounded()) + (applyDyn ? dyn.proteinDeltaG : 0), 60)
        let modeFat = max(Int((baseMaint * globalGoalMode.kcalMultiplier * 0.27 / 9.0).rounded()), 45)
        let modeCarbs = max((modeKcal - modeProt * 4 - modeFat * 9) / 4, 70)
        let res = (
            kcal: customNutritionGoals.caloriesKcal ?? modeKcal,
            fatG: customNutritionGoals.fatG ?? modeFat,
            carbsG: customNutritionGoals.carbsG ?? modeCarbs,
            proteinG: customNutritionGoals.proteinG ?? modeProt
        )
        cachedEffectiveNutritionGoals = res
        return res
    }

    /// Dynamic daily hydration goal combining personalized baseline + high-Strain losses + Open-Meteo heat/UV load!
    var effectiveHydrationGoalMl: Double {
        let norms = personalizedNorms
        let baseMl = max(norms.hydrationGoalLiters * 1000.0, 1800.0)
        let strainExtra = Double(dynamicStrainNutritionSnapshot.extraHydrationMl)
        let weatherExtra = (dayOffset == 0) ? Double(weatherSnapshot?.extraHydrationMl ?? 0) : 0.0
        return baseMl + strainExtra + weatherExtra
    }

    func setDynamicStrainNutrition(enabled: Bool) {
        dynamicStrainNutritionEnabled = enabled
        invalidateSectionCoachingCache(sections: [.hoy, .energia, .diario])
        dataRevision += 1
        persistState()
    }

    func setCoachPersonality(tone: CoachPersonalityTone, detail: CoachDetailLevel) {
        coachPersonalityTone = tone
        coachDetailLevel = detail
        invalidateSectionCoachingCache(sections: CoachingSection.allCases)
        dataRevision += 1
        persistState()
    }

    func archiveAiInsight(
        section: CoachingSection,
        emoji: String,
        headline: String,
        body: String,
        customSectionRaw: String? = nil,
        customSectionTitle: String? = nil
    ) {
        let cleanHeadline = headline.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHeadline.isEmpty, !cleanBody.isEmpty, !cleanHeadline.hasPrefix("Sin lecturas") else { return }
        let secRaw = customSectionRaw ?? section.rawValue
        let secTitle = customSectionTitle ?? section.displayName
        if let first = archivedAiInsights.first,
           first.sectionRaw == secRaw,
           first.dateIso == selectedDateIso,
           first.headline == cleanHeadline {
            return
        }
        let entry = ArchivedAiInsight(
            id: UUID().uuidString,
            dateIso: selectedDateIso,
            sectionRaw: secRaw,
            sectionTitle: secTitle,
            emoji: emoji,
            headline: cleanHeadline,
            body: cleanBody,
            createdAtEpoch: Date().timeIntervalSince1970
        )
        archivedAiInsights.insert(entry, at: 0)
        if archivedAiInsights.count > 120 {
            archivedAiInsights = Array(archivedAiInsights.prefix(120))
        }
    }

    func deleteArchivedInsight(id: String) {
        archivedAiInsights.removeAll { $0.id == id }
        persistState()
    }

    func refreshWeatherContext(force: Bool = false, requestGPS: Bool = false) {
        guard !isRefreshingWeather else { return }
        if !force, let cur = weatherSnapshot, !cur.isStale { return }
        let city = weatherCityName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !city.isEmpty || requestGPS else { return }
        isRefreshingWeather = true
        Task { [weak self] in
            let snap = await WeatherContextService.shared.fetchWeatherForCityOrLocation(
                preferredCity: city.isEmpty ? nil : city,
                requestGPSIfNeeded: requestGPS
            )
            await MainActor.run {
                guard let self else { return }
                self.isRefreshingWeather = false
                if let snap {
                    self.weatherSnapshot = snap
                    if self.weatherCityName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.weatherCityName = snap.cityName
                    }
                    self.dataRevision += 1
                    self.persistState()
                }
            }
        }
    }

    func updateWeatherCity(_ city: String) {
        let cleaned = city.trimmingCharacters(in: .whitespacesAndNewlines)
        weatherCityName = cleaned
        if cleaned.isEmpty {
            weatherSnapshot = nil
            dataRevision += 1
            persistState()
        } else {
            persistState()
            refreshWeatherContext(force: true, requestGPS: false)
        }
    }

    func launchStrengthRoutineById(_ routineId: String) {
        if let found = workoutRoutines.first(where: { $0.id == routineId }) {
            pendingLaunchRoutine = found
        }
    }

    var hasCustomNutritionGoalOverrides: Bool {
        customNutritionGoals.caloriesKcal != nil ||
        customNutritionGoals.fatG != nil ||
        customNutritionGoals.carbsG != nil ||
        customNutritionGoals.proteinG != nil
    }

    func clearCustomNutritionGoals() {
        customNutritionGoals = CustomNutritionGoals()
        dataRevision += 1
        persistState()
    }

    var savedFoodsCounts: (favorites: Int, recipes: Int, meals: Int) {
        let favs = savedFoodsLibrary.filter { $0.kind == .favorite }.count
        let recs = savedFoodsLibrary.filter { $0.kind == .recipe }.count
        let mls = savedFoodsLibrary.filter { $0.kind == .meal }.count
        return (favs, recs, mls)
    }

    static func isZeroCalorieCaffeineOnlyDrink(_ m: NutritionMealItem) -> Bool {
        m.kcal == 0 && m.proteinG == 0 && m.carbsG == 0 && m.fatG == 0 && (m.caffeineMg ?? 0) > 0
    }

    func nutritionScore(for dateIso: String) -> Int? {
        let meals = (mealsByDate[dateIso] ?? []).filter { !Self.isZeroCalorieCaffeineOnlyDrink($0) }
        guard !meals.isEmpty else { return nil }
        let totalKcal = max(meals.reduce(0) { $0 + max($1.kcal, 50) }, 1)
        let weighted = meals.reduce(0.0) { acc, m in
            acc + Double(m.qualityScore) * Double(max(m.kcal, 50))
        }
        return min(max(Int((weighted / Double(totalKcal)).rounded()), 1), 100)
    }

    func nutritionScoreStatus(for score: Int?) -> (label: String, color: Color) {
        guard let s = score else { return ("sin datos", BevelColors.textMuted) }
        if s >= 80 { return ("excelente", BevelColors.greenPrimary) }
        if s >= 60 { return ("bueno", Color(hex: 0x60A5FA)) }
        if s >= 40 { return ("aceptable", Color(hex: 0x8BA0FF)) }
        return ("mejorable", BevelColors.amberStart)
    }

    func nutritionDayTotals(for dateIso: String) -> (kcal: Int, fatG: Double, carbsG: Double, proteinG: Double, score: Int?, mealCount: Int) {
        let meals = mealsByDate[dateIso] ?? []
        let foodMeals = meals.filter { !Self.isZeroCalorieCaffeineOnlyDrink($0) }
        let extraP = manualNutrientAmount(for: "Proteína", dateIso: dateIso)
        let extraC = manualNutrientAmount(for: "Carbohidratos", dateIso: dateIso)
        let extraF = manualNutrientAmount(for: "Grasas", dateIso: dateIso)
        let p = Double(meals.reduce(0) { $0 + $1.proteinG }) + extraP
        let c = Double(meals.reduce(0) { $0 + $1.carbsG }) + extraC
        let f = Double(meals.reduce(0) { $0 + $1.fatG }) + extraF
        let mealKcal = meals.reduce(0) { $0 + $1.kcal }
        let kcal = mealKcal + Int((extraP * 4.0 + extraC * 4.0 + extraF * 9.0).rounded())
        return (kcal, f, c, p, nutritionScore(for: dateIso), foodMeals.count)
    }

    func burnedCalories(for dateIso: String) -> Int {
        let bmr = calibratedMetabolicSnapshot.bmrKcal
        let todayIso = isoFormatter.string(from: Date())
        let effectiveBmr: Int = {
            if dateIso == todayIso {
                let comps = Calendar.current.dateComponents([.hour, .minute], from: Date())
                let elapsedMin = Double((comps.hour ?? 12) * 60 + (comps.minute ?? 0))
                let frac = min(max(elapsedMin / 1440.0, 0.08), 1.0)
                let expectedSoFar = Int((Double(bmr) * frac).rounded())
                if let basal = activeHistory[dateIso]?.basalKcal, basal > 100 {
                    // Protect against delayed HealthKit basal writes while honoring true Apple Watch basal readings
                    return max(basal, Int((Double(expectedSoFar) * 0.85).rounded()))
                }
                return expectedSoFar
            }
            // Completed past day: guard against watch-off partial basal readings (< 70% of calibrated BMR)
            if let basal = activeHistory[dateIso]?.basalKcal,
               Double(basal) >= Double(bmr) * 0.70,
               Double(basal) <= Double(bmr) * 1.45 {
                return basal
            }
            return bmr
        }()
        guard let d = activeHistory[dateIso] else { return effectiveBmr }
        if let active = d.activeKcal, active > 0 {
            return effectiveBmr + active
        }
        let wkKcal = d.workouts.reduce(0) { $0 + $1.kcal }
        return effectiveBmr + wkKcal
    }

    func netEnergyKcal(for dateIso: String) -> (net: Int, consumed: Int, burned: Int) {
        let consumed = nutritionDayTotals(for: dateIso).kcal
        let burned = burnedCalories(for: dateIso)
        return (consumed - burned, consumed, burned)
    }

    func dailyFoodQualityFactors(for dateIso: String) -> NutritionQualityFactors {
        let meals = mealsByDate[dateIso] ?? []
        var total = NutritionQualityFactors()
        for meal in meals {
            let f = meal.qualityFactors ?? GeminiCoachService.inferQualityFactors(
                title: meal.title,
                qualityScore: meal.qualityScore,
                alcoholDrinks: meal.alcoholDrinks ?? 0
            )
            total = total + f
        }
        let manualAlc = manualNutrientAmount(for: "Alcohol", dateIso: dateIso)
        if manualAlc > 0 {
            total.alcohol -= manualAlc * 4.0
        }
        return total
    }

    func updateNutritionGoals(_ goals: CustomNutritionGoals) {
        customNutritionGoals = goals
        dataRevision += 1
        persistState()
    }

    func saveFoodToLibrary(_ item: SavedFoodLibraryItem) {
        if let idx = savedFoodsLibrary.firstIndex(where: { $0.id == item.id }) {
            savedFoodsLibrary[idx] = item
        } else {
            savedFoodsLibrary.insert(item, at: 0)
        }
        persistState()
    }

    func removeFoodFromLibrary(id: String) {
        savedFoodsLibrary.removeAll { $0.id == id }
        persistState()
    }

    func toggleMealFavorite(_ meal: NutritionMealItem) {
        var updated = meal
        updated.isFavorite.toggle()
        saveMeal(updated)
        if updated.isFavorite {
            let libItem = SavedFoodLibraryItem(
                id: "fav_\(updated.id)",
                kind: .favorite,
                emoji: updated.emoji ?? GeminiCoachService.inferEmoji(forTitle: updated.title),
                title: updated.title,
                kcal: updated.kcal,
                proteinG: updated.proteinG,
                carbsG: updated.carbsG,
                fatG: updated.fatG,
                qualityScore: updated.qualityScore,
                caffeineMg: updated.caffeineMg,
                alcoholDrinks: updated.alcoholDrinks,
                calciumMg: updated.calciumMg,
                qualityFactors: updated.qualityFactors
            )
            saveFoodToLibrary(libItem)
        } else {
            let normTitle = updated.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            savedFoodsLibrary.removeAll { item in
                item.id == "fav_\(updated.id)"
                    || (item.kind == .favorite
                        && item.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normTitle
                        && item.kcal == updated.kcal)
            }
            persistState()
        }
    }

    func logLibraryFoodToday(_ item: SavedFoodLibraryItem) {
        let meal = NutritionMealItem(
            id: UUID().uuidString,
            title: item.title,
            timeLabel: AppFormatters.hhmmString(from: Date()),
            kcal: item.kcal,
            proteinG: item.proteinG,
            carbsG: item.carbsG,
            fatG: item.fatG,
            qualityScore: item.qualityScore,
            caffeineMg: item.caffeineMg,
            alcoholDrinks: item.alcoholDrinks,
            calciumMg: item.calciumMg,
            emoji: item.emoji,
            qualityFactors: item.qualityFactors,
            isFavorite: item.kind == .favorite
        )
        saveMeal(meal)
    }

    var sleepDurationText: String {
        guard let d = currentDaySummary, d.hasRecordedSleep, let m = d.asleepMinutes, m > 0 else { return "--" }
        return "\(m / 60) h \(String(format: "%02d", m % 60)) min"
    }

    var sleepInBedText: String {
        guard let d = currentDaySummary, d.hasRecordedSleep, let m = d.inBedMinutes, m > 0 else { return "--" }
        return "\(m / 60) h \(String(format: "%02d", m % 60)) min"
    }

    var sleepWindowMinutes: ClosedRange<Int>? {
        guard let sess = currentDaySummary?.sleepSession else { return nil }
        let cal = Calendar.current
        let parseMin: (String) -> Int? = { txt in
            let parts = txt.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
            return h * 60 + m
        }
        let minuteFromEpoch: (Int64) -> Int = { ep in
            let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(ep)))
            return (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
        let sm = sess.startTimeLabel.flatMap(parseMin) ?? sess.startEpochSec.map(minuteFromEpoch)
        let em = sess.endTimeLabel.flatMap(parseMin) ?? sess.endEpochSec.map(minuteFromEpoch)
        guard let sm, let em else { return nil }
        let clampedStart = sm > em ? 0 : sm
        return clampedStart...max(em, clampedStart + 30)
    }

    static func parseHHMMMinutes(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }

    /// Resolves a workout's exact `[startEpoch...endEpoch]` span using `startEpochSec` or `timeRange` fallback.
    static func workoutSpanEpochs(for w: EffortEventItem, dayStartEpoch: Int64?) -> ClosedRange<Int64>? {
        let durSec = Int64(max(w.totalDurationSec ?? w.activeDurationSec ?? (w.durationMin * 60), 60))
        if let sEp = w.startEpochSec {
            return sEp...(sEp + durSec)
        }
        guard let dStart = dayStartEpoch else { return nil }
        let parts = w.timeRange.components(separatedBy: "-")
        if let firstPart = parts.first, let startMin = parseHHMMMinutes(firstPart) {
            let sEp = dStart + Int64(startMin * 60)
            if parts.count >= 2, let endMin = parseHHMMMinutes(parts[1]), endMin > startMin {
                return sEp...(dStart + Int64(endMin * 60))
            }
            return sEp...(sEp + durSec)
        }
        return nil
    }

    static func workoutMinuteRange(for w: EffortEventItem, calendar: Calendar = .current) -> ClosedRange<Int>? {
        let durMin = max(Int((Double(w.totalDurationSec ?? w.activeDurationSec ?? (w.durationMin * 60)) / 60.0).rounded()), 5)
        if let sEp = w.startEpochSec {
            let startDate = Date(timeIntervalSince1970: TimeInterval(sEp))
            let comps = calendar.dateComponents([.hour, .minute], from: startDate)
            let sm = min(max((comps.hour ?? 0) * 60 + (comps.minute ?? 0), 0), 1434)
            let em = min(max(sm + durMin, sm + 5), 1439)
            return sm...em
        }
        let parts = w.timeRange.components(separatedBy: "-")
        if let firstPart = parts.first, let smRaw = parseHHMMMinutes(firstPart) {
            let sm = min(max(smRaw, 0), 1434)
            if parts.count >= 2, let emRaw = parseHHMMMinutes(parts[1]), emRaw > sm {
                return sm...min(emRaw, 1439)
            }
            return sm...min(sm + durMin, 1439)
        }
        return nil
    }

    static func workoutSfSymbol(for w: EffortEventItem) -> String {
        let low = "\(w.title) \(w.categoryLabel)".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
        if low.contains("fuerza") || low.contains("pesa") || low.contains("gym") || low.contains("strength") { return "dumbbell.fill" }
        if low.contains("carrera") || low.contains("correr") || low.contains("run") || low.contains("trail") { return "figure.run" }
        if low.contains("bici") || low.contains("ciclismo") || low.contains("cycling") { return "figure.outdoor.cycle" }
        if low.contains("nataci") || low.contains("swim") { return "figure.pool.swim" }
        if low.contains("caminat") || low.contains("walk") || low.contains("sender") || low.contains("hik") { return "figure.walk" }
        if low.contains("hiit") || low.contains("interval") || low.contains("crossfit") { return "figure.highintensity.intervaltraining" }
        if low.contains("yoga") || low.contains("pilates") || low.contains("movilidad") { return "figure.mind.and.body" }
        if low.contains("padel") || low.contains("tenis") || low.contains("futbol") || low.contains("baloncesto") { return "sportscourt.fill" }
        return "figure.mixed.cardio"
    }

    /// Chronological workout overlays for the selected day with exact Energy Bank drain (-X%) & physiological workout stress!
    var workoutTimelineOverlaysToday: [TimelineWorkoutOverlay] {
        ensureDerivedCacheFresh(observing: .biometrics)
        if let hit = cachedWorkoutTimelineOverlays { return hit }
        guard let d = currentDaySummary, !d.workouts.isEmpty else {
            cachedWorkoutTimelineOverlays = []
            return []
        }
        let energyPts = energySamplesToday.sorted { $0.minuteOfDay < $1.minuteOfDay }
        let stressPts = stressSamplesToday.sorted { $0.minuteOfDay < $1.minuteOfDay }

        func energyAtMinute(_ targetMin: Int) -> Double? {
            guard !energyPts.isEmpty else { return nil }
            if let exact = energyPts.min(by: { abs($0.minuteOfDay - targetMin) < abs($1.minuteOfDay - targetMin) }),
               abs(exact.minuteOfDay - targetMin) <= 35 {
                return exact.value
            }
            return nil
        }

        let built = d.workouts.compactMap { w -> TimelineWorkoutOverlay? in
            guard let range = Self.workoutMinuteRange(for: w) else { return nil }

            // Measure actual Energy Bank drop strictly across this workout span [start..end]
            let energyDelta: Int? = {
                guard !energyPts.isEmpty else { return nil }
                let beforePt = energyPts.last(where: { $0.minuteOfDay <= range.lowerBound && $0.minuteOfDay >= range.lowerBound - 40 })
                    ?? energyPts.first(where: { $0.minuteOfDay >= range.lowerBound && $0.minuteOfDay <= range.upperBound })
                let afterPt = energyPts.last(where: { $0.minuteOfDay <= range.upperBound && $0.minuteOfDay >= range.lowerBound })
                    ?? energyAtMinute(range.upperBound).map { TimedBiometricPoint(minuteOfDay: range.upperBound, value: $0) }
                guard let sVal = beforePt?.value, let eVal = afterPt?.value else { return nil }
                let diff = Int((eVal - sVal).rounded())
                return diff < 0 ? diff : (w.strainPct > 0 ? -max(Int((Double(w.durationMin) * 0.14).rounded()), 1) : 0)
            }()

            // Measure actual physiological stress samples inside this workout span
            let wkStressVals = stressPts.filter { pt in
                pt.minuteOfDay >= range.lowerBound - 2 && pt.minuteOfDay <= range.upperBound + 2
            }.map(\.value)
            let avgStress: Int? = wkStressVals.isEmpty ? nil : Int((wkStressVals.reduce(0.0, +) / Double(wkStressVals.count)).rounded())
            let peakStress: Int? = wkStressVals.max().map { Int($0.rounded()) }

            return TimelineWorkoutOverlay(
                id: w.id,
                workout: w,
                title: w.title,
                timeRange: w.timeRange,
                sfSymbol: Self.workoutSfSymbol(for: w),
                rangeMinutes: range,
                durationMin: w.durationMin,
                strainPct: w.strainPct,
                energyDeltaPct: energyDelta,
                avgWorkoutStress: avgStress,
                peakWorkoutStress: peakStress
            )
        }
        .sorted { $0.rangeMinutes.lowerBound < $1.rangeMinutes.lowerBound }
        cachedWorkoutTimelineOverlays = built
        return built
    }

    /// Computes real average bedtime / wind-down / wake time from the user's last 30 days of actual sleep sessions (nil if no sleep data!).
    var realSleepScheduleLabels: (windDown: String, bedtime: String, wakeTime: String)? {
        ensureDerivedCacheFresh(observing: .biometrics)
        if let hit = cachedRealSleepScheduleLabels { return hit }
        let recent = trailingCalendarSummaries(days: 30)
        var bedMins: [Int] = []
        var wakeMins: [Int] = []
        let parseMin: (String) -> Int? = { txt in
            let parts = txt.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
            return h * 60 + m
        }
        for item in recent {
            guard let sess = item.summary?.sleepSession else { continue }
            if let s = sess.startTimeLabel.flatMap(parseMin) {
                // Shift early-morning bedtimes (00:00..08:00) past 24:00 for circular averaging around midnight
                bedMins.append(s < 480 ? s + 1440 : s)
            }
            if let e = sess.endTimeLabel.flatMap(parseMin) {
                wakeMins.append(e)
            }
        }
        guard !bedMins.isEmpty, !wakeMins.isEmpty else {
            cachedRealSleepScheduleLabels = .some(nil)
            return nil
        }
        let avgBedRaw = Int((Double(bedMins.reduce(0, +)) / Double(bedMins.count)).rounded())
        let avgBed = ((avgBedRaw % 1440) + 1440) % 1440
        let avgWind = (((avgBedRaw - 30) % 1440) + 1440) % 1440
        let avgWake = Int((Double(wakeMins.reduce(0, +)) / Double(wakeMins.count)).rounded()) % 1440

        let fmt: (Int) -> String = { String(format: "%d:%02d", $0 / 60, $0 % 60) }
        let res = (fmt(avgWind), fmt(avgBed), fmt(avgWake))
        cachedRealSleepScheduleLabels = .some(res)
        return res
    }

    var strainStatusText: String {
        guard dataAvailability.hasStrainData && strainPercent > 0 else { return "Sin esfuerzo" }
        let target = optimalEffortRange
        let frac = Double(strainPercent) / 100.0
        if frac > target.upperBound { return "Sobrecarga" }
        if strainPercent >= 75 { return "Alto" }
        if frac >= target.lowerBound { return "Óptimo" }
        if strainPercent < 15 { return "Ligero" }
        return "Moderado"
    }

    var recoveryStatusText: String {
        guard dataAvailability.hasRecoveryData else { return "Sin datos" }
        if recoveryPercent >= 67 { return "Óptima" }
        if recoveryPercent >= 34 { return "Moderada" }
        return "Baja"
    }

    var sleepStatusText: String {
        guard dataAvailability.hasSleepData else { return "Sin datos" }
        if sleepPercent >= 85 { return "Excelente" }
        if sleepPercent >= 70 { return "Normal" }
        return "Bajo"
    }

    var hasEverHadAnyRecordedData: Bool {
        !realHistory.isEmpty || hasImportedOrPairedRealData
    }

    /// Strictly causal personalized optimal Strain target for `dateIso` (combining exact continuous Recovery %,
    /// trailing 28-day personal Strain baseline, 3-day acute spike check, EWMA Cardio Load state, and sleep debt).
    func personalizedEffortTarget(for dateIso: String? = nil, includeCardioLoad: Bool = true) -> (
        range: ClosedRange<Double>,
        baselineStrainPct: Double?,
        sampleCount: Int,
        cardioState: TrainingLoadState?,
        sleepDebtMin: Int?,
        recBasis: Int
    ) {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness, .journal, .weather])
        let targetIso = dateIso ?? selectedDateIso
        let cacheKey = "\(targetIso)#\(includeCardioLoad ? 1 : 0)"
        if let hit = cachedEffortTargets[cacheKey] {
            return hit
        }
        let anchorDate = isoFormatter.date(from: targetIso) ?? selectedDate
        let cal = Calendar.current
        let anchorStart = cal.startOfDay(for: anchorDate)

        var prior28Strains: [Double] = []
        var recent3Strains: [Double] = []
        var recent7Rec: Int? = nil

        for back in 1...28 {
            guard let dt = cal.date(byAdding: .day, value: -back, to: anchorStart) else { continue }
            let iso = isoFormatter.string(from: dt)
            guard let day = activeHistory[iso] else { continue }
            if let st = day.strainPct, st > 0 {
                prior28Strains.append(Double(st))
                if back <= 3 { recent3Strains.append(Double(st)) }
            }
            if back <= 7, recent7Rec == nil, let r = validRecoveryPct(for: day) {
                recent7Rec = r
            }
        }

        let targetDay = activeHistory[targetIso]
        let recBasis: Int = validRecoveryPct(for: targetDay) ?? recent7Rec ?? 65
        let baseMean: Double? = prior28Strains.isEmpty ? nil : (prior28Strains.reduce(0, +) / Double(prior28Strains.count))
        let r3Mean: Double? = recent3Strains.isEmpty ? nil : (recent3Strains.reduce(0, +) / Double(recent3Strains.count))

        let cardioState: TrainingLoadState? = {
            guard includeCardioLoad else { return nil }
            let analysis = trainingLoadAnalysis(tab: .cardio, spanDays: 30, windowPageOffset: 0)
            guard analysis.hasAnyData else { return nil }
            if targetIso == selectedDateIso {
                return analysis.currentState == .calibrating ? nil : analysis.currentState
            }
            if let pt = analysis.points.first(where: { $0.dateIso == targetIso }) {
                return pt.state == .calibrating ? nil : pt.state
            }
            return nil
        }()

        let debtMin = targetDay?.sleepDebtMinutes
        let vitalAlert = healthMonitorAlert(for: targetIso)
        let baseRange = WhoopPhysiologyEngine.optimalTargetRange(
            for: recBasis,
            profile: userProfile,
            baselineStrainPct: baseMean,
            baselineSampleCount: prior28Strains.count,
            cardioLoadState: cardioState,
            sleepDebtMinutes: debtMin,
            recent3DayAvgStrainPct: r3Mean,
            unhealthyVitalsCount: vitalAlert.count
        )
        let deloadMult = autoDeloadModeActive ? 0.85 : 1.0
        let subjMismatchMult: Double = {
            let jMap = journalCheckinsByDate[targetIso] ?? [:]
            let hasSickOrInjury = jMap["fever"] == .yes || jMap["illness"] == .yes || jMap["injury"] == .yes
            let lowMood = (journalMoodByDate[targetIso] ?? 3) <= 2
            return (hasSickOrInjury || lowMood) ? 0.82 : 1.0
        }()
        let weatherCapMult: Double = {
            guard targetIso == isoFormatter.string(from: Date()),
                  let w = weatherSnapshot, w.strainAdjustmentPct > 0 else { return 1.0 }
            return max(0.82, 1.0 - Double(w.strainAdjustmentPct) / 100.0)
        }()
        let modeDelta = globalGoalMode.strainAdjustmentDelta
        let combinedMult = deloadMult * subjMismatchMult * weatherCapMult
        let adjLow = min(max((baseRange.lowerBound + modeDelta * 0.6) * combinedMult, 0.10), 0.78)
        let adjHigh = min(max((baseRange.upperBound + modeDelta) * combinedMult, adjLow + 0.12), 0.96)
        let range = adjLow...adjHigh
        let res = (range, baseMean, prior28Strains.count, cardioState, debtMin, recBasis)
        cachedEffortTargets[cacheKey] = res
        return res
    }

    /// WHOOP-style Health Monitor multi-vital alert (fires protective warning + automatic strain cap when 2+ overnight vitals deviate negatively).
    func healthMonitorAlert(for dateIso: String? = nil) -> HealthMonitorPhysiologicalAlert {
        ensureDerivedCacheFresh(observing: [.biometrics, .journal])
        let iso = dateIso ?? selectedDateIso
        if let hit = cachedHealthMonitorAlerts[iso] {
            return hit
        }
        guard let d = activeHistory[iso] else {
            let empty = HealthMonitorPhysiologicalAlert(flaggedVitals: [], count: 0, isCritical: false, strainReductionPct: 0, headline: "", advice: "")
            cachedHealthMonitorAlerts[iso] = empty
            return empty
        }
        var flagged: [String] = []
        let anchorDt = isoFormatter.date(from: iso) ?? selectedDate
        let cycleAtDate: CyclePhaseSnapshot? = {
            let cfg = cycleTrackingSettings
            guard cfg.isEnabled && userProfile.sex == .female else { return nil }
            return WhoopPhysiologyEngine.computeCyclePhase(settings: cfg, referenceDate: anchorDt)
        }()
        let lutealCalibrated = cycleAtDate?.isLutealCalibrationActive == true
        let lutealTempAllowance = lutealCalibrated ? 0.38 : 0.0

        if let hrv = d.hrvMs, hrv > 2.0 {
            let b = personalVitalNormalBand(for: .hrv, endingAtDateIso: iso)
            let ev = WhoopPhysiologyEngine.evaluateVital(value: hrv, bandLow: b.low, bandHigh: b.high, higherIsBetter: true, hasData: true)
            if ev.isBelowBand && (ev.severity == .borderlineWarning || ev.severity == .alertOutOfRange) {
                flagged.append("VFC baja")
            }
        }
        if let rhr = d.restingHrBpm, rhr > 25.0 {
            let b = personalVitalNormalBand(for: .restingHeartRate, endingAtDateIso: iso)
            let ev = WhoopPhysiologyEngine.evaluateVital(value: rhr, bandLow: b.low, bandHigh: b.high, lowerIsBetter: true, hasData: true)
            if ev.isAboveBand && (ev.severity == .borderlineWarning || ev.severity == .alertOutOfRange) {
                flagged.append("FCR elevada")
            }
        }
        if let rr = d.respRateRpm, rr > 5.0 {
            let b = personalVitalNormalBand(for: .respiratoryRate, endingAtDateIso: iso)
            let ev = WhoopPhysiologyEngine.evaluateVital(value: rr, bandLow: b.low, bandHigh: b.high, lowerIsBetter: true, hasData: true)
            if ev.isAboveBand && (ev.severity == .borderlineWarning || ev.severity == .alertOutOfRange) {
                flagged.append("FR elevada")
            }
        }
        if let spo2 = d.spo2Percent, spo2 > 60.0 {
            let b = personalVitalNormalBand(for: .oxygenSaturation, endingAtDateIso: iso)
            let ev = WhoopPhysiologyEngine.evaluateVital(value: spo2, bandLow: b.low, bandHigh: b.high, higherIsBetter: true, hasData: true)
            if ev.isBelowBand && (ev.severity == .borderlineWarning || ev.severity == .alertOutOfRange) {
                flagged.append("SpO₂ baja")
            }
        }
        if let tDelta = resolvedWristTempDeltaC(for: d) {
            let b = personalVitalNormalBand(for: .wristTemperature, endingAtDateIso: iso)
            let ev = WhoopPhysiologyEngine.evaluateVital(
                value: tDelta,
                bandLow: b.low,
                bandHigh: b.high + lutealTempAllowance,
                lowerIsBetter: true,
                hasData: true
            )
            // Only elevated wrist temp above baseline signals physiological stress/fever; cooler temp is healthy/normal.
            if ev.isAboveBand && (ev.severity == .borderlineWarning || ev.severity == .alertOutOfRange) {
                flagged.append("Temp. elevada")
            }
        }

        let cnt = flagged.count
        let isCrit = cnt >= 2
        let reduction = cnt >= 3 ? 20 : (cnt == 2 ? 14 : 0)
        let headline = cnt >= 3
            ? "Alerta fisiológica (\(cnt) constantes alteradas)"
            : (cnt == 2 ? "Señal de estrés fisiológico (2 constantes)" : "")
        let advice = isCrit
            ? "\(flagged.joined(separator: " · ")). Posible fatiga acumulada o inicio de resfriado: objetivo de esfuerzo reducido un \(reduction)% automáticamente."
            : ""
        let result = HealthMonitorPhysiologicalAlert(
            flaggedVitals: flagged,
            count: cnt,
            isCritical: isCrit,
            strainReductionPct: reduction,
            headline: headline,
            advice: advice
        )
        cachedHealthMonitorAlerts[iso] = result
        return result
    }

    func sleepConsistencyPercent(on endDate: Date) -> Int? {
        let winDays = max(hrvCalculationMethod.sleepConsistencyWindowDays + 2, 6)
        let isSelected = Calendar.current.isDate(endDate, inSameDayAs: selectedDate)
        let recent = isSelected
            ? trailingCalendarSummaries(days: winDays)
            : trailingCalendarSummaries(days: winDays, endingAt: endDate)
        let parseMin: (String) -> Int? = { txt in
            let parts = txt.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
            return h * 60 + m
        }
        let pairs: [(Int, Int)] = recent.compactMap { item in
            guard let sess = item.summary?.sleepSession,
                  let s = sess.startTimeLabel.flatMap(parseMin),
                  let e = sess.endTimeLabel.flatMap(parseMin) else { return nil }
            return (s, e)
        }
        return WhoopPhysiologyEngine.computeSleepConsistencyPercent(sessions: pairs, method: hrvCalculationMethod)
    }

    var sleepConsistencyPct: Int? {
        ensureDerivedCacheFresh(observing: .biometrics)
        if let hit = cachedSleepConsistency { return hit }
        let val = sleepConsistencyPercent(on: selectedDate)
        cachedSleepConsistency = .some(val)
        return val
    }

    var optimalEffortRange: ClosedRange<Double> {
        personalizedEffortTarget(for: selectedDateIso).range
    }

    var effortTargetRangeText: String {
        let r = optimalEffortRange
        return "\(Int((r.lowerBound * 100).rounded()))%–\(Int((r.upperBound * 100).rounded()))%"
    }

    /// Transparent 1-line physiological explanation of today's personalized Optimal Strain range.
    var effortTargetCalibrationCaption: String {
        let info = personalizedEffortTarget(for: selectedDateIso)
        let alert = healthMonitorAlert(for: selectedDateIso)
        let recLabel = dataAvailability.hasRecoveryData ? "Rec. \(info.recBasis)%" : "Sin sueño registrado (base \(info.recBasis)%)"
        var parts: [String] = [recLabel]
        parts.append("Modo \(globalGoalMode.rawValue)")
        if autoDeloadModeActive {
            parts.append("Descarga -15%")
        }
        if alert.isCritical {
            parts.append("protección -\(alert.strainReductionPct)% (\(alert.count) constantes)")
        }
        if dayOffset == 0, let w = weatherSnapshot, w.strainAdjustmentPct > 0 {
            parts.append("calor -\(w.strainAdjustmentPct)% (+\(w.estimatedHrDriftBpm) ppm)")
        }
        if let base = info.baselineStrainPct, info.sampleCount >= 3 {
            parts.append("media 28 d \(Int(base.rounded()))%")
        }
        if let st = info.cardioState {
            parts.append("carga \(st.rawValue.lowercased())")
        }
        if let debt = info.sleepDebtMin, debt > 30 {
            parts.append("deuda sueño \(debt) min")
        }
        return "Calibrado a ti · " + parts.joined(separator: " · ")
    }

    // MARK: - Global Goal Mode, Cycle Tracking, Auto-Deload, Morning Briefing & Strength Overload

    func setGlobalGoalMode(_ mode: GlobalGoalMode) {
        globalGoalMode = mode
        sleepGoalPct = mode.recommendedSleepMode.rawValue
        invalidateSectionCoachingCache(sections: CoachingSection.allCases)
        dataRevision += 1
        persistState()
        refreshSmartNotificationSchedules(promptPermission: false)
    }

    func toggleAutoDeloadMode(_ active: Bool? = nil) {
        autoDeloadModeActive = active ?? !autoDeloadModeActive
        invalidateSectionCoachingCache(sections: [.hoy, .esfuerzo, .fitness])
        dataRevision += 1
        persistState()
    }

    var currentCyclePhaseSnapshot: CyclePhaseSnapshot? {
        guard cycleTrackingSettings.isEnabled else { return nil }
        return WhoopPhysiologyEngine.computeCyclePhase(settings: cycleTrackingSettings, referenceDate: selectedDate)
    }

    func updateCycleTrackingSettings(_ settings: CycleTrackingSettings) {
        cycleTrackingSettings = settings
        dataRevision += 1
        persistState()
    }

    var overtrainingAssessment: OvertrainingDeloadAssessment {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness])
        if let hit = cachedOvertrainingAssessment { return hit }
        let recent = trailingCalendarSummaries(days: 10).compactMap(\.summary)
        let cardioAnalysis = trainingLoadAnalysis(tab: .cardio, spanDays: 30, windowPageOffset: 0)
        let chronic = max(cardioAnalysis.chronicLoad ?? Double(cardioAnalysis.optimalLow + cardioAnalysis.optimalHigh) / 2.0, 1.0)
        let acute = Double(cardioAnalysis.currentLoad)
        let acwr = cardioAnalysis.hasAnyData ? (acute / chronic) : 1.0
        let result = WhoopPhysiologyEngine.computeOvertrainingDeloadAssessment(
            recentDays: recent,
            acwr: acwr,
            deloadModeActive: autoDeloadModeActive
        )
        cachedOvertrainingAssessment = result
        return result
    }

    func exercisePerformanceSnapshot(for exerciseName: String) -> ExercisePerformanceSnapshot {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness])
        let normKey = exerciseName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let hit = cachedExercisePerfSnapshots[normKey] { return hit }
        let rec = dataAvailability.hasRecoveryData ? recoveryPercent : 70
        let computed = WhoopPhysiologyEngine.computeExercisePerformanceSnapshot(
            exerciseName: exerciseName,
            logs: strengthLogs,
            recoveryPct: rec,
            deloadActive: autoDeloadModeActive || overtrainingAssessment.riskLevel == 2
        )
        cachedExercisePerfSnapshots[normKey] = computed
        return computed
    }

    var morningBriefingSnapshot: MorningBriefingSnapshot {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness, .nutrition, .journal, .weather])
        if let hit = cachedMorningBriefing { return hit }
        let av = dataAvailability
        let name = userProfile.displayFirstName.isEmpty ? "Atleta" : userProfile.displayFirstName
        let recText = av.hasRecoveryData ? "Recuperación \(recoveryPercent)%" : "Sin lectura de recuperación"
        let need = tonightSleepNeedBreakdown
        let plan = computedSleepPlan
        let sleepText = av.hasSleepData
            ? "Dormiste \(sleepDurationText) (\(sleepPercent)%). Esta noche necesitas \(need.totalMin / 60)h \(String(format: "%02d", need.totalMin % 60))m (acuéstate a las \(plan.bedtimeLabel))."
            : "Objetivo de sueño para hoy: \(need.totalMin / 60)h \(String(format: "%02d", need.totalMin % 60))m (hora recomendada \(plan.bedtimeLabel))."
        let effortText = "Rango de esfuerzo óptimo hoy: \(effortTargetRangeText)\(autoDeloadModeActive ? " (Semana de Descarga −15%)" : "")."
        let goals = effectiveNutritionGoals
        let nutText = "Meta Modo \(globalGoalMode.rawValue): \(goals.kcal) kcal · \(goals.proteinG)g proteína · \(goals.carbsG)g carbos · \(goals.fatG)g grasas."
        let vAlert = healthMonitorAlert(for: selectedDateIso)
        let deload = overtrainingAssessment
        let result = MorningBriefingSnapshot(
            greetingTitle: "Briefing del día · \(name)",
            recoveryBadge: recText,
            sleepSummary: sleepText,
            effortPlanText: effortText,
            nutritionPlanText: nutText,
            vitalAlertText: vAlert.isCritical ? vAlert.headline + ": " + vAlert.flaggedVitals.joined(separator: ", ") : nil,
            deloadAlertText: deload.riskLevel >= 1 ? "\(deload.statusTitle) (ACWR \(String(format: "%.2f", locale: Locale(identifier: "es_ES"), deload.acwr)))" : nil,
            goalMode: globalGoalMode
        )
        cachedMorningBriefing = result
        return result
    }

    // MARK: - Hyper-Personalized Twin, Immunity Radar, Evening Check-In, Post-Workout Audit & Adaptive Periodization

    var personalSensitivityTwinSnapshot: PersonalSensitivityTwinSnapshot {
        ensureDerivedCacheFresh(observing: [.biometrics, .nutrition])
        if let hit = cachedPersonalSensitivityTwin { return hit }
        let plan = computedSleepPlan
        let result = WhoopPhysiologyEngine.computePersonalSensitivityTwin(
            history: activeHistory,
            mealsByDate: mealsByDate,
            profile: userProfile,
            bedtimeMinuteOfDay: plan.bedtimeHour * 60 + plan.bedtimeMinute
        )
        cachedPersonalSensitivityTwin = result
        return result
    }

    var proactiveImmunityRadarSnapshot: ProactiveImmunityRadarSnapshot {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness, .journal])
        if let hit = cachedProactiveImmunityRadar { return hit }
        let trailing60 = trailingCalendarSummaries(days: 60).compactMap(\.summary)
        let jMap = journalCheckinsByDate[selectedDateIso] ?? [:]
        let mood = journalMoodByDate[selectedDateIso]
        let note = journalNote(for: selectedDateIso)
        let lutealActive = WhoopPhysiologyEngine.computeCyclePhase(
            settings: cycleTrackingSettings,
            referenceDate: selectedDate
        )?.isLutealCalibrationActive == true
        let result = WhoopPhysiologyEngine.computeProactiveImmunityRadar(
            todaySummary: currentDaySummary,
            trailing60Summaries: trailing60,
            acwr: overtrainingAssessment.acwr,
            journalToday: jMap,
            moodToday: mood,
            noteToday: note,
            lutealPhaseActive: lutealActive
        )
        cachedProactiveImmunityRadar = result
        return result
    }

    // MARK: - Precision Diagnostics, Recovery Drivers, Dynamic LTHR & Dual-Sensor 48h Export (Phases 1–6)

    var todayConfidenceEvaluation: DayConfidenceEvaluation {
        ensureDerivedCacheFresh(observing: [.biometrics])
        if let hit = cachedTodayConfidence { return hit }
        let priorNights = activeHistory.values.filter { $0.dateIso < selectedDateIso && $0.hrvMs != nil }.count
        let day = currentDaySummary ?? RealBiometricDaySummary(dateIso: selectedDateIso)
        let result = WhoopPhysiologyEngine.evaluateDayConfidence(day: day, baselineNights: priorNights)
        cachedTodayConfidence = result
        return result
    }

    var todayRecoveryDriversBreakdown: RecoveryDriversBreakdown {
        ensureDerivedCacheFresh(observing: [.biometrics, .journal])
        if let hit = cachedRecoveryDrivers { return hit }
        guard let d = currentDaySummary, d.hasRecordedSleep else {
            let empty = RecoveryDriversBreakdown(drivers: [], parasympatheticSaturationDetected: false, parasympatheticNote: nil)
            cachedRecoveryDrivers = empty
            return empty
        }
        let priorDays = activeHistory.values.filter { $0.dateIso < selectedDateIso }.sorted { $0.dateIso < $1.dateIso }
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile)
        let activeMethod = hrvCalculationMethod
        let priorLnHrv = priorDays.compactMap { ($0.hrvMs ?? 0) > 2.0 ? log($0.hrvMs!) : nil }
        let priorRhr = priorDays.compactMap(\.restingHrBpm).filter { $0 > 25.0 }
        let priorResp = priorDays.compactMap(\.respRateRpm).filter { $0 > 5.0 }
        let lnHrvBase = WhoopPhysiologyEngine.computeRollingBaseline(
            priorValues: priorLnHrv,
            populationMean: log(max(norms.hrvExpectedMs * activeMethod.hrvPopulationScale, 15.0)),
            populationSigma: activeMethod.hrvPopulationSigma,
            floorSigma: activeMethod.hrvFloorSigma,
            windowDays: activeMethod.baselineWindowDays,
            useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
            ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
        )
        let rhrBase = WhoopPhysiologyEngine.computeRollingBaseline(
            priorValues: priorRhr,
            populationMean: norms.restingHrExpected,
            populationSigma: WhoopPhysiologyEngine.baselinePopulationRhrSigma,
            floorSigma: WhoopPhysiologyEngine.baselineFloorRhrSigma,
            windowDays: activeMethod.baselineWindowDays,
            useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
            ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
        )
        let respBase = WhoopPhysiologyEngine.computeRollingBaseline(
            priorValues: priorResp,
            populationMean: (norms.respLowRpm + norms.respHighRpm) / 2.0,
            populationSigma: WhoopPhysiologyEngine.baselinePopulationRespSigma,
            floorSigma: WhoopPhysiologyEngine.baselineFloorRespSigma,
            windowDays: activeMethod.baselineWindowDays,
            useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
            ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
        )
        let lutealActive = WhoopPhysiologyEngine.computeCyclePhase(
            settings: cycleTrackingSettings,
            referenceDate: selectedDate
        )?.isLutealCalibrationActive == true
        let sleepMetric = (activeMethod == .whoop) ? (d.sleepPerformancePct ?? d.sleepPct) : d.sleepPct
        let result = WhoopPhysiologyEngine.computeRecoveryDrivers(
            hrvMs: d.hrvMs,
            rhrBpm: d.restingHrBpm,
            respRpm: d.respRateRpm,
            spo2Pct: d.spo2Percent,
            wristTempDeltaC: d.wristTempDeltaC,
            lnHrvBaseline: lnHrvBase,
            rhrBaseline: rhrBase,
            respBaseline: respBase,
            profile: userProfile,
            sleepPct: sleepMetric,
            method: activeMethod,
            lutealPhaseActive: lutealActive
        )
        cachedRecoveryDrivers = result
        return result
    }

    var dynamicLthrEstimate: LactateThresholdEstimate {
        ensureDerivedCacheFresh(observing: [.biometrics])
        if let hit = cachedDynamicLthr { return hit }
        let hist = activeHistory.values.sorted { $0.dateIso < $1.dateIso }
        let peak = WhoopPhysiologyEngine.computeObservedPeakHrBpm(history: hist, profile: userProfile)
        let result = WhoopPhysiologyEngine.estimateDynamicLthr(history: hist, profile: userProfile, observedPeakHrBpm: peak)
        cachedDynamicLthr = result
        return result
    }

    var runningBiomechanicsSnapshot: NeuromuscularFatigueSnapshot? {
        ensureDerivedCacheFresh(observing: [.biometrics])
        if let hit = cachedRunningBiomechanics { return hit }
        let recentWks = trailingCalendarSummaries(days: 28)
            .compactMap { $0.summary }
            .flatMap(\.workouts)
        let result = WhoopPhysiologyEngine.evaluateRunningBiomechanics(recentWorkouts: recentWks)
        cachedRunningBiomechanics = .some(result)
        return result
    }

    /// Exports an anonymized 48-hour dual-sensor diagnostic JSON report (Watch vs WHOOP concordance, R-R coverage,
    /// over-count rejections, RTC drift, skin-temp/RHR cross-calibration & zone totals) for real-hardware tuning.
    func exportDualSensorDiagnosticsJson() -> String {
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: selectedDate)
        let last2Isos: [String] = [1, 0].compactMap { back in
            cal.date(byAdding: .day, value: -back, to: anchor).map { isoFormatter.string(from: $0) }
        }
        let tempCal = WhoopPhysiologyEngine.calibrateWhoop4TempAgainstWatch(history: realHistory, cache: whoopSensorCacheByDate)
        let rhrCal = WhoopPhysiologyEngine.calibrateWhoopRhrBiasAgainstWatch(history: realHistory, cache: whoopSensorCacheByDate)
        let daysPayload: [[String: Any]] = last2Isos.map { iso in
            let d = realHistory[iso]
            let c = whoopSensorCacheByDate[iso]
            let bins = c?.sortedBins ?? []
            let overCountRejectedBins = bins.filter { $0.rrOverCountRejected == true }.count
            var row: [String: Any] = [
                "fecha": iso,
                "whoop_bins_5m": bins.count,
                "whoop_latidos_rr": c?.totalRrBeats ?? 0,
                "whoop_bins_sobreconteo_rechazados": overCountRejectedBins
            ]
            if let fl = d?.dualSensorFusionLabel { row["origen_fusion"] = fl }
            if let conc = d?.dualSensorConcordanceLabel { row["concordancia"] = conc }
            if let cov = d?.whoopNightCoveragePct { row["cobertura_nocturna_whoop_pct"] = cov }
            if let r = d?.restingHrBpm { row["fcr_final_ppm"] = r }
            if let wr = d?.watchBaselineRhrBpm { row["fcr_watch_ppm"] = wr }
            if let h = d?.hrvMs { row["vfc_final_ms"] = h }
            if let wh = d?.watchBaselineHrvMs { row["vfc_watch_ms"] = wh }
            if let lock = d?.morningLock {
                row["morning_lock_definitivo"] = lock.isFinal
                row["morning_lock_bins_rr"] = lock.whoopOvernightRrBins
                row["morning_lock_modo"] = lock.fusionModeAtLock
            }
            if let events = d?.hrvAuditEvents, !events.isEmpty {
                row["vfc_auditoria_eventos"] = events.map { ev -> [String: Any] in
                    var m: [String: Any] = [
                        "hora": AppFormatters.hhmmString(from: Date(timeIntervalSince1970: ev.timestampEpoch)),
                        "vfc_nueva_ms": ev.newHrvMs,
                        "origen": ev.sourceLabel,
                        "motivo": ev.reason
                    ]
                    if let prev = ev.previousHrvMs { m["vfc_anterior_ms"] = prev }
                    return m
                }
            }
            if let lfhf = d?.overnightLfHfRatio { row["lf_hf_nocturno"] = lfhf }
            if let si = d?.baevskySiMean { row["baevsky_si_diurno"] = si }
            if let p10 = d?.daytimeHrP10Bpm { row["fc_diurna_p10_ppm"] = p10 }
            if let slope = d?.sleepSession?.recoverySlopeBpmPerHour { row["pendiente_recuperacion_ppm_h"] = slope }
            if let zones = d?.hrZoneMinutes { row["zonas_fc_z1_z5_min"] = zones }
            if let wr = watchRawByDate[iso] {
                if let pLbl = wr.primaryWearableSourceLabel { row["wearable_healthkit"] = pLbl }
                if let mLbl = wr.hrvMethodLabel { row["vfc_metodo"] = mLbl }
                row["vfc_diurna_muestras"] = wr.daytimeHrvSamples.count
                row["vfc_ble_directo_nocturna_muestras"] = wr.helioDirectNightHrv5m.count
                row["fc_intradia_5m_muestras"] = wr.intradayHr5m.count
            }
            return row
        }
        var helioDiag: [String: Any] = [
            "conectada": helioConnected,
            "estado": helioTelemetry.connectionState.rawValue,
            "dispositivo": helioTelemetry.deviceName,
            "paquetes_fc_recibidos": helioTelemetry.packetsReceived,
            "paquetes_rr_recibidos": helioTelemetry.rrPacketsReceived,
            "ble_emite_rr": helioTelemetry.rrPacketsReceived > 0,
            "notificando_0x180d": helioTelemetry.isHrNotifying,
            "falta_0x180d": helioTelemetry.hrServiceMissing,
            "soporta_0x1802": helioTelemetry.supportsDirectBleAlert,
            "tiene_auth_key": helioTelemetry.hasAuthKey,
            "canal_cifrado_autenticado": helioTelemetry.isChannelAuthenticated,
            "sincronizando_historico_directo": helioTelemetry.isSyncingDirectHistory,
            "contacto_perdido": helioTelemetry.skinContactLost,
            "alarma_inteligente_activa": notificationSettings.helioSmartAlarmEnabled
        ]
        if let hb = helioBatteryPct { helioDiag["bateria_pct"] = hb }
        if let hm = helioTelemetry.modelNumber { helioDiag["modelo"] = hm }
        if let hf = helioTelemetry.firmwareRevision { helioDiag["firmware"] = hf }
        if let sn = helioTelemetry.serialNumber { helioDiag["numero_serie"] = sn }
        if !helioTelemetry.nativeAlarms.isEmpty {
            helioDiag["alarmas_nativas_firmware"] = helioTelemetry.nativeAlarms.count
        }
        if let hrPush = helioTelemetry.nativeHealthSettings.hrPushEnabled {
            helioDiag["empuje_fc_nativo"] = hrPush
        }
        if let ready = helioTelemetry.latestStrapReadiness?.score {
            helioDiag["readiness_nativo_helio"] = ready
        }
        if let pai = helioTelemetry.latestPaiRecord?.totalPai {
            helioDiag["pai_nativo_helio"] = (pai * 10.0).rounded() / 10.0
        }
        if let lastHk = latestHelioHealthKitSyncDate { helioDiag["ultima_sync_zepp_utc"] = AppFormatters.iso8601UTCString(from: lastHk) }

        var report: [String: Any] = [
            "generado_utc": AppFormatters.iso8601UTCString(from: Date()),
            "modo_fusion": dualSensorFusionMode.rawValue,
            "modelo_whoop": preferredWhoopModel.rawValue,
            "whoop_conectada": whoopConnected,
            "deriva_reloj_whoop_seg": whoopClockDriftSeconds ?? 0,
            "dias_cache_whoop": whoopSensorCacheByDate.count,
            "amazfit_helio_strap": helioDiag,
            "lthr_estimado_ppm": dynamicLthrEstimate.lthrBpm,
            "confianza_hoy": todayConfidenceEvaluation.tier.rawValue,
            "dias_48h": daysPayload
        ]
        if let tc = tempCal {
            report["calibracion_temp_watch_whoop"] = [
                "anchor_raw": tc.anchorRaw,
                "slope_c_por_raw": tc.slopeCPerRaw,
                "noches_emparejadas": tc.pairedNights
            ] as [String: Any]
        }
        if let rc = rhrCal {
            report["calibracion_fcr_watch_whoop"] = [
                "offset_ppm": rc.offsetBpm,
                "noches_emparejadas": rc.pairedNights
            ] as [String: Any]
        }
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]),
           let json = String(data: data, encoding: .utf8) {
            return json
        }
        return "{}"
    }

    func applyImmunityProtectiveProtocol() {
        autoDeloadModeActive = true
        sleepGoalPct = 100
        let extraMl = Double(max(proactiveImmunityRadarSnapshot.extraHydrationMl, 400))
        addNutrientAmount(key: "hidratacion", amount: extraMl, dateIso: selectedDateIso)
        invalidateSectionCoachingCache(sections: [.hoy, .esfuerzo, .recuperacion, .diario])
        AppHaptics.success()
        dataRevision += 1
        persistState()
    }

    var eveningCheckInSnapshot: EveningCheckInSnapshot {
        let hour = Calendar.current.component(.hour, from: Date())
        let isEvening = dayOffset == 0 && (hour >= 19 || hour < 3)
        let goals = effectiveNutritionGoals
        let remProt = max(goals.proteinG - totalProteinToday, 0)
        let remKcal = max(goals.kcal - totalCaloriesToday, 0)
        let caffRes = Int(caffeineWindowSnapshot.residualAtBedtimeMg.rounded())
        let plan = computedSleepPlan
        let bedMin = plan.bedtimeHour * 60 + plan.bedtimeMinute
        let twin = personalSensitivityTwinSnapshot
        let dinnerCutMin = (((bedMin - Int((twin.optimalDinnerLeadHours * 60.0).rounded())) % 1440) + 1440) % 1440
        let dinnerCutLbl = String(format: "%02d:%02d", dinnerCutMin / 60, dinnerCutMin % 60)

        var bits: [String] = []
        if remProt > 12 {
            bits.append("te faltan \(remProt) g de proteína (\(remKcal) kcal)")
        } else {
            bits.append("proteína objetivo cubierta")
        }
        bits.append(caffRes <= 20 ? "cafeína limpia al dormir (\(caffRes) mg)" : "cafeína residual estimada \(caffRes) mg")
        bits.append("cena ideal antes de las \(dinnerCutLbl) · dormir \(plan.bedtimeLabel)")

        return EveningCheckInSnapshot(
            isEveningWindow: isEvening,
            headline: "Cierre nocturno · Protege tu recuperación de mañana",
            remainingProteinG: remProt,
            remainingKcal: remKcal,
            residualCaffeineMg: caffRes,
            dinnerCutoffLabel: dinnerCutLbl,
            recommendedBedtimeLabel: plan.bedtimeLabel,
            summaryText: bits.joined(separator: " · ").prefix(1).uppercased() + bits.joined(separator: " · ").dropFirst() + "."
        )
    }

    func postWorkoutAudit(for workout: EffortEventItem) -> PostWorkoutPhysiologyAudit {
        let iso = workout.dateIso ?? selectedDateIso
        let day = activeHistory[iso]
        let rec = validRecoveryPct(for: day)
        let samples = workoutIntradaySamples(for: workout)
        let isToday = iso == isoFormatter.string(from: Date())
        return WhoopPhysiologyEngine.computePostWorkoutAudit(
            workout: workout,
            recoveryPct: rec,
            profile: userProfile,
            weather: isToday ? weatherSnapshot : nil,
            intradayHrSamples: samples
        )
    }

    func simulateWhatIf(_ input: WhatIfScenarioInput) -> WhatIfSimulationResult {
        let twin = personalSensitivityTwinSnapshot
        let hrvBand = personalVitalNormalBand(for: .hrv)
        let rhrBand = personalVitalNormalBand(for: .restingHeartRate)
        let baseHrv = dataAvailability.hasHrvData ? hrvMs : ((hrvBand.low + hrvBand.high) / 2.0)
        let baseRhr = dataAvailability.hasRestingHrData ? restingHrBpm : ((rhrBand.low + rhrBand.high) / 2.0)
        let curRec = dataAvailability.hasRecoveryData ? recoveryPercent : 68
        let plan = computedSleepPlan
        return WhoopPhysiologyEngine.simulateWhatIfScenario(
            input: input,
            currentRecoveryPct: curRec,
            baseHrvMs: baseHrv,
            baseRhrBpm: baseRhr,
            twin: twin,
            bedtimeMinuteOfDay: plan.bedtimeHour * 60 + plan.bedtimeMinute
        )
    }

    var adaptiveMicrocycleSnapshot: AdaptiveMicrocycleSnapshot? {
        guard let plan = activeGoalEventPlan else { return nil }
        let rec = validRecoveryPct(for: currentDaySummary)
        let fresh = muscleGroupSnapshots().filter { $0.state == .recovered || $0.freshnessPct >= 80 }.map(\.muscle.rawValue)
        return WhoopPhysiologyEngine.computeAdaptiveMicrocycle(
            plan: plan,
            anchorDate: selectedDate,
            recoveryPct: rec,
            freshMuscles: fresh,
            autoDeload: autoDeloadModeActive
        )
    }

    func setGoalEventPlan(_ plan: GoalEventPlan?) {
        activeGoalEventPlan = plan
        invalidateSectionCoachingCache(sections: [.hoy, .fitness, .esfuerzo])
        dataRevision += 1
        persistState()
    }

    // MARK: - Health Monitor Night/Day Continuous Vital Series & 24h Daytime HR Summary

    /// Returns timestamped nocturnal or daytime readings for VFC, SpO₂, or FR on `dateIso` (defaults to `selectedDateIso`),
    /// anchored strictly to real sleep boundaries (NEVER midnight 00:00!):
    /// - **Noche**: strictly inside Day D's recorded sleep session `[S_D, E_D]` (empty if no sleep was recorded).
    /// - **Día**: strictly AFTER Day D's sleep ends (`> max(E_D, latestNightSample)`) through Day D+1's sleep start (`< S_{D+1}`),
    ///   seamlessly spanning past 00:00 when awake late at night and excluding pre-sleep 00:00..S_D readings (which belong to D-1).
    func healthMonitorVitalSeries(
        for kind: HealthMetricKind,
        period: VitalMonitoringPeriod,
        dateIso: String? = nil
    ) -> HealthMonitorVitalSeriesSnapshot {
        let iso = dateIso ?? selectedDateIso
        let cal = Calendar.current
        let anchorDate = isoFormatter.date(from: iso)
        let prevAnchorDate = anchorDate.flatMap { cal.date(byAdding: .day, value: -1, to: $0) }
        let nextAnchorDate = anchorDate.flatMap { cal.date(byAdding: .day, value: 1, to: $0) }
        let prevIso = prevAnchorDate.map { isoFormatter.string(from: $0) }
        let nextIso = nextAnchorDate.map { isoFormatter.string(from: $0) }

        let summary = realHistory[iso]
        let raw = watchRawByDate[iso]
        let nextRaw = nextIso.flatMap { watchRawByDate[$0] }
        let whoopDay = whoopSensorCacheByDate[iso]
        let whoopNext = nextIso.flatMap { whoopSensorCacheByDate[$0] }
        let sess = summary?.sleepSession ?? raw?.sleepSession
        let prevSess = prevIso.flatMap { realHistory[$0]?.sleepSession ?? watchRawByDate[$0]?.sleepSession }
        let nextSess = nextIso.flatMap { realHistory[$0]?.sleepSession ?? watchRawByDate[$0]?.sleepSession }

        let whoopLabel = ((whoopDay?.deviceFamilyRaw ?? whoopNext?.deviceFamilyRaw) == "whoop5") ? "WHOOP 5.0" : "WHOOP 4.0"
        let watchOrHelioLabel = (raw?.primaryWearableSourceLabel ?? nextRaw?.primaryWearableSourceLabel ?? "Apple Watch")
            .replacingOccurrences(of: " BLE", with: "")

        let dayStartCalEp: Int64? = anchorDate.map { Int64(cal.startOfDay(for: $0).timeIntervalSince1970) }
        let nextDayStartCalEp: Int64? = nextAnchorDate.map { Int64(cal.startOfDay(for: $0).timeIntervalSince1970) }
        let nowEp = Int64(Date().timeIntervalSince1970)

        func dedupeAndSortChrono(_ pts: [TimedBiometricPoint]) -> [TimedBiometricPoint] {
            var seenEp = Set<Int64>()
            var unique: [TimedBiometricPoint] = []
            unique.reserveCapacity(pts.count)
            for p in pts {
                if let ep = p.epochSec, ep > 0 {
                    if seenEp.insert(ep).inserted { unique.append(p) }
                } else {
                    unique.append(p)
                }
            }
            return unique.sorted {
                let a = $0.epochSec ?? Int64($0.minuteOfDay * 60)
                let b = $1.epochSec ?? Int64($1.minuteOfDay * 60)
                if a != b { return a < b }
                return $0.minuteOfDay < $1.minuteOfDay
            }
        }

        func filterNightSamples(
            _ pts: [TimedBiometricPoint],
            for targetSession: SleepSessionDetail?,
            wakeMarginSec: Int64
        ) -> [TimedBiometricPoint] {
            guard let s = targetSession?.startEpochSec, let e = targetSession?.endEpochSec, e > s else {
                return []
            }
            let lo = s - 900
            let hi = e + wakeMarginSec
            return dedupeAndSortChrono(pts.filter { pt in
                guard let ep = pt.epochSec, ep > 0 else { return true }
                return ep >= lo && ep <= hi
            })
        }

        func resolveNightHrv(
            for targetSession: SleepSessionDetail?,
            directFallback: [TimedBiometricPoint]?
        ) -> [TimedBiometricPoint] {
            if let sPts = targetSession?.sleepHrvSamples, !sPts.isEmpty {
                let filtered = filterNightSamples(sPts, for: targetSession, wakeMarginSec: 900)
                if !filtered.isEmpty { return filtered }
            }
            if let hPts = directFallback, !hPts.isEmpty {
                return filterNightSamples(hPts, for: targetSession, wakeMarginSec: 900)
            }
            return []
        }

        /// Computes the exact waking-day epoch window anchored to sleep end -> next sleep start (with zero overlap into Day D+1's Noche).
        func wakingDayEpochBounds(
            latestNightSampleEp: Int64?,
            earliestNextNightSampleEp: Int64?
        ) -> (start: Int64, startInclusive: Bool, end: Int64)? {
            func cappedNextSleepCeiling(floor: Int64) -> Int64? {
                guard let ns = nextSess?.startEpochSec, ns > floor else { return nil }
                if let en = earliestNextNightSampleEp, en > floor {
                    return min(ns, en)
                }
                return ns
            }

            let daySeconds: Int64 = 86_400
            let sixHours: Int64 = 21_600
            let nowCeiling: Int64 = nowEp + 60

            if let s = sess?.startEpochSec, let e = sess?.endEpochSec, e > s {
                let wakeFloor: Int64 = max(e, latestNightSampleEp ?? e)
                let endBound: Int64
                if let ns = cappedNextSleepCeiling(floor: wakeFloor) {
                    endBound = ns
                } else {
                    let wakePlusDay: Int64 = wakeFloor + daySeconds
                    let baseCalEnd: Int64 = nextDayStartCalEp ?? wakePlusDay
                    let postMidnightCap: Int64 = min(baseCalEnd + sixHours, wakePlusDay)
                    endBound = min(postMidnightCap, nowCeiling)
                }
                guard endBound > wakeFloor else { return nil }
                return (wakeFloor, false, endBound)
            }
            // No recorded sleep for Day D yet: symmetric handoff with Day D-1's postMidnightCap so zero seconds drop or double-count.
            guard let calStart = dayStartCalEp, let calNext = nextDayStartCalEp else { return nil }
            let fallbackStart: Int64
            if let prevEnd = prevSess?.endEpochSec {
                let prevLimit: Int64 = min(calStart + sixHours, prevEnd + daySeconds)
                fallbackStart = max(calStart, prevLimit)
            } else {
                fallbackStart = calStart
            }
            let endBound: Int64 = cappedNextSleepCeiling(floor: fallbackStart) ?? min(calNext, nowCeiling)
            guard endBound > fallbackStart else { return nil }
            return (fallbackStart, true, endBound)
        }

        func isInsideWakingDay(_ ep: Int64?, bounds: (start: Int64, startInclusive: Bool, end: Int64)?) -> Bool {
            guard let b = bounds, let ep, ep > 0 else { return false }
            let afterStart = b.startInclusive ? (ep >= b.start) : (ep > b.start)
            return afterStart && ep < b.end
        }

        let pooledWhoopBins: [WhoopBleFiveMinBin] = (whoopDay?.sortedBins ?? []) + (whoopNext?.sortedBins ?? [])

        func makeSnap(
            samples: [TimedBiometricPoint],
            source: String,
            emptyHint: String,
            isFiveMinGrid: Bool = false
        ) -> HealthMonitorVitalSeriesSnapshot {
            let clean = source.replacingOccurrences(of: " BLE", with: "")
            let up = clean.uppercased()
            let isW = up.contains("WHOOP")
            let isH = up.contains("HELIO") || up.contains("AMAZFIT")
            let density: String = (isFiveMinGrid && samples.count >= 4)
                ? "\(samples.count) lecturas · cada 5 min"
                : "\(samples.count) \(samples.count == 1 ? "lectura" : "lecturas")"
            return HealthMonitorVitalSeriesSnapshot(
                period: period,
                samples: samples,
                sourceLabel: clean,
                isWhoop: isW,
                isHelio: isH,
                densityLabel: density,
                emptyHint: emptyHint
            )
        }

        switch kind {
        case .hrv:
            let nightPts = resolveNightHrv(for: sess, directFallback: raw?.helioDirectNightHrv5m)

            if period == .night {
                let src = sess?.sleepHrvSourceLabel ?? summary?.hrvSourceDeviceLabel ?? watchOrHelioLabel
                let isW = src.uppercased().contains("WHOOP")
                return makeSnap(
                    samples: nightPts,
                    source: src,
                    emptyHint: "No hay mediciones nocturnas de VFC registradas en esta fecha.",
                    isFiveMinGrid: isW
                )
            } else {
                let nextNightPts = resolveNightHrv(for: nextSess, directFallback: nextRaw?.helioDirectNightHrv5m)
                let dayBounds = wakingDayEpochBounds(
                    latestNightSampleEp: nightPts.compactMap(\.epochSec).max(),
                    earliestNextNightSampleEp: nextNightPts.compactMap(\.epochSec).min()
                )
                let whoopPts: [TimedBiometricPoint] = dedupeAndSortChrono(
                    pooledWhoopBins.compactMap { bin -> TimedBiometricPoint? in
                        guard let rmssd = bin.rmssdMs,
                              (6.0...260.0).contains(rmssd),
                              (bin.offWristSec ?? 0) < 120,
                              isInsideWakingDay(bin.epochSec, bounds: dayBounds) else {
                            return nil
                        }
                        return TimedBiometricPoint(
                            minuteOfDay: bin.minuteOfDay,
                            value: (rmssd * 10.0).rounded() / 10.0,
                            epochSec: bin.epochSec
                        )
                    }
                )

                let pooledWatchHrv = (raw?.daytimeHrvSamples ?? []) + (nextRaw?.daytimeHrvSamples ?? [])
                let watchPts: [TimedBiometricPoint] = dedupeAndSortChrono(
                    pooledWatchHrv.filter {
                        (6.0...260.0).contains($0.value) && isInsideWakingDay($0.epochSec, bounds: dayBounds)
                    }
                )

                let pickWhoop: Bool = {
                    switch dualSensorFusionMode {
                    case .whoopPrimary:
                        return !whoopPts.isEmpty
                    case .appleWatchPrimary:
                        return watchPts.isEmpty && !whoopPts.isEmpty
                    case .autoBestOfBoth:
                        return whoopPts.count >= 4 || (watchPts.isEmpty && !whoopPts.isEmpty)
                    }
                }()

                let chosenPts = pickWhoop ? whoopPts : watchPts
                let chosenSrc = pickWhoop ? whoopLabel : watchOrHelioLabel
                return makeSnap(
                    samples: chosenPts,
                    source: chosenSrc,
                    emptyHint: "No hay mediciones diurnas de VFC en esta fecha. WHOOP registra VFC continua tras despertar y Apple Watch/Helio añaden lecturas en reposo.",
                    isFiveMinGrid: pickWhoop
                )
            }

        case .oxygenSaturation:
            let nightPts = filterNightSamples(sess?.sleepSpo2Samples ?? [], for: sess, wakeMarginSec: 2100)
            if period == .night {
                let src = sess?.sleepSpo2SourceLabel ?? sess?.sourceName ?? watchOrHelioLabel
                return makeSnap(
                    samples: nightPts,
                    source: src,
                    emptyHint: "No hay mediciones nocturnas de SpO₂ en esta fecha."
                )
            } else {
                let nextNightPts = filterNightSamples(nextSess?.sleepSpo2Samples ?? [], for: nextSess, wakeMarginSec: 2100)
                let dayBounds = wakingDayEpochBounds(
                    latestNightSampleEp: nightPts.compactMap(\.epochSec).max(),
                    earliestNextNightSampleEp: nextNightPts.compactMap(\.epochSec).min()
                )
                let pooledSpo2 = (raw?.daytimeSpo2Samples ?? []) + (nextRaw?.daytimeSpo2Samples ?? [])
                let pts = dedupeAndSortChrono(
                    pooledSpo2.filter {
                        (60.0...100.0).contains($0.value) && isInsideWakingDay($0.epochSec, bounds: dayBounds)
                    }
                )
                return makeSnap(
                    samples: pts,
                    source: watchOrHelioLabel,
                    emptyHint: "No hay mediciones diurnas de SpO₂ en esta fecha. Apple Watch registra lecturas en segundo plano y Helio Strap las guarda al hacer una medición puntual."
                )
            }

        case .respiratoryRate:
            let nightPts = filterNightSamples(sess?.sleepRespSamples ?? [], for: sess, wakeMarginSec: 2100)
            if period == .night {
                let src = sess?.sleepRespSourceLabel ?? sess?.sourceName ?? watchOrHelioLabel
                return makeSnap(
                    samples: nightPts,
                    source: src,
                    emptyHint: "No hay mediciones nocturnas de frecuencia respiratoria en esta fecha."
                )
            } else {
                let nextNightPts = filterNightSamples(nextSess?.sleepRespSamples ?? [], for: nextSess, wakeMarginSec: 2100)
                let dayBounds = wakingDayEpochBounds(
                    latestNightSampleEp: nightPts.compactMap(\.epochSec).max(),
                    earliestNextNightSampleEp: nextNightPts.compactMap(\.epochSec).min()
                )
                let pooledResp = (raw?.daytimeRespSamples ?? []) + (nextRaw?.daytimeRespSamples ?? [])
                let watchPts = dedupeAndSortChrono(
                    pooledResp.filter {
                        (5.0...45.0).contains($0.value) && isInsideWakingDay($0.epochSec, bounds: dayBounds)
                    }
                )
                let whoopPts: [TimedBiometricPoint] = dedupeAndSortChrono(
                    pooledWhoopBins.compactMap { bin -> TimedBiometricPoint? in
                        guard let rr = bin.rsaRespRpm,
                              (5.0...45.0).contains(rr),
                              (bin.offWristSec ?? 0) < 120,
                              isInsideWakingDay(bin.epochSec, bounds: dayBounds) else {
                            return nil
                        }
                        return TimedBiometricPoint(
                            minuteOfDay: bin.minuteOfDay,
                            value: (rr * 10.0).rounded() / 10.0,
                            epochSec: bin.epochSec
                        )
                    }
                )

                let pickWhoop: Bool = {
                    switch dualSensorFusionMode {
                    case .whoopPrimary:
                        return !whoopPts.isEmpty
                    case .appleWatchPrimary:
                        return watchPts.isEmpty && !whoopPts.isEmpty
                    case .autoBestOfBoth:
                        return watchPts.isEmpty && !whoopPts.isEmpty
                    }
                }()
                let chosenPts = pickWhoop ? whoopPts : watchPts
                let chosenSrc = pickWhoop ? whoopLabel : watchOrHelioLabel
                return makeSnap(
                    samples: chosenPts,
                    source: chosenSrc,
                    emptyHint: "No hay mediciones diurnas de frecuencia respiratoria en esta fecha. La mayoría de sensores la registran principalmente durante el sueño.",
                    isFiveMinGrid: pickWhoop
                )
            }

        default:
            return makeSnap(samples: [], source: watchOrHelioLabel, emptyHint: "Sin mediciones detalladas en esta fecha.")
        }
    }

    /// Fuses 5-minute intraday HR across WHOOP BLE cache, Apple Watch/HealthKit, and Amazfit Helio Strap for the
    /// compact Zepp-style daytime HR Home card, preserving true workout/bin extremes and live BLE readings on Today.
    func intradayHeartRateSummary(for dateIso: String? = nil) -> IntradayHeartRateDaySummary {
        let iso = dateIso ?? selectedDateIso
        let summary = realHistory[iso]
        let raw = watchRawByDate[iso]
        let whoopDay = whoopSensorCacheByDate[iso]
        let todayIso = isoFormatter.string(from: Date())
        let isToday = (iso == todayIso)

        let cal = Calendar.current
        let anchorDate = isoFormatter.date(from: iso)
        let dayStartEp: Int64? = anchorDate.map { Int64(cal.startOfDay(for: $0).timeIntervalSince1970) }
        let dayEndEp: Int64? = anchorDate
            .flatMap { cal.date(byAdding: .day, value: 1, to: $0) }
            .map { Int64(cal.startOfDay(for: $0).timeIntervalSince1970) }

        let allWorkouts = summary?.workouts ?? raw?.workouts ?? []
        let workoutSpans: [ClosedRange<Int64>] = allWorkouts.compactMap { wk in
            guard let s = wk.startEpochSec else { return nil }
            let dur = Int64(max(wk.totalDurationSec ?? (wk.durationMin * 60), 60))
            return s...(s + dur)
        }

        // Visual shading bands on the 24h HR chart for workouts + confirmed naps (clipped to 0...1440 of `iso`)
        var activityBands: [HeartRateActivityBand] = []
        if let dStart = dayStartEp, let dEnd = dayEndEp, dEnd > dStart {
            func clippedMinuteRange(startEp: Int64, endEp: Int64) -> ClosedRange<Int>? {
                let s = max(startEp, dStart)
                let e = min(endEp, dEnd)
                guard e > s else { return nil }
                let sMin = min(max(Int((s - dStart) / 60), 0), 1435)
                let eMin = min(max(Int(((e - dStart) + 59) / 60), sMin + 5), 1440)
                return sMin...eMin
            }
            for wk in allWorkouts {
                guard let s = wk.startEpochSec else { continue }
                let dur = Int64(max(wk.totalDurationSec ?? (wk.durationMin * 60), 60))
                if let r = clippedMinuteRange(startEp: s, endEp: s + dur) {
                    activityBands.append(HeartRateActivityBand(range: r, title: wk.title, isNap: false))
                }
            }
            for nap in (summary?.detectedNapSpans ?? []) {
                if let r = clippedMinuteRange(startEp: nap.startEpochSec, endEp: nap.endEpochSec) {
                    activityBands.append(HeartRateActivityBand(range: r, title: "Siesta", isNap: true))
                }
            }
            activityBands.sort { $0.range.lowerBound < $1.range.lowerBound }
        }

        var whoopByMod: [Int: TimedBiometricPoint] = [:]
        if let bins = whoopDay?.binsByMinute {
            for (mod, bin) in bins where bin.hrSampleCount > 0 && (28.0...235.0).contains(bin.avgHrBpm) && (bin.offWristSec ?? 0) < 150 {
                let bucket = min(max((mod / 5) * 5, 0), 1435)
                let inWk = workoutSpans.contains { $0.contains(bin.epochSec) }
                whoopByMod[bucket] = TimedBiometricPoint(
                    minuteOfDay: bucket,
                    value: (bin.avgHrBpm * 10.0).rounded() / 10.0,
                    epochSec: bin.epochSec,
                    isWorkout: inWk
                )
            }
        }

        var watchByMod: [Int: TimedBiometricPoint] = [:]
        for pt in (raw?.intradayHr5m ?? []) where (28.0...235.0).contains(pt.value) {
            let bucket = min(max((pt.minuteOfDay / 5) * 5, 0), 1435)
            let inWk = (pt.isWorkout ?? false) || (pt.epochSec.map { ep in workoutSpans.contains { $0.contains(ep) } } ?? false)
            watchByMod[bucket] = TimedBiometricPoint(
                minuteOfDay: bucket,
                value: (pt.value * 10.0).rounded() / 10.0,
                epochSec: pt.epochSec,
                isWorkout: inWk
            )
        }

        var mergedByMod: [Int: TimedBiometricPoint] = [:]
        var usedWhoop = false
        var usedWatch = false

        let preferWhoop: Bool = {
            switch dualSensorFusionMode {
            case .whoopPrimary: return !whoopByMod.isEmpty
            case .appleWatchPrimary: return false
            case .autoBestOfBoth: return whoopByMod.count >= watchByMod.count && !whoopByMod.isEmpty
            }
        }()

        let allMods = Set(whoopByMod.keys).union(watchByMod.keys).sorted()
        for mod in allMods {
            if preferWhoop {
                if let wp = whoopByMod[mod] {
                    mergedByMod[mod] = wp
                    usedWhoop = true
                } else if let hp = watchByMod[mod] {
                    mergedByMod[mod] = hp
                    usedWatch = true
                }
            } else {
                if let hp = watchByMod[mod] {
                    mergedByMod[mod] = hp
                    usedWatch = true
                } else if let wp = whoopByMod[mod] {
                    mergedByMod[mod] = wp
                    usedWhoop = true
                }
            }
        }

        let samples = allMods.compactMap { mergedByMod[$0] }
        let liveBandHr: Int? = isToday ? activeLiveBandHrBpm.flatMap { (28...235).contains($0) ? $0 : nil } : nil

        let latestBpm: Int? = liveBandHr
            ?? samples.last.map { Int($0.value.rounded()) }
            ?? summary?.liveHrBpm.flatMap { (28...235).contains($0) ? $0 : nil }
            ?? raw?.liveHrBpm.flatMap { (28...235).contains($0) ? $0 : nil }
        let isLive = (liveBandHr != nil)
        let latestTimeLabel: String? = {
            if isLive { return "En directo" }
            if let last = samples.last {
                return String(format: "%02d:%02d", (last.minuteOfDay / 60) % 24, last.minuteOfDay % 60)
            }
            return nil
        }()

        // Derive Mín / Media / Máx strictly from the exact curve `samples` plotted on the chart
        // so stats ALWAYS match the visual curve 1:1 across WHOOP, Apple Watch, Helio Strap, and Fusion modes!
        let sampleValues = samples.map(\.value)
        let avgBpm: Int? = sampleValues.isEmpty
            ? liveBandHr
            : Int((sampleValues.reduce(0.0, +) / Double(sampleValues.count)).rounded())
        let minBpm: Int? = sampleValues.min().map { Int($0.rounded()) } ?? liveBandHr
        let maxBpm: Int? = sampleValues.max().map { Int($0.rounded()) } ?? liveBandHr
        let restingHrBpm: Int? = (summary?.restingHrBpm ?? raw?.restingHrBpm)
            .flatMap { (28.0...130.0).contains($0) ? Int($0.rounded()) : nil }

        let whoopLbl = (whoopDay?.deviceFamilyRaw == "whoop5") ? "WHOOP 5.0" : "WHOOP 4.0"
        let watchLbl = (raw?.primaryWearableSourceLabel ?? "Apple Watch").replacingOccurrences(of: " BLE", with: "")
        let sourceLabel: String? = {
            if usedWhoop && usedWatch { return "\(whoopLbl) + \(watchLbl == "Amazfit Helio Strap" ? "Helio" : "Watch")" }
            if usedWhoop { return whoopLbl }
            if usedWatch { return watchLbl }
            if isLive { return whoopConnected ? whoopLbl : (helioConnected ? "Helio Strap" : nil) }
            return nil
        }()

        return IntradayHeartRateDaySummary(
            samples: samples,
            latestBpm: latestBpm,
            latestTimeLabel: latestTimeLabel,
            isLive: isLive,
            minBpm: minBpm,
            maxBpm: maxBpm,
            avgBpm: avgBpm,
            restingHrBpm: restingHrBpm,
            sourceLabel: sourceLabel,
            workoutBands: activityBands
        )
    }

}

struct HeartRateActivityBand: Equatable, Hashable {
    let range: ClosedRange<Int>
    let title: String
    let isNap: Bool
}

enum VitalMonitoringPeriod: String, CaseIterable, Identifiable, Hashable {
    case night = "Noche"
    case day = "Día"
    var id: String { rawValue }
}

struct HealthMonitorVitalSeriesSnapshot: Equatable {
    let period: VitalMonitoringPeriod
    let samples: [TimedBiometricPoint]
    let sourceLabel: String
    let isWhoop: Bool
    let isHelio: Bool
    let densityLabel: String
    let emptyHint: String
}

struct IntradayHeartRateDaySummary: Equatable {
    let samples: [TimedBiometricPoint]
    let latestBpm: Int?
    let latestTimeLabel: String?
    let isLive: Bool
    let minBpm: Int?
    let maxBpm: Int?
    let avgBpm: Int?
    let restingHrBpm: Int?
    let sourceLabel: String?
    var workoutBands: [HeartRateActivityBand] = []

    var hasData: Bool { !samples.isEmpty || latestBpm != nil }
}
