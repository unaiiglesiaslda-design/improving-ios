import SwiftUI
import UIKit

// MARK: - Redesigned Home Subcomponents

/// Custom crisp vector miniature of the WHOOP band (woven strap + brushed clasp + LED / charging indicator).
private struct WhoopStrapMicroIcon: View {
    let isCharging: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2.0, style: .continuous)
                .fill(HomeRedesignPalette.textSecondary.opacity(0.45))
                .frame(width: 15, height: 5.5)

            RoundedRectangle(cornerRadius: 2.4, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isCharging
                            ? [HomeRedesignPalette.recoveryAccent, Color(hex: 0x0F5132)]
                            : [Color(hex: 0x3D434F), Color(hex: 0x1D2027)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 9, height: 11)
                .overlay(
                    RoundedRectangle(cornerRadius: 2.4, style: .continuous)
                        .strokeBorder(
                            isCharging ? HomeRedesignPalette.recoveryAccent.opacity(0.9) : Color.white.opacity(0.38),
                            lineWidth: 0.75
                        )
                )

            if isCharging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 6.5, weight: .black))
                    .foregroundColor(.white)
            } else {
                VStack(spacing: 1.5) {
                    Capsule()
                        .fill(Color.white.opacity(0.42))
                        .frame(width: 4.5, height: 1.0)
                    Circle()
                        .fill(HomeRedesignPalette.recoveryAccent)
                        .frame(width: 2.2, height: 2.2)
                }
            }
        }
        .frame(width: 15, height: 12)
    }
}

/// Isolated Top-Right Heart-Rate Pill preserving Improving's authentic WHOOP strap / Helio waveform + heart icons!
struct HomeHeaderHeartRatePill: View {
    var whoopTelemetry: LiveBleTelemetryState
    var helioTelemetry: HelioLiveTelemetryState
    let whoopConnected: Bool
    let helioConnected: Bool
    let fallbackBpm: Int?
    let onTap: () -> Void

    var body: some View {
        let liveBpm: Int? = (whoopConnected ? whoopTelemetry.liveHrBpm : nil) ?? (helioConnected ? helioTelemetry.liveHrBpm : nil)
        let shownBpm = liveBpm ?? fallbackBpm
        let isCharging = (whoopConnected && whoopTelemetry.isCharging) || (helioConnected && helioTelemetry.directBatteryCharging == true)

        Button(action: onTap) {
            HStack(spacing: 5.5) {
                if whoopConnected {
                    WhoopStrapMicroIcon(isCharging: isCharging)
                } else if helioConnected {
                    if helioTelemetry.isSyncingDirectHistory {
                        ProgressView()
                            .scaleEffect(0.58)
                            .frame(width: 12, height: 12)
                    } else {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(HomeRedesignPalette.sleepAccent)
                    }
                }

                Image(systemName: "heart.fill")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(HomeRedesignPalette.hrLine)

                Text(shownBpm.map { "\($0) ppm" } ?? "-- ppm")
                    .font(ImprovingFont.caption(12.5))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundColor(HomeRedesignPalette.textPrimary)
                    .contentTransition(.numericText())

                if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(HomeRedesignPalette.recoveryAccent)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(
                AiLiquidGlassCapsule(tint: isCharging ? HomeRedesignPalette.recoveryAccent : nil)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shownBpm.map { "Frecuencia cardíaca \($0) pulsaciones por minuto" } ?? "Sin frecuencia cardíaca")
    }
}

/// Open, refined circular gauge preserving 100% of Improving's dynamic semantic colors:
/// - Recovery: Red (<34%), Amber (34–66%), Emerald (>=67%)
/// - Strain: Optimal target-zone highlight + boundary ticks + dynamic amber -> orange -> red overreach shift!
/// - Sleep: Calm slate/sky blue
struct HomeHeroRingGauge: View {
    let progress: Double
    let centerText: String
    let label: String
    let kind: GaugeKind
    let diameter: CGFloat
    var targetRange: ClosedRange<Double>? = nil
    let hasData: Bool
    let showSubtleZeroTick: Bool

    private var clampedProgress: Double {
        min(max(progress, 0.0), 1.0)
    }

    private var overreachFraction: Double {
        guard kind == .strain, hasData, let tr = targetRange, clampedProgress > tr.upperBound else { return 0 }
        let headroom = max(1.0 - tr.upperBound, 0.08)
        return min(max((clampedProgress - tr.upperBound) / headroom, 0), 1)
    }

    private var resolvedRingColor: Color {
        switch kind {
        case .strain:
            if overreachFraction > 0 {
                return Color.lerp(HomeRedesignPalette.strainAccent, BevelColors.coralHigh, t: min(overreachFraction * 1.15, 1.0))
            }
            return HomeRedesignPalette.strainAccent
        case .recovery:
            if hasData {
                if clampedProgress < 0.34 {
                    return HomeRedesignPalette.coralPillFg
                }
                if clampedProgress < 0.67 {
                    return HomeRedesignPalette.strainAccent
                }
            }
            return HomeRedesignPalette.recoveryAccent
        case .sleep:
            return HomeRedesignPalette.sleepAccent
        }
    }

    var body: some View {
        let drawnProgress: Double = {
            if !hasData { return showSubtleZeroTick ? 0.025 : 0.0 }
            if clampedProgress <= 0.0 && showSubtleZeroTick { return 0.025 }
            return max(clampedProgress, 0.035)
        }()
        let ringColor = resolvedRingColor
        let effectiveVisible = hasData || showSubtleZeroTick
        let dark = HomeRedesignPalette.isDark

        VStack(spacing: 10) {
            ZStack {
                // Sculpted smoked-crystal recessed glass ring channel
                Circle()
                    .stroke(HomeRedesignPalette.ringTrack, lineWidth: 9.0)
                    .frame(width: diameter, height: diameter)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(dark ? 0.16 : 0.85),
                                        Color.white.opacity(dark ? 0.03 : 0.18),
                                        Color.clear
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.9
                            )
                            .frame(width: diameter + 8.5, height: diameter + 8.5)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                Color.white.opacity(dark ? 0.06 : 0.35),
                                lineWidth: 0.7
                            )
                            .frame(width: diameter - 8.5, height: diameter - 8.5)
                    )

                // Optimal target effort band & subtle boundary ticks on the Strain ring
                if effectiveVisible, let tr = targetRange {
                    let lo = min(max(tr.lowerBound, 0.0), 0.98)
                    let hi = min(max(tr.upperBound, lo + 0.03), 1.0)
                    Circle()
                        .trim(from: CGFloat(lo), to: CGFloat(hi))
                        .stroke(
                            HomeRedesignPalette.strainAccent.opacity(dark ? 0.28 : 0.24),
                            style: StrokeStyle(lineWidth: 9.0, lineCap: .butt)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: diameter, height: diameter)

                    Canvas { ctx, sz in
                        let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
                        let r = diameter / 2
                        for frac in [lo, hi] {
                            let rad = (-90.0 + frac * 360.0) * .pi / 180.0
                            var tick = Path()
                            tick.move(to: CGPoint(x: c.x + (r - 4.4) * cos(rad), y: c.y + (r - 4.4) * sin(rad)))
                            tick.addLine(to: CGPoint(x: c.x + (r + 4.4) * cos(rad), y: c.y + (r + 4.4) * sin(rad)))
                            ctx.stroke(
                                tick,
                                with: .color(HomeRedesignPalette.textSecondary.opacity(0.62)),
                                style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
                            )
                        }
                    }
                    .frame(width: diameter + 10, height: diameter + 10)
                    .allowsHitTesting(false)
                }

                // Luminous bioluminescent liquid progress arc + outer ambient radiance + glass highlight core
                if drawnProgress > 0 {
                    Circle()
                        .trim(from: 0, to: CGFloat(drawnProgress))
                        .stroke(
                            ringColor.opacity(dark ? 0.42 : 0.20),
                            style: StrokeStyle(lineWidth: 12.5, lineCap: .round)
                        )
                        .blur(radius: dark ? 6.5 : 3.5)
                        .rotationEffect(.degrees(-90))
                        .frame(width: diameter, height: diameter)
                        .allowsHitTesting(false)

                    Circle()
                        .trim(from: 0, to: CGFloat(drawnProgress))
                        .stroke(
                            AngularGradient(
                                gradient: Gradient(colors: [
                                    ringColor.opacity(0.84),
                                    ringColor,
                                    ringColor.opacity(0.96),
                                    ringColor
                                ]),
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 9.0, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: diameter, height: diameter)
                        .animation(.spring(response: 0.55, dampingFraction: 0.86), value: drawnProgress)
                }

                Text(effectiveVisible ? centerText : "--")
                    .font(ImprovingFont.metricTile(20))
                    .monospacedDigit()
                    .foregroundColor(effectiveVisible ? HomeRedesignPalette.textPrimary : HomeRedesignPalette.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(width: diameter, height: diameter)

            Text(label)
                .font(ImprovingFont.caption(12.5))
                .foregroundColor(HomeRedesignPalette.textSecondary)
                .lineLimit(1)
        }
    }
}

/// Serene AI Coaching summary card matching the redesign (sparkles badge, headline, body, metadata + "Hablar con IA >" pill).
struct HomeRedesignedAiCoachingCard: View {
    var store: ImprovingStore
    let onAskMore: () -> Void

    @State private var clockTick: Int = 0
    @State private var lastShownCard: SectionCoachingCard? = nil

    var body: some View {
        let freshCard = store.coachingCard(for: .hoy)
        let card = freshCard ?? lastShownCard
        let loading = store.isLoadingCoaching(for: .hoy)
        let taskKey = "\(store.coachingSlotKey(for: .hoy))_\(clockTick)"

        let coreLiveState = store.liveCoreMascotState(
            isThinking: loading || store.isCoachThinking
        )
        let cardMistTint: Color = {
            switch coreLiveState {
            case .liveWorkout: return HomeRedesignPalette.hrLine
            case .peakWindow: return Color(hex: 0xEAB308)
            case .highStress: return Color(hex: 0xD946EF)
            case .fatigue, .overreaching: return HomeRedesignPalette.strainAccent
            case .restSleep, .lowBattery, .morningCalibrating: return HomeRedesignPalette.sleepAccent
            case .vagalCalm: return Color(hex: 0x2CE0D2)
            default: return HomeRedesignPalette.recoveryAccent
            }
        }()

        HomeSurfaceCard(cornerRadius: 24, ambientTint: cardMistTint) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 11) {
                    CoreMascotMiniBadge(size: 32, state: coreLiveState)

                    if let c = card {
                        Text("\(c.emoji) \(c.headline)")
                            .font(ImprovingFont.cardTitle(15.5))
                            .foregroundColor(HomeRedesignPalette.textPrimary)
                            .lineLimit(2)
                    } else {
                        Text("Resumen inteligente de hoy")
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(HomeRedesignPalette.textPrimary)
                    }

                    Spacer(minLength: 4)

                    if loading {
                        ProgressView()
                            .scaleEffect(0.72)
                            .tint(HomeRedesignPalette.sleepAccent)
                    }
                }

                if let c = card {
                    Text(c.body)
                        .font(ImprovingFont.body(13.5))
                        .foregroundColor(HomeRedesignPalette.textSecondary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .center, spacing: 8) {
                        Button {
                            AppHaptics.selection()
                            store.refreshCoachingIfNeeded(for: .hoy, force: true)
                        } label: {
                            Text("Act. \(c.generatedAtLabel) · Próx. \(c.nextUpdateLabel)")
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(HomeRedesignPalette.textMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Actualizar resumen de IA")

                        Spacer(minLength: 4)

                        if store.isAIEnabled {
                            Button {
                                AppHaptics.lightImpact()
                                onAskMore()
                            } label: {
                                HStack(spacing: 4) {
                                    Text("Hablar con IA")
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.semibold)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .bold))
                                }
                                .foregroundColor(HomeRedesignPalette.bluePillFg)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7.5)
                                .background(AiLiquidGlassCapsule(tint: HomeRedesignPalette.sleepAccent))
                                .shadow(
                                    color: HomeRedesignPalette.sleepAccent.opacity(HomeRedesignPalette.isDark ? 0.30 : 0.14),
                                    radius: 10,
                                    x: 0,
                                    y: 2
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                } else {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.78)
                        Text("Preparando tu lectura diaria personalizada…")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(HomeRedesignPalette.textSecondary)
                    }
                    .padding(.vertical, 4)
                }
            }
            .padding(18)
        }
        .task(id: taskKey) {
            if let existing = store.coachingCard(for: .hoy) {
                lastShownCard = existing
                return
            }
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            store.refreshCoachingIfNeeded(for: .hoy)
        }
        .onChange(of: store.coachingCard(for: .hoy)?.headline) { _, _ in
            if let latest = store.coachingCard(for: .hoy) {
                lastShownCard = latest
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            clockTick += 1
        }
    }
}

/// Unified "Estrés de hoy" (4-zone segmented bar with live indicator dot) + embedded "Batería" capsule!
struct HomeUnifiedStressAndBatteryCard: View {
    var store: ImprovingStore
    let hasStressData: Bool
    let hasEnergyData: Bool
    let onTapStress: () -> Void
    let onTapBattery: () -> Void

    private var activeZoneIndex: Int {
        let score = min(max(store.displayStressScore, 0), 100)
        if score <= 25 { return 0 }
        if score <= 50 { return 1 }
        if score <= 75 { return 2 }
        return 3
    }

    private var zoneBadgeColors: (bg: Color, fg: Color) {
        guard hasStressData else { return (HomeRedesignPalette.nestedTile, HomeRedesignPalette.textMuted) }
        switch activeZoneIndex {
        case 0: return (HomeRedesignPalette.bluePillBg, HomeRedesignPalette.bluePillFg)
        case 1: return (HomeRedesignPalette.emeraldPillBg, HomeRedesignPalette.emeraldPillFg)
        case 2: return (HomeRedesignPalette.amberPillBg, HomeRedesignPalette.amberPillFg)
        default: return (HomeRedesignPalette.coralPillBg, HomeRedesignPalette.coralPillFg)
        }
    }

    private var activeZoneThumbColor: Color {
        switch activeZoneIndex {
        case 0: return HomeRedesignPalette.stressRestActive
        case 1: return HomeRedesignPalette.stressLowActive
        case 2: return HomeRedesignPalette.stressMedActive
        default: return HomeRedesignPalette.stressHighActive
        }
    }

    private var batteryTint: Color {
        guard hasEnergyData else { return HomeRedesignPalette.textMuted }
        let p = store.energyPercent
        if p >= 45 { return HomeRedesignPalette.recoveryAccent }
        if p >= 25 { return HomeRedesignPalette.strainAccent }
        return HomeRedesignPalette.coralPillFg
    }

    var body: some View {
        let badgeCols = zoneBadgeColors
        let scoreNorm = min(max(Double(store.displayStressScore) / 100.0, 0.02), 0.98)
        let stressDisplayText: String = {
            guard hasStressData else { return "--" }
            let val = store.formatStressScore(store.displayStressScore)
            return "\(val) · \(store.stressStatusLabel)"
        }()
        let minTxt = store.stressMin.map { store.formatStressScore($0) } ?? "--"
        let avgTxt = store.stressAvg.map { store.formatStressScore($0) } ?? "--"
        let maxTxt = store.stressMax.map { store.formatStressScore($0) } ?? "--"

        HomeSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 14) {
                // Upper Stress Interactive Section -> .estres
                Button(action: onTapStress) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .center, spacing: 8) {
                            Text("Estrés de hoy")
                                .font(ImprovingFont.cardTitle(16))
                                .foregroundColor(HomeRedesignPalette.textPrimary)
                                .lineLimit(1)

                            Text(stressDisplayText)
                                .font(ImprovingFont.microLabel(11))
                                .monospacedDigit()
                                .foregroundColor(badgeCols.fg)
                                .padding(.horizontal, 9.5)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(badgeCols.bg)
                                        .overlay(
                                            Capsule(style: .continuous)
                                                .strokeBorder(badgeCols.fg.opacity(HomeRedesignPalette.isDark ? 0.34 : 0.22), lineWidth: 0.75)
                                        )
                                )
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Text("Mín \(minTxt) · Med \(avgTxt) · Máx \(maxTxt)")
                                .font(ImprovingFont.caption(11))
                                .monospacedDigit()
                                .foregroundColor(HomeRedesignPalette.textMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }

                        // 4-Segment Liquid-Glass Stress Track with Refractive Crystal Droplet Indicator
                        VStack(spacing: 7) {
                            GeometryReader { geo in
                                let w = max(geo.size.width, 1)
                                let segGap: CGFloat = 6
                                let segW = max((w - segGap * 3) / 4.0, 4)
                                let dark = HomeRedesignPalette.isDark

                                ZStack(alignment: .leading) {
                                    HStack(spacing: segGap) {
                                        zoneSegment(index: 0, width: segW)
                                        zoneSegment(index: 1, width: segW)
                                        zoneSegment(index: 2, width: segW)
                                        zoneSegment(index: 3, width: segW)
                                    }

                                    if hasStressData {
                                        let thumbX = min(max(CGFloat(scoreNorm) * w, 8), w - 8)
                                        ZStack {
                                            Circle()
                                                .fill(activeZoneThumbColor.opacity(dark ? 0.42 : 0.22))
                                                .frame(width: 20, height: 20)
                                                .blur(radius: 4)
                                            Circle()
                                                .fill(
                                                    RadialGradient(
                                                        colors: [Color.white, activeZoneThumbColor.opacity(0.85)],
                                                        center: .topLeading,
                                                        startRadius: 1,
                                                        endRadius: 9
                                                    )
                                                )
                                                .frame(width: 14, height: 14)
                                                .overlay(
                                                    Circle()
                                                        .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.2)
                                                )
                                                .shadow(color: activeZoneThumbColor.opacity(dark ? 0.60 : 0.30), radius: 5, y: 1)
                                        }
                                        .position(x: thumbX, y: 7)
                                    }
                                }
                            }
                            .frame(height: 16)

                            HStack(spacing: 6) {
                                zoneLabel("Descanso", index: 0)
                                zoneLabel("Bajo", index: 1)
                                zoneLabel("Medio", index: 2)
                                zoneLabel("Alto", index: 3)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // Embedded Nested Smoked-Glass Battery Row -> .energia
                Button(action: onTapBattery) {
                    HomeNestedTile(cornerRadius: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(batteryTint)
                                .shadow(color: batteryTint.opacity(HomeRedesignPalette.isDark ? 0.45 : 0.15), radius: 4)

                            Text("Batería")
                                .font(ImprovingFont.caption(13.5))
                                .fontWeight(.medium)
                                .foregroundColor(HomeRedesignPalette.textPrimary)

                            AiLiquidProgressBar(
                                fraction: hasEnergyData ? Double(store.energyPercent) / 100.0 : 0.0,
                                tint: batteryTint,
                                height: 7.0
                            )

                            Text(hasEnergyData ? "\(store.energyPercent)%" : "--")
                                .font(ImprovingFont.cardTitle(14.5))
                                .monospacedDigit()
                                .foregroundColor(hasEnergyData ? HomeRedesignPalette.textPrimary : HomeRedesignPalette.textMuted)
                                .frame(minWidth: 38, alignment: .trailing)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 11)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
    }

    private func zoneSegment(index: Int, width: CGFloat) -> some View {
        let isActive = hasStressData && activeZoneIndex == index
        let dark = HomeRedesignPalette.isDark
        let fill: Color = {
            switch index {
            case 0: return isActive ? HomeRedesignPalette.stressRestActive : HomeRedesignPalette.stressRestInactive
            case 1: return isActive ? HomeRedesignPalette.stressLowActive : HomeRedesignPalette.stressLowInactive
            case 2: return isActive ? HomeRedesignPalette.stressMedActive : HomeRedesignPalette.stressMedInactive
            default: return isActive ? HomeRedesignPalette.stressHighActive : HomeRedesignPalette.stressHighInactive
            }
        }()
        return Capsule(style: .continuous)
            .fill(fill)
            .overlay(
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(isActive ? (dark ? 0.46 : 0.55) : (dark ? 0.08 : 0.30)), Color.clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .frame(width: width, height: 7.5)
            .shadow(color: isActive ? fill.opacity(dark ? 0.62 : 0.32) : .clear, radius: isActive ? 7 : 0)
    }

    private func zoneLabel(_ title: String, index: Int) -> some View {
        let isActive = hasStressData && activeZoneIndex == index
        return Text(title)
            .font(ImprovingFont.caption(11))
            .fontWeight(isActive ? .semibold : .regular)
            .foregroundColor(isActive ? HomeRedesignPalette.textPrimary : HomeRedesignPalette.textMuted)
            .frame(maxWidth: .infinity)
            .lineLimit(1)
    }
}

/// Compact 3x2 Monitor de salud mini-tile with personal baseline range bar & dot!
struct HomeHealthMiniTileView: View {
    let title: String
    let value: String
    let unit: String
    let systemIcon: String
    let evaluation: VitalEvaluation
    let onTap: () -> Void

    private var statusColor: Color {
        switch evaluation.severity {
        case .noData: return HomeRedesignPalette.textMuted
        case .optimalExcellent: return HomeRedesignPalette.bluePillFg
        case .normal: return HomeRedesignPalette.emeraldPillFg
        case .borderlineWarning: return HomeRedesignPalette.amberPillFg
        case .alertOutOfRange: return HomeRedesignPalette.coralPillFg
        }
    }

    private var shortStatusLabel: String {
        switch evaluation.severity {
        case .noData: return "Sin datos"
        case .optimalExcellent: return "Óptimo"
        case .normal: return "Normal"
        case .borderlineWarning:
            return evaluation.isAboveBand ? "Alto" : (evaluation.isBelowBand ? "Bajo" : "Límite")
        case .alertOutOfRange:
            return evaluation.isAboveBand ? "Alto" : (evaluation.isBelowBand ? "Bajo" : "Fuera")
        }
    }

    var body: some View {
        Button(action: onTap) {
            HomeNestedTile(cornerRadius: 15) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 4) {
                        Image(systemName: systemIcon)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(HomeRedesignPalette.textMuted)
                        Text(title)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(HomeRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                        Text(value)
                            .font(ImprovingFont.cardTitle(16))
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .foregroundColor(evaluation.severity == .noData ? HomeRedesignPalette.textMuted : HomeRedesignPalette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.68)

                        if !unit.isEmpty && evaluation.severity != .noData {
                            Text(unit)
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(HomeRedesignPalette.textMuted)
                                .lineLimit(1)
                        }
                    }

                    // Mini horizontal range bar with center normal band & live colored dot
                    GeometryReader { geo in
                        let w = max(geo.size.width, 1)
                        let pos = min(max(evaluation.normalizedPosition, 0.08), 0.92)
                        ZStack(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(HomeRedesignPalette.rangeTrack)
                                .frame(height: 4.5)

                            // Personal normal band highlight (24% ... 76%)
                            Capsule(style: .continuous)
                                .fill(HomeRedesignPalette.rangeNormalZone)
                                .frame(width: w * 0.52, height: 4.5)
                                .offset(x: w * 0.24)

                            if evaluation.severity != .noData {
                                Circle()
                                    .fill(statusColor)
                                    .frame(width: 9, height: 9)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white.opacity(HomeRedesignPalette.isDark ? 0.55 : 0.85), lineWidth: 0.9)
                                    )
                                    .shadow(color: statusColor.opacity(HomeRedesignPalette.isDark ? 0.65 : 0.30), radius: 4)
                                    .position(x: w * CGFloat(pos), y: 4.5)
                            }
                        }
                    }
                    .frame(height: 8.5)

                    Text(shortStatusLabel)
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.medium)
                        .foregroundColor(evaluation.severity == .normal
                                         ? (HomeRedesignPalette.isDark ? HomeRedesignPalette.emeraldPillFg : HomeRedesignPalette.textSecondary)
                                         : statusColor)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 11)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Redesigned Carga cardíaca card with 4-segment zone bar (Desentr., Mant., Prod., Sobrec.)
struct HomeCardioLoadCard: View {
    let analysis: TrainingLoadAnalysis
    let onTap: () -> Void

    private var activeSegmentIndex: Int {
        switch analysis.currentState {
        case .calibrating, .detraining: return 0
        case .maintaining, .peaking: return 1
        case .productive: return 2
        case .fatigued, .overtraining: return 3
        }
    }

    private var activeSegmentColor: Color {
        switch analysis.currentState {
        case .calibrating: return HomeRedesignPalette.textMuted
        case .detraining: return HomeRedesignPalette.sleepAccent
        case .peaking: return BevelColors.bioTeal
        case .maintaining, .productive: return HomeRedesignPalette.recoveryAccent
        case .fatigued: return HomeRedesignPalette.strainAccent
        case .overtraining: return HomeRedesignPalette.coralPillFg
        }
    }

    private var stateBadgeBg: Color {
        guard analysis.hasAnyData else { return HomeRedesignPalette.nestedTile }
        switch analysis.currentState {
        case .calibrating: return HomeRedesignPalette.nestedTile
        case .detraining: return HomeRedesignPalette.bluePillBg
        case .peaking, .maintaining, .productive: return HomeRedesignPalette.emeraldPillBg
        case .fatigued: return HomeRedesignPalette.amberPillBg
        case .overtraining: return HomeRedesignPalette.coralPillBg
        }
    }

    private var stateBadgeFg: Color {
        guard analysis.hasAnyData else { return HomeRedesignPalette.textSecondary }
        switch analysis.currentState {
        case .calibrating: return HomeRedesignPalette.textSecondary
        case .detraining: return HomeRedesignPalette.bluePillFg
        case .peaking, .maintaining, .productive: return HomeRedesignPalette.emeraldPillFg
        case .fatigued: return HomeRedesignPalette.amberPillFg
        case .overtraining: return HomeRedesignPalette.coralPillFg
        }
    }

    var body: some View {
        let labels = ["Desentr.", "Mant.", "Prod.", "Sobrec."]
        Button(action: onTap) {
            HomeSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "figure.run")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(HomeRedesignPalette.textSecondary)
                            Text("Carga cardíaca")
                                .font(ImprovingFont.cardTitle(16))
                                .foregroundColor(HomeRedesignPalette.textPrimary)
                        }

                        Text(analysis.hasAnyData ? analysis.currentState.rawValue : "Sin datos")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.medium)
                            .foregroundColor(stateBadgeFg)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Capsule(style: .continuous).fill(stateBadgeBg))
                            .overlay(Capsule(style: .continuous).strokeBorder(stateBadgeFg.opacity(0.18), lineWidth: 0.7))
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        Text(analysis.hasAnyData ? "\(analysis.currentLoad)" : "--")
                            .font(ImprovingFont.metricTile(22))
                            .monospacedDigit()
                            .foregroundColor(analysis.hasAnyData ? HomeRedesignPalette.textPrimary : HomeRedesignPalette.textMuted)
                    }

                    HStack(spacing: 8) {
                        ForEach(0..<4, id: \.self) { idx in
                            let isActive = analysis.hasAnyData && idx == activeSegmentIndex
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .top) {
                                    Capsule(style: .continuous)
                                        .fill(isActive ? activeSegmentColor : HomeRedesignPalette.ringTrack)
                                        .overlay(
                                            Capsule(style: .continuous)
                                                .strokeBorder(
                                                    Color.white.opacity(isActive ? (HomeRedesignPalette.isDark ? 0.32 : 0.55) : (HomeRedesignPalette.isDark ? 0.06 : 0.40)),
                                                    lineWidth: 0.6
                                                )
                                        )
                                    if isActive {
                                        Capsule(style: .continuous)
                                            .fill(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(0.50), Color.clear],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                )
                                            )
                                            .frame(height: 2.6)
                                            .padding(.horizontal, 1.5)
                                            .padding(.top, 0.5)
                                    }
                                }
                                .frame(height: 7)
                                .shadow(color: isActive ? activeSegmentColor.opacity(HomeRedesignPalette.isDark ? 0.52 : 0.26) : .clear, radius: 6, y: 0)
                                Text(labels[idx])
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(isActive ? .semibold : .regular)
                                    .foregroundColor(isActive ? HomeRedesignPalette.textPrimary : HomeRedesignPalette.textMuted)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(16)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Redesigned Alimentos de hoy card with calorie progress bar + 3 nested macro pills (Prot / Carbs / Grasas).
struct HomeNutritionRedesignCard: View {
    var store: ImprovingStore
    let onTap: () -> Void

    var body: some View {
        let goals = store.effectiveNutritionGoals
        let kcal = store.totalCaloriesToday
        let protG = store.totalProteinToday
        let carbsG = store.totalCarbsToday
        let fatG = store.totalFatToday
        let rawKcalRatio = Double(kcal) / Double(max(goals.kcal, 1))
        let kcalFrac = min(max(rawKcalRatio, 0.0), 1.0)
        let rawProtRatio = Double(protG) / Double(max(goals.proteinG, 1))
        let rawCarbsRatio = Double(carbsG) / Double(max(goals.carbsG, 1))
        let rawFatRatio = Double(fatG) / Double(max(goals.fatG, 1))
        let scoreOpt = store.foodQualityScore
        let scoreStatus = store.nutritionScoreStatus(for: scoreOpt)
        let kcalBarTint: Color = {
            if rawKcalRatio > 1.15 { return HomeRedesignPalette.coralPillFg }
            if rawKcalRatio > 1.04 { return HomeRedesignPalette.strainAccent }
            if scoreOpt != nil { return scoreStatus.color }
            return HomeRedesignPalette.recoveryAccent
        }()

        Button(action: onTap) {
            HomeSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 13) {
                    HStack(alignment: .center, spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: "fork.knife")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(HomeRedesignPalette.textSecondary)
                            Text("Alimentos de hoy")
                                .font(ImprovingFont.cardTitle(16))
                                .foregroundColor(HomeRedesignPalette.textPrimary)
                        }
                        if let sc = scoreOpt {
                            Text("\(sc)")
                                .font(ImprovingFont.microLabel(10.5))
                                .monospacedDigit()
                                .foregroundColor(scoreStatus.color)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Capsule(style: .continuous).fill(scoreStatus.color.opacity(0.14)))
                        }
                        Spacer()
                        Text(kcal > 0 ? "\(kcal) kcal" : "- - kcal")
                            .font(ImprovingFont.caption(13))
                            .monospacedDigit()
                            .foregroundColor(kcal > 0 ? (rawKcalRatio > 1.15 ? HomeRedesignPalette.coralPillFg : HomeRedesignPalette.textPrimary) : HomeRedesignPalette.textMuted)
                    }

                    AiLiquidProgressBar(fraction: kcalFrac, tint: kcalBarTint, height: 6.5)

                    HStack(spacing: 8) {
                        macroNestedPill(label: "Prot", icon: "flame.fill", grams: protG, ratio: rawProtRatio, tint: NutritionPalette.proteinPink)
                        macroNestedPill(label: "Carbs", icon: "leaf.fill", grams: carbsG, ratio: rawCarbsRatio, tint: NutritionPalette.carbsAmber)
                        macroNestedPill(label: "Grasas", icon: "drop.fill", grams: fatG, ratio: rawFatRatio, tint: NutritionPalette.fatBlue)
                    }
                }
                .padding(16)
            }
        }
        .buttonStyle(.plain)
    }

    private func macroNestedPill(label: String, icon: String, grams: Int, ratio: Double, tint: Color) -> some View {
        let frac = min(max(ratio, 0.0), 1.0)
        let activeBarColor = ratio > 1.18 ? HomeRedesignPalette.coralPillFg : tint
        return HomeNestedTile(cornerRadius: 13) {
            VStack(spacing: 7) {
                HStack(spacing: 3.5) {
                    Image(systemName: icon)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(grams > 0 ? tint : HomeRedesignPalette.textMuted)
                    Text(label)
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(HomeRedesignPalette.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text("\(grams)g")
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(HomeRedesignPalette.textPrimary)
                        .lineLimit(1)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(HomeRedesignPalette.ringTrack)
                        if frac > 0 {
                            Capsule(style: .continuous)
                                .fill(activeBarColor)
                                .frame(width: max(geo.size.width * CGFloat(frac), 4))
                        }
                    }
                }
                .frame(height: 3)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 9)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Redesigned Últimos 7 días card matching both screenshots (Recup, Entrenos, Nutrición).
struct HomeWeeklyReviewRedesignCard: View {
    let summary: WeeklyReviewReport
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HomeSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 13) {
                    HStack(alignment: .center) {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar.badge.checkmark")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(HomeRedesignPalette.sleepAccent)
                            Text("Últimos 7 días")
                                .font(ImprovingFont.cardTitle(16))
                                .foregroundColor(HomeRedesignPalette.textPrimary)
                        }
                        Spacer()
                        Text(summary.dateRangeLabel)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(HomeRedesignPalette.textMuted)
                    }

                    HStack(spacing: 8) {
                        weeklyTile(
                            label: "Recup",
                            mainValue: summary.avgRecovery.map { "\($0)%" } ?? "--",
                            subValue: summary.recoveryDelta.map { $0 >= 0 ? "+\($0)" : "\($0)" },
                            subColor: (summary.recoveryDelta ?? 0) >= 0 ? HomeRedesignPalette.emeraldPillFg : HomeRedesignPalette.coralPillFg
                        )
                        weeklyTile(
                            label: "Entrenos",
                            mainValue: "\(summary.workoutsCount)",
                            subValue: "(\(summary.totalWorkoutMinutes)m)",
                            subColor: HomeRedesignPalette.textMuted
                        )
                        weeklyTile(
                            label: "Nutrición",
                            mainValue: summary.avgNutritionScore.map { "\($0)" } ?? "--",
                            subValue: summary.nutritionScoreDelta.map { $0 >= 0 ? "+\($0)" : "\($0)" },
                            subColor: (summary.nutritionScoreDelta ?? 0) >= 0 ? HomeRedesignPalette.emeraldPillFg : HomeRedesignPalette.amberPillFg
                        )
                    }
                }
                .padding(16)
            }
        }
        .buttonStyle(.plain)
    }

    private func weeklyTile(label: String, mainValue: String, subValue: String?, subColor: Color) -> some View {
        HomeNestedTile(cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(label)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(HomeRedesignPalette.textSecondary)
                    .lineLimit(1)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(mainValue)
                        .font(ImprovingFont.cardTitle(17))
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(mainValue == "--" ? HomeRedesignPalette.textMuted : HomeRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    if let sub = subValue, mainValue != "--" {
                        Text(sub)
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundColor(subColor)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 11)
        }
    }
}

// MARK: - Top Floating Sync Status Bubble

struct SyncStatusBubbleOverlay: View {
    @Environment(\.isTabActive) private var isTabActive
    let state: SyncBannerState
    var onDismiss: (() -> Void)? = nil
    @State private var spinRotation: Double = 0

    var body: some View {
        ZStack {
            if state != .hidden {
                pillContent
                    .onTapGesture {
                        onDismiss?()
                    }
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.86, anchor: .top)),
                            removal: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.86, anchor: .top))
                        )
                    )
            }
        }
        .animation(.spring(response: 0.44, dampingFraction: 0.80), value: state)
        .allowsHitTesting(state != .hidden)
    }

    @ViewBuilder
    private var pillContent: some View {
        let isSynced: Bool = {
            if case .synced = state { return true }
            return false
        }()
        let isNotice: Bool = {
            if case .notice = state { return true }
            return false
        }()
        let labelText: String = {
            switch state {
            case .hidden: return ""
            case .syncing(let t), .synced(let t), .notice(let t): return t
            }
        }()

        HStack(spacing: 7) {
            if isSynced {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundColor(BevelColors.emeraldEnd)
                    .transition(.scale.combined(with: .opacity))
            } else if isNotice {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundColor(BevelColors.amberStart)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundColor(BevelColors.skyBlue)
                    .rotationEffect(.degrees(spinRotation))
                    .onAppear {
                        spinRotation = 0
                        if isTabActive {
                            withAnimation(.linear(duration: 1.05).repeatForever(autoreverses: false)) {
                                spinRotation = 360
                            }
                        }
                    }
                    .onChange(of: isTabActive) { _, active in
                        if active {
                            spinRotation = 0
                            withAnimation(.linear(duration: 1.05).repeatForever(autoreverses: false)) {
                                spinRotation = 360
                            }
                        } else {
                            withAnimation(.linear(duration: 0.01)) { spinRotation = 0 }
                        }
                    }
                    .onDisappear {
                        spinRotation = 0
                    }
            }

            Text(labelText)
                .font(ImprovingFont.caption(12.5))
                .fontWeight(.bold)
                .foregroundColor(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(BevelColors.isDarkMode ? Color(hex: 0x1E2332).opacity(0.96) : Color(hex: 0x171A22).opacity(0.94))
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    isSynced
                        ? BevelColors.emeraldEnd.opacity(0.55)
                        : (isNotice ? BevelColors.amberStart.opacity(0.50) : BevelColors.skyBlue.opacity(0.45)),
                    lineWidth: 0.9
                )
        )
        .shadow(color: Color.black.opacity(0.24), radius: 12, x: 0, y: 5)
    }
}

// MARK: - Morning Briefing Check-In & Global Goal Mode Dropdown Card

struct MorningBriefingAndGoalModeCard: View {
    var store: ImprovingStore
    let onNavigate: (OverlayRoute) -> Void
    var onClose: (() -> Void)? = nil

    var body: some View {
        let brief = store.morningBriefingSnapshot

        HomeSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    Text(brief.goalMode.emoji)
                        .font(.system(size: 19))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(HomeRedesignPalette.bluePillBg))

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("BRIEFING MATUTINO")
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(HomeRedesignPalette.textMuted)
                            Text(brief.recoveryBadge)
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(HomeRedesignPalette.emeraldPillFg)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(HomeRedesignPalette.emeraldPillBg))
                        }
                        Text(brief.greetingTitle)
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(HomeRedesignPalette.textPrimary)
                    }
                    Spacer()
                    if let onClose {
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(HomeRedesignPalette.textSecondary)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(HomeRedesignPalette.nestedTile))
                        }
                        .buttonStyle(.plain)
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(GlobalGoalMode.allCases) { mode in
                            let sel = store.globalGoalMode == mode
                            Button {
                                AppHaptics.selection()
                                store.setGlobalGoalMode(mode)
                            } label: {
                                HStack(spacing: 5) {
                                    Text(mode.emoji)
                                        .font(.system(size: 13))
                                    Text(mode.rawValue)
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight(.bold)
                                }
                                .foregroundColor(sel ? .white : HomeRedesignPalette.textSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(sel ? HomeRedesignPalette.sleepAccent : HomeRedesignPalette.nestedTile))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().background(HomeRedesignPalette.divider)

                VStack(alignment: .leading, spacing: 7) {
                    Label(brief.sleepSummary, systemImage: "moon.stars.fill")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(HomeRedesignPalette.textPrimary)
                    Label(brief.effortPlanText, systemImage: "flame.fill")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(HomeRedesignPalette.strainAccent)
                    Label(brief.nutritionPlanText, systemImage: "fork.knife")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(HomeRedesignPalette.recoveryAccent)

                    if store.hasCustomNutritionGoalOverrides {
                        HStack(spacing: 8) {
                            Label("Metas manuales activas", systemImage: "slider.horizontal.3")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(HomeRedesignPalette.amberPillFg)
                            Spacer(minLength: 4)
                            Button {
                                AppHaptics.selection()
                                store.clearCustomNutritionGoals()
                            } label: {
                                Text("Aplicar metas del modo")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.bold)
                                    .foregroundColor(HomeRedesignPalette.bluePillFg)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(HomeRedesignPalette.bluePillBg))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(HomeRedesignPalette.amberPillBg.opacity(0.6)))
                    }

                    if let deloadTxt = brief.deloadAlertText {
                        Label(deloadTxt, systemImage: "bolt.shield.fill")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(HomeRedesignPalette.coralPillFg)
                    }

                    HStack {
                        Text(brief.goalMode.shortSubtitle)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(HomeRedesignPalette.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if store.isAIEnabled {
                            Button {
                                onNavigate(.askBevel)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "sparkles")
                                    Text("Coach IA")
                                }
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(HomeRedesignPalette.sleepAccent))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(15)
        }
    }
}

/// Isolated direct-history sync pill for Amazfit Helio Strap.
struct HelioDirectSyncBanner: View {
    var telemetry: HelioLiveTelemetryState
    let onTap: () -> Void

    var body: some View {
        if telemetry.isSyncingDirectHistory {
            Button(action: onTap) {
                HomeSurfaceCard(cornerRadius: 16) {
                    HStack(spacing: 9) {
                        ProgressView()
                            .scaleEffect(0.75)
                            .tint(HomeRedesignPalette.sleepAccent)
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("Sincronizando Amazfit Helio Strap")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(HomeRedesignPalette.textPrimary)
                            Text(telemetry.directSyncStatusText ?? "Descargando sueño, VFC nocturna y actividad directa…")
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(HomeRedesignPalette.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(HomeRedesignPalette.textMuted)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                }
            }
            .buttonStyle(.plain)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}

/// Clean in-app TestFlight update notification card.
struct AppUpdateAvailableHomeCard: View {
    let manifest: AppUpdateManifest
    let onUpdate: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HomeSurfaceCard(cornerRadius: 20) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(HomeRedesignPalette.bluePillBg)
                        .frame(width: 38, height: 38)
                    Image(systemName: "arrow.down.app.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(HomeRedesignPalette.bluePillFg)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Actualización disponible")
                            .font(ImprovingFont.cardTitle(14.5))
                            .foregroundColor(HomeRedesignPalette.textPrimary)
                        Text("v\(manifest.version)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(HomeRedesignPalette.bluePillFg)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(HomeRedesignPalette.bluePillBg))
                    }
                    if let notes = manifest.notes, !notes.isEmpty {
                        Text(notes)
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(HomeRedesignPalette.textSecondary)
                            .lineLimit(2)
                    }
                    Text(
                        manifest.isLikelyProcessingInTestFlight
                        ? "Build #\(manifest.build) · Recién subida (puede tardar 2–3 min en TestFlight)"
                        : "Build #\(manifest.build) · Lista en TestFlight"
                    )
                    .font(ImprovingFont.caption(10.5))
                    .monospacedDigit()
                    .foregroundColor(HomeRedesignPalette.textMuted)
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 6) {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(HomeRedesignPalette.textMuted)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(HomeRedesignPalette.nestedTile))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Descartar aviso de actualización")

                    Button(action: onUpdate) {
                        Text("Actualizar")
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(HomeRedesignPalette.sleepAccent))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Redesigned Daytime Heart Rate Home Card (100% Interactive Scrubbing + Sleep & Workout Shading)

struct DaytimeHeartRateHomeCard: View {
    var store: ImprovingStore

    @State private var scrubbedIndex: Int? = nil

    var body: some View {
        // Read O(1)-cached base summary WITHOUT observing 1 Hz BLE heartbeats so the 24h Canvas chart
        // NEVER redraws every second; only the tiny `DaytimeHeartRateLiveHeaderRow` updates at 1 Hz!
        let summary = store.intradayHeartRateSummary(includeLiveTelemetry: false)
        let sleepWindowMinutes = store.sleepWindowMinutes
        let isToday = (store.dayOffset == 0)
        let samples = summary.samples
        let activePt: TimedBiometricPoint? = scrubbedIndex.flatMap { idx in
            (idx >= 0 && idx < samples.count) ? samples[idx] : nil
        }

        if !summary.hasData {
            DaytimeHeartRateNoCurveCard(
                whoopTelemetry: store.liveBleTelemetry,
                helioTelemetry: store.helioTelemetry,
                whoopConnected: store.whoopConnected,
                helioConnected: store.helioConnected,
                isToday: isToday,
                restingHrBpm: summary.restingHrBpm,
                whoopDeviceName: store.whoopDeviceName
            )
        } else {
            let vals = samples.map(\.value)
            let rawMin = min(vals.min() ?? 45, Double(summary.restingHrBpm ?? 60))
            let rawMax = max(vals.max() ?? 110, rawMin + 24)
            let yPad = max((rawMax - rawMin) * 0.14, 5.0)
            let yMin = max(30.0, floor((rawMin - yPad) / 5.0) * 5.0)
            let yMax = min(230.0, ceil((rawMax + yPad) / 5.0) * 5.0)
            let ySpan = max(yMax - yMin, 10.0)
            let hrStroke = HomeRedesignPalette.hrLine

            HomeSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    // Isolated 1 Hz header row: Heart icon + Title + Live/Scrubbed pill + Hero BPM
                    DaytimeHeartRateLiveHeaderRow(
                        whoopTelemetry: store.liveBleTelemetry,
                        helioTelemetry: store.helioTelemetry,
                        whoopConnected: store.whoopConnected,
                        helioConnected: store.helioConnected,
                        isToday: isToday,
                        activePt: activePt,
                        workoutBands: summary.workoutBands,
                        fallbackBpm: summary.latestBpm,
                        fallbackTimeLabel: summary.latestTimeLabel,
                        hrStroke: hrStroke
                    )

                    // Clean 24h Intraday HR Line Chart (00:00 -> 24:00) with Touch Scrubbing
                    if !samples.isEmpty {
                        VStack(spacing: 6) {
                            HStack(spacing: 6) {
                                GeometryReader { geo in
                                    let w = max(geo.size.width, 1)
                                    let h = max(geo.size.height, 1)
                                    let xForMod: (Int) -> CGFloat = { mod in
                                        let clamped = min(max(Double(mod), 0.0), 1440.0)
                                        return CGFloat(clamped / 1440.0) * w
                                    }
                                    let yForVal: (Double) -> CGFloat = { v in
                                        let norm = min(max((v - yMin) / ySpan, 0.0), 1.0)
                                        return h * (1.0 - CGFloat(norm))
                                    }

                                    Canvas { ctx, size in
                                        // Sleep window subtle band
                                        if let sw = sleepWindowMinutes {
                                            let sx = CGFloat(min(max(Double(sw.lowerBound), 0), 1440) / 1440.0) * size.width
                                            let ex = CGFloat(min(max(Double(sw.upperBound), 0), 1440) / 1440.0) * size.width
                                            if ex > sx {
                                                let rect = CGRect(x: sx, y: 0, width: ex - sx, height: size.height)
                                                ctx.fill(
                                                    Path(roundedRect: rect, cornerRadius: 6),
                                                    with: .color(HomeRedesignPalette.sleepBandFill)
                                                )
                                            }
                                        }

                                        // Workout & nap shading bands
                                        for band in summary.workoutBands {
                                            let bx = CGFloat(min(max(Double(band.range.lowerBound), 0), 1440) / 1440.0) * size.width
                                            let bex = CGFloat(min(max(Double(band.range.upperBound), 0), 1440) / 1440.0) * size.width
                                            let bw = max(bex - bx, 3.0)
                                            let rect = CGRect(x: bx, y: 0, width: bw, height: size.height)
                                            if band.isNap {
                                                ctx.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(HomeRedesignPalette.sleepBandFill))
                                            } else {
                                                ctx.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(HomeRedesignPalette.workoutAccent.opacity(0.16)))
                                                ctx.fill(Path(CGRect(x: bx, y: 0, width: bw, height: 2.0)), with: .color(HomeRedesignPalette.workoutAccent.opacity(0.75)))
                                            }
                                        }

                                        // Subtle dashed horizontal gridlines
                                        for frac in [0.06, 0.5, 0.94] as [CGFloat] {
                                            let y = size.height * frac
                                            var gp = Path()
                                            gp.move(to: CGPoint(x: 0, y: y))
                                            gp.addLine(to: CGPoint(x: size.width, y: y))
                                            ctx.stroke(
                                                gp,
                                                with: .color(HomeRedesignPalette.divider),
                                                style: StrokeStyle(lineWidth: 0.85, dash: [2.5, 3.5])
                                            )
                                        }

                                        // Split continuous segments across gaps > 40 min
                                        var segments: [[TimedBiometricPoint]] = []
                                        var cur: [TimedBiometricPoint] = []
                                        for pt in samples {
                                            if let prev = cur.last, (pt.minuteOfDay - prev.minuteOfDay) > 40 {
                                                segments.append(cur)
                                                cur = [pt]
                                            } else {
                                                cur.append(pt)
                                            }
                                        }
                                        if !cur.isEmpty { segments.append(cur) }

                                        for seg in segments {
                                            if seg.count == 1, let only = seg.first {
                                                let p = CGPoint(x: xForMod(only.minuteOfDay), y: yForVal(only.value))
                                                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.6, y: p.y - 2.6, width: 5.2, height: 5.2)), with: .color(hrStroke))
                                                continue
                                            }
                                            var line = Path()
                                            for (idx, pt) in seg.enumerated() {
                                                let p = CGPoint(x: xForMod(pt.minuteOfDay), y: yForVal(pt.value))
                                                if idx == 0 {
                                                    line.move(to: p)
                                                } else {
                                                    line.addLine(to: p)
                                                }
                                            }
                                            ctx.stroke(line, with: .color(hrStroke), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
                                        }

                                        // Active scrubbed marker OR latest terminal dot
                                        if let pt = activePt {
                                            let sx = xForMod(pt.minuteOfDay)
                                            let sy = yForVal(pt.value)
                                            var vLine = Path()
                                            vLine.move(to: CGPoint(x: sx, y: 0))
                                            vLine.addLine(to: CGPoint(x: sx, y: size.height))
                                            ctx.stroke(vLine, with: .color(hrStroke.opacity(0.55)), style: StrokeStyle(lineWidth: 1.0, dash: [3, 3]))
                                            ctx.fill(Path(ellipseIn: CGRect(x: sx - 4.5, y: sy - 4.5, width: 9, height: 9)), with: .color(HomeRedesignPalette.card))
                                            ctx.stroke(Path(ellipseIn: CGRect(x: sx - 4.5, y: sy - 4.5, width: 9, height: 9)), with: .color(hrStroke), lineWidth: 2.0)
                                        } else if let last = samples.last {
                                            let lx = xForMod(last.minuteOfDay)
                                            let ly = yForVal(last.value)
                                            ctx.fill(Path(ellipseIn: CGRect(x: lx - 3.2, y: ly - 3.2, width: 6.4, height: 6.4)), with: .color(hrStroke))
                                        }
                                    }
                                    .contentShape(Rectangle())
                                    .gesture(
                                        DragGesture(minimumDistance: 0)
                                            .onChanged { val in
                                                let dx = abs(val.translation.width)
                                                let dy = abs(val.translation.height)
                                                let isTapLike = dx < 8 && dy < 8
                                                let isHorizontal = dx >= dy * 0.65
                                                guard isTapLike || isHorizontal else { return }
                                                let tx = min(max(val.location.x, 0), w)
                                                if let nearest = samples.indices.min(by: { abs(xForMod(samples[$0].minuteOfDay) - tx) < abs(xForMod(samples[$1].minuteOfDay) - tx) }) {
                                                    if scrubbedIndex != nearest {
                                                        AppHaptics.selection()
                                                        scrubbedIndex = nearest
                                                    }
                                                }
                                            }
                                            .onEnded { _ in
                                                scrubbedIndex = nil
                                            }
                                    )
                                }
                                .frame(height: 68)

                                VStack(alignment: .trailing) {
                                    Text("\(Int(yMax.rounded()))")
                                    Spacer()
                                    Text("\(Int(yMin.rounded()))")
                                }
                                .font(ImprovingFont.microLabel(9.5))
                                .monospacedDigit()
                                .foregroundColor(HomeRedesignPalette.textMuted)
                                .frame(width: 24, height: 68)
                            }

                            HStack {
                                Text("00:00")
                                Spacer()
                                Text("06:00")
                                Spacer()
                                Text("12:00")
                                Spacer()
                                Text("18:00")
                                Spacer()
                                Text("24:00")
                            }
                            .font(ImprovingFont.microLabel(9.5))
                            .monospacedDigit()
                            .foregroundColor(HomeRedesignPalette.textMuted)
                            .padding(.trailing, 30)
                        }
                    }

                    // Bottom Stats Row: Mín 42   Media 63   Máx 121  +  [FCR 48] pill
                    HStack(spacing: 12) {
                        hrFooterStat(label: "Mín", value: summary.minBpm.map { "\($0)" } ?? "--")
                        hrFooterStat(label: "Media", value: summary.avgBpm.map { "\($0)" } ?? "--")
                        hrFooterStat(label: "Máx", value: summary.maxBpm.map { "\($0)" } ?? "--")
                        Spacer(minLength: 4)
                        if let rhr = summary.restingHrBpm {
                            Text("FCR \(rhr)")
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(HomeRedesignPalette.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule(style: .continuous).fill(HomeRedesignPalette.nestedTile))
                                .overlay(Capsule(style: .continuous).strokeBorder(HomeRedesignPalette.nestedBorder, lineWidth: 0.7))
                        } else if let src = summary.sourceLabel {
                            Text(src)
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(HomeRedesignPalette.textMuted)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(16)
            }
            .onChange(of: summary.samples) { _, _ in
                scrubbedIndex = nil
            }
        }
    }

    private func hrFooterStat(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label)
                .font(ImprovingFont.caption(12))
                .foregroundColor(HomeRedesignPalette.textSecondary)
            Text(value)
                .font(ImprovingFont.caption(12.5))
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundColor(HomeRedesignPalette.textPrimary)
        }
    }
}

/// Isolated 1 Hz header observer for `DaytimeHeartRateHomeCard` so live BLE beats update ONLY the badge & BPM text
/// without ever invalidating or redrawing the 24-hour intraday `Canvas` curve underneath!
private struct DaytimeHeartRateLiveHeaderRow: View {
    var whoopTelemetry: LiveBleTelemetryState
    var helioTelemetry: HelioLiveTelemetryState
    let whoopConnected: Bool
    let helioConnected: Bool
    let isToday: Bool
    let activePt: TimedBiometricPoint?
    let workoutBands: [HeartRateActivityBand]
    let fallbackBpm: Int?
    let fallbackTimeLabel: String?
    let hrStroke: Color

    private func formatMinute(_ minOfDay: Int) -> String {
        String(format: "%02d:%02d", (minOfDay / 60) % 24, minOfDay % 60)
    }

    var body: some View {
        let liveBandHr: Int? = isToday
            ? ((whoopConnected ? whoopTelemetry.liveHrBpm : nil) ?? (helioConnected ? helioTelemetry.liveHrBpm : nil))
                .flatMap { (28...235).contains($0) ? $0 : nil }
            : nil
        let isLive = (liveBandHr != nil)
        let displayBpm: Int? = activePt.map { Int($0.value.rounded()) } ?? liveBandHr ?? fallbackBpm

        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "heart.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(hrStroke)

            Text("Frecuencia cardíaca")
                .font(ImprovingFont.cardTitle(16))
                .foregroundColor(HomeRedesignPalette.textPrimary)
                .lineLimit(1)

            if let pt = activePt {
                let activeBand = workoutBands.first { $0.range.contains(pt.minuteOfDay) }
                let pillTint = (activeBand != nil && activeBand?.isNap == false) ? HomeRedesignPalette.workoutAccent : hrStroke
                HStack(spacing: 4) {
                    Text(formatMinute(pt.minuteOfDay))
                    if let band = activeBand {
                        Text("· \(band.title)")
                            .lineLimit(1)
                    }
                }
                .font(ImprovingFont.microLabel(10))
                .monospacedDigit()
                .foregroundColor(pillTint)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule(style: .continuous).fill(pillTint.opacity(0.15)))
            } else if isLive && isToday {
                HStack(spacing: 4) {
                    Circle()
                        .fill(HomeRedesignPalette.emeraldPillFg)
                        .frame(width: 5.5, height: 5.5)
                    Text("En directo")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(HomeRedesignPalette.emeraldPillFg)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Capsule(style: .continuous).fill(HomeRedesignPalette.emeraldPillBg))
            } else if let tLbl = fallbackTimeLabel {
                Text(tLbl)
                    .font(ImprovingFont.microLabel(10))
                    .monospacedDigit()
                    .foregroundColor(HomeRedesignPalette.textMuted)
            }

            Spacer(minLength: 4)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(displayBpm.map { "\($0)" } ?? "--")
                    .font(ImprovingFont.metricTile(22))
                    .monospacedDigit()
                    .foregroundColor(activePt != nil ? hrStroke : HomeRedesignPalette.textPrimary)
                Text("ppm")
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(HomeRedesignPalette.textSecondary)
            }
        }
    }
}

/// Isolated fallback card when no 5-minute intraday samples exist yet on `dateIso`,
/// still showing live BLE readings cleanly on Today without causing parent `HoyScreen` redraws.
private struct DaytimeHeartRateNoCurveCard: View {
    var whoopTelemetry: LiveBleTelemetryState
    var helioTelemetry: HelioLiveTelemetryState
    let whoopConnected: Bool
    let helioConnected: Bool
    let isToday: Bool
    let restingHrBpm: Int?
    let whoopDeviceName: String

    var body: some View {
        let liveBandHr: Int? = isToday
            ? ((whoopConnected ? whoopTelemetry.liveHrBpm : nil) ?? (helioConnected ? helioTelemetry.liveHrBpm : nil))
                .flatMap { (28...235).contains($0) ? $0 : nil }
            : nil

        if let bpm = liveBandHr {
            let hrStroke = HomeRedesignPalette.hrLine
            let srcLabel = whoopConnected ? whoopDeviceName : (helioConnected ? "Helio Strap" : nil)
            HomeSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(hrStroke)

                        Text("Frecuencia cardíaca")
                            .font(ImprovingFont.cardTitle(16))
                            .foregroundColor(HomeRedesignPalette.textPrimary)
                            .lineLimit(1)

                        HStack(spacing: 4) {
                            Circle()
                                .fill(HomeRedesignPalette.emeraldPillFg)
                                .frame(width: 5.5, height: 5.5)
                            Text("En directo")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(HomeRedesignPalette.emeraldPillFg)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Capsule(style: .continuous).fill(HomeRedesignPalette.emeraldPillBg))

                        Spacer(minLength: 4)

                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("\(bpm)")
                                .font(ImprovingFont.metricTile(22))
                                .monospacedDigit()
                                .foregroundColor(HomeRedesignPalette.textPrimary)
                            Text("ppm")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(HomeRedesignPalette.textSecondary)
                        }
                    }

                    HStack(spacing: 12) {
                        liveOnlyStat(label: "Mín", value: "\(bpm)")
                        liveOnlyStat(label: "Media", value: "\(bpm)")
                        liveOnlyStat(label: "Máx", value: "\(bpm)")
                        Spacer(minLength: 4)
                        if let rhr = restingHrBpm {
                            Text("FCR \(rhr)")
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(HomeRedesignPalette.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule(style: .continuous).fill(HomeRedesignPalette.nestedTile))
                                .overlay(Capsule(style: .continuous).strokeBorder(HomeRedesignPalette.nestedBorder, lineWidth: 0.7))
                        } else if let src = srcLabel {
                            Text(src)
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(HomeRedesignPalette.textMuted)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(16)
            }
        } else {
            HomeSurfaceCard(cornerRadius: 22) {
                HStack(spacing: 10) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(HomeRedesignPalette.textMuted)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Frecuencia cardíaca")
                            .font(ImprovingFont.cardTitle(15.5))
                            .foregroundColor(HomeRedesignPalette.textPrimary)
                        Text("Sin lecturas este día")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(HomeRedesignPalette.textMuted)
                    }

                    Spacer()

                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("--")
                            .font(ImprovingFont.metricTile(20))
                            .monospacedDigit()
                            .foregroundColor(HomeRedesignPalette.textMuted)
                        Text("ppm")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(HomeRedesignPalette.textMuted)
                    }
                }
                .padding(16)
            }
        }
    }

    private func liveOnlyStat(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label)
                .font(ImprovingFont.caption(12))
                .foregroundColor(HomeRedesignPalette.textSecondary)
            Text(value)
                .font(ImprovingFont.caption(12.5))
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundColor(HomeRedesignPalette.textPrimary)
        }
    }
}
