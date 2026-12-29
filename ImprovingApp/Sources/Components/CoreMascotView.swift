import SwiftUI
import UIKit

// MARK: - Shared AI Section Redesign Palette (Light & OLED Dark — Matches Home Redesign Aesthetic)

enum AiRedesignPalette {
    static var isDark: Bool { BevelColors.isDarkMode }

    // Surfaces
    static var canvas: Color { isDark ? Color(hex: 0x050607) : Color(hex: 0xEAEEF0) }
    static var card: Color { isDark ? Color(hex: 0x111316) : Color(hex: 0xF7F9FA) }
    static var cardBorder: Color { isDark ? Color.white.opacity(0.085) : Color.black.opacity(0.055) }
    static var cardShadow: Color { isDark ? Color.black.opacity(0.42) : Color.black.opacity(0.045) }
    static var nestedTile: Color { isDark ? Color(hex: 0x181B20) : Color(hex: 0xEEF2F4) }
    static var nestedBorder: Color { isDark ? Color.white.opacity(0.075) : Color.black.opacity(0.05) }
    static var trackFill: Color { isDark ? Color(hex: 0x14171C) : Color(hex: 0xE5EAEF) }
    static var divider: Color { isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.06) }

    // Typography
    static var textPrimary: Color { isDark ? Color(hex: 0xF3F5F7) : Color(hex: 0x151B1E) }
    static var textSecondary: Color { isDark ? Color(hex: 0x9199A3) : Color(hex: 0x5B666D) }
    static var textMuted: Color { isDark ? Color(hex: 0x676F79) : Color(hex: 0x89949B) }

    // Semantic Accents
    static var primaryAccent: Color { isDark ? Color(hex: 0x6BA3F4) : Color(hex: 0x3D5B7A) }
    static var primaryAccentOnSolid: Color { isDark ? Color(hex: 0x07101C) : Color.white }
    static var bluePillBg: Color { isDark ? Color(hex: 0x162233) : Color(hex: 0xDFE8F0) }
    static var bluePillFg: Color { isDark ? Color(hex: 0x79AEF8) : Color(hex: 0x3D5B7A) }

    static var activeGreen: Color { isDark ? Color(hex: 0x5BC47D) : Color(hex: 0x355C45) }
    static var activeGreenOnSolid: Color { isDark ? Color(hex: 0x07160D) : Color.white }
    static var emeraldPillBg: Color { isDark ? Color(hex: 0x142A1F) : Color(hex: 0xDDEBE2) }
    static var emeraldPillFg: Color { isDark ? Color(hex: 0x5BC47D) : Color(hex: 0x355C45) }

    static var amberPillBg: Color { isDark ? Color(hex: 0x2F2317) : Color(hex: 0xEFE3D5) }
    static var amberPillFg: Color { isDark ? Color(hex: 0xE5A058) : Color(hex: 0x9F642B) }

    static var coralAccent: Color { isDark ? Color(hex: 0xDC6B6B) : Color(hex: 0xA84A4A) }
    static var coralPillBg: Color { isDark ? Color(hex: 0x331B1C) : Color(hex: 0xF1DFDF) }
    static var coralPillFg: Color { isDark ? Color(hex: 0xE27978) : Color(hex: 0xA84A4A) }

    static var neutralPillBg: Color { isDark ? Color(hex: 0x1E2228) : Color(hex: 0xE7ECEF) }
}

struct AiSurfaceCard<Content: View>: View {
    var cornerRadius: CGFloat = 22
    var borderColor: Color? = nil
    var borderWidth: CGFloat = 0.9
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AiRedesignPalette.card)
                    .shadow(color: AiRedesignPalette.cardShadow, radius: 10, x: 0, y: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(borderColor ?? AiRedesignPalette.cardBorder, lineWidth: borderWidth)
            )
    }
}

struct AiCircleIconButton: View {
    let systemName: String
    var size: CGFloat = 40
    var iconSize: CGFloat = 15
    var foreground: Color = AiRedesignPalette.textPrimary
    var fill: Color? = nil
    var border: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundColor(foreground)
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(fill ?? AiRedesignPalette.card)
                        .shadow(color: AiRedesignPalette.cardShadow, radius: 6, x: 0, y: 2)
                )
                .overlay(
                    Circle()
                        .strokeBorder(border ?? AiRedesignPalette.cardBorder, lineWidth: 0.9)
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - CORE Biometric Mascot State Model (7 Real-Data Physiological & AI States)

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

    /// Resolves the live physiological & AI state from real biometrics and interaction context.
    static func resolve(
        recoveryPct: Int?,
        hasRecoveryData: Bool,
        isThinking: Bool,
        isVoiceCall: Bool = false,
        justCompletedGoal: Bool = false,
        hourOfDay: Int = Calendar.current.component(.hour, from: Date())
    ) -> CoreMascotState {
        if isVoiceCall { return .voiceCall }
        if isThinking { return .analyzing }
        if justCompletedGoal { return .goalCompleted }
        if hourOfDay >= 23 || hourOfDay < 6 {
            return .restSleep
        }
        if hasRecoveryData, let rec = recoveryPct {
            if rec >= 80 { return .highEnergy }
            if rec < 50 { return .fatigue }
            return .defaultState
        }
        return .defaultState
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
        }
    }
}

// MARK: - CORE Visual Physics Parameters

private struct CoreVisualSpec {
    var fillFraction: Double
    var primaryLiquid: Color
    var secondaryLiquid: Color
    var causticTint: Color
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
    }

    static func spec(for state: CoreMascotState, isAssistantSpeaking: Bool = false) -> CoreVisualSpec {
        switch state {
        case .defaultState:
            return CoreVisualSpec(
                fillFraction: 0.57,
                primaryLiquid: Color(hex: 0x2CE68B),
                secondaryLiquid: Color(hex: 0x16C8F0),
                causticTint: Color(hex: 0x8CFFE6),
                rimGlow: Color(hex: 0x26D9B8),
                waveAmp: 0.048,
                waveSpeed: 1.55,
                floatAmp: 4.5,
                floatSpeed: 1.35,
                baseYOffset: 0.0,
                baseTiltDeg: 0.0,
                bubbleCount: 14,
                eyeGlow: Color(hex: 0x7CEBFF),
                vortexStrength: 0.0,
                eyeStyle: .neutralPill
            )
        case .highEnergy:
            return CoreVisualSpec(
                fillFraction: 0.78,
                primaryLiquid: Color(hex: 0x34FF8A),
                secondaryLiquid: Color(hex: 0x17E3B2),
                causticTint: Color(hex: 0xB8FFDF),
                rimGlow: Color(hex: 0x35F29A),
                waveAmp: 0.056,
                waveSpeed: 2.15,
                floatAmp: 6.2,
                floatSpeed: 1.95,
                baseYOffset: -5.0,
                baseTiltDeg: 0.0,
                bubbleCount: 24,
                eyeGlow: Color(hex: 0x89FFEE),
                vortexStrength: 0.0,
                eyeStyle: .wideAlertPill
            )
        case .restSleep:
            return CoreVisualSpec(
                fillFraction: 0.45,
                primaryLiquid: Color(hex: 0x1E4B8F),
                secondaryLiquid: Color(hex: 0x2E79C2),
                causticTint: Color(hex: 0x74B7F5),
                rimGlow: Color(hex: 0x3A82D4),
                waveAmp: 0.020,
                waveSpeed: 0.65,
                floatAmp: 2.2,
                floatSpeed: 0.65,
                baseYOffset: 2.0,
                baseTiltDeg: 0.0,
                bubbleCount: 5,
                eyeGlow: Color(hex: 0x7CB8FF),
                vortexStrength: 0.0,
                eyeStyle: .closedRestArc
            )
        case .analyzing:
            return CoreVisualSpec(
                fillFraction: 0.56,
                primaryLiquid: Color(hex: 0x1CD8A0),
                secondaryLiquid: Color(hex: 0x14B8EC),
                causticTint: Color(hex: 0x9BFFFA),
                rimGlow: Color(hex: 0x22D3EE),
                waveAmp: 0.052,
                waveSpeed: 2.6,
                floatAmp: 3.4,
                floatSpeed: 2.1,
                baseYOffset: -1.5,
                baseTiltDeg: 0.0,
                bubbleCount: 18,
                eyeGlow: Color(hex: 0x7CEBFF),
                vortexStrength: 1.0,
                eyeStyle: .focusedSlant
            )
        case .fatigue:
            return CoreVisualSpec(
                fillFraction: 0.29,
                primaryLiquid: Color(hex: 0xD68D40),
                secondaryLiquid: Color(hex: 0x5B7694),
                causticTint: Color(hex: 0xF5C37F),
                rimGlow: Color(hex: 0xCE8946),
                waveAmp: 0.022,
                waveSpeed: 0.72,
                floatAmp: 2.0,
                floatSpeed: 0.75,
                baseYOffset: 6.5,
                baseTiltDeg: -2.6,
                bubbleCount: 6,
                eyeGlow: Color(hex: 0xB8D4E8),
                vortexStrength: 0.0,
                eyeStyle: .halfLidded
            )
        case .voiceCall:
            return CoreVisualSpec(
                fillFraction: 0.58,
                primaryLiquid: isAssistantSpeaking ? Color(hex: 0x2CE68B) : Color(hex: 0x26B5F2),
                secondaryLiquid: isAssistantSpeaking ? Color(hex: 0x1AD0E8) : Color(hex: 0x29DFB4),
                causticTint: Color(hex: 0xA8FFF4),
                rimGlow: isAssistantSpeaking ? Color(hex: 0x2AE3A6) : Color(hex: 0x38C6FA),
                waveAmp: 0.055,
                waveSpeed: 2.4,
                floatAmp: 4.0,
                floatSpeed: 1.6,
                baseYOffset: 0.0,
                baseTiltDeg: 0.0,
                bubbleCount: 18,
                eyeGlow: Color(hex: 0x86F0FF),
                vortexStrength: 0.0,
                eyeStyle: .voiceReactive
            )
        case .goalCompleted:
            return CoreVisualSpec(
                fillFraction: 0.72,
                primaryLiquid: Color(hex: 0x3BF595),
                secondaryLiquid: Color(hex: 0x24DFCE),
                causticTint: Color(hex: 0xD4FFE8),
                rimGlow: Color(hex: 0x3EF29B),
                waveAmp: 0.062,
                waveSpeed: 2.45,
                floatAmp: 5.5,
                floatSpeed: 2.2,
                baseYOffset: -6.0,
                baseTiltDeg: 0.0,
                bubbleCount: 28,
                eyeGlow: Color(hex: 0x99FFF0),
                vortexStrength: 0.0,
                eyeStyle: .happyCompletedArc
            )
        }
    }
}

// MARK: - CORE Full Interactive Smoked-Glass Capsule Mascot (60fps Canvas + Fluid Physics)

struct CoreMascotView: View {
    let state: CoreMascotState
    var height: CGFloat = 152
    /// Real-time audio amplitude [0...1] used during `.voiceCall` mode.
    var audioLevel: Double = 0.0
    /// Distinguishes AI speaking vs user listening tint during `.voiceCall`.
    var isAssistantSpeaking: Bool = false
    /// Subtle eye tracking offset (e.g. looking downward toward composer when typing).
    var gazeOffset: CGSize = .zero
    /// Enables interactive tap splash, elastic bounce & brief eye acknowledgement.
    var interactive: Bool = true
    var onTap: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var previousState: CoreMascotState? = nil
    @State private var stateTransitionStart: TimeInterval = 0
    @State private var tapImpulseTime: TimeInterval = -10.0
    @State private var tapDirection: Double = 1.0

    private var capsuleWidth: CGFloat { height * 0.605 }

    var body: some View {
        let isDark = BevelColors.isDarkMode || colorScheme == .dark
        let animPaused = reduceMotion

        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: animPaused)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let t = animPaused ? 1.25 : now
            let transElapsed = now - stateTransitionStart
            let rawP = previousState == nil ? 1.0 : min(max(transElapsed / 0.55, 0.0), 1.0)
            let blendP = rawP * rawP * (3.0 - 2.0 * rawP)

            let targetSpec = CoreVisualSpec.spec(for: state, isAssistantSpeaking: isAssistantSpeaking)
            let prevSpec = previousState.map { CoreVisualSpec.spec(for: $0, isAssistantSpeaking: isAssistantSpeaking) } ?? targetSpec

            let fill = lerpDouble(prevSpec.fillFraction, targetSpec.fillFraction, blendP)
            let primaryLiquid = Color.lerp(prevSpec.primaryLiquid, targetSpec.primaryLiquid, t: blendP)
            let secondaryLiquid = Color.lerp(prevSpec.secondaryLiquid, targetSpec.secondaryLiquid, t: blendP)
            let causticTint = Color.lerp(prevSpec.causticTint, targetSpec.causticTint, t: blendP)
            let rimGlow = Color.lerp(prevSpec.rimGlow, targetSpec.rimGlow, t: blendP)
            let eyeGlow = Color.lerp(prevSpec.eyeGlow, targetSpec.eyeGlow, t: blendP)
            let vortexStrength = lerpDouble(prevSpec.vortexStrength, targetSpec.vortexStrength, blendP)
            let waveAmp = lerpDouble(prevSpec.waveAmp, targetSpec.waveAmp, blendP)
            let waveSpeed = lerpDouble(prevSpec.waveSpeed, targetSpec.waveSpeed, blendP)
            let floatAmp = lerpDouble(prevSpec.floatAmp, targetSpec.floatAmp, blendP)
            let floatSpeed = lerpDouble(prevSpec.floatSpeed, targetSpec.floatSpeed, blendP)
            let baseY = lerpDouble(prevSpec.baseYOffset, targetSpec.baseYOffset, blendP)
            let baseTilt = lerpDouble(prevSpec.baseTiltDeg, targetSpec.baseTiltDeg, blendP)

            // Tap physics: damped slosh + elastic micro-bounce + brief friendly eye reaction
            let tapElapsed = max(0.0, now - tapImpulseTime)
            let tapActive = tapElapsed < 1.35 && tapImpulseTime > 0
            let sloshDamp = tapActive ? exp(-tapElapsed * 3.6) : 0.0
            let sloshAngle = sloshDamp * sin(tapElapsed * 14.5) * 0.22 * tapDirection
            let sloshWaveBoost = sloshDamp * 0.055
            let tapBounceY = tapActive ? (-sin(min(tapElapsed, 0.55) * .pi / 0.55) * 7.5 * exp(-tapElapsed * 2.4)) : 0.0
            let tapScaleX = tapActive ? (1.0 + sin(tapElapsed * 18.0) * 0.045 * exp(-tapElapsed * 5.2)) : 1.0
            let tapScaleY = tapActive ? (1.0 - sin(tapElapsed * 18.0) * 0.045 * exp(-tapElapsed * 5.2)) : 1.0
            let tapHappyGesture = tapActive && tapElapsed < 0.52

            // Levitation & breathing motion
            let clampedAudio = min(max(audioLevel, 0.0), 1.0)
            let levitationY = animPaused ? 0.0 : (sin(t * floatSpeed) * floatAmp + baseY + tapBounceY)
            let swayDeg = animPaused ? baseTilt : (baseTilt + sin(t * floatSpeed * 0.65) * (state == .restSleep ? 0.45 : 1.25) + sloshAngle * 18.0)
            let breathScale: Double = {
                if animPaused { return 1.0 }
                if state == .restSleep { return 1.0 + sin(t * 0.85) * 0.018 }
                if state == .highEnergy { return 1.0 + sin(t * 2.8) * 0.014 }
                if state == .voiceCall { return 1.0 + clampedAudio * 0.032 }
                return 1.0
            }()

            // Organic non-mechanical blink every 3.4 - 5.8s
            let blinkOpenness = computeOrganicBlinkOpenness(time: t, state: state, paused: animPaused)

            Canvas { ctx, canvasSize in
                let cw = capsuleWidth
                let ch = height
                let cx = canvasSize.width * 0.5
                let cy = canvasSize.height * 0.5
                let capsuleRect = CGRect(x: cx - cw * 0.5, y: cy - ch * 0.5, width: cw, height: ch)
                let capsulePath = Path(roundedRect: capsuleRect, cornerRadius: cw * 0.5)

                // 1. Diffuse ambient aura behind capsule (no box, blends naturally into background)
                let auraAlpha = isDark
                    ? (state == .highEnergy ? 0.36 : (state == .restSleep ? 0.17 : 0.27)) + clampedAudio * 0.16
                    : (state == .highEnergy ? 0.22 : (state == .restSleep ? 0.11 : 0.17)) + clampedAudio * 0.10
                let auraCenter = CGPoint(x: cx, y: cy + ch * 0.14)
                let auraRadius = max(cw, ch) * CGFloat(0.78 + clampedAudio * 0.12)
                ctx.drawLayer { layer in
                    layer.addFilter(.blur(radius: cw * 0.28))
                    let auraGrad = Gradient(colors: [
                        rimGlow.opacity(auraAlpha),
                        secondaryLiquid.opacity(auraAlpha * 0.52),
                        Color.clear
                    ])
                    layer.fill(
                        Path(ellipseIn: CGRect(
                            x: auraCenter.x - auraRadius,
                            y: auraCenter.y - auraRadius * 0.92,
                            width: auraRadius * 2.0,
                            height: auraRadius * 1.84
                        )),
                        with: .radialGradient(auraGrad, center: auraCenter, startRadius: 4, endRadius: auraRadius)
                    )
                }

                // Soft grounded elevation shadow in Light Mode so smoked glass floats cleanly
                if !isDark {
                    ctx.drawLayer { shadowLayer in
                        shadowLayer.addFilter(.blur(radius: cw * 0.16))
                        shadowLayer.fill(
                            Path(roundedRect: capsuleRect.offsetBy(dx: 0, dy: ch * 0.045), cornerRadius: cw * 0.5),
                            with: .color(Color.black.opacity(0.14))
                        )
                    }
                }

                // 2. Smoked obsidian glass body base
                let glassBaseGrad = Gradient(colors: [
                    Color(hex: isDark ? 0x161D24 : 0x202A34, alpha: 0.94),
                    Color(hex: isDark ? 0x0C1117 : 0x151D26, alpha: 0.96),
                    Color(hex: isDark ? 0x070B10 : 0x0F151C, alpha: 0.98)
                ])
                ctx.fill(
                    capsulePath,
                    with: .linearGradient(
                        glassBaseGrad,
                        startPoint: CGPoint(x: capsuleRect.minX, y: capsuleRect.minY),
                        endPoint: CGPoint(x: capsuleRect.maxX, y: capsuleRect.maxY)
                    )
                )

                // 3. Inner recessed glass cavity (clipped for fluid + caustics + bubbles + reflections)
                let wallInset = max(2.2, cw * 0.042)
                let innerRect = capsuleRect.insetBy(dx: wallInset, dy: wallInset)
                let innerPath = Path(roundedRect: innerRect, cornerRadius: innerRect.width * 0.5)

                ctx.drawLayer { innerCtx in
                    innerCtx.clip(to: innerPath)

                    // Subtle top-dome internal fluid color reflection (matches reference dome shimmer!)
                    let domeGlowRect = CGRect(
                        x: innerRect.minX + innerRect.width * 0.14,
                        y: innerRect.minY + innerRect.height * 0.04,
                        width: innerRect.width * 0.72,
                        height: innerRect.height * 0.22
                    )
                    innerCtx.drawLayer { domeLayer in
                        domeLayer.addFilter(.blur(radius: cw * 0.09))
                        domeLayer.fill(
                            Path(ellipseIn: domeGlowRect),
                            with: .radialGradient(
                                Gradient(colors: [
                                    primaryLiquid.opacity(state == .restSleep ? 0.12 : 0.22),
                                    secondaryLiquid.opacity(0.06),
                                    Color.clear
                                ]),
                                center: CGPoint(x: domeGlowRect.midX, y: domeGlowRect.midY),
                                startRadius: 2,
                                endRadius: domeGlowRect.width * 0.58
                            )
                        )
                    }

                    // Effective fill level (boosted slightly by live voice amplitude)
                    let dynamicFill = min(max(fill + (state == .voiceCall ? clampedAudio * 0.11 : 0.0), 0.18), 0.86)
                    let surfaceBaseY = innerRect.maxY - innerRect.height * CGFloat(dynamicFill)
                    let ampPx = innerRect.height * CGFloat(waveAmp + sloshWaveBoost + (state == .voiceCall ? clampedAudio * 0.065 : 0.0))

                    // Back wave layer (3D meniscus depth)
                    let backWavePath = buildFluidWavePath(
                        in: innerRect,
                        baseY: surfaceBaseY - ampPx * 0.24,
                        amplitude: ampPx * 0.75,
                        time: t * waveSpeed + 1.9,
                        sloshSlope: sloshAngle * 0.7,
                        audioEnergy: state == .voiceCall ? clampedAudio : 0.0,
                        isBackLayer: true
                    )
                    innerCtx.fill(
                        backWavePath,
                        with: .linearGradient(
                            Gradient(colors: [
                                secondaryLiquid.opacity(0.42),
                                primaryLiquid.opacity(0.28),
                                Color(hex: 0x050C12, alpha: 0.75)
                            ]),
                            startPoint: CGPoint(x: innerRect.minX, y: surfaceBaseY - ampPx),
                            endPoint: CGPoint(x: innerRect.maxX, y: innerRect.maxY)
                        )
                    )

                    // Front primary bioluminescent fluid body
                    let frontWavePath = buildFluidWavePath(
                        in: innerRect,
                        baseY: surfaceBaseY,
                        amplitude: ampPx,
                        time: t * waveSpeed,
                        sloshSlope: sloshAngle,
                        audioEnergy: state == .voiceCall ? clampedAudio : 0.0,
                        isBackLayer: false
                    )
                    innerCtx.fill(
                        frontWavePath,
                        with: .linearGradient(
                            Gradient(colors: [
                                primaryLiquid.opacity(0.92),
                                secondaryLiquid.opacity(0.88),
                                primaryLiquid.opacity(0.72)
                            ]),
                            startPoint: CGPoint(x: innerRect.minX, y: surfaceBaseY),
                            endPoint: CGPoint(x: innerRect.maxX, y: innerRect.maxY)
                        )
                    )

                    // Internal depth shading & bioluminescent caustics clipped to front fluid
                    innerCtx.drawLayer { fluidCtx in
                        fluidCtx.clip(to: frontWavePath)

                        // Deep translucent core pocket for dimensional richness
                        fluidCtx.fill(
                            Path(innerRect),
                            with: .radialGradient(
                                Gradient(colors: [
                                    Color.black.opacity(0.30),
                                    Color.clear,
                                    rimGlow.opacity(0.32)
                                ]),
                                center: CGPoint(x: innerRect.midX, y: surfaceBaseY + innerRect.height * 0.16),
                                startRadius: innerRect.width * 0.08,
                                endRadius: innerRect.width * 0.72
                            )
                        )

                        // Organic luminous caustic ribbons (drifting inside fluid)
                        fluidCtx.blendMode = .plusLighter
                        drawBioluminescentCaustics(
                            in: &fluidCtx,
                            rect: innerRect,
                            surfaceY: surfaceBaseY,
                            time: t,
                            primary: primaryLiquid,
                            secondary: secondaryLiquid,
                            caustic: causticTint,
                            intensity: state == .restSleep ? 0.34 : (state == .highEnergy ? 0.78 : 0.62)
                        )

                        // Analyzing swirling vortex core (matches reference bottom-right ANALYZING!)
                        if vortexStrength > 0.02 {
                            drawSwirlingVortex(
                                in: &fluidCtx,
                                rect: innerRect,
                                surfaceY: surfaceBaseY,
                                time: t,
                                primary: primaryLiquid,
                                caustic: causticTint,
                                strength: vortexStrength
                            )
                        }

                        // Voice call organic audio-equalizer internal energy columns
                        if state == .voiceCall {
                            drawVoiceEqualizerGlow(
                                in: &fluidCtx,
                                rect: innerRect,
                                surfaceY: surfaceBaseY,
                                time: t,
                                energy: clampedAudio,
                                tint: causticTint
                            )
                        }

                        // Suspended micro-bubbles & effervescence particles
                        let extraTapBubbles = tapActive ? 10 : 0
                        drawSuspendedBubbles(
                            in: &fluidCtx,
                            rect: innerRect,
                            surfaceY: surfaceBaseY,
                            time: t,
                            count: targetSpec.bubbleCount + extraTapBubbles,
                            speedMul: (state == .highEnergy || state == .goalCompleted || tapActive) ? 1.85 : (state == .restSleep ? 0.35 : 0.95),
                            tint: causticTint
                        )
                    }

                    // Bright luminous meniscus crest along front wave surface
                    let crestPath = buildWaveCrestPath(
                        in: innerRect,
                        baseY: surfaceBaseY,
                        amplitude: ampPx,
                        time: t * waveSpeed,
                        sloshSlope: sloshAngle,
                        audioEnergy: state == .voiceCall ? clampedAudio : 0.0
                    )
                    innerCtx.stroke(
                        crestPath,
                        with: .linearGradient(
                            Gradient(colors: [
                                causticTint.opacity(0.35),
                                Color.white.opacity(state == .restSleep ? 0.42 : 0.85),
                                causticTint.opacity(0.75),
                                Color.white.opacity(0.35)
                            ]),
                            startPoint: CGPoint(x: innerRect.minX, y: surfaceBaseY),
                            endPoint: CGPoint(x: innerRect.maxX, y: surfaceBaseY)
                        ),
                        style: StrokeStyle(lineWidth: max(1.3, cw * 0.022), lineCap: .round, lineJoin: .round)
                    )

                    // Inner lower wall illumination from the fluid
                    innerCtx.stroke(
                        innerPath,
                        with: .linearGradient(
                            Gradient(colors: [
                                Color.clear,
                                Color.clear,
                                rimGlow.opacity(0.45),
                                causticTint.opacity(0.62)
                            ]),
                            startPoint: CGPoint(x: innerRect.midX, y: innerRect.minY),
                            endPoint: CGPoint(x: innerRect.midX, y: innerRect.maxY)
                        ),
                        lineWidth: max(2.2, cw * 0.045)
                    )
                }

                // 4. Expressive Luminous Pure-White Eyes with Soft Cool-Cyan Halo
                let clampedGaze = CGSize(
                    width: min(max(gazeOffset.width, -cw * 0.075), cw * 0.075),
                    height: min(max(gazeOffset.height, -ch * 0.035), ch * 0.048)
                )
                let effectiveEyeStyle: CoreVisualSpec.EyeStyle = tapHappyGesture ? .happyCompletedArc : targetSpec.eyeStyle
                drawCoreEyes(
                    in: &ctx,
                    capsuleRect: capsuleRect,
                    eyeStyle: effectiveEyeStyle,
                    blinkOpenness: blinkOpenness,
                    eyeGlow: eyeGlow,
                    gazeOffset: clampedGaze,
                    audioEnergy: state == .voiceCall ? clampedAudio : 0.0,
                    time: t
                )

                // 5. Smoked Glass Reflections & Optics (above interior)
                // Upper curved dome specular crescent
                let domeSpecRect = CGRect(
                    x: capsuleRect.minX + cw * 0.14,
                    y: capsuleRect.minY + cw * 0.06,
                    width: cw * 0.72,
                    height: cw * 0.42
                )
                ctx.fill(
                    Path(ellipseIn: domeSpecRect),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.white.opacity(0.34),
                            Color.white.opacity(0.11),
                            Color.clear
                        ]),
                        startPoint: CGPoint(x: domeSpecRect.midX, y: domeSpecRect.minY),
                        endPoint: CGPoint(x: domeSpecRect.midX, y: domeSpecRect.maxY)
                    )
                )

                // Left vertical glass edge specular streak
                var leftStreak = Path()
                leftStreak.move(to: CGPoint(x: capsuleRect.minX + cw * 0.105, y: capsuleRect.minY + ch * 0.24))
                leftStreak.addLine(to: CGPoint(x: capsuleRect.minX + cw * 0.105, y: capsuleRect.maxY - ch * 0.24))
                ctx.stroke(
                    leftStreak,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.clear,
                            Color.white.opacity(0.24),
                            Color.white.opacity(0.08),
                            Color.clear
                        ]),
                        startPoint: CGPoint(x: 0, y: capsuleRect.minY + ch * 0.22),
                        endPoint: CGPoint(x: 0, y: capsuleRect.maxY - ch * 0.22)
                    ),
                    style: StrokeStyle(lineWidth: max(1.6, cw * 0.036), lineCap: .round)
                )

                // Right delicate vertical glass catchlight
                var rightStreak = Path()
                rightStreak.move(to: CGPoint(x: capsuleRect.maxX - cw * 0.10, y: capsuleRect.minY + ch * 0.28))
                rightStreak.addLine(to: CGPoint(x: capsuleRect.maxX - cw * 0.10, y: capsuleRect.maxY - ch * 0.26))
                ctx.stroke(
                    rightStreak,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.clear,
                            Color.white.opacity(0.16),
                            rimGlow.opacity(0.28),
                            Color.clear
                        ]),
                        startPoint: CGPoint(x: 0, y: capsuleRect.minY + ch * 0.26),
                        endPoint: CGPoint(x: 0, y: capsuleRect.maxY - ch * 0.24)
                    ),
                    style: StrokeStyle(lineWidth: max(1.2, cw * 0.022), lineCap: .round)
                )

                // Crisp Outer Rim Light inheriting interior fluid color
                ctx.stroke(
                    capsulePath,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.white.opacity(0.46),
                            Color.white.opacity(0.16),
                            rimGlow.opacity(0.55),
                            rimGlow.opacity(0.88)
                        ]),
                        startPoint: CGPoint(x: capsuleRect.midX, y: capsuleRect.minY),
                        endPoint: CGPoint(x: capsuleRect.midX, y: capsuleRect.maxY)
                    ),
                    lineWidth: max(1.25, cw * 0.019)
                )
            }
            .frame(width: capsuleWidth * 1.65, height: height * 1.32)
            .scaleEffect(x: CGFloat(breathScale * tapScaleX), y: CGFloat(breathScale * tapScaleY))
            .rotationEffect(.degrees(swayDeg))
            .offset(y: CGFloat(levitationY))
            .contentShape(Capsule())
            .onTapGesture {
                guard interactive else { return }
                AppHaptics.lightImpact()
                tapDirection = -tapDirection
                tapImpulseTime = Date().timeIntervalSinceReferenceDate
                onTap?()
            }
            .accessibilityLabel(state.accessibilityDescription)
        }
        .onChange(of: state) { oldVal, newVal in
            guard oldVal != newVal else { return }
            previousState = oldVal
            stateTransitionStart = Date().timeIntervalSinceReferenceDate
            if newVal == .goalCompleted {
                tapImpulseTime = Date().timeIntervalSinceReferenceDate
            }
        }
    }

    // MARK: - Procedural Fluid & Optical Helpers

    private func lerpDouble(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    private func computeOrganicBlinkOpenness(time: TimeInterval, state: CoreMascotState, paused: Bool) -> Double {
        if paused || state == .restSleep || state == .goalCompleted { return 1.0 }
        let cyclePeriod: Double = (state == .fatigue) ? 5.6 : 4.35
        let cycleIdx = floor(time / cyclePeriod)
        let local = time - cycleIdx * cyclePeriod
        // Pseudo-random phase jitter inside each cycle so blinking never feels robotic
        let jitter = (sin(cycleIdx * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1.0)
        let blinkStart = 1.6 + abs(jitter) * 1.8
        let blinkDuration: Double = (state == .fatigue) ? 0.24 : 0.16
        if local >= blinkStart && local <= blinkStart + blinkDuration {
            let p = (local - blinkStart) / blinkDuration
            return max(0.08, abs(cos(p * .pi)))
        }
        return 1.0
    }

    private func buildFluidWavePath(
        in rect: CGRect,
        baseY: CGFloat,
        amplitude: CGFloat,
        time: Double,
        sloshSlope: Double,
        audioEnergy: Double,
        isBackLayer: Bool
    ) -> Path {
        var path = Path()
        let steps = 36
        let stepW = rect.width / CGFloat(steps)
        let phaseShift = isBackLayer ? 2.15 : 0.0

        for i in 0...steps {
            let u = Double(i) / Double(steps)
            let x = rect.minX + CGFloat(i) * stepW
            let primaryWave = sin(u * .pi * 2.15 + time + phaseShift) * Double(amplitude)
            let secondaryWave = cos(u * .pi * 4.1 - time * 1.35 + phaseShift) * Double(amplitude) * 0.34
            let audioRipple = audioEnergy > 0.02
                ? sin(u * .pi * 7.0 + time * 4.8) * Double(amplitude) * 0.65 * audioEnergy
                : 0.0
            let sloshDelta = (u - 0.5) * Double(rect.width) * sloshSlope
            let y = baseY + CGFloat(primaryWave + secondaryWave + audioRipple + sloshDelta)
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY + 4))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY + 4))
        path.closeSubpath()
        return path
    }

    private func buildWaveCrestPath(
        in rect: CGRect,
        baseY: CGFloat,
        amplitude: CGFloat,
        time: Double,
        sloshSlope: Double,
        audioEnergy: Double
    ) -> Path {
        var path = Path()
        let steps = 36
        let stepW = rect.width / CGFloat(steps)
        for i in 0...steps {
            let u = Double(i) / Double(steps)
            let x = rect.minX + CGFloat(i) * stepW
            let primaryWave = sin(u * .pi * 2.15 + time) * Double(amplitude)
            let secondaryWave = cos(u * .pi * 4.1 - time * 1.35) * Double(amplitude) * 0.34
            let audioRipple = audioEnergy > 0.02
                ? sin(u * .pi * 7.0 + time * 4.8) * Double(amplitude) * 0.65 * audioEnergy
                : 0.0
            let sloshDelta = (u - 0.5) * Double(rect.width) * sloshSlope
            let y = baseY + CGFloat(primaryWave + secondaryWave + audioRipple + sloshDelta)
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }

    private func drawBioluminescentCaustics(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        surfaceY: CGFloat,
        time: Double,
        primary: Color,
        secondary: Color,
        caustic: Color,
        intensity: Double
    ) {
        let fluidH = max(20, rect.maxY - surfaceY)
        // Soft glowing volumetric light pools inside fluid
        let centers: [(CGFloat, CGFloat, Color)] = [
            (0.28 + CGFloat(sin(time * 0.72) * 0.12), 0.42 + CGFloat(cos(time * 0.58) * 0.10), primary),
            (0.72 + CGFloat(cos(time * 0.65) * 0.11), 0.64 + CGFloat(sin(time * 0.80) * 0.11), secondary),
            (0.50 + CGFloat(sin(time * 0.92 + 1.4) * 0.14), 0.78 + CGFloat(cos(time * 0.50) * 0.08), caustic)
        ]
        for (fx, fy, col) in centers {
            let pt = CGPoint(x: rect.minX + rect.width * fx, y: surfaceY + fluidH * fy)
            let rad = rect.width * 0.46
            ctx.fill(
                Path(ellipseIn: CGRect(x: pt.x - rad, y: pt.y - rad * 0.8, width: rad * 2, height: rad * 1.6)),
                with: .radialGradient(
                    Gradient(colors: [col.opacity(intensity * 0.55), col.opacity(intensity * 0.14), Color.clear]),
                    center: pt,
                    startRadius: 2,
                    endRadius: rad
                )
            )
        }

        // Flowing organic caustic filaments
        for idx in 0..<2 {
            let phase = time * (idx == 0 ? 0.85 : -0.70) + Double(idx) * 2.4
            let y1 = surfaceY + fluidH * (idx == 0 ? 0.34 : 0.62)
            var ribbon = Path()
            ribbon.move(to: CGPoint(x: rect.minX - 6, y: y1 + CGFloat(sin(phase) * 10)))
            ribbon.addCurve(
                to: CGPoint(x: rect.maxX + 6, y: y1 + CGFloat(cos(phase * 1.2) * 11)),
                control1: CGPoint(x: rect.minX + rect.width * 0.35, y: y1 - CGFloat(cos(phase) * 18)),
                control2: CGPoint(x: rect.minX + rect.width * 0.68, y: y1 + CGFloat(sin(phase * 0.9) * 18))
            )
            ctx.stroke(
                ribbon,
                with: .color(caustic.opacity(intensity * 0.36)),
                style: StrokeStyle(lineWidth: max(2.0, rect.width * 0.055), lineCap: .round)
            )
        }
    }

    private func drawSwirlingVortex(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        surfaceY: CGFloat,
        time: Double,
        primary: Color,
        caustic: Color,
        strength: Double
    ) {
        let fluidH = max(24, rect.maxY - surfaceY)
        let center = CGPoint(x: rect.midX, y: surfaceY + fluidH * 0.48)
        let maxR = min(rect.width * 0.38, fluidH * 0.42)

        // Bright spinning core halo
        ctx.fill(
            Path(ellipseIn: CGRect(x: center.x - maxR * 0.72, y: center.y - maxR * 0.72, width: maxR * 1.44, height: maxR * 1.44)),
            with: .radialGradient(
                Gradient(colors: [
                    Color.white.opacity(0.65 * strength),
                    caustic.opacity(0.45 * strength),
                    primary.opacity(0.18 * strength),
                    Color.clear
                ]),
                center: center,
                startRadius: 1,
                endRadius: maxR * 0.72
            )
        )

        // 4 logarithmic spiral energy arms
        for arm in 0..<4 {
            let baseAngle = time * 2.85 + Double(arm) * (.pi * 0.5)
            var spiral = Path()
            let segs = 22
            for s in 0...segs {
                let frac = Double(s) / Double(segs)
                let r = maxR * CGFloat(0.12 + frac * 0.88)
                let angle = baseAngle + frac * 3.1
                let pt = CGPoint(x: center.x + CGFloat(cos(angle)) * r, y: center.y + CGFloat(sin(angle)) * r)
                if s == 0 {
                    spiral.move(to: pt)
                } else {
                    spiral.addLine(to: pt)
                }
            }
            ctx.stroke(
                spiral,
                with: .color(caustic.opacity(0.55 * strength)),
                style: StrokeStyle(lineWidth: max(1.4, rect.width * 0.028), lineCap: .round)
            )
        }
    }

    private func drawVoiceEqualizerGlow(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        surfaceY: CGFloat,
        time: Double,
        energy: Double,
        tint: Color
    ) {
        let barCount = 5
        let spacing = rect.width * 0.14
        let startX = rect.midX - spacing * CGFloat(barCount - 1) * 0.5
        let fluidH = max(24, rect.maxY - surfaceY)

        for idx in 0..<barCount {
            let centerWeight = idx == 2 ? 1.0 : ((idx == 1 || idx == 3) ? 0.78 : 0.52)
            let osc = abs(sin(time * 6.2 + Double(idx) * 0.95))
            let barH = fluidH * CGFloat(0.22 + (osc * 0.22 + energy * 0.52) * centerWeight)
            let barW = max(3.0, rect.width * 0.068)
            let x = startX + CGFloat(idx) * spacing
            let barRect = CGRect(
                x: x - barW * 0.5,
                y: surfaceY + (fluidH - barH) * 0.46,
                width: barW,
                height: barH
            )
            ctx.fill(
                Path(roundedRect: barRect, cornerRadius: barW * 0.5),
                with: .color(tint.opacity(0.22 + energy * 0.34))
            )
        }
    }

    private func drawSuspendedBubbles(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        surfaceY: CGFloat,
        time: Double,
        count: Int,
        speedMul: Double,
        tint: Color
    ) {
        let fluidH = max(18, rect.maxY - surfaceY)
        for i in 0..<count {
            let seed = Double(i) * 1.6180339
            let xNorm = (sin(seed * 17.3) * 0.5 + 0.5) * 0.78 + 0.11
            let speed = (0.14 + (cos(seed * 9.7) * 0.5 + 0.5) * 0.20) * speedMul
            let rawCycle = (time * speed + seed).truncatingRemainder(dividingBy: 1.0)
            let cycle = rawCycle < 0 ? rawCycle + 1.0 : rawCycle
            let yPos = rect.maxY - CGFloat(cycle) * (fluidH * 0.94)
            let drift = CGFloat(sin(time * 1.8 + seed * 4.0) * Double(rect.width) * 0.032)
            let xPos = rect.minX + rect.width * CGFloat(xNorm) + drift
            let radius = max(1.0, rect.width * CGFloat(0.012 + (Double(i % 4) * 0.006)))
            let alpha = min(1.0, cycle * 3.5) * min(1.0, (1.0 - cycle) * 4.0) * 0.68

            let bubbleRect = CGRect(x: xPos - radius, y: yPos - radius, width: radius * 2, height: radius * 2)
            ctx.fill(Path(ellipseIn: bubbleRect), with: .color(tint.opacity(alpha * 0.45)))
            ctx.stroke(Path(ellipseIn: bubbleRect), with: .color(Color.white.opacity(alpha)), lineWidth: 0.75)
        }
    }

    private func drawCoreEyes(
        in ctx: inout GraphicsContext,
        capsuleRect: CGRect,
        eyeStyle: CoreVisualSpec.EyeStyle,
        blinkOpenness: Double,
        eyeGlow: Color,
        gazeOffset: CGSize,
        audioEnergy: Double,
        time: Double
    ) {
        let cw = capsuleRect.width
        let ch = capsuleRect.height
        let eyeCenterY = capsuleRect.minY + ch * 0.365 + gazeOffset.height
        let spacing = cw * 0.225
        let leftCenter = CGPoint(x: capsuleRect.midX - spacing + gazeOffset.width, y: eyeCenterY)
        let rightCenter = CGPoint(x: capsuleRect.midX + spacing + gazeOffset.width, y: eyeCenterY)

        switch eyeStyle {
        case .closedRestArc:
            let arcW = cw * 0.195
            let strokeW = max(2.2, cw * 0.044)
            for c in [leftCenter, rightCenter] {
                var arc = Path()
                arc.move(to: CGPoint(x: c.x - arcW * 0.5, y: c.y - cw * 0.015))
                arc.addQuadCurve(
                    to: CGPoint(x: c.x + arcW * 0.5, y: c.y - cw * 0.015),
                    control: CGPoint(x: c.x, y: c.y + cw * 0.065)
                )
                ctx.drawLayer { glow in
                    glow.addFilter(.blur(radius: cw * 0.055))
                    glow.stroke(arc, with: .color(eyeGlow.opacity(0.65)), style: StrokeStyle(lineWidth: strokeW * 1.9, lineCap: .round))
                }
                ctx.stroke(arc, with: .color(Color.white.opacity(0.92)), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
            }

        case .happyCompletedArc:
            let arcW = cw * 0.205
            let strokeW = max(2.4, cw * 0.048)
            for c in [leftCenter, rightCenter] {
                var arc = Path()
                arc.move(to: CGPoint(x: c.x - arcW * 0.5, y: c.y + cw * 0.025))
                arc.addQuadCurve(
                    to: CGPoint(x: c.x + arcW * 0.5, y: c.y + cw * 0.025),
                    control: CGPoint(x: c.x, y: c.y - cw * 0.085)
                )
                ctx.drawLayer { glow in
                    glow.addFilter(.blur(radius: cw * 0.06))
                    glow.stroke(arc, with: .color(eyeGlow.opacity(0.85)), style: StrokeStyle(lineWidth: strokeW * 2.0, lineCap: .round))
                }
                ctx.stroke(arc, with: .color(Color.white), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
            }

        case .focusedSlant:
            let pillW = cw * 0.145
            let pillH = max(3.0, cw * 0.155 * CGFloat(blinkOpenness))
            for (idx, c) in [leftCenter, rightCenter].enumerated() {
                let tiltAngle = idx == 0 ? Angle.degrees(13.0) : Angle.degrees(-13.0)
                drawGlowingPillEye(
                    in: &ctx,
                    center: c,
                    width: pillW,
                    height: pillH,
                    rotation: tiltAngle,
                    glowColor: eyeGlow,
                    blurRadius: cw * 0.065
                )
            }

        case .halfLidded:
            let pillW = cw * 0.155
            let pillH = max(2.6, cw * 0.135 * CGFloat(blinkOpenness))
            for c in [leftCenter, rightCenter] {
                drawGlowingPillEye(
                    in: &ctx,
                    center: CGPoint(x: c.x, y: c.y + cw * 0.02),
                    width: pillW,
                    height: pillH,
                    rotation: .zero,
                    glowColor: eyeGlow.opacity(0.75),
                    blurRadius: cw * 0.055
                )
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
            for c in [leftCenter, rightCenter] {
                drawGlowingPillEye(
                    in: &ctx,
                    center: c,
                    width: pillW,
                    height: pillH,
                    rotation: .zero,
                    glowColor: eyeGlow,
                    blurRadius: cw * (eyeStyle == .wideAlertPill ? 0.085 : 0.068)
                )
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

            eyeLayer.drawLayer { halo in
                halo.addFilter(.blur(radius: blurRadius))
                halo.fill(localPath, with: .color(glowColor.opacity(0.82)))
            }
            eyeLayer.fill(localPath, with: .color(Color.white))
        }
    }
}

// MARK: - Lightweight Zero-Timeline Miniature CORE Badge (Used Globally by BevelMascotOrb!)

struct CoreMascotMiniBadge: View {
    var size: CGFloat = 28
    var state: CoreMascotState = .defaultState

    var body: some View {
        let spec = CoreVisualSpec.spec(for: state)
        Canvas { ctx, canvasSize in
            let ch = min(canvasSize.width, canvasSize.height) * 0.96
            let cw = ch * 0.65
            let rect = CGRect(
                x: (canvasSize.width - cw) * 0.5,
                y: (canvasSize.height - ch) * 0.5,
                width: cw,
                height: ch
            )
            let capsulePath = Path(roundedRect: rect, cornerRadius: cw * 0.5)

            // Ambient miniature halo
            ctx.drawLayer { halo in
                halo.addFilter(.blur(radius: size * 0.13))
                halo.fill(
                    Path(ellipseIn: rect.insetBy(dx: -cw * 0.12, dy: 0).offsetBy(dx: 0, dy: ch * 0.08)),
                    with: .color(spec.rimGlow.opacity(0.42))
                )
            }

            // Smoked dark glass body
            ctx.fill(
                capsulePath,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x1A242E), Color(hex: 0x0B1117)]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                )
            )

            // Interior bioluminescent liquid fill
            let innerRect = rect.insetBy(dx: max(1.0, cw * 0.06), dy: max(1.0, cw * 0.06))
            let innerPath = Path(roundedRect: innerRect, cornerRadius: innerRect.width * 0.5)
            ctx.drawLayer { inner in
                inner.clip(to: innerPath)
                let fillY = innerRect.maxY - innerRect.height * CGFloat(spec.fillFraction)
                var wave = Path()
                wave.move(to: CGPoint(x: innerRect.minX, y: fillY + 1.0))
                wave.addQuadCurve(
                    to: CGPoint(x: innerRect.midX, y: fillY),
                    control: CGPoint(x: innerRect.minX + innerRect.width * 0.25, y: fillY - 1.6)
                )
                wave.addQuadCurve(
                    to: CGPoint(x: innerRect.maxX, y: fillY - 0.8),
                    control: CGPoint(x: innerRect.minX + innerRect.width * 0.75, y: fillY + 1.6)
                )
                wave.addLine(to: CGPoint(x: innerRect.maxX, y: innerRect.maxY + 1))
                wave.addLine(to: CGPoint(x: innerRect.minX, y: innerRect.maxY + 1))
                wave.closeSubpath()

                inner.fill(
                    wave,
                    with: .linearGradient(
                        Gradient(colors: [spec.primaryLiquid, spec.secondaryLiquid]),
                        startPoint: CGPoint(x: innerRect.minX, y: fillY),
                        endPoint: CGPoint(x: innerRect.maxX, y: innerRect.maxY)
                    )
                )
            }

            // Two luminous glowing vertical pill eyes
            let eyeY = rect.minY + ch * 0.355
            let eyeW = max(1.6, cw * 0.16)
            let eyeH = max(2.6, cw * 0.27)
            let eyeDx = cw * 0.21
            for dx in [-eyeDx, eyeDx] {
                let er = CGRect(x: rect.midX + dx - eyeW * 0.5, y: eyeY - eyeH * 0.5, width: eyeW, height: eyeH)
                ctx.fill(Path(roundedRect: er, cornerRadius: eyeW * 0.5), with: .color(.white))
            }

            // Crisp rim light
            ctx.stroke(
                capsulePath,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.45), spec.rimGlow.opacity(0.85)]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                ),
                lineWidth: max(0.85, cw * 0.055)
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
