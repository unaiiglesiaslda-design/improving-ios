import SwiftUI
import UIKit

// MARK: - N5 + Apartado 1.6. Evaluación Semanal (7d), Mensual MPA (30d) y Trimestral (90d) + Exportación PDF Clínico y CSV (v1.19.0 Light & OLED Dark Redesign)

struct WeeklyReviewScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onBack: () -> Void
    let onAskCoach: () -> Void

    @State private var showShareSheet: Bool = false
    @State private var selectedPeriod: PerformanceAssessmentPeriod = .weekly7d

    private func formatHM(_ mins: Int) -> String {
        "\(mins / 60)h \(String(format: "%02d", mins % 60))m"
    }

    private func computePeriodSummary(days: Int, window: [(iso: String, summary: RealBiometricDaySummary?)]) -> (
        avgRec: Int?, recDelta: Int?,
        avgHrv: Double?, hrvDelta: Double?,
        avgSleepMin: Int?, sleepDelta: Int?,
        avgStrain: Int?, strainDelta: Int?,
        daysWithData: Int
    ) {
        let prev = Array(window.prefix(days))
        let cur = Array(window.suffix(days))

        func avgInt(_ vals: [Int]) -> Int? { vals.isEmpty ? nil : Int((Double(vals.reduce(0, +)) / Double(vals.count)).rounded()) }
        func avgDbl(_ vals: [Double]) -> Double? { vals.isEmpty ? nil : (vals.reduce(0, +) / Double(vals.count)) }

        let cRec = avgInt(cur.compactMap { store.validRecoveryPct(for: $0.summary) })
        let pRec = avgInt(prev.compactMap { store.validRecoveryPct(for: $0.summary) })
        let cHrv = avgDbl(cur.compactMap { $0.summary?.hrvMs })
        let pHrv = avgDbl(prev.compactMap { $0.summary?.hrvMs })
        let cSlp = avgInt(cur.compactMap { $0.summary?.hasRecordedSleep == true ? $0.summary?.asleepMinutes : nil })
        let pSlp = avgInt(prev.compactMap { $0.summary?.hasRecordedSleep == true ? $0.summary?.asleepMinutes : nil })
        let cStr = avgInt(cur.compactMap { $0.summary?.strainPct })
        let pStr = avgInt(prev.compactMap { $0.summary?.strainPct })
        let validDays = cur.filter { store.validRecoveryPct(for: $0.summary) != nil || ($0.summary?.hasRecordedSleep == true && $0.summary?.asleepMinutes != nil) || $0.summary?.strainPct != nil }.count

        return (
            cRec, (cRec != nil && pRec != nil) ? (cRec! - pRec!) : nil,
            cHrv, (cHrv != nil && pHrv != nil) ? (cHrv! - pHrv!) : nil,
            cSlp, (cSlp != nil && pSlp != nil) ? (cSlp! - pSlp!) : nil,
            cStr, (cStr != nil && pStr != nil) ? (cStr! - pStr!) : nil,
            validDays
        )
    }

    private func computePeriodTopHabits(
        span: Int,
        report: WeeklyReviewReport,
        curWindow: [(iso: String, summary: RealBiometricDaySummary?)]
    ) -> [(title: String, emoji: String, count: Int)] {
        if span == 7 {
            return report.topHabits.map { ($0.title, $0.emoji, $0.count) }
        }
        var counts: [String: Int] = [:]
        for item in curWindow {
            let map = store.journalCheckinsByDate[item.iso] ?? [:]
            for (hid, st) in map where st == .yes {
                counts[hid, default: 0] += 1
            }
        }
        return counts
            .sorted { $0.value > $1.value }
            .prefix(5)
            .compactMap { hid, cnt in
                guard cnt > 0, let cat = JournalCatalog.byId[hid] else { return nil }
                return (cat.title, cat.emoji, cnt)
            }
    }

    var body: some View {
        let _ = colorScheme
        let report = store.computeWeeklyReview()
        let aiInsight = store.weeklyAiInsightsCache[report.weekKey]
        let span = selectedPeriod.rawValue
        let doubleWindow = store.trailingCalendarSummaries(days: span * 2)
        let periodStats = computePeriodSummary(days: span, window: doubleWindow)
        let curWindow = Array(doubleWindow.suffix(span))
        let prevWindow = Array(doubleWindow.prefix(span))
        let recSeries: [Double?] = curWindow.map { store.validRecoveryPct(for: $0.summary).map { Double($0) } }
        let sleepSeries: [Double?] = curWindow.map { $0.summary?.hasRecordedSleep == true ? $0.summary?.asleepMinutes.map { Double($0) / 60.0 } : nil }
        let strainSeries: [Double?] = curWindow.map { $0.summary?.strainPct.map { Double($0) } }
        let zoneProg = store.longevityZoneProgress

        let curWorkouts = curWindow.flatMap { $0.summary?.workouts ?? [] }
        let prevWorkoutsCount = prevWindow.reduce(0) { $0 + ($1.summary?.workouts.count ?? 0) }
        let periodWorkoutsCount = (span == 7) ? report.workoutsCount : curWorkouts.count
        let periodWorkoutMin = (span == 7) ? report.totalWorkoutMinutes : curWorkouts.reduce(0) { $0 + $1.durationMin }
        let periodWorkoutsDelta = (span == 7) ? report.workoutsDelta : (curWorkouts.count - prevWorkoutsCount)
        let periodStepsVals = curWindow.compactMap { $0.summary?.stepsCount }.filter { $0 > 0 }
        let periodAvgSteps: Int? = (span == 7) ? report.avgSteps : (periodStepsVals.isEmpty ? nil : Int((Double(periodStepsVals.reduce(0, +)) / Double(periodStepsVals.count)).rounded()))
        let periodNutScores: [Int] = curWindow.compactMap { item in
            let ms = (store.mealsByDate[item.iso] ?? []).filter { !$0.isZeroCalorieCaffeineOnlyDrink }
            guard !ms.isEmpty else { return nil }
            let sum = ms.reduce(0) { $0 + $1.qualityScore }
            return Int((Double(sum) / Double(ms.count)).rounded())
        }
        let periodAvgNutScore: Int? = (span == 7) ? report.avgNutritionScore : (periodNutScores.isEmpty ? nil : Int((Double(periodNutScores.reduce(0, +)) / Double(periodNutScores.count)).rounded()))
        let periodTopHabits = computePeriodTopHabits(span: span, report: report, curWindow: curWindow)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 1. Clean Top Navigation Bar (<   |   ⇧ Compartir)
                HStack {
                    AiCircleIconButton(
                        systemName: "chevron.left",
                        size: 38,
                        iconSize: 14,
                        foreground: AiRedesignPalette.textPrimary,
                        action: onBack
                    )
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        showShareSheet = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Compartir")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(
                            Capsule()
                                .fill(AiRedesignPalette.card)
                                .shadow(color: AiRedesignPalette.cardShadow, radius: 6, y: 2)
                        )
                        .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 6)

                // 2. Centered Header & Period Switcher Pills
                VStack(spacing: 6) {
                    Text(selectedPeriod.badgeTitle)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundColor(AiRedesignPalette.primaryAccent)

                    Text(selectedPeriod == .weekly7d ? report.dateRangeLabel : "Últimos \(selectedPeriod.rawValue) días")
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)

                    Text("Comparado con los \(selectedPeriod.rawValue) días anteriores · \(periodStats.daysWithData) días con lecturas reales")
                        .font(ImprovingFont.caption(12.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)

                    HStack(spacing: 8) {
                        ForEach(PerformanceAssessmentPeriod.allCases) { p in
                            let sel = selectedPeriod == p
                            Button {
                                AppHaptics.selection()
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    selectedPeriod = p
                                }
                            } label: {
                                Text(p.title)
                                    .font(.system(size: 12.5, weight: sel ? .bold : .medium, design: .rounded))
                                    .foregroundColor(sel ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(
                                        Capsule()
                                            .fill(sel ? AiRedesignPalette.card : AiRedesignPalette.nestedTile)
                                            .shadow(color: sel ? AiRedesignPalette.cardShadow : .clear, radius: 4, y: 1)
                                    )
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(sel ? AiRedesignPalette.cardBorder : AiRedesignPalette.nestedBorder, lineWidth: 0.9)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 2)

                // 3. AI Weekly Analysis Card (when AI is enabled)
                if store.isAIEnabled {
                    aiWeeklyAnalysisCard(report: report, aiInsight: aiInsight)
                }

                // 4. 2x2 KPI Evolution Grid
                VStack(alignment: .leading, spacing: 10) {
                    Text("Evolución frente a los \(selectedPeriod.rawValue) días previos")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        kpiTile(
                            title: "Recuperación",
                            icon: "leaf",
                            accent: DetailSemanticColors.recoveryGreen,
                            value: periodStats.avgRec.map { "\($0)%" } ?? "--",
                            deltaText: periodStats.recDelta.map { "\($0 >= 0 ? "+" : "")\($0) pts" },
                            isGoodDelta: (periodStats.recDelta ?? 0) >= 0,
                            isNeutralDelta: false,
                            spark: recSeries
                        )
                        kpiTile(
                            title: "VFC media",
                            icon: "waveform.path.ecg",
                            accent: DetailSemanticColors.recoveryGreen,
                            value: periodStats.avgHrv.map { String(format: "%.1f ms", locale: Locale(identifier: "es_ES"), $0) } ?? "--",
                            deltaText: periodStats.hrvDelta.map { String(format: "%+.1f ms", locale: Locale(identifier: "es_ES"), $0) },
                            isGoodDelta: (periodStats.hrvDelta ?? 0) >= 0,
                            isNeutralDelta: false,
                            spark: curWindow.map { $0.summary?.hrvMs }
                        )
                        kpiTile(
                            title: "Sueño medio",
                            icon: "moon",
                            accent: DetailSemanticColors.sleepBlue,
                            value: periodStats.avgSleepMin.map { formatHM($0) } ?? "--",
                            deltaText: periodStats.sleepDelta.map { "\($0 >= 0 ? "+" : "")\($0) min" },
                            isGoodDelta: (periodStats.sleepDelta ?? 0) >= 0,
                            isNeutralDelta: false,
                            spark: sleepSeries
                        )
                        kpiTile(
                            title: "Esfuerzo medio",
                            icon: "flame",
                            accent: DetailSemanticColors.strainWarm,
                            value: periodStats.avgStrain.map { "\($0)%" } ?? "--",
                            deltaText: periodStats.strainDelta.map { "\($0 >= 0 ? "+" : "")\($0) pts" },
                            isGoodDelta: true,
                            isNeutralDelta: true,
                            spark: strainSeries
                        )
                    }
                }

                // 5. Weekly Longevity Goals Card
                longevityGoalsCard(zoneProg: zoneProg)

                // 6. Training, Cardio EWMA, Sleep Debt, Nutrition & Steps Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(spacing: 13) {
                        summaryMetricRow(
                            icon: "figure.run",
                            pillBg: AiRedesignPalette.coralPillBg,
                            pillFg: AiRedesignPalette.coralPillFg,
                            label: "Entrenamientos completados (\(span)d)",
                            value: "\(periodWorkoutsCount) (\(periodWorkoutMin) min)",
                            sub: periodWorkoutsDelta == 0
                                ? "Igual que período previo"
                                : (periodWorkoutsDelta > 0 ? "+\(periodWorkoutsDelta) vs período previo" : "\(periodWorkoutsDelta) vs período previo")
                        )
                        Divider().background(AiRedesignPalette.divider)
                        summaryMetricRow(
                            icon: "waveform.path.ecg.rectangle",
                            pillBg: AiRedesignPalette.bluePillBg,
                            pillFg: AiRedesignPalette.bluePillFg,
                            label: "Carga cardiovascular EWMA",
                            value: "\(report.cardioLoadCurrent)",
                            sub: report.cardioLoadState.rawValue
                        )
                        Divider().background(AiRedesignPalette.divider)
                        summaryMetricRow(
                            icon: "bed.double",
                            pillBg: report.sleepDebtMinutes > 40 ? AiRedesignPalette.amberPillBg : AiRedesignPalette.emeraldPillBg,
                            pillFg: report.sleepDebtMinutes > 40 ? AiRedesignPalette.amberPillFg : AiRedesignPalette.emeraldPillFg,
                            label: "Deuda de sueño actual",
                            value: report.sleepDebtMinutes > 0 ? formatHM(report.sleepDebtMinutes) : "0 min",
                            sub: report.sleepDebtMinutes > 40 ? "Conviene adelantar la hora de dormir" : "Deuda controlada"
                        )
                        Divider().background(AiRedesignPalette.divider)
                        summaryMetricRow(
                            icon: "fork.knife",
                            pillBg: AiRedesignPalette.bluePillBg,
                            pillFg: AiRedesignPalette.bluePillFg,
                            label: "Nutrición media (\(span)d)",
                            value: periodAvgNutScore.map { "\($0)/100" } ?? "--",
                            sub: (span == 7 ? report.avgNetEnergyKcal.map { "Balance neto: \($0 > 0 ? "+" : "")\($0) kcal/día" } : nil) ?? "Calidad media de tus comidas registradas"
                        )
                        if let steps = periodAvgSteps {
                            Divider().background(AiRedesignPalette.divider)
                            summaryMetricRow(
                                icon: "shoeprints.fill",
                                pillBg: AiRedesignPalette.emeraldPillBg,
                                pillFg: AiRedesignPalette.emeraldPillFg,
                                label: "Pasos medios diarios (\(span)d)",
                                value: "\(steps)",
                                sub: steps >= 8000 ? "Por encima del objetivo activo" : "Margen de mejora en actividad diaria"
                            )
                        }
                    }
                    .padding(16)
                }

                // 7. Most Consistent Journal Habits
                if !periodTopHabits.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Hábitos más constantes (\(span)d)")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)

                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(spacing: 11) {
                                ForEach(Array(periodTopHabits.enumerated()), id: \.offset) { idx, h in
                                    HStack(spacing: 10) {
                                        Text(h.emoji).font(.system(size: 17))
                                        Text(h.title)
                                            .font(ImprovingFont.cardTitle(14))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        Spacer()
                                        Text("\(h.count) / \(span) días")
                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                                    }
                                    if idx < periodTopHabits.count - 1 {
                                        Divider().background(AiRedesignPalette.divider)
                                    }
                                }
                            }
                            .padding(15)
                        }
                    }
                }

                // 8. Clinical PDF & CSV Export Card
                ClinicalReportExportCard(store: store, periodDays: selectedPeriod.rawValue)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onAppear {
            if store.isAIEnabled && store.weeklyAiInsightsCache[report.weekKey] == nil {
                store.generateWeeklyReviewAI(report: report, force: false)
            }
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .weeklyReview(report), onClose: { showShareSheet = false })
        }
    }

    @ViewBuilder
    private func aiWeeklyAnalysisCard(report: WeeklyReviewReport, aiInsight: WeeklyAiReviewInsight?) -> some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.bluePillFg)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(AiRedesignPalette.bluePillBg))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(aiInsight?.modelUsed == "Apple Intelligence" || store.coachAIEngine == .appleIntelligence
                             ? "ANÁLISIS SEMANAL · APPLE INTELLIGENCE"
                             : "ANÁLISIS SEMANAL IA")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .tracking(0.5)
                            .foregroundColor(AiRedesignPalette.activeGreen)
                        if let ins = aiInsight {
                            Text("\(ins.modelUsed) · \(ins.generatedAtLabel)")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(AiRedesignPalette.textMuted)
                        }
                    }

                    Spacer()

                    Button {
                        AppHaptics.selection()
                        store.generateWeeklyReviewAI(report: report, force: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(AiRedesignPalette.nestedTile))
                            .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isGeneratingWeeklyReviewAI)
                }

                if store.isGeneratingWeeklyReviewAI {
                    HStack(spacing: 10) {
                        ProgressView().scaleEffect(0.85)
                        Text("Sintetizando tus últimos 14 días reales…")
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    .padding(.vertical, 8)
                } else if let ins = aiInsight {
                    Text(ins.headline)
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 11) {
                        ForEach(Array(ins.takeaways.enumerated()), id: \.offset) { idx, item in
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.bluePillFg)
                                    .frame(width: 22, height: 22)
                                    .background(Circle().fill(AiRedesignPalette.bluePillBg))
                                Text(item)
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .lineSpacing(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    Divider().background(AiRedesignPalette.divider).padding(.top, 2)

                    Button {
                        AppHaptics.selection()
                        onAskCoach()
                    } label: {
                        HStack {
                            Text("Profundizar en el chat con Improving IA")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        AppHaptics.selection()
                        store.generateWeeklyReviewAI(report: report, force: true)
                    } label: {
                        Label("Generar 3 conclusiones con \(store.coachAIEngine.shortTitle)", systemImage: "sparkles")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func longevityGoalsCard(zoneProg: LongevityZoneProgressSnapshot) -> some View {
        let pct = zoneProg.overallCompliancePct
        let badgeBg: Color = pct >= 75
            ? AiRedesignPalette.emeraldPillBg
            : (pct >= 30 ? AiRedesignPalette.amberPillBg : AiRedesignPalette.neutralPillBg)
        let badgeFg: Color = pct >= 75
            ? AiRedesignPalette.emeraldPillFg
            : (pct >= 30 ? AiRedesignPalette.amberPillFg : AiRedesignPalette.textPrimary)

        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.square")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    Text("METAS DE LONGEVIDAD SEMANAL")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .tracking(0.5)
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    Spacer()
                    Text("\(pct)% cumplido")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(badgeFg)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(badgeBg))
                }

                summaryMetricRow(
                    icon: "figure.run",
                    pillBg: AiRedesignPalette.emeraldPillBg,
                    pillFg: AiRedesignPalette.emeraldPillFg,
                    label: "Zonas 1–3 Aeróbica",
                    value: "\(zoneProg.weeklyZone1To3Minutes) / \(zoneProg.targetZone1To3Minutes) min",
                    sub: "Objetivo clínico ≥150 min/sem"
                )
                Divider().background(AiRedesignPalette.divider)
                summaryMetricRow(
                    icon: "heart",
                    pillBg: AiRedesignPalette.coralPillBg,
                    pillFg: AiRedesignPalette.coralPillFg,
                    label: "Zonas 4–5 Alta intensidad",
                    value: "\(zoneProg.weeklyZone4To5Minutes) / \(zoneProg.targetZone4To5Minutes) min",
                    sub: "Objetivo pico ≥25 min/sem"
                )
                Divider().background(AiRedesignPalette.divider)
                summaryMetricRow(
                    icon: "dumbbell",
                    pillBg: AiRedesignPalette.amberPillBg,
                    pillFg: AiRedesignPalette.amberPillFg,
                    label: "Fuerza muscular semanal",
                    value: "\(zoneProg.weeklyStrengthSessions) / \(zoneProg.targetStrengthSessions) ses. (\(zoneProg.weeklyStrengthMinutes)m)",
                    sub: "Objetivo ≥3 ses. o ≥75 min"
                )
            }
            .padding(16)
        }
    }

    private func kpiTile(
        title: String,
        icon: String,
        accent: Color,
        value: String,
        deltaText: String?,
        isGoodDelta: Bool,
        isNeutralDelta: Bool,
        spark: [Double?]
    ) -> some View {
        let deltaColor: Color = {
            if isNeutralDelta { return AiRedesignPalette.textSecondary }
            return isGoodDelta ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.hrCoral
        }()

        return AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(accent)
                    Text(title)
                        .font(ImprovingFont.caption(12.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .lineLimit(1)
                }

                Text(value)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                HStack(alignment: .center) {
                    if let d = deltaText {
                        Text(d)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(deltaColor)
                            .lineLimit(1)
                    } else {
                        Text("Sin previa")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    Spacer(minLength: 4)
                    if spark.compactMap({ $0 }).count >= 2 {
                        TrendSparklineWithBand(optionalPoints: spark, lineColor: accent, fillUnder: false, showGlowDot: true)
                            .frame(width: 56, height: 22)
                    }
                }
            }
            .padding(14)
        }
    }

    private func summaryMetricRow(
        icon: String,
        pillBg: Color,
        pillFg: Color,
        label: String,
        value: String,
        sub: String
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(pillFg)
                .frame(width: 34, height: 34)
                .background(Circle().fill(pillBg))

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(sub)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
            }

            Spacer(minLength: 6)

            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Clinical PDF & CSV Exporter for Doctors, Nutritionists & Coaches (Apartado 1.6)

struct ClinicalReportExportCard: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let periodDays: Int

    @State private var cachedPdfURL: URL? = nil
    @State private var cachedCsvURL: URL? = nil

    private func refreshExports() {
        cachedPdfURL = try? ClinicalReportExporter.generateClinicalPDF(store: store, periodDays: periodDays)
        cachedCsvURL = try? ClinicalReportExporter.generateBiometricCSV(store: store, periodDays: periodDays)
    }

    var body: some View {
        let _ = colorScheme
        let exportKey = "\(periodDays)#\(store.dataRevision)#\(store.labReports.count)"
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    Image(systemName: "doc.richtext")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                    Text("EXPORTACIÓN CLÍNICA Y DEPORTIVA (PDF / CSV)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(0.5)
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
                Text("Genera un informe clínico completo con tus medias de \(periodDays) días (VFC, FCR, Sueño, Esfuerzo, Zonas Cardíacas, Edad Biológica y última Analítica) o una tabla CSV para Excel.")
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .lineSpacing(2)

                HStack(spacing: 10) {
                    if let pdfURL = cachedPdfURL {
                        ShareLink(item: pdfURL) {
                            Label("Exportar PDF", systemImage: "doc.fill")
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                        }
                    } else {
                        Button { refreshExports() } label: {
                            Label("Preparar PDF", systemImage: "doc.fill")
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                        }
                        .buttonStyle(.plain)
                    }
                    if let csvURL = cachedCsvURL {
                        ShareLink(item: csvURL) {
                            Label("Exportar CSV", systemImage: "tablecells")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                        }
                    } else {
                        Button { refreshExports() } label: {
                            Label("Preparar CSV", systemImage: "tablecells")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .task(id: exportKey) {
            refreshExports()
        }
    }
}

@MainActor
enum ClinicalReportExporter {
    static func generateBiometricCSV(store: ImprovingStore, periodDays: Int = 30) throws -> URL {
        let items = store.trailingCalendarSummaries(days: periodDays)
        var lines: [String] = [
            "Fecha,Recuperacion_Pct,Sueno_Min,Sueno_Pct,Esfuerzo_Pct,Strain_21,VFC_ms,FCR_ppm,FR_rpm,SpO2_Pct,Temp_Delta_C,Pasos,Kcal_Ingeridas,Proteina_g"
        ]
        for item in items {
            let d = item.summary
            let nut = store.nutritionDayTotals(for: item.iso)
            let recS: String = d?.recoveryPct.map { "\($0)" } ?? ""
            let slpMinS: String = d?.asleepMinutes.map { "\($0)" } ?? ""
            let slpPctS: String = d?.sleepPct.map { "\($0)" } ?? ""
            let strPctS: String = d?.strainPct.map { "\($0)" } ?? ""
            let str21S: String = d?.strain21.map { String(format: "%.1f", $0) } ?? ""
            let hrvS: String = d?.hrvMs.map { String(format: "%.1f", $0) } ?? ""
            let rhrS: String = d?.restingHrBpm.map { String(format: "%.1f", $0) } ?? ""
            let rrS: String = d?.respRateRpm.map { String(format: "%.1f", $0) } ?? ""
            let spo2S: String = d?.spo2Percent.map { String(format: "%.1f", $0) } ?? ""
            let tmpS: String = store.resolvedWristTempDeltaC(for: d).map { String(format: "%+.2f", $0) } ?? ""
            let stpS: String = d?.stepsCount.map { "\($0)" } ?? ""
            let kcalS: String = nut.kcal > 0 ? "\(nut.kcal)" : ""
            let protS: String = nut.proteinG > 0 ? "\(Int(nut.proteinG.rounded()))" : ""
            let cols: [String] = [item.iso, recS, slpMinS, slpPctS, strPctS, str21S, hrvS, rhrS, rrS, spo2S, tmpS, stpS, kcalS, protS]
            lines.append(cols.joined(separator: ","))
        }
        let csvData = Data(lines.joined(separator: "\n").utf8)
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("Improving_MPA_\(periodDays)d.csv")
        try csvData.write(to: outURL, options: [.atomic, .completeFileProtection])
        return outURL
    }

    static func generateClinicalPDF(store: ImprovingStore, periodDays: Int = 30) throws -> URL {
        let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842) // A4
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let items = store.trailingCalendarSummaries(days: periodDays)
        let bio = store.biologicalAgeSnapshot()
        let pace = store.paceOfAgingSnapshot()
        let zp = store.longevityZoneProgress
        let name = store.userProfile.fullName.isEmpty ? "Usuario Improving" : store.userProfile.fullName

        let data = renderer.pdfData { ctx in
            ctx.beginPage()
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 18),
                .foregroundColor: UIColor.black
            ]
            let sectionAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 13),
                .foregroundColor: UIColor.darkGray
            ]
            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 11),
                .foregroundColor: UIColor.black
            ]

            var y: CGFloat = 36
            func draw(_ text: String, attrs: [NSAttributedString.Key: Any], spacing: CGFloat = 18) {
                (text as NSString).draw(in: CGRect(x: 36, y: y, width: 523, height: 44), withAttributes: attrs)
                y += spacing
            }

            draw("IMPROVING · INFORME CLÍNICO Y EVALUACIÓN DE RENDIMIENTO (\(periodDays) DÍAS)", attrs: titleAttrs, spacing: 26)
            draw("Paciente / Atleta: \(name) · Edad cronológica: \(String(format: "%.1f", bio.eval.chronoAgeYears)) años · Modo: \(store.globalGoalMode.rawValue)", attrs: bodyAttrs, spacing: 20)
            draw("Edad Biológica (9 pilares Healthspan): \(String(format: "%.1f", bio.eval.bioAgeYears)) años (Delta \(String(format: "%+.1f", bio.eval.deltaYears)) a) · Ritmo: \(pace.map { String(format: "%.2fx", $0.multiplier) } ?? "1.00x")", attrs: bodyAttrs, spacing: 24)

            draw("1. MEDIAS FISIOLÓGICAS (\(periodDays) DÍAS)", attrs: sectionAttrs, spacing: 20)
            let recs = items.compactMap { $0.summary?.recoveryPct }
            let hrvs = items.compactMap { $0.summary?.hrvMs }
            let rhrs = items.compactMap { $0.summary?.restingHrBpm }
            let slps = items.compactMap { $0.summary?.asleepMinutes }
            let avgRec = recs.isEmpty ? "--" : "\(recs.reduce(0, +) / recs.count)%"
            let avgHrv = hrvs.isEmpty ? "--" : String(format: "%.1f ms", hrvs.reduce(0, +) / Double(hrvs.count))
            let avgRhr = rhrs.isEmpty ? "--" : String(format: "%.1f ppm", rhrs.reduce(0, +) / Double(rhrs.count))
            let avgSlp = slps.isEmpty ? "--" : String(format: "%.1f h", Double(slps.reduce(0, +)) / Double(slps.count) / 60.0)
            draw("• Recuperación media: \(avgRec)   |   VFC media: \(avgHrv)   |   FCR media: \(avgRhr)   |   Sueño medio: \(avgSlp)", attrs: bodyAttrs, spacing: 22)

            draw("2. CUMPLIMIENTO SEMANAL DE ZONAS CARDÍACAS Y FUERZA", attrs: sectionAttrs, spacing: 20)
            draw("• Zonas 1–3 Aeróbica: \(zp.weeklyZone1To3Minutes) / 150 min   |   Zonas 4–5 VO2: \(zp.weeklyZone4To5Minutes) / 25 min   |   Fuerza: \(zp.weeklyStrengthSessions) sesiones (\(zp.weeklyStrengthMinutes) min)", attrs: bodyAttrs, spacing: 24)

            let labs = store.latestBiomarkersByName
            if !labs.isEmpty {
                draw("3. ÚLTIMOS BIOMARCADORES DE SANGRE (\(labs.count))", attrs: sectionAttrs, spacing: 20)
                for b in labs.prefix(12) {
                    draw("• \(b.name): \(String(format: "%.1f", b.value)) \(b.unit) [\(b.status.rawValue)]", attrs: bodyAttrs, spacing: 16)
                    if y > 780 { break }
                }
            }
        }

        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("Improving_Informe_Clinico_\(periodDays)d.pdf")
        try data.write(to: outURL, options: [.atomic, .completeFileProtection])
        return outURL
    }
}
