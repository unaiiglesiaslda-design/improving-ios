import SwiftUI
import UIKit
#if canImport(CoreMotion)
import CoreMotion
#endif

// MARK: - Zero-Invalidation Reference-Counted CoreMotion Gravity & Slosh Engine

/// Lightweight 30 Hz CoreMotion tilt/acceleration reader that updates plain non-observable Doubles
/// read directly by `CoreMascotView`'s 120 Hz `TimelineView` — zero SwiftUI body invalidations
/// and zero background battery drain (stops immediately when no interactive mascot is mounted).
@MainActor
private final class CoreMascotMotionTiltEngine {
    static let shared = CoreMascotMotionTiltEngine()

    private(set) var gravityTiltX: Double = 0.0
    private(set) var shakeImpulse: Double = 0.0
    private var consumerCount: Int = 0
    #if canImport(CoreMotion)
    private let motionManager = CMMotionManager()
    #endif

    private init() {}

    func acquire() {
        consumerCount += 1
        guard consumerCount == 1 else { return }
        startUpdatesIfAvailable()
    }

    func release() {
        consumerCount = max(0, consumerCount - 1)
        if consumerCount == 0 {
            stopUpdates()
        }
    }

    private func startUpdatesIfAvailable() {
        #if canImport(CoreMotion)
        guard motionManager.isDeviceMotionAvailable, !motionManager.isDeviceMotionActive else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let rawX = min(max(motion.gravity.x, -0.72), 0.72)
            let accelX = min(max(motion.userAcceleration.x, -1.5), 1.5)
            MainActor.assumeIsolated {
                guard let self else { return }
                // Exponential low-pass smoothing for buttery fluid inertia
                self.gravityTiltX = self.gravityTiltX * 0.82 + rawX * 0.18
                let nextShake = self.shakeImpulse * 0.84 + accelX * 0.14
                self.shakeImpulse = min(max(nextShake, -0.26), 0.26)
            }
        }
        #endif
    }

    private func stopUpdates() {
        #if canImport(CoreMotion)
        if motionManager.isDeviceMotionActive {
            motionManager.stopDeviceMotionUpdates()
        }
        #endif
        gravityTiltX = 0.0
        shakeImpulse = 0.0
    }
}

// MARK: - CORE Biometric Mascot State Model (14 Real-Data Physiological & AI States)

enum CoreMascotState: String, CaseIterable, Equatable, Sendable {
    /// Base state / Moderate recovery (50-79%): 55-60% emerald-cyan fluid, relaxed glowing pill eyes.
    case defaultState
    /// High energy / Optimal recovery (80-100%): 74-82% vibrant emerald fluid, active rising bubbles, alert eyes.
    case highEnergy
    /// Night / Rest / Sleep mode: 42-48% deep sapphire-indigo calm fluid, tranquil closed curved eyes.
    case restSleep
    /// AI thinking / streaming / scanning data: swirling cyan-emerald vortex core, focused inward-slanted eyes.
    case analyzing
    /// Low recovery (<50%) / Fatigue: 24-32% dense warm amber/twilight fluid, half-lidded eyes, low float.
    case fatigue
    /// Live voice call: audio-reactive organic fluid equalizer driven by mic/AI amplitude.
    case voiceCall
    /// Goal / workout / tool action completed: effervescent bubbles, joyful upward-arc eyes, air bounce.
    case goalCompleted
    /// Active live workout (VBT Strength / Helio Cardio / Cardio Zone Coach): pulsing coral-orange athletic fluid.
    case liveWorkout
    /// Verified 7d HRV Peak Supercompensation Window + optimal recovery: radiant emerald-gold liquid with golden sparks.
    case peakWindow
    /// High mental/autonomic stress (>=72/100): shimmering violet-magenta surface agitation with tense alert eyes.
    case highStress
    /// Overreaching / Auto-Deload (strain past daily optimal ceiling): dense molten amber-orange load fluid.
    case overreaching
    /// Critical low body battery (<20%): visibly depleted ~19% twilight-cyan/amber reserve liquid.
    case lowBattery
    /// Vagal resonance breathing or deep restorative rest (<20 stress): silky turquoise-lavender rhythmic breath fluid.
    case vagalCalm
    /// Morning calibration / strap flash offload / provisional Morning Lock: serene dawn sky-to-gold waking fluid.
    case morningCalibrating

    /// Resolves the live physiological & AI state from real biometrics and interaction context.
    static func resolve(
        recoveryPct: Int?,
        hasRecoveryData: Bool,
        isThinking: Bool,
        isVoiceCall: Bool = false,
        justCompletedGoal: Bool = false,
        isSleepBedtimeActive: Bool = false,
        isLiveWorkoutActive: Bool = false,
        isVagalBreathingActive: Bool = false,
        isMorningCalibrating: Bool = false,
        isHighStressActive: Bool = false,
        isLowBatteryCritical: Bool = false,
        isOverreachingActive: Bool = false,
        isPeakWindowActive: Bool = false,
        isDeepRestCalm: Bool = false,
        respectNightClock: Bool = true,
        hourOfDay: Int = Calendar.current.component(.hour, from: Date())
    ) -> CoreMascotState {
        if isVoiceCall { return .voiceCall }
        if isThinking { return .analyzing }
        if justCompletedGoal { return .goalCompleted }
        if isLiveWorkoutActive { return .liveWorkout }
        if isVagalBreathingActive { return .vagalCalm }
        if isSleepBedtimeActive || (respectNightClock && (hourOfDay >= 23 || hourOfDay < 6)) {
            return .restSleep
        }
        if isMorningCalibrating { return .morningCalibrating }
        if isLowBatteryCritical { return .lowBattery }
        if hasRecoveryData, let rec = recoveryPct, rec < 34 {
            return .fatigue
        }
        if isHighStressActive { return .highStress }
        if isOverreachingActive { return .overreaching }
        if hasRecoveryData, let rec = recoveryPct {
            if rec >= 80 && isPeakWindowActive { return .peakWindow }
            if rec >= 80 { return .highEnergy }
            if rec < 50 { return .fatigue }
            if isDeepRestCalm { return .vagalCalm }
            return .defaultState
        }
        if isDeepRestCalm { return .vagalCalm }
        return .defaultState
    }

    /// True for states whose liquid fill level should honestly track the user's real recovery & body battery reserve.
    var usesBiometricReserveFill: Bool {
        switch self {
        case .defaultState, .highEnergy, .peakWindow, .fatigue, .lowBattery, .overreaching, .highStress, .liveWorkout:
            return true
        case .restSleep, .analyzing, .voiceCall, .goalCompleted, .vagalCalm, .morningCalibrating:
            return false
        }
    }

    /// Combines state aesthetics with the user's real physiological reserve so low recovery/battery
    /// never renders a misleadingly full tank (even during overreaching, high stress, or live workouts).
    static func resolvedFillFraction(for state: CoreMascotState, specFill: Double, reserveFraction: Double?) -> Double {
        guard state.usesBiometricReserveFill, let reserve = reserveFraction else {
            return specFill
        }
        let clampedReserve = min(max(reserve, 0.16), 0.84)
        let blended = clampedReserve * 0.75 + specFill * 0.25
        if clampedReserve <= 0.36 {
            return min(blended, clampedReserve + 0.06)
        }
        return min(max(blended, 0.16), 0.84)
    }

    var accessibilityDescription: String {
        switch self {
        case .defaultState: return "CORE en estado equilibrado"
        case .highEnergy: return "CORE con recuperación óptima y alta energía"
        case .restSleep: return "CORE en modo descanso nocturno"
        case .analyzing: return "CORE analizando tus datos biométricos"
        case .fatigue: return "CORE indicando fatiga o recuperación baja"
        case .voiceCall: return "CORE en llamada de voz activa"
        case .goalCompleted: return "CORE celebrando objetivo completado"
        case .liveWorkout: return "CORE en modo entrenamiento activo"
        case .peakWindow: return "CORE en ventana de pico y supercompensación"
        case .highStress: return "CORE detectando estrés mental elevado"
        case .overreaching: return "CORE indicando sobreesfuerzo diario"
        case .lowBattery: return "CORE con batería corporal en reserva"
        case .vagalCalm: return "CORE en estado de calma vagal y respiración"
        case .morningCalibrating: return "CORE calibrando tus métricas matutinas"
        }
    }
}

// MARK: - CORE Visual Physics Parameters

private struct CoreVisualSpec {
    var fillFraction: Double
    var deepBaseLiquid: Color
    var primaryLiquid: Color
    var secondaryLiquid: Color
    var causticCore: Color
    var rimGlow: Color
    var waveAmp: Double
    var waveSpeed: Double
    var floatAmp: Double
    var floatSpeed: Double
    var baseYOffset: Double
    var baseTiltDeg: Double
    var bubbleCount: Int
    var eyeGlow: Color
    var vortexStrength: Double
    var eyeStyle: EyeStyle

    enum EyeStyle {
        case neutralPill
        case wideAlertPill
        case closedRestArc
        case focusedSlant
        case halfLidded
        case voiceReactive
        case happyCompletedArc
        case tenseAlert
        case sereneSoftArc
    }

    static func spec(for state: CoreMascotState, isAssistantSpeaking: Bool = false) -> CoreVisualSpec {
        switch state {
        case .defaultState:
            return CoreVisualSpec(
                fillFraction: 0.56,
                deepBaseLiquid: Color(hex: 0x062B2B),
                primaryLiquid: Color(hex: 0x24E584),
                secondaryLiquid: Color(hex: 0x0FC2F2),
                causticCore: Color(hex: 0xB8FFF0),
                rimGlow: Color(hex: 0x1EDBBF),
                waveAmp: 0.036,
                waveSpeed: 1.12,
                floatAmp: 4.2,
                floatSpeed: 1.15,
                baseYOffset: 0.0,
                baseTiltDeg: 0.0,
                bubbleCount: 16,
                eyeGlow: Color(hex: 0x7CEBFF),
                vortexStrength: 0.0,
                eyeStyle: .neutralPill
            )
        case .highEnergy:
            return CoreVisualSpec(
                fillFraction: 0.77,
                deepBaseLiquid: Color(hex: 0x063420),
                primaryLiquid: Color(hex: 0x2EFF82),
                secondaryLiquid: Color(hex: 0x15E6B8),
                causticCore: Color(hex: 0xD2FFE8),
                rimGlow: Color(hex: 0x32F598),
                waveAmp: 0.044,
                waveSpeed: 1.55,
                floatAmp: 5.5,
                floatSpeed: 1.65,
                baseYOffset: -4.5,
                baseTiltDeg: 0.0,
                bubbleCount: 28,
                eyeGlow: Color(hex: 0x8CFFEE),
                vortexStrength: 0.0,
                eyeStyle: .wideAlertPill
            )
        case .restSleep:
            return CoreVisualSpec(
                fillFraction: 0.44,
                deepBaseLiquid: Color(hex: 0x091A38),
                primaryLiquid: Color(hex: 0x1D4F99),
                secondaryLiquid: Color(hex: 0x3484D1),
                causticCore: Color(hex: 0x99CCFF),
                rimGlow: Color(hex: 0x3A85DB),
                waveAmp: 0.015,
                waveSpeed: 0.52,
                floatAmp: 2.0,
                floatSpeed: 0.58,
                baseYOffset: 2.0,
                baseTiltDeg: 0.0,
                bubbleCount: 6,
                eyeGlow: Color(hex: 0x7CB8FF),
                vortexStrength: 0.0,
                eyeStyle: .closedRestArc
            )
        case .analyzing:
            return CoreVisualSpec(
                fillFraction: 0.56,
                deepBaseLiquid: Color(hex: 0x062336),
                primaryLiquid: Color(hex: 0x1BE0A4),
                secondaryLiquid: Color(hex: 0x11B8F0),
                causticCore: Color(hex: 0xC6FFFC),
                rimGlow: Color(hex: 0x20D6F0),
                waveAmp: 0.040,
                waveSpeed: 1.85,
                floatAmp: 3.0,
                floatSpeed: 1.65,
                baseYOffset: -1.5,
                baseTiltDeg: 0.0,
                bubbleCount: 22,
                eyeGlow: Color(hex: 0x7CEBFF),
                vortexStrength: 1.0,
                eyeStyle: .focusedSlant
            )
        case .fatigue:
            return CoreVisualSpec(
                fillFraction: 0.26,
                deepBaseLiquid: Color(hex: 0x261B12),
                primaryLiquid: Color(hex: 0xD68D40),
                secondaryLiquid: Color(hex: 0x4E6E8F),
                causticCore: Color(hex: 0xFFE0B2),
                rimGlow: Color(hex: 0xCF8B48),
                waveAmp: 0.016,
                waveSpeed: 0.56,
                floatAmp: 1.8,
                floatSpeed: 0.65,
                baseYOffset: 5.5,
                baseTiltDeg: -2.4,
                bubbleCount: 7,
                eyeGlow: Color(hex: 0xB8D4E8),
                vortexStrength: 0.0,
                eyeStyle: .halfLidded
            )
        case .voiceCall:
            return CoreVisualSpec(
                fillFraction: 0.57,
                deepBaseLiquid: Color(hex: 0x062833),
                primaryLiquid: isAssistantSpeaking ? Color(hex: 0x26E688) : Color(hex: 0x22B4F5),
                secondaryLiquid: isAssistantSpeaking ? Color(hex: 0x16D2EC) : Color(hex: 0x26E0B4),
                causticCore: Color(hex: 0xC4FFF8),
                rimGlow: isAssistantSpeaking ? Color(hex: 0x28E5A8) : Color(hex: 0x35C8FC),
                waveAmp: 0.038,
                waveSpeed: 1.65,
                floatAmp: 3.6,
                floatSpeed: 1.35,
                baseYOffset: 0.0,
                baseTiltDeg: 0.0,
                bubbleCount: 20,
                eyeGlow: Color(hex: 0x86F0FF),
                vortexStrength: 0.0,
                eyeStyle: .voiceReactive
            )
        case .goalCompleted:
            return CoreVisualSpec(
                fillFraction: 0.72,
                deepBaseLiquid: Color(hex: 0x073324),
                primaryLiquid: Color(hex: 0x39F792),
                secondaryLiquid: Color(hex: 0x1FE3D4),
                causticCore: Color(hex: 0xE2FFF0),
                rimGlow: Color(hex: 0x3AF59C),
                waveAmp: 0.048,
                waveSpeed: 1.80,
                floatAmp: 5.0,
                floatSpeed: 1.85,
                baseYOffset: -5.0,
                baseTiltDeg: 0.0,
                bubbleCount: 32,
                eyeGlow: Color(hex: 0x9EFFF0),
                vortexStrength: 0.0,
                eyeStyle: .happyCompletedArc
            )
        case .liveWorkout:
            return CoreVisualSpec(
                fillFraction: 0.56,
                deepBaseLiquid: Color(hex: 0x330B10),
                primaryLiquid: Color(hex: 0xFF4557),
                secondaryLiquid: Color(hex: 0xFF8A2B),
                causticCore: Color(hex: 0xFFE0CC),
                rimGlow: Color(hex: 0xFF5A45),
                waveAmp: 0.048,
                waveSpeed: 2.15,
                floatAmp: 4.4,
                floatSpeed: 2.10,
                baseYOffset: -3.0,
                baseTiltDeg: 0.0,
                bubbleCount: 30,
                eyeGlow: Color(hex: 0xFFA485),
                vortexStrength: 0.0,
                eyeStyle: .focusedSlant
            )
        case .peakWindow:
            return CoreVisualSpec(
                fillFraction: 0.81,
                deepBaseLiquid: Color(hex: 0x0A2E20),
                primaryLiquid: Color(hex: 0x2BFF8F),
                secondaryLiquid: Color(hex: 0xF5C84C),
                causticCore: Color(hex: 0xFFF7CC),
                rimGlow: Color(hex: 0x7CFF9E),
                waveAmp: 0.042,
                waveSpeed: 1.48,
                floatAmp: 5.8,
                floatSpeed: 1.55,
                baseYOffset: -5.5,
                baseTiltDeg: 0.0,
                bubbleCount: 34,
                eyeGlow: Color(hex: 0xDCFFC2),
                vortexStrength: 0.0,
                eyeStyle: .wideAlertPill
            )
        case .highStress:
            return CoreVisualSpec(
                fillFraction: 0.44,
                deepBaseLiquid: Color(hex: 0x2B0C2E),
                primaryLiquid: Color(hex: 0xD946EF),
                secondaryLiquid: Color(hex: 0xFF5C77),
                causticCore: Color(hex: 0xFFD6F8),
                rimGlow: Color(hex: 0xE655D8),
                waveAmp: 0.045,
                waveSpeed: 2.45,
                floatAmp: 2.4,
                floatSpeed: 2.60,
                baseYOffset: 0.5,
                baseTiltDeg: 0.0,
                bubbleCount: 24,
                eyeGlow: Color(hex: 0xF2ADFF),
                vortexStrength: 0.0,
                eyeStyle: .tenseAlert
            )
        case .overreaching:
            return CoreVisualSpec(
                fillFraction: 0.34,
                deepBaseLiquid: Color(hex: 0x301609),
                primaryLiquid: Color(hex: 0xFF7A29),
                secondaryLiquid: Color(hex: 0xE8483B),
                causticCore: Color(hex: 0xFFE3BA),
                rimGlow: Color(hex: 0xFF8C3B),
                waveAmp: 0.026,
                waveSpeed: 0.92,
                floatAmp: 2.4,
                floatSpeed: 0.85,
                baseYOffset: 2.5,
                baseTiltDeg: 1.6,
                bubbleCount: 18,
                eyeGlow: Color(hex: 0xFFC794),
                vortexStrength: 0.0,
                eyeStyle: .halfLidded
            )
        case .lowBattery:
            return CoreVisualSpec(
                fillFraction: 0.19,
                deepBaseLiquid: Color(hex: 0x171B24),
                primaryLiquid: Color(hex: 0x5B7B99),
                secondaryLiquid: Color(hex: 0xB8824A),
                causticCore: Color(hex: 0xCEDCE8),
                rimGlow: Color(hex: 0x7A94AD),
                waveAmp: 0.012,
                waveSpeed: 0.42,
                floatAmp: 1.2,
                floatSpeed: 0.48,
                baseYOffset: 7.5,
                baseTiltDeg: -3.2,
                bubbleCount: 4,
                eyeGlow: Color(hex: 0x9FB9D1),
                vortexStrength: 0.0,
                eyeStyle: .halfLidded
            )
        case .vagalCalm:
            return CoreVisualSpec(
                fillFraction: 0.54,
                deepBaseLiquid: Color(hex: 0x0A2433),
                primaryLiquid: Color(hex: 0x2CE0D2),
                secondaryLiquid: Color(hex: 0x8B7CFF),
                causticCore: Color(hex: 0xE0F9FF),
                rimGlow: Color(hex: 0x5CE6DF),
                waveAmp: 0.018,
                waveSpeed: 0.62,
                floatAmp: 3.4,
                floatSpeed: 0.57,
                baseYOffset: -1.0,
                baseTiltDeg: 0.0,
                bubbleCount: 12,
                eyeGlow: Color(hex: 0xB8F3FF),
                vortexStrength: 0.0,
                eyeStyle: .sereneSoftArc
            )
        case .morningCalibrating:
            return CoreVisualSpec(
                fillFraction: 0.50,
                deepBaseLiquid: Color(hex: 0x0D1E3A),
                primaryLiquid: Color(hex: 0x38BDF8),
                secondaryLiquid: Color(hex: 0xF5B971),
                causticCore: Color(hex: 0xFFF3D9),
                rimGlow: Color(hex: 0x67D4F5),
                waveAmp: 0.025,
                waveSpeed: 1.05,
                floatAmp: 3.0,
                floatSpeed: 0.92,
                baseYOffset: 0.0,
                baseTiltDeg: 0.0,
                bubbleCount: 20,
                eyeGlow: Color(hex: 0xD6F0FF),
                vortexStrength: 0.28,
                eyeStyle: .neutralPill
            )
        }
    }
}

// MARK: - Live Biometric Reserve Environment Key

private struct CoreMascotReserveFractionKey: EnvironmentKey {
    static let defaultValue: Double? = nil
}

extension EnvironmentValues {
    /// Real physiological reserve fraction (`0.16...0.82`) derived from Body Battery + Recovery %,
    /// propagated once from `ImprovingRootView` so every CORE mascot honestly mirrors the user's tank level.
    var coreMascotReserveFraction: Double? {
        get { self[CoreMascotReserveFractionKey.self] }
        set { self[CoreMascotReserveFractionKey.self] = newValue }
    }
}

// MARK: - CORE Full Interactive 120Hz ProMotion Smoked-Glass Fluid Mascot (Zero-Clipping Circular Aura + 8K Optics)

struct CoreMascotView: View {
    let state: CoreMascotState
    var height: CGFloat = 152
    /// Optional explicit biometric reserve fill override (`0.16...0.84`); falls back to `@Environment(\.coreMascotReserveFraction)`.
    var liveFillFraction: Double? = nil
    /// Real-time audio amplitude [0...1] used during `.voiceCall` mode.
    var audioLevel: Double = 0.0
    /// Distinguishes AI speaking vs user listening tint during `.voiceCall`.
    var isAssistantSpeaking: Bool = false
    /// Subtle eye tracking offset (e.g. looking downward toward composer when typing).
    var gazeOffset: CGSize = .zero
    /// Enables interactive tap splash, elastic bounce & brief eye acknowledgement.
    var interactive: Bool = true
    /// Optional 0...1 progress to animate a playful right-eye wink (used by launch motion graphic).
    var rightEyeWinkProgress: Double = 0.0
    /// Optional extra external tilt (degrees) & liquid slosh impulse (e.g. during choreographed launch wink).
    var externalTiltDeg: Double = 0.0
    var externalYawDeg: Double = 0.0
    var externalSloshImpulse: Double = 0.0
    /// Forces dark-studio smoked crystal optics (e.g. on pure pitch-black launch screen even in Light Mode).
    var forceDarkStudio: Bool = false
    /// Optional external frame timestamp driven by a parent `TimelineView` (eliminates double-nested 120 Hz timelines!).
    var externalTime: TimeInterval? = nil
    /// Real live heart rate (or resting HR fallback) to synchronize CORE's systolic pulse cadence.
    var heartRateBpm: Double? = nil
    /// Enables real CoreMotion gyroscope/accelerometer fluid gravity & shake slosh while mounted.
    var enableGyroPhysics: Bool = true
    /// Optional 1-line real biometric brief shown on long-press scan.
    var statusBriefText: String? = nil
    var onTap: (() -> Void)? = nil
    var onDoubleTap: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isTabActive) private var isTabActive
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.coreMascotReserveFraction) private var envReserveFraction

    @State private var previousState: CoreMascotState? = nil
    @State private var stateTransitionStart: TimeInterval = 0
    @State private var tapImpulseTime: TimeInterval = -10.0
    @State private var tapDirection: Double = 1.0
    @GestureState private var activeDragTranslation: CGSize = .zero
    @State private var doubleTapWinkTime: TimeInterval = -10.0
    @State private var sleepyPeekTime: TimeInterval = -10.0
    @State private var scanPulseTime: TimeInterval = -10.0
    @State private var showStatusBriefPill: Bool = false
    @State private var guidedBreathStartTime: TimeInterval? = nil
    @State private var breathingTask: Task<Void, Never>? = nil
    @State private var briefPillTask: Task<Void, Never>? = nil
    @State private var gyroAcquired: Bool = false

    private var capsuleWidth: CGFloat { height * 0.60 }

    private func syncGyroRegistration(active: Bool) {
        let shouldRun = active && interactive && enableGyroPhysics && !reduceMotion && externalTime == nil
        if shouldRun && !gyroAcquired {
            gyroAcquired = true
            CoreMascotMotionTiltEngine.shared.acquire()
        } else if !shouldRun && gyroAcquired {
            gyroAcquired = false
            CoreMascotMotionTiltEngine.shared.release()
        }
    }

    var body: some View {
        let isDark = forceDarkStudio || BevelColors.isDarkMode || colorScheme == .dark
        let animPaused = reduceMotion || !isTabActive || scenePhase != .active

        Group {
            if let extNow = externalTime {
                mascotFrameContent(now: extNow, isDark: isDark, animPaused: reduceMotion)
            } else {
                // Native ProMotion TimelineView (full 120Hz on ProMotion displays — zero artificial 60fps stutter!)
                TimelineView(.animation(paused: animPaused)) { timeline in
                    mascotFrameContent(
                        now: timeline.date.timeIntervalSinceReferenceDate,
                        isDark: isDark,
                        animPaused: animPaused
                    )
                }
            }
        }
        .onAppear {
            syncGyroRegistration(active: isTabActive && scenePhase == .active)
        }
        .onDisappear {
            syncGyroRegistration(active: false)
            breathingTask?.cancel()
            breathingTask = nil
            briefPillTask?.cancel()
            briefPillTask = nil
            guidedBreathStartTime = nil
            showStatusBriefPill = false
        }
        .onChange(of: scenePhase) { _, newPhase in
            syncGyroRegistration(active: isTabActive && newPhase == .active)
        }
        .onChange(of: isTabActive) { _, active in
            syncGyroRegistration(active: active && scenePhase == .active)
        }
        .onChange(of: state) { oldVal, newVal in
            guard oldVal != newVal else { return }
            previousState = oldVal
            stateTransitionStart = Date().timeIntervalSinceReferenceDate
            if newVal == .goalCompleted {
                tapImpulseTime = Date().timeIntervalSinceReferenceDate
                doubleTapWinkTime = Date().timeIntervalSinceReferenceDate
            }
        }
    }

    private func computeRealHeartPulseScale(time: TimeInterval, state: CoreMascotState, audio: Double, paused: Bool) -> Double {
        if paused { return 1.0 }
        let clampedHr = heartRateBpm.map { min(max($0, 42.0), 195.0) }
        if state == .restSleep { return 1.0 + sin(time * 0.78) * 0.015 }
        if state == .vagalCalm { return 1.0 + sin(time * 0.57) * 0.022 }
        if state == .liveWorkout {
            // Double-beat systolic pulse synchronized with real live heart rate!
            let freqHz = (clampedHr ?? 128.0) / 60.0
            let phase = (time * freqHz).truncatingRemainder(dividingBy: 1.0)
            let beat1 = exp(-pow((phase - 0.14) / 0.065, 2.0)) * 0.028
            let beat2 = exp(-pow((phase - 0.32) / 0.075, 2.0)) * 0.015
            return 1.0 + beat1 + beat2
        }
        if state == .highEnergy || state == .peakWindow {
            let freqHz = (clampedHr ?? 62.0) / 60.0
            let phase = (time * freqHz).truncatingRemainder(dividingBy: 1.0)
            let softSystole = exp(-pow((phase - 0.18) / 0.11, 2.0)) * 0.014
            return 1.0 + softSystole
        }
        if state == .highStress { return 1.0 + sin(time * 5.2) * 0.008 }
        if state == .voiceCall { return 1.0 + audio * 0.028 }
        return 1.0 + sin(time * 1.25) * 0.006
    }

    @ViewBuilder
    private func mascotFrameContent(now: TimeInterval, isDark: Bool, animPaused: Bool) -> some View {
            let t = animPaused ? 2.4 : now
            let transElapsed = max(0.0, now - stateTransitionStart)
            let rawP = previousState == nil ? 1.0 : min(max(transElapsed / 0.65, 0.0), 1.0)
            // Quintic smootherstep for buttery Apple-grade transitions
            let blendP = rawP * rawP * rawP * (rawP * (rawP * 6.0 - 15.0) + 10.0)

            // Interactive guided 4s-inhale / 6s-exhale coherent breathing override (triggered by long-press in .highStress!)
            let guidedElapsed: Double? = guidedBreathStartTime.map { max(0.0, now - $0) }
            let isGuidedBreathing: Bool = (guidedElapsed ?? 999.0) < 30.0
            let guidedBreathInfo: (fillDelta: Double, label: String, cycleNum: Int) = {
                guard let ge = guidedElapsed, ge < 30.0 else { return (0.0, "", 0) }
                let cyclePos = ge.truncatingRemainder(dividingBy: 10.0)
                let cycleNum = min(Int(ge / 10.0) + 1, 3)
                if cyclePos < 4.0 {
                    let u = cyclePos / 4.0
                    let smooth = u * u * (3.0 - 2.0 * u)
                    return (-0.10 + smooth * 0.28, "Inhala 4 s · \(cycleNum)/3", cycleNum)
                } else {
                    let u = (cyclePos - 4.0) / 6.0
                    let smooth = u * u * (3.0 - 2.0 * u)
                    return (0.18 - smooth * 0.28, "Exhala 6 s · \(cycleNum)/3", cycleNum)
                }
            }()

            let effectiveState: CoreMascotState = isGuidedBreathing ? .vagalCalm : state
            let targetSpec = CoreVisualSpec.spec(for: effectiveState, isAssistantSpeaking: isAssistantSpeaking)
            let prevSpec = previousState.map { CoreVisualSpec.spec(for: $0, isAssistantSpeaking: isAssistantSpeaking) } ?? targetSpec
            let activeReserve = liveFillFraction ?? envReserveFraction
            let resolvedTargetFill = CoreMascotState.resolvedFillFraction(for: effectiveState, specFill: targetSpec.fillFraction, reserveFraction: activeReserve)
            let resolvedPrevFill = previousState.map {
                CoreMascotState.resolvedFillFraction(for: $0, specFill: prevSpec.fillFraction, reserveFraction: activeReserve)
            } ?? resolvedTargetFill

            let baseFill = lerpDouble(resolvedPrevFill, resolvedTargetFill, blendP)
            // In `.vagalCalm`, fluid level smoothly rises & falls at ~5.5 breaths/min coherence cadence!
            let vagalBreathMod: Double = {
                if animPaused { return 0.0 }
                if isGuidedBreathing { return guidedBreathInfo.fillDelta }
                return (effectiveState == .vagalCalm) ? (sin(t * 0.57) * 0.075) : 0.0
            }()
            let fill = min(max(baseFill + vagalBreathMod, 0.14), 0.88)
            let deepBaseLiquid = Color.lerp(prevSpec.deepBaseLiquid, targetSpec.deepBaseLiquid, t: blendP)
            let primaryLiquid = Color.lerp(prevSpec.primaryLiquid, targetSpec.primaryLiquid, t: blendP)
            let secondaryLiquid = Color.lerp(prevSpec.secondaryLiquid, targetSpec.secondaryLiquid, t: blendP)
            let causticCore = Color.lerp(prevSpec.causticCore, targetSpec.causticCore, t: blendP)
            let rimGlow = Color.lerp(prevSpec.rimGlow, targetSpec.rimGlow, t: blendP)
            let eyeGlow = Color.lerp(prevSpec.eyeGlow, targetSpec.eyeGlow, t: blendP)
            let vortexStrength = lerpDouble(prevSpec.vortexStrength, targetSpec.vortexStrength, blendP)
            let waveAmp = lerpDouble(prevSpec.waveAmp, targetSpec.waveAmp, blendP)
            let waveSpeed = lerpDouble(prevSpec.waveSpeed, targetSpec.waveSpeed, blendP)
            let floatAmp = lerpDouble(prevSpec.floatAmp, targetSpec.floatAmp, blendP)
            let floatSpeed = lerpDouble(prevSpec.floatSpeed, targetSpec.floatSpeed, blendP)
            let baseY = lerpDouble(prevSpec.baseYOffset, targetSpec.baseYOffset, blendP)
            let baseTilt = lerpDouble(prevSpec.baseTiltDeg, targetSpec.baseTiltDeg, blendP)

            // Cinematic state-transition rim bloom & micro-bubble burst
            let stateBurstActive = previousState != nil && transElapsed < 0.95
            let stateBurstEnv = stateBurstActive ? sin(min(transElapsed / 0.95, 1.0) * .pi) : 0.0

            // Real CoreMotion gravity & shake fluid coupling (zero overhead when inactive)
            let motionEngine = CoreMascotMotionTiltEngine.shared
            let gyroGravityX: Double = (gyroAcquired && !animPaused) ? motionEngine.gravityTiltX : 0.0
            let gyroShake: Double = (gyroAcquired && !animPaused) ? motionEngine.shakeImpulse : 0.0

            // Drag / petting elastic physics & eye tracking (@GestureState auto-resets if ScrollView cancels!)
            let dragNormX = min(max(Double(activeDragTranslation.width) / 42.0, -1.0), 1.0)
            let dragNormY = min(max(Double(activeDragTranslation.height) / 34.0, -1.0), 1.0)

            // Interactive tap splash physics: damped liquid slosh + capillary ring wave + elastic rebound
            let tapElapsed = max(0.0, now - tapImpulseTime)
            let tapActive = tapElapsed < 1.65 && tapImpulseTime > 0
            let sloshDamp = tapActive ? exp(-tapElapsed * 2.65) : 0.0
            let tapSlosh = sloshDamp * sin(tapElapsed * 11.2) * 0.21 * tapDirection
            let tapSplashWave = tapActive ? exp(-tapElapsed * 3.1) * 0.048 : 0.0
            let tapBounceY = tapActive ? (-sin(min(tapElapsed, 0.52) * .pi / 0.52) * 6.5 * exp(-tapElapsed * 2.5)) : 0.0
            let tapScaleX = tapActive ? (1.0 + sin(tapElapsed * 15.5) * 0.036 * exp(-tapElapsed * 4.8)) : 1.0
            let tapScaleY = tapActive ? (1.0 - sin(tapElapsed * 15.5) * 0.036 * exp(-tapElapsed * 4.8)) : 1.0
            let tapHappyGesture = tapActive && tapElapsed < 0.54

            // Double-tap playful wink + sparkle burst timeline (0.0 -> 0.86s)
            let winkElapsed = max(0.0, now - doubleTapWinkTime)
            let doubleTapWinkActive = doubleTapWinkTime > 0 && winkElapsed < 0.86
            let internalWinkProgress: Double = {
                guard doubleTapWinkActive else { return 0.0 }
                let wIn = min(max(winkElapsed / 0.14, 0.0), 1.0)
                let wOut = 1.0 - min(max((winkElapsed - 0.36) / 0.22, 0.0), 1.0)
                let w = min(wIn, wOut)
                return w * w * (3.0 - 2.0 * w)
            }()
            let combinedWinkProgress = max(rightEyeWinkProgress, internalWinkProgress)

            // Drowsy peek when tapped in `.restSleep` (0.0 -> 1.05s)
            let sleepyElapsed = max(0.0, now - sleepyPeekTime)
            let sleepyPeekActive = sleepyPeekTime > 0 && sleepyElapsed < 1.05 && effectiveState == .restSleep
            let sleepyPeekProgress: Double = {
                guard sleepyPeekActive else { return 0.0 }
                let pIn = min(max(sleepyElapsed / 0.22, 0.0), 1.0)
                let pOut = 1.0 - min(max((sleepyElapsed - 0.62) / 0.43, 0.0), 1.0)
                let p = min(pIn, pOut)
                return p * p * (3.0 - 2.0 * p)
            }()

            // Long-press luminous rim scan ring (0.0 -> 1.15s)
            let scanElapsed = max(0.0, now - scanPulseTime)
            let scanPulseEnv = (scanPulseTime > 0 && scanElapsed < 1.15)
                ? sin(min(scanElapsed / 1.15, 1.0) * .pi)
                : 0.0

            // Natural organic levitation (2 incommensurate oscillators — never robotic!)
            let clampedAudio = min(max(audioLevel, 0.0), 1.0)
            let levitationWave = animPaused ? 0.0 : (sin(t * floatSpeed) * 0.78 + sin(t * floatSpeed * 0.618 + 1.3) * 0.22)
            let levitationY = animPaused ? 0.0 : (levitationWave * floatAmp + baseY + tapBounceY + dragNormY * 7.5)

            // Organic autonomous living choreography (smooth 3D head turns left/right, subtle nods, curious tilts & natural blinks)
            let living = computeLivingChoreography(
                time: t,
                state: effectiveState,
                isUserTyping: gazeOffset.height > 1.0,
                audioEnergy: clampedAudio,
                paused: animPaused
            )

            // Organic sway + phase-lagged liquid inertia + REAL CoreMotion gravity tilt & drag slosh!
            let swayAmp = (effectiveState == .restSleep) ? 0.40 : 1.10
            let rawSway = animPaused ? 0.0 : (sin(t * floatSpeed * 0.62) * 0.72 + sin(t * floatSpeed * 1.07 + 0.9) * 0.28) * swayAmp
            let laggedSway = animPaused ? 0.0 : (sin((t - 0.36) * floatSpeed * 0.62) * 0.72 + sin((t - 0.36) * floatSpeed * 1.07 + 0.9) * 0.28) * swayAmp
            let dragTiltDeg = dragNormX * 8.5
            let dragYawDeg = dragNormX * 14.0
            let dragPitchDeg = -dragNormY * 10.0
            let swayDeg = baseTilt + rawSway + living.headRollDeg + externalTiltDeg + dragTiltDeg + tapSlosh * 14.0
            let fluidSloshSlope = -(laggedSway + living.laggedHeadRollDeg + externalTiltDeg * 0.72) * 0.024
                - (living.laggedHeadYawDeg + externalYawDeg * 0.6) * 0.0045
                + gyroGravityX * 0.34
                + gyroShake * 0.45
                - dragNormX * 0.16
                + tapSlosh
                + externalSloshImpulse

            let breathScale = computeRealHeartPulseScale(time: t, state: effectiveState, audio: clampedAudio, paused: animPaused)

            let blinkOpenness = computeOrganicBlinkOpenness(time: t, state: effectiveState, paused: animPaused)

            // Soft circular unclipped ambient aura parameters (rendered OUTSIDE Canvas — zero box edge!)
            let auraPulse = animPaused ? 0.0 : sin(t * floatSpeed * 0.85) * 0.025
            let auraAlpha = isDark
                ? ((effectiveState == .highEnergy || effectiveState == .peakWindow || effectiveState == .liveWorkout) ? 0.35 : ((effectiveState == .restSleep || effectiveState == .lowBattery) ? 0.16 : 0.26)) + clampedAudio * 0.14 + auraPulse
                : ((effectiveState == .highEnergy || effectiveState == .peakWindow || effectiveState == .liveWorkout) ? 0.22 : ((effectiveState == .restSleep || effectiveState == .lowBattery) ? 0.10 : 0.16)) + clampedAudio * 0.09 + auraPulse * 0.6
            let auraDiameter = height * CGFloat(1.92 + clampedAudio * 0.24)
            let rimBoost = max(stateBurstEnv * 0.45, scanPulseEnv * 0.55)
            let shadowGlowAlpha = 0.20 + clampedAudio * 0.12 + max(stateBurstEnv, scanPulseEnv) * 0.18
            let auraBoostAlpha = auraAlpha + max(stateBurstEnv, scanPulseEnv) * 0.14

            let renderedBody = mascotCapsuleCanvas(
                isDark: isDark,
                effectiveState: effectiveState,
                targetSpec: targetSpec,
                t: t,
                fill: fill,
                deepBaseLiquid: deepBaseLiquid,
                primaryLiquid: primaryLiquid,
                secondaryLiquid: secondaryLiquid,
                causticCore: causticCore,
                rimGlow: rimGlow,
                eyeGlow: eyeGlow,
                vortexStrength: vortexStrength,
                waveAmp: waveAmp,
                waveSpeed: waveSpeed,
                tapActive: tapActive,
                tapElapsed: tapElapsed,
                tapSplashWave: tapSplashWave,
                tapHappyGesture: tapHappyGesture,
                stateBurstActive: stateBurstActive,
                sleepyPeekActive: sleepyPeekActive,
                sleepyPeekProgress: sleepyPeekProgress,
                combinedWinkProgress: combinedWinkProgress,
                clampedAudio: clampedAudio,
                fluidSloshSlope: fluidSloshSlope,
                gyroGravityX: gyroGravityX,
                dragNormX: dragNormX,
                dragNormY: dragNormY,
                dragYawDeg: dragYawDeg,
                living: living,
                blinkOpenness: blinkOpenness,
                rimBoost: rimBoost
            )
            .overlay {
                mascotSparkleOverlay(
                    active: doubleTapWinkActive,
                    elapsed: winkElapsed,
                    eyeGlow: eyeGlow,
                    primaryLiquid: primaryLiquid
                )
            }
            .shadow(
                color: isDark ? rimGlow.opacity(shadowGlowAlpha) : Color.black.opacity(0.14),
                radius: isDark ? capsuleWidth * 0.22 : capsuleWidth * 0.18,
                x: 0,
                y: isDark ? height * 0.03 : height * 0.055
            )
            .background(
                mascotAmbientAura(
                    rimGlow: rimGlow,
                    secondaryLiquid: secondaryLiquid,
                    primaryLiquid: primaryLiquid,
                    auraAlpha: auraAlpha,
                    auraBoostAlpha: auraBoostAlpha,
                    auraDiameter: auraDiameter
                )
            )
            .scaleEffect(x: CGFloat(breathScale * tapScaleX), y: CGFloat(breathScale * tapScaleY))
            .rotation3DEffect(.degrees(living.headYawDeg + externalYawDeg + dragYawDeg), axis: (x: 0, y: 1, z: 0), perspective: 0.42)
            .rotation3DEffect(.degrees(living.headPitchDeg + dragPitchDeg), axis: (x: 1, y: 0, z: 0), perspective: 0.42)
            .rotationEffect(.degrees(swayDeg))
            .offset(x: CGFloat(dragNormX * 9.0), y: CGFloat(levitationY))
            .overlay(alignment: .bottom) {
                mascotStatusOverlay(
                    isGuidedBreathing: isGuidedBreathing,
                    guidedLabel: guidedBreathInfo.label,
                    isDark: isDark,
                    rimGlow: rimGlow
                )
            }

            applyInteractiveGestures(
                to: renderedBody,
                isGuidedBreathing: isGuidedBreathing,
                effectiveState: effectiveState
            )
            .accessibilityLabel(effectiveState.accessibilityDescription)
    }

    private func mascotCapsuleCanvas(
        isDark: Bool,
        effectiveState: CoreMascotState,
        targetSpec: CoreVisualSpec,
        t: TimeInterval,
        fill: Double,
        deepBaseLiquid: Color,
        primaryLiquid: Color,
        secondaryLiquid: Color,
        causticCore: Color,
        rimGlow: Color,
        eyeGlow: Color,
        vortexStrength: Double,
        waveAmp: Double,
        waveSpeed: Double,
        tapActive: Bool,
        tapElapsed: Double,
        tapSplashWave: Double,
        tapHappyGesture: Bool,
        stateBurstActive: Bool,
        sleepyPeekActive: Bool,
        sleepyPeekProgress: Double,
        combinedWinkProgress: Double,
        clampedAudio: Double,
        fluidSloshSlope: Double,
        gyroGravityX: Double,
        dragNormX: Double,
        dragNormY: Double,
        dragYawDeg: Double,
        living: CoreLivingPose,
        blinkOpenness: Double,
        rimBoost: Double
    ) -> some View {
        Canvas { ctx, canvasSize in
            let cw = capsuleWidth
            let ch = height
            let cx = canvasSize.width * 0.5
            let cy = canvasSize.height * 0.5
            let capsuleRect = CGRect(x: cx - cw * 0.5, y: cy - ch * 0.5, width: cw, height: ch)
            let capsulePath = Path(roundedRect: capsuleRect, cornerRadius: cw * 0.5)

            // 1. Deep Smoked Obsidian Crystal Shell
            let shellGrad = Gradient(stops: [
                .init(color: Color(hex: isDark ? 0x1A232C : 0x24303B, alpha: 0.95), location: 0.0),
                .init(color: Color(hex: isDark ? 0x0E141B : 0x17202A, alpha: 0.97), location: 0.42),
                .init(color: Color(hex: isDark ? 0x070B10 : 0x0F161E, alpha: 0.99), location: 1.0)
            ])
            ctx.fill(
                capsulePath,
                with: .linearGradient(
                    shellGrad,
                    startPoint: CGPoint(x: capsuleRect.minX, y: capsuleRect.minY),
                    endPoint: CGPoint(x: capsuleRect.maxX, y: capsuleRect.maxY)
                )
            )

            // 2. Thick Refractive Inner Glass Cavity (inset creates real physical glass wall thickness!)
            let wallThickness = max(2.6, cw * 0.052)
            let innerRect = capsuleRect.insetBy(dx: wallThickness, dy: wallThickness)
            let innerPath = Path(roundedRect: innerRect, cornerRadius: innerRect.width * 0.5)

            ctx.drawLayer { innerCtx in
                innerCtx.clip(to: innerPath)

                // Subtle dark optical interior chamber gradient
                innerCtx.fill(
                    Path(innerRect),
                    with: .radialGradient(
                        Gradient(colors: [
                            Color(hex: 0x0B1218, alpha: 0.92),
                            Color(hex: 0x05080D, alpha: 0.98)
                        ]),
                        center: CGPoint(x: innerRect.midX, y: innerRect.minY + innerRect.height * 0.28),
                        startRadius: 2,
                        endRadius: innerRect.height * 0.65
                    )
                )

                // Upper-dome secondary reflection of the glowing liquid
                let domeReflRect = CGRect(
                    x: innerRect.minX + innerRect.width * 0.16,
                    y: innerRect.minY + innerRect.height * 0.035,
                    width: innerRect.width * 0.68,
                    height: innerRect.height * 0.18
                )
                innerCtx.drawLayer { domeLayer in
                    domeLayer.addFilter(.blur(radius: max(3.5, cw * 0.075)))
                    domeLayer.fill(
                        Path(ellipseIn: domeReflRect),
                        with: .radialGradient(
                            Gradient(colors: [
                                primaryLiquid.opacity(effectiveState == .restSleep ? 0.14 : 0.26),
                                secondaryLiquid.opacity(0.08),
                                Color.clear
                            ]),
                            center: CGPoint(x: domeReflRect.midX, y: domeReflRect.midY),
                            startRadius: 1,
                            endRadius: domeReflRect.width * 0.55
                        )
                    )
                }

                // Dynamic fluid height & natural multi-wave amplitude
                let dynamicFill = min(max(fill + (effectiveState == .voiceCall ? clampedAudio * 0.10 : 0.0), 0.18), 0.85)
                let surfaceBaseY = innerRect.maxY - innerRect.height * CGFloat(dynamicFill)
                let ampPx = innerRect.height * CGFloat(waveAmp + tapSplashWave + (effectiveState == .voiceCall ? clampedAudio * 0.055 : 0.0))

                // Sample high-resolution 64-point Gerstner-shaped front & back fluid surface profiles
                let backPts = sampleRealisticWavePoints(
                    in: innerRect,
                    baseY: surfaceBaseY - ampPx * 0.42,
                    amplitude: ampPx * 0.72,
                    time: t * waveSpeed + 2.35,
                    sloshSlope: fluidSloshSlope * 0.62,
                    audioEnergy: effectiveState == .voiceCall ? clampedAudio : 0.0,
                    tapElapsed: tapActive ? tapElapsed : nil,
                    isBackPlane: true
                )
                let frontPts = sampleRealisticWavePoints(
                    in: innerRect,
                    baseY: surfaceBaseY,
                    amplitude: ampPx,
                    time: t * waveSpeed,
                    sloshSlope: fluidSloshSlope,
                    audioEnergy: effectiveState == .voiceCall ? clampedAudio : 0.0,
                    tapElapsed: tapActive ? tapElapsed : nil,
                    isBackPlane: false
                )

                // 2A. 3D Translucent Liquid Top Surface Sheet
                let topSurfaceRibbon = buildRibbonPath(upper: backPts, lower: frontPts)
                innerCtx.fill(
                    topSurfaceRibbon,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: primaryLiquid.opacity(0.55), location: 0.0),
                            .init(color: causticCore.opacity(effectiveState == .restSleep ? 0.34 : 0.62), location: 0.46),
                            .init(color: secondaryLiquid.opacity(0.58), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: innerRect.minX, y: surfaceBaseY - ampPx),
                        endPoint: CGPoint(x: innerRect.maxX, y: surfaceBaseY + ampPx)
                    )
                )

                // Subtle back meniscus edge highlight
                let backCrest = buildSmoothCurvePath(points: backPts)
                innerCtx.stroke(
                    backCrest,
                    with: .linearGradient(
                        Gradient(colors: [
                            primaryLiquid.opacity(0.25),
                            causticCore.opacity(effectiveState == .restSleep ? 0.32 : 0.58),
                            secondaryLiquid.opacity(0.35)
                        ]),
                        startPoint: CGPoint(x: innerRect.minX, y: surfaceBaseY),
                        endPoint: CGPoint(x: innerRect.maxX, y: surfaceBaseY)
                    ),
                    style: StrokeStyle(lineWidth: max(0.8, cw * 0.013), lineCap: .round)
                )

                // 2B. Front Bioluminescent Liquid Volume
                let frontBodyPath = buildClosedFluidPath(in: innerRect, crestPoints: frontPts)
                innerCtx.fill(
                    frontBodyPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: primaryLiquid.opacity(0.76), location: 0.0),
                            .init(color: deepBaseLiquid.opacity(0.94), location: 0.48),
                            .init(color: secondaryLiquid.opacity(0.84), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: innerRect.minX, y: surfaceBaseY),
                        endPoint: CGPoint(x: innerRect.maxX, y: innerRect.maxY)
                    )
                )

                innerCtx.fill(
                    frontBodyPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: primaryLiquid.opacity(0.68), location: 0.0),
                            .init(color: Color.clear, location: 0.48),
                            .init(color: secondaryLiquid.opacity(0.74), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: innerRect.minX, y: innerRect.midY),
                        endPoint: CGPoint(x: innerRect.maxX, y: innerRect.midY)
                    )
                )

                // 2C. Ultra-Sharp 8K Internal Caustics, Vortex, Audio Ripples & Jewel Bubbles
                innerCtx.drawLayer { fluidCtx in
                    fluidCtx.clip(to: frontBodyPath)

                    fluidCtx.fill(
                        Path(innerRect),
                        with: .radialGradient(
                            Gradient(colors: [
                                deepBaseLiquid.opacity(0.55),
                                Color.clear,
                                rimGlow.opacity(0.38)
                            ]),
                            center: CGPoint(x: innerRect.midX, y: surfaceBaseY + innerRect.height * 0.14),
                            startRadius: innerRect.width * 0.06,
                            endRadius: innerRect.width * 0.68
                        )
                    )

                    fluidCtx.blendMode = .plusLighter
                    drawCrispCausticNetwork(
                        in: &fluidCtx,
                        rect: innerRect,
                        surfaceY: surfaceBaseY,
                        time: t * (0.65 + waveSpeed * 0.25),
                        primary: primaryLiquid,
                        secondary: secondaryLiquid,
                        coreTint: causticCore,
                        intensity: effectiveState == .restSleep ? 0.36 : (effectiveState == .highEnergy ? 0.88 : 0.74)
                    )

                    if vortexStrength > 0.02 {
                        drawSharpSwirlingVortex(
                            in: &fluidCtx,
                            rect: innerRect,
                            surfaceY: surfaceBaseY,
                            time: t,
                            primary: primaryLiquid,
                            secondary: secondaryLiquid,
                            coreTint: causticCore,
                            strength: vortexStrength
                        )
                    }

                    if effectiveState == .voiceCall && clampedAudio > 0.02 {
                        drawVoiceAcousticRipples(
                            in: &fluidCtx,
                            rect: innerRect,
                            surfaceY: surfaceBaseY,
                            time: t,
                            energy: clampedAudio,
                            coreTint: causticCore
                        )
                    }

                    let extraTapBubbles = (tapActive ? 12 : 0) + (stateBurstActive ? 10 : 0) + (sleepyPeekActive ? 4 : 0)
                    drawJewelMicroBubbles(
                        in: &fluidCtx,
                        rect: innerRect,
                        surfaceY: surfaceBaseY,
                        time: t,
                        count: targetSpec.bubbleCount + extraTapBubbles,
                        speedMul: (effectiveState == .highEnergy || effectiveState == .goalCompleted || tapActive || stateBurstActive) ? 1.65 : (effectiveState == .restSleep ? 0.34 : 0.85),
                        coreTint: causticCore,
                        gravityDriftX: -gyroGravityX * 0.22
                    )
                }

                // 2D. Multi-Pass Razor-Sharp Fresnel Meniscus Crest
                let frontCrest = buildSmoothCurvePath(points: frontPts)
                innerCtx.stroke(
                    frontCrest,
                    with: .color(causticCore.opacity(effectiveState == .restSleep ? 0.22 : 0.42)),
                    style: StrokeStyle(lineWidth: max(2.6, cw * 0.044), lineCap: .round, lineJoin: .round)
                )
                innerCtx.stroke(
                    frontCrest,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: primaryLiquid.opacity(0.55), location: 0.0),
                            .init(color: Color.white.opacity(effectiveState == .restSleep ? 0.55 : 0.95), location: 0.32),
                            .init(color: causticCore.opacity(0.92), location: 0.68),
                            .init(color: Color.white.opacity(0.45), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: innerRect.minX, y: surfaceBaseY),
                        endPoint: CGPoint(x: innerRect.maxX, y: surfaceBaseY)
                    ),
                    style: StrokeStyle(lineWidth: max(1.15, cw * 0.017), lineCap: .round, lineJoin: .round)
                )

                let underCrest = frontCrest.applying(CGAffineTransform(translationX: 0, y: max(1.6, cw * 0.022)))
                innerCtx.stroke(
                    underCrest,
                    with: .color(deepBaseLiquid.opacity(0.48)),
                    style: StrokeStyle(lineWidth: max(1.4, cw * 0.022), lineCap: .round)
                )

                innerCtx.stroke(
                    innerPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color.clear, location: 0.0),
                            .init(color: Color.clear, location: 0.44),
                            .init(color: primaryLiquid.opacity(0.42), location: 0.78),
                            .init(color: causticCore.opacity(0.75), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: innerRect.midX, y: innerRect.minY),
                        endPoint: CGPoint(x: innerRect.midX, y: innerRect.maxY)
                    ),
                    lineWidth: max(1.8, cw * 0.032)
                )
            }

            // 3. Expressive Pure-White Luminous Eyes with Soft Cool-Cyan Halo + 3D Cylindrical Parallax
            let combinedGaze = CGSize(
                width: gazeOffset.width + cw * CGFloat(living.eyeLookX + dragNormX * 0.13),
                height: gazeOffset.height + ch * CGFloat(living.eyeLookY + dragNormY * 0.045)
            )
            let clampedGaze = CGSize(
                width: min(max(combinedGaze.width, -cw * 0.15), cw * 0.15),
                height: min(max(combinedGaze.height, -ch * 0.052), ch * 0.058)
            )
            let effectiveEyeStyle: CoreVisualSpec.EyeStyle = (tapHappyGesture && effectiveState != .restSleep)
                ? .happyCompletedArc
                : targetSpec.eyeStyle
            let effectiveWink = sleepyPeekActive ? (sleepyPeekProgress * 0.52) : combinedWinkProgress
            drawCoreEyes(
                in: &ctx,
                capsuleRect: capsuleRect,
                eyeStyle: effectiveEyeStyle,
                blinkOpenness: effectiveWink > 0.01 ? 1.0 : blinkOpenness,
                eyeGlow: eyeGlow,
                gazeOffset: clampedGaze,
                yawNorm: (living.headYawDeg + externalYawDeg + dragYawDeg) / 14.0,
                audioEnergy: effectiveState == .voiceCall ? clampedAudio : 0.0,
                time: t,
                rightEyeWink: effectiveWink
            )

            // 4. Studio Smoked-Crystal Glass Optics Overlay
            let domeCenter = CGPoint(x: capsuleRect.midX, y: capsuleRect.minY + cw * 0.5)
            let domeRadius = cw * 0.415
            var domeHighlightArc = Path()
            domeHighlightArc.addArc(
                center: domeCenter,
                radius: domeRadius,
                startAngle: .degrees(-148),
                endAngle: .degrees(-32),
                clockwise: false
            )
            ctx.stroke(
                domeHighlightArc,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color.clear, location: 0.0),
                        .init(color: Color.white.opacity(0.44), location: 0.36),
                        .init(color: Color.white.opacity(0.28), location: 0.68),
                        .init(color: Color.clear, location: 1.0)
                    ]),
                    startPoint: CGPoint(x: capsuleRect.minX + cw * 0.10, y: capsuleRect.minY),
                    endPoint: CGPoint(x: capsuleRect.maxX - cw * 0.10, y: capsuleRect.minY)
                ),
                style: StrokeStyle(lineWidth: max(2.2, cw * 0.055), lineCap: .round)
            )

            let domeWashRect = CGRect(
                x: capsuleRect.minX + cw * 0.16,
                y: capsuleRect.minY + cw * 0.055,
                width: cw * 0.68,
                height: cw * 0.34
            )
            ctx.fill(
                Path(ellipseIn: domeWashRect),
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.18), Color.white.opacity(0.03), Color.clear]),
                    startPoint: CGPoint(x: domeWashRect.midX, y: domeWashRect.minY),
                    endPoint: CGPoint(x: domeWashRect.midX, y: domeWashRect.maxY)
                )
            )

            var leftStreak = Path()
            leftStreak.move(to: CGPoint(x: capsuleRect.minX + cw * 0.092, y: capsuleRect.minY + ch * 0.23))
            leftStreak.addLine(to: CGPoint(x: capsuleRect.minX + cw * 0.092, y: capsuleRect.maxY - ch * 0.22))
            ctx.stroke(
                leftStreak,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color.clear, location: 0.0),
                        .init(color: Color.white.opacity(0.28), location: 0.22),
                        .init(color: Color.white.opacity(0.14), location: 0.65),
                        .init(color: primaryLiquid.opacity(0.26), location: 0.88),
                        .init(color: Color.clear, location: 1.0)
                    ]),
                    startPoint: CGPoint(x: 0, y: capsuleRect.minY + ch * 0.20),
                    endPoint: CGPoint(x: 0, y: capsuleRect.maxY - ch * 0.20)
                ),
                style: StrokeStyle(lineWidth: max(1.4, cw * 0.028), lineCap: .round)
            )

            var rightStreak = Path()
            rightStreak.move(to: CGPoint(x: capsuleRect.maxX - cw * 0.092, y: capsuleRect.minY + ch * 0.25))
            rightStreak.addLine(to: CGPoint(x: capsuleRect.maxX - cw * 0.092, y: capsuleRect.maxY - ch * 0.22))
            ctx.stroke(
                rightStreak,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color.clear, location: 0.0),
                        .init(color: Color.white.opacity(0.18), location: 0.28),
                        .init(color: secondaryLiquid.opacity(0.36), location: 0.80),
                        .init(color: Color.clear, location: 1.0)
                    ]),
                    startPoint: CGPoint(x: 0, y: capsuleRect.minY + ch * 0.22),
                    endPoint: CGPoint(x: 0, y: capsuleRect.maxY - ch * 0.20)
                ),
                style: StrokeStyle(lineWidth: max(1.0, cw * 0.018), lineCap: .round)
            )

            let bevelInset = max(1.8, cw * 0.032)
            let bevelRect = capsuleRect.insetBy(dx: bevelInset, dy: bevelInset)
            ctx.stroke(
                Path(roundedRect: bevelRect, cornerRadius: bevelRect.width * 0.5),
                with: .linearGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.14),
                        Color.clear,
                        rimGlow.opacity(0.24)
                    ]),
                    startPoint: CGPoint(x: capsuleRect.midX, y: capsuleRect.minY),
                    endPoint: CGPoint(x: capsuleRect.midX, y: capsuleRect.maxY)
                ),
                lineWidth: 0.75
            )

            if rimBoost > 0.02 {
                ctx.drawLayer { boostLayer in
                    boostLayer.addFilter(.blur(radius: max(2.2, cw * 0.045)))
                    boostLayer.stroke(
                        capsulePath,
                        with: .color(rimGlow.opacity(min(0.95, rimBoost))),
                        style: StrokeStyle(lineWidth: max(2.4, cw * 0.036))
                    )
                }
            }
            ctx.stroke(
                capsulePath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color.white.opacity(0.52 + rimBoost * 0.25), location: 0.0),
                        .init(color: Color.white.opacity(0.18 + rimBoost * 0.18), location: 0.35),
                        .init(color: rimGlow.opacity(min(1.0, 0.58 + rimBoost * 0.38)), location: 0.72),
                        .init(color: causticCore.opacity(min(1.0, 0.86 + rimBoost * 0.14)), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: capsuleRect.midX, y: capsuleRect.minY),
                    endPoint: CGPoint(x: capsuleRect.midX, y: capsuleRect.maxY)
                ),
                lineWidth: max(1.15, cw * 0.016)
            )
        }
        .frame(width: capsuleWidth + 4, height: height + 4)
    }

    @ViewBuilder
    private func mascotSparkleOverlay(
        active: Bool,
        elapsed: TimeInterval,
        eyeGlow: Color,
        primaryLiquid: Color
    ) -> some View {
        if active {
            Canvas { sCtx, sSize in
                let localRect = CGRect(
                    x: (sSize.width - capsuleWidth) * 0.5,
                    y: (sSize.height - height) * 0.5,
                    width: capsuleWidth,
                    height: height
                )
                drawDoubleTapSparkleBurst(
                    in: &sCtx,
                    capsuleRect: localRect,
                    elapsed: elapsed,
                    glowColor: eyeGlow,
                    accentColor: primaryLiquid
                )
            }
            .frame(width: capsuleWidth * 2.2, height: height * 1.55)
            .allowsHitTesting(false)
        }
    }

    private func mascotAmbientAura(
        rimGlow: Color,
        secondaryLiquid: Color,
        primaryLiquid: Color,
        auraAlpha: Double,
        auraBoostAlpha: Double,
        auraDiameter: CGFloat
    ) -> some View {
        Circle()
            .fill(
                RadialGradient(
                    stops: [
                        .init(color: rimGlow.opacity(auraBoostAlpha), location: 0.0),
                        .init(color: secondaryLiquid.opacity(auraAlpha * 0.54), location: 0.26),
                        .init(color: primaryLiquid.opacity(auraAlpha * 0.22), location: 0.52),
                        .init(color: rimGlow.opacity(auraAlpha * 0.06), location: 0.76),
                        .init(color: Color.clear, location: 1.0)
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: auraDiameter * 0.5
                )
            )
            .frame(width: auraDiameter, height: auraDiameter)
            .offset(y: height * 0.10)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private func mascotStatusOverlay(
        isGuidedBreathing: Bool,
        guidedLabel: String,
        isDark: Bool,
        rimGlow: Color
    ) -> some View {
        if isGuidedBreathing {
            Text(guidedLabel)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(Capsule().fill(Color(hex: 0x0B1520, alpha: 0.86)))
                .overlay(Capsule().strokeBorder(rimGlow.opacity(0.65), lineWidth: 0.9))
                .offset(y: 26)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                .allowsHitTesting(false)
        } else if showStatusBriefPill, let brief = statusBriefText, !brief.isEmpty {
            Text(brief)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(isDark ? .white : BevelColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(Capsule().fill(isDark ? Color(hex: 0x0D141C, alpha: 0.90) : Color.white.opacity(0.94)))
                .overlay(Capsule().strokeBorder(rimGlow.opacity(0.50), lineWidth: 0.85))
                .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                .offset(y: 26)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func applyInteractiveGestures<Content: View>(
        to content: Content,
        isGuidedBreathing: Bool,
        effectiveState: CoreMascotState
    ) -> some View {
        if interactive {
            let allowDoubleTap = (onTap == nil || onDoubleTap != nil)
            let dragGesture = DragGesture(minimumDistance: 8)
                .updating($activeDragTranslation) { value, stateOut, _ in
                    let dx = min(max(value.translation.width, -56), 56)
                    let dy = min(max(value.translation.height, -40), 40)
                    stateOut = CGSize(width: dx, height: dy)
                }
                .onEnded { value in
                    tapDirection = value.translation.width >= 0 ? 1.0 : -1.0
                    tapImpulseTime = Date().timeIntervalSinceReferenceDate
                    AppHaptics.selection()
                }

            let baseInteractive = content
                .contentShape(Capsule().inset(by: -10))
                .onTapGesture {
                    handleSingleTap(isGuidedBreathing: isGuidedBreathing, effectiveState: effectiveState)
                }
                .onLongPressGesture(minimumDuration: 0.42) {
                    handleLongPress()
                }
                .simultaneousGesture(dragGesture)

            if allowDoubleTap {
                baseInteractive
                    .highPriorityGesture(
                        TapGesture(count: 2).onEnded {
                            AppHaptics.success()
                            doubleTapWinkTime = Date().timeIntervalSinceReferenceDate
                            tapDirection = -tapDirection
                            tapImpulseTime = Date().timeIntervalSinceReferenceDate
                            onDoubleTap?()
                        }
                    )
            } else {
                baseInteractive
            }
        } else {
            content
        }
    }

    private func handleSingleTap(isGuidedBreathing: Bool, effectiveState: CoreMascotState) {
        if isGuidedBreathing {
            breathingTask?.cancel()
            breathingTask = nil
            withAnimation(.easeOut(duration: 0.2)) { guidedBreathStartTime = nil }
            AppHaptics.selection()
            return
        }
        if effectiveState == .restSleep {
            AppHaptics.selection()
            sleepyPeekTime = Date().timeIntervalSinceReferenceDate
        } else {
            AppHaptics.lightImpact()
            tapDirection = -tapDirection
            tapImpulseTime = Date().timeIntervalSinceReferenceDate
        }
        onTap?()
    }

    private func handleLongPress() {
        scanPulseTime = Date().timeIntervalSinceReferenceDate
        AppHaptics.lightImpact()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 160_000_000)
            AppHaptics.lightImpact()
        }
        if state == .highStress {
            breathingTask?.cancel()
            withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                guidedBreathStartTime = Date().timeIntervalSinceReferenceDate
            }
            breathingTask = Task { @MainActor in
                for cycle in 0..<3 {
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    guard !Task.isCancelled else { return }
                    AppHaptics.selection()
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    guard !Task.isCancelled else { return }
                    if cycle < 2 {
                        AppHaptics.lightImpact()
                    }
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.3)) { guidedBreathStartTime = nil }
                breathingTask = nil
            }
        } else if statusBriefText != nil {
            briefPillTask?.cancel()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                showStatusBriefPill = true
            }
            briefPillTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_200_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) {
                    showStatusBriefPill = false
                }
                briefPillTask = nil
            }
        }
    }

    private func drawDoubleTapSparkleBurst(
        in ctx: inout GraphicsContext,
        capsuleRect: CGRect,
        elapsed: TimeInterval,
        glowColor: Color,
        accentColor: Color
    ) {
        let p = min(max(elapsed / 0.82, 0.0), 1.0)
        guard p > 0.02 && p < 0.99 else { return }
        let alpha = sin(p * .pi)
        let cw = capsuleRect.width
        let ch = capsuleRect.height
        let origin = CGPoint(x: capsuleRect.maxX - cw * 0.14, y: capsuleRect.minY + ch * 0.28)
        let fly = CGPoint(x: origin.x + cw * 0.26 * CGFloat(p), y: origin.y - ch * 0.18 * CGFloat(p))
        let radius = max(3.5, cw * 0.115 * CGFloat(0.65 + 0.55 * sin(p * .pi)))
        let inner = radius * 0.24
        var star = Path()
        for i in 0..<8 {
            let angle = (Double(i) * .pi / 4.0) - (.pi / 2.0) + p * 0.75
            let r = (i % 2 == 0) ? radius : inner
            let pt = CGPoint(x: fly.x + CGFloat(cos(angle)) * r, y: fly.y + CGFloat(sin(angle)) * r)
            if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
        }
        star.closeSubpath()
        ctx.drawLayer { layer in
            layer.opacity = alpha
            layer.drawLayer { halo in
                halo.addFilter(.blur(radius: max(1.6, radius * 0.35)))
                halo.fill(star, with: .color(glowColor.opacity(0.92)))
            }
            layer.fill(star, with: .color(Color.white))
            // Secondary mini twin sparkle
            let miniCenter = CGPoint(x: origin.x + cw * 0.08 * CGFloat(p), y: origin.y - ch * 0.26 * CGFloat(p))
            let mr = radius * 0.38
            layer.fill(
                Path(ellipseIn: CGRect(x: miniCenter.x - mr, y: miniCenter.y - mr, width: mr * 2, height: mr * 2)),
                with: .color(accentColor.opacity(0.85))
            )
        }
    }

    // MARK: - Realistic Gerstner Fluid Surface & Capillary Meniscus Engine

    private func lerpDouble(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    // MARK: - Autonomous Living Choreography (Smooth 3D Head Turns, Curious Tilts, Gaze & Organic Double-Blink)

    private struct CoreLivingPose {
        var headYawDeg: Double
        var headPitchDeg: Double
        var headRollDeg: Double
        var laggedHeadYawDeg: Double
        var laggedHeadRollDeg: Double
        var eyeLookX: Double
        var eyeLookY: Double
    }

    private func computeLivingChoreography(
        time: TimeInterval,
        state: CoreMascotState,
        isUserTyping: Bool,
        audioEnergy: Double,
        paused: Bool
    ) -> CoreLivingPose {
        if paused {
            return CoreLivingPose(headYawDeg: 0, headPitchDeg: 0, headRollDeg: 0, laggedHeadYawDeg: 0, laggedHeadRollDeg: 0, eyeLookX: 0, eyeLookY: 0)
        }
        if state == .restSleep {
            // Peaceful slow breathing tilt while resting
            let gentleNod = sin(time * 0.55) * 1.8
            return CoreLivingPose(headYawDeg: 0, headPitchDeg: 3.0 + gentleNod, headRollDeg: sin(time * 0.42) * 1.2, laggedHeadYawDeg: 0, laggedHeadRollDeg: sin((time - 0.35) * 0.42) * 1.2, eyeLookX: 0, eyeLookY: 0.01)
        }
        if state == .vagalCalm {
            // Serene 5.5 bpm coherent-breathing cadence: gentle inhale lift & exhale settle
            let breathNod = -sin(time * 0.57) * 2.6
            let softSway = sin(time * 0.285) * 1.6
            return CoreLivingPose(headYawDeg: 0, headPitchDeg: breathNod, headRollDeg: softSway, laggedHeadYawDeg: 0, laggedHeadRollDeg: sin((time - 0.35) * 0.285) * 1.6, eyeLookX: 0, eyeLookY: breathNod * 0.004)
        }
        if isUserTyping {
            // Attentively faces user and tilts slightly down toward the keyboard/text input
            let microScan = sin(time * 1.9) * 2.5
            return CoreLivingPose(headYawDeg: microScan, headPitchDeg: 6.5, headRollDeg: sin(time * 0.9) * 1.0, laggedHeadYawDeg: sin((time - 0.3) * 1.9) * 2.5, laggedHeadRollDeg: 0, eyeLookX: microScan * 0.008, eyeLookY: 0.015)
        }
        if state == .analyzing {
            // Active scanning sweep left-to-right while vortex spins
            let yaw = sin(time * 1.35) * 9.5
            let lagYaw = sin((time - 0.32) * 1.35) * 9.5
            let pitch = -2.5 + cos(time * 1.8) * 2.5
            let roll = sin(time * 0.95) * 2.2
            return CoreLivingPose(headYawDeg: yaw, headPitchDeg: pitch, headRollDeg: roll, laggedHeadYawDeg: lagYaw, laggedHeadRollDeg: sin((time - 0.32) * 0.95) * 2.2, eyeLookX: yaw * 0.010, eyeLookY: pitch * 0.004)
        }
        if state == .voiceCall {
            // Conversational presence: gentle nods & attentive side-to-side head movement with voice energy
            let yaw = sin(time * 0.72) * (5.5 + audioEnergy * 5.0)
            let lagYaw = sin((time - 0.30) * 0.72) * (5.5 + audioEnergy * 5.0)
            let pitch = sin(time * 2.4) * (1.8 + audioEnergy * 4.5)
            let roll = cos(time * 0.64) * (1.8 + audioEnergy * 2.4)
            return CoreLivingPose(headYawDeg: yaw, headPitchDeg: pitch, headRollDeg: roll, laggedHeadYawDeg: lagYaw, laggedHeadRollDeg: cos((time - 0.30) * 0.64) * 1.8, eyeLookX: yaw * 0.009, eyeLookY: pitch * 0.003)
        }

        // Idle & physiological states: rich multi-beat curious idle cycle (~16.5s period) scaled by energy state
        func sampleIdle(at tm: TimeInterval) -> (yaw: Double, pitch: Double, roll: Double, ex: Double, ey: Double) {
            let energyScale: Double = {
                switch state {
                case .lowBattery: return 0.38
                case .fatigue: return 0.55
                case .overreaching: return 0.72
                case .morningCalibrating: return 0.85
                case .highEnergy, .peakWindow, .liveWorkout: return 1.18
                case .highStress: return 1.12
                default: return 1.0
                }
            }()
            // 6 smooth natural keyframes over 16.5 seconds:
            // Center -> Look Left -> Center -> Curious Right & Up -> Playful Head Tilt -> Center
            let period = 16.5
            let rawMod = tm.truncatingRemainder(dividingBy: period)
            let phase = rawMod < 0 ? rawMod + period : rawMod

            let keys: [(t: Double, yaw: Double, pitch: Double, roll: Double, ex: Double, ey: Double)] = [
                (0.0,   0.0,   0.0,  0.0,   0.000,  0.000),
                (2.2,   0.0,  -1.0,  0.5,   0.000, -0.005),
                (4.0, -12.5,  -1.5, -2.6,  -0.115, -0.008), // Looks curiously left
                (5.7, -11.5,  -1.0, -2.2,  -0.105, -0.004), // Holds glance left
                (7.2,   0.0,   0.5,  0.4,   0.000,  0.000), // Returns to center
                (9.2,  12.0,  -3.5,  2.8,   0.112, -0.020), // Turns head right & slightly up
                (10.9, 11.0,  -2.5,  2.4,   0.102, -0.014), // Holds glance right
                (12.4,  2.0,   2.0,  3.8,   0.022,  0.012), // Curious head tilt
                (14.1, -2.0,   0.5, -1.8,  -0.018,  0.004), // Gentle counterbalance
                (16.5,  0.0,   0.0,  0.0,   0.000,  0.000)
            ]

            var idx = 0
            for i in 0..<(keys.count - 1) {
                if phase >= keys[i].t && phase <= keys[i + 1].t {
                    idx = i
                    break
                }
            }
            let a = keys[idx]
            let b = keys[min(idx + 1, keys.count - 1)]
            let span = max(b.t - a.t, 0.001)
            let u = min(max((phase - a.t) / span, 0.0), 1.0)
            // Quintic ease-in-out for weightless organic muscle movement
            let s = u * u * u * (u * (u * 6.0 - 15.0) + 10.0)
            return (
                lerpDouble(a.yaw, b.yaw, s) * energyScale,
                lerpDouble(a.pitch, b.pitch, s) * energyScale,
                lerpDouble(a.roll, b.roll, s) * energyScale,
                lerpDouble(a.ex, b.ex, s) * energyScale,
                lerpDouble(a.ey, b.ey, s) * energyScale
            )
        }

        let cur = sampleIdle(at: time)
        let lag = sampleIdle(at: time - 0.34)
        return CoreLivingPose(
            headYawDeg: cur.yaw,
            headPitchDeg: cur.pitch,
            headRollDeg: cur.roll,
            laggedHeadYawDeg: lag.yaw,
            laggedHeadRollDeg: lag.roll,
            eyeLookX: cur.ex,
            eyeLookY: cur.ey
        )
    }

    private func computeOrganicBlinkOpenness(time: TimeInterval, state: CoreMascotState, paused: Bool) -> Double {
        if paused || state == .restSleep || state == .goalCompleted || state == .vagalCalm { return 1.0 }
        let isSlowBlink = (state == .fatigue || state == .lowBattery || state == .overreaching)
        let cyclePeriod: Double = (state == .lowBattery) ? 5.2 : (isSlowBlink ? 4.8 : (state == .highStress ? 2.75 : 3.45))
        let cycleIdx = floor(time / cyclePeriod)
        let local = time - cycleIdx * cyclePeriod
        let jitter = abs((sin(cycleIdx * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1.0))
        let blinkStart = 0.85 + jitter * (isSlowBlink ? 1.55 : 1.25)
        let blinkDur: Double = (state == .lowBattery) ? 0.25 : (isSlowBlink ? 0.23 : 0.145)

        // Primary natural blink
        if local >= blinkStart && local <= blinkStart + blinkDur {
            let p = (local - blinkStart) / blinkDur
            return max(0.05, abs(cos(p * .pi)))
        }
        // Occasional natural double-blink (~every 3rd cycle) for unmistakable living personality!
        let isDoubleCycle = Int(abs(cycleIdx)) % 3 == 1
        let secondStart = blinkStart + blinkDur + 0.13
        if isDoubleCycle && !isSlowBlink && local >= secondStart && local <= secondStart + blinkDur {
            let p = (local - secondStart) / blinkDur
            return max(0.05, abs(cos(p * .pi)))
        }
        return 1.0
    }

    /// Samples 64 high-precision points with asymmetric Gerstner wave crests, 4 incommensurate harmonics,
    /// coupled inertial slosh, capillary glass-wall meniscus pull, and radial tap ripples.
    private func sampleRealisticWavePoints(
        in rect: CGRect,
        baseY: CGFloat,
        amplitude: CGFloat,
        time: Double,
        sloshSlope: Double,
        audioEnergy: Double,
        tapElapsed: Double?,
        isBackPlane: Bool
    ) -> [CGPoint] {
        let steps = 64
        var pts: [CGPoint] = []
        pts.reserveCapacity(steps + 1)
        let phaseOff = isBackPlane ? 2.45 : 0.0
        let ampD = Double(amplitude)
        let wD = Double(rect.width)
        let meniscusPull = min(ampD * 0.42, 3.2)

        for i in 0...steps {
            let u = Double(i) / Double(steps)
            let x = rect.minX + rect.width * CGFloat(u)

            // 4 irrational-ratio traveling wave trains (zero repetitive rubber loop!)
            let w1 = sin(u * .pi * 2.05 + time * 1.00 + phaseOff)
            let w2 = sin(u * .pi * 3.47 - time * 1.38 + phaseOff * 0.7 + 0.9)
            let w3 = cos(u * .pi * 5.71 + time * 1.89 - phaseOff * 0.5)
            let w4 = sin(u * .pi * 8.93 - time * 2.42 + 1.7)

            // Nonlinear trochoid crest shaping (sharper natural water peaks, smoother troughs)
            let rawSum = w1 * 0.54 + w2 * 0.27 + w3 * 0.13 + w4 * 0.06
            let shaped = rawSum + 0.18 * (rawSum * rawSum - 0.35)

            // Real-time organic audio vibration ripple during active voice call
            let audioRipple: Double = {
                guard audioEnergy > 0.02 else { return 0.0 }
                let env = sin(u * .pi)
                let harmonic = sin(u * .pi * 6.0 + time * 5.2) * 0.65 + cos(u * .pi * 10.0 - time * 7.1) * 0.35
                return env * harmonic * ampD * 0.95 * audioEnergy
            }()

            // Outward concentric capillary ripple from center when user taps capsule
            let tapRipple: Double = {
                guard let dt = tapElapsed else { return 0.0 }
                let dist = abs(u - 0.5) * 2.0
                return exp(-dt * 3.4) * sin(dist * 10.5 - dt * 19.0) * ampD * 0.55
            }()

            // Real physics capillary meniscus hugging curved inner glass walls
            let wallMeniscus = -meniscusPull * (exp(-u * 13.0) + exp(-(1.0 - u) * 13.0))

            // Inertial slosh tilt coupled to capsule sway & tap impulse
            let sloshDelta = (u - 0.5) * wD * sloshSlope

            let y = baseY + CGFloat(shaped * ampD + audioRipple + tapRipple + wallMeniscus + sloshDelta)
            pts.append(CGPoint(x: x, y: y))
        }
        return pts
    }

    /// Quadratic midpoint spline through sampled points (silky C1 continuous curves at 8K Retina).
    private func buildSmoothCurvePath(points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(
                x: (points[i].x + points[i + 1].x) * 0.5,
                y: (points[i].y + points[i + 1].y) * 0.5
            )
            path.addQuadCurve(to: mid, control: points[i])
        }
        if let last = points.last {
            path.addLine(to: last)
        }
        return path
    }

    private func buildClosedFluidPath(in rect: CGRect, crestPoints: [CGPoint]) -> Path {
        var path = buildSmoothCurvePath(points: crestPoints)
        path.addLine(to: CGPoint(x: rect.maxX + 2, y: rect.maxY + 4))
        path.addLine(to: CGPoint(x: rect.minX - 2, y: rect.maxY + 4))
        path.closeSubpath()
        return path
    }

    private func buildRibbonPath(upper: [CGPoint], lower: [CGPoint]) -> Path {
        var path = buildSmoothCurvePath(points: upper)
        for pt in lower.reversed() {
            path.addLine(to: pt)
        }
        path.closeSubpath()
        return path
    }

    // MARK: - 8K Layered Silk Bioluminescent Caustics, Vortex & Jewel Micro-Bubbles

    private func drawCrispCausticNetwork(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        surfaceY: CGFloat,
        time: Double,
        primary: Color,
        secondary: Color,
        coreTint: Color,
        intensity: Double
    ) {
        let fluidH = max(22, rect.maxY - surfaceY)

        // 1. Volumetric subsurface luminous pockets (slow organic convection)
        let pockets: [(CGFloat, CGFloat, Color, CGFloat)] = [
            (0.24 + CGFloat(sin(time * 0.52) * 0.11), 0.44 + CGFloat(cos(time * 0.43) * 0.09), primary, 0.48),
            (0.76 + CGFloat(cos(time * 0.47) * 0.11), 0.62 + CGFloat(sin(time * 0.59) * 0.10), secondary, 0.46),
            (0.48 + CGFloat(sin(time * 0.68 + 1.5) * 0.13), 0.80 + CGFloat(cos(time * 0.39) * 0.07), coreTint, 0.42)
        ]
        for (fx, fy, col, rFrac) in pockets {
            let pt = CGPoint(x: rect.minX + rect.width * fx, y: surfaceY + fluidH * fy)
            let rad = rect.width * rFrac
            ctx.fill(
                Path(ellipseIn: CGRect(x: pt.x - rad, y: pt.y - rad * 0.78, width: rad * 2, height: rad * 1.56)),
                with: .radialGradient(
                    Gradient(colors: [col.opacity(intensity * 0.46), col.opacity(intensity * 0.12), Color.clear]),
                    center: pt,
                    startRadius: 1,
                    endRadius: rad
                )
            )
        }

        // 2. Three layered sharp bioluminescent silk filaments (Outer scatter + Mid glow + Razor incandescent core!)
        let strandCount = 3
        for idx in 0..<strandCount {
            let fIdx = Double(idx)
            let phase = time * (idx % 2 == 0 ? 0.68 : -0.58) + fIdx * 2.15
            let yBase = surfaceY + fluidH * CGFloat(0.26 + fIdx * 0.24)
            let waveSpan = Double(fluidH) * 0.16

            var strand = Path()
            let segs = 28
            for s in 0...segs {
                let u = Double(s) / Double(segs)
                let x = rect.minX - 4 + (rect.width + 8) * CGFloat(u)
                let dy = sin(u * .pi * (1.8 + fIdx * 0.5) + phase) * waveSpan
                    + cos(u * .pi * 3.1 - phase * 1.25) * (waveSpan * 0.38)
                let pt = CGPoint(x: x, y: yBase + CGFloat(dy))
                if s == 0 { strand.move(to: pt) } else { strand.addLine(to: pt) }
            }

            let strandColor = (idx == 0) ? primary : ((idx == 1) ? secondary : coreTint)
            // Soft outer scatter pass
            ctx.stroke(
                strand,
                with: .color(strandColor.opacity(intensity * 0.22)),
                style: StrokeStyle(lineWidth: max(4.2, rect.width * 0.088), lineCap: .round, lineJoin: .round)
            )
            // Focused mid luminosity pass
            ctx.stroke(
                strand,
                with: .color(coreTint.opacity(intensity * 0.42)),
                style: StrokeStyle(lineWidth: max(1.8, rect.width * 0.028), lineCap: .round, lineJoin: .round)
            )
            // Razor-sharp 8K incandescent core filament
            ctx.stroke(
                strand,
                with: .color(Color.white.opacity(intensity * 0.56)),
                style: StrokeStyle(lineWidth: max(0.75, rect.width * 0.010), lineCap: .round, lineJoin: .round)
            )
        }
    }

    private func drawSharpSwirlingVortex(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        surfaceY: CGFloat,
        time: Double,
        primary: Color,
        secondary: Color,
        coreTint: Color,
        strength: Double
    ) {
        let fluidH = max(24, rect.maxY - surfaceY)
        let center = CGPoint(x: rect.midX, y: surfaceY + fluidH * 0.48)
        let maxR = min(rect.width * 0.40, fluidH * 0.42)

        // Bright swirling core eye
        ctx.fill(
            Path(ellipseIn: CGRect(x: center.x - maxR * 0.66, y: center.y - maxR * 0.66, width: maxR * 1.32, height: maxR * 1.32)),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: Color.white.opacity(0.78 * strength), location: 0.0),
                    .init(color: coreTint.opacity(0.50 * strength), location: 0.28),
                    .init(color: primary.opacity(0.20 * strength), location: 0.65),
                    .init(color: Color.clear, location: 1.0)
                ]),
                center: center,
                startRadius: 0.5,
                endRadius: maxR * 0.66
            )
        )

        // 6 dual-pass sharp logarithmic spiral arms
        for arm in 0..<6 {
            let baseAngle = time * 2.55 + Double(arm) * (.pi / 3.0)
            var spiral = Path()
            let segs = 28
            for s in 0...segs {
                let frac = Double(s) / Double(segs)
                let r = maxR * CGFloat(0.10 + frac * 0.90)
                let angle = baseAngle + frac * 3.35
                let pt = CGPoint(x: center.x + CGFloat(cos(angle)) * r, y: center.y + CGFloat(sin(angle)) * r)
                if s == 0 { spiral.move(to: pt) } else { spiral.addLine(to: pt) }
            }
            let armCol = (arm % 2 == 0) ? primary : secondary
            ctx.stroke(
                spiral,
                with: .color(armCol.opacity(0.32 * strength)),
                style: StrokeStyle(lineWidth: max(2.6, rect.width * 0.044), lineCap: .round)
            )
            ctx.stroke(
                spiral,
                with: .color(coreTint.opacity(0.72 * strength)),
                style: StrokeStyle(lineWidth: max(0.85, rect.width * 0.012), lineCap: .round)
            )
        }
    }

    private func drawVoiceAcousticRipples(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        surfaceY: CGFloat,
        time: Double,
        energy: Double,
        coreTint: Color
    ) {
        let fluidH = max(24, rect.maxY - surfaceY)
        let center = CGPoint(x: rect.midX, y: surfaceY + fluidH * 0.44)
        let maxR = min(rect.width * 0.46, fluidH * 0.48)

        for idx in 0..<3 {
            let phase = (time * 1.45 + Double(idx) * 0.333).truncatingRemainder(dividingBy: 1.0)
            let p = phase < 0 ? phase + 1.0 : phase
            let r = maxR * CGFloat(0.16 + p * 0.84)
            let alpha = (1.0 - p) * energy * 0.65
            let ringRect = CGRect(x: center.x - r, y: center.y - r * 0.72, width: r * 2, height: r * 1.44)
            ctx.stroke(
                Path(ellipseIn: ringRect),
                with: .color(coreTint.opacity(alpha)),
                style: StrokeStyle(lineWidth: max(1.0, rect.width * 0.016))
            )
        }
    }

    private func drawJewelMicroBubbles(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        surfaceY: CGFloat,
        time: Double,
        count: Int,
        speedMul: Double,
        coreTint: Color,
        gravityDriftX: Double = 0.0
    ) {
        let fluidH = max(18, rect.maxY - surfaceY)
        for i in 0..<count {
            let seed = Double(i) * 1.6180339887
            let xNorm = (sin(seed * 17.31) * 0.5 + 0.5) * 0.80 + 0.10
            let speed = (0.11 + (cos(seed * 9.73) * 0.5 + 0.5) * 0.18) * speedMul
            let rawCycle = (time * speed + seed).truncatingRemainder(dividingBy: 1.0)
            let cycle = rawCycle < 0 ? rawCycle + 1.0 : rawCycle
            let yPos = rect.maxY - CGFloat(cycle) * (fluidH * 0.94)
            let drift = CGFloat(sin(time * 1.45 + seed * 4.2) * Double(rect.width) * 0.028) + rect.width * CGFloat(gravityDriftX * cycle)
            let xPos = min(max(rect.minX + rect.width * CGFloat(xNorm) + drift, rect.minX + 3), rect.maxX - 3)
            let radius = max(0.85, rect.width * CGFloat(0.009 + Double(i % 5) * 0.0048))
            let alpha = min(1.0, cycle * 3.8) * min(1.0, (1.0 - cycle) * 4.5) * 0.78

            let bubbleRect = CGRect(x: xPos - radius, y: yPos - radius, width: radius * 2, height: radius * 2)
            ctx.fill(Path(ellipseIn: bubbleRect), with: .color(coreTint.opacity(alpha * 0.28)))
            ctx.stroke(Path(ellipseIn: bubbleRect), with: .color(Color.white.opacity(alpha * 0.88)), lineWidth: 0.65)

            // Crisp pinpoint specular highlight on larger bubbles for 8K jewel clarity
            if radius >= 1.45 {
                let glR = radius * 0.30
                let glRect = CGRect(x: xPos - radius * 0.42, y: yPos - radius * 0.46, width: glR * 2, height: glR * 2)
                ctx.fill(Path(ellipseIn: glRect), with: .color(Color.white.opacity(alpha)))
            }
        }
    }

    // MARK: - Razor-Sharp Luminous Eyes

    private func drawCoreEyes(
        in ctx: inout GraphicsContext,
        capsuleRect: CGRect,
        eyeStyle: CoreVisualSpec.EyeStyle,
        blinkOpenness: Double,
        eyeGlow: Color,
        gazeOffset: CGSize,
        yawNorm: Double,
        audioEnergy: Double,
        time: Double,
        rightEyeWink: Double = 0.0
    ) {
        let cw = capsuleRect.width
        let ch = capsuleRect.height
        let eyeCenterY = capsuleRect.minY + ch * 0.358 + gazeOffset.height
        let clampedYaw = min(max(yawNorm, -1.0), 1.0)
        // Slight horizontal compression of eye spacing as head turns on curved cylinder surface
        let spacing = cw * CGFloat(0.222 * (1.0 - abs(clampedYaw) * 0.10))
        let leftCenter = CGPoint(x: capsuleRect.midX - spacing + gazeOffset.width, y: eyeCenterY)
        let rightCenter = CGPoint(x: capsuleRect.midX + spacing + gazeOffset.width, y: eyeCenterY)
        // Realistic cylindrical foreshortening: near eye slightly fuller, far eye slightly narrower
        let leftWidthMul = CGFloat(1.0 + clampedYaw * 0.07)
        let rightWidthMul = CGFloat(1.0 - clampedYaw * 0.07)

        switch eyeStyle {
        case .closedRestArc:
            let arcW = cw * 0.195
            let strokeW = max(2.1, cw * 0.042)
            let wink = min(max(rightEyeWink, 0.0), 1.0)
            if wink > 0.02 {
                // During launch wink from rest mode: left eye gently opens into a soft calm peek, right eye curls into a cheerful wink arc!
                let leftPeekH = max(3.0, cw * (0.07 + 0.145 * CGFloat(wink)))
                drawGlowingPillEye(
                    in: &ctx,
                    center: leftCenter,
                    width: cw * 0.145 * leftWidthMul,
                    height: leftPeekH,
                    rotation: .zero,
                    glowColor: eyeGlow,
                    blurRadius: cw * 0.056
                )
                let winkW = cw * 0.205 * rightWidthMul
                var winkArc = Path()
                winkArc.move(to: CGPoint(x: rightCenter.x - winkW * 0.5, y: rightCenter.y + cw * 0.022))
                winkArc.addQuadCurve(
                    to: CGPoint(x: rightCenter.x + winkW * 0.5, y: rightCenter.y + cw * 0.022),
                    control: CGPoint(x: rightCenter.x, y: rightCenter.y - cw * (0.015 + 0.068 * CGFloat(wink)))
                )
                ctx.drawLayer { glow in
                    glow.addFilter(.blur(radius: cw * 0.055))
                    glow.stroke(winkArc, with: .color(eyeGlow.opacity(0.88)), style: StrokeStyle(lineWidth: strokeW * 2.0, lineCap: .round))
                }
                ctx.stroke(winkArc, with: .color(Color.white), style: StrokeStyle(lineWidth: strokeW * 1.08, lineCap: .round))
            } else {
                for c in [leftCenter, rightCenter] {
                    var arc = Path()
                    arc.move(to: CGPoint(x: c.x - arcW * 0.5, y: c.y - cw * 0.015))
                    arc.addQuadCurve(
                        to: CGPoint(x: c.x + arcW * 0.5, y: c.y - cw * 0.015),
                        control: CGPoint(x: c.x, y: c.y + cw * 0.062)
                    )
                    ctx.drawLayer { glow in
                        glow.addFilter(.blur(radius: cw * 0.05))
                        glow.stroke(arc, with: .color(eyeGlow.opacity(0.68)), style: StrokeStyle(lineWidth: strokeW * 1.9, lineCap: .round))
                    }
                    ctx.stroke(arc, with: .color(Color.white.opacity(0.95)), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
                }
            }

        case .happyCompletedArc:
            let arcW = cw * 0.205
            let strokeW = max(2.3, cw * 0.046)
            for c in [leftCenter, rightCenter] {
                var arc = Path()
                arc.move(to: CGPoint(x: c.x - arcW * 0.5, y: c.y + cw * 0.025))
                arc.addQuadCurve(
                    to: CGPoint(x: c.x + arcW * 0.5, y: c.y + cw * 0.025),
                    control: CGPoint(x: c.x, y: c.y - cw * 0.082)
                )
                ctx.drawLayer { glow in
                    glow.addFilter(.blur(radius: cw * 0.055))
                    glow.stroke(arc, with: .color(eyeGlow.opacity(0.88)), style: StrokeStyle(lineWidth: strokeW * 2.0, lineCap: .round))
                }
                ctx.stroke(arc, with: .color(Color.white), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
            }

        case .focusedSlant:
            let pillW = cw * 0.145
            let pillH = max(3.0, cw * 0.152 * CGFloat(blinkOpenness))
            let wink = min(max(rightEyeWink, 0.0), 1.0)
            drawGlowingPillEye(
                in: &ctx,
                center: leftCenter,
                width: pillW * leftWidthMul,
                height: pillH * CGFloat(1.0 + wink * 0.08),
                rotation: .degrees(13.0),
                glowColor: eyeGlow,
                blurRadius: cw * 0.06
            )
            if wink < 0.02 {
                drawGlowingPillEye(
                    in: &ctx,
                    center: rightCenter,
                    width: pillW * rightWidthMul,
                    height: pillH,
                    rotation: .degrees(-13.0),
                    glowColor: eyeGlow,
                    blurRadius: cw * 0.06
                )
            } else {
                let arcCurve = wink * wink * (3.0 - 2.0 * wink)
                let arcW = cw * 0.205 * rightWidthMul
                let strokeW = max(2.3, cw * 0.046)
                var arc = Path()
                arc.move(to: CGPoint(x: rightCenter.x - arcW * 0.5, y: rightCenter.y + cw * 0.024))
                arc.addQuadCurve(
                    to: CGPoint(x: rightCenter.x + arcW * 0.5, y: rightCenter.y + cw * 0.024),
                    control: CGPoint(x: rightCenter.x, y: rightCenter.y - cw * (0.018 + 0.068 * CGFloat(arcCurve)))
                )
                ctx.drawLayer { glow in
                    glow.addFilter(.blur(radius: cw * 0.056))
                    glow.stroke(arc, with: .color(eyeGlow.opacity(0.90)), style: StrokeStyle(lineWidth: strokeW * 2.0, lineCap: .round))
                }
                ctx.stroke(arc, with: .color(Color.white), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
            }

        case .tenseAlert:
            let pillW = cw * 0.148
            let pillH = max(3.0, cw * 0.175 * CGFloat(blinkOpenness))
            let wink = min(max(rightEyeWink, 0.0), 1.0)
            drawGlowingPillEye(
                in: &ctx,
                center: leftCenter,
                width: pillW * leftWidthMul,
                height: pillH,
                rotation: .degrees(8.5),
                glowColor: eyeGlow,
                blurRadius: cw * 0.065
            )
            if wink < 0.02 {
                drawGlowingPillEye(
                    in: &ctx,
                    center: rightCenter,
                    width: pillW * rightWidthMul,
                    height: pillH,
                    rotation: .degrees(-8.5),
                    glowColor: eyeGlow,
                    blurRadius: cw * 0.065
                )
            } else {
                let arcCurve = wink * wink * (3.0 - 2.0 * wink)
                let arcW = cw * 0.205 * rightWidthMul
                let strokeW = max(2.3, cw * 0.046)
                var arc = Path()
                arc.move(to: CGPoint(x: rightCenter.x - arcW * 0.5, y: rightCenter.y + cw * 0.024))
                arc.addQuadCurve(
                    to: CGPoint(x: rightCenter.x + arcW * 0.5, y: rightCenter.y + cw * 0.024),
                    control: CGPoint(x: rightCenter.x, y: rightCenter.y - cw * (0.018 + 0.068 * CGFloat(arcCurve)))
                )
                ctx.drawLayer { glow in
                    glow.addFilter(.blur(radius: cw * 0.056))
                    glow.stroke(arc, with: .color(eyeGlow.opacity(0.90)), style: StrokeStyle(lineWidth: strokeW * 2.0, lineCap: .round))
                }
                ctx.stroke(arc, with: .color(Color.white), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
            }

        case .sereneSoftArc:
            let arcW = cw * 0.195
            let strokeW = max(2.2, cw * 0.044)
            let wink = min(max(rightEyeWink, 0.0), 1.0)
            if wink > 0.02 {
                drawGlowingPillEye(
                    in: &ctx,
                    center: leftCenter,
                    width: cw * 0.140 * leftWidthMul,
                    height: max(3.0, cw * (0.14 + 0.09 * CGFloat(wink))),
                    rotation: .zero,
                    glowColor: eyeGlow,
                    blurRadius: cw * 0.058
                )
                let winkW = cw * 0.210 * rightWidthMul
                var winkArc = Path()
                winkArc.move(to: CGPoint(x: rightCenter.x - winkW * 0.5, y: rightCenter.y + cw * 0.022))
                winkArc.addQuadCurve(
                    to: CGPoint(x: rightCenter.x + winkW * 0.5, y: rightCenter.y + cw * 0.022),
                    control: CGPoint(x: rightCenter.x, y: rightCenter.y - cw * (0.02 + 0.072 * CGFloat(wink)))
                )
                ctx.drawLayer { glow in
                    glow.addFilter(.blur(radius: cw * 0.056))
                    glow.stroke(winkArc, with: .color(eyeGlow.opacity(0.90)), style: StrokeStyle(lineWidth: strokeW * 2.0, lineCap: .round))
                }
                ctx.stroke(winkArc, with: .color(Color.white), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
            } else {
                for c in [leftCenter, rightCenter] {
                    var arc = Path()
                    arc.move(to: CGPoint(x: c.x - arcW * 0.5, y: c.y + cw * 0.012))
                    arc.addQuadCurve(
                        to: CGPoint(x: c.x + arcW * 0.5, y: c.y + cw * 0.012),
                        control: CGPoint(x: c.x, y: c.y - cw * 0.045)
                    )
                    ctx.drawLayer { glow in
                        glow.addFilter(.blur(radius: cw * 0.052))
                        glow.stroke(arc, with: .color(eyeGlow.opacity(0.76)), style: StrokeStyle(lineWidth: strokeW * 1.9, lineCap: .round))
                    }
                    ctx.stroke(arc, with: .color(Color.white.opacity(0.96)), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
                }
            }

        case .halfLidded:
            let pillW = cw * 0.155
            let pillH = max(2.6, cw * 0.132 * CGFloat(blinkOpenness))
            let wink = min(max(rightEyeWink, 0.0), 1.0)
            drawGlowingPillEye(
                in: &ctx,
                center: CGPoint(x: leftCenter.x, y: leftCenter.y + cw * 0.02),
                width: pillW * leftWidthMul,
                height: pillH * CGFloat(1.0 + wink * 0.14),
                rotation: .zero,
                glowColor: eyeGlow.opacity(0.82),
                blurRadius: cw * 0.056
            )
            if wink < 0.02 {
                drawGlowingPillEye(
                    in: &ctx,
                    center: CGPoint(x: rightCenter.x, y: rightCenter.y + cw * 0.02),
                    width: pillW * rightWidthMul,
                    height: pillH,
                    rotation: .zero,
                    glowColor: eyeGlow.opacity(0.75),
                    blurRadius: cw * 0.052
                )
            } else {
                let arcCurve = wink * wink * (3.0 - 2.0 * wink)
                let arcW = cw * 0.205 * rightWidthMul
                let strokeW = max(2.3, cw * 0.046)
                var arc = Path()
                arc.move(to: CGPoint(x: rightCenter.x - arcW * 0.5, y: rightCenter.y + cw * 0.028))
                arc.addQuadCurve(
                    to: CGPoint(x: rightCenter.x + arcW * 0.5, y: rightCenter.y + cw * 0.028),
                    control: CGPoint(x: rightCenter.x, y: rightCenter.y - cw * (0.015 + 0.068 * CGFloat(arcCurve)))
                )
                ctx.drawLayer { glow in
                    glow.addFilter(.blur(radius: cw * 0.056))
                    glow.stroke(arc, with: .color(eyeGlow.opacity(0.88)), style: StrokeStyle(lineWidth: strokeW * 2.0, lineCap: .round))
                }
                ctx.stroke(arc, with: .color(Color.white), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
            }

        case .neutralPill, .wideAlertPill, .voiceReactive:
            let heightScale: CGFloat = {
                switch eyeStyle {
                case .wideAlertPill: return 0.285
                case .voiceReactive: return 0.255 + CGFloat(audioEnergy) * 0.05 + CGFloat(sin(time * 5.0) * 0.01 * audioEnergy)
                default: return 0.255
                }
            }()
            let pillW = cw * (eyeStyle == .wideAlertPill ? 0.142 : 0.138)
            let pillH = max(3.0, cw * heightScale * CGFloat(blinkOpenness))
            let wink = min(max(rightEyeWink, 0.0), 1.0)
            let blurR = cw * (eyeStyle == .wideAlertPill ? 0.078 : 0.062)

            // Left eye: always stays open, bright and subtly lifted during a wink
            drawGlowingPillEye(
                in: &ctx,
                center: leftCenter,
                width: pillW * leftWidthMul,
                height: pillH * CGFloat(1.0 + wink * 0.06),
                rotation: .zero,
                glowColor: eyeGlow,
                blurRadius: blurR * CGFloat(1.0 + wink * 0.18)
            )

            // Right eye: morphs smoothly into a cheerful luminous upward wink arc when `wink > 0`
            if wink < 0.02 {
                drawGlowingPillEye(
                    in: &ctx,
                    center: rightCenter,
                    width: pillW * rightWidthMul,
                    height: pillH,
                    rotation: .zero,
                    glowColor: eyeGlow,
                    blurRadius: blurR
                )
            } else {
                // Closing vertical pill phase (0.0 -> 0.42)
                if wink < 0.45 {
                    let closeFrac = max(0.0, 1.0 - wink / 0.45)
                    let squashedH = max(2.8, pillH * CGFloat(closeFrac))
                    ctx.drawLayer { layer in
                        layer.opacity = closeFrac
                        drawGlowingPillEye(
                            in: &layer,
                            center: CGPoint(x: rightCenter.x, y: rightCenter.y + cw * 0.012 * CGFloat(wink)),
                            width: pillW * rightWidthMul * CGFloat(1.0 + (1.0 - closeFrac) * 0.22),
                            height: squashedH,
                            rotation: .zero,
                            glowColor: eyeGlow,
                            blurRadius: blurR
                        )
                    }
                }
                // Crisp luminous upward wink arc phase (0.24 -> 1.0)
                if wink > 0.22 {
                    let arcAppear = min(max((wink - 0.22) / 0.38, 0.0), 1.0)
                    let arcCurve = arcAppear * arcAppear * (3.0 - 2.0 * arcAppear)
                    let arcW = cw * (0.205 + 0.02 * CGFloat(arcCurve)) * rightWidthMul
                    let strokeW = max(2.4, cw * 0.048)
                    var arc = Path()
                    arc.move(to: CGPoint(x: rightCenter.x - arcW * 0.5, y: rightCenter.y + cw * 0.024))
                    arc.addQuadCurve(
                        to: CGPoint(x: rightCenter.x + arcW * 0.5, y: rightCenter.y + cw * 0.024),
                        control: CGPoint(x: rightCenter.x, y: rightCenter.y - cw * (0.02 + 0.072 * CGFloat(arcCurve)))
                    )
                    ctx.drawLayer { winkLayer in
                        winkLayer.opacity = arcCurve
                        winkLayer.drawLayer { glow in
                            glow.addFilter(.blur(radius: cw * 0.058))
                            glow.stroke(arc, with: .color(eyeGlow.opacity(0.92)), style: StrokeStyle(lineWidth: strokeW * 2.1, lineCap: .round))
                        }
                        winkLayer.stroke(arc, with: .color(Color.white), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
                    }
                }
            }
        }
    }

    private func drawGlowingPillEye(
        in ctx: inout GraphicsContext,
        center: CGPoint,
        width: CGFloat,
        height: CGFloat,
        rotation: Angle,
        glowColor: Color,
        blurRadius: CGFloat
    ) {
        let localRect = CGRect(x: -width * 0.5, y: -height * 0.5, width: width, height: height)
        let localPath = Path(roundedRect: localRect, cornerRadius: min(width, height) * 0.48)

        ctx.drawLayer { eyeLayer in
            eyeLayer.translateBy(x: center.x, y: center.y)
            eyeLayer.rotate(by: rotation)

            // Tight vivid cool-cyan bloom
            eyeLayer.drawLayer { halo in
                halo.addFilter(.blur(radius: blurRadius))
                halo.fill(localPath, with: .color(glowColor.opacity(0.84)))
            }
            // Pure crisp white eye core
            eyeLayer.fill(localPath, with: .color(Color.white))
        }
    }
}

// MARK: - Lightweight Zero-Timeline Miniature CORE Badge (Used Globally by BevelMascotOrb!)

struct CoreMascotMiniBadge: View {
    var size: CGFloat = 28
    var state: CoreMascotState = .defaultState
    var liveFillFraction: Double? = nil

    @Environment(\.coreMascotReserveFraction) private var envReserveFraction
    @State private var transitionBounceScale: CGFloat = 1.0
    @State private var transitionGlowBoost: Double = 0.0
    @State private var badgeBounceTask: Task<Void, Never>? = nil

    var body: some View {
        let spec = CoreVisualSpec.spec(for: state)
        let resolvedFill = CoreMascotState.resolvedFillFraction(
            for: state,
            specFill: spec.fillFraction,
            reserveFraction: liveFillFraction ?? envReserveFraction
        )
        Canvas { ctx, canvasSize in
            let ch = min(canvasSize.width, canvasSize.height) * 0.96
            let cw = ch * 0.64
            let rect = CGRect(
                x: (canvasSize.width - cw) * 0.5,
                y: (canvasSize.height - ch) * 0.5,
                width: cw,
                height: ch
            )
            let capsulePath = Path(roundedRect: rect, cornerRadius: cw * 0.5)

            // Smoked obsidian crystal glass body
            ctx.fill(
                capsulePath,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x222D38), Color(hex: 0x0C1219), Color(hex: 0x070B0F)]),
                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                )
            )

            // Interior bioluminescent liquid fill + internal caustic glow + bright meniscus
            let innerRect = rect.insetBy(dx: max(1.0, cw * 0.065), dy: max(1.0, cw * 0.065))
            let innerPath = Path(roundedRect: innerRect, cornerRadius: innerRect.width * 0.5)
            ctx.drawLayer { inner in
                inner.clip(to: innerPath)
                let fillY = innerRect.maxY - innerRect.height * CGFloat(resolvedFill)
                var wave = Path()
                wave.move(to: CGPoint(x: innerRect.minX, y: fillY + 0.9))
                wave.addQuadCurve(
                    to: CGPoint(x: innerRect.midX, y: fillY),
                    control: CGPoint(x: innerRect.minX + innerRect.width * 0.25, y: fillY - 1.6)
                )
                wave.addQuadCurve(
                    to: CGPoint(x: innerRect.maxX, y: fillY - 0.8),
                    control: CGPoint(x: innerRect.minX + innerRect.width * 0.75, y: fillY + 1.5)
                )
                wave.addLine(to: CGPoint(x: innerRect.maxX, y: innerRect.maxY + 1))
                wave.addLine(to: CGPoint(x: innerRect.minX, y: innerRect.maxY + 1))
                wave.closeSubpath()

                inner.fill(
                    wave,
                    with: .linearGradient(
                        Gradient(colors: [spec.primaryLiquid, spec.secondaryLiquid, spec.deepBaseLiquid]),
                        startPoint: CGPoint(x: innerRect.minX, y: fillY),
                        endPoint: CGPoint(x: innerRect.maxX, y: innerRect.maxY)
                    )
                )

                // Internal luminous caustic swirl highlight
                let causticRect = CGRect(
                    x: innerRect.minX + innerRect.width * 0.14,
                    y: fillY + innerRect.height * 0.08,
                    width: innerRect.width * 0.72,
                    height: max(innerRect.maxY - fillY, 2) * 0.55
                )
                inner.fill(
                    Path(ellipseIn: causticRect),
                    with: .radialGradient(
                        Gradient(colors: [Color.white.opacity(0.45), spec.rimGlow.opacity(0.32), .clear]),
                        center: CGPoint(x: causticRect.midX, y: causticRect.midY),
                        startRadius: 0,
                        endRadius: max(causticRect.width, causticRect.height) * 0.65
                    )
                )

                // Bright liquid meniscus crest
                var crest = Path()
                crest.move(to: CGPoint(x: innerRect.minX, y: fillY + 0.9))
                crest.addQuadCurve(
                    to: CGPoint(x: innerRect.midX, y: fillY),
                    control: CGPoint(x: innerRect.minX + innerRect.width * 0.25, y: fillY - 1.6)
                )
                crest.addQuadCurve(
                    to: CGPoint(x: innerRect.maxX, y: fillY - 0.8),
                    control: CGPoint(x: innerRect.minX + innerRect.width * 0.75, y: fillY + 1.5)
                )
                inner.stroke(crest, with: .color(Color.white.opacity(0.65)), lineWidth: max(0.7, cw * 0.045))

                // Curved crystal dome specular highlight (matches CORE 3D reference!)
                let domeRect = CGRect(
                    x: innerRect.minX + innerRect.width * 0.14,
                    y: innerRect.minY + innerRect.height * 0.04,
                    width: innerRect.width * 0.72,
                    height: innerRect.height * 0.24
                )
                inner.fill(
                    Path(ellipseIn: domeRect),
                    with: .linearGradient(
                        Gradient(colors: [Color.white.opacity(0.38), Color.clear]),
                        startPoint: CGPoint(x: domeRect.midX, y: domeRect.minY),
                        endPoint: CGPoint(x: domeRect.midX, y: domeRect.maxY)
                    )
                )
            }

            // State-aware luminous eyes with subtle halo (matches full CORE mascot states)
            let eyeY = rect.minY + ch * 0.355
            let eyeDx = cw * 0.21
            switch spec.eyeStyle {
            case .closedRestArc:
                let arcW = max(2.2, cw * 0.22)
                for dx in [-eyeDx, eyeDx] {
                    let cx = rect.midX + dx
                    var arc = Path()
                    arc.move(to: CGPoint(x: cx - arcW * 0.5, y: eyeY - 0.3))
                    arc.addQuadCurve(
                        to: CGPoint(x: cx + arcW * 0.5, y: eyeY - 0.3),
                        control: CGPoint(x: cx, y: eyeY + arcW * 0.42)
                    )
                    ctx.stroke(arc, with: .color(spec.eyeGlow.opacity(0.45)), style: StrokeStyle(lineWidth: max(1.6, cw * 0.11), lineCap: .round))
                    ctx.stroke(arc, with: .color(.white.opacity(0.92)), style: StrokeStyle(lineWidth: max(1.0, cw * 0.065), lineCap: .round))
                }
            case .happyCompletedArc, .sereneSoftArc:
                let arcW = max(2.2, cw * 0.22)
                for dx in [-eyeDx, eyeDx] {
                    let cx = rect.midX + dx
                    var arc = Path()
                    arc.move(to: CGPoint(x: cx - arcW * 0.5, y: eyeY + 0.6))
                    arc.addQuadCurve(
                        to: CGPoint(x: cx + arcW * 0.5, y: eyeY + 0.6),
                        control: CGPoint(x: cx, y: eyeY - arcW * (spec.eyeStyle == .sereneSoftArc ? 0.30 : 0.45))
                    )
                    ctx.stroke(arc, with: .color(spec.eyeGlow.opacity(0.55)), style: StrokeStyle(lineWidth: max(1.8, cw * 0.12), lineCap: .round))
                    ctx.stroke(arc, with: .color(.white), style: StrokeStyle(lineWidth: max(1.1, cw * 0.07), lineCap: .round))
                }
            case .halfLidded:
                let eyeW = max(1.7, cw * 0.175)
                let eyeH = max(1.7, cw * 0.175)
                for dx in [-eyeDx, eyeDx] {
                    let haloR = CGRect(x: rect.midX + dx - eyeW * 1.1, y: eyeY - eyeH * 0.85, width: eyeW * 2.2, height: eyeH * 1.7)
                    ctx.fill(Path(ellipseIn: haloR), with: .color(spec.eyeGlow.opacity(0.32)))
                    let er = CGRect(x: rect.midX + dx - eyeW * 0.5, y: eyeY - eyeH * 0.35, width: eyeW, height: eyeH)
                    ctx.fill(Path(roundedRect: er, cornerRadius: eyeH * 0.45), with: .color(.white.opacity(0.92)))
                }
            case .wideAlertPill, .neutralPill, .focusedSlant, .voiceReactive, .tenseAlert:
                let eyeW = max(1.6, cw * (spec.eyeStyle == .wideAlertPill ? 0.175 : 0.165))
                let eyeH = max(2.2, cw * (spec.eyeStyle == .wideAlertPill ? 0.305 : (spec.eyeStyle == .tenseAlert || spec.eyeStyle == .focusedSlant ? 0.215 : 0.275)))
                for dx in [-eyeDx, eyeDx] {
                    let haloR = CGRect(x: rect.midX + dx - eyeW * 1.15, y: eyeY - eyeH * 0.82, width: eyeW * 2.3, height: eyeH * 1.64)
                    ctx.fill(Path(ellipseIn: haloR), with: .color(spec.eyeGlow.opacity(0.38)))
                    let er = CGRect(x: rect.midX + dx - eyeW * 0.5, y: eyeY - eyeH * 0.5, width: eyeW, height: eyeH)
                    ctx.fill(Path(roundedRect: er, cornerRadius: eyeW * 0.5), with: .color(.white))
                }
            }

            // Crisp chromatic glass rim light
            ctx.stroke(
                capsulePath,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.62), Color.white.opacity(0.18), spec.rimGlow.opacity(0.92)]),
                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                ),
                lineWidth: max(0.9, cw * 0.055)
            )
        }
        .frame(width: size, height: size)
        .background(
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: spec.rimGlow.opacity(0.42 + transitionGlowBoost * 0.34), location: 0.0),
                            .init(color: spec.secondaryLiquid.opacity(0.16 + transitionGlowBoost * 0.18), location: 0.52),
                            .init(color: Color.clear, location: 1.0)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 0.78
                    )
                )
                .frame(width: size * 1.56, height: size * 1.56)
                .allowsHitTesting(false)
        )
        .scaleEffect(transitionBounceScale)
        .onChange(of: state) { oldVal, newVal in
            guard oldVal != newVal else { return }
            badgeBounceTask?.cancel()
            withAnimation(.spring(response: 0.24, dampingFraction: 0.52)) {
                transitionBounceScale = 1.15
                transitionGlowBoost = 1.0
            }
            badgeBounceTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 220_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.34, dampingFraction: 0.74)) {
                    transitionBounceScale = 1.0
                    transitionGlowBoost = 0.0
                }
                badgeBounceTask = nil
            }
        }
        .onDisappear {
            badgeBounceTask?.cancel()
            badgeBounceTask = nil
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Full-Screen Pure-Black CORE Wink + Sparkle Star Launch Motion Graphic (120Hz ProMotion)

struct CoreLaunchMotionGraphicView: View {
    var state: CoreMascotState = .defaultState
    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var launchStartRef: TimeInterval = Date().timeIntervalSinceReferenceDate
    @State private var hasTriggeredFinish: Bool = false

    private let mascotHeight: CGFloat = 176
    private let totalDuration: TimeInterval = 1.92

    private func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let t = min(max((x - edge0) / max(edge1 - edge0, 0.0001), 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    private func smootherstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let t = min(max((x - edge0) / max(edge1 - edge0, 0.0001), 0.0), 1.0)
        return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
    }

    private func triggerFinishOnce() {
        guard !hasTriggeredFinish else { return }
        hasTriggeredFinish = true
        onFinished()
    }

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let elapsed: Double = reduceMotion
                ? 0.92
                : max(0.0, timeline.date.timeIntervalSinceReferenceDate - launchStartRef)

            // 1. Entrance (0.00s -> 0.44s) with soft elastic settle
            let enterP = smootherstep(0.0, 0.42, elapsed)
            let enterAlpha = smoothstep(0.0, 0.24, elapsed)
            let enterOvershoot = sin(min(elapsed / 0.48, 1.0) * .pi) * 0.032 * (1.0 - smoothstep(0.35, 0.55, elapsed))
            let enterScale = 0.80 + 0.20 * enterP + enterOvershoot
            let enterY = (1.0 - enterP) * 20.0

            // 2. Playful Wink (0.62s -> 1.18s)
            let winkIn = smootherstep(0.62, 0.74, elapsed)
            let winkOut = 1.0 - smootherstep(1.02, 1.18, elapsed)
            let winkProgress = reduceMotion ? 1.0 : min(winkIn, winkOut)

            // Cheeky head tilt, yaw & joyful micro-bounce coupled with liquid slosh inertia
            let anticipation = smootherstep(0.42, 0.64, elapsed) * (1.0 - smootherstep(1.16, 1.46, elapsed))
            let tiltDeg = anticipation * 3.0 + winkProgress * 4.2
            let yawDeg = anticipation * 8.5 + winkProgress * 4.0
            let winkBounceY = -winkProgress * 5.5
            let sloshDelta = max(0.0, elapsed - 0.62)
            let sloshImpulse = elapsed >= 0.62 ? (sin(sloshDelta * 10.5) * exp(-sloshDelta * 3.6) * 0.14) : 0.0

            // Subtle eye gaze following the launched sparkle star
            let starTrack = smootherstep(0.70, 0.92, elapsed) * (1.0 - smootherstep(1.24, 1.48, elapsed))
            let gaze = CGSize(width: CGFloat(starTrack * 4.2), height: CGFloat(-starTrack * 2.2))

            // 3. Cinematic Dissolve into App (1.56s -> 1.92s)
            let exitP = reduceMotion ? 0.0 : smootherstep(1.56, totalDuration, elapsed)
            let exitAlpha = 1.0 - exitP
            let backdropAlpha = reduceMotion ? 1.0 : (1.0 - smootherstep(1.60, totalDuration, elapsed))
            let exitScale = 1.0 + exitP * 0.07
            let launchSpec = CoreVisualSpec.spec(for: state)
            let starAccentA = launchSpec.eyeGlow
            let starAccentB = launchSpec.primaryLiquid

            ZStack {
                // Pure OLED pitch-black canvas matching `LaunchBlack.colorset` seamlessly (zero flash!)
                Color.black
                    .opacity(backdropAlpha)
                    .ignoresSafeArea()

                CoreMascotView(
                    state: state,
                    height: mascotHeight,
                    gazeOffset: gaze,
                    interactive: false,
                    rightEyeWinkProgress: winkProgress,
                    externalTiltDeg: tiltDeg,
                    externalYawDeg: yawDeg,
                    externalSloshImpulse: sloshImpulse,
                    forceDarkStudio: true,
                    externalTime: timeline.date.timeIntervalSinceReferenceDate
                )
                .scaleEffect(CGFloat(enterScale * exitScale))
                .offset(y: CGFloat(enterY + winkBounceY))
                .opacity(enterAlpha * exitAlpha)

                // Full-screen unclipped 120Hz sparkle star, comet ribbon & stardust burst
                Canvas { ctx, sz in
                    let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5 + CGFloat(enterY + winkBounceY))
                    let cw = mascotHeight * 0.60
                    let ch = mascotHeight

                    // Star launch origin right beside CORE's winking right eye
                    let startPt = CGPoint(
                        x: center.x + cw * 0.34,
                        y: center.y - ch * 0.165
                    )
                    let ctrlPt = CGPoint(
                        x: startPt.x + cw * 0.42,
                        y: startPt.y - ch * 0.52
                    )
                    let endPt = CGPoint(
                        x: startPt.x + cw * 0.96,
                        y: startPt.y - ch * 0.38
                    )

                    func bezierPt(_ t: Double) -> CGPoint {
                        let u = 1.0 - t
                        let bx = u * u * Double(startPt.x) + 2.0 * u * t * Double(ctrlPt.x) + t * t * Double(endPt.x)
                        let by = u * u * Double(startPt.y) + 2.0 * u * t * Double(ctrlPt.y) + t * t * Double(endPt.y)
                        return CGPoint(x: bx, y: by)
                    }

                    // Star flight timeline (0.72s -> 1.56s)
                    let starRaw = (elapsed - 0.72) / 0.84
                    guard starRaw > 0.0 && starRaw < 1.05 else { return }
                    let tFlight = min(max(starRaw, 0.0), 1.0)
                    let flightPosT = 1.0 - pow(1.0 - tFlight, 2.35)
                    let starPt = bezierPt(flightPosT)

                    ctx.blendMode = .plusLighter

                    // A. Origin wink flash ring (0.72s -> 1.04s)
                    let burstP = min(max((elapsed - 0.72) / 0.32, 0.0), 1.0)
                    if burstP > 0.0 && burstP < 1.0 {
                        let ringR = CGFloat(4.0 + burstP * 24.0)
                        let ringAlpha = (1.0 - burstP) * (1.0 - burstP) * 0.75 * exitAlpha
                        var ring = Path()
                        ring.addEllipse(in: CGRect(x: startPt.x - ringR, y: startPt.y - ringR, width: ringR * 2, height: ringR * 2))
                            ctx.stroke(
                                ring,
                                with: .color(starAccentA.opacity(ringAlpha)),
                                style: StrokeStyle(lineWidth: max(0.8, CGFloat(2.4 * (1.0 - burstP))))
                            )
                        }

                        // B. Shimmering curved comet tail behind the star
                        let tailHead = flightPosT
                        let tailLength = min(0.42, tailHead) * (1.0 - smoothstep(0.62, 1.0, tFlight))
                        let tailStart = max(0.0, tailHead - tailLength)
                        if tailLength > 0.02 {
                            var trail = Path()
                            let segs = 18
                            for i in 0...segs {
                                let frac = Double(i) / Double(segs)
                                let p = bezierPt(tailStart + frac * (tailHead - tailStart))
                                if i == 0 { trail.move(to: p) } else { trail.addLine(to: p) }
                            }
                            let tailAlpha = (1.0 - smoothstep(0.55, 1.0, tFlight)) * exitAlpha
                            ctx.stroke(
                                trail,
                                with: .linearGradient(
                                    Gradient(stops: [
                                        .init(color: Color.clear, location: 0.0),
                                        .init(color: starAccentB.opacity(0.32 * tailAlpha), location: 0.45),
                                        .init(color: starAccentA.opacity(0.75 * tailAlpha), location: 1.0)
                                    ]),
                                    startPoint: bezierPt(tailStart),
                                    endPoint: starPt
                                ),
                                style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                            )
                        }

                        // C. 7 delicate twinkling micro-stardust sparkles along the arc
                        let dustSpecs: [(Double, CGFloat, CGFloat, CGFloat, Double)] = [
                            (0.14, -7, 5, 3.4, 0.0),
                            (0.26, 6, -9, 2.8, 0.6),
                            (0.38, -9, -6, 3.8, 1.3),
                            (0.52, 8, 7, 2.5, 2.1),
                            (0.66, -5, -11, 3.2, 2.8),
                            (0.79, 10, -4, 2.6, 3.5),
                            (0.90, -4, 9, 2.2, 4.1)
                        ]
                        for (spawnFrac, offX, offY, maxSize, phase) in dustSpecs {
                            guard flightPosT >= spawnFrac else { continue }
                            let age = min(max((flightPosT - spawnFrac) / 0.55, 0.0), 1.0)
                            let alpha = sin(age * .pi) * (0.65 + 0.35 * sin(elapsed * 16.0 + phase)) * exitAlpha
                            guard alpha > 0.02 else { continue }
                            let base = bezierPt(spawnFrac)
                            let dp = CGPoint(
                                x: base.x + offX * CGFloat(age),
                                y: base.y + offY * CGFloat(age) - CGFloat(age * 9.0)
                            )
                            let szStar = maxSize * CGFloat(0.55 + 0.45 * sin(age * .pi))
                            let tint = (Int(phase) % 2 == 0) ? starAccentA : starAccentB
                            drawFourPointStar(
                                in: &ctx,
                                center: dp,
                                radius: szStar,
                                rotation: .degrees(phase * 25.0 + elapsed * 45.0),
                                glowColor: tint,
                                opacity: alpha
                            )
                        }

                        // D. Hero 4-Point Crystal Sparkle Star (`✦`)
                        let scalePop = smoothstep(0.0, 0.22, tFlight) * (1.26 - 0.24 * smoothstep(0.22, 0.62, tFlight))
                        let starFadeOut = 1.0 - smootherstep(0.68, 1.0, tFlight)
                        let twinkle = 0.90 + 0.14 * sin(elapsed * 22.0)
                        let starOpacity = min(1.0, smoothstep(0.0, 0.12, tFlight)) * starFadeOut * exitAlpha
                        let heroRadius = CGFloat(19.5 * scalePop * twinkle)

                        if starOpacity > 0.01 && heroRadius > 0.5 {
                            let bloomR = heroRadius * 2.5
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: starPt.x - bloomR, y: starPt.y - bloomR, width: bloomR * 2, height: bloomR * 2)),
                                with: .radialGradient(
                                    Gradient(stops: [
                                        .init(color: Color.white.opacity(0.62 * starOpacity), location: 0.0),
                                        .init(color: starAccentA.opacity(0.42 * starOpacity), location: 0.30),
                                        .init(color: starAccentB.opacity(0.18 * starOpacity), location: 0.62),
                                        .init(color: Color.clear, location: 1.0)
                                    ]),
                                    center: starPt,
                                    startRadius: 0,
                                    endRadius: bloomR
                                )
                            )

                            drawFourPointStar(
                                in: &ctx,
                                center: starPt,
                                radius: heroRadius * 0.54,
                                rotation: .degrees(45.0 + tFlight * 58.0),
                                glowColor: starAccentB,
                                opacity: starOpacity * 0.72
                            )

                            drawFourPointStar(
                                in: &ctx,
                                center: starPt,
                                radius: heroRadius,
                                rotation: .degrees(-18.0 + tFlight * 58.0),
                                glowColor: starAccentA,
                                opacity: starOpacity
                            )
                        }
                }
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            launchStartRef = Date().timeIntervalSinceReferenceDate
            let waitSec: TimeInterval = reduceMotion ? 0.72 : (totalDuration + 0.04)
            DispatchQueue.main.asyncAfter(deadline: .now() + waitSec) {
                triggerFinishOnce()
            }
        }
    }

    private func drawFourPointStar(
        in ctx: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        rotation: Angle,
        glowColor: Color,
        opacity: Double
    ) {
        let inner = radius * 0.22
        let ctrlR = inner * 0.58
        var star = Path()
        let firstAngle = -Double.pi / 2.0
        let firstPt = CGPoint(x: CGFloat(cos(firstAngle)) * radius, y: CGFloat(sin(firstAngle)) * radius)
        star.move(to: firstPt)
        for i in 1...8 {
            let idx = i % 8
            let prevAngle = (Double(i - 1) * .pi / 4.0) - (.pi / 2.0)
            let angle = (Double(i) * .pi / 4.0) - (.pi / 2.0)
            let midAngle = (prevAngle + angle) * 0.5
            let r = (idx % 2 == 0) ? radius : inner
            let pt = CGPoint(x: CGFloat(cos(angle)) * r, y: CGFloat(sin(angle)) * r)
            let ctrl = CGPoint(x: CGFloat(cos(midAngle)) * ctrlR, y: CGFloat(sin(midAngle)) * ctrlR)
            star.addQuadCurve(to: pt, control: ctrl)
        }
        star.closeSubpath()

        ctx.drawLayer { layer in
            layer.opacity = opacity
            layer.translateBy(x: center.x, y: center.y)
            layer.rotate(by: rotation)

            layer.drawLayer { halo in
                halo.addFilter(.blur(radius: max(1.5, radius * 0.28)))
                halo.fill(star, with: .color(glowColor.opacity(0.92)))
            }
            layer.fill(star, with: .color(Color.white))
        }
    }
}
