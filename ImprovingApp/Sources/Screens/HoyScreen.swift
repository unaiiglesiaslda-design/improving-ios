import SwiftUI

struct HoyScreen: View {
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

        ScrollView {
            LazyVStack(alignment: .leading, spacing: compact ? 12 : 18) {
                // Deep deliberate pull-down overscroll sensor (>= 135 pt required — zero accidental reloads or vibration!)
                GeometryReader { geo in
                    let minY = geo.frame(in: .named("hoyScrollSpace")).minY
                    Color.clear
                        .onChange(of: minY) { _, newY in
                            let clamped = max(newY, 0)
                            // Quantize pull indicator & stay at 0 during normal scrolling so HoyScreen.body never re-evaluates at 120 FPS!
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
                            .foregroundColor(progress >= 1 ? BevelColors.emeraldEnd : BevelColors.textSecondary)
                        Text(progress >= 1 ? "Sincronizando…" : "Desliza más para sincronizar")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .opacity(Double(min(progress * 1.4, 1.0)))
                }

                // 1. Top Bar with Calendar + Briefing + < Date > (+ compact WHOOP live HR/charging pill) + Share & Avatar
                let vitalAlert = store.healthMonitorAlert(for: store.selectedDateIso)
                let hasBriefingAlert = vitalAlert.isCritical || store.overtrainingAssessment.riskLevel >= 2
                let whoopOn = store.whoopConnected || store.helioConnected
                let navBtnSize: CGFloat = whoopOn ? 34 : 40
                let chevronSize: CGFloat = whoopOn ? 24 : 28
                let headerDateText: String = {
                    guard whoopOn else { return store.dateLabel }
                    if store.dayOffset == 0 { return "Hoy" }
                    if store.dayOffset == 1 { return "Ayer" }
                    return AppFormatters.dMMM.string(from: store.selectedDate).replacingOccurrences(of: ".", with: "")
                }()
                HStack(spacing: whoopOn ? 4 : 6) {
                    HStack(spacing: whoopOn ? 4 : 6) {
                        CalendarAnchorButton(store: store) {
                            Image(systemName: "calendar")
                                .font(.system(size: whoopOn ? 14 : 16, weight: .medium))
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(width: navBtnSize, height: navBtnSize)
                                .background(Circle().fill(BevelColors.glassChromeFill))
                                .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                        }

                        Button {
                            AppHaptics.selection()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                showBriefingDropdown.toggle()
                            }
                        } label: {
                            Text(store.globalGoalMode.emoji)
                                .font(.system(size: whoopOn ? 15.5 : 18))
                                .frame(width: navBtnSize, height: navBtnSize)
                                .background(Circle().fill(showBriefingDropdown ? BevelColors.indigoEnd.opacity(0.24) : BevelColors.glassChromeFill))
                                .overlay(Circle().strokeBorder(showBriefingDropdown ? BevelColors.indigoEnd.opacity(0.75) : BevelColors.glassChromeBorder, lineWidth: showBriefingDropdown ? 1.2 : 0.8))
                                .overlay(alignment: .topTrailing) {
                                    if hasBriefingAlert {
                                        Circle()
                                            .fill(BevelColors.coralHigh)
                                            .frame(width: 8.5, height: 8.5)
                                            .overlay(Circle().strokeBorder(BevelColors.canvas, lineWidth: 1.5))
                                            .offset(x: -1, y: 1)
                                    }
                                }
                        }
                        .accessibilityLabel("Briefing matutino y modo \(store.globalGoalMode.rawValue)")
                    }

                    Spacer(minLength: 2)

                    HStack(spacing: whoopOn ? 4 : 5) {
                        Button {
                            AppHaptics.selection()
                            store.shiftDay(1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: whoopOn ? 11 : 12.5, weight: .bold))
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(width: chevronSize, height: chevronSize)
                                .background(Circle().fill(BevelColors.glassChromeFill))
                                .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.7))
                        }

                        CalendarAnchorButton(store: store) {
                            HStack(spacing: 2.5) {
                                Text(headerDateText)
                                    .font(ImprovingFont.sectionTitle(whoopOn ? 14.5 : 16))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.78)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: whoopOn ? 8.5 : 9.5, weight: .semibold))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }
                        .layoutPriority(1)

                        Button {
                            if store.dayOffset > 0 {
                                AppHaptics.selection()
                                store.shiftDay(-1)
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: whoopOn ? 11 : 12.5, weight: .bold))
                                .foregroundColor(store.dayOffset > 0 ? BevelColors.textPrimary : BevelColors.textMuted.opacity(0.35))
                                .frame(width: chevronSize, height: chevronSize)
                                .background(Circle().fill(BevelColors.glassChromeFill.opacity(store.dayOffset > 0 ? 1 : 0.45)))
                                .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.7))
                        }
                        .disabled(store.dayOffset == 0)

                        if store.whoopConnected {
                            WhoopLiveHeaderPill(
                                telemetry: store.liveBleTelemetry,
                                onTap: {
                                    AppHaptics.lightImpact()
                                    onNavigate(.dispositivos)
                                }
                            )
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                        } else if store.helioConnected {
                            HelioLiveHeaderPill(
                                telemetry: store.helioTelemetry,
                                onTap: {
                                    AppHaptics.lightImpact()
                                    onNavigate(.settingsHelio)
                                }
                            )
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                        }
                    }

                    Spacer(minLength: 2)

                    HStack(spacing: whoopOn ? 6 : 8) {
                        Button {
                            AppHaptics.lightImpact()
                            showShareDailySheet = true
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: whoopOn ? 13 : 14, weight: .medium))
                                .foregroundColor(BevelColors.textPrimary)
                        }
                        Button { onNavigate(.dispositivos) } label: {
                            UserProfileAvatarView(
                                photoPath: store.userProfile.profilePhotoPath,
                                initials: initials,
                                size: whoopOn ? 24 : 28,
                                showGradientRing: store.userProfile.profilePhotoPath != nil,
                                ringWidth: 1.5
                            )
                        }
                    }
                    .padding(.horizontal, whoopOn ? 8 : 10)
                    .frame(height: navBtnSize)
                    .background(Capsule().fill(BevelColors.glassChromeFill))
                    .overlay(Capsule().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                }

                // Expandable Morning Briefing & Global Goal Mode Dropdown (triggered by the circular emoji button beside the calendar!)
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

                // Actividad en vivo (Fuerza funcional / VBT o Cardio Helio BLE) visible siempre que haya un entreno activo
                LiveWorkoutFloatingBanner(store: store) {
                    store.openLiveWorkout()
                }

                // Progreso compacto de descarga directa cifrada 0xFEE0 de Amazfit Helio Strap (aislado en subvista)
                if store.dayOffset == 0 {
                    HelioDirectSyncBanner(telemetry: store.helioTelemetry) {
                        onNavigate(.settingsHelio)
                    }
                }

                // Aviso directo de nueva actualización disponible en TestFlight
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

                // Clean HealthKit connection CTA when no real data has been synced yet (strict zero-fabrication!)
                if !store.hasImportedOrPairedRealData && store.realHistory.isEmpty {
                    Button { onNavigate(.dispositivos) } label: {
                        BevelCard {
                            HStack(spacing: 12) {
                                Image(systemName: "heart.text.square.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.white)
                                    .frame(width: 36, height: 36)
                                    .background(Circle().fill(BevelColors.emeraldEnd))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Conecta Apple Salud, WHOOP o Helio Strap")
                                        .font(ImprovingFont.cardTitle(14))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text("Sin datos inventados: conecta tu pulsera o Apple Salud para ver tu sueño, VFC, recuperación y entrenamientos reales.")
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(BevelColors.emeraldEnd)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                        }
                    }
                    .buttonStyle(.plain)
                }

                // Alerta única de posible enfermedad / desviación inmunitaria real (descartable en 1 toque)
                if dismissedAlertDateIso != store.selectedDateIso {
                    if store.proactiveImmunityRadarSnapshot.hasActiveWarning {
                        ProactiveImmunityRadarCard(store: store) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                dismissedAlertDateIso = store.selectedDateIso
                            }
                        }
                    } else if vitalAlert.isCritical {
                        BevelCard(cornerRadius: 18) {
                            HStack(alignment: .top, spacing: 11) {
                                Button { onNavigate(.esfuerzo) } label: {
                                    HStack(alignment: .top, spacing: 11) {
                                        Image(systemName: "exclamationmark.shield.fill")
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundColor(BevelColors.coralHigh)
                                            .frame(width: 36, height: 36)
                                            .background(Circle().fill(BevelColors.coralSoftBg))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(vitalAlert.headline)
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.coralHigh)
                                            Text(vitalAlert.advice)
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(BevelColors.textSecondary)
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
                                        .foregroundColor(BevelColors.textMuted)
                                        .frame(width: 26, height: 26)
                                        .background(Circle().fill(BevelColors.cardSubtle))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Quitar aviso")
                            }
                            .padding(14)
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(BevelColors.coralHigh.opacity(0.38), lineWidth: 1.0)
                        )
                    }
                }

                // Live WHOOP download progress bar right on Hoy while actively draining flash history
                if store.dayOffset == 0 && store.whoopOffloadingHistory {
                    WhoopOffloadProgressCard(telemetry: store.liveBleTelemetry, compact: true) {
                        AppHaptics.selection()
                        onNavigate(.dispositivos)
                    }
                } else if store.dayOffset == 0, let lockStatus = store.morningLockDisplayStatus, lockStatus.isProvisional {
                    // Discreet provisional Morning Lock / WHOOP overnight sync pill (auto-hides once morning HRV is final!)
                    Button {
                        AppHaptics.selection()
                        onNavigate(.dispositivos)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: store.whoopOffloadingHistory ? "arrow.triangle.2.circlepath" : "clock.arrow.circlepath")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(BevelColors.amberStart)
                            Text(lockStatus.summary)
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("Ver")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.amberStart)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(BevelColors.amberStart)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.amberSoftBg))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(BevelColors.amberStart.opacity(0.32), lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }

                // Passive Optical Strap Fit Guard Banner (shown ONLY when WHOOP signal_quality degraded!)
                if let fitReport = store.activePoorStrapFitBannerReport {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(BevelColors.amberStart)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fitReport.headline)
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(BevelColors.textPrimary)
                            Text(fitReport.advice)
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Button {
                            AppHaptics.selection()
                            store.dismissStrapFitBannerForToday()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(BevelColors.textMuted)
                                .padding(5)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.amberSoftBg))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(BevelColors.amberStart.opacity(0.32), lineWidth: 0.8)
                    )
                }

                // Customizable Ordered Home Sections (including Reloj biológico & Agenda del día — reorderable & toggleable!)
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

                // Signature Bevel Bottom Action Pills: "Editar Inicio" + "Ver todas las categorías" (Screenshot 1 & N2!)
                VStack(spacing: 12) {
                    Divider()
                        .background(BevelColors.divider)
                        .padding(.vertical, 4)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        editHomeFocusHealth = false
                        showEditHomeSheet = true
                    } label: {
                        Text("Editar Inicio")
                            .font(ImprovingFont.cardTitle(15.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Capsule().fill(BevelColors.card))
                            .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onNavigate(.allCategories)
                    } label: {
                        Text("Ver todas las categorías")
                            .font(ImprovingFont.cardTitle(15.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Capsule().fill(BevelColors.card))
                            .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 155)
        }
        .coordinateSpace(name: "hoyScrollSpace")
        .background(BevelColors.canvas)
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
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        AppHaptics.selection()
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            showAgendaSummaryExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "calendar.badge.clock")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(BevelColors.skyBlue)
                            Text(agendaPillSummaryText(brief: calSnap.todayBrief))
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: showAgendaSummaryExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(BevelColors.skyBlue)
                        }
                    }
                    .buttonStyle(.plain)

                    if showAgendaSummaryExpanded {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Carga cognitiva: \(calSnap.todayBrief.cognitiveLoadIndex)/100")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.textSecondary)
                                Spacer()
                                if let early = store.upcomingEarlyWakeWarning() {
                                    Text("Mañana: \(early.label)")
                                        .font(ImprovingFont.caption(10.5))
                                        .foregroundColor(BevelColors.amberStart)
                                }
                            }
                            ForEach(calSnap.todayBrief.events.prefix(3)) { ev in
                                let st = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: ev.startEpoch))
                                Text("• \(ev.isAllDay ? "Todo el día" : st) — \(ev.promptTitle(privacyMode: effPrivacy))")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.textSecondary)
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
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.skyBlue)
                                }
                                .buttonStyle(.plain)
                                .padding(.top, 2)
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.skySoftBg))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(BevelColors.skyBlue.opacity(0.28), lineWidth: 0.8)
                )
            }

        case .circadianClock:
            if let circadian = store.circadianDigitalTwin() {
                Button {
                    AppHaptics.lightImpact()
                    showCircadianTwinSheet = true
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: circadian.prcZone == .delay ? "moon.stars.fill" : (circadian.prcZone == .advance ? "sun.max.fill" : "clock.badge.checkmark.fill"))
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(BevelColors.periwinkleStart)
                            Text("RELOJ BIOLÓGICO · DLMO \(circadian.dlmoLabel)")
                                .font(ImprovingFont.microLabel(10))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.periwinkleStart)
                            Spacer()
                            if let dl = circadian.watchDaylightMinutes, dl > 0 {
                                Text("☀ \(dl) min")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.amberStart)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(BevelColors.cardSubtle))
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(BevelColors.textMuted)
                        }

                        HStack(spacing: 12) {
                            Label("Pico VBT \(circadian.peakStrengthLabel)", systemImage: "bolt.fill")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundColor(BevelColors.emeraldEnd)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer()
                            Text(circadian.prcZone.spanishLabel)
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .lineLimit(1)
                        }

                        if let calAligned = circadian.calendarAlignedSummary {
                            Text(calAligned)
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.skyBlue)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(BevelColors.card))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(BevelColors.periwinkleStart.opacity(0.28), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
            }

        case .heroRings:
            let compact = store.homeLayout.isCompactMode
            let ringSz: CGFloat = compact ? 82 : 92
            BevelCard(cornerRadius: 24) {
                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 0) {
                        Button { onNavigate(.esfuerzo) } label: {
                            BevelRecessedRingGauge(
                                progress: store.displayEffortProgress,
                                centerText: store.displayEffortCenterText,
                                label: "Esfuerzo",
                                kind: .strain,
                                size: ringSz,
                                strokeWidth: compact ? 8.5 : 9.5,
                                targetRange: store.optimalEffortRange,
                                hasData: avail.hasStrainData,
                                showZeroBaselineArc: true
                            )
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Esfuerzo")
                        .accessibilityValue(avail.hasStrainData ? "\(store.strainPercent) por ciento" : "Sin esfuerzo")

                        Rectangle()
                            .fill(BevelColors.divider)
                            .frame(width: 1, height: ringSz)
                            .padding(.top, 8)

                        Button { onNavigate(.recuperacion) } label: {
                            BevelRecessedRingGauge(
                                progress: avail.hasRecoveryData ? Double(store.recoveryPercent) / 100.0 : 0.0,
                                centerText: avail.hasRecoveryData ? "\(store.recoveryPercent)%" : "--",
                                label: "Recuperación",
                                kind: .recovery,
                                size: ringSz,
                                strokeWidth: compact ? 8.5 : 9.5,
                                hasData: avail.hasRecoveryData
                            )
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Recuperación")
                        .accessibilityValue(avail.hasRecoveryData ? "\(store.recoveryPercent) por ciento" : "Sin sueño registrado")

                        Rectangle()
                            .fill(BevelColors.divider)
                            .frame(width: 1, height: ringSz)
                            .padding(.top, 8)

                        Button { onNavigate(.suenoDetail) } label: {
                            BevelRecessedRingGauge(
                                progress: avail.hasSleepData ? Double(store.displaySleepPercent) / 100.0 : 0.0,
                                centerText: avail.hasSleepData ? "\(store.displaySleepPercent)%" : "--",
                                label: "Sueño",
                                kind: .sleep,
                                size: ringSz,
                                strokeWidth: compact ? 8.5 : 9.5,
                                hasData: avail.hasSleepData
                            )
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Sueño")
                        .accessibilityValue(avail.hasSleepData ? "\(store.displaySleepPercent) por ciento" : "Sin sueño registrado")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, compact ? 12 : 18)

                    if store.shouldShowEmbeddedAiMessages && !store.isCoachingMessageDismissed(for: .hoy) {
                        Divider().background(BevelColors.divider)

                        LiveAiCoachingCard(
                            section: .hoy,
                            store: store,
                            embedded: true,
                            onAskMore: {
                                store.startNewCleanChat()
                                onNavigate(.askBevel)
                            }
                        )
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }

            // M1: Compact 1-tap pending nap confirmation banner (never shifts hero rings when empty!)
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
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

        case .stressEnergy:
            VStack(alignment: .leading, spacing: 14) {
                Text("Estrés y Energía")
                    .font(ImprovingFont.sectionTitle(18.5))
                    .foregroundColor(BevelColors.textPrimary)

                if mentalBeforeClassicStress {
                    MentalPhysicalStressHomeCard(
                        store: store,
                        showSectionHeader: false,
                        onTap: { onNavigate(.estresMentalFisico) }
                    )
                }

                Button { onNavigate(.estres) } label: {
                    BevelCard(cornerRadius: 22) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 14) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 7) {
                                        Circle()
                                            .fill(avail.hasStressData ? BevelColors.greenPrimary : BevelColors.textMuted)
                                            .frame(width: 8, height: 8)
                                        Text("Estrés de hoy")
                                            .font(ImprovingFont.cardTitle(15.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                    }
                                    Text(
                                        store.dayOffset == 0
                                            ? (store.lastStressSampleTimeLabel.map { "Última lectura a las \($0)" } ?? "Sin mediciones este día")
                                            : (avail.hasStressData ? "Media diaria · \(store.stressSamplesToday.count) lecturas" : "Sin mediciones este día")
                                    )
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textMuted)
                                }

                                HStack(spacing: 14) {
                                    stressStatColumn(
                                        val: store.stressMax.map { store.formatStressScore($0) } ?? "--",
                                        label: "Máximo",
                                        color: store.stressMax != nil ? BevelColors.coralHigh : BevelColors.textMuted
                                    )
                                    Rectangle().fill(BevelColors.divider).frame(width: 1, height: 34)
                                    stressStatColumn(
                                        val: store.stressMin.map { store.formatStressScore($0) } ?? "--",
                                        label: "Mínimo",
                                        color: store.stressMin != nil ? BevelColors.tealLow : BevelColors.textMuted
                                    )
                                    Rectangle().fill(BevelColors.divider).frame(width: 1, height: 34)
                                    stressStatColumn(
                                        val: store.stressAvg.map { store.formatStressScore($0) } ?? "--",
                                        label: "Media",
                                        color: store.stressAvg != nil ? BevelColors.tealLow : BevelColors.textMuted
                                    )
                                }
                            }
                            Spacer()
                            ZStack(alignment: .topTrailing) {
                                StressRadialDial(
                                    score: store.displayStressScore,
                                    statusLabel: store.stressStatusLabel,
                                    size: 96,
                                    isHeroGauge: false,
                                    hasData: avail.hasStressData,
                                    useWhoopScale: store.usesWhoopStressScale
                                )
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(BevelColors.textMuted)
                                    .offset(x: 4, y: -6)
                            }
                        }
                        .padding(16)
                    }
                }

                if pairMentalInsideStressBlock && !mentalBeforeClassicStress {
                    MentalPhysicalStressHomeCard(
                        store: store,
                        showSectionHeader: false,
                        onTap: { onNavigate(.estresMentalFisico) }
                    )
                }

                EnergyBankBatteryBar(percent: store.energyPercent, hasData: avail.hasEnergyData, onClick: { onNavigate(.energia) })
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
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Monitor de salud")
                        .font(ImprovingFont.sectionTitle(18.5))
                        .foregroundColor(BevelColors.textPrimary)
                    Spacer()
                    Button("Editar >") {
                        editHomeFocusHealth = true
                        showEditHomeSheet = true
                    }
                    .font(ImprovingFont.caption(13))
                    .foregroundColor(BevelColors.textSecondary)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(visibleHealthKinds) { kind in
                        healthMonitorTile(kind: kind, avail: avail, eval: evalMap[kind] ?? WhoopPhysiologyEngine.evaluateVital(value: 0, bandLow: 0, bandHigh: 1, hasData: false))
                    }
                }

                if recordedVitals.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 15))
                            .foregroundColor(BevelColors.textMuted)
                        Text("No se recopilaron métricas de salud en esta fecha.")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(BevelColors.textSecondary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(BevelColors.card))
                } else {
                    let allNormal = outOfRangeCount == 0
                    let bannerColor = allNormal ? BevelColors.greenPrimary : BevelColors.amberStart
                    let bannerBg = allNormal ? BevelColors.greenSoftBg : BevelColors.amberSoftBg
                    HStack(spacing: 10) {
                        Image(systemName: allNormal ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 15))
                            .foregroundColor(bannerColor)
                        Text(allNormal
                            ? (recordedVitals.count == visibleHealthKinds.count ? "Todas las métricas están dentro del rango normal." : "\(recordedVitals.count) de \(visibleHealthKinds.count) métricas registradas, todas en rango normal.")
                            : "\(outOfRangeCount) métrica(s) fuera de tu rango habitual hoy.")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(bannerColor)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(bannerBg))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(bannerColor.opacity(0.3), lineWidth: 0.8))
                }
            }

        case .cardioLoad:
            let cardioAnalysis = store.trainingLoadAnalysis(tab: .cardio, spanDays: 14, windowPageOffset: 0)
            let cardioSeries: [Double?] = cardioAnalysis.points.map { $0.load }
            VStack(alignment: .leading, spacing: 12) {
                Text("Carga cardíaca")
                    .font(ImprovingFont.sectionTitle(18.5))
                    .foregroundColor(BevelColors.textPrimary)

                Button { onNavigate(.trainingLoad) } label: {
                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                HStack(spacing: 6) {
                                    Image(systemName: "figure.run")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(BevelColors.textMuted)
                                    Text("Carga cardíaca")
                                        .font(ImprovingFont.caption(13.5))
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(BevelColors.textMuted)
                            }
                            HStack(alignment: .bottom) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(cardioAnalysis.hasAnyData ? "\(cardioAnalysis.currentLoad)" : "Sin datos")
                                        .font(ImprovingFont.metricHero(cardioAnalysis.hasAnyData ? 26 : 20))
                                        .monospacedDigit()
                                        .foregroundColor(cardioAnalysis.hasAnyData ? BevelColors.textPrimary : BevelColors.textMuted)
                                    Text(cardioAnalysis.hasAnyData ? cardioAnalysis.currentState.rawValue : "Sin registros de esfuerzo")
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(cardioAnalysis.hasAnyData ? cardioAnalysis.currentState.accentColor : BevelColors.textMuted)
                                }
                                Spacer()
                                if cardioAnalysis.hasAnyData && cardioSeries.compactMap({ $0 }).count >= 2 {
                                    TrendSparklineWithBand(
                                        optionalPoints: cardioSeries,
                                        bandLow: Double(cardioAnalysis.optimalLow),
                                        bandHigh: Double(cardioAnalysis.optimalHigh),
                                        rollingBandLow: cardioAnalysis.points.map(\.optLow),
                                        rollingBandHigh: cardioAnalysis.points.map(\.optHigh),
                                        lineColor: BevelColors.periwinkleStart,
                                        showBand: true,
                                        showGlowDot: true
                                    )
                                    .frame(width: 132, height: 50)
                                }
                            }
                        }
                        .padding(16)
                    }
                }
                .buttonStyle(.plain)
            }

        case .nutrition:
            VStack(alignment: .leading, spacing: 12) {
                Text("Nutrición")
                    .font(ImprovingFont.sectionTitle(18.5))
                    .foregroundColor(BevelColors.textPrimary)

                NutritionHomeSummaryCard(store: store) {
                    onNavigate(.nutricion)
                }
            }

        case .weeklyReview:
            let weeklySummary = store.computeWeeklyReview()
            VStack(alignment: .leading, spacing: 12) {
                Text("Resumen semanal")
                    .font(ImprovingFont.sectionTitle(18.5))
                    .foregroundColor(BevelColors.textPrimary)

                Button { onNavigate(.weeklyReview) } label: {
                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                HStack(spacing: 7) {
                                    Image(systemName: "calendar.badge.checkmark")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(BevelColors.periwinkleStart)
                                    Text("Últimos 7 días · \(weeklySummary.dateRangeLabel)")
                                        .font(ImprovingFont.caption(13))
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(BevelColors.textMuted)
                            }

                            HStack(spacing: 10) {
                                weeklyMiniStat(
                                    label: "Recup.",
                                    value: weeklySummary.avgRecovery.map { "\($0)%" } ?? "--",
                                    delta: weeklySummary.recoveryDelta.map { ($0 >= 0 ? "+\($0)" : "\($0)") },
                                    positive: (weeklySummary.recoveryDelta ?? 0) >= 0
                                )
                                weeklyMiniStat(
                                    label: "Entrenos",
                                    value: "\(weeklySummary.workoutsCount)",
                                    delta: "\(weeklySummary.totalWorkoutMinutes)m",
                                    positive: true
                                )
                                weeklyMiniStat(
                                    label: "Nutrición",
                                    value: weeklySummary.avgNutritionScore.map { "\($0)" } ?? "--",
                                    delta: weeklySummary.nutritionScoreDelta.map { ($0 >= 0 ? "+\($0)" : "\($0)") } ?? "--",
                                    positive: (weeklySummary.nutritionScoreDelta ?? 0) >= 0
                                )
                            }
                        }
                        .padding(16)
                    }
                }
                .buttonStyle(.plain)
            }

        case .recentActivity:
            if let w = store.workoutsToday.first {
                let st = WorkoutSportStyle.resolve(title: w.title, category: w.categoryLabel)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Actividad reciente")
                        .font(ImprovingFont.sectionTitle(18.5))
                        .foregroundColor(BevelColors.textPrimary)

                    Button {
                        if let onOpenWorkout {
                            onOpenWorkout(w)
                        } else {
                            onNavigate(.esfuerzo)
                        }
                    } label: {
                        BevelCard(cornerRadius: 20) {
                            HStack(spacing: 12) {
                                Image(systemName: st.icon)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(st.fg)
                                    .frame(width: 42, height: 42)
                                    .background(Circle().fill(st.bg))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(w.title)
                                        .font(ImprovingFont.cardTitle(14.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                    let meta = [
                                        w.timeRange,
                                        w.kcal > 0 ? "\(w.kcal) kcal" : nil,
                                        w.avgHrBpm > 0 ? "\(w.avgHrBpm) ppm" : nil
                                    ].compactMap { $0 }.joined(separator: " · ")
                                    Text(meta)
                                        .font(ImprovingFont.caption(12))
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                                Spacer()
                                Text("\(w.strainPct)%")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(BevelColors.orangeEnd)
                            }
                            .padding(16)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func healthMonitorTile(
        kind: HealthMetricKind,
        avail: DataAvailabilitySnapshot,
        eval: VitalEvaluation
    ) -> some View {
        switch kind {
        case .respiratoryRate:
            HealthMonitorRangeCard(
                title: "FR",
                value: avail.hasRespData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.respRateRpm) : "--",
                unit: "rpm",
                systemIcon: "lungs.fill",
                evaluation: eval,
                onClick: { onSelectHealthMetric(.respiratoryRate) }
            )
        case .restingHeartRate:
            HealthMonitorRangeCard(
                title: "FCR",
                value: avail.hasRestingHrData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.restingHrBpm) : "--",
                unit: "ppm",
                systemIcon: "heart.fill",
                evaluation: eval,
                onClick: { onSelectHealthMetric(.restingHeartRate) }
            )
        case .hrv:
            HealthMonitorRangeCard(
                title: "VFC",
                value: avail.hasHrvData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.hrvMs) : "--",
                unit: "ms",
                systemIcon: "waveform.path.ecg",
                evaluation: eval,
                onClick: { onSelectHealthMetric(.hrv) }
            )
        case .oxygenSaturation:
            HealthMonitorRangeCard(
                title: "SpO₂",
                value: avail.hasSpo2Data ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), store.spo2DisplayDouble) : "--",
                unit: "%",
                systemIcon: "drop.fill",
                evaluation: eval,
                onClick: { onSelectHealthMetric(.oxygenSaturation) }
            )
        case .wristTemperature:
            let tempValText: String = {
                guard let tDelta = store.resolvedWristTempDeltaCToday else { return "--" }
                return ImprovingStore.formatTempDelta(tDelta, includeUnit: false)
            }()
            HealthMonitorRangeCard(
                title: "Temp.",
                value: tempValText,
                unit: "°C",
                systemIcon: "thermometer.medium",
                evaluation: eval,
                onClick: { onSelectHealthMetric(.wristTemperature) }
            )
        case .sleepDuration:
            HealthMonitorRangeCard(
                title: "Sueño",
                value: store.sleepDurationText,
                unit: "",
                systemIcon: "bed.double.fill",
                evaluation: eval,
                onClick: { onSelectHealthMetric(.sleepDuration) }
            )
        }
    }

    private func weeklyMiniStat(label: String, value: String, delta: String?, positive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(ImprovingFont.caption(11))
                .foregroundColor(BevelColors.textMuted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(ImprovingFont.metricTile(17))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textPrimary)
                if let d = delta {
                    Text(d)
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                        .foregroundColor(positive ? BevelColors.greenPrimary : BevelColors.amberStart)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
    }

    private func stressStatColumn(val: String, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(val)
                .font(ImprovingFont.metricHero(22))
                .monospacedDigit()
                .foregroundColor(color)
            Text(label)
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(BevelColors.textSecondary)
        }
    }

    private func agendaPillSummaryText(brief: CalendarDayBrief) -> String {
        var parts: [String] = []
        if brief.eventCount > 0 {
            parts.append("Agenda: \(brief.eventCount) evento(s)")
        }
        if let win = brief.bestWorkoutWindow {
            let ws = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.startEpoch))
            let we = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.endEpoch))
            parts.append("hueco \(ws)–\(we)")
        }
        return parts.isEmpty ? "Agenda sincronizada" : parts.joined(separator: " · ")
    }
}

// MARK: - Top Floating Sync Status Bubble (Slides from Top Edge Over the Date & Vanishes Cleanly)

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

// MARK: - Morning Briefing Check-In & Global Goal Mode Dropdown Card (Triggered by Circular Emoji Button)

struct MorningBriefingAndGoalModeCard: View {
    var store: ImprovingStore
    let onNavigate: (OverlayRoute) -> Void
    var onClose: (() -> Void)? = nil

    var body: some View {
        let brief = store.morningBriefingSnapshot

        BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    Text(brief.goalMode.emoji)
                        .font(.system(size: 19))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(BevelColors.skySoftBg))

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("BRIEFING MATUTINO")
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(BevelColors.textMuted)
                            Text(brief.recoveryBadge)
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(BevelColors.greenPrimary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(BevelColors.greenSoftBg))
                        }
                        Text(brief.greetingTitle)
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(BevelColors.textPrimary)
                    }
                    Spacer()
                    if let onClose {
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(BevelColors.textSecondary)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 5-Mode Global Goal Selector with Dynamic Emojis (synchronizes top bar emoji + Macros + Strain + Sleep Coach + AI Coach)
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
                                .foregroundColor(sel ? .white : BevelColors.textSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(sel ? BevelColors.indigoEnd : BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().background(BevelColors.divider)

                VStack(alignment: .leading, spacing: 7) {
                    Label(brief.sleepSummary, systemImage: "moon.stars.fill")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.textPrimary)
                    Label(brief.effortPlanText, systemImage: "flame.fill")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.amberStart)
                    Label(brief.nutritionPlanText, systemImage: "fork.knife")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.greenPrimary)

                    if store.hasCustomNutritionGoalOverrides {
                        HStack(spacing: 8) {
                            Label("Metas manuales activas", systemImage: "slider.horizontal.3")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.amberStart)
                            Spacer(minLength: 4)
                            Button {
                                AppHaptics.selection()
                                store.clearCustomNutritionGoals()
                            } label: {
                                Text("Aplicar metas del modo")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.bold)
                                    .foregroundColor(BevelColors.indigoEnd)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(BevelColors.indigoEnd.opacity(0.14)))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.amberSoftBg.opacity(0.55)))
                    }

                    if let deloadTxt = brief.deloadAlertText {
                        Label(deloadTxt, systemImage: "bolt.shield.fill")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.coralHigh)
                    }

                    HStack {
                        Text(brief.goalMode.shortSubtitle)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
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
                                .background(Capsule().fill(BevelColors.indigoEnd))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(15)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(BevelColors.indigoEnd.opacity(0.32), lineWidth: 0.9)
        )
    }
}

// MARK: - Isolated Miniature WHOOP Live Heart-Rate & Charging Pill (1 Hz GPU-Animated, Zero HoyScreen Redraws!)

/// Custom crisp vector miniature of the WHOOP band (woven strap + sleek brushed clasp + charging/status indicator).
private struct WhoopStrapMicroIcon: View {
    let isCharging: Bool
    let isPulsing: Bool

    var body: some View {
        ZStack {
            // Knit strap wings
            RoundedRectangle(cornerRadius: 2.0, style: .continuous)
                .fill(BevelColors.textSecondary.opacity(0.45))
                .frame(width: 15, height: 5.5)

            // Iconic WHOOP metallic sensor clasp
            RoundedRectangle(cornerRadius: 2.4, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isCharging
                            ? [BevelColors.emeraldEnd.opacity(0.95), Color(hex: 0x0F5132)]
                            : [Color(hex: 0x3D434F), Color(hex: 0x1D2027)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 9, height: 11)
                .overlay(
                    RoundedRectangle(cornerRadius: 2.4, style: .continuous)
                        .strokeBorder(
                            isCharging ? BevelColors.emeraldEnd.opacity(0.9) : Color.white.opacity(0.38),
                            lineWidth: 0.75
                        )
                )

            if isCharging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 6.5, weight: .black))
                    .foregroundColor(.white)
                    .opacity(isPulsing ? 1.0 : 0.45)
            } else {
                // Subtle signature clasp seam + live LED dot
                VStack(spacing: 1.5) {
                    Capsule()
                        .fill(Color.white.opacity(0.42))
                        .frame(width: 4.5, height: 1.0)
                    Circle()
                        .fill(BevelColors.emeraldEnd)
                        .frame(width: 2.2, height: 2.2)
                }
            }
        }
        .frame(width: 15, height: 12)
    }
}

/// Observes ONLY `LiveBleTelemetryState` so 1 Hz live HR ticks and charging state updates
/// NEVER invalidate `HoyScreen` or its rings/charts!
private struct WhoopLiveHeaderPill: View {
    var telemetry: LiveBleTelemetryState
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isTabActive) private var isTabActive
    @State private var beatExpanded: Bool = false
    @State private var chargeGlow: Bool = false
    @State private var activeBeatBucket: Int = 64

    private var beatBucket: Int {
        guard let bpm = telemetry.liveHrBpm else { return 64 }
        return max(40, min(192, (bpm / 8) * 8))
    }

    private func startHeartPulse(for bucketBpm: Int) {
        guard !reduceMotion && isTabActive else {
            withAnimation(.easeOut(duration: 0.15)) { beatExpanded = false }
            return
        }
        let halfBeat = max(0.20, min(0.62, 30.0 / Double(max(bucketBpm, 40))))
        beatExpanded = false
        withAnimation(.easeInOut(duration: halfBeat).repeatForever(autoreverses: true)) {
            beatExpanded = true
        }
    }

    private func startChargePulse() {
        guard !reduceMotion && isTabActive else {
            withAnimation(.easeOut(duration: 0.15)) { chargeGlow = false }
            return
        }
        chargeGlow = false
        withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
            chargeGlow = true
        }
    }

    var body: some View {
        let bpm = telemetry.liveHrBpm
        let isCharging = telemetry.isCharging
        let battPct = telemetry.batteryPercent

        Button(action: onTap) {
            HStack(spacing: 4) {
                WhoopStrapMicroIcon(isCharging: isCharging, isPulsing: chargeGlow)

                if let bpm {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(BevelColors.coralHigh)
                        .scaleEffect(beatExpanded ? 1.24 : 0.88)
                        .shadow(color: BevelColors.coralHigh.opacity(beatExpanded ? 0.55 : 0.12), radius: 2.5)

                    Text("\(bpm)")
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                        .contentTransition(.numericText())

                    if isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(BevelColors.emeraldEnd)
                            .opacity(chargeGlow ? 1.0 : 0.45)
                    }
                } else if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(BevelColors.emeraldEnd)
                        .opacity(chargeGlow ? 1.0 : 0.45)

                    Text(battPct.map { "\($0)%" } ?? "Carga")
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.emeraldEnd)
                } else {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundColor(BevelColors.coralHigh.opacity(0.65))
                        .scaleEffect(beatExpanded ? 1.12 : 0.92)
                    Text("--")
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textMuted)
                }
            }
            .padding(.horizontal, 7)
            .frame(height: 26)
            .background(
                Capsule().fill(
                    isCharging
                        ? BevelColors.emeraldEnd.opacity(0.14)
                        : BevelColors.glassChromeFill
                )
            )
            .overlay(
                Capsule().strokeBorder(
                    isCharging
                        ? BevelColors.emeraldEnd.opacity(chargeGlow ? 0.72 : 0.34)
                        : BevelColors.glassChromeBorder,
                    lineWidth: isCharging ? 1.0 : 0.75
                )
            )
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
        .accessibilityLabel(
            isCharging
                ? "WHOOP cargando\(bpm.map { ", \($0) pulsaciones por minuto" } ?? "")\(battPct.map { ", batería \($0) por ciento" } ?? "")"
                : "WHOOP conectada\(bpm.map { ", \($0) pulsaciones por minuto en tiempo real" } ?? "")"
        )
        .onAppear {
            activeBeatBucket = beatBucket
            startHeartPulse(for: activeBeatBucket)
            if isCharging { startChargePulse() }
        }
        .onChange(of: beatBucket) { _, newBucket in
            if newBucket != activeBeatBucket {
                activeBeatBucket = newBucket
                startHeartPulse(for: newBucket)
            }
        }
        .onChange(of: isCharging) { _, nowCharging in
            if nowCharging && isTabActive {
                startChargePulse()
            } else {
                chargeGlow = false
            }
        }
        .onChange(of: isTabActive) { _, active in
            if active {
                activeBeatBucket = beatBucket
                startHeartPulse(for: activeBeatBucket)
                if isCharging { startChargePulse() }
            } else {
                withAnimation(.easeOut(duration: 0.15)) {
                    beatExpanded = false
                    chargeGlow = false
                }
            }
        }
    }
}

/// Observes ONLY `HelioLiveTelemetryState` so 1 Hz Amazfit Helio Strap HR ticks NEVER redraw `HoyScreen`.
private struct HelioLiveHeaderPill: View {
    var telemetry: HelioLiveTelemetryState
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isTabActive) private var isTabActive
    @State private var beatExpanded: Bool = false
    @State private var activeBeatBucket: Int = 64

    private var beatBucket: Int {
        guard let bpm = telemetry.liveHrBpm else { return 64 }
        return max(40, min(192, (bpm / 8) * 8))
    }

    private func startHeartPulse(for bucketBpm: Int) {
        guard !reduceMotion && isTabActive else {
            withAnimation(.easeOut(duration: 0.15)) { beatExpanded = false }
            return
        }
        let halfBeat = max(0.20, min(0.62, 30.0 / Double(max(bucketBpm, 40))))
        beatExpanded = false
        withAnimation(.easeInOut(duration: halfBeat).repeatForever(autoreverses: true)) {
            beatExpanded = true
        }
    }

    var body: some View {
        let bpm = telemetry.liveHrBpm
        let isCharging = (telemetry.directBatteryCharging == true)
        Button(action: onTap) {
            HStack(spacing: 4) {
                if telemetry.isSyncingDirectHistory {
                    ProgressView()
                        .scaleEffect(0.55)
                        .frame(width: 10, height: 10)
                } else if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(BevelColors.emeraldEnd)
                } else {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(BevelColors.skyBlue)
                }

                if telemetry.isSyncingDirectHistory {
                    Text("Sync")
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.skyBlue)
                } else if isCharging {
                    Text(telemetry.batteryPercent.map { "\($0)%" } ?? "Carg.")
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.emeraldEnd)
                } else if let bpm {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(BevelColors.coralHigh)
                        .scaleEffect(beatExpanded ? 1.24 : 0.88)
                        .shadow(color: BevelColors.coralHigh.opacity(beatExpanded ? 0.55 : 0.12), radius: 2.5)

                    Text("\(bpm)")
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                        .contentTransition(.numericText())
                } else if telemetry.skinContactLost {
                    Text("Quitada")
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.amberStart)
                } else if telemetry.hrServiceMissing {
                    Text("Sin FC")
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.amberStart)
                } else if let batt = telemetry.batteryPercent {
                    Text("Helio \(batt)%")
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(batt <= 20 ? BevelColors.coralHigh : BevelColors.textSecondary)
                } else {
                    Text("Helio")
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textSecondary)
                }
            }
            .padding(.horizontal, 7)
            .frame(height: 26)
            .background(Capsule().fill(isCharging ? BevelColors.emeraldEnd.opacity(0.14) : BevelColors.glassChromeFill))
            .overlay(Capsule().strokeBorder((isCharging ? BevelColors.emeraldEnd : BevelColors.skyBlue).opacity(0.45), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
        .accessibilityLabel(
            "Amazfit Helio Strap conectada\(isCharging ? ", cargando" : "")\(bpm.map { ", \($0) pulsaciones por minuto en tiempo real" } ?? "")"
        )
        .onAppear {
            activeBeatBucket = beatBucket
            startHeartPulse(for: activeBeatBucket)
        }
        .onChange(of: beatBucket) { _, newBucket in
            if newBucket != activeBeatBucket {
                activeBeatBucket = newBucket
                startHeartPulse(for: newBucket)
            }
        }
        .onChange(of: isTabActive) { _, active in
            if active {
                activeBeatBucket = beatBucket
                startHeartPulse(for: activeBeatBucket)
            } else {
                withAnimation(.easeOut(duration: 0.15)) {
                    beatExpanded = false
                }
            }
        }
    }
}

/// Isolated direct-history sync pill for Amazfit Helio Strap so progress updates never trigger full `HoyScreen` redraws.
private struct HelioDirectSyncBanner: View {
    var telemetry: HelioLiveTelemetryState
    let onTap: () -> Void

    var body: some View {
        if telemetry.isSyncingDirectHistory {
            Button(action: onTap) {
                HStack(spacing: 9) {
                    ProgressView()
                        .scaleEffect(0.75)
                        .tint(BevelColors.skyBlue)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("Sincronizando Amazfit Helio Strap")
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                            .foregroundColor(BevelColors.textPrimary)
                        Text(telemetry.directSyncStatusText ?? "Descargando sueño, VFC nocturna y actividad directa (0xFEE0)…")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(BevelColors.textMuted)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(BevelColors.card))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(BevelColors.skyBlue.opacity(0.32), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}

/// Clean in-app TestFlight update notification card displayed directly at the top of `HoyScreen`.
private struct AppUpdateAvailableHomeCard: View {
    let manifest: AppUpdateManifest
    let onUpdate: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        BevelCard(cornerRadius: 20) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [BevelColors.skyBlue, BevelColors.indigoEnd],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 38, height: 38)
                    Image(systemName: "arrow.down.app.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Actualización disponible")
                            .font(ImprovingFont.cardTitle(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("v\(manifest.version)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.skyBlue)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(BevelColors.skyBlue.opacity(0.16)))
                    }
                    if let notes = manifest.notes, !notes.isEmpty {
                        Text(notes)
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .lineLimit(2)
                    }
                    Text(
                        manifest.isLikelyProcessingInTestFlight
                        ? "Build #\(manifest.build) · Recién subida (puede tardar 2–3 min en TestFlight)"
                        : "Build #\(manifest.build) · Lista en TestFlight"
                    )
                    .font(ImprovingFont.caption(10.5))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textMuted)
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 6) {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(BevelColors.textMuted)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(BevelColors.cardSubtle))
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
                            .background(
                                Capsule().fill(
                                    LinearGradient(
                                        colors: [BevelColors.skyBlue, BevelColors.indigoEnd],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(BevelColors.skyBlue.opacity(0.32), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Compact Zepp-Style Daytime Heart Rate Home Card (Matched to Body Battery & Bevel Aesthetic)

private struct DaytimeHeartRateHomeCard: View {
    var store: ImprovingStore

    @State private var scrubbedIndex: Int? = nil

    private static let hrRose = Color(hex: 0xF06498)
    private static let hrCoral = Color(hex: 0xFF6B7D)
    private static let sleepTint = Color(hex: 0x7A90EE)
    private static let workoutTint = Color(hex: 0xFF8A3D)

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
            // Ultra-compact empty state matching EnergyBankBatteryBar's footprint
            BevelCard(cornerRadius: 18) {
                HStack(spacing: 10) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(BevelColors.textMuted)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(BevelColors.cardSubtle))

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Frecuencia cardíaca")
                            .font(ImprovingFont.cardTitle(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("Sin lecturas este día")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                    }

                    Spacer()

                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("--")
                            .font(ImprovingFont.cardTitle(16))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textMuted)
                        Text("ppm")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        } else {
            let displayBpm: Int? = activePt.map { Int($0.value.rounded()) } ?? summary.latestBpm
            let vals = samples.map(\.value)
            let rawMin = min(vals.min() ?? 45, Double(summary.restingHrBpm ?? 60))
            let rawMax = max(vals.max() ?? 110, rawMin + 24)
            let yPad = max((rawMax - rawMin) * 0.12, 4.0)
            let yMin = max(30.0, floor((rawMin - yPad) / 5.0) * 5.0)
            let yMax = min(230.0, ceil((rawMax + yPad) / 5.0) * 5.0)
            let ySpan = max(yMax - yMin, 10.0)

            BevelCard(cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    // Compact Top Row: Heart icon + Title + Live/Scrubbed time pill + Hero BPM
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Self.hrRose)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Self.hrRose.opacity(0.16)))

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text("Frecuencia cardíaca")
                                    .font(ImprovingFont.cardTitle(14.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .lineLimit(1)

                                if let pt = activePt {
                                    let activeBand = summary.workoutBands.first { $0.range.contains(pt.minuteOfDay) }
                                    let pillTint = (activeBand != nil && activeBand?.isNap == false) ? Self.workoutTint : Self.hrRose
                                    HStack(spacing: 4) {
                                        Text(formatMinute(pt.minuteOfDay))
                                        if let band = activeBand {
                                            Text("· \(band.title)")
                                                .lineLimit(1)
                                        }
                                    }
                                    .font(ImprovingFont.microLabel(9.5))
                                    .monospacedDigit()
                                    .foregroundColor(pillTint)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(pillTint.opacity(0.16)))
                                } else if summary.isLive && isToday {
                                    HStack(spacing: 3.5) {
                                        Circle()
                                            .fill(BevelColors.emeraldEnd)
                                            .frame(width: 5.5, height: 5.5)
                                        Text("En directo")
                                            .font(ImprovingFont.microLabel(9))
                                            .foregroundColor(BevelColors.emeraldEnd)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(BevelColors.greenSoftBg))
                                } else if let tLbl = summary.latestTimeLabel {
                                    Text(tLbl)
                                        .font(ImprovingFont.microLabel(9.5))
                                        .monospacedDigit()
                                        .foregroundColor(BevelColors.textMuted)
                                }
                            }
                        }

                        Spacer(minLength: 4)

                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(displayBpm.map { "\($0)" } ?? "--")
                                .font(ImprovingFont.metricTile(21))
                                .monospacedDigit()
                                .foregroundColor(activePt != nil ? Self.hrRose : BevelColors.textPrimary)
                            Text("ppm")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textMuted)
                        }
                    }

                    // Compact Zepp-Style 24h Daytime Curve (00:00 -> 24:00) with Touch Scrubbing
                    if !samples.isEmpty {
                        VStack(spacing: 3) {
                            HStack(spacing: 5) {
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
                                        // Subtle sleep window tint band
                                        if let sw = sleepWindowMinutes {
                                            let sx = CGFloat(min(max(Double(sw.lowerBound), 0), 1440) / 1440.0) * size.width
                                            let ex = CGFloat(min(max(Double(sw.upperBound), 0), 1440) / 1440.0) * size.width
                                            if ex > sx {
                                                ctx.fill(
                                                    Path(CGRect(x: sx, y: 0, width: ex - sx, height: size.height)),
                                                    with: .color(Self.sleepTint.opacity(0.10))
                                                )
                                                ctx.fill(
                                                    Path(CGRect(x: sx, y: 0, width: ex - sx, height: 1.8)),
                                                    with: .color(Self.sleepTint.opacity(0.55))
                                                )
                                            }
                                        }

                                        // Workout & nap tint bands (warm amber for workouts, indigo for naps)
                                        for band in summary.workoutBands {
                                            let bx = CGFloat(min(max(Double(band.range.lowerBound), 0), 1440) / 1440.0) * size.width
                                            let bex = CGFloat(min(max(Double(band.range.upperBound), 0), 1440) / 1440.0) * size.width
                                            let bw = max(bex - bx, 3.0)
                                            let tint = band.isNap ? Self.sleepTint : Self.workoutTint
                                            ctx.fill(
                                                Path(CGRect(x: bx, y: 0, width: bw, height: size.height)),
                                                with: .color(tint.opacity(band.isNap ? 0.10 : 0.17))
                                            )
                                            ctx.fill(
                                                Path(CGRect(x: bx, y: 0, width: bw, height: 2.0)),
                                                with: .color(tint.opacity(band.isNap ? 0.55 : 0.80))
                                            )
                                        }

                                        // 3 subtle horizontal gridlines
                                        for frac in [0.05, 0.5, 0.95] as [CGFloat] {
                                            let y = size.height * frac
                                            var gp = Path()
                                            gp.move(to: CGPoint(x: 0, y: y))
                                            gp.addLine(to: CGPoint(x: size.width, y: y))
                                            ctx.stroke(gp, with: .color(BevelColors.chartGridLine), style: StrokeStyle(lineWidth: 0.8, dash: [2.5, 3.5]))
                                        }

                                        // Optional subtle RHR baseline reference
                                        if let rhr = summary.restingHrBpm, Double(rhr) > yMin && Double(rhr) < yMax {
                                            let ry = yForVal(Double(rhr))
                                            var rp = Path()
                                            rp.move(to: CGPoint(x: 0, y: ry))
                                            rp.addLine(to: CGPoint(x: size.width, y: ry))
                                            ctx.stroke(rp, with: .color(BevelColors.textMuted.opacity(0.35)), style: StrokeStyle(lineWidth: 0.9, dash: [4, 4]))
                                        }

                                        // Split continuous segments across gaps > 40 min so missing hours never fabricate bridges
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

                                        let strokeGradient = GraphicsContext.Shading.linearGradient(
                                            Gradient(colors: [Self.hrRose, Self.hrCoral]),
                                            startPoint: .zero,
                                            endPoint: CGPoint(x: size.width, y: 0)
                                        )
                                        let areaGradient = GraphicsContext.Shading.linearGradient(
                                            Gradient(colors: [Self.hrRose.opacity(0.26), Self.hrRose.opacity(0.02)]),
                                            startPoint: .zero,
                                            endPoint: CGPoint(x: 0, y: size.height)
                                        )

                                        for seg in segments {
                                            if seg.count == 1, let only = seg.first {
                                                let p = CGPoint(x: xForMod(only.minuteOfDay), y: yForVal(only.value))
                                                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.6, y: p.y - 2.6, width: 5.2, height: 5.2)), with: .color(Self.hrRose))
                                                continue
                                            }
                                            var line = Path()
                                            var area = Path()
                                            var prevPt = CGPoint.zero
                                            for (idx, pt) in seg.enumerated() {
                                                let p = CGPoint(x: xForMod(pt.minuteOfDay), y: yForVal(pt.value))
                                                if idx == 0 {
                                                    line.move(to: p)
                                                    area.move(to: CGPoint(x: p.x, y: size.height))
                                                    area.addLine(to: p)
                                                } else {
                                                    let midX = (prevPt.x + p.x) * 0.5
                                                    line.addCurve(to: p, control1: CGPoint(x: midX, y: prevPt.y), control2: CGPoint(x: midX, y: p.y))
                                                    area.addCurve(to: p, control1: CGPoint(x: midX, y: prevPt.y), control2: CGPoint(x: midX, y: p.y))
                                                }
                                                prevPt = p
                                            }
                                            area.addLine(to: CGPoint(x: prevPt.x, y: size.height))
                                            area.closeSubpath()
                                            ctx.fill(area, with: areaGradient)
                                            ctx.stroke(line, with: strokeGradient, style: StrokeStyle(lineWidth: 1.85, lineCap: .round, lineJoin: .round))
                                        }

                                        // Active scrubbed marker OR latest glowing terminal point
                                        if let pt = activePt {
                                            let sx = xForMod(pt.minuteOfDay)
                                            let sy = yForVal(pt.value)
                                            var vLine = Path()
                                            vLine.move(to: CGPoint(x: sx, y: 0))
                                            vLine.addLine(to: CGPoint(x: sx, y: size.height))
                                            ctx.stroke(vLine, with: .color(Self.hrRose.opacity(0.65)), style: StrokeStyle(lineWidth: 1.1, dash: [3, 3]))
                                            ctx.fill(Path(ellipseIn: CGRect(x: sx - 4.5, y: sy - 4.5, width: 9, height: 9)), with: .color(BevelColors.card))
                                            ctx.stroke(Path(ellipseIn: CGRect(x: sx - 4.5, y: sy - 4.5, width: 9, height: 9)), with: .color(Self.hrRose), lineWidth: 2.0)
                                        } else if let last = samples.last {
                                            let lx = xForMod(last.minuteOfDay)
                                            let ly = yForVal(last.value)
                                            ctx.fill(Path(ellipseIn: CGRect(x: lx - 5.2, y: ly - 5.2, width: 10.4, height: 10.4)), with: .color(Self.hrRose.opacity(0.24)))
                                            ctx.fill(Path(ellipseIn: CGRect(x: lx - 2.8, y: ly - 2.8, width: 5.6, height: 5.6)), with: .color(Self.hrCoral))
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
                                .frame(height: 54)

                                // Subtle right-edge micro Y-axis ticks (Max / Min)
                                VStack(alignment: .trailing) {
                                    Text("\(Int(yMax.rounded()))")
                                    Spacer()
                                    Text("\(Int(yMin.rounded()))")
                                }
                                .font(ImprovingFont.microLabel(8.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textMuted)
                                .frame(width: 22, height: 54)
                            }

                            // Zepp-style clean 24h time ticks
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
                            .font(ImprovingFont.microLabel(8.5))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textMuted)
                            .padding(.trailing, 27)
                        }
                    }

                    // Compact bottom stats row: Mín · Media · Máx (+ subtle FCR or sensor tag)
                    HStack(spacing: 10) {
                        compactHrStat(label: "Mín", value: summary.minBpm.map { "\($0)" } ?? "--", tint: BevelColors.tealLow)
                        compactHrStat(label: "Media", value: summary.avgBpm.map { "\($0)" } ?? "--", tint: BevelColors.textPrimary)
                        compactHrStat(label: "Máx", value: summary.maxBpm.map { "\($0)" } ?? "--", tint: Self.hrCoral)
                        Spacer(minLength: 4)
                        if let rhr = summary.restingHrBpm {
                            Text("FCR \(rhr)")
                                .font(ImprovingFont.microLabel(9.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(BevelColors.cardSubtle))
                        } else if let src = summary.sourceLabel {
                            Text(src)
                                .font(ImprovingFont.microLabel(9))
                                .foregroundColor(BevelColors.textMuted)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
            .onChange(of: summary.samples) { _, _ in
                scrubbedIndex = nil
            }
        }
    }

    private func compactHrStat(label: String, value: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3.5) {
            Text(label)
                .font(ImprovingFont.caption(10.5))
                .foregroundColor(BevelColors.textMuted)
            Text(value)
                .font(ImprovingFont.caption(12))
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundColor(tint)
        }
    }
}
