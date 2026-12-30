import SwiftUI

struct BiologiaScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onSelectHealthMetric: (HealthMetricKind) -> Void
    let onOpenBodyMetric: (BodyCompositionMetricKind) -> Void
    let onOpenVo2Max: () -> Void
    var onOpenCardioMetric: ((CardioMetricRoute) -> Void)? = nil
    let onNavigate: (OverlayRoute) -> Void

    @State private var expandedCategoryId: String? = nil
    @State private var selectedLabImpactDetail: LabBiomarkerAgeImpact? = nil
    @State private var showBioInfoSheet: Bool = false
    @State private var showShareBioSheet: Bool = false
    @State private var showScaleSheet: Bool = false
    @State private var showLabScannerSheet: Bool = false
    @State private var showOrthostaticSheet: Bool = false
    @State private var showVagalSheet: Bool = false
    @State private var showLegalMedicalSheet: Bool = false
    @State private var pendingDeleteLabReport: LabReportRecord? = nil

    var body: some View {
        let _ = colorScheme
        let norms = store.personalizedNorms
        let recent30 = store.trailingCalendarSummaries(days: 30)
        let bioSnap = store.biologicalAgeSnapshot()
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
        let sampledDays = recent30.filter { $0.summary != nil }.count

        let hrvSeries = recent30.map { $0.summary?.hrvMs }
        let rhrSeries = recent30.map { $0.summary?.restingHrBpm }
        let weightSeries = recent30.map { $0.summary?.bodyWeightKg }
        let fatSeries = recent30.map { $0.summary?.bodyFatPct }
        let leanSeries = recent30.map { $0.summary?.leanMassKg }
        let vo2Series = recent30.map { $0.summary?.vo2MaxMlKgMin }
        let latestBiomarkers = store.latestBiomarkersByName

        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 1. Clean Glossy Header (`Edad biológica` + date subtitle + right `...` glass button)
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Edad biológica")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("A fecha \(store.fullDateLabel)")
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

                // 2. Hero Biological Age Glossy Card (Horizontal Scale + Chronological & Window Pills)
                biologicalAgeHeroCard(
                    bioAge: bioAge,
                    chronoAge: chronologicalAge,
                    diffYears: bioDelta,
                    sampledDays: sampledDays,
                    hasData: hasBioBase
                )

                // 3. Pace of Aging Glossy Card (Ritmo de envejecimiento)
                if let pace = store.paceOfAgingSnapshot() {
                    paceOfAgingCard(pace)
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

                // 4. 2x2 Glossy Quick Actions Grid (Báscula · Analítica IA · Test Ortostático · Resonancia Vagal)
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        quickBiologyTile(
                            icon: "scalemass.fill",
                            tint: DetailSemanticColors.sleepBlue,
                            title: "Báscula y tensión",
                            subtitle: nil,
                            subtitleTint: AiRedesignPalette.textSecondary
                        ) {
                            AppHaptics.selection()
                            showScaleSheet = true
                        }

                        quickBiologyTile(
                            icon: "doc.text.viewfinder",
                            tint: DetailSemanticColors.recoveryGreen,
                            title: store.isAIEnabled ? "Analítica IA" : "Analítica",
                            subtitle: nil,
                            subtitleTint: AiRedesignPalette.textSecondary
                        ) {
                            AppHaptics.selection()
                            showLabScannerSheet = true
                        }
                    }

                    HStack(spacing: 10) {
                        let orthoVerdict = store.orthostaticTestHistory.first?.verdict
                        let orthoTint: Color = {
                            guard let v = orthoVerdict else { return AiRedesignPalette.textSecondary }
                            switch v {
                            case .optimal: return DetailSemanticColors.recoveryGreen
                            case .moderateFatigue: return DetailSemanticColors.strainWarm
                            case .sympatheticOverload, .parasympatheticFatigue: return DetailSemanticColors.hrCoral
                            }
                        }()
                        quickBiologyTile(
                            icon: "figure.stand",
                            tint: DetailSemanticColors.sleepBlue,
                            title: "Test Ortostático",
                            subtitle: orthoVerdict?.rawValue ?? "SNC + Onda 437 Hz",
                            subtitleTint: orthoTint
                        ) {
                            AppHaptics.lightImpact()
                            showOrthostaticSheet = true
                        }

                        quickBiologyTile(
                            icon: "wind",
                            tint: DetailSemanticColors.recoveryGreen,
                            title: "Resonancia Vagal",
                            subtitle: store.personalVagalResonanceRpm.map { String(format: "%.1f rpm calibrado", locale: Locale(identifier: "es_ES"), $0) } ?? "Biofeedback 437 Hz",
                            subtitleTint: store.personalVagalResonanceRpm != nil ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textSecondary
                        ) {
                            AppHaptics.lightImpact()
                            showVagalSheet = true
                        }
                    }
                }

                // 5. Unified `Biomarcadores de edad` Glossy Accordion Card
                ageBiomarkersUnifiedCard(
                    bioEval: bioEval,
                    norms: norms,
                    hasBioBase: hasBioBase,
                    bioDelta: bioDelta,
                    meanSleep: meanSleep,
                    meanSteps: meanSteps,
                    meanRhr: meanRhr,
                    meanHrv: meanHrv,
                    vo2Val: vo2Val,
                    latestBiomarkers: latestBiomarkers
                )

                // 6. Unified `Otros biomarcadores` Glossy Card (with inline sparklines)
                otherBiomarkersUnifiedCard(
                    hasBioBase: hasBioBase,
                    meanHrv: meanHrv,
                    meanRhr: meanRhr,
                    vo2Val: vo2Val,
                    weightSeries: weightSeries,
                    hrvSeries: hrvSeries,
                    rhrSeries: rhrSeries,
                    fatSeries: fatSeries,
                    leanSeries: leanSeries,
                    vo2Series: vo2Series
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
        .sheet(isPresented: $showShareBioSheet) {
            ShareSummaryCardSheet(store: store, kind: .biologicalAge, onClose: { showShareBioSheet = false })
        }
        .sheet(isPresented: $showScaleSheet) {
            ManualScaleLoggerSheet(store: store, onClose: { showScaleSheet = false })
        }
        .sheet(isPresented: $showLabScannerSheet) {
            LabReportScannerSheet(store: store, onClose: { showLabScannerSheet = false })
        }
        .sheet(isPresented: $showOrthostaticSheet) {
            OrthostaticTestSheet(store: store, bio: store.liveBiofeedback, telemetry: store.liveBleTelemetry)
        }
        .sheet(isPresented: $showVagalSheet) {
            VagalResonanceBiofeedbackSheet(store: store, bio: store.liveBiofeedback, telemetry: store.liveBleTelemetry)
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

    // MARK: - 1. Hero Biological Age Card (Horizontal Glossy Scale)

    private func biologicalAgeHeroCard(
        bioAge: Double,
        chronoAge: Double,
        diffYears: Double,
        sampledDays: Int,
        hasData: Bool
    ) -> some View {
        let accent = hasData ? impactColor(diffYears) : AiRedesignPalette.textMuted
        let pillPalette: (bg: Color, fg: Color) = hasData
            ? impactPillColors(diffYears)
            : (bg: AiRedesignPalette.neutralPillBg, fg: AiRedesignPalette.textSecondary)
        let badgeLabel: String = {
            guard hasData else { return "Calibrando" }
            if diffYears <= -0.05 {
                return String(format: "%.1f años menos", locale: Locale(identifier: "es_ES"), abs(diffYears))
            }
            if diffYears >= 0.05 {
                return String(format: "%.1f años más", locale: Locale(identifier: "es_ES"), abs(diffYears))
            }
            return "En tu edad"
        }()

        // Clean 5-year snapped scale bounds centered around biological & chronological age
        let minAgeBound = max(10.0, floor((min(bioAge, chronoAge) - 2.5) / 5.0) * 5.0)
        let maxAgeBound = max(minAgeBound + 10.0, ceil((max(bioAge, chronoAge) + 3.5) / 5.0) * 5.0)
        let span = max(maxAgeBound - minAgeBound, 10.0)
        let bioFrac = min(max((bioAge - minAgeBound) / span, 0.06), 0.94)
        let chronoFrac = min(max((chronoAge - minAgeBound) / span, 0.06), 0.94)

        return AiSurfaceCard(cornerRadius: 24, ambientTint: hasData ? accent : nil) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(hasData ? String(format: "%.1f", locale: Locale(identifier: "es_ES"), bioAge) : "--")
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(hasData ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                        Text("años")
                            .font(.system(size: 15.5, weight: .medium, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer(minLength: 4)
                    Button {
                        AppHaptics.selection()
                        showBioInfoSheet = true
                    } label: {
                        Text(badgeLabel)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(pillPalette.fg)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(pillPalette.bg))
                            .overlay(Capsule().strokeBorder(pillPalette.fg.opacity(0.24), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                }

                // Embedded Horizontal Glossy Timeline Gauge
                AiGlassInsetTile(cornerRadius: 16) {
                    VStack(spacing: 4) {
                        GeometryReader { geo in
                            let w = max(geo.size.width, 1)
                            let bioX = w * CGFloat(bioFrac)
                            let chronoX = w * CGFloat(chronoFrac)
                            let segLo = min(bioX, chronoX)
                            let segW = max(abs(chronoX - bioX), 4)

                            ZStack(alignment: .leading) {
                                // Bio age callout label above marker
                                if hasData {
                                    Text(String(format: "%.1f", locale: Locale(identifier: "es_ES"), bioAge))
                                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(accent)
                                        .position(x: min(max(bioX, 18), w - 18), y: 9)
                                }

                                // Base recessed track
                                Capsule(style: .continuous)
                                    .fill(AiRedesignPalette.trackFill)
                                    .frame(height: 5)
                                    .position(x: w * 0.5, y: 26)

                                // Luminous connecting delta span
                                if hasData {
                                    Capsule(style: .continuous)
                                        .fill(accent)
                                        .frame(width: segW, height: 5.5)
                                        .shadow(color: accent.opacity(AiRedesignPalette.isDark ? 0.55 : 0.25), radius: 5, y: 0)
                                        .position(x: segLo + segW * 0.5, y: 26)
                                }

                                // Chronological age reference dot
                                Circle()
                                    .fill(AiRedesignPalette.textMuted)
                                    .frame(width: 9, height: 9)
                                    .overlay(Circle().strokeBorder(AiRedesignPalette.card, lineWidth: 1.5))
                                    .position(x: chronoX, y: 26)

                                // Biological age 3D glossy thumb
                                if hasData {
                                    AiLiquidThumb(tint: accent, size: 15)
                                        .position(x: bioX, y: 26)
                                }

                                // Bottom scale ticks (min, chrono, max)
                                Text("\(Int(minAgeBound))")
                                    .font(ImprovingFont.caption(10.5))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textMuted)
                                    .position(x: 10, y: 42)

                                Text(String(format: "%.1f", locale: Locale(identifier: "es_ES"), chronoAge))
                                    .font(ImprovingFont.caption(10.5))
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .position(x: min(max(chronoX, 24), w - 24), y: 42)

                                Text("\(Int(maxAgeBound))")
                                    .font(ImprovingFont.caption(10.5))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textMuted)
                                    .position(x: w - 10, y: 42)
                            }
                        }
                        .frame(height: 50)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                // Bottom 2-Column Metadata Glass Pills
                HStack(spacing: 10) {
                    AiGlassInsetTile(cornerRadius: 14) {
                        HStack {
                            Text("Edad cronológica")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Spacer(minLength: 4)
                            Text(String(format: "%.1f", locale: Locale(identifier: "es_ES"), chronoAge))
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 11)
                    }

                    AiGlassInsetTile(cornerRadius: 14) {
                        HStack {
                            Text("Ventana")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Spacer(minLength: 4)
                            Text(sampledDays >= 30 || sampledDays == 0 ? "30 días" : "\(sampledDays) días")
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 11)
                    }
                }
            }
            .padding(16)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Edad biológica")
        .accessibilityValue(hasData ? String(format: "%.1f años", locale: Locale(identifier: "es_ES"), bioAge) : "Sin datos suficientes")
    }

    // MARK: - 2. Pace of Aging Glossy Card

    private func paceOfAgingCard(_ pace: PaceOfAgingSnapshot) -> some View {
        let accent: Color = {
            if pace.multiplier <= 0.88 { return DetailSemanticColors.recoveryGreen }
            if pace.multiplier <= 1.12 { return DetailSemanticColors.sleepBlue }
            return DetailSemanticColors.hrCoral
        }()
        let clampedFrac = min(max((pace.multiplier - 0.3) / 2.2, 0.04), 0.96)
        let dark = AiRedesignPalette.isDark

        return AiSurfaceCard(cornerRadius: 22, ambientTint: accent) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 11) {
                    AiGlassIconBadge(systemName: "speedometer", tint: accent, size: 38, iconSize: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("RITMO DE ENVEJECIMIENTO")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .tracking(0.5)
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text(pace.statusLabel)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 4)
                    Text(String(format: "%.2fx", locale: AppFormatters.esLocale, pace.multiplier))
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(accent)
                }

                GeometryReader { geo in
                    let w = max(geo.size.width, 1)
                    let oneXPos = w * CGFloat((1.0 - 0.3) / 2.2)
                    let curPos = w * CGFloat(clampedFrac)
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
                                .opacity(dark ? 0.72 : 0.78)
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(dark ? 0.34 : 0.44), Color.clear],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(height: 3.0)
                                .padding(.horizontal, 1.5)
                                .padding(.top, 0.5)
                        }
                        .frame(height: 8.5)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(dark ? 0.14 : 0.45), lineWidth: 0.6)
                        )

                        Rectangle()
                            .fill(AiRedesignPalette.textPrimary.opacity(0.32))
                            .frame(width: 1.5, height: 13)
                            .offset(x: oneXPos)

                        AiLiquidThumb(tint: accent, size: 17)
                            .offset(x: max(0, min(curPos - 8.5, w - 17)))
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 18)

                HStack {
                    Text("0,3x (Lento)")
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(DetailSemanticColors.recoveryGreen)
                    Spacer()
                    Text("1,0x (Normal)")
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(AiRedesignPalette.textMuted)
                    Spacer()
                    Text("2,5x (Rápido)")
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(DetailSemanticColors.hrCoral)
                }

                AiGlassInsetTile(cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(pace.explanation)
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)

                        if let delta = pace.deltaVsPrior30d {
                            let signText = delta <= -0.05 ? "Mejora" : (delta >= 0.05 ? "Aceleración" : "Estable")
                            Text("\(signText) vs. 30 días previos: \(String(format: "%+.1f", locale: Locale(identifier: "es_ES"), delta)) años biológicos")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(accent)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 11)
                }
            }
            .padding(16)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - 3. Quick Biology Action Tile (2x2 Grid)

    private func quickBiologyTile(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String?,
        subtitleTint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            AiSurfaceCard(cornerRadius: 18) {
                HStack(spacing: 10) {
                    AiGlassIconBadge(systemName: icon, tint: tint, size: 32, iconSize: 13.5)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(title)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundColor(subtitleTint)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, subtitle == nil ? 11 : 10)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Unified `Biomarcadores de edad` Card

    @ViewBuilder
    private func ageBiomarkersUnifiedCard(
        bioEval: BiologicalAgeEvaluation,
        norms: PersonalizedPhysiologyNorms,
        hasBioBase: Bool,
        bioDelta: Double,
        meanSleep: Double?,
        meanSteps: Int?,
        meanRhr: Double?,
        meanHrv: Double?,
        vo2Val: Double?,
        latestBiomarkers: [LabBiomarkerItem]
    ) -> some View {
        let netColors = impactPillColors(bioDelta)
        let consPct = store.sleepConsistencyPct

        AiSurfaceCard(cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    Text("Biomarcadores de edad")
                        .font(.system(size: 17.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    if hasBioBase {
                        Text(impactPillText(bioDelta))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(netColors.fg)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(Capsule().fill(netColors.bg))
                            .overlay(Capsule().strokeBorder(netColors.fg.opacity(0.22), lineWidth: 0.7))
                    }
                }
                .padding(.bottom, 2)

                // 1. Sueño
                if meanSleep != nil || consPct != nil {
                    let combinedSleepDelta = (meanSleep != nil ? bioEval.sleepDelta : 0) + (consPct != nil ? bioEval.sleepConsistencyDelta : 0)
                    let sleepSub: String = {
                        if let avgS = meanSleep {
                            let hrs = Int(avgS)
                            let mins = Int(((avgS - Double(hrs)) * 60).rounded())
                            if let c = consPct {
                                return "\(hrs) h \(String(format: "%02d", mins)) min · Consistencia \(c) %"
                            }
                            return "\(hrs) h \(String(format: "%02d", mins)) min promedio"
                        }
                        return "\(consPct ?? 0) % regularidad horaria"
                    }()
                    bioCategoryRow(
                        id: "sleep",
                        icon: "moon.fill",
                        tint: impactColor(combinedSleepDelta),
                        title: "Sueño",
                        subtitle: sleepSub,
                        deltaYears: combinedSleepDelta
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
                            if meanSleep != nil { Divider().background(AiRedesignPalette.divider) }
                            BioDotRangeSlider(
                                title: "Consistencia circadiana del sueño",
                                valueLabel: "\(c) %",
                                minLabel: "30 %",
                                maxLabel: "100 %",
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

                // 2. Actividad
                if meanSteps != nil || bioEval.hasWeeklyZones || bioEval.hasWeeklyStrength {
                    let zp = store.longevityZoneProgress
                    let combinedActivityDelta = (meanSteps != nil ? bioEval.activityDelta : 0)
                        + (bioEval.hasWeeklyZones ? bioEval.weeklyZonesDelta : 0)
                        + (bioEval.hasWeeklyStrength ? bioEval.weeklyStrengthDelta : 0)
                    let activitySub: String = {
                        var parts: [String] = []
                        if let avgSt = meanSteps { parts.append("\(avgSt) pasos/d") }
                        if bioEval.hasWeeklyZones { parts.append("Z1–5: \(zp.weeklyZone1To3Minutes + zp.weeklyZone4To5Minutes) min") }
                        if bioEval.hasWeeklyStrength { parts.append("Fuerza: \(zp.weeklyStrengthMinutes)m") }
                        return parts.joined(separator: " · ")
                    }()
                    bioCategoryRow(
                        id: "activity",
                        icon: "figure.run",
                        tint: combinedActivityDelta >= 0.05 ? DetailSemanticColors.strainWarm : impactColor(combinedActivityDelta),
                        title: "Actividad",
                        subtitle: activitySub,
                        deltaYears: combinedActivityDelta
                    ) {
                        if let avgSt = meanSteps {
                            BioDotRangeSlider(
                                title: "Número de pasos medio (30 d)",
                                valueLabel: String(format: "%.1fk", Double(avgSt) / 1000.0),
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
                                title: "Zonas cardíacas semanales (Z1–3: \(zp.weeklyZone1To3Minutes)m · Z4–5: \(zp.weeklyZone4To5Minutes)m)",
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
                                title: "Fuerza muscular semanal (\(zp.weeklyStrengthSessions) sesiones / 7 d)",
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

                // 3. Fitness cardiovascular
                if meanRhr != nil || vo2Val != nil {
                    bioCategoryRow(
                        id: "fitness",
                        icon: "heart",
                        tint: impactColor(bioEval.fitnessDelta),
                        title: "Fitness cardiovascular",
                        subtitle: meanRhr.map { String(format: "FCR media %.1f ppm", locale: Locale(identifier: "es_ES"), $0) } ?? "VO₂ máx. registrado",
                        deltaYears: bioEval.fitnessDelta
                    ) {
                        if let v = vo2Val {
                            BioDotRangeSlider(
                                title: "VO₂ máx.",
                                valueLabel: String(format: "%.1f", locale: Locale(identifier: "es_ES"), v),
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
                                valueLabel: String(format: "%.1f ppm", locale: Locale(identifier: "es_ES"), r),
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

                // 4. Sistema autónomo (VFC)
                if let avgH = meanHrv, avgH > 2.0 {
                    let hrvMin = min(20.0, floor(max(min(avgH, norms.hrvLowMs) - 5.0, 5.0) / 5.0) * 5.0)
                    let hrvMax = max(130.0, ceil((max(avgH, norms.hrvHighMs) + 15.0) / 10.0) * 10.0)
                    let hrvSpan = max(hrvMax - hrvMin, 20.0)
                    bioCategoryRow(
                        id: "autonomic",
                        icon: "waveform.path.ecg",
                        tint: bioEval.autonomicDelta >= 0.05 ? DetailSemanticColors.strainWarm : impactColor(bioEval.autonomicDelta),
                        title: "Sistema autónomo",
                        subtitle: String(format: "%.1f ms promedio (30 d)", locale: Locale(identifier: "es_ES"), avgH),
                        deltaYears: bioEval.autonomicDelta
                    ) {
                        BioDotRangeSlider(
                            title: "VFC media (30 d)",
                            valueLabel: String(format: "%.1f ms", locale: Locale(identifier: "es_ES"), avgH),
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

                // 5. Composición corporal
                if bioEval.hasBody {
                    let wNow = store.latestBodyWeightKg ?? store.userProfile.weightKg
                    let hm = max(store.userProfile.heightCm / 100.0, 1.2)
                    let bmiNow = wNow / (hm * hm)
                    let bfOpt = store.latestBodyFatPct
                    bioCategoryRow(
                        id: "body",
                        icon: "figure.stand",
                        tint: DetailSemanticColors.sleepBlue,
                        title: "Composición corporal",
                        subtitle: bfOpt.map { String(format: "Grasa %.1f %% · IMC %.1f", locale: Locale(identifier: "es_ES"), $0, bmiNow) }
                            ?? String(format: "IMC %.1f · %.1f kg", locale: Locale(identifier: "es_ES"), bmiNow, wNow),
                        deltaYears: bioEval.bodyDelta
                    ) {
                        if let bf = bfOpt {
                            BioDotRangeSlider(
                                title: "Grasa corporal",
                                valueLabel: String(format: "%.1f %%", locale: Locale(identifier: "es_ES"), bf),
                                minLabel: "6 %",
                                maxLabel: "38 %",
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
                                valueLabel: String(format: "%.1f", locale: Locale(identifier: "es_ES"), bmiNow),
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

                // 6. Analíticas de sangre
                if latestBiomarkers.isEmpty {
                    Button {
                        AppHaptics.selection()
                        showLabScannerSheet = true
                    } label: {
                        AiGlassInsetTile(cornerRadius: 16) {
                            HStack(spacing: 12) {
                                AiGlassIconBadge(systemName: "cross.case.fill", tint: DetailSemanticColors.recoveryGreen, size: 36, iconSize: 15)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Analíticas de sangre")
                                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("Opcional · Sube PDF o foto para afinar biomarcadores")
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 4)
                                Text("+ Subir")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 12)
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    let latestRep = store.labReports.first
                    let yearSuffix: String = {
                        guard let iso = latestRep?.dateIso, iso.count >= 4 else { return "" }
                        return " · \(iso.prefix(4))"
                    }()
                    bioCategoryRow(
                        id: "labs",
                        icon: "cross.case.fill",
                        tint: impactColor(bioEval.bloodLabsDelta),
                        title: "Analíticas de sangre",
                        subtitle: "\(latestBiomarkers.count) biomarcadores\(yearSuffix)",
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
            }
            .padding(16)
        }
    }

    private func bioCategoryRow<Content: View>(
        id: String,
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        deltaYears: Double,
        @ViewBuilder details: @escaping () -> Content
    ) -> some View {
        let isExpanded = expandedCategoryId == id
        let pill = impactPillColors(deltaYears)

        return AiGlassInsetTile(cornerRadius: 16, borderAccent: isExpanded ? tint : nil) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        expandedCategoryId = isExpanded ? nil : id
                    }
                } label: {
                    HStack(spacing: 11) {
                        AiGlassIconBadge(systemName: icon, tint: tint, size: 36, iconSize: 15)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(title)
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                            Text(subtitle)
                                .font(ImprovingFont.caption(12))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.86)
                        }

                        Spacer(minLength: 6)

                        Text(impactPillText(deltaYears))
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(pill.fg)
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
            .padding(.vertical, 12)
        }
    }

    // MARK: - 5. Unified `Otros biomarcadores` Glossy Card

    @ViewBuilder
    private func otherBiomarkersUnifiedCard(
        hasBioBase: Bool,
        meanHrv: Double?,
        meanRhr: Double?,
        vo2Val: Double?,
        weightSeries: [Double?],
        hrvSeries: [Double?],
        rhrSeries: [Double?],
        fatSeries: [Double?],
        leanSeries: [Double?],
        vo2Series: [Double?]
    ) -> some View {
        AiSurfaceCard(cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Otros biomarcadores")
                    .font(.system(size: 17.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(.bottom, 2)

                if let w = store.latestBodyWeightKg {
                    otherBioRow(
                        title: "Peso",
                        statusText: "Registrado",
                        statusColor: DetailSemanticColors.sleepBlue,
                        value: String(format: "%.1f kg", locale: Locale(identifier: "es_ES"), w),
                        lineColor: DetailSemanticColors.sleepBlue,
                        points: weightSeries,
                        showSparkline: false
                    ) { onOpenBodyMetric(.weight) }
                }

                if store.dataAvailability.hasHrvData || meanHrv != nil {
                    let val = store.dataAvailability.hasHrvData ? store.hrvMs : (meanHrv ?? 0)
                    otherBioRow(
                        title: "VFC histórico",
                        statusText: "Real",
                        statusColor: DetailSemanticColors.recoveryGreen,
                        value: String(format: "%.1f ms", locale: Locale(identifier: "es_ES"), val),
                        lineColor: DetailSemanticColors.recoveryGreen,
                        points: hrvSeries,
                        showSparkline: true
                    ) { onSelectHealthMetric(.hrv) }
                }

                if store.dataAvailability.hasRestingHrData || meanRhr != nil {
                    let val = store.dataAvailability.hasRestingHrData ? store.restingHrBpm : (meanRhr ?? 0)
                    otherBioRow(
                        title: "Históricos FCR",
                        statusText: "Real",
                        statusColor: DetailSemanticColors.sleepBlue,
                        value: String(format: "%.1f ppm", locale: Locale(identifier: "es_ES"), val),
                        lineColor: DetailSemanticColors.sleepBlue,
                        points: rhrSeries,
                        showSparkline: true
                    ) { onSelectHealthMetric(.restingHeartRate) }
                }

                if let fat = store.latestBodyFatPct {
                    otherBioRow(
                        title: "Grasa corporal",
                        statusText: "Registrado",
                        statusColor: DetailSemanticColors.strainWarm,
                        value: String(format: "%.1f %%", locale: Locale(identifier: "es_ES"), fat),
                        lineColor: DetailSemanticColors.strainWarm,
                        points: fatSeries,
                        showSparkline: false
                    ) { onOpenBodyMetric(.bodyFat) }
                }

                if let lean = store.latestLeanMassKg {
                    otherBioRow(
                        title: "Masa magra",
                        statusText: "Registrado",
                        statusColor: DetailSemanticColors.recoveryGreen,
                        value: String(format: "%.1f kg", locale: Locale(identifier: "es_ES"), lean),
                        lineColor: DetailSemanticColors.recoveryGreen,
                        points: leanSeries,
                        showSparkline: false
                    ) { onOpenBodyMetric(.leanMass) }
                }

                if let v = vo2Val {
                    otherBioRow(
                        title: "VO2 máx.",
                        statusText: "Registrado",
                        statusColor: DetailSemanticColors.strainWarm,
                        value: String(format: "%.1f", locale: Locale(identifier: "es_ES"), v),
                        lineColor: DetailSemanticColors.strainWarm,
                        points: vo2Series,
                        showSparkline: false
                    ) { onOpenVo2Max() }
                }

                if let bp = store.latestBloodPressure {
                    let bpColor: Color = (bp.sys < 125 && bp.dia < 82)
                        ? DetailSemanticColors.recoveryGreen
                        : ((bp.sys < 135 && bp.dia < 88) ? DetailSemanticColors.strainWarm : DetailSemanticColors.hrCoral)
                    let bpLabel: String = (bp.sys < 125 && bp.dia < 82)
                        ? "Óptima"
                        : ((bp.sys < 135 && bp.dia < 88) ? "Normal-alta" : "Elevada")
                    otherBioRow(
                        title: "Presión arterial",
                        statusText: bpLabel,
                        statusColor: bpColor,
                        value: "\(bp.sys)/\(bp.dia) mmHg",
                        lineColor: bpColor,
                        points: [],
                        showSparkline: false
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

    private func otherBioRow(
        title: String,
        statusText: String,
        statusColor: Color,
        value: String,
        lineColor: Color,
        points: [Double?],
        showSparkline: Bool,
        onClick: @escaping () -> Void
    ) -> some View {
        let validPts = points.compactMap { $0 }
        return Button {
            AppHaptics.selection()
            onClick()
        } label: {
            AiGlassInsetTile(cornerRadius: 16) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3.5) {
                        Text(title)
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        HStack(spacing: 5) {
                            Text(statusText)
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .foregroundColor(statusColor)
                            Text("·")
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Text(value)
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    Spacer(minLength: 6)
                    if showSparkline && validPts.count >= 2 {
                        BioMiniSparkline(values: validPts, lineColor: lineColor)
                            .frame(width: 66, height: 26)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12.5)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Formatting & Semantic Color Helpers

    private func impactColor(_ deltaYears: Double) -> Color {
        if deltaYears <= -0.05 { return DetailSemanticColors.recoveryGreen }
        if deltaYears >= 0.05 { return DetailSemanticColors.hrCoral }
        return AiRedesignPalette.textSecondary
    }

    private func impactPillColors(_ deltaYears: Double) -> (bg: Color, fg: Color) {
        if deltaYears <= -0.05 {
            return (AiRedesignPalette.emeraldPillBg, AiRedesignPalette.emeraldPillFg)
        }
        if deltaYears >= 0.05 {
            return (AiRedesignPalette.coralPillBg, AiRedesignPalette.coralPillFg)
        }
        return (AiRedesignPalette.neutralPillBg, AiRedesignPalette.textSecondary)
    }

    private func impactPillText(_ deltaYears: Double) -> String {
        if abs(deltaYears) < 0.05 { return "0,0 años" }
        return String(format: "%+.1f años", locale: Locale(identifier: "es_ES"), deltaYears)
    }

    private func sliderDeltaNumber(_ deltaYears: Double) -> String {
        if abs(deltaYears) < 0.05 { return "0,0" }
        return String(format: "%+.1f", locale: Locale(identifier: "es_ES"), deltaYears)
    }

    private func impactDescription(_ deltaYears: Double) -> String {
        if deltaYears <= -0.05 {
            return String(format: "resta %.1f años", locale: Locale(identifier: "es_ES"), abs(deltaYears))
        }
        if deltaYears >= 0.05 {
            return String(format: "suma %.1f años", locale: Locale(identifier: "es_ES"), deltaYears)
        }
        return "efecto neutro (0,0 años)"
    }
}

/// Crisp minimalist sparkline for `Otros biomarcadores` rows (`VFC histórico`, `Históricos FCR`).
private struct BioMiniSparkline: View {
    let values: [Double]
    let lineColor: Color

    var body: some View {
        Canvas { ctx, sz in
            guard values.count >= 2 else { return }
            let slice = Array(values.suffix(10))
            let lo = slice.min() ?? 0
            let hi = max(slice.max() ?? 1, lo + 0.5)
            let span = hi - lo
            let stepX = sz.width / CGFloat(max(slice.count - 1, 1))
            var path = Path()
            for (i, v) in slice.enumerated() {
                let x = CGFloat(i) * stepX
                let norm = CGFloat((v - lo) / span)
                let y = sz.height * 0.86 - norm * (sz.height * 0.72)
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            ctx.stroke(
                path,
                with: .color(lineColor),
                style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
            )
        }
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
                                Text("Calibración +\(String(format: "%.2f", locale: Locale(identifier: "es_ES"), s.expectedTempShiftC)) °C")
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
