import SwiftUI

// MARK: - Scoped Home Smoked Liquid Glass Palette (Dark Obsidian Glass & Light Frosted Crystal)

private enum HomeRedesignPalette {
    static var isDark: Bool { BevelColors.isDarkMode }

    // Surfaces (delegating optical smoked-crystal glass tokens to AiRedesignPalette)
    static var canvas: Color { AiRedesignPalette.canvas }
    static var card: Color { AiRedesignPalette.card }
    static var cardBorder: Color { AiRedesignPalette.cardBorder }
    static var cardShadow: Color { AiRedesignPalette.cardShadow }
    static var nestedTile: Color { AiRedesignPalette.nestedTile }
    static var nestedBorder: Color { AiRedesignPalette.nestedBorder }
    static var pillFill: Color { isDark ? Color(hex: 0x131922) : Color(hex: 0xF5F8FB) }
    static var divider: Color { AiRedesignPalette.divider }
    static var ringTrack: Color { isDark ? Color(hex: 0x1A2029) : Color(hex: 0xD8E0E6) }
    static var rangeTrack: Color { isDark ? Color(hex: 0x1E2530) : Color(hex: 0xD9E1E7) }
    static var rangeNormalZone: Color { isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.12) }

    // Typography
    static var textPrimary: Color { AiRedesignPalette.textPrimary }
    static var textSecondary: Color { AiRedesignPalette.textSecondary }
    static var textMuted: Color { AiRedesignPalette.textMuted }

    // Organic Refined Accents (bioluminescent liquid palette)
    static var strainAccent: Color { isDark ? Color(hex: 0xE69E5B) : Color(hex: 0xC68A57) }
    static var recoveryAccent: Color { isDark ? Color(hex: 0x62D98A) : Color(hex: 0x4A9666) }
    static var sleepAccent: Color { isDark ? Color(hex: 0x73ACFF) : Color(hex: 0x527DA6) }
    static var hrLine: Color { isDark ? Color(hex: 0xE27978) : Color(hex: 0xB35E5E) }
    static var workoutAccent: Color { isDark ? Color(hex: 0xECA358) : Color(hex: 0xC98245) }
    static var sleepBandFill: Color { isDark ? Color.white.opacity(0.055) : Color(hex: 0x8AA0B2, alpha: 0.16) }

    // Soft Badges
    static var emeraldPillBg: Color { AiRedesignPalette.emeraldPillBg }
    static var emeraldPillFg: Color { AiRedesignPalette.emeraldPillFg }
    static var amberPillBg: Color { AiRedesignPalette.amberPillBg }
    static var amberPillFg: Color { AiRedesignPalette.amberPillFg }
    static var coralPillBg: Color { AiRedesignPalette.coralPillBg }
    static var coralPillFg: Color { AiRedesignPalette.coralPillFg }
    static var bluePillBg: Color { AiRedesignPalette.bluePillBg }
    static var bluePillFg: Color { AiRedesignPalette.bluePillFg }

    // 4-Zone Stress Bar Tints (Inactive & Active)
    static var stressRestInactive: Color { isDark ? Color(hex: 0x1A2736) : Color(hex: 0xCBD6E0) }
    static var stressRestActive: Color { isDark ? Color(hex: 0x73ACFF) : Color(hex: 0x5E87AD) }
    static var stressLowInactive: Color { isDark ? Color(hex: 0x152B20) : Color(hex: 0xCBE0D2) }
    static var stressLowActive: Color { isDark ? Color(hex: 0x62D98A) : Color(hex: 0x4E9869) }
    static var stressMedInactive: Color { isDark ? Color(hex: 0x33261C) : Color(hex: 0xE3D0BE) }
    static var stressMedActive: Color { isDark ? Color(hex: 0xE69E5B) : Color(hex: 0xC68A57) }
    static var stressHighInactive: Color { isDark ? Color(hex: 0x371D20) : Color(hex: 0xE2C7C7) }
    static var stressHighActive: Color { isDark ? Color(hex: 0xE27978) : Color(hex: 0xB85C5C) }
}

private struct HomeSurfaceCard<Content: View>: View {
    var cornerRadius: CGFloat = 22
    var borderColor: Color? = nil
    var ambientTint: Color? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        AiSurfaceCard(
            cornerRadius: cornerRadius,
            borderColor: borderColor,
            ambientTint: ambientTint,
            content: content
        )
    }
}

private struct HomeNestedTile<Content: View>: View {
    var cornerRadius: CGFloat = 15
    @ViewBuilder let content: () -> Content

    var body: some View {
        let dark = HomeRedesignPalette.isDark
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .background(
                ZStack {
                    shape.fill(
                        LinearGradient(
                            colors: dark
                                ? [Color(hex: 0x19202A), Color(hex: 0x12171E)]
                                : [Color(hex: 0xF2F6F9), Color(hex: 0xE8EEF3)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(dark ? 0.055 : 0.65), Color.clear],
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
                            Color.white.opacity(dark ? 0.14 : 0.85),
                            HomeRedesignPalette.nestedBorder
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
            )
    }
}

// MARK: - Redesigned HoyScreen (100% Interactive & Functional)

struct HoyScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onNavigate: (OverlayRoute) -> Void
    let onSelectHealthMetric: (HealthMetricKind) -> Void
    var onOpenWorkout: ((EffortEventItem) -> Void)? = nil

    @State private var showBriefingDropdown: Bool = false
    @State private var showShareDailySheet: Bool = false
    @State private var showEditHomeSheet: Bool = false
    @State private var editHomeFocusHealth: Bool = false
    @State private var dismissedAlertDateIso: String? = nil
    @State private var deepPullOffset: CGFloat = 0
    @State private var deepPullTriggered: Bool = false
    @State private var lastDeepPullAt: Date = .distantPast
    @State private var showAgendaSummaryExpanded: Bool = false
    @State private var showCircadianTwinSheet: Bool = false
    private let deepPullThreshold: CGFloat = 135.0

    var body: some View {
        let _ = colorScheme
        let avail = store.dataAvailability
        let respBand = store.personalVitalNormalBand(for: .respiratoryRate)
        let rhrBand = store.personalVitalNormalBand(for: .restingHeartRate)
        let hrvBand = store.personalVitalNormalBand(for: .hrv)
        let spo2Band = store.personalVitalNormalBand(for: .oxygenSaturation)
        let tempBand = store.personalVitalNormalBand(for: .wristTemperature)
        let sleepBand = store.personalVitalNormalBand(for: .sleepDuration)

        let respEval = WhoopPhysiologyEngine.evaluateVital(value: store.respRateRpm, bandLow: respBand.low, bandHigh: respBand.high, lowerIsBetter: true, hasData: avail.hasRespData)
        let rhrEval = WhoopPhysiologyEngine.evaluateVital(value: store.restingHrBpm, bandLow: rhrBand.low, bandHigh: rhrBand.high, lowerIsBetter: true, hasData: avail.hasRestingHrData)
        let hrvEval = WhoopPhysiologyEngine.evaluateVital(value: store.hrvMs, bandLow: hrvBand.low, bandHigh: hrvBand.high, higherIsBetter: true, hasData: avail.hasHrvData)
        let spo2Eval = WhoopPhysiologyEngine.evaluateVital(value: store.spo2DisplayDouble, bandLow: spo2Band.low, bandHigh: spo2Band.high, higherIsBetter: true, hasData: avail.hasSpo2Data)
        let lutealTempAllowance: Double = (store.currentCyclePhaseSnapshot?.isLutealCalibrationActive == true) ? 0.38 : 0.0
        let tempEval: VitalEvaluation = {
            if let tDelta = store.resolvedWristTempDeltaCToday {
                return WhoopPhysiologyEngine.evaluateVital(
                    value: tDelta,
                    bandLow: tempBand.low,
                    bandHigh: tempBand.high + lutealTempAllowance,
                    lowerIsBetter: true,
                    hasData: true
                )
            }
            return WhoopPhysiologyEngine.evaluateVital(value: 0, bandLow: tempBand.low, bandHigh: tempBand.high, lowerIsBetter: true, hasData: false)
        }()
        let sleepHours = Double(store.currentDaySummary?.asleepMinutes ?? 0) / 60.0
        let sleepEval = WhoopPhysiologyEngine.evaluateVital(value: sleepHours, bandLow: sleepBand.low, bandHigh: sleepBand.high, higherIsBetter: true, hasData: avail.hasSleepData)

        let evalMap: [HealthMetricKind: VitalEvaluation] = [
            .respiratoryRate: respEval,
            .restingHeartRate: rhrEval,
            .hrv: hrvEval,
            .oxygenSaturation: spo2Eval,
            .wristTemperature: tempEval,
            .sleepDuration: sleepEval
        ]
        let visibleHealthKinds = HealthMetricKind.allCases.filter { store.homeLayout.isHealthMetricVisible($0) }
        let recordedVitals = visibleHealthKinds.compactMap { evalMap[$0] }.filter { $0.severity != .noData }
        let outOfRangeCount = recordedVitals.filter { $0.severity == .borderlineWarning || $0.severity == .alertOutOfRange }.count

        let initials = store.userProfile.initials
        let compact = store.homeLayout.isCompactMode
        let hrFallbackBpm = store.intradayHeartRateSummary().latestBpm ?? store.currentDaySummary?.liveHrBpm

        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: compact ? 12 : 16) {
                // Deep deliberate pull-down overscroll sensor (>= 135 pt — zero accidental reloads!)
                GeometryReader { geo in
                    let minY = geo.frame(in: .named("hoyScrollSpace")).minY
                    Color.clear
                        .onChange(of: minY) { _, newY in
                            let clamped = max(newY, 0)
                            let quantized: CGFloat = clamped > 40 ? (floor(clamped / 6.0) * 6.0) : 0
                            if quantized != deepPullOffset {
                                deepPullOffset = quantized
                            }
                            if clamped >= deepPullThreshold && !deepPullTriggered && Date().timeIntervalSince(lastDeepPullAt) > 6.0 {
                                deepPullTriggered = true
                                lastDeepPullAt = Date()
                                Task {
                                    await store.handlePullToRefresh()
                                }
                            } else if clamped < 12 {
                                deepPullTriggered = false
                            }
                        }
                }
                .frame(height: 0)

                if deepPullOffset > 45 && store.syncBannerState == .hidden {
                    let progress = min(max((deepPullOffset - 45) / (deepPullThreshold - 45), 0), 1)
                    HStack(spacing: 8) {
                        Image(systemName: progress >= 1 ? "checkmark.circle.fill" : "arrow.down.circle")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(progress >= 1 ? HomeRedesignPalette.recoveryAccent : HomeRedesignPalette.textSecondary)
                        Text(progress >= 1 ? "Sincronizando…" : "Desliza más para sincronizar")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(HomeRedesignPalette.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .opacity(Double(min(progress * 1.4, 1.0)))
                }

                // 1. Minimalist Top Bar: < Hoy > on left · [♡ 75 ppm] + [AG] on right
                let vitalAlert = store.healthMonitorAlert(for: store.selectedDateIso)
                let headerDateText: String = {
                    if store.dayOffset == 0 { return "Hoy" }
                    if store.dayOffset == 1 { return "Ayer" }
                    return AppFormatters.dMMM.string(from: store.selectedDate).replacingOccurrences(of: ".", with: "")
                }()

                HStack(spacing: 10) {
                    // Date Selector Capsule (< Hoy >)
                    HStack(spacing: 2) {
                        Button {
                            AppHaptics.selection()
                            store.shiftDay(1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(HomeRedesignPalette.textSecondary)
                                .frame(width: 28, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        CalendarAnchorButton(store: store) {
                            Text(headerDateText)
                                .font(ImprovingFont.cardTitle(14.5))
                                .foregroundColor(HomeRedesignPalette.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, 4)
                                .frame(height: 34)
                        }

                        Button {
                            if store.dayOffset > 0 {
                                AppHaptics.selection()
                                store.shiftDay(-1)
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(store.dayOffset > 0 ? HomeRedesignPalette.textSecondary : HomeRedesignPalette.textMuted.opacity(0.35))
                                .frame(width: 28, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.dayOffset == 0)
                    }
                    .padding(.horizontal, 5)
                    .background(AiLiquidGlassCapsule())

                    Spacer(minLength: 6)

                    // Compact Live / Latest Heart-Rate Pill (isolated telemetry observer -> zero HoyScreen redraws!)
                    HomeHeaderHeartRatePill(
                        whoopTelemetry: store.liveBleTelemetry,
                        helioTelemetry: store.helioTelemetry,
                        whoopConnected: store.whoopConnected,
                        helioConnected: store.helioConnected,
                        fallbackBpm: hrFallbackBpm,
                        onTap: {
                            AppHaptics.lightImpact()
                            onNavigate(store.helioConnected && !store.whoopConnected ? .settingsHelio : .dispositivos)
                        }
                    )

                    // Profile Avatar Circle (tap -> Settings/Devices; hold/menu -> Briefing, Share, Edit Home)
                    Button {
                        AppHaptics.lightImpact()
                        onNavigate(.dispositivos)
                    } label: {
                        if store.userProfile.profilePhotoPath != nil {
                            UserProfileAvatarView(
                                photoPath: store.userProfile.profilePhotoPath,
                                initials: initials,
                                size: 36,
                                showGradientRing: false,
                                ringWidth: 0
                            )
                            .overlay(Circle().strokeBorder(AiRedesignPalette.glassRimGradient(), lineWidth: 1.0))
                            .shadow(color: AiRedesignPalette.cardShadow, radius: 8, y: 3)
                        } else {
                            Text(initials)
                                .font(ImprovingFont.microLabel(12))
                                .fontWeight(.bold)
                                .foregroundColor(HomeRedesignPalette.textPrimary)
                                .frame(width: 36, height: 36)
                                .background(AiLiquidGlassCapsule())
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                showBriefingDropdown.toggle()
                            }
                        } label: {
                            Label("Briefing matutino (\(store.globalGoalMode.rawValue))", systemImage: "sun.horizon")
                        }
                        Button {
                            showShareDailySheet = true
                        } label: {
                            Label("Compartir resumen del día", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            editHomeFocusHealth = false
                            showEditHomeSheet = true
                        } label: {
                            Label("Editar Inicio", systemImage: "slider.horizontal.3")
                        }
                        Button {
                            onNavigate(.dispositivos)
                        } label: {
                            Label("Dispositivos y Ajustes", systemImage: "gearshape")
                        }
                    }
                    .accessibilityLabel("Perfil y dispositivos")
                }

                // Expandable Morning Briefing & Goal Mode card (accessible from avatar context menu)
                if showBriefingDropdown {
                    MorningBriefingAndGoalModeCard(
                        store: store,
                        onNavigate: { route in
                            showBriefingDropdown = false
                            onNavigate(route)
                        },
                        onClose: {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                                showBriefingDropdown = false
                            }
                        }
                    )
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // Active live workout banner (VBT / Helio Cardio)
                LiveWorkoutFloatingBanner(store: store) {
                    store.openLiveWorkout()
                }

                // Helio Strap direct 0xFEE0 sync progress pill (isolated observer)
                if store.dayOffset == 0 {
                    HelioDirectSyncBanner(telemetry: store.helioTelemetry) {
                        onNavigate(.settingsHelio)
                    }
                }

                // In-app TestFlight update notification
                if let appUpdate = store.visibleAppUpdateBanner {
                    AppUpdateAvailableHomeCard(
                        manifest: appUpdate,
                        onUpdate: {
                            AppHaptics.selection()
                            store.openTestFlightForUpdate()
                        },
                        onDismiss: {
                            AppHaptics.selection()
                            withAnimation(.easeOut(duration: 0.20)) {
                                store.dismissAvailableAppUpdate()
                            }
                        }
                    )
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // Zero-fabrication onboarding prompt when no sensor has been connected yet
                if !store.hasImportedOrPairedRealData && store.realHistory.isEmpty {
                    Button { onNavigate(.dispositivos) } label: {
                        HomeSurfaceCard(cornerRadius: 20) {
                            HStack(spacing: 12) {
                                Image(systemName: "heart.text.square.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.white)
                                    .frame(width: 36, height: 36)
                                    .background(Circle().fill(HomeRedesignPalette.recoveryAccent))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Conecta Apple Salud, WHOOP o Helio Strap")
                                        .font(ImprovingFont.cardTitle(14))
                                        .foregroundColor(HomeRedesignPalette.textPrimary)
                                    Text("Sin datos inventados: conecta tu pulsera o Apple Salud para ver tu sueño, VFC, recuperación y entrenamientos reales.")
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(HomeRedesignPalette.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(HomeRedesignPalette.recoveryAccent)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                        }
                    }
                    .buttonStyle(.plain)
                }

                // Proactive Immunity Radar / Critical Vital Alert (dismissible in 1 tap)
                if dismissedAlertDateIso != store.selectedDateIso {
                    if store.proactiveImmunityRadarSnapshot.hasActiveWarning {
                        ProactiveImmunityRadarCard(store: store) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                dismissedAlertDateIso = store.selectedDateIso
                            }
                        }
                    } else if vitalAlert.isCritical {
                        HomeSurfaceCard(cornerRadius: 18) {
                            HStack(alignment: .top, spacing: 11) {
                                Button { onNavigate(.esfuerzo) } label: {
                                    HStack(alignment: .top, spacing: 11) {
                                        Image(systemName: "exclamationmark.shield.fill")
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundColor(HomeRedesignPalette.coralPillFg)
                                            .frame(width: 36, height: 36)
                                            .background(Circle().fill(HomeRedesignPalette.coralPillBg))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(vitalAlert.headline)
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(HomeRedesignPalette.coralPillFg)
                                            Text(vitalAlert.advice)
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(HomeRedesignPalette.textSecondary)
                                                .multilineTextAlignment(.leading)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        Spacer(minLength: 4)
                                    }
                                }
                                .buttonStyle(.plain)
                                Button {
                                    AppHaptics.selection()
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        dismissedAlertDateIso = store.selectedDateIso
                                    }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(HomeRedesignPalette.textMuted)
                                        .frame(width: 26, height: 26)
                                        .background(Circle().fill(HomeRedesignPalette.nestedTile))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Quitar aviso")
                            }
                            .padding(14)
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(HomeRedesignPalette.coralPillFg.opacity(0.35), lineWidth: 1.0)
                        )
                    }
                }

                // Live WHOOP flash offload bar or provisional Morning Lock pill
                if store.dayOffset == 0 && store.whoopOffloadingHistory {
                    WhoopOffloadProgressCard(telemetry: store.liveBleTelemetry, compact: true) {
                        AppHaptics.selection()
                        onNavigate(.dispositivos)
                    }
                } else if store.dayOffset == 0, let lockStatus = store.morningLockDisplayStatus, lockStatus.isProvisional {
                    Button {
                        AppHaptics.selection()
                        onNavigate(.dispositivos)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: store.whoopOffloadingHistory ? "arrow.triangle.2.circlepath" : "clock.arrow.circlepath")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(HomeRedesignPalette.amberPillFg)
                            Text(lockStatus.summary)
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .foregroundColor(HomeRedesignPalette.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("Ver")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(HomeRedesignPalette.amberPillFg)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(HomeRedesignPalette.amberPillFg)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HomeRedesignPalette.amberPillBg))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(HomeRedesignPalette.amberPillFg.opacity(0.28), lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }

                // Passive Optical Strap Fit Guard Banner
                if let fitReport = store.activePoorStrapFitBannerReport {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(HomeRedesignPalette.amberPillFg)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fitReport.headline)
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(HomeRedesignPalette.textPrimary)
                            Text(fitReport.advice)
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(HomeRedesignPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Button {
                            AppHaptics.selection()
                            store.dismissStrapFitBannerForToday()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(HomeRedesignPalette.textMuted)
                                .padding(5)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HomeRedesignPalette.amberPillBg))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(HomeRedesignPalette.amberPillFg.opacity(0.28), lineWidth: 0.8)
                    )
                }

                // Customizable Ordered Home Sections
                let visibleOrderedSections = store.homeLayout.normalizedOrder.filter { store.homeLayout.isSectionVisible($0) }
                let stressIdx = visibleOrderedSections.firstIndex(of: .stressEnergy)
                let mentalIdx = visibleOrderedSections.firstIndex(of: .mentalPhysicalStress)
                let pairMentalInsideStressBlock = (stressIdx != nil && mentalIdx != nil && abs((stressIdx ?? 0) - (mentalIdx ?? 0)) == 1)
                let mentalBeforeClassicStress = pairMentalInsideStressBlock && (mentalIdx ?? 0) < (stressIdx ?? 0)

                ForEach(visibleOrderedSections) { section in
                    homeSectionView(
                        section,
                        avail: avail,
                        visibleHealthKinds: visibleHealthKinds,
                        evalMap: evalMap,
                        recordedVitals: recordedVitals,
                        outOfRangeCount: outOfRangeCount,
                        pairMentalInsideStressBlock: pairMentalInsideStressBlock,
                        mentalBeforeClassicStress: mentalBeforeClassicStress
                    )
                }

                // Subtle Minimalist Footer Links (matches redesign mockups!)
                HStack(spacing: 24) {
                    Button {
                        AppHaptics.lightImpact()
                        editHomeFocusHealth = false
                        showEditHomeSheet = true
                    } label: {
                        Text("Editar Inicio")
                            .font(ImprovingFont.caption(13.5))
                            .fontWeight(.medium)
                            .foregroundColor(HomeRedesignPalette.textSecondary)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)

                    Button {
                        AppHaptics.lightImpact()
                        onNavigate(.allCategories)
                    } label: {
                        Text("Ver todas las categorías")
                            .font(ImprovingFont.caption(13.5))
                            .fontWeight(.medium)
                            .foregroundColor(HomeRedesignPalette.textSecondary)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 130)
        }
        .coordinateSpace(name: "hoyScrollSpace")
        .background(HomeRedesignPalette.canvas.ignoresSafeArea())
        .overlay(alignment: .top) {
            SyncStatusBubbleOverlay(state: store.syncBannerState) {
                withAnimation(.easeOut(duration: 0.2)) {
                    store.syncBannerState = .hidden
                }
            }
            .padding(.top, 10)
        }
        .sheet(isPresented: $showShareDailySheet) {
            ShareSummaryCardSheet(store: store, kind: .dailyOverview, onClose: { showShareDailySheet = false })
        }
        .sheet(isPresented: $showEditHomeSheet) {
            HomeLayoutEditorSheet(
                store: store,
                initialFocusHealthMonitor: editHomeFocusHealth,
                onClose: { showEditHomeSheet = false }
            )
        }
        .sheet(isPresented: $showCircadianTwinSheet) {
            if let snap = store.circadianDigitalTwin() {
                CircadianDigitalTwinDetailSheet(store: store, snapshot: snap)
            }
        }
    }

    @ViewBuilder
    private func homeSectionView(
        _ section: HomeSectionKind,
        avail: DataAvailabilitySnapshot,
        visibleHealthKinds: [HealthMetricKind],
        evalMap: [HealthMetricKind: VitalEvaluation],
        recordedVitals: [VitalEvaluation],
        outOfRangeCount: Int,
        pairMentalInsideStressBlock: Bool,
        mentalBeforeClassicStress: Bool
    ) -> some View {
        switch section {
        case .calendarAgenda:
            if store.dayOffset == 0,
               store.calendarSyncEnabled,
               store.effectiveCalendarPrivacyMode != .disabled,
               let calSnap = store.calendarContextSnapshot,
               (calSnap.todayBrief.eventCount > 0 || calSnap.todayBrief.bestWorkoutWindow != nil) {
                let effPrivacy = store.effectiveCalendarPrivacyMode
                HomeSurfaceCard(cornerRadius: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            AppHaptics.selection()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                showAgendaSummaryExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: "calendar.badge.clock")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundColor(HomeRedesignPalette.sleepAccent)

                                agendaAttributedSummary(brief: calSnap.todayBrief)
                                    .font(ImprovingFont.caption(13))
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                Image(systemName: "chevron.down")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(HomeRedesignPalette.textMuted)
                                    .rotationEffect(.degrees(showAgendaSummaryExpanded ? 180 : 0))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if showAgendaSummaryExpanded {
                            Divider().background(HomeRedesignPalette.divider)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Carga cognitiva: \(calSnap.todayBrief.cognitiveLoadIndex)/100")
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(HomeRedesignPalette.textSecondary)
                                    Spacer()
                                    if let early = store.upcomingEarlyWakeWarning() {
                                        Text("Mañana: \(early.label)")
                                            .font(ImprovingFont.caption(11))
                                            .foregroundColor(HomeRedesignPalette.amberPillFg)
                                    }
                                }
                                ForEach(calSnap.todayBrief.events.prefix(3)) { ev in
                                    let st = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: ev.startEpoch))
                                    Text("• \(ev.isAllDay ? "Todo el día" : st) — \(ev.promptTitle(privacyMode: effPrivacy))")
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(HomeRedesignPalette.textSecondary)
                                        .lineLimit(1)
                                }
                                if store.isAIEnabled {
                                    Button {
                                        AppHaptics.lightImpact()
                                        onNavigate(.askBevel)
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: "sparkles")
                                            Text("Preguntar al Coach cómo encajar mi día")
                                        }
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(HomeRedesignPalette.sleepAccent)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.top, 2)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
            }

        case .circadianClock:
            if let circadian = store.circadianDigitalTwin() {
                Button {
                    AppHaptics.lightImpact()
                    showCircadianTwinSheet = true
                } label: {
                    HomeSurfaceCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 6) {
                                Image(systemName: circadian.prcZone == .delay ? "moon.stars.fill" : (circadian.prcZone == .advance ? "sun.max.fill" : "clock.badge.checkmark.fill"))
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(HomeRedesignPalette.sleepAccent)
                                Text("RELOJ BIOLÓGICO · DLMO \(circadian.dlmoLabel)")
                                    .font(ImprovingFont.microLabel(10))
                                    .monospacedDigit()
                                    .foregroundColor(HomeRedesignPalette.sleepAccent)
                                Spacer()
                                if let dl = circadian.watchDaylightMinutes, dl > 0 {
                                    Text("☀ \(dl) min")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .monospacedDigit()
                                        .foregroundColor(HomeRedesignPalette.strainAccent)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(HomeRedesignPalette.nestedTile))
                                }
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(HomeRedesignPalette.textMuted)
                            }

                            HStack(spacing: 12) {
                                Label("Pico VBT \(circadian.peakStrengthLabel)", systemImage: "bolt.fill")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                    .foregroundColor(HomeRedesignPalette.recoveryAccent)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                Spacer()
                                Text(circadian.prcZone.spanishLabel)
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(HomeRedesignPalette.textSecondary)
                                    .lineLimit(1)
                            }

                            if let calAligned = circadian.calendarAlignedSummary {
                                Text(calAligned)
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(HomeRedesignPalette.sleepAccent)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 15)
                        .padding(.vertical, 12)
                    }
                }
                .buttonStyle(.plain)
            }

        case .heroRings:
            let compact = store.homeLayout.isCompactMode
            let ringSz: CGFloat = compact ? 78 : 86
            VStack(spacing: 18) {
                // Open, breathable 3-ring row directly on the canvas (with ALL original dynamic semantic colors!)
                HStack(alignment: .top, spacing: 12) {
                    Button {
                        AppHaptics.lightImpact()
                        onNavigate(.esfuerzo)
                    } label: {
                        HomeHeroRingGauge(
                            progress: store.displayEffortProgress,
                            centerText: store.displayEffortCenterText,
                            label: "Esfuerzo",
                            kind: .strain,
                            diameter: ringSz,
                            targetRange: store.optimalEffortRange,
                            hasData: avail.hasStrainData,
                            showSubtleZeroTick: true
                        )
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Esfuerzo")
                    .accessibilityValue(avail.hasStrainData ? "\(store.strainPercent) por ciento" : "Sin esfuerzo")

                    Button {
                        AppHaptics.lightImpact()
                        onNavigate(.recuperacion)
                    } label: {
                        HomeHeroRingGauge(
                            progress: avail.hasRecoveryData ? Double(store.recoveryPercent) / 100.0 : 0.0,
                            centerText: avail.hasRecoveryData ? "\(store.recoveryPercent)%" : "--",
                            label: "Recuperación",
                            kind: .recovery,
                            diameter: ringSz,
                            hasData: avail.hasRecoveryData,
                            showSubtleZeroTick: false
                        )
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Recuperación")
                    .accessibilityValue(avail.hasRecoveryData ? "\(store.recoveryPercent) por ciento" : "Sin sueño registrado")

                    Button {
                        AppHaptics.lightImpact()
                        onNavigate(.suenoDetail)
                    } label: {
                        HomeHeroRingGauge(
                            progress: avail.hasSleepData ? Double(store.displaySleepPercent) / 100.0 : 0.0,
                            centerText: avail.hasSleepData ? "\(store.displaySleepPercent)%" : "--",
                            label: "Sueño",
                            kind: .sleep,
                            diameter: ringSz,
                            hasData: avail.hasSleepData,
                            showSubtleZeroTick: false
                        )
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Sueño")
                    .accessibilityValue(avail.hasSleepData ? "\(store.displaySleepPercent) por ciento" : "Sin sueño registrado")
                }
                .padding(.top, 4)
                .padding(.horizontal, 4)

                // Separate Floating AI Coaching Card directly below the 3 rings
                if store.shouldShowEmbeddedAiMessages && !store.isCoachingMessageDismissed(for: .hoy) {
                    HomeRedesignedAiCoachingCard(
                        store: store,
                        onAskMore: {
                            store.startNewCleanChat()
                            onNavigate(.askBevel)
                        }
                    )
                }

                // Pending 1-tap Nap Confirmation cards (zero layout shift when empty)
                let pendingNaps = store.pendingNapSessionsToday
                if !pendingNaps.isEmpty {
                    VStack(spacing: 10) {
                        ForEach(pendingNaps) { nap in
                            PendingNapConfirmationCard(
                                nap: nap,
                                onConfirm: {
                                    AppHaptics.success()
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                        store.confirmNapSession(id: nap.id)
                                    }
                                },
                                onDismiss: {
                                    AppHaptics.selection()
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                        store.dismissNapSession(id: nap.id)
                                    }
                                }
                            )
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }

        case .stressEnergy:
            VStack(alignment: .leading, spacing: 14) {
                if mentalBeforeClassicStress {
                    MentalPhysicalStressHomeCard(
                        store: store,
                        showSectionHeader: false,
                        onTap: { onNavigate(.estresMentalFisico) }
                    )
                }

                HomeUnifiedStressAndBatteryCard(
                    store: store,
                    hasStressData: avail.hasStressData,
                    hasEnergyData: avail.hasEnergyData,
                    onTapStress: {
                        AppHaptics.lightImpact()
                        onNavigate(.estres)
                    },
                    onTapBattery: {
                        AppHaptics.lightImpact()
                        onNavigate(.energia)
                    }
                )

                if pairMentalInsideStressBlock && !mentalBeforeClassicStress {
                    MentalPhysicalStressHomeCard(
                        store: store,
                        showSectionHeader: false,
                        onTap: { onNavigate(.estresMentalFisico) }
                    )
                }
            }

        case .mentalPhysicalStress:
            if !pairMentalInsideStressBlock {
                MentalPhysicalStressHomeCard(
                    store: store,
                    showSectionHeader: true,
                    onTap: { onNavigate(.estresMentalFisico) }
                )
            }

        case .heartRate:
            DaytimeHeartRateHomeCard(store: store)

        case .healthMonitor:
            HomeSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center) {
                        Text("Monitor de salud")
                            .font(ImprovingFont.cardTitle(16.5))
                            .foregroundColor(HomeRedesignPalette.textPrimary)
                        Spacer()
                        Button("Editar") {
                            AppHaptics.selection()
                            editHomeFocusHealth = true
                            showEditHomeSheet = true
                        }
                        .font(ImprovingFont.caption(13))
                        .foregroundColor(HomeRedesignPalette.textSecondary)
                        .buttonStyle(.plain)
                    }

                    // Crisp 3x2 minimalist grid matching the redesign screenshots!
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 8),
                            GridItem(.flexible(), spacing: 8),
                            GridItem(.flexible(), spacing: 8)
                        ],
                        spacing: 8
                    ) {
                        ForEach(visibleHealthKinds) { kind in
                            homeHealthMiniTile(
                                kind: kind,
                                avail: avail,
                                eval: evalMap[kind] ?? WhoopPhysiologyEngine.evaluateVital(value: 0, bandLow: 0, bandHigh: 1, hasData: false)
                            )
                        }
                    }

                    // Compact summary pill footer (preserves severe coral vs warning amber vs emerald!)
                    let hasSevereAlert = recordedVitals.contains { $0.severity == .alertOutOfRange }
                    healthMonitorSummaryPill(
                        recordedCount: recordedVitals.count,
                        totalVisibleCount: visibleHealthKinds.count,
                        outOfRangeCount: outOfRangeCount,
                        hasSevereAlert: hasSevereAlert
                    )
                }
                .padding(16)
            }

        case .cardioLoad:
            let cardioAnalysis = store.trainingLoadAnalysis(tab: .cardio, spanDays: 14, windowPageOffset: 0)
            HomeCardioLoadCard(
                analysis: cardioAnalysis,
                onTap: {
                    AppHaptics.lightImpact()
                    onNavigate(.trainingLoad)
                }
            )

        case .nutrition:
            HomeNutritionRedesignCard(
                store: store,
                onTap: {
                    AppHaptics.lightImpact()
                    onNavigate(.nutricion)
                }
            )

        case .weeklyReview:
            let weeklySummary = store.computeWeeklyReview()
            HomeWeeklyReviewRedesignCard(
                summary: weeklySummary,
                onTap: {
                    AppHaptics.lightImpact()
                    onNavigate(.weeklyReview)
                }
            )

        case .recentActivity:
            if let w = store.workoutsToday.first {
                let st = WorkoutSportStyle.resolve(title: w.title, category: w.categoryLabel)
                Button {
                    AppHaptics.lightImpact()
                    if let onOpenWorkout {
                        onOpenWorkout(w)
                    } else {
                        onNavigate(.esfuerzo)
                    }
                } label: {
                    HomeSurfaceCard(cornerRadius: 22) {
                        HStack(spacing: 12) {
                            Image(systemName: st.icon)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(st.fg)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(st.bg))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(w.title)
                                    .font(ImprovingFont.cardTitle(14.5))
                                    .foregroundColor(HomeRedesignPalette.textPrimary)
                                let meta = [
                                    w.timeRange,
                                    w.kcal > 0 ? "\(w.kcal) kcal" : nil,
                                    w.avgHrBpm > 0 ? "\(w.avgHrBpm) ppm" : nil
                                ].compactMap { $0 }.joined(separator: " · ")
                                Text(meta)
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(HomeRedesignPalette.textSecondary)
                            }
                            Spacer()
                            Text("\(w.strainPct)%")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.bold)
                                .foregroundColor(HomeRedesignPalette.strainAccent)
                        }
                        .padding(16)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func homeHealthMiniTile(
        kind: HealthMetricKind,
        avail: DataAvailabilitySnapshot,
        eval: VitalEvaluation
    ) -> some View {
        switch kind {
        case .respiratoryRate:
            HomeHealthMiniTileView(
                title: "FR",
                value: avail.hasRespData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.respRateRpm) : "--",
                unit: "rpm",
                systemIcon: "lungs.fill",
                evaluation: eval,
                onTap: {
                    AppHaptics.lightImpact()
                    onSelectHealthMetric(.respiratoryRate)
                }
            )
        case .restingHeartRate:
            HomeHealthMiniTileView(
                title: "FCR",
                value: avail.hasRestingHrData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.restingHrBpm) : "--",
                unit: "ppm",
                systemIcon: "heart.fill",
                evaluation: eval,
                onTap: {
                    AppHaptics.lightImpact()
                    onSelectHealthMetric(.restingHeartRate)
                }
            )
        case .hrv:
            HomeHealthMiniTileView(
                title: "VFC",
                value: avail.hasHrvData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.hrvMs) : "--",
                unit: "ms",
                systemIcon: "waveform.path.ecg",
                evaluation: eval,
                onTap: {
                    AppHaptics.lightImpact()
                    onSelectHealthMetric(.hrv)
                }
            )
        case .oxygenSaturation:
            HomeHealthMiniTileView(
                title: "SpO₂",
                value: avail.hasSpo2Data ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.spo2DisplayDouble) : "--",
                unit: "%",
                systemIcon: "drop.fill",
                evaluation: eval,
                onTap: {
                    AppHaptics.lightImpact()
                    onSelectHealthMetric(.oxygenSaturation)
                }
            )
        case .wristTemperature:
            let tempValText: String = {
                guard let tDelta = store.resolvedWristTempDeltaCToday else { return "--" }
                return ImprovingStore.formatTempDelta(tDelta, includeUnit: false)
            }()
            HomeHealthMiniTileView(
                title: "Temp.",
                value: tempValText,
                unit: "°C",
                systemIcon: "thermometer.medium",
                evaluation: eval,
                onTap: {
                    AppHaptics.lightImpact()
                    onSelectHealthMetric(.wristTemperature)
                }
            )
        case .sleepDuration:
            HomeHealthMiniTileView(
                title: "Sueño",
                value: compactSleepDurationText(store.sleepDurationText),
                unit: "",
                systemIcon: "bed.double.fill",
                evaluation: eval,
                onTap: {
                    AppHaptics.lightImpact()
                    onSelectHealthMetric(.sleepDuration)
                }
            )
        }
    }

    private func compactSleepDurationText(_ raw: String) -> String {
        raw.replacingOccurrences(of: " h ", with: "h ").replacingOccurrences(of: " min", with: "m")
    }

    @ViewBuilder
    private func healthMonitorSummaryPill(recordedCount: Int, totalVisibleCount: Int, outOfRangeCount: Int, hasSevereAlert: Bool) -> some View {
        let isEmpty = recordedCount == 0
        let allNormal = !isEmpty && outOfRangeCount == 0
        let fg: Color = isEmpty
            ? HomeRedesignPalette.textSecondary
            : (allNormal ? HomeRedesignPalette.emeraldPillFg : (hasSevereAlert ? HomeRedesignPalette.coralPillFg : HomeRedesignPalette.amberPillFg))
        let bg: Color = isEmpty
            ? HomeRedesignPalette.nestedTile
            : (allNormal ? HomeRedesignPalette.emeraldPillBg : (hasSevereAlert ? HomeRedesignPalette.coralPillBg : HomeRedesignPalette.amberPillBg))
        let icon: String = isEmpty
            ? "info.circle"
            : (allNormal ? "checkmark.circle" : (hasSevereAlert ? "exclamationmark.circle.fill" : "exclamationmark.triangle"))
        let label: String = {
            if isEmpty { return "Sin métricas registradas hoy" }
            if allNormal {
                return recordedCount == totalVisibleCount
                    ? "Todas las métricas en rango normal"
                    : "\(recordedCount) de \(totalVisibleCount) métricas en rango normal"
            }
            return "\(outOfRangeCount) métrica\(outOfRangeCount == 1 ? "" : "s") fuera de rango hoy"
        }()

        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(fg)
            Text(label)
                .font(ImprovingFont.caption(12))
                .fontWeight(.medium)
                .foregroundColor(fg)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Capsule(style: .continuous).fill(bg))
    }

    private func agendaAttributedSummary(brief: CalendarDayBrief) -> Text {
        var result = Text("")
        if brief.eventCount > 0 {
            let evWord = brief.eventCount == 1 ? "evento" : "eventos"
            result = Text("Agenda: ")
                .foregroundColor(HomeRedesignPalette.textSecondary)
                + Text("\(brief.eventCount) \(evWord)")
                    .fontWeight(.semibold)
                    .foregroundColor(HomeRedesignPalette.textPrimary)
        }
        if let win = brief.bestWorkoutWindow {
            let ws = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.startEpoch))
            let we = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.endEpoch))
            let sep = brief.eventCount > 0 ? " · " : ""
            result = result + Text("\(sep)hueco \(ws)–\(we)")
                .foregroundColor(HomeRedesignPalette.textSecondary)
        }
        if brief.eventCount == 0 && brief.bestWorkoutWindow == nil {
            return Text("Agenda sincronizada").foregroundColor(HomeRedesignPalette.textSecondary)
        }
        return result
    }
}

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
private struct HomeHeaderHeartRatePill: View {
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
private struct HomeHeroRingGauge: View {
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

                    // Inner liquid specular sheen riding along the glass fluid channel
                    Circle()
                        .trim(from: 0, to: CGFloat(drawnProgress))
                        .stroke(
                            Color.white.opacity(dark ? 0.34 : 0.42),
                            style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: diameter - 2.6, height: diameter - 2.6)
                        .allowsHitTesting(false)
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
private struct HomeRedesignedAiCoachingCard: View {
    var store: ImprovingStore
    let onAskMore: () -> Void

    @State private var clockTick: Int = 0
    @State private var lastShownCard: SectionCoachingCard? = nil

    var body: some View {
        let freshCard = store.coachingCard(for: .hoy)
        let card = freshCard ?? lastShownCard
        let loading = store.isLoadingCoaching(for: .hoy)
        let taskKey = "\(store.coachingSlotKey(for: .hoy))_\(clockTick)"

        let coreLiveState = CoreMascotState.resolve(
            recoveryPct: store.recoveryPercent,
            hasRecoveryData: store.dataAvailability.hasRecoveryData,
            isThinking: loading || store.isCoachThinking,
            isSleepBedtimeActive: store.activeLightsOutDate() != nil,
            respectNightClock: false
        )
        let cardMistTint: Color = {
            switch coreLiveState {
            case .fatigue: return HomeRedesignPalette.strainAccent
            case .restSleep: return HomeRedesignPalette.sleepAccent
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
private struct HomeUnifiedStressAndBatteryCard: View {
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
private struct HomeHealthMiniTileView: View {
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
private struct HomeCardioLoadCard: View {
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
private struct HomeNutritionRedesignCard: View {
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
private struct HomeWeeklyReviewRedesignCard: View {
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

private struct SyncStatusBubbleOverlay: View {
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
                        withAnimation(.linear(duration: 1.05).repeatForever(autoreverses: false)) {
                            spinRotation = 360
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
private struct HelioDirectSyncBanner: View {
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
private struct AppUpdateAvailableHomeCard: View {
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

private struct DaytimeHeartRateHomeCard: View {
    var store: ImprovingStore

    @State private var scrubbedIndex: Int? = nil

    private func formatMinute(_ minOfDay: Int) -> String {
        String(format: "%02d:%02d", (minOfDay / 60) % 24, minOfDay % 60)
    }

    var body: some View {
        let summary = store.intradayHeartRateSummary()
        let sleepWindowMinutes = store.sleepWindowMinutes
        let isToday = (store.dayOffset == 0)
        let samples = summary.samples
        let activePt: TimedBiometricPoint? = scrubbedIndex.flatMap { idx in
            (idx >= 0 && idx < samples.count) ? samples[idx] : nil
        }

        if !summary.hasData {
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
        } else {
            let displayBpm: Int? = activePt.map { Int($0.value.rounded()) } ?? summary.latestBpm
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
                    // Header row: Heart icon + Title + Live/Scrubbed pill + Hero BPM
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(hrStroke)

                        Text("Frecuencia cardíaca")
                            .font(ImprovingFont.cardTitle(16))
                            .foregroundColor(HomeRedesignPalette.textPrimary)
                            .lineLimit(1)

                        if let pt = activePt {
                            let activeBand = summary.workoutBands.first { $0.range.contains(pt.minuteOfDay) }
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
                        } else if summary.isLive && isToday {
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
                        } else if let tLbl = summary.latestTimeLabel {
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
