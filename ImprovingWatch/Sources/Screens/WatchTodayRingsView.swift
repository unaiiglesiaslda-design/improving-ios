import SwiftUI

typealias WatchTodayRingsView = WatchHomeDashboardView

/// Full Bevel-style Apple Watch Home Dashboard (Photos 001..006):
/// Top floating Alarm & Journal toolbar buttons -> Spanish date -> 3 tinted capsule rings ->
/// Estrés y Energía -> Monitor de salud (6 vitals 2x3 grid) -> Carga cardíaca -> Nutrición -> Entrenar & Ajustes.
struct WatchHomeDashboardView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var alarmManager: WatchSmartAlarmManager
    @StateObject private var liveHr = WatchLiveHRMonitor()
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    @State private var showAlarmModal = false
    @State private var showJournalModal = false

    private var currentFullDateLabel: String {
        if let lbl = store.snapshot?.fullDateLabel, !lbl.isEmpty {
            return lbl
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "d 'de' MMMM"
        return f.string(from: Date())
    }

    var body: some View {
        let snap = store.snapshot
        let isStale = snap?.isStale() ?? true
        let strain: Int? = isStale ? nil : snap?.strainPct
        let recovery: Int? = isStale ? nil : snap?.recoveryPct
        let sleep: Int? = isStale ? nil : snap?.sleepPct
        let stress: Int? = isStale ? nil : snap?.stressScore
        let energy: Int? = isStale ? nil : snap?.energyPct
        let liveBpm: Int? = liveHr.currentBpm ?? (isStale ? nil : snap?.lastDaytimeHrBpm)
        let lastHrv: Double? = isStale ? nil : (snap?.lastDaytimeHrvMs ?? snap?.hrvMs)

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 1. Date header + 3 Hero Tinted Capsule Rings (Photo 001)
                Text(currentFullDateLabel)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.top, 2)

                if snap == nil {
                    syncEmptyCard
                } else {
                    HStack(spacing: 5) {
                        NavigationLink {
                            WatchEffortDetailView()
                        } label: {
                            WatchHeroCapsuleRingView(
                                value: strain,
                                sfSymbol: "flame.fill",
                                iconColor: WatchPalette.strainAmber,
                                ringColors: [WatchPalette.strainYellow, WatchPalette.strainAmber, WatchPalette.strainCoral],
                                trackTint: WatchPalette.strainAmber,
                                capsuleTint: WatchPalette.strainAmber,
                                targetLowPct: isStale ? nil : snap?.optimalStrainLowPct,
                                targetHighPct: isStale ? nil : snap?.optimalStrainHighPct,
                                dimmed: isLuminanceReduced
                            )
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            WatchRecoveryDetailView()
                        } label: {
                            WatchHeroCapsuleRingView(
                                value: recovery,
                                sfSymbol: "leaf.fill",
                                iconColor: WatchPalette.recoveryGreen,
                                ringColors: WatchPalette.recoveryRingColors(for: recovery),
                                trackTint: WatchPalette.recoveryGreen,
                                capsuleTint: WatchPalette.recoveryGreen,
                                dimmed: isLuminanceReduced
                            )
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            WatchSleepDetailView()
                        } label: {
                            WatchHeroCapsuleRingView(
                                value: sleep,
                                sfSymbol: "moon.fill",
                                iconColor: WatchPalette.sleepPeriwinkle,
                                ringColors: [WatchPalette.sleepPeriwinkle, WatchPalette.sleepIndigo],
                                trackTint: WatchPalette.sleepIndigo,
                                capsuleTint: WatchPalette.sleepIndigo,
                                dimmed: isLuminanceReduced
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    // 2. Estrés y Energía (Photo 002)
                    sectionHeader("Estrés y Energía")

                    NavigationLink {
                        WatchStressDetailView(liveBpm: liveBpm)
                    } label: {
                        HStack(spacing: 8) {
                            WatchSegmentedArcGauge(
                                valuePct: stress,
                                tickCount: 24,
                                diameter: 74,
                                isStressSpectrum: true,
                                isLocked: false,
                                subtitle: WatchPalette.stressLabel(for: stress)
                            )

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 4) {
                                    Image(systemName: "waveform.path.ecg")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.9))
                                    Text(lastHrv.map { "\(Int($0.rounded()))" } ?? "—")
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(.white)
                                    Text("ms")
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                        .foregroundColor(WatchPalette.textSecondary)
                                }

                                Rectangle()
                                    .fill(Color.white.opacity(0.10))
                                    .frame(height: 0.7)

                                HStack(spacing: 4) {
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.9))
                                    Text(liveBpm.map { "\($0)" } ?? "—")
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(.white)
                                    Text("ppm")
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                        .foregroundColor(WatchPalette.textSecondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(WatchPalette.cardSurface))
                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(WatchPalette.cardBorder, lineWidth: 0.6))
                    }
                    .buttonStyle(.plain)

                    NavigationLink {
                        WatchEnergyDetailView()
                    } label: {
                        WatchSegmentedEnergyBar(pct: energy)
                    }
                    .buttonStyle(.plain)

                    // 3. Monitor de salud 2x3 Grid (Photos 003..004)
                    sectionHeader("Monitor de salud")

                    let vitals = resolvedHealthMetrics(from: snap, isStale: isStale)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(vitals) { metric in
                            NavigationLink {
                                WatchHealthMetricDetailView(metric: metric)
                            } label: {
                                healthMonitorTile(metric)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // 4. Carga cardíaca (Photo 005)
                    sectionHeader("Carga cardíaca")

                    let cardio = snap?.cardioLoad
                    NavigationLink {
                        WatchCardioLoadDetailView()
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(cardio.map { "\($0.currentLoad)" } ?? "—")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(.white)
                                Spacer()
                                Text(cardio?.stateTitle ?? "Calibrando")
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(WatchPalette.textSecondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }

                            WatchCardioLoadChartView(
                                points: cardio?.points ?? [0, 0],
                                optLow: cardio?.optLowSeries ?? [],
                                optHigh: cardio?.optHighSeries ?? [],
                                showNodes: false,
                                height: 48
                            )
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(WatchPalette.cardSurface))
                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(WatchPalette.cardBorder, lineWidth: 0.6))
                    }
                    .buttonStyle(.plain)

                    // 5. Nutrición (Photo 006)
                    sectionHeader("Nutrición")

                    let nut = snap?.nutrition
                    let consumed = nut?.consumedKcal ?? snap?.caloriesToday ?? 0
                    let goal = nut?.goalKcal ?? snap?.caloriesGoal ?? 2200
                    let diffKcal = goal - consumed
                    let nutLocked = (nut?.score == nil)
                    NavigationLink {
                        WatchNutritionDetailView()
                    } label: {
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 4) {
                                    Image(systemName: "apple.logo")
                                        .font(.system(size: 13))
                                        .foregroundColor(.white)
                                    Text("\(abs(diffKcal))")
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(.white)
                                }
                                Text(diffKcal >= 0 ? "Faltan kcal" : "Exceso kcal")
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundColor(WatchPalette.textSecondary)
                            }
                            Spacer(minLength: 2)
                            WatchSegmentedArcGauge(
                                valuePct: nut?.score,
                                tickCount: 24,
                                diameter: 66,
                                isStressSpectrum: false,
                                isLocked: nutLocked,
                                subtitle: nil
                            )
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(WatchPalette.cardSurface))
                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(WatchPalette.cardBorder, lineWidth: 0.6))
                    }
                    .buttonStyle(.plain)
                }

                // 6. Entrenar & Ajustes (Photo 006)
                VStack(spacing: 6) {
                    NavigationLink {
                        WatchWorkoutLauncherView()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "figure.run")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(WatchPalette.strainAmber)
                            Text("Entrenar")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundColor(.white)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(WatchPalette.textMuted)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchPalette.cardSurface))
                    }
                    .buttonStyle(.plain)

                    NavigationLink {
                        WatchSettingsView()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(.white)
                            Text("Ajustes")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundColor(.white)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(WatchPalette.textMuted)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchPalette.cardSurface))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 12)
        }
        .background(Color.black.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    showAlarmModal = true
                } label: {
                    Image(systemName: "alarm.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(alarmManager.isArmedOrMonitoring ? WatchPalette.recoveryGreen : .white)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showJournalModal = true
                } label: {
                    Image(systemName: "list.clipboard.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                }
            }
        }
        .sheet(isPresented: $showAlarmModal) {
            WatchSmartAlarmView()
        }
        .sheet(isPresented: $showJournalModal) {
            NavigationStack {
                WatchQuickLogView(isModal: true)
            }
        }
        .onAppear {
            liveHr.start()
            if store.snapshot == nil || (store.snapshot?.isStale() == true) {
                store.requestLatestFromPhone()
            }
        }
        .onDisappear {
            liveHr.stop()
        }
    }

    private var syncEmptyCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "iphone.and.arrow.forward")
                .font(.system(size: 24))
                .foregroundColor(WatchPalette.sleepIndigo)
            Text("Abre Improving en tu iPhone")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
            Text("Tus anillos, vitals, sueño y nutrición se sincronizarán al instante.")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundColor(WatchPalette.textSecondary)
                .multilineTextAlignment(.center)
            Button("Sincronizar ahora") {
                store.requestLatestFromPhone()
            }
            .buttonStyle(.borderedProminent)
            .tint(WatchPalette.sleepIndigo)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(WatchPalette.cardSurface))
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
            .foregroundColor(WatchPalette.textSecondary)
            .padding(.top, 2)
    }

    private func healthMonitorTile(_ metric: WatchHealthMetricDetail) -> some View {
        let dotColor = WatchPalette.vitalSeverityColor(metric.severity)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: metric.sfSymbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(WatchPalette.textSecondary)
                Spacer()
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
            }

            if metric.id == "sleep" {
                Text(metric.valueText)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(metric.valueText)
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if !metric.unitText.isEmpty {
                        Text(metric.unitText)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchPalette.cardSurface))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(WatchPalette.cardBorder, lineWidth: 0.6))
    }

    private func resolvedHealthMetrics(from snap: ImprovingWatchSnapshot?, isStale: Bool) -> [WatchHealthMetricDetail] {
        if let list = snap?.healthMetrics, !list.isEmpty, !isStale {
            return list
        }
        let hrvTxt = (!isStale ? snap?.hrvMs : nil).map { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) } ?? "—"
        let rhrTxt = (!isStale ? snap?.restingHrBpm : nil).map { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) } ?? "—"
        let slpTxt = (!isStale ? snap?.sleepDurationText : nil) ?? "—"
        return [
            WatchHealthMetricDetail(id: "resp", shortTitle: "FR", sfSymbol: "lungs.fill", valueText: "—", unitText: "rpm", statusLabel: "Sin datos", severity: "nodata", bandLabel: "—", bandLow: 12, bandHigh: 18, points: [], trends: []),
            WatchHealthMetricDetail(id: "rhr", shortTitle: "FCR", sfSymbol: "heart.fill", valueText: rhrTxt, unitText: "ppm", statusLabel: rhrTxt == "—" ? "Sin datos" : "Normal", severity: rhrTxt == "—" ? "nodata" : "normal", bandLabel: "—", bandLow: 48, bandHigh: 62, points: [], trends: []),
            WatchHealthMetricDetail(id: "hrv", shortTitle: "VFC", sfSymbol: "waveform.path.ecg", valueText: hrvTxt, unitText: "ms", statusLabel: hrvTxt == "—" ? "Sin datos" : "Normal", severity: hrvTxt == "—" ? "nodata" : "normal", bandLabel: "—", bandLow: 45, bandHigh: 90, points: [], trends: []),
            WatchHealthMetricDetail(id: "spo2", shortTitle: "SpO₂", sfSymbol: "drop.fill", valueText: "—", unitText: "%", statusLabel: "Sin datos", severity: "nodata", bandLabel: "95-100", bandLow: 95, bandHigh: 100, points: [], trends: []),
            WatchHealthMetricDetail(id: "temp", shortTitle: "Temp.", sfSymbol: "thermometer.medium", valueText: "—", unitText: "°C", statusLabel: "Sin datos", severity: "nodata", bandLabel: "—", bandLow: 35.5, bandHigh: 36.8, points: [], trends: []),
            WatchHealthMetricDetail(id: "sleep", shortTitle: "Sueño", sfSymbol: "bed.double.fill", valueText: slpTxt, unitText: "", statusLabel: slpTxt == "—" ? "Sin datos" : "Normal", severity: slpTxt == "—" ? "nodata" : "normal", bandLabel: "—", bandLow: 7.0, bandHigh: 9.0, points: [], trends: [])
        ]
    }
}
