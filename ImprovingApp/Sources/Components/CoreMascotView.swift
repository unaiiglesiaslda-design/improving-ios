import SwiftUI
import UIKit

// MARK: - Shared Smoked Crystal Liquid Glass Palette (Dark Obsidian Glass & Light Frosted Crystal)

enum AiRedesignPalette {
    static var isDark: Bool { BevelColors.isDarkMode }

    // Surfaces (Dark: Smoked Obsidian Glass · Light: Eye-Comfort Warm Alabaster Stone, zero pure-white glare)
    static var canvas: Color { isDark ? Color(hex: 0x05070A) : Color(hex: 0xDCDAD4) }
    static var card: Color { isDark ? Color(hex: 0x0B0E12) : Color(hex: 0xE9E6DF) }
    static var glassTop: Color { isDark ? Color(hex: 0x12161C) : Color(hex: 0xEFECE6) }
    static var glassMid: Color { isDark ? Color(hex: 0x0B0D12) : Color(hex: 0xE9E6DF) }
    static var glassBottom: Color { isDark ? Color(hex: 0x07090C) : Color(hex: 0xE2DFD7) }
    static var cardBorder: Color { isDark ? Color.white.opacity(0.11) : Color(hex: 0x6E6A61, alpha: 0.20) }
    static var cardShadow: Color { isDark ? Color.black.opacity(0.58) : Color(hex: 0x26231D, alpha: 0.085) }
    static var nestedTile: Color { isDark ? Color(hex: 0x0F1319) : Color(hex: 0xDFDCD4) }
    static var nestedBorder: Color { isDark ? Color.white.opacity(0.085) : Color(hex: 0x6E6A61, alpha: 0.16) }
    static var trackFill: Color { isDark ? Color(hex: 0x10141A) : Color(hex: 0xD2CFC6) }
    static var divider: Color { isDark ? Color.white.opacity(0.075) : Color(hex: 0x26231D, alpha: 0.085) }

    // Optical Specular Liquid Glass Gradients
    static var glassCardGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: glassTop, location: 0.0),
                .init(color: glassMid, location: 0.36),
                .init(color: glassBottom, location: 1.0)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var glassTopSheen: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: isDark ? Color.white.opacity(0.055) : Color(hex: 0xFAF8F4, alpha: 0.48), location: 0.0),
                .init(color: isDark ? Color.white.opacity(0.014) : Color(hex: 0xFAF8F4, alpha: 0.12), location: 0.18),
                .init(color: Color.clear, location: 0.40)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func glassRimGradient(accent: Color? = nil) -> LinearGradient {
        if let accent {
            return LinearGradient(
                stops: [
                    .init(color: isDark ? Color.white.opacity(0.28) : Color(hex: 0xFAF8F4, alpha: 0.72), location: 0.0),
                    .init(color: accent.opacity(isDark ? 0.50 : 0.46), location: 0.45),
                    .init(color: accent.opacity(isDark ? 0.22 : 0.24), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            stops: [
                .init(color: isDark ? Color.white.opacity(0.20) : Color(hex: 0xFAF8F4, alpha: 0.76), location: 0.0),
                .init(color: isDark ? Color.white.opacity(0.08) : Color(hex: 0x8E8A80, alpha: 0.24), location: 0.42),
                .init(color: isDark ? Color.white.opacity(0.04) : Color(hex: 0x726E65, alpha: 0.20), location: 1.0)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var glassPillGradient: LinearGradient {
        LinearGradient(
            colors: isDark
                ? [Color(hex: 0x141820), Color(hex: 0x0A0D12)]
                : [Color(hex: 0xF0EDE7), Color(hex: 0xE2DFD8)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // Typography (Warm Charcoal Ink on Warm Stone — WCAG AA/AAA, zero harsh glare)
    static var textPrimary: Color { isDark ? Color(hex: 0xF4F7FA) : Color(hex: 0x1C1B18) }
    static var textSecondary: Color { isDark ? Color(hex: 0x95A0AC) : Color(hex: 0x57554E) }
    static var textMuted: Color { isDark ? Color(hex: 0x687380) : Color(hex: 0x6A675F) }

    // Semantic Accents (Enriched jewel-toned contrast for Warm Alabaster Stone)
    static var primaryAccent: Color { isDark ? Color(hex: 0x6FA8FA) : Color(hex: 0x345B82) }
    static var primaryAccentOnSolid: Color { isDark ? Color(hex: 0x06101C) : Color(hex: 0xF5F3EE) }
    static var bluePillBg: Color { isDark ? Color(hex: 0x15253B) : Color(hex: 0xD5DFEA) }
    static var bluePillFg: Color { isDark ? Color(hex: 0x82B6FF) : Color(hex: 0x2B5074) }

    static var activeGreen: Color { isDark ? Color(hex: 0x58CE80) : Color(hex: 0x2A6B44) }
    static var activeGreenOnSolid: Color { isDark ? Color(hex: 0x06170D) : Color(hex: 0xF5F3EE) }
    static var emeraldPillBg: Color { isDark ? Color(hex: 0x122C20) : Color(hex: 0xD1E3D6) }
    static var emeraldPillFg: Color { isDark ? Color(hex: 0x63D88B) : Color(hex: 0x215B38) }

    static var amberPillBg: Color { isDark ? Color(hex: 0x2E2216) : Color(hex: 0xEAE0D0) }
    static var amberPillFg: Color { isDark ? Color(hex: 0xECA65E) : Color(hex: 0x8B4E1A) }

    static var coralAccent: Color { isDark ? Color(hex: 0xE27070) : Color(hex: 0xB24646) }
    static var coralPillBg: Color { isDark ? Color(hex: 0x341B1D) : Color(hex: 0xEAD7D6) }
    static var coralPillFg: Color { isDark ? Color(hex: 0xEA7E7E) : Color(hex: 0x943535) }

    static var neutralPillBg: Color { isDark ? Color(hex: 0x131820) : Color(hex: 0xD8D5CD) }
}

struct AiSurfaceCard<Content: View>: View {
    var cornerRadius: CGFloat = 22
    var borderColor: Color? = nil
    var borderWidth: CGFloat = 0.95
    var ambientTint: Color? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = AiRedesignPalette.isDark
        content()
            .background(
                ZStack {
                    shape.fill(AiRedesignPalette.glassCardGradient)
                    if let mist = ambientTint {
                        shape.fill(
                            RadialGradient(
                                stops: [
                                    .init(color: mist.opacity(dark ? 0.17 : 0.10), location: 0.0),
                                    .init(color: mist.opacity(dark ? 0.05 : 0.025), location: 0.52),
                                    .init(color: Color.clear, location: 1.0)
                                ],
                                center: .topLeading,
                                startRadius: 6,
                                endRadius: 210
                            )
                        )
                    }
                    shape.fill(AiRedesignPalette.glassTopSheen)
                }
                .shadow(color: AiRedesignPalette.cardShadow, radius: dark ? 16 : 11, x: 0, y: dark ? 6 : 4)
            )
            .overlay(
                shape.strokeBorder(
                    AiRedesignPalette.glassRimGradient(accent: borderColor),
                    lineWidth: borderWidth
                )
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
        let dark = AiRedesignPalette.isDark
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundColor(foreground)
                .frame(width: size, height: size)
                .background(
                    ZStack {
                        if let customFill = fill {
                            Circle().fill(customFill)
                        } else {
                            Circle().fill(AiRedesignPalette.glassPillGradient)
                        }
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [dark ? Color.white.opacity(0.16) : Color(hex: 0xFAF8F4, alpha: 0.52), Color.clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                    }
                    .shadow(color: AiRedesignPalette.cardShadow, radius: dark ? 10 : 7, x: 0, y: 3)
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            AiRedesignPalette.glassRimGradient(accent: border),
                            lineWidth: 0.95
                        )
                )
        }
        .buttonStyle(.plain)
    }
}

/// Reusable Smoked Crystal / Frosted Liquid Glass capsule surface for floating pills, segmented trays & CTAs.
struct AiLiquidGlassCapsule: View {
    var tint: Color? = nil
    var useLiveBlur: Bool = false

    var body: some View {
        let dark = AiRedesignPalette.isDark
        ZStack {
            if useLiveBlur {
                Capsule(style: .continuous)
                    .fill(.ultraThinMaterial)
                Capsule(style: .continuous)
                    .fill(dark ? Color(hex: 0x080B10, alpha: 0.62) : Color(hex: 0xEBE8E1, alpha: 0.72))
            } else {
                Capsule(style: .continuous)
                    .fill(AiRedesignPalette.glassPillGradient)
            }
            if let tint {
                Capsule(style: .continuous)
                    .fill(tint.opacity(dark ? 0.18 : 0.14))
            }
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: dark ? Color.white.opacity(0.11) : Color(hex: 0xFAF8F4, alpha: 0.54), location: 0.0),
                            .init(color: Color.clear, location: 0.50)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    AiRedesignPalette.glassRimGradient(accent: tint),
                    lineWidth: 0.95
                )
        )
        .shadow(color: AiRedesignPalette.cardShadow, radius: dark ? 12 : 8, x: 0, y: 4)
    }
}

/// Recessed glass channel with luminous bioluminescent liquid fill & top specular reflection.
struct AiLiquidProgressBar: View {
    let fraction: Double
    let tint: Color
    var height: CGFloat = 7

    var body: some View {
        let clamped = min(max(fraction, 0.0), 1.0)
        let dark = AiRedesignPalette.isDark
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(AiRedesignPalette.trackFill)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(dark ? 0.07 : 0.55), lineWidth: 0.6)
                    )
                if clamped > 0 {
                    let fillW = max(w * CGFloat(clamped), height)
                    ZStack(alignment: .top) {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [tint.opacity(0.86), tint, tint.opacity(0.95)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(dark ? 0.48 : 0.55), Color.clear],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(height: max(height * 0.42, 1.5))
                            .padding(.horizontal, 1.5)
                            .padding(.top, 0.6)
                    }
                    .frame(width: fillW, height: height)
                    .shadow(color: tint.opacity(dark ? 0.55 : 0.28), radius: dark ? 6 : 3, x: 0, y: 0)
                }
            }
        }
        .frame(height: height)
    }
}

/// Glossy 3D bioluminescent liquid-glass primary CTA pill (for key action buttons on redesigned screens).
struct AiLiquidPrimaryPill: View {
    let tint: Color

    var body: some View {
        let dark = AiRedesignPalette.isDark
        ZStack {
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            tint.opacity(dark ? 0.96 : 0.92),
                            tint,
                            tint.opacity(dark ? 0.84 : 0.96)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(dark ? 0.34 : 0.42), location: 0.0),
                            .init(color: Color.white.opacity(0.06), location: 0.42),
                            .init(color: Color.clear, location: 0.65)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(dark ? 0.46 : 0.68), tint.opacity(0.35)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
        )
        .shadow(color: tint.opacity(dark ? 0.38 : 0.24), radius: dark ? 11 : 7, x: 0, y: 4)
    }
}

/// Recessed glossy crystal inset tile for sub-cards, metric pockets, accordion rows & form fields inside `AiSurfaceCard`.
struct AiGlassInsetTile<Content: View>: View {
    var cornerRadius: CGFloat = 15
    var borderAccent: Color? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        let dark = AiRedesignPalette.isDark
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .background(
                ZStack {
                    shape.fill(
                        LinearGradient(
                            colors: dark
                                ? [Color(hex: 0x11151C), Color(hex: 0x0A0D12)]
                                : [Color(hex: 0xE4E1DA), Color(hex: 0xDCD9D1)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    shape.fill(
                        LinearGradient(
                            colors: [dark ? Color.white.opacity(0.042) : Color(hex: 0xFAF8F4, alpha: 0.38), Color.clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                }
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            borderAccent?.opacity(dark ? 0.45 : 0.40) ?? (dark ? Color.white.opacity(0.14) : Color(hex: 0xFAF8F4, alpha: 0.64)),
                            borderAccent?.opacity(dark ? 0.18 : 0.18) ?? AiRedesignPalette.nestedBorder
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: borderAccent != nil ? 0.95 : 0.8
                )
            )
    }
}

/// Glossy 3D refractive crystalline thumb ring for horizontal liquid sliders (Biological Age, Pace of Aging, Training Load).
struct AiLiquidThumb: View {
    let tint: Color
    var size: CGFloat = 16

    var body: some View {
        let dark = AiRedesignPalette.isDark
        ZStack {
            Circle()
                .fill(dark ? Color(hex: 0x0A0D12) : Color(hex: 0xEFECE6))
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            tint.opacity(dark ? 0.36 : 0.22),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 0.55
                    )
                )
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(dark ? 0.85 : 0.95), tint, tint.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: max(2.2, size * 0.16)
                )
            Circle()
                .fill(Color.white.opacity(dark ? 0.55 : 0.72))
                .frame(width: size * 0.26, height: size * 0.26)
                .offset(x: -size * 0.14, y: -size * 0.16)
        }
        .frame(width: size, height: size)
        .shadow(color: tint.opacity(dark ? 0.55 : 0.30), radius: dark ? 6 : 4, x: 0, y: 1)
    }
}

/// Glossy circular icon badge with top dome specular sheen and delicate chromatic rim light.
struct AiGlassIconBadge: View {
    let systemName: String
    let tint: Color
    var size: CGFloat = 36
    var iconSize: CGFloat = 15

    var body: some View {
        let dark = AiRedesignPalette.isDark
        ZStack {
            Circle()
                .fill(tint.opacity(dark ? 0.18 : 0.14))
            Circle()
                .fill(
                    LinearGradient(
                        colors: [dark ? Color.white.opacity(0.14) : Color(hex: 0xFAF8F4, alpha: 0.45), Color.clear],
                        startPoint: .top,
                        endPoint: .center
                    )
                )
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundColor(tint)
        }
        .frame(width: size, height: size)
        .overlay(
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [tint.opacity(dark ? 0.38 : 0.30), tint.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        )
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
        isSleepBedtimeActive: Bool = false,
        respectNightClock: Bool = true,
        hourOfDay: Int = Calendar.current.component(.hour, from: Date())
    ) -> CoreMascotState {
        if isVoiceCall { return .voiceCall }
        if isThinking { return .analyzing }
        if justCompletedGoal { return .goalCompleted }
        if isSleepBedtimeActive || (respectNightClock && (hourOfDay >= 23 || hourOfDay < 6)) {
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
                fillFraction: 0.29,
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
        }
    }
}

// MARK: - CORE Full Interactive 120Hz ProMotion Smoked-Glass Fluid Mascot (Zero-Clipping Circular Aura + 8K Optics)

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

    private var capsuleWidth: CGFloat { height * 0.60 }

    var body: some View {
        let isDark = BevelColors.isDarkMode || colorScheme == .dark
        let animPaused = reduceMotion

        // Native ProMotion TimelineView (full 120Hz on ProMotion displays — zero artificial 60fps stutter!)
        TimelineView(.animation(paused: animPaused)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let t = animPaused ? 2.4 : now
            let transElapsed = max(0.0, now - stateTransitionStart)
            let rawP = previousState == nil ? 1.0 : min(max(transElapsed / 0.65, 0.0), 1.0)
            // Quintic smootherstep for buttery Apple-grade transitions
            let blendP = rawP * rawP * rawP * (rawP * (rawP * 6.0 - 15.0) + 10.0)

            let targetSpec = CoreVisualSpec.spec(for: state, isAssistantSpeaking: isAssistantSpeaking)
            let prevSpec = previousState.map { CoreVisualSpec.spec(for: $0, isAssistantSpeaking: isAssistantSpeaking) } ?? targetSpec

            let fill = lerpDouble(prevSpec.fillFraction, targetSpec.fillFraction, blendP)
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

            // Natural organic levitation (2 incommensurate oscillators — never robotic!)
            let clampedAudio = min(max(audioLevel, 0.0), 1.0)
            let levitationWave = animPaused ? 0.0 : (sin(t * floatSpeed) * 0.78 + sin(t * floatSpeed * 0.618 + 1.3) * 0.22)
            let levitationY = animPaused ? 0.0 : (levitationWave * floatAmp + baseY + tapBounceY)

            // Organic autonomous living choreography (smooth 3D head turns left/right, subtle nods, curious tilts & natural blinks)
            let living = computeLivingChoreography(
                time: t,
                state: state,
                isUserTyping: gazeOffset.height > 1.0,
                audioEnergy: clampedAudio,
                paused: animPaused
            )

            // Organic sway + phase-lagged liquid inertia (water lags ~0.35s behind glass tilt & head turn!)
            let swayAmp = (state == .restSleep) ? 0.40 : 1.10
            let rawSway = animPaused ? 0.0 : (sin(t * floatSpeed * 0.62) * 0.72 + sin(t * floatSpeed * 1.07 + 0.9) * 0.28) * swayAmp
            let laggedSway = animPaused ? 0.0 : (sin((t - 0.36) * floatSpeed * 0.62) * 0.72 + sin((t - 0.36) * floatSpeed * 1.07 + 0.9) * 0.28) * swayAmp
            let swayDeg = baseTilt + rawSway + living.headRollDeg + tapSlosh * 14.0
            let fluidSloshSlope = -(laggedSway + living.laggedHeadRollDeg) * 0.024 - living.laggedHeadYawDeg * 0.0045 + tapSlosh

            let breathScale: Double = {
                if animPaused { return 1.0 }
                if state == .restSleep { return 1.0 + sin(t * 0.78) * 0.015 }
                if state == .highEnergy { return 1.0 + sin(t * 2.3) * 0.012 }
                if state == .voiceCall { return 1.0 + clampedAudio * 0.028 }
                return 1.0 + sin(t * 1.25) * 0.006
            }()

            let blinkOpenness = computeOrganicBlinkOpenness(time: t, state: state, paused: animPaused)

            // Soft circular unclipped ambient aura parameters (rendered OUTSIDE Canvas — zero box edge!)
            let auraPulse = animPaused ? 0.0 : sin(t * floatSpeed * 0.85) * 0.025
            let auraAlpha = isDark
                ? (state == .highEnergy ? 0.34 : (state == .restSleep ? 0.16 : 0.26)) + clampedAudio * 0.14 + auraPulse
                : (state == .highEnergy ? 0.21 : (state == .restSleep ? 0.10 : 0.16)) + clampedAudio * 0.09 + auraPulse * 0.6
            let auraDiameter = height * CGFloat(1.92 + clampedAudio * 0.24)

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

                    // Upper-dome secondary reflection of the glowing liquid (matches reference top-dome emerald shimmer!)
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
                                    primaryLiquid.opacity(state == .restSleep ? 0.14 : 0.26),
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
                    let dynamicFill = min(max(fill + (state == .voiceCall ? clampedAudio * 0.10 : 0.0), 0.18), 0.85)
                    let surfaceBaseY = innerRect.maxY - innerRect.height * CGFloat(dynamicFill)
                    let ampPx = innerRect.height * CGFloat(waveAmp + tapSplashWave + (state == .voiceCall ? clampedAudio * 0.055 : 0.0))

                    // Sample high-resolution 64-point Gerstner-shaped front & back fluid surface profiles
                    let backPts = sampleRealisticWavePoints(
                        in: innerRect,
                        baseY: surfaceBaseY - ampPx * 0.42,
                        amplitude: ampPx * 0.72,
                        time: t * waveSpeed + 2.35,
                        sloshSlope: fluidSloshSlope * 0.62,
                        audioEnergy: state == .voiceCall ? clampedAudio : 0.0,
                        tapElapsed: tapActive ? tapElapsed : nil,
                        isBackPlane: true
                    )
                    let frontPts = sampleRealisticWavePoints(
                        in: innerRect,
                        baseY: surfaceBaseY,
                        amplitude: ampPx,
                        time: t * waveSpeed,
                        sloshSlope: fluidSloshSlope,
                        audioEnergy: state == .voiceCall ? clampedAudio : 0.0,
                        tapElapsed: tapActive ? tapElapsed : nil,
                        isBackPlane: false
                    )

                    // 2A. 3D Translucent Liquid Top Surface Sheet (exact ribbon between back & front meniscus!)
                    let topSurfaceRibbon = buildRibbonPath(upper: backPts, lower: frontPts)
                    innerCtx.fill(
                        topSurfaceRibbon,
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: primaryLiquid.opacity(0.55), location: 0.0),
                                .init(color: causticCore.opacity(state == .restSleep ? 0.34 : 0.62), location: 0.46),
                                .init(color: secondaryLiquid.opacity(0.58), location: 1.0)
                            ]),
                            startPoint: CGPoint(x: innerRect.minX, y: surfaceBaseY - ampPx),
                            endPoint: CGPoint(x: innerRect.maxX, y: surfaceBaseY + ampPx)
                        )
                    )

                    // Subtle back meniscus edge highlight for crisp 3D depth separation
                    let backCrest = buildSmoothCurvePath(points: backPts)
                    innerCtx.stroke(
                        backCrest,
                        with: .linearGradient(
                            Gradient(colors: [
                                primaryLiquid.opacity(0.25),
                                causticCore.opacity(state == .restSleep ? 0.32 : 0.58),
                                secondaryLiquid.opacity(0.35)
                            ]),
                            startPoint: CGPoint(x: innerRect.minX, y: surfaceBaseY),
                            endPoint: CGPoint(x: innerRect.maxX, y: surfaceBaseY)
                        ),
                        style: StrokeStyle(lineWidth: max(0.8, cw * 0.013), lineCap: .round)
                    )

                    // 2B. Front Bioluminescent Liquid Volume (Deep jewel obsidian base + vibrant emerald->cyan luminosity!)
                    let frontBodyPath = buildClosedFluidPath(in: innerRect, crestPoints: frontPts)
                    // Deep translucent jewel base (gives 8K contrast so internal caustics pop!)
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

                    // Horizontal emerald (left) -> aqua -> vivid cyan (right) subsurface sweep matching reference!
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

                    // 2C. Ultra-Sharp 8K Internal Caustics, Vortex, Audio Ripples & Jewel Bubbles (clipped to fluid!)
                    innerCtx.drawLayer { fluidCtx in
                        fluidCtx.clip(to: frontBodyPath)

                        // Subsurface darker optical depth pocket right under surface for dramatic 3D translucency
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

                        // Crisp silk bioluminescent caustic filaments (.plusLighter HDR glow)
                        fluidCtx.blendMode = .plusLighter
                        drawCrispCausticNetwork(
                            in: &fluidCtx,
                            rect: innerRect,
                            surfaceY: surfaceBaseY,
                            time: t * (0.65 + waveSpeed * 0.25),
                            primary: primaryLiquid,
                            secondary: secondaryLiquid,
                            coreTint: causticCore,
                            intensity: state == .restSleep ? 0.36 : (state == .highEnergy ? 0.88 : 0.74)
                        )

                        // Analyzing multi-arm logarithmic spiral vortex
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

                        // Voice call organic concentric acoustic pressure waves inside fluid
                        if state == .voiceCall && clampedAudio > 0.02 {
                            drawVoiceAcousticRipples(
                                in: &fluidCtx,
                                rect: innerRect,
                                surfaceY: surfaceBaseY,
                                time: t,
                                energy: clampedAudio,
                                coreTint: causticCore
                            )
                        }

                        // Jewel-crisp micro-bubbles with specular pinpoint glints
                        let extraTapBubbles = tapActive ? 12 : 0
                        drawJewelMicroBubbles(
                            in: &fluidCtx,
                            rect: innerRect,
                            surfaceY: surfaceBaseY,
                            time: t,
                            count: targetSpec.bubbleCount + extraTapBubbles,
                            speedMul: (state == .highEnergy || state == .goalCompleted || tapActive) ? 1.65 : (state == .restSleep ? 0.32 : 0.85),
                            coreTint: causticCore
                        )
                    }

                    // 2D. Multi-Pass Razor-Sharp Fresnel Meniscus Crest & Wave Peak Specular Glints
                    let frontCrest = buildSmoothCurvePath(points: frontPts)
                    // Soft cyan-aqua crest bloom
                    innerCtx.stroke(
                        frontCrest,
                        with: .color(causticCore.opacity(state == .restSleep ? 0.22 : 0.42)),
                        style: StrokeStyle(lineWidth: max(2.6, cw * 0.044), lineCap: .round, lineJoin: .round)
                    )
                    // Crisp primary refractive meniscus line
                    innerCtx.stroke(
                        frontCrest,
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: primaryLiquid.opacity(0.55), location: 0.0),
                                .init(color: Color.white.opacity(state == .restSleep ? 0.55 : 0.95), location: 0.32),
                                .init(color: causticCore.opacity(0.92), location: 0.68),
                                .init(color: Color.white.opacity(0.45), location: 1.0)
                            ]),
                            startPoint: CGPoint(x: innerRect.minX, y: surfaceBaseY),
                            endPoint: CGPoint(x: innerRect.maxX, y: surfaceBaseY)
                        ),
                        style: StrokeStyle(lineWidth: max(1.15, cw * 0.017), lineCap: .round, lineJoin: .round)
                    )

                    // Subtle dark shadow band just beneath the front meniscus for glass refraction depth
                    let underCrest = frontCrest.applying(CGAffineTransform(translationX: 0, y: max(1.6, cw * 0.022)))
                    innerCtx.stroke(
                        underCrest,
                        with: .color(deepBaseLiquid.opacity(0.48)),
                        style: StrokeStyle(lineWidth: max(1.4, cw * 0.022), lineCap: .round)
                    )

                    // Bottom inner wall total-internal-reflection glow illuminated by the fluid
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

                // 3. Expressive Pure-White Luminous Eyes with Soft Cool-Cyan Halo + 3D Cylindrical Head-Turn Parallax
                let combinedGaze = CGSize(
                    width: gazeOffset.width + cw * CGFloat(living.eyeLookX),
                    height: gazeOffset.height + ch * CGFloat(living.eyeLookY)
                )
                let clampedGaze = CGSize(
                    width: min(max(combinedGaze.width, -cw * 0.145), cw * 0.145),
                    height: min(max(combinedGaze.height, -ch * 0.048), ch * 0.056)
                )
                let effectiveEyeStyle: CoreVisualSpec.EyeStyle = tapHappyGesture ? .happyCompletedArc : targetSpec.eyeStyle
                drawCoreEyes(
                    in: &ctx,
                    capsuleRect: capsuleRect,
                    eyeStyle: effectiveEyeStyle,
                    blinkOpenness: blinkOpenness,
                    eyeGlow: eyeGlow,
                    gazeOffset: clampedGaze,
                    yawNorm: living.headYawDeg / 14.0,
                    audioEnergy: state == .voiceCall ? clampedAudio : 0.0,
                    time: t
                )

                // 4. Studio Smoked-Crystal Glass Optics Overlay (Curved Dome Crescent + Dual Edge Highlights)
                // Curved specular studio highlight arc along upper dome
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

                // Secondary soft studio dome gloss wash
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

                // Left vertical glass refraction highlight (crisp studio catchlight)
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

                // Right vertical delicate edge catchlight inheriting fluid rim color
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

                // Inner crisp thin glass bevel line (adds real crystal wall depth)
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

                // Razor-sharp outer glass rim light inheriting liquid accent
                ctx.stroke(
                    capsulePath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color.white.opacity(0.52), location: 0.0),
                            .init(color: Color.white.opacity(0.18), location: 0.35),
                            .init(color: rimGlow.opacity(0.58), location: 0.72),
                            .init(color: causticCore.opacity(0.86), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: capsuleRect.midX, y: capsuleRect.minY),
                        endPoint: CGPoint(x: capsuleRect.midX, y: capsuleRect.maxY)
                    ),
                    lineWidth: max(1.15, cw * 0.016)
                )
            }
            .frame(width: capsuleWidth + 4, height: height + 4)
            .shadow(
                color: isDark ? rimGlow.opacity(0.20 + clampedAudio * 0.12) : Color.black.opacity(0.14),
                radius: isDark ? capsuleWidth * 0.22 : capsuleWidth * 0.18,
                x: 0,
                y: isDark ? height * 0.03 : height * 0.055
            )
            .background(
                // 100% Unclipped Smooth Circular Gaussian-Style Ambient Aura (Zero Rectangular Clipping!)
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: rimGlow.opacity(auraAlpha), location: 0.0),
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
            )
            .scaleEffect(x: CGFloat(breathScale * tapScaleX), y: CGFloat(breathScale * tapScaleY))
            .rotation3DEffect(.degrees(living.headYawDeg), axis: (x: 0, y: 1, z: 0), perspective: 0.42)
            .rotation3DEffect(.degrees(living.headPitchDeg), axis: (x: 1, y: 0, z: 0), perspective: 0.42)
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

        // Default / High Energy / Fatigue / GoalCompleted: rich multi-beat curious idle cycle (~16s period)
        func sampleIdle(at tm: TimeInterval) -> (yaw: Double, pitch: Double, roll: Double, ex: Double, ey: Double) {
            let energyScale: Double = (state == .fatigue) ? 0.55 : (state == .highEnergy ? 1.15 : 1.0)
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
        if paused || state == .restSleep || state == .goalCompleted { return 1.0 }
        let cyclePeriod: Double = (state == .fatigue) ? 4.8 : 3.45
        let cycleIdx = floor(time / cyclePeriod)
        let local = time - cycleIdx * cyclePeriod
        let jitter = abs((sin(cycleIdx * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1.0))
        let blinkStart = 0.95 + jitter * 1.45
        let blinkDur: Double = (state == .fatigue) ? 0.23 : 0.145

        // Primary natural blink
        if local >= blinkStart && local <= blinkStart + blinkDur {
            let p = (local - blinkStart) / blinkDur
            return max(0.05, abs(cos(p * .pi)))
        }
        // Occasional natural double-blink (~every 3rd cycle) for unmistakable living personality!
        let isDoubleCycle = Int(abs(cycleIdx)) % 3 == 1
        let secondStart = blinkStart + blinkDur + 0.13
        if isDoubleCycle && state != .fatigue && local >= secondStart && local <= secondStart + blinkDur {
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
        coreTint: Color
    ) {
        let fluidH = max(18, rect.maxY - surfaceY)
        for i in 0..<count {
            let seed = Double(i) * 1.6180339887
            let xNorm = (sin(seed * 17.31) * 0.5 + 0.5) * 0.80 + 0.10
            let speed = (0.11 + (cos(seed * 9.73) * 0.5 + 0.5) * 0.18) * speedMul
            let rawCycle = (time * speed + seed).truncatingRemainder(dividingBy: 1.0)
            let cycle = rawCycle < 0 ? rawCycle + 1.0 : rawCycle
            let yPos = rect.maxY - CGFloat(cycle) * (fluidH * 0.94)
            let drift = CGFloat(sin(time * 1.45 + seed * 4.2) * Double(rect.width) * 0.028)
            let xPos = rect.minX + rect.width * CGFloat(xNorm) + drift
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
        time: Double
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
            let eyeConfigs: [(CGPoint, CGFloat, Angle)] = [
                (leftCenter, leftWidthMul, .degrees(13.0)),
                (rightCenter, rightWidthMul, .degrees(-13.0))
            ]
            for (c, wMul, tiltAngle) in eyeConfigs {
                drawGlowingPillEye(
                    in: &ctx,
                    center: c,
                    width: pillW * wMul,
                    height: pillH,
                    rotation: tiltAngle,
                    glowColor: eyeGlow,
                    blurRadius: cw * 0.06
                )
            }

        case .halfLidded:
            let pillW = cw * 0.155
            let pillH = max(2.6, cw * 0.132 * CGFloat(blinkOpenness))
            for (c, wMul) in [(leftCenter, leftWidthMul), (rightCenter, rightWidthMul)] {
                drawGlowingPillEye(
                    in: &ctx,
                    center: CGPoint(x: c.x, y: c.y + cw * 0.02),
                    width: pillW * wMul,
                    height: pillH,
                    rotation: .zero,
                    glowColor: eyeGlow.opacity(0.75),
                    blurRadius: cw * 0.052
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
            for (c, wMul) in [(leftCenter, leftWidthMul), (rightCenter, rightWidthMul)] {
                drawGlowingPillEye(
                    in: &ctx,
                    center: c,
                    width: pillW * wMul,
                    height: pillH,
                    rotation: .zero,
                    glowColor: eyeGlow,
                    blurRadius: cw * (eyeStyle == .wideAlertPill ? 0.078 : 0.062)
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

    var body: some View {
        let spec = CoreVisualSpec.spec(for: state)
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
                let fillY = innerRect.maxY - innerRect.height * CGFloat(spec.fillFraction)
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

            // Two luminous glowing vertical pill eyes with subtle cyan halo
            let eyeY = rect.minY + ch * 0.355
            let eyeW = max(1.6, cw * 0.165)
            let eyeH = max(2.6, cw * 0.275)
            let eyeDx = cw * 0.21
            for dx in [-eyeDx, eyeDx] {
                let haloR = CGRect(x: rect.midX + dx - eyeW * 1.15, y: eyeY - eyeH * 0.82, width: eyeW * 2.3, height: eyeH * 1.64)
                ctx.fill(Path(ellipseIn: haloR), with: .color(Color(hex: 0x9BE8FF).opacity(0.36)))
                let er = CGRect(x: rect.midX + dx - eyeW * 0.5, y: eyeY - eyeH * 0.5, width: eyeW, height: eyeH)
                ctx.fill(Path(roundedRect: er, cornerRadius: eyeW * 0.5), with: .color(.white))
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
                            .init(color: spec.rimGlow.opacity(0.42), location: 0.0),
                            .init(color: spec.secondaryLiquid.opacity(0.16), location: 0.52),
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
        .accessibilityHidden(true)
    }
}
