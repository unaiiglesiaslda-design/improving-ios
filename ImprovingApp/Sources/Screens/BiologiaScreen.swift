import SwiftUI

struct BiologiaScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onSelectHealthMetric: (HealthMetricKind) -> Void
    let onOpenBodyMetric: (BodyCompositionMetricKind) -> Void
    let onOpenVo2Max: () -> Void
    var onOpenCardioMetric: ((CardioMetricRoute) -> Void)? = nil
    let onNavigate: (OverlayRoute) -> Void

    @State private var expandedCategoryIds: Set<String> = ["sleep"]
    @State private var selectedLabImpactDetail: LabBiomarkerAgeImpact? = nil
    @State private var showBioInfoSheet: Bool = false
    @State private var showPaceExplanationSheet: Bool = false
    @State private var showShareBioSheet: Bool = false
    @State private var showScaleSheet: Bool = false
    @State private var showLabScannerSheet: Bool = false
    @State private var showLegalMedicalSheet: Bool = false
    @State private var pendingDeleteLabReport: LabReportRecord? = nil

    var body: some View {
        let _ = colorScheme
        let norms = store.personalizedNorms
        let recent30 = store.trailingCalendarSummaries(days: 30)
        let bioSnap = store.biologicalAgeSnapshot()
        let paceSnap = store.paceOfAgingSnapshot()
        let bioEval = bioSnap.eval
        let hasBioBase = bioSnap.hasData
        let meanRhr = bioSnap.meanRhr
        let meanHrv = bioSnap.meanHrv
        let meanSleep = bioSnap.meanSleep
        let meanSteps = bioSnap.meanSteps
        let vo2Val = bioSnap.vo2Val

        let chronologicalAge = bioEval.chronoAgeYears
        let bioDelta = hasBioBase ? bioEval.deltaYears : 0.0
        let bioAge = hasBioBase ? bioEval.bioAgeYears : chronologicalAge

        // Single-pass extraction over 30d summaries (avoids 7 repeated passes on every render)
        let series30: (
            sampledDays: Int,
            hrv: [Double],
            rhr: [Double],
            weight: [Double],
            fat: [Double],
            lean: [Double],
            vo2: [Double]
        ) = {
            var count = 0
            var hrv: [Double] = []
            var rhr: [Double] = []
            var weight: [Double] = []
            var fat: [Double] = []
            var lean: [Double] = []
            var vo2: [Double] = []
            hrv.reserveCapacity(recent30.count)
            rhr.reserveCapacity(recent30.count)
            for item in recent30 {
                guard let s = item.summary else { continue }
                count += 1
                if let v = s.hrvMs { hrv.append(v) }
                if let v = s.restingHrBpm { rhr.append(v) }
                if let v = s.bodyWeightKg { weight.append(v) }
                if let v = s.bodyFatPct { fat.append(v) }
                if let v = s.leanMassKg { lean.append(v) }
                if let v = s.vo2MaxMlKgMin { vo2.append(v) }
            }
            return (count, hrv, rhr, weight, fat, lean, vo2)
        }()

        let latestBiomarkers = store.latestBiomarkersByName
        let windowText = (series30.sampledDays >= 30 || series30.sampledDays == 0) ? "30 días" : "\(series30.sampledDays) días"

        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 1. Clean Glossy Header (`Edad biológica` + `<fecha> · 30 días` + circular `...` glass button)
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Edad biológica")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("\(store.fullDateLabel) · \(windowText)")
                            .font(ImprovingFont.caption(13))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer()
                    Menu {
                        Button { showShareBioSheet = true } label: {
                            Label("Compartir Edad Biológica", systemImage: "square.and.arrow.up")
                        }
                        Button { showBioInfoSheet = true } label: {
                            Label("Cómo se calcula", systemImage: "info.circle")
                        }
                        Divider()
                        Button { showScaleSheet = true } label: {
                            Label("Registrar peso / báscula", systemImage: "scalemass.fill")
                        }
                        Button { showLabScannerSheet = true } label: {
                            Label(store.isAIEnabled ? "Subir analítica de sangre (IA)" : "Subir analítica de sangre", systemImage: "doc.text.viewfinder")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 40, height: 40)
                            .background(AiLiquidGlassCapsule())
                    }
                }
                .padding(.top, 8)

                // 2. Asymmetric Glossy Hero Bento Row (`BIOLÓGICA` 56.5% + `RITMO` 43.5% with matched height)
                BioHeroSplitRow(leftRatio: 0.565, spacing: 10) {
                    biologicalAgeBentoCard(
                        bioAge: bioAge,
                        chronoAge: chronologicalAge,
                        diffYears: bioDelta,
                        hasData: hasBioBase
                    )

                    paceOfAgingBentoCard(paceSnap)
                }

                // Onboarding nudge when no real sensor history exists yet
                if !hasBioBase {
                    Button {
                        AppHaptics.selection()
                        onNavigate(.settingsAppleHealth)
                    } label: {
                        AiSurfaceCard(cornerRadius: 20, ambientTint: DetailSemanticColors.recoveryGreen) {
                            HStack(spacing: 12) {
                                AiGlassIconBadge(systemName: "heart.text.square.fill", tint: DetailSemanticColors.recoveryGreen, size: 42, iconSize: 18)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Activa tu Edad Biológica real")
                                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("Sincroniza Apple Salud o importa exportar.zip para calcular sueño, VFC, FCR y pasos reales.")
                                        .font(ImprovingFont.caption(12))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundColor(DetailSemanticColors.recoveryGreen)
                            }
                            .padding(14)
                        }
                    }
                    .buttonStyle(.plain)
                }

                // 3. 2-Column Glossy Quick Action Dock (`Báscula · Analítica`)
                quickActionDock()

                // 4. Group Card 1: `Sistema Nervioso y Sueño` (Sueño expanded with real-mean biomarker charts + Sistema autónomo)
                nervousAndSleepGroupCard(
                    bioEval: bioEval,
                    norms: norms,
                    meanSleep: meanSleep,
                    meanHrv: meanHrv
                )

                // 5. Group Card 2: `Cardio y Metabolismo` (Analíticas · Fitness cardiovascular · Actividad · Composición corporal)
                cardioAndMetabolismGroupCard(
                    bioEval: bioEval,
                    norms: norms,
                    meanSteps: meanSteps,
                    meanRhr: meanRhr,
                    vo2Val: vo2Val,
                    latestBiomarkers: latestBiomarkers
                )

                // 6. Unified `Otros biomarcadores` Glossy Card (sparklines with terminal dot + dual BP gauge + arrows)
                otherBiomarkersUnifiedCard(
                    hasBioBase: hasBioBase,
                    meanHrv: meanHrv,
                    meanRhr: meanRhr,
                    vo2Val: vo2Val,
                    weightSeries: series30.weight,
                    hrvSeries: series30.hrv,
                    rhrSeries: series30.rhr,
                    fatSeries: series30.fat,
                    leanSeries: series30.lean,
                    vo2Series: series30.vo2
                )

                // 7. Menstrual Cycle & Luteal Calibration Card (female profile or enabled)
                if store.userProfile.sex == .female || store.cycleTrackingSettings.isEnabled {
                    CycleTrackingBiologyCard(store: store)
                }

                // 8. Wellness Disclaimer & Scientific Literature Sources (App Store Guideline 1.4.1)
                Button {
                    AppHaptics.selection()
                    showLegalMedicalSheet = true
                } label: {
                    AiSurfaceCard(cornerRadius: 18) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Aviso de bienestar y fuentes científicas")
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text(AppDistributionChannel.medicalDisclaimerShort)
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.textMuted)
                                .padding(.top, 4)
                        }
                        .padding(13)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 155)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showLegalMedicalSheet) {
            LegalAndMedicalInfoSheet(initialSection: .medicalAndSources)
        }
        .sheet(isPresented: $showBioInfoSheet) {
            MetricMethodologyInfoSheet(kind: .biologicalAge, onClose: { showBioInfoSheet = false })
        }
        .sheet(isPresented: $showPaceExplanationSheet) {
            if let pace = store.paceOfAgingSnapshot() {
                PaceOfAgingDetailSheet(pace: pace, onOpenMethodology: {
                    showPaceExplanationSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        showBioInfoSheet = true
                    }
                }, onClose: {
                    showPaceExplanationSheet = false
                })
            } else {
                MetricMethodologyInfoSheet(kind: .biologicalAge, onClose: { showPaceExplanationSheet = false })
            }
        }
        .sheet(isPresented: $showShareBioSheet) {
            ShareSummaryCardSheet(store: store, kind: .biologicalAge, onClose: { showShareBioSheet = false })
        }
        .sheet(isPresented: $showScaleSheet) {
            ManualScaleLoggerSheet(store: store, onClose: { showScaleSheet = false })
        }
        .sheet(isPresented: $showLabScannerSheet) {
            LabReportScannerSheet(store: store, onClose: { showLabScannerSheet = false })
        }
        .sheet(item: $selectedLabImpactDetail) { impact in
            LabBiomarkerDetailSheet(
                store: store,
                biomarker: impact.biomarker,
                ageDeltaYears: impact.deltaYears,
                onAddNew: { showLabScannerSheet = true },
                onClose: { selectedLabImpactDetail = nil }
            )
        }
        .confirmationDialog(
            "¿Eliminar informe de analítica?",
            isPresented: Binding(
                get: { pendingDeleteLabReport != nil },
                set: { if !$0 { pendingDeleteLabReport = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Eliminar informe permanentemente", role: .destructive) {
                if let rep = pendingDeleteLabReport {
                    store.deleteLabReport(id: rep.id)
                }
                pendingDeleteLabReport = nil
            }
            Button("Cancelar", role: .cancel) { pendingDeleteLabReport = nil }
        } message: {
            Text("Se borrarán «\(pendingDeleteLabReport?.title ?? "este informe")» y sus \(pendingDeleteLabReport?.biomarkers.count ?? 0) biomarcadores.")
        }
    }

    // MARK: - 1A. Hero Left Bento Card (`BIOLÓGICA` + Curved Radial Arc Dial)

    private func biologicalAgeBentoCard(
        bioAge: Double,
        chronoAge: Double,
        diffYears: Double,
        hasData: Bool
    ) -> some View {
        let accent = hasData ? impactColor(diffYears) : AiRedesignPalette.textMuted
        let pill = hasData
            ? impactPillColors(diffYears)
            : (bg: AiRedesignPalette.neutralPillBg, fg: AiRedesignPalette.textSecondary)

        return Button {
            AppHaptics.selection()
            showBioInfoSheet = true
        } label: {
            AiSurfaceCard(cornerRadius: 24, ambientTint: hasData ? accent : nil) {
                VStack(alignment: .leading, spacing: 10) {
                    // Header: `BIOLÓGICA` + delta pill (`-1,2 años`)
                    HStack(alignment: .center, spacing: 6) {
                        Text("BIOLÓGICA")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .tracking(0.6)
                            .foregroundColor(AiRedesignPalette.textMuted)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text(hasData ? impactPillText(diffYears) : "Calibrando")
                            .font(.system(size: 10.8, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(pill.fg)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(pill.bg))
                            .overlay(Capsule().strokeBorder(pill.fg.opacity(0.22), lineWidth: 0.65))
                    }

                    // Main Stat: `18,3` + `vs 19,5`
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(hasData ? String(format: "%.1f", locale: AppFormatters.esLocale, bioAge) : "--")
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(hasData ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                        Text("vs \(String(format: "%.1f", locale: AppFormatters.esLocale, chronoAge))")
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                    }
                    .padding(.top, 2)

                    Spacer(minLength: 4)

                    // Concave Curved Radial Tick Arc Gauge
                    BioAgeArcGauge(
                        bioAge: bioAge,
                        chronoAge: chronoAge,
                        accentColor: accent,
                        hasData: hasData
                    )
                    .frame(height: 54)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 15)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Edad biológica")
        .accessibilityValue(hasData ? String(format: "%.1f años frente a %.1f cronológicos", locale: AppFormatters.esLocale, bioAge, chronoAge) : "Calibrando")
    }

    // MARK: - 1B. Hero Right Bento Card (`RITMO` + Gradient Track + Nested 30d Pocket)

    private func paceOfAgingBentoCard(_ pace: PaceOfAgingSnapshot?) -> some View {
        let accent: Color = {
            guard let p = pace else { return AiRedesignPalette.textMuted }
            if p.multiplier <= 0.88 { return DetailSemanticColors.recoveryGreen }
            if p.multiplier <= 1.12 { return DetailSemanticColors.sleepBlue }
            if p.multiplier <= 1.45 { return DetailSemanticColors.strainWarm }
            return DetailSemanticColors.hrCoral
        }()
        let shortStatus: String = {
            guard let p = pace else { return "Calibrando" }
            if p.multiplier <= 0.88 { return "Más lento" }
            if p.multiplier <= 1.12 { return "Normal" }
            return "Más rápido"
        }()
        let clampedFrac: Double = {
            guard let p = pace else { return 0.32 }
            return min(max((p.multiplier - 0.3) / 2.2, 0.06), 0.94)
        }()
        let dark = AiRedesignPalette.isDark

        return Button {
            AppHaptics.selection()
            if pace != nil {
                showPaceExplanationSheet = true
            } else {
                showBioInfoSheet = true
            }
        } label: {
            AiSurfaceCard(cornerRadius: 24, ambientTint: pace != nil ? accent : nil) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("RITMO")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .tracking(0.6)
                        .foregroundColor(AiRedesignPalette.textMuted)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(pace.map { String(format: "%.2fx", locale: AppFormatters.esLocale, $0.multiplier) } ?? "--")
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                        Text(shortStatus)
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }

                    // Slim Glossy Horizontal Gradient Track + Open Ring Thumb
                    GeometryReader { geo in
                        let w = max(geo.size.width, 1)
                        let thumbSize: CGFloat = 11.5
                        let curX = max(thumbSize * 0.5, min(w * CGFloat(clampedFrac), w - thumbSize * 0.5))
                        ZStack(alignment: .leading) {
                            ZStack(alignment: .top) {
                                Capsule(style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                DetailSemanticColors.recoveryGreen,
                                                DetailSemanticColors.strainWarm,
                                                DetailSemanticColors.hrCoral
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .opacity(dark ? 0.78 : 0.76)
                                Capsule(style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.white.opacity(dark ? 0.34 : 0.45), Color.clear],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(height: 2.0)
                                    .padding(.horizontal, 1)
                            }
                            .frame(height: 5.0)

                            if pace != nil {
                                Circle()
                                    .fill(dark ? Color(hex: 0x0B0E12) : Color(hex: 0xE9E6DF))
                                    .frame(width: thumbSize, height: thumbSize)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(accent, lineWidth: 2.2)
                                    )
                                    .shadow(color: accent.opacity(dark ? 0.55 : 0.28), radius: 4)
                                    .position(x: curX, y: 7.5)
                            }
                        }
                    }
                    .frame(height: 15)
                    .padding(.vertical, 2)

                    Spacer(minLength: 2)

                    // Nested Glossy 30-Day Prior Delta Pocket
                    AiGlassInsetTile(cornerRadius: 14) {
                        VStack(alignment: .leading, spacing: 2) {
                            if let delta = pace?.deltaVsPrior30d {
                                Text(impactPillText(delta))
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.84)
                            } else {
                                Text(pace != nil ? "Estable" : "Sin datos")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .lineLimit(1)
                            }
                            Text("vs 30d previos")
                                .font(.system(size: 10.8, weight: .medium, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 15)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Ritmo de envejecimiento")
        .accessibilityValue(pace.map { "\(String(format: "%.2fx", locale: AppFormatters.esLocale, $0.multiplier)), \(shortStatus)" } ?? "Calibrando")
    }

    // MARK: - 2. 2-Column Glossy Quick Action Dock (`Báscula · Analítica`)

    @ViewBuilder
    private func quickActionDock() -> some View {
        HStack(spacing: 10) {
            quickDockTile(
                icon: "scalemass",
                title: "Báscula",
                tint: DetailSemanticColors.sleepBlue
            ) {
                AppHaptics.selection()
                showScaleSheet = true
            }

            quickDockTile(
                icon: "testtube.2",
                title: "Analítica",
                tint: DetailSemanticColors.recoveryGreen
            ) {
                AppHaptics.selection()
                showLabScannerSheet = true
            }
        }
    }

    private func quickDockTile(
        icon: String,
        title: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            AiSurfaceCard(cornerRadius: 16) {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(tint)
                        .shadow(color: tint.opacity(AiRedesignPalette.isDark ? 0.40 : 0.14), radius: 5, y: 0)
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12.5)
                .padding(.horizontal, 10)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3A. Group Card 1: `Sistema Nervioso y Sueño`

    @ViewBuilder
    private func nervousAndSleepGroupCard(
        bioEval: BiologicalAgeEvaluation,
        norms: PersonalizedPhysiologyNorms,
        meanSleep: Double?,
        meanHrv: Double?
    ) -> some View {
        let consPct = store.sleepConsistencyPct
        let hasSleepRow = (meanSleep != nil || consPct != nil)
        let hasHrvRow = (meanHrv ?? 0) > 2.0

        if hasSleepRow || hasHrvRow {
            let sleepTotalDelta = (meanSleep != nil ? bioEval.sleepDelta : 0.0) + (consPct != nil ? bioEval.sleepConsistencyDelta : 0.0)
            let hrvTotalDelta = hasHrvRow ? bioEval.autonomicDelta : 0.0
            let groupNetDelta = sleepTotalDelta + hrvTotalDelta
            let groupPill = impactPillColors(groupNetDelta)

            AiSurfaceCard(cornerRadius: 24) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(alignment: .center, spacing: 8) {
                        Text("Sistema Nervioso y Sueño")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.88)
                        Spacer(minLength: 4)
                        Text(impactPillText(groupNetDelta))
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(groupPill.fg)
                            .padding(.horizontal, 9.5)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(groupPill.bg))
                            .overlay(Capsule().strokeBorder(groupPill.fg.opacity(0.22), lineWidth: 0.65))
                    }
                    .padding(.bottom, 1)

                    // 1. Sueño
                    if hasSleepRow {
                        let sleepSub: String = {
                            if let avgS = meanSleep {
                                let hrs = Int(avgS)
                                let mins = Int(((avgS - Double(hrs)) * 60).rounded())
                                if let c = consPct {
                                    return "\(hrs) h \(String(format: "%02d", mins)) min · Consistencia \(c)%"
                                }
                                return "\(hrs) h \(String(format: "%02d", mins)) min promedio (30 d)"
                            }
                            return "Consistencia circadiana \(consPct ?? 0)%"
                        }()
                        bioPillarCard(
                            id: "sleep",
                            icon: "moon",
                            tint: impactColor(sleepTotalDelta),
                            ringProgress: pillarRingProgress(for: sleepTotalDelta),
                            title: "Sueño",
                            subtitle: sleepSub,
                            deltaYears: sleepTotalDelta
                        ) {
                            if let avgS = meanSleep {
                                let hrs = Int(avgS)
                                let mins = Int(((avgS - Double(hrs)) * 60).rounded())
                                BioDotRangeSlider(
                                    title: "Duración media (30 d)",
                                    valueLabel: "\(hrs) h \(String(format: "%02d", mins)) min",
                                    minLabel: "5 h",
                                    maxLabel: "10 h",
                                    deltaText: sliderDeltaNumber(bioEval.sleepDelta),
                                    deltaUnit: "años",
                                    positionFrac: min(max((avgS - 5.0) / 5.0, 0.05), 0.95),
                                    fillStartFrac: min(max((norms.sleepLowHours - 5.0) / 5.0, 0.10), 0.70),
                                    fillEndFrac: min(max((norms.sleepHighHours - 5.0) / 5.0, 0.45), 0.96),
                                    accentColor: DetailSemanticColors.recoveryGreen,
                                    deltaColor: impactColor(bioEval.sleepDelta),
                                    zoneMode: .sweetSpotMiddle,
                                    onTap: { onSelectHealthMetric(.sleepDuration) }
                                )
                            }
                            if let c = consPct {
                                if meanSleep != nil {
                                    Divider().background(AiRedesignPalette.divider)
                                }
                                BioDotRangeSlider(
                                    title: "Consistencia circadiana",
                                    valueLabel: "\(c)%",
                                    minLabel: "30%",
                                    maxLabel: "100%",
                                    deltaText: sliderDeltaNumber(bioEval.sleepConsistencyDelta),
                                    deltaUnit: "años",
                                    positionFrac: min(max(Double(c - 30) / 70.0, 0.05), 0.95),
                                    fillStartFrac: 0.64,
                                    fillEndFrac: 0.96,
                                    accentColor: DetailSemanticColors.sleepBlue,
                                    deltaColor: impactColor(bioEval.sleepConsistencyDelta),
                                    onTap: {
                                        store.selectedBioLongevityMetric = .sleepConsistency
                                        onNavigate(.bioLongevityMetricDetail)
                                    }
                                )
                            }
                        }
                    }

                    // 2. Sistema autónomo (VFC)
                    if let avgH = meanHrv, avgH > 2.0 {
                        let hrvMin = min(20.0, floor(max(min(avgH, norms.hrvLowMs) - 5.0, 5.0) / 5.0) * 5.0)
                        let hrvMax = max(130.0, ceil((max(avgH, norms.hrvHighMs) + 15.0) / 10.0) * 10.0)
                        let hrvSpan = max(hrvMax - hrvMin, 20.0)
                        bioPillarCard(
                            id: "autonomic",
                            icon: "waveform.path.ecg",
                            tint: impactColor(bioEval.autonomicDelta),
                            ringProgress: pillarRingProgress(for: bioEval.autonomicDelta),
                            title: "Sistema autónomo",
                            subtitle: String(format: "%.1f ms promedio (30 d)", locale: AppFormatters.esLocale, avgH),
                            deltaYears: bioEval.autonomicDelta
                        ) {
                            BioDotRangeSlider(
                                title: "VFC media (30 d)",
                                valueLabel: String(format: "%.1f ms", locale: AppFormatters.esLocale, avgH),
                                minLabel: "\(Int(hrvMin)) ms",
                                maxLabel: "\(Int(hrvMax)) ms",
                                deltaText: sliderDeltaNumber(bioEval.autonomicDelta),
                                deltaUnit: "años",
                                positionFrac: min(max((avgH - hrvMin) / hrvSpan, 0.04), 0.96),
                                fillStartFrac: min(max((norms.hrvLowMs - hrvMin) / hrvSpan, 0.12), 0.72),
                                fillEndFrac: min(max((norms.hrvHighMs - hrvMin) / hrvSpan, 0.35), 0.94),
                                accentColor: DetailSemanticColors.recoveryGreen,
                                deltaColor: impactColor(bioEval.autonomicDelta),
                                onTap: { onSelectHealthMetric(.hrv) }
                            )
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    // MARK: - 3B. Group Card 2: `Cardio y Metabolismo`

    @ViewBuilder
    private func cardioAndMetabolismGroupCard(
        bioEval: BiologicalAgeEvaluation,
        norms: PersonalizedPhysiologyNorms,
        meanSteps: Int?,
        meanRhr: Double?,
        vo2Val: Double?,
        latestBiomarkers: [LabBiomarkerItem]
    ) -> some View {
        let hasLabs = !latestBiomarkers.isEmpty
        let hasFitness = (meanRhr != nil || vo2Val != nil)
        let hasActivity = (meanSteps != nil || bioEval.hasWeeklyZones || bioEval.hasWeeklyStrength)
        let hasBody = bioEval.hasBody

        let combinedActivityDelta = (meanSteps != nil ? bioEval.activityDelta : 0)
            + (bioEval.hasWeeklyZones ? bioEval.weeklyZonesDelta : 0)
            + (bioEval.hasWeeklyStrength ? bioEval.weeklyStrengthDelta : 0)
        let groupNetDelta = (hasLabs ? bioEval.bloodLabsDelta : 0)
            + (hasFitness ? bioEval.fitnessDelta : 0)
            + (hasActivity ? combinedActivityDelta : 0)
            + (hasBody ? bioEval.bodyDelta : 0)
        let groupPill = impactPillColors(groupNetDelta)

        AiSurfaceCard(cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Cardio y Metabolismo")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.88)
                    Spacer(minLength: 4)
                    if hasLabs || hasFitness || hasActivity || hasBody {
                        Text(impactPillText(groupNetDelta))
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(groupPill.fg)
                            .padding(.horizontal, 9.5)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(groupPill.bg))
                            .overlay(Capsule().strokeBorder(groupPill.fg.opacity(0.22), lineWidth: 0.65))
                    }
                }
                .padding(.bottom, 1)

                // 1. Analíticas de sangre
                if latestBiomarkers.isEmpty {
                    Button {
                        AppHaptics.selection()
                        showLabScannerSheet = true
                    } label: {
                        AiGlassInsetTile(cornerRadius: 18) {
                            HStack(spacing: 12) {
                                BioPillarRingBadge(
                                    icon: "cross.case",
                                    tint: DetailSemanticColors.recoveryGreen,
                                    progress: 0.25
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Analíticas de sangre")
                                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("Sube PDF o foto para afinar biomarcadores")
                                        .font(ImprovingFont.caption(12))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 4)
                                Text("+ Subir")
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                                    .overlay(Capsule().strokeBorder(AiRedesignPalette.emeraldPillFg.opacity(0.22), lineWidth: 0.65))
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 12)
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    let latestRep = store.labReports.first
                    let ageDaysText: String = {
                        guard let iso = latestRep?.dateIso,
                              let dt = AppFormatters.parseIsoDay(iso) else {
                            return "\(latestBiomarkers.count) biomarcadores"
                        }
                        let days = max(Calendar.current.dateComponents([.day], from: dt, to: Date()).day ?? 0, 0)
                        if days == 0 { return "\(latestBiomarkers.count) biomarcadores · Hoy" }
                        return "\(latestBiomarkers.count) biomarcadores · \(days) días"
                    }()
                    bioPillarCard(
                        id: "labs",
                        icon: "cross.case",
                        tint: impactColor(bioEval.bloodLabsDelta),
                        ringProgress: pillarRingProgress(for: bioEval.bloodLabsDelta),
                        title: "Analíticas de sangre",
                        subtitle: ageDaysText,
                        deltaYears: bioEval.bloodLabsDelta
                    ) {
                        if let rep = latestRep {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rep.title)
                                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("Impacto clínico: \(impactDescription(bioEval.bloodLabsDelta))")
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(impactColor(bioEval.bloodLabsDelta))
                                }
                                Spacer()
                                Menu {
                                    Button("Añadir nueva analítica / marcador", systemImage: "plus") {
                                        showLabScannerSheet = true
                                    }
                                    Button("Eliminar último informe", systemImage: "trash", role: .destructive) {
                                        pendingDeleteLabReport = rep
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .font(.system(size: 16))
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                }
                            }
                            Divider().background(AiRedesignPalette.divider)
                        }

                        ForEach(Array(bioEval.labImpacts.enumerated()), id: \.element.id) { idx, impact in
                            LabBiomarkerBarRow(
                                item: impact.biomarker,
                                ageDeltaYears: impact.deltaYears,
                                onTap: { selectedLabImpactDetail = impact }
                            )
                            if idx < bioEval.labImpacts.count - 1 {
                                Divider().background(AiRedesignPalette.divider)
                            }
                        }
                    }
                }

                // 2. Fitness cardiovascular
                if hasFitness {
                    bioPillarCard(
                        id: "fitness",
                        icon: "heart",
                        tint: impactColor(bioEval.fitnessDelta),
                        ringProgress: pillarRingProgress(for: bioEval.fitnessDelta),
                        title: "Fitness cardiovascular",
                        subtitle: meanRhr.map { String(format: "FCR media %.1f ppm", locale: AppFormatters.esLocale, $0) } ?? "VO₂ máx. registrado",
                        deltaYears: bioEval.fitnessDelta
                    ) {
                        if let v = vo2Val {
                            BioDotRangeSlider(
                                title: "VO₂ máx.",
                                valueLabel: String(format: "%.1f", locale: AppFormatters.esLocale, v),
                                minLabel: "20",
                                maxLabel: "65",
                                deltaText: sliderDeltaNumber(bioEval.vo2Delta),
                                deltaUnit: "años",
                                positionFrac: min(max((v - 20.0) / 45.0, 0.05), 0.95),
                                fillStartFrac: min(max((norms.vo2GoodThreshold - 20.0) / 45.0, 0.10), 0.75),
                                fillEndFrac: min(max((norms.vo2ExcellentThreshold - 20.0) / 45.0, 0.35), 0.95),
                                accentColor: DetailSemanticColors.strainWarm,
                                deltaColor: impactColor(bioEval.vo2Delta),
                                onTap: { onOpenVo2Max() }
                            )
                        }
                        if let r = meanRhr {
                            if vo2Val != nil { Divider().background(AiRedesignPalette.divider) }
                            BioDotRangeSlider(
                                title: "FC en reposo (30 d)",
                                valueLabel: String(format: "%.1f ppm", locale: AppFormatters.esLocale, r),
                                minLabel: "40",
                                maxLabel: "90",
                                deltaText: sliderDeltaNumber(bioEval.rhrDelta),
                                deltaUnit: "años",
                                positionFrac: min(max((r - 40.0) / 50.0, 0.05), 0.95),
                                fillStartFrac: min(max((norms.rhrLowBpm - 40.0) / 50.0, 0.04), 0.50),
                                fillEndFrac: min(max((norms.rhrHighBpm - 40.0) / 50.0, 0.20), 0.80),
                                accentColor: DetailSemanticColors.recoveryGreen,
                                deltaColor: impactColor(bioEval.rhrDelta),
                                zoneMode: .lowerIsBetter,
                                onTap: { onSelectHealthMetric(.restingHeartRate) }
                            )
                        }
                    }
                }

                // 3. Actividad
                if hasActivity {
                    let zp = store.longevityZoneProgress
                    let activitySub: String = {
                        var parts: [String] = []
                        if let avgSt = meanSteps { parts.append("\(avgSt) pasos/d") }
                        if bioEval.hasWeeklyZones { parts.append("Z1–5: \(zp.weeklyZone1To3Minutes + zp.weeklyZone4To5Minutes) min/sem") }
                        if bioEval.hasWeeklyStrength { parts.append("Fuerza: \(zp.weeklyStrengthMinutes)m") }
                        return parts.joined(separator: " · ")
                    }()
                    bioPillarCard(
                        id: "activity",
                        icon: "figure.run",
                        tint: impactColor(combinedActivityDelta),
                        ringProgress: pillarRingProgress(for: combinedActivityDelta),
                        title: "Actividad",
                        subtitle: activitySub,
                        deltaYears: combinedActivityDelta
                    ) {
                        if let avgSt = meanSteps {
                            BioDotRangeSlider(
                                title: "Número de pasos medio (30 d)",
                                valueLabel: String(format: "%.1fk", locale: AppFormatters.esLocale, Double(avgSt) / 1000.0),
                                minLabel: "0",
                                maxLabel: "16k",
                                deltaText: sliderDeltaNumber(bioEval.activityDelta),
                                deltaUnit: "años",
                                positionFrac: min(max(Double(avgSt) / 16000.0, 0.04), 0.96),
                                fillStartFrac: min(max(Double(norms.dailyStepsGoal) / 16000.0, 0.25), 0.75),
                                fillEndFrac: 0.90,
                                accentColor: DetailSemanticColors.recoveryGreen,
                                deltaColor: impactColor(bioEval.activityDelta),
                                onTap: {
                                    store.selectedBioLongevityMetric = .dailySteps
                                    onNavigate(.bioLongevityMetricDetail)
                                }
                            )
                        }
                        if bioEval.hasWeeklyZones {
                            if meanSteps != nil { Divider().background(AiRedesignPalette.divider) }
                            BioDotRangeSlider(
                                title: "Zonas cardíacas semanales",
                                valueLabel: "\(zp.weeklyZone1To3Minutes + zp.weeklyZone4To5Minutes) min/sem",
                                minLabel: "0",
                                maxLabel: "240m",
                                deltaText: sliderDeltaNumber(bioEval.weeklyZonesDelta),
                                deltaUnit: "años",
                                positionFrac: min(max(Double(zp.weeklyZone1To3Minutes + zp.weeklyZone4To5Minutes) / 240.0, 0.05), 0.95),
                                fillStartFrac: 0.60,
                                fillEndFrac: 0.95,
                                accentColor: DetailSemanticColors.recoveryGreen,
                                deltaColor: impactColor(bioEval.weeklyZonesDelta),
                                onTap: {
                                    if let onOpenCardioMetric {
                                        onOpenCardioMetric(.hrZones)
                                    } else {
                                        onNavigate(.trainingLoad)
                                    }
                                }
                            )
                        }
                        if bioEval.hasWeeklyStrength {
                            if meanSteps != nil || bioEval.hasWeeklyZones { Divider().background(AiRedesignPalette.divider) }
                            BioDotRangeSlider(
                                title: "Fuerza muscular semanal (\(zp.weeklyStrengthSessions) ses.)",
                                valueLabel: "\(zp.weeklyStrengthMinutes) min",
                                minLabel: "0",
                                maxLabel: "180m",
                                deltaText: sliderDeltaNumber(bioEval.weeklyStrengthDelta),
                                deltaUnit: "años",
                                positionFrac: min(max(Double(zp.weeklyStrengthMinutes) / 180.0, 0.05), 0.95),
                                fillStartFrac: 0.42,
                                fillEndFrac: 0.92,
                                accentColor: DetailSemanticColors.strainWarm,
                                deltaColor: impactColor(bioEval.weeklyStrengthDelta),
                                onTap: {
                                    if let onOpenCardioMetric {
                                        onOpenCardioMetric(.strengthVolume)
                                    } else {
                                        onNavigate(.trainingLoad)
                                    }
                                }
                            )
                        }
                    }
                }

                // 4. Composición corporal
                if hasBody {
                    let wNow = store.latestBodyWeightKg ?? store.userProfile.weightKg
                    let hm = max(store.userProfile.heightCm / 100.0, 1.2)
                    let bmiNow = wNow / (hm * hm)
                    let bfOpt = store.latestBodyFatPct
                    bioPillarCard(
                        id: "body",
                        icon: "figure.stand",
                        tint: abs(bioEval.bodyDelta) < 0.05 ? DetailSemanticColors.sleepBlue : impactColor(bioEval.bodyDelta),
                        ringProgress: pillarRingProgress(for: bioEval.bodyDelta),
                        title: "Composición corporal",
                        subtitle: bfOpt.map { String(format: "Grasa %.1f%% · IMC %.1f", locale: AppFormatters.esLocale, $0, bmiNow) }
                            ?? String(format: "IMC %.1f · %.1f kg", locale: AppFormatters.esLocale, bmiNow, wNow),
                        deltaYears: bioEval.bodyDelta
                    ) {
                        if let bf = bfOpt {
                            BioDotRangeSlider(
                                title: "Grasa corporal",
                                valueLabel: String(format: "%.1f%%", locale: AppFormatters.esLocale, bf),
                                minLabel: "6%",
                                maxLabel: "38%",
                                deltaText: sliderDeltaNumber(bioEval.bodyDelta),
                                deltaUnit: "años",
                                positionFrac: min(max((bf - 6.0) / 32.0, 0.04), 0.96),
                                fillStartFrac: min(max((norms.optimalBodyFatLowPct - 6.0) / 32.0, 0.08), 0.65),
                                fillEndFrac: min(max((norms.optimalBodyFatHighPct - 6.0) / 32.0, 0.25), 0.85),
                                accentColor: DetailSemanticColors.sleepBlue,
                                deltaColor: impactColor(bioEval.bodyDelta),
                                zoneMode: .sweetSpotMiddle,
                                onTap: { onOpenBodyMetric(.bodyFat) }
                            )
                        } else {
                            BioDotRangeSlider(
                                title: "Índice de masa corporal (IMC)",
                                valueLabel: String(format: "%.1f", locale: AppFormatters.esLocale, bmiNow),
                                minLabel: "16",
                                maxLabel: "34",
                                deltaText: sliderDeltaNumber(bioEval.bodyDelta),
                                deltaUnit: "años",
                                positionFrac: min(max((bmiNow - 16.0) / 18.0, 0.04), 0.96),
                                fillStartFrac: min(max((norms.bmiOptimalLow - 16.0) / 18.0, 0.10), 0.55),
                                fillEndFrac: min(max((norms.bmiOptimalHigh - 16.0) / 18.0, 0.30), 0.75),
                                accentColor: DetailSemanticColors.sleepBlue,
                                deltaColor: impactColor(bioEval.bodyDelta),
                                zoneMode: .sweetSpotMiddle,
                                onTap: { onOpenBodyMetric(.weight) }
                            )
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: - Collapsible Glossy Pillar Card with Circular Progress Ring Icon

    private func bioPillarCard<Content: View>(
        id: String,
        icon: String,
        tint: Color,
        ringProgress: Double,
        title: String,
        subtitle: String,
        deltaYears: Double,
        @ViewBuilder details: @escaping () -> Content
    ) -> some View {
        let isExpanded = expandedCategoryIds.contains(id)
        let pill = impactPillColors(deltaYears)

        return AiGlassInsetTile(cornerRadius: 18, borderAccent: isExpanded ? tint : nil) {
            VStack(alignment: .leading, spacing: 11) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        if isExpanded {
                            expandedCategoryIds.remove(id)
                        } else {
                            expandedCategoryIds.insert(id)
                        }
                    }
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        BioPillarRingBadge(
                            icon: icon,
                            tint: tint,
                            progress: ringProgress
                        )

                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(title)
                                .font(.system(size: 14.8, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                            Text(subtitle)
                                .font(ImprovingFont.caption(12.2))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer(minLength: 6)

                        Text(impactPillText(deltaYears))
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(pill.fg)
                            .lineLimit(1)
                            .padding(.horizontal, 9.5)
                            .padding(.vertical, 4.5)
                            .background(Capsule().fill(pill.bg))
                            .overlay(Capsule().strokeBorder(pill.fg.opacity(0.22), lineWidth: 0.65))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    Divider().background(AiRedesignPalette.divider)
                    details()
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 12.5)
        }
    }

    // MARK: - 4. Unified `Otros biomarcadores` Glossy Card

    @ViewBuilder
    private func otherBiomarkersUnifiedCard(
        hasBioBase: Bool,
        meanHrv: Double?,
        meanRhr: Double?,
        vo2Val: Double?,
        weightSeries: [Double],
        hrvSeries: [Double],
        rhrSeries: [Double],
        fatSeries: [Double],
        leanSeries: [Double],
        vo2Series: [Double]
    ) -> some View {
        let hasAnyOtherRow = store.latestBodyWeightKg != nil
            || store.dataAvailability.hasHrvData || meanHrv != nil
            || store.dataAvailability.hasRestingHrData || meanRhr != nil
            || store.latestBodyFatPct != nil
            || store.latestLeanMassKg != nil
            || vo2Val != nil
            || store.latestBloodPressure != nil

        if hasAnyOtherRow || !hasBioBase {
        AiSurfaceCard(cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Otros biomarcadores")
                    .font(.system(size: 16.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(.bottom, 2)

                if let w = store.latestBodyWeightKg {
                    otherBioRow(
                        title: "Peso",
                        statusText: "Registrado",
                        statusColor: DetailSemanticColors.sleepBlue,
                        value: String(format: "%.1f kg", locale: AppFormatters.esLocale, w),
                        lineColor: DetailSemanticColors.sleepBlue,
                        points: weightSeries.isEmpty ? [w, w] : weightSeries
                    ) { onOpenBodyMetric(.weight) }
                }

                if store.dataAvailability.hasHrvData || meanHrv != nil {
                    let val = store.dataAvailability.hasHrvData ? store.hrvMs : (meanHrv ?? 0)
                    otherBioRow(
                        title: "VFC histórico",
                        statusText: "Real",
                        statusColor: DetailSemanticColors.recoveryGreen,
                        value: String(format: "%.1f ms", locale: AppFormatters.esLocale, val),
                        lineColor: DetailSemanticColors.recoveryGreen,
                        points: hrvSeries.isEmpty ? [val, val] : hrvSeries
                    ) { onSelectHealthMetric(.hrv) }
                }

                if store.dataAvailability.hasRestingHrData || meanRhr != nil {
                    let val = store.dataAvailability.hasRestingHrData ? store.restingHrBpm : (meanRhr ?? 0)
                    otherBioRow(
                        title: "Históricos FCR",
                        statusText: "Real",
                        statusColor: DetailSemanticColors.sleepBlue,
                        value: String(format: "%.1f ppm", locale: AppFormatters.esLocale, val),
                        lineColor: DetailSemanticColors.sleepBlue,
                        points: rhrSeries.isEmpty ? [val, val] : rhrSeries
                    ) { onSelectHealthMetric(.restingHeartRate) }
                }

                if let fat = store.latestBodyFatPct {
                    otherBioRow(
                        title: "Grasa corporal",
                        statusText: "Registrado",
                        statusColor: DetailSemanticColors.strainWarm,
                        value: String(format: "%.1f%%", locale: AppFormatters.esLocale, fat),
                        lineColor: DetailSemanticColors.strainWarm,
                        points: fatSeries.isEmpty ? [fat, fat] : fatSeries
                    ) { onOpenBodyMetric(.bodyFat) }
                }

                if let lean = store.latestLeanMassKg {
                    otherBioRow(
                        title: "Masa magra",
                        statusText: "Registrado",
                        statusColor: DetailSemanticColors.recoveryGreen,
                        value: String(format: "%.1f kg", locale: AppFormatters.esLocale, lean),
                        lineColor: DetailSemanticColors.recoveryGreen,
                        points: leanSeries.isEmpty ? [lean, lean] : leanSeries
                    ) { onOpenBodyMetric(.leanMass) }
                }

                if let v = vo2Val {
                    otherBioRow(
                        title: "VO2 máx.",
                        statusText: "Registrado",
                        statusColor: DetailSemanticColors.strainWarm,
                        value: String(format: "%.1f", locale: AppFormatters.esLocale, v),
                        lineColor: DetailSemanticColors.strainWarm,
                        points: vo2Series.isEmpty ? [v, v] : vo2Series
                    ) { onOpenVo2Max() }
                }

                if let bp = store.latestBloodPressure {
                    let bpColor: Color = (bp.sys < 125 && bp.dia < 82)
                        ? DetailSemanticColors.recoveryGreen
                        : ((bp.sys < 135 && bp.dia < 88) ? DetailSemanticColors.strainWarm : DetailSemanticColors.hrCoral)
                    let bpLabel: String = (bp.sys < 125 && bp.dia < 82)
                        ? "Óptima"
                        : ((bp.sys < 135 && bp.dia < 88) ? "Normal-alta" : "Elevada")
                    bloodPressureOtherRow(
                        statusText: bpLabel,
                        statusColor: bpColor,
                        sys: bp.sys,
                        dia: bp.dia
                    ) { onOpenBodyMetric(.bloodPressure) }
                }

                if !hasBioBase {
                    AiGlassInsetTile(cornerRadius: 15) {
                        Text("Importa tus datos de Apple Health o conecta tu dispositivo en Ajustes para calcular tu biología real sin valores inventados.")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .padding(14)
                    }
                }
            }
            .padding(16)
        }
        }
    }

    private func otherBioRow(
        title: String,
        statusText: String,
        statusColor: Color,
        value: String,
        lineColor: Color,
        points: [Double],
        onClick: @escaping () -> Void
    ) -> some View {
        Button {
            AppHaptics.selection()
            onClick()
        } label: {
            AiGlassInsetTile(cornerRadius: 16) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3.5) {
                        Text(title)
                            .font(.system(size: 14.2, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        HStack(spacing: 5) {
                            Text(statusText)
                                .font(ImprovingFont.caption(12.2))
                                .fontWeight(.semibold)
                                .foregroundColor(statusColor)
                            Text("·")
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Text(value)
                                .font(ImprovingFont.caption(12.2))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    Spacer(minLength: 6)
                    BioMiniSparkline(values: points, lineColor: lineColor)
                        .frame(width: 64, height: 24)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12.5)
            }
        }
        .buttonStyle(.plain)
    }

    private func bloodPressureOtherRow(
        statusText: String,
        statusColor: Color,
        sys: Int,
        dia: Int,
        onClick: @escaping () -> Void
    ) -> some View {
        Button {
            AppHaptics.selection()
            onClick()
        } label: {
            AiGlassInsetTile(cornerRadius: 16) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3.5) {
                        Text("Presión arterial")
                            .font(.system(size: 14.2, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        HStack(spacing: 5) {
                            Text(statusText)
                                .font(ImprovingFont.caption(12.2))
                                .fontWeight(.semibold)
                                .foregroundColor(statusColor)
                            Text("·")
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Text("\(sys)/\(dia) mmHg")
                                .font(ImprovingFont.caption(12.2))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    Spacer(minLength: 6)
                    BioMiniBloodPressureGauge(sys: sys, dia: dia, accentColor: statusColor)
                        .frame(width: 64, height: 20)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12.5)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Formatting & Semantic Color Helpers

    private func pillarRingProgress(for deltaYears: Double) -> Double {
        // Rejuvenating negative delta -> fuller arc (up to 0.90); adverse positive -> shorter arc (down to 0.34)
        let norm = 0.66 - (deltaYears * 0.24)
        return min(max(norm, 0.34), 0.90)
    }

    private func impactColor(_ deltaYears: Double) -> Color {
        if deltaYears <= -0.05 { return DetailSemanticColors.recoveryGreen }
        if deltaYears >= 0.80 { return DetailSemanticColors.hrCoral }
        if deltaYears >= 0.05 { return DetailSemanticColors.strainWarm }
        return AiRedesignPalette.textSecondary
    }

    private func impactPillColors(_ deltaYears: Double) -> (bg: Color, fg: Color) {
        if deltaYears <= -0.05 {
            return (AiRedesignPalette.emeraldPillBg, AiRedesignPalette.emeraldPillFg)
        }
        if deltaYears >= 0.80 {
            return (AiRedesignPalette.coralPillBg, AiRedesignPalette.coralPillFg)
        }
        if deltaYears >= 0.05 {
            return (AiRedesignPalette.amberPillBg, AiRedesignPalette.amberPillFg)
        }
        return (AiRedesignPalette.neutralPillBg, AiRedesignPalette.textSecondary)
    }

    private func impactPillText(_ deltaYears: Double) -> String {
        if abs(deltaYears) < 0.05 { return "0,0 años" }
        return String(format: "%+.1f años", locale: AppFormatters.esLocale, deltaYears)
    }

    private func sliderDeltaNumber(_ deltaYears: Double) -> String {
        if abs(deltaYears) < 0.05 { return "0,0" }
        return String(format: "%+.1f", locale: AppFormatters.esLocale, deltaYears)
    }

    private func impactDescription(_ deltaYears: Double) -> String {
        if deltaYears <= -0.05 {
            return String(format: "resta %.1f años", locale: AppFormatters.esLocale, abs(deltaYears))
        }
        if deltaYears >= 0.05 {
            return String(format: "suma %.1f años", locale: AppFormatters.esLocale, deltaYears)
        }
        return "efecto neutro (0,0 años)"
    }
}

// MARK: - Equal-Height Asymmetric Bento Row Layout (Zero GeometryReader Overhead)

private struct BioHeroSplitRow: Layout {
    var leftRatio: CGFloat = 0.565
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else {
            return subviews.first?.sizeThatFits(proposal) ?? .zero
        }
        let totalW = proposal.width ?? 348
        let usableW = max(totalW - spacing, 120)
        let leftW = (usableW * leftRatio).rounded(.down)
        let rightW = usableW - leftW
        let leftSize = subviews[0].sizeThatFits(ProposedViewSize(width: leftW, height: nil))
        let rightSize = subviews[1].sizeThatFits(ProposedViewSize(width: rightW, height: nil))
        return CGSize(width: totalW, height: max(leftSize.height, rightSize.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else {
            subviews.first?.place(at: bounds.origin, proposal: proposal)
            return
        }
        let usableW = max(bounds.width - spacing, 120)
        let leftW = (usableW * leftRatio).rounded(.down)
        let rightW = usableW - leftW
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            proposal: ProposedViewSize(width: leftW, height: bounds.height)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX + leftW + spacing, y: bounds.minY),
            proposal: ProposedViewSize(width: rightW, height: bounds.height)
        )
    }
}

// MARK: - Concave Curved Radial Tick Arc Dial (`BIOLÓGICA` Hero Visual)

private struct BioAgeArcGauge: View {
    let bioAge: Double
    let chronoAge: Double
    let accentColor: Color
    let hasData: Bool

    var body: some View {
        let dark = AiRedesignPalette.isDark
        let halfSpanYears = max(5.5, abs(bioAge - chronoAge) * 1.65)
        let chronoFrac = 0.52
        let bioFrac = min(max(chronoFrac + (bioAge - chronoAge) / (halfSpanYears * 2.0), 0.10), 0.90)

        Canvas { ctx, sz in
            let w = max(sz.width, 1)
            let h = max(sz.height, 1)
            let arcHalfAngle: Double = 0.66
            let radius = (w * 0.44) / CGFloat(sin(arcHalfAngle))
            let yBottom = h * 0.64
            let centerY = yBottom - radius
            let centerX = w * 0.5

            func arcPoint(at frac: Double, radiusOffset: CGFloat = 0) -> CGPoint {
                let theta = (frac - 0.5) * 2.0 * arcHalfAngle
                let r = radius + radiusOffset
                return CGPoint(
                    x: centerX + r * CGFloat(sin(theta)),
                    y: centerY + r * CGFloat(cos(theta))
                )
            }

            // 1. 15 Radial Ticks along concave smile curve
            let tickCount = 15
            let tickColor = dark ? Color.white.opacity(0.22) : Color(hex: 0x26231D, alpha: 0.22)
            let tickHighlight = accentColor.opacity(dark ? 0.55 : 0.48)
            let loFrac = min(bioFrac, chronoFrac)
            let hiFrac = max(bioFrac, chronoFrac)

            for i in 0..<tickCount {
                let u = Double(i) / Double(tickCount - 1)
                let innerPt = arcPoint(at: u, radiusOffset: -3.8)
                let outerPt = arcPoint(at: u, radiusOffset: 3.8)
                var tick = Path()
                tick.move(to: innerPt)
                tick.addLine(to: outerPt)
                let inSpan = hasData && u >= (loFrac - 0.03) && u <= (hiFrac + 0.03)
                ctx.stroke(
                    tick,
                    with: .color(inSpan ? tickHighlight : tickColor),
                    style: StrokeStyle(lineWidth: inSpan ? 1.5 : 1.15, lineCap: .round)
                )
            }

            // 2. Luminous Glossy Connecting Arc Segment between Biological & Chronological Age
            let chronoPt = arcPoint(at: chronoFrac)
            let bioPt = arcPoint(at: bioFrac)

            if hasData {
                var spanPath = Path()
                let segs = 22
                for i in 0...segs {
                    let frac = loFrac + (hiFrac - loFrac) * (Double(i) / Double(segs))
                    let p = arcPoint(at: frac)
                    if i == 0 { spanPath.move(to: p) } else { spanPath.addLine(to: p) }
                }
                ctx.stroke(
                    spanPath,
                    with: .color(accentColor.opacity(dark ? 0.30 : 0.22)),
                    style: StrokeStyle(lineWidth: 7.5, lineCap: .round)
                )
                ctx.stroke(
                    spanPath,
                    with: .color(accentColor),
                    style: StrokeStyle(lineWidth: 3.2, lineCap: .round)
                )
            }

            // 3. Chronological Age Crisp Hollow Ring Marker
            let chronoR: CGFloat = 3.8
            let chronoRect = CGRect(x: chronoPt.x - chronoR, y: chronoPt.y - chronoR, width: chronoR * 2, height: chronoR * 2)
            ctx.fill(Path(ellipseIn: chronoRect), with: .color(dark ? Color(hex: 0x0B0E12) : Color(hex: 0xE9E6DF)))
            ctx.stroke(
                Path(ellipseIn: chronoRect),
                with: .color(dark ? Color.white.opacity(0.84) : Color(hex: 0x26231D, alpha: 0.72)),
                lineWidth: 1.8
            )

            // 4. Biological Age Glossy Glowing Solid Dot
            if hasData {
                let glowR: CGFloat = 7.2
                ctx.fill(
                    Path(ellipseIn: CGRect(x: bioPt.x - glowR, y: bioPt.y - glowR, width: glowR * 2, height: glowR * 2)),
                    with: .color(accentColor.opacity(dark ? 0.32 : 0.22))
                )
                let dotR: CGFloat = 4.2
                let dotRect = CGRect(x: bioPt.x - dotR, y: bioPt.y - dotR, width: dotR * 2, height: dotR * 2)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(accentColor))
                // Pinpoint glossy specular glint
                let glR: CGFloat = 1.25
                ctx.fill(
                    Path(ellipseIn: CGRect(x: bioPt.x - 1.5 - glR * 0.5, y: bioPt.y - 1.5 - glR * 0.5, width: glR, height: glR)),
                    with: .color(Color.white.opacity(0.72))
                )
            }

            // 5. Crisp Non-Overlapping Labels Underneath (`18,3` & `19,5`)
            let labelY = min(yBottom + 13.0, h - 5.5)
            let minGap: CGFloat = 29.0
            var bx = bioPt.x
            var cx = chronoPt.x
            if hasData && abs(bx - cx) < minGap {
                let mid = (bx + cx) * 0.5
                if bx <= cx {
                    bx = mid - minGap * 0.5
                    cx = mid + minGap * 0.5
                } else {
                    cx = mid - minGap * 0.5
                    bx = mid + minGap * 0.5
                }
            }
            bx = min(max(bx, 18), w - 18)
            cx = min(max(cx, 18), w - 18)

            let chronoLabel: Text = Text(String(format: "%.1f", locale: AppFormatters.esLocale, chronoAge))
                .font(Font.system(size: 9.8, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundColor(AiRedesignPalette.textSecondary)
            ctx.draw(chronoLabel, at: CGPoint(x: cx, y: labelY), anchor: .center)

            if hasData {
                let bioLabel: Text = Text(String(format: "%.1f", locale: AppFormatters.esLocale, bioAge))
                    .font(Font.system(size: 9.8, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundColor(accentColor)
                ctx.draw(bioLabel, at: CGPoint(x: bx, y: labelY), anchor: .center)
            }
        }
    }
}

// MARK: - Glossy Circular Progress Ring Icon Badge for Biology Pillars

private struct BioPillarRingBadge: View {
    let icon: String
    let tint: Color
    let progress: Double

    var body: some View {
        let dark = AiRedesignPalette.isDark
        let clamped = min(max(progress, 0.12), 0.95)
        ZStack {
            Circle()
                .fill(tint.opacity(dark ? 0.10 : 0.08))
            Circle()
                .stroke(dark ? Color.white.opacity(0.11) : Color(hex: 0x26231D, alpha: 0.11), lineWidth: 2.8)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    AngularGradient(
                        colors: [tint.opacity(0.70), tint, tint.opacity(0.95)],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 2.8, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: tint.opacity(dark ? 0.45 : 0.20), radius: 3)
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(tint)
        }
        .frame(width: 36, height: 36)
    }
}

// MARK: - Minimalist Glossy Sparkline with Terminal Dot (`Otros biomarcadores`)

private struct BioMiniSparkline: View {
    let values: [Double]
    let lineColor: Color

    var body: some View {
        let dark = AiRedesignPalette.isDark
        Canvas { ctx, sz in
            guard !values.isEmpty else { return }
            let slice = values.count >= 2 ? Array(values.suffix(10)) : [values[0], values[0]]
            let lo = slice.min() ?? 0
            let hi = slice.max() ?? lo
            let isFlat = abs(hi - lo) < 0.001
            let span = isFlat ? 1.0 : (hi - lo)
            let padRight: CGFloat = 5.0
            let plotW = max(sz.width - padRight, 4)
            let stepX = plotW / CGFloat(max(slice.count - 1, 1))

            var path = Path()
            var lastPt = CGPoint(x: plotW, y: sz.height * 0.5)
            for (i, v) in slice.enumerated() {
                let x = CGFloat(i) * stepX
                let norm: CGFloat = isFlat ? 0.5 : CGFloat((v - lo) / span)
                let y = sz.height * 0.84 - norm * (sz.height * 0.68)
                let pt = CGPoint(x: x, y: y)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                lastPt = pt
            }

            ctx.stroke(
                path,
                with: .color(lineColor.opacity(dark ? 0.92 : 0.88)),
                style: StrokeStyle(lineWidth: 1.85, lineCap: .round, lineJoin: .round)
            )

            // Terminal glowing dot
            let glowR: CGFloat = 4.6
            ctx.fill(
                Path(ellipseIn: CGRect(x: lastPt.x - glowR, y: lastPt.y - glowR, width: glowR * 2, height: glowR * 2)),
                with: .color(lineColor.opacity(dark ? 0.30 : 0.20))
            )
            let dotR: CGFloat = 2.6
            ctx.fill(
                Path(ellipseIn: CGRect(x: lastPt.x - dotR, y: lastPt.y - dotR, width: dotR * 2, height: dotR * 2)),
                with: .color(lineColor)
            )
        }
    }
}

// MARK: - Dual Horizontal Mini Gauge for Blood Pressure (`Presión arterial`)

private struct BioMiniBloodPressureGauge: View {
    let sys: Int
    let dia: Int
    let accentColor: Color

    var body: some View {
        let dark = AiRedesignPalette.isDark
        let sysFrac = min(max(Double(sys - 85) / 75.0, 0.12), 0.92)
        let diaFrac = min(max(Double(dia - 45) / 55.0, 0.12), 0.92)
        Canvas { ctx, sz in
            let w = max(sz.width, 1)
            let trackColor = dark ? Color.white.opacity(0.14) : Color(hex: 0x26231D, alpha: 0.14)
            let rows: [(y: CGFloat, frac: Double, tint: Color)] = [
                (sz.height * 0.28, sysFrac, DetailSemanticColors.sleepBlue),
                (sz.height * 0.72, diaFrac, accentColor)
            ]
            for row in rows {
                let trackRect = CGRect(x: 0, y: row.y - 1.5, width: w, height: 3.0)
                ctx.fill(Path(roundedRect: trackRect, cornerRadius: 1.5), with: .color(trackColor))
                let fillW = max(w * CGFloat(row.frac), 5)
                let fillRect = CGRect(x: 0, y: row.y - 1.5, width: fillW, height: 3.0)
                ctx.fill(Path(roundedRect: fillRect, cornerRadius: 1.5), with: .color(row.tint.opacity(0.85)))
                let dotR: CGFloat = 2.6
                let dotX = min(max(fillW, dotR), w - dotR)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: dotX - dotR, y: row.y - dotR, width: dotR * 2, height: dotR * 2)),
                    with: .color(row.tint)
                )
            }
        }
    }
}

// MARK: - Compact Pace of Aging Detail Sheet (Preserves Full Explanation on Tap)

private struct PaceOfAgingDetailSheet: View {
    let pace: PaceOfAgingSnapshot
    let onOpenMethodology: () -> Void
    let onClose: () -> Void

    private var accent: Color {
        if pace.multiplier <= 0.88 { return DetailSemanticColors.recoveryGreen }
        if pace.multiplier <= 1.12 { return DetailSemanticColors.sleepBlue }
        if pace.multiplier <= 1.45 { return DetailSemanticColors.strainWarm }
        return DetailSemanticColors.hrCoral
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AiSurfaceCard(cornerRadius: 22, ambientTint: accent) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                AiGlassIconBadge(systemName: "speedometer", tint: accent, size: 38, iconSize: 16)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("RITMO DE ENVEJECIMIENTO")
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .tracking(0.5)
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                    Text(pace.statusLabel)
                                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                }
                                Spacer()
                                Text(String(format: "%.2fx", locale: AppFormatters.esLocale, pace.multiplier))
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(accent)
                            }

                            Text(pace.explanation)
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineSpacing(3)

                            if let delta = pace.deltaVsPrior30d {
                                AiGlassInsetTile(cornerRadius: 14) {
                                    HStack {
                                        Text("Cambio frente a los 30 días previos")
                                            .font(ImprovingFont.caption(12.5))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                        Spacer()
                                        Text(String(format: "%+.1f años", locale: AppFormatters.esLocale, delta))
                                            .font(.system(size: 14, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(accent)
                                    }
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 10)
                                }
                            }
                        }
                        .padding(16)
                    }

                    Button(action: onOpenMethodology) {
                        AiSurfaceCard(cornerRadius: 16) {
                            HStack {
                                Image(systemName: "info.circle.fill")
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                Text("Ver metodología completa de Edad Biológica")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                            .padding(14)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Ritmo de envejecimiento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Listo", action: onClose)
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Menstrual Cycle Tracking & Luteal Phase Physiological Calibration Card (Apartado 1.8)

struct CycleTrackingBiologyCard: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    @State private var showCycleSheet: Bool = false

    var body: some View {
        let _ = colorScheme
        let snap = store.currentCyclePhaseSnapshot
        let isRelevant = store.userProfile.sex == .female || store.cycleTrackingSettings.isEnabled

        VStack(alignment: .leading, spacing: 10) {
            if let s = snap {
                AiSurfaceCard(cornerRadius: 22, ambientTint: DetailSemanticColors.hrCoral) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            AiGlassIconBadge(systemName: s.phase.icon, tint: DetailSemanticColors.hrCoral, size: 36, iconSize: 15)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("CICLO FISIOLÓGICO · DÍA \(s.dayOfCycle)/\(s.cycleLengthDays)")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                                Text("Fase \(s.phase.rawValue)")
                                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                            }
                            Spacer()
                            if s.isLutealCalibrationActive {
                                Text("Calibración +\(String(format: "%.2f", locale: AppFormatters.esLocale, s.expectedTempShiftC)) °C")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                            }
                            Button {
                                AppHaptics.selection()
                                showCycleSheet = true
                            } label: {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                        }

                        Text(s.trainingAdvice)
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text(s.nutritionAdvice)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    .padding(16)
                }
            } else if isRelevant {
                Button {
                    AppHaptics.selection()
                    showCycleSheet = true
                } label: {
                    AiSurfaceCard(cornerRadius: 20) {
                        HStack(spacing: 12) {
                            AiGlassIconBadge(systemName: "drop.circle.fill", tint: DetailSemanticColors.hrCoral, size: 40, iconSize: 17)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Activar seguimiento de ciclo menstrual")
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text("Adapta entrenamiento y evita falsas alertas de temperatura en fase lútea")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.textMuted)
                        }
                        .padding(14)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $showCycleSheet) {
            CycleTrackingSettingsSheet(store: store, onClose: { showCycleSheet = false })
        }
    }
}

private struct CycleTrackingSettingsSheet: View {
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var isEnabled: Bool = false
    @State private var lastStartDate: Date = Date()
    @State private var cycleLength: Int = 28
    @State private var periodDuration: Int = 5

    var body: some View {
        NavigationStack {
            Form {
                Section("Seguimiento de ciclo y calibración térmica") {
                    Toggle("Activar seguimiento de ciclo", isOn: $isEnabled)
                    DatePicker("Inicio del último periodo", selection: $lastStartDate, in: ...Date(), displayedComponents: .date)
                    Stepper("Duración media del ciclo: \(cycleLength) días", value: $cycleLength, in: 21...38)
                    Stepper("Duración de fase menstrual: \(periodDuration) días", value: $periodDuration, in: 3...8)
                }
                Section {
                    Text("Durante la fase lútea la temperatura de muñeca sube de forma natural (~+0,3 °C). Cuando está activo, el Monitor de Salud calibra tu banda térmica para no confundir la fase lútea con fiebre o sobreentrenamiento.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Ciclo Fisiológico")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancelar", action: onClose)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Guardar") {
                        let iso = store.isoFormatter.string(from: lastStartDate)
                        store.updateCycleTrackingSettings(
                            CycleTrackingSettings(
                                isEnabled: isEnabled,
                                lastPeriodStartIso: iso,
                                cycleLengthDays: cycleLength,
                                periodDurationDays: periodDuration
                            )
                        )
                        onClose()
                    }
                    .fontWeight(.bold)
                }
            }
            .onAppear {
                let cfg = store.cycleTrackingSettings
                isEnabled = cfg.isEnabled
                cycleLength = cfg.cycleLengthDays
                periodDuration = cfg.periodDurationDays
                if let dt = store.isoFormatter.date(from: cfg.lastPeriodStartIso) {
                    lastStartDate = dt
                }
            }
        }
        .presentationDetents([.medium])
    }
}
