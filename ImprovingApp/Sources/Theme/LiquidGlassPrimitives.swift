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

/// Smoked-crystal Liquid Glass card surface.
/// Shadow is bound directly to the single opaque base shape (hardware analytical shadowPath -> zero offscreen GPU passes!).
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
                    shape
                        .fill(AiRedesignPalette.glassCardGradient)
                        .shadow(color: AiRedesignPalette.cardShadow, radius: dark ? 16 : 11, x: 0, y: dark ? 6 : 4)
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
                            Circle()
                                .fill(customFill)
                                .shadow(color: AiRedesignPalette.cardShadow, radius: dark ? 10 : 7, x: 0, y: 3)
                        } else {
                            Circle()
                                .fill(AiRedesignPalette.glassPillGradient)
                                .shadow(color: AiRedesignPalette.cardShadow, radius: dark ? 10 : 7, x: 0, y: 3)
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
                    .shadow(color: AiRedesignPalette.cardShadow, radius: dark ? 12 : 8, x: 0, y: 4)
                Capsule(style: .continuous)
                    .fill(dark ? Color(hex: 0x080B10, alpha: 0.62) : Color(hex: 0xEBE8E1, alpha: 0.72))
            } else {
                Capsule(style: .continuous)
                    .fill(AiRedesignPalette.glassPillGradient)
                    .shadow(color: AiRedesignPalette.cardShadow, radius: dark ? 12 : 8, x: 0, y: 4)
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
                            .shadow(color: tint.opacity(dark ? 0.55 : 0.28), radius: dark ? 6 : 3, x: 0, y: 0)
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
                .shadow(color: tint.opacity(dark ? 0.38 : 0.24), radius: dark ? 11 : 7, x: 0, y: 4)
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
                .shadow(color: tint.opacity(dark ? 0.55 : 0.30), radius: dark ? 6 : 4, x: 0, y: 1)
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
