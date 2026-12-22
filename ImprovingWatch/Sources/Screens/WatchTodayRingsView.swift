import SwiftUI
import WatchKit

typealias WatchTodayRingsView = WatchHomeDashboardView

/// Full Bevel-style Apple Watch Home Dashboard (Photos 001..006):
/// Top floating Alarm & Journal toolbar buttons -> Spanish date -> 3 tinted capsule rings ->
/// Estrés y Energía -> Monitor de salud (6 vitals 2x3 grid) -> Carga cardíaca -> Nutrición -> Entrenar & Ajustes.
/// Merges real-time watchOS HealthKit wrist vitals alongside synced iPhone fused data so data is NEVER blank.
struct WatchHomeDashboardView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var alarmManager: WatchSmartAlarmManager
    @EnvironmentObject var liveHr: WatchLiveHRMonitor
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    private var currentFullDateLabel: String {
        if let lbl = store.snapshot?.fullDateLabel, !lbl.isEmpty, store.snapshot?.dateIso == store.currentIsoDay() {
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
        let lastHrv: Double? = (isStale ? nil : (snap?.lastDaytimeHrvMs ?? snap?.hrvMs)) ?? liveHr.latestHrvMs
        let needsSyncBanner = (snap == nil) || isStale || ((snap?.schemaVersion ?? 1) < ImprovingWatchSnapshot.currentSchemaVersion)

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 1. Date header + optional compact Sync pill (never blocks the dashboard!)
                Text(currentFullDateLabel)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.top, 2)

                if needsSyncBanner {
                    syncCompactBanner
                }

                // 3 Hero Tinted Capsule Rings (Photo 001)
                HStack(spacing: 5) {
                    NavigationLink(value: WatchDeepLinkRoute.effort) {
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
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    NavigationLink(value: WatchDeepLinkRoute.recovery) {
                        WatchHeroCapsuleRingView(
                            value: recovery,
                            sfSymbol: "leaf.fill",
                            iconColor: WatchPalette.recoveryGreen,
                            ringColors: WatchPalette.recoveryRingColors(for: recovery),
                            trackTint: WatchPalette.recoveryGreen,
                            capsuleTint: WatchPalette.recoveryGreen,
                            dimmed: isLuminanceReduced
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    NavigationLink(value: WatchDeepLinkRoute.sleep) {
                        WatchHeroCapsuleRingView(
                            value: sleep,
                            sfSymbol: "moon.fill",
                            iconColor: WatchPalette.sleepPeriwinkle,
                            ringColors: [WatchPalette.sleepPeriwinkle, WatchPalette.sleepIndigo],
                            trackTint: WatchPalette.sleepIndigo,
                            capsuleTint: WatchPalette.sleepIndigo,
                            dimmed: isLuminanceReduced
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                // 2. Estrés y Energía (Photo 002)
                sectionHeader("Estrés y Energía")

                NavigationLink(value: WatchDeepLinkRoute.stress) {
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
                    .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)

                NavigationLink(value: WatchDeepLinkRoute.energy) {
                    WatchSegmentedEnergyBar(pct: energy)
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 4. Carga cardíaca (Photo 005)
                sectionHeader("Carga cardíaca")

                let cardio = isStale ? nil : snap?.cardioLoad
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

                        if let c = cardio, !c.points.isEmpty {
                            WatchCardioLoadChartView(
                                points: c.points,
                                optLow: c.optLowSeries,
                                optHigh: c.optHighSeries,
                                showNodes: false,
                                height: 48
                            )
                        } else {
                            Text("Sincroniza entrenos para calibrar")
                                .font(.system(size: 11, design: .rounded))
                                .foregroundColor(WatchPalette.textMuted)
                                .padding(.vertical, 6)
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(WatchPalette.cardSurface))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(WatchPalette.cardBorder, lineWidth: 0.6))
                    .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)

                // 5. Nutrición (Photo 006)
                sectionHeader("Nutrición")

                let nut = isStale ? nil : snap?.nutrition
                let consumed = isStale ? 0 : (nut?.consumedKcal ?? snap?.caloriesToday ?? 0)
                let goal = (!isStale ? (nut?.goalKcal ?? snap?.caloriesGoal) : nil) ?? 0
                let hasNutritionToday = !isStale && (nut != nil || (snap?.caloriesToday ?? 0) > 0)
                let diffKcal = goal - consumed
                let nutLocked = hasNutritionToday && (nut?.score == nil)
                NavigationLink(value: WatchDeepLinkRoute.nutrition) {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 4) {
                                WatchWholeAppleIcon(color: .white, size: 13)
                                Text(hasNutritionToday && goal > 0 ? "\(abs(diffKcal))" : "—")
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(.white)
                            }
                            Text(hasNutritionToday && goal > 0 ? (diffKcal >= 0 ? "Faltan kcal" : "Exceso kcal") : "Sin registro hoy")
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
                    .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)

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
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 12)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    WKInterfaceDevice.current().play(.click)
                    store.showAlarmModal = true
                } label: {
                    Image(systemName: "alarm.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(alarmManager.isArmedOrMonitoring ? WatchPalette.recoveryGreen : .white)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    WKInterfaceDevice.current().play(.click)
                    store.showJournalModal = true
                } label: {
                    Image(systemName: "list.clipboard.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.white)
                }
            }
        }
        .sheet(isPresented: $store.showAlarmModal) {
            WatchSmartAlarmView()
        }
        .sheet(isPresented: $store.showJournalModal) {
            NavigationStack {
                WatchQuickLogView()
            }
        }
        .onAppear {
            store.refreshOnForeground()
            liveHr.start()
        }
    }

    private var syncCompactBanner: some View {
        Button {
            store.requestLatestFromPhone(userInitiated: true)
            liveHr.refreshWristVitals()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: store.isSyncing ? "arrow.triangle.2.circlepath" : "iphone.and.arrow.forward")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(WatchPalette.sleepPeriwinkle)
                Text(store.isSyncing ? "Sincronizando..." : "Toca para sincronizar iPhone")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(WatchPalette.sleepIndigo.opacity(0.24)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(WatchPalette.sleepPeriwinkle.opacity(0.35), lineWidth: 0.7))
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(store.isSyncing)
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
        let fmt1: (Double) -> String = { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) }
        if let list = snap?.healthMetrics, !list.isEmpty, !isStale {
            // Supplement any missing individual reading with real live wrist HealthKit readings
            return list.map { m in
                guard m.valueText == "—" else { return m }
                var copy = m
                switch m.id {
                case "resp":
                    if let v = liveHr.latestRespRateRpm {
                        copy.valueText = fmt1(v)
                        copy.statusLabel = (v >= m.bandLow && v <= m.bandHigh) ? "Normal" : (v < m.bandLow ? "Óptimo" : "Alto")
                        copy.severity = v > m.bandHigh ? "warning" : "normal"
                        if copy.points.isEmpty { copy.points = [v] }
                    }
                case "rhr":
                    if let v = liveHr.latestRestingHrBpm {
                        copy.valueText = fmt1(v)
                        copy.statusLabel = (v >= m.bandLow && v <= m.bandHigh) ? "Normal" : (v < m.bandLow ? "Óptimo" : "Alto")
                        copy.severity = v > m.bandHigh ? "warning" : "normal"
                        if copy.points.isEmpty { copy.points = [v] }
                    }
                case "hrv":
                    if let v = liveHr.latestHrvMs {
                        copy.valueText = fmt1(v)
                        copy.statusLabel = v < m.bandLow ? "Bajo" : (v > m.bandHigh ? "Óptimo" : "Normal")
                        copy.severity = v < m.bandLow ? "warning" : "normal"
                        if copy.points.isEmpty { copy.points = [v] }
                    }
                case "spo2":
                    if let v = liveHr.latestSpo2Pct {
                        copy.valueText = fmt1(v)
                        copy.statusLabel = v >= 95 ? "Normal" : "Bajo"
                        copy.severity = v >= 95 ? "normal" : "warning"
                        if copy.points.isEmpty { copy.points = [v] }
                    }
                default:
                    break
                }
                return copy
            }
        }

        let respVal = liveHr.latestRespRateRpm
        let rhrVal = (!isStale ? snap?.restingHrBpm : nil) ?? liveHr.latestRestingHrBpm
        let hrvVal = (!isStale ? snap?.hrvMs : nil) ?? liveHr.latestHrvMs
        let spo2Val = liveHr.latestSpo2Pct
        let slpTxt = (!isStale ? snap?.sleepDurationText : nil)
        let cleanSleep = (slpTxt == nil || slpTxt == "--") ? "—" : slpTxt!
        let sleepHoursVal: Double? = (!isStale ? (snap?.sleepDetail?.asleepMinutes).flatMap { $0 > 0 ? Double($0) / 60.0 : nil } : nil)

        func evalBand(_ val: Double?, low: Double, high: Double, higherBetter: Bool? = nil) -> (label: String, severity: String) {
            guard let v = val else { return ("Sin datos", "nodata") }
            if v >= low && v <= high { return ("Normal", "normal") }
            if v < low {
                return higherBetter == false ? ("Óptimo", "normal") : ("Bajo", "warning")
            } else {
                return higherBetter == true ? ("Óptimo", "normal") : ("Alto", "warning")
            }
        }
        let respSt = evalBand(respVal, low: 12, high: 18, higherBetter: false)
        let rhrSt = evalBand(rhrVal, low: 48, high: 62, higherBetter: false)
        let hrvSt = evalBand(hrvVal, low: 45, high: 90, higherBetter: true)
        let spo2St = evalBand(spo2Val, low: 95, high: 100, higherBetter: true)
        let sleepSt: (label: String, severity: String) = sleepHoursVal != nil
            ? evalBand(sleepHoursVal, low: 7.0, high: 9.0, higherBetter: true)
            : (cleanSleep == "—" ? ("Sin datos", "nodata") : ("Registrado", "normal"))

        return [
            WatchHealthMetricDetail(id: "resp", shortTitle: "FR", sfSymbol: "lungs.fill", valueText: respVal.map(fmt1) ?? "—", unitText: "rpm", statusLabel: respSt.label, severity: respSt.severity, bandLabel: "12,0-18,0", bandLow: 12, bandHigh: 18, points: respVal.map { [$0] } ?? [], trends: []),
            WatchHealthMetricDetail(id: "rhr", shortTitle: "FCR", sfSymbol: "heart.fill", valueText: rhrVal.map(fmt1) ?? "—", unitText: "ppm", statusLabel: rhrSt.label, severity: rhrSt.severity, bandLabel: "48,0-62,0", bandLow: 48, bandHigh: 62, points: rhrVal.map { [$0] } ?? [], trends: []),
            WatchHealthMetricDetail(id: "hrv", shortTitle: "VFC", sfSymbol: "waveform.path.ecg", valueText: hrvVal.map(fmt1) ?? "—", unitText: "ms", statusLabel: hrvSt.label, severity: hrvSt.severity, bandLabel: "45,0-90,0", bandLow: 45, bandHigh: 90, points: hrvVal.map { [$0] } ?? [], trends: []),
            WatchHealthMetricDetail(id: "spo2", shortTitle: "SpO₂", sfSymbol: "drop.fill", valueText: spo2Val.map(fmt1) ?? "—", unitText: "%", statusLabel: spo2St.label, severity: spo2St.severity, bandLabel: "95,0-100,0", bandLow: 95, bandHigh: 100, points: spo2Val.map { [$0] } ?? [], trends: []),
            WatchHealthMetricDetail(id: "temp", shortTitle: "Temp.", sfSymbol: "thermometer.medium", valueText: "—", unitText: "°C", statusLabel: "Sin datos", severity: "nodata", bandLabel: "-0,5 a +0,4", bandLow: -0.5, bandHigh: 0.4, points: [], trends: []),
            WatchHealthMetricDetail(id: "sleep", shortTitle: "Sueño", sfSymbol: "bed.double.fill", valueText: cleanSleep, unitText: "", statusLabel: sleepSt.label, severity: sleepSt.severity, bandLabel: "7h00-9h00", bandLow: 7.0, bandHigh: 9.0, points: [], trends: [])
        ]
    }
}
