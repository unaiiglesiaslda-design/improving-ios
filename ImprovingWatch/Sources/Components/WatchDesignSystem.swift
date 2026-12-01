import SwiftUI

enum WatchPalette {
    static let cardSurface = Color(red: 0.11, green: 0.11, blue: 0.14)
    static let track = Color.white.opacity(0.14)
    static let textSecondary = Color.white.opacity(0.68)
    static let textMuted = Color.white.opacity(0.46)

    static let recoveryGreen = Color(red: 0.18, green: 0.85, blue: 0.46)
    static let recoveryAmber = Color(red: 0.98, green: 0.72, blue: 0.22)
    static let recoveryRed = Color(red: 0.95, green: 0.30, blue: 0.35)

    static let strainAmber = Color(red: 0.96, green: 0.64, blue: 0.18)
    static let sleepIndigo = Color(red: 0.47, green: 0.56, blue: 0.99)
    static let energyTeal = Color(red: 0.18, green: 0.82, blue: 0.72)
    static let hydrationBlue = Color(red: 0.25, green: 0.68, blue: 0.98)

    static func recoveryColor(for pct: Int?) -> Color {
        guard let v = pct else { return textMuted }
        if v >= 67 { return recoveryGreen }
        if v >= 34 { return recoveryAmber }
        return recoveryRed
    }

    static func stressColor(for score: Int?) -> Color {
        guard let v = score else { return textMuted }
        if v <= 25 { return energyTeal }
        if v <= 55 { return recoveryAmber }
        return recoveryRed
    }

    static func hrZoneColor(_ zone: Int) -> Color {
        switch zone {
        case 0: return Color.gray
        case 1: return hydrationBlue
        case 2: return recoveryGreen
        case 3: return recoveryAmber
        case 4: return Color.orange
        default: return recoveryRed
        }
    }
}

/// Bevel-style 0–100 circular score ring for OLED watchOS displays.
/// Renders "—" with an empty track when `value == nil` (strict madrugada real-sleep gating).
struct WatchScoreRingView: View {
    let title: String
    let value: Int?
    let color: Color
    let diameter: CGFloat
    var lineWidth: CGFloat = 5.5
    var dimmed: Bool = false

    private var progress: Double {
        guard let v = value else { return 0 }
        return min(max(Double(v) / 100.0, 0.0), 1.0)
    }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle()
                    .stroke(WatchPalette.track, lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        color.opacity(dimmed ? 0.55 : 1.0),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                if let v = value {
                    Text("\(v)")
                        .font(.system(size: diameter * 0.31, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white.opacity(dimmed ? 0.7 : 1.0))
                } else {
                    Text("—")
                        .font(.system(size: diameter * 0.30, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.textMuted)
                }
            }
            .frame(width: diameter, height: diameter)

            Text(title)
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundColor(WatchPalette.textSecondary)
                .lineLimit(1)
        }
    }
}
