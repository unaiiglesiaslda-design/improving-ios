import SwiftUI

// MARK: - Scoped Home Smoked Liquid Glass Palette (Dark Obsidian Glass & Light Frosted Crystal)

enum HomeRedesignPalette {
    static var isDark: Bool { BevelColors.isDarkMode }

    // Surfaces (delegating optical smoked-crystal glass tokens to AiRedesignPalette)
    static var canvas: Color { AiRedesignPalette.canvas }
    static var card: Color { AiRedesignPalette.card }
    static var cardBorder: Color { AiRedesignPalette.cardBorder }
    static var cardShadow: Color { AiRedesignPalette.cardShadow }
    static var nestedTile: Color { AiRedesignPalette.nestedTile }
    static var nestedBorder: Color { AiRedesignPalette.nestedBorder }
    static var pillFill: Color { isDark ? Color(hex: 0x0E1218) : Color(hex: 0xECE9E2) }
    static var divider: Color { AiRedesignPalette.divider }
    static var ringTrack: Color { isDark ? Color(hex: 0x13171F) : Color(hex: 0xCECAC1) }
    static var rangeTrack: Color { isDark ? Color(hex: 0x151A22) : Color(hex: 0xCFCCC3) }
    static var rangeNormalZone: Color { isDark ? Color.white.opacity(0.18) : Color(hex: 0x26231D, alpha: 0.14) }

    // Typography
    static var textPrimary: Color { AiRedesignPalette.textPrimary }
    static var textSecondary: Color { AiRedesignPalette.textSecondary }
    static var textMuted: Color { AiRedesignPalette.textMuted }

    // Organic Refined Accents (Dark bioluminescent · Light enriched jewel-toned on Warm Stone)
    static var strainAccent: Color { isDark ? Color(hex: 0xE69E5B) : Color(hex: 0xB86B2B) }
    static var recoveryAccent: Color { isDark ? Color(hex: 0x62D98A) : Color(hex: 0x2F7D4E) }
    static var sleepAccent: Color { isDark ? Color(hex: 0x73ACFF) : Color(hex: 0x3F6C99) }
    static var hrLine: Color { isDark ? Color(hex: 0xE27978) : Color(hex: 0xB24646) }
    static var workoutAccent: Color { isDark ? Color(hex: 0xECA358) : Color(hex: 0xBC6A26) }
    static var sleepBandFill: Color { isDark ? Color.white.opacity(0.055) : Color(hex: 0x3F6C99, alpha: 0.14) }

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
    static var stressRestInactive: Color { isDark ? Color(hex: 0x1A2736) : Color(hex: 0xC8CFD6) }
    static var stressRestActive: Color { isDark ? Color(hex: 0x73ACFF) : Color(hex: 0x46739E) }
    static var stressLowInactive: Color { isDark ? Color(hex: 0x152B20) : Color(hex: 0xC5D6C9) }
    static var stressLowActive: Color { isDark ? Color(hex: 0x62D98A) : Color(hex: 0x338252) }
    static var stressMedInactive: Color { isDark ? Color(hex: 0x33261C) : Color(hex: 0xDDD0BF) }
    static var stressMedActive: Color { isDark ? Color(hex: 0xE69E5B) : Color(hex: 0xB86B2B) }
    static var stressHighInactive: Color { isDark ? Color(hex: 0x371D20) : Color(hex: 0xDEC8C6) }
    static var stressHighActive: Color { isDark ? Color(hex: 0xE27978) : Color(hex: 0xB24646) }
}

struct HomeSurfaceCard<Content: View>: View {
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

struct HomeNestedTile<Content: View>: View {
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
                                ? [Color(hex: 0x11151C), Color(hex: 0x0B0E13)]
                                : [Color(hex: 0xE4E1DA), Color(hex: 0xDCD9D1)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    shape.fill(
                        LinearGradient(
                            colors: [dark ? Color.white.opacity(0.038) : Color(hex: 0xFAF8F4, alpha: 0.38), Color.clear],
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
                            dark ? Color.white.opacity(0.14) : Color(hex: 0xFAF8F4, alpha: 0.62),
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
    @State private var showAgendaSummaryExpanded: Bool = false
    @State private var showCircadianTwinSheet: Bool = false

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
        // Use non-telemetry cached intraday summary so 1 Hz live BLE heartbeats NEVER redraw the entire HoyScreen!
        let hrFallbackBpm = store.intradayHeartRateSummary(includeLiveTelemetry: false).latestBpm ?? store.currentDaySummary?.liveHrBpm

        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: compact ? 12 : 16) {
                // Isolated deep deliberate pull-down overscroll sensor (>= 135 pt — zero HoyScreen re-renders on overscroll!)
                HoyDeepPullSensorView(store: store)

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

                // Active live workout banner (Unified Apple Watch / GPS / VBT)
                LiveWorkoutFloatingBanner(store: store) {
                    store.openActiveLiveWorkout()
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
                                    Text(AppDistributionChannel.supportsProprietaryWearableProtocols
                                         ? "Conecta Apple Salud, WHOOP o Helio Strap"
                                         : "Conecta Apple Salud o un sensor Bluetooth")
                                        .font(ImprovingFont.cardTitle(14))
                                        .foregroundColor(HomeRedesignPalette.textPrimary)
                                    Text(AppDistributionChannel.supportsProprietaryWearableProtocols
                                         ? "Sin datos inventados: conecta tu pulsera o Apple Salud para ver tu sueño, VFC, recuperación y entrenamientos reales."
                                         : "Sin datos inventados: conecta Apple Salud o un monitor Bluetooth para ver tu sueño, VFC, recuperación y entrenamientos reales.")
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
                        onAskMore: { card in
                            if let card {
                                store.startChatSeededWithCoachingCard(card)
                            } else {
                                store.startNewCleanChat()
                            }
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
                value: avail.hasRespData ? String(format: "%.1f", locale: AppFormatters.esLocale, store.respRateRpm) : "--",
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
                value: avail.hasRestingHrData ? String(format: "%.1f", locale: AppFormatters.esLocale, store.restingHrBpm) : "--",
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
                value: avail.hasHrvData ? String(format: "%.1f", locale: AppFormatters.esLocale, store.hrvMs) : "--",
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
                value: avail.hasSpo2Data ? String(format: "%.1f", locale: AppFormatters.esLocale, store.spo2DisplayDouble) : "--",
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

/// Isolated overscroll pull-to-refresh sensor so dragging past the top never re-evaluates `HoyScreen.body`.
private struct HoyDeepPullSensorView: View {
    var store: ImprovingStore
    @State private var deepPullOffset: CGFloat = 0
    @State private var deepPullTriggered: Bool = false
    @State private var lastDeepPullAt: Date = .distantPast
    private let deepPullThreshold: CGFloat = 135.0

    var body: some View {
        Group {
            GeometryReader { geo in
                let minY = geo.frame(in: .named("hoyScrollSpace")).minY
                Color.clear
                    .onChange(of: minY) { _, newY in
                        guard newY > 40 || deepPullOffset != 0 || deepPullTriggered else { return }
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
        }
    }
}

